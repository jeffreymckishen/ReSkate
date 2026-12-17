-- Optional offline test fixture. Place only on flat, open ground before mounting.
local R=reskate
local E,V=R.entities,vector.create
local up=V(0,1,0)
local container="World/Props/Common/Construction/CMN_PRP_ShippingContainer_01/CMN_PRP_ShippingContainer_01"
local site,watch,pending
local function log(line) R.log("[BMXDrop] "..line) end
local function clear()
    if site and site.kind=="models" and site.queued then
        watch={kind="fall",ticks=0,p=site.p,f=site.f,r=site.r}
    else watch=nil end
    site,pending=nil,nil
    E.clear()
    log("Requested removal of the fixture.")
end
local function stationary()
    local a=R.skater.get()
    local t=R.skater.telemetry()
    local w=t and t.watch
    if a and a.speed<.35 and math.abs(a.vertical_speed)<.4 and a.airborne==false
        and t and t.teleport_pending==false and w and w.valid and w.state==504
        and w.ragdoll_known and w.ragdoll==false then return a end
end
local function floor(p)
    return R.world.raycast(p+up*.12,p-up*3.5)
end
local function placement(kind)
    if site then log("Use clear before placing another fixture.") return end
    local actor=stationary()
    if not actor then log("Stand still on foot first.") return end
    local p=floor(actor.position)
    local lo,hi=E.bounds(container)
    if not p or not lo or not hi then log("Missing floor or container bounds.") return end
    local f=V(math.sin(actor.heading),0,math.cos(actor.heading))
    local r=V(f.z,0,-f.x)
    local mid=(lo+hi)*.5
    local x,y,z,top
    if kind=="models" then
        if hi.x-lo.x<2 or hi.z-lo.z<2 then log("Insufficient deck area.") return end
        -- Prefer the plaza behind the spawn point, away from moving cars.
        local function landing(offset)
            local base=floor(actor.position+offset)
            if not base or math.abs(base.y-p.y)>.4 then return nil end
            for _,d in {V(0,0,0),f*.78,-f*.78,r*.78,-r*.78} do
                local ground=floor(actor.position+offset+d)
                if not ground or math.abs(ground.y-base.y)>.12 then return nil end
                if R.world.probe(base+d+up*.18,base+d+up*12).status~="clear" then return nil end
            end
            return base
        end
        local safe=landing(-f*8) or landing(-f*5) or landing(V(0,0,0))
        if not safe then log("No level landing with clear headroom.") return end
        p=safe
        log(string.format("Landing %.3f %.3f %.3f heading %.3f",p.x,p.y,p.z,actor.heading))
        x,y,z,top=f,up,-r,p+up*9
    elseif kind=="ledge" then
        -- Local X is the long side. The near edge crosses the lane 3 m ahead.
        local ground=floor(actor.position+f*3)
        if not ground or math.abs(ground.y-p.y)>.12 then log("Need flat ground for the wall.") return end
        x,y,z,top=r,up,f,ground+f*((hi.z-lo.z)*.5)+up*.35
    elseif kind=="bank" then
        local angle=math.rad(25)
        local side=r*math.cos(angle)+up*math.sin(angle)
        x,y,z=f,up*math.cos(angle)-r*math.sin(angle),-side
        top=p+f*1.5+r*.12+up*.035+side*((hi.z-lo.z)*.5)
    else return end
    local origin=top-x*mid.x-y*hi.y-z*mid.z
    local ok,why=E.set(1,container,{position=origin,right=x,up=y,forward=z},false,nil,{solid=true})
    log(string.format("%s surface %.2f %.2f %.2f accepted=%s %s",kind,top.x,top.y,top.z,tostring(ok),tostring(why)))
    if ok then
        site={kind=kind,actor=actor,top=top,x=x,z=z,ticks=0,verified=0,p=p,f=f,r=r}
        watch=kind~="models" and site or nil
    end
end
for action,key in {models="Pad.LB+Pad.RB+Pad.B",ledge="Pad.RB+Pad.RT+Pad.B",
                   bank="Pad.LB+Pad.LT+Pad.B",clear="Pad.LB+Pad.RT+Pad.B"} do
    R.input.bind("drop_"..action,key)
