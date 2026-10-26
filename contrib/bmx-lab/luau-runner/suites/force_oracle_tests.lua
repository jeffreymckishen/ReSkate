-- force_tests with the native rows frozen from the portable C++ chassis kernel and its coupled-brake
-- projection (contrib/bmx-lab/test-data/force_reference_rows.lua). It takes the place of the Host test
-- bmx_lua_forces_use_actual_modules_and_match_the_portable_kernel: the runner stages it beside the
-- seven modules that test packaged and the rows, nothing else. The Host raised that test's call limit
-- to 2 s for this one load; the runner has no time limits.
local Rows=require("./force_reference_rows")
local Tests=require("./force_tests")
local suite={}

function suite.run()
    local provenance=Rows.provenance
    assert(type(provenance)=="table" and provenance.format=="bmx-oracle-rows-v1" and provenance.oracle=="force",
        "force_reference_rows is not a frozen force oracle")
    assert(provenance.rows==83 and #Rows.reference==83 and provenance.projection_rows==18 and #Rows.projections==18,
        "the frozen force oracle is 83 kernel steps and 18 projections")
    local result=Tests.run(Rows.reference,Rows.projections)
    -- The Host test's own acceptance, unchanged.
    assert(result.cases==25 and result.assertions>1800 and result.comparisons==83 and result.projections==18 and result.native_actions==0,
        string.format("unexpected force coverage: %s/%s/%s",tostring(result.cases),tostring(result.assertions),tostring(result.comparisons)))
    return result
end

return suite
