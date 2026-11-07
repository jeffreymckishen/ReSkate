-- The parked model owns no body, Follow, input or score. Its separate IDs let
-- the riding owner finish its normal cleanup without taking the bike away.
local M=require("./force_math")
local G=require("./bike_geometry")
local Visual=require("./bike_visual")
local Survey=require("./ride_r1_record")
local P={}
local RETRY_MS=500
local CLEARANCE_M,PLANE_RESIDUAL_M=.015,.003
local MAX_SLOPE=math.tan(math.rad(35))
local function resting_rotation(normal,forward)
    local basis=M.basis(normal,forward)
    if not basis then return nil end
    -- Keep the stopped heading on the bank. Undo the up-to-normal tilt to
    -- find its yaw, then recline around that heading instead of world up.
    local tilt=M.normalized({normal[3],0,-normal[1],1+normal[2]})
    local heading=M.turn({-tilt[1],-tilt[2],-tilt[3],tilt[4]},basis.forward)
    local yaw=math.atan2(heading[1],heading[3])
    local sy,cy=math.sin(yaw/2),math.cos(yaw/2)
    local q={tilt[1]*cy-tilt[3]*sy,tilt[4]*sy,tilt[1]*sy+tilt[3]*cy,tilt[4]*cy}
    local sr,cr=math.sin(math.rad(75)/2),math.cos(math.rad(75)/2)
    return M.normalized({q[1]*cr+q[2]*sr,q[2]*cr-q[1]*sr,q[3]*cr+q[4]*sr,q[4]*cr-q[3]*sr})
end
function P.new(R)
    local bounds,requested={},{}
    local current,closed,level=nil,false,nil
    local object={}
    function object:set_bounds(part,low,high)
        bounds[part]={{low.x,low.y,low.z},{high.x,high.y,high.z}}
    end
    local function remove()
        for id in pairs(requested) do pcall(R.entities.remove,id) end
        table.clear(requested)
    end
    function object:clear() current=nil;remove() end
    local function publish(matrices)
        for part,matrix in ipairs(matrices) do
            local id=part+8
            requested[id]=true
            local ok,accepted=pcall(R.entities.set,id,G.blueprints[part],{matrix=matrix},false,nil,{solid=false})
            if not ok or accepted~=true then object:clear();return false end
        end
        if current then current.matrices=matrices end
        return true
    end
    function object:suspend()
        if current then current.suspended=true end
        remove()
    end
    function object:resume()
        if current and current.suspended and not closed then
            current.suspended=false;current.retry_at=nil;publish(current.matrices)
        end
    end
    function object:leave(sample,pose,world)
        if closed or level~=world then return false end
        local ok,matrices=pcall(Visual.from_sample,sample,pose)
        if not ok or not matrices then return false end
        local q=sample.rotation
        local root=M.sub({sample.position.x,sample.position.y,sample.position.z},M.turn(q,G.com))
        local forward=M.turn(q,{0,0,1})
        local yaw=math.atan2(forward[1],forward[3])
        local heading={math.sin(yaw),0,math.cos(yaw)}
        -- Ground placement uses the actual mesh bounds. Keeping the measured
        -- model meanwhile avoids a missing frame if streaming delays a query.
        current={root=root,forward=heading,world=world}
        if not publish(matrices) then return false end
        return true
    end
    function object:step()
        if closed then return end
        local ok,where=pcall(R.level.current)
        local now_level=ok and type(where)=="table" and where.name or nil
        if now_level~=level then object:clear();level=now_level end
        if not current or current.settled or current.suspended then return end
        local clock=type(R.time)=="table" and R.time.now
        local called,now=false,nil
        if type(clock)=="function" then called,now=pcall(clock) end
        if not called or not M.finite(now) or now<0 or now>9007199254740991-RETRY_MS
            or current.clock_at and now<current.clock_at then return end
        current.clock_at=now
        if current.retry_at and now<current.retry_at then return end
        -- Streaming can take longer than a few frames. Keep the measured bike
        -- visible and try again gently instead of abandoning ground placement.
        current.retry_at=now+RETRY_MS
        local root=current.root
        local points={}
        for _,offset in ipairs({{0,0},{.6,0},{-.6,0},{0,.6},{0,-.6}}) do
            local x,z=root[1]+offset[1],root[3]+offset[2]
            local called,hit=pcall(R.world.raycast,vector.create(x,root[2]+1,z),vector.create(x,root[2]-20,z))
            if not called or typeof(hit)~="vector" or not M.finite(hit.x) or not M.finite(hit.y) or not M.finite(hit.z)
                or hit.y>root[2]+1 or hit.y<root[2]-20 or math.abs(hit.x-x)>.025 or math.abs(hit.z-z)>.025 then return end
            points[#points+1]={dx=hit.x-root[1],dz=hit.z-root[3],y=hit.y}
        end
        local plane=Survey.survey_plane(points)
        -- A high sample is not a horizontal platform. Wait for consistent
        -- ground rather than moving the retained bike onto broken terrain.
        -- The slope tolerance only covers vector rounding at the 35 degree edge.
        if not plane or not M.finite(plane.a) or not M.finite(plane.b) or not M.finite(plane.c)
            or not M.finite(plane.residual) or plane.residual>PLANE_RESIDUAL_M
            or plane.b^2+plane.c^2>MAX_SLOPE^2+1e-7 then return end
        local normal=M.unit({-plane.b,1,-plane.c})
        local rotation=resting_rotation(normal,current.forward)
        if not rotation then return end
        local matrices=Visual.matrices({root[1],plane.a,root[3]},rotation)
        if not matrices then return end
        local low=math.huge
        for part,matrix in ipairs(matrices) do
            local box=bounds[part]
            if not box then return end
            for _,x in ipairs({box[1][1],box[2][1]}) do
                for _,y in ipairs({box[1][2],box[2][2]}) do
                    for _,z in ipairs({box[1][3],box[2][3]}) do
                        local dx=matrix[1]*x+matrix[5]*y+matrix[9]*z+matrix[13]-root[1]
                        local dy=matrix[2]*x+matrix[6]*y+matrix[10]*z+matrix[14]-plane.a
                        local dz=matrix[3]*x+matrix[7]*y+matrix[11]*z+matrix[15]-root[3]
                        low=math.min(low,normal[1]*dx+normal[2]*dy+normal[3]*dz)
                    end
                end
            end
        end
        -- Measure the gap along the support normal, but move only vertically
        -- so settling does not slide the bike away from where it was left.
        local shift=(CLEARANCE_M-low)/normal[2]
        for _,matrix in ipairs(matrices) do matrix[14]+=shift end
        if publish(matrices) and current then current.settled=true end
    end
    function object:unload() self:clear();closed=true end
    function object:status() return {visible=next(requested)~=nil,settled=current~=nil and current.settled==true} end
    return object
end
return P
