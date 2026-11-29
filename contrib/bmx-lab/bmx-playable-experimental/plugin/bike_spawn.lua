-- Derived spawn/visual owner with an explicit external follow-trial handoff.
-- No follow, force or contact API is called by this module. The private floor
-- trial uses one pre-create world ray; it does not qualify contact or support.
local M=require("./force_math")
local G=require("./bike_geometry")
local Visual=require("./bike_visual")
local MountSurface=require("./mount_surface")
local S={} local Runtime={} Runtime.__index=Runtime
-- Legacy and unmounted visuals stay within 512 m of the original spawn COM.
-- Explicit session Follow visuals bound each step from the last accepted sample.
local ENVELOPE_M=512
-- Steepest ground to mount on. The survey's Rec.PLAYABLE_GRADE_SLOPE_DEG must agree: a slope the survey passes and
-- this refuses spends a mount for nothing.
local GRADE_SLOPE_DEG=12
-- How far from the rider any part of the bike may spawn on a slope.
local GRADE_FOOTPRINT_M=.9
-- LUA-5(a) never ships without the measured provisional Follow offset. Only a
-- reviewed trial copy changes this literal; the tracked spawn stays airborne.
local FLOOR_SPAWN_QUALIFIED=true
local FLOOR_RAY_DOWN_M=3
local FLOOR_MAX_DROP_M=2
local FLOOR_CLEARANCE_M=.02
local FLOOR_HIT_LIFETIME_MS=100
S.limits=table.freeze({envelope_m=ENVELOPE_M,grade_slope_deg=GRADE_SLOPE_DEG})
-- Create refusals after which no body exists and the SDK holds nothing for this mod to clean up: it reserved nothing,
-- or kept what it reserved itself. "retry" refusals reserved nothing and may pass later. The others are for no free
-- slot this launch ("restart"), and for a world that refuses another allocation after a partial creation or a failed
-- re-activation ("change_level": the SDK allows one again in a new world, but this mod's rides do not carry on past a
-- level change, so the Entry asks for a restart). Today's SDK says those in sentences; the codes beside them are the
-- names it gives them once they are codes. Any other refusal leaves the body unknown.
local CREATE_REFUSALS=table.freeze({body_preallocation_unavailable="retry",body_reuse_pending="retry",
    body_slots_exhausted="restart",
    ["the eight retained body slots are exhausted; native destruction is unproven"]="restart",
    body_allocation_prohibited="change_level",
    ["a previous partial allocation in this world prohibits another native allocation"]="change_level",
    ["partial native body creation retained in quarantine; allocation retry prohibited"]="change_level",
    ["partial native body creation retained and parked; allocation retry prohibited"]="change_level",
    body_reactivation_failed="change_level"})
function S.create_refusal(why) return type(why)=="string" and CREATE_REFUSALS[why] or nil end
-- Whether the runtime offers the "camera" collision preset: its limits() lists it in collision_presets. The SDK gives
-- an owned body the static world alone to collide with (mask 0x101) unless asked; traffic shapes carry categories
-- that share no bit with it (rays in trial t33), and in t29 the bike rode through a pickup truck that stopped the
-- rider. "camera" is the game's camera query filter (0x40080303), which takes in traffic. Anything but a list naming
-- "camera", a missing limits or one that raises included, is no: the body is then asked for as before the preset.
local function camera_preset(api)
    local limits=api.world.physics.limits
    if type(limits)~="function" then return false end
    local read,offered=pcall(function()
        local row=limits()
        local presets=type(row)=="table" and row.collision_presets
        if type(presets)~="table" then return false end
        for _,name in ipairs(presets) do if name=="camera" then return true end end
        return false
    end)
    return read and offered==true
