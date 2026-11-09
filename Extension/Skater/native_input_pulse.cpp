#include "native_input_pulse.h"
#include "native_input_pulse_environment.h"
#include "native_input_pulse_transport.h"
#include "actor_control.h"
#include "Extension/Input/input_publication.h"
#include "Extension/Input/native_input_source.h"
#include "Engine/Game/Input/plugin_input_policy.h"
#include <array>
#include <limits>

namespace dingosdk::native_input_pulse {
namespace {
namespace model = game_input_pulse;
namespace policy = input_pulse;
namespace source_service = native_input_source;
namespace controller = dingosdk::input;
using Actor = actor_control_native::Actor;
constexpr std::size_t no_entry = model::retained_capacity;
struct LastError {
    DWORD value = GetLastError();
    ~LastError() { SetLastError(value); }
};
struct Source {
    std::uint64_t epoch{}, observed_ms{}, latest_poll{};
    bool connected{}, clean{}, confirmed{};
    DWORD confirmed_packet{};
    policy::Pad confirmed_pad;
    policy::PacketContinuity packets;
};
struct Entry {
    model::Receipt receipt;
    Actor actor;
    std::uint64_t owner{};
    model::Status ending{model::Status::released};
    bool occupied{}, admitting{}, started{}, rejection_recorded{};
};
struct Shared {
    std::array<Entry, model::retained_capacity> entries;
    std::array<Source, 4> sources;
    std::array<std::uint64_t, 4> starts{};
    policy::Pulse pulse;
    std::size_t active{no_entry};
    std::uint64_t next_sequence{1}, next_epoch{1}, next_poll{1}, eligible_at{};
    std::uintptr_t base{}, client{};
    DWORD client_thread{};
    bool ready{}, failed{};
};
// Every access uses the capture/replacement broker's publication gate. Native
// inspection, actor calls and claim retirement always happen outside that gate.
Shared shared;
struct Facts {
    std::uint64_t revision{};
    bool focused{}, gameplay{}, menu_closed{}, interference_clear{};
};
Facts facts() noexcept {
    const auto revision = source_service::publication_revision();
    return {revision, environment::focused(), environment::gameplay(),
        environment::menu_closed(), environment::interference_clear()};
}
bool current(const Facts& sampled, std::uint64_t now) noexcept {
    return sampled.revision == source_service::publication_revision() && sampled.focused && sampled.gameplay &&
        sampled.menu_closed && source_service::native_menu_closed(now) && sampled.interference_clear;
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
#include "native_input_pulse_helpers.inc"

void note_source(Source& source, const Poll& poll, DWORD original_result,
    bool known, bool clean, std::uint64_t observed) noexcept {
    if (!poll.observation || poll.observation != source.latest_poll || !observed ||
        observed < source.observed_ms) return;
    const bool connected = original_result == ERROR_SUCCESS && known;
    if (connected != source.connected || (connected && !source.epoch)) source.epoch = issue(shared.next_epoch);
    source.connected = connected;
    source.clean = connected && clean;
    source.observed_ms = observed;
}
void status(Entry& entry, Source& source) noexcept {
    if (!entry.started) return;
    auto& receipt = entry.receipt;
    switch (shared.pulse.phase()) {
    case policy::Phase::warming: receipt.status = model::Status::warming; break;
    case policy::Phase::press: receipt.status = model::Status::pressing; break;
    case policy::Phase::releasing: case policy::Phase::complete: receipt.status = model::Status::releasing; break;
    case policy::Phase::revoked:
        if (entry.ending == model::Status::released) {
            entry.ending = model::Status::revoked;
            receipt.reason = policy_reason(receipt.first_rejection_mask);
        }
        receipt.status = model::Status::releasing;
        break;
    default: break;
    }
    receipt.report_debt = shared.pulse.release_debt();
    receipt.quarantined = receipt.report_debt && (!source.connected || source.epoch != receipt.source_epoch);
}
}

bool request(std::uint64_t owner, std::uint32_t user, std::uint16_t button,
    model::Handle& handle, model::Reason& reason) noexcept {
    LastError error;
    handle = {}; reason = model::Reason::none;
    if (!owner) { reason = model::Reason::invalid_owner; return false; }
    if (user > 3) { reason = model::Reason::invalid_source; return false; }
    if (!model::valid_button(button)) { reason = model::Reason::invalid_button; return false; }
    const auto sampled = facts();
    std::size_t slot = no_entry;
    std::uint64_t sequence{};
    {
        source_service::PublicationScope scope;
        if (!scope.owns()) { reason = model::Reason::busy; return false; }
        const auto now = environment::now();
        if (!shared.ready || !shared.base || !shared.client || shared.failed) {
            reason = model::Reason::client_not_ready; return false;
        }
        if (environment::thread() != shared.client_thread) { reason = model::Reason::wrong_thread; return false; }
        if (!shared.eligible_at || now < shared.eligible_at || now - shared.eligible_at > 250) {
            reason = model::Reason::client_tick_stale; return false;
        }
        if (!sampled.menu_closed || !source_service::native_menu_closed(now)) {
            reason = model::Reason::menu_open; return false;
        }
        if (!current(sampled, now)) { reason = model::Reason::interference; return false; }
        if (shared.active != no_entry) { reason = model::Reason::busy; return false; }
        const auto& source = shared.sources[user];
        if (!source.connected || !source.clean || !source.epoch || now < source.observed_ms ||
            now - source.observed_ms > policy::Pulse::maximum_gap_ms) {
            reason = model::Reason::source_unavailable; return false;
        }
        unsigned recent{};
        for (const auto started : shared.starts) if (started && (now < started || now - started < 1000)) ++recent;
        if (recent == shared.starts.size()) { reason = model::Reason::rate_limited; return false; }
        for (std::size_t i = 0; i < shared.entries.size(); ++i)
            if (!shared.entries[i].occupied) { slot = i; break; }
        if (slot == no_entry) { reason = model::Reason::capacity; return false; }
        sequence = issue(shared.next_sequence);
        if (!sequence || now > std::numeric_limits<std::uint64_t>::max() - model::lifetime_ms) {
            reason = model::Reason::sequence_exhausted; return false;
        }
        if (!source_service::reserve_pulse_output(owner, sequence, user, now)) {
            reason = model::Reason::busy; return false;
        }
        auto& entry = shared.entries[slot];
        entry = {}; entry.occupied = entry.admitting = true; entry.owner = owner;
        auto& receipt = entry.receipt;
        receipt.handle = {sequence}; receipt.user = user; receipt.button = button;
        receipt.requested_ms = receipt.observed_ms = now;
        receipt.expires_ms = now + model::lifetime_ms; receipt.source_epoch = source.epoch;
        shared.active = slot;
        for (auto& started : shared.starts)
            if (!started || (now >= started && now - started >= 1000)) { started = now; break; }
    }
    Actor actor; actor_control_native::Reason native_reason{};
    const bool acquired = actor_control_native::acquire(owner, sequence, &eligible_state, actor, native_reason,
        actor_control_native::Continuity::observed_context);
    const bool clock = acquired && actor_control_native::enable_clock(owner, sequence, actor, native_reason);
    const bool abandoned = acquired && !clock && actor_control_native::retire(owner, sequence, actor, true);
    {
        source_service::PublicationScope scope;
        if (!scope.owns()) return false;
        auto& entry = shared.entries[slot];
        if (!clock) {
            if (!acquired || abandoned) {
                (void)source_service::release_pulse_output(owner, sequence);
                entry = {}; shared.active = no_entry;
            } else {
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
    LastError error; source_service::PublicationScope scope;
    if (!scope.owns()) return false;
    const auto* entry = find(owner, handle);
    if (!entry) return false;
    receipt = entry->receipt; return true;
}
bool cancel(std::uint64_t owner, model::Handle handle) noexcept {
    LastError error; source_service::PublicationScope scope;
    if (!scope.owns()) return false;
    auto* entry = find(owner, handle);
    if (!entry || entry->admitting || model::terminal(entry->receipt.status)) return false;
    revoke(*entry, model::Status::cancelled, model::Reason::cancelled); return true;
}
bool acknowledge(std::uint64_t owner, model::Handle handle) noexcept {
    LastError error; source_service::PublicationScope scope;
    if (!scope.owns()) return false;
    auto* entry = find(owner, handle);
    if (!entry || !model::terminal(entry->receipt.status) || entry->receipt.report_debt || !entry->receipt.claim_released)
        return false;
    *entry = {}; return true;
}
void release_all(std::uint64_t owner) noexcept {
    LastError error; source_service::PublicationScope scope;
    if (!scope.owns()) return;
    for (auto& entry : shared.entries) if (entry.occupied && entry.owner == owner) {
        entry.receipt.orphaned = true;
        if (model::terminal(entry.receipt.status) && entry.receipt.claim_released && !entry.receipt.report_debt) entry = {};
        else revoke(entry, model::Status::cancelled, model::Reason::cancelled);
    }
}

void begin(bool outer, std::uint32_t user, Poll& poll) noexcept {
    LastError error;
    if (!outer || user > 3 || poll.user < 4) return;
    Actor actor; std::uint64_t owner{};
    {
        source_service::PublicationScope scope;
        if (!scope.owns()) return;
        poll.user = user; poll.started_ms = environment::now();
        poll.begin_revision = source_service::publication_revision();
        poll.observation = issue(shared.next_poll);
        if (!poll.observation) { shared.failed = true; return; }
        shared.sources[user].latest_poll = poll.observation;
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
    if (poll.user >= 4) return;
    Actor actor; std::uint64_t owner{};
    {
        source_service::PublicationScope scope;
        if (!scope.owns()) return;
        if (shared.active != no_entry) {
            const auto& entry = shared.entries[shared.active];
            if (!entry.admitting && entry.receipt.handle.sequence == poll.sequence) { actor = entry.actor; owner = entry.owner; }
        }
    }
    Actor live; actor_control_native::State state; actor_control_native::Reason issue{};
    auto& observation = poll.staged_actor;
    observation = {};
    observation.known = true; observation.owner_present = owner != 0;
    observation.call_active = poll.call.active(); observation.enter = poll.enter_observation;
    observation.inspect_attempted = observation.owner_present && observation.call_active;
    observation.inspect_succeeded = observation.inspect_attempted &&
        actor_control_native::inspect(owner, poll.sequence, actor, live, state, issue, observation.inspect);
    observation.actor_equal = observation.inspect_succeeded && live == actor;
    poll.staged_actor_current = observation.actor_equal;
    actor_control_native::Clock clock;
    observation.clock_attempted = poll.staged_actor_current;
    poll.staged_clock_known = observation.clock_attempted && actor_control_native::read_clock(owner, poll.sequence, actor, clock);
    observation.clock_known = poll.staged_clock_known;
    poll.staged_serial = poll.staged_clock_known ? clock.serial : 0;
    poll.staged_clock_ms = poll.staged_clock_known ? clock.observed_ms : 0;
    poll.staged_seconds = poll.staged_clock_known ? clock.seconds : 0;
    poll.prepared = true;
}

void finish(Poll& poll, bool outer, std::uint32_t user, DWORD original_result,
    std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, XINPUT_STATE* output, bool interference_clear,
    std::uint64_t staged_revision, bool original_output_known) noexcept {
    LastError error;
    if (!outer || user > 3 || poll.user != user) return;
    if (!poll.prepared) prepare_finish(poll);
    const auto sampled = facts();
    XINPUT_STATE returned{};
    const bool has_output = output && returned_result == ERROR_SUCCESS && transport::read(output, returned);
    source_service::PublicationScope scope;
    if (!scope.owns()) return;
    const auto now = environment::now();
    auto& source = shared.sources[user];
    const bool stage_current = poll.begin_revision && poll.begin_revision == source_service::publication_revision() &&
        staged_revision && staged_revision == source_service::publication_revision();
    const auto raw_pad = pad(raw);
    const bool equal = original_output_known && original_result == ERROR_SUCCESS && has_output &&
        returned_result == original_result && returned.dwPacketNumber == raw_packet && pad(returned.Gamepad) == raw_pad;
    note_source(source, poll, original_result, original_output_known, equal && stage_current, original_ms);
    Entry* entry{};
    if (shared.active != no_entry) {
        auto& candidate = shared.entries[shared.active];
        if (!candidate.admitting && candidate.receipt.handle.sequence == poll.sequence && candidate.receipt.user == user)
            entry = &candidate;
    }
    if (!entry) return;
    auto& receipt = entry->receipt;
    const auto& observation = poll.staged_actor;
    receipt.original_result_known = true; receipt.original_result = original_result; stamp(receipt, now);
    if (original_result != ERROR_SUCCESS) increment(receipt.original_failures);
    const bool same_source = poll.observation && poll.observation == source.latest_poll && source.connected &&
        source.epoch && source.epoch == receipt.source_epoch && original_ms == source.observed_ms &&
        original_ms >= poll.started_ms && now >= original_ms && now - original_ms <= policy::Pulse::maximum_gap_ms &&
        now >= poll.started_ms && now - poll.started_ms <= policy::Pulse::maximum_gap_ms;
    if (!same_source) {
        auto mask = policy::failure_bit(policy::FailedCheck::source_fresh);
        if (original_result != ERROR_SUCCESS) mask |= policy::failure_bit(policy::FailedCheck::original_result);
        if (!has_output || !original_output_known) mask |= policy::failure_bit(policy::FailedCheck::output);
        if (returned_result != original_result) mask |= policy::failure_bit(policy::FailedCheck::transport_result);
        if (!original_ms || now < original_ms || now - original_ms > policy::Pulse::maximum_gap_ms)
            mask |= policy::failure_bit(policy::FailedCheck::source_clock);
        remember_rejection(*entry, mask, model::RejectionStage::service_plan, &observation);
        revoke(*entry, model::Status::revoked, model::Reason::source_changed);
    }
    if (now >= receipt.expires_ms) {
        remember_rejection(*entry, policy::failure_bit(policy::FailedCheck::deadline), model::RejectionStage::service_plan, &observation);
        revoke(*entry, model::Status::expired, model::Reason::deadline);
    }
    if (!entry->started && entry->ending == model::Status::released && poll.staged_actor_current && poll.staged_clock_known && same_source) {
        entry->started = shared.pulse.request(key(*entry), receipt.button, receipt.requested_ms);
        if (!entry->started) revoke(*entry, model::Status::revoked, model::Reason::sequence_exhausted);
        else poll.ticket = shared.pulse.ticket();
    }
    if (!entry->started) return;
    policy::Input input;
    input.key = key(*entry); input.now_ms = now; input.source_observed_ms = original_ms;
    input.clock_observed_ms = poll.staged_clock_ms;
    input.serial = poll.staged_serial; input.seconds = poll.staged_seconds;
    input.original_result = original_result; input.original_packet = raw_packet;
    input.raw = raw_pad; input.returned = has_output ? pad(returned.Gamepad) : policy::Pad{};
    input.has_output = has_output && original_output_known; input.transport_matches = returned_result == original_result;
    input.outer_game_poll = true; input.source_fresh = same_source;
    input.actor_current = poll.staged_actor_current;
    input.focused = sampled.focused; input.gameplay = sampled.gameplay;
    input.menu_closed = sampled.menu_closed && source_service::native_menu_closed(now);
    input.interference_clear = stage_current && interference_clear && sampled.interference_clear &&
        (!has_output || returned.dwPacketNumber == raw_packet) &&
        source_service::pulse_output_current(entry->owner, receipt.handle.sequence) &&
        sampled.revision == source_service::publication_revision();
    policy::Output plan{original_result, raw_packet, input.returned};
    const bool deferred = warmup_lock_contention(*entry, observation) && shared.pulse.defer_warmup(poll.ticket, input, plan);
    if (deferred) increment(receipt.warmup_deferrals);
    else {
        plan = shared.pulse.poll(poll.ticket, input);
        remember_policy_rejection(*entry, model::RejectionStage::core_plan, observation);
    }
    if (plan.press_candidate) increment(receipt.press_candidates);
    receipt.report_debt = shared.pulse.release_debt();

    if (plan.press_candidate || plan.release_candidate) {
        // A bounded clock read repeats the deadline/freshness decision at the
        // write. Native inspection and UI/provider reads remain outside the gate.
        input.now_ms = environment::now();
        input.menu_closed = input.menu_closed && source_service::native_menu_closed(input.now_ms);
        input.source_fresh = same_source && input.now_ms >= original_ms &&
            input.now_ms - original_ms <= policy::Pulse::maximum_gap_ms;
        plan = shared.pulse.poll({plan.generation}, input);
        remember_policy_rejection(*entry, model::RejectionStage::prepublish, observation);
        stamp(receipt, input.now_ms);
    }

    // Real Start must reach the menu immediately, including while a synthetic
    // press still owes release. Menu/unknown/stale reports get no pulse write.
    const bool writable = input.source_fresh && equal && stage_current && interference_clear && current(sampled, input.now_ms) &&
        source_service::pulse_output_current(entry->owner, receipt.handle.sequence) && !(raw.wButtons & controller::menu_button);
    if (writable && (plan.press_candidate || plan.release_candidate)) {
        const bool handback = plan.release_candidate && source.confirmed &&
            (raw_packet != source.confirmed_packet || raw_pad == source.confirmed_pad);
        if (plan.release_candidate && !handback) plan.release_candidate = false;
        returned.Gamepad.wButtons = controller::preserve_menu_button(raw.wButtons, plan.pad.buttons);
        if (handback) returned.dwPacketNumber = raw_packet;
        else returned.dwPacketNumber = source.packets.translate(source.epoch, shared.pulse.revision(),
            raw_packet, returned.dwPacketNumber, raw_pad, pad(returned.Gamepad), true);
        const bool published = transport::write(output, returned);
        source.confirmed = published;
        if (published) { source.confirmed_packet = returned.dwPacketNumber; source.confirmed_pad = pad(returned.Gamepad); }
        if (!deferred) (void)shared.pulse.confirm(plan, published);
        if (published && plan.press_candidate) increment(receipt.press_publications);
        if (published && plan.release_candidate) increment(receipt.neutral_publications);
        if (published && handback) source.packets = {};
        if (!published) {
            remember_rejection(*entry, 0, model::RejectionStage::publication, &observation);
            revoke(*entry, model::Status::revoked, model::Reason::publication_unconfirmed);
        }
    }
    status(*entry, source);
}

void tick(std::uintptr_t base, std::uintptr_t client, bool ready) noexcept {
    LastError error;
    const auto sampled = facts();
    Actor actor; std::uint64_t owner{}, sequence{};
    {
        source_service::PublicationScope scope;
        if (!scope.owns()) return;
        const auto now = environment::now();
        const bool changed = shared.base != base || shared.client != client || shared.client_thread != environment::thread();
        shared.base = base; shared.client = client;
        shared.ready = ready && base && client && !shared.failed;
        shared.eligible_at = now; shared.client_thread = environment::thread();
        if (shared.active == no_entry) return;
        auto& entry = shared.entries[shared.active];
        if (entry.admitting) return;
        if (!shared.ready || changed || !current(sampled, now)) {
            remember_rejection(entry, 0, model::RejectionStage::tick_ready);
            revoke(entry, model::Status::revoked,
                !sampled.menu_closed || !source_service::native_menu_closed(now) ? model::Reason::menu_open : model::Reason::unavailable);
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
    source_service::PublicationScope scope;
    if (!scope.owns() || shared.active == no_entry) return;
    auto& entry = shared.entries[shared.active];
    if (entry.owner != owner || entry.receipt.handle.sequence != sequence || entry.receipt.report_debt) return;
    if (!source_service::release_pulse_output(owner, sequence)) return;
    entry.receipt.claim_released = true; entry.receipt.status = entry.ending;
    stamp(entry.receipt, environment::now());
    if (entry.started) (void)shared.pulse.acknowledge(key(entry));
    shared.active = no_entry;
    if (entry.receipt.orphaned) entry = {};
}
}
