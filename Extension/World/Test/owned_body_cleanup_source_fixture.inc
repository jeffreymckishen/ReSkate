// Actual owned_bodies.cpp with constructed native arrays. No retail lifetime,
// force setter, park mutator or actor service executes in this source fixture.
struct ParkedCommandFixture {
    Fixture f;
    RetirementBasis basis;
    RetainedParkReceipt parked;
    std::uint64_t sequence=9007199254740994ULL;
    ParkedCommandFixture() {
        test_clock::now=10010;f.step();
        const auto source=f.source();
        auto requested=source.sample().epoch;--requested.serial;requested.time-=requested.seconds;
        auto& s=f.slot();s.mailbox={};Command command;command.epoch=requested;
        Command produced;
        check(s.mailbox.submit(command,requested,0,sequence) && s.mailbox.consume(source.sample().epoch,1,produced) &&
            s.mailbox.finish(true,true,true),"source cleanup command seed failed");
        check(capture_retirement_basis(owner,source,basis),"source cleanup basis capture failed");
        // Construct the already-completed native park leaf; actual observe checks
        // every array and later clock before issuing its private receipt below.
        s.mailbox.cancel();s.active=false;s.retained=true;s.quarantined=false;s.release_requested=true;s.parked_ms=10011;
        put(f.dynamics,std::uint32_t{0});put(f.categories+shape_index*4,std::uint32_t{0});put(f.collisions+shape_index*4,std::uint32_t{0});
        put(f.velocity+body_index*sizeof(V4),V4{});put(f.spin+body_index*sizeof(V4),V4{});
        const auto force=f.arena.take(capacity*sizeof(V4)),torque=f.arena.take(capacity*sizeof(V4));
        put(f.state+r::pending_force,force);put(f.state+r::pending_torque,torque);
        put(force+body_index*sizeof(V4),V4{});put(torque+body_index*sizeof(V4),V4{});
        test_clock::now=10020;service.tick_at=test_clock::now;f.step();
        check(observe_retained_park(owner,basis,parked),"actual retained park observation refused constructed arrays");
    }
};
void command_cleanup_uses_exact_immutable_history_without_native_reread() {
    ParkedCommandFixture p;const auto before=p.f.slot().mailbox.oldest();
    const auto worlds=test_facts::world_calls.load(),bodies=test_facts::body_calls.load(),shapes=test_facts::shape_calls.load();
    p.f.protect_position(PAGE_NOACCESS);
    check(seal_parked_command_cleanup(owner,p.basis,p.parked),"actual World cleanup seal refused exact retained park");
    Receipt out;check(receipt(owner,p.f.handle,p.sequence,out).empty() && out.outcome==Outcome::applied &&
        out.cleanup_disposition==CleanupDisposition::parked_without_successor && !out.successor_available && out.retained && !out.quarantined &&
        out.requested==before.requested && out.produced==before.produced,"actual receipt lost original result or cleanup disposition");
    check(acknowledge(owner,p.f.handle,p.sequence).empty() && !acknowledge(owner,p.f.handle,p.sequence).empty(),"actual exact World ACK was not once-only");
    check(test_facts::world_calls.load()==worlds && test_facts::body_calls.load()==bodies && test_facts::shape_calls.load()==shapes,
        "historical seal/receipt/ACK reread a native owner or body");
    p.f.protect_position(PAGE_READWRITE);
}
void command_cleanup_rejects_changed_identity_busy_hold_and_quarantine() {
    for(unsigned fault=0;fault<9;++fault) {
        ParkedCommandFixture p;auto& s=p.f.slot();
        if(fault==0)++service.world_generation;if(fault==1)++s.body.generation;if(fault==2)++s.shapes[0].generation;
        if(fault==3)s.quarantined=true;if(fault==4)s.release_hold=17;if(fault==5)s.release_requested=false;
        if(fault==6)s.mailbox.pending=true;if(fault==7)s.mailbox.producing=true;if(fault==8)s.active=true;
        check(!seal_parked_command_cleanup(owner,p.basis,p.parked) && s.mailbox.oldest().cleanup_disposition==CleanupDisposition::none,
            "actual World cleanup erased changed/unknown retained authority");
    }
    ParkedCommandFixture p;
    check(!seal_parked_command_cleanup(owner+1,p.basis,p.parked),"foreign plugin sealed retained force record");
    std::atomic<bool> locked{},resume{};
    std::thread holder([&]{AcquireSRWLockExclusive(&service.lock);locked=true;while(!resume.load())std::this_thread::yield();ReleaseSRWLockExclusive(&service.lock);});
    while(!locked.load())std::this_thread::yield();
    const bool accepted=seal_parked_command_cleanup(owner,p.basis,p.parked);resume=true;holder.join();
    check(!accepted && p.f.slot().mailbox.oldest().cleanup_disposition==CleanupDisposition::none,"busy World seal blocked or partially changed records");
    check(seal_parked_command_cleanup(owner,p.basis,p.parked),"later exact cleanup retry lost immutable proof");
}

