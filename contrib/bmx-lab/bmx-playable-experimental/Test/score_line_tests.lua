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
            quality={available=true,qualified=true,scope="measured_mod_landing_v1",serial=frame.serial,
                physics_epoch=frame.physics_epoch,source_observation_serial=frame.source.observation_serial,
                grounded=true,support_known=true,observations_complete=true,owned_bodies_excluded=true,
                native_landing=false,body_up_alignment=1,support_up_alignment=1,heading_cos=1,
                closing_normal_speed=1,settled_seconds=.06666666666666667,settled_samples=4}
        end
        return self.score:land(frame,quality)
    end
    return f
end
-- A constructed Entry and reskate around one score line. w.ride is the ledger of the ride under way (nil: none),
-- w.phase Entry's phase, w.answer what hud.score_line answers a line with ({true} or {false, why}, or a raise).
local function world(options)
    options=options or {}
    local w={phase="riding",calls={},lines={},view_reads=0,status_reads=0,answer={true},ride=ledger()}
    local R={hud={}}
    function R.log(line) w.lines[#w.lines+1]=line end
    if options.no_hud then R.hud=nil
    else
        function R.hud.score_line(t)
            if t==nil then w.calls[#w.calls+1]="nil";return true end
            local copy=table.clone(t);copy.tricks=table.clone(t.tricks)
            w.calls[#w.calls+1]=copy
            if w.raise then error(w.raise,0) end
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
local function same(a,b)
    if #a~=#b then return false end
    for i=1,#a do if a[i]~=b[i] then return false end end
    return true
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
        check(t.points==20 and t.multiplier==1.5 and t.line==0 and t.timer==1 and t.closed==false,
            "the hop's 200 points at a tenth, its x1.5, nothing banked yet and a full ring")
        w.tick(20)
        check(w.count()==21 and w.last().timer==1,"called once a tick, and the timer holds while the hop is in the air")
        check(w.line:status().hop_open,"the hop is open")
    end)
    case("a banked hop puts its total in LINE at the display scale, and the timer drains a tenth a second",function()
        local w=world()
        w.ride:catch({"barspin"});w.tick()
        local ok,closed=w.ride:land()
        check(ok and closed.score==300,"the mod banks 300 for a Barspin hop")
        w.tick()
        local t=w.last()
        check(t.line==30 and t.points==20 and t.multiplier==1.5 and t.timer==1 and names(t)=="Barspin" and not t.closed,
            "LINE reads 30, and the big number and ring stay on the hop just banked")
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
        check(names(t)=="Barspin,Barspin" and t.line==30 and t.points==20 and t.multiplier==1.5 and not t.closed,
            "the second hop's name joins the line's rows, and the big number and ring are that hop's")
        local held=t.timer
        check(math.abs(held-.65)<.004,"the ring as it was at the catch")
        w.tick(12)
        w.ride:catch({"tailwhip"});w.tick()
        t=w.last()
        check(names(t)=="Barspin,Barspin,Tailwhip" and t.points==55 and math.abs(t.multiplier-2.4)<1e-9 and t.timer==held,
            "newest last; 200 + 350 points, at x2 times the combination's 1.2, and the timer held while in the air")
        local ok,closed=w.ride:land();w.tick()
        t=w.last()
        check(ok and closed.score==1320 and t.line==162 and t.timer==1,"LINE 30 + 132, and a full ring again")
        check(w.ride.score:view().banked_total==1620 and w.ride.score:view().landed_combos==2,"the mod banked its own two hops")
    end)
    case("the display scale: a Barspin hop reads 30 and a Barspin and Tailwhip 132",function()
        check(Line.rules.display_scale==.1,"one named scale")
        local w=world()
        w.ride:catch({"barspin"});w.tick()
        check(w.last().points==20 and w.last().multiplier==1.5,"20 x1.5")
        w.ride:land();w.tick()
        check(w.last().line==30,"banks 300, reads 30")
        local x=world()
        x.ride:catch({"barspin","tailwhip"});x.tick()
        check(x.last().points==55 and math.abs(x.last().multiplier-2.4)<1e-9,"550 points read 55, at x2.4")
        x.ride:land();x.tick()
        check(x.last().line==132 and x.ride.score:view().banked_total==1320,"banks 1320, reads 132, and 55 x2.4 is 132")
    end)
    case("the line runs out: closed for 2 s with what it banked, then nil once",function()
        local w=world()
        w.ride:catch({"barspin","tailwhip"});w.tick();w.ride:land();w.tick()
        w.seconds(9.9)
        check(not w.last().closed and w.last().timer>0,"still running just short of 10 s")
        w.seconds(.2)
        local t=w.last()
        check(t.closed==true and t.line==132 and t.timer==0,"then the closed look, LINE 132")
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
        check(t.closed and t.line==30,"the line closes on the 30 it banked")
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
        check(t.closed and t.line==30,"closed on the 30 banked")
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
        check(w.last().line==52,"and banks 350 x1.5 as 52")
    end)
    case("a ride ending another way ends its line, and on the board the line goes at once",function()
        -- A Return while the line runs: Entry returns before the ride's scoring has stopped.
        local w=world()
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.phase="returning";w.tick()
        check(w.last().closed and w.last().line==30,"closed on the banked 30")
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
    end)
    case("a refused line keeps its state, is asked for again each tick, and each reason is logged once",function()
        local w=world()
        w.answer={false,"not while a menu is open"}
        w.ride:catch({"barspin"});w.tick();w.ride:land();w.tick()
        w.seconds(2)
        check(w.count()==122 and w.last().line==30 and math.abs(w.last().timer-.8)<.002,"asked each tick, the line kept running")
        check(#w.lines==1 and w.lines[1]=="[BMX] The bike's score line is held back: not while a menu is open","said once")
        w.answer={false,"never in a multiplayer session"};w.tick(10)
        w.answer={false,"not while a menu is open"};w.tick(10)
        check(#w.lines==2 and string.find(w.lines[2],"multiplayer",1,true)~=nil,"each new reason once")
        w.answer={true};w.tick()
        check(w.last().line==30 and not w.last().closed,"allowed again, the same line")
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
