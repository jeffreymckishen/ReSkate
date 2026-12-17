-- Round eighteen's walker: the time to touch from the bike's own path, flown whole. Each run pads a hop (or a roll off
-- an edge) through the real Input, Mapping, trick adapter, Ride with its landing rays, integrated body and measured
-- landing, and its flight through the real Core's flight line and landing line, as round seventeen's study walker did
-- (round17-20261128 rays_walk.lua, round18-20261129 design\long-ray rays_walk2.lua). The ground is a profile along z
-- extruded along x, answered to every ray by ride_score_wiring_tests' integrated fixture through its seam (cross,
-- normal_at). Constructed boundaries only: nothing here is game evidence.
--
-- T7, the contract's first rule: on flat, flat at 4 m/s and astride hops the TAKEOFF, TOUCH and LINE lines are those
-- of 675d99cc byte for byte. PINS below were printed by this walker run on 675d99cc's plugin folder (the integrator's
-- record run, round18-20261129\integrator), not computed by the code under test.
local Wiring=require("./ride_score_wiring_tests")
local Core=require("./one_hander_integration_tests").core_fixture
local World=require("./sim_world")
local Forces=require("./forces")
local Adapter=require("./trick_adapter")
local M=require("./force_math")
local RiderBody=require("./rider_body")
local MP=require("./mounted_pose")
local Tests={faces={walks=0,steps=0,runs={}}}
-- The pose's fields the rider is composed with in the BODY line (Core's pose_step passes the same).
local BODY_ARTICULATION={trick_roll=true,barspin=true,barspin_release=true,tailwhip=true,tailwhip_release=true,
    release_left_hand=true,release_right_hand=true,release_left_foot=true,release_right_foot=true,crankflip=true,
    left_hand_target=true,right_hand_target=true,left_foot_target=true,right_foot_target=true,movement_bike_pitch=true,
    movement_bike_lift=true,movement_bike_shift=true}
