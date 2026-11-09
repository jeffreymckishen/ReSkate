// Actual owned_bodies.cpp over the existing native-array/setter fixture.
// Session facts are constructed here; the multiplayer mesh tests separately
// exercise publication from the real Session lifecycle. No retail code runs.
using SessionSnapshot = owned_body_session::Snapshot;
void publish_body_session(SessionSnapshot value) {
    AcquireSRWLockExclusive(&test_facts::session_lock);
    test_facts::local_session = value;
    ReleaseSRWLockExclusive(&test_facts::session_lock);
}
SessionSnapshot stable_body_session(const Fixture& f) {
    return {true, true, true, 7, 101, 3, 809, f.context};
}
void bind_constructed_session(ReuseFixture& f) {
    const auto session = stable_body_session(f);
    publish_body_session(session);
    service.session = session;
    f.slot().session = session;
    f.slot().allow_multiplayer = true;
    f.step();
}

void session_consent_preserves_legacy_denial_and_real_native_creation() {
    ReuseFixture f;
    bind_constructed_session(f);
    Handle out;
    CreateReport report;
    check(!prepare().empty(), "base body permission prepared in a multiplayer session");
    check(!create(owner, f.definition, out).empty() && !out.generation && reuse_native.calls.empty(),
        "legacy creation used another caller's multiplayer consent");
    check(prepare(true).empty(), "explicit session consent refused exact local client/clock readiness");
    check(create(owner, f.definition, out, false, report, true).empty() && out.generation && out.slot == 1,
        "session-qualified creation did not execute the actual native-array allocation path");
    const auto& made = service.slots[out.slot];
    check(made.allow_multiplayer && made.session == stable_body_session(f) && made.owner == owner &&
        made.active && !made.retained && report.origin == Origin::allocated,
        "native allocation lost per-owner consent or its exact trusted session binding");
    Sample sample;
    check(read(owner, out, sample).empty() && sample.epoch.body == out.generation,
        "a session-qualified native allocation could not publish a genuine constructed sample");
    check(!read(owner + 1, out, sample).empty(), "session consent adopted another VM's body");
    check(release(owner, out).empty() && made.retained && !made.quarantined,
        "stable-session release did not retain the existing clean native park path");
}

void offline_session_consent_requires_native_transition_observer() {
    {
        ReuseFixture f; // Canonical offline snapshot, with real native arrays.
        test_facts::transition_ready = false;
        Handle out; CreateReport report;
        check(!prepare(true).empty() && !create(owner, f.definition, out, false, report, true).empty() &&
            !out.generation && reuse_native.calls.empty(),
            "opt-in offline allocation acquired cleanup authority without the exact native transition observer");
        // A stock reload ABA can be invisible to samples when that observer is
        // unavailable. Repeating all ready facts must still refuse admission.
        const auto offline = test_facts::local_session;
        publish_body_session(offline);
        check(!create(owner, f.definition, out, false, report, true).empty() && !out.generation &&
            reuse_native.calls.empty(), "identical offline ready facts bypassed the missing native fence observer");
        check(prepare(false).empty() && create(owner, f.definition, out, false, report, false).empty() && out.generation,
            "the new opt-in prerequisite changed legacy offline allocation");
        Sample sample;
        check(read(owner, out, sample).empty(), "legacy offline observation acquired the opt-in observer prerequisite");
    }
    {
        ReuseFixture f;
        auto& s = f.slot();
        s.allow_multiplayer = true; // An already admitted opt-in offline slot.
        check(fresh(s), "constructed opt-in offline allocation did not begin current");
        s.release_requested = true;
        auto revoked = s.session;
        ++revoked.revision;
        publish_body_session(revoked); // Session-only loss would otherwise allow neutral cleanup.
        check(cleanup_session_current(s), "observer-backed offline cleanup lost its separate neutral proof");
        test_facts::transition_ready = false;
        publish_body_session(s.session); // All addresses and sample facts recur.
        check(!session_current(s) && !cleanup_session_current(s) && !fresh_cleanup(s),
            "opt-in offline strict or cleanup validation ignored the absent native transition observer");
        reuse_native.calls.clear();
        retire_session(s);
        check(reuse_native.calls.empty() && s.release_requested && !s.active && s.retained && s.quarantined,
            "an unobserved offline world-loss ABA issued neutral setters to an old opt-in allocation");
    }
}

