-- Peg support admits input gestures, never a tyre landing or a manual.
-- These use the real mapper and source chronology with constructed SDK data.
local Mapping=require("./ride_input_mapping")
local T={}
local function fixture()
    local mapper=Mapping.new()
    local lease,epoch=newproxy(),newproxy()
    local serial,time=100,1000
    local last
    local function context(support,wheel)
        return {grounded=wheel==true,hop_supported=support,focused=true,menu_open=false,
            rotation_reserved=false,physics_epoch=epoch,h=1/60}
    end
    local function sample(quick,right_y)
        serial+=1;time+=17
        last={input_ok=true,phase="capturing",generation=1,lease_handle=lease,
            sample={user=0,sequence="77",source_epoch="78",context_generation="79",
                observation_serial=tostring(serial),observed_ms=tostring(time),packet=serial,
                pad={left_x=0,left_y=0,right_x=0,right_y=right_y or 0,left_trigger=0,right_trigger=0,
                    buttons={a=false,b=false,right_stick=quick==true,lb=false,rb=false}}}}
        return last
    end
    local w={mapper=mapper,context=context}
    function w.step(support,quick,right_y,wheel)
        local ctx=context(support,wheel)
        return mapper:observe(sample(quick,right_y),ctx),mapper:controls(ctx)
    end
    function w.repeat_sample(support)
        local ctx=context(support,false)
        return mapper:observe(last,ctx),mapper:controls(ctx)
    end
    return w
end
function T.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(fn) cases+=1;fn() end
    case(function()
        local w=fixture()
        local prime=w.step(true,false)
        check(prime.valid and prime.active,"neutral input primes on measured pegs")
        local seen,controls=w.step(true,true)
        check(seen.valid and seen.hop and seen.hop.id==1,"a fresh R3 press on pegs mints one hop")
        check(controls.valid and controls.hop.id==1 and controls.force_controls.hop_event_id==1,
            "the receipt-owned hop reaches the force owner")
        check(controls.force_controls.manual==0 and controls.force_controls.nose_manual==0,
            "peg support is not wheel support")
        check(w.mapper:claim_hop(1)==true,"an accepted command claims the hop")
        local repeated=w.repeat_sample(true)
        check(repeated.valid and not repeated.new_observation and repeated.hop.id==1,
            "a cached press cannot mint another hop")
        local away=w.step(false,true)
        check(away.valid and away.hop.id==1,"losing the rail cannot erase an accepted hop before its receipt")
        check(w.mapper:retire_hop(1,"accepted")==true,"the exact receipt retires the hop")
        local held=w.repeat_sample(false)
        check(held.valid and held.hop==nil,"a held R3 press does not replay after receipt")
    end)
    case(function()
        local w=fixture()
        w.step(false,false)
        local air=w.step(false,true)
        check(air.valid and air.hop==nil,"R3 in unsupported air does not create a hop")
        local acquired=w.repeat_sample(true)
        check(acquired.valid and not acquired.new_observation and acquired.hop==nil,
            "finding a rail cannot reinterpret the same old R3 press")
        local held=w.step(true,true)
        check(held.valid and held.hop==nil,"a fresh report of the held press remains consumed")
        w.step(true,false)
        local pressed=w.step(true,true)
        check(pressed.valid and pressed.hop and pressed.hop.id==1,"release and a new press can hop off the rail")
    end)
    case(function()
        for _,axis in ipairs({-1,1}) do
            local w=fixture()
            w.step(true,false)
            local seen,controls=w.step(true,false,axis)
            check(seen.valid and controls.valid,"held stick remains valid on pegs")
            check(controls.force_controls.manual==0 and controls.force_controls.nose_manual==0,
                "a peg grind cannot apply either wheel manual")
        end
    end)
    case(function()
        local w=fixture()
        w.step(true,false)
        local pending=w.step(true,true)
        check(pending.hop and pending.hop.id==1,"the unsubmitted press is local intent")
        local lost=w.step(false,true)
        check(lost.valid and lost.hop==nil,"a fresh loss of peg support cancels unsubmitted intent")
        w.step(true,false)
        local again=w.step(true,true)
        check(again.valid and again.hop and again.hop.id==2,"a later rail uses the next lifetime ID")
    end)
    case(function()
        local w=fixture()
        w.step(false,false)
        local invalid=w.step("yes",false)
        check(not invalid.valid and invalid.issue=="context_unavailable","nonboolean peg evidence is refused")
        local bad=w.mapper:controls(w.context(1,false))
        check(not bad.valid and bad.issue=="invalid_step_context","the force-facing context also refuses malformed support")
    end)
    case(function()
        local w=fixture()
        local prime=w.step(nil,false,nil,true)
        check(prime.valid and prime.active,"legacy callers need no peg field")
        local seen,controls=w.step(nil,true,nil,true)
        check(seen.hop and seen.hop.id==1 and controls.force_controls.hop_event_id==1,
            "ordinary wheel hops retain their input path")
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
