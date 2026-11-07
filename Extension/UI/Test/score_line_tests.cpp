// A plugin's own line in skate.'s score HUD (Extension/UI/score_line.h), apart from the game: one
// plugin's line at a time on a 500 ms lease, the yield to skate.'s own line, the take-out that is
// never dropped, the game's root picked over ours and copied only while idle, a new line's rows, and
// what a line writes.
#include "Extension/UI/score_line.h"
#include "Extension/UI/NativeMenu/ui_asset_probe.h"
#include <cstdint>
#include <functional>
#include <iostream>
#include <limits>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

using namespace dingosdk::score_line;
namespace {
void check(bool value, const char* message) {
    if (!value) throw std::runtime_error(message);
}
Line sample_line() {
    Line line;
    line.tricks = {"First action", "Second action"};
    line.points = 550;
    line.line = 4200;
    line.multiplier = 2.4f;
    return line;
}

void one_plugin_shows_its_line_at_a_time() {
    LineOwner owner;
    check(owner.ask("sample-line", sample_line(), 0).empty(), "the first plugin's line was refused");
    check(owner.ask("other", sample_line(), 100) == "sample-line shows its line there", "a second plugin was not told whose line is up");
    check(owner.owner() == "sample-line" && owner.current(100) && owner.current(100)->tricks.size() == 2, "the first plugin's line was not kept");
    check(owner.ask("other", std::nullopt, 150).empty() && owner.current(150), "another plugin's nil cleared the line");
    // Once the first lets its lease run out, the second may show its own.
    check(owner.ask("other", sample_line(), 700).empty() && owner.owner() == "other", "a line past its lease still held the HUD");
}

void a_line_lasts_500_ms_after_its_last_call() {
    LineOwner owner;
    owner.ask("sample-line", sample_line(), 1000);
    check(owner.current(1400) != nullptr, "the line went before its lease ran out");
    owner.ask("sample-line", sample_line(), 1400);
    check(owner.current(1900) != nullptr, "setting the line again did not renew its lease");
    check(owner.current(1901) == nullptr && owner.owner().empty(), "the line stayed 500 ms after its last call");
    check(owner.current(1950) == nullptr, "a let-go line came back");
}

void nil_and_release_clear_the_line() {
    LineOwner owner;
    owner.ask("sample-line", sample_line(), 0);
    check(owner.ask("sample-line", std::nullopt, 10).empty() && !owner.current(10), "nil did not clear the plugin's line");
    owner.ask("sample-line", sample_line(), 20);
    owner.release("other");
    check(owner.current(20) != nullptr, "another plugin's release took the line");
    owner.release("sample-line");
    check(!owner.current(20) && owner.owner().empty(), "stopping the plugin did not take its line");
}

void the_games_line_holds_a_plugins_down() {
    GameLine game;
    check(!game.running(0), "an idle game ran a line");
    game.observe({}, 0);
    check(!game.running(0), "idle values (Multiplier 0 at rest) ran a line");
    const GameSignals each[] = {{.action = true}, {.multiplier = 1.5f}, {.line_score = 22}, {.line_shown = 22}, {.item = true}};
    const char* names[] = {"ActionActive", "Multiplier 1.5", "LineScore 22", "LINE 22", "its score item"};
    double now = 1000;
    for (std::size_t i = 0; i < std::size(each); ++i, now += 10000) {
        game.observe(each[i], now);
        check(game.running(now) && game.why() == names[i], names[i]);
        game.observe({}, now + 16);
        check(game.running(now + 499), "the hold ended before 500 ms of idle");
        check(!game.running(now + 500), "the hold lasted past 500 ms of idle");
    }
    // Small values are idle: a multiplier, a score or a LINE number that rounds to nothing.
    GameLine small;
    small.observe({.multiplier = 0.005f, .line_score = 0.4f, .line_shown = 0.4f}, 0);
    check(!small.running(0), "values below the thresholds ran a line");
    // The game's item keeps it up while the values are idle (the LINE summary's last 0.3 s).
    GameLine item;
    for (double t = 0; t <= 300; t += 16) item.observe({.item = true}, t);
    check(item.running(700), "the game's item did not keep the line up");
}

void the_take_out_is_never_dropped() {
    ItemPresence presence;
    check(!presence.must_scan(), "nothing was in, yet a scan was asked for");
    presence.inserting();
    check(presence.must_scan(), "an insert did not ask for a scan");
    // A failed tick calls nothing: the scan is still due.
    check(presence.must_scan(), "a failed tick dropped the take-out");
    presence.scanned(true);
    check(presence.must_scan(), "a scan that found ours ended the take-out");
    presence.scanned(false);
    check(!presence.must_scan(), "a scan that found none of ours kept asking");
    presence.inserting();
    presence.registry_changed();
    check(!presence.must_scan(), "a new registry kept a scan of the old one's stack");
}

struct Model {
    std::uint64_t handle{};
};
struct Root {
    Model model;
};
void the_games_root_is_picked_over_ours() {
    const std::vector<Root> roots{{{0x177c10000}}, {{0x1000103270000}}};
    const auto* game = pick_game_root(roots, 0x177c10000);
    check(game && game->model.handle == 0x1000103270000, "our root was picked");
    check(pick_game_root(roots, 0)->model.handle == 0x177c10000, "with none of ours the first root was not picked");
    check(!pick_game_root(std::vector<Root>{{{0x177c10000}}}, 0x177c10000), "our root alone was taken for the game's");
}

void only_new_rows_come_in() {
    using Names = std::vector<std::string>;
    check(fresh_rows({}, {"First action"}) == 1, "a first row was not new");
    check(fresh_rows({"First action"}, {"Second action", "First action"}) == 1, "a trick added to the line renewed the older row");
    check(fresh_rows({"First action"}, {"First action", "First action"}) == 1, "a repeated trick was not one new row");
    check(fresh_rows({"C", "B", "A", "Z", "Y"}, {"D", "C", "B", "A", "Z"}) == 1, "the list at its cap did not keep the newest four");
    check(fresh_rows({"First action", "Second action"}, {"First action", "Second action"}) == 0, "the same rows were made again");
    check(fresh_rows({"First action"}, {"Third action", "Fourth action"}) == 2, "a new line kept an old row");
    check(fresh_rows({"First action"}, Names{}) == 0, "no rows were counted as new");
}

// Ours is a copy of the game's root, so it is made only while nothing of the game's line is in it
// (after a level load GameLine has seen nothing, so this is what holds the first copy back).
void the_games_root_is_copied_only_while_idle() {
    check(root_busy({}).empty(), "an idle root was taken for a busy one");
    check(root_busy({.hud_active = true}) == "HudWidgetActive", "HudWidgetActive on did not hold the copy");
    check(!root_busy({.line_timer = 0.0001f}).empty(), "time left on the game's line did not hold the copy");
    check(!root_busy({.trick_rows = 1}).empty() && !root_busy({.second_rows = 2}).empty(), "rows in the game's lists did not hold the copy");
    check(!root_busy({.item = true}).empty(), "the game's score item in the stack did not hold the copy");
    check(root_busy({.hud_active = true, .trick_rows = 3}) == "HudWidgetActive, rows in its trick list", "each thing on was not named");
}

// A line that opens after none, or after a closed one, starts its rows from an empty list.
void a_new_line_starts_its_rows_again() {
    LineStart start;
    check(start.shown(false), "the first line did not start its rows");
    check(!start.shown(false) && !start.shown(false), "a line going on started its rows again");
    check(!start.shown(true), "closing a line started its rows");
    check(!start.shown(true), "a closed line held started its rows");
    check(start.shown(false), "a line opening after a closed one kept the old line's rows");
    start.out();
    check(start.shown(false), "a line after the last was taken out kept its rows");
    start.out();
    check(!start.shown(true), "a closed line after none started rows it does not show");
    check(start.shown(false), "and the line opening after it did not start them");
}

void a_line_looks_like_the_games() {
    auto line = sample_line();
    auto look = look_of(line, 400);
    check(look.hud_active && look.ring_on && look.line_on, "a running line did not show the ring and LINE");
    check(look.points == "550" && look.multiplier_text == "2.4" && look.line_score == 4200, "a line's numbers differ");
    check(look.fill == 1.f, "the ring's fill was not capped at full");
    check(look.rows == std::vector<std::string>{"Second action", "First action"}, "the rows are not newest first");
    line.points = 100;
    line.multiplier = 2;
    check(look_of(line, 400).fill == 0.25f && look_of(line, 400).multiplier_text == "2", "the fill or a whole multiplier differs");
    check(multiplier_text(1.5f) == "1.5" && multiplier_text(1.04f) == "1" && multiplier_text(99) == "99", "the ring's number differs");
    line.line = 0;
    check(!look_of(line, 400).line_on, "LINE showed for a line with nothing banked");
    line.line = 937;
    line.closed = true;
    look = look_of(line, 400);
    check(!look.hud_active && !look.ring_on && !look.line_on && look.line_score == 937, "a closed line is not the game's LINE summary");
    line.tricks = {"1", "2", "3", "4", "5", "6", "7"};
    check(look_of(line, 400).rows == std::vector<std::string>{"7", "6", "5", "4", "3"}, "more rows than the list keeps");
}

namespace probe = dingosdk::ui_asset_probe;
const probe::Expected probe_expected{0x12345678, 2, 128, 7};
probe::Node probe_node(std::uintptr_t id) { return {1, id, false}; }
probe::Child probe_child(std::uintptr_t id, std::string edge) { return {probe_node(id), std::move(edge)}; }
probe::Candidate probe_candidate(std::uintptr_t id) {
    probe::Candidate candidate;
    candidate.asset = 0x100 + id;
    candidate.type = 0x200 + id;
    candidate.domain = 7;
    candidate.schema = probe_expected.schema;
    candidate.kind = probe_expected.kind;
    candidate.size = probe_expected.size;
    candidate.label_mask = 15;
    candidate.name = "owned-record";
    return candidate;
}
struct ProbeReader {
    struct Record {
        probe::Description description;
        std::vector<probe::Child> children;
        bool fail{};
        std::set<std::uint64_t> bad_children;
    };
    std::map<std::uintptr_t, Record> records;
    std::function<void(probe::Node)> on_describe;
    unsigned describes{}, child_calls{}, writes{};
    Record& add(std::uintptr_t id, probe::NodeKind kind, std::vector<probe::Child> children = {},
                std::optional<probe::Candidate> candidate = {}) {
        auto& record = records[id];
        record.description = {kind, static_cast<std::uint64_t>(children.size()), true, std::move(candidate)};
        record.children = std::move(children);
        return record;
    }
    probe::Description describe(probe::Node node) {
        ++describes;
        if (on_describe) on_describe(node);
        const auto& record = records.at(node.value);
        if (record.fail) throw std::runtime_error("unreadable description");
        return record.description;
    }
    probe::Child child(probe::Node node, std::uint64_t index) {
        ++child_calls;
        const auto& record = records.at(node.value);
        if (record.bad_children.contains(index)) throw std::runtime_error("unreadable child");
        return record.children.at(static_cast<std::size_t>(index));
    }
    void create() { ++writes; }
    void publish() { ++writes; }
};
probe::Result probe_walk(ProbeReader& reader, const std::vector<probe::Child>& roots, probe::Limits limits = {}) {
    return probe::walk(reader, roots, probe_expected, limits, [] { return 0.; });
}

void asset_probe_reports_owned_records_without_entering_foreign_branches() {
    ProbeReader reader;
    reader.add(1, probe::NodeKind::structure, {probe_child(2, "record"), probe_child(3, "foreign")});
    reader.add(2, probe::NodeKind::record, {}, probe_candidate(2));
    auto& foreign = reader.add(3, probe::NodeKind::asset, {probe_child(4, "must-not-read")}, probe_candidate(3));
    foreign.description.allowed = false;
    // There is deliberately no record 4. Entering the excluded branch would fail the read.
    const auto result = probe_walk(reader, {probe_child(1, "root")});
    check(result.complete() && result.candidates.size() == 1 && result.candidates[0].accepted,
          "an owned compatible record was not reported");
    check(result.candidates[0].path == "root/record" && result.candidates[0].name == "owned-record",
          "the observed record lost its bounded graph path or name");
    check(result.counters.foreign_nodes == 1 && result.counters.child_reads == 2 && reader.describes == 3,
          "a foreign branch was consumed or counted as incomplete coverage");
    check(reader.writes == 0, "a read probe created or published a model");
}

void asset_probe_keeps_incompatible_schema_matches_as_observations() {
    ProbeReader reader;
    reader.add(1, probe::NodeKind::structure,
               {probe_child(2, "kind"), probe_child(3, "size"), probe_child(4, "labels"), probe_child(5, "identity"), probe_child(6, "other")});
    auto wrong_kind = probe_candidate(2); wrong_kind.kind = 3;
    auto wrong_size = probe_candidate(3); ++wrong_size.size;
    auto wrong_labels = probe_candidate(4); wrong_labels.label_mask = 3;
    auto no_identity = probe_candidate(5); no_identity.asset = 0;
    auto other_schema = probe_candidate(6); ++other_schema.schema;
    reader.add(2, probe::NodeKind::record, {}, wrong_kind);
    reader.add(3, probe::NodeKind::record, {}, wrong_size);
    reader.add(4, probe::NodeKind::record, {}, wrong_labels);
    reader.add(5, probe::NodeKind::record, {}, no_identity);
    reader.add(6, probe::NodeKind::record, {}, other_schema);
    const auto result = probe_walk(reader, {probe_child(1, "root")});
    check(result.complete() && result.candidates.size() == 4, "incompatible matching records disappeared from the evidence");
    check(std::none_of(result.candidates.begin(), result.candidates.end(), [](const auto& c) { return c.accepted; }),
          "an incompatible record was accepted");
    check(result.counters.schema_mismatches == 1 && result.counters.shape_mismatches == 3 && result.counters.label_mismatches == 1,
          "schema, shape and label refusals were not distinguished");
    check(reader.writes == 0, "shape inspection invoked a writer");
}

void asset_probe_bounds_cycles_and_duplicate_record_references() {
    ProbeReader reader;
    reader.add(1, probe::NodeKind::structure, {probe_child(2, "first"), probe_child(2, "again"), probe_child(3, "alias")});
    reader.add(2, probe::NodeKind::record, {probe_child(1, "back")}, probe_candidate(2));
    reader.add(3, probe::NodeKind::record, {}, probe_candidate(2));
    const auto result = probe_walk(reader, {probe_child(1, "root")});
    check(result.complete() && result.candidates.size() == 1 && result.candidates[0].path == "root/first",
          "cycles or aliases duplicated an observed record");
    check(result.counters.cycles == 2 && result.counters.unique_nodes == 3 && result.counters.duplicate_candidates == 1,
          "graph cycles and repeated record identities were not distinguished");
    check(reader.describes == 3 && reader.writes == 0, "a cycle repeated a native-style read or invoked a writer");
}

void asset_probe_stops_at_node_and_depth_budgets() {
    ProbeReader reader;
    reader.add(1, probe::NodeKind::structure, {probe_child(2, "child")});
    reader.add(2, probe::NodeKind::structure, {probe_child(3, "grandchild")});
    reader.add(3, probe::NodeKind::leaf);
    probe::Limits limits;
    limits.nodes = 1;
    auto result = probe_walk(reader, {probe_child(1, "root")}, limits);
    check(result.limits.nodes && result.truncated && !result.complete() && reader.describes == 1 && reader.child_calls == 0,
          "the node budget allowed a later child read");
    reader.describes = reader.child_calls = 0;
    limits = {}; limits.depth = 1;
    result = probe_walk(reader, {probe_child(1, "root")}, limits);
    check(result.limits.depth && result.counters.nodes == 2 && reader.child_calls == 1,
          "the depth budget entered a grandchild");
    reader.describes = reader.child_calls = 0;
    limits = {}; limits.nodes = 0;
    result = probe_walk(reader, {probe_child(1, "root")}, limits);
    check(result.limits.nodes && reader.describes == 0 && reader.child_calls == 0, "zero nodes performed a read");
    check(reader.writes == 0, "budget exhaustion invoked a writer");
}

void asset_probe_refuses_untrusted_counts_and_bounds_array_sampling() {
    ProbeReader fields;
    fields.add(1, probe::NodeKind::structure).description.children = 129;
    auto result = probe_walk(fields, {probe_child(1, "root")});
    check(result.limits.fields && result.truncated && fields.child_calls == 0, "an oversized field table was traversed");
    ProbeReader array;
    array.add(1, probe::NodeKind::array).description.children = std::numeric_limits<std::uint64_t>::max();
    result = probe_walk(array, {probe_child(1, "root")});
    check(result.limits.array_count && array.child_calls == 0, "an untrusted array count was traversed");
    array.records.clear(); array.describes = array.child_calls = 0;
    array.add(1, probe::NodeKind::array, {probe_child(2, "0"), probe_child(3, "1"), probe_child(4, "2")});
    array.add(2, probe::NodeKind::leaf); array.add(3, probe::NodeKind::leaf);
    probe::Limits limits; limits.array_entries = 2;
    result = probe_walk(array, {probe_child(1, "root")}, limits);
    check(result.limits.array_entries && result.counters.nodes == 3 && array.child_calls == 2,
          "array sampling went beyond its admitted prefix");
    check(fields.writes == 0 && array.writes == 0, "count inspection invoked a writer");
}

void asset_probe_bounds_paths_names_and_candidate_storage() {
    ProbeReader reader;
    reader.add(1, probe::NodeKind::structure, {probe_child(2, "long-edge")});
    reader.add(2, probe::NodeKind::record, {}, probe_candidate(2));
    probe::Limits limits; limits.path = 8;
    auto result = probe_walk(reader, {probe_child(1, "root")}, limits);
    check(result.limits.path && reader.describes == 1 && reader.child_calls == 1 && result.candidates.empty(),
          "a long child path entered its target");
    reader.describes = reader.child_calls = 0;
    result = probe_walk(reader, {probe_child(1, "oversized-root")}, limits);
    check(result.limits.path && reader.describes == 0, "a long root path performed a read");
    reader.records.clear();
    auto candidate = probe_candidate(1); candidate.name = "oversized-name";
    reader.add(1, probe::NodeKind::record, {}, candidate);
    result = probe_walk(reader, {probe_child(1, "root")}, limits);
    check(result.limits.path && result.candidates.size() == 1 && !result.candidates[0].accepted && result.candidates[0].name.size() == 8,
          "a long candidate name escaped the bounded observation");
    reader.records.clear();
    reader.add(1, probe::NodeKind::structure, {probe_child(2, "first"), probe_child(3, "second")});
    reader.add(2, probe::NodeKind::record, {}, probe_candidate(2));
    reader.add(3, probe::NodeKind::record, {}, probe_candidate(3));
    limits = {}; limits.candidates = 1;
    result = probe_walk(reader, {probe_child(1, "root")}, limits);
    check(result.limits.candidates && result.candidates.size() == 1 && !result.complete(), "candidate storage exceeded its cap");
    check(reader.writes == 0, "bounded observations invoked a writer");
}

void asset_probe_reports_unreadable_edges_without_losing_readable_siblings() {
    ProbeReader reader;
    auto& root = reader.add(1, probe::NodeKind::structure,
                            {probe_child(2, "bad-edge"), probe_child(3, "bad-node"), probe_child(4, "good")});
    root.bad_children.insert(0);
    reader.add(3, probe::NodeKind::record).fail = true;
    reader.add(4, probe::NodeKind::record, {}, probe_candidate(4));
    const auto result = probe_walk(reader, {probe_child(1, "root")});
    check(result.unreadable && !result.complete() && !result.truncated && result.counters.unreadable_nodes == 2,
          "unreadable nodes and edges were not reported as incomplete coverage");
    check(result.candidates.size() == 1 && result.candidates[0].path == "root/good" && result.candidates[0].accepted,
          "an unreadable sibling suppressed a readable record");
    check(reader.writes == 0, "a failed read invoked a writer");
}

void asset_probe_deadlines_bracket_reads_and_reject_bad_clocks() {
    ProbeReader reader;
    reader.add(1, probe::NodeKind::record, {probe_child(2, "must-not-read")}, probe_candidate(1));
    double now = 0;
    reader.on_describe = [&](probe::Node) { now = 21; };
    auto result = probe::walk(reader, std::vector{probe_child(1, "root")}, probe_expected, probe::Limits{}, [&] { return now; });
    check(result.limits.time && result.truncated && result.candidates.empty() && reader.child_calls == 0,
          "a read that exceeded the deadline adopted a result or entered a child");
    reader.on_describe = {}; reader.describes = 0;
    for (const auto initial : {std::numeric_limits<double>::quiet_NaN(), std::numeric_limits<double>::infinity()}) {
        result = probe::walk(reader, std::vector{probe_child(1, "root")}, probe_expected, probe::Limits{}, [=] { return initial; });
        check(result.clock_invalid && !result.complete() && reader.describes == 0, "a nonfinite clock performed a read");
    }
    unsigned clock_calls = 0;
    result = probe::walk(reader, std::vector{probe_child(1, "root")}, probe_expected, probe::Limits{}, [&] { return clock_calls++ ? 9. : 10.; });
    check(result.clock_invalid && reader.describes == 0, "a regressing clock performed a read");
    clock_calls = 0;
    result = probe::walk(reader, std::vector{probe_child(1, "root")}, probe_expected, probe::Limits{}, [&] {
        return clock_calls++ ? std::numeric_limits<double>::max() : -std::numeric_limits<double>::max();
    });
    check(result.clock_invalid && reader.describes == 0, "an overflowing elapsed clock performed a read");
    const std::function<double()> unavailable_clock = []() -> double {
        throw std::runtime_error("clock unavailable");
    };
    result = probe::walk(reader, std::vector{probe_child(1, "root")}, probe_expected, probe::Limits{}, unavailable_clock);
    check(result.clock_invalid && reader.describes == 0, "an unavailable clock performed a read");
    probe::Limits limits; limits.time_ms = -1;
    result = probe_walk(reader, {probe_child(1, "root")}, limits);
    check(result.clock_invalid && reader.describes == 0, "an invalid duration performed a read");
    limits.time_ms = 0;
    result = probe_walk(reader, {probe_child(1, "root")}, limits);
    check(result.limits.time && reader.describes == 0 && reader.writes == 0, "a zero duration performed a read or write");
}

void asset_probe_text_has_a_separate_output_budget() {
    probe::BoundedText text(5);
    check(text.append("abc") && !text.append("def") && text.str() == "abcde" && text.remaining() == 0 && text.truncated(),
          "bounded text exceeded its byte budget or lost truncation");
    check(text.append("") && !text.append("x") && text.str() == "abcde", "a full buffer grew on a later append");
    probe::BoundedText records(4);
    check(records.append_exact("a") && !records.append_exact("bcde") && records.str() == "a" && records.remaining() == 3,
          "an atomic record was partially appended");
    check(records.append_exact("bc") && records.str() == "abc" && records.truncated(), "a refused record lost its truncation marker");
    probe::BoundedText empty(0);
    check(!empty.append("x") && empty.str().empty() && empty.truncated(), "a zero output budget allocated text");
    const probe::Limits limits;
    check(limits.parent_domains == 32 && limits.output == 65536, "native root and formatting budgets changed without their adapter contract");
}
} // namespace

int main() {
    try {
        one_plugin_shows_its_line_at_a_time();
        a_line_lasts_500_ms_after_its_last_call();
        nil_and_release_clear_the_line();
        the_games_line_holds_a_plugins_down();
        the_take_out_is_never_dropped();
        the_games_root_is_picked_over_ours();
        only_new_rows_come_in();
        the_games_root_is_copied_only_while_idle();
        a_new_line_starts_its_rows_again();
        a_line_looks_like_the_games();
        asset_probe_reports_owned_records_without_entering_foreign_branches();
        asset_probe_keeps_incompatible_schema_matches_as_observations();
        asset_probe_bounds_cycles_and_duplicate_record_references();
        asset_probe_stops_at_node_and_depth_budgets();
        asset_probe_refuses_untrusted_counts_and_bounds_array_sampling();
        asset_probe_bounds_paths_names_and_candidate_storage();
        asset_probe_reports_unreadable_edges_without_losing_readable_siblings();
        asset_probe_deadlines_bracket_reads_and_reject_bad_clocks();
        asset_probe_text_has_a_separate_output_budget();
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
    std::cout << "score line tests passed\n";
    return 0;
}
