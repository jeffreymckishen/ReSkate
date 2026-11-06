-- The parked model owns no body, Follow, input or score. Its separate IDs let
-- the riding owner finish its normal cleanup without taking the bike away.
local M=require("./force_math")
local G=require("./bike_geometry")
local Visual=require("./bike_visual")
local P={}
local RETRY_MS=500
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
        local sy,cy=math.sin(yaw/2),math.cos(yaw/2)
        local sr,cr=math.sin(math.rad(75)/2),math.cos(math.rad(75)/2)
        local rotation={sy*sr,sy*cr,cy*sr,cy*cr}
        -- Ground placement uses the actual mesh bounds. Keeping the measured
        -- model meanwhile avoids a missing frame if streaming delays a query.
        current={root=root,rotation=rotation,world=world}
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
        local floor=-math.huge
        for _,offset in ipairs({{0,0},{.6,0},{-.6,0},{0,.6},{0,-.6}}) do
            local x,z=root[1]+offset[1],root[3]+offset[2]
            local called,hit=pcall(R.world.raycast,vector.create(x,root[2]+1,z),vector.create(x,root[2]-20,z))
            if not called or typeof(hit)~="vector" or hit.y>root[2]+1 or hit.y<root[2]-20
                or math.abs(hit.x-x)>.025 or math.abs(hit.z-z)>.025 then return end
            floor=math.max(floor,hit.y)
        end
        local matrices=Visual.matrices({root[1],0,root[3]},current.rotation)
        local low=math.huge
        for part,matrix in ipairs(matrices) do
            local box=bounds[part]
            if not box then return end
            for _,x in ipairs({box[1][1],box[2][1]}) do
                for _,y in ipairs({box[1][2],box[2][2]}) do
                    for _,z in ipairs({box[1][3],box[2][3]}) do
                        low=math.min(low,matrix[2]*x+matrix[6]*y+matrix[10]*z+matrix[14])
                    end
                end
            end
        end
        for _,matrix in ipairs(matrices) do matrix[14]+=floor-low+.015 end
        if publish(matrices) and current then current.settled=true end
    end
    function object:unload() self:clear();closed=true end
    function object:status() return {visible=next(requested)~=nil,settled=current~=nil and current.settled==true} end
    return object
end
return P
