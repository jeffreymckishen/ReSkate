-- Temporary isolated test course. No BMX, force, velocity or score APIs.
local R=reskate
local E,V=R.entities,vector.create
local up=V(0,1,0)
local container="World/Props/Common/Construction/CMN_PRP_ShippingContainer_01/CMN_PRP_ShippingContainer_01"
local site,pending,lane,reference,style
local function log(msg) R.log("[BMXDrop] "..msg) end
local function scan_street(row)
    local b=V(635.10,199.47,1036.17)
    local f=vector.normalize(V(.238,0,-.971))
    local side=V(f.z,0,-f.x)
    local offset=({-1,-.75,-.5,-.35,-.25,-.15,-.10,-.05,0,.05,.10,.15,.25,.35,.5,.75,1,1.5,2,2.5})[(row-1)%20+1]
    local origin=b+side*offset
    local vals={}
    if row<=20 then
        for _,h in {-.005,.02,.055,.10,.15,.20,.24,.265,.28,.32,.36,.4,.45,.5,.58,.7,.8,.9,1,1.25,1.5,1.75,2} do
            local a=origin+up*h
            local hit=R.world.trace(a-f*2,a+f*2.5)
            local val=hit.status=="clear" and "c" or "?"
            if hit.status=="hit" then
                local n=hit.normal
                val=string.format("%.3f/%.2f/%.2f",vector.dot(hit.position-a,f),n and n.y or -9,n and vector.dot(n,f) or -9)
            end
            table.insert(vals,val)
        end
    else
        for i=-10,16 do
            local a=origin+f*(.08*i)
            local hit=R.world.trace(a+up*2.4,a-up*1.8)
            local n=hit.normal
            table.insert(vals,hit.status=="hit" and string.format("%.4f/%.2f",hit.position.y-b.y,n and n.y or -9) or hit.status)
        end
    end
    log(string.format("Trace %02d %.2f ",row,offset)..table.concat(vals,","))
end
local function stationary()
    local a=R.skater.get()
    local t=R.skater.telemetry()
    local w=t and t.watch
    if a and a.speed<.35 and math.abs(a.vertical_speed)<.4 and a.airborne==false
        and t and t.teleport_pending==false and w and w.valid and w.state==504
        and w.ragdoll_known and w.ragdoll==false then return a end
end
local function cleanup()
    site,pending=nil,nil
    E.clear()
    log("Requested removal of the fixture.")
end
local function floor(p)
    return R.world.raycast(p+up*1.5,p-up*5.5)
end
local function survey(a,half,w,i,kind)
    local f=V(-math.sin(a.heading),0,-math.cos(a.heading))
    local r=V(f.z,0,-f.x)
    local distances={13.25,14,14.5,15,13.25,14.5,13,14,15,13,14,13,14,15,13,12,11,12,13,13,12,12,12,12,12,12,12,12,12,12,12,12}
    local distance=distances[i]
    if not distance then return end
    local lateral=({0,0,0,0,-2,-2,2,2,2,4,4,-4,-4,4,0,0,0,2,5,-5,-2,-8,8,7,-7,0,0,0,0,0,0,0})[i]
    local function reject(reason)
        log("Lane "..i.." rejected: "..reason)
    end
    local function candidate(distance)
        -- Keep the full jump clear of the overhead waterfront sign.
        local start=a.position+f*distance+r*lateral
        -- Repeat the surveyed 0.2.39 jump with the same deck position.
        if kind=="next" then
            if i~=1 then return end
            start=V(631.435,199.47,1051.632)
            f=V(math.sin(-1.94851634),0,math.cos(-1.94851634));r=V(f.z,0,-f.x)
        end
        if i==1 and kind=="stall" then
            start=V(634.161,200.305,1044.547)
            f=V(math.sin(2.7639),0,math.cos(2.7639));r=V(f.z,0,-f.x)
        end
        if i>=26 then
            if i%2==0 then f,r=r,-f else f,r=-r,f end
        end
        local p=floor(start)
        if not p then return reject("no ground") end
        local top=p.y
        for _,d in {V(0,0,0),f*(half-.12),-f*(half-.12),r*w,-r*w} do
            local ground=floor(start+d)
            if not ground or math.abs(ground.y-p.y)>.65 then return reject("ground height") end
            top=math.max(top,ground.y)
            if R.world.probe(ground+up*.20,ground+up*5).status~="clear" then return reject("landing blocked") end
        end
        p=V(p.x,top,p.z)
        for _,dist in {-13.1,-10.35,-7.55,-6,-4,-2,0} do
            local bottom=dist< -6 and 8 or (dist< -3 and 3 or 1)
            for _,offset in {-.75,.75,0} do
                local point=p+f*dist+r*offset
                local probe=R.world.probe(point+up*bottom,point+up*13.5)
                if probe.status~="clear" then return reject("at "..dist.." "..probe.status) end
            end
        end
        return {base=p,f=f,r=r,heading=math.atan2(f.x,f.z)}
    end
    return candidate(distance)
