-- Bike mode's Y (plugin/y_button.lua): when Y is kept from the game, and what one press asks of the Entry.
-- The first cases build the game and the Entry: every reskate call, the Entry's answers and the rider's state are set
-- by the case. The last ones put the real Entry, facade, Core, Equipment and Source behind it (remount_chain_fixture),
-- with a game whose own Y moves the rider between the board and on foot.
-- Nothing here is the plugin Host, the SDK's mask, a native pulse or the game.
local Y=require("./y_button")
local Chain=require("./remount_chain_fixture")
local T={}
local KEY="bmx_settings_v1"
local Y_BIT,A_BIT=0x8000,0x1000
local function has(mask,bit) return bit32.band(mask,bit)~=0 end
-- The Lua frame that called game_buttons: the first line of the traceback outside this file.
local function caller()
    for _,line in string.split(debug.traceback(),"\n") do
        if line~="" and not string.find(line,"y_button_tests.lua",1,true) and not string.find(line,"[C]",1,true) then return line end
    end
    return ""
end
local function from_button() return string.find(caller(),"/y_button.lua:",1,true)~=nil end
local LEAK="The game got the Y, as it can on some controllers. Press Y again."
-- The button's own lines while a press is carried out (by the state the ride starts from), and when one runs out.
local STEPPING="Stepping off the board for the bike: stand still and don't press Y."
local READY="Getting the bike ready: stand still."
local BOARD_OUT="Getting your board out for the bike: stand still and don't press Y."
local NO_BIKE="The bike didn't come. Stand still, then press Y again."
local SECOND_Y="The game took a second Y. Stand still, then press Y again."
-- A guard press's Y held 1 s or more, on foot and on the board, and one dropped at 6 s held or told to let go.
local LET_GO_FOOT="Let go of Y to get on the bike."
local LET_GO_BOARD="Let go of Y to step off the board for the bike."
local HELD_LONG="Y was held too long. Let go of Y, then press Y again."
local IDLE={"idle","skateboard","preflight_refused","blocked","spent"}
local BUSY={"preparing","surveying","awaiting_mount","mounting","riding","stepping_off","returning","fallen","stopped",
    "cancelled","unloaded"}
local function copy(v)
    if type(v)~="table" then return v end
    local out={};for k,c in pairs(v) do out[k]=copy(c) end;return out
end
local function on_record() return {[KEY]={schema=1,bike_mode=true}} end

