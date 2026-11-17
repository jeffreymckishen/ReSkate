// The real service runs over constructed leaves. No game code or native body is used.
#include <Windows.h>
#include <array>
#include <atomic>
#include <cstdlib>
#include <iostream>
#include <string>
#include <thread>

namespace test_clock { std::atomic<ULONGLONG> now{100000}; }
ULONGLONG WINAPI test_now() noexcept { return test_clock::now.load(); }
#include "Extension/Skater/native_body_follow_service.h"
#include "Extension/Skater/native_actions.h"
#define GetTickCount64 test_now
#include "../native_body_follow_service.cpp"
#undef GetTickCount64

namespace fixture {
using namespace dingosdk;
unsigned checks{}, originals{}, parks{}, releases{}, holds{}, ends{};
bool claimed{}, busy{}, body_lost{}, fail_publish{};
std::atomic<bool> original_entered{}, allow_return{};
constexpr std::uint64_t owner = 41;
constexpr owned_body::Handle body{17, 0};
constexpr std::uintptr_t rig = 0x7100, context = 0x7200;
void check(bool value, const char* why) {
    ++checks;
    if (!value) { std::cerr << "body follow service: " << why << '\n'; std::exit(1); }
}
void reset() {
    auto& s = body_follow_service::service();
    AcquireSRWLockExclusive(&s.lock);
    body_follow_service::acknowledge_locked(s);
    s.edge.store(body_follow_service::stopped_bit);
    ReleaseSRWLockExclusive(&s.lock);
    claimed = busy = body_lost = fail_publish = false;
    originals = parks = releases = holds = ends = 0;
    original_entered = allow_return = false;
    test_clock::now = 100000;
}
void original(std::uintptr_t, std::uintptr_t, const std::array<float, 16>*, std::uint8_t) {
    ++originals;
    original_entered = true;
    while (!allow_return.load()) std::this_thread::yield();
}
const std::array<float, 16> pose{1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};
body_follow_service::Handle reserve_one() {
    owned_bodies::MeasuredSource source;
    check(owned_bodies::capture_source(owner, body, source), "constructed body source");
    body_follow_native::Attachment attachment;
    attachment.cleanup = body_follow_api::CleanupPolicy::owned_body;
    body_follow_service::Handle handle;
    actor_control_native::Reason reason{};
    check(body_follow_service::reserve(owner, body, source, attachment, body_follow_api::eligible, handle, reason) &&
        handle.sequence && reason == actor_control_native::Reason::none && claimed, "reserve holds claim");
    return handle;
}
void publish_one(body_follow_service::Handle handle) {
    actor_control_native::Reason reason{};
    check(body_follow_service::publish(owner, handle, reason) && reason == actor_control_native::Reason::none,
        "publish holds claim");
}
body_follow_service::Receipt receipt(body_follow_service::Handle handle) {
    body_follow_service::Receipt value;
    check(body_follow_service::read_status(owner, handle, value) == body_follow_api::ReadStatus::ok, "receipt readable");
    return value;
}
void complete(body_follow_service::Handle handle) {
    body_follow_service::tick(true);
    check(receipt(handle).phase == body_follow_service::Phase::completed && !claimed && parks == 1 && releases == 1,
        "stop drains, parks and releases claim");
    check(body_follow_service::acknowledge_completed(owner, handle) && ends == 1, "completed receipt acknowledged");
}
}

