#pragma once
#include "Engine/Game/Input/game_input_pulse.h"
#include "Engine/Game/Input/input_pulse.h"
#include "Extension/Input/input_publication.h"
#include "Engine/Game/Skater/actor_control_policy.h"
#include <Windows.h>
#include <Xinput.h>

namespace dingosdk::native_input_pulse {
bool request(std::uint64_t owner, std::uint32_t user, std::uint16_t button,
    game_input_pulse::Handle& handle, game_input_pulse::Reason& reason) noexcept;
bool read(std::uint64_t owner, game_input_pulse::Handle handle, game_input_pulse::Receipt& receipt) noexcept;
bool cancel(std::uint64_t owner, game_input_pulse::Handle handle) noexcept;
bool acknowledge(std::uint64_t owner, game_input_pulse::Handle handle) noexcept;
void release_all(std::uint64_t owner) noexcept;
void tick(std::uintptr_t base, std::uintptr_t client, bool ready) noexcept;

// Leases and captures are native_input_source's (Extension/Input). The pulse runs
// under that service's publication gate, and the two exclude each other there.

// One stack cookie per outer wrapper invocation. The actor Call drains before
// a later client-phase claim retirement; it is not an input-consumption receipt.
struct Poll {
    ~Poll();
    std::uint64_t sequence{};
    input_pulse::Ticket ticket{};
    actor_control::Call call;
    actor_observation::Trace enter_observation;
    game_input_pulse::ActorObservation staged_actor;
    std::uint64_t staged_serial{}, staged_clock_ms{};
    double staged_seconds{};
    bool staged_actor_current{}, staged_clock_known{}, prepared{};
};
void begin(bool outer, std::uint32_t user, Poll& poll) noexcept;
// Actor/protection locks are taken only here, outside PublicationScope.
void prepare_finish(Poll& poll) noexcept;
DWORD finish_staged(Poll& poll, const native_input_source::PublicationScope& scope, bool outer, std::uint32_t user,
    DWORD original_result, std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, const XINPUT_STATE& candidate, std::uint64_t staged_revision,
    XINPUT_STATE* output, bool interference_clear, bool original_output_known) noexcept;
void finish(Poll& poll, bool outer, std::uint32_t user, DWORD original_result,
    std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, XINPUT_STATE* output, bool interference_clear) noexcept;
// Existing opted-in private helpers operate on the live buffer before this
// competitor adapter. It preserves their pad and never confirms a pulse
// neutral release from another owner's report.
void finish_private(Poll& poll, bool outer, std::uint32_t user, DWORD original_result,
    std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, XINPUT_STATE* output, bool original_output_known) noexcept;
}
