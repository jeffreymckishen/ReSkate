-- Offline test fixture only. Nothing is saved or sent to the network.
local R=reskate
local E=R.entities
local V=vector.create
local up=V(0,1,0)
local log=R.log
local site=nil
local function frame()
    local s=R.skater.get()
    if not s or s.speed>0.55 then log("stop before placing a fixture") return end
    local f=V(math.sin(s.heading),0,math.cos(s.heading))
    local r=V(f.z,0,-f.x)
    local base=R.world.raycast(s.position+up*.12,s.position-up*3.5)
    if not base then log("no floor") return end
    log(string.format("floor %.4f %.4f %.4f heading %.5f height %.3f",base.x,base.y,base.z,s.heading,s.position.y-base.y))
    return base,f,r
end
local container="World/Props/Common/Construction/CMN_PRP_ShippingContainer_01/CMN_PRP_ShippingContainer_01"
local index=1
local variants={{.080,.50,2.72},{.095,.50,3.02},{.067,.50,2.43},{.090,.405,2.54},{.074,.42,2.82},{.092,.46,2.15}}
local function place(kind)
    if kind=="clear" then E.clear() site=nil log("cleared") return end
    if kind=="next" then
        index=index%#variants+1
        log("variant "..index)
        return
    end
    local p,f,r=frame()
    if not p then return end
    E.clear()
    site=nil
    if kind=="models" then
        local ok,why=E.set(1,"reskate/drone/fpv_drone",{position=p+r*1.35+up*1.15+f*.5,scale=2.5},false,nil,{solid=false})
        log("display FPV "..tostring(ok).." "..tostring(why))
        return
    end
    local lo,hi=E.bounds(container)
    if not lo then log("no container") return end
    local mid=(lo+hi)*.5
    local bank=kind=="bank"
    local angle=bank and math.rad(({25,22,28,25,20,30})[index]) or 0
    local side=math.cos(angle)*r+math.sin(angle)*up
    local normal=math.cos(angle)*up-math.sin(angle)*r
    local gap,rise,lead=unpack(variants[index])
    local edge=bank and .12 or gap
    local along=kind=="ledge" and lead+3.03 or (bank and 1.5 or 0)
    local height=bank and .035 or rise
    local pos=p+f*along+r*edge+up*height+side*1.22
    -- Keep a unit basis for both the visual and physical geometry.
    local origin=pos-f*mid.x+side*mid.z-normal*hi.y
    site={kind=kind,t=0,p=p,f=f,r=r,edge=edge,along=along,h=height,angle=angle,
        transform={position=origin,right=f,up=normal,forward=-side}}
    -- For a stationary drop test, move the ledge under one pair of
    -- pegs once the rider is clear. Never touch the bike or its controls.
    if kind=="stall" then
        site.start=R.skater.get().position.y
        site.armed=true
        site.transform.position-=up*3
        log("stationary drop armed")
    end
    local ok,why=E.set(2,container,site.transform,false,nil,{solid=true})
    log(string.format("placed %s variant %d edge %.3f center %.3f target %.3f %s %s",kind,index,edge,along,height,tostring(ok),tostring(why)))
end
for name,key in {models="Pad.LB+Pad.RB+Pad.B",next="Pad.LT+Pad.RT+Pad.B",ledge="Pad.RB+Pad.RT+Pad.B",
                 bank="Pad.LB+Pad.LT+Pad.B",stall="Pad.RB+Pad.LT+Pad.B",clear="Pad.LB+Pad.RT+Pad.B"} do
    R.input.bind("fixture_"..name,key)
end
R.on("action",function(id)
    if string.sub(id,1,8)=="fixture_" then place(string.sub(id,9)) end
end)
local function depth(s,lateral,along)
    local pt=s.p+s.r*lateral+s.f*along
    local hit=R.world.raycast(pt+up*1.65,pt-up*.6)
    return hit and hit.y-pt.y or -99
end
R.on("tick",function()
    local s=site
    if not s then return end
    if s.armed then
        local actor=R.skater.get()
        if not actor or actor.position.y-s.start<.37 then return end
        s.armed=false
        s.transform.position+=up*3
        local ok,why=E.set(2,container,s.transform,false,nil,{solid=true})
        log(string.format("stationary drop ledge deployed at rise %.3f %s %s",actor.position.y-s.start,tostring(ok),tostring(why)))
    end
    s.t+=1
    if s.t==50 or s.t==125 or s.t==200 then
        local at=s.along
        if s.kind=="bank" then at=1.8 end
        if s.kind=="stall" then at=1.3 end
        local readings={}
        for _,d in {-.06,-.02,.02,.06,.15,.54,.9} do
            table.insert(readings,string.format("%.3f=%.3f",s.edge+d,depth(s,s.edge+d,at)))
        end
        log("surface "..s.kind.." "..tostring(E.status(2)).." "..table.concat(readings," "))
    elseif s.t==75 and s.kind~="bank" then
        local at=s.kind=="stall" and 1.3 or s.along
        local a,b=s.edge-.12,s.edge+.12
        local h=depth(s,b,at)
        if h<.20 or h>.72 or depth(s,a,at)>.19 then log("cannot align ledge") return end
        for _=1,7 do
            local m=(a+b)*.5
            if depth(s,m,at)>.22 then b=m else a=m end
        end
        local dx=s.edge-(a+b)*.5
        local dy=s.h-h
        log(string.format("align edge %.4f height %.4f",dx,dy))
        if math.abs(dx)>.003 or math.abs(dy)>.003 then
            s.transform.position+=s.r*dx+up*dy
            E.set(2,container,s.transform,false,nil,{solid=true})
        end
    end
    if s.t>125 and s.t%8==0 and s.t<1800 then
        local actor=R.skater.get()
        if actor and actor.speed>.05 then
            local d=actor.position-s.p
            log(string.format("run %s along %.3f across %.3f height %.3f speed %.3f",s.kind,vector.dot(d,s.f),vector.dot(d,s.r),d.y,actor.speed))
        end
    end
end)
R.on("unload",function() E.clear() end)
