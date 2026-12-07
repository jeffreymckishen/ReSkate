#include "native_input_pulse.h"
#include "actor_control.h"
#include "native_input_pulse_environment.h"
#include "Extension/Input/native_input_source.h"
#include <array>
#include <atomic>
#include <limits>

namespace dingosdk::native_input_pulse {
namespace {
namespace model = game_input_pulse;
namespace policy = input_pulse;
using Actor = actor_control_native::Actor;
constexpr std::size_t no_entry = model::retained_capacity;
struct LastError {
    DWORD value = GetLastError();
    ~LastError() { SetLastError(value); }
};
struct Lock {
    SRWLOCK& lock;
    explicit Lock(SRWLOCK& value) noexcept : lock(value) { AcquireSRWLockExclusive(&lock); }
    ~Lock() { ReleaseSRWLockExclusive(&lock); }
};
struct Source {
    std::uint64_t epoch{}, observed_ms{};
    bool connected{};
    policy::PacketContinuity packets;
};
static_assert(policy::left_stick_rest == XINPUT_GAMEPAD_LEFT_THUMB_DEADZONE &&
    policy::right_stick_rest == XINPUT_GAMEPAD_RIGHT_THUMB_DEADZONE &&
    policy::trigger_rest == XINPUT_GAMEPAD_TRIGGER_THRESHOLD, "the SDK's rest thresholds are XInput's own");
struct Entry {
    model::Receipt receipt;
    Actor actor;
    std::uint64_t owner{};
    model::Status ending{model::Status::released};
    // native_input_source's publication revision when the claim was admitted.
    // Every publication while the claim is held moves it (set_external_writer).
    std::uint64_t admitted_revision{};
    bool occupied{}, admitting{}, started{}, rejection_recorded{};
};
struct Shared {
    SRWLOCK lock = SRWLOCK_INIT;
    std::array<Entry, model::retained_capacity> entries;
    std::array<Source, 4> sources;
    std::array<std::uint64_t, 4> starts{};
    policy::Pulse pulse;
    std::size_t active{no_entry};
    std::uint64_t next_sequence{1}, next_epoch{1}, eligible_at{};
    std::uint64_t next_context{1}, context_generation{};
    std::uintptr_t observed_base{}, observed_client{};
    std::uint64_t report_revision{1}, seen_pulse_revision{}, seen_publication_revision{1};
    DWORD client_thread{};
    bool ready{};
};
Shared shared;
// Set for good when the pulse's own report revision would overflow.
std::atomic<bool> exhausted{false};
struct EnvironmentFacts {
    bool focused{}, gameplay{}, menu_closed{}, interference_clear{};
};
thread_local EnvironmentFacts publication_facts;
void sample_environment(const native_input_source::PublicationScope& scope) noexcept {
    if (!scope.owns()) { publication_facts = {}; return; }
    // In particular interference_clear may inspect the scripted-pad mutex.
    // Every caller samples before taking Shared or another native-state mutex.
    publication_facts = {environment::focused(), environment::gameplay(),
        environment::menu_closed(), environment::interference_clear()};
}
// The publication revision a stage is compared with, or 0 when it cannot be trusted.
std::uint64_t revision_witness(const native_input_source::PublicationScope& scope) noexcept {
    return scope.owns() && !exhausted.load() ? native_input_source::publication_revision() : 0;
}

policy::Pad pad(const XINPUT_GAMEPAD& value) noexcept {
    return {value.wButtons, value.bLeftTrigger, value.bRightTrigger,
        value.sThumbLX, value.sThumbLY, value.sThumbRX, value.sThumbRY};
}
void increment(std::uint64_t& value) noexcept {
    if (value != std::numeric_limits<std::uint64_t>::max()) ++value;
}
void stamp(model::Receipt& receipt, std::uint64_t now) noexcept {
    if (now >= receipt.observed_ms && now >= receipt.requested_ms) receipt.observed_ms = now;
}
std::uint64_t issue(std::uint64_t& next) noexcept {
    const auto value = next;
    if (next) next = next == std::numeric_limits<std::uint64_t>::max() ? 0 : next + 1;
    return value;
}
input_lease::Guard pulse_guard(std::uint64_t now) noexcept {
    input_lease::Guard guard;
    guard.now_ms = now; guard.context_generation = shared.context_generation;
    guard.ready = !exhausted.load() && shared.ready && shared.observed_base && shared.observed_client &&
        shared.context_generation && shared.eligible_at && now >= shared.eligible_at &&
        now - shared.eligible_at <= 250;
    guard.focused = publication_facts.focused; guard.gameplay = publication_facts.gameplay;
    guard.menu_closed = publication_facts.menu_closed; guard.interference_clear = publication_facts.interference_clear;
    return guard;
}
std::uint64_t report_revision() noexcept {
    const auto pulse_revision = shared.pulse.revision();
    const auto source_revision = native_input_source::publication_revision();
    if (pulse_revision != shared.seen_pulse_revision || source_revision != shared.seen_publication_revision) {
        if (shared.report_revision == std::numeric_limits<std::uint64_t>::max()) exhausted.store(true);
        else ++shared.report_revision;
        shared.seen_pulse_revision = pulse_revision;
        shared.seen_publication_revision = source_revision;
    }
    return shared.report_revision;
}
// native_input_source refuses leases and captures, and gates every publication,
// while the pulse holds a claim and until each connected stream it renumbered
// has its own packet numbers back: a lease needs the source's packet as it is.
// Called with the gate and Shared held.
void sync_external_writer() noexcept {
    bool writing = shared.active != no_entry;
    for (const auto& source : shared.sources) writing = writing || (source.connected && source.packets.active());
    native_input_source::set_external_writer(writing);
}
Entry* find(std::uint64_t owner, model::Handle handle) noexcept {
    if (!owner || !handle.sequence) return nullptr;
    for (auto& entry : shared.entries)
        if (entry.occupied && entry.owner == owner && entry.receipt.handle == handle) return &entry;
    return nullptr;
}
policy::Key key(const Entry& entry) noexcept {
    return {entry.owner, entry.receipt.handle.sequence, entry.receipt.source_epoch,
        entry.actor.ticket.generation, entry.receipt.user};
}
bool eligible_state(const actor_control_native::State& state) noexcept { return state.known; }
bool warmup_lock_contention(const Entry& entry, const model::ActorObservation& observation) noexcept {
    using Phase = actor_observation::Phase;
    using Reason = actor_control_native::Reason;
    const auto& receipt = entry.receipt;
    // Only the exact owner/profile Try-lock refusals may wait without output.
    // Skipped actor/clock facts remain absent; none becomes ready by waiting.
    const bool untouched = entry.started && entry.ending == model::Status::released && !entry.rejection_recorded &&
        receipt.status == model::Status::warming && !receipt.press_candidates && !receipt.press_publications &&
        !receipt.neutral_publications && !receipt.report_debt && !receipt.orphaned && !receipt.quarantined &&
        !receipt.claim_released && receipt.first_rejection_mask == 0 &&
        receipt.first_rejection_stage == model::RejectionStage::none &&
        observation.known && observation.owner_present && !observation.inspect_succeeded && !observation.actor_equal &&
        !observation.clock_attempted && !observation.clock_known;
    const bool owner_lock = !observation.call_active &&
        observation.enter.phase == Phase::enter_owner_lock && observation.enter.reason == Reason::unavailable &&
        !observation.inspect_attempted && observation.inspect.phase == Phase::not_attempted &&
        observation.inspect.reason == Reason::none;
    const bool inspection_lock = observation.call_active &&
        observation.enter.phase == Phase::qualified && observation.enter.reason == Reason::none &&
        observation.inspect_attempted && observation.inspect.reason == Reason::unavailable &&
        (observation.inspect.phase == Phase::inspect_owner_lock ||
            observation.inspect.phase == Phase::controls_profile_lock);
    return untouched && (owner_lock || inspection_lock);
}
model::Reason native_issue(actor_control_native::Reason reason) noexcept {
    using Native = actor_control_native::Reason;
    switch (reason) {
    case Native::busy: case Native::motion_owned: return model::Reason::busy;
    case Native::focus_changed: return model::Reason::focus_lost;
    case Native::actor_changed: case Native::actor_destroyed: case Native::world_changed:
    case Native::native_lifetime_changed: case Native::context_changed: return model::Reason::actor_changed;
    case Native::protection_conflict: case Native::request_bits_conflict: return model::Reason::interference;
    default: return model::Reason::actor_unavailable;
    }
}
bool publish(XINPUT_STATE* output, const XINPUT_STATE& value) noexcept {
    __try { *output = value; return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
bool copy(XINPUT_STATE* output, XINPUT_STATE& value) noexcept {
    __try { value = *output; return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
void remember_rejection(Entry& entry, std::uint32_t mask, model::RejectionStage stage,
    const model::ActorObservation* observation = nullptr) noexcept {
    if (entry.rejection_recorded) return;
    entry.rejection_recorded = true;
    entry.receipt.first_rejection_mask = mask;
    entry.receipt.first_rejection_stage = stage;
    if (observation) entry.receipt.first_actor_observation = *observation;
}
model::Reason policy_reason(std::uint32_t mask) noexcept {
    using Check = policy::FailedCheck;
    // A combined failure stays generic. The mask retains every observed failed
    // check, without guessing which provider or condition caused another one.
    if (mask == policy::failure_bit(Check::focus)) return model::Reason::focus_lost;
    if (mask == policy::failure_bit(Check::menu)) return model::Reason::menu_open;
    if (mask == policy::failure_bit(Check::gameplay)) return model::Reason::gameplay_inactive;
    if (mask == policy::failure_bit(Check::interference) || mask == policy::failure_bit(Check::physical_activity))
        return model::Reason::interference;
    if (mask == policy::failure_bit(Check::actor)) return model::Reason::actor_changed;
    if (mask == policy::failure_bit(Check::native_clock)) return model::Reason::clock_unavailable;
    if (mask == policy::failure_bit(Check::native_continuity)) return model::Reason::clock_regressed;
    if (mask == policy::failure_bit(Check::deadline)) return model::Reason::deadline;
    return model::Reason::unavailable;
}
void remember_policy_rejection(Entry& entry, model::RejectionStage stage, const model::ActorObservation& observation) noexcept {
    const auto mask = shared.pulse.first_rejection_mask();
    if (mask) remember_rejection(entry, mask, stage, &observation);
}
void revoke(Entry& entry, model::Status ending, model::Reason reason) noexcept {
    if (model::terminal(entry.receipt.status)) return;
    if (entry.ending == model::Status::released) {
        remember_rejection(entry, 0, model::RejectionStage::none);
        entry.ending = ending;
        entry.receipt.reason = reason;
    }
    if (entry.started) (void)shared.pulse.revoke(key(entry));
    entry.receipt.report_debt = entry.started && shared.pulse.release_debt();
    entry.receipt.status = model::Status::releasing;
}
// A setter's change since admission (a menu, capture or filter flag) moved the
// source's publication revision; the claim it was admitted under no longer holds.
void revoke_on_publication() noexcept {
    if (shared.active == no_entry) return;
    auto& entry = shared.entries[shared.active];
    if (!entry.admitting && native_input_source::publication_revision() != entry.admitted_revision)
        revoke(entry, model::Status::revoked, model::Reason::interference);
}
void note_source(Source& source, DWORD result, bool has_output, std::uint64_t observed) noexcept {
    if (!observed || observed < source.observed_ms) return;
    const bool connected = result == ERROR_SUCCESS && has_output;
    if (connected != source.connected || (connected && !source.epoch)) source.epoch = issue(shared.next_epoch);
    source.connected = connected;
    source.observed_ms = observed;
}
}

Poll::~Poll() = default;

bool request(std::uint64_t owner, std::uint32_t user, std::uint16_t button,
    model::Handle& handle, model::Reason& reason) noexcept {
    LastError error;
    handle = {}; reason = model::Reason::none;
    if (!owner) { reason = model::Reason::invalid_owner; return false; }
    if (user > 3) { reason = model::Reason::invalid_source; return false; }
    if (!model::valid_button(button)) { reason = model::Reason::invalid_button; return false; }
    std::size_t slot = no_entry;
    std::uint64_t sequence{};
    const auto now = environment::now();
    {
        native_input_source::PublicationScope scope;
        if (!scope.owns() || !revision_witness(scope)) { reason = model::Reason::unavailable; return false; }
        Lock lock(shared.lock);
        if (!shared.ready) { reason = model::Reason::client_not_ready; return false; }
        if (environment::thread() != shared.client_thread) { reason = model::Reason::wrong_thread; return false; }
        if (now < shared.eligible_at || now - shared.eligible_at > 250) {
            reason = model::Reason::client_tick_stale; return false;
        }
        // A lease or capture of native_input_source, or its originals still in flight.
        if (shared.active != no_entry || native_input_source::source_reserved()) { reason = model::Reason::busy; return false; }
        const auto& source = shared.sources[user];
        if (!source.connected || !source.epoch || now < source.observed_ms || now - source.observed_ms > 100) {
            reason = model::Reason::source_unavailable; return false;
        }
        unsigned recent{};
        for (const auto started : shared.starts) if (started && (now < started || now - started < 1000)) ++recent;
        if (recent == shared.starts.size()) { reason = model::Reason::rate_limited; return false; }
        for (std::size_t i = 0; i < shared.entries.size(); ++i) if (!shared.entries[i].occupied) { slot = i; break; }
        if (slot == no_entry) { reason = model::Reason::capacity; return false; }
        sequence = issue(shared.next_sequence);
        if (!sequence || now > std::numeric_limits<std::uint64_t>::max() - model::lifetime_ms) {
            reason = model::Reason::sequence_exhausted; return false;
        }
        auto& entry = shared.entries[slot];
        entry = {}; entry.occupied = entry.admitting = true; entry.owner = owner;
        auto& r = entry.receipt;
        r.handle = {sequence}; r.user = user; r.button = button;
        r.requested_ms = r.observed_ms = now; r.expires_ms = now + model::lifetime_ms; r.source_epoch = source.epoch;
        shared.active = slot;
        // Before the gate is let go for the actor below, so no lease is admitted
        // in between. Every publication from here on moves the revision.
        native_input_source::set_external_writer(true);
        entry.admitted_revision = native_input_source::publication_revision();
        for (auto& started : shared.starts) if (!started || (now >= started && now - started >= 1000)) { started = now; break; }
    }
    Actor actor; actor_control_native::Reason native_reason{};
    const bool acquired = actor_control_native::acquire(owner, sequence, &eligible_state, actor, native_reason,
        actor_control_native::Continuity::observed_context);
    const bool clock = acquired && actor_control_native::enable_clock(owner, sequence, actor, native_reason);
    const bool abandoned = acquired && !clock && actor_control_native::retire(owner, sequence, actor, true);
    {
        native_input_source::PublicationScope scope;
        if (!scope.owns()) { reason = model::Reason::unavailable; return false; }
        Lock lock(shared.lock);
        auto& entry = shared.entries[slot];
        if (!clock) {
            if (!acquired || abandoned) { entry = {}; shared.active = no_entry; sync_external_writer(); }
            else {
                entry.actor = actor; entry.admitting = false; entry.receipt.orphaned = true;
                revoke(entry, model::Status::revoked, model::Reason::cleanup_pending);
            }
            reason = !acquired ? native_issue(native_reason) :
                abandoned ? model::Reason::clock_unavailable : model::Reason::cleanup_pending;
            return false;
        }
        entry.actor = actor; entry.admitting = false;
        handle = {sequence};
        if (entry.receipt.orphaned) revoke(entry, model::Status::cancelled, model::Reason::cancelled);
    }
    return true;
}

bool read(std::uint64_t owner, model::Handle handle, model::Receipt& receipt) noexcept {
    LastError error; native_input_source::PublicationScope scope; if (!scope.owns()) return false;
    Lock lock(shared.lock);
    const auto* entry = find(owner, handle);
    if (!entry) return false;
    receipt = entry->receipt; return true;
}
bool cancel(std::uint64_t owner, model::Handle handle) noexcept {
    LastError error; native_input_source::PublicationScope scope; if (!scope.owns()) return false;
    Lock lock(shared.lock);
    auto* entry = find(owner, handle);
    if (!entry || entry->admitting || model::terminal(entry->receipt.status)) return false;
    revoke(*entry, model::Status::cancelled, model::Reason::cancelled); return true;
}
bool acknowledge(std::uint64_t owner, model::Handle handle) noexcept {
    LastError error; native_input_source::PublicationScope scope; if (!scope.owns()) return false;
    Lock lock(shared.lock);
    auto* entry = find(owner, handle);
    if (!entry || !model::terminal(entry->receipt.status) || entry->receipt.report_debt || !entry->receipt.claim_released) return false;
    *entry = {}; return true;
}
void release_all(std::uint64_t owner) noexcept {
    LastError error; native_input_source::PublicationScope scope; if (!scope.owns()) return;
    Lock lock(shared.lock);
    for (auto& entry : shared.entries) if (entry.occupied && entry.owner == owner) {
        entry.receipt.orphaned = true;
        if (model::terminal(entry.receipt.status) && entry.receipt.claim_released && !entry.receipt.report_debt) entry = {};
        else revoke(entry, model::Status::cancelled, model::Reason::cancelled);
    }
}

void begin(bool outer, std::uint32_t user, Poll& poll) noexcept {
    LastError error;
    if (!outer || user > 3 || poll.sequence) return;
    Actor actor; std::uint64_t owner{};
    {
        native_input_source::PublicationScope scope; if (!scope.owns()) return;
        Lock lock(shared.lock);
        revoke_on_publication();
        if (shared.active == no_entry) return;
        const auto& entry = shared.entries[shared.active];
        if (entry.admitting || entry.receipt.user != user) return;
        poll.sequence = entry.receipt.handle.sequence; poll.ticket = shared.pulse.ticket();
        actor = entry.actor; owner = entry.owner;
    }
    (void)actor_control_native::enter(owner, poll.sequence, actor, poll.call, poll.enter_observation);
}

void prepare_finish(Poll& poll) noexcept {
    LastError error;
    poll.prepared = false;
    Actor actor; std::uint64_t owner{};
    {
        native_input_source::PublicationScope scope; if (!scope.owns()) return;
        Lock lock(shared.lock);
        if (shared.active != no_entry) {
            const auto& entry = shared.entries[shared.active];
            if (!entry.admitting && entry.receipt.handle.sequence == poll.sequence) { actor = entry.actor; owner = entry.owner; }
        }
    }
    Actor live; actor_control_native::State state; actor_control_native::Reason actor_issue{};
    model::ActorObservation observation;
    observation.known = true; observation.owner_present = owner != 0;
    observation.call_active = poll.call.active(); observation.enter = poll.enter_observation;
    observation.inspect_attempted = observation.owner_present && observation.call_active;
    observation.inspect_succeeded = observation.inspect_attempted &&
        actor_control_native::inspect(owner, poll.sequence, actor, live, state, actor_issue, observation.inspect);
    observation.actor_equal = observation.inspect_succeeded && live == actor;
    const bool actor_current = observation.actor_equal;
    actor_control_native::Clock clock;
    observation.clock_attempted = actor_current;
    const bool clock_known = actor_current && actor_control_native::read_clock(owner, poll.sequence, actor, clock);
    observation.clock_known = clock_known;
    poll.staged_actor = observation;
    poll.staged_actor_current = actor_current; poll.staged_clock_known = clock_known;
    poll.staged_serial = clock_known ? clock.serial : 0;
    poll.staged_clock_ms = clock_known ? clock.observed_ms : 0;
    poll.staged_seconds = clock_known ? clock.seconds : 0;
    poll.prepared = true;
}

static DWORD finish_core(Poll& poll, const native_input_source::PublicationScope& scope, bool outer, std::uint32_t user,
    DWORD original_result, std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, const XINPUT_STATE& candidate, std::uint64_t staged_revision,
    XINPUT_STATE* output, bool interference_clear, bool original_output_known, bool staged_lane, bool private_lane) noexcept {
    LastError error;
    if (!outer || user > 3 || !scope.owns()) return original_result;
    const bool stage_current = staged_revision && staged_revision == revision_witness(scope);
    const bool stale_stage = staged_lane && !stage_current;
    const DWORD selected_result = stale_stage ? original_result : returned_result;
    XINPUT_STATE returned = candidate;
    if (stale_stage) returned.Gamepad = {};
    // Successful transport without a valid original report cannot authorize an
    // invented neutral write. A fresh scripted success over an original failure
    // remains its separate legacy competitor report, never a raw-source fact.
    const bool has_output = output && selected_result == ERROR_SUCCESS &&
        (original_output_known || original_result != ERROR_SUCCESS);
    const auto& observation = poll.staged_actor;
    const bool actor_current = poll.prepared && poll.staged_actor_current;
    const bool clock_known = poll.prepared && poll.staged_clock_known;
    sample_environment(scope);
    Lock lock(shared.lock);
    auto& source = shared.sources[user];
    note_source(source, original_result, original_output_known, original_ms);
    const auto now = environment::now();
    const auto raw_pad = pad(raw);
    revoke_on_publication();
    policy::Output plan{original_result, raw_packet, has_output ? pad(returned.Gamepad) : policy::Pad{}};
    policy::Input input;
    bool deferred{};
    Entry* entry{};
    if (shared.active != no_entry) {
        auto& pulse_entry = shared.entries[shared.active];
        if (!pulse_entry.admitting && pulse_entry.receipt.handle.sequence == poll.sequence && pulse_entry.receipt.user == user) entry = &pulse_entry;
    }
    if (entry) {
        auto& r = entry->receipt;
        r.original_result_known = true; r.original_result = original_result; stamp(r, now);
        if (original_result != ERROR_SUCCESS) increment(r.original_failures);
        const bool same_source = source.connected && source.epoch == r.source_epoch && source.epoch &&
            original_ms == source.observed_ms && now >= original_ms && now - original_ms <= 100;
        if (!same_source) {
            auto mask = policy::failure_bit(policy::FailedCheck::source_fresh);
            if (original_result != ERROR_SUCCESS) mask |= policy::failure_bit(policy::FailedCheck::original_result);
            if (!has_output) mask |= policy::failure_bit(policy::FailedCheck::output);
            if (selected_result != original_result) mask |= policy::failure_bit(policy::FailedCheck::transport_result);
            if (!original_ms || now < original_ms || now - original_ms > policy::Pulse::maximum_gap_ms)
                mask |= policy::failure_bit(policy::FailedCheck::source_clock);
            remember_rejection(*entry, mask, model::RejectionStage::service_plan, &observation);
            revoke(*entry, model::Status::revoked, model::Reason::source_changed);
        }
        if (now >= r.expires_ms) {
            remember_rejection(*entry, policy::failure_bit(policy::FailedCheck::deadline), model::RejectionStage::service_plan, &observation);
            revoke(*entry, model::Status::expired, model::Reason::deadline);
        }
        if (!entry->started && entry->ending == model::Status::released && actor_current && clock_known && same_source) {
            entry->started = shared.pulse.request(key(*entry), r.button, r.requested_ms);
            if (!entry->started) revoke(*entry, model::Status::revoked, model::Reason::sequence_exhausted);
            else poll.ticket = shared.pulse.ticket();
        }
        if (entry->started) {
            input.key = key(*entry); input.now_ms = now; input.source_observed_ms = original_ms;
            input.clock_observed_ms = clock_known ? poll.staged_clock_ms : 0;
            input.serial = clock_known ? poll.staged_serial : 0; input.seconds = clock_known ? poll.staged_seconds : 0;
            input.original_result = original_result; input.original_packet = raw_packet;
            input.raw = raw_pad; input.returned = plan.pad;
            input.has_output = has_output; input.transport_matches = selected_result == original_result;
            input.outer_game_poll = true; input.source_fresh = same_source; input.actor_current = actor_current;
            input.focused = publication_facts.focused; input.gameplay = publication_facts.gameplay;
            input.menu_closed = publication_facts.menu_closed;
            input.interference_clear = !private_lane && !stale_stage && interference_clear && publication_facts.interference_clear;
            deferred = warmup_lock_contention(*entry, observation) && shared.pulse.defer_warmup(poll.ticket, input, plan);
            if (deferred) increment(r.warmup_deferrals);
            else {
                plan = shared.pulse.poll(poll.ticket, input);
                remember_policy_rejection(*entry, model::RejectionStage::core_plan, observation);
            }
            if (plan.press_candidate) increment(r.press_candidates);
            r.report_debt = shared.pulse.release_debt();
        }
    }
    if (has_output) {
        if (entry && entry->started && (plan.press_candidate || plan.release_candidate)) {
            // Recheck deadlines and current capture facts at the publication
            // boundary, without dropping the generation/publication gate.
            input.focused = publication_facts.focused; input.gameplay = publication_facts.gameplay;
            input.menu_closed = publication_facts.menu_closed;
            input.interference_clear = !private_lane && !stale_stage && interference_clear && publication_facts.interference_clear;
            input.now_ms = environment::now();
            input.source_fresh = source.connected && source.epoch == entry->receipt.source_epoch &&
                source.epoch && original_ms == source.observed_ms && input.now_ms >= original_ms &&
                input.now_ms - original_ms <= 100;
            plan = shared.pulse.poll({plan.generation}, input);
            remember_policy_rejection(*entry, model::RejectionStage::prepublish, observation);
            stamp(entry->receipt, input.now_ms);
            entry->receipt.report_debt = shared.pulse.release_debt();
        }
        returned.Gamepad.wButtons = plan.pad.buttons;
        // A stale scripted/filter stage never lends even one pressed button to
        // a pulse. The approved bounded fallback is one full neutral report.
        if (stale_stage) returned.Gamepad = {};
        if (private_lane) returned.Gamepad = candidate.Gamepad;
        const auto revision = report_revision();
        if (exhausted.load() && !private_lane) {
            if (entry) revoke(*entry, model::Status::revoked, model::Reason::sequence_exhausted);
            returned.Gamepad = {};
        }
        const bool activate = plan.press_candidate || stale_stage;
        const bool pulse_on_user = shared.active != no_entry && shared.entries[shared.active].receipt.user == user;
        const auto final_pad = pad(returned.Gamepad);
        // With no claim on this controller and nothing owed, the source's own
        // report takes its own packet number back (PacketContinuity::handback).
        if (pulse_on_user || activate || private_lane || !source.packets.handback(source.epoch, revision,
                raw_packet, returned.dwPacketNumber, raw_pad, final_pad)) {
            returned.dwPacketNumber = source.packets.translate(source.epoch, revision,
                raw_packet, returned.dwPacketNumber, raw_pad, final_pad, activate);
        }
        sync_external_writer();
        const bool published = publish(output, returned);
        if (entry && entry->started && !private_lane) {
            if (!deferred) (void)shared.pulse.confirm(plan, published);
            auto& r = entry->receipt;
            if (published && plan.press_candidate) increment(r.press_publications);
            if (published && plan.release_candidate) increment(r.neutral_publications);
            r.report_debt = shared.pulse.release_debt();
            if (!published) {
                remember_rejection(*entry, 0, model::RejectionStage::publication, &observation);
                revoke(*entry, model::Status::revoked, model::Reason::publication_unconfirmed);
            }
        }
    } else {
        // A report with nothing to publish, such as a disconnect, still changes
        // which streams are connected: an unplugged controller no longer keeps
        // leases and captures refused for the others.
        sync_external_writer();
    }
    if (entry && entry->started) {
        auto& r = entry->receipt;
        switch (shared.pulse.phase()) {
        case policy::Phase::warming: r.status = model::Status::warming; break;
        case policy::Phase::press: r.status = model::Status::pressing; break;
        case policy::Phase::releasing: r.status = model::Status::releasing; break;
        case policy::Phase::complete: r.status = model::Status::releasing; break;
        case policy::Phase::revoked:
            if (entry->ending == model::Status::released) {
                entry->ending = model::Status::revoked; r.reason = policy_reason(r.first_rejection_mask);
            }
            r.status = model::Status::releasing; break;
        default: break;
        }
        r.quarantined = r.report_debt && (!source.connected || source.epoch != r.source_epoch);
    }
    return selected_result;
}

DWORD finish_staged(Poll& poll, const native_input_source::PublicationScope& scope, bool outer, std::uint32_t user,
    DWORD original_result, std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, const XINPUT_STATE& candidate, std::uint64_t staged_revision,
    XINPUT_STATE* output, bool interference_clear, bool original_output_known) noexcept {
    return finish_core(poll, scope, outer, user, original_result, original_ms, raw_packet, raw,
        returned_result, candidate, staged_revision, output, interference_clear, original_output_known, true, false);
}

void finish(Poll& poll, bool outer, std::uint32_t user, DWORD original_result,
    std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, XINPUT_STATE* output, bool interference_clear) noexcept {
    LastError error;
    if (!outer || user > 3) return;
    XINPUT_STATE candidate{};
    const bool copied = output && returned_result == ERROR_SUCCESS && copy(output, candidate);
    prepare_finish(poll);
    native_input_source::PublicationScope scope; if (!scope.owns()) return;
    // Compatibility adapter supplies passive observations, never evidence that
    // the complete staged capture publication contract was used.
    (void)finish_core(poll, scope, outer, user, original_result, original_ms, raw_packet, raw,
        returned_result, candidate, revision_witness(scope), output,
        interference_clear, original_result == ERROR_SUCCESS && copied, false, false);
}

void finish_private(Poll& poll, bool outer, std::uint32_t user, DWORD original_result,
    std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, XINPUT_STATE* output, bool original_output_known) noexcept {
    LastError error;
    if (!outer || user > 3) return;
    XINPUT_STATE candidate{};
    if (output && returned_result == ERROR_SUCCESS && !copy(output, candidate)) return;
    prepare_finish(poll);
    native_input_source::PublicationScope scope; if (!scope.owns()) return;
    (void)finish_core(poll, scope, outer, user, original_result, original_ms, raw_packet, raw,
        returned_result, candidate, revision_witness(scope), output, false, original_output_known, false, true);
}

void tick(std::uintptr_t base, std::uintptr_t client, bool ready) noexcept {
    LastError error;
    Actor actor; std::uint64_t owner{}, sequence{};
    {
        native_input_source::PublicationScope scope; if (!scope.owns()) return;
        sample_environment(scope);
        Lock lock(shared.lock);
        const auto now = environment::now();
        if (shared.observed_base != base || shared.observed_client != client || shared.ready != ready ||
            shared.client_thread != environment::thread()) {
            shared.context_generation = issue(shared.next_context);
            shared.observed_base = base; shared.observed_client = client;
        }
        shared.ready = ready; shared.eligible_at = now; shared.client_thread = environment::thread();
        const auto guard = pulse_guard(now);
        revoke_on_publication();
        if (shared.active == no_entry) return;
        auto& entry = shared.entries[shared.active];
        if (entry.admitting) return;
        if (!guard.ready) {
            remember_rejection(entry, 0, model::RejectionStage::tick_ready);
            revoke(entry, model::Status::revoked, model::Reason::unavailable);
        }
        if (now >= entry.receipt.expires_ms) {
            remember_rejection(entry, policy::failure_bit(policy::FailedCheck::deadline), model::RejectionStage::tick_deadline);
            revoke(entry, model::Status::expired, model::Reason::deadline);
        }
        const auto phase = shared.pulse.phase();
        if (entry.receipt.report_debt || (entry.started && phase != policy::Phase::complete && phase != policy::Phase::revoked)) return;
        if (!entry.started && entry.ending == model::Status::released) return;
        actor = entry.actor; owner = entry.owner; sequence = entry.receipt.handle.sequence;
    }
    (void)actor_control_native::disable_clock(owner, sequence, actor);
    if (!actor_control_native::retire(owner, sequence, actor, true)) return;
    native_input_source::PublicationScope scope; if (!scope.owns()) return;
    Lock lock(shared.lock);
    if (shared.active == no_entry) return;
    auto& entry = shared.entries[shared.active];
    if (entry.owner != owner || entry.receipt.handle.sequence != sequence || entry.receipt.report_debt) return;
    entry.receipt.claim_released = true; entry.receipt.status = entry.ending;
    stamp(entry.receipt, environment::now());
    if (entry.started) (void)shared.pulse.acknowledge(key(entry));
    shared.active = no_entry;
    sync_external_writer();
    if (entry.receipt.orphaned) entry = {};
}
}