local STEP=1/60
local function smooth(u) u=math.clamp(u,0,1);return u*u*(3-2*u) end
-- A step from height h0 to h1 at z=at over len metres (a smoothstep: a drop, a roll-off edge or a kerb's face).
local function step_profile(at,h0,h1,len)
    return {height=function(z) return h0+(h1-h0)*smooth((z-at)/len) end,
        slope=function(z) local u=(z-at)/len;if u<=0 or u>=1 then return 0 end;return (h1-h0)*6*u*(1-u)/len end}
end
-- Amendment 2: true kerbs, steps whose faces are vertical. base is the height from -infinity and each of steps is
-- {z, dh}: from z on the ground is dh higher (a kerb, dh > 0) or lower (a pit's edge, dh < 0). A gravity ray past an
-- edge meets the top with an up normal; a ray that crosses the edge's vertical plane between the two heights meets
-- the face with a level normal facing it. In the 3 cm smoothstep the round's first walker used, a hub whose wheel ray
-- came down in the step got a steep normal and a negative separation and was grounded in mid-air, in 13 to 33
-- percent of the terrain review's kerb runs (round18-20261129 result-amend1.txt, the fixture finding); here a
-- gravity ray can never meet a face. The smoothstep stays for the runs pinned on it (T7) and for the drop and the
-- roll-off.
local function vertical_steps(base,steps)
    local edges={}
    for _,s in ipairs(steps) do edges[#edges+1]=s[1] end
    local function height(z)
        local h=base
        for _,s in ipairs(steps) do if z>=s[1] then h+=s[2] end end
        return h
    end
    return {height=height,slope=function() return 0 end,edges=edges}
end
-- The terrain review's geometries, as its suites wrote them (round18-20261129 amend-review-terrain\suites): a kerb
-- h high 'at' z (its smoothstep ran from at to at+.03) and a 1 m pit at 'at' whose far side stands rise over the
-- near ground. As true kerbs the top keeps the extent it had: a rise's face stands at at+.03, where the smoothstep
-- reached the top, and a fall's at at, where it left it.
local function true_kerb(at,h) return {base=0,steps={{at+.03,h}}} end
local function true_pit(at,rise) return {base=0,steps={{at,-1},{at+1.03,1+rise}}} end
-- A cosine hump h high and len long from at (the review's rv_probe.lua hump), a smooth profile with no face.
local function hump(at,h,len)
    return {height=function(z)
            if z<=at or z>=at+len then return 0 end
            return h*.5*(1-math.cos(2*math.pi*(z-at)/len))
        end,
        slope=function(z)
            if z<=at or z>=at+len then return 0 end
            return h*math.pi/len*math.sin(2*math.pi*(z-at)/len)
        end}
end
local function terrain_of(spec)
    if spec==nil then return World.terrain.flat() end
    if spec.height then return spec end
    if spec.steps then return vertical_steps(spec.base,spec.steps) end
    return step_profile(spec.at,spec.h0,spec.h1,spec.len or .05)
end
-- The seam for vertical steps: where a ray first meets them, exactly, and the normal there. The ray is cut at the
-- edges it crosses; on each piece the ground is level: a ray already under it at the piece's start has met the face
-- there, else it meets the top where it comes down through that height. The last hit's kind is kept for normal_at,
-- which the fixture asks right after cross for the same ray.
local function vertical_seam(T)
    local last_ray,last_face,last_dz
    local function cross(ray)
        local fy,fz,ty,tz=ray.from.y,ray.from.z,ray.to.y,ray.to.z
        last_ray,last_face,last_dz=ray,false,tz-fz
        if fy<=T.height(fz) then return 0 end
        local dz,dy=tz-fz,ty-fy
        local cuts={}
        if dz~=0 then
            for _,e in ipairs(T.edges) do
                local t=(e-fz)/dz
                if t>0 and t<1 then cuts[#cuts+1]=t end
            end
            table.sort(cuts)
        end
        cuts[#cuts+1]=1
        local ta=0
        for _,tb in ipairs(cuts) do
            local h=T.height(fz+dz*(ta+tb)*.5)
            if ta>0 and fy+dy*ta<=h then last_face=true;return ta end
            if dy<0 then
                local t=(h-fy)/dy
                if t>=ta and t<=tb then return t end
            end
            ta=tb
        end
        return -1
    end
    local function normal_at(ray,fraction)
        if rawequal(ray,last_ray) and last_face then return vector.create(0,0,last_dz>0 and -1 or 1) end
        return vector.create(0,1,0)
    end
    return cross,normal_at
end
-- Where a ray first meets the terrain (its fraction, -1 when it does not) and the terrain's normal there.
local function seam(T)
    if T.edges then return vertical_seam(T) end
    local function cross(ray)
        local fy,fz,ty,tz=ray.from.y,ray.from.z,ray.to.y,ray.to.z
        local function g(t) return fy+(ty-fy)*t-T.height(fz+(tz-fz)*t) end
        if g(0)<=0 then return 0 end
        -- Sampled finely enough for a 6 m ray to find a 3 cm side.
        local N=1024
        for i=1,N do
            local t=i/N
            if g(t)<=0 then
                local lo,hi=(i-1)/N,t
                for _=1,40 do local m=(lo+hi)*.5;if g(m)<=0 then hi=m else lo=m end end
                return hi
            end
        end
        return -1
    end
    local function normal_at(ray,fraction)
        local z=ray.from.z+(ray.to.z-ray.from.z)*fraction
        local s=T.slope(z);local l=math.sqrt(1+s*s)
        return vector.create(0,1/l,-s/l)
    end
    return cross,normal_at
end
local function inc(v)
    local out,carry={},1
    for i=#v,1,-1 do local n=string.byte(v,i)-48+carry;out[i]=string.char(48+n%10);carry=n>=10 and 1 or 0 end
    return (carry==1 and "1" or "")..table.concat(out)
end
local function tick(f,s)
    f.frames+=1
    if f.started then
        local packet=f.integrating
        f.body_model=World.integrate(f.body_model,packet,Forces.tuning().gravity,Forces.native_seconds)
        if packet.impulse_id then
            f.integrated_impulses[#f.integrated_impulses+1]={id=packet.impulse_id,
                requested=packet.requested,sequence=packet.sequence,successor=inc(f.serial)}
        end
        f.integrating=f.next_packet or {force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
        f.next_packet=nil
    end
    f.pad.buttons.right_stick=s.r3==true
    if f.started then f.advance() end
    f.started=true;f.clear=true
    local deg=s.deg
    f.pad.right_x=deg and math.sin(math.rad(deg)) or 0;f.pad.right_y=deg and math.cos(math.rad(deg)) or 0
    f.pad.buttons.lb=s.lb==true;f.pad.buttons.rb=s.rb==true
    f.pad.left_trigger=s.lt and 1 or 0;f.pad.right_trigger=s.rt and 1 or 0
    local result=f.observe()
    f.latest=result
    f.line:step(1000/60)
    f.drain_hud()
    return result
end
local PADS={invert={deg=90,lb=true,rb=true},nohander={deg=180,lb=true,rb=true},bar={deg=180,lb=true},
    tail={deg=90,lt=true,rt=true},crank={deg=180,lt=true,rt=true}}
-- One run: r.terrain (nil: flat), r.speed, r.pitch (degrees nose down, for astride), r.hop (the tick R3 is pressed;
-- nil: none, the bike rolls off from r.from), r.trick picked at r.at air steps, held r.hold ticks (true: on past the
-- touch), r.refused (the fixture refuses every landing batch with a named actor). Returns the run's TAKEOFF, TOUCH
-- and LINE lines as round seventeen's walker printed them, and what each air step's preview saw.
local function walk(r)
    local T=terrain_of(r.terrain)
    local cross,normal_at=seam(T)
    local seen,now={},nil
    -- The real adapter, every method passed through; its preview's frame is kept by tick, contact.landing in it.
    local real=Adapter.new()
    local adapter=setmetatable({},{__index=function(_,key)
        local value=real[key]
        if type(value)~="function" then return value end
        if key=="preview" then
            return function(_,frame,...)
                if now~=nil then seen[now]={contact=frame.contact,v=frame.body.linear_velocity,time=frame.time,
                    y=frame.body.center_of_mass[2],w=frame.body.angular_velocity} end
                return value(real,frame,...)
            end
        end
        return function(_,...) return value(real,...) end
    end})
    local f=Wiring.fixture({integrated_body=true,terrain=T,speed=r.speed or 0,cross=cross,normal_at=normal_at,
        accepted_barspin=adapter,landing_refused=r.refused})
    if r.pitch then
        local b=f.body_model
        local a=-math.rad(r.pitch)
        b.orientation={math.sin(a/2),0,0,math.cos(a/2)}
        local hub=M.turn(b.orientation,World.front_hub)
        b.center_of_mass={0,T.height(hub[3])+World.wheel_radius-hub[2]-.005,0}
    end
    local k=Core(true,{log=true});k.start()
    -- Round nineteen: cues, each tick's body cue (Ride's presentation_body, rider_body_tests reads them), and cue_leaks,
    -- how many times one of a cue's fields was found in the pose (the TRACE line hashes the pose's numeric fields).
    local out={lines={},landing={},air_ticks={},seen=seen,stop=nil,cues={},cue_leaks=0,grounded={},poses={}}
    local function put(...) out.lines[#out.lines+1]=string.format(...) end
    local hop=r.hop or 100000
    local last
    local air,flights,touch_tick,take_tick=0,0,nil,nil
    local trick_from,trick_to
    local lastair
    local face_grounded,face_ticks=0,{}
    local trace={}
    -- Round nineteen, R1-S2: the rider's body as Core draws it, beside the walk and never in it: a Body stepped by each
    -- tick's cue and the pose's roll, the rider composed on the pose's articulation, and each tick's cue and composed
    -- hip height hashed into the run's BODY line (out.body), with the Body line its flight's record prints. r.body=false
    -- or r.trace=false leaves it out. Nothing of it reaches Ride, the fixture or the lines above.
    local body=(r.body~=false and r.trace~=false) and RiderBody.new() or nil
    local body_trace,body_from={},math.min(hop,r.from or hop)-4
    for j=0,(r.ticks or 280) do
        now=j
        local s={}
        -- r.flick: the right stick back for two ticks and then forward, a flick hop (ride_score_wiring_tests' "back"
        -- and "forward"), in place of R3.
        if r.flick then
            if j==hop or j==hop+1 then s.deg=180 elseif j==hop+2 then s.deg=0 end
        elseif j>=hop and j<hop+6 then s.r3=true end
        if r.side and j>=hop-8 and j<hop+4 then
            s.lt=r.side=="left" or r.side=="both"
            s.rt=r.side=="right" or r.side=="both"
        end
        if r.trick and take_tick and not trick_from and air>=r.at then
            trick_from=j;trick_to=type(r.hold)=="number" and j+r.hold or nil
        end
        if trick_from and j>=trick_from and (trick_to==nil and (touch_tick==nil or j<touch_tick+20) or trick_to and j<trick_to) then
            for key,v in pairs(PADS[r.trick]) do s[key]=v end
        end
        local row=tick(f,s)
        if row.stop_requested then out.stop=tostring(row.issue);put("STOP|%s|%d|%s",r.name,j,tostring(row.issue));break end
        local grounded=f.last_contact and f.last_contact.grounded
        -- Amendment 2: a grounded step whose wheel sample is a face's (a hit normal under 60 degrees from level) is a
        -- hub grounded on a kerb's side in mid-air, the old fixture's spurious touch. Counted for every run.
        if grounded and type(f.last_contact.samples)=="table" then
            for _,w in ipairs(f.last_contact.samples) do
                local c=type(w)=="table" and w.contact or nil
                local n=type(c)=="table" and c.status=="hit" and c.normal or nil
                if n and (type(n)=="table" and n[2] or n.y)<.5 then
                    face_grounded+=1;face_ticks[#face_ticks+1]=j;break
                end
            end
        end
        local b=f.body_model
        local p=row.presentation_pose or {}
        out.cues[j],out.grounded[j]=row.presentation_body,grounded==true
        -- Round nineteen, R1-S2: each tick's pose too, for the body's BODY line and the hop sweeps (rider_body_tests).
        out.poses[j]=p
        if body then
            local cu=row.presentation_body
            -- The fixer's review: the largest foot release goes with the roll, as Core sends it (body_feet).
            body:step(cu,p.trick_roll,math.max(p.release_left_foot or 0,p.release_right_foot or 0,p.tailwhip_release or 0))
            if j>=body_from and type(cu)=="table" then
                local a={crank_phase=p.crank_phase or 0,steer=p.steer or 0}
                for key,v in pairs(p) do if BODY_ARTICULATION[key] then a[key]=v end end
                local plan=assert(MP.compose({bike={root={0,0,0},rotation={0,0,0,1}},articulation=a,rider=body:rider(nil,nil)}))
                local function f(v,fmt) return type(v)=="number" and string.format(fmt,v) or "-" end
                body_trace[#body_trace+1]=string.format("%d,%s,%s,%s,%d,%s,%s,%s,%.6f",j,f(cu.charge,"%.4f"),tostring(cu.popped),
                    tostring(cu.airborne),cu.air_steps or 0,f(cu.touch_steps,"%.3f"),f(cu.vy_touch,"%.4f"),f(cu.strength,"%.3f"),
                    plan.diagnostics.hip_local[2])
            end
        end
        for _,key in ipairs(RiderBody.CUE_FIELDS) do if p[key]~=nil then out.cue_leaks+=1 end end
        for _,v in pairs(p) do if row.presentation_body~=nil and rawequal(v,row.presentation_body) then out.cue_leaks+=1 end end
        if not grounded and flights==0 and j>=math.min(hop,r.from or hop) then
            if air==0 then
                take_tick=j
                put("TAKEOFF|%s|tick %d|z %.3f y %.3f vy %.4f vz %.3f",r.name,j,b.center_of_mass[3],
                    b.center_of_mass[2],b.linear_velocity[2],b.linear_velocity[3])
                -- Round nineteen: the take-off body itself, unrounded (rider_body_tests: the same with the body drawn).
                out.takeoff={v=table.clone(b.linear_velocity),w=b.angular_velocity and table.clone(b.angular_velocity),q=table.clone(b.orientation),
                    y=b.center_of_mass[2]}
            end
            air+=1
            out.air_ticks[#out.air_ticks+1]=j
            lastair={roll=p.trick_roll or 0,lh=p.release_left_hand or 0}
        elseif grounded and air>0 and flights==0 then
            touch_tick=j;flights=1
            put("TOUCH|%s|tick %d|air %d|z %.3f vy %.3f|last air roll %.4f hand %.3f|touch roll %.4f hand %.3f|snap %.3f m",
                r.name,j,air,b.center_of_mass[3],b.linear_velocity[2],lastair.roll,lastair.lh,p.trick_roll or 0,
                p.release_left_hand or 0,2*.958*math.sin(math.abs(lastair.roll)/2))
            out.snap=2*.958*math.sin(math.abs(lastair.roll)/2)
            -- Where each hub is at the touch (front, rear), for the kerb sweep's placements.
            out.touch_hubs=World.hubs(b)
        end
        -- Every decision the adapter makes is drawn: a pick, a let-go's step and a re-grip's length all move the pose.
        -- From the first air tick on, each tick's numeric pose fields go into the run's TRACE line (their length and two
        -- hashes), so T7 compares those with 675d99cc too, not only the last air step's roll and hand. r.trace=false
        -- leaves it out, for the pick walks that read only the flight record (the suite's time, amendment 3).
        if take_tick and r.trace~=false then
            local names={}
            for key,v in pairs(p) do if type(v)=="number" then names[#names+1]=key end end
            table.sort(names)
            local parts={tostring(j)}
            for _,key in ipairs(names) do parts[#parts+1]=string.format("%s=%.6f",key,p[key]) end
            trace[#trace+1]=table.concat(parts,",")
        end
        local flight=row.air_tricks and row.air_tricks.last_flight
        if flight and not rawequal(flight,last) then
            last=flight
            local before=#k.logs
            k.air_tricks=table.freeze({last_flight=flight});k.tick(17)
            for i=before+1,#k.logs do
                local line=k.logs[i]
                -- The landing line is round eighteen's own; 675d99cc printed none, so it is kept apart from T7's lines.
                if line:sub(1,20)=="[BMX] Landing rays: " then out.landing[#out.landing+1]=line
                else put("LINE|%s|%s",r.name,line) end
            end
            out.flight=flight
        end
        -- r.tail: ticks walked on after the touch (40; a pick walk needs only the flight record, written at the touch).
        if touch_tick and j>touch_tick+(r.tail or 40) then break end
    end
    if r.trace~=false then
        local text=table.concat(trace,";")
        local h1,h2=0,0
        for i=1,#text do
            local c=string.byte(text,i)
            h1=(h1*31+c)%4294967296;h2=(h2*131+c)%1000000007
        end
        put("TRACE|%s|%d ticks|%d bytes|%08x %09d",r.name,#trace,#text,h1,h2)
    end
    if body then
        local text=table.concat(body_trace,";")
        local h1,h2=0,0
        for i=1,#text do
            local c=string.byte(text,i)
            h1=(h1*31+c)%4294967296;h2=(h2*131+c)%1000000007
        end
        out.body=string.format("BODY|%s|%d ticks|%08x %09d|%s",r.name,#body_trace,h1,h2,tostring(RiderBody.body_line(body:flight())))
        out.body_flight=body:flight()
    end
    out.touch,out.air,out.trick_from=touch_tick,air,trick_from
    local most=0
    for _,n in pairs(f.batches_at or {}) do most=math.max(most,n) end
    out.most_batches,out.landing_probes=most,f.landing_probes
    out.face_grounded,out.face_ticks,out.terrain=face_grounded,face_ticks,T
    -- Every walk is tallied, so the suite's last case can say how many walked runs had a hub grounded on a face.
    local tally=Tests.faces
    tally.walks+=1;tally.steps+=face_grounded
    if face_grounded>0 then tally.runs[#tally.runs+1]=r.name end
    k.core:request_stop("walk cleanup");f.ride:stop("walk cleanup")
    return out
end
Tests.walk=walk
Tests.true_kerb,Tests.true_pit,Tests.hump=true_kerb,true_pit,hump
local ASTRIDE=-math.deg(math.asin(.2/(2*.4657938)))
local HOPS={
    {name="flat",speed=0},
    {name="flat4",speed=4},
    {name="astride",terrain={at=0,h0=.2,h1=0,len=.03},speed=0,pitch=ASTRIDE},
}
-- Picks on each flat hop: a held Invert and No Hander from the start (their let-go) and at the last accepted and
-- first refused steps, and the turns at their edges. RAY_TRUST_PICK is the pick a dead band of 0 changes (T7's mutant).
local PICKS={{"invert",2,true},{"invert",21,true},{"invert",22,true},{"nohander",2,true},{"nohander",22,true},
    {"nohander",23,true},{"bar",22,3},{"bar",23,3},{"tail",20,3},{"tail",21,3},{"crank",22,3},{"crank",23,3}}
local function flat_runs()
    local runs={}
    for _,h in ipairs(HOPS) do
        for _,p in ipairs(PICKS) do
            runs[#runs+1]={name=string.format("%s|%s %s at %d",h.name,p[1],p[3]==true and "held" or "tap",p[2]),
                terrain=h.terrain,speed=h.speed,pitch=h.pitch,hop=30,trick=p[1],at=p[2],hold=p[3]}
        end
    end
    return runs
end
local DROP={at=3.2,h0=2,h1=0,len=.05}
local ROLL={at=1.2,h0=2,h1=0,len=.05}
-- The 0.2 m kerb at 4 m/s, a true kerb since amendment 2 (its face at 4.03 m, where the smoothstep reached the top).
local KERB=true_kerb(4.0,.2)
-- T8 on real flights: with every landing batch refused, the 2 m drop and the 2 m roll-off refuse and start as
-- 675d99cc did (a late pick on each, where 675d99cc refused none: below its take-off height the drop has no flat
-- rule, and the roll-off is never gated).
local function refused_runs()
    return {{name="drop2 refused|bar tap at 52",terrain=DROP,speed=4,hop=30,trick="bar",at=52,hold=3,refused=true},
        {name="rolloff2 refused|bar tap at 26",terrain=ROLL,speed=4,from=5,trick="bar",at=26,hold=3,refused=true}}
end
Tests.flat_runs,Tests.refused_runs=flat_runs,refused_runs
-- PINS-BEGIN
-- Printed by this walker on 675d99cc's plugin folder (round18-20261129\integrator record_base.log, make_pins.py).
local PINS={
    ["flat|invert held at 2"]={
        "TAKEOFF|flat|invert held at 2|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|invert held at 2|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|invert held at 2|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Invert at 0.07 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|invert held at 2|87 ticks|17130 bytes|cfc35b30 379100901",
    },
    ["flat|invert held at 21"]={
        "TAKEOFF|flat|invert held at 21|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|invert held at 21|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|invert held at 21|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|invert held at 21|87 ticks|16370 bytes|92d130d7 787177162",
    },
    ["flat|invert held at 22"]={
        "TAKEOFF|flat|invert held at 22|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|invert held at 22|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|invert held at 22|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|invert held at 22|87 ticks|16370 bytes|92d130d7 787177162",
    },
    ["flat|nohander held at 2"]={
        "TAKEOFF|flat|nohander held at 2|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|nohander held at 2|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|nohander held at 2|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Suicide at 0.03 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|nohander held at 2|87 ticks|18570 bytes|b13f2d21 738967845",
    },
    ["flat|nohander held at 22"]={
        "TAKEOFF|flat|nohander held at 22|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|nohander held at 22|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|nohander held at 22|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Suicide at 0.37 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|nohander held at 22|87 ticks|17470 bytes|a905cf13 511692975",
    },
    ["flat|nohander held at 23"]={
        "TAKEOFF|flat|nohander held at 23|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|nohander held at 23|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|nohander held at 23|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|nohander held at 23|87 ticks|16370 bytes|92d130d7 787177162",
    },
    ["flat|bar tap at 22"]={
        "TAKEOFF|flat|bar tap at 22|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|bar tap at 22|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|bar tap at 22|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Barspin Left at 0.37 s caught; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|bar tap at 22|87 ticks|17979 bytes|bdc9285e 304244136",
    },
    ["flat|bar tap at 23"]={
        "TAKEOFF|flat|bar tap at 23|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|bar tap at 23|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|bar tap at 23|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|bar tap at 23|87 ticks|16370 bytes|92d130d7 787177162",
    },
    ["flat|tail tap at 20"]={
        "TAKEOFF|flat|tail tap at 20|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|tail tap at 20|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|tail tap at 20|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Whip Right at 0.33 s caught; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|tail tap at 20|87 ticks|18162 bytes|e9e987a5 255919988",
    },
    ["flat|tail tap at 21"]={
        "TAKEOFF|flat|tail tap at 21|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|tail tap at 21|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|tail tap at 21|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|tail tap at 21|87 ticks|16370 bytes|92d130d7 787177162",
    },
    ["flat|crank tap at 22"]={
        "TAKEOFF|flat|crank tap at 22|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|crank tap at 22|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|crank tap at 22|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|crank tap at 22|87 ticks|16370 bytes|92d130d7 787177162",
    },
    ["flat|crank tap at 23"]={
        "TAKEOFF|flat|crank tap at 23|tick 32|z -0.001 y 0.951 vy 3.3866 vz -0.000",
        "TOUCH|flat|crank tap at 23|tick 77|air 45|z -0.001 vy -0.520|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat|crank tap at 23|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat|crank tap at 23|87 ticks|16370 bytes|92d130d7 787177162",
    },
    ["flat4|invert held at 2"]={
        "TAKEOFF|flat4|invert held at 2|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|invert held at 2|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|invert held at 2|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Invert at 0.07 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|invert held at 2|87 ticks|17042 bytes|a998f7d5 055397538",
    },
    ["flat4|invert held at 21"]={
        "TAKEOFF|flat4|invert held at 21|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|invert held at 21|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|invert held at 21|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|invert held at 21|87 ticks|16282 bytes|0f80163e 414543543",
    },
    ["flat4|invert held at 22"]={
        "TAKEOFF|flat4|invert held at 22|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|invert held at 22|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|invert held at 22|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|invert held at 22|87 ticks|16282 bytes|0f80163e 414543543",
    },
    ["flat4|nohander held at 2"]={
        "TAKEOFF|flat4|nohander held at 2|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|nohander held at 2|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|nohander held at 2|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Suicide at 0.03 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|nohander held at 2|87 ticks|18482 bytes|6f91389c 421534669",
    },
    ["flat4|nohander held at 22"]={
        "TAKEOFF|flat4|nohander held at 22|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|nohander held at 22|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|nohander held at 22|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Suicide at 0.37 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|nohander held at 22|87 ticks|17382 bytes|8b230dfe 283708154",
    },
    ["flat4|nohander held at 23"]={
        "TAKEOFF|flat4|nohander held at 23|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|nohander held at 23|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|nohander held at 23|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|nohander held at 23|87 ticks|16282 bytes|0f80163e 414543543",
    },
    ["flat4|bar tap at 22"]={
        "TAKEOFF|flat4|bar tap at 22|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|bar tap at 22|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|bar tap at 22|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Barspin Left at 0.37 s caught; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|bar tap at 22|87 ticks|17891 bytes|5a2d56e3 186994541",
    },
    ["flat4|bar tap at 23"]={
        "TAKEOFF|flat4|bar tap at 23|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|bar tap at 23|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|bar tap at 23|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|bar tap at 23|87 ticks|16282 bytes|0f80163e 414543543",
    },
    ["flat4|tail tap at 20"]={
        "TAKEOFF|flat4|tail tap at 20|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|tail tap at 20|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|tail tap at 20|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: Whip Right at 0.33 s caught; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|tail tap at 20|87 ticks|18074 bytes|3d707f5a 670377992",
    },
    ["flat4|tail tap at 21"]={
        "TAKEOFF|flat4|tail tap at 21|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|tail tap at 21|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|tail tap at 21|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|tail tap at 21|87 ticks|16282 bytes|0f80163e 414543543",
    },
    ["flat4|crank tap at 22"]={
        "TAKEOFF|flat4|crank tap at 22|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|crank tap at 22|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|crank tap at 22|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|crank tap at 22|87 ticks|16282 bytes|0f80163e 414543543",
    },
    ["flat4|crank tap at 23"]={
        "TAKEOFF|flat4|crank tap at 23|tick 32|z 1.995 y 0.951 vy 3.3865 vz 3.699",
        "TOUCH|flat4|crank tap at 23|tick 77|air 45|z 4.756 vy -0.513|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|flat4|crank tap at 23|[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|flat4|crank tap at 23|87 ticks|16282 bytes|0f80163e 414543543",
    },
    ["astride|invert held at 2"]={
        "TAKEOFF|astride|invert held at 2|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|invert held at 2|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|invert held at 2|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: Invert at 0.07 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|invert held at 2|86 ticks|16780 bytes|e8f5a9dd 831641623",
    },
    ["astride|invert held at 21"]={
        "TAKEOFF|astride|invert held at 21|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|invert held at 21|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|invert held at 21|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|invert held at 21|86 ticks|16020 bytes|94388cc8 566921767",
    },
    ["astride|invert held at 22"]={
        "TAKEOFF|astride|invert held at 22|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|invert held at 22|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|invert held at 22|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|invert held at 22|86 ticks|16020 bytes|94388cc8 566921767",
    },
    ["astride|nohander held at 2"]={
        "TAKEOFF|astride|nohander held at 2|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|nohander held at 2|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|nohander held at 2|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: Suicide at 0.03 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|nohander held at 2|86 ticks|18220 bytes|acf2b400 256900095",
    },
    ["astride|nohander held at 22"]={
        "TAKEOFF|astride|nohander held at 22|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|nohander held at 22|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|nohander held at 22|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: Suicide at 0.37 s done; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|nohander held at 22|86 ticks|17120 bytes|870cc3d2 970866339",
    },
    ["astride|nohander held at 23"]={
        "TAKEOFF|astride|nohander held at 23|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|nohander held at 23|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|nohander held at 23|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|nohander held at 23|86 ticks|16020 bytes|94388cc8 566921767",
    },
    ["astride|bar tap at 22"]={
        "TAKEOFF|astride|bar tap at 22|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|bar tap at 22|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|bar tap at 22|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: Barspin Left at 0.37 s caught; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|bar tap at 22|86 ticks|17629 bytes|426e08f1 351521965",
    },
    ["astride|bar tap at 23"]={
        "TAKEOFF|astride|bar tap at 23|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|bar tap at 23|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|bar tap at 23|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|bar tap at 23|86 ticks|16020 bytes|94388cc8 566921767",
    },
    ["astride|tail tap at 20"]={
        "TAKEOFF|astride|tail tap at 20|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|tail tap at 20|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|tail tap at 20|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: Whip Right at 0.33 s caught; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|tail tap at 20|86 ticks|17812 bytes|b817ce2a 002968588",
    },
    ["astride|tail tap at 21"]={
        "TAKEOFF|astride|tail tap at 21|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|tail tap at 21|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|tail tap at 21|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|tail tap at 21|86 ticks|16020 bytes|94388cc8 566921767",
    },
    ["astride|crank tap at 22"]={
        "TAKEOFF|astride|crank tap at 22|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|crank tap at 22|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|crank tap at 22|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|crank tap at 22|86 ticks|16020 bytes|94388cc8 566921767",
    },
    ["astride|crank tap at 23"]={
        "TAKEOFF|astride|crank tap at 23|tick 32|z -0.003 y 1.048 vy 3.3869 vz -0.003",
        "TOUCH|astride|crank tap at 23|tick 76|air 44|z -0.005 vy -0.793|last air roll 0.0000 hand 0.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|astride|crank tap at 23|[BMX] Air 0.73 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 1, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; took off pitched -12 deg",
        "TRACE|astride|crank tap at 23|86 ticks|16020 bytes|94388cc8 566921767",
    },
    ["drop2 refused|bar tap at 52"]={
        "TAKEOFF|drop2 refused|bar tap at 52|tick 32|z 1.995 y 2.951 vy 3.3865 vz 3.699",
        "TOUCH|drop2 refused|bar tap at 52|tick 104|air 72|z 6.399 vy -0.495|last air roll 0.0000 hand 1.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|drop2 refused|bar tap at 52|[BMX] Air 1.20 s, rise 0.61 m, up 3.39 m/s, hop R3: Barspin Left at 0.87 s caught late; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0",
        "TRACE|drop2 refused|bar tap at 52|114 ticks|22889 bytes|ad49f137 638405617",
    },
    ["rolloff2 refused|bar tap at 26"]={
        "TAKEOFF|rolloff2 refused|bar tap at 26|tick 28|z 1.752 y 2.809 vy -0.4295 vz 3.723",
        "TOUCH|rolloff2 refused|bar tap at 26|tick 69|air 41|z 4.283 vy -1.141|last air roll 0.0000 hand 1.000|touch roll 0.0000 hand 0.000|snap 0.000 m",
        "LINE|rolloff2 refused|bar tap at 26|[BMX] Air 0.68 s, rise -0.01 m, up -0.43 m/s, no hop: Barspin Left at 0.43 s cut; refused: too_late 0, no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 1",
        "TRACE|rolloff2 refused|bar tap at 26|83 ticks|16657 bytes|49222ca3 624163063",
    },
}
-- PINS-END
-- Round nineteen, R1-S2: each T7 run's BODY line, its cue and the composed hip height every tick from four ticks
-- before the hop to the walk's end, hashed as TRACE is, and the run's "[BMX] Body: ..." text (rider_body.lua
-- RB.body_line). Printed by this walker on round nineteen's plugin folder; the PINS above are 675d99cc's and stay so.
-- The new launch spring raises the rider sooner. All 36 hip traces change after the pop.
-- Tail taps reach the hip limit on three release steps and the lean limit on one or two catch steps.
-- The cues and the original ride and trick lines stay the same.
-- BODY-PINS-BEGIN
local BODY_PINS={
    ["flat|invert held at 2"]="BODY|flat|invert held at 2|93 ticks|7492173f 948869279|[BMX] Body: charge -, tuck 2.8 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 8.8 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|invert held at 21"]="BODY|flat|invert held at 21|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|invert held at 22"]="BODY|flat|invert held at 22|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|nohander held at 2"]="BODY|flat|nohander held at 2|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|nohander held at 22"]="BODY|flat|nohander held at 22|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|nohander held at 23"]="BODY|flat|nohander held at 23|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|bar tap at 22"]="BODY|flat|bar tap at 22|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|bar tap at 23"]="BODY|flat|bar tap at 23|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|tail tap at 20"]="BODY|flat|tail tap at 20|93 ticks|e06f2fa5 130749257|[BMX] Body: charge -, tuck 7.5 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 20.0 mm a tick at most, capped on 3 steps, 0 full composes",
    ["flat|tail tap at 21"]="BODY|flat|tail tap at 21|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|crank tap at 22"]="BODY|flat|crank tap at 22|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat|crank tap at 23"]="BODY|flat|crank tap at 23|93 ticks|94509c84 916856566|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|invert held at 2"]="BODY|flat4|invert held at 2|93 ticks|1056cf26 760127347|[BMX] Body: charge -, tuck 2.8 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 9.3 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|invert held at 21"]="BODY|flat4|invert held at 21|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|invert held at 22"]="BODY|flat4|invert held at 22|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|nohander held at 2"]="BODY|flat4|nohander held at 2|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|nohander held at 22"]="BODY|flat4|nohander held at 22|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|nohander held at 23"]="BODY|flat4|nohander held at 23|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|bar tap at 22"]="BODY|flat4|bar tap at 22|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|bar tap at 23"]="BODY|flat4|bar tap at 23|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|tail tap at 20"]="BODY|flat4|tail tap at 20|93 ticks|a0d92b06 594395993|[BMX] Body: charge -, tuck 7.5 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 20.0 mm a tick at most, capped on 3 steps, 0 full composes",
    ["flat4|tail tap at 21"]="BODY|flat4|tail tap at 21|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|crank tap at 22"]="BODY|flat4|crank tap at 22|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["flat4|crank tap at 23"]="BODY|flat4|crank tap at 23|93 ticks|b00abfe2 773649827|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|invert held at 2"]="BODY|astride|invert held at 2|92 ticks|11371c60 900146765|[BMX] Body: charge -, tuck 2.8 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 8.3 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|invert held at 21"]="BODY|astride|invert held at 21|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|invert held at 22"]="BODY|astride|invert held at 22|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|nohander held at 2"]="BODY|astride|nohander held at 2|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|nohander held at 22"]="BODY|astride|nohander held at 22|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|nohander held at 23"]="BODY|astride|nohander held at 23|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|bar tap at 22"]="BODY|astride|bar tap at 22|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|bar tap at 23"]="BODY|astride|bar tap at 23|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|tail tap at 20"]="BODY|astride|tail tap at 20|92 ticks|9c534dc0 541991476|[BMX] Body: charge -, tuck 7.5 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 20.0 mm a tick at most, capped on 3 steps, 0 full composes",
    ["astride|tail tap at 21"]="BODY|astride|tail tap at 21|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|crank tap at 22"]="BODY|astride|crank tap at 22|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
    ["astride|crank tap at 23"]="BODY|astride|crank tap at 23|92 ticks|3e319add 938994825|[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 45, absorb 5.8 cm, hips 13.5 mm a tick at most, capped on 0 steps, 0 full composes",
}
-- BODY-PINS-END
local LANDING_LINE="^%[BMX%] Landing rays: fresh (%d+), carried (%d+), refused (%d+), unread (%d+), skipped (%d+); "
    .."decided by flat (%d+), path (%d+), bound (%d+), wheel (%d+); face (%d+); first path hit on step (%S+)$"
