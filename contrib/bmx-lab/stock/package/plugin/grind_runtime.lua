-- Peg support has its own accepted history. It never claims wheel grounding,
-- a native grind, a landed trick, or points from the game's score system.
local M=require("./force_math")
local Frame=require("./frame_identity")
local Identity=require("./lease_identity")
local Probe=require("./grind_probe")
local Contact=require("./grind_contact")
local Forces=require("./forces")
local Grind={force_limit=15000,torque_limit=2000}
local GRAVITY={0,-9.8,0}
local HOP_SPEED=Forces.tuning().hop_delta_speed
local function empty(reason)
    return {valid=true,active=false,phase="none",side="none",reason=reason,
        force={0,0,0},torque={0,0,0},hop_impulse={0,0,0},hop_applied=false,hop_event_id=0,
        native_grind=false,wheel_grounded=false,prediction_only=true,scope="measured_peg_support"}
end
local function supports_hop(body,contacts)
    for i=1,2 do
        local row=contacts[i]
        local sample={separation=row.separation,contact={status="hit",point=row.point,
            normal=row.normal,forward=row.tangent,surface_velocity=row.surface_velocity}}
        if not Forces.eligible_support(body,sample,.005,.004) then return false end
    end
    return true
end
function Grind.new()
    local last_serial,last_sequence,last_hop,side,steps,pending=nil,nil,0,"none",0,nil
    local object={}
    function object:reset()
        last_serial,last_sequence,last_hop,side,steps,pending=nil,nil,0,"none",0,nil
    end
    function object:preview(raw,facts,body,controls,wheel_grounded)
        pending=nil
        local f=Frame.copy(raw)
        local out=empty("support_unavailable")
        if not f or not f.valid or not f.fresh or not f.gates.focused or f.gates.menu_open
            or not M.valid_body(body) or type(controls)~="table" or type(wheel_grounded)~="boolean"
            or last_serial and Identity.compare(f.serial,last_serial)~=1 then
            out.valid=false;out.reason="frame_unavailable";return out,nil
        end
        local candidate={serial=f.serial,last_hop=last_hop,side="none",steps=0}
        local token=table.freeze({})
        local function finish() pending={token=token,state=candidate};return out,token end
        if wheel_grounded then out.reason="wheel_supported";return finish() end
        if controls.enabled~=true then out.reason="controls_disabled";return finish() end
        local pair=Probe.project(facts,f,body)
        if not pair then return finish() end
        local brake,id,strength=controls.brake or 0,controls.hop_event_id or 0,controls.hop_strength or 0
        if not M.finite(brake) or brake<0 or brake>1 or not M.finite(id) or id%1~=0 or id<0 or id>4294967295
            or not M.finite(strength) or strength<0 or strength>1 or (id==0)~=(strength==0) then
            out.reason="invalid_controls";return finish()
        end
        local touching=Probe.supported(facts,f)
        candidate.side=touching and pair.side or "none"
        candidate.steps=touching and (side==pair.side and last_serial and Identity.bounded_delta(f.serial,last_serial,1)==1 and steps+1 or 1) or 0
        out.side=pair.side
        -- A measured touch does not prove support when the delayed command
        -- acts. Both pegs must still qualify in that forecast, including their
        -- point velocity and the existing shallow recovery allowance.
        if touching and id>last_hop and strength>0
            and supports_hop(f.body,facts.pair.contacts) and supports_hop(body,pair.contacts) then
            -- The same event ledger owns ground and peg pops. Accepted history
            -- consumes this ID once; a refused preview never spends the hop.
            out.hop_impulse=M.mul(pair.normal,body.mass*HOP_SPEED*strength)
            out.hop_applied=true;out.hop_event_id=id;out.phase="hop_out";out.reason="peg_hop"
            candidate.last_hop=id;candidate.side="none";candidate.steps=0
            return finish()
        end
        for _,row in ipairs(pair.contacts) do row.friction=touching and .02+.25*brake or 0 end
        local up=M.turn(body.orientation,{0,1,0})
        local roll=math.atan2(M.dot(pair.tangent,M.cross(pair.normal,up)),M.dot(pair.normal,up))
        -- The combined rigid rider cannot move its centre of mass over the
        -- pegs. A bounded authored roll couple supplies that balance during
        -- capture too. It counters only the measured peg load and roll error;
        -- it cannot pull toward an edge, align yaw, or rescue a missing peg.
        local feedback=math.clamp(-90*roll-25*M.dot(body.angular_velocity,pair.tangent),-120,120)
        local torque={0,0,0}
        local solved=Contact.solve(body,pair.contacts,GRAVITY,f.seconds)
        for _=1,8 do
            if not solved.valid or not solved.active then break end
            local current=M.dot(torque,pair.tangent)
            local next_torque=math.clamp(feedback-M.dot(solved.torque,pair.tangent),-1800,1800)
            if math.abs(next_torque-current)<.01 then break end
            torque=M.mul(pair.tangent,next_torque)
            local predicted=M.copy(body)
            predicted.angular_velocity=M.add(predicted.angular_velocity,M.mul(M.tensor(body,torque,true),f.seconds))
            solved=Contact.solve(predicted,pair.contacts,GRAVITY,f.seconds)
        end
        if not solved.valid or not solved.active then
            candidate.side="none";candidate.steps=0
            out.reason=solved.issue or "separating";return finish()
        end
        out.force=solved.force;out.torque=M.add(solved.torque,torque)
        if M.length(out.force)>Grind.force_limit or M.length(out.torque)>Grind.torque_limit then
            candidate.side="none";candidate.steps=0;out=empty("grind_force_limit");return finish()
        end
        out.active=true;out.reason=touching and "measured_double_peg_support" or "measured_peg_approach";out.speed=solved.speed
        out.class=pair.class
        out.front_separation=facts.pair.contacts[1].separation
        out.rear_separation=facts.pair.contacts[2].separation
        out.forecast_front_separation=pair.contacts[1].separation
        out.forecast_rear_separation=pair.contacts[2].separation
        out.phase=not touching and "peg_approach" or candidate.steps<3 and "peg_contact" or math.abs(solved.speed)<.3 and "peg_stall" or "double_peg"
        out.support_steps=candidate.steps;out.normal_impulse=solved.normal_impulse
        return finish()
    end
    function object:adopt(token,sequence)
        assert(pending and pending.token==token,"grind candidate is foreign, stale or already adopted")
        assert(Identity.is_nonzero_u64(sequence) and (not last_sequence or Identity.compare(sequence,last_sequence)==1),
            "grind acceptance sequence did not advance")
        local candidate=pending.state
        last_serial,last_sequence,last_hop=candidate.serial,sequence,candidate.last_hop
        side,steps=candidate.side,candidate.steps;pending=nil
    end
    return object
end
return table.freeze(Grind)
