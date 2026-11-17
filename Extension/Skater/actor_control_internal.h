#pragma once
#include "actor_control.h"
#include "no_bail.h"
#include <Windows.h>
#include <array>
#include <atomic>
#include <cstdint>

namespace dingosdk::actor_control_internal {
using RecordCause = void (*)(std::uintptr_t, std::int32_t, float);
using ChooseState = std::uint32_t (*)(std::uintptr_t, std::uint32_t);
using SkeletonResponse = void (*)(std::uintptr_t, float, bool);
using PublishAnimation = void (*)(std::uintptr_t);
using ResetCauses = void (*)(std::uintptr_t);
struct LastError {
    DWORD value = GetLastError();
    ~LastError() { SetLastError(value); }
};
struct Owner {
    std::uintptr_t client{}, entity{}, player{}, handle{}, component{}, core{}, context{}, selector{}, causes{}, rig{};
    bool operator==(const Owner&) const = default;
};
struct Lease {
    Owner owner;
    std::uint64_t manual_until{}, flight_until{};
    bool active(std::uint64_t now) const noexcept { return now < manual_until || now < flight_until; }
};
struct BoardLock { Owner owner; std::uint64_t until{}; };
struct ActionBinding {
    Owner owner;
    std::uintptr_t game_context{}, world{}, world_state{};
    std::uint64_t world_generation{}, lifetime_epoch{}, actor_epoch{};
    bool operator==(const ActionBinding&) const = default;
};
struct Actions {
    ActionBinding published;
    std::uint64_t tick_at{}, world_generation{};
    DWORD client_thread{};
    bool ready{}, world_contract{}, listener{};
    actor_control::Arbiter motion_claim;
    actor_control_native::Actor claimed_actor;
    std::uint64_t claim_owner{}, claim_sequence{};
    std::atomic<std::uintptr_t> watched_entity{};
    std::atomic<std::uint64_t> actor_destruction{};
};
struct Protection {
    std::uintptr_t base{};
    bool mount_test{};
    BoardLock board;
    bool board_rearm{};
    RecordCause cause_original{};
    ChooseState choose_original{};
    SkeletonResponse skeleton_original{};
    PublishAnimation publish_original{};
    ResetCauses reset_causes{};
    std::atomic<bool> ready{};
    SRWLOCK lock = SRWLOCK_INIT;
    Lease lease;
    Actions actions;
    std::array<std::atomic<NoBailStepObserver>, no_bail_step_listener_slots> listeners{};
};
Protection& shared_protection() noexcept;
std::uintptr_t actor_pointer(std::uintptr_t object, std::uintptr_t offset = 0) noexcept;
bool resolve_actor(std::uintptr_t client, std::uintptr_t entity, Owner& owner) noexcept;
bool dark_pop_active(std::uint64_t now) noexcept;
} // namespace dingosdk::actor_control_internal
