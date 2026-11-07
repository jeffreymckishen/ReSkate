-- Pure authored bar/tail channels. Turn/catch/blend equations, the .12 catch
-- window and the .06 re-grip blend are the existing tricks.lua _channel policy,
-- with no landing, tally, movement, score or native effect machinery. A
-- ray-qualified airborne interval is not a native collision or a qualified landing.
-- The turns are shorter than that policy's .45 bar and .55 tail, which fit a 1 m
-- hop. A full hop (forces.lua hop_delta_speed) leaves the ground 2 steps after R3
-- and first touches it again 47 steps after. A trick picked 320 ms (19 steps) after
-- R3, as the chop-tricks pad does, landed a .55 tail mid-turn. The tail now turns
-- in 21 steps and its re-grip ends 3 steps before the touch, the bar in 19 and 5
-- before, so a pick a step later still finishes in the air. On the smoothstep the
-- peak rate is 1.5 times the mean: the frame whips at up to 1590 degrees/s (26 a
-- frame) and the bars spin at up to 1740 (29 a frame), against 980 and 1200 at the
-- old times, each still one turn over 20 or so drawn frames. The tail is kept the
-- slower by 2 steps: a whole frame is a bigger throw than the bars.
local Model = {}
local TAU, BAR_SECONDS, TAIL_SECONDS, CATCH_WINDOW, CATCH_BLEND = 2 * math.pi, .31, .34, .12, .06
local function smooth(t) return t * t * (3 - 2 * t) end
function Model.new(primed)
    return {primed=primed==true,airborne=false,air_seconds=0,armed=false,rotating=false,
        waiting=false,caught=false,failed=false,direction=0,elapsed=0,catch_elapsed=0,
        blend_remaining=0,origin=0,angle=0,release=0}
end
function Model.advance(previous,seconds,grounded,request,neutral,duration,allowed)
    -- Only the adapter supplies these checked scalars and existing duration.
    local turn_seconds=duration or BAR_SECONDS
    local c=table.clone(previous)
    if grounded then
        return Model.new(c.primed or neutral and request=="none")
    end
    if not c.primed then return nil,"neutral_ground_prime_required" end
    if not c.airborne then
        c.airborne=true;c.armed=neutral and request=="none"
        return c -- A takeoff sample never starts the bar rotation itself.
    end
    c.air_seconds+=seconds
    if c.air_seconds>15 then return nil,"authored_air_time_exceeded" end
    if c.caught and c.blend_remaining>0 then
        c.blend_remaining=math.max(0,c.blend_remaining-seconds)
        c.release=c.blend_remaining/CATCH_BLEND
    end
    if neutral and request=="none" then c.armed=true end
    if request~="none" then
        -- Consume busy requests while the prior catch is still blending.
        local start=allowed~=false and c.armed and not c.rotating and not c.waiting and not c.failed
            and c.blend_remaining==0 and c.release==0
        c.armed=false
        if start then
            c.rotating,c.caught,c.elapsed=true,false,0
            c.catch_elapsed,c.blend_remaining,c.origin=0,0,c.angle
            c.direction=request=="left" and -1 or 1
            return c -- Existing policy: the request arrived at sample end.
        end
    end
    if c.failed then c.release=1;return c end
    if c.rotating then
        c.elapsed+=seconds
        local progress=math.min(1,c.elapsed/turn_seconds)
        c.angle=c.origin+c.direction*TAU*smooth(progress)
        c.release=math.min(1,progress/.10)
        if progress<1 then return c end
        c.rotating,c.waiting,c.catch_elapsed=false,true,math.max(0,c.elapsed-turn_seconds)
    elseif c.waiting then c.catch_elapsed+=seconds end
    if c.waiting then
        c.release=1
        if c.catch_elapsed>CATCH_WINDOW+1e-9 then c.waiting,c.failed=false,true
        elseif neutral then
            -- This is an authored neutral/catch phase only, never a physical
            -- completion. No count, event, landing or score is generated.
            c.waiting,c.caught=false,true;c.blend_remaining=CATCH_BLEND
        end
    end
    return c
