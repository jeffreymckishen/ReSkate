-- Stock SDK button contract. Only telemetry establishes on-foot readiness.
local Y=require("./y_button")
local Equipment=require("./equipment_transition")
local Owner=require("./equipment_runtime")
local Entry=require("./bmx_playable_entry")
local Tests={}
local checks=0
local function verify(value,label)
    checks+=1
    assert(value,label)
end
local function fixture(state,mode)
    local x={time=1000,mask=0,mounts=0,dismounts=0,phase="idle",menu=false,focus=true,
        telemetry={skater=true,teleport_pending=false,airborne=false,
            watch={valid=true,state=state,ragdoll=false,ragdoll_known=true}},
        pad={buttons={},left_trigger=0,right_trigger=0,left_x=0,left_y=0,right_x=0,right_y=0}}
    for _,name in {"up","down","left","right","start","back","left_stick","right_stick","lb","rb","a","b","x","y"} do
        x.pad.buttons[name]=false
    end
    local R={time={},storage={},input={},menu={},skater={}}
    function R.time.now() return x.time end
    function R.storage.get() return nil end
    function R.storage.set() end
    function R.input.gamepad() return x.pad end
    function R.input.game_buttons(mask,held,lock)
        verify(held==0 and lock==false,"button mask must never insert or lock a press")
        x.mask=mask
    end
    function R.input.focus() return {focused=x.focus,gameplay=true,interface_open=false} end
    function R.menu.game() return {known=not x.unknown,open=x.menu} end
    function R.skater.telemetry() return x.telemetry end
    function R.skater.get() return {airborne=x.telemetry.airborne} end
    local bike={}
    function bike:set_input_hold(fn) x.is_held=fn;return true end
    function bike:set_controls(kind) x.controls=kind;return true end
    function bike:status() return {phase=x.phase,hold_state=x.hold} end
    function bike:next_start_state() return 504 end
    function bike:mount()
        verify(x.telemetry.watch.state==504 and not x.telemetry.watch.ragdoll,"mount without an on-foot rider")
        x.mounts+=1
        x.phase="preparing"
    end
    function bike:return_to_skateboard()
        x.dismounts+=1
        x.phase="returning"
    end
    x.action=Y.new(R,bike,"settings",mode)
    function x.tick(n)
        for _=1,n or 1 do x.time+=16;x.action:step() end
    end
    x.tick()
    return x
end
function Tests.run()
    local cases=0
    local function scenario(fn) fn();cases+=1 end
    scenario(function()
        verify(type(Entry.new)=="function","entry failed to compile")
        local owner=Owner.new()
        verify(owner:request(0)==false,"no autonomous stock equipment request")
        local o=owner:update()
        verify(o.phase=="idle" and not o.retained and not o.acknowledged and not o.qualified_transition
            and o.attempt==0 and o.terminal_receipt==nil,"idle owner generated a report")
        verify(owner:unload().unloaded,"owner did not close")
    end)
    scenario(function()
        local x=fixture(100,true)
        verify(x.mask==0,"stock Y must reach the game on the board")
        x.pad.buttons.y=true
        verify(x.action:press(),"Y on the board did not queue an on-foot wait")
        x.tick(10);x.pad.buttons.y=false;x.tick(55)
        verify(x.mounts==0 and x.mask==0,"Y alone proved a mount")
        x.telemetry.watch.state=504;x.tick(35)
        verify(x.mounts==0,"mounted before settling")
        x.tick(10)
        verify(x.mounts==1,"failed to mount after real transition")
        x.phase="riding";x.tick()
        verify(x.mask==0 and not x.is_held(),"capture would collide with the button mask")
        verify(x.action:press() and x.dismounts==1,"Y did not dismount")
        x.tick(5)
        verify(not x.action:press() and x.mounts==1,"remounted during cleanup")
        x.phase="dismounted";x.tick(10)
        verify(x.mask==0 and not x.action:press(),"Y after dismount must give the game the board")
        x.telemetry.watch.state=100;x.tick(10)
        verify(x.mounts==1 and x.mask==0,"taking out the board started another ride")
        verify(x.action:press(),"Y on the board must let the next ride start")
        x.telemetry.watch.state=504;x.tick(41)
        verify(x.mounts==2,"second on-foot mount failed")
    end)
    scenario(function()
        local x=fixture(504,true)
        verify(x.mask==0x8000 and x.is_held(),"first on-foot mount should hide the board toggle")
        x.pad.buttons.y=true
        verify(x.action:press(),"missed guarded Y")
        x.tick(35)
        verify(x.mounts==0,"mounted while Y held")
        x.pad.buttons.y=false;x.tick(24)
        verify(x.mounts==1,"guarded tap did not mount")
        x.phase="awaiting_mount";x.hold=nil;x.tick()
        verify(not x.is_held() and x.mask==0,"mask not handed back for capture")
    end)
    scenario(function()
        local x=fixture(504,false)
        verify(x.mask==0 and not x.action:press(),"bike mode off should preserve stock Y")
        x.phase="dismounted";x.pad.buttons.lb=true;x.tick()
        verify(x.mask==0x1000,"A should be hidden for the remount chord")
        x.pad.buttons.a=true;x.phase="stepping_off";x.hold=504;x.tick()
        verify(x.mask==0x1000,"held A was sent to the game")
        x.pad.buttons.a=false;x.pad.buttons.lb=false;x.hold=nil;x.tick()
        verify(x.mask==0 and not x.is_held(),"released chord still captured")
    end)
    scenario(function()
        local x=fixture(504,true)
        verify(x.action:press(),"guard press unavailable")
        x.menu=true;x.tick()
        verify(x.mask==0 and x.action:status().pending==nil,"mask or intent survived menu")
        x.menu=false;x.tick(40)
        verify(x.mounts==0 and x.mask==0x8000,"stale mount after menu")
        x.focus=false;x.tick()
        verify(x.mask==0,"mask survived focus loss")
        x.focus=true;x.unknown=true;x.tick()
        verify(x.mask==0 and not x.action:press(),"unknown menu took controller input")
        x.unknown=false;x.tick()
        x.action:unload()
        verify(x.mask==0,"mask survived unload")
    end)
    scenario(function()
        local x=fixture(100,true)
        x.action:press();x.tick(380)
        verify(x.mounts==0 and x.action:status().pending==nil,"equipment wait never timed out")
        x.telemetry.watch.state=504;x.tick(80)
        verify(x.mounts==0,"unexpected late mount")
        local row=x.telemetry
        verify(Equipment.state(row)==504,"on-foot state missing")
        row.teleport_pending=true
        verify(Equipment.state(row)==nil,"mid-teleport accepted")
        row.teleport_pending=false;row.watch.ragdoll_known=false
        verify(Equipment.state(row)==nil,"unknown ragdoll accepted")
        row.watch.ragdoll_known=true;row.watch.ragdoll=true
        local state,down=Equipment.state(row)
        verify(state==504 and down,"ragdoll ignored")
        row.watch.valid=false
        verify(Equipment.state(row)==nil,"invalid telemetry accepted")
    end)
    return {cases=cases,assertions=checks}
end
return Tests