end
-- Core binds the optional floor API from this same private literal. There is
-- no caller option and no second activation flag that can drift from Spawn.
function S.floor_spawn_qualified() return FLOOR_SPAWN_QUALIFIED end
local function xyz(v) return {v.x,v.y,v.z} end
local function vec(v) return typeof(v)=="vector" and M.vec(xyz(v),100000) end
local function canonical(x)
    return type(x)=="string" and x:match("^[1-9][0-9]*$")~=nil and #x<=20
        and (#x<20 or x<="18446744073709551615")
end
local function compare(a,b) if #a~=#b then return #a<#b and -1 or 1 end return a==b and 0 or (a<b and -1 or 1) end
local function equal_number(a,b) return a==b and (a~=0 or 1/a==1/b) end
local function same(a,b)
    if not a or not b or a.serial~=b.serial or a.time~=b.time or a.seconds~=b.seconds or a.mass~=b.mass then return false end
    for _,name in {"position","velocity","angular_velocity","inertia"} do
        for _,axis in {"x","y","z"} do if not equal_number(a[name][axis],b[name][axis]) then return false end end
    end
    for i=1,4 do if not equal_number(a.rotation[i],b.rotation[i]) then return false end end
    return true
end
-- The sample's part matrices in pose (neutral when nil), or nil and why when it
-- is not a valid measured body or pose. A caller that also places the parts
-- uses these, rather than building all eight matrices a second time from the
-- same sample.
local function valid_matrices(sample,pose)
    if type(sample)~="table" or typeof(sample.epoch)~="userdata" or not canonical(sample.serial)
        or not M.finite(sample.time) or sample.time<0 or not M.finite(sample.seconds)
        or math.abs(sample.seconds-1/60)>1e-7 or not M.finite(sample.mass) or math.abs(sample.mass-G.mass)>.001
        or not vec(sample.position) or not vec(sample.velocity) or not vec(sample.angular_velocity) or not vec(sample.inertia) then
        return nil,"Invalid measured bike body for follow visuals"
    end
    for i,axis in {"x","y","z"} do
        if math.abs(sample.inertia[axis]-G.inertia[i])>.001 then return nil,"Invalid measured bike body for follow visuals" end
    end
    if pose~=nil and not Visual.valid_pose(pose) then return nil,"Invalid presentation pose for follow visuals" end
    local matrices=Visual.from_sample(sample,pose)
    if not matrices then return nil,"Invalid measured bike body for follow visuals" end
    return matrices
end
-- Whether two presentation poses draw the same, nil being neutral.
local NEUTRAL=table.freeze(Visual.neutral())
local function same_pose(a,b)
    if a==b then return true end
    for key,value in NEUTRAL do
        if (a and a[key] or value)~=(b and b[key] or value) then return false end
    end
    -- The Invert's roll is not a neutral field (bike_visual.lua trick_frame), so it is compared here, nil being 0:
    -- without it a handoff pose rolled over counted as the same as an upright one and was not drawn.
    return (a and a.trick_roll or 0)==(b and b.trick_roll or 0)
end
local function valid(sample) return valid_matrices(sample)~=nil end
local function floor_root(api,root,actor_y)
    local world=type(api.world)=="table" and api.world or nil
    if not world or type(world.raycast)~="function" then return nil,"floor ray API unavailable" end
    local from=vector.create(root[1],actor_y+.5,root[3])
    local to=vector.create(root[1],actor_y-FLOOR_RAY_DOWN_M,root[3])
    local result=table.pack(pcall(world.raycast,from,to))
    if not result[1] then return nil,"floor ray refused or failed: "..tostring(result[2]) end
    if result.n~=2 then return nil,"floor ray returned a malformed result" end
    local hit=result[2]
    -- The existing API returns nil for both a miss and an unavailable query.
    -- Do not infer a floor, substitute actor height or try a second ray.
    if hit==nil then return nil,"floor ray missed or is unavailable" end
    if not vec(hit) then return nil,"floor ray returned an invalid hit" end
    if hit.y>actor_y then return nil,"floor ray hit is above the actor" end
    if actor_y-hit.y>FLOOR_MAX_DROP_M then return nil,"floor ray hit is too far below the actor" end
    if math.abs(hit.x-from.x)>.025 or math.abs(hit.z-from.z)>.025 or hit.y<to.y or hit.y>from.y then
        return nil,"floor ray hit is outside the bounded segment"
    end
    -- M1's provisional trial starts the body-frame origin 2 cm above the hit.
    -- Visual.definition adds the rotated COM. The authored wheel bottoms sit
    -- just below the origin; a point supplies no plane or support guarantee.
    local placed={root[1],hit.y+FLOOR_CLEARANCE_M,root[3]}
    if not M.vec(placed,99900) then return nil,"floor placement is outside body bounds" end
    for _,axle in {G.front_axle,G.rear_axle} do
        local clearance=placed[2]+axle[2]-G.wheel_radius-hit.y
        if clearance<0 or clearance>.02 then return nil,"authored wheels cannot clear the returned floor hit" end
    end
    return placed,nil,hit.y
end
local GRADE_POLICY="measured_plane_grade_v1"
local GRADE_EDGE_M=.003
local SURFACE_POLICY="wheel_support_v2"
local LONG_PLATFORM_POLICY="long_platform_support_v3"
local SURFACE_EDGE_M=.30
local SURFACE_SLOPE_DEG=35
local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function grade_clock(self)
    local time=type(self.api.time)=="table" and self.api.time or nil
    if not time or type(time.now)~="function" then return nil end
    local ok,now=pcall(time.now)
    local g=self.grade
    if not ok or not M.finite(now) or now<0 or now>9007199254740991
        or g and (now<g.at_ms or now>g.expires_ms) then return nil end
    return now
end
function Runtime:set_playable_grade(raw)
    if not FLOOR_SPAWN_QUALIFIED or not self.session_renewable or self.phase~="idle" or self.used or self.grade then
        return false,"Unused closed playable floor owner required"
    end
    if not plain(raw) then return false,"Measured grade packet required" end
    local long_platform=raw.surface==LONG_PLATFORM_POLICY
    local allowed={policy=true,surface=true,origin=true,actor_position=true,b=true,c=true,residual=true,heading=true,at_ms=true,expires_ms=true,
        support=long_platform or nil}
    for name in pairs(raw) do if not allowed[name] then return false,"Unknown grade field" end end
    local surface=raw.surface==SURFACE_POLICY or long_platform
    if raw.surface~=nil and not surface then return false,"Unknown wheel support policy" end
    if raw.policy~=GRADE_POLICY or not M.vec(raw.origin,99900) or not M.vec(raw.actor_position,99900)
        or not M.finite(raw.b) or not M.finite(raw.c) or not M.finite(raw.residual) or raw.residual<0
        or raw.residual>(surface and SURFACE_EDGE_M or GRADE_EDGE_M)
        or not M.finite(raw.heading) or not M.finite(raw.at_ms) or not M.finite(raw.expires_ms)
        or raw.at_ms<0 or math.abs(raw.expires_ms-raw.at_ms-45000)>1e-6 then
        return false,"Malformed or unqualified measured grade"
    end
    local slope=math.deg(math.atan(math.sqrt(raw.b*raw.b+raw.c*raw.c)))
    local support
    if long_platform then
        local function evidence_vector(v)
            if not plain(v) or #v~=3 or not M.vec(v,99900) then return false end
            for key in pairs(v) do if key~=1 and key~=2 and key~=3 then return false end end
            return true
        end
        if not evidence_vector(raw.origin) or not evidence_vector(raw.actor_position) then
            return false,"Long-platform origin and actor position must be plain measured vectors"
        end
        if raw.origin[1]~=raw.actor_position[1] or raw.origin[3]~=raw.actor_position[3] then
            return false,"Long-platform origin does not match the surveyed actor position"
        end
        local plane={a=raw.origin[2],b=raw.b,c=raw.c,residual=raw.residual}
        if not MountSurface.validate_support(raw.support,raw.actor_position,raw.heading,plane) then
            return false,"Long-platform support observations are missing or inconsistent"
        end
        -- Keep our own frozen copy: later caller changes cannot rewrite the accepted survey.
        support=MountSurface.support_packet(raw.support.floor,raw.support.closing,raw.actor_position,raw.heading,
            plane,raw.support.clearance_count)
        if not support then return false,"Long-platform support snapshot unavailable" end
    end
    local now=grade_clock(self)
    if not now or now<raw.at_ms or now>raw.expires_ms or slope>(surface and SURFACE_SLOPE_DEG or GRADE_SLOPE_DEG) or self.phase~="idle" then
        return false,"Grade slope, clock or owner unavailable"
    end
    self.grade=table.freeze({policy=GRADE_POLICY,origin=table.freeze(M.copy(raw.origin)),
        actor_position=table.freeze(M.copy(raw.actor_position)),b=raw.b,c=raw.c,residual=raw.residual,
        heading=raw.heading,at_ms=raw.at_ms,expires_ms=raw.expires_ms,slope_deg=slope,surface=raw.surface,support=support})
    return true
end
-- Whether the rider is still where the survey measured the grade, and if not, by how much they moved and turned. The
-- amounts go into the stop's reason: the user's session of 2026-11-16 (22:20:32.507) logged a Spawn stop whose cause
-- could not be read, and this is one of the stops it can have been.
local function grade_actor(self,actor)
    local g=self.grade
    local now=grade_clock(self)
    if not now then return false,"measured grade expired" end
    if not actor or not vec(actor.position) or not M.finite(actor.heading) then return false,"rider unreadable" end
    -- main.lua's tick cost dates this check by the clock just read (Core's reading of this tick), whether it finds the
    -- rider still or moved; a check that expired or could not read the rider returned above and is not dated. The
    -- last one dated before the floor query is the end of the window the rider must stay put in (tick_cost.lua).
    if self.tick_cost then self.tick_cost:rider_checked(now) end
    local dx,dz=actor.position.x-g.actor_position[1],actor.position.z-g.actor_position[3]
    local turn=(actor.heading-g.heading+math.pi)%(2*math.pi)-math.pi
    if dx*dx+dz*dz<=.25*.25 and math.abs(turn)<=math.rad(5) then return true end
    return false,string.format("rider moved %.2f m and turned %.1f deg since the survey (at most 0.25 m and 5 deg)",
        math.sqrt(dx*dx+dz*dz),math.deg(math.abs(turn)))
