-- When a ride ends, on the real Ride, Mapping, Contact and ForceStage with constructed bodies and wheel rays:
-- a ramp is not a fall, a fall on the ground ends, a body in the air gets its time, and a hit goes over the bars.
-- Constructed SDK transport, no Host and no game; the bodies here are posed, not simulated.
local Ride=require("./ride_runtime_qualified_fixture")
local Mapping=require("./ride_input_mapping")
local Contact=require("./contact_runtime")
local Stage=require("./force_stage")
local Forces=require("./forces")
local Geometry=require("./bike_geometry")
local Visual=require("./bike_visual")
local Identity=require("./lease_identity")
local M=require("./force_math")
local MP=require("./mounted_pose")
local World=require("./sim_world")
local T={}
-- This file runs as two suites: ride_fall_tests, and ride_crank_tests, the same file with SUITE_PART "cranks"
-- (Test/two_cycle_tests.json test_transform), which runs only the cases marked "cranks". Run whole it took about
-- 177 s, at the runner's 180 s limit for one suite.
local SUITE_PART="cranks"
local h=Forces.native_seconds
local R=Geometry.wheel_radius
local function roll_of(angle) return {0,0,math.sin(angle/2),math.cos(angle/2)} end
local function pitch_of(angle) return {math.sin(angle/2),0,0,math.cos(angle/2)} end
-- The SDK's command inbox and receipt ring, rule for rule as its Mailbox has them (Engine/Game/World/owned_body.h at
-- runtime a6f6f1ea, read 2026-11-14): `depth` pending commands (2 there, 1 in the runtimes before it), a ring of four
-- receipts, the second pending command taken only for exactly the step after the first's, each produced only by a
-- call that reads the step after its own epoch, each with its own 100 ms and its own verdict, acknowledged oldest
-- first and an applied one only with its successor. An epoch is {serial=,time=}. Not here: a native setter that
-- fails (partial, and the body quarantined), release and unload. Written from the header, and never run against
-- the runtime itself. The game has shown its steady case and no other: in trials t21 and t22 (2026-11-14) four
-- rides sent 4792 commands between them, each behind a queued one (counted up to each ride's last log line of 120
-- steps, which leaves its last 0.4 to 0.8 s uncounted), every receipt read said applied on the step after the
-- command's sample, and none was refused or expired. Its refusals, expiries and 100 ms have not happened there.
local function inbox(depth)
    local m={rows={},pending={},last_submitted=0,last_impulse=0,sequence=5000}
    local function target(e) return {serial=e.serial+1,time=e.time+h} end
    local function same(a,b) return a.serial==b.serial and a.time==b.time end
    -- The sequence it gives the command, or nil: refused, and nothing changed.
    function m.submit(command,observed,now)
        local e,first=command.epoch,m.pending[1]
        if #m.pending>=depth or #m.rows==4 or not same(e,observed) or e.serial<=m.last_submitted
            or (command.impulse_id and command.impulse_id<=m.last_impulse) or (m.last_time and e.time<=m.last_time) then return nil end
        if first and (not same(e,target(first.command.epoch))
            or (command.impulse_id and command.impulse_id<=(first.command.impulse_id or 0))) then return nil end
        m.sequence+=1
        local row={outcome="queued",sequence=m.sequence,requested=e}
        m.rows[#m.rows+1]=row
        m.pending[#m.pending+1]={command=command,deadline=now+100,row=row}
        m.last_submitted,m.last_time=e.serial,e.time
        return m.sequence
    end
    function m.expire(now)
        while m.pending[1] and now>=m.pending[1].deadline do table.remove(m.pending,1).row.outcome="expired" end
    end
    -- The command this reading of the clock produces, if any. One that ends here unproduced leaves the next to be
    -- judged at once against the same clock.
    function m.consume(current,now)
        while m.pending[1] do
            local p=m.pending[1]
            local due=target(p.command.epoch)
            if now>=p.deadline or current.serial>due.serial then p.row.outcome="expired"
            elseif same(current,p.command.epoch) then return nil
            elseif not same(current,due) then p.row.outcome="rejected"
            else
                table.remove(m.pending,1)
                p.row.outcome,p.row.produced="applied",current
                if p.command.impulse_id then m.last_impulse=p.command.impulse_id end
                return p.command
            end
            table.remove(m.pending,1)
        end
        return nil
    end
    function m.needs_successor()
        for _,row in ipairs(m.rows) do if row.outcome=="applied" and not row.successor then return true end end
        return false
    end
    function m.observe_successor(at,raw)
        for _,row in ipairs(m.rows) do
            if row.outcome=="applied" and not row.successor and at.serial>row.produced.serial and at.time>row.produced.time then
                row.successor=raw
            end
        end
    end
    -- With no sequence, the oldest unacknowledged receipt, which is not the latest command's when two are held.
    function m.find(selected)
        if selected==nil then return m.rows[1] or {outcome="none",sequence=0,requested={serial=0}} end
        for _,row in ipairs(m.rows) do if row.sequence==selected then return row end end
        return nil
    end
    function m.acknowledge(selected)
        local row=m.rows[1]
        if not row or row.sequence~=selected or row.outcome=="queued" or (row.outcome=="applied" and not row.successor) then return false end
        table.remove(m.rows,1)
        return true
    end
    return m
end
-- ground(from,to) answers each ray with a row or {status="clear"}.
-- sdk, when given, puts the SDK's own inbox (inbox above) behind Ride in place of the receipts written out below, and
-- the ride is then driven a frame at a time (w.frame). sdk.depth is what the runtime's inbox holds; sdk.limits is its
-- reskate.world.physics.limits, by default the function a runtime with two has and none on one with one.
local function harness(ground,sdk,unassisted)
    local body,incarnation,lease=newproxy(),newproxy(),newproxy()
    local w={serial=1000,time=1,submits={},requested={},samples={},ground=ground,by_serial={},held={}}
    local api={}
    function api.probe_batch(got,plan)
        if w.unreadable and #plan==4 then
            return {status="unavailable",reason="contact_measurement_unavailable",epoch=got,native_casts=#plan,budget_exhausted=false,
                local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=false}
        end
        local rays={}
        for i,ray in ipairs(plan) do rays[i]=w.ground(ray.from,ray.to,#plan,i) end
        return {status="available",epoch=got,native_casts=#plan,budget_exhausted=false,local_actor_excluded=false,
            owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true,rays=rays}
    end
    local sequence=5000
    function api.submit(_,value)
        -- w.refuse_submit: the SDK has no room for this one command, and says so.
        if w.refuse_submit then w.refuse_submit=nil;return false,"force_pipeline_full" end
        sequence+=1
        w.submits[#w.submits+1]=value
        w.by_serial[w.serial]=value
        w.requested[tostring(sequence)]=tostring(w.serial)
        w.held[tostring(sequence)]=w.queued
        return true,nil,tostring(sequence)
    end
    -- Queued until its serial has passed, then applied with the sample two steps on, as the SDK reports it: Ride then
    -- sends a command every other step. In game trial t18 (2026-11-14) two rides of seven ran like that from their
    -- mount to their end. w.prompt answers on the next serial instead, a command every step, as the other five ran.
    -- w.queued, read when a command is sent, keeps that command's receipt queued that many serials after its own.
    function api.receipt(got)
        local requested=w.requested[got]
        local at=tonumber(requested)
        if w.serial<=at+(w.held[got] or w.prompt and 0 or 1) then
            return {sequence=got,requested_serial=requested,produced_serial="0",outcome="queued",force_attempted=false,
                torque_attempted=false,retained=false,quarantined=false,cleanup_disposition="none"}
        end
        return {sequence=got,requested_serial=requested,produced_serial=tostring(at+1),outcome="applied",force_attempted=true,
            torque_attempted=true,retained=false,quarantined=false,cleanup_disposition="none",successor=w.samples[at+2]}
    end
    function api.acknowledge() return true end
    local box=sdk and inbox(sdk.depth)
    if box then
        -- The service's calls around the inbox (Extension/World/owned_bodies.cpp submit, receipt, acknowledge) and the
        -- Lua binding's shapes (Extension/Plugins/plugin_api_physics.cpp). w.epochs: each sample's epoch. w.refused:
        -- every submit the SDK refused. w.rows: the most receipts the ring held after a submit. w.produced[serial]:
        -- the command produced while the clock read that serial, which acts over the step after it. w.acknowledged:
        -- the sequences acknowledged, in order. w.receipt_reads: receipt calls made without a sequence.
        -- w.limit_reads: calls of limits.
        w.box,w.now,w.epochs,w.refused,w.rows,w.produced,w.acknowledged,w.receipt_reads,w.limit_reads=box,0,{},{},0,{},{},0,0
        function api.submit(got,value)
            local e=w.epochs[got]
            local why=(not e or e.serial~=w.serial) and "body_epoch_expired" or nil
            local assigned=not why and box.submit({epoch=e,value=value,impulse_id=value.impulse_id},{serial=w.serial,time=w.time},w.now)
            if not assigned then
                why=why or "body command invalid, repeated, stopped, pending or receipt ring full"
                w.refused[#w.refused+1]={serial=w.serial,why=why}
                return false,why
            end
            w.submits[#w.submits+1]=value
            w.by_serial[w.serial]=value
            w.rows=math.max(w.rows,#box.rows)
            return true,nil,tostring(assigned)
        end
        function api.receipt(got)
            box.expire(w.now)
            if box.needs_successor() then box.observe_successor({serial=w.serial,time=w.time},w.samples[w.serial]) end
            if got==nil then w.receipt_reads+=1 end
            local row=box.find(got~=nil and tonumber(got) or nil)
            if not row then return nil,"body receipt sequence unavailable for this owner and generation" end
            local applied=row.outcome=="applied"
            return {sequence=tostring(row.sequence),requested_serial=tostring(row.requested.serial),
                produced_serial=tostring(row.produced and row.produced.serial or 0),outcome=row.outcome,force_attempted=applied,
                torque_attempted=applied,retained=false,quarantined=false,cleanup_disposition="none",successor=row.successor}
        end
        function api.acknowledge(got)
            if not box.acknowledge(tonumber(got)) then return false,"receipt unavailable, already acknowledged or awaiting a measured successor" end
            w.acknowledged[#w.acknowledged+1]=got
            return true
        end
        if sdk.limits~=nil then api.limits=sdk.limits or nil
        elseif sdk.depth==2 then
            function api.limits(...)
                assert(select("#",...)==0,"limits takes no arguments")
                w.limit_reads+=1
                return {pending_commands=2}
            end
        end
    end
    local pad={left_x=0,left_y=0,right_x=0,right_y=0,left_trigger=0,right_trigger=0,playstation=false,
        buttons={a=false,b=false,right_stick=false,lb=false,rb=false}}
    local source={input_ok=true,phase="capturing",generation=1,lease_handle=lease,
        sample={user=0,sequence="77",source_epoch="78",context_generation="79",observation_serial="80",observed_ms="1000",packet=9,pad=pad}}
    -- The real stage, behind a recorder of the controls Ride sends it and the step it previews from them.
    local stage=Stage.new()
    local force={hop_policy=stage.hop_policy,tuning=stage.tuning}
    function force.preview(_,...)
        w.controls=select(5,...)
        local model,candidate=stage:preview(...)
        -- w.no_cadence reports no pedal latch, as ForceStage's zero stage does.
        if w.no_cadence and model then model=table.clone(model);model.pedaling=nil end
        w.model=model
        return model,candidate
    end
    function force._adopt(_,...) return stage:_adopt(...) end
    function force.invalidate_continuity() return stage:invalidate_continuity() end
    function force.admit_measured(_,...) return stage:admit_measured(...) end
    function force.reset() return stage:reset() end
    local ride=Ride.new(api,{force=force,contact=Contact},{body_handle=body,incarnation=incarnation,
        input=Ride.controller_input,manual_unassisted=unassisted})
    w.ride=ride
    function w.press_a()
        local pressed=table.clone(pad)
        pressed.buttons=table.clone(pad.buttons);pressed.buttons.a=true
        source={input_ok=true,phase="capturing",generation=1,lease_handle=lease,
            sample={user=0,sequence="77",source_epoch="78",context_generation="79",observation_serial="81",observed_ms="1016",packet=10,pad=pressed}}
    end
    -- From now on every step brings a fresh pad observation a native step on, with the right stick here, and the left
    -- stick across, A and B when given.
    local fresh
    function w.set_pad(right_y,left_x,a,b)
        local moved=table.clone(pad)
        moved.buttons=table.clone(pad.buttons);moved.right_y=right_y
        if left_x then moved.left_x=left_x end
        if a then moved.buttons.a=true end
        if b then moved.buttons.b=true end
        fresh=fresh or {serial=80}
        fresh.pad=moved
    end
    -- The whole pad at once, including both triggers for a tailwhip.
    function w.set(p)
        local moved=table.clone(pad)
        moved.buttons={a=p.a==true,b=p.b==true,right_stick=p.r3==true,lb=p.lb==true,rb=p.rb==true}
        moved.right_y=p.right_y or 0;moved.left_x=p.left_x or 0;moved.left_y=p.left_y or 0
        moved.right_x=p.right_x or 0;moved.left_trigger=p.lt or 0;moved.right_trigger=p.rt or 0
        fresh=fresh or {serial=80}
        fresh.pad=moved
    end
    -- The body's next sample: the game's serial and clock a step on.
    local function sample(pose)
        w.serial+=1;w.time+=h
        local v,a=pose.velocity or {0,0,0},pose.angular_velocity or {0,0,0}
        local p=pose.position
        -- Reusing an epoch for successive body samples makes Frame reject
        -- every trick after the first tick, even when the pad is fresh.
        local at=newproxy()
        if box then w.epochs[at]={serial=w.serial,time=w.time} end
        local raw={epoch=at,serial=tostring(w.serial),time=w.time,seconds=h,mass=Geometry.mass,
            position=vector.create(p[1],p[2],p[3]),velocity=vector.create(v[1],v[2],v[3]),
            angular_velocity=vector.create(a[1],a[2],a[3]),inertia=vector.create(26,32,10),rotation=pose.rotation}
        w.samples[w.serial]=raw
        return raw
    end
    -- A body step no tick saw: the game moves on and Ride is not called.
    function w.unseen(pose) sample(pose) end
    local function observe(raw)
        if fresh then
            fresh.serial+=1
            source={input_ok=true,phase="capturing",generation=1,lease_handle=lease,
                sample={user=0,sequence="77",source_epoch="78",context_generation="79",observation_serial=tostring(fresh.serial),
                    observed_ms=tostring(1000+math.floor((fresh.serial-80)*h*1000+.5)),packet=fresh.serial,pad=fresh.pad}}
        end
        return ride:observe(source,raw,{now_ms=1000,focused=true,menu_open=false,loaded=true})
    end
    function w.step(pose) return observe(sample(pose)) end
    -- One frame of the game on the SDK's inbox, its events in the order given, each a letter. C: the physics clock
    -- steps, and the body b moves on under the command produced while the clock read the step that ends, or under
    -- none (without b, the bike is posed where `pose` says). S: the synchronizer's calls on the body, which
    -- produce the command whose step this is (owned_bodies.cpp produce: deadlines first, then the clock). T: the
    -- plugin's tick, where Core reads the body, which attaches a successor, and Ride observes. "CSTS" is a frame of
    -- a ride at full rate; "CTS" is one whose synchronizer runs only after the tick, as in the rides game trial t19
    -- (2026-11-14) showed going every other step. The frame takes w.frame_ms of the wall clock the 100 ms run on
    -- (16 unless set). Returns the last tick's result, and b moved.
    function w.frame(order,b,pose)
        local out
        w.now+=w.frame_ms or 16
        for i=1,#order do
            local event=string.sub(order,i,i)
            if event=="C" then
                -- The ride's first step only reads the body where it was put.
                if b and w.samples[w.serial] then
                    local sent=w.produced[w.serial]
                    local packet={force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
                    if sent then
                        packet.force={sent.force.x,sent.force.y,sent.force.z}
                        packet.torque={sent.torque.x,sent.torque.y,sent.torque.z}
                        if sent.impulse then packet.hop_impulse={sent.impulse.x,sent.impulse.y,sent.impulse.z} end
                    end
                    b=World.integrate(b,packet,Forces.tuning().gravity,h)
                end
                if b then pose={position=b.center_of_mass,velocity=b.linear_velocity,angular_velocity=b.angular_velocity,rotation=b.orientation} end
                sample(pose)
            elseif event=="S" then
                if box.pending[1] then box.expire(w.now) end
                local command=box.consume({serial=w.serial,time=w.time},w.now)
                if command then w.produced[w.serial]=command.value end
            else
                assert(event=="T","a frame is made of C, S and T")
                box.observe_successor({serial=w.serial,time=w.time},w.samples[w.serial])
                out=observe(w.samples[w.serial])
            end
        end
        return out,b
    end
    -- A step of a body that moves: Ride observes b, and b moves on by the packet Ride sent the step before, so a
    -- packet made from one sample acts between the next two, as the game applies it. Returns Ride's result and b moved.
    function w.ride_step(b)
        local out=w.step({position=b.center_of_mass,velocity=b.linear_velocity,angular_velocity=b.angular_velocity,rotation=b.orientation})
        local sent=w.by_serial[w.serial-1]
        local packet={force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
        if sent then
            packet.force={sent.force.x,sent.force.y,sent.force.z}
            packet.torque={sent.torque.x,sent.torque.y,sent.torque.z}
            if sent.impulse then packet.hop_impulse={sent.impulse.x,sent.impulse.y,sent.impulse.z} end
        end
        return out,World.integrate(b,packet,Forces.tuning().gravity,h)
    end
    return w
end
local function hit(from,to,y,normal)
    local fraction=(from.y-y)/(from.y-to.y)
    if fraction<0 or fraction>1 then return {status="clear"} end
    return {status="hit",position=vector.create(from.x,y,from.z),fraction=fraction,normal=vector.create(normal[1],normal[2],normal[3]),
        surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
end
local function flat(from,to) return hit(from,to,0,{0,1,0}) end
local function clear() return {status="clear"} end
local function level() return {position={0,R+Geometry.com[2]-Geometry.rear_axle[2],0},rotation={0,0,0,1}} end
-- A face across the road at z, facing back along -z unless told otherwise, met only by rays running along z: the rays
-- ahead of the bike. Everything else lands on flat ground.
local function face(z,normal,min_x)
    normal=normal or {0,0,-1}
    return function(from,to)
        if math.abs(to.z-from.z)>math.abs(to.x-from.x) and math.abs(to.z-from.z)>4*math.abs(to.y-from.y) then
            local f=(z-from.z)/(to.z-from.z)
            if f<0 or f>1 or min_x and from.x+(to.x-from.x)*f<min_x then return clear() end
            return {status="hit",position=vector.create(from.x+(to.x-from.x)*f,from.y,z),fraction=f,
                normal=vector.create(normal[1],normal[2],normal[3]),surface_velocity=vector.create(0,0,0),
                normal_available=true,surface_velocity_available=true,motion="measured"}
        end
        return flat(from,to)
    end
end
-- The obstacle's measured point velocity belongs only to its face. The road stays still.
local function moving_face(z,velocity,normal,min_x)
    local read=face(z,normal,min_x)
    return function(from,to)
        local row=read(from,to)
        if row.status=="hit" and math.abs(row.normal.y)<.5 then
            row.surface_velocity=velocity and vector.create(velocity[1],velocity[2],velocity[3]) or nil
            row.surface_velocity_available=velocity~=nil
            row.motion=velocity and "measured" or "unknown"
        end
        return row
    end
end
-- A face through (0, 0, z) turned this many degrees about up, facing back toward a bike coming along +z, met only by
-- rays running along the road.
local function turned(z,degrees)
    local a=math.rad(degrees)
    local n={-math.sin(a),0,-math.cos(a)}
    return function(from,to)
        local dx,dy,dz=to.x-from.x,to.y-from.y,to.z-from.z
        if math.sqrt(dx*dx+dz*dz)>4*math.abs(dy) then
            local across=dx*n[1]+dz*n[3]
            if math.abs(across)<1e-9 then return clear() end
            local f=(-from.x*n[1]+(z-from.z)*n[3])/across
            if f<0 or f>1 then return clear() end
            return {status="hit",position=vector.create(from.x+dx*f,from.y+dy*f,from.z+dz*f),fraction=f,
                normal=vector.create(n[1],n[2],n[3]),surface_velocity=vector.create(0,0,0),
                normal_available=true,surface_velocity_available=true,motion="measured"}
        end
        return flat(from,to)
    end,n
end
-- A road whose height along it is height(z), with slope(z) its gradient: each ray is marched to where it first meets it.
local function profile(height,slope)
    return function(from,to)
        local function above(f) return from.y+(to.y-from.y)*f-height(from.z+(to.z-from.z)*f) end
        if above(0)<0 then return clear() end
        local a,b=nil,nil
        for k=1,96 do if above(k/96)<=0 then a,b=(k-1)/96,k/96 break end end
        if not a then return clear() end
        for _=1,50 do local middle=(a+b)/2 if above(middle)>0 then a=middle else b=middle end end
        local f=(a+b)/2
        local z=from.z+(to.z-from.z)*f
        local n=M.unit({0,1,-slope(z)})
        return {status="hit",position=vector.create(from.x+(to.x-from.x)*f,from.y+(to.y-from.y)*f,z),fraction=f,
            normal=vector.create(n[1],n[2],n[3]),surface_velocity=vector.create(0,0,0),normal_available=true,
            surface_velocity_available=true,motion="measured"}
    end
end
-- The front of the front tyre of a level bike whose centre of mass is at z = 0.
local NOSE=Geometry.front_axle[3]+R-Geometry.com[3]
function T.run()
    local n,cases=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(body,part) if (part or "falls")~=SUITE_PART then return end cases+=1;body() end
    local function steps(w,pose,count)
        for i=1,count do
            local out=w.step(pose)
            if out.stop_requested then return i,out end
        end
        return nil
    end
    case(function() -- Up a quarter pipe: 70 degrees from world up, square to the surface under the wheels.
        local rotation=pitch_of(-math.rad(70))
        local n=M.turn(rotation,{0,1,0})
        local at={0,5,0}
        local rear=M.add(at,M.turn(rotation,M.sub(Geometry.rear_axle,Geometry.com)))
        local plane=M.sub(rear,M.mul(n,R))
        local w=harness(function(from,to)
            local y=plane[2]-(n[1]*(from.x-plane[1])+n[3]*(from.z-plane[3]))/n[2]
            return hit(from,to,y,n)
        end)
        local at_step,out=steps(w,{position=at,rotation=rotation},120)
        check(at_step==nil,"a ramp is not a fall: "..tostring(at_step).." "..tostring(out and out.issue))
    end)
    case(function() -- The bevel of a kerb under one wheel, the bike level: nothing world up would have stopped.
        local n=M.unit({0,.35,-.94})
        local w=harness(function(from,to,count,i) return i==1 and hit(from,to,0,n) or clear() end)
        check(steps(w,level(),120)==nil,"a level bike has not fallen, whatever one wheel reads")
    end)
    case(function() -- Over on its side on flat ground, the wheels' rays still landing.
        local rotation=roll_of(math.rad(90))
        local w=harness(flat)
        local at,out=steps(w,{position={0,.228,0},rotation=rotation},40)
        check(at==18,"a fall takes .3 s to end: "..tostring(at))
        check(string.match(out.issue,"^measured tilt 90.0 deg over the 65 deg Ride stop$")~=nil,"and says what it was: "..tostring(out.issue))
    end)
    case(function() -- Saved in time: back inside the limit restarts the count.
        local w=harness(flat)
        local over={position={0,.45,0},rotation=roll_of(math.rad(70))}
        check(steps(w,over,17)==nil,"not yet")
        check(steps(w,level(),1)==nil,"saved")
        check(steps(w,over,17)==nil,"the count began again")
    end)
    case(function() -- Thrown off a ramp with no surface under it: a second and a half, and no further than 120.
        local w=harness(clear)
        local at=steps(w,{position={0,9,0},rotation=roll_of(math.rad(100))},120)
        check(at==90,"the air has its time: "..tostring(at))
        local over=harness(clear)
        check(steps(over,{position={0,9,0},rotation=roll_of(math.rad(130))},5)==1,"upside down ends at once")
        local low=harness(clear)
        check(steps(low,{position={0,9,0},rotation=roll_of(math.rad(50))},200)==nil,"inside 55 degrees it can fly as long as it likes")
        local rays=harness(function(from,to) return hit(from,to,from.y-R-.3,{0,1,0}) end)
        check(steps(rays,{position={0,9,0},rotation=roll_of(math.rad(70))},120)==90,"a ray landing far below is still the air")
    end)
    case(function() -- Time in the air does not spend a landing's chance to be saved.
        local w=harness(clear)
        local over={position={0,.45,0},rotation=roll_of(math.rad(70))}
        check(steps(w,over,30)==nil,"30 steps in the air")
        w.ground=flat
        local at=steps(w,over,40)
        check(at==18,"the landing still gets its .3 s: "..tostring(at))
    end)
    case(function() -- A fall that keeps losing and finding its wheels still ends.
        local odd=false
        -- The ground comes and goes with each wheel batch (2 rays). Flipped on every batch, the extra batches of an
        -- air step (round eighteen's landing rays, 8 then, 16 since its amendment 2) changed which wheel batches found it: 91 steps, not 36.
        local w=harness(function(from,to,count,i)
            if count==2 and i==1 then odd=not odd end
            return odd and flat(from,to) or clear()
        end)
        local at=steps(w,{position={0,.228,0},rotation=roll_of(math.rad(90))},120)
        check(at~=nil and at<=36,"coming back in bounds is the only way out: "..tostring(at))
    end)
    case(function() -- A hit: the bike goes over the bars rather than the ride ending level, and it ends either way.
        local w=harness(flat)
        local pose=level()
        pose.velocity={0,0,7.5}
        check(steps(w,pose,4)==nil,"riding")
        pose.velocity={0,0,7.2}
        check(steps(w,pose,1)==nil,"the first step of the hit")
        pose.velocity={0,0,.8}
        check(steps(w,pose,1)==nil,"a hit does not end the ride on the spot")
        check(steps(w,pose,3)==nil and w.submits[#w.submits].torque.x>0,"the rider's weight carries the nose down")
        local at,out=steps(w,pose,80)
        check(at~=nil and at>=50 and at<=61,"a bike that cannot go over still ends: "..tostring(at))
        check(string.match(out.issue,"^hit something at 7%.%d m/s$")~=nil,"and says so: "..tostring(out.issue))
        local back=harness(flat)
        pose=level()
        pose.velocity={0,0,-6}
        check(steps(back,pose,4)==nil,"rolling backward")
        pose.velocity={0,0,-.5}
        check(steps(back,pose,5)==nil and back.submits[#back.submits].torque.x<0,"backward into something, the tail goes down")
        local pedalling=harness(flat)
        pose=level()
        pose.velocity={0,0,5}
        check(steps(pedalling,pose,3)==nil,"rolling")
        pedalling.press_a()
        check(steps(pedalling,pose,6)==nil and pedalling.submits[#pedalling.submits].force.z>100,"A drives the bike")
        pose.velocity={0,0,.5}
        check(steps(pedalling,pose,10)==nil and pedalling.submits[#pedalling.submits].force.z<50,"and stops driving it once it has hit something")
        local tipped=harness(flat)
        pose=level()
        pose.velocity={0,0,7.5}
        steps(tipped,pose,4)
        pose.velocity={0,0,.8}
        steps(tipped,pose,2)
        pose.rotation=pitch_of(math.rad(80))
        local early=tipped.step(pose)
        check(early.stop_requested and string.match(early.issue,"^hit something")~=nil,"far enough over, it ends at once")
    end)
    case(function() -- What the kernel can do itself is not a hit: a hard brake, and the most a landing may send.
        local w=harness(flat)
        local pose=level()
        for i=0,40 do
            pose.velocity={0,0,7.5-i*.07}
            check(not w.step(pose).stop_requested,"a brake is not a hit")
        end
        check(steps(w,pose,70)==nil,"and it does not end the ride a second later")
        local landing=harness(flat)
        pose=level()
        for i=0,3 do
            pose.velocity={0,0,7.5-i*1.9}
            check(not landing.step(pose).stop_requested,"nor is the landing cap")
        end
        check(steps(landing,pose,70)==nil,"nor does that end it later")
        local least=harness(flat)
        pose=level()
        for i=0,3 do
            pose.velocity={0,0,8-i*2}
            least.step(pose)
        end
        check(steps(least,pose,70)~=nil,"4 m/s in two steps is the world, not the kernel")
    end)
    case(function() -- A kerb the ray lands under keeps its wheel: a held row, not a clear one, down to the floor for a flat top.
        for _,depth in ipairs({.15,.22}) do
            local w=harness(function(from,to,count,i)
                local y=from.y-R
                if i==1 then y+=depth end
                return hit(from,to,y,{0,1,0})
            end)
            local out=w.step(level())
            check(not out.stop_requested,"a wheel riding onto a step of "..depth.." is admitted: "..tostring(out.issue))
            local command=w.submits[1]
            check(command~=nil and command.force.y>2000 and command.torque.x<0,"and the front wheel pushes back, lifting the nose")
        end
        local w=harness(function(from,to,count,i)
            local y=from.y-R
            if i==1 then y+=.25 end
            return hit(from,to,y,{0,1,0})
        end)
        check(not w.step(level()).stop_requested,"past the floor it reads clear, as a wall does")
        check(w.submits[1].torque.x>0,"so only the rear wheel is under it")
    end)
    case(function() -- A kerb is drawn on its top, not through it. The drawn bike follows the rays; the body, its rays and its pushes do not.
        local function kerbed(kerb)
            local w
            w=harness(function(from,to,count,i)
                if count~=2 then return flat(from,to) end
                if i==1 then w.front_from[#w.front_from+1]=from end
                local depth=kerb[i]
                if depth==false then return clear() end
                return hit(from,to,from.y-R+(depth or 0),{0,1,0})
            end)
            -- Every push is taken on the next step, so every step draws a new pose.
            w.front_from,w.prompt={},true
            return w
        end
        -- How far each hub is drawn up off the body, and the pose that draws it.
        local function drawn(out)
            local pose=out.presentation_pose
            if pose.movement_bike_lift==nil then return 0,0,pose end
            local front,rear=Geometry.hub_rise(Geometry,pose.movement_bike_pitch,pose.movement_bike_lift)
            return front,rear,pose
        end
        -- Bodies and rays come as native single-precision vectors.
        local function near(a,b) return math.abs(a-b)<1e-5 end
        local function fields(pose) local count=0 for _ in pairs(pose) do count+=1 end return count end
        -- How far a wheel's tyre is drawn from where it touches the road drawn on the body: the lowest point of its
        -- disc, the body being level.
        local function touch(m)
            local axle=M.unit({m[1],m[2],m[3]})
            local toward=M.unit(M.sub({0,-1,0},M.mul(axle,-axle[2])))
            return M.add({m[13],m[14],m[15]},M.mul(toward,R))
        end
        local function moved(sample,pose,part)
            return M.sub(touch(Visual.from_sample(sample,pose)[part]),touch(Visual.from_sample(sample)[part]))
        end
        local kerb={[1]=.15}
        local w=kerbed(kerb)
        local deep={[1]=.20}
        local twin=kerbed(deep)
        local rises={}
        for i=1,4 do
            local out=w.step(level())
            check(not out.stop_requested,"riding onto the kerb: "..tostring(out.issue))
            local front,rear,pose=drawn(out)
            rises[i]=front
            check(near(rear,0) and pose.movement_bike_pitch<0,"only the front is lifted, nose up")
            twin.step(level())
        end
        check(near(rises[1],.05) and near(rises[2],.10) and near(rises[3],.14) and near(rises[4],.14),
            "the front comes up 5 cm a step to a centimetre under the kerb top: "..table.concat(rises," "))
        local pose=select(3,drawn(w.step(level())))
        local matrices=Visual.from_sample(w.samples[w.serial],pose)
        check(matrices~=nil,"the visual draws the lifted pose")
        local bottom=matrices[4][14]-R
        check(near(bottom,.15-.01),"the drawn tyre sits on the kerb, its bottom at "..bottom.." against a top at .15")
        -- The bike is drawn turned about the rear wheel, which is still on the road where the physics has it. The front
        -- comes in by what the climb shortens the wheelbase seen from above, a centimetre, on the kerb's flat top.
        local rear_touch=moved(w.samples[w.serial],pose,3)
        check(M.length(rear_touch)<.01,
            string.format("the rear tyre touches the road within 1 cm of the body's: %.4f %.4f %.4f",rear_touch[1],rear_touch[2],rear_touch[3]))
        local front_touch=moved(w.samples[w.serial],pose,4)
        check(near(front_touch[2],.14) and front_touch[3]<0 and front_touch[3]>-.011 and math.abs(front_touch[1])<1e-5,
            string.format("and the front tyre is drawn on the kerb top, %.4f back of the body's",-front_touch[3]))
        check(near(select(1,drawn(twin.step(level()))),.19),"a deeper kerb is drawn higher")
        check(#w.submits==5 and #twin.submits==5,"every step was pushed")
        for i=1,5 do
            check(w.submits[i].force==twin.submits[i].force and w.submits[i].torque==twin.submits[i].torque,
                "but pushed the same, as the kernel holds both wheels at the same depth: the drawn lift is not physics")
        end
        for i=2,#w.front_from do
            check(w.front_from[i]==w.front_from[1],"the rays start from the body's own hub, wherever the wheel is drawn")
        end
        kerb[1]=false
        check(near(select(1,drawn(w.step(level()))),.09),"a ray that drops out for a step lowers the wheel 5 cm, not all the way")
        kerb[1]=.15
        check(near(select(1,drawn(w.step(level()))),.14),"and it comes back up")
        kerb[1]=nil
        local down={}
        for i=1,3 do down[i]=select(1,drawn(w.step(level()))) end
        check(near(down[1],.09) and near(down[2],.04) and down[3]==0,"off the kerb it comes down the same way: "..table.concat(down," "))
        local settled=w.step(level()).presentation_pose
        check(settled.movement_bike_pitch==0 and settled.movement_bike_lift==nil and fields(settled)==8,
            "and the pose is ordinary riding's eight fields again")
        local rear_kerb=kerbed({[2]=.15})
        local front,rear,lifted
        for _=1,3 do front,rear,lifted=drawn(rear_kerb.step(level())) end
        check(near(front,0) and near(rear,.14) and lifted.movement_bike_pitch>0,"a rear wheel on the kerb draws the nose down")
        local front_touch=moved(rear_kerb.samples[rear_kerb.serial],lifted,4)
        check(M.length(front_touch)<.01,string.format("about the front wheel, which touches the road within 1 cm of the body's: %.4f %.4f %.4f",
            front_touch[1],front_touch[2],front_touch[3]))
        local stopped=rear_kerb.ride:stop("constructed stop")
        check(stopped.presentation_pose.movement_bike_pitch==0 and stopped.presentation_pose.movement_bike_lift==nil
            and stopped.presentation_pose.movement_bike_shift==nil,"a stopped ride draws the bike on its body again")
        local rolling=harness(flat)
        rolling.prompt=true
        local sunk=level();sunk.position[2]-=.005
        for _=1,20 do
            local out=rolling.step(sunk)
            check(out.presentation_pose.movement_bike_pitch==0 and fields(out.presentation_pose)==8,
                "a tyre 5 mm into the road, as rolling sinks it, draws nothing")
        end
    end)
    case(function() -- Small fresh depth changes cannot switch on a five-millimetre drawn correction.
        for _,both in ipairs({false,true}) do
            local depth=.0149
            local starts={}
            local w=harness(function(from,to,count,i)
                if count~=2 then return flat(from,to) end
                local prior=starts[i]
                if prior then
                    check(from==prior,"presentation cannot move a measured wheel ray")
                else starts[i]=from end
                local into=(i==1 or both) and depth or .005
                return hit(from,to,from.y-R+into,{0,1,0})
            end)
            w.prompt=true
            local body=level()
            local last_pedal,last_ankle
            for step=1,24 do
                depth=step%2==0 and .0151 or .0149
                local out=w.step(body)
                check(not out.stop_requested,"near-threshold depth changes keep the real Ride running")
                check(#w.submits==step,"each fresh measured body still submits its ordinary force packet")
                local pose=out.presentation_pose
                local front,rear=Geometry.hub_rise(Geometry,pose.movement_bike_pitch,
                    pose.movement_bike_lift or 0,pose.movement_bike_shift or 0)
                check(front~=nil and math.abs(front)<.0001 and math.abs(rear)<.0001,
                    "a 0.2 mm ray change cannot move either drawn hub by 5 mm")
                check(math.abs(pose.movement_bike_pitch)<.0001,
                    "a front-only threshold crossing cannot nod the bike by a third of a degree")
                if depth<.015 then
                    check(pose.movement_bike_pitch==0 and pose.movement_bike_lift==nil
                        and pose.movement_bike_shift==nil,"ordinary spring compression keeps its zero-correction pose")
                end
                -- Keep the same accepted crank phase in both poses so ordinary
                -- crank settling cannot be mistaken for clearance correction.
                local neutral=table.clone(pose)
                neutral.movement_bike_pitch,neutral.movement_bike_roll=0,0
                neutral.movement_bike_lift,neutral.movement_bike_shift=nil,nil
                local matrix=Visual.from_sample(w.samples[w.serial],pose)[8]
                local base=Visual.from_sample(w.samples[w.serial],neutral)[8]
                local pedal={matrix[13]-base[13],matrix[14]-base[14],matrix[15]-base[15]}
                local function rider(a)
                    return MP.compose({bike={center_of_mass=body.position,rotation=body.rotation},
                        articulation={steer=a.steer,crank_phase=a.crank_phase,barspin=a.barspin,
                            tailwhip=a.tailwhip,movement_bike_pitch=a.movement_bike_pitch,
                            movement_bike_roll=a.movement_bike_roll,movement_bike_lift=a.movement_bike_lift,
                            movement_bike_shift=a.movement_bike_shift}})
                end
                local plan,base_plan=rider(pose),rider(neutral)
                check(plan~=nil and base_plan~=nil,"both requested poses still compose the mounted rider")
                local ankle=M.sub(plan.targets.ankles[2],base_plan.targets.ankles[2])
                if last_pedal then
                    check(M.length(M.sub(pedal,last_pedal))<.0002,
                        "the requested right pedal's clearance correction does not jiggle at the threshold")
                    check(M.length(M.sub(ankle,last_ankle))<.0002,
                        "the mounted rider's requested ankle correction follows continuously with the pedal")
                end
                last_pedal,last_ankle=pedal,ankle
            end
        end
    end)
    case(function() -- Deeper measured penetration retains the existing kerb correction and converges continuously.
        for _,depth in ipairs({.0149,.015,.0151,.016,.0175,.0199,.02,.025,.15,.22}) do
            local w=harness(function(from,to,count,i)
                if count~=2 then return flat(from,to) end
                return hit(from,to,from.y-R+(i==1 and depth or .005),{0,1,0})
            end)
            w.prompt=true
            local out
            for _=1,6 do out=w.step(level()) end
            check(not out.stop_requested,"the real Ride accepts the full correction sweep")
            local pose=out.presentation_pose
            local front,rear=Geometry.hub_rise(Geometry,pose.movement_bike_pitch,
                pose.movement_bike_lift or 0,pose.movement_bike_shift or 0)
            check(front~=nil and front>=-1e-5 and math.abs(rear)<1e-5,
                "a front-only correction leaves the rear hub at its measured height")
            if depth<=.015 then
                check(math.abs(front)<1e-5,"up to 15 mm of spring deflection stays visually uncorrected")
            elseif depth>=.02 then
                check(math.abs(front-(depth-.01))<1e-5,
                    "from 20 mm onward the original one-centimetre kerb clearance is exact")
            else
                check(front<=depth-.01+1e-5 and depth-.01-front<.006,
                    "the soft entrance never overshoots or gives up more than six millimetres of clearance")
            end
        end
    end)
    case(function() -- The forecast can carry a wheel past the depth the kernel admits, in a step its ray did not.
        local w=harness(flat)
        local pose=level()
        pose.position={0,pose.position[2]-.09,0}
        pose.velocity={0,-5,0}
        check(not w.step(pose).stop_requested and #w.submits==1,"a hard landing is held, not refused")
    end)
    local function pushed(w) return w.submits[#w.submits].force.z end
    -- Rides a level bike at a face, its pushes moving it: a command acts on the sample two steps after the one it
    -- was sent on, as the transport reports it. Returns the harness, the stop if any, how far the tyre got past the
    -- face at most, and the speed it ends on.
    local function ride_in(speed,gap,count,pedal)
        local w=harness(face(NOSE+gap),pedal)
        w.prompt=true
        local pose=level();pose.velocity={0,0,speed}
        local sent,deepest,track={},-gap,{}
        for i=1,count do
            if sent[i-2] then pose.velocity[3]+=sent[i-2]*h/Geometry.mass end
            pose.position[3]+=pose.velocity[3]*h
            deepest=math.max(deepest,pose.position[3]-gap)
            track[i]={pose.position[3]-gap,pose.velocity[3]}
            local before=#w.submits
            local at,out=steps(w,pose,1)
            if at then return w,out,deepest,pose.velocity[3],track end
            sent[i]=#w.submits>before and w.submits[#w.submits].force.z or 0
        end
        return w,nil,deepest,pose.velocity[3],track
    end
    for _,speed in ipairs({.6,1,3}) do
        case(function() -- Nosed in below a hit: stopped at the face, a small bounce back, and the ride goes on.
            local _,stopped,deepest,ends=ride_in(speed,.5,240)
            check(stopped==nil,"a bump at "..speed.." m/s is not a crash: "..tostring(stopped and stopped.issue))
            check(deepest<=.03,"the tyre stops at the face at "..speed.." m/s: "..deepest)
            check(ends>-.35*speed,"and does not bounce off harder than it came in: "..ends)
        end)
    end
    case(function() -- Braked no earlier than the stop needs: half a metre out, a bike at 7.6 m/s still has most of its speed.
        local _,_,_,_,track=ride_in(7.6,3,200)
        local at
        for _,row in ipairs(track) do if row[1]>=-.5 then at=row[2] break end end
        check(at and at>6,"half a metre from the car it is still going: "..tostring(at))
    end)
    case(function() -- A look the lane could not read loses nothing: the crash already coming still comes.
        local w=harness(face(NOSE+.6))
        w.prompt=true
        local pose=level();pose.velocity={0,0,7.4}
        check(steps(w,pose,3)==nil,"braking for the car")
        -- Braked below a hit's speed while the looks go unread, no faster than a hit takes it off (HIT_DROP).
        w.unreadable=true
        pose.velocity={0,0,5.5}
        check(steps(w,pose,1)==nil,"one look unread")
        pose.velocity={0,0,3.7}
        check(steps(w,pose,1)==nil,"and another")
        w.unreadable=false
        local near=level();near.position[3]=.5;near.velocity={0,0,3.7}
        local at,out=steps(w,near,80)
        check(at and out.issue=="hit something at 7.4 m/s","the crash comes at the bumper: "..tostring(out and out.issue))
    end)
    case(function() -- Going over the bars, the bike is stopped where it is at the car, not slid along its face, and only near it.
        local w=harness(face(NOSE+.1,M.unit({-.7,0,-.7})))
        w.prompt=true
        local pose=level();pose.velocity={0,0,7.4}
        check(steps(w,pose,1)==nil,"the crash begins at the corner")
        pose.rotation=pitch_of(-math.rad(40));pose.velocity={0,0,2}
        check(steps(w,pose,1)==nil,"going over")
        local f=w.submits[#w.submits].force
        check(f.z<-4000 and f.x>-1500,"held where it is, not pushed along the corner: "..f.x.." "..f.z)
        local away=level();away.position[3]=-5;away.velocity={0,0,2}
        away.rotation=pitch_of(-math.rad(40))
        check(steps(w,away,1)==nil and w.submits[#w.submits].force.z>-2500,"five metres off, the car holds nothing: "..w.submits[#w.submits].force.z)
    end)
    case(function() -- A tight quarter pipe met from flat: the low ray finds the ramp first, so the steep face above is the same curve.
        local function quarter(ahead_of)
            local w=harness(function(from,to,count,i)
                if math.abs(to.z-from.z)>4*math.abs(to.y-from.y) and math.abs(to.z-from.z)>math.abs(to.x-from.x) then
                    if from.y<.3 then return face(NOSE+.2,M.unit({0,.7,-.71}))(from,to) end
                    return ahead_of(from,to)
                end
                return flat(from,to)
            end)
            local pose=level();pose.velocity={0,0,7}
            check(steps(w,pose,20)==nil,"the bike rides at it")
            return pushed(w)
        end
        local walled,open=quarter(face(NOSE+.6,M.unit({0,.17,-.98}))),quarter(flat)
        check(math.abs(walled-open)<500,"a quarter pipe ahead of the tyre is not a wall: "..walled.." against "..open)
    end)
    case(function() -- A car met at an angle: the gap is from the tyre, square to the car, not from where the travel points.
        local function angled(ground)
            local w=harness(ground)
            local pose=level();pose.velocity={4,0,7}
            check(steps(w,pose,20)==nil,"the bike rides at it")
            return pushed(w)
        end
        local walled,open=angled(face(NOSE+.6)),angled(flat)
        check(walled-open<-4500,"braked for the car the tyre is about to reach: "..walled.." against "..open)
    end)
    case(function() -- A corner only a bar end will meet is still met.
        local w=harness(face(.36-Geometry.com[3]+.1,nil,.2))
        local pose=level();pose.velocity={0,0,3}
        check(steps(w,pose,1)==nil and pushed(w)<-1000,"the bar end's lane stops the bike: "..pushed(w))
    end)
    case(function() -- A parked car at 7.4 m/s: braked hard, over the bars at the bumper, and held there.
        local _,stopped,deepest=ride_in(7.4,3,200)
        check(stopped and stopped.issue:match("^hit something at [67]%.%d m/s$"),"it is a crash: "..tostring(stopped and stopped.issue))
        check(deepest<=.1,"and the bike does not go on into the car: "..deepest)
    end)
    case(function() -- A car at 7.4 m/s within sight but not yet needing a stop asks nothing.
        local w=harness(face(NOSE+1.2))
        local pose=level();pose.velocity={0,0,7.4}
        check(steps(w,pose,20)==nil and math.abs(pushed(w))<500,"nothing before it is needed: "..pushed(w))
    end)
    case(function() -- Braking for a car and then hopping or steering off it before the bumper is no crash.
        local w=harness(face(NOSE+.6))
        local pose=level();pose.velocity={0,0,7.4}
        check(steps(w,pose,3)==nil and pushed(w)<-3000,"the bike brakes for the car")
        w.ground=flat
        check(steps(w,pose,90)==nil,"and once the car is no longer ahead the ride goes on")
    end)
    case(function() -- Going over the bars tips the rays off the car: the face it hit still holds the bike.
        local w=harness(face(NOSE+.1))
        local pose=level();pose.velocity={0,0,7.4}
        check(steps(w,pose,1)==nil,"the crash begins at the bumper")
        pose.rotation=pitch_of(-math.rad(40))
        check(steps(w,pose,3)==nil and pushed(w)<-3000,"pitched over, it is still held off the car: "..pushed(w))
    end)
    case(function() -- A car met at an angle is pushed off along its own face.
        local w=harness(face(NOSE+.2,M.unit({-.5,0,-.87})))
        local pose=level();pose.velocity={0,0,5}
        check(steps(w,pose,1)==nil and w.submits[#w.submits].force.x<-1000,"the push follows the face")
    end)
    case(function() -- Pedalling into a car it is against does not drive it on.
        local w=harness(face(NOSE+.02))
        local pose=level();pose.velocity={0,0,.1}
        check(steps(w,pose,3)==nil,"a bike against a car is ridden")
        w.press_a()
        check(steps(w,pose,6)==nil and pushed(w)<50,"pedalling stops at the bumper: "..pushed(w))
        local free=harness(flat)
        check(steps(free,pose,3)==nil,"the same bike on open ground")
        free.press_a()
        check(steps(free,pose,6)==nil and pushed(free)>100,"is driven by A: "..pushed(free))
    end)
    case(function() -- A ramp or a bank across the way is ridden up, not stopped at, even met fast and close.
        local w=harness(face(NOSE+.02,M.unit({0,.8,-.6})))
        local pose=level();pose.velocity={0,0,7}
        check(steps(w,pose,20)==nil and math.abs(pushed(w))<500,"a face this far from steep is a ramp: "..pushed(w))
    end)
    case(function() -- Up a tight quarter pipe the front wheel is already on: what is ahead is the same curve, steep only to the bike.
        local under=M.unit({0,.64,-.77})
        local function climbing(ahead)
            local w=harness(function(from,to,count,i)
                if count==2 and i==1 then return hit(from,to,0,under) end
                return ahead(from,to)
            end)
            local pose=level();pose.velocity={0,0,5}
            check(steps(w,pose,20)==nil,"the bike rides up it")
            return pushed(w)
        end
        local walled,open=climbing(face(NOSE+.1,M.unit({0,.34,-.94}))),climbing(flat)
        check(math.abs(walled-open)<500,"a face the front wheel is climbing is not a wall: "..walled.." against "..open)
    end)
    case(function() -- Already a little into a face at walking pace: pushed back out, by about a quarter of the way it came in.
        local w=harness(face(NOSE-.02))
        local pose=level();pose.velocity={0,0,.5}
        check(steps(w,pose,6)==nil and pushed(w)<-3000 and pushed(w)>-4800,"a soft bounce: "..pushed(w))
    end)
    case(function() -- A wall met at a glance is ridden along.
        local w=harness(face(NOSE+.05,M.unit({.97,0,-.24})))
        local pose=level();pose.velocity={0,0,7}
        check(steps(w,pose,20)==nil and math.abs(pushed(w))<500,"a glancing wall is not stopped at: "..pushed(w))
    end)
    case(function() -- Riding away from the car it just stopped at: nothing holds the bike back.
        local w=harness(face(NOSE+.05))
        local pose=level();pose.velocity={0,0,-1}
        check(steps(w,pose,20)==nil and math.abs(pushed(w))<500,"rolling back from a face is let go: "..pushed(w))
    end)
    case(function() -- Following a moving face is not riding into a parked wall.
        local pose=level();pose.velocity={0,0,3}
        local free=harness(flat)
        check(steps(free,pose,1)==nil,"the comparison bike rolls freely")
        local ordinary=pushed(free)
        for _,speed in ipairs({3,5}) do
            local w=harness(moving_face(NOSE+.03,{0,0,speed}))
            check(steps(w,pose,1)==nil,"a measured moving face does not stop the ride")
            check(math.abs(pushed(w)-ordinary)<1e-6,"a matching or receding face does not brake: "..speed.." / "..pushed(w))
        end
    end)
    case(function() -- An approaching face needs a response to relative speed, even at a slow bike speed.
        local pose=level();pose.velocity={0,0,1}
        local parked=harness(face(NOSE+.1))
        local approaching=harness(moving_face(NOSE+.1,{0,0,-3}))
        check(steps(parked,pose,1)==nil and steps(approaching,pose,1)==nil,"both measured faces are admitted")
        check(pushed(approaching)<pushed(parked)-3000,"the approaching face is braked at its relative speed")
    end)
    case(function() -- Sliding sideways along an angled face changes neither its gap nor closing speed.
        local normal=M.unit({-.5,0,-.87})
        local tangent={-normal[3]*4,0,normal[1]*4}
        local pose=level();pose.velocity={0,0,2}
        local parked=harness(face(NOSE+.05,normal))
        local sliding=harness(moving_face(NOSE+.05,tangent,normal))
        check(steps(parked,pose,1)==nil and steps(sliding,pose,1)==nil,"the angled faces are measured")
        local a,b=parked.submits[1].force,sliding.submits[1].force
        check(M.length({a.x-b.x,a.y-b.y,a.z-b.z})<1e-4,"only normal motion changes a face's response")
        local pa,pb=parked.ride:status().metrics.samples,sliding.ride:status().metrics.samples
        check(math.abs(pa[#pa].ahead_gap-pb[#pb].ahead_gap)<1e-6,"tangential translation does not move the plane toward the bike")
    end)
    case(function() -- The measured obstacle plane and the bike use the same one-step forecast.
        local pose=level();pose.velocity={0,0,3}
        local parked,moving=harness(face(NOSE+.5)),harness(moving_face(NOSE+.5,{0,0,2}))
        check(steps(parked,pose,1)==nil and steps(moving,pose,1)==nil,"both faces are in reach")
        local pa,pb=parked.ride:status().metrics.samples,moving.ride:status().metrics.samples
        check(math.abs(pb[#pb].ahead_gap-pa[#pa].ahead_gap-2*h)<1e-6,"the moving plane advances by its measured normal speed for one step")
    end)
    case(function() -- Unknown obstacle motion is not silently treated as a parked car.
        local pose=level();pose.velocity={0,0,3}
        local free,unknown=harness(flat),harness(moving_face(NOSE+.02,nil))
        check(steps(free,pose,1)==nil and steps(unknown,pose,1)==nil,"unknown face motion leaves the ride available")
        check(math.abs(pushed(unknown)-pushed(free))<1e-6,"unknown motion supplies no invented collision push")
    end)
    case(function() -- A moving face cannot keep a stationary hold after the rays lose it in a crash.
        local pose=level();pose.velocity={0,0,3}
        local w=harness(moving_face(NOSE+.03,{0,0,-2}))
        w.prompt=true
        check(steps(w,pose,1)==nil,"the moving impact starts")
        check(w.submits[1].torque.x-w.model.torque[1]>1000,"relative impact speed starts the crash")
        pose.rotation=pitch_of(-math.rad(40));pose.velocity={0,0,2}
        w.ground=flat
        check(steps(w,pose,2)==nil,"the rider still tips after losing the moving face")
        check(pushed(w)>-2500,"an old moving surface cannot pin the bike to its last point: "..pushed(w))
    end)
    case(function() -- A previously parked face that starts moving gives up its stationary crash hold.
        local pose=level();pose.velocity={0,0,7.4}
        local w=harness(face(NOSE+.03));w.prompt=true
        check(steps(w,pose,1)==nil and w.submits[1].torque.x-w.model.torque[1]>1000,"the parked impact starts")
        w.ground=moving_face(NOSE+.03,{0,0,5})
        check(steps(w,pose,1)==nil,"the next query measures the face moving")
        w.ground=flat;pose.rotation=pitch_of(-math.rad(40));pose.velocity={0,0,2}
        check(steps(w,pose,2)==nil and pushed(w)>-2500,"the old stationary point no longer holds the bike")
    end)
    case(function() -- Motion on the old face still clears its hold when another face asks for a stronger stop.
        local pose=level();pose.velocity={0,0,7.4}
        local w=harness(face(NOSE+.03));w.prompt=true
        check(steps(w,pose,1)==nil,"the original stationary face starts the impact")
        local moving=moving_face(NOSE+.03,{0,0,5})
        local other=face(.36-Geometry.com[3]+.03)
        w.ground=function(from,to,count,i)
            if count==4 then
                if i==1 then return moving(from,to) elseif i==2 then return other(from,to) end
                return clear()
            end
            return flat(from,to)
        end
        check(steps(w,pose,1)==nil,"the old face moves while a nearer static face asks for the stop")
        w.ground=flat;pose.rotation=pitch_of(-math.rad(40));pose.velocity={0,0,2}
        check(steps(w,pose,2)==nil and pushed(w)>-2500,"the unselected moving face leaves no old stationary hold")
    end)
    case(function() -- A receding tyre-lane face cannot hide an approaching face at a bar end.
        local near=moving_face(NOSE+.03,{0,0,4})
        local other=moving_face(NOSE+.2,{0,0,-4},M.unit({-.5,0,-.87}))
        local w=harness(function(from,to,count,i)
            if count==4 then
                if i==1 then return near(from,to) elseif i==2 then return other(from,to) end
                return clear()
            end
            return flat(from,to)
        end)
        local pose=level();pose.velocity={0,0,4}
        check(steps(w,pose,1)==nil,"two moving faces are measured")
        check(w.submits[1].force.x<-2000,"the approaching face supplies its own response direction")
    end)
    case(function() -- Coplanar faces with different velocities cannot combine one gap with the other's closing speed.
        local near=moving_face(NOSE-.06,{0,0,2})
        local other=moving_face(NOSE-.06,{0,0,.8})
        local w=harness(function(from,to,count,i)
            if count==4 then
                if i==1 then return near(from,to) elseif i==2 then return other(from,to) end
                return clear()
            end
            return flat(from,to)
        end)
        local pose=level();pose.velocity={0,0,2}
        local free=harness(flat)
        check(steps(w,pose,1)==nil and steps(free,pose,1)==nil,"the different moving surfaces are measured")
        check(math.abs(pushed(w)-pushed(free))<1e-6,"neither measured surface needs the combined invented stop")
    end)
    case(function() -- A face moving in front of a ramp is no longer hidden by that ramp.
        local low=face(NOSE+.2,M.unit({0,.7,-.71}))
        local function scene(velocity)
            local high=moving_face(NOSE+.25,velocity)
            return harness(function(from,to,count,i)
                if count==4 then return i==4 and low(from,to) or high(from,to) end
                return flat(from,to)
            end)
        end
        local parked,approaching=scene({0,0,0}),scene({0,0,-10})
        local pose=level();pose.velocity={0,0,1}
        check(steps(parked,pose,1)==nil and steps(approaching,pose,1)==nil,"the low ramp and both face positions are measured")
        check(pushed(approaching)<pushed(parked)-3000,"ramp and face ordering uses the same forecast time")
    end)
    case(function() -- Selecting a different face cannot inherit the previous face's impact speed.
        local pose=level();pose.velocity={0,0,5}
        local w=harness(moving_face(NOSE+.5,{0,0,-2}));w.prompt=true
        check(steps(w,pose,1)==nil and pushed(w)<-3000,"the distant approaching face asks for braking")
        check(math.abs(w.submits[1].torque.x-w.model.torque[1])<1e-4,"the distant face has not been hit")
        w.ground=moving_face(NOSE+.02,{0,0,4})
        check(steps(w,pose,1)==nil,"the next measured face closes slowly")
        check(math.abs(w.submits[#w.submits].torque.x-w.model.torque[1])<1e-4,"the new face does not cause the old face's crash")
    end)
    -- Rolls a bike along z, pedal off, over ground(z), which gives the height there and the slope dy/dz. Each hub
    -- rolls a wheel radius off the plane its ray found the step before, so it meets a new surface a step after its
    -- ray does, as a hub's ray does in game: a kerb is under the ray while the wheel is still at road height, and a
    -- hill is followed. lift(i), if given, raises both hubs that far off those planes on step i, at a vertical speed;
    -- wheels in the air keep the planes they left, and come down onto whatever is under them. ahead, if given,
    -- answers the rays along the road; they find nothing otherwise. Commands move the bike along z two steps after
    -- they are sent. Returns the speed after each step, for each wheel the steps it struck a kerb on and the height
    -- it struck, and the push along z each step sent.
    local AXLES=Geometry.front_axle[3]-Geometry.rear_axle[3]
    local function roll_over(ground,speed,count,lift,ahead)
        local w=harness(function(from,to)
            if math.abs(to.y-from.y)<math.abs(to.z-from.z) then return ahead and ahead(from,to) or clear() end
            local y,k=ground(from.z)
            return hit(from,to,y,M.unit({0,1,-k}))
        end)
        w.prompt=true
        local z,v,sent,speeds,struck,last,flying=0,speed,{},{},{{},{}},{},false
        local function height(wheel,at)
            local g=last[wheel] or {at,ground(at)}
            return g[2]+g[3]*(at-g[1])+R*math.sqrt(1+g[3]*g[3])
        end
        for i=1,count do
            if sent[i-2] then v+=sent[i-2]*h/Geometry.mass end
            z+=v*h
            local up,climb=0,0
            if lift then up,climb=lift(i) end
            if up~=0 then flying=true elseif flying then flying=false;table.clear(last) end
            local rear,pitch=height(2,z)+up,0
            for _=1,4 do pitch=math.asin((height(1,z+AXLES*math.cos(pitch))+up-rear)/AXLES) end
            local front=z+AXLES*math.cos(pitch)
            if up==0 then last[1],last[2]={front,ground(front)},{z,ground(z)} end
            local rotation=pitch_of(-pitch)
            local before=#w.submits
            local out=w.step({position=M.add({0,rear,z},M.turn(rotation,M.sub(Geometry.com,Geometry.rear_axle))),
                rotation=rotation,velocity={0,climb,v}})
            check(not out.stop_requested,"the bike rides on: "..tostring(out.issue))
            local row=out.metrics.samples[#out.metrics.samples]
            if row.front_curb then table.insert(struck[1],{i,row.front_curb}) end
            if row.rear_curb then table.insert(struck[2],{i,row.rear_curb}) end
            sent[i]=#w.submits>before and w.submits[#w.submits].force.z or 0
            speeds[i]=v
        end
        return speeds,struck,sent
    end
    local function kerb(edge,top) return function(z) return z>=edge and top or 0,0 end end
    local function ramp(edge,slope) return function(z) if z<edge then return 0,0 end return (z-edge)*slope,slope end end
    local function none(struck) return #struck[1]==0 and #struck[2]==0 end
    local STEPS=90
    local road=roll_over(kerb(math.huge,0),7.4,STEPS)
    for _,top in ipairs({.15,.18}) do
        case(function() -- A kerb costs speed, once a wheel, as a tyre striking a step does.
            local speeds,struck=roll_over(kerb(3,top),7.4,STEPS)
            check(#struck[1]==1 and #struck[2]==1,"each wheel strikes a "..top.." m kerb once: "..#struck[1].." "..#struck[2])
            local front,rear=struck[1][1],struck[2][1]
            check(math.abs(front[2]-top)<.005 and math.abs(rear[2]-top)<.005,"as high as it is: "..front[2].." "..rear[2])
            local function lost(i) return road[i]-speeds[i] end
            -- A quarter of the speed per wheel radius of kerb, less what the still spinning wheels give back.
            local first=.25*speeds[front[1]]*top/R
            local second=first+.25*speeds[rear[1]]*top/R
            check(lost(front[1])<.01,"nothing before the front wheel reaches it: "..lost(front[1]))
            check(lost(rear[1]-1)>.85*first and lost(rear[1]-1)<=first,"the front wheel's share: "..lost(rear[1]-1).." of "..first)
            check(lost(rear[1]+6)>.85*second and lost(rear[1]+6)<=second,"and the rear wheel's: "..lost(rear[1]+6).." of "..second)
            check(math.abs(lost(STEPS)-lost(rear[1]+6))<.1,"and nothing more on top of it")
        end)
    end
    case(function() -- A 2 cm step in the road is ridden over for nothing.
        local speeds,struck=roll_over(kerb(3,.02),7.4,STEPS)
        check(none(struck) and math.abs(road[STEPS]-speeds[STEPS])<.02,"no strike: "..#struck[1].." "..#struck[2])
    end)
    case(function() -- A plain hill costs nothing, met from flat at the speed whose rise in a step reads as a kerb's.
        for _,degrees in ipairs({4,12,17}) do
            for phase=0,4 do
                local _,struck=roll_over(ramp(3+phase*.025,math.tan(math.rad(degrees))),7.4,STEPS)
                check(none(struck),"a "..degrees.." degree ramp is no kerb: "..#struck[1].." "..#struck[2].." at "..phase)
            end
        end
    end)
    -- Comes down at 3 m/s from 26.5 cm, through the ground it left on step 27, onto what is under it on step 28.
    local function drop(i)
        if i<=20 or i>27 then return 0,0 end
        return .265-(i-21)*.05,-3
    end
    case(function() -- A landing closes its gaps as fast as a kerb, onto ground that stays where it was.
        local speeds,struck=roll_over(kerb(math.huge,0),7.4,STEPS,drop)
        check(none(struck) and math.abs(road[STEPS]-speeds[STEPS])<.05,"a landing is no kerb: "..#struck[1].." "..#struck[2])
    end)
    case(function() -- A landing on a knuckle, a flat deck turning down a slope, is no kerb either.
        -- The front hub is over the deck's edge as it lands, at each point of one step's travel. A ray that crosses the
        -- edge then finds a point above the slope's plane carried back, as a kerb's top is, but under the deck's.
        local reach=AXLES
        for i=1,27 do reach+=road[i]*h end
        for _,degrees in ipairs({15,16,17}) do
            for phase=0,10 do
                local _,struck=roll_over(ramp(reach-phase*.0125,-math.tan(math.rad(degrees))),7.4,STEPS,drop)
                check(none(struck),"a knuckle at "..degrees.." degrees is no kerb: "..#struck[1].." "..#struck[2].." at "..phase
                    ..(struck[1][1] and " struck "..struck[1][1][2] or ""))
            end
        end
    end)
    local function hop(lift) return function(i) return i>12 and i<=32 and lift or 0,0 end end
    case(function() -- Hopped up a kerb, the wheels pass its edge in the air and strike nothing.
        local _,struck=roll_over(kerb(3,.15),7.4,STEPS,hop(.25))
        check(none(struck),"a hop up a kerb costs nothing: "..#struck[1].." "..#struck[2])
        -- Nor when the tyres clear its top by only 2 cm.
        _,struck=roll_over(kerb(3,.15),7.4,STEPS,hop(.17))
        check(none(struck),"a hop that just clears a kerb costs nothing: "..#struck[1].." "..#struck[2])
    end)
    case(function() -- A hop that falls short of a kerb strikes it, with the part of it the tyres did not clear.
        for _,lift in ipairs({.04,.10}) do
            local speeds,struck=roll_over(kerb(3,.15),7.4,STEPS,hop(lift))
            local base=roll_over(kerb(math.huge,0),7.4,STEPS,hop(lift))
            check(#struck[1]==1 and #struck[2]==1,"each wheel hopped "..lift.." m strikes a .15 m kerb once: "..#struck[1].." "..#struck[2])
            local front,rear=struck[1][1],struck[2][1]
            local short=.15-lift
            check(front and rear and math.abs(front[2]-short)<.005 and math.abs(rear[2]-short)<.005,
                "as much as it fell short: "..tostring(front and front[2]).." "..tostring(rear and rear[2]).." of "..short)
            -- A quarter of the speed per wheel radius of that, a wheel, against the same hop over the bare road.
            local owed=.25*speeds[front[1]]*short/R+.25*speeds[rear[1]]*short/R
            local lost=base[STEPS]-speeds[STEPS]
            check(lost>.85*owed and lost<=owed,"and the speed it owes: "..lost.." of "..owed)
        end
    end)
    -- Held over the road, then coming down at 3 m/s, 5 cm a step: the tyres are over a kerb's top by over on step at-1,
    -- 5 cm lower on step at, and on whatever is under them from the step after.
    local function fall(over,at)
        return function(i)
            if i<=12 or i>at then return 0,0 end
            local left=math.min(at-1-i,2)
            return .15+over+.05*left,left<2 and -3 or 0
        end
    end
    -- Where a kerb's edge lies phase of the way along the front hub's travel on step at, for that lift.
    local function edge_at(lift,at,phase)
        local speeds=roll_over(kerb(math.huge,0),7.4,STEPS,lift)
        local reach=AXLES
        for i=1,at-1 do reach+=speeds[i]*h end
        return reach+phase*speeds[at]*h
    end
    case(function() -- A hop coming down onto a kerb's top pays for what the tyre did not clear at the edge, not for landing.
        -- The front hub passes the edge as the tyres come down: a tenth to three tenths of the way through the step.
        for _,phase in ipairs({.1,.2,.3}) do
            -- 2 cm over the top a step before, 0.5 to 1.5 cm over it at the edge, then 3 cm into the top as it lands.
            local lift=fall(.02,19)
            local _,struck=roll_over(kerb(edge_at(lift,19,phase),.15),7.4,STEPS,lift)
            check(#struck[1]==0,"a front tyre over the top at the edge strikes nothing: "..#struck[1]
                ..(struck[1][1] and " struck "..struck[1][1][2] or "").." at "..phase)
            check(#struck[2]==1 and math.abs(struck[2][1][2]-.15)<.005,"and the rear, rolled into it after, strikes it all: "
                ..#struck[2]..(struck[2][1] and " struck "..struck[2][1][2] or "").." at "..phase)
        end
        -- Short at the edge, wherever in the step it lies: it strikes for the depth there, give or take half the 5 cm
        -- the tyre came down in the step. 2 cm short a step before and late in the step is 6.5 cm short at the edge.
        for _,over in ipairs({-.045,-.02}) do
            for _,phase in ipairs({.1,.3,.5,.7,.9}) do
                local lift=fall(over,19)
                local _,struck=roll_over(kerb(edge_at(lift,19,phase),.15),7.4,STEPS,lift)
                local short=-over+.05*phase
                local front=struck[1][1] and struck[1][1][2]
                if short>=.05 then
                    check(#struck[1]==1 and math.abs(front-short)<=.026,"a front tyre short at the edge strikes about that: "
                        ..#struck[1].." struck "..tostring(front).." of "..short.." at "..phase)
                else
                    check(#struck[1]<=1 and (front or 0)<=short+.026,"a tyre a little short strikes no more than half a step over: "
                        ..#struck[1].." struck "..tostring(front).." of "..short.." at "..phase)
                end
            end
        end
    end)
    case(function() -- A kerb struck while braking for a car: its push adds to the stop's rather than taking its place.
        local car=face(3+R+.55)
        local _,struck,both=roll_over(kerb(3,.15),7.4,24,nil,car)
        local _,_,stop=roll_over(kerb(math.huge,0),7.4,24,nil,car)
        local at=struck[1][1] and struck[1][1][1]
        check(at~=nil and stop[at]<-3000,"the bike brakes for the car as the front wheel strikes: "..tostring(at and stop[at]))
        check(both[at]-stop[at]<-4000,"and the kerb takes its own share on top: "..both[at].." against "..stop[at])
    end)
    -- A bike pitched this many degrees nose up on its rear wheel, the rear axle where a level bike's is.
    local function wheelie(degrees,speed)
        local rotation=pitch_of(-math.rad(degrees))
        local rear=M.turn(rotation,M.sub(Geometry.rear_axle,Geometry.com))
        local axle=Geometry.rear_axle[3]-Geometry.com[3]
        return {position={0,R-rear[2],axle-rear[3]},rotation=rotation,velocity={0,0,speed or 0}}
    end
    -- Rides the pose a few steps on a neutral pad, then with the right stick part way back for `count` steps.
    local function in_manual(w,pose,count)
        check(steps(w,pose,3)==nil,"riding before the manual")
        w.set_pad(-.53)
        return steps(w,pose,count)
    end
    -- A nose manual's pose: pitched this far nose down on its front wheel, and riding it with the stick part way forward.
    local function nose_down(degrees,speed)
        local rotation=pitch_of(math.rad(degrees))
        local front=M.turn(rotation,M.sub(Geometry.front_axle,Geometry.com))
        local axle=Geometry.front_axle[3]-Geometry.com[3]
        return {position={0,R-front[2],axle-front[3]},rotation=rotation,velocity={0,0,speed or 0}}
    end
    local function in_nose_manual(w,pose,count)
        check(steps(w,pose,3)==nil,"riding before the nose manual")
        w.set_pad(.53)
        return steps(w,pose,count)
    end
    case(function() -- The right stick part way back lifts the front, through Mapping, the stage and the packet.
        local w=harness(flat)
        local pose=level();pose.velocity={0,0,4}
        check(in_manual(w,pose,12)==nil,"a manual is ridden")
        check(w.controls.manual>.4,"the manual reaches the stage: "..tostring(w.controls.manual))
        check(w.submits[#w.submits].torque.x< -150,"and the packet lifts the nose: "..w.submits[#w.submits].torque.x)
        -- The drawn shift follows the physics' from rest, about .4 s for the whole of it; this harness accepts every
        -- other step.
        local shown
        for _=1,24 do shown=w.step(pose).presentation_pose end
        check(shown.rider_shift~=nil and shown.rider_shift>.05 and shown.rider_shift<=.2,
            "the rider is drawn shifted back by the weight the lift takes: "..tostring(shown.rider_shift))
        local still=harness(flat)
        local ridden=level();ridden.velocity={0,0,4}
        local plain
        for _=1,15 do plain=still.step(ridden).presentation_pose end
        local fields=0
        for _ in pairs(plain) do fields+=1 end
        check(fields==8 and plain.rider_shift==nil,"a neutral pad keeps ordinary riding's eight-field pose: "..fields)
    end)
    case(function() -- Going over the bars the manual is let go: the stage gets none while the crash runs.
        local w=harness(flat)
        local pose=level();pose.velocity={0,0,7.5}
        check(in_manual(w,pose,10)==nil and w.controls.manual>.4,"in a manual at speed")
        pose.velocity={0,0,7.2}
        check(steps(w,pose,1)==nil,"the first step of the hit")
        pose.velocity={0,0,.8}
        check(steps(w,pose,3)==nil,"the hit")
        check(w.controls.manual==0 and w.controls.nose_manual==0,"no manual reaches the stage in a crash: "..tostring(w.controls.manual))
        check(w.controls.nose_manual_held==false,"nor a stick held for a nose manual: "..tostring(w.controls.nose_manual_held))
    end)
    case(function() -- In a manual a parked car is still seen: pitched 32 degrees, the bike's own lanes climbed over it.
        local w=harness(face(NOSE+.5))
        local pose=wheelie(32,7)
        check(steps(w,pose,3)==nil,"riding at the car")
        w.set_pad(-.53)
        local braked,manual=0,false
        for _=1,12 do
            local before=#w.submits
            check(not w.step(pose).stop_requested,"riding at the car in a manual")
            manual=manual or w.controls.manual>.4
            if manual and #w.submits>before then braked=math.min(braked,w.submits[#w.submits].force.z) end
        end
        check(manual and braked< -1000,"the car ahead brakes the bike in its manual: "..braked)
    end)
    case(function() -- A kerb's bevel under the rear wheel of a manual does not hide the car: the lanes stay on the ground.
        -- In a manual the lanes lie on the ground under the rear wheel. A bevel row there ({0,.35,-.94}) laid them
        -- about 70 degrees over for its step, and the car at stopping distance was not seen.
        local bevel=M.unit({0,.35,-.94})
        local function crossing(car)
            local over=false
            local w=harness(function(from,to,count,i)
                if over and count==2 and i==2 then return hit(from,to,0,bevel) end
                return car(from,to)
            end)
            w.prompt=true
            local pose=wheelie(32,7)
            check(steps(w,pose,3)==nil,"riding at the car")
            w.set_pad(-.53)
            local rows,manual={},false
            for k=1,24 do
                over=k==13
                local before=#w.submits
                local out=w.step(pose)
                check(not out.stop_requested and #w.submits>before,"step "..k.." of the crossing is sent")
                local row=out.metrics.samples[#out.metrics.samples]
                -- Ride lays the lanes level for the manual of the step it accepted before.
                rows[k]={push=w.submits[#w.submits].force.z,seen=row.ahead_gap~=nil,manual=manual}
                manual=w.model.manual_active==true
            end
            return rows
        end
        local car,road=crossing(face(NOSE+.5)),crossing(flat)
        -- The bevel's row is a hard knock for the kernel too, which loses the manual for a step after it; the lanes
        -- are then on the bike, pitched past where a car's face counts as one. That step is the kernel's, not this.
        local held=0
        for k=8,24 do
            if car[k].manual then held+=1;check(car[k].seen,"in the manual the car is seen on step "..k) end
        end
        check(car[13].manual and held>=14,"the manual is held over the bevel and through most of the crossing: "..held)
        check(car[13].push-road[13].push< -5000,"and the stop pushes on the bevel's step: "..car[13].push.." against "..road[13].push)
    end)
    case(function() -- A slow manual over a kerb's bevel comes back after the bevel's step, as a faster one does.
        -- The manual's speed is taken along the ground under the wheels, which the bevel's row tilts nearly upright
        -- for its step: 1.6 to 2.5 m/s read .53 to .84. Read as a manual that had slowed to a walk, it kept the manual
        -- from starting again until the stick was let go, and the front came down onto the sidewalk.
        local bevel=M.unit({0,.35,-.94})
        for _,speed in ipairs({1.6,2,2.5,4}) do
            local over=false
            local w=harness(function(from,to,count,i)
                if over and count==2 and i==2 then return hit(from,to,0,bevel) end
                return flat(from,to)
            end)
            w.prompt=true
            local pose=wheelie(32,speed)
            check(steps(w,pose,3)==nil,"riding at the kerb at "..speed.." m/s")
            w.set_pad(-.53)
            local line=""
            for k=1,40 do
                over=k==13
                check(not w.step(pose).stop_requested,"step "..k.." over the kerb at "..speed.." m/s")
                line..=w.model.manual_active and "M" or "."
            end
            check(string.match(line,"^%.*M+%.?M+$")~=nil and #string.match(line,"M+$")>=20,
                "at "..speed.." m/s the manual is back a step after the bevel and held to the end: "..line)
        end
    end)
    case(function() -- A kerb's bevel read on two rows in a row, at a slow manual's 2 m/s, still does not hide the car.
        local bevel=M.unit({0,.35,-.94})
        local over=false
        local w=harness(function(from,to,count,i)
            if over and count==2 and i==2 then return hit(from,to,0,bevel) end
            return face(NOSE+.5)(from,to)
        end)
        w.prompt=true
        local pose=wheelie(32,2)
        check(steps(w,pose,3)==nil,"riding at the car")
        w.set_pad(-.53)
        local line,missed="",0
        for k=1,24 do
            over=k==13 or k==14
            local out=w.step(pose)
            check(not out.stop_requested,"step "..k.." of the crossing")
            local seen=out.metrics.samples[#out.metrics.samples].ahead_gap~=nil
            local manual=w.model.manual_active==true
            line..=(manual and "M" or ".")..(seen and "S" or "_")
            if k>=8 and manual and not seen then missed+=1 end
        end
        check(missed==0 and string.match(line,"MSMSMS$")~=nil,"in the manual the car is seen on every step from the 8th: "..line)
    end)
    case(function() -- In a manual up a ramp met at a kink, the car stop takes the ramp as the ground and sees a car on it in time.
        -- The ramp's normal is past 18 degrees from level and more than .2 rad from the road's, so it was never taken
        -- as the ground: the lanes stayed on the road behind and ran into the ramp ahead. A car 3 m up a 20 degree
        -- ramp was first seen 13 cm off at 7 m/s, and one up 25 degrees only once it was reached. Rays are answered
        -- by a plain ray and plane scene, every ray the same way, the rear hub rolling along the road and then
        -- parallel to the ramp, the bike held 32 degrees up from the ground under it.
        local function scene(theta,wall_at)
            local c,sn=math.cos(theta),math.sin(theta)
            local normal={0,c,-sn}
            local function height(z) return z<0 and 0 or z*sn/c end
            local base={0,wall_at*sn,wall_at*c}
            local surfaces={
                {p={0,0,0},n={0,1,0},ok=function(q) return q[3]<0 end},
                {p={0,0,0},n=normal,ok=function(q) return q[3]>=0 end},
                {p=base,n={0,0,-1},ok=function(q) local k=q[2]-height(q[3]) return k>=0 and k<=1.5 end},
            }
            return function(from,to)
                local f,d={from.x,from.y,from.z},{to.x-from.x,to.y-from.y,to.z-from.z}
                local best,bn,bp
                for _,surface in surfaces do
                    local den=M.dot(d,surface.n)
                    if den<0 then
                        local t=M.dot(M.sub(surface.p,f),surface.n)/den
                        if t>=0 and t<=1 then
                            local q=M.add(f,M.mul(d,t))
                            if surface.ok(q) and (not best or t<best) then best,bn,bp=t,surface.n,q end
                        end
                    end
                end
                if not best then return clear() end
                return {status="hit",position=vector.create(bp[1],bp[2],bp[3]),fraction=best,normal=vector.create(bn[1],bn[2],bn[3]),
                    surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
            end
        end
        local function first_seen(degrees,speed)
            local theta=math.rad(degrees)
            local w=harness(scene(theta,3))
            w.prompt=true
            local touch=-R*math.tan(theta/2)
            local s=touch-speed*h*16
            local first,manual
            for k=1,3+16+24 do
                if k==4 then w.set_pad(-.53) end
                local hub,slope={0,R,s},0
                if s>touch then hub,slope=M.add({0,R,touch},M.mul({0,math.sin(theta),math.cos(theta)},s-touch)),theta end
                local rotation=pitch_of(-(math.rad(32)+slope))
                local p=M.sub(hub,M.turn(rotation,M.sub(Geometry.rear_axle,Geometry.com)))
                local out=w.step({position=p,rotation=rotation,velocity=M.mul({0,math.sin(slope),math.cos(slope)},speed)})
                check(not out.stop_requested,"step "..k.." up the "..degrees.." degree ramp")
                local gap=out.metrics.samples[#out.metrics.samples].ahead_gap
                if slope>0 and gap and not first then first,manual=gap,w.model.manual_active==true end
                s+=speed*h
            end
            return first,manual
        end
        for _,degrees in ipairs({20,25}) do
            local first,manual=first_seen(degrees,7)
            check(manual==true and first and first>.8,string.format("up %d degrees at 7 m/s, in the manual the car is first seen %s m off",
                degrees,tostring(first and string.format("%.2f",first))))
        end
    end)
    case(function() -- Going over the bars at a car from a manual, the manual is let go from the crash's first step.
        -- The pitched bike's own lanes do not count a car's face as one; the manual's level lanes find it already close.
        local w=harness(face(NOSE+.3))
        w.prompt=true
        local pose=wheelie(32,7)
        check(steps(w,pose,3)==nil,"riding at the car")
        w.set_pad(-.53)
        local first,sent,before_crash=nil,nil,false
        for k=1,20 do
            local before=#w.submits
            check(not w.step(pose).stop_requested and #w.submits>before,"step "..k.." is sent")
            -- The crash's torque, nose down on top of the stage's, marks the step it starts.
            if not first and w.submits[#w.submits].torque.x-w.model.torque[1]>1000 then first,sent=k,w.controls end
            if not first then before_crash=before_crash or w.controls.manual>.4 end
        end
        check(before_crash and first,"the manual is up before the crash comes: "..tostring(first))
        check(sent.manual==0 and sent.nose_manual==0 and sent.pedal==0,
            "and the crash's first step sends no manual: "..sent.manual.." "..sent.nose_manual.." "..sent.pedal)
    end)
    case(function() -- A quarter pipe ahead of a manual is still a ramp, not a wall.
        local function quarter(ahead_of)
            local w=harness(function(from,to,count,i)
                if math.abs(to.z-from.z)>4*math.abs(to.y-from.y) and math.abs(to.z-from.z)>math.abs(to.x-from.x) then
                    if from.y<.3 then return face(NOSE+.2,M.unit({0,.7,-.71}))(from,to) end
                    return ahead_of(from,to)
                end
                return flat(from,to)
            end)
            check(in_manual(w,wheelie(30,6),12)==nil,"the manual rides at it")
            return pushed(w)
        end
        local walled,open=quarter(face(NOSE+.6,M.unit({0,.17,-.98}))),quarter(flat)
        check(math.abs(walled-open)<500,"a quarter pipe ahead of a manual is not a wall: "..walled.." against "..open)
    end)
    case(function() -- A held manual is not a fall; a bike gone over backwards still is.
        local w=harness(flat)
        check(in_manual(w,wheelie(36,4),120)==nil,"36 degrees on the rear wheel rides on")
        local over=harness(flat)
        local at=in_manual(over,wheelie(70,4),40)
        check(at==18-3,"70 degrees from the surface ends after its .3 s: "..tostring(at))
    end)
    case(function() -- A held nose manual is not a fall; a bike gone over the bars still is.
        local w=harness(flat)
        check(steps(w,nose_down(31,4),3)==nil,"riding before the nose manual")
        w.set_pad(.53)
        local engaged
        for i=1,120 do
            local out=w.step(nose_down(31,4))
            check(not out.stop_requested,"31 degrees on the front wheel rides on at step "..i..": "..tostring(out.issue))
            if not engaged and w.model and w.model.nose_manual_active==true then engaged=i end
        end
        check(engaged and engaged<=8,"the stick puts the bike in the nose manual from step "..tostring(engaged))
        local over=harness(flat)
        local at=in_nose_manual(over,nose_down(70,4),40)
        check(at==18-3,"70 degrees over the front ends after its .3 s, as over the back does: "..tostring(at))
    end)
    case(function() -- In a nose manual a parked car is still seen: the lanes are laid from the front wheel on the ground.
        -- Laid on the bike pitched nose down, the lanes started .44 to .56 m up at 20 degrees and a car .5 m past the
        -- tyre at 7 m/s asked no push (-29 N).
        local knee=.5 -- How high ride_runtime's three high lanes (AHEAD_RAYS) sit over the ground they are laid on.
        for _,degrees in ipairs({20,25.6,31,36}) do
            for _,gap in ipairs({.5,1}) do
                -- The height each of the three high lanes starts at, on the last look.
                local car,heights=face(NOSE+gap),{}
                local w=harness(function(from,to,count,i)
                    if count==4 and i<=3 then heights[i]=from.y end
                    return car(from,to)
                end)
                local pose=nose_down(degrees,7)
                check(steps(w,pose,3)==nil,"riding at the car")
                w.set_pad(.53)
                local braked,engaged=0,nil
                for i=1,12 do
                    local before=#w.submits
                    check(not w.step(pose).stop_requested,"riding at the car in a nose manual at "..degrees.." degrees")
                    if not engaged and w.model.nose_manual_active==true then engaged=i end
                    if engaged and #w.submits>before then braked=math.min(braked,w.submits[#w.submits].force.z) end
                end
                check(engaged and engaged<=12,"the stick puts the bike in the nose manual at "..degrees.." degrees: "..tostring(engaged))
                for i=1,3 do
                    check(heights[i] and math.abs(heights[i]-knee)<.01,string.format(
                        "lane %d starts at the knees over the ground at %.1f degrees: %s",i,degrees,tostring(heights[i])))
                end
                if gap<1 then
                    check(braked<= -5000,string.format("a car %.1f m past the tyre brakes a nose manual at %.1f degrees: %.0f",gap,degrees,braked))
                else
                    check(braked>= -100,string.format("one %.1f m past it asks nothing yet at %.1f degrees: %.0f",gap,degrees,braked))
                end
            end
        end
    end)
    case(function() -- A kerb's bevel under the front wheel of a nose manual does not hide the car.
        -- In a nose manual the lanes lie on the ground under the front wheel, so a bevel row there ({0,.35,-.94}) is
        -- the rear manual's bevel under its rear wheel. Laid on the bike, the car was missed on every nose manual
        -- step from the 8th, 16 of 16 at 2 m/s.
        local bevel=M.unit({0,.35,-.94})
        local function crossing(car,speed,rows)
            local over=false
            local w=harness(function(from,to,count,i)
                if over and count==2 and i==1 then return hit(from,to,0,bevel) end
                return car(from,to)
            end)
            w.prompt=true
            local pose=nose_down(28,speed)
            check(steps(w,pose,3)==nil,"riding at the car")
            w.set_pad(.53)
            local out_rows,nose={},false
            for k=1,24 do
                over=k==13 or rows==2 and k==14
                local before=#w.submits
                local out=w.step(pose)
                check(not out.stop_requested,"step "..k.." of the crossing at "..speed.." m/s")
                -- Ride lays the lanes for the nose manual of the step it accepted before.
                out_rows[k]={push=#w.submits>before and w.submits[#w.submits].force.z or nil,
                    seen=out.metrics.samples[#out.metrics.samples].ahead_gap~=nil,nose=nose}
                nose=w.model.nose_manual_active==true
            end
            return out_rows
        end
        for _,rows in ipairs({1,2}) do
            for _,speed in ipairs({2,7}) do
                local car=crossing(face(NOSE+.5),speed,rows)
                local line,missed,held="",0,0
                for k=1,24 do
                    line..=(car[k].nose and "N" or ".")..(car[k].seen and "S" or "_")
                    if k>=8 and car[k].nose then held+=1;if not car[k].seen then missed+=1 end end
                end
                local road=crossing(flat,speed,rows)
                check(missed==0 and held>=10,string.format("over %d bevel row(s) at %d m/s the car is seen on every nose manual step from the 8th: %s",
                    rows,speed,line))
                if speed==7 then
                    check(car[13].push and road[13].push and car[13].push-road[13].push<= -3000,
                        string.format("and the stop pushes on the bevel's step: %s against %s",tostring(car[13].push),tostring(road[13].push)))
                end
            end
        end
    end)
    case(function() -- A corner only a bar end meets is still met in a nose manual: the bar ends lead the tyre.
        for _,degrees in ipairs({20,31}) do
            for _,gap in ipairs({.1,.2,.3,.4}) do
                local w=harness(face(NOSE+gap,nil,.2))
                local pose=nose_down(degrees,7)
                check(steps(w,pose,3)==nil,"riding at the corner")
                w.set_pad(.53)
                local braked,engaged=0,false
                for _=1,12 do
                    local before=#w.submits
                    check(not w.step(pose).stop_requested,"riding at the corner in a nose manual")
                    engaged=engaged or w.model.nose_manual_active==true
                    if engaged and #w.submits>before then braked=math.min(braked,w.submits[#w.submits].force.z) end
                end
                check(engaged and braked<= -5000,string.format("a corner %.1f m past the tyre at %d degrees stops the nose manual: %.0f",
                    gap,degrees,braked))
            end
        end
    end)
    case(function() -- Brought to rest at a car in a nose manual, the rear comes down with the front tyre at the bumper, not in it.
        -- The body moves here. As the rear comes down the front hub, .64 m under the centre of mass, swings forward
        -- while the centre of mass stays put: with the stop's closing taken from the centre of mass alone, it saw none,
        -- and the front tyre rolled .25 to .35 m into the car. A manual and plain riding rest at the bumper too.
        local WALL=4.5
        for _,row in ipairs({{.35,2},{.35,3.9},{.53,2},{.53,2.5},{.53,3.9},{1,2.5},{1,3.9},{-.53,2.5},{0,2.5}}) do
            local stick,speed=row[1],row[2]
            local what=string.format("stick %.2f at %.1f m/s",stick,speed)
            local w=harness(face(WALL))
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=speed})
            local deepest,nosed,down=-math.huge,false,nil
            for step=1,260 do
                if step==4 then w.set_pad(stick) end
                local out
                out,b=w.ride_step(b)
                check(not out.stop_requested,what..": the ride goes on: "..tostring(out.issue))
                local nosing=w.model and w.model.nose_manual_active==true
                nosed=nosed or nosing
                if nosed and not nosing and not down then down=step end
                local q=M.normalized(b.orientation)
                local hub=M.add(b.center_of_mass,M.turn(q,M.sub(Geometry.front_axle,Geometry.com)))
                deepest=math.max(deepest,hub[3]+R-WALL)
            end
            if stick>0 then check(nosed and down,what..": into a nose manual, and the rear came down: "..tostring(down)) end
            check(deepest<=.03,string.format("%s: the front tyre goes at most %.3f m into the car",what,deepest))
        end
    end)
    case(function() -- Stopped at a car in a nose manual, the bike comes to rest there with the front tyre at the bumper.
        -- The body moves here. Levelling about the front hub held at the face, the rigid body's centre of mass goes back
        -- .34 m, and the push that does that left the bike rolling back at 1.2 to 1.5 m/s once the rear was down: 1.8 to
        -- 3.2 m off the car 4.3 s in and 5.3 to 7.5 m off it at 10 s, held stick or not. Let go at rest, let go still
        -- rolling, and against a face turned 20 or 40 degrees, the bike is now still a second after the rear lands.
        local WALL=4.5
        for _,row in ipairs({{.35,2,"held",0},{.53,2.5,"held",0},{1,3.9,"held",0},{.53,2,"rest",0},{1,3,"rest",0},
            {.35,2.5,"early",0},{.53,3.5,"early",0},{1,3.9,"early",0},{.53,3,"held",20},{.53,2.5,"held",40},{1,3.5,"held",40},
            {.53,3,"early",40}}) do
            local stick,speed,mode,degrees=row[1],row[2],row[3],row[4]
            local what=string.format("stick %.2f at %.1f m/s, %s, a face turned %d degrees",stick,speed,
                mode=="held" and "held" or mode=="rest" and "let go at rest" or "let go still rolling",degrees)
            local ground,n=turned(WALL,degrees)
            local w=harness(ground)
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=speed})
            local deepest,nosed,lifted,down,released,depth,rolling=-math.huge,false,false,nil,false,nil,nil
            for step=1,400 do
                if step==4 then w.set_pad(stick) end
                local out
                out,b=w.ride_step(b)
                check(not out.stop_requested,what..": the ride goes on: "..tostring(out.issue))
                nosed=nosed or w.model and w.model.nose_manual_active==true
                local q=M.normalized(b.orientation)
                local hub=M.add(b.center_of_mass,M.turn(q,M.sub(Geometry.front_axle,Geometry.com)))
                local rear=M.add(b.center_of_mass,M.turn(q,M.sub(Geometry.rear_axle,Geometry.com)))
                local f,u=M.turn(q,{0,0,1}),M.turn(q,{0,1,0})
                -- How far the tyre's disc reaches past the face.
                depth=R*math.sqrt(M.dot(n,f)^2+M.dot(n,u)^2)-M.dot(M.sub(hub,{0,0,WALL}),n)
                deepest=math.max(deepest,depth)
                rolling=M.dot(b.linear_velocity,f)
                if not released and (mode=="early" and depth>-.3 or mode=="rest" and depth>-.05 and M.length(b.linear_velocity)<.1) then
                    w.set_pad(0) released=true
                end
                lifted=lifted or nosed and rear[2]-R>.05
                if lifted and not down and rear[2]-R<.006 then down=step end
                if down and step==down+60 then break end
            end
            check(nosed and down,what..": into a nose manual, and the rear came down: "..tostring(down))
            check(mode=="held" or released,what..": the stick was let go")
            check(deepest<=(degrees>=40 and .07 or .03),string.format("%s: the front tyre goes at most %.3f m into the car",what,deepest))
            -- Rolling along the bike, not standing up from the lean a turned face gave it.
            check(depth>=-.03 and math.abs(rolling)<.05,string.format("%s: a second after the rear lands the tyre is %.3f m off the car, rolling at %.3f m/s",
                what,-depth,rolling))
        end
    end)
    case(function() -- A 12 cm bump at a jog in a nose manual, the stick past half way: the rider's catch mostly holds it.
        -- The body moves here. The front meets a 12 cm bump .6 m long 1 to 1.8 s into the nose manual. Tipping on over the
        -- bars, the rider snaps the weight back; reaching all of the catch only .5 rad/s past where it starts, it gave
        -- 283 to 554 N m at .8 to .93 rad/s and ran out with the bike past 50 degrees, and these rides went over the bars on
        -- 19 of 36. Below 2.25 m/s the front stops dead at the bump's face and most still go over, a real endo.
        local high,length=.12,.6
        local function height(z) local u=z/length if u<=0 or u>=1 then return 0 end return high*.5*(1-math.cos(2*math.pi*u)) end
        local function slope(z) local u=z/length if u<=0 or u>=1 then return 0 end return high*math.pi*math.sin(2*math.pi*u)/length end
        local total,report=0,{}
        for _,row in ipairs({{2.25,.72},{2.25,1},{2.5,.72},{2.5,1}}) do
            local speed,stick=row[1],row[2]
            local over={}
            for k=0,8 do
                local at=1+k*.1
                local w=harness(profile(height,slope))
                w.prompt=true
                w.set_pad(0)
                local b=World.place(World.terrain.flat(),{speed=speed,z=-(speed*at+.5158)})
                local out
                for _=1,3 do out,b=w.ride_step(b) end
                w.set_pad(stick)
                for _=1,240 do
                    out,b=w.ride_step(b)
                    if out.stop_requested then over[#over+1]=string.format("%.1f",at) break end
                end
            end
            total+=#over
            report[#report+1]=string.format("%.2f m/s stick %.2f: %d of 9 (%s)",speed,stick,#over,table.concat(over,","))
            check(#over<=3,string.format("at %.2f m/s with the stick at %.2f, %d of 9 go over the bars",speed,stick,#over))
        end
        check(total<=8,"at most 8 of 36 go over the bars: "..table.concat(report,"; "))
    end)
    case(function() -- In a nose manual a corner only a bar end meets is rested against, and a face met at a glance ridden past.
        -- The body moves here. Each lane presses with its own part of the bike. With the front hub's travel read in every
        -- lane, the rear coming down shoved the bike .1 to .9 m back off a corner only the left bar end met, and a nose
        -- manual steered at 5.5 to 7.5 m/s into a face turned 5 to 25 degrees went over at 70 to 90 degrees.
        local WALL=4.5
        for _,row in ipairs({{.35,2},{.35,3.9},{.53,3},{1,2},{1,3.9}}) do
            local stick,speed=row[1],row[2]
            local what=string.format("a corner only the left bar end meets, stick %.2f at %.1f m/s",stick,speed)
            local w=harness(face(WALL,nil,.2))
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=speed})
            local deepest,last,nosed=-math.huge,nil,false
            for step=1,300 do
                if step==4 then w.set_pad(stick) end
                local out
                out,b=w.ride_step(b)
                check(not out.stop_requested,what..": the ride goes on: "..tostring(out.issue))
                nosed=nosed or w.model and w.model.nose_manual_active==true
                local q=M.normalized(b.orientation)
                local grip=M.add(b.center_of_mass,M.turn(q,M.sub(Geometry.left_grip,Geometry.com)))
                last=grip[3]+.055*Geometry.scale-WALL
                deepest=math.max(deepest,last)
            end
            check(nosed,what..": into a nose manual")
            check(deepest<=.06,string.format("%s: the bar end goes at most %.3f m into the corner",what,deepest))
            check(last>=-.03 and M.length(b.linear_velocity)<.05,string.format("%s: it rests %.3f m off the corner at %.3f m/s",
                what,-last,M.length(b.linear_velocity)))
        end
        for _,row in ipairs({{5.5,-.75,-15},{6,-1,-5},{6,-.75,-25},{6.5,-1,-15},{6.5,-.75,-25},{7,-1,-15},{7,-.75,-25},{7.5,-1,-25}}) do
            local speed,steer,degrees=row[1],row[2],row[3]
            local what=string.format("steer %.2f at %.1f m/s into a face turned %d degrees",steer,speed,degrees)
            local w=harness((turned(4+speed*1.5,degrees)))
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=speed})
            local nosed,issue=false,nil
            for step=1,300 do
                if step==4 then w.set_pad(.53) elseif step==30 then w.set_pad(.53,steer) end
                local out
                out,b=w.ride_step(b)
                nosed=nosed or w.model and w.model.nose_manual_active==true
                if out.stop_requested then issue=tostring(out.issue) break end
            end
            check(nosed,what..": into a nose manual")
            -- Closing as fast as a hit is a crash at the face, as on a bike on both wheels; going over sideways is not.
            check(issue==nil or issue:find("hit something",1,true)~=nil,what..": no fall over sideways: "..tostring(issue))
        end
    end)
    case(function() -- From a rear manual straight into a nose manual, the drawn hips swing forward no faster than in either alone.
        -- The body moves here. Eased a sixth of the way a step from the rear manual's shift to the nose manual's, the
        -- hips moved .095 m in one frame and stopped dead as the shift crossed to forward; from a rear manual held a
        -- third of a second, its own let-go moved them .066 m a step. Followed, they move at most 32.5 mm a step on the
        -- rider's own frame (1.3 times the drawn shift's 1.5 m/s), and a rear manual held with its weight a little
        -- forward (stick -.72) does not drop the hips from its line to the nose manual's in one step either.
        local most=0
        for _,row in ipairs({{-.53,3,64},{-.53,4,64},{-.72,3,64},{-.72,4,64},{-.53,4,24},{-.72,4,24}}) do
            local back,speed,switch=row[1],row[2],row[3]
            local what=string.format("stick %.2f then .53 at step %d at %.1f m/s",back,switch,speed)
            local w=harness(flat)
            local b=World.place(World.terrain.flat(),{speed=speed})
            local reared,nosed,last,worst=false,false,nil,0
            for step=1,switch+96 do
                if step==4 then w.set_pad(back) elseif step==switch then w.set_pad(.53) end
                local out
                out,b=w.ride_step(b)
                check(not out.stop_requested,what..": the ride goes on: "..tostring(out.issue))
                if step<switch then reared=reared or w.model.manual_active==true else nosed=nosed or (w.model.nose_manual_active==true and w.model.manual_active~=true) end
                local a=out.presentation_pose
                local hip=a.rider_shift~=nil and MP.manual_rider(a.rider_shift,a.rider_standing,a.rider_nose,a.rider_over).hip_offset or {0,0,0}
                if last then worst=math.max(worst,M.length(M.sub(hip,last))) end
                last=hip
            end
            check(reared and nosed,what..": a rear manual, then a nose manual")
            check(worst<=.033,string.format("%s: the drawn hips move at most %.4f m in a step",what,worst))
            most=math.max(most,worst)
        end
        print(string.format("MEASURE rear manual into nose manual: hips move %.4f m in a step at most",most))
    end)
    case(function() -- From a rear manual held with the weight forward into a nose manual, the hips go to the nose manual's line a step at a time.
        -- Pitched past where the stick holds it, a rear manual's weight goes forward to bring the front down, and its
        -- hips with it toward the bars, on the manual's line (MP.manual_rider, no nose). Into a nose manual with that
        -- forward shift still drawn, rider_nose takes them to the nose manual's line, up over the bars, followed
        -- (RIDER_NOSE_OMEGA): set at once, the hips dropped 1.26 times the shift in one step.
        local w=harness(flat)
        w.prompt=true
        local reared=wheelie(40,4)
        check(in_manual(w,reared,60)==nil,"a rear manual pitched past its hold")
        local before=w.step(reared).presentation_pose
        check(w.model.manual_active==true and before.rider_shift~=nil and before.rider_shift<=-.02 and before.rider_nose==nil,
            "the rear manual's weight is drawn forward, on the manual's line: "..tostring(before.rider_shift).." "..tostring(before.rider_nose))
        w.set_pad(.53)
        local last=MP.manual_rider(before.rider_shift,before.rider_standing,before.rider_nose,before.rider_over).hip_offset
        local worst,nosed,rising=0,false,0
        for i=1,90 do
            local out=w.step(nose_down(28*math.min(1,i/20),4))
            check(not out.stop_requested,"into the nose manual: "..tostring(out.issue))
            local a=out.presentation_pose
            nosed=nosed or (w.model.nose_manual_active==true and w.model.manual_active~=true)
            if a.rider_nose and a.rider_nose<1 then rising+=1 end
            local hip=a.rider_shift~=nil and MP.manual_rider(a.rider_shift,a.rider_standing,a.rider_nose,a.rider_over).hip_offset or {0,0,0}
            worst=math.max(worst,M.length(M.sub(hip,last)))
            last=hip
        end
        check(nosed and rising>0,"a nose manual, its line taken over "..rising.." steps")
        check(worst<=.033,string.format("the drawn hips move at most %.4f m in a step",worst))
        print(string.format("MEASURE rear manual forward into a nose manual: shift %.3f, hips %.4f m a step at most, nose over %d steps",
            before.rider_shift,worst,rising))
    end)
    case(function() -- Going over the bars from a nose manual, the stick is let go: the stage gets no held stick while the crash runs.
        local w=harness(flat)
        local pose=nose_down(28,7.5)
        check(in_nose_manual(w,pose,10)==nil and w.model.nose_manual_active==true and w.controls.nose_manual_held==true,
            "in a nose manual at speed")
        pose.velocity={0,0,7.2}
        check(steps(w,pose,1)==nil,"the first step of the hit")
        pose.velocity={0,0,.8}
        check(steps(w,pose,3)==nil,"the hit")
        -- The crash's torque, nose down on top of the stage's, says it is running.
        local crashing=w.submits[#w.submits].torque.x-w.model.torque[1]
        check(crashing>1000,"over the bars: "..crashing)
        check(w.controls.manual==0 and w.controls.nose_manual==0 and w.controls.nose_manual_held==false,
            "no nose manual and no held stick reach the stage in a crash: "..tostring(w.controls.nose_manual).." "..tostring(w.controls.nose_manual_held))
    end)
    -- Where a drawn wheel's tyre touches down, the lowest point of its disc, against where the body's does.
    local function touch(m)
        local axle=M.unit({m[1],m[2],m[3]})
        local toward=M.unit(M.sub({0,-1,0},M.mul(axle,-axle[2])))
        return M.add({m[13],m[14],m[15]},M.mul(toward,R))
    end
    local function drawn_touch(sample,pose,part)
        local body,drawn=Visual.from_sample(sample),Visual.from_sample(sample,pose)
        return touch(drawn[part]),touch(body[part])
    end
    case(function() -- A manual rolled onto a kerb is drawn lifted onto it on its rear wheel, not nodded about the front in the air.
        local kerb=false
        local w=harness(function(from,to,count,i)
            if count==2 and i==2 and kerb then return hit(from,to,from.y-R+.15,{0,1,0}) end
            return flat(from,to)
        end)
        w.prompt=true
        local pose=wheelie(30,4)
        check(in_manual(w,pose,12)==nil and w.controls.manual>.4,"a manual on the road")
        check(w.step(pose).presentation_pose.movement_bike_lift==nil,"on the road the manual draws the bike on its body")
        kerb=true
        local lifts={}
        for i=1,6 do
            local out=w.step(pose)
            check(not out.stop_requested,"riding the manual onto the kerb: "..tostring(out.issue))
            local shown=out.presentation_pose
            check(math.abs(shown.movement_bike_pitch)<1e-6,
                "the drawn bike is not pitched about its front wheel in the air: "..shown.movement_bike_pitch)
            local rear,body=drawn_touch(w.samples[w.serial],shown,3)
            local front,front_body=drawn_touch(w.samples[w.serial],shown,4)
            local up=rear[2]-body[2]
            lifts[i]=string.format("%.3f",up)
            check(math.abs(rear[1]-body[1])<.002 and math.abs(rear[3]-body[3])<.002,string.format(
                "the rear tyre is drawn straight up off where the body's touches, not behind it: %.4f %.4f",rear[1]-body[1],rear[3]-body[3]))
            check(M.length(M.sub(M.sub(front,front_body),M.sub(rear,body)))<.002,"and the front goes up with it: the whole bike is lifted")
            if i>=3 then
                -- The ray found the kerb top under the body's rear hub, .15 above where its tyre touches the road.
                check(math.abs(rear[2]-(.15-.01))<.002,"the rear tyre is drawn on the kerb top, its bottom at "..rear[2].." against .15")
            end
        end
        check(lifts[1]=="0.050" and lifts[2]=="0.100" and lifts[3]=="0.140","it comes up 5 cm a step: "..table.concat(lifts," "))
        -- A level bike with its rear in the kerb and the front tyre a moment off the road beyond: a wheel just off the
        -- ground still holds the drawn bike, so the front is drawn where the body has it, give or take what it clears
        -- past 2 cm, and hovering across that line it does not flick up and down.
        local gap=.015
        local level_kerb=harness(function(from,to,count,i)
            if count~=2 then return flat(from,to) end
            if i==2 then return hit(from,to,from.y-R+.15,{0,1,0}) end
            return hit(from,to,from.y-R-gap,{0,1,0})
        end)
        level_kerb.prompt=true
        local highest=0
        -- Where each hub is drawn, the whole of it: the pitch's swing and the shift move a hub along the bike too.
        local function hubs(sample,shown)
            local m=Visual.from_sample(sample,shown)
            return {m[4][13],m[4][14],m[4][15]},{m[3][13],m[3][14],m[3][15]}
        end
        local last_front,last_rear
        local moved_front,moved_rear=0,0
        for i=1,12 do
            gap=i%2==0 and .015 or .025
            local shown=level_kerb.step(level()).presentation_pose
            local front=shown.movement_bike_lift and Geometry.hub_rise(Geometry,shown.movement_bike_pitch,shown.movement_bike_lift) or 0
            highest=math.max(highest,front)
            local front_hub,rear_hub=hubs(level_kerb.samples[level_kerb.serial],shown)
            -- Once the rear's rise has come up (three steps at LIFT_RATE), the drawn bike holds still but for the cap.
            if i>4 then
                moved_front=math.max(moved_front,M.length(M.sub(front_hub,last_front)))
                moved_rear=math.max(moved_rear,M.length(M.sub(rear_hub,last_rear)))
            end
            last_front,last_rear=front_hub,rear_hub
        end
        check(highest<.006,"a front tyre 1.5 to 2.5 cm off the road is drawn within 5 mm of the body's: "..highest)
        -- Held about the rear while the front was past 2 cm and about the front within it, the pitched bike was drawn
        -- 1.1 cm along itself back and forth every step for as long as the front hovered.
        check(moved_front<.006 and moved_rear<.002,string.format(
            "and the drawn bike does not buzz along itself: the front hub moves %.4f a step, the rear %.4f",moved_front,moved_rear))
    end)
    case(function() -- A manual in a kerb whose rear ray now and then finds the kerb's bevelled edge is not thrown along the ground.
        -- The rear tyre .15 into a kerb, drawn up 14 cm along the ground's normal. On some steps the ray finds a
        -- 25 degree edge there (fall() notes kerb bevels in the game). Lifted along each step's normal, the drawn
        -- rear hub jumped 6.4 cm along the ground and back on each one.
        local bevel=math.rad(25)
        local mode,kerb="top",false
        local w=harness(function(from,to,count,i)
            if count==2 and i==2 and kerb then
                if mode=="edge" then return hit(from,to,from.y-R+.15,{0,math.cos(bevel),-math.sin(bevel)}) end
                return hit(from,to,from.y-R+.15,{0,1,0})
            end
            return flat(from,to)
        end)
        w.prompt=true
        local pose=wheelie(30,4)
        check(in_manual(w,pose,12)==nil and w.controls.manual>.4,"a manual on the road")
        kerb=true
        local last,most=nil,0
        for i,m in ipairs({"top","top","top","top","top","edge","top","edge","top","top","edge","edge","edge","top","top"}) do
            mode=m
            local out=w.step(pose)
            check(not out.stop_requested,"riding the manual in the kerb: "..tostring(out.issue))
            local rear,body=drawn_touch(w.samples[w.serial],out.presentation_pose,3)
            local drawn=M.sub(rear,body)
            -- Once its 14 cm have come up, three steps at LIFT_RATE, the tyre stays up on the kerb. Measured on the
            -- edge, the ray's depth is the kerb's top along that normal, a centimetre more.
            if i>3 then
                check(drawn[2]>.13 and drawn[2]<.16,"the rear tyre is drawn on the kerb top: "..drawn[2])
                local along=M.sub(drawn,last)
                most=math.max(most,math.sqrt(along[1]*along[1]+along[3]*along[3]))
            end
            last=drawn
        end
        check(most<.01,string.format("and moves %.4f a step at most along the ground as its ray finds the edge and the top",most))
    end)
    case(function() -- A manual whose rear ray first finds a kerb on its 45 degree bevel is drawn up onto the top, not along the bevel.
        -- The first drawn step's direction was the bevel's normal as measured, and it took 18 steps at LIFT_TURN to come
        -- back to the top's: the drawn rear hub was 9 cm behind the body's and the tyre 4 cm into the kerb.
        local bevel=math.rad(45)
        local rows=0
        local w=harness(function(from,to,count,i)
            if count==2 and i==2 and rows>0 then
                if rows==1 then return hit(from,to,from.y-R+.15,{0,math.cos(bevel),-math.sin(bevel)}) end
                return hit(from,to,from.y-R+.15,{0,1,0})
            end
            return flat(from,to)
        end)
        w.prompt=true
        local pose=wheelie(30,4)
        check(in_manual(w,pose,12)==nil and w.controls.manual>.4,"a manual on the road")
        local into,behind=0,0
        for i=1,20 do
            rows=i
            local out=w.step(pose)
            check(not out.stop_requested,"riding the manual onto the kerb: "..tostring(out.issue))
            local shown=out.presentation_pose
            local sample=w.samples[w.serial]
            local rear=drawn_touch(sample,shown,3)
            local drawn,body=Visual.from_sample(sample,shown)[3],Visual.from_sample(sample)[3]
            if i>=3 then
                into=math.max(into,math.abs(rear[2]-.15))
                behind=math.max(behind,math.sqrt((drawn[13]-body[13])^2+(drawn[15]-body[15])^2))
            end
        end
        check(into<.015,string.format("from the third drawn step the rear tyre is drawn on the kerb top, %.4f off it at most",into))
        check(behind<.02,string.format("and the drawn rear hub is %.4f at most from the body's along the ground",behind))
    end)
    case(function() -- A steady manual's rear carries the whole weight and sinks past the drawn slack: nothing is drawn, so the rider is mapped.
        local w=harness(flat)
        w.prompt=true
        local pose=wheelie(30,4)
        -- The kernel's 100000 N/m spring holds 106 kg on one wheel 10.4 mm into the road.
        pose.position[2]-=.0104
        local api={skater={pose=function(_,weight)
            if weight==MP.PROBE_WEIGHT then error("place has a position, a rotation or both",0) end
            return true
        end}}
        local poser=MP.new(api)
        check(poser:mount(0).ok,"the poser mounts on a constructed skater.pose")
        -- Two thirds of a second in, the drawn shift and standing have come to rest on the physics' and the cranks level.
        check(in_manual(w,pose,40)==nil,"the manual is ridden")
        local drawn,shift=0,nil
        for i=1,90 do
            local out=w.step(pose)
            check(not out.stop_requested,"a steady manual rides on: "..tostring(out.issue))
            local a=out.presentation_pose
            if a.movement_bike_pitch~=0 or a.movement_bike_lift~=nil or a.movement_bike_shift~=nil then drawn+=1 end
            -- As Core poses the rider (bike_runtime_core pose_step).
            local articulation={steer=a.steer,crank_phase=a.crank_phase,barspin=a.barspin,tailwhip=a.tailwhip,
                movement_bike_pitch=a.movement_bike_pitch,movement_bike_roll=a.movement_bike_roll,
                movement_bike_lift=a.movement_bike_lift,movement_bike_shift=a.movement_bike_shift}
            local input={bike={center_of_mass=pose.position,rotation=pose.rotation},articulation=articulation,
                rider=a.rider_shift~=nil and MP.manual_rider(a.rider_shift,a.rider_standing) or nil}
            local r=poser:tick(i/60,input)
            check(r.ok and r.sent,"the manual's rider is posed: "..tostring(r.reason))
            shift=a.rider_shift
        end
        check(shift~=nil,"the kernel holds the manual, and the rider stands in it")
        check(drawn==0,"a rear 10.4 mm into the road draws nothing: "..drawn.." of 90 steps drawn")
        local hits,misses=poser.memo_hits or 0,poser.memo_misses or 0
        check(hits+misses==90 and hits>=81,"the manual's rider is mapped from its memo on 90% of its ticks: "..hits.." hits, "..misses.." misses")
    end)
    case(function() -- A manual begun and let go on a bike drawn pitched on a kerb stands the rider up and sits it down over ticks.
        -- A level body, its front tyre on a kerb's top and its rear .15 into the kerb's face: the bike is drawn
        -- pitched 8.6 degrees nose down about the front. A standing rider goes with all of that drawn turn, a seated
        -- one only with its seat, so a rider stood up or sat down in one tick turned 7.6 to 8.3 degrees in it.
        local w=harness(function(from,to,count,i)
            if count~=2 then return flat(from,to) end
            if i==1 then return hit(from,to,from.y-R,{0,1,0}) end
            return hit(from,to,from.y-R+.15,{0,1,0})
        end)
        w.prompt=true
        local pose=level();pose.velocity={0,0,4}
        -- Long enough for the cranks to come level, so only the manual moves the rider.
        steps(w,pose,40)
        w.set_pad(-.53)
        local function angle(a,b) return math.deg(2*math.acos(math.min(1,math.abs(a[1]*b[1]+a[2]*b[2]+a[3]*b[3]+a[4]*b[4])))) end
        local last,last_at,farthest,standing,most,pitched,stood,sat=nil,nil,0,0,0,0,false,false
        local function step(i)
            local out=w.step(pose)
            check(not out.stop_requested,"riding the manual on the kerb: "..tostring(out.issue))
            local a=out.presentation_pose
            if math.abs(a.movement_bike_pitch)>math.rad(8) then pitched+=1 end
            check((a.rider_shift==nil)==(a.rider_standing==nil),"the standing goes with the shift: "..tostring(a.rider_standing))
            local now=a.rider_standing or 0
            check(math.abs(now-standing)<=4*h+1e-9,string.format("step %d: the rider stands up or sits down no faster than 4 a second, %.3f to %.3f",
                i,standing,now))
            standing=now
            stood=stood or now==1
            sat=stood and a.rider_shift==nil
            -- As Core poses the rider (bike_runtime_core pose_step).
            local c=MP.compose({bike={center_of_mass=pose.position,rotation=pose.rotation},articulation={steer=a.steer,
                crank_phase=a.crank_phase,movement_bike_pitch=a.movement_bike_pitch,movement_bike_lift=a.movement_bike_lift,
                movement_bike_shift=a.movement_bike_shift},rider=a.rider_shift~=nil and MP.manual_rider(a.rider_shift,a.rider_standing,a.rider_nose,a.rider_over) or nil})
            local hips=c.planned.hips.rotation
            if last then
                local turned=angle(hips,last)
                most=math.max(most,turned)
                check(turned<2.5,string.format("step %d: the rider's hips turn %.2f degrees in a tick",i,turned))
                -- The body is posed still, so the hips' move in the world is their move on the bike.
                local moved=M.length(M.sub(c.planned.hips.position,last_at))
                farthest=math.max(farthest,moved)
                -- At most 1.3 times the drawn shift's RIDER_SHIFT_RATE, 1.5 m/s: 32.5 mm.
                check(moved<=.033,string.format("step %d: the hips move %.1f mm in a tick",i,moved*1000))
            end
            last,last_at=hips,c.planned.hips.position
        end
        for i=1,40 do step(i) end
        check(stood,"the rider stands in the manual")
        w.set_pad(0)
        for i=41,100 do step(i) end
        check(sat,"and sits once it is let go")
        check(pitched==100,"the bike is drawn pitched on the kerb throughout: "..pitched)
        print(string.format("MEASURE kerb manual: hips turn %.2f degrees and move %.1f mm a tick at most",most,farthest*1000))
    end)
    case(function() -- Into and out of a manual the drawn hips keep up with the physics' shift, no more than 33 mm a tick on the bike, and come to rest on it.
        -- The body moves here, every step accepted as in game. Eased a tenth of a second first order toward the
        -- physics' shift taken to the centimetre, the hips moved 36 to 39 mm on a manual's first tick in game (mn8,
        -- mn10, photo3) and 54 to 67 mm a tick coming out, 43 where a rider sitting down met the saddle's back edge.
        local Q=MP.math
        local worst,worst_at,rest,limited,steady,moving,kept,kept_at=0,nil,0,0,0,0,math.huge,nil
        for _,row in ipairs({{-.53,3},{-.72,4},{-.53,6},{-.72,2}}) do
            local back,speed=row[1],row[2]
            local what=string.format("stick %.2f at %d m/s",back,speed)
            local w=harness(flat)
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=speed})
            local manual,last,ended,drawn_was,thrown=false,nil,nil,nil,nil
            for step=1,300 do
                if step==41 then w.set_pad(back) elseif step==161 then w.set_pad(0) end
                local out
                out,b=w.ride_step(b)
                check(not out.stop_requested,what..": the ride goes on: "..tostring(out.issue))
                local a=out.presentation_pose
                -- As Core poses the rider (bike_runtime_core pose_step), measured on the bike.
                local body=w.samples[w.serial]
                local frame={center_of_mass={body.position.x,body.position.y,body.position.z},rotation=body.rotation}
                local c=MP.compose({bike=frame,articulation={steer=a.steer,crank_phase=a.crank_phase,movement_bike_pitch=a.movement_bike_pitch,
                    movement_bike_lift=a.movement_bike_lift,movement_bike_shift=a.movement_bike_shift},
                    rider=a.rider_shift~=nil and MP.manual_rider(a.rider_shift,a.rider_standing,a.rider_nose,a.rider_over) or nil})
                check(c~=nil and MP.validate_pose(c.pose),what..": the rider composes")
                if c.diagnostics.saddle_limited then limited+=1 end
                local hip=Q.turn(Q.conjugate(body.rotation),M.sub(c.planned.hips.position,frame.center_of_mass))
                if last and step>40 then
                    local moved=M.length(M.sub(hip,last))
                    if moved>worst then worst,worst_at=moved,string.format("%s, step %d",what,step) end
                end
                last=hip
                if step<=160 then manual=manual or w.model.manual_active==true end
                -- A tenth of a second after the throw takes the physics' shift past .1, the drawn shift is most of it, of
                -- the .2 at most it draws (RIDER_SHIFT_BACK).
                if not thrown and step>40 and w.model.manual_active==true and w.model.manual_shift>=.1 then thrown=step end
                if thrown and step==thrown+6 then
                    local physics=math.min(w.model.manual_shift,.2)
                    local share=(a.rider_shift or 0)/physics
                    if share<kept then kept,kept_at=share,string.format("%s: %.3f of %.3f",what,a.rider_shift or 0,physics) end
                end
                if step==160 then
                    check(w.model.manual_active==true and a.rider_shift~=nil,what..": the manual is held two seconds")
                    local off=math.abs(a.rider_shift-w.model.manual_shift)
                    rest=math.max(rest,off)
                    check(off<=.0075+1e-9,string.format("%s: held, the drawn shift %.4f is the physics' %.4f to under a centimetre",what,
                        a.rider_shift,w.model.manual_shift))
                end
                if step>140 and step<=160 and a.rider_shift~=nil then steady=math.max(steady,math.abs(a.rider_shift-w.model.manual_shift)) end
                -- Over the second second of the hold the physics' shift drifts 1 to 1.4 cm as it balances; the drawn one
                -- moves on only each centimetre of it, and rests between.
                if step>100 and step<=160 and a.rider_shift~=drawn_was then moving+=1 end
                drawn_was=a.rider_shift
                if step>160 and a.rider_shift==nil and not ended then ended=step end
            end
            check(manual,what..": a manual")
            check(ended~=nil and ended<=280,what..": ordinary riding is back after it: "..tostring(ended))
        end
        check(worst<=.033,string.format("the hips move at most %.1f mm a tick on the bike (%s)",worst*1000,tostring(worst_at)))
        check(kept>=.6,string.format("a tenth of a second into the throw the drawn shift is %.2f of the physics' (%s)",kept,tostring(kept_at)))
        check(limited==0,"the saddle's back edge never holds the hips: "..limited)
        check(moving<=160,"held, the drawn shift rests on a third or more of the second second of each manual: it moved on "..moving.." of 240 steps")
        print(string.format("MEASURE manual in and out: hips move %.1f mm a tick at most (%s); .1 s into the throw the drawn shift is %.2f of the physics' at least (%s); held, drawn shift within %.4f of the physics' (%.4f over the last third of a second), moving on %d of 240 held steps",
            worst*1000,tostring(worst_at),kept,tostring(kept_at),rest,steady,moving))
    end)
    case(function() -- Not pedalling, the cranks come round to the nearer level, never more than a quarter turn back and never driving the wheel, and pedalling takes them on from there.
        local ratio=25/9
        local flat_cranks=math.atan2(Geometry.pedals[1][2]-Geometry.bottom_bracket[2],Geometry.pedals[1][3]-Geometry.bottom_bracket[3])
        local function off_level(phase) local off=(phase-flat_cranks)%math.pi return math.min(off,math.pi-off) end
        local function turn_of(from,to) return math.atan2(math.sin(to-from),math.cos(to-from)) end
        local fastest,pedalled,resumed,backward,forward,held,most_back=0,0,0,0,0,0,0
        local slowest,slowest_at={},{}
        local starts={}
        for _,speed in ipairs({8,4,1,0}) do
            for k=0,23 do
                local what=string.format("%d m/s, start %d",speed,k)
                local w=harness(flat)
                w.prompt=true
                local ridden=level();ridden.velocity={0,0,4}
                check(steps(w,ridden,3)==nil,"riding before pedalling")
                -- Pedalled at 4 m/s for a different time each, so the cranks are let go at 24 phases round the turn.
                w.set_pad(0,0,true)
                local last=w.step(ridden).presentation_pose.crank_phase
                for _=1,3*k+2 do
                    local out=w.step(ridden)
                    local now=out.presentation_pose.crank_phase
                    if w.model.pedaling==true then
                        pedalled+=1
                        local want=w.model.wheels[2].angular_speed*h/ratio
                        check(math.abs(turn_of(last,now)-want)<1e-9,string.format("%s: pedalling, the cranks turn %.5f, the rear wheel's %.5f through the gearing",
                            what,turn_of(last,now),want))
                    end
                    last=now
                end
                if speed==4 then starts[#starts+1]=string.format("%.0f",math.deg(off_level(last))) end
                -- Let go, rolling on at this speed.
                local coasting=level();coasting.velocity={0,0,speed}
                w.set_pad(0)
                -- At 0 m/s the posed body stops at once, and the rear wheel spins on under it at 0.16 to 8.5 rad/s,
                -- by row: the cranks go by the wheel. They go to the nearer level, back only the short way, to the
                -- level behind when that is the nearer, and otherwise forward with the wheel; one that would not bring
                -- them there within two seconds is a stopped wheel, and they wait for it. Chosen as they may first
                -- move, a tenth of a second after the pedalling, which can run a step or two on.
                local ahead_nearer,stays=false,false
                local came,rested,way,idle,back=nil,nil,nil,0,0
                for i=1,90 do
                    local out=w.step(coasting)
                    local now=out.presentation_pose.crank_phase
                    local turn=turn_of(last,now)
                    local rear=w.model.wheels[2].angular_speed
                    check(w.model.pedaling~=true or i<=2,what..": the rider stops pedalling")
                    if w.model.pedaling~=true then
                        idle+=1
                        if idle==6 then
                            local ahead=(flat_cranks-last)%math.pi
                            local forward_most=math.min(7,math.max(rear,0)/ratio)
                            ahead_nearer=ahead>1e-9 and math.pi-ahead>ahead
                            stays=ahead_nearer and not (forward_most>1e-6 and ahead/forward_most<=2)
                        end
                    end
                    -- A tenth of a second first, so a tap of A does not swing them about.
                    if idle<=5 then check(turn==0 or w.model.pedaling==true,what..": the cranks hold a tenth of a second first") end
                    check(math.abs(turn)<=7*h+1e-9,string.format("%s, step %d: the cranks turn %.4f rad, no faster than a backpedal",what,i,turn))
                    check(turn<=math.max(rear,0)*h/ratio+1e-9,string.format("%s, step %d: forward %.4f, never faster than the rear wheel turns them, %.4f",
                        what,i,turn,math.max(rear,0)*h/ratio))
                    fastest=math.max(fastest,math.abs(turn))
                    if turn<0 then back-=turn end
                    if ahead_nearer then check(turn>=0,what..": nearer the level ahead, the cranks never go back") end
                    if turn~=0 then
                        way=way or (turn>0 and 1 or -1)
                        check(turn*way>0,what..": the cranks go one way to the level")
                    end
                    if not came and off_level(now)<=math.rad(5) then came=i end
                    if rested then check(turn==0,what..": level, the cranks stay there") end
                    if not rested and off_level(now)<1e-9 then rested=i end
                    last=now
                end
                if way==1 then forward+=1 elseif way==-1 then backward+=1 end
                check(back<=math.pi/2+1e-9,string.format("%s: back %.1f degrees, at most a quarter turn",what,math.deg(back)))
                most_back=math.max(most_back,back)
                if stays then held+=1 end
                -- A quarter turn forward at the wheel's pace is the slowest: at 1 m/s the wheel turns the cranks at
                -- 1.37 rad/s, a quarter turn in 1.15 s, and from 4 m/s up at 5.5 rad/s or more.
                if not stays then
                    local most=speed>=4 and 36 or 75
                    check(came~=nil and came<=most,string.format("%s: within 5 degrees of level in %.2f s: step %s",what,most*h,tostring(came)))
                    check(rested~=nil,what..": and come to rest level")
                    if came and came>(slowest[speed] or 0) then slowest[speed],slowest_at[speed]=came,what end
                end
                -- Pedalling again takes the cranks on from where they are.
                w.set_pad(0,0,true)
                for i=1,20 do
                    local out=w.step(ridden)
                    local now=out.presentation_pose.crank_phase
                    local want=w.model.pedaling==true and w.model.wheels[2].angular_speed*h/ratio or 0
                    check(math.abs(turn_of(last,now)-want)<1e-9,string.format("%s, step %d: pedalling again, the cranks turn %.5f for %.5f",
                        what,i,turn_of(last,now),want))
                    if want~=0 then resumed+=1 end
                    last=now
                end
            end
        end
        -- Let go at 4 m/s, the cranks start forward to the level ahead, the nearer one, and the bike stops under them:
        -- they wait there, rather than backpedal the long way round to the level behind.
        local stopped_back,stopped_held=0,0
        for k=0,23 do
            local what=string.format("stopped, start %d",k)
            local w=harness(flat)
            w.prompt=true
            local ridden=level();ridden.velocity={0,0,4}
            check(steps(w,ridden,3)==nil,"riding before pedalling")
            w.set_pad(0,0,true)
            local last=w.step(ridden).presentation_pose.crank_phase
            for _=1,3*k+2 do last=w.step(ridden).presentation_pose.crank_phase end
            w.set_pad(0)
            local started=nil
            for i=1,20 do
                local now=w.step(ridden).presentation_pose.crank_phase
                if turn_of(last,now)>0 then started=i;last=now break end
                last=now
            end
            if started then
                local still=level()
                local back=0
                for i=1,90 do
                    local now=w.step(still).presentation_pose.crank_phase
                    local turn=turn_of(last,now)
                    local rear=w.model.wheels[2].angular_speed
                    check(math.abs(turn)<=7*h+1e-9 and turn<=math.max(rear,0)*h/ratio+1e-9,string.format("%s, step %d: the cranks turn %.4f",what,i,turn))
                    if turn<0 then back-=turn end
                    last=now
                end
                check(back==0,string.format("%s: stopped under a forward move, the cranks went back %.1f degrees",what,math.deg(back)))
                if back>0 then stopped_back+=1 end
                if off_level(last)>1e-9 then stopped_held+=1 end
            end
        end
        -- Let go as the bike rolls backward, the freewheel turns the cranks back with the wheel, at its own pace, for
        -- as long as it rolls back. Counted as a stopped wheel, at 1 and 2 m/s cranks let go nearer the level ahead
        -- waited up to 71 degrees short of it for as long as the bike rolled back; sent to the level behind instead,
        -- they went there at the 7 rad/s backpedal, 100 to 179 degrees, and then stood still on the rolling wheel.
        local followed=0
        for _,speed in ipairs({-2,-1}) do
            for k=0,23 do
                local what=string.format("rolling back at %d m/s, start %d",-speed,k)
                local w=harness(flat)
                w.prompt=true
                local ridden=level();ridden.velocity={0,0,4}
                check(steps(w,ridden,3)==nil,"riding before pedalling")
                w.set_pad(0,0,true)
                local last=w.step(ridden).presentation_pose.crank_phase
                for _=1,3*k+2 do last=w.step(ridden).presentation_pose.crank_phase end
                local rolling=level();rolling.velocity={0,0,speed}
                w.set_pad(0)
                -- The posed body turned from 4 m/s to rolling back at once is a hit to Ride, a second later.
                for i=1,150 do
                    local out=w.step(rolling)
                    if out.stop_requested then break end
                    local now=out.presentation_pose.crank_phase
                    local turn=turn_of(last,now)
                    local rear=w.model.wheels[2].angular_speed
                    if rear<0 then
                        check(math.abs(turn-rear*h/ratio)<1e-9,string.format("%s, step %d: the cranks turn %.4f on a wheel turning them %.4f",
                            what,i,turn,rear*h/ratio))
                        followed+=1
                    end
                    last=now
                end
            end
        end
        check(followed>=2*24*25,"the wheel rolls back under them: "..followed)
        -- A held while the bike slows to a crawl and stops, or on through the stop to rolling back, and let go on the
        -- way: the rider backpedals at most a quarter turn, and once the wheel turns back the cranks go with it at its
        -- own pace, never slower, and faster only once it has stopped to the eye (under 2 degrees a second of the
        -- cranks), or to finish a backpedal already under way. Chosen as the level reached sooner, cranks let go 2.7
        -- to 31 degrees short of the level ahead as the bike stopped at a crawl were backpedalled 114 to 177 degrees,
        -- and rolling back they were sent to the level behind at the backpedal's 7 rad/s, 4.4 times the wheel's pace.
        -- Rolled back and stopped from step rise on, they end level or short of the level ahead, the nearer: held to
        -- the wheel whenever it turned back at all, 47 of these 72 rides were left up to 88 degrees past the level
        -- behind, the rear still turning back at .007 rad/s a second after the stop. Rolled back steadily at .2 m/s
        -- for 5 s from four starts, the cranks turn exactly with the wheel from a third of a second after the bike
        -- comes to that speed: let backpedal to a level behind that the wheel would take more than 2 s to bring them
        -- to, they were dragged a quarter turn past level and kicked back to it at 7 rad/s, over and over, and taken
        -- from one step of the posed rear wheel's .034 and .58 rad/s, they were kicked back at step 390 of start 0.
        -- At .35 and .5 m/s, 24 starts each over 12 and 10 s, they turned with the wheel on every step the same way.
        local crawl_back,crawl_rows,crawl_stopped,steady,kicked=0,0,0,0,0
        for _,row in ipairs({{1.2,1,.3,0},{1.2,1,.45,0},{1.2,1,.6,0},{1.2,2,.45,0},{1.5,2,.3,-1.5},{1.5,2,.6,-1.5},
            {1.5,2,.3,-1.5,120},{1.5,2,.6,-1.5,120},{1.2,2,.45,-1,100},{2,1,.3,-.2,nil,450}}) do
            local from,slowing,release,least,rise,count=row[1],row[2],row[3],row[4],row[5],row[6] or 240
            for k=0,23,row[6] and 6 or 1 do
                local what=string.format("A held from %.1f m/s slowing %.0f m/s^2 to %.2f%s, let go under %.2f, start %d",from,slowing,least,
                    rise and string.format(" and stopping from step %d",rise) or "",release,k)
                local w=harness(flat)
                w.prompt=true
                local ridden=level();ridden.velocity={0,0,4}
                check(steps(w,ridden,3)==nil,"riding before pedalling")
                w.set_pad(0,0,true)
                local last=w.step(ridden).presentation_pose.crank_phase
                for _=1,3*k+2 do last=w.step(ridden).presentation_pose.crank_phase end
                -- run is the backpedal under way, back the longest.
                local held,back,run,reached=true,0,0,nil
                for i=1,count do
                    local speed=rise and i>rise and math.min(0,least+slowing*(i-rise)*h) or math.max(from-slowing*i*h,least)
                    if held and speed<release then held=false w.set_pad(0) end
                    if not rise and least<0 and speed==least then reached=reached or i end
                    local pose=level();pose.velocity={0,0,speed}
                    local now=w.step(pose).presentation_pose.crank_phase
                    local turn=turn_of(last,now)
                    local rear=w.model.wheels[2].angular_speed
                    local wheel=rear*h/ratio
                    if rear<0 then
                        check(turn<=wheel+1e-9,string.format("%s, step %d: the cranks turn %.4f on a wheel turning them %.4f",what,i,turn,wheel))
                        if turn<wheel-1e-9 then
                            local behind=(last-flat_cranks)%math.pi
                            check(run>0 or -rear/ratio<math.rad(2)*(1+1e-6),string.format(
                                "%s, step %d: the cranks turn %.4f, faster back than the wheel's %.4f, %.1f degrees past a level, the wheel turning them %.2f degrees a second",
                                what,i,turn,wheel,math.deg(behind),math.deg(-rear/ratio)))
                            if run==0 and -rear/ratio>=math.rad(2)*(1+1e-6) then kicked+=1 end
                            run+=wheel-turn
                        else run=0 end
                        if reached and i>=reached+20 then
                            check(math.abs(turn-wheel)<1e-9,string.format("%s, step %d: rolling back steadily, the cranks turn %.4f on a wheel turning them %.4f",
                                what,i,turn,wheel))
                            steady+=1
                        end
                    elseif not held and turn<0 then run-=turn
                    else run=0 end
                    back=math.max(back,run)
                    last=now
                end
                check(back<=math.pi/2+1e-9,string.format("%s: back %.1f degrees in one backpedal, at most a quarter turn",what,math.deg(back)))
                if rise then
                    local ahead=(flat_cranks-last)%math.pi
                    check(off_level(last)<=math.rad(.1) or ahead<math.pi/2,string.format("%s: stopped %.1f degrees past the level behind",what,180-math.deg(ahead)))
                    if off_level(last)<=math.rad(1) then crawl_stopped+=1 end
                end
                crawl_back=math.max(crawl_back,back)
                crawl_rows+=1
            end
        end
        -- On a body that moves, rolled back on the flat and left to stop with nothing pressed: the cranks turn exactly
        -- with the wheel while it turns them back at 2 degrees a second or more, and once it has stopped the rider
        -- backpedals at most a quarter turn to the nearer level, or leaves them short of the level ahead. Let backpedal
        -- to a level the wheel would take more than 2 s to bring them to, 14 of 22 such rides (.4 to 2.5 m/s by .1)
        -- were kicked back 77 to 89 degrees at up to 7 rad/s while still rolling back at .2 to .56 m/s. All 22 passed
        -- these checks, 14942 steps turning with the wheel; six are kept, as the suite has three minutes.
        local rolled,rolled_back,rolled_level=0,0,0
        for _,v in ipairs({.4,.5,.6,.8,1,1.5}) do
            local what=string.format("rolled back on the flat from %.1f m/s",v)
            local w=harness(flat)
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=-v})
            local out
            out,b=w.ride_step(b)
            local last=out.presentation_pose.crank_phase
            local run,most,stopped=0,0,nil
            for i=1,1500 do
                out,b=w.ride_step(b)
                check(not out.stop_requested,what..": the ride goes on")
                local now=out.presentation_pose.crank_phase
                local turn=turn_of(last,now)
                local rear=w.model.wheels[2].angular_speed
                local wheel=rear*h/ratio
                check(turn<=wheel+1e-9,string.format("%s, step %d: the cranks turn %.6f on a wheel turning them %.6f",what,i,turn,wheel))
                if -rear/ratio>=math.rad(2) then
                    check(math.abs(turn-wheel)<1e-9,string.format("%s, step %d: rolling back at %.2f m/s, the cranks turn %.4f on a wheel turning them %.4f",
                        what,i,-b.linear_velocity[3],turn,wheel))
                    rolled+=1
                end
                if turn<math.min(wheel,0)-1e-9 then run+=math.min(wheel,0)-turn;most=math.max(most,run) else run=0 end
                if not stopped and M.length(b.linear_velocity)<.01 and math.abs(rear)<.05 then stopped=i end
                last=now
                if stopped and i>stopped+60 then break end
            end
            check(stopped~=nil,what..": the bike stops")
            check(most<=math.pi/2+1e-9,string.format("%s: stopped, back %.1f degrees, at most a quarter turn",what,math.deg(most)))
            check(off_level(last)<=math.rad(.1) or (flat_cranks-last)%math.pi<math.pi/2,string.format("%s: stopped %.1f degrees past the level behind",
                what,math.deg(off_level(last))))
            rolled_back=math.max(rolled_back,most)
            if off_level(last)<=math.rad(.1) then rolled_level+=1 end
        end
        check(rolled>=6*250,"the wheel rolls back under them: "..rolled)
        print(string.format("MEASURE cranks let go slowing to a stop: back %.1f degrees at most over %d rides; rolled back and stopped, %d of 72 came within a degree of level; rolling back steadily they turned with the wheel on %d steps",
            math.deg(crawl_back),crawl_rows,crawl_stopped,steady))
        print(string.format("MEASURE cranks rolled back on the flat to a stop: with the wheel on %d steps; stopped, back %.1f degrees at most, %d of 6 level",
            rolled,math.deg(rolled_back),rolled_level))
        check(kicked==0 and steady>=7000,string.format("rolling back slowly, the cranks turn with the wheel on %d steps, kicked back %d times",steady,kicked))
        check(crawl_stopped>0,"some of them backpedal to level once stopped")
        check(stopped_held>0,"some were stopped short of level")
        check(held>0,"some were let go stopped nearer the level ahead")
        print(string.format("MEASURE cranks stopped under a forward move: %d left short of level, %d went back; %d let go stopped stayed",
            stopped_held,stopped_back,held))
        check(pedalled>0 and resumed>0,"the rider pedals")
        check(forward>0 and backward>0,"rolling, the cranks go forward to a level that is nearer that way, and back otherwise")
        print("MEASURE cranks let go at 4 m/s "..table.concat(starts," ").." degrees off level")
        print(string.format("MEASURE cranks within 5 degrees of level in %.3f s at most at 8 m/s, %.3f at 4 (%s), %.3f at 1 (%s), %.3f at 0; back %.1f degrees at most, %.2f rad/s at most; %d went forward, %d back; rolling back they turned with the wheel on %d steps",
            (slowest[8] or 0)*h,(slowest[4] or 0)*h,tostring(slowest_at[4]),(slowest[1] or 0)*h,tostring(slowest_at[1]),(slowest[0] or 0)*h,
            math.deg(most_back),fastest/h,forward,backward,followed))
    end,"cranks")
    case(function() -- A tap of A from level cranks finishes its half stroke forward at the wheel's pace, and a stop on the way takes them back only the short way.
        local ratio=25/9
        local flat_cranks=math.atan2(Geometry.pedals[1][2]-Geometry.bottom_bracket[2],Geometry.pedals[1][3]-Geometry.bottom_bracket[3])
        local function off_level(phase) local off=(phase-flat_cranks)%math.pi return math.min(off,math.pi-off) end
        local function turn_of(from,to) return math.atan2(math.sin(to-from),math.cos(to-from)) end
        -- Coasting at speed until the cranks rest level, then A held for taps steps: the phase the tap started from.
        local function tapped(speed,taps)
            local w=harness(flat)
            w.prompt=true
            local ridden=level();ridden.velocity={0,0,speed}
            local last=w.step(ridden).presentation_pose.crank_phase
            for _=1,120 do last=w.step(ridden).presentation_pose.crank_phase end
            local start=last
            w.set_pad(0,0,true)
            for _=1,taps do last=w.step(ridden).presentation_pose.crank_phase end
            w.set_pad(0)
            return w,ridden,start,last
        end
        local slowest,smallest=0,math.huge
        for _,speed in ipairs({2,4,7}) do
            for taps=1,6 do
                local what=string.format("%d m/s, A for %d steps",speed,taps)
                local w,ridden,start,last=tapped(speed,taps)
                check(off_level(start)<1e-9,what..": coasting, the cranks rest level first")
                local pushed=turn_of(start,last)
                check(pushed>0 and pushed<math.pi/2,string.format("%s: the tap turns them %.1f degrees forward",what,math.deg(pushed)))
                smallest=math.min(smallest,pushed)
                local rested,back,paused=nil,0,0
                for i=1,150 do
                    local now=w.step(ridden).presentation_pose.crank_phase
                    local turn=turn_of(last,now)
                    local rear=w.model.wheels[2].angular_speed
                    check(turn<=math.max(rear,0)*h/ratio+1e-9 and math.abs(turn)<=math.max(7,math.max(rear,0)/ratio)*h+1e-9,
                        string.format("%s, step %d: the cranks turn %.4f, never ahead of the wheel",what,i,turn))
                    if turn<0 then back-=turn end
                    if not rested and turn==0 then paused+=1 end
                    if not rested and off_level(now)<1e-9 then rested=i end
                    last=now
                end
                check(back==0,string.format("%s: let go, the cranks went back %.1f degrees",what,math.deg(back)))
                check(rested~=nil and paused==0,string.format("%s: they carry on to the level ahead without a pause (%d still steps)",what,paused))
                check(math.abs(turn_of(start,last+math.pi))<1e-6,what..": and rest at the next level, half a turn on")
                slowest=math.max(slowest,rested or math.huge)
            end
        end
        -- Braked to a stop while finishing the stroke, on a body that moves, they go on with the slowing wheel, and go
        -- back to the level the tap left only once that is the nearer: stopped, they rest on a level, or wait short of
        -- the nearer one ahead. The bike rocks back as it stops, its rear wheel turning back at .02 to .05 rad/s for
        -- over a second: held to the wheel's pace, cranks braked 12 steps after the tap stopped 60 degrees past the
        -- level they were going back to for 1.3 s, and were 11 degrees short of it 2.5 s after the brake.
        local went_back,waited=0,0
        for rolled=0,60,6 do
            local what=string.format("2 m/s, braked %d steps after the tap",rolled)
            local w=harness(flat)
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=2})
            local out
            for _=1,120 do out,b=w.ride_step(b) end
            local last=out.presentation_pose.crank_phase
            check(off_level(last)<1e-9,what..": coasting, the cranks rest level first")
            w.set_pad(0,0,true)
            for _=1,3 do out,b=w.ride_step(b) end
            w.set_pad(0)
            for _=1,rolled do out,b=w.ride_step(b) end
            last=out.presentation_pose.crank_phase
            w.set_pad(0,0,false,true)
            -- Stopped, the rear wheel creeps both ways by about 1e-8 rad/s, and the cranks with it. back is the rider's
            -- backpedal, past what the wheel turning back takes them; the bike rocking back as it stops takes them back
            -- with the wheel, .03 degrees past the level they came to in the row braked 12 steps after the tap.
            local back,way,dragged=0,nil,0
            for i=1,150 do
                out,b=w.ride_step(b)
                local now=out.presentation_pose.crank_phase
                local turn=turn_of(last,now)
                local rear=w.model.wheels[2].angular_speed
                local wheel=math.min(rear,0)*h/ratio
                check(turn<=math.max(rear,0)*h/ratio+1e-9,string.format("%s, step %d: braked, the cranks turn %.4f forward",what,i,turn))
                if rear<0 then check(turn<=wheel+1e-9,string.format("%s, step %d: the cranks turn %.6f on a wheel turning them back %.6f",what,i,turn,wheel)) end
                if turn<wheel-1e-9 then back+=wheel-turn else dragged-=wheel end
                if turn<-1e-9 then
                    way=-1
                elseif turn>1e-9 then
                    check(way~=-1,what..": and never forward again after")
                    way=1
                end
                last=now
            end
            check(M.length(b.linear_velocity)<.01 and math.abs(w.model.wheels[2].angular_speed)<1e-6,
                string.format("%s: the bike stops: %.3f m/s",what,M.length(b.linear_velocity)))
            check(back<=math.pi/2+1e-9,string.format("%s: back %.1f degrees, at most the short way",what,math.deg(back)))
            local ahead=(flat_cranks-last)%math.pi
            if back>1e-6 then
                check(off_level(last)<=dragged+1e-9 and dragged<math.rad(.1),string.format("%s: back %.1f degrees, to the level the tap left: %.3f degrees off it, rocked back %.3f",
                    what,math.deg(back),math.deg(off_level(last)),math.deg(dragged)))
                went_back+=1
            elseif off_level(last)>math.rad(.1) then
                check(ahead<math.pi/2,string.format("%s: stopped %.1f degrees short of the level ahead, the nearer",what,math.deg(ahead)))
                waited+=1
            end
        end
        check(went_back>0 and waited>0,"braked both sides of a quarter turn")
        -- Quick taps on a body that moves ratchet the cranks forward, never back: a tap that catches them going back
        -- to a level is a stroke to the level ahead, and one that carries them past the level its stroke went to goes
        -- on to the next. Caught as a plain push, 3 steps of A every 12 or 15 steps at 4 m/s turned them back 120 and
        -- 196 degrees in 6 s, reversing 41 and 21 times. Ended at the level they passed, taps turned them back a few
        -- degrees onto it a tenth of a second later: 19 and 26 degrees with 8 and 4 reversals there, and at 6 and 7
        -- m/s, 3 steps every 12, 49 and 46 degrees with 18 and 15; 6 steps every 20, 115 and 193 with 15 and 17.
        local most_back,most_reversals=0,0
        for _,row in ipairs({{4,3,12},{4,3,15},{3,3,15},{6,3,12},{7,3,12},{6,6,20},{7,6,20}}) do
            local speed,taps,period=row[1],row[2],row[3]
            local what=string.format("%d m/s, A for %d steps every %d",speed,taps,period)
            local w=harness(flat)
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=speed})
            local out
            for _=1,150 do out,b=w.ride_step(b) end
            local last=out.presentation_pose.crank_phase
            local back,reversals,way=0,0,nil
            for i=1,360 do
                local phase=(i-1)%period
                if phase==0 then w.set_pad(0,0,true) elseif phase==taps then w.set_pad(0) end
                out,b=w.ride_step(b)
                local now=out.presentation_pose.crank_phase
                local turn=turn_of(last,now)
                if turn>1e-9 then
                    if way==-1 then reversals+=1 end
                    way=1
                elseif turn<-1e-9 then
                    back-=turn
                    if way==1 then reversals+=1 end
                    way=-1
                end
                last=now
            end
            check(back==0 and reversals==0,string.format("%s: back %.1f degrees in 6 s, %d reversals",what,math.deg(back),reversals))
            most_back,most_reversals=math.max(most_back,back),math.max(most_reversals,reversals)
        end
        print(string.format("MEASURE a tap of A from level cranks: %.1f degrees at least, on to the next level in %.2f s at most at 2 to 7 m/s; stopped on the way, %d went back the short way, %d waited; quick taps back %.1f degrees in 6 s at most, %d reversals",
            math.deg(smallest),slowest*h,went_back,waited,math.deg(most_back),most_reversals))
    end,"cranks")
    case(function() -- A push of A from cranks under 2 degrees short of a level is a stroke as from on it, and one from a stop short of the level ahead is a stroke whichever way the stopped wheel crept last.
        local ratio=25/9
        local flat_cranks=math.atan2(Geometry.pedals[1][2]-Geometry.bottom_bracket[2],Geometry.pedals[1][3]-Geometry.bottom_bracket[3])
        local function off_level(phase) local off=(phase-flat_cranks)%math.pi return math.min(off,math.pi-off) end
        local function turn_of(from,to) return math.atan2(math.sin(to-from),math.cos(to-from)) end
        local slack=math.rad(2)
        -- Pedalled at 4 m/s for a different time each and let go rolling at speed, the cranks come forward to the level
        -- ahead. Without press, the first step of the coast from the seventh on that leaves them under 2 degrees short
        -- of it; with it, A is pressed again after press steps of the coast and held until the cranks have turned
        -- far(ahead) from where the stroke began, ahead short of the level ahead, then let go: the gap, the first
        -- pedalled step's turn, and what the cranks did after, up to a sixth of a second after they come level.
        local function pushed(speed,k,press,far)
            local w=harness(flat)
            w.prompt=true
            local ridden=level();ridden.velocity={0,0,4}
            check(steps(w,ridden,3)==nil,"riding before pedalling")
            w.set_pad(0,0,true)
            local last=w.step(ridden).presentation_pose.crank_phase
            for _=1,3*k+2 do last=w.step(ridden).presentation_pose.crank_phase end
            local rolling=level();rolling.velocity={0,0,speed}
            w.set_pad(0)
            for i=1,press or 90 do
                last=w.step(rolling).presentation_pose.crank_phase
                local gap=(flat_cranks-last)%math.pi
                if not press and i>=7 and gap>1e-9 and gap<=slack then return i end
            end
            if not press then return nil end
            w.set_pad(0,0,true)
            local ahead,step,turned=nil,nil,0
            for _=1,120 do
                local now=w.step(rolling).presentation_pose.crank_phase
                if w.model.pedaling==true and ahead==nil then ahead,step=(flat_cranks-last)%math.pi,w.model.wheels[2].angular_speed*h/ratio end
                if ahead then turned+=turn_of(last,now) end
                last=now
                if ahead and turned>=far(ahead) then break end
            end
            w.set_pad(0)
            local back,rested=0,nil
            for i=1,180 do
                local now=w.step(rolling).presentation_pose.crank_phase
                local turn=turn_of(last,now)
                if turn<0 then back-=turn end
                if not rested and off_level(now)<1e-9 then rested=i end
                last=now
                if rested and i>=rested+10 then break end
            end
            return ahead,step,turned,back,rested
        end
        -- From under 2 degrees short of the level ahead, a push is a stroke to the level half a turn on, as from on the
        -- level: at 4 m/s, let go just past that one, it goes on to the next. Counted from the level a hair ahead, such
        -- pushes (at 2 and 4 m/s) were pedalling once past the second level, and let go there the rider backpedalled
        -- them 0.1 to 4.6 degrees onto it. At 1.2 m/s, where a pedalled step can be shorter than the gap, the stroke is
        -- kept from its first step, and let go a few degrees past the level a hair ahead it goes on to the next: refused
        -- for starting more than half a turn short of its level, pushes from 1.8 to 1.9 degrees short were plain ones
        -- and were backpedalled 4.4 to 4.7 degrees. Every other start is tried, as the suite has three minutes: all 24
        -- at 2 and 4 m/s found 21 such pushes, and at 1.2 and 1.25 m/s 4, none going back.
        local found={b=0,d=0}
        local function past_next(ahead) return ahead+math.pi+1e-6 end
        local function past_near(ahead) return ahead+math.rad(3) end
        for _,row in ipairs({{4,"b",past_next},{1.2,"d",past_near}}) do
            local speed,kind,far=row[1],row[2],row[3]
            for k=1,23,2 do
                local p=pushed(speed,k,nil)
                if p then
                    local what=string.format("%.2f m/s, start %d, A from step %d of the coast",speed,k,p)
                    local ahead,step,turned,back,rested=pushed(speed,k,p,far)
                    check(ahead~=nil,what..": the rider pedals")
                    if ahead and ahead>1e-9 and ahead<=slack and (kind=="b" or ahead>step) then
                        found[kind]+=1
                        check(back==0 and rested~=nil,string.format("%s: pushed from %.2f degrees short of a level through %.1f, let go the cranks went back %.2f degrees",
                            what,math.deg(ahead),math.deg(turned),math.deg(back)))
                    end
                end
            end
        end
        check(found.b>=5 and found.d>=2,string.format("pushes from under 2 degrees short of a level: %d let go past the next, %d with a first step shorter than the gap",found.b,found.d))
        -- Rolled back on the flat to a stop short of the level ahead, the stopped wheel creeping back a hair, and A held
        -- to ride off and let go at 1.75 or 2.35 m/s: the push is a stroke, and the cranks finish it forward. Started
        -- only from cranks moving toward their level, a push after a step the wheel crept back was a plain one, and let
        -- go the rider backpedalled the cranks to the level it had carried them past: 47.0 and 47.3 degrees in the two
        -- kept here, and 5.9 to 88.4 over six (.5, .6 and .9 m/s back, A for 45 and 60 steps).
        local finished=0
        for _,row in ipairs({{.5,45},{.6,60}}) do
            local v,taps=row[1],row[2]
            do
                local what=string.format("rolled back from %.1f m/s to a stop, A for %d steps",v,taps)
                local w=harness(flat)
                w.prompt=true
                local b=World.place(World.terrain.flat(),{speed=-v})
                local out
                for _=1,600 do out,b=w.ride_step(b) end
                local crept=false
                for _=1,300 do
                    out,b=w.ride_step(b)
                    if w.model.wheels[2].angular_speed<0 then crept=true break end
                end
                check(crept and M.length(b.linear_velocity)<.01,what..": stopped, the rear wheel creeps back")
                local last=out.presentation_pose.crank_phase
                local ahead=(flat_cranks-last)%math.pi
                check(ahead>slack and ahead<math.pi/2,string.format("%s: stopped %.1f degrees short of the level ahead",what,math.deg(ahead)))
                w.set_pad(0,0,true)
                for _=1,taps do out,b=w.ride_step(b) end
                check(b.linear_velocity[3]>1.5,string.format("%s: rolling on at %.2f m/s",what,b.linear_velocity[3]))
                w.set_pad(0)
                last=out.presentation_pose.crank_phase
                local back=0
                for _=1,240 do
                    out,b=w.ride_step(b)
                    local now=out.presentation_pose.crank_phase
                    local turn=turn_of(last,now)
                    if turn<0 then back-=turn end
                    last=now
                end
                check(back==0 and off_level(last)<1e-9,string.format("%s: let go, the cranks went back %.2f degrees and ended %.2f off level",
                    what,math.deg(back),math.deg(off_level(last))))
                finished+=1
            end
        end
        print(string.format("MEASURE pushes from under 2 degrees short of a level: %d let go past the next, %d with a first step shorter than the gap; %d from a stop short of the level ahead finished forward",
            found.b,found.d,finished))
    end,"cranks")
    case(function() -- With no pedal latch reported, as from ForceStage's zero stage, the cranks hold, and a rear wheel turning backward takes them back with it.
        local ratio=25/9
        local function turn_of(from,to) return math.atan2(math.sin(to-from),math.cos(to-from)) end
        local w=harness(flat)
        w.prompt=true
        w.no_cadence=true
        local ridden=level();ridden.velocity={0,0,2}
        check(steps(w,ridden,3)==nil,"riding")
        local last=w.step(ridden).presentation_pose.crank_phase
        -- Slowing from 2 m/s to rolling back at 1. Held still whatever the wheel did, the cranks stood on a rear wheel
        -- turning back for all 182 of those steps.
        local held,turned=0,0
        for i=1,240 do
            local pose=level();pose.velocity={0,0,math.max(2-2*i*h,-1)}
            local now=w.step(pose).presentation_pose.crank_phase
            local turn=turn_of(last,now)
            local rear=w.model.wheels[2].angular_speed
            check(w.model.pedaling==nil,"no pedal latch is reported")
            if rear<0 then
                check(math.abs(turn-rear*h/ratio)<1e-9,string.format("step %d: the cranks turn %.3g degrees on a wheel turning them back %.3g",i,math.deg(turn),math.deg(rear*h/ratio)))
                turned+=1
            else
                check(turn==0,string.format("step %d: the rear wheel turning forward, the cranks turn %.5f",i,turn))
                held+=1
            end
            last=now
        end
        check(held>=30 and turned>=150,string.format("the cranks held on %d steps and went back with the wheel on %d",held,turned))
    end,"cranks")
    case(function() -- In a nose manual the rider is drawn standing, hips forward over the bars by the physics' shift, and sits back down after it.
        local w=harness(flat)
        w.prompt=true
        local pose=nose_down(28,4)
        check(in_nose_manual(w,pose,120)==nil,"a nose manual held at 28 degrees for two seconds")
        local out=w.step(pose)
        local shown=out.presentation_pose
        check(w.model.nose_manual_active==true and w.model.manual_active~=true,"the kernel holds the nose manual")
        check(shown.rider_shift~=nil and shown.rider_shift>=-.30 and shown.rider_shift<=-.05,
            "the rider is drawn shifted forward by the weight the hold takes: "..tostring(shown.rider_shift).." against the model's "
            ..tostring(w.model.manual_shift))
        check(math.abs(shown.rider_shift-w.model.manual_shift)<=.0075+1e-9,"held, the drawn shift is the physics' to under a centimetre: "
            ..tostring(shown.rider_shift).." against "..tostring(w.model.manual_shift))
        local flat_cranks=math.atan2(Geometry.pedals[1][2]-Geometry.bottom_bracket[2],Geometry.pedals[1][3]-Geometry.bottom_bracket[3])
        local off=(shown.crank_phase-flat_cranks)%math.pi
        check(math.min(off,math.pi-off)<1e-9,"the cranks are level: "..tostring(shown.crank_phase))
        check(shown.rider_standing==1 and shown.rider_nose==1 and shown.rider_over==1,"standing, all the way over the bars: "
            ..tostring(shown.rider_standing).." "..tostring(shown.rider_nose).." "..tostring(shown.rider_over))
        -- As Core composes it, against the ordinary rider on the same body: the hips travel along the road as far as the
        -- physics moves the weight, with the hands on the grips and the feet on the pedals.
        local body=w.samples[w.serial]
        local frame={center_of_mass={body.position.x,body.position.y,body.position.z},rotation=body.rotation}
        local articulation={steer=shown.steer,crank_phase=shown.crank_phase}
        local rider=MP.manual_rider(shown.rider_shift,shown.rider_standing,shown.rider_nose,shown.rider_over)
        local over=MP.compose({bike=frame,articulation=articulation,rider=rider})
        local still=MP.compose({bike=frame,articulation=articulation})
        local travel=over.targets.hips[3]-still.targets.hips[3]
        check(math.abs(travel+w.model.manual_shift)<=.03,string.format("the hips go %.3f m forward along the road for the physics' %.3f",
            travel,-w.model.manual_shift))
        check(math.abs(over.targets.hips[2]-still.targets.hips[2])<=.03,"at the height they ride at: "
            ..tostring(over.targets.hips[2]-still.targets.hips[2]))
        local miss=0
        for i,name in ipairs({"left_arm","right_arm"}) do
            local p=over.planned[name]
            local palm=MP.math.turn(p.tip_rotation,{MP.CONTACTS.palm_reach,0,(i==1 and 1 or -1)*(MP.CONTACTS.grip_radius+MP.CONTACTS.palm_gap)})
            miss=math.max(miss,M.length(M.sub(M.add(p.tip,palm),over.targets.grips[i])))
            check(not over.diagnostics.limbs[name].clamped,"the "..name.." reaches its grip")
        end
        for i,name in ipairs({"left_leg","right_leg"}) do
            miss=math.max(miss,M.length(M.sub(over.planned[name].tip,over.targets.ankles[i])))
            check(not over.diagnostics.limbs[name].clamped,"the "..name.." reaches its pedal")
        end
        check(miss<=1e-4,"the hands hold the grips and the feet the pedals: "..miss)
        print(string.format("MEASURE nose manual at 28 degrees: physics shift %.3f, drawn %.3f, hips forward %.3f m and up %.3f m along the road",
            -w.model.manual_shift,-shown.rider_shift,travel,over.targets.hips[2]-still.targets.hips[2]))
        -- Posed level, the bike is never thrown up, so the kernel's throw runs on: far past what the pose takes.
        local level_w=harness(flat)
        local ridden=level();ridden.velocity={0,0,4}
        check(steps(level_w,ridden,3)==nil,"riding before the nose manual")
        level_w.set_pad(.53)
        local model_past,drawn_past,lowest,stood=false,false,0,0
        for i=1,40 do
            local out=level_w.step(ridden)
            check(not out.stop_requested,"the throw rides on: "..tostring(out.issue))
            local m,a=level_w.model,out.presentation_pose
            if m.nose_manual_active==true and m.manual_shift< -.30 then model_past=true end
            if a.rider_shift then
                drawn_past=drawn_past or a.rider_shift< -.10
                lowest=math.min(lowest,a.rider_shift)
                stood=a.rider_standing
            end
        end
        check(model_past,"the kernel's throw asks more than .3 m of the weight forward")
        check(drawn_past and lowest>=-.30-1e-12,"the drawn shift follows it and stops at .3 m: "..lowest)
        -- Let go: the shift eases out, the rider sits down, and the hips keep their line as they come back. Moving
        -- forward when the stick goes, the shift first slows to a stop, no more than 12 mm on, then comes back.
        level_w.set_pad(0)
        local start=lowest
        local last,peak,turned,standing,sitting,fields,gone=lowest,math.abs(lowest),false,stood,false,0,nil
        local nose_was,over_was=nil,nil
        for i=1,120 do
            local out=level_w.step(ridden)
            check(not out.stop_requested,"letting go rides on: "..tostring(out.issue))
            local a=out.presentation_pose
            if a.rider_shift~=nil then
                local now=math.abs(a.rider_shift)
                check(a.rider_shift<=0,"step "..i..": the shift comes back to none without going past it: "..a.rider_shift)
                if now<math.abs(last)-1e-12 then turned=true end
                check(not turned or now<=math.abs(last)+1e-12,string.format("step %d: once on its way back the shift eases toward none, %.4f to %.4f",
                    i,last,a.rider_shift))
                peak=math.max(peak,now)
                nose_was=nose_was or a.rider_nose;over_was=over_was or a.rider_over or 0
                check(a.rider_nose==nose_was and (a.rider_over or 0)==over_was,"step "..i..": the hips keep their line as the shift eases out: "
                    ..tostring(a.rider_nose).." "..tostring(a.rider_over))
                last=a.rider_shift
            else
                check(a.rider_standing==nil and a.rider_nose==nil and a.rider_over==nil,"step "..i..": the standing and the nose go with the shift")
            end
            -- Still standing up when the stick goes, the rider first stops rising, then sits down.
            local sat=a.rider_standing or 0
            if sat<standing-1e-12 then sitting=true end
            check(math.abs(sat-standing)<=4*h+1e-9 and (not sitting or sat<=standing+1e-12),string.format(
                "step %d: the rider sits down no faster than 4 a second, %.3f to %.3f",i,standing,sat))
            standing=sat
            if a.rider_shift==nil and not gone then gone=i end
            if i==120 then for _ in pairs(a) do fields+=1 end end
        end
        check(peak<=math.abs(start)+.012,string.format("the shift goes on at most 12 mm as it stops: %.4f from %.4f",peak,math.abs(start)))
        check(gone~=nil and gone<=110 and fields==8,"and ordinary riding's eight-field pose is back from step "..tostring(gone)..": "..fields)
        -- A rear manual is drawn as before: no nose.
        local rear=harness(flat)
        local back=level();back.velocity={0,0,4}
        check(in_manual(rear,back,12)==nil and rear.model.manual_active==true,"a rear manual")
        local drawn=rear.step(back).presentation_pose
        check(drawn.rider_shift>0 and drawn.rider_nose==nil,"a rear manual is drawn shifted back with no nose: "..tostring(drawn.rider_nose))
        -- A nose manual rolled onto a kerb is drawn lifted onto it on its front wheel, not nodded about the rear in the air.
        local kerb=false
        local kerbed=harness(function(from,to,count,i)
            if count==2 and i==1 and kerb then return hit(from,to,from.y-R+.15,{0,1,0}) end
            return flat(from,to)
        end)
        kerbed.prompt=true
        local on_road=nose_down(28,4)
        check(in_nose_manual(kerbed,on_road,12)==nil and kerbed.model.nose_manual_active==true,"a nose manual on the road")
        check(kerbed.step(on_road).presentation_pose.movement_bike_lift==nil,"on the road the nose manual draws the bike on its body")
        kerb=true
        local lifts={}
        for i=1,6 do
            local out=kerbed.step(on_road)
            check(not out.stop_requested,"riding the nose manual onto the kerb: "..tostring(out.issue))
            local lifted=out.presentation_pose
            check(math.abs(lifted.movement_bike_pitch)<1e-6,
                "the drawn bike is not pitched about its rear wheel in the air: "..lifted.movement_bike_pitch)
            local front,body=drawn_touch(kerbed.samples[kerbed.serial],lifted,4)
            local behind,rear_body=drawn_touch(kerbed.samples[kerbed.serial],lifted,3)
            local up=front[2]-body[2]
            lifts[i]=string.format("%.3f",up)
            check(math.abs(front[1]-body[1])<.002 and math.abs(front[3]-body[3])<.002,string.format(
                "the front tyre is drawn straight up off where the body's touches, not ahead of it: %.4f %.4f",front[1]-body[1],front[3]-body[3]))
            check(M.length(M.sub(M.sub(behind,rear_body),M.sub(front,body)))<.002,"and the rear goes up with it: the whole bike is lifted")
            if i>=3 then
                check(math.abs(front[2]-(.15-.01))<.002,"the front tyre is drawn on the kerb top, its bottom at "..front[2].." against .15")
            end
        end
        check(lifts[1]=="0.050" and lifts[2]=="0.100" and lifts[3]=="0.140","it comes up 5 cm a step: "..table.concat(lifts," "))
    end)
    case(function() -- Into a nose manual from riding, held, let go, or turned into a manual, the knees stay off the bars wherever the cranks stopped.
        local Q,C=MP.math,MP.CONTACTS
        local bar_radius=.055*Geometry.scale
        local function sub(a,b) return {a[1]-b[1],a[2]-b[2],a[3]-b[3]} end
        local function dot(a,b) return a[1]*b[1]+a[2]*b[2]+a[3]*b[3] end
        local function distance(a,b) local d=sub(a,b) return math.sqrt(dot(d,d)) end
        -- The least distance from segment p1-q1 to segment p2-q2.
        local function segment(p1,q1,p2,q2)
            local d1,d2,r=sub(q1,p1),sub(q2,p2),sub(p1,p2)
            local a,e,f=dot(d1,d1),dot(d2,d2),dot(d2,r)
            local s,t
            if a<=1e-12 then s=0;t=math.clamp(f/e,0,1)
            else
                local c,b=dot(d1,r),dot(d1,d2)
                local den=a*e-b*b
                s=den~=0 and math.clamp((b*f-c*e)/den,0,1) or 0
                t=(b*s+f)/e
                if t<0 then t=0;s=math.clamp(-c/a,0,1) elseif t>1 then t=1;s=math.clamp((b-c)/a,0,1) end
            end
            return distance({p1[1]+d1[1]*s,p1[2]+d1[2]*s,p1[3]+d1[3]*s},{p2[1]+d2[1]*t,p2[2]+d2[2]*t,p2[3]+d2[3]*t})
        end
        local flat_cranks=math.atan2(Geometry.pedals[1][2]-Geometry.bottom_bracket[2],Geometry.pedals[1][3]-Geometry.bottom_bracket[3])
        local function off_level(phase) local off=(phase-flat_cranks)%math.pi return math.min(off,math.pi-off) end
        -- The rider as Core composes it (bike_runtime_core pose_step: the body one read behind, the drawn articulation,
        -- MP.manual_rider), at the cranks drawn, against the bars drawn with it. The worst is kept: the knees, thighs and
        -- shins to the bar line less its radius, the torso to it, the lowest joint over the flat road, and how far a palm
        -- or an ankle misses its grip or pedal.
        local worst={legs=math.huge,torso=math.huge,ground=math.huge,miss=0,refused=0,clamped=0,poses=0,over=0,step=0}
        local hips_was=nil
        local function sweep(w,shown,label)
            local body=w.samples[w.serial-1]
            local rider=nil
            if shown.rider_shift~=nil then
                local why
                rider,why=MP.manual_rider(shown.rider_shift,shown.rider_standing,shown.rider_nose,shown.rider_over)
                if not rider then worst.refused+=1;worst.why=worst.why or label..": "..tostring(why) end
            end
            worst.over=math.max(worst.over,shown.rider_over or 0)
            local out,why=MP.compose({bike={center_of_mass={body.position.x,body.position.y,body.position.z},rotation=body.rotation},
                articulation={steer=shown.steer or 0,crank_phase=shown.crank_phase,movement_bike_pitch=shown.movement_bike_pitch or 0,
                    movement_bike_lift=shown.movement_bike_lift,movement_bike_shift=shown.movement_bike_shift},rider=rider})
            worst.poses+=1
            if not out or not MP.validate_pose(out.pose) then
                worst.refused+=1;worst.why=worst.why or label..": "..tostring(why)
                return
            end
            local left,right=out.targets.grips[1],out.targets.grips[2]
            for i,name in ipairs({"left_arm","right_arm"}) do
                local p=out.planned[name]
                local palm=Q.turn(p.tip_rotation,{C.palm_reach,0,(i==1 and 1 or -1)*(C.grip_radius+C.palm_gap)})
                worst.miss=math.max(worst.miss,distance({p.tip[1]+palm[1],p.tip[2]+palm[2],p.tip[3]+palm[3]},out.targets.grips[i]))
                if out.diagnostics.limbs[name].clamped then worst.clamped+=1 end
                worst.ground=math.min(worst.ground,p.root[2],p.middle[2],p.tip[2])
            end
            for i,name in ipairs({"left_leg","right_leg"}) do
                local p=out.planned[name]
                worst.miss=math.max(worst.miss,distance(p.tip,out.targets.ankles[i]))
                if out.diagnostics.limbs[name].clamped then worst.clamped+=1 end
                local legs=math.min(segment(p.middle,p.middle,right,left),segment(p.root,p.middle,right,left),
                    segment(p.middle,p.tip,right,left))-bar_radius
                if legs<worst.legs then
                    worst.legs,worst.at=legs,string.format("%s, cranks %.0f degrees off level, over %.2f",label,math.deg(off_level(shown.crank_phase)),
                        shown.rider_over or 0)
                end
                worst.ground=math.min(worst.ground,p.root[2],p.middle[2],p.tip[2])
            end
            local l,r=out.planned.left_arm.root,out.planned.right_arm.root
            worst.torso=math.min(worst.torso,segment(out.targets.hips,{(l[1]+r[1])/2,(l[2]+r[2])/2,(l[3]+r[3])/2},right,left)-bar_radius)
            local hips=Q.turn(Q.conjugate(body.rotation),M.sub(out.planned.hips.position,{body.position.x,body.position.y,body.position.z}))
            if hips_was then
                local moved=M.length(M.sub(hips,hips_was))
                if moved>worst.step then worst.step,worst.step_at=moved,label end
            end
            hips_was=hips
        end
        -- Pedalled at 4 m/s for a different time each, so the cranks stop at 24 phases round the turn, then at once into
        -- the nose manual: the bike pitched down onto its front wheel a degree and a half a step to 28, held there, then
        -- let go and set back down on both wheels. Not pedalling, the cranks only come toward level.
        local starts={}
        for k=0,23 do
            local w=harness(flat)
            w.prompt=true
            local ridden=level();ridden.velocity={0,0,4}
            check(steps(w,ridden,3)==nil,"riding before the nose manual")
            w.set_pad(0,0,true)
            local cranks=nil
            for _=1,3*k+1 do cranks=w.step(ridden).presentation_pose.crank_phase end
            starts[#starts+1]=string.format("%.0f",math.deg(off_level(cranks)))
            local plan={}
            for i=1,20 do plan[#plan+1]={.53,28*i/20,"lifting"} end
            for _=1,60 do plan[#plan+1]={.53,28,"held"} end
            for i=1,20 do plan[#plan+1]={0,28*(20-i)/20,"dropping"} end
            for _=1,40 do plan[#plan+1]={0,0,"riding after"} end
            local first,drawn,last,way=nil,0,cranks,nil
            hips_was=nil
            for i,leg in ipairs(plan) do
                w.set_pad(leg[1])
                local out=w.step(nose_down(leg[2],4))
                local what=string.format("start %d, %s, step %d",k,leg[3],i)
                check(not out.stop_requested,what..": the nose manual rides on: "..tostring(out.issue))
                local shown=out.presentation_pose
                local turn=math.atan2(math.sin(shown.crank_phase-last),math.cos(shown.crank_phase-last))
                check(math.abs(turn)<=7*h+1e-9,string.format("%s: the cranks turn %.3f rad in a step",what,turn))
                -- Not pedalling, they go one way, to a level, and stay there.
                if turn~=0 then
                    way=way or (turn>0 and 1 or -1)
                    check(turn*way>0,what..": the cranks do not turn back")
                end
                last=shown.crank_phase
                if shown.rider_shift~=nil then
                    drawn+=1
                    if not first then
                        first=i
                        check(w.model.nose_manual_active==true and shown.rider_shift<0 and shown.rider_nose==1,
                            what..": drawn forward from its first step, the rider is on the front wheel: "..tostring(shown.rider_nose))
                    end
                end
                if i==80 then
                    check(off_level(shown.crank_phase)<1e-9 and shown.rider_over==1,string.format(
                        "%s: by the end of the hold the cranks are level and the hips all the way over the bars: %.1f degrees, over %s",
                        what,math.deg(off_level(shown.crank_phase)),tostring(shown.rider_over)))
                end
                sweep(w,shown,what)
            end
            check(first~=nil and first<=8 and drawn>=80 and w.step(ridden).presentation_pose.rider_shift==nil,
                "the nose manual is drawn from step "..tostring(first).." for "..drawn.." steps and gone after")
        end
        print("MEASURE nose manual sweep: cranks stopped "..table.concat(starts," ").." degrees off level")
        -- From a nose manual held level into a manual: the forward shift eases back with the hips kept on their line.
        local into=harness(flat)
        into.prompt=true
        hips_was=nil
        local ridden=level();ridden.velocity={0,0,4}
        check(in_nose_manual(into,ridden,60)==nil and into.model.nose_manual_active==true,"a nose manual held level")
        into.set_pad(-.53)
        local held,manual=0,false
        for i=1,60 do
            local out=into.step(ridden)
            check(not out.stop_requested,"into a manual: "..tostring(out.issue))
            local shown=out.presentation_pose
            manual=manual or into.model.manual_active==true
            if shown.rider_shift~=nil and shown.rider_shift<0 and into.model.manual_active==true then
                held+=1
                check(shown.rider_nose==1,"step "..i..": in the manual the hips keep the nose manual's line while the shift is still forward: "
                    ..tostring(shown.rider_nose))
            end
            sweep(into,shown,string.format("into a manual, step %d",i))
        end
        check(manual and held>=1,"the manual comes in with the shift still forward, for "..held.." steps")
        check(worst.refused==0 and worst.poses==24*140+60,"every rider composes and keeps the joint contract: "..tostring(worst.why))
        check(worst.over==1,"the hips go all the way over the bars")
        check(worst.clamped==0 and worst.miss<=1e-4,string.format("the hands hold their grips and the feet their pedals: %d clamped, %.6f off",
            worst.clamped,worst.miss))
        -- Measured: hips up over the bars kept every crank phase 10 cm off them, and over the bars at level cranks 8.5 cm
        -- or more. Taken over before the cranks came level, the knees met the bars a pedal high in front.
        check(worst.legs>=.05,string.format("the knees, thighs and shins stay %.3f off the bars (%s)",worst.legs,tostring(worst.at)))
        check(worst.torso>=.25,string.format("and the torso %.3f",worst.torso))
        check(worst.ground>=.2,string.format("no part of the rider goes near the road: %.3f",worst.ground))
        check(worst.step<=.033,string.format("the hips move at most %.1f mm a tick on the bike (%s)",worst.step*1000,tostring(worst.step_at)))
        print(string.format("MEASURE nose manual sweep: knees %.3f off the bars at worst (%s), torso %.3f, lowest joint %.3f, hips %.1f mm a tick at most (%s)",
            worst.legs,tostring(worst.at),worst.torso,worst.ground,worst.step*1000,tostring(worst.step_at)))
        -- Steered: the bars turned to full lock either way through the same sweep at 2 to 4 m/s, and through the lift at
        -- 1.6 m/s, below where a nose manual starts; thrown from level riding with the bars turned; and nose manuals
        -- ridden on a body that moves, held at full lock. Composed still with the bars turned half a radian and the
        -- hips all the way over at a .23 hold on a bike pitched 28 degrees, the knees came 2.5 cm off the bars. Ridden,
        -- the kernel keeps a held nose manual's bars to the front contact's path (.19 rad at most here once the hips
        -- are over); bars turned near half a radian with the hips over come only on a bike pitched little, lifting or
        -- thrown from level at 1.6 m/s, where the knees have room.
        worst={legs=math.huge,torso=math.huge,ground=math.huge,miss=0,refused=0,clamped=0,poses=0,over=0,step=0}
        local turned,turned_over,ridden_over=0,0,0
        local ridden=false
        local function steered(w,shown,label)
            turned=math.max(turned,math.abs(shown.steer or 0))
            if (shown.rider_over or 0)>=.5 then
                turned_over=math.max(turned_over,math.abs(shown.steer or 0))
                if ridden then ridden_over=math.max(ridden_over,math.abs(shown.steer or 0)) end
            end
            if w.samples[w.serial-1] then sweep(w,shown,label) end
        end
        local plan={}
        for i=1,20 do plan[#plan+1]={.53,28*i/20,"lifting"} end
        for _=1,60 do plan[#plan+1]={.53,28,"held"} end
        for i=1,20 do plan[#plan+1]={0,28*(20-i)/20,"dropping"} end
        for _=1,40 do plan[#plan+1]={0,0,"riding after"} end
        for _,row in ipairs({{1,4},{-1,4},{1,3},{-1,2},{1,2},{1,1.6},{-1,1.6}}) do
            local steer,speed=row[1],row[2]
            for k=0,23,2 do
                local w=harness(flat)
                w.prompt=true
                local ridden=level();ridden.velocity={0,0,speed}
                check(steps(w,ridden,3)==nil,"riding before the steered nose manual")
                w.set_pad(0,steer,true)
                for _=1,3*k+1 do w.step(ridden) end
                hips_was=nil
                for i,leg in ipairs(plan) do
                    w.set_pad(leg[1],steer)
                    local out=w.step(nose_down(leg[2],speed))
                    local what=string.format("steer %.0f at %.1f m/s, start %d, %s, step %d",steer,speed,k,leg[3],i)
                    check(not out.stop_requested,what..": the nose manual rides on: "..tostring(out.issue))
                    steered(w,out.presentation_pose,what)
                end
            end
        end
        for _,row in ipairs({{1,1.6},{-1,1.6},{-.5,2},{-1,3},{1,4}}) do
            local steer,speed=row[1],row[2]
            local w=harness(flat)
            w.prompt=true
            local ridden=level();ridden.velocity={0,0,speed}
            check(steps(w,ridden,40)==nil,"riding level before the throw")
            w.set_pad(.53,steer)
            hips_was=nil
            for i=1,60 do
                local out=w.step(ridden)
                steered(w,out.presentation_pose,string.format("thrown level, steer %.1f at %.1f m/s, step %d",steer,speed,i))
            end
        end
        local ridden_nose=0
        ridden=true
        for _,row in ipairs({{-1,2},{1,3},{-1,4}}) do
            local steer,speed=row[1],row[2]
            local w=harness(flat)
            w.prompt=true
            local b=World.place(World.terrain.flat(),{speed=speed})
            hips_was=nil
            for i=1,200 do
                if i==41 then w.set_pad(1,steer) elseif i==161 then w.set_pad(0,0) end
                local out
                out,b=w.ride_step(b)
                local what=string.format("ridden at %.0f m/s, steer %.0f, step %d",speed,steer,i)
                check(not out.stop_requested,what..": the nose manual rides on: "..tostring(out.issue))
                if w.model.nose_manual_active==true then ridden_nose+=1 end
                steered(w,out.presentation_pose,what)
            end
        end
        check(ridden_nose>=300 and worst.over==1,"ridden steered nose manuals, the hips over the bars: "..ridden_nose.." steps")
        check(worst.refused==0 and worst.clamped==0 and worst.miss<=1e-4,string.format("steered, every rider composes, hands and feet on: %d clamped, %.6f off, %s",
            worst.clamped,worst.miss,tostring(worst.why)))
        check(turned>=.4,string.format("the bars are drawn turned: %.3f rad",turned))
        check(worst.legs>=.05,string.format("steered, the knees, thighs and shins stay %.3f off the bars (%s)",worst.legs,tostring(worst.at)))
        check(worst.step<=.033,string.format("steered, the hips move at most %.1f mm a tick on the bike (%s)",worst.step*1000,tostring(worst.step_at)))
        print(string.format("MEASURE steered nose manuals: knees %.3f off the bars at worst (%s); bars drawn %.3f rad at most, %.3f with the hips over, %.3f ridden; %d ridden nose manual steps",
            worst.legs,tostring(worst.at),turned,turned_over,ridden_over,ridden_nose))
    end)
    -- The left stick in the air (forces.lua air_turn_rate). ride(ground, b, count, pad, each) rides count steps from
    -- b, the pad from pad(i, b, state) after the first six; it records the turn about the bike's up since take-off,
    -- the rate at landing, the largest tilt and why the ride stopped, if it did.
    local function along(b) return M.dot(b.linear_velocity,M.turn(M.normalized(b.orientation),{0,0,1})) end
    local function tilt(b) return math.deg(math.acos(math.clamp(M.turn(M.normalized(b.orientation),{0,1,0})[2],-1,1))) end
    local function ride(ground,b,count,pad,each,unassisted)
        local w=harness(ground,nil,unassisted) w.prompt=true
        local st={turn=0,air=0,max_tilt=0}
        for i=1,count do
            w.set(i<=6 and {} or pad(i,b,st) or {})
            local out
            out,b=w.ride_step(b)
            local up=M.turn(M.normalized(b.orientation),{0,1,0})
            if st.took_off then st.turn+=math.deg(M.dot(b.angular_velocity,up))*h end
            local airborne=w.model and w.model.valid and w.model.balance_support_mask==0
            if airborne then
                st.air+=1
                if st.air==1 and not st.took_off then st.took_off=i end
            else
                if st.air>=8 and st.took_off and not st.landed then
                    st.landed,st.turn_land,st.rate_land=i,st.turn,M.dot(b.angular_velocity,up)
                end
                st.air=0
            end
            st.max_tilt=math.max(st.max_tilt,tilt(b))
            if each then each(i,b,out,w,st) end
            if out.stop_requested then st.stop=tostring(out.issue) break end
        end
        st.b=b
        return st
    end
    -- A full hop from a ride at speed: A up to speed, R3 at step 120, and the left stick as stick(i, state) gives it.
    local function hop(speed,stick)
        return ride(flat,World.place(World.terrain.flat(),{speed=speed}),360,function(i,b,st)
            return {left_x=stick(i,st),r3=i>=120 and i<126,a=i<100 and along(b)<speed}
        end)
    end
    case(function() -- R3 over a kerb with a barspin and manual ready on the way down.
        for _,row in ipairs({{2.75,6,2},{2.80,5,3},{2.75,1},{2.80,6,nil,true},
            {2.60,6,4,false,.18},{2.60,4,nil,false,.18},{2.60,6,nil,false,.30}}) do
            local edge,hold,at_tick,blocked,depth=unpack(row,1,5)
            local function kerb(from,to) return hit(from,to,from.z>=edge and -(depth or .12) or 0,{0,1,0}) end
            local count,at,flight,manual=0,nil,nil,0
            local st=ride(kerb,World.place(World.terrain.flat(),{speed=0}),268,function(i)
                local k=i-108
                local bar=k>=10 and k<17
                return {a=i<100,r3=k>=0 and k<hold,lb=bar or blocked and k==1,
                    right_y=bar and -1 or k>=17 and k<26 and -.4 or k>=26 and k<122 and -.5622 or 0}
            end,function(i,b,out,w)
                local sent=w.by_serial[w.serial]
                if sent and sent.impulse then count+=1;at=i-108 end
                if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                if i>=160 and w.model and w.model.manual_active then manual+=1 end
            end,true)
            check(not st.stop and st.max_tilt<40,"the kerb does not throw the rider")
            if not at_tick then
                check(count==0,"release, bumper and tall drop must all cancel the hold")
            else
                check(count==1 and at==at_tick and at<hold,"pop once, only after the wheel settles and while R3 is held")
                check(flight and flight.hop_early>0 and flight.tricks[1] and flight.tricks[1].outcome=="caught" and manual>40,
                    "catch the barspin and lift into the manual")
            end
        end
    end)
    case(function() -- A 20 cm kerb at the crossing. The nose passes ten degrees before the tyre settles.
        for _,depth in {.2,.2001,.22} do
            local top=true
            local w=harness(function(from,to)
                return hit(from,to,top and from.z<0 and depth or 0,{0,1,0})
            end)
            w.prompt=true
            local count,when,stopped=0,nil,false
            -- Pitch, front tyre clearance and vertical speed, through the gap and the first two touches.
            for i,r in ipairs({{8.41,.0552,-.43},{9.19,.0424,-.43},{9.97,.0297,-.43},
                {10.73,.0174,-.43},{11.20,.0072,-.42},{11.34,0,-.37},{10.93,-.0022,-.30}}) do
                top=i<=2
                local rotation=pitch_of(math.rad(r[1]))
                local front=M.turn(rotation,M.sub(Geometry.front_axle,Geometry.com))
                w.set({r3=i>=3})
                local out=w.step({position={0,R+r[2]-front[2],0},rotation=rotation,velocity={0,r[3],3.75}})
                if out.stop_requested then stopped=true end
                local sent=w.by_serial[w.serial]
                if sent and sent.impulse then count+=1;when=i end
            end
            check(not stopped and (depth<.21 and count==1 and when==7 or depth>.21 and count==0),
                string.format("kerb %.4f m, impulse count %d, tick %s",depth,count,tostring(when)))
        end
    end)
    case(function() -- R3 held on a front-first 180 can wait for the rear wheel for one step.
        for _,speed in ipairs({9,10}) do
            for _,side in ipairs({-1,1}) do
                for _,held in ipairs({false,true}) do
                    local f,touch,settled
                    local st=ride(flat,World.place(World.terrain.flat(),{speed=speed}),220,function(i,b)
                        local k=i-40
                        return {left_x=k>=0 and k<44 and side or 0,a=i<30 and along(b)<speed,
                            r3=k>=0 and k<6 or k>=44 and k<(held and 52 or 45)}
                    end,function(i,b,out,w)
                        if i==86 then touch=w.model.balance_support_mask end
                        if i==87 then settled=w.model.balance_support_mask end
                        if out.air_tricks then f=out.air_tricks.last_flight end
                    end)
                    check(touch==1 and settled==3 and not st.stop and st.max_tilt<14,
                        "fast 180 settles on both wheels before riding away")
                    check(f and (held and f.number==2 and f.hop_early>0 or not held and f.number==1),
                        "hold across the front-first landing to hop again, release to roll out")
                end
            end
        end
    end)
    case(function() -- A late bumper decision still leaves room for the catch on a moving bike.
        for _,row in ipairs({{0,0},{0,4},{0,7.5},{-.08,4},{.08,7.5}}) do
            local grade,speed=row[1],row[2]
            for _,at in ipairs({22,23,24,25,28}) do
                local b=World.place(World.terrain.flat(),{speed=speed})
                local a=-math.atan(grade)
                b.orientation={math.sin(a/2),0,0,math.cos(a/2)}
                b.linear_velocity=M.mul(M.turn(b.orientation,{0,0,1}),speed)
                b.center_of_mass[2]/=math.cos(a)
                local flight,prior,peak,last,rot=nil,0,0,0,0
                local notice
                local side=speed==4 and -1 or 1
                local st=ride(profile(function(z) return grade*z end,function() return grade end),b,161,function(i)
                    local k=i-29
                    local first=k>=3 and k<9
                    local second=k>=at and k<at+7
                    return {r3=k>=0 and k<3,lb=side>0 and first or side<0 and second,
                        rb=side<0 and first or side>0 and second,right_x=first and -side or 0,right_y=second and -1 or 0}
                end,function(i,b,out)
                    local pose=out.presentation_pose
                    if pose then
                        local angle=pose.barspin or 0
                        local step=(angle-prior+math.pi)%(math.pi*2)-math.pi
                        rot+=step
                        prior=angle
                        peak=math.max(peak,math.abs(step))
                        if (pose.barspin_release or 0)>0 then last=i end
                    end
                    if i==85 then notice=out.trick_notice end
                    if i==161 then check(not out.trick_notice,"combo hint expired") end
                    if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                end)
                check(not st.stop and st.landed and flight and flight.tricks[1] and flight.tricks[1].outcome=="done",
                    "the first hand is back on the bars")
                local names=side>0 and "One Hander Left + Barspin Right" or "One Hander Right + Barspin Left"
                check(notice==(at<=24 and names or "Start the next trick sooner"),"combo hint "..tostring(notice))
                if at<=24 then
                    check(flight.tricks[2] and flight.tricks[2].outcome=="caught" and st.landed-last>=2,
                        "the bars are caught with no hand release on contact")
                    check(math.abs(math.deg(rot)-side*360)<.01 and math.deg(peak)<32 and
                        math.round(math.deg(peak))==({29,30,32})[at-21],"one complete turn, only as fast as needed")
                else
                    check(#flight.tricks==1 and peak==0 and last==0,"a later flick never starts a partial turn")
                end
            end
        end
    end)
    case(function() -- R3 as a partial turn touches down. Brake the roll at takeoff, leaving the next turn to the rider.
        for _,row in ipairs({{4,17,-83,0},{4,17,83,0},{4,0,0,0},{4,44,180,0},{6.1,17,83,0},{7,17,83,0},{7,17,83,-.8}}) do
            local speed,hold,angle,again=row[1],row[2],row[3],row[4]
            local pop,roll,rise,first,second
            local st=ride(flat,World.place(World.terrain.flat(),{speed=speed}),285,function(i,b)
                local k=i-40
                -- Buffer R3 at 4 m/s, press it on the first grounded update at 7 m/s.
                local press=speed==4 and 45 or 47
                return {left_x=k>=0 and k<hold and math.sign(angle) or k>=49 and k<79 and again or 0,
                    r3=k>=0 and k<6 or k>=press and k<press+6,a=i<30 and along(b)<speed}
            end,function(i,b,out,w)
                if w.model and w.model.hop_applied and w.controls.hop_give_back then pop=i end
                if pop and i==pop+1 then
                    roll=M.dot(b.angular_velocity,M.turn(M.normalized(b.orientation),{0,0,1}))
                    rise=b.linear_velocity[2]
                end
                local f=out.air_tricks and out.air_tricks.last_flight
                if f and f.number==1 then first=f elseif f and f.number==2 then second=f end
            end)
            local what=string.format("%.1f m/s, %d degrees, second stick %.1f",speed,angle,again)
            check(first and math.abs((first.spin_degrees or 0)-angle)<3 and second and second.hop=="quick"
                and (speed~=4 or second.hop_early>0),what.." two hops from one landing")
            check(roll and math.abs(roll)<.25 and rise>3.2 and rise<3.6,what.." the skid leaves little roll and a full pop")
            check(math.abs((second.spin_degrees or 0)-(again==0 and 0 or -100))<3,what.." the next spin follows the stick")
            if speed==7 and again==0 then
                check(st.stop and st.stop:match("^measured tilt"),what.." still falls landing sideways at speed")
            else
                check(not st.stop and tilt(st.b)<5 and st.max_tilt<(math.abs(angle)==83 and 45 or 6),what.." rides away")
            end
        end
    end)
    case(function() -- Carrying a skid through another hop shouldn't kick the rider sideways at jogging pace.
        for _,side in {-1,1} do
            for _,pedal in {73,76} do
                local pop=22+pedal+16
                local last,speed,slide=nil,0,0
                local st=ride(flat,World.place(World.terrain.flat(),{speed=0}),pop+207,function(i,b)
                    local k=i-pop
                    if k==-1 then speed=along(b) end
                    return {a=i>=22 and i<22+pedal,left_x=k>=0 and k<17 and side or 0,
                        r3=k>=0 and k<6 or k>=45 and k<52}
                end,function(i,b,out)
                    if out.air_tricks then last=out.air_tricks.last_flight end
                    if i>=pop+46 then
                        local left=M.turn(M.normalized(b.orientation),{1,0,0})
                        slide+=h*math.abs(M.dot(b.linear_velocity,left))
                    end
                end)
                check(speed>2.8 and speed<3.1 and last and last.number==2 and last.hop_early>0,
                    "buffer R3 while sliding at a jog")
                check(not st.stop and st.max_tilt<32 and tilt(st.b)<5 and slide<3.5,
                    string.format("easy roll-out %.1f deg, %.1f m, %.1f deg",st.max_tilt,slide,tilt(st.b)))
            end
        end
    end)
    case(function() -- Roll from a curved barspin flick into a one-hander without centering.
        local road=profile(function(z) return z>=4.8 and -1 or 0 end,function() return 0 end)
        for _,side in ipairs({-1,1}) do
            local flight
            local st=ride(road,World.place(World.terrain.flat(),{speed=4}),145,function(i,b)
                local k=i-55
                local held=k>=3 and k<39
                return {r3=k>=0 and k<6,a=i<45 and along(b)<4,lb=held and side<0,rb=held and side>0,
                    right_x=held and side*.9 or 0,right_y=held and (k==3 and -.37 or k<30 and -.44 or 0) or 0}
            end,function(i,b,out)
                if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
            end)
            local hand=side<0 and "Left" or "Right"
            check(not st.stop and st.landed and flight and #flight.tricks==2 and flight.busy==0 and flight.too_late==0,
                "both tricks fit over the drop")
            check(flight.tricks[1].name=="Barspin "..hand and flight.tricks[1].outcome=="caught"
                and flight.tricks[2].name=="One Hander "..hand and flight.tricks[2].outcome=="done",
                "rolling sideways after the catch selects the matching hand")
        end
    end)
    case(function() -- Bring the hand out after an early barspin on a flat hop.
        for _,side in ipairs({-1,1}) do
            -- The fourth value is the first frame of the one-hander.
            -- The last valid flick waits five steps including both grips.
            for _,row in ipairs({{2,24,19,27},{3,24,18,27},{4,24,17,27},{5,24,17,27},{6,24,19},
                {3,23,18,27},{4,23,17,27},{5,23,17,27},{5,22,17,27},{5,21,17,27},{5,20,17},
                {4,21,17,26},{4,20,17,26},{4,19,17}}) do
                local start,at=row[1],row[2]
                local prior,turn,peak,ticks=0,0,0,0
                local flight,full=nil,0
                local around,caught,first
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),130,function(i,b)
                    local k=i-55
                    local held=k>=start and k<35
                    return {r3=k>=0 and k<start,a=i<45 and along(b)<4,lb=held and side<0,rb=held and side>0,
                        right_x=held and side*.9 or 0,right_y=held and (k==start and -.37 or k<at and -.44 or 0) or 0}
                end,function(i,b,out)
                    local pose=out.presentation_pose
                    local angle=pose and pose.barspin or 0
                    local step=(angle-prior+math.pi)%(math.pi*2)-math.pi
                    if math.abs(step)>.0001 then ticks+=1 end
                    prior,turn,peak=angle,turn+step,math.max(peak,math.abs(step))
                    if pose and i>=55 then
                        local k=i-55
                        if math.abs(angle)>.0001 then around=k+1 end
                        if (pose.barspin_release or 0)>0 then caught=k+1 end
                        if (pose.release_left_hand or 0)~=(pose.release_right_hand or 0) then first=first or k end
                    end
                    if pose and (pose.barspin_release or 0)==0 and
                        (side<0 and pose.release_left_hand==1 or side>0 and pose.release_right_hand==1) then full+=1 end
                    if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                end)
                check(st.landed and not st.stop and flight and flight.tricks[1] and flight.tricks[1].outcome=="caught",
                    "the barspin finishes")
                check(math.abs(math.deg(turn)-side*360)<.01 and math.deg(peak)<32 and
                    ticks==row[3],"full turn at the selected speed")
                check(first==row[4] and around and caught and caught>=around+2 and (not first or first==caught+1),
                    "both hands finish the catch before a one-hander: "..start.." "..at.." "..tostring(first))
                if row[4] then
                    check(#flight.tricks==2 and flight.tricks[2].name==(side<0 and "One Hander Left" or "One Hander Right")
                        and flight.tricks[2].outcome=="done" and full>=8 and flight.busy==0 and flight.too_late==0,
                        "the hand reaches full extension and comes back on the same hop")
                else
                    check(#flight.tricks==1 and full==0 and flight.busy==1,"a flick outside the window stays busy")
                end
            end
        end
    end)
    case(function() -- Keep the timing of a quick one-hander into a barspin with bumper settling on.
        for _,side in ipairs({-1,1}) do
            for start=2,5 do
                for _,second_at in ipairs({19,21}) do
                    local flight,free,turning=nil,false,false
                    local st=ride(flat,World.place(World.terrain.flat(),{speed=0}),95,function(i,b)
                        local k=i-25
                        local first=k>=start and k<start+6
                        local second=k>=second_at and k<second_at+8
                        return {r3=k>=0 and k<start,lb=side<0 and first or side>0 and second,
                            rb=side>0 and first or side<0 and second,right_x=first and side or 0,right_y=second and -1 or 0}
                    end,function(i,b,out)
                        local pose=out.presentation_pose
                        if pose then
                            free=free or pose.release_left_hand==1 or pose.release_right_hand==1
                            turning=turning or math.abs(pose.barspin or 0)>2
                        end
                        if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                    end)
                    check(not st.stop and st.landed and flight and free and turning and #flight.tricks==2 and flight.busy==0,
                        "a fully extended hand returns before the bars turn")
                    check(flight.tricks[1].name==(side<0 and "One Hander Left" or "One Hander Right")
                        and flight.tricks[1].outcome=="done" and flight.tricks[2].name==(side<0 and "Barspin Right" or "Barspin Left")
                        and flight.tricks[2].outcome=="caught","both tricks finish on the same hop")
                end
            end
        end
    end)
    case(function() -- A noisy pump or a carve straightened at takeoff is still a held input.
        for _,side in ipairs({-1,1}) do
            for _,kind in ipairs({"pump","carve","fresh","reverse","drift"}) do
                local flight,peak=nil,0
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),195,function(i,b)
                    local k=i-120
                    local x=kind=="carve" and k<0 and .35 or 0
                    local y=kind=="carve" and .94 or k==0 and .84 or .85
                    if kind=="fresh" then y=k<0 and 0 or k%2==0 and .86 or .83 end
                    if kind=="reverse" and k<0 then y=-1 end
                    if kind=="drift" then x,y=k>=0 and k<25 and .10 or 0,.841 end
                    return {r3=k>=0 and k<5,left_x=k>=-40 and x or 0,left_y=k>=-40 and k<25 and side*y or 0,
                        a=i<100 and along(b)<4}
                end,function(i,b,out)
                    peak=math.max(peak,math.abs(out.presentation_pose and out.presentation_pose.trick_pitch or 0))
                    if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                end)
                local full=kind=="fresh" or kind=="reverse"
                local name=full and (side==1 and "Frontflip" or "Backflip") or nil
                check(not st.stop and st.landed and flight and flight.flip==name,"vertical gesture: "..kind)
                check(full and peak>math.rad(350) or not full and peak<=math.rad(11),"no accidental pitch turn: "..kind)
            end
        end
    end)
    case(function() -- The second bumper belongs to the same hard flick, either order.
        for _,side in ipairs({-1,1}) do
            for _,gap in ipairs({1,2}) do
                for _,back in ipairs({false,true}) do
                    local flight
                    local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),195,function(i,b)
                        local k=i-120
                        local first=k>=6 and k<20
                        local second=first and k>=6+gap
                        return {r3=k>=0 and k<4,lb=side<0 and first or second,rb=side>0 and first or second,
                            a=i<100 and along(b)<4,right_x=first and not back and side or 0,right_y=first and back and -1 or 0}
                    end,function(i,b,out)
                        if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                    end)
                    local name=back and "Suicide" or side<0 and "Invert Left" or "Invert"
                    check(not st.stop and st.landed and flight and #flight.tricks==1 and flight.busy==0,
                        "a staggered chord makes a single selection")
                    check(flight.tricks[1].name==name and flight.tricks[1].outcome=="done","both bumpers reach "..name)
                end
            end
        end
    end)
    case(function() -- Easing a barspin part way back needs a new push to start a landing manual.
        for _,side in ipairs({-1,1}) do
            for _,mode in ipairs({"assist","free","rest","jitter"}) do
                local flight,lift,held=nil,0,0
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),234,function(i,b)
                    local k=i-120
                    local bar=k>=7 and k<14
                    local y=mode=="rest" and -.4 or mode=="jitter" and (k%2==0 and -.53 or -.54)
                        or k>=24 and side*.5622 or -.40
                    return {r3=k>=0 and k<4,a=i<100 and along(b)<4,lb=bar,right_y=bar and -1 or k>=14 and y or 0}
                end,function(i,b,out,w)
                    if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                    if i>165 and w.model and (w.model.nose_manual_active or w.model.manual_active) then
                        lift=math.max(lift,tilt(b))
                        held+=1
                    end
                end,mode=="free")
                local active=mode=="free" or mode=="assist"
                check(not st.stop and st.landed and flight and #flight.tricks==1 and flight.tricks[1].outcome=="caught",
                    "barspin caught before the manual")
                check(active and held>45 and lift>20 or not active and held==0,
                    string.format("manual after easing: %s %d steps %.1f degrees",mode,held,lift))
            end
        end
    end)
    case(function() -- On a slope the free-balance display measures lift from the road.
        for _,side in ipairs({-1,1}) do
            for _,grade in ipairs({-.08,.08}) do
                local b=World.place(World.terrain.flat(),{speed=4})
                local a=-math.atan(grade)
                b.orientation={math.sin(a/2),0,0,math.cos(a/2)}
                b.linear_velocity=M.mul(M.turn(b.orientation,{0,0,1}),4)
                b.center_of_mass[2]/=math.cos(a)
                local start,rising,high=nil,false,0
                local st=ride(profile(function(z) return grade*z end,function() return grade end),b,144,function(i,b)
                    return {right_y=i>=55 and side*.5622 or 0,a=i<50 and along(b)<4}
                end,function(i,b,out)
                    if out.balance_notice then
                        local angle=tonumber(string.match(out.balance_notice,"(%d+) deg"))
                        start=start or angle
                        rising=rising or string.find(out.balance_notice,"rising",1,true)~=nil
                        high=math.max(high,angle)
                    end
                end,true)
                check(not st.stop and start and start<=1,"the road itself adds no lift")
                check(rising and high>=23 and high<=39,"the lifted wheel has a direction and a height")
            end
        end
    end)
    case(function() -- The same stick can need opposite corrections on a climb, a descent and a turn.
        for _,dir in {-1,1} do
            for _,grade in {-.08,.08,0} do
                local b=World.place(World.terrain.flat(),{speed=4})
                local a=-math.atan(grade)
                b.orientation={math.sin(a/2),0,0,math.cos(a/2)}
                b.linear_velocity=M.mul(M.turn(b.orientation,{0,0,1}),4)
                b.center_of_mass[2]/=math.cos(a)
                local early,held,released=false,nil,false
                local st=ride(profile(function(z) return grade*z end,function() return grade end),b,270,function(i,b)
                    return {right_y=i>=55 and i<203 and dir*.5622 or 0,a=i<50 and along(b)<4,
                        left_x=grade==0 and i>=100 and i<203 and dir or 0}
                end,function(i,b,out)
                    local line=out.balance_notice or ""
                    local cue=line:match("ease off") or line:match("pull back") or line:match("push forward")
                    if i<105 and cue then early=true end
                    if i==199 then held=cue end
                    if i>=203 and cue then released=true end
                end,true)
                local rising=grade>0 and dir<0 or grade<=0 and dir>0
                check(not early and held==(rising and "ease off" or dir>0 and "push forward" or "pull back"),
                    "wait for a drift and correct it on the wheel in use")
                check(not st.stop and not released,"no prompt to lift when letting the wheel down")
            end
        end
    end)
    case(function() -- A change of wheels or a fall ends the previous balance cue.
        for _,dir in {-1,1} do
            local first,next_lift,second
            local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),310,function(i,b)
                local stick=i<140 and dir or -dir
                return {a=i<50 and along(b)<4,right_y=i>=55 and i<265 and stick*.55 or 0}
            end,function(i,b,out)
                local line=out.balance_notice or ""
                if i==139 then first=line end
                if i==180 then next_lift=line end
                if i==245 then second=line end
            end,true)
            check(not st.stop and first:find(dir>0 and "push forward" or "pull back") and next_lift:find("rising")
                and second:find(dir>0 and "pull back" or "push forward"),"the opposite lift gets its own prompt")
            local tipped,stale=false,false
            local fall=ride(flat,World.place(World.terrain.flat(),{speed=4}),260,function(i,b)
                return {a=i<50 and along(b)<4,right_y=i>=55 and dir*.65 or 0}
            end,function(i,b,out)
                local line=out.balance_notice or ""
                if line:find("tipping") then tipped=true end
                if tipped and line:find("steady") or out.stop_requested and out.balance_notice then stale=true end
            end,true)
            check(fall.stop and tipped and not stale,"warn past the rider's reach, then clear the display")
        end
    end)

    case(function() -- Move from a short spin to pitch, or hold a flip near the edge, with a barspin.
        for _,side in ipairs({-1,1}) do
            for _,flip in ipairs({false,true}) do
                local flight,peak=nil,0
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),145,function(i,b)
                    local k=i-55
                    local x,y=0,0
                    if k>=0 and k<32 then
                        if flip then x,y=k%2==0 and .240 or .235,.92
                        elseif k<10 then x=.60 else y=.65 end
                    end
                    local bar=k>=9 and k<18
                    return {left_x=side*x,left_y=side*y,r3=k>=0 and k<6,a=i<45 and along(b)<4,
                        lb=bar,right_y=bar and -.9 or 0}
                end,function(i,b,out)
                    local pitch=out.presentation_pose and out.presentation_pose.trick_pitch or 0
                    peak=math.max(peak,side*math.deg(pitch))
                    if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                end)
                check(not st.stop and st.landed and flight and flight.tricks[1] and flight.tricks[1].outcome=="caught",
                    "the barspin still lands")
                local turn=-side*st.turn_land
                local name=flip and (side>0 and "Frontflip" or "Backflip") or nil
                check(flight.flip==name and (flip and peak>350 and math.abs(turn)<.3
                    or not flip and peak>4 and peak<7 and turn>8 and turn<13),
                    "pitch follows the short turn without requiring a centered frame, and a noisy flip stays straight")
            end
        end
    end)
    case(function() -- Keep a near-vertical flip separate from a sideways push, even from rest.
        for _,speed in ipairs({0,6}) do
            for _,side in ipairs({-1,1}) do
                for _,kind in ipairs({"edge","sweep","dip","later"}) do
                    local flight,turning=nil,false
                    local st=ride(flat,World.place(World.terrain.flat(),{speed=speed}),155,function(i,b)
                        local k=i-55
                        local x,y=0,0
                        if k>=0 and k<36 then
                            if kind=="sweep" then
                                if k==0 or k==5 then y=1 else x,y=.6,.8 end
                            elseif kind=="dip" then y=(k==0 or k==6) and 1 or .78
                            elseif kind=="later" and k>=7 then x=.7
                            else x,y=.235,.92 end
                        end
                        return {a=i<50 and along(b)<speed,r3=k>=0 and k<6,left_x=side*x,left_y=side*y}
                    end,function(i,b,out,w)
                        if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                        if w.model and w.model.air_turn_active then turning=true end
                    end)
                    local name=(kind=="edge" or kind=="later") and (side>0 and "Frontflip" or "Backflip") or nil
                    check(not st.stop and st.landed and flight and flight.flip==name,"only a continuous vertical push flips: "..kind)
                    local spin=kind=="sweep" or kind=="later"
                    local angle=-side*st.turn_land
                    check(turning==spin and (spin and angle>60 and angle<71 or not spin and math.abs(angle)<.3),
                        "the rider can still choose a spin after starting a flip: "..kind)
                end
            end
        end
    end)
    case(function() -- Small turns and the landing readout, with and without a forward or backward lean.
        for _,side in ipairs({-1,1}) do
            for _,pitch in ipairs({0,.45,.70,.90}) do
                for _,x in ipairs(pitch>.45 and {.40} or {.26,.30,.36,.40}) do
                    local flight,notice
                    local st=ride(flat,World.place(World.terrain.flat(),{speed=6}),170,function(i,b)
                        local k=i-80
                        local held=k>=0 and k<41
                        return {a=i<65 and along(b)<6,r3=k>=0 and k<7,
                            left_x=held and side*x or 0,left_y=held and side*pitch or 0}
                    end,function(i,b,out)
                        if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                        if out.spin_notice then notice=out.spin_notice end
                    end)
                    local angle=-side*(st.turn_land or 0)
                    check(not st.stop and st.landed and flight and not flight.flip and
                        (x==.26 and math.abs(angle)<.1 or x==.30 and angle>2 and angle<4 or
                        x==.36 and angle>9 and angle<14 or x==.40 and angle>14 and angle<21),
                        "adding pitch keeps light turns proportional: "..x.." "..pitch.." "..angle)
                    if x<.36 then
                        check(not notice and not flight.spin_degrees,"a tiny correction stays off the HUD")
                    else
                        check(notice and string.find(notice,side>0 and "right" or "left")
                            and math.abs(flight.spin_degrees-side*angle)<.2,"report the measured light turn and direction")
                    end
                end
            end
        end
    end)
    case(function() -- A fast partial spin lands in a backwards slide. Ease back into grip.
        for _,side in {-1,1} do
            for _,brake in {false,true} do
                local st=ride(flat,World.place(World.terrain.flat(),{speed=8}),340,function(i,b)
                    local k=i-80
                    return {a=i<65 and along(b)<8,r3=k>=0 and k<7,left_x=k>=0 and k<41 and side*.9 or 0,
                        b=brake and k>=80 and k<105}
                end)
                check(st.landed and math.abs(st.turn_land+side*151)<2,"touch down at the requested angle")
                check(not st.stop and st.max_tilt<48 and tilt(st.b)<3 and (brake or along(st.b)<-2),
                    "ride out a fakie skid or brake partway through it")
            end
        end
    end)
    case(function() -- On a fast fakie landing, let the leading tyre slide before the bars turn across the road.
        for _,side in ipairs({-1,1}) do
            for _,row in ipairs({{.82,126,0,2},{.83,129,0,2.5},{.83,129,-.2,2},
                {.90,151,-.4,4},{.94,162,0,6.5},{.97,171,0,6},{.90,151,.4,4}}) do
                local st=ride(flat,World.place(World.terrain.flat(),{speed=12}),340,function(i,b)
                    local k=i-80
                    local x=k>=0 and k<41 and row[1] or k>=48 and k<78 and row[3] or 0
                    return {a=i<65 and along(b)<12,r3=k>=0 and k<7,left_x=side*x}
                end)
                check(st.landed and math.abs(st.turn_land+side*row[2])<2,"retain the partial spin through first contact")
                check(not st.stop and st.max_tilt<50 and tilt(st.b)<3 and along(st.b)<-row[4],
                    "keep rolling backward through the skid, with or without a steering correction")
            end
        end
    end)
    case(function() -- Landing nearly sideways takes longer to shed speed than landing backwards.
        for _,side in ipairs({-1,1}) do
            for _,x in ipairs({.75,.80,.825}) do
                local st=ride(flat,World.place(World.terrain.flat(),{speed=12}),425,function(i,b)
                    local k=i-80
                    return {a=i<65 and along(b)<12,r3=k>=0 and k<7,left_x=k>=0 and k<41 and side*x or 0}
                end)
                check(st.landed and -side*st.turn_land>103 and -side*st.turn_land<129 and
                    not st.stop and st.max_tilt<50 and tilt(st.b)<1,
                    "both tyres can keep sliding until the speed comes down")
            end
        end
    end)
    case(function() -- A short backflip onto a rise clears the drawn front tyre.
        -- The physics wheel was still 15 cm up when the last 31 degrees
        -- of rotation put the drawn tyre 23 mm through the landing.
        local function height(z) return .41*math.clamp((z-6.58)/.6,0,1) end
        local ground=profile(height,function(z) return z>=6.58 and z<7.18 and .41/.6 or 0 end)
        local gap,step,prior,peak,flight=math.huge,0,0,0,nil
        local st=ride(ground,World.place(World.terrain.flat(),{speed=3.89}),172,function(i,b)
            local k=i-87
            local foot=k>=8 and k<20
            return {a=i<22 and along(b)<3.89,r3=k>=0 and k<6,left_y=k>=0 and k<30 and -1 or 0,
                right_x=foot and 1 or 0,rt=foot and 1 or 0}
        end,function(i,b,out,w)
            local a=out.presentation_pose
            local p=a and a.trick_pitch or 0
            step=math.max(step,math.abs((p-prior+math.pi)%(2*math.pi)-math.pi))
            peak=math.max(peak,-p)
            prior=p
            if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
            if p==0 then return end
            -- The wheel spins about its own origin. Sample its rim from
            -- the same measured epoch and visual matrices the rider sees.
            local m=assert(Visual.from_sample(w.samples[w.serial],a))[4]
            for j=0,127 do
                local t=2*math.pi*j/128
                local y,z=R*math.cos(t),R*math.sin(t)
                gap=math.min(gap,m[14]+y*m[6]+z*m[10]-height(m[15]+y*m[7]+z*m[11]))
            end
        end,true)
        check(not st.stop and st.landed and flight and flight.flip=="Backflip" and peak>math.rad(350)
            and step<math.rad(21) and gap>0,string.format("short backflip %.1f mm front tyre clearance, %.1f degrees per tick: %s",
                1000*gap,math.deg(step),tostring(st.stop)))
    end)
    case(function() -- Both flips, with a barspin, gentle pitch and refusals.
        for _,row in ipairs({{1,0,0,true},{-1,0,4,true},{1,6,7.5,true},{-1,10,4,true},
            {.65,5,4,false},{1,-35,4,false},{1,20,4,false},{1,0,4,false,.6}}) do
            local pitch,offset,speed,full=row[1],row[2],row[3],row[4]
            local peak,step,prior,wrong=0,0,0,false
            local notice,flight
            local st=ride(flat,World.place(World.terrain.flat(),{speed=speed}),245,function(i,b)
                local k=i-120
                local held=k>=offset and k<offset+50
                local bar=k>=10 and k<20
                return {r3=k>=0 and k<6,left_y=held and pitch or 0,left_x=held and row[5] or 0,
                    a=i<100 and along(b)<speed,lb=bar,right_y=bar and -.7 or 0}
            end,function(i,b,out,w,state)
                local angle=out.presentation_pose and out.presentation_pose.trick_pitch or 0
                peak=math.max(peak,math.abs(angle))
                step=math.max(step,math.abs((angle-prior+math.pi)%(math.pi*2)-math.pi))
                wrong=wrong or angle*pitch<0 or state.landed~=nil and angle~=0
                prior=angle
                if out.spin_notice then notice=out.spin_notice end
                if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
            end)
            check(not st.stop and st.landed and not wrong and step<math.rad(21),"continuous pitch, grounded pose cleared")
            local name=full and (pitch==1 and "Frontflip" or "Backflip") or nil
            check(flight and flight.flip==name and (not name or notice==name),"only a complete flip earns the landing notice")
            check(full and peak>math.rad(350) or not full and peak<=math.rad(11),
                "a strong fresh vertical push with airtime turns the full bike")
            check(flight.tricks[1] and flight.tricks[1].outcome=="caught","a barspin can finish on the same hop")
            if pitch==.65 then check(peak>math.rad(3),"a light push can adjust pitch") end
        end
    end)
    case(function() -- Switch feet or leave a crankflip while the first trigger is easing off.
        for _,side in ipairs({-1,1}) do
            for _,row in ipairs({{false,3,20,.08},{true,2,20,.08},{true,3,19,.04},{true,3,20,.08},{true,4,20,.08},
                {true,3,20,.08,10,.70},{true,3,20,.08,12,.70},{true,3,20,.08,12,.82}}) do
                local crank,start,at,rest=unpack(row)
                local speed,yaw=row[5] or 4,row[6] or 0
                local flight
                local st=ride(flat,World.place(World.terrain.flat(),{speed=speed}),135,function(i,b)
                    local k=i-55
                    local first=k>=start and k<(crank and 8 or 6)
                    local second=k>=at and k<at+7
                    local old=k<start and 0 or first and 1 or k<at-4 and .65 or k<at-2 and .33 or k<=at and rest or 0
                    local other=(crank and k>=start and k<at+7 or second) and 1 or 0
                    return {r3=k>=0 and k<start,a=i<45 and along(b)<speed,left_x=k>=0 and k<=39 and side*yaw or 0,
                        lt=side<0 and old or other,rt=side>0 and old or other,
                        right_y=crank and first and -.88 or 0,right_x=first and not crank and side*.88 or second and -side*.88 or 0}
                end,function(i,b,out)
                    if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
                end)
                check(st.landed and not st.stop and flight and #flight.tricks==2 and flight.busy==0 and flight.too_late==0,
                    "both gestures fit before landing")
                check(flight.tricks[1].name==(crank and "Crankflip" or side<0 and "One Footer Left" or "One Footer Right")
                    and flight.tricks[1].outcome==(crank and "caught" or "done")
                    and flight.tricks[2].name==(side<0 and "One Footer Right" or "One Footer Left")
                    and flight.tricks[2].outcome=="done","the second gesture finishes on the intended foot")
            end
        end
    end)
    case(function() -- Release the first pose by easing to 40%, then flick without fully centering.
        for _,foot in ipairs({false,true}) do
            local flight
            local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),205,function(i,b)
                local k=i-120
                local first=k>=3 and k<9
                local second=k>=19 and k<26
                return {r3=k>=0 and k<3,a=i<100 and along(b)<4,lb=first,rb=second and not foot,
                    right_x=first and -.8 or second and .72 or k>=9 and k<19 and -.4 or 0,rt=second and foot and 1 or 0}
            end,function(i,b,out)
                if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
            end)
            check(not st.stop and st.landed and flight and #flight.tricks==2 and flight.busy==0,"both soft gestures finish")
            check(flight.tricks[1].name=="One Hander Left" and flight.tricks[1].outcome=="done"
                and flight.tricks[2].name==(foot and "One Footer Right" or "One Hander Right")
                and flight.tricks[2].outcome=="done","both gestures stay in order")
        end
    end)
    case(function() -- Turning into a free nose manual must leave the rider room to lower the rear.
        for _,dir in {-1,1} do
            for _,smooth in {false,true} do
                local steering,held,after=0,0,0
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),250,function(i,b)
                    if i<95 then return {a=along(b)<4} end
                    local k=i-100
                    local aim=k>=0 and k<30 and dir or k>=30 and k<60 and -dir or 0
                    steering=smooth and steering+math.clamp(aim-steering,-1/6,1/6) or aim
                    local amount=smooth and math.min(.5622,(k+1)*.08) or .5622
                    return {left_x=steering,right_y=k>=0 and k<95 and amount or 0}
                end,function(i,b,out,w)
                    if i>=145 and i<195 and w.model.nose_manual_active and tilt(b)>25 then held+=1 end
                    if i>230 and w.model.balance_support_mask==3 and tilt(b)<3 then after+=1 end
                end,true)
                check(not st.stop and held>=45 and st.max_tilt<43 and after>=15,
                    string.format("free nose carve %.0f ramp %s peak %.1f held %d settled %d",dir,tostring(smooth),st.max_tilt,held,after))
            end
        end
    end)
    case(function() -- A front tyre dropping off a step should not add the whole lift again.
        for _,row in {{4,.02,-.1},{4,.05,-.1},{4,.11,-.1},{8,.11,.35}} do
            local speed,drop,offset=table.unpack(row)
            local edge=math.huge
            local road=profile(function(z) return z<edge and 0 or -drop end,function() return 0 end)
            local held,settled=0,0
            local st=ride(road,World.place(World.terrain.flat(),{speed=speed}),250,function(i,b)
                local k=i-100
                if k==-8 then edge=b.center_of_mass[3]+NOSE-R+along(b)*h*8+offset end
                return {a=i<90 and along(b)<speed,left_x=k>=0 and k<30 and 1 or k>=30 and k<60 and -1 or 0,
                    right_y=k>=0 and k<95 and .5622 or 0}
            end,function(i,b,out,w)
                if i>=100 and i<195 and w.model.nose_manual_active then held+=1 end
                if i>=220 and w.model.balance_support_mask==3 and tilt(b)<6 then settled+=1 end
            end,true)
            check(not st.stop and st.max_tilt<43 and settled>=12,"both tyres down after a free nose carve off "..drop)
            check(speed==4 and held>=75 and st.max_tilt>24 or speed==8 and held<10,
                "hold on a level landing, skip the throw on a sideways touchdown")
        end
    end)
    case(function() -- A step can interrupt either lift. Keep one throw per stick hold across the gap.
        for _,side in {-1,1} do
            for _,again in {false,true} do
                local nose=side==1
                local edge=math.huge
                local road=profile(function(z) return z<edge and 0 or (nose and -.09 or -.05) end,function() return 0 end)
                local first,air,repeated,second=false,false,false,0
                local st=ride(road,World.place(World.terrain.flat(),{speed=4}),260,function(i,b)
                    local k=i-100
                    if nose and k==-10 then edge=b.center_of_mass[3]+NOSE-R+along(b)*h*22 end
                    if not nose and k==-8 then edge=b.center_of_mass[3]+Geometry.rear_axle[3]-Geometry.com[3]+along(b)*h*8+.4 end
                    local held=k>=0 and k<125 and (not again or k<35 or k>=55)
                    return {a=i<90 and along(b)<4,right_y=held and side*.5622 or 0}
                end,function(i,b,out,w)
                    local k=i-100
                    if k<0 then return end
                    local m=w.model
                    if not air and -side*m.manual_couple>500 then first=true end
                    if first and m.balance_support_mask==0 then air=true end
                    if air and (m.nose_manual_active or m.manual_active) then
                        if k<55 then repeated=true else second=math.max(second,tilt(b)) end
                    end
                end,true)
                check(not st.stop and first and air and not repeated,"one throw before the gap and none just after")
                check(again and second>24 or not again and second==0,"release and press again for another lift")
            end
        end
    end)
    case(function() -- A deliberate hop can link two manuals even if one tyre arrives first.
        for _,dir in {-1,1} do
            for _,release in {false,true} do
                local popped,first,held,peak=false,nil,0,0
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),285,function(i,b)
                    local k=i-120
                    local stick=i>=55 and k<115 and (not release or k<0 or k>22)
                    return {a=i<50 and along(b)<4,r3=k>=0 and k<6,right_y=stick and dir*.5622 or 0}
                end,function(i,b,out,w)
                    local m=w.model
                    if m.hop_applied then popped=true end
                    if i>145 and m.balance_support_mask>0 then
                        first=first or m.balance_support_mask
                        peak=math.max(peak,tilt(b))
                        if m.manual_active or m.nose_manual_active then held+=1 end
                    end
                end,true)
                check(not st.stop and popped and first==(dir==1 and 1 or 2),"R3 lands on the requested wheel")
                check(held>=60 and peak>20 and peak<37 and tilt(st.b)<2,"ride out in free balance, then lower the wheel")
            end
        end
    end)
    case(function() -- A deliberate hop after a low manual has ended can lift again without centring.
        for _,dir in {-1,1} do
            local before,down,popped,held,peak=0,nil,false,0,0
            local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),410,function(i,b)
                local k=i-245
                local amount=k<5 and .534 or .5622
                return {a=i<50 and along(b)<4,r3=k>=0 and k<6,right_y=i>=55 and k<115 and dir*amount or 0}
            end,function(i,b,out,w)
                local m=w.model
                if i<245 then before=math.max(before,tilt(b)) end
                if i==244 then down=m.balance_support_mask==3 and tilt(b)<1 end
                if m.hop_applied then popped=true end
                if i>270 and m.balance_support_mask>0 then
                    if m.manual_active or m.nose_manual_active then held+=1 end
                    peak=math.max(peak,tilt(b))
                end
            end,true)
            check(before>25 and down and popped and st.landed and not st.stop,"drop the wheel, then hop")
            check(held>=60 and peak>22 and peak<36 and tilt(st.b)<2,"one new lift after landing with the stick still held")
        end
    end)

    case(function() -- A light touch as the tyres land has not used the lift yet.
        for _,dir in {-1,1} do
            for _,press in {false,true} do
                local first,pair,early,held,peak=nil,nil,false,0,0
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),300,function(i,b)
                    local k=i-120
                    local amount=k<10 and .5622 or press and pair and math.min(.5622,.48+(i-pair)*.022) or .48
                    return {a=i<50 and along(b)<4,r3=k>=0 and k<6,right_y=i>=55 and k<128 and dir*amount or 0}
                end,function(i,b,out,w)
                    local m=w.model
                    if i<=145 or m.balance_support_mask==0 then return end
                    first=first or m.balance_support_mask
                    if m.balance_support_mask==3 then pair=pair or i end
                    if not pair then return end
                    if (not press or i<pair+3) and -dir*m.manual_couple>500 then early=true end
                    if m.manual_active or m.nose_manual_active then held+=1 end
                    peak=math.max(peak,tilt(b))
                end,true)
                check(not st.stop and st.landed and first==(dir==1 and 1 or 2) and pair and not early,"wait for lift pressure")
                check(tilt(st.b)<2 and (press and held>=65 and peak>24 and peak<37 or not press and held==0 and peak<8),
                    "ease through the lift point after both wheels settle, or stay down")
            end
        end
    end)

    case(function() -- A nose manual on a bank rides through or comes down cleanly after a lost contact.
        for _,road in {{-20,8,true},{20,8,true},{-15,5,false},{22,3,false},
            {-5,3,false,-1},{5,5,false,-1},{10,3,false,-1},{-10,5,false,-1},
            {-22,10.5,false,-1},{22,10.5,false,-1},{-20,10.5,false,1},{20,10.5,false,1},
            {-25,9,false,-1,true},{25,9,false,-1,true}} do
            local angle,speed,interrupted=math.rad(road[1]),road[2],road[3]
            local dir=math.sign(angle)
            local n=vector.create(-math.sin(angle),math.cos(angle),0)
            local function bank(from,to)
                local a,b=vector.dot(from,n),vector.dot(to,n)
                if a<0 or b>0 or a<=b then return clear() end
                local f=a/(a-b)
                return {status="hit",fraction=f,position=from+(to-from)*f,normal=n,
                    surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
            end
            for _,release in ipairs(interrupted and {false,true} or {false}) do
                local b=World.place(World.terrain.flat(),{speed=speed})
                b.orientation=roll_of(angle)
                b.center_of_mass[2]/=math.cos(angle)
                local held,missed,again,settled=0,false,false,0
                local turn=dir*(road[4] or (release and 1 or 0))
                local normal={n.x,n.y,n.z}
                local first,second=0,0
                local st=ride(bank,b,225,function(i,b)
                    local k=i-35
                    return {a=i<30 and along(b)<speed,right_y=k>=0 and k<(release and 30 or 120) and .5622 or 0,
                        left_x=k>=0 and k<30 and turn or k>=30 and k<60 and -turn or 0}
                end,function(i,b,out,w)
                    local m=w.model
                    if i-35==27 then first=M.dot(b.angular_velocity,normal)*dir end
                    if i-35==58 then second=M.dot(b.angular_velocity,normal)*dir end
                    if m.nose_manual_active and m.balance_support_mask==1 then held+=1 end
                    if held>0 and m.balance_support_mask==0 then missed=true end
                    if missed and m.manual_couple< -500 then again=true end
                    if i>205 and not m.nose_manual_active and m.balance_support_mask==3 then settled+=1 end
                end,true)
                if road[4]==-1 and not road[5] then check(first>.1 and second<-.1,"the front follows both turns on a bank") end
                if road[5] then check(held>15 and not again,"a very steep bank can end the lift without throwing the rider")
                elseif interrupted then check(missed and not again,"a lost contact cannot give a second throw")
                else check(held>=110 and not missed,"balance through the hold on a bank") end
                check(not st.stop and st.max_tilt<40 and settled==20,"keep the front steering and settle on both wheels")
            end
        end
    end)

    case(function() -- The upright spring must not fight a reversal on one wheel.
        for _,side in {-1,1} do
            for _,dir in {-1,1} do
                local into,away,held,settled=0,0,0,0
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),325,function(i,b)
                    if i<95 then return {a=along(b)<4} end
                    local k=i-100
                    return {left_x=k>=0 and k<30 and dir or k>=30 and k<60 and -dir or 0,
                        right_y=k>=0 and k<135 and side*.58 or 0}
                end,function(i,b,out,w)
                    if i==127 then into=-dir*b.angular_velocity[2] end
                    if i==158 then away=dir*b.angular_velocity[2] end
                    if i>=145 and i<235 and tilt(b)>22 and
                        (side==1 and w.model.nose_manual_active or side==-1 and w.model.manual_active) then held+=1 end
                    if i>=305 and w.model.balance_support_mask==3 and tilt(b)<3 then settled+=1 end
                end,true)
                check(into>.2 and away>.2,"the bike follows both turns")
                check(not st.stop and held>=85 and st.max_tilt<45 and settled>=15,"hold through a turn, then put the wheel down")
            end
        end
    end)

    case(function() -- Rear manual across a bank, straight and reversing the turn.
        for _,road in ipairs({{-15,7,true},{15,7,true},{-20,4,true},{20,8,true},{0,7,false},{15,7,false},{-20,7,false},{-22,10,true,1},{22,10,true,-1},
            {-22,10.5,true},{22,11.25,true}}) do
            local bank,speed,free=road[1],road[2],road[3]
            local angle=math.rad(bank)
            local normal={-math.sin(angle),math.cos(angle),0}
            local function slope(from,to)
                local a=from.x*normal[1]+from.y*normal[2]
                local b=to.x*normal[1]+to.y*normal[2]
                if a<0 or b>0 or a<=b then return clear() end
                local f=a/(a-b)
                return {status="hit",fraction=f,position=from+(to-from)*f,normal=vector.create(normal[1],normal[2],0),
                    surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
            end
            -- The uphill entry can briefly lose measured support before lifting.
            local start=road[4] and 11 or 10
            for _,side in ipairs(road[4] and {road[4]} or {0,-1,1}) do
                local b=World.place(World.terrain.flat(),{speed=speed})
                b.orientation=roll_of(angle)
                b.center_of_mass[2]/=math.cos(angle)
                local first,second,held,settled=0,0,0,false
                local st=ride(slope,b,225,function(i,b)
                    local k=i-35
                    return {a=i<30 and along(b)<speed,right_y=k>=0 and k<120 and -.5622 or 0,
                        left_x=k>=0 and k<30 and side or k>=30 and k<60 and -side or 0}
                end,function(i,b,out,w)
                    local k=i-35
                    if k==27 then first=M.dot(b.angular_velocity,normal) end
                    if k==58 then second=M.dot(b.angular_velocity,normal) end
                    if k>=start and k<120 and w.model.manual_active and w.model.balance_support_mask==2 then held+=1 end
                    if k==190 then settled=w.model.balance_support_mask==3 and not w.model.manual_active end
                end,free)
                check(held==120-start and settled and not st.stop and st.max_tilt<45,"one continuous manual on a bank releases onto both wheels")
                if side==0 then
                    check(math.abs(first)<.1 and math.abs(second)<.1,"bank alone does not turn the manual sharply downhill")
                else
                    check(first*side<-.1 and second*side>.1,"the rear turns both ways across a bank")
                end
            end
        end
    end)

    case(function() -- Braking while reversing the turn can send the rear sliding past the front.
        -- Brake before the reversal, then six ticks after it. Include
        -- a straight stop to check the normal braking distance.
        for _,row in {{-.95,10,18.5},{.95,10,18.5},{-.95,26,17},{0,26,15.5},{.95,26,17}} do
            local stick,delay,limit=row[1],row[2],row[3]
            local entry,dist,yaw=0,0,0
            local previous=nil
            local st=ride(flat,World.place(World.terrain.flat(),{speed=11}),290,function(i)
                local k=i-20
                return {left_x=k>=0 and k<20 and stick or k>=20 and k<40 and -stick or 0,b=k>=delay}
            end,function(i,b)
                if i==20+delay then entry=along(b) end
                if i>=20+delay then
                    if previous then dist+=M.length(M.sub(b.center_of_mass,previous)) end
                    previous=b.center_of_mass
                    yaw=math.max(yaw,math.abs(b.angular_velocity[2]))
                end
            end)
            check(entry>9.5 and not st.stop and st.max_tilt<25 and yaw<2,"the rear stays in line under braking")
            check(math.abs(along(st.b))<.1 and dist<limit,"B still stops the bike promptly")
        end
    end)

    case(function() -- Brake halfway through a turn, reverse the bars and then let go of the stick.
        for _,stick in {-.95,.95} do
            local entry,first,release,drift=0,0,0,0
            local turn=199
            local st=ride(flat,World.place(World.terrain.flat(),{speed=0}),410,function(i)
                local k=i-turn
                return {a=k< -12,left_x=k>=0 and k<20 and stick or k>=20 and k<40 and -stick or 0,b=k>=10}
            end,function(i,b)
                local k=i-turn
                local f=M.turn(M.normalized(b.orientation),{0,0,1})
                local heading=math.deg(math.atan2(f[1],f[3]))
                if k==0 then entry=along(b) end
                if k==20 then first=heading end
                if k==40 then release=heading end
                if k>40 then drift=math.max(drift,math.abs(heading-release)) end
            end)
            check(entry>6 and first*stick< -7 and (release-first)*stick>3,"the bike follows both turns")
            check(not st.stop and math.abs(along(st.b))<.1 and drift<12,"brake to rest without spinning out")
        end
    end)

    local function bank_road(height)
        return function(from,to)
            local a,b=from.y-height(from),to.y-height(to)
            if a<0 or b>0 or a<=b then return clear() end
            local f=a/(a-b)
            if math.abs(from.z-to.z)>.0001 then
                local lo,hi=0,1
                for _=1,18 do
                    local mid=(lo+hi)*.5
                    local point=from+(to-from)*mid
                    if point.y>height(point) then lo=mid else hi=mid end
                end
                f=(lo+hi)*.5
            end
            local point=from+(to-from)*f
            local _,x,z=height(point)
            return {status="hit",fraction=f,position=point,normal=vector.normalize(vector.create(-x,1,-z)),
                surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
        end
    end
    case(function() -- A long stop across a bank must not swing the bike downhill and send it backwards.
        for _,side in {-1,1} do
            local slope=math.tan(math.rad(23))*side
            local road=bank_road(function(p)
                local u=math.clamp((p.z-27)/12,0,1)
                local rise=slope*u*u*(3-2*u)
                return p.x*rise,rise,p.x*slope*u*(1-u)/2
            end)
            local start,release,drift,stopped=nil,0,0,false
            local st=ride(road,World.place(World.terrain.flat(),{speed=8}),627,function(i,b)
                if not start and b.center_of_mass[3]>40 then start=i end
                local k=i-(start or 10000)
                if k==225 then stopped=M.length(b.linear_velocity)<.10 end
                return {a=i<35 and along(b)<8,b=k>=10 and k<226,
                    left_x=k>=0 and k<20 and side*.95 or k>=20 and k<40 and -side*.95 or 0}
            end,function(i,b)
                if not start or i<start+40 then return end
                local f=M.turn(M.normalized(b.orientation),{0,0,1})
                local heading=math.deg(math.atan2(f[1],f[3]))
                if i==start+40 then release=heading end
                drift=math.max(drift,math.abs(heading-release))
            end)
            check(stopped and not st.stop and drift<21,"retain steering grip until the bike stops on a 23 degree bank")
            check(M.length(st.b.linear_velocity)<.15,"remain at rest on the bank after letting go of B")
        end
    end)

    case(function() -- Roll out a 180 backwards, cross a bank and reverse the turn.
        for _,side in ipairs({-1,1}) do
            local slope=math.tan(math.rad(22))*side
            local road=bank_road(function(p)
                local u=math.clamp((p.z-27)/12,0,1)
                local rise=slope*u*u*(3-2*u)
                return p.x*rise,rise,p.x*slope*u*(1-u)/2
            end)
            for _,steer in ipairs({side*.95,-side*.45}) do
                local start,first,second,lost,late=nil,0,0,0,0
                local st=ride(road,World.place(World.terrain.flat(),{speed=12}),475,function(i,b)
                    if not start and b.center_of_mass[3]>43 then start=i end
                    local k=i-(start or 10000)
                    return {a=i<35 and along(b)<12,r3=i>=43 and i<49,
                        left_x=i>=43 and i<86 and side or k>=0 and k<32 and steer or k>=32 and k<64 and -steer or 0}
                end,function(i,b,out,w)
                    if i>=110 and w.model.balance_support_mask~=3 then lost+=1 end
                    if not start then return end
                    local k=i-start
                    local lean=math.deg(math.asin(math.clamp(M.turn(M.normalized(b.orientation),{1,0,0})[2],-1,1)))
                    if k==28 then first=lean end
                    if k==60 then second=lean end
                    if k>=124 then late=math.max(late,math.abs(lean)) end
                end)
                check(not st.stop and st.landed and math.abs(st.turn_land+side*179)<2 and along(st.b)<-3,
                    "the 180 leads into a rolling fakie")
                check(start and first*steer>0 and second*steer<0 and late<3 and lost==0,
                    string.format("fakie lean %.1f then %.1f, %.1f after release, %d missed contacts",first,second,late,lost))
            end
        end
    end)

    case(function() -- The trailing front tyre must keep steering as the rider brakes in fakie.
        for _,side in ipairs({-1,1}) do
            local start,before,after,lost=nil,0,0,0
            local st=ride(flat,World.place(World.terrain.flat(),{speed=13}),465,function(i,b)
                if not start and b.center_of_mass[3]>40 then start=i end
                local k=i-(start or 10000)
                if k==26 then before=along(b) end
                if k==66 then after=along(b) end
                return {a=i<35 and along(b)<13,r3=i>=43 and i<49,b=k>=26 and k<=65,
                    left_x=i>=43 and i<86 and side or k>=0 and k<20 and side*.95 or k>=20 and k<40 and -side*.95 or 0}
            end,function(i,b,out,w)
                if start and w.model.balance_support_mask~=3 then lost+=1 end
            end)
            check(not st.stop and st.landed and lost==0 and tilt(st.b)<2,"two wheels stay down throughout the braking turn")
            check(before< -8 and after-before>1.5 and after< -5,"the brakes slow the rider without reversing travel")
        end
    end)
    case(function() -- Pick up the manual at speed after rolling onto the bank.
        -- Coast down a 24% grade with a six metre blend at either end. The
        -- bottom is level for four metres, then blends into the bank over 12.
        for _,plan in ipairs({{22,0},{-22,24},{22,24}}) do
            local bank,delay=plan[1],plan[2]
            local slope=math.tan(math.rad(bank))
            local normal={-math.sin(math.rad(bank)),math.cos(math.rad(bank)),0}
            local length=8/.24
            local function height(v)
                local z=v.z-6
                local a=math.clamp(z,0,6)
                local b=math.clamp(z-length,0,6)
                local drop=.24*((a*a-b*b)/12+math.clamp(z-6,0,length-6)+b)
                local u=math.clamp((z-length-10)/12,0,1)
                local side=slope*u*u*(3-2*u)
                return v.x*side-drop,side,v.x*slope*u*(1-u)/2-.04*(a-b)
            end
            local road=bank_road(height)
            -- Turn down the bank as the wheel lifts, or start turning after
            -- lifting. Reverse the turn, then let go and run out on both wheels.
            local start,speed,first,second,held,settled=nil,0,0,0,0,false
            local st=ride(road,World.place(World.terrain.flat(),{speed=6.5}),700,function(i,b)
                if not start and b.center_of_mass[3]>=length+38 then start=i end
                if not start then return {} end
                local k=i-start
                return {right_y=k<120 and (delay>0 and k>=18 and k<78 and -.615 or -.5622) or 0,
                    left_x=k>=delay and k<delay+30 and 1 or k>=delay+30 and k<delay+60 and -1 or 0}
            end,function(i,b,out,w)
                if not start then return end
                local k=i-start
                if speed==0 and w.model.manual_active then speed=along(b) end
                if k==delay+27 then first=M.dot(b.angular_velocity,normal) end
                if k==delay+58 then second=M.dot(b.angular_velocity,normal) end
                if k>=16 and k<120 and w.model.manual_active and w.model.balance_support_mask==2 then held+=1 end
                if k==190 then settled=w.model.balance_support_mask==3 and not w.model.manual_active end
            end,true)
            check(speed>11 and speed<12 and held==104,"carry a rolling manual through the turn and back")
            check(first<-.1 and second>.1 and settled and not st.stop and st.max_tilt<45,"turn both ways and ride out on both tyres")
        end
    end)

    case(function() -- Ease the lift as a bank flattens into a downhill road.
        for _,road in {{-20,6},{20,8},{-25,8},{25,6}} do
            local angle,speed=math.rad(road[1]),road[2]
            local span=.65*speed
            local function surface(p)
                local u=math.clamp((p.z-.95*speed)/span,0,1)
                local dx=math.tan(angle)*(1-u*u*(3-2*u))
                local g=math.max(0,p.z-.7*speed)
                local y=p.x*dx-.05*(g<span and g*g/(2*span) or g-.5*span)
                local dz=-p.x*math.tan(angle)*6*u*(1-u)/span-.05*math.min(1,g/span)
                return p.y-y,dx,dz
            end
            local function ground(from,to)
                if surface(from)<0 or surface(to)>0 then return clear() end
                local lo,hi=0,1
                for j=1,18 do
                    local mid=(lo+hi)*.5
                    if surface(from+(to-from)*mid)>0 then lo=mid else hi=mid end
                end
                local f=(lo+hi)*.5
                local pt=from+(to-from)*f
                local _,dx,dz=surface(pt)
                return {status="hit",fraction=f,position=pt,normal=vector.normalize(vector.create(-dx,1,-dz)),
                    surface_velocity=vector.create(0,0,0),normal_available=true,surface_velocity_available=true,motion="measured"}
            end
            local b=World.place(World.terrain.flat(),{speed=speed})
            b.orientation=roll_of(angle)
            b.center_of_mass[2]/=math.cos(angle)
            local held,settled=0,0
            local st=ride(ground,b,260,function(i,b)
                local k=i-35
                return {a=i<30 and along(b)<speed,right_y=k>=0 and k<120 and (k<24 and -.5622 or -.5) or 0}
            end,function(i,b,out,w)
                local m=w.model
                if i>=45 and i<155 and m.manual_active and m.balance_support_mask==2 then held+=1 end
                if i>=241 and m.balance_support_mask==3 and not m.manual_active then settled+=1 end
            end,true)
            check(not st.stop and held==110 and st.max_tilt<45 and settled==20,"ride the exit and settle on both tyres")
        end
    end)

    case(function() -- Rear manuals keep the rider looking along the road, including the release into a hop.
        for _,free in {false,true} do
            for _,grade in {-.08,0,.08} do
                local b=World.place(World.terrain.flat(),{speed=6})
                local a=-math.atan(grade)
                b.orientation={math.sin(a/2),0,0,math.cos(a/2)}
                b.linear_velocity=M.mul(M.turn(b.orientation,{0,0,1}),6)
                b.center_of_mass[2]/=math.cos(a)
                local normal=M.unit({0,1,-grade})
                local early,held,err,step,prev,late=0,0,0,0,0,0
                local st=ride(profile(function(z) return grade*z end,function() return grade end),b,235,function(i,b)
                    return {a=i<30 and along(b)<6,right_y=i>=35 and i<145 and -.5622 or 0,r3=i>=145 and i<151}
                end,function(i,b,out,w)
                    local pitch=math.deg(out.presentation_pose.rider_pitch or 0)
                    if i<35 then early=math.max(early,pitch) end
                    if i>=112 and i<145 and w.model.manual_active then
                        held+=1
                        local lift=math.deg(math.asin(M.dot(M.turn(M.normalized(b.orientation),{0,0,1}),normal)))
                        err=math.max(err,math.abs(pitch-math.min(lift,30)))
                    end
                    if i>=165 then late=math.max(late,pitch) end
                    step=math.max(step,math.abs(pitch-prev))
                    prev=pitch
                end,free)
                check(not st.stop and st.landed and early==0 and held==33 and err<.5,
                    "only wheel lift pitches the head, on either grade and in either balance mode")
                check(step<=3.01 and late==0,"release the neck smoothly into the hop")
            end
        end
    end)

    case(function() -- The setting reaches both wheels. Release brings either one back down.
        for _,free in ipairs({false,true}) do
            for _,side in ipairs({-1,1}) do
                local held,feedback,released
                local st=ride(flat,World.place(World.terrain.flat(),{speed=4}),280,function(i,b)
                    return {right_y=i>=100 and i<185 and side*.5622 or 0,a=i<90 and along(b)<4}
                end,function(i,b,out,w)
                    if i==180 then
                        held=w.controls.manual_unassisted==free and tilt(b)>24 and tilt(b)<36 and
                            (side==1 and w.model.nose_manual_active or side==-1 and w.model.manual_active)
                        feedback=out.balance_notice
                        if side==1 then check(out.presentation_pose.rider_pitch==nil,"the nose manual keeps its neck pose") end
                    elseif i==280 then released=tilt(b)<1 and out.balance_notice==nil end
                end,free)
                check(not st.stop and held and released,"lift, balance and set the wheel down")
                check(free and feedback and string.find(feedback,"Free balance",1,true) or not free and not feedback,
                    "the pitch readout follows free balance")
            end
        end
    end)
    case(function() -- A barspin or whip cannot steal the left stick, even when released mid-trick.
        for _,row in ipairs({{4,1,44},{4,-1,16},{7.5,.7,16},{7.5,-.7,44}}) do
            local speed,turn,duration=row[1],row[2],row[3]
            local reference
            for _,kind in ipairs({"none","barspin","tailwhip"}) do
                local overlap,active,done=0,0,0
                local measured,notice,expired
                local st=ride(flat,World.place(World.terrain.flat(),{speed=speed}),240,function(i,b)
                    local k=i-120
                    local bar=k>=10 and k<21 and kind=="barspin"
                    local whip=k>=10 and k<21 and kind=="tailwhip"
                    return {left_x=k>=0 and k<duration and turn or 0,r3=k>=0 and k<6,a=i<100 and along(b)<speed,
                        lb=bar,right_y=bar and -1 or 0,right_x=whip and 1 or 0,lt=whip and 1 or 0,rt=whip and 1 or 0}
                end,function(i,b,out,w)
                    local c=out.model and out.model.accepted_barspin
                    if c and c.rotation_reserved then
                        active+=1
                        if w.model and w.model.air_turn_active then overlap+=1 end
                    end
                    if c and kind~="none" then done=c.counts["scored_"..kind] end
                    local flight=out.air_tricks and out.air_tricks.last_flight
                    if flight then measured=flight.spin_degrees end
                    if out.spin_notice then notice=out.spin_notice end
                    if i==240 then expired=out.spin_notice==nil end
                end)
                check(not st.stop and st.landed and math.abs(st.rate_land)<.5,kind.." lands under control")
                check(measured and math.abs(measured+st.turn_land)<3 and notice and expired
                    and notice==string.format("Spin  %d deg %s",math.round(math.abs(measured)),turn<0 and "left" or "right"),
                    kind.." shows the measured spin briefly on touchdown")
                if kind=="none" then reference=st.turn_land
                else
                    check(active>15 and active==overlap and done==1,kind.." finishes during one continuous spin")
                    check(math.abs(st.turn_land-reference)<1,kind.." leaves the landing angle within one degree")
                end
            end
        end
    end)
    -- A sideways touchdown can shed speed or tip the bike. It must still reach
    -- the ground at the requested angle, with the ordinary tilt guard intact.
    local function touched(st)
        return st.landed and (not st.stop or st.max_tilt>55 and string.find(st.stop,"measured tilt",1,true))
    end
    case(function() -- The duration and amount of a push both change the turn.
        for _,speed in ipairs({2,4,7.5}) do
            local held=hop(speed,function(i,st) return i>=120 and not st.landed and 1 or 0 end)
            check(not held.stop and held.landed and math.abs(held.turn_land+180)<4 and math.abs(held.rate_land)<.5,
                string.format("full lock through a hop at %.1f m/s lands %.1f degrees round turning %.2f rad/s: %s",
                    speed,held.turn_land or 0,held.rate_land or 0,tostring(held.stop)))
            check(along(held.b)<-1,string.format("and rides away backward at %.2f m/s",along(held.b)))
            -- Once the bike has braked, centring the stick must leave the nose
            -- where it stopped, including either side of the quarter turn.
            for _,side in ipairs({-1,1}) do
                for _,row in ipairs({{15,70},{24,125}}) do
                    local duration,target=row[1],row[2]
                    local stopped
                    local tap=hop(speed,function(i,st)
                        if i==120+duration+15 then stopped=st.turn end
                        return i>=120 and i<120+duration and side or 0
                    end)
                    check(tap.landed and not tap.stop and math.abs(tap.turn_land+side*target)<10,
                        string.format("stick %d for %d steps at %.1f m/s lands %.1f degrees round: %s",side,duration,speed,tap.turn_land or 0,tostring(tap.stop)))
                    check(stopped and tap.landed and math.abs(stopped-tap.turn_land)<2 and math.abs(tap.rate_land)<.2,
                        string.format("the released turn stays at %.1f degrees through touchdown",stopped or 0))
                end
            end
            -- Held on a second past the landing, the 180 landed on its line keeps the bars straight for the half second
            -- the stick is still the turn's (forces.lua turn_landed, TURN_LANDED_SECONDS): at 7.5 m/s the bike leans
            -- 1.7 degrees at most in that time. With the stick steering again from the landing it stayed up but leaned
            -- 25.4. After it the stick steers, and the bike carves away on it and rides on.
            local settled=0
            local kept=ride(flat,World.place(World.terrain.flat(),{speed=speed}),360,function(i,b,st)
                return {left_x=i>=120 and (not st.landed or i<st.landed+60) and 1 or 0,r3=i>=120 and i<126,a=i<100 and along(b)<speed}
            end,function(i,b,out,w,st) if st.landed and i<=st.landed+30 then settled=math.max(settled,tilt(b)) end end)
            check(not kept.stop and kept.landed and settled<8,
                string.format("full lock held a second past the landing at %.1f m/s leans at most %.1f degrees in the half second after it: %s",
                    speed,settled,tostring(kept.stop)))
            -- Both pushes used to pick a fixed landing line. Even close inputs
            -- on opposite sides of that cutoff must give distinct partial turns.
            local last=0
            for _,row in ipairs({{.5,34},{.7,90},{.85,137},{.9,152}}) do
                local amount,target=row[1],row[2]
                local partial=hop(speed,function(i,st) return i>=120 and not st.landed and amount or 0 end)
                local round=-(partial.turn_land or 0)
                check(partial.landed and not partial.stop and math.abs(round-target)<10
                    and round>last+8 and math.abs(partial.rate_land)<.5,
                    string.format("%.2f stick at %.1f m/s lands %.1f degrees round: %s",amount,speed,round,tostring(partial.stop)))
                last=round
            end
            for _,raw in ipairs({.3,.45}) do
                for _,lead in ipairs({6,12}) do
                    local light=hop(speed,function(i,st) return i>=120-lead and not st.landed and raw or 0 end)
                    check(not light.stop and light.landed and math.abs(light.turn_land+(raw==.45 and 22 or 0))<10,
                        string.format("%.2f of the stick from %d steps before a hop at %.1f m/s lands %.1f degrees round: %s",
                            raw,lead,speed,light.turn_land or 0,tostring(light.stop)))
                end
            end
            local neutral=hop(speed,function() return 0 end)
            check(not neutral.stop and math.abs(neutral.turn_land)<.5,
                string.format("a neutral hop at %.1f m/s turns %.2f degrees",speed,neutral.turn_land or 0))
            -- Held from 90 steps before the hop, as through a corner, the stick is not armed: the bike turns in the
            -- air by no more than the carve's own yaw, 17.5, 18.7 and 12.7 degrees at 2, 4 and 7.5 m/s, and 12.7 to
            -- 19.5 at 2 to 7.5 m/s by halves. A tenth of a degree of that moved with the lean giving back only what
            -- it owes (forces.lua BALANCE_CREDIT_ROLL): paid back in full, 17.4 and 18.8 at 2 and 4 m/s.
            local carved=hop(speed,function(i) return i>=30 and 1 or 0 end)
            check(not carved.stop and carved.turn_land>-25 and carved.turn_land<0,
                string.format("a carve held into a hop at %.1f m/s turns %.1f degrees in the air",speed,carved.turn_land or 0))
        end
    end)
    case(function() -- After a 180 the bars stay straight only while the stick stays where it was, and a carve through a hop carves on.
        -- The heading about world up, counted on through each turn, and where it was each step after the landing.
        local function heading(b) local f=M.turn(M.normalized(b.orientation),{0,0,1}) return math.deg(math.atan2(f[1],f[3])) end
        local function steered(speed,stick)
            local last,head,at,bars=nil,0,{},{}
            local st=ride(flat,World.place(World.terrain.flat(),{speed=speed}),360,function(i,b,st)
                return {left_x=stick(i,st),r3=i>=120 and i<126,a=i<100 and along(b)<speed}
            end,function(i,b,out,w,st)
                local now=heading(b) if last then head+=(now-last+180)%360-180 end last=now
                if st.landed then at[i-st.landed]=head bars[i-st.landed]=w.model and w.model.front_steer_angle or 0 end
            end)
            st.turned=function(from,to) return at[to] and at[from] and at[to]-at[from] end
            st.bars=bars
            return st
        end
        for _,speed in ipairs({2,4,7.5}) do
            -- Light pushes leave enough forward speed to carve on the landing.
            for _,amount in ipairs({.4,.45}) do
                for _,lead in ipairs({0,12}) do
                    local st=steered(speed,function(i) return i>=120-lead and amount or 0 end)
                    local turned=st.turned(0,120)
                    check(not st.stop and st.landed and turned and turned<-20 and (st.bars[60] or 0)<-.03,
                        string.format("%.2f of the stick from %d steps before a hop at %.1f m/s, held on, turns %.1f degrees in the 2 s after the landing: %s",
                            amount,lead,speed,turned or 0,tostring(st.stop)))
                end
            end
            -- A full-lock 180 with the stick held on keeps the bars straight for half a second (forces.lua turn_landed,
            -- TURN_LANDED_SECONDS), and then the stick still held steers and the bike carves away on it. Kept straight
            -- for as long as the stick was held, the bike rode on straight, 0.0 to 0.1 degrees in the 2 s from half a
            -- second after the landing, where now it carves 87.1 to 100.7. The stick pushed across to the other side 40
            -- steps after the landing steers the other way, and eased to half of its travel it steers again. Before,
            -- both left the bars straight as long as the stick was past air_turn_deadband: pushed to the other side the
            -- stick turned the bike 0.0 degrees in the 1.3 s after it, where now 51.7 to 60.6.
            local held=steered(speed,function(i,st) return i>=120 and 1 or 0 end)
            local straight=0
            for k=20,30 do straight=math.max(straight,math.abs(held.bars[k] or 1)) end
            check(not held.stop and held.landed and straight<.01,
                string.format("a 180 at %.1f m/s with the stick held on keeps the bars straight for half a second, %.4f rad at most: %s",speed,straight,tostring(held.stop)))
            local carved=held.turned(30,150)
            check(carved and math.abs(carved)>20 and math.abs(held.bars[90] or 0)>.05,
                string.format("a 180 at %.1f m/s with the stick held on then carves %.1f degrees in 2 s, the bars %.3f rad",speed,carved or 0,held.bars[90] or 0))
            -- A small tap then a fresh push as the wheels touch steers immediately.
            local first=steered(speed,function(i,st) return i>=120 and i<128 and 1 or 0 end)
            for _,row in ipairs({{.5,0},{1,0},{.5,4}}) do
                local amount,early=row[1],row[2]
                local again=steered(speed,function(i,st)
                    if early>0 and first.landed and i>=first.landed-early then return amount end
                    if early==0 and st.landed then return amount end
                    return i>=120 and i<128 and 1 or 0
                end)
                local turned=again.turned(0,120)
                check(not again.stop and again.landed and turned and math.abs(turned)>15,
                    string.format("a tap at %.1f m/s, let go in the air and %.2f of the stick pushed again %s, turns %.1f degrees in the 2 s after the landing: %s",
                        speed,amount,early>0 and early.." steps before the wheels touch" or "as they touch",turned or 0,tostring(again.stop)))
            end
            local other=steered(speed,function(i,st) return i>=120 and ((not st.landed or i<st.landed+40) and 1 or -1) or 0 end)
            local back=other.turned(40,120)
            check(not other.stop and other.landed and back and back<-20,
                string.format("a 180 at %.1f m/s, the stick then pushed to the other side, turns %.1f degrees the other way: %s",speed,-(back or 0),tostring(other.stop)))
            local eased=steered(speed,function(i,st) return i>=120 and ((not st.landed or i<st.landed+40) and 1 or .5) or 0 end)
            check(not eased.stop and eased.landed and math.abs(eased.bars[60] or 0)>.05,
                string.format("a 180 at %.1f m/s, the stick then eased to half way, steers the bars %.3f rad: %s",speed,eased.bars[60] or 0,tostring(eased.stop)))
        end
    end)
    case(function() -- Off a bump or a ledge, with no hop, the stick across only steers: the air turn is not armed.
        local function bump_h(z) if z<6 or z>6.6 then return 0 end return .12*math.sin(math.pi*(z-6)/.6) end
        local function bump_s(z) if z<6 or z>6.6 then return 0 end return .12*math.pi/.6*math.cos(math.pi*(z-6)/.6) end
        local function ledge_h(z) return z<6 and .5 or 0 end
        local function level() return 0 end
        -- {what, ground, m/s, start height, seconds before the edge the stick goes across}
        for _,row in ipairs({{"a 12 cm bump",profile(bump_h,bump_s),7,0,.05},{"a 0.5 m ledge",profile(ledge_h,level),5,.5,.15}}) do
            local b=World.place(World.terrain.flat(),{speed=row[3]}) b.center_of_mass[2]+=row[4]
            local pushed,armed=nil,0
            local st=ride(row[2],b,240,function(i,b,st)
                if not pushed and b.center_of_mass[3]+NOSE>=6-row[3]*row[5] then pushed=i end
                return {left_x=pushed and not st.landed and 1 or 0,a=along(b)<row[3]}
            end,function(i,b,out,w) if w.model and w.model.air_turn_active then armed+=1 end end)
            check(not st.stop and st.landed and armed==0 and math.abs(st.turn_land)<20,
                string.format("full lock off %s at %d m/s turns %.1f degrees in the air, the turn armed on %d steps: %s",
                    row[1],row[3],st.turn_land or 0,armed,tostring(st.stop)))
        end
        -- A manual rolled off the ledge, pitched about 37 degrees with the right stick 0.75 back, the left stick
        -- across 0.05 s before the edge: the ground it leaves is level, so it is no face, and the turn is not armed.
        -- The bike turns 1.4 and 3.1 degrees in the air at 4 and 5 m/s. Taken from the bike's own pitch, the face
        -- armed the turn and it landed 55 and 49 degrees off its line.
        for _,speed in ipairs({4,5}) do
            local b=World.place(World.terrain.flat(),{speed=speed}) b.center_of_mass[2]+=.5
            local pushed,armed=nil,0
            local st=ride(profile(ledge_h,level),b,260,function(i,b,st)
                if not pushed and b.center_of_mass[3]+NOSE>=6-speed*.05 then pushed=i end
                return {left_x=pushed and 1 or 0,right_y=i>=20 and -.75 or 0}
            end,function(i,b,out,w) if w.model and w.model.air_turn_active then armed+=1 end end)
            check(not st.stop and st.landed and armed==0 and math.abs(st.turn_land)<20,
                string.format("a manual off a 0.5 m ledge at %d m/s, full lock, turns %.1f degrees in the air, the turn armed on %d steps: %s",
                    speed,st.turn_land or 0,armed,tostring(st.stop)))
        end
    end)
    -- How far the bike's nose is off the way it is going across the ground, forward or back, in degrees.
    local function line_err(b)
        local f=M.turn(M.normalized(b.orientation),{0,0,1}) local v=b.linear_velocity
        if math.sqrt(v[1]*v[1]+v[3]*v[3])<.3 then return nil end
        local a=math.abs(math.deg(math.atan2(f[1]*v[3]-f[3]*v[1],f[1]*v[1]+f[3]*v[3])))
        return math.min(a,180-a)
    end
    -- A kicker 8 m on, the face rising deg degrees to height (m), and its lip.
    local function kicker(deg,height)
        local rise=math.tan(math.rad(deg)) local lip=8+height/rise
        return profile(function(z) if z<8 or z>lip then return 0 end return (z-8)*rise end,
            function(z) if z<8 or z>lip then return 0 end return rise end),lip
    end
    case(function() -- A hard front tyre impact on a short kicker should lift the bike, even without R3.
        local ground=kicker(35,.5)
        for _,speed in ipairs({8,8.5,9}) do
            local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),180,function(i,b,st)
                return {a=not st.took_off and along(b)<speed}
            end)
            check(st.landed and not st.stop and st.max_tilt<55 and along(st.b)>speed*.4,
                string.format("35 degree kicker %.1f m/s, no hop, tilt %.1f exit %.1f: %s",speed,st.max_tilt,along(st.b),tostring(st.stop)))
        end
        -- R3 with both wheels still loaded at the foot of the same ramp must keep its takeoff.
        local hops=0
        local st=ride(ground,World.place(World.terrain.flat(),{speed=9}),180,function(i,b,st)
            return {r3=i>=55 and i<61,a=not st.took_off and along(b)<9}
        end,function(i,b,out,w)
            local c=w.by_serial[w.serial]
            if c and c.impulse then hops+=1 end
        end)
        check(hops==1 and st.landed and not st.stop and st.max_tilt<55 and along(st.b)>3.6,
            string.format("R3 into a 35 degree ramp, %d hops, tilt %.1f: %s",hops,st.max_tilt,tostring(st.stop)))
    end)
    case(function() -- A full R3 still has room to flip down a hill or across a short ramp.
        -- At 6 m/s on a nine degree descent the world-up launch speed was
        -- 2.33 m/s, but the hop cleared the road for the full .75 seconds.
        -- Popping just before a ramp, the front tyre can touch it again
        -- briefly before the flight with room to turn.
        for _,row in ipairs({{-9,1,0},{-9,-1,6},{25,-1,0},{25,1,6},{35,1,0},{35,-1,0,7}}) do
            local angle,side,offset,hold=row[1],row[2],row[3],row[4] or 20
            local b=World.place(World.terrain.flat(),{speed=6})
            local ground,lip,press
            if angle<0 then
                local theta=math.rad(angle)
                local slope=math.tan(theta)
                ground=profile(function(z) return z*slope end,function() return slope end)
                b.orientation=pitch_of(-theta)
                b.center_of_mass[2]/=math.cos(theta)
                b.linear_velocity={0,6*math.sin(theta),6*math.cos(theta)}
                press=45
            else ground,lip=kicker(angle,.5) end
            local peak,step,prior,hops,flight=0,0,0,0,nil
            local st=ride(ground,b,185,function(i,b)
                if not press and b.center_of_mass[3]+NOSE>=lip-6*.15 then press=i end
                local k=press and i-press or -100
                return {a=k<0 and along(b)<6,r3=k>=0 and k<8,left_y=k>=offset and k<offset+hold and side or 0}
            end,function(i,b,out,w)
                local c=w.by_serial[w.serial]
                if c and c.impulse then hops+=1 end
                local p=out.presentation_pose and out.presentation_pose.trick_pitch or 0
                step=math.max(step,math.abs((p-prior+math.pi)%(2*math.pi)-math.pi))
                peak=math.max(peak,p*side)
                prior=p
                if out.air_tricks and out.air_tricks.last_flight then flight=out.air_tricks.last_flight end
            end,true)
            local name=hold==20 and (side>0 and "Frontflip" or "Backflip") or nil
            check(not st.stop and st.landed and hops==1 and flight and flight.flip==name and step<math.rad(21)
                and (name and peak>math.rad(350) or not name and peak<=math.rad(11)),
                string.format("flip %.0f degrees, side %d, hold %d, peak %.1f: %s",angle,side,hold,math.deg(peak),tostring(st.stop)))
        end
    end)
    case(function() -- Long jumps let the rider spin past a half turn and even a full turn.
        -- Face angle, height, speed, hop, lead before lip and approximate rotation.
        for _,row in ipairs({{20,.3,7.5,true,.1,185},{30,.3,5,true,.1,210},{35,.3,7,true,.1,280},{30,.5,4,true,.1,325},
            {35,.5,5,true,.1,205},{30,.3,7,false,.1,200},{35,.3,4,true,.05,175},{35,.3,4,true,.1,180},{15,.3,7.5,true,.1,180},
            {15,.5,7.5,true,.05,345},{30,.5,6,true,.05,390}}) do
            local deg,height,speed,hopped,lead,round=row[1],row[2],row[3],row[4],row[5],row[6]
            local ground,lip=kicker(deg,height)
            local pop
            local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),330,function(i,b,st)
                if not pop and b.center_of_mass[3]+NOSE>=lip-speed*lead then pop=i end
                return {left_x=pop and not st.landed and 1 or 0,r3=hopped and pop and i<pop+6,a=not pop and along(b)<speed}
            end)
            check(not st.stop and st.landed and math.abs(st.turn_land+round)<15,
                string.format("full lock off a %d degree, %.1f m kicker at %.1f m/s%s %.2f s before the lip lands %.1f degrees round, expected about %d: %s",
                    deg,height,speed,hopped and ", hopped" or "",lead,st.turn_land or 0,round,tostring(st.stop)))
        end
    end)
    case(function() -- R3 as a single wheel climbs onto the face should land upright.
        -- The first wheel can leave the ramp briefly before one tyre picks up support again.
        -- A quick hop on that touch at 6 m/s used to go over backwards on landing.
        local ground=kicker(25,.5)
        for _,row in ipairs({{6,1,1},{6,2,1},{6,6,1},{7.5,6,2},{9,2,1}}) do
            local speed,delay,support=row[1],row[2],row[3]
            local press,hops,tyre=nil,0,0
            local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),210,function(i,b,st)
                return {r3=press and i>=press and i<press+6,a=not st.took_off and along(b)<speed}
            end,function(i,b,out,w)
                local m=w.model
                if not press and m and m.balance_support_mask==1 and m.balance_reference_up[3]<-.1 then press=i+delay end
                local c=w.by_serial[w.serial]
                if c and c.impulse then hops+=1 tyre=m.balance_support_mask end
            end,true)
            check(hops==1 and tyre==support and st.landed and not st.stop and st.max_tilt<50 and along(st.b)>speed*.4,
                string.format("ramp entry %.1f m/s +%d, %d hops on tyre %d, peak %.1f degrees, exit %.1f m/s: %s",
                    speed,delay,hops,tyre,st.max_tilt,along(st.b),tostring(st.stop)))
        end
    end)
    case(function() -- A hop with no stick off a steep kicker's lip rides on.
        -- Popped a tenth of a second before the lip, the front wheel meets the face from the hop, rising. It kept
        -- a bank landing's cushion while it climbed (forces.lua retaining_impact, before BANK_CLIMB) and sank into
        -- the face: off a 40 degree, 0.5 m kicker at 7 m/s the bike reached 66.5 degrees in the air and went over
        -- on landing, and so did all of these. The cushion is for a wheel coming down onto a bank.
        -- {degrees, height (m), m/s}
        for _,row in ipairs({{35,.5,6},{35,.5,7},{35,.5,7.5},{40,.5,5},{40,.5,6},{40,.5,7},{40,.5,7.5}}) do
            local deg,height,speed=row[1],row[2],row[3]
            local ground,lip=kicker(deg,height)
            local pop,air_tilt=nil,0
            local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),330,function(i,b,st)
                if not pop and b.center_of_mass[3]+NOSE>=lip-speed*.1 then pop=i end
                return {r3=pop and i<pop+6,a=not pop and along(b)<speed}
            end,function(i,b,out,w,st) if st.took_off and not st.landed then air_tilt=math.max(air_tilt,tilt(b)) end end)
            check(not st.stop and st.landed and along(st.b)>speed*.4,
                string.format("a hop with no stick off a %d degree, %.1f m kicker at %.1f m/s reaches %.1f degrees in the air and rides on at %.2f m/s: %s",
                    deg,height,speed,air_tilt,along(st.b),tostring(st.stop)))
        end
    end)
    case(function() -- On a kicker a light push stays easy to ride and more stick gives more yaw.
        -- At 7 and 7.2 m/s the rear wheel used to catch sideways on landing and roll the bike over.
        -- Check both directions of the spin and the ride after the first touch.
        for _,row in ipairs({{30,.5,.1,6.5},{30,.5,.1,6.8},{30,.5,.1,7},{30,.5,.1,7.2},{15,.3,.05,7}}) do
            local deg,height,lead,speed=row[1],row[2],row[3],row[4]
            local ground,lip=kicker(deg,height)
            for _,amount in ipairs({0,.4,.5,.6,-.5,-.6}) do
                local pop,most=nil,0
                local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),360,function(i,b,st)
                    if not pop and b.center_of_mass[3]+NOSE>=lip-speed*lead then pop=i end
                    return {left_x=pop and not st.landed and amount or 0,r3=pop and i<pop+6,a=not pop and along(b)<speed}
                end,function(i,b,out,w) most=math.max(most,math.abs(w.model and w.model.air_turn_couple or 0)) end)
                local target=math.sign(amount)*({[0]=0,[.4]=15,[.5]=42,[.6]=78})[math.abs(amount)]
                check(st.landed and not st.stop and math.abs(st.turn_land+target)<12
                    and (math.abs(amount)>.4 and most<=1100 and st.max_tilt<50 or math.abs(amount)<=.4 and most<550),
                    string.format("%.1f of the stick off a %d degree, %.1f m kicker at %.1f m/s lands %.1f degrees round, peak tilt %.1f degrees, couple %.0f N*m: %s",
                        amount,deg,height,speed,st.turn_land or 0,st.max_tilt,most,tostring(st.stop)))
            end
        end
    end)
    case(function() -- Hold a light steer through the hop and continue carving after touchdown.
        for _,row in ipairs({{15,.3,.05,7,.35},{25,.3,.05,5,.75}}) do
            local deg,height,lead,speed,amount=row[1],row[2],row[3],row[4],row[5]
            local ground,lip=kicker(deg,height)
            -- {steps before the pop the stick goes across, steps past the landing it stays, held on}
            for _,timing in ipairs({{0,30},{12,0,true}}) do
                local early,after,always=timing[1],timing[2],timing[3]
                local pop,from
                local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),270,function(i,b,st)
                    if not pop and b.center_of_mass[3]+NOSE>=lip-speed*lead then pop=i end
                    if not from and b.center_of_mass[3]+NOSE>=lip-speed*(lead+early*h) then from=i end
                    local on=from and (always or not st.landed or i<st.landed+after)
                    return {left_x=on and amount or 0,r3=pop and i<pop+6,a=not pop and along(b)<speed}
                end)
                check(not st.stop and st.landed,
                    string.format("%.2f of the stick from %d steps before a hop off a %d degree, %.1f m kicker at %.1f m/s, held %s, rides on: %s",
                        amount,early,deg,height,speed,always and "for the rest of the ride" or after.." steps past the landing",tostring(st.stop)))
            end
        end
    end)
    case(function() -- A manual hop can still turn around and ride away backward.
        -- Steering before the pop also carves on the rear wheel.
        for _,speed in ipairs({3,5,7}) do
            for _,ry in ipairs({-.6,-.75}) do
                for _,from in ipairs({120,110}) do
                    local err
                    local st=ride(flat,World.place(World.terrain.flat(),{speed=speed}),330,function(i,b,st)
                        return {right_y=(i>=60 and i<119) and ry or 0,left_x=(i>=from and not st.landed) and 1 or 0,
                            r3=i>=120 and i<126,a=i<50 and along(b)<speed}
                    end,function(i,b,out,w,st) if st.landed==i then err=line_err(b) end end)
                    check(not st.stop and st.landed and math.abs(st.turn_land+180)<15 and err and err<(from==120 and 5 or 20)
                        and along(st.b)<0,
                        string.format("a manual hop at %d m/s, the right stick %.2f back, full lock from step %d, lands %.1f degrees round and %.1f off its line: %s",
                            speed,-ry,from,st.turn_land or 0,err or -1,tostring(st.stop)))
                end
            end
        end
    end)
    case(function() -- More drop gives the rider more time to keep turning.
        -- Once the trailing wheel clears the edge the ground drops away.
        -- The controller may accelerate again but the spin must never reverse.
        for _,row in ipairs({{1.5,2},{1,2},{.5,2},{1.5,3}}) do
            local height,speed=row[1],row[2]
            local b=World.place(World.terrain.flat(),{speed=speed}) b.center_of_mass[2]+=height
            local pop,lean,armed,reversed=nil,0,0,0
            local st=ride(profile(function(z) return z<8 and height or 0 end,function() return 0 end),b,420,function(i,b,st)
                if not pop and b.center_of_mass[3]+NOSE>=8-speed*.1 then pop=i end
                return {left_x=pop and not st.landed and 1 or 0,r3=pop and i<pop+6,a=not pop and along(b)<speed}
            end,function(i,b,out,w,st)
                local m=w.model or {}
                if m.air_turn_active then
                    reversed=math.max(reversed,M.dot(b.angular_velocity,M.turn(M.normalized(b.orientation),{0,1,0})))
                end
                if st.landed then
                    lean=math.max(lean,tilt(b))
                    if i>st.landed and m.air_turn_active then armed+=1 end
                end
            end)
            check(not st.stop and st.landed and math.abs(st.turn_land+170+65*height)<18 and lean<35,
                string.format("full lock off a %.1f m ledge at %.1f m/s lands %.1f degrees round leaning %.1f at most: %s",
                    height,speed,st.turn_land or 0,lean,tostring(st.stop)))
            check(armed==0 and reversed<.05,string.format("turn active %d steps after landing, reverse rate %.2f rad/s",armed,reversed))
        end
    end)
    case(function() -- Popped later off a 1.5 m ledge at a walk, a 180 stays up, and so does the same hop with no stick.
        -- Full lock held to the landing, popped 0.05 or 0.15 s before the nose reaches the edge at 1.8 or 2 m/s: the
        -- trailing front wheel came down on the top just short of the edge, and the bike pitched over the back wheel
        -- leading it down. Falling on to the ground below at 2 to 5 m/s with the bike already past it, that wheel got
        -- the approach brake, which tipped the bike further, and it went over at 120 degrees. With no stick, hopped at
        -- 1.6 m/s, the bike went over its front wheel the same way. Unbraked (forces.lua past_wheel) the 180s land
        -- 179.3 and 178.6 degrees round leaning 67.6 and 62.8 at most, and the hop with no stick 68.
        -- Between these, popped a hundredth of a second either way, the 180 still falls on some (README).
        -- {m/s, lead (s), full lock, steps: past where it fell}
        for _,row in ipairs({{1.8,.05,true,350},{2,.15,true,330},{1.6,.12,false,380}}) do
            local speed,lead,full,count=row[1],row[2],row[3],row[4]
            local b=World.place(World.terrain.flat(),{speed=speed}) b.center_of_mass[2]+=1.5
            local pop=nil
            local st=ride(profile(function(z) return z<8 and 1.5 or 0 end,function() return 0 end),b,count,function(i,b,st)
                if not pop and b.center_of_mass[3]+NOSE>=8-speed*lead then pop=i end
                return {left_x=full and pop and not st.landed and 1 or 0,r3=pop and i<pop+6,a=not pop and along(b)<speed}
            end)
            check(not st.stop and st.landed and (not full or math.abs(st.turn_land+180)<5),
                string.format("%s off a 1.5 m ledge at %.1f m/s, popped %.2f s early, lands %.1f degrees round: %s",
                    full and "full lock" or "no stick",speed,lead,st.turn_land or 0,tostring(st.stop)))
        end
    end)
    case(function() -- A settled spin stays released through a bounce just past the landing.
        local function hop(ground,each)
            return ride(ground,World.place(World.terrain.flat(),{speed=5}),330,function(i,b,st)
                return {left_x=i>=120 and not st.landed and 1 or 0,r3=i>=120 and i<126,a=i<100 and along(b)<5}
            end,each)
        end
        local zland
        hop(flat,function(i,b,out,w,st) if st.landed==i then zland=b.center_of_mass[3] end end)
        local start,rise=zland-NOSE+.5,math.tan(math.rad(25))
        local lip=start+.06/rise
        local armed=0
        local st=hop(profile(function(z) if z>start and z<lip then return (z-start)*rise end return 0 end,
            function(z) if z>start and z<lip then return rise end return 0 end),function(i,b,out,w,st)
            if st.landed and i>st.landed and (w.model or {}).air_turn_active then armed+=1 end
        end)
        check(not st.stop and st.landed and math.abs(st.turn_land+180)<20 and armed==0,
            string.format("a spin lands %.1f degrees round before a bump, and the turn has the bike on %d steps after: %s",
                st.turn_land or 0,armed,tostring(st.stop)))
    end)
    case(function() -- A brief touch mid-spin returns the bars to the stick and the bike rolls out.
        local touch_y=nil
        local function ground(from,to) if touch_y then return hit(from,to,touch_y,{0,1,0}) end return flat(from,to) end
        local function bottom(b)
            local low=math.huge
            for _,hub in ipairs({World.front_hub,World.rear_hub}) do
                low=math.min(low,M.add(b.center_of_mass,M.turn(M.normalized(b.orientation),hub))[2]-World.wheel_radius)
            end
            return low
        end
        for _,speed in ipairs({2,4}) do
            for _,steps in ipairs({1,2,3}) do
                local at,touched,err,bars=26,nil,nil,nil
                local heading,origin,expected,measured,shown
                local flashed=false
                local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),330,function(i,b,st)
                    local k=st.took_off and i-st.took_off
                    local forward=M.turn(M.normalized(b.orientation),{0,0,1})
                    heading=math.deg(math.atan2(-forward[1],forward[3]))
                    if k==at+steps and steps==3 then origin=heading end
                    if k==at then touched=bottom(b)+.01 end
                    touch_y=k and k>=at and k<at+steps and touched or nil
                    return {left_x=i>=120 and (not k or k<at+steps+2) and 1 or 0,r3=i>=120 and i<126,a=i<100 and along(b)<speed}
                end,function(i,b,out,w,st)
                    local k=st.took_off and i-st.took_off
                    if k==0 then origin=heading end
                    local flight=out.air_tricks and out.air_tricks.last_flight
                    if flight and flight.number==2 and not expected then
                        expected,measured=heading-origin,flight.spin_degrees
                    end
                    if out.spin_notice then
                        if not expected then flashed=true else shown=out.spin_notice end
                    end
                    if k==at+1 then bars=(w.model or {}).requested_front_steer_angle end
                    if k==95 then err=line_err(b) end
                end)
                touch_y=nil
                check(not st.stop and err and err<10,
                    string.format("touched down %d steps mid-turn at %d m/s, the bike ends %.1f degrees off its line: %s",steps,speed,err or -1,tostring(st.stop)))
                check(expected and measured and math.abs(expected-measured)<1,
                    "only a touch longer than two steps starts a new heading measurement")
                check(flashed==(steps==3) and shown==string.format("Spin  %d deg right",math.round(measured)),
                    "a brief touch shows one final angle without a partial flash")
                if steps>=2 then
                    check(bars and math.abs(bars)>.1,string.format("and on its second step down the bars are at %.2f, as the stick asks",bars or 0))
                end
            end
        end
    end)
    case(function() -- Three steps of contact interrupt a spin, then the held stick keeps turning.
        local touch_y=nil
        local function ground(from,to) if touch_y then return hit(from,to,touch_y,{0,1,0}) end return flat(from,to) end
        local function bottom(b)
            local low=math.huge
            for _,hub in ipairs({World.front_hub,World.rear_hub}) do
                low=math.min(low,M.add(b.center_of_mass,M.turn(M.normalized(b.orientation),hub))[2]-World.wheel_radius)
            end
            return low
        end
        local function heading(b) local f=M.turn(M.normalized(b.orientation),{0,0,1}) return math.deg(math.atan2(f[1],f[3])) end
        for _,row in ipairs({{2,22},{2,26},{4,22},{4,26},{7.5,22}}) do
            local speed,at=row[1],row[2]
            local touched,last,head,final,resumed=nil,nil,0,nil,false
            local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),330,function(i,b,st)
                local k=st.took_off and i-st.took_off
                if k==at then touched=bottom(b)+.01 end
                touch_y=k and k>=at and k<at+3 and touched or nil
                return {left_x=i>=120 and (not k or k<75) and 1 or 0,r3=i>=120 and i<126,a=i<100 and along(b)<speed}
            end,function(i,b,out,w,st)
                local now=heading(b) if st.took_off and last then head+=(now-last+180)%360-180 end last=now
                if st.took_off and i>=st.took_off+at+3 and (w.model or {}).air_turn_active then resumed=true end
                if st.took_off and i-st.took_off==95 then final=head end
            end)
            touch_y=nil
            check(not st.stop and resumed and final and final<-90 and final>-240,
                string.format("three steps of contact %d steps into a spin at %.1f m/s, the bike ends %.1f degrees round: %s",
                    at,speed,final and math.abs(final) or -1,tostring(st.stop)))
        end
    end)
    case(function() -- Down a hill the ground falls away under a hop, and full lock at the pop still lands the 180.
        -- Timed on the height it left, the hop down 6 percent was seen landing in 0.62 s, too soon for a 180, and
        -- did not turn at all; on the hill's slope it lands 179.1 degrees round.
        local grade=-.06
        local b=World.place(World.terrain.flat(),{speed=4})
        local a=-math.atan(grade)
        b.orientation={math.sin(a/2),0,0,math.cos(a/2)}
        b.linear_velocity=M.mul(M.turn(b.orientation,{0,0,1}),4)
        b.center_of_mass[2]=b.center_of_mass[2]/math.cos(a)
        local st=ride(profile(function(z) return grade*z end,function() return grade end),b,330,function(i,b,st)
            return {left_x=i>=120 and not st.landed and 1 or 0,r3=i>=120 and i<126,a=i<100 and along(b)<4}
        end)
        check(not st.stop and st.landed and st.turn_land<=-170 and st.turn_land>=-190 and math.abs(st.rate_land)<.5,
            string.format("full lock through a hop down a 6 percent hill lands %.1f degrees round turning %.2f rad/s: %s",
                st.turn_land or 0,st.rate_land or 0,tostring(st.stop)))
    end)
    case(function() -- Stopped with the nose against a wall, the stick across and a hop turn the bike round, and it rides away.
        -- Pushed as the rider pops, or held across first: stopped there is no corner for it to be steering through.
        for _,first in ipairs({false,true}) do
            local phase,k,stopped="approach",nil,nil
            local st=ride(face(NOSE+.6),World.place(World.terrain.flat(),{speed=1.2}),600,function(i,b,st)
                if phase=="approach" then
                    if i>20 and math.abs(along(b))<.02 then phase,stopped="wait",i end
                    return {}
                elseif phase=="wait" then
                    if not first then phase,k="hop",i+10 return {} end
                    if i>=stopped+60 then phase,k="hop",i end
                    return {left_x=1}
                elseif phase=="hop" then
                    if st.landed and i>st.landed+30 then phase="ride" end
                    return {left_x=(first or i>=k) and not st.landed and 1 or 0,r3=i>=k and i<k+6}
                end
                return {a=true}
            end)
            local how=first and "held across a second first" or "pushed as it pops"
            check(phase=="ride" and not st.stop and st.turn_land and st.turn_land<=-170 and st.turn_land>=-190,
                string.format("at the wall, the stick %s, one hop turns the bike %.1f degrees: %s %s",how,st.turn_land or 0,phase,tostring(st.stop)))
            check(along(st.b)>5,string.format("and it rides away from the wall at %.2f m/s",along(st.b)))
        end
    end)
    case(function() -- Off a quarter pipe a short push stops earlier than a long one.
        -- The wheel rays point down. On the steepest part of the wall they can miss the
        -- back tyre, so those rows check rotation up to contact only.
        local radius,top,start,deck=2,math.rad(80),3,5
        local zt,yt=start+radius*math.sin(top),radius*(1-math.cos(top))
        local function height(z)
            if z<=start then return 0 end
            if z<=zt then local d=z-start return radius-math.sqrt(radius*radius-d*d) end
            return math.min(yt+math.tan(top)*(z-zt),deck)
        end
        local function slope(z)
            if z<=start then return 0 end
            if z<=zt then local d=z-start return d/math.sqrt(radius*radius-d*d) end
            if yt+math.tan(top)*(z-zt)>=deck then return 0 end
            return math.tan(top)
        end
        for _,row in ipairs({{4,140},{4,1000},{5,140},{5,1000},{6,140},{6,1000},{6.5,120},{6.5,140},{6.5,160},{6.5,1000},
            {7.5,140},{7.5,1000}}) do
            local speed,let=row[1],row[2]
            local fired,after=nil,nil
            local st=ride(profile(height,slope),World.place(World.terrain.flat(),{speed=speed}),300,function(i,b,st)
                local pitch=math.deg(math.asin(math.clamp(M.turn(M.normalized(b.orientation),{0,0,1})[2],-1,1)))
                if not fired and pitch>35 and along(b)<1.2 then fired=i end
                if fired and i-fired<80 then return {left_x=(not st.landed and math.abs(st.turn)<let) and 1 or 0,r3=i-fired<6} end
                return {}
            end,function(i,b,out,w,st) if st.landed and not after and i>=st.landed+30 then after=along(b) end end)
            local how=let<1000 and string.format("let go %d degrees round",let) or "held to the landing"
            local turn=-(st.turn_land or 0)
            if let==1000 then
                local target=({[4]=145,[5]=165,[6]=200,[6.5]=265,[7.5]=250})[speed]
                check(fired and touched(st) and math.abs(turn-target)<15,
                    string.format("at %.1f m/s the held spin lands %.1f degrees round",speed,turn))
            else
                check(fired and touched(st) and turn>=let and turn<let+46,
                    string.format("at %.1f m/s, %s, lands %.1f degrees round",speed,how,turn))
            end
            if speed<6.5 or speed==6.5 and let==140 then
                check(not st.stop and after and after>2.5,string.format("and rides down the wall forward at %.2f m/s: %s",after or 0,tostring(st.stop)))
            elseif speed==7.5 then
                check(math.abs(st.rate_land)<.5,string.format("and lands turning %.2f rad/s",st.rate_land))
            end
        end
    end)
    case(function() -- The stick makes no fall the same ride with no stick does not, let go early or held past the landing.
        -- Each of these went over with the stick and rides on with none. Off a 15 degree, 0.5 m kicker at 7 m/s, full
        -- lock from 0.2 s before the pop and let go 8 steps after it: the carve rolled the bike at 1.5 rad/s as it
        -- left, the roll went on to 30 degrees, the turn's yaw about that rolled up turned it into pitch, the nose
        -- rose from 13 to 46 degrees, and the bike landed on its back wheel at 60 and went over backwards. The rider
        -- now levels the bike's sides to the ground while it turns (forces.lua AIR_TURN_LEVEL): the roll stops at 15
        -- and it lands 23 degrees nose up. Off a 25 degree, 0.5 m one at 7.5 m/s with 0.9 or all of the stick from
        -- 0.4 s before the pop, too early for the turn to arm, the bike carves into the hop and lands 47 degrees round,
        -- nose up. The bars, held straight through that flight, came back to the stick on landing and it went over 57
        -- steps later; now they stay where the stick has them unless the turn has the bike. All of the stick there
        -- also leaned it for its yaw as the front came down, and it went over 55 steps after landing; now that lean
        -- waits while the front wheel is within LEAN_FRONT_SECONDS of the ground. Off a 35 degree one at 3 m/s, full
        -- lock from 0.2 s before the pop and held, the 180 lands rolling back down the face; the bars came back to the
        -- full lock still held from the turn and it went over 154 steps later. After a turn that lands on its line
        -- the bars now stay straight for half a second while the stick stays where it was (forces.lua turn_landed,
        -- TURN_LANDED_SECONDS), and by then the bike has settled on its wheels and rides on as the full lock carves
        -- it away; onto a 25 cm box at 7 m/s, full lock pushed 6 steps after the pop lands 139 degrees round, off its
        -- line, and went over with them straight. A 180 onto a 35 cm box at 7 m/s, the stick held, lands 160 degrees
        -- round, short of its line, and went over 89 steps later; levelled in the air it rides on. A manual hop's 180
        -- at 7 m/s, the stick held, went over 66 steps after landing; levelled and with the bars straight it leans
        -- 6.5 degrees at most in the half second after the landing, against 26 with the bars back on the stick from
        -- the landing and 33 not levelled, and then leans 25.7 into the carve the full lock makes, as the shipped bike
        -- leans 25.5 carving at full lock on the flat at 7 m/s. Off a 25 degree, 0.5 m kicker at 6 m/s, 0.8 of the
        -- stick from 0.2 s before a pop 0.05 s before the lip and let go 8 steps after it, the levelled bike came down
        -- 42 degrees nose up, the approach brake on its back wheel pitched it to 57 by the touch, and it went over
        -- backwards; that wheel is not braked now (forces.lua past_wheel). {ground, the mark the rider pops for (m
        -- along), lead (s), m/s, stick, steps before the pop it goes across (less than 0: after it), steps after the
        -- pop it is let go (nil: held for the rest of the ride), the right stick for a manual hop popped at step 120,
        -- where}
        local k15,lip15=kicker(15,.5) local k25,lip25=kicker(25,.5) local k35,lip35=kicker(35,.5)
        local function box(top) return profile(function(z) return (z>=8 and z<=14) and top or 0 end,function() return 0 end) end
        local rows={{k15,lip15,.15,7,1,12,8,nil,"off a 15 degree kicker"},{k25,lip25,.1,7.5,.9,24,nil,nil,"off a 25 degree kicker"},
            {k25,lip25,.1,7.5,1,24,nil,nil,"off a 25 degree kicker"},{k35,lip35,.1,3,1,12,nil,nil,"off a 35 degree kicker"},
            {box(.25),8,.3,7,1,-6,nil,nil,"onto a 25 cm box"},{box(.35),8,.3,7,1,12,nil,nil,"onto a 35 cm box"},
            {flat,0,0,7,1,0,nil,-.75,"in a manual hop"},{k25,lip25,.05,6,.8,12,8,nil,"off a 25 degree kicker"}}
        for _,row in ipairs(rows) do
            local ground,mark,lead,speed,amount,early,letgo,manual,where=row[1],row[2],row[3],row[4],row[5],row[6],row[7],row[8],row[9]
            for _,stick in ipairs({0,amount}) do
                local pop,from=manual and 120,manual and 120
                local lean=0
                local st=ride(ground,World.place(World.terrain.flat(),{speed=speed}),400,function(i,b,st)
                    if not pop and b.center_of_mass[3]+NOSE>=mark-speed*lead then pop=i end
                    if not from and (early<0 and pop and i>=pop-early or early>=0 and b.center_of_mass[3]+NOSE>=mark-speed*(lead+early*h)) then from=i end
                    local on=from and i>=from and not (letgo and pop and i>=pop+letgo)
                    return {left_x=on and stick or 0,r3=pop and i>=pop and i<pop+6,right_y=manual and i>=60 and i<119 and manual or 0,
                        a=(manual and i<50 or not manual and not pop) and along(b)<speed}
                end,function(i,b,out,w,st) if st.landed and i<=st.landed+30 then lean=math.max(lean,tilt(b)) end end)
                local what=string.format("%.2f of the stick %s at %.1f m/s from %d steps %s the pop%s",stick,where,speed,math.abs(early),
                    early<0 and "after" or "before",letgo and ", let go "..letgo.." steps after it," or ", held,")
                check(not st.stop and st.landed~=nil,string.format("%s rides on: %s",what,tostring(st.stop)))
                if manual and stick>0 then check(lean<15,string.format("%s leans %.1f degrees at most in the half second after the landing",what,lean)) end
            end
        end
    end)
    case(function() -- R3 just before a nose-first landing does nothing, as before slice 2's early hop.
        -- Off a 35 degree, 0.5 m kicker at 6 m/s with no pop the bike takes off on step 79 and comes down on step 103,
        -- 39 degrees nose down on its front wheel alone. R3 pressed on steps 98 to 103 (up to 0.10 s before the touch)
        -- was sent there as an early hop (input.lua hop_early_seconds) and threw the bike over the bars: tilt 155.4
        -- degrees, the Ride stop. On the front wheel alone it is dropped (ride_runtime.lua front_only).
        local ground=kicker(35,.5)
        for press=98,103 do
            local hopped=false
            local st=ride(ground,World.place(World.terrain.flat(),{speed=6}),200,function(i,b,st)
                return {r3=i>=press and i<press+3,a=not st.took_off and along(b)<6}
            end,function(i,b,out,w) local c=w.by_serial[w.serial] if c and c.impulse then hopped=true end end)
            check(not st.stop and st.landed and not hopped,
                string.format("R3 on step %d, off the 35 degree kicker at 6 m/s: no hop, rides on: %s",press,tostring(st.stop)))
        end
    end)
    case(function() -- Stalled on a kicker's face with full lock, the bike rolls back down it as it did before the nose-up lean.
        -- No hop: full lock as the nose comes within a twentieth of a second of a 35 degree, 1.3 m kicker's lip at
        -- 5 m/s, held until the bike is off the kicker. It stops on the face and rolls back down, and at the foot its
        -- back wheel reaches the flat with the front still up the face. The lean that follows the yaw on the back wheel
        -- (forces.lua LEAN_NOSE_UP) is for a bike rolling forward: rolling back it turned the bike 244.5 degrees and
        -- it came off the kicker 55.6 off its line. Now 188.1 and 6.5, as before that lean.
        local ground,lip=kicker(35,1.3)
        local pop,err
        local st=ride(ground,World.place(World.terrain.flat(),{speed=5}),400,function(i,b,st)
            if not pop and b.center_of_mass[3]+NOSE>=lip-5*.05 then pop=i end
            return {left_x=pop and not st.landed and 1 or 0,a=not pop and along(b)<5}
        end,function(i,b,out,w,st) if st.landed==i then err=line_err(b) end end)
        check(not st.stop and st.landed and err and err<15,string.format("stalled with full lock the bike comes off the kicker %.1f degrees round, %.1f off its line: %s",
            st.turn_land or 0,err or -1,tostring(st.stop)))
    end)
    case(function() -- Rolling backward: the cranks go round with the rear wheel, A brakes the roll, B stops it, the bars hold.
        local function back(speed,pad,count)
            local moves,against,prev,least,turned=0,0,nil,0,0
            local st=ride(flat,World.place(World.terrain.flat(),{speed=-speed}),count or 300,pad,function(i,b,out,w,st)
                local pose=out.presentation_pose
                if i>20 then least=math.min(least,along(b)) end
                if pose and prev then
                    local d=(math.deg(pose.crank_phase-prev)+180)%360-180
                    local rear=w.model and w.model.wheels and w.model.wheels[2] and w.model.wheels[2].angular_speed or 0
                    if math.abs(d)>1e-6 then moves+=1 if d*rear<0 then against+=1 end end
                    turned+=math.abs(d)
                end
                if pose then prev=pose.crank_phase end
            end)
            st.moves,st.against,st.least,st.turned=moves,against,least,turned
            return st
        end
        -- Standing still the cranks come level once, 52 degrees, and stay there. The wheel creeps a few hundredths
        -- of a degree, backward and forward: when the cranks had to be exactly level on it they spun backward 972
        -- degrees in 10 s, against the wheel on all but a few steps (CRANK_LEVEL_SLACK).
        local still=back(0,function() return {} end,600)
        check(not still.stop and still.turned<90,string.format("standing 10 s the cranks turn %.1f degrees",still.turned))
        -- A freewheel: a rear wheel turning backward takes the cranks round backward. Before, they stood still.
        local coast=back(4,function() return {} end)
        check(not coast.stop and coast.moves>250 and coast.against==0,
            string.format("coasting backward the drawn cranks turn with the wheel on %d steps, against it on %d",coast.moves,coast.against))
        -- A pushes forward: it slows the backward roll and then rides forward, never driving the bike backward.
        local pedal=back(4,function(i) return {a=i>20} end)
        check(not pedal.stop and pedal.least>=-3.75 and along(pedal.b)>3 and pedal.against==0,
            string.format("A rolling backward brakes from %.2f and rides forward at %.2f m/s",pedal.least,along(pedal.b)))
        local brake=back(4,function(i) return {b=i>20} end)
        check(not brake.stop and math.abs(along(brake.b))<.05,string.format("B rolling backward stops the bike: %.3f m/s",along(brake.b)))
        -- The bars steer the wheel that trails: full lock rolling backward at 6 m/s turns the bike and it stays up.
        local steered=back(6,function(i) return {left_x=i>20 and 1 or 0} end)
        check(not steered.stop and steered.max_tilt<35 and along(steered.b)<-4,
            string.format("full lock rolling backward at 6 m/s leans at most %.1f degrees and rolls on at %.2f m/s",
                steered.max_tilt,along(steered.b)))
        -- A 180 hop from rolling backward brings the rider round to riding forward, lined up. The turn is counted
        -- from the line the flight began on, here the half turn: counted from straight ahead, the 180 back to it was
        -- taken for a 360 that wanted turn to spare, and at 6 m/s the bike did not turn at all; and the hold a light
        -- stick keeps on its first line took the last 21 degrees at 2 to 4 m/s, and the bike landed 177.3 round.
        for _,speed in ipairs({2,4,6}) do
            local round=back(speed,function(i,b,st) return {left_x=i>=30 and not st.landed and 1 or 0,r3=i>=30 and i<36} end)
            check(not round.stop and round.turn_land and math.abs(round.turn_land+180)<1 and along(round.b)>1,
                string.format("a 180 hop rolling backward at %d m/s turns %.1f degrees and rides on forward at %.2f m/s",
                    speed,round.turn_land or 0,along(round.b)))
        end
    end)
    case(function() -- Hit a wall in the air mid-turn, the rider lets go of the turn: no turn and no stopping of one in the crash.
        -- Ride tells the kernel (force control crash): sent only the stick in the middle, the kernel would brake the
        -- turn as a let go does.
        for _,speed in ipairs({5,7}) do
            local turning,crashing,during=false,0,0
            local st=ride(face(NOSE+2.5+speed*.1),World.place(World.terrain.flat(),{speed=speed}),200,function(i,b,st)
                return {left_x=i>=10 and not st.landed and 1 or 0,r3=i>=10 and i<16}
            end,function(i,b,out,w)
                local m,c=w.model or {},w.controls or {}
                if m.balance_support_mask~=0 then return end
                if c.crash then
                    crashing+=1
                    if m.air_turn_active or m.air_turn_couple~=0 then during+=1 end
                elseif m.air_turn_active then turning=true end
            end)
            check(turning and crashing>0 and during==0 and st.stop and st.stop:match("^hit something"),
                string.format("at %d m/s the bike was turning (%s), and of %d crash steps in the air %d turned it: %s",
                    speed,tostring(turning),crashing,during,tostring(st.stop)))
        end
    end)
    case(function() -- loop2 in game: the VM stopped at 64 MB after four rides, every Ride of the launch kept.
        -- Luau's weak keys are not ephemerons, and a Ride's api leads back to the Core that holds the Ride.
        -- A full collection has run once a table nothing holds is gone, made in its own call (a register of the running
        -- function stays marked until it is reused).
        local function collected()
            local sentinel=setmetatable({},{__mode="v"})
            local function plant() sentinel[1]={} end
            plant()
            local ring={}
            for i=1,4000000 do ring[i%64+1]={i,i,i,i};if sentinel[1]==nil then return true end end
            return false
        end
        local probe=setmetatable({},{__mode="v"})
        local function make()
            local api={}
            local ride=Ride.new(api,{mapping=Mapping.new(),contact=Contact},{})
            api.owner=ride
            check(ride:status().phase=="stopped","a Ride on a stand-in api stops at once")
            probe[1]=ride
        end
        make()
        check(collected() and collected(),"the collector ran twice")
        check(probe[1]==nil,"a Ride nothing holds is collected, though its api leads back to it")
    end)
    case(function() -- A command every other step: the bike still balances, and A and B still do what they do.
        -- This harness's own receipts stay queued a step, so Ride sends a command every other step (native_inbox_queued)
        -- and each acts for one step in two; w.prompt sends one every step. In game t14 (2026-11-14) the third ride ran
        -- every other step from its mount: the bike rolled over hands off at 0.466 a second, from standing through
        -- 0.64 m/s, and the ride ended at 89 degrees 13.6 s after the mount. Here, before command_steps, a bike set
        -- down 1 degree over rolled on at 0.47 a second at rest and 0.62 at 6 m/s, and from rest to 7 m/s the ride
        -- ended in 9.4 to 7.0 s.
        local function ride(prompt,speed,pad,count)
            local w=harness(flat)
            w.prompt=prompt
            local b=World.place(World.terrain.flat(),{speed=speed})
            -- Rolled 1 degree about the line through the hubs, so both tyres stay on the ground.
            local hub=M.add(b.center_of_mass,World.rear_hub)
            b.orientation=roll_of(math.rad(1))
            b.center_of_mass=M.add(hub,M.turn(b.orientation,M.mul(World.rear_hub,-1)))
            -- The pad rests for half a second first, as it must before Ride takes a button from it.
            w.set({})
            local out,most
            for step=1,30+count do
                if step==31 then w.set(pad) end
                out,b=w.ride_step(b)
                if out.stop_requested then return out,b,90 end
                local left=M.turn(M.normalized(b.orientation),{1,0,0})
                if step>150 then most=math.max(most or 0,math.abs(math.deg(math.asin(math.clamp(left[2],-1,1))))) end
            end
            return out,b,most
        end
        for _,speed in ipairs({0,.4,1.5,3,6}) do
            local what=string.format("hands off from %.1f m/s, 1 degree over",speed)
            local out,_,most=ride(false,speed,{},600)
            check(not out.stop_requested,what..": the ride goes on: "..tostring(out.issue))
            check(out.backpressure_steps>=305 and out.submitted<=325,what..": a command went every other step: "..tostring(out.submitted))
            check(most<.05,string.format("%s: upright from 2.5 s on, %.3f degrees at most",what,most))
            out,_,most=ride(true,speed,{},600)
            check(not out.stop_requested and out.backpressure_steps==0 and most<.05,string.format("%s, a command every step: %.3f degrees at most",what,most))
        end
        -- A for a second from rest, and B from 5 m/s for half a second: within a twentieth of a command every step.
        local _,every=ride(true,0,{a=true},60)
        local _,other=ride(false,0,{a=true},60)
        check(every.linear_velocity[3]>2 and math.abs(other.linear_velocity[3]/every.linear_velocity[3]-1)<.05,
            string.format("A gives %.2f m/s in a second every other step, %.2f every step",other.linear_velocity[3],every.linear_velocity[3]))
        _,every=ride(true,5,{b=true},30)
        _,other=ride(false,5,{b=true},30)
        check(every.linear_velocity[3]<4 and math.abs(other.linear_velocity[3]-every.linear_velocity[3])<.25,
            string.format("B leaves %.2f m/s after half a second every other step, %.2f every step",other.linear_velocity[3],every.linear_velocity[3]))
        -- Full lock for 3 s at 5 m/s: the corner leans as far as with a command every step, to 3 degrees. Before
        -- command_steps the bike fell 1.8 s into this turn. In game, trial t19 showed one full-lock turn in a ride
        -- that ran every other step, 1.5 s from 2.98 m/s up a rise; for a turn at 5 m/s this harness is all there is.
        local turned,_,lean=ride(true,5,{left_x=1},180)
        local turned_other,_,lean_other=ride(false,5,{left_x=1},180)
        check(not turned.stop_requested and not turned_other.stop_requested and lean>15 and lean<30 and math.abs(lean_other-lean)<3,
            string.format("full lock at 5 m/s leans %.1f degrees every other step, %.1f every step: %s",lean_other,lean,tostring(turned_other.issue)))
        -- A manual, the stick back .53 for 2 s at 4 m/s: on its rear wheel alone the rider's couple counts for both
        -- steps as well, and the nose comes up as far as with a command every step. Before command_steps the front
        -- did not lift at all; with the couple taken once on the rear wheel only it stops well short. Harness only.
        local function nose_up(b) return math.deg(math.asin(math.clamp(M.turn(M.normalized(b.orientation),{0,0,1})[2],-1,1))) end
        local manual,held=ride(true,4,{right_y=-.53},120)
        local manual_other,held_other=ride(false,4,{right_y=-.53},120)
        check(not manual.stop_requested and not manual_other.stop_requested and nose_up(held)>20 and math.abs(nose_up(held_other)-nose_up(held))<2,
            string.format("a manual holds the nose %.1f degrees up every other step, %.1f every step: %s",nose_up(held_other),nose_up(held),tostring(manual_other.issue)))
    end)
    case(function() -- A hit with a command every other step: the bike goes over the bars as it does with a command every step.
        -- A wall across the road 6 m ahead of the front tyre, and a body the packets move: Ride's own stop at the
        -- face is the hit. With a command every step the 1900 N*m crash torque acts every step against what the
        -- tyres answer with (up to 1707 N*m here), and the bike is past 75 degrees 25 steps after a hit at 7.4 m/s.
        -- Every other step the kernel's answer came for both steps (kept to ForceStage's 2000 N*m) and the crash
        -- torque for one: the nose stopped at 28 degrees and the ride ended on the 60-step limit, at every speed
        -- from 4.5 to 11 m/s. Now the crash torque is for both steps too. Harness only: a hit with the crash torque
        -- taken twice has not been tried in the game.
        local function crash(prompt,speed,pad)
            local w=harness(face(NOSE+6))
            w.prompt=prompt
            local b=World.place(World.terrain.flat(),{speed=speed})
            w.set({})
            -- began: the first step Ride tells the kernel of the crash. pitch[k]: nose down, k steps after it.
            -- doubled: crash commands that stand for two steps. refused: crash steps Ride previewed and did not send.
            -- most: the largest torque a crash command carried.
            local r={pitch={},doubled=0,refused=0,most=0}
            for step=1,300 do
                if step==31 and pad then w.set(pad) end
                local sent=#w.submits
                w.controls=nil
                local out
                out,b=w.ride_step(b)
                if w.controls and w.controls.crash then
                    r.began=r.began or step
                    if #w.submits>sent then
                        local torque=w.submits[#w.submits].torque
                        r.most=math.max(r.most,math.sqrt(torque.x*torque.x+torque.y*torque.y+torque.z*torque.z))
                        if w.controls.command_steps==2 then r.doubled+=1 end
                    else
                        r.refused+=1
                    end
                end
                local pitch=math.deg(math.asin(math.clamp(-M.turn(M.normalized(b.orientation),{0,0,1})[2],-1,1)))
                if r.began then r.pitch[step-r.began]=pitch end
                if out.stop_requested then
                    r.took,r.over,r.issue=step-(r.began or step),pitch,out.issue
                    return r
                end
            end
            r.issue="the ride went on"
            return r
        end
        local function over(r) return r.took~=nil and r.over>75 and string.match(r.issue,"^hit something at %d+%.%d m/s$")~=nil end
        for _,row in ipairs({{5,38},{7.4,25}}) do
            local speed,took=row[1],row[2]
            local every,other=crash(true,speed),crash(false,speed)
            local what=string.format("a wall at %.1f m/s",speed)
            check(over(every) and every.took==took and every.doubled==0 and every.refused==0 and every.most<=1910,
                string.format("%s, a command every step: over the bars in %d steps, as it was: %s after %s steps at %.1f degrees, |T| %.0f",
                    what,took,tostring(every.issue),tostring(every.took),every.over or 0/0,every.most))
            check(over(other) and other.doubled>=10 and other.refused==0,
                string.format("%s, every other step: the bike goes over the bars: %s after %s steps at %.1f degrees, %d refused",
                    what,tostring(other.issue),tostring(other.took),other.over or 0/0,other.refused))
            check(math.abs(other.took-every.took)<=3,
                string.format("%s: over in %d steps every other step, %d every step",what,other.took,every.took))
            for _,k in ipairs({6,12,18}) do
                check(math.abs(other.pitch[k]-every.pitch[k])<=12,
                    string.format("%s: %d steps into the hit the nose is %.1f degrees down every other step, %.1f every step",
                        what,k,other.pitch[k],every.pitch[k]))
            end
            check(other.most>3700 and other.most<=4000,string.format("%s: both steps' crash torque fits the packet: %.0f N*m",what,other.most))
        end
        -- A hit from a manual, the stick back .6: letting the manual go the kernel's own torque brings the nose down
        -- as well, 2000 N*m of the 4000 a packet may carry, and with both steps' crash torque on top Ride's packet
        -- refused the whole command, once or twice in every such hit from 4.5 to 10 m/s. Kept to the room the
        -- kernel's torque leaves, no command is refused and the bike goes over as it does with a command every step.
        local every,other=crash(true,7.4,{right_y=-.6}),crash(false,7.4,{right_y=-.6})
        check(over(every) and every.refused==0 and every.pitch[0]<-8 and over(other) and other.pitch[0]<-8,
            string.format("a wall at 7.4 m/s met in a manual, the nose %.1f and %.1f degrees up: both go over: %s, %s",
                -(every.pitch[0] or 0/0),-(other.pitch[0] or 0/0),tostring(every.issue),tostring(other.issue)))
        check(other.refused==0 and other.most>3900 and other.most<=4000,
            string.format("from a manual every other step no command is refused: %d, the most torque %.0f N*m",other.refused,other.most))
        check(math.abs(other.took-every.took)<=3,
            string.format("from a manual: over in %d steps every other step, %d every step",other.took,every.took))
    end)
    case(function() -- The steps a command stands for: two only when the last accepted command was made exactly two samples back.
        -- Ride's force control command_steps, read as Ride sends it to ForceStage, on a posed bike on flat ground.
        -- w.queued keeps a command's receipt queued that many samples after its own, each of which sends no command.
        local w=harness(flat)
        -- One tick, the body `jump` steps on: the steps its command stands for, or nil when no command was accepted.
        local function tick(jump)
            for _=2,jump or 1 do w.unseen(level()) end
            local sent=#w.submits
            w.controls=nil
            local out=w.step(level())
            check(not out.stop_requested,"the posed ride goes on: "..tostring(out.issue))
            return #w.submits>sent and w.controls.command_steps or nil,out
        end
        -- Each row is the samples its command's receipt stays queued for. The first four go every step, the next
        -- three every other step, as the game's half-rate rides run; two samples without a command, or three, are a
        -- hitch and not that cadence.
        local before
        for i,without in ipairs({0,0,0,1,1,1,2,1,3,1,0}) do
            w.queued=without
            local steps,out=tick()
            local want=before==1 and 2 or 1
            check(steps==want and out.submitted==i,string.format("command %d, %s, stands for %d: %s",i,
                before and "the last "..(before+1).." back" or "the ride's first",want,tostring(steps)))
            for _=1,without do
                steps,out=tick()
                check(steps==nil and w.controls==nil and out.backpressure=="native_inbox_queued",
                    "a queued receipt sends no command: "..tostring(out.backpressure))
            end
            before=without
        end
        -- A command the SDK refused acted on nothing, so it is not the last one: the next stands for its step too.
        w.refuse_submit=true
        local steps,out=tick()
        check(steps==nil and out.backpressure=="core_receipt_capacity" and w.controls.command_steps==1 and out.submitted==11,
            "a refused command is no command: "..tostring(out.backpressure))
        steps=tick()
        check(steps==2,"the command after a refused one stands for two: "..tostring(steps))
        -- A tick that saw two body steps left one without a command as well (the game trial showed no such tick);
        -- one that saw three is a hitch.
        steps=tick(2)
        check(steps==2,"a command two samples after the last, the tick having seen both, stands for two: "..tostring(steps))
        steps=tick(3)
        check(steps==1,"and three samples after it, for one: "..tostring(steps))
        steps,out=tick()
        check(steps==1 and out.submitted==15 and out.backpressure_steps==11,
            string.format("then every step again, one: %s, %d commands and %d samples without",tostring(steps),out.submitted,out.backpressure_steps))
        -- Five samples and more are a hitch however long: by a receipt queued four samples, by a tick that saw five
        -- or six body steps, and by one that saw 64, the most Ride rides through (one more ends the ride).
        w.queued=4
        steps=tick()
        check(steps==1,"the command before a long wait stands for one: "..tostring(steps))
        for _=1,4 do
            steps,out=tick()
            check(steps==nil and out.backpressure=="native_inbox_queued","a queued receipt sends no command: "..tostring(out.backpressure))
        end
        w.queued=0
        steps=tick()
        check(steps==1,"five samples after the last command, four ticks having sent none, stands for one: "..tostring(steps))
        for _,jump in ipairs({5,6,64}) do
            steps=tick(jump)
            check(steps==1,string.format("%d samples after the last command, one tick having seen them all, stands for one: %s",jump,tostring(steps)))
        end
        -- 65 samples back is past what Ride measures between two commands (64): not two either.
        w.queued=1
        steps=tick()
        check(steps==1,"a command a sample after the last stands for one: "..tostring(steps))
        steps,out=tick()
        check(steps==nil and out.backpressure=="native_inbox_queued","its receipt is queued a sample: "..tostring(out.backpressure))
        w.queued=0
        steps,out=tick(64)
        check(steps==1 and out.submitted==22,string.format("65 samples after the last command stands for one: %s, %d commands",tostring(steps),out.submitted))
    end)
    -- Rides on the SDK's own inbox (harness sdk, w.frame). FULL is a frame of a ride at full rate: the synchronizer's
    -- calls come before the tick as well as after it. AFTER is a frame whose calls come only after the tick, the
    -- order game trial t19 (2026-11-14) showed in the ride that went every other step. All of it is this file's
    -- model of the SDK, written from its header. The game has since run steady rides on an inbox of two (trials
    -- t21 and t22, the same day): hands off, A, full lock and B, with a command on every step in both orders,
    -- and in four rides of ten every command after the first behind a queued one (counted up to each ride's last
    -- log line of 120 steps), three of them logged in the AFTER order. In a ride that sends behind a queued
    -- command, the manual, hop, trick and wall of the cases below, their frames out of step and their expiries
    -- have not happened in the game. Two of the ten rides did end on a hit (5.2 and 4.8 m/s), both rides that
    -- sent nothing behind a queued command.
    local FULL,AFTER="CSTS","CTS"
    -- One ride of o.frames frames from 0 m/s (or o.speed) on flat ground (or o.ground), on an inbox of o.depth.
    -- o.order: every frame's events, or a function of the frame's number giving them and, when it is not 16, the
    -- frame's wall time in ms. o.pads: {{frame,pad},...}, each pad set from its frame on. Returns r. r.out: the last
    -- tick's result. r.frames: frames run. r.bodies[frame]: the body the frame's tick read. r.steps[frame]: the
    -- command_steps of the frame's command, or false when its tick sent none. r.twos, r.unsent, r.impulses: commands
    -- that stood for two steps, ticks that sent none, commands with a hop. r.holds[reason]: ticks held back, by the
    -- reason Ride gave. r.told[frame]: what Ride's result said that frame of the score, the trick, the hop and the
    -- drawn bars, as one string.
    local function inbox_ride(o)
        local w=harness(o.ground or flat,{depth=o.depth,limits=o.limits})
        local b=World.place(World.terrain.flat(),{speed=o.speed or 0})
        w.set({})
        local r={w=w,bodies={},steps={},told={},twos=0,unsent=0,impulses=0,holds={}}
        for frame=1,o.frames do
            for _,row in ipairs(o.pads or {}) do if row[1]==frame then w.set(row[2]) end end
            local order,ms=o.order,nil
            if type(order)=="function" then order,ms=order(frame) end
            w.frame_ms=ms
            local sent=#w.submits
            w.controls=nil
            r.out,b=w.frame(order,b)
            r.frames,r.bodies[frame]=frame,b
            local score,hop,pose=r.out.mod_score or {},r.out.hop_disposition or {},r.out.presentation_pose or {}
            r.told[frame]=string.format("score %s/%s/%s/%s %s landing %s trick %s/%s hop %s/%s bars %.17g/%.17g",tostring(score.pending_score),
                tostring(score.banked_total),tostring(score.landed_combos),tostring(score.tricks),tostring(r.out.mod_score_issue),
                tostring(r.out.mod_landing_phase),tostring(r.out.model.barspin_issue),tostring(r.out.presentation_trick~=nil),
                tostring(hop.id),tostring(hop.disposition),pose.barspin or 0/0,pose.steer or 0/0)
            if #w.submits>sent then
                r.steps[frame]=w.controls.command_steps
                if w.controls.command_steps==2 then r.twos+=1 end
                if w.submits[#w.submits].impulse_id then r.impulses+=1 end
            else
                r.steps[frame]=false
                r.unsent+=1
                local why=tostring(r.out.backpressure)
                r.holds[why]=(r.holds[why] or 0)+1
            end
            if r.out.stop_requested then break end
        end
        return r
    end
    -- The same ride on the receipts this file had before the inbox (harness without sdk): a command every step with
    -- prompt, every other step without. Its bodies are the ones each step left, one step on from the one it read.
    local function plain_ride(prompt,frames,pads)
        local w=harness(flat)
        w.prompt=prompt
        local b=World.place(World.terrain.flat(),{})
        w.set({})
        local r={w=w,bodies={[1]=b},frames=frames}
        for frame=1,frames do
            for _,row in ipairs(pads) do if row[1]==frame then w.set(row[2]) end end
            r.out,b=w.ride_step(b)
            r.bodies[frame+1]=b
        end
        return r
    end
    -- Where two rides differ, or nil: the frames they ran, the body each frame's tick read, number for number, what
    -- Ride told of the score, trick, hop and bars each frame (inbox rides), and the packet sent from each sample.
    local function differ(a,b)
        if a.frames~=b.frames then return string.format("%d frames against %d",a.frames,b.frames) end
        for frame=1,a.frames do
            for _,name in ipairs({"center_of_mass","linear_velocity","angular_velocity","orientation"}) do
                for i,x in ipairs(a.bodies[frame][name]) do
                    local y=b.bodies[frame][name][i]
                    if x~=y then return string.format("frame %d: %s[%d] is %.17g against %.17g",frame,name,i,x,y) end
                end
            end
            if a.told and b.told and a.told[frame]~=b.told[frame] then
                return string.format("frame %d: Ride tells %s against %s",frame,tostring(a.told[frame]),tostring(b.told[frame]))
            end
        end
        for serial=1001,math.max(a.w.serial,b.w.serial) do
            local p,q=a.w.by_serial[serial],b.w.by_serial[serial]
            if (p==nil)~=(q==nil) then return string.format("sample %d: one ride sent a command and the other none",serial) end
            if p and (p.force~=q.force or p.torque~=q.torque or p.impulse~=q.impulse or p.impulse_id~=q.impulse_id) then
                return string.format("sample %d: the packets differ",serial)
            end
        end
        return nil
    end
    -- Commands the SDK took that were not produced while the clock read the step after their own sample. The last
    -- sample's has not had its step yet.
    local function misplaced(r)
        local count=0
        for serial,value in pairs(r.w.by_serial) do
            if serial<r.w.serial and r.w.produced[serial+1]~=value then count+=1 end
        end
        return count
    end
    -- Whether every receipt was acknowledged in the order its command was sent, none skipped: sequences run from 5001.
    local function in_order(w)
        for i,sequence in ipairs(w.acknowledged) do if tonumber(sequence)~=5000+i then return false end end
        return true
    end
    -- The ride of the cases below: hands off at rest for half a second, A for 2 s, a manual for 1 s, a hop, full
    -- lock for 1 s, B for half a second.
    local RIDE_PADS={{1,{}},{31,{a=true}},{151,{right_y=-.53}},{211,{}},{221,{r3=true}},{228,{}},{261,{left_x=1}},{321,{b=true}},{351,{}}}
    local RIDE_FRAMES=370
    case(function() -- Two commands in the SDK's inbox: a command on every step whichever way the frame runs, and the same ride.
        -- With an inbox of one, a ride whose synchronizer runs only after the tick sends a command every other step
        -- (the case below). With two, Ride sends each step's command behind the one still queued, the SDK produces
        -- each on the step after its own sample, and the ride is the one a full-rate ride has: the same packet from
        -- every sample and the same body at every step, to the last bit. What differs in Ride's result is only when
        -- it learns of it: a receipt reads applied one tick later (receipt, pending_commands and the metrics' applied
        -- counts), and sent_behind_queued counts the commands sent that way.
        local function nose(b) return math.deg(math.asin(math.clamp(M.turn(M.normalized(b.orientation),{0,0,1})[2],-1,1))) end
        local function yaw(b) local z=M.turn(M.normalized(b.orientation),{0,0,1}) return math.deg(math.atan2(z[1],z[3])) end
        local function every_step(what,r,behind,ended)
            local out,w=r.out,r.w
            local sent=ended and r.frames-1 or r.frames
            check(out.submitted==sent and out.backpressure_steps==0 and r.unsent==r.frames-sent,
                string.format("%s: a command went on every step: %d of %d, %d held back",what,out.submitted,sent,out.backpressure_steps))
            check(r.twos==0,string.format("%s: every command stands for one step: %d stood for two",what,r.twos))
            check(#w.refused==0,string.format("%s: the SDK refused nothing: %d (%s)",what,#w.refused,tostring(w.refused[1] and w.refused[1].why)))
            check(w.rows==2,string.format("%s: at most two receipts are held after a submit, of the ring's four: %d",what,w.rows))
            check(misplaced(r)==0,string.format("%s: each command was produced on the step after its sample: %d were not",what,misplaced(r)))
            check(w.receipt_reads==0 and in_order(w) and #w.acknowledged==sent-2,
                string.format("%s: every receipt was read by its sequence and acknowledged in order: %d unselected reads, %d acknowledged",
                    what,w.receipt_reads,#w.acknowledged))
            check(out.metrics.applied_delay_other==0 and out.metrics.applied_delay_one>=sent-2,
                string.format("%s: each was applied one step after its sample: %d, and %d otherwise",what,out.metrics.applied_delay_one,out.metrics.applied_delay_other))
            check(out.inbox_depth==2 and w.limit_reads==1,
                string.format("%s: Ride read the inbox's depth once, 2: %s in %d reads",what,tostring(out.inbox_depth),w.limit_reads))
            check(out.sent_behind_queued==behind,string.format("%s: %d commands went behind a queued one: %s",what,behind,tostring(out.sent_behind_queued)))
        end
        local after=inbox_ride({depth=2,order=AFTER,frames=RIDE_FRAMES,pads=RIDE_PADS})
        check(not after.out.stop_requested,"the ride whose synchronizer runs after the tick goes on: "..tostring(after.out.issue))
        every_step("synchronizer after the tick",after,RIDE_FRAMES-1)
        -- The ride did what the pad asked, so the comparison below is of a ride and not of a bike standing still.
        local b=after.bodies
        local lifted,top=0,0
        for frame=151,215 do lifted=math.max(lifted,nose(b[frame])) end
        for frame=221,260 do top=math.max(top,b[frame].center_of_mass[2]-b[220].center_of_mass[2]) end
        check(M.length(b[150].linear_velocity)>4 and lifted>20 and after.impulses==1 and top>.3
            and math.abs(yaw(b[320])-yaw(b[260]))>40 and M.length(b[350].linear_velocity)<M.length(b[320].linear_velocity)-1,
            string.format("it pedalled to %.2f m/s, lifted the nose %.1f degrees, hopped %.2f m with %d pop, turned %.1f degrees and braked %.2f to %.2f m/s",
                M.length(b[150].linear_velocity),lifted,top,after.impulses,yaw(b[320])-yaw(b[260]),M.length(b[320].linear_velocity),M.length(b[350].linear_velocity)))
        local full=inbox_ride({depth=2,order=FULL,frames=RIDE_FRAMES,pads=RIDE_PADS})
        check(not full.out.stop_requested,"the full-rate ride goes on: "..tostring(full.out.issue))
        every_step("full rate",full,0)
        check(differ(after,full)==nil,"the two orders give the same ride, packet for packet and step for step: "..tostring(differ(after,full)))
        -- An inbox of two changes nothing in a full-rate ride: the second place is never used.
        local one=inbox_ride({depth=1,order=FULL,frames=RIDE_FRAMES,pads=RIDE_PADS})
        check(one.out.inbox_depth==1 and one.out.sent_behind_queued==0 and #one.w.refused==0 and differ(full,one)==nil,
            "a full-rate ride is the same ride on an inbox of one: "..tostring(differ(full,one)))
        -- And it is the full-rate ride this file's own receipts have always given.
        local plain=plain_ride(true,RIDE_FRAMES,RIDE_PADS)
        check(differ(one,plain)==nil,"and the same as on the receipts written out here: "..tostring(differ(one,plain)))
        -- The order changing mid-ride, every 7 frames as the SDK's own frame simulation flips it, and every frame.
        for _,row in ipairs({{"flipped every 7 frames",function(frame) return (frame//7)%2==1 and FULL or AFTER end},
            {"flipped every frame",function(frame) return frame%2==1 and FULL or AFTER end}}) do
            local mixed=inbox_ride({depth=2,order=row[2],frames=RIDE_FRAMES,pads=RIDE_PADS})
            check(not mixed.out.stop_requested and mixed.out.backpressure_steps==0 and #mixed.w.refused==0 and mixed.w.rows==2
                and mixed.out.sent_behind_queued>150 and mixed.out.sent_behind_queued<220,
                string.format("%s: a command every step, %d of them behind a queued one: %s",row[1],mixed.out.sent_behind_queued,tostring(mixed.out.issue)))
            check(differ(mixed,full)==nil,row[1]..": the same ride: "..tostring(differ(mixed,full)))
        end
        -- A trick: pedal, hop, and LB with the right stick down in the air. The bars' spin, the catch, the landing
        -- and the points are told on the same frames in both orders, though a receipt reads applied a tick later.
        local trick={{1,{}},{31,{a=true}},{151,{}},{161,{r3=true}},{168,{}},{176,{lb=true}},{180,{lb=true,right_y=-1}},{191,{}}}
        local trick_after=inbox_ride({depth=2,order=AFTER,frames=300,pads=trick})
        local trick_full=inbox_ride({depth=2,order=FULL,frames=300,pads=trick})
        local points=trick_full.out.mod_score
        check(not trick_full.out.stop_requested and points and points.landed_combos==1 and points.banked_total>0,
            string.format("at full rate the trick lands and scores: %s combo, %s points, %s",tostring(points and points.landed_combos),
                tostring(points and points.banked_total),tostring(trick_full.out.issue)))
        check(trick_after.out.backpressure_steps==0 and #trick_after.w.refused==0 and differ(trick_after,trick_full)==nil,
            "the trick is the same in both orders, its points and its frames too: "..tostring(differ(trick_after,trick_full)))
        -- Into a wall across the road at 7.4 m/s: the hit, the going over the bars and the step the ride ends on.
        local wall_after=inbox_ride({depth=2,order=AFTER,frames=300,ground=face(NOSE+6),speed=7.4,pads={{1,{}}}})
        local wall_full=inbox_ride({depth=2,order=FULL,frames=300,ground=face(NOSE+6),speed=7.4,pads={{1,{}}}})
        check(wall_full.out.stop_requested and wall_full.frames<120 and string.match(wall_full.out.issue,"^hit something at %d+%.%d m/s$")~=nil,
            string.format("a wall at 7.4 m/s at full rate ends the ride: %s after %d frames",tostring(wall_full.out.issue),wall_full.frames))
        every_step("a wall, synchronizer after the tick",wall_after,wall_after.frames-2,true)
        check(wall_after.out.issue==wall_full.out.issue and differ(wall_after,wall_full)==nil,
            string.format("the wall is the same crash in both orders: %s, %s, %s",tostring(wall_after.out.issue),tostring(wall_full.out.issue),tostring(differ(wall_after,wall_full))))
    end)
    case(function() -- One command in the SDK's inbox, a runtime with no limits: every other step, as it was.
        -- The ride above on an inbox of one whose synchronizer runs only after the tick. Ride sends nothing behind
        -- the queued command, which that inbox would refuse, and the ride is the every-other-step one this file's
        -- own receipts give (harness without prompt), command_steps standing for the unsent steps.
        local after=inbox_ride({depth=1,order=AFTER,frames=RIDE_FRAMES,pads=RIDE_PADS})
        local out,w=after.out,after.w
        check(not out.stop_requested and #w.refused==0,string.format("the ride goes on and the SDK refused nothing: %s, %d",tostring(out.issue),#w.refused))
        check(out.submitted==RIDE_FRAMES/2 and out.backpressure_steps==RIDE_FRAMES/2 and after.holds.native_inbox_queued==RIDE_FRAMES/2,
            string.format("a command went every other step: %d sent, %d held back",out.submitted,out.backpressure_steps))
        check(after.twos==out.submitted-1 and w.rows==1,string.format("each after the first stands for two steps: %d, with %d receipt held",after.twos,w.rows))
        check(out.inbox_depth==1 and out.sent_behind_queued==0 and w.limit_reads==0,
            string.format("Ride takes the inbox to hold one and sends none behind a queued one: %s, %s",tostring(out.inbox_depth),tostring(out.sent_behind_queued)))
        local plain=plain_ride(false,RIDE_FRAMES,RIDE_PADS)
        check(differ(after,plain)==nil,"the same ride as on the receipts written out here: "..tostring(differ(after,plain)))
        -- The order flipped every 7 frames: the frames at full rate get a command each, the others every second one.
        local mixed=inbox_ride({depth=1,order=function(frame) return (frame//7)%2==1 and FULL or AFTER end,frames=RIDE_FRAMES,pads=RIDE_PADS})
        check(not mixed.out.stop_requested and #mixed.w.refused==0 and mixed.out.backpressure_steps>90 and mixed.out.backpressure_steps<120
            and mixed.out.sent_behind_queued==0,
            string.format("flipped every 7 frames on an inbox of one: %d held back, nothing refused: %s",mixed.out.backpressure_steps,tostring(mixed.out.issue)))
    end)
    case(function() -- What limits answers decides the inbox's depth: only the number 2 is two.
        -- Each of these on an SDK whose inbox does hold two, the synchronizer after the tick: Ride keeps to one
        -- pending command, a command every other step, and the ride goes on. A runtime before the two-deep inbox
        -- refuses a second pending command and a refused submit ends the ride, so a wrong guess of two costs the
        -- ride and a wrong guess of one costs only the cadence.
        for _,row in ipairs({
            {"throws",function() error("limits unavailable") end},
            {"answers nothing",function() return nil end},
            {"answers the number 2 and no table",function() return 2 end},
            {"answers a string",function() return "pending_commands=2" end},
            {"answers an empty table",function() return {} end},
            {"says 3",function() return {pending_commands=3} end},
            {"says 1",function() return {pending_commands=1} end},
            {"says the string 2",function() return {pending_commands="2"} end},
            {"is no function",2},
        }) do
            local r=inbox_ride({depth=2,limits=row[2],order=AFTER,frames=40,speed=3})
            check(not r.out.stop_requested and r.out.inbox_depth==1 and r.out.sent_behind_queued==0 and r.out.backpressure_steps==20
                and r.out.submitted==20 and #r.w.refused==0,
                string.format("limits that %s: an inbox of one, a command every other step: depth %s, %d sent, %d held back, %s",
                    row[1],tostring(r.out.inbox_depth),r.out.submitted,r.out.backpressure_steps,tostring(r.out.issue)))
        end
        -- Asked once for the ride, with no argument (the SDK's limits raises on any).
        local reads,arguments=0,0
        local r=inbox_ride({depth=2,limits=function(...) reads+=1;arguments+=select("#",...);return {pending_commands=2} end,order=AFTER,frames=40,speed=3})
        check(r.out.inbox_depth==2 and reads==1 and arguments==0 and r.out.backpressure_steps==0 and r.out.sent_behind_queued==39,
            string.format("limits that says 2: asked %d time with %d arguments, depth %s, %d behind a queued one",reads,arguments,tostring(r.out.inbox_depth),r.out.sent_behind_queued))
    end)
    case(function() -- Two commands in the inbox, a frame out of step: Ride sends only what the SDK takes, and reads each command's own receipt.
        -- One ride each, hands off at 3 m/s, its frames `steady` but for the ones given.
        local function disturbed(steady,frames,pads,depth)
            return inbox_ride({depth=depth or 2,speed=3,frames=60,pads=pads,order=function(frame)
                local row=frames[frame]
                if type(row)=="table" then return row[1],row[2] end
                return row or steady
            end})
        end
        -- A frame in which the clock steps twice, the synchronizer calling after each step or between them: the
        -- command in the inbox is still produced on its own step, the step no tick saw goes without one, and the
        -- next command stands for two (command_steps, as on an inbox of one). The ride goes on.
        for _,row in ipairs({{"full rate, two steps in a frame",FULL,"CSCSTS",0},{"synchronizer after the tick, two steps with a call between",AFTER,"CSCTS",58}}) do
            local r=disturbed(row[2],{[40]=row[3]})
            local ones=0
            for frame=1,60 do if r.steps[frame]==1 then ones+=1 end end
            check(not r.out.stop_requested and #r.w.refused==0 and r.out.backpressure_steps==0 and r.steps[40]==2 and ones==59
                and r.out.sent_behind_queued==row[4],
                string.format("%s: the command after the unseen step stands for two and the rest for one: %s, %d ones, %s behind, %s",
                    row[1],tostring(r.steps[40]),ones,tostring(r.out.sent_behind_queued),tostring(r.out.issue)))
        end
        -- A command whose step the synchronizer never read is expired by the SDK, and an expired command ends the
        -- ride, as it always has ("force command expired"): the frames below end a full-rate ride on an inbox of one
        -- the same way (the last rows). What two pending commands must not add: a submit the SDK refuses, a receipt
        -- read for the wrong command, an acknowledgement out of order, or a ride left with a receipt it cannot clear.
        -- sent: what the SDK produced of the two commands pending at the frame out of step, first and second.
        local function ended(what,r,expired,first,second,sent)
            local out,w=r.out,r.w
            check(out.stop_requested and out.issue=="force command expired" and out.metrics.stop_counts["force command expired"]==expired,
                string.format("%s: the ride ends on its %d expired command(s): %s, %s",what,expired,tostring(out.issue),tostring(out.metrics.stop_counts["force command expired"])))
            check(#w.refused==0,string.format("%s: the SDK refused no submit: %d (%s)",what,#w.refused,tostring(w.refused[1] and w.refused[1].why)))
            check(out.unknown==false and out.pending_count==0 and #w.box.rows==0 and w.receipt_reads==0 and in_order(w),
                string.format("%s: every receipt was read by its sequence, acknowledged in order and cleared: %d left, %d in the ring",what,out.pending_count,#w.box.rows))
            check((w.produced[first+1]==w.by_serial[first])==sent[1] and (second==nil or (w.produced[second+1]==w.by_serial[second])==sent[2]),
                string.format("%s: of the pending commands the SDK produced %s and %s",what,tostring(sent[1]),tostring(sent[2])))
        end
        -- A frame with no synchronizer call: the command sent that frame goes behind the one the frame should have
        -- produced, and at the next tick both read queued, so Ride holds that step back: a third is refused.
        local r=disturbed(AFTER,{[40]="CT"})
        check(r.steps[40]==1 and r.steps[41]==false and r.out.backpressure_steps==1 and r.out.backpressure=="native_inbox_queued",
            "two commands queued hold the next step back: "..tostring(r.steps[41]))
        ended("the first expires and the second is applied",r,1,1039,1040,{false,true})
        -- Then a frame of two clock steps: both miss their steps.
        r=disturbed(AFTER,{[40]="CT",[41]="CCTS"})
        ended("both expire",r,2,1039,1040,{false,false})
        -- Or a late call and then two clock steps: the first is produced and acknowledged, the second is one queued
        -- command made two samples back, and Ride holds: the SDK takes a second only for exactly the next sample.
        r=disturbed(AFTER,{[40]="CT",[41]="SCCTS"})
        check(r.steps[41]==false and r.out.backpressure_steps==1 and r.out.backpressure=="native_inbox_queued","a command queued from two samples back holds the step back: "..tostring(r.steps[41]))
        ended("the first is applied and the second expires",r,1,1039,1040,{true,false})
        -- Two clock steps in a frame with no call between them: the one pending command misses its step.
        r=disturbed(AFTER,{[40]="CCTS"})
        check(r.steps[40]==false and r.out.backpressure_steps==1 and r.out.backpressure=="native_inbox_queued","one queued from two samples back, again held: "..tostring(r.steps[40]))
        ended("one pending command expires",r,1,1039,nil,{false})
        -- A frame of 120 ms: the queued command's 100 ms run out.
        r=disturbed(AFTER,{[40]={AFTER,120}})
        ended("a command 100 ms old expires",r,1,1039,nil,{false})
        -- A hop whose command expires is dropped, not sent again under its old number: Mapping is told it was
        -- cancelled. (The SDK refuses for good an impulse number that a later one has overtaken.)
        r=disturbed(AFTER,{[41]="CT",[42]="CCTS"},{{40,{r3=true}}})
        local hop=r.out.hop_disposition
        check(r.w.by_serial[1040].impulse_id==1 and hop and hop.id==1 and hop.disposition=="cancelled" and hop.confirmed==true,
            "the expired hop is retired as cancelled: "..tostring(hop and hop.disposition))
        ended("a hop expires",r,2,1040,1041,{false,false})
        -- The same frames end a full-rate ride, on an inbox of one as well: two pending commands add no new end.
        for _,depth in ipairs({1,2}) do
            for _,row in ipairs({{"no call in a frame",{[40]="CT"}},{"two steps and one call",{[40]="CCSTS"}},{"a frame of 120 ms",{[40]={FULL,120}}}}) do
                r=disturbed(FULL,row[2],nil,depth)
                check(r.out.stop_requested and r.out.issue=="force command expired" and #r.w.refused==0,
                    string.format("full rate, an inbox of %d, %s: the ride ends on the expired command: %s",depth,row[1],tostring(r.out.issue)))
            end
        end
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
-- The harness, for a probe outside the suites.
T.harness=harness
return T
