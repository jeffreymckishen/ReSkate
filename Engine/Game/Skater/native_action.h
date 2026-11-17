#pragma once
#include <cstdint>

namespace dingosdk::skater_action {
enum class Reason : std::uint8_t {
    none, invalid_owner, invalid_kind, unavailable, busy, receipt_capacity, context_changed,
    focus_changed, teleporting, motion_owned, actor_changed, actor_destroyed, world_changed,
    unsupported_state, protection_conflict, request_bits_conflict, request_write_failed,
    request_restore_failed, native_refused, selector_overridden, cancelled, expired, owner_released,
    native_lifetime_changed
};
constexpr const char* reason_name(Reason reason) noexcept {
    switch (reason) {
    case Reason::none: return "none";
    case Reason::invalid_owner: return "invalid_owner";
    case Reason::invalid_kind: return "invalid_kind";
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
    case Reason::request_bits_conflict: return "request_bits_conflict";
    case Reason::request_write_failed: return "request_write_failed";
    case Reason::request_restore_failed: return "request_restore_failed";
    case Reason::native_refused: return "native_refused";
    case Reason::selector_overridden: return "selector_overridden";
    case Reason::cancelled: return "cancelled";
    case Reason::expired: return "expired";
    case Reason::owner_released: return "owner_released";
    case Reason::native_lifetime_changed: return "native_lifetime_changed";
    }
    return "invalid";
}
} // namespace dingosdk::skater_action