end
local function on_grade(g,hit)
    local expected=g.origin[2]+g.b*(hit.x-g.origin[1])+g.c*(hit.z-g.origin[3])
    return math.abs(hit.y-expected)<=GRADE_EDGE_M
end
local function surface_rotation(b,c,heading)
    local normal=M.unit({-b,1,-c})
    local tilt=M.normalized({normal[3],0,-normal[1],1+normal[2]})
    local sy,cy=math.sin(heading*.5),math.cos(heading*.5)
    return M.normalized({tilt[1]*cy-tilt[3]*sy,tilt[4]*sy,tilt[1]*sy+tilt[3]*cy,tilt[4]*cy}),normal
end
local function surface_place(self,floor_y)
    local g=self.grade
    local fx,fz=math.sin(self.floor_heading),math.cos(self.floor_heading)
    local rx,rz=fz,-fx
    local bank=g.b*rx+g.c*rz
    local rotation,normal=surface_rotation(g.b,g.c,self.floor_heading)
    local root={self.root[1],floor_y,self.root[3]}
    local gaps,turn_error
    -- Tilting moves the hubs horizontally. Three bounded passes measure the
    -- resulting positions instead of treating a distant ring as wheel contact.
    for pass=1,3 do
        local hits={}
        for i,axle in ipairs({G.front_axle,G.rear_axle}) do
            if self.phase~="loading_assets" or not grade_clock(self) then return nil,"Wheel placement cancelled or expired" end
            local at=M.add(root,M.turn(rotation,axle))
            local from=vector.create(at[1],self.floor_actor_y+.5,at[3])
            local to=vector.create(at[1],self.floor_actor_y-FLOOR_RAY_DOWN_M,at[3])
            local row=table.pack(pcall(self.api.world.raycast,from,to))
            local hit=row[2]
            if self.phase~="loading_assets" then return nil,"Wheel placement cancelled during measurement" end
            if not row[1] or row.n~=2 or not vec(hit) or math.abs(hit.x-from.x)>.025 or math.abs(hit.z-from.z)>.025
                or hit.y>from.y or hit.y<to.y or self.floor_actor_y-hit.y>FLOOR_MAX_DROP_M then
                return nil,"No ground under both wheels. Move a little and try mounting again."
            end
            local expected=g.origin[2]+g.b*(hit.x-g.origin[1])+g.c*(hit.z-g.origin[3])
            if math.abs(hit.y-expected)>.5 then return nil,"The ground changed while mounting. Try again." end
            hits[i]=xyz(hit)
        end
        local delta=M.sub(hits[1],hits[2])
        local span=delta[1]*fx+delta[3]*fz
        if span<.5 then return nil,"Not enough room for both wheels here." end
        local along=(delta[2]-bank*(delta[1]*rx+delta[3]*rz))/span
        local b,c=along*fx+bank*rx,along*fz+bank*rz
        if math.deg(math.atan(math.sqrt(b*b+c*c)))>SURFACE_SLOPE_DEG then
            return nil,"The wheel supports are too steep. Move a little and try again."
        end
        local next_rotation,next_normal=surface_rotation(b,c,self.floor_heading)
        turn_error=M.length(M.sub(normal,next_normal))
        rotation,normal=next_rotation,next_normal
        local heights={}
        for i,axle in ipairs({G.front_axle,G.rear_axle}) do
            local local_hub=M.turn(rotation,axle)
            local offset={root[1]+local_hub[1]-hits[i][1],local_hub[2]-hits[i][2],root[3]+local_hub[3]-hits[i][3]}
            heights[i]=(G.wheel_radius+.01-M.dot(offset,normal))/normal[2]
        end
        root[2]=math.max(heights[1],heights[2])
        gaps={.01+(root[2]-heights[1])*normal[2],.01+(root[2]-heights[2])*normal[2]}
    end
    if turn_error>.005 or gaps[1]>.04 or gaps[2]>.04 then
        return nil,"The wheels cannot settle here. Move a little and try again."
    end
    if g.surface==LONG_PLATFORM_POLICY then
        -- The narrow patch supplies ground, not a larger clear area. Keep the final
        -- tilted frame/rider and both full wheels inside the existing checked radius.
        local function inside(point,radius)
            local at=M.add(root,M.turn(rotation,point))
            local dx,dz=at[1]-g.origin[1],at[3]-g.origin[3]
            return M.finite(radius) and radius>=0 and M.vec(at,99900) and math.sqrt(dx*dx+dz*dz)+radius<=1.25
        end
        for _,capsule in ipairs(G.capsules) do
            if not inside(capsule.a,capsule.radius) or not inside(capsule.b,capsule.radius) then
                return nil,"Tilted capsule leaves the checked mounting area"
            end
        end
        for _,axle in ipairs({G.front_axle,G.rear_axle}) do
            if not inside(axle,G.wheel_radius) then return nil,"Tilted wheel leaves the checked mounting area" end
        end
    end
    self.grade_receipt=table.freeze({policy=g.surface,normal=table.freeze(normal),clearances=table.freeze(gaps),
        center_hit_y=floor_y,queries=7,residual_m=g.residual,
        slope_deg=math.deg(math.acos(normal[2])),native_collision_contact=false,
        support=g.support and table.freeze({version=3,known_floor_queries=16,required_hits=6,closing_queries=15,
            clearance_count=g.support.clearance_count}) or nil})
    return root,nil,floor_y,rotation
