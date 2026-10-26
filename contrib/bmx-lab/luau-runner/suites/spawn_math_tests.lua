-- The bike part transforms against the authored C++ transform mathematics, frozen from
-- Extension/BMX/bmx_world_transform.h and bmx_collision_envelope.h
-- (contrib/bmx-lab/test-data/spawn_reference_rows.lua). It takes the place of the "bike-visual-math"
-- package in the Host test bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement and makes the
-- same comparisons with the same tolerances: every matrix slot of the 8 parts of 8 frames against the
-- C++ transform and against the round trip through the body's centre of mass, 2,048 in all, and every
-- collision capsule. There each was a bare assert; here each one is counted.
local Rows=require("./spawn_reference_rows")
local V=require("./bike_visual")
local suite={}

function suite.run()
    local cases,assertions,comparisons=0,0,0
    local function check(value,why) assertions+=1 assert(value,why) end
    local provenance=Rows.provenance
    assert(type(provenance)=="table" and provenance.format=="bmx-oracle-rows-v1" and provenance.oracle=="spawn",
        "spawn_reference_rows is not a frozen spawn oracle")
    assert(provenance.rows==8 and #Rows.reference==8,"the frozen spawn oracle is 8 authored frames")
    for index,r in Rows.reference do
        local actual=V.matrices(r.root,r.q,r.pose)
        check(actual~=nil,"authored frame "..index.." has part matrices")
        for part=1,8 do for slot=1,16 do
            check(math.abs(actual[part][slot]-r.expected[part][slot])<.0002,"authored transform mismatch "..index.." "..part..":"..slot)
            comparisons+=1
        end end
        local d=V.definition(r.root,r.q)
        check(d~=nil,"authored frame "..index.." has a body definition")
        local measured=V.from_sample({position=d.position,rotation=d.rotation},r.pose)
        check(measured~=nil,"authored frame "..index.." places parts from its measured centre of mass")
        for part=1,8 do for slot=1,16 do
            check(math.abs(actual[part][slot]-measured[part][slot])<.0002,"centre-of-mass round trip mismatch "..index.." "..part..":"..slot)
            comparisons+=1
        end end
        check(#d.capsules==8 and d.mass==106 and d.inertia.x==26,"authored frame "..index.." has the bounded combined-body definition")
        for i,c in d.capsules do
            local expected=r.capsules[i]
            check(math.abs(c.radius-expected.radius)<.000001,"capsule "..i.." radius matches the C++ envelope")
            for axis,name in {"x","y","z"} do
                check(math.abs(c.a[name]-expected.a[axis])<.000001 and math.abs(c.b[name]-expected.b[axis])<.000001,
                    "capsule "..i.." "..name.." matches the C++ envelope relative to the centre of mass")
            end
        end
        cases+=1
    end
    check(V.matrices({0,0,0},{0,0,0,0})==nil,"a zero quaternion is refused")
    check(V.matrices({0/0,0,0},{0,0,0,1})==nil,"a nonfinite root is refused")
    local bad=V.neutral() bad.tailwhip=0/0
    check(V.matrices({0,0,0},{0,0,0,1},bad)==nil,"a nonfinite pose is refused")
    cases+=1
    check(comparisons==2048,"8 frames x 8 parts x 16 slots, against the C++ and through the centre of mass")
    return {cases=cases,assertions=assertions,comparisons=comparisons,native_actions=0}
end

return suite
