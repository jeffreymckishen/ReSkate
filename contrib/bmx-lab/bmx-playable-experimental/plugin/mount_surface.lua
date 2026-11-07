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
return S