namespace dingosdk::skater_action {
bool follow_duties_idle() noexcept { return !fixture::busy; }
}
namespace dingosdk::actor_control_native {
actor_control::Snapshot follow_snapshot(std::uint64_t owner, std::uint64_t, const Actor&) noexcept {
    actor_control::Snapshot s;
    s.available = fixture::claimed;
    s.owner = owner; s.domain = actor_control::Domain::follow;
    return s;
}
}
namespace dingosdk::owned_bodies {
bool capture_source(std::uint64_t owner, const owned_body::Handle& handle, MeasuredSource& out) noexcept {
    out = {};
    if (!owner || !handle.generation) return false;
    out.owner_ = owner; out.handle_ = handle; out.world_generation_ = 23;
    out.sample_.epoch = {23, handle.generation, 40, 1.0, 1.f / 60.f};
    out.sample_.mass = 12;
    out.clock_observed_ms_ = out.captured_ms_ = test_clock::now.load();
    out.base_ = 0x140000000; out.world_ = 0x5000; out.state_ = 0x6000;
    out.body_index_ = 3; out.body_generation_ = 7;
    return true;
}
bool acquire_release_hold(std::uint64_t owner, const MeasuredSource& source, BodyReleaseHold& out,
    BodyDependency& dependency) noexcept {
    ++fixture::holds;
    if (!owner || source.owner_ != owner || out.available() || dependency.available()) return false;
    out.owner_ = dependency.owner_ = owner;
    out.id_ = dependency.id_ = fixture::holds;
    out.handle_ = dependency.handle_ = source.handle_;
    return true;
}
bool end_body_dependency(BodyDependency& dependency) noexcept {
    if (!dependency.available()) return false;
    ++fixture::ends; dependency = {}; return true;
}
bool release_requested(std::uint64_t owner, const BodyReleaseHold& hold, bool& out) noexcept {
    if (!hold.id_ || hold.owner_ != owner) return false;
    out = fixture::body_lost; return true;
}
bool request_held_release(std::uint64_t owner, const BodyReleaseHold& hold) noexcept {
    return owner == hold.owner_ && hold.id_ != 0;
}
bool release_body_hold(std::uint64_t owner, BodyReleaseHold& hold) noexcept {
    if (owner != hold.owner_ || !hold.id_) return false;
    hold = {}; return true;
}
std::string release(std::uint64_t, const owned_body::Handle&) noexcept {
    ++fixture::releases; return {};
}
bool observe_retained_park(std::uint64_t owner, const RetirementBasis&, RetainedParkReceipt& out) noexcept {
    if (!owner || out.available()) return false;
    out.parked_ms_ = out.observed_ms_ = test_clock::now.load();
    return true;
}
}
namespace dingosdk::body_follow_native {
bool reserve_binding(std::uint64_t owner, std::uint64_t sequence, const owned_bodies::MeasuredSource& source,
    actor_control_native::Admission admission, Binding& out, actor_control_native::Reason& reason) noexcept {
    reason = actor_control_native::Reason::busy;
    if (fixture::claimed || !owner || !sequence || !admission) return false;
    out.owner = owner; out.sequence = sequence; out.source = source; out.admission = admission;
    out.actor.rig = fixture::rig; out.actor.context = fixture::context;
    out.reserved = fixture::claimed = true; reason = actor_control_native::Reason::none;
    return true;
}
bool publish_binding(Binding& out, actor_control_native::Reason& reason) noexcept {
    reason = actor_control_native::Reason::unavailable;
    if (!out.reserved || out.stopped || fixture::fail_publish) return false;
    out.published = true; reason = actor_control_native::Reason::none; return true;
}
bool stop(Binding& out) noexcept {
    if (!out.reserved) return false;
    out.stopped = true;
    if (!out.published) { out.reserved = false; fixture::claimed = false; }
    return true;
}
bool prepare_target(const Binding& binding, std::uintptr_t rig, std::uintptr_t context,
    const std::array<float, 16>* supplied, const Attachment&, PreparedTarget& out,
    actor_control_native::Reason& reason) noexcept {
    reason = actor_control_native::Reason::unavailable;
    if (!binding.published || rig != binding.actor.rig || context != binding.actor.context || !supplied) return false;
    out.source = binding.source; out.value = *supplied; out.ready = true;
    reason = actor_control_native::Reason::none; return true;
}
bool current_target(const Binding&, PreparedTarget& out, actor_control_native::Reason& reason) noexcept {
    reason = out.ready ? actor_control_native::Reason::none : actor_control_native::Reason::unavailable;
    return out.ready;
}
bool capture_park_fence(const Binding& binding, ParkFence& out, actor_control_native::Reason& reason) noexcept {
    reason = actor_control_native::Reason::unavailable;
    if (!binding.stopped || out.available()) return false;
    out.owner_ = binding.owner; out.sequence_ = binding.sequence; out.actor_ = binding.actor;
    reason = actor_control_native::Reason::none; return true;
}
bool observe_park(const Binding& binding, const ParkFence& fence, owned_bodies::RetainedParkReceipt& out,
    actor_control_native::Reason& reason) noexcept {
    reason = actor_control_native::Reason::unavailable;
    if (!fence.available() || fence.owner_ != binding.owner) return false;
    if (!out.available() && !owned_bodies::observe_retained_park(binding.owner, fence.basis_, out)) return false;
    ++fixture::parks; reason = actor_control_native::Reason::none; return true;
}
bool completed_history_matches(const Binding& binding, const ParkFence& fence,
    const owned_bodies::RetainedParkReceipt& receipt) noexcept {
    return fence.available() && receipt.available() && fence.owner_ == binding.owner;
}
bool seal_command_cleanup(const Binding&, const ParkFence&, const owned_bodies::RetainedParkReceipt&) noexcept {
    return true;
}
bool complete_stop(Binding& binding, const ParkFence& fence, const owned_bodies::RetainedParkReceipt& receipt) noexcept {
    if (!binding.stopped || !fence.available() || !receipt.available()) return false;
    binding.reserved = false; fixture::claimed = false; return true;
}
}

