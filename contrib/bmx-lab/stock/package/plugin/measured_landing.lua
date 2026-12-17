-- A bounded mod landing qualification from current measured body/ray facts.
-- No prediction, native collision/catch/score, storage, clock or SDK effects.
local Frame=require("./frame_identity")
local Identity=require("./lease_identity")
local Forces=require("./forces")
local M=require("./force_math")
local G=require("./bike_geometry")
local Landing={}
local UP={0,1,0} -- The current supported ride's fixed world gravity direction.
local HEADING=math.cos(math.rad(35))
-- Bounded mod usability policy, not a measured BMX Streets parity value.
-- Near rest a travel direction says nothing useful, so a quiet supported
-- settle qualifies without inventing a heading cosine.
local LOW_TANGENT_SPEED,QUIET_ANGULAR_SPEED=.1,.25
local function finite(v)return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function plain(v)return type(v)=="table" and getmetatable(v)==nil end
local function same(a,b)return a==b and (a~=0 or 1/a==1/b)end
local AXES=table.freeze({"x","y","z"})
local SAMPLE_VECTORS=table.freeze({"position","velocity","angular_velocity","inertia"})
local CONTACT_SOURCE_KEYS=table.freeze({"generation","user","sequence","source_epoch","context_generation","observation_serial","observed_ms","packet"})
local function vector_same(a,b)
    local native=typeof(a)=="vector"
    if not native and not plain(a) then return false end
    for _,axis in ipairs(AXES)do
        local v=native and a[axis] or rawget(a,axis)
        if not finite(v) or not same(v,b[axis]) then return false end
    end
    return true
end
local function array_same(a,b,n)
    if not plain(a) then return false end
    for i=1,n do if not same(rawget(a,i),b[i]) then return false end end
    return true
end
local function close(a,b)return M.vec(a) and M.vec(b) and M.length(M.sub(a,b))<=1e-8 end
local function dense(v,limit)
    if not plain(v) then return nil end
    local n,high=0,0
    for k in next,v do
        n+=1
        if n>limit or not finite(k) or k%1~=0 or k<1 or k>limit then return nil end
        high=math.max(high,k)
    end
    return n==high and n or nil
end
local function current_application(f,proofs,last_sequence)
    local rows=plain(proofs) and proofs.applied_successors
    local n=dense(rows,3)
    if n==nil then return nil,"application_proofs_unavailable" end
    local sequence,manual_wheel,hop_applied
    for i=1,n do
        local entry=rows[i]
        local row=plain(entry) and entry.receipt
        local r=plain(entry) and entry.request
        local successor=plain(row) and row.successor
        if plain(successor) and successor.serial==f.serial then
            if not plain(r) or not Identity.is_nonzero_u64(r.sequence) or row.sequence~=r.sequence
                or row.requested_serial~=r.serial or not Identity.is_nonzero_u64(r.serial)
                or r.seconds~=f.seconds or not finite(r.time) or row.outcome~="applied"
                or row.force_attempted~=true or row.torque_attempted~=true
                or row.retained~=false or row.quarantined~=false
                or (row.cleanup_disposition~=nil and row.cleanup_disposition~="none")
                or Identity.bounded_delta(row.produced_serial,r.serial,1)~=1 then return nil,"application_binding_mismatch" end
            local steps=Identity.bounded_delta(f.serial,r.serial,64)
            if not steps or steps<2 or math.abs(f.time-r.time-steps*f.seconds)>1e-6
                or type(successor.epoch)~="userdata" or successor.time~=f.time or successor.seconds~=f.seconds
                or not same(successor.mass,f.sample.mass) or not array_same(successor.rotation,f.sample.rotation,4) then
                return nil,"application_successor_mismatch"
            end
            for _,name in ipairs(SAMPLE_VECTORS)do
                if not vector_same(successor[name],f.sample[name]) then return nil,"application_successor_changed" end
            end
            if not sequence or Identity.compare(r.sequence,sequence)==1 then
                sequence=r.sequence
                -- Only N+2 proves the command's immediate effect. Never use a
                -- late observation to extend a manual the rider let go of.
                manual_wheel=steps==2 and r.manual_wheel or nil
                hop_applied=steps==2 and r.hop_applied==true
            end
        end
    end
    if not sequence then return nil,"current_applied_successor_unavailable" end
    if last_sequence and Identity.compare(sequence,last_sequence)~=1 then return nil,"application_witness_replayed" end
    return sequence,nil,manual_wheel,hop_applied
