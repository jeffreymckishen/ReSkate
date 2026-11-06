#include "score_p2_probe.h"
#include "own_ui_writes.h"
#include "score_probe.h"
#include "Extension/Multiplayer/Hud/game_ui_state.h"
#include "Extension/Throwdowns/native_throwdowns.h"
#include "Extension/Trainer/trainer.h"
#include "Extension/UI/NativeMenu/native_hud_values.h"
#include "Extension/UI/NativeMenu/native_menu.h"
#include "Extension/UI/NativeMenu/native_menu_data.h"
#include "Engine/Core/Log/logging.h"
#include "Engine/Core/Platform/memory.h"
#include "Engine/Game/Abi/native_data.h"
#include "Engine/Game/Build/addresses.h"
#include "Engine/Game/Build/20260929/engine.h"
#include "Engine/Game/Build/20260929/hud_corner.h"
#include "Engine/Game/Build/20260929/native_menu.h"
#include "Engine/Game/Build/20260929/no_bail.h"
#include "Engine/Game/Multiplayer/session_tools.h"
#include <algorithm>
#include <array>
#include <atomic>
#include <cstring>
#include <format>
#include <optional>
#include <span>
#include <string>
#include <utility>
#include <vector>

// Probe P2 (score_p2_probe.h). Everything here runs on the client thread under game::ModelWriteLock,
// the lock the game's own model writers take, as hud_corner.cpp does.
namespace dingosdk::score_p2_probe {
namespace {
namespace corner = addr::hud_corner;
namespace menu_data = multiplayer::menu_data;
using Address = std::uintptr_t;
using Bytes = std::vector<unsigned char>;
using menu_data::Context;
using menu_data::read;
using menu_data::Ref;
using menu_data::require;
using menu_data::Value;
using menu_data::Widget;

// ---- The log: "SCORE_P2 " lines, 6000 in all; ordinary ones stop at 5400 so moments, passes and
// errors always have room.
constexpr unsigned most_lines = 6000, most_ordinary = 5400;
std::atomic<unsigned> lines_said{0};
std::atomic<bool> ordinary_capped{false}, all_capped{false};
void write_line(std::string_view line) noexcept {
    try {
        std::string text("SCORE_P2 ");
        text.append(line);
        logging::write(logging::Level::info, logging::Channel::diagnostics, text);
    } catch (...) {}
}
bool take_line(unsigned limit) noexcept {
    auto said = lines_said.load(std::memory_order_relaxed);
    while (said < limit)
        if (lines_said.compare_exchange_weak(said, said + 1, std::memory_order_relaxed)) return true;
    return false;
}
void say_essential(std::string_view line) noexcept {
    if (take_line(most_lines)) return write_line(line);
    if (!all_capped.exchange(true)) write_line("cap reached: 6000 lines, the probe says nothing more");
}
void say(std::string_view line) noexcept {
    if (take_line(most_ordinary)) return write_line(line);
    if (!ordinary_capped.exchange(true)) write_line("cap reached: 5400 lines, only passes, moments and errors are said now");
}

// ---- Our models, which the game's readers must never take for the game's root.
std::array<std::atomic<std::uint64_t>, 2> own_roots{};

// ---- Keys and ids of ours (not game addresses): apart from the game's keys (0x8000....) and
// hud_corner's cover ("RSHC").
constexpr std::uint32_t score_key = 0x52534853; // "RSHS": pass A's item in DpadScoringStack
constexpr std::uint32_t slot_key = 0x52534832;  // "RSH2": pass A2's slot in FullAspectRatioStack
constexpr std::uint32_t cover_key = 0x52534850; // "RSHP": pass A2's empty cover beside the d-pad
constexpr std::uint32_t row_key = 0x52535200;   // "RSR" + n: our rows in our model's trick list
constexpr std::int32_t cover_priority = corner::dpad_priority + 1;
static_assert(cover_priority < corner::score_priority);
constexpr std::uint64_t model_id = 0x5253485300000000ULL;
constexpr std::string_view model_name = "ReSkate.ScoreLine";
constexpr unsigned dpad_most_items = 16, full_most_items = 128;
constexpr menu_data::Schema score_schema{corner::score_view_schema, corner::score_view_size};
constexpr menu_data::Schema row_schema{corner::trick_row_schema, corner::trick_row_size};
constexpr menu_data::Schema anchor_schema{corner::anchor_schema, corner::anchor_size};

// ---- The timeline, in ms after go (the flag + arm_lead). Arming waits up to arm_patience after the flag
// for a refusal to clear, and up to line_patience for a line of the game's to end (a slam's line runs
// about 10 s, and its item stays 2.3 s after). A pass begins only on foot with the game idle, waiting
// up to begin_patience after its time; its rows, moments, take-out and destroy are timed from when it
// began, its watch window from its time (the pad's jump comes at a fixed time).
constexpr std::int64_t arm_lead = 1000, arm_patience = 4000, line_patience = 20000, begin_patience = 10000;
constexpr std::int64_t rows_at = 4000, jump_from = 14000, jump_to = 18500, remove_at = 19000, destroy_at = 21500;
constexpr std::array<std::int64_t, 4> moment_at{1000, 8000, 16000, 21000};
// The comparisons, each with its own moment once the game's line (the jump's) and its item are gone,
// at most after_patience after its time (the pad ends at about go+73 s).
constexpr std::int64_t after_a = 35000, after_a2 = 70000, after_patience = 2000;
static_assert(begin_patience + remove_at < after_a && after_a < 40000 && 40000 + begin_patience + remove_at < after_a2);
constexpr unsigned most_diff_lines = 500, most_window_lines = 900, most_runs = 24;

// ---- The values P2 writes (score_p2_probe.h).
constexpr std::array<std::string_view, 2> row_names{"PROBE ONE", "PROBE TWO"};

// ---- Reading.
std::uint32_t schema_of(Address type) { return read<std::uint32_t>(read<Address>(type)); }
struct Member {
    std::uint32_t hash{};
    std::uint32_t offset{};
    Address type{};
    unsigned size{}, kind{};
};
std::vector<Member> members_of(Address type) {
    std::vector<Member> out;
    if (!type || menu_data::kind(type) != 2) return out;
    const auto meta = read<Address>(type);
    const auto count = read<std::uint16_t>(meta + 0x2a);
    if (count > 128) return out;
    const auto fields = read<Address>(meta + 0x60);
    for (unsigned i = 0; i < count; ++i) {
        const auto entry = fields + i * 24ULL;
        Member m{read<std::uint32_t>(entry), read<std::uint16_t>(entry + 8), read<Address>(entry + 16)};
        if (!m.type) continue;
        try {
            m.kind = menu_data::kind(m.type);
            m.size = menu_data::size(m.type);
        } catch (const std::exception&) {}
        out.push_back(m);
    }
    return out;
}
std::string escaped(std::string_view text) {
    std::string out;
    for (const char c : text) {
        const auto u = static_cast<unsigned char>(c);
        if (c == '"' || c == '\\') {
            out += '\\';
            out += c;
        } else if (u >= 0x20 && u < 0x7f) out += c;
        else out += std::format("\\x{:02x}", unsigned{u});
    }
    return out;
}
std::string text_at(Address pointer) {
    if (!pointer) return "null";
    std::array<char, 81> text{};
    const auto length = memory::peek_cstring(pointer, text.data(), text.size());
    if (length >= 0) return '"' + escaped(std::string_view(text.data(), static_cast<std::size_t>(length))) + '"';
    return std::format("unreadable@0x{:x}", pointer);
}
std::string hex_of(const unsigned char* bytes, std::size_t size) {
    std::string out = "0x";
    for (std::size_t i = 0; i < size; ++i) out += std::format("{:02x}", unsigned{bytes[i]});
    return out;
}
std::string asset_name(Address asset) {
    if (!asset) return {};
    try {
        return escaped(menu_data::string(read<Address>(asset + 0x18), 256));
    } catch (const std::exception&) {
        return "<unreadable>";
    }
}
Bytes bytes_of(const Context& c, Value value) {
    Bytes out(menu_data::size(value.type));
    require(memory::peek_bytes(c.address(value), out.data(), out.size()), "a model's value is unavailable");
    return out;
}
std::string physics() {
    const auto t = trainer::telemetry();
    return t.skater ? std::format("phys={} speed={:.2f} air={}", t.physics_state, t.speed, t.airborne ? 1 : 0) : std::string("phys=none");
}

// ---- A type's leaves (members, and members of structures down to `depth`), for field-level diffs.
struct Leaf {
    std::uint32_t offset{};
    unsigned size{}, kind{};
    std::string name;
    std::uint32_t top{}; // the root member it is in
    std::uint32_t hash{};
};
std::string name_of(std::uint32_t hash) {
    struct Known {
        std::uint32_t hash;
        std::string_view name;
    };
    static constexpr std::array<Known, 27> known{{
        {corner::second_stack, "SecondStack"},
        {corner::line_score, "LineScore"},
        {corner::is_slam, "IsSlam"},
        {corner::multiplier, "Multiplier"},
        {corner::action_active, "ActionActive"},
        {corner::sequence_header, "SequenceHeader"},
        {corner::sequence_descriptor, "SequenceDescriptor"},
        {corner::sequence_state, "SequenceState"},
        {corner::line_timer, "LineTimer"},
        {corner::hud_widget_active, "HudWidgetActive"},
        {corner::extra_info_style, "ExtraInfoStyle"},
        {corner::action_points_label, "BigNumber"},
        {corner::multiplier_label, "MultiplierText"},
        {corner::line_total, "LineNumber"},
        {corner::action_fill, "Fill"},
        {corner::trick_list, "TrickList"},
        {corner::scoring_data, "ScoringData"},
        {corner::label_text, "Text"},
        {corner::label_plain_text, "PlainText"},
        {corner::stack_items, "Items"},
        {corner::item_key, "Key"},
        {corner::item_priority, "Priority"},
        {corner::item_transition, "Transition"},
        {corner::item_content, "Content"},
        {corner::item_active, "Active"},
        {corner::item_in, "In"},
        {corner::item_out, "Out"},
    }};
    for (const auto& k : known)
        if (k.hash == hash) return std::string(k.name);
    return std::format("0x{:08x}", hash);
}
void add_leaves(std::vector<Leaf>& out, Address type, std::uint32_t base, const std::string& prefix, std::uint32_t top, unsigned depth) {
    for (const auto& m : members_of(type)) {
        if (out.size() >= 600) return;
        const auto name = prefix.empty() ? name_of(m.hash) : prefix + '.' + name_of(m.hash);
        const auto at = base + m.offset;
        const auto root_member = prefix.empty() ? m.hash : top;
        if (m.kind == 2 && depth > 0) {
            const auto before = out.size();
            add_leaves(out, m.type, at, name, root_member, depth - 1);
            if (out.size() != before) continue;
        }
        out.push_back({at, m.size, m.kind, name, root_member, m.hash});
    }
}
std::vector<Leaf> leaves_of(Address type, unsigned depth) {
    std::vector<Leaf> out;
    add_leaves(out, type, 0, {}, 0, depth);
    std::sort(out.begin(), out.end(), [](const Leaf& a, const Leaf& b) { return a.offset < b.offset; });
    return out;
}
std::string leaf_value(const Leaf& leaf, const unsigned char* at) {
    std::uint64_t raw{};
    if (leaf.size <= 8) std::memcpy(&raw, at, leaf.size);
    if (leaf.kind == 7 && leaf.size == 8) return text_at(static_cast<Address>(raw));
    if (leaf.kind == 10 && leaf.size == 1) return at[0] == 0 ? "false" : at[0] == 1 ? "true" : std::format("bool:{}", unsigned{at[0]});
    if (leaf.kind == 19 && leaf.size == 4) {
        float value{};
        std::memcpy(&value, at, 4);
        return std::format("{:.6g}", value);
    }
    if (leaf.kind == 20 && leaf.size == 8) {
        double value{};
        std::memcpy(&value, at, 8);
        return std::format("{:.9g}", value);
    }
    if ((leaf.kind == 8 || (leaf.kind >= 11 && leaf.kind <= 17)) && leaf.size == 4) return std::to_string(static_cast<std::int32_t>(raw));
    if (leaf.kind == 4 && leaf.size == 8) {
        std::uint32_t count{};
        if (!raw) return "[0]";
        return memory::peek(static_cast<Address>(raw) - 4, count) ? std::format("[{}]@0x{:x}", count & 0x7fffffffU, raw) : std::format("[?]@0x{:x}", raw);
    }
    if (leaf.kind == 3 && leaf.size == 8) return raw ? std::format("0x{:x}\"{}\"", raw, asset_name(static_cast<Address>(raw))) : std::string("null");
    if (leaf.size <= 16) return hex_of(at, leaf.size);
    return std::format("{} bytes", leaf.size);
}
// Field by field, what differs between `was` and `now` (bytes no leaf covers as raw runs); the leaves
// in `skip` are left out and counted. At most most_runs entries.
std::string diff(const std::vector<Leaf>& leaves, const Bytes& was, const Bytes& now, unsigned* differing = nullptr,
    const std::vector<bool>* skip = nullptr, unsigned* skipped = nullptr) {
    std::string out;
    unsigned entries = 0, total = 0, left_out = 0;
    std::vector<bool> covered(now.size());
    const auto size = std::min(was.size(), now.size());
    for (std::size_t i = 0; i < leaves.size(); ++i) {
        const auto& leaf = leaves[i];
        if (leaf.offset + leaf.size > size) continue;
        for (unsigned b = 0; b < leaf.size; ++b) covered[leaf.offset + b] = true;
        if (!std::memcmp(was.data() + leaf.offset, now.data() + leaf.offset, leaf.size)) continue;
        if (skip && (*skip)[i]) {
            ++left_out;
            continue;
        }
        ++total;
        if (++entries > most_runs) continue;
        out += std::format(" {}@+0x{:x}:{}>{}", leaf.name, leaf.offset, leaf_value(leaf, was.data() + leaf.offset), leaf_value(leaf, now.data() + leaf.offset));
    }
    for (std::size_t at = 0; at < size;) {
        if (covered[at] || was[at] == now[at]) {
            ++at;
            continue;
        }
        auto end = at;
        while (end < size && !covered[end] && was[end] != now[end]) ++end;
        ++total;
        if (++entries <= most_runs)
            out += std::format(" raw@+0x{:x}:{}>{}", at, hex_of(was.data() + at, std::min<std::size_t>(end - at, 16)),
                hex_of(now.data() + at, std::min<std::size_t>(end - at, 16)));
        at = end;
    }
    if (entries > most_runs) out += std::format(" (+{} more)", entries - most_runs);
    if (differing) *differing = total;
    if (skipped) *skipped = left_out;
    return out;
}
std::uint64_t fnv(const Bytes& bytes, const std::vector<bool>& excluded) {
    std::uint64_t hash = 0xcbf29ce484222325ULL;
    for (std::size_t i = 0; i < bytes.size(); ++i) {
        if (i < excluded.size() && excluded[i]) continue;
        hash = (hash ^ bytes[i]) * 0x100000001b3ULL;
    }
    return hash;
}

// ---- Stack items, read from a stack's Items bytes.
struct ItemLayout {
    unsigned stride{};
    std::uint32_t key{}, priority{}, transition{}, content{}, active{}, in{}, out{}, in_linear{}, in_eased{}, out_linear{}, out_eased{};
    unsigned transition_size{};
};
template <class T> T at_of(const Bytes& bytes, std::size_t offset) {
    T value{};
    if (offset + sizeof(T) <= bytes.size()) std::memcpy(&value, bytes.data() + offset, sizeof(T));
    return value;
}
struct StackItems {
    Bytes bytes;
    unsigned count{}, stride{};
    Bytes item(unsigned index) const {
        return Bytes(bytes.begin() + static_cast<std::ptrdiff_t>(std::size_t{index} * stride),
            bytes.begin() + static_cast<std::ptrdiff_t>(std::size_t{index + 1} * stride));
    }
};
StackItems items_of(const Context& c, Value stack, unsigned most) {
    StackItems s;
    auto raw = c.array(c.field(stack, corner::stack_items), most, s.count, s.stride);
    s.bytes.resize(raw.size());
    if (!raw.empty()) std::memcpy(s.bytes.data(), raw.data(), raw.size());
    require(!s.count || s.stride == menu_data::stack_item.size, "a stack's items differ");
    return s;
}
unsigned find_key(const StackItems& s, const ItemLayout& layout, std::uint32_t key) {
    for (unsigned i = 0; i < s.count; ++i)
        if (at_of<std::uint32_t>(s.bytes, std::size_t{i} * s.stride + layout.key) == key) return i;
    return s.count;
}

// ---- One pass: our model shown one way.
enum class Route { dpad, full };
enum class Stage { waiting, live, removed, done, skipped };
struct Pass {
    Route route{};
    std::string_view name;
    std::int64_t at{};
    unsigned slot{};
    Stage stage{};
    bool failed{}, rows_tried{}, item_in{}, cover_in{}, found{};
    std::int64_t began{}, removed_ms{}; // began: ms after the pass's time
    std::string wait_said;
    Value model, item, anchor, cover;
    std::vector<Value> row_models, row_items;
    int reveal{};
    std::int64_t reveal_ms{};
    std::int32_t budget_original{}, budget_published{};
    bool budget_held{};
    Bytes mine, item_bytes, stack_bytes, game_bytes, game_item_bytes;
    std::uint32_t game_item_key{};
    unsigned moments_done{}, diff_lines{}, window_lines{};
    bool diff_capped{}, window_capped{};
};

struct Probe {
    bool flagged{}, armed{}, gave_up{}, stopped{}, finished{};
    std::int64_t flag_ms{}, go_ms{};
    std::string refused_said;
    Address base{}, manager{};
    // The game's: found when armed and again at each pass (handles expire with the level).
    Value game_root, hud_root, dpad_stack, full_stack;
    Address dpad_blueprint{}, score_blueprint{}, row_blueprint{}, anchored_blueprint{};
    Bytes dpad_transition;
    ItemLayout layout;
    std::vector<Leaf> root_leaves, item_leaves, stack_leaves;
    std::vector<bool> live_leaf, live_byte;
    Bytes before;
    std::uint64_t before_hash{}, armed_root{};
    struct After {
        std::string_view tag;
        std::int64_t at{};
        std::size_t pass{};
        bool done{};
    };
    std::array<After, 2> afters{{{"after_a", after_a, 0}, {"after_a2", after_a2, 1}}};
    std::array<Pass, 2> passes{{{Route::dpad, "a", 0, 0}, {Route::full, "a2", 40000, 1}}};
    std::uint64_t next_id{};
    unsigned errors{};
};
Probe& probe() {
    static auto* value = new Probe;
    return *value;
}
void say_error(Probe& p, std::string_view what, std::string_view error) {
    if (p.errors++ < 60) say_essential(std::format("error {}: {} ms={}", what, error, score_probe::now_ms()));
}

template <class Use> bool with_ui_models(Address base, Use&& use) {
    if (!base) return false;
    const auto ui = read<Address>(base + addr::engine::ui_manager);
    const auto manager = ui ? read<Address>(ui + 0x140) : 0;
    if (!manager) return false;
    const Context context(base, manager);
    game::ModelWriteLock lock(manager);
    use(context);
    return true;
}

// Why P2 must not run now ("" when it may): on foot, offline, in an active world (not inside a
// native level transition, which no ReSkate load request announces), no menu, replay editor or
// throwdown.
std::string refusal(Address base, bool transition) {
    if (transition) return "a native level transition is under way";
    if (multiplayer_session_active()) return "a multiplayer session is active";
    if (multiplayer::native_pause_menu_open()) return "the pause menu is open";
    if (multiplayer::replay_editor_open(base)) return "the replay editor is open";
    if (multiplayer::local_throwdown_active()) return "a throwdown is active";
    const auto t = trainer::telemetry();
    if (!t.skater) return "no skater";
    if (t.physics_state != addr::no_bail::offboard_physics_state) return std::format("not on foot (physics state {})", t.physics_state);
    return {};
}

// ---- Models of ours.
Value create(Probe& p, const Context& c, Address type) {
    const auto handle =
        game::native_data().models.create(c.manager, type, model_id + ++p.next_id, game::native_name_hash(model_name), false, 2);
    const Value value{handle, type};
    c.address(value);
    c.initialize_text(value);
    return value;
}
Value create(Probe& p, const Context& c, menu_data::Schema schema) { return create(p, c, c.type(schema)); }
// A label's Text, set as plain text the way plain_label (throwdown_menu.cpp) does.
void label(const Context& c, Value model, std::uint32_t field, const std::string& text) {
    const auto value = c.field(model, field);
    c.text(c.field(value, corner::label_text), text);
    c.set(c.field(value, corner::label_plain_text), true);
}
// The authored default of a schema, by ModelManager's alias (mount_hud's way); 0 when there is none of `type`.
Address named_default(const Context& c, std::uint32_t schema, Address type) {
    return c.type_of(schema) == type ? game::native_data().models.value(c.manager, schema, 0, 1) : 0;
}
void destroy(const Context& c, Value& value) {
    if (value.handle) c.destroy(value);
    value = {};
}

// ---- The game's side, found when armed and at each pass.
void find_game(Probe& p, const Context& c) {
    p.game_root = {};
    p.hud_root = {};
    p.dpad_stack = {};
    p.full_stack = {};
    for (const auto& root : c.roots({corner::score_view_schema, corner::hud_view_schema})) {
        const auto schema = schema_of(root.model.type);
        if (schema == corner::score_view_schema && !p.game_root.handle && !owns_model(root.model.handle)) p.game_root = root.model;
        if (schema != corner::hud_view_schema || p.dpad_stack.handle) continue;
        try {
            const auto stack = c.field(root.model, corner::dpad_scoring_stack);
            const auto s = items_of(c, stack, dpad_most_items);
            const auto item_type = c.type(menu_data::stack_item);
            const auto content = c.member(item_type, corner::item_content).offset;
            const auto transition = c.member(item_type, corner::item_transition);
            for (unsigned i = 0; i < s.count; ++i) {
                const auto widget = at_of<Widget>(s.bytes, std::size_t{i} * s.stride + content);
                if (asset_name(widget.blueprint) != corner::dpad_widget) continue;
                p.hud_root = root.model;
                p.dpad_stack = stack;
                p.dpad_blueprint = widget.blueprint;
                const auto from = s.bytes.begin() + static_cast<std::ptrdiff_t>(std::size_t{i} * s.stride + transition.offset);
                p.dpad_transition.assign(from, from + menu_data::size(transition.type));
                break;
            }
        } catch (const std::exception&) {} // the other root, without the d-pad
    }
    require(p.game_root.handle != 0, "the game's ScoringHUDViewModel root is not loaded");
    require(menu_data::size(p.game_root.type) == corner::score_view_size, "ScoringHUDViewModel's size differs");
    require(p.dpad_stack.handle != 0, "the d-pad's DpadScoringStack is not found");
    require(p.dpad_transition.size() == 16, "the d-pad item's Transition differs");
    p.full_stack = c.field(p.hud_root, corner::full_aspect_ratio_stack);
    // Item layout, from the stack item type.
    const auto item_type = c.type(menu_data::stack_item);
    auto& l = p.layout;
    l.stride = menu_data::stack_item.size;
    l.key = c.member(item_type, corner::item_key).offset;
    l.priority = c.member(item_type, corner::item_priority).offset;
    const auto transition = c.member(item_type, corner::item_transition);
    l.transition = transition.offset;
    l.transition_size = menu_data::size(transition.type);
    l.content = c.member(item_type, corner::item_content).offset;
    l.active = c.member(item_type, corner::item_active).offset;
    const auto in = c.member(item_type, corner::item_in), out = c.member(item_type, corner::item_out);
    l.in = in.offset;
    l.out = out.offset;
    l.in_linear = in.offset + c.member(in.type, corner::progress_linear).offset;
    l.in_eased = in.offset + c.member(in.type, corner::progress_eased).offset;
    l.out_linear = out.offset + c.member(out.type, corner::progress_linear).offset;
    l.out_eased = out.offset + c.member(out.type, corner::progress_eased).offset;
    // The widgets, from the d-pad's asset domain up its parents.
    const auto blueprint = [&](std::string_view name) -> Address {
        const auto asset = menu_data::named_asset(c, p.dpad_blueprint, std::string(name).c_str());
        if (!asset || read<Address>(asset + 8) != c.base + addr::native_menu::widget_blueprint_type || asset_name(asset) != name) return 0;
        return asset;
    };
    p.score_blueprint = blueprint(corner::score_widget);
    p.row_blueprint = blueprint(corner::trick_row_widget);
    p.anchored_blueprint = blueprint(corner::anchored_widget);
    require(p.score_blueprint != 0, "ScoringHUD_Widget is not loaded");
    // Leaves, for diffs; and what of the game root moves with live play.
    if (p.root_leaves.empty()) {
        p.root_leaves = leaves_of(p.game_root.type, 3);
        p.item_leaves = leaves_of(item_type, 2);
        p.stack_leaves = leaves_of(p.dpad_stack.type, 2);
        p.live_leaf.assign(p.root_leaves.size(), false);
        p.live_byte.assign(corner::score_view_size, false);
        const auto members = members_of(p.game_root.type);
        for (std::size_t i = 0; i < p.root_leaves.size(); ++i) {
            const auto& leaf = p.root_leaves[i];
            if (std::find(std::begin(corner::live_fields), std::end(corner::live_fields), leaf.top) == std::end(corner::live_fields)) continue;
            const auto top = std::find_if(members.begin(), members.end(), [&](const Member& m) { return m.hash == leaf.top; });
            const auto top_schema = top == members.end() ? 0U : schema_of(top->type);
            bool live = true;
            if (top_schema == corner::label_schema) live = leaf.hash == corner::label_text && leaf.offset == top->offset; // a label's Text only
            else if (top_schema == schema_of(p.dpad_stack.type))
                live = leaf.name.find(name_of(corner::default_transition)) == std::string::npos; // a stack but its DefaultTransitionStyle
            if (!live) continue;
            p.live_leaf[i] = true;
            for (unsigned b = 0; b < leaf.size && leaf.offset + b < p.live_byte.size(); ++b) p.live_byte[leaf.offset + b] = true;
        }
    }
}
bool game_found(const Probe& p, const Context& c) {
    return p.game_root.handle && c.type_of(p.game_root.handle) == p.game_root.type && p.dpad_stack.handle &&
           c.type_of(p.dpad_stack.handle) == p.dpad_stack.type && p.full_stack.handle && c.type_of(p.full_stack.handle) == p.full_stack.type;
}
// An array's count, read from its header (0 for a null array).
unsigned count_of(const Context& c, Value array) {
    require(menu_data::kind(array.type) == 4, "a model's list differs");
    const auto at = read<Address>(c.address(array));
    return at ? read<std::uint32_t>(at - 4) & 0x7fffffffU : 0U;
}
// Whether the game's score item (ScoringHUD_Widget, not ours) is in the d-pad's stack; its index, or count.
unsigned game_score_item(const Probe& p, const StackItems& s) {
    for (unsigned i = 0; i < s.count; ++i) {
        const auto widget = at_of<Widget>(s.bytes, std::size_t{i} * s.stride + p.layout.content);
        if (!widget.blueprint || owns_model(widget.data.handle)) continue;
        if (widget.blueprint == p.score_blueprint || asset_name(widget.blueprint) == corner::score_widget) return i;
    }
    return s.count;
}
// What of a line of the game's is on ("" when the game is idle): HudWidgetActive, LineTimer above 0,
// rows in its trick list or second stack (P1: cleared 150 ms after a line ends), or its score item in
// DpadScoringStack (P1: taken out 2.3 s after a line ends). A copy of the root while any is on would
// carry the game's rows, each bound to a row model of the game's, into ours. No values that move
// every tick, so the same state reads the same.
std::string game_line(const Probe& p, const Context& c) {
    std::string on;
    const auto& g = p.game_root;
    if (read<std::uint8_t>(c.address(c.field(g, corner::hud_widget_active)))) on += " HudWidgetActive";
    if (read<float>(c.address(c.field(g, corner::line_timer))) > 0.f) on += " LineTimer>0";
    if (const auto n = count_of(c, c.path(g, {corner::trick_list, corner::stack_items}))) on += std::format(" TrickList={}", n);
    if (const auto n = count_of(c, c.path(g, {corner::second_stack, corner::stack_items}))) on += std::format(" SecondStack={}", n);
    const auto d = items_of(c, p.dpad_stack, dpad_most_items);
    if (const auto i = game_score_item(p, d); i < d.count)
        on += std::format(" its score item at [{}] key=0x{:08x}", i, at_of<std::uint32_t>(d.bytes, std::size_t{i} * d.stride + p.layout.key));
    return on;
}

// ---- A stack's items, in one line: key, priority, active, in and out progress, widget, data.
std::string items_line(const Probe& p, const Context& c, Value stack, unsigned most) {
    const auto s = items_of(c, stack, most);
    const auto& l = p.layout;
    const auto at = c.address(stack);
    std::int32_t max_active{};
    try {
        max_active = read<std::int32_t>(c.address(c.field(stack, corner::stack_max_active)));
    } catch (const std::exception&) {}
    std::string out = std::format("count={} max_active={} stack=0x{:x}@0x{:x}", s.count, max_active, stack.handle, at);
    for (unsigned i = 0; i < s.count && i < 12; ++i) {
        const auto base = std::size_t{i} * s.stride;
        const auto widget = at_of<Widget>(s.bytes, base + l.content);
        auto name = asset_name(widget.blueprint);
        if (const auto slash = name.rfind('/'); slash != std::string::npos) name = name.substr(slash + 1);
        const auto handle = widget.data.handle;
        const char* whose = owns_model(handle) ? "ours" : handle && handle == p.game_root.handle ? "game_root" : "";
        out += std::format(" [{} key=0x{:08x} pri={} active={} in={:.3f}/{:.3f} out={:.3f}/{:.3f} widget={} data=0x{:x}{}{}]", i,
            at_of<std::uint32_t>(s.bytes, base + l.key), at_of<std::int32_t>(s.bytes, base + l.priority), unsigned{s.bytes[base + l.active]},
            at_of<float>(s.bytes, base + l.in_linear), at_of<float>(s.bytes, base + l.in_eased), at_of<float>(s.bytes, base + l.out_linear),
            at_of<float>(s.bytes, base + l.out_eased), name.empty() ? std::string("none") : name, handle, *whose ? " " : "", whose);
    }
    return out;
}
Value stack_of(const Probe& p, const Pass& pass) { return pass.route == Route::dpad ? p.dpad_stack : p.full_stack; }
std::uint32_t key_of(const Pass& pass) { return pass.route == Route::dpad ? score_key : slot_key; }
unsigned most_of(const Pass& pass) { return pass.route == Route::dpad ? dpad_most_items : full_most_items; }

// ---- Into a stack and out of it (hud_corner.cpp's hide_dpad, by key).
void insert(const Probe& p, const Context& c, Value stack, Value item, std::uint32_t key, unsigned most) {
    const auto field = c.field(stack, corner::stack_items);
    unsigned count{}, stride{};
    auto items = c.array(field, most, count, stride);
    require(!count || stride == menu_data::stack_item.size, "the stack's items differ");
    for (unsigned i = 0; i < count; ++i) {
        std::uint32_t k{};
        std::memcpy(&k, items.data() + std::size_t{i} * stride + p.layout.key, sizeof k);
        if (k == key) return; // in already
    }
    items.resize(std::size_t{count} * menu_data::stack_item.size);
    std::vector<std::byte> bytes(menu_data::stack_item.size);
    require(memory::read_bytes(c.address(item), bytes.data(), bytes.size()), "our stack item is unavailable");
    items.insert(items.end(), bytes.begin(), bytes.end());
    c.array(field, items, count + 1);
}
// True when it took ours out; false when ours was not there.
bool remove(const Probe& p, const Context& c, Value stack, std::uint32_t key, unsigned most) {
    const auto field = c.field(stack, corner::stack_items);
    unsigned count{}, stride{};
    auto items = c.array(field, most, count, stride);
    require(!count || stride == menu_data::stack_item.size, "the stack's items differ");
    for (unsigned i = 0; i < count; ++i) {
        std::uint32_t k{};
        std::memcpy(&k, items.data() + std::size_t{i} * stride + p.layout.key, sizeof k);
        if (k != key) continue;
        const auto begin = items.begin() + static_cast<std::ptrdiff_t>(std::size_t{i} * stride);
        items.erase(begin, begin + stride);
        c.array(field, items, count - 1);
        return true;
    }
    return false;
}
bool present(const Probe& p, const Context& c, Value stack, std::uint32_t key, unsigned most) {
    if (!stack.handle || c.type_of(stack.handle) != stack.type) return false;
    const auto s = items_of(c, stack, most);
    return find_key(s, p.layout, key) < s.count;
}

// ---- A stack item of ours, made as the game's (key, priority, the d-pad item's Transition, Content).
Value make_item(Probe& p, const Context& c, std::uint32_t key, std::int32_t priority, Widget content) {
    auto item = create(p, c, menu_data::stack_item);
    c.set(c.field(item, corner::item_key), key);
    c.set(c.field(item, corner::item_priority), priority);
    c.publish(c.field(item, corner::item_transition), p.dpad_transition.data());
    c.set(c.field(item, corner::item_unknown_float), 0.f);
    c.set(c.field(item, corner::item_active), true);
    if (content.blueprint) c.set(c.field(item, corner::item_content), content);
    return item;
}

// ---- Pass steps.
void make_model(Probe& p, const Context& c, Pass& pass) {
    const auto type = p.game_root.type;
    require(menu_data::size(type) == corner::score_view_size, "ScoringHUDViewModel's size differs");
    pass.model = create(p, c, type);
    own_roots[pass.slot].store(pass.model.handle, std::memory_order_release);
    const auto created = bytes_of(c, pass.model);
    const auto data_at = c.member(type, corner::scoring_data).offset;
    const auto created_ref = at_of<Ref>(created, data_at);
    // The authored defaults: ModelManager's alias of the schema (mount_hud's way). When the alias is
    // the game's own root (P1 found one root only), the game root is copied, idle on foot as it is
    // now, and its Ref to the game's live scoring model is put back to what create gave ours.
    const auto game_at = c.address(p.game_root);
    const auto named = named_default(c, corner::score_view_schema, type);
    const bool authored = named && named != game_at;
    const auto source = authored ? named : game_at;
    Bytes source_bytes(created.size());
    require(memory::peek_bytes(source, source_bytes.data(), source_bytes.size()), "the score model's defaults are unavailable");
    unsigned differing{};
    const auto created_vs_source = diff(p.root_leaves, created, source_bytes, &differing);
    c.copy(pass.model, source);
    // The game's rows never stay in ours: a pass begins only while the game's lists are empty, and
    // whatever the copy brought anyway (stack items bound to the game's row models) is emptied before
    // any widget is bound to ours.
    for (const auto stack : {corner::trick_list, corner::second_stack}) {
        const auto items = c.path(pass.model, {stack, corner::stack_items});
        if (const auto n = count_of(c, items)) {
            c.array(items, std::span<const std::byte>{}, 0);
            say_essential(std::format("pass {} {} came with {} items in the copy: emptied, now {}", pass.name, name_of(stack), n, count_of(c, items)));
        }
    }
    const auto data = c.field(pass.model, corner::scoring_data);
    const auto copied_ref = read<Ref>(c.address(data));
    if (copied_ref.record != created_ref.record || copied_ref.handle != created_ref.handle) c.set(data, created_ref);
    say_essential(std::format("pass {} model handle=0x{:x} type=0x{:x} size={} record_alias=0x{:x} game_root=0x{:x}@0x{:x} source={} "
                              "scoring_data game={{0x{:x},0x{:x}}} created={{0x{:x},0x{:x}}} ms={}",
        pass.name, pass.model.handle, type, menu_data::size(type), named, p.game_root.handle, game_at, authored ? "authored_alias" : "game_root",
        at_of<Ref>(source_bytes, data_at).record, at_of<Ref>(source_bytes, data_at).handle, created_ref.record, created_ref.handle, score_probe::now_ms()));
    say(std::format("pass {} created vs source: {} fields differ:{}", pass.name, differing, created_vs_source));
}
void write_values(const Context& c, const Pass& pass) {
    const auto& m = pass.model;
    label(c, m, corner::action_points_label, "1234");
    c.set(c.field(m, corner::line_total), 4321.f);
    label(c, m, corner::multiplier_label, "2.5");
    c.set(c.field(m, corner::multiplier), 2.5f);
    c.set(c.field(m, corner::line_timer), .75f);
    c.set(c.field(m, corner::action_fill), .5f);
    label(c, m, corner::sequence_descriptor, "PROBE BANNER");
    c.set(c.field(m, corner::sequence_state), std::int32_t{corner::sequence_up});
    c.set(c.field(m, corner::hud_widget_active), true);
}
void push_dpad(Probe& p, const Context& c, Pass& pass) {
    pass.item = make_item(p, c, score_key, corner::score_priority, Widget{p.score_blueprint, {0, pass.model.handle}});
    const auto before = items_line(p, c, p.dpad_stack, dpad_most_items);
    pass.item_in = true; // (from the first try: the take-out looks whatever happens)
    insert(p, c, p.dpad_stack, pass.item, score_key, dpad_most_items);
    say_essential(std::format("pass {} item in: key=0x{:08x} priority={} transition={} content={{0x{:x}, {{0, 0x{:x}}}}} before: {}", pass.name,
        score_key, corner::score_priority, hex_of(p.dpad_transition.data(), p.dpad_transition.size()), p.score_blueprint, pass.model.handle, before));
    say_essential(std::format("pass {} after: {}", pass.name, items_line(p, c, p.dpad_stack, dpad_most_items)));
}
// A2: mount_hud's anchored slot at the bottom left, its content blank until the stack has taken it.
void push_full(Probe& p, const Context& c, Pass& pass, std::int64_t now) {
    require(p.anchored_blueprint != 0, "AnchoredContentPresenter_Widget is not loaded");
    // The cover: an empty item beside the d-pad, so it hides (hud_corner.cpp's).
    pass.cover = make_item(p, c, cover_key, cover_priority, Widget{});
    pass.cover_in = true;
    insert(p, c, p.dpad_stack, pass.cover, cover_key, dpad_most_items);
    pass.anchor = create(p, c, anchor_schema);
    c.set(c.field(pass.anchor, corner::anchor_widget), Widget{});
    c.set(c.field(pass.anchor, corner::anchor_extent), std::array<float, 2>{960.f, 540.f});
    c.set(c.field(pass.anchor, corner::anchor_unknown_flag), false);
    for (const auto axis : {corner::anchor_horizontal, corner::anchor_vertical}) {
        const bool vertical = axis == corner::anchor_vertical;
        const auto layout = c.field(pass.anchor, axis);
        const float at = vertical ? multiplayer::menu_data::native_hud_screen_anchor(.97f) : multiplayer::menu_data::native_hud_screen_anchor(.006f);
        const float inset = vertical ? 0.f : 16.f;
        c.set(c.field(layout, corner::axis_at_min), at);
        c.set(c.field(layout, corner::axis_at_max), at);
        c.set(c.field(layout, corner::axis_inset_start), inset);
        c.set(c.field(layout, corner::axis_inset_end), inset);
        c.set(c.field(layout, corner::axis_pivot), vertical ? 1.f : 0.f);
        c.set(c.field(layout, corner::axis_scale), 1.f);
    }
    // The slot (hud_surface_slot's): the stack's own DefaultTransitionStyle, as a push gives it.
    pass.item = create(p, c, menu_data::stack_item);
    c.set(c.field(pass.item, corner::item_key), slot_key);
    c.copy(c.field(pass.item, corner::item_transition), c.address(c.field(p.full_stack, corner::default_transition)));
    c.set(c.field(pass.item, corner::item_content), Widget{p.anchored_blueprint, {0, pass.anchor.handle}});
    c.set(c.field(pass.item, corner::item_active), true);
    for (const auto track : {corner::item_in, corner::item_out}) {
        c.set(c.path(pass.item, {track, corner::progress_linear}), 1.f);
        c.set(c.path(pass.item, {track, corner::progress_eased}), 1.f);
        c.set(c.path(pass.item, {track, corner::progress_flag}), true);
    }
    const auto before = items_line(p, c, p.full_stack, full_most_items);
    // FullAspectRatioStack's active budget grows before ours goes in (HudStackActiveBudget's order).
    const auto limit = c.field(p.full_stack, corner::stack_max_active);
    pass.budget_original = read<std::int32_t>(c.address(limit));
    pass.budget_published = pass.budget_original + 1;
    c.set(limit, pass.budget_published);
    pass.budget_held = true;
    pass.item_in = true;
    insert(p, c, p.full_stack, pass.item, slot_key, full_most_items);
    pass.reveal = 0;
    pass.reveal_ms = now;
    say_essential(std::format("pass {} slot in (content blank): key=0x{:08x} anchor=0x{:x} content={{0x{:x}, {{0, 0x{:x}}}}} max_active {} -> {} before: {}",
        pass.name, slot_key, pass.anchor.handle, p.anchored_blueprint, pass.anchor.handle, pass.budget_original, pass.budget_published, before));
    say_essential(std::format("pass {} after: {}", pass.name, items_line(p, c, p.full_stack, full_most_items)));
    say_essential(std::format("pass {} cover in: key=0x{:08x} priority={}; d-pad stack: {}", pass.name, cover_key, cover_priority,
        items_line(p, c, p.dpad_stack, dpad_most_items)));
}
// A2 after the slot is in: one same-identity republish a tick later (mount_hud's activation handoff),
// then the score widget into the anchor.
void reveal_full(Probe& p, const Context& c, Pass& pass, std::int64_t now) {
    if (pass.reveal >= 2 || now - pass.reveal_ms < 16) return;
    if (pass.reveal == 0) {
        const auto field = c.field(p.full_stack, corner::stack_items);
        unsigned count{}, stride{};
        const auto items = c.array(field, full_most_items, count, stride);
        c.array(field, items, count);
        pass.reveal = 1;
        pass.reveal_ms = now;
        say_essential(std::format("pass {} handoff: Items published again, same {} items ms={}", pass.name, count, now));
        return;
    }
    c.set(c.field(pass.anchor, corner::anchor_widget), Widget{p.score_blueprint, {0, pass.model.handle}});
    pass.reveal = 2;
    say_essential(std::format("pass {} content shown: anchor widget={{0x{:x}, {{0, 0x{:x}}}}} ms={}; {}", pass.name, p.score_blueprint,
        pass.model.handle, now, items_line(p, c, p.full_stack, full_most_items)));
}
// Rows "PROBE ONE" and "PROBE TWO" in our model's trick list. Row one is a row model as create makes
// it; row two has the row schema's authored alias copied in too, with its handle back into a score
// model put back to create's, so a screenshot shows which draws. The alias is not copied when the
// row type has no such handle (it could not be put back) or when the alias is a row of the game's
// own trick list.
void write_rows(Probe& p, const Context& c, Pass& pass) {
    require(p.row_blueprint != 0, "TrickHistoryStackItem is not loaded");
    const auto row_type = c.type(row_schema);
    const auto named = named_default(c, corner::trick_row_schema, row_type);
    // The row's handle back into a score model (P1: 0x0001000103270001, into the game root's trick list).
    std::optional<Member> back;
    for (const auto& m : members_of(row_type))
        if (m.hash == corner::trick_row_back && m.size == 8) back = m;
    std::string refused;
    if (!named) refused = "there is no alias";
    else if (!back) refused = "the row type has no handle back into a score model";
    else {
        try {
            const auto list = c.path(p.game_root, {corner::trick_list, corner::stack_items});
            unsigned count{}, stride{};
            const auto game_rows = c.array(list, corner::trick_rows_kept * 4, count, stride);
            const auto content = c.member(c.type(menu_data::stack_item), corner::item_content).offset;
            require(!count || std::size_t{content} + sizeof(Widget) <= stride, "the game's rows differ");
            for (unsigned i = 0; i < count && refused.empty(); ++i) {
                Widget widget{};
                std::memcpy(&widget, game_rows.data() + std::size_t{i} * stride + content, sizeof widget);
                if (widget.data.handle && c.type_of(widget.data.handle) == row_type && c.address({widget.data.handle, row_type}) == named)
                    refused = std::format("the alias is the game's row [{}]", i);
            }
        } catch (const std::exception& error) {
            refused = std::format("the game's rows could not be read ({})", error.what());
        }
    }
    say_essential(std::format("pass {} rows begin: row type=0x{:x} alias=0x{:x} back@{} alias copy {} ms={}", pass.name, row_type, named,
        back ? std::format("+0x{:x}", back->offset) : std::string("none"), refused.empty() ? std::string("into row two") : "refused: " + refused,
        score_probe::now_ms()));
    std::vector<std::byte> items;
    for (std::size_t i = 0; i < row_names.size(); ++i) {
        auto row = create(p, c, row_type);
        pass.row_models.push_back(row);
        const auto created = bytes_of(c, row);
        const bool copied = i == 1 && refused.empty();
        if (copied) {
            c.copy(row, named);
            const auto field = c.field(row, back->hash);
            if (read<std::uint64_t>(c.address(field)) != at_of<std::uint64_t>(created, back->offset)) c.publish(field, created.data() + back->offset);
        }
        label(c, row, corner::trick_row_name, std::string(row_names[i]));
        const auto name_label = c.field(row, corner::trick_row_name);
        const auto label_bytes = bytes_of(c, name_label);
        auto item = make_item(p, c, row_key + static_cast<std::uint32_t>(i), 0, Widget{p.row_blueprint, {0, row.handle}});
        pass.row_items.push_back(item);
        std::vector<std::byte> bytes(menu_data::stack_item.size);
        require(memory::read_bytes(c.address(item), bytes.data(), bytes.size()), "our row item is unavailable");
        items.insert(items.end(), bytes.begin(), bytes.end());
        say(std::format("pass {} row {} \"{}\" model=0x{:x} source={} label={}", pass.name, i, row_names[i], row.handle, copied ? "alias" : "create",
            hex_of(label_bytes.data(), std::min<std::size_t>(label_bytes.size(), 0x68))));
    }
    c.array(c.path(pass.model, {corner::trick_list, corner::stack_items}), items, static_cast<unsigned>(row_names.size()));
    say_essential(std::format("pass {} rows in: {} ms={}", pass.name, row_names.size(), score_probe::now_ms()));
}

// Ours out of the stacks it is in (and FullAspectRatioStack's budget back); a take-out that finds
// nothing of ours counts as done.
void take_out(Probe& p, const Context& c, Pass& pass, std::string_view why) {
    std::string said;
    if (pass.anchor.handle && c.type_of(pass.anchor.handle) == pass.anchor.type)
        c.set_if_changed(c.field(pass.anchor, corner::anchor_widget), Widget{});
    if (pass.item_in) {
        const auto stack = stack_of(p, pass);
        if (stack.handle && c.type_of(stack.handle) == stack.type) {
            const bool took = remove(p, c, stack, key_of(pass), most_of(pass));
            said += took ? " item out" : " item was not in";
        } else said += " item's stack gone";
        pass.item_in = false;
    }
    if (pass.budget_held) {
        if (p.full_stack.handle && c.type_of(p.full_stack.handle) == p.full_stack.type) {
            const auto limit = c.field(p.full_stack, corner::stack_max_active);
            const auto live = read<std::int32_t>(c.address(limit));
            if (live == pass.budget_published) c.set(limit, pass.budget_original);
            said += std::format(" max_active {} -> {}", live, live == pass.budget_published ? pass.budget_original : live);
        }
        pass.budget_held = false;
    }
    if (pass.cover_in) {
        if (p.dpad_stack.handle && c.type_of(p.dpad_stack.handle) == p.dpad_stack.type)
            said += remove(p, c, p.dpad_stack, cover_key, dpad_most_items) ? " cover out" : " cover was not in";
        pass.cover_in = false;
    }
    pass.stage = Stage::removed;
    pass.removed_ms = score_probe::now_ms();
    say_essential(std::format("pass {} out ({}):{} ms={}", pass.name, why, said, pass.removed_ms));
    const auto stack = stack_of(p, pass);
    if (stack.handle && c.type_of(stack.handle) == stack.type) say_essential(std::format("pass {} after: {}", pass.name, items_line(p, c, stack, most_of(pass))));
    if (pass.route == Route::full && p.dpad_stack.handle && c.type_of(p.dpad_stack.handle) == p.dpad_stack.type)
        say_essential(std::format("pass {} d-pad stack: {}", pass.name, items_line(p, c, p.dpad_stack, dpad_most_items)));
}
// Our models destroyed once a scan of their stacks finds nothing of ours (models first, then their
// items and rows), as the SDK destroys its own.
bool destroy_all(Probe& p, const Context& c, Pass& pass) {
    const auto stack = stack_of(p, pass);
    if (present(p, c, stack, key_of(pass), most_of(pass)) || (pass.route == Route::full && present(p, c, p.dpad_stack, cover_key, dpad_most_items))) {
        say(std::format("pass {} not destroyed yet: ours is still in a stack; taken out again", pass.name));
        pass.item_in = true;
        pass.cover_in = pass.route == Route::full;
        take_out(p, c, pass, "found again");
        return false;
    }
    own_roots[pass.slot].store(0, std::memory_order_release);
    const auto model = pass.model.handle;
    destroy(c, pass.anchor);
    destroy(c, pass.model);
    destroy(c, pass.item);
    destroy(c, pass.cover);
    for (auto& v : pass.row_items) destroy(c, v);
    for (auto& v : pass.row_models) destroy(c, v);
    pass.row_items.clear();
    pass.row_models.clear();
    pass.stage = Stage::done;
    say_essential(std::format("pass {} destroyed: model 0x{:x} and its item, anchor, cover and rows ms={}", pass.name, model, score_probe::now_ms()));
    return true;
}

// ---- Watching, while a pass is live (`t`: ms after the pass's time). The window, every tick, is the
// pad's jump (+14 to +18.5 s) and any other time a line of the game's is on while ours is in.
void watch(Probe& p, const Context& c, Pass& pass, std::int64_t t, std::int64_t now) {
    const auto dpad = items_of(c, p.dpad_stack, dpad_most_items);
    const bool line_on = read<std::uint8_t>(c.address(c.field(p.game_root, corner::hud_widget_active))) != 0 || game_score_item(p, dpad) < dpad.count;
    const bool window = (t >= jump_from && t < jump_to) || line_on;
    auto& lines = window ? pass.window_lines : pass.diff_lines;
    auto& capped = window ? pass.window_capped : pass.diff_capped;
    const unsigned most = window ? most_window_lines : most_diff_lines;
    const auto said = [&](std::string line) {
        if (lines >= most) {
            if (!std::exchange(capped, true)) say(std::format("pass {} {} lines capped at {}", pass.name, window ? "window" : "diff", most));
            return;
        }
        ++lines;
        say(line);
    };
    // Our model, against the last tick (our own writes re-take the copy).
    if (pass.model.handle) {
        const auto mine = bytes_of(c, pass.model);
        if (!pass.mine.empty() && mine != pass.mine) {
            unsigned n{};
            const auto d = diff(p.root_leaves, pass.mine, mine, &n);
            said(std::format("pass {} ours changed t={} ms={} fields={}:{}", pass.name, t, now, n, d));
        }
        pass.mine = mine;
    }
    // Our item in its stack, and the stack's own fields.
    const auto stack = stack_of(p, pass);
    const auto s = items_of(c, stack, most_of(pass));
    const auto index = find_key(s, p.layout, key_of(pass));
    const auto item = index < s.count ? s.item(index) : Bytes{};
    if (item != pass.item_bytes) {
        if (item.empty()) said(std::format("pass {} our item is not in its stack t={} ms={}", pass.name, t, now));
        else if (pass.item_bytes.empty()) said(std::format("pass {} our item read at [{}] t={} ms={}", pass.name, index, t, now));
        else said(std::format("pass {} our item changed at [{}] t={} ms={}:{}", pass.name, index, t, now, diff(p.item_leaves, pass.item_bytes, item)));
        pass.item_bytes = item;
    }
    const auto stack_now = bytes_of(c, stack);
    if (!pass.stack_bytes.empty() && stack_now != pass.stack_bytes)
        said(std::format("pass {} stack changed t={} ms={}:{}", pass.name, t, now, diff(p.stack_leaves, pass.stack_bytes, stack_now)));
    pass.stack_bytes = stack_now;
    if (!window) return;
    // The jump: the game's root against the last tick, and the game's own score item.
    const auto game = bytes_of(c, p.game_root);
    if (!pass.game_bytes.empty() && game != pass.game_bytes) {
        unsigned n{};
        const auto d = diff(p.root_leaves, pass.game_bytes, game, &n);
        said(std::format("pass {} game root changed t={} ms={} {} fields={}:{}", pass.name, t, now, physics(), n, d));
    }
    pass.game_bytes = game;
    Bytes game_item;
    std::uint32_t game_key{};
    if (const auto i = game_score_item(p, dpad); i < dpad.count) {
        const auto widget = at_of<Widget>(dpad.bytes, std::size_t{i} * dpad.stride + p.layout.content);
        game_item = dpad.item(i);
        game_key = at_of<std::uint32_t>(dpad.bytes, std::size_t{i} * dpad.stride + p.layout.key);
        if (pass.game_item_bytes.empty() || game_key != pass.game_item_key)
            said(std::format("pass {} the game's score item at [{}] key=0x{:08x} data=0x{:x} t={} ms={}; d-pad stack: {}", pass.name, i, game_key,
                widget.data.handle, t, now, items_line(p, c, p.dpad_stack, dpad_most_items)));
        else if (game_item != pass.game_item_bytes)
            said(std::format("pass {} the game's score item changed at [{}] t={} ms={}:{}", pass.name, i, t, now, diff(p.item_leaves, pass.game_item_bytes, game_item)));
    }
    if (game_item.empty() && !pass.game_item_bytes.empty()) said(std::format("pass {} the game's score item is out t={} ms={}", pass.name, t, now));
    pass.game_item_bytes = std::move(game_item);
    pass.game_item_key = game_key;
}

// The pass's moments due by `since` (ms after it began).
void moment(Probe& p, const Context& c, Pass& pass, std::int64_t since, std::int64_t local, std::int64_t now) {
    while (pass.moments_done < moment_at.size() && since >= moment_at[pass.moments_done]) {
        const auto second = moment_at[pass.moments_done++] / 1000;
        const auto tag = std::format("{}_{}", pass.name, second);
        say_essential(std::format("moment {} t={} local={} ms={} {}", tag, since, local, now, physics()));
        try {
            say_essential(std::format("moment {} d-pad stack: {}", tag, items_line(p, c, p.dpad_stack, dpad_most_items)));
            if (pass.route == Route::full) say_essential(std::format("moment {} full stack: {}", tag, items_line(p, c, p.full_stack, full_most_items)));
            if (pass.model.handle && c.type_of(pass.model.handle) == pass.model.type) {
                const auto ours = bytes_of(c, pass.model), game = bytes_of(c, p.game_root);
                unsigned n{};
                const auto d = diff(p.root_leaves, game, ours, &n);
                say(std::format("moment {} ours vs the game root: {} fields differ:{}", tag, n, d));
            }
        } catch (const std::exception& error) {
            say_error(p, "a moment's reading", error.what());
        }
        score_probe::queue_moment_dumps("p2_" + tag);
    }
}

// One pass's step this tick (`t`: ms after go; `local`: after the pass's time; `since`: after it began).
void run_pass(Probe& p, const Context& c, Pass& pass, std::int64_t t, std::int64_t now, const std::string& why_not) {
    const auto local = t - pass.at;
    if (pass.stage == Stage::done || pass.stage == Stage::skipped || local < 0) return;
    if (pass.stage == Stage::waiting) {
        // Found afresh for each pass; then only checked, while it waits.
        auto why = why_not;
        if (why.empty()) {
            if (!pass.found || !game_found(p, c)) {
                find_game(p, c);
                pass.found = true;
            }
            if (const auto on = game_line(p, c); !on.empty()) why = "the game's line is on:" + on;
        }
        if (!why.empty()) {
            if (local >= begin_patience) {
                pass.stage = Stage::skipped;
                say_essential(std::format("pass {} skipped: {} t={} ms={}", pass.name, why, local, now));
            } else if (why != pass.wait_said) {
                say_essential(std::format("pass {} waits: {} t={} ms={}", pass.name, why, local, now));
                pass.wait_said = why;
            }
            return;
        }
        pass.began = local;
        say_essential(std::format("pass {} begins t={} ms={} {} route={} game_root=0x{:x}{}", pass.name, local, now, physics(),
            pass.route == Route::dpad ? "DpadScoringStack" : "FullAspectRatioStack", p.game_root.handle,
            p.game_root.handle == p.armed_root ? "" : std::format(" (armed with 0x{:x})", p.armed_root)));
        pass.stage = Stage::live;
        make_model(p, c, pass);
        write_values(c, pass);
        say_essential(std::format("pass {} values written: BigNumber \"1234\", LineNumber 4321, MultiplierText \"2.5\", Multiplier 2.5, LineTimer 0.75, "
                                  "Fill 0.5, SequenceDescriptor \"PROBE BANNER\", SequenceState 1, HudWidgetActive 1",
            pass.name));
        if (pass.route == Route::dpad) push_dpad(p, c, pass);
        else push_full(p, c, pass, now);
        pass.mine = bytes_of(c, pass.model);
        pass.item_bytes.clear();
        pass.stack_bytes.clear();
        pass.game_bytes.clear();
        pass.game_item_bytes.clear();
        return;
    }
    const auto since = local - pass.began;
    if (pass.stage == Stage::live) {
        if (!why_not.empty()) {
            take_out(p, c, pass, why_not);
            return;
        }
        if (pass.route == Route::full) reveal_full(p, c, pass, now);
        if (!pass.rows_tried && since >= rows_at) {
            pass.rows_tried = true;
            try {
                write_rows(p, c, pass);
            } catch (const std::exception& error) {
                say_error(p, std::format("pass {} rows", pass.name), error.what());
            }
            pass.mine = bytes_of(c, pass.model); // (our own writes are not changes to watch)
        }
        watch(p, c, pass, local, now);
        moment(p, c, pass, since, local, now);
        if (since >= remove_at) take_out(p, c, pass, "its time");
        return;
    }
    // Removed: the +21 s moment (ours out; the game's item from the pad's jump may still be in, and
    // the d-pad hidden with it: the after moments show it back), then ours are destroyed.
    moment(p, c, pass, since, local, now);
    if (since >= destroy_at && now - pass.removed_ms >= 500) (void)destroy_all(p, c, pass);
}

// The game root against its go-1 s copy, live fields left out, with its own moment: the runner's
// screenshot "p2-<tag>" and the score probe's dumps "p2_<tag>", once the game's line and its item
// are gone (or at most after_patience late), so the d-pad shows back.
void compare(Probe& p, const Context& c, std::string_view tag, std::int64_t t, std::int64_t now, const std::string& line_on) {
    say_essential(std::format("moment {} t={} ms={} {} game_line={}", tag, t, now, physics(), line_on.empty() ? std::string(" none") : line_on));
    try {
        say_essential(std::format("moment {} d-pad stack: {}", tag, items_line(p, c, p.dpad_stack, dpad_most_items)));
        say_essential(std::format("moment {} full stack: {}", tag, items_line(p, c, p.full_stack, full_most_items)));
    } catch (const std::exception& error) {
        say_error(p, "an after moment's reading", error.what());
    }
    score_probe::queue_moment_dumps(std::format("p2_{}", tag));
    const auto now_bytes = bytes_of(c, p.game_root);
    const auto hash = fnv(now_bytes, p.live_byte);
    unsigned differing{}, skipped{};
    const auto d = diff(p.root_leaves, p.before, now_bytes, &differing, &p.live_leaf, &skipped);
    const bool same_root = p.game_root.handle == p.armed_root;
    say_essential(std::format("{} game root {}: hash before=0x{:016x} now=0x{:016x}, {} fields differ{}{}; {} live fields left out differ; handle=0x{:x}{} ms={}",
        tag, !same_root ? "NOT THE ONE ARMED" : hash == p.before_hash && !differing ? "EQUAL" : "DIFFERENT", p.before_hash, hash, differing,
        differing ? ":" : "", d, skipped, p.game_root.handle, same_root ? std::string() : std::format(" (armed with 0x{:x})", p.armed_root), score_probe::now_ms()));
}

void arm(Probe& p, const Context& c, std::int64_t now, std::string why_not) {
    // Armed only with the game idle, so the before copy holds no line of the game's.
    bool line{};
    if (why_not.empty()) {
        try {
            find_game(p, c);
            if (const auto on = game_line(p, c); !on.empty()) {
                why_not = "the game's line is on:" + on;
                line = true;
            }
        } catch (const std::exception& error) {
            why_not = error.what();
        }
    }
    if (!why_not.empty()) {
        if (why_not != p.refused_said) say_essential(std::format("not yet: {} ms={}", why_not, now));
        p.refused_said = why_not;
        if (now - p.flag_ms > (line ? line_patience : arm_patience)) {
            p.gave_up = true;
            say_essential(std::format("gave up {} ms after the flag: {}", now - p.flag_ms, why_not));
        }
        return;
    }
    p.before = bytes_of(c, p.game_root);
    p.before_hash = fnv(p.before, p.live_byte);
    p.armed_root = p.game_root.handle;
    p.go_ms = now + arm_lead;
    p.armed = true;
    unsigned live{};
    for (const bool b : p.live_leaf) live += b ? 1 : 0;
    say_essential(std::format("armed ms={} flag_ms={} go_ms={} {} game_root=0x{:x} type=0x{:x} size={} hud_root=0x{:x} dpad_stack=0x{:x} full_stack=0x{:x} "
                              "score_widget=0x{:x} row_widget=0x{:x} anchored_widget=0x{:x} d-pad transition={} root leaves={} live={} before_hash=0x{:016x} "
                              "game line: none",
        now, p.flag_ms, p.go_ms, physics(), p.game_root.handle, p.game_root.type, menu_data::size(p.game_root.type), p.hud_root.handle, p.dpad_stack.handle,
        p.full_stack.handle, p.score_blueprint, p.row_blueprint, p.anchored_blueprint, hex_of(p.dpad_transition.data(), p.dpad_transition.size()),
        p.root_leaves.size(), live, p.before_hash));
    say_essential(std::format("armed d-pad stack: {}", items_line(p, c, p.dpad_stack, dpad_most_items)));
    say_essential(std::format("armed full stack: {}", items_line(p, c, p.full_stack, full_most_items)));
    // The live set, said once so a reader knows what the before and after leave out.
    std::string left_out;
    for (std::size_t i = 0; i < p.root_leaves.size(); ++i)
        if (p.live_leaf[i]) left_out += std::format(" {}@+0x{:x}", p.root_leaves[i].name, p.root_leaves[i].offset);
    say(std::format("live fields left out of the before and after:{}", left_out));
}

bool holds_anything(const Probe& p) {
    return std::any_of(p.passes.begin(), p.passes.end(), [](const Pass& pass) { return pass.stage == Stage::live || pass.stage == Stage::removed; });
}
// P2 is over for this launch: the registry or the level took everything of ours (nothing is destroyed
// through another registry), and what it found of the game's (roots, stacks, the widgets' blueprints,
// the d-pad item's Transition, the before copy) is the old level's, whose handles the next may reuse.
void forget(Probe& p, std::string_view why) {
    for (auto& pass : p.passes) {
        if (pass.stage == Stage::live || pass.stage == Stage::removed || pass.stage == Stage::waiting) pass.stage = Stage::done;
        pass.model = pass.item = pass.anchor = pass.cover = {};
        pass.row_items.clear();
        pass.row_models.clear();
        pass.item_in = pass.cover_in = pass.budget_held = pass.found = false;
    }
    for (auto& own : own_roots) own.store(0, std::memory_order_release);
    p.game_root = p.hud_root = p.dpad_stack = p.full_stack = {};
    p.dpad_blueprint = p.score_blueprint = p.row_blueprint = p.anchored_blueprint = 0;
    p.dpad_transition.clear();
    p.before.clear();
    p.before_hash = p.armed_root = 0;
    p.stopped = true;
    say_essential(std::format("stopped: {} ms={}", why, score_probe::now_ms()));
}
bool over(const Probe& p) { return !p.flagged || p.stopped || p.finished || p.gave_up; }

void step(Probe& p, const Context& c, std::int64_t now, const std::string& why_not) {
    if (p.manager != c.manager) {
        // A new registry is a new level's UI: nothing found in the old one is used again.
        if (p.manager) {
            forget(p, holds_anything(p) ? "the UI model registry changed; ours went with the old one" : "the UI model registry changed");
            return;
        }
        p.manager = c.manager;
    }
    if (p.stopped || p.finished) return;
    if (!p.armed) {
        if (!p.gave_up) arm(p, c, now, why_not);
        return;
    }
    const auto t = now - p.go_ms;
    for (auto& pass : p.passes) {
        try {
            run_pass(p, c, pass, t, now, why_not);
        } catch (const std::exception& error) {
            say_error(p, std::format("pass {} t={}", pass.name, t - pass.at), error.what());
            pass.failed = true;
            if (pass.stage == Stage::live || pass.stage == Stage::waiting) {
                try {
                    take_out(p, c, pass, "an error");
                } catch (const std::exception& again) {
                    say_error(p, std::format("pass {} take-out", pass.name), again.what());
                    pass.stage = Stage::removed; // the scan before destroy takes it out again
                }
            }
        }
    }
    for (auto& after : p.afters) {
        if (after.done || t < after.at) continue;
        try {
            if (!game_found(p, c)) find_game(p, c);
            const auto line_on = game_line(p, c);
            const bool ours_in = p.passes[after.pass].stage == Stage::live;
            if ((!line_on.empty() || ours_in) && t < after.at + after_patience) continue;
            after.done = true;
            compare(p, c, after.tag, t, now, line_on);
        } catch (const std::exception& error) {
            after.done = true;
            say_error(p, std::format("comparing the game root ({})", after.tag), error.what());
        }
    }
    if (std::all_of(p.afters.begin(), p.afters.end(), [](const Probe::After& a) { return a.done; }) && !holds_anything(p)) {
        p.finished = true;
        say_essential(std::format("done ms={}", now));
    }
}
} // namespace

bool owns_model(std::uint64_t handle) noexcept {
    if (!handle) return false;
    for (const auto& own : own_roots)
        if (own.load(std::memory_order_acquire) == handle) return true;
    return false;
}

void go() noexcept {
    auto& p = probe();
    const auto now = score_probe::now_ms();
    if (p.flagged) {
        say_essential(std::format("p2_go again ignored ms={}", now));
        return;
    }
    p.flagged = true;
    p.flag_ms = now;
    say_essential(std::format("flag p2_go ms={}: go is 1 s after it is armed (on foot, the game idle); passes at go+0 (DpadScoringStack) and go+40 s "
                              "(FullAspectRatioStack), each once the game is idle; after moments and comparisons from go+35 s and go+70 s",
        now));
}

void tick(std::uintptr_t base, bool loading, bool transition) noexcept {
    auto& p = probe();
    try {
        if (over(p) || !base) return;
        p.base = base;
        const auto now = score_probe::now_ms();
        // A load, or a native transition once armed, ends P2 (before_level_load has normally ended it
        // already, with ours destroyed); before it is armed a transition only holds the arming back.
        if (loading || (transition && p.armed)) {
            const bool held = holds_anything(p);
            forget(p, std::format("{}{}", loading ? "a load began" : "a native level transition began",
                          held ? " with ours in (prepare_native_menu_level_load did not run first)" : ""));
            return;
        }
        const auto why_not = refusal(base, transition); // (outside the model lock)
        const ui::OwnUiWrites own_writes;               // the trick feed ignores what we write
        with_ui_models(base, [&](const Context& c) { step(p, c, now, why_not); });
    } catch (const std::exception& error) {
        say_error(p, "a tick", error.what());
    } catch (...) {
        say_error(p, "a tick", "unknown");
    }
}

void before_level_load(std::uintptr_t base) noexcept {
    auto& p = probe();
    // Once flagged, a level change ends P2 whether or not anything of ours is in (forget).
    if (over(p)) return;
    const bool held = holds_anything(p);
    if (held) {
        try {
            const ui::OwnUiWrites own_writes;
            with_ui_models(base, [&](const Context& c) {
                if (c.manager != p.manager) return;
                for (auto& pass : p.passes) {
                    if (pass.stage != Stage::live && pass.stage != Stage::removed) continue;
                    try {
                        if (pass.stage == Stage::live) take_out(p, c, pass, "a map load");
                        (void)destroy_all(p, c, pass);
                    } catch (const std::exception& error) {
                        say_error(p, std::format("pass {} before a map load", pass.name), error.what());
                    }
                }
            });
        } catch (const std::exception& error) {
            say_error(p, "before a map load", error.what());
        } catch (...) {}
    }
    forget(p, held ? "a map load" : "a map load (nothing of ours was in)");
}
} // namespace dingosdk::score_p2_probe