// Angular velocity has three physical lanes. A finite fourth word is retained
// storage, while force/torque and the later observation fences still decide park.
void park_observation_compares_spin_xyz_and_preserves_other_guards() {
    for (const float fourth : {0.f, -0.f, 17.f, -.25f}) {
        ParkedCommandFixture p;
        put(p.f.spin + body_index * sizeof(V4), V4{0, -0.f, 0, fourth});
        RetainedParkReceipt observed;
        check(observe_retained_park(owner, p.basis, observed) && observed.available(),
            "finite fourth angular storage prevented a zero-XYZ park");
    }
    for (unsigned fault = 0; fault < 8; ++fault) {
        ParkedCommandFixture p;
        V4 angular{0, 0, 0, 17.f};
        if (fault < 3) angular[fault] = .25f;
        if (fault == 3) angular[3] = std::numeric_limits<float>::infinity();
        if (fault == 4) angular[3] = std::numeric_limits<float>::quiet_NaN();
        put(p.f.spin + body_index * sizeof(V4), angular);
        if (fault == 5) put(p.f.velocity + body_index * sizeof(V4), V4{0, 0, 0, 1});
        if (fault == 6) put(load<std::uintptr_t>(p.f.state + r::pending_force) + body_index * sizeof(V4), V4{0, 0, 0, 1});
        if (fault == 7) put(p.f.categories + shape_index * 4, std::uint32_t{1});
        RetainedParkReceipt refused;
        check(!observe_retained_park(owner, p.basis, refused) && !refused.available(),
            "an angular XYZ, invalid storage, pending force or category fault minted a park receipt");
    }
}

// park() writes mask 0 to every shape, so a parked shape found carrying a mask was not left that
// way by park(), even when the mask is the slot's own preset's. The pool check inside
// fresh_cleanup and the shape_current check after shape_collision_zero both accept 0 or the
// slot's own mask, so for the slot's own mask shape_collision_zero is the only check that refuses
// it. The other preset's mask is refused earlier, at fresh_allocation, as this test found when it
// first ran. The slot's preset is set by hand on the parked fixture; no camera body is armed or
// parked here.
void park_observation_refuses_a_shape_with_its_own_preset_mask() {
    const std::pair<CollisionPreset, std::uint32_t> presets[] = {{CollisionPreset::world, world_mask}, {CollisionPreset::camera, camera_mask}};
    for (const auto& [preset, mask] : presets) {
        const auto name = std::string(preset == CollisionPreset::world ? "world" : "camera");
        const auto other = mask == world_mask ? camera_mask : world_mask;
        const std::pair<std::uint32_t, ParkObservationCheck> masks_found[] = {
            {0, ParkObservationCheck::passed}, {mask, ParkObservationCheck::shape_collision_zero}, {other, ParkObservationCheck::fresh_allocation}};
        for (const auto& [found, expected] : masks_found) {
            ParkedCommandFixture p;
            p.f.slot().definition.collision = preset;
            put(p.f.collisions + shape_index * 4, found);
            RetainedParkReceipt observed;
            ParkObservationDiagnostic diagnostic;
            const bool minted = observe_retained_park(owner, p.basis, observed, diagnostic);
            const bool want = expected == ParkObservationCheck::passed;
            check(minted == want && observed.available() == want && diagnostic.check == expected,
                ("a " + name + " slot's parked shape with mask " + std::to_string(found) + " ended at check " +
                    std::to_string(static_cast<unsigned>(diagnostic.check)) + ", not " + std::to_string(static_cast<unsigned>(expected))).c_str());
        }
    }
}

