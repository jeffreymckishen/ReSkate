// A plugin's own line in skate.'s score HUD (Extension/UI/score_line.h), apart from the game: one
// plugin's line at a time on a 500 ms lease, the yield to skate.'s own line, the take-out that is
// never dropped, the game's root picked over ours and copied only while idle, a new line's rows, and
// what a line writes.
#include "Extension/UI/score_line.h"
#include "Extension/UI/score_line_rows.h"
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
Line barspin() {
    Line line;
    line.tricks = {"Barspin", "Tailwhip"};
    line.points = 550;
    line.line = 4200;
    line.multiplier = 2.4f;
    return line;
}

void one_plugin_shows_its_line_at_a_time() {
    LineOwner owner;
    check(owner.ask("bmx", barspin(), 0).empty(), "the first plugin's line was refused");
    check(owner.ask("other", barspin(), 100) == "bmx shows its line there", "a second plugin was not told whose line is up");
    check(owner.owner() == "bmx" && owner.current(100) && owner.current(100)->tricks.size() == 2, "the first plugin's line was not kept");
    check(owner.ask("other", std::nullopt, 150).empty() && owner.current(150), "another plugin's nil cleared the line");
    // Once the first lets its lease run out, the second may show its own.
    check(owner.ask("other", barspin(), 700).empty() && owner.owner() == "other", "a line past its lease still held the HUD");
}

void a_line_lasts_500_ms_after_its_last_call() {
    LineOwner owner;
    owner.ask("bmx", barspin(), 1000);
    check(owner.current(1400) != nullptr, "the line went before its lease ran out");
    owner.ask("bmx", barspin(), 1400);
    check(owner.current(1900) != nullptr, "setting the line again did not renew its lease");
    check(owner.current(1901) == nullptr && owner.owner().empty(), "the line stayed 500 ms after its last call");
    check(owner.current(1950) == nullptr, "a let-go line came back");
}

void nil_and_release_clear_the_line() {
    LineOwner owner;
    owner.ask("bmx", barspin(), 0);
    check(owner.ask("bmx", std::nullopt, 10).empty() && !owner.current(10), "nil did not clear the plugin's line");
    owner.ask("bmx", barspin(), 20);
    owner.release("other");
    check(owner.current(20) != nullptr, "another plugin's release took the line");
    owner.release("bmx");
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
    check(fresh_rows({}, {"Barspin"}) == 1, "a first row was not new");
    check(fresh_rows({"Barspin"}, {"Tailwhip", "Barspin"}) == 1, "a trick added to the line renewed the older row");
    check(fresh_rows({"Barspin"}, {"Barspin", "Barspin"}) == 1, "a repeated trick was not one new row");
    check(fresh_rows({"C", "B", "A", "Z", "Y"}, {"D", "C", "B", "A", "Z"}) == 1, "the list at its cap did not keep the newest four");
    check(fresh_rows({"Barspin", "Tailwhip"}, {"Barspin", "Tailwhip"}) == 0, "the same rows were made again");
    check(fresh_rows({"Barspin"}, {"Tuck", "Nohander"}) == 2, "a new line kept an old row");
    check(fresh_rows({"Barspin"}, Names{}) == 0, "no rows were counted as new");
}

void row_identities_distinguish_equal_names() {
    const std::vector<std::string> same{"Repeated action", "Repeated action"};
    check(fresh_rows(same, same, {2, 1}, {2, 1}) == 0, "stable identities renewed rows");
    check(fresh_rows(same, same, {2, 1}, {3, 2}) == 1, "equal names hid a new identity");
    check(fresh_rows(same, same, {2, 1}, {4, 3}) == 2, "two new identities did not renew two rows");
    check(fresh_rows({"Old label"}, {"New label"}, {1}, {1}) == 1, "the identity hid a changed name");
    check(fresh_rows(same, same) == 0, "legacy name-only rows changed");
    check(fresh_rows(same, same, {2, 1}, {}) == 2, "omitting identities reused identified rows");
    check(fresh_rows(same, same, {}, {2, 1}) == 2, "new identities reused legacy rows");
    Line line;
    line.tricks = {"First action", "Second action"};
    line.trick_ids = {1, static_cast<std::uint64_t>(most_trick_id)};
    const auto look = look_of(line, 400);
    check(look.rows == std::vector<std::string>{line.tricks[1], line.tricks[0]} &&
        look.trick_ids == std::vector<std::uint64_t>{static_cast<std::uint64_t>(most_trick_id), 1},
        "names and identities were not reversed together");
    line.trick_ids.clear();
    check(look_of(line, 400).trick_ids == std::vector<std::uint64_t>{0, 0}, "legacy identities were not absent");
}

// A constructed UI drain reads only the latest request. An unavailable registry calls nothing,
// leaving the last successful row cache and its owner generation intact, as the HUD does.
struct RowDrain {
    std::vector<std::string> names;
    std::vector<std::uint64_t> ids;
    std::uint64_t generation{};
    std::size_t made{};
    LineStart start;
    bool restart{};
    std::size_t drain(LineOwner& owner, double now, bool available = true, bool row_update_reached = true) {
        if (!available) return 0;
        const auto* line = owner.current(now);
        if (!line) {
            start.out();
            return 0;
        }
        if (start.shown(line->closed)) restart = true;
        const auto look = look_of(*line, 400);
        const auto fresh = fresh_rows(names, look.rows, ids, look.trick_ids, restart ? 0 : generation, owner.generation());
        if (!row_update_reached) return 0;
        made += fresh;
        names = look.rows;
        ids = look.trick_ids;
        generation = owner.generation();
        restart = false;
        return fresh;
    }
};

