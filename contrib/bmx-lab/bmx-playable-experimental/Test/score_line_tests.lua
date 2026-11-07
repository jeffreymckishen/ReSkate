-- The bike's line in skate.'s score HUD (plugin/score_line.lua), from the mod's real ledger (score_runtime.lua).
-- Catches, applications and landings are fed to the ledger with constructed frames, as score_runtime_tests does, and
-- the Entry around them answers only score_view and status. reskate.hud.score_line records each call and answers
-- as the case says. Nothing here is the plugin Host, the SDK's line, the game's HUD or a real landing.
local Line=require("./score_line")
local Score=require("./score_runtime")
local T={}
local H=1/60
local TICK=1000/60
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
-- skate.'s trick list as the SDK keeps it for a plugin's line, after Extension/UI/score_line_hud.cpp show_rows and
-- score_line.h fresh_rows and LineStart: rows newest first, each made once with an id of its own. A line shown after
-- none, or after a closed one, starts from an empty list; a list equal to the one shown changes nothing; otherwise
-- only the rows the shown list cannot account for are made, at the front, and those past the list's end go.
local function sdk_rows()
    local s={rows={},open=false,made=0}
    local function fresh_rows(shown,wanted)
        for fresh=0,#wanted-1 do
            local kept=#wanted-fresh
            if kept<=#shown then
                local eq=true
                for i=1,kept do if wanted[fresh+i]~=shown[i] then eq=false;break end end
                if eq then return fresh end
            end
        end
        return #wanted
    end
    -- One step of the SDK's with what the plugin last sent; shown false for a step that did not show it.
    function s.step(t,shown)
        if t==nil or not shown then s.open=false;return end
        if not s.open and not t.closed then s.rows={} end
        s.open=not t.closed
        local wanted,names={},{}
        for i=#t.tricks,1,-1 do wanted[#wanted+1]=t.tricks[i] end
        for i,row in s.rows do names[i]=row.name end
        if same(names,wanted) then return end
        local fresh=fresh_rows(names,wanted)
        local rows={}
        for i=1,fresh do s.made+=1;rows[i]={name=wanted[i],id=s.made} end
        for i=1,#wanted-fresh do rows[fresh+i]=s.rows[i] end
        s.rows=rows
    end
    -- The rows the widget draws: the newest 3, as their ids.
    function s.drawn()
        local ids={}
        for i=1,math.min(3,#s.rows) do ids[i]=s.rows[i].id end
        return ids
    end
    return s
end
-- A constructed Entry and reskate around one score line. w.ride is the ledger of the ride under way (nil: none),
-- w.phase Entry's phase, w.answer what hud.score_line answers a line with ({true} or {false, why}, or a raise).
-- w.sdk is the SDK's trick list fed with every call.
local function world(options)
    options=options or {}
    local w={phase="riding",calls={},lines={},view_reads=0,status_reads=0,answer={true},ride=ledger(),sdk=sdk_rows()}
    local R={hud={}}
    function R.log(line) w.lines[#w.lines+1]=line end
    if options.no_hud then R.hud=nil
    else
        function R.hud.score_line(t)
            if t==nil then w.calls[#w.calls+1]="nil";w.sdk.step(nil);return true end
            local copy=table.clone(t);copy.tricks=table.clone(t.tricks)
            w.calls[#w.calls+1]=copy
            if w.raise then error(w.raise,0) end
            w.sdk.step(copy,w.answer[1]==true)
            return table.unpack(w.answer)
        end
    end
    local bike={}
    function bike:score_view()
        w.view_reads+=1
        if not w.ride then return nil,"ride_unavailable","unavailable" end
        return w.ride.score:view(),"none","airborne"
    end
    function bike:status() w.status_reads+=1;return {phase=w.phase} end
    w.R,w.bike=R,bike
    w.line=Line.new(R,bike)
    function w.tick(n,ms) for _=1,n or 1 do w.line:step(ms or TICK) end end
    -- Ticks for this many seconds.
    function w.seconds(s) w.tick(math.round(s*60)) end
    function w.last() return w.calls[#w.calls] end
    function w.count() return #w.calls end
    return w
end
local function names(t) return table.concat(t.tricks,",") end
function T.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(name,fn)
        cases+=1
        local ok,why=pcall(fn)
        if not ok then error(name..": "..tostring(why),0) end
    end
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
    case("rows keep the newest 5, newest last",function()
        local w=world()
        local kinds={"barspin","tailwhip","barspin","tailwhip","barspin","tailwhip","barspin"}
        for i,kind in kinds do w.ride:catch({kind});w.tick();w.ride:land();w.tick();check(#w.last().tricks==math.min(i,5),"rows "..i) end
        check(names(w.last())=="Barspin,Tailwhip,Barspin,Tailwhip,Barspin","the last five catches")
        check(not w.last().closed and w.last().timer==1,"one line across seven hops")
        check(w.sdk.made==7,"and each catch made one row in the SDK's list: "..w.sdk.made)
    end)
    case("each catch of a chained line makes one row, even a name all 5 rows already hold",function()
        -- Seven Barspin hops 3.5 s apart, as in chop-scoreline1: from the sixth the full list is the one shown, which
        -- the SDK would take as no new row.
        local w=world()
        for i=1,7 do
            w.seconds(3)
            local before,made=w.sdk.drawn(),w.sdk.made
            w.ride:catch({"barspin"});w.tick()
            if i>=6 then
                check(#w.last().tricks==4 and w.sdk.made==made,"catch "..i..": sent once without its name, no row made")
                check(same(w.sdk.drawn(),before),"catch "..i..": which changes no drawn row")
                w.tick()
            end
            local t=w.last()
            check(w.sdk.made==made+1 and w.sdk.drawn()[1]==w.sdk.made,"catch "..i..": one new row, at the front")
            check(#t.tricks==math.min(i,5) and names(t)==table.concat(table.create(math.min(i,5),"Barspin"),","),"catch "..i..": all its rows sent")
            w.tick(5);w.ride:land();w.tick(5)
            check(w.sdk.made==made+1,"hop "..i..": no row in the air or at the landing")
        end
        check(not w.last().closed and w.last().line==140 and w.last().multiplier==1.5
            and w.ride.score:view().landed_combos==7,"seven base 20 hops in one LINE 140 x1.5")
    end)
    case("two names caught in one step make two rows when the list repeats itself",function()
        -- Barspin and Tailwhip caught together each hop: from the fourth hop the newest 5 (T,B,T,B,T) are the list
        -- shown, and the SDK would take them as none new.
        local w=world()
        for i=1,5 do
            w.seconds(3)
            local made=w.sdk.made
            w.ride:catch({"barspin","tailwhip"});w.tick()
            if i>=4 then
                check(names(w.last())=="Tailwhip,Barspin,Tailwhip" and w.sdk.made==made,"hop "..i..": sent once without its two names")
                w.tick()
            end
            check(w.sdk.made==made+2 and #w.last().tricks==math.min(2*i,5),"hop "..i..": two new rows: "..(w.sdk.made-made))
            w.ride:land();w.tick(5)
        end
        check(names(w.last())=="Tailwhip,Barspin,Tailwhip,Barspin,Tailwhip","the newest 5, newest last")
        -- A list that differs from the one shown is sent in full at once: a Barspin on its own after them.
        local made=w.sdk.made
        w.ride:catch({"barspin"});w.tick()
        check(w.sdk.made==made+1 and names(w.last())=="Barspin,Tailwhip,Barspin,Tailwhip,Barspin","at once")
    end)
    case("a catch arriving during a repeated row refresh is kept for the next tick",function()
        local w=world()
        for _=1,5 do w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick() end
        local made=w.sdk.made
        w.ride:catch({"barspin"});w.tick()
        check(w.sdk.made==made and #w.last().tricks==4,"sixth catch prepares room")
        w.ride:catch({"barspin"});w.tick()
        check(w.sdk.made==made and #w.last().tricks==3,"seventh catch also prepares room without a false row")
        w.tick()
        check(w.sdk.made==made+2 and #w.last().tricks==5,"both catches arrive as new rows")
        w.ride:land();w.tick(5)
        check(w.sdk.made==made+2,"landing and idle ticks make no extra row")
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
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
