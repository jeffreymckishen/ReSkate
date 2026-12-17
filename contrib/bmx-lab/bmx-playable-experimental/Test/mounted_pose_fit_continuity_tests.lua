-- One constructed mathematical regression; no skater API or native fit claim.
local MP=require("./mounted_pose")
local Tests={}
local function distance(a,b)
    local n=0 for i=1,3 do n+=(a[i]-b[i])^2 end return math.sqrt(n)
end
function Tests.run()
    local assertions=0
    local function check(v,why) assertions+=1;assert(v,why) end
    local bike={root={0,0,0},rotation={0,0,0,1}}
    local rig={lengths={left_up_leg=.36,left_leg=.38}}
    local function plan(budget,articulation)
        local out,why=MP.compose({bike=bike,articulation=articulation or {crank_phase=0}},
            {rig=rig,max_fit=budget})
        check(out~=nil,"constructed short-leg pose composes: "..tostring(why))
        return out
    end
    -- Reuse the existing mounted-pose suite's short-leg fixture. Its raw
    -- reach projection is computed before max_fit is applied.
    local zero=plan(0)
    local fit=zero.diagnostics.fit
    check(fit>.01 and fit<.05,"constructed reach projection stays in its declared range")
    local epsilon=1e-6
    local below=plan(fit-epsilon)
    local at=plan(fit)
    local above=plan(fit+epsilon)
    check(below.diagnostics.fit_limited==true and at.diagnostics.fit_limited==false
        and above.diagnostics.fit_limited==false,"diagnostics retain the unchanged fit budget")
    check(math.abs(below.diagnostics.fit-fit)<1e-12 and math.abs(above.diagnostics.fit-fit)<1e-12,
        "raw reach projection is independent of its later movement budget")
    check(distance(below.targets.hips,at.targets.hips)<4*epsilon,
        "crossing max_fit cannot drop the whole pelvis correction")
    check(distance(at.targets.hips,above.targets.hips)<1e-12,
        "an adequate budget retains the full existing fit")
    local budget=.005
    local limited=plan(budget)
    local moved=distance(limited.targets.hips,zero.targets.hips)
    check(moved>budget*.9 and moved<=budget+1e-9,
        "a limited fit uses its existing displacement budget without exceeding it")
    check(limited.diagnostics.limbs.left_leg.clamped==true,
        "a too-short leg remains visibly reach-limited rather than stretched")
    check(limited.pose[MP.JOINTS.left_foot].place.position==nil,
        "the foot remains a turn on the end of its shin")
    for _,p in ipairs({below,at,above,limited}) do
        check(MP.validate_pose(p.pose),"bounded fitted pose retains the existing joint contract")
        check(p.diagnostics.hip_above_seat>=MP.STANCE.seat_clearance-1e-9,
            "the existing saddle floor still constrains the fitted hips")
        for i=1,2 do
            check(distance(p.targets.grips[i],zero.targets.grips[i])<1e-12
                and distance(p.targets.ankles[i],zero.targets.ankles[i])<1e-12,
                "fitting the pelvis does not move the bike's grip or pedal targets")
        end
    end
    local released=plan(budget,{crank_phase=.6,barspin=.5,tailwhip=-.5,
        release_left_hand=1,release_right_hand=1,release_left_foot=1,release_right_foot=1})
    for i=1,4 do check(released.targets.releases[i]==1,"bar/tail/one-hand release semantics stay intact") end

    -- The rider in a manual, on the default rig and bike: the hips back or forward by the physics' shift.
    local function pitched(degrees)
        local a=-math.rad(degrees)/2
        return {root={0,.3,0},rotation={math.sin(a),0,0,math.cos(a)}}
    end
    for _,row in ipairs({{shift=.16,degrees=20},{shift=-.04,degrees=36}}) do
        local rider=MP.manual_rider(row.shift)
        local out,why=MP.compose({bike=pitched(row.degrees),articulation={crank_phase=.4,steer=.05},rider=rider})
        check(out~=nil,"a manual's rider composes: "..tostring(why))
        local what=string.format("shift %.2f at %d degrees",row.shift,row.degrees)
        for i,name in ipairs({"left_arm","right_arm"}) do
            local miss=distance(out.planned[name].tip,out.targets.wrists[i])
            check(miss<.001,what..": the hand holds its grip: "..miss)
        end
        for i,name in ipairs({"left_leg","right_leg"}) do
            local miss=distance(out.planned[name].tip,out.targets.ankles[i])
            check(miss<1e-9,what..": the foot stays on its pedal: "..miss)
        end
        check(out.diagnostics.saddle_limited==false,what..": standing, the saddle does not hold the hips back")
        check(MP.validate_pose(out.pose),what..": the pose keeps the joint contract")
        local seat=MP.compose({bike=pitched(row.degrees),articulation={crank_phase=.4,steer=.05}})
        local moved=out.diagnostics.hip_local[3]-seat.diagnostics.hip_local[3]
        check(row.shift>0 and moved< -.1 or row.shift<0 and moved>.02,what..": the hips go the way the weight does: "..moved)
    end
    -- No shift is the ordinary rider, to the bit.
    local function same(a,b)
        if type(a)=="table" and type(b)=="table" then
            for k,v in a do if not same(v,b[k]) then return false end end
            for k in b do if a[k]==nil then return false end end
            return true
        end
        if typeof(a)=="vector" and typeof(b)=="vector" then return a.x==b.x and a.y==b.y and a.z==b.z end
        return a==b
    end
    local level={root={0,.3,0},rotation={0,0,0,1}}
    local still=MP.compose({bike=level,articulation={crank_phase=.4,steer=.05},rider=MP.manual_rider(0)})
    local ordinary=MP.compose({bike=level,articulation={crank_phase=.4,steer=.05}})
    check(same(still.pose,ordinary.pose) and same(still.targets,ordinary.targets),"a shift of 0 poses the ordinary rider exactly")
    -- A steady manual composes once and is mapped after, as ordinary riding is. Ride holds a steady manual's
    -- shift still (ride_runtime RIDER_SHIFT_HOLD), so what reaches the poser moves by less than the millimetre
    -- the shift is taken to.
    local api={skater={pose=function(pose,weight)
        if weight==MP.PROBE_WEIGHT then error("place has a position, a rotation or both",0) end
        return true
    end}}
    local poser=MP.new(api)
    check(poser:mount(0).ok,"the poser mounts on a constructed skater.pose")
    for tick=1,120 do
        local shift=.16+.0004*math.sin(tick/7)
        local r=poser:tick(tick/60,{bike=pitched(20),articulation={crank_phase=.4,steer=0},rider=MP.manual_rider(shift)})
        check(r.ok and r.sent,"a manual's pose is sent: "..tostring(r.reason))
    end
    local hits,misses=poser.memo_hits or 0,poser.memo_misses or 0
    check(hits+misses==120 and hits>=108,"a steady manual is mapped from its memo on 90% of its ticks: "..hits.." hits, "..misses.." misses")

    -- The shift is taken to the millimetre, so a shift easing in or out moves the hips a millimetre or so at a
    -- time: taken to the centimetre, it moved them 12 mm in one step.
    local fine=MP.manual_rider(.1234,1)
    check(math.abs(fine.hip_offset[3]+1.2*.123)<1e-12 and math.abs(fine.hip_offset[2]+.5*.123)<1e-12,
        "the shift is taken to the millimetre: "..fine.hip_offset[3])
    local apart=0
    for i=0,299 do
        local a,b=MP.manual_rider(i/1000,1),MP.manual_rider((i+1)/1000,1)
        apart=math.max(apart,distance(a.hip_offset,b.hip_offset))
    end
    check(apart<=.0014,"a millimetre more shift moves the hips at most 1.4 mm: "..apart)
    -- Back, the rider is kept up off the saddle as far as the shift needs, however far Ride has sat them down,
    -- so the saddle's back edge never holds the hips: held by it, a rider sitting down out of a manual faster
    -- than the shift came back was pulled 43 to 67 mm forward in one step.
    local held,worst_step=0,0
    for _,degrees in ipairs({10,20,30}) do
        for _,standing in ipairs({0,.25,.5,.75,1}) do
            local last=nil
            for i=0,300,5 do
                local rider=MP.manual_rider(i/1000,standing)
                check(rider.standing>=standing,"the standing is never less than Ride's")
                local out=MP.compose({bike=pitched(degrees),articulation={crank_phase=.4,steer=0},rider=rider})
                if out.diagnostics.saddle_limited then held+=1 end
                local z=out.diagnostics.hip_seat[3]
                if last then worst_step=math.max(worst_step,math.abs(z-last)) end
                last=z
            end
        end
    end
    check(held==0,"no back shift is held at the saddle's back edge: "..held)
    check(worst_step<=.0075,"5 mm more shift moves the hips at most 7.5 mm along the seat: "..worst_step)
    -- Sitting down from all the way up at a .2 m shift, the hips move a little at a time, not in one step.
    local sat_step,last=0,nil
    for i=0,100 do
        local out=MP.compose({bike=pitched(20),articulation={crank_phase=.4,steer=0},rider=MP.manual_rider(.2,1-i/100)})
        if last then sat_step=math.max(sat_step,distance(out.targets.hips,last)) end
        last=out.targets.hips
    end
    check(sat_step<=.005,"sitting down by a hundredth moves the hips at most 5 mm: "..sat_step)

    -- A manual's standing rider on a bike Ride draws up off a kerb: pitched about the steering pivot, lifted and
    -- shifted. Standing, the rider is composed in the drawn bike's frame, hands on the grips and feet on the pedals.
    local G=require("./bike_geometry")
    local Q=MP.math
    local C=MP.CONTACTS
    local function add(a,b) return {a[1]+b[1],a[2]+b[2],a[3]+b[3]} end
    local function sub(a,b) return {a[1]-b[1],a[2]-b[2],a[3]-b[3]} end
    -- Where bike_visual draws the bike for an articulation: turned about the steering pivot, then lifted along its up
    -- and shifted along its forward.
    local function drawn_frame(b,a)
        local whole=Q.axis_angle({1,0,0},a.movement_bike_pitch or 0)
        local c=G.steering_pivot
        local moved=add(sub(c,Q.turn(whole,c)),{0,a.movement_bike_lift or 0,a.movement_bike_shift or 0})
        return {root=add(b.root,Q.turn(b.rotation,moved)),rotation=Q.multiply(b.rotation,whole)}
    end
    local function local_of(b,p) return Q.turn(Q.conjugate(b.rotation),sub(p,b.root)) end
    local manual=pitched(30)
    local pitch,lift,shift=G.pitch_lift(G,0,.14)
    local kerbs={
        {name="drawn nose down about the front wheel, the rear 14 cm up",movement_bike_pitch=pitch,movement_bike_lift=lift,movement_bike_shift=shift},
        {name="lifted 14 cm off the ground at 30 degrees",movement_bike_lift=.14*math.cos(math.rad(30)),movement_bike_shift=.14*math.sin(math.rad(30))},
        {name="lifted 23 cm off the ground at 36 degrees",movement_bike_lift=.23*math.cos(math.rad(36)),movement_bike_shift=.23*math.sin(math.rad(36))},
    }
    for _,kerb in ipairs(kerbs) do
        local a={crank_phase=.4,steer=.05,movement_bike_pitch=kerb.movement_bike_pitch,movement_bike_lift=kerb.movement_bike_lift,
            movement_bike_shift=kerb.movement_bike_shift}
        local out,why=MP.compose({bike=manual,articulation=a,rider=MP.manual_rider(.2)})
        check(out~=nil,kerb.name..": the manual's rider composes: "..tostring(why))
        for i,name in ipairs({"left_arm","right_arm"}) do
            local side=i==1 and 1 or -1
            local planned=out.planned[name]
            local palm=add(planned.tip,Q.turn(planned.tip_rotation,{C.palm_reach,0,side*(C.grip_radius+C.palm_gap)}))
            local miss=distance(palm,out.targets.grips[i])
            check(miss<.01,kerb.name..": the "..name.." hand holds its grip: "..miss)
        end
        for i,name in ipairs({"left_leg","right_leg"}) do
            local miss=distance(out.planned[name].tip,out.targets.ankles[i])
            check(miss<.01,kerb.name..": the "..name.." foot stands on its pedal: "..miss)
        end
        -- The same rider on the bike set where it is drawn, nothing drawn on it: the whole rider goes with the bike.
        local frame=drawn_frame(manual,a)
        local still=MP.compose({bike=frame,articulation={crank_phase=.4,steer=.05},rider=MP.manual_rider(.2)})
        check(distance(out.targets.hips,still.targets.hips)<1e-6,kerb.name..": the hips go where the drawn bike carries them: "
            ..distance(out.targets.hips,still.targets.hips))
        local q,r=out.planned.hips.rotation,still.planned.hips.rotation
        check(math.abs(math.abs(q[1]*r[1]+q[2]*r[2]+q[3]*r[3]+q[4]*r[4])-1)<1e-9,kerb.name..": and turn with it")
        for _,name in ipairs({"left_arm","right_arm","left_leg","right_leg"}) do
            check(distance(out.planned[name].middle,still.planned[name].middle)<1e-6,kerb.name..": the "..name.." bends as on the bike undrawn")
        end
        -- Riding seated, the pelvis still carries .75 of the grips' move and all of the shift, as before.
        local seat=MP.compose({bike=manual,articulation=a})
        local level=MP.compose({bike=manual,articulation={crank_phase=.4,steer=.05}})
        local moved={0,0,0}
        for i=1,2 do moved=add(moved,sub(local_of(manual,seat.targets.grips[i]),local_of(manual,level.targets.grips[i]))) end
        local s=a.movement_bike_shift or 0
        local want={.375*moved[1],MP.STANCE.hip_height+.375*moved[2],MP.STANCE.hip_z+.375*(moved[3]-2*s)+s}
        check(distance(seat.diagnostics.hip_wanted,want)<1e-9,kerb.name..": a seated rider's hips are carried as they were")
    end
    -- Standing behind the saddle there is none under the hips: low, they are not pushed back up to its floor.
    local crouched=MP.compose({bike=manual,articulation={crank_phase=.4,steer=.05},rider={standing=1,hip_offset={0,-.2,-.3}}})
    check(crouched.diagnostics.seat_limited==false and crouched.diagnostics.hip_local[2]<crouched.diagnostics.seat_floor-.05,
        "a standing rider's hips 30 cm behind the saddle are not held at its floor: "..crouched.diagnostics.hip_local[2])
    local sitting=MP.compose({bike=manual,articulation={crank_phase=.4,steer=.05},rider={hip_offset={0,-.2,0}}})
    check(sitting.diagnostics.seat_limited==true and sitting.diagnostics.hip_above_seat>=MP.STANCE.seat_clearance,
        "over the saddle the floor still holds them")

    -- A standing rider's hips moved back past the saddle's back edge a millimetre at a time, wanted from 15 cm under
    -- its top to 12 cm over it: the floor behind the saddle is continuous, so the hips never jump. It dropped from
    -- the saddle's top to nothing at the margin's distance behind it, 16 cm for 1 mm of travel. The knee floor has
    -- its own slope, up to 6 mm for 1 mm with the hips that low, so it is held off here: no fit, and the least fold
    -- the options take.
    local saddle=MP.options().geometry.saddle
    local margin=sitting.diagnostics.seat_floor-saddle.top
    local steepest,nearest,raised=0,math.huge,0
    for crank=0,6,.3 do
        for _,wanted in ipairs({-.15,-.08,-.03,0,.03,.08,.12}) do
            local last
            for i=0,300 do
                local z=saddle.rear+.01-i*.001
                local out=MP.compose({bike=bike,articulation={crank_phase=crank,steer=0},
                    rider={standing=1,hip_offset={0,saddle.top+wanted-MP.STANCE.hip_height,z-MP.STANCE.hip_z}}},{max_fit=0,min_knee=.35})
                raised=math.max(raised,out.diagnostics.knee_raise)
                local hip=out.diagnostics.hip_seat
                if last then steepest=math.max(steepest,math.abs(hip[2]-last)) end
                last=hip[2]
                -- Behind the saddle the pelvis still clears its back edge by the margin.
                if hip[3]<saddle.rear then nearest=math.min(nearest,math.sqrt((hip[2]-saddle.top)^2+(hip[3]-saddle.rear)^2)) end
            end
        end
    end
    check(raised==0,"the knee floor is held off: "..raised)
    check(steepest<.0015,"a standing rider's hips behind the saddle move at most 1.5 mm up or down for 1 mm back: "..steepest)
    check(nearest>=margin-1e-9,"and clear the saddle's back edge by the margin: "..nearest.." against "..margin)

    -- The rider in a nose manual: hips up over the bars, not toward them, so the knees clear the bars at every crank
    -- phase. With no nose, or none given, it is the manual's rider exactly.
    for _,row in ipairs({{.16,1},{-.12,1},{-.2,.5},{0,nil},{.3,.25}}) do
        local plain=MP.manual_rider(row[1],row[2])
        check(same(plain,MP.manual_rider(row[1],row[2],nil)) and same(plain,MP.manual_rider(row[1],row[2],0)),
            "no nose is the manual's rider: "..row[1])
    end
    for _,bad in ipairs({-.1,1.1,0/0,"x"}) do
        local r,why=MP.manual_rider(-.2,1,bad)
        check(r==nil and why=="the rider's nose is 0 to 1","a nose outside 0 to 1 is refused: "..tostring(bad).." "..tostring(why))
    end
    local up=MP.manual_rider(-.2,1,1)
    check(up.hip_offset[1]==0 and math.abs(up.hip_offset[2]-.08)<1e-12 and up.hip_offset[3]==0
        and math.abs(up.lean-(MP.STANCE.lean+.16))<1e-12 and up.standing==1,"all the way on the nose the hips go up, not forward")
    local half=MP.manual_rider(-.2,1,.5)
    check(math.abs(half.hip_offset[2]-.04)<1e-12 and math.abs(half.hip_offset[3]-.12)<1e-12,"half way, half of each")
    check(same(MP.manual_rider(.16,1,1),MP.manual_rider(.16,1,0)),"a back shift takes no part of the nose")
    -- Over the bars, Ride's rider_over: none, or none given, is up over them; all the way over, the hips go
    -- forward .8 and up .6 of the shift; with no nose, or a back shift, it takes no part.
    check(same(up,MP.manual_rider(-.2,1,1,nil)) and same(up,MP.manual_rider(-.2,1,1,0)),"no over is hips up over the bars")
    for _,bad in ipairs({-.1,1.1,0/0,"x"}) do
        local r,why=MP.manual_rider(-.2,1,1,bad)
        check(r==nil and why=="the rider's over is 0 to 1","an over outside 0 to 1 is refused: "..tostring(bad).." "..tostring(why))
    end
    local over=MP.manual_rider(-.2,1,1,1)
    check(over.hip_offset[1]==0 and math.abs(over.hip_offset[2]-.12)<1e-12 and math.abs(over.hip_offset[3]-.16)<1e-12
        and math.abs(over.lean-(MP.STANCE.lean+.16))<1e-12 and over.standing==1,"all the way over the bars the hips go forward .8 and up .6 of the shift")
    local part=MP.manual_rider(-.2,1,1,.5)
    check(math.abs(part.hip_offset[2]-.10)<1e-12 and math.abs(part.hip_offset[3]-.08)<1e-12,"half way over, half way between")
    check(same(MP.manual_rider(-.2,1,0,1),MP.manual_rider(-.2,1)) and same(MP.manual_rider(.16,1,1,1),MP.manual_rider(.16,1)),
        "with no nose, or a back shift, over takes no part")
    -- Each forward shift on the bike pitched nose down as far as it holds it (the weight's offset behind the front
    -- contact is .8196 cos(pitch + 51 degrees), scaled bike), at 24 crank phases: the hands on the grips, the feet on
    -- the pedals, no limb out of reach, and the knees, thighs and shins at least 9 cm off the bar line (grip to grip,
    -- less the bar's radius), the torso at least 30 cm. Drawn toward the bars instead, the knees met them: 6 mm
    -- into the bar at a .10 shift, 2 mm at .12.
    local function segment(p1,q1,p2,q2)
        local d1,d2,r=sub(q1,p1),sub(q2,p2),sub(p1,p2)
        local function dot(a,b) return a[1]*b[1]+a[2]*b[2]+a[3]*b[3] end
        local a,e,f=dot(d1,d1),dot(d2,d2),dot(d2,r)
        local s,t
        if a<=1e-12 then s=0;t=math.clamp(f/e,0,1)
        else
            local c=dot(d1,r)
            local b=dot(d1,d2)
            local den=a*e-b*b
            s=den~=0 and math.clamp((b*f-c*e)/den,0,1) or 0
            t=(b*s+f)/e
            if t<0 then t=0;s=math.clamp(-c/a,0,1) elseif t>1 then t=1;s=math.clamp((b-c)/a,0,1) end
        end
        return distance(add(p1,{d1[1]*s,d1[2]*s,d1[3]*s}),add(p2,{d2[1]*t,d2[2]*t,d2[3]*t}))
    end
    local bar_radius=.055*G.scale
    local legs,torso,palm_miss,ankle_miss=math.huge,math.huge,0,0
    for _,f in ipairs({.06,.10,.12,.13,.15,.18,.20,.22,.23,.25,.27,.30}) do
        local degrees=math.deg(math.acos(f/.8196))-51
        local a=math.rad(degrees)
        local bike={root={0,.3,0},rotation={math.sin(a/2),0,0,math.cos(a/2)}}
        local function bike_local(p) return Q.turn(Q.conjugate(bike.rotation),sub(p,bike.root)) end
        for phase=0,23 do
            local out,why=MP.compose({bike=bike,articulation={crank_phase=phase/24*2*math.pi,steer=0},rider=MP.manual_rider(-f,1,1)})
            check(out~=nil,"a nose manual's rider composes: "..tostring(why))
            check(MP.validate_pose(out.pose),"and keeps the joint contract")
            for i,name in ipairs({"left_arm","right_arm"}) do
                local side=i==1 and 1 or -1
                local planned=out.planned[name]
                local palm=add(planned.tip,Q.turn(planned.tip_rotation,{C.palm_reach,0,side*(C.grip_radius+C.palm_gap)}))
                palm_miss=math.max(palm_miss,distance(palm,out.targets.grips[i]))
                check(not out.diagnostics.limbs[name].clamped,"the "..name.." reaches its grip")
            end
            for i,name in ipairs({"left_leg","right_leg"}) do
                ankle_miss=math.max(ankle_miss,distance(out.planned[name].tip,out.targets.ankles[i]))
                check(not out.diagnostics.limbs[name].clamped,"the "..name.." reaches its pedal")
                local p=out.planned[name]
                local hip,knee,ankle=bike_local(p.root),bike_local(p.middle),bike_local(p.tip)
                legs=math.min(legs,segment(knee,knee,G.right_grip,G.left_grip)-bar_radius,
                    segment(hip,knee,G.right_grip,G.left_grip)-bar_radius,segment(knee,ankle,G.right_grip,G.left_grip)-bar_radius)
            end
            local shoulders=bike_local({(out.planned.left_arm.root[1]+out.planned.right_arm.root[1])/2,
                (out.planned.left_arm.root[2]+out.planned.right_arm.root[2])/2,(out.planned.left_arm.root[3]+out.planned.right_arm.root[3])/2})
            torso=math.min(torso,segment(bike_local(out.targets.hips),shoulders,G.right_grip,G.left_grip)-bar_radius)
        end
    end
    check(palm_miss<=1e-4 and ankle_miss<=1e-4,string.format("the hands hold their grips and the feet their pedals: %.6f %.6f",palm_miss,ankle_miss))
    check(legs>=.09,string.format("the knees, thighs and shins stay %.3f off the bars at every hold and crank phase",legs))
    check(torso>=.3,string.format("and the torso %.3f",torso))
    -- All the way over the bars, as Ride draws a held nose manual once the cranks are level (either level, bike
    -- geometry's pedals): at every hold the hips travel along the ground as far as the physics moves the weight,
    -- to 1.2 cm where the physics holds the bike 20 to 36 degrees down (forces.lua nose_low .23 at 23, nose_high
    -- .13 at 30), rising with the weight as it goes over (1.6 cm at 30 degrees, 6.7 at 21), with the hands on the
    -- grips, the feet on the pedals, the knees, thighs and shins 7.5 cm off the bars (measured 7.9 at the .30 m
    -- hold, 8.5 or more to .25) and the torso 30 cm. Drawn up over the bars instead, they did not go forward at all.
    local level=math.atan2(G.pedals[1][2]-G.bottom_bracket[2],G.pedals[1][3]-G.bottom_bracket[3])
    local along,height,over_legs,over_torso,over_miss,over_at=0,0,math.huge,math.huge,0,nil
    for _,f in ipairs({.04,.06,.10,.12,.13,.15,.18,.20,.22,.23,.25,.27,.30}) do
        local degrees=math.deg(math.acos(f/.8196))-51
        local a=math.rad(degrees)
        local bike={root={0,.3,0},rotation={math.sin(a/2),0,0,math.cos(a/2)}}
        local function bike_local(p) return Q.turn(Q.conjugate(bike.rotation),sub(p,bike.root)) end
        for _,phase in ipairs({level,level+math.pi}) do
            local articulation={crank_phase=phase,steer=0}
            local out,why=MP.compose({bike=bike,articulation=articulation,rider=MP.manual_rider(-f,1,1,1)})
            check(out~=nil and MP.validate_pose(out.pose),"a rider over the bars composes and keeps the joint contract: "..tostring(why))
            local still=MP.compose({bike=bike,articulation=articulation})
            if degrees>=20 and degrees<=36 then
                along=math.max(along,math.abs(out.targets.hips[3]-still.targets.hips[3]-f))
                height=math.max(height,math.abs(out.targets.hips[2]-still.targets.hips[2]))
            end
            for i,name in ipairs({"left_arm","right_arm"}) do
                local side=i==1 and 1 or -1
                local planned=out.planned[name]
                local palm=add(planned.tip,Q.turn(planned.tip_rotation,{C.palm_reach,0,side*(C.grip_radius+C.palm_gap)}))
                over_miss=math.max(over_miss,distance(palm,out.targets.grips[i]))
                check(not out.diagnostics.limbs[name].clamped,"over the bars the "..name.." reaches its grip")
            end
            for i,name in ipairs({"left_leg","right_leg"}) do
                local p=out.planned[name]
                over_miss=math.max(over_miss,distance(p.tip,out.targets.ankles[i]))
                check(not out.diagnostics.limbs[name].clamped,"over the bars the "..name.." reaches its pedal")
                local hip,knee,ankle=bike_local(p.root),bike_local(p.middle),bike_local(p.tip)
                local clear=math.min(segment(knee,knee,G.right_grip,G.left_grip)-bar_radius,
                    segment(hip,knee,G.right_grip,G.left_grip)-bar_radius,segment(knee,ankle,G.right_grip,G.left_grip)-bar_radius)
                if clear<over_legs then over_legs,over_at=clear,string.format("%.2f m at %.1f degrees, crank %.3f",f,degrees,phase) end
            end
            local shoulders=bike_local({(out.planned.left_arm.root[1]+out.planned.right_arm.root[1])/2,
                (out.planned.left_arm.root[2]+out.planned.right_arm.root[2])/2,(out.planned.left_arm.root[3]+out.planned.right_arm.root[3])/2})
            over_torso=math.min(over_torso,segment(bike_local(out.targets.hips),shoulders,G.right_grip,G.left_grip)-bar_radius)
        end
    end
    check(along<=.012,string.format("over the bars the hips travel along the ground to %.4f of the physics' shift",along))
    check(height<=.07,string.format("rising at most %.4f",height))
    check(over_miss<=1e-4,string.format("over the bars the hands hold their grips and the feet their pedals: %.6f",over_miss))
    check(over_legs>=.075,string.format("over the bars at level cranks the knees, thighs and shins stay %.3f off the bars (%s)",over_legs,tostring(over_at)))
    check(over_torso>=.3,string.format("and the torso %.3f",over_torso))
    print(string.format("MEASURE over the bars: along the ground to %.4f of the shift, height to %.4f, knees %.3f, torso %.3f",
        along,height,over_legs,over_torso))

    -- The bars at the walk's full lock (forces.lua walk_lock, 32 degrees), either way, seated on a level bike at 24
    -- crank phases: both hands hold their grips with no arm stretched, the near hand, whose wrist is at its bend limit
    -- there, turns no more than 8 degrees short of its grip, and the knees, thighs and shins keep 5 cm off the bar line
    -- (7.4 cm at the old full lock, .4 rad). Against the bike's own mesh the knee joint is 12 cm from the bars there.
    local walk=require("./forces").tuning().walk_lock
    local level={root={0,.3,0},rotation={0,0,0,1}}
    local function level_local(p) return sub(p,level.root) end
    local short,reach_miss,bar_legs,clamped=0,0,math.huge,false
    for _,steer in ipairs({walk,-walk}) do
        for phase=0,23 do
            local out,why=MP.compose({bike=level,articulation={crank_phase=phase/24*2*math.pi,steer=steer}})
            check(out~=nil,"the rider composes with the bars at the walk's lock: "..tostring(why))
            local grips={level_local(out.targets.grips[1]),level_local(out.targets.grips[2])}
            for i,name in ipairs({"left_arm","right_arm"}) do
                local side=i==1 and 1 or -1
                local planned=out.planned[name]
                local palm=add(planned.tip,Q.turn(planned.tip_rotation,{C.palm_reach,0,side*(C.grip_radius+C.palm_gap)}))
                reach_miss=math.max(reach_miss,distance(palm,out.targets.grips[i]))
                clamped=clamped or out.diagnostics.limbs[name].clamped
                local a,b=planned.tip_rotation,out.targets.hands[i]
                short=math.max(short,math.deg(2*math.acos(math.min(1,math.abs(a[1]*b[1]+a[2]*b[2]+a[3]*b[3]+a[4]*b[4])))))
            end
            for _,name in ipairs({"left_leg","right_leg"}) do
                local p=out.planned[name]
                local hip,knee,ankle=level_local(p.root),level_local(p.middle),level_local(p.tip)
                bar_legs=math.min(bar_legs,segment(hip,knee,grips[1],grips[2])-bar_radius,segment(knee,ankle,grips[1],grips[2])-bar_radius)
            end
        end
    end
    check(not clamped and reach_miss<=1e-4,string.format("at the walk's lock both hands hold their grips: %.6f",reach_miss))
    check(short<=8,string.format("the near hand turns %.1f degrees short of its grip",short))
    check(bar_legs>=.05,string.format("the knees, thighs and shins stay %.3f off the bars",bar_legs))

    -- A foot letting go does not move the hips. The knee floor raised the hips for the held share of a foot
    -- measured at the ankle on its way to the tuck: the further the ankle went the more its knee folded and the
    -- less of it was held, so the raise rose from nothing at release .5 to 3.9 cm near .55 and back to nothing at 1
    -- (on a16f35c5, crank .38, the right foot), and the trick's release ramp, sampled every 1/60 s, lands one
    -- tick on that hump. Seated with the feet on the pedals the 50 degree floor never binds (every crank phase
    -- in steps of .02 rad, steer -.6 to .6), so the hips stay where they are at every release, in every channel,
    -- at 48 crank phases and three steers.
    local still,still_at=0,"none"
    local channels={{"left foot",{"release_left_foot"}},{"right foot",{"release_right_foot"}},
        {"tail",{"release_left_foot","release_right_foot","tailwhip_release"}},{"left hand",{"release_left_hand"}},
        {"bars",{"release_left_hand","release_right_hand","barspin_release"}}}
    for _,channel in ipairs(channels) do
        for phase=0,47 do
            for _,steer in ipairs({-.3,0,.3}) do
                local first
                for r=0,50 do
                    local a={crank_phase=phase/48*2*math.pi,steer=steer}
                    for _,field in ipairs(channel[2]) do a[field]=r/50 end
                    local out=MP.compose({bike=level,articulation=a})
                    first=first or out.targets.hips
                    local moved=distance(out.targets.hips,first)
                    if moved>still then
                        still,still_at=moved,string.format("%s at crank %d/48, steer %.1f, release %.2f",channel[1],phase,steer,r/50)
                    end
                end
            end
        end
    end
    check(still<=1e-9,string.format("a hand or foot letting go leaves the hips where they are: %.4f m (%s)",still,still_at))
    -- Where the floor does bind, a folded knee asked for (1.2 rad), its raise goes with the held share: all of it
    -- with both feet on the pedals, none with both let go, in proportion between. Measured on a16f35c5 with both
    -- feet on the pedals at crank .3927: 8.734 cm.
    local folded={min_knee=1.2}
    local held=MP.compose({bike=bike,articulation={crank_phase=math.pi/8,steer=0}},folded).diagnostics.knee_raise
    check(math.abs(held-.08734075366274063)<1e-9,string.format("with both feet on the pedals the floor raises the hips as it did: %.6f m",held))
    local share=0
    for r=0,20 do
        local a={crank_phase=math.pi/8,steer=0,release_left_foot=r/20,release_right_foot=r/20}
        local raise=MP.compose({bike=bike,articulation=a},folded).diagnostics.knee_raise
        share=math.max(share,math.abs(raise-(1-r/20)*held))
    end
    check(share<=1e-9,string.format("the raise goes with the held share of the feet: %.2e m off",share))

    -- Round seventeen: the Crankflip (both feet to 'hover' while the drawn cranks turn once back) and the Suicide No
    -- Hander (both hands to 'behind'), tick by tick through the real poser, the releases driven by the contract's
    -- curves. The Crankflip uses the adapter's turn and foot targets through the turn and its 2 to 4 step re-grip.
    -- The no hander enters in .19 s and recovers in .14 s, on the smoothstep of each (or its smoothstep),
    -- tapped (back on the step after the entry ends, as OneHand recovers) or held 6 steps. Each run is measured as
    -- one_hander_integration_tests measures the built tricks (the hips and no joint's place out and back on one tick
    -- more than 1 mm, no joint turned back more than 2 degrees), and by stand-ins for the parts: a foot is its ankle to
    -- a toe 15 cm on (5 cm round), a crank arm the bottom bracket to its spindle (2 cm), a pedal its spindle (6 cm),
    -- a forearm 4.5 cm, the torso the hips to the chest (45) to the neck (101) 13 cm, a thigh 12 and a shin 10 with the
    -- forearm, two thighs 14 and two shins 10 apart. A hand or foot moves no faster a tick than the old One Footer's
    -- ankle does through the same measure.
    local cases=7
    local function case(run) cases+=1;run() end
    local PI=math.pi
    local G=require("./bike_geometry")
    local function smooth(t) return t*t*(3-2*t) end
    local function v3(p) if typeof(p)=="vector" then return {p.x,p.y,p.z} end return {p[1],p[2],p[3]} end
    local function sub(a,b) return {a[1]-b[1],a[2]-b[2],a[3]-b[3]} end
    local function add(a,b) return {a[1]+b[1],a[2]+b[2],a[3]+b[3]} end
    local function dot(a,b) return a[1]*b[1]+a[2]*b[2]+a[3]*b[3] end
    local function len(a) return math.sqrt(dot(a,a)) end
    local function lerp(a,b,t) return {a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t,a[3]+(b[3]-a[3])*t} end
    local function qmul(a,b)
        return {a[4]*b[1]+a[1]*b[4]+a[2]*b[3]-a[3]*b[2],a[4]*b[2]-a[1]*b[3]+a[2]*b[4]+a[3]*b[1],
            a[4]*b[3]+a[1]*b[2]-a[2]*b[1]+a[3]*b[4],a[4]*b[4]-a[1]*b[1]-a[2]*b[2]-a[3]*b[3]}
    end
    local function qturn(q,p)
        local t=qmul(qmul(q,{p[1],p[2],p[3],0}),{-q[1],-q[2],-q[3],q[4]})
        return {t[1],t[2],t[3]}
    end
    local function rotation_step(a,b) -- the rotation from a to b as axis times angle
        local d=qmul(b,{-a[1],-a[2],-a[3],a[4]})
        if d[4]<0 then d={-d[1],-d[2],-d[3],-d[4]} end
        local s=math.sqrt(d[1]^2+d[2]^2+d[3]^2)
        if s<1e-12 then return {0,0,0} end
        local angle=2*math.atan2(s,d[4])
        return {d[1]/s*angle,d[2]/s*angle,d[3]/s*angle}
    end
    local function reversal(d1,d2)
        if dot(d1,d2)>=0 then return 0 end
        return math.sqrt(math.min(dot(d1,d1),dot(d2,d2)))
    end
    -- one_hander_integration_tests' fresh_reversal: a turn back sized against the turn already under way.
    local function fresh_reversal(d0,d1,d2)
        if dot(d1,d2)>=0 then return 0 end
        local n1,n2=dot(d1,d1),dot(d2,d2)
        if n2<9*n1 then return math.sqrt(math.min(n1,n2)) end
        local d=sub(d1,d0)
        return math.sqrt(math.min(dot(d,d),n2))
    end
    -- The closest two segments come (Ericson's segment-segment distance).
    local function apart(p1,p2,q1,q2)
        local d1,d2,r=sub(p2,p1),sub(q2,q1),sub(p1,q1)
        local a,e,f=dot(d1,d1),dot(d2,d2),dot(d2,r)
        local s,t
        if a<=1e-12 and e<=1e-12 then return len(r) end
        if a<=1e-12 then s,t=0,math.clamp(f/e,0,1)
        else
            local c=dot(d1,r)
            if e<=1e-12 then t,s=0,math.clamp(-c/a,0,1)
            else
                local b=dot(d1,d2)
                local den=a*e-b*b
                s=den~=0 and math.clamp((b*f-c*e)/den,0,1) or 0
                t=(b*s+f)/e
                if t<0 then t,s=0,math.clamp(-c/a,0,1) elseif t>1 then t,s=1,math.clamp((b-c)/a,0,1) end
            end
        end
        return len(sub(lerp(p1,p2,s),lerp(q1,q2,t)))
    end
    local STEP,LEVEL=1/60,-.908 -- ride_runtime's crank_level: the cranks level, left foot forward, as the air holds them
    local function rest(phase,n,frames) for _=1,n do frames[#frames+1]={crank_phase=phase} end return frames end
    local function crankflip(phase,regrip)
        local frames=rest(phase,3,{})
        local channels=require("./trick_adapter").channels
        local model=channels.Model
        local bar=model.new(true)
        local function advance(c,request)
            return assert(model.advance(c,STEP,false,request or "none",true,channels.crank_seconds,true,
                regrip*channels.catch_blend/4,channels.crank_foot_ramp))
        end
        local crank=advance(advance(model.new(true)),"left")
        for k=1,18+regrip do
            crank=advance(crank)
            local target=model.target(bar,nil,nil,nil,crank)
            frames[#frames+1]={crank_phase=phase,crankflip=target.crankflip,
                release_left_foot=target.release_left_foot,release_right_foot=target.release_right_foot,
                left_foot_target=target.left_foot_target,right_foot_target=target.right_foot_target}
        end
        return rest(phase,4,frames)
    end
    local function no_hander(phase,hold,curve)
        local function at(r) return {crank_phase=phase,release_left_hand=r,release_right_hand=r,
            left_hand_target=r>0 and "behind" or nil,right_hand_target=r>0 and "behind" or nil} end
        local frames=rest(phase,3,{})
        local k,p=0,0
        repeat k+=1;p=math.min(1,k*STEP/.19);frames[#frames+1]=at(curve(smooth(p))) until p>=1
        for _=1,hold do frames[#frames+1]=at(1) end
        k,p=0,0
        repeat k+=1;p=math.min(1,k*STEP/.14);frames[#frames+1]=at(curve(1-smooth(p))) until p>=1
        return rest(phase,4,frames)
    end
    local function one_footer(phase) -- The former fast entry, kept as a reference limit for the upper body and Invert.
        local frames=rest(phase,3,{})
        local k,p=0,0
        repeat k+=1;p=math.min(1,k*STEP/.18);frames[#frames+1]={crank_phase=phase,release_left_foot=math.min(1,p/.15)} until p>=1
        for _=1,6 do frames[#frames+1]={crank_phase=phase,release_left_foot=1} end
        k,p=0,0
        repeat k+=1;p=math.min(1,k*STEP/.12);frames[#frames+1]={crank_phase=phase,release_left_foot=1-smooth(p)} until p>=1
        return rest(phase,4,frames)
    end
    local api={skater={pose=function(_,weight)
        if weight==MP.PROBE_WEIGHT then error("a joint's place has a position, a rotation or both",0) end
        return true
    end}}
    local origin={root={0,0,0},rotation={0,0,0,1}}
    local function measure(name,frames)
        local poser=MP.new(api)
        check(poser:mount(0).ok==true,name..": the poser mounts")
        local rows={}
        local w={wrist=0,ankle=0,return_step=0,hips_step=0,clamped=0,foot_other=math.huge,foot_own=math.huge,foot_off=math.huge,legs=math.huge,
            arm_torso=math.huge,arm_leg=math.huge,hips=0,position=0,rotation=0,at="none"}
        for i,a in ipairs(frames) do
            local out=poser:tick(10+i*STEP,{bike=origin,articulation=a})
            check(out.ok==true and out.plan~=nil,name..": the pose is sent: "..tostring(out.reason))
            local plan=MP.compose({bike=origin,articulation=a})
            local P,T=plan.planned,plan.targets
            local joints={}
            for id,e in out.plan.pose do
                local p=e.place
                joints[id]={position=p.position and v3(p.position) or nil,rotation=p.rotation and {p.rotation[1],p.rotation[2],p.rotation[3],p.rotation[4]} or nil}
            end
            local row={hips=v3(out.plan.targets.hips),joints=joints,wrists={v3(T.wrists[1]),v3(T.wrists[2])},ankles={v3(T.ankles[1]),v3(T.ankles[2])}}
            rows[i]=row
            for _,limb in ipairs({"left_arm","right_arm","left_leg","right_leg"}) do
                if plan.diagnostics.limbs[limb].clamped then w.clamped+=1 end
            end
            local hips,chest,neck=v3(T.hips),P.torso[45].position,P.torso[101].position
            for _,arm in ipairs({"left_arm","right_arm"}) do
                local A=P[arm]
                w.arm_torso=math.min(w.arm_torso,apart(A.middle,A.tip,hips,chest)-.13-.045,apart(A.middle,A.tip,chest,neck)-.13-.045)
                for _,leg in ipairs({"left_leg","right_leg"}) do
                    local L=P[leg]
                    w.arm_leg=math.min(w.arm_leg,apart(A.middle,A.tip,L.root,L.middle)-.12,apart(A.middle,A.tip,L.middle,L.tip)-.10)
                end
            end
            w.legs=math.min(w.legs,apart(P.left_leg.root,P.left_leg.middle,P.right_leg.root,P.right_leg.middle)-.14,
                apart(P.left_leg.middle,P.left_leg.tip,P.right_leg.middle,P.right_leg.tip)-.10)
            local turning=(a.crankflip or 0)~=0
            for k,leg in ipairs({"left_leg","right_leg"}) do
                local L=P[leg]
                local toe=add(L.tip,qturn(L.tip_rotation,{.15,0,0}))
                for s=1,2 do
                    local spindle=v3(T.spindles[s])
                    local clear=math.min(apart(L.tip,toe,G.bottom_bracket,spindle)-.02-.05,apart(L.tip,toe,spindle,spindle)-.06-.05)
                    -- The other pedal and arm at every step; its own while the cranks turn, from when the foot is
                    -- more than half off it (the turn's third step: the first two still stand it on the pedal).
                    if s~=k then w.foot_other=math.min(w.foot_other,clear)
                    elseif turning and T.releases[k+2]>.5 then
                        w.foot_own=math.min(w.foot_own,clear)
                        -- And once it is all the way off, standing on 'hover'.
                        if T.releases[k+2]>=1 then w.foot_off=math.min(w.foot_off,clear) end
                    end
                end
            end
            if i>1 then
                local before=rows[i-1]
                for s=1,2 do
                    w.wrist=math.max(w.wrist,len(sub(row.wrists[s],before.wrists[s])))
                    local step=len(sub(row.ankles[s],before.ankles[s]))
                    w.ankle=math.max(w.ankle,step)
                    local release=s==1 and "release_left_foot" or "release_right_foot"
                    if (a[release] or 0)<(frames[i-1][release] or 0) then
                        w.return_step=math.max(w.return_step,step)
                    end
                end
                w.hips_step=math.max(w.hips_step,len(sub(row.hips,before.hips)))
            end
        end
        for i=2,#rows-1 do
            local a,b,c=rows[i-1],rows[i],rows[i+1]
            w.hips=math.max(w.hips,reversal(sub(b.hips,a.hips),sub(c.hips,b.hips)))
            for id,e in b.joints do
                local ea,ec=a.joints[id],c.joints[id]
                if ea and ec and e.position and ea.position and ec.position then
                    w.position=math.max(w.position,reversal(sub(e.position,ea.position),sub(ec.position,e.position)))
                end
                if ea and ec and e.rotation and ea.rotation and ec.rotation then
                    local ez=i>2 and rows[i-2].joints[id] or nil
                    local d0=ez and ez.rotation and rotation_step(ez.rotation,ea.rotation) or {0,0,0}
                    local r=fresh_reversal(d0,rotation_step(ea.rotation,e.rotation),rotation_step(e.rotation,ec.rotation))
                    if r>w.rotation then w.rotation,w.at=r,string.format("joint %d, row %d",id,i) end
                end
            end
        end
        check(w.hips<=.001,string.format("%s: the hips never go out and back on one tick: %.4f m",name,w.hips))
        check(w.position<=.001,string.format("%s: no joint's place goes out and back on one tick: %.4f m",name,w.position))
        check(w.rotation<=math.rad(2),string.format("%s: no joint turns out and back on one tick: %.2f degrees at %s",name,math.deg(w.rotation),w.at))
        check(w.clamped==0,name..": every hand and foot is within its limb's reach on every tick, none bent short")
        check(w.legs>0,string.format("%s: the legs stay apart: %.1f cm",name,w.legs*100))
        return w
    end
    local built=measure("the old One Footer",one_footer(LEVEL))
    local fastest=built.ankle
    check(fastest>.3 and fastest<.35,string.format("the old One Footer's ankle goes at most %.1f cm a tick",fastest*100))
    case(function() -- The Crankflip from start phases all round the crank circle, each re-grip.
        local worst={rotation=0,ankle=0,wrist=0,own=math.huge,other=math.huge}
        for k=0,12 do
            local phase=k<12 and k*PI/6 or LEVEL
            for _,regrip in ipairs({2,3,4}) do
                local name=string.format("Crankflip from crank %.2f, a %d-step re-grip",phase,regrip)
                local w=measure(name,crankflip(phase,regrip))
                check(w.return_step>0 and w.return_step<.095,string.format("%s: an ankle moves %.1f cm in one return tick",name,w.return_step*100))
                check(w.foot_other>0,string.format("%s: each foot clears the other pedal and crank arm: %.1f cm",name,w.foot_other*100))
                check(w.foot_own>0 and w.foot_own<math.huge,string.format("%s: and its own as they turn: %.1f cm",name,w.foot_own*100))
                -- The place 'hover' is authored for (mounted_pose.lua MP.POSE_TARGETS.foot.hover): 7.3 cm off its own
                -- pedal and arm at the least once a foot is all the way off, 2.7 from half off, over every start
                -- phase and re-grip here. The ankle 4 cm nearer the frame gave 3.6 and 0.8, and 2 cm lower 6.9 and 2.2
                -- (round 17's tricks review, mutants P8 and P13), and both passed while only a clearance above 0 was held.
                check(w.foot_off>=.07 and w.foot_own>=.025,string.format("%s: 'hover' keeps the feet off their own pedals: %.2f cm all off, %.2f from half",
                    name,w.foot_off*100,w.foot_own*100))
                check(w.ankle<.12,string.format("%s: an ankle goes %.1f cm a tick",name,w.ankle*100))
                check(w.wrist<1e-6 and w.hips_step<=.001,name..": the hands stay on the grips and the hips still")
                worst.rotation=math.max(worst.rotation,w.rotation);worst.ankle=math.max(worst.ankle,w.ankle)
                worst.own=math.min(worst.own,w.foot_own);worst.other=math.min(worst.other,w.foot_other)
            end
        end
        print(string.format("Crankflip: turn back %.2f degrees, ankle %.1f cm a tick, feet %.1f cm off their own pedals and %.1f off the others",
            math.deg(worst.rotation),worst.ankle*100,worst.own*100,worst.other*100))
    end)
    case(function() -- The Suicide No Hander tapped and held, from the level cranks and round the circle.
        local curves={["the smoothstep of time"]=function(x) return x end,["that smoothstep's smoothstep"]=function(x) return smooth(x) end}
        local worst={rotation=0,wrist=0,torso=math.huge,thigh=math.huge}
        for label,curve in curves do
            for _,phase in ipairs({LEVEL,0,PI/2,PI,3*PI/2}) do
                for _,hold in ipairs({0,6}) do
                    local name=string.format("Suicide No Hander, release %s, crank %.2f, %s",label,phase,hold==0 and "tapped" or "held")
                    local w=measure(name,no_hander(phase,hold,curve))
                    check(w.arm_torso>0,string.format("%s: the forearms clear the torso: %.1f cm",name,w.arm_torso*100))
                    check(w.arm_leg>0,string.format("%s: and the thighs and shins: %.1f cm",name,w.arm_leg*100))
                    check(w.wrist<=fastest,string.format("%s: a wrist goes %.1f cm a tick, the One Footer's ankle %.1f",name,w.wrist*100,fastest*100))
                    check(w.hips_step<=.001,string.format("%s: the arms reach behind with the hips still: %.4f m a tick",name,w.hips_step))
                    check(w.ankle<1e-6,name..": the feet stay on the pedals")
                    worst.rotation=math.max(worst.rotation,w.rotation);worst.wrist=math.max(worst.wrist,w.wrist)
                    worst.torso=math.min(worst.torso,w.arm_torso);worst.thigh=math.min(worst.thigh,w.arm_leg)
                end
            end
        end
        print(string.format("Suicide No Hander: turn back %.2f degrees, wrist %.1f cm a tick, forearms %.1f cm off the torso and %.1f off the legs",
            math.deg(worst.rotation),worst.wrist*100,worst.torso*100,worst.thigh*100))
    end)
    -- Part I: the Invert, the whole drawn bike and the rider rolled together by INVERT_ROLL = pi/2 times the pose's
    -- phase about the rider's hips (bike_visual V.TRICK_ROLL_PIVOT), the physics body upright. The frame goes through
    -- V.trick_frame exactly as Core drives it: the poser's bike is {center_of_mass = com', rotation = q'} as a table
    -- of doubles from the body's position read out of its vector, and with no roll the body's very objects; the bike
    -- is drawn through Visual.from_sample from the same body and the same pose. The phases are the adapter's
    -- (trick_adapter OneHand.advance with INVERT's .19 s and .14 s, off the step grid on purpose): the entry the
    -- smoothstep of min(1, t / .19), the least hold of one step at full, the recovery 1 - smoothstep of min(1, t / .14),
    -- tapped (that one step) or held (21 steps: a pick on step 0 reaches full on 12 and is let go on 34, NEED's
    -- invert_let_go). Each run is judged against the same crank and steer with no roll, as the Invert study's skeptic
    -- did (invert\skeptic\invert_r_tests.lua, 304 of 304 passing): the hips and every joint's place at most 1 mm out
    -- and back on one tick, no joint turned back more than 2 degrees, nothing clamped, every clearance of the
    -- stand-ins above no worse than rest's by more than a millimetre, no drawn point lower than the lowest at rest, and
    -- the grips and pedals the rider holds where the bike is drawn.
    local Visual=require("./bike_visual")
    local INVERT_ROLL=PI/2
    local R=G.wheel_radius
    local function unit(a) local n=len(a) return {a[1]/n,a[2]/n,a[3]/n} end
    local function mul(a,k) return {a[1]*k,a[2]*k,a[3]*k} end
    local function qangle(a,b)
        local d=qmul(b,{-a[1],-a[2],-a[3],a[4]})
        return 2*math.atan2(math.sqrt(d[1]^2+d[2]^2+d[3]^2),math.abs(d[4]))
    end
    -- How far a point is outside a tyre: a disc of the wheel's radius 3 cm either side of its plane.
    local function tyre(p,c,n)
        local d=sub(p,c)
        local axial=dot(d,n)
        local radial=len(sub(d,mul(n,axial)))
        if radial<=R then return math.abs(axial)-.03 end
        return math.sqrt((radial-R)^2+math.max(0,math.abs(axial)-.03)^2)
    end
    local function rim(c,n) -- 24 points round a tyre's outside
        local a=math.abs(n[2])<.9 and {0,1,0} or {1,0,0}
        local u=unit(sub(a,mul(n,dot(a,n))))
        local w={n[2]*u[3]-n[3]*u[2],n[3]*u[1]-n[1]*u[3],n[1]*u[2]-n[2]*u[1]}
        local pts={}
        for k=0,23 do pts[#pts+1]=add(c,add(mul(u,R*math.cos(2*PI*k/24)),mul(w,R*math.sin(2*PI*k/24)))) end
        return pts
    end
    local AXIS,SP=unit(G.steering_axis),G.steering_pivot
    local BIKE_POINTS={{"rear_hub",3,G.rear_axle},{"front_hub",4,G.front_axle},{"bottom_bracket",5,G.bottom_bracket},
        {"left_pedal",7,G.pedals[1]},{"right_pedal",8,G.pedals[2]},{"saddle",1,{0,MP.CONTACTS.seat_top,-.155}},
        {"saddle_rear",1,{0,MP.CONTACTS.seat_top-.02,-.27}},{"saddle_nose",1,{0,MP.CONTACTS.seat_top-.02,-.05}},
        {"head_top",1,add(SP,mul(AXIS,.05))},{"head_bottom",1,add(SP,mul(AXIS,-.10))},
        {"left_grip",6,G.left_grip},{"right_grip",6,G.right_grip},{"seat_cluster",1,{0,.60,-.15}}}
    local TUBES={{"top_tube","seat_cluster","head_top",.02},{"down_tube","bottom_bracket","head_bottom",.025},
        {"seat_tube","bottom_bracket","seat_cluster",.02},{"chain_stay","bottom_bracket","rear_hub",.015}}
    local function part_world(m,part,p)
        local o=G.part_origins[part] or {0,0,0}
        local x,y,z=p[1]-o[1],p[2]-o[2],p[3]-o[3]
        return {m[13]+m[1]*x+m[5]*y+m[9]*z,m[14]+m[2]*x+m[6]*y+m[10]*z,m[15]+m[3]*x+m[7]*y+m[11]*z}
    end
    -- The physics body: off the origin and turned about its up, so nothing is measured in a frame that happens to be
    -- the bike's. Its position is a vector, as the game's sample gives it, with numbers a single float holds exactly.
    local body={position=vector.create(12,3.5,-40),rotation={0,math.sin(.35),0,math.cos(.35)}}
    local function invert_phases(hold)
        local s={0,0,0}
        local k,p=0,0
        repeat k+=1;p=math.min(1,k*STEP/.19);s[#s+1]=smooth(p) until p>=1
        for _=1,hold do s[#s+1]=1 end
        k,p=0,0
        repeat k+=1;p=math.min(1,k*STEP/.14);s[#s+1]=1-smooth(p) until p>=1
        for _=1,4 do s[#s+1]=0 end
        return s
    end
    -- c: {sign, crank, crank_rate (rad a step), steer, steer_to (the bars swept from steer to it over the run)}
    local function invert_measure(c,phases)
        local poser=MP.new(api)
        check(poser:mount(0).ok==true,"the poser mounts")
        local rows,n={},#phases
        local w={wrist=0,ankle=0,hips_step=0,clamped=0,hips=0,position=0,rotation=0,at="none",turn=0,low=math.huge,low_rolled=math.huge,held=0,
            legs=math.huge,arm_torso=math.huge,arm_leg=math.huge,shin_frame=math.huge,thigh_saddle=math.huge,
            limb_wheel=math.huge,leg_wheel=math.huge,leg_bars=math.huge,torso_bars=math.huge,torso_wheel=math.huge}
        for i,s in ipairs(phases) do
            local crank=c.crank+(c.crank_rate or 0)*i
            local steer=c.steer_to and c.steer+(c.steer_to-c.steer)*(i-1)/(n-1) or c.steer
            -- Ride's pose: trick_roll only while it is not 0.
            local roll=c.sign*INVERT_ROLL*s
            local pose=Visual.neutral();pose.crank_phase,pose.steer,pose.trick_roll=crank,steer,roll~=0 and roll or nil
            -- Core's pose_step.
            local com,rotation=body.position,body.rotation
            if pose.trick_roll~=nil and pose.trick_roll~=0 then
                com,rotation=Visual.trick_frame({com.x,com.y,com.z},rotation,pose)
                check(com~=nil,"Core gets a drawn frame for the roll")
            end
            -- Re-pinned on purpose (round nineteen, R1-S1): Core sends Ride's trick_roll in the articulation
            -- (bike_runtime_core.lua pose_step), and the Invert's body is driven by it, so the rolled run sends it too.
            local input={bike={center_of_mass=com,rotation=rotation},articulation={crank_phase=crank,steer=steer~=0 and steer or nil,
                trick_roll=pose.trick_roll}}
            local out=poser:tick(10+i*STEP,input)
            check(out.ok==true and out.plan~=nil,"the pose is sent: "..tostring(out.reason))
            local plan=MP.compose(input)
            local P,T=plan.planned,plan.targets
            local m=Visual.from_sample(body,pose)
            check(m~=nil,"the bike is drawn")
            local B={}
            for _,e in ipairs(BIKE_POINTS) do B[e[1]]=part_world(m[e[2]],e[2],e[3]) end
            local wheels={{B.rear_hub,unit({m[3][1],m[3][2],m[3][3]})},{B.front_hub,unit({m[4][1],m[4][2],m[4][3]})}}
            -- The hands and feet stay on what is drawn.
            for k=1,2 do
                w.held=math.max(w.held,len(sub(B[k==1 and "left_grip" or "right_grip"],v3(T.grips[k]))),
                    len(sub(B[k==1 and "left_pedal" or "right_pedal"],v3(T.spindles[k]))))
            end
            local joints={}
            for id,e in out.plan.pose do
                local p=e.place
                joints[id]={position=p.position and v3(p.position) or nil,rotation=p.rotation and {p.rotation[1],p.rotation[2],p.rotation[3],p.rotation[4]} or nil}
            end
            local row={hips=v3(out.plan.targets.hips),joints=joints,wrists={v3(T.wrists[1]),v3(T.wrists[2])},ankles={v3(T.ankles[1]),v3(T.ankles[2])}}
            rows[i]=row
            for _,limb in ipairs({"left_arm","right_arm","left_leg","right_leg"}) do
                if plan.diagnostics.limbs[limb].clamped then w.clamped+=1 end
            end
            local hips,chest,neck=v3(T.hips),P.torso[45].position,P.torso[101].position
            local bars1,bars2=B.left_grip,B.right_grip
            for _,arm in ipairs({"left_arm","right_arm"}) do
                local A=P[arm]
                w.arm_torso=math.min(w.arm_torso,apart(A.middle,A.tip,hips,chest)-.13-.045,apart(A.middle,A.tip,chest,neck)-.13-.045)
                for _,leg in ipairs({"left_leg","right_leg"}) do
                    local L=P[leg]
                    w.arm_leg=math.min(w.arm_leg,apart(A.middle,A.tip,L.root,L.middle)-.12,apart(A.middle,A.tip,L.middle,L.tip)-.10)
                end
            end
            w.legs=math.min(w.legs,apart(P.left_leg.root,P.left_leg.middle,P.right_leg.root,P.right_leg.middle)-.14,
                apart(P.left_leg.middle,P.left_leg.tip,P.right_leg.middle,P.right_leg.tip)-.10)
            w.torso_bars=math.min(w.torso_bars,apart(hips,chest,bars1,bars2)-.13-.02,apart(chest,neck,bars1,bars2)-.13-.02)
            local seat=G.capsules[5]
            local sa,sb=part_world(m[1],1,seat.a),part_world(m[1],1,seat.b)
            -- Every drawn point: the rider's joints, a toe and the head's top, the bike's points and the tyres' rims.
            local drawn={hips,P.torso[42].position,chest,neck,P.torso[103].position,add(P.torso[103].position,qturn(P.torso[103].rotation,{.20,0,0}))}
            local segments={}
            for _,limb in ipairs({"left_arm","right_arm","left_leg","right_leg"}) do
                local L=P[limb]
                drawn[#drawn+1],drawn[#drawn+2],drawn[#drawn+3]=L.root,L.middle,L.tip
                if limb=="left_arm" or limb=="right_arm" then
                    segments[#segments+1]={L.middle,L.tip,.045};segments[#segments+1]={L.root,L.middle,.05}
                else
                    local toe=add(L.tip,qturn(L.tip_rotation,{.15,0,0}))
                    drawn[#drawn+1]=toe
                    segments[#segments+1]={L.root,L.middle,.075,true};segments[#segments+1]={L.middle,L.tip,.05,true};segments[#segments+1]={L.tip,toe,.05,true}
                    for _,tube in ipairs(TUBES) do
                        local a1,b1=B[tube[2]],B[tube[3]]
                        w.shin_frame=math.min(w.shin_frame,apart(L.middle,L.tip,a1,b1)-.05-tube[4],apart(L.tip,toe,a1,b1)-.05-tube[4])
                    end
                    w.thigh_saddle=math.min(w.thigh_saddle,apart(L.root,L.middle,sa,sb)-seat.radius-.075)
                    w.leg_bars=math.min(w.leg_bars,apart(L.root,L.middle,bars1,bars2)-.075-.02,apart(L.middle,L.tip,bars1,bars2)-.05-.02)
                end
            end
            for _,sg in ipairs(segments) do
                for k=0,8 do
                    local p=lerp(sg[1],sg[2],k/8)
                    for _,wh in ipairs(wheels) do
                        local t=tyre(p,wh[1],wh[2])-sg[3]
                        w.limb_wheel=math.min(w.limb_wheel,t)
                        if sg[4] then w.leg_wheel=math.min(w.leg_wheel,t) end
                    end
                end
            end
            for k=0,8 do
                local p=lerp(hips,chest,k/8)
                for _,wh in ipairs(wheels) do w.torso_wheel=math.min(w.torso_wheel,tyre(p,wh[1],wh[2])-.13) end
            end
            for _,p in B do drawn[#drawn+1]=p end
            for _,wh in ipairs(wheels) do for _,p in ipairs(rim(wh[1],wh[2])) do drawn[#drawn+1]=p end end
            for _,p in ipairs(drawn) do
                w.low=math.min(w.low,p[2])
                if s>0 then w.low_rolled=math.min(w.low_rolled,p[2]) end
            end
            if i>1 then
                local before=rows[i-1]
                for k=1,2 do
                    w.wrist=math.max(w.wrist,len(sub(row.wrists[k],before.wrists[k])))
                    w.ankle=math.max(w.ankle,len(sub(row.ankles[k],before.ankles[k])))
                end
                w.hips_step=math.max(w.hips_step,len(sub(row.hips,before.hips)))
                for id,e in row.joints do
                    local pe=before.joints[id]
                    if pe and pe.rotation and e.rotation then w.turn=math.max(w.turn,qangle(pe.rotation,e.rotation)) end
                end
            end
        end
        for i=2,#rows-1 do
            local a,b,cc=rows[i-1],rows[i],rows[i+1]
            w.hips=math.max(w.hips,reversal(sub(b.hips,a.hips),sub(cc.hips,b.hips)))
            for id,e in b.joints do
                local ea,ec=a.joints[id],cc.joints[id]
                if ea and ec and e.position and ea.position and ec.position then
                    w.position=math.max(w.position,reversal(sub(e.position,ea.position),sub(ec.position,e.position)))
                end
                if ea and ec and e.rotation and ea.rotation and ec.rotation then
                    local ez=i>2 and rows[i-2].joints[id] or nil
                    local d0=ez and ez.rotation and rotation_step(ez.rotation,ea.rotation) or {0,0,0}
                    local r=fresh_reversal(d0,rotation_step(ea.rotation,e.rotation),rotation_step(e.rotation,ec.rotation))
                    if r>w.rotation then w.rotation,w.at=r,string.format("joint %d, row %d",id,i) end
                end
            end
        end
        w.rows=rows
        return w
    end
    -- Re-pinned on purpose (round nineteen, R1-S1): the clearances judged against rest's are the bike's parts against
    -- the thighs and shins (the frame's tubes, the saddle, the bars, the tyres). The Invert's body brings the low
    -- forearm in toward the torso and the chest over toward the bars by design (the counter-roll and the arm poles),
    -- so the rider-against-rider and torso measures are printed, not held to rest's. The fixer's review: they are held
    -- to an absolute floor instead, as the No Hander's are above: the forearms clear the torso and the thighs and shins
    -- (the low arm's pole had gone down and in, and its forearm 1.71 cm into the torso and 1.81 into a leg).
    local CLEARANCES={"shin_frame","thigh_saddle","leg_wheel","leg_bars"}
    local PRINTED={"legs","arm_torso","arm_leg","limb_wheel","torso_bars","torso_wheel"}
    local invert_worst={hips=0,hips_off=0,position=0,rotation=0,moving=0,turn=0,wrist=0,ankle=0,low=math.huge,held=0,clear=math.huge,runs=0,printed={}}
    local function judge_invert(name,c,phases)
        local w=invert_measure(c,phases)
        local r=invert_measure(c,table.create(#phases,0))
        check(w.hips<=.001,string.format("%s: the hips never go out and back on one tick: %.4f m",name,w.hips))
        -- The pivot's reason: the hips stay where the unrolled run has them on every step. The out-and-back above is
        -- per tick and a smooth arc does not reverse inside one, so it misses a pivot off the hips: review-drawing's
        -- mutant with the pivot 1 cm low moved the hips 14 mm out over the roll and passed it (0.14 mm as built).
        local off=0
        for i,row in ipairs(w.rows) do off=math.max(off,len(sub(row.hips,r.rows[i].hips))) end
        check(off<=.001,string.format("%s: the hips are where the unrolled run has them on every step: %.4f m off",name,off))
        invert_worst.hips_off=math.max(invert_worst.hips_off,off)
        check(w.position<=.001,string.format("%s: no joint's place goes out and back on one tick: %.4f m",name,w.position))
        check(w.rotation<=math.rad(2),string.format("%s: no joint turns out and back on one tick: %.2f degrees at %s",name,math.deg(w.rotation),w.at))
        check(w.clamped==0 and r.clamped==0,name..": every hand and foot is within its limb's reach on every tick, none bent short")
        check(w.held<1e-9,string.format("%s: the hands and feet are on the drawn grips and pedals: %.2e m",name,w.held))
        check(w.low>=r.low-1e-6,string.format("%s: nothing is drawn lower than the lowest point at rest: %.4f m against %.4f",name,w.low,r.low))
        check(w.wrist<=fastest and w.ankle<=fastest,string.format("%s: a wrist goes %.1f and an ankle %.1f cm a tick, the One Footer's ankle %.1f",
            name,w.wrist*100,w.ankle*100,fastest*100))
        for _,k in ipairs(CLEARANCES) do
            check(w[k]>=r[k]-.001,string.format("%s: %s %.2f cm, %.2f at rest",name,k,w[k]*100,r[k]*100))
            invert_worst.clear=math.min(invert_worst.clear,w[k]-r[k])
        end
        for _,k in ipairs(PRINTED) do invert_worst.printed[k]=math.min(invert_worst.printed[k] or math.huge,w[k]-r[k]) end
        check(w.arm_torso>0,string.format("%s: the forearms clear the torso: %.2f cm",name,w.arm_torso*100))
        check(w.arm_leg>0,string.format("%s: and the thighs and shins: %.2f cm",name,w.arm_leg*100))
        invert_worst.arm_torso=math.min(invert_worst.arm_torso or math.huge,w.arm_torso)
        invert_worst.arm_leg=math.min(invert_worst.arm_leg or math.huge,w.arm_leg)
        local W=invert_worst
        W.runs+=1;W.hips=math.max(W.hips,w.hips);W.position=math.max(W.position,w.position);W.turn=math.max(W.turn,w.turn)
        if c.crank_rate or c.steer_to then W.moving=math.max(W.moving,w.rotation) else W.rotation=math.max(W.rotation,w.rotation) end
        W.wrist=math.max(W.wrist,w.wrist);W.ankle=math.max(W.ankle,w.ankle);W.low=math.min(W.low,w.low_rolled-r.low);W.held=math.max(W.held,w.held)
        return w,r
    end
    local tapped,held=invert_phases(1),invert_phases(21)
    case(function() -- The Invert at eight crank phases, the drawn steer the air allows, both sides, tapped and held.
        check(#tapped==3+12+1+9+4 and tapped[15]==1 and tapped[16]==1 and tapped[17]<1,"the tap holds one step at full")
        for _,sign in ipairs({1,-1}) do
            for k=0,7 do
                for _,steer in ipairs({0,.30,-.30,.56,-.56}) do
                    local c={sign=sign,crank=LEVEL+k*PI/4,steer=steer}
                    for label,phases in {tapped=tapped,held=held} do
                        judge_invert(string.format("Invert %s, roll %+d, crank %.2f, steer %.2f",label,sign,c.crank,steer),c,phases)
                    end
                end
            end
        end
    end)
    case(function() -- And with the cranks pedalled through it (0.128 rad a step) or the bars swept from lock to lock.
        for _,sign in ipairs({1,-1}) do
            for k=0,3 do
                for _,c in ipairs({{crank_rate=.128,steer=0},{crank_rate=-.128,steer=0},{steer=.56,steer_to=-.56},{steer=-.56,steer_to=.56}}) do
                    c.sign,c.crank=sign,LEVEL+k*PI/2
                    for label,phases in {tapped=tapped,held=held} do
                        judge_invert(string.format("Invert %s, roll %+d, crank %.2f, %s",label,sign,c.crank,
                            c.crank_rate and string.format("pedalled %.3f a step",c.crank_rate) or string.format("bars %.2f to %.2f",c.steer,c.steer_to)),c,phases)
                    end
                end
            end
        end
        local W=invert_worst
        print(string.format("Invert: hips at most %.3f mm from the unrolled run's",W.hips_off*1000))
        local printed={}
        for _,k in ipairs(PRINTED) do printed[#printed+1]=string.format("%s %+.2f",k,(W.printed[k] or 0)*100) end
        print("Invert: the rider's own measures against rest's, in cm (not held): "..table.concat(printed,", "))
        print(string.format("Invert: the forearms at least %.2f cm off the torso and %.2f off the legs (held over 0)",W.arm_torso*100,W.arm_leg*100))
        print(string.format("Invert: %d runs; hips %.2f mm and joint places %.2f mm out and back; turn back %.2f degrees still, %.2f moving; "
            .."a joint turns at most %.1f degrees a tick; wrist %.1f and ankle %.1f cm a tick; while rolled the lowest point is %.1f cm above rest's lowest; "
            .."grips and pedals %.1e m off the drawn bike; clearances at worst %.2f cm against rest's",W.runs,W.hips*1000,W.position*1000,
            math.deg(W.rotation),math.deg(W.moving),math.deg(W.turn),W.wrist*100,W.ankle*100,W.low*100,W.held,W.clear*100))
    end)
    case(function() -- Why the least hold: the adapter's tap without it (.996, 1, .961) turns a joint back more than 2 degrees.
        local bare=invert_phases(0)
        check(bare[14]<1 and bare[15]==1 and bare[16]<1,"without the hold the recovery begins on the step after full")
        local least=math.huge
        for _,sign in ipairs({1,-1}) do
            for k=0,7 do
                local w=invert_measure({sign=sign,crank=LEVEL+k*PI/4,steer=0},bare)
                least=math.min(least,w.rotation)
            end
        end
        check(least>math.rad(2),string.format("a tap with no step held at full turns a joint back %.2f degrees at the least",math.deg(least)))
        print(string.format("Invert tapped with no hold: a joint turns back %.2f degrees at the least",math.deg(least)))
    end)
    return {cases=cases,assertions=assertions}
end
return table.freeze(Tests)
