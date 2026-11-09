// Included after the in-memory transport and real Session implementation. These
// are actual lifecycle/receiver/publication calls, with no native actor reads.
std::uint64_t physics_teardown_revision{};
unsigned physics_teardown_observed{};
void physics_teardown_observation() {
    LocalPhysicsSession current;
    check(try_local_physics_session(current) && !current.ready && current.revision > physics_teardown_revision,
        "Session invalidation must precede even its first external teardown leaf");
    ++physics_teardown_observed;
}
LocalPhysicsSession physics_snapshot() {
    LocalPhysicsSession out;
    check(observe_local_physics_session(out), "a fresh uncontended trusted publication must be readable");
    return out;
}
void local_physics_session_checks() {
    namespace qualification = owned_body_session;
    simulated_level_transition_ready = false;
    const auto bootstrap = physics_snapshot();
    check(qualification::qualified(bootstrap, false) && !bootstrap.active && !bootstrap.context,
        "before Session initialization only the known offline bootstrap may qualify");
    // A busy callback read must return before the writer releases its lock.
    std::atomic<bool> returned{}, accepted{}, empty{};
    AcquireSRWLockExclusive(&local_physics_lock);
    std::thread reader([&] {
        LocalPhysicsSession out{true, true, true, 99, 99, 99, 99, 99};
        accepted = try_local_physics_session(out);
        empty = out == LocalPhysicsSession{};
        returned.store(true, std::memory_order_release);
    });
    const auto deadline = GetTickCount64() + 1000;
    while (!returned.load(std::memory_order_acquire) && GetTickCount64() < deadline) std::this_thread::yield();
    const bool nonblocking = returned.load(std::memory_order_acquire);
    ReleaseSRWLockExclusive(&local_physics_lock);
    reader.join();
    check(nonblocking && !accepted && empty, "a contended callback cannot block, allocate Session or retain the caller's old output");

    auto& own = session();
    const std::string map = "Levels/Root/Root|Levels/Beach/Beach";
    NativeFrame local; local.ready = true; local.context = 0x10000; local.parent = 0x20000;
    own.gameplay_ready = true; own.available_map = map;
    command("host", "code 8", {});
    check(own.mode == Mode::host && own.epoch, "the actual host command establishes its own incarnation");
    check(observe_local_world(own, local, map, now_us()), "constructed local identity joins the actual Session world");
    publish_local_physics_session(own, &local);
    const auto unobserved = physics_snapshot();
    check(unobserved.active && !unobserved.ready && unobserved.epoch == own.epoch && unobserved.world == own.world &&
        unobserved.map == own.map && unobserved.context == local.context,
        "all current host/native facts cannot admit multiplayer physics without the actual transition observer");
    simulated_level_transition_ready = true;
    publish_local_physics_session(own, &local);
    const auto bound = physics_snapshot();
    check(qualification::qualified(bound, true) && !qualification::qualified(bound, false) &&
        bound.epoch == own.epoch && bound.world == own.world && bound.map == own.map && bound.context == local.context,
        "active qualification uses real Session identity and current captured native context");
    publish_local_physics_session(own, &local);
    check(physics_snapshot() == bound, "ordinary repeated client publication must not revoke every live body");
    simulated_level_transition_ready = false;
    publish_local_physics_session(own, &local);
    const auto observer_lost = physics_snapshot();
    check(!observer_lost.ready && observer_lost.revision > bound.revision,
        "losing the transition observer revokes an otherwise unchanged active qualification");
    simulated_level_transition_ready = true;
    publish_local_physics_session(own, &local);
    const auto observer_restored = physics_snapshot();
    check(qualification::qualified(observer_restored, true) && observer_restored.revision > observer_lost.revision &&
        !qualification::same(bound, observer_restored, true),
        "restoring the observer requires new admission and cannot revive the old physics revision");
    publish_local_physics_session(own);
    check(!physics_snapshot().ready, "an active session without a current local sample grants nothing");
    publish_local_physics_session(own, &local);
    const auto before_reload = physics_snapshot();
    check(begin_local_reload(), "the actual same-world local reload begins");
    const auto begun = physics_snapshot();
    check(!begun.ready && own.epoch == before_reload.epoch && own.world == before_reload.world &&
        begun.native_revision > before_reload.native_revision,
        "accepted reload advances the native fence before any native mutation or later observation");
    cancel_local_reload();
    publish_local_physics_session(own, &local);
    const auto cancelled = physics_snapshot();
    check(qualification::qualified(cancelled, true) && !qualification::same(before_reload, cancelled, true) &&
        cancelled.context == before_reload.context && cancelled.native_revision == begun.native_revision &&
        cancelled.native_revision > before_reload.native_revision,
        "cancellation retains native-loss uncertainty even when the ready context is unchanged");
    // Model an accepted complete native unload/reload between observations:
    // no missing-ready frame is supplied, and every observed address returns.
    const auto before_aba = cancelled;
    const auto parent_before_aba = local.parent;
    check(begin_local_reload(), "an accepted complete reload ABA begins through the actual entry point");
    const auto begun_aba = physics_snapshot();
    check(!begun_aba.ready && begun_aba.native_revision > before_aba.native_revision,
        "the pre-mutation fence exists before an otherwise invisible native reload can finish");
    check(observe_local_world(own, local, map, own.travel_started + 20000001),
        "the actual reload observer completes through its equal-ready fallback without seeing an intermediate world");
    publish_local_physics_session(own, &local);
    const auto after_aba = physics_snapshot();
    check(after_aba.ready && after_aba.epoch == before_aba.epoch && after_aba.world == before_aba.world &&
        after_aba.map == before_aba.map && after_aba.context == before_aba.context && local.parent == parent_before_aba &&
        after_aba.native_revision == begun_aba.native_revision && after_aba.native_revision > before_aba.native_revision &&
        !qualification::same(before_aba, after_aba, true),
        "actual begin/end cannot restore old native qualification after a fully equal ready/address ABA");
    check(begin_local_reload(), "a later local reload remains available");
    const auto observed_reload_begun = physics_snapshot();
    local.ready = false;
    check(observe_local_world(own, local, map, now_us()) && own.local_reload_started &&
        physics_snapshot().native_revision > observed_reload_begun.native_revision,
        "actual missing-native readiness starts the reload and advances the independent native fence");
    local.ready = true;
    local.context += 0x10000;
    check(observe_local_world(own, local, map, now_us()), "the real reload observer accepts the returning local world");
    publish_local_physics_session(own, &local);
    check(physics_snapshot().ready && physics_snapshot().context == local.context &&
        physics_snapshot().native_revision > observed_reload_begun.native_revision &&
        !qualification::same(after_aba, physics_snapshot(), true), "reload completion cannot erase native-loss evidence");
    const auto before_parent = physics_snapshot();
    check(begin_local_reload(), "a same-context parent replacement begins through the actual reload path");
    local.parent += 0x10000;
    check(observe_local_world(own, local, map, now_us()), "a ready native parent replacement completes its reload observation");
    publish_local_physics_session(own, &local);
    check(physics_snapshot().ready && physics_snapshot().context == before_parent.context &&
        physics_snapshot().native_revision > before_parent.native_revision &&
        !qualification::same(before_parent, physics_snapshot(), true),
        "same-context native parent replacement cannot hide inside a ready reload completion");

    // Each missing readiness fact is read from actual Session/NativeFrame state.
    auto rejects = [&](bool& fact, bool bad, const char* why) {
        const bool old = fact; fact = bad;
        publish_local_physics_session(own, &local);
        check(!physics_snapshot().ready, why);
        fact = old; publish_local_physics_session(own, &local);
        check(physics_snapshot().ready, "the restored host facts admit only a new incarnation");
    };
    rejects(own.gameplay_ready, false, "client loading/not-ready is not active clearance");
    rejects(own.host_world_ready, false, "host loading is not active clearance");
    rejects(own.travelling, true, "travel is not active clearance");
    rejects(own.awaiting_map, true, "map admission in progress is not active clearance");
    rejects(local.ready, false, "unknown local actor is not active clearance");
    local.context += 0x10000;
    publish_local_physics_session(own, &local);
    check(!physics_snapshot().ready, "a captured context different from Session cannot be borrowed");
    local.context = own.context;
    publish_local_physics_session(own, &local);
    const auto before_world = physics_snapshot();
    physics_teardown_revision = before_world.revision;
    local_physics_teardown_probe = &physics_teardown_observation;
    begin_host_world(own, map, now_us());
    local_physics_teardown_probe = nullptr;
    check(physics_teardown_observed && !physics_snapshot().ready && own.world > before_world.world &&
        physics_snapshot().native_revision > before_world.native_revision,
        "same-map host travel invalidates before clear_world teardown and advances the real world generation");
    check(observe_local_world(own, local, map, now_us()), "host returns to its current native context");
    publish_local_physics_session(own, &local);
    const auto before_stop = physics_snapshot();
    physics_teardown_revision = before_stop.revision;
    local_physics_teardown_probe = &physics_teardown_observation;
    stop(own, "Local physics stop test");
    local_physics_teardown_probe = nullptr;
    check(!physics_snapshot().ready && own.epoch == before_stop.epoch &&
        physics_snapshot().native_revision == before_stop.native_revision,
        "stop revokes before teardown even though the stored Session epoch survives it");
    publish_local_physics_session(own);
    const auto offline = physics_snapshot();
    check(qualification::qualified(offline, false) && !qualification::same(bootstrap, offline, false),
        "host then stop cannot restore a body's old offline qualification");
    simulated_level_transition_ready = false;
    publish_local_physics_session(own);
    check(physics_snapshot() == offline && qualification::qualified(physics_snapshot(), false),
        "the optional transition observer does not change legacy offline qualification");
    simulated_level_transition_ready = true;
    check(begin_local_reload() && !physics_snapshot().ready, "an offline reload also invalidates before its allowed native load");
    const auto offline_begun = physics_snapshot();
    check(offline_begun.native_revision > offline.native_revision,
        "accepted offline reload pre-invalidates native qualification without waiting for a missing-ready sample");
    publish_local_physics_session(own);
    check(!qualification::same(offline, physics_snapshot(), false) &&
        physics_snapshot().native_revision == offline_begun.native_revision &&
        physics_snapshot().native_revision > offline.native_revision,
        "offline ready recovery cannot erase the accepted reload's native-loss uncertainty");
    const auto before_browser = physics_snapshot();

    own.lobbies = SteamLobbies(std::make_unique<JoinLobby>());
    command("join-friend-lobby", "9001", {});
    check(own.mode == Mode::off && own.lobbies.status().joining && !physics_snapshot().ready,
        "the actual asynchronous browser join revokes while Session mode is still off");
    own.lobbies.stop();
    publish_local_physics_session(own);
    check(qualification::qualified(physics_snapshot(), false) && !qualification::same(before_browser, physics_snapshot(), false) &&
        physics_snapshot().native_revision == before_browser.native_revision,
        "an aborted browser join cannot hide an offline-joining-offline cycle");

    // Both authenticated same-world packets are accepted in one real receiver
    // pump; an end-of-tick equality comparison by itself would miss this cycle.
    {
        TravelSimulation trial(2);
        auto& host = *trial.sim.nodes[0]; auto& guest = *trial.sim.nodes[1];
        guest.gameplay_ready = true; guest.available_map = trial.beach;
        guest.join_map_authorized = true;
        auto current = trial.sim.local; current.context = 0x40000;
        guest.context = current.context;
        publish_local_physics_session(guest, &current);
        const auto before_packets = physics_snapshot();
        check(qualification::qualified(before_packets, true), "admitted guest snapshot requires actual handshake and transport");
        host.host_world_ready = false; send_world_state(host, trial.sim.now + 1);
        host.host_world_ready = true; send_world_state(host, trial.sim.now + 2);
        networking(guest, current, trial.sim.now + 3);
        check(guest.host_world_ready && !physics_snapshot().ready,
            "same-world unready/ready packet batch revokes before the final equal readiness is republished");
        publish_local_physics_session(guest, &current);
        const auto after_packets = physics_snapshot();
        check(after_packets.ready && after_packets.epoch == before_packets.epoch && after_packets.world == before_packets.world &&
            after_packets.map == before_packets.map && after_packets.context == before_packets.context &&
            after_packets.native_revision == before_packets.native_revision &&
            !qualification::same(before_packets, after_packets, true),
            "accepted packet ABA revokes motion without pretending a local native reload occurred");
        const auto sampled = local_physics_sampled_ms;
        AcquireSRWLockExclusive(&local_physics_lock);
        local_physics_sampled_ms = GetTickCount64() - local_physics_maximum_age_ms;
        ReleaseSRWLockExclusive(&local_physics_lock);
        LocalPhysicsSession stale{true, true, true, 99, 99, 99, 99, 99};
        check(!try_local_physics_session(stale) && stale == LocalPhysicsSession{}, "stale active publication clears output rather than lending old readiness");
        AcquireSRWLockExclusive(&local_physics_lock);
        local_physics_sampled_ms = sampled;
        ReleaseSRWLockExclusive(&local_physics_lock);
    }
    stop(own, "Local physics qualification checks complete");
    publish_local_physics_session(own);
    std::cout << "Local physics Session: real lifecycle, packet ABA, native-context join and nonblocking publication passed.\n";
}
