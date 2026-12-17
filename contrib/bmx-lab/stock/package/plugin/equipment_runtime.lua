-- All equipment changes belong to the player. The stock SDK has no
-- acknowledged equipment request, so this owner never creates one.
local Runtime={}
function Runtime.new()
    local closed=false
    local owner={}
    function owner:status()
        return {phase="idle",outcome="idle",attempt=0,retained=false,acknowledged=false,
            qualified_transition=false,storage_fault=false,unloaded=closed,reason="none"}
    end
    function owner:request()
        return false,"Step off the skateboard before mounting."
    end
    function owner:update() return self:status() end
    function owner:unload()
        closed=true
        return self:status()
    end
    return owner
end
return table.freeze(Runtime)