end
local function contact_facts(f,c,tripwire,authored_steer)
    local d=plain(c) and c.decoded
    local s=plain(c) and c.support
    local b=plain(d) and d.binding
    local q=plain(d) and d.query
    if not plain(s) or s.known~=true or s.grounded_known~=true or type(s.grounded)~="boolean"
        or not rawequal(s.epoch,f.physics_epoch) or s.provenance~="measured_rays_authored_wheel_geometry"
        or s.native_collision_contact~=false or not plain(b) or not rawequal(b.body_handle,f.body_handle)
        or not rawequal(b.physics_epoch,f.physics_epoch) or not rawequal(b.lease_handle,f.source.lease_handle)
        or d.valid~=true or d.status~="available" or not plain(d.frame) or d.frame.serial~=f.serial
        or d.frame.time~=f.time or d.frame.seconds~=f.seconds or not plain(d.frame.source)
        or not plain(q) or q.epoch_matches~=true or q.measurements_complete~=true
        or q.owned_bodies_excluded~=true or q.budget_exhausted~=false
        or dense(d.rays,2)~=2 or dense(c.samples,2)~=2 then return nil,"measured_contact_binding_unavailable" end
    for _,name in ipairs(CONTACT_SOURCE_KEYS)do
        if d.frame.source[name]~=f.source[name] then return nil,"contact_source_changed" end
    end
    if q.actor_lane=="identity" then
        if q.local_actor_excluded~=true or s.actor_lane~="identity"
            or s.actor_tripwire~="not_required_identity_lane" then return nil,"actor_identity_unavailable" end
    elseif q.actor_lane=="named_categories_absent" then
        if q.named_actor_categories_absent~=true or s.actor_lane~="named_categories_absent" then return nil,"actor_category_unavailable" end
        if s.actor_tripwire=="authored_rider_crossings_clear_v1" then tripwire=f.serial
        elseif s.actor_tripwire~="authored_rider_crossings_clear_previous_epoch_v1"
            or not tripwire or Identity.bounded_delta(f.serial,tripwire,1)~=1 then return nil,"actor_tripwire_unavailable" end
    else return nil,"actor_lane_unavailable" end
    -- Use the same accepted authored articulation that positioned THIS query.
    -- It is not a measured native steering joint or a visual trick angle.
    local front=type(G.front_axle_at)=="function" and G.front_axle_at(G,authored_steer)
    if not M.vec(front,10) then return nil,"authored_probe_geometry_unavailable" end
    local wheel
    local supported,normals,velocities,closing=0,{0,0,0},{0,0,0},0
    for i=1,2 do
        local sample,ray=c.samples[i],d.rays[i]
        local hit=plain(sample) and sample.contact
        if not plain(hit) or not plain(ray) then return nil,"contact_row_unavailable" end
        if hit.status~=ray.status then
            -- A long descent ray may see the ground before the tyre can reach it.
            -- Independently check the hub and raw measurement. This path can
            -- only confirm an unsupported wheel, never a landing or a catch.
            local extra=sample.short_probe_extra
            local axle=i==1 and front or G.rear_axle
            local center=M.add(f.body.center_of_mass,M.turn(f.body.orientation,M.sub(axle,G.com)))
            if hit.status~="clear" or ray.status~="hit" or not finite(extra) or extra<.15 or extra>.75
                or ray.normal_available~=true or ray.surface_velocity_available~=true or ray.motion~="measured"
                or not M.vec(ray.position,100000) or not M.vec(ray.normal,1) or math.abs(M.length(ray.normal)-1)>.001
                or not M.vec(ray.surface_velocity,50) or center[2]-ray.position[2]<=G.wheel_radius+extra+.001 then
                return nil,"contact_row_unavailable"
            end
        elseif hit.status=="hit" then
            local axle=i==1 and front or G.rear_axle
            local center=M.add(f.body.center_of_mass,M.turn(f.body.orientation,M.sub(axle,G.com)))
            local forward=M.turn(f.body.orientation,{0,0,1})
            local basis=M.vec(ray.normal,1) and M.basis(ray.normal,forward)
            if not basis or math.abs(M.length(ray.normal)-1)>.001 or ray.normal_available~=true or ray.surface_velocity_available~=true or ray.motion~="measured"
                or not M.vec(ray.position,100000) or not M.vec(ray.surface_velocity,50)
                or not close(sample.ray_point or hit.point,ray.position) or not close(hit.normal,basis.normal)
                or not close(hit.forward,basis.forward) or not close(hit.surface_velocity,ray.surface_velocity)
                or not close(sample.wheel_center,center) or sample.wheel_radius~=G.wheel_radius
                or not finite(sample.separation)
                or math.abs((sample.ray_separation or sample.separation)-(M.dot(M.sub(center,ray.position),basis.normal)-G.wheel_radius))>1e-8 then
                return nil,"measured_geometry_mismatch"
            end
            if Forces.eligible_support(f.body,sample,.005,.10) then
                wheel=i
                supported+=1;normals=M.add(normals,basis.normal);velocities=M.add(velocities,ray.surface_velocity)
                local relative=M.sub(M.point_velocity(f.body,hit.point),ray.surface_velocity)
                closing=math.max(closing,-M.dot(relative,basis.normal))
            end
        elseif hit.status~="clear" then return nil,"measured_contact_unknown" end
    end
    if c.grounded~=(supported>0) or s.grounded~=(supported>0) then return nil,"grounded_projection_changed" end
    local result={grounded=supported>0,both=supported==2,wheel=wheel,closing=closing}
    if supported>0 then
        local normal=M.unit(normals)
        local up=M.unit(M.turn(f.body.orientation,{0,1,0}))
        local forward=M.turn(f.body.orientation,{0,0,1})
        local travel=M.sub(f.body.linear_velocity,M.mul(velocities,1/supported))
        local heading=normal and M.unit(M.sub(forward,M.mul(normal,M.dot(forward,normal))))
        if not normal or not up or not heading then return nil,"measured_travel_heading_unavailable" end
        local tangent=M.sub(travel,M.mul(normal,M.dot(travel,normal)))
        local tangent_speed,angular_speed=M.length(tangent),M.length(f.body.angular_velocity)
        if not finite(tangent_speed) or not finite(angular_speed) then return nil,"measured_travel_heading_unavailable" end
        result.body_up=math.clamp(M.dot(up,normal),-1,1)
        result.support_up=math.clamp(M.dot(normal,UP),-1,1)
        result.tangent_speed,result.angular_speed=tangent_speed,angular_speed
        result.heading_available=tangent_speed>LOW_TANGENT_SPEED
        if result.heading_available then
            local direction=M.unit(tangent)
            if not direction then return nil,"measured_travel_heading_unavailable" end
            result.heading=math.clamp(M.dot(heading,direction),-1,1)
            result.heading_source="measured_support_relative_tangent"
        else result.heading_source="not_applicable_low_tangent_speed" end
    end
    return result,nil,tripwire
