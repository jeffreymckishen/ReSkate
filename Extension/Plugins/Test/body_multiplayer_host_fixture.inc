// Actual Host/VM/API consent forwarding over constructed backend results. These
// cases do not enter a multiplayer session or qualify native physics or Follow.
namespace {
void body_multiplayer_host_fixture_v1() {
    const std::string consent = R"("world.physics","world.physics.multiplayer")";
    const std::string definition = R"(
        local P,v=reskate.world.physics,vector.create
        local d={mass=12,inertia=v(2,3,4),position=v(1,2,3),rotation={0,0,0,1},
            capsules={{a=v(0,0,0),b=v(0,1,0),radius=.1}}}
    )";

    // Consent cannot stand alone and is visible in both approval views.
    check(known_permission("world.physics.multiplayer"), "multiplayer body consent is unknown");
    bool refused{};
    try { (void)parse_manifest(manifest(R"("world.physics.multiplayer")")); }
    catch (const std::exception&) { refused = true; }
    check(refused, "multiplayer consent bypassed the base body permission");
    const auto groups = permission_groups(parse_manifest(manifest(consent)));
    const auto prompt = approval_prompt(groups);
    check(prompt.find("use its own physical bodies during ReSkate multiplayer sessions") != std::string::npos,
        "approval prompt omitted multiplayer body consent");
    const auto world = std::find_if(groups.begin(), groups.end(), [](const auto& group) { return group.category == "WORLD"; });
    check(world != groups.end() && std::find(world->phrases.begin(), world->phrases.end(),
        "Use its own physical bodies during ReSkate multiplayer sessions") != world->phrases.end(),
        "full permission view omitted multiplayer body consent");

