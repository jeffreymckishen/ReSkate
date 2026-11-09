#pragma once
#include <cstdint>
#include <limits>

// Trusted runtime qualification for local owned physics. These copied facts are
// not a plugin credential and never replace native actor/world/allocation checks.
namespace dingosdk::owned_body_session {
struct Snapshot {
    bool known{}, active{}, ready{};
    std::uint64_t revision{}, epoch{}, world{}, map{};
    std::uintptr_t context{};
    // Session-only revocation can still permit a separately proved neutral
    // park. Accepted reloads and observed native-world loss advance this fence.
    std::uint64_t native_revision{1};
    bool operator==(const Snapshot&) const = default;
};
constexpr bool qualified(const Snapshot& value, bool allow_multiplayer) noexcept {
    if (!value.known || !value.ready || !value.revision || !value.native_revision) return false;
    if (value.active)
        return allow_multiplayer && value.epoch && value.world && value.map && value.context;
    return !value.epoch && !value.world && !value.map && !value.context;
}
constexpr bool same(const Snapshot& expected, const Snapshot& current, bool allow_multiplayer) noexcept {
    return qualified(expected, allow_multiplayer) && qualified(current, allow_multiplayer) && expected == current;
}

// The publisher owns synchronization. Explicit invalidation must precede a
// lifecycle mutation: an end-of-tick comparison cannot see a complete A-B-A.
struct Ledger {
    // Before Session is first initialized it is necessarily off. Native client
    // readiness remains independently required by the owned-body service.
    Snapshot current{true, false, true, 1, 0, 0, 0, 0};
    bool exhausted{};
    constexpr bool advance() noexcept {
        if (exhausted || current.revision == std::numeric_limits<std::uint64_t>::max()) {
            exhausted = true;
            current = {};
            return false;
        }
        ++current.revision;
        return true;
    }
    constexpr void invalidate() noexcept {
        if (advance()) current.ready = false;
    }
    constexpr void invalidate_world() noexcept {
        if (exhausted) return;
        if (current.native_revision == std::numeric_limits<std::uint64_t>::max()) {
            exhausted = true;
            current = {};
            return;
        }
        ++current.native_revision;
        invalidate();
    }
    constexpr void publish(Snapshot facts) noexcept {
        if (exhausted) return;
        facts.revision = current.revision;
        facts.native_revision = current.native_revision;
        if (facts == current) return;
        if (!advance()) return;
        facts.revision = current.revision;
        current = facts;
    }
};
} // namespace dingosdk::owned_body_session
