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
    local function contacts(measured)
        local samples={}
        local forward=M.turn(M.normalized(measured.orientation),{0,0,1})
        for i,hub in ipairs(World.hubs(measured))do
            local status,point,normal=World.ray(terrain,hub,World.wheel_radius+stage.tuning.wheel_probe_extra)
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
    -- controls and actions; a hop it mints is retired at once, as an accepted command would be.
    local function driver()
        local mapping,serial,hops=Mapping.new(),1,0
        local primed=mapping:observe(pad_frame(serial,{}),{grounded=true,focused=true,menu_open=false,rotation_reserved=false})
        check(primed.valid and primed.active,"a neutral pad primes the manual's Mapping")
        local d={mapping=mapping}
        function d.step(pad,grounded)
            if grounded==nil then grounded=true end
            serial+=1
            local row=mapping:observe(pad_frame(serial,pad),{grounded=grounded,focused=true,menu_open=false,rotation_reserved=false})
            check(row.valid,"the manual's pad frame is observed: "..tostring(row.issue))
            local c=mapping:controls({physics_epoch=newproxy(),h=h,grounded=grounded,rotation_reserved=false})
            check(c.valid and c.submission_allowed,"the manual's controls are sent: "..tostring(c.issue))
            local hop=c.hop
            if hop then hops+=1;check(mapping:retire_hop(hop.id,"accepted"),"the hop is retired") end
            return c.force_controls,c.actions,hop~=nil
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
            else check(zero==5 and first and math.abs(first-band)<.001,"a manual .10 s after landing: "..zero.." "..tostring(first)) end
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
    local function rider()
        local m=Input.new()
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
            RT={0,0,72,72,72,72,72,0},["LT+RT"]={0,0,52,52,0,56,56,0},["LB+RT"]={0,0,0,0,0,0,0,0},
            ["RB+LT"]={0,0,0,0,0,0,0,0},["LB+RB"]={0,0,0,0,0,0,0,0}}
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
        r.ground({deg=180,lb=true})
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
    for _,row in ipairs(cases) do row[2]();trick_cases+=1 end

    return {cases=4+trick_cases,assertions=n,steps=finished_step,hop_commands=commands,hop_applications=applications,
        first_landing_release_step=release_step,second_press_step=second_press_step,native_actions=0,game_evidence=false}
end
return table.freeze(Tests)