end
local function surface(center,x,z,length,width)
    for _,d in {V(0,0,0),x*length,-x*length,z*width,-z*width} do
        local target=center+d
        local hit=R.world.raycast(target+up*.50,target-up*.42)
        if not hit or math.abs(hit.y-target.y)>.045 then return false end
    end
    return true
end
local function place(kind,i,previous)
    local a=stationary()
    if not a then log("Stand still on foot first.") return end
    local lo,hi=E.bounds(container)
    if not lo or not hi then log("Bounds unavailable.") return end
    local half,w=(hi.x-lo.x)*.5,(hi.z-lo.z)*.5
    if half<2.75 or w<1.1 then log("Insufficient area.") return end
    -- Place the straight lane independently of the sloping exit.
    reference=reference or a
    if (kind=="stall")~=style then lane=nil;style=kind=="stall" end
    local choice=lane or previous
    if not choice then
        local c=survey(reference,half,w,i,kind)
        if c then pending={ticks=83,still=18,kind=kind,i=i,candidate=c};return end
    elseif not lane then
        -- Sweep horizontally as well. Thin overhead objects can fit between columns.
        local p=choice.base
        if not choice.swept then
            for _,offset in {-.75,0,.75} do
                for _,y in {1.6,3,4.4,5.8,7.2,8.6,10,11.4,12.8} do
                    local point=p+up*y+choice.r*offset
                    if R.world.probe(point-choice.f*13.6,point+choice.f*2).status~="clear" then
                        log("Lane "..i.." obstructed at height "..y);choice=nil;break
                    end
                end
                if not choice then break end
            end
            if choice then
                choice.swept=true
                pending={ticks=83,still=18,kind=kind,i=i,candidate=choice}
                return
            end
        end
        if choice and kind=="stall" then
            local edge=p+choice.f*4.55
            local ground=floor(edge)
            if not ground or math.abs(ground.y-p.y)>.17 then choice=nil end
            if choice then
                for _,offset in {-choice.f*1.2,choice.r*2.9,-choice.r*2.9,choice.f*2.45} do
                    local point=floor(edge+offset)
                    if not point or math.abs(point.y-ground.y)>.15
                        or R.world.probe(point+up*.19,point+up*2.7).status~="clear" then
                        choice=nil;break
                    end
                end
            end
            if not choice then log("Lane "..i.." blocked near barrier.") end
        end
        if choice and kind~="stall" then
            -- Reject a whole lane before committing to either bank.
            -- Check the street on both sides of the projected seam.
            for _,angle in {25,30} do
                local mid=p-choice.r*(7*w*math.cos(math.rad(angle)))
                local ref=floor(mid)
                if not ref or math.abs(ref.y-p.y)>.28 then choice=nil;break end
                for _,offset in {-.06,.08} do
                    for _,x in {-1.5,-.75,0,.75,1.5} do
                        local hit=floor(mid+choice.f*x+choice.r*offset)
                        if not hit or math.abs(hit.y-ref.y)>.085 then choice=nil;break end
                    end
                    if not choice then break end
                end
                if not choice then break end
            end
            if choice then
                local mid=p-choice.r*(7*w*math.cos(math.rad(34)))
                local ref=floor(mid)
                -- The wide turn travels beyond the right edge after touchdown.
                for _,x in {-1.5,-.75,0,.75,1.5,2.25,3,3.75,4.5,5.25,6} do
                    local a=mid+choice.f*x+up*.22
                    local endp=a-choice.r*6
                    local first=floor(mid+choice.f*x)
                    local last=floor(endp)
                    if not ref or not first or not last or math.abs(first.y-ref.y)>.10 or math.abs(last.y-ref.y)>.15
                        or R.world.probe(a+choice.r*.65,endp).status~="clear" then
                        log(string.format("Lane %d blocked near %.2f",i,x))
                        choice=nil;break
                    end
                end
            end
            if not choice then log("Lane "..i.." rejected at bank exit.") else log("Clear exit lane "..i.." verified to 6 m.") end
        end
        lane=choice
        -- The overhead checks can use 33 rays. Start the ramp and
        -- street survey next tick within the 64 ray budget.
        if lane then pending={ticks=83,still=18,kind=kind,i=i};return end
    end
    if not lane then
        if i<32 then pending={ticks=83,still=18,kind=kind,i=i+1}
        else log("No clear lane.") end
        return
    end
    local f,r=lane.f,lane.r
    local cross=kind~="stall"
    local flush=cross
    local angle=math.rad(({bank=30,models=25,next=34,ledge=32,stall=15})[kind])
    local sin,cos=math.sin(angle),math.cos(angle)
    local axis=cross and f or f*cos-up*sin
    local normal=cross and (up*cos-r*sin) or (up*cos+f*sin)
    local side=cross and (r*cos+up*sin) or r
    local height=cross and w*math.abs(sin)+.08 or half*sin+.035
    -- The long uphill landing continues down a single plane to the street.
    local extra=cross and 3 or 0
    local gap=extra>0 and 9.60 or cross and 10.35 or 10
    height+=extra*2*w*sin
    local p=lane.base+up*height
    local toe=(2*extra+1)*w*cos
    if extra>0 then
        -- The street is slightly sloped. Match the exit under the
        -- middle of the riding line and measure its entire width.
        local mid=lane.base-r*toe
        local street=floor(mid)
        if not street or math.abs(street.y-lane.base.y)>.45 then log("No runout.") return end
        if flush then p+=up*(street.y-lane.base.y-.08) end
        local endpoint=p-side*((2*extra+1)*w)
        for _,x in {-1.5,-.75,0,.75,1.5} do
            local ground=floor(mid+f*x)
            if not ground or math.abs(ground.y-street.y)>.28 then log("Street blocked.") return end
            log(string.format("Toe before placement %s along %.3f drop %.5f",kind,x,endpoint.y-ground.y))
        end
    end
    local top=p-f*gap+up*9
    if extra>0 then
        for _,dx in {-2,0,2} do
            local edge=p+f*dx+up*.22
            for _,dy in {0,1,2} do
                local a=edge+up*dy
                if R.world.probe(a,a-side*((2*extra+1)*w-.1)).status~="clear" then
                    log("Long slope obstructed, no course placed.") return
                end
            end
        end
        for _,offset in {-w,0,w} do
            local a=top+r*offset
            for _,dy in {1,2.7,3.6} do
                local high=a+up*dy
                if R.world.probe(high-f*half,high+f*8).status~="clear" then
                    log("Jump clearance blocked.") return
                end
            end
            if R.world.probe(a-f*half+up*.18,a+f*7+up*.18).status~="clear"
                or R.world.probe(a-f*half+up*1.9,a+f*7+up*1.9).status~="clear" then
                log("Long jump blocked.") return
            end
        end
    end
    local barrier
    if kind=="stall" then
        -- The ordinary downhill run rolls to 4.50 m. Put the face
        -- beyond the end of the slope but inside the stopping distance.
        local edge=lane.base+f*4.55
        local ground=floor(edge)
        if not ground or math.abs(ground.y-lane.base.y)>.17 then log("Need flat rollout.");return end
        for _,d in {V(0,0,0),-f*1.2,r*2.9,-r*2.9,f*2.45} do
            local point=floor(edge+d)
            if not point or math.abs(point.y-ground.y)>.15
                or R.world.probe(point+up*.19,point+up*2.7).status~="clear" then
                log("Barrier lane blocked.");return
            end
        end
        barrier=ground+f*w+up*.55
    end
    -- When the rider is at the target, stage only the high deck. Insert
    -- the ramp after arrival, so no solid is ever spawned through the rider.
    local mid=(lo+hi)*.5
    local function solid(id,center,x,y,z)
        local origin=center-x*mid.x-y*hi.y-z*mid.z
        return E.set(id,container,{position=origin,right=x,up=y,forward=z},false,nil,{solid=true})
    end
    if not solid(1,top,f,up,-r) then log("Deck refused.");cleanup();return end
    site={kind=kind,toe=toe,actor=a,half=half,w=w,top=top,p=p,f=f,r=r,axis=axis,side=side,normal=normal,
        gap=gap,extra=extra,ticks=0,verified=0,barrier=barrier,solid=solid,heading=lane.heading}
    log(string.format("Ramp %s angle %.1f center %.3f %.3f %.3f deck height %.3f gap %.2f footprint %.3f %.3f heading %.4f",
        cross and "cross" or "down",math.deg(angle),p.x,p.y,p.z,top.y,gap,half*vector.dot(axis,f),w*vector.dot(side,r),lane.heading))
