#pragma once
#include "Engine/Game/World/owned_body_session.h"

namespace dingosdk::multiplayer {
using LocalPhysicsSession = owned_body_session::Snapshot;
// Both copy a fixed runtime publication with a Try lock, without constructing
// Session or acquiring its mutex. False leaves out empty (busy, stale, unknown
// or exhausted); a known unready snapshot is copied but grants no admission.
// The client tick publishes actual Session/NativeFrame facts before admission
// can become multiplayer-ready. Lifecycle operations invalidate before mutation.
bool observe_local_physics_session(LocalPhysicsSession& out) noexcept;
bool try_local_physics_session(LocalPhysicsSession& out) noexcept;
// Trusted native load/transition paths call this before they may replace the
// local world. It uses fixed publication storage, even before Session exists.
// Cancellation cannot prove no unload began and therefore cannot undo it.
void note_local_physics_world_loss() noexcept;
} // namespace dingosdk::multiplayer
