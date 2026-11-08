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
 local joint_kernel=Forces.new()
 local joint_body,joint_wheels=Forces.proposed_body(),Forces.proposed_wheels()
 local no_support={{contact={status="clear"}},{contact={status="clear"}}}
 local seed_joint,seed_joint_candidate=joint_kernel:preview(Forces.native_seconds,joint_body,joint_wheels,no_support,Forces.controls())
 check(seed_joint.valid,"constructed air-joint history seed")
 joint_kernel:_adopt(seed_joint_candidate)
 local air_joint=joint_kernel:preview(Forces.native_seconds,joint_body,joint_wheels,no_support,
  Forces.controls({steer=1,air_yaw=.5,manual=.25,rotation_reserved=true,
   contact_compliance_available=true,landing_contact_compliance_selected=true}))
 check(air_joint.valid and math.abs(air_joint.front_steer_angle)<=step_limit and
  math.abs(air_joint.front_steer_angle-air_joint.requested_front_steer_angle)>1e-4,
  "existing joint slew continues with explicit air intent")
 check(math.abs(air_joint.air_control_torque[1]+40)<1e-8 and math.abs(air_joint.air_control_torque[2]+100)<1e-8 and
  math.abs(air_joint.air_control_torque[3])<1e-8 and not air_joint.neutral_air_damping_active,
  "joint continuity neither filters explicit air yaw/manual torque nor adds upright assistance")
 check(not air_joint.grounded and air_joint.balance_support_mask==0 and M.length(air_joint.torque)<=2000,
  "explicit airborne channels preserve support and torque contracts")
 return{cases=10,assertions=n,native_qualified=false}
end
return T