end
for key,chord in {stall="Pad.RB+Pad.LT+Pad.B",models="Pad.LB+Pad.RB+Pad.B",bank="Pad.LB+Pad.LT+Pad.B",
        next="Pad.LT+Pad.RT+Pad.B",ledge="Pad.RB+Pad.RT+Pad.B",clear="Pad.LB+Pad.RT+Pad.B"} do R.input.bind("drop_"..key,chord) end
R.on("action",function(id)
    if id=="drop_clear" then
        if not site then cleanup();return end
        local a=stationary()
        if not a or a.position.y>site.top.y-2 then log("Retained course until dismount below deck.");return end
        cleanup()
    elseif (id=="drop_models" or id=="drop_bank" or id=="drop_ledge" or id=="drop_next" or id=="drop_stall") and not pending and not site then
        if not stationary() then log("Stand still on foot first.");return end
        pending={ticks=0,still=0,kind=string.sub(id,6)}
        log("Waiting for the rider to settle.")
    end
end)
R.on("tick",function()
    if pending then
        pending.ticks+=1
        if pending.kind=="next" and pending.ticks<=40 then scan_street(pending.ticks) end
        -- Measure the unmodified street on the two lines where the
        -- rear wheel briefly lost support. Run before any course spawns.
        if pending.kind=="next" and (pending.ticks==25 or pending.ticks==35 or pending.ticks==45 or pending.ticks==55) then
            local head=-1.9485
            local f=V(math.sin(head),0,math.cos(head))
            local r=V(f.z,0,-f.x)
            local edge=V(631.287,204.242,1052.565)-r*7.099-up*(7.099*math.tan(math.rad(34)))
            local along=({[25]=1.10,[35]=2.05,[45]=1.27,[55]=2.49})[pending.ticks]
            local heights={}
            for i=0,25 do
                local depth=i*.1
                local ground=floor(edge+f*along-r*depth)
                heights[i+1]=string.format("%.6f",ground and ground.y-edge.y or -99)
            end
            log(string.format("Street heights %.2f ",along)..table.concat(heights,","))
        end
        if pending.ticks>180 then pending=nil;log("Rider did not settle.");return end
        if pending.ticks>=65 then
            pending.still=stationary() and pending.still+1 or 0
            if pending.still>=18 then local k,i,c=pending.kind,pending.i or 1,pending.candidate;pending=nil;place(k,i,c) end
        end
        return
    end
    local s=site
    if not s or s.failed then return end
    s.ticks+=1
    if s.ready then
        local a=R.skater.get()
        if not a then return end
        local d=a.position-s.p
        local along,across=vector.dot(d,s.f),vector.dot(d,s.r)
        local h=vector.dot(d,s.normal)/s.normal.y
        if not s.start and along+s.gap>.18 and a.speed>.2 then s.start=s.ticks end
        if not s.start or s.ticks-s.start>3900 then return end
        local tick=s.ticks-s.start
        local exiting=s.extra>0 and tick<1040 and math.abs(across+s.toe)<1.6
        if tick%(tick<360 and 6 or 30)==0 or (h<1.7 and tick<290 and tick%2==0) or (exiting and tick%2==0) then
            log(string.format("flight %d along %.4f across %.4f height %.4f clearance %.4f speed %.4f vy %.4f",
                tick,along,across,d.y,h,a.speed,a.vertical_speed))
        end
        return
    end
    if s.ticks>460 then s.failed=true;log("Course verification timed out. No retry.");return end
    if s.queued and not s.arrived then
        local a=stationary()
        if a and vector.magnitude(a.position-s.top)<1.8 then
            s.arrived=true
            if not s.solid(2,s.p,s.axis,s.normal,-s.side) then
                log("Ramp refused. Retaining platform.");s.failed=true;return
            end
            for i=1,s.extra do
                if not s.solid(2+i,s.p-s.side*(2*s.w*i),s.axis,s.normal,-s.side) then
                    log("Long slope refused.") s.failed=true return
                end
            end
            if s.barrier then
                if not s.solid(3,s.barrier,s.r,up,s.f) then log("Barrier refused.");s.failed=true;return end
                log("Barrier requested at 4.55 m along, 0.55 m above the street.")
            end
            log(string.format("Deck arrival, heading %.4f, verifying ramp.",a.heading))
        end
        return
    end
    if s.ticks%8~=0 then return end
    local a=stationary()
    -- Allow a short settle after the deck teleport. No movement or
    -- further placement until a fresh stationary check and all three
    -- surface checks succeed. A rider away from the deck still cancels.
    if not a and s.arrived and s.ticks<=72 then
        local actor=R.skater.get()
        if actor and vector.magnitude(actor.position-s.top)<1.8 then s.verified=0;return end
    end
    if not a or vector.magnitude(a.position-(s.arrived and s.top or s.actor.position))>(s.arrived and 1.8 or .3) then
        log("Rider changed. Stopping setup.");s.failed=true;return
    end
    if E.status(1)~="ready" or not surface(s.top,s.f,-s.r,s.half-.24,s.w-.2)
        or s.arrived and s.barrier and (E.status(3)~="ready" or not surface(s.barrier,s.r,s.f,1.5,s.w-.18))
        or s.arrived and (E.status(2)~="ready" or not surface(s.p,s.axis,s.side,s.half-.24,s.w-.2)) then
        s.verified=0;return
    end
    if s.arrived then
        for i=1,s.extra do
            local p=s.p-s.side*(2*s.w*i)
            if E.status(2+i)~="ready" or not surface(p,s.axis,s.side,s.half-.24,s.w-.2) then
                s.verified=0 return
            end
        end
    end
    s.verified+=1
    if s.verified<3 then return end
    s.verified=0
    if s.arrived then
        if s.barrier then
            local edge=s.barrier-s.f*s.w-up*.31
            local face=R.world.raycast(edge-s.f*.35,edge+s.f*.35)
            if not face or vector.magnitude(face-edge)>.05 then
                log("Could not verify barrier face.");s.failed=true;return
            end
            log(string.format("Barrier verified at %.4f m along.",vector.dot(face-s.p,s.f)))
        end
        if s.extra>0 then
            local endp=s.p-s.side*((2*s.extra+1)*s.w)
            for _,x in {-3,-2.25,-1.5,-.75,0,.75,1.5,2.25,3} do
                local p=endp+s.f*x
                local top=R.world.raycast(p+s.side*.06+up*.4,p+s.side*.06-up*.35)
                local flat=R.world.raycast(p-s.r*.06+up*.4,p-s.r*.06-up*.4)
                if top and flat then
                    log(string.format("Toe measured along %.3f drop %.5f",x,top.y-.06*s.side.y-flat.y))
                else log("Toe ray missed.") end
            end
            -- Record the path of the rider separately from the tyre rays.
            -- These do not steer the bike or change a collision response.
            for _,x in {1.0,1.5,2.0} do
                for _,height in {.45,1.1,1.75} do
                    local a=endp+s.f*x+up*height
                    local obs=R.world.raycast(a+s.r*.30,a-s.r*4.25)
                    log(string.format("Exit scan at %.2f m height %.2f distance %.3f",
                        x,height,obs and vector.dot(a-obs,s.r) or -99))
                end
            end
            log(string.format("Long bank verified with %d surfaces and %.3f m across to the toe.",s.extra+1,(2*s.extra+1)*s.w*vector.dot(s.side,s.r)))
        end
        s.ready=true
        log("Moving course ready. Deck and ramp verified three times.")
    else
        s.queued=true
        local ok=R.skater.teleport(s.top+up*.18,s.heading,{on_board=false})
        if not ok then s.failed=true;log("Deck teleport refused.") else log("Deck verified, teleport queued.") end
    end
end)
R.on("level_unloading",function() site,pending,lane,reference,style=nil,nil,nil,nil,nil end)
R.on("unload",cleanup)
