#pragma once
// Private trial instrumentation only. This header is deliberately absent from the public change.
#if defined(DINGOSDK_DEV_TOOLS)
#include "Extension/Skater/pose_replay.h"
#include <Windows.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <new>
#include <iterator>
#include <optional>
#include <span>
#include <string_view>
#include <type_traits>

namespace dingosdk::pose_render_trace {
using anim_studio::Joint;
using anim_studio::Vec3;
constexpr std::size_t capacity = 1024;
constexpr wchar_t output_path[] = L"E:\\RESKATE DEV\\score-line-validation\\pose-render-native-trace-private.bin";
enum class Mode : unsigned { armed, capturing, sealed, flushing, done };
enum class Reason : std::uint32_t { duration = 1, capacity = 2, no_eligible_start = 3 };
struct Plan {
    bool eligible{};
    std::uint64_t publication{};
    std::uint32_t joint{}, first{}, last{};
    double animation_at{};
    Joint root_a;
    Vec3 target{};
    std::array<Joint, anim_studio::skeleton_joints> old_local;
};
struct Record {
    std::uint64_t publication{}, owner_epoch{}, reserved_identity{};
    double animation_at{}, publication_at{};
    double pre_read_started{}, pre_read_done{}, poke_started{}, poke_done{}, post_read_started{}, post_read_done{};
    std::uint32_t joint{}, first{}, last{}, reserved{};
    Joint root_a, root_b_before, root_b_after;
    Vec3 target{}, old_counterfactual{}, native_after_poke{};
    std::array<Joint, anim_studio::skeleton_joints> old_local;
    std::uint32_t tail_reserved{};
};
struct Header {
    char magic[8]{'R', 'S', 'P', 'O', 'S', 'E', '1', '\0'};
    std::uint32_t version{1}, header_bytes{sizeof(Header)}, record_bytes{sizeof(Record)}, count{};
    std::uint32_t seal_reason{}, render_receipt{}, dropped{}, record_capacity{capacity};
    double capture_started{}, capture_ended{};
};
static_assert(std::is_trivially_copyable_v<Record> && std::is_standard_layout_v<Record>);
static_assert(sizeof(Joint) == 40 && sizeof(Header) == 56 && sizeof(Record) == 16064);
static_assert(offsetof(Record, root_a) == 104 && offsetof(Record, old_local) == 260);
struct State {
    SRWLOCK lock = SRWLOCK_INIT;
    std::atomic<Mode> mode{Mode::armed};
    std::atomic<std::uint32_t> dropped{};
    double armed_at{}, started{}, ended{};
    std::atomic<double> deadline{};
    std::uint64_t publication{}; // animation producer, under the existing pending-pose mutex
    std::uintptr_t component{}, buffer{}; // private identity comparison only; never written to the trace
    std::uint64_t owner_epoch{};
    std::uint32_t count{};
    Reason reason{Reason::duration};
    std::array<Record, capacity> rows;
    std::array<Joint, anim_studio::skeleton_joints> old_work; // render producer, under pending-pose mutex
};
inline std::atomic<State*> current{};
inline bool active(State* state) noexcept {
    if (!state) return false;
    const auto mode = state->mode.load(std::memory_order_acquire);
    return mode == Mode::armed || mode == Mode::capturing;
}
inline bool wanted(const Plan& plan) noexcept {
    return plan.eligible && active(current.load(std::memory_order_acquire));
}
inline Joint joint_of(const pose_replay::NativeBone& b) noexcept {
    return {{b.scale[0], b.scale[1], b.scale[2]}, b.rotation, {b.position[0], b.position[1], b.position[2]}};
}
// The client consumes this opt-in once. The exact path and CREATE_NEW prevent arbitrary writes or
// overwriting evidence. Allocate the entire bounded capture before making it visible to producers.
inline void configure(double now) noexcept {
    static bool tried = false; // client thread only
    if (tried) return;
    tried = true;
    wchar_t requested[512]{};
    const auto count = GetEnvironmentVariableW(L"RESKATE_POSE_RENDER_TRACE_FILE", requested, 512);
    if (count != std::size(output_path) - 1 || std::wstring_view(requested, count) != output_path ||
        GetFileAttributesW(output_path) != INVALID_FILE_ATTRIBUTES) return;
    auto* state = new (std::nothrow) State;
    if (!state) return;
    state->armed_at = now;
    current.store(state, std::memory_order_release);
}
inline void publish(Plan& plan, std::span<const Joint> posed, std::span<const pose_replay::Entry> entries,
                    float weight, std::uint32_t first, std::uint32_t last, double at) noexcept {
    plan.eligible = false;
    auto* state = current.load(std::memory_order_acquire);
    if (!active(state) || weight != 1.0f || posed.size() != anim_studio::skeleton_joints || first >= last || last > posed.size()) return;
    // The old cached-bone path refused its entire interval if even an unrequested intermediate
    // joint was broken. Do not record a counterfactual publication that path could not have made.
    for (std::uint32_t i = first; i < last; ++i) if (!anim_studio::finite(posed[i])) return;
    // The API has already put the requests in dependency order. A full-weight world position has
    // an unambiguous target; partial weights and the other layer combinations are outside this trace.
    for (const auto& entry : entries) {
        if (entry.joint < 2 || entry.joint >= posed.size() || !entry.place ||
            entry.place->frame != pose_place::Frame::world || !entry.place->position) continue;
        plan.publication = ++state->publication;
        plan.joint = entry.joint;
        plan.first = first;
        plan.last = last;
        plan.animation_at = at;
        plan.root_a = anim_studio::world(posed, anim_studio::placement_joint);
        plan.target = *entry.place->position;
        std::copy(posed.begin() + first, posed.begin() + last, plan.old_local.begin() + first);
        plan.eligible = anim_studio::finite(plan.root_a) && anim_studio::finite(anim_studio::world(posed, entry.joint));
        return;
    }
}
struct Observation {
    Joint root_b_before;
    Vec3 old_counterfactual{};
    std::uint64_t owner_epoch{};
};
struct Bookends {
    double pre_read_started{}, pre_read_done{}, poke_started{}, poke_done{}, post_read_started{}, post_read_done{};
};
// This function and append are called only while the existing pending-pose mutex is held.
// All storage is fixed. world() uses a fixed stack chain and performs no allocation.
inline std::optional<Observation> before(const Plan& plan, std::span<const pose_replay::NativeBone> native,
                                         std::uintptr_t component, std::uintptr_t buffer) noexcept {
    auto* state = current.load(std::memory_order_acquire);
    if (!active(state) || !plan.eligible || native.size() != state->old_work.size()) return std::nullopt;
    for (std::size_t i = 0; i < native.size(); ++i) state->old_work[i] = joint_of(native[i]);
    Observation result;
    if (state->component != component || state->buffer != buffer) {
        state->component = component;
        state->buffer = buffer;
        ++state->owner_epoch;
    }
    result.owner_epoch = state->owner_epoch;
    result.root_b_before = anim_studio::world(state->old_work, anim_studio::placement_joint);
    // Reproduce the old contiguous cached interval, including unrequested intermediate bones.
    std::copy(plan.old_local.begin() + plan.first, plan.old_local.begin() + plan.last, state->old_work.begin() + plan.first);
    const auto old = anim_studio::world(state->old_work, static_cast<std::uint16_t>(plan.joint));
    if (!anim_studio::finite(result.root_b_before) || !anim_studio::finite(old)) return std::nullopt;
    result.old_counterfactual = old.position;
    return result;
}
inline void seal(State& state, Reason reason, double now) noexcept {
    state.reason = reason;
    state.ended = now;
    // The final row and count are complete before a client can claim the immutable capture.
    state.mode.store(Mode::sealed, std::memory_order_release);
}
inline void append(const Plan& plan, const Observation& observation,
                   std::span<const pose_replay::NativeBone> outgoing, const Bookends& times) noexcept {
    auto* state = current.load(std::memory_order_acquire);
    if (!active(state) || !plan.eligible || outgoing.size() != state->old_work.size()) return;
    for (std::size_t i = 0; i < outgoing.size(); ++i) state->old_work[i] = joint_of(outgoing[i]);
    const auto replay = anim_studio::world(state->old_work, static_cast<std::uint16_t>(plan.joint));
    const auto root_b_after = anim_studio::world(state->old_work, anim_studio::placement_joint);
    if (!anim_studio::finite(replay) || !anim_studio::finite(root_b_after)) return;
    const double now = times.post_read_done;
    if (!TryAcquireSRWLockExclusive(&state->lock)) { state->dropped.fetch_add(1, std::memory_order_relaxed); return; }
    if (!active(state)) { ReleaseSRWLockExclusive(&state->lock); return; }
    if (state->mode.load(std::memory_order_relaxed) == Mode::armed) {
        state->started = now;
        state->deadline.store(now + 10.0, std::memory_order_release);
        state->mode.store(Mode::capturing, std::memory_order_release);
    }
    if (now >= state->deadline.load(std::memory_order_relaxed)) {
        seal(*state, Reason::duration, now);
        ReleaseSRWLockExclusive(&state->lock);
        return;
    }
    auto& row = state->rows[state->count];
    row.publication = plan.publication;
    row.owner_epoch = observation.owner_epoch;
    row.animation_at = plan.animation_at;
    row.publication_at = now;
    row.pre_read_started = times.pre_read_started;
    row.pre_read_done = times.pre_read_done;
    row.poke_started = times.poke_started;
    row.poke_done = times.poke_done;
    row.post_read_started = times.post_read_started;
    row.post_read_done = times.post_read_done;
    row.joint = plan.joint;
    row.first = plan.first;
    row.last = plan.last;
    row.root_a = plan.root_a;
    row.root_b_before = observation.root_b_before;
    row.root_b_after = root_b_after;
    row.target = plan.target;
    row.old_counterfactual = observation.old_counterfactual;
    row.native_after_poke = replay.position;
    std::copy(plan.old_local.begin() + plan.first, plan.old_local.begin() + plan.last, row.old_local.begin() + plan.first);
    if (++state->count == capacity) seal(*state, Reason::capacity, now);
    ReleaseSRWLockExclusive(&state->lock);
}
inline void missed() noexcept {
    if (auto* state = current.load(std::memory_order_acquire); active(state))
        state->dropped.fetch_add(1, std::memory_order_relaxed);
}
// The client takes the seal, then does the two bounded writes without holding either render mutex.
// No producer can append after sealing. An idle game also seals an unfinished or never-started trace.
inline std::optional<DWORD> tick(double now) noexcept {
    configure(now);
    auto* state = current.load(std::memory_order_acquire);
    if (!state) return std::nullopt;
    auto mode = state->mode.load(std::memory_order_acquire);
    if ((mode == Mode::armed && now - state->armed_at >= 180.0) ||
        (mode == Mode::capturing && now >= state->deadline.load(std::memory_order_acquire))) {
        AcquireSRWLockExclusive(&state->lock);
        mode = state->mode.load(std::memory_order_acquire);
        if (mode == Mode::armed && now - state->armed_at >= 180.0) seal(*state, Reason::no_eligible_start, now);
        else if (mode == Mode::capturing && now >= state->deadline.load(std::memory_order_acquire)) seal(*state, Reason::duration, now);
        ReleaseSRWLockExclusive(&state->lock);
    }
    mode = Mode::sealed;
    if (!state->mode.compare_exchange_strong(mode, Mode::flushing, std::memory_order_acq_rel)) return std::nullopt;
    Header header;
    header.count = state->count;
    header.seal_reason = static_cast<std::uint32_t>(state->reason);
    header.dropped = state->dropped.load(std::memory_order_relaxed);
    header.capture_started = state->started;
    header.capture_ended = state->ended;
    DWORD error = ERROR_SUCCESS;
    const auto file = CreateFileW(output_path, GENERIC_WRITE, FILE_SHARE_READ, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) error = GetLastError();
    else {
        DWORD wrote{};
        const auto bytes = static_cast<DWORD>(state->count * sizeof(Record));
        if (!WriteFile(file, &header, static_cast<DWORD>(sizeof(header)), &wrote, nullptr) || wrote != sizeof(header)) error = ERROR_WRITE_FAULT;
        else if (bytes && (!WriteFile(file, state->rows.data(), bytes, &wrote, nullptr) || wrote != bytes)) error = ERROR_WRITE_FAULT;
        CloseHandle(file);
    }
    state->mode.store(Mode::done, std::memory_order_release);
    return error;
}
} // namespace dingosdk::pose_render_trace
#endif
