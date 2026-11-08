-- Peg support admits input gestures, never a tyre landing or a manual.
-- These use the real mapper and source chronology with constructed SDK data.
local Mapping=require("./ride_input_mapping")
local Input=require("./input")
local T={}
local function fixture(settings)
    local mapper=Mapping.new(settings)
    local lease,epoch=newproxy(),newproxy()
    local serial,time=100,1000
    local source_epoch="78"
    local last
    local function context(support,wheel,options)
        options=options or {}
        return {grounded=wheel==true,hop_supported=support,focused=options.focused~=false,menu_open=options.menu_open==true,
            rotation_reserved=false,physics_epoch=epoch,h=1/60}
    end
    local function sample(quick,right_y,options)
        options=options or {}
        serial+=1;time+=options.delta_ms or 17
        last={input_ok=true,phase="capturing",generation=1,lease_handle=lease,
            sample={user=0,sequence="77",source_epoch=source_epoch,context_generation="79",
                observation_serial=tostring(serial),observed_ms=tostring(time),packet=serial,
                pad={left_x=options.left_x or 0,left_y=options.left_y or 0,right_x=options.right_x or 0,right_y=right_y or 0,
                    left_trigger=options.left_trigger or 0,right_trigger=options.right_trigger or 0,
                    buttons={a=false,b=options.brake==true,right_stick=quick==true,lb=options.lb==true,rb=options.rb==true}}}}
        return last
    end
    local w={mapper=mapper,context=context}
    function w.step(support,quick,right_y,wheel,options)
        local ctx=context(support,wheel,options)
        return mapper:observe(sample(quick,right_y,options),ctx),mapper:controls(ctx)
    end
    function w.repeat_sample(support,wheel,options)
        local ctx=context(support,wheel,options)
        return mapper:observe(last,ctx),mapper:controls(ctx)
    end
    function w.change_source() source_epoch=source_epoch=="78" and "80" or "81" end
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
    case(function() -- A full flick keeps its gesture kind while an accepted command owns its receipt.
        local w=fixture()
        w.step(true,false,nil,true)
        for _=1,16 do w.step(true,false,-1,true) end
        local seen,controls=w.step(true,false,1,true)
        check(seen.hop and seen.hop.strength==1 and seen.hop.kind=="flick","a fully charged flick is explicitly a flick")
        check(controls.actions.hop_kind=="flick" and controls.force_controls.hop_kind=="flick",
            "the request carries kind from input to the force owner")
        seen.hop.kind="quick"
        check(w.mapper:controls(w.context(true,true)).hop.kind=="flick","returned copies cannot relabel the pending event")
        check(w.mapper:claim_hop(1),"the accepted flick claims its original event")
        w.step(true,false,0,true)
        local suppressed,held=w.step(true,true,0,true)
        check(suppressed.issue=="hop_press_suppressed" and suppressed.hop.kind=="flick",
            "a later R3 edge cannot relabel an accepted flick")
        check(not held.actions.hop_pressed and held.actions.hop_kind=="none" and held.force_controls.hop_kind=="flick",
            "suppressed input intent stays separate from the receipt-owned kind")
        check(w.mapper:retire_hop(1,"accepted"),"the original receipt retires the flick")
        local repeated,after=w.repeat_sample(true)
        check(repeated.hop==nil and after.force_controls.hop_kind=="none","a duplicate held R3 cannot replay as quick after retirement")
        w.step(true,false,0,true)
        local quick=w.step(true,true,0,true)
        check(quick.hop and quick.hop.id==2 and quick.hop.kind=="quick","a distinct R3 press owns a distinct quick-hop event")
    end)
    case(function() -- The existing R3 override wins when a charged flick fires in the same observation.
        local w=fixture()
        w.step(true,false,nil,true)
        for _=1,16 do w.step(true,false,-1,true) end
        local seen,controls=w.step(true,true,1,true)
        check(seen.hop and seen.hop.id==1 and seen.hop.strength==1 and seen.hop.kind=="quick",
            "simultaneous R3 and flick keep one event with R3 priority")
        check(controls.actions.hop_kind=="quick" and controls.force_controls.hop_kind=="quick",
            "the override kind reaches the pending force request")
        check(controls.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,
            "simultaneous quick and flick cannot carry a nose target")
        check(w.mapper:claim_hop(1) and w.mapper:retire_hop(1,"accepted"),"the one event retires normally")
        local held=w.step(true,true,1,true)
        check(held.hop==nil and w.mapper:status().hop_counter==1,"held simultaneous inputs do not repeat")
    end)
    case(function() -- Source changes and refusals cannot carry a kind into a replacement gesture.
        local w=fixture()
        w.step(true,false,nil,true)
        local first=w.step(true,true,nil,true)
        check(first.hop and first.hop.kind=="quick","fixture has unsubmitted quick-hop intent")
        w.change_source()
        local changed,blocked=w.step(true,true,nil,true)
        check(changed.hop==nil and not changed.active and not blocked.valid,"a held press in a replacement source cannot inherit quick-hop intent")
        w.step(true,false,nil,true)
        for _=1,16 do w.step(true,false,-1,true) end
        local flick=w.step(true,false,1,true)
        check(flick.hop and flick.hop.id==2 and flick.hop.kind=="flick","replacement source gets a fresh flick kind and lifetime ID")
        local refused=w.step("invalid",false,nil,true)
        check(not refused.valid and refused.hop==nil,"a refused context clears local intent and its kind")
        check(w.mapper:status().actions.hop_kind=="none","refusal leaves no stale action kind")
    end)
    local function established(settings)
        local w=fixture(settings)
        w.step(false,false,0,true)
        for _=1,8 do w.step(false,false,1,true) end
        return w
    end
    case(function() -- The producer preserves its policy-scaled analog target, not raw stick or a guessed full amount.
        local w=fixture({deadzone=.2,manual_threshold=.3,hop_back_threshold=.8,manual_entry_seconds=.05})
        w.step(false,false,0,true)
        for _=1,2 do
            local seen,controls=w.step(false,false,.76,true)
            check(seen.actions.nose_manual==0 and seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,
                "entry delay cannot arm held analog intent early")
        end
        local seen,controls=w.step(false,false,.76,true)
        check(math.abs(seen.actions.nose_manual-.8)<1e-12 and math.abs(controls.force_controls.nose_manual-.8)<1e-12 and controls.force_controls.nose_manual_held_amount==0,
            "custom settings admit the scaled partial amount through the ordinary grounded channel")
        local projected,air=w.repeat_sample(false,false)
        check(projected.actions.nose_manual==0 and projected.actions.nose_manual_held and math.abs(projected.actions.nose_manual_held_amount-.8)<1e-12,
            "zero-time loss of measured support preserves established analog intent as metadata")
        check(air.force_controls.nose_manual==0 and math.abs(air.force_controls.nose_manual_held_amount-.8)<1e-12,
            "the physical nose channel stays suppressed while the distinct amount reaches its owner")
        projected.actions.nose_manual_held_amount=0
        check(math.abs(w.mapper:controls(w.context(false,false)).force_controls.nose_manual_held_amount-.8)<1e-12,
            "returned action copies cannot change retained producer intent")
        local duplicate,held=w.repeat_sample(false,false)
        check(not duplicate.new_observation and duplicate.hop==nil and math.abs(held.force_controls.nose_manual_held_amount-.8)<1e-12,
            "a duplicate holds the same amount without minting a gesture")
    end)
    case(function()
        local w=fixture()
        w.step(false,false,0,false)
        local seen,controls
        for _=1,8 do seen,controls=w.step(false,false,1,false) end
        check(seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,
            "new forward stick in unsupported air cannot establish nose intent")
        seen,controls=w.step(false,false,0,false,{left_y=1})
        check(seen.actions.air_pitch>0 and seen.actions.nose_manual==0 and seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,
            "left-stick air pitch is a separate channel and cannot become nose intent")
        w=fixture() w.step(false,false,0,true)
        for _=1,20 do w.step(false,false,-.6,true) end
        seen,controls=w.step(false,false,-.6,false)
        check(seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,
            "an established rear manual does not establish a nose amount")
    end)
    case(function()
        for _,change in ipairs({{y=0},{y=-.4},{y=.5},{y=1,options={right_x=.6}},{y=1,options={brake=true}}}) do
            local w=established()
            local _,air=w.step(false,false,1,false)
            check(air.force_controls.nose_manual_held_amount==1,"the disarm fixture begins with admitted nose intent")
            local seen,changed=w.step(false,false,change.y,false,change.options)
            check(seen.actions.nose_manual_held_amount==0 and changed.force_controls.nose_manual_held_amount==0,
                "release, analog change, axis exit or brake clears retained intent")
            seen,changed=w.step(false,false,1,false)
            check(seen.actions.nose_manual_held_amount==0 and changed.force_controls.nose_manual_held_amount==0,
                "returning the stick in air cannot rearm cleared intent")
        end
    end)
    case(function()
        for _,kind in ipairs({"source","gap","focus"}) do
            local w=established()
            local _,air=w.step(false,false,1,false)
            check(air.force_controls.nose_manual_held_amount==1,"the reset fixture begins with admitted intent")
            if kind=="source" then w.change_source() end
            w.step(false,false,1,false,kind=="gap" and {delta_ms=1000} or kind=="focus" and {focused=false} or nil)
            check(w.mapper:status().actions.nose_manual_held_amount==0,"source, time and focus refusals clear cached intent")
            w.step(false,false,1,false)
            check(w.mapper:status().actions.nose_manual_held_amount==0,"a held unprimed input cannot restore refused intent")
        end
    end)
    case(function()
        local w=established()
        local seen,controls=w.step(false,true,1,true)
        check(seen.hop and seen.hop.kind=="quick" and seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,
            "R3 clears nose intent even though the existing held bit may remain")
        seen,controls=w.step(false,true,1,false)
        check(seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,"a held R3 cannot carry the old target into air")
        w=established()
        seen,controls=w.step(false,false,-1,true)
        check(seen.actions.preload>0 and seen.actions.nose_manual_held_amount==0,"starting a flick charge releases the nose amount")
        for _=1,16 do w.step(false,false,-1,true) end
        seen,controls=w.step(false,false,1,true)
        check(seen.hop and seen.hop.kind=="flick" and seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,
            "the flick keeps its own gesture without carrying a nose target")
        seen,controls=w.step(false,false,1,false)
        check(seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,"the popped flick cannot restore a nose amount from air")
        for _,modifier in ipairs({{lb=true},{left_trigger=.5}}) do
            w=established() w.step(false,false,1,false)
            seen,controls=w.step(false,false,1,false,modifier)
            check(seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,"a trick modifier disarms the admitted nose target")
            seen,controls=w.step(false,false,1,false)
            check(seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual_held_amount==0,"releasing a modifier in air does not rearm its old target")
        end
    end)
    case(function()
        local w=fixture() w.step(true,false,0,false)
        local seen,controls
        for _=1,8 do seen,controls=w.step(true,false,1,false) end
        check(seen.actions.nose_manual_held_amount==0 and controls.force_controls.nose_manual==0 and controls.force_controls.nose_manual_held_amount==0,
            "peg input support does not forward a wheel-balance amount")
        w=established() seen,controls=w.step(true,false,1,false)
        check(controls.force_controls.nose_manual==0 and controls.force_controls.nose_manual_held_amount==0,"a transition onto pegs still supplies no wheel-balance channel")
        w=established() w.step(false,false,1,false)
        seen,controls=w.repeat_sample(true,false)
        check(controls.force_controls.nose_manual_held_amount==0 and seen.hop==nil,"a cached peg projection cannot forward retained wheel intent")
        w=established() seen=w.step(false,true,1,true)
        check(w.mapper:claim_hop(seen.hop.id),"the pending-hop fixture claims its actual quick event")
        w.step(false,false,0,true)
        for _=1,8 do w.step(false,false,1,true) end
        seen,controls=w.step(false,false,1,false)
        check(seen.actions.nose_manual_held_amount==1 and controls.hop~=nil and controls.force_controls.nose_manual_held_amount==0,
            "a receipt-owned pending hop blocks forwarding even a newly admitted held amount")
    end)
    case(function()
        local mapper=Input.new()
        local function raw(y) return Input.raw({available=true,focused=true,right_y=y}) end
        mapper:update(raw(0),{grounded=true},1/60)
        for _=1,8 do mapper:update(raw(1),{grounded=true},1/60) end
        local air=mapper:update(raw(1),{grounded=false},1/60)
        check(air.nose_manual_held_amount==1,"the direct producer fixture carries an admitted amount")
        mapper:configure({manual_entry_seconds=.2})
        air=mapper:update(raw(1),{grounded=false},1/60)
        check(not air.active and air.nose_manual_held_amount==0,"reconfiguration resets admitted intent and requires neutral")
        mapper:update(raw(0),{grounded=false},1/60)
        air=mapper:update(raw(1),{grounded=false},1/60)
        check(air.nose_manual_held_amount==0,"a new airborne gesture after configuration cannot inherit an old target")
    end)
    local function rear_established(amount)
        local w=fixture()
        w.step(false,false,0,true)
        local y=-(.12+.88*(.22+(.72-.22)*amount))
        -- The full rear band is entered from an existing manual, beyond the hop threshold.
        for _=1,8 do w.step(false,false,amount==1 and -.7 or y,true) end
        if amount==1 then y=-.8;w.step(false,false,y,true) end
        return w,y
    end
    case(function()
        local w=fixture({deadzone=.2,manual_threshold=.3,hop_back_threshold=.8,manual_entry_seconds=.05})
        w.step(false,false,0,true)
        for _=1,2 do
            local seen,controls=w.step(false,false,-.76,true)
            check(seen.actions.manual==0 and seen.actions.manual_held_amount==0 and controls.force_controls.manual_held_amount==0,
                "rear entry delay cannot arm analog retention early")
        end
        local seen,controls=w.step(false,false,-.76,true)
        check(math.abs(seen.actions.manual-.8)<1e-12 and controls.force_controls.manual_held_amount==0,
            "the ordinary rear channel admits the policy-scaled partial amount")
        local projected,air=w.repeat_sample(false,false)
        check(projected.actions.manual==0 and projected.actions.manual_held and math.abs(projected.actions.manual_held_amount-.8)<1e-12,
            "a zero-time loss of measured support retains the admitted rear amount")
        check(air.force_controls.manual==0 and math.abs(air.force_controls.manual_held_amount-.8)<1e-12,
            "rear analog metadata does not enable the suppressed physical channel")
        projected.actions.manual_held_amount=0
        check(math.abs(w.mapper:controls(w.context(false,false)).force_controls.manual_held_amount-.8)<1e-12,
            "returned copies cannot alter admitted rear intent")
        local duplicate,held=w.repeat_sample(false,false)
        check(not duplicate.new_observation and duplicate.hop==nil and math.abs(held.force_controls.manual_held_amount-.8)<1e-12,
            "a cached support projection preserves the same rear amount without a gesture")
    end)
    case(function()
        for _,amount in ipairs({.37,1}) do
            local w,y=rear_established(amount)
            for _=1,3 do
                local seen,air=w.repeat_sample(false,false)
                check(seen.actions.manual==0 and math.abs(air.force_controls.manual_held_amount-amount)<1e-12,
                    "each measured rear dropout retains the same admitted strength")
                local landed,ground=w.repeat_sample(false,true)
                check(math.abs(landed.actions.manual-amount)<1e-12 and ground.force_controls.manual_held_amount==0,
                    "reacquired wheel support restores the ordinary analog rear channel")
                seen,ground=w.step(false,false,y,true)
                check(math.abs(ground.force_controls.manual-amount)<1e-12 and seen.hop==nil,
                    "a fresh held rear report after reacquisition creates no hop")
            end
        end
    end)
    case(function()
        local w=fixture()w.step(false,false,0,false)
        local seen,controls
        for _=1,8 do seen,controls=w.step(false,false,-.4764,false) end
        check(seen.actions.manual_held_amount==0 and controls.force_controls.manual_held_amount==0,
            "a new airborne rear stick cannot seed held rear intent")
        w=established()seen,controls=w.step(false,false,1,false)
        check(seen.actions.manual_held_amount==0 and controls.force_controls.manual_held_amount==0,
            "a held nose manual cannot seed a rear amount")
    end)
    case(function()
        for _,change in ipairs({{y=0},{y=.4},{y=-.6},{y=-.4764,options={right_x=.6}},
            {y=-.4764,options={brake=true}},{y=-.4764,options={lb=true}},{y=-.4764,options={left_trigger=.5}}}) do
            local w,y=rear_established(.37)
            local _,air=w.step(false,false,y,false)
            check(math.abs(air.force_controls.manual_held_amount-.37)<1e-12,"the rear disarm fixture has admitted analog intent")
            local seen,changed=w.step(false,false,change.y,false,change.options)
            check(seen.actions.manual_held_amount==0 and changed.force_controls.manual_held_amount==0,
                "release, changed strength, nose intent, axis exit, brake or modifier disarms rear retention")
            seen,changed=w.step(false,false,y,false)
            check(seen.actions.manual_held_amount==0 and changed.force_controls.manual_held_amount==0,
                "returning to the old airborne rear position cannot rearm it")
        end
    end)
    case(function()
        for _,kind in ipairs({"source","gap","focus"}) do
            local w,y=rear_established(.37)
            local _,air=w.step(false,false,y,false)
            check(math.abs(air.force_controls.manual_held_amount-.37)<1e-12,"the rear reset fixture has admitted analog intent")
            if kind=="source" then w.change_source() end
            w.step(false,false,y,false,kind=="gap" and {delta_ms=1000} or kind=="focus" and {focused=false} or nil)
            check(w.mapper:status().actions.manual_held_amount==0,"source, clock and focus refusals clear rear analog history")
            w.step(false,false,y,false)
            check(w.mapper:status().actions.manual_held_amount==0,"a held refused rear input cannot restore old history")
        end
    end)
    case(function()
        local w,y=rear_established(.37)
        local seen,controls=w.step(false,true,y,true)
        check(seen.hop and seen.hop.kind=="quick" and seen.actions.manual_held_amount==0 and controls.force_controls.manual_held_amount==0,
            "R3 owns the rear manual pop and clears retained rear intent")
        seen,controls=w.step(false,true,y,false)
        check(seen.actions.manual_held_amount==0 and controls.force_controls.manual_held_amount==0,"held R3 cannot retain an old rear target")
        w,y=rear_established(.37)
        seen,controls=w.step(false,false,-1,true)
        check(seen.actions.preload>0 and seen.actions.manual_held_amount==0,"charging a rear flick is distinct from the admitted held amount")
        for _=1,16 do w.step(false,false,-1,true) end
        seen,controls=w.step(false,false,1,true)
        check(seen.hop and seen.hop.kind=="flick" and seen.actions.manual_held_amount==0 and controls.force_controls.manual_held_amount==0,
            "the popped flick cannot carry rear analog retention")
        w,y=rear_established(.37)w.step(false,false,y,false)
        w.step(false,false,0,false)
        seen,controls=w.step(false,false,-1,false,{lb=true})
        check(seen.actions.movement==34 and seen.actions.manual_held_amount==0 and controls.force_controls.manual_held_amount==0,
            "a new airborne trick gesture cannot restore the old rear target")
    end)
    case(function()
        local w,y=rear_established(.37)
        local seen,controls=w.step(true,false,y,false)
        check(controls.force_controls.manual==0 and controls.force_controls.manual_held_amount==0,
            "peg input support supplies no retained rear wheel-balance authority")
        w,y=rear_established(.37)w.step(false,false,y,false)
        seen,controls=w.repeat_sample(true,false)
        check(controls.force_controls.manual_held_amount==0 and seen.hop==nil,"a cached peg projection cannot forward rear retention")
        w,y=rear_established(.37)seen=w.step(false,true,y,true)
        check(w.mapper:claim_hop(seen.hop.id),"the rear pending-hop fixture owns its actual quick event")
        w.step(false,false,0,true)
        for _=1,8 do w.step(false,false,y,true) end
        seen,controls=w.step(false,false,y,false)
        check(math.abs(seen.actions.manual_held_amount-.37)<1e-12 and controls.hop~=nil and controls.force_controls.manual_held_amount==0,
            "receipt-owned hop intent blocks forwarding a newly established rear amount")
    end)
    case(function()
        local mapper=Input.new()
        local function raw(y)return Input.raw({available=true,focused=true,right_y=y})end
        mapper:update(raw(0),{grounded=true},1/60)
        for _=1,8 do mapper:update(raw(-.4764),{grounded=true},1/60) end
        local air=mapper:update(raw(-.4764),{grounded=false},1/60)
        check(math.abs(air.manual_held_amount-.37)<1e-12,"the direct producer retains an admitted partial rear amount")
        mapper:configure({manual_entry_seconds=.2})
        air=mapper:update(raw(-.4764),{grounded=false},1/60)
        check(not air.active and air.manual_held_amount==0,"configuration clears rear history and requires neutral")
        mapper:update(raw(0),{grounded=false},1/60)
        air=mapper:update(raw(-.4764),{grounded=false},1/60)
        check(air.manual_held_amount==0,"a new airborne rear gesture after configuration inherits no amount")
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
