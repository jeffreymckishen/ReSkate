-- ReSkate grants 500 ms of follow on each accepted call. The body is still
-- ours after stop_follow, so the owner drains its commands before release.
local Follow={window_ms=500,margin_ms=150}
Follow.__index=Follow
local MAX_START=9007199254740991-Follow.window_ms

function Follow.new(body,attachment)
    return setmetatable({body=body,attachment=attachment},Follow)
end

-- Estimate from the clock *before* the call. Leave room for a force command
-- to finish and for clock resolution. Never extend from a body read alone.
function Follow:live(now)
    return self.deadline~=nil and not self.closed and not self.inflight
        and type(now)=="number" and now>=self.last and now<self.deadline-Follow.margin_ms
end

-- Skate can only take a rider velocity when it is not following a body.
-- Keep the same body and attachment, but grant no lease while the single
-- velocity write waits for the next physics step.
function Follow:pause(now,stop_follow)
    if not self:live(now) then return false end
    self.inflight=true
    local answer=table.pack(pcall(stop_follow,self.body))
    self.inflight=false
    if self.closed or not answer[1] or answer.n~=2 or answer[2]~=true then
        self.closed=true
        return false
    end
    self.paused_at=now
    self.deadline=nil
    return true
end

-- When a high landing pitches the bike uphill, let the rider bend
-- forward as the rear wheel comes down. The bike and the visible pose
-- still use the measured frame. Only Skate's on-foot root turns here.
function Follow:landing_pitch(q,grounded,age)
    local angle=0
    if grounded and age and age>=0 and age<180 and type(q)=="table" then
        local norm=0
        for i=1,4 do
            if type(q[i])~="number" then return end
            norm+=q[i]^2
        end
        if math.abs(norm-1)<.001 and 1-2*(q[1]^2+q[3]^2)>.65 then
            local rise=2*(q[2]*q[3]-q[1]*q[4])
            local pitch=math.asin(math.clamp(rise,-1,1))
            angle=math.clamp(pitch-math.rad(26),0,math.rad(10))*math.min(1,(180-age)/30)
        end
    end
    if angle==0 and not self.bent then return end
    self.bent=angle>0
    self.attachment.root_in_body={math.sin(angle*.5),0,0,math.cos(angle*.5)}
end

function Follow:refresh(now,follow)
    if self.closed or self.inflight then return false,"follow closed or busy" end
    if type(now)~="number" or not (now>=0 and now<=MAX_START)
        or self.paused_at and not (now>=self.paused_at and now-self.paused_at<=85)
        or not self.paused_at and self.started and not self:live(now) then
        self.closed=true
        return false,"follow expired or clock invalid"
    end
    self.inflight=true
    local answer=table.pack(pcall(follow,self.body,self.attachment))
    self.inflight=false
    if self.paused_at and not self.closed and answer.n==3 and answer[1] and answer[2]==false and answer[3]=="not_ready" then
        return false,"not_ready"
    end
    if self.closed or not answer[1] or answer.n~=2 or answer[2]~=true then
        self.closed=true
        return false,answer[1] and type(answer[3])=="string" and answer[3] or "follow call failed"
    end
    self.paused_at=nil
    self.started=self.started or now
    self.last=now
    self.deadline=now+Follow.window_ms
    return true
end

function Follow:stop(stop_follow)
    self.closed=true
    if self.inflight then return false,"follow call in progress" end
    if self.stop_attempted then return self.stopped==true end
    self.stop_attempted=true
    local answer=table.pack(pcall(stop_follow,self.body))
    self.stopped=answer[1] and answer.n==2 and answer[2]==true
    return self.stopped
end

return table.freeze(Follow)