end
-- Closed authored motions.lua entries36/42: One Hander Left/Right, release masks1/2,
-- pose enter .18s/recover .12s, no bar/tail/crank/bike rotation. This is one
-- presentation channel, not the full catalog or a physical completion model.
-- These still fit a full hop unchanged: picked 19 steps after R3 and let go as
-- the hand comes off (180 ms), the hand is back 9 steps before the touch. Held,
-- the stick can stay over for 18 steps (.3 s) and the hand is still back 2 steps
-- before the touch. The chop-tricks pad's 480 ms hold lands with the hand off.
local ONE_HAND=table.freeze({id=36,right_id=42,enter_seconds=.18,recover_seconds=.12})
local OneHand={}
function OneHand.new()
    return {armed=false,active=false,holding=false,recovering=false,elapsed=0,
        recover_elapsed=0,progress=0,phase=0,release=0}
end
function OneHand.advance(previous,seconds,grounded,takeoff,request,neutral,allowed,side)
    local m=table.clone(previous)
    if grounded then return OneHand.new() end
    if takeoff then
        m=OneHand.new();m.armed=neutral and not request;return m
    end
    if neutral and not request then m.armed=true end
    if request then
        local start=m.armed and not m.active and allowed
        m.armed=false -- Busy selections are consumed, never queued.
        if start then
            -- Latch the selected hand until its accepted recovery or reset.
            -- An opposite busy selection is consumed without changing sides.
            m.side=side
            m.active,m.holding,m.recovering=true,false,false
            m.elapsed,m.recover_elapsed,m.progress,m.phase,m.release=0,0,0,0,0
            return m -- Selection arrived at the end of this accepted sample.
        end
    end
    if not m.active then return m end
    if m.recovering then
        m.recover_elapsed=math.min(ONE_HAND.recover_seconds,m.recover_elapsed+seconds)
        local left=1-smooth(m.recover_elapsed/ONE_HAND.recover_seconds)
        m.phase,m.release=left,left
        if m.recover_elapsed+1e-9>=ONE_HAND.recover_seconds then
            m.active,m.recovering,m.phase,m.release=false,false,0,0
        end
        return m
    end
    if not m.holding then
        m.elapsed+=seconds;m.progress=math.min(1,m.elapsed/ONE_HAND.enter_seconds)
        m.phase=smooth(m.progress);m.release=math.min(1,m.progress/.15)
        if m.progress>=1 then m.holding=true end
    end
    if neutral then m.holding,m.recovering,m.recover_elapsed=false,true,0 end
    return m
end
table.freeze(OneHand)
-- Authored motions.lua entries66/72 use the same .18/.12 pose equations,
-- with masks4/8 and no rotations. Each foot side shares one latched state.
local ONE_FOOT=table.freeze({id=66,right_id=72})
local OneFoot=OneHand
function Model.target(c,tail,hand,foot)
    -- Equivalent periodic joint poses within existing articulation bounds.
    local angle=(c.angle+math.pi)%TAU-math.pi
    local tail_angle=tail and (tail.angle+math.pi)%TAU-math.pi or 0
    local tail_release=tail and tail.release or 0
    return table.freeze({valid=true,scope="authored_ray_barspin_target_only",realized=false,
        pose_provenance="measured_rays_authored_wheel_geometry",native_collision_contact=false,
        landing_quality_available=false,completion_qualified=false,barspin=angle,
        tailwhip=tail_angle,movement_bike_pitch=0,movement_bike_roll=0,movement_crank_angle=0,
        barspin_release=c.release,tailwhip_release=tail_release,release_left_hand=math.max(c.release,hand and hand.side~="right" and hand.release or 0),
        release_right_hand=math.max(c.release,hand and hand.side=="right" and hand.release or 0),
        release_left_foot=math.max(tail_release,foot and foot.side=="left" and foot.release or 0),
        release_right_foot=math.max(tail_release,foot and foot.side=="right" and foot.release or 0)})
end
function Model.reserved(c) return c.airborne and (c.rotating or c.waiting) end
table.freeze(Model)
-- Optional accepted-step successor; the legacy observed-step trick adapter is
-- untouched. Only Ride's qualified ray-support record is admitted. This owns
-- no body, query, lease, effect, score or progression authority.
local Frame=require("./frame_identity")
local Identity=require("./lease_identity")
local Catalog=require("./catalog") -- Already staged before the input/adapter graph.
-- Model is the closed pure bar channel above; no extra dependency leaf.
-- Historical barspin scope/diagnostic names remain stable; this private
-- transaction now carries both authored channels, never native completion.
local Runtime={}
local SOURCE={"generation","user","sequence","source_epoch","context_generation",
    "observation_serial","observed_ms","packet"}
local SUPPORT={"known","grounded_known","grounded","epoch","provenance",
    "native_collision_contact","actor_lane","actor_tripwire","landing_quality_available","reason"}