end
local function grade_place(self)
    local got,actor=pcall(self.api.skater.get)
    if not got or self.phase~="loading_assets" then return nil,"Grade actor/heading/freshness changed" end
    local still,moved=grade_actor(self,actor)
    if not still then return nil,"Grade actor/heading/freshness changed: "..moved end
    -- Keep the original center ray, above-actor/drop/segment checks and scalar
    -- floor_height meaning. It is not a globally level floor.
    local center,why,floor_y=floor_root(self.api,self.root,self.floor_actor_y)
    if self.phase~="loading_assets" then return nil,"Grade cancelled during center query" end
    if not center then return nil,why end
    local g=self.grade
    if g.surface==SURFACE_POLICY or g.surface==LONG_PLATFORM_POLICY then return surface_place(self,floor_y) end
    if not on_grade(g,vector.create(self.root[1],floor_y,self.root[3])) then return nil,"Center hit disagrees with measured plane by over 3 mm" end
    local normal=M.unit({-g.b,1,-g.c})
    local tilt=M.normalized({normal[3],0,-normal[1],1+normal[2]})
    local sy,cy=math.sin(self.floor_heading*.5),math.cos(self.floor_heading*.5)
    local rotation=M.normalized({tilt[1]*cy-tilt[3]*sy,tilt[4]*sy,tilt[1]*sy+tilt[3]*cy,tilt[4]*cy})
    if not rotation then return nil,"Measured plane orientation unavailable" end
    local base={self.root[1],floor_y,self.root[3]}
    local distances={}
    for i,axle in ipairs({G.front_axle,G.rear_axle}) do
        if self.phase~="loading_assets" or not grade_clock(self) then return nil,"Grade cancelled or expired before wheel query" end
        local at=M.add(M.add(base,M.mul(normal,FLOOR_CLEARANCE_M)),M.turn(rotation,axle))
        local from=vector.create(at[1],self.floor_actor_y+.5,at[3])
        local to=vector.create(at[1],self.floor_actor_y-FLOOR_RAY_DOWN_M,at[3])
        local row=table.pack(pcall(self.api.world.raycast,from,to))
        if self.phase~="loading_assets" then return nil,"Grade cancelled during wheel query" end
        local hit=row[2]
        if not row[1] or row.n~=2 or not vec(hit) or math.abs(hit.x-from.x)>.025 or math.abs(hit.z-from.z)>.025
            or hit.y<to.y or hit.y>from.y or self.floor_actor_y-hit.y>FLOOR_MAX_DROP_M or not on_grade(g,hit) then
            return nil,"Wheel hit missing, outside segment, or over 3 mm off measured plane"
        end
        -- A wheel's actual ground can be above the rider's center floor on an
        -- uphill grade. Its measured-plane agreement replaces no center actor check.
        distances[i]=M.dot(M.sub(M.add(base,M.turn(rotation,axle)),xyz(hit)),normal)-G.wheel_radius
    end
    local lift=math.min(FLOOR_CLEARANCE_M,FLOOR_CLEARANCE_M-math.max(distances[1],distances[2]))
    -- A tiny inward numerical margin keeps the original strict 0..2 cm bounds.
    lift-=1e-7
    if lift<0 or lift>FLOOR_CLEARANCE_M then return nil,"Grade lift outside original clearance" end
    local placed=M.add(base,M.mul(normal,lift))
    local clearances={distances[1]+lift,distances[2]+lift}
    for _,value in ipairs(clearances) do if value<0 or value>FLOOR_CLEARANCE_M then return nil,"Measured wheel clearance outside 0..2 cm" end end
    -- The bike sits at .75 m on flat ground, so any real slope tips a wheel past that. The survey's obstacle rays
    -- reach 1.25 m, which leaves .35 m of margin at this limit.
    local function inside(point,radius)
        local p=M.add(M.sub(placed,{self.root[1],floor_y,self.root[3]}),M.turn(rotation,point))
        return math.sqrt(p[1]*p[1]+p[3]*p[3])+radius<=GRADE_FOOTPRINT_M
    end
    for _,capsule in ipairs(G.capsules) do
        if not inside(capsule.a,capsule.radius) or not inside(capsule.b,capsule.radius) then return nil,"Tilted capsule leaves surveyed footprint" end
    end
    for _,axle in ipairs({G.front_axle,G.rear_axle}) do if not inside(axle,G.wheel_radius) then return nil,"Tilted wheel leaves surveyed footprint" end end
    self.grade_receipt=table.freeze({policy=GRADE_POLICY,normal=table.freeze(normal),clearances=table.freeze(clearances),
        center_hit_y=floor_y,queries=3,residual_m=g.residual,slope_deg=g.slope_deg,native_collision_contact=false})
    return placed,nil,floor_y,rotation
