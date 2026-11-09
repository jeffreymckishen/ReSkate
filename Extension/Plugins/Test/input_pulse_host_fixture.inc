// Real Host/VM bindings over constructed receipts; no controller or native game qualification.
namespace {
void input_pulse_api_keeps_report_receipts_opaque_and_owner_bound() {
    namespace p = game_input_pulse;
    TestEnvironment environment; Host host(environment, Side::client);
    host.apply({script("input-pulse", R"(
        local P=reskate.input
        assert(not pcall(P.pulse) and not pcall(P.pulse,0) and not pcall(P.pulse,0,"y",nil))
        for _,user in {-1,4,.5,math.huge,0/0,"0",false,{}} do assert(not pcall(P.pulse,user,"y")) end
        for _,button in {0,3,0x400,0x800,0x10,"start",.5,math.huge,0/0,false,{},"0x8000","Y","y\0junk","board"} do
            assert(not pcall(P.pulse,2,button))
        end
        local h=assert(P.pulse(2,"y"))
        assert(type(h)=="userdata" and getmetatable(h)=="locked")
        for _,fn in {P.pulse_state,P.pulse_cancel,P.pulse_acknowledge} do
            assert(not pcall(fn,{}) and not pcall(fn,"9007199254740995") and not pcall(fn,h,nil))
        end
        local r=assert(P.pulse_state(h))
        assert(r.sequence=="9007199254740995" and r.requested_ms=="9007199254740997" and r.expires_ms=="9007199254741997")
        assert(r.observed_ms==r.requested_ms and r.source_epoch=="9007199254741009")
        assert(r.user==2 and r.button==0x8000 and r.status=="queued" and not r.terminal)
        assert(r.first_rejection_mask==0 and r.first_rejection_stage=="none")
        assert(r.warmup_deferrals=="0")
        assert(not r.first_actor_observation_known and not r.first_actor_owner_present and not r.first_actor_call_active)
        assert(not r.first_actor_inspect_attempted and not r.first_actor_inspect_succeeded and not r.first_actor_equal)
        assert(not r.first_actor_clock_attempted and not r.first_actor_clock_known)
        assert(r.first_actor_enter_phase=="not_attempted" and r.first_actor_enter_reason=="none")
        assert(r.first_actor_inspect_phase=="not_attempted" and r.first_actor_inspect_reason=="none")
        assert(r.transport=="xinput" and r.source_identity=="observed_stream" and r.publication_scope=="process_outer_xinput_buffer")
        assert(r.consumption=="unobserved" and r.semantic_completion=="unobserved" and r.native_consumed==nil)
        assert(r.address==nil and r.actor_ticket==nil and r.device_guid==nil and r.original_result==nil)
        assert(not P.pulse_acknowledge(h))
        reskate.on("tick",function()
            if not h then return end
            local v,why=P.pulse_state(h)
            if not v then assert(why:find("invalid observations"));reskate.log("pulse malformed rejected");return end
            if string.sub(v.first_actor_inspect_phase,1,17)=="controls_profile_" then
                reskate.log("pulse profile phase "..v.first_actor_inspect_phase)
            end
            if v.status=="released" then
                assert(v.terminal and v.consumption=="unobserved" and v.semantic_completion=="unobserved")
                assert(v.press_candidates=="9007199254741012" and v.press_publications=="9007199254741011")
                assert(v.neutral_publications=="1" and v.contentions=="9007199254741013")
                assert(v.warmup_deferrals=="9007199254741014")
                assert(v.original_result_known and v.original_result==1167)
                assert(v.first_rejection_mask==33024 and v.first_rejection_stage=="core_plan")
                assert(v.first_actor_observation_known and v.first_actor_owner_present and v.first_actor_call_active)
                assert(v.first_actor_inspect_attempted and v.first_actor_inspect_succeeded and v.first_actor_equal)
                assert(v.first_actor_clock_attempted and not v.first_actor_clock_known)
                assert(v.first_actor_enter_phase=="qualified" and v.first_actor_enter_reason=="none")
                assert(v.first_actor_inspect_phase=="qualified" and v.first_actor_inspect_reason=="none")
                if v.report_debt or not v.claim_released or v.quarantined then
                    assert(not P.pulse_acknowledge(h));reskate.log("pulse debt retained")
                else
                    assert(P.pulse_acknowledge(h) and P.pulse_state(h)==nil)
                    h=nil;reskate.log("pulse record acknowledged")
                end
            end
        end)
    )", R"("input.control")")}); running(host,"input-pulse",environment);
    check(environment.fake.input_pulse_requests==1 && environment.fake.input_pulses.size()==1,
        "invalid input-pulse arguments reached backend or consumed its start budget");
    auto& row=environment.fake.input_pulses.begin()->second;
    const auto owner=row.owner; const auto handle=row.receipt.handle;
    auto& receipt=row.receipt; const auto valid=receipt;
    const auto malformed=[&](const char* why) {
        environment.lines.clear(); environment.logs.clear(); ticks(host,environment,1); running(host,"input-pulse",environment);
        check(environment.logged("pulse malformed rejected"),why); receipt=valid;
    };
    for (const auto phase : {dingosdk::actor_observation::Phase::controls_profile_lock,
        dingosdk::actor_observation::Phase::controls_profile_inactive,
        dingosdk::actor_observation::Phase::controls_profile_manager_read,
        dingosdk::actor_observation::Phase::controls_profile_manager_null,
        dingosdk::actor_observation::Phase::controls_profile_phase_read,
        dingosdk::actor_observation::Phase::controls_profile_exception}) {
        auto& observation=receipt.first_actor_observation;
        observation.known=observation.owner_present=observation.call_active=observation.inspect_attempted=true;
        observation.enter={dingosdk::actor_observation::Phase::qualified,dingosdk::skater_action::Reason::none};
        observation.inspect={phase,dingosdk::skater_action::Reason::unavailable};
        environment.lines.clear(); environment.logs.clear(); ticks(host,environment,1); running(host,"input-pulse",environment);
        check(environment.logged(std::string("pulse profile phase ")+dingosdk::actor_observation::phase_name(phase)),
            "precise profile refusal did not survive actual Host serialization");
        receipt=valid;
    }
    receipt.status=static_cast<p::Status>(999); malformed("unknown pulse status was serialized");
    receipt.reason=static_cast<p::Reason>(999); malformed("unknown pulse reason was serialized");
    receipt.first_rejection_stage=static_cast<p::RejectionStage>(999); malformed("unknown pulse rejection stage was serialized");
    receipt.first_rejection_mask=1u<<31; malformed("unknown pulse failed-check bits were serialized");
    receipt.first_actor_observation.enter.phase=static_cast<dingosdk::actor_observation::Phase>(255);
    malformed("unknown actor entry phase was serialized");
    receipt.first_actor_observation.inspect.phase=static_cast<dingosdk::actor_observation::Phase>(255);
    malformed("unknown actor inspection phase was serialized");
    receipt.first_actor_observation.enter.reason=static_cast<dingosdk::skater_action::Reason>(255);
    malformed("unknown actor entry reason was serialized");
    receipt.first_actor_observation.inspect.reason=static_cast<dingosdk::skater_action::Reason>(255);
    malformed("unknown actor inspection reason was serialized");
    ++receipt.handle.sequence; malformed("pulse receipt changed its opaque sequence");
    receipt.user=1; malformed("pulse receipt changed the requested slot");
    receipt.button=0x1000; malformed("pulse receipt changed the requested button");
    --receipt.expires_ms; malformed("pulse receipt changed its bounded lifetime");
    --receipt.observed_ms; malformed("pulse receipt predates admission");
    receipt.press_publications=1; malformed("pulse receipt confirmed more presses than candidates");
    receipt.status=p::Status::released; receipt.report_debt=receipt.quarantined=true;
    receipt.press_candidates=9007199254741012ULL; receipt.press_publications=9007199254741011ULL;
    receipt.warmup_deferrals=9007199254741014ULL;
    receipt.neutral_publications=1; receipt.contentions=9007199254741013ULL;
    receipt.original_result_known=true; receipt.original_result=1167;
    receipt.first_rejection_mask=dingosdk::input_pulse::failure_bit(dingosdk::input_pulse::FailedCheck::native_clock) |
        dingosdk::input_pulse::failure_bit(dingosdk::input_pulse::FailedCheck::poll_gap);
    receipt.first_rejection_stage=p::RejectionStage::core_plan;
    auto& first_actor=receipt.first_actor_observation;
    first_actor.known=first_actor.owner_present=first_actor.call_active=first_actor.inspect_attempted=true;
    first_actor.inspect_succeeded=first_actor.actor_equal=first_actor.clock_attempted=true;
    first_actor.enter=first_actor.inspect={dingosdk::actor_observation::Phase::qualified, dingosdk::skater_action::Reason::none};
    ticks(host,environment,1); running(host,"input-pulse",environment);
    check(environment.logged("pulse debt retained") && environment.fake.input_pulses.size()==1,
        "terminal pulse status alone discarded unresolved publication duty");
    receipt.report_debt=receipt.quarantined=false; receipt.claim_released=true;
    ticks(host,environment,1); running(host,"input-pulse",environment);
    check(environment.logged("pulse record acknowledged") && environment.fake.input_pulses.empty(),
        "resolved pulse could not be acknowledged");
    host.apply({});
    host.apply({script("input-pulse","assert(reskate.input.pulse(0,0x1000))",R"("input.control")")});
    running(host,"input-pulse",environment);
    const auto replacement=environment.fake.input_pulses.begin()->second;
    check(replacement.owner!=owner && replacement.receipt.user==0 && replacement.receipt.button==0x1000,
        "input pulse reload reused VM identity or numeric bit lost its value");
    p::Receipt stale;
    check(!environment.fake.input_pulse_read(replacement.owner,handle,stale) &&
        !environment.fake.input_pulse_cancel(owner,replacement.receipt.handle) &&
        !environment.fake.input_pulse_acknowledge(owner,replacement.receipt.handle), "pulse crossed VM owner boundary");
}

void input_pulse_api_enforces_permission_client_phase_and_shared_budget() {
    TestEnvironment environment; Host host(environment,Side::client);
    host.apply({script("input-pulse-denied",R"(
        for _,name in {"pulse","pulse_state","pulse_cancel","pulse_acknowledge"} do
            local ok,why=pcall(reskate.input[name],{})
            assert(not ok and why:find("input.control"),name)
        end
    )",R"("input")")}); running(host,"input-pulse-denied",environment);
    check(!environment.fake.input_pulse_requests && !environment.fake.input_pulse_reads &&
        !environment.fake.input_pulse_cancels && !environment.fake.input_pulse_acks,"permission denial reached pulse backend");
    host.apply({script("input-pulse-other-input-consent",R"(
        for _,name in {"pulse","pulse_state","pulse_cancel","pulse_acknowledge"} do
            local ok,why=pcall(reskate.input[name],{})
            assert(not ok and why:find("input.control"),name)
        end
    )",R"("input","input.lease","input.capture","input.write")")});
    running(host,"input-pulse-other-input-consent",environment);
    check(!environment.fake.input_pulse_requests && !environment.fake.input_pulse_reads &&
        !environment.fake.input_pulse_cancels && !environment.fake.input_pulse_acks,
        "Read, lease, capture and replacement consent together still cannot reach the pulse backend");
    host.apply({script("input-pulse-budget",R"(
        local P=reskate.input
        for i=1,4 do
            local h=assert(P.pulse(0,"a"))
            for j=1,5 do assert(P.pulse_state(h).status=="queued") end
            assert(P.pulse_cancel(h) and P.pulse_acknowledge(h))
        end
        local h,why=P.pulse(0,"a");assert(h==nil and why:find("4 times"))
    )",R"("input.control")")}); running(host,"input-pulse-budget",environment);
    check(environment.fake.input_pulse_requests==4 && environment.fake.input_pulses.empty(),
        "pulse state polls consumed start budget or fifth start reached backend");
    TestEnvironment refused; refused.fake.input_pulse_available=false; Host unsupported(refused,Side::client);
    unsupported.apply({script("input-pulse-unsupported",R"(
        local h,why=reskate.input.pulse(0,"a");assert(h==nil and why=="unsupported_transport")
    )",R"("input.control")")}); running(unsupported,"input-pulse-unsupported",refused);
    check(refused.fake.input_pulse_requests==1 && refused.fake.input_pulses.empty() && !refused.fake.body_creates, "unsupported pulse transport used a different actuator");

    TestEnvironment server_environment; Host server(server_environment,Side::server);
    server.apply({package("input-pulse-server",{{manifest_file,manifest(R"("input.control")","server")},{"plugin/main.lua",R"(
        for _,name in {"pulse","pulse_state","pulse_cancel","pulse_acknowledge"} do
            local ok,why=pcall(reskate.input[name],{})
            assert(not ok and why:find("client phase only"),name)
        end
    )"}})}); running(server,"input-pulse-server",server_environment);
    check(!server_environment.fake.input_pulse_requests && !server_environment.fake.input_pulse_reads &&
        !server_environment.fake.input_pulse_cancels && !server_environment.fake.input_pulse_acks,"server reached pulse backend");
}

void input_pulse_unload_retains_debt_before_other_actor_cleanup() {
    TestEnvironment environment; Host host(environment,Side::client);
    host.apply({script("input-pulse-orphan","assert(reskate.input.pulse(0,0x1000))",R"("input.control")")});
    running(host,"input-pulse-orphan",environment);
    auto& row=environment.fake.input_pulses.begin()->second;
    const auto owner=row.owner; const auto handle=row.receipt.handle;
    row.receipt.report_debt=true; row.receipt.status=game_input_pulse::Status::pressing;
    environment.fake.release_order.clear(); host.apply({});
    check(environment.fake.input_pulses.size()==1 && row.receipt.report_debt && row.receipt.orphaned &&
        row.receipt.quarantined && !row.receipt.claim_released,"VM unload discarded unresolved report duty");
    check(!environment.fake.release_order.empty() && environment.fake.release_order.front()==std::pair{owner,std::string("input_pulse")},
        "pulse unload did not precede other actor/body cleanup");
    environment.fake.input_pulse_available=false; environment.fake.input_pulse_refusal=game_input_pulse::Reason::busy;
    host.apply({script("input-pulse-orphan",R"(
        local h,why=reskate.input.pulse(0,"a");assert(h==nil and why=="busy")
    )",R"("input.control")")}); running(host,"input-pulse-orphan",environment);
    const auto fresh_owner=environment.fake.last_input_pulse_owner;
    game_input_pulse::Receipt denied;
    check(fresh_owner!=owner && !environment.fake.input_pulse_read(fresh_owner,handle,denied) &&
        !environment.fake.input_pulse_cancel(fresh_owner,handle) && !environment.fake.input_pulse_acknowledge(fresh_owner,handle),
        "reload acquired an orphaned VM's pulse authority");
}

}
