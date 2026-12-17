-- Validate the offline test apparatus before letting it move a skater.
local loadCourse=require("./helper")
local function run()
    local v=vector.create
    local checks=0
    local function check(ok,why)
        checks+=1
        assert(ok,why)
    end
    for _,mode in ipairs({"ok","missing_surface","blocked","moving","board","wall","bank","busy","brief_move","late_move","never_still","cancel"}) do
        local E,R,callbacks,bound={}, {input={},skater={},world={}}, {}, {}
        local placed,clears,moves,logs=0,0,0,{}
        local pos=v(0,.02,0)
        local tick=0
        R.entities=E
        function R.on(k,f) callbacks[k]=f end
        function R.log(x) logs[#logs+1]=x end
        function R.input.bind(name,key) bound[name]=key end
        function R.skater.get() return {position=pos,speed=(mode=="moving" or (mode=="brief_move" and tick>0 and tick<83) or (mode=="never_still" and tick>0)) and 2 or 0,vertical_speed=0,airborne=false,heading=0} end
        function R.skater.telemetry()
            return {watch={valid=true,state=mode=="board" and 100 or 504,ragdoll_known=true,ragdoll=false},teleport_pending=false}
        end
        function R.skater.teleport(p,hd,options)
            check(p.y>=9 and p.y<9.5 and hd==0 and options.on_board==false,"teleport location")
            moves+=1;pos=p
            return true
        end
        function E.bounds() return v(-3,-1,-1.22),v(3,1,1.22) end
        function E.set(id,name,basis,hide,attach,opts)
            check(opts.solid and id==1 and math.abs(vector.dot(vector.cross(basis.right,basis.up),basis.forward)-1)<.001,"collidable basis")
            placed+=1
            return true
        end
        function E.clear() clears+=1 end
        function E.status() return mode=="busy" and "waiting" or "ready" end
        function R.world.probe(a,b) return {status=mode=="blocked" and "unavailable" or "clear"} end
        function R.world.raycast(a,b)
            if a.y>=9 and mode=="missing_surface" then return nil end
            return v(a.x,a.y>9 and 9 or 0,a.z)
        end
        loadCourse(R)
        check(bound.drop_models and bound.drop_clear and bound.drop_ledge and bound.drop_bank,"bindings")
        callbacks.action(mode=="wall" and "drop_ledge" or mode=="bank" and "drop_bank" or "drop_models")
        for i=1,550 do
            tick=i
            if mode=="cancel" and i==20 then callbacks.action("drop_clear") end
            if mode=="late_move" and i==87 then pos=v(1,.02,0) end
            callbacks.tick()
            if i<=99 and mode=="brief_move" then check(placed==0,"placement while settling") end
        end
        check(placed==((mode=="blocked" or mode=="moving" or mode=="board" or mode=="never_still" or mode=="cancel") and 0 or 1), mode.." placement count")
        check(moves==((mode=="ok" or mode=="brief_move") and 1 or 0),mode.." teleport count")
        callbacks.action("drop_clear")
        for i=1,260 do callbacks.tick() end
        check(clears==(mode=="cancel" and 2 or 1) and moves<2,mode.." cleanup")
        callbacks.unload()
    end
    return {cases=12,assertions=checks}
end
return {run=run}