int main() {
    using namespace dingosdk;
    using namespace fixture;
    reset();
    auto h = reserve_one(); publish_one(h);
    allow_return = true;
    check(body_follow_service::dispatch(&original, rig, context, &pose, 0) && originals == 1,
        "callback forwards once");
    check(receipt(h).phase == body_follow_service::Phase::following, "callback keeps follow active");
    check(body_follow_service::stop(owner, h) && claimed, "stop retains claim before park");
    complete(h);

    reset(); h = reserve_one(); publish_one(h);
    test_clock::now = 103000;
    body_follow_service::tick(true);
    check(receipt(h).reason == actor_control_native::Reason::expired && claimed == false,
        "fixed lease expires at three seconds and releases claim");
    check(body_follow_service::acknowledge_completed(owner, h), "expired receipt acknowledged");

    reset(); h = reserve_one(); publish_one(h);
    body_lost = true;
    body_follow_service::tick(true);
    check(receipt(h).reason == actor_control_native::Reason::owner_released && !claimed,
        "body release stops follow and releases claim after park");
    check(body_follow_service::acknowledge_completed(owner, h), "body loss receipt acknowledged");

    reset(); h = reserve_one(); publish_one(h);
    std::thread callback([&] { check(body_follow_service::dispatch(&original, rig, context, &pose, 0),
        "in-flight callback forwarded"); });
    while (!original_entered.load()) std::this_thread::yield();
    check(body_follow_service::stop(owner, h), "stop during callback");
    body_follow_service::tick(true);
    check(claimed && parks == 0, "park waits for the callback return");
    allow_return = true; callback.join();
    complete(h);

    reset(); h = reserve_one(); fail_publish = true;
    actor_control_native::Reason reason{};
    check(!body_follow_service::publish(owner, h, reason), "failed publish refuses");
    body_follow_service::tick(true);
    check(!claimed && receipt(h).phase == body_follow_service::Phase::abandoned,
        "failed publish abandons claim");
    check(body_follow_service::acknowledge_abandoned(owner, h), "abandoned receipt acknowledged");

    std::cout << "body follow service: " << checks << " checks passed\n";
}
