-- The bike's line in skate.'s score HUD (plugin/score_line.lua), from the mod's real ledger (score_runtime.lua).
-- Catches, applications and landings are fed to the ledger with constructed frames, as score_runtime_tests does, and
-- the Entry around them answers only score_view and status. The API stores its latest request; a separate HUD
-- drain reconciles names plus catch identities. Cases can withhold that drain, as a native HUD frame can be missed.
-- Nothing here is the plugin Host, the SDK's line, the game's HUD or a real landing.
local Line=require("./score_line")
local Score=require("./score_runtime")
local Held=require("./held_score")
local T={}
-- What score_view gives as its fourth value when a case sets no w.held: "three" gives no fourth value (as before
-- held tricks), "idle" a real held ledger's view with nothing held, "nil" an explicit nil. held_absent_differential
-- runs every case before it in each mode, recording each world it makes.
local HELD_MODE="three"
local recorded=nil
local IDLE_HELD=Held.new():view()
local H=1/60
local TICK=1000/60
-- The first five grow normally; every later new catch persists at the other visible count.
local VISIBLE_COUNTS={1,2,3,4,5,4,5,4,5,4}
-- The constructed ledger: frames, catches, receipts and qualified landings, after score_runtime_tests' fixture.
local function ledger()
    local f={body=newproxy(),lease=newproxy(),score=Score.new(),n=0,sequence=0}
    function f:at(n)
        local epoch=newproxy()
        local source={lease_handle=self.lease,generation=1,user=0,sequence="7",
            source_epoch="8",context_generation="9",observation_serial=tostring(500+n),
            observed_ms=tostring(1000+n),packet=n}
        local sample={epoch=epoch,serial=tostring(100+n),time=1+n*H,seconds=H,mass=106,
            inertia={x=26,y=32,z=10},position={x=0,y=0,z=0},velocity={x=0,y=0,z=0},
            angular_velocity={x=0,y=0,z=0},rotation={0,0,0,1}}
        return {valid=true,fresh=true,body_handle=self.body,physics_epoch=epoch,
            serial=sample.serial,time=sample.time,seconds=sample.seconds,sample=sample,source=source,
            body={mass=106,inertia_body={26,32,10},center_of_mass={0,0,0},
                linear_velocity={0,0,0},angular_velocity={0,0,0},orientation={0,0,0,1}},
            owner={body_handle=self.body,lease_handle=self.lease},gates={focused=true,menu_open=false}}
    end
    -- One accepted command's catches (one or more channels), applied two steps later, as a ride queues them.
    function f:catch(channels)
        local n=self.n;self.n+=4;self.sequence+=1
        local frame,sequence=self:at(n),tostring(self.sequence)
        local events={}
        for _,channel in channels do
            events[#events+1]={kind="authored_channel_catch",scope="mod_authored_accepted_step",
                catch_phase="regrip_complete",authored_completion=true,channel=channel,direction=1,
                body_serial=frame.serial,accepted_sequence=sequence,
                source_observation_serial=frame.source.observation_serial,
                prediction_only=true,native_application="unobserved",native_application_observed=false,
                native_catch=false,native_landing=false,landing_quality_available=false,completion_qualified=false}
            if channel=="one_hander" or channel=="one_footer" then
                local e=events[#events]
                e.kind,e.direction,e.side="authored_pose_recovery",nil,"left"
                e.movement_id=channel=="one_hander" and 36 or 66
            end
        end
        assert(self.score:queue(frame,{valid=true,scope="predictive_accepted_ray_barspin_only",serial=frame.serial,
            accepted_sequence=sequence,realized=false,completion_qualified=false,authored_events=events}),"queued")
        local receipt={sequence=sequence,requested_serial=tostring(100+n),produced_serial=tostring(101+n),
            outcome="applied",force_attempted=true,torque_attempted=true,retained=false,quarantined=false,
            cleanup_disposition="none",successor=self:at(n+2).sample}
        assert(self.score:observe(self:at(n+2),receipt),"applied")
    end
    -- The measured landing: qualified banks the hop, anything else loses it.
    function f:land(qualified)
        local n=self.n;self.n+=4
        local frame=self:at(n)
        local quality={available=false}
        if qualified~=false then
            quality={available=true,qualified=true,scope="measured_mod_landing_v2",serial=frame.serial,
                physics_epoch=frame.physics_epoch,source_observation_serial=frame.source.observation_serial,
                grounded=true,support_known=true,observations_complete=true,owned_bodies_excluded=true,
                native_landing=false,body_up_alignment=1,support_up_alignment=1,
                heading_available=false,heading_source="not_applicable_low_tangent_speed",tangent_speed=0,settled_peak_angular_speed=0,
                closing_normal_speed=1,settled_seconds=.06666666666666667,settled_samples=4}
        end
        return self.score:land(frame,quality)
    end
    return f
end
local function same(a,b)
    if #a~=#b then return false end
    for i=1,#a do if a[i]~=b[i] then return false end end
    return true
end
-- The SDK's latest-value reconciliation, with rows newest first. API storage is separate from this drain.
-- Identical names with different supplied identities are different catches. A native frame that cannot enter
-- the HUD step leaves this cache unchanged; an explicit hidden/owner path ends the current open line.
local function sdk_rows()
    local s={rows={},open=false,made=0}
    local function equal(a,b) return a.name==b.name and a.catch_id==b.catch_id end
    local function equal_rows(a,b)
        if #a~=#b then return false end
        for i=1,#a do if not equal(a[i],b[i]) then return false end end
        return true
    end
    local function fresh_rows(shown,wanted)
        for fresh=0,#wanted-1 do
            local kept=#wanted-fresh
            if kept<=#shown then
                local eq=true
                for i=1,kept do if not equal(wanted[fresh+i],shown[i]) then eq=false;break end end
                if eq then return fresh end
            end
        end
        return #wanted
    end
    function s.step(t,shown)
        if t==nil or not shown then s.open=false;return end
        if not s.open and not t.closed then s.rows={} end
        s.open=not t.closed
        local wanted={}
        for i=#t.tricks,1,-1 do
            wanted[#wanted+1]={name=t.tricks[i],catch_id=t.trick_ids and t.trick_ids[i] or nil}
        end
        if equal_rows(s.rows,wanted) then return end
        local fresh=fresh_rows(s.rows,wanted)
        local rows={}
        for i=1,fresh do
            s.made+=1;rows[i]={name=wanted[i].name,catch_id=wanted[i].catch_id,id=s.made}
        end
        for i=1,#wanted-fresh do rows[fresh+i]=s.rows[i] end
        s.rows=rows
    end
    -- A new plugin owner starts with no cached row identities; a missed nil request alone is not an owner reset.
    function s.release_owner() s.rows={};s.open=false end
    function s.drawn()
        local ids={}
        for i=1,math.min(3,#s.rows) do ids[i]=s.rows[i].id end
        return ids
    end
    return s
end
-- A constructed Entry and reskate around one score line. w.ride is the ledger of the ride under way (nil: none),
-- w.phase Entry's phase, w.answer what hud.score_line answers a line with ({true} or {false, why}, or a raise).
-- w.sdk is the SDK's separately drained trick list; manual_hud lets calls replace the latest request unread.
local function world(options)
    options=options or {}
    local w={phase="riding",calls={},lines={},view_reads=0,status_reads=0,answer={true},ride=ledger(),sdk=sdk_rows()}
    local R={hud={}}
    function R.log(line) w.lines[#w.lines+1]=line end
    if options.no_hud then R.hud=nil
    else
        function R.hud.score_line(t)
            if t==nil then w.calls[#w.calls+1]="nil";w.pending=nil;return true end
            local copy=table.clone(t);copy.tricks=table.clone(t.tricks)
            copy.trick_ids=t.trick_ids and table.clone(t.trick_ids) or nil
            w.calls[#w.calls+1]=copy
            if w.raise then error(w.raise,0) end
            -- The setter stores latest even when the returned HUD status describes the preceding frame.
            w.pending=copy
            return table.unpack(w.answer)
        end
    end
    local bike={}
    -- w.held: the held view score_view gives as its fourth value, or a function giving it each read.
    function bike:score_view()
        w.view_reads+=1
        if not w.ride then return nil,"ride_unavailable","unavailable" end
        local held=w.held
        if type(held)=="function" then held=held() end
        if held~=nil then return w.ride.score:view(),"none","airborne",held end
        if HELD_MODE=="idle" then return w.ride.score:view(),"none","airborne",IDLE_HELD end
        if HELD_MODE=="nil" then return w.ride.score:view(),"none","airborne",nil end
        return w.ride.score:view(),"none","airborne"
    end
    function bike:status() w.status_reads+=1;return {phase=w.phase} end
    w.R,w.bike=R,bike
    w.line=Line.new(R,bike)
    function w.drain(available,shown)
        if available==false then return end
        -- A lagged API status need not describe this drain; cases can supply its current visibility separately.
        if shown==nil then shown=w.answer[1]==true end
        w.sdk.step(w.pending,shown)
    end
    function w.tick(n,ms)
        for _=1,n or 1 do
            w.line:step(ms or TICK)
            if not options.manual_hud then w.drain() end
        end
    end
    -- Ticks for this many seconds.
    function w.seconds(s) w.tick(math.round(s*60)) end
    function w.last() return w.calls[#w.calls] end
    function w.count() return #w.calls end
    if recorded then recorded[#recorded+1]=w end
    return w
end
-- A constructed held view (held_score.lua view's shape), with o's fields on top of an idle one.
local function held_view(o)
    local v={scope="authored_mod_held_score_only",native_score=false,active=false,holding=false,stopped=false,
        started=0,banked_count=0,banked_points=0,banked_total=0,lost_count=0,pending_points=0,rows={}}
    for k,x in pairs(o or {}) do v[k]=x end
    return v
end
local function deep_equal(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~="table" then return a==b end
    for k,x in pairs(a) do if not deep_equal(x,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
-- One frame of the real held ledger in a world, then one tick of the line. o: the frame's facts, on the wheels at
-- 4 m/s unless it says otherwise.
local function held_world()
    local w=world()
    local ledger=Held.new()
    w.ledger,w.held_time=ledger,1
    w.held=function() return ledger:view() end
    local KINDS={idle={},manual={front=false,manual=true},air={grounded=false,front=false,rear=false},
        grind={grounded=false,front=false,rear=false,touch=true},hop={grounded=false,front=false,rear=false,peg_hop=true}}
    function w.hold(k,kind,extra)
        local o=KINDS[kind]
        local function get(name,default)
            if extra and extra[name]~=nil then return extra[name] end
            if o[name]~=nil then return o[name] end
            return default
        end
        for _=1,k do
            w.held_time+=H
            ledger:step(w.held_time,H,get("grounded",true),get("front",true),get("rear",true),4,get("manual",false),false,
                get("touch",false),4,get("peg_hop",false),get("crash",false),get("verdict",0))
            w.tick()
        end
    end
    return w
end
local function names(t) return table.concat(t.tricks,",") end
function T.run()
    local cases,n=0,0
    local replaying=false
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(name,fn)
        if not replaying then cases+=1 end
        local ok,why=pcall(fn)
        if not ok then error(name.." (held mode "..HELD_MODE.."): "..tostring(why),0) end
    end
    -- Every case written before held tricks, run once here and again in each held mode by held_absent_differential.
    local function existing()
    case("nothing to show sends nothing, and Entry's status is read only while there is a score view",function()
        local w=world()
        w.ride=nil;w.tick(30)
        check(w.count()==0 and w.view_reads==30 and w.status_reads==0,"no ride: no call, no status read")
        w.ride=ledger();w.tick(30)
        check(w.count()==0 and w.status_reads==30,"riding with no trick caught: no call")
        w.ride:catch({"barspin"})
        for _,phase in {"idle","skateboard","preparing","mounting","stepping_off","blocked","cancelled"} do
            w.phase=phase;w.tick(5)
            check(w.count()==0,"a catch while Entry is "..phase.." opens no line")
        end
        check(#w.lines==0,"and nothing is logged")
    end)
    case("a line opens at the hop's first catch and is sent every tick it shows",function()
        local w=world()
        w.tick(10)
        w.ride:catch({"barspin"})
        w.tick()
        local t=w.last()
        check(w.count()==1 and type(t)=="table" and names(t)=="Barspin","one call at the catch, with its name")
        check(t.points==20 and t.multiplier==1 and t.line==0 and t.timer==1 and t.closed==false,
            "the hop's 200 base points at a tenth, no bank yet, and a full ring at x1")
        w.tick(20)
        check(w.count()==21 and w.last().timer==1,"called once a tick, and the timer holds while the hop is in the air")
        check(w.line:status().hop_open,"the hop is open")
    end)
    case("a banked hop puts its base in LINE at the display scale, and the timer drains a tenth a second",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick()
        local ok,closed=w.ride:land()
        check(ok and closed.score==300,"the mod banks 300 for a Barspin hop")
        w.tick()
        local t=w.last()
        check(t.line==20 and t.points==20 and t.multiplier==1.5 and t.timer==1 and names(t)=="Barspin" and not t.closed,
            "LINE reads base 20, and its x1.5 accounts for the banked 30")
        w.seconds(5)
        check(math.abs(w.last().timer-.5)<.002 and not w.last().closed,"half the ring after 5 s: "..w.last().timer)
        check(w.ride.score:view().banked_total==300,"the mod's own total is unchanged by the screen")
    end)
    case("hops chain into one line while the timer runs, and each bank refills it",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.seconds(3.5)
        check(math.abs(w.last().timer-.65)<.002,"0.65 of the ring left 3.5 s on")
        -- The next hop: a barspin and a tailwhip caught a fifth of a second apart, as in scoremap4.
        w.ride:catch({"barspin"});w.tick()
        local t=w.last()
        check(names(t)=="Barspin,Barspin" and t.line==20 and t.points==20 and t.multiplier==1.5 and not t.closed,
            "the second hop's name joins the rows, while LINE and its ring keep the first hop's bank")
        local held=t.timer
        check(math.abs(held-.65)<.004,"the ring as it was at the catch")
        w.tick(12)
        w.ride:catch({"tailwhip"});w.tick()
        t=w.last()
        check(names(t)=="Barspin,Barspin,Tailwhip" and t.points==55 and t.line==20 and t.multiplier==1.5 and t.timer==held,
            "the hop's base grows to 55, while the banked line, ring and timer hold in the air")
        local ok,closed=w.ride:land();w.tick()
        t=w.last()
        check(ok and closed.score==1320 and t.line==75 and t.multiplier==2.2 and t.timer==1,
            "LINE 20 + 55, ring 162 / 75 rounded to x2.2, and a full timer again")
        check(w.ride.score:view().banked_total==1620 and w.ride.score:view().landed_combos==2,"the mod banked its own two hops")
    end)
    case("the display scale keeps base points separate from the banked total and its multiplier",function()
        check(Line.rules.display_scale==.1,"one named scale")
        local w=world()
        w.ride:catch({"barspin"});w.tick()
        check(w.last().points==20 and w.last().multiplier==1,"20 pending base points, no bank")
        w.ride:land();w.tick()
        check(w.last().line==20 and w.last().multiplier==1.5,"banks 300, shows LINE 20 x1.5")
        local x=world()
        x.ride:catch({"barspin","tailwhip"});x.tick()
        check(x.last().points==55 and x.last().line==0 and x.last().multiplier==1,"550 pending base points read 55")
        x.ride:land();x.tick()
        check(x.last().line==55 and x.last().multiplier==2.4 and x.ride.score:view().banked_total==1320,
            "banks 1320, shows LINE 55 x2.4 = 132, never multiplied twice")
    end)
    case("the ring weights all banked hops and ignores the next pending or lost hop",function()
        local w=world()
        local hops={
            {kinds={"barspin"},base=20,bank=300,ring=1.5},
            {kinds={"barspin","tailwhip"},base=75,bank=1620,ring=2.2},
            {kinds={"one_hander"},base=85,bank=1770,ring=2.1},
            {kinds={"tailwhip"},base=120,bank=2295,ring=1.9},
        }
        local base,multiplier=0,1
        for i,hop in hops do
            w.ride:catch(hop.kinds);w.tick(2)
            check(w.last().line==base and w.last().multiplier==multiplier,"hop "..i..": pending changes no bank")
            w.ride:land();w.tick(2)
            local t=w.last()
            check(t.line==hop.base and t.multiplier==hop.ring,"hop "..i..": accumulated bases and weighted ring")
            check(w.ride.score:view().banked_total==hop.bank,"hop "..i..": the actual mod bank is unchanged")
            check(math.abs(t.line*t.multiplier-hop.bank*.1)<=t.line*.05+1e-6,
                "hop "..i..": the displayed product is within half a tenth of ring rounding")
            base,multiplier=hop.base,hop.ring
        end
        w.ride:catch({"barspin","tailwhip"});w.tick()
        w.ride:land(false);w.tick()
        check(w.last().closed and w.last().line==120 and w.last().multiplier==1.9,"a lost hop adds neither base nor multiplier")
        w.ride:catch({"barspin"});w.tick()
        check(w.last().line==0 and w.last().multiplier==1,"a new line starts without the old bank")
    end)
    case("a catch and bank in one step still add the hop's base exactly once",function()
        local w=world()
        w.tick()
        w.ride:catch({"barspin","tailwhip"});w.ride:land();w.tick()
        check(w.last().line==55 and w.last().points==55 and w.last().multiplier==2.4,"base from the landed record")
        check(names(w.last())=="Barspin,Tailwhip" and w.sdk.made==2,"each unseen catch has one row")
        w.tick(5)
        check(w.last().line==55 and w.last().multiplier==2.4 and w.sdk.made==2,"no second bank or row on later ticks")
    end)
    case("the line runs out: closed for 2 s with what it banked, then nil once",function()
        local w=world()
        w.ride:catch({"barspin","tailwhip"});w.tick();w.ride:land();w.tick()
        w.seconds(9.9)
        check(not w.last().closed and w.last().timer>0,"still running just short of 10 s")
        w.seconds(.2)
        local t=w.last()
        check(t.closed==true and t.line==55 and t.timer==0,"then the closed look keeps base LINE 55")
        local from=w.count()
        w.seconds(1.8)
        check(w.last().closed and w.count()-from==108,"sent every tick while closed")
        w.seconds(.3)
        check(w.last()=="nil","then cleared")
        local nils=0
        for i=from+1,w.count() do if w.calls[i]=="nil" then nils+=1 end end
        check(nils==1,"nil once")
        w.tick(60)
        check(w.last()=="nil" and w.calls[w.count()-1]~="nil","and nothing after it")
    end)
    case("a catch while the closed look is up starts a new line with new rows",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.seconds(10.5)
        check(w.last().closed,"closed")
        w.ride:catch({"tailwhip"});w.tick()
        local t=w.last()
        check(not t.closed and names(t)=="Tailwhip" and t.line==0 and t.timer==1 and t.points==35,"a new line of its own")
    end)
    case("a hop the mod loses at its landing closes the line with what was banked",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.seconds(1)
        w.ride:catch({"tailwhip"});w.tick()
        check(names(w.last())=="Barspin,Tailwhip" and w.last().points==35,"the second hop shows")
        local ok,why=w.ride:land(false)
        check(not ok and why=="landing_quality_unavailable","the mod loses that hop")
        w.tick()
        local t=w.last()
        check(t.closed and t.line==20 and t.multiplier==1.5,"the line closes on its banked base 20 and x1.5")
        check(w.ride.score:view().banked_total==300,"as the mod kept 300")
        w.seconds(2.1)
        check(w.last()=="nil","and goes after 2 s")
        -- The ride goes on: the next catch opens a new line.
        w.ride:catch({"barspin"});w.tick()
        check(not w.last().closed and names(w.last())=="Barspin" and w.last().line==0,"a new line")
    end)
    case("a lost hop with nothing banked clears at once, with no closed look",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick()
        w.ride:land(false);w.tick()
        check(w.last()=="nil" and w.count()==2,"one line sent, then nil at the loss")
        w.tick(30)
        check(w.count()==2,"nothing after")
    end)
    case("a crash mid-air ends the line on what was banked, and the next ride starts its own",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.ride:catch({"barspin","tailwhip"});w.tick()
        check(names(w.last())=="Barspin,Barspin,Tailwhip","in the air with two tricks caught")
        -- Ride.stop cancels the ledger (score_stop): the hop in the air is lost, the bank kept.
        w.ride.score:cancel("fall");w.phase="fallen";w.tick()
        local t=w.last()
        check(t.closed and t.line==20 and t.multiplier==1.5,"closed on the banked base 20 and x1.5")
        w.phase="returning";w.seconds(1)
        check(w.last().closed,"still closing while the ride ends")
        -- The remount's ride: a new ledger, its counters back at zero.
        w.ride=ledger();w.phase="riding";w.tick()
        check(w.last().closed,"a new ledger is not a bank and does not cut the closing short")
        w.seconds(1.1)
        check(w.last()=="nil","the old line goes at its 2 s")
        w.ride:catch({"tailwhip"});w.tick()
        t=w.last()
        check(not t.closed and names(t)=="Tailwhip" and t.line==0,"the new ride's catch opens its own line")
        w.ride:land();w.tick()
        check(w.last().line==35 and w.last().multiplier==1.5,"banks 350 x1.5 as LINE 35 x1.5")
    end)
    case("a ride ending another way ends its line, and on the board the line goes at once",function()
        -- A Return while the line runs: Entry returns before the ride's scoring has stopped.
        local w=world()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.phase="returning";w.tick()
        check(w.last().closed and w.last().line==20,"closed on the banked base 20")
        w.ride.score:cancel("return");w.tick()
        check(w.last().closed,"the stop changes nothing more")
        w.phase="skateboard";w.tick()
        check(w.last()=="nil","on the board the line goes at once")
        local reads=w.status_reads
        w.tick(30)
        check(w.last()=="nil" and w.calls[w.count()-1]~="nil","and nothing is sent there")
        check(w.status_reads==reads and w.view_reads>0,"the stopped ride's view is still read, Entry's status no more")
        -- The rider is somewhere else with a line still running: it goes, and its old banks are not shown again.
        local x=world()
        x.ride:catch({"barspin"});x.tick();x.ride:land();x.tick()
        x.phase="idle";x.tick()
        check(x.last()=="nil","an idle Entry takes the line down")
        x.phase="riding";x.tick(10)
        check(x.last()=="nil","the old bank opens nothing")
        -- A ride with nothing banked that ends with a hop in the air: nothing to show.
        local y=world()
        y.ride:catch({"barspin"});y.tick()
        y.phase="fallen";y.tick()
        check(y.last()=="nil","nothing banked: cleared at once")
    end)
    case("logical history keeps the newest five while the published count alternates",function()
        local w=world()
        local kinds={"barspin","tailwhip","barspin","tailwhip","barspin","tailwhip","barspin"}
        for i,kind in kinds do
            w.ride:catch({kind});w.tick();w.ride:land();w.tick()
            check(#w.last().tricks==VISIBLE_COUNTS[i],"visible rows "..i)
            check(#w.line:status().rows==math.min(i,5),"logical history "..i)
        end
        check(names(w.last())=="Barspin,Tailwhip,Barspin,Tailwhip,Barspin","the last five catches")
        check(not w.last().closed and w.last().timer==1,"one line across seven hops")
        check(w.sdk.made==7,"and each catch made one row in the SDK's list: "..w.sdk.made)
    end)
    case("each catch of a chained line makes one row, even a name all 5 rows already hold",function()
        local w=world()
        local snapshots={}
        for i=1,7 do
            w.seconds(3)
            local made=w.sdk.made
            w.ride:catch({"barspin"});w.tick()
            local t=w.last()
            check(w.sdk.made==made+1 and w.sdk.drawn()[1]==w.sdk.made,"catch "..i..": exactly one new row at the front")
            check(#t.tricks==VISIBLE_COUNTS[i] and names(t)==table.concat(table.create(VISIBLE_COUNTS[i],"Barspin"),","),"catch "..i..": the persistent visible count keeps the newest names")
            check(#w.line:status().rows==math.min(i,5) and (i<=5 or #t.tricks~=#snapshots[i-1].caught.tricks),
                "catch "..i..": full logical history survives while each later catch changes the visible count")
            local hud_id=w.sdk.rows[1].catch_id
            w.tick(5);w.ride:land();w.tick(5)
            check(w.sdk.made==made+1,"hop "..i..": refresh and landing make no extra rows")
            snapshots[i]={caught=t,refreshed=w.last(),hud_id=hud_id}
        end
        local last_id=0
        for i,snapshot in snapshots do
            local t=snapshot.caught
            check(type(t.trick_ids)=="table" and #t.trick_ids==#t.tricks,"catch "..i..": one identity per name")
            local id=t.trick_ids[#t.trick_ids]
            check(id>last_id and id%1==0 and id<=9007199254740991 and snapshot.hud_id==id,"catch "..i..": a new safe identity reaches the HUD")
            check(same(snapshot.refreshed.trick_ids,t.trick_ids),"hop "..i..": refresh and landing preserve identities")
            last_id=id
        end
        check(not w.last().closed and w.last().line==140 and w.last().multiplier==1.5
            and w.ride.score:view().landed_combos==7,"seven base 20 hops in one LINE 140 x1.5")
    end)
    case("two names caught in one step make two rows when the list repeats itself",function()
        local w=world()
        for i=1,5 do
            w.seconds(3)
            local made=w.sdk.made
            w.ride:catch({"barspin","tailwhip"});w.tick()
            check(w.sdk.made==made+2 and #w.last().tricks==VISIBLE_COUNTS[2*i],"hop "..i..": the latest count retains two new rows immediately")
            check(w.sdk.rows[1].catch_id==w.last().trick_ids[#w.last().trick_ids]
                and w.sdk.rows[2].catch_id==w.last().trick_ids[#w.last().trick_ids-1],"hop "..i..": identities follow the newest names")
            w.ride:land();w.tick(5)
            check(w.sdk.made==made+2,"hop "..i..": no extra rows at landing or refresh")
        end
        check(names(w.last())=="Barspin,Tailwhip,Barspin,Tailwhip"
            and table.concat(w.line:status().rows,",")=="Tailwhip,Barspin,Tailwhip,Barspin,Tailwhip",
            "the visible newest four and logical newest five both retain their original order")
        local made=w.sdk.made
        w.ride:catch({"barspin"});w.tick()
        check(w.sdk.made==made+1 and names(w.last())=="Barspin,Tailwhip,Barspin,Tailwhip,Barspin","a different next name is also immediate")
    end)
    case("latest unread requests preserve the sixth and seventh catches without extra rows",function()
        local w=world({manual_hud=true})
        for _=1,5 do
            w.ride:catch({"barspin"});w.tick();w.drain()
            w.ride:land();w.tick();w.drain()
        end
        local made=w.sdk.made
        w.ride:catch({"barspin"});w.tick()
        local sixth=table.clone(w.last().trick_ids)
        check(#w.last().tricks==4 and w.sdk.made==made and #w.line:status().rows==5,
            "sixth catch persists at four visible rows without losing the five-row logical history")
        w.tick(3)
        check(same(w.last().trick_ids,sixth) and w.sdk.made==made,"unread refreshes preserve catch identities")
        w.ride:catch({"barspin"});w.tick()
        local seventh=w.last().trick_ids
        check(#seventh==5 and seventh[4]==sixth[4] and seventh[5]>sixth[4],"latest snapshot retains both unread catches")
        check(w.sdk.made==made,"API calls alone never make HUD rows")
        -- Both unread catches return to count five. This proves bounded SDK identity reconciliation,
        -- not native publication of each skipped count change.
        w.drain()
        check(w.sdk.made==made+2 and w.sdk.rows[1].catch_id==seventh[5]
            and w.sdk.rows[2].catch_id==sixth[4],"one later drain makes exactly the two new model rows")
        w.drain();w.tick(3);w.drain();w.ride:land();w.tick(5);w.drain()
        check(w.sdk.made==made+2,"drains, refreshes and landing add no further rows")
    end)
    case("an unavailable HUD frame preserves cached identities and reconciles the latest request on recovery",function()
        local w=world({manual_hud=true})
        for _=1,5 do
            w.ride:catch({"barspin"});w.tick();w.drain()
            w.ride:land();w.tick();w.drain()
        end
        local made,before=w.sdk.made,w.sdk.drawn()
        w.answer={false,"HUD not loaded"}
        w.ride:catch({"barspin"});w.tick();w.drain(false)
        local sixth=table.clone(w.last().trick_ids)
        check(w.sdk.made==made and same(w.sdk.drawn(),before) and w.sdk.open,"a skipped native drain changes no cached row")
        w.ride:catch({"barspin"});w.tick();w.drain(false)
        local latest=table.clone(w.last().trick_ids)
        check(w.sdk.made==made and #sixth==4 and #latest==5 and latest[4]==sixth[4],
            "latest contains both catches while HUD remains unavailable")
        -- The previous HUD pass can still be the API's false answer when the next native drain becomes usable.
        w.drain(true,true)
        check(w.sdk.made==made+2 and w.sdk.rows[1].catch_id==latest[5]
            and w.sdk.rows[2].catch_id==latest[4],"recovery reconciles exactly the two retained new identities")
        w.answer={true};w.tick(5);w.drain();w.drain()
        check(w.sdk.made==made+2 and same(w.last().trick_ids,latest),"retry and repeated drain do not duplicate catches")
    end)
    case("a sixth catch keeps four rows through retries, landing and preemption",function()
        local w=world({manual_hud=true})
        for _=1,5 do
            w.ride:catch({"barspin"});w.tick();w.drain();w.ride:land();w.tick();w.drain()
        end
        w.answer={false,"HUD not loaded"}
        w.ride:catch({"barspin"});w.tick();w.drain(false)
        local sixth=table.clone(w.last().trick_ids)
        check(#sixth==4 and sixth[4]==6 and w.sdk.made==5,"a deferred sixth catch stores its persistent four-row request")
        w.tick(5);w.drain(false)
        check(same(w.last().trick_ids,sixth) and w.sdk.made==5,"retries neither restore a tail nor mint another row")
        w.drain(true,true)
        check(w.sdk.made==6 and #w.sdk.rows==4 and w.sdk.rows[1].catch_id==6,"one usable drain adds exactly catch six")
        w.ride:land();w.tick(5);w.drain(true,true)
        check(same(w.last().trick_ids,sixth) and w.sdk.made==6 and w.last().line==120
            and w.last().multiplier==1.5,"the same catch's bank changes only the base sum and aggregate ring")
        w.answer={false,"skate.'s own line is showing"};w.tick(3);w.drain(true,false)
        check(not w.sdk.open and same(w.last().trick_ids,sixth),"preemption hides the line without changing its persistent list")
        w.answer={true};w.tick();w.drain()
        check(#w.sdk.rows==4 and w.sdk.made==10 and same(w.last().trick_ids,sixth),
            "reopening rehydrates four retained identities rather than inventing a new catch")
        w.tick(5);w.drain()
        check(w.sdk.made==10 and same(w.last().trick_ids,sixth),"reopened refreshes make no extra rows")
        w.ride:catch({"barspin"});w.tick();w.drain()
        check(w.sdk.made==11 and #w.sdk.rows==5 and w.sdk.rows[1].catch_id==7,
            "catch seven alone changes back to five and makes one new row")
        w.ride:land();w.tick(5);w.drain()
        check(w.sdk.made==11 and #w.last().tricks==5 and w.last().line==140,"landing seven preserves the new phase and real base total")
    end)
    case("a catch first seen banked keeps its phase through close and resets only with its line",function()
        local w=world()
        for _=1,5 do w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick() end
        w.ride:catch({"barspin"});w.ride:land();w.tick()
        local sixth=table.clone(w.last().trick_ids)
        check(#sixth==4 and sixth[4]==6 and w.sdk.made==6 and w.last().line==120,
            "a catch and bank between reads still create exactly one row and one count change")
        w.phase="returning";w.tick(5)
        check(w.last().closed and same(w.last().trick_ids,sixth) and w.sdk.made==6,
            "closing publishes the same catch identities and count")
        w.phase="skateboard";w.tick()
        check(w.last()=="nil" and not w.sdk.open,"absence ends that visible line")
        w.ride=ledger();w.phase="riding";w.ride:catch({"barspin"});w.tick()
        check(#w.last().tricks==1 and w.last().trick_ids[1]==7 and w.sdk.made==7,
            "the next line starts at one while lifetime catch identities remain monotonic")
        w.ride:land();w.tick()
        for _=1,4 do w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick() end
        check(#w.last().tricks==5 and #w.line:status().rows==5 and w.sdk.made==11,
            "the next line grows to five independently of lifetime identity parity")
        w.ride:catch({"barspin"});w.tick()
        check(#w.last().tricks==4 and w.last().trick_ids[4]==12 and w.sdk.made==12,
            "only that line's sixth catch starts its four-row phase")
    end)
    case("invalid names cannot advance the visible count phase",function()
        local w=world()
        for _=1,5 do w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick() end
        local rows={{name="Bad\nname"}}
        local tricks=1
        function w.bike:score_view()
            return {active=true,stopped=false,tricks=tricks,landed_combos=5,banked_total=1500,
                pending_points=200,rows=rows}
        end
        w.tick(5)
        check(#w.last().tricks==5 and w.last().trick_ids[5]==5 and w.sdk.made==5,
            "a malformed new name creates no identity or count change")
        rows[2]={name="Barspin"};tricks=2;w.tick()
        check(#w.last().tricks==4 and w.last().trick_ids[4]==6 and w.sdk.made==6,
            "the next valid caught name alone creates identity six and changes count")
        w.tick(5)
        check(#w.last().tricks==4 and w.sdk.made==6 and #w.line:status().rows==5,
            "repeated mixed-name payloads keep the chosen count and logical history")
    end)
    case("a missed close does not reuse catch identities, and a released owner can start again",function()
        local w=world({manual_hud=true})
        w.ride:catch({"barspin"});w.tick();w.drain();w.ride:land();w.tick();w.drain()
        local old_id=w.last().trick_ids[1]
        w.seconds(12.5)
        check(w.last()=="nil" and w.pending==nil and w.sdk.open and w.sdk.made==1,"the HUD has not drained the old close or nil")
        w.ride:catch({"barspin"});w.tick()
        check(w.last().trick_ids[1]>old_id,"a new line does not reuse the preceding line's catch identity")
        w.drain()
        check(w.sdk.made==2 and #w.sdk.rows==1,"the same name in the new line makes one row despite the missed close")
        w.ride.score:cancel("return");w.phase="skateboard";w.tick();w.drain()
        check(not w.sdk.open and w.pending==nil,"absence ends the visible line when drained")
        w.line:unload()
        -- Host owner release is an explicit fixture boundary, not an effect inferred from a missed Lua nil.
        w.sdk.release_owner();w.pending=nil;w.ride=ledger();w.phase="riding";w.line=Line.new(w.R,w.bike)
        w.ride:catch({"tailwhip"});w.tick();w.drain()
        check(w.last().trick_ids[1]==1 and w.sdk.made==3 and w.sdk.rows[1].name=="Tailwhip","a new released owner can use its own identity space")
        w.line:unload();w.drain();w.drain()
        check(not w.sdk.open and w.sdk.made==3,"unload and repeated absence create no rows")
    end)
    case("a new line's rows start again, so a name repeated from the line before is a row of its own",function()
        local w=world()
        for _=1,5 do w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick();w.seconds(1) end
        check(w.sdk.made==5,"five rows")
        w.seconds(12.5)
        check(w.last()=="nil","the line ran out and went")
        w.ride:catch({"barspin"});w.tick()
        check(names(w.last())=="Barspin" and w.sdk.made==6 and #w.sdk.rows==1,"the new line's Barspin is new, sent at once")
        -- Refused in the middle of a line, the SDK shows nothing, and starts its rows again when it shows the line.
        w.answer={false,"skate.'s own line is showing"};w.ride:land();w.tick(3)
        w.ride:catch({"barspin"});w.tick()
        w.answer={true};w.tick(2)
        check(#w.sdk.rows==2 and w.sdk.made==8 and names(w.last())=="Barspin,Barspin","both rows back, each made once")
    end)
    case("a refused line keeps its state, is asked for again each tick, and each reason is logged once",function()
        local w=world()
        w.answer={false,"not while a menu is open"}
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.seconds(2)
        check(w.count()==122 and w.last().line==20 and math.abs(w.last().timer-.8)<.002,"asked each tick, the line kept running")
        check(#w.lines==1 and w.lines[1]=="[BMX] The bike's score line is held back: not while a menu is open","said once")
        w.answer={false,"never in a multiplayer session"};w.tick(10)
        w.answer={false,"not while a menu is open"};w.tick(10)
        check(#w.lines==2 and string.find(w.lines[2],"multiplayer",1,true)~=nil,"each new reason once")
        w.answer={true};w.tick()
        check(w.last().line==20 and not w.last().closed,"allowed again, the same line")
        w.seconds(7.6)
        check(not w.last().closed,"which runs out as it would have: not at 9.9 s")
        w.seconds(.1)
        check(w.last().closed,"but by 10 s")
        w.seconds(2.1)
        check(w.last()=="nil" and #w.lines==2,"and is cleared once, with nothing more logged")
        -- Nothing else is drawn in its place: the only reskate call is the score line's.
        for _,call in w.calls do check(call=="nil" or type(call)=="table","only score lines") end
    end)
    case("a ReSkate without the score line, or a call that raises, is said once and never asked again",function()
        local w=world({no_hud=true})
        w.ride:catch({"barspin"});w.tick(30)
        check(#w.lines==1 and string.find(w.lines[1],"no score line",1,true)~=nil,"said once")
        check(w.line:status().broken and w.line:status().shown,"the line's state goes on")
        local x=world()
        x.raise="reskate.hud.score_line needs the hud.score permission"
        x.ride:catch({"barspin"});x.tick(30)
        check(x.count()==1 and #x.lines==1 and string.find(x.lines[1],"hud.score",1,true)~=nil,"one call, then none")
        x.ride:land();x.tick(800)
        check(x.count()==1,"not even the nil at its end")
    end)
    case("odd ticks, views and statuses neither raise nor show anything wrong",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        for _,dt in {0/0,math.huge,-math.huge,-5,"16",{}} do check(pcall(w.line.step,w.line,dt),"tick "..tostring(dt)) end
        check(w.last().timer==1 and names(w.last())=="Barspin","an odd tick drains nothing")
        w.tick(1,100000)
        check(math.abs(w.last().timer-.9)<1e-9,"a hitch drains at most a second's worth")
        local x=world()
        function x.bike:score_view() return {active=true,stopped=false,tricks=1,rows={{name="Barspin"}}} end
        x.tick(5)
        check(x.count()==0 and x.status_reads==0,"a view without its counters is no view")
        function x.bike:score_view() error("view exploded") end
        check(pcall(x.tick,5) and x.count()==0,"a view that raises is no view")
        local y=world()
        y.ride:catch({"barspin"});y.tick()
        function y.bike:status() error("status exploded") end
        y.tick()
        check(y.last()=="nil","an unreadable phase takes the line down")
        local z=world()
        local rows={{name="Barspin"},{name=string.rep("x",64)},{name="Bad\nname"},{name=""},{}}
        function z.bike:score_view()
            return {active=true,stopped=false,tricks=5,landed_combos=0,banked_total=0,pending_points=200,
                multiplier=1.5,combo_factor=1,rows=rows}
        end
        z.tick()
        check(names(z.last())=="Barspin","only names the API takes are sent")
    end)
    case("unload clears a line that shows, once, and nothing is sent after",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick()
        w.line:unload()
        check(w.last()=="nil","nil at unload")
        w.line:unload();w.tick(10)
        check(w.last()=="nil" and w.calls[w.count()-1]~="nil","nothing more")
        local x=world()
        x.line:unload()
        check(x.count()==0,"nothing to clear, nothing sent")
    end)
    end
    existing()
    case("held_absent_differential",function()
        -- The main guarantee: with no held view, an idle one, or an explicit nil, every case above sends the same
        -- calls, nil clears included, makes the same SDK-model rows and logs the same lines.
        local runs={}
        replaying=true
        for _,mode in ipairs({"three","idle","nil"}) do
            HELD_MODE,recorded=mode,{}
            existing()
            runs[mode]=recorded
        end
        HELD_MODE,recorded,replaying="three",nil,false
        local worlds,calls=#runs.three,0
        check(worlds>=27,"every case's worlds were recorded: "..worlds)
        for _,mode in ipairs({"idle","nil"}) do
            check(#runs[mode]==worlds,mode..": the same worlds")
            for i,a in ipairs(runs.three) do
                local b=runs[mode][i]
                check(deep_equal(a.calls,b.calls),mode..": world "..i.." sends the same calls")
                check(a.sdk.made==b.sdk.made and deep_equal(a.sdk.rows,b.sdk.rows),mode..": world "..i.." makes the same rows")
                check(deep_equal(a.lines,b.lines),mode..": world "..i.." logs the same lines")
                calls+=#a.calls
            end
        end
        check(calls>1000,"over a thousand calls compared: "..calls)
    end)
    case("held_show_opens_line",function()
        local w=world()
        w.held=held_view();w.tick(5)
        check(w.count()==0,"an idle held view opens nothing")
        w.held=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35})
        w.tick()
        local t=w.last()
        check(w.count()==1 and names(t)=="Manual" and #t.trick_ids==1 and t.trick_ids[1]==1,"one call with the Manual row and a fresh id")
        check(t.points==3 and t.line==0 and t.multiplier==1 and t.timer==1 and not t.closed,"35 points read 3, nothing banked")
        check(w.sdk.made==1,"one SDK-model row")
    end)
    case("held_growth_keeps_rows",function()
        local w=world()
        w.held=held_view();w.tick()
        local shown={active=true,holding=true,started=1,rows={{name="Manual"}}}
        local first
        for i,pending in ipairs({35,60,105}) do
            shown.pending_points=pending;w.held=held_view(shown);w.tick()
            local t=w.last()
            first=first or t
            check(t.points==({3,6,10})[i],"the big number follows the held points: "..t.points)
            check(same(t.tricks,first.tricks) and same(t.trick_ids,first.trick_ids),"the same rows and ids while only points change")
        end
        check(w.sdk.made==1,"no new SDK-model row")
    end)
    case("held_timer_holds",function()
        local w=world()
        w.held=held_view();w.tick()
        w.held=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick()
        local timer=w.last().timer
        w.tick(600)
        check(w.last().timer==timer and timer==1,"holding keeps the timer for 600 ticks")
        w.held=held_view({active=true,holding=false,started=1,rows={{name="Manual"}},pending_points=600})
        w.seconds(1)
        check(math.abs(w.last().timer-.9)<.002,"not holding, it drains a tenth a second: "..w.last().timer)
    end)
    case("held_bank_adds_to_line",function()
        local w=world()
        w.held=held_view()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        check(w.last().line==20 and w.last().multiplier==1.5,"LINE 20 x1.5 from the Barspin")
        w.held=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});w.tick()
        check(names(w.last())=="Barspin,Manual" and w.last().points==10,"the Manual row starts a new big number: "..w.last().points)
        w.held=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=105,banked_total=157});w.tick()
        local t=w.last()
        check(t.line==30 and t.multiplier==1.5 and t.timer==1 and not t.closed,
            "LINE 20 + 10, ring 45.7 / 30 = 1.5, full timer: "..t.line.." x"..t.multiplier)
        check(t.points==10 and names(t)=="Barspin,Manual","the banked held points stay in the big number")
    end)
    case("held_and_air_bank_same_tick",function()
        local w=world()
        local air={active=false,stopped=false,tricks=0,landed_combos=0,banked_total=0,pending_points=0,rows={}}
        local held=held_view()
        function w.bike:score_view() return air,"none","airborne",held end
        w.tick()
        air={active=true,stopped=false,tricks=1,landed_combos=0,banked_total=0,pending_points=205,rows={{name="Barspin"}}}
        held=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=75})
        w.tick()
        check(w.last().points==27 and names(w.last())=="Barspin,Manual","20 + 7, the sum of two floors, not 28")
        air={active=false,stopped=false,tricks=0,landed_combos=1,banked_total=307,pending_points=0,rows={},
            last_closed={outcome="landed",rows={{name="Barspin"}},tricks=1,points=205}}
        held=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=75,banked_total=112})
        w.tick()
        local t=w.last()
        check(t.line==27 and t.multiplier==1.5 and t.points==27 and t.timer==1,
            "both banks: LINE 20 + 7, ring 419 / (205 + 75) = 1.5: "..t.line.." x"..t.multiplier.." "..t.points)
    end)
    case("held_lost_closes",function()
        local w=world()
        w.held=held_view()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.held=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});w.tick()
        w.held=held_view({started=1,rows={{name="Manual"}},lost_count=1});w.tick()
        local t=w.last()
        check(t.closed and t.line==20 and t.multiplier==1.5,"lost after a bank: closed on LINE: 20")
        local x=world()
        x.held=held_view();x.tick()
        x.held=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});x.tick()
        x.held=held_view({started=1,rows={{name="Manual"}},lost_count=1});x.tick()
        check(x.last()=="nil" and x.count()==2,"lost with nothing banked: nil at once")
    end)
    case("held_row_in_full_list",function()
        local w=world()
        w.held=held_view()
        for _=1,5 do w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick() end
        local made=w.sdk.made
        w.held=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick()
        check(#w.last().tricks==VISIBLE_COUNTS[6] and w.sdk.made==made+1 and w.sdk.rows[1].name=="Manual",
            "a sixth row that is held sends four, as a catch does")
        w.held=held_view({active=true,holding=true,started=2,rows={{name="Manual"},{name="Nose Manual"}},pending_points=70});w.tick()
        check(#w.last().tricks==VISIBLE_COUNTS[7] and w.sdk.made==made+2 and names(w.last())=="Barspin,Barspin,Barspin,Manual,Nose Manual",
            "a seventh sends five: "..names(w.last()))
    end)
    case("held_bank_when_closed_opens_line",function()
        local w=world()
        w.held=held_view();w.tick()
        w.held=held_view({banked_count=1,banked_points=70,banked_total=105});w.tick()
        local t=w.last()
        check(t and t~="nil" and t.line==7 and t.multiplier==1.5 and not t.closed and #t.tricks==0,"a bank with no line opens one: LINE 7 x1.5")
        w.seconds(10.5)
        check(w.last().closed,"which runs out")
        w.held=held_view({banked_count=2,banked_points=140,banked_total=210});w.tick()
        t=w.last()
        check(not t.closed and t.line==7 and t.multiplier==1.5,"a bank on a closed line opens a new one")
    end)
    case("held_fresh_ride_baseline",function()
        local w=world()
        w.held=held_view();w.tick()
        w.held=held_view({active=true,holding=true,started=3,rows={{name="Manual"},{name="Manual"},{name="Manual"}},
            banked_count=2,banked_points=140,banked_total=210,pending_points=35});w.tick()
        local made,calls=w.sdk.made,w.count()
        local before=w.last()
        w.held=held_view();w.tick()
        local t=w.last()
        check(w.sdk.made==made and t.line==before.line and same(t.tricks,before.tricks),"counters that fall are a baseline: no row, no bank")
        w.held=held_view({active=true,holding=true,started=1,rows={{name="Nose Manual"}},pending_points=30});w.tick()
        check(w.sdk.made==made+1 and w.sdk.rows[1].name=="Nose Manual" and w.count()>calls,"the new ledger's first row shows")
        -- A held view first seen with its counters already up (none before it, or a new ride's air view) is a
        -- baseline too: its old banks and rows are not shown again.
        local x=world()
        x.tick()
        x.held=held_view({started=2,rows={{name="Manual"},{name="Manual"}},banked_count=2,banked_points=140,banked_total=210})
        x.tick(3)
        check(x.count()==0 and x.sdk.made==0,"a first held view with old counters opens nothing")
        local y=world()
        y.held=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=70,banked_total=105})
        y.ride:catch({"barspin"});y.tick();y.ride:land();y.tick()
        y.ride=ledger()
        y.held=held_view({started=2,rows={{name="Manual"},{name="Manual"}},banked_count=2,banked_points=140,banked_total=210})
        y.tick()
        check(y.last().line==20 and y.sdk.made==1,"a new ride's first view is a baseline for held counters too")
        -- Any counter that falls makes a baseline, even with another one up in the same view.
        local z=world()
        z.held=held_view();z.tick()
        z.held=held_view({active=true,holding=true,started=3,rows={{name="Manual"},{name="Manual"},{name="Manual"}},pending_points=35});z.tick()
        local made_z=z.sdk.made
        z.held=held_view({started=1,rows={{name="Nose Manual"}},banked_count=1,banked_points=70,banked_total=105});z.tick()
        check(z.last().line==0 and z.sdk.made==made_z,"started fell: the bank beside it is a baseline, not a bank")
    end)
    local function walk(variant)
        local w=held_world()
        local function tuple(tricks,points,line,multiplier,why)
            local t=w.last()
            check(type(t)=="table" and names(t)==tricks and t.points==points and t.line==line and t.multiplier==multiplier,
                why..": "..(type(t)=="table" and (names(t).." | "..t.points.." | "..t.line.." | x"..t.multiplier) or tostring(t)))
            return t
        end
        w.hold(10,"idle")
        -- 1. A hop and a Barspin caught.
        w.hold(5,"air");w.ride:catch({"barspin"});w.hold(1,"air")
        check(tuple("Barspin",20,0,1,"step 1").timer==1,"step 1: held by the hop")
        -- 2. A qualified landing on both wheels: the air bank is 300.
        w.hold(3,"idle");w.ride:land();w.hold(1,"idle")
        check(tuple("Barspin",20,20,1.5,"step 2").timer==1,"step 2: full")
        -- 3. A manual: it shows at 0.5 s and 2 m with 35, and the big number starts again.
        w.hold(29,"manual")
        check(w.last().points==20 and names(w.last())=="Barspin","step 3: nothing before 0.5 s")
        w.hold(1,"manual")
        local held=tuple("Barspin,Manual",3,20,1.5,"step 3 shown").timer
        check(held<1 and held>.9,"step 3: the timer drained until the show: "..held)
        w.hold(60,"manual")
        check(tuple("Barspin,Manual",10,20,1.5,"step 3 at 1.5 s").timer==held,"step 3: held while it grows")
        -- 4. A pop out of the manual: after the gap it ends into flight.
        w.hold(10,"air")
        check(tuple("Barspin,Manual",10,20,1.5,"step 4").timer==held,"step 4: held while the chunk waits")
        if variant=="crash" then
            w.hold(1,"air",{crash=true})
            local t=w.last()
            check(t.closed and t.line==20,"crash: the line closes on LINE: 20")
            return w
        end
        -- 5. The pegs take the rail: the grind shows at 0.25 s and 1 m with 80.
        w.hold(15,"grind")
        tuple("Barspin,Manual,Double Peg Grind",18,20,1.5,"step 5 shown")
        w.hold(45,"grind")
        check(tuple("Barspin,Manual,Double Peg Grind",27,20,1.5,"step 5 at 1 s").timer==held,"step 5: held")
        -- 6. A peg hop ends the grind into flight.
        w.hold(1,"hop");w.hold(10,"air")
        check(tuple("Barspin,Manual,Double Peg Grind",27,20,1.5,"step 6").timer==held,"step 6: held")
        if variant=="bad_landing" then
            w.hold(4,"idle");w.hold(1,"idle",{verdict=2})
            local t=w.last()
            check(t.closed and t.line==20,"bad landing: the line closes on LINE: 20")
            return w
        end
        -- 7. A qualified wheel landing banks floor(275 * 2) = 550.
        w.hold(4,"idle")
        check(w.ledger:view().banked_count==0,"step 7: no verdict yet")
        w.hold(1,"idle",{verdict=1})
        check(w.ledger:view().banked_total==550,"step 7: the chunk banks 550")
        local t=tuple("Barspin,Manual,Double Peg Grind",27,47,1.8,"step 7")
        check(t.timer==1 and not t.closed,"step 7: full, draining")
        if variant=="air_catch" then
            w.hold(5,"air");w.ride:catch({"barspin"});w.hold(1,"air")
            tuple("Barspin,Manual,Double Peg Grind,Barspin",20,47,1.8,"a catch after a held bank")
            return w
        end
        -- 8. Ten seconds later the line closes on LINE: 47 for 2 s, then goes.
        w.hold(594,"idle")
        check(not w.last().closed,"step 8: still running at 9.9 s")
        w.hold(12,"idle")
        t=w.last()
        check(t.closed and t.line==47,"step 8: closed on LINE: 47 by 10.1 s")
        w.hold(125,"idle")
        check(w.last()=="nil","step 8: then gone")
        return w
    end
    case("combo_walk",function()
        walk()
        walk("crash")
        walk("bad_landing")
    end)
    case("air_catch_resets_held",function()
        walk("air_catch")
    end)
    -- A world whose score_view gives w.air and w.hv, constructed views set by the case before each tick.
    local function air(o)
        local v={active=false,stopped=false,tricks=0,landed_combos=0,banked_total=0,pending_points=0,rows={}}
        for k,x in pairs(o or {}) do v[k]=x end
        return v
    end
    local BARSPIN={{name="Barspin"}}
    local function landed(count,total,points)
        return air({landed_combos=count,banked_total=total,
            last_closed={outcome="landed",rows=BARSPIN,tricks=1,points=points or 200}})
    end
    local function pair_world()
        local w=world()
        w.air,w.hv=air(),held_view()
        function w.bike:score_view() return w.air,"none","airborne",w.hv end
        w.tick()
        return w
    end
    local function big(w) return w.last().points end
    case("big_number_after_hop_and_chunk_bank_together",function()
        -- The reviewers' probe: a manual popped into a hop with a Barspin caught, both banked on one landing, then a
        -- new manual on its own. Its row starts the big number again from its own 35 (3 on screen).
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick()
        w.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=105});w.tick()
        w.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});w.tick()
        check(big(w)==30,"the hop and the manual it popped from are one go: 20 + 10: "..big(w))
        w.air=landed(1,300)
        w.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=105,banked_total=157});w.tick()
        check(big(w)==30 and w.last().line==30,"both bank: the big number keeps 30, LINE 20 + 10: "..big(w))
        w.hv=held_view({active=true,holding=true,started=2,rows={{name="Manual"},{name="Manual"}},
            banked_count=1,banked_points=105,banked_total=157,pending_points=35});w.tick()
        local t=w.last()
        check(t.points==3 and t.line==30 and names(t)=="Manual,Barspin,Manual",
            "the next manual starts a new big number at 3, not 23: "..t.points.." | "..names(t))
        check(w.line:status().points==3 and w.line:status().held==3,"status gives the same: "..w.line:status().points)
    end)
    case("big_number_air_catch_then_held_show",function()
        -- A grind after a catch joins that hop's big number; once both bank the next catch starts again.
        local w=pair_world()
        w.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});w.tick()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Double Peg Grind"}},pending_points=80});w.tick()
        check(big(w)==28 and names(w.last())=="Barspin,Double Peg Grind","20 + 8: "..big(w))
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Double Peg Grind"}},pending_points=170});w.tick()
        check(big(w)==37,"20 + 17: "..big(w))
        w.air=landed(1,300)
        w.hv=held_view({started=1,rows={{name="Double Peg Grind"}},banked_count=1,banked_points=170,banked_total=255});w.tick()
        check(big(w)==37 and w.last().line==37,"both bank and stay up: "..big(w).." LINE "..w.last().line)
        w.air=air({active=true,tricks=1,landed_combos=1,banked_total=300,pending_points=350,rows={{name="Tailwhip"}}});w.tick()
        check(big(w)==35,"the next catch starts a new big number at 35: "..big(w))
    end)
    case("big_number_held_show_then_air_catch",function()
        -- A manual popped into a hop: the catch keeps the held points still to bank in the big number.
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});w.tick()
        check(big(w)==10,"the manual alone: "..big(w))
        w.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=105})
        w.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});w.tick()
        check(big(w)==30 and w.line:status().held==10,"the catch keeps the held 10: "..big(w))
        -- With nothing held still to bank, the same catch starts again without it.
        local x=pair_world()
        x.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});x.tick()
        x.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=105,banked_total=157});x.tick()
        check(big(x)==10,"the banked manual stays up: "..big(x))
        x.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});x.tick()
        check(big(x)==20 and x.line:status().held==0,"a catch after the bank starts again: "..big(x))
    end)
    case("big_number_bank_and_show_in_one_tick",function()
        -- Bank first, then a new row (a manual held back while the verdict was due): the row starts a new number.
        local w=pair_world()
        w.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});w.tick()
        w.air=landed(1,300);w.tick()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick()
        check(big(w)==3,"a row after an air bank starts a new number: "..big(w))
        w.hv=held_view({active=true,holding=true,started=2,rows={{name="Manual"},{name="Manual"}},
            banked_count=1,banked_points=35,banked_total=52,pending_points=40});w.tick()
        check(big(w)==4 and w.last().line==23,"the bank goes to LINE and the new row starts at 4: "..big(w).." LINE "..w.last().line)
        -- A row that joined a chunk still on the wheels, then the whole chunk banked, in one tick: it stays up.
        local x=pair_world()
        x.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});x.tick()
        x.air=landed(1,300);x.tick()
        x.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=35});x.tick()
        check(big(x)==3,"the first manual: "..big(x))
        x.hv=held_view({started=2,rows={{name="Manual"},{name="Manual"}},banked_count=1,banked_points=75,banked_total=112});x.tick()
        check(big(x)==7 and x.last().line==27,"the chunk of both banks and stays up as 7: "..big(x))
        -- A second manual joining a chunk still to bank adds to it.
        local y=pair_world()
        y.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});y.tick()
        y.air=landed(1,300);y.tick()
        y.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=35});y.tick()
        y.hv=held_view({active=true,holding=true,started=2,rows={{name="Manual"},{name="Manual"}},pending_points=75});y.tick()
        check(big(y)==7 and y.last().line==20,"a second manual joins the chunk still to bank: "..big(y))
        -- The hop banks a tick before the grind caught after it: the hop's banked 20 and the grind still to bank are
        -- one go. A second grind joining that chunk adds to it; a new row after the chunk banks starts again.
        local function hop_then_grind()
            local u=pair_world()
            u.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});u.tick()
            u.hv=held_view({active=true,holding=true,started=1,rows={{name="Double Peg Grind"}},pending_points=80});u.tick()
            u.air=landed(1,300)
            u.hv=held_view({holding=true,started=1,rows={{name="Double Peg Grind"}},pending_points=80});u.tick()
            check(big(u)==28 and u.last().line==20,"the hop has banked, its grind is still to bank: "..big(u))
            return u
        end
        local u=hop_then_grind()
        u.hv=held_view({active=true,holding=true,started=2,rows={{name="Double Peg Grind"},{name="Double Peg Grind"}},
            pending_points=160});u.tick()
        check(big(u)==36,"a second grind joins the go still to bank: 20 + 16: "..big(u))
        local q=hop_then_grind()
        q.hv=held_view({active=true,holding=true,started=2,rows={{name="Double Peg Grind"},{name="Manual"}},
            banked_count=1,banked_points=80,banked_total=120,pending_points=35});q.tick()
        check(big(q)==3 and q.last().line==28,"the chunk banks and a manual shows in one tick: it starts at 3: "..big(q))
        -- Bank, then a new catch, in one tick: the catch starts a new number without the banked chunk.
        local z=pair_world()
        z.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=35});z.tick()
        z.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=35,banked_total=52})
        z.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});z.tick()
        check(big(z)==20 and z.last().line==3,"the catch alone: "..big(z))
    end)
    case("big_number_after_a_loss",function()
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});w.tick()
        w.hv=held_view({started=1,rows={{name="Manual"}},lost_count=1,last_outcome="lost"});w.tick()
        check(w.last()=="nil","lost with nothing banked: gone")
        w.hv=held_view({active=true,holding=true,started=2,rows={{name="Manual"},{name="Manual"}},lost_count=1,
            last_outcome="lost",pending_points=35});w.tick()
        check(big(w)==3 and names(w.last())=="Manual","the next manual opens a new line at 3: "..big(w))
        -- A row shown and lost in one tick (a crash just after it showed) opens nothing.
        local x=pair_world()
        x.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});x.tick()
        x.air=landed(1,300);x.tick()
        x.hv=held_view({started=1,rows={{name="Manual"}},lost_count=1,last_outcome="lost"});x.tick()
        local t=x.last()
        check(t.closed and t.line==20 and names(t)=="Barspin","a row lost in its own tick is not shown: "..names(t))
    end)
    case("held_bank_and_loss_one_tick",function()
        -- The bank came first: it is in the line the loss then closes.
        local w=pair_world()
        w.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});w.tick()
        w.air=landed(1,300);w.tick()
        w.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=105});w.tick()
        w.hv=held_view({started=2,rows={{name="Manual"},{name="Manual"}},banked_count=1,banked_points=105,banked_total=157,
            lost_count=1,last_outcome="lost"});w.tick()
        local t=w.last()
        check(t.closed and t.line==30,"bank then loss: closed on LINE: 30: "..tostring(t.closed).." "..t.line)
        -- The loss came first: it closes the line, and the bank after it opens a new one.
        local x=pair_world()
        x.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});x.tick()
        x.air=landed(1,300);x.tick()
        x.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=105});x.tick()
        x.hv=held_view({started=2,rows={{name="Manual"},{name="Manual"}},banked_count=1,banked_points=70,banked_total=105,
            lost_count=1,last_outcome="banked"});x.tick()
        t=x.last()
        check(not t.closed and t.line==7 and t.points==7,"loss then bank: a new line with LINE 7: "..tostring(t.closed).." "..t.line)
    end)
    -- Three orders a HUD tick can batch (found by last night's behaviour review's probes, landcatch_tests.lua and
    -- orders_tests.lua). Constructed views only: these orders cannot be forced in a game trial.
    case("held_bank_then_catch_landed_in_one_view",function()
        -- A manual has banked and stays up (3); the next hop's catch and its bank come in one view. The catch was a
        -- new trick in the air with nothing held still to bank, so it starts a new go: 20, not 23.
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick()
        w.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick()
        w.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=35,banked_total=52});w.tick()
        check(big(w)==3,"the banked manual stays up: "..big(w))
        w.air=landed(1,300);w.tick()
        local t=w.last()
        check(t.points==20 and t.line==23 and names(t)=="Manual,Barspin" and w.line:status().held==0,
            "the hop caught and banked in one view starts its own go: "..t.points.." LINE "..t.line)
        -- A manual still to bank when the hop it popped into lands with it, catch unseen: one go, 20 + 10.
        local x=pair_world()
        x.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});x.tick()
        x.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=105});x.tick()
        x.air=landed(1,300)
        x.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=105,banked_total=157});x.tick()
        t=x.last()
        check(t.points==30 and t.line==30,"the manual still to bank stays in the hop's go: "..t.points.." LINE "..t.line)
        -- The two ledgers can bank a tick apart: a manual popped into a seen hop banks a tick before the hop does.
        -- The go was settled at the catch, so the hop's landing keeps the manual's 10 in it.
        local y=pair_world()
        y.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});y.tick()
        y.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=105})
        y.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});y.tick()
        y.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=105,banked_total=157});y.tick()
        check(big(y)==30,"the manual banks with the hop still in the air: "..big(y))
        y.air=landed(1,300);y.tick()
        t=y.last()
        check(t.points==30 and t.line==30,"the seen hop lands and keeps the manual: "..t.points.." LINE "..t.line)
    end)
    case("grind_shows_and_banks_with_the_hop_in_one_tick",function()
        -- A Barspin in the air; a grind's row shows and the landing banks the hop and the grind, all in one tick. The
        -- grind came while the hop was in the air, so it is that hop's go: 20 + 6, not 6.
        local w=pair_world()
        w.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});w.tick()
        w.air=landed(1,300)
        w.hv=held_view({started=1,rows={{name="Double Peg Grind"}},banked_count=1,banked_points=60,banked_total=90});w.tick()
        local t=w.last()
        check(t.points==26 and t.line==26 and names(t)=="Barspin,Double Peg Grind",
            "the hop and its grind bank as one go: "..t.points.." LINE "..t.line)
        -- A row still to bank after that landing came after it: it starts a new go, as before.
        local x=pair_world()
        x.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});x.tick()
        x.air=landed(1,300)
        x.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});x.tick()
        t=x.last()
        check(t.points==3 and t.line==20,"a manual still to bank after the landing starts at 3: "..t.points.." LINE "..t.line)
        -- The hop and its grind bank and a manual shows still to bank, all in one tick: the manual came after the
        -- landing and starts at 3.
        local y=pair_world()
        y.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});y.tick()
        y.hv=held_view({active=true,holding=true,started=1,rows={{name="Double Peg Grind"}},pending_points=80});y.tick()
        y.air=landed(1,300)
        y.hv=held_view({active=true,holding=true,started=2,rows={{name="Double Peg Grind"},{name="Manual"}},
            banked_count=1,banked_points=80,banked_total=120,pending_points=35});y.tick()
        t=y.last()
        check(t.points==3 and t.line==28,"the manual after the landing starts at 3: "..t.points.." LINE "..t.line)
    end)
    case("held_bank_in_the_crash_tick",function()
        -- A manual banks on the wheels and the rider crashes in the same tick. The bank came first (a stopped ride
        -- banks nothing), so the line closes with it in: LINE: 3, whether Entry already reads fallen or still riding.
        for _,phase in {"fallen","riding"} do
            local w=pair_world()
            w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=38});w.tick()
            w.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=38});w.tick()
            w.phase=phase
            w.air=air({stopped=true})
            w.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=38,banked_total=57});w.tick()
            local t=w.last()
            check(type(t)=="table" and t.closed and t.line==3 and t.multiplier==1.5,
                phase..": the line closes on the bank: "..(type(t)=="table" and tostring(t.closed).." LINE "..t.line or tostring(t)))
            w.tick(3)
            t=w.last()
            check(type(t)=="table" and t.closed and t.line==3,phase..": and stays closed")
        end
        -- The chunk lost in the crash instead, with nothing banked: the line goes, as before.
        local x=pair_world()
        x.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=38});x.tick()
        x.air=air({stopped=true})
        x.hv=held_view({started=1,rows={{name="Manual"}},lost_count=1,last_outcome="lost"});x.tick()
        check(x.last()=="nil","a lost chunk with nothing banked: gone")
    end)
    case("held_view_goes_away",function()
        -- Ride drops a held ledger that faults: with no held view the held points leave the big number, the timer
        -- drains and the line goes as an air-only line does.
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick(30)
        check(w.line:status().holding and w.last().timer==1 and big(w)==3,"a shown manual holds the line")
        w.hv=nil;w.tick()
        local s=w.line:status()
        check(not s.holding and s.held==0 and s.points==0 and big(w)==0,"no held view: nothing held: "..s.points)
        w.seconds(1)
        check(math.abs(w.last().timer-.9)<.002,"the timer drains: "..w.last().timer)
        w.seconds(9.2)
        check(w.last()=="nil","with nothing banked the line goes when the timer runs out")
        -- With a bank before it, the line closes on what was banked.
        local x=pair_world()
        x.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});x.tick()
        x.air=landed(1,300);x.tick()
        x.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});x.tick()
        x.hv=nil;x.seconds(10.3)
        check(x.last().closed and x.last().line==20,"closed on LINE: 20")
        -- A view that comes back is a baseline: its rows and banks are not shown again.
        local y=pair_world()
        y.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});y.tick()
        local made=y.sdk.made
        y.hv=nil;y.tick()
        y.hv=held_view({started=2,rows={{name="Manual"},{name="Manual"}},banked_count=1,banked_points=70,banked_total=105});y.tick()
        check(y.sdk.made==made and y.last().line==0,"a returning view adds no row and no bank")
    end)
    case("held_follow_while_not_riding",function()
        -- Once the ride has ended (fallen), a held bank opens no line and a held row adds no row.
        local w=pair_world()
        w.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});w.tick()
        w.air=landed(1,300);w.tick()
        w.phase="fallen";w.tick()
        check(w.last().closed,"the fall closes the line")
        w.hv=held_view({banked_count=1,banked_points=70,banked_total=105});w.tick()
        local t=w.last()
        check(t.closed and t.line==20,"a bank after the fall changes nothing shown: "..tostring(t.closed).." "..t.line)
        local x=pair_world()
        x.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});x.tick()
        x.air=landed(1,300);x.tick()
        x.phase="fallen"
        x.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});x.tick()
        t=x.last()
        check(type(t)=="table" and t.closed and names(t)=="Barspin","a row after the fall is not added")
        -- On the board nothing opens either.
        local y=pair_world()
        y.phase="skateboard"
        y.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35,
            banked_count=1,banked_points=70,banked_total=105});y.tick(3)
        check(y.count()==0,"nothing is sent off the bike")
    end)
    case("held_two_shows_one_tick",function()
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=2,rows={{name="Double Peg Grind"},{name="Manual"}},pending_points=115})
        w.tick()
        check(names(w.last())=="Double Peg Grind,Manual" and w.sdk.made==2 and big(w)==11,"two rows from one tick: "..names(w.last()))
        w.hv=held_view({active=true,holding=true,started=5,rows={{name="Manual"},{name="Nose Manual"},{name="Manual"},{name="Nose Manual"}},
            pending_points=200});w.tick()
        check(names(w.last())=="Double Peg Grind,Manual,Nose Manual,Manual,Nose Manual" and w.sdk.made==5,
            "three more shown with four in the view's rows: the newest three join: "..names(w.last()))
    end)
    case("held_status_and_scope",function()
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick()
        local s=w.line:status()
        check(s.points==3 and s.held==3 and s.holding and s.line==0,"status points include the held 3")
        local x=pair_world()
        local wrong=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35})
        wrong.scope="authored_mod_score_only"
        x.hv=wrong;x.tick(3)
        check(x.count()==0,"a view of another scope is not read")
        wrong=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35})
        wrong.native_score=true
        x.hv=wrong;x.tick(3)
        check(x.count()==0,"nor one that claims native score")
    end)
    case("combo_walk_barspin_in_pop",function()
        -- Section E's variant on the real held ledger: a Barspin caught in the pop out of the manual banks beside the
        -- chunk on the same landing; a manual after that starts the big number again.
        local w=held_world()
        w.hold(10,"idle")
        w.hold(30,"manual")
        check(names(w.last())=="Manual" and big(w)==3,"the manual shows at 3")
        w.hold(60,"manual")
        w.hold(10,"air");w.ride:catch({"barspin"});w.hold(1,"air")
        check(names(w.last())=="Manual,Barspin" and big(w)==30,"the Barspin joins the manual's go: "..big(w))
        w.hold(4,"idle");w.ride:land();w.hold(1,"idle",{verdict=1})
        local t=w.last()
        check(w.ledger:view().banked_count==1 and t.line==30 and big(w)==30,"both bank: LINE "..t.line.." big "..big(w))
        w.hold(40,"idle")
        w.hold(30,"manual")
        t=w.last()
        check(names(t)=="Manual,Barspin,Manual" and big(w)==3 and t.line==30,"the next manual starts again at 3: "..big(w))
    end)
    -- The ring is the line's bank over its bases as the mod scored them, not over the whole numbers LINE adds up. In
    -- trial t40 (a trial copy of mod 2375007a) a Double Peg Grind chunk of 95 banked as 142 and its trace line read
    -- "line=9 x1.6": 142 / 9 after 95 was floored to 9 on screen, where a one-kind chunk is x1.5.
    case("held_ring_t40_grind_chunk",function()
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Double Peg Grind"}},pending_points=95});w.tick()
        w.hv=held_view({started=1,rows={{name="Double Peg Grind"}},banked_count=1,banked_points=95,banked_total=142});w.tick()
        local t=w.last()
        check(t.line==9 and t.points==9,"the chunk shows 9 and LINE 9, floored as before: "..t.points.." LINE "..t.line)
        check(t.multiplier==1.5,"the t40 grind chunk, 95 banked as 142, reads x1.5: x"..t.multiplier)
        w.seconds(10.5)
        t=w.last()
        check(t.closed and t.line==9 and t.multiplier==1.5,"the closed line keeps x1.5: x"..t.multiplier)
        w.hv=held_view({started=1,rows={{name="Double Peg Grind"}},banked_count=2,banked_points=165,banked_total=247});w.tick()
        t=w.last()
        check(not t.closed and t.line==7 and t.multiplier==1.5,
            "a bank on the closed line opens a new line with its own sum: LINE "..t.line.." x"..t.multiplier)
    end)
    case("held_ring_two_chunks",function()
        -- A Manual of 35 banked as 52, then a Manual and a grind (two kinds, x2) of 105 banked as 210.
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=35});w.tick()
        w.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=35,banked_total=52});w.tick()
        check(w.last().line==3 and w.last().multiplier==1.5,"the first chunk: LINE 3, 52 / 35 = x1.5: x"..w.last().multiplier)
        w.hv=held_view({active=true,holding=true,started=3,rows={{name="Manual"},{name="Manual"},{name="Double Peg Grind"}},
            banked_count=1,banked_points=35,banked_total=52,pending_points=105});w.tick()
        w.hv=held_view({started=3,rows={{name="Manual"},{name="Manual"},{name="Double Peg Grind"}},
            banked_count=2,banked_points=140,banked_total=262});w.tick()
        local t=w.last()
        check(t.line==13 and t.multiplier==1.9,"both chunks: LINE 3 + 10, 262 / 140 = x1.9: LINE "..t.line.." x"..t.multiplier)
    end)
    case("held_ring_hop_and_chunk",function()
        -- A Barspin hop of 200 banked as 300 and a Manual of 38 banked as 57, in both orders: 357 / 238 = x1.5.
        local w=pair_world()
        w.air=air({active=true,tricks=1,pending_points=200,rows=BARSPIN});w.tick()
        w.air=landed(1,300);w.tick()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=38});w.tick()
        w.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=38,banked_total=57});w.tick()
        local t=w.last()
        check(t.line==23 and t.multiplier==1.5,"the hop, then the chunk: LINE 20 + 3, x1.5: LINE "..t.line.." x"..t.multiplier)
        local x=pair_world()
        x.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=38});x.tick()
        x.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=38,banked_total=57});x.tick()
        check(x.last().line==3 and x.last().multiplier==1.5,"the chunk alone: LINE 3 x1.5: x"..x.last().multiplier)
        x.air=landed(1,300);x.tick()
        t=x.last()
        check(t.line==23 and t.multiplier==1.5,"the chunk, then the hop: LINE 3 + 20, x1.5: LINE "..t.line.." x"..t.multiplier)
    end)
    case("hop_ring_as_before",function()
        -- A hop whose base is a multiple of ten reads as it did when the ring divided by LINE, since LINE then holds
        -- its base at a tenth exactly. This pins the rounding too, to the last bit: 81 on a base of 60 is exactly
        -- 1.35, and the ring has read x1.3 for it, as it still does. A hop with a repeated trick is not such a hop
        -- (hop_ring_repeated_trick below).
        local w=pair_world()
        w.air=landed(1,81,60);w.tick()
        local t=w.last()
        check(t.line==6 and t.multiplier==1.3,"81 on 60 reads x1.3 as before: LINE "..t.line.." x"..t.multiplier)
        -- At the caps: LINE stops at 999,999,999 and the bank at 999,999,999 mod points, so the ring reads x1.
        local x=pair_world()
        x.air=landed(1,999999999,999999990);x.tick()
        check(x.last().line==99999999 and x.last().multiplier==1,"one huge hop: LINE "..x.last().line.." x"..x.last().multiplier)
        for i=2,12 do x.air=landed(i,999999999,999999990);x.tick() end
        t=x.last()
        check(t.line==999999999 and t.multiplier==1,"twelve: LINE at its cap, x1: LINE "..t.line.." x"..t.multiplier)
    end)
    case("hop_ring_repeated_trick",function()
        -- The real ledger scores a trick repeated in one hop at 1 - 0.25 a repeat of its base (score_runtime.lua
        -- totals), so two One Footers are 100 + 75 = 175, a base that is not a multiple of ten. The ring is the bank
        -- over 175 as scored, not over the 170 LINE's floor of 17 stands for.
        local w=world()
        w.ride:catch({"one_footer"});w.ride:catch({"one_footer"});w.tick()
        check(w.last().points==17,"two One Footers in one hop are 175 base, 17 on screen: "..w.last().points)
        local ok,closed=w.ride:land();w.tick()
        local t=w.last()
        check(ok and closed.points==175 and closed.score==262,"the mod banks 175 as 262: "..tostring(closed.points).." "..tostring(closed.score))
        check(t.line==17 and t.multiplier==1.5,"alone: LINE 17, 26.2 / 17.5 reads x1.5: LINE "..t.line.." x"..t.multiplier)
        -- A second hop, a Tailwhip and a One Footer: 450 banked as 1080. The line has banked 1342 on 625 as scored.
        w.ride:catch({"tailwhip","one_footer"});w.tick()
        ok,closed=w.ride:land();w.tick()
        t=w.last()
        check(ok and closed.points==450 and closed.score==1080 and w.ride.score:view().banked_total==1342,"the second hop banks 1080")
        check(t.line==62 and t.multiplier==2.1,
            "in a line: LINE 17 + 45, 134.2 / 62.5 reads x2.1, where 134.2 / 62 would read x2.2: LINE "..t.line.." x"..t.multiplier)
    end)
    -- The big number's rule for a row the held view shows in the tick a hop banks, with nothing held left to bank.
    -- A Manual or Nose Manual needs a wheel on the ground (held_score.lua step), so one cannot show while a hop is in
    -- the air: after a catch seen in the air before this tick, it came after that hop's landing and starts its own go.
    -- A grind or stall shows on the pegs in the air, so it can belong to the hop, as grind_shows_and_banks_with_the_
    -- hop_in_one_tick shows. Constructed views only, from the reviewers' edgeorders probe (N2).
    case("manual_after_a_seen_hop_lands_in_one_tick",function()
        -- One long view: the Tailwhip hop seen in the air lands and banks 700; then a Manual shows, is put down and
        -- banks on the wheels, 47 as 70. The manual came after the landing: its own go, 4, with LINE 35 + 4.
        local w=world()
        w.air,w.hv=air(),held_view({started=1,rows={{name="Double Peg Grind"}},banked_count=1,banked_points=60,banked_total=90})
        function w.bike:score_view() return w.air,"none","airborne",w.hv end
        w.tick()
        w.air=air({active=true,tricks=1,pending_points=350,rows={{name="Tailwhip"}}});w.tick()
        check(big(w)==35 and w.last().line==0,"the Tailwhip in the air: "..big(w))
        w.air=air({landed_combos=1,banked_total=700,last_closed={outcome="landed",rows={{name="Tailwhip"}},tricks=1,points=350}})
        w.hv=held_view({started=2,rows={{name="Double Peg Grind"},{name="Manual"}},banked_count=2,banked_points=107,banked_total=160})
        w.tick()
        local t=w.last()
        check(t.points==4 and t.line==39 and names(t)=="Tailwhip,Manual",
            "the manual after the landing starts its own go: "..t.points.." LINE "..t.line.." | "..names(t))
        -- A Nose Manual is the same.
        local x=pair_world()
        x.air=air({active=true,tricks=1,pending_points=350,rows={{name="Tailwhip"}}});x.tick()
        x.air=air({landed_combos=1,banked_total=700,last_closed={outcome="landed",rows={{name="Tailwhip"}},tricks=1,points=350}})
        x.hv=held_view({started=1,rows={{name="Nose Manual"}},banked_count=1,banked_points=47,banked_total=70});x.tick()
        t=x.last()
        check(t.points==4 and t.line==39,"a nose manual after the landing starts its own go: "..t.points.." LINE "..t.line)
    end)
    case("row_and_bank_after_an_earlier_hop_bank",function()
        -- The hop banked in an earlier view and stays up (35); then one view: a Manual shows, is put down and banks
        -- on the wheels. No hop is in the air or banked in this tick, and nothing held was waiting: the row starts a
        -- new go, 4, not 39.
        local w=pair_world()
        w.air=air({active=true,tricks=1,pending_points=350,rows={{name="Tailwhip"}}});w.tick()
        w.air=air({landed_combos=1,banked_total=700,last_closed={outcome="landed",rows={{name="Tailwhip"}},tricks=1,points=350}})
        w.tick()
        check(big(w)==35 and w.last().line==35,"the banked hop stays up: "..big(w))
        w.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=47,banked_total=70});w.tick()
        local t=w.last()
        check(t.points==4 and t.line==39,"a row and its bank with no hop in this tick start a new go: "..t.points.." LINE "..t.line)
    end)
    case("manual_with_a_hop_caught_and_banked_in_one_view",function()
        -- One long view holds a Manual's row, the hop's catch and the landing that banks both. Its catch was not seen
        -- in the air, so the Manual may have been popped into the hop (held_score.lua banks a popped manual at the
        -- hop's landing) and is kept in the hop's go: 35 + 10. If the Manual came after the landing instead, the view
        -- is the same and 45 shows where 10 is right; the README states that limit.
        local w=pair_world()
        w.air=air({landed_combos=1,banked_total=700,last_closed={outcome="landed",rows={{name="Tailwhip"}},tricks=1,points=350}})
        w.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=105,banked_total=157});w.tick()
        local t=w.last()
        check(t.points==45 and t.line==45,"the manual stays in the unseen hop's go: "..t.points.." LINE "..t.line)
    end)
    case("held_bank_before_the_catch_in_one_view",function()
        -- The reviewers' N1 order: a Manual (105) shows and waits to bank; then one view holds its bank and a catch
        -- still in the air. The held ledger banks only on a grounded frame (a chunk ended on the wheels waits once the
        -- bike is off the ground, held_score.lua step), and Ride gives a landing's verdict to both ledgers in one
        -- frame (ride_runtime.lua score_frame), so this bank came before the hop left the ground. At the catch nothing
        -- held was still to bank, and by the README the catch starts its own go: 35, then LINE 10 + 35.
        local w=pair_world()
        w.hv=held_view({active=true,holding=true,started=1,rows={{name="Manual"}},pending_points=105});w.tick()
        w.hv=held_view({holding=true,started=1,rows={{name="Manual"}},pending_points=105});w.tick()
        w.air=air({active=true,tricks=1,pending_points=350,rows={{name="Tailwhip"}}})
        w.hv=held_view({started=1,rows={{name="Manual"}},banked_count=1,banked_points=105,banked_total=157});w.tick()
        check(big(w)==35 and w.last().line==10,"the bank, then the catch: the catch's own go: "..big(w).." LINE "..w.last().line)
        w.air=air({landed_combos=1,banked_total=700,last_closed={outcome="landed",rows={{name="Tailwhip"}},tricks=1,points=350}})
        w.tick()
        check(big(w)==35 and w.last().line==45,"the hop lands: 35, LINE 45: "..big(w).." LINE "..w.last().line)
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
