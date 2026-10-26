-- The equipment interruption trial's own suite, equipment-interruption-trial/plugin/fixture_tests.lua,
-- which only the Host test equipment_interruption_fixture_keeps_effects_one_shot ran
-- (Extension/Plugins/Test/plugin_tests.cpp:5237-5303 at cb1c246). The runner stages it as that test
-- packaged it: the trial's fixture.lua and fixture_tests.lua beside byte-identical copies of the
-- plugin's equipment_runtime.lua and equipment_transition.lua. The runner has no reskate API, so the
-- suite gets runner_json in place of reskate.json; the Host test's acceptance is unchanged.
local Json=require("./runner_json")
local FixtureTests=require("./fixture_tests")
local suite={}

function suite.run()
    local result=FixtureTests.run(Json)
    assert(result.cases==13 and result.assertions>=50 and result.native_actions==0,
        string.format("unexpected interruption coverage: %s/%s",tostring(result.cases),tostring(result.assertions)))
    return result
end

return suite