end
R.on("action",function(id)
    if id=="drop_clear" then clear()
    elseif id=="drop_models" and not site and not pending then
        -- B can start a native movement before the game samples the next frame.
        if not stationary() then log("Stand still on foot first.") return end
        pending={ticks=0,still=0}
        log("Waiting for the rider to settle.")
    elseif not pending and id~="drop_models" and string.sub(id,1,5)=="drop_" then placement(string.sub(id,6)) end
end)
R.on("tick",function()
    if pending then
        pending.ticks+=1
        if pending.ticks>180 then
            pending=nil
            log("Rider did not settle. No platform.")
        elseif pending.ticks>=65 then
            local a=stationary()
            pending.still=a and pending.still+1 or 0
            if pending.still>=18 then pending=nil;placement("models") end
        end
        return
    end
    if watch then
        local a=R.skater.get()
        local t=watch
        t.elapsed=(t.elapsed or 0)+1
        if a then
            local d=a.position-t.p
            local along,across=vector.dot(d,t.f),vector.dot(d,t.r)
            local moving=a.speed>.1 or math.abs(a.vertical_speed)>.1
            if t.elapsed%6==0 and (moving or t.kind=="fall" or t.elapsed%90==0 or t.moving) then
                log(string.format("track %s %d along %.3f across %.3f y %.3f speed %.3f vy %.3f",
                    t.kind,t.elapsed,along,across,d.y,a.speed,a.vertical_speed))
                t.moving=moving
            end
        end
        if t.elapsed>(t.kind=="fall" and 240 or 3600) then watch=nil end
    end
    local s=site
    if not s or s.finished then return end
    s.ticks+=1
    if s.queued then
        local actor=stationary()
        if actor and vector.magnitude(actor.position-s.top)<1.8 then
            log("On foot on the platform. Mount BMX, then use clear for the drop.")
            watch={kind="launch",p=s.p,f=s.f,r=s.r}
            s.finished=true
        elseif s.ticks>=s.queued+360 then
            log("Arrival unconfirmed. No teleport retry. Platform retained.")
            s.finished=true
        end
        return
    end
    if s.ticks>360 then
        log("Surface verification timed out. No teleport. Use clear.")
        s.finished=true
        return
    end
    if s.ticks%8~=0 or E.status(1)~="ready" then return end
    local hit=R.world.raycast(s.top+up*1.2,s.top-up*.6)
    if s.kind~="models" then
        if hit then log(string.format("%s ready, center height error %.3f m",s.kind,hit.y-s.top.y));s.finished=true end
        return
    end
    local a=stationary()
    if not a or vector.magnitude(a.position-s.actor.position)>.3 then
        local w=(R.skater.telemetry() or {}).watch or {}
        local k=R.skater.get()
        log(string.format("Rider changed. No teleport. Use clear. state=%s speed=%.2f vy=%.2f delta=%.3f",
            tostring(w.state),k and k.speed or -1,k and k.vertical_speed or -1,k and vector.magnitude(k.position-s.actor.position) or -1))
        s.finished=true
        return
    end
    if not hit or math.abs(hit.y-s.top.y)>.1 then s.verified=0;return end
    for _,d in {s.x*.78,-s.x*.78,s.z*.78,-s.z*.78} do
        local deck=R.world.raycast(s.top+d+up*.65,s.top+d-up*.45)
        if not deck or math.abs(deck.y-hit.y)>.08 then s.verified=0;return end
    end
    s.verified+=1
    if s.verified<3 then return end
    -- Reserve the one attempt before dispatch. A queued request does not prove arrival.
    s.finished=true
    local ok,why=R.skater.teleport(hit+up*.18,s.actor.heading,{on_board=false})
    log("Platform verified. Teleport queued="..tostring(ok).." "..tostring(why))
    if ok then s.queued=s.ticks;s.finished=false end
end)
R.on("level_unloading",function() site=nil;watch=nil;pending=nil end)
R.on("unload",clear)
