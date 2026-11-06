#include "score_probe.h"
#include "hud_corner.h"
#include "score_p2_probe.h"
#include "Extension/Skater/trick_feed.h"
#include "Extension/Trainer/trainer.h"
#include "Extension/UI/NativeMenu/native_menu_data.h"
#include "Extension/UI/NativeMenu/native_menu_dump.h"
#include "Engine/Core/Log/logging.h"
#include "Engine/Core/Platform/memory.h"
#include "Engine/Core/Platform/path_text.h"
#include "Engine/Game/Abi/native_data.h"
#include "Engine/Game/Build/addresses.h"
#include "Engine/Game/Build/20260929/engine.h"
#include "Engine/Game/Build/20260929/hud_corner.h"
#include "Engine/Game/Build/20260929/native_party.h"
#include <Windows.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cstring>
#include <filesystem>
#include <format>
#include <optional>
#include <set>
#include <string>
#include <system_error>
#include <utility>
#include <vector>

// The score probe (score_probe.h). It reads the game's models with menu_data's Context under
// game::ModelWriteLock and copies their bytes with memory::peek; it calls nothing that writes.
namespace dingosdk::score_probe {
namespace {
namespace corner = addr::hud_corner;
namespace menu_data = multiplayer::menu_data;
using Address = std::uintptr_t;
using menu_data::read;

// ---- The log: 8000 lines in all, said once when that is reached.
constexpr unsigned most_lines = 8000, most_ordinary = 7400, most_taps = 3000;
std::atomic<unsigned> lines_said{0}, taps_said{0};
std::atomic<bool> ordinary_capped{false}, all_capped{false}, taps_capped{false};
std::atomic<std::uint64_t> line_score_handle{0};

void write_line(std::string_view line) noexcept {
    try {
        std::string text("SCORE_PROBE ");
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
} // namespace

std::int64_t now_ms() noexcept {
    static const std::int64_t frequency = [] {
        LARGE_INTEGER value{};
        QueryPerformanceFrequency(&value);
        return value.QuadPart > 0 ? value.QuadPart : 1;
    }();
    LARGE_INTEGER counter{};
    QueryPerformanceCounter(&counter);
    return counter.QuadPart / frequency * 1000 + counter.QuadPart % frequency * 1000 / frequency;
}
void say_essential(std::string_view line) noexcept {
    if (take_line(most_lines)) {
        write_line(line);
        return;
    }
    if (!all_capped.exchange(true)) write_line("cap reached: 8000 lines, the probe says nothing more");
}
void say(std::string_view line) noexcept {
    if (take_line(most_ordinary)) {
        write_line(line);
        return;
    }
    if (!ordinary_capped.exchange(true)) write_line("cap reached: 7400 lines, only moments, dumps and binds are said now (to 8000)");
}
void say_tap(std::string_view line) noexcept {
    if (taps_said.fetch_add(1, std::memory_order_relaxed) < most_taps) {
        say(line);
        return;
    }
    if (!taps_capped.exchange(true)) write_line("cap reached: 3000 tap lines, the trick feed's writes are not said any more");
}
std::uint64_t game_line_score_handle() noexcept { return line_score_handle.load(std::memory_order_acquire); }

namespace {
// ---- What the probe knows of the score HUD (score_hud.cpp, hud_corner.h, throwdown_menu.cpp).
constexpr std::uint32_t line_score = 0x40bff667, sequence_state = 0x7f3e74e7, multiplier = 0x6a41d8c6;
constexpr std::uint32_t sequence_header = 0xb3e9db3c, sequence_descriptor = 0xe8264626;
constexpr std::uint32_t label_schema = 0xbfe23948, label_text = 0x4d8e01b9; // LabelViewModel and its Text
// Value kinds as named_settings.cpp decodes them: 8 Enum, 10 Boolean, 15 Int32, 16 Uint32, 19 Float32. The
// integers between (11 to 17) are taken as signed for odd kinds and unsigned for even ones, as 15 and 16 are,
// and 20 as Float64; each line says the kind, so a wrong guess can be read again from the bytes' size.
constexpr unsigned kind_structure = 2, kind_array = 4, kind_text = 7, kind_enum = 8, kind_bool = 10, kind_float = 19, kind_double = 20;
constexpr bool integer_kind(unsigned kind) { return kind >= 11 && kind <= 17; }
constexpr bool float_kind(unsigned kind) { return kind == kind_float || kind == kind_double; }
struct Known {
    std::uint32_t hash;
    std::string_view name;
};
constexpr std::array<Known, 11> known{{
    {line_score, "LineScore"},
    {0xaf6e13b9, "IsSlam"},
    {multiplier, "Multiplier"},
    {0x7aab675c, "ActionActive"},
    {sequence_header, "SequenceHeader"},
    {sequence_descriptor, "SequenceDescriptor"},
    {sequence_state, "SequenceState"},
    {0xbd9da937, "LineTimer"},
    {corner::hud_widget_active, "HudWidgetActive"},
    {corner::extra_info_style, "ScoringWidgetExtraInfoStyle"},
    {label_text, "Text"},
}};
std::string name_of(std::uint32_t hash) {
    for (const auto& k : known)
        if (k.hash == hash) return std::string(k.name);
    return std::format("0x{:08x}", hash);
}

// ---- Reading types and values.
std::uint32_t schema_of(Address type) { return read<std::uint32_t>(read<Address>(type)); }
std::string schema_text(Address type) {
    try {
        return std::format("0x{:08x}", schema_of(type));
    } catch (const std::exception&) {
        return "?";
    }
}
struct Member {
    unsigned index{};
    std::uint32_t hash{};
    std::uint32_t offset{};
    Address type{};
    unsigned size{}, kind{};
};
// A structure type's members, as the model's type data lists them (24-byte entries at meta+0x60,
// their count at meta+0x2a, as Context::member reads them).
std::vector<Member> members_of(Address type) {
    std::vector<Member> out;
    if (!type || menu_data::kind(type) != kind_structure) return out;
    const auto meta = read<Address>(type);
    const auto count = read<std::uint16_t>(meta + 0x2a);
    if (count > 128) return out;
    const auto fields = read<Address>(meta + 0x60);
    for (unsigned i = 0; i < count; ++i) {
        const auto entry = fields + i * 24ULL;
        Member m{i, read<std::uint32_t>(entry), read<std::uint16_t>(entry + 8), read<Address>(entry + 16)};
        if (!m.type) continue;
        try {
            m.kind = menu_data::kind(m.type);
            m.size = menu_data::size(m.type);
        } catch (const std::exception&) {}
        out.push_back(m);
    }
    return out;
}
Address element_of(Address array_type) { return read<Address>(read<Address>(array_type) + 0x30); }

// Text for the log: quotes and what is not printable ASCII escaped.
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
// A CString's text, quoted, at most 200 characters ("null" for none).
std::string text_at(Address pointer) {
    if (!pointer) return "null";
    std::array<char, 201> text{};
    const auto length = memory::peek_cstring(pointer, text.data(), text.size());
    if (length >= 0) return '"' + escaped(std::string_view(text.data(), static_cast<std::size_t>(length))) + '"';
    if (memory::peek_bytes(pointer, text.data(), 200)) return '"' + escaped(std::string_view(text.data(), 200)) + "...\"";
    return std::format("unreadable@0x{:x}", pointer);
}
std::string hex_of(const unsigned char* bytes, unsigned size) {
    std::string out = "0x";
    for (unsigned i = 0; i < size; ++i) out += std::format("{:02x}", unsigned{bytes[i]});
    return out;
}
// A whole number of 1, 2, 4 or 8 bytes, signed or not.
std::string whole_text(bool is_signed, unsigned size, const unsigned char* bytes) {
    std::uint64_t raw{};
    std::memcpy(&raw, bytes, size);
    if (!is_signed) return std::to_string(raw);
    const unsigned shift = 64 - size * 8;
    return std::to_string(static_cast<std::int64_t>(raw << shift) >> shift);
}
// A kind 8 (enum), 10 (bool), 11 to 17 (integers), 19 or 20 (floats) value as the log says it.
std::string scalar_text(unsigned kind, unsigned size, const unsigned char* bytes) {
    if (kind == kind_bool && size == 1) return bytes[0] == 0 ? "false" : bytes[0] == 1 ? "true" : std::format("bool:{}", unsigned{bytes[0]});
    if (float_kind(kind) && size == 4) {
        float value{};
        std::memcpy(&value, bytes, 4);
        return std::format("{:.6g}", value);
    }
    if (float_kind(kind) && size == 8) {
        double value{};
        std::memcpy(&value, bytes, 8);
        return std::format("{:.9g}", value);
    }
    const bool whole = kind == kind_enum || integer_kind(kind);
    if (whole && (size == 1 || size == 2 || size == 4 || size == 8)) return whole_text(kind == kind_enum || kind % 2 == 1, size, bytes);
    return hex_of(bytes, size);
}
std::string asset_name(Address asset) {
    if (!asset) return {};
    try {
        return escaped(menu_data::string(read<Address>(asset + 0x18), 256));
    } catch (const std::exception&) {
        return "<unreadable>";
    }
}
std::string record_name(Address record) {
    if (!record) return {};
    try {
        return escaped(menu_data::string(read<Address>(record + 0x28), 192));
    } catch (const std::exception&) {
        return "<unreadable>";
    }
}

// The skater's physics state for each line, read once a tick when a line needs it.
struct Physics {
    std::optional<std::string> text;
    const std::string& get() {
        if (!text) {
            const auto t = trainer::telemetry();
            text = t.skater ? std::format("phys={} speed={:.2f} air={}", t.physics_state, t.speed, t.airborne ? 1 : 0) : std::string("phys=none");
        }
        return *text;
    }
};

// native_party.h's model_record, which the trick feed uses too, once its bytes are this build's.
using ModelRecord = Address (*)(Address manager, std::uint64_t handle, std::uint8_t flag);
ModelRecord model_record(Address base) noexcept {
    static const ModelRecord found = [base]() -> ModelRecord {
        for (const auto& contract : addr::native_party::native_party_contracts) {
            if (contract.rva != addr::native_party::model_record) continue;
            std::array<unsigned char, 32> code{};
            if (memory::peek(base + contract.rva, code) && code == contract.bytes) return reinterpret_cast<ModelRecord>(base + contract.rva);
        }
        return nullptr;
    }();
    return found;
}
Address record_of(const menu_data::Context& context, std::uint64_t handle) {
    const auto lookup = model_record(context.base);
    return lookup && handle ? lookup(context.manager, handle, 0) : 0;
}

// ---- A watched value of the game's ScoringHUDViewModel root.
enum class How { scalar, text, array, label };
struct Watch {
    How how{};
    std::string name;
    std::uint32_t hash{};
    std::uint32_t offset{}; // in the root's value
    unsigned size{}, kind{};
    bool text_member{};          // a label: its Text, found by the member's hash, ...
    std::uint32_t text_offset{}; // ... here in the root
    bool said{};
    std::string said_key, said_text, said_text2;
    std::int64_t said_ms{};
    unsigned changes{};
    // Changes held back by the limits below since the last line: how many, and when the first came;
    // and the value of the last tick, with when it first read so.
    std::string seen_key;
    std::int64_t seen_ms{};
    unsigned held{};
    std::int64_t held_since{};
};
struct Reading {
    std::string key, text, text2;
};
Address pointer_in(const std::vector<unsigned char>& root, std::uint32_t offset) {
    Address value{};
    std::memcpy(&value, root.data() + offset, sizeof value);
    return value;
}
Reading reading(const Watch& w, const std::vector<unsigned char>& root) {
    Reading r;
    switch (w.how) {
    case How::scalar:
        r.key.assign(reinterpret_cast<const char*>(root.data() + w.offset), w.size);
        r.text = scalar_text(w.kind, w.size, root.data() + w.offset);
        break;
    case How::text:
        r.text = text_at(pointer_in(root, w.offset));
        r.key = r.text;
        break;
    case How::array: {
        const auto at = pointer_in(root, w.offset);
        std::uint32_t count{};
        r.text = !at ? "0" : memory::peek(at - 4, count) ? std::to_string(count & 0x7fffffffU) : std::string("unreadable");
        r.key = r.text;
        break;
    }
    case How::label:
        r.text = w.text_member ? text_at(pointer_in(root, w.text_offset)) : std::string("missing");
        r.text2 = text_at(pointer_in(root, w.offset)); // the old rule: Text taken as the first 8 bytes
        r.key = r.text + '\n' + r.text2;
        break;
    }
    return r;
}
float float_in(const std::string& key) {
    float value{};
    if (key.size() == sizeof value) std::memcpy(&value, key.data(), sizeof value);
    return value;
}
// Whether a change is said now. A float said at most every 250 ms (a timer runs down every tick),
// except from or to 0 (a line starting or ending), and except LineScore and Multiplier, whose every
// step is wanted to the tick (when a trick banks, and a multiplier rise rescaling the line); any field
// after 200 changes every 2 s. What is held back is counted on the next line said (read_score).
bool said_now(const Watch& w, const Reading& r, std::int64_t now) {
    if (!w.said) return true;
    if (w.changes >= 200) return now - w.said_ms >= 2000;
    if (w.how != How::scalar || w.kind != kind_float || w.size != 4) return true;
    if (w.hash == line_score || w.hash == multiplier) return true;
    if (float_in(w.said_key) == 0 || float_in(r.key) == 0) return true;
    return now - w.said_ms >= 250;
}

// ---- HudViewModel's DpadScoringStack, in each root that has it.
struct ItemLayout {
    bool ready{};
    unsigned stride{};
    std::uint32_t key{}, priority{}, transition{}, content{};
    unsigned transition_size{}, transition_kind{};
};
struct StackWatch {
    unsigned root{};
    menu_data::Value model, stack, items;
    ItemLayout layout;
    bool said{};
    std::string said_key;
    unsigned count{}, changes{};
    std::int64_t said_ms{};
};

// ---- Moments, when the probe queues dumps on its own.
constexpr std::array<std::string_view, 4> moment_names{"m3", "m4", "m5", "m6"};
enum Moment : unsigned { m3, m4, m5, m6 };
constexpr unsigned most_moments = 6;
struct Pending {
    Moment moment{};
    unsigned n{};
    std::int64_t due{};
};

struct Probe {
    bool started{}, was_loading{};
    Address base{}, manager{};
    std::int64_t next_scan{}, next_stack_scan{};
    unsigned errors_said{}, bind_failures_said{};
    // ScoringHUDViewModel
    menu_data::Value score;
    unsigned score_size{};
    std::vector<Watch> watches;
    std::vector<unsigned char> buffer;
    std::optional<std::uint32_t> line_score_at, sequence_state_at;
    std::set<Address> listed_types;
    bool have_last{};
    float last_line{};
    std::int32_t last_sequence{};
    // DpadScoringStack
    std::vector<StackWatch> stacks;
    bool content_listed{};
    std::string score_widget;
    bool asset_queued{};
    // moments and flags
    std::vector<Pending> pending;
    std::array<unsigned, 4> moments{};
    std::int64_t next_flag_poll{};
    std::filesystem::path flags;
    bool flags_unavailable_said{};
    std::set<std::wstring> flags_said;
    // the model write hook and the trick feed, which together run the feed's tap
    int hooked{-1}, feeding{-1};
};
Probe& probe() {
    static auto* value = new Probe;
    return *value;
}

// ---- Dumps.
void queue_dumps(Probe& p, const std::string& tag) {
    std::vector<std::string> wanted{std::format("0x{:08x}", corner::hud_view_schema), std::format("0x{:08x}", corner::score_view_schema)};
    const bool asset = !p.asset_queued && !p.score_widget.empty();
    if (asset) wanted.push_back("asset:" + p.score_widget);
    std::string dropped;
    for (const auto& what : wanted) {
        if (multiplayer::queue_tagged_ui_dump(what, tag)) {
            if (what.starts_with("asset:")) p.asset_queued = true;
        } else dropped += ' ' + what;
    }
    say_essential(std::format("dump {} queued", tag));
    if (!dropped.empty()) say_essential(std::format("dump {} dropped{}: the dump queue is full", tag, dropped));
}

void schedule(Probe& p, Moment moment, std::int64_t due) {
    if (p.moments[moment] >= most_moments) return;
    p.pending.push_back({moment, ++p.moments[moment], due});
}
bool waiting(const Probe& p, Moment moment) {
    return std::any_of(p.pending.begin(), p.pending.end(), [moment](const Pending& pending) { return pending.moment == moment; });
}
void run_moments(Probe& p, std::int64_t now) {
    std::vector<Pending> due;
    for (auto it = p.pending.begin(); it != p.pending.end();)
        if (it->due <= now) {
            due.push_back(*it);
            it = p.pending.erase(it);
        } else ++it;
    for (const auto& moment : due) {
        say_essential(std::format("moment {} n={} ms={}", moment_names[moment.moment], moment.n, now));
        queue_dumps(p, std::format("{}_{}", moment_names[moment.moment], moment.n));
        if (moment.moment == m5) schedule(p, m6, now + 6000);
    }
}
// The moments' edges, from the game's own values (first reading after a bind: none).
void edges(Probe& p, float line, std::int32_t sequence, std::int64_t now) {
    if (!p.have_last) {
        p.have_last = true;
    } else {
        if (p.last_sequence == 0 && sequence != 0 && !waiting(p, m3)) schedule(p, m3, now + 300);
        if (p.last_line <= 0.5f && line > 0.5f) schedule(p, m4, now);
        if (p.last_line > 0.5f && line <= 0.5f && !waiting(p, m5)) schedule(p, m5, now + 1000);
    }
    p.last_line = line;
    p.last_sequence = sequence;
}

// ---- Flags: "<tag>.flag" asks for the dumps under that tag.
bool valid_tag(const std::wstring& stem, std::string& tag) {
    if (stem.empty() || stem.size() > 24) return false;
    for (const auto c : stem) {
        if (!((c >= L'a' && c <= L'z') || (c >= L'0' && c <= L'9') || c == L'_' || c == L'-')) return false;
        tag += static_cast<char>(c);
    }
    return true;
}
void poll_flags(Probe& p, std::int64_t now) {
    if (now < p.next_flag_poll) return;
    p.next_flag_poll = now + 1000;
    std::error_code error;
    std::filesystem::directory_iterator it(p.flags, error);
    if (error) {
        if (!std::exchange(p.flags_unavailable_said, true))
            say_essential(std::format("flags {} unavailable: {}", path_utf8(p.flags), error.message()));
        return;
    }
    if (std::exchange(p.flags_unavailable_said, false)) say_essential(std::format("flags {} found", path_utf8(p.flags)));
    std::vector<std::pair<std::filesystem::path, std::string>> found;
    for (; it != std::filesystem::directory_iterator() && found.size() < 8; it.increment(error)) {
        if (error) break;
        const auto& path = it->path();
        if (path.extension() != L".flag") continue;
        std::error_code kind;
        if (!it->is_regular_file(kind) || kind) continue;
        std::string tag;
        if (!valid_tag(path.stem().wstring(), tag)) {
            if (p.flags_said.insert(path.filename().wstring()).second)
                say_essential(std::format("flag {} ignored: its tag is not [a-z0-9_-]{{1,24}}", path_utf8(path.filename())));
            continue;
        }
        found.emplace_back(path, std::move(tag));
    }
    for (const auto& [path, tag] : found) {
        std::error_code removed;
        if (!std::filesystem::remove(path, removed) || removed) {
            // (Still being written, perhaps: tried again in a second.)
            if (p.flags_said.insert(path.filename().wstring()).second)
                say_essential(std::format("flag {} could not be deleted yet: {}", path_utf8(path.filename()), removed.message()));
            continue;
        }
        queue_dumps(p, tag);
        if (tag == "p2_go") score_p2_probe::go(); // probe P2 (score_p2_probe.h)
    }
}

// ---- ScoringHUDViewModel: its members once, then each watched value.
void list_members(Probe& p, Address type) {
    if (p.listed_types.size() >= 3 || !p.listed_types.insert(type).second) return;
    unsigned lines = 0;
    const auto describe = [](const Member& m) {
        std::string text = std::format("hash=0x{:08x} name={} off=0x{:x} size={} kind={} schema={}", m.hash, name_of(m.hash), m.offset, m.size, m.kind,
            schema_text(m.type));
        if (m.kind == kind_array) {
            try {
                const auto element = element_of(m.type);
                text += std::format(" elem_schema={} elem_kind={} elem_size={}", schema_text(element), menu_data::kind(element), menu_data::size(element));
            } catch (const std::exception&) {
                text += " elem=?";
            }
        }
        return text;
    };
    const auto members = members_of(type);
    say(std::format("members of 0x{:08x}: {}", corner::score_view_schema, members.size()));
    for (const auto& m : members) {
        if (++lines > 1500) break;
        say(std::format("member {} {}", m.index, describe(m)));
        try {
            Address inner{};
            std::string suffix;
            if (m.kind == kind_structure) {
                inner = m.type;
                suffix = ".";
            } else if (m.kind == kind_array && menu_data::kind(element_of(m.type)) == kind_structure) {
                inner = element_of(m.type);
                suffix = "[].";
            }
            if (!inner) continue;
            for (const auto& sub : members_of(inner)) {
                if (++lines > 1500) break;
                say(std::format("member {}{}{} {} abs=0x{:x}", m.index, suffix, sub.index, describe(sub), suffix == "." ? m.offset + sub.offset : sub.offset));
            }
        } catch (const std::exception& error) {
            say(std::format("member {} inner unreadable: {}", m.index, error.what()));
        }
    }
}
bool watchable_scalar(const Member& m) {
    const bool scalar = m.kind == kind_enum || m.kind == kind_bool || integer_kind(m.kind) || float_kind(m.kind);
    return scalar && (m.size == 1 || m.size == 2 || m.size == 4 || m.size == 8);
}
void build_watches(Probe& p, Address type) {
    p.watches.clear();
    const auto fits = [&](std::uint32_t offset, unsigned size) { return offset + size <= p.score_size; };
    const auto add = [&](const Member& m, std::string name, std::uint32_t offset) {
        if (p.watches.size() >= 400) return;
        Watch w;
        w.name = std::move(name);
        w.hash = m.hash;
        w.offset = offset;
        w.size = m.size;
        w.kind = m.kind;
        if (watchable_scalar(m)) w.how = How::scalar;
        else if (m.kind == kind_text && m.size == 8) w.how = How::text;
        else if (m.kind == kind_array && m.size == 8) w.how = How::array;
        else return;
        if (fits(offset, w.size)) p.watches.push_back(std::move(w));
    };
    for (const auto& m : members_of(type)) {
        if (m.kind != kind_structure) {
            add(m, name_of(m.hash), m.offset);
            continue;
        }
        const auto inner = members_of(m.type);
        bool label = m.hash == sequence_header || m.hash == sequence_descriptor;
        try {
            label = label || schema_of(m.type) == label_schema;
        } catch (const std::exception&) {}
        if (label && fits(m.offset, 8)) {
            Watch w;
            w.how = How::label;
            w.name = name_of(m.hash);
            w.hash = m.hash;
            w.offset = m.offset;
            w.size = m.size;
            w.kind = m.kind;
            for (const auto& sub : inner)
                if (sub.hash == label_text && sub.kind == kind_text && fits(m.offset + sub.offset, 8)) {
                    w.text_member = true;
                    w.text_offset = m.offset + sub.offset;
                }
            say_essential(std::format("label {} hash=0x{:08x} off=0x{:x} size={} schema={} text@{} first8@+0x{:x}", w.name, w.hash, w.offset, w.size,
                schema_text(m.type), w.text_member ? std::format("+0x{:x}", w.text_offset) : std::string("missing"), w.offset));
            if (p.watches.size() < 400) p.watches.push_back(std::move(w));
        }
        for (const auto& sub : inner) {
            if (label && sub.hash == label_text) continue; // (said with the label)
            add(sub, name_of(m.hash) + '.' + name_of(sub.hash), m.offset + sub.offset);
        }
    }
}

void unbind_score(Probe& p) {
    p.score = {};
    p.watches.clear();
    p.line_score_at.reset();
    p.sequence_state_at.reset();
    p.have_last = false;
    line_score_handle.store(0, std::memory_order_release);
}
void bind_score(Probe& p, const menu_data::Context& context, const std::vector<menu_data::Root>& roots, std::int64_t now) {
    std::vector<menu_data::Value> models;
    for (const auto& root : roots)
        if (schema_of(root.model.type) == corner::score_view_schema && !score_p2_probe::owns_model(root.model.handle)) models.push_back(root.model);
    if (models.empty()) return;
    const auto model = models.front(); // the game's: nothing else makes one (P2's own are left out above)
    p.score_size = menu_data::size(model.type);
    std::uint64_t line_handle{};
    try {
        line_handle = context.field(model, line_score).handle;
    } catch (const std::exception&) {}
    for (const auto& m : members_of(model.type)) {
        if (m.hash == line_score && m.size == 4) p.line_score_at = m.offset;
        if (m.hash == sequence_state && m.size == 4) p.sequence_state_at = m.offset;
    }
    say_essential(std::format("bind score roots={} handle=0x{:x} type=0x{:x} size={} record=0x{:x} line_score_handle=0x{:x} line_score_record=0x{:x} "
                              "line_score@{} sequence_state@{} ms={}",
        models.size(), model.handle, model.type, p.score_size, record_of(context, model.handle), line_handle, record_of(context, line_handle),
        p.line_score_at ? std::format("+0x{:x}", *p.line_score_at) : std::string("missing"),
        p.sequence_state_at ? std::format("+0x{:x}", *p.sequence_state_at) : std::string("missing"), now));
    for (std::size_t i = 1; i < models.size(); ++i)
        say_essential(std::format("bind score other root handle=0x{:x} record=0x{:x}", models[i].handle, record_of(context, models[i].handle)));
    list_members(p, model.type);
    build_watches(p, model.type);
    say_essential(std::format("bind score watching {} values", p.watches.size()));
    p.score = model;
    p.have_last = false;
    line_score_handle.store(line_handle, std::memory_order_release);
}
void read_score(Probe& p, const menu_data::Context& context, std::int64_t now, Physics& physics) {
    const auto at = context.address(p.score);
    p.buffer.resize(p.score_size);
    menu_data::require(memory::peek_bytes(at, p.buffer.data(), p.buffer.size()), "the score model's value is unavailable");
    for (auto& w : p.watches) {
        auto r = reading(w, p.buffer);
        const bool fresh = !w.said || r.key != w.seen_key; // a value this tick that the last tick did not read
        if (fresh) {
            w.seen_key = r.key;
            w.seen_ms = now;
        }
        if (w.said && r.key == w.said_key && !w.held) continue; // (with changes held: back where it was said, still said)
        if (!said_now(w, r, now)) {
            if (fresh && !w.held++) w.held_since = now;
            continue;
        }
        // A line after held changes says how many there were, when the first came and when this value did.
        const std::string held = w.held ? std::format(" held={} first_ms={} value_ms={}", w.held, w.held_since, w.seen_ms) : std::string();
        w.held = 0;
        const std::string was = w.said ? w.said_text : "(bind)", was2 = w.said ? w.said_text2 : "(bind)";
        switch (w.how) {
        case How::scalar:
        case How::text:
            say(std::format("field {} hash=0x{:08x} off=0x{:x} kind={} {} -> {} ms={} {}{}", w.name, w.hash, w.offset, w.kind, was, r.text, now, physics.get(), held));
            break;
        case How::array:
            say(std::format("array {} hash=0x{:08x} off=0x{:x} count {} -> {} ms={} {}{}", w.name, w.hash, w.offset, was, r.text, now, physics.get(), held));
            break;
        case How::label:
            say(std::format("label {} hash=0x{:08x} off=0x{:x} text {} -> {} first8 {} -> {} ms={} {}{}", w.name, w.hash, w.offset, was, r.text, was2, r.text2, now,
                physics.get(), held));
            break;
        }
        if (w.said && ++w.changes == 200) say(std::format("field {} busy: its changes are said at most every 2 s now", w.name));
        w.said = true;
        w.said_ms = now;
        w.said_key = std::move(r.key);
        w.said_text = std::move(r.text);
        w.said_text2 = std::move(r.text2);
    }
    float line{};
    std::int32_t sequence{};
    if (p.line_score_at && *p.line_score_at + 4 <= p.buffer.size()) std::memcpy(&line, p.buffer.data() + *p.line_score_at, 4);
    if (p.sequence_state_at && *p.sequence_state_at + 4 <= p.buffer.size()) std::memcpy(&sequence, p.buffer.data() + *p.sequence_state_at, 4);
    edges(p, line, sequence, now);
}

// ---- DpadScoringStack: its items as they change.
// Each HudViewModel root's stack not watched yet (it has two roots; the d-pad lives in one of them).
void bind_stacks(Probe& p, const menu_data::Context& context, const std::vector<menu_data::Root>& roots, std::int64_t now) {
    unsigned index = 0;
    for (const auto& root : roots) {
        if (schema_of(root.model.type) != corner::hud_view_schema) continue;
        const auto this_root = index++;
        if (std::any_of(p.stacks.begin(), p.stacks.end(), [&](const StackWatch& bound) { return bound.model.handle == root.model.handle; })) continue;
        StackWatch s;
        s.root = this_root;
        s.model = root.model;
        try {
            s.stack = context.field(root.model, corner::dpad_scoring_stack);
            s.items = context.field(s.stack, corner::stack_items);
        } catch (const std::exception& error) {
            if (p.bind_failures_said++ < 10)
                say_essential(std::format("bind stack {} root=0x{:x} has no DpadScoringStack: {}", s.root, root.model.handle, error.what()));
            continue;
        }
        Address content_type{};
        unsigned content_size{};
        bool key{}, priority{};
        try {
            const auto element = element_of(s.items.type);
            s.layout.stride = menu_data::size(element);
            for (const auto& m : members_of(element)) {
                if (m.hash == corner::item_key && m.size == 4) {
                    s.layout.key = m.offset;
                    key = true;
                } else if (m.hash == corner::item_priority && m.size == 4) {
                    s.layout.priority = m.offset;
                    priority = true;
                } else if (m.hash == corner::item_transition) {
                    s.layout.transition = m.offset;
                    s.layout.transition_size = std::min(m.size, 16U);
                    s.layout.transition_kind = m.kind;
                } else if (m.hash == corner::item_content) {
                    s.layout.content = m.offset;
                    content_type = m.type;
                    content_size = m.size;
                }
            }
        } catch (const std::exception&) {}
        const auto fits = [&](std::uint32_t offset, unsigned size) { return offset + size <= s.layout.stride; };
        s.layout.ready = key && priority && content_size >= sizeof(menu_data::Widget) && fits(s.layout.key, 4) && fits(s.layout.priority, 4) &&
                         fits(s.layout.content, sizeof(menu_data::Widget)) && fits(s.layout.transition, s.layout.transition_size);
        say_essential(std::format("bind stack {} root=0x{:x} stack=0x{:x} items=0x{:x} item_size={} key@+0x{:x} priority@+0x{:x} transition@+0x{:x}:{}b/k{} "
                                  "content@+0x{:x}:{}b layout={} ms={}",
            s.root, root.model.handle, s.stack.handle, s.items.handle, s.layout.stride, s.layout.key, s.layout.priority, s.layout.transition,
            s.layout.transition_size, s.layout.transition_kind, s.layout.content, content_size, s.layout.ready ? "ok" : "missing", now));
        if (content_type && !std::exchange(p.content_listed, true)) {
            try {
                for (const auto& m : members_of(content_type))
                    say(std::format("stack content member {} hash=0x{:08x} off=0x{:x} size={} kind={} schema={}", m.index, m.hash, m.offset, m.size, m.kind,
                        schema_text(m.type)));
            } catch (const std::exception&) {}
        }
        p.stacks.push_back(std::move(s));
    }
}
void read_stack(Probe& p, const menu_data::Context& context, StackWatch& s, std::int64_t now, Physics& physics) {
    unsigned count{}, stride{};
    const auto bytes = context.array(s.items, 16, count, stride);
    const bool laid_out = s.layout.ready && stride == s.layout.stride;
    // What makes an item (stack items animate between ticks, so not all of their bytes).
    std::string key = std::to_string(count) + ':';
    if (laid_out)
        for (unsigned i = 0; i < count; ++i) {
            const auto* item = reinterpret_cast<const char*>(bytes.data()) + std::size_t{i} * stride;
            key.append(item + s.layout.key, 4);
            key.append(item + s.layout.priority, 4);
            key.append(item + s.layout.transition, s.layout.transition_size);
            key.append(item + s.layout.content, sizeof(menu_data::Widget));
        }
    if (s.said && key == s.said_key) return;
    if (s.changes >= 200 && now - s.said_ms < 2000) return;
    say(std::format("stack {} count {} -> {} ms={} {}", s.root, s.said ? std::to_string(s.count) : std::string("(bind)"), count, now, physics.get()));
    if (!laid_out) say(std::format("stack {} items unread: their layout is not known (stride {})", s.root, stride));
    else
        for (unsigned i = 0; i < count; ++i) {
            const auto* item = reinterpret_cast<const unsigned char*>(bytes.data()) + std::size_t{i} * stride;
            std::uint32_t item_key{};
            std::int32_t priority{};
            menu_data::Widget widget{};
            std::memcpy(&item_key, item + s.layout.key, 4);
            std::memcpy(&priority, item + s.layout.priority, 4);
            std::memcpy(&widget, item + s.layout.content, sizeof widget);
            const auto blueprint = asset_name(widget.blueprint);
            std::string data_schema = "0x00000000";
            try {
                if (const auto type = widget.data.handle ? context.type_of(widget.data.handle) : 0) data_schema = schema_text(type);
            } catch (const std::exception&) {
                data_schema = "?";
            }
            say(std::format("stack {} item {} key=0x{:08x} priority={} transition={} widget=\"{}\" blueprint=0x{:x} record=0x{:x} record_name=\"{}\" "
                            "handle=0x{:x} data_schema={} score_root={} ms={}",
                s.root, i, item_key, priority, s.layout.transition_size ? hex_of(item + s.layout.transition, s.layout.transition_size) : std::string("none"),
                blueprint, widget.blueprint, widget.data.record, record_name(widget.data.record), widget.data.handle, data_schema,
                p.score.handle && widget.data.handle == p.score.handle ? 1 : 0, now));
            if (p.score_widget.empty() && blueprint.find("ScoringHUD") != std::string::npos) {
                p.score_widget = blueprint;
                say_essential(std::format("score widget \"{}\"", blueprint));
            }
        }
    if (s.said && ++s.changes == 200) say(std::format("stack {} busy: its changes are said at most every 2 s now", s.root));
    s.said = true;
    s.said_key = std::move(key);
    s.count = count;
    s.said_ms = now;
}

void unbind_all(Probe& p) {
    unbind_score(p);
    p.stacks.clear();
}
void say_error(Probe& p, std::string_view what, std::string_view error, std::int64_t now) {
    if (p.errors_said++ < 40) say_essential(std::format("error {}: {} ms={}", what, error, now));
}

// Every tick, under the model lock: binds what is not bound (once a second), then reads it.
void watch_models(Probe& p, Address base, std::int64_t now, Physics& physics) {
    const auto ui = read<Address>(base + addr::engine::ui_manager);
    const auto manager = ui ? read<Address>(ui + 0x140) : 0;
    if (!manager) return;
    const menu_data::Context context(base, manager);
    game::ModelWriteLock lock(manager);
    if (p.manager != manager) {
        if (p.manager) say_essential(std::format("registry changed: manager=0x{:x} ms={}", manager, now));
        p.manager = manager;
        unbind_all(p);
    }
    if (p.score.handle && context.type_of(p.score.handle) != p.score.type) {
        say_essential(std::format("unbind score: its model expired ms={}", now));
        unbind_score(p);
    }
    if (!p.stacks.empty() && std::any_of(p.stacks.begin(), p.stacks.end(),
                                         [&](const StackWatch& s) { return context.type_of(s.items.handle) != s.items.type; })) {
        say_essential(std::format("unbind stacks: a model expired ms={}", now));
        p.stacks.clear();
    }
    // Once a second while either is missing; every 5 s while fewer than HudViewModel's two roots are watched.
    if ((!p.score.handle || p.stacks.empty() || (p.stacks.size() < 2 && now >= p.next_stack_scan)) && now >= p.next_scan) {
        p.next_scan = now + 1000;
        p.next_stack_scan = now + 5000;
        const auto roots = context.roots({corner::score_view_schema, corner::hud_view_schema});
        if (!p.score.handle) {
            try {
                bind_score(p, context, roots, now);
            } catch (const std::exception& error) {
                unbind_score(p);
                say_error(p, "binding the score model", error.what(), now);
            }
        }
        if (p.stacks.size() < 2) {
            try {
                bind_stacks(p, context, roots, now);
            } catch (const std::exception& error) {
                p.stacks.clear();
                say_error(p, "binding the stack", error.what(), now);
            }
        }
    }
    if (p.score.handle) {
        try {
            read_score(p, context, now, physics);
        } catch (const std::exception& error) {
            unbind_score(p);
            say_error(p, "reading the score model", error.what(), now);
        }
    }
    for (auto& s : p.stacks) {
        try {
            read_stack(p, context, s, now, physics);
        } catch (const std::exception& error) {
            say_error(p, std::format("reading stack {}", s.root), error.what(), now);
            p.stacks.clear();
            break;
        }
    }
}

void start(Probe& p, Address base, std::int64_t now) {
    p.started = true;
    p.base = base;
    std::array<wchar_t, 512> asked{};
    const auto length = GetEnvironmentVariableW(L"RESKATE_SCORE_PROBE_FLAGS", asked.data(), static_cast<DWORD>(asked.size()));
    p.flags = length && length < asked.size() ? std::filesystem::path(std::wstring(asked.data(), length))
                                              : std::filesystem::path(L"E:\\RESKATE DEV\\scripts\\score-probe\\flags");
    std::string dumps = "unknown";
    try {
        std::array<wchar_t, 32768> module{};
        if (GetModuleFileNameW(nullptr, module.data(), static_cast<DWORD>(module.size())))
            dumps = path_utf8(logging::log_directory(std::filesystem::path(module.data()).parent_path()));
    } catch (...) {}
    say_essential(std::format("start ms={} flags={} dumps={} (ui-dump-<tag>-<what>-<tick>.txt) cap={} model_record={}", now, path_utf8(p.flags), dumps,
        most_lines, model_record(base) ? "ok" : "missing"));
}
void watch_tap(Probe& p, std::int64_t now) {
    const int hooked = hud_corner::hook_on() ? 1 : 0, feeding = tricks::feed::wanted() ? 1 : 0;
    if (hooked == p.hooked && feeding == p.feeding) return;
    p.hooked = hooked;
    p.feeding = feeding;
    // The trick feed's tap runs only while both are on (hud_corner.cpp's model_write).
    say(std::format("tapstate hooked={} feed={} ms={}", hooked, feeding, now));
}
} // namespace

void queue_moment_dumps(std::string_view tag) noexcept {
    try {
        queue_dumps(probe(), std::string(tag));
    } catch (...) {
    }
}

void tick(std::uintptr_t base, bool loading) noexcept {
    try {
        auto& p = probe();
        if (!base) return;
        const auto now = now_ms();
        if (!p.started) start(p, base, now);
        watch_tap(p, now);
        if (loading != p.was_loading) {
            say_essential(std::format("loading={} ms={}", loading ? 1 : 0, now));
            p.was_loading = loading;
        }
        Physics physics;
        if (loading) unbind_all(p); // the level's models go with it
        else {
            try {
                watch_models(p, base, now, physics);
            } catch (const std::exception& error) {
                unbind_all(p);
                say_error(p, "reading the UI models", error.what(), now);
            }
        }
        run_moments(p, now);
        poll_flags(p, now);
    } catch (...) {
    }
}
} // namespace dingosdk::score_probe