void append_identified_row(Line& line, std::uint64_t id) {
    line.tricks.push_back("Repeated action");
    line.trick_ids.push_back(id);
    if (line.tricks.size() > most_tricks) {
        line.tricks.erase(line.tricks.begin());
        line.trick_ids.erase(line.trick_ids.begin());
    }
}

void seven_equal_names_each_make_one_row() {
    LineOwner owner;
    RowDrain shown;
    Line line;
    for (std::uint64_t id = 1; id <= 7; ++id) {
        append_identified_row(line, id);
        const auto now = static_cast<double>(id) * 16;
        check(owner.ask("sample-line", line, now).empty(), "an identified row was refused");
        check(shown.drain(owner, now) == 1, "an equal name did not make exactly one new row");
        check(shown.drain(owner, now + 1) == 0, "an unchanged snapshot duplicated its row");
    }
    check(shown.made == 7 && shown.ids == std::vector<std::uint64_t>{7, 6, 5, 4, 3},
        "the latest five identities did not retain seven distinct additions");
}

void missed_ui_drains_keep_each_retained_identity() {
    LineOwner owner;
    RowDrain shown;
    Line line;
    for (std::uint64_t id = 1; id <= 5; ++id) {
        append_identified_row(line, id);
        owner.ask("sample-line", line, static_cast<double>(id) * 16);
        check(shown.drain(owner, static_cast<double>(id) * 16) == 1, "initial rows differ");
    }
    const auto before = shown.ids;
    append_identified_row(line, 6);
    owner.ask("sample-line", line, 96);
    check(shown.drain(owner, 96, false) == 0 && shown.ids == before && shown.made == 5,
        "an unavailable registry consumed a pending snapshot");
    append_identified_row(line, 7);
    owner.ask("sample-line", line, 112);
    check(shown.drain(owner, 112, false) == 0 && shown.ids == before, "another failed drain changed its cache");
    // No four-row trim request is needed: the latest five still contain both unseen identities.
    check(shown.drain(owner, 128) == 2 && shown.made == 7 && shown.ids == std::vector<std::uint64_t>{7, 6, 5, 4, 3},
        "coalesced equal names lost or duplicated retained additions");
    check(shown.drain(owner, 144) == 0 && shown.made == 7, "idle recovery duplicated rows");
}

void owner_and_closed_boundaries_survive_a_missed_drain() {
    LineOwner owner;
    RowDrain shown;
    Line line;
    append_identified_row(line, 1);
    owner.ask("sample-line", line, 0);
    check(shown.drain(owner, 0) == 1, "initial owner row differs");
    const auto first_generation = owner.generation();
    // A reload releases its owner, then a new instance can start its own row IDs at 1 before the UI runs.
    owner.release("sample-line");
    owner.ask("sample-line", line, 16);
    check(owner.generation() != first_generation && shown.drain(owner, 16) == 1,
        "a restarted owner reused the old instance's cached identity");
    owner.ask("sample-line", std::nullopt, 32);
    owner.ask("sample-line", line, 32);
    check(shown.drain(owner, 32) == 1, "an unseen clear lost the next line's first row");
    line.closed = true;
    owner.ask("sample-line", line, 48);
    line.closed = false;
    owner.ask("sample-line", line, 64);
    check(shown.drain(owner, 64) == 1, "an unseen closed line lost the next line's first row");
    const auto previous_generation = owner.generation();
    check(!owner.ask("other", line, 65).empty() && owner.generation() == previous_generation,
        "a refused owner changed the row generation");
    owner.ask("other", line, 600);
    check(shown.drain(owner, 600) == 1 && shown.made == 5, "an expired owner kept the next owner's row identity");
}

