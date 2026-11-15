-- The held-trick ledger (plugin/held_score.lua) driven with constructed scalars at 60 Hz, as Ride's score_frame
-- passes them. Nothing here is a measured body, a wheel ray, a rail or the game.
local Held=require("./held_score")
local T={}
local H=1/60
-- What a frame looks like on the wheels at 4 m/s. Each kind below changes only what it names.
local KINDS={
    idle={},
    manual={front=false,manual=true},
    lift={manual=true},
    nose={rear=false,nose=true},
    nose_lift={nose=true},
    air={grounded=false,front=false,rear=false},
    grind={grounded=false,front=false,rear=false,touch=true},
    hop={grounded=false,front=false,rear=false,peg_hop=true},
}
local function driver()
    local d={h=Held.new(),n=0,step=H}
    -- One frame of a kind, with any fields of extra on top. Returns step()'s answer.
    function d.frame(kind,extra)
        local o=KINDS[kind or "idle"]
        local function get(name,default)
            if extra and extra[name]~=nil then return extra[name] end
            if o[name]~=nil then return o[name] end
            return default
        end
        d.n+=1
        d.time=get("time",1+d.n*d.step)
        return d.h:step(d.time,H,get("grounded",true),get("front",true),get("rear",true),get("gspeed",4),
            get("manual",false),get("nose",false),get("touch",false),get("rspeed",4),get("peg_hop",false),
            get("crash",false),get("verdict",0))
    end
    function d.run(k,kind,extra) for _=1,k do d.frame(kind,extra) end return d.h:view() end
    function d.view() return d.h:view() end
    return d