end
function S.new(api,options)
    local session_renewable=type(options)=="table" and options.session_renewable==true
    return setmetatable({api=api or reskate,phase="idle",detail="No Lua bike spawned.",used=false,session_renewable=session_renewable,
        parked_bike=type(options)=="table" and options.parked_bike or nil,
        tick_cost=type(options)=="table" and type(options.tick_cost)=="table" and options.tick_cost or nil,
        wall=0,phase_wall=0,read_wall=0,updates=0,body_release_attempted=false,
        visual_remove_requested=false,body_release_accepted=false,cleanup_unknown=false,posed_updates=0,
        creation_attempts=0,creation_unknown=false,clock_retried=false,asset_part=1},Runtime)
end
function Runtime:status()
    local measurement=nil
    if self.sample then
        measurement={serial=self.sample.serial,time=self.sample.time,seconds=self.sample.seconds,
            position=xyz(self.sample.position),rotation=self.sample.rotation,
            velocity=xyz(self.sample.velocity),angular_velocity=xyz(self.sample.angular_velocity)}
    end
    return {phase=self.phase,detail=self.detail,used=self.used,grade=self.grade_receipt,body=self.body~=nil,
        visual_updates=self.updates,serial=self.sample and self.sample.serial or nil,
        body_release_attempted=self.body_release_attempted,body_release_accepted=self.body_release_accepted,
        follow_handed_off=self.follow_handed_off==true,
        body_release_owner=self.follow_handed_off and "external_follow_trial" or "spawn",
        body_release_scope="Spawn release acceptance only; external handoff cleanup and park are not observed here",
        follow_visual_error=self.follow_visual_error,posed_updates=self.posed_updates,
        -- Whether any visual was asked for, so a stop that drew none owes no removal (bike_runtime_core.lua
        -- spawn_closed_clean). A readiness retry clears it with the visuals it removed.
        visual_requested=self.visual_requested==true,
        visual_remove_requested=self.visual_remove_requested,cleanup_unknown=self.cleanup_unknown,
        creation_attempts=self.creation_attempts,creation_unknown=self.creation_unknown,
        creation_refusal=self.creation_refusal,origin=self.origin,reuse_miss=self.reuse_miss,
        clock_retry_available=self.phase=="clock_prepared" and not self.clock_retried,
        last_measurement=measurement,
        scope=self.follow_handed_off and "Measured bike visuals only; external trial owns body/follow cleanup; no alignment or riding proof"
            or "Lua bike visual and owned chassis only; no mounted rider, riding or tricks"}
end
function Runtime:request()
    if self.used or self.phase~="idle" then return false,"This VM already consumed its one spawn request." end
    self.used=true self.phase="armed" self.phase_wall=self.wall
    self.detail="Close the menu; one bike spawn is armed for 30 seconds."
    return true
end
function Runtime:retry_after_clock_warmup()
    if FLOOR_SPAWN_QUALIFIED and self.floor_query_attempted then
        return false,"Floor spawn does not repeat or reuse its one floor query."
    end
    if self.phase~="clock_prepared" or self.clock_retried then return false,"No preallocation readiness retry is available." end
    self.clock_retried=true self.visual_requested=false self.visual_remove_requested=false self.asset_part=1 self.asset_missing=nil
    self.phase="armed" self.phase_wall=self.wall
    self.detail="One explicit readiness retry is armed. Close the menu."
    return true
end
function Runtime:stop(reason)
    if self.phase=="closed" or self.phase=="cleanup_unknown" then return end
    self.detail=tostring(reason or "explicit stop") self.phase="stopping"
    if self.creation_unknown then self.cleanup_unknown=true end
    if self.visual_requested and not self.visual_remove_requested then
        self.visual_remove_requested=true
        for id=1,8 do
            -- Void removal: pcall records request acceptance, not rendered absence.
            local ok=pcall(self.api.entities.remove,id)
            if not ok then self.cleanup_unknown=true end
        end
    end
    if self.body and not self.follow_handed_off and not self.body_release_attempted then
        self.body_release_attempted=true
        local called,released,why=pcall(self.api.world.physics.release,self.body)
        self.body_release_accepted=called and released==true
        if self.body_release_accepted then self.body=nil else self.cleanup_unknown=true self.detail..="; release="..tostring(why or released) end
    end
    if self.parked_bike and not self.follow_handed_off and not self.cleanup_unknown then self.parked_bike:resume() end
    self.phase=self.cleanup_unknown and "cleanup_unknown" or "closed"
