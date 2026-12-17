-- Offline test fixture only. Nothing is saved or sent to the network.
local R=reskate
local E=R.entities
local V=vector.create
local up=V(0,1,0)
local log=R.log
local index,items=1,{}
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
local function choices()
    if #items>0 then return end
    local list=E.blueprints(nil,true)
    for _,name in list do
        local x=string.lower(name)
        local rank=0
        for i,k in {"manualpad","manual_pad","grindbox","grind_box","manny","flatledge","squareledge","cube","concreteblock","boxledge","ledge","grindrail","flatrail","barrier","container"} do
            if string.find(x,k,1,true) then rank=i break end
        end
        if rank>0 and not string.find(x,"reskate",1,true) then
            table.insert(items,{name=name,priority=rank})
        end
    end
    table.sort(items,function(a,b) if a.priority~=b.priority then return a.priority<b.priority end return a.name<b.name end)
    log("boxes "..#items.." out of "..#list)
    for i=1,math.min(10,#items) do log(i.." "..items[i].name) end
end
local function place(kind)
    local p,f,r=frame()
    if not p then return end
    if kind=="models" then
        E.clear()
        site=nil
        local names=E.blueprints("reskate/",true)
        for _,name in names do
            local lo,hi=E.bounds(name)
            if lo then log("mesh "..name.." "..tostring(hi-lo)) end
        end
        local ok,why=E.set(1,"reskate/drone/fpv_drone",{position=p+r*1.2+up*1.0+f*.4,scale=2.5},false,nil,{solid=false})
        log("display FPV "..tostring(ok).." "..tostring(why))
        choices()
        return
    end
    if kind=="clear" then E.clear() site=nil log("cleared") return end
    choices()
    if #items==0 then return end
    if kind=="next" then
        index=index%#items+1
        log("next "..index.." "..items[index].name)
        return
    end
    E.clear()
    local name=items[index].name
    local lo,hi=E.bounds(name)
    if not lo then return end
    local size=hi-lo
    if math.min(size.x,size.y,size.z)<.01 then log("empty box") return end
    local bank=kind=="bank"
    local angle=bank and math.rad(25) or 0
    local width,height,length=bank and 3 or .38,bank and .4 or .34,bank and 10 or 3.6
    local along=bank and 2 or (kind=="stall" and 0 or 4.79)
    local lateral=bank and .16 or (kind=="stall" and .55 or .081)
    local side=math.cos(angle)*r+math.sin(angle)*up
    local normal=math.cos(angle)*up-math.sin(angle)*r
    local top=p+f*along+r*lateral+up*(bank and .01 or .50)+side*(width*.5)
    local x,z
    if size.z>size.x then x=side*(width/size.x) z=f*(length/size.z)
    else x=f*(length/size.x) z=-side*(width/size.z) end
    local y=normal*(height/size.y)
    local mid=(hi+lo)*.5
    local origin=top-x*mid.x-z*mid.z-y*hi.y
    local ok,why=E.set(2,name,{position=origin,right=x,up=y,forward=z},false,nil,{solid=true})
    log(kind.." "..name.." "..tostring(ok).." "..tostring(why).." box "..tostring(size))
    site={kind=kind,t=0,origin=p,f=f,r=r,along=along,lateral=lateral}
end
for name,key in {models="Pad.LB+Pad.RB+Pad.B",next="Pad.LT+Pad.RT+Pad.B",ledge="Pad.RB+Pad.RT+Pad.B",
                 bank="Pad.LB+Pad.LT+Pad.B",stall="Pad.RB+Pad.LT+Pad.B",clear="Pad.LB+Pad.RT+Pad.B"} do
    R.input.bind("fixture_"..name,key)
end
R.on("action",function(id)
    if string.sub(id,1,8)=="fixture_" then place(string.sub(id,9)) end
end)
R.on("tick",function()
    if not site then return end
    local s=site
    s.t+=1
    if s.t==70 or s.t==180 then
        local readings={}
        for _,d in {-.07,-.02,.02,.1,.25,.6,1.25} do
            local pt=s.origin+s.f*s.along+s.r*(s.lateral+d)
            local hit=R.world.raycast(pt+up*1.55,pt-up*.5)
            table.insert(readings,string.format("%.2f=%.3f",d,hit and (hit.y-pt.y) or -99))
        end
        log("surface "..s.kind.." "..tostring(E.status(2)).." "..table.concat(readings," "))
    end
end)
R.on("unload",function() E.clear() end)
