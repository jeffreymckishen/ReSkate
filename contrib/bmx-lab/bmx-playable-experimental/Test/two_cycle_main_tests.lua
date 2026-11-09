local Main=require("./playable_main_fixture")
local YButton=require("./y_button")
local T={}
function T.run()
    local n=0;local function check(v,why)n+=1;assert(v,why)end
    local R={menu={},input={}};local count,count_binds=0,0
    function R.input.bind(name,key)
        check(name=="bmx_return" and key=="F8" or name=="bmx_recover" and key=="F9"
            or name=="bmx_recover_pad" and key=="Pad.LB+Pad.RB+Pad.L3"
            or name=="bmx_return_pad" and key=="Pad.LB+Pad.RB+Pad.R3"
            or name=="bmx_mount_pad" and key=="Pad.LB+Pad.A"
            or name=="bmx_y" and key=="Pad.Y","exact remappable Mount/Return/Recover defaults and bike mode's Y")
        count_binds+=1
        return true
    end
    local object={step=function()end,unload=function()end,status=function()return {phase="idle",detail="source closed",admitted=false,
        core_phase="idle",attempts_used=0,attempt_limit=2,cleanup_pending=false,cleanup_unknown=false}end}
    function R.on(name,fn)check((name=="tick" or name=="unload" or name=="action" or name=="draw" or name=="level_unloading" or name=="message")
        and type(fn)=="function","only lifecycle, input, drawing, level-unload and peer-message callbacks")end
    function R.menu.page(name,fn)check(name=="BMX" and type(fn)=="function","same explicit menu")end
    local Runtime,Survey={},{}
    local E={new=function(actual,r,s,options)
        count+=1;check(actual==R and r==Runtime and s==Survey,"exact dependencies")
        check(options.admitted==false and options.session_renewable==false and options.slot==0 and options.experimental_two_cycle==true,
            "only this closed experimental Main selects the private bounded manager")
        check(type(options.peer_bikes)=="table" and not options.peer_bikes:enabled(),"optional peer visuals start off without opening either native gate")
        return object
    end}
    local modules={["./bike_runtime"]=Runtime,["./mount_surface"]=Survey,["./bmx_playable_entry"]=E,["./y_button"]=YButton,
        ["./score_line"]=require("./score_line"),["./parked_bike"]=require("./parked_bike"),["./peer_bikes"]=require("./peer_bikes")}
    Main(R,function(name)check(modules[name]~=nil,"only the declared experimental Main modules");return modules[name]end)
    check(count==1,"one inert manager is constructed once")
    check(count_binds==6,"exactly six binds")
    return {cases=1,assertions=n,native_authority=false,constructed=true}
end
return T
