-- Exercise the real camera rig with a constructed body and SDK. The tokens
-- stand in for a single mount and the opaque physics epoch on each read.
local RideCamera=require("./ride_camera")
local Camera=require("./camera_policy")
local G=require("./bike_geometry")
local Tests={}

local function fixture()
    local w={body=newproxy(),current=true,probes={},looks={},releases=0,lines={}}
    local R={world={physics={}},camera={}}
    function R.log(line) table.insert(w.lines,line) end
    function R.world.physics.probe_batch(body,epoch,rays,options)
        table.insert(w.probes,{body=body,epoch=epoch,rays=rays,options=options})
        local result={status="available",epoch=epoch,requested_query_preset="camera",named_actor_categories_absent=true,
            owned_bodies_excluded=true,local_actor_excluded=false,budget_exhausted=false,native_casts=1,rays={{status="clear"}}}
        if w.edit then w.edit(result,rays[1]) end
        return result
    end
    function R.camera.look(eye,target,fov)
        table.insert(w.looks,{eye=eye,target=target,fov=fov})
        if w.refuse then return false,"another plugin holds the camera" end
        w.held=true
        return true
    end
    function R.camera.held()
        if not w.held then return false,"it does not hold the camera" end
        if w.waiting then return false,"waiting for the game's camera" end
        return true
    end
    function R.camera.release() w.releases+=1;w.held=false end
    local function current() return w.current end
    w.view=RideCamera.new(R)
    function w.read(i,airborne,yaw)
        local half=(yaw or 0)/2
        w.sample={epoch=newproxy(),serial=tostring(i),seconds=1/60,time=i/60,position=vector.create(10,1,-7),
            velocity=vector.zero,rotation={0,math.sin(half),0,math.cos(half)}}
        w.cue={serial=w.sample.serial,airborne=airborne==true}
    end
    function w.tick(ms)
        w.view:step(w.body,w.sample,w.cue,1000+ms,current,w.manual)
    end
    w.read(1)
    return w
end

