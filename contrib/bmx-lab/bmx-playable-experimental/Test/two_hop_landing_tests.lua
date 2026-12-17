-- Two intentional hops through the existing delayed-command model on a flat
-- authored plane. No SDK/native receipt or collision result is fabricated.
local Stage=require("./force_stage")
local Forces=require("./forces")
local Mapping=require("./ride_input_mapping")
local InFlight=require("./ride_inflight")
local World=require("./sim_world")
local M=require("./force_math")
local Tests={}
function Tests.run()
    local n=0
    local function check(ok,why)n+=1;assert(ok,why)end
    local h,tuning=Forces.native_seconds,Forces.tuning()
    local terrain,stage,mapper=World.terrain.flat(),Stage.new(),Mapping.new()
    local body,wheels=World.place(terrain,{speed=2})
    local lease=newproxy() -- Constructed source identity, never a native lease.
    local function contacts(measured,ground)
        local samples={}
        local forward=M.turn(M.normalized(measured.orientation),{0,0,1})
        for i,hub in ipairs(World.hubs(measured))do
            local status,point,normal=World.ray(ground or terrain,hub,World.wheel_radius+stage.tuning.wheel_probe_extra)
            local basis=status=="hit" and M.basis(normal,forward)
            if basis then
                samples[i]={contact={status="hit",point=point,normal=basis.normal,forward=basis.forward,
                    surface_velocity={0,0,0}},separation=M.dot(M.sub(hub,point),basis.normal)-World.wheel_radius,
                    wheel_center=M.copy(hub),wheel_radius=World.wheel_radius,
                    verified_plane=false,balance_normal_available=false}
            else samples[i]={contact={status=status=="clear" and "clear" or "unavailable"}}end
        end
        return samples
    end
    local function supported(measured,samples)
        local a=Forces.eligible_support(measured,samples[1],.005,tuning.maximum_penetration)
        local b=Forces.eligible_support(measured,samples[2],.005,tuning.maximum_penetration)
        return a or b,a and b
    end
    local function frame(serial,press)
        local buttons={}
        for _,key in ipairs({"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"})do buttons[key]=false end
        buttons.right_stick=press
        return {input_ok=true,lease_handle=lease,generation=1,sample={user=0,sequence="1",source_epoch="2",context_generation="3",
            observation_serial=tostring(serial),observed_ms=tostring(1000+math.floor((serial-1)*h*1000+.5)),packet=serial,
            pad={left_x=0,left_y=0,right_x=0,right_y=0,left_trigger=0,right_trigger=0,playstation=false,buttons=buttons}}}
    end
    local initial=contacts(body)
    check(supported(body,initial),"fixture starts on actual analytic support")
    local prime=mapper:observe(frame(1,false),{grounded=true,focused=true,menu_open=false,rotation_reserved=false})
    check(prime.valid and prime.active,"actual neutral source observation primes Mapping")
    local previous,integrated_hop,air_snapshot,land_snapshot
    local commands,applications,claims,retirements=0,0,0,0
    local first_air,second_air=false,false
    local first_stable,second_stable=0,0
    local release_step,second_press_step,finished_step
    for step=1,400 do
        if integrated_hop then
            check(mapper:retire_hop(integrated_hop,"accepted"),"exact local command disposition retires its integrated hop")
            integrated_hop=nil;retirements+=1
        end
        local samples=contacts(body)
        local grounded,both=supported(body,samples)
        if applications==1 and not second_press_step then
            if not grounded then first_air=true end
            if first_air and both and math.abs(body.linear_velocity[2])<=.4 then first_stable+=1 else first_stable=0 end
            if first_stable>=10 and not release_step then
                release_step=step
                land_snapshot={body=M.copy(body),wheels=M.copy(wheels),samples=M.copy(samples)}
            end
            if release_step and step-release_step>=10 and first_stable>=10 then second_press_step=step end
        elseif applications==2 then
            if not grounded then second_air=true end
            if second_air and both and math.abs(body.linear_velocity[2])<=.4 then second_stable+=1 else second_stable=0 end
        end
        -- The flight body is taken at the top of the first hop. The .61 m full hop never takes the wheels past the
        -- .75 m landing rays, so neither is ever clear; at the top both rays hit the road about .6 m below the tyres.
        -- (The 1 m hop's wheels went past them, and the body was taken once both rays were clear.)
        if first_air and not air_snapshot and not grounded and body.linear_velocity[2]<=0 then
            air_snapshot={body=M.copy(body),wheels=M.copy(wheels),samples=M.copy(samples)}
        end
        -- Hold the first press through actual landing, then observe ten fresh
        -- released samples before the distinct second press. Hold that too.
        local press=second_press_step~=nil or (release_step==nil and step>=8)
        local row=mapper:observe(frame(step+1,press),{grounded=grounded,focused=true,menu_open=false,rotation_reserved=false})
        check(row.valid and row.active,"actual Mapping observation refused at step"..step..":"..tostring(row.issue))
        local controls=mapper:controls({physics_epoch=newproxy(),h=h,grounded=grounded,rotation_reserved=false})
        check(controls.valid and controls.submission_allowed,"actual held controls refused at step"..step)
        if commands==1 and not second_press_step then
            check(mapper:status().hop_counter==1,"held R3 through flight/landing cannot mint another event")
        end
        local inflight={}
        if previous then
            local command={age=1,force=previous.force,torque=previous.torque}
            if previous.hop_applied then command.impulse=previous.hop_impulse;command.impulse_id=previous.hop_event_id end
            inflight[1]=command
        end
        local forecast,folded=InFlight.fold(h,tuning.gravity,inflight,body,samples)
        check(forecast~=nil,"original accepted-command fold refused at step"..step..":"..tostring(folded))
        check(stage:admit_measured(body),"original measured envelope refused at step"..step)
        local model,candidate=stage:preview(h,forecast,wheels,folded,controls.force_controls)
        check(model.valid,"actual Stage refused at step"..step..":"..tostring(model.issue))
        check(model.contact_scale==1 and M.length(model.force)<=6000 and M.length(model.torque)<=2000,
            "original force/torque caps and unclamped contact result remain")
        -- This is a constructed accepted-command boundary. It grants no SDK
        -- authority and is deliberately distinct from delayed model integration.
        stage:_adopt(candidate)
        if model.hop_applied then
            commands+=1
            check(controls.hop and model.hop_event_id==commands and model.hop_event_id==controls.hop.id,
                "each actual fresh R3 edge owns the next exact hop identity")
            check(controls.hop.kind=="quick" and controls.force_controls.hop_kind=="quick" and model.hop_kind=="quick",
                "the exact R3 event keeps its kind through mapping, stage preview and adoption")
            check(math.abs(M.length(model.hop_impulse)-body.mass*tuning.hop_delta_speed)<1e-6,
                "hop keeps the original mass-scaled impulse")
            check(mapper:claim_hop(model.hop_event_id),"exact locally accepted hop becomes receipt-owned")
            claims+=1
        end
        local applied=previous or {force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
        body=World.integrate(body,applied,tuning.gravity,h)
        if applied.hop_applied then applications+=1;integrated_hop=applied.hop_event_id end
        previous=model;wheels=model.wheels
        if second_stable>=10 then finished_step=step;break end
    end
    check(finished_step~=nil and first_air and second_air and first_stable>=10 and second_stable>=10,
        "both actual model ground-air-ground cycles finish within the original400-step bound")
    check(release_step and second_press_step and second_press_step-release_step>=10,
        "second hop follows actual landing and fresh released input rather than an automatic held-button replay")
    check(commands==2 and applications==2 and claims==2 and retirements==2 and integrated_hop==nil,
        "exactly two distinct commanded, delayed-integrated and retired hops")
    local status=mapper:status()
    check(status.hop_counter==2 and status.pending_hop==nil and status.last_retired.event.id==2,
        "no third held-button hop or unretired intent remains after the second landing")
    check(air_snapshot and land_snapshot,"separate actual flight and stable-landing bodies were observed")
    -- Preserve the ordinary kernel's intentional policy: an event presented in
    -- air is consumed in that accepted candidate and cannot spring on landing.
    local raw=Forces.new()
    local air,candidate=raw:preview(h,air_snapshot.body,air_snapshot.wheels,air_snapshot.samples,{hop_event_id=9,hop_strength=1})
    check(air.valid and not air.grounded and not air.hop_applied,"actual flight body at the top of the hop cannot hop")
    check(raw:consumed_hop_event_id()==0 and candidate:consumed_hop_event_id()==9,"preview consumes only candidate history")
    raw:_adopt(candidate)
    local landed=raw:preview(h,land_snapshot.body,land_snapshot.wheels,land_snapshot.samples,{hop_event_id=9,hop_strength=1})
    check(landed.valid and landed.grounded and not landed.hop_applied and M.length(landed.hop_impulse)==0,
        "consumed airborne ID remains suppressed on actual model landing")

    -- The manual on the right stick, through the actual Mapping: constructed pad frames a native step apart.
    local Input=require("./input")
    local function pad_frame(serial,pad)
        local buttons={}
        for _,key in ipairs({"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"})do buttons[key]=false end
        buttons.right_stick=pad.r3==true;buttons.lb=pad.lb==true
        return {input_ok=true,lease_handle=lease,generation=1,sample={user=0,sequence="1",source_epoch="2",context_generation="3",
            observation_serial=tostring(serial),observed_ms=tostring(1000+math.floor((serial-1)*h*1000+.5)),packet=serial,
            pad={left_x=pad.left_x or 0,left_y=pad.left_y or 0,right_x=0,right_y=pad.right_y or 0,left_trigger=0,right_trigger=0,
                playstation=false,buttons=buttons}}}
    end
    -- A fresh Mapping primed on a neutral pad. step(pad, grounded) observes one frame and returns its force
    -- controls and actions; a hop it mints is retired at once, as an accepted command would be, unless keep is
    -- given (its command not yet owned), and the hop itself comes fourth.
    local function driver()
        local mapping,serial,hops=Mapping.new(),1,0
        local primed=mapping:observe(pad_frame(serial,{}),{grounded=true,focused=true,menu_open=false,rotation_reserved=false})
        check(primed.valid and primed.active,"a neutral pad primes the manual's Mapping")
        local d={mapping=mapping}
        function d.step(pad,grounded,keep)
            if grounded==nil then grounded=true end
            serial+=1
            local row=mapping:observe(pad_frame(serial,pad),{grounded=grounded,focused=true,menu_open=false,rotation_reserved=false})
            check(row.valid,"the manual's pad frame is observed: "..tostring(row.issue))
            local c=mapping:controls({physics_epoch=newproxy(),h=h,grounded=grounded,rotation_reserved=false})
            check(c.valid and c.submission_allowed,"the manual's controls are sent: "..tostring(c.issue))
            local hop=c.hop
            if hop and not keep then hops+=1;check(mapping:retire_hop(hop.id,"accepted"),"the hop is retired") end
            return c.force_controls,c.actions,hop~=nil,hop
        end
        function d.hops() return hops end
        return d
    end
    local band=.4918 -- right_y -.53 after the .12 dead zone: (.466-.22)/.50
    do -- Part way back: nothing for the first .10 s, then the manual follows the stick.
        local d=driver()
        local zero,first=0,nil
        for i=1,20 do
            local c=d.step({right_y=-.53})
            if c.manual==0 and not first then zero+=1 elseif not first then first=c.manual end
            if first then check(math.abs(c.manual-band)<.001,"the manual holds at the stick's height: "..c.manual) end
        end
        check(zero==5 and first and math.abs(first-band)<.001,"five steps (under .10 s) of nothing, then the manual: "..zero.." "..tostring(first))
    end
    do -- A flick hop pulls through the band in three frames and sends no manual on the way.
        local d=driver()
        local any=0
        for _,y in ipairs({-.33,-.67,-1,-1,-1,-1,.8,0,0}) do
            local c=d.step({right_y=y})
            if c.manual~=0 or c.nose_manual~=0 then any+=1 end
        end
        check(d.hops()==1 and any==0,"the flick hops and the front was never asked up: "..d.hops().." "..any)
    end
    do -- From an established manual the front stays up through the charge, and the flick sends none.
        local d=driver()
        for _=1,30 do d.step({right_y=-.53}) end
        local held=0
        for _=1,15 do local c=d.step({right_y=-1});if math.abs(c.manual-.6)<1e-9 then held+=1 end end
        check(held==15,"full back from a manual holds the front at .6 while the hop charges: "..held)
        local c,_,hopped=d.step({right_y=.8})
        check(hopped and c.manual==0,"the flick pops it with no manual on that step")
    end
    do -- Eased back into the band without a flick, the manual goes on, through the end of the flick window and after.
        local d=driver()
        for _=1,30 do d.step({right_y=-.53}) end
        for _=1,10 do d.step({right_y=-1}) end
        local kept=0
        for _=1,40 do local c=d.step({right_y=-.53});if math.abs(c.manual-band)<.001 then kept+=1 end end
        check(kept==40 and d.hops()==0,"the manual continues: "..kept)
    end
    do -- A step's flicker of lost support drops the manual for that step only.
        local d=driver()
        for _=1,20 do d.step({right_y=-.53}) end
        local air=d.step({right_y=-.53},false)
        local back=d.step({right_y=-.53},true)
        check(air.manual==0 and math.abs(back.manual-band)<.001,"none in the air, back at once: "..air.manual.." "..back.manual)
        -- The same between two pad frames: Ride's body steps re-project the held pad on the new ground.
        local function held(grounded)
            local c=d.mapping:controls({physics_epoch=newproxy(),h=h,grounded=grounded,rotation_reserved=false})
            check(c.valid,"the held pad is re-projected: "..tostring(c.issue))
            return c.force_controls.manual
        end
        local lost,found=held(false),held(true)
        check(lost==0 and math.abs(found-band)<.001,"with no fresh frame too: "..lost.." "..found)
    end
    do -- Through a step's lost support the stick still holds the manual, for the kernel's walk latch; let go, it holds none.
        local d=driver()
        for _=1,20 do d.step({right_y=-.53}) end
        local air=d.step({right_y=-.53},false)
        check(air.manual==0 and air.manual_held==true,"no manual in the air, but the stick still holds one: "..tostring(air.manual_held))
        check(d.step({right_y=-.53},true).manual_held==true,"and on the ground again")
        local free=d.step({},true)
        check(free.manual==0 and free.manual_held==false,"let go, it holds none: "..tostring(free.manual_held))
        check(d.step({},false).manual_held==false,"nor in the air after")
    end
    do -- R3 from a manual pops at once with no manual; landing with the stick still held goes back into it.
        local d=driver()
        for _=1,20 do d.step({right_y=-.53}) end
        local c,_,hopped=d.step({right_y=-.53,r3=true})
        check(hopped and c.manual==0,"R3 hops with no manual on that step")
        d.step({right_y=-.53})
        for _=1,30 do check(d.step({right_y=-.53},false).manual==0,"no manual in the air") end
        local landed=d.step({right_y=-.53},true)
        check(math.abs(landed.manual-band)<.001,"landing with the stick held lands in the manual at once: "..landed.manual)
    end
    do -- The left stick's air pitch is not sent as a manual.
        local d=driver()
        d.step({},false)
        local c=d.step({left_y=-.8},false)
        check(c.manual==0 and c.nose_manual==0,"no manual from the left stick in the air: "..c.manual)
    end
    do -- After a flick hop the stick back in the middle in the air arms a landing; LB held in the air does not.
        for _,lb in ipairs({false,true}) do
            local d=driver()
            for _,y in ipairs({-1,-1,-1,.8}) do d.step({right_y=y}) end
            for _=1,10 do d.step({lb=lb},false) end
            for _=1,10 do d.step({right_y=-.53,lb=lb},false) end
            local zero,first=0,nil
            for _=1,12 do
                local c=d.step({right_y=-.53},true)
                if c.manual==0 and not first then zero+=1 elseif not first then first=c.manual end
            end
            if lb then check(first==nil,"with LB held in the air, no manual until the stick has been in the middle")
            -- Ten air steps in the band are past the manual's entry, so it is live on the landing step (input.lua
            -- _air_manual); slice 1 waited out the entry again on the ground, five steps of nothing.
            else check(zero==0 and first and math.abs(first-band)<.001,"the manual on the landing step: "..zero.." "..tostring(first)) end
        end
    end
    do -- The forward band writes the nose manual, and the stage passes it as the nose manual.
        local d=driver()
        local c
        for _=1,20 do c=d.step({right_y=.53}) end
        check(c.nose_manual>.4 and c.manual==0,"the forward band is the nose manual: "..c.nose_manual)
        local flat=World.terrain.flat()
        local level=World.place(flat,{speed=4})
        local samples=World.contacts(flat,level,tuning.gravity)
        local model=Stage.new():preview(h,level,Forces.proposed_wheels(),samples,c)
        check(model.valid and model.manual_active==false,"and it lifts no front")
        check(model.nose_manual_active==true,"but the rear, in the nose manual: "..tostring(model.nose_manual_active))
    end
    -- The manual a raw right_y holds, after the .12 dead zone, over the band from .22 to .72.
    local function level(y) return math.min(1,((math.abs(y)-.12)/.88-.22)/.5) end
    do -- Held at the top of the band, an overshoot is not a hop's charge: from a manual the stick goes on to .85 first.
        -- The band ended on the hop's threshold, so three frames at -.80, early in a manual held at -.70, charged a
        -- hop and dropped the front, and with no flick the band gave nothing until the stick was back in the middle.
        local d=driver()
        for _=1,12 do d.step({right_y=-.70}) end
        local over,after=0,0
        for _=1,3 do if d.step({right_y=-.80}).manual==1 then over+=1 end end
        for _=1,40 do if math.abs(d.step({right_y=-.70}).manual-level(-.70))<.001 then after+=1 end end
        check(over==3 and after==40 and d.hops()==0,"the overshoot holds the top manual and the manual goes on: "..over.." "..after)
        for _=1,6 do d.step({right_y=-.95}) end
        local _,_,hopped=d.step({right_y=.8})
        check(hopped and d.hops()==1,"all the way back from a manual still charges a hop")
    end
    do -- Pulled straight to the stop and eased back with no flick, the hop lapses and the stick holds a manual.
        local d=driver()
        for _=1,4 do d.step({right_y=-1}) end
        local first
        for i=1,40 do local c=d.step({right_y=-.70});if not first and c.manual>0 then first=i end end
        check(first and first<=25 and d.hops()==0,"a manual follows the lapsed hop: "..tostring(first))
    end
    do -- The top of the band is the manual's off the ground too: a step's lost support, or a landing, keeps it.
        -- Off the ground any stick at .70 or more was taken for a trick and let the manual go, from raw -.736 up.
        for _,y in ipairs({-.70,-.745}) do
            local d=driver()
            for _=1,20 do d.step({right_y=y}) end
            local air=d.step({right_y=y},false)
            local back=d.step({right_y=y},true)
            check(air.manual==0 and math.abs(back.manual-level(y))<.001,"at "..y.." none in the air, back at once: "..back.manual)
        end
        local d=driver()
        for _=1,20 do d.step({right_y=-.745}) end
        for _=1,30 do d.step({right_y=-.745},false) end
        check(math.abs(d.step({right_y=-.745},true).manual-level(-.745))<.001,"held through a flight it lands back in at once")
    end
    do -- A charge from a manual keeps the front up across a step's lost support, and the flick still hops.
        local d=driver()
        for _=1,30 do d.step({right_y=-.53}) end
        for _=1,5 do d.step({right_y=-1}) end
        check(d.step({right_y=-1},false).manual==0,"no manual in the air")
        local kept=0
        for _=1,5 do if math.abs(d.step({right_y=-1}).manual-.6)<1e-9 then kept+=1 end end
        local c,_,hopped=d.step({right_y=.8})
        check(kept==5 and hopped and c.manual==0,"the charge goes on at .6 and the flick hops: "..kept)
    end
    do -- After the middle, the stick pushed over for a trick still takes the landing's manual away.
        local d=driver()
        for _,y in ipairs({-1,-1,-1,.8}) do d.step({right_y=y}) end
        for _=1,5 do d.step({},false) end
        for _=1,3 do d.step({right_y=-.80},false) end
        local any=false
        for _=1,10 do d.step({right_y=-.53},false) end
        for _=1,12 do if d.step({right_y=-.53},true).manual~=0 then any=true end end
        check(not any,"a trick's push lets the landing manual go until the stick has been in the middle")
    end
    do -- Part way forward: nothing for the first .10 s, then the nose manual follows the stick, and the stick holds it.
        local d=driver()
        local zero,first=0,nil
        for _=1,20 do
            local c=d.step({right_y=.53})
            check(c.manual==0 and c.manual_held==false,"the forward band sends no manual: "..c.manual)
            if c.nose_manual==0 and not first then
                zero+=1
                check(c.nose_manual_held==false,"nothing held while the nose manual is entered: "..tostring(c.nose_manual_held))
            elseif not first then first=c.nose_manual end
            if first then
                check(math.abs(c.nose_manual-band)<.001,"the nose manual holds at the stick's height: "..c.nose_manual)
                check(c.nose_manual_held==true,"and the stick holds it from its first step: "..tostring(c.nose_manual_held))
            end
        end
        check(zero==5 and first and math.abs(first-band)<.001,"five steps (under .10 s) of nothing, then the nose manual: "..zero.." "..tostring(first))
    end
    do -- All the way forward is the nose manual at its highest, and the stick never sends both manuals on one step.
        -- Forward, the band ended where the back one does, so right_y .8 to 1 sent no nose manual.
        for _,row in ipairs({{.72,level(.72)},{.8,1},{.9,1},{1,1}}) do
            local d=driver()
            local c
            for _=1,20 do c=d.step({right_y=row[1]}) end
            check(math.abs(c.nose_manual-row[2])<.001 and c.manual==0 and c.nose_manual_held==true and d.hops()==0,
                string.format("at %.2f the nose manual is %.4f, not %.4f, held %s, %d hops",row[1],c.nose_manual,row[2],
                    tostring(c.nose_manual_held),d.hops()))
        end
        local sweep={}
        for k=-20,20 do sweep[#sweep+1]=k*.05 end
        for k=19,-20,-1 do sweep[#sweep+1]=k*.05 end
        for _,toggle in ipairs({false,true}) do
            local d=driver()
            local both,count,grounded=0,0,true
            for _,y in ipairs(sweep) do
                for _=1,3 do
                    count+=1
                    if toggle and count%7==0 then grounded=not grounded end
                    local c=d.step({right_y=y},grounded)
                    if c.manual>0 and c.nose_manual>0 then both+=1 end
                end
            end
            check(both==0,"never both manuals on one step"..(toggle and " with the ground coming and going" or "")..": "..both)
        end
    end
    do -- Pulled from a nose manual to full back, the hop charges with no manual on either wheel, and the flick hops.
        -- The charge carried the nose manual as a rear one: a rear manual of .6 on every charge step, the front lifted.
        local function charge(d,label)
            local sent,held=0,0
            for _=1,5 do
                local c=d.step({right_y=-1})
                if c.manual~=0 or c.nose_manual~=0 then sent+=1 end
                if c.nose_manual_held~=false then held+=1 end
            end
            local c,_,hopped=d.step({right_y=.8})
            check(sent==0 and held==0 and hopped and c.manual==0 and c.nose_manual==0,
                string.format("%s: %d of 5 charge steps sent a manual, %d still held the nose manual, hopped %s",
                    label,sent,held,tostring(hopped)))
        end
        local d=driver()
        for _=1,30 do d.step({right_y=.53}) end
        charge(d,"from a nose manual")
        d=driver()
        for _=1,20 do d.step({right_y=.53}) end
        for _=1,20 do d.step({right_y=.53},false) end
        for _=1,30 do d.step({right_y=.53}) end
        charge(d,"from a nose manual landed in")
    end
    do -- Held through a flight the stick still holds the nose manual, and the first step down is back in it.
        local d=driver()
        for _=1,20 do d.step({right_y=.53}) end
        for _=1,30 do
            local c=d.step({right_y=.53},false)
            check(c.nose_manual==0 and c.nose_manual_held==true,
                "no nose manual in the air, but the stick still holds one: "..c.nose_manual.." "..tostring(c.nose_manual_held))
        end
        local landed=d.step({right_y=.53},true)
        check(math.abs(landed.nose_manual-band)<.001 and landed.nose_manual_held==true,
            "the first step down sends the nose manual at once: "..landed.nose_manual)
    end
    do -- R3 from a nose manual pops at once with none that step, the stick still holding it, and lands back in it.
        local d=driver()
        for _=1,20 do d.step({right_y=.53}) end
        local c,_,hopped=d.step({right_y=.53,r3=true})
        check(hopped and c.nose_manual==0 and c.manual==0 and c.nose_manual_held==true,
            "R3 hops with no nose manual on that step and the stick still holds it: "..c.nose_manual.." "..tostring(c.nose_manual_held))
        d.step({right_y=.53})
        for _=1,30 do d.step({right_y=.53},false) end
        check(math.abs(d.step({right_y=.53},true).nose_manual-band)<.001,"landing with the stick held lands in the nose manual at once")
    end
    do -- A trick's push in the air, or LB held there, lets the nose manual go: none on landing, and none held.
        local d=driver()
        for _=1,3 do d.step({}) end
        for _=1,5 do d.step({},false) end
        for _=1,3 do d.step({right_y=.9},false) end
        for _=1,10 do d.step({right_y=.53},false) end
        local any,held=0,0
        for _=1,12 do
            local c=d.step({right_y=.53},true)
            if c.nose_manual~=0 then any+=1 end
            if c.nose_manual_held~=false then held+=1 end
        end
        check(any==0 and held==0,"after a trick's push no nose manual on landing: "..any.." sent, "..held.." held")
        d=driver()
        for _=1,20 do d.step({right_y=.53}) end
        d.step({right_y=.53},false)
        local c=d.step({right_y=.53,lb=true},false)
        check(c.nose_manual_held==false,"LB in the air lets the stick's nose manual go: "..tostring(c.nose_manual_held))
        any=0
        for _=1,12 do if d.step({right_y=.53},true).nose_manual~=0 then any+=1 end end
        check(any==0,"and the landing goes into none until the stick has been in the middle: "..any)
    end
    do -- sim_world's copy of the mapping sends the same manual and the same hold, on the ground and in the air.
        for _,y in ipairs({-.53,.53}) do
            for _,grounded in ipairs({true,false}) do
                local d=driver()
                local c,actions
                -- The forward row is held on the ground first, so in the air the stick still holds its nose manual.
                for i=1,20 do c,actions=d.step({right_y=y,left_y=-.8},grounded or y>0 and i<20) end
                local raw=Input.raw({available=true,left_y=-.8,right_y=y})
                local copy=World.controls(d.mapping._settings,actions,raw,nil,grounded,false)
                local where=(y>0 and "forward " or "back ")..(grounded and "on the ground" or "in the air")
                check(copy.manual==c.manual and copy.nose_manual==c.nose_manual and copy.manual_held==c.manual_held
                    and copy.nose_manual_held==c.nose_manual_held and copy.air_yaw==c.air_yaw,
                    "World.controls matches Mapping "..where..": "..copy.manual.." "..c.manual.." "..tostring(copy.nose_manual_held))
                if y>0 then check(c.nose_manual_held==true,"the forward row holds the nose manual "..where..": "..tostring(c.nose_manual_held)) end
            end
        end
    end
    do -- The left stick turns the bike in the air only once it is armed (input.lua air_turn_wind_seconds).
        -- ground: {steps, left_x} rows on the ground after a second in the middle; air: the left_x of each step in
        -- the air. Returns the air_yaw Mapping sends on each air step.
        local function air_turn(ground,air)
            local d=driver()
            for _=1,60 do d.step({},true) end
            for _,row in ipairs(ground) do for _=1,row[1] do d.step({left_x=row[2]},true) end end
            local out={}
            for i,x in ipairs(air) do
                local c=d.step({left_x=x},false)
                out[i]=c.air_yaw
                if x~=0 and c.air_yaw~=0 then check(c.air_yaw==c.steer,"an armed turn asks what the stick steers: "..c.air_yaw.." "..c.steer) end
            end
            return out
        end
        local function all(values,first,last,test) for i=first,last do if not test(values[i]) then return false end end return true end
        local function list(values) local out={} for i,v in ipairs(values) do out[i]=string.format("%.2f",v) end return table.concat(out," ") end
        local function zero(v) return v==0 end
        local function full(v) return v>.99 end
        local d=driver()
        local c
        for _=1,30 do c=d.step({left_x=1},true) end
        check(c.air_yaw==0 and c.steer>.99,"on the ground the stick steers and asks no air turn: "..c.air_yaw)
        local popped=air_turn({{15,1}},{1,1,1,1,1})
        check(all(popped,1,5,full),"pushed a quarter second before take-off, the stick turns the bike from the first step: "..list(popped))
        local middle=air_turn({},{0,0,1,1,1})
        check(all(middle,1,2,zero) and all(middle,3,5,full),"in the middle at take-off, pushed in the air, it turns the bike: "..list(middle))
        local carved=air_turn({{60,1}},{1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1})
        check(all(carved,1,20,zero),"held a second through a corner into the hop, it asks no turn, as before: "..list(carved))
        local wound=air_turn({{24,1}},{1,1,1,1,1})
        check(all(wound,1,5,zero),"held 0.4 s, past the wind-up, it asks none either: "..list(wound))
        local recentred=air_turn({{60,1}},{1,1,0,0,1,1,1})
        check(all(recentred,1,4,zero) and all(recentred,5,7,full),"back to the middle in the air and out again, it turns: "..list(recentred))
        local crossed=air_turn({{60,1}},{1,1,-1,-1,-1})
        check(all(crossed,1,2,zero) and all(crossed,3,5,function(v) return v<-.99 end),
            "crossed straight to the other side in the air, it turns that way at once: "..list(crossed))
        local pushed=air_turn({{60,.5}},{.5,.5,.8,.8,1,1,.5})
        check(all(pushed,1,4,zero) and all(pushed,5,6,full) and math.abs(pushed[7]-.4318)<.001,
            "a carve held part way and pushed on to full lock in the air turns; pushed a little further it does not: "..list(pushed))
        -- A carve held part way and thrown on to full lock as the rider pops, before the wheels leave, is a fresh push
        -- too; on full lock longer than air_turn_wind_seconds before take-off it is not, nor is a push of less than
        -- air_turn_push. Armed only by the push out of the middle, the carve thrown to full lock turned the bike no
        -- more than its own yaw.
        local thrown=air_turn({{60,.5},{3,1}},{1,1,1,1,1})
        check(all(thrown,1,5,full),"a carve at half the stick thrown to full lock at the pop turns the bike: "..list(thrown))
        local early=air_turn({{60,.5},{24,1}},{1,1,1,1,1})
        check(all(early,1,5,zero),"thrown to full lock 0.4 s before take-off it asks none: "..list(early))
        local nudged=air_turn({{60,.7},{3,1}},{1,1,1,1,1})
        check(all(nudged,1,5,zero),"from 0.7 of the stick on to full lock at the pop it asks none: "..list(nudged))
        local released=air_turn({{15,1}},{1,1,0,0,1})
        check(all(released,1,2,full) and all(released,3,4,zero) and full(released[5]),
            "armed, let go asks none and pushed again turns again: "..list(released))
        -- A wheel touching for a step or two in the air (air_turn_touch_seconds), the top of a kerb or a ramp's lip,
        -- does not end the turn: the stick pushed as the rider popped still turns the bike after it. Three steps on
        -- the ground are a landing, as in the kernel, and the stick held through them, 0.35 s by then, is a carve.
        local function touched(count)
            local t=driver()
            for _=1,60 do t.step({},true) end
            for _=1,15 do t.step({left_x=1},true) end
            for _=1,3 do t.step({left_x=1},false) end
            for _=1,count do t.step({left_x=1},true) end
            local out={}
            for i=1,3 do out[i]=t.step({left_x=1},false).air_yaw end
            return out
        end
        local brief=touched(2)
        check(all(brief,1,3,full),"after a touch of two steps the stick still turns the bike: "..list(brief))
        local landed=touched(3)
        check(all(landed,1,3,zero),"after three steps on the ground, held through them, it asks no turn: "..list(landed))
        -- sim_world sends the same air turn.
        local w=driver()
        local actions
        for _=1,10 do w.step({},true) end
        for _=1,5 do c,actions=w.step({left_x=1},false) end
        local copy=World.controls(w.mapping._settings,actions,Input.raw({available=true,left_x=1}),nil,false,false)
        check(c.air_yaw>.99 and copy.air_yaw==c.air_yaw,"World.controls sends Mapping's air turn: "..copy.air_yaw.." "..c.air_yaw)
        copy=World.controls(d.mapping._settings,select(2,d.step({left_x=1},true)),Input.raw({available=true,left_x=1}),nil,true,false)
        check(copy.air_yaw==0,"and none on the ground: "..copy.air_yaw)
    end
    do -- sim_world enters a manual, and carries one into a hop's charge, on the same step as Mapping.
        -- Mapping times the stick in whole milliseconds, sim_world in native steps of 1/60 s in float32, six of which
        -- come to .0999999940: short of the .10 s entry by more than input.lua allowed, so the offline world entered
        -- a manual a step after the game did, and fifteen fell short of the .25 s carry the same way.
        local function simulated(pads)
            local world=World.new({terrain=terrain,speed=4})
            world:step({}) -- The neutral pad the mapper starts from, as Mapping's prime.
            local out={}
            for i,pad in ipairs(pads) do out[i]=world:step(pad).manual end
            return out
        end
        local function mapped(pads)
            local d=driver()
            local out={}
            for i,pad in ipairs(pads) do out[i]=d.step(pad).manual end
            return out
        end
        local entry,carry={},{}
        for i=1,12 do entry[i]={right_y=-.53} end
        for i=1,20 do carry[i]={right_y=i<=15 and -.53 or -1} end
        for _,row in ipairs({{"entry",entry},{"carry",carry}}) do
            local name,pads=row[1],row[2]
            local sim,game=simulated(pads),mapped(pads)
            for i=1,#pads do
                check(math.abs(sim[i]-game[i])<1e-9,string.format("%s step %d: sim_world sends %.3f where Mapping sends %.3f",name,i,sim[i],game[i]))
            end
        end
    end
    -- A manual at 0.35 held through an R3 hop and pulled in the air to 0.71, with no button, still lands into the
    -- manual: a push that picks no trick does not take the landing away (input.lua _land_trick_armed).
    local trick_cases=0
    -- Raw stick length for a magnitude after the 0.12 dead zone.
    local function raw_of(m) return .12+.88*m end
    do
        trick_cases+=1
        local d=driver()
        for _=1,20 do d.step({right_y=-raw_of(.35)}) end
        local _,_,hopped=d.step({right_y=-raw_of(.35),r3=true})
        check(hopped,"R3 hops from the manual at 0.35")
        for _=1,5 do d.step({right_y=-raw_of(.35)},false) end
        for _=1,10 do d.step({right_y=-raw_of(.71)},false) end
        local landed=d.step({right_y=-raw_of(.71)},true)
        check(landed.manual>0 and math.abs(landed.manual-level(-raw_of(.71)))<.001,
            "pulled to 0.71 in the air with no button, it lands into the manual at once: "..landed.manual)
        -- Ride reads the air trick's counts through Mapping's status: the pull opened a selection that found no
        -- modifier.
        local counts=d.mapping:status().trick_counts
        check(counts and counts.fired==1 and counts.no_modifier==1 and counts.committed==0,
            "Mapping's status carries Input's trick counts: "..(counts and counts.fired.." "..counts.no_modifier or "none"))
    end

    -- The air trick and the flick hop through Input itself, on native steps of 1/60 s. Angles are the right
    -- stick's: 0 forward, 90 right, 180 back, 270 left. Each case is named after the offline case of the trick
    -- brief it covers: c for the brief's numbered cases, g for the guards added to it.
    local catalog=require("./catalog")
    local function rider(settings)
        local m=Input.new(settings)
        local r={m=m}
        -- One step. pad: deg (with mag, the raw length, 1 by default) or x/y for the right stick, and lb, rb, lt, rt
        -- and r3. Returns the actions and the trick picked on the step, or nil.
        function r.step(pad,grounded)
            local x,y=pad.x or 0,pad.y or 0
            if pad.deg then
                local a,mag=math.rad(pad.deg),pad.mag or 1
                x,y=mag*math.sin(a),mag*math.cos(a)
            end
            -- lt and rt are true for a full pull, or a number for part of one.
            local lt=type(pad.lt)=="number" and pad.lt or pad.lt and 1 or 0
            local rt=type(pad.rt)=="number" and pad.rt or pad.rt and 1 or 0
            local a=m:update({available=true,right_x=x,right_y=y,left_shoulder=pad.lb==true,right_shoulder=pad.rb==true,
                left_trigger=lt,right_trigger=rt,quick_hop=pad.r3==true},{grounded=grounded},h)
            return a,a.movement~=catalog.none and a.movement or nil
        end
        function r.ground(pad) return r.step(pad or {},true) end
        function r.air(pad) return r.step(pad or {},false) end
        for _=1,3 do r.ground() end -- neutral on the ground, which lets the mapper start
        return r
    end
    local cases={}
    local function case(name,fn) cases[#cases+1]={name,fn} end
    -- Flies the rows in the air after a take-off step (neutral unless first is given) and returns the picks by
    -- air step (the take-off is step 1, kept too, so a pick there would show).
    local function fly(rows,r,first)
        r=r or rider()
        local picks={}
        local _,id0=r.air(first);picks[1]=id0
        for i,pad in ipairs(rows) do local _,id=r.air(pad);picks[i+1]=id end
        return picks,r
    end
    local function only(picks,step,id)
        for i,v in pairs(picks) do if i~=step and v~=nil then return false end end
        return picks[step]==id
    end
    local function none(picks) return next(picks)==nil end
    local function list(picks)
        local steps,out={},{}
        for i in pairs(picks) do steps[#steps+1]=i end
        table.sort(steps)
        for k,i in ipairs(steps) do out[k]=i..":"..picks[i] end
        return table.concat(out," ")
    end

    case("c1 trick after a flick hop without the centre",function()
        local r=rider()
        for _=1,8 do r.ground({y=-1}) end
        local pop=r.ground({y=1})
        check(pop.hop_pressed and pop.hop_kind=="flick","the flick pops")
        local _,first=r.air({y=1})
        local a,id=r.air({y=-1,lb=true})
        check(first==nil and id==34 and a.handlebar=="left",
            "LB and back on the second air step is a Barspin Left: "..tostring(id).." "..a.handlebar)
    end)
    case("c2 a stick and LB held through take-off never pick",function()
        local r=rider()
        for _=1,10 do r.ground({deg=180,lb=true}) end
        local rows={}
        for i=1,30 do rows[i]={deg=180+20*math.sin(i/3),lb=true} end
        local picks=fly(rows,r,{deg=180,lb=true})
        check(none(picks),"held back with LB from before take-off, drifting 20 degrees, it picks nothing: "..list(picks))
    end)
    case("c3 the forward stick never picks",function()
        local r=rider()
        for _=1,8 do r.ground({y=-1}) end
        r.ground({y=1})
        local rows={}
        for k=0,39 do
            local sweep=({0,10,20,30,40,30,20,10,0,-10,-20,-30,-40,-30,-20,-10})[k%16+1]
            rows[#rows+1]={deg=sweep,lb=k<20,rb=k>=20}
        end
        local picks=fly(rows,r,{deg=0})
        check(none(picks),"forward, swept 40 degrees either way with LB then RB, it picks nothing: "..list(picks))
    end)
    case("c4 eased part way back, the stick picks again",function()
        local rows={{deg=180,lb=true},{deg=180,lb=true},{deg=180,lb=true}}
        for _=1,4 do rows[#rows+1]={deg=180,mag=raw_of(.40)} end
        rows[#rows+1]={deg=180,rb=true}
        local picks=fly(rows)
        check(list(picks)=="2:34 9:44","Barspin Left, eased to 0.40, then RB and full back is a Barspin Right: "..list(picks))
    end)
    case("c5 rolled from back to left with LB, it picks the one hander",function()
        local rows={}
        for i,deg in ipairs({180,200,220,240,260,270,270}) do rows[i]={deg=deg,lb=true} end
        local picks=fly(rows)
        check(picks[2]==34 and picks[6]==36 and list(picks)=="2:34 6:36",
            "one Barspin Left, then a One Hander Left once the stick is in slot 6, and no second Barspin: "..list(picks))
    end)
    case("c6 LB two steps after the stick",function()
        local r=rider()
        r.air()
        local _,k0=r.air({deg=180})
        local _,k1=r.air({deg=180})
        local a,k2=r.air({deg=180,lb=true})
        check(k0==nil and k1==nil and k2==34 and a.handlebar=="left","Barspin Left on LB's step: "..tostring(k2))
    end)
    case("c7 LB five steps after the stick, the stick still out",function()
        local rows={{deg=180},{deg=180},{deg=180},{deg=180},{deg=180},{deg=180,lb=true},{deg=180,lb=true}}
        local picks=fly(rows)
        check(only(picks,7,34),"the press picks on its own step, as a fresh press: "..list(picks))
    end)
    case("c7b the stick let go before LB comes",function()
        local rows={{deg=180},{deg=180,mag=raw_of(.30)}}
        for _=1,10 do rows[#rows+1]={deg=180,mag=raw_of(.30),lb=true} end
        for _=1,5 do rows[#rows+1]={lb=true} end
        local picks=fly(rows)
        check(none(picks),"let go below 0.45 before LB, nothing ever picks: "..list(picks))
    end)
    case("c8 LB let go three steps before the stick",function()
        local rows={{lb=true},{lb=true},{},{},{},{deg=180}}
        local picks=fly(rows)
        check(only(picks,7,34),"LB let go 50 ms before the stick still counts: "..list(picks))
    end)
    case("c9 split triggers make a tailwhip",function()
        local r=rider()
        r.air()
        local seen={}
        for _,pad in ipairs({{lt=true},{lt=true},{deg=90,lt=true},{deg=90,lt=true},{deg=90,lt=true,rt=true},
            {deg=90,lt=true,rt=true},{deg=90,lt=true,rt=true}}) do
            local a,id=r.air(pad)
            seen[#seen+1]=(id or "-")..(a.tailwhip~="none" and a.tailwhip or "")
        end
        local text=table.concat(seen," ")
        check(text=="- - - - 52right - -","LT, the stick right, RT two steps later: a Tailwhip Right, never 66 or 62: "..text)
    end)
    case("c10 a single trigger waits, then the one footer",function()
        local rows={{lt=true},{deg=270,lt=true},{deg=270,lt=true},{deg=270,lt=true},{deg=270,lt=true},{deg=270,lt=true},
            {deg=270,lt=true}}
        local picks=fly(rows)
        check(only(picks,7,66),"nothing for three steps after the crossing, the One Footer Left on the fourth: "..list(picks))
    end)
    case("c11 the snap table",function()
        local sets={{"LB",{lb=true}},{"RB",{rb=true}},{"LT",{lt=true}},{"RT",{rt=true}},{"LT+RT",{lt=true,rt=true}},
            {"LB+RT",{lb=true,rt=true}},{"RB+LT",{rb=true,lt=true}},{"LB+RB",{lb=true,rb=true}}}
        local want={LB={0,0,36,34,34,34,36,0},RB={0,0,42,44,44,44,42,0},LT={0,0,66,66,66,66,66,0},
            RT={0,0,72,72,72,72,72,0},["LT+RT"]={0,0,52,52,54,56,56,0},["LB+RT"]={0,0,0,0,0,0,0,0},
            ["RB+LT"]={0,0,0,0,0,0,0,0},["LB+RB"]={0,0,22,24,24,24,22,0}}
        local angles={0,45,90,131,180,229,270,311}
        local wrong={}
        for _,row in ipairs(sets) do
            for slot=0,7 do
                local rows={}
                for i=1,8 do
                    local pad={deg=i>=2 and angles[slot+1] or nil}
                    for key,value in pairs(row[2]) do pad[key]=value end
                    rows[i]=pad
                end
                local picks=fly(rows)
                local got=0
                for _,v in pairs(picks) do got=v end
                local count=0
                for _ in pairs(picks) do count+=1 end
                if got~=want[row[1]][slot+1] or count>1 then wrong[#wrong+1]=row[1].." slot "..slot.." "..list(picks) end
            end
        end
        check(#wrong==0,"each modifier set and slot picks the brief's trick: "..table.concat(wrong,", "))
    end)
    case("c12 a curved flick reads where it ended up",function()
        local rows={{deg=100},{deg=180},{deg=180,lb=true},{deg=180,lb=true}}
        local picks=fly(rows)
        check(only(picks,4,34),"crossed at 100 degrees, back a step later, LB: a Barspin Left, not the one hander: "..list(picks))
    end)
    case("a curved flick spends the push and remembers where it settled",function()
        for _,side in ipairs({-1,1}) do
            local function arc(angles,late)
                local rows={}
                for i,deg in ipairs(angles) do rows[i]={deg=side*deg,lb=not late or i>1} end
                return fly(rows,rider({settle_full_flick=true}))
            end
            local picks=arc({65,70,70,70,90,90,270,270},true)
            check(only(picks,5,36),"the forward start cannot repeat the one hander: "..list(picks))
            picks=arc({110,116,116,109,116,109,100,90,90})
            check(list(picks)=="4:34 8:36","drift stays quiet until the roll reaches the next trick: "..list(picks))
        end
    end)
    case("g1 a held stick drifting into the next slot",function()
        local r=rider()
        for _=1,10 do r.ground({deg=205,lb=true}) end
        local rows={}
        for i=1,10 do rows[i]={deg=205+i,lb=true} end
        for i=11,30 do rows[i]={deg=215,lb=true} end
        local picks=fly(rows,r,{deg=205,lb=true})
        check(none(picks),"held back with LB through take-off, 205 to 215 degrees, it picks nothing: "..list(picks))
    end)
    case("g2 LB pressed in the air with the stick held from take-off",function()
        local r=rider()
        for _=1,10 do r.ground({deg=180}) end
        local rows={}
        for i=1,9 do rows[i]={deg=180} end
        rows[10]={deg=180,lb=true}
        rows[11]={deg=180,lb=true}
        local picks=fly(rows,r,{deg=180})
        check(only(picks,11,34),"the press picks a Barspin Left on its step: "..list(picks))
    end)
    case("g3 g4 LB let go and pressed again, then held",function()
        local rows={{deg=180,lb=true},{deg=180,lb=true},{deg=180},{deg=180},{deg=180},{deg=180,lb=true}}
        for _=1,30 do rows[#rows+1]={deg=180,lb=true} end
        local picks=fly(rows)
        check(list(picks)=="2:34 7:34","a second Barspin Left is sent on the press, and none while both stay held: "..list(picks))
    end)
    case("g5 the Return chord in the air picks nothing",function()
        for _,rest in ipairs({0,.3}) do
            local rows={}
            for _=1,14 do rows[#rows+1]={y=-rest,lb=true} end
            for _=1,14 do rows[#rows+1]={y=-rest,lb=true,rb=true} end
            for _=1,10 do rows[#rows+1]={y=-rest,lb=true,rb=true,r3=true} end
            local picks=fly(rows)
            check(none(picks),"LB, LB+RB, LB+RB+R3 with the right stick at "..rest..": "..list(picks))
        end
    end)
    case("g6 a roll round the rim with LB",function()
        local rows={}
        for i=0,24 do rows[#rows+1]={deg=180+15*i,lb=true} end
        for _=1,5 do rows[#rows+1]={deg=180,lb=true} end
        local picks=fly(rows)
        local forward=false
        for step,_ in pairs(picks) do
            local deg=(rows[step-1].deg)%360
            if deg<67.5 or deg>292.5 then forward=true end
        end
        -- Each pick comes once the stick is 8 degrees past a slot's edge (input.lua SLOT_KEEP_DEGREES).
        check(list(picks)=="2:34 8:36 23:34" and not forward,
            "Barspin Left, One Hander Left, and Barspin Left again on reaching slot 3, nothing forward: "..list(picks))
    end)
    case("g7 a let-go LB is used up by its pick",function()
        local picks=fly({{deg=180,lb=true},{},{},{deg=180},{deg=180},{deg=180},{deg=180},{deg=180}})
        check(only(picks,2,34),"Barspin Left, both let go, full back two steps later with no button: nothing: "..list(picks))
    end)
    case("c23 the flick's strength",function()
        for _,row in ipairs({{8,1},{1,.6},{4,.6}}) do
            local r=rider()
            for _=1,row[1] do r.ground({y=-1}) end
            local a=r.ground({y=1})
            check(a.hop_pressed and a.hop_kind=="flick" and math.abs(a.hop_strength-row[2])<1e-6,
                string.format("back %d steps then forward hops at %.2f, not %.3f",row[1],row[2],a.hop_strength))
        end
    end)
    case("c24 a curved flick pops",function()
        local r=rider()
        for _=1,8 do r.ground({y=-1}) end
        local through=r.ground({x=.5,y=0})
        local a=r.ground({x=.5,y=.87})
        check(not through.hop_pressed and a.hop_pressed and a.hop_kind=="flick","released through x 0.5, it pops")
    end)
    case("c25 a wide sideways stick cancels",function()
        local r=rider()
        for _=1,8 do r.ground({y=-1}) end
        local wide=r.ground({x=.85,y=0})
        local a=r.ground({x=.5,y=.87})
        check(not wide.hop_pressed and not a.hop_pressed,"through x 0.85 the hop is let go")
    end)
    case("counts",function()
        local r=rider()
        local before=r.m:trick_counts()
        check(rawequal(before,r.m:trick_counts()) and table.isfrozen(before),"the same frozen counts while nothing changes")
        r.air()
        for _=1,5 do r.air() end
        check(rawequal(before,r.m:trick_counts()),"a flight with no trick input changes no count and makes no table")
        r.air({deg=180});r.air({deg=180});r.air({deg=180});r.air({deg=180})
        local c=r.m:trick_counts()
        check(c.fired==1 and c.no_modifier==0,"open until the window closes: "..c.fired.." "..c.no_modifier)
        r.air({deg=180})
        c=r.m:trick_counts()
        check(c.no_modifier==1 and c.committed==0,"no modifier, counted once on the fourth step: "..c.no_modifier)
        r.air({deg=180,lb=true})
        c=r.m:trick_counts()
        check(c.fired==2 and c.committed==1,"the press opens and picks: "..c.fired.." "..c.committed)
        r.air({deg=180,lb=true,mag=raw_of(.6)});r.air({deg=180,lb=true})
        c=r.m:trick_counts()
        check(c.held==1 and c.fired==2,"pushed out again from 0.6 without easing back is held: "..c.held)
        r.air({deg=230,lb=true})
        c=r.m:trick_counts()
        check(c.same==1 and c.fired==3,"into the next slot of the same trick: dropped as same: "..c.same)
        r=rider();r.air();r.air({deg=180,lt=true,rb=true})
        for _=1,4 do r.air({deg=180,lt=true,rb=true}) end
        c=r.m:trick_counts()
        check(c.unbuilt==1 and c.committed==0,"RB and LT back is no built trick: "..c.unbuilt)
    end)
    -- The fix pass of slice 1: cases from the reviews, each failing on the coded slice before its fix.
    case("r1 a held stick drifting across the edge of two tricks picks nothing",function()
        for _,row in ipairs({{108,116},{65,70},{245,250},{295,290}}) do
            local r=rider()
            for _=1,10 do r.ground({deg=row[1],lb=true}) end
            local rows={}
            for i=1,8 do rows[i]={deg=row[1]+(row[2]-row[1])*i/8,lb=true} end
            for i=9,30 do rows[i]={deg=row[2],lb=true} end
            local picks=fly(rows,r,{deg=row[1],lb=true})
            check(none(picks),string.format("held with LB through take-off, %d to %d degrees: %s",row[1],row[2],list(picks)))
        end
        local rows={{deg=180,lb=true}}
        for i=1,40 do rows[#rows+1]={deg=i%2==1 and 111 or 114,lb=true} end
        local picks=fly(rows)
        check(list(picks)=="2:34 3:36","a stick wobbling on the 112.5-degree edge picks once on arriving: "..list(picks))
    end)
    case("r2 the second trigger a step after a late first one is a tailwhip",function()
        for _,late in ipairs({3,4}) do
            local rows={}
            for i=0,8 do rows[#rows+1]={deg=90,lt=i>=late,rt=i>=5} end
            local picks=fly(rows)
            check(only(picks,7,52),"the stick right, LT "..late.." steps on, RT on 5: only the Tailwhip Right: "..list(picks))
        end
    end)
    case("r3 a trigger tapped while a selection waits still counts",function()
        local picks=fly({{deg=270,lt=true},{deg=270,lt=true},{deg=270,lt=true},{deg=270},{deg=270},{deg=270}})
        check(only(picks,6,66),"LT for three steps with the stick left is a One Footer Left when the wait ends: "..list(picks))
    end)
    case("r4 a trigger resting near the threshold presses once",function()
        local rows={}
        for i=1,30 do rows[i]={deg=270,lt=i%2==1 and .22 or .18} end
        local picks=fly(rows)
        check(only(picks,6,66),"LT flickering between 0.18 and 0.22 is one press: "..list(picks))
    end)
    case("a spent trigger rolling off cannot turn a foot switch into a double pull",function()
        for _,side in ipairs({-1,1}) do
            local function sweep(rest,spent,back)
                local rows={}
                for k=1,13 do
                    local old=k<=5 and 1 or rest
                    local next_pull=k>=8 and 1 or 0
                    rows[k]={lt=side<0 and old or next_pull,rt=side>0 and old or next_pull,
                        x=spent and k<=5 and side*.88 or k>=8 and not back and -side*.88 or 0,
                        y=back and k>=8 and -.88 or 0}
                end
                return fly(rows)
            end
            local first=side<0 and "6:66 " or "6:72 "
            local whip=side<0 and 52 or 56
            for _,back in ipairs({false,true}) do
                local picks=sweep(.08,true,back)
                check(list(picks)==first..(side<0 and "13:72" or "13:66"),"the other foot takes over: "..list(picks))
                local chord=back and "11:54" or "9:"..whip
                check(list(sweep(.21,true,back))==first..chord,"a held pull still combines")
                check(list(sweep(.08,false,back))==chord,"a pull not yet used still combines")
            end
        end
    end)
    case("a bumper takes over from the opposite foot as the trigger eases off",function()
        for _,side in ipairs({-1,1}) do
            local function sweep(rest,spent)
                local rows={}
                for k=1,14 do
                    local old=k<=5 and 1 or rest
                    rows[k]={lt=side<0 and old or 0,rt=side>0 and old or 0,
                        lb=side>0 and k>=8,rb=side<0 and k>=8,
                        x=spent and k<=5 and side*.88 or k>=8 and -side*.88 or 0}
                end
                return fly(rows)
            end
            local first=side<0 and "6:66" or "6:72"
            local linked=first..(side<0 and " 9:42" or " 9:36")
            for _,rest in ipairs({.04,.08,.19,.2}) do
                local picks=sweep(rest,true)
                check(list(picks)==linked,"fading trigger should allow a one-hander: "..list(picks))
            end
            check(list(sweep(.21,true))==first,"an active cross chord keeps its meaning")
            check(none(sweep(.08,false)),"a trigger that has not picked yet can still form a chord")
        end
    end)
    case("a spent crankflip chord cannot pick the next trick during trigger release",function()
        for _,side in ipairs({-1,1}) do
            local function picks(rest,after,delay)
                local rows={}
                for i=1,22 do
                    local next_on=i>=14+delay
                    local pressure=i<=4 and 1 or rest
                    local foot=next_on and after=="foot"
                    local hand=next_on and after=="hand"
                    rows[i]={x=i>=14 and side*.88 or 0,y=i<=4 and -.88 or 0,
                        lt=foot and side<0 and 1 or pressure,rt=foot and side>0 and 1 or pressure,
                        lb=hand and side<0,rb=hand and side>0}
                end
                return list(fly(rows))
            end
            for _,rest in ipairs({.08,.19,.20}) do
                for delay=1,3 do
                    local plain=picks(rest,"none",delay)
                    check(plain=="4:54","no fresh modifier should mean no second pick: "..plain)
                    local hand=picks(rest,"hand",delay)
                    check(hand=="4:54 "..(15+delay)..(side<0 and ":36" or ":42"),"delayed hand: "..hand)
                    local foot=picks(rest,"foot",delay)
                    check(foot=="4:54 19"..(side<0 and ":66" or ":72"),"delayed foot: "..foot)
                end
            end
            for _,held in ipairs({.21,1}) do
                local picks_held=picks(held,"none",1)
                check(picks_held=="4:54 15"..(side<0 and ":56" or ":52"),"a held chord still whips: "..picks_held)
            end
        end
    end)
    case("r5 LB pressed with the stick part way out, then the stick on out",function()
        local part={deg=180,mag=raw_of(.6)}
        local picks=fly({{deg=180,mag=raw_of(.6),lb=true},{deg=180,lb=true},{deg=180,lb=true}},nil,part)
        check(only(picks,3,34),"from 0.6 at take-off, LB and then full back is a Barspin Left: "..list(picks))
        local rows={}
        for i=1,7 do rows[i]={deg=180,mag=raw_of(.6),lb=true} end
        for _=1,5 do rows[#rows+1]={deg=180,lb=true} end
        picks=fly(rows,nil,part)
        check(none(picks),"the stick going out .12 s after the press is the held stick's, not the press's: "..list(picks))
    end)
    case("r6 a selection open at the landing does not carry into the next flight",function()
        local r=rider()
        r.air();r.air({deg=180});r.air({deg=180})
        -- 0.2 s on the ground: LB pressed on the touch step and taken off with one step later is a press just
        -- before take-off and picks (r6b, input.lua trick_early_seconds).
        for _=1,12 do r.ground({deg=180,lb=true}) end
        local rows={}
        for i=1,8 do rows[i]={deg=180,lb=true} end
        local picks=fly(rows,r,{deg=180,lb=true})
        check(none(picks),"pushed with no button just before a touch, held with LB through the next take-off: "..list(picks))
    end)
    case("r7 a pick on the step the stick comes back takes the landing manual away",function()
        local r=rider()
        local picks=fly({{lt=true},{lt=true},{},{deg=270},{}},r)
        check(only(picks,6,66),"LT let go, the stick left for one step and back: a One Footer Left as it comes back: "..list(picks))
        for _=1,6 do r.air({y=-raw_of(.35)}) end
        local manual=0
        for _=1,12 do manual=math.max(manual,(r.ground({y=-raw_of(.35)})).manual) end
        check(manual==0,"the stick then part way back lands into no manual: "..manual)
    end)
    -- Slice 2, item e: a manual pulled into in the air is live on the touchdown step (input.lua _air_manual).
    -- R3 hop, five neutral air steps, then rows in the air; returns the actions of the first count ground steps.
    local function landing(rows,count,pad)
        local r=rider()
        r.ground({r3=true})
        for _=1,5 do r.air() end
        for _,row in ipairs(rows) do r.air(row) end
        local out={}
        for i=1,count do out[i]=r.ground(pad) end
        return out,r
    end
    local function band_rows(n,y,last)
        local rows={}
        for i=1,n do rows[i]={y=y} end
        if last then for key,value in pairs(last) do rows[n][key]=value end end
        return rows
    end
    case("e1 pulled into the manual for 0.10 s in the air, it is live on the landing step",function()
        local y=-raw_of(.45)
        local out,r=landing(band_rows(6,y),1,{y=y})
        check(math.abs(out[1].manual-level(y))<.001 and out[1].nose_manual==0,"the manual on the first ground step: "..out[1].manual)
        check(r.m:trick_counts().land_manual==1,"counted once: "..r.m:trick_counts().land_manual)
    end)
    case("e2 pulled 4 steps before the touch, it waits on the ground as before",function()
        local y=-raw_of(.45)
        local out,r=landing(band_rows(4,y),6,{y=y})
        local zero=0
        for i=1,5 do if out[i].manual==0 then zero+=1 end end
        check(zero==5 and math.abs(out[6].manual-level(y))<.001,"five ground steps of nothing, the manual on the sixth: "..zero)
        check(r.m:trick_counts().land_manual==0,"no landing manual counted")
    end)
    case("e3 the nose band lands into the nose manual at once",function()
        local y=raw_of(.45)
        local out,r=landing(band_rows(6,y),1,{y=y})
        check(math.abs(out[1].nose_manual-level(y))<.001 and out[1].manual==0,
            "the nose manual on the first ground step: "..out[1].nose_manual)
        check(r.m:trick_counts().land_manual==1,"counted once")
    end)
    case("e4 LB on the last air step takes it away",function()
        local y=-raw_of(.45)
        local out,r=landing(band_rows(6,y,{lb=true}),6,{y=y})
        local any=0
        for i=1,6 do if out[i].manual~=0 or out[i].nose_manual~=0 then any+=1 end end
        check(any==0 and r.m:trick_counts().land_manual==0,"no manual on the first six ground steps: "..any)
    end)
    case("e5 a landing first seen in Mapping's zero-second projection counts once",function()
        -- Ride re-projects the held pad at zero seconds when the body comes down between two pad frames
        -- (ride_input_mapping.lua _held_ground): the landing happens there, and the next frame finds none.
        local d=driver()
        local _,_,hopped=d.step({r3=true})
        check(hopped,"R3 hops")
        for _=1,5 do d.step({},false) end
        for _=1,10 do d.step({right_y=-.53},false) end
        local held=d.mapping:controls({physics_epoch=newproxy(),h=h,grounded=true,rotation_reserved=false})
        check(held.valid and math.abs(held.force_controls.manual-band)<.001,
            "the projection lands into the manual: "..tostring(held.force_controls and held.force_controls.manual))
        local c=d.step({right_y=-.53},true)
        local counts=d.mapping:status().trick_counts
        check(math.abs(c.manual-band)<.001 and counts.land_manual==1,
            "the first real grounded update sends it, counted once: "..c.manual.." "..counts.land_manual)
    end)
    -- Slice 2, item b1: a modifier pressed, or the stick pushed out, up to 0.15 s before take-off picks a trick
    -- (input.lua trick_early_seconds). Each input takes a rider and returns the picks of its last flight.
    local early_inputs={
        b1=function(r)
            r.ground({deg=90,rb=true,r3=true});r.ground({deg=90,rb=true})
            return (fly({{deg=90,rb=true}},r,{deg=90,rb=true}))
        end,
        b2=function(r)
            for _=1,9 do r.ground({deg=180,lb=true}) end
            return (fly({{deg=180,lb=true}},r,{deg=180,lb=true}))
        end,
        b3=function(r)
            for _=1,30 do r.ground({lb=true}) end
            for _=1,3 do r.ground({deg=180,lb=true}) end
            return (fly({{deg=180,lb=true}},r,{deg=180,lb=true}))
        end,
        b4=function(r)
            for _=1,3 do r.ground({deg=90,lt=true}) end
            return (fly({{deg=90,lt=true},{deg=90,lt=true,rt=true},{deg=90,lt=true,rt=true}},r,{deg=90,lt=true}))
        end,
        b4a=function(r)
            for _=1,3 do r.ground({deg=90,lt=true}) end
            return (fly({{deg=90,lt=true,rt=true},{deg=90,lt=true,rt=true}},r,{deg=90,lt=true}))
        end,
        b5=function(r)
            for _=1,6 do r.ground({y=-1}) end
            for _=1,2 do r.ground({y=-1,lb=true}) end
            local pop=r.ground({y=1,lb=true})
            check(pop.hop_pressed and pop.hop_kind=="flick","the flick pops with LB on")
            return (fly({{lb=true},{lb=true},{lb=true},{},{}},r,{y=1,lb=true}))
        end,
        r6b=function(r)
            r.air();r.air({deg=180});r.air({deg=180})
            r.ground({deg=180,lb=true})
            return (fly({{deg=180,lb=true},{deg=180,lb=true}},r,{deg=180,lb=true}))
        end,
    }
    local function early(name,settings)
        local r=rider(settings)
        return early_inputs[name](r),r.m:trick_counts()
    end
    case("b1 RB and the stick put on with R3 pick on the first air step",function()
        local picks,c=early("b1")
        check(only(picks,2,42) and c.early==1 and c.fired==1,"a One Hander Right on the step after take-off: "..list(picks).." "..c.early)
    end)
    case("a chord completed on take-off picks once after the baseline",function()
        -- A press or push one step either side of take-off worked, but the same
        -- edge on take-off was mistaken for a held chord for the whole flight.
        for _,row in ipairs({{34,180,2,{lb=true}},{44,180,2,{rb=true}},{36,90,2,{lb=true}},{42,90,2,{rb=true}},
            {52,90,2,{lt=true,rt=true}},{56,270,2,{lt=true,rt=true}},{54,180,3,{lt=true,rt=true}},
            {66,270,5,{lt=true}},{72,90,5,{rt=true}},{24,180,2,{lb=true,rb=true}},
            {22,90,3,{lb=true,rb=true}},{22,270,3,{lb=true,rb=true}}}) do
            local id,deg,step,buttons=row[1],row[2],row[3],row[4]
            local chord=table.clone(buttons)
            chord.deg=deg
            for _,before in ipairs({{},{deg=deg},buttons}) do
                local r=rider()
                for _=1,20 do r.ground(before) end
                local picks=fly(table.create(12,chord),r,chord)
                local c=r.m:trick_counts()
                check(only(picks,step,id) and c.fired==1 and c.committed==1,
                    string.format("take-off chord %d at %d degrees picks once on step %d, got %s",id,deg,step,list(picks)))
            end
        end
        local chord={deg=90,lb=true,rb=true}
        check(only(fly({{},{}},nil,chord),2,22),"a tapped Invert remembers both shoulders on its opening step")
        check(none(fly({chord,chord,chord},rider({trick_early_seconds=0}),chord)),"the early window can be disabled")
    end)
    case("pressing LB as a manual leaves the ground still allows the next push",function()
        local function push_after(steps)
            local r=rider()
            for _=1,20 do r.ground({y=-.65}) end
            local press={y=-.65,lb=true}
            local rows=table.create(steps-1,press)
            rows[steps],rows[steps+1]={y=-1,lb=true},{y=-1,lb=true}
            return (fly(rows,r,press))
        end
        check(only(push_after(1),2,34),"a full pull after the press picks a Barspin Left")
        check(only(push_after(6),7,34),"the press is still fresh at 100 ms")
        check(none(push_after(7)),"a modifier held past the pre window cannot turn the manual into a trick")
    end)
    case("b2 nine ground steps before take-off still counts",function()
        local picks,c=early("b2")
        check(only(picks,2,34) and c.early==1,"LB and the stick put on 0.15 s before take-off: a Barspin Left: "..list(picks))
    end)
    case("b2ms nine ground steps of Mapping's whole milliseconds before take-off still count",function()
        -- Mapping passes whole milliseconds. The eight ground steps after the press (its own step adds nothing) and
        -- the take-off's 16 ms sum to 0.15000000000000002 s in doubles, over trick_early_seconds: only HELD_SLACK
        -- keeps the press in the window. b2's float 1/60 steps sum to 0.149999991 s and cannot show it.
        local m=Input.new()
        local function step(on,grounded,ms)
            return m:update({available=true,right_y=on and -1 or 0,left_shoulder=on},{grounded=grounded},ms/1000)
        end
        for _=1,3 do step(false,true,17) end
        for _,ms in ipairs({16,17,17,16,17,17,16,17,17}) do step(true,true,ms) end
        step(true,false,16)
        local a=step(true,false,17)
        local c=m:trick_counts()
        check(a.movement==34 and c.early==1,string.format("LB and the stick put on 150 ms before take-off: a Barspin Left: %s, early %d",
            tostring(a.movement),c.early))
    end)
    case("b3 LB held long, the stick pushed 3 steps before take-off",function()
        local picks,c=early("b3")
        check(only(picks,2,34) and c.early==1,"the push is the fresh half: a Barspin Left: "..list(picks))
    end)
    case("b4 LT early with the stick right waits for RT",function()
        local picks,c=early("b4")
        check(only(picks,3,52) and c.early==1,"RT on the third air step: a Tailwhip Right, never 66: "..list(picks))
        picks=early("b4a")
        check(only(picks,2,52),"RT on the second air step: a Tailwhip Right: "..list(picks))
    end)
    case("b5 a flick with LB pressed two steps before the pop picks nothing",function()
        local picks,c=early("b5")
        check(none(picks) and c.early==0 and c.fired==0,"the take-off's stick is forward: "..list(picks))
    end)
    case("r6b LB pressed on a one-step touch, taken off with on the next, picks",function()
        local picks,c=early("r6b")
        check(only(picks,2,34) and c.early==1,"the press on the touch step is fresh: a Barspin Left: "..list(picks))
    end)
    case("b6 the stick pushed early with no modifier opens nothing",function()
        local r=rider()
        for _=1,3 do r.ground({deg=180}) end
        local picks=fly({{deg=180},{deg=180},{deg=180},{deg=180},{deg=180}},r,{deg=180})
        local c=r.m:trick_counts()
        check(none(picks) and c.fired==0 and c.no_modifier==0 and c.early==0,
            "no selection, so no no_modifier count on an ordinary hop: "..c.fired.." "..c.no_modifier)
    end)
    case("b7 a stick and LB held from the air through a short touch are not fresh",function()
        local r=rider()
        local first=fly({{deg=180,lb=true},{deg=180,lb=true}},r)
        check(only(first,2,34),"the first flight's Barspin Left: "..list(first))
        for _=1,3 do r.ground({deg=180,lb=true}) end
        local picks=fly({{deg=180,lb=true},{deg=180,lb=true},{deg=180,lb=true}},r,{deg=180,lb=true})
        check(none(picks) and r.m:trick_counts().early==0,"held through three ground steps, nothing picks: "..list(picks))
    end)
    case("b0 trick_early_seconds 0 picks what slice 1 picked",function()
        local off={trick_early_seconds=0}
        for _,name in ipairs({"b1","b2","b3","b5","r6b"}) do
            local picks,c=early(name,off)
            check(none(picks) and c.early==0,name.." with the rule off picks nothing: "..list(picks))
        end
        -- RT pressed with the stick out is a fresh press in the air, as in slice 1 (c9).
        local picks,c=early("b4",off)
        check(only(picks,3,52) and c.early==0,"b4 with the rule off: only the press's Tailwhip Right: "..list(picks))
        picks,c=early("b4a",off)
        check(only(picks,2,52) and c.early==0,"b4a with the rule off: only the press's Tailwhip Right: "..list(picks))
        -- A take-off first seen at zero seconds (Mapping's held projection): off is off there too, and on, a press of
        -- the last ground step picks (b8: that take-off counts a native step).
        for _,settings in ipairs({off,{}}) do
            local r=rider(settings)
            r.ground({deg=180,lb=true})
            r.m:update_observation({available=true,right_y=-1,left_shoulder=true},{grounded=false},0)
            local _,id=r.air({deg=180,lb=true})
            local want=settings.trick_early_seconds==nil and 34 or nil
            check(id==want and r.m:trick_counts().early==(want and 1 or 0),
                "a take-off seen at zero seconds, the rule "..(want and "on" or "off")..": "..tostring(id))
        end
    end)
    -- Slice 2, item c: R3 pressed in the air no more than 0.10 s before the touch hops on the first grounded update
    -- (input.lua hop_early_seconds). late_press: a full R3 hop, 30 neutral air steps, then R3 (with the press's other
    -- fields) on the air step `before` steps ahead of the touch, then pad on the air steps left; returns the rider.
    local function late_press(before,settings,press,pad)
        local r=rider(settings)
        r.ground({r3=true})
        for _=1,30 do r.air() end
        local first={r3=true}
        for key,value in pairs(press or {}) do first[key]=value end
        r.air(first)
        for _=2,before do r.air(pad) end
        return r
    end
    -- The hops on count ground steps (pad on each), and the early age of the first.
    local function ground_hops(r,count,pad)
        local hops,first=0,nil
        for i=1,count do
            local a=r.ground(pad)
            if a.hop_pressed then hops+=1;first=first or {step=i,a=a} end
        end
        return hops,first
    end
    case("c1 R3 five steps before the touch hops on the first grounded update",function()
        local r=late_press(5)
        local a=r.ground()
        check(a.hop_pressed and a.hop_kind=="quick" and a.hop_strength==1 and a.preload==0 and math.abs(a.hop_early-5*h)<1e-6,
            "the touch step hops, R3 at full strength, 5 steps early: "..tostring(a.hop_pressed).." "..a.hop_early)
        local more=ground_hops(r,10)
        check(more==0 and r.m:trick_counts().hop_early==1,"once: "..more.." more")
    end)
    case("c2 seven steps before the touch it is dropped, six still hops",function()
        local hops=ground_hops(late_press(7),10)
        check(hops==0,"0.117 s before the touch: no hop in 10 ground steps: "..hops)
        local six,first=ground_hops(late_press(6),10)
        check(six==1 and first.step==1,"0.100 s before: the touch step hops: "..six)
    end)
    case("c3 a modifier with the press, while it waits, or at the touch drops it",function()
        local with=ground_hops(late_press(4,nil,{lb=true}),10)
        local r=late_press(3)
        r.air({rt=true});r.air() -- five steps before the touch in all
        local waits=ground_hops(r,10)
        -- LB on at the touch, let go on the next step: no hop then or later (it does not wait for LB).
        r=late_press(4)
        local touch=r.ground({lb=true})
        local after=ground_hops(r,30)
        check(with==0 and waits==0 and not touch.hop_pressed and after==0,
            "LB with R3, RT pressed after it, LB at the touch: "..with.." "..waits.." "..tostring(touch.hop_pressed).." "..after)
    end)
    case("c4 R3 held from the press through 30 ground steps hops once",function()
        local r=late_press(4,nil,{},{r3=true})
        local hops,first=ground_hops(r,30,{r3=true})
        check(hops==1 and first.step==1,"one hop, on the touch step: "..hops)
    end)
    case("c5 a press on the touch step pops there as today, on a kerb's top too",function()
        -- late_press(30): its press is long past the window by the touch.
        local hops,first=ground_hops(late_press(30),1,{r3=true})
        check(hops==1 and first.a.hop_early==0,"R3 on the touch step with no press before it pops at once, not early")
        -- A one-step touch (a kerb's top): R3 on it pops there, and is not kept for the next touch.
        local r=late_press(30)
        local top=r.ground({r3=true})
        for _=1,10 do r.air() end
        local next_touch=ground_hops(r,10)
        check(top.hop_pressed and top.hop_early==0 and next_touch==0,"the kerb's top pops, nothing at the next touch: "..next_touch)
        -- R3 just before a one-step touch: its one chance is the touch; it is not kept for the next one.
        r=late_press(3)
        top=r.ground()
        for _=1,10 do r.air() end
        next_touch=ground_hops(r,10)
        check(top.hop_pressed and top.hop_early>0 and next_touch==0,"the early hop on the kerb's top only: "..next_touch)
    end)
    case("c6 a landing first seen at zero seconds sends nothing there and hops on the next update",function()
        local r=late_press(5)
        local held=r.m:update_observation({available=true},{grounded=true},0)
        local a=r.ground()
        check(not held.hop_pressed and a.hop_pressed and math.abs(a.hop_early-5*h)<1e-6,
            "the projection sends none, the next update hops: "..tostring(held.hop_pressed).." "..a.hop_early)
        -- Past hop_early_seconds plus 2 steps by its chance, ground time counted, it is dropped.
        r=late_press(7)
        r.m:update_observation({available=true},{grounded=true},0)
        r.m:update({available=true},{grounded=true},3*h)
        check(ground_hops(r,10)==0 and r.m:trick_counts().hop_early==0,"0.10 s at the touch, 0.15 s by its chance: no hop")
    end)
    case("c7 a landing onto pegs drops it, rolled off onto the ground too",function()
        local r=late_press(3)
        local peg=r.m:update({available=true},{grounded=true,peg=true},h)
        for _=1,5 do r.m:update({available=true},{grounded=true,peg=true},h) end
        local hops=ground_hops(r,10)
        check(not peg.hop_pressed and hops==0,"no hop on the pegs or after: "..hops)
    end)
    case("c0 hop_early_seconds 0 behaves as slice 1",function()
        local off={hop_early_seconds=0}
        local hops={ground_hops(late_press(5,off),10),ground_hops(late_press(6,off),10),
            ground_hops(late_press(4,off,{},{r3=true}),30,{r3=true})}
        -- R3 on the last air step, the landing seen at zero seconds: within any slack, so off must be off there too.
        local r=late_press(1,off)
        r.m:update_observation({available=true},{grounded=true},0)
        hops[4]=ground_hops(r,10)
        local pop,first=ground_hops(late_press(30,off),1,{r3=true})
        check(hops[1]+hops[2]+hops[3]+hops[4]==0 and pop==1 and first.a.hop_early==0,
            "no early hop with the rule off, and the touch step's press pops: "..table.concat(hops," ").." "..pop)
    end)
    case("c11 a press in a flight's first 0.10 s is not kept",function()
        -- Off a kicker's lip a wheel can touch its top again a few steps later: R3 pressed 2 steps past the lip popped
        -- there and the bike went over (ride_fall_tests). Late for the take-off, it is not early for a landing.
        local function soon(air_before)
            local r=rider()
            r.ground({r3=true})
            for _=1,air_before do r.air() end
            r.air({r3=true});r.air();r.air()
            return ground_hops(r,10)
        end
        check(soon(2)==0 and soon(5)==1,"on the third air step nothing, on the sixth a hop: "..soon(2).." "..soon(5))
    end)
    case("c9 the pending hop carries early through Mapping, and an R3 hop none",function()
        local d=driver()
        local _,_,_,first=d.step({r3=true})
        check(first and first.early==0,"R3 on the ground: early 0")
        for _=1,30 do d.step({},false) end
        d.step({r3=true},false)
        for _=1,4 do d.step({},false) end
        local c,_,_,hop=d.step({},true)
        check(hop and hop.kind=="quick" and hop.early>.07 and hop.early<.1 and c.hop_event_id==hop.id,
            "the early hop's event: "..tostring(hop and hop.early))
    end)
    case("c10 R3 again on the touchdown while the early hop is not owned is no conflict",function()
        -- Mapping stops on a second press while a hop waits for its owner (ride_input_mapping.lua hop_pending_conflict).
        -- A rider re-hopping presses R3 again on the touchdown: twice, then once more after letting go.
        local d=driver()
        d.step({r3=true})
        for _=1,30 do d.step({},false) end
        d.step({r3=true},false)
        for _=1,4 do d.step({},false) end
        local _,_,_,hop=d.step({},true,true)
        check(hop and hop.early>0,"the early hop waits for its owner")
        for _,pad in ipairs({{r3=true},{r3=true},{},{r3=true}}) do
            local _,_,_,still=d.step(pad,true,true)
            check(still and still.id==hop.id,"the same hop still waits")
        end
        local status=d.mapping:status()
        check(status.hop_counter==2 and status.valid and status.issue~="hop_pending_conflict",
            "one early hop and no stop: "..status.hop_counter.." "..tostring(status.issue))
        check(d.mapping:retire_hop(hop.id,"accepted"),"its owner retires it")
        d.step({})
        local _,_,hopped=d.step({r3=true})
        check(hopped and d.mapping:status().hop_counter==3,"a fresh press after it hops")
    end)
    -- Step 1 of item c and c8, through the delayed two-step pipeline of the first case: Mapping, the fold, Stage, and a
    -- command integrated on the update after it is made. A full R3 hop from 4 m/s on update 8; press(info) gives R3 on
    -- each later update, info.ground counting the grounded updates since the first flight's touch. Returns the hops
    -- applied (update made, early, rise from the body's height on that update), the touch's update and the mapping.
    -- Round 17 adds to each hop: landing (Mapping's pending hop's grounded update), give (the force controls'
    -- hop_give_back), back (Forces' hop_give_back, m/s), up (the upward speed on the first air sample after it, as
    -- Ride's flight record reads the take-off) and air (its flight's air samples, to the first grounded one).
    -- options: ground (a sim_world-shaped profile), speed (4 by default) and pitch (degrees, nose down negative: the
    -- bike starts on its front wheel, its rear one on the ground above, as astride a step). Part I adds drop: no first
    -- hop, the first flight a roll off the ground's ledge (as slice 3's physics review, probe_thl.lua), and hops[1]
    -- the hop R3 makes after it.
    local function pipeline(press,settings,options)
        options=options or {}
        local first_hops=options.drop and 0 or 1
        local ground_shape=options.ground or terrain
        local stager,mapping=Stage.new(),Mapping.new(settings)
        local b,wh=World.place(ground_shape,{speed=options.speed or 4})
        if options.pitch then
            local a=-math.rad(options.pitch)
            b.orientation={math.sin(a/2),0,0,math.cos(a/2)}
            local hub=M.turn(b.orientation,World.front_hub)
            b.center_of_mass={0,ground_shape.height(hub[3])+World.wheel_radius-hub[2]-.005,0}
        end
        check(mapping:observe(frame(1,false),{grounded=true,focused=true,menu_open=false,rotation_reserved=false}).valid,
            "the pipeline's Mapping primes")
        local prev,integrated,touch,air,ground,hops,refused=nil,nil,nil,false,0,{},{}
        for step=1,240 do
            if integrated then check(mapping:retire_hop(integrated,"accepted"),"the pipeline retires its hop");integrated=nil end
            local samples=contacts(b,ground_shape)
            local grounded=supported(b,samples)
            local flying=hops[#hops]
            if flying and not grounded and step>flying.step then
                flying.up=flying.up or b.linear_velocity[2]
                if not flying.landed then flying.air+=1 end
            elseif flying and grounded and flying.air>0 then flying.landed=true end
            if #hops==first_hops and not grounded then air=true end
            if #hops==first_hops and air and grounded then ground+=1;touch=touch or step end
            local r3=first_hops==1 and step==(options.hop_step or 8)
                or #hops==first_hops and press({step=step,ground=ground})==true
            local row=mapping:observe(frame(step+1,r3),{grounded=grounded,focused=true,menu_open=false,rotation_reserved=false})
            check(row.valid,"the pipeline's frame is observed: "..tostring(row.issue))
            local controls=mapping:controls({physics_epoch=newproxy(),h=h,grounded=grounded,rotation_reserved=false})
            check(controls.valid,"the pipeline's controls: "..tostring(controls.issue))
            local inflight={}
            if prev then
                inflight[1]={age=1,force=prev.force,torque=prev.torque}
                if prev.hop_applied then inflight[1].impulse=prev.hop_impulse;inflight[1].impulse_id=prev.hop_event_id end
            end
            local forecast,folded=InFlight.fold(h,tuning.gravity,inflight,b,samples)
            check(forecast~=nil and stager:admit_measured(b),"the pipeline's fold and envelope")
            local model,candidate=stager:preview(h,forecast,wh,folded,controls.force_controls)
            if not model.valid and options.drop then
                -- A drop's landing may come in deeper than Stage admits: that step sends nothing, as the review's probe
                -- did it, and the refusal is returned for the case to place.
                refused[#refused+1]={step=step,issue=model.issue,ground=ground}
                stager:invalidate_continuity()
                model={valid=true,force={0,0,0},torque={0,0,0},hop_impulse={0,0,0},hop_applied=false,wheels=wh}
            else
                check(model.valid,"the pipeline's Stage: "..tostring(model.issue))
                stager:_adopt(candidate)
            end
            if model.hop_applied then
                check(mapping:claim_hop(model.hop_event_id),"the pipeline's hop is owned")
                hops[#hops+1]={step=step,early=controls.hop.early,y=b.center_of_mass[2],top=-math.huge,
                    landing=controls.hop.landing,give=controls.force_controls.hop_give_back,back=model.hop_give_back,air=0}
            end
            local applied=prev or {force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
            b=World.integrate(b,applied,tuning.gravity,h)
            if applied.hop_applied then integrated=applied.hop_event_id end
            local last=hops[#hops]
            if last then last.top=math.max(last.top,b.center_of_mass[2]) end
            prev,wh=model,model.wheels
        end
        for _,hop in ipairs(hops) do hop.rise=hop.top-hop.y end
        return hops,touch,mapping,refused
    end
    case("c8 step 1: a second hop made on the first grounded update rises fully in the delayed pipeline",function()
        -- Measured for the slice 2 decision: from 4 m/s a full hop rises 0.610 m, and a second R3 on the first, second
        -- and third grounded update after its landing 0.527, 0.584 and 0.600 m. sim_world's immediate integration gave
        -- 0.035 m on the first (the brief); this pipeline and the game integrate a command an update later.
        local rises={}
        for k=1,3 do
            local hops=pipeline(function(i) return i.ground==k end)
            check(#hops==2 and hops[1].rise>.59,"the full hop and a second one: "..#hops)
            rises[k]=hops[2].rise
        end
        check(rises[1]>=.5 and rises[2]>=.5 and rises[3]>=.5,
            string.format("the second hop rises %.3f, %.3f and %.3f m",rises[1],rises[2],rises[3]))
    end)
    case("c8 R3 five updates before the touch gives a second full hop, sent on the touch's update",function()
        local _,touch=pipeline(function() return false end)
        check(touch~=nil,"the first flight lands")
        local hops,_,mapping=pipeline(function(i) return i.step==touch-5 end)
        check(#hops==2 and hops[2].step==touch and hops[2].early>.07 and hops[2].early<.1,
            "the early hop is made on the touch's update: "..#hops.." "..tostring(hops[2] and hops[2].step).." "..touch)
        check(hops[2].rise>=.5 and mapping:status().trick_counts.hop_early==1,
            string.format("and rises %.3f m, counted once",hops[2].rise))
    end)
    -- The review of slice 2's input side: the front wheel alone, the landing manual's count, a take-off first seen
    -- at zero seconds, and a landing onto the pegs.
    case("a held R3 can wait one step for a settled pair of tyres",function()
        local held={available=true,quick_hop=true}
        for _,how in ipairs({"settled","release","modifier","front","peg","unconfirmed","expired"}) do
            local r=late_press(3,nil,nil,{r3=true})
            local a=r.m:update(held,{grounded=true,front_only=true},h)
            check(not a.hop_pressed,"never pop from the first front-only touch")
            local pad={available=true,quick_hop=how~="release",left_shoulder=how=="modifier"}
            local b=r.m:update(pad,{grounded=true,front_only=how=="front",peg=how=="peg",
                paired_hop=how~="unconfirmed"},how=="expired" and 3*h or h)
            check(b.hop_pressed==(how=="settled") and (not b.hop_pressed or b.hop_early>0 and b.hop_landing==2),
                "second sample of front-first landing: "..how)
            check(ground_hops(r,8)==0,"no delayed or repeated hop: "..how)
        end
    end)
    case("a fresh R3 on the first wheel replaces an earlier tap",function()
        local r=late_press(3)
        local held={available=true,quick_hop=true}
        local touch=r.m:update(held,{grounded=true,front_only=true},h)
        local pair=r.m:update(held,{grounded=true,paired_hop=true},h)
        check(touch.hop_pressed and touch.hop_early==0,"the fresh ground press takes priority")
        check(not pair.hop_pressed and r.m:trick_counts().hop_early==0,"the old tap cannot pop again")
    end)
    case("c12 the early hop is dropped on the front wheel alone, in Input and through Mapping",function()
        -- Off a 35 degree kicker at 6 m/s the bike comes down nose first on its front wheel, and an early hop sent
        -- there threw it over the bars (ride_fall_tests). The landing on the front wheel alone, then both wheels.
        local r=late_press(3)
        local front=r.m:update({available=true},{grounded=true,front_only=true},h)
        local hops=ground_hops(r,10)
        check(not front.hop_pressed and hops==0 and r.m:trick_counts().hop_early==0,"no hop on the front wheel or after: "..hops)
        -- Both wheels at the touch, seen at zero seconds; the front wheel alone on the update that has the chance.
        r=late_press(3)
        r.m:update_observation({available=true},{grounded=true},0)
        local a=r.m:update({available=true},{grounded=true,front_only=true},h)
        check(not a.hop_pressed and ground_hops(r,10)==0,"the front wheel alone on its chance: no hop")
        -- seen(rows, first, gap, before): a fresh Mapping, a full R3 hop, 30 neutral air steps, R3 on the air step
        -- `before` (4) ahead of the touch; then first(mapping) at the touch, if given, as Ride's controls()
        -- projection; then the rows, each {pad, context}, the first `gap` serials after the last. Returns the hops
        -- minted after the first.
        local function seen(rows,first,gap,before)
            local mapping,serial=Mapping.new(),1
            local function ctx(c)
                local t={grounded=true,focused=true,menu_open=false,rotation_reserved=false}
                for k,v in pairs(c or {}) do t[k]=v end
                return t
            end
            local function obs(pad,c,skip)
                serial+=skip or 1
                return mapping:observe(pad_frame(serial,pad),ctx(c))
            end
            obs({},nil)
            local row=obs({r3=true},nil)
            mapping:retire_hop(row.hop.id,"accepted")
            for _=1,30 do obs({},{grounded=false}) end
            obs({r3=true},{grounded=false})
            for _=2,before or 4 do obs({},{grounded=false}) end
            if first then first(mapping) end
            local count=0
            for i,each in ipairs(rows) do
                local o=obs(each[1],each[2],i==1 and gap or 1)
                if o.hop then count+=1;mapping:retire_hop(o.hop.id,"accepted") end
            end
            return count
        end
        local function rows(pad,c,n) local t={} for i=1,n do t[i]={i==1 and pad or {},c} end return t end
        local function project(c) return function(m)
            m:controls({physics_epoch=newproxy(),h=h,grounded=c.grounded,hop_supported=c.hop_supported,
                front_only=c.front_only,rotation_reserved=false})
        end end
        check(seen(rows({},nil,10))==1,"the plain landing hops once")
        check(seen({{{r3=true},{front_only=true}},{{r3=true},{paired_hop=true}}})==1,
            "a fresh R3 on front contact retires an older tap through Mapping")
        check(seen({{{r3=true},{front_only=true}},{{r3=true},{paired_hop=true}}},nil,nil,1)==1,
            "a continuous R3 across both contacts grants one hop through Mapping")
        check(seen(rows({},{front_only=true},1))==0 and seen(rows({},nil,10),project({grounded=true,front_only=true}))==0,
            "the front wheel alone, observed or projected: none")
        local peg=rows({},{grounded=false,hop_supported=true},3)
        for _=1,8 do peg[#peg+1]={{},nil} end
        check(seen(peg)==0 and seen(rows({},nil,10),project({grounded=false,hop_supported=true}))==0,
            "onto the pegs, observed or projected, then the wheels: none")
        check(seen(rows({lb=true},nil,10),project({grounded=true}))==0,"LB on the update that has the chance: none")
        check(seen(rows({},nil,10),project({grounded=true}),2,6)==1,"0.10 s at the touch, 0.133 s by its chance: one hop")
    end)
    case("c13 a landing manual an R3 hop takes on the touchdown is not counted",function()
        -- land(press, touch, projected): R3 four air steps before the touch (press) or on the touch (touch), the stick
        -- in the manual's band for the last 19 air steps; projected: the landing first seen at zero seconds.
        local function land(press,touch,projected)
            local r=rider()
            r.ground({r3=true})
            for _=1,20 do r.air() end
            for _=1,15 do r.air({y=-.53}) end
            r.air({y=-.53,r3=press})
            for _=1,3 do r.air({y=-.53}) end
            if projected then r.m:update_observation({available=true,right_y=-.53},{grounded=true},0) end
            local a=r.ground({y=-.53,r3=touch})
            return a,r.m:trick_counts()
        end
        local a,c=land(true,false)
        check(a.hop_pressed and c.land_manual==0 and c.hop_early==1,"the early hop takes it: "..c.land_manual)
        a,c=land(true,false,true)
        check(a.hop_pressed and c.land_manual==0 and c.hop_early==1,"seen at zero seconds, the early hop takes it: "..c.land_manual)
        a,c=land(false,true)
        check(a.hop_pressed and c.land_manual==0 and c.hop_early==0,"R3 pressed on the touch takes it: "..c.land_manual)
        a,c=land(false,false)
        check(not a.hop_pressed and a.manual>0 and c.land_manual==1,"with no R3 the manual is counted: "..c.land_manual)
    end)
    case("b8 a take-off first seen at zero seconds counts a native step",function()
        -- Counted as none, LB and the stick put on ten ground steps (0.167 s) before such a take-off still picked.
        local function takeoff(k)
            local r=rider()
            for _=1,k do r.ground({deg=180,lb=true}) end
            r.m:update_observation({available=true,right_y=-1,left_shoulder=true},{grounded=false},0)
            local _,id=r.air({deg=180,lb=true})
            return id,r.m:trick_counts().early
        end
        local nine,e9=takeoff(9)
        local ten,e10=takeoff(10)
        check(nine==34 and e9==1 and ten==nil and e10==0,
            "nine ground steps pick, ten do not, as on a take-off with time: "..tostring(nine).." "..tostring(ten))
    end)
    case("e6 a landing onto the pegs alone makes no landing manual",function()
        local y=-raw_of(.45)
        local r=rider()
        r.ground({r3=true})
        for _=1,5 do r.air() end
        for _=1,6 do r.air({y=y}) end
        local peg=r.m:update({available=true,right_y=y},{grounded=true,peg=true},h)
        local c=r.m:trick_counts()
        check(peg.manual==0 and peg.nose_manual==0 and c.land_manual==0,"no manual on the pegs, none counted: "..peg.manual)
    end)
    -- Round 17, part C and part N, the input side: LT+RT straight back picks the Crankflip (54), LB+RB on the back
    -- three slots the Suicide No Hander (24), with both shoulders down on the step it picks; one shoulder with the
    -- stick out still picks its own trick at once (c11 pins every other cell).
    case("n1 the Crankflip, the No Hander and the Invert turn neither the bars nor the tail",function()
        -- The pad held three air steps: the Crankflip and the Invert pick on the third (part I's CELL_SETTLE_SECONDS,
        -- the Invert's since F3), the No Hander on the first.
        for _,row in ipairs({{{lt=true,rt=true},54,180,3},{{lb=true,rb=true},24,180,1},{{lb=true,rb=true},22,90,3}}) do
            local r=rider()
            r.air()
            local pad={deg=row[3]}
            for key,value in pairs(row[1]) do pad[key]=value end
            local seen={}
            for i=1,3 do
                local a,id=r.air(pad)
                if id then seen[#seen+1]={i,id,a.handlebar,a.tailwhip} end
            end
            local got=seen[1] or {0,0,"",""}
            check(#seen==1 and got[1]==row[4] and got[2]==row[2] and got[3]=="none" and got[4]=="none",
                string.format("%d on step %d: %d on step %d, %s %s, %d picks",row[2],row[4],got[2],got[1],got[3],got[4],#seen))
        end
    end)
    case("n2 the No Hander needs both shoulders down on the step it picks",function()
        -- Both on with the stick, or the stick out first and both pressed on one step: the No Hander at once.
        check(only(fly({{deg=180,lb=true,rb=true}}),2,24),"LB, RB and the stick on one step")
        check(only(fly({{deg=180},{deg=180,lb=true,rb=true}}),3,24),"the stick, then both shoulders on one step")
        check(only(fly({{lb=true,rb=true},{lb=true,rb=true},{deg=150,lb=true,rb=true}}),4,24),
            "both held, the stick in slot 3")
        -- RB let go a step before the stick: within the pre window it would make the set, but it is not down, so
        -- nothing picks, as LB+RB back did before (LB alone still held never picks once the selection has closed).
        local rows={{lb=true,rb=true},{lb=true,rb=true},{lb=true},{deg=180,lb=true}}
        for _=1,8 do rows[#rows+1]={deg=180,lb=true} end
        local picks=fly(rows)
        check(none(picks),"RB let go a step before the stick: nothing: "..list(picks))
        rows={{lb=true,rb=true},{rb=true},{deg=180,rb=true}}
        for _=1,8 do rows[#rows+1]={deg=180,rb=true} end
        picks=fly(rows)
        check(none(picks),"LB let go a step before the stick: nothing: "..list(picks))
    end)
    case("n3 one shoulder with the stick out picks its own trick at once",function()
        check(only(fly({{deg=180,lb=true}}),2,34),"LB and the stick: Barspin Left on the step")
        check(only(fly({{deg=180,rb=true}}),2,44),"RB and the stick: Barspin Right on the step")
        check(only(fly({{deg=270,lb=true}}),2,36),"LB and the stick left: One Hander Left on the step")
        -- The contract's known case: LB a step before RB with the stick already out is a barspin; RB's press then
        -- makes a fresh selection on its own step, which the adapter refuses as busy while the bars turn.
        local picks=fly({{deg=180},{deg=180,lb=true},{deg=180,lb=true,rb=true},{deg=180,lb=true,rb=true}})
        check(picks[3]==34 and list(picks)=="3:34 4:24","LB then RB with the stick out: "..list(picks))
    end)
    case("n4 split triggers with the stick back make a Crankflip",function()
        -- RT's press renews the selection, so the Crankflip's wait (CRANK_SETTLE_SECONDS) runs from RT: its third step.
        local rows={{lt=true},{deg=180,lt=true},{deg=180,lt=true},{deg=180,lt=true,rt=true},{deg=180,lt=true,rt=true},
            {deg=180,lt=true,rt=true},{deg=180,lt=true,rt=true}}
        local picks=fly(rows)
        check(only(picks,7,54),"LT, the stick back, RT two steps later: a Crankflip on RT's third step, never 66: "..list(picks))
        -- The Return chord made in the air with the stick back picks the No Hander (known and accepted, the contract).
        rows={}
        for _=1,3 do rows[#rows+1]={deg=180,lb=true} end
        rows[1]={lb=true}
        rows[#rows+1]={deg=180,lb=true,rb=true}
        rows[#rows+1]={deg=180,lb=true,rb=true,r3=true}
        picks=fly(rows)
        check(picks[5]==24,"LB+RB with the stick back in the air: the No Hander: "..list(picks))
    end)
    -- Part I, the input side: LB+RB with the stick sideways (slot 2 or 6) picks the Invert (22); and the Crankflip and
    -- (F3) the Invert wait CELL_SETTLE_SECONDS (2 steps) so a curved flick through their cells still picks the
    -- neighbour it picked before (F2, F3): held there, the stick picks them on its third step out.
    case("i1 LB+RB sideways is the Invert on the third step, with no bar or tail turn",function()
        for _,row in ipairs({{60,nil},{70,22,3},{90,22,3},{110,22,3},{115,24,1},{180,24,1},{245,24,1},
            {250,22,3},{270,22,3},{290,22,3},{295,nil}}) do
            local r=rider()
            r.air()
            local seen={}
            for i=1,6 do
                local a,id=r.air({deg=row[1],lb=true,rb=true})
                local side=id==22 and row[1]>180 and "left" or nil
                check(a.invert_side==side,string.format("Invert side at %d degrees on step %d",row[1],i))
                if id then seen[#seen+1]=i..":"..id..":"..a.handlebar..":"..a.tailwhip end
            end
            local want=row[2] and {row[3]..":"..row[2]..":none:none"} or {}
            check(table.concat(seen," ")==table.concat(want," "),
                string.format("LB+RB at %d degrees: %s",row[1],table.concat(seen," ")))
        end
        -- The stick first, then both shoulders on one step (the press renews the wait); both held, then the stick.
        local rows={{deg=90}}
        for _=1,5 do rows[#rows+1]={deg=90,lb=true,rb=true} end
        check(only(fly(rows),5,22),"the stick right, then both shoulders on one step: on the press's third step: "..list(fly(rows)))
        rows={{lb=true,rb=true},{lb=true,rb=true}}
        for _=1,5 do rows[#rows+1]={deg=90,lb=true,rb=true} end
        check(only(fly(rows),6,22),"both held, then the stick right: on its third step out: "..list(fly(rows)))
    end)
    case("an Invert uses the side where both shoulders were held, including on a quick tap",function()
        local left,right={deg=270,lb=true,rb=true},{deg=90,lb=true,rb=true}
        local r=rider()
        r.air()
        local start=r.air(left)
        local pick=r.air()
        check(start.invert_side==nil and pick.movement==22 and pick.invert_side=="left",
            "a tapped left Invert keeps its side after the stick returns to centre")
        check(r.air().invert_side==nil,"the side only accompanies the pick")
        -- Sweeping directly across without passing through neutral still changes cells.
        for _,row in ipairs({{left,90},{right,270}}) do
            local picks=fly({row[1],{deg=row[2],lb=true},{}})
            check(none(picks),"a shoulder released crossing to the other side cannot pick there")
        end
        r=rider()
        r.air()
        r.air(right)
        r.air(left)
        pick=r.air()
        check(pick.movement==22 and pick.invert_side=="left","both shoulders held on the new side select that side")
        local back={deg=225,lb=true,rb=true}
        check(only(fly({left,left,back,back}),4,24),"a curved flick through left reaches the No Hander")
    end)
    case("i2 the Invert needs both shoulders down with the stick in its cell",function()
        local rows={{lb=true,rb=true},{lb=true,rb=true},{lb=true},{deg=90,lb=true}}
        for _=1,8 do rows[#rows+1]={deg=90,lb=true} end
        local picks=fly(rows)
        check(none(picks),"RB let go a step before the stick right: nothing, not the Invert nor a One Hander: "..list(picks))
        rows={{lb=true,rb=true},{rb=true},{deg=90,rb=true}}
        for _=1,8 do rows[#rows+1]={deg=90,rb=true} end
        picks=fly(rows)
        check(none(picks),"LB let go a step before the stick right: nothing: "..list(picks))
        -- Let go the same way and the stick then let go too, before the wait ends: still nothing (the latch was never
        -- set, both shoulders never down with the stick out).
        picks=fly({{lb=true,rb=true},{lb=true,rb=true},{lb=true},{deg=90,lb=true},{}})
        check(none(picks),"RB let go a step before a one-step stick: nothing: "..list(picks))
        -- Without the rule (one shoulder let go within the pre window counted), these picked 22: the same chords with
        -- both still down pick it.
        rows={{lb=true,rb=true},{lb=true,rb=true},{lb=true,rb=true}}
        for _=1,5 do rows[#rows+1]={deg=90,lb=true,rb=true} end
        check(only(fly(rows),7,22),"both still down: the Invert on the stick's third step: "..list(fly(rows)))
    end)
    case("i3 one shoulder with the stick right still picks its own trick at once",function()
        check(only(fly({{deg=90,lb=true}}),2,36),"LB and the stick right: One Hander Left on the step")
        check(only(fly({{deg=90,rb=true}}),2,42),"RB and the stick right: One Hander Right on the step")
        -- LB a step before RB with the stick already right is the one hander; RB's press then makes a fresh selection
        -- on its own step, which waits two steps and picks the Invert, refused by the adapter as busy while the pose is
        -- on (as n3 for the No Hander, which does not wait).
        local picks=fly({{deg=90},{deg=90,lb=true},{deg=90,lb=true,rb=true},{deg=90,lb=true,rb=true},
            {deg=90,lb=true,rb=true},{deg=90,lb=true,rb=true}})
        check(list(picks)=="3:36 6:22","LB then RB with the stick right: "..list(picks))
    end)
    case("i4 the Return chord made in the air with the stick right picks the Invert",function()
        -- Known and accepted (part I's contract), as n4 for the No Hander with the stick back. LB and the stick are the
        -- One Hander Left; RB's press opens the Invert's selection, which picks two steps later.
        local rows={{lb=true},{deg=90,lb=true},{deg=90,lb=true},{deg=90,lb=true,rb=true},{deg=90,lb=true,rb=true,r3=true},
            {deg=90,lb=true,rb=true},{deg=90,lb=true,rb=true}}
        local picks=fly(rows)
        check(list(picks)=="3:36 7:22","LB+RB with the stick right in the air: the Invert: "..list(picks))
    end)
    -- Every set at every 15 degrees, chord and stick on together from the step after take-off, as the input picked at
    -- 1ab6e55d (slice 3, before part I): the trick and its air step, '-' for none. LB+RB at 75 to 105 or 255 to 285
    -- degrees picks 22, and LT+RT's back cell picks 54, each on step 4, two steps after
    -- the step the chord and stick are on together (F2, F3). Measured by this case on 1ab6e55d's input.lua.
    local held_1ab6e55d={
        LB="- - - - - 36@2 36@2 36@2 34@2 34@2 34@2 34@2 34@2 34@2 34@2 34@2 34@2 36@2 36@2 36@2 - - - -",
        RB="- - - - - 42@2 42@2 42@2 44@2 44@2 44@2 44@2 44@2 44@2 44@2 44@2 44@2 42@2 42@2 42@2 - - - -",
        LT="- - - - - 66@6 66@6 66@6 66@6 66@6 66@6 66@6 66@6 66@6 66@6 66@6 66@6 66@6 66@6 66@6 - - - -",
        RT="- - - - - 72@6 72@6 72@6 72@6 72@6 72@6 72@6 72@6 72@6 72@6 72@6 72@6 72@6 72@6 72@6 - - - -",
        ["LT+RT"]="- - - - - 52@2 52@2 52@2 52@2 52@2 54@2 54@2 54@2 54@2 54@2 56@2 56@2 56@2 56@2 56@2 - - - -",
        ["LB+RT"]="- - - - - - - - - - - - - - - - - - - - - - - -",
        ["RB+LT"]="- - - - - - - - - - - - - - - - - - - - - - - -",
        ["LB+RB"]="- - - - - - - - 24@2 24@2 24@2 24@2 24@2 24@2 24@2 24@2 24@2 - - - - - - -",
    }
    local function held_picks(set)
        local out={}
        for deg=0,345,15 do
            local rows={}
            for i=1,8 do
                local pad={deg=deg}
                for key,value in pairs(set) do pad[key]=value end
                rows[i]=pad
            end
            local picks=fly(rows)
            local text={}
            for _,step in ipairs((function() local s={} for i in pairs(picks) do s[#s+1]=i end table.sort(s) return s end)()) do
                text[#text+1]=picks[step].."@"..step
            end
            out[#out+1]=#text==0 and "-" or table.concat(text,"+")
        end
        return out
    end
    case("i5 every other cell of every set picks what it picked at 1ab6e55d",function()
        local sets={{"LB",{lb=true}},{"RB",{rb=true}},{"LT",{lt=true}},{"RT",{rt=true}},{"LT+RT",{lt=true,rt=true}},
            {"LB+RT",{lb=true,rt=true}},{"RB+LT",{rb=true,lt=true}},{"LB+RB",{lb=true,rb=true}}}
        local wrong,seen={},{}
        for _,row in ipairs(sets) do
            local got=held_picks(row[2])
            local old=held_1ab6e55d[row[1]] or ""
            local want={}
            for i,cell in ipairs(string.split(old," ")) do
                local deg=(i-1)*15
                if row[1]=="LB+RB" and (deg>=75 and deg<=105 or deg>=255 and deg<=285) and cell=="-" then cell="22@4"
                elseif cell=="54@2" then cell="54@4" end
                want[i]=cell
            end
            seen[#seen+1]=row[1].."="..table.concat(got," ")
            if table.concat(got," ")~=table.concat(want," ") then wrong[#wrong+1]=row[1].."="..table.concat(got," ") end
        end
        check(#wrong==0,"held cells differ: "..table.concat(wrong,"; ").." || all: "..table.concat(seen,"; "))
    end)
    -- F2: the sweep cases of slice 3's review (probe_sweep.lua, LT+RT held, the stick for k steps at the first angle
    -- and then at the second) and what each picked at 7d6fb151 (sweep_old.txt): the Tailwhip on the step the stick
    -- reaches the second angle. The review's step 1 is fly's step 2.
    case("f1 a curved flick through the back cell picks the Tailwhip, as at 7d6fb151",function()
        local sweeps={{180,135,52,"right"},{180,225,56,"left"},{180,90,52,"right"},{180,270,56,"left"},
            {165,140,52,"right"},{195,220,56,"left"},{180,120,52,"right"},{180,240,56,"left"}}
        local wrong={}
        for _,row in ipairs(sweeps) do
            for k=1,2 do
                local r=rider()
                r.air()
                local seen={}
                for i=1,10 do
                    local a,id=r.air({deg=i<=k and row[1] or row[2],lt=true,rt=true})
                    if id then seen[#seen+1]=i..":"..id..(a.tailwhip~="none" and a.tailwhip or "") end
                end
                local want=(k+1)..":"..row[3]..row[4]
                if table.concat(seen," ")~=want then
                    wrong[#wrong+1]=string.format("%d>%d k%d %s, not %s",row[1],row[2],k,table.concat(seen," "),want)
                end
            end
        end
        check(#wrong==0,"the sweep: "..table.concat(wrong,", "))
    end)
    case("f2 the stick held straight back with both triggers picks the Crankflip on its third step out",function()
        local rows={}
        for _=1,8 do rows[#rows+1]={deg=180,lt=true,rt=true} end
        check(only(fly(rows),4,54),"chord and stick together: 54 on the third step, nothing before: "..list(fly(rows)))
        rows={{lt=true,rt=true},{lt=true,rt=true}}
        for _=1,8 do rows[#rows+1]={deg=180,lt=true,rt=true} end
        check(only(fly(rows),6,54),"both triggers held, then the stick: on its third step out: "..list(fly(rows)))
        -- Through Mapping's whole milliseconds, two steps are 33 ms, short of 2/60 s: still the third step, not the fourth.
        local m=Input.new()
        local function step(deg,grounded,ms)
            local a=deg and math.rad(deg)
            return m:update({available=true,right_x=a and math.sin(a) or 0,right_y=a and math.cos(a) or 0,
                left_trigger=1,right_trigger=1},{grounded=grounded},ms/1000)
        end
        for _=1,3 do m:update({available=true},{grounded=true},.017) end
        step(nil,false,17)
        local got={}
        for i,ms in ipairs({16,17,16,17,17}) do got[i]=step(180,false,ms).movement end
        check(got[1]==catalog.none and got[2]==catalog.none and got[3]==54 and got[4]==catalog.none,
            "in 16 and 17 ms steps the Crankflip on the third step out: "..table.concat(got," "))
    end)
    case("f3 the stick let go while the Crankflip waits picks it on the let-go step",function()
        check(only(fly({{deg=180,lt=true,rt=true},{lt=true,rt=true},{lt=true,rt=true},{lt=true,rt=true}}),3,54),
            "out one step, let go with the triggers held: 54 as it is let go")
        check(only(fly({{deg=180,lt=true,rt=true},{},{},{}}),3,54),"out one step, the stick and triggers let go together: 54")
        check(only(fly({{deg=180,lt=true,rt=true},{deg=180,lt=true,rt=true},{lt=true,rt=true},{}}),4,54),
            "out two steps, then let go: 54 as it is let go")
        -- Eased to part way (0.45 to 0.70) the selection is still open, and the wait runs out on the third step.
        check(only(fly({{deg=180,lt=true,rt=true},{deg=180,mag=raw_of(.6),lt=true,rt=true},{deg=180,mag=raw_of(.6),lt=true,rt=true}}),4,54),
            "eased part way: 54 when the wait runs out")
    end)
    case("f4 triggers pressed after the stick wait from the press",function()
        -- The stick out first with no modifier opens a selection; both triggers pressed while it waits renew it, so the
        -- Crankflip comes on the press's third step.
        local rows={{deg=180},{deg=180,lt=true,rt=true}}
        for _=1,6 do rows[#rows+1]={deg=180,lt=true,rt=true} end
        check(only(fly(rows),5,54),"the stick, then both triggers: 54 on the press's third step: "..list(fly(rows)))
        -- Pressed after the stick's selection has closed (on its fifth step with no modifier), the press opens a new one.
        rows={{deg=180},{deg=180},{deg=180},{deg=180},{deg=180},{deg=180,lt=true,rt=true}}
        for _=1,6 do rows[#rows+1]={deg=180,lt=true,rt=true} end
        check(only(fly(rows),9,54),"the stick for five steps, then both triggers: 54 on the press's third step: "..list(fly(rows)))
        -- A single trigger's wait first (LT, the stick back would be a One Footer once it closes), then RT: from RT.
        rows={{deg=180,lt=true},{deg=180,lt=true,rt=true}}
        for _=1,6 do rows[#rows+1]={deg=180,lt=true,rt=true} end
        check(only(fly(rows),5,54),"LT with the stick, RT a step later: 54 on RT's third step, never 66: "..list(fly(rows)))
        -- While it waits the stick may still go on to a Tailwhip cell, and that picks at once.
        rows={{deg=180},{deg=180,lt=true,rt=true},{deg=135,lt=true,rt=true}}
        for _=1,6 do rows[#rows+1]={deg=135,lt=true,rt=true} end
        check(only(fly(rows),4,52),"the press waits, the stick on to 135: the Tailwhip Right there: "..list(fly(rows)))
    end)
    -- The Crankflip's wait is for a selection that may still pick; a slot change back onto the Crankflip just picked
    -- (the same trick) is dropped at once, as for every other trick. review-controls' mutant with the wait ignoring
    -- 'same' passed every case: with both triggers every selecting slot is built, so only a jump through a slot that
    -- does not select (0, 1, 7) comes back to slot 4 with no pick between.
    case("f5 the stick back onto the Crankflip just picked through a cell that picks nothing is dropped as same at once",function()
        local r=rider();r.air()
        local got={}
        for i=1,3 do local _,id=r.air({deg=180,lt=true,rt=true});got[i]=id end
        check(got[1]==nil and got[2]==nil and got[3]==54,"the Crankflip on the third step out")
        local c=r.m:trick_counts()
        local same,committed=c.same,c.committed
        local _,away=r.air({deg=0,lt=true,rt=true})
        check(away==nil and r.m:trick_counts().same==same,"straight forward, slot 0, picks nothing")
        local _,back=r.air({deg=180,lt=true,rt=true})
        c=r.m:trick_counts()
        check(back==nil and c.same==same+1 and c.committed==committed,
            "back in the Crankflip's cell: the same trick, dropped on that very step: same "..c.same-same)
        for _=1,3 do
            local _,id=r.air({deg=180,lt=true,rt=true})
            check(id==nil,"and nothing picks after it")
        end
        c=r.m:trick_counts()
        check(c.same==same+1 and c.committed==committed,"counted once")
    end)
    -- F3: the Invert waits as the Crankflip does. Part I's review (probe_sweep2.lua, LB+RB held, the stick at 90
    -- degrees for k steps and then at the second angle; sw_pkg_1ab6e55d.txt) found eight cases, 'sweep s2 90>180' k1 and
    -- k2 and 'curve s2 90>135' and '90>180' k1 to k3, that picked the No Hander at 1ab6e55d and the Invert, the No
    -- Hander then refused busy, in part I as built. 'sweep' and 'curve' 90>180 are one pad here. The review's step 1 is
    -- this case's step 1 (the step after the take-off). k1 and k2 pick 24 on step k+1 as at 1ab6e55d; k3 keeps the stick
    -- in the cell for three steps, so the Invert picks there and the No Hander after it, as F2's k3 stays the Crankflip.
    case("f6 a curved flick through the Invert's cell picks the No Hander, as at 1ab6e55d",function()
        local wrong={}
        for _,second in ipairs({135,180}) do
            for k=1,3 do
                local r=rider()
                r.air()
                local seen={}
                for i=1,10 do
                    local a,id=r.air({deg=i<=k and 90 or second,lb=true,rb=true})
                    if id then seen[#seen+1]=i..":"..id..(a.handlebar~="none" and a.handlebar or "")..(a.tailwhip~="none" and a.tailwhip or "") end
                end
                local want=k<3 and (k+1)..":24" or "3:22 4:24"
                if table.concat(seen," ")~=want then
                    wrong[#wrong+1]=string.format("90>%d k%d %s, not %s",second,k,table.concat(seen," "),want)
                end
            end
        end
        check(#wrong==0,"the sweep: "..table.concat(wrong,", "))
    end)
    case("f7 the stick held right with both shoulders picks the Invert on its third step out",function()
        local rows={}
        for _=1,8 do rows[#rows+1]={deg=90,lb=true,rb=true} end
        check(only(fly(rows),4,22),"chord and stick together: 22 on the third step, nothing before: "..list(fly(rows)))
        rows={{lb=true,rb=true},{lb=true,rb=true}}
        for _=1,8 do rows[#rows+1]={deg=90,lb=true,rb=true} end
        check(only(fly(rows),6,22),"both shoulders held, then the stick: on its third step out: "..list(fly(rows)))
        -- Through Mapping's whole milliseconds, two steps are 33 ms, short of 2/60 s: still the third step, not the fourth.
        local m=Input.new()
        local function step(deg,grounded,ms)
            local a=deg and math.rad(deg)
            return m:update({available=true,right_x=a and math.sin(a) or 0,right_y=a and math.cos(a) or 0,
                left_shoulder=deg~=nil,right_shoulder=deg~=nil},{grounded=grounded},ms/1000)
        end
        for _=1,3 do m:update({available=true},{grounded=true},.017) end
        step(nil,false,17)
        local got={}
        for i,ms in ipairs({16,17,16,17,17}) do got[i]=step(90,false,ms).movement end
        check(got[1]==catalog.none and got[2]==catalog.none and got[3]==22 and got[4]==catalog.none and got[5]==catalog.none,
            "in 16 and 17 ms steps the Invert on the third step out: "..table.concat(got," "))
    end)
    -- The latch: both shoulders down on a step of the wait with the stick out in the cell is enough, so a short tap of
    -- the whole chord, let go in any order, gets the Invert on the let-go step as the Crankflip's short tap does.
    case("f8 the stick let go while the Invert waits picks it on the let-go step, the shoulders let go or held",function()
        local B={deg=90,lb=true,rb=true}
        for _,row in ipairs({
            {"out one step, the shoulders held as it is let go",{B,{lb=true,rb=true},{lb=true,rb=true}},3},
            {"out one step, the shoulders let go with it",{B,{},{}},3},
            {"out one step, RB let go with it and LB held",{B,{lb=true},{lb=true}},3},
            {"out two steps, the shoulders held as it is let go",{B,B,{lb=true,rb=true},{}},4},
            {"out two steps, the shoulders let go with it",{B,B,{},{}},4},
            {"out two steps, the shoulders let go a step before it",{B,{deg=90},{},{}},4},
            {"out two steps, LB let go a step before it, RB with it",{B,{deg=90,rb=true},{},{}},4},
            -- Eased to part way (0.45 to 0.70) the selection is still open, the shoulders let go, and the wait runs out.
            {"eased part way, the shoulders let go",{B,{deg=90,mag=raw_of(.6)},{deg=90,mag=raw_of(.6)}},4},
        }) do
            local picks=fly(row[2])
            check(only(picks,row[3],22),row[1]..": 22 on step "..row[3]..": "..list(picks))
        end
        -- A shoulder let go before the stick reached the cell never set the latch (i2): the let-go picks nothing.
        local picks=fly({{lb=true,rb=true},{rb=true},{deg=90,rb=true},{}})
        check(none(picks),"LB let go before the stick, the stick let go a step later: nothing: "..list(picks))
        -- Nor does a chord pressed only as the stick comes in: both were never down with the stick out.
        picks=fly({{deg=90},{lb=true,rb=true},{lb=true,rb=true}})
        check(none(picks),"the stick right alone, both shoulders pressed as it is let go: nothing: "..list(picks))
        -- But pressed with the stick eased part way (0.6, still above trick_rearm, the read slot still the Invert's)
        -- they set the latch, and the selection the stick opened picks it on its third step. With the latch set only
        -- past trick_threshold the Invert never came here, let go or held for the rest of the flight, though the same
        -- pads pick the No Hander and the Crankflip (f3-review\probe_b.lua).
        local eased={deg=90,mag=raw_of(.6),lb=true,rb=true}
        for _,row in ipairs({
            {"out one step, then both at 0.6, let go",{{deg=90},eased,{}}},
            {"out one step, then both at 0.6, held",{{deg=90},eased,eased,eased,eased}},
            {"out two steps, then both at 0.6, let go",{{deg=90},{deg=90},eased,{}}},
            {"out two steps, then both at 0.6, held",{{deg=90},{deg=90},eased,eased,eased}},
        }) do
            picks=fly(row[2])
            check(only(picks,4,22),"the stick right alone "..row[1]..": 22 on step 4: "..list(picks))
        end
    end)
    case("f9 the latch is dropped once the stick leaves the Invert's cell",function()
        -- Set on the first step, then the shoulders let go and the stick on to 135: the No Hander's cell needs both
        -- down, so nothing; back at 90 the Invert needs both down again, and the let-go picks nothing.
        local picks=fly({{deg=90,lb=true,rb=true},{deg=135},{deg=90},{}})
        check(none(picks),"out to 135 with the shoulders up and back: nothing: "..list(picks))
        picks=fly({{deg=90,lb=true,rb=true},{deg=135},{deg=90},{deg=90},{deg=90}})
        check(none(picks),"out to 135 with the shoulders up and back, held: nothing: "..list(picks))
        -- With one shoulder still down there too: the No Hander's cell picks nothing, and neither does the way back.
        picks=fly({{deg=90,lb=true,rb=true},{deg=135,lb=true},{deg=90,lb=true},{lb=true}})
        check(none(picks),"out to 135 with LB alone and back: nothing: "..list(picks))
        -- Both down again back in the cell set it again, within the same selection: the Invert when the wait ends.
        picks=fly({{deg=90,lb=true,rb=true},{deg=135},{deg=90,lb=true,rb=true},{}})
        check(only(picks,5,22),"out to 135 and back with both down again: the Invert on the let-go: "..list(picks))
        -- Through 45 degrees, slot 1, which no chord selects: the snap is no built trick there, and the latch is dropped
        -- all the same. f3-review's mutant that cleared it only on a built snap passed every case above and picked the
        -- Invert on the way back with a shoulder up (probe_inv 'A3 latched k1, 45 with lb, back to 90').
        for _,up in ipairs({{"LB alone",{lb=true}},{"no shoulder",{}}}) do
            local away={deg=45,lb=up[2].lb}
            local back={deg=90,lb=up[2].lb}
            picks=fly({{deg=90,lb=true,rb=true},away,back,{}})
            check(none(picks),"out to 45 with "..up[1].." and back, let go: nothing: "..list(picks))
            picks=fly({{deg=90,lb=true,rb=true},away,back,back,back,back})
            check(none(picks),"out to 45 with "..up[1].." and back, held: nothing: "..list(picks))
        end
        -- Both pressed again on the way back is a press, which starts the wait again: the Invert on the let-go, as at 135.
        picks=fly({{deg=90,lb=true,rb=true},{deg=45},{deg=90,lb=true,rb=true},{}})
        check(only(picks,5,22),"out to 45 and back with both pressed again: the Invert on the let-go: "..list(picks))
        -- Both held through 45: the latch is dropped there and set again back in the cell, and the wait has run.
        picks=fly({{deg=90,lb=true,rb=true},{deg=45,lb=true,rb=true},{deg=90,lb=true,rb=true},{deg=90,lb=true,rb=true}})
        check(only(picks,4,22),"out to 45 and back with both held: the Invert when the wait ends: "..list(picks))
    end)
    -- The Invert's wait is for a selection that may still pick; a slot change back onto the Invert just picked through
    -- a slot that picks nothing (slot 1) is dropped as the same trick at once, as f5 for the Crankflip.
    case("f10 the stick back onto the Invert just picked through a cell that picks nothing is dropped as same at once",function()
        local r=rider();r.air()
        local got={}
        for i=1,3 do local _,id=r.air({deg=90,lb=true,rb=true});got[i]=id end
        check(got[1]==nil and got[2]==nil and got[3]==22,"the Invert on the third step out")
        local c=r.m:trick_counts()
        local same,committed=c.same,c.committed
        local _,away=r.air({deg=45,lb=true,rb=true})
        check(away==nil and r.m:trick_counts().same==same,"forward right, slot 1, picks nothing")
        local _,back=r.air({deg=90,lb=true,rb=true})
        c=r.m:trick_counts()
        check(back==nil and c.same==same+1 and c.committed==committed,
            "back in the Invert's cell: the same trick, dropped on that very step: same "..c.same-same)
        for _=1,3 do
            local _,id=r.air({deg=90,lb=true,rb=true})
            check(id==nil,"and nothing picks after it")
        end
        c=r.m:trick_counts()
        check(c.same==same+1 and c.committed==committed,"counted once")
    end)
    -- A latch set in a selection still waiting when the flight ends, or when the source is lost, does not reach the
    -- next selection: there RB let go a step before the stick (i2) still picks nothing.
    case("f11 no latch survives a landing or a lost source",function()
        local late={{lb=true,rb=true},{lb=true,rb=true},{lb=true},{deg=90,lb=true},{deg=90,lb=true},{deg=90,lb=true},
            {deg=90,lb=true},{lb=true}}
        for _,how in ipairs({"landing","lost focus","menu"}) do
            local r=rider()
            r.air()
            local _,id=r.air({deg=90,lb=true,rb=true})
            check(id==nil,how..": the Invert waits")
            if how=="landing" then
                for _=1,3 do r.ground() end
            else
                r.m:update({available=true,focused=how~="lost focus",menu_open=how=="menu"},{grounded=false},h)
                for _=1,3 do r.ground() end
            end
            local picks=fly(late,r)
            check(none(picks),how..": RB let go before the stick in the next flight: nothing: "..list(picks))
        end
        -- Nor one whose selection ended with a pick, or with the same trick dropped, in this flight: the chord pressed
        -- again with RB let go before the stick picks nothing.
        local again={{},{},{lb=true,rb=true},{lb=true},{deg=90,lb=true},{deg=90,lb=true},{deg=90,lb=true},{deg=90,lb=true},{lb=true}}
        local B={deg=90,lb=true,rb=true}
        for _,row in ipairs({{"after a pick",{B,B,B},4},{"after the same trick dropped",{B,B,B,{deg=45,lb=true,rb=true},B},4}}) do
            local rows=table.clone(row[2])
            for _,pad in ipairs(again) do rows[#rows+1]=pad end
            local picks=fly(rows)
            check(only(picks,row[3],22),row[1]..": the Invert once, then nothing: "..list(picks))
        end
    end)
    -- Round 17, part P, the input side: an R3 hop on a landing's first LANDING_GIVE_BACK_UPDATES (8 since part I's
    -- F1, 4 before) grounded updates after a flight of at least 0.10 s is sent with hop_landing, the update's number
    -- (input.lua).
    -- after_flight(air): a full R3 hop from the ground, air steps in the air, returns the rider.
    local function after_flight(air)
        local r=rider()
        local first=r.ground({r3=true})
        check(first.hop_pressed and first.hop_landing==0,"a first R3 hop from rest is no landing hop")
        for _=1,air or 30 do r.air() end
        return r
    end
    case("p1 an R3 hop on grounded updates 1 to 8 after a flight is a landing hop, on 9 and 10 not",function()
        for k=1,10 do
            local r=after_flight()
            for _=1,k-1 do check(not r.ground().hop_pressed,"no hop before the press") end
            local a=r.ground({r3=true})
            check(a.hop_pressed and a.hop_kind=="quick" and a.hop_landing==(k<=8 and k or 0),
                string.format("R3 on grounded update %d: hop_landing %d",k,a.hop_landing))
        end
        -- A flight under 0.10 s (a bump, a kerb's edge) makes none; 0.10 s does.
        local short=after_flight(5).ground({r3=true})
        local enough=after_flight(6).ground({r3=true})
        check(short.hop_pressed and short.hop_landing==0 and enough.hop_landing==1,
            "5 air steps: none, 6: the first update: "..short.hop_landing.." "..enough.hop_landing)
        -- A second landing counts from its own touch.
        local r=after_flight()
        r.ground();r.ground({r3=true})
        for _=1,30 do r.air() end
        r.ground();r.ground()
        local a=r.ground({r3=true})
        check(a.hop_landing==3,"the next landing counts again: "..a.hop_landing)
    end)
    case("p2 a landing seen at zero seconds counts no update, the pegs and a flick make no landing hop",function()
        local r=after_flight()
        r.m:update_observation({available=true},{grounded=true},0)
        local a=r.ground({r3=true})
        check(a.hop_pressed and a.hop_landing==1,"seen at zero seconds, R3 on the next update is its first: "..a.hop_landing)
        r=after_flight()
        r.ground()
        r.m:update_observation({available=true},{grounded=true},0)
        a=r.ground({r3=true})
        check(a.hop_landing==2,"a zero-second projection between updates counts none: "..a.hop_landing)
        r=after_flight()
        a=r.m:update({available=true,quick_hop=true},{grounded=true,peg=true},h)
        check(a.hop_pressed and a.hop_landing==0,"R3 on landing onto the pegs pops with no landing hop")
        r=after_flight()
        r.ground({y=-1})
        a=r.ground({y=1})
        check(a.hop_pressed and a.hop_kind=="flick" and a.hop_landing==0,"a flick on the second update is no landing hop")
        -- The early hop is sent on the first update with time, and is a landing hop's first update too.
        a=late_press(5).ground()
        check(a.hop_pressed and a.hop_early>0 and a.hop_landing==1,"the early hop: "..a.hop_early.." "..a.hop_landing)
    end)
    case("p3 Mapping flags the give-back for an early hop and a landing hop only",function()
        local d=driver()
        local c,_,_,hop=d.step({r3=true})
        check(hop and hop.landing==0 and c.hop_give_back==false,"R3 from rest: no give-back")
        c=d.step({})
        check(c.hop_give_back==false and c.hop_event_id==0,"no hop: false")
        for _=1,30 do d.step({},false) end
        d.step({})
        c,_,_,hop=d.step({r3=true})
        check(hop and hop.landing==2 and c.hop_give_back==true,"R3 on the second grounded update: the give-back")
        for _=1,30 do d.step({},false) end
        for _=1,7 do d.step({}) end
        c,_,_,hop=d.step({r3=true})
        check(hop and hop.landing==8 and c.hop_give_back==true,"R3 on the eighth: the give-back")
        for _=1,30 do d.step({},false) end
        for _=1,8 do d.step({}) end
        c,_,_,hop=d.step({r3=true})
        check(hop and hop.landing==0 and c.hop_give_back==false,"R3 on the ninth: none")
        d.step({r3=true})
        for _=1,30 do d.step({},false) end
        d.step({r3=true},false)
        for _=1,4 do d.step({},false) end
        c,_,_,hop=d.step({},true)
        check(hop and hop.early>0 and c.hop_give_back==true,"the early hop: the give-back")
    end)
    -- Through the delayed pipeline. A flat stand is a 45-step first flight, astride a 0.2 m step (the rear wheel on
    -- the upper level, pitched 12.06 degrees nose down, as in the plaza trials) a 44-step one. Measured here: from
    -- rest the hop takes off at 3.3866 to 3.3867 m/s and rolling at 4 m/s at 3.3811; a give-back hop at 3.3867 (0.26
    -- and 0.52 m/s back on the first update, 0.019 and 0.043 on the fourth, 0.007 and 0.006 on the eighth); on update
    -- 9, with none, 3.3805 and 3.3818, on 10 3.3815 and 3.3826 (on update 5 with none, the window at 4, 3.373 and 3.368).
    local function drop(at,high,length)
        return {height=function(z) local u=math.clamp((z-at)/length,0,1);return high*(1-u*u*(3-2*u)) end,
            slope=function(z) local u=(z-at)/length;if u<=0 or u>=1 then return 0 end;return -high*6*u*(1-u)/length end}
    end
    local astride_pitch=-math.deg(math.asin(.2/math.abs(World.front_hub[3]-World.rear_hub[3])))
    local kinds={{"flat",{speed=0,hop_step=40},45},{"astride",{speed=0,hop_step=40,ground=drop(0,.2,.03),pitch=astride_pitch},44}}
    local function full(up) return up and up>=3.37 and up<=3.40 end
    case("p4 a first hop is as before, and an early hop after a 44- and a 45-step flight takes off fully",function()
        local rolling=pipeline(function() return false end)
        check(rolling[1].air==45 and full(rolling[1].up) and rolling[1].back==0 and rolling[1].give==false,
            string.format("rolling at 4 m/s: %d steps at %.4f m/s, nothing back",rolling[1].air,rolling[1].up or -1))
        for _,kind in ipairs(kinds) do
            local hops,touch=pipeline(function() return false end,nil,kind[2])
            local first=hops[1]
            check(#hops==1 and first.air==kind[3] and full(first.up) and first.back==0 and first.landing==0,
                string.format("%s: the first hop flies %d steps at %.4f m/s",kind[1],first.air,first.up or -1))
            local early=pipeline(function(i) return i.step==touch-5 end,nil,kind[2])
            local second=early[2]
            check(second and second.early>0 and second.give and second.back>.2 and second.back<=1 and full(second.up),
                string.format("%s: the early hop gets %.4f back and takes off at %.4f m/s",kind[1],
                    second and second.back or -1,second and second.up or -1))
        end
    end)
    case("p5 R3 on grounded updates 1 to 8 takes off fully, on updates 9 and 10 with nothing back",function()
        for _,kind in ipairs(kinds) do
            for k=1,10 do
                local hops=pipeline(function(i) return i.ground==k end,nil,kind[2])
                local second=hops[2]
                if k<=8 then
                    check(second and second.landing==k and second.give and second.back>0 and full(second.up),
                        string.format("%s, update %d: %.4f back, %.4f m/s",kind[1],k,second and second.back or -1,second and second.up or -1))
                else
                    check(second and second.landing==0 and not second.give and second.back==0 and second.up>3.37 and second.up<3.39,
                        string.format("%s, update %d: nothing back, %.4f m/s",kind[1],k,second and second.up or -1))
                end
            end
        end
    end)
    case("p6 after a 1 m and a 2 m drop R3 on updates 1 to 8 takes off fully, on update 9 with nothing back",function()
        -- Part I's F1: the landing off a drop takes the fall out more slowly than one from a hop. Rolling off a ledge
        -- at 4 m/s, as slice 3's physics review (probe_thl.lua). Measured here: on updates 1 to 8 3.3735 (1 m, update
        -- 1, the give-back at its 1.0 m/s cap) and 3.3867 to 3.3868 otherwise, 1.0 to 0.023 m/s back after 1 m and 0.90
        -- to 0.013 after 2 m; on update 9 with none 3.3745 and 3.3778; with the window at 4, update 5 took off at 3.076
        -- after 1 m (the review). Each run has one step Stage refuses (penetration_limit), in the air as a tyre passes
        -- the ledge's 5 cm smoothstep, never on the ground or on a hop's step.
        for _,high in ipairs({1,2}) do
            local options={drop=true,speed=4,ground=drop(1.2,high,.05)}
            local none,touch=pipeline(function() return false end,nil,options)
            check(#none==0 and touch~=nil,high.." m: the bike rolls off the ledge and lands with no hop")
            for k=1,9 do
                local hops,_,_,refused=pipeline(function(i) return i.ground==k end,nil,options)
                local hop=hops[1]
                for _,x in ipairs(refused) do
                    check(x.ground==0 and x.step<touch,string.format("%d m, update %d: a step refused at %d (%s), %d updates down",
                        high,k,x.step,tostring(x.issue),x.ground))
                end
                if k<=8 then
                    check(#hops==1 and hop.landing==k and hop.give and hop.back>0 and full(hop.up),
                        string.format("%d m, update %d: %.4f back, %.4f m/s",high,k,hop and hop.back or -1,hop and hop.up or -1))
                else
                    check(#hops==1 and hop.landing==0 and not hop.give and hop.back==0 and hop.up>=3.35,
                        string.format("%d m, update 9: nothing back, %.4f m/s",high,hop and hop.up or -1))
                end
            end
        end
    end)
    for _,row in ipairs(cases) do row[2]();trick_cases+=1 end

    return {cases=4+trick_cases,assertions=n,steps=finished_step,hop_commands=commands,hop_applications=applications,
        first_landing_release_step=release_step,second_press_step=second_press_step,native_actions=0,game_evidence=false}
end
return table.freeze(Tests)