end
-- A brief touch by the lifted tyre can start a normal landing while
-- the balancing tyre stays planted. Each window needs its own continuous
-- measurements, including its own peak angular speed near a stop.
local function observe(window,f,facts)
    if not facts.heading_available and (facts.angular_speed>QUIET_ANGULAR_SPEED
        or (window.peak or 0)>QUIET_ANGULAR_SPEED) then
        table.clear(window)
        return false
    end
    window.start=window.start or f.time
    window.samples=(window.samples or 0)+1
    window.peak=math.max(window.peak or 0,facts.angular_speed)
    return true
end
local function lateral_speed(facts)
    return facts.heading and facts.tangent_speed*math.sqrt(1-facts.heading^2) or facts.tangent_speed
end
local function controlled_skid(facts)
    return facts.both and facts.body_up>=.8 and facts.support_up>=.5
        and facts.tangent_speed<=3.6 and facts.angular_speed<=3
end
-- A rolling quarter turn can scrub off its sideways speed on both tyres.
-- Check progress every 60 ms. A brisk slide earns up to 100 ms more
-- only after the tyres have shed a third of the initial lateral speed.
-- No skid samples count towards a landing.
local function recovering(slide,f,facts)
    if not controlled_skid(facts) then return false end
    local lateral=lateral_speed(facts)
    if slide.start and f.time-slide.start<.06 then return true end
    if slide.speed and lateral>slide.speed*.95 then return false end
    slide.initial=slide.initial or lateral
    slide.start,slide.speed=f.time,lateral
    return true
