#pragma once
#include <cstdint>

namespace dingosdk::skater_action {
enum class Reason : std::uint8_t {
    none, invalid_owner, unavailable, busy, receipt_capacity, context_changed,
    focus_changed, teleporting, motion_owned, actor_changed, actor_destroyed, world_changed,
    unsupported_state, protection_conflict, cancelled, expired, owner_released,
    native_lifetime_changed
};
constexpr const char* reason_name(Reason reason) noexcept {
    switch (reason) {
    case Reason::none: return "none";
    case Reason::invalid_owner: return "invalid_owner";
    case Reason::unavailable: return "unavailable";
    case Reason::busy: return "busy";
    case Reason::receipt_capacity: return "receipt_capacity";
    case Reason::context_changed: return "context_changed";
    case Reason::focus_changed: return "focus_changed";
    case Reason::teleporting: return "teleporting";
    case Reason::motion_owned: return "motion_owned";
    case Reason::actor_changed: return "actor_changed";
    case Reason::actor_destroyed: return "actor_destroyed";
    case Reason::world_changed: return "world_changed";
    case Reason::unsupported_state: return "unsupported_state";
    case Reason::protection_conflict: return "protection_conflict";
    case Reason::cancelled: return "cancelled";
    case Reason::expired: return "expired";
    case Reason::owner_released: return "owner_released";
    case Reason::native_lifetime_changed: return "native_lifetime_changed";
    }
    return "invalid";
}
} // namespace dingosdk::skater_action
