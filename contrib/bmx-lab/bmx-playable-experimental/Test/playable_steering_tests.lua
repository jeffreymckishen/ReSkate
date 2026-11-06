local Stage=require("./force_stage")
local Forces=require("./forces")
local World=require("./sim_world")
local M=require("./force_math")
local T={}
function T.run()
 local n=0
 local function check(ok,why)n+=1;assert(ok,why)end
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
 local function popped(speed)
  local kernel=Forces.new()
  local body,wheels=World.place(level,{speed=speed or 0})
  for k=1,3 do
   local out,candidate=kernel:preview(Forces.native_seconds,body,wheels,World.contacts(level,body,Forces.tuning().gravity),
    Forces.controls(k==3 and {hop_event_id=1,hop_strength=1} or {}))
   check(out.valid and out.hop_applied==(k==3),"the hop pops on its third step on the ground: "..tostring(out.issue))
   kernel:_adopt(candidate)
  end
  return kernel
 end
 local function second_air_step(body,controls,unpopped,seed_controls,speed)
  local kernel=unpopped and Forces.new() or popped(speed)
  local seed,seed_candidate=kernel:preview(Forces.native_seconds,body,Forces.proposed_wheels(),no_support,Forces.controls(seed_controls))
  check(seed.valid,"constructed air-joint history seed")
  kernel:_adopt(seed_candidate)
  return kernel:preview(Forces.native_seconds,body,Forces.proposed_wheels(),no_support,Forces.controls(controls))
 end
 -- The stick across from the first step in the air, so the turn has the bike from then on.
 local air_joint=second_air_step(rising(),{steer=1,air_yaw=1,manual=.25,rotation_reserved=true,
   contact_compliance_available=true,landing_contact_compliance_selected=true},false,{steer=1,air_yaw=1})
 -- In a flight that is not the rider's (no hop popped it) the bars still slew to the stick.
 local unpopped_joint=second_air_step(rising(),{steer=1,air_yaw=1,manual=.25,rotation_reserved=true,
   contact_compliance_available=true,landing_contact_compliance_selected=true},true)
 check(unpopped_joint.valid and math.abs(unpopped_joint.front_steer_angle)<=step_limit and
  math.abs(unpopped_joint.front_steer_angle-unpopped_joint.requested_front_steer_angle)>1e-4,
  "existing joint slew continues with explicit air intent")
 -- While the air turn has the bike the stick is the turn's and the bars come back straight for the landing
 -- (forces.lua requested_front_steer_angle), from where the first step in the air, before the turn had it, left them.
 check(air_joint.valid and air_joint.requested_front_steer_angle==0 and math.abs(air_joint.front_steer_angle)<=step_limit,
  string.format("while the turn has the bike the stick turns it, not the bars: %.4f asked, %.4f",
   air_joint.requested_front_steer_angle,air_joint.front_steer_angle))
 -- A carve held into a hop popped at 4 m/s, which Input does not arm (no air yaw), leaves the turn out of it, but
 -- the bars still come back straight for the landing: it is a flight the turn could take. (Popped at a walk the
 -- kernel takes the turn from the steer.)
 local carved_joint=second_air_step(rising(),{steer=1,contact_compliance_available=true,landing_contact_compliance_selected=true},
  false,{steer=1},4)
 check(carved_joint.valid and not carved_joint.air_turn_active and carved_joint.requested_front_steer_angle==0 and
  math.abs(carved_joint.front_steer_angle)<=step_limit,
  string.format("a carve held into a hop comes down on straight bars as well: %.4f asked, %.4f",
   carved_joint.requested_front_steer_angle,carved_joint.front_steer_angle))
 -- Full stick asks air_turn_rate about the bike's up, for the line behind the 0.92 s of air ahead. Two steps into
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
 -- The stick counts past air_turn_deadband, squared: a quarter of it asks nothing, and half of it, 0.78 rad/s, cannot
 -- reach the line behind, so the rider holds the line it left on and asks no couple.
 local dead=second_air_step(rising(),{air_yaw=tuning.air_turn_deadband})
 check(dead.valid and not dead.air_turn_active and dead.air_turn_couple==0,"a quarter of the stick asks no air turn")
 local half=second_air_step(rising(),{air_yaw=.5})
 check(half.valid and half.air_turn_active and half.air_turn_couple==0,
  string.format("half the stick holds the line: %.3f",half.air_turn_couple))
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
  local rise=1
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
 return{cases=16,assertions=n,native_qualified=false}
end
return T