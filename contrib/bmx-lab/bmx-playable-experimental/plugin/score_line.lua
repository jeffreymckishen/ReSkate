-- The bike's line in skate.'s own score HUD at the bottom left (reskate.hud.score_line, permission "hud.score"),
-- built each tick from the mod's own scoring (score_runtime.lua, read through Entry's score_view). It is display
-- only: the SDK never counts it toward the game's score, challenges, XP or progression, and nothing here changes
-- what the mod scores. Every reskate call comes in through R, so the suites run it with constructed services
-- (Test/score_line_tests.lua).
--
-- The mod's scoring keeps each hop on its own: a hop opens at its first catch, and at the measured landing it is
-- banked (landed_combos and banked_total go up, last_closed holds it) or lost (last_closed says so and its points
-- are gone). In scoremap4 a hop was open only 0.15 to 0.30 s, from the catch to the landing, so shown as it is it
-- would flash. This line chains hops the way skate.'s own line chains tricks:
-- - A line opens at a hop's first catch. Its history keeps the newest 5 catches; the published list alternates
--   between 4 and 5 after it first fills, so each further catch changes the native list's count.
-- - The big number is the current hop's scaled base points, kept after landing until the next catch.
-- - LINE sums the scaled base points of banked hops, without their multipliers, each floored to a whole number. The
--   ring is the whole line's bank divided by the sum of those base points before the floor, rounded to a tenth (1
--   before the first bank). Pending or lost hops change neither.
-- - The timer is full at the line's start and at each banked hop, and drains a tenth a second, as skate.'s does, so
--   hops chain into one line while it runs. It holds while a hop is in the air with its tricks caught, so a line
--   never runs out under a hop whose bank or loss is still to come.
-- - When the timer runs out the line shows closed, skate.'s 'LINE: N' look, for 2 s, and then goes.
-- - A hop the mod loses (a landing it does not bank, or a crash or Return that cancels the ride's scoring) ends the
--   line: the mod keeps what it banked and drops the hop, so the line closes showing what was banked, or goes at once
--   if nothing was.
-- Held tricks (manuals, nose manuals, grinds and stalls, held_score.lua) come in as score_view's fourth value and join
-- the same line, display only, as the air hops do:
-- - A held trick that has held long enough shows as a new row. Its name never carries its time or distance, so while
--   only its points grow the rows stay the same and the SDK makes no new row.
-- - The big number shows one unit: the hop in the air and the held points still to bank, each scaled and floored and
--   then added. Once all of it has banked it stays up, the hop's banked points plus the held chunk's banked points,
--   until the next unit starts. A catch starts one unless held points are still to bank (a manual popped into the
--   hop, or a grind before it, belongs with that hop). A held row starts one unless a hop is in the air or held
--   points from before it are still to bank (a grind after a catch, or a second manual joining a chunk still on the
--   wheels, belongs with them). So after a hop and its held chunk bank on one landing, the next manual's row starts
--   the big number again from that manual's points alone. A row and a hop's bank in one tick, with nothing held left
--   to bank, are one go, unless the row is a manual or nose manual and the hop was seen in the air before: those need
--   a wheel down, so it came after the landing. A loss ends the line, and the next row or catch opens a new one with
--   its own big number.
-- - A held bank adds its scaled base points to LINE and its bank and base points to the ring, as a hop's does, and
--   refills the timer. The timer holds while a shown held trick still grows, or while a held chunk waits to bank with no shown
--   held trick under way (held_score.lua view's holding). A shown trick that has stopped growing (at its cap, or a
--   stall past 1.5 s) stops holding it half a second later, so a very long stall lets the timer run out with its
--   points still to bank; they then bank into a new line.
-- - A held chunk the mod loses (a bad landing, a crash, a Return) ends the line as a lost hop does. When a bank and a
--   loss come in one tick, the held view's last_outcome says which came last, so a bank before the loss is in the
--   closed line and one after it opens a new line. A held bank in the tick the ride's scoring stops came before the
--   stop (a stopped ride banks nothing), so it is in the line the stop closes.
-- With no held view, or one this module cannot read, the line is exactly the air hops' line, and a held view that
-- goes away mid-line (Ride drops a held ledger that faults) takes its held points and its hold on the timer with it.
-- The line belongs to the bike: it opens only while Entry rides, an ended ride's line finishes closing while the ride
-- ends (fallen, stopped, returning), and in any other phase, on the board or on foot, the HUD is the game's and the
-- line goes at once. While nothing is to be shown nothing is sent, and the mod draws no panel of its own in its place.
--
-- Each catch keeps an identity alongside its name. The SDK reads the latest list on its own HUD tick.
-- Keeping a full list changed its model but lost native labels after five identical catches, so each new catch
-- after the fifth alternates a persistent count of 4 or 5. Refresh and landing keep that catch's count and IDs;
-- restoring a dropped tail without a catch would manufacture rows. This is a bounded latest list, not an event
-- queue: a HUD pass that misses an entire catch can also miss that count change. The required SDK trick_ids
-- field is parallel to tricks, oldest first, with distinct positive safe integers retained with their rows.
local Line={}
-- Points on screen are the mod's points times this, so bike numbers read like skate.'s. The mod's authored bases
-- (Barspin 200, Tailwhip 350, C0 uncalibrated) are about a hundred times skate.'s own: its board tricks scored Ollie 2,
-- Heelflip 22 and Kickflip 15 in scoremap4, so one bike hop would read like a whole board line. A tenth makes a
-- Barspin hop (200 x1.5, banked as 300) show LINE 20 x1.5 and a Barspin and Tailwhip (550 x2 x1.2 = 1320) show
-- LINE 55 x2.4. Only the screen is scaled: the mod's own scoring and its totals are not.
local DISPLAY_SCALE=0.1
-- skate.'s line timer, measured in scoremap4: full at each bank, draining 0.1 a second, so a line lasts about 10 s
-- after its last trick.
local DRAIN_PER_SECOND=0.1
-- An ended line keeps 'LINE: N' up this long, as skate.'s does (2.0 s, scoremap1 and scoremap4).
local CLOSED_MS=2000
-- The API's limits: 5 rows (the widget draws the newest 3), names of 1 to 63 bytes, points to 999,999,999, the
-- ring's number 1 to 99.
local MOST_TRICKS,MOST_NAME_BYTES,MOST_POINTS=5,63,999999999
local MOST_ROW_ID=9007199254740991
local LEAST_RING,MOST_RING=1,99
-- A tick longer than this is taken as this long, so a hitch drains the timer by at most a tenth.
local LONGEST_TICK_MS=1000
-- Refusals are logged once each, and at most this many different ones in a load.
local MOST_REASONS=16
-- Entry's phases. The line opens and runs while the bike rides. Once that ride ends it can only close; in any other
-- phase it goes.
local RIDING="riding"
local ENDING=table.freeze({fallen=true,stopped=true,returning=true})
-- The held rows that show only with a wheel on the ground: held_score.lua's names for a manual and a nose manual.
-- Its grinds and stalls show on the pegs with no wheel down.
local ON_THE_WHEELS=table.freeze({Manual=true,["Nose Manual"]=true})
local function finite(v) return type(v)=="number" and v==v and math.abs(v)<math.huge end
local function count(v) return finite(v) and v>=0 and v<=MOST_POINTS and v%1==0 and v or nil end
local function call(fn,...)
    if type(fn)~="function" then return table.pack(false,"unavailable") end
    return table.pack(pcall(fn,...))
end
-- What the screen shows for raw mod points. The small lift keeps a product like 20.000000000000004 or 131.99999 on
-- its whole number; the API floors what it is given.
local function on_screen(raw) return math.clamp(math.floor(raw*DISPLAY_SCALE+1e-6),0,MOST_POINTS) end
-- The ring belongs to the whole banked line. Weighting by its base sum includes each hop's combination bonus
-- without multiplying an already multiplied total again. Its tenth matches skate.'s displayed precision. The base
-- is the line's mod points before the floor LINE takes (raw), scaled here: held chunks need not be multiples of ten,
-- and in trial t40 (a trial copy of the mod) a grind of 95 banked as 142 read 142 / 9 = x1.6 over its floored 9, where
-- one kind is x1.5. Where every hop's base is a multiple of ten, LINE holds the base exactly and the ring reads as it
-- did when it divided by LINE: compared offline in doubles over every bank up to six times every base sum that is a
-- multiple of ten up to 20,000 points, and 40 million samples to a billion, with no difference. A trick repeated in
-- one hop scores less each time (score_runtime.lua totals: two One Footers are 175), so such a hop's base is not a
-- multiple of ten and its line can read lower than over LINE, never higher (Test/score_line_tests.lua
-- hop_ring_repeated_trick: x2.1, where LINE would give x2.2).
local function ring(banked,base)
    local m=base>0 and banked*DISPLAY_SCALE/base or 1
    return math.clamp(math.floor(m*10+0.5)/10,LEAST_RING,MOST_RING)
end
-- A row's name as the API takes it. The mod's own names are short printable ASCII; anything else is left out
-- rather than allowed to make the call raise.
local function name_of(row)
    local name=type(row)=="table" and row.name or nil
    if type(name)~="string" or #name<1 or #name>MOST_NAME_BYTES or string.find(name,"[^ -~]") then return nil end
    return name
end
-- The parts of a score view (score_runtime.lua view, as Ride's score_snapshot copies it) this module reads, or nil.
local function readable(v)
    if type(v)~="table" or type(v.active)~="boolean" or type(v.stopped)~="boolean" then return nil end
    if not count(v.landed_combos) or not count(v.banked_total) or not count(v.tricks) then return nil end
    return v
end
-- The parts of a held view (held_score.lua view, through Ride's status) this module reads, or nil.
local function readable_held(h)
    if type(h)~="table" or h.scope~="authored_mod_held_score_only" or h.native_score~=false then return nil end
    if type(h.active)~="boolean" or type(h.holding)~="boolean" or type(h.stopped)~="boolean" then return nil end
    if not count(h.started) or not count(h.banked_count) or not count(h.banked_points) or not count(h.banked_total)
        or not count(h.lost_count) or not count(h.pending_points) or type(h.rows)~="table" then return nil end
    return h
end
function Line.new(R,bike)
    assert(type(R)=="table" and type(bike)=="table","services and the Entry required")
    local function trace(line) call(R.log,"[BMX] "..line) end
    -- seen: the last view's counters, to tell a bank, a loss or a new ride's ledger from the next view.
    -- line: what is on screen, or nil. hop: the hop in the air with its tricks caught, or nil.
    local seen,line=nil,nil
    -- asked: a line was sent since the last nil, so the end sends nil once. broken: the call is unavailable or
    -- raised, and is never made again.
    local asked,broken,unloaded=false,false,false
    local said,reasons=0,{}
    -- The HUD can miss a close between requests, so a new line must not reuse the last line's catch identities.
    -- If safe integer identities ever run out, this display stops rather than silently reusing a catch.
    local next_row_id,row_ids_exhausted=0,false
    local object={}
    local function new_line()
        -- held: the held points in the big number; held_open: whether they are still to bank. raw: the banked base
        -- points as the mod scored them, for the ring. It needs no cap: past ten times the bank's cap the ring is 1
        -- whether or not LINE has stopped at its own.
        return {rows={},row_ids={},visible_limit=MOST_TRICKS,banked=0,base=0,raw=0,points=0,multiplier=1,timer=1,hop=nil,closed=false,closed_ms=0,
            held=0,holding=false,held_open=false}
    end
    local function add_names(rows,n)
        if type(rows)~="table" or n<=0 then return end
        local last=#rows
        for i=math.max(1,last-n+1),last do
            local name=name_of(rows[i])
            if name then
                if next_row_id==MOST_ROW_ID then
                    if not row_ids_exhausted then trace("The bike's score line is off: catch identities exhausted.") end
                    row_ids_exhausted=true;return
                end
                -- Only a new valid catch changes this phase. Banking or retrying it must keep the same list.
                if #line.rows==MOST_TRICKS then
                    line.visible_limit=line.visible_limit==MOST_TRICKS and MOST_TRICKS-1 or MOST_TRICKS
                end
                next_row_id+=1
                line.rows[#line.rows+1]=name
                line.row_ids[#line.row_ids+1]=next_row_id
                if #line.rows>MOST_TRICKS then table.remove(line.rows,1);table.remove(line.row_ids,1) end
            end
        end
    end
    -- The line ends without its hop in the air: what was banked stays up, closed, for CLOSED_MS, or the line goes.
    local function close()
        if not line or line.closed then return end
        line.hop=nil
        if on_screen(line.banked)>0 then line.closed,line.closed_ms,line.timer=true,0,0 else line=nil end
    end
    local function drain(dt)
        if not line then return end
        if line.closed then
            line.closed_ms+=dt
            if line.closed_ms>=CLOSED_MS then line=nil end
        elseif not line.hop and not line.holding then
            line.timer=math.max(0,line.timer-DRAIN_PER_SECOND*dt/1000)
            if line.timer<=0 then close() end
        end
    end
    -- One hop banked: the view's last_closed is it, and banked_total rose by its total.
    local function bank(closed,gained,riding)
        if not line or line.closed then
            if not riding then return end
            -- A hop banked without a catch seen before it (both in one step) still opens a line.
            line=new_line()
        end
        -- Whether this hop was seen in the air, with its tricks caught, before the view that banks it.
        local seen_hop=line.hop~=nil
        local c=type(closed)=="table" and closed.outcome=="landed" and closed or nil
        if c then
            -- A catch first seen in its own landing's view was still a new trick in the air, so a banked held chunk
            -- still showing leaves the big number, as at catch(). Held points that were still to bank are put back
            -- from the held view after this (follow_held), so they stay in this hop's go.
            if not line.hop then line.held=0 end
            -- A catch that came in the same step as the landing is named from the banked record.
            add_names(c.rows,(count(c.tricks) or 0)-(line.hop and line.hop.tricks or 0))
            line.points=count(c.points) or line.points
        end
        line.base=math.min(MOST_POINTS,line.base+on_screen(line.points))
        line.raw+=line.points
        line.banked=math.min(MOST_POINTS,line.banked+gained)
        line.multiplier=ring(line.banked,line.raw*DISPLAY_SCALE)
        line.hop,line.timer=nil,1
        return seen_hop
    end
    -- A new catch, or more tricks caught in the hop under way. True when the catch started a new big number with no
    -- held points in it.
    local function catch(v,h)
        local hop=line and not line.closed and line.hop or nil
        local known=hop and hop.tricks or 0
        local fresh=false
        if v.tricks>known then
            if not line or line.closed then line=new_line() end
            line.hop=line.hop or {tricks=0}
            add_names(v.rows,v.tricks-line.hop.tricks)
            line.hop.tricks=v.tricks
            -- A banked held chunk's points stay in the big number until this catch; held points still to bank stay.
            if h==nil or h.pending_points==0 then line.held,line.held_open,fresh=0,false,true end
        elseif not hop then return false end
        line.points=count(v.pending_points) or line.points
        return fresh
    end
    -- A held bank: banked_points and banked_total rose by these.
    local function held_bank(points,score,riding)
        if not line or line.closed then
            if not riding then return end
            line=new_line()
        end
        line.base=math.min(MOST_POINTS,line.base+on_screen(points))
        line.raw+=points
        line.banked=math.min(MOST_POINTS,line.banked+score)
        line.multiplier=ring(line.banked,line.raw*DISPLAY_SCALE)
        line.timer=1
    end
    -- After the air hops' logic: prev is the last tick's seen, fresh whether the air view is a new ride's, caught
    -- whether a catch this tick started a new big number, air_banked whether a hop banked this tick, seen_hop whether
    -- that hop was seen in the air before this tick (the rule is in the header).
    local function follow_held(h,riding,fresh,prev,caught,air_banked,seen_hop)
        -- A new ride's ledger, or one whose counters went back, is a baseline: nothing banked, lost or shown.
        if fresh or prev==nil or prev.hs==nil or h.started<prev.hs or h.banked_count<prev.hb
            or h.banked_points<prev.hbp or h.banked_total<prev.hbt or h.lost_count<prev.hl then return end
        local lost,banked=h.lost_count>prev.hl,h.banked_count>prev.hb
        -- A bank and a loss in one tick: the one that came last is applied last.
        local lost_last=lost and banked and h.last_outcome=="lost"
        if lost and not lost_last then close() end
        if banked then held_bank(h.banked_points-prev.hbp,h.banked_total-prev.hbt,riding) end
        if lost_last then close() end
        -- Rows shown in a tick whose loss left nothing to bank were lost with it, and open nothing.
        if riding and h.started>prev.hs and not (lost and h.pending_points==0) then
            local n=math.min(h.started-prev.hs,#h.rows)
            if not line or line.closed then line=new_line() end
            -- After a bank in this tick, any points still to bank came after it. Without a hop in the air or held
            -- points from before still to bank, the row starts a new big number. A row shown in a tick whose landing
            -- banked a hop, with nothing held left to bank, is taken as banked on that landing, so in that hop's go,
            -- unless it could not have come before the landing: a manual or nose manual needs a wheel down
            -- (held_score.lua step), so after a catch seen in the air before this tick one came after the landing.
            -- The newest row decides, as the one shown last. A view can hold orders this cannot tell apart (README,
            -- The score HUD).
            local newest=name_of(h.rows[#h.rows])
            local joins=line.hop~=nil
                or air_banked and h.pending_points==0 and not (seen_hop and ON_THE_WHEELS[newest or ""])
                or line.held_open and not (banked and h.pending_points>0)
            if not joins then line.points,line.held=0,0 end
            add_names(h.rows,n)
        end
        if line and not line.closed then
            if h.pending_points>0 then line.held,line.held_open=h.pending_points,true
            else
                -- What banked stays in the big number, unless a catch after it has started a new one.
                if banked and not caught then line.held=h.banked_points-prev.hbp end
                line.held_open=false
            end
            line.holding=h.holding
        end
    end
    local function follow(v,riding,h)
        -- A new ride makes a new ledger: its counters start again, and its first view is a baseline, not a bank.
        local fresh=seen==nil or seen.stopped and not v.stopped
            or v.landed_combos<seen.landed or v.banked_total<seen.banked
        if fresh and seen~=nil then close() end
        local base=fresh and {landed=v.landed_combos,banked=v.banked_total,stopped=false} or seen
        local air_banked=v.landed_combos>base.landed
        local seen_hop=false
        if air_banked then seen_hop=bank(v.last_closed,v.banked_total-base.banked,riding)==true
        elseif line and line.hop and (not v.active or v.tricks<line.hop.tricks) then close() end
        local caught=riding and v.active and not v.stopped and catch(v,h) or false
        local prev=seen
        seen={landed=v.landed_combos,banked=v.banked_total,stopped=v.stopped}
        if h then
            follow_held(h,riding,fresh,prev,caught,air_banked,seen_hop)
            seen.hs,seen.hb,seen.hbp,seen.hbt,seen.hl=h.started,h.banked_count,h.banked_points,h.banked_total,h.lost_count
        elseif line then
            -- No held view (none, unreadable, or gone after a fault): nothing held is shown or holds the timer, so the
            -- line drains and closes as an air-only line does. A view that comes back is a baseline (seen.hs is nil).
            line.held,line.holding,line.held_open=0,false,false
        end
        -- The ride's scoring stopped (a crash, a Return, a fault): it banks nothing more for this ride. It closes the
        -- line after the held view is followed, since a held bank in the same tick came before the stop.
        if v.stopped and not base.stopped then close() end
    end
    local function send(t)
        if broken then return end
        local out=call(R.hud and R.hud.score_line,t)
        if not out[1] then
            broken=true
            if type(R.hud)~="table" or type(R.hud.score_line)~="function" then
                trace("This ReSkate has no score line (reskate.hud.score_line); bike tricks are not shown in the game's score HUD.")
            else trace("The bike's score line is off: "..string.sub(tostring(out[2]),1,160)) end
            return
        end
        if t==nil or out[2]==true then return end
        -- Refused: the line keeps its state and is asked for again next tick. Each reason is said once.
        local why=string.sub(out[2]==false and tostring(out[3]) or "unexpected answer",1,160)
        if not reasons[why] and said<MOST_REASONS then
            reasons[why]=true;said+=1
            trace("The bike's score line is held back: "..why)
        end
    end
    local function publish()
        if row_ids_exhausted then line=nil end
        if line then
            asked=true
            local rows,row_ids={},{}
            for i=math.max(1,#line.rows-line.visible_limit+1),#line.rows do
                rows[#rows+1]=line.rows[i];row_ids[#row_ids+1]=line.row_ids[i]
            end
            send({tricks=rows,trick_ids=row_ids,
                points=math.clamp(on_screen(line.points)+on_screen(line.held),0,MOST_POINTS),line=line.base,
                multiplier=line.multiplier,timer=math.clamp(line.timer,0,1),closed=line.closed})
        elseif asked then
            asked=false
            send(nil)
        end
    end
    function object:step(dt_ms)
        if unloaded then return end
        local dt=finite(dt_ms) and math.clamp(dt_ms,0,LONGEST_TICK_MS) or 0
        local out=call(bike.score_view,bike)
        local v=out[1] and readable(out[2]) or nil
        -- call() packs pcall's answer, so score_view's fourth value, the held view, is out[5].
        local h=v and readable_held(out[5]) or nil
        -- No ride, or no score to read: nothing to show. Entry's status is read only while there is a view.
        if not v then seen,line=nil,nil;publish();return end
        -- A ride whose scoring has stopped can open nothing, so with nothing on screen its view is only followed. Entry
        -- can go on giving the last ride's view after it, and this spares a status read every tick on the board.
        if v.stopped and not line then follow(v,false,h);publish();return end
        local status=call(bike.status,bike)
        local phase=status[1] and type(status[2])=="table" and status[2].phase or nil
        if phase~=RIDING and not ENDING[phase] then
            -- The view is still followed, with nothing opened, so a ride's old banks are not taken as new later.
            line=nil;follow(v,false,h)
        else
            drain(dt)
            follow(v,phase==RIDING,h)
            -- The ride ended before its scoring said so: the line ends with it.
            if phase~=RIDING then close() end
        end
        publish()
    end
    -- What is on screen, for the suites.
    function object:status()
        local l=line
        return table.freeze({shown=l~=nil,asked=asked,broken=broken,closed=l and l.closed or false,
            hop_open=l~=nil and l.hop~=nil,timer=l and l.timer or 0,rows=l and table.freeze(table.clone(l.rows)) or table.freeze({}),
            points=l and math.clamp(on_screen(l.points)+on_screen(l.held),0,MOST_POINTS) or 0,line=l and l.base or 0,
            multiplier=l and l.multiplier or 1,held=l and on_screen(l.held) or 0,holding=l and l.holding or false})
    end
    function object:unload()
        if unloaded then return end
        line=nil;publish()
        unloaded=true;seen=nil
    end
    return table.freeze(object)
end
Line.rules=table.freeze({display_scale=DISPLAY_SCALE,drain_per_second=DRAIN_PER_SECOND,closed_ms=CLOSED_MS,
    most_tricks=MOST_TRICKS})
return table.freeze(Line)
