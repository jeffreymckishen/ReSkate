-- Public controls are read from game telemetry. The controller stays with the
-- game while a board is taken out or put away. A tap alone cannot prove either.
local Equipment={}
function Equipment.state(row)
    if type(row)~="table" or row.skater~=true or row.teleport_pending~=false then return nil end
    local watch=row.watch
    if type(watch)~="table" or watch.valid~=true or watch.ragdoll_known~=true
        or type(watch.ragdoll)~="boolean" or type(row.airborne)~="boolean" then return nil end
    if watch.state~=504 and watch.state~=100 then return nil end
    return watch.state,watch.ragdoll or row.airborne
end

-- After a dismount, Y on foot belongs to Skate so the player can take
-- the board back. The normal chord can still start another ride on foot.
function Equipment.game_y(phase)
    return phase=="dismounted"
end
return table.freeze(Equipment)
