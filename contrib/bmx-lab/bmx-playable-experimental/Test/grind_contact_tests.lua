-- Constructed peg contacts exercise the coupled solver, not native rails or
-- in-game grind behavior. Every final velocity is rebuilt from its impulses.
local Contact=require("./grind_contact")
local M=require("./force_math")
local T={}
local H=1/60
local GRAVITY={0,-9.8,0}
local function body()
    return {mass=100,inertia_body={25,30,20},orientation={0,0,0,1},center_of_mass={0,1,0},
        linear_velocity={0,0,4},angular_velocity={0,0,0}}
end
local function pair()
    return {{point={0,0,-.5},normal={0,1,0},tangent={0,0,1},surface_velocity={0,0,0},separation=0,friction=.12},
        {point={0,0,.5},normal={0,1,0},tangent={0,0,1},surface_velocity={0,0,0},separation=0,friction=.12}}
end
local function close(a,b,tolerance) return math.abs(a-b)<=(tolerance or 1e-6) end
local function vclose(a,b,tolerance) return M.length(M.sub(a,b))<=(tolerance or 1e-6) end
local function final(b,result,gravity)
    local out=M.copy(b)
    out.linear_velocity=M.add(M.add(b.linear_velocity,M.mul(gravity or GRAVITY,H)),M.mul(result.linear_impulse,1/b.mass))
    out.angular_velocity=M.add(b.angular_velocity,M.tensor(b,result.angular_impulse,true))
    return out
end
local function energy(b)
    return .5*b.mass*M.dot(b.linear_velocity,b.linear_velocity)+.5*M.dot(b.angular_velocity,M.tensor(b,b.angular_velocity,false))
