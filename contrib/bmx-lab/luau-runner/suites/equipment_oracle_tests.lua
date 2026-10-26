-- equipment_tests with the native reference rows frozen from the retained C++ gesture rules
-- (contrib/bmx-lab/test-data/equipment_reference_rows.lua). It takes the place of the Host test
-- bmx_lua_equipment_requests_match_the_retained_gesture_rules: the runner stages it beside the two
-- modules that test packaged, equipment.lua and equipment_tests.lua, and the rows, nothing else.
local Rows=require("./equipment_reference_rows")
local Tests=require("./equipment_tests")
local suite={}

function suite.run()
    local provenance=Rows.provenance
    assert(type(provenance)=="table" and provenance.format=="bmx-oracle-rows-v1" and provenance.oracle=="equipment",
        "equipment_reference_rows is not a frozen equipment oracle")
    assert(provenance.rows==160 and #Rows.reference==160,"the frozen equipment oracle is 8 scenarios of 20 rows")
    local result=Tests.run(Rows.reference)
    -- The Host test's own acceptance, unchanged.
    assert(result.cases==8 and result.assertions>1000 and result.comparisons==160 and result.native_actions==0,
        string.format("unexpected equipment coverage: %s/%s/%s",tostring(result.cases),tostring(result.assertions),tostring(result.comparisons)))
    return result
end

return suite