void session_consent_never_substitutes_for_native_local_actor() {
    ReuseFixture f;
    bind_constructed_session(f);
    const auto player = load<std::uintptr_t>(f.entity + r::entity_player);
    for (const auto field : {r::player_local, r::player_remote}) {
        const auto original = load<std::uint8_t>(player + field);
        put(player + field, static_cast<std::uint8_t>(field == r::player_local ? 0 : 1));
        Handle out; CreateReport report;
        check(!create(owner, f.definition, out, false, report, true).empty() && !out.generation && reuse_native.calls.empty(),
            "multiplayer consent bypassed a native local/remote-player ownership predicate");
        put(player + field, original);
    }
    auto wrong_context = stable_body_session(f);
    wrong_context.context += 0x100;
    publish_body_session(wrong_context);
    Handle out; CreateReport report;
    check(!create(owner, f.definition, out, false, report, true).empty() && !out.generation && reuse_native.calls.empty(),
        "session context substituted for the separately captured native local world");
}

void session_unknown_or_busy_never_prepares_or_allocates() {
    ReuseFixture f;
    bind_constructed_session(f);
    for (unsigned fault = 0; fault < 6; ++fault) {
        auto view = stable_body_session(f);
        if (fault == 0) view.known = false;
        if (fault == 1) view.ready = false;
        if (fault == 2) view.epoch = 0;
        if (fault == 3) view.world = 0;
        if (fault == 4) view.map = 0;
        if (fault == 5) view.context = 0;
        publish_body_session(view);
        Handle out; CreateReport report;
        check(!prepare(true).empty() && !create(owner, f.definition, out, false, report, true).empty() &&
            !out.generation && reuse_native.calls.empty(), "unknown/transition session facts admitted native work");
    }
    publish_body_session(stable_body_session(f));
    test_facts::session_busy = true;
    Handle out; CreateReport report;
    check(!prepare(true).empty() && !create(owner, f.definition, out, false, report, true).empty() &&
        !out.generation && reuse_native.calls.empty(), "busy session publication admitted native work");
    test_facts::session_busy = false;
}

void session_change_inside_native_allocation_refuses_further_setters() {
    ReuseFixture f;
    bind_constructed_session(f);
    reuse_native.after = [&](const std::string& call) {
        if (call.starts_with("allocate ")) {
            auto changed = stable_body_session(f);
            ++changed.revision;
            changed.ready = false;
            publish_body_session(changed);
        }
    };
    Handle out; CreateReport report;
    check(!create(owner, f.definition, out, false, report, true).empty() && !out.generation,
        "native allocation crossing session invalidation published a usable handle");
    check(reuse_native.calls == std::vector<std::string>{"allocate 0"},
        "session loss after allocation allowed configuration, capsule, force or park writes");
    const auto& partial = service.slots[1];
    check(partial.attempted && partial.body_observed && partial.retained && partial.quarantined && partial.creation_failed,
        "native allocation crossing session invalidation lost its retained quarantine duty");
}

void session_change_revokes_borrow_before_another_client_tick() {
    ReuseFixture f;
    bind_constructed_session(f);
    const auto source = f.source();
    const auto mailbox = f.slot().mailbox;
    {
        SourceBorrow borrow;
        check(try_borrow_source(owner, source, borrow) && borrow.get(), "exact session source did not borrow");
        auto changed = stable_body_session(f);
        ++changed.revision; // Same epoch/world/context after a complete transition ABA.
        publish_body_session(changed);
        check(!borrow.get(), "a retained native borrow survived session readiness ABA before tick");
        MeasuredSource refreshed;
        check(!try_measure_source(owner, source, refreshed),
            "callback measurement restamped a source from an earlier session revision");
        std::uint64_t observed{};
        check(check_renewal_proof(owner, source, source.sample().epoch, observed) == RenewalProof::body_unavailable,
            "renewal proof silently adopted the replacement session");
    }
    check(f.slot().mailbox.sequence == mailbox.sequence && reuse_native.calls.empty(),
        "revocation-only session checks issued setters or changed receipt ownership");
}