end
local function same(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~="table" then return a==b end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
function T.run()
    local n,cases=0,0
    local function check(ok,why) n+=1 assert(ok,why) end
    local function case(name,fn)
        cases+=1
        local ok,why=pcall(fn)
        assert(ok,name..": "..tostring(why))
    end
    local function physical(b,contacts,result,gravity)
        check(result.valid,"the contact solve is valid: "..result.issue)
        local after=final(b,result,gravity)
        for i,c in ipairs(contacts) do
            if c.separation<=.005 and c.separation>=-.03 or c.normal_target_speed~=nil then
                local relative=M.sub(M.point_velocity(after,c.point),c.surface_velocity)
                local normal,tangent=M.dot(relative,c.normal),M.dot(relative,c.tangent)
                local lateral=M.dot(relative,M.cross(c.normal,c.tangent))
                check(normal>=(c.normal_target_speed or 0)-2e-7,"peg "..i.." respects the normal speed target after friction")
                check(result.normal_impulse[i]>=0,"the peg never attracts")
                local friction=math.sqrt(result.friction_impulse[i]^2+result.lateral_impulse[i]^2)
                check(friction<=c.friction*result.normal_impulse[i]+1e-7,"both sliding directions share one friction disk")
                check(result.friction_impulse[i]*tangent+result.lateral_impulse[i]*lateral<=1e-7,"friction opposes final sliding velocity")
            end
        end
        check(vclose(result.force,M.mul(result.linear_impulse,1/H)),"force is the impulse over one native step")
        check(vclose(result.torque,M.mul(result.angular_impulse,1/H)),"torque is the angular impulse over one native step")
        return after
    end
    case("one offset peg keeps support after sliding friction",function()
        local b,c=body(),pair()
        c[1].separation=.1
        local out=Contact.solve(b,c)
        local after=physical(b,c,out)
        check(out.active and out.normal_impulse[1]==0 and out.friction_impulse[1]==0,"only the touching peg contributes")
        check(close(M.dot(M.point_velocity(after,c[2].point),c[2].normal),0,2e-7),"the old one-pass normal/friction coupling is removed")
        check(M.point_velocity(after,c[2].point)[3]>0,"sliding friction does not reverse the peg")
        local predicted=M.copy(b) predicted.linear_velocity=M.add(b.linear_velocity,M.mul(GRAVITY,H))
        check(energy(after)<=energy(predicted)+1e-7,"a static rail adds no energy")
    end)
    case("a symmetric pair shares one gravity load",function()
        local b,c=body(),pair()
        b.linear_velocity={0,0,0}
        local out=Contact.solve(b,c)
        physical(b,c,out)
        check(close(out.normal_impulse[1],100*9.8*H/2),"rear receives half the stationary load")
        check(close(out.normal_impulse[2],out.normal_impulse[1]),"front receives the other half")
        check(close(out.force[2],980) and vclose(out.torque,{0,0,0}),"gravity is supported once without an invented torque")
        check(close(out.friction_impulse[1]+out.friction_impulse[2],0),"stationary pegs add no sliding force")
    end)
    case("two sliding pegs include load transfer",function()
        local b,c=body(),pair()
        local out=Contact.solve(b,c)
        local after=physical(b,c,out)
        check(close(out.force[2],980),"both normals together support the body")
        check(out.normal_impulse[1]~=out.normal_impulse[2],"friction redistributes load about the center of mass")
        check(after.linear_velocity[3]>0 and after.linear_velocity[3]<4,"sliding slows smoothly")
        check(close(after.angular_velocity[1],0,2e-7),"both pegs stay supported rather than pitching through the rail")
        local reversed=Contact.solve(b,{c[2],c[1]})
        check(reversed.valid and vclose(reversed.force,out.force,2e-5) and vclose(reversed.torque,out.torque,2e-5),"peg order does not change the solved motion")
    end)
    case("small slip sticks without reversing",function()
        local b,c=body(),pair()
        for _,speed in ipairs({.001,-.001,0}) do
            b.linear_velocity={0,0,speed}
            local out=Contact.solve(b,c)
            local after=physical(b,c,out)
            check(math.abs(after.linear_velocity[3])<2e-7,"small relative slip reaches rest")
            check(math.abs(out.speed)<2e-7,"reported speed is the solved relative rail speed")
        end
    end)
    case("a translating rail preserves the same relative solve",function()
        local b,c=body(),pair()
        local base=Contact.solve(b,c)
        local shift={2,1,3}
        b.linear_velocity=M.add(b.linear_velocity,shift)
        for _,contact in ipairs(c) do contact.surface_velocity=M.copy(shift) end
        local out=Contact.solve(b,c)
        physical(b,c,out)
        check(vclose(out.force,base.force) and vclose(out.torque,base.torque),"uniform translation changes neither impulse")
        check(close(out.speed,base.speed),"speed is relative to the rail")
    end)
    case("a sloped moving rail shares coupled support",function()
        local b,c=body(),pair()
        local angle=.35
        local q={math.sin(angle/2),0,0,math.cos(angle/2)}
        local shift={1,.2,-.5}
        b.orientation=q
        b.linear_velocity=M.add(M.turn(q,{0,0,4}),shift)
        for _,contact in ipairs(c) do
            contact.point=M.add(b.center_of_mass,M.turn(q,M.sub(contact.point,b.center_of_mass)))
            contact.normal=M.turn(q,contact.normal)
            contact.tangent=M.turn(q,contact.tangent)
            contact.surface_velocity=M.copy(shift)
        end
        local out=Contact.solve(b,c)
        physical(b,c,out)
        check(out.active and out.speed>0,"the pair slides along the measured sloped surface")
    end)
    case("same-side pegs resist measured sideways slip",function()
        local b,c=body(),pair()
        b.linear_velocity={.5,0,4}
        for _,contact in ipairs(c) do contact.point[1]=.15 end
        local out=Contact.solve(b,c)
        local after=physical(b,c,out)
        check(math.abs(out.lateral_impulse[1])+math.abs(out.lateral_impulse[2])>0,"sideways slip produces lateral friction")
        check(after.linear_velocity[1]<b.linear_velocity[1],"actual sideways travel is slowed")
        local predicted=M.copy(b) predicted.linear_velocity=M.add(b.linear_velocity,M.mul(GRAVITY,H))
        check(energy(after)<=energy(predicted)+1e-7,"the coupled normal and friction response creates no energy")
        local shift={2,-.2,3}
        b.linear_velocity=M.add(b.linear_velocity,shift)
        for _,contact in ipairs(c) do contact.surface_velocity=M.copy(shift) end
        local translated=Contact.solve(b,c)
        physical(b,c,translated)
        check(vclose(translated.force,out.force) and vclose(translated.torque,out.torque),"lateral friction also follows measured surface motion")
    end)
    case("lateral friction damps spin without aligning the bike",function()
        local b,c=body(),pair()
        b.linear_velocity={0,0,0}
        b.angular_velocity={0,3,0}
        for _,contact in ipairs(c) do contact.point[1]=.15 end
        local out=Contact.solve(b,c)
        local after=physical(b,c,out)
        check(out.lateral_impulse[1]*out.lateral_impulse[2]<0,"opposite point velocities get opposite lateral friction")
        check(after.angular_velocity[2]<3 and after.angular_velocity[2]>0,"friction damps the observed yaw spin without reversing it")
        b.angular_velocity={0,0,0}
        out=Contact.solve(b,c)
        physical(b,c,out)
        check(math.abs(out.torque[2])<1e-6,"stationary pegs receive no yaw alignment torque")
    end)
    case("diagonal sliding uses one shared grip limit",function()
        local b,c=body(),pair()
        b.linear_velocity={3,0,4}
        local out=Contact.solve(b,c)
        physical(b,c,out)
        for i=1,2 do
            local magnitude=math.sqrt(out.friction_impulse[i]^2+out.lateral_impulse[i]^2)
            check(close(magnitude,c[i].friction*out.normal_impulse[i],1e-6),"sliding peg "..i.." spends one Coulomb limit")
            check(math.abs(out.friction_impulse[i])<magnitude and math.abs(out.lateral_impulse[i])<magnitude,"neither direction gets the whole budget separately")
        end
    end)
    case("separated and opening pegs never glue to the rail",function()
        for _,gap in ipairs({.005001,-.030001}) do
            local b,c=body(),pair()
            for _,contact in ipairs(c) do contact.separation=gap end
            local out=Contact.solve(b,c)
            check(out.valid and not out.active,"outside the contact window is inactive")
            check(vclose(out.force,{0,0,0}) and vclose(out.torque,{0,0,0}),"no speculative contact force")
        end
        local b,c=body(),pair()
        b.linear_velocity={0,2,4}
        local out=Contact.solve(b,c)
        physical(b,c,out)
        check(not out.active and vclose(out.force,{0,0,0}),"a hop away is not pulled back")
    end)
    case("the contact window includes its exact boundaries",function()
        for _,gap in ipairs({.005,-.03}) do
            local b,c=body(),pair()
            for _,contact in ipairs(c) do contact.separation=gap end
            local out=Contact.solve(b,c)
            physical(b,c,out)
            check(out.active,"the authored boundary remains contact")
        end
    end)
    case("a positive gap removes only excess closing speed",function()
        local b,c=body(),pair()
        b.linear_velocity={0,-3,4}
        local gap=.025
        for _,contact in ipairs(c) do
            contact.separation=gap
            contact.normal_target_speed=-gap/H
        end
        local out=Contact.solve(b,c)
        local after=physical(b,c,out)
        check(out.active and close(after.linear_velocity[2],-gap/H),"the approach still descends toward the rail")
        check(close(out.linear_impulse[2],b.mass*(-gap/H-(b.linear_velocity[2]+GRAVITY[2]*H))),"only excess descent is removed")
        check(out.friction_impulse[1]==0 and out.friction_impulse[2]==0 and close(after.linear_velocity[3],4),"a positive gap has no sliding friction")
        local predicted=M.copy(b) predicted.linear_velocity=M.add(b.linear_velocity,M.mul(GRAVITY,H))
        check(energy(after)<energy(predicted),"actual unshifted contact work removes energy")
        for _,contact in ipairs(c) do contact.normal_target_speed=nil end
        local inactive=Contact.solve(b,c)
        check(inactive.valid and not inactive.active and vclose(inactive.force,{0,0,0}),"a positive gap without a target stays inactive")
    end)
    case("an approach neither attracts nor slows acceptable descent",function()
        for _,speed in ipairs({-1,0,2}) do
            local b,c=body(),pair()
            b.linear_velocity={0,speed,4}
            for _,contact in ipairs(c) do contact.separation=.025 contact.normal_target_speed=-1.5 end
            local out=Contact.solve(b,c)
            physical(b,c,out)
            check(not out.active and vclose(out.force,{0,0,0}) and vclose(out.torque,{0,0,0}),"no impulse is needed at initial descent "..speed)
        end
    end)
    case("offset approach support remains coupled and dissipative",function()
        local b,c=body(),pair()
        b.linear_velocity={0,-3,4}
        c[1].separation=.2
        c[2].separation=.025 c[2].normal_target_speed=-1.5
        local out=Contact.solve(b,c)
        local after=physical(b,c,out)
        check(close(M.point_velocity(after,c[2].point)[2],-1.5,2e-7),"the target applies at the peg, including rotation")
        check(out.friction_impulse[2]==0,"offset approach still has no premature friction")
        local predicted=M.copy(b) predicted.linear_velocity=M.add(b.linear_velocity,M.mul(GRAVITY,H))
        check(energy(after)<=energy(predicted)+1e-7,"offset approach has no energy gain")
    end)
    case("approach target bounds are explicit",function()
        local invalid={{.025,.001},{.025,-10.001},{.025,math.huge},{.025,0/0},{.150001,-1},{0,-1},{-.01,-1}}
        for i,values in ipairs(invalid) do
            local b,c=body(),pair()
            c[1].separation=values[1] c[1].normal_target_speed=values[2]
            local out=Contact.solve(b,c)
            check(not out.valid and out.issue=="invalid_contact","invalid approach "..i.." refuses")
            check(vclose(out.force,{0,0,0}) and vclose(out.torque,{0,0,0}),"invalid approach returns no partial force")
        end
        for _,target in ipairs({-10,0}) do
            local b,c=body(),pair()
            for _,contact in ipairs(c) do contact.separation=.15 contact.normal_target_speed=target end
            local out=Contact.solve(b,c)
            physical(b,c,out)
            check(out.valid,"the exact distance and target bounds are accepted")
        end
    end)
    case("frictionless and reversed tangents retain support",function()
        local b,c=body(),pair()
        for _,contact in ipairs(c) do contact.friction=0 end
        local out=Contact.solve(b,c)
        local after=physical(b,c,out)
        check(close(after.linear_velocity[3],4) and out.friction_impulse[1]==0 and out.friction_impulse[2]==0,"no friction means no tangential braking")
        c=pair()
        local baseline=Contact.solve(b,c)
        c[2].tangent={0,0,-1}
        out=Contact.solve(b,c)
        physical(b,c,out)
        check(vclose(out.force,baseline.force) and close(out.speed,baseline.speed),"tangent sign changes the scalar impulse, not motion")
    end)
    case("malformed contacts and incompatible rails refuse all force",function()
        local edits={
            function(c)c[1].normal={0,-1,0}end,
            function(c)c[1].normal={0,2,0}end,
            function(c)c[1].tangent={0,1,0}end,
            function(c)c[1].tangent={1,0,0}end,
            function(c)c[1].surface_velocity={0,0,51}end,
            function(c)c[1].point={0,0,0/0}end,
            function(c)c[1].separation=math.huge end,
            function(c)c[1].friction=-1 end,
            function(c)c[2]=nil end,
            function(c)c.extra=true end,
        }
        for i,edit in ipairs(edits) do
            local c=pair() edit(c)
            local out=Contact.solve(body(),c)
            check(not out.valid and not out.active,"invalid contact "..i.." refuses")
            check(vclose(out.linear_impulse,{0,0,0}) and vclose(out.angular_impulse,{0,0,0}),"invalid contact "..i.." returns no partial impulse")
        end
        local b=body() b.angular_velocity[1]=math.huge
        check(not Contact.solve(b,pair()).valid,"nonfinite body refuses")
        check(not Contact.solve(body(),pair(),nil,1/30).valid,"only the native step is supported")
        check(not Contact.solve(body(),pair(),{0,math.huge,0}).valid,"nonfinite gravity refuses")
    end)
    case("force and torque caps refuse without clipping",function()
        local b,c=body(),pair()
        b.linear_velocity={0,-100,0}
        local out=Contact.solve(b,c)
        check(not out.valid and out.issue=="force_limit","a huge impact exceeds the force cap")
        check(vclose(out.force,{0,0,0}) and vclose(out.torque,{0,0,0}),"force overflow does not become a smaller plausible push")
        b=body() b.inertia_body={1000,1000,1000} b.linear_velocity={0,-2,0}
        c[1].separation=.1 c[2].point={2,0,0}
        out=Contact.solve(b,c)
        check(not out.valid and out.issue=="torque_limit","a long lever exceeds the torque cap")
        check(vclose(out.force,{0,0,0}) and vclose(out.torque,{0,0,0}),"torque overflow leaves no partial force")
    end)
    case("solver inputs remain immutable and repeatable",function()
        local b,c,g=body(),pair(),M.copy(GRAVITY)
        local old_b,old_c,old_g=M.copy(b),M.copy(c),M.copy(g)
        local first=Contact.solve(b,c,g,H)
        local second=Contact.solve(b,c,g,H)
        check(first.valid and same(first,second),"the same observation gives the same output")
        check(same(b,old_b) and same(c,old_c) and same(g,old_g),"body, contacts and gravity are unchanged")
    end)
    return {cases=cases,assertions=n,native_authority=false,constructed=true}
end
return T