end
function Runtime:owned_measurement() return self.body,self.sample end
-- The height of the one floor hit the private floor trial accepted and placed
-- the bike on, or nil: the tracked airborne path casts no floor ray, and a
-- refused, missed or cancelled ray keeps none. It stays known after a stop. A
-- caller that lays something on the floor reads it (board_drop.lua, the
-- rider's dropped board); nothing infers a floor from it.
function Runtime:floor_height() return self.floor_y end
-- Historical root-height calibration from the exact actor/floor transaction.
-- It supplies no current position, contact, or authority after Follow stops.
function Runtime:actor_floor_clearance()
    if not FLOOR_SPAWN_QUALIFIED or not self.floor_query_attempted or not M.finite(self.floor_actor_y)
        or not M.finite(self.floor_y) then return nil end
    local height=self.floor_actor_y-self.floor_y
    return height>=0 and height<=FLOOR_MAX_DROP_M and height or nil
end
function Runtime:handoff_follow()
    if self.phase~="spawned" or self.follow_handed_off or self.body_release_attempted
        or self.creation_unknown or typeof(self.body)~="userdata" or not valid(self.sample) then
        return nil,nil,"Known spawned body and measured sample required for one handoff"
    end
    local body,sample=self.body,self.sample
    -- Ownership of future release decisions transfers before any follow reserve.
    -- A failed/partial reserve must not silently return it to this spawn owner.
    self.body=nil self.follow_handed_off=true self.phase="follow_owned"
    self.follow_wall,self.follow_observed_at=nil,nil
    self.detail="Body handed to external follow trial; spawn stop now removes visuals only."
    return body,sample,nil
end
-- pose is the external trial's presentation pose for the bike's own parts
-- (Ride's steer, wheel and crank phases), or nil for the neutral pose.
function Runtime:_follow_visual(sample,now_ms,pose)
    if not self.follow_handed_off or self.phase~="follow_owned" or self.visual_remove_requested then
        return false,"Follow visual ownership is unavailable or already stopped"
    end
    if not M.finite(now_ms) or now_ms<0 or now_ms>9007199254740991
        or self.follow_wall and now_ms<self.follow_wall then return false,"Invalid or reversed follow visual wall clock" end
    local measured,invalid=valid_matrices(sample,pose)
    if not measured then return false,invalid end
    local order=compare(sample.serial,self.sample.serial)
    if order<0 or sample.time<self.sample.time or (order>0 and sample.time<=self.sample.time)
        or (order==0 and not same(sample,self.sample)) then
        return false,"Body observation regressed or changed within its epoch"
    end
    local anchor=self.session_renewable and xyz(self.sample.position)
        or M.add(self.root,M.turn(self.rotation,G.com))
    local delta=M.sub(xyz(sample.position),anchor)
    if M.length(delta)>ENVELOPE_M then
        return false,self.session_renewable and "Body moved beyond the "..ENVELOPE_M.." m accepted follow sample envelope"
            or "Body left the "..ENVELOPE_M.." m spawn envelope"
    end
    if order==0 then
        -- The first explicit call establishes a Lua wall baseline, not native freshness.
        local observed=self.follow_observed_at or now_ms
        if now_ms-observed>100 then return false,"Body native clock stopped advancing for follow visuals" end
        self.follow_wall,self.follow_observed_at=now_ms,observed
        -- The same body is drawn again only in a newer pose: Ride can accept
        -- its first step on the sample the handoff drew.
        if same_pose(pose,self.pose) then return true end
    end
    local placed,reason=self:_place(measured)
    if not placed then return false,reason end
    if order>0 then self.sample=sample self.follow_observed_at=now_ms end
    self.pose=pose self.follow_wall=now_ms self.updates+=1
    if pose~=nil then self.posed_updates+=1 end
    self.detail="Bike visuals follow supplied measured chassis; mounted alignment remains unproved."
    return true
end
function Runtime:follow_visual(sample,now_ms,pose)
    local result=table.pack(pcall(self._follow_visual,self,sample,now_ms,pose))
    if result[1] and result[2]==true then return true end
    local why=result[1] and result[3] or "Follow visual exception: "..tostring(result[2])
    self.follow_visual_error=tostring(why or "Follow visual update refused")
    return false,self.follow_visual_error
end
-- The parked bike's held set of the model's boxes (parked_bike.lua held_box), forgotten. A parked bike from before
-- the held set has none of these, and every Mount then checks every part.
local function forget_bounds(self)
    local parked=self.parked_bike
    if parked and type(parked.forget_bounds)=="function" then parked:forget_bounds() end
end
function Runtime:_assets()
    -- Exact names avoid a cold walk of the complete native asset registry.
    -- One lookup per tick keeps the eight-part preflight inside one deadline.
    local part=self.asset_part
    if part>#G.blueprints then return true end
    local parked=self.parked_bike
    -- A later Mount: the parked bike holds the eight boxes an earlier Mount's whole check passed, whether or not it is
    -- open (parked_bike.lua; it forgets them on the level's unloading, which main.lua passes to it). All
    -- eight are read again in this tick and each compared with its held box exactly; the same, the whole check would
    -- pass them as it did, and the Mount goes on in this tick. The first that is missing or different forgets the set
    -- and the whole check runs from part 1 on the next tick, with its words and the 5 s bound from the arm. Reading
    -- one wheel alone (58d4df00) let a later Mount ride another part's changed box, the front wheel off its hub among
    -- them, which the whole check refuses (review fixture verify-mesh, 'another part changed'). The eight reads in
    -- one tick go against the line above: the SDK answers a name it found in the last 5 s from its cache, and searches
    -- for it otherwise (world_entities.cpp blueprint_bounds), so a later Mount more than 5 s after the last check
    -- can make eight searches in this tick. Trial t162 (2026-11-18, a trial copy whose parked bike held the set while
    -- closed; it now holds it whether or not it is open) took this path on two later Mounts, 27 s and 30 s after the last check: all eight boxes
    -- read equal, spawning took 18 and 20 ms in one tick where the whole check took eight, and the longest mounting
    -- tick was 4.2 and 4.5 ms, against 4.0 to 4.7 ms for later Mounts without it (t158 to t160).
    -- The verdict below on each part depends only on its index, its two corners and constants: so eight boxes equal to
    -- eight that passed it pass it again.
    if part==1 and not self.assets_whole and parked and type(parked.held_box)=="function" and parked:held_box(1) then
        for held_part,name in ipairs(G.blueprints) do
            local box=parked:held_box(held_part)
            local low,high
            if box then low,high=self.api.entities.bounds(name) end
            if not (box and vec(low) and vec(high) and low.x==box[1][1] and low.y==box[1][2] and low.z==box[1][3]
                and high.x==box[2][1] and high.y==box[2][2] and high.z==box[2][3]) then
                self.assets_whole=true
                forget_bounds(self)
                if box and low==nil and high==nil then
                    self.asset_missing=name
                    return false,"waiting for loaded mesh bounds: "..name
                end
                return false,"loaded mesh bounds differ from the last check: "..name
            end
        end
        self.asset_part=#G.blueprints+1
        return true
    end
    local name=G.blueprints[part]
    local low,high=self.api.entities.bounds(name)
    -- The bike's model comes with the mod's own native pack, which the game loads with its data: a mod turned on
    -- while the game runs has no bike until its mods are applied. The timeout below says so.
    if low==nil and high==nil then self.asset_missing=name return false,"waiting for loaded mesh bounds: "..name end
    self.asset_missing=nil
    if not vec(low) or not vec(high) or low.x>high.x or low.y>high.y or low.z>high.z
        or (low.x==high.x and low.y==high.y and low.z==high.z) then
        return nil,"invalid loaded mesh bounds: "..name
    end
    if part==3 or part==4 then
        local radius=math.max(high.y-low.y,high.z-low.z)*.5
        if math.abs(radius-G.wheel_radius)>.002 then
            return nil,string.format("wheel geometry mismatch %s: measured %.6f m, Lua %.6f m",name,radius,G.wheel_radius)
        end
        -- A pack from before wheels were authored about their hubs would be drawn half a metre off. The mod carries
        -- its own bike, so such a wheel comes from an old separate BMX_Prototype pack placed above this mod.
        if math.abs(low.y+high.y)>.01 or math.abs(low.z+high.z)>.01 then
            return nil,"the bike's model is out of date: "..name.." is not centred on its hub."
                .." Remove or turn off an old BMX_Prototype pack, then apply mods or restart the game"
        end
    end
    if self.parked_bike then self.parked_bike:set_bounds(part,low,high) end
    self.asset_part+=1
    if self.asset_part<=#G.blueprints then return false,"checked loaded mesh bounds: "..name end
    -- All eight passed in this Spawn, from part 1: the parked bike holds them for the next Mount.
    if parked and type(parked.bounds_checked)=="function" then parked:bounds_checked() end
    return true
end
function Runtime:_place(matrices)
    -- A setter can accept only a prefix. Cleanup owns all eight IDs from the
    -- first attempted call, rather than waiting for the complete batch.
    self.visual_requested=true
    for id,matrix in matrices do
        if FLOOR_SPAWN_QUALIFIED and (self.phase=="closed" or self.phase=="stopping" or self.phase=="cleanup_unknown") then
            return false,"floor spawn cancelled before visual publication"
        end
        local ok,why=self.api.entities.set(id,G.blueprints[id],{matrix=matrix},false,nil,{solid=false})
        if not ok then return false,"bike visual request refused: "..tostring(why) end
    end
    return true
end
function Runtime:_update(dt)
    if self.phase=="idle" or self.phase=="closed" or self.phase=="cleanup_unknown" or self.phase=="clock_prepared"
        or self.phase=="follow_owned" then return end
    if not M.finite(dt) or dt<0 or dt>250 then self:stop("invalid/stalled wall tick") return end
    self.wall+=dt
    local focus=self.api.input.focus()
    local ready=focus and focus.focused and focus.gameplay and not focus.interface_open
    if self.phase=="armed" then
        if self.wall-self.phase_wall>30000 then self:stop("spawn Arm expired") return end
        if not ready then return end
        local actor=self.api.skater.get()
        if not actor or not vec(actor.position) or not M.finite(actor.heading) then self:stop("local actor placement unavailable") return end
        -- Keep the unmounted body away from the local rider. No floor is inferred.
        self.root={actor.position.x+3*math.cos(actor.heading),actor.position.y+.5,actor.position.z-3*math.sin(actor.heading)}
        self.rotation={0,math.sin(actor.heading*.5),0,math.cos(actor.heading*.5)}
        if FLOOR_SPAWN_QUALIFIED then
            -- Heading zero faces +Z. The existing yaw already points the bike's
            -- +Z along the rider's facing; only the private trial moves under P.
            self.root={actor.position.x,actor.position.y+.5,actor.position.z}
            self.floor_actor_y=actor.position.y;self.floor_heading=actor.heading
            if self.grade then
                local still,moved=grade_actor(self,actor)
                if not still then self:stop("Grade actor/heading/freshness changed before assets: "..moved) return end
            end
        end
        self.phase="loading_assets" self.phase_wall=self.wall
    end
    if not ready then self:stop("focus/menu/gameplay changed") return end
    if self.phase=="loading_assets" then
        if self.wall-self.phase_wall>5000 then
            forget_bounds(self)
            self:stop(self.asset_missing and "the bike's model is not loaded ("..self.asset_missing.."): apply mods or restart the game"
                or "bike asset preflight timed out")
            return
        end
        local assets,why=self:_assets()
        if assets==nil then forget_bounds(self) self:stop(why) return end
        if not assets then
            self.detail=why
            return
        end
        if FLOOR_SPAWN_QUALIFIED then
            if self.phase~="loading_assets" then return end
            if self.floor_query_attempted then self:stop("floor ray attempt already consumed") return end
            self.floor_query_attempted=true -- Reserve before a callback can stop or re-enter.
            local root,issue,floor_y,rotation
            if self.grade then root,issue,floor_y,rotation=grade_place(self)
            else root,issue,floor_y=floor_root(self.api,self.root,self.floor_actor_y) end
            if self.phase~="loading_assets" then return end
            if not root then self:stop(issue) return end
            self.root=root self.floor_y=floor_y;if rotation then self.rotation=rotation end
            self.floor_query_wall=self.wall
        end
        local placed,why=self:_place(assert(Visual.matrices(self.root,self.rotation)))
        if FLOOR_SPAWN_QUALIFIED and self.phase~="loading_assets" then return end
        if not placed then self:stop(why) return end
        self.phase="waiting_visuals" self.phase_wall=self.wall
        return
    end
    if self.phase=="waiting_visuals" then
        if self.grade and not grade_clock(self) then self:stop("Measured grade expired before body creation") return end
        if FLOOR_SPAWN_QUALIFIED and self.wall-self.floor_query_wall>FLOOR_HIT_LIFETIME_MS then
            self:stop("floor hit expired before body creation") return
        end
        for id=1,8 do
            local state=self.api.entities.status(id)
            if state=="missing" or state=="hidden" then forget_bounds(self) self:stop("bike part is unavailable: "..id) return end
            if state~="ready" then
                if self.wall-self.phase_wall>5000 then forget_bounds(self) self:stop("bike entity readiness timed out") end
                return
            end
        end
        -- Entity callbacks can stop or re-enter the owner. Close their window
        -- before the trial allocates; a consumed/expired hit is never replayed.
        if FLOOR_SPAWN_QUALIFIED then
            if self.phase~="waiting_visuals" then return end
            if self.grade and not grade_clock(self) then self:stop("Measured grade expired during visual callbacks") return end
            if self.wall-self.floor_query_wall>FLOOR_HIT_LIFETIME_MS then
                self:stop("floor hit expired before body creation") return
            end
        end
        local definition=assert(Visual.definition(self.root,self.rotation))
        -- Asked for here and not in Visual.definition: that is the bike's shape alone, and whether the runtime offers
        -- the preset is read through this owner's api, once for each create. It needs "world.physics.collide".
        if camera_preset(self.api) then definition.collision_preset="camera" end
        -- Entity removals precede native allocation so they cannot invalidate
        -- the new body's first lifetime sample. A refused mount restores the prop.
        if self.parked_bike then self.parked_bike:suspend() end
        self.creation_attempts+=1 self.creation_unknown=true
        -- Ask the SDK to re-activate this VM's own parked bike rather than spend another of its eight body slots.
        -- One that can returns body, nil, origin ("reused" or "allocated") and, when it allocated after all, why
        -- not. An older one ignores the option and returns the body alone, which leaves origin nil. That is only a
        -- defensive check: a ReSkate that does not know the manifest's world.physics.reuse refuses to load the mod.
        local made=table.pack(self.api.world.physics.create(definition,{reuse=true}))
        self.body,self.detail=made[1],made[2]
        if self.body and type(made[3])=="string" then
            self.origin=string.sub(made[3],1,40)
            self.reuse_miss=type(made[4])=="string" and string.sub(made[4],1,40) or nil
        end
        if not self.body then
            -- A retry refusal covers queued producer setup, unavailable anchor
            -- capture OR clock qualification, or a parked bike still settling,
            -- before slot reservation/allocation. It does not identify the cause
            -- or prove clock initialization. No retry occurs without the
            -- separate explicit action.
            local why=self.detail
            local refusal=S.create_refusal(why)
            if refusal then self.creation_unknown=false self.creation_refusal=refusal end
            self:stop("body creation refused or unknown: "..tostring(why))
            if refusal=="retry" and not self.clock_retried and not self.cleanup_unknown then
                local cause=why=="body_reuse_pending" and "Parked bike not yet reusable" or "Preallocation readiness unavailable"
                if FLOOR_SPAWN_QUALIFIED then
                    self.detail=cause.."; floor query consumed, so this trial cannot retry."
                else
                    self.phase="clock_prepared"
                    self.detail=cause.."; no slot was reserved. Use the separate readiness retry once."
                end
            end
            return
        end
        self.creation_unknown=false
        self.phase="waiting_sample" self.phase_wall=self.wall self.read_wall=self.wall
    end
    if self.phase=="waiting_sample" or self.phase=="spawned" then
        if self.wall-self.phase_wall>5000 then self:stop("five-second unmounted spawn trial completed") return end
        local sample,why=self.api.world.physics.read(self.body)
        if not sample then self:stop("body observation unavailable: "..tostring(why)) return end
        local measured=valid_matrices(sample)
        if not measured then self:stop("invalid measured bike body") return end
        if self.sample then
            local order=compare(sample.serial,self.sample.serial)
            if order<0 or sample.time<self.sample.time or (order>0 and sample.time<=self.sample.time)
                or (order==0 and not same(sample,self.sample)) then self:stop("body observation regressed or changed within its epoch") return end
            if order==0 then
                if self.wall-self.read_wall>100 then self:stop("body native clock stopped advancing") end
                return
            end
        end
        -- A bounded unmounted test; no controller is allowed to chase a lost body.
        local delta=M.sub(xyz(sample.position),M.add(self.root,M.turn(self.rotation,G.com)))
        if M.length(delta)>ENVELOPE_M then self:stop("body left the "..ENVELOPE_M.." m spawn envelope") return end
        local placed,why=self:_place(assert(measured))
        if not placed then self:stop(why) return end
        self.sample=sample self.read_wall=self.wall self.updates+=1
        if self.parked_bike and self.phase~="spawned" then self.parked_bike:clear() end
        self.phase="spawned" self.detail="Lua bike parts follow the measured chassis. Rider and controls remain untouched."
    end
end
function Runtime:update(dt)
    local ok,why=pcall(self._update,self,dt)
    if not ok then self:stop("spawn adapter exception: "..tostring(why)) end
end
return S
