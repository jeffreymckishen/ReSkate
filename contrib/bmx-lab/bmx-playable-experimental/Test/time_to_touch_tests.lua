-- Round eighteen (contract W2, tests T4, T5, T8 to T12 and the landing record of A5): the trick adapter's time to
-- touch from the bike's own path (trick_adapter.lua touch_steps, path_estimate, wheel_estimate, touch_left). Built on
-- constructed frames and hand-built contact tables (contract R4's contact.landing and contact.samples as Ride gives
-- them); no Ride, no walker and no game. The flights here are integrated by the landing law itself (law_flight), so
-- an estimate from a floor hit is exact in them: the walker suite (time_to_touch_walk_tests) measures the real body.
local Adapter=require("./trick_adapter")
local Forces=require("./forces")
local C=Adapter.channels
local Tests={}
local H=1/60
-- The game's step, the float32 0x3C888888 (trick_catch_blend_tests' H32).
local H32=.01666666567325592
local G=9.8
local RADIUS=.3
local LAW=Forces.LANDING_LAW
local function steps_of(need) return math.floor(need/H+.5) end
-- A wheel's descent toward a floor at gap s, at most what stops it at the law's acceleration (forces.lua's
-- floor_descent), from forces.lua's own numbers.
local function descent_cap(s)
    local ah=LAW.approach_acceleration*H
    return math.sqrt(ah*ah+2*LAW.approach_acceleration*s)-ah
end
-- The tyre bottom's height b and the body's upward speed vy on each step k (b[k+1], vy[k+1]) of a flight that takes
-- off 1 cm over its take-off floor at vy0 and comes down on a plane at floor_y, integrated as the walker's body is
-- held by the landing law: the speed then the height, the descent held inside the approach gap. touch is the first
-- step at or under the contact gap. A plane above the take-off floor (a kerb top) is under the tyre only once the
-- tyre has risen over it; until then the take-off floor is. fl[k+1] is the floor under the tyre on step k.
local function law_flight(vy0,floor_y)
    local b,vy,fl,k={.01},{vy0},{floor_y<0 and floor_y or 0},0
    while true do
        local u=-vy[k+1]+G*H
        local gap=b[k+1]-fl[k+1]
        if gap<=LAW.approach_gap then u=math.min(u,descent_cap(gap)) end
        k+=1;b[k+1]=b[k]-u*H;vy[k+1]=-u
        fl[k+1]=(fl[k]==floor_y or b[k+1]>floor_y+.01) and floor_y or fl[k]
        if b[k+1]-fl[k+1]<=LAW.contact_gap then return b,vy,k,fl end
        assert(k<600,"law flight ends")
    end
