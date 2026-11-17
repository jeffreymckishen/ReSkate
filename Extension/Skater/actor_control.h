#pragma once
#include "Engine/Game/Skater/actor_control_policy.h"
#include "Engine/Game/Skater/native_action_policy.h"
#include "Engine/Game/Skater/actor_context.h"
#include <cstdint>


namespace dingosdk::owned_bodies { class RetirementBasis; class RetainedParkReceipt; }
namespace dingosdk::actor_control_native {
using State = skater_action::State;
using Reason = skater_action::Reason;

using Continuity = actor_context::Continuity;

// Internal native identity only. Plugins never receive these addresses. The
// shared owner service repeats the complete local chain at each use edge.
struct Actor {
    std::uintptr_t base{}, client{}, entity{}, player{}, player_handle{}, component{}, core{}, context{},
        selector{}, causes{}, rig{}, game_context{}, world{}, world_state{};
    std::uint64_t world_generation{}, lifetime_epoch{}, actor_epoch{};
    actor_control::Ticket ticket{};
    Continuity continuity{Continuity::native_lifetime};
    actor_control::Domain domain{actor_control::Domain::follow};
    bool operator==(const Actor&) const = default;
};

// A trusted native service supplies its eligibility predicate. A null predicate
// is refused, and the predicate runs outside the shared publication lock.
using Admission = bool (*)(const State&) noexcept;
bool inspect(std::uint64_t owner, std::uint64_t sequence, const Actor& expected,
    Actor& actor, State& state, Reason& reason, bool cleanup = false) noexcept;
bool enter(std::uint64_t owner, std::uint64_t sequence,
    const Actor& actor, actor_control::Call& call) noexcept;
// Follow admission uses this SAME process arbiter and native owner storage.
// Reserve is deliberately unpublished: a service must join its independently
// qualified body world/state before publishing. Only the follow path uses this adapter.
bool reserve_follow(std::uint64_t owner, std::uint64_t sequence, Admission admission,
    Actor& actor, Reason& reason) noexcept;
bool publish_follow(std::uint64_t owner, std::uint64_t sequence, const Actor& actor,
    Admission admission, Reason& reason) noexcept;
bool abandon_follow(std::uint64_t owner, std::uint64_t sequence, const Actor& actor) noexcept;
actor_control::Snapshot follow_snapshot(std::uint64_t owner, std::uint64_t sequence,
    const Actor& actor) noexcept;
// This synchronous value-copy FOLLOW owns no retained native body pointer.
// Revoke still prevents new Calls; exact drain and positive park are required.
bool revoke_follow(std::uint64_t owner, std::uint64_t sequence, const Actor& actor) noexcept;
// Trusted cleanup bridge only. Existing opaque World history must match before
// the exact stopped/drained claim is retired. No caller-supplied proof boolean
// or native pose-history/consumer-retirement claim is accepted or produced.
bool retire_follow(std::uint64_t owner, std::uint64_t sequence, const Actor& actor,
    const owned_bodies::RetirementBasis&, const owned_bodies::RetainedParkReceipt&) noexcept;
// Explicit body-authority cleanup only. The retaining Service has stopped and
// joined its exact final normal return; World already issued a matching park
// history. This only retires the exact SDK claim, with no actor native reads.
bool retire_follow_parked_sdk(std::uint64_t owner, std::uint64_t sequence, const Actor& actor,
    const owned_bodies::RetirementBasis&, const owned_bodies::RetainedParkReceipt&) noexcept;

} // namespace dingosdk::actor_control_native
