#pragma once
#if defined(DINGOSDK_DEV_TOOLS)
#include "Extension/Skater/pose_replay.h"
#include <Windows.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstring>
#include <iterator>
#include <new>
#include <optional>
#include <string_view>
#include <type_traits>

// Selected CPU pose observations around submission and restoration. This does not observe skinning
// or final pixels. The older single-target trace keeps its own controls and version-one output.
namespace dingosdk::pose_selected_trace {
using anim_studio::Joint;
using pose_replay::NativeBone;
constexpr std::size_t capacity = 128, most_joints = 3;
constexpr double period = 0.1, duration = 5.0;
constexpr std::wstring_view output_name = L"\\pose-selected-native-trace.bin";
constexpr std::size_t path_capacity = 384;
inline wchar_t upper(wchar_t c) noexcept { return c >= L'a' && c <= L'z' ? static_cast<wchar_t>(c - L'a' + L'A') : c; }
inline bool device_segment(std::wstring_view segment) noexcept {
    const auto stem = segment.substr(0, segment.find(L'.'));
    if (stem.size() == 3) {
        const std::array<wchar_t, 3> name{upper(stem[0]), upper(stem[1]), upper(stem[2])};
        return name == std::array<wchar_t, 3>{L'C',L'O',L'N'} || name == std::array<wchar_t, 3>{L'P',L'R',L'N'} ||
               name == std::array<wchar_t, 3>{L'A',L'U',L'X'} || name == std::array<wchar_t, 3>{L'N',L'U',L'L'};
    }
    return stem.size() == 4 && stem[3] >= L'1' && stem[3] <= L'9' &&
        ((upper(stem[0]) == L'C' && upper(stem[1]) == L'O' && upper(stem[2]) == L'M') ||
         (upper(stem[0]) == L'L' && upper(stem[1]) == L'P' && upper(stem[2]) == L'T'));
}
inline bool allowed_path(std::wstring_view path) noexcept {
    if (path.size() < 3 + output_name.size() - 1 || path.size() >= path_capacity ||
        upper(path[0]) < L'A' || upper(path[0]) > L'Z' || path[1] != L':' || path[2] != L'\\' || !path.ends_with(output_name)) return false;
    std::size_t begin = 3;
    while (begin < path.size()) {
        const auto end = path.find(L'\\', begin);
        const auto segment = path.substr(begin, end == std::wstring_view::npos ? path.size() - begin : end - begin);
        if (segment.empty() || segment == L"." || segment == L".." || segment.back() == L'.' || segment.back() == L' ' || device_segment(segment)) return false;
        for (const auto c : segment) if (c < 32 || c == L'/' || c == L':' || c == L'<' || c == L'>' || c == L'"' || c == L'|' || c == L'?' || c == L'*') return false;
        if (end == std::wstring_view::npos) break;
        begin = end + 1;
    }
    return true;
}
inline bool ordinary_parent(std::wstring_view path) noexcept {
    // No path component is created. Check each existing parent for a junction; the grammar has
    // already excluded remote/device syntax, traversal and alternate streams.
    if (!allowed_path(path)) return false;
    wchar_t current_path[path_capacity]{};
    const wchar_t drive[]{path[0], L':', L'\\', L'\0'};
    if (GetDriveTypeW(drive) != DRIVE_FIXED) return false;
    for (std::size_t i = 0; i < path.size(); ++i) {
        current_path[i] = path[i];
        if (path[i] != L'\\' || i < 2) continue;
        current_path[i + 1] = L'\0';
        if (i > 2) current_path[i] = L'\0'; // Query the directory entry itself, without a trailing separator.
        const auto attributes = GetFileAttributesW(current_path);
        if (attributes == INVALID_FILE_ATTRIBUTES || !(attributes & FILE_ATTRIBUTE_DIRECTORY) ||
            (attributes & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
        current_path[i] = L'\\';
    }
    return true;
}
struct Selection {
    std::array<std::uint32_t, most_joints> joints{};
    std::uint32_t count{};
};
inline std::optional<Selection> parse(std::wstring_view text) noexcept {
    Selection out;
    std::size_t at = 0;
    while (at < text.size()) {
        if (out.count == most_joints || text[at] < L'0' || text[at] > L'9') return std::nullopt;
        std::uint32_t joint = 0;
        do {
            joint = joint * 10 + static_cast<std::uint32_t>(text[at++] - L'0');
            if (joint >= anim_studio::skeleton_joints) return std::nullopt;
        } while (at < text.size() && text[at] >= L'0' && text[at] <= L'9');
        for (std::uint32_t i = 0; i < out.count; ++i) if (out.joints[i] == joint) return std::nullopt;
        out.joints[out.count++] = joint;
        if (at == text.size()) return out;
        if (text[at++] != L',' || at == text.size()) return std::nullopt;
    }
    return std::nullopt;
}
// Trace values do not need the native buffer's SIMD alignment. Keeping their byte-identical lanes
// unaligned avoids changing the alignment of the existing pending-pose container.
struct NativeLanes {
    std::array<float, 4> scale{}, rotation{}, position{};
};
struct Observed {
    NativeLanes lanes{};
    Joint local, world;
    std::uint32_t joint{};
    std::array<std::uint32_t, 3> reserved{};
};
struct Snapshot {
    Joint placement;
    std::array<std::uint32_t, 2> placement_reserved{};
    std::array<Observed, most_joints> joints{};
    std::uint32_t count{};
    std::array<std::uint32_t, 3> reserved{};
};
inline bool snapshot(const Selection& selection, std::span<const Joint> local, Snapshot& out) noexcept {
    if (!selection.count || selection.count > most_joints || local.size() != anim_studio::skeleton_joints) return false;
    Snapshot candidate{};
    candidate.placement = anim_studio::world(local, anim_studio::placement_joint);
    if (!anim_studio::finite(candidate.placement)) return false;
    candidate.count = selection.count;
    for (std::uint32_t i = 0; i < selection.count; ++i) {
        const auto joint = selection.joints[i];
        if (joint >= local.size()) return false;
        auto& observed = candidate.joints[i];
        observed.joint = joint;
        observed.local = local[joint];
        observed.world = anim_studio::world(local, static_cast<std::uint16_t>(joint));
        if (!anim_studio::finite(observed.local) || !anim_studio::finite(observed.world)) return false;
    }
    out = candidate;
    return true;
}
inline Joint joint_of(const NativeBone& bone) noexcept {
    return {{bone.scale[0], bone.scale[1], bone.scale[2]}, bone.rotation,
            {bone.position[0], bone.position[1], bone.position[2]}};
}
inline bool snapshot(const Selection& selection, std::span<const NativeBone> native, Snapshot& out) noexcept {
    if (!selection.count || selection.count > most_joints || native.size() != anim_studio::skeleton_joints) return false;
    std::array<Joint, anim_studio::skeleton_joints> local;
    for (std::size_t i = 0; i < native.size(); ++i) local[i] = joint_of(native[i]);
    Snapshot candidate{};
    if (!snapshot(selection, std::span<const Joint>(local), candidate)) return false;
    for (std::uint32_t i = 0; i < selection.count; ++i) {
        const auto joint = selection.joints[i];
        auto& observed = candidate.joints[i];
        std::memcpy(&observed.lanes, &native[joint], sizeof(NativeLanes));
    }
    out = candidate;
    return true;
}
inline bool equal_lanes(const Snapshot& a, const Snapshot& b) noexcept {
    if (!a.count || a.count != b.count) return false;
    for (std::uint32_t i = 0; i < a.count; ++i)
        if (a.joints[i].joint != b.joints[i].joint ||
            std::memcmp(&a.joints[i].lanes, &b.joints[i].lanes, sizeof(NativeLanes))) return false;
    return true;
}
// Pointer identities stay private. Only their epoch and matching flags enter the output.
struct Identity {
    std::uintptr_t component{}, buffer{}, interface{};
    std::uint64_t publication{}, write{};
    bool operator==(const Identity&) const = default;
};
struct Plan {
    Snapshot animation;
    std::uint64_t publication{};
    double at{};
    float weight{};
    std::uint32_t eligible{};
    std::array<std::uint32_t, 2> reserved{};
};
struct Readback {
    std::uint32_t binding_before{}, binding_after{}, read{};
    std::uint32_t reserved{};
    double began{}, ended{};
    Snapshot observed;
};
struct Record {
    std::uint64_t publication{}, write{}, owner_epoch{};
    double animation_at{}, before_started{}, before_done{}, poke_started{}, poke_done{};
    float weight{};
    std::uint32_t first{}, last{}, before_binding{}, prepared{}, write_attempted{}, write_succeeded{};
    std::uint32_t restore_attempted{}, restore_succeeded{}, restored_equal{}, unpaired{}, complete{};
    Snapshot animation, before, resolved, restore_expected;
    Readback after, restored;
};
struct Ticket {
    bool valid{};
    std::uint32_t row{};
    Identity identity;
};
enum class Reason : std::uint32_t { none, duration, capacity, idle };
// This small state machine also admits constructed snapshots in the offline tests.
struct Capture {
    Selection selection;
    std::array<Record, capacity> rows{};
    std::uint32_t count{}, skipped{}, invalid{}, limit{static_cast<std::uint32_t>(capacity)};
    std::uint64_t next_write{}, owner_epoch{};
    Identity owner;
    double started{-1}, ended{}, last_sample{-1};
    Reason reason{};
    std::array<std::uint32_t, 3> reserved{};
    explicit Capture(Selection selected, std::uint32_t maximum = static_cast<std::uint32_t>(capacity)) noexcept
        : selection(selected), limit(std::clamp(maximum, 1u, static_cast<std::uint32_t>(capacity))) {}
    void seal(Reason why, double now) noexcept {
        if (reason != Reason::none) return;
        reason = why;
        ended = now;
        for (std::uint32_t i = 0; i < count; ++i) if (!rows[i].complete) rows[i].unpaired = rows[i].complete = 1;
    }
    Record* find(const Ticket& ticket) noexcept {
        if (!ticket.valid || ticket.row >= count || reason != Reason::none) return nullptr;
        auto& row = rows[ticket.row];
        return row.write == ticket.identity.write && row.publication == ticket.identity.publication && !row.complete ? &row : nullptr;
    }
    Ticket begin(const Plan& plan, Identity identity, std::span<const NativeBone> native,
                 double began, double done, bool binding) noexcept {
        if (!plan.eligible || reason != Reason::none) return {};
        if (!std::isfinite(began) || !std::isfinite(done) || done < began || !binding ||
            !identity.component || !identity.buffer || !identity.interface) { ++invalid; return {}; }
        if (started >= 0 && done >= started + duration) { seal(Reason::duration, done); return {}; }
        if (count >= limit) { seal(Reason::capacity, done); return {}; }
        if (last_sample >= 0 && done < last_sample) { ++invalid; return {}; }
        if (last_sample >= 0 && done - last_sample < period) { ++skipped; return {}; }
        Snapshot before;
        if (!snapshot(selection, native, before)) { ++invalid; return {}; }
        if (started < 0) started = done;
        if (identity.component != owner.component || identity.buffer != owner.buffer || identity.interface != owner.interface) ++owner_epoch;
        owner = identity;
        identity.publication = plan.publication;
        identity.write = ++next_write;
        auto& row = rows[count];
        row.publication = identity.publication;
        row.write = identity.write;
        row.owner_epoch = owner_epoch;
        row.animation_at = plan.at;
        row.weight = plan.weight;
        row.animation = plan.animation;
        row.before = before;
        row.before_started = began;
        row.before_done = last_sample = done;
        row.before_binding = 1;
        return {true, count++, identity};
    }
    bool prepare(const Ticket& ticket, std::span<const NativeBone> resolved,
                 std::span<const NativeBone> restore, pose_replay::Range range) noexcept {
        auto* row = find(ticket);
        if (!row || range.first >= range.last || range.last > resolved.size() || restore.size() != range.last - range.first) return false;
        std::array<NativeBone, anim_studio::skeleton_joints> expected;
        if (resolved.size() != expected.size() || !snapshot(selection, resolved, row->resolved)) return false;
        std::copy(resolved.begin(), resolved.end(), expected.begin());
        std::copy(restore.begin(), restore.end(), expected.begin() + range.first);
        if (!snapshot(selection, expected, row->restore_expected)) return false;
        row->first = range.first;
        row->last = range.last;
        row->prepared = 1;
        return true;
    }
    void written(Ticket& ticket, bool attempted, bool succeeded, double began, double done, const Readback& readback) noexcept {
        if (auto* row = find(ticket)) {
            row->write_attempted = attempted ? 1u : 0u;
            row->write_succeeded = succeeded ? 1u : 0u;
            row->poke_started = began;
            row->poke_done = done;
            row->after = readback;
            if (!succeeded) row->complete = 1;
        }
        if (!succeeded) ticket.valid = false;
    }
    void finish(Ticket& ticket, const Identity& identity, bool attempted, bool succeeded, const Readback& readback) noexcept {
        if (auto* row = find(ticket)) {
            row->restore_attempted = attempted ? 1u : 0u;
            row->restore_succeeded = succeeded ? 1u : 0u;
            row->restored = readback;
            const bool paired = !row->unpaired && row->prepared && row->write_succeeded && row->after.read &&
                row->after.binding_before && row->after.binding_after && identity == ticket.identity &&
                readback.read && readback.binding_before && readback.binding_after;
            row->unpaired = paired ? 0u : 1u;
            row->restored_equal = paired && succeeded && readback.read && equal_lanes(row->restore_expected, readback.observed) ? 1u : 0u;
            row->complete = 1;
        }
        ticket.valid = false;
    }
    void abandon(Ticket& ticket) noexcept {
        if (auto* row = find(ticket)) row->unpaired = row->complete = 1;
        ticket.valid = false;
    }
};
enum class Mode : unsigned { armed, capturing, sealed, flushing, done };
struct State {
    SRWLOCK lock = SRWLOCK_INIT;
    std::atomic<Mode> mode{Mode::armed};
    std::atomic<std::uint32_t> dropped{};
    Capture capture;
    double armed_at{};
    std::uint64_t publication{};
    std::array<wchar_t, path_capacity> output{};
    State(Selection selected, double now, std::wstring_view path) noexcept : capture(selected), armed_at(now) {
        std::copy(path.begin(), path.end(), output.begin());
    }
};
struct Header {
    char magic[8]{'R','S','P','S','E','L','2','\0'};
    std::uint32_t version{2}, header_bytes{sizeof(Header)}, record_bytes{sizeof(Record)}, count{};
    std::uint32_t render_receipt{}, record_capacity{static_cast<std::uint32_t>(capacity)}, skipped{}, invalid{}, dropped{}, reason{};
    Selection selection;
    double started{}, ended{};
};
static_assert(std::is_standard_layout_v<Record> && std::is_trivially_copyable_v<Record>);
// Version two is a fixed Windows x64 binary layout. The focused test emits every field offset
// from these definitions, so a decoder can bind the actual built schema without guessing padding.
static_assert(sizeof(Joint) == 40 && sizeof(NativeBone) == 48 && sizeof(NativeLanes) == 48 && sizeof(Selection) == 16);
static_assert(sizeof(Observed) == 144 && sizeof(Snapshot) == 496 && sizeof(Readback) == 528);
static_assert(sizeof(Header) == 80 && sizeof(Record) == 3152);
static_assert(alignof(NativeLanes) == alignof(float) && alignof(Plan) == alignof(std::uint64_t));
inline std::atomic<State*> current{};
inline bool active(State* state) noexcept {
    if (!state) return false;
    const auto mode = state->mode.load(std::memory_order_acquire);
    return mode == Mode::armed || mode == Mode::capturing;
}
inline void configure(double now) noexcept {
    static bool tried = false;
    if (tried) return;
    tried = true;
    wchar_t requested[path_capacity]{}, selected[32]{};
    const auto path_count = GetEnvironmentVariableW(L"RESKATE_POSE_SELECTED_TRACE_FILE", requested, static_cast<DWORD>(path_capacity));
    const auto selected_count = GetEnvironmentVariableW(L"RESKATE_POSE_SELECTED_TRACE_JOINTS", selected, 32);
    if (!path_count || path_count >= std::size(requested) || !selected_count || selected_count >= std::size(selected)) return;
    const std::wstring_view path(requested, path_count);
    if (!allowed_path(path) || !ordinary_parent(path) || GetFileAttributesW(requested) != INVALID_FILE_ATTRIBUTES ||
        GetLastError() != ERROR_FILE_NOT_FOUND) return;
    const auto selection = parse(std::wstring_view(selected, selected_count));
    if (!selection) return;
    if (auto* state = new (std::nothrow) State(*selection, now, path)) current.store(state, std::memory_order_release);
}
inline void publish(Plan& plan, std::span<const Joint> posed, float weight, double at) noexcept {
    plan.eligible = false;
    auto* state = current.load(std::memory_order_acquire);
    if (!active(state) || posed.size() != anim_studio::skeleton_joints || !std::isfinite(weight)) return;
    if (!snapshot(state->capture.selection, posed, plan.animation)) return;
    plan.publication = ++state->publication;
    plan.at = at;
    plan.weight = weight;
    plan.eligible = true;
}
inline bool wanted(const Plan& plan) noexcept { return plan.eligible && active(current.load(std::memory_order_acquire)); }
inline Ticket begin(const Plan& plan, Identity identity, std::span<const NativeBone> native, double began, double done, bool binding) noexcept {
    auto* state = current.load(std::memory_order_acquire);
    if (!active(state)) return {};
    if (!TryAcquireSRWLockExclusive(&state->lock)) { state->dropped.fetch_add(1, std::memory_order_relaxed); return {}; }
    auto ticket = active(state) ? state->capture.begin(plan, identity, native, began, done, binding) : Ticket{};
    if (state->capture.reason != Reason::none) state->mode.store(Mode::sealed, std::memory_order_release);
    else if (ticket.valid) state->mode.store(Mode::capturing, std::memory_order_release);
    ReleaseSRWLockExclusive(&state->lock);
    return ticket;
}
template<class Work> inline void update(Work&& work) noexcept {
    auto* state = current.load(std::memory_order_acquire);
    if (!active(state)) return;
    if (!TryAcquireSRWLockExclusive(&state->lock)) { state->dropped.fetch_add(1, std::memory_order_relaxed); return; }
    if (active(state)) work(state->capture);
    ReleaseSRWLockExclusive(&state->lock);
}
inline void prepare(const Ticket& ticket, std::span<const NativeBone> resolved, std::span<const NativeBone> restore, pose_replay::Range range) noexcept {
    update([&](Capture& capture) {
        if (!capture.prepare(ticket, resolved, restore, range)) {
            ++capture.invalid;
            if (auto* row = capture.find(ticket)) row->unpaired = 1;
        }
    });
}
inline void written(Ticket& ticket, bool attempted, bool succeeded, double began, double done, const Readback& readback) noexcept {
    update([&](Capture& capture) { capture.written(ticket, attempted, succeeded, began, done, readback); });
    if (!succeeded) ticket.valid = false;
}
inline void finish(Ticket& ticket, const Identity& identity, bool attempted, bool succeeded, const Readback& readback) noexcept {
    update([&](Capture& capture) { capture.finish(ticket, identity, attempted, succeeded, readback); });
    ticket.valid = false;
}
inline void abandon(Ticket& ticket) noexcept {
    update([&](Capture& capture) { capture.abandon(ticket); });
    ticket.valid = false;
}
inline bool reading(const Ticket& ticket) noexcept { return ticket.valid && active(current.load(std::memory_order_acquire)); }
// Seal under the trace lock, then write outside the pose and trace locks. No producer can change a
// sealed row. A pending write is explicitly unpaired rather than silently treated as restored.
inline std::optional<DWORD> tick(double now) noexcept {
    struct ErrorScope {
        DWORD previous{GetLastError()};
        ~ErrorScope() { SetLastError(previous); }
    } preserve_error;
    configure(now);
    auto* state = current.load(std::memory_order_acquire);
    if (!state) return std::nullopt;
    if (active(state)) {
        AcquireSRWLockExclusive(&state->lock);
        if (active(state)) {
            if (state->capture.started >= 0 && now >= state->capture.started + duration) state->capture.seal(Reason::duration, now);
            else if (state->capture.started < 0 && now >= state->armed_at + 180.0) state->capture.seal(Reason::idle, now);
            if (state->capture.reason != Reason::none) state->mode.store(Mode::sealed, std::memory_order_release);
        }
        ReleaseSRWLockExclusive(&state->lock);
    }
    auto mode = Mode::sealed;
    if (!state->mode.compare_exchange_strong(mode, Mode::flushing, std::memory_order_acq_rel)) return std::nullopt;
    Header header;
    header.count = state->capture.count;
    header.skipped = state->capture.skipped;
    header.invalid = state->capture.invalid;
    header.dropped = state->dropped.load(std::memory_order_relaxed);
    header.reason = static_cast<std::uint32_t>(state->capture.reason);
    header.selection = state->capture.selection;
    header.started = state->capture.started;
    header.ended = state->capture.ended;
    DWORD error = ERROR_SUCCESS, wrote{};
    HANDLE file = INVALID_HANDLE_VALUE;
    if (!ordinary_parent(state->output.data())) error = ERROR_ACCESS_DENIED;
    else {
        file = CreateFileW(state->output.data(), GENERIC_WRITE, FILE_SHARE_READ, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (file == INVALID_HANDLE_VALUE) error = GetLastError();
    }
    if (file != INVALID_HANDLE_VALUE) {
        const auto bytes = static_cast<DWORD>(state->capture.count * sizeof(Record));
        if (!WriteFile(file, &header, static_cast<DWORD>(sizeof(header)), &wrote, nullptr) || wrote != sizeof(header)) error = ERROR_WRITE_FAULT;
        else if (bytes && (!WriteFile(file, state->capture.rows.data(), bytes, &wrote, nullptr) || wrote != bytes)) error = ERROR_WRITE_FAULT;
        CloseHandle(file);
    }
    state->mode.store(Mode::done, std::memory_order_release);
    return error;
}
} // namespace dingosdk::pose_selected_trace
#endif