end
-- Contract R4's table for a tyre bottom at height b rising at vy over a plane at floor_y: 8 chords a hub along
-- p(t) = b + vy t - g t^2/2 out to 5 m of fall, at T*c/16 for amendment 2's weights c, the first chord through the
-- plane a floor hit, the rest clear.
local WEIGHTS={0,1,2,3,4,6,8,12,16}
local function path_landing(b,vy,floor_y,extra)
    local T=(vy+math.sqrt(vy*vy+2*G*5))/G
    local function p(t) return b+vy*t-G/2*t*t end
    local rows={}
    for hub=1,2 do
        local hit=false
        for seg=1,8 do
            local t0,t1=T*WEIGHTS[seg]/16,T*WEIGHTS[seg+1]/16
            local h0,h1=p(t0),p(t1)
            local center=table.freeze({0,b+RADIUS,0})
            if not hit and h0>floor_y and h1<=floor_y then
                hit=true
                rows[#rows+1]=table.freeze({hit=true,position=table.freeze({0,floor_y,0}),normal=table.freeze({0,1,0}),
                    surface_velocity=table.freeze({0,0,0}),fraction=(h0-floor_y)/(h0-h1),hub=hub,t0=t0,t1=t1,center=center})
            else rows[#rows+1]=table.freeze({hit=false,hub=hub,t0=t0,t1=t1,center=center}) end
        end
    end
    local out={status="available",carried=false,reach=5,radius=RADIUS,T=T,rows=table.freeze(rows)}
    for k,v in pairs(extra or {}) do out[k]=v end
    return table.freeze(out)
end
-- Both wheel probe rows (contact.samples) over a plane: a still floor hit at the gap when it is within the probe's
-- reach, else clear.
local function wheel_samples(gap)
    local row
    if gap<=.75 then
        row=table.freeze({contact=table.freeze({status="hit",point=table.freeze({0,0,0}),normal=table.freeze({0,1,0}),
            surface_velocity=table.freeze({0,0,0})}),separation=gap})
    else row=table.freeze({contact=table.freeze({status="clear"})}) end
    return table.freeze({row,row})
end
-- A row of a hand-built table: kind 'clear', 'unknown', or a hit with its normal, surface velocity, time and gap.
-- seg 0 to 7, each a quarter of a second (a T of 2 s, the hand-built tables' own, cut evenly: the adapter reads
-- each row's own times, so these need not be Ride's weights).
local function row(hub,seg,kind,o)
    o=o or {}
    local t0,t1=seg*.25,(seg+1)*.25
    local center={0,1,0}
    if kind=="clear" then return {hit=false,hub=hub,t0=t0,t1=t1,center=center} end
    if kind=="unknown" then return {unknown=true,hub=hub,t0=t0,t1=t1,center=center} end
    local n=o.normal or {0,1,0}
    local gap=o.gap or 0
    -- The hit lies gap (plus the radius) from the centre along its normal.
    local p={center[1]-n[1]*(gap+RADIUS),center[2]-n[2]*(gap+RADIUS),center[3]-n[3]*(gap+RADIUS)}
    return {hit=true,position=p,normal=n,surface_velocity=o.sv or {0,0,0},
        fraction=((o.t or t0)-t0)/(t1-t0),hub=hub,t0=t0,t1=t1,center=center}
end
local function landing_of(rows,extra)
    local out={status="available",carried=false,reach=5,radius=RADIUS,T=extra and extra.T or 2,rows=rows}
    for k,v in pairs(extra or {}) do out[k]=v end
    return out
end
-- 16 clear rows, eight a hub, front hub first: hub 1 is rows 1 to 8, hub 2 rows 9 to 16.
local function clear_rows()
    local rows={}
    for hub=1,2 do for seg=0,7 do rows[#rows+1]=row(hub,seg,"clear") end end
    return rows
end
-- The constructed accepted-step fixture of trick_catch_blend_tests (SupportInvalidationTests), with the frame's
-- contact carrying options.landing and options.samples as Ride's contact table does.
local function fixture(check)
    local owner,lease=newproxy(),newproxy()
    local f={adapter=Adapter.new(),n=0,sequence=1000}
    function f:make(n,grounded,movement,options)
        options=options or {};movement=movement or 255
        local H=self.h or H
        local epoch=newproxy()
        local z=2*n*H
        local source={lease_handle=lease,generation=1,user=0,sequence="7",source_epoch="8",
            context_generation="9",observation_serial=tostring(500+n),observed_ms=tostring(1000+17*n),packet=n}
        local y,vy=options.y or 1,options.vy or 0
        local body={mass=106,inertia_body={26,32,10},orientation={0,0,0,1},center_of_mass={0,y,z},
            linear_velocity={0,vy,2},angular_velocity={0,0,0}}
        local sample={epoch=epoch,serial=tostring(100+n),time=1+n*H,seconds=H,mass=106,
            inertia={x=26,y=32,z=10},rotation={0,0,0,1},position={x=0,y=y,z=z},
            velocity={x=0,y=vy,z=2},angular_velocity={x=0,y=0,z=0}}
        local support={known=true,grounded_known=true,grounded=grounded,epoch=epoch,
            provenance="measured_rays_authored_wheel_geometry",native_collision_contact=false,
            landing_quality_available=false,reason="landing_quality_not_qualified",actor_lane="identity",
            actor_tripwire="not_required_identity_lane"}
        local decoded={valid=true,status="available",binding={body_handle=owner,physics_epoch=epoch,lease_handle=lease},
            frame={serial=sample.serial,time=sample.time,seconds=H,source=source},
            query={epoch_matches=true,accounting_known=true,budget_exhausted=false,owned_bodies_excluded=true,
                measurements_complete=true,actor_lane="identity",local_actor_excluded=true}}
        local raw={valid=true,fresh=true,body_handle=owner,physics_epoch=epoch,serial=sample.serial,
            time=sample.time,seconds=H,body=body,sample=sample,source=source,
            owner={body_handle=owner,lease_handle=lease},gates={focused=true,menu_open=false},support=support,
            contact={grounded=grounded,support=support,decoded=decoded,landing=options.landing,samples=options.samples}}
        local neutral=movement==255
        if options.neutral~=nil then neutral=options.neutral end
        local actions={active=true,physics_epoch=epoch,h=H,source=source,movement=movement,
            handlebar=movement==34 and "left" or movement==44 and "right" or "none",
            tailwhip=movement==56 and "left" or movement==52 and "right" or "none",
            bar_neutral=neutral,rear_neutral=neutral}
        return raw,actions
    end
    function f:step(grounded,movement,options)
        self.n+=1
        local raw,actions=self:make(self.n,grounded,movement,options)
        local out,token=self.adapter:preview(raw,actions)
        check(out.valid==true and type(token)=="table","qualified frame produces one candidate: "..tostring(out.issue))
        self.sequence+=1
        local ok,receipt=self.adapter:adopt(token,tostring(self.sequence))
        check(ok==true and type(receipt)=="table","the candidate adopts")
        self.last_raw=raw
        return receipt
    end
    return f
end
local KINDS={{id=34,need="bar",started="started_barspin"},{id=52,need="tail",started="started_tailwhip"},
    {id=54,need="crank",started="started_crankflip"},{id=36,need="pose",started="started_one_hander"},
    {id=24,need="no_hander",started="started_no_hander"},{id=22,need="invert",started="started_invert"}}
function Tests.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(name,body)
        cases+=1;local ok,why=pcall(body);if not ok then error(name..": "..tostring(why),0) end
    end
    -- One flight over law_flight's world: b, vy its tyre heights and speeds (step 0 the take-off sample), touch its
    -- touch step. contact(k) gives step k's {landing=, samples=}; picks[k] the movement sent on step k, held(k)
    -- whether the stick stays out. Returns the adapter and the step-by-step statuses.
    local function fly(b,vy,touch,contact,picks,held,h)
        local f=fixture(check)
        f.h=h
        f:step(true)
        local seen={}
        for k=0,touch do
            local grounded=k==touch
            local options=contact and contact(k) or {}
            local o={y=1+b[k+1]-b[1],vy=vy[k+1],landing=options.landing,samples=options.samples,
                neutral=not (held and held(k))}
            f:step(grounded,picks and picks[k] or 255,o)
            seen[k]=f.adapter:status()
        end
        return f.adapter,seen
    end
    case("T4 touch_steps counts the landing law's steps",function()
        local ts=C._touch_steps
        -- The integrated truth of a wheel 0.5 m over a floor at rest, as law_flight integrates the walker's body, from
        -- forces.lua's numbers: counted by an independent loop, and pinned.
        local function truth(gap,approach,accel)
            local s,u,k=gap,approach,0
            while true do
                u+=accel*H
                if s<=LAW.approach_gap then u=math.min(u,descent_cap(s)) end
                s-=u*H;k+=1
                if s<=LAW.contact_gap then return k end
            end
        end
        check(truth(.5,0,G)==22,"the law's truth for 0.5 m at rest is 22 steps: "..truth(.5,0,G))
        check(ts(.5,0,G)==truth(.5,0,G),"a flat gap of 0.5 m at rest: "..tostring(ts(.5,0,G)))
        -- Over the approach gap at first, falling, and inside it rising: each counted as the law counts it.
        for _,c in ipairs({{.63,0},{.64,1},{.64,8},{1,2},{1.5,7},{2.4,-1},{.3,-.5},{.02,.1},{.012,0}}) do
            check(ts(c[1],c[2],G)==truth(c[1],c[2],G),string.format("gap %.3f at %.1f m/s: %s against %d",c[1],c[2],
                tostring(ts(c[1],c[2],G)),truth(c[1],c[2],G)))
        end
        -- Pinned, each against a changed number of the law: 0.63 m at rest (25; 26 at an acceleration of 20, 24 at a
        -- contact gap of .01), 0.64 m falling at 8 m/s (14; 13 at an approach gap of .6 or a contact gap of .01, 16 at
        -- 20) and 1.2 cm at rest (2; 1 at a contact gap of .01).
        check(ts(.63,0,G)==25 and ts(.64,8,G)==14 and ts(.012,0,G)==2,"pinned: 25, 14 and 2 steps: "
            ..tostring(ts(.63,0,G)).." "..tostring(ts(.64,8,G)).." "..tostring(ts(.012,0,G)))
        -- A wheel within the contact gap but in the air, rising at 3 m/s: a whole flight, not 0.
        local up=ts(.004,-3,G)
        check(up==39 and up==truth(.004,-3,G),"4 mm rising at 3 m/s is a whole flight, 39 steps: "..tostring(up))
        check(ts(1000,0,G)==nil and ts(.5,-30,G)==nil,"more than 300 steps gives nil")
        check(ts(0,0,G)==1,"on the contact gap already, the step it is on still counts")
    end)
    case("T5 the adapter's landing law is forces.lua's",function()
        local a,f=C.LANDING_LAW,Forces.LANDING_LAW
        check(table.isfrozen(a) and table.isfrozen(f),"both copies are frozen")
        local keys=0
        for k,v in pairs(f) do keys+=1;check(a[k]==v,"the adapter's "..k.." is forces.lua's: "..tostring(a[k])) end
        for k in pairs(a) do check(f[k]~=nil,"no extra field "..k) end
        check(keys==3 and f.approach_gap==.65 and f.approach_acceleration==25 and f.contact_gap==.005,"the three numbers")
    end)
    -- The drop, roll-off and kerb flights of the contract, in law_flight's world.
    local DROP={law_flight(3.39,-2)}
    local ROLL={law_flight(0,-2)}
    local KERB={law_flight(3.39,.2)}
    local FLAT={law_flight(3.39,0)}
    -- Each way Ride can give no path data, with the wheel rows seeing the ground in its last 0.75 m. The refused
    -- table carries a short T and 16 clear rows on purpose: a refused batch must never be read as all clear.
    local function without(kind,fl,b)
        return function(k)
            local gap=b[k+1]-fl[k+1]
            local L=nil
            if kind=="refused" then
                L=landing_of(clear_rows(),{status="refused",T=.2})
            elseif kind=="unread" then L=table.freeze({status="unread",carried=false,reach=5,radius=RADIUS})
            elseif kind=="skipped" then L=table.freeze({status="skipped",carried=false,reach=5,radius=RADIUS})
            elseif kind=="short" then
                -- An 'available' table a row short is not path data either.
                local rows=clear_rows();rows[16]=nil;L=landing_of(rows,{T=.2})
            end
            return {landing=L,samples=wheel_samples(gap)}
        end
    end
    case("T8 without path data every refusal is the flat rule's, and the wheel ray still lets go",function()
        local tally={}
        for _,flight in ipairs({{name="drop 2 m",f=DROP},{name="roll-off 2 m",f=ROLL}}) do
            local b,vy,touch=flight.f[1],flight.f[2],flight.f[3]
            tally[flight.name]={refused=0,started=0}
            for _,kind in ipairs(KINDS) do
                for pick=1,touch-1 do
                    local base=fly(b,vy,touch,nil,{[pick]=kind.id}):counts()
                    local t1=tally[flight.name]
                    if base.too_late==1 then t1.refused+=1 else t1.started+=1 end
                    -- Today's refusal at that step, from the unchanged C.too_late on the same flight.
                    local t=pick*H
                    local today=C.too_late(C.need[kind.need],1,vy[1],1+b[pick+1]-b[1],t)
                    check((base.too_late==1)==today and base[kind.started]==(today and 0 or 1),
                        string.format("%s, %d at %d with nothing: refused %d, today %s",flight.name,kind.id,pick,
                            base.too_late,tostring(today)))
                    for _,why in ipairs({"none","refused","unread","skipped","short"}) do
                        local c=fly(b,vy,touch,without(why,flight.f[4],b),{[pick]=kind.id}):counts()
                        check(c.too_late==base.too_late and c[kind.started]==base[kind.started],
                            string.format("%s, %d at %d, landing %s: refused %d against %d",flight.name,kind.id,pick,why,
                                c.too_late,base.too_late))
                    end
                end
            end
        end
        -- The drop has picks today refuses (while over its take-off height) and picks it starts under it; the
        -- roll-off is never gated, so nothing on it is refused.
        local d,r=tally["drop 2 m"],tally["roll-off 2 m"]
        check(d.refused>0 and d.started>0 and r.refused==0 and r.started>0,string.format(
            "drop: %d refused, %d started; roll-off: %d refused, %d started (touch %d and %d)",d.refused,d.started,
            r.refused,r.started,DROP[3],ROLL[3]))
        -- The kerb: a held Invert lets go by the flat rule too late and is cut; the wheel rays see the kerb top and
        -- let it go in time, with no path data at all.
        local b,vy,touch=KERB[1],KERB[2],KERB[3]
        local held=function(k) return k>=6 end
        local cut=fly(b,vy,touch,nil,{[6]=22},held)
        local cc=cut:counts()
        check(cc.started_invert==1 and cc.scored_invert==0 and cut:flight()[1] and cut:flight()[1].outcome=="cut",
            string.format("kerb 0.2 m, Invert held from 6, flat rule only: cut on the touch (%d): started %d scored %d "
                .."released %d late %d busy %d",touch,cc.started_invert,cc.scored_invert,cc.released,cc.too_late,cc.busy))
        for _,why in ipairs({"none","refused","unread","skipped","short"}) do
            local a=fly(b,vy,touch,without(why,KERB[4],b),{[6]=22},held)
            local c=a:counts()
            check(c.scored_invert==1 and c.released==1 and c.too_late==0 and a:flight()[1].outcome=="done",
                "kerb 0.2 m, landing "..why..": the held Invert lets go by the wheel ray and is done")
            check(a:landing().wheel>0 and a:landing().path==0 and a:landing().bound==0,
                "the wheel decided, never the path or a bound")
        end
    end)
    case("T9 the all-clear bound: floor((T-shift)/STEP), refusing only on gated flights",function()
        local tl=C._touch_left
        local v={0,-2,2}
        local function contact(T,extra)
            local e={T=T};for k,x in pairs(extra or {}) do e[k]=x end
            return {landing=landing_of(clear_rows(),e)}
        end
        -- Gated, under the take-off height (flat nil): the bound refuses and is safe.
        local r,s,src=tl(contact(1),v,1,3.39,.5,.4)
        check(r==60*H and s==60*H and src=="bound","T 1 s is 60 steps: "..tostring(r and r/H))
        r,s=tl(contact(29*H),v,1,3.39,.5,.4)
        check(r==29*H and s==29*H,"T of exactly 29 steps is 29, with the slack: "..tostring(r and r/H))
        r,s=tl(contact(1,{carried=true,carried_seconds=H32}),v,1,3.39,.5,.4)
        check(r==59*H and s==59*H,"carried a step: 59 steps: "..tostring(r and r/H))
        -- Gated with the flat rule standing: the bound gives nothing.
        local flat=C.time_left(1,3.39,1.2,.3)
        r,s,src=tl(contact(.2),v,1,3.39,1.2,.3)
        check(r==flat and s==flat and src=="flat","with the flat rule the bound is not read")
        -- Ungated (a roll-off): the bound never refuses, and still lets go.
        r,s,src=tl(contact(.2),v,1,0,.5,.4)
        check(r==nil and s==12*H and src=="bound","a roll-off: no refusal, safe 12 steps: "..tostring(s and s/H))
        -- Through the adapter: on the 2 m roll-off, all clear with T short, a held Invert lets go and a pick starts.
        local b,vy,touch=ROLL[1],ROLL[2],ROLL[3]
        local function short(k) return {landing=landing_of(clear_rows(),{T=10*H})} end
        local a=fly(b,vy,touch,short,{[2]=22},function(k) return k>=2 end)
        check(a:counts().started_invert==1 and a:counts().released==1 and a:counts().too_late==0,
            "a roll-off with a short all-clear bound: the Invert starts and lets go by the bound")
        -- A gated hop under its take-off height with a short bound: the pick is refused.
        local db,dvy,dtouch=DROP[1],DROP[2],DROP[3]
        local late_pick
        for k=1,dtouch-1 do if 1+db[k+1]-db[1]<1-.07 then late_pick=k;break end end
        local g=fly(db,dvy,dtouch,function(k) return {landing=landing_of(clear_rows(),{T=10*H})} end,{[late_pick]=34})
        check(g:counts().too_late==1,"a gated flight under its take-off height: the short bound refuses at "..late_pick)
        local wide=fly(db,dvy,dtouch,function(k) return {landing=landing_of(clear_rows(),{T=40*H})} end,{[late_pick]=34})
        check(wide:counts().too_late==0 and wide:counts().started_barspin==1,"a bound of 40 steps lets it start")
    end)
    case("T10 a roll-off is refused only by a real floor hit on its path",function()
        local b,vy,touch=law_flight(0,-1)
        local function path(k) return {landing=path_landing(b[k+1],vy[k+1],-1)} end
        local need=steps_of(C.need.bar)
        local refused,started=0,0
        for pick=1,touch-1 do
            local c=fly(b,vy,touch,path,{[pick]=34}):counts()
            local fits=touch-pick>=need
            check(c.too_late==(fits and 0 or 1) and c.started_barspin==(fits and 1 or 0),
                string.format("1 m roll-off, bar at %d of %d: refused %d",pick,touch,c.too_late))
            if fits then started+=1 else refused+=1 end
            -- With no path data, or a clear path whose bound is short, a roll-off is never refused.
            local none=fly(b,vy,touch,nil,{[pick]=34}):counts()
            local clear=fly(b,vy,touch,function(k) return {landing=landing_of(clear_rows(),{T=5*H})} end,{[pick]=34}):counts()
            check(none.too_late==0 and clear.too_late==0,"never refused without a floor hit: "..pick)
        end
        check(refused>0 and started>0,"the 1 m roll-off both starts and refuses: "..started.." "..refused)
        -- A held Invert on the 1 m roll-off: the flat rule cannot see it (not gated) and it is cut; the path lets it
        -- go and it is done.
        local held=function(k) return k>=2 end
        local cut=fly(b,vy,touch,nil,{[2]=22},held)
        local done=fly(b,vy,touch,path,{[2]=22},held)
        check(cut:counts().scored_invert==0 and done:counts().scored_invert==1 and done:counts().released==1,
            "held Invert on the roll-off: cut without the path, done with it")
        check(done:landing().path>0 and done:landing().first_path_step==1,"the record shows the path from step 1: "
            ..tostring(done:landing().first_path_step))
    end)
    -- Amendment 2 (A2''): a hit that is not a floor (a face, a steep bank, moving ground) is that hub's landing at the
    -- arc's own time, for the refusal and the safe value alike, and switches the all-clear bound off. Before, it only
    -- let go (contract.md), and the refusal fell to the other hub or the flat rule.
    case("T11 the filters: a floor gives the landing law's count, any other hit the arc's own time, both refuse",function()
        local tl=C._touch_left
        local v={0,-2,2}
        local function with(rows) return {landing=landing_of(rows,{T=.5})} end
        -- y .5 under a take-off at 1, gated: flat nil, so the refusal is the path's or the bound's.
        local function read(rows,y,vy0) return tl(with(rows),v,1,vy0 or 3.39,y or .5,.4) end
        local floor=clear_rows();floor[1]=row(1,0,"hit",{t=10*H})
        local r,s,src,path,faced=read(floor)
        check(path==10 and r==10*H and s==10*H and src=="path" and faced==false,"a still floor hit gives 10 steps: "
            ..tostring(path))
        local cases={{name="normal[2] .45",o={normal={0,.45,math.sqrt(1-.45*.45)},t=10*H}},
            {name="surface speed 1e-3",o={sv={0,0,1e-3},t=10*H}}}
        for _,c in ipairs(cases) do
            local rows=clear_rows();rows[1]=row(1,0,"hit",c.o)
            r,s,src,path,faced=read(rows)
            -- A face alone refuses a gated flight.
            check(path==10 and r==10*H and s==10*H and src=="path" and faced==true,c.name..": the hub's landing, "
                .."refusing: "..tostring(path).." "..tostring(r and r/H).." "..tostring(src))
            -- A face first on one hub and a floor on the other: the least of the two counts, for the refusal and the
            -- safe value, and the face count only when the face gave it.
            rows[9]=row(2,0,"hit",{t=20*H})
            r,s,src,path,faced=read(rows)
            check(path==10 and r==10*H and s==10*H and faced==true,c.name..": a face at 10, a floor at 20: 10 for both: "
                ..tostring(path))
            local swapped=clear_rows()
            swapped[2]=row(1,1,"hit",{normal=c.o.normal,sv=c.o.sv,t=20*H});swapped[9]=row(2,0,"hit",{t=8*H})
            r,s,src,path,faced=read(swapped)
            check(path==8 and r==8*H and s==8*H and faced==false,c.name..": a face at 20, a floor at 8: 8 from the floor: "
                ..tostring(path))
            -- The same count on both: the floor's, not counted as a face.
            local tie=clear_rows();tie[1]=row(1,0,"hit",c.o);tie[9]=row(2,0,"hit",{t=10*H})
            r,s,src,path,faced=read(tie)
            check(path==10 and faced==false,c.name..": a face and a floor on the same step: not a face step")
            -- Ungated (a roll-off or slow take-off): a face refuses as a floor hit does.
            local only=clear_rows();only[1]=row(1,0,"hit",c.o)
            r,s,src=read(only,.5,0)
            check(r==10*H and s==10*H and src=="path",c.name..": a roll-off is refused by a face: "..tostring(r and r/H))
            -- With the flat rule standing (27.163 steps) a face 17 steps off it decides.
            local flat=C.time_left(1,3.39,1.2,.3)
            r,s,src=tl(with(only),v,1,3.39,1.2,.3)
            check(r==10*H and s==10*H and src=="path",c.name..": beyond the dead band the face decides")
            -- Inside the dead band the flat rule stands, and the step counts as a face step.
            local near=clear_rows();near[1]=row(1,1,"hit",{normal=c.o.normal,sv=c.o.sv,t=27*H})
            r,s,src,path,faced=tl(with(near),v,1,3.39,1.2,.3)
            check(path==27 and r==flat and s==flat and src=="flat" and faced==true,c.name..": a face at 27 steps, inside "
                .."the dead band: the flat rule stands and the face is counted: "..tostring(src).." "..tostring(faced))
        end
        -- A face counts at the arc's own time, never by the landing law: a level normal facing the bike, its plane 1 m
        -- off along the travel and the bike closing at 2 m/s (the law would say about 30 steps), hit at 10 steps.
        local wall=clear_rows();wall[1]=row(1,0,"hit",{normal={0,0,-1},gap=1,t=10*H})
        check(C._touch_steps(1,2,0)>=25,"the landing law from the wall's plane is far later: "..tostring(C._touch_steps(1,2,0)))
        r,s,src,path,faced=read(wall)
        check(path==10 and r==10*H and s==10*H and faced==true,"a wall 1 m off hit at 10 steps: 10, the arc's time: "
            ..tostring(path))
        -- An unknown row: that hub gives nothing and the bound is off.
        local unknown=clear_rows();unknown[1]=row(1,0,"unknown")
        r,s,src,path=read(unknown)
        check(r==nil and s==nil and path==nil,"an unknown row: no estimate and no bound")
        unknown[10]=row(2,1,"hit",{t=30*H})
        r,s,src,path=read(unknown)
        check(path==30 and r==30*H,"an unknown row on one hub, a floor on the other: the other's estimate")
        -- A hub stops at its first row that is not clear: a floor hit behind an unknown row is not read.
        local behind=clear_rows();behind[1]=row(1,0,"unknown");behind[2]=row(1,1,"hit",{t=12*H})
        r,s,src,path=read(behind)
        check(path==nil and r==nil,"a floor behind an unknown row on the same hub is not read")
        -- All clear: the bound.
        r,s,src=read(clear_rows())
        check(r==30*H and src=="bound","all clear gives the bound of T .5 s: "..tostring(r and r/H))
        -- The later of the arc's time and the law from the gap: a hit 2 steps out on a gap of 0.5 m at 2 m/s down.
        local gap=clear_rows();gap[1]=row(1,0,"hit",{t=2*H,gap=.5})
        r,s,src,path=read(gap)
        check(path==C._touch_steps(.5,2,G),"the law from the gap when it is later than the arc: "..tostring(path))
    end)
    -- T7's pinned decision (round eighteen's review: in the walker RAY_TRUST_STEPS = 0 changed no drawn line, because
    -- the sim's path is the true touch and the flat rule a fraction of a step after it). Here the path is set by hand
    -- 1 to 3 steps off the flat rule. An edge of exactly 2 steps cannot be made in doubles (fixer\edge_search.py found
    -- none over 4 take-off speeds, 26 step counts and 129 nudges of a unit in the last place each), so '>=' in place
    -- of '>' cannot change a value and is not pinned.
    case("T7 the dead band: a path within 2 steps of the flat rule leaves it standing, beyond 2 it decides",function()
        local tl=C._touch_left
        local v={0,-2,2}
        local flat=C.time_left(1,3.39,1.2,.3)
        check(math.abs(flat/H-27.163)<.001,"the flat rule says 27.163 steps: "..flat/H)
        local function at(k) local rows=clear_rows();rows[2]=row(1,1,"hit",{t=k*H});return {landing=landing_of(rows)} end
        for _,k in ipairs({26,27,28,29}) do
            local r,s,src,path=tl(at(k),v,1,3.39,1.2,.3)
            check(path==k and r==flat and s==flat and src=="flat",string.format("a path of %d steps, %.3f from the flat "
                .."rule: the flat rule stands (%s, %s)",k,math.abs(k-flat/H),tostring(src),tostring(r and r/H)))
        end
        for _,k in ipairs({24,25,30,31}) do
            local r,s,src,path=tl(at(k),v,1,3.39,1.2,.3)
            check(path==k and r==k*H and s==k*H and src=="path",string.format("a path of %d steps, %.3f from the flat "
                .."rule: the path decides (%s, %s)",k,math.abs(k-flat/H),tostring(src),tostring(r and r/H)))
        end
        -- And a pick it decides: the bar on the 3.39 m/s hop where the flat rule leaves a step under its NEED. A path
        -- one step over NEED is within the dead band and the bar is refused as today; three over, it starts.
        local b,vy,touch=FLAT[1],FLAT[2],FLAT[3]
        local need=steps_of(C.need.bar)
        local pick
        for k=1,touch-1 do
            local left=C.time_left(1,vy[1],1+b[k+1]-b[1],k*H)
            if left and left/H<need and left/H>need-1 then pick=k;break end
        end
        check(pick~=nil and vy[pick+1]<0,"a pick where the flat rule is under NEED by less than a step, falling")
        for _,extra in ipairs({1,3}) do
            local a=fly(b,vy,touch,function(k)
                if k~=pick then return {} end
                local rows=clear_rows();rows[2]=row(1,1,"hit",{t=(need+extra)*H});return {landing=landing_of(rows)}
            end,{[pick]=34})
            local c=a:counts()
            local want=extra==1 and 1 or 0
            check(c.too_late==want and c.started_barspin==1-want,string.format("bar at %d, path NEED+%d: refused %d",
                pick,extra,c.too_late))
        end
    end)
    case("T11 a sloped still floor: the law along its normal, with gravity's share along it",function()
        local tl=C._touch_left
        local function truth(gap,approach,accel)
            local s,u,k=gap,approach,0
            while true do
                u+=accel*H
                if s<=LAW.approach_gap then u=math.min(u,descent_cap(s)) end
                s-=u*H;k+=1
                if s<=LAW.contact_gap then return k end
            end
        end
        local a=math.rad(40)
        local nrm={0,math.cos(a),-math.sin(a)}
        local v={0,-1,3}
        local rows=clear_rows();rows[1]=row(1,0,"hit",{normal=nrm,gap=2,t=2*H})
        local _,_,src,path=tl({landing=landing_of(rows,{T=2})},v,1,3.39,.5,.4)
        local approach=-(v[2]*nrm[2]+v[3]*nrm[3])
        local want=truth(2,approach,G*nrm[2])
        check(want~=truth(2,approach,G),"the slope's share of gravity changes the count: "..want)
        check(path==want and src=="path","a 40 degree still floor 2 m off: "..tostring(path).." against "..want)
    end)
    -- The landing record is one flight's: emptied at each take-off, and when support is invalidated (after which
    -- no preview is adopted until neutral ground, so the next flight may have no take-off adopt to empty it).
    case("A5 the landing record starts again on each take-off and on an invalidation",function()
        local b,vy,touch=DROP[1],DROP[2],DROP[3]
        local f=fixture(check)
        f:step(true)
        local function flight(contact)
            for k=0,touch do
                local o=contact and contact(k) or {}
                f:step(k==touch,255,{y=1+b[k+1]-b[1],vy=vy[k+1],landing=o.landing})
            end
            for _=1,5 do f:step(true) end
            return f.adapter:landing()
        end
        local first=flight(function(k) return {landing=path_landing(b[k+1],vy[k+1],-2)} end)
        check(first.path>0 and first.first_path_step~=nil,"the first flight's path: "..first.path)
        local second=flight(nil)
        check(second.path==0 and second.bound==0 and second.wheel==0 and second.first_path_step==nil
            and second.flat==touch-1,string.format("the second flight alone: flat %d, path %d, first %s",
            second.flat,second.path,tostring(second.first_path_step)))
        local third=flight(function(k) return {landing=path_landing(b[k+1],vy[k+1],-2)} end)
        check(third.path>0,"a third flight with the path: "..third.path)
        f.n+=1
        local raw=f:make(f.n,true)
        check(f.adapter:invalidate_support(raw,"constructed invalidation")==true,"support is invalidated")
        local after=f.adapter:landing()
        check(after.flat==0 and after.path==0 and after.bound==0 and after.wheel==0 and after.face==0
            and after.first_path_step==nil,
            string.format("after the invalidation: flat %d, path %d, first %s",after.flat,after.path,
            tostring(after.first_path_step)))
    end)
    case("T12 whole steps at the game's step: exactly NEED is accepted, NEED-1 refused",function()
        for _,kind in ipairs({KINDS[1],KINDS[6]}) do
            local need=steps_of(C.need[kind.need])
            for _,k in ipairs({need,need-1}) do
                local f=fixture(check)
                f.h=H32
                f:step(true)
                f:step(false,255,{y=1,vy=3.39})
                for _=1,3 do f:step(false,255,{y=1.1,vy=3}) end
                -- Under the take-off height, falling at 3 m/s: the flat rule has nothing, the path says k steps.
                local rows=clear_rows();rows[1]=row(1,0,"hit",{t=k*H})
                local receipt=f:step(false,kind.id,{y=.5,vy=-3,landing=landing_of(rows,{T=1})})
                check(f.last_raw.seconds==H32,"the frames carry the game's step")
                local c=f.adapter:counts()
                local want=k==need and 0 or 1
                check(receipt~=nil and c.too_late==want and c[kind.started]==1-want,
                    string.format("%d with a path of %d steps (NEED %d): refused %d",kind.id,k,need,c.too_late))
            end
        end
    end)
    case("A5 the landing record: the source of each air step and the first path hit",function()
        local b,vy,touch=DROP[1],DROP[2],DROP[3]
        -- Steps 1 to 9 no path data, 10 to 19 the path, then all clear with T short, then wheel rows only.
        local first
        local function mixed(k)
            local gap=b[k+1]+2
            if k>=10 and k<20 then return {landing=path_landing(b[k+1],vy[k+1],-2)} end
            if k>=20 and k<30 then return {landing=landing_of(clear_rows(),{T=10*H})} end
            if k>=30 then return {samples=wheel_samples(gap)} end
            return {}
        end
        local a,seen=fly(b,vy,touch,mixed)
        local L=a:landing()
        check(table.isfrozen(L) and rawequal(L,a:landing()),"the same frozen record until it changes")
        check(L.flat+L.path+L.bound+L.wheel==touch-1,"every air step after the take-off sample is counted: "
            ..(L.flat+L.path+L.bound+L.wheel).." of "..(touch-1))
        check(L.first_path_step==10,"the first path hit is on step 10: "..tostring(L.first_path_step))
        check(L.path>0 and L.bound==0 and L.wheel>0 and L.flat>=9,
            string.format("flat %d, path %d, bound %d, wheel %d",L.flat,L.path,L.bound,L.wheel))
        -- On steps 20 to 29 the flat rule still stands while the body is over its take-off height.
        -- A quiet flight's counts stay the same table on every air step: Ride reads a new one as a trick flight.
        for k=2,touch do check(rawequal(seen[k].counts,seen[1].counts),"no count changes on a quiet flight: "..k) end
        -- The flat hop with no path data: flat only, and no first path hit.
        local fb,fvy,ftouch=FLAT[1],FLAT[2],FLAT[3]
        local plain=fly(fb,fvy,ftouch,nil):landing()
        check(plain.flat==ftouch-1 and plain.path==0 and plain.bound==0 and plain.wheel==0 and plain.face==0
            and plain.first_path_step==nil,"a flat hop with no path data is decided by flat only")
    end)
    -- Amendment 1 (A2'): the cushion is counted from what the hub's own wheel ray says. Each case is one floor hit on
    -- hub 1's path (a plane gap metres under the tyre, the hub at y 1, falling at 2 m/s, the arc's time 2 steps so the
    -- landing law decides), hub 2's rows clear, and hub 1's wheel sample as Ride builds it. The truths are counted
    -- here by brute force: before, the count before the amendment (the gap floored at 0, the cushion against the
    -- plane, down at the contact gap); kerb, the earliest the tyre can be down (the gap as it is, the cushion against a
    -- floor lead metres further off or none for false, down at the contact gap and moving toward it).
    local function before(gap,approach,accel)
        local s,u,k=math.max(gap,0),approach,0
        while true do
            u+=accel*H
            if s<=LAW.approach_gap then u=math.min(u,descent_cap(s)) end
            s-=u*H;k+=1
            if s<=LAW.contact_gap then return k end
        end
    end
    local function kerb(gap,approach,accel,lead)
        local s,u,k=gap,approach,0
        while true do
            u+=accel*H
            if lead and s+lead>0 and s+lead<=LAW.approach_gap then u=math.min(u,descent_cap(s+lead)) end
            s-=u*H;k+=1
            if s<=LAW.contact_gap and u>0 then return k end
            assert(k<600,"the kerb truth ends")
        end
    end
    -- A hand-built table with hub 1's floor hit at time t (seconds) and gap, the new fields as given (nil: left out).
    local function one_hit(gap,t,extra)
        local rows,seg=clear_rows(),math.min(7,math.floor(t/.25))
        rows[seg+1]=row(1,seg,"hit",{t=t,gap=gap})
        return landing_of(rows,extra)
    end
    -- Hub 1's wheel sample: a still floor hit dist metres down the wheel ray from the hub (row()'s centre, y 1) at a
    -- separation, or clear; hub 2's is clear.
    local function sample_hit(dist,separation,normal)
        return table.freeze({table.freeze({contact=table.freeze({status="hit",point=table.freeze({0,1-dist,0}),
            normal=normal or table.freeze({0,1,0}),surface_velocity=table.freeze({0,0,0})}),separation=separation,
            wheel_center=table.freeze({0,1,0})}),table.freeze({contact=table.freeze({status="clear"})})})
    end
    local CLEAR_SAMPLES=table.freeze({table.freeze({contact=table.freeze({status="clear"})}),
        table.freeze({contact=table.freeze({status="clear"})})})
    local NATIVE_CLEAR={wheel_extra=.15,wheel_clear=table.freeze({true,true})}
    local UNREAD={wheel_extra=.15,wheel_clear=table.freeze({false,false})}
    local V={0,-2,2}
    local function path_of(landing,samples,v)
        local _,_,_,path=C._touch_left({landing=landing,samples=samples},v or V,1,3.39,.5,.4)
        return path
    end
    case("A2' the same plane under the wheel, a lower floor, and a clear wheel inside its reach",function()
        -- The same plane: the wheel ray meets the hit's own plane, 0.3 m under the tyre (0.6 m down from the hub).
        local same=path_of(one_hit(.3,2*H,NATIVE_CLEAR),sample_hit(.6,.3))
        check(same==before(.3,2,G),"the same plane: the count before the amendment: "..tostring(same).." against "
            ..before(.3,2,G))
        -- A still floor 0.2 m lower under the wheel (the low ground before a kerb), parallel to the plane 0.2 m under
        -- the tyre, falling at 6 m/s: the cushion is counted against that floor. At this speed the four counts differ,
        -- so each wrong lead shows.
        local fast={0,-6,2}
        local low=path_of(one_hit(.2,H,NATIVE_CLEAR),sample_hit(.7,.4),fast)
        local want=kerb(.2,6,G,.2)
        check(want~=before(.2,6,G) and want~=kerb(.2,6,G,false) and want~=kerb(.2,6,G,.4),string.format(
            "the lower floor's count %d differs from the count before (%d), no cushion (%d) and a lead of the whole "
            .."separation (%d)",want,before(.2,6,G),kerb(.2,6,G,false),kerb(.2,6,G,.4)))
        check(low==want,"a floor 0.2 m lower under the wheel: the cushion against it: "..tostring(low).." against "..want)
        -- The same lower floor tilted 10 degrees: no cushion at all.
        local a=math.rad(10)
        local tilted=path_of(one_hit(.2,H,NATIVE_CLEAR),sample_hit(.7,.4,table.freeze({0,math.cos(a),math.sin(a)})),fast)
        check(tilted==kerb(.2,6,G,false),"a lower floor not parallel to the plane: no cushion: "..tostring(tilted))
        -- The wheel ray natively clear with the plane inside its reach (0.1 m under the tyre, the reach 0.15): no cushion.
        local clear=path_of(one_hit(.1,2*H,NATIVE_CLEAR),CLEAR_SAMPLES)
        check(kerb(.1,2,G,false)~=before(.1,2,G) and clear==kerb(.1,2,G,false),string.format(
            "a natively clear wheel with the plane in reach: no cushion, %s against %d (before: %d)",tostring(clear),
            kerb(.1,2,G,false),before(.1,2,G)))
    end)
    case("A2' the count before the amendment: beyond the reach, over a ledge, an unreadable wheel, no samples",function()
        -- The plane beyond the clear wheel ray's reach (a 2 m drop, 1.8 m under the tyre): the ray says nothing of it.
        local drop=path_of(one_hit(1.8,2*H,NATIVE_CLEAR),CLEAR_SAMPLES)
        check(before(1.8,2,G)~=kerb(1.8,2,G,false) and drop==before(1.8,2,G),string.format(
            "a natively clear wheel, the plane beyond its reach: %s against %d (no cushion: %d)",tostring(drop),
            before(1.8,2,G),kerb(1.8,2,G,false)))
        -- The wheel over a ledge above the plane (the ray meets the ledge 0.3 m down; the plane is 1.3 m down).
        local ledge=path_of(one_hit(1,2*H,NATIVE_CLEAR),sample_hit(.3,0))
        check(ledge==before(1,2,G) and before(1,2,G)~=kerb(1,2,G,false),"over a ledge: the count before: "..tostring(ledge))
        -- An unreadable wheel: a clear sample Ride did not mark natively clear (wheel_contacts made it clear).
        local want=before(.1,2,G)
        local unread=path_of(one_hit(.1,2*H,UNREAD),CLEAR_SAMPLES)
        check(unread==want,"an unreadable wheel: the count before: "..tostring(unread).." against "..want)
        -- No samples, a table without the two new fields, a malformed sample, a reach that is not a number.
        check(path_of(one_hit(.1,2*H,NATIVE_CLEAR),nil)==want,"no samples: the count before")
        check(path_of(one_hit(.1,2*H),CLEAR_SAMPLES)==want,"a table without wheel_extra and wheel_clear: the count before")
        local bad=table.freeze({table.freeze({contact=table.freeze({status="hit",normal=table.freeze({0,1,0})}),
            separation=.1})})
        check(path_of(one_hit(.1,2*H,NATIVE_CLEAR),bad)==want,"a hit sample with no point or centre: the count before")
        check(path_of(one_hit(.1,2*H,{wheel_extra="far",wheel_clear=table.freeze({true,true})}),CLEAR_SAMPLES)==want,
            "a reach that is not a number: the count before")
    end)
    -- A tyre under the plane and rising, with no cushion (a natively clear wheel, the plane in its reach): within one
    -- step of the ballistic time to come back down to the plane (amendment 1's 16.1, 21.0, 26.4 and 32.4 steps).
    case("A2' a tyre under the plane and rising is not down: within a step of the ballistic truth",function()
        for i,c in ipairs({{-.05,1.5,16.1},{-.10,2.0,21.0},{-.15,2.5,26.4},{-.19,3.0,32.4}}) do
            local gap,up,listed=c[1],c[2],c[3]
            local t=(up+math.sqrt(up*up+2*G*gap))/G
            check(math.abs(t/H-listed)<.05,string.format("the ballistic truth for %.2f m under at %.1f m/s: %.2f steps",
                -gap,up,t/H))
            -- touch_steps alone is the law's own steps, speed first then height, down at the contact gap: 15, 20, 26 and
            -- 32 steps, from 1.08 to 0.43 of a step before the ballistic time (early, the side the amendment allows).
            -- It is held to the brute-force count of the same steps; the ballistic bound is the adapter's estimate's.
            local k=C._touch_steps(gap,-up,G,false)
            check(k~=nil and k==kerb(gap,-up,G,false) and k<=t/H,string.format("touch_steps: %s steps against the law's %d "
                .."(ballistic %.2f)",tostring(k),kerb(gap,-up,G,false),t/H))
            -- Through the adapter: the hit at the arc's time on its chord, the wheel natively clear.
            local _,_,_,path=C._touch_left({landing=one_hit(gap,t,NATIVE_CLEAR),samples=CLEAR_SAMPLES},{0,up,2},1,3.39,
                .5,.4)
            check(path~=nil and math.abs(path-t/H)<=1,string.format("case %d through the adapter: %s steps against %.2f",
                i,tostring(path),t/H))
        end
        -- The lead's own forms: 0 and nil are the count before, byte for byte; false never cushions.
        for _,c in ipairs({{.5,0},{.63,0},{.64,8},{.004,-3},{1.5,7}}) do
            check(C._touch_steps(c[1],c[2],G,0)==C._touch_steps(c[1],c[2],G) and C._touch_steps(c[1],c[2],G,0)==before(c[1],c[2],G),
                "a lead of 0 is the count before: "..c[1].." "..c[2])
        end
    end)
    -- A5' as amendment 2 has it: the record's face counts the steps whose path estimate came from a hit that is not a
    -- floor; the source is what decided ('path' beyond the dead band, 'flat' inside it).
    case("A5' a face step: the path estimate came from a face, whatever decided",function()
        local tl=C._touch_left
        local rows=clear_rows();rows[1]=row(1,0,"hit",{normal={0,.45,math.sqrt(1-.45*.45)},t=10*H})
        local r,s,src,path,faced=tl({landing=landing_of(rows,{T=2})},{0,-2,2},1,3.39,1.2,.3)
        check(r==10*H and s==10*H and src=="path" and path==10 and faced==true,string.format(
            "a face 17 steps inside the flat rule's touch decides: the source is %s, faced %s",tostring(src),tostring(faced)))
        -- A face whose count is later than the other hub's floor is not counted.
        local late=clear_rows();late[4]=row(1,3,"hit",{normal={0,.45,math.sqrt(1-.45*.45)},t=.9});late[9]=row(2,0,"hit",{t=6*H})
        local _,_,src2,path2,faced2=tl({landing=landing_of(late,{T=2})},{0,-2,2},1,3.39,1.2,.3)
        check(path2==6 and src2=="path" and faced2==false,"a face beyond the other hub's floor: not counted")
        -- Through the adapter, on the flat flight: the face on step 5 alone decides that step and is counted.
        local b,vy,touch=FLAT[1],FLAT[2],FLAT[3]
        local a=fly(b,vy,touch,function(k)
            if k~=5 then return {} end
            return {landing=landing_of(rows,{T=2})}
        end)
        local L=a:landing()
        check(L.face==1 and L.flat==touch-2 and L.path==1 and L.bound==0 and L.first_path_step==5,string.format(
            "the record: flat %d of %d, face %d, path %d, first %s",L.flat,touch-2,L.face,L.path,tostring(L.first_path_step)))
    end)
    -- Amendment 2: the adapter reads 16 rows as eight a hub, a hit on the last row of either hub included, and any
    -- other row count is not path data (round eighteen's first layout, 8 rows four a hub, among them).
    case("A2'' 16 rows are eight a hub; 8 rows are not path data",function()
        local tl=C._touch_left
        local last1=clear_rows();last1[8]=row(1,7,"hit",{t=1.8})
        local _,_,src,path=tl({landing=landing_of(last1,{T=2})},{0,-2,2},1,3.39,.5,.4)
        check(path==108 and src=="path","hub 1's eighth row: "..tostring(path))
        local last2=clear_rows();last2[16]=row(2,7,"hit",{t=1.9})
        _,_,src,path=tl({landing=landing_of(last2,{T=2})},{0,-2,2},1,3.39,.5,.4)
        check(path==114 and src=="path","hub 2's eighth row: "..tostring(path))
        -- Hub 1's eighth row is not read as hub 2's first: a floor on row 9 is hub 2's.
        local first2=clear_rows();first2[9]=row(2,0,"hit",{t=4*H});first2[8]=row(1,7,"unknown")
        _,_,src,path=tl({landing=landing_of(first2,{T=2})},{0,-2,2},1,3.39,.5,.4)
        check(path==4,"row 9 is hub 2's first: "..tostring(path))
        -- The old layout: 8 rows, four a hub, a floor at 10 steps on the first. Not path data: no estimate, no bound,
        -- and the refusal is the flat rule's (nil under the take-off height).
        local old={}
        for hub=1,2 do for seg=0,3 do old[#old+1]=row(hub,seg,"clear") end end
        old[1]=row(1,0,"hit",{t=10*H})
        local r,s
        r,s,src,path=tl({landing=landing_of(old,{T=2})},{0,-2,2},1,3.39,.5,.4)
        check(path==nil and r==nil and s==nil and src=="flat","8 rows are not path data: "..tostring(path).." "..tostring(src))
        local flat=C.time_left(1,3.39,1.2,.3)
        r,s,src,path=tl({landing=landing_of(old,{T=2})},{0,-2,2},1,3.39,1.2,.3)
        check(path==nil and r==flat and s==flat and src=="flat","8 rows with the flat rule: the flat rule's")
    end)
    -- The test gaps the first review left (amendment 1). T9's slack: a bound in whole game steps, carried a game step,
    -- is k game steps less a hair under the adapter's 1/60 each; without the 1e-6 it reads a step short. Built from the
    -- float32 step 0x3C888888 for 11 steps and carried one: 10 steps, 9.99999940 of the adapter's.
    case("T9 the bound's whole-step slack at the game's step",function()
        local tl=C._touch_left
        local L=landing_of(clear_rows(),{T=11*H32,carried=true,carried_seconds=H32})
        local r,s,src=tl({landing=L},{0,-2,2},1,3.39,.5,.4)
        check(math.floor((11*H32-H32)/H)==9,"without the slack the bound is 9 steps")
        check(r==10*H and s==10*H and src=="bound","10 game steps left read as 10: "..tostring(r and r/H))
    end)
    -- The re-grip's whole-step slack (regrip_of): a turn coming round with a path of exactly n + TOUCH_MARGIN_STEPS
    -- steps re-grips in n steps. In the adapter's 1/60 a whole-step value k/60*60 is exact for every k a re-grip can
    -- see (k up to 6; 31 is the first that is not, and it clamps to 4 either way), so removing the slack changes no
    -- value; a slack the wrong way (n-1 steps) or a ceil (n+1) does.
    case("the re-grip's whole-step slack: a path of n + TOUCH_MARGIN_STEPS steps re-grips in n",function()
        local M,blend,regrip_of=C.touch_margin_steps,C.catch_blend,C._regrip_of
        check(type(regrip_of)=="function" and M==2,"the re-grip and the margin are exported")
        for n=2,4 do
            check(math.abs(regrip_of((n+M)*H,true)-n*blend/4)<1e-12,n.." + margin steps: "..regrip_of((n+M)*H,true)/blend*4)
        end
        check(math.abs(regrip_of((3+M)*H-1e-5,true)-2*blend/4)<1e-12,"10 microseconds under 5 steps re-grips in 2")
        -- Through the adapter: a barspin picked with 30 steps of path, coming round where the path says 5.
        local b,vy,touch=FLAT[1],FLAT[2],FLAT[3]
        local function at(k)
            local rows=clear_rows();rows[2]=row(1,1,"hit",{t=k*H});return {landing=landing_of(rows)}
        end
        local f=fixture(check)
        f:step(true)
        local releases,pick={},5
        for k=0,touch do
            local o=k==pick and at(30) or k>pick and at(5) or {}
            local receipt=f:step(k==touch,k==pick and 34 or 255,{y=1+b[k+1]-b[1],vy=vy[k+1],landing=o.landing})
            releases[k]=receipt.visual_targets.barspin_release
        end
        check(f.adapter:counts().started_barspin==1,"the barspin starts")
        -- The turn's release stays at 1 until it comes round; a re-grip of 3 quarters of CATCH_BLEND then takes it down
        -- a step at a time and ends on its third step (2 would end on the second, 4 on the fourth).
        local caught
        for k=pick+1,touch-1 do if releases[k]==1 and releases[k+1]<1 then caught=k;break end end
        check(caught~=nil,"the turn comes round in the air")
        local regrip=3*blend/4
        check(math.abs(releases[caught+1]-(regrip-H)/regrip)<1e-9 and releases[caught+2]>0 and releases[caught+3]==0,
            string.format("a 3-step re-grip: %.4f %.4f %.4f",releases[caught+1],releases[caught+2],releases[caught+3]))
    end)
    -- Core's landing line on its own (amendment 1's test gap): the exact text with both sides, zeros for a side the
    -- record lacks, and no line for a record with neither.
    case("Core's landing line: both sides, one side, neither",function()
        local Core=require("./one_hander_integration_tests").core_fixture
        local k=Core(true,{log=true});k.start()
        local function record(extra)
            local f={number=1,air=.75,rise=.61,up=3.39,hop="quick",tricks=table.freeze({}),too_late=0,no_modifier=0,
                unbuilt=0,same=0,busy=0,unprimed=0,invalidated=0,not_started=0,mid_turn=0}
            for key,v in pairs(extra) do f[key]=v end
            return table.freeze({last_flight=table.freeze(f)})
        end
        local FLIGHT="[BMX] Air 0.75 s, rise 0.61 m, up 3.39 m/s, hop R3: no trick; refused: too_late 0, no_modifier 0, "
            .."unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0"
        k.air_tricks=record({landing_rays=table.freeze({fresh=30,carried=12,refused=1,unread=2,skipped=3}),
            landing_decided=table.freeze({flat=10,path=36,bound=1,wheel=1,face=7,first_path_step=4})});k.tick(17)
        check(#k.logs==2 and k.logs[1]==FLIGHT,"the flight line first, unchanged: "..tostring(k.logs[1]))
        check(k.logs[2]=="[BMX] Landing rays: fresh 30, carried 12, refused 1, unread 2, skipped 3; decided by flat 10, "
            .."path 36, bound 1, wheel 1; face 7; first path hit on step 4","both sides: "..tostring(k.logs[2]))
        k.air_tricks=record({landing_rays=table.freeze({fresh=5,carried=4,refused=0,unread=0,skipped=1})});k.tick(17)
        check(#k.logs==4 and k.logs[4]=="[BMX] Landing rays: fresh 5, carried 4, refused 0, unread 0, skipped 1; decided "
            .."by flat 0, path 0, bound 0, wheel 0; face 0; first path hit on step -","the rays alone: "..tostring(k.logs[4]))
        k.air_tricks=record({landing_decided=table.freeze({flat=44,path=0,bound=0,wheel=0,face=0})});k.tick(17)
        check(#k.logs==6 and k.logs[6]=="[BMX] Landing rays: fresh 0, carried 0, refused 0, unread 0, skipped 0; decided "
            .."by flat 44, path 0, bound 0, wheel 0; face 0; first path hit on step -","the sources alone: "..tostring(k.logs[6]))
        k.air_tricks=record({});k.tick(17)
        check(#k.logs==7 and k.logs[7]==FLIGHT,"neither: the flight line and no landing line: "..tostring(k.logs[8]))
        k.core:request_stop("constructed landing line cleanup")
    end)
    -- Amendment 1's second review: seven cases, each for a mutant the suites let through (the test README lists
    -- them).
    -- The two 1 mm slacks: a wheel floor 0.5 mm further than the plane is the same plane (float noise between the
    -- path's hit and the wheel ray's hit on one floor), and a plane 0.5 mm inside the reach's last millimetre is not
    -- read as inside it. A reach that is not finite says nothing.
    case("A2' the 1 mm slacks: through the plane, and the reach",function()
        local same=path_of(one_hit(.3,2*H,NATIVE_CLEAR),sample_hit(.6+5e-4,.3))
        check(before(.3,2,G)~=kerb(.3,2,G,false) and same==before(.3,2,G),string.format(
            "the wheel's floor 0.5 mm past the plane is the plane: %s against %d (no cushion: %d)",tostring(same),
            before(.3,2,G),kerb(.3,2,G,false)))
        local gap=NATIVE_CLEAR.wheel_extra-5e-4
        local edge=path_of(one_hit(gap,2*H,NATIVE_CLEAR),CLEAR_SAMPLES)
        check(before(gap,2,G)~=kerb(gap,2,G,false) and edge==before(gap,2,G),string.format(
            "a plane 0.5 mm short of the reach's end is beyond it: %s against %d (no cushion: %d)",tostring(edge),
            before(gap,2,G),kerb(gap,2,G,false)))
        for _,extra in ipairs({math.huge,0/0}) do
            check(path_of(one_hit(.1,2*H,{wheel_extra=extra,wheel_clear=table.freeze({true,true})}),CLEAR_SAMPLES)
                ==before(.1,2,G),"a reach of "..tostring(extra).." says nothing: the count before")
        end
    end)
    -- wheel_clear is read for the hub whose path hit it is: hub 1's hit with only hub 2 natively clear is the count
    -- before; with only hub 1 natively clear it is the count with no cushion.
    case("A2' wheel_clear is read for the hit's own hub",function()
        local only2={wheel_extra=.15,wheel_clear=table.freeze({false,true})}
        local only1={wheel_extra=.15,wheel_clear=table.freeze({true,false})}
        local a=path_of(one_hit(.1,2*H,only2),CLEAR_SAMPLES)
        local b=path_of(one_hit(.1,2*H,only1),CLEAR_SAMPLES)
        check(a==before(.1,2,G),"hub 1 not natively clear: the count before: "..tostring(a))
        check(b==kerb(.1,2,G,false),"hub 1 natively clear: no cushion: "..tostring(b))
    end)
    -- A floor-like plane tilted 20 degrees: dist_p runs down the gravity ray, (gap + radius) / n[2]. The wheel ray
    -- meeting that same plane is the count before (with the plane's own approach and gravity); a parallel floor 2 cm
    -- lower along the normal is kerb-like with a lead of 2 cm.
    case("A2' a tilted plane: the distance down the wheel ray is along gravity",function()
        local a=math.rad(20)
        local nrm=table.freeze({0,math.cos(a),-math.sin(a)})
        local gap=.2
        local rows=clear_rows();rows[1]=row(1,0,"hit",{t=2*H,gap=gap,normal=nrm})
        local L=landing_of(rows,NATIVE_CLEAR)
        local d=(gap+RADIUS)/nrm[2]
        local approach=-(V[1]*nrm[1]+V[2]*nrm[2]+V[3]*nrm[3])
        local accel=G*nrm[2]
        local same=path_of(L,sample_hit(d,gap,nrm))
        check(same==before(gap,approach,accel),string.format("the same tilted plane: %s against %d",tostring(same),
            before(gap,approach,accel)))
        local low=path_of(L,sample_hit(d+.02/nrm[2],gap+.02,nrm))
        local want=kerb(gap,approach,accel,.02)
        check(want~=before(gap,approach,accel) and low==want,string.format(
            "a parallel floor 2 cm lower: lead 0.02, %s against %d (before: %d)",tostring(low),want,before(gap,approach,accel)))
    end)
    -- Each hub's count takes its own lead: hub 1 over its own plane (lead 0) far off, hub 2 natively clear with its
    -- plane inside the reach (no cushion) and nearer, so the path is hub 2's count with no cushion.
    case("A2' each hub's count takes that hub's own lead",function()
        local rows=clear_rows()
        rows[1]=row(1,0,"hit",{t=2*H,gap=.5});rows[9]=row(2,0,"hit",{t=2*H,gap=.1})
        local samples=table.freeze({sample_hit(.8,.5)[1],table.freeze({contact=table.freeze({status="clear"})})})
        local got=path_of(landing_of(rows,NATIVE_CLEAR),samples)
        local want=math.min(before(.5,2,G),kerb(.1,2,G,false))
        check(want~=math.min(before(.5,2,G),before(.1,2,G)) and got==want,string.format(
            "hub 2 with no cushion: %s against %d",tostring(got),want))
    end)
    -- The lead 0 count floors the gap: a tyre under its plane with lead 0 (an unreadable wheel) and the hit right now
    -- (the arc's count 0) is 1 step, the count before's, not the arc's 0.
    case("A2' lead 0 floors a gap under the plane",function()
        local got=path_of(one_hit(-.1,0,UNREAD),CLEAR_SAMPLES)
        check(got==1 and before(-.1,2,G)==1,"an unreadable wheel 0.1 m under the plane, hit now: "..tostring(got))
        -- And rising at 0.7 m/s from 0.5 mm under it: the count from gap 0 (8 steps; 7 from the gap as it is).
        local up=path_of(one_hit(-.0005,0,UNREAD),CLEAR_SAMPLES,{0,.7,2})
        check(up==before(-.0005,-.7,G) and up==8,"an unreadable wheel 0.5 mm under the plane, rising at 0.7 m/s: "
            ..tostring(up).." against "..before(-.0005,-.7,G))
    end)
    -- The kerb-like loop's edges, against the brute-force count: a tyre on the plane whose speed toward it is exactly
    -- 0 after the step is not down (u > 0, not u >= 0); and no cushion once s + lead is not over 0 (a tyre under the
    -- lower floor), where the square root would be of a negative number.
    case("A2' the kerb-like loop's edges: u exactly 0, and s + lead under 0",function()
        local ts=C._touch_steps
        local still=ts(0,-(G*H),G,false)
        check(still==2 and still==kerb(0,-(G*H),G,false),"a speed of exactly 0 on the plane is not down: "..tostring(still))
        local under=ts(-.3,-1,G,.2)
        check(under==kerb(-.3,-1,G,.2) and under==under,"s + lead under 0, not cushioned: "..tostring(under).." against "
            ..kerb(-.3,-1,G,.2))
    end)
    -- The face count restarts with each flight and at an invalidation.
    case("A5' the face count restarts at the next take-off and at an invalidation",function()
        local b,vy,touch=FLAT[1],FLAT[2],FLAT[3]
        local frows=clear_rows();frows[1]=row(1,0,"hit",{normal={0,.45,math.sqrt(1-.45*.45)},t=10*H})
        local function flight(f,face_at,stop_at)
            for k=0,stop_at or touch do
                local o={y=1+b[k+1]-b[1],vy=vy[k+1],landing=k==face_at and landing_of(frows,{T=2}) or nil}
                f:step(k==touch,255,o)
            end
        end
        local f=fixture(check)
        f:step(true)
        flight(f,5)
        check(f.adapter:landing().face==1,"the first flight's face: "..f.adapter:landing().face)
        f:step(true);f:step(true)
        flight(f,nil)
        local L=f.adapter:landing()
        check(L.face==0 and L.flat==touch-1,string.format("the second flight, with no face: face %d, flat %d",L.face,L.flat))
        local g=fixture(check)
        g:step(true)
        flight(g,5,8)
        check(g.adapter:landing().face==1,"a face before the invalidation")
        g.n+=1
        check(g.adapter:invalidate_support(g:make(g.n,true),"constructed invalidation")==true,"support is invalidated")
        check(g.adapter:landing().face==0,"after the invalidation: face "..g.adapter:landing().face)
    end)
    -- Amendment 2's review (amend2-review-tests): three cases for changes the other cases let through.
    -- A hit between two steps counts the later step: ka is a ceiling, for a face and a floor alike. A face hit 10.4
    -- steps along its arc is 11 steps off, never 10 (10 would let a pick start a step too late).
    case("A2'' review: a face or a floor 10.4 steps along the arc counts 11",function()
        local tl=C._touch_left
        local v={0,-2,2}
        local face=clear_rows();face[1]=row(1,0,"hit",{normal={0,0,-1},t=10.4*H})
        local r,s,src,path,faced=tl({landing=landing_of(face,{T=.5})},v,1,3.39,.5,.4)
        check(path==11 and r==11*H and s==11*H and src=="path" and faced==true,"a face at 10.4 steps: "..tostring(path))
        local floor=clear_rows();floor[1]=row(1,0,"hit",{t=10.4*H})
        r,s,src,path,faced=tl({landing=landing_of(floor,{T=.5})},v,1,3.39,.5,.4)
        check(path==11 and faced==false,"a floor at 10.4 steps, no gap: "..tostring(path))
    end)
    -- A carried table is a step old: a face the arc met on its first instant is now a step behind the tyre, and its
    -- count is 0, never -1 (a negative count would be a negative time left).
    case("A2'' review: a carried face behind the tyre counts 0",function()
        local tl=C._touch_left
        local rows=clear_rows();rows[1]=row(1,0,"hit",{normal={0,0,-1},t=0})
        local L=landing_of(rows,{T=.5,carried=true,carried_seconds=H})
        local r,s,src,path,faced=tl({landing=L},{0,-2,2},1,3.39,.5,.4)
        check(path==0 and r==0 and s==0 and src=="path" and faced==true,"a carried face at the tyre: "..tostring(path)
            .." "..tostring(r))
    end)
    -- A face row Ride could not fill (no position) gives that hub nothing, and it is not clear: no all-clear bound,
    -- as an unknown row. A bound there would let a held pose wait for a touch the rays never cleared.
    case("A2'' review: a face row without a position gives no estimate and no bound",function()
        local tl=C._touch_left
        local rows=clear_rows();rows[1]=row(1,0,"hit",{normal={0,0,-1},t=10*H});rows[1].position=nil
        local r,s,src,path=tl({landing=landing_of(rows,{T=.5})},{0,-2,2},1,3.39,.5,.4)
        check(path==nil and r==nil and s==nil,"no estimate, no bound: "..tostring(path).." "..tostring(s)
            .." "..tostring(src))
    end)
    -- Amendment 3 (A2'''): a face is a landing only for a tyre coming down onto it or near the top of its arc. Where
    -- the arc still rises at 1 m/s or more at the hit (v[2] - g t_hit, t_hit after a carried table's shift) the face
    -- itself gives no count or all-clear bound. Only a later descending hit on the top can count. In
    -- the walker a take-off just before a kerb sent the rising front tyre's path through the face under its top, and
    -- the estimate was 29 to 42 steps early (round18-20261129 contract-amend-3.md).
    case("A2''' a face met while the arc rises at 1 m/s or more gives that hub nothing",function()
        local tl=C._touch_left
        local FACE={0,0,-1}
        -- A face on hub 1 at 10 steps (t_hit 1/6 s); up is the body's upward speed now. At 4 m/s the arc rises at
        -- 2.37 m/s at the hit; at 2.5 m/s (the speed now is over 1, the speed at the hit .87 is under: the speed is the
        -- hit's, not the step's start); at 1.633 (level at the hit) and -2 (falling) it is a landing.
        local function face_rows() local rows=clear_rows();rows[1]=row(1,0,"hit",{normal=FACE,t=10*H});return rows end
        local function read(rows,up,y,extra) return tl({landing=landing_of(rows,extra or {T=.5})},{0,up,2},1,3.39,y or .5,.4) end
        -- Alone, gated, under the take-off height (no flat rule): nothing at all, and the bound is off.
        local r,s,src,path,faced=read(face_rows(),4)
        check(path==nil and r==nil and s==nil and faced==false,"a face met rising at 2.37 m/s alone: no estimate, no "
            .."bound, not a face step: "..tostring(path).." "..tostring(s).." "..tostring(src).." "..tostring(faced))
        -- Alone with the flat rule standing (y 1.2, 0.4 s in): the flat rule decides.
        local flat=C.time_left(1,3.39,1.2,.4)
        r,s,src,path,faced=read(face_rows(),4,1.2)
        check(path==nil and r==flat and s==flat and src=="flat" and faced==false,"a face met rising, the flat rule "
            .."standing: the flat rule's: "..tostring(src).." "..tostring(faced))
        -- The other hub's floor decides, exactly as with that hub's rows clear.
        local both=face_rows();both[9]=row(2,0,"hit",{t=20*H})
        local other=clear_rows();other[9]=row(2,0,"hit",{t=20*H})
        r,s,src,path,faced=read(both,4)
        local r0,s0,src0,path0=read(other,4)
        check(path~=nil and path==path0 and r==r0 and s==s0 and src==src0 and faced==false,"a face met rising and the "
            .."other hub's floor: the floor's count: "..tostring(path).." against "..tostring(path0))
        -- A hit behind the face while the tyre is still climbing cannot be the landing.
        local behind=face_rows();behind[2]=row(1,1,"hit",{t=20*H})
        r,s,src,path=read(behind,4)
        check(path==nil and r==nil and s==nil,"still rising beyond the face: "..tostring(path))
        -- Under 1 m/s at the hit, level there, and falling: the hub's landing, 10 steps, counted in face.
        for _,up in ipairs({2.5,1.633,-2}) do
            r,s,src,path,faced=read(face_rows(),up)
            check(path==10 and r==10*H and s==10*H and src=="path" and faced==true,string.format("up %.3f, the arc at "
                .."%.3f m/s at the hit: the hub's landing at 10: %s %s",up,up-G*10*H,tostring(path),tostring(faced)))
        end
        -- The threshold's side: a face at the tyre (t_hit 0), the arc rising at exactly 1 m/s gives nothing; a hair
        -- under 1 is a landing at 0.
        local at0=clear_rows();at0[1]=row(1,0,"hit",{normal=FACE,t=0})
        r,s,src,path,faced=read(at0,1)
        check(path==nil and r==nil and s==nil and faced==false,"rising at exactly 1 m/s: nothing: "..tostring(path))
        r,s,src,path,faced=read(at0,1-1e-9)
        check(path==0 and r==0 and s==0 and faced==true,"rising a hair under 1 m/s: a landing at 0: "..tostring(path))
        -- A carried table's shift moves the speed at the hit with it: a face at 15 steps (.25 s) with the body rising
        -- at 3.2 m/s meets it at .75 m/s, a landing; carried by .1 s the hit is .15 s on and the arc rises at 1.73.
        local seg1=clear_rows();seg1[2]=row(1,1,"hit",{normal=FACE,t=.25})
        r,s,src,path,faced=read(seg1,3.2,.5,{T=2})
        check(path==15 and faced==true,"a face .25 s on, the arc at .75 m/s there: a landing at 15: "..tostring(path))
        r,s,src,path,faced=read(seg1,3.2,.5,{T=2,carried=true,carried_seconds=.1})
        check(path==nil and r==nil and s==nil and faced==false,"carried by .1 s, the arc at 1.73 m/s at the hit: "
            .."nothing: "..tostring(path))
        r,s,src,path,faced=read(seg1,2.2,.5,{T=2,carried=true,carried_seconds=.1})
        check(path==9 and faced==true,"carried by .1 s, rising at 2.2 now and .73 at the hit: a landing at 9: "
            ..tostring(path))
        -- Through the adapter on the flat flight: a face met rising on step 2 (the body up at 3.06 m/s, the face at the
        -- tyre) is not a face step and decides nothing; the flat rule decides every step.
        local b,vy,touch=FLAT[1],FLAT[2],FLAT[3]
        check(vy[3]>=1,"the flat flight rises at 1 m/s or more on step 2: "..vy[3])
        local a=fly(b,vy,touch,function(k)
            if k~=2 then return {} end
            return {landing=landing_of(at0,{T=2})}
        end)
        local L=a:landing()
        check(L.face==0 and L.path==0 and L.bound==0 and L.flat==touch-1 and L.first_path_step==nil,string.format(
            "the record: flat %d of %d, face %d, path %d, bound %d, first %s",L.flat,touch-1,L.face,L.path,L.bound,
            tostring(L.first_path_step)))
    end)
    local function lip_rows()
        local rows=clear_rows()
        rows[1]=row(1,0,"hit",{normal={0,0,-1},t=6*H})
        rows[2]=row(1,1,"hit",{gap=-.52,t=27*H})
        return rows
    end
    local low=sample_hit(.31,.01)
    case("the tyre can meet a stationary kerb on the way up and its top on the way down",function()
        local function read(rows,carry)
            local l=landing_of(rows,carry and {carried=true,carried_seconds=H})
            return C._touch_left({landing=l,samples=low},{0,3.4,2},1,3.4,.5,.1)
        end
        local r,s,src,k,face,top=read(lip_rows())
        check(k==27 and top and not face and src=="path" and r==k*H and s==r,"descending chord: "..tostring(k))
        local rows=lip_rows()
        local _,_,_,carried=read(rows,true)
        check(carried==26,"a carried chord's time moves with the wheel: "..tostring(carried))
        rows[10]=row(2,1,"hit",{normal={0,0,-1},t=23*H})
        r,s,src,k,face,top=read(rows)
        check(k==23 and face and not top,"the rear wheel can still land first")
        for _,change in ipairs({
            function(a) a[1].surface_velocity={0,0,1} end,
            function(a) a[2].surface_velocity={0,0,1} end,
            function(a) a[2].fraction=0 end,
            function(a) a[2].position[2]=.7 end,
            function(a) a[2]=row(1,1,"hit",{gap=-.54,t=18*H}) end,
            function(a) a[3]=row(1,2,"hit",{gap=-.54,t=34*H});a[2]=row(1,1,"unknown") end,
        }) do
            local bad=lip_rows();change(bad)
            r,s,src,k=read(bad)
            check(k==nil and s==nil and r==nil,"no trustworthy top or all-clear bound: "..tostring(k))
        end
    end)
    case("a top can shorten the trick window across missing batches for at most a fifth of a second",function()
        local function flight()
            local f=fixture(check)
            f:step(true)
            f:step(false,255,{y=1,vy=3.4})
            local got=f:step(false,255,{y=1.05,vy=3.4,landing=landing_of(lip_rows()),samples=low})
            check(got.safe_left==27*H,"the accepted top gives 27 steps")
            return f
        end
        local function missing(f,status)
            return f:step(false,255,{y=1.1,vy=3,landing={status=status}}).safe_left
        end
        local f=flight()
        for age=1,12 do
            check(missing(f,age%2==0 and "skipped" or "unread")==(27-age)*H,"short gap, step "..age)
        end
        check(missing(f,"unread")>14*H,"a gap does not renew the original deadline")
        f=flight()
        check(missing(f,"refused")>26*H and missing(f,"unread")>25*H,"a refused batch clears it")
        f=flight()
        f:step(false,255,{y=1.1,vy=3,landing=landing_of(clear_rows())})
        check(missing(f,"unread")>25*H,"clear readings replace it")
        f=flight()
        f:step(true);f:step(false,255,{y=1,vy=3.4})
        check(missing(f,"unread")>26*H,"no top carried through a landing")
    end)
    return {cases=cases,assertions=n}
end
return table.freeze(Tests)
