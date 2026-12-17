-- Riding needs support under the wheels, not a perfectly flat clearing around
-- the player. This survey estimates the bank; Spawn measures both wheels again.
local Rec=require("./ride_r1_record")
local S=setmetatable({}, {__index=Rec})
S.PLAYABLE_SURFACE_POLICY="wheel_support_v2"
S.PLAYABLE_GRADE_SLOPE_DEG=35
S.PLAYABLE_GRADE_RESIDUAL_M=.30
local STEP=30
local HEIGHTS={.30,.65,1.10,1.65}
function S.survey_floor_rays(p,heading)
    local out={}
    for deg=-180,180-STEP,STEP do
        local x,z=Rec.survey_dir(heading,deg)
        local dx,dz=.75*x,.75*z
        out[#out+1]={dx=dx,dz=dz,from={p[1]+dx,p[2]+1,p[3]+dz},to={p[1]+dx,p[2]-3,p[3]+dz}}
    end
    return out
end
function S.playable_survey_plane(points)
    if #points~=360//STEP then return nil end
    return Rec.survey_plane(points)
end
function S.playable_survey_judge(heading,floor,misses,plane,blocked)
    local out=Rec.survey_judge(heading,floor,misses,plane,blocked)
    out.pass=false;out.grade_required=true
    if misses>0 or #floor~=360//STEP or not plane then
        out.why="The ground drops away here. Move a little and try mounting again."
    elseif plane.residual>S.PLAYABLE_GRADE_RESIDUAL_M then
        out.why="The ground is too broken here. Move a little and try mounting again."
    elseif out.slope_deg>S.PLAYABLE_GRADE_SLOPE_DEG then
        out.why="This surface is too steep to get on. Move to gentler ground and try again."
    elseif blocked>0 then
        out.why="Something is too close to the bike. Step away from it and try again."
    else out.pass=true;out.why="Room checked; measuring wheel support." end
    return out
end
function S.survey_obstacle_rays(p,heading,plane)
    local out={}
    for _,h in ipairs(HEIGHTS) do
        for deg=-180,170,10 do
            local x,z=Rec.survey_dir(heading,deg)
            local dx,dz=.75*x,.75*z
            local tx,tz=1.25*x,1.25*z
            -- Both ends follow the measured bank. A horizontal ray on a steep
            -- uphill slope can hit the ground and mistake it for an obstacle.
            out[#out+1]={from={p[1]+dx,plane.a+plane.b*dx+plane.c*dz+h,p[3]+dz},
                to={p[1]+tx,plane.a+plane.b*tx+plane.c*tz+h,p[3]+tz}}
        end
    end
    return out
end
function S.playable_survey_on_plane(plane,ray,v)
    return type(v)=="table" and type(v[2])=="number"
        and math.abs(v[2]-(plane.a+plane.b*ray.dx+plane.c*ray.dz))<=S.PLAYABLE_GRADE_RESIDUAL_M
end
function S.survey_counts()
    local floor,obstacle=360//STEP,#HEIGHTS*36
    local ft=math.ceil(floor/S.SURVEY_RAYS_PER_TICK)
    local ot=math.ceil(obstacle/(S.SURVEY_RAYS_PER_TICK-1))
    return {floor=floor,obstacle=obstacle,floor_ticks=ft,obstacle_ticks=ot,ticks=ft+ot,probes=floor+obstacle+ot}
end
-- Keep the old twelve-hit policy available to existing callers. The new policy
-- measures a narrow but well-spread patch; an unknown outer ray is still a refusal.
local M=require("./force_math")
local L=setmetatable({legacy_v2=S,PLAYABLE_SURFACE_POLICY="long_platform_support_v3"},{__index=S})
local REQUIRED={[1]=true,[7]=true,[13]=true,[14]=true,[15]=true,[16]=true}
local W,LENGTH=.10,math.sqrt(.75*.75-.10*.10)
local CLEARANCE_RAYS,CLOSING_TICKS=144,5
local function plain(v) return type(v)=="table" and getmetatable(v)==nil end
local function array(v,n)
    if not plain(v) or #v~=n then return false end
    local count=0
    for k in pairs(v) do
        if type(k)~="number" or k%1~=0 or k<1 or k>n then return false end
        count+=1
    end
    return count==n
end
local function fields(v,allowed)
    if not plain(v) then return false end
    for k in pairs(v) do if not allowed[k] then return false end end
    return true
end
local function vec(v) return array(v,3) and M.vec(v,99900) end
local function query_point(v)
    local p=vector.create(v[1],v[2],v[3])
    return {p.x,p.y,p.z} -- Exactly the vector coordinates passed to world.probe.
end
function L.clear_result(raw) return fields(raw,{status=true}) and raw.status=="clear" end
function L.survey_floor_rays(p,heading)
    local rays=S.survey_floor_rays(p,heading)
    local fx,fz,cx,cz=math.sin(heading),math.cos(heading),math.cos(heading),-math.sin(heading)
    for _,offset in ipairs({{LENGTH,W},{LENGTH,-W},{-LENGTH,W},{-LENGTH,-W}}) do
        local dx,dz=offset[1]*fx+offset[2]*cx,offset[1]*fz+offset[2]*cz
        rays[#rays+1]={dx=dx,dz=dz,from={p[1]+dx,p[2]+1,p[3]+dz},to={p[1]+dx,p[2]-3,p[3]+dz}}
    end
    for id,ray in ipairs(rays) do ray.id=id;ray.required=REQUIRED[id]==true end
    return rays
end
local function hit_on_ray(position,fraction,from,to)
    if not vec(position) or not M.finite(fraction) or fraction<0 or fraction>1
        or math.abs(position[1]-from[1])>.025 or math.abs(position[3]-from[3])>.025
        or position[2]>from[2] or position[2]<to[2] then return false end
    return M.length(M.sub(position,M.add(from,M.mul(M.sub(to,from),fraction))))<=.025
end
function L.floor_observation(ray,raw)
    local row={id=ray.id,from=query_point(ray.from),to=query_point(ray.to),status="unavailable"}
    if not plain(raw) then return row end
    if raw.status=="clear" and fields(raw,{status=true}) then row.status="clear"
    elseif raw.status=="hit" and fields(raw,{status=true,position=true,fraction=true}) and typeof(raw.position)=="vector" then
        local p={raw.position.x,raw.position.y,raw.position.z}
        if hit_on_ray(p,raw.fraction,row.from,row.to) then
            row.status="hit";row.position=p;row.fraction=raw.fraction
        end
    end
    return row
end
local function read_row(row,ray)
    if not fields(row,{id=true,from=true,to=true,status=true,position=true,fraction=true}) or row.id~=ray.id
        or not vec(row.from) or not vec(row.to) then return nil end
    local from,to=query_point(ray.from),query_point(ray.to)
    for i=1,3 do if row.from[i]~=from[i] or row.to[i]~=to[i] then return nil end end
    if row.status=="clear" and row.position==nil and row.fraction==nil then return "clear" end
    if row.status=="hit" and hit_on_ray(row.position,row.fraction,from,to) then return "hit",row.position end
    return nil
end
local function point(p,origin) return {dx=p[1]-origin[1],dz=p[3]-origin[3],y=p[2]} end
local function twice_area(a,b,c)
    return math.abs((a.dx-b.dx)*(c.dz-b.dz)-(a.dz-b.dz)*(c.dx-b.dx))
end
local function finite_plane(p)
    return plain(p) and M.finite(p.a) and M.finite(p.b) and M.finite(p.c)
        and M.finite(p.residual) and p.residual>=0
end
local function same_plane(a,b)
    if not finite_plane(a) or not finite_plane(b) then return false end
    for _,key in ipairs({"a","b","c","residual"}) do if math.abs(a[key]-b[key])>1e-8 then return false end end
    return true
end
local function slope(p) return math.deg(math.atan(math.sqrt(p.b*p.b+p.c*p.c))) end
local function fit_floor(floor,p,heading)
    if not vec(p) or not M.finite(heading) or not array(floor,16) then return nil,nil,"The ground could not be checked here. Try again." end
    local rays=L.survey_floor_rays(p,heading)
    local points,by_id,positions={},{},{}
    for id,ray in ipairs(rays) do
        local status,at=read_row(floor[id],ray)
        if not status then return nil,nil,"The ground could not be checked here. Try again." end
        if REQUIRED[id] then
            if status~="hit" then return nil,nil,"The support is too narrow or short here. Move a little and try again." end
            local q=point(at,p);points[#points+1]=q;by_id[id]=q
        end
        positions[id]=at
    end
    local fx,fz,cx,cz=math.sin(heading),math.cos(heading),math.cos(heading),-math.sin(heading)
    local function cross(q) return q.dx*cx+q.dz*cz end
    local function along(q) return q.dx*fx+q.dz*fz end
    if math.abs(cross(by_id[13])-cross(by_id[14]))<.15-1e-6
        or math.abs(cross(by_id[15])-cross(by_id[16]))<.15-1e-6
        or along(by_id[7])-along(by_id[1])<1.40-1e-6
        or twice_area(by_id[13],by_id[14],by_id[1])<.20-1e-6
        or twice_area(by_id[15],by_id[16],by_id[7])<.20-1e-6 then
        return nil,nil,"The support could not be measured across the bike. Move a little and try again."
    end
    local plane=Rec.survey_plane(points)
    if not finite_plane(plane) then return nil,nil,"The support could not be measured here. Try again." end
    local summary={points=points,required_hits=6,known_queries=16,outer_drop_count=0,raised=false}
    for id=1,16 do
        if not REQUIRED[id] then
            local at=positions[id]
            if not at then summary.outer_drop_count+=1
            else
                local delta=at[2]-(plane.a+plane.b*(at[1]-p[1])+plane.c*(at[3]-p[3]))
                if delta<-.30 then summary.outer_drop_count+=1 elseif delta>.30 then summary.raised=true end
            end
        end
    end
    return plane,summary
end
function L.playable_survey_plane(floor,p,heading) return fit_floor(floor,p,heading) end
function L.playable_survey_judge(heading,floor,misses,plane,blocked,p)
    local fitted,summary,why=fit_floor(floor,p,heading)
    local out=Rec.survey_judge(heading,summary and summary.points or {},misses,plane,blocked)
    out.pass=false;out.grade_required=true;out.floor_rays=type(floor)=="table" and #floor or 0
    if not fitted or misses~=0 or not same_plane(plane,fitted) then
        out.floor_misses=math.max(1,misses);out.why=why or "The ground could not be checked here. Try again."
    elseif fitted.residual>.30 then out.why="The ground is too broken here. Move a little and try mounting again."
    -- The plane is fitted to the six required points only. A ring that disagrees with it means something raised
    -- under some of them as often as a steep bank: in t816 (2026-11-27) a stopped taxi's bonnet on a level road.
    elseif slope(fitted)>35 then
        out.why=(summary.raised or summary.outer_drop_count>0)
            and "Something is in the way of the bike, or the ground is too steep. Move a little and try again."
            or "This surface is too steep to get on. Move to gentler ground and try again."
    elseif blocked>0 or summary.raised then out.why="Something is too close to the bike. Step away from it and try again."
    else out.pass=true;out.why="Room checked; measuring wheel support." end
    -- A measured raised edge is a terrain refusal; no lifecycle mount has happened.
    out.optional_terrain_raised=summary~=nil and summary.raised==true
    out.outer_drop_count=summary and summary.outer_drop_count or 0
    return out
end
function L.survey_check_rays(p,heading,tick)
    local rays=L.survey_floor_rays(p,heading)
    local ids=tick%2==1 and {13,14,1} or {15,16,7}
    return {rays[ids[1]],rays[ids[2]],rays[ids[3]]}
end
function L.check_closing(plane,rows,p,heading,tick)
    if not finite_plane(plane) or not array(rows,3) then return false end
    local rays=L.survey_check_rays(p,heading,tick)
    local points={}
    for i,ray in ipairs(rays) do
        local status,at=read_row(rows[i],ray)
        if status~="hit" then return false end
        local q=point(at,p);points[i]=q
        if math.abs(q.y-(plane.a+plane.b*q.dx+plane.c*q.dz))>.30 then return false end
    end
    if twice_area(points[1],points[2],points[3])<.20-1e-6 then return false end
    local fitted=Rec.survey_plane(points)
    return finite_plane(fitted) and fitted.residual<=.30 and slope(fitted)<=35
end
function L.validate_support(raw,p,heading,plane)
    if not fields(raw,{version=true,floor=true,closing=true,clearance_count=true}) or raw.version~=3
        or raw.clearance_count~=CLEARANCE_RAYS or not array(raw.closing,CLOSING_TICKS) then return false end
    local fitted,summary=fit_floor(raw.floor,p,heading)
    if not fitted or not same_plane(fitted,plane) or fitted.residual>.30 or slope(fitted)>35 or summary.raised then return false end
    for tick=1,CLOSING_TICKS do if not L.check_closing(plane,raw.closing[tick],p,heading,tick) then return false end end
    summary.closing_queries=15;summary.clearance_count=CLEARANCE_RAYS
    return true,summary
end
local function frozen_copy(v)
    if type(v)~="table" then return v end
    local out={} for key,value in pairs(v) do out[key]=frozen_copy(value) end
    return table.freeze(out)
end
function L.support_packet(floor,closing,p,heading,plane,clearance_count)
    local raw={version=3,floor=floor,closing=closing,clearance_count=clearance_count}
    if not L.validate_support(raw,p,heading,plane) then return nil end
    return frozen_copy(raw)
end
function L.survey_counts()
    return {floor=16,obstacle=CLEARANCE_RAYS,floor_ticks=1,obstacle_ticks=CLOSING_TICKS,
        closing=15,closing_per_tick=3,ticks=6,probes=175}
end
return L
