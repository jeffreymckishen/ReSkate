-- Source-only peer presentation tests. The fake SDK has no physics, input,
-- follow, score or board functions, so a peer message cannot drive any of them.
local Peer=require("./peer_bikes")
local Visual=require("./bike_visual")
local G=require("./bike_geometry")
local Tests={}
function Tests.run()
    local cases,assertions=0,0
    local function check(ok,why) assertions+=1;assert(ok,why) end
    local function case(name,fn) cases+=1;local ok,why=pcall(fn);assert(ok,name..": "..tostring(why)) end
    local function near(a,b,why,epsilon) check(math.abs(a-b)<=(epsilon or 1e-4),why) end
    local function copy(value)
        if type(value)~="table" then return value end
        local out={} for key,x in value do out[key]=copy(x) end return out
    end
    local function state(mode,root,pose)
        return {mode=mode or 1,root=root or {4,0,0},rotation={0,0,0,1},pose=pose or Visual.neutral(),spin={0,0,0}}
    end
    local function bytes(value)
        if typeof(value)=="buffer" then return buffer.tostring(value) end
        return value
    end
    local function changed(payload,change)
        local out=buffer.fromstring(bytes(payload));change(out);return out
    end
    local function fixture(count)
        local f={now=1000,context="context-A",world="San Vansterdam",local_position=vector.create(0,0,0),
            players={},poses={},sent={},sets={},removed={},live={}}
        local R={session={},time={},level={},skater={},net={},entities={}}
        local function me() return {id="1",name="me",me=true,host=false,server=false,
            connection="connection-me",context=f.context} end
        f.players[1]=me()
        function f:add_peer(id,x)
            local player={id=tostring(id),name="peer",me=false,host=false,server=false,
                connection="connection-"..id,context=self.context}
            self.players[#self.players+1]=player
            self.poses[#self.poses+1]={id=player.id,position=vector.create(x or 4,0,0),heading=0,age_ms=0}
            return player
        end
        for id=2,(count or 1)+1 do f:add_peer(id,2+id) end
        function R.time.now() return f.now end
        function R.level.current() return {name=f.world} end
        function R.skater.get() return {position=f.local_position} end
        function R.session.context() return f.context end
        function R.session.me() return me() end
        function R.session.players() return copy(f.players) end
        function R.session.skaters() return copy(f.poses) end
        function R.net.send(to,payload)
            f.sent[#f.sent+1]={to=copy(to),payload=bytes(payload),at=f.now};return true
        end
        function R.entities.set(id,blueprint,transform,hidden,attachment,options)
            check(id>=17 and id<=40,"peer setter must leave own riding and parked IDs untouched")
            check(hidden==false and attachment==nil,"peer entities have no hidden or attached native owner")
            check(type(options)=="table" and options.solid==false,"peer entities are render only")
            local row={id=id,blueprint=blueprint,matrix=copy(transform.matrix)}
            f.sets[#f.sets+1]=row;f.live[id]=row
            if f.on_set then f.on_set(id) end
            return f.refuse_set~=true
        end
        function R.entities.remove(id)
            check(id>=17 and id<=40,"peer remover must leave own riding and parked IDs untouched")
            f.removed[#f.removed+1]=id
            if f.raise_remove or f.raise_remove_ids and f.raise_remove_ids[id] then error("remove unavailable") end
            f.live[id]=nil
        end
        function R.entities.clear() error("peer cleanup must never clear the VM's own bike") end
        f.R=R;f.peer=Peer.new(R)
        function f:enable() self.peer:set_enabled(true);self.peer:step() end
        function f:advance(ms) self.now+=ms;self.peer:step() end
        function f:receive(payload,from)
            self.peer:message(copy(from or self.players[2]),payload);self.peer:step()
        end
        function f:packet(candidate,stamp) return Peer.codec.encode(candidate or state(),stamp or 10) end
        function f:visible() local n=0;for _ in self.live do n+=1 end;return n end
        function f:sample(root)
            root=root or {0,0,0}
            return {position=vector.create(root[1]+G.com[1],root[2]+G.com[2],root[3]+G.com[3]),rotation={0,0,0,1}}
        end
        function f:riding_sends()
            local n=0
            for _,row in self.sent do local s=Peer.codec.decode(row.payload);if s and s.mode==1 then n+=1 end end
            return n
        end
        return f
    end

    case("disabled is inert",function()
        local f=fixture();f.peer:step();f:receive(f:packet())
        check(not f.peer:enabled(),"peer visuals require explicit opt in")
        check(#f.sets==0 and #f.sent==0,"disabled peers neither draw nor publish")
    end)
    case("binary round trip and actual part transforms",function()
        local pose=Visual.neutral()
        pose.steer=.35;pose.barspin=.7;pose.tailwhip=-.4;pose.front_wheel_phase=1.2
        pose.rear_wheel_phase=-.8;pose.crank_phase=.9;pose.movement_bike_pitch=.12
        pose.movement_bike_roll=-.18;pose.movement_bike_lift=.15;pose.movement_bike_shift=-.1
        local original=state(1,{4,.5,0},pose)
        local payload=Peer.codec.encode(original,123.5)
        check(#bytes(payload)==96,"the visual protocol has a fixed small payload")
        local decoded=Peer.codec.decode(bytes(payload))
        check(decoded~=nil and decoded.mode==1,"a valid string payload decodes")
        local from_buffer=Peer.codec.decode(buffer.fromstring(bytes(payload)))
        check(from_buffer~=nil,"the decoder also accepts bounded buffers")
        local expected=Visual.matrices(original.root,original.rotation,original.pose)
        local actual=Visual.matrices(decoded.root,decoded.rotation,decoded.pose)
        for part=1,8 do for index=1,16 do near(actual[part][index],expected[part][index],"codec preserves the actual rig's part matrix") end end
        local f=fixture();f:enable();f:receive(payload)
        check(f:visible()==8,"one accepted peer draws the attributed eight parts")
        for part=1,8 do
            local row=f.live[16+part]
            check(row and row.blueprint==G.blueprints[part],"the receiver chooses each fixed attributed model part")
            for index=1,16 do near(row.matrix[index],expected[part][index],"peer draw reconstructs the same visual transform") end
        end
    end)
    case("malformed sizes and types",function()
        local good=bytes(Peer.codec.encode(state(),10))
        for _,bad in {"",good:sub(1,95),good.."x",{},42,false} do
            check(Peer.codec.decode(bad)==nil,"malformed input is refused")
        end
    end)
    case("malformed protocol header",function()
        local good=Peer.codec.encode(state(),10)
        for _,mutation in {
            function(b) buffer.writeu8(b,0,0) end,
            function(b) buffer.writeu8(b,4,255) end,
            function(b) buffer.writeu8(b,5,255) end,
            function(b) buffer.writeu16(b,6,1) end,
        } do check(Peer.codec.decode(changed(good,mutation))==nil,"unknown magic, version, mode or reserved bits are refused") end
    end)
    case("nonfinite and oversized coordinates",function()
        local good=Peer.codec.encode(state(),10)
        for _,coordinate in {0/0,math.huge,-math.huge,100000,-100000} do
            check(Peer.codec.decode(changed(good,function(b) buffer.writef32(b,16,coordinate) end))==nil,"unsafe coordinate is refused")
        end
    end)
    case("quaternion norm and finite values",function()
        local good=Peer.codec.encode(state(),10)
        for _,value in {0,2,0/0,math.huge} do
            check(Peer.codec.decode(changed(good,function(b) buffer.writef32(b,40,value) end))==nil,"invalid orientation is refused")
        end
    end)
    case("articulation and spin bounds",function()
        local good=Peer.codec.encode(state(),10)
        for _,row in {{44,4},{76,.51},{80,.26},{84,201},{88,0/0},{92,math.huge}} do
            check(Peer.codec.decode(changed(good,function(b) buffer.writef32(b,row[1],row[2]) end))==nil,"unsafe articulation or angular rate is refused")
        end
    end)
    case("ordering stamp is finite and nonnegative",function()
        local good=Peer.codec.encode(state(),10)
        for _,stamp in {-1,0/0,math.huge,9007199254740992} do
            check(Peer.codec.decode(changed(good,function(b) buffer.writef64(b,8,stamp) end))==nil,"invalid ordering stamp is refused")
        end
    end)
    case("payload identity cannot replace the SDK envelope",function()
        local f=fixture();f:enable()
        local bogus=copy(f.players[2]);bogus.id="999"
        f:receive(f:packet(),bogus)
        check(f:visible()==0,"an absent authenticated sender is refused")
        bogus=copy(f.players[2]);bogus.connection="old-connection"
        f:receive(f:packet(),bogus)
        check(f:visible()==0,"a stale sender connection is refused")
        bogus=copy(f.players[2]);bogus.context="old-context"
        f:receive(f:packet(),bogus)
        check(f:visible()==0,"a stale receiver-local context is refused")
        f:receive(f:packet(),f.players[1])
        check(f:visible()==0,"the local player cannot create a peer bike")
    end)
    case("server envelopes cannot draw a rider",function()
        local f=fixture();f.players[2].server=true;f:enable();f:receive(f:packet())
        check(f:visible()==0,"the authority's messages do not stand in for a player pose")
    end)
    case("an authenticated message still needs a fresh native peer root",function()
        local f=fixture();f.poses[1].age_ms=251;f:enable();f:receive(f:packet())
        check(f:visible()==0,"a stale SDK pose is unavailable evidence")
        f.poses[1].age_ms=0;f.poses[1].position=vector.create(90,0,0)
        f:receive(f:packet(state(1,{4,0,0}),11))
        check(f:visible()==0,"a riding bike cannot leave its authenticated rider")
        f.poses={};f:receive(f:packet(state(),12))
        check(f:visible()==0,"a missing SDK pose withholds the peer")
    end)
    case("stale native pose removes an already drawn bike",function()
        local f=fixture();f:enable();f:receive(f:packet());check(f:visible()==8,"peer starts visible")
        f.poses[1].age_ms=251;f:advance(1)
        check(f:visible()==0 and #f.removed==8,"stale native evidence retires every peer part")
    end)
    case("nearby guard uses local and sender positions",function()
        local f=fixture();f.poses[1].position=vector.create(97,0,0);f:enable()
        f:receive(f:packet(state(1,{97,0,0})))
        check(f:visible()==0,"a distant authenticated peer is not rendered")
    end)
    case("parked persistence uses accepted parked output",function()
        local f=fixture();f:enable();f:receive(f:packet(state(2,{4,0,0})))
        check(f:visible()==8,"a parked bike has the same bounded visual representation")
        f.poses[1].position=vector.create(40,0,0);f:advance(100)
        f:receive(f:packet(state(2,{4,0,0}),11))
        check(f:visible()==8,"walking a short distance does not move the parked bike")
        f.poses[1].position=vector.create(70,0,0);f:advance(1)
        check(f:visible()==0,"a parked bike outside its rider envelope is retired")
    end)
    case("parked drawing stays fixed when its owner walks past avatar discovery",function()
        local f=fixture();f.poses[1].position=vector.create(60,0,0);f:enable()
        f:receive(f:packet(state(2,{60,0,0}),10))
        check(f:visible()==8,"the accepted parked bike starts within the viewer's drawing range")
        local expected=Visual.matrices({60,0,0},{0,0,0,1},Visual.neutral())
        f.poses[1].position=vector.create(110,0,0);f:advance(100)
        check(f:visible()==8 and #f.removed==0,"a fresh owner 50 metres from the parked bike keeps the same individual peer IDs")
        for part=1,8 do for index=1,16 do near(f.live[part+16].matrix[index],expected[part][index],"walking beyond the viewer's avatar range cannot relocate the parked bike") end end
        f:receive(f:packet(state(2,{60,0,0}),11))
        check(f:visible()==8,"a newer accepted parked refresh remains admissible with the owner outside 96 metres")
        for part=1,8 do for index=1,16 do near(f.live[part+16].matrix[index],expected[part][index],"the parked refresh preserves the actual accepted root and part transforms") end end
    end)
    case("first parked message discovers a fresh owner beyond the drawing range",function()
        local f=fixture();f.poses[1].position=vector.create(110,0,0);f:enable()
        check(Peer.limits.discovery_range_m==160,"discovery includes the bounded drawing radius plus parked-owner envelope")
        f:receive(f:packet(state(2,{60,0,0}),10))
        check(f:visible()==8,"a first authenticated parked drawing within 96 metres can arrive from its fresh owner 110 metres away")
        local expected=Visual.matrices({60,0,0},{0,0,0,1},Visual.neutral())
        for part=1,8 do for index=1,16 do near(f.live[part+16].matrix[index],expected[part][index],"initial discovery still renders the accepted parked root rather than the distant owner's avatar root") end end
    end)
    case("outbound parked refresh selects viewers near the accepted parked root",function()
        local f=fixture(3);f.local_position=vector.create(40,0,0)
        for index,pose in f.poses do pose.position=vector.create(-89-index,0,0) end
        f:enable();f.sent={}
        check(f.peer:accept_parked({0,0,0},{0,0,0,1},Visual.neutral(),f.world),"the local accepted parked drawing is retained separately from the walking owner")
        f:advance(100)
        check(#f.sent==3,"the accepted parked root selects at most three nearby viewers even when the owner's avatar is farther away")
        local saw_receiver=false
        for _,row in f.sent do
            local decoded=Peer.codec.decode(row.payload)
            check(decoded~=nil and decoded.mode==2,"each selected viewer receives the accepted parked drawing")
            near(decoded.root[1],0,"walking the local avatar cannot move the outbound parked root")
            near(decoded.root[2],0,"outbound parking preserves the accepted vertical placement")
            near(decoded.root[3],0,"outbound parking preserves the accepted forward placement")
            check(type(row.to)=="table" and row.to.connection~=nil and row.to.context==f.context,
                "parked refreshes retain the authenticated current SDK recipient incarnation")
            if row.to.id==f.players[2].id then saw_receiver=true end
        end
        check(saw_receiver,"the viewer at -90 receives a refresh while 130 metres from the owner's avatar and 90 metres from the bike")
    end)
    case("hidden mode removes exactly the peer's eight IDs",function()
        local f=fixture();f:enable();f:receive(f:packet());f:advance(100)
        f:receive(f:packet(state(0),11))
        check(f:visible()==0 and #f.removed==8,"a current hidden state clears its own slot")
    end)
    case("duplicate and out of order messages do not resurrect",function()
        local f=fixture();f:enable();f:receive(f:packet(state(),10));f:advance(100)
        f:receive(f:packet(state(0),12));check(f:visible()==0,"newer hide is accepted")
        f:advance(100);f:receive(f:packet(state(),11));f:receive(f:packet(state(),12))
        check(f:visible()==0,"old and duplicate states cannot override a hide")
    end)
    case("expiry removes parts but keeps the connection watermark",function()
        local f=fixture();f:enable();f:receive(f:packet(state(),10));f:advance(751)
        check(f:visible()==0,"a missing visual update expires")
        f:receive(f:packet(state(),10));check(f:visible()==0,"the expired packet cannot revive after TTL")
        f:advance(100);f:receive(f:packet(state(),11));check(f:visible()==8,"a genuinely newer current update can return")
    end)
    case("connection ABA retires the previous peer",function()
        local f=fixture();local original=copy(f.players[2]);f:enable();f:receive(f:packet())
        f.players[2].connection="connection-returned";f:advance(1)
        check(f:visible()==0,"a returning player ID loses the old visual")
        f:receive(f:packet(state(),11),original)
        check(f:visible()==0,"the previous connection cannot publish into its replacement")
        f:advance(100);f:receive(f:packet(state(),1))
        check(f:visible()==8,"the new authenticated incarnation has its own ordering history")
    end)
    case("receiver context ABA cannot reuse previous visuals",function()
        local f=fixture();local original=copy(f.players[2]);f:enable();f:receive(f:packet())
        f.context="context-B";for _,p in f.players do p.context=f.context end;f:advance(1)
        check(f:visible()==0,"a context change clears every peer ID")
        -- The same map/session names may return, but their opaque receiver
        -- context token is a new incarnation supplied by the SDK.
        f.context="context-A-returned";for _,p in f.players do p.context=f.context end;f:advance(1)
        f:receive(f:packet(state(),12),original)
        check(f:visible()==0,"the original token cannot relabel the new receiver world")
    end)
    case("same-name world reload is fenced by context",function()
        local f=fixture();f:enable();f:receive(f:packet());f.context="same-map-reloaded"
        for _,p in f.players do p.context=f.context end
        f:advance(1);check(f:visible()==0,"the map name alone cannot preserve old peer visuals")
    end)
    case("world travel removes current parts",function()
        local f=fixture();f:enable();f:receive(f:packet());f.world="Community Park";f:advance(1)
        check(f:visible()==0,"changing the actual level retires current peer slots")
    end)
    case("member removal clears just that peer",function()
        local f=fixture(2);f:enable()
        f:receive(f:packet(state(1,{4,0,0})),f.players[2]);f:receive(f:packet(state(1,{5,0,0})),f.players[3])
        check(f:visible()==16,"two admitted peers use two separate slots")
        table.remove(f.players,2);table.remove(f.poses,1);f:advance(1)
        check(f:visible()==8,"departure does not clear another nearby player's parts")
    end)
    case("owed departed cleanup cannot preserve another peer's obsolete native root",function()
        local f=fixture(2);f:enable()
        f:receive(f:packet(state(1,{4,0,0}),10),f.players[2])
        f:receive(f:packet(state(1,{5,0,0}),10),f.players[3])
        check(f:visible()==16,"both authenticated peers begin with separate accepted drawings")
        local second_setters=0
        for _,row in f.sets do if row.id>=25 and row.id<=32 then second_setters+=1 end end
        f.raise_remove_ids={}
        for id=17,24 do f.raise_remove_ids[id]=true end
        table.remove(f.players,2);table.remove(f.poses,1)
        f.poses[1].position=vector.create(40,0,0)
        f:advance(100)
        local after=0
        for _,row in f.sets do if row.id>=25 and row.id<=32 then after+=1 end end
        check(after==second_setters,"the cleanup gate still checks the survivor against its fresh moved native root before any more setters")
        local removed={} for _,id in f.removed do removed[id]=true end
        for id=25,32 do check(removed[id] and f.live[id]==nil,"every obsolete survivor part retires while the departed peer's cleanup remains owed") end
        check(f:visible()==8 and f.peer:status().entity_requests==8,"only the departed peer's exact eight unresolved IDs remain owed")
    end)
    case("peer cap and fixed entity bounds",function()
        local f=fixture(8);f:enable()
        for index=2,#f.players do
            local p=f.poses[index-1].position
            f:receive(f:packet(state(1,{p.x,p.y,p.z})),f.players[index])
        end
        check(f:visible()<=24,"at most three nearby bikes consume entities")
    end)
    case("missing freshness API withholds all visuals",function()
        local f=fixture();f.R.session.skaters=nil;f:enable();f:receive(f:packet())
        check(f:visible()==0 and f:riding_sends()==0,"missing peer-root freshness is not replaced with payload claims")
    end)
    case("publication needs an explicit accepted local visual",function()
        local f=fixture();f:enable();f:advance(100)
        check(f:riding_sends()==0,"time and proximity alone never invent an accepted local bike")
        f.peer:accept_riding(f:sample(),Visual.neutral(),f.world,f.now);f:advance(100)
        check(f:riding_sends()>0,"the accepted-output callback permits visual publication")
        local count=f:riding_sends();f.peer:hide_riding();f:advance(100)
        check(f:riding_sends()==count,"a stopped ride cannot continue to publish its accepted body")
    end)
    case("local output snapshot is detached from mutable producers",function()
        local f=fixture();f:enable();local pose=Visual.neutral();pose.steer=.2
        local sample=f:sample();f.peer:accept_riding(sample,pose,f.world,f.now)
        pose.steer=.9;sample.rotation[4]=0;sample.position=vector.create(999,999,999);f:advance(100)
        local found
        for _,row in f.sent do local s=Peer.codec.decode(row.payload);if s and s.mode==1 then found=s end end
        check(found~=nil,"accepted output is sent")
        near(found.pose.steer,.2,"later producer edits cannot alter the accepted articulation")
        near(found.root[1],0,"later producer edits cannot alter the accepted measured root")
    end)
    case("near-unit measured rotation publishes the actual accepted root",function()
        local f=fixture();f:enable()
        local q={.1,.4,-.2,.8};local norm=math.sqrt(q[1]^2+q[2]^2+q[3]^2+q[4]^2)
        for i=1,4 do q[i]=q[i]/norm*1.00002 end
        local sample={position=vector.create(2,1,4),rotation=q}
        local pose=Visual.neutral();pose.steer=.3
        local expected=Visual.from_sample(sample,pose)
        check(expected~=nil,"the source visual accepts the measured rotation tolerance")
        f.peer:accept_riding(sample,pose,f.world,f.now);f:advance(100)
        local found
        for _,row in f.sent do local s=Peer.codec.decode(row.payload);if s and s.mode==1 then found=s end end
        check(found~=nil,"the accepted measured drawing is published")
        local actual=Visual.matrices(found.root,found.rotation,found.pose)
        for part=1,8 do for index=1,16 do near(actual[part][index],expected[part][index],"COM reconstruction uses the same normalized measured rotation as the accepted drawing") end end
    end)
    case("teleport interpolation stays inside the current native envelope",function()
        local f=fixture();f:enable();f:receive(f:packet(state(1,{4,0,0}),10));f:advance(100)
        f.poses[1].position=vector.create(40,0,0)
        f:receive(f:packet(state(1,{40,0,0}),11))
        local expected=Visual.matrices({40,0,0},{0,0,0,1},Visual.neutral())
        check(f:visible()==8,"the newly authenticated nearby root remains drawable")
        for part=1,8 do for index=1,16 do near(f.live[part+16].matrix[index],expected[part][index],"an old interpolated root outside today's rider bounds snaps to the accepted current drawing") end end
    end)
    case("temporary missing evidence preserves ordering history",function()
        for _,missing in {"poses","roster","clock"} do
            local f=fixture();f:enable();f:receive(f:packet(state(),10))
            local restore
            if missing=="poses" then
                local old=f.poses;f.poses={};restore=function() f.poses=old end
            elseif missing=="roster" then
                local old=f.R.session.players;f.R.session.players=function() return nil end
                restore=function() f.R.session.players=old end
            else
                local old=f.R.time.now;f.R.time.now=function() return nil end
                restore=function() f.R.time.now=old end
            end
            f:advance(1);check(f:visible()==0,"temporarily missing "..missing.." withdraws visual evidence")
            restore();f:advance(100);f:receive(f:packet(state(),10))
            check(f:visible()==0,"restoring "..missing.." cannot replay a previously accepted ordering stamp")
            f:advance(100);f:receive(f:packet(state(),11))
            check(f:visible()==8,"restoring "..missing.." admits a genuinely newer authenticated visual")
        end
    end)
    case("parked output persists after a ride stops",function()
        local f=fixture();f:enable()
        f.peer:accept_riding(f:sample(),Visual.neutral(),f.world,f.now);f.peer:hide_riding()
        f.peer:accept_parked({2,0,0},{0,0,0,1},Visual.neutral(),f.world);f:advance(100)
        local found
        for _,row in f.sent do local s=Peer.codec.decode(row.payload);if s and s.mode==2 then found=s end end
        check(found~=nil,"accepted parked state is available after riding ownership ends")
        near(found.root[1],2,"parked publication keeps the accepted parked location")
        f.peer:hide_parked();local count=#f.sent;f:advance(100)
        for index=count+1,#f.sent do local s=Peer.codec.decode(f.sent[index].payload);check(not s or s.mode~=2,"cleared parked state no longer publishes") end
    end)
    case("outbound quota is bounded across nearby recipients",function()
        local f=fixture(8);f:enable();f.sent={}
        for _=1,100 do
            f.peer:accept_riding(f:sample(),Visual.neutral(),f.world,f.now);f:advance(10)
        end
        check(#f.sent<=33,"three recipients at ten samples per second leave transport headroom")
        local total=0
        for _,row in f.sent do
            total+=#row.payload+14
            check(type(row.to)=="table" and row.to.connection~=nil and row.to.context==f.context,
                "queued sends pin the actual current SDK player incarnation")
        end
        check(total<=4096,"visual payloads stay below the plugin byte budget")
    end)
    case("disabling and unload retire only peer entities",function()
        local f=fixture();f:enable();f:receive(f:packet());f.peer:set_enabled(false)
        check(f:visible()==0,"disabling removes all currently owned peer parts")
        f.peer:set_enabled(true);f.peer:step();f:receive(f:packet(state(),11));f.peer:unload()
        check(f:visible()==0,"unload removes all currently owned peer parts")
        local count=#f.sets;f:advance(100);f:receive(f:packet(state(),12))
        check(#f.sets==count,"late messages cannot draw after unload")
    end)
    case("toggling cannot revive a previously accepted packet",function()
        local f=fixture();f:enable();f:receive(f:packet(state(),10))
        f.peer:set_enabled(false);f.peer:set_enabled(true);f:advance(100)
        f:receive(f:packet(state(),10))
        check(f:visible()==0,"the same connection keeps its ordering history across the user's toggle")
        f:advance(100);f:receive(f:packet(state(),11))
        check(f:visible()==8,"a genuinely newer same-context drawing can return after re-enabling")
    end)
    case("explicit world retirement waits for a different SDK context",function()
        local f=fixture();f:enable();f:receive(f:packet(state(),10))
        f.peer:world_changed();f:advance(100)
        check(f:visible()==0,"the world-unloading event withdraws all current peer parts")
        f:receive(f:packet(state(),11))
        check(f:visible()==0,"the old context cannot repopulate same-map roots before the SDK advances its epoch")
        f.context="context-after-world-unload"
        for _,player in f.players do player.context=f.context end
        f:advance(100);f:receive(f:packet(state(),1))
        check(f:visible()==8,"a different current SDK context starts a new authenticated ordering history")
    end)
    case("toggles and world changes do not reset the send budget",function()
        local f=fixture(8);f:enable();f.sent={}
        for iteration=1,100 do
            f.peer:set_enabled(false);f.peer:set_enabled(true)
            if iteration%2==0 then
                f.peer:world_changed();f.context="quota-context-"..iteration
                for _,player in f.players do player.context=f.context end
            end
            f.peer:step()
            f.peer:accept_riding(f:sample(),Visual.neutral(),f.world,f.now)
            f:advance(10)
        end
        check(#f.sent<=33,"repeated toggles and epoch changes retain the three-recipient ten-Hz budget")
        local last,total={},0
        for _,row in f.sent do
            total+=#row.payload+14
            local previous=last[row.to.id]
            check(not previous or row.at-previous>=100,"even a returning recipient cannot bypass the send cadence")
            last[row.to.id]=row.at
        end
        check(total<=4096,"cadence reset attempts cannot increase visual traffic above the bounded byte budget")
    end)
    case("a failed individual removal stays owed for retry",function()
        local f=fixture();f:enable();f:receive(f:packet());f.raise_remove=true
        f.peer:set_enabled(false)
        check(f.peer:status().entity_requests==8,"uncertain individual cleanup keeps its exact peer IDs")
        f.raise_remove=false;f.peer:step()
        check(f:visible()==0 and f.peer:status().entity_requests==0,"a later disabled step retries the owed removals")
    end)
    case("context change cannot bypass failed cleanup by assigning another slot",function()
        local f=fixture();f:enable();f:receive(f:packet(state(),10))
        check(f:visible()==8,"the original authenticated context owns one complete peer drawing")
        local before=#f.sets;f.raise_remove=true
        f.context="new-context-same-connection"
        for _,player in f.players do player.context=f.context end
        f:advance(100)
        check(#f.sets==before and f.peer:status().entity_requests==8,
            "failed retirement keeps the exact old eight IDs owed without publishing a new context")
        f:receive(f:packet(state(),11))
        check(#f.sets==before and f.peer:status().entity_requests==8,
            "a current envelope cannot escape owed cleanup by taking an unused peer slot")
        f.raise_remove=false;f:advance(100)
        check(f:visible()==0 and f.peer:status().entity_requests==0,
            "a later protected individual removal resolves the retired context before slot assignment")
        f:receive(f:packet(state(),1))
        check(f:visible()==8 and #f.sets==before+8,
            "the new authenticated context can publish only after the old IDs are removed")
    end)
    case("reentrant disable fences the remaining setters",function()
        local f=fixture();f:enable()
        f.on_set=function() f.peer:set_enabled(false) end
        f:receive(f:packet())
        check(#f.sets==1 and f:visible()==0,"cancellation during one setter cannot publish the remaining bike parts")
    end)
    case("incoming cadence limits redundant visual replacement",function()
        local f=fixture();f:enable();f:receive(f:packet(state(),10));f:advance(1)
        f:receive(f:packet(state(0),11))
        check(f:visible()==8,"a sender cannot replace its state again immediately")
        f:advance(50);f:receive(f:packet(state(0),11))
        check(f:visible()==0,"the same valid newer state can be accepted after the cadence window")
    end)
    case("outbound wheel rates come from consecutive accepted phases",function()
        local f=fixture();f:enable();local pose=Visual.neutral()
        f.peer:accept_riding(f:sample(),pose,f.world,f.now)
        f.now+=16;pose.front_wheel_phase=1.6;pose.rear_wheel_phase=-1.28;pose.crank_phase=.16
        f.peer:accept_riding(f:sample(),pose,f.world,f.now);f:advance(84)
        local found
        for _,row in f.sent do local s=Peer.codec.decode(row.payload);if s and s.mode==1 then found=s end end
        check(found~=nil,"a current accepted articulated drawing is available")
        near(found.spin[1],100,"front wheel velocity follows the accepted phase progression")
        near(found.spin[2],-80,"backward rear wheel velocity remains backward")
        near(found.spin[3],10,"crank velocity is independent of either wheel")
    end)
    case("quaternion interpolation takes the shortest equivalent arc",function()
        local a,b=state(),state();a.rotation={0,0,0,1};b.rotation={0,0,0,-1}
        local at=Peer.codec.interpolate(a,b,.5)
        check(at~=nil,"equivalent opposite-sign rotations interpolate")
        local actual=Visual.matrices(at.root,at.rotation,at.pose)
        local expected=Visual.matrices(a.root,a.rotation,a.pose)
        for part=1,8 do for index=1,16 do near(actual[part][index],expected[part][index],"opposite quaternion signs cannot make a half-turn") end end
    end)
    case("articulation interpolation crosses the angle seam",function()
        local a,b=state(),state();a.pose.barspin=math.pi-.1;b.pose.barspin=-math.pi+.1
        local at=Peer.codec.interpolate(a,b,.5)
        near(math.abs(at.pose.barspin),math.pi,"bars cross their seam through pi instead of zero")
        a.pose.movement_bike_lift=.1;b.pose.movement_bike_lift=.3
        a.pose.movement_bike_shift=-.2;b.pose.movement_bike_shift=.2
        at=Peer.codec.interpolate(a,b,.5)
        near(at.pose.movement_bike_lift,.2,"lift interpolates in metres")
        near(at.pose.movement_bike_shift,0,"forward shift interpolates in metres")
    end)
    case("wheel interpolation preserves full revolutions",function()
        local a,b=state(),state()
        local function wrap(x) return (x+math.pi)%(2*math.pi)-math.pi end
        a.spin={120,-100,30};b.spin=copy(a.spin)
        b.pose.front_wheel_phase=wrap(12);b.pose.rear_wheel_phase=wrap(-10);b.pose.crank_phase=wrap(3)
        local at=Peer.codec.interpolate(a,b,.5,.1)
        near(at.pose.front_wheel_phase,6,"the front wheel does not alias a full turn into backward motion")
        near(at.pose.rear_wheel_phase,-5,"the rear wheel keeps its independent backward revolution count")
        near(at.pose.crank_phase,1.5,"the cranks keep their independent cadence")
    end)

    return {cases=cases,assertions=assertions}
end
return Tests