    // The same Lua calls in two VMs must forward only the declaring VM's consent.
    // No-options create keeps one return; options keep body, nil and origin.
    {
        TestEnvironment e; Host host(e, Side::client);
        const auto main = definition + R"(
            assert(select('#',P.prepare())==1)
            assert(select('#',P.create(d))==1)
            local body,why,origin=P.create(d,{reuse=false})
            assert(type(body)=='userdata' and why==nil and origin=='allocated')
            assert(not pcall(P.create,d,{allow_multiplayer=true}))
            assert(not pcall(P.prepare,true))
        )";
        host.apply({script("body-offline-default",main,R"("world.physics")"),
            script("body-multiplayer-consent",main,consent)});
        running(host,"body-offline-default",e); running(host,"body-multiplayer-consent",e);
        check(e.fake.body_prepares == 2 && e.fake.body_prepare_multiplayer_requests == std::vector<bool>{true},
            "prepare lost per-VM consent or changed legacy routing\n" + e.all());
        const auto& creates = e.fake.body_create_multiplayer_requests;
        check(creates.size() == 2 && creates[0].first == creates[1].first && creates[0].second && creates[1].second &&
            e.fake.body_create_calls == 4 && e.fake.body_reuse_requests.size() == 3,
            "create lost consent, owner, legacy routing or argument validation\n" + e.all());
        const auto consent_owner = creates[0].first;
        check(consent_owner && std::count_if(e.fake.owned.begin(),e.fake.owned.end(),[&](const auto& row) {
            return row.second.owner == consent_owner;
        }) == 2, "multiplayer consent was forwarded with another VM's owner");
    }

    // A consent-aware backend still decides present readiness. Its explicit
    // refusals retain their result shape and never become hidden retries.
    {
        TestEnvironment e; Host host(e, Side::client);
        e.fake.body_prepare_error = "constructed session not stable";
        e.fake.test_body_create_refusal = "constructed session not stable";
        host.apply({script("body-consent-refused",definition + R"(
            local ready,why=P.prepare()
            assert(ready==false and why=='constructed session not stable')
            local body,reason=P.create(d)
            assert(body==nil and reason=='constructed session not stable')
        )",consent)});
        running(host,"body-consent-refused",e);
        ticks(host,e,1);
        running(host,"body-consent-refused",e);
        check(e.fake.body_prepares == 1 && e.fake.body_create_calls == 1 && e.fake.owned.empty() &&
            e.fake.body_prepare_multiplayer_requests == std::vector<bool>{true} &&
            e.fake.body_create_multiplayer_requests.size() == 1 && e.fake.body_create_multiplayer_requests[0].second,
            "consent swallowed a readiness refusal or silently retried body work\n" + e.all());
    }

    // Multiplayer consent adds neither reuse nor Follow authority. Both checks
    // precede backend calls and do not consume the later valid create.
    {
        TestEnvironment e; Host host(e, Side::client);
        host.apply({script("body-consent-no-follow",definition + R"(
            local ok,why=pcall(P.create,d,{reuse=true})
            assert(not ok and why:find('world.physics.reuse',1,true))
            local body=assert(P.create(d))
            ok,why=pcall(P.reserve_follow,body,{})
            assert(not ok and why:find('world.physics.follow',1,true))
        )",consent)});
        running(host,"body-consent-no-follow",e);
        check(e.fake.body_create_calls == 1 && e.fake.body_create_multiplayer_requests.size() == 1 &&
            !e.fake.follow_reserves, "multiplayer consent added reuse or Follow authority\n" + e.all());
    }

    // Existing Follow calls still accept the consenting VM's own opaque body
    // when the separate Follow permission is present; no new actor selector.
    {
        TestEnvironment e; Host host(e, Side::client);
        host.apply({script("body-consent-follow",definition + R"(
            local body=assert(P.create(d))
            local follow=assert(P.reserve_follow(body,{offset_from_com=v(0,.4,0),root_in_body={0,0,0,1}}))
            assert(P.read_follow(follow).phase=='reserved')
        )",R"("world.physics","world.physics.multiplayer","world.physics.follow")")});
        running(host,"body-consent-follow",e);
        check(e.fake.body_create_multiplayer_requests.size() == 1 && e.fake.follow_reserves == 1 &&
            e.fake.follow_fixture.owner == e.fake.body_create_multiplayer_requests[0].first,
            "multiplayer consent changed the existing local Follow owner\n" + e.all());
    }

    // Explicit reuse still forwards its own permission and preserves its report.
    {
        TestEnvironment e; Host host(e, Side::client);
        host.apply({script("body-consent-reuse",definition + R"(
            local body,why,origin=P.create(d,{reuse=true})
            assert(type(body)=='userdata' and why==nil and origin=='reused')
        )",R"("world.physics","world.physics.multiplayer","world.physics.reuse")")});
        running(host,"body-consent-reuse",e);
        check(e.fake.body_create_multiplayer_requests.size() == 1 &&
            e.fake.body_create_multiplayer_requests[0].second && e.fake.body_reuse_requests.size() == 1 &&
            e.fake.body_reuse_requests[0].second, "reuse or multiplayer consent was dropped\n" + e.all());
    }

    // Server phase remains denied even with every relevant permission and with
    // valid zero-argument prepare; no backend receives multiplayer consent.
    {
        TestEnvironment e; Host host(e, Side::server);
        host.apply({package("server-body-consent",{{manifest_file,manifest(
            R"("world.physics","world.physics.multiplayer","world.physics.reuse","world.physics.follow")","server")},
            {"plugin/main.lua",R"(
                local P=reskate.world.physics
                for _,call in {function()P.prepare()end,function()P.create({})end,
                    function()P.create({},{reuse=true})end,function()P.reserve_follow({},{})end} do
                    local ok,why=pcall(call)
                    assert(not ok and why:find('client phase only',1,true))
                end
            )"}})});
        running(host,"server-body-consent",e);
        check(!e.fake.body_prepares && !e.fake.body_create_calls && !e.fake.follow_reserves &&
            e.fake.body_prepare_multiplayer_requests.empty() && e.fake.body_create_multiplayer_requests.empty(),
            "server phase reached multiplayer body backend\n" + e.all());
    }

    // Existing backends cannot silently drop true consent through the new
    // overloads, while explicit false continues to dispatch their old methods.
    {
        struct Legacy final : Game {
            unsigned prepares{}, creates{};
            std::string body_prepare() override { ++prepares; return {}; }
            std::string body_create_reusing(std::uint64_t,const owned_body::Definition&,owned_body::Handle&,bool,
                owned_body::CreateReport&) override { ++creates; return {}; }
        } legacy;
        Game& game = legacy;
        owned_body::Definition d; owned_body::Handle h; owned_body::CreateReport report;
        check(!game.body_prepare(true).empty() && !game.body_create_reusing(1,d,h,false,report,true).empty() &&
            !legacy.prepares && !legacy.creates, "legacy backend silently discarded multiplayer consent");
        check(game.body_prepare(false).empty() && game.body_create_reusing(1,d,h,false,report,false).empty() &&
            legacy.prepares == 1 && legacy.creates == 1, "false consent broke legacy backend dispatch");
    }
}
} // namespace
