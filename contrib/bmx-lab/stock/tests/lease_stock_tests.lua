-- The stock input service begins watching the controller on the first request.
-- These constructed receipts describe a poll between API calls as well as a later tick.
local Source = require("./lease_source")
local Tests = {}
local gates = { allow_acquire = true, allow_drive = true }

local function fixture()
    local f = { calls = 0, reads = 0, releases = 0, handle = newproxy(), api = {} }
    local function row(mode)
        return { user = 2, sequence = "1", source_epoch = "2", context_generation = "3",
            mode = mode, transport = "xinput", source_identity = "observed_stream",
            native_consumption = "unobserved", physical_device_identity = "unobserved" }
    end
    local a = f.api
    function a.lease(user)
        assert(user == 2)
        f.calls += 1
        if f.fail then error("unknown result") end
        if f.refusal then return nil, f.refusal end
        return f.handle
    end
    function a.lease_read(handle)
        assert(handle == f.handle)
        f.reads += 1
        if not f.sample then return nil, "unavailable" end
        local s = row("observe")
        s.epoch, s.observed_ms, s.observation_serial, s.packet = newproxy(), "5012", "4", 1
        s.neutral = true
        s.pad = { buttons = 0, left_x = 0, left_y = 0, right_x = 0, right_y = 0, left_trigger = 0, right_trigger = 0 }
        f.issued = s
        return s
    end
    function a.lease_renew(handle, issued)
        assert(handle == f.handle and issued == f.issued)
        return true
    end
    function a.lease_state(handle)
        assert(handle == f.handle)
        local r = row("observe")
        r.requested_ms, r.expires_ms, r.renewals = "5000", "5260", "0"
        r.capture_reserved, r.orphaned, r.source_released = f.captured == true, false, false
        r.polls_in_flight, r.reason = 0, "none"
        if f.poll or f.sample then
            r.status, r.observed_ms, r.last_observation = "active", "5012", "4"
        else
            r.status, r.observed_ms, r.last_observation = "warming", "0", "0"
        end
        return r
    end
    function a.lease_capture(handle, issued)
        assert(handle == f.handle and issued == f.issued)
        f.captured = true
        return true
    end
    function a.lease_capture_state(handle)
        assert(handle == f.handle and f.captured)
        local r = row("capture")
        r.generation, r.revision, r.expires_ms = "1", "2", "5260"
        r.debt, r.phase, r.reason = true, "capturing", "none"
        r.publications, r.neutral_releases, r.polls_in_flight = "1", "0", 0
        r.quarantined, r.orphaned, r.callbacks_unknown = false, false, false
        return r
    end
    function a.lease_release() f.releases += 1 return true end
    function a.lease_release_capture() return true end
    function a.lease_acknowledge() return false end
    function a.lease_acknowledge_capture() return false end
    f.source = Source.new(a, { observation_warmup_ms = 500 })
    assert(f.source:arm(2, 1000))
    function f.step(now, permission) return f.source:step(now, permission or gates) end
    return f
end

function Tests.run()
    local cases, assertions = 0, 0
    local function check(value, why) assertions += 1 assert(value, why) end
    for _, reason in { "source_unavailable", "source_stale", "invalid_source", "busy" } do
        cases += 1
        local f = fixture()
        f.refusal = reason
        local pending = f.step(1000)
        check(pending.phase == "armed" and not pending.input_ok and not pending.lease_handle, reason)
        f.step(1000)
        check(f.calls == 1 and f.reads == 0, "no duplicate request in one tick")
        f.refusal = nil
        local warming = f.step(1016)
        check(warming.phase == "warming" and warming.lease_handle == f.handle and not warming.input_ok, "cold admission")
        f.poll = true
        local raced = f.step(1032)
        check(raced.phase == "warming" and not raced.input_ok, "poll between read and state did not issue a sample")
        f.sample = true
        local first = f.step(1048)
        check(not first.input_ok, "pre-capture sample cannot authorize motion")
        local active = f.step(1064)
        check(active.input_ok and f.source:authorize(active, true) and f.source:authorize(active), "post-capture sample")
        f.sample = false
        local lost = f.step(1080)
        check(not lost.input_ok and f.releases == 1 and f.calls == 2, "never reacquire a lost lease")
    end
    for _, reason in { "menu_open", "focus_lost", "client_not_ready", "interference", "capacity", "wrong_thread" } do
        cases += 1
        local f = fixture()
        f.refusal = reason
        check(f.step(1000).phase == "complete" and f.step(1016).phase == "complete" and f.calls == 1,
            "non-startup refusal must terminate: " .. reason)
    end
    local f = fixture()
    f.refusal = "source_unavailable"
    f.step(1000)
    check(f.step(1500).phase == "complete" and f.calls == 1, "do not acquire after deadline")
    f = fixture()
    f.refusal = "source_stale"
    f.step(1000)
    check(f.step(1016, {}).phase == "complete" and f.calls == 1, "loss of acquire gate during warmup")
    f = fixture()
    f.fail = true
    check(f.step(1000).phase == "cleanup_unknown" and f.step(1016).phase == "cleanup_unknown" and f.calls == 1,
        "unknown request outcomes must not trigger retries")
    return {cases = cases + 3, assertions = assertions, constructed = true, gameplay = false}
end

return Tests
