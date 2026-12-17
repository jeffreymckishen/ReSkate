local Stage=require("./force_stage")
local Forces=require("./forces")
local World=require("./sim_world")
local M=require("./force_math")
local T={}
function T.run()
 local n=0
 local function check(ok,why)n+=1;assert(ok,why)end
 -- Small ground corrections have more stick travel, with the existing lock, air input and gesture channels.
 local Input=require("./input")
 local function request(x,grounded,settings,y)
  local mapper=Input.new(settings)
  local raw=Input.raw({available=true})
  mapper:update_observation(raw,{grounded=grounded},1/60)
  raw.left_x,raw.left_y=x,y or 0
  return mapper:update_observation(raw,{grounded=grounded},1/60)
 end
 local half=request(.56,true)
 check(half.active and math.abs(half.steer-.3875)<1e-10,"half ground stick gives a finer steering request")
 check(math.abs(request(-.56,true).steer+half.steer)<1e-10,"fine steering is symmetric")
 check(math.abs(request(.56,false).steer-.5)<1e-10,"the air keeps its original half-stick response")
 check(math.abs(request(.56,true,{steer_curve=0}).steer-.5)<1e-10,"a zero curve retains the linear response")
 check(math.abs(request(.56,true,{steer_curve=1}).steer-.125)<1e-10,"the bounded curve can use a full cubic response")
 local previous=-1
 for i=0,10 do
  local stick=i/10
  local raw=stick==0 and 0 or .12+.88*stick
  local out=request(raw,true)
  check(out.active and out.steer>previous and out.steer<=stick+1e-10,"ground response increases through stick "..i)
  check(math.abs(request(-raw,true).steer+out.steer)<1e-10,"left and right match at stick "..i)
  check(not out.hop_pressed and out.manual==0 and out.nose_manual==0,"steering alone makes no hop or manual "..i)
  previous=out.steer
 end
 check(request(0,true).steer==0 and request(.1,true).steer==0,"the neutral deadzone stays neutral")
 check(request(.11,true).steer>0 and request(.11,true).steer<.01,"fine steering comes in gradually after the drift band")
 -- Rolling the thumb forward and back must never turn lateral drift into a carve.
 for _,side in ipairs({-1,1}) do
  for j=-50,50 do
   local y=j/50
   local vertical=request(0,true,nil,y)
   for _,x in ipairs({.05,.09,.10}) do
    local drift=request(side*x,true,nil,y)
    check(drift.active and drift.steer==0 and drift.air_yaw==0,"drift during a pump at "..x..", "..y)
   end
   local trim=request(side*.11,true,nil,y)
   check(side*trim.steer>=0 and side*trim.steer<.01,"the first correction stays fine through a pump")
   local previous_trim=0
   for k=10,25 do
    local left=request(-k/100,true,nil,y)
    local right=request(k/100,true,nil,y)
    check(math.abs(left.steer+right.steer)<1e-10 and right.steer>=previous_trim,
      "a larger correction cannot reduce steering at "..k..", "..y)
    previous_trim=right.steer
   end
   check(math.abs(vertical.front_weight-trim.front_weight)<.05,"the steering cap leaves vertical travel available")
  end
 end
 check(request(.1,true,nil,1).steer==0 and request(-.1,false,nil,-1).air_yaw==0,
  "straight fore and aft inputs absorb small sideways errors")
 check(request(.26,false).air_yaw==0 and request(.30,false).air_yaw>0,
  "small airborne corrections start above the noise band")
 for _,side in ipairs({-1,1}) do
  for _,y in ipairs({.45,.70,.90}) do
   local straight=request(side*.40,false)
   for _,pitch in ipairs({-y,y}) do
    local tilted=request(side*.40,false,nil,pitch)
    check(math.abs(tilted.air_yaw-straight.air_yaw)<1e-9 and tilted.steer==tilted.air_yaw,
     "pitch alone must not change a light spin at 40 percent travel")
   end
   local last=0
   for i=25,65 do
    local out=request(side*i/100,false,nil,side*y)
    check(side*out.air_yaw>=last and (i>27 or out.air_yaw==0),
     "air yaw rises continuously out of the horizontal deadzone")
    last=side*out.air_yaw
   end
  end
  local m=Input.new()
  local function turn(grounded,x,y)
   return m:update_observation({available=true,left_x=side*x,left_y=y},{grounded=grounded},1/60)
  end
  turn(true,0,0)
  for _=1,45 do turn(true,.32,.90) end
  local launch=turn(false,.32,.90)
  check(launch.air_yaw==0 and turn(false,.32,0).air_yaw==0 and turn(false,.6,0).air_yaw==0,
   "easing pitch after a long carve must not arm a spin")
  check(turn(false,1,0).air_yaw==side,"a full push still starts a spin after the carve")
 end
 for _,side in ipairs({-1,1}) do
  local function moving()
   local m=Input.new()
   m:update({available=true},{grounded=true},1/60)
   return function(x,y,ground)
    return m:update({available=true,left_x=side*x,left_y=side*y},{grounded=ground==true},1/60)
   end
  end
  local turn=moving()
  turn(.6,0)
  check(turn(.6,.26).air_pitch==0 and side*turn(.6,.65).air_pitch>.4,
   "holding a turn accepts fresh pitch without magnifying vertical noise")
  local pump=moving()
  for _=1,24 do pump(.6,.65,true) end
  check(pump(.6,.65).air_pitch==0,"a held pump stays unarmed")
  -- The radial stick length can cross the flip threshold even when the
  -- thumb moves only sideways. Check both sides of each vertical push.
  for _,dir in ipairs({-1,1}) do
   for _,row in ipairs({{.10,.841},{.15,.840},{.22,.838}}) do
    local x,y=dir*row[1],row[2]
    local held=moving()
    for _=1,40 do held(0,y,true) end
    for _=1,5 do
     local out=held(x,y)
     check(not out.flip and out.air_yaw==0,
      "sideways drift must not flip or spin a held pump at "..x..", "..y)
    end
    local fresh=moving()
    for step=1,3 do
     local out=fresh(x,.845)
     check(out.air_yaw==0 and (step<3 and not out.flip or step==3 and out.flip==side),
      "a fresh vertical push with the same drift flips only after a continuous hold")
    end
   end
  end
  for _,x in ipairs({.24,.35}) do
   local carve=moving()
   for _=1,4 do carve(x,.92,true) end
   for _=1,6 do check(not carve(.235,.92).flip,"a held diagonal cannot start a flip by straightening") end
  end
  local wide=moving()
  wide(.235,.92)
  for _=1,5 do check(not wide(.27,.92).flip,"a wider diagonal breaks the hold") end
 end
 for _,side in ipairs({-1,1}) do
  local m=Input.new()
  local function chord(i)
   local x=i==1 and .67 or i==2 and .77 or 1
   return m:update({available=true,left_shoulder=i>=1,right_shoulder=i>=3,right_x=i>=1 and side*x or 0},
    {grounded=false},1/60)
  end
  local none=chord(0).movement
  check(chord(1).movement==none and chord(2).movement==none,"a soft first bumper waits for the second")
  local picks={}
  for i=3,9 do
   local pick=chord(i).movement
   if pick~=none then table.insert(picks,pick) end
  end
  check(#picks==1 and picks[1]==22,"a staggered invert fires just once")
 end
 check(request(1,true).steer==1 and request(-1,true).steer==-1,"both full-lock requests are retained")
 local ground,air=request(.56,true,nil,.28),request(.56,false,nil,.28)
 check(ground.front_weight==air.front_weight and ground.rear_weight==air.rear_weight,
  "the steering curve leaves the weight channels alone")
 local stage=Stage.new()
 local recorded=Forces.proposed_body()
 recorded.linear_velocity={-.13,0,3.04};recorded.angular_velocity={.04,.95,-.20}
 check(stage:admit_measured(recorded),"recorded human turning sample must stay admitted")
 local invalid=Forces.proposed_body();invalid.linear_velocity={0,0,41}
 check(not stage:admit_measured(invalid),"bounded overspeed stop remains")
 local downhill=Forces.proposed_body();downhill.linear_velocity={0,0,13}
 check(stage:admit_measured(downhill),"rolling down a hill past pedalling speed rides on")
 local drop=Forces.proposed_body();drop.linear_velocity={0,-7,0}
 check(stage:admit_measured(drop),"dropping off a ledge rides on")
 invalid.linear_velocity={0,41,0}
 check(not stage:admit_measured(invalid),"vertical stop remains unchanged")
 local terrain=World.terrain.flat()
 local body,wheels=World.place(terrain,{speed=2.9})
 local start=M.copy(body.center_of_mass)
 local maximum_speed,maximum_tilt,maximum_roll,maximum_distance=0,0,0,0
 for step=1,1800 do
  check(stage:admit_measured(body),"normal measured steering rejected at step"..step)
  local samples=World.contacts(terrain,body,Forces.tuning().gravity)
  local steer=step<=120 and 0 or (math.floor((step-121)/60)%2==0 and 1 or -1)
  local out,candidate=stage:preview(Forces.native_seconds,body,wheels,samples,{pedal=1,steer=steer,brake=0})
  check(out.valid,"turning force refused at step"..step..":"..tostring(out.issue))
  stage:_adopt(candidate)
  body=World.integrate(body,out,Forces.tuning().gravity,Forces.native_seconds);wheels=out.wheels
  local q=M.normalized(body.orientation)
  local up=M.turn(q,{0,1,0});local forward=M.turn(q,{0,0,1})
  local tilt=math.deg(math.acos(math.clamp(up[2],-1,1)))
  local roll=math.abs(M.dot(body.angular_velocity,forward))
  maximum_speed=math.max(maximum_speed,math.sqrt(body.linear_velocity[1]^2+body.linear_velocity[3]^2))
  maximum_tilt=math.max(maximum_tilt,tilt);maximum_roll=math.max(maximum_roll,roll)
  maximum_distance=math.max(maximum_distance,M.length(M.sub(body.center_of_mass,start)))
  check(tilt<55 and roll<8 and maximum_distance<512,"playable measured envelope exceeded")
 end
 check(maximum_speed>3.04,"replay crosses the original failure speed")
 check(maximum_distance>8.5,"replay leaves the original tiny spawn envelope")
 print(string.format("steering_replay steps=1800 max_speed=%.6f max_tilt=%.6f max_roll=%.6f max_distance=%.6f",maximum_speed,maximum_tilt,maximum_roll,maximum_distance))
 check(maximum_speed<8,"governor must bound repeated steering speed")
 -- First establish actual accepted wheel support, then roll the front tyre
 -- onto an 8.5 mm road step while turning at the recorded failure velocity.
 local road_stage=Stage.new()
 local road_body,road_wheels=World.place(terrain,{speed=4.04})
 local seed,seed_candidate=road_stage:preview(Forces.native_seconds,road_body,road_wheels,
  World.contacts(terrain,road_body,Forces.tuning().gravity),{pedal=0,steer=0,brake=0})
 check(seed.valid and seed.normal_load[1]>0 and seed.normal_load[2]>0,"road-step fixture needs accepted support")
 check(seed.compliant_normal_mask~=0,"unsupported first touchdown retains landing compliance")
 road_stage:_adopt(seed_candidate)
 road_body=World.integrate(road_body,seed,Forces.tuning().gravity,Forces.native_seconds);road_wheels=seed.wheels
 road_body.linear_velocity={.89,-.01,4.04};road_body.angular_velocity={.02,-.88,.06}
 local hubs=World.hubs(road_body)
 local edge=(hubs[1][3]+hubs[2][3])/2
 local road={height=function(z)return z>=edge and .0084716 or 0 end,slope=function()return 0 end}
 local road_samples=World.contacts(road,road_body,Forces.tuning().gravity)
 check(road_samples[1].contact.status=="hit" and road_samples[1].separation<-.008
  and road_samples[1].separation>-.015,"small front road step is within the old landing allowance")
 local crossing,crossing_candidate=road_stage:preview(Forces.native_seconds,road_body,road_wheels,road_samples,
  {pedal=1,steer=-1,brake=0})
 check(crossing.valid,"supported road step must recover instead of stopping: "..tostring(crossing.issue))
 check(crossing.grounded and crossing.normal_load[1]>0,"road step produces real supporting normal response")
 check(crossing.compliant_normal_mask~=0,"supported rolling retains finite normal compliance across the road step")
 check(M.length(crossing.force)<=6000 and M.length(crossing.torque)<=2000,"road response retains native force and torque caps")
 road_stage:_adopt(crossing_candidate)
 -- R11: a hop arrives on a raised front lip while the rear wheel is still
 -- 454 mm above the lower floor. Preserve the measured -3.34 m/s descent.
 local impact_stage=Stage.new()
 local impact_body,impact_wheels=World.place(terrain,{speed=2.5336})
 impact_body.orientation={0,-.13937808573246002,0,.9902393221855164}
 impact_body.center_of_mass[2]+=.45448318504373963
 impact_body.linear_velocity={-.6993664503097534,-3.34,2.435194253921509}
 impact_body.angular_velocity={-2.590921758383047E-05,-2.343758524148143E-06,6.673593452433124E-05}
 for _,wheel in ipairs(impact_wheels)do wheel.angular_speed=9.630650616204395 end
 local impact_hubs=World.hubs(impact_body)
 local lip_edge=(impact_hubs[1][3]+impact_hubs[2][3])/2
 local lip={height=function(z)return z>=lip_edge and .4592097053437958 or 0 end,slope=function()return 0 end}
 -- World.contacts uses its ordinary 0.15 m ray margin. This hop stage actually
 -- queries 0.75 m below each tyre, which is why R11 also saw the rear floor.
 check(impact_stage.tuning.wheel_probe_extra==.75,"fixture uses the actual hop query range")
 local function impact_contacts(body,support_planes)
  local samples={};local forward=M.turn(M.normalized(body.orientation),{0,0,1})
  for i,hub in ipairs(World.hubs(body))do
   local query_terrain=lip
   if support_planes then
    local height=support_planes[i]
    query_terrain={height=function()return height end,slope=function()return 0 end}
   end
   local status,point,normal=World.ray(query_terrain,hub,World.wheel_radius+impact_stage.tuning.wheel_probe_extra)
   local basis=status=="hit" and M.basis(normal,forward)
   if basis then
    samples[i]={contact={status="hit",point=point,normal=basis.normal,forward=basis.forward,surface_velocity={0,0,0}},
     separation=M.dot(M.sub(hub,point),basis.normal)-World.wheel_radius,
     wheel_center=M.copy(hub),wheel_radius=World.wheel_radius,verified_plane=false,balance_normal_available=false}
   else samples[i]={contact={status=status=="clear" and "clear" or "unavailable"}}end
  end
  return samples
 end
 local first_samples=impact_contacts(impact_body)
 check(first_samples[1].contact.status=="hit" and first_samples[2].contact.status=="hit"
  and math.abs(first_samples[1].separation+.004726520300056158)<1e-6
  and math.abs(first_samples[2].separation-.45448318504373963)<1e-6,"recorded one-wheel touchdown geometry")
 local recorded_body,recorded_wheels=M.copy(impact_body),M.copy(impact_wheels)
 local first_impulse,total_impulse,final_closing=0,0,0
 -- The heightfield has no vertical-face response. Preserve its honest query
 -- failure once the rear hub enters the raised ledge; this is not a climb test.
 local query_refused=false
 for step=1,8 do
  local samples=impact_contacts(impact_body)
  local closing=-M.dot(M.point_velocity(impact_body,World.hubs(impact_body)[1]),{0,1,0})
  check(samples[1].contact.status=="hit" and samples[1].separation>=-.10,"observed front impact stays bounded at step"..step)
  local out,candidate=impact_stage:preview(Forces.native_seconds,impact_body,impact_wheels,samples,{pedal=0,steer=0,brake=0})
  local trace=string.format("step=%d gap=%s closing=%.6f recovery=%s impulse=%s rear=%s issue=%s",step,
   tostring(samples[1].separation),closing,tostring(out.landing_recovery_mask),
   tostring(out.normal_impulse and out.normal_impulse[1]),samples[2].contact.status,tostring(out.issue))
  print("ledge touchdown "..trace)
  if step==8 then
   check(samples[2].contact.status=="unavailable" and not out.valid and out.issue=="unavailable_contact",
    "unmodelled ledge face must remain an honest query refusal: "..trace)
   query_refused=true
   break
  end
  check(out.valid,"first seven observed impact steps must absorb: "..trace)
  check(out.normal_impulse[1]>=0 and M.length(out.force)<=6000 and M.length(out.torque)<=2000,"observed impact remains unilateral and capped: "..trace)
  if step==1 then
   first_impulse=out.normal_impulse[1]
   check(out.grounded and first_impulse>0,"recorded touchdown receives real support")
   check(out.landing_recovery_mask==1,"rear approach ray must not arm impact recovery")
  end
  total_impulse+=out.normal_impulse[1]
  impact_stage:_adopt(candidate)
  impact_body=World.integrate(impact_body,out,Forces.tuning().gravity,Forces.native_seconds);impact_wheels=out.wheels
  final_closing=-M.dot(M.point_velocity(impact_body,World.hubs(impact_body)[1]),{0,1,0})
 end
 check(query_refused and first_impulse>0 and total_impulse>=first_impulse and final_closing<1,"bounded front recovery precedes the separate ledge query refusal")
 -- Component fixture: each wheel retains its explicitly observed stationary
 -- plane. This tests complete contact-law recovery, not a full ledge climb or
 -- the native world's collision geometry. No unavailable result is replaced.
 local support_planes={.4592097053437958,0}
 impact_stage=Stage.new();impact_body=M.copy(recorded_body);impact_wheels=M.copy(recorded_wheels)
 local opening_recovery,released_recovery=false,false
 for step=1,32 do
  local samples=impact_contacts(impact_body,support_planes)
  check(samples[1].contact.status~="unavailable" and samples[2].contact.status~="unavailable","stationary planes provide complete current observations")
  local closing=-M.dot(M.point_velocity(impact_body,World.hubs(impact_body)[1]),{0,1,0})
  check(samples[1].contact.status=="clear" or samples[1].separation>=-.10,"plane fixture stays inside original gross penetration")
  local out,candidate=impact_stage:preview(Forces.native_seconds,impact_body,impact_wheels,samples,{pedal=0,steer=0,brake=0})
  local trace=string.format("step=%d gap=%s closing=%.6f recovery=%s impulse=%s grounded=%s issue=%s",step,
   tostring(samples[1].separation),closing,tostring(out.landing_recovery_mask),
   tostring(out.normal_impulse and out.normal_impulse[1]),tostring(out.grounded),tostring(out.issue))
  if step<=8 or not out.valid then print("plane touchdown "..trace)end
  check(out.valid,"fully observed impact recovery must produce a bounded packet: "..trace)
  check(out.normal_impulse[1]>=0 and M.length(out.force)<=6000 and M.length(out.torque)<=2000,"plane response remains unilateral and capped: "..trace)
  if step==2 and closing>.4 then check(bit32.band(out.compliant_normal_mask,1)~=0,"fast impact remains compliant")end
  if samples[1].contact.status=="hit" and samples[1].separation<-.015 then
   check(bit32.band(out.landing_recovery_mask,1)~=0,"deep impact keeps its admitted envelope: "..trace)
   if closing<0 then opening_recovery=true end
  end
  if not Forces.eligible_support(impact_body,samples[1],.005,.10)
   and not Forces.eligible_support(impact_body,samples[2],.005,.10) then
   check(not out.grounded,"recovery history must not invent loaded support: "..trace)
  end
  local recovered=step>1 and out.landing_recovery_mask==0 and
   (samples[1].contact.status=="clear" or samples[1].separation>=-.015 and closing<=.4)
  impact_stage:_adopt(candidate)
  impact_body=World.integrate(impact_body,out,Forces.tuning().gravity,Forces.native_seconds);impact_wheels=out.wheels
  if recovered then
   released_recovery=true
   print("plane touchdown recovered "..trace)
   break
  end
 end
 check(opening_recovery and released_recovery,"observed stationary planes recover and release the admitted impact envelope")
 local too_deep=M.copy(impact_body);too_deep.center_of_mass[2]-=.2
 local refused=Stage.new():preview(Forces.native_seconds,too_deep,impact_wheels,
  impact_contacts(too_deep,support_planes),{pedal=0,steer=0,brake=0})
 check(not refused.valid,"gross penetration still refuses instead of being swallowed")
 -- R12's right-turn sample has long-ray hits but neither wheel eligible for
 -- support. Ground steering is not an authored air-rotation request in Stage.
 local curb_body,curb_wheels=World.place(terrain,{speed=0})
 curb_body.orientation={.1326754093170166,.5308188199996948,-.4389405846595764,.7127130627632141}
 curb_body.linear_velocity={.7513578534126282,-.12699398398399353,-.42990657687187195}
 curb_body.angular_velocity={-1.3182944059371948,-.4027436673641205,-.7296744585037231}
 curb_wheels[1].angular_speed=2.4387068851439575;curb_wheels[2].angular_speed=14.976072191547267
 local gaps={.022167586578274445,.6324604365056077}
 local curb_samples={};local curb_forward=M.turn(M.normalized(curb_body.orientation),{0,0,1})
 for i,hub in ipairs(World.hubs(curb_body))do
  local point={hub[1],hub[2]-World.wheel_radius-gaps[i],hub[3]}
  local basis=M.basis({0,1,0},curb_forward)
  curb_samples[i]={contact={status="hit",point=point,normal=basis.normal,forward=basis.forward,surface_velocity={0,0,0}},
   separation=gaps[i],wheel_center=M.copy(hub),wheel_radius=World.wheel_radius,verified_plane=false,balance_normal_available=false}
 end
 local curb_stage=Stage.new()
 local curb=curb_stage:preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,{pedal=0,steer=.8000122074037904,brake=0})
 check(curb.valid,"recorded unsupported right-turn sample produces a bounded packet: "..tostring(curb.issue))
 check(not curb.grounded and curb.balance_support_mask==0 and curb.normal_load[1]==0 and curb.normal_load[2]==0,
  "long query hits never invent support")
 check(curb.neutral_air_damping_active and M.length(curb.air_damping_torque)>0 and M.length(curb.air_damping_torque)<=160,
  "unsupported ground steering retains bounded passive angular damping")
 check(M.dot(curb.air_damping_torque,curb_body.angular_velocity)<0,"unsupported damping removes angular energy")
 check(M.length(curb.force)<=6000 and M.length(curb.torque)<=2000,"unsupported correction retains packet caps")
 local air_controls=Forces.controls({steer=.8,air_yaw=.8,rotation_reserved=true,
  contact_compliance_available=true,landing_contact_compliance_selected=true})
 local reserved=Forces.new():preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,air_controls)
 check(reserved.valid and not reserved.neutral_air_damping_active,"explicit air rotation still suppresses passive damping")
 -- Raw/operator intent is broader than a response that owns rotation. Preserve
 -- the established damping while a held stick briefly loses wheel support.
 local raw_only=Stage.new():preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,
  {pedal=0,steer=.8000122074037904,brake=0,rotation_reserved=true})
 check(raw_only.valid and raw_only.neutral_air_damping_active,
  "raw rotation intent alone cannot disable the stage's passive landing damping")
 for _,name in ipairs({"force","torque","linear_impulse","angular_impulse","air_control_torque","air_damping_torque"}) do
  check(M.length(M.sub(raw_only[name],curb[name]))==0,"broad raw intent retains the exact ordinary "..name)
 end
 -- The contact owner's reservation must survive the adapter too. The recorded
 -- spinning body makes an accidentally added passive torque observable.
 local owned=Stage.new():preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,
  {pedal=0,steer=.8000122074037904,brake=0,contact_rotation_reserved=true,air_yaw=.8})
 check(owned.valid,"the actual stage produces a bounded response for the contact owner")
 check(not owned.neutral_air_damping_active and M.length(owned.air_damping_torque)==0,
  "a reserved response receives no second passive angular torque through Stage")
 check(not owned.grounded and owned.balance_support_mask==0 and owned.normal_load[1]==0 and owned.normal_load[2]==0,
  "rotation ownership creates no wheel support or normal load")
 check(M.length(owned.air_control_torque)==0,"reservation does not enable the operator air-yaw channel suppressed by Stage")
 check(M.length(owned.force)<=6000 and M.length(owned.torque)<=2000,"reserved output retains the authored packet caps")
 local unreserved=Stage.new():preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,
  {pedal=0,steer=.8000122074037904,brake=0,contact_rotation_reserved=false})
 check(unreserved.valid and unreserved.neutral_air_damping_active==curb.neutral_air_damping_active
  and unreserved.air_rotation_reserved==curb.air_rotation_reserved,
  "an explicit false reservation keeps the omitted-value damping policy")
 for _,name in ipairs({"force","torque","linear_impulse","angular_impulse","air_control_torque","air_damping_torque"}) do
  check(M.length(M.sub(unreserved[name],curb[name]))==0,"false and omitted reservation keep the exact "..name)
 end
 local guarded=Stage.new()
 local seed,seed_token=guarded:preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,
  {pedal=0,steer=.8,brake=0,contact_rotation_reserved=false})
 check(seed.valid,"the malformed-reservation check starts from accepted force history")
 guarded:_adopt(seed_token)
 local next_controls={pedal=0,steer=-.8,brake=0,contact_rotation_reserved=false}
 local expected=guarded:preview(Forces.native_seconds,curb_body,seed.wheels,curb_samples,next_controls)
 check(expected.valid,"the next accepted-history projection is available before malformed inputs")
 for _,value in ipairs({0,1,"true",{}}) do
  local refused,refused_token=guarded:preview(Forces.native_seconds,curb_body,seed.wheels,curb_samples,
   {pedal=0,steer=.8,brake=0,contact_rotation_reserved=value})
  check(not refused.valid and refused.issue=="invalid_contact_rotation_reservation",
   "only a boolean can reserve the internal rotation response")
  check(not pcall(guarded._adopt,guarded,refused_token),"a malformed reservation has no adoptable force history")
 end
 local after=guarded:preview(Forces.native_seconds,curb_body,seed.wheels,curb_samples,next_controls)
 check(after.valid and after.front_steer_angle==expected.front_steer_angle,
  "malformed reservations cannot advance the accepted joint history")
 for _,name in ipairs({"force","torque","linear_impulse","angular_impulse","air_control_torque","air_damping_torque"}) do
  check(M.length(M.sub(after[name],expected[name]))==0,"malformed inputs leave the next exact "..name.." unchanged")
 end
 -- The default raw-kernel backend must carry this metadata without interpreting it.
 local function same_result(a,b)
  if type(a)~=type(b) then return false end
  if type(a)~="table" then return a==b end
  for key,value in pairs(a) do if not same_result(value,b[key]) then return false end end
  for key in pairs(b) do if a[key]==nil then return false end end
  return true
 end
 for _,broad in ipairs({false,true}) do
  local direct_controls=Forces.controls({steer=.8,rotation_reserved=broad,
   contact_compliance_available=true,landing_contact_compliance_selected=true})
  local reference=Forces.new()
  local expected_direct,reference_token=reference:preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,direct_controls)
  check(expected_direct.valid,"the existing direct-kernel backend accepts its ordinary controls")
  reference:_adopt(reference_token)
  local direct_next=Forces.controls({steer=-.8,rotation_reserved=broad,
   contact_compliance_available=true,landing_contact_compliance_selected=true})
  local expected_next=reference:preview(Forces.native_seconds,curb_body,expected_direct.wheels,curb_samples,direct_next)
  for _,marker in ipairs({false,true}) do
   local controls=table.clone(direct_controls);controls.contact_rotation_reserved=marker
   local kernel=Forces.new()
   local actual,actual_token=kernel:preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,controls)
   check(actual.valid and same_result(actual,expected_direct),"contact metadata leaves the entire direct-kernel result exact")
   kernel:_adopt(actual_token)
   local after_direct=kernel:preview(Forces.native_seconds,curb_body,actual.wheels,curb_samples,direct_next)
   check(after_direct.valid and same_result(after_direct,expected_next),"contact metadata cannot change accepted direct-kernel history")
  end
 end
 local malformed_direct=Forces.controls({contact_rotation_reserved=0})
 check(not Forces.new():preview(Forces.native_seconds,curb_body,curb_wheels,curb_samples,malformed_direct).valid,
  "the direct-kernel schema still refuses a nonboolean contact marker")
 -- The already-slewed physical joint must not snap to raw steer when its
 -- measured support disappears. These constructed clear rows model a short
 -- support gap; they never grant ground or qualify a native road collision.
 local transition_stage=Stage.new()
 local transition_body,transition_wheels=World.place(terrain,{speed=2})
 local previous_angle=0
 local step_limit=5*Forces.tuning().steer_limit*Forces.native_seconds+1e-8
 local function joint_step(steer,supported,discard_once)
  local samples=supported and World.contacts(terrain,transition_body,Forces.tuning().gravity)
   or {{contact={status="clear"}},{contact={status="clear"}}}
  local controls={pedal=0,steer=steer,brake=0}
  local out,candidate=transition_stage:preview(Forces.native_seconds,transition_body,transition_wheels,samples,controls)
  check(out.valid,"support-transition packet stays bounded: "..tostring(out.issue))
  if discard_once then
   local second,accepted=transition_stage:preview(Forces.native_seconds,transition_body,transition_wheels,samples,controls)
   check(second.valid and math.abs(second.front_steer_angle-out.front_steer_angle)<1e-12,
    "discarded preview cannot advance joint history")
   out,candidate=second,accepted
  end
  check(math.abs(out.front_steer_angle-previous_angle)<=step_limit,
   "joint change remains bounded from the previous accepted step across support transitions")
  check(M.length(out.force)<=6000 and M.length(out.torque)<=2000 and out.contact_scale==1,
   "joint continuity preserves physical packet caps without clipping")
  if not supported then
   check(not out.grounded and out.balance_support_mask==0,"slewed airborne joint never invents support or balance")
  end
  transition_stage:_adopt(candidate)
  previous_angle=out.front_steer_angle
  transition_body=World.integrate(transition_body,out,Forces.tuning().gravity,Forces.native_seconds)
  transition_wheels=out.wheels
  return out
 end
 for _=1,12 do joint_step(0,true,false)end
 for _=1,3 do joint_step(.8,true,false)end
 check(previous_angle<0,"fixture first accepts a nonzero grounded joint angle")
 local lost=joint_step(-.8,false,true)
 check(lost.requested_front_steer_angle>0 and lost.front_steer_angle<0 and
  math.abs(lost.front_steer_angle-lost.requested_front_steer_angle)>1e-4,
  "first lost-support reversal retains the previous joint instead of jumping to the raw target")
 for _=1,2 do joint_step(-.8,false,false)end
 local returned=joint_step(.8,true,true)
 check(returned.grounded and returned.balance_support_mask~=0,
  "current measured contact independently restores eligible support")
 for _=1,7 do joint_step(.8,true,false)end
 -- Only the local wheel-joint scalar is slewed. The independent explicit air
 -- yaw/manual torque channels retain their original requested magnitudes.
 -- The bike is rising at a hop's 4.5 m/s, so the ground the rider looks for is the take-off height 0.92 s away
 -- and the air turn is not yet being stopped for the landing.
 local function rising(orientation)
  local b=Forces.proposed_body() b.linear_velocity={0,4.5,0} if orientation then b.orientation=orientation end return b
 end
 local no_support={{contact={status="clear"}},{contact={status="clear"}}}
 local level=World.terrain.flat()
 -- A kernel that has just popped a hop on level ground: only a flight a hop began, or one off a face pitched up,
 -- is the rider's to turn (forces.lua AIR_TURN_POP, air_turn_face).
 local function popped()
  local kernel=Forces.new()
  local body,wheels=World.place(level,{speed=0})
  for k=1,3 do
   local out,candidate=kernel:preview(Forces.native_seconds,body,wheels,World.contacts(level,body,Forces.tuning().gravity),
    Forces.controls(k==3 and {hop_event_id=1,hop_strength=1} or {}))
   check(out.valid and out.hop_applied==(k==3),"the hop pops on its third step on the ground: "..tostring(out.issue))
   kernel:_adopt(candidate)
  end
  return kernel
 end
 local function second_air_step(body,controls,unpopped)
  local kernel=unpopped and Forces.new() or popped()
  local seed,seed_candidate=kernel:preview(Forces.native_seconds,body,Forces.proposed_wheels(),no_support,Forces.controls())
  check(seed.valid,"constructed air-joint history seed")
  kernel:_adopt(seed_candidate)
  return kernel:preview(Forces.native_seconds,body,Forces.proposed_wheels(),no_support,Forces.controls(controls))
 end
 local air_joint=second_air_step(rising(),{steer=1,air_yaw=1,manual=.25,rotation_reserved=true,
   contact_compliance_available=true,landing_contact_compliance_selected=true})
 -- In a flight that is not the rider's (no hop popped it) the bars still slew to the stick.
 local unpopped_joint=second_air_step(rising(),{steer=1,air_yaw=1,manual=.25,rotation_reserved=true,
   contact_compliance_available=true,landing_contact_compliance_selected=true},true)
 check(unpopped_joint.valid and math.abs(unpopped_joint.front_steer_angle)<=step_limit and
  math.abs(unpopped_joint.front_steer_angle-unpopped_joint.requested_front_steer_angle)>1e-4,
  "existing joint slew continues with explicit air intent")
 -- In the rider's own flight the stick is the air turn's and the bars come back straight for the landing
 -- (forces.lua requested_front_steer_angle).
 check(air_joint.valid and air_joint.requested_front_steer_angle==0 and math.abs(air_joint.front_steer_angle)<1e-12,
  string.format("in a hop's flight the stick turns the bike, not the bars: %.4f asked, %.4f",
   air_joint.requested_front_steer_angle,air_joint.front_steer_angle))
 -- Full stick asks air_turn_rate about the bike's up for as long as the stick is held. Two steps into
 -- the flight the turn's authority has built to 98 percent of air_turn_torque, and all of it is asked for. The pad's
 -- raw rotation (rotation_reserved) does not stop the turn; it still keeps the passive damping off.
 local tuning=Forces.tuning()
 local most=tuning.air_turn_torque*math.clamp((Forces.native_seconds+Forces.native_seconds)/tuning.air_turn_ramp,0,1)
 check(math.abs(air_joint.air_control_torque[1]+40)<1e-8 and math.abs(air_joint.air_control_torque[2]+most)<1e-6 and
  math.abs(air_joint.air_control_torque[3])<1e-8 and air_joint.air_turn_active and not air_joint.neutral_air_damping_active,
  string.format("joint continuity neither filters the air turn or manual torque nor adds upright assistance: %.3f %.3f %.3f",
   air_joint.air_control_torque[1],air_joint.air_control_torque[2],air_joint.air_control_torque[3]))
 check(not air_joint.grounded and air_joint.balance_support_mask==0 and M.length(air_joint.torque)<=2000,
  "explicit airborne channels preserve support and torque contracts")
 -- Pitched 75 degrees nose up, as at the top of a quarter pipe, the turn goes about the bike's up, the wall's
 -- normal, and none of it about the bike's long axis, which is near world up there and would roll the bike over.
 local up_the_wall={-math.sin(math.rad(75)/2),0,0,math.cos(math.rad(75)/2)}
 local q=M.normalized(up_the_wall)
 local body_up,body_forward=M.turn(q,{0,1,0}),M.turn(q,{0,0,1})
 -- The kernel a step on that wall, both tyres on it, and the bike going up it at a hop's 4.5 m/s: what a flight
 -- off it began from (forces.lua steep_face).
 local function off_a_face(normal,orientation,velocity)
  local kernel=Forces.new()
  local body=Forces.proposed_body() body.orientation=orientation body.linear_velocity=velocity
  local forward=M.turn(M.normalized(orientation),{0,0,1})
  local samples={}
  for i,hub in ipairs(World.hubs(body)) do
   local point=M.sub(hub,M.mul(normal,World.wheel_radius))
   local basis=M.basis(normal,forward)
   samples[i]={contact={status="hit",point=point,normal=basis.normal,forward=basis.forward,surface_velocity={0,0,0}},
    separation=0,wheel_center=M.copy(hub),wheel_radius=World.wheel_radius,verified_plane=false,balance_normal_available=false}
  end
  local on,candidate=kernel:preview(Forces.native_seconds,body,Forces.proposed_wheels(),samples,Forces.controls())
  check(on.valid and on.balance_support_mask==3,"the bike stands on the face: "..tostring(on.issue).." "..tostring(on.balance_support_mask))
  kernel:_adopt(candidate)
  return kernel:preview(Forces.native_seconds,body,Forces.proposed_wheels(),no_support,Forces.controls({air_yaw=1}))
 end
 -- That flight is the rider's without a hop: it left the face going up it past air_turn_face.
 local walled=off_a_face(body_up,up_the_wall,M.mul(body_forward,4.5))
 check(walled.valid and walled.air_turn_active,"off the face the stick turns the bike")
 -- Pitched as far on flat ground, in a manual rolled off a ledge, the flight is not off a face and does not turn:
 -- on the bike's own pitch it armed, and a manual off a 0.5 m ledge at 4 m/s landed 43 degrees off its line.
 local manual={-math.sin(math.rad(35)/2),0,0,math.cos(math.rad(35)/2)}
 local level_forward=M.turn(M.normalized(manual),{0,0,1})
 local rolled=off_a_face({0,1,0},manual,{0,0,4})
 check(level_forward[2]>.55 and rolled.valid and not rolled.air_turn_active and rolled.air_turn_couple==0,
  string.format("a manual rolled off flat ground pitched %.0f degrees is not off a face: %.0f N*m",math.deg(math.asin(level_forward[2])),rolled.air_turn_couple))
 -- The first step off it, the cap has built for one step of air_turn_ramp.
 local first=tuning.air_turn_torque*math.clamp(Forces.native_seconds/tuning.air_turn_ramp,0,1)
 check(walled.valid and body_forward[2]>.96 and math.abs(M.dot(walled.air_control_torque,body_forward))<1e-6
  and math.abs(M.dot(walled.air_control_torque,body_up)+first)<1e-6,
  string.format("up a quarter pipe the air turn goes about the bike's own up: %.3f along it, %.3f along the bike",
   M.dot(walled.air_control_torque,body_up),M.dot(walled.air_control_torque,body_forward)))
 -- While an accepted trick has the rotation there is no air turn, and passive damping stays off as it was.
 local trick=second_air_step(rising(),{air_yaw=1,rotation_reserved=true,trick_rotation=true})
 check(trick.valid and not trick.air_turn_active and trick.air_turn_couple==0 and M.length(trick.air_control_torque)<1e-9
  and not trick.neutral_air_damping_active,"a trick's rotation keeps the air turn out")
 -- With no stick and no turn yet this flight there is no turn either.
 local still=second_air_step(rising(),{})
 check(still.valid and not still.air_turn_active and still.air_turn_couple==0,"a stick in the middle asks no air turn")
 -- Turning with the bike pitching too, the passive damping still takes the pitch out, and leaves the yaw to the turn.
 local spinning=rising() spinning.angular_velocity={.5,-3,0}
 local damped=second_air_step(spinning,{air_yaw=1,contact_compliance_available=true,landing_contact_compliance_selected=true})
 check(damped.valid and damped.air_turn_active and damped.neutral_air_damping_active and damped.air_damping_torque[1]<0
  and math.abs(damped.air_damping_torque[2])<1e-9,
  string.format("while turning, the damping keeps to pitch and roll: %.3f %.3f %.3f",
   damped.air_damping_torque[1],damped.air_damping_torque[2],damped.air_damping_torque[3]))
 -- Level and no hop, off a kerb or a bump, the flight is not the rider's and the stick asks no turn.
 local bumped=second_air_step(rising(),{air_yaw=1},true)
 check(bumped.valid and not bumped.air_turn_active and bumped.air_turn_couple==0,"a flight no hop began does not turn")
 -- Half stick used to choose straight ahead. It now produces a partial turn in either direction.
 local dead=second_air_step(rising(),{air_yaw=tuning.air_turn_deadband})
 check(dead.valid and not dead.air_turn_active and dead.air_turn_couple==0,"a quarter of the stick asks no air turn")
 local half=second_air_step(rising(),{air_yaw=.5})
 local other=second_air_step(rising(),{air_yaw=-.5})
 check(half.valid and half.air_turn_active and half.air_turn_couple<0 and half.air_turn_couple>-most
  and other.valid and other.air_turn_active and math.abs(half.air_turn_couple+other.air_turn_couple)<1e-6,
  string.format("half stick gives a partial couple in each direction: %.3f %.3f",half.air_turn_couple,other.air_turn_couple))
 -- One kernel through a flight: air(controls, body) steps it in the air, ground(n) puts it on level ground n steps.
 local function flight()
  local kernel=popped()
  local wheels=Forces.proposed_wheels()
  local f={kernel=kernel}
  local function adopt(out,candidate) check(out.valid,"a flight step: "..tostring(out.issue)) kernel:_adopt(candidate) return out end
  function f.air(controls,body) return adopt(kernel:preview(Forces.native_seconds,body or rising(),wheels,no_support,Forces.controls(controls))) end
  function f.ground(count)
   local body=World.place(level,{speed=0})
   for _=1,count do adopt(kernel:preview(Forces.native_seconds,body,wheels,World.contacts(level,body,Forces.tuning().gravity),Forces.controls({air_yaw=1}))) end
  end
  return f
 end
 local turning=rising() turning.angular_velocity={0,-5,0}
 -- A wheel touching for a step or two, the top of a kerb or a ramp's lip, is the same flight (AIR_TURN_TOUCH): the
 -- turn carries on on its whole cap, and let go after it the rider still stops the turn on a line. Each touch counts
 -- on its own, so two in a flight are two touches. A third step is a landing, and a flight within AIR_TURN_POP of
 -- it is a new one the turn still has, its cap building again (one step of air_turn_ramp); let go there too the
 -- rider stops the turn. Longer on the ground, the next flight is a new one no hop began.
 local full=tuning.air_turn_torque
 local first=tuning.air_turn_torque*math.clamp(Forces.native_seconds/tuning.air_turn_ramp,0,1)
 for _,row in ipairs({{2},{2,2},{3},{20}}) do
  local f=flight()
  for _=1,3 do f.air({air_yaw=1}) end
  for k,count in ipairs(row) do if k>1 then f.air({air_yaw=1}) end f.ground(count) end
  local again=f.air({air_yaw=1})
  local let_go=f.air({},turning)
  local how=table.concat(row," and ")
  if row[1]==2 then
   check(again.air_turn_active and math.abs(again.air_turn_couple+full)<1e-6 and let_go.air_turn_active and let_go.air_turn_couple>0,
    string.format("after touches of %s steps the turn goes on (%.0f N*m) and let go it is stopped (%.0f N*m)",
     how,again.air_turn_couple,let_go.air_turn_couple))
  elseif row[1]==3 then
   check(again.air_turn_active and math.abs(again.air_turn_couple+first)<1e-6 and let_go.air_turn_active and let_go.air_turn_couple>0,
    string.format("off again just after %s steps down, the turn has the bike (%.0f N*m) and let go it is stopped (%.0f N*m)",
     how,again.air_turn_couple,let_go.air_turn_couple))
  else
   check(not again.air_turn_active and again.air_turn_couple==0 and not let_go.air_turn_active and let_go.air_turn_couple==0,
    string.format("after %s steps on the ground the next flight is a new one, no hop began it: %.0f N*m",how,again.air_turn_couple))
  end
 end
 -- A crash has the bike (Ride's force control crash): the rider lets go of the turn and does not stop it, and the
 -- stick does not turn the bike again in that flight.
 do
  local f=flight()
  local pushed=f.air({air_yaw=1})
  local crashed=f.air({crash=true},turning)
  local after=f.air({air_yaw=1},turning)
  check(pushed.air_turn_active and pushed.air_turn_couple<0 and not crashed.air_turn_active and crashed.air_turn_couple==0
   and not after.air_turn_active and after.air_turn_couple==0,
   string.format("in a crash the air turn lets go: %.0f then %.0f then %.0f N*m",pushed.air_turn_couple,crashed.air_turn_couple,after.air_turn_couple))
  local kernel=Forces.new()
  check(not kernel:preview(Forces.native_seconds,rising(),Forces.proposed_wheels(),no_support,Forces.controls({crash=1})).valid,
   "the kernel refuses a crash that is not true or false")
  local guarded=Stage.new()
  local body,wheels=World.place(level,{speed=2})
  local refused=guarded:preview(Forces.native_seconds,body,wheels,World.contacts(level,body,Forces.tuning().gravity),{pedal=0,steer=0,brake=0,crash=1})
  check(not refused.valid and refused.issue=="invalid_crash","ForceStage refuses one too: "..tostring(refused.issue))
  local passed=guarded:preview(Forces.native_seconds,body,wheels,World.contacts(level,body,Forces.tuning().gravity),{pedal=0,steer=0,brake=0,crash=true})
  check(passed.valid,"and passes a crash on: "..tostring(passed.issue))
 end
 -- Pegs carrying the bike on a rail have it as well (air_turn_released, which ForceStage sets from Ride's measured
 -- peg contact): the wheels are clear there, so the flight goes on, but the rider neither turns the bike nor stops
 -- its turn on a line while it grinds, and off the rail the stick does not turn it again in that flight. The
 -- contact marker alone stays metadata to the kernel: with it and no release, the turn let go is still stopped.
 do
  local f=flight()
  local pushed=f.air({air_yaw=1})
  local grinding=f.air({air_turn_released=true,contact_rotation_reserved=true,rotation_reserved=true},turning)
  local after=f.air({air_yaw=1},turning)
  check(pushed.air_turn_active and pushed.air_turn_couple<0 and not grinding.air_turn_active and grinding.air_turn_couple==0
   and M.length(grinding.air_control_torque)<1e-9 and not after.air_turn_active and after.air_turn_couple==0,
   string.format("on the pegs the air turn lets go: %.0f then %.0f then %.0f N*m",pushed.air_turn_couple,grinding.air_turn_couple,after.air_turn_couple))
  local g=flight()
  g.air({air_yaw=1})
  local marked=g.air({contact_rotation_reserved=true},turning)
  check(marked.air_turn_active and marked.air_turn_couple>0,
   string.format("the contact marker alone does not reach the kernel's turn: %.0f N*m",marked.air_turn_couple))
  check(not Forces.new():preview(Forces.native_seconds,rising(),Forces.proposed_wheels(),no_support,Forces.controls({air_turn_released=1})).valid,
   "the kernel refuses a release that is not true or false")
  -- Through ForceStage, as Ride sends it: a hop popped on level ground, the stick turning the bike in its flight,
  -- then the pegs' contact reservation with the wheels clear and the stick taken away, as Ride sends a grind.
  local stage=Stage.new()
  local body,wheels=World.place(level,{speed=0})
  for k=1,3 do
   local out,token=stage:preview(Forces.native_seconds,body,wheels,World.contacts(level,body,Forces.tuning().gravity),
    k==3 and {pedal=0,steer=0,brake=0,hop_event_id=1,hop_strength=1} or {pedal=0,steer=0,brake=0})
   check(out.valid and out.hop_applied==(k==3),"ForceStage pops the hop on its third step: "..tostring(out.issue))
   stage:_adopt(token)
  end
  local function staged(controls,b)
   local out,token=stage:preview(Forces.native_seconds,b or rising(),Forces.proposed_wheels(),no_support,controls)
   check(out.valid,"a ForceStage flight step: "..tostring(out.issue)) stage:_adopt(token) return out
  end
  local turned=staged({pedal=0,steer=1,brake=0,air_yaw=1})
  local carried=staged({pedal=0,steer=0,brake=0,air_yaw=0,contact_rotation_reserved=true},turning)
  local off=staged({pedal=0,steer=1,brake=0,air_yaw=1},turning)
  check(turned.air_turn_active and turned.air_turn_couple<0,string.format("through ForceStage the stick turns the hop: %.0f N*m",turned.air_turn_couple))
  check(not carried.air_turn_active and carried.air_turn_couple==0 and M.length(carried.air_control_torque)<1e-9
   and not carried.neutral_air_damping_active and carried.balance_support_mask==0,
   string.format("while pegs carry the bike ForceStage sends no air turn: %.0f N*m",carried.air_turn_couple))
  check(not off.air_turn_active and off.air_turn_couple==0,string.format("and off the rail the turn stays let go: %.0f N*m",off.air_turn_couple))
  -- Without the reservation the same let-go flight is stopped on a line, so it is the pegs that release it.
  local free=Stage.new()
  for k=1,3 do
   local out,token=free:preview(Forces.native_seconds,body,wheels,World.contacts(level,body,Forces.tuning().gravity),
    k==3 and {pedal=0,steer=0,brake=0,hop_event_id=1,hop_strength=1} or {pedal=0,steer=0,brake=0})
   check(out.valid,"the comparison flight pops: "..tostring(out.issue)) free:_adopt(token)
  end
  local out,token=free:preview(Forces.native_seconds,rising(),Forces.proposed_wheels(),no_support,{pedal=0,steer=1,brake=0,air_yaw=1})
  check(out.valid and out.air_turn_active,"the comparison flight turns") free:_adopt(token)
  local stopped=free:preview(Forces.native_seconds,turning,Forces.proposed_wheels(),no_support,{pedal=0,steer=0,brake=0,air_yaw=0})
  check(stopped.valid and stopped.air_turn_active and stopped.air_turn_couple>0,
   string.format("let go with no pegs under it, the turn is stopped: %.0f N*m",stopped.air_turn_couple))
 end
 -- A hitch mid-turn, a missed command (invalidate_continuity), keeps what began the flight and that the turn has the
 -- bike, so let go after it the rider still stops the turn. Dropped, the next step was a new flight no hop began.
 do
  local f=flight()
  for _=1,3 do f.air({air_yaw=1}) end
  f.kernel:invalidate_continuity()
  local let_go=f.air({},turning)
  check(let_go.air_turn_active and let_go.air_turn_couple>0,
   string.format("after a hitch mid-turn, let go the turn is still stopped: %.0f N*m",let_go.air_turn_couple))
 end
 -- Short of touchdown the rider stops the turn on the cap that has built (air_turn_ramp), not on the whole of it.
 -- The first step of a flight 0.2 s long, the bike turning for a line a radian ahead as fast as the whole cap could
 -- still stop by touchdown, less half what the cap has yet to build: on the whole cap the turn would go on, and on
 -- what has built it must already slow. Brake is the kernel's AIR_TURN_MARGIN of the cap.
 do
  local kernel=popped()
  local body=Forces.proposed_body()
  local up={0,1,0}
  local brake=.9*tuning.air_turn_torque/M.dot(up,M.tensor(body,up,false))
  local rise=.9
  local landing=2*rise/-tuning.gravity[2]
  local left=tuning.air_turn_ramp-Forces.native_seconds
  local spin=brake*(landing-left*left/(4*tuning.air_turn_ramp))
  local away=math.pi-1
  body.linear_velocity={2*math.sin(away),rise,2*math.cos(away)} body.angular_velocity={0,-spin,0}
  local out=kernel:preview(Forces.native_seconds,body,Forces.proposed_wheels(),no_support,Forces.controls({air_yaw=1}))
  check(spin<tuning.air_turn_rate and out.valid and out.air_turn_active and out.air_turn_couple>0,
   string.format("turning %.2f rad/s %.2f s from touchdown on a cap still building, the turn slows: %.0f N*m",spin,landing,out.air_turn_couple))
 end
 -- On a line and all but stopped, let go, the rider brakes no more than stops the turn in a step. A ten thousandth
 -- of a radian short of straight, turning 0.1 rad/s on to it: on the whole brake the couple went to the cap
 -- against the turn, and the turn went back and forth across the line, the couple swinging from one cap to the
 -- other on alternate steps.
 do
  local kernel=popped()
  local function step(body,controls)
   local out,candidate=kernel:preview(Forces.native_seconds,body,Forces.proposed_wheels(),no_support,Forces.controls(controls))
   check(out.valid,"a flight step: "..tostring(out.issue)) kernel:_adopt(candidate) return out
  end
  step(rising(),{air_yaw=1})
  local short=-1e-4
  local body=rising({0,math.sin(short/2),0,math.cos(short/2)}) body.angular_velocity={0,.1,0}
  local out=step(body,{})
  check(out.air_turn_active and out.air_turn_couple<0 and out.air_turn_couple>-.4*tuning.air_turn_torque,
   string.format("on the line turning 0.1 rad/s, let go, the turn is stopped on %.0f N*m",out.air_turn_couple))
 end

 -- A held action can be measured in the air while this command's real front contact still qualifies.
 -- These captured external forecasts are from the rejected B881 route; CC/B9 history below is made by real previews,
 -- with a documented proposed-wheel spin seed. This is a branch regression, not exact trajectory or native evidence.
 local intent_h=Forces.native_seconds
 local intent_frames={
 [127]={
  body={
   mass=106,
   inertia_body={26,32,10},
   orientation={0.337176371452,0,0,0.941441498201},
   center_of_mass={0,1.20341930795,0.339284024378},
   linear_velocity={0,-0.250819931546,1.04589836513},
   angular_velocity={-0.411809730293,0,0},
  },
  samples={{
    contact={
     status="hit",
     point={0,0.118081023833,0.333405850184},
     normal={0,0.997698608455,0.0678047689122},
     surface_velocity={0,0,0},
    },
    separation=0.00204884678859,
    wheel_center={0,0.383822245222,0.333405850184},
    wheel_radius=0.2630808,
    verified_plane=false,
    balance_normal_available=false,
   },{
    contact={
     status="hit",
     point={0,1.11022302463e-16,-0.386356624211},
     normal={0,1,0},
     surface_velocity={0,0,0},
    },
    separation=0.712168652014,
    wheel_center={0,0.975249452014,-0.386356624211},
    wheel_radius=0.2630808,
    verified_plane=false,
    balance_normal_available=false,
   }},
 },
 [128]={
  body={
   mass=106,
   inertia_body={26,32,10},
   orientation={0.334347597521,0,0,0.942449831043},
   center_of_mass={0,1.19879839109,0.356852026068},
   linear_velocity={0,-0.277256215337,1.05407967189},
   angular_velocity={-0.360373903247,0,0},
  },
  samples={{
    contact={
     status="hit",
     point={0,0.111522659919,0.355896617902},
     normal={0,0.977589569097,0.210519914481},
     surface_velocity={0,0,0},
    },
    separation=-0.00142098805202,
    wheel_center={0,0.379180806261,0.355896617902},
    wheel_radius=0.2630808,
    verified_plane=false,
    balance_normal_available=false,
   },{
    contact={
     status="hit",
     point={0,1.11022302463e-16,-0.367405101175},
     normal={0,1,0},
     surface_velocity={0,0,0},
    },
    separation=0.703193511304,
    wheel_center={0,0.966274311304,-0.367405101175},
    wheel_radius=0.2630808,
    verified_plane=false,
    balance_normal_available=false,
   }},
 },
 [129]={
  body={
   mass=106,
   inertia_body={26,32,10},
   orientation={0.336331118096,0,0,0.9417437969},
   center_of_mass={0,1.19415816068,0.375209065987},
   linear_velocity={0,-0.278415458546,1.10142253723},
   angular_velocity={0.252651724742,0,0},
  },
  samples={{
    contact={
     status="hit",
     point={0,0.104836814339,0.370802379938},
     normal={0,0.944697907015,0.327941861434},
     surface_velocity={0,0,0},
    },
    separation=-0.00828155578427,
    wheel_center={0,0.374551865387,0.370802379938},
    wheel_radius=0.2630808,
    verified_plane=false,
    balance_normal_available=false,
   },{
    contact={
     status="hit",
     point={0,1.11022302463e-16,-0.350020764155},
     normal={0,1,0},
     surface_velocity={0,0,0},
    },
    separation=0.701605080187,
    wheel_center={0,0.964685880187,-0.350020764155},
    wheel_radius=0.2630808,
    verified_plane=false,
    balance_normal_available=false,
   }},
 },
}
 local function intent_frame(step)
  local f=M.copy(intent_frames[step])
  local forward=M.turn(M.normalized(f.body.orientation),{0,0,1})
  for _,s in ipairs(f.samples)do local b=M.basis(s.contact.normal,forward);s.contact.normal=b.normal;s.contact.forward=b.forward end
  return f
 end
 local function intent_equal(a,b,seen)
  if a==b then return true end
  if type(a)~=type(b) or type(a)~="table" or getmetatable(a)~=getmetatable(b)then return false end
  seen=seen or{} local row=seen[a];if row and row[b]then return true end
  if not row then row={}seen[a]=row end row[b]=true
  for k,v in pairs(a)do if not intent_equal(v,b[k],seen)then return false end end
  for k in pairs(b)do if a[k]==nil then return false end end return true
 end
 local function intent_controls(amount,held,retained)
  return{nose_manual=amount,nose_manual_held=held,nose_manual_held_amount=retained==nil and 0 or retained}
 end
 local function intent_raw(amount,held,retained)
  local c=Forces.controls({nose_manual=amount,nose_manual_held=held,contact_compliance_available=true,landing_contact_compliance_selected=true})
  c.nose_manual_held_amount=retained==nil and 0 or retained return c
 end
 local function intent_wheels(f)
  local w=Forces.proposed_wheels()local speed=M.dot(f.body.linear_velocity,f.samples[1].contact.forward)
  for _,wheel in ipairs(w)do wheel.angular_speed=speed/wheel.radius end return w
 end
 local function intent_stage_seed(amount)
  local s=Stage.new()local f=intent_frame(127)local w=intent_wheels(f)
  local out,token=s:preview(intent_h,f.body,w,f.samples,intent_controls(amount,true,0))
  check(out.valid and out.nose_manual_active and out.balance_support_mask==1,"original-policy stage seed accepts a real front-wheel nose action")
  s:_adopt(token)return s,M.copy(out.wheels)
 end
 local function intent_kernel_seed(amount)
  local s=Forces.new()local f=intent_frame(127)local w=intent_wheels(f)
  local out,candidate=s:preview(intent_h,f.body,w,f.samples,intent_raw(amount,true,0))
  check(out.valid and out.nose_manual_active and out.balance_support_mask==1,"original-policy kernel seed accepts a real front-wheel nose action")
  s:_adopt(candidate)return s,M.copy(out.wheels)
 end
 local intent_cases=0
 local function intent_case(fn)intent_cases+=1;fn()end
 intent_case(function()
  -- Old Stage ignores the new metadata and reaches this result-level target assertion with zero instead.
  for _,amount in ipairs({.37,1})do
   local s,w=intent_stage_seed(amount)local f=intent_frame(128)
   local out=s:preview(intent_h,f.body,w,f.samples,intent_controls(0,true,amount))
   local target=.23+(.13-.23)*amount
   check(out.valid and out.grounded and out.balance_support_mask==1 and out.nose_manual_active,"retention keeps only the current actual front support")
   check(math.abs(out.manual_target_offset-target)<1e-12,"a suppressed held action preserves its admitted analog target, including partial strength")
  end
 end)
 intent_case(function()
  local s,w=intent_kernel_seed(.37)local f=intent_frame(128)local before=s:clone()
  local retained,retained_state=s:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,.37))
  local active=s:preview(intent_h,f.body,w,f.samples,intent_raw(.37,true,0))
  check(retained.valid and active.valid and math.abs(retained.manual_target_offset-.193)<1e-12,"the raw kernel uses the same partial target")
  check(M.length(M.sub(retained.balance_torque,active.balance_torque))<1e-9 and
   M.length(M.sub(retained.desired_balance_up,active.desired_balance_up))<1e-9,"on this nonimpact input the same authored nose law supplies pitch")
  check(retained_state.nose_held_amount==.37 and s.nose_held_amount==.37 and intent_equal(s,before),"preview retention does not consume or change accepted analog history")
  local no_field=intent_raw(0,true,0)no_field.nose_manual_held_amount=nil
  local legacy=s:preview(intent_h,f.body,w,f.samples,no_field)
  local zero=s:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,0))
  check(legacy.valid and zero.valid and intent_equal(legacy,zero) and legacy.manual_target_offset==0,"absent and zero metadata preserve the established release behavior")
 end)
 intent_case(function()
  local s,w=intent_kernel_seed(.37)local f=intent_frame(128)
  local discarded,discarded_state=s:preview(intent_h,f.body,w,f.samples,intent_raw(.7,true,0))
  check(discarded.valid and discarded_state.nose_held_amount==.7 and s.nose_held_amount==.37,"an unadopted analog change stays only in its candidate")
  local mismatch=s:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,.7))
  check(mismatch.valid and mismatch.manual_target_offset==0,"metadata cannot preserve a target that was never adopted")
  local matching,candidate=s:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,.37))
  check(matching.valid and math.abs(matching.manual_target_offset-.193)<1e-12,"the previous admitted target remains available after a discarded preview")
  s:_adopt(candidate)s:invalidate_continuity()
  local broken=s:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,.37))
  check(s.nose_held_amount==0 and broken.valid and broken.manual_target_offset==0,"unobserved continuity cannot carry the retained analog proof")
  s:reset()check(s.nose_held_amount==0,"reset clears retained analog history")
 end)
 intent_case(function()
  local s,w=intent_kernel_seed(.37)local f=intent_frame(128)
  for _,override in ipairs({{nose_manual_held=false},{brake=.5},{rotation_reserved=true},{manual=.25},{hop_strength=1,hop_event_id=1}})do
   local c=intent_raw(0,true,.37)for k,v in pairs(override)do c[k]=v end
   local without=M.copy(c)without.nose_manual_held_amount=0
   local marked,marked_state=s:preview(intent_h,f.body,w,f.samples,c)
   local old,old_state=s:preview(intent_h,f.body,w,f.samples,without)
   check(marked.valid and old.valid and intent_equal(marked,old),"release, brake, rotation, manual and hop ownership all override retained nose intent")
   check(marked_state.nose_held_amount==0 and old_state.nose_held_amount==0,"an overridden intent cannot remain cached")
  end
 end)
 intent_case(function()
  local fresh=Forces.new()local f=intent_frame(128)local w=intent_wheels(f)
  local out=fresh:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,.37))
  check(out.valid and out.grounded and not out.nose_manual_active,"metadata cannot start a fresh supported nose manual")
  local s,sw=intent_kernel_seed(.37)local clear={{contact={status="clear"}},{contact={status="clear"}}}
  local air,air_state=s:preview(intent_h,f.body,sw,clear,intent_raw(0,true,.37))
  local old_air=s:preview(intent_h,f.body,sw,clear,intent_raw(0,true,0))
  check(air.valid and not air.grounded and air.balance_support_mask==0 and not air.nose_manual_active,"retained intent supplies no unsupported wheel authority")
  check(intent_equal(air,old_air) and air.normal_impulse[1]==0 and air.normal_impulse[2]==0 and air_state.nose_held_amount==0,
   "clear wheels keep exactly the existing air control and impulse result")
 end)
 intent_case(function()
  local s,w=intent_kernel_seed(.37)local f=intent_frame(128)local contact=f.samples[1].contact
  local speed=M.dot(M.sub(M.point_velocity(f.body,contact.point),contact.surface_velocity),contact.normal)
  f.body.linear_velocity=M.add(f.body.linear_velocity,M.mul(contact.normal,.08-speed))
  check(not Forces.eligible_support(f.body,f.samples[1],.005,.10),"the opening front wheel does not have current actual support")
  local out,candidate=s:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,.37))
  local old=s:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,0))
  check(out.valid and not out.grounded and out.balance_support_mask==1 and out.balance_continuation_mask==1,"this negative retains only the old one-step gravity continuation")
  check(intent_equal(out,old) and out.manual_target_offset==0 and candidate.nose_held_amount==0,"continuation alone cannot retain analog intent")
 end)
 intent_case(function()
  local s,w=intent_stage_seed(.37)local f=intent_frame(128)
  for _,bad in ipairs({false,".37",-.01,1.01,math.huge,0/0})do
   local out,token=s:preview(intent_h,f.body,w,f.samples,intent_controls(0,true,bad))
   check(not out.valid and out.issue=="invalid_held_nose_amount","malformed retained strength is refused before the kernel")
   check(not pcall(function()s:_adopt(token)end),"a refused retained amount supplies no adoptable token")
   local still=s:preview(intent_h,f.body,w,f.samples,intent_controls(0,true,.37))
   check(still.valid and math.abs(still.manual_target_offset-.193)<1e-12,"a malformed preview leaves the admitted analog target untouched")
  end
 end)
 intent_case(function()
  local s,w=intent_kernel_seed(.37)local f=intent_frame(128)
  local first,candidate=s:preview(intent_h,f.body,w,f.samples,intent_raw(0,true,.37))
  check(first.valid and math.abs(first.manual_target_offset-.193)<1e-12,"the first current-support mismatch retains the target")
  s:_adopt(candidate)w=M.copy(first.wheels)local next_frame=intent_frame(129)
  local second=s:preview(intent_h,next_frame.body,w,next_frame.samples,intent_raw(0,true,.37))
  check(second.valid and math.abs(second.manual_target_offset-.193)<1e-12,"another actual front contact retains the same adopted target without a timer or new gain")
 end)

 -- The rear action has the same input/forecast correspondence boundary as the nose action.
 -- These are constructed current contacts, not a claim that an airborne wheel is supported.
 local rear_cases=0
 local function rear_case(fn)rear_cases+=1;fn()end
 local rear_zero_amount=.17/(.17-(-.05))
 local function rear_frame()
  local body,wheels=World.place(terrain,{speed=4})
  local pitch=math.rad(25)
  body.orientation={-math.sin(pitch/2),0,0,math.cos(pitch/2)}
  local offset=M.turn(body.orientation,World.rear_hub)
  body.center_of_mass={0,World.wheel_radius-.003-offset[2],0}
  local hub=World.hubs(body)[2]
  return body,wheels,{{contact={status="clear"}},
   {contact={status="hit",point={hub[1],0,hub[3]},normal={0,1,0},forward={0,0,1},surface_velocity={0,0,0}},
    separation=-.003,wheel_center=M.copy(hub),wheel_radius=World.wheel_radius,
    verified_plane=false,balance_normal_available=false}}
 end
 local function rear_controls(amount,held,retained)
  return{manual=amount,manual_held=held,manual_held_amount=retained==nil and 0 or retained}
 end
 local function rear_raw(amount,held,retained)
  local c=Forces.controls({manual=amount,manual_held=held,contact_compliance_available=true,landing_contact_compliance_selected=true})
  c.manual_held_amount=retained==nil and 0 or retained return c
 end
 local function rear_seed(amount,stage)
  local s=stage and Stage.new()or Forces.new()
  local body,wheels,samples=rear_frame()
  local out,token=s:preview(intent_h,body,wheels,samples,stage and rear_controls(amount,true,0)or rear_raw(amount,true,0))
  check(out.valid and out.grounded and out.manual_active and out.balance_support_mask==2 and out.normal_load[2]>0,
   "the rear fixture adopts an ordinary manual on its actual current rear contact")
  s:_adopt(token)return s,body,M.copy(out.wheels),samples
 end
 rear_case(function()
  for _,amount in ipairs({.37,rear_zero_amount,1})do
   local s,body,wheels,samples=rear_seed(amount,true)
   local held=s:preview(intent_h,body,wheels,samples,rear_controls(0,true,amount))
   local uninterrupted=s:preview(intent_h,body,wheels,samples,rear_controls(amount,true,0))
   local target=.17+(-.05-.17)*amount
   if amount==rear_zero_amount then check(target==0,"the rear zero-offset fixture is exactly zero")end
   check(held.valid and uninterrupted.valid and math.abs(held.manual_target_offset-target)<1e-12,
    "suppressed held rear input retains its admitted target, including the full negative offset")
   check(M.length(M.sub(held.balance_torque,uninterrupted.balance_torque))<1e-9 and
    M.length(M.sub(held.desired_balance_up,uninterrupted.desired_balance_up))<1e-9,
    "rear support suppression selects the same pitch law as uninterrupted analog input")
   check(held.grounded and held.manual_active and held.balance_support_mask==2 and held.balance_continuation_mask==0,
    "retention keeps the already observed rear support rather than granting another wheel")
  end
 end)
 rear_case(function()
  local s,body,wheels,samples=rear_seed(.37,false)local before=s:clone()
  local retained,candidate=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,.37))
  local active=s:preview(intent_h,body,wheels,samples,rear_raw(.37,true,0))
  check(retained.valid and active.valid and math.abs(retained.manual_target_offset-.0886)<1e-12,
   "the rear kernel preserves the partial .37 target")
  check(M.length(M.sub(retained.balance_torque,active.balance_torque))<1e-9,
   "the retained partial rear amount has uninterrupted torque parity")
  check(candidate.manual_held_amount==.37 and s.manual_held_amount==.37 and intent_equal(s,before),
   "rear preview history changes only on adoption")
  local absent=rear_raw(0,true,0)absent.manual_held_amount=nil
  local old=s:preview(intent_h,body,wheels,samples,absent)
  local zero=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,0))
  check(old.valid and zero.valid and intent_equal(old,zero) and zero.manual_target_offset==0,
   "absent and zero rear metadata preserve the existing release behavior")
 end)
 rear_case(function()
  local s,body,wheels,samples=rear_seed(.37,false)
  local discarded,other=s:preview(intent_h,body,wheels,samples,rear_raw(.7,true,0))
  check(discarded.valid and other.manual_held_amount==.7 and s.manual_held_amount==.37,
   "an unadopted rear strength change cannot replace accepted history")
  local mismatch=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,.7))
  check(mismatch.valid and mismatch.manual_target_offset==0,"unaccepted rear metadata cannot change the target")
  local matching,candidate=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,.37))
  check(matching.valid and math.abs(matching.manual_target_offset-.0886)<1e-12,"a discarded preview leaves the original rear target available")
  s:_adopt(candidate)s:invalidate_continuity()
  local broken=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,.37))
  check(s.manual_held_amount==0 and broken.valid and broken.manual_target_offset==0,
   "a continuity break clears the admitted rear amount")
  s:reset()check(s.manual_held_amount==0,"reset clears rear analog history")
 end)
 rear_case(function()
  local s,body,wheels,samples=rear_seed(.37,false)
  for _,override in ipairs({{manual_held=false},{brake=.5},{rotation_reserved=true},{nose_manual=.25},
   {hop_strength=1,hop_event_id=1},{enabled=false}})do
   local c=rear_raw(0,true,.37)for k,v in pairs(override)do c[k]=v end
   local old=M.copy(c)old.manual_held_amount=0
   local marked,candidate=s:preview(intent_h,body,wheels,samples,c)
   local legacy,old_candidate=s:preview(intent_h,body,wheels,samples,old)
   check(marked.valid and legacy.valid and intent_equal(marked,legacy),
    "rear release, brake, rotation, nose, hop and disable ownership override held metadata")
   check(candidate.manual_held_amount==0 and old_candidate.manual_held_amount==0,
    "overridden rear intent cannot remain cached")
  end
 end)
 rear_case(function()
  local body,wheels,samples=rear_frame()
  local out,candidate=Forces.new():preview(intent_h,body,wheels,samples,rear_raw(0,true,.37))
  check(out.valid and out.grounded and not out.manual_active and out.manual_target_offset==0 and candidate.manual_held_amount==0,
   "retained metadata cannot cold-start a supported rear manual")
  local s,b,w=rear_seed(.37,false)local clear={{contact={status="clear"}},{contact={status="clear"}}}
  local air,state=s:preview(intent_h,b,w,clear,rear_raw(0,true,.37))
  local legacy=s:preview(intent_h,b,w,clear,rear_raw(0,true,0))
  check(air.valid and not air.grounded and not air.manual_active and air.balance_support_mask==0,
   "rear retention cannot provide support in clear air")
  check(intent_equal(air,legacy) and air.normal_impulse[1]==0 and air.normal_impulse[2]==0 and state.manual_held_amount==0,
   "unsupported rear metadata leaves existing air forces and wheel impulses unchanged")
 end)
 rear_case(function()
  local s,body,wheels,samples=rear_seed(.37,false)
  body.linear_velocity[2]=.1
  check(not Forces.eligible_support(body,samples[2],.005,.10),"the opening rear wheel has no actual current support")
  local out,candidate=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,.37))
  local legacy=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,0))
  check(out.valid and not out.grounded and out.balance_support_mask==2 and out.balance_continuation_mask==2,
   "the negative rear fixture retains only the old one-step gravity continuation")
  check(intent_equal(out,legacy) and out.manual_target_offset==0 and candidate.manual_held_amount==0,
   "gravity continuation cannot authorize rear analog retention")
 end)
 rear_case(function()
  local s,body,wheels,samples=rear_seed(.37,true)
  for _,bad in ipairs({false,".37",-.01,1.01,math.huge,0/0})do
   local out,token=s:preview(intent_h,body,wheels,samples,rear_controls(0,true,bad))
   check(not out.valid and out.issue=="invalid_held_manual_amount","malformed retained rear strength is refused before the kernel")
   check(not pcall(function()s:_adopt(token)end),"a refused rear amount supplies no adoptable token")
   local still=s:preview(intent_h,body,wheels,samples,rear_controls(0,true,.37))
   check(still.valid and math.abs(still.manual_target_offset-.0886)<1e-12,"refused previews leave the admitted rear amount unchanged")
  end
 end)
 rear_case(function()
  for _,amount in ipairs({.37,rear_zero_amount,1})do
   local s,body,wheels,samples=rear_seed(amount,false)
   for i=1,4 do
    local current=i%2==0 and amount or 0
    local out,candidate=s:preview(intent_h,body,wheels,samples,rear_raw(current,true,current==0 and amount or 0))
    local target=.17+(-.05-.17)*amount
    check(out.valid and math.abs(out.manual_target_offset-target)<1e-12 and candidate.manual_held_amount==amount,
     "repeated measured rear suppression retains its one accepted analog target")
    s:_adopt(candidate)wheels=M.copy(out.wheels)
   end
  end
 end)

 rear_case(function()
  local s=rear_seed(.37,false)
  local body,wheels=World.place(terrain,{speed=4})
  local samples=World.contacts(terrain,body,Forces.tuning().gravity)
  check(Forces.eligible_support(body,samples[1],.005,.10) and Forces.eligible_support(body,samples[2],.005,.10),
   "the rear reacquisition fixture has actual support at both tyres")
  local marked,candidate=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,.37))
  local old,legacy=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,0))
  check(marked.valid and marked.grounded and marked.balance_support_mask==3 and not marked.manual_active,
   "both-wheel reacquisition supplies its existing ordinary riding response")
  check(intent_equal(marked,old) and intent_equal(candidate,legacy) and candidate.manual_held_amount==0,
   "rear metadata changes neither output nor candidate state when both actual tyres reacquire")
 end)
 rear_case(function()
  local s,body,wheels,samples=rear_seed(.37,false)
  body.linear_velocity={0,0,.5}
  for _,wheel in ipairs(wheels)do wheel.angular_speed=.5/wheel.radius end
  check(Forces.eligible_support(body,samples[2],.005,.10),"the slow rear fixture still has actual tyre support")
  local marked,candidate=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,.37))
  local old,legacy=s:preview(intent_h,body,wheels,samples,rear_raw(0,true,0))
  check(marked.valid and marked.grounded and marked.balance_support_mask==2 and marked.manual_target_offset==0,
   "below manual_min_speed the existing rear law ends its requested hold")
  check(intent_equal(marked,old) and intent_equal(candidate,legacy) and candidate.manual_held_amount==0,
   "rear metadata below the hold speed changes neither output nor candidate history")
 end)
 rear_case(function()
  local s=rear_seed(.37,false)
  local slow,slow_wheels=World.place(terrain,{speed=.5})
  local samples=World.contacts(terrain,slow,Forces.tuning().gravity)
  local stopped,candidate=s:preview(intent_h,slow,slow_wheels,samples,rear_raw(.37,true,0))
  check(stopped.valid and stopped.grounded and stopped.balance_support_mask==3 and not stopped.manual_active,
   "an accepted actual two-wheel step below the hold speed ends the established rear manual")
  check(candidate.manual_slowed and candidate.manual_held_amount==0 and not s.manual_slowed,
   "the slow-walk latch is produced by a real candidate without changing its owner early")
  s:_adopt(candidate)
  check(s.manual_slowed and not s.manual_engaged,"adopting the slowed step commits its existing walk latch")
  local body,wheels,rear=rear_frame()
  local marked,next_state=s:preview(intent_h,body,wheels,rear,rear_raw(0,true,.37))
  local old,legacy=s:preview(intent_h,body,wheels,rear,rear_raw(0,true,0))
  check(marked.valid and marked.grounded and not marked.manual_active and marked.manual_target_offset==0,
   "retained metadata cannot restart a slow-latched manual on a later actual rear contact")
  check(intent_equal(marked,old) and intent_equal(next_state,legacy) and next_state.manual_slowed and next_state.manual_held_amount==0,
   "the accepted slow latch has identical output and state with or without rear metadata")
  s:_adopt(next_state)
  local held,held_state=s:preview(intent_h,body,wheels,rear,rear_raw(.37,true,0))
  check(held.valid and not held.manual_active and held_state.manual_slowed,
   "the ordinary held analog channel cannot bypass the committed slow-walk latch either")
  s:_adopt(held_state)
  local released,released_state=s:preview(intent_h,body,wheels,rear,rear_raw(0,false,0))
  check(released.valid and not released_state.manual_slowed,"a real release candidate clears the slow latch")
  s:_adopt(released_state)
  local restarted=s:preview(intent_h,body,wheels,rear,rear_raw(.37,true,0))
  check(restarted.valid and restarted.manual_active and math.abs(restarted.manual_target_offset-.0886)<1e-12,
   "only a release followed by ordinary analog input starts the rear manual again")
 end)

 return{cases=18+intent_cases+rear_cases,assertions=n,native_qualified=false}
end
return T