void a_deferred_row_update_keeps_its_pending_generation() {
    LineOwner owner;
    RowDrain shown;
    Line line;
    append_identified_row(line, 1);
    owner.ask("sample-line", line, 0);
    shown.drain(owner, 0);
    const auto old_generation = shown.generation;
    owner.release("sample-line");
    owner.ask("sample-line", line, 16);
    // The outer UI publication can stop before the row update. This is not a thrown row-array write:
    // that separate native safety path disables names until the registry is reset.
    check(shown.drain(owner, 16, true, false) == 0 && shown.generation == old_generation && shown.made == 1,
        "a deferred row update acknowledged the restarted owner");
    check(shown.drain(owner, 32) == 1 && shown.generation == owner.generation(), "a later update lost the pending owner row");
    // A visible line restarts after it yielded; no row update has consumed this restart yet.
    shown.start.out();
    check(shown.drain(owner, 48, true, false) == 0 && shown.restart, "a deferred update consumed a visible-line restart");
    check(shown.drain(owner, 64) == 1 && !shown.restart && shown.made == 3, "recovery reused a row from before the restart");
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
    auto line = barspin();
    auto look = look_of(line, 400);
    check(look.hud_active && look.ring_on && look.line_on, "a running line did not show the ring and LINE");
    check(look.points == "550" && look.multiplier_text == "2.4" && look.line_score == 4200, "a line's numbers differ");
    check(look.fill == 1.f, "the ring's fill was not capped at full");
    check(look.rows == std::vector<std::string>{"Tailwhip", "Barspin"}, "the rows are not newest first");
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

probe::Node object_view(std::uintptr_t asset, std::uintptr_t view = 1, std::uintptr_t origin = 1) {
    return {view, asset, true, origin};
}
struct TypedProbeReader {
    struct Type {
        unsigned kind{3};
        std::uintptr_t superclass{};
        std::vector<probe::Child> fields;
        bool fail_kind{}, fail_super{};
    };
    struct Object {
        std::uintptr_t actual{1};
        bool scoped{true};
        std::optional<probe::Candidate> candidate;
    };
    std::map<std::uintptr_t, Type> types;
    std::map<std::uintptr_t, Object> objects;
    std::function<void(probe::Node)> before_describe, before_child;
    std::size_t lineage_limit{12};
    unsigned scope_reads{}, header_reads{}, kind_reads{}, super_reads{}, describes{}, child_calls{}, writes{};
    bool in_scope(std::uintptr_t asset) { ++scope_reads; return objects.at(asset).scoped; }
    std::uintptr_t actual_type(std::uintptr_t asset) { ++header_reads; return objects.at(asset).actual; }
    unsigned kind(std::uintptr_t type) {
        ++kind_reads;
        const auto& value = types.at(type);
        if (value.fail_kind) throw std::runtime_error("unreadable type kind");
        return value.kind;
    }
    std::uintptr_t super(std::uintptr_t type) {
        ++super_reads;
        const auto& value = types.at(type);
        if (value.fail_super) throw std::runtime_error("unreadable superclass");
        return value.superclass;
    }
    probe::ViewProof proof(probe::Node node) { return probe::inspect_object_view(*this, node, lineage_limit, 3); }
    probe::Description describe(probe::Node node) {
        ++describes;
        if (before_describe) before_describe(node);
        const auto view = proof(node);
        if (view.status == probe::ViewStatus::foreign) return {probe::NodeKind::asset, 0, false, {}};
        if (view.status != probe::ViewStatus::valid) throw probe::LineageError(view.status);
        const auto& object = objects.at(node.value);
        // A parent view must never turn a derived object into a record header.
        if (node.origin_type == 20 && node.type == node.origin_type)
            return {probe::NodeKind::record, 0, true, object.candidate};
        probe::Description result{probe::NodeKind::asset, static_cast<std::uint64_t>(types.at(node.type).fields.size()), true, {}};
        if (view.next_super) result.superclass = probe::Child{{view.next_super, node.value, true, node.origin_type}, "super"};
        return result;
    }
    probe::Child child(probe::Node node, std::uint64_t index) {
        ++child_calls;
        if (before_child) before_child(node);
        const auto view = proof(node);
        if (view.status != probe::ViewStatus::valid) throw probe::LineageError(view.status);
        return types.at(node.type).fields.at(static_cast<std::size_t>(index));
    }
    void create() { ++writes; }
    void load() { ++writes; }
    void copy() { ++writes; }
    void publish() { ++writes; }
    void dispatch() { ++writes; }
};
TypedProbeReader typed_probe_reader() {
    TypedProbeReader reader;
    reader.types[1].superclass = 2;
    reader.types[2] = {};
    reader.types[20] = {};
    reader.objects[100] = {};
    reader.objects[200] = {20, true, probe_candidate(200)};
    return reader;
}
probe::Result typed_probe_walk(TypedProbeReader& reader, probe::Limits limits = {}) {
    return probe::walk(reader, std::vector<probe::Child>{{object_view(100), "root"}}, probe_expected, limits, [] { return 0.; });
}

void object_lineage_checks_scope_and_header_before_metadata() {
    auto foreign = typed_probe_reader();
    foreign.objects[100].scoped = false;
    foreign.types.clear();
    const auto excluded = foreign.proof(object_view(100));
    check(excluded.status == probe::ViewStatus::foreign && foreign.scope_reads == 1 &&
          foreign.header_reads == 0 && foreign.kind_reads == 0 && foreign.super_reads == 0,
          "foreign ownership read an asset header or TypeInfo metadata");
    const auto result = typed_probe_walk(foreign);
    check(result.complete() && result.counters.foreign_nodes == 1 && foreign.kind_reads == 0,
          "a known foreign object became incomplete coverage or entered its metadata");
    auto stale = typed_probe_reader();
    stale.objects[100].actual = 9;
    stale.types.clear();
    check(stale.proof(object_view(100)).status == probe::ViewStatus::stale_origin && stale.header_reads == 1 &&
          stale.kind_reads == 0 && stale.super_reads == 0, "a stale origin reached TypeInfo metadata");
    for (const auto node : {probe::Node{1, 100, false, 1}, object_view(0), object_view(100, 0), object_view(100, 1, 0)}) {
        const auto reads = stale.scope_reads;
        check(stale.proof(node).status == probe::ViewStatus::invalid_node && stale.scope_reads == reads,
              "an invalid object view began a native read");
    }
    check(foreign.writes == 0 && stale.writes == 0, "object provenance validation invoked a writer");
}

void object_lineage_proves_views_and_rejects_stale_or_incompatible_links() {
    auto reader = typed_probe_reader();
    auto proof = reader.proof(object_view(100));
    check(proof.status == probe::ViewStatus::valid && proof.next_super == 2 && proof.hops == 0,
          "an origin view lost its observed immediate superclass");
    proof = reader.proof(object_view(100, 2));
    check(proof.status == probe::ViewStatus::valid && proof.next_super == 0 && proof.hops == 1,
          "a proven terminal superclass was not distinguished from an unavailable link");
    reader.types[1].superclass = 3; reader.types[3].superclass = 2;
    proof = reader.proof(object_view(100, 2));
    check(proof.status == probe::ViewStatus::valid && proof.hops == 2,
          "a currently reachable view incorrectly required an immutable superclass prefix");
    check(reader.proof(object_view(100, 77)).status == probe::ViewStatus::unrelated_view,
          "an unrelated declaring type was accepted");
    reader.types[1].superclass = 0;
    check(reader.proof(object_view(100, 2)).status == probe::ViewStatus::unrelated_view,
          "a previously observed superclass was trusted after its link changed");
    reader.types[1].kind = 2;
    check(reader.proof(object_view(100)).status == probe::ViewStatus::invalid_kind,
          "a nonclass origin was treated as an asset view");
    reader.types[1].kind = 3; reader.types[1].superclass = 2; reader.types[2].kind = 2;
    proof = reader.proof(object_view(100));
    check(proof.status == probe::ViewStatus::invalid_kind && !proof.next_super,
          "an incompatible immediate superclass escaped as a valid edge");
    reader.types[2].kind = 3; reader.types[2].fail_kind = true;
    check(reader.proof(object_view(100)).status == probe::ViewStatus::unreadable,
          "unreadable superclass metadata looked like a terminal null link");
    reader.types[2].fail_kind = false; reader.types[1].fail_super = true;
    check(reader.proof(object_view(100)).status == probe::ViewStatus::unreadable,
          "an unreadable superclass pointer was silently normalized to null");
    check(reader.writes == 0, "lineage inspection created or published a model");
}

void object_lineage_bounds_cycles_and_reports_the_exact_link_limit() {
    auto reader = typed_probe_reader();
    reader.lineage_limit = 0;
    auto proof = reader.proof(object_view(100));
    check(proof.status == probe::ViewStatus::link_limit && !proof.next_super && proof.hops == 0 && reader.kind_reads == 1,
          "a zero link budget read or exposed the superclass metadata");
    reader.types[1].superclass = 0;
    check(reader.proof(object_view(100)).status == probe::ViewStatus::valid,
          "a terminal origin needed a nonexistent superclass budget");
    reader.types[1].superclass = 2; reader.lineage_limit = 1;
    proof = reader.proof(object_view(100, 2));
    check(proof.status == probe::ViewStatus::valid && proof.hops == 1, "the last permitted terminal superclass was dropped");
    reader.types[2].superclass = 3; reader.types[3] = {};
    proof = reader.proof(object_view(100, 2));
    check(proof.status == probe::ViewStatus::link_limit && proof.hops == 1 && !proof.next_super,
          "a nonterminal view at the link cap claimed complete inheritance coverage");
    reader.lineage_limit = 12; reader.types[2].superclass = 1;
    check(reader.proof(object_view(100, 2)).status == probe::ViewStatus::cycle,
          "a multitype superclass cycle did not terminate");
    reader.types[1].superclass = 1;
    check(reader.proof(object_view(100)).status == probe::ViewStatus::cycle,
          "a self superclass cycle escaped as a valid edge");
}

void asset_probe_reaches_inherited_records_without_reinterpreting_parent_headers() {
    auto reader = typed_probe_reader();
    reader.types[2].fields = {{object_view(200, 20, 20), "inherited-record"}};
    const auto result = typed_probe_walk(reader);
    check(result.complete() && result.candidates.size() == 1 && result.candidates[0].accepted &&
          result.candidates[0].path == "root/super/inherited-record", "an inherited-only asset record was not reached");
    check(result.counters.superclass_edges == 1 && result.counters.child_reads == 1 && reader.writes == 0,
          "a superclass consumed an own-field slot or invoked a writer");
    auto derived = typed_probe_reader();
    derived.types[1].superclass = 20;
    derived.objects[100].candidate = probe_candidate(100);
    const auto no_record = typed_probe_walk(derived);
    check(no_record.complete() && no_record.candidates.empty(), "a parent record view reinterpreted a derived object header");
}

void asset_probe_keeps_superclass_and_own_field_budgets_independent() {
    auto reader = typed_probe_reader();
    reader.types[1].fields.assign(128, {object_view(200, 20, 20), "own-record"});
    auto result = typed_probe_walk(reader);
    check(result.complete() && !result.limits.fields && result.counters.superclass_edges == 1 && reader.child_calls == 128 &&
          result.candidates.size() == 1, "128 own fields plus a superclass exceeded the field budget");
    reader = typed_probe_reader();
    reader.types[1].fields.assign(129, {object_view(200, 20, 20), "must-not-read"});
    reader.types[2].fields = {{object_view(200, 20, 20), "inherited-record"}};
    result = typed_probe_walk(reader);
    check(result.limits.fields && result.truncated && !result.unreadable && reader.child_calls == 1 &&
          result.candidates.size() == 1 && result.candidates[0].path == "root/super/inherited-record",
          "an oversized own-field table suppressed its independently bounded superclass");
    reader = typed_probe_reader();
    reader.types[1].fields = {{object_view(200, 20, 20), "own-record"}};
    probe::Limits limits; limits.inheritance = 0;
    result = typed_probe_walk(reader, limits);
    check(result.limits.inheritance && !result.limits.depth && !result.unreadable && result.counters.superclass_edges == 0 &&
          result.candidates.size() == 1, "an inheritance edge cap suppressed readable own fields or claimed complete coverage");
    limits.inheritance = 12; limits.depth = 0;
    result = typed_probe_walk(reader, limits);
    check(result.limits.depth && !result.limits.inheritance && result.candidates.empty(),
          "the graph depth limit was confused with the inheritance link limit");
    reader.lineage_limit = 0;
    result = typed_probe_walk(reader);
    check(result.limits.inheritance && result.counters.lineage_rejections == 1 && !result.unreadable,
          "a production lineage limit became unreadability or silently complete coverage");
}

void asset_probe_reproves_lineage_before_deferred_views_and_own_children() {
    auto reader = typed_probe_reader();
    reader.types[1].fields = {{object_view(200, 20, 20), "own-record"}};
    reader.before_describe = [&](probe::Node node) { if (node.type == 2) reader.types[1].superclass = 0; };
    auto result = typed_probe_walk(reader);
    check(result.unreadable && result.counters.lineage_rejections == 1 && result.candidates.size() == 1 &&
          result.candidates[0].path == "root/own-record", "a stale inherited view was read or suppressed its valid own sibling");
    reader = typed_probe_reader();
    reader.types[2].fields = {{object_view(200, 20, 20), "inherited-record"}};
    reader.types[3].superclass = 2;
    reader.before_describe = [&](probe::Node node) { if (node.type == 2) reader.types[1].superclass = 3; };
    result = typed_probe_walk(reader);
    // The queued view is still reachable through the newly observed chain. The read probe does
    // not promise that its borrowed graph path is an immutable snapshot of the superclass prefix.
    check(result.complete() && result.candidates.size() == 1 && result.counters.superclass_edges == 1,
          "a queued view that remained currently reachable was rejected as a stale snapshot");
    reader = typed_probe_reader();
    reader.types[1].superclass = 0;
    reader.types[1].fields = {{object_view(200, 20, 20), "must-not-read"}};
    reader.before_child = [&](probe::Node) { reader.objects[100].actual = 9; };
    result = typed_probe_walk(reader);
    check(result.unreadable && result.counters.lineage_rejections == 1 && result.candidates.empty() && reader.describes == 1,
          "an own child retained authority after its actual asset type changed");
    reader = typed_probe_reader(); reader.types[1].fail_super = true;
    result = typed_probe_walk(reader);
    check(result.unreadable && !result.truncated && result.counters.lineage_rejections == 1 && reader.writes == 0,
          "an unreadable lineage was not reported or performed a write");
}

void asset_probe_applies_graph_budgets_to_superclass_edges() {
    auto reader = typed_probe_reader();
    reader.types[2].fields = {{object_view(200, 20, 20), "inherited-record"}};
    probe::Limits limits; limits.nodes = 1;
    auto result = typed_probe_walk(reader, limits);
    check(result.limits.nodes && reader.describes == 1 && result.counters.superclass_edges == 0,
          "a superclass edge began after the graph node budget was consumed");
    reader = typed_probe_reader();
    limits = {}; limits.path = 9;
    result = typed_probe_walk(reader, limits);
    check(result.limits.path && reader.describes == 1 && result.counters.superclass_edges == 1,
          "a superclass edge bypassed the bounded graph path");
    reader = typed_probe_reader();
    reader.types[2].fields = {{object_view(200, 20, 20), "inherited-record"}};
    limits = {}; limits.inheritance = 1;
    result = typed_probe_walk(reader, limits);
    check(result.complete() && result.candidates.size() == 1 && result.counters.superclass_edges == 1,
          "the last permitted terminal superclass was excluded by graph policy");
    reader.types[2].superclass = 3; reader.types[3] = {};
    result = typed_probe_walk(reader, limits);
    check(result.limits.inheritance && result.candidates.size() == 1 && result.counters.superclass_edges == 1,
          "a nonterminal superclass at the inheritance cap was reported complete or lost its own field");
    reader = typed_probe_reader();
    reader.types[2].fields = {{object_view(200, 20, 20), "must-not-read"}};
    double now = 0;
    reader.before_describe = [&](probe::Node node) { if (node.type == 2) now = 21; };
    result = probe::walk(reader, std::vector<probe::Child>{{object_view(100), "root"}}, probe_expected, probe::Limits{}, [&] { return now; });
    check(result.limits.time && reader.describes == 2 && reader.child_calls == 0 && result.candidates.empty() && reader.writes == 0,
          "a superclass read that exceeded the deadline started an own-field read or adopted a candidate");
}

void asset_probe_preserves_provenance_in_alias_keys_and_refuses_forged_superclasses() {
    ProbeReader reader;
    reader.add(1, probe::NodeKind::asset, {}, probe_candidate(1));
    const auto first = object_view(1, 3, 10);
    const auto second = object_view(1, 3, 20);
    const auto aliases = probe::walk(reader, std::vector<probe::Child>{{first, "first"}, {second, "second"}, {first, "alias"}},
                                     probe_expected, probe::Limits{}, [] { return 0.; });
    check(aliases.complete() && reader.describes == 2 && aliases.counters.cycles == 1 &&
          aliases.candidates.size() == 1 && aliases.counters.duplicate_candidates == 1,
          "the visited identity lost origin provenance or duplicated an observed record");
    for (const auto node : {object_view(2, 2), object_view(1, 2, 9), probe::Node{2, 1, false, 1}, object_view(1, 0), object_view(1)}) {
        ProbeReader forged;
        auto& root = forged.add(1, probe::NodeKind::asset);
        root.description.superclass = probe::Child{node, "must-not-read"};
        const auto result = probe::walk(forged, std::vector<probe::Child>{{object_view(1), "root"}},
                                        probe_expected, probe::Limits{}, [] { return 0.; });
        check(result.unreadable && forged.describes == 1 && result.counters.superclass_edges == 0,
              "a forged superclass changed object base, provenance, object kind, or declaring view");
    }
    ProbeReader structure;
    structure.add(1, probe::NodeKind::structure).description.superclass = probe::Child{object_view(1, 2), "must-not-read"};
    const auto wrong_kind = probe::walk(structure, std::vector<probe::Child>{{object_view(1), "root"}},
                                       probe_expected, probe::Limits{}, [] { return 0.; });
    check(wrong_kind.unreadable && structure.describes == 1, "a value structure exposed an asset superclass edge");
}
// Source-only ownership fixtures: the fake list models references, not native notifications/rendering.
template<class Action> void row_policy_throws(Action&& action, const char* why) {
    bool threw = false;
    try { action(); } catch (const std::exception&) { threw = true; }
    check(threw, why);
}
struct RowsPolicyRoot {
    int id{};
    bool operator==(const RowsPolicyRoot&) const = default;
};
struct RowsPolicyFixture {
    RowPublication<RowsPolicyRoot, 10> roots;
    std::set<int> models, items;
    std::vector<int> live, cached;
    std::vector<bool> live_active;
    unsigned made{}, writes{}, bulk{}, elements{}, commits{}, destroys{}, verifies{};
    int mutate_then_throw{-1};
    int destroy_throws_for{};
    bool verify_ok{true};

    bool references_valid() const {
        return std::all_of(live.begin(), live.end(), [&](int id) { return models.contains(id) && items.contains(id); });
    }
    void make(int id) {
        roots.require_room(1); // Refusal must precede the simulated native allocation.
        check(!models.contains(id), "a fixture root was allocated twice");
        roots.track(RowsPolicyRoot{id});
        models.insert(id); items.insert(id); ++made;
    }
    void destroy(RowsPolicyRoot root) {
        ++destroys;
        check(std::find(live.begin(), live.end(), root.id) == live.end(), "a still-referenced root was destroyed");
        if (destroy_throws_for == root.id) throw std::runtime_error("destroy refused");
        models.erase(root.id); items.erase(root.id);
    }
    void reset_counts() { writes = bulk = elements = commits = destroys = verifies = 0; }
    void publish_prepared(const std::vector<int>& wanted) {
        auto next_cache = wanted; // Allocate the commit's storage before a write.
        roots.publish(live.size(), cached.size(), wanted.size(),
            [&](bool use_elements) {
                ++writes;
                if (use_elements) {
                    ++elements;
                    for (std::size_t i = 0; i < wanted.size(); ++i) {
                        live[i] = wanted[i]; live_active[i] = true;
                        if (mutate_then_throw == static_cast<int>(i))
                            throw std::runtime_error("write changed target before throwing");
                    }
                } else {
                    ++bulk; live = wanted; live_active.assign(wanted.size(), true);
                }
            },
            [&] { ++verifies; return verify_ok && live == wanted && references_valid(); },
            [&]() noexcept { cached.swap(next_cache); ++commits; },
            [&](RowsPolicyRoot root) { return std::find(cached.begin(), cached.end(), root.id) != cached.end(); },
            [&](RowsPolicyRoot root) { destroy(root); });
    }
    void show(const std::vector<int>& wanted) {
        const std::vector<std::string> names(cached.size(), "Barspin"), next_names(wanted.size(), "Barspin");
        const std::vector<std::uint64_t> ids(cached.begin(), cached.end()), next_ids(wanted.begin(), wanted.end());
        const auto fresh = fresh_rows(names, next_names, ids, next_ids, 1, 1);
        // This is the caller's existing fresh_rows no-op gate; RowPublication itself always attempts a batch.
        if (!fresh && cached.size() == wanted.size() && !roots.blocked()) return;
        std::size_t needed{};
        for (const int id : wanted) if (!models.contains(id)) ++needed;
        roots.require_room(needed);
        for (const int id : wanted) if (!models.contains(id)) make(id);
        publish_prepared(wanted);
    }
    void seed_five() {
        for (int id = 1; id <= 5; ++id) {
            std::vector<int> wanted;
            for (int old = id; old >= 1; --old) wanted.push_back(old);
            show(wanted);
        }
        reset_counts();
    }
    void clear(bool detached) {
        roots.clear([&] {
            if (!detached) return false;
            live.clear(); live_active.clear(); return true;
        }, [&](RowsPolicyRoot root) { destroy(root); });
        if (detached) cached.clear();
    }
};

void row_policy_seven_equal_names_use_growth_then_live_elements() {
    RowsPolicyFixture f;
    for (int id = 1; id <= 7; ++id) {
        std::vector<int> wanted;
        for (int old = id; old >= 1 && wanted.size() < most_tricks; --old) wanted.push_back(old);
        f.show(wanted);
        check(f.cached == wanted && f.live == wanted && f.references_valid(), "a repeated name lost an identity or live owner");
        check(!f.roots.blocked() && f.roots.size() == wanted.size(), "a completed batch left incorrect ownership");
    }
    check(f.bulk == 5 && f.elements == 2 && f.writes == 7 && f.commits == 7, "growth and count-preserving slides used the wrong publication route");
    check(f.made == 7 && f.destroys == 2 && !f.models.contains(1) && !f.models.contains(2), "successful slides did not retire only evicted roots");
    check(f.models == std::set<int>({3,4,5,6,7}) && f.items == f.models, "a kept or new root was retired");
    f.live_active[0] = false; // Arbitrary consumer state; no native behavior is asserted.
    f.reset_counts();
    f.show({7,6,5,4,3});
    check(f.writes == 0 && f.commits == 0 && f.destroys == 0 && f.made == 7 && !f.live_active[0],
          "unchanged identities rewrote the list or consumer state");
}

void row_policy_each_partial_element_write_preserves_all_referenced_roots() {
    for (int failed_slot = 0; failed_slot < 5; ++failed_slot) {
        RowsPolicyFixture f; f.seed_five(); f.make(6); f.mutate_then_throw = failed_slot;
        row_policy_throws([&] { f.publish_prepared({6,5,4,3,2}); }, "a mutate-then-throw write was accepted");
        check(f.roots.blocked() && f.roots.size() == 6 && f.commits == 0 && f.verifies == 0 && f.destroys == 0,
              "an ambiguous write committed or retired ownership");
        check(f.cached == std::vector<int>({5,4,3,2,1}) && f.references_valid() && f.models.size() == 6 && f.items == f.models,
              "partial publication lost old cache or a referenced root");
        check(f.live[static_cast<std::size_t>(failed_slot)] == 6 - failed_slot, "the fixture did not mutate the failing slot before throwing");
        row_policy_throws([&] { f.clear(false); }, "failed detach was accepted");
        check(f.destroys == 0 && f.roots.size() == 6 && f.references_valid(), "failed detach destroyed a possible owner");
        const auto made_before = f.made, writes_before = f.writes;
        row_policy_throws([&] { f.show({7,6,5,4,3}); }, "a blocked batch admitted another row update");
        check(f.made == made_before && f.writes == writes_before && !f.models.contains(7), "blocked retry allocated or wrote a new batch");
    }
}

void row_policy_false_verification_keeps_cache_and_roots() {
    RowsPolicyFixture f; f.seed_five(); f.make(6); f.verify_ok = false;
    row_policy_throws([&] { f.publish_prepared({6,5,4,3,2}); }, "false verification was accepted");
    check(f.roots.blocked() && f.live == std::vector<int>({6,5,4,3,2}) && f.cached == std::vector<int>({5,4,3,2,1}),
          "false verification advanced the cache or lost completed fake writes");
    check(f.verifies == 1 && f.commits == 0 && f.destroys == 0 && f.roots.size() == 6 && f.references_valid(),
          "false verification retired ambiguous owners");
    f.clear(true);
    check(f.roots.empty() && !f.roots.blocked() && f.models.empty() && f.items.empty() && f.cached.empty(), "verified detach did not release preserved roots");
}

void row_policy_actual_count_mismatch_stops_before_write() {
    RowsPolicyFixture f; f.seed_five(); f.make(99); f.live.push_back(99); f.live_active.push_back(true);
    row_policy_throws([&] { f.publish_prepared({5,4,3,2,1}); }, "an unexpected extra native slot was ignored");
    check(f.roots.blocked() && f.writes == 0 && f.commits == 0 && f.destroys == 0 && f.references_valid(),
          "count mismatch wrote or released owners");
}

void row_policy_room_failure_precedes_new_roots_and_writes() {
    RowPublication<RowsPolicyRoot, 2> roots;
    roots.track(RowsPolicyRoot{1});
    unsigned allocations{}, writes{};
    row_policy_throws([&] {
        roots.require_room(2);
        ++allocations;
        roots.track(RowsPolicyRoot{2});
        ++writes;
    }, "a batch exceeded fixed ownership capacity");
    check(allocations == 0 && writes == 0 && roots.size() == 1, "failed preparation allocated or wrote before admission");
}

void row_policy_clear_that_empties_then_throws_retains_ownership() {
    RowsPolicyFixture f; f.seed_five();
    row_policy_throws([&] {
        f.roots.clear([&]() -> bool {
            f.live.clear(); f.live_active.clear();
            throw std::runtime_error("detach changed target before throwing");
        }, [&](RowsPolicyRoot root) { f.destroy(root); });
    }, "an unverified detach exception was accepted");
    check(f.live.empty() && f.roots.blocked() && f.roots.size() == 5 && f.destroys == 0 && f.models.size() == 5,
          "an empty-but-unverified target released roots");
    f.clear(true);
    check(f.roots.empty() && !f.roots.blocked() && f.destroys == 5 && f.models.empty() && f.items.empty(),
          "a later verified detach did not release the retained roots once");
}

void row_policy_destroy_failure_after_commit_keeps_unreleased_owner() {
    RowsPolicyFixture f; f.seed_five(); f.make(6); f.destroy_throws_for = 1;
    row_policy_throws([&] { f.publish_prepared({6,5,4,3,2}); }, "failed old-root destruction was ignored");
    check(f.cached == std::vector<int>({6,5,4,3,2}) && f.live == f.cached && f.commits == 1 && f.references_valid(),
          "post-commit cleanup failure undid cache or live ownership");
    check(f.roots.blocked() && f.roots.size() == 6 && f.models.contains(1), "failed destruction untracked the unreleased root");
    f.destroy_throws_for = 0;
    f.clear(true);
    check(f.roots.empty() && f.models.empty() && f.items.empty() && !f.roots.blocked(), "post-commit cleanup could not finish after detach");
}

void row_policy_partial_cleanup_untracks_only_successful_destroys() {
    RowPublication<RowsPolicyRoot, 3> roots;
    roots.track(RowsPolicyRoot{1}); roots.track(RowsPolicyRoot{2}); roots.track(RowsPolicyRoot{3});
    std::vector<int> released;
    row_policy_throws([&] {
        roots.clear([] { return true; }, [&](RowsPolicyRoot root) {
            if (!released.empty()) throw std::runtime_error("later cleanup refused");
            released.push_back(root.id);
        });
    }, "partial cleanup failure was ignored");
    check(roots.blocked() && roots.size() == 2 && released.size() == 1, "cleanup forgot a failed root or retained a successfully destroyed one");
    const int first = released.front();
    roots.clear([] { return true; }, [&](RowsPolicyRoot root) {
        check(root.id != first, "retry destroyed an already released root");
        released.push_back(root.id);
    });
    check(roots.empty() && !roots.blocked() && released.size() == 3, "retry did not finish only remaining ownership");
}

void row_policy_failed_parent_detach_preserves_children() {
    RowsPolicyFixture f; f.seed_five();
    bool parent_attached = true;
    row_policy_throws([&] {
        f.roots.clear([&] { return !parent_attached; }, [&](RowsPolicyRoot root) { f.destroy(root); });
    }, "a live parent was treated as detached");
    check(f.roots.blocked() && f.models.size() == 5 && f.destroys == 0 && f.references_valid(), "failed parent detach released child roots");
    parent_attached = false; f.live.clear(); f.live_active.clear();
    f.roots.clear([&] { return !parent_attached; }, [&](RowsPolicyRoot root) { f.destroy(root); });
    check(f.roots.empty() && f.models.empty() && f.items.empty(), "verified parent death did not permit child cleanup");
}

void row_policy_registry_replacement_forgets_without_destroying() {
    RowsPolicyFixture f; f.seed_five(); f.make(6); f.mutate_then_throw = 0;
    row_policy_throws([&] { f.publish_prepared({6,5,4,3,2}); }, "fixture did not enter ambiguous ownership");
    const auto old_models = f.models;
    f.roots.manager_replaced();
    check(f.roots.empty() && !f.roots.blocked() && f.destroys == 0 && f.models == old_models,
          "registry replacement destroyed through another manager or kept blocked bookkeeping");
    f.roots.require_room(10);
}

void row_policy_failed_restart_clear_stays_blocked_after_opening_edge() {
    RowsPolicyFixture f; f.seed_five();
    LineStart line;
    bool restart_pending = line.shown(false);
    check(restart_pending, "a new line did not request its initial clear");
    row_policy_throws([&] { f.clear(false); }, "restart accepted an unverified clear");
    check(!line.shown(false) && restart_pending && f.roots.blocked(), "consuming the opening edge dropped pending cleanup");
    const auto made = f.made;
    row_policy_throws([&] { f.show({6}); }, "a consumed opening edge bypassed failed restart cleanup");
    check(f.made == made && f.writes == 0 && f.references_valid(), "restart failure admitted new roots or writes");
    f.clear(true); restart_pending = false;
    f.show({6});
    check(!restart_pending && !f.roots.blocked() && f.live == std::vector<int>({6}) && f.cached == f.live,
          "a verified restart could not resume publication");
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
        row_identities_distinguish_equal_names();
        seven_equal_names_each_make_one_row();
        missed_ui_drains_keep_each_retained_identity();
        owner_and_closed_boundaries_survive_a_missed_drain();
        a_deferred_row_update_keeps_its_pending_generation();
        row_policy_seven_equal_names_use_growth_then_live_elements();
        row_policy_each_partial_element_write_preserves_all_referenced_roots();
        row_policy_false_verification_keeps_cache_and_roots();
        row_policy_actual_count_mismatch_stops_before_write();
        row_policy_room_failure_precedes_new_roots_and_writes();
        row_policy_clear_that_empties_then_throws_retains_ownership();
        row_policy_destroy_failure_after_commit_keeps_unreleased_owner();
        row_policy_partial_cleanup_untracks_only_successful_destroys();
        row_policy_failed_parent_detach_preserves_children();
        row_policy_registry_replacement_forgets_without_destroying();
        row_policy_failed_restart_clear_stays_blocked_after_opening_edge();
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
        object_lineage_checks_scope_and_header_before_metadata();
        object_lineage_proves_views_and_rejects_stale_or_incompatible_links();
        object_lineage_bounds_cycles_and_reports_the_exact_link_limit();
        asset_probe_reaches_inherited_records_without_reinterpreting_parent_headers();
        asset_probe_keeps_superclass_and_own_field_budgets_independent();
        asset_probe_reproves_lineage_before_deferred_views_and_own_children();
        asset_probe_applies_graph_budgets_to_superclass_edges();
        asset_probe_preserves_provenance_in_alias_keys_and_refuses_forged_superclasses();
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
    std::cout << "score line tests passed\n";
    return 0;
}