-- A constructed game and Entry around one y_button. start=false means no Mount can start; key=false gives no key;
-- no_hold leaves the Entry without set_input_hold. w.hold is the Entry's hold_state.
local function world(options)
    options=options or {}
    local w={now=1000,focused=true,gameplay=true,interface_open=false,game_menu=false,pad=Chain.neutral_pad(),
        state=options.state or 100,airborne=false,ragdoll=false,records=options.records or {},
        phase=options.phase or "skateboard",recovery_pending=false,return_requested=false,hold=nil,
        mask=0,calls=0,held_changes=0,a_held_changes=0,game_a=0,status_reads=0,masks={},
        events={},lines={},mounts=0,returns=0,sets=0,controls={}}
    if options.start==nil then w.start=100 elseif options.start then w.start=options.start end
    local R={time={},input={},menu={},skater={},storage={}}
    function R.log(line) w.lines[#w.lines+1]=line end
    function R.time.now() return w.now end
    function R.input.focus() return {focused=w.focused,gameplay=w.gameplay,interface_open=w.interface_open} end
    function R.menu.game() return {open=w.game_menu} end
    -- As the SDK's gamepad (plugin_game_runtime.cpp): nothing while the game is not the foreground window, the same
    -- test input_focus's focused makes. A menu, a ReSkate surface or the game out of play still read the pad.
    function R.input.gamepad() return w.focused and w.pad and copy(w.pad) or nil end
    -- The module calls game_buttons in a pcall, so a broken rule is kept in w.bad as well, and each tick fails on it.
    local function must(ok,why) if not ok then w.bad=w.bad or why;error(why,0) end end
    function R.input.game_buttons(hidden,held,pause)
        w.calls+=1
        must(from_button(),"only y_button.lua calls game_buttons: "..caller())
        if w.refuse then error("constructed game_buttons refusal",0) end
        must(held==0 and pause==false,"buttons are hidden from the game, never held for it, and pause is left alone")
        must(bit32.band(hidden,bit32.bnot(Y_BIT+A_BIT))==0,"only Y and A are ever hidden: "..hidden)
        must(hidden~=w.mask,"the mask is sent only when its value changes: "..hidden)
        -- Hiding a held button hands the game a release, and giving it back a press: each bit is counted when it
        -- changes with its own button down.
        if w.pad and w.pad.buttons.y and has(hidden,Y_BIT)~=has(w.mask,Y_BIT) then w.held_changes+=1 end
        if w.pad and w.pad.buttons.a and has(hidden,A_BIT)~=has(w.mask,A_BIT) then w.a_held_changes+=1 end
        w.mask=hidden;w.events[#w.events+1]="mask "..hidden;w.masks[#w.masks+1]=hidden
        return true
    end
    -- speed, pos (a vector) and changes are nil unless a case sets them, so only the kerb cases read a held board.
    function R.skater.telemetry()
        return {skater=true,airborne=w.airborne,teleport_pending=w.teleport_pending==true,speed=w.speed,position=w.pos,
            watch={valid=true,state=w.state,ragdoll_known=true,ragdoll=w.ragdoll,wipeouts=0,changes=w.changes}}
    end
    function R.skater.get() return {airborne=w.airborne} end
    function R.storage.get(k)
        if options.read_failure then error("storage unavailable") end
        return copy(w.records[k])
    end
    function R.storage.set(k,v)
        w.sets+=1
        if w.storage_refuse then error("constructed storage refusal",0) end
        w.records[k]=copy(v)
    end
    local bike={}
    function bike:status()
        w.status_reads+=1
        return {phase=w.phase,recovery_pending=w.recovery_pending,return_requested=w.return_requested,hold_state=w.hold}
    end
    function bike:next_start_state() return w.start end
    function bike:mount()
        w.mounts+=1;w.events[#w.events+1]="mount mask "..w.mask
        if w.on_mount then w.on_mount() end
        return true
    end
    function bike:return_to_skateboard() w.returns+=1;w.events[#w.events+1]="return";return true end
    function bike:set_controls(kind) w.controls[#w.controls+1]=kind;return true end
    if not options.no_hold then
        function bike:set_input_hold(fn) w.hold_fn=fn;return true end
    end
    w.R,w.bike=R,bike
    local key=KEY
    if options.key==false then key=nil end
    w.ride_settings={}
    w.y=Y.new(R,bike,key,options.default_on,w.ride_settings)
    function w.tick(n) for _=1,n or 1 do w.now+=16;w.y:step();assert(w.bad==nil,w.bad) end end
    -- The bind fires on the press, with the pad already showing Y down; it is held for ms, then let go.
    function w.press(ms)
        w.pad.buttons.y=true
        local out=w.y:press()
        w.tick(math.ceil((ms or 100)/16))
        w.pad.buttons.y=false
        return out
    end
    -- What the Entry's hold answers now.
    function w.holding() return w.hold_fn~=nil and w.hold_fn()==true end
    -- A goes down. The game polls the pad before the plugin's tick is told, so it has the A unless A's bit is
    -- already hidden: game_a counts the A presses the game saw (on the board, its push).
    function w.a_down()
        w.pad.buttons.a=true
        if not has(w.mask,A_BIT) then w.game_a+=1 end
    end
    -- The Mount chord: LB, then A lead ms later (0: on the same sample), both held hold ms, then let go. The bind fires
    -- on the sample A is down, and main.lua drops a Y press, then asks the Entry for the Mount, before the tick.
    function w.chord(lead,hold)
        w.pad.buttons.lb=true
        w.tick(math.floor((lead or 240)/16))
        w.a_down()
        w.y:drop_press();w.bike:mount()
        w.tick(math.ceil((hold or 240)/16))
        w.pad.buttons.lb=false;w.pad.buttons.a=false
    end
    return w
end
-- Bike mode on, as a kept setting turns it on at load, with one tick so the mask follows.
local function on(options)
    options=options or {}
    options.records=options.records or on_record()
    local w=world(options)
    w.tick()
    return w
end

-- The real chain behind the button, stepped as main.lua's tick does: the Entry, then the button. A button hidden while
-- a lease, capture or pulse is live, a lease, capture or pulse asked for under the mask, or the mask on while Core has
-- the game's input, fails the case: in the SDK a change of the mask revokes all three, and a hidden button refuses them.
-- bike_mode=false: no kept setting, so only the Mount chord's A can be hidden.
local function chain(check,options)
    options=options or {}
    local lines={}
    -- options.survey: main.lua's survey (mount_surface.lua) in place of the chain's default one.
    local w=Chain.new({entry={settings_key=KEY},storage=options.bike_mode==false and {} or on_record(),
        observed_onfoot=options.onfoot==true,survey=options.survey,log=function(line) lines[#lines+1]=line end})
    w.lines=lines
    w.stock=options.stock or 504
    w.mask,w.mask_calls,w.mounts,w.phases,w.masks,w.pushes=0,0,0,{},{},0
    local R=w.R
    -- The fixture's pad stays readable while the game is out of front; the SDK's gamepad returns nothing then
    -- (plugin_game_runtime.cpp), for the Entry and the button alike.
    local gamepad=R.input.gamepad
    R.input.gamepad=function(...) if not w.focused then return nil end;return gamepad(...) end
    -- These fakes are called inside the mod's pcalls, so a broken rule is kept in w.bad too, and each tick fails on it.
    local function must(ok,why) if not ok then w.bad=w.bad or why end;check(ok,why) end
    function R.input.game_buttons(hidden,held,pause)
        w.mask_calls+=1
        must(from_button(),"only y_button.lua calls game_buttons: "..caller())
        must(held==0 and pause==false,"buttons are only hidden from the game")
        must(bit32.band(hidden,bit32.bnot(Y_BIT+A_BIT))==0,"only Y and A are hidden: "..hidden)
        must(hidden~=w.mask,"the mask is sent only when its value changes")
        must(w.handle==nil and w.capture==nil and w.pulse==nil,"the mask changes with no lease, capture or pulse live")
        if has(hidden,Y_BIT)~=has(w.mask,Y_BIT) then must(not w.pad.buttons.y,"Y's bit changes only with Y up") end
        if has(hidden,A_BIT)~=has(w.mask,A_BIT) then must(not w.pad.buttons.a,"A's bit changes only with A up") end
        w.mask=hidden;w.log("mask "..hidden);w.masks[#w.masks+1]=hidden
        return true
    end
    local lease,capture=R.input.lease,R.input.lease_capture
    R.input.lease=function(...) must(w.mask==0,"no lease is asked for with a button hidden");return lease(...) end
    R.input.lease_capture=function(...) must(w.mask==0,"no capture is asked for with a button hidden");return capture(...) end
    w.on_pulse=function() must(w.mask==0,"the Entry's own Y goes out with nothing hidden") end
    -- The Mount chord as the game and main.lua have it: LB, A lead ms later (0: the same sample), both held hold ms. The
    -- game polls first, so an A whose bit is not hidden is the game's: on the board its push (pushes).
    function w.chord(lead,hold)
        w.pad.buttons.lb=true
        w.tick(math.floor((lead or 240)/16))
        w.chord_at=w.now
        if w.foot_jump_model and w.stock==504 and not has(w.mask,A_BIT) then w.jump_at=w.now end
        w.pad.buttons.a=true
        if not has(w.mask,A_BIT) and w.stock==100 then w.pushes+=1 end
        w.y:drop_press()
        local ok=w.entry:mount()
        w.tick(math.ceil((hold or 240)/16))
        w.pad.buttons.lb=false;w.pad.buttons.a=false
        return ok
    end
    -- An A alone, held ms: the game's push on the board unless A's bit is hidden.
    function w.tap_a(ms)
        w.pad.buttons.a=true
        if not has(w.mask,A_BIT) and w.stock==100 then w.pushes+=1 end
        w.tick(math.ceil((ms or 100)/16))
        w.pad.buttons.a=false
    end
    function w.said(text)
        local n=0
        for _,line in w.lines do if string.find(line,text,1,true) then n+=1 end end
        return n
    end
    -- The Entry as main.lua hands it over, counting each Mount.
    local entry=w.entry
    local bike={}
    for _,name in {"status","next_start_state","set_controls","return_to_skateboard","set_input_hold"} do
        bike[name]=function(_,...) return entry[name](entry,...) end
    end
    function bike:mount() w.mounts+=1;return entry:mount() end
    w.y=Y.new(R,bike,KEY)
    -- The game's own Y, about 80 ms after a press it saw: on foot it brings out the board, on the board it steps off.
    w.on_tick=function()
        -- The game's on-foot jump reaches Core through vertical speed even when its airborne flags stay false. In t693
        -- and t705 (2026-11-26) the rows, timed from the Mount's first line (the press itself is not logged), read
        -- level for 0.13 to 0.18 s, rose to about +3.4 to +3.6 m/s by 0.25 s, fell at about 9.4 m/s/s to -4.2 m/s, and
        -- read -0.5, then -0.03, then level from about 1.13 to 1.25 s.
        if w.foot_jump_model then
            local age=w.jump_at and w.now-w.jump_at or 100000
            w.vertical=age<120 and 0 or age<200 and 3.6*(age-120)/80 or age<1000 and 3.6-9.3*(age-200)/1000
                or age<1066 and -.5 or age<1133 and -.03 or 0
        end
        if w.game_y_at and w.now>=w.game_y_at then
            w.game_y_at=nil;w.stock=w.stock==100 and 504 or 100;w.log("the game's Y: stock now "..w.stock)
        end
    end
    w.after_entry=function()
        -- Before the button moves the mask: with Y hidden, Core has been handed nothing of the game's input.
        local core=w.manager and w.manager:status()
        if w.mask~=0 then
            check(core==nil or core.phase=="idle" or core.phase=="done","Core has the game's input only with Y back with the game")
        end
        local p=w.entry:status().phase
        if p~=w.phases[#w.phases] then w.phases[#w.phases+1]=p end
        w.y:step()
        check(w.bad==nil,tostring(w.bad))
        -- The HUD's help line as main.lua reads it after the button's step, each tick, once a case asks for it.
        if w.hud_log then
            w.hud_log[#w.hud_log+1]={line=w.hud(),pending=w.y:status().pending,phase=w.entry:status().phase,now=w.now}
        end
    end
    -- main.lua's help line: the button's own line first, then Entry's.
    function w.hud() return w.y:notice() or w.entry:help_line() end
    -- A press of Y. The game sees it unless it is hidden, or a riding capture hands the game a neutral pad. leaky: a
    -- PlayStation pad the mask does not cover.
    function w.press_y(ms)
        w.pad.buttons.y=true
        local capturing=w.capture~=nil and w.capture.phase=="capturing"
        if (w.mask==0 or w.leaky) and not capturing then w.game_y_at=w.now+80 end
        local out=w.y:press()
        w.tick(math.ceil((ms or 100)/16))
        w.pad.buttons.y=false
        return out
    end
    function w.until_true(test,limit)
        for _=1,limit or 4000 do
            w.tick()
            if test() then return true end
        end
        return false
    end
    function w.phase() return w.entry:status().phase end
    function w.saw(phase) for _,p in w.phases do if p==phase then return true end end;return false end
    -- The first ride, then a Return by Y, back on the board where the next ride starts with Y hidden.
    function w.first_ride_and_back()
        w.tick(3);w.press_y(100)
        check(w.until_true(function() return w.phase()=="riding" end),"rode")
        w.ride_ms(500);w.press_y(100)
        check(w.until_true(function() return w.phase()=="skateboard" end),"back on the board")
        w.tick(3)
        check(w.mask==Y_BIT and w.stock==100,"Y hidden on the board")
        w.phases={}
    end
    -- With bike mode off: the first ride by the chord on foot, then a Return, back on the board where the next ride
    -- starts, with nothing hidden.
    function w.chord_ride_and_back()
        w.tick(3)
        check(w.chord(240,240),"LB + A on foot")
        check(w.until_true(function() return w.phase()=="riding" end),"rode")
        w.ride_ms(500)
        check(w.entry:return_to_skateboard(),"Return")
        check(w.until_true(function() return w.phase()=="skateboard" end),"back on the board")
        w.tick(3)
        check(w.mask==0 and #w.masks==2 and w.masks[1]==A_BIT and w.masks[2]==0
            and w.mask_calls==2 and w.stock==100 and w.entry:next_start_state()==100,
            "on the board after the first on-foot chord's A was kept and given back")
        w.masks={};w.mask_calls=0;table.clear(w.lines)
        w.phases={}
    end
    return w
end

function T.run()
    local cases,n=0,0
    local function check(v,why) n+=1;assert(v,why) end
    local function case(body) cases+=1;body() end
    local function same(list,want)
        if #list~=#want then return false end
        for i=1,#want do if list[i]~=want[i] then return false end end
        return true
    end
    local function lines_with(w,text)
        local count=0
        for _,line in w.lines do if string.find(line,text,1,true) then count+=1 end end
        return count
    end
    -- Whether a HUD line asks for Y. The button's own lines say not to press it, which is not asking.
    local function asks_for_y(line)
        return type(line)=="string" and string.find((string.gsub(line,"don't press Y","")),"ress Y",1,true)~=nil
    end
    -- The HUD a chain case recorded from a Y press on (w.hud_log), up to the first tick riding: while the press was
    -- carried out it was the button's own line want, and from the press to the ride no line was empty or asked for Y.
    -- Answers for how many ticks the press was carried out.
    local function hud_until_ride(w,want,why)
        local waited,bad,rode=0,nil,false
        for _,row in w.hud_log do
            if row.phase=="riding" then rode=true;break end
            if row.pending then
                waited+=1
                if row.line~=want then bad=bad or "not the press's own line: "..tostring(row.line) end
            end
            if type(row.line)~="string" or row.line=="" then bad=bad or "an empty line in "..row.phase end
            if asks_for_y(row.line) then bad=bad or "a line asking for Y in "..row.phase..": "..row.line end
        end
        check(rode and bad==nil,why..": "..tostring(bad or "never rode"))
        return waited
    end
    -- The rows of w.hud_log after the press stopped being carried out: the first is the tick it ended.
    local function after_press(w)
        local out,seen={},false
        for _,row in w.hud_log do
            if row.pending then seen=true elseif seen then out[#out+1]=row end
        end
        return out
    end
    case(function() -- The dedicated package opts in only when a successful read finds no saved preference.
        local w=world({default_on=true})
        check(w.y:enabled() and w.sets==0 and same(w.controls,{"y"}),"Y on without a write")
        check(w.y:set_enabled(false) and w.records[KEY].bike_mode==false,"save an explicit off")
        local next_launch=world({default_on=true,records=copy(w.records)})
        next_launch.tick()
        check(not next_launch.y:enabled() and next_launch.mask==0 and not next_launch.y:hint(),"saved off wins")
        check(not world({default_on=true,read_failure=true}).y:enabled(),"failed read leaves Y with the game")
        check(not world({default_on=true,records={[KEY]={schema=2,bike_mode=true}}}).y:enabled(),"unknown record is off")
    end)
    case(function() -- Balance survives a bike-mode change and a restart with Y off.
        local w=world({default_on=true,records=on_record()})
        check(w.ride_settings.manual_unassisted==false and w.y:enabled(),"old bike-mode records default to assisted")
        check(not w.y:set_manual_assisted(true) and w.sets==0,"unchanged assistance writes nothing")
        check(w.y:set_manual_assisted(false) and w.ride_settings.manual_unassisted and w.sets==1,"balance off")
        check(w.records[KEY].manual_unassisted and w.records[KEY].bike_mode and same(w.controls,{"y"}),
            "changing balance leaves the mount control alone")
        check(w.y:set_enabled(false) and w.records[KEY].bike_mode==false and w.records[KEY].manual_unassisted,
            "turning Y off leaves unassisted manuals available")
        local next_launch=world({default_on=true,records=copy(w.records)})
        check(not next_launch.y:enabled() and next_launch.ride_settings.manual_unassisted,"both choices survive restart")
        check(next_launch.y:set_manual_assisted(true) and next_launch.records[KEY].manual_unassisted==nil
            and next_launch.records[KEY].bike_mode==false,"return to assistance preserves explicit Y off")
        local old=world()
        check(old.y:set_manual_assisted(false) and old.records[KEY].bike_mode==false,"manual setting alone can be kept")
        check(old.y:set_manual_assisted(true) and old.records[KEY]==nil,"the inactive package clears a return to defaults")
    end)
    case(function() -- Each choice in the one settings key survives changes to the other two.
        local w=world({default_on=true,records=on_record()})
        check(w.ride_settings.chase_camera==false and not w.y:set_chase_camera(false) and w.sets==0,
            "older records keep the game's camera without a write")
        check(w.y:set_chase_camera(true) and w.ride_settings.chase_camera and w.records[KEY].chase_camera
            and w.records[KEY].bike_mode and w.records[KEY].manual_unassisted==nil and same(w.controls,{"y"}),
            "switching cameras leaves controls and assistance alone")
        check(w.y:set_manual_assisted(false) and w.y:set_enabled(false) and w.records[KEY].chase_camera,
            "switching balance and Y keeps the follow camera")
        local g=world({default_on=true,records=copy(w.records)})
        check(g.ride_settings.chase_camera and g.ride_settings.manual_unassisted and not g.y:enabled() and g.sets==0,
            "all three choices survive a restart")
        check(g.y:set_chase_camera(false) and g.records[KEY].chase_camera==nil
            and g.records[KEY].manual_unassisted and g.records[KEY].bike_mode==false,
            "return to the game's camera keeps unassisted manuals and explicit Y off")
        local old=world()
        check(old.y:set_chase_camera(true) and old.records[KEY].bike_mode==false and old.records[KEY].chase_camera,
            "the follow camera can be the only saved option")
        check(old.y:set_chase_camera(false) and old.records[KEY]==nil,"return to all defaults clears the key")
    end)
    case(function() -- A camera preference never accepts truthy junk or writes after unload.
        local w=world({records={[KEY]={schema=1,bike_mode=true,manual_unassisted=true,chase_camera=1}}})
        check(not w.y:enabled() and w.ride_settings.manual_unassisted==false and w.ride_settings.chase_camera==false,
            "reject a malformed camera setting as a unit")
        check(not w.y:set_chase_camera("on") and w.sets==0,"ignore a non-boolean change")
        local g=world({read_failure=true})
        check(g.ride_settings.chase_camera==false,"a failed read keeps the game's camera")
        g.storage_refuse=true
        check(g.y:set_chase_camera(true) and g.ride_settings.chase_camera and not g.records[KEY] and g.sets==1,
            "a refused write still changes the camera for this launch")
        g.y:unload()
        check(not g.y:set_chase_camera(false) and g.ride_settings.chase_camera and g.sets==1,"unload closes the setting")
    end)
    case(function() -- A failed or malformed preference cannot silently disable balance.
        for _,record in {{schema=1,bike_mode=true,manual_unassisted=1},
            {schema=1,bike_mode=true,manual_unassisted=true,extra=true},{schema=2,bike_mode=true,manual_unassisted=true}} do
            local w=world({records={[KEY]=record}})
            check(not w.y:enabled() and w.ride_settings.manual_unassisted==false,"reject malformed settings as a unit")
        end
        local w=world({read_failure=true})
        check(w.ride_settings.manual_unassisted==false,"read failure defaults to assisted")
        check(not w.y:set_manual_assisted(nil) and w.sets==0,"invalid changes ignored")
        w.storage_refuse=true
        check(w.y:set_manual_assisted(false) and w.ride_settings.manual_unassisted and not w.records[KEY],
            "a refused write still applies to the next mount on this launch")
        check(w.lines[#w.lines]:find("could not be kept",1,true),"refused save is logged")
        w.y:unload()
        check(not w.y:set_manual_assisted(true) and w.ride_settings.manual_unassisted,"unload closes the setting")
    end)
    case(function() -- The first hint waits for free skate and a controller, then gives way to play.
        local w=world({default_on=true,state=504,start=504,phase="idle"})
        w.game_menu=true;w.tick();w.now+=15000;w.tick()
        check(not w.y:hint() and w.mask==0,"nothing in the hub")
        local saved=w.pad
        w.game_menu=false;w.pad=nil;w.tick()
        check(not w.y:hint(),"no controller")
        w.pad=saved;w.tick()
        check(w.y:hint():find("tap Y",1,true)~=nil and w.mask==Y_BIT,"the hint appears with Y ready")
        w.focused=false;w.tick()
        check(not w.y:hint(),"hidden out of focus")
        w.focused=true;w.tick();w.now+=10000;w.tick()
        check(not w.y:hint(),"the hint expires")
        local b=world({default_on=true,state=100,start=504,phase="idle"})
        b.tick()
        check(b.y:hint() and b.mask==0,"from the board the game needs that first Y")
        check(b.press() and b.y:notice()==STEPPING and not b.y:hint(),"press replaces the hint")
        b.y:drop_press();b.tick()
        check(not b.y:hint(),"the hint stays gone")
    end)
    case(function() -- Off by default, and a missing or malformed setting is off: Y does nothing, and is never hidden.
        local stored={{},{[KEY]={schema=1,bike_mode=false}},{[KEY]={schema=2,bike_mode=true}},
            {[KEY]={schema=1,bike_mode="true"}},{[KEY]="on"},{[KEY]=true}}
        for i,records in ipairs(stored) do
            local w=world({records=records})
            check(w.y:enabled()==false,"setting "..i.." is off")
            w.tick(5)
            check(w.press(100)==false and w.mounts==0 and w.calls==0,"Y asks nothing and is not hidden: "..i)
            w.phase="riding"
            check(w.press(100)==false and w.returns==0,"not even riding: "..i)
            check(#w.controls==0 and w.sets==0,"and the Entry's words and the storage are left alone: "..i)
        end
        local w=world({records=on_record(),key=false})
        check(w.y:enabled()==false,"without a key nothing is read")
    end)
    case(function() -- A kept setting turns bike mode on at load, and the Entry is told to name Y; nothing is written.
        local w=on()
        check(w.y:enabled()==true and same(w.controls,{"y"}) and w.sets==0,"on, Y named, no write")
        check(w.mask==Y_BIT and w.calls==1,"and Y is hidden on the board before a later ride")
        check(w.holding(),"and the Entry is told it is, so it hands nothing of the game's input on")
        -- An Entry that cannot wait for Y must never have it hidden.
        local x=world({records=on_record(),no_hold=true});x.tick(5)
        check(x.y:enabled() and x.calls==0 and x.y:status().broken,"no hold, no mask")
        check(lines_with(x,"the Entry cannot wait for it")==1,"and the log says why")
    end)
    case(function() -- The switch writes its key only when it changes, and switching off clears it.
        local w=world()
        check(w.y:set_enabled(true)==true and w.y:enabled() and w.sets==1,"switched on, written once")
        local r=w.records[KEY]
        check(r.schema==1 and r.bike_mode==true,"the record")
        local fields=0;for _ in pairs(r) do fields+=1 end
        check(fields==2,"and nothing else in it")
        check(same(w.controls,{"y"}),"the Entry names Y")
        check(w.y:set_enabled(true)==false and w.sets==1,"no write when nothing changes")
        check(world({records=copy(w.records)}).y:enabled(),"the next launch reads it")
        check(w.y:set_enabled(false)==true and w.sets==2 and w.records[KEY]==nil,"switched off: the key is cleared")
        check(same(w.controls,{"y","lb_a"}),"and the Entry names LB + A again")
        check(w.y:set_enabled(false)==false and w.sets==2,"no write when nothing changes")
        w.storage_refuse=true
        check(w.y:set_enabled(true)==true and w.y:enabled(),"a refused write still switches it for this launch")
        check(string.find(w.lines[#w.lines],"could not be kept",1,true)~=nil,"and says so in the log")
        w.y:unload()
        check(w.y:set_enabled(false)==false and w.y:enabled(),"nothing switches after unload")
    end)
    case(function() -- Idle, Y is hidden once the rider stands where the next ride starts, and kept on the same side.
        for _,phase in IDLE do
            local w=on({phase=phase})
            check(w.mask==Y_BIT,"idle in "..phase)
            for _,busy in BUSY do
                w.phase=busy;w.tick()
                check(w.mask==0,"given back in "..busy.." with nothing for the Entry to hold")
                w.phase=phase;w.tick()
                check(w.mask==Y_BIT,"and hidden again in "..phase)
            end
        end
        local w=on({start=504,state=504,phase="idle"})
        check(w.mask==Y_BIT,"on foot before the first ride")
        local function given_back(why,set,reset)
            set(w);w.tick()
            check(w.mask==0,why)
            reset(w);w.tick()
            check(w.mask==Y_BIT,"and hidden again after: "..why)
        end
        given_back("a Recover owed",function(x) x.recovery_pending=true end,function(x) x.recovery_pending=false end)
        given_back("a Return asked for",function(x) x.return_requested=true end,function(x) x.return_requested=false end)
        given_back("no Mount can start",function(x) x.start=nil end,function(x) x.start=504 end)
        given_back("on the board when the ride starts on foot",function(x) x.state=100 end,function(x) x.state=504 end)
        given_back("down",function(x) x.ragdoll=true end,function(x) x.ragdoll=false end)
        -- Kept through a jump on foot, and only hidden again by a rider who stands there.
        local calls=w.calls
        w.airborne=true;w.tick(10)
        check(w.mask==Y_BIT and w.calls==calls,"kept through a jump")
        w.state=100;w.tick();w.airborne=false;w.state=504
        check(w.mask==0,"given back once the board comes out")
        w.airborne=true;w.tick(5)
        check(w.mask==0,"and not hidden again in the air")
        w.airborne=false;w.tick()
        check(w.mask==Y_BIT,"but once they stand there")
        check(w.held_changes==0,"never with Y down")
    end)
    case(function() -- Skating the board between rides costs no change of the mask; a bail costs two, logged once.
        local w=on()
        local calls=w.calls
        -- An ollie: crouched (103), in the air (200 or 201), landed (100); a grind (403); a manual's own states.
        for i=1,50 do
            w.state=103;w.tick(3)
            w.state=i%2==0 and 200 or 201;w.airborne=true;w.tick(20)
            w.state=i%5==0 and 403 or 100;w.airborne=i%5==0;w.tick(10)
            w.state=100;w.airborne=false;w.tick(5)
        end
        check(w.mask==Y_BIT and w.calls==calls,"fifty jumps and ten grinds, no change: "..(w.calls-calls))
        check(w.press(100)==true and w.y:status().pending=="guard","and Y on the board still asks for the bike")
        w.y:drop_press()
        local before=#w.lines
        for _=1,20 do
            w.state=504;w.ragdoll=true;w.tick(30)
            w.state=100;w.ragdoll=false;w.tick(30)
        end
        check(w.calls==calls+40,"twenty bails give Y back and hide it again: "..(w.calls-calls))
        -- The hide at load was this phase's first, so only the first give-back is new.
        check(#w.lines-before==1,"the first of each is logged, the rest counted: "..(#w.lines-before))
        w.phase="stepping_off";w.tick()
        check(lines_with(w,"Y kept and given back 39 more times in skateboard.")==1,"the count goes to the log as the phase changes")
    end)
    case(function() -- The mask moves only with Y up: Y held through a change of phase never moves it.
        local w=on()
        local calls=w.calls
        w.pad.buttons.y=true;w.phase="preparing";w.tick(20)
        check(w.mask==Y_BIT and w.calls==calls,"held, the mask stays")
        w.pad.buttons.y=false;w.tick()
        check(w.mask==0 and w.calls==calls+1,"let go, it is given back")
        w.pad.buttons.y=true;w.phase="skateboard";w.tick(20)
        check(w.mask==0 and w.calls==calls+1,"held, it is not hidden either")
        w.pad.buttons.y=false;w.tick()
        check(w.mask==Y_BIT and w.held_changes==0,"let go, it is")
        -- A pad that cannot be read is most likely gone: Y can be given back then, but not hidden.
        w.pad=nil;w.phase="preparing";w.tick()
        check(w.mask==0,"given back with no pad")
        w.phase="skateboard";w.tick(10)
        check(w.mask==0,"and not hidden with no pad")
        w.pad=Chain.neutral_pad();w.tick()
        check(w.mask==Y_BIT,"the pad back, it is")
    end)
    case(function() -- A game menu, a ReSkate surface, the game out of front or bike mode off give Y back at once.
        local away={game_menu=true,interface_open=true,focused=false,gameplay=false}
        for field,value in pairs(away) do
            local w=on()
            local before=w[field]
            w.pad.buttons.y=true;w[field]=value;w.tick()
            check(w.mask==0 and not w.holding(),"given back at once, Y held: "..field)
            check(w.y:press()==false and w.mounts==0,"and Y asks nothing: "..field)
            w.tick(30)
            check(w.mask==0 and w.mounts==0,"while it lasts: "..field)
            w[field]=before;w.pad.buttons.y=false;w.tick()
            check(w.mask==Y_BIT,"hidden again after: "..field)
            -- A press being carried out when it happens is dropped.
            check(w.press(100)==true and w.y:status().pending=="guard","a press: "..field)
            w[field]=value;w.tick()
            check(w.y:status().pending==nil,"dropped: "..field)
            w[field]=before;w.tick(60)
            check(w.mounts==0,"and never asks for the bike: "..field)
            -- And in a Mount that holds Y, the same.
            w.phase,w.hold,w.state="preparing",504,504;w.tick()
            check(w.mask==Y_BIT,"held for the Mount: "..field)
            w[field]=value;w.tick()
            check(w.mask==0,"given back at once from the Mount too: "..field)
        end
        local w=on()
        w.pad.buttons.y=true
        check(w.y:set_enabled(false)==true and w.mask==0 and w.calls==2,"switched off, given back before the next tick")
        w.tick(10)
        check(w.calls==2,"and left alone")
    end)
    case(function() -- A press with Y hidden asks for the bike once Y has been up 300 ms, with Y still hidden.
        local w=on()
        w.on_mount=function() w.phase,w.hold="stepping_off",100 end
        w.events={}
        check(w.press(100)==true and w.y:status().pending=="guard","the press is carried out")
        check(w.y:notice()==STEPPING,"and the HUD says what the step-off that follows will: "..tostring(w.y:notice()))
        check(w.y:press()==false,"a second while it is says no")
        w.tick(15)
        check(w.mounts==0 and w.y:notice()==STEPPING,"Y up 240 ms: not yet")
        w.tick(5)
        check(w.mounts==1 and same(w.events,{"mount mask "..Y_BIT}),"then the Mount, Y still hidden: "..table.concat(w.events,","))
        check(w.y:notice()==nil,"and the line is the Entry's again")
        -- On foot, the guard says what the Entry says once the bike gets ready.
        local foot=on({start=504,state=504,phase="idle"})
        foot.pad.buttons.y=true;foot.y:press()
        check(foot.y:notice()==READY,"on foot the bike gets ready: "..tostring(foot.y:notice()))
        -- The Mount waits for released controls with nothing asked of the game's input: a second press stays hidden.
        w.tick(5)
        check(w.mask==Y_BIT and w.holding(),"still hidden while the step-off waits, and the Entry told so")
        check(w.press(100)==false and w.mask==Y_BIT and w.mounts==1,"a second Y then is hidden and asks nothing")
        -- In a crouch or rolling on, as before; a rider off the board or down has it back.
        w.state=103;w.tick(3);w.state=100;w.tick(3)
        check(w.mask==Y_BIT,"kept through a crouch")
        -- The Entry about to hand the game's input on stops holding: Y goes back, with Y up only.
        w.pad.buttons.y=true;w.hold=nil;w.tick(5)
        check(w.mask==Y_BIT and w.holding(),"not with Y down: the Entry waits")
        w.pad.buttons.y=false;w.tick()
        check(w.mask==0 and not w.holding() and w.held_changes==0,"Y up, it goes back, and the Entry may go on")
        w.tick(30)
        check(w.mask==0 and w.mounts==1 and w.y:status().pending==nil,"and stays back")
        -- A held press past 6 s is dropped, and says so: it went with no word before round thirteen, and nothing
        -- told the rider the bike was not coming. Y stays kept, so the next tap is a guard press again.
        local held=on()
        check(held.press(6100)==true,"a long press")
        held.tick(40)
        check(held.mounts==0 and held.y:status().pending==nil,"dropped")
        check(held.mask==Y_BIT,"and Y stays hidden for the next")
        check(held.y:notice()==HELD_LONG and lines_with(held,"told: Y was held too long")==1,"and told: "..tostring(held.y:notice()))
        check(lines_with(held,"A held Y ran past 6 s and was dropped")==1,"and the log says why")
        held.tick(250)
        check(held.y:notice()==nil,"for a few seconds only")
        held.events={}
        check(held.press(240)==true and held.y:status().pending=="guard","a fresh tap is a guard press")
        held.tick(19)
        check(held.mounts==0,"not before Y has been up 300 ms")
        held.tick()
        check(held.mounts==1 and same(held.events,{"mount mask "..Y_BIT}),"then the Mount, 320 ms after the release: "..table.concat(held.events,","))
        -- The Entry not idle any more, or its next start changing, drops it too.
        local moved=on()
        moved.press(100);moved.start=504;moved.tick(40)
        check(moved.mounts==0 and moved.y:status().pending==nil,"a changed start drops it")
    end)
    -- Round thirteen: in t882 (2026-11-27) Y was held 4 s under the guard. Its line never said to let go, and the Mount
    -- came 320 ms after the release. A Y down 1 s or more under the guard now says to let go of it.
    local FOOT={start=504,state=504,phase="idle"}
    local SIDES={{opts=FOOT,line=READY,let=LET_GO_FOOT,name="on foot"},{line=STEPPING,let=LET_GO_BOARD,name="on the board"}}
    local function side(row) return on(row.opts and table.clone(row.opts) or nil) end
    case(function() -- A Y held 1 s under the guard says to let go of it; let go, the guard's line and the Mount as before.
        for _,row in SIDES do
            local w=side(row)
            w.events={}
            w.pad.buttons.y=true
            check(w.y:press()==true and w.y:status().pending=="guard","a guard press "..row.name)
            local t0,bad=w.now,nil
            for _=1,94 do
                w.tick()
                local want=w.now-t0>=1000 and row.let or row.line
                if w.y:notice()~=want then bad=bad or (w.now-t0).." ms: "..tostring(w.y:notice()) end
            end
            check(bad==nil,"the guard's line before 1 s, then the let-go line, "..row.name..": "..tostring(bad))
            w.pad.buttons.y=false;w.tick()
            check(w.y:notice()==row.line,"let go, the guard's line on the next tick "..row.name..": "..tostring(w.y:notice()))
            w.tick(18)
            check(w.mounts==0 and w.y:notice()==row.line,"not yet "..row.name)
            w.tick()
            check(w.mounts==1 and same(w.events,{"mount mask "..Y_BIT}) and w.mask==Y_BIT,
                "the Mount 320 ms after the release, Y still hidden, "..row.name..": "..table.concat(w.events,","))
            check(lines_with(w,"ran past 6 s")==0 and lines_with(w,"told: ")==0,"and nothing told or dropped "..row.name)
        end
    end)
    case(function() -- A tap under 1 s never shows the let-go line, and its Mount comes when it did.
        for _,row in SIDES do
            for _,ms in {50,240,900} do
                local w=side(row)
                w.events={}
                w.pad.buttons.y=true;w.y:press()
                local bad=nil
                for _=1,math.ceil(ms/16) do
                    w.tick()
                    if w.y:notice()~=row.line then bad=bad or tostring(w.y:notice()) end
                end
                w.pad.buttons.y=false
                for _=1,19 do
                    w.tick()
                    if w.y:notice()~=row.line then bad=bad or tostring(w.y:notice()) end
                end
                check(bad==nil and w.mounts==0,"the guard's line all through a "..ms.." ms tap "..row.name..": "..tostring(bad))
                w.tick()
                check(w.mounts==1 and same(w.events,{"mount mask "..Y_BIT}),"the Mount 320 ms after a "..ms.." ms tap "..row.name)
            end
        end
    end)
    case(function() -- A pad that cannot be read for two ticks mid-hold does not restart the second, so the line still shows.
        local w=on()
        w.pad.buttons.y=true;w.y:press()
        local t0=w.now
        w.tick(10);w.pad=nil;w.tick(2)
        check(w.y:status().pending=="guard" and w.y:notice()==STEPPING,"unreadable, still pending")
        w.pad=Chain.neutral_pad();w.pad.buttons.y=true;w.tick(50)
        check(w.now-t0<1000 and w.y:notice()==STEPPING,"not yet at "..(w.now-t0).." ms")
        w.tick()
        check(w.now-t0>=1000 and w.y:notice()==LET_GO_BOARD,"let go at "..(w.now-t0).." ms: "..tostring(w.y:notice()))
    end)
    case(function() -- Past 1 s the leak's word still wins over the let-go line.
        local w=on()
        w.pad.buttons.y=true;w.y:press();w.tick(70)
        check(w.y:notice()==LET_GO_BOARD,"held")
        w.state=504;w.tick()
        check(w.y:status().pending==nil and w.y:notice()==LEAK,"the game had the Y: "..tostring(w.y:notice()))
    end)
    case(function() -- Held past 1 s, a busy Entry or unload leave no line.
        local busy=on()
        busy.pad.buttons.y=true;busy.y:press();busy.tick(70)
        busy.phase="preparing";busy.tick()
        check(busy.y:notice()==nil,"a busy Entry: "..tostring(busy.y:notice()))
        local gone=on()
        gone.pad.buttons.y=true;gone.y:press();gone.tick(70)
        gone.y:unload()
        check(gone.y:notice()==nil,"unloaded: "..tostring(gone.y:notice()))
    end)
    case(function() -- Let go as told after about 5.7 s, the press still ends at 6 s, and then says so.
        -- The 6 s runs from the press and the Mount needs Y up 300 ms: without a word the rider let go and nothing came.
        local w=on()
        w.pad.buttons.y=true;w.y:press();w.tick(363)
        check(w.y:notice()==LET_GO_BOARD,"told to let go")
        w.pad.buttons.y=false;w.tick(11)
        check(w.y:status().pending=="guard" and w.y:notice()==STEPPING,"let go: the guard's line")
        w.tick(29)
        check(w.mounts==0 and w.y:status().pending==nil,"dropped at 6 s")
        check(w.y:notice()==HELD_LONG,"and told: "..tostring(w.y:notice()))
        check(lines_with(w,"A held Y ran past 6 s and was dropped")==1,"and the log says why")
    end)
    case(function() -- A tap whose pad stops answering runs to 6 s: dropped with no word, and the log says so.
        local w=on()
        check(w.press(240)==true,"a tap")
        w.tick(2);w.pad=nil;w.tick(100)
        check(w.y:notice()==STEPPING,"no let-go line for a tap")
        w.tick(280)
        check(w.mounts==0 and w.y:status().pending==nil and w.y:notice()==nil,"dropped with no word: "..tostring(w.y:notice()))
        check(lines_with(w,"A Y press ran past 6 s and was dropped before the bike was asked for.")==1 and lines_with(w,"told: ")==0,
            "and the log says so")
    end)
    case(function() -- The same tap whose pad stops answering before its release is read: the pad was never seen to
        -- let go, but nothing says Y is still down, so the guard's own line stays, no let-go line and no held-too-long
        -- word. Losing the pad mid-ride is on record (stand.pad_lost in t662, t781, t848, t885).
        local w=on()
        w.pad.buttons.y=true
        check(w.y:press()==true,"a tap")
        w.tick(15);w.pad=nil
        for i=1,70 do w.tick();check(w.y:notice()==STEPPING,"no let-go line with the pad unread: "..i..": "..tostring(w.y:notice())) end
        w.tick(310)
        check(w.mounts==0 and w.y:status().pending==nil and w.y:notice()==nil,"dropped with no word: "..tostring(w.y:notice()))
        check(lines_with(w,"A Y press ran past 6 s and was dropped before the bike was asked for.")==1 and lines_with(w,"told: ")==0
            and lines_with(w,"A held Y ran past 6 s")==0,"and the log says a press, not a held Y")
    end)
    case(function() -- Held right through: the let-go line at 5 s, the held-too-long word from 6 s.
        local w=on()
        w.pad.buttons.y=true;w.y:press();w.tick(313)
        check(w.y:notice()==LET_GO_BOARD,"5 s: "..tostring(w.y:notice()))
        w.tick(61)
        check(w.y:status().pending=="guard" and w.y:notice()==LET_GO_BOARD,"5.98 s: still pending")
        w.tick()
        check(w.y:status().pending==nil and w.y:notice()==HELD_LONG,"6 s: "..tostring(w.y:notice()))
        w.tick(7);w.pad.buttons.y=false;w.tick()
        check(w.mounts==0 and w.mask==Y_BIT,"no Mount, and Y stays kept")
    end)
    case(function() -- Every line round thirteen added fits the HUD's 93 characters.
        for _,line in {LET_GO_FOOT,LET_GO_BOARD,HELD_LONG} do check(#line<=93,"too long for the HUD: "..line) end
    end)
    case(function() -- A Mount that waits with nothing asked of the game's input keeps Y from it, wherever it began.
        local w=on({start=504,state=504,phase="preparing"})
        check(w.mask==0,"no hold state, no mask")
        w.hold=504;w.tick()
        check(w.mask==Y_BIT and w.holding(),"hidden where the Entry holds, with the rider standing there")
        for _,phase in {"surveying","awaiting_mount"} do
            w.phase=phase;w.tick()
            check(w.mask==Y_BIT,"and through "..phase)
        end
        w.state=100;w.tick()
        check(w.mask==0,"given back once the rider is on the board, where the game's Y is needed")
        w.state=504;w.airborne=true;w.tick()
        check(w.mask==0,"not hidden again in the air")
        w.airborne=false;w.tick()
        check(w.mask==Y_BIT,"but once they stand there")
        w.hold=nil;w.tick()
        check(w.mask==0,"and given back once the Entry stops holding")
        w.hold=504;w.phase="mounting";w.tick()
        check(w.mask==Y_BIT,"the hold state is the Entry's, not this module's reading of its phase")
        check(w.press(100)==false and w.mounts==0,"a press there asks nothing")
        check(w.held_changes==0,"never with Y down")
    end)
    case(function() -- A Y the game took anyway moves the rider: the press is dropped, with a word to press Y again.
        local w=on()
        w.pad.buttons.y=true
        check(w.y:press()==true,"pressed")
        w.tick(5);w.state=504;w.tick()
        check(w.y:status().pending==nil and w.y:notice()==LEAK,"dropped, and told")
        check(w.mask==Y_BIT,"held, the mask stays")
        w.pad.buttons.y=false;w.tick()
        check(w.mask==0,"let go, on foot is not where a later ride starts, so it is given back")
        w.tick(60)
        check(w.mounts==0,"and the bike is not asked for")
        w.tick(200)
        check(w.y:notice()==nil,"the word goes after 4 s")
        -- A rider who crouches, jumps, grinds or bails during the press: dropped, without the word.
        for _,how in {{state=103},{state=200,airborne=true},{state=201,airborne=true},{state=403,airborne=true},
            {state=300,ragdoll=true},{state=504,ragdoll=true},{airborne=true},{ragdoll=true}} do
            local x=on()
            x.pad.buttons.y=true;x.y:press();x.tick(3)
            for k,v in how do x[k]=v end
            x.tick()
            local name=tostring(how.state).."/"..tostring(how.airborne).."/"..tostring(how.ragdoll)
            check(x.y:status().pending==nil and x.y:notice()==nil,"dropped quietly: "..name)
            x.pad.buttons.y=false;x.state,x.airborne,x.ragdoll=100,false,false;x.tick(60)
            check(x.mounts==0 and x.y:notice()==nil,"no Mount and no word: "..name)
        end
        -- Before the first ride the other state is the board.
        local first=on({start=504,state=504,phase="idle"})
        first.pad.buttons.y=true;first.y:press();first.tick(3);first.state=100;first.tick()
        check(first.y:notice()==LEAK,"the board out before the first ride is the game's Y too")
    end)
    case(function() -- First ride from the board: the game's Y steps the rider off, and the bike comes once they stand still.
        local w=on({start=504,state=100,phase="idle"})
        w.on_mount=function() w.phase,w.hold="preparing",504 end
        check(w.mask==0 and w.calls==0,"on the board before the first ride, Y is the game's")
        check(w.y:notice()==nil,"and nothing is said before a press")
        w.pad.buttons.y=true
        check(w.y:press()==true and w.y:status().pending=="arrive","the press waits for the rider")
        check(w.y:notice()==STEPPING,"the HUD says what the game's Y is doing, and not to press it again")
        w.tick(5);w.state=504;w.tick(2);w.pad.buttons.y=false
        w.tick(38)
        check(w.mounts==0 and w.y:notice()==STEPPING,"below 600 ms at rest: not yet")
        check(w.calls==0,"and Y is not hidden while they arrive")
        w.tick(1)
        check(w.mounts==1 and same(w.events,{"mount mask 0","mask "..Y_BIT}),
            "600 ms at rest: the Mount, with Y the game's, then hidden while the bike gets ready on foot: "..table.concat(w.events,","))
        check(w.y:notice()==nil,"and the line is the Entry's again")
        -- A stick pushed while waiting starts the rest again.
        local x=on({start=504,state=100,phase="idle"})
        x.pad.buttons.y=true;x.y:press();x.tick(5);x.state=504;x.pad.buttons.y=false
        x.tick(10);x.pad.left_x=.6;x.tick(20)
        check(x.mounts==0,"no Mount with the stick pushed")
        x.pad.left_x=0;x.tick(38)
        check(x.mounts==0,"below 600 ms after it is let go: not yet")
        x.tick(1)
        check(x.mounts==1,"600 ms: the Mount")
        -- A rider who never arrives: dropped after 6 s, and the HUD says the bike is not coming.
        local never=on({start=504,state=100,phase="idle"})
        never.press(100);never.tick(365)
        check(never.mounts==0 and never.y:status().pending=="arrive" and never.y:notice()==STEPPING,"5.95 s: still waiting")
        never.tick(4)
        check(never.mounts==0 and never.y:status().pending==nil,"never arriving, dropped")
        check(never.y:notice()==NO_BIKE and lines_with(never,"told: "..NO_BIKE)==1,"and told: "..tostring(never.y:notice()))
        never.tick(240)
        check(never.y:notice()==NO_BIKE,"for a few seconds")
        never.tick(15)
        check(never.y:notice()==nil,"then the line is the Entry's again")
        -- One that arrives but never stands still runs out the same way.
        local busy=on({start=504,state=100,phase="idle"})
        busy.press(100);busy.state=504;busy.pad.left_x=.6;busy.tick(380)
        check(busy.mounts==0 and busy.y:status().pending==nil and busy.y:notice()==NO_BIKE,"arrived, never still: told")
        -- A press that ends any other way says nothing: a changed start or a busy Entry.
        local gone=on({start=504,state=100,phase="idle"})
        gone.press(100);gone.start=100;gone.tick()
        check(gone.y:status().pending==nil and gone.y:notice()==nil,"a changed start ends it with no word")
        local taken=on({start=504,state=100,phase="idle"})
        taken.press(100);taken.phase="preparing";taken.tick()
        check(taken.y:status().pending==nil and taken.y:notice()==nil,"so does a busy Entry")
        -- A word from an earlier press is answered by a new one: the new press's line is shown, and the old one does not
        -- come back once it ends.
        local again=on({start=504,state=100,phase="idle"})
        again.press(100);again.tick(380)
        check(again.y:notice()==NO_BIKE,"told")
        again.on_mount=function() again.phase,again.hold="preparing",504 end
        again.pad.buttons.y=true;again.y:press()
        check(again.y:notice()==STEPPING,"the new press's line, not the old word")
        again.tick(5);again.state=504;again.pad.buttons.y=false;again.tick(40)
        check(again.mounts==1 and again.y:notice()==nil,"and once it asks for the bike, nothing of the old word")
    end)
    case(function() -- A later ride from on foot: the game's Y brings out the board first.
        local w=on({start=100,state=504})
        w.on_mount=function() w.phase="stepping_off" end
        check(w.mask==0,"on foot when the ride starts on the board, Y is the game's")
        w.pad.buttons.y=true
        check(w.y:press()==true and w.y:status().pending=="arrive","the press waits for the board")
        check(w.y:notice()==BOARD_OUT,"and the HUD says so, and not to press Y again: "..tostring(w.y:notice()))
        w.tick(5);w.state=100;w.tick(2);w.pad.buttons.y=false
        check(w.y:notice()==BOARD_OUT,"on the board, until the Mount")
        w.tick(19)
        check(w.mounts==0,"below 300 ms on the board: not yet")
        w.tick(1)
        check(w.mounts==1 and same(w.events,{"mount mask 0"}),"300 ms: then the Mount, with Y the game's")
        check(w.y:notice()==nil,"which says the rest")
        w.tick(20)
        check(w.calls==0,"and Y was never hidden, with nothing for the Entry to hold")
    end)
    case(function() -- Riding, Y goes back to the skateboard once; a busy, airborne or fallen rider's press asks nothing.
        local w=on({phase="riding"})
        check(w.press(100)==true and w.returns==1,"one Return")
        w.phase="returning"
        check(w.press(100)==false and w.returns==1,"and not another while returning")
        check(w.calls==0,"Y never hidden")
        for _,busy in {"preparing","surveying","awaiting_mount","mounting","stepping_off","returning","stopped","cancelled"} do
            local x=on({phase=busy})
            check(x.press(100)==false and x.mounts==0 and x.returns==0,"nothing while "..busy)
        end
        local air=on();air.airborne=true
        check(air.press(100)==false and air.mounts==0,"nothing in the air")
        local fallen=on({phase="fallen"})
        check(fallen.press(100)==false and fallen.mounts==0,"after a fall with a Mount able to start, Recover's")
        -- With no Mount able to start the Entry is asked anyway, as LB + A does, so it says why; Y stays the game's.
        local none=on({start=false})
        check(none.press(100)==true and none.mounts==1 and none.calls==0,"no Mount can start: the Entry says why")
        local down=on({phase="fallen",start=false})
        check(down.press(100)==true and down.mounts==1,"after a fall too")
        down.recovery_pending=true
        check(down.press(100)==true and down.mounts==1,"but not with a Recover owed")
        local back=on({start=false});back.return_requested=true
        check(back.press(100)==false and back.mounts==0,"or a Return asked for")
    end)
    case(function() -- Unload gives Y back once, and nothing happens after it.
        local w=on()
        w.y:unload()
        check(w.mask==0 and w.calls==2 and w.y:status().unloaded and not w.holding(),"given back")
        w.tick(10)
        check(w.press(100)==false and w.calls==2 and w.mounts==0,"nothing after")
        w.y:unload()
        check(w.calls==2,"once")
        local off=on({start=false})
        off.y:unload()
        check(off.calls==0,"with Y not hidden, game_buttons is not called: another plugin may own it")
    end)
    case(function() -- A game_buttons that raises is not asked again, and Y still works where the game's own Y gets there.
        local w=world({records=on_record()})
        w.refuse=true;w.on_mount=function() w.phase="stepping_off" end
        w.tick(10)
        check(w.calls==1 and w.y:status().broken and w.mask==0 and not w.holding(),"tried once")
        check(string.find(w.lines[#w.lines],"Y could not be kept from the game: constructed game_buttons refusal",1,true)~=nil,
            "and logged, naming Y")
        check(lines_with(w,"A could not be kept")==0,"and not A")
        check(w.press(100)==false and w.mounts==0,"on the board with Y not hidden, the game had it")
        w.state=504;w.tick(5)
        w.pad.buttons.y=true
        check(w.y:press()==true,"from on foot it waits for the board")
        w.tick(5);w.state=100;w.pad.buttons.y=false;w.tick(50)
        check(w.mounts==1 and w.calls==1,"and the bike comes, game_buttons never asked again")
    end)
    case(function() -- Another BMX button drops a press being carried out, and leaves the mask to the Entry's hold.
        local w=on()
        w.press(100)
        w.y:drop_press()
        check(w.mask==Y_BIT and w.y:status().pending==nil,"the press dropped, Y still hidden")
        w.phase,w.hold="preparing",nil;w.tick(40)
        check(w.mounts==0 and w.mask==0,"the press never asks, and Y goes back where nothing holds it")
    end)

    case(function() -- A press waiting for the game's Y whose rider goes down ends at once, with no word.
        -- Kept waiting, its line hid Entry's "Press A to get up.", and at 6 s NO_BIKE asked a rider still lying there
        -- to stand still and press Y, which does nothing for them (the round-3 verification of bike mode).
        for _,from in {{start=504,state=100,line=STEPPING},{start=100,state=504,line=BOARD_OUT}} do
            local name="start "..from.start
            local w=on({start=from.start,state=from.state,phase="idle"})
            w.press(100)
            check(w.y:status().pending=="arrive" and w.y:notice()==from.line,"waiting: "..name)
            w.ragdoll=true;w.tick()
            check(w.y:status().pending==nil and w.y:notice()==nil,"down before arriving: dropped, no word: "..name)
            w.tick(400)
            check(w.y:notice()==nil and w.mounts==0 and lines_with(w,"told: ")==0,"and never told the bike didn't come: "..name)
            -- Down after arriving, as a bail reads: on foot (504) with the ragdoll set.
            local x=on({start=from.start,state=from.state,phase="idle"})
            x.press(100);x.state=from.start;x.tick(5)
            check(x.y:status().pending=="arrive","arrived and settling: "..name)
            x.ragdoll=true;x.state=504;x.tick()
            check(x.y:status().pending==nil and x.y:notice()==nil and x.mounts==0,"down after arriving: dropped, no word: "..name)
            -- Down on the very tick the 6 s run out: still no word.
            local y=on({start=from.start,state=from.state,phase="idle"})
            y.press(100);y.tick(367)
            check(y.y:status().pending=="arrive","5.984 s: "..name)
            y.ragdoll=true;y.tick()
            check(y.y:status().pending==nil and y.y:notice()==nil,"down as it runs out at 6 s: no word: "..name)
        end
        -- A rider who could not be read keeps the press, as before: only one read down ends it.
        local gone=on({start=504,state=100,phase="idle"})
        gone.press(100);gone.R.skater.telemetry=function() return {skater=true} end;gone.tick(10)
        check(gone.y:status().pending=="arrive","an unreadable rider is not a downed one")
        -- The guard was already ended by a downed rider, with no word.
        local guard=on();guard.press(100)
        check(guard.y:status().pending=="guard","a guarded press")
        guard.ragdoll=true;guard.tick()
        check(guard.y:status().pending==nil and guard.y:notice()==nil,"down: dropped quietly")
    end)
    case(function() -- A second Y the game takes after the rider has arrived ends the press at once, and says so.
        -- Kept waiting, the HUD said for the rest of the 6 s that the step-off or the board was still under way.
        for _,from in {{start=504,state=100,line=STEPPING},{start=100,state=504,line=BOARD_OUT}} do
            local name="start "..from.start
            local w=on({start=from.start,state=from.state,phase="idle"})
            w.on_mount=function() w.phase="preparing" end
            w.press(100)
            w.tick(5)
            check(w.y:status().pending=="arrive" and w.y:notice()==from.line,"before the game's Y the press only waits: "..name)
            w.state=from.start;w.tick(10)
            check(w.y:status().pending=="arrive" and w.y:notice()==from.line,"arrived, settling: "..name)
            -- The game's second Y takes the rider back.
            w.state=from.state;w.tick()
            check(w.y:status().pending==nil and w.y:notice()==SECOND_Y and lines_with(w,"told: "..SECOND_Y)==1,
                "back where the press began: dropped, and told: "..name)
            check(w.mounts==0 and w.mask==0,"no Mount, and Y is the game's there: "..name)
            w.tick(245)
            check(w.y:notice()==SECOND_Y,"for a few seconds: "..name)
            w.tick(10)
            check(w.y:notice()==nil,"then Entry's line again: "..name)
            -- And the next Y, which the game acts on, brings the bike as the first would have.
            w.pad.buttons.y=true
            check(w.y:press()==true and w.y:status().pending=="arrive","the next Y waits again: "..name)
            w.tick(5);w.state=from.start;w.pad.buttons.y=false;w.tick(45)
            check(w.mounts==1,"and the bike comes: "..name)
        end
        -- A crouch, a jump or a grind after arriving is not a second Y.
        local w=on({start=100,state=504,phase="idle"})
        w.press(100);w.state=100;w.tick(5)
        w.state=103;w.tick(3);w.state=200;w.airborne=true;w.tick(10);w.state=100;w.airborne=false;w.tick(2)
        check(w.y:status().pending=="arrive" and w.y:notice()==BOARD_OUT,"skating the board is not a second Y")
    end)
    case(function() -- A word for a press that did not bring the bike goes with another BMX control, bike mode off or a busy Entry.
        -- Kept up for its 4 s, it covered Entry's lines once a Mount was under way another way, and asked for Y while
        -- the mod's own step-off ran.
        local function told(word)
            local w
            if word==NO_BIKE then w=on({start=504,state=100,phase="idle"});w.press(100);w.tick(380)
            else w=on();w.pad.buttons.y=true;w.y:press();w.tick(3);w.state=504;w.tick();w.pad.buttons.y=false;w.tick() end
            check(w.y:notice()==word,"told: "..word)
            return w
        end
        for _,word in {NO_BIKE,LEAK} do
            local a=told(word);a.y:drop_press()
            check(a.y:notice()==nil,"another BMX control clears it: "..word)
            a.tick(10);check(a.y:notice()==nil,"and it does not come back: "..word)
            local b=told(word);b.y:set_enabled(false)
            check(b.y:notice()==nil,"bike mode off clears it: "..word)
            local c=told(word);c.phase="stepping_off";c.tick()
            check(c.y:notice()==nil,"a busy Entry clears it: "..word)
            c.phase="skateboard";c.tick()
            check(c.y:notice()==nil,"and an idle one does not bring it back: "..word)
            local d=told(word);d.tick(100)
            check(d.y:notice()==word,"left alone, it stays up: "..word)
        end
    end)
    case(function() -- A word for a press that did not bring the bike goes once the rider goes down.
        -- Each asks the rider to stand still and press Y, which press() refuses for a rider not standing. Kept up after
        -- a bail, it covered Entry's "Press A to get up." for the rest of its 4 s (the round-4 verification of bike mode).
        local function told(word)
            local w
            if word==NO_BIKE then w=on({start=504,state=100,phase="idle"});w.press(100);w.tick(380)
            elseif word==SECOND_Y then
                w=on({start=100,state=504,phase="idle"});w.press(100);w.state=100;w.tick(5);w.state=504;w.tick()
            else w=on();w.pad.buttons.y=true;w.y:press();w.tick(3);w.state=504;w.tick();w.pad.buttons.y=false;w.tick() end
            check(w.y:notice()==word and w.y:status().pending==nil,"told: "..word)
            return w
        end
        for _,word in {NO_BIKE,SECOND_Y,LEAK} do
            -- A bail as the game reads it, on the next tick: on foot (504) with the ragdoll set.
            local a=told(word);a.state,a.ragdoll=504,true;a.tick()
            check(a.y:notice()==nil,"a bail clears it: "..word)
            check(lines_with(a,"told: ")==1 and a.mounts==0,"with nothing else told or asked: "..word)
            a.ragdoll=false;a.tick(20)
            check(a.y:notice()==nil,"and it does not come back once the rider is up: "..word)
            -- Some time into the word, in whatever state the rider was in.
            local b=told(word);b.tick(30)
            check(b.y:notice()==word,"still up half a second on: "..word)
            b.ragdoll=true;b.tick()
            check(b.y:notice()==nil,"down then: cleared: "..word)
            -- A rider who cannot be read is not a downed one, as for a waiting press: the word stays.
            local c=told(word);c.R.skater.telemetry=function() return {skater=true} end;c.tick(10)
            check(c.y:notice()==word,"an unreadable rider keeps it: "..word)
            -- Nor is a crouch or the air.
            local d=told(word);local was=d.state
            d.state=103;d.tick(2);d.state=200;d.airborne=true;d.tick(5);d.state=was;d.airborne=false;d.tick(3)
            check(d.y:notice()==word,"skating on keeps it: "..word)
        end
    end)
    ---------------- The Mount chord's A (LB + A on foot) ----------------
    local function foot(options)
        options=options or {};options.state=504;options.start=504;options.phase=options.phase or "idle"
        return world(options)
    end
    case(function() -- On foot, LB ahead of A keeps the game's jump out while the bind still starts the Mount.
        local w=foot()
        w.on_mount=function() w.phase,w.hold="preparing",504 end
        w.pad.buttons.lb=true;w.tick(3)
        check(w.mask==A_BIT and w.holding(),"LB held on foot: the game's A is up")
        w.a_down();w.y:drop_press();w.bike:mount();w.tick(5)
        check(w.game_a==0 and w.mounts==1 and w.mask==A_BIT and w.pad.buttons.a==true
            and not (w.pad.buttons.a and not has(w.mask,A_BIT)),"the bind fires while the game's pad reads A up")
        w.pad.buttons.a=false;w.pad.buttons.lb=false;w.tick(3)
        check(w.mask==A_BIT and w.holding(),"the on-foot preparing wait keeps A")
        w.hold=nil;w.tick()
        check(w.mask==0 and not w.holding() and w.a_held_changes==0,"A returns up before the hand-over")
        check(lines_with(w,"A kept from the game for the Mount. Chord rider state 504.")==1
            and lines_with(w,"The chord's A was pressed and kept from the game. Chord rider state 504.")==1
            and lines_with(w,"A given back to the game. Chord rider state 504.")==1,"each chord trace names 504")
    end)
    for _,row in {{"LB up",function(w) w.pad.buttons.lb=false end},
        {"game menu",function(w) w.game_menu=true end},{"ReSkate surface",function(w) w.interface_open=true end},
        {"game out of front",function(w) w.focused=false end},{"game out of play",function(w) w.gameplay=false end},
        {"unreadable pad",function(w) w.pad=nil end},{"rider down",function(w) w.ragdoll=true end},
        -- The game's own on-foot jump never sets this flag (air=0/0 in t693's and t705's rows): it stands for the
        -- module's standing rule, not for that jump.
        {"rider airborne",function(w) w.airborne=true end},{"wrong next start",function(w) w.start=100 end},
        {"busy without 504 wait",function(w) w.phase="mounting" end},
        -- The rider on the board while Entry's next ride still starts on foot.
        {"rider on the board",function(w) w.state=100 end},
        -- A pad the SDK reads natively: the mask does not reach it.
        {"pad read natively",function(w) w.pad.playstation=true end}} do
        case(function() -- Each gate alone gives the on-foot A back when A is up.
            local w=foot();w.pad.buttons.lb=true;w.tick()
            check(w.mask==A_BIT,"on-foot A is first kept before "..row[1])
            row[2](w);w.tick()
            check(w.mask==0 and w.a_held_changes==0,"on-foot A refused by "..row[1])
        end)
    end
    case(function() -- A pad the SDK reads natively (playstation true) keeps its A on foot; the board rule is unchanged.
        local w=foot();w.pad.playstation=true;w.on_mount=function() w.phase,w.hold="preparing",504 end
        w.pad.buttons.lb=true;w.tick(3)
        check(w.mask==0 and w.calls==0 and not w.holding(),"on foot, LB held: A is not taken for that pad")
        w.a_down();w.y:drop_press();w.bike:mount();w.tick(5)
        check(w.game_a==1 and w.mounts==1 and w.mask==0 and w.calls==0 and not w.holding(),
            "the chord still starts the Mount and nothing waits for A")
        local b=world();b.pad.playstation=true;b.pad.buttons.lb=true;b.tick()
        check(b.mask==A_BIT and b.holding(),"on the board the same pad's A is kept as before")
        b.a_down();b.tick();check(b.game_a==0 and b.mask==A_BIT,"and the chord's A does not reach the board's push")
    end)
    case(function() -- A raised give-back lets the hold go, so a Mount goes on to its request (verify-entry's probe).
        local w=foot();w.pad.buttons.lb=true;w.tick()
        check(w.mask==A_BIT and w.holding(),"on-foot A kept")
        w.refuse=true;w.pad.buttons.lb=false;w.tick(20)
        local st=w.y:status()
        check(st.broken==true and st.mask==A_BIT and w.calls==2,"the give-back raised, and the module keeps its old value")
        check(not w.holding(),"the Entry's hold is off")
        w.refuse=false;w.tick(20)
        check(not w.holding() and w.calls==2,"and the mask is never asked for again")
        -- The same in the real chain. The module cannot know what the SDK holds after a raise; here it took the
        -- give-back and then raised, so the fixture's own checks (nothing hidden under a lease) still hold.
        local c=chain(check,{bike_mode=false});local inner=c.R.input.game_buttons
        c.R.input.game_buttons=function(hidden,...)
            local out=inner(hidden,...)
            if hidden==0 then error("constructed game_buttons refusal",0) end
            return out
        end
        c.tick(3);check(c.chord(240,50),"on-foot chord accepted")
        check(c.until_true(function() return c.phase()=="riding" or c.phase()=="preflight_refused" end,1500)
            and c.phase()=="riding" and c.lease_n==1 and c.y:status().broken==true,
            "the Mount reaches its one bike request and rides: "..c.phase())
    end)
    case(function() -- A rider who cannot be read when A is kept: no trace says "Chord rider state nil."
        local w=foot();local telemetry=w.R.skater.telemetry;local reads=0
        w.R.skater.telemetry=function()
            reads+=1
            if reads==2 then return nil end
            return telemetry()
        end
        w.pad.buttons.lb=true;w.tick()
        check(w.mask==A_BIT and reads==2,"A kept on the first read, the second read failed")
        w.a_down();w.tick();w.pad.buttons.a=false;w.pad.buttons.lb=false;w.tick()
        check(lines_with(w,"A kept from the game for the Mount.")==1
            and lines_with(w,"The chord's A was pressed and kept from the game.")==1
            and lines_with(w,"Chord rider state")==0,"the chord's lines drop the state they could not read")
    end)
    case(function() -- Held A never changes the mask, LB may go first, and a second A under LB stays hidden.
        local w=foot();w.pad.buttons.lb=true;w.tick()
        check(w.mask==A_BIT,"on-foot A kept")
        w.a_down();w.pad.buttons.lb=false;w.tick(8)
        check(w.mask==A_BIT and w.game_a==0 and w.a_held_changes==0,"LB up first: held A is not handed to the game")
        w.pad.buttons.a=false;w.tick()
        check(w.mask==0,"A up: given back")
        w.pad.buttons.lb=true;w.tick();check(w.mask==A_BIT,"LB held again: A kept")
        w.a_down();w.tick();w.pad.buttons.a=false;w.tick();w.a_down();w.tick()
        check(w.mask==A_BIT and w.game_a==0,"second A under LB is hidden")
        w.pad.buttons.a=false;w.pad.buttons.lb=false;w.tick()
        check(w.mask==0 and w.a_held_changes==0,"both bits up: mask changes safely")
    end)
    case(function() -- A touched control or a rider leaving 504 ends the wait, after the real A is up.
        for _,change in {{"other control",function(w) w.pad.buttons.x=true end},
            {"left 504",function(w) w.state=100 end}} do
            local w=foot();w.on_mount=function() w.phase,w.hold="surveying",504 end
            w.pad.buttons.lb=true;w.tick();check(w.mask==A_BIT,"on-foot A kept for "..change[1])
            w.a_down();w.y:drop_press();w.bike:mount();change[2](w);w.tick()
            check(w.mask==A_BIT,"held A stays hidden through "..change[1])
            w.pad.buttons.a=false;w.tick()
            check(w.mask==0 and w.a_held_changes==0,"A up after "..change[1]..": returned")
        end
    end)
    case(function() -- Bike mode's Y and the on-foot chord's A share one mask and one owner.
        local w=foot({records=on_record()});w.tick()
        check(w.mask==Y_BIT,"bike mode on foot: Y kept")
        w.pad.buttons.lb=true;w.tick()
        check(w.mask==Y_BIT+A_BIT and w.calls==2,"LB adds A in the same mask")
        w.a_down();w.y:drop_press();w.bike:mount();w.tick()
        check(w.game_a==0 and w.mounts==1 and w.mask==Y_BIT+A_BIT,"chord still starts the Mount")
        w.pad.buttons.a=false;w.pad.buttons.lb=false;w.tick()
        check(w.mask==Y_BIT,"A returns by its rule while Y stays kept")
        check(w.a_held_changes==0,"A's bit changed only while A was up")
    end)
    for _,hold_ms in {50,150,300,1000,3000} do
        case(function() -- The real Entry waits for A before requesting the first bike; the jump model shows Core's cost.
            local w=chain(check,{bike_mode=false});w.foot_jump_model=true;w.hud_log={}
            -- Whether the Entry's hold wait was ever entered with the real A still down.
            local on_a,inner=false,w.after_entry
            w.after_entry=function() inner();if w.entry:status().hold_waiting and w.pad.buttons.a then on_a=true end end
            w.tick(3);check(w.chord(240,hold_ms),"on-foot chord accepted for "..hold_ms.." ms")
            local line=w.hud();local waiting=w.entry:status().hold_waiting
            check(w.mask==A_BIT and w.jump_at==nil,"A kept, so the game made no on-foot jump: "..hold_ms)
            check(waiting and line=="Let go of the controls to get on the bike."
                or not waiting and (line=="Getting the bike ready: stand still."
                    or line=="Checking for room: stand still."),
                "the Entry's HUD names the current wait: "..hold_ms.." "..tostring(line))
            local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked"
                or w.phase()=="preflight_refused" end,1200)
            check(rode and w.phase()=="riding" and w.mask==0 and w.manager:status().phase=="following",
                "A released, then one bike request reaches the ride: "..hold_ms.." "..w.phase())
            check(w.lease_n==1,"one bike request: "..hold_ms.." "..w.lease_n)
            check((hold_ms>=1000)==on_a,"the long holds, and only they, waited on the held A: "..hold_ms)
            print("FOOT_HOLD hold="..hold_ms.." total="..(w.now-w.chord_at).." hud="..tostring(line)
                .." wait="..tostring(waiting).." phase="..w.phase())
        end)
    end
    case(function() -- main.lua's survey: the kept A leaves Core nothing to wait out; LB and A on one sample do not.
        local function run(lead)
            local w=chain(check,{bike_mode=false,survey=require("./mount_surface")});w.foot_jump_model=true
            -- Flat ground at y=0 for mount_surface's probe, as the chain's own survey ground is.
            w.R.world.probe=function(from,to)
                if from.y-to.y<=1 then return {status="clear"} end
                return {status="hit",position=vector.create(from.x,0,from.z),fraction=from.y/(from.y-to.y)}
            end
            local armed,capt;local inner=w.after_entry
            w.after_entry=function() inner();local c=w.manager and w.manager:status()
                if c and c.phase=="armed" and not armed then armed=w.now end
                if c and c.phase=="capturing" and not capt then capt=w.now end end
            w.tick(3);check(w.chord(lead,50),"chord accepted, lead "..lead)
            check(w.until_true(function() return w.phase()=="riding" end,1500) and armed and capt,"rides, lead "..lead)
            print("FOOT_SURVEY lead="..lead.." total="..(w.now-w.chord_at).." armed="..(capt-armed).." jump="..tostring(w.jump_at~=nil))
            return w.now-w.chord_at,capt-armed,w.jump_at~=nil
        end
        -- The bounds: with no jump Core arms in its own 224 ms here, within the 215 to 232 ms the game's first Mounts with the chord's A kept read (t734 to t748,
        -- 2026-11-26); the whole Mount reads 832 ms. With the jump Core waits until the model reads level again, 1.07 to
        -- 1.13 s after the press: 720 ms armed and 1312 ms in all here, so at least 600 and 400 more.
        local total,armed,jumped=run(240)
        check(not jumped and armed<=240 and total<=900,"LB 240 ms ahead: A kept, Core arms at once: "..total.."/"..armed)
        local total0,armed0,jumped0=run(0)
        check(jumped0 and armed0>=600 and total0>=total+400,"LB and A on one sample: the jump runs and Core waits it out: "
            ..total0.."/"..armed0)
    end)
    case(function() -- After a Return, Entry's later on-foot quiet also names 504 and holds the chord's A.
        local w=chain(check,{bike_mode=false,onfoot=true})
        w.chord_ride_and_back();w.stock=504;w.tick(3)
        check(w.entry:next_start_state()==504,"later ride can begin on foot")
        check(w.chord(240,150),"later on-foot chord accepted")
        check(w.mask==A_BIT and w.entry:status().hold_state==504,"later on-foot wait keeps A")
        check(w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500)
            and w.phase()=="riding" and w.mask==0,"later on-foot ride requests the bike after A comes up")
    end)
    case(function() -- A held beyond survey freshness ends the first Mount without a bike request.
        local w=chain(check,{bike_mode=false});w.pad.buttons.lb=true;w.tick()
        check(w.mask==A_BIT,"on-foot A kept before the long hold")
        check(w.chord(240,46000),"first chord accepted")
        local s=w.entry:status()
        check(s.phase=="preflight_refused" and string.find(s.detail,"survey older than 45 s",1,true)~=nil,
            "the 45 s survey age ends the first attempt")
        check(w.hud()=="The bike waited too long. Close menus and let go of the controls, then hold LB and press A.",
            "the HUD gives the first-ride retry")
        w.tick();check(w.mask==0 and w.manager:status().phase=="idle","A up: given back; no bike request")
    end)
    -- Native preparation's 20-call limit can end while A is kept. The mask does not cause the refusal or stop it: the
    -- same limit comes with LB and A on one sample, where A is never kept. A goes back after it.
    case(function()
        local w=chain(check,{bike_mode=false})
        w.R.world.physics.prepare=function() return false,"native body producer setup pending; call prepare again explicitly" end
        w.pad.buttons.lb=true;w.tick();check(w.mask==A_BIT,"on-foot A kept during preparation")
        check(w.chord(240,3000),"first chord accepted")
        local s=w.entry:status()
        check(s.phase=="preflight_refused" and string.find(s.detail,"Preparation timed out",1,true)~=nil,
            "20 prepare calls exhausted without a native ready answer")
        check(w.hud()=="The bike wasn't ready in time. Hold LB and press A to try again.",
            "the HUD names the preparation limit")
        w.tick();check(w.mask==0,"A given back after the limit")
    end)
    case(function() -- A later on-foot hold can outlive its 60 s admission deadline; record the present HUD wording.
        local w=chain(check,{bike_mode=false,onfoot=true})
        w.chord_ride_and_back();w.stock=504;w.tick(3)
        w.pad.buttons.lb=true;w.tick();check(w.mask==A_BIT,"later on-foot A kept before the long hold")
        check(w.chord(240,61000),"later chord accepted")
        local s=w.entry:status()
        check(s.phase=="blocked" and s.detail=="Second Mount admission deadline expired; no new survey or mount.",
            "the later 60 s deadline ends the attempt")
        check(w.hud()=="That didn't finish. Hold LB and press A to ride again.",
            "the HUD offers another chord after the expired attempt")
        w.tick();check(w.mask==0 and w.entry:next_start_state()==504,
            "A up: given back after the deadline, with a fresh on-foot chord available")
        check(w.chord(240,150),"another chord can start")
        check(w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500)
            and w.phase()=="riding","the retry line leads to a new ride")
    end)
    ---------------- The Mount chord's A (LB + A on the skateboard) ----------------
    -- On the board the game takes A as its push. In t76, t83 and t85 (2026-11-15 and 16, chop-twice) the chord's A
    -- pushed the board before the mod was told of the chord; in t83 and t85 the rider was 11 m away in the road by the
    -- step-off's Y. These cases are constructed: no game ran them. Game trial t91 (2026-11-16, chop-chord) ran the
    -- module itself: three chords from the board with LB ahead, and the rider stayed put.
    local KEPT_A="A kept from the game for the Mount."
    local PRESSED_A="The chord's A was pressed and kept from the game."
    local BACK_A="A given back to the game."
    case(function() -- Bike mode off, idle on the board: LB, then A. The A is kept from the game, and the Mount still comes.
        local w=world()
        w.on_mount=function() w.phase,w.hold="stepping_off",100 end
        w.tick(10)
        check(w.y:enabled()==false and w.calls==0,"bike mode off, nothing hidden before LB")
        w.pad.buttons.lb=true;w.tick()
        check(w.mask==A_BIT and w.calls==1 and w.holding(),"LB held on the board: A is kept from the game, and the Entry told so")
        w.tick(14);w.a_down()
        check(w.game_a==0,"the chord's A never reaches the game, so the board is not pushed")
        w.y:drop_press();w.bike:mount()
        check(w.mounts==1 and same(w.events,{"mask "..A_BIT,"mount mask "..A_BIT}),
            "the bind still fires and the Mount comes, under the mask: "..table.concat(w.events,","))
        w.tick(15)
        check(w.mask==A_BIT and w.calls==1,"A held: kept")
        w.pad.buttons.lb=false;w.pad.buttons.a=false;w.tick(30)
        check(w.mask==A_BIT and w.calls==1,"let go, kept while the step-off waits on the board")
        w.hold=nil;w.tick()
        check(w.mask==0 and w.calls==2 and not w.holding(),"the step-off about to ask for its Y: given back, and the Entry may go on")
        w.tick(30)
        check(w.calls==2 and w.a_held_changes==0,"and left alone; A's bit never moved with A down")
        check(lines_with(w,KEPT_A.." Chord rider state 100.")==1
            and lines_with(w,PRESSED_A.." Chord rider state 100.")==1
            and lines_with(w,BACK_A.." Chord rider state 100.")==1,"three board lines name the chord's state")
    end)
    case(function() -- A player who never holds LB, bike mode off: no game_buttons call, no read of the Entry, no line.
        local w=world()
        w.on_mount=function() w.phase="stepping_off" end
        local presses=0
        local function a_tap(n) w.a_down();presses+=1;w.tick(n or 6);w.pad.buttons.a=false;w.tick(2) end
        for _,phase in {"skateboard","idle","blocked","spent","preflight_refused","preparing","surveying","awaiting_mount",
            "mounting","riding","stepping_off","returning","fallen","stopped"} do
            w.phase=phase
            for _,where in {{state=100},{state=103},{state=200,airborne=true},{state=504},{state=504,ragdoll=true}} do
                w.state,w.airborne,w.ragdoll=where.state,where.airborne==true,where.ragdoll==true
                w.hold=phase=="stepping_off" and 100 or nil
                a_tap();w.tick(3)
                check(w.press(100)==false,"Y asks nothing with bike mode off")
                w.pad.buttons.x=true;w.pad.left_x=.8;a_tap(10);w.pad.buttons.x=false;w.pad.left_x=0
                w.pad.buttons.rb=true;a_tap();w.pad.buttons.rb=false
            end
        end
        w.phase,w.state,w.airborne,w.ragdoll="skateboard",100,false,false
        for field,value in pairs({game_menu=true,interface_open=true,focused=false,gameplay=false}) do
            local before=w[field];w[field]=value;a_tap();w[field]=before
        end
        w.pad=nil;w.tick(10);w.pad=Chain.neutral_pad();w.tick(10)
        w.y:unload()
        check(w.calls==0 and w.status_reads==0 and #w.lines==0,
            "nothing hidden, the Entry never read, nothing logged: "..w.calls.." "..w.status_reads.." "..#w.lines)
        check(w.game_a==presses and w.mounts==0,"every A was the game's, as before")
    end)
    case(function() -- LB and A on the same sample: nothing can be hidden in time. One frame of lead is enough.
        local w=world()
        w.on_mount=function() w.phase,w.hold="stepping_off",100 end
        w.chord(0,240);w.tick(30)
        check(w.game_a==1 and w.mounts==1 and w.calls==0,"the game has the A, the Mount comes, and A is never hidden after it")
        local x=world()
        x.on_mount=function() x.phase,x.hold="stepping_off",100 end
        x.chord(16,240)
        check(x.game_a==0 and x.mounts==1 and x.mask==A_BIT,"LB one 16 ms tick ahead: the A is kept from the game")
    end)
    case(function() -- LB let go first, with A held: A stays kept until A is up, and goes back with A up only.
        local w=world()
        w.pad.buttons.lb=true;w.tick(5)
        check(w.mask==A_BIT and w.calls==1,"LB held: kept")
        w.a_down();w.pad.buttons.lb=false;w.tick(20)
        check(w.mask==A_BIT and w.calls==1 and w.game_a==0,"LB up, A held: kept, so the game is not handed a press")
        w.pad.buttons.a=false;w.tick()
        check(w.mask==0 and w.calls==2 and w.a_held_changes==0,"A up: given back")
        -- LB held a while and let go with no A: one hide, one give-back, at once.
        w.pad.buttons.lb=true;w.tick(120)
        check(w.mask==A_BIT and w.calls==3,"two seconds of LB: one hide")
        w.pad.buttons.lb=false;w.tick()
        check(w.mask==0 and w.calls==4,"LB up with A up: given back at once")
        -- A held first, then LB: A is down, so it is not hidden (that would hand the game a release).
        w.a_down();w.tick(2);w.pad.buttons.lb=true;w.tick(10)
        check(w.mask==0 and w.calls==4,"A already down: not hidden")
        w.pad.buttons.a=false;w.tick()
        check(w.mask==A_BIT and w.calls==5 and w.a_held_changes==0,"A up with LB still held: hidden then")
    end)
    case(function() -- A chord the Entry refuses: A stays kept while LB is held, and a second A under LB stays hidden too.
        local w=world()
        w.chord(240,240);w.tick()
        check(w.mounts==1 and w.phase=="skateboard" and w.game_a==0,"refused: the Entry stays idle; the A was kept")
        check(w.mask==0 and w.calls==2,"let go: given back")
        w.pad.buttons.lb=true;w.tick(5);w.a_down();w.tick(5);w.pad.buttons.a=false;w.tick(5);w.a_down();w.tick(5)
        check(w.game_a==0 and w.mask==A_BIT,"A tapped twice under LB: neither reaches the game")
        w.pad.buttons.lb=false;w.pad.buttons.a=false;w.tick()
        check(w.mask==0 and w.a_held_changes==0,"given back")
        -- Refused because no Mount can start any more: A goes back once it is up.
        local x=world()
        x.on_mount=function() x.start=nil end
        x.pad.buttons.lb=true;x.tick(5);x.a_down();x.y:drop_press();x.bike:mount();x.tick(10)
        check(x.mask==A_BIT,"A held: kept")
        x.pad.buttons.a=false;x.tick()
        check(x.mask==0 and x.a_held_changes==0,"A up: given back, LB still held")
        x.tick(30)
        check(x.mask==0 and x.calls==2,"and not hidden again")
    end)
    case(function() -- A menu, a ReSkate surface or the game out of play with A held: kept until A is up, unlike Y.
        -- Given back at once, a held A would reach the menu as a press, and A confirms there. The game out of front is
        -- the next case: the pad cannot be read then.
        local away={game_menu=true,interface_open=true,gameplay=false}
        for field,value in pairs(away) do
            local w=on()
            local before=w[field]
            w.pad.buttons.lb=true;w.tick(5)
            check(w.mask==Y_BIT+A_BIT,"bike mode on, LB held: Y and A kept: "..field)
            w.a_down();w.pad.buttons.y=true;w[field]=value;w.tick()
            check(w.mask==A_BIT,"away: Y given back at once, as before, A kept while it is held: "..field)
            w.tick(30)
            check(w.mask==A_BIT and w.a_held_changes==0,"while it lasts: "..field)
            w.pad.buttons.a=false;w.pad.buttons.y=false;w.tick()
            check(w.mask==0,"A up: given back: "..field)
            w.tick(30)
            check(w.mask==0,"and not taken again while it lasts, LB still held: "..field)
            w[field]=before;w.tick()
            check(w.mask==Y_BIT+A_BIT,"back in play, LB still held: both kept again: "..field)
            -- With A up when it happens, A goes back at once.
            w[field]=value;w.tick()
            check(w.mask==0,"away with A up: given back at once: "..field)
            w[field]=before;w.pad.buttons.lb=false;w.tick()
            check(w.mask==Y_BIT,"back, LB up: Y only: "..field)
            check(w.game_a==0 and w.a_held_changes==0,"no A reached the game, and A's bit never moved with A down: "..field)
        end
    end)
    case(function() -- The game out of front: the SDK reads no pad then, so A goes back at once, also with A held.
        -- A held as the window goes is then handed to the game as a press, so a chord held while switching windows can
        -- still push the board; the step-off's retry (STEP_STOP in bmx_playable_entry.lua) stays for that. In front
        -- again with A still held, A is not taken while it is held, and the step-off's wait never takes it again.
        local w=on()
        w.pad.buttons.lb=true;w.tick(5)
        check(w.mask==Y_BIT+A_BIT,"bike mode on, LB held: Y and A kept")
        w.a_down();w.pad.buttons.y=true;w.focused=false;w.tick()
        check(w.mask==0 and not w.holding(),"out of front: Y and A given back at once, A and Y held")
        check(w.a_held_changes==1,"so A's bit moved with A down: the game is handed the held A")
        w.tick(30)
        check(w.mask==0,"nothing kept while it lasts")
        w.focused=true;w.tick(10)
        check(w.mask==0 and w.a_held_changes==1 and w.held_changes==1,"in front again, A and Y still held: neither taken")
        w.pad.buttons.a=false;w.pad.buttons.y=false;w.tick()
        check(w.mask==Y_BIT+A_BIT,"let go, LB still held, idle on the board: both kept again")
        -- In the step-off's wait.
        local x=world()
        x.on_mount=function() x.phase,x.hold="stepping_off",100 end
        x.pad.buttons.lb=true;x.tick(15);x.a_down();x.y:drop_press();x.bike:mount();x.tick(5)
        check(x.mask==A_BIT and x.mounts==1 and x.game_a==0,"the chord: A kept while the step-off waits")
        x.focused=false;x.tick()
        check(x.mask==0 and not x.holding() and x.a_held_changes==1,"out of front with A held: given back at once")
        x.focused=true;x.tick(10)
        check(x.mask==0,"in front again with A still held: not taken")
        x.pad.buttons.a=false;x.tick(5)
        check(x.mask==0,"A let go with LB held: not taken again in the wait")
        x.pad.buttons.lb=false;x.tick(30)
        check(x.mask==0 and x.calls==2 and x.phase=="stepping_off","nor after, while the step-off waits")
    end)
    case(function() -- A goes back by its own rule while Y is held: bike mode on, idle on the board, LB let go under Y.
        local w=on()
        w.pad.buttons.lb=true;w.tick()
        check(w.mask==Y_BIT+A_BIT,"LB: Y and A kept")
        w.pad.buttons.y=true
        check(w.y:press()==true and w.y:status().pending=="guard","Y pressed and held: bike mode's press")
        w.tick(3);w.pad.buttons.lb=false;w.tick()
        check(w.pad.buttons.y and w.mask==Y_BIT,"LB let go with A up and Y held: A's bit goes back, Y's stays: "..w.mask)
        w.tick(5)
        check(w.mask==Y_BIT and w.held_changes==0 and w.a_held_changes==0,"and stays so while Y is held")
        w.pad.buttons.y=false;w.tick(25)
        check(w.mounts==1 and w.mask==Y_BIT,"Y let go: the bike is asked for, under Y alone")
    end)
    case(function() -- LB still held after the bind has fired: A stays kept on the board, so a second A does nothing.
        -- The SDK's bind fires again only once every button of the chord has been let go (ControllerComboLatch in
        -- controller_bindings.h): after a chord that was refused, after the ReSkate overlay closed, or after the game
        -- came back to the front, with LB held all through. So the second A below asks for no Mount (no bind call), and
        -- it is not the game's either until LB is let go. Kept so on purpose: a second A under a held LB is meant as a
        -- Mount, and a dead press is nearer to that than a push.
        local function second_a(w,why)
            local mounts=w.mounts
            check(w.mask==A_BIT,"LB held, idle on the board: A kept: "..why)
            w.a_down();w.tick(6);w.pad.buttons.a=false;w.tick(6)
            check(w.game_a==0 and w.mounts==mounts and w.mask==A_BIT,"a second A under the same LB: not the game's: "..why)
            w.pad.buttons.lb=false;w.tick()
            check(w.mask==0 and w.a_held_changes==0,"LB let go: A given back: "..why)
        end
        local w=world()
        w.pad.buttons.lb=true;w.tick(15);w.a_down();w.y:drop_press();w.bike:mount();w.tick(5)
        w.pad.buttons.a=false;w.tick()
        check(w.mounts==1 and w.phase=="skateboard" and w.game_a==0,"a chord the Entry refused: the Entry stays idle")
        second_a(w,"after a refused chord")
        for field,value in pairs({interface_open=true,focused=false}) do
            local x=world()
            x.pad.buttons.lb=true;x.tick(5)
            x[field]=value;x.tick(10)
            check(x.mask==0,"away: A given back: "..field)
            x[field]=not value;x.tick()
            second_a(x,"back, LB held all through: "..field)
        end
    end)
    case(function() -- Where no Mount from the board can start, LB with A never hides A.
        -- Riding, the ride maps LB itself; returning, fallen (A gets up), stepping off and mounting the Entry is busy.
        local function never(why,set)
            local w=world()
            set(w);w.tick(2)
            w.chord(240,240);w.tick(20)
            check(w.calls==0 and w.game_a==1,"never hidden: "..why)
        end
        for _,phase in BUSY do never("phase "..phase,function(w) w.phase=phase end) end
        never("stepping off, waiting on the board",function(w) w.phase,w.hold="stepping_off",100 end)
        never("mounting with a hold state",function(w) w.phase,w.hold="mounting",504 end)
        never("the next ride starts on foot",function(w) w.start=504 end)
        never("no Mount can start",function(w) w.start=nil end)
        never("a Recover owed",function(w) w.recovery_pending=true end)
        never("a Return asked for",function(w) w.return_requested=true end)
        never("on foot",function(w) w.state=504 end)
        never("crouched",function(w) w.state=103 end)
        never("in the air",function(w) w.state,w.airborne=200,true end)
        never("airborne on the board's state",function(w) w.airborne=true end)
        never("down",function(w) w.ragdoll=true end)
        never("grinding",function(w) w.state=403 end)
        never("a game menu",function(w) w.game_menu=true end)
        never("a ReSkate surface",function(w) w.interface_open=true end)
        never("out of front",function(w) w.focused=false end)
        never("not in play",function(w) w.gameplay=false end)
        never("the rider unreadable",function(w) w.R.skater.telemetry=function() return {skater=true} end end)
        never("the Entry unreadable",function(w) w.bike.status=function() error("constructed",0) end end)
        never("no next start",function(w) w.bike.next_start_state=function() error("constructed",0) end end)
        never("an Entry that cannot wait",function(w) w.y=Y.new(w.R,{set_input_hold=function() return false end,
            status=w.bike.status,next_start_state=w.bike.next_start_state,mount=w.bike.mount},nil) end)
    end)
    case(function() -- The step-off's wait keeps A while the rider stands on the board touching nothing else.
        -- It goes back for the step-off's Y, once the rider moves or touches another control, or once the attempt
        -- moves on or ends, and only ever with A up.
        local function waiting()
            local w=world()
            w.on_mount=function() w.phase,w.hold="stepping_off",100 end
            w.chord(240,240);w.tick(10)
            check(w.mask==A_BIT and w.holding(),"kept through the wait")
            return w
        end
        local w=waiting()
        w.a_down();w.tick(6);w.pad.buttons.a=false;w.tick(6)
        check(w.game_a==0 and w.mask==A_BIT,"a second A while told to stand still does not push the rider")
        w.hold=nil;w.tick()
        check(w.mask==0 and not w.holding(),"the hand-over: given back")
        w.hold=100;w.tick(10)
        check(w.mask==0,"a new quiet after it does not take A again")
        local function lifted(why,set,hold_a)
            local x=waiting()
            if hold_a then x.a_down() end
            set(x);x.tick(5)
            if hold_a then
                check(x.mask==A_BIT,"A held: kept: "..why)
                x.pad.buttons.a=false;x.tick()
            end
            check(x.mask==0 and x.a_held_changes==0,"given back: "..why)
            x.tick(20)
            check(x.mask==0,"and not taken again: "..why)
        end
        for _,hold_a in {false,true} do
            lifted("the stick pushed",function(x) x.pad.left_x=.6 end,hold_a)
            lifted("a trigger",function(x) x.pad.right_trigger=.5 end,hold_a)
            lifted("X pressed",function(x) x.pad.buttons.x=true end,hold_a)
            lifted("crouched",function(x) x.state=103 end,hold_a)
            lifted("off the board",function(x) x.state=504 end,hold_a)
            lifted("down",function(x) x.ragdoll=true end,hold_a)
            lifted("the attempt moved on",function(x) x.phase,x.hold="preparing",504 end,hold_a)
            lifted("the attempt ended",function(x) x.phase,x.hold="blocked",nil end,hold_a)
            lifted("a menu",function(x) x.game_menu=true end,hold_a)
        end
        -- LB held again in the wait is the chord's own button: A stays kept.
        local l=waiting()
        l.pad.buttons.lb=true;l.tick(10)
        check(l.mask==A_BIT,"LB alone in the wait: kept")
        -- A step-off that did not begin under the mask (here bike mode's Y) never takes A.
        local y=on()
        y.on_mount=function() y.phase,y.hold="stepping_off",100 end
        y.press(100);y.tick(25)
        check(y.mounts==1 and y.mask==Y_BIT,"Y's step-off: Y only")
        y.pad.buttons.lb=true;y.tick(10)
        check(y.mask==Y_BIT,"LB in its wait does not take A")
    end)
    case(function() -- An unreadable pad never hides anything, and gives A back.
        local w=world()
        local real=w.R.input.gamepad
        w.R.input.gamepad=function() error("constructed",0) end;w.tick(10)
        w.R.input.gamepad=function() return {buttons={lb=true}} end;w.tick(10)
        check(w.calls==0,"a raising pad, or one with no A, hides nothing")
        w.R.input.gamepad=real
        w.pad.buttons.lb=true;w.tick()
        check(w.mask==A_BIT,"LB on a readable pad: kept")
        w.pad=nil;w.tick()
        check(w.mask==0 and w.calls==2,"the pad gone: given back")
        w.tick(10)
        check(w.mask==0,"and not hidden while it is gone")
    end)
    case(function() -- Bike mode on and the chord together: 0x9000, and back.
        local w=on()
        w.on_mount=function() w.phase,w.hold="stepping_off",100 end
        check(w.mask==Y_BIT,"Y kept on the board")
        w.pad.buttons.lb=true;w.tick()
        check(w.mask==0x9000,"LB: Y and A kept together")
        w.pad.buttons.lb=false;w.tick()
        check(w.mask==Y_BIT,"LB up: A alone goes back")
        w.chord(240,240);w.tick(10)
        check(w.mask==0x9000 and w.game_a==0 and w.mounts==1,"the chord: both kept through the step-off's wait")
        w.hold=nil;w.tick()
        check(w.mask==0 and not w.holding(),"the hand-over: both given back in one change")
        check(same(w.masks,{Y_BIT,0x9000,Y_BIT,0x9000,0}),"one call each change: "..table.concat(w.masks,","))
        -- Switching bike mode off with A held gives Y back at once and leaves A to its own rule.
        local x=on()
        x.pad.buttons.lb=true;x.tick();x.a_down()
        check(x.y:set_enabled(false)==true and x.mask==A_BIT,"switched off: Y back, A kept while held")
        x.pad.buttons.a=false;x.pad.buttons.lb=false;x.tick()
        check(x.mask==0 and x.a_held_changes==0,"A up: given back")
        -- Bike mode's own Y press works the same with A kept beside Y.
        local z=on()
        z.on_mount=function() z.phase,z.hold="stepping_off",100 end
        z.pad.buttons.lb=true;z.tick()
        check(z.mask==0x9000,"LB: both kept")
        check(z.press(100)==true and z.y:status().pending=="guard","Y with LB held is bike mode's press, as without LB")
        z.pad.buttons.lb=false;z.tick(2)
        check(z.mask==Y_BIT,"LB let go while the press is carried out: A goes back, Y stays")
        z.tick(20)
        check(z.mounts==1 and same(z.events,{"mask "..Y_BIT,"mask "..0x9000,"mask "..Y_BIT,"mount mask "..Y_BIT}),
            "and the bike is asked for once Y has been up 300 ms: "..table.concat(z.events,","))
    end)
    case(function() -- Unload gives every hidden button back once, and nothing is hidden after it.
        local w=world()
        w.pad.buttons.lb=true;w.tick()
        w.y:unload()
        check(w.mask==0 and w.calls==2 and not w.holding(),"A given back")
        w.tick(10)
        check(w.calls==2,"nothing after")
        local x=on()
        x.pad.buttons.lb=true;x.tick()
        check(x.mask==0x9000,"both kept")
        x.pad.buttons.a=true;x.y:unload()
        check(x.mask==0 and x.calls==3,"both given back at once, A held or not")
    end)
    case(function() -- A game_buttons that raises is not asked again, for A either.
        local w=world()
        w.refuse=true
        w.pad.buttons.lb=true;w.tick(10)
        check(w.calls==1 and w.y:status().broken and w.mask==0 and not w.holding(),"tried once")
        check(lines_with(w,"could not be kept")==1 and lines_with(w,"A could not be kept from the game: constructed")==1,
            "and logged once, naming A")
        local reads=w.status_reads
        w.tick(10)
        check(w.status_reads==reads,"broken, LB held reads nothing of the Entry")
        w.pad.buttons.lb=false;w.tick(5);w.chord(240,240)
        check(w.calls==1 and w.game_a==1 and w.mounts==1,"the chord still mounts, and A is the game's")
    end)
    case(function() -- The log: per chord, A kept, A pressed under it, A given back. LB alone again and again is counted.
        local w=world()
        w.chord(240,240);w.tick()
        check(lines_with(w,KEPT_A)==1 and lines_with(w,PRESSED_A)==1 and lines_with(w,BACK_A)==1,"one chord: three lines")
        local before=#w.lines
        for _=1,10 do w.pad.buttons.lb=true;w.tick(5);w.pad.buttons.lb=false;w.tick(5) end
        check(#w.lines==before,"ten more holds of LB alone in the same phase: counted, not logged")
        w.chord(240,240);w.tick()
        check(lines_with(w,PRESSED_A)==2 and lines_with(w,BACK_A)==2,"a second chord in the same phase: its A and give-back logged")
        w.phase="blocked";w.pad.buttons.lb=true;w.tick()
        check(lines_with(w,"A kept and given back 21 more times in skateboard.")==1,"the count goes to the log as the phase changes")
        check(lines_with(w,KEPT_A)==2,"and the next phase's first hide is logged")
        for _,line in w.lines do check(#line<=200,"short lines") end
    end)
    ---------------- The real Entry behind the button ----------------
    case(function() -- On foot, Y gets on the bike; riding, Y goes back to the board; on the board, Y rides again.
        local w=chain(check)
        check(w.y:enabled() and w.records[KEY]~=nil,"the kept setting survives the Entry's load and turns bike mode on")
        check(w.entry:next_start_state()==504,"the first ride starts on foot")
        w.tick(3)
        check(w.mask==Y_BIT,"on foot before it, Y is hidden")
        w.hud_log={}
        check(w.press_y(100),"Y")
        check(w.stock==504,"the game did not see it")
        local busy_nil,mounting_told=true,false
        local rode=w.until_true(function()
            local p=w.phase()
            if p~="riding" and p~="idle" and w.entry:next_start_state()~=nil then busy_nil=false end
            if p=="mounting" and w.entry:help_line()=="Getting on the bike: let go of the controls and don't press Y." then mounting_told=true end
            return p=="riding"
        end)
        if not rode then w.timeline(60) end
        check(rode and w.mounts==1 and w.mask==0,"the bike comes: "..w.phase())
        check(mounting_told,"and while the rider got on, the HUD said not to press Y")
        check(hud_until_ride(w,READY,"first ride on foot")>=18,"the 300 ms guard said the bike was getting ready")
        check(busy_nil and w.entry:next_start_state()==nil,"while busy or riding no Mount can start")
        w.ride_ms(500)
        check(w.press_y(100) and w.stock==504,"Y while riding, which the riding capture keeps from the game")
        local back=w.until_true(function() return w.phase()=="skateboard" end)
        if not back then w.timeline(60) end
        check(back and w.stock==100 and w.mounts==1,"back on the board")
        check(w.entry:next_start_state()==100,"and the next ride starts there")
        w.tick(3)
        check(w.mask==Y_BIT,"so Y is hidden there")
        w.hud_log={}
        check(w.press_y(100) and w.stock==100,"Y, which the game did not see")
        local told=false
        rode=w.until_true(function()
            if w.phase()=="stepping_off" and w.entry:help_line()=="Stepping off the board for the bike: stand still and don't press Y." then told=true end
            return w.phase()=="riding"
        end)
        if not rode then w.timeline(60) end
        check(rode and w.mounts==2 and w.entry:status().attempts_used==2,"rides again, the Entry's own Y stepping off")
        check(told,"and the HUD said not to press Y while the rider stepped off")
        check(hud_until_ride(w,STEPPING,"later ride on the board")>=18,"from the press on, the guard first")
    end)
    case(function() -- A first Y pressed while walking: the Entry waits for the rider to stop with Y kept, and asks no second Mount.
        -- The wait for rest (bmx_playable_entry.lua rest_step) after t742 (2026-11-26), where a Mount pressed at 4.7 m/s
        -- was refused and had to be pressed again.
        for _,stops in {true,false} do
            local w=chain(check)
            w.tick(3);w.speed=4.7;w.pad.left_y=1;w.tick()
            check(w.press_y(100),"Y while walking")
            check(w.until_true(function() return w.mounts==1 end,40) and w.phase()=="preparing","the guard asks for the bike once")
            local kept=true
            for _=1,30 do w.tick();kept=kept and w.mask==Y_BIT and w.entry:status().hold_state==504 end
            check(kept and w.phase()=="preparing" and w.said("Mount waits for the rider to stop")==1,
                "the Entry waits, Y kept and the hold at 504 throughout")
            if stops then
                w.speed=0;w.pad.left_y=0
                local rode=w.until_true(function() return w.phase()=="riding" end)
                if not rode then w.timeline(60) end
                check(rode and w.mounts==1 and w.said("Rider at rest ")==1,"once still the bike comes, from the one Y")
            else
                local refused=w.until_true(function() return w.phase()~="preparing" end,400)
                check(refused and w.phase()=="preflight_refused" and w.mounts==1 and w.mask==Y_BIT
                    and w.said("told: Stand still while the bike gets ready. Press Y again.")==1,
                    "still walking at the bound: today's bike mode words, Y kept, no second Mount: "..w.phase())
                w.tick(30);check(w.mounts==1,"and nothing presses it again")
            end
        end
    end)
    case(function() -- A second Y while the later ride's step-off waits is kept from the game, and the ride goes on.
        local w=chain(check)
        w.first_ride_and_back()
        w.press_y(100)
        check(w.until_true(function() return w.phase()=="stepping_off" end,40),"the Mount starts")
        w.tick(5)
        check(w.mask==Y_BIT and w.entry:status().hold_state==100,"Y still hidden while the step-off waits for released controls")
        -- The player saw nothing happen and pressed Y again, twice.
        check(w.press_y(100)==false and w.stock==100,"a second Y, which the game did not see")
        w.tick(5)
        check(w.press_y(60)==false and w.stock==100,"and a third")
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end)
        if not rode then w.timeline(80) end
        check(w.phase()=="riding" and not w.saw("blocked") and w.mounts==2 and w.entry:status().attempts_used==2,
            "the ride goes on: "..table.concat(w.phases,","))
        check(w.saw("preparing") and w.saw("surveying"),"through the step-off and the survey")
    end)
    case(function() -- The step-off's quiet passes and Y goes back, then the quiet breaks before the hand-over: Y is kept again.
        -- Until the second review of 1827ac54 the step-off then went on waiting for Y with it given back, all through the
        -- new quiet (600 ms then), and a Y there stepped the rider off and ended the attempt ('Attempt two lost its stock100
        -- baseline before admission').
        local away={stick=function(w,on) w.pad.left_x=on and .6 or 0 end,
            menu=function(w,on) w.game_menu=on end,
            focus=function(w,on) w.focused=not on end,
            overlay=function(w,on) w.interface_open=on end}
        for how,set in pairs(away) do
            local w=chain(check)
            w.first_ride_and_back()
            w.press_y(100)
            check(w.until_true(function() return w.entry:status().hold_waiting end,200),"the quiet passes: "..how)
            check(w.phase()=="stepping_off" and w.mask==0 and w.pulse==nil and w.entry:status().hold_state==nil,
                "and the step-off waits for Y, given back: "..how)
            -- On the very next tick, before the hand-over.
            set(w,true);w.tick()
            local s=w.entry:status()
            check(s.phase=="stepping_off" and w.pulse==nil and not s.hold_waiting and s.hold_state==100,
                "the step-off waits for a new quiet, no longer for Y: "..how)
            set(w,false);w.tick()
            check(w.mask==Y_BIT,"so Y is kept from the game again: "..how)
            check(w.press_y(100)==false and w.stock==100,"a further Y, which the game did not see: "..how)
            local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end)
            if not rode then w.timeline(80) end
            check(w.phase()=="riding" and not w.saw("blocked") and w.mounts==2 and w.entry:status().attempts_used==2,
                "the ride starts: "..how..": "..table.concat(w.phases,","))
        end
    end)
    case(function() -- The same at the mount's request: a menu that opens there, then closes, leaves it to ask at once.
        local w=chain(check)
        w.tick(3);w.press_y(100)
        check(w.until_true(function() return w.entry:status().hold_waiting end,400),"the mount's request waits for Y")
        check(w.phase()=="awaiting_mount" and w.mask==0,"given back")
        w.game_menu=true;w.tick(10)
        local s=w.entry:status()
        check(s.phase=="awaiting_mount" and not s.hold_waiting and s.hold_state==504 and w.mask==0 and w.handle==nil,
            "with a menu open it waits for the menu, not for Y, and Y stays the game's while the menu is up")
        w.game_menu=false;w.tick()
        check(w.phase()=="mounting" and w.mask==0,"closed, the request goes on the same tick, with Y the game's")
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end)
        check(rode and w.phase()=="riding" and w.mounts==1,"and the bike comes: "..table.concat(w.phases,","))
    end)
    case(function() -- The HUD at the mount's request: a wait for the kept button names no menu, a menu that opens does.
        -- t741, t743 and t748 (2026-11-26) showed 'Close menus' there for about 0.8 s with no menu open.
        local w=chain(check)
        w.tick(3);w.press_y(100)
        check(w.until_true(function() return w.entry:status().hold_waiting end,400),"the mount's request waits for Y")
        check(w.phase()=="awaiting_mount" and w.entry:help_line()=="Let go of the controls to get on the bike.",
            "the wait for the kept button says only to let go: "..tostring(w.entry:help_line()))
        w.game_menu=true;w.tick()
        check(w.phase()=="awaiting_mount" and not w.entry:status().hold_waiting
            and w.entry:help_line()=="Close menus and let go of the controls.",
            "a menu open: the line names the menu: "..tostring(w.entry:help_line()))
        -- Y is already up (press_y let it go), so closing the menu goes straight on.
        w.game_menu=false;w.tick()
        check(w.phase()=="mounting","closed, the request goes on")
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end)
        check(rode and w.phase()=="riding" and w.mounts==1,"and the bike comes: "..table.concat(w.phases,","))
    end)
    case(function() -- A second Y while the first ride gets ready is kept from the game as well.
        local w=chain(check)
        w.tick(3);w.press_y(100)
        check(w.until_true(function() local p=w.phase();return p=="preparing" or p=="surveying" end,40),"the Mount starts")
        check(w.mask==Y_BIT and w.entry:status().hold_state==504,"Y still hidden")
        check(w.press_y(100)==false and w.stock==504,"a second Y, which the game did not see")
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="preflight_refused" or w.phase()=="blocked" end)
        if not rode then w.timeline(60) end
        check(w.phase()=="riding" and w.mounts==1,"the ride goes on: "..table.concat(w.phases,","))
    end)
    case(function() -- LB + A with Y held under the mask: the Entry waits for Y to come back before it asks for the bike.
        local w=chain(check)
        w.tick(3)
        check(w.mask==Y_BIT,"Y hidden on foot before the first ride")
        -- The player holds Y, nothing happens, so they hold LB and press A too.
        w.pad.buttons.y=true;w.y:press();w.tick(2)
        w.y:drop_press();check(w.entry:mount(),"LB + A")
        check(w.until_true(function() return w.entry:status().hold_waiting end,200),"the Mount gets ready and waits")
        local s=w.entry:status()
        check(s.phase=="awaiting_mount" and s.hold_state==nil and w.mask==Y_BIT,"at the request, with Y still down and hidden")
        w.tick(120)
        check(w.phase()=="awaiting_mount" and w.handle==nil and w.manager:status().phase=="idle","nothing asked of the game for 2 s")
        w.pad.buttons.y=false
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end)
        if not rode then w.timeline(60) end
        check(w.phase()=="riding" and w.stock==504,"Y let go: given back, then the bike")
    end)
    case(function() -- The same held Y: all through the wait the HUD asks only to let go, since no menu is open.
        local w=chain(check)
        w.tick(3)
        w.pad.buttons.y=true;w.y:press();w.tick(2)
        w.y:drop_press();check(w.entry:mount(),"LB + A")
        check(w.until_true(function() return w.entry:status().hold_waiting end,200),"the Mount gets ready and waits")
        for i=1,120 do
            w.tick()
            check(w.phase()=="awaiting_mount" and w.entry:help_line()=="Let go of the controls to get on the bike.",
                "the held wait's line at tick "..i..": "..tostring(w.entry:help_line()))
        end
        w.pad.buttons.y=false
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end)
        check(rode and w.phase()=="riding","Y let go: the bike")
    end)
    case(function() -- The Entry's hold on its own: the mount's request and the step-off's Y wait for it, nothing else.
        local w=Chain.new()
        w.holding=false
        check(w.entry:set_input_hold(function() return w.holding end) and not w.entry:set_input_hold(5),"a function or nil")
        local states={}
        local function note() local h=w.entry:status().hold_state;states[w.entry:status().phase]=h or false end
        w.holding=true
        check(w.entry:mount(),"Mount")
        for _=1,200 do w.tick();note();if w.entry:status().hold_waiting then break end end
        check(states.preparing==504 or states.surveying==504,"on foot while it gets ready")
        w.tick(120)
        local s=w.entry:status()
        check(s.phase=="awaiting_mount" and s.hold_waiting and s.hold_state==nil and w.manager:status().phase=="idle"
            and w.handle==nil,"held, the mount is not asked for, and the hold state is let go")
        w.holding=false
        check(w.until_phase("riding"),"let go, it rides")
        check(w.entry:status().hold_state==nil and not w.entry:status().hold_waiting,"no hold state riding")
        w.ride_ms(500);w.entry:return_to_skateboard()
        check(w.until_phase("skateboard"),"back on the board")
        check(w.entry:status().hold_state==nil,"none idle")
        w.holding=true
        check(w.entry:mount(),"Mount from the board")
        w.tick()
        check(w.entry:status().phase=="stepping_off" and w.entry:status().hold_state==100,"on the board before the step-off")
        for _=1,200 do w.tick();if w.entry:status().hold_waiting then break end end
        w.tick(120)
        s=w.entry:status()
        check(s.phase=="stepping_off" and s.hold_waiting and w.pulse==nil and w.stock==100
            and w.manager:status().phase=="done","held, the step-off's Y is not asked for")
        w.holding=false
        check(w.until_phase("riding") and w.entry:status().attempts_used==2,"let go, it steps off and rides")
        check(w.entry:set_input_hold(nil),"the hold can be taken away")
    end)
    case(function() -- A fall's own remount keeps Y from the game only where it costs the step-off nothing.
        local w=chain(check)
        w.tick(3);w.press_y(100)
        check(w.until_true(function() return w.phase()=="riding" end),"rode")
        w.ride_ms(500);w.phases={}
        w.tilt_stop(59.7)
        local rode=w.until_true(function() local s=w.entry:status();return s.phase=="riding" and s.attempts_used==2 end)
        if not rode then w.timeline(80) end
        check(rode,"the fall gets back on: "..table.concat(w.phases,","))
        check(w.saw("returning") and w.saw("stepping_off"),"through a Return and a step-off")
    end)
    case(function() -- A fall's own remount that finds the rider on foot is never told not to press Y, then asks for it.
        local STEPPING="Stepping off the board for the bike: stand still and don't press Y."
        local Y_LINE="Press Y for your skateboard, then let go of the controls."
        local w=chain(check)
        w.tick(3);w.press_y(100)
        check(w.until_true(function() return w.phase()=="riding" end),"rode")
        w.ride_ms(500);w.tilt_stop(59.7)
        check(w.until_true(function() return w.phase()=="stepping_off" end),"the remount's step-off")
        -- The game has put the rider down on foot rather than on the board.
        w.stock,w.ragdoll=504,true
        check(w.until_true(function() return w.entry:help_line()=="Press A to get up." end,400),"down: "..tostring(w.entry:help_line()))
        check(w.mask==0,"Y the game's, which the rider will need")
        w.ragdoll=false
        local stood,said,asked=w.now,{},nil
        for _=1,100 do
            w.tick()
            local line=w.entry:help_line()
            said[line]=true
            if line==Y_LINE then asked=w.now;break end
        end
        check(not said[STEPPING],"standing on foot, the HUD never says not to press Y")
        check(said["Getting back on the bike."],"it says what is under way")
        check(asked and asked-stood>=1000 and w.mask==0,"then, a second on, asks for Y, which the game has")
        check(w.press_y(100)==false and w.stock==100,"the game's Y brings out the board")
        local told=false
        local rode=w.until_true(function()
            if w.phase()=="stepping_off" and w.entry:help_line()==STEPPING then told=true end
            return w.phase()=="riding" or w.phase()=="blocked"
        end)
        if not rode then w.timeline(80) end
        check(w.phase()=="riding" and w.entry:status().attempts_used==2,"the remount goes on: "..table.concat(w.phases,","))
        check(told,"on the board the step-off's own line comes back")
    end)
    case(function() -- A pad the mask does not cover: the press is dropped and told, and the next Y waits for the board.
        local w=chain(check)
        w.first_ride_and_back()
        w.leaky=true
        check(w.press_y(100),"Y, which the game takes anyway")
        w.tick(10)
        check(w.stock==504 and w.y:notice()==LEAK and w.mounts==1,"stepped off, dropped and told: "..tostring(w.y:notice()))
        check(w.mask==0,"on foot, Y is the game's")
        w.hud_log={}
        check(w.press_y(100),"Y again, as the HUD says")
        local rode=w.until_true(function() return w.phase()=="riding" end)
        if not rode then w.timeline(60) end
        check(rode and w.mounts==2 and w.entry:status().attempts_used==2,"the game brought the board, then the bike came")
        -- The leak's word was still fresh, and it asked for Y while the game brought the board out.
        check(hud_until_ride(w,BOARD_OUT,"after the leak")>=18,"the press's own line, not the leak's")
    end)
    case(function() -- The first ride from the board: the game's Y steps the rider off, then the bike comes.
        local w=chain(check,{stock=100})
        w.tick(3)
        check(w.entry:next_start_state()==504 and w.mask==0,"on the board before the first ride, Y is the game's")
        check(w.press_y(100),"Y")
        local rode=w.until_true(function() return w.phase()=="riding" end)
        if not rode then w.timeline(60) end
        check(rode and w.mounts==1 and w.stock==504,"stepped off, then rode")
        check(w.mask_calls==2,"Y hidden only while the bike got ready on foot: "..w.mask_calls)
    end)
    case(function() -- The first ride from the board on the HUD: while the game's Y steps the rider off, it says not to press Y.
        -- Until then Entry was still idle and its line blank, and a second Y the game saw put the rider back on the
        -- board, and the press was dropped 6 s later with no word.
        local w=chain(check,{stock=100})
        w.tick(3)
        check(w.hud()==nil,"before a press the HUD has no line")
        w.hud_log={}
        check(w.press_y(100),"Y")
        check(w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end),"the ride")
        local waited=hud_until_ride(w,STEPPING,"first ride from the board")
        check(waited>=40 and w.stock==504 and w.mounts==1,"the press waited for the rider for "..waited.." ticks, then rode")
        -- The game did not act on this Y (it can ignore one, as when the rider is rolling): after 6 s the HUD says so.
        local x=chain(check,{stock=100})
        x.tick(3);x.hud_log={}
        x.pad.buttons.y=true
        check(x.y:press() and x.y:status().pending=="arrive","Y, which the game drops")
        x.tick(7);x.pad.buttons.y=false
        check(x.until_true(function() return x.y:status().pending==nil end,400),"the press runs out")
        local waited_ms=x.hud_log[#x.hud_log].now-x.hud_log[1].now
        for _,row in x.hud_log do
            if row.pending then check(row.line==STEPPING,"the press's own line while it waits: "..tostring(row.line)) end
        end
        check(waited_ms>=5950 and x.stock==100 and x.mounts==0,"6 s on the board, no Mount: "..waited_ms)
        local after=after_press(x)
        check(#after==1 and after[1].line==NO_BIKE,"then told: "..tostring(after[1] and after[1].line))
        x.tick(245)
        check(x.hud()==NO_BIKE,"for a few seconds")
        x.tick(10)
        check(x.hud()==nil,"then the HUD is Entry's again")
        check(x.press_y(100) and x.until_true(function() return x.phase()=="riding" end),"and a further Y rides")
    end)
    case(function() -- A later ride refused by the ground waits on foot, and Y there retries it.
        local w=chain(check)
        w.first_ride_and_back()
        local flat=w.R.world.probe
        w.R.world.probe=function(from,to)
            if from.y-to.y>1 then return {status="hit",position=vector.create(from.x,from.x*.5,from.z)} end
            return {status="clear"}
        end
        w.press_y(100)
        local refused=w.until_true(function() local p=w.phase();return p=="preflight_refused" or p=="blocked" end)
        if not refused then w.timeline(60) end
        check(refused and w.phase()=="preflight_refused" and w.stock==504,"refused on a hill, on foot: "..w.phase())
        check(w.entry:next_start_state()==504,"a retry starts on foot")
        w.tick(3)
        check(w.mask==Y_BIT,"so Y is hidden there")
        w.R.world.probe=flat
        check(w.press_y(100) and w.stock==504,"Y on flat ground")
        check(w.until_true(function() return w.phase()=="preparing" end,40),"the retry starts")
        w.tick(5)
        check(w.press_y(100)==false and w.stock==504,"a second Y during the retry's wait, which the game did not see")
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end)
        if not rode then w.timeline(60) end
        check(w.phase()=="riding" and w.mounts==3 and w.entry:status().attempts_used==2,"the retry rides: "..w.phase())
    end)
    -- A later ride blocked with the rider on foot: the step-off's wait sees the rider off the board, as after a Y from a
    -- pad the mask does not cover. The next ride starts on the board, so Y there waits for the game's Y to bring it out.
    local function blocked_on_foot()
        local w=chain(check)
        w.first_ride_and_back()
        w.press_y(100)
        check(w.until_true(function() return w.phase()=="stepping_off" end,40),"the Mount starts")
        w.leaky=true;w.press_y(100);w.leaky=false
        check(w.until_true(function() return w.phase()=="blocked" end,100) and w.stock==504,"blocked, on foot: "..w.phase())
        w.tick(5)
        check(w.entry:next_start_state()==100 and w.mask==0,"the next ride starts on the board, so Y is the game's")
        return w
    end
    case(function() -- A blocked later ride from on foot: while the game's Y brings out the board, the HUD says not to press Y.
        -- Until then the blocked line stayed up, "That didn't finish. Press Y to ride again.", and a second Y the game
        -- saw put the board away again.
        local w=blocked_on_foot()
        check(w.hud()=="That didn't finish. Press Y to ride again.","the blocked line: "..tostring(w.hud()))
        w.hud_log={}
        check(w.press_y(100) and w.stock==100,"Y, and the game brings out the board")
        check(w.until_true(function() return w.phase()=="riding" end,1500),"the ride: "..table.concat(w.phases,","))
        local waited=hud_until_ride(w,BOARD_OUT,"blocked later ride from on foot")
        check(waited>=18 and w.saw("stepping_off") and w.entry:status().attempts_used==2,"waited "..waited.." ticks, then stepped off and rode")
        -- LB + A first, which asks for Y on the HUD: "Press Y to ride again." Once the bike is on its way that word is
        -- stale, and up for its 4 s it asked for Y while the step-off's own Y went out.
        local l=blocked_on_foot()
        l.y:drop_press()
        check(l.entry:mount()==false and l.hud()=="Press Y to ride again." and l.phase()=="blocked","LB + A, told to press Y")
        l.hud_log={}
        check(l.press_y(100) and l.stock==100,"so Y, and the game brings out the board")
        check(l.until_true(function() return l.phase()=="riding" end,1500),"the ride: "..table.concat(l.phases,","))
        check(hud_until_ride(l,BOARD_OUT,"LB + A, then Y")>=18,"the press waited for the board")
        local started=after_press(l)[1]
        check(started and started.phase=="stepping_off" and started.now-l.hud_log[1].now<3000,
            "and the Mount started well inside the old word's 4 s")
        -- The game did not act on this Y: after 6 s the HUD says so, then the blocked line comes back.
        local x=blocked_on_foot()
        x.hud_log={}
        x.pad.buttons.y=true
        check(x.y:press() and x.y:status().pending=="arrive","Y, which the game drops")
        x.tick(7);x.pad.buttons.y=false
        check(x.until_true(function() return x.y:status().pending==nil end,400),"the press runs out")
        for _,row in x.hud_log do
            if row.pending then check(row.line==BOARD_OUT,"the press's own line while it waits: "..tostring(row.line)) end
        end
        check(x.hud_log[#x.hud_log].now-x.hud_log[1].now>=5950 and x.stock==504 and x.phase()=="blocked","6 s on foot")
        check(#after_press(x)==1 and x.hud()==NO_BIKE,"then told: "..tostring(x.hud()))
        x.tick(245)
        check(x.hud()==NO_BIKE,"for a few seconds")
        x.tick(10)
        check(x.hud()=="That didn't finish. Press Y to ride again.","then the blocked line again: "..tostring(x.hud()))
        check(x.press_y(100) and x.until_true(function() return x.phase()=="riding" end,1500),"and a further Y rides")
    end)
    case(function() -- A blocked later ride from on foot, Y, and the rider goes down while the game's Y brings out the board.
        -- Until the round-3 verification the press kept waiting: its line hid Entry's "Press A to get up.", and at 6 s
        -- the HUD told a rider still lying there that the bike didn't come and to press Y, which does nothing for them.
        local w=blocked_on_foot()
        w.hud_log={}
        check(w.press_y(100) and w.stock==100 and w.y:status().pending=="arrive","Y, and the game brings out the board")
        w.tick(5)
        check(w.hud()==BOARD_OUT,"the press's line while it waits")
        -- A bail: on foot, with the ragdoll set.
        w.stock,w.ragdoll=504,true;w.tick()
        check(w.y:status().pending==nil and w.y:notice()==nil,"the press ends at once, with no word")
        check(w.until_true(function() return w.hud()=="Press A to get up." end,30),"the HUD is Entry's: "..tostring(w.hud()))
        local from=#w.hud_log
        w.tick(500)
        local bad=nil
        for i=from,#w.hud_log do if w.hud_log[i].line~="Press A to get up." then bad=bad or tostring(w.hud_log[i].line) end end
        check(bad==nil,"8 s down, past the press's 6 s, the HUD only says to get up: "..tostring(bad))
        local said=false
        for _,row in w.hud_log do if row.line==NO_BIKE then said=true end end
        check(not said,"and never that the bike didn't come")
        check(w.mask==0 and w.phase()=="blocked" and w.mounts==2,"Y the game's, nothing asked of Entry")
        w.ragdoll=false;w.tick(20)
        check(w.hud()=="That didn't finish. Press Y to ride again.","up again, the blocked line: "..tostring(w.hud()))
        check(w.press_y(100) and w.until_true(function() return w.phase()=="riding" end,1500),"and a further Y rides")
    end)
    case(function() -- A second Y while the game's own Y is under way: the game undoes it, and the HUD says so at once.
        -- Until the round-3 verification the HUD said for the rest of the 6 s that the board was coming out, or the
        -- step-off was under way, with the rider back where they began.
        local w=blocked_on_foot()
        check(w.press_y(100) and w.stock==100,"Y, and the game brings out the board")
        w.tick(5)
        check(w.y:status().pending=="arrive" and w.hud()==BOARD_OUT,"the press waits for the rider to stand still")
        check(w.press_y(100)==false and w.stock==504,"a second Y, which the game takes: the board is put away")
        check(w.y:status().pending==nil and w.hud()==SECOND_Y and w.mounts==2,"the press ended at once, and told: "..tostring(w.hud()))
        local told_at=w.now
        check(w.until_true(function() return w.hud()~=SECOND_Y end,400),"the word goes")
        check(w.now-told_at>=3900 and w.hud()=="That didn't finish. Press Y to ride again.",
            "after its 4 s, the blocked line again: "..tostring(w.hud()))
        check(w.press_y(100) and w.until_true(function() return w.phase()=="riding" end,1500),"and a further Y rides")
        -- The first ride from the board: the game's Y steps the rider off, and a second puts them back on.
        local x=chain(check,{stock=100})
        x.tick(3)
        check(x.press_y(100) and x.stock==504 and x.y:status().pending=="arrive","Y, and the game steps the rider off")
        x.tick(5)
        check(x.press_y(100)==false and x.stock==100,"a second Y puts them back on the board")
        check(x.y:status().pending==nil and x.hud()==SECOND_Y and x.mounts==0,"the press ended, and told: "..tostring(x.hud()))
        x.tick(260)
        check(x.press_y(100) and x.until_true(function() return x.phase()=="riding" end),"and a further Y rides")
    end)
    case(function() -- The bike didn't come, then LB + A: the HUD is Entry's step-off line at once, not the old word.
        -- Until the round-3 verification the word stayed up for its 4 s, over Entry's line, asking for Y while the mod's
        -- own step-off ran.
        local w=blocked_on_foot()
        check(w.press_y(100) and w.stock==100,"Y, and the game brings out the board")
        -- The rider keeps the stick pushed, so the press never sees them still.
        w.pad.left_x=.6
        check(w.until_true(function() return w.y:status().pending==nil end,400),"the press runs out")
        check(w.hud()==NO_BIKE,"told: "..tostring(w.hud()))
        w.pad.left_x=0;w.tick(2)
        -- LB + A as main.lua hands it on: the button's press is dropped first.
        w.y:drop_press()
        check(w.entry:mount(),"LB + A on the board")
        check(w.hud()==STEPPING,"the HUD is Entry's step-off line at once: "..tostring(w.hud()))
        w.hud_log={}
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500)
        local said=false
        for _,row in w.hud_log do if row.line==NO_BIKE then said=true end end
        check(rode and w.phase()=="riding" and not said,"and it rides, the old word never back: "..table.concat(w.phases,","))
    end)
    case(function() -- A word for a press that did not bring the bike, then a bail: the HUD is Entry's, and the word never comes back.
        -- Until the round-4 verification the word stayed up for the rest of its 4 s, over Entry's "Press A to get up.",
        -- asking a rider lying on the ground to stand still and press Y, which press() refuses for them.
        local BLOCKED="That didn't finish. Press Y to ride again."
        -- down: Entry's line while the rider is down, up: once they are up again.
        local function bail_after(w,word,ms,down,up,name)
            check(w.hud()==word,"told: "..name..": "..tostring(w.hud()))
            local told_at=w.now
            w.tick(math.ceil(ms/16))
            check(w.hud()==word,"still up "..ms.." ms on: "..name)
            -- A bail: on foot, with the ragdoll set.
            w.hud_log={}
            w.stock,w.ragdoll=504,true;w.tick()
            check(w.y:notice()==nil,"the bail clears it on the same tick: "..name)
            check(w.until_true(function() return w.hud()==down end,16),
                "Entry's line within its 250 ms down read: "..name..": "..tostring(w.hud()))
            local from=#w.hud_log
            w.tick(300)
            check(w.now-told_at>4000,"down past the word's 4 s: "..name)
            local bad=nil
            for i=from,#w.hud_log do if w.hud_log[i].line~=down then bad=bad or tostring(w.hud_log[i].line) end end
            check(bad==nil,"while down, only Entry's line: "..name..": "..tostring(bad))
            local said=false
            for _,row in w.hud_log do if row.line==word then said=true end end
            check(not said,"and never the word again: "..name)
            w.pad.left_x=0;w.ragdoll=false;w.tick(20)
            check(w.hud()==up,"up again, Entry's line: "..name..": "..tostring(w.hud()))
            check(w.press_y(100) and w.until_true(function() return w.phase()=="riding" end,1500),"and a further Y rides: "..name)
        end
        -- Blocked on foot, Y, and the rider skates the board out with the stick pushed, so the quiet never passes.
        local w=blocked_on_foot()
        check(w.press_y(100) and w.stock==100,"Y, and the game brings out the board")
        w.pad.left_x=.6
        check(w.until_true(function() return w.y:status().pending==nil end,400),"the press runs out")
        bail_after(w,NO_BIKE,480,"Press A to get up.",BLOCKED,"the bike didn't come")
        -- Blocked on foot, Y, then a second Y the game takes: the board is put away.
        local x=blocked_on_foot()
        check(x.press_y(100) and x.stock==100,"Y, and the game brings out the board")
        x.tick(5)
        check(x.press_y(100)==false and x.stock==504,"a second Y, which the game takes")
        bail_after(x,SECOND_Y,370,"Press A to get up.",BLOCKED,"a second Y")
        -- On the board after a ride, a pad the mask does not cover: the game steps the rider off. Entry is on the board
        -- (skateboard) and has no line of its own there, so the HUD is blank down and up.
        local l=chain(check)
        l.first_ride_and_back()
        l.leaky=true
        check(l.press_y(100),"Y, which the game takes anyway")
        l.leaky=false;l.tick(10)
        check(l.stock==504 and l.phase()=="skateboard","stepped off, on the board's phase")
        bail_after(l,LEAK,400,nil,nil,"the game got the Y")
    end)
    case(function() -- A direct-on-foot policy can change its next start after a native Y leak.
        local w=on({state=504,start=504})
        w.pad.buttons.y=true;check(w.y:press(),"direct on-foot Y is latched")
        w.state=100;w.start=100;w.tick()
        check(w.y:status().pending==nil and w.y:notice()==LEAK and w.mounts==0,
            "a changed next-start never silently retargets a held Y to boarding")
        w.pad.buttons.y=false;w.tick()
        check(w.mask==0,"the next Y can finish the native switch to the original target")
        check(w.press(100),"retry follows the original target")
        w.state=504;w.start=504;w.tick(50)
        check(w.mounts==1 and w.y:status().pending==nil,"the native retry mounts once, without alternating targets")
    end)
    case(function() -- The real later-session path starts on foot without taking out the board.
        local w=chain(check,{onfoot=true})
        w.first_ride_and_back()
        w.stock=504;w.tick(3)
        check(w.entry:next_start_state()==504 and w.mask==Y_BIT,"later on foot, Y is kept for the bike")
        local pulses=w.pulse_n
        check(w.press_y(100),"direct later Y")
        check(w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500),"direct preparation completes")
        check(w.phase()=="riding" and w.mounts==2 and w.stock==504 and w.pulse_n==pulses,
            "later on-foot ride makes no equipment request: "..w.phase())
    end)
    case(function() -- t12 in bike mode: shoved as the bike gets ready on foot, then down, and Y pressed lying there.
        -- In t12 (2026-11-14, with LB + A) a rider run over after a stopped mount pressed Mount lying on the road and
        -- was told the bike was stuck and to restart the game. In bike mode Y is that Mount. What Y does to the mask
        -- is as it was before the wording changed: a rider who is down or in the air there has Y back with the game,
        -- and one standing again has it kept for the bike.
        local GET_UP="Press A to get up, then press Y."
        local STAND="Stand still on the ground with menus closed, then press Y."
        local MOVED="Stand still while the bike gets ready. Press Y again."
        local STUCK="The bike is stuck: restart the game to ride again."
        local w=chain(check,{onfoot=true})
        w.first_ride_and_back()
        local at=vector.create(0,.5,0)
        w.R.skater.get=function() return {airborne=w.airborne,position=at,heading=0} end
        w.stock=504;w.tick(3)
        check(w.entry:next_start_state()==504 and w.mask==Y_BIT,"later on foot, Y is kept for the bike")
        check(w.press_y(100),"Y on foot")
        check(w.until_true(function() return w.phase()=="stepping_off" end,60),"the Mount starts: "..w.phase())
        at=vector.create(.6,.5,0);w.tick()
        check(w.phase()=="blocked" and w.hud()==MOVED,"shoved, the mount stops: "..w.phase().." "..tostring(w.hud()))
        local used,mounts=w.entry:status().attempts_used,w.mounts
        -- Run over: down on foot, as a bail reads.
        w.ragdoll=true;w.tick(2)
        check(w.mask==0 and w.entry:next_start_state()==nil,"down, no ride can start and Y is the game's")
        w.tick(300)
        check(w.hud()=="Press A to get up.","the HUD says to get up: "..tostring(w.hud()))
        -- Y lying there. The game has it too, and does nothing with it for a rider who is down.
        local function y_ignored_by_game()
            w.pad.buttons.y=true
            local out=w.y:press()
            w.tick(7);w.pad.buttons.y=false;w.tick()
            return out
        end
        check(y_ignored_by_game()==true and w.mounts==mounts+1,"Y asks the Entry, which says why no ride can start")
        check(w.hud()==GET_UP,"to get up first, and then Y: "..tostring(w.hud()))
        check(w.hud()~=STUCK and w.y:status().pending==nil and w.mask==0 and w.phase()=="blocked"
            and w.entry:status().attempts_used==used,"and nothing else changes")
        w.tick(300)
        check(w.hud()=="Press A to get up." and w.mask==0,"then the HUD's own line again, Y still the game's")
        -- Up, and off the ground for a moment: the same press says where to be.
        w.ragdoll=false;w.airborne=true;w.tick(20)
        check(w.mask==0 and w.entry:next_start_state()==nil,"in the air, no ride can start and Y is the game's")
        check(y_ignored_by_game()==true and w.hud()==STAND,"Y in the air says to stand on the ground: "..tostring(w.hud()))
        check(w.phase()=="blocked" and w.entry:status().attempts_used==used,"and nothing else changes")
        w.airborne=false;w.tick(20)
        check(w.mask==Y_BIT and w.entry:next_start_state()==504,"standing again, Y is kept for the bike")
        local pulses=w.pulse_n
        check(w.press_y(100) and w.until_true(function() return w.phase()=="riding" end,1500),"Y, and the mount goes: "..w.phase())
        check(w.phase()=="riding" and w.stock==504 and w.pulse_n==pulses and w.entry:status().attempts_used==used+1,
            "it rides from where the rider stands, with no board: "..w.phase().." "..tostring(w.entry:status().detail))
    end)
    case(function() -- A real native-pad leak keeps the original target for the next Y.
        local w=chain(check,{onfoot=true})
        w.first_ride_and_back();w.leaky=true
        check(w.press_y(100),"native pad gets Y too");w.tick(10)
        check(w.stock==504 and w.y:notice()==LEAK and w.mask==0,"leak is explained and native Y remains available")
        check(w.press_y(100),"next Y can finish the native board transition")
        check(w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500),"retry completes")
        check(w.phase()=="riding" and w.mounts==2,"one retry rides through the guarded board path: "..w.phase())
    end)
    -- The same help selection as Main, with real Entry, facade, Core and Source. Only the SDK's refusal and receipt
    -- are constructed. A reservation still returns its cleanup handle, so cleanup must finish through the ordinary path.
    local BLOCKED_MOUNT="Mounting was blocked. Stop other movement tools, then restart the game to try again."
    local function refused_follow(options)
        options=options or {}
        local w=chain(check)
        local P=w.R.world.physics
        local reserve,read,stop,ack,release=P.reserve_follow,P.read_follow,P.stop_follow,P.acknowledge_follow,P.release
        local calls={reserve=0,publish=0,stop=0,ack=0,release=0}
        P.reserve_follow=function(body,attachment)
            calls.reserve+=1
            local handle,why=reserve(body,attachment)
            assert(handle~=nil and why==nil,"fixture first reserves its exact cleanup handle")
            if options.publish_refused then return handle,nil end
            return handle,options.reason or "motion_owned"
        end
        P.publish_follow=function(handle)
            assert(handle==w.follow,"the attempted publication keeps the same handle")
            calls.publish+=1
            return false,"motion_owned"
        end
        P.read_follow=function(handle)
            assert(handle==w.follow,"cleanup reads the refused handle")
            if w.follow_stops==0 then return read(handle) end
            local row={phase="abandoned",reason=options.reason or "motion_owned",park_reason="unavailable",sequence="7",
                final_revision="0",final_native_epoch="0",returned_revision="0",pending={},in_flight=0,
                claim_known=false,orphaned=false,park_observed=false,native_retirement_known=false,terminal=true}
            if options.malformed=="in_flight" then row.in_flight=1
            elseif options.malformed=="missing_terminal" then row.terminal=nil end
            return row
        end
        P.stop_follow=function(handle) calls.stop+=1;return stop(handle) end
        P.acknowledge_follow=function(handle)
            calls.ack+=1
            if options.refuse_ack then return false end
            return ack(handle)
        end
        P.release=function(body) calls.release+=1;return release(body) end
        w.tick(3)
        check(w.press_y(100),"Y asks the existing Entry for one mount")
        return w,calls
    end
    case(function() -- A cleaned-up native mount refusal tells the rider why retrying needs a new game.
        local w,calls=refused_follow()
        check(w.until_true(function() return w.phase()=="spent" end),"ordinary cleanup and Return settle the refused mount")
        local s=w.manager:status()
        check(s.phase=="done" and s.bike_cleanup_complete==true and s.bike_authority==false
            and s.cleanup_pending==false and s.cleanup_unknown==false and s.reserve_attempted==true
            and s.publish_attempted==false and s.published_seen==false,
            "the help is shown only after a refusal that never published is fully clean")
        check(s.terminal_receipt.phase=="abandoned" and s.terminal_receipt.reason=="motion_owned"
            and s.terminal_receipt.terminal==true,"the reason comes from the validated terminal receipt")
        check(w.entry:status().attempts_used==1 and w.entry:status().attempt_limit==8,
            "a spent abandoned reservation cannot be retried even with numerical mounts left")
        check(w.y:notice()==nil and w.entry:help_line()==BLOCKED_MOUNT and w.hud()==BLOCKED_MOUNT,
            "Main's Y-notice then Entry-help selection shows the refusal instead of a waiting or generic retry line")
        check(calls.reserve==1 and calls.publish==0 and calls.stop==1 and calls.ack==1 and calls.release==1,
            "the same cleanup handle is stopped and ACKed and its unpublished body released exactly once")
        w.ragdoll=true;w.stock=504;w.tick(20)
        check(w.hud()=="Press A to get up.","a down rider still gets the get-up prompt before refusal advice")
        w.ragdoll=false;w.tick(20)
        check(w.hud()==BLOCKED_MOUNT,"standing up restores the terminal refusal advice")
        w.tick(300)
        check(w.hud()==BLOCKED_MOUNT and calls.reserve==1 and calls.publish==0 and calls.stop==1
            and calls.ack==1 and calls.release==1 and w.mounts==1,"displaying the refusal never retries or repeats cleanup")
    end)
    case(function() -- Other validated terminal reasons keep their existing help.
        local w,calls=refused_follow({reason="busy"})
        check(w.until_true(function() return w.phase()=="spent" end),"the other refusal is cleaned up normally")
        w.tick(300)
        check(w.hud()=="That didn't finish. Press Y to ride again." and w.hud()~=BLOCKED_MOUNT,
            "a different reason is not relabelled motion_owned")
        check(calls.reserve==1 and calls.publish==0 and calls.stop==1 and calls.ack==1 and calls.release==1,
            "unchanged cleanup also applies to the other refusal")
    end)
    case(function() -- An abandoned receipt is not permission to describe cleanup as finished before its ACK succeeds.
        local w,calls=refused_follow({refuse_ack=true})
        check(w.until_true(function() return calls.ack==1 end),"the normal cleanup reaches its ACK")
        w.tick(300)
        local s=w.manager:status()
        check(s.bike_cleanup_complete==false and s.cleanup_unknown==true and calls.release==0,
            "the failed ACK retains the original cleanup debt")
        check(w.hud()~=BLOCKED_MOUNT and calls.reserve==1 and calls.publish==0,
            "unfinished cleanup never shows the final refusal advice or retries")
    end)
    case(function() -- A failed publication is a different point in the lifecycle, even with the same terminal reason.
        local w,calls=refused_follow({publish_refused=true})
        check(w.until_true(function() return w.phase()=="spent" end),"publication refusal follows ordinary cleanup and Return")
        w.tick(300)
        local s=w.manager:status()
        check(s.bike_cleanup_complete==true and s.publish_attempted==true and s.published_seen==false
            and calls.publish==1,"the Core preserves that publication was attempted")
        check(w.hud()~=BLOCKED_MOUNT and calls.reserve==1 and calls.ack==1 and calls.release==1,
            "the new help is restricted to a reservation refusal before any publication attempt")
    end)
    case(function() -- Missing terminal evidence or in-flight work cannot become a clean terminal refusal.
        for _,malformed in {"missing_terminal","in_flight"} do
            local w,calls=refused_follow({malformed=malformed})
            check(w.until_true(function() return calls.stop==1 end),"the refused handle is stopped")
            w.tick(300)
            local s=w.manager:status()
            check(s.bike_cleanup_complete==false and calls.ack==0 and calls.release==0,
                "invalid terminal evidence retains cleanup: "..malformed)
            check(w.hud()~=BLOCKED_MOUNT and calls.reserve==1 and calls.publish==0,
                "no terminal help is inferred from malformed or in-flight evidence: "..malformed)
        end
    end)
    ---------------- The Mount chord's A with the real Entry ----------------
    -- The index in w.events of the first line containing text, after from.
    local function event_at(w,text,from)
        for i=(from or 0)+1,#w.events do if string.find(w.events[i],text,1,true) then return i end end
        return nil
    end
    case(function() -- Bike mode off, after a Return: the chord on the board keeps A from the game; one pulse, with nothing hidden.
        local w=chain(check,{bike_mode=false})
        w.chord_ride_and_back()
        local pulses,from=w.pulse_n,#w.events
        check(w.chord(240,240),"LB + A on the board")
        check(w.pushes==0,"the chord's A never reached the game: the board was not pushed")
        check(w.phase()=="stepping_off" and w.mask==A_BIT,"the step-off waits with A kept")
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500)
        if not rode then w.timeline(80) end
        check(w.phase()=="riding" and not w.saw("blocked") and w.entry:status().attempts_used==2,
            "it rides: "..table.concat(w.phases,","))
        check(w.pulse_n==pulses+1,"the step-off's Y asked for exactly once: "..(w.pulse_n-pulses))
        check(same(w.masks,{A_BIT,0}),"A kept, then given back once: "..table.concat(w.masks,","))
        local back,pulse=event_at(w,"mask 0",from),event_at(w,"requested",from)
        check(back~=nil and pulse~=nil and back<pulse,"given back before the pulse is asked for")
        check(w.said("Step-off asked for again")==0,"no second ask")
        check(w.said(KEPT_A)==1 and w.said(PRESSED_A)==1 and w.said(BACK_A)==1,"the three lines for the trial's log")
    end)
    case(function() -- LB and A on the same sample: the game has the A; nothing is hidden, and the step-off still rides.
        -- In the game the push can then roll the rider off the raised pavement, which the retry of f6de5b52 answers.
        local w=chain(check,{bike_mode=false})
        w.chord_ride_and_back()
        check(w.chord(0,240),"LB + A together")
        check(w.pushes==1 and w.mask_calls==0,"pushed, and A never hidden")
        check(w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500) and w.phase()=="riding",
            "rides: "..table.concat(w.phases,","))
        check(w.mask_calls==0,"nothing hidden all through")
        -- One frame of lead is enough.
        local x=chain(check,{bike_mode=false})
        x.chord_ride_and_back()
        check(x.chord(16,240) and x.pushes==0,"LB one tick ahead: not pushed")
        check(x.until_true(function() return x.phase()=="riding" or x.phase()=="blocked" end,1500) and x.phase()=="riding","rides")
    end)
    case(function() -- A second A while the step-off waits stays hidden; the quiet starts again, then one pulse.
        local w=chain(check,{bike_mode=false})
        w.chord_ride_and_back()
        local pulses=w.pulse_n
        w.chord(240,240);w.tick(8)
        check(w.phase()=="stepping_off" and w.mask==A_BIT,"waiting, A kept")
        w.tap_a(100)
        check(w.pushes==0 and w.mask==A_BIT and w.phase()=="stepping_off","a second A: hidden, still waiting")
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500)
        if not rode then w.timeline(80) end
        check(w.phase()=="riding" and w.pulse_n==pulses+1 and same(w.masks,{A_BIT,0}),
            "one pulse, one give-back: "..table.concat(w.masks,","))
        -- A stick pushed in the wait hands A back, and an A then is the game's.
        local x=chain(check,{bike_mode=false})
        x.chord_ride_and_back()
        x.chord(240,240);x.tick(8)
        x.pad.left_x=.6;x.tick(3)
        check(x.mask==0 and x.phase()=="stepping_off","the stick: A given back")
        x.tap_a(100);x.pad.left_x=0
        check(x.pushes==1,"so the player can push away")
        check(x.until_true(function() return x.phase()=="riding" or x.phase()=="blocked" end,1500) and x.phase()=="riding",
            "and, let go, the step-off still rides")
    end)
    case(function() -- Bike mode on with the chord after a Return: Y and A kept together, both given back for the pulse.
        local w=chain(check)
        w.first_ride_and_back()
        local pulses,calls=w.pulse_n,#w.masks
        check(w.chord(240,240) and w.pushes==0,"LB + A: not pushed")
        check(w.mask==Y_BIT+A_BIT,"both kept in the wait")
        local rode=w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500)
        if not rode then w.timeline(80) end
        check(w.phase()=="riding" and w.pulse_n==pulses+1,"rides, one pulse")
        local seen={}
        for i=calls+1,#w.masks do seen[#seen+1]=w.masks[i] end
        -- Then Y alone while the bike gets ready on foot, as bike mode did before.
        check(same(seen,{0x9000,0,Y_BIT,0}),"0x9000, then 0 for the pulse: "..table.concat(seen,","))
    end)
    case(function() -- A player who never holds LB, bike mode off: a ride, a Return, A on the board: no game_buttons call.
        local w=chain(check,{bike_mode=false})
        w.tick(3)
        check(w.entry:mount(),"the menu's Mount on foot")
        check(w.until_true(function() return w.phase()=="riding" end),"rode")
        w.ride_ms(500);w.entry:return_to_skateboard()
        check(w.until_true(function() return w.phase()=="skateboard" end),"back on the board")
        for _=1,5 do w.tap_a(100);w.tick(10) end
        check(w.pushes==5,"each A on the board is the game's push, as before")
        check(w.entry:mount(),"the menu's Mount on the board")
        check(w.until_true(function() return w.phase()=="riding" or w.phase()=="blocked" end,1500) and w.phase()=="riding","rides")
        check(w.mask_calls==0 and w.said("kept from the game")==0 and w.said("given back")==0,"never a game_buttons call, never a line about a kept button")
    end)
    ---------------- A board the game holds on a kerb (KERB in y_button.lua) ----------------
    -- t932 and t934 (2026-11-28): after a finished Return the board slid into a kerb and the game held it there, still,
    -- with Y kept from the game to the end of the launch. The game's own Y steps a rider off a held 403 (t918 to t940).
    local HELD_STEP="Your board is held on a kerb or ledge. Press Y to step off it."
    local HELD_GAME="Your board is held on a kerb or ledge. Y is the game's own here: try it to step off."
    local MOVING="Your board is moving on a kerb or ledge. Press Y once it has stopped for a second."
    local ENDS="; Y stays the game's until they stand where the next ride starts."
    -- Bike mode on, idle on the board at 100 with Y kept, then the board in state (403 by default) on the board, held
    -- still at one spot with the change count 6.
    local function kerb_world(state,options)
        local w=on(options)
        check(w.mask==Y_BIT,"Y kept on the board before the hold")
        w.state,w.airborne,w.speed,w.pos,w.changes=state or 403,false,.03,vector.create(10,1,20),6
        return w
    end
    -- The hold qualifies on its 64th read (1008 ms after the first); Y up, it goes back on that tick.
    local function given_back(w)
        local calls=w.calls
        w.tick(64)
        check(w.mask==0 and w.calls==calls+1 and w.held_changes==0,"held 1 s: Y given back once")
    end
    local function last_line(w,text)
        for i=#w.lines,1,-1 do if string.find(w.lines[i],text,1,true) then return w.lines[i] end end
        return nil
    end
    -- K1.
    case(function() -- A board held still in 403 while idle: Y goes back to the game after 1 s, and the line says Y steps off.
        local w=kerb_world()
        local calls=w.calls
        w.tick(62)
        check(w.mask==Y_BIT and w.calls==calls and w.y:notice()==nil,"992 ms: still kept, no line")
        w.tick(2)
        check(w.mask==0 and w.calls==calls+1 and w.held_changes==0,"within two more ticks: given back, once, with Y up")
        check(w.y:notice()==HELD_STEP,"the held line: "..tostring(w.y:notice()))
        check(lines_with(w,"Kerb hold:")==1 and lines_with(w,"[BMX] Kerb hold: the rider is on the board in state 403, held "
            .."still for 1 s (0.03 m/s, moved 0.000 m, 64 reads) while the mod is idle; Y goes back to the game, whose Y steps them off.")==1,
            "one hold line: "..tostring(last_line(w,"Kerb hold")))
        w.tick(40)
        check(w.calls==calls+1 and w.mask==0 and w.y:notice()==HELD_STEP and lines_with(w,"Kerb hold")==1,"40 more ticks: nothing more")
    end)
    -- K2.
    case(function() -- A held 401, 701 or 402: Y goes back the same way. 701 and 402 get the neutral line; 401, where
        -- the game's Y was seen to step the rider off (t946, t948, t952), gets the same line as 403.
        for _,state in {401,701,402} do
            local w=kerb_world(state)
            given_back(w)
            local want=state==401 and HELD_STEP or HELD_GAME
            check(w.y:notice()==want,(state==401 and "the step-off line in " or "the neutral line in ")..state..": "..tostring(w.y:notice()))
            check(lines_with(w,"Kerb hold: the rider is on the board in state "..state..",")==1,"logged in "..state)
        end
    end)
    -- K3.
    case(function() -- A slide on a kerb, fast and then slow, never gives Y back and says nothing.
        local w=kerb_world()
        local calls=w.calls
        w.speed=5
        for i=1,625 do w.pos=vector.create(10+.08*i,1,20);w.tick() end
        w.speed=.5
        for i=1,125 do w.pos=vector.create(60+.008*i,1,20);w.tick() end
        check(w.mask==Y_BIT and w.calls==calls and w.y:notice()==nil and lines_with(w,"Kerb hold")==0,"no change, no line, no log")
    end)
    -- K4.
    case(function() -- A board creeping past 5 cm, or a change count that steps, starts the second again.
        local w=kerb_world()
        local calls=w.calls
        for i=1,100 do w.pos=vector.create(10+math.min(i-1,60)*.001,1,20);w.tick() end
        check(w.mask==Y_BIT and w.calls==calls,"drifted 6 cm: not given back at 1 s")
        w.tick(20)
        check(w.mask==0 and w.calls==calls+1 and w.y:notice()==HELD_STEP,"given back 1 s after the drift restarted it")
        local x=kerb_world()
        calls=x.calls
        x.tick(37);x.changes=7;x.tick(53)
        check(x.mask==Y_BIT and x.calls==calls,"the count stepped at 600 ms: not given back at 1 s")
        x.tick(15)
        check(x.mask==0 and x.calls==calls+1,"given back 1 s after the step")
    end)
    -- K5.
    case(function() -- A gap of 300 ms in the reads starts the second again.
        local w=kerb_world()
        local calls=w.calls
        w.tick(30);w.now+=300;w.tick(20)
        check(w.mask==Y_BIT and w.calls==calls and w.y:notice()==nil,"1 s from the first read, across the gap: still kept")
    end)
    -- K6.
    case(function() -- Y held down through the hold: kept until it is let go, then given back with its own log line.
        local w=kerb_world()
        local calls=w.calls
        w.pad.buttons.y=true;w.tick(80)
        check(w.mask==Y_BIT and w.holding() and w.calls==calls and w.y:notice()==nil and w.held_changes==0,"held: still kept, no line")
        check(lines_with(w,"Y goes back to the game once it is let go.")==1 and lines_with(w,"Kerb hold:")==1,"the hold logged, to wait for Y up")
        w.pad.buttons.y=false;w.tick()
        check(w.mask==0 and w.calls==calls+1 and w.held_changes==0,"let go: given back")
        check(lines_with(w,"[BMX] Kerb hold: Y let go; Y goes back to the game.")==1 and w.y:notice()==HELD_STEP,"its line and the held line")
    end)
    -- The game's Y stepping the rider off a held 403, as in t936 and t940: a fast 403 read first, then 504.
    local function stepped_off(w)
        w.speed=.5;w.pos=vector.create(10.2,1,20);w.tick()
        check(w.y:notice()==nil and lines_with(w,"Kerb hold ended after")==1,"the hold ends on the fast read")
        check(string.find(last_line(w,"Kerb hold ended") or "","the rider reads state 403 at 0.50 m/s (moving)"..ENDS,1,true)~=nil,
            "(moving): "..tostring(last_line(w,"Kerb hold ended")))
        w.state,w.speed=504,0
    end
    -- K7.
    case(function() -- On-foot Mounts open: after the game's Y, Y is kept again on foot, and the next Y is a guard press.
        local w=kerb_world()
        given_back(w)
        check(w.press(100)==false and w.y:status().pending==nil and w.mounts==0,"a Y in the hold is the game's")
        stepped_off(w);w.start=504;w.tick()
        check(w.y:notice()==nil and w.mask==Y_BIT,"standing at 504: kept again after one tick with Y up")
        check(w.press(100)==true and w.y:status().pending=="guard","a guard press")
        w.tick(25)
        check(w.mounts==1,"and the bike is asked for")
    end)
    -- K8.
    case(function() -- On-foot Mounts closed: Y stays off at 504; the next Y brings the board out, then the bike.
        local w=kerb_world()
        given_back(w)
        stepped_off(w);w.tick(10)
        check(w.mask==0 and w.y:notice()==nil,"at 504 with the ride starting on the board: Y stays the game's")
        check(w.press(100)==true and w.y:status().pending=="arrive","an arrive press")
        w.state=100;w.tick(30)
        check(w.mounts==1,"the board out and still: the bike is asked for")
    end)
    case(function() -- A direct jump from the held 403 to 504 ends the hold with (state changes).
        local w=kerb_world()
        given_back(w)
        w.state,w.changes=504,7;w.tick()
        check(string.find(last_line(w,"Kerb hold ended") or "","the rider reads state 504 at 0.03 m/s (state changes)"..ENDS,1,true)~=nil
            and lines_with(w,"Kerb hold ended")==1,"(state changes): "..tostring(last_line(w,"Kerb hold ended")))
        check(w.y:notice()==nil and w.mask==0,"no line; Y stays the game's at 504 with the ride starting on the board")
    end)
    -- K9.
    case(function() -- The game lets the board go into 100: the hold ends and Y is kept again once they stand there.
        local w=kerb_world()
        given_back(w)
        local calls=w.calls
        w.state,w.speed=100,.5;w.tick()
        check(w.y:notice()==nil and w.mask==Y_BIT and w.calls==calls+1,"kept again, one more call")
    end)
    -- K10.
    case(function() -- A hold that slides again after the give-back: Y stays the game's until the rider stands at the start.
        local w=kerb_world()
        given_back(w)
        local calls=w.calls
        w.speed=2
        for i=1,60 do w.pos=vector.create(10+.03*i,1,20);w.tick() end
        check(w.mask==0 and w.calls==calls and w.y:notice()==nil,"Y stays the game's, no line")
        check(lines_with(w,"at 2.00 m/s (moving)")==1,"the hold's end logged")
    end)
    -- K11.
    case(function() -- A Y pressed mid-slide with Y kept is told to wait for the stop; the game gets nothing.
        local w=kerb_world()
        local calls=w.calls
        w.speed=5;w.tick(5)
        check(w.press(100)==true and w.y:status().pending==nil and w.calls==calls and w.mounts==0,"answered, nothing pending")
        check(lines_with(w,"[BMX] told: "..MOVING)==1 and lines_with(w,"[BMX] Y pressed with the rider on the board in state 403 at "
            .."5.00 m/s; the board is not held, so Y stays kept and the game gets nothing.")==1,"both lines")
        w.tick(230)
        check(w.y:notice()==MOVING and w.mask==Y_BIT,"the word stays up while the board slides")
        w.tick(20)
        check(w.y:notice()==nil,"for 4 s")
    end)
    -- K12.
    case(function() -- No word for a Y with Y already the game's, or with the board in the air.
        local w=on({state=402})
        check(w.mask==0,"a Return that ended on 402: Y not kept")
        w.state,w.airborne,w.speed,w.pos,w.changes=403,false,5,vector.create(0,0,0),6;w.tick()
        check(w.press(100)==false and lines_with(w,"told:")==0 and w.y:notice()==nil,"the mask off: today's press")
        local x=kerb_world()
        x.speed,x.airborne=5,true;x.tick()
        check(x.press(100)==false and lines_with(x,"told:")==0 and x.y:notice()==nil,"in the air: today's press")
    end)
    case(function() -- A pad the SDK reads natively passes Y to the game, so a Y mid-slide is not told to wait there.
        local w=kerb_world()
        w.pad.playstation=true;w.speed=5;w.tick(3)
        check(w.press(100)==false and lines_with(w,"told:")==0 and lines_with(w,"Y pressed with")==0 and w.y:notice()==nil,
            "today's silent press")
    end)
    -- K13.
    case(function() -- Bike mode off: the rider is never read while idle, and nothing is said or kept.
        local w=world()
        local telemetry,reads=w.R.skater.telemetry,0
        w.R.skater.telemetry=function() reads+=1;return telemetry() end
        w.state,w.speed,w.pos,w.changes=403,.03,vector.create(10,1,20),6;w.tick(190)
        check(reads==0 and w.y:notice()==nil and w.mask==0 and w.calls==0 and #w.lines==0,"nothing read, kept or logged: "..reads)
    end)
    -- K14.
    case(function() -- A rider down, or being placed, is not on the board: no window.
        local w=kerb_world()
        w.ragdoll=true;w.tick(120)
        check(w.y:notice()==nil and lines_with(w,"Kerb hold")==0 and w.mask==0,"down: today's give-back, no line")
        local x=kerb_world()
        x.teleport_pending=true;x.tick(120)
        check(x.y:notice()==nil and lines_with(x,"Kerb hold")==0 and x.mask==Y_BIT,"placed: kept as today, no line")
    end)
    -- K15.
    case(function() -- The mod busy: no window; the mask follows today's rule.
        for _,set in {function(w) w.phase="returning" end,function(w) w.return_requested=true end} do
            local w=kerb_world()
            set(w);w.tick(190)
            check(w.mask==0 and w.y:notice()==nil and lines_with(w,"Kerb hold")==0,"returning: given back as today, no line")
        end
    end)
    case(function() -- Known gap: a hold that begins while a Mount's step-off waits on the board keeps Y kept, as today.
        local w=kerb_world()
        local calls=w.calls
        w.phase,w.hold="stepping_off",100;w.tick(190)
        check(w.mask==Y_BIT and w.calls==calls and w.y:notice()==nil and lines_with(w,"Kerb hold")==0,"kept, no window, no line")
    end)
    -- K16.
    case(function() -- A menu in the hold: Y stays the game's, the line goes, and comes back 1 s after the menu closes.
        local w=kerb_world()
        given_back(w)
        local calls=w.calls
        w.game_menu=true;w.tick()
        check(w.mask==0 and w.y:notice()==nil and lines_with(w,"[BMX] Kerb hold ended: menu or game not in front.")==1,"the menu")
        w.tick(30);w.game_menu=false;w.tick(63)
        check(w.y:notice()==nil,"closed: no line in the first second")
        w.tick(1)
        check(w.y:notice()==HELD_STEP and w.mask==0 and w.calls==calls and lines_with(w,"Kerb hold:")==1,"then the line, with no new log")
    end)
    -- K17.
    case(function() -- A guard press when the board enters 403: dropped quietly, then the second counts from the drop.
        local w=kerb_world(100)
        w.speed,w.pos,w.changes=nil,nil,nil
        w.pad.buttons.y=true
        check(w.y:press()==true and w.y:status().pending=="guard","a guard press")
        w.pad.buttons.y=false
        w.state,w.speed,w.pos,w.changes=403,.03,vector.create(10,1,20),6;w.tick()
        local calls=w.calls
        check(w.y:status().pending==nil and lines_with(w,"told:")==0 and w.mask==Y_BIT,"dropped with no word")
        w.tick(62)
        check(w.mask==Y_BIT,"992 ms after the drop: kept")
        w.tick(2)
        check(w.mask==0 and w.calls==calls+1 and w.y:notice()==HELD_STEP,"given back 1 s after the drop")
    end)
    -- K18.
    case(function() -- Unload in the hold: nothing kept, no line.
        local w=kerb_world()
        given_back(w)
        w.y:unload()
        check(w.mask==0 and w.y:notice()==nil,"nothing left")
    end)
    -- K19.
    case(function() -- 402 and 701 flickers that end by themselves, still or slow: no change.
        for _,speed in {.03,.3} do
            local w=kerb_world(402)
            local calls=w.calls
            w.speed=speed;w.tick(17);w.state=701;w.tick(6);w.state=100;w.tick(60)
            check(w.mask==Y_BIT and w.calls==calls and w.y:notice()==nil and lines_with(w,"Kerb hold")==0,"no change at "..speed)
        end
    end)
    case(function() -- A held window, then one read with no speed: one end line, no error, and the next tick as usual.
        local w=kerb_world()
        given_back(w)
        w.speed=nil;w.tick()
        check(lines_with(w,"Kerb hold ended")==1 and last_line(w,"Kerb hold ended")
            =="[BMX] Kerb hold ended after 1024 ms: the rider reads state 403 at a speed that could not be read"..ENDS,
            "one end line: "..tostring(last_line(w,"Kerb hold ended")))
        check(w.mask==0 and w.y:notice()==nil,"the hold over")
        w.speed=.03;w.tick()
        check(w.mask==0 and w.y:notice()==nil and lines_with(w,"Kerb hold ended")==1,"the next tick as usual")
        w.tick(63)
        check(w.y:notice()==HELD_STEP and w.mask==0 and lines_with(w,"Kerb hold:")==1,"held again: the line, Y still the game's")
    end)
    case(function() -- The moving word goes once the board rolls off into 100, and once the board is held.
        local w=kerb_world()
        w.speed=5;w.tick(3)
        check(w.press(100)==true and w.y:notice()==MOVING,"told to wait")
        w.state,w.speed=100,0;w.tick()
        check(w.y:notice()==nil and w.mask==Y_BIT,"standing at 100 within 4 s: the word goes")
        local x=kerb_world()
        x.speed=5;x.tick(3)
        check(x.press(100)==true and x.y:notice()==MOVING,"told to wait")
        x.speed=.03;given_back(x)
        check(x.y:notice()==HELD_STEP,"held: the held line")
        stepped_off(x);x.tick()
        check(x.y:notice()==nil,"stepped off within 4 s: no word left over")
    end)
    case(function() -- No Mount can start: no window, no read, no line.
        local w=on({start=false})
        local telemetry,reads=w.R.skater.telemetry,0
        w.R.skater.telemetry=function() reads+=1;return telemetry() end
        w.state,w.speed,w.pos,w.changes=403,.03,vector.create(10,1,20),6;w.tick(190)
        check(reads==0 and w.mask==0 and w.y:notice()==nil and lines_with(w,"Kerb hold")==0,"nothing: "..reads)
        local x=kerb_world()
        x.start=nil;x.tick(190)
        check(x.mask==0 and x.y:notice()==nil and lines_with(x,"Kerb hold")==0,"Y given back for no Mount, not for the hold")
    end)
    case(function() -- Ten realistic grinds and a short stall: on the board, fast and moving, then 0.8 s still. No change.
        local w=on()
        local calls=w.calls
        for i=1,10 do
            w.state,w.airborne,w.speed,w.changes=403,false,3+i%5,2*i
            for j=1,40 do w.pos=vector.create(i*100+w.speed*.016*j,1,0);w.tick() end
            w.state,w.speed,w.changes=100,2,2*i+1;w.tick(10)
        end
        w.state,w.speed,w.pos,w.changes=403,.03,vector.create(5,1,5),30;w.tick(50)
        w.state,w.changes=100,31;w.tick(10)
        check(w.mask==Y_BIT and w.calls==calls and w.y:notice()==nil and lines_with(w,"Kerb hold")==0,"no call, no line, no log")
    end)
    case(function() -- A second of stillness needs ten reads too: seven reads 192 ms apart do not hold, the tenth does.
        local w=kerb_world()
        local calls=w.calls
        for _=1,7 do w.now+=176;w.tick() end
        check(w.mask==Y_BIT and w.calls==calls and lines_with(w,"Kerb hold")==0,"seven reads over 1152 ms: not held")
        w.tick(2)
        check(w.mask==Y_BIT and w.calls==calls,"nine reads: not held")
        w.tick()
        check(w.mask==0 and w.calls==calls+1 and w.y:notice()==HELD_STEP,"the tenth read: held, Y given back")
    end)
    case(function() -- A hold while Y is the game's for another reason: no held line, no log, no call.
        local w=on({state=402})
        check(w.mask==0,"a Return that ended on 402: Y not kept")
        w.state,w.airborne,w.speed,w.pos,w.changes=403,false,.03,vector.create(10,1,20),6;w.tick(190)
        check(w.y:notice()==nil and lines_with(w,"Kerb hold")==0 and w.calls==0,"Y never kept: no held line, no log")
    end)
    case(function() -- Each way a given-back hold ends has its own line, word for word, once.
        local function ended(w,line,why)
            check(lines_with(w,"Kerb hold ended")==1 and last_line(w,"Kerb hold ended")==line,why..": "..tostring(last_line(w,"Kerb hold ended")))
        end
        local w=kerb_world()
        given_back(w)
        w.y:set_enabled(false);w.tick(10)
        ended(w,"[BMX] Kerb hold ended: bike mode off.","bike mode off")
        check(w.mask==0 and w.y:notice()==nil,"bike mode off: Y the game's, no line")
        local before=lines_with(w,"Kerb hold")
        w.y:set_enabled(true);w.tick(130)
        check(lines_with(w,"Kerb hold")==before and w.mask==0 and w.y:notice()==nil,"on again: Y never kept since, nothing said")
        local held="[BMX] Kerb hold ended after 1024 ms: the rider reads state 403 at 0.03 m/s"
        for _,row in {{function(x) x.airborne=true end,held.." (not on the board)"..ENDS,"not on the board"},
            {function(x) x.pos=vector.create(10.2,1,20) end,held.." (moved)"..ENDS,"moved"},
            {function(x) x.now+=300 end,"[BMX] Kerb hold ended after 1324 ms: the rider reads state 403 at 0.03 m/s (a gap in the reads)"..ENDS,"a gap"},
            {function(x) x.phase="returning" end,"[BMX] Kerb hold ended: the mod is busy (phase returning).","busy"},
            {function(x) x.start=nil end,"[BMX] Kerb hold ended: no Mount can start now.","no Mount"},
            {function(x) local f=x.R.skater.telemetry;x.R.skater.telemetry=function() x.R.skater.telemetry=f;return nil end end,
                "[BMX] Kerb hold ended: the rider could not be read.","not read"},
            {function(x) local f=x.R.time.now;x.R.time.now=function() x.R.time.now=f;return nil end end,
                "[BMX] Kerb hold ended: the clock could not be read.","no clock"}} do
            local x=kerb_world()
            given_back(x)
            row[1](x);x.tick()
            ended(x,row[2],row[3])
        end
    end)
    case(function() -- A hold logged with Y down that ends before Y is let go never says Y is the game's.
        local w=kerb_world()
        local calls=w.calls
        w.pad.buttons.y=true;w.tick(80)
        check(lines_with(w,"Y goes back to the game once it is let go.")==1,"the hold logged, to wait for Y up")
        w.speed,w.pos=.5,vector.create(10.2,1,20);w.tick()
        check(lines_with(w,"Kerb hold ended")==1 and last_line(w,"Kerb hold ended")=="[BMX] Kerb hold ended after 1280 ms: the rider reads "
            .."state 403 at 0.50 m/s (moving); Y was never given back and is still kept.","the end line: "..tostring(last_line(w,"Kerb hold ended")))
        w.pad.buttons.y=false;w.tick(5)
        check(w.mask==Y_BIT and w.calls==calls and w.y:notice()==nil and lines_with(w,"Kerb hold: Y let go")==0,"let go: still kept, as it said")
    end)
    case(function() -- Entry's next start is asked once a tick while idle, held or not: it reads telemetry in the real Entry.
        local w=kerb_world()
        local next_start,asks=w.bike.next_start_state,0
        w.bike.next_start_state=function(...) asks+=1;return next_start(...) end
        w.tick(10)
        check(asks==10,"idle, counting: once a tick: "..asks)
        given_back(w)
        asks=0;w.tick(10)
        check(asks==10 and w.y:notice()==HELD_STEP,"held, Y the game's: once a tick: "..asks)
    end)
    -- K20.
    case(function() -- The real chain: after a Return, the board held in 403: LB + A, and the HUD shows the held line.
        local w=chain(check)
        w.first_ride_and_back()
        -- The chain's telemetry has speed but no position or change count; added here, as the game reads them.
        local telemetry=w.R.skater.telemetry
        w.R.skater.telemetry=function(...)
            local t=telemetry(...)
            t.position=vector.create(3,.5,4);t.watch.changes=w.changes or 6
            return t
        end
        w.stock,w.speed=403,.03
        w.tick(64)
        check(w.mask==0 and w.y:notice()==HELD_STEP,"given back, the held line: "..tostring(w.y:notice()).." "..w.mask)
        w.chord(240,240)
        -- Entry's own line for the chord asks for Y (words.board), and the button's line covers it on the HUD.
        check(w.entry:help_line()=="Press Y to ride again." and w.phase()=="skateboard","LB + A: Entry's words.board: "..tostring(w.entry:help_line()))
        check(w.y:notice()==HELD_STEP and w.hud()==HELD_STEP,"LB + A in the hold: the HUD shows the held line: "..tostring(w.hud()))
        check(w.said("Kerb hold: the rider is on the board in state 403")==1,"logged")
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