local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function source_matches(a,b,handle)
    if not plain(a) then return false end
    if handle and not rawequal(rawget(a,"lease_handle"),b.lease_handle) then return false end
    for _,name in ipairs(SOURCE) do if rawget(a,name)~=b[name] then return false end end
    return true
end
local function support_copy(raw,frame)
    local support=rawget(raw,"support")
    local contact=rawget(raw,"contact")
    if not plain(support) or not plain(contact) or not plain(rawget(contact,"support"))
        or rawget(contact,"grounded")~=rawget(support,"grounded") then return nil,"ray_support_missing" end
    for _,name in ipairs(SUPPORT) do
        if rawget(contact.support,name)~=rawget(support,name) then return nil,"ray_support_alias_mismatch" end
    end
    if rawget(support,"known")~=true or rawget(support,"grounded_known")~=true
        or type(rawget(support,"grounded"))~="boolean"
        or not rawequal(rawget(support,"epoch"),frame.physics_epoch)
        or rawget(support,"provenance")~="measured_rays_authored_wheel_geometry"
        or rawget(support,"native_collision_contact")~=false
        or rawget(support,"landing_quality_available")~=false
        or rawget(support,"reason")~="landing_quality_not_qualified" then return nil,"ray_support_unqualified" end
    local decoded=rawget(contact,"decoded")
    if not plain(decoded) or rawget(decoded,"valid")~=true or rawget(decoded,"status")~="available"
        or not plain(rawget(decoded,"binding")) or not plain(rawget(decoded,"frame"))
        or not plain(rawget(decoded,"query")) then return nil,"ray_contact_missing" end
    local binding,measured,query=decoded.binding,decoded.frame,decoded.query
    if not rawequal(rawget(binding,"body_handle"),frame.body_handle)
        or not rawequal(rawget(binding,"physics_epoch"),frame.physics_epoch)
        or not rawequal(rawget(binding,"lease_handle"),frame.source.lease_handle)
        or rawget(measured,"serial")~=frame.serial or rawget(measured,"time")~=frame.time
        or rawget(measured,"seconds")~=frame.seconds
        or not source_matches(rawget(measured,"source"),frame.source,false)
        or rawget(query,"epoch_matches")~=true or rawget(query,"accounting_known")~=true
        or rawget(query,"budget_exhausted")~=false or rawget(query,"owned_bodies_excluded")~=true
        or rawget(query,"measurements_complete")~=true then return nil,"ray_contact_binding_mismatch" end
    local lane=rawget(support,"actor_lane")
    if rawget(query,"actor_lane")~=lane then return nil,"ray_actor_lane_mismatch" end
    if lane=="identity" then
        if rawget(query,"local_actor_excluded")~=true
            or rawget(support,"actor_tripwire")~="not_required_identity_lane" then return nil,"ray_actor_unqualified" end
    elseif lane=="named_categories_absent" then
        local tripwire=rawget(support,"actor_tripwire")
        if rawget(query,"named_actor_categories_absent")~=true
            or (tripwire~="authored_rider_crossings_clear_v1"
                and tripwire~="authored_rider_crossings_clear_previous_epoch_v1") then return nil,"ray_actor_unqualified" end
    else return nil,"ray_actor_unqualified" end
    return {grounded=support.grounded,actor_lane=lane,actor_tripwire=support.actor_tripwire}
end
local function actions_copy(raw,frame)
    if not plain(raw) or rawget(raw,"active")~=true
        or not rawequal(rawget(raw,"physics_epoch"),frame.physics_epoch)
        or rawget(raw,"h")~=frame.seconds or not source_matches(rawget(raw,"source"),frame.source,true)
        or type(rawget(raw,"bar_neutral"))~="boolean"
        or type(rawget(raw,"rear_neutral"))~="boolean" then return nil end
    local request=rawget(raw,"handlebar")
    if request~="none" and request~="left" and request~="right" then return nil end
    if request=="left" and rawget(raw,"movement")~=34
        or request=="right" and rawget(raw,"movement")~=44 then return nil end
    local tail_request=rawget(raw,"tailwhip")
    if tail_request~="none" and tail_request~="left" and tail_request~="right" then return nil end
    if tail_request=="left" and rawget(raw,"movement")~=56
        or tail_request=="right" and rawget(raw,"movement")~=52 then return nil end
    local movement=rawget(raw,"movement")
    if not Catalog.valid(movement) then return nil end
    return {request=request,neutral=raw.bar_neutral,tail_request=tail_request,tail_neutral=raw.rear_neutral,
        one_hand_request=movement==ONE_HAND.id or movement==ONE_HAND.right_id,
        one_hand_side=movement==ONE_HAND.id and "left" or movement==ONE_HAND.right_id and "right" or nil,
        one_foot_request=movement==ONE_FOOT.id or movement==ONE_FOOT.right_id,
        one_foot_side=movement==ONE_FOOT.id and "left" or movement==ONE_FOOT.right_id and "right" or nil,
        observation_serial=frame.source.observation_serial}