local function landing_of(line)
    local a={string.match(line or "",LANDING_LINE)}
    if #a~=11 then return nil end
    return {fresh=tonumber(a[1]),carried=tonumber(a[2]),refused=tonumber(a[3]),unread=tonumber(a[4]),skipped=tonumber(a[5]),
        flat=tonumber(a[6]),path=tonumber(a[7]),bound=tonumber(a[8]),wheel=tonumber(a[9]),face=tonumber(a[10]),first=a[11]}
end
Tests.landing_of=landing_of
-- The steps to the touch the path rays give on each air step whose preview had path data (C._touch_left's fourth
-- value, which reads contact.landing alone), against the true steps from that sample to the walker's touch.
local function path_errors(out)
    local C=Adapter.channels
    local with={}
    for _,j in ipairs(out.air_ticks) do
        local s=out.seen[j]
        if s then
            local _,_,_,k=C._touch_left(s.contact,s.v,nil,nil,nil,nil)
            if k~=nil then with[#with+1]={j=j,k=k,truth=out.touch-j,error=k-(out.touch-j)} end
        end
    end
    return with
end
Tests.path_errors=path_errors
function Tests.run()
    local cases,assertions=0,0
    Tests.faces={walks=0,steps=0,runs={}}
    local function check(v,why) assertions+=1;assert(v,why) end
    local function case(name,fn)
        cases+=1;local ok,why=pcall(fn);if not ok then error(name..": "..tostring(why),0) end
    end
    local function trick_of(out)
        local t=out.flight and out.flight.tricks or {}
        return t[1] and t[1].outcome or "none"
    end
    -- T7 and T13's flat half: every flat, flat 4 m/s and astride run prints 675d99cc's lines, the Core's batch cap
    -- holds, and its landing line says the flat rule decided every step and the rays covered every air step.
    case("T7: flat, flat at 4 m/s and astride hops give 675d99cc's lines byte for byte",function()
        for _,r in ipairs(flat_runs()) do
            local out=walk(r)
            local pin=PINS[r.name]
            check(pin~=nil,"a pin for "..r.name)
            -- Round nineteen, R1-S2: the run's BODY line (the rider's body as Core draws it, kept out of the lines
            -- above), pinned on its own in BODY_PINS: printed by this walker on round nineteen's plugin folder (the
            -- second coder's run), not by 675d99cc, which had no body.
            local body_pin=BODY_PINS[r.name]
            if body_pin==nil then print("BODYPIN "..tostring(out.body)) end
            check(body_pin~=nil and out.body==body_pin,r.name..": the BODY line\n  got "..tostring(out.body).."\n  pin "..tostring(body_pin))
            check(out.stop==nil and out.most_batches<=4,r.name..": no stop and at most 4 batches a serial: "
                ..tostring(out.stop).." "..out.most_batches)
            check(#out.lines==#pin,r.name..": "..#out.lines.." lines against the pin's "..#pin)
            for i,line in ipairs(pin) do check(out.lines[i]==line,r.name..": line "..i.."\n  got "..tostring(out.lines[i]).."\n  pin "..line) end
            local l=landing_of(out.landing[1])
            check(#out.landing==1 and l~=nil,r.name..": one landing line: "..tostring(out.landing[1]))
            -- The path sees the floor from the flight's first prediction, and the dead band leaves the flat rule
            -- standing on every step: the first path hit is step 1, and nothing but flat decides.
            check(l.path==0 and l.bound==0 and l.wheel==0 and l.face==0 and l.flat>0 and l.first=="1",
                r.name..": decided by flat only: "..out.landing[1])
            check(l.refused==0 and l.unread==0 and l.skipped<=1 and l.fresh+l.carried+l.skipped==out.air,
                r.name..": the rays cover every air step the cap allows: "..out.landing[1].." over "..out.air)
        end
    end)
    -- T6 and T13's drop half, on the walker's 2 m drop at 4 m/s: the path gives the true touch exactly on every air step
    -- it is read; the held Invert lets go before the touch (today it never does and snaps up to 1.35 m at a tyre).
    case("a 2 m drop: k = max(arc, cushion) is the true touch, a held Invert is done, the line names the path",function()
        local out=walk({name="drop2|invert held at 46",terrain=DROP,speed=4,hop=30,trick="invert",at=46,hold=true})
        check(out.stop==nil and out.most_batches<=4 and out.touch~=nil,"the drop flies and lands: "..tostring(out.stop))
        local with=path_errors(out)
        check(#with>=out.air-1,"path data on every air step but at most the first: "..#with.." of "..out.air)
        for _,x in ipairs(with) do
            check(x.error==0,string.format("air tick %d: path %d steps, true %d",x.j,x.k,x.truth))
        end
        check(trick_of(out)=="done" and out.snap<.01,"the held Invert is done, not cut: "..trick_of(out)
            ..string.format(" snap %.3f",out.snap or -1))
        local l=landing_of(out.landing[1])
        check(l~=nil and l.path>0 and l.first~="-" and tonumber(l.first)~=nil,"the line: path N > 0 and a first hit: "
            ..tostring(out.landing[1]))
    end)
    -- A 2 m roll-off at 4 m/s, no hop (vy0 0, the flat rule never gates it): a bar picked too late for the air left is
    -- refused by the floor hit on its path, where today it starts and is cut; a held Invert lets go and is done.
    case("a 2 m roll-off: a late bar is refused by a real floor hit and a held Invert is done",function()
        local late=walk({name="rolloff2|bar tap at 26",terrain=ROLL,speed=4,from=5,trick="bar",at=26,hold=3})
        check(late.stop==nil and late.touch~=nil and late.flight~=nil,"the roll-off flies and lands")
        check(late.flight.too_late==1 and #late.flight.tricks==0,"the late bar is too_late: "..tostring(late.flight.too_late)
            .." "..#late.flight.tricks)
        local held=walk({name="rolloff2|invert held at 2",terrain=ROLL,speed=4,from=5,trick="invert",at=2,hold=true})
        check(held.stop==nil and trick_of(held)=="done" and held.snap<.01,"the held Invert is done: "..trick_of(held))
        local with=path_errors(held)
        check(#with>=held.air-1,"path data on every air step but at most the first: "..#with.." of "..held.air)
        local l=landing_of(held.landing[1])
        check(l~=nil and l.path>0,"decided by the path: "..tostring(held.landing[1]))
    end)
    -- T8 on real flights. Without path data the refusal is 675d99cc's; the let-go and the re-grip may take the wheel
    -- rays' estimate (A4), so a trick's outcome and the TOUCH line may differ and are not compared: the take-off, the
    -- tricks started and when, and every refusal count are.
    local function started(line)
        return (line:gsub(" s caught late"," s"):gsub(" s caught"," s"):gsub(" s done"," s"):gsub(" s cut"," s"))
    end
    case("T8 on real flights: with every landing batch refused, the drop and the roll-off refuse as 675d99cc did",function()
        for _,r in ipairs(refused_runs()) do
            local out=walk(r)
            local pin=PINS[r.name]
            check(pin~=nil and #pin==4,"a pin for "..r.name)
            check(out.stop==nil and #out.lines==4,r.name..": "..#out.lines.." lines")
            check(out.lines[1]==pin[1],r.name..": the take-off\n  got "..tostring(out.lines[1]).."\n  pin "..pin[1])
            check(started(out.lines[3])==started(pin[3]),r.name..": the tricks and refusals\n  got "..tostring(out.lines[3])
                .."\n  pin "..pin[3])
            local l=landing_of(out.landing[1])
            check(l~=nil and l.fresh==0 and l.carried==0 and l.refused>0 and l.path==0 and l.bound==0,
                r.name..": refused, no path: "..tostring(out.landing[1]))
        end
        -- The kerb without path data: a held Invert still lets go by the wheel ray (675d99cc drew it 0.84 rad over on
        -- the last air step and snapped 0.78 m, on the smoothstep kerb). The wheel rays see the kerb top in their last
        -- 0.75 m only. On the smoothstep kerb it was not back upright in time (cut, a 1 cm snap); since amendment 2 the
        -- kerb is a true one, its top reaching the wheel rays without the smoothstep's 3 cm ramp, and the Invert is done
        -- with no snap (measured). With every batch refused no row reaches the adapter, so the face itself changes nothing.
        local out=walk({name="up0.2 refused|invert held at 6",terrain=KERB,speed=4,hop=30,trick="invert",at=6,hold=true,
            refused=true})
        check(out.stop==nil and trick_of(out)=="done" and out.snap<.01,"the kerb's held Invert lets go by the wheel ray: "
            ..trick_of(out)..string.format(" snap %.3f",out.snap or -1))
        local l=landing_of(out.landing[1])
        check(l~=nil and l.wheel>0 and l.path==0,"decided by the wheel rays: "..tostring(out.landing[1]))
        -- The same on the smoothstep kerb the round's first walker used (its 3 cm ramp; the second review of amendment
        -- 2 asked to keep it): with no path data the Invert is still cut, with the 1 cm snap measured before amendment
        -- 2, where 675d99cc snapped 0.78 m.
        local smooth_kerb=walk({name="up0.2 smoothstep refused|invert held at 6",terrain={at=4.0,h0=0,h1=.2,len=.03},
            speed=4,hop=30,trick="invert",at=6,hold=true,refused=true})
        check(smooth_kerb.stop==nil and trick_of(smooth_kerb)=="cut" and smooth_kerb.snap<.05,"the smoothstep kerb's held "
            .."Invert lets go by the wheel ray: "..trick_of(smooth_kerb)..string.format(" snap %.3f",smooth_kerb.snap or -1))
        l=landing_of(smooth_kerb.landing[1])
        check(l~=nil and l.wheel>0 and l.path==0,"the smoothstep kerb, decided by the wheel rays: "
            ..tostring(smooth_kerb.landing[1]))
    end)
    -- T6', the last picks on the 0.2 m kerb at 4 m/s (amendment 1): a tapped barspin picked with NEED.bar-3 to
    -- NEED.bar+3 true steps left. A pick the adapter accepts must come round and re-grip in the air (caught, not cut and
    -- not caught late); one it refuses must really have had fewer than NEED.bar+3 steps. The kerb's estimate on these
    -- steps comes from the front hub's path over the low ground (its wheel ray sees that ground 0.2 m under the top, so
    -- the cushion is counted against it: amendment 1's lower floor), one step early. Since amendment 2 the kerb is a
    -- true one, and on 15 of its air steps the rear hub's first row is the kerb's face (the record's face 15).
    case("T6' last picks on the 0.2 m kerb: an accepted barspin is caught in the air, a refused one had no room",function()
        local need=math.floor(Adapter.channels.need.bar*60+.5)
        local base=walk({name="up0.2|no trick",terrain=KERB,speed=4,hop=30})
        check(base.stop==nil and base.touch~=nil,"the kerb hop lands")
        local take=base.air_ticks[1]
        local accepted,refused=0,0
        for d=-3,3 do
            local left=need+d
            local out=walk({name="up0.2|bar tap with "..left.." left",terrain=KERB,speed=4,hop=30,trick="bar",
                at=base.touch-take-left,hold=3})
            check(out.stop==nil and out.most_batches<=4 and out.touch==base.touch,
                "the same flight with the pick: touch "..tostring(out.touch).." against "..base.touch)
            check(out.trick_from~=nil and out.touch-out.trick_from==left,"picked with "..left.." true steps left: "
                ..tostring(out.trick_from and out.touch-out.trick_from))
            local f=out.flight
            check(f~=nil,"a flight record")
            if #f.tricks>0 then
                accepted+=1
                check(f.tricks[1].outcome=="caught" and f.too_late==0,string.format(
                    "NEED.bar%+d (%d steps left): accepted, so caught in the air: %s",d,left,f.tricks[1].outcome))
            else
                refused+=1
                check(f.too_late==1 and left<need+3,string.format("NEED.bar%+d (%d steps left): refused, with fewer than "
                    .."NEED.bar+3 steps: too_late %d",d,left,f.too_late))
            end
        end
        check(accepted>0 and refused>0,"the seven walks both accept and refuse: "..accepted.." "..refused)
    end)
    -- What gave an air step's path estimate, for the messages and the known-limit table: each hub's first row that is
    -- not clear, its kind (a floor, or any other hit: a face) and the arc's own count to it, then the estimate k. A
    -- floor's k above its arc's count is amendment 1's lead (k = max(ka, kl)).
    local function why_of(s,k)
        local L=s and s.contact and s.contact.landing
        if type(L)~="table" or L.status~="available" or type(L.rows)~="table" then return "no rows" end
        local shift=L.carried==true and L.carried_seconds or 0
        local parts={}
        for hub=1,2 do
            local first
            for i=1,#L.rows do local row=L.rows[i];if row.hub==hub and row.hit~=false then first=row;break end end
            local name=hub==1 and "front" or "rear"
            if first==nil then parts[#parts+1]=name.." clear"
            elseif first.hit~=true or first.unknown then parts[#parts+1]=name.." unknown"
            else
                local t_hit=first.t0+first.fraction*(first.t1-first.t0)-shift
                local ka=math.max(0,math.ceil(t_hit/STEP-1e-6))
                -- A face where the arc still rises at 1 m/s or more gives nothing (amendment 3): 'face rising'.
                local kind=first.normal[2]>=.5 and "floor" or (s.v and s.v[2]-9.8*t_hit>=1 and "face rising" or "face")
                parts[#parts+1]=string.format("%s %s ka %d",name,kind,ka)
            end
        end
        return table.concat(parts,", ").." -> k "..tostring(k)
    end
    -- The error on every air step from the second (path estimate less the true steps left), its range, and the steps
    -- outside -6..+1 with what gave each.
    local function measure(out)
        local lo,hi,n,bad=math.huge,-math.huge,0,{}
        for _,x in ipairs(path_errors(out)) do
            local nth=x.j-out.air_ticks[1]+1
            if nth>=2 then
                n+=1;lo=math.min(lo,x.error);hi=math.max(hi,x.error)
                if x.error<-6 or x.error>1 then
                    bad[#bad+1]=string.format("step %d %+d (%s)",nth,x.error,why_of(out.seen[x.j],x.k))
                end
            end
        end
        return lo,hi,n,bad
    end
    local function bad_text(bad)
        if #bad==0 then return "none" end
        if #bad<=2 then return table.concat(bad,"; ") end
        return string.format("%d steps, %s; ...; %s",#bad,bad[1],bad[#bad])
    end
    -- T6', the kerb (amendments 1 and 2): on every air step from the second to the last, the path's estimate less the
    -- true steps left within -6..+1 (late is the side that costs tricks: +1 is hard; early, -6 allows amendment 1's
    -- lower floor and a chord that meets a lip the arc clears by a few centimetres), on the 0.2 m kerb at 4 m/s with a
    -- held Invert and on a sweep of true kerbs: 0.1, 0.2 and 0.4 m at 2, 4 and 6 m/s, and 0.6 m at 2 and 4 m/s. Each
    -- sweep run is placed so that the tyre that lands first ('front' or 'rear') meets the top near the edge (0 to 0.1 m
    -- past it) or far from it (0.5 m or more). The placements come from a scan of 700 walks on true kerbs with the
    -- terrain review's placements (round18-20261129\amend2-coder, am2_scan_tests.lua and pick_sweep.py). Amendment
    -- 1's near placements stay beside them where they are inside the range on a true kerb (0.1 m at 6.21, 0.2 m at
    -- 3.88, 0.4 m at 1.53 and 5.55: the second review walked them at 0..+1, amend2-review-tests rv_probe.log);
    -- its other two (0.1 m at 1.75, 0.2 m at 2.55) are known limits, below. A run whose tyre strikes the face more
    -- than 0.10 m under the top (a crash, not a landing; the scan's 18 such runs measured -1..0) or that lands before
    -- the kerb is not in the list. d is the landing hub's height over the top plus the radius at the touch. Every check
    -- but the range runs first; the range is the case's last check, with every run's measured range in its message.
    local SWEEP={
        {.1,2,2.70,"front","near"},{.1,4,4.00,"rear","near"},{.1,6,6.225,"rear","near"},
        {.2,2,2.60,"front","near"},{.2,4,3.90,"rear","near"},{.2,6,6.90,"front","near"},
        {.4,2,1.50,"rear","near"},{.4,4,3.50,"rear","near"},{.4,6,6.45,"front","near"},
        {.6,2,2.25,"front","near"},{.6,4,4.00,"front","near"},
        {.1,6,6.21,"rear","near"},{.2,4,3.88,"rear","near"},{.4,2,1.53,"rear","near"},{.4,6,5.55,"rear","near"},
        {.1,2,2.30,"front","far"},{.1,4,4.60,"front","far"},{.1,6,6.75,"front","far"},
        {.2,2,2.30,"front","far"},{.2,4,4.50,"front","far"},{.2,6,6.60,"front","far"},
        {.4,2,2.05,"front","far"},{.4,4,4.10,"front","far"},{.4,6,6.15,"front","far"}}
    Tests.sweep=SWEEP
    -- The known limits (amendment 2): runs that cannot be brought inside -6..+1, taken out of the asserted list and
    -- printed as a table (KNOWN lines: the measured range and, for each step outside, what gave its estimate). Each
    -- one's rule, as measured (Test\README.md, round eighteen, amendment 2):
    -- - a grazing apex (late, +2 or +3): the landing tyre's arc tops out within the contact gap over the top, so the
    --   wheel is grounded (separation under 0.005 m, rising under 0.05 m/s) steps before the arc reaches the plane that
    --   ka counts to. The floor's ka rule of the base contract (the 0.6 m kerbs, +2 and +3);
    -- - a pitching hub path (late, +1..+3 on the pit's 16 steps): the bike pitches nose down at 0.48 to 0.14 rad/s
    --   from its take-off, and each hub's path is cast with the centre of mass's velocity, so the front tyre comes down
    --   sooner than its arc ("Decided, and not built": each hub with its own point velocity);
    -- - amendment 1's lead on the last air steps (late, +2 on one step): a floor's k is max(ka, kl), and the landing
    --   law's kl with its lead counts 3 or 4 where the arc counts 1 or 2 and the tyre is down in 1 or 2 (the 0.1 m kerb
    --   at 1.75 m: its last air step, the bike pitching at 0.9 rad/s and the counts taking the centre of mass's
    --   velocity, "Decided, and not built"; the 0.2 m kerb at 2.55 m: step 37 of 38, kl 4 against ka 2).
    -- The second terrain review of amendment 2 (round18-20261129\amend2-review-terrain, rv2_ba and rv2_picks3; the
    -- fixer walked them again and read the same lines) added these, each named after its rule and none of them
    -- fixable inside the amendments' rules:
    -- - amendment 1's lead at a face's foot (late, +3): the 0.1 m kerb at 2.75 m and 2 m/s, where the front path's
    --   first row is the low floor at the face's foot and the landing law's kl is 3 steps over ka (a held Invert cut,
    --   three barspins caught late, as before amendment 2);
    -- - a pitching hub path over a thin top (late, +20 on two steps): a 0.58 m wall 0.10 m long at 2.20 m and 2 m/s,
    --   the fresh batch's front rows missing the top (two barspins cut; 17 before amendment 2).
    -- Six more were known limits of amendment 2 (early, -29 to -42): a take-off just before a face, where the rising
    -- front tyre's path crosses the face under its top. Since amendment 3 (A2''') the face itself gives no landing,
    -- and they are asserted cases (RISING below).
    -- The kerbs the tyre crests are asserted below. On the 0.56 m wall it sees the street behind the wall
    -- instead of the narrow top, so the estimate can still be late.
    local KNOWN={
        {name="kerb 0.1 m 2 m/s at 1.75 (amendment 1's rear near)",terrain=true_kerb(1.75,.1),speed=2},
        {name="kerb 0.2 m 2 m/s at 2.55 (amendment 1's front near)",terrain=true_kerb(2.55,.2),speed=2},
        {name="kerb 0.6 m 2 m/s at 2.00 (the reviewer's +23)",terrain=true_kerb(2.00,.6),speed=2},
        {name="kerb 0.6 m 4 m/s at 3.00 (front far)",terrain=true_kerb(3.00,.6),speed=4},
        {name="pit to +0.2 m 2 m/s at 1.20 (the reviewer's +31)",terrain=true_pit(1.20,.2),speed=2},
        {name="kerb 0.1 m 2 m/s at 2.75 (the lead at a face's foot)",terrain=true_kerb(2.75,.1),speed=2},
        {name="wall 0.58 m by 0.10 m 2 m/s at 2.20 (a pitching hub path over a thin top)",
            terrain={base=0,steps={{2.20,.58},{2.30,-.58}}},speed=2},
        {name="wall 0.56 m by 0.10 m 4 m/s at 3.00 (a face met rising, then the top: A2''')",
            terrain={base=0,steps={{3.00,.56},{3.10,-.56}}},speed=4}}
    Tests.known=KNOWN
    case("T6' the kerb: the path's estimate is within -6..+1 steps of the touch from the second air step",function()
        local measured,outside,early={},{},{}
        local function ranged(name,tag,out,every)
            local with=path_errors(out)
            if every then
                check(#with>=out.air-1,name..": path data on every air step but at most the first: "..#with.." of "..out.air)
            end
            check(#with>=10,name..": a path estimate on at least 10 air steps: "..#with)
            local lo,hi,_,bad=measure(out)
            measured[#measured+1]={name=name,lo=lo,hi=hi,with=#with,air=out.air}
            local text=string.format("%s %d..%+d",tag,lo,hi)
            print(string.format("MEASURED|%s|air %d|%d..%+d",name,out.air,lo,hi))
            if lo<-6 or hi>1 then outside[#outside+1]=text.." ["..bad_text(bad).."]" end
            if lo<-3 then early[#early+1]=text end
            return text
        end
        local texts={}
        local out=walk({name="up0.2|invert held at 6",terrain=KERB,speed=4,hop=30,trick="invert",at=6,hold=true})
        check(out.stop==nil and out.touch~=nil and out.most_batches<=4 and out.landing_probes>0,"the kerb hop lands, at "
            .."most 4 batches a serial, 16-ray landing batches: "..tostring(out.stop).." "..out.most_batches)
        check(trick_of(out)=="done" and out.snap<.01,"the held Invert is done, not cut: "..trick_of(out))
        local l=landing_of(out.landing[1])
        check(l~=nil and l.path>=30,"the line reads 'decided by path' on at least 30 steps: "..tostring(out.landing[1]))
        texts[#texts+1]=ranged("kerb 0.2 m 4 m/s, held Invert","0.2 4 Invert",out,true)
        for _,k in ipairs(SWEEP) do
            local h,v,at,hub,where=k[1],k[2],k[3],k[4],k[5]
            local name=string.format("kerb %.1f m %d m/s at %.3f (%s %s)",h,v,at,hub,where)
            local run=walk({name=name,terrain=true_kerb(at,h),speed=v,hop=30})
            check(run.stop==nil and run.touch~=nil and run.most_batches<=4 and run.landing_probes>0,name..": lands, at "
                .."most 4 batches a serial: "..tostring(run.stop).." "..run.most_batches)
            local p=run.touch_hubs[hub=="front" and 1 or 2]
            local d,past=p[2]-h-World.wheel_radius,p[3]-(at+.03)
            check(d>-.10 and d<.035 and (where=="near" and past>=0 and past<=.1 or where=="far" and past>=.5),
                string.format("%s: the %s tyre meets the top %.3f m past the edge (d %.3f)",name,hub,past,d))
            texts[#texts+1]=ranged(name,string.format("%.1f %d %s %s",h,v,hub,where),run)
        end
        -- The known limits: walked and printed, their range not asserted.
        for _,r in ipairs(KNOWN) do
            local run=walk({name=r.name,terrain=r.terrain,speed=r.speed,hop=30})
            check(run.stop==nil and run.touch~=nil and run.most_batches<=4,r.name..": lands, at most 4 batches a serial: "
                ..tostring(run.stop).." "..run.most_batches)
            local lo,hi,_,bad=measure(run)
            r.lo,r.hi,r.bad=lo,hi,bad
            print(string.format("KNOWN|%s|air %d|%d..%+d|%s",r.name,run.air,lo,hi,bad_text(bad)))
        end
        Tests.kerb_measured=measured
        print("UNDER-3|"..(#early>0 and table.concat(early,", ") or "none"))
        check(#outside==0,"outside -6..+1 from the second air step (height, speed, landing tyre, placement): "
            ..table.concat(outside,", ").." | measured: "..table.concat(texts,", "))
    end)
    -- The face is on the way up and a later chord sees the top. Discarding that chord gave a landing
    -- 8 to 23 steps late. The two shortest flights started an Invert that snapped 0.783 m at the touch.
    case("quick hops move across the riding line only for a single trigger",function()
        for _,speed in {0,4} do
            for _,side in {"left","right","both"} do
                local name=string.format("R3 %s at %d m/s",side,speed)
                local out=walk({name=name,speed=speed,side=side,hop=30,trace=false})
                local flight=out.flight
                check(not out.stop and out.touch and flight and flight.hop=="quick" and #flight.tricks==0,
                    name.." did not land cleanly: "..tostring(out.stop))
                if side=="both" then
                    check(flight.across==nil and flight.rise>.60,name.." should go straight up")
                else
                    local distance=(flight.across or 0)*(side=="left" and -1 or 1)
                    check(distance>.30 and distance<.55 and flight.rise>.5 and flight.rise<.62,
                        string.format("%s moved %.3f m and rose %.3f m",name,distance,flight.rise))
                end
            end
        end
    end)
    case("a rising face followed by its top keeps the tricks that fit and refuses late starts",function()
        for _,p in ipairs({
            {height=.6,speed=4,at=3.35,air=22,late=2},
            {height=.6,speed=2,at=1.85,air=22,late=2},
            {height=.5,speed=4,at=2.70,air=30,late=1},
        }) do
            local name=string.format("kerb %.1f m %d m/s at %.2f",p.height,p.speed,p.at)
            local terrain=true_kerb(p.at,p.height)
            local held=walk({name=name,terrain=terrain,speed=p.speed,hop=30,trick="invert",at=2,hold=true})
            check(held.stop==nil and held.touch and held.air==p.air and held.most_batches<=4,
                name..": unchanged flight and batch limit")
            local lo,hi,n=measure(held)
            check(n>0 and lo>=-1 and hi<=p.late,string.format("%s: landing error %d..%+d",name,lo,hi))
            local fit=p.air==30
            local outcome=trick_of(held)
            check(held.snap<.01 and (fit and outcome=="done" or not fit and outcome=="none" and held.flight.too_late==1),
                string.format("%s: held Invert %s, snap %.3f m",name,outcome,held.snap))
            for at=2,held.air-1 do
                local tap=walk({name=name,terrain=terrain,speed=p.speed,hop=30,trick="bar",at=at,
                    hold=3,tail=3,trace=false})
                local left=held.air-at
                local enough=left>=math.floor(Adapter.channels.need.bar*60+.5)
                local result=trick_of(tap)
                check(tap.stop==nil and tap.touch==held.touch and (enough and result=="caught"
                    or not enough and result=="none" and tap.flight.too_late==1),
                    string.format("%s: barspin with %d steps left: %s",name,left,result))
            end
        end
    end)
    -- The reviewer's worst late runs (amendment 2), as pinned cases. The 0.4 m kerb at 4.40 m and 4 m/s (+12 before) is
    -- within -6..+1; the 0.6 m kerb at 2.00 m and 2 m/s (+23 before) is a known limit for its range (a grazing apex,
    -- KNOWN above), but its picks are walked: a barspin tapped on every air step is either refused or caught in the
    -- air, never cut and never caught late, and a held Invert from the second air step is done or refused, never cut.
    -- The pit to a ledge 0.2 m higher (+31 before) is a known limit for its range too (a pitching hub path, KNOWN
    -- above), and its picks are walked the same way, but one rule is not met there: a barspin picked with 21 true steps
    -- left is accepted and caught late (the front tyre comes down sooner than its arc). So on the pit an accepted
    -- barspin may be caught late, never cut, and each late one is named in the PICKS line (LATE), where the trick cost
    -- stays in sight on every run.
    case("the reviewer's worst late runs: no accepted barspin is cut or late, a held Invert is done or refused",function()
        local PINNED={{name="kerb 0.4 m 4 m/s at 4.40",terrain=true_kerb(4.40,.4),speed=4,ranged=true},
            {name="kerb 0.6 m 2 m/s at 2.00",terrain=true_kerb(2.00,.6),speed=2,ranged=false},
            {name="pit to +0.2 m 2 m/s at 1.20",terrain=true_pit(1.20,.2),speed=2,ranged=false,late_known=true}}
        for _,p in ipairs(PINNED) do
            local base=walk({name=p.name,terrain=p.terrain,speed=p.speed,hop=30})
            check(base.stop==nil and base.touch~=nil and base.most_batches<=4 and base.landing_probes>0,p.name
                ..": lands, at most 4 batches a serial: "..tostring(base.stop).." "..base.most_batches)
            if p.ranged then
                local lo,hi,n,bad=measure(base)
                check(n>=10 and lo>=-6 and hi<=1,string.format("%s: within -6..+1 from the second air step: %d..%+d on %d "
                    .."steps (%s)",p.name,lo,hi,n,bad_text(bad)))
            end
            local held=walk({name=p.name.."|invert held at 2",terrain=p.terrain,speed=p.speed,hop=30,trick="invert",at=2,
                hold=true})
            local t=trick_of(held)
            check(held.stop==nil and held.flight~=nil and (t=="done" or t=="none" and held.flight.too_late==1),
                p.name..": the held Invert is done or refused: "..t)
            local accepted,refused,late=0,0,{}
            for k=2,base.air do
                local out=walk({name=p.name.."|bar tap at "..k,terrain=p.terrain,speed=p.speed,hop=30,trick="bar",at=k,
                    hold=3,tail=3,trace=false})
                local f=out.flight
                check(out.stop==nil and out.touch==base.touch and f~=nil,p.name..": the same flight with a barspin at "..k)
                if #f.tricks>0 then
                    accepted+=1
                    local o=f.tricks[1].outcome
                    if p.late_known and o=="late" then
                        late[#late+1]=string.format("step %d, %d left",k,base.touch-out.trick_from)
                    else
                        check(o=="caught",string.format("%s: a barspin at air step %d (%d true steps left) accepted, so "
                            .."caught in the air: %s",p.name,k,base.touch-out.trick_from,o))
                    end
                else refused+=1 end
            end
            print(string.format("PICKS|%s|barspins accepted %d, refused %d; held Invert %s%s",p.name,accepted,refused,t,
                p.late_known and "; LATE "..(#late>0 and table.concat(late,", ") or "none") or ""))
        end
    end)
    -- Amendment 3 (A2'''): a take-off just before a face. The rising front tyre's path crosses the face a few
    -- centimetres under its top; amendment 2 counted that as the front hub's landing, 0 to 7 steps away, while the
    -- walked bike flew on for 20 to 42 more (a wheel rising faster than 0.05 m/s is never grounded), and refused
    -- barspins with 27 to 43 true steps left and a held Invert (-29 to -42, the second terrain review of amendment 2,
    -- round18-20261129\amend2-review-terrain rv2_ba_after.log and rv2_picks*.log). Now a face met while the arc still
    -- rises at 1 m/s or more gives that hub nothing. The geometries are the review's (its suites\rv2_ba_tests.lua).
    -- Each run: within -6..+1 from the second air step; a held Invert from the second air step is done; a barspin
    -- tapped on every air step is accepted and caught when it has NEED.bar + 3 or more true steps left, and no
    -- accepted one is cut or caught late.
    local RISING={
        {name="stairs up 2 x 0.2 m 4 m/s at 2.55",terrain={base=0,steps={{2.58,.2},{2.98,.2}}},speed=4},
        {name="kerb 0.3 m 2 m/s at 1.60",terrain=true_kerb(1.60,.3),speed=2},
        {name="kerb 0.2 m 4 m/s at 2.60",terrain=true_kerb(2.60,.2),speed=4},
        {name="kerb 0.4 m 6 m/s at 3.90",terrain=true_kerb(3.90,.4),speed=6},
        {name="block 0.3 m by 0.12 m 6 m/s at 3.70",terrain={base=0,steps={{3.73,.3},{3.85,-.3}}},speed=6},
        {name="wall 0.40 m by 0.10 m 4 m/s at 3.00 (the arc clears it)",terrain={base=0,steps={{3.00,.4},{3.10,-.4}}},
            speed=4}}
    Tests.rising=RISING
    case("amendment 3: a face met rising is no landing; the take-offs before a face are in range and keep their picks",
        function()
        local need=math.floor(Adapter.channels.need.bar*60+.5)
        for _,p in ipairs(RISING) do
            local base=walk({name=p.name,terrain=p.terrain,speed=p.speed,hop=30})
            check(base.stop==nil and base.touch~=nil and base.most_batches<=4 and base.landing_probes>0,p.name
                ..": lands, at most 4 batches a serial: "..tostring(base.stop).." "..base.most_batches)
            local lo,hi,n,bad=measure(base)
            print(string.format("MEASURED|%s|air %d|%d..%+d",p.name,base.air,lo,hi))
            check(n>=10 and lo>=-6 and hi<=1,string.format("%s: within -6..+1 from the second air step: %d..%+d on %d "
                .."steps (%s)",p.name,lo,hi,n,bad_text(bad)))
            local held=walk({name=p.name.."|invert held at 2",terrain=p.terrain,speed=p.speed,hop=30,trick="invert",at=2,
                hold=true})
            check(held.stop==nil and trick_of(held)=="done" and held.snap<.01,p.name..": the held Invert is done: "
                ..trick_of(held)..string.format(" snap %.3f",held.snap or -1))
            local accepted,refused,most_refused=0,0,nil
            for k=2,base.air do
                local out=walk({name=p.name.."|bar tap at "..k,terrain=p.terrain,speed=p.speed,hop=30,trick="bar",at=k,
                    hold=3,tail=0,trace=false})
                local f=out.flight
                check(out.stop==nil and out.touch==base.touch and f~=nil and out.trick_from~=nil,
                    p.name..": the same flight with a barspin at "..k)
                local left=base.touch-out.trick_from
                if #f.tricks>0 then
                    accepted+=1
                    check(f.tricks[1].outcome=="caught",string.format("%s: a barspin at air step %d (%d true steps left) "
                        .."accepted, so caught in the air: %s",p.name,k,left,f.tricks[1].outcome))
                else
                    refused+=1
                    if most_refused==nil or left>most_refused then most_refused=left end
                    check(left<need+3,string.format("%s: a barspin at air step %d with %d true steps left (NEED.bar+3 is "
                        .."%d) is caught, not refused: too_late %d",p.name,k,left,need+3,f.too_late))
                end
            end
            print(string.format("PICKS|%s|barspins accepted %d, refused %d (most steps left on a refused one: %s); held "
                .."Invert %s",p.name,accepted,refused,tostring(most_refused),trick_of(held)))
        end
    end)
    -- The reviewer's worst early runs (amendment 2), as pinned cases: the 0.3 m by 2 m hump at 3.20 m and 6 m/s (-37
    -- before) and the 2 m drop with its edge at 4.10 m at 4 m/s (-30 before; a smoothstep edge, as the drop cases
    -- keep). No air step is under -3, and a barspin tapped on steps that amendment 1 refused (the hump's 2 and 3, the
    -- drop's 36 and 38) is accepted and caught.
    case("the reviewer's worst early runs: no air step under -3, and barspins refused before are caught",function()
        local PINNED={{name="hump 0.3 m by 2 m 6 m/s at 3.20",terrain=hump(3.20,.3,2),speed=6,steps={2,3}},
            {name="drop 2 m 4 m/s at 4.10",terrain={at=4.10,h0=2,h1=0,len=.05},speed=4,steps={36,38}}}
        for _,p in ipairs(PINNED) do
            local base=walk({name=p.name,terrain=p.terrain,speed=p.speed,hop=30})
            check(base.stop==nil and base.touch~=nil and base.most_batches<=4 and base.landing_probes>0,p.name
                ..": lands, at most 4 batches a serial: "..tostring(base.stop).." "..base.most_batches)
            local lo,hi,n=measure(base)
            print(string.format("MEASURED|%s|air %d|%d..%+d",p.name,base.air,lo,hi))
            check(n>=10 and lo>=-3,string.format("%s: no air step under -3: %d..%+d on %d steps",p.name,lo,hi,n))
            for _,k in ipairs(p.steps) do
                local out=walk({name=p.name.."|bar tap at "..k,terrain=p.terrain,speed=p.speed,hop=30,trick="bar",at=k,
                    hold=3,tail=3,trace=false})
                local f=out.flight
                check(out.stop==nil and out.touch==base.touch and f~=nil and #f.tricks>0 and f.tricks[1].outcome=="caught",
                    string.format("%s: a barspin at air step %d is accepted and caught: %s",p.name,k,
                    f and f.tricks[1] and f.tricks[1].outcome or "refused"))
            end
        end
    end)
    -- Amendment 2: no walked run in this suite has a hub grounded on a face (the old smoothstep's spurious touch), and
    -- the count is printed. The tally covers every walk above. On a true kerb it cannot be anything but 0: a gravity
    -- ray is level in z, so the seam never cuts it at an edge, and a ray that starts under the ground meets it at
    -- fraction 0 with an up normal (the second review of amendment 2). It says something only for the smoothstep
    -- walks (T7's astride hops, the drop, the roll-off, T8's smoothstep kerb and the hump).
    case("no walked run has a hub grounded on a face",function()
        local t=Tests.faces
        print(string.format("FACE-GROUNDED|%d runs, %d steps, of %d walks",#t.runs,t.steps,t.walks))
        check(t.walks>0 and t.steps==0 and #t.runs==0,"walked runs with a hub grounded on a face: "
            ..table.concat(t.runs,", "))
    end)
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false}
end
return Tests