function Tests.run(progress)
    local cases,assertions=0,0
    local function check(ok,message)
        assertions+=1
        assert(ok,message)
    end
    local function case(name,body)
        cases+=1
        local ok,why=pcall(body)
        if not ok then error(name..": "..tostring(why),0) end
        if type(progress)=="function" then progress(cases,assertions) end
    end

    case("one arm ray per measured pose",function()
        local w=fixture()
        check(#w.probes==0 and #w.looks==0,"constructing a rig touches no camera")
        w.tick(0)
        local q=w.probes[1]
        check(#w.probes==1 and q.body==w.body and q.epoch==w.sample.epoch,"exact body and epoch")
        check(q.options.query_preset=="camera" and q.options.require_named_actor_categories_absent==true,
            "the camera preset requires named actor categories absent")
        check(not q.options.require_contact and not q.options.exclude_local_actor,"no contact or actor identity request")
        check(#q.rays==1 and q.rays[1].from.z>q.rays[1].to.z,"the arm points back along local -Z")
        local look=w.looks[1]
        check(#w.looks==1 and Camera.valid_look(look.eye,look.target,look.fov),"submitted a valid pose")
        check(look.eye.z<w.sample.position.z and look.eye.y>look.target.y,"above and behind the bike")
        w.tick(5)
        check(#w.probes==1,"a duplicate read spends no extra ray")
        w.read(2)
        w.tick(17)
        check(#w.probes==2 and w.probes[2].epoch==w.sample.epoch,"next read uses its own epoch")
        w.view:stop()
        w.view:stop()
        check(w.releases==1 and not w.held,"stop is idempotent")
    end)

    case("air holds the heading and a stationary landing recentres the view",function()
        for _,yaw in ipairs({math.pi/2,-math.pi/2,math.pi}) do
            local w=fixture()
            w.tick(0)
            for i=2,121 do
                w.read(i,i<=13,yaw)
                w.tick(math.floor((i-1)*1000/60))
                if i==13 then
                    local eye=w.looks[#w.looks].eye
                    check(math.abs(eye.x-w.sample.position.x)<0.01 and eye.z<w.sample.position.z,
                        "a spin turns inside a stable airborne frame")
                end
            end
            local eye=w.looks[#w.looks].eye
            local forward=vector.create(math.sin(yaw),0,math.cos(yaw))
            check(#w.looks==121 and vector.dot(w.sample.position-eye,forward)>1,
                "the camera follows the new facing without needing pedal speed")
            w.view:stop()
        end
    end)

    case("a wall draws the eye inside the hit and clearing it eases the eye back",function()
        local w=fixture()
        w.tick(0)
        local pivot=w.probes[1].rays[1].from
        local function arm(i) return vector.magnitude(w.looks[i].eye-pivot) end
        local wall
        w.edit=function(batch,ray)
            wall=ray.from+(ray.to-ray.from)*0.5
            batch.native_casts=2
            batch.rays[1]={status="hit",fraction=0.5,position=wall,motion="unknown",
                normal_available=false,surface_velocity_available=false}
        end
        w.read(2)
        w.tick(17)
        check(#w.looks==2 and arm(2)<vector.magnitude(wall-pivot),"wall clearance is immediate")
        check(w.looks[2].fov>w.looks[1].fov and w.looks[2].fov<=84,"pulling in widens the frame within its bound")
        w.edit=nil
        w.read(3)
        w.tick(34)
        check(arm(2)<arm(3) and arm(3)<arm(1),"no snap back through the previous wall")
        check(w.looks[2].fov>=w.looks[3].fov and w.looks[3].fov>w.looks[1].fov,"no jump back to the narrow lens")
        w.view:stop()
    end)

    case("a close wall never pushes the camera through the obstruction",function()
        local w=fixture()
        w.tick(0)
        w.edit=function(batch,ray)
            batch.rays[1]={status="hit",fraction=0.08,position=ray.from+(ray.to-ray.from)*0.08}
        end
        w.read(2);w.tick(17)
        check(#w.looks==1 and w.releases==1 and not w.held,"return control when there is no safe arm")
        w.read(3);w.tick(34)
        check(#w.probes==2 and w.releases==1,"do not fight for control after handing it back")
    end)

    case("a manual separates the wheels without swinging through the flip",function()
        local w=fixture()
        local last,at_pop=0,nil
        for i=1,200 do
            w.manual=i>1 and i<=60 and 1 or 0
            local flying=i>60 and i<=100
            w.read(i,flying)
            if flying then
                local half=(i-60)*math.pi/40
                w.sample.rotation={math.sin(half),0,0,math.cos(half)}
            end
            w.tick(math.floor((i-1)*1000/60))
            local eye=w.looks[i].eye
            local ray=w.probes[i].rays[1]
            local angle=math.atan2(ray.from.x-eye.x,ray.from.z-eye.z)
            check(math.abs(angle-last)<math.rad(1.5),"a wheel change cannot yank the eye")
            check(vector.magnitude(vector.cross(eye-ray.from,ray.to-ray.from))<0.001,"the tested ray includes the shoulder")
            if i==60 then
                at_pop=angle
                check(angle>math.rad(19) and angle<=math.rad(22),"both wheels visible from the side")
            elseif flying then
                check(math.abs(angle-at_pop)<0.001,"hold the view while the bike pitches over")
            end
            last=angle
        end
        check(math.abs(last)<0.001,"return behind the bike after landing")
        w.view:stop()
    end)

    case("a stationary rear contact leaves room below the tyre",function()
        local w=fixture()
        w.tick(0)
        local look=w.looks[1]
        local contact=w.sample.position+vector.create(0,-G.com[2],G.rear_axle[3]-G.com[3])
        local forward=vector.normalize(look.target-look.eye)
        local up=vector.normalize(vector.cross(forward,vector.create(1,0,0)))
        local offset=contact-look.eye
        local height=vector.dot(up,offset)/(vector.dot(forward,offset)*math.tan(math.rad(look.fov)*0.5))
        check(height>-0.84 and height<-0.2,"at least eight percent of the image below the contact")
        w.view:stop()
    end)

    case("an obstruction behind the bike still leaves both tyres in the picture",function()
        for _,fraction in ipairs({0.85,0.70,0.55,0.47,0.42}) do
            local w=fixture()
            w.edit=function(batch,ray)
                batch.rays[1]={status="hit",fraction=fraction,position=ray.from+(ray.to-ray.from)*fraction}
            end
            w.tick(0)
            local look=w.looks[1]
            local forward=vector.normalize(look.target-look.eye)
            local up=vector.normalize(vector.cross(forward,vector.create(1,0,0)))
            for _,axle in ipairs({G.front_axle,G.rear_axle}) do
                local center=w.sample.position+vector.create(0,axle[2]-G.com[2],axle[3]-G.com[3])
                for i=0,35 do
                    local theta=math.rad(10*i)
                    local offset=center+vector.create(0,math.sin(theta),math.cos(theta))*G.wheel_radius-look.eye
                    local height=vector.dot(up,offset)/(vector.dot(forward,offset)*math.tan(math.rad(look.fov)*0.5))
                    check(height>=-0.90 and height<=0.90,"wheel cut off at "..fraction.." height "..height)
                end
            end
            w.view:stop()
        end
    end)

    case("a missing or mismatched presentation cannot move the view",function()
        for _,cue in ipairs({false,{serial="2",airborne=false},{serial="1"}}) do
            local w=fixture()
            w.cue=cue or nil
            w.tick(0)
            check(#w.probes==0 and #w.looks==0,"wait for the measured body's presentation")
            w.view:stop()
            check(w.releases==0,"a rig without a request has nothing to release")
        end
    end)

    case("incomplete probe evidence never counts as clear space",function()
        for _,edit in ipairs({
            function(b) b.status="unavailable" end,
            function(b) b.epoch=newproxy() end,
            function(b) b.requested_query_preset="terrain" end,
            function(b) b.named_actor_categories_absent=false end,
            function(b) b.owned_bodies_excluded=false end,
            function(b) b.budget_exhausted=true end,
            function(b) b.native_casts=0 end,
            function(b) b.native_casts=3 end,
            function(b) b.rays={} end,
            function(b) b.rays[2]={status="clear"} end,
            function(b) b.rays[1].status="unavailable" end,
            function(b) b.rays[1]={status="hit",fraction=0.5} end,
            function(b,ray) b.rays[1]={status="hit",fraction=0.5,position=ray.from+vector.create(10,0,0)} end,
        }) do
            local w=fixture()
            w.edit=edit
            w.tick(0)
            check(#w.probes==1 and #w.looks==0,"decline an uncertified or unrelated ray")
            w.view:stop()
        end
    end)

    case("a stale read or failed query gives the view back",function()
        for _,duplicate in ipairs({false,true}) do
            local w=fixture()
            w.tick(0)
            w.read(2)
            w.tick(17)
            w.edit=function(b) b.status="unavailable" end
            for _,i in ipairs({3,4,5,6,7,8,9,10}) do
                if not duplicate then w.read(i) end
                w.tick(17*(i-1))
            end
            check(w.releases==1 and not w.held,"stale evidence expires the previous view")
            w.view:stop()
            check(w.releases==1,"later dismount cannot release twice")
        end
    end)

    case("a cancelled mount cannot publish after a probe",function()
        local w=fixture()
        w.edit=function() w.current=false end
        w.tick(0)
        check(#w.probes==1 and #w.looks==0,"recheck ownership after the call")
        w.view:stop()
        check(w.releases==0,"nothing was submitted")
    end)

    case("an owner refusal is local to the camera",function()
        local w=fixture()
        w.refuse=true
        w.tick(0)
        check(#w.looks==1 and not w.held,"a refused request returns to the ride")
        w.read(2)
        w.tick(17)
        check(#w.looks==1,"no request loop against another owner")
        w.view:stop()
    end)

    case("the first request can wait for the renderer",function()
        local w=fixture()
        w.waiting=true
        w.tick(0)
        w.read(2)
        w.tick(17)
        w.waiting=false
        w.read(3)
        w.tick(34)
        check(w.releases==0 and w.held and #w.looks>=2,"a short presentation delay is recoverable")
        w.view:stop()
        check(w.releases==1,"release the confirmed camera")
    end)
    return {cases=cases,assertions=assertions,native_actions=0}
end

return Tests