end
-- A re-hop can follow two measured skid samples, or one skid sample
-- followed by alignment. Count only consecutive two-tyre contacts and
-- require slowing across the pair. Neither contact banks the trick.
local function observe_link(link,f,facts,hop_applied,skidding)
    link.samples=(link.samples or 0)+1
    if hop_applied and link.samples>=3 then link.hop_serial=f.serial end
    local lateral=(skidding or link.lateral) and lateral_speed(facts)
    link.slowing=link.lateral and controlled_skid(facts) and lateral<=link.lateral*.95
    link.lateral=skidding and lateral or nil
end
-- A hop can clear a level ledge with the front wheel while the rear
-- briefly bears weight on the lip. Only the measured takeoff plane can
-- extend this line. A different surface starts an ordinary landing.
local function deck_height(ray)
    if ray.status=="hit" and ray.normal[2]>=.999 and M.length(ray.surface_velocity)<=.0001 then
        return ray.position[2]
    end
end
local function trailing_touch(deck,f,facts,rays)
    if facts.both or facts.wheel~=2 or rays[1].status~="clear" then return false end
    local y=deck_height(rays[2])
    return y and math.abs(y-deck.height)<=.025 and f.body.linear_velocity[2]<-.5
        and facts.body_up>=.7 and facts.closing<=2 and facts.tangent_speed>1
        and facts.heading_available and facts.heading>=HEADING
