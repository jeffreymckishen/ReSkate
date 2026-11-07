#include "Extension/Skater/pose_selected_trace.h"
#include <cmath>
#include <cstddef>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <limits>
#include <memory>
#include <string>
#include <vector>

namespace {
using namespace dingosdk;
using namespace pose_selected_trace;
std::uint32_t assertions{}, cases{};
void check(bool ok, const char* message) {
    ++assertions;
    if (ok) return;
    std::cerr << "FAILED: " << message << '\n';
    std::exit(1);
}
bool close_position(const anim_studio::Vec3& a, const anim_studio::Vec3& b) {
    return std::abs(a[0] - b[0]) < 1e-4f && std::abs(a[1] - b[1]) < 1e-4f && std::abs(a[2] - b[2]) < 1e-4f;
}
Selection selection() { return *parse(L"10,11,12"); }
std::vector<NativeBone> made_pose() {
    std::vector<NativeBone> pose(anim_studio::skeleton_joints);
    for (std::size_t i = 0; i < pose.size(); ++i)
        pose[i] = {{1, 1, 1, 1000.0f + static_cast<float>(i)}, {0, 0, 0, 1}, {0, 0, 0, -1000.0f - static_cast<float>(i)}};
    pose[1].position[0] = 3;
    pose[1].position[1] = 1;
    pose[1].position[2] = 2;
    pose[7].position[0] = .1f;
    pose[7].position[1] = .5f;
    pose[8].position[1] = .2f;
    pose[9].position[1] = -.5f;
    pose[10].position[1] = -.5f;
    pose[11].position[0] = .2f;
    pose[12].position[0] = .1f;
    pose[12].position[1] = .1f;
    return pose;
}
Plan plan() {
    Plan out;
    out.eligible = true;
    out.publication = 42;
    out.at = 99.9;
    out.weight = 1;
    return out;
}
Identity identity() { return {1, 2, 3, 0, 0}; }
Readback readback(const std::vector<NativeBone>& pose) {
    Readback out;
    out.binding_before = out.binding_after = 1;
    out.began = 100.004;
    out.ended = 100.005;
    out.read = snapshot(selection(), pose, out.observed) ? 1u : 0u;
    return out;
}
struct Fixture {
    std::unique_ptr<Capture> capture = std::make_unique<Capture>(selection());
    std::vector<NativeBone> native = made_pose(), original = native, restore;
    pose_replay::Written written;
    pose_replay::Range range;
    Ticket ticket;
    Fixture() {
        ticket = capture->begin(plan(), identity(), native, 100, 100.001, true);
        check(ticket.valid, "a selected observation starts");
        pose_replay::Entry request;
        request.joint = 10;
        request.place = pose_place::Place{};
        request.place->frame = pose_place::Frame::world;
        request.place->rotation = anim_studio::axis_angle({0, 0, 1}, 1.57079632679f);
        check(pose_replay::draw(native, std::span<const pose_replay::Entry>(&request, 1), 1, written, restore, range),
              "the existing sparse replay applies its request");
        check(capture->prepare(ticket, native, restore, range), "the trace describes the resolved write and restore baseline");
        capture->written(ticket, true, true, 100.002, 100.003, readback(native));
    }
    void put_back() { std::copy(restore.begin(), restore.end(), native.begin() + range.first); }
};
void selectors_are_small_and_explicit() {
    ++cases;
    const auto selected = parse(L"10,11,12");
    check(selected && selected->count == 3 && selected->joints[2] == 12, "three explicit indices retain their order");
    check(parse(L"0") && parse(L"394") && parse(L"1,7"), "the full supported skeleton index range can be observed");
    for (const auto text : {L"", L" ", L"-1", L"395", L"9999999999999999", L"1,1", L"1,2,3,4", L"1,", L",1", L"1 2", L"1,,2", L"1x"})
        check(!parse(text), "an invalid, duplicate or oversized selection is refused");
    Header header;
    check(header.version == 2 && header.render_receipt == 0 && header.record_capacity == capacity,
          "selected observations use a bounded version-two CPU-only schema");
    check(allowed_path(L"R:\\captures\\run_123\\pose-selected-native-trace.bin"),
          "an explicit run-owned output path is permitted");
    for (const auto path : {L"C:\\trace.bin", L"R:\\captures\\..\\pose-selected-native-trace.bin", L"R:\\captures\\.\\pose-selected-native-trace.bin",
                            L"R:\\captures\\run\\other.bin", L"R:\\captures\\\\pose-selected-native-trace.bin",
                            L"\\\\server\\share\\pose-selected-native-trace.bin", L"\\\\?\\R:\\pose-selected-native-trace.bin",
                            L"captures\\pose-selected-native-trace.bin", L"R:captures\\pose-selected-native-trace.bin",
                            L"R:\\captures:stream\\pose-selected-native-trace.bin", L"R:\\con.txt\\pose-selected-native-trace.bin",
                            L"R:\\LPT1\\pose-selected-native-trace.bin", L"R:\\captures.\\pose-selected-native-trace.bin",
                            L"R:\\captures \\pose-selected-native-trace.bin"})
        check(!allowed_path(path), "a relative, remote, device, stream, ambiguous or traversing output path is refused");
}
void a_parent_turn_keeps_child_locals_and_moves_their_worlds() {
    ++cases;
    Fixture f;
    const auto& row = f.capture->rows[0];
    check(row.resolved.count == 3 && row.first == 10 && row.last == 11, "unrequested descendants are observed outside the one-joint write range");
    check(std::memcmp(&f.original[11], &f.native[11], sizeof(NativeBone)) == 0 &&
          std::memcmp(&f.original[12], &f.native[12], sizeof(NativeBone)) == 0, "the descendant native local lanes are untouched");
    const auto anchor = row.resolved.joints[0].world.position;
    check(close_position(row.resolved.joints[1].world.position, {anchor[0], anchor[1] + .2f, anchor[2]}), "the first child follows the parent's quarter turn");
    check(close_position(row.resolved.joints[2].world.position, {anchor[0] - .1f, anchor[1] + .1f, anchor[2]}), "the second child follows the same composed frame");
    check(equal_lanes(row.resolved, row.after.observed), "actual post-write selected lanes match the prepared native buffer");
    check(f.native[10].scale[3] == f.original[10].scale[3] && f.native[10].position[3] == f.original[10].position[3],
          "the opaque fourth lanes survive the existing replay");
    check(std::all_of(row.resolved.placement_reserved.begin(), row.resolved.placement_reserved.end(), [](auto v) { return v == 0; }) &&
          std::all_of(row.resolved.reserved.begin(), row.resolved.reserved.end(), [](auto v) { return v == 0; }) &&
          std::all_of(row.resolved.joints[0].reserved.begin(), row.resolved.joints[0].reserved.end(), [](auto v) { return v == 0; }),
          "the trace's explicit reserved bytes start at zero");
}
void a_restore_requires_observed_bytes() {
    ++cases;
    Fixture f;
    f.put_back();
    f.capture->finish(f.ticket, f.ticket.identity, true, true, readback(f.native));
    const auto& row = f.capture->rows[0];
    check(row.complete && !row.unpaired && row.restore_attempted && row.restore_succeeded && row.restored.read && row.restored_equal,
          "a matching write and actual restore readback close one paired observation");
    check(equal_lanes(row.before, row.restored.observed), "selected native lanes return exactly to their saved values");
    check(!f.ticket.valid, "a completed ticket cannot be reused");
    Fixture missing;
    missing.put_back();
    auto unreadable = readback(missing.native);
    unreadable.read = 0;
    missing.capture->finish(missing.ticket, missing.ticket.identity, true, true, unreadable);
    check(missing.capture->rows[0].unpaired && !missing.capture->rows[0].restored_equal,
          "a successful restore call without readback is explicitly unpaired");
}
void wrong_owners_and_old_write_tokens_do_not_pair() {
    ++cases;
    for (int field = 0; field < 5; ++field) {
        Fixture f;
        f.put_back();
        auto changed = f.ticket.identity;
        if (field == 0) ++changed.component;
        else if (field == 1) ++changed.buffer;
        else if (field == 2) ++changed.interface;
        else if (field == 3) ++changed.publication;
        else ++changed.write;
        f.capture->finish(f.ticket, changed, true, true, readback(f.native));
        check(f.capture->rows[0].complete && f.capture->rows[0].unpaired && !f.capture->rows[0].restored_equal,
              "each owner, publication and write mismatch refuses a pair");
    }
    Fixture f;
    const auto old = f.ticket;
    f.capture->abandon(f.ticket);
    auto changed = identity();
    ++changed.component;
    auto next = f.capture->begin(plan(), changed, f.original, 100.2, 100.201, true);
    check(next.valid && f.capture->rows[1].owner_epoch == 2, "a new component is a distinct opaque owner epoch");
    auto forged = old;
    forged.row = next.row;
    f.capture->finish(forged, forged.identity, true, true, readback(f.original));
    check(!f.capture->rows[1].complete, "an old write cannot finish a newer row at another index");
}
void readback_failure_and_opaque_lane_mismatch_remain_visible() {
    ++cases;
    Fixture f;
    f.put_back();
    f.native[10].position[3] += 1;
    f.capture->finish(f.ticket, f.ticket.identity, true, true, readback(f.native));
    check(!f.capture->rows[0].unpaired && !f.capture->rows[0].restored_equal,
          "a paired restore whose opaque lane differs is not called exact");
    Fixture owner_changed;
    owner_changed.put_back();
    auto changed = readback(owner_changed.native);
    changed.binding_after = 0;
    owner_changed.capture->finish(owner_changed.ticket, owner_changed.ticket.identity, true, true, changed);
    check(owner_changed.capture->rows[0].unpaired && !owner_changed.capture->rows[0].restored_equal,
          "a component or layout bookend change prevents a restore claim");
    Fixture failed;
    failed.capture->written(failed.ticket, true, false, 100.002, 100.003, {});
    check(failed.capture->rows[0].complete && !failed.capture->rows[0].write_succeeded && !failed.ticket.valid,
          "a refused native write ends without pretending restoration was needed");
}
void sampling_and_sealing_do_not_overwrite_pending_evidence() {
    ++cases;
    auto capture = std::make_unique<Capture>(selection(), 2);
    const auto native = made_pose();
    auto first = capture->begin(plan(), identity(), native, 100, 100.001, true);
    check(first.valid, "first bounded sample starts");
    check(!capture->begin(plan(), identity(), native, 100.05, 100.051, true).valid && capture->skipped == 1,
          "calls inside the period do not allocate rows");
    auto second = capture->begin(plan(), identity(), native, 100.2, 100.201, true);
    check(second.valid && capture->count == 2, "the second admitted sample fills its own row");
    check(!capture->begin(plan(), identity(), native, 100.4, 100.401, true).valid && capture->reason == Reason::capacity,
          "a full capture seals instead of overwriting its oldest row");
    check(capture->rows[0].complete && capture->rows[0].unpaired && capture->rows[1].unpaired,
          "sealing explicitly closes outstanding writes as unpaired");
    auto timed = std::make_unique<Capture>(selection());
    check(timed->begin(plan(), identity(), native, 200, 200.001, true).valid, "duration capture starts");
    check(!timed->begin(plan(), identity(), native, 205.01, 205.011, true).valid && timed->reason == Reason::duration,
          "the five-second deadline stops the capture");
    check(timed->count == 1 && timed->rows[0].unpaired, "duration does not invent a completed native restore");
}
void broken_snapshots_and_missing_binding_are_refused() {
    ++cases;
    auto capture = std::make_unique<Capture>(selection());
    auto native = made_pose();
    check(!capture->begin(plan(), identity(), native, 100, 100.001, false).valid, "an unproved component binding is refused before capture");
    native[10].position[0] = std::numeric_limits<float>::quiet_NaN();
    check(!capture->begin(plan(), identity(), native, 100, 100.001, true).valid && capture->invalid == 2,
          "a selected nonfinite joint is refused rather than serialized as a valid observation");
    native = made_pose();
    Snapshot observed;
    check(!snapshot(selection(), std::span<const NativeBone>(native.data(), native.size() - 1), observed),
          "an unexpected skeleton size is refused");
}
void print_layout() {
    using Field = std::pair<std::string_view, std::size_t>;
    const auto type = [](std::string_view name, std::size_t bytes, std::initializer_list<Field> fields) {
        std::cout << ",\"" << name << "\":{\"bytes\":" << bytes << ",\"offsets\":{";
        bool comma = false;
        for (const auto& [field, at] : fields) {
            if (comma) std::cout << ',';
            std::cout << '"' << field << "\":" << at;
            comma = true;
        }
        std::cout << "}}";
    };
#define TRACE_FIELD(Type, Name) Field{#Name, offsetof(Type, Name)}
    std::cout << "{\"kind\":\"pose_selected_trace_layout\",\"version\":" << Header{}.version << ",\"magic\":\"RSPSEL2\",\"byte_order\":\"little\"";
    type("header", sizeof(Header), {TRACE_FIELD(Header, magic), TRACE_FIELD(Header, version), TRACE_FIELD(Header, header_bytes),
        TRACE_FIELD(Header, record_bytes), TRACE_FIELD(Header, count), TRACE_FIELD(Header, render_receipt), TRACE_FIELD(Header, record_capacity),
        TRACE_FIELD(Header, skipped), TRACE_FIELD(Header, invalid), TRACE_FIELD(Header, dropped), TRACE_FIELD(Header, reason),
        TRACE_FIELD(Header, selection), TRACE_FIELD(Header, started), TRACE_FIELD(Header, ended)});
    type("selection", sizeof(Selection), {TRACE_FIELD(Selection, joints), TRACE_FIELD(Selection, count)});
    type("joint", sizeof(anim_studio::Joint), {TRACE_FIELD(anim_studio::Joint, scale), TRACE_FIELD(anim_studio::Joint, rotation), TRACE_FIELD(anim_studio::Joint, position)});
    type("native_bone", sizeof(NativeBone), {TRACE_FIELD(NativeBone, scale), TRACE_FIELD(NativeBone, rotation), TRACE_FIELD(NativeBone, position)});
    type("native_lanes", sizeof(NativeLanes), {TRACE_FIELD(NativeLanes, scale), TRACE_FIELD(NativeLanes, rotation), TRACE_FIELD(NativeLanes, position)});
    type("observed", sizeof(Observed), {TRACE_FIELD(Observed, joint), TRACE_FIELD(Observed, local), TRACE_FIELD(Observed, world), TRACE_FIELD(Observed, lanes)});
    type("snapshot", sizeof(Snapshot), {TRACE_FIELD(Snapshot, placement), TRACE_FIELD(Snapshot, joints), TRACE_FIELD(Snapshot, count)});
    type("readback", sizeof(Readback), {TRACE_FIELD(Readback, binding_before), TRACE_FIELD(Readback, binding_after), TRACE_FIELD(Readback, read),
        TRACE_FIELD(Readback, began), TRACE_FIELD(Readback, ended), TRACE_FIELD(Readback, observed)});
    type("record", sizeof(Record), {TRACE_FIELD(Record, publication), TRACE_FIELD(Record, write), TRACE_FIELD(Record, owner_epoch),
        TRACE_FIELD(Record, animation_at), TRACE_FIELD(Record, before_started), TRACE_FIELD(Record, before_done), TRACE_FIELD(Record, poke_started),
        TRACE_FIELD(Record, poke_done), TRACE_FIELD(Record, weight), TRACE_FIELD(Record, first), TRACE_FIELD(Record, last), TRACE_FIELD(Record, before_binding),
        TRACE_FIELD(Record, prepared), TRACE_FIELD(Record, write_attempted), TRACE_FIELD(Record, write_succeeded), TRACE_FIELD(Record, restore_attempted),
        TRACE_FIELD(Record, restore_succeeded), TRACE_FIELD(Record, restored_equal), TRACE_FIELD(Record, unpaired), TRACE_FIELD(Record, complete),
        TRACE_FIELD(Record, animation), TRACE_FIELD(Record, before), TRACE_FIELD(Record, resolved), TRACE_FIELD(Record, restore_expected),
        TRACE_FIELD(Record, after), TRACE_FIELD(Record, restored)});
    std::cout << "}\n";
#undef TRACE_FIELD
}
} // namespace

int main() {
    selectors_are_small_and_explicit();
    a_parent_turn_keeps_child_locals_and_moves_their_worlds();
    a_restore_requires_observed_bytes();
    wrong_owners_and_old_write_tokens_do_not_pair();
    readback_failure_and_opaque_lane_mismatch_remain_visible();
    sampling_and_sealing_do_not_overwrite_pending_evidence();
    broken_snapshots_and_missing_binding_are_refused();
    std::cout << "Selected pose trace: " << cases << " constructed cases, " << assertions << " assertions\n";
    print_layout();
}
