-- Round eighteen's landing rays, Ride's side (the round's contract R1 to R6; its tests T1, T2, T3 and T13's Ride
-- side). The real Ride, Contact, Mapping, trick adapter and measured landing over an integrated body on flat ground
-- at y = 0, with the real Core's per-serial batch counter (bike_runtime_core.lua probe_batch_adapter) in front of the
-- constructed probe, so a fifth batch in one serial stops the ride here as it does in the game. Every SDK, body, ray
-- and receipt below is CONSTRUCTED; none of it is game evidence.
local Fixtures=require("./ride_runtime_tests")
local Core=require("./bike_runtime_core")
local Identity=require("./lease_identity")
local Forces=require("./forces")
local Stage=require("./force_stage")
local Adapter=require("./trick_adapter")
local World=require("./sim_world")
local M=require("./force_math")
local Tests={}
local REACH=5
local function copy(v)
    if type(v)~="table" then return v end
    local out={} for k,c in pairs(v) do out[k]=copy(c) end return out
end
local function inc(v)
    local out,carry={},1
    for i=#v,1,-1 do local n=string.byte(v,i)-48+carry;out[i]=string.char(48+n%10);carry=n>=10 and 1 or 0 end
    return (carry==1 and "1" or "")..table.concat(out)
end
local function fixture()
    local f
    -- The real trick adapter, every method passed through to it; its preview is handed the step's frozen frame,
    -- contact.landing in frame.contact, which is where the adapter reads it, so the tests read it there too.
    local real=Adapter.new()
    local adapter=setmetatable({},{__index=function(_,key)
        local value=real[key]
        if type(value)~="function" then return value end
        if key=="preview" then
            return function(_,frame,...)
                f.contacts[frame.serial]=frame.contact
                return value(real,frame,...)
            end
        end
        return function(_,...) return value(real,...) end
    end})
    local stage=Stage.new()
    f=Fixtures.fixture({actual_contact=true,models={tricks=false,force=stage,accepted_barspin=adapter}})
    f.force=stage
    assert(f.category_lane,"this suite must reach the actual named-category lane")
    f.contacts={}
    f.adapter=real
    f.body_model=World.place(World.terrain.flat(),{speed=0})
    f.integrating={force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
    local original_sample=f.sample
    function f.sample()
        local value=original_sample()
        local b=f.body_model
        value.position=vector.create(b.center_of_mass[1],b.center_of_mass[2],b.center_of_mass[3])
        value.velocity=vector.create(b.linear_velocity[1],b.linear_velocity[2],b.linear_velocity[3])
        value.angular_velocity=vector.create(b.angular_velocity[1],b.angular_velocity[2],b.angular_velocity[3])
        value.rotation=copy(b.orientation)
        return value
    end
    f.native,f.rows,f.commands={},{},{}
    f.next_sequence="9007199254745001"
    -- Every batch the counter let through, in order, by serial: {count, rays, velocity}.
    f.batches={}
    local function batch(epoch,rows)
        return {status="available",epoch=epoch,rays=rows,native_casts=#rows,budget_exhausted=false,
            local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true}
    end
    local function probe(epoch,rays,settings)
        assert(epoch==f.read.epoch and settings.require_contact==true and settings.query_preset=="camera"
            and settings.require_named_actor_categories_absent==true,"actual current contact query")
        local list=f.batches[f.serial] or {}
        f.batches[f.serial]=list
        list[#list+1]={count=#rays,rays=rays,velocity=f.read.velocity}
        -- 1: a wheel ray read again on its own (ride_runtime.lua's slow path after contact_measurement_unavailable).
        if not (#rays==1 or #rays==2 or #rays==3 or #rays==20 or #rays==16 or #rays==4) then error("unexpected query count "..#rays) end
        if #rays==2 and f.on_wheel then
            local out=f.on_wheel(epoch,rays)
            if out~=nil then return out end
        end
        if #rays==16 and f.on_landing then
            local out=f.on_landing(epoch,rays)
            if out~=nil then return out end
        end
        -- Exact segment and plane intersections, for every lane.
        local rows={}
        for i,ray in ipairs(rays) do
            local dy=ray.to.y-ray.from.y
            local fraction=math.abs(dy)>1e-9 and -ray.from.y/dy or -1
            if fraction>=0 and fraction<=1 then
                rows[i]={status="hit",fraction=fraction,position=ray.from+(ray.to-ray.from)*fraction,
                    normal_available=true,normal=vector.create(0,1,0),surface_velocity_available=true,
                    surface_velocity=vector.create(0,0,0),motion="measured"}
            else rows[i]={status="clear"} end
        end
        return batch(epoch,rows)
    end
    -- The real Core's counter, with the constructed probe behind it. Its stop is Core's: the ride ends with its reason.
    local counter=Core.probe_batch_adapter(Identity,function() return true end,function() return f.serial end,
        function(epoch,rays,settings) return table.pack(pcall(probe,epoch,rays,settings)) end,
        function() return true end,function(why) f.core_stop=f.core_stop or why;f.ride:stop(why) end,true)
    function f.api.probe_batch(epoch,rays,settings) return counter(epoch,rays,settings) end
    local function refresh()
        for _,r in ipairs(f.native) do
            if r.outcome=="queued" and Identity.compare(f.serial,r.produced)>=0 then r.outcome="applied" end
            if r.outcome=="applied" and not r.successor and Identity.compare(f.serial,r.produced)>0 then r.successor=copy(f.sample()) end
        end
    end
    function f.api.submit(epoch,command)
        refresh();assert(epoch==f.read.epoch,"current constructed admission")
        f.next_sequence=inc(f.next_sequence)
        local row={sequence=f.next_sequence,requested=f.serial,produced=inc(f.serial),outcome="queued"}
        f.rows[row.sequence]=row;f.native[#f.native+1]=row;f.commands[#f.commands+1]=copy(command)
        f.next_packet={force={command.force.x,command.force.y,command.force.z},
            torque={command.torque.x,command.torque.y,command.torque.z},hop_impulse={0,0,0}}
        if command.impulse then f.next_packet.hop_impulse={command.impulse.x,command.impulse.y,command.impulse.z} end
        return true,nil,row.sequence
    end
    function f.api.receipt(sequence)
        refresh();local r=f.rows[sequence];assert(r,"exact retained receipt")
        local applied=r.outcome=="applied"
        return {sequence=r.sequence,requested_serial=r.requested,produced_serial=applied and r.produced or "0",
            outcome=r.outcome,force_attempted=applied,torque_attempted=applied,retained=false,quarantined=false,
            cleanup_disposition="none",successor=r.successor}
    end
    function f.api.acknowledge(sequence)
        refresh();assert(f.native[1] and f.native[1].sequence==sequence,"oldest-first acknowledgement")
        table.remove(f.native,1);return true
    end
    -- One measured step. gap: serials the native ran without Ride seeing them (a hitch), each integrated.
    function f.tick(selection,quick,gap)
        if f.started then
            for _=1,1+(gap or 0) do
                f.body_model=World.integrate(f.body_model,f.integrating,Forces.tuning().gravity,Forces.native_seconds)
                f.integrating=f.next_packet or {force={0,0,0},torque={0,0,0},hop_impulse={0,0,0}}
                f.next_packet=nil
            end
            f.advance(1+(gap or 0))
        end
        f.started=true
        f.pad.buttons.right_stick=quick==true
        -- "no_hand" is LB and RB with the stick back (the Suicide No Hander), held as a pose.
        local no_hand=selection=="no_hand"
        f.pad.right_x=0;f.pad.right_y=no_hand and -1 or 0
        f.pad.buttons.lb=no_hand;f.pad.buttons.rb=no_hand
        local result=f.observe()
        f.latest=result
        return result
    end
    return f
end
-- Primes on the ground, pops an R3 hop and rides until 10 steps after the touch. pad(i) gives the selection on
-- the i-th air step. Returns the rows of every step from the pop: {serial, row, contact}.
local function hop(f,check,pad,before)
    for _=1,8 do check(not f.tick().stop_requested,"neutral ground primes the actual models") end
    local popped=f.tick(nil,true)
    check(not popped.stop_requested and f.commands[#f.commands].impulse~=nil,"R3 pops")
    local steps,air,touch={},0,nil
    for i=1,150 do
        local gap=before and before(i,air) or nil
        local row=f.tick(pad and air>0 and pad(air) or nil,nil,gap)
        local contact=f.contacts[f.serial]
        if not row.stop_requested then assert(contact~=nil,"the trick adapter previewed serial "..f.serial) end
        steps[#steps+1]={serial=f.serial,row=row,contact=contact}
        if row.stop_requested then break end
        if not contact.grounded then air+=1 elseif air>0 and not touch then touch=i end
        if touch and i>=touch+10 then break end
    end
    return steps,air
end
local function counts_of(list)
    local out={}
    for i,b in ipairs(list or {}) do out[i]=b.count end
    return table.concat(out,",")
end
function Tests.run()
    local cases,assertions=0,0
    local function check(v,why) assertions+=1;assert(v,why) end
    local function case(name,fn)
        cases+=1;local ok,why=pcall(fn);if not ok then error(name..": "..tostring(why),0) end
    end
    -- T1. The batch cap. Core stops the ride on a fifth batch in one native serial, and an air step can already ask
    -- for four: the wheels, the tripwire (every second serial), the pegs (every air step whose pose is not turning)
    -- and the faces ahead. A held No Hander leaves the pegs cast on every air step, so half the air serials have the
    -- tripwire and the pegs both, and there the landing batch must not be cast.
    case("T1: the landing batch never makes a fifth batch in a serial, over a hop with a held No Hander",function()
        local f=fixture()
        local steps,air=hop(f,check,function() return "no_hand" end)
        check(f.core_stop==nil,"no batch was refused by Core's counter: "..tostring(f.core_stop))
        check(air>=30,"a full hop: "..air.." air steps")
        local both,landed,most=0,0,0
        for _,step in ipairs(steps) do
            local list=f.batches[step.serial]
            check(not step.row.stop_requested,"the ride goes on: "..tostring(step.row.issue))
            most=math.max(most,#list)
            local pattern=counts_of(list)
            if not step.contact.grounded then
                if pattern:find("3",1,true) and pattern:find("20",1,true) then
                    both+=1
                    check(not pattern:find("16",1,true),"tripwire and pegs both cast: no landing batch, "..pattern)
                end
                if pattern:find("16",1,true) then
                    landed+=1
                    -- The order stays wheel, tripwire, peg, landing, ahead.
                    check(pattern=="2,16,4" or pattern=="2,3,16,4" or pattern=="2,20,16,4","landing batch in its place: "..pattern)
                end
            else check(not pattern:find("16",1,true),"no landing batch on the ground: "..pattern) end
        end
        check(most<=4,"never more than 4 batches a serial: "..most)
        check(both>=10 and landed>=10,string.format("both kinds of air serial seen: %d full, %d with a landing batch",both,landed))
        local counts=steps[#steps].row.model.accepted_barspin.counts
        check(counts.started_no_hander>=1,"the No Hander was held: "..tostring(counts.started_no_hander))
        f.ride:stop("constructed cap cleanup")
    end)
    -- T3. The path: 16 rays, 8 a hub, front hub first, each the chord of the tyre bottom's flight under gravity from
    -- p(T*c[k]/16) to p(T*c[k+1]/16) for the cumulative weights c = 0, 1, 2, 3, 4, 6, 8, 12, 16 (amendment 2, R3':
    -- four chords of T/16, two of T/8, two of T/4), with T the time to fall LANDING_REACH = 5 m from the hub's speed now.
    -- The weights are written out here, not read from Ride: four even chords, or the same weights in another order,
    -- put the endpoints elsewhere.
    local WEIGHTS={0,1,2,3,4,6,8,12,16}
    case("T3: the 16 rays are the chords of the tyres' path until a 5 m fall, short ones first",function()
        local f=fixture()
        local steps=hop(f,check)
        local gravity=f.force.tuning.gravity
        local down=M.unit(gravity)
        local g=M.length(gravity)
        local r=World.wheel_radius
        local seen=0
        for _,step in ipairs(steps) do
            local list=f.batches[step.serial]
            local landing=step.contact.landing
            if landing and not landing.carried and landing.status=="available" then
                seen+=1
                local wheel,path=list[1],nil
                for _,b in ipairs(list) do if b.count==16 then path=b end end
                check(wheel.count==2 and path~=nil,"a wheel batch and a 16-ray landing batch: "..counts_of(list))
                local v={path.velocity.x,path.velocity.y,path.velocity.z}
                local up=-M.dot(v,down)
                local T=(up+math.sqrt(up*up+2*g*REACH))/g
                check(math.abs(landing.T-T)<1e-9 and landing.reach==REACH and math.abs(landing.radius-r)<1e-9,
                    string.format("T %.6f from a 5 m reach, against %.6f",T,landing.T))
                check(#landing.rows==16 and #path.rays==16,"16 rows and 16 rays")
                for hub=1,2 do
                    local c=wheel.rays[hub].from
                    local p0=M.add({c.x,c.y,c.z},M.mul(down,r))
                    for k=1,8 do
                        local i=(hub-1)*8+k
                        local ray,row=path.rays[i],landing.rows[i]
                        local function at(t) return M.add(M.add(p0,M.mul(v,t)),M.mul(gravity,.5*t*t)) end
                        local c0,c1=WEIGHTS[k],WEIGHTS[k+1]
                        local a,b=at(T*c0/16),at(T*c1/16)
                        check(M.length(M.sub({ray.from.x,ray.from.y,ray.from.z},a))<1e-4
                            and M.length(M.sub({ray.to.x,ray.to.y,ray.to.z},b))<1e-4,
                            string.format("ray %d runs from p(T*%d/16) to p(T*%d/16)",i,c0,c1))
                        check(row.hub==hub and math.abs(row.t0-T*c0/16)<1e-9 and math.abs(row.t1-T*c1/16)<1e-9
                            and M.length(M.sub(row.center,{c.x,c.y,c.z}))<1e-5,"row "..i.."'s hub, times and centre")
                    end
                end
                -- Flat ground at y = 0 lies under the path: each hub's first row that is not clear is a still floor hit.
                for hub=1,2 do
                    local first
                    for k=1,8 do local row=landing.rows[(hub-1)*8+k];if row.hit~=false then first=row;break end end
                    check(first and first.hit==true and first.normal[2]==1 and M.length(first.surface_velocity)==0
                        and math.abs(first.position[2])<1e-6,"the floor is seen on hub "..hub.."'s path")
                end
            end
        end
        check(seen>=10,"fresh landing batches checked: "..seen)
        f.ride:stop("constructed path cleanup")
    end)
    -- T2. Carry. A serial with no room takes the last serial's rows, seen from this step's hubs, and says how long ago
    -- they were cast; it never carries from two serials back. Two serials since the cast are made here by a hitch
    -- (a serial Ride never saw), the only way a no-room serial can follow another without a cast between.
    case("T2: a serial with no room carries the last serial's rows, never two serials' old",function()
        local f=fixture()
        local gap_at
        local steps=hop(f,check,nil,function(i,air)
            -- Once in the air on a serial with a fresh cast, skip one serial: the next one seen has the tripwire
            -- and the pegs (the last tripwire was two serials before it), and the last cast two serials back.
            if gap_at==nil and air>=12 then
                local landing=f.contacts[f.serial].landing
                if landing and landing.status=="available" and not landing.carried then gap_at=i;return 1 end
            end
            return nil
        end)
        local carried,checked=0,false
        for n=2,#steps do
            local before,step=steps[n-1],steps[n]
            local a,b=before.contact.landing,step.contact.landing
            if a and b and b.carried and Identity.bounded_delta(step.serial,before.serial,2)==1 then
                carried+=1
                check(a.status=="available" and not a.carried,"carried from a fresh cast one serial back")
                check(b.status=="available" and b.carried_seconds==Forces.native_seconds and b.T==a.T and #b.rows==16,
                    "a carried copy: status, carried_seconds, T and rows")
                local wheel=f.batches[step.serial][1]
                for i,row in ipairs(b.rows) do
                    local old=a.rows[i]
                    local c=wheel.rays[row.hub].from
                    check(row.hub==old.hub and row.t0==old.t0 and row.t1==old.t1 and row.hit==old.hit
                        and row.fraction==old.fraction,"row "..i.." kept")
                    check(M.length(M.sub(row.center,{c.x,c.y,c.z}))<1e-5 and M.length(M.sub(row.center,old.center))>0,
                        "row "..i.."'s centre is this step's hub")
                    if row.hit then check(M.length(M.sub(row.position,old.position))==0,"the hit stays where it was") end
                end
            end
        end
        check(carried>=10,"carried serials checked: "..carried)
        -- The serial after the hitch: no room, its last cast two serials back.
        check(gap_at~=nil,"a hitch was made in the air")
        for n=2,#steps do
            local step=steps[n]
            if Identity.bounded_delta(step.serial,steps[n-1].serial,2)==2 then
                local pattern=counts_of(f.batches[step.serial])
                check(not step.contact.grounded and pattern=="2,3,20,4","the serial after the hitch has no room: "..pattern)
                check(step.contact.landing.status=="skipped" and step.contact.landing.carried==false
                    and step.contact.landing.rows==nil,"two serials since the cast: skipped, "..step.contact.landing.status)
                checked=true
            end
        end
        check(checked,"the serial after the hitch was read")
        f.ride:stop("constructed carry cleanup")
    end)
    -- T13, Ride's side. On a flat hop every air step the cap allows has its landing data, fresh or carried, and the
    -- flight's record counts them for the landing line; the ground has none. The one air step the cap can leave
    -- without is the flight's first, when it has the tripwire and the pegs: there is no cast before it to carry.
    case("T13: a flat hop's record counts fresh and carried landing steps, covering every air step the cap allows",function()
        local f=fixture()
        local steps,air=hop(f,check)
        local fresh,carried,skipped,record,first=0,0,0,nil,true
        for _,step in ipairs(steps) do
            local landing=step.contact.landing
            if step.contact.grounded then check(landing==nil,"no landing data on the ground")
            else
                check(landing~=nil and table.isfrozen(landing),"landing data on every air step")
                if landing.carried then carried+=1 elseif landing.status=="available" then fresh+=1
                else
                    check(first and landing.status=="skipped" and counts_of(f.batches[step.serial])=="2,3,20,4",
                        "only the first air step may go without, for want of room: "..landing.status)
                    skipped+=1
                end
                first=false
            end
            local flight=step.row.air_tricks and step.row.air_tricks.last_flight
            if flight then record=flight end
        end
        check(fresh+carried+skipped==air and skipped<=1 and fresh>=10 and carried>=10,
            string.format("fresh %d + carried %d + skipped %d = air %d",fresh,carried,skipped,air))
        check(record~=nil and record.hop=="quick","the hop's flight record")
        local counts=record.landing_rays
        check(counts and counts.fresh==fresh and counts.carried==carried and counts.refused==0 and counts.unread==0
            and counts.skipped==skipped,string.format("the record's counts: fresh %s, carried %s, refused %s, unread %s, skipped %s",
            tostring(counts and counts.fresh),tostring(counts and counts.carried),tostring(counts and counts.refused),
            tostring(counts and counts.unread),tostring(counts and counts.skipped)))
        f.ride:stop("constructed count cleanup")
    end)
    -- R6: the landing line's counts are the flight's air steps. An air step whose wheels took the slow path (the
    -- wheel batch answered contact_measurement_unavailable and each ray was read again) never reaches the landing
    -- block (R1) and has no contact.landing; it is counted skipped, so refused + unread against the five counts'
    -- sum is read over the whole flight in the game (round eighteen's review: 14 of 45 air steps went uncounted).
    case("R6: an air step the landing block does not reach is counted skipped, so the counts are the air steps",function()
        local f=fixture()
        function f.on_wheel(epoch)
            if not f.reread_now then return nil end
            return {status="unavailable",reason="contact_measurement_unavailable",epoch=epoch,
                rays={{status="unavailable"},{status="unavailable"}},native_casts=1,budget_exhausted=false,
                local_actor_excluded=false,owned_bodies_excluded=false,requested_query_preset="camera"}
        end
        local steps,air=hop(f,check,nil,function(_,air_so_far) f.reread_now=air_so_far>0 and air_so_far%3==0;return nil end)
        check(f.core_stop==nil,"no batch was refused by Core's counter: "..tostring(f.core_stop))
        local reread,fresh,carried,skipped,record=0,0,0,0,nil
        for _,step in ipairs(steps) do
            check(not step.row.stop_requested,"the ride goes on: "..tostring(step.row.issue))
            local landing=step.contact.landing
            if not step.contact.grounded then
                local pattern=counts_of(f.batches[step.serial])
                if pattern:find("^2,1,1") then
                    reread+=1
                    check(landing==nil and not pattern:find("16",1,true),"a reread step has no landing batch: "..pattern)
                elseif landing.carried then carried+=1 elseif landing.status=="available" then fresh+=1
                else check(landing.status=="skipped","else skipped: "..landing.status);skipped+=1 end
            end
            local flight=step.row.air_tricks and step.row.air_tricks.last_flight
            if flight then record=flight end
        end
        check(air>=30 and reread>=10 and fresh>=5,string.format("air %d, reread %d, fresh %d",air,reread,fresh))
        local c=record and record.landing_rays
        check(c~=nil and c.fresh==fresh and c.carried==carried and c.refused==0 and c.unread==0
            and c.skipped==skipped+reread,string.format("the record: fresh %s, carried %s, skipped %s (want %d+%d)",
            tostring(c and c.fresh),tostring(c and c.carried),tostring(c and c.skipped),skipped,reread))
        check(c.fresh+c.carried+c.refused+c.unread+c.skipped==air,"the five counts are the flight's "..air.." air steps")
        f.ride:stop("constructed reread cleanup")
    end)
    -- R4's failures cost only the landing data: a named actor below refuses the batch, a callback error or a wrong
    -- row count leaves it unread, and the ride and its other batches go on. A refused or unread cast is never carried.
    for _,kind in ipairs({"refused","unread_error","unread_count"}) do
        case("R4: a "..kind.." landing batch costs only its own data",function()
            local f=fixture()
            function f.on_landing(epoch,rays)
                if kind=="unread_error" then error("constructed landing query failure") end
                local rows={}
                for i=1,#rays-(kind=="unread_count" and 1 or 0) do rows[i]={status=kind=="refused" and "unavailable" or "clear"} end
                if kind=="unread_count" then
                    return {status="available",epoch=epoch,rays=rows,native_casts=#rays,budget_exhausted=false,
                        local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",named_actor_categories_absent=true}
                end
                return {status="unavailable",reason="hit_named_actor_category",epoch=epoch,rays=rows,native_casts=#rays,
                    budget_exhausted=false,local_actor_excluded=false,owned_bodies_excluded=false,requested_query_preset="camera"}
            end
            local steps,air=hop(f,check)
            local want=kind=="refused" and "refused" or "unread"
            local cast,skipped,record=0,0,nil
            for _,step in ipairs(steps) do
                check(not step.row.stop_requested,"the ride goes on")
                local landing=step.contact.landing
                if not step.contact.grounded then
                    check(landing and not landing.carried and landing.rows==nil,"never carried, no rows")
                    if landing.status==want then cast+=1 else check(landing.status=="skipped","else skipped: "..landing.status);skipped+=1 end
                    check(f.batches[step.serial][#f.batches[step.serial]].count==4,"the ahead batch is still cast")
                end
                local flight=step.row.air_tricks and step.row.air_tricks.last_flight
                if flight then record=flight end
            end
            check(cast>=10 and cast+skipped==air,string.format("%s %d, skipped %d, air %d",want,cast,skipped,air))
            local counts=record and record.landing_rays
            check(counts and counts[want]==cast and counts.skipped==skipped and counts.fresh==0 and counts.carried==0,
                "the record counts them")
            f.ride:stop("constructed refusal cleanup")
        end)
    end
    -- R4's checks one at a time (round eighteen's review: the refused case above fails the status and the binding
    -- together, so either check could go unseen). An 'available' batch whose budget ran out is unread: Contact's
    -- decode already refuses it (found when this case first asked for 'refused'), before the binding's own check of
    -- the budget is reached. A hit row whose normal is not available is unknown, never a hit.
    case("R4: an available batch with its budget out is unread; a hit without its normal is unknown",function()
        for _,kind in ipairs({"budget","no_normal"}) do
            local f=fixture()
            function f.on_landing(epoch,rays)
                local rows={}
                for i,ray in ipairs(rays) do
                    local dy=ray.to.y-ray.from.y
                    local fraction=math.abs(dy)>1e-9 and -ray.from.y/dy or -1
                    if fraction>=0 and fraction<=1 then
                        rows[i]={status="hit",fraction=fraction,position=ray.from+(ray.to-ray.from)*fraction,
                            normal_available=kind~="no_normal",normal=kind~="no_normal" and vector.create(0,1,0) or nil,
                            surface_velocity_available=true,surface_velocity=vector.create(0,0,0),motion="measured"}
                    else rows[i]={status="clear"} end
                end
                return {status="available",epoch=epoch,rays=rows,native_casts=#rows,budget_exhausted=kind=="budget",
                    local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",
                    named_actor_categories_absent=true}
            end
            local steps=hop(f,check)
            local fresh,hits,unknown=0,0,0
            for _,step in ipairs(steps) do
                check(not step.row.stop_requested,kind..": the ride goes on")
                local landing=step.contact.landing
                if landing and not step.contact.grounded and landing.status~="skipped" then
                    if kind=="budget" then
                        check(landing.status=="unread" and landing.rows==nil and not landing.carried,
                            "budget out: unread, "..landing.status)
                    elseif landing.status=="available" and not landing.carried then
                        fresh+=1
                        for _,r in ipairs(landing.rows) do
                            if r.hit==true then hits+=1 elseif r.unknown then unknown+=1 end
                        end
                    end
                end
            end
            if kind=="no_normal" then
                check(fresh>=10 and hits==0 and unknown>=fresh,string.format("no normal: %d casts, %d hits, %d unknown",
                    fresh,hits,unknown))
            end
            f.ride:stop("constructed row cleanup")
        end
    end)
    -- R4' (amendment 1): every 'available' landing table carries this step's wheel reach (wheel_extra) and, for each
    -- hub, whether this step's wheel batch row came back natively clear (wheel_clear), a carried table too. The short
    -- hop's wheel rays reach the floor all the way, so over the first 20 air steps the front row is made to alternate
    -- by serial: natively clear on odd serials, and on even ones a hit Contact cannot read (no normal), which
    -- wheel_contacts makes a clear sample although it was not natively clear, so the adapter must not read it as a
    -- clear wheel ray. Casts and carries alternate too, so a carried table's wheel_clear differs from its cast's and
    -- must be this step's.
    case("R4': wheel_extra and wheel_clear are this step's, from the native wheel rows, fresh or carried",function()
        local f=fixture()
        f.native_clear={}
        function f.on_wheel(epoch,rays)
            local rows,status={},{}
            for i,ray in ipairs(rays) do
                local dy=ray.to.y-ray.from.y
                local fraction=math.abs(dy)>1e-9 and -ray.from.y/dy or -1
                local odd=tonumber(string.sub(f.serial,-1))%2==1
                if i==1 and f.unreadable and odd then rows[i]={status="clear"}
                elseif i==1 and f.unreadable then
                    rows[i]={status="hit",fraction=.5,position=ray.from+(ray.to-ray.from)*.5,normal_available=false,
                        surface_velocity_available=true,surface_velocity=vector.create(0,0,0),motion="measured"}
                elseif fraction>=0 and fraction<=1 then
                    rows[i]={status="hit",fraction=fraction,position=ray.from+(ray.to-ray.from)*fraction,
                        normal_available=true,normal=vector.create(0,1,0),surface_velocity_available=true,
                        surface_velocity=vector.create(0,0,0),motion="measured"}
                else rows[i]={status="clear"} end
                status[i]=rows[i].status
            end
            f.native_clear[f.serial]={status[1]=="clear",status[2]=="clear"}
            return {status="available",epoch=epoch,rays=rows,native_casts=#rows,budget_exhausted=false,
                local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",
                named_actor_categories_absent=true}
        end
        local steps=hop(f,check,nil,function(_,air) f.unreadable=air>0 and air<20;return nil end)
        local fresh,carried,unreadable,differs=0,0,0,0
        local last_cast
        for _,step in ipairs(steps) do
            check(not step.row.stop_requested,"the ride goes on: "..tostring(step.row.issue))
            local landing=step.contact.landing
            if landing and landing.status=="available" then
                local wheel=f.batches[step.serial][1]
                local ray=wheel.rays[1]
                local reach=M.length(M.sub({ray.to.x,ray.to.y,ray.to.z},{ray.from.x,ray.from.y,ray.from.z}))-World.wheel_radius
                check(type(landing.wheel_extra)=="number" and math.abs(landing.wheel_extra-reach)<1e-6,
                    "wheel_extra is this step's wheel reach: "..tostring(landing.wheel_extra).." against "..reach)
                local native=f.native_clear[step.serial]
                check(table.isfrozen(landing.wheel_clear) and landing.wheel_clear[1]==native[1]
                    and landing.wheel_clear[2]==native[2],string.format("wheel_clear is this serial's native rows: %s %s",
                    tostring(landing.wheel_clear[1]),tostring(landing.wheel_clear[2])))
                if not native[1] and step.contact.samples[1].contact.status=="clear" then unreadable+=1 end
                if landing.carried then
                    carried+=1
                    local cast=f.native_clear[last_cast]
                    if cast and cast[1]~=native[1] then differs+=1 end
                else fresh+=1;last_cast=step.serial end
            elseif landing then check(landing.wheel_clear==nil and landing.wheel_extra==nil,
                "only an available table carries them: "..landing.status) end
        end
        check(fresh>=10 and carried>=10 and unreadable>=5 and differs>=3,string.format(
            "fresh %d, carried %d, an unreadable hit read as a clear sample %d, carried with a wheel_clear its cast "
            .."did not have %d",fresh,carried,unreadable,differs))
        f.ride:stop("constructed wheel_clear cleanup")
    end)
    -- R6' (amendment 1): Ride's record copies the adapter's face count with the others, for Core's "; face N". The
    -- front hub's first chord is answered as a wall a short way along it on 12 air steps, so the face gives the path
    -- estimate there (amendment 2: a face is a landing); the record's landing_decided must be the adapter's landing()
    -- field for field. Since amendment 3 a face met while the arc still rises at 1 m/s or more gives nothing, so the
    -- wall stands on air steps 20 to 31, after the top of the hop (it stood on the first 12, rising at 3 m/s).
    -- (A wall whose normal points along the ray is not decoded as a hit: found when this case first used (0,0,-1).)
    case("R6': the flight record's landing_decided carries the face count, as the adapter's landing() has it",function()
        local f=fixture()
        function f.on_landing(epoch,rays)
            if not f.walled then return nil end
            local rows={}
            for i,ray in ipairs(rays) do
                local dy=ray.to.y-ray.from.y
                local fraction=math.abs(dy)>1e-9 and -ray.from.y/dy or -1
                if i==1 then
                    -- The wall faces the ray: its normal is the ray's way along the ground, turned back.
                    local d=ray.to-ray.from
                    local h=math.sqrt(d.x*d.x+d.z*d.z)
                    rows[i]={status="hit",fraction=.1,position=ray.from+d*.1,normal_available=true,
                        normal=vector.create(-d.x/h,0,-d.z/h),surface_velocity_available=true,
                        surface_velocity=vector.create(0,0,0),motion="measured"}
                elseif fraction>=0 and fraction<=1 then
                    rows[i]={status="hit",fraction=fraction,position=ray.from+(ray.to-ray.from)*fraction,
                        normal_available=true,normal=vector.create(0,1,0),surface_velocity_available=true,
                        surface_velocity=vector.create(0,0,0),motion="measured"}
                else rows[i]={status="clear"} end
            end
            return {status="available",epoch=epoch,rays=rows,native_casts=#rows,budget_exhausted=false,
                local_actor_excluded=false,owned_bodies_excluded=true,requested_query_preset="camera",
                named_actor_categories_absent=true}
        end
        local steps=hop(f,check,nil,function(_,air) f.walled=air>=20 and air<=31;return nil end)
        local record
        for _,step in ipairs(steps) do
            check(not step.row.stop_requested,"the ride goes on: "..tostring(step.row.issue))
            local flight=step.row.air_tricks and step.row.air_tricks.last_flight
            if flight then record=flight end
        end
        local want=f.adapter:landing()
        local got=record and record.landing_decided
        check(want.face>=5,"the wall gave the path estimate on its steps: face "..tostring(want.face))
        check(got~=nil,"the record has the adapter's landing counts")
        for _,name in ipairs({"flat","path","bound","wheel","face","first_path_step"}) do
            check(got[name]==want[name],string.format("%s: record %s, adapter %s",name,tostring(got[name]),tostring(want[name])))
        end
        f.ride:stop("constructed face record cleanup")
    end)
    -- R6, the crash half (amendment 1's test gaps): a crash step in the air never reaches the landing block and is
    -- counted skipped. The fixture's body is given 6 m/s sideways on the fifth air step and stopped dead on the
    -- eighth, which Ride reads as a hit (HIT_DROP over HIT_STEPS); its crash torque and force are then held off in
    -- the integration so the bike stays upright and the flight reaches its touch and its record.
    case("R6: a crash step in the air has no landing batch and is counted skipped",function()
        local f=fixture()
        local steps=hop(f,check,nil,function(_,a)
            local v=f.body_model.linear_velocity
            if a==5 then f.body_model.linear_velocity={6,v[2],v[3]}
            elseif a==8 then f.body_model.linear_velocity={0,v[2],v[3]} end
            if a>=8 and f.next_packet then f.next_packet.torque={0,0,0};f.next_packet.force={0,0,0} end
            return nil
        end)
        local record,air,fresh,carried,skipped,crashed,touched=nil,0,0,0,0,0,false
        for _,step in ipairs(steps) do
            check(not step.row.stop_requested,"the ride goes on: "..tostring(step.row.issue))
            local landing=step.contact.landing
            if not touched and not step.contact.grounded then
                air+=1
                local pattern=counts_of(f.batches[step.serial])
                if landing==nil then
                    crashed+=1
                    check(not pattern:find("16",1,true) and not pattern:find("20",1,true),"a crash step casts no landing "
                        .."batch and no pegs: "..pattern)
                elseif landing.carried then carried+=1 elseif landing.status=="available" then fresh+=1
                else check(landing.status=="skipped","else skipped: "..landing.status);skipped+=1 end
            elseif air>0 then touched=true end
            local flight=step.row.air_tricks and step.row.air_tricks.last_flight
            if flight then record=flight end
        end
        check(touched and crashed>=20 and fresh>=3,string.format("air %d, crash steps %d, fresh %d",air,crashed,fresh))
        local c=record and record.landing_rays
        check(c~=nil and c.fresh==fresh and c.carried==carried and c.skipped==skipped+crashed and c.refused==0
            and c.unread==0,string.format("the record: fresh %s, carried %s, skipped %s (want %d+%d)",tostring(c and c.fresh),
            tostring(c and c.carried),tostring(c and c.skipped),skipped,crashed))
        check(c.fresh+c.carried+c.refused+c.unread+c.skipped==air,"the five counts are the flight's "..air.." air steps")
        f.ride:stop("constructed crash cleanup")
    end)
    -- R4: a stop raised while the landing batch is asked ends the step there, as the peg block's does.
    case("R4: a stop during the landing batch ends the step before the ahead batch",function()
        local f=fixture()
        local stopped_at
        function f.on_landing()
            if stopped_at==nil then stopped_at=f.serial;f.ride:stop("constructed stop in the landing batch") end
            return nil
        end
        local steps=hop(f,check)
        local last=steps[#steps]
        check(stopped_at~=nil and last.row.stop_requested and last.serial==stopped_at,"stopped on the landing serial")
        check(counts_of(f.batches[stopped_at]):sub(-3)==",16","no batch after the landing batch: "..counts_of(f.batches[stopped_at]))
    end)
    return {cases=cases,assertions=assertions}
end
return table.freeze(Tests)
