-- Source-only integration tests over the actual Core, Spawn and parked owner.
-- The SDK boundaries are constructed; these tests make no native/game claim.
local BuildCore=require("./core_session_renewable_fixture")
local Chain=require("./remount_chain_fixture")
local Parked=require("./parked_bike")
local Visual=require("./bike_visual")
local Geometry=require("./bike_geometry")
local Math=require("./force_math")
local Mounted=require("./mounted_pose")
local Tests={}
local function copy(value)
    if type(value)~="table" then return value end
    local out={} for key,x in value do out[key]=copy(x) end return out
end
function Tests.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end
    local function near(a,b,why,epsilon) check(math.abs(a-b)<=(epsilon or 1e-6),why) end
    local function same_matrices(actual,expected,why)
        check(type(actual)=="table" and type(expected)=="table",why.." supplies matrices")
        for part=1,8 do
            check(type(actual[part])=="table" and type(expected[part])=="table",why.." supplies all eight parts")
            for index=1,16 do near(actual[part][index],expected[part][index],why) end
        end
    end
    local function matrices_of(snapshot)
        return snapshot and Visual.matrices(snapshot.root,snapshot.rotation,snapshot.pose) or nil
    end
    local function parked_fixture()
        local f={now=1000,world="parked-world",sets={},live={},removed={},queries=0,
            plane={a=0,b=.08,c=-.04}}
        local R={time={},level={},entities={},world={}}
        function R.time.now() return f.now end
        function R.level.current() return {name=f.world} end
        function R.entities.set(id,blueprint,transform,hidden,attached,options)
            f.sets[#f.sets+1]={id=id,matrix=copy(transform.matrix),blueprint=blueprint,
                hidden=hidden,attached=attached,solid=options and options.solid}
            if f.on_set then f.on_set(id) end
            if id==f.refuse then return false,"constructed visual refusal" end
            f.live[id]=copy(transform.matrix);return true
        end
        function R.entities.remove(id) f.removed[#f.removed+1]=id;f.live[id]=nil end
        function R.entities.clear() error("parking must remove its own IDs individually",0) end
        function R.world.raycast(from)
            f.queries+=1
            if f.no_ground then return nil end
            return vector.create(from.x,f.plane.a+f.plane.b*from.x+f.plane.c*from.z,from.z)
        end
        f.owner=Parked.new(R);f.owner:step()
        for part=1,8 do f.owner:set_bounds(part,vector.create(-.1,-.2,-.3),vector.create(.1,.2,.3)) end
        f.sample={position=vector.create(4,1,6),rotation=Math.normalized({.1,.2,-.05,.97})}
        f.pose=Visual.neutral();f.pose.steer=.3;f.pose.barspin=.7;f.pose.tailwhip=-.4
        f.pose.front_wheel_phase=1.1;f.pose.rear_wheel_phase=-.6;f.pose.crank_phase=.4
        f.pose.movement_bike_pitch=.1;f.pose.movement_bike_roll=-.12
        f.pose.movement_bike_lift=.08;f.pose.movement_bike_shift=-.04
        function f:matrices()
            local out={} for part=1,8 do out[part]=copy(self.live[part+8]) end return out
        end
        function f:leave() return self.owner:leave(self.sample,self.pose,self.world) end
        function f:advance(ms) self.now+=ms;self.owner:step() end
        return f
    end

    case("actual Core publishes only its complete accepted visual output",function()
        -- Reuse only this fixture's constructed SDK services and source-clock
        -- publication. Its sealed Core/Facade wrappers are not the Core under test.
        local w=Chain.new({real_ride=true,create=function() return newproxy(),nil,"allocated" end})
        -- The authoritative runner rebuilds this wrapper from current Core.
        -- Its raw Ride alias is deliberately inert; bind the existing exact
        -- qualified Ride source for this constructed accepted-step exercise.
        local Core=BuildCore(function(name)
            if name=="./ride_runtime" then return require("./ride_runtime_qualified_fixture") end
            return require(name)
        end)
        local R=w.R
        local live,sets,removed={},{},{}
        local peer={accepted={},hidden=0}
        local core,refusing
        function R.entities.set(id,blueprint,transform,hidden,attached,options)
            sets[#sets+1]={id=id,accepted=not (refusing and id==4),solid=options and options.solid}
            if refusing and id==4 then
                -- Cancellation while the rejected setter is returning must
                -- fence a subsequent callback for this partial visual batch.
                core:request_stop("constructed visual callback cancellation")
                return false,"constructed visual refusal"
            end
            live[id]=copy(transform.matrix);return true
        end
        function R.entities.remove(id) removed[#removed+1]=id;live[id]=nil end
        function R.entities.clear() error("the Core must retain its existing individual visual cleanup",0) end
        function R.skater.pose(_,weight)
            if weight==Mounted.PROBE_WEIGHT then error("place has a position, a rotation or both",0) end
            return true
        end
        -- The real Spawn's authored body contract is 106 kg. The reused
        -- fixture's optional Ride defaults model another mass, so publish
        -- explicit SDK-shaped observations for this actual Spawn instead.
        function R.world.physics.read(body)
            assert(body==w.body,"the actual Spawn/Follow body is retained")
            w.body_serial+=1;w.epoch=newproxy()
            return {epoch=w.epoch,serial=tostring(w.body_serial+1),time=w.body_serial/60,seconds=1/60,
                position=vector.create(0,.9,-.05),rotation={0,0,0,1},velocity=vector.create(.75,0,-.4),
                angular_velocity=vector.create(0,0,0),mass=Geometry.mass,inertia=vector.create(unpack(Geometry.inertia))}
        end
        function peer:accept_riding(sample,pose,world,now)
            -- Core guards this callback with pcall. Record evidence here and
            -- assert outside it so a swallowed assertion cannot pass a test.
            local drawn={} for part=1,8 do drawn[part]=copy(live[part]) end
            self.accepted[#self.accepted+1]={sample=copy(sample),pose=copy(pose),world=world,now=now,
                drawn=drawn,set_count=#sets,refusing=refusing==true}
        end
        function peer:hide_riding() self.hidden+=1 end
        core=Core.new(R,{qualification_only=true,session_renewable=true,peer_bikes=peer})
        check(core:prepare_backend(),"the actual current Core binds its real inert dependencies")
        check(core:request_mount(0),"one constructed local intent is accepted")
        local function tick()
            w.now+=16;w.world_tick();return core:step(16)
        end
        local report
        for _=1,240 do
            report=tick()
            if report.phase=="following" or report.stop_latched then break end
        end
        check(report and report.phase=="following","actual Core reaches a published Follow with the actual Spawn")
        check(#peer.accepted==1,"only the accepted initial follow_visual reaches the peer callback")
        local first=peer.accepted[1]
        check(first.world==w.level and first.now==w.now,"the accepted callback carries the observed local world and clock")
        same_matrices(first.drawn,Visual.from_sample(first.sample,first.pose),"initial accepted peer source matches the actual eight local part transforms")
        for _,row in sets do check(row.id>=1 and row.id<=8 and row.solid==false,"the existing local draw retains its own nonsolid eight IDs") end
        tick()
        check(#peer.accepted==2,"one following body observation publishes one accepted articulated visual")
        local following=peer.accepted[2]
        check(following.set_count>=first.set_count+8,"all eight articulated setters return before publication")
        same_matrices(following.drawn,Visual.from_sample(following.sample,following.pose),"following peer source matches its actual accepted articulation")
        refusing=true
        local before=#peer.accepted;local set_before=#sets
        report=tick()
        check(report.stop_latched and peer.hidden>=1,"a refused/cancelled visual batch immediately hides riding publication")
        check(#peer.accepted==before,"partial or cancelled follow_visual cannot publish a candidate body/articulation")
        check(#sets==set_before+4 and sets[#sets].accepted==false,"the rejected fourth part fences the rest of that visual batch")
        for _,row in peer.accepted do check(not row.refusing,"every callback came from a fully accepted local drawing") end
        core:unload()
        check(peer.hidden>=2,"unload independently revokes riding publication")
        for _,id in removed do check(id>=1 and id<=8,"local cleanup keeps its existing own-ID boundary") end
    end)
    case("parked snapshot reconstructs the measured accepted drawing",function()
        local f=parked_fixture();check(f:leave(),"all eight measured parked setters accept")
        local visual=f.owner:visual_state()
        check(visual~=nil and visual.world==f.world,"the accepted parked batch has an explicit current world")
        same_matrices(matrices_of(visual),f:matrices(),"accepted parked snapshot reconstructs every actual part")
        same_matrices(matrices_of(visual),Visual.from_sample(f.sample,f.pose),"initial parking preserves measured orientation and articulation")
        for _,row in f.sets do
            check(row.id>=9 and row.id<=16 and row.solid==false and row.hidden==false and row.attached==nil,
                "parked parts remain nonsolid and separate from riding and peer IDs")
        end
    end)
    case("parked snapshot is detached from caller and producer mutations",function()
        local f=parked_fixture();check(f:leave(),"parked drawing accepts")
        local first=f.owner:visual_state();local expected=f:matrices()
        first.root[1]+=200;first.rotation[4]=0;first.pose.steer=2
        f.pose.steer=-2;f.sample.rotation[4]=0;f.sample.position=vector.create(900,900,900)
        same_matrices(matrices_of(f.owner:visual_state()),expected,"snapshot edits and later producer edits cannot rewrite an accepted parked drawing")
    end)
    case("parked measured tolerance uses the actual normalized rotation",function()
        local f=parked_fixture()
        for i=1,4 do f.sample.rotation[i]*=1.00002 end
        local expected=Visual.from_sample(f.sample,f.pose)
        check(expected~=nil and f:leave(),"a measured quaternion within the source visual's norm tolerance accepts")
        same_matrices(matrices_of(f.owner:visual_state()),expected,"near-unit rotation keeps the exact accepted root and part transforms")
    end)
    case("partial parked batch has no publishable snapshot",function()
        local f=parked_fixture();f.refuse=12
        check(not f:leave(),"a rejected fourth parked part refuses the complete batch")
        check(f.owner:status().visible and f.owner:status().pending,"the local accepted prefix retains its normal cleanup duty")
        check(f.owner:visual_state()==nil,"a prefix cannot be advertised as a complete peer bike")
        f.refuse=nil;f:advance(500)
        check(f.owner:visual_state()~=nil,"a later complete retry becomes publishable")
        same_matrices(matrices_of(f.owner:visual_state()),f:matrices(),"retry snapshot describes exactly the complete accepted batch")
    end)
    case("partial settled replacement withdraws the previous snapshot",function()
        local f=parked_fixture();check(f:leave(),"the measured parked drawing starts complete")
        f.refuse=12;f:advance(500)
        check(f.owner:visual_state()==nil and f.owner:status().pending,"partial settling invalidates the older snapshot instead of advertising a mixed rig")
        f.refuse=nil;f:advance(500)
        check(f.owner:status().settled and f.owner:visual_state()~=nil,"only a complete accepted settled replacement is published")
        same_matrices(matrices_of(f.owner:visual_state()),f:matrices(),"settling retry preserves exactly the accepted root, rotation and neutral articulation")
    end)
    case("suspension withdraws parking until its full restoration accepts",function()
        local f=parked_fixture();check(f:leave(),"parking begins complete")
        local expected=matrices_of(f.owner:visual_state())
        f.owner:suspend();check(f.owner:visual_state()==nil,"a mount cannot advertise its suspended parked prop")
        f.refuse=12;check(not f.owner:resume(),"partial restoration remains refused")
        check(f.owner:visual_state()==nil,"a partially restored prop still has no accepted batch")
        f.refuse=nil;f:advance(500)
        same_matrices(matrices_of(f.owner:visual_state()),expected,"a complete restoration republishes the same measured parked drawing")
    end)
    case("settled snapshot includes the exact support-plane shift",function()
        local f=parked_fixture();check(f:leave(),"measured parking is accepted")
        f:advance(500)
        local visual=f.owner:visual_state()
        check(visual~=nil and f.owner:status().settled,"grounded bounds produce an accepted settled drawing")
        same_matrices(matrices_of(visual),f:matrices(),"settled snapshot reconstructs the actual shifted batch")
        local plane=f.plane;local normal=Math.unit({-plane.b,1,-plane.c})
        local lowest=math.huge
        for _,matrix in f:matrices() do
            for _,x in {-.1,.1} do for _,y in {-.2,.2} do for _,z in {-.3,.3} do
                local wx=matrix[1]*x+matrix[5]*y+matrix[9]*z+matrix[13]
                local wy=matrix[2]*x+matrix[6]*y+matrix[10]*z+matrix[14]
                local wz=matrix[3]*x+matrix[7]*y+matrix[11]*z+matrix[15]
                lowest=math.min(lowest,normal[2]*(wy-plane.a-plane.b*wx-plane.c*wz))
            end end end
        end
        near(lowest,.015,"the published settled transform preserves the actual measured 15 mm support-normal gap")
    end)
    case("unavailable ground keeps the complete measured parked drawing",function()
        local f=parked_fixture();check(f:leave(),"measured parking is accepted")
        local expected=matrices_of(f.owner:visual_state());f.no_ground=true;f:advance(500)
        check(not f.owner:status().settled,"missing support never claims a settled bike")
        same_matrices(matrices_of(f.owner:visual_state()),expected,"fall persistence retains exactly the already accepted drawing while ground streams")
    end)
    case("reentrant parked cancellation cannot publish an in-flight batch",function()
        local f=parked_fixture()
        f.on_set=function(id) if id==12 then f.owner:clear() end end
        check(not f:leave(),"a cancelled partial batch is refused")
        check(f.owner:visual_state()==nil,"the late setter return cannot revive a parked publication")
        check(#f.sets==4,"cancellation prevents the remaining parked setters")
        for _,id in f.removed do check(id>=9 and id<=16,"cancel cleanup touches only parked IDs") end
    end)
    case("world change and unload remove parked publication",function()
        local f=parked_fixture();check(f:leave(),"parking begins complete")
        f.world="next-world";f:advance(1)
        check(f.owner:visual_state()==nil,"travel withdraws the old-world drawing")
        check(f:leave(),"a new-world accepted drawing can be produced explicitly")
        f.owner:unload()
        check(f.owner:visual_state()==nil and not f:leave(),"unload fences all late parked publication")
    end)
    return {cases=cases,assertions=assertions,constructed=true,native_authority=false}
end
return Tests
