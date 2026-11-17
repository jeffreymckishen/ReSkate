#include "actor_control_internal.h"
#include "native_actions.h"
#include "Engine/Game/Build/20260929/native_actions.h"
#include "Engine/Game/Build/20260929/no_bail.h"
#include "Engine/Game/Build/20260929/skater_state.h"
#include "Engine/Game/Build/20260929/engine.h"
#include "Engine/Game/Build/addresses.h"
#include "Engine/Core/Platform/memory.h"
#include "Extension/Multiplayer/Remote/native_skater.h"
#include "Extension/Profile/local_profile_runtime.h"
#include "Extension/UI/Overlay/overlay.h"
#include "Extension/UI/NativeMenu/throwdown_menu.h"
#include "Extension/World/owned_bodies.h"
#include <array>
#include <cmath>
#include <string>

namespace dingosdk {
namespace {
using namespace actor_control_internal;
using namespace addr::no_bail;
constexpr auto highest = memory::highest_user_address;
template<class T> bool read(std::uintptr_t address, T& value) noexcept { return memory::peek(address, value); }
Protection& protection() noexcept { return shared_protection(); }
std::uintptr_t pointer(std::uintptr_t value, std::uintptr_t offset = 0) noexcept { return actor_pointer(value, offset); }
bool resolve(std::uintptr_t client, std::uintptr_t entity, Owner& owner) noexcept { return resolve_actor(client, entity, owner); }
bool dark_pop_protecting(std::uint64_t now) noexcept { return dark_pop_active(now); }
namespace action_addr = addr::native_actions;
bool action_world(std::uintptr_t context, std::uintptr_t& world) noexcept {
    using World = std::uintptr_t (*)(std::uintptr_t);
    __try {
        world = reinterpret_cast<World>(protection().base + action_addr::physics_world.rva)(context);
        return world >= 0x10000 && world <= highest - action_addr::world_state - sizeof(std::uintptr_t);
    } __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
bool action_capture(const Owner& expected, ActionBinding& binding, std::uint64_t& epoch) noexcept {
    const auto base = protection().base;
    std::uint64_t after{};
    binding.actor_epoch = protection().actions.actor_destruction.load(std::memory_order_acquire);
    if (!multiplayer::entity_destruction_epoch(base, epoch) ||
        !resolve(expected.client, expected.entity, binding.owner) || binding.owner != expected) return false;
    binding.game_context = pointer(expected.entity, action_addr::entity_context);
    if (!binding.game_context || pointer(expected.client, action_addr::client_context) != binding.game_context ||
        !action_world(binding.game_context, binding.world)) return false;
    binding.world_state = pointer(binding.world, action_addr::world_state);
    binding.lifetime_epoch = epoch;
    return binding.world_state && multiplayer::entity_destruction_epoch(base, after) && epoch == after &&
        binding.actor_epoch == protection().actions.actor_destruction.load(std::memory_order_acquire);
}
ActionBinding context_binding(const actor_control_native::Actor& actor) noexcept {
    return {{actor.client, actor.entity, actor.player, actor.player_handle, actor.component, actor.core,
        actor.context, actor.selector, actor.causes, actor.rig}, actor.game_context, actor.world,
        actor.world_state, actor.world_generation, actor.lifetime_epoch, actor.actor_epoch};
}
struct ActionStateWitness {
    skater_action::State state;
    std::uintptr_t trick{}, offboard{};
    bool operator==(const ActionStateWitness&) const = default;
};
ActionStateWitness action_state(const Owner& owner) noexcept {
    ActionStateWitness result; auto& state = result.state;
    state.known = read(owner.context + action_addr::physics_state, state.value);
    if (!state.known || state.value != offboard_physics_state) return result;
    result.trick = pointer(owner.core, action_addr::trick_state);
    result.offboard = pointer(result.trick, action_addr::offboard_state);
    const auto offboard = result.offboard;
    std::uint8_t ragdoll{}, air{};
    if (offboard && read(offboard + action_addr::ragdoll, ragdoll) && ragdoll <= 1) {
        state.ragdoll_known = true; state.ragdoll = ragdoll != 0;
    }
    if (offboard && read(offboard + action_addr::in_air, air) && air <= 1) {
        state.in_air_known = true; state.in_air = air != 0;
    }
    return result;
}
skater_action::Reason action_controls() noexcept {
    DWORD process{};
    const auto window = GetForegroundWindow();
    if (!window || !GetWindowThreadProcessId(window, &process) || process != GetCurrentProcessId() ||
        overlay::interface_open() || !multiplayer::native_throwdown_gameplay_input_allowed())
        return skater_action::Reason::focus_changed;
    bool teleporting{};
    if (!try_local_skater_teleport_pending(teleporting))
        return skater_action::Reason::unavailable;
    if (teleporting)
        return skater_action::Reason::teleporting;
    return skater_action::Reason::none;
}
bool action_protection_locked(const Owner& owner, std::uint64_t now) noexcept {
    const auto& p = protection();
    return (p.lease.owner == owner && p.lease.active(now)) ||
        (p.board.owner == owner && now < p.board.until);
}

void action_destroyed(std::uintptr_t entity) noexcept {
    // The process epoch brackets capture; this local epoch also identifies
    // destruction of the currently watched actor.
    auto& actions = protection().actions;
    if (entity && actions.watched_entity.load(std::memory_order_acquire) == entity)
        actions.actor_destruction.fetch_add(1, std::memory_order_release);
}
skater_action::Reason action_validate(const ActionBinding& expected, ActionBinding& live,
                                     skater_action::State& state, std::uint64_t& epoch,
                                     bool nonblocking = false) noexcept {
    if (const auto issue = action_controls(); issue != skater_action::Reason::none) return issue;
    auto& p = protection();
    if (nonblocking) {
        if (!TryAcquireSRWLockShared(&p.lock))
            return skater_action::Reason::unavailable;
    } else AcquireSRWLockShared(&p.lock);
    const auto ready = p.actions.ready && p.actions.world_contract &&
        GetTickCount64() - p.actions.tick_at < skater_action::offer_timeout_ms;
    const auto generation = p.actions.world_generation;
    const auto lease = p.lease; const auto board = p.board;
    ReleaseSRWLockShared(&p.lock);
    if (!ready) return skater_action::Reason::unavailable;
    if (!action_capture(expected.owner, live, epoch))
        return skater_action::Reason::actor_changed;
    live.world_generation = generation;
    if (live.actor_epoch != expected.actor_epoch)
        return skater_action::Reason::actor_destroyed;
    if (const auto fence = skater_action::lifetime_fence(expected.lifetime_epoch, live.lifetime_epoch,
        expected.world_generation, live.world_generation); fence != skater_action::Reason::none)
        return fence;
    if (live.game_context != expected.game_context || live.world != expected.world ||
        live.world_state != expected.world_state || live.world_generation != expected.world_generation)
        return skater_action::Reason::world_changed;
    const auto now = GetTickCount64();
    if (dark_pop_protecting(now) || (lease.owner == expected.owner && lease.active(now)) ||
        (board.owner == expected.owner && now < board.until))
        return skater_action::Reason::protection_conflict;
    const auto first_state = action_state(live.owner);
    ActionBinding after; std::uint64_t after_epoch{};
    if (!action_capture(expected.owner, after, after_epoch))
        return skater_action::Reason::actor_changed;
    after.world_generation = generation;
    if (after != live || epoch != after_epoch || action_state(after.owner) != first_state)
        return skater_action::Reason::context_changed;
    if (!first_state.state.known) {
        state = first_state.state;
        return skater_action::Reason::unsupported_state;
    }
    // Close the current controls/teleport observation after full owner/world
    // recapture. This witness is local to this call, never an actor/clock key.
    if (const auto issue = action_controls(); issue != skater_action::Reason::none) return issue;
    state = first_state.state;
    return skater_action::Reason::none;
}

} // namespace
} // namespace dingosdk

namespace dingosdk::skater_action {


bool enter_motion_writer(actor_control::IdleCall& call) noexcept {
    LastError error;
    return shared_protection().actions.motion_claim.enter_idle(call);
}

void tick(std::uintptr_t base, std::uintptr_t client, bool ready) noexcept {
    LastError error;
    auto& p = shared_protection();
    bool listener = p.actions.listener, contract = p.actions.world_contract;
    if (ready && p.ready.load(std::memory_order_acquire) && p.base == base) {
        if (!listener) {
            std::string detail;
            listener = multiplayer::install_entity_hooks(base, detail) &&
                multiplayer::add_entity_destroyed_listener(&action_destroyed) &&
                multiplayer::entity_destruction_hook_available(base);
        }
        if (!contract) {
            std::array<unsigned char, 32> bytes{};
            contract = memory::peek(base + action_addr::physics_world.rva, bytes) && bytes == action_addr::physics_world.bytes;
        }
    }
    Owner owner;
    AcquireSRWLockShared(&p.lock);
    owner = p.lease.owner;
    ReleaseSRWLockShared(&p.lock);
    ActionBinding binding; std::uint64_t epoch{}, after{};
    ready = ready && p.ready.load(std::memory_order_acquire) && listener && contract && p.base == base && owner.client == client &&
        action_capture(owner, binding, epoch);
    AcquireSRWLockExclusive(&p.lock);
    auto& a = p.actions;
    a.listener = listener; a.world_contract = contract;
    if (!ready || binding.owner != a.published.owner || binding.game_context != a.published.game_context ||
        binding.world != a.published.world || binding.world_state != a.published.world_state ||
        binding.lifetime_epoch != a.published.lifetime_epoch) {
        ++a.world_generation;
    }
    binding.world_generation = a.world_generation;
    a.published = binding; a.ready = ready; a.tick_at = GetTickCount64(); a.client_thread = GetCurrentThreadId();
    if (ready && (!multiplayer::entity_destruction_epoch(base, after) || after != epoch)) {
        a.ready = false;
    }
    ReleaseSRWLockExclusive(&p.lock);
}
} // namespace dingosdk::skater_action

namespace dingosdk::actor_control_native {
namespace {
Actor captured_actor(const ActionBinding& binding, actor_control::Ticket ticket,
    actor_control::Domain domain = actor_control::Domain::follow) noexcept {
    const auto& o = binding.owner;
    return {shared_protection().base, o.client, o.entity, o.player, o.handle, o.component, o.core, o.context,
        o.selector, o.causes, o.rig, binding.game_context, binding.world, binding.world_state,
        binding.world_generation, binding.lifetime_epoch, binding.actor_epoch, ticket, domain};
}
ActionBinding actor_binding(const Actor& actor) noexcept {
    return context_binding(actor);
}
bool owned_locked(std::uint64_t owner, std::uint64_t sequence, const Actor& actor) noexcept {
    const auto& a = shared_protection().actions;
    return owner && sequence && a.claim_owner == owner && a.claim_sequence == sequence &&
        a.claimed_actor == actor && actor.ticket &&
        actor.domain == actor_control::Domain::follow &&
        a.motion_claim.owns(owner, actor.ticket, actor.domain);
}


}


bool reserve_follow(std::uint64_t owner, std::uint64_t sequence, Admission admission,
    Actor& actor, Reason& reason) noexcept {
    LastError error; actor = {}; reason = Reason::none;
    if (!owner || !sequence) { reason = Reason::invalid_owner; return false; }
    if (!admission) { reason = Reason::unavailable; return false; }
    auto& p = shared_protection(); auto& a = p.actions;
    actor_control::Ticket ticket;
    // Reserve before provider inspection. A cooperating motion provider sees
    // the admission and cannot publish while this capture is in progress.
    if (!a.motion_claim.reserve(owner, actor_control::Domain::follow, ticket)) {
        reason = Reason::busy; return false;
    }
    ActionBinding expected;
    AcquireSRWLockShared(&p.lock);
    const auto ready = a.ready && GetCurrentThreadId() == a.client_thread;
    expected = a.published;
    ReleaseSRWLockShared(&p.lock);
    if (ready) a.watched_entity.store(expected.owner.entity, std::memory_order_release);
    ActionBinding live; skater_action::State state; std::uint64_t epoch{}, after{};
    reason = ready ? action_validate(expected, live, state, epoch, false) : Reason::unavailable;
    if (reason == Reason::none && !admission(state))
        reason = Reason::unsupported_state;
    // Equipment request bits belong to the game; this path neither inserts nor clears them.
    AcquireSRWLockExclusive(&p.lock);
    const auto now = GetTickCount64();
    if (reason == Reason::none && action_protection_locked(live.owner, now)) reason = Reason::protection_conflict;
    const bool published_matches = a.published == expected;
    if (reason == Reason::none && (!a.ready || !published_matches ||
        !multiplayer::entity_destruction_epoch(p.base, after) || after != epoch)) reason = Reason::actor_changed;
    bool accepted{};
    if (reason == Reason::none) {
        const auto captured = captured_actor(live, ticket, actor_control::Domain::follow);
        const auto current = a.motion_claim.snapshot();
        if (current.available && current.owner == owner && current.ticket == ticket &&
            current.domain == actor_control::Domain::follow && current.phase == actor_control::Phase::admitting) {
            a.claim_owner = owner; a.claim_sequence = sequence;
            a.claimed_actor = captured; actor = captured; accepted = true;
        } else reason = Reason::motion_owned;
    }
    if (!accepted) {
        (void)a.motion_claim.abandon(owner, ticket);
        if (!a.claim_owner) a.watched_entity.store(0, std::memory_order_release);
    }
    ReleaseSRWLockExclusive(&p.lock);
    return accepted;
}


namespace {
void clear_follow_locked(std::uint64_t owner, const Actor& actor) noexcept {
    auto& a = shared_protection().actions;
    if (a.claim_owner != owner || a.claimed_actor != actor) return;
    a.claimed_actor = {}; a.claim_owner = a.claim_sequence = 0;
    a.watched_entity.store(0, std::memory_order_release);
}
}
bool publish_follow(std::uint64_t owner, std::uint64_t sequence, const Actor& actor,
    Admission admission, Reason& reason) noexcept {
    LastError error; reason = Reason::unavailable;
    if (!admission || actor.domain != actor_control::Domain::follow) return false;
    Actor live; State state;
    if (!inspect(owner, sequence, actor, live, state, reason) || !admission(state)) {
        if (reason == Reason::none) reason = Reason::unsupported_state;
        return false;
    }
    auto& p = shared_protection(); auto& a = p.actions;
    if (!TryAcquireSRWLockExclusive(&p.lock)) { reason = Reason::unavailable; return false; }
    std::uint64_t epoch{};
    const auto current = a.motion_claim.snapshot();
    const bool ready = owned_locked(owner, sequence, actor) && a.ready &&
        GetCurrentThreadId() == a.client_thread && a.published == actor_binding(actor) &&
        current.available && current.owner == owner && current.ticket == actor.ticket &&
        current.domain == actor_control::Domain::follow && current.phase == actor_control::Phase::admitting &&
        multiplayer::entity_destruction_epoch(actor.base, epoch) && epoch == actor.lifetime_epoch;
    const bool published = ready && a.motion_claim.publish(owner, actor.ticket);
    ReleaseSRWLockExclusive(&p.lock);
    reason = published ? Reason::none : Reason::unavailable;
    return published;
}
bool abandon_follow(std::uint64_t owner, std::uint64_t sequence, const Actor& actor) noexcept {
    LastError error;
    if (actor.domain != actor_control::Domain::follow) return false;
    auto& p = shared_protection(); auto& a = p.actions;
    if (!TryAcquireSRWLockExclusive(&p.lock)) return false;
    const bool abandoned = owned_locked(owner, sequence, actor) && a.motion_claim.abandon(owner, actor.ticket);
    if (abandoned) clear_follow_locked(owner, actor);
    ReleaseSRWLockExclusive(&p.lock);
    return abandoned;
}
actor_control::Snapshot follow_snapshot(std::uint64_t owner, std::uint64_t sequence,
    const Actor& actor) noexcept {
    LastError error; auto& p = shared_protection();
    if (actor.domain != actor_control::Domain::follow || !TryAcquireSRWLockShared(&p.lock)) return {};
    const auto out = owned_locked(owner, sequence, actor) ? p.actions.motion_claim.snapshot() : actor_control::Snapshot{};
    ReleaseSRWLockShared(&p.lock);
    return out;
}
bool revoke_follow(std::uint64_t owner, std::uint64_t sequence, const Actor& actor) noexcept {
    LastError error; auto& p = shared_protection();
    if (actor.domain != actor_control::Domain::follow || !TryAcquireSRWLockShared(&p.lock)) return false;
    constexpr auto required = actor_control::Barrier::body_parked;
    const bool revoked = owned_locked(owner, sequence, actor) &&
        p.actions.motion_claim.revoke(owner, actor.ticket, required);
    ReleaseSRWLockShared(&p.lock);
    return revoked;
}

bool retire_follow(std::uint64_t owner, std::uint64_t sequence, const Actor& actor,
    const owned_bodies::RetirementBasis& basis, const owned_bodies::RetainedParkReceipt& receipt) noexcept {
    LastError error;
    if (actor.domain != actor_control::Domain::follow ||
        basis.native_world() != actor.world || basis.native_state() != actor.world_state ||
        !owned_bodies::matches_retained_park(owner, basis, receipt)) return false;
    Actor live; State state; Reason reason;
    if (!inspect(owner, sequence, actor, live, state, reason, true) || live != actor) return false;
    auto& p = shared_protection(); auto& a = p.actions;
    if (!TryAcquireSRWLockExclusive(&p.lock)) return false;
    const auto claim = a.motion_claim.snapshot();
    std::uint64_t epoch{};
    const bool exact = owned_locked(owner, sequence, actor) && p.base == actor.base &&
        a.world_generation == actor.world_generation &&
        a.watched_entity.load(std::memory_order_acquire) == actor.entity &&
        a.actor_destruction.load(std::memory_order_acquire) == actor.actor_epoch &&
        multiplayer::entity_destruction_epoch(actor.base, epoch) && epoch == actor.lifetime_epoch &&
        claim.available && claim.owner == owner && claim.ticket == actor.ticket &&
        claim.domain == actor_control::Domain::follow && claim.phase == actor_control::Phase::revoking &&
        claim.required == actor_control::Barrier::body_parked && claim.in_flight == 0;
    const bool retired = exact && a.motion_claim.satisfy(owner, actor.ticket, actor_control::Barrier::body_parked) &&
        a.motion_claim.retire(owner, actor.ticket);
    if (retired) {
        clear_follow_locked(owner, actor);
    }
    ReleaseSRWLockExclusive(&p.lock);
    return retired;
}
bool retire_follow_parked_sdk(std::uint64_t owner, std::uint64_t sequence, const Actor& actor,
    const owned_bodies::RetirementBasis& basis, const owned_bodies::RetainedParkReceipt& receipt) noexcept {
    LastError error;
    if (actor.domain != actor_control::Domain::follow ||
        basis.native_world() != actor.world || basis.native_state() != actor.world_state ||
        !owned_bodies::matches_retained_park(owner, basis, receipt)) return false;
    auto& p = shared_protection(); auto& a = p.actions;
    if (!TryAcquireSRWLockExclusive(&p.lock)) return false;
    const auto claim = a.motion_claim.snapshot();
    const bool exact = owned_locked(owner, sequence, actor) && p.base == actor.base &&
        claim.available && claim.owner == owner && claim.ticket == actor.ticket &&
        claim.domain == actor_control::Domain::follow && claim.phase == actor_control::Phase::revoking &&
        claim.required == actor_control::Barrier::body_parked && claim.in_flight == 0;
    const bool retired = exact && a.motion_claim.satisfy(owner, actor.ticket, actor_control::Barrier::body_parked) &&
        a.motion_claim.retire(owner, actor.ticket);
    if (retired) {
        clear_follow_locked(owner, actor);
    }
    ReleaseSRWLockExclusive(&p.lock);
    return retired;
}

bool inspect(std::uint64_t owner, std::uint64_t sequence, const Actor& expected,
    Actor& actor, State& state, Reason& reason, bool cleanup) noexcept {
    LastError error; actor = {}; state = {}; reason = Reason::none;
    auto& p = shared_protection(); auto& a = p.actions;
    if (!TryAcquireSRWLockShared(&p.lock)) {
        reason = Reason::unavailable; return false;
    }
    const bool owned = owned_locked(owner, sequence, expected);
    const auto generation = a.world_generation;
    ReleaseSRWLockShared(&p.lock);
    if (!owned) {
        reason = Reason::motion_owned; return false;
    }
    const auto binding = actor_binding(expected);
    ActionBinding first, second; skater_action::State observed; std::uint64_t epoch{}, after{};
    if (!cleanup) {
        reason = action_validate(binding, first, observed, epoch, true);
        if (reason != Reason::none) return false;
    } else {
        // Cancellation, an open menu, lost focus or a new protection lease
        // cannot cancel the service's outstanding cleanup obligation. The
        // exact actor and world still have to survive both fresh captures.
        if (!action_capture(binding.owner, first, epoch)) {
            reason = Reason::actor_changed; return false;
        }
        first.world_generation = generation;
        if (first != binding || generation != expected.world_generation) {
            reason = Reason::native_lifetime_changed; return false;
        }
        const auto before = action_state(first.owner);
        if (!action_capture(binding.owner, second, after)) {
            reason = Reason::actor_changed; return false;
        }
        second.world_generation = generation;
        if (first != second || epoch != after || action_state(second.owner) != before) {
            reason = Reason::context_changed; return false;
        }
        observed = before.state;
    }
    if (!TryAcquireSRWLockShared(&p.lock)) {
        reason = Reason::unavailable; return false;
    }
    const bool unchanged = owned_locked(owner, sequence, expected) &&
        a.world_generation == generation &&
        multiplayer::entity_destruction_epoch(p.base, after) && after == epoch;
    ReleaseSRWLockShared(&p.lock);
    if (!unchanged) {
        reason = Reason::native_lifetime_changed; return false;
    }
    actor = captured_actor(first, expected.ticket, expected.domain);
    if (actor != expected) {
        actor = {}; reason = Reason::actor_changed; return false;
    }
    state = observed;
    return true;
}

bool enter(std::uint64_t owner, std::uint64_t sequence,
    const Actor& actor, actor_control::Call& call) noexcept {

    auto& p = shared_protection();
    if (!TryAcquireSRWLockShared(&p.lock)) {
        return false;
    }
    const bool owned = owned_locked(owner, sequence, actor);
    const bool entered = owned && p.actions.motion_claim.enter(owner, actor.ticket, call);
    ReleaseSRWLockShared(&p.lock);
    return entered;
}

} // namespace dingosdk::actor_control_native