end
local function reject(why)
    return table.freeze({valid=false,issue=why,scope="accepted_step_ray_barspin_only",
        realized=false,completion_qualified=false})
end
-- Catch facts name an adopted, completed re-grip prediction only. A queue is not proof
-- of native application, physical catch, landing, or progression.
local function authored_events(before_bar,before_tail,before_hand,before_foot,chosen,accepted_sequence)
    local after_hand,after_foot=chosen.hand_state,chosen.foot_state
    -- A released hand is not a completed pose. Require the full authored
    -- entry, then its accepted neutral recovery, all before measured recontact.
    local hand_complete=before_bar.airborne and chosen.state.airborne
        and (before_hand.side=="left" or before_hand.side=="right") and after_hand.side==before_hand.side
        and before_hand.active and before_hand.recovering and before_hand.progress==1
        and before_hand.recover_elapsed<ONE_HAND.recover_seconds
        and not after_hand.active and not after_hand.recovering and after_hand.progress==1
        and after_hand.recover_elapsed+1e-9>=ONE_HAND.recover_seconds
        and after_hand.phase==0 and after_hand.release==0
    local foot_complete=before_bar.airborne and chosen.state.airborne
        and (before_foot.side=="left" or before_foot.side=="right") and after_foot.side==before_foot.side
        and before_foot.active and before_foot.recovering and before_foot.progress==1
        and before_foot.recover_elapsed<ONE_HAND.recover_seconds
        and not after_foot.active and not after_foot.recovering and after_foot.progress==1
        and after_foot.recover_elapsed+1e-9>=ONE_HAND.recover_seconds
        and after_foot.phase==0 and after_foot.release==0
    if not (before_bar.caught and before_bar.blend_remaining>0
        or before_tail.caught and before_tail.blend_remaining>0 or hand_complete or foot_complete) then return nil end
    local rows={}
    local function caught(channel,before,after)
        if before.airborne and after.airborne and before.caught and before.blend_remaining>0
            and before.blend_remaining-chosen.frame.seconds<=0 and after.blend_remaining==0 and after.release==0 then
            rows[#rows+1]=table.freeze({kind="authored_channel_catch",scope="mod_authored_accepted_step",
                channel=channel,direction=before.direction,body_serial=chosen.frame.serial,
                accepted_sequence=accepted_sequence,source_observation_serial=chosen.action.observation_serial,
                catch_phase="regrip_complete",authored_completion=true,
                prediction_only=true,native_application="unobserved",native_application_observed=false,
                native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false})
        end
    end
    caught("barspin",before_bar,chosen.state)
    caught("tailwhip",before_tail,chosen.tail_state)
    if hand_complete then
        rows[#rows+1]=table.freeze({kind="authored_pose_recovery",scope="mod_authored_accepted_step",
            channel="one_hander",movement_id=before_hand.side=="right" and ONE_HAND.right_id or ONE_HAND.id,side=before_hand.side,body_serial=chosen.frame.serial,
            accepted_sequence=accepted_sequence,source_observation_serial=chosen.action.observation_serial,
            catch_phase="regrip_complete",authored_completion=true,
            prediction_only=true,native_application="unobserved",native_application_observed=false,
            native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false})
    end
    if foot_complete then
        rows[#rows+1]=table.freeze({kind="authored_pose_recovery",scope="mod_authored_accepted_step",
            channel="one_footer",movement_id=before_foot.side=="right" and ONE_FOOT.right_id or ONE_FOOT.id,side=before_foot.side,body_serial=chosen.frame.serial,
            accepted_sequence=accepted_sequence,source_observation_serial=chosen.action.observation_serial,
            catch_phase="regrip_complete",authored_completion=true,
            prediction_only=true,native_application="unobserved",native_application_observed=false,
            native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false})
    end
    return #rows>0 and table.freeze(rows) or nil
