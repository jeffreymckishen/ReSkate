#pragma once
#include "Engine/Game/Input/game_input_pulse.h"
#include "Engine/Game/Input/input_pulse.h"
#include "Engine/Game/Skater/actor_control_policy.h"
#include <Windows.h>
#include <Xinput.h>

namespace dingosdk::native_input_pulse {
bool request(std::uint64_t owner, std::uint32_t user, std::uint16_t button,
    game_input_pulse::Handle&, game_input_pulse::Reason&) noexcept;
bool read(std::uint64_t owner, game_input_pulse::Handle, game_input_pulse::Receipt&) noexcept;
bool cancel(std::uint64_t owner, game_input_pulse::Handle) noexcept;
bool acknowledge(std::uint64_t owner, game_input_pulse::Handle) noexcept;
void release_all(std::uint64_t owner) noexcept;
void tick(std::uintptr_t base, std::uintptr_t client, bool ready) noexcept;

// The native call survives the original wrapper but drains before client-phase
// claim retirement. Neither a call nor an output write proves game consumption.
struct Poll {
    Poll() noexcept = default;
    Poll(const Poll&) = delete;
    Poll& operator=(const Poll&) = delete;
    std::uint64_t sequence{}, observation{}, started_ms{}, begin_revision{};
    std::uint32_t user{4};
    input_pulse::Ticket ticket{};
    actor_control::Call call;
    actor_observation::Trace enter_observation;
    game_input_pulse::ActorObservation staged_actor;
    std::uint64_t staged_serial{}, staged_clock_ms{};
    double staged_seconds{};
    bool staged_actor_current{}, staged_clock_known{}, prepared{};
};
void begin(bool outer, std::uint32_t user, Poll&) noexcept;
// Native inspection and environment leaves run outside the publication gate.
void prepare_finish(Poll&) noexcept;
void finish(Poll&, bool outer, std::uint32_t user, DWORD original_result,
    std::uint64_t original_ms, DWORD raw_packet, const XINPUT_GAMEPAD& raw,
    DWORD returned_result, XINPUT_STATE* output, bool interference_clear,
    std::uint64_t staged_revision, bool original_output_known) noexcept;
}
