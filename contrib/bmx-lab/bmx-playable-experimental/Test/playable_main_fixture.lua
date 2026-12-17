return function(reskate, require)
-- Separate experimental TWO-attempt package; Root owns review and deployment.
local EXPERIMENTAL_ADMITTED=false
local SESSION_RENEWABLE=false
-- Only the dedicated local ride package opts into Y on the first launch.
local BIKE_MODE_DEFAULT=false
local SLOT=0
local Runtime=require("./bike_runtime")
local Survey=require("./mount_surface")
local Entry=require("./bmx_playable_entry")
local YButton=require("./y_button")
local ScoreLine=require("./score_line")
local ParkedBike=require("./parked_bike")
local TickCost=require("./tick_cost")
local parked=ParkedBike.new(reskate)
-- What the mod's own tick costs, by section and by stage, and how long a Mount's stages take: one line at a ride's end
-- and one at a Mount's end (tick_cost.lua). The Entry hands it its phase and its lifecycle changes.
local cost=TickCost.new(reskate)
-- Entry keeps this one settings key at load and clears the rest. Each
-- mount reads the same table, including changes made between rides.
local SETTINGS_KEY="bmx_settings_v1"
local ride_settings={manual_unassisted=false}
local bike=Entry.new(reskate,Runtime,Survey,{admitted=EXPERIMENTAL_ADMITTED,slot=SLOT,experimental_two_cycle=true,
    session_renewable=SESSION_RENEWABLE,auto_return=true,auto_recover=false,parked_bike=parked,settings_key=SETTINGS_KEY,
    tick_cost=cost,ride_settings=ride_settings})
-- Bike mode: Y gets on the bike and off it. Made after Entry, whose load has already cleared a malformed setting.
local ybutton=YButton.new(reskate,bike,SETTINGS_KEY,EXPERIMENTAL_ADMITTED and BIKE_MODE_DEFAULT,ride_settings)
-- While the bike rides, its tricks go to skate.'s own score HUD at the bottom left, display only (score_line.lua).
local scoreline=ScoreLine.new(reskate,bike)
local unloaded=false
-- The help line also shows the measured spin briefly on touchdown. The game's
-- own score HUD handles catches and points independently (score_line.lua).
local MAX_HELP=96
-- Positions are scaled here. SDK style sizes already scale by screen height in the overlay, so the font size is not.
local HELP_STYLE=table.freeze({colour="#FFFFFF",size=18,font="body",shadow=true})
local BACKING_STYLE=table.freeze({colour="#10151DE6",fill=true,rounding=8})
local help_text
local function read_help()
    -- In place of Entry's line: what a Y press being carried out waits for, and for a few seconds why one did not
    -- bring the bike.
    local help=ybutton:notice() or bike:help_line() or ybutton:hint()
    if type(help)~="string" or help=="" then return nil end
    -- Cut before cleaning, so a long message cannot grow the work. Only printable ASCII is kept: a cut can split a
    -- UTF-8 character, and a newline would make the one line two.
    return (string.gsub(string.sub(help,1,MAX_HELP),"[^ -~]","?"))
