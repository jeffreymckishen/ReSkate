-- Pure local spawn survey fixtures; no game, native query or input is used.
local Rec=require("./ride_r1_record")
local G=require("./bike_geometry")
local Visual=require("./bike_visual")
local M=require("./force_math")
local Surface=require("./mount_surface")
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
 return {cases=cases,assertions=assertions,native_qualified=false}
end
return T