void held_body_waits_for_its_dependency_before_reuse() {
    ReuseFixture f;
    test_clock::now=10010;service.tick_at=test_clock::now;f.step();
    const auto source=f.source();
    auto& s=f.slot();
    BodyReleaseHold hold;BodyDependency pin;
    check(acquire_release_hold(owner,source,hold,pin) && hold.available() && pin.available() &&
        s.release_hold && s.dependency==s.release_hold,"the hold did not issue its dependency pin");
    // Only the exact current pin ends, and only once.
    auto stale=pin;
    check(end_body_dependency(pin) && !pin.available() && !s.dependency && s.release_hold,"the exact pin did not end alone");
    check(!end_body_dependency(pin),"an empty token ended a pin");
    check(release_body_hold(owner,hold) && !s.release_hold,"the first hold did not drop");
    auto occupied=stale;
    check(!acquire_release_hold(owner,source,hold,occupied) && !hold.available() && !s.release_hold && !s.dependency,
        "a hold was issued into an occupied dependency token");
    check(acquire_release_hold(owner,source,hold,pin) && s.dependency && s.dependency==s.release_hold,
        "a second hold did not issue a new pin");
    check(!end_body_dependency(stale) && s.dependency==s.release_hold,"an earlier pin's id ended the current pin");
    bool other_thread{};
    std::thread([&] { other_thread=end_body_dependency(pin); }).join();
    check(!other_thread && pin.available() && s.dependency==s.release_hold,"a pin ended off the client thread");
    s.owner=owner+1;
    const bool foreign=end_body_dependency(pin);
    s.owner=owner;
    check(!foreign && pin.available() && s.dependency==s.release_hold,"a pin ended on a slot its owner does not hold");
    // The Follow's cleanup order: release is deferred while held, then the hold drops and the
    // body parks. The pin outlives both.
    RetirementBasis basis;
    check(capture_retirement_basis(owner,source,basis),"retirement basis capture failed");
    check(release(owner,f.handle)=="body release deferred while native dependent work remains" && s.active && !s.retained &&
        s.release_requested,"a held body was not kept active");
    // Release closes ordinary reads and forces, but its holder still needs a
    // fresh cleanup basis before it can drop the hold and observe the park.
    RetirementBasis stopped_basis;
    check(capture_retirement_basis(owner,source,stopped_basis) && stopped_basis.available() &&
        stopped_basis.epoch()==basis.epoch(),"a deferred held release blocked cleanup basis capture");
    basis=stopped_basis;
    check(release_body_hold(owner,hold) && !s.release_hold && s.dependency,"dropping the hold ended the pin");
    check(release(owner,f.handle).empty() && s.retained && !s.active && !s.quarantined && s.parked_ms &&
        s.parked_world==service.world_generation && s.release_requested && s.dependency,"the body did not park cleanly with its pin");
    test_clock::now=10020;service.tick_at=test_clock::now;f.step();
    RetainedParkReceipt parked;
    check(observe_retained_park(owner,basis,parked) && matches_retained_park(owner,basis,parked),"the park was not observed");
    f.step();
    reuse_native.calls.clear();
    const auto generation=service.generation;
    Handle out{5,5};CreateReport report;
    check(f.reuse(out,report)=="body_reuse_pending" && out==Handle{} && reuse_native.calls.empty() && no_slot_beyond(1) &&
        service.generation==generation && s.handle==f.handle && !s.reuse_barred && s.dependency,
        "a pinned body was not refused cleanly as pending");
    check(matches_retained_park(owner,basis,parked),"a pending reuse changed the parked body's history");
    check(end_body_dependency(pin) && !pin.available() && !s.dependency,"the acknowledged pin did not end");
    check(f.reuse(out,report).empty() && report.origin==Origin::reused && report.miss==ReuseMiss::none && out.slot==0 &&
        out.generation>f.handle.generation,"the unpinned body did not come back");
    check_calls(reactivation_writes,"re-activating a once-held body wrote differently");
    check(s.active && !s.retained && !s.release_requested && !s.parked_ms && !s.release_hold && !s.dependency,
        "re-activation kept the old handle's release state");
    // The reason for the pin: the old park history no longer describes this slot.
    check(!matches_retained_park(owner,basis,parked),"the old park history still matches the re-activated body");
    Sample sample;
    check(read(owner,out,sample).empty() && sample.epoch.body==out.generation,"the re-activated body does not read");
    MeasuredSource again;
    check(capture_source(owner,out,again),"the re-activated body cannot be measured for a new Follow");
}

// A body held active across a new world generation (the world came back at the same addresses)
// parks once released, but not as a candidate: it was activated in an earlier generation. A
// world reconcile does not end its pin either.
void a_body_held_across_a_world_generation_is_not_reused() {
    ReuseFixture f;
    const auto source=f.source();
    auto& s=f.slot();
    BodyReleaseHold hold;BodyDependency pin;
    check(acquire_release_hold(owner,source,hold,pin),"the hold was refused");
    const auto generation=service.world_generation;
    tick(f.base,f.client,false);
    check(s.active && !s.retained && s.release_requested && s.dependency,"a not-ready tick parked a held body or ended its pin");
    tick(f.base,f.client,true);
    check(service.world_generation==generation+1 && s.active && !s.retained && s.dependency && s.active_world==generation,
        "the held body did not stay active, pinned, into a new world generation");
    check(release_body_hold(owner,hold) && !s.release_hold,"the hold did not drop");
    reuse_native.calls.clear();
    check(release(owner,f.handle).empty() && s.retained && !s.active && !s.quarantined && s.parked_ms && !s.parked_world &&
        s.dependency,"the held body did not park cleanly outside any reusable generation");
    check(end_body_dependency(pin) && !s.dependency,"the pin did not end");
    f.step();f.step();
    reuse_native.calls.clear();
    Handle out;CreateReport report;
    check(f.reuse(out,report).empty() && report.origin==Origin::allocated && report.miss==ReuseMiss::world_changed && out.slot==1 &&
        !reuse_touched_seeded() && s.retained && !s.active,"a body held across a world generation was re-activated");
}
