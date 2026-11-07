-- These bounds come from the four peg_low meshes in the supplied bike pack.
-- Front pegs belong to the fork and rear pegs to the frame, so their contact
-- points use the same accepted transforms as the visible parts.
local G=require("./bike_geometry")
local M=require("./force_math")
local Visual=require("./bike_visual")
local Pegs={inner=.0578786320984,outer=.154375910759,radius=.01589895}
local names={"front_left","front_right","rear_left","rear_right"}
local function transform(matrix,p)
    return {matrix[13]+matrix[1]*p[1]+matrix[5]*p[2]+matrix[9]*p[3],
        matrix[14]+matrix[2]*p[1]+matrix[6]*p[2]+matrix[10]*p[3],
        matrix[15]+matrix[3]*p[1]+matrix[7]*p[2]+matrix[11]*p[3]}
end
function Pegs.names() return table.clone(names) end
function Pegs.world(body,pose)
    if not M.valid_body(body) or not Visual.valid_pose(pose) then return nil end
    local root=M.sub(body.center_of_mass,M.turn(body.orientation,G.com))
    local matrices=Visual.matrices(root,body.orientation,pose)
    if not matrices then return nil end
    local out={}
    for i,name in ipairs(names) do
        local front=i<=2
        local axle=front and G.front_axle or G.rear_axle
        local sign=i%2==1 and 1 or -1
        local matrix=matrices[front and 2 or 1]
        local inner=transform(matrix,{sign*Pegs.inner,axle[2],axle[3]})
        local outer=transform(matrix,{sign*Pegs.outer,axle[2],axle[3]})
        out[name]={center=M.mul(M.add(inner,outer),.5),inner=inner,outer=outer,
            axis=M.unit(M.sub(outer,inner)),radius=Pegs.radius,side=sign==1 and "left" or "right"}
    end
    return out
end
return table.freeze(Pegs)
