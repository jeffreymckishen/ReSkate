-- One optional view per mount. A camera read never contributes to the
-- contact model, changes the rider's input or decides whether a ride ends.
local Camera=require("./camera_policy")
local G=require("./bike_geometry")
local M=require("./force_math")
local HUBS={M.sub(G.front_axle,G.com),M.sub(G.rear_axle,G.com)}
local View={}
View.__index=View
local MAX_GAP_MS=100
local MIN_REACH,CLEARANCE=0.45,0.20

local function note(self,detail)
    if type(self.api.log)=="function" then pcall(self.api.log,"[BMX] Follow camera "..detail) end
end

function View.new(api)
    local rig=Camera.new({distance=3.48,height=1.04,pivot_height=0.42,heading_frequency=5,
        fov=55,fast_fov=64,vertical_lag_limit=0.55,release_rate=3.5,min_distance=MIN_REACH,clearance=CLEARANCE})
    return setmetatable({api=api,rig=rig},View)
end

function View:stop(reason)
    if self.stopped then return end
    self.stopped=true
    if self.requested then
        self.requested=false
        pcall(self.api.camera.release)
    end
    if reason or self.shown then note(self,reason or "released") end
end

-- The arm uses the same measured body and epoch as the completed rider
-- pose. An exhausted budget, unsupported filter or unknown hit is not air.
local function query(self,body,epoch,ray)
    local batch=self.api.world.physics.probe_batch(body,epoch,{{from=ray.from,to=ray.to}},
        {query_preset="camera",require_named_actor_categories_absent=true})
    if type(batch)~="table" or batch.status~="available" or batch.epoch~=epoch
        or batch.requested_query_preset~="camera" or batch.named_actor_categories_absent~=true
        or batch.owned_bodies_excluded~=true or batch.budget_exhausted~=false
        or (batch.native_casts~=1 and batch.native_casts~=2)
        or type(batch.rays)~="table" or #batch.rays~=1 then return nil end
    local row=batch.rays[1]
    if type(row)~="table" then return nil end
    if row.status=="clear" then return self.rig:resolve(nil) end
    if row.status=="hit" and typeof(row.position)=="vector" and type(row.fraction)=="number"
        and row.fraction>=0 and row.fraction<=1 then
        local expected=ray.from+(ray.to-ray.from)*row.fraction
        if vector.magnitude(row.position-expected)<=0.06 then
            -- A minimum arm that ends beyond a wall is unusable.
            if vector.magnitude(row.position-ray.from)<MIN_REACH+CLEARANCE then
                self:stop("released in a tight space")
                return nil
            end
            return self.rig:resolve(row.position)
        end
    end
    return nil
end

-- At short arm lengths the rear wheel is much closer to the eye than
-- the rider. Frame each hub and its tyre radius in the vertical plane.
-- Only adjust pitch, leaving the collision-tested eye and heading alone.
local function frame_wheels(pose,sample,fov)
    local aim=pose.target-pose.eye
    local flat=vector.create(aim.x,0,aim.z)
    local length=vector.magnitude(flat)
    local direction=flat/length
    local pitch=math.atan2(-aim.y,length)
    local limit=math.atan(0.82*math.tan(math.rad(fov)*0.5))
    local goal=pitch
    for _,local_hub in ipairs(HUBS) do
        local hub=M.turn(sample.rotation,local_hub)
        local at=sample.position+vector.create(hub[1],hub[2],hub[3])-pose.eye
        local along=vector.dot(at,direction)
        local distance=math.sqrt(along*along+at.y*at.y)
        if along>0 and distance>G.wheel_radius then
            local bottom=math.atan2(-at.y,along)+math.asin(G.wheel_radius/distance)
            goal=math.max(goal,bottom-limit)
        end
    end
    -- Do not pitch sharply when a wall grazes the ray or the wheel
    -- passes by the camera on a flip. Fade out with the arm's recovery.
    local bound=math.min(1.1,pitch+math.rad(18)*math.clamp((1-pose.pull)*2,0,1))
    if goal<=pitch or bound<=pitch then return pose.target end
    return pose.eye+flat-vector.create(0,length*math.tan(math.min(goal,bound)),0)
end

function View:step(body,sample,cue,now,current,manual)
    if self.stopped then return end
    if not current() then return self:stop() end
    if self.last and (now<self.last or now-self.last>=MAX_GAP_MS) then
        return self:stop("released after a gap in camera samples")
    end
    local camera=self.api.camera
    if self.requested then
        local held,why=camera.held()
        if self.stopped or not current() then return self:stop() end
        if held==true then
            if not self.shown then note(self,"active") end
            self.shown=true
        elseif self.shown or now-self.first>=MAX_GAP_MS then
            return self:stop("unavailable ("..tostring(why)..")")
        end
    end
    if type(cue)~="table" or not sample.serial or sample.serial~=cue.serial or sample.serial==self.serial
        or not sample.epoch or type(cue.airborne)~="boolean" then return end
    self.serial=sample.serial
    local seconds=self.time and sample.time-self.time or sample.seconds
    self.time=sample.time
    local plan=self.rig:step({position=sample.position,velocity=sample.velocity,
        rotation=sample.rotation,grounded=not cue.airborne,manual=manual},seconds)
    if not plan then return end
    local pose=query(self,body,sample.epoch,plan.ray)
    if self.stopped or not current() then return self:stop() end
    if not pose then
        self.missed=(self.missed or 0)+1
        if self.missed==6 and not self.requested then note(self,"waiting for a clear camera query") end
        return
    end
    self.missed=0
    -- Keep the tyres in frame as an obstacle pushes the eye closer.
    -- The rig eases pull back to one on exit, including the first clear frame.
    local fov,target=pose.fov,pose.target
    if pose.pull<1 then
        fov=math.min(84,math.deg(2*math.atan(math.tan(math.rad(fov)*0.5)/pose.pull)))
        target=frame_wheels(pose,sample,fov)
    end
    local ok,why=camera.look(pose.eye,target,fov)
    if ok~=true then return self:stop("declined ("..tostring(why)..")") end
    if self.stopped then pcall(camera.release);return end
    self.requested=true
    self.first=self.first or now
    self.last=now
    if not current() then self:stop() end
end

return View