end
-- The line sits at the top left, where the mod's score panel used to be: in play that spot was clear of the game's
-- controller hints and under ReSkate's own notices.
local function draw_help(d)
    if unloaded or not help_text then return end
    local size=d:size()
    local width,height=size.x,size.y
    if not (width>=320 and height>=240 and width<=16384 and height<=16384) then return end
    local scale=height/1080
    if width/scale<400 then return end
    -- The line is fitted by its measured width. The backing runs from 24 to 12 past the line's end, and stays 24
    -- inside the right edge. A guess of 20 pixels a character, wider than the body font's glyphs, cut lines that would
    -- fit on 4:3 and 5:4 windows: at 1280 x 1024 'That didn't finish...' lost the 'press A' it ends with.
    -- d:measure already returns display pixels; scale only the margins.
    local room=width-72*scale
    local text=help_text
    local extent=d:measure(text,HELP_STYLE)
    -- A line too wide is cut in proportion to how far over it is, with an ellipsis, and measured again. Glyphs are not
    -- all one width, so that can take another cut, a few at most. A line still too wide after them is not drawn,
    -- rather than run off the screen.
    for _=1,3 do
        if not (extent.x>room) then break end
        local keep=math.floor(#text*room/extent.x)-3
        if keep<8 then return end
        text=string.sub(help_text,1,keep).."..."
        extent=d:measure(text,HELP_STYLE)
    end
    if not (extent.x>=0 and extent.x<=room) then return end
    local padding=12*scale
    d:rect(vector.create(24*scale,24*scale,0),vector.create(36*scale+extent.x+padding,
        math.min(height-24*scale,36*scale+extent.y+padding),0),BACKING_STYLE)
    d:text(vector.create(36*scale,36*scale,0),text,HELP_STYLE)
end
reskate.input.bind("bmx_return","F8")
reskate.input.bind("bmx_recover","F9")
reskate.input.bind("bmx_recover_pad","Pad.LB+Pad.RB+Pad.L3")
reskate.input.bind("bmx_return_pad","Pad.LB+Pad.RB+Pad.R3")
reskate.input.bind("bmx_mount_pad","Pad.LB+Pad.A")
-- Does nothing until bike mode is switched on.
reskate.input.bind("bmx_y","Pad.Y")
reskate.on("action",function(name)
    if name=="bmx_y" then ybutton:press();return end
    -- The others ask Entry for a Return, Recover or Mount: a Y press being carried out is dropped first, so the two
    -- do not both ask (y_button.lua).
    ybutton:drop_press()
    if name=="bmx_return" or name=="bmx_return_pad" then bike:return_to_skateboard()
    elseif (name=="bmx_recover" or name=="bmx_recover_pad") and not unloaded then
        local s=bike:status()
        if s.recovery_available==true then bike:recover() end
    elseif name=="bmx_mount_pad" then bike:mount() end
end)
reskate.on("tick",function(dt_ms)
    -- Each section is timed by the clock read after it (tick_cost.lua); the numbers are the sections, in this order.
    cost:begin()
    bike:step(dt_ms)
    cost:lap(1)
    -- Ride and mount queries get the budget first; parking can wait a frame.
    pcall(parked.step,parked)
    cost:lap(2)
    ybutton:step()
    cost:lap(3)
    -- In its own pcall too: the score line reads Entry's score view and status, and a fault in it ends nothing else.
    pcall(scoreline.step,scoreline,dt_ms)
    cost:lap(4)
    -- The help is read in its own pcall, so it cannot interrupt the riding owner, and the draw reads only what it left.
    local ok,help=pcall(read_help)
    help_text=ok and help or nil
    cost:lap(5)
    -- Last, so the Entry's frame clock counts the whole tick as the mod's own time (bmx_playable_entry.lua frame).
    pcall(bike.tick_done,bike)
    -- In a pcall as the others: a ride's or a Mount's end line is written from here.
    pcall(cost.finish,cost)
end)
reskate.on("draw",function(d) pcall(draw_help,d) end)
reskate.menu.page("BMX",function(ui)
    local s=bike:status()
    if not s.admitted then ui:note("This build is inactive; Mount does nothing.") end
    local mode=ui:toggle("bmx_bike_mode","Switch to bike: Y gets on and off",ybutton:enabled(),
        "On foot or on the skateboard, standing still, Y gets on the bike, and riding, Y goes back to the skateboard."
        .." LB + A, F8 and LB + RB + R3 still work. Kept for later launches until switched off.")
    if mode~=ybutton:enabled() then ybutton:set_enabled(mode) end
    if s.admitted then
        local assisted=not ride_settings.manual_unassisted
        local balance=ui:toggle("bmx_manual_assist","Assisted manual balance",assisted,
            "Keep this on to hold the angle you choose. Turn it off to balance with small right-stick corrections. Takes effect on the next mount.")
        if balance~=assisted then ybutton:set_manual_assisted(balance) end
        if type(reskate.camera)=="table" and type(reskate.camera.look)=="function" then
            local chase=ui:toggle("bmx_chase_camera","BMX follow camera",ride_settings.chase_camera,
                "This optional camera stays behind the bike even at low speed. Takes effect on the next mount.")
            if chase~=ride_settings.chase_camera then ybutton:set_chase_camera(chase) end
        end
    end
    if ybutton:enabled() then
        ui:note("Bike mode: standing still on foot or on the skateboard, press Y once and let go of the controls while the bike gets ready. Don't press Y again until you ride. Riding, Y goes back to the skateboard.")
        ui:note("On foot, get on the bike directly. On the skateboard, the mod steps off before mounting. When no ride can start, Y does what it does in the game. LB + A, F8 and LB + RB + R3 still work.")
        ui:note("A PlayStation controller without Steam Input can still pass Y to the game. The HUD then says so: press Y again.")
    end
    ui:note("Mount where you want to ride, including slopes and uneven ground: hold LB, press A, then let go of the controls. Leave a little room for the bike.")
    ui:note("A pedals, B brakes, the left stick steers. Click the right stick to hop, or pull it back and flick forward.")
    ui:note("While rolling, ease the right stick halfway back for a manual or halfway forward for a nose manual. Return to centre to lower the wheel.")
    if ride_settings.manual_unassisted then
        ui:note("With assist off, start just past halfway. Try 56% on flat ground. Push farther to lift, ease back to lower, then centre after a drop.")
    end
    ui:note("For a side hop on flat ground, hold LT for left or RT for right past halfway and click the centered right stick.")
    ui:note("To spin, move the left stick sideways as you hop. Push further to spin faster. Let go to brake the turn at any angle.")
    ui:note("For a frontflip or backflip, push the left stick fully forward or back as you hop and hold briefly.")
    ui:note("Keep spinning during a barspin or tailwhip. To invert, hold LB + RB in the air and push the right stick left or right.")
    ui:note("F8 or LB + RB + R3 goes back to the skateboard. After a fall, press A to get up. The bike is left lying where you got off; mount again when you are ready.")
    ui:note("Back on the skateboard, hold LB, then press A to ride again, standing still with the controls released. Pausing or opening Insert ends the ride.")
    -- Only a ReSkate that cannot reuse the parked bike limits the mounts of a launch.
    if s.body_reuse==false then ui:note("This ReSkate allows "..tostring(s.attempt_limit).." mounts a game launch; restart the game for more.") end
    ui:note("Mounting and going back to the skateboard can be changed in Binds.")
    if ui:button("bmx_play_mount","Mount bike") then ybutton:drop_press();bike:mount() end
    if ui:button("bmx_play_return","Return to skateboard") then ybutton:drop_press();bike:return_to_skateboard() end
    if s.fall_reason then ui:info("Last fall",s.fall_reason) end
    if s.last_stop then ui:info("Last ride ended",s.last_stop) end
    if s.phase=="blocked" or s.phase=="stopped" then ui:note(s.lifecycle_detail) end
    ui:info("State",s.phase)
    ui:note(s.detail)
    ui:info("Mounts used",tostring(s.attempts_used)..(s.body_reuse==false and " of "..tostring(s.attempt_limit) or ""))
end)
-- A level's unloading removes the parked bike and forgets what it measured there, and leaves it open, so the next ride
-- to end leaves its bike again (parked_bike.lua level_unloading). This handler used to close it for the launch;
-- trial t161 (2026-11-18, TRIAL_HELD log lines) found that the SDK fires this event for the Splash level about 3 s
-- after the plugin loads and over a minute before the first Mount, so the parked bike was closed before play began
-- and was not drawn in the trials on record; with this handler it was first drawn in trials t176 to t178
-- (2026-11-19, the plugin at bd622e22). No level_loaded handler: the parked bike reads the next level's name where it
-- needs it (its leave, and the held set's check), and a bike measured in the old world stays refused whether the
-- next level has another name or the same.
reskate.on("level_unloading",function() pcall(parked.level_unloading,parked) end)
-- The tick cost's unload is last: a ride or a Mount the unload ended says so in its line.
reskate.on("unload",function() unloaded=true;help_text=nil;pcall(parked.unload,parked);pcall(scoreline.unload,scoreline);ybutton:unload();bike:unload();pcall(cost.unload,cost) end)

end