end
function Landing.new()
    local previous,phase,last_sequence,tripwire=nil,"grounded",nil,nil
    local ground_seen,failed_air,stopped=false,false,false
    local air_samples,first_contact,peak_closing=0,nil,0
    local normal,manual,slide,link={},{},{},{}
    local settle_limit=.5
    local takeoff,brushing,deck
    local function reset_windows()
        table.clear(normal)
        table.clear(manual)
        table.clear(slide)
        table.clear(link)
        settle_limit=.5
    end
    local object={}
    local function output(f,landed,quality,issue)
        local visible=quality and (quality.qualified==true and "landed" or "unavailable") or phase
        return table.freeze({phase=visible,landed=landed,quality=quality,issue=issue or "none",
            serial=f and f.serial or nil,accepting_catches=phase=="airborne" and issue==nil and not failed_air and not stopped,
            native_landing=false,scope="measured_mod_landing_producer_v1"})
    end
    local function unavailable(f,why,terminal,cause)
        takeoff,brushing,deck=nil,false,nil
        failed_air=true;reset_windows()
        phase=terminal and "stopped" or "unavailable";stopped=stopped or terminal==true
        return output(f,true,table.freeze({available=false,qualified=false,native_landing=false,reason=why,cause=cause}),why)
    end
    function object:step(raw,contact,proofs)
        if stopped then return output(nil,false,nil,"stopped") end
        local f,why=Frame.copy(raw)
        if not f or not f.fresh or not f.gates.focused or f.gates.menu_open then return unavailable(f,why or "owner_gate_unavailable",true) end
        if previous then
            local kind=Frame.classify(previous,f).kind
            if kind=="duplicate" then return output(f,false,nil,"duplicate_body") end
            if kind~="successor" then return unavailable(f,"measured_body_continuity_lost",true) end
        end
        previous=f
        local facts,contact_why,next_tripwire=contact_facts(f,contact,tripwire,plain(proofs) and proofs.authored_steer)
        if not facts then return unavailable(f,contact_why,false) end
        tripwire=next_tripwire
        local sequence,application_why,manual_wheel,hop_applied=current_application(f,proofs,last_sequence)
        if sequence then last_sequence=sequence end
        if failed_air then
            if facts.grounded then
                failed_air=false;ground_seen=true;phase="grounded"
                air_samples=0;first_contact=nil;peak_closing=0;reset_windows()
            end
            return output(f,true,table.freeze({available=false,qualified=false,native_landing=false,reason="air_observations_incomplete"}),"air_observations_incomplete")
        end
        if not sequence then
            takeoff,brushing,deck=nil,false,nil
            if phase=="airborne" or phase=="settling" or not facts.grounded then return unavailable(f,application_why,false) end
            ground_seen=true;phase="grounded"
            return output(f,false,nil,application_why)
        end
        if first_contact and f.time-first_contact>settle_limit then return unavailable(f,"landing_settle_window_expired",false) end
        -- Track one departure per verified hop. Leave actual tyre contacts
        -- in settling, with catches disabled. Reopen only when both rays
        -- clear on the next measured step and the bike is still descending.
        local rays=contact.decoded.rays
        if hop_applied then
            deck=nil
            if phase=="grounded" and not facts.grounded and not manual_wheel and f.body.linear_velocity[2]>1 then
                local y=deck_height(rays[2])
                if y then deck={height=y,start=f.time} end
            end
        elseif deck then
            if manual_wheel or f.time-deck.start>1.2 then
                deck=nil
            elseif facts.grounded then
                local age=f.time-deck.start
                local first=phase=="airborne" and age>=.3 and age<=.95
                local continuing=deck.touch and f.time-deck.touch<=.28
                if (first or continuing) and trailing_touch(deck,f,facts,rays) then
                    deck.touch=deck.touch or f.time
                else
                    deck=nil
                end
            elseif deck.touch then
                if phase=="settling" and f.time-deck.touch<=.28 and f.body.linear_velocity[2]<-.5
                    and rays[1].status=="clear" and rays[2].status=="clear" then
                    phase="airborne";air_samples=0;first_contact=nil;peak_closing=0
                end
                deck=nil
            end
        end
        -- R3 can lift the rear tyre and the front can brush the rising
        -- lip again. Only the immediate applied hop starts this window.
        -- The touch cannot catch a trick or settle a landing. On release,
        -- start counting consecutive air samples again.
        if hop_applied and phase=="grounded" then takeoff=f.time end
        if takeoff and (f.time-takeoff>.24 or f.body.linear_velocity[2]<=0) then takeoff=nil end
        if takeoff and facts.grounded then
            if facts.wheel==1 and not facts.both and not manual_wheel
                and facts.body_up>=.5 and facts.support_up>=.15 and facts.support_up<.999
                and facts.closing<=7 and facts.heading_available and math.abs(facts.heading)>=HEADING then
                if phase=="grounded" then return output(f,false,nil) end
                brushing=true
                phase="settling";first_contact=first_contact or f.time
                return output(f,false,nil)
            end
            takeoff=nil
        end
        if brushing and takeoff and not facts.grounded then
            phase="airborne";air_samples=0;first_contact=nil;peak_closing=0
        end
        brushing=false
        if not facts.grounded then
            if not ground_seen then return unavailable(f,"measured_ground_prime_required",false) end
            -- A buffered hop normally leaves the ground on its applied
            -- successor. Deep compression can keep both tyres in contact
            -- another step or two. Carry the combo to the next full landing
            -- only with two good samples and proof of the new hop.
            if phase=="settling" and ((normal.samples or 0)>=2 or link.slowing)
                and (hop_applied or (link.hop_serial and Identity.bounded_delta(f.serial,link.hop_serial,2))) then
                phase="airborne";air_samples=0;first_contact=nil;peak_closing=0
            end
            air_samples=math.min(2,air_samples+1);reset_windows()
            if phase~="settling" then phase="airborne" end
            return output(f,false,nil)
        end
        if phase~="airborne" and phase~="settling" then ground_seen=true;phase="grounded";return output(f,false,nil) end
        if air_samples<2 then return unavailable(f,"measured_air_interval_too_short",false) end
        phase="settling";first_contact=first_contact or f.time
        if facts.body_up<.5 or facts.support_up<.15 or facts.closing>7 then
            return unavailable(f,"measured_landing_outside_mod_thresholds",false,
                facts.closing>7 and "hard_impact" or "off_balance")
        end
        peak_closing=math.max(peak_closing,facts.closing)
        if facts.heading_available and math.abs(facts.heading)<HEADING then
            if not recovering(slide,f,facts) then
                return unavailable(f,"measured_landing_outside_mod_thresholds",false,"sideways")
            end
            if slide.initial>=2.5 and slide.speed<=slide.initial*2/3 then settle_limit=.6 end
            observe_link(link,f,facts,hop_applied,true)
            table.clear(normal);table.clear(manual)
            return output(f,false,nil)
        end
        table.clear(slide)
        -- An applied balance command and support on that wheel must
        -- survive every sample. Only a single-wheel frame can start or
        -- finish the manual. A two-wheel landing has its own 60 ms test.
        if manual.wheel~=manual_wheel then table.clear(manual) end
        if facts.both then
            if manual.wheel then observe(manual,f,facts) end
            if not observe(normal,f,facts) then table.clear(link);return output(f,false,nil) end
            observe_link(link,f,facts,hop_applied,false)
        else
            table.clear(normal)
            table.clear(link)
            if not manual_wheel or facts.wheel~=manual_wheel then
                table.clear(manual)
                return output(f,false,nil)
            end
            if not observe(manual,f,facts) then return output(f,false,nil) end
            manual.wheel=manual_wheel
        end
        local window=facts.both and normal or manual
        local elapsed=f.time-window.start
        if elapsed>.5 or window.samples>31 then return unavailable(f,"landing_settle_window_expired",false) end
        if window.samples<4 or elapsed<(facts.both and .06 or .10) then return output(f,false,nil) end
        local quality=table.freeze({available=true,qualified=true,scope="measured_mod_landing_v2",
            serial=f.serial,physics_epoch=f.physics_epoch,source_observation_serial=f.source.observation_serial,
            grounded=true,support_known=true,observations_complete=true,owned_bodies_excluded=true,native_landing=false,
            body_up_alignment=facts.body_up,support_up_alignment=facts.support_up,
            heading_available=facts.heading_available,heading_source=facts.heading_source,heading_cos=facts.heading,
            tangent_speed=facts.tangent_speed,settled_peak_angular_speed=window.peak,
            closing_normal_speed=peak_closing,settled_seconds=elapsed,settled_samples=window.samples,
            actor_scope="existing_identity_or_named_categories_with_bounded_rider_tripwire",
            geometry_scope="current_accepted_mod_steer_and_measured_body",
            calibration="C0_UNRUN"})
        phase="grounded";ground_seen=true;air_samples=0;first_contact=nil;peak_closing=0;reset_windows()
        return output(f,true,quality)
    end
    function object:cancel(reason)
        if stopped then return false,"stopped" end
        unavailable(previous,type(reason)=="string" and reason or "cancelled",true)
        return true,"cancelled"
    end
    return table.freeze(object)
end
return table.freeze(Landing)