void session_change_cancels_commands_and_preserves_held_cleanup() {
    ReuseFixture f;
    bind_constructed_session(f);
    // ReuseFixture seeds a historical receipt ahead of the service sequence
    // for reuse tests. This case queues a new measured command, so begin with
    // its ordinary fresh mailbox, as the other command-production cases do.
    f.slot().mailbox = {};
    Sample sample;
    check(read(owner, f.handle, sample).empty(), "session command fixture could not publish a sample");
    Command command; command.epoch = sample.epoch; command.force = {0, 10, 0};
    std::uint64_t sequence{};
    check(submit(owner, f.handle, command, sequence).empty() && f.slot().mailbox.pending,
        "session command fixture did not queue actual measured work");
    const auto source = f.source();
    BodyReleaseHold hold; BodyDependency dependency;
    check(acquire_release_hold(owner, source, hold, dependency), "session dependency fixture did not acquire exact hold");
    const auto held = f.slot().release_hold;
    auto changed = stable_body_session(f); changed.ready = false; ++changed.revision;
    publish_body_session(changed);
    const auto native_generation = service.world_generation;
    tick(f.base, f.client, true);
    check(!f.slot().mailbox.pending && f.slot().release_requested && f.slot().release_hold == held &&
        f.slot().dependency == held && f.slot().active && !f.slot().retained && reuse_native.calls.empty(),
        "session transition consumed pending forces, dropped native dependency, or parked before callback drain");
    bool requested{};
    check(service.world_generation == native_generation && release_requested(owner, hold, requested) && requested,
        "motion-only session revocation disguised the unchanged native world or lost its exact release hold");
    // The actual Follow-Service regression separately proves no call below can
    // occur until its committed original has returned. Here World proves the
    // exact cleanup-only basis, native neutral park and later readback.
    RetirementBasis basis;
    check(capture_retirement_basis(owner, source, basis), "unchanged native allocation could not capture cleanup-only basis");
    check(release_body_hold(owner, hold), "exact trusted hold could not drain after revocation");
    check(release(owner, f.handle).empty() && f.slot().retained && !f.slot().quarantined && f.slot().reuse_barred,
        "unchanged old allocation could not neutral-park without regaining motion or reuse");
    Sample denied;
    check(!read(owner, f.handle, denied).empty(), "neutral cleanup revived normal source publication");
    RetainedParkReceipt too_early;
    ParkObservationDiagnostic diagnostic;
    check(!observe_retained_park(owner, basis, too_early, diagnostic) &&
        diagnostic.check == ParkObservationCheck::clock_serial,
        "neutral cleanup accepted a park without a genuinely later native step");
    test_clock::now += 17;
    f.step();
    RetainedParkReceipt parked;
    check(observe_retained_park(owner, basis, parked) && parked.available(),
        "neutral cleanup could not observe its exact later native park");
    check(end_body_dependency(dependency), "completed neutral park could not end its exact dependency");
}

void session_native_world_loss_never_grants_neutral_cleanup() {
    ReuseFixture f;
    bind_constructed_session(f);
    const auto source = f.source();
    BodyReleaseHold hold; BodyDependency dependency;
    check(acquire_release_hold(owner, source, hold, dependency), "world-loss fixture could not retain exact native duty");
    auto changed = stable_body_session(f);
    changed.ready = false; ++changed.revision; ++changed.native_revision;
    publish_body_session(changed);
    tick(f.base, f.client, true);
    RetirementBasis basis;
    check(!capture_retirement_basis(owner, source, basis) && !basis.available() &&
        f.slot().release_requested && f.slot().release_hold && f.slot().dependency && reuse_native.calls.empty(),
        "real native-world-loss revision permitted old-allocation park or hid retained dependent duty");
    auto returned = stable_body_session(f);
    returned.revision = changed.revision + 1; returned.native_revision = changed.native_revision;
    publish_body_session(returned);
    check(!capture_retirement_basis(owner, source, basis) && reuse_native.calls.empty(),
        "same native addresses after a real reload revived old cleanup authority");
}

void session_retained_allocation_never_reactivates_in_a_new_incarnation() {
    for (unsigned transition = 0; transition < 4; ++transition) {
        ReuseFixture f;
        bind_constructed_session(f);
        f.park_slot();
        auto changed = stable_body_session(f);
        ++changed.revision;
        if (transition == 0) ++changed.epoch; // Leave/rehost, same native map.
        if (transition == 1) { ++changed.world; ++changed.native_revision; } // Travel, even if addresses recur.
        if (transition == 2) changed = {true, false, true, changed.revision, 0, 0, 0, 0};
        // Case 3 changes revision alone: same-world host readiness A-B-A.
        publish_body_session(changed);
        tick(f.base, f.client, true);
        check(f.slot().retained && f.slot().reuse_barred && !f.slot().parked_world &&
            !f.slot().parked_serial && reuse_native.calls.empty(),
            "a retained allocation crossed session incarnation without losing reuse authority");
        check(reuse_candidate(f.slot(), owner, f.definition, f.slot().anchor) == ReuseMiss::world_changed,
            "unchanged native addresses revived a previous session's retained allocation");
        auto returned = stable_body_session(f);
        returned.revision = changed.revision + 1;
        publish_body_session(returned);
        check(!session_current(f.slot()), "returning to the same identity revived an earlier session revision");
    }
}