end
function Runtime.new()
    local state,tail_state,hand_state,foot_state=Model.new(),Model.new(),OneHand.new(),OneFoot.new()
    local observed,accepted,action_seen,consumed,sequence,draft,air_started
    local revision,stopped,stop_reason=0,false,nil
    local support_unknown,support_issue=false,nil
    local object={}
    local function result(frame,support,next_state,next_tail,next_hand,next_foot)
        local source={lease_handle=frame.source.lease_handle}
        for _,name in ipairs(SOURCE) do source[name]=frame.source[name] end
        return table.freeze({valid=true,issue="candidate",scope="accepted_step_ray_barspin_only",
            realized=false,completion_qualified=false,native_collision_contact=false,
            landing_quality_available=false,actor_lane=support.actor_lane,actor_tripwire=support.actor_tripwire,
            binding=table.freeze({body_handle=frame.body_handle,physics_epoch=frame.physics_epoch,
                lease_handle=frame.source.lease_handle,serial=frame.serial,time=frame.time,seconds=frame.seconds,
                source=table.freeze(source)}),visual_targets=Model.target(next_state,next_tail,next_hand,next_foot),
            requests=table.freeze({rotation_reserved=Model.reserved(next_state) or Model.reserved(next_tail),scope="model_request_only"})})
    end
    function object:preview(raw,actions)
        -- One outstanding candidate at most. Replacement/refusal never adopts.
        draft=nil
        if stopped then return reject(stop_reason or "stopped") end
        local frame,why=Frame.copy(raw)
        if not frame then return reject(why) end
        if not frame.fresh or not frame.gates.focused or frame.gates.menu_open then return reject("owner_or_focus_gate") end
        local continuity=Frame.classify(observed,frame)
        if continuity.kind~="prime" and continuity.kind~="successor" and continuity.kind~="duplicate" then
            return reject(continuity.reason)
        end
        if accepted and Identity.compare(frame.serial,accepted.serial)~=1 then return reject("body_step_already_adopted") end
        local support,support_issue=support_copy(raw,frame)
        if not support then return reject(support_issue) end
        local action=actions_copy(actions,frame)
        if not action then return reject("invalid_mapped_barspin_actions") end
        if action_seen and action_seen.observation_serial==action.observation_serial
            and (action_seen.request~=action.request or action_seen.neutral~=action.neutral
                or action_seen.tail_request~=action.tail_request or action_seen.tail_neutral~=action.tail_neutral
                or action_seen.one_hand_request~=action.one_hand_request
                or action_seen.one_hand_side~=action.one_hand_side
                or action_seen.one_foot_request~=action.one_foot_request
                or action_seen.one_foot_side~=action.one_foot_side) then
            return reject("actions_duplicate_changed")
        end
        -- Observe every eligible physical frame, including an eventual refused
        -- command, but do not change accepted model time, action consumption or
        -- articulation. This preserves chronology across command backpressure.
        observed,action_seen=frame,action
        -- Keep the existing authored-air bound on measured time as well, so
        -- repeated discarded candidates cannot extend it by freezing model h.
        if state.airborne and not support.grounded and air_started and frame.time-air_started>15 then
            return reject("authored_air_time_exceeded")
        end
        local request=consumed~=action.observation_serial and action.request or "none"
        local next_state,model_issue=Model.advance(state,frame.seconds,support.grounded,request,action.neutral,BAR_SECONDS,not hand_state.active and not foot_state.active)
        if not next_state then return reject(model_issue) end
        local tail_request=consumed~=action.observation_serial and action.tail_request or "none"
        local next_tail,tail_issue=Model.advance(tail_state,frame.seconds,support.grounded,tail_request,action.tail_neutral,TAIL_SECONDS,not hand_state.active and not foot_state.active)
        if not next_tail then return reject(tail_issue) end
        local hand_request=consumed~=action.observation_serial and action.one_hand_request
        local can_pose=not next_state.rotating and not next_state.waiting and next_state.release==0
            and not next_tail.rotating and not next_tail.waiting and next_tail.release==0
        local next_hand=OneHand.advance(hand_state,frame.seconds,support.grounded,
            not state.airborne and next_state.airborne,hand_request,action.tail_neutral,can_pose and not foot_state.active,action.one_hand_side)
        local foot_request=consumed~=action.observation_serial and action.one_foot_request
        local next_foot=OneFoot.advance(foot_state,frame.seconds,support.grounded,
            not state.airborne and next_state.airborne,foot_request,action.tail_neutral,can_pose and not hand_state.active,action.one_foot_side)
        local out=result(frame,support,next_state,next_tail,next_hand,next_foot)
        local candidate=table.freeze({scope="private_ray_barspin_candidate_v1"})
        local next_air=next_state.airborne and (state.airborne and air_started or frame.time) or nil
        draft={token=candidate,revision=revision,frame=frame,action=action,state=next_state,tail_state=next_tail,hand_state=next_hand,foot_state=next_foot,result=out,air_started=next_air}
        return out,candidate
    end
    function object:invalidate_support(raw,reason)
        if stopped then return false,"stopped" end
        local frame,why=Frame.copy(raw)
        if not frame then return false,why end
        if not frame.fresh or not frame.gates.focused or frame.gates.menu_open then return false,"owner_or_focus_gate" end
        local continuity=Frame.classify(observed,frame)
        if continuity.kind~="prime" and continuity.kind~="successor" and continuity.kind~="duplicate"
            and continuity.kind~="gap" then
            return false,continuity.reason
        end
        if accepted and Identity.compare(frame.serial,accepted.serial)<0 then return false,"body_step_regressed" end
        -- Basic measured chronology still advances while actor proof is lost.
        -- Retain accepted sequence and consumed-source high-water marks, but
        -- revoke every unadopted token and require neutral known ground again.
        observed=frame;draft=nil
        if not support_unknown then
            state,tail_state,hand_state,foot_state=Model.new(),Model.new(),OneHand.new(),OneFoot.new()
            air_started=nil;revision+=1
        end
        support_unknown=true
        support_issue=type(reason)=="string" and #reason>0 and #reason<=100 and reason or "actor_support_continuity_lost"
        return true,"support_invalidated"
    end
    function object:discard(candidate)
        if not draft or not rawequal(candidate,draft.token) then return false,"stale_candidate" end
        draft=nil;return true
    end
    function object:adopt(candidate,accepted_sequence)
        if stopped then return false,"stopped" end
        if not draft or not rawequal(candidate,draft.token) or draft.revision~=revision then return false,"stale_candidate" end
        if not Identity.is_nonzero_u64(accepted_sequence)
            or sequence and Identity.compare(accepted_sequence,sequence)~=1 then return false,"invalid_accepted_sequence" end
        -- Root alone calls this after exact native admission and force-history
        -- adoption. This local sequence check is not a native receipt itself.
        local chosen=draft
        local events=authored_events(state,tail_state,hand_state,foot_state,chosen,accepted_sequence)
        state,tail_state,hand_state,foot_state,accepted,consumed,sequence=chosen.state,chosen.tail_state,chosen.hand_state,chosen.foot_state,chosen.frame,chosen.action.observation_serial,accepted_sequence
        air_started=chosen.air_started;revision+=1;draft=nil
        if support_unknown then
            if chosen.state.primed then support_unknown,support_issue=false,nil
            else support_issue="neutral_ground_prime_required" end
        end
        local receipt={valid=true,scope="predictive_accepted_ray_barspin_only",realized=false,
            completion_qualified=false,serial=accepted.serial,accepted_sequence=sequence,
            visual_targets=chosen.result.visual_targets,requests=chosen.result.requests}
        if events then receipt.authored_events=events end
        return true,table.freeze(receipt)
    end
    function object:cancel(reason)
        if stopped then return end
        draft=nil;stopped=true;state,tail_state,hand_state,foot_state=Model.new(),Model.new(),OneHand.new(),OneFoot.new();revision+=1
        stop_reason=type(reason)=="string" and #reason>0 and #reason<=100 and reason or "cancelled"
    end
    object.stop=object.cancel
    function object:status()
        return table.freeze({scope="accepted_step_ray_barspin_only",realized=false,completion_qualified=false,
            stopped=stopped,issue=stop_reason or support_issue or "none",revision=revision,
            accepted_sequence=sequence,serial=accepted and accepted.serial or nil,
            visual_targets=Model.target(state,tail_state,hand_state,foot_state),rotation_reserved=Model.reserved(state) or Model.reserved(tail_state)})
    end
    return table.freeze(object)
end
-- The pure channels and their turn times, for bike_physics_tests to time each
-- trick against a full hop's flight. They hold no ride's state and grant nothing.
Runtime.channels=table.freeze({Model=Model,OneHand=OneHand,OneFoot=OneFoot,
    bar_seconds=BAR_SECONDS,tail_seconds=TAIL_SECONDS})
return table.freeze(Runtime)