end
local function manual_points(t,v) return math.min(600,math.floor(30*math.min(t,8)+10*v*t+1e-6)) end
function T.run()
    local cases,n=0,0
    local function check(ok,why) n+=1;assert(ok,why) end
    local function case(name,fn)
        cases+=1
        local ok,why=pcall(fn)
        if not ok then error(name..": "..tostring(why),0) end
    end
    local function nothing(v,why)
        check(v.started==0 and v.banked_count==0 and v.lost_count==0 and v.pending_points==0 and not v.active
            and not v.holding,why)
    end
    case("manual_short_leaves_no_trace",function()
        local d=driver()
        d.run(2,"idle");d.run(27,"manual")
        check(d.view().started==0,"0.45 s of manual has not shown")
        d.run(60,"idle")
        nothing(d.view(),"a manual shorter than its show time leaves nothing: no row, bank, loss or points")
    end)
    case("manual_shows_at_half_second",function()
        local d=driver()
        d.run(1,"idle")
        local v=d.run(29,"manual")
        check(v.started==0 and not v.active and v.pending_points==0,"29 frames (0.483 s): not yet")
        v=d.run(1,"manual")
        check(v.started==1 and v.active and v.kind_name=="Manual" and #v.rows==1 and v.rows[#v.rows].name=="Manual",
            "the 30th frame (0.5 s) shows it")
        check(v.pending_points==35,"floor(30*0.5 + 10*2) = 35, got "..v.pending_points)
        check(v.holding,"a growing manual holds the line")
    end)
    case("manual_lift_does_not_count",function()
        local d=driver()
        d.run(1,"idle");d.run(60,"lift");d.run(30,"idle")
        nothing(d.view(),"the lift on both wheels is not a manual")
        d.run(60,"nose_lift");d.run(30,"idle")
        nothing(d.view(),"nor is a nose manual's lift")
    end)
    case("manual_grows_and_caps",function()
        local d=driver()
        d.run(1,"idle")
        local v=d.run(120,"manual")
        check(v.pending_points==140,"2 s at 4 m/s is 140, got "..v.pending_points)
        v=d.run(360,"manual")
        check(v.pending_points==560,"8 s: 30*8 + 10*32 = 560, got "..v.pending_points)
        local capped,last,most=nil,v.pending_points,0
        for frame=481,720 do
            v=d.run(1,"manual")
            check(v.pending_points>=last,"points never fall while the manual holds")
            last=v.pending_points;most=math.max(most,last)
            if last==600 and not capped then capped=frame end
        end
        check(capped and capped<=541 and most==600,"600 is reached by about 9 s and never passed: "..tostring(capped))
        d=driver();d.run(1,"idle");d.run(capped,"manual")
        check(d.view().holding,"holding at the cap")
        d.run(29,"manual")
        check(d.view().holding and d.view().pending_points==600,"still holding 29 frames after growth stopped")
        d.run(2,"manual")
        check(not d.view().holding and d.view().active,"not holding 0.5 s after growth stopped, still shown")
    end)
    case("front_tap_gap",function()
        local d=driver()
        d.run(1,"idle");d.run(40,"manual")
        local v=d.run(5,"lift")
        check(v.started==1 and v.active,"a 5-frame front tap keeps the segment")
        v=d.run(20,"manual")
        check(v.started==1 and v.pending_points==manual_points(60*H,4),
            "the tap frames add no credit: 60 manual frames' worth, got "..v.pending_points)
        v=d.run(7,"lift")
        check(not v.active and v.started==1,"7 frames end it")
        v=d.run(40,"manual")
        check(v.started==2,"the next manual is a segment of its own")
    end)
    case("manual_front_down_banks_after_settle",function()
        local d=driver()
        d.run(1,"idle");d.run(60,"manual")
        local points=d.view().pending_points
        check(points==70,"1 s at 4 m/s is 70")
        local ended
        for i=1,10 do
            d.frame("idle")
            if not d.view().active then ended=i;break end
        end
        check(ended==6 or ended==7,"the segment ends once the front has been down over 0.1 s: "..tostring(ended))
        check(d.view().pending_points==70 and d.view().holding and d.view().banked_count==0,"its points wait in the chunk")
        -- The end frame is the chunk's first grounded frame with nothing held.
        d.run(10,"idle")
        check(d.view().banked_count==0,"not banked on the 11th grounded frame")
        local v=d.run(1,"idle")
        check(v.banked_count==1 and v.banked_points==70 and v.banked_total==math.floor(70*1.5),
            "banked on the 12th: floor(70*1.5) = 105, got "..v.banked_total)
        check(v.pending_points==0 and not v.holding,"and the chunk is gone")
        d.run(60,"idle")
        check(d.view().banked_count==1,"banked once")
    end)
    case("manual_stop_in_settle_loses",function()
        local d=driver()
        d.run(1,"idle");d.run(60,"manual")
        repeat d.frame("idle") until not d.view().active
        d.run(10,"idle")
        d.h:lose("stopped")
        local v=d.view()
        check(v.lost_count==1 and v.banked_count==0 and v.stopped and v.pending_points==0,"a stop in the settle loses the chunk")
        check(d.frame("idle")==false,"a stopped ledger takes no more frames")
        d.run(30,"idle");d.run(60,"manual")
        v=d.view()
        check(v.banked_count==0 and v.started==1 and v.lost_count==1,"and nothing more banks or starts")
    end)
    case("manual_pop_waits_for_verdict",function()
        for _,landing in ipairs({1,2}) do
            local d=driver()
            d.run(1,"idle");d.run(60,"manual")
            d.run(20,"air",{verdict=2})
            local v=d.view()
            check(not v.active and v.pending_points==70 and v.holding and v.lost_count==0,
                "a verdict on an airborne frame is ignored, and the popped manual waits")
            d.run(3,"air",{verdict=1})
            check(d.view().banked_count==0,"a qualified verdict in the air is ignored too")
            d.run(5,"idle")
            check(d.view().banked_count==0 and d.view().pending_points==70,"grounded with no verdict: still waiting")
            v=d.run(1,"idle",{verdict=landing})
            if landing==1 then
                check(v.banked_count==1 and v.banked_total==105 and v.lost_count==0,"a qualified landing banks it")
            else
                check(v.banked_count==0 and v.lost_count==1 and v.pending_points==0 and not v.stopped,
                    "an unqualified landing loses it, and the ledger goes on")
            end
        end
    end)
    case("manual_held_back_while_verdict_due",function()
        local d=driver()
        d.run(1,"idle");d.run(60,"manual");d.run(10,"air")
        local v=d.run(36,"manual")
        check(v.started==1 and not v.active and v.pending_points==70,"0.6 s of a landing manual does not show before the verdict")
        v=d.run(1,"manual",{verdict=1})
        check(v.banked_count==1 and v.started==1,"the verdict banks the flight's chunk first")
        v=d.run(1,"manual")
        check(v.started==2 and v.active and v.kind_name=="Manual","it shows on the next frame")
        check(v.pending_points==manual_points(38*H,4),"with all its time: "..v.pending_points)
    end)
    case("nose_mirror",function()
        local d=driver()
        d.run(1,"idle")
        local v=d.run(23,"nose")
        check(v.started==0,"0.383 s: not yet")
        v=d.run(1,"nose")
        check(v.started==1 and v.kind_name=="Nose Manual" and v.rows[1].name=="Nose Manual","shows at 0.4 s")
        check(v.pending_points==math.floor(40*.4+12*1.6),"40 a second and 12 a metre: "..v.pending_points)
        v=d.run(36,"nose")
        check(v.pending_points==math.floor(40*1+12*4+1e-6),"1 s at 4 m/s is 88: "..v.pending_points)
        v=d.run(600,"nose")
        check(v.pending_points==750,"capped at 750")
    end)
    case("grind_shows_at_quarter_second",function()
        local d=driver()
        d.run(1,"idle")
        local v=d.run(14,"grind")
        check(v.started==0,"0.233 s on the pegs: not yet")
        v=d.run(1,"grind")
        check(v.started==1 and v.kind_name=="Double Peg Grind" and v.pending_points==80,
            "shows at 0.25 s as a grind with 50 + 10 + 20 = 80: "..v.pending_points)
        v=d.run(45,"grind")
        check(v.pending_points==170,"1 s at 4 m/s is 170: "..v.pending_points)
    end)
    case("stall_named_by_mean_speed",function()
        local d=driver()
        d.run(1,"idle")
        local v=d.run(15,"grind",{rspeed=.2})
        check(v.started==1 and v.kind_name=="Double Peg Stall" and v.rows[1].name=="Double Peg Stall","a slow grind is a stall")
        check(v.pending_points==65,"50 + 60*0.25 = 65: "..v.pending_points)
        v=d.run(75,"grind",{rspeed=.2})
        check(v.pending_points==140,"1.5 s of stall is the cap, 140: "..v.pending_points)
        v=d.run(90,"grind",{rspeed=.2})
        check(v.pending_points==140,"and stays there")
        -- The mean decides, not the speed at the moment it shows: fast then slow is still a grind.
        local e=driver()
        e.run(1,"idle");e.run(12,"grind",{rspeed=4})
        v=e.run(3,"grind",{rspeed=0})
        check(v.started==1 and v.kind_name=="Double Peg Grind","a grind slowed to 0 as it shows is a grind by its mean speed")
        local f=driver()
        f.run(1,"idle");f.run(12,"grind",{rspeed=0})
        v=f.run(3,"grind",{rspeed=1})
        check(v.started==1 and v.kind_name=="Double Peg Stall","a stall that speeds up as it shows is a stall by its mean speed")
    end)
    case("grind_slowing_keeps_name",function()
        local d=driver()
        d.run(1,"idle");d.run(30,"grind")
        check(d.view().kind_name=="Double Peg Grind","a grind")
        local v=d.run(510,"grind",{rspeed=0})
        check(v.kind_name=="Double Peg Grind","slowed to a stop it keeps its name")
        local at9=v.pending_points
        v=d.run(180,"grind",{rspeed=0})
        check(v.pending_points==at9 and at9==math.floor(50+40*8+20*2+1e-6),"growth stops after 8 s: "..at9)
        check(not v.holding,"and the line's timer is no longer held")
    end)
    case("grind_end_reasons",function()
        local function shown()
            local d=driver();d.run(1,"idle");d.run(30,"grind");return d
        end
        local function waits_for_landing(d,why)
            check(not d.view().active and d.view().pending_points>0 and d.view().holding,why..": ended into the chunk")
            d.run(30,"idle")
            check(d.view().banked_count==0,why..": the chunk waits for a landing, not the settle")
        end
        local d=shown();d.frame("hop")
        waits_for_landing(d,"a peg hop ends it on that frame")
        d=shown();d.frame("idle")
        waits_for_landing(d,"a grounded frame ends it")
        d=shown()
        local v=d.run(5,"air")
        check(v.active,"touch lost for 5 frames continues it")
        v=d.run(10,"grind")
        check(v.active and v.started==1,"the same grind")
        d.run(7,"air")
        waits_for_landing(d,"touch lost over 0.1 s ends it")
    end)
    case("grind_then_wheels_verdict",function()
        local d=driver()
        d.run(1,"idle");d.run(60,"grind")
        check(d.view().pending_points==170,"170 on the rail")
        d.run(5,"idle")
        local v=d.run(1,"idle",{verdict=1})
        check(v.banked_count==1 and v.banked_points==170 and v.banked_total==255,"banks x1.5 = 255: "..v.banked_total)
    end)
    case("chunk_multiplier",function()
        local d=driver()
        d.run(1,"idle");d.run(60,"manual");d.run(10,"air");d.run(60,"grind");d.frame("hop");d.run(10,"air")
        local v=d.run(1,"idle",{verdict=1})
        check(v.banked_points==70+170 and v.banked_total==480,"a manual and a grind bank x2: "..v.banked_total)
        local e=driver()
        e.run(1,"idle");e.run(60,"manual");e.run(7,"idle");e.run(60,"nose");e.run(7,"idle");e.run(10,"air")
        e.run(60,"grind");e.frame("hop");e.run(5,"air");e.run(60,"grind",{rspeed=.1});e.frame("hop");e.run(5,"air")
        check(e.view().started==4 and e.view().banked_count==0,"four kinds shown, one chunk")
        v=e.run(1,"idle",{verdict=1})
        check(v.banked_count==1 and v.banked_total==math.floor(v.banked_points*3),"all four kinds bank x3: "..v.banked_total)
        local names={}
        for i,row in ipairs(v.rows) do names[i]=row.name end
        check(table.concat(names,",")=="Manual,Nose Manual,Double Peg Grind,Double Peg Stall","each named once, oldest first")
        local f=driver()
        f.run(1,"idle");f.run(60,"manual");f.run(7,"idle");f.run(60,"manual")
        v=f.run(60,"idle")
        check(v.banked_count==1 and v.banked_points==140 and v.banked_total==210,"two manuals bank x1.5 together: "..v.banked_total)
    end)
    case("crash_loses_everything",function()
        local d=driver()
        d.run(1,"idle");d.run(60,"manual");d.run(7,"idle");d.run(40,"manual")
        check(d.view().active and d.view().pending_points>70,"a shown manual and a chunk")
        d.frame("manual",{crash=true})
        local v=d.view()
        check(v.lost_count==1 and v.pending_points==0 and not v.active and not v.stopped,"the crash loses both, once")
        d.run(60,"idle",{verdict=1})
        check(d.view().banked_count==0,"nothing banks later")
        d.run(1,"manual",{crash=true});d.run(30,"idle",{crash=true})
        check(d.view().lost_count==1,"a crash with nothing shown loses nothing")
    end)
    case("half_rate_dt",function()
        local full,half=driver(),driver()
        full.run(1,"idle");full.run(120,"manual")
        half.step=2*H;half.run(1,"idle");half.run(60,"manual")
        local a,b=full.view().pending_points,half.view().pending_points
        check(math.abs(a-b)<=math.ceil(70*2*H),"every other step gives the same points at the same game time: "..a.." "..b)
        local d=driver()
        d.run(1,"idle");d.run(40,"manual")
        local before=d.view().pending_points
        d.n+=60;d.frame("manual")
        local after=d.view().pending_points
        check(after-before<=math.ceil(70*4*H),"a one-second hitch counts at most four steps: "..before.." "..after)
    end)
    case("bad_inputs_refused",function()
        local d=driver()
        d.run(1,"idle");d.run(40,"manual")
        local v=d.view()
        local bad={{time=0/0},{time=math.huge},{gspeed=0/0},{rspeed=math.huge},{verdict=0/0},{time=1},{gspeed="4"}}
        for i,extra in ipairs(bad) do
            local ok,answer=pcall(d.frame,"manual",extra)
            check(ok and answer==false,"bad input "..i.." is refused without a raise")
        end
        local ok=pcall(function() d.h:step(d.time+H,0,true,false,true,4,true,false,false,0,false,false,0) end)
        check(ok,"a zero step does not raise")
        local w=d.view()
        check(w.pending_points==v.pending_points and w.started==v.started,"and gives no credit")
        d.run(1,"manual")
        check(d.view().pending_points>=v.pending_points,"good frames go on")
    end)
    case("counters_monotonic_and_view_frozen",function()
        local d=driver()
        local seed=12345
        local function rand(k) seed=(seed*1103515245+12345)%2147483648;return seed%k end
        local order={"idle","manual","lift","nose","air","grind","hop"}
        local last={started=0,banked_count=0,banked_total=0,banked_points=0,lost_count=0}
        local run,kind=0,"idle"
        for _=1,2000 do
            if run==0 then kind=order[rand(#order)+1];run=1+rand(70) end
            run-=1
            d.frame(kind,{verdict=rand(20)==0 and 1+rand(2) or 0,crash=rand(500)==0})
            local v=d.view()
            check(table.isfrozen(v) and table.isfrozen(v.rows) and #v.rows<=4,"a frozen view with at most four rows")
            for name,value in last do
                check(v[name]>=value and v[name]%1==0 and v[name]<=999999999,"counter "..name.." never falls")
                last[name]=v[name]
            end
            for _,row in ipairs(v.rows) do check(table.isfrozen(row) and type(row.name)=="string","frozen rows") end
        end
        check(last.started>4 and last.banked_count>0,"the script showed and banked: "..last.started.." "..last.banked_count)
        local e=driver()
        e.run(1,"idle")
        for _=1,3 do e.run(40,"manual");e.run(7,"idle");e.run(40,"nose");e.run(7,"idle") end
        local names={}
        for i,row in ipairs(e.view().rows) do names[i]=row.name end
        check(e.view().started==6 and table.concat(names,",")=="Manual,Nose Manual,Manual,Nose Manual",
            "six shown, the newest four kept, oldest first: "..table.concat(names,","))
    end)
    case("no_alloc_step",function()
        local h=Held.new()
        local t=1
        local function go(k,grounded,front,rear,manual,touch)
            for _=1,k do
                t+=H
                h:step(t,H,grounded,front,rear,4,manual,false,touch,4,false,false,0)
            end
        end
        go(200,true,true,true,false,false)
        local before=gcinfo()
        for _=1,10000/500 do
            go(200,true,true,true,false,false);go(150,true,false,true,true,false);go(150,false,false,false,false,true)
        end
        local grown=gcinfo()-before
        check(grown<=1,"10000 steps grow the heap by at most 1 KB: "..grown)
    end)
    case("bank_floors_score",function()
        -- 35 points at x1.5 is 52.5: the bank is floored, not rounded up.
        local d=driver()
        d.run(1,"idle")
        local v=d.run(30,"manual")
        check(v.started==1 and v.pending_points==35,"a manual of 35: "..v.pending_points)
        v=d.run(30,"idle")
        check(v.banked_count==1 and v.banked_points==35 and v.banked_total==52,"it banks floor(52.5) = 52: "..v.banked_total)
    end)
    case("grind_straight_into_manual",function()
        -- The pegs leave the rail onto the back wheel alone: the grind's chunk still waits for the landing's
        -- verdict, so the manual is held back from showing and the wheels on the ground do not settle it.
        local d=driver()
        d.run(1,"idle")
        local v=d.run(20,"grind")
        check(v.started==1 and v.kind_name=="Double Peg Grind","a grind shows")
        local grind=v.pending_points
        v=d.run(60,"manual")
        check(v.started==1 and v.banked_count==0 and v.lost_count==0 and v.pending_points==grind and v.holding,
            "a second of manual on the ground neither shows nor settles the grind's chunk: "..v.started.." "..v.banked_count)
        d.frame("manual",{verdict=1})
        v=d.view()
        check(v.banked_count==1 and v.banked_total==math.floor(grind*1.5) and v.started==1,"the verdict banks the grind alone")
        v=d.run(1,"manual")
        check(v.started==2 and v.kind_name=="Manual" and v.pending_points==manual_points(62/60,4),
            "the manual shows on the next frame with all its time: "..v.pending_points)
    end)
    case("settle_starts_again_after_an_unshown_segment",function()
        -- A manual on the wheels settles 12 frames; a short lift that never shows starts that count again.
        local d=driver()
        d.run(1,"idle");d.run(30,"manual")
        local v=d.run(11,"idle")
        check(v.banked_count==0 and v.pending_points==35,"the manual's chunk is settling")
        d.run(10,"manual")
        v=d.run(14,"idle")
        check(v.banked_count==0 and v.started==1,"14 frames after the short lift: not yet, the count started again")
        v=d.run(5,"idle")
        check(v.banked_count==1 and v.banked_points==35 and v.started==1,"it banks 12 frames after the short lift ended")
    end)
    case("short_air_gap_in_a_shown_manual",function()
        -- Two airborne frames (a bump) inside a shown manual joining a chunk on the wheels do not make the chunk
        -- wait for a landing: it still banks by settling.
        local d=driver()
        d.run(1,"idle");d.run(30,"manual")
        d.run(11,"idle")
        local v=d.run(30,"manual")
        check(v.started==2 and v.banked_count==0,"a second manual joins the chunk")
        d.run(2,"air",{manual=true});d.run(10,"manual")
        v=d.run(30,"idle")
        check(v.banked_count==1 and v.lost_count==0,"the chunk settles and banks with no verdict: "..v.banked_count)
        check(v.banked_points==35+manual_points(40/60,4) and v.banked_total==math.floor(v.banked_points*1.5),
            "both manuals, the air frames uncredited: "..v.banked_points)
    end)
    case("loss_of_an_unshown_segment",function()
        -- A crash or a stop during a segment that has not shown loses nothing shown, so it counts no loss.
        local d=driver()
        d.run(1,"idle");d.run(10,"manual")
        local v=d.run(1,"manual",{crash=true})
        check(v.lost_count==0 and not v.stopped and v.pending_points==0,"a crash in an unshown manual: no loss counted")
        v=d.run(40,"manual")
        check(v.started==1,"the ledger goes on after it, and a fresh manual shows")
        local e=driver()
        e.run(1,"idle");e.run(10,"grind")
        e.h:lose("stopped")
        v=e.view()
        check(v.lost_count==0 and v.stopped and v.started==0,"a stop in an unshown grind: no loss, the ledger ends")
    end)
    case("touch_on_a_grounded_frame",function()
        -- Ride's wheel test (.10 m) can call a frame grounded while the pegs still read touch (grind_runtime.lua
        -- tests its own .004 m): that frame is not a grind.
        local d=driver()
        d.run(1,"idle")
        nothing(d.run(40,"idle",{touch=true}),"touch with a wheel on the ground is no grind")
    end)
    case("last_outcome_orders_bank_and_loss",function()
        local d=driver()
        d.run(1,"idle")
        check(d.view().last_outcome=="none","nothing yet")
        d.run(30,"manual");d.run(30,"idle")
        check(d.view().last_outcome=="banked","a bank")
        d.run(30,"manual");d.run(1,"manual",{crash=true})
        check(d.view().last_outcome=="lost" and d.view().lost_count==1,"a shown loss")
        d.run(30,"manual");d.run(30,"idle")
        check(d.view().last_outcome=="banked","a bank after it")
        d.run(10,"manual");d.run(1,"manual",{crash=true})
        check(d.view().last_outcome=="banked","a loss with nothing shown leaves it")
    end)
    case("source_loads_nothing_and_names_no_sdk_handle",function()
        -- The module's own text (Test/held_score_source_fixture.lua returns it, rebuilt from plugin/held_score.lua):
        -- it requires nothing, never says reskate, and reaches no table but the standard library's and its own.
        local src=require("./held_score_source_fixture")
        check(type(src)=="string" and #src>1000 and string.find(src,"function Held.new()",1,true)~=nil,"the source text")
        local lower=string.lower(src)
        for _,word in ipairs({"require","reskate","hud","getfenv","setfenv","_g","newproxy","loadstring"}) do
            check(string.find(lower,"%f[%w_]"..word.."%f[^%w_]")==nil,"the source never names "..word)
        end
        -- Without comments and strings, every name that has a field read from it (name. or name:) and is not itself
        -- a field is one of these.
        local code=string.gsub(string.gsub(src,"%-%-[^\n]*",""),"\"[^\"\n]*\"","\"\"")
        local allowed={math=true,bit32=true,table=true,Held=true,object=true}
        local seen=0
        for at,name,after in string.gmatch(code,"()%f[%w_]([%a_][%w_]*)()") do
            local before,next_char=string.sub(code,at-1,at-1),string.sub(code,after,after)
            local field=(next_char=="." and string.sub(code,after+1,after+1)~=".") or next_char==":"
            if field and before~="." and before~=":" then
                seen+=1
                check(allowed[name],"a field is read only from the standard library or the module's own tables: "..name)
            end
        end
        check(seen>20,"the scan saw the module's field reads: "..seen)
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
