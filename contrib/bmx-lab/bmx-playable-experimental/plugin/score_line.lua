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
-- - LINE sums the scaled base points of banked hops, without their multipliers. The ring is the whole line's scaled
--   bank divided by that sum, rounded to a tenth (1 before the first bank). Pending or lost hops change neither.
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
-- - The big number is the current hop's points plus the held points still to bank, each scaled and floored, and it
--   stays after landing until the next catch. The first held row after a bank starts a new big number.
-- - A held bank adds its scaled base points to LINE and its scaled bank to the ring, as a hop's does, and refills the
--   timer. The timer holds while a held trick still grows or a held chunk waits to bank.
-- - A held chunk the mod loses (a bad landing, a crash, a Return) ends the line as a lost hop does.
-- With no held view, or one this module cannot read, the line is exactly the air hops' line.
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
-- without multiplying an already multiplied total again. Its tenth matches skate.'s displayed precision.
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
        return {rows={},row_ids={},visible_limit=MOST_TRICKS,banked=0,base=0,points=0,multiplier=1,timer=1,hop=nil,closed=false,closed_ms=0,
            held=0,holding=false}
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
        local c=type(closed)=="table" and closed.outcome=="landed" and closed or nil
        if c then
            -- A catch that came in the same step as the landing is named from the banked record.
            add_names(c.rows,(count(c.tricks) or 0)-(line.hop and line.hop.tricks or 0))
            line.points=count(c.points) or line.points
        end
        line.base=math.min(MOST_POINTS,line.base+on_screen(line.points))
        line.banked=math.min(MOST_POINTS,line.banked+gained)
        line.multiplier=ring(line.banked,line.base)
        line.hop,line.timer=nil,1
    end
    local function catch(v,h)
        local hop=line and not line.closed and line.hop or nil
        local known=hop and hop.tricks or 0
        if v.tricks>known then
            if not line or line.closed then line=new_line() end
            line.hop=line.hop or {tricks=0}
            add_names(v.rows,v.tricks-line.hop.tricks)
            line.hop.tricks=v.tricks
            -- A banked held chunk's points stay in the big number until this catch; held points still to bank stay.
            if h==nil or h.pending_points==0 then line.held=0 end
        elseif not hop then return end
        line.points=count(v.pending_points) or line.points
    end
    -- A held bank: banked_points and banked_total rose by these.
    local function held_bank(points,score,riding)
        if not line or line.closed then
            if not riding then return end
            line=new_line()
        end
        line.base=math.min(MOST_POINTS,line.base+on_screen(points))
        line.banked=math.min(MOST_POINTS,line.banked+score)
        line.multiplier=ring(line.banked,line.base)
        line.timer=1
    end
    -- After the air hops' logic: prev is the last tick's seen, fresh whether the air view is a new ride's.
    local function follow_held(h,riding,fresh,prev)
        -- A new ride's ledger, or one whose counters went back, is a baseline: nothing banked, lost or shown.
        if fresh or prev==nil or prev.hs==nil or h.started<prev.hs or h.banked_count<prev.hb
            or h.banked_points<prev.hbp or h.banked_total<prev.hbt or h.lost_count<prev.hl then return end
        if h.lost_count>prev.hl then close() end
        if h.banked_count>prev.hb then held_bank(h.banked_points-prev.hbp,h.banked_total-prev.hbt,riding) end
        if riding and h.started>prev.hs then
            local n=math.min(h.started-prev.hs,#h.rows)
            if not line or line.closed then line=new_line() end
            -- A held row after a bank starts the big number again; one joining an unbanked hop or chunk adds to it.
            if line.hop==nil and line.held==0 then line.points=0 end
            add_names(h.rows,n)
        end
        if line and not line.closed then
            if h.pending_points>0 then line.held=h.pending_points end
            line.holding=h.holding
        end
    end
    local function follow(v,riding,h)
        -- A new ride makes a new ledger: its counters start again, and its first view is a baseline, not a bank.
        local fresh=seen==nil or seen.stopped and not v.stopped
            or v.landed_combos<seen.landed or v.banked_total<seen.banked
        if fresh and seen~=nil then close() end
        local base=fresh and {landed=v.landed_combos,banked=v.banked_total,stopped=false} or seen
        if v.landed_combos>base.landed then bank(v.last_closed,v.banked_total-base.banked,riding)
        elseif line and line.hop and (not v.active or v.tricks<line.hop.tricks) then close() end
        -- The ride's scoring stopped (a crash, a Return, a fault): it banks nothing more for this ride.
        if v.stopped and not base.stopped then close() end
        if riding and v.active and not v.stopped then catch(v,h) end
        local prev=seen
        seen={landed=v.landed_combos,banked=v.banked_total,stopped=v.stopped}
        if h then
            follow_held(h,riding,fresh,prev)
            seen.hs,seen.hb,seen.hbp,seen.hbt,seen.hl=h.started,h.banked_count,h.banked_points,h.banked_total,h.lost_count
        end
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
