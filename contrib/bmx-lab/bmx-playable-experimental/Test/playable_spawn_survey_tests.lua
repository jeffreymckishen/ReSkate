-- Pure local spawn survey fixtures; no game, native query or input is used.
local Rec=require("./ride_r1_record")
local G=require("./bike_geometry")
local Visual=require("./bike_visual")
local M=require("./force_math")
local Surface=require("./mount_surface").legacy_v2
local T={}
function T.run()
 local cases,assertions=0,0
 local function check(ok,why)assertions+=1;assert(ok,why)end
 local function case(name,fn)cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why))end
 local function radius(p)return math.sqrt(p[1]^2+p[3]^2)end
 local function survey(options)
  options=options or {};local p={0,.5,0};local probes,floor_index=0,0
  local function cast(ray,floor)
   probes+=1
   if floor then
    floor_index+=1
    if floor_index==1 and options.floor_fault then
     if options.floor_fault=="malformed" then return "hit",{0/0,0,0}end
     return options.floor_fault
    end
    local top=0
    if options.planter and (ray.from[1]^2+(ray.from[3]-options.planter)^2)<=.25^2 then top=2.03 end
    if top>ray.from[2] then return "unavailable"end
    return "hit",{ray.from[1],top,ray.from[3]}
   end
   if options.obstacle_fault then return options.obstacle_fault end
   if options.planter then
    local dx,dz=ray.to[1]-ray.from[1],ray.to[3]-ray.from[3]
    local t=math.clamp((-ray.from[1]*dx+(options.planter-ray.from[3])*dz)/(dx*dx+dz*dz),0,1)
    local x,z=ray.from[1]+t*dx,ray.from[3]+t*dz
    if x*x+(z-options.planter)^2<=.25^2 and ray.from[2]<=2.03 then return "hit"end
   end
   return "clear"
  end
  local floor,misses={},0
  for _,ray in ipairs(Rec.survey_floor_rays(p,0))do
   local status,hit=cast(ray,true);local v=status=="hit" and Rec.survey_floor_hit(ray,hit)
   if v then floor[#floor+1]={dx=ray.dx,dz=ray.dz,y=v[2]}else misses+=1 end
  end
  local plane=Rec.survey_plane(floor)
  local verdict=Rec.survey_judge(0,floor,misses,plane,0)
  if not verdict.pass then return verdict,probes end
  local blocked=0;local rays=Rec.survey_obstacle_rays(p,0,plane)
  for i,ray in ipairs(rays)do
   if cast(ray,false)~="clear" then blocked+=1 end
   if i%(Rec.SURVEY_RAYS_PER_TICK-1)==0 or i==#rays then
    local check_ray=Rec.survey_check_ray(p,0);local status,hit=cast(check_ray,true)
    if status~="hit" or not Rec.survey_on_plane(plane,check_ray,Rec.survey_floor_hit(check_ray,hit)) then
     return {pass=false,why="closing floor query changed"},probes
    end
   end
  end
  return Rec.survey_judge(0,floor,misses,plane,blocked),probes
 end
 case("geometry plus margin fits the derived local radius",function()
  check(Rec.SURVEY_R==1.25 and Rec.SURVEY_CLEARANCE_MARGIN_M==.5,"local clearance radius")
  for _,capsule in ipairs(G.capsules)do
   for _,endpoint in ipairs({capsule.a,capsule.b})do
    check(radius(endpoint)+capsule.radius+.5<=Rec.SURVEY_R,"every capsule endpoint plus radius and margin is covered")
   end
  end
  for _,axle in ipairs({G.front_axle,G.rear_axle})do
   check(radius(axle)+G.wheel_radius+.5<=Rec.SURVEY_R,"full wheel extent and margin covered")
  end
  check(Rec.SURVEY_FOOTPRINT_M<=.75,"current footprint fits authored sizing")
  local counts=Rec.survey_counts()
  check(counts.floor==180 and counts.obstacle==1080 and Rec.SURVEY_RAYS_PER_TICK==32,"original query counts and tick budget")
  local expected={.75,.875,1,1.125,1.25}
  for i,r in ipairs(expected)do check(Rec.SURVEY_FLOOR_RINGS[i]==r,"local floor ring"..i)end
  for _,ray in ipairs(Rec.survey_obstacle_rays({0,.5,0},0,{a=0,b=0,c=0}))do
   check(math.abs(radius(ray.from)-.75)<1e-9 and math.abs(radius(ray.to)-1.25)<1e-9,"unchanged inner ring and local outer ring")
  end
 end)
 case("native hull omits duplicate tyre contacts before a curb reaches the wheel ray",function()
  -- A 100 mm curb sits 150 mm ahead of the front hub. At the ordinary
  -- measured -5 mm wheel gap the old near-sphere already touches its top
  -- edge, although the vertical hub ray still observes the lower floor.
  local root={0,-.005,0};local orientation={0,0,0,1}
  local d=assert(Visual.definition(root,orientation))
  check(#G.capsules==8 and #d.capsules==6,"authored metadata retained; only six native frame/rider solids")
  check(d.mass==G.mass and d.inertia.x==G.inertia[1] and d.inertia.y==G.inertia[2]
   and d.inertia.z==G.inertia[3] and math.abs(d.position.y-root[2]-G.com[2])<1e-7
   and d.rotation[4]==1,"body mass inertia and COM convention unchanged")
  local function same(v,p)
   return math.abs(v.x-p[1])<1e-7 and math.abs(v.y-p[2])<1e-7 and math.abs(v.z-p[3])<1e-7
  end
  local lowest=math.huge
  for i,c in ipairs(d.capsules)do
   local source=G.capsules[i+2]
   check(same(c.a,M.sub(source.a,G.com)) and same(c.b,M.sub(source.b,G.com))
    and c.radius==source.radius,"retained native capsule is unchanged original"..(i+2))
   lowest=math.min(lowest,d.position.y+math.min(c.a.y,c.b.y)-c.radius)
  end
  check(G.capsules[5].a[1]==0 and G.capsules[5].b[1]==0
   and G.capsules[5].a[3]==-.31*G.scale and G.capsules[5].b[3]==-.09*G.scale
   and G.capsules[5].radius==.10*G.scale,"saddle fallback keeps its original index and geometry")
  local old=G.capsules[1]
  check(math.abs(old.radius-(G.wheel_radius-.035))<1e-12 and math.abs(old.b[2]-old.a[2]-.010)<1e-12,
   "fixture reaches the actual old near-sphere geometry")
  local curb_height,forward_distance=.10,.15
  local old_low_center=root[2]+old.a[2]
  local edge_distance=math.sqrt(forward_distance^2+(old_low_center-curb_height)^2)
  check(edge_distance<old.radius,"old native tyre proxy collides before the vertical ray crosses the curb")
  local curb_z=G.front_axle[3]+forward_distance
  local floor_gap=root[2]+G.front_axle[2]-G.wheel_radius
  check(G.front_axle[3]<curb_z and floor_gap>-.006 and floor_gap<-.004,
   "actual vertical wheel query remains over the lower floor with ordinary supporting gap")
  check(lowest>curb_height,"all retained native solids clear this curb without inventing wheel support")
 end)
 case("nearby planter outside spawn footprint does not veto Mount",function()
  local verdict,probes=survey({planter=2})
  check(verdict.pass,"2m planter outside local clearance must not reject spawn")
  check(probes==Rec.survey_counts().probes,"all floor/obstacle/closing floor queries still required")
 end)
 case("planter intruding at1m still refuses spawn",function()
  local verdict=survey({planter=1})
  check(not verdict.pass,"intruding planter cannot become clear terrain")
 end)
 case("missing malformed unavailable floor still refuses",function()
  for _,fault in ipairs({"clear","malformed","unavailable"})do
   local verdict=survey({floor_fault=fault})
   check(not verdict.pass and verdict.floor_misses>0,"unsafe floor result remains a refusal: "..fault)
  end
 end)
 case("obstruction and unknown obstacle results still refuse",function()
  for _,fault in ipairs({"hit","unavailable","malformed"})do
   local verdict=survey({obstacle_fault=fault})
   check(not verdict.pass and verdict.blocked>0,"every obstacle ray must be clear: "..fault)
  end
 end)
 case("freshness movement heading and residual limits stay original",function()
  check(Rec.SURVEY_RESIDUAL_M==.04 and Rec.SURVEY_SLOPE_DEG==.5
   and Rec.SURVEY_DOWNHILL_DEG==.5 and Rec.SURVEY_UPHILL_DEG==.75,"terrain limits unchanged")
  check(Rec.SURVEY_MAX_AGE_MS==45000 and Rec.SURVEY_MOVE_M==.25 and Rec.SURVEY_TURN_RAD==math.rad(5),"freshness limits unchanged")
  local sv={pass=true,at=0,p={0,.5,0},heading=0}
  check(Rec.survey_fresh(sv,{position={0,.5,0},heading=0},45000),"original age boundary")
  check(not Rec.survey_fresh(sv,{position={0,.5,0},heading=0},45001),"old survey still rejected")
  check(not Rec.survey_fresh(sv,{position={.251,.5,0},heading=0},1),"moved rider still rejected")
  check(not Rec.survey_fresh(sv,{position={0,.5,0},heading=math.rad(6)},1),"turned rider still rejected")
 end)
 case("steep playable banks do not become their own obstacles",function()
  local p={17,4,-23}
  local old_horizontal_hits=0
  for _,slope in ipairs({0,20,32,34.5,35})do
   for _,downhill in ipairs({0,math.pi/4,math.pi/2,math.pi,5*math.pi/4})do
    local grade=math.tan(math.rad(slope))
    local plane={a=3,b=grade*math.sin(downhill),c=grade*math.cos(downhill)}
    local function ground(x,z)return plane.a+plane.b*(x-p[1])+plane.c*(z-p[3])end
    for _,heading in ipairs({0,math.pi/3,math.pi,-math.pi/2})do
     local rays=Surface.survey_obstacle_rays(p,heading,plane)
     check(#rays==Surface.survey_counts().obstacle,"every orientation keeps the full space check")
     local blocked,lowest_gap,gap_drift=0,math.huge,0
     for _,ray in ipairs(rays)do
      -- A segment through a planar solid is blocked if either endpoint is
      -- underground. Heights between the endpoints are linear on this terrain.
      local from_gap=ray.from[2]-ground(ray.from[1],ray.from[3])
      local to_gap=ray.to[2]-ground(ray.to[1],ray.to[3])
      if from_gap<=0 or to_gap<=0 then blocked+=1 end
      gap_drift=math.max(gap_drift,math.abs(from_gap-to_gap))
      lowest_gap=math.min(lowest_gap,from_gap,to_gap)
      if ray.from[2]-ground(ray.to[1],ray.to[3])<=0 then old_horizontal_hits+=1 end
     end
     check(blocked==0,"clear banks stay clear at every slope and heading")
     check(gap_drift<1e-10,"clearance does not fall toward the uphill end")
     check(lowest_gap>=.30-1e-10,"the lowest lane keeps its ground clearance")
    end
   end
  end
  check(old_horizontal_hits>0,"the fixture reaches the horizontal-ray ground collision regression")
 end)
 case("steep surface advice remains useful whichever way the rider faces",function()
  local slope=math.tan(math.rad(36))
  for _,heading in ipairs({0,math.pi/2,math.pi})do
   local floor={}
   for _,ray in ipairs(Surface.survey_floor_rays({0,.5,0},heading))do
    floor[#floor+1]={dx=ray.dx,dz=ray.dz,y=slope*ray.dz}
   end
   local verdict=Surface.playable_survey_judge(heading,floor,0,Surface.playable_survey_plane(floor),0)
   check(not verdict.pass,"turning cannot make this same steep plane mountable")
   check(math.abs(verdict.slope_deg-36)<1e-9,"the measured grade is independent of facing")
   check(verdict.why=="This surface is too steep to get on. Move to gentler ground and try again.",
    "the retry advice changes the ground rather than the heading")
  end
 end)
 case("following a bank still detects a real wall",function()
  local p={0,.5,0}
  for _,slope in ipairs({-34.5,0,34.5})do
   local plane={a=0,b=0,c=math.tan(math.rad(slope))}
   local blocked=0
   for _,ray in ipairs(Surface.survey_obstacle_rays(p,0,plane))do
    local dz=ray.to[3]-ray.from[3]
    if math.abs(dz)>1e-10 then
     local t=(.95-ray.from[3])/dz
     if t>=0 and t<=1 then
      local x=ray.from[1]+t*(ray.to[1]-ray.from[1])
      local y=ray.from[2]+t*(ray.to[2]-ray.from[2])
      if math.abs(x)<=.2 and y>=plane.c*.95 and y<=plane.c*.95+2 then blocked+=1 end
     end
    end
   end
   local floor={}
   for _,ray in ipairs(Surface.survey_floor_rays(p,0))do floor[#floor+1]={dx=ray.dx,dz=ray.dz,y=plane.c*ray.dz}end
   local verdict=Surface.playable_survey_judge(0,floor,0,Surface.playable_survey_plane(floor),blocked)
   check(blocked>0 and not verdict.pass,"a wall remains blocked on both uphill and downhill terrain")
   check(verdict.why=="Something is too close to the bike. Step away from it and try again.","the retry prompt still names the obstruction")
  end
 end)
 -- The narrow-platform policy still uses real serialized observations. Keeping
 -- these helpers on the public functions avoids fitting a second test plane.
 local Long=require("./mount_surface")
 local required={[1]=true,[7]=true,[13]=true,[14]=true,[15]=true,[16]=true}
 local function long_sdk_hit(ray,y)
  return {status="hit",position=vector.create(ray.from[1],y,ray.from[3]),
   fraction=(ray.from[2]-y)/(ray.from[2]-ray.to[2])}
 end
 local function long_floor(p,heading,degrees,amend)
  local floor={};local grade=math.tan(math.rad(degrees or 0))
  for _,ray in ipairs(Long.survey_floor_rays(p,heading))do
   local packet=long_sdk_hit(ray,p[2]-.5+grade*ray.dz)
   if amend then packet=amend(ray,packet)end
   floor[#floor+1]=Long.floor_observation(ray,packet)
  end
  return floor
 end
 local function long_judge(p,heading,floor,blocked)
  local misses=0
  for _,row in ipairs(floor)do if row.status=="unavailable"then misses+=1 end end
  local plane=Long.playable_survey_plane(floor,p,heading)
  return Long.playable_survey_judge(heading,floor,misses,plane,blocked or 0,p),plane
 end
 local function long_closing(p,heading,plane,amend)
  local groups={}
  for tick=1,5 do
   local rows={}
   for _,ray in ipairs(Long.survey_check_rays(p,heading,tick))do
    local packet=long_sdk_hit(ray,plane.a+plane.b*ray.dx+plane.c*ray.dz)
    if amend then packet=amend(tick,ray,packet)end
    rows[#rows+1]=Long.floor_observation(ray,packet)
   end
   groups[#groups+1]=rows
  end
  return groups
 end
 local function detached(value)
  if type(value)~="table"then return value end
  local out={};for key,item in pairs(value)do out[key]=detached(item)end;return out
 end
 case("long-platform role geometry keeps the full obstacle and closing budgets",function()
  check(Long.PLAYABLE_SURFACE_POLICY=="long_platform_support_v3","new default policy is explicit")
  check(Surface.PLAYABLE_SURFACE_POLICY=="wheel_support_v2","old cases exercise the unchanged legacy policy")
  local p,heading={17,4,-23},math.pi/3
  local rays=Long.survey_floor_rays(p,heading);local old=Surface.survey_floor_rays(p,heading)
  local counts=Long.survey_counts()
  check(#rays==16 and counts.floor==16 and counts.obstacle==144 and counts.closing==15,
   "six mandatory support roles are added without dropping any obstacle lane")
  check(counts.probes==175 and counts.ticks==6 and Long.SURVEY_RAYS_PER_TICK==32,
   "the 16 plus144 plus15 queries fit the unchanged per-tick cap")
  for i,ray in ipairs(rays)do
   check(ray.id==i and math.abs(ray.dx^2+ray.dz^2-.75^2)<1e-10,"stable role and common radius"..i)
   check(ray.from[1]==p[1]+ray.dx and ray.to[3]==p[3]+ray.dz
    and ray.from[2]==p[2]+1 and ray.to[2]==p[2]-3,"world segment is bound to its measured offset"..i)
   if i<=12 then check(ray.dx==old[i].dx and ray.dz==old[i].dz,"old full ring retained"..i)end
  end
  local fx,fz=Rec.survey_dir(heading,0);local lx,lz=Rec.survey_dir(heading,90)
  for _,i in ipairs({13,14})do check(rays[i].dx*fx+rays[i].dz*fz>.74,"front flank is forward")end
  for _,i in ipairs({15,16})do check(rays[i].dx*fx+rays[i].dz*fz<-.74,"rear flank is rearward")end
  check(math.abs((rays[13].dx-rays[14].dx)*lx+(rays[13].dz-rays[14].dz)*lz)>.199999,
   "front flanks provide measured lateral separation")
  check(math.abs((rays[15].dx-rays[16].dx)*lx+(rays[15].dz-rays[16].dz)*lz)>.199999,
   "rear flanks provide measured lateral separation")
 end)
 case("long-platform accepts known peripheral drops while six supports remain measured",function()
  local p,heading={0,.5,0},0
  for _,lower in ipairs({false,true})do
   local floor=long_floor(p,heading,0,function(ray,packet)
    if required[ray.id]then return packet end
    return lower and long_sdk_hit(ray,-.7) or {status="clear"}
   end)
   local verdict,plane=long_judge(p,heading,floor)
   check(verdict.pass and plane~=nil,"known peripheral drops do not erase actual long-strip support")
   check(#Long.survey_obstacle_rays(p,heading,plane)==144,"all bank-following clearance lanes remain")
   local closing=long_closing(p,heading,plane)
   local support=Long.support_packet(floor,closing,p,heading,plane,#Long.survey_obstacle_rays(p,heading,plane))
   check(support~=nil and Long.validate_support(support,p,heading,plane),"only complete closing evidence produces support")
   check(not long_judge(p,heading,floor,1).pass,"a real obstruction still refuses this same strip")
  end
 end)
 case("long-platform distinguishes known drops from unknown or malformed observations",function()
  local p,heading={0,.5,0},0
  local floor=long_floor(p,heading,0,function(ray,packet)
   return ray.id==1 and {status="clear"}or packet
  end)
  check(not long_judge(p,heading,floor).pass,"a required rear-center miss is not an optional drop")
  for _,fault in ipairs({"unavailable","missing_fraction","bad_fraction","nan_fraction","wrong_position","unknown_status"})do
   floor=long_floor(p,heading,0,function(ray,packet)
    if ray.id~=2 then return packet end
    if fault=="unavailable"then return {status="unavailable"}end
    if fault=="missing_fraction"then packet.fraction=nil
    elseif fault=="bad_fraction"then packet.fraction+=.1
    elseif fault=="nan_fraction"then packet.fraction=0/0
    elseif fault=="wrong_position"then packet.position=vector.create(ray.from[1]+.1,0,ray.from[3])
    else return {status="not_observed"}end
    return packet
   end)
   check(floor[2].status=="unavailable","invalid SDK packets stay unavailable: "..fault)
   local verdict,plane=long_judge(p,heading,floor)
   check(not verdict.pass,"unknown optional observations do not become known clear: "..fault)
   check(Long.support_packet(floor,{},p,heading,plane,144)==nil,"unknown evidence cannot be packaged: "..fault)
  end
 end)
 case("long-platform keeps raised terrain and broken support refusals",function()
  local p,heading={0,.5,0},0
  for _,height in ipairs({-.7,.2999,.3001})do
   local floor=long_floor(p,heading,0,function(ray,packet)
    return ray.id==2 and long_sdk_hit(ray,height)or packet
   end)
   check(long_judge(p,heading,floor).pass==(height<=.30),"optional terrain keeps the measured upward .30m boundary")
  end
  local floor=long_floor(p,heading,0,function(ray,packet)
   return ray.id==13 and long_sdk_hit(ray,.9)or packet
  end)
  check(not long_judge(p,heading,floor).pass,"broken mandatory support cannot be classified as a peripheral drop")
 end)
 case("long-platform role labels cannot replace non-collinear measured coverage",function()
  local p,heading={0,.5,0},0
  local floor=long_floor(p,heading,0)
  local points={}
  for _,row in ipairs(floor)do
   if required[row.id]then
    row.position[1]=0
    points[#points+1]={dx=row.position[1]-p[1],dz=row.position[3]-p[3],y=row.position[2]}
   end
  end
  check(Rec.survey_plane(points)==nil,"actual fitter rejects collinear measured support")
  check(Long.playable_survey_plane(floor,p,heading)==nil,"complete IDs do not rescue a collapsed measured stencil")
  floor=long_floor(p,heading,0)
  for _,row in ipairs(floor)do if required[row.id]then row.position[3]=.74 end end
  check(Long.playable_survey_plane(floor,p,heading)==nil,"front and rear measurements must remain separated")
  floor=long_floor(p,heading,0)
  for _,row in ipairs(floor)do if required[row.id]then row.position[1]*=.7 end end
  check(Long.playable_survey_plane(floor,p,heading)==nil,"nominal rays do not substitute for measured lateral width")
 end)
 case("long-platform uses the actual bank fitter at the35degree boundary",function()
  local p={7,2,-11}
  for _,heading in ipairs({0,math.pi/2,-math.pi/3})do
   for _,degrees in ipairs({0,20,34.99,35,35.01})do
    local floor=long_floor(p,heading,degrees)
    local verdict,plane=long_judge(p,heading,floor)
    check(plane~=nil,"a fully measured planar bank has a fitted plane")
    local measured=math.deg(math.atan(math.sqrt(plane.b^2+plane.c^2)))
    check(verdict.pass==(measured<=35),"the actual fitted slope keeps the hard35degree boundary")
    check(verdict.slope_deg==measured,"reported grade comes from the measured vector-quantized world plane")
    if degrees==34.99 then check(verdict.pass,"a demonstrably inside34.99degree bank passes") end
    if degrees==35.01 then
     check(not verdict.pass,"a demonstrably outside35.01degree bank refuses")
     -- A bank the whole ring agrees with keeps the slope words at every heading.
     check(verdict.why=="This surface is too steep to get on. Move to gentler ground and try again.",
      "a uniform steep bank is still told as too steep")
     check(verdict.outer_drop_count==0 and not verdict.optional_terrain_raised,"a uniform bank has no ring disagreement")
    end
    local points={}
    for _,row in ipairs(floor)do if required[row.id]then
     points[#points+1]={dx=row.position[1]-p[1],dz=row.position[3]-p[3],y=row.position[2]}
    end end
    local actual=Rec.survey_plane(points)
    check(actual~=nil and math.abs(actual.a-plane.a)<1e-9 and math.abs(actual.b-plane.b)<1e-9
     and math.abs(actual.c-plane.c)<1e-9,"the production fitter owns the tested plane")
   end
  end
 end)
 local SOMETHING_IN_WAY="Something is in the way of the bike, or the ground is too steep. Move a little and try again."
 -- t816 (2026-11-27): the front required rays landed on a stopped taxi's bonnet on a level road and the fit
 -- tilted to about 37.6 degrees. The ring rays stay on the road, so they disagree with the plane.
 case("a car's bonnet under the front supports is not told as a slope",function()
  local p={7,2,-11}
  for _,heading in ipairs({0,math.pi/3})do
   local floor=long_floor(p,heading,0,function(ray,packet)
    if ray.id==7 or ray.id==13 or ray.id==14 then return long_sdk_hit(ray,p[2]-.5+1.15)end
    return packet
   end)
   local verdict=long_judge(p,heading,floor)
   check(not verdict.pass,"a bonnet under the front supports still refuses")
   check(verdict.slope_deg>35 and verdict.residual_mm<=30,"the six required points fit a steep plane closely")
   check(verdict.outer_drop_count>0 and verdict.optional_terrain_raised==false,
    "the level ring lies below that plane, and nothing is above it")
   check(verdict.why==SOMETHING_IN_WAY,"the refusal names something in the way: "..tostring(verdict.why))
  end
 end)
 -- t822 (2026-11-27): two raised required points gave a 61 degree fit with a residual under the broken limit.
 case("two raised required points reach the slope branch with the combined words",function()
  local p={7,2,-11}
  for _,side in ipairs({13,14})do
   local floor=long_floor(p,0,0,function(ray,packet)
    if ray.id==7 then return long_sdk_hit(ray,p[2]-.5+.678)end
    if ray.id==side then return long_sdk_hit(ray,p[2]-.5+.721)end
    return packet
   end)
   local verdict=long_judge(p,0,floor)
   check(not verdict.pass,"the raised points refuse")
   check(verdict.slope_deg>35 and verdict.residual_mm<300,
    "the refusal is the slope branch, not the broken one: "..tostring(verdict.slope_deg).." "..tostring(verdict.residual_mm))
   -- Recorded 2026-11-27: the fit is 61.34 degrees, as in t822, with a 286 mm residual, 14 mm under the broken limit.
   check(math.abs(verdict.slope_deg-61.339)<.01 and verdict.residual_mm==286,
    "the t822 shape fits 61.34 degrees with a 286 mm residual: "..tostring(verdict.slope_deg).." "..tostring(verdict.residual_mm))
   check(verdict.optional_terrain_raised==true,"a ring ray lies above the tilted plane")
   check(verdict.why==SOMETHING_IN_WAY,"the refusal names something in the way: "..tostring(verdict.why))
  end
 end)
 -- Steep ground that is only as narrow as the six supports is not one plane across the ring either. The
 -- combined words are still true for it. Headings 0 and math.pi/3; the ten other rays hit the level floor.
 case("a narrow steep kicker under the six supports gets the combined words",function()
  local p={7,2,-11}
  for _,heading in ipairs({0,math.pi/3})do
   local floor=long_floor(p,heading,0,function(ray,packet)
    if required[ray.id]then return long_sdk_hit(ray,p[2]-.5+math.tan(math.rad(40))*ray.dz)end
    return packet
   end)
   local verdict=long_judge(p,heading,floor)
   check(not verdict.pass and verdict.slope_deg>35,"a 40 degree kicker refuses on its slope")
   check(verdict.why==SOMETHING_IN_WAY,"the kicker gets the combined words: "..tostring(verdict.why))
  end
 end)
 case("long-platform closing groups require three current compatible role hits",function()
  local p,heading={3,2,-4},math.pi/3
  local floor=long_floor(p,heading,20);local verdict,plane=long_judge(p,heading,floor)
  check(verdict.pass,"fixture starts on accepted measured terrain")
  local groups=long_closing(p,heading,plane)
  for tick,rows in ipairs(groups)do
   local expected=tick%2==1 and {13,14,1}or {15,16,7}
   check(#rows==3,"every closing tick measures a non-collinear triple")
   for i,id in ipairs(expected)do check(rows[i].id==id,"closing roles alternate without substituting a center ray")end
   check(Long.check_closing(plane,rows,p,heading,tick),"fresh compatible closing triple passes")
   for _,status in ipairs({"clear","unavailable"})do
    local changed=detached(rows);changed[1].status=status;changed[1].position=nil;changed[1].fraction=nil
    check(not Long.check_closing(plane,changed,p,heading,tick),"a missing or unknown closing hit refuses")
   end
   local changed=detached(rows);local ray=Long.survey_check_rays(p,heading,tick)[1]
   changed[1]=Long.floor_observation(ray,long_sdk_hit(ray,plane.a+plane.b*ray.dx+plane.c*ray.dz+.3001))
   check(not Long.check_closing(plane,changed,p,heading,tick),"changed support beyond .30m refuses")
  end
  check(not Long.check_closing(plane,groups[1],p,heading,2),"a prior opposite-role group is not current evidence")
  local duplicate=detached(groups[1]);duplicate[2]=detached(duplicate[1])
  check(not Long.check_closing(plane,duplicate,p,heading,1),"duplicate roles do not replace the third measurement")
 end)
 case("long-platform support packets preserve frozen context and complete closing evidence",function()
  local p,heading={0,.5,0},0
  local floor=long_floor(p,heading,0);local verdict,plane=long_judge(p,heading,floor)
  check(verdict.pass,"fixture has measured support")
  local groups=long_closing(p,heading,plane)
  local support=Long.support_packet(floor,groups,p,heading,plane,#Long.survey_obstacle_rays(p,heading,plane))
  check(support~=nil and support.version==3 and Long.validate_support(support,p,heading,plane),"complete version3 evidence validates")
  local function frozen_tree(value)
   if type(value)~="table"then return end
   check(table.isfrozen(value),"every stored evidence table is frozen")
   for _,item in pairs(value)do frozen_tree(item)end
  end
  check(Long.support_packet(floor,groups,p,heading,plane,143)==nil,"one missing known-clear obstacle query refuses")
  check(Long.support_packet(floor,groups,p,heading,plane)==nil,"an omitted clearance count is not silently accepted")
  frozen_tree(support)
  check(not Long.validate_support(support,{1,.5,0},heading,plane),"another rider position cannot reuse this packet")
  check(not Long.validate_support(support,p,heading+math.pi/2,plane),"another heading cannot reuse this packet")
  local short=detached(groups);short[5]=nil
  check(Long.support_packet(floor,short,p,heading,plane,144)==nil,"all five closing groups are required")
  local repeated=detached(groups);repeated[2]=detached(repeated[1])
  check(Long.support_packet(floor,repeated,p,heading,plane,144)==nil,"copied closing groups cannot replace alternating evidence")
 end)
 return {cases=cases,assertions=assertions,native_qualified=false}
end
return T
