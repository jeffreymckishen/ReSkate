#include "plugin_api.h"
#include "lua.h"
#include "lualib.h"
#include <charconv>
#include <cmath>
#include <cstring>
#include <limits>
#include <new>

namespace dingosdk::plugins {
namespace {
using namespace owned_body;
constexpr char handle_type[] = "reskate.world.physics.body";
constexpr char epoch_type[] = "reskate.world.physics.epoch";
constexpr char follow_type[] = "reskate.world.physics.follow";
struct BodyValue { std::uint64_t owner{}; Handle handle{}; };
struct EpochValue { std::uint64_t owner{}; Handle handle{}; Sample sample{}; };
// The body is copied at reserve, so a renewal's epoch can be bound to the
// followed body here, before the backend. It grants nothing on its own.
struct FollowValue {
    std::uint64_t owner{}; body_follow_api::Handle handle{}; Handle body{};
    body_follow_api::Lifetime lifetime{body_follow_api::Lifetime::fixed};
};
constexpr char hit_owner_type[] = "reskate.world.physics.hit_owner";
// Equality only: two hit shapes with the same read-time owner slot, inside one
// plugin instance, SDK world generation and measured epoch serial. It names no
// owner, index, kind or generation, and grants nothing.
struct HitOwnerValue { std::uint64_t owner{}, world{}, serial{}; std::uint32_t slot{}; };
int hit_owner_equal(lua_State* L) {
    const auto& a = *static_cast<const HitOwnerValue*>(luaL_checkudata(L, 1, hit_owner_type));
    const auto& b = *static_cast<const HitOwnerValue*>(luaL_checkudata(L, 2, hit_owner_type));
    lua_pushboolean(L, a.owner == b.owner && a.world == b.world && a.serial == b.serial && a.slot == b.slot);
    return 1;
}
void fields(lua_State* L, int at, std::initializer_list<const char*> names) {
    luaL_checktype(L, at, LUA_TTABLE);
    at = lua_absindex(L, at);
    lua_pushnil(L);
    while (lua_next(L, at)) {
        std::size_t size{};
        const char* key = lua_type(L, -2) == LUA_TSTRING ? lua_tolstring(L, -2, &size) : nullptr;
        bool found{};
        if (key) for (const char* expected : names) found = found || std::string_view(key, size) == expected;
        if (!found) luaL_error(L, "unknown native body field");
        lua_pop(L, 1);
    }
}
void array_fields(lua_State* L, int at, std::size_t count) {
    at = lua_absindex(L, at);
    lua_pushnil(L);
    while (lua_next(L, at)) {
        if (lua_type(L, -2) != LUA_TNUMBER) luaL_error(L, "ray batch lists have only sequential integer keys");
        const double key = lua_tonumber(L, -2);
        if (!std::isfinite(key) || key < 1 || key > static_cast<double>(count) || std::floor(key) != key)
            luaL_error(L, "ray batch lists have only sequential integer keys");
        lua_pop(L, 1);
    }
}
Vec vec_field(lua_State* L, int at, const char* name, bool optional = false) {
    lua_getfield(L, at, name);
    Vec v{};
    if (!optional || !lua_isnil(L, -1)) v = position_of(L, -1, name);
    lua_pop(L, 1);
    return v;
}
float number_field(lua_State* L, int at, const char* name) {
    lua_getfield(L, at, name);
    const double v = luaL_checknumber(L, -1);
    lua_pop(L, 1);
    if (!std::isfinite(v) || std::abs(v) > 1000000) luaL_error(L, "native body %s must be finite and bounded", name);
    return static_cast<float>(v);
}
BodyValue body(lua_State* L, Plugin& p, int at) {
    const auto& value = *static_cast<const BodyValue*>(luaL_checkudata(L, at, handle_type));
    if (value.owner != p.instance()) luaL_error(L, "native body belongs to another plugin instance");
    return value;
}
void metatable(lua_State* L, const char* name) {
    luaL_newmetatable(L, name);
    lua_pushstring(L, "locked");
    lua_setfield(L, -2, "__metatable");
    lua_setreadonly(L, -1, true);
    lua_pop(L, 1);
}
template<class T> void opaque(lua_State* L, const T& value, const char* name) {
    new (lua_newuserdata(L, sizeof(T))) T(value);
    luaL_getmetatable(L, name);
    lua_setmetatable(L, -2);
}
void text_number(lua_State* L, std::uint64_t value) { const auto text = std::to_string(value); lua_pushlstring(L, text.data(), text.size()); }
std::uint64_t sequence(lua_State* L, int at) {
    luaL_checktype(L, at, LUA_TSTRING);
    std::size_t size{};
    const char* text = luaL_checklstring(L, at, &size);
    std::uint64_t value{};
    const auto parsed = std::from_chars(text, text + size, value);
    if (!size || text[0] == '0' || parsed.ec != std::errc{} || parsed.ptr != text + size || !value) luaL_argerror(L, at, "a receipt's sequence string");
    return value;
}
void push_sample(lua_State* L, const BodyValue& b, const Sample& sample) {
    lua_createtable(L, 0, 9);
    opaque(L, EpochValue{b.owner, b.handle, sample}, epoch_type);
    lua_setfield(L, -2, "epoch");
    text_number(L, sample.epoch.serial);
    lua_setfield(L, -2, "serial");
    lua_pushnumber(L, sample.epoch.time);
    lua_setfield(L, -2, "time");
    lua_pushnumber(L, sample.epoch.seconds);
    lua_setfield(L, -2, "seconds");
    push_position(L, sample.position);
    lua_setfield(L, -2, "position");
    push_position(L, sample.velocity);
    lua_setfield(L, -2, "velocity");
    push_position(L, sample.angular_velocity);
    lua_setfield(L, -2, "angular_velocity");
    push_position(L, sample.inertia);
    lua_setfield(L, -2, "inertia");
    lua_pushnumber(L, sample.mass);
    lua_setfield(L, -2, "mass");
    push_quaternion(L, sample.rotation);
    lua_setfield(L, -2, "rotation");
}
FollowValue follow_at(lua_State* L, Plugin& p, int at) {
    const auto value = *static_cast<const FollowValue*>(luaL_checkudata(L, at, follow_type));
    if (value.owner != p.instance()) luaL_error(L, "follow handle belongs to another plugin instance");
    return value;
}
FollowValue follow(lua_State* L, Plugin& p) {
    if (lua_gettop(L) != 1) luaL_error(L, "an opaque follow handle is the only argument");
    return follow_at(L, p, 1);
}
body_follow_api::Attachment follow_attachment(lua_State* L, int at) {
    fields(L, at, {"offset_from_com", "root_in_body", "cleanup", "motion_policy", "lifetime", "lead"});
    body_follow_api::Attachment attachment;
    attachment.offset_from_com = vec_field(L, at, "offset_from_com");
    lua_getfield(L, at, "root_in_body"); luaL_checktype(L, -1, LUA_TTABLE);
    if (lua_objlen(L, -1) != 4) luaL_error(L, "follow root_in_body has four Hamilton XYZW values");
    array_fields(L, -1, 4);
    for (int i = 0; i < 4; ++i) {
        lua_rawgeti(L, -1, i + 1);
        attachment.root_in_body[static_cast<std::size_t>(i)] = static_cast<float>(luaL_checknumber(L, -1));
        lua_pop(L, 1);
    }
    lua_pop(L, 1);
    lua_getfield(L, at, "cleanup");
    if (!lua_isnil(L, -1)) {
        if (lua_type(L, -1) != LUA_TSTRING) luaL_error(L, "follow cleanup is actor_lifetime or owned_body");
        std::size_t length{};
        const auto* text = lua_tolstring(L, -1, &length);
        const std::string_view cleanup{text, length};
        if (cleanup == "owned_body") attachment.cleanup = body_follow_api::CleanupPolicy::owned_body;
        else if (cleanup != "actor_lifetime") luaL_error(L, "follow cleanup is actor_lifetime or owned_body");
    }
    lua_pop(L, 1);
    lua_getfield(L, at, "motion_policy");
    if (!lua_isnil(L, -1)) {
        if (lua_type(L, -1) != LUA_TSTRING) luaL_error(L, "follow motion_policy is native_lifetime or callback_entry");
        std::size_t length{};
        const auto* text = lua_tolstring(L, -1, &length);
        const std::string_view policy{text, length};
        if (policy == "callback_entry") attachment.motion_policy = body_follow_api::MotionPolicy::callback_entry;
        else if (policy != "native_lifetime") luaL_error(L, "follow motion_policy is native_lifetime or callback_entry");
    }
    lua_pop(L, 1);
    // Omitted, nil or "fixed" keep the three-second lease. Each renewable
    // mode is an exact opt-in string, checked against its permissions later.
    lua_getfield(L, at, "lifetime");
    if (!lua_isnil(L, -1)) {
        if (lua_type(L, -1) != LUA_TSTRING) luaL_error(L, "follow lifetime is fixed, renewable or session_renewable");
        std::size_t length{};
        const auto* text = lua_tolstring(L, -1, &length);
        const std::string_view lifetime{text, length};
        if (lifetime == "renewable") attachment.lifetime = body_follow_api::Lifetime::renewable;
        else if (lifetime == "session_renewable") attachment.lifetime = body_follow_api::Lifetime::session_renewable;
        else if (lifetime != "fixed") luaL_error(L, "follow lifetime is fixed, renewable or session_renewable");
    }
    lua_pop(L, 1);
    // Lead changes only the target derived from the runtime's own measured
    // sample. A plugin supplies no velocity and receives no new authority.
    lua_getfield(L, at, "lead");
    if (!lua_isnil(L, -1)) {
        if (lua_type(L, -1) != LUA_TTABLE) luaL_error(L, "follow lead is a table with steps and angular");
        if (lua_getmetatable(L, -1)) luaL_error(L, "follow lead must be a plain table");
        const int lead_at = lua_absindex(L, -1);
        fields(L, lead_at, {"steps", "angular"});
        lua_getfield(L, lead_at, "steps");
        if (lua_type(L, -1) != LUA_TNUMBER) luaL_error(L, "follow lead steps is an integer 0 to 3");
        const double steps = lua_tonumber(L, -1);
        if (!std::isfinite(steps) || steps < 0 || steps > body_follow_api::maximum_lead_steps || std::floor(steps) != steps)
            luaL_error(L, "follow lead steps is an integer 0 to 3");
        attachment.lead.steps = static_cast<std::uint8_t>(steps);
        lua_pop(L, 1);
        lua_getfield(L, lead_at, "angular");
        if (lua_type(L, -1) != LUA_TBOOLEAN) luaL_error(L, "follow lead angular is a boolean");
        attachment.lead.angular = lua_toboolean(L, -1) != 0;
        lua_pop(L, 1);
    }
    lua_pop(L, 1);
    if (attachment.motion_policy == body_follow_api::MotionPolicy::callback_entry &&
        attachment.cleanup != body_follow_api::CleanupPolicy::owned_body)
        luaL_error(L, "follow callback_entry requires explicit cleanup=owned_body");
    if (attachment.lifetime == body_follow_api::Lifetime::renewable &&
        attachment.cleanup != body_follow_api::CleanupPolicy::owned_body)
        luaL_error(L, "follow lifetime=renewable requires explicit cleanup=owned_body");
    if (attachment.lifetime == body_follow_api::Lifetime::session_renewable &&
        attachment.cleanup != body_follow_api::CleanupPolicy::owned_body)
        luaL_error(L, "follow lifetime=session_renewable requires explicit cleanup=owned_body");
    if (!body_follow_api::valid(attachment))
        luaL_error(L, "follow attachment needs a finite COM offset within +/-10m and a unit Hamilton XYZW rotation");
    return attachment;
}
bool follow_receipt(const body_follow_api::Receipt& receipt, body_follow_api::Handle handle) noexcept {
    using namespace body_follow_api;
    if (!handle.sequence || receipt.handle.sequence != handle.sequence || !phase_name(receipt.phase) ||
        std::string_view(skater_action::reason_name(receipt.reason)) == "invalid" ||
        std::string_view(skater_action::reason_name(receipt.park_reason)) == "invalid" ||
        (receipt.pending != Pending::none && receipt.pending != Pending::body_parked) ||
        receipt.in_flight > 255 || receipt.returned_revision > receipt.final_revision ||
        ((!receipt.final_revision) != (!receipt.final_native_epoch)) || receipt.native_retirement_known) return false;
    if (receipt.phase == Phase::reserved &&
        (receipt.final_revision || receipt.park_observed || receipt.pending != Pending::none)) return false;
    if (receipt.phase == Phase::abandoned && (receipt.final_revision || receipt.in_flight || receipt.park_observed ||
        receipt.pending != Pending::none)) return false;
    if (receipt.phase == Phase::completed && (!receipt.park_observed || receipt.in_flight ||
        receipt.pending != Pending::none || receipt.returned_revision != receipt.final_revision)) return false;
    return true;
}
void push_follow_receipt(lua_State* L, const body_follow_api::Receipt& receipt) {
    lua_createtable(L, 0, 15);
    lua_pushstring(L, body_follow_api::phase_name(receipt.phase)); lua_setfield(L, -2, "phase");
    lua_pushstring(L, skater_action::reason_name(receipt.reason)); lua_setfield(L, -2, "reason");
    lua_pushstring(L, skater_action::reason_name(receipt.park_reason)); lua_setfield(L, -2, "park_reason");
    text_number(L, receipt.handle.sequence); lua_setfield(L, -2, "sequence");
    text_number(L, receipt.final_revision); lua_setfield(L, -2, "final_revision");
    text_number(L, receipt.final_native_epoch); lua_setfield(L, -2, "final_native_epoch");
    text_number(L, receipt.returned_revision); lua_setfield(L, -2, "returned_revision");
    lua_createtable(L, receipt.pending == body_follow_api::Pending::body_parked ? 1 : 0, 0);
    if (receipt.pending == body_follow_api::Pending::body_parked) { lua_pushstring(L, "body_parked"); lua_rawseti(L, -2, 1); }
    lua_setfield(L, -2, "pending");
    lua_pushnumber(L, receipt.in_flight); lua_setfield(L, -2, "in_flight");
    lua_pushboolean(L, receipt.claim_known); lua_setfield(L, -2, "claim_known");
    lua_pushboolean(L, receipt.orphaned); lua_setfield(L, -2, "orphaned");
    lua_pushboolean(L, receipt.park_observed); lua_setfield(L, -2, "park_observed");
    lua_pushboolean(L, receipt.native_retirement_known); lua_setfield(L, -2, "native_retirement_known");
    lua_pushboolean(L, body_follow_api::terminal(receipt.phase)); lua_setfield(L, -2, "terminal");
}
// Copied lease facts must agree with the SDK's fixed bounds and with each
// other; anything else is refused rather than passed on as a lease.
bool follow_lease(const body_follow_api::LeaseReceipt& lease, const FollowValue& value) noexcept {
    const auto handle = value.handle;
    const bool session = value.lifetime == body_follow_api::Lifetime::session_renewable;
    namespace l = body_follow_lease;
    if (!handle.sequence || lease.handle.sequence != handle.sequence || !l::revocation_name(lease.revocation) ||
        lease.base_ms != l::base_ms || lease.renewal_ms != l::renewal_ms ||
        lease.session_renewable != session || (lease.renewals == 0) != (lease.last_serial == 0)) return false;
    if (session) {
        if (!lease.renewable || lease.lifetime_ms || lease.lifetime_remaining_ms || lease.remaining_ms > l::base_ms) return false;
    } else if (lease.lifetime_ms != (lease.renewable ? l::maximum_lifetime_ms : l::base_ms) ||
        lease.remaining_ms > lease.lifetime_remaining_ms || lease.lifetime_remaining_ms > lease.lifetime_ms) return false;
    if (!lease.renewable && (lease.renewals || lease.remaining_ms != lease.lifetime_remaining_ms)) return false;
    if (lease.active && (lease.revocation != l::Revocation::none || !lease.remaining_ms)) return false;
    if (lease.revocation != l::Revocation::none && (lease.remaining_ms || lease.lifetime_remaining_ms)) return false;
    return true;
}
void push_follow_lease(lua_State* L, const body_follow_api::LeaseReceipt& lease) {
    lua_createtable(L, 0, 13);
    text_number(L, lease.handle.sequence); lua_setfield(L, -2, "sequence");
    lua_pushboolean(L, lease.renewable); lua_setfield(L, -2, "renewable");
    lua_pushboolean(L, lease.session_renewable); lua_setfield(L, -2, "session_renewable");
    lua_pushboolean(L, lease.active); lua_setfield(L, -2, "active");
    text_number(L, lease.renewals); lua_setfield(L, -2, "renewals");
    text_number(L, lease.last_serial); lua_setfield(L, -2, "last_serial");
    // Bounded by the checks above (at most 120000), so exact as Luau numbers.
    lua_pushnumber(L, static_cast<double>(lease.remaining_ms)); lua_setfield(L, -2, "remaining_ms");
    lua_pushnumber(L, static_cast<double>(lease.lifetime_remaining_ms)); lua_setfield(L, -2, "lifetime_remaining_ms");
    lua_pushnumber(L, static_cast<double>(lease.base_ms)); lua_setfield(L, -2, "base_ms");
    lua_pushnumber(L, static_cast<double>(lease.renewal_ms)); lua_setfield(L, -2, "renewal_ms");
    lua_pushnumber(L, static_cast<double>(lease.lifetime_ms)); lua_setfield(L, -2, "lifetime_ms");
    lua_pushstring(L, body_follow_lease::revocation_name(lease.revocation)); lua_setfield(L, -2, "revocation");
    text_number(L, lease.dispatch_busy); lua_setfield(L, -2, "dispatch_busy");
}
int follow_result(lua_State* L, bool ok, const char* why) {
    lua_pushboolean(L, ok);
    if (ok) return 1;
    lua_pushstring(L, why); return 2;
}
}

struct PhysicsApi {
    static Plugin& plugin(lua_State* L) {
        auto& p = plugin_of(L);
        need(L, p, "world.physics", "reskate.world.physics");
        if (p.services_.authority()) luaL_error(L, "native bodies are client phase only");
        return p;
    }
    static int prepare(lua_State* L) {
        auto& p = plugin(L);
        if (lua_gettop(L) != 0) luaL_error(L, "prepare takes no arguments");
        if (p.body_prepares_ >= 1) return result(L, "asked to prepare native bodies more than once in one tick");
        ++p.body_prepares_;
        return result(L, p.has("world.physics.multiplayer") ? p.services_.game().body_prepare(true) :
            p.services_.game().body_prepare());
    }
    static Plugin& follow_plugin(lua_State* L) {
        auto& p = plugin(L);
        need(L, p, "world.physics.follow", "reskate.world.physics follow");
        return p;
    }
    static int reserve_follow(lua_State* L) {
        auto& p = follow_plugin(L);
        if (lua_gettop(L) != 2) luaL_error(L, "reserve_follow takes one owned body and one attachment");
        const auto b = body(L, p, 1); const auto attachment = follow_attachment(L, 2);
        // Minutes of root control are more than three seconds of it, so a
        // renewable lease has its own permission. It is checked after the
        // attachment and before the quota: a denied call spends no reserve.
        if (body_follow_api::renewable_lifetime(attachment.lifetime))
            need(L, p, "world.physics.follow.renew", "reskate.world.physics renewable follow");
        if (attachment.lifetime == body_follow_api::Lifetime::session_renewable)
            need(L, p, "world.physics.follow.session", "reskate.world.physics session follow");
        if (p.follow_reserves_ >= body_follow_api::reserve_limit) return failed(L, "asked to reserve follow more than once in one tick");
        ++p.follow_reserves_;
        // Allocate before native admission. There is deliberately no __gc:
        // dropping userdata cannot release or acknowledge a native claim.
        auto* value = new (lua_newuserdata(L, sizeof(FollowValue))) FollowValue{p.instance(), {}, b.handle, attachment.lifetime};
        luaL_getmetatable(L, follow_type); lua_setmetatable(L, -2);
        body_follow_api::Reason reason{body_follow_api::Reason::unavailable};
        const bool accepted = p.services_.game().body_follow_reserve(p.instance(), b.handle, attachment, value->handle, reason);
        const auto reason_name = skater_action::reason_name(reason);
        const bool valid_reason = std::string_view(reason_name) != "invalid";
        const char* why = !valid_reason ? "follow reserve returned an invalid reason" :
            reason == body_follow_api::Reason::none ? "follow reserve was refused" : reason_name;
        if (!value->handle.sequence) {
            lua_pop(L, 1);
            return failed(L, accepted ? "follow reserve did not return owned authority" : why);
        }
        // A nonzero refused reservation still owns cleanup duty. Returning nil
        // here would hide it. The second result must be checked before publish.
        if (accepted && valid_reason && reason == body_follow_api::Reason::none) lua_pushnil(L);
        else lua_pushstring(L, why);
        return 2;
    }
    static int publish_follow(lua_State* L) {
        auto& p = follow_plugin(L); const auto value = follow(L, p);
        if (p.follow_publishes_ >= body_follow_api::publish_limit) return follow_result(L, false, "asked to publish follow more than once in one tick");
        ++p.follow_publishes_;
        body_follow_api::Reason reason{body_follow_api::Reason::unavailable};
        const bool ok = p.services_.game().body_follow_publish(p.instance(), value.handle, reason);
        return follow_result(L, ok, skater_action::reason_name(reason));
    }
    static int read_follow(lua_State* L) {
        auto& p = follow_plugin(L); const auto value = follow(L, p);
        if (p.follow_reads_ >= body_follow_api::read_limit) return failed(L, "asked to read follow more than 8 times in one tick");
        ++p.follow_reads_;
        body_follow_api::Receipt receipt;
        switch (p.services_.game().body_follow_read_status(p.instance(), value.handle, receipt)) {
        case body_follow_api::ReadStatus::ok: break;
        // A missed Try on the Service lock, apart from a foreign or reset receipt.
        case body_follow_api::ReadStatus::busy: return failed(L, "follow receipt busy");
        default: return failed(L, "follow receipt unavailable");
        }
        if (!follow_receipt(receipt, value.handle)) return failed(L, "follow receipt returned invalid observations");
        push_follow_receipt(L, receipt); return 1;
    }
    static Plugin& renew_plugin(lua_State* L) {
        auto& p = follow_plugin(L);
        need(L, p, "world.physics.follow.renew", "reskate.world.physics follow renewal");
        return p;
    }
    static int renew_follow(lua_State* L) {
        auto& p = renew_plugin(L);
        if (lua_gettop(L) != 2) luaL_error(L, "renew_follow takes one opaque follow handle and one measured body epoch");
        const auto value = follow_at(L, p, 1);
        if (value.lifetime == body_follow_api::Lifetime::session_renewable)
            need(L, p, "world.physics.follow.session", "reskate.world.physics session follow");
        // The epoch must be this VM's for the followed body. Whether it is still
        // that body's latest issued sample is the runtime's check, not the binding's.
        const auto& epoch = *static_cast<const EpochValue*>(luaL_checkudata(L, 2, epoch_type));
        if (epoch.owner != p.instance() || epoch.handle != value.body)
            luaL_error(L, "body epoch belongs to another body or plugin instance");
        if (p.follow_renewals_ >= body_follow_api::renew_limit)
            return follow_result(L, false, "asked to renew follow more than once in one tick");
        ++p.follow_renewals_;
        std::uint64_t remaining{};
        auto refusal = body_follow_lease::Refusal::busy;
        const bool ok = p.services_.game().body_follow_renew(p.instance(), value.handle, value.body, epoch.sample.epoch,
            remaining, refusal);
        if (ok) {
            const auto maximum = value.lifetime == body_follow_api::Lifetime::session_renewable ?
                body_follow_lease::base_ms : body_follow_lease::maximum_lifetime_ms;
            if (refusal != body_follow_lease::Refusal::none || !remaining || remaining > maximum)
                return follow_result(L, false, "follow renewal returned invalid observations");
            lua_pushboolean(L, true); lua_pushnumber(L, static_cast<double>(remaining)); return 2;
        }
        const char* why = body_follow_lease::refusal_name(refusal);
        if (!why || refusal == body_follow_lease::Refusal::none) return follow_result(L, false, "follow renewal returned invalid observations");
        return follow_result(L, false, why);
    }
    static int read_follow_lease(lua_State* L) {
        auto& p = renew_plugin(L); const auto value = follow(L, p);
        if (value.lifetime == body_follow_api::Lifetime::session_renewable)
            need(L, p, "world.physics.follow.session", "reskate.world.physics session follow");
        if (p.follow_lease_reads_ >= body_follow_api::lease_read_limit)
            return failed(L, "asked to read follow lease more than 8 times in one tick");
        ++p.follow_lease_reads_;
        body_follow_api::LeaseReceipt lease;
        switch (p.services_.game().body_follow_read_lease(p.instance(), value.handle, lease)) {
        case body_follow_api::ReadStatus::ok: break;
        case body_follow_api::ReadStatus::busy: return failed(L, "follow lease busy");
        default: return failed(L, "follow lease unavailable");
        }
        if (!follow_lease(lease, value)) return failed(L, "follow lease returned invalid observations");
        push_follow_lease(L, lease); return 1;
    }
    static int stop_follow(lua_State* L) {
        auto& p = follow_plugin(L); const auto value = follow(L, p);
        if (p.follow_stops_ >= body_follow_api::stop_limit) return follow_result(L, false, "asked to stop follow more than once in one tick");
        ++p.follow_stops_;
        return follow_result(L, p.services_.game().body_follow_stop(p.instance(), value.handle), "follow cannot stop now");
    }
    static int acknowledge_follow(lua_State* L) {
        auto& p = follow_plugin(L); const auto value = follow(L, p);
        if (p.follow_acknowledgements_ >= body_follow_api::acknowledge_limit)
            return follow_result(L, false, "asked to acknowledge follow more than once in one tick");
        ++p.follow_acknowledgements_;
        return follow_result(L, p.services_.game().body_follow_acknowledge(p.instance(), value.handle),
            "follow cleanup is incomplete or receipt unavailable");
    }
    static int create(lua_State* L) {
        auto& p = plugin(L);
        fields(L, 1, {"capsules", "mass", "inertia", "position", "rotation", "collision_preset"});
        Definition d;
        lua_getfield(L, 1, "collision_preset");
        if (!lua_isnil(L, -1)) {
            // Only an actual string naming a fixed preset, as probe_batch's query_preset: numbers
            // are not coerced and no raw native mask can be expressed. No field is "world".
            std::size_t size{};
            const char* text = lua_type(L, -1) == LUA_TSTRING ? lua_tolstring(L, -1, &size) : nullptr;
            bool known{};
            for (const auto preset : collision_presets)
                if (text && std::string_view(text, size) == name(preset)) { d.collision = preset; known = true; }
            if (!known) luaL_error(L, "collision_preset is \"world\" or \"camera\"");
            // camera makes the body solid against more than the static world, traffic among it, so
            // it is its own consent, checked before any reuse counter or native work.
            if (d.collision == CollisionPreset::camera)
                need(L, p, "world.physics.collide", "reskate.world.physics.create collision_preset \"camera\"");
        }
        lua_pop(L, 1);
        d.mass = number_field(L, 1, "mass");
        d.inertia = vec_field(L, 1, "inertia");
        d.position = vec_field(L, 1, "position");
        lua_getfield(L, 1, "rotation");
        luaL_checktype(L, -1, LUA_TTABLE);
        if (lua_objlen(L, -1) != 4) luaL_error(L, "a body rotation has four XYZW values");
        for (int i = 0; i < 4; ++i) { lua_rawgeti(L, -1, i + 1); d.rotation[static_cast<std::size_t>(i)] = static_cast<float>(luaL_checknumber(L, -1)); lua_pop(L, 1); }
        lua_pop(L, 1);
        lua_getfield(L, 1, "capsules");
        luaL_checktype(L, -1, LUA_TTABLE);
        d.count = lua_objlen(L, -1);
        if (!d.count || d.count > maximum_capsules) luaL_error(L, "a body has 1 to 8 capsules");
        for (std::size_t i = 0; i < d.count; ++i) {
            lua_rawgeti(L, -1, static_cast<int>(i + 1));
            fields(L, -1, {"a", "b", "radius"});
            const auto at = lua_absindex(L, -1);
            d.capsules[i] = {vec_field(L, at, "a"), vec_field(L, at, "b"), number_field(L, at, "radius")};
            lua_pop(L, 1);
        }
        lua_pop(L, 1);
        if (!valid(d)) luaL_error(L, "invalid native body: mass 1..1000, inertia .01..10000, unit XYZW rotation, capsule endpoints +/-10m and radius .01..2m");
        // Without options this is exactly the original call, with its single return value.
        const bool options = !lua_isnoneornil(L, 2);
        bool reuse{};
        if (options) {
            fields(L, 2, {"reuse"});
            lua_getfield(L, 2, "reuse");
            if (!lua_isnil(L, -1)) { luaL_checktype(L, -1, LUA_TBOOLEAN); reuse = lua_toboolean(L, -1) != 0; }
            lua_pop(L, 1);
        }
        // The owner is always this VM instance, so only bodies it parked itself can come back.
        // The plugin names no slot, generation or native identity.
        if (reuse) {
            need(L, p, "world.physics.reuse", "reskate.world.physics.create reuse");
            if (p.body_reuses_ >= 1) return failed(L, "asked to reuse a native body more than once in one tick");
            ++p.body_reuses_;
        }
        Handle h;
        CreateReport report;
        // Consent comes only from this VM's approved manifest. Keep legacy routing
        // without it, including the original no-options create backend and arity.
        const auto why = p.has("world.physics.multiplayer") ?
            p.services_.game().body_create_reusing(p.instance(), d, h, reuse, report, true) :
            options ? p.services_.game().body_create_reusing(p.instance(), d, h, reuse, report) :
                p.services_.game().body_create(p.instance(), d, h);
        if (!why.empty()) return failed(L, why);
        if (!h.generation || h.slot >= retained_capacity) return failed(L, "native body did not return an owned generation");
        opaque(L, BodyValue{p.instance(), h}, handle_type);
        if (!options) return 1;
        // body, nil, origin[, miss], as submit returns true, nil, sequence. Nothing was reused
        // unless it was asked for, and a miss is only said for a reuse that allocated instead.
        const bool reused = reuse && report.origin == Origin::reused;
        lua_pushnil(L);
        lua_pushstring(L, name(reused ? Origin::reused : Origin::allocated));
        if (!reuse || reused || report.miss == ReuseMiss::none) return 3;
        lua_pushstring(L, name(report.miss));
        return 4;
    }
    static int read(lua_State* L) {
        auto& p = plugin(L);
        const auto b = body(L, p, 1);
        Sample sample;
        const auto why = p.services_.game().body_read(p.instance(), b.handle, sample);
        if (!why.empty()) return failed(L, why);
        push_sample(L, b, sample);
        return 1;
    }
    // What a client of the command inbox may rely on, read before it relies on it. A runtime
    // whose inbox holds one pending command has no limits function at all, so its absence is the
    // answer there. pending_commands: submit takes the command for a sample's epoch and, while
    // that one is still queued, the next sample's behind it. collision_presets: the names create's
    // collision_preset takes, in order; a runtime whose limits has no such list has only today's
    // world bodies. The tables read and receipt return are unchanged, for callers that allow-list
    // their fields.
    static int limits(lua_State* L) {
        (void)plugin(L);
        if (lua_gettop(L) != 0) luaL_error(L, "limits takes no arguments");
        lua_createtable(L, 0, 2);
        lua_pushinteger(L, static_cast<int>(pending_capacity));
        lua_setfield(L, -2, "pending_commands");
        lua_createtable(L, static_cast<int>(collision_presets.size()), 0);
        for (std::size_t i = 0; i < collision_presets.size(); ++i) {
            lua_pushstring(L, name(collision_presets[i]));
            lua_rawseti(L, -2, static_cast<int>(i + 1));
        }
        lua_setfield(L, -2, "collision_presets");
        return 1;
    }
    static int submit(lua_State* L) {
        auto& p = plugin(L);
        const auto b = body(L, p, 1);
        const auto& epoch = *static_cast<const EpochValue*>(luaL_checkudata(L, 2, epoch_type));
        if (epoch.owner != p.instance() || epoch.handle != b.handle) luaL_error(L, "body epoch belongs to another body or plugin instance");
        fields(L, 3, {"force", "torque", "impulse", "impulse_id"});
        Command command;
        command.epoch = epoch.sample.epoch;
        command.force = vec_field(L, 3, "force", true);
        command.torque = vec_field(L, 3, "torque", true);
        command.impulse = vec_field(L, 3, "impulse", true);
        lua_getfield(L, 3, "impulse_id");
        if (!lua_isnil(L, -1)) {
            const double id = luaL_checknumber(L, -1);
            if (!std::isfinite(id) || id < 1 || id > 4294967295.0 || std::floor(id) != id) luaL_error(L, "impulse_id is a positive uint32 event number");
            command.impulse_id = static_cast<std::uint32_t>(id);
        }
        lua_pop(L, 1);
        if (!valid(command)) luaL_error(L, "native body command exceeds its force, torque or one-shot impulse bound");
        std::uint64_t assigned{};
        const auto why = p.services_.game().body_submit(p.instance(), b.handle, command, assigned);
        if (!why.empty()) return result(L, why);
        if (!assigned) return result(L, "native body did not return a command sequence");
        lua_pushboolean(L, true);
        lua_pushnil(L);
        text_number(L, assigned);
        return 3;
    }
    static int probe_batch(lua_State* L) {
        auto& p = plugin(L);
        need(L, p, "world.raycast", "reskate.world.physics.probe_batch");
        if (lua_gettop(L) < 3 || lua_gettop(L) > 4) luaL_error(L, "probe_batch takes body, measured epoch, rays and optional query options");
        const auto b = body(L, p, 1);
        const auto& epoch = *static_cast<const EpochValue*>(luaL_checkudata(L, 2, epoch_type));
        if (epoch.owner != p.instance() || epoch.handle != b.handle) luaL_error(L, "body epoch belongs to another body or plugin instance");
        body_query::Request request;
        request.observation = epoch.sample;
        luaL_checktype(L, 3, LUA_TTABLE);
        request.count = lua_objlen(L, 3);
        if (!request.count || request.count > body_query::maximum_rays) luaL_error(L, "a ray batch has 1 to 32 rays");
        array_fields(L, 3, request.count);
        for (std::size_t i = 0; i < request.count; ++i) {
            lua_rawgeti(L, 3, static_cast<int>(i + 1));
            fields(L, -1, {"from", "to"});
            const auto at = lua_absindex(L, -1);
            request.rays[i] = {vec_field(L, at, "from"), vec_field(L, at, "to")};
            lua_pop(L, 1);
        }
        bool preset_requested{}, named_requested{};
        if (!lua_isnoneornil(L, 4)) {
            fields(L, 4, {"exclude_bodies", "exclude_local_actor", "require_contact", "query_preset", "include_shape_categories",
                "require_named_actor_categories_absent", "include_hit_owner"});
            lua_getfield(L, 4, "query_preset");
            if (!lua_isnil(L, -1)) {
                // Only an actual string naming a fixed preset; numbers are not coerced
                // and no raw native filter can be expressed.
                std::size_t size{};
                const char* text = lua_type(L, -1) == LUA_TSTRING ? lua_tolstring(L, -1, &size) : nullptr;
                bool known{};
                for (const auto preset : {body_query::QueryPreset::camera, body_query::QueryPreset::terrain, body_query::QueryPreset::all})
                    if (text && std::string_view(text, size) == body_query::name(preset)) { request.preset = preset; known = true; }
                if (!known) luaL_error(L, "query_preset is \"camera\", \"terrain\" or \"all\"");
                preset_requested = true;
                // "all" tests every shape with a category, actors' shapes included, so
                // it is an observation: checked before any ray counter or backend work.
                if (request.preset == body_query::QueryPreset::all)
                    need(L, p, "world.physics.observe", "reskate.world.physics.probe_batch query_preset \"all\"");
            }
            lua_pop(L, 1);
            lua_getfield(L, 4, "require_contact");
            if (!lua_isnil(L, -1)) { luaL_checktype(L, -1, LUA_TBOOLEAN); request.require_contact = lua_toboolean(L, -1) != 0; }
            lua_pop(L, 1);
            lua_getfield(L, 4, "exclude_local_actor");
            if (!lua_isnil(L, -1)) { luaL_checktype(L, -1, LUA_TBOOLEAN); request.exclude_local_actor = lua_toboolean(L, -1) != 0; }
            lua_pop(L, 1);
            lua_getfield(L, 4, "exclude_bodies");
            if (!lua_isnil(L, -1)) {
                luaL_checktype(L, -1, LUA_TTABLE);
                request.exclusions = lua_objlen(L, -1);
                if (request.exclusions > body_query::maximum_exclusions) luaL_error(L, "a ray batch excludes at most 8 additional owned bodies");
                array_fields(L, -1, request.exclusions);
                for (std::size_t i = 0; i < request.exclusions; ++i) {
                    lua_rawgeti(L, -1, static_cast<int>(i + 1));
                    request.excluded[i] = body(L, p, -1).handle;
                    lua_pop(L, 1);
                }
            }
            lua_pop(L, 1);
            lua_getfield(L, 4, "include_shape_categories");
            // Passive hit metadata: only an actual boolean, and true also needs the
            // observation permission before any ray counter or backend work.
            if (!lua_isnil(L, -1)) { luaL_checktype(L, -1, LUA_TBOOLEAN); request.include_shape_categories = lua_toboolean(L, -1) != 0; }
            lua_pop(L, 1);
            lua_getfield(L, 4, "require_named_actor_categories_absent");
            // A refusal-only check: it adds one batch fact and shows no category, so
            // world.physics and world.raycast are enough.
            if (!lua_isnil(L, -1)) {
                luaL_checktype(L, -1, LUA_TBOOLEAN);
                request.require_named_actor_categories_absent = lua_toboolean(L, -1) != 0;
                named_requested = true;
            }
            lua_pop(L, 1);
            lua_getfield(L, 4, "include_hit_owner");
            if (!lua_isnil(L, -1)) { luaL_checktype(L, -1, LUA_TBOOLEAN); request.include_hit_owner = lua_toboolean(L, -1) != 0; }
            lua_pop(L, 1);
            if (request.include_shape_categories) need(L, p, "world.physics.observe", "reskate.world.physics.probe_batch include_shape_categories");
            if (request.include_hit_owner) need(L, p, "world.physics.observe", "reskate.world.physics.probe_batch include_hit_owner");
        }
        const float distance_limit = p.limits_.raycast_metres < 1000 ? p.limits_.raycast_metres : 1000;
        if (!body_query::valid(request, distance_limit)) luaL_error(L, "invalid ray batch: finite nonzero rays within the configured distance");
        if (static_cast<std::int64_t>(p.raycasts_) + static_cast<std::int64_t>(request.count) > p.limits_.raycasts_per_tick)
            luaL_error(L, "more than %d raycasts in one tick", p.limits_.raycasts_per_tick);
        p.raycasts_ += static_cast<int>(request.count);
        const auto allowed = p.native_casts_.remaining();
        body_query::Result out;
        if (!allowed) { out.failure = body_query::Failure::budget; out.budget_exhausted = true; }
        else out = p.services_.game().body_probe_batch(p.instance(), b.handle, request, allowed);
        const bool accounted = out.accounting_valid && p.native_casts_.consume(out.native_casts, allowed);
        if (!accounted) {
            p.native_casts_.poison();
            out.available = false;
            if (out.accounting_valid || out.failure != body_query::Failure::query_backend_exception)
                out.failure = body_query::Failure::backend;
        }
        if (out.available) {
            bool valid = out.count == request.count && out.failure == body_query::Failure::none &&
                out.native_casts >= request.count && out.native_casts <= request.count * body_query::casts_per_ray &&
                // A fact is the backend's, and only for what was asked. The category
                // claim is not identity exclusion, so no result may hold both.
                (!out.local_actor_excluded || request.exclude_local_actor) &&
                (!out.named_actor_categories_absent || request.require_named_actor_categories_absent) &&
                !(out.local_actor_excluded && out.named_actor_categories_absent);
            for (std::size_t i = 0; i < request.count && valid; ++i) valid = body_query::consistent(request.rays[i], out.rays[i]) &&
                (!request.require_contact || out.rays[i].status != body_query::Status::hit ||
                    (out.rays[i].normal_available && out.rays[i].surface_velocity_available));
            if (!valid) { out.available = false; out.failure = body_query::Failure::backend; }
        }
        lua_createtable(L, 0, 5);
        lua_pushstring(L, out.available ? "available" : "unavailable");
        lua_setfield(L, -2, "status");
        if (!out.available) { lua_pushstring(L, body_query::name(out.failure == body_query::Failure::none ? body_query::Failure::unavailable : out.failure)); lua_setfield(L, -2, "reason"); }
        if (accounted) { lua_pushinteger(L, static_cast<int>(out.native_casts)); lua_setfield(L, -2, "native_casts"); }
        lua_pushboolean(L, out.budget_exhausted);
        lua_setfield(L, -2, "budget_exhausted");
        lua_pushvalue(L, 2);
        lua_setfield(L, -2, "epoch");
        // What the backend established, never the request's flag.
        lua_pushboolean(L, out.available && out.local_actor_excluded);
        lua_setfield(L, -2, "local_actor_excluded");
        lua_pushboolean(L, out.available);
        lua_setfield(L, -2, "owned_bodies_excluded");
        // Only a call that named a preset gets this field, so callers that allow-list
        // the earlier result fields see an unchanged table. It repeats the request:
        // native_casts and status say what ran, and nothing here says what was hit.
        if (preset_requested) { lua_pushstring(L, body_query::name(request.preset)); lua_setfield(L, -2, "requested_query_preset"); }
        // Likewise only for a call that named the option, and from the backend's result.
        if (named_requested) {
            lua_pushboolean(L, out.available && out.named_actor_categories_absent);
            lua_setfield(L, -2, "named_actor_categories_absent");
        }
        lua_createtable(L, static_cast<int>(request.count), 0);
        for (std::size_t i = 0; i < request.count; ++i) {
            const auto& hit = out.rays[i];
            const bool present = out.available && hit.status == body_query::Status::hit;
            lua_createtable(L, 0, 5);
            lua_pushstring(L, !out.available ? "unavailable" : present ? "hit" : "clear");
            lua_setfield(L, -2, "status");
            if (present) {
                push_position(L, hit.position);
                lua_setfield(L, -2, "position");
                lua_pushnumber(L, hit.fraction);
                lua_setfield(L, -2, "fraction");
                lua_pushstring(L, hit.surface_velocity_available ? "measured" : "unknown");
                lua_setfield(L, -2, "motion");
                lua_pushboolean(L, hit.normal_available);
                lua_setfield(L, -2, "normal_available");
                lua_pushboolean(L, hit.surface_velocity_available);
                lua_setfield(L, -2, "surface_velocity_available");
                if (hit.normal_available) { push_position(L, hit.normal); lua_setfield(L, -2, "normal"); }
                if (hit.surface_velocity_available) { push_position(L, hit.surface_velocity); lua_setfield(L, -2, "surface_velocity"); }
                // Only a request that opted in sees it; absent means unavailable, never zero.
                if (request.include_shape_categories && hit.in_categories_available) { lua_pushnumber(L, hit.in_categories); lua_setfield(L, -2, "in_categories"); }
                // Absent when the slot could not be read. An assigned slot becomes an
                // equality token; the slot itself never reaches Lua.
                if (request.include_hit_owner && hit.owner_available) {
                    lua_pushboolean(L, hit.owner_assigned);
                    lua_setfield(L, -2, "owner_assigned");
                    if (hit.owner_assigned) {
                        opaque(L, HitOwnerValue{p.instance(), request.observation.epoch.world, request.observation.epoch.serial, hit.owner}, hit_owner_type);
                        lua_setfield(L, -2, "owner");
                    }
                }
            }
            lua_rawseti(L, -2, static_cast<int>(i + 1));
        }
        lua_setfield(L, -2, "rays");
        return 1;
    }
    static int receipt(lua_State* L) {
        auto& p = plugin(L); const auto b = body(L, p, 1); Receipt receipt;
        const auto selected = lua_isnoneornil(L, 2) ? std::uint64_t{} : sequence(L, 2);
        const auto why = p.services_.game().body_receipt(p.instance(), b.handle, selected, receipt);
        if (!why.empty()) return failed(L, why);
        const char* cleanup = name(receipt.cleanup_disposition);
        if (!cleanup || (receipt.cleanup_disposition == CleanupDisposition::parked_without_successor &&
            (receipt.outcome != Outcome::applied || receipt.successor_available || !receipt.retained ||
                receipt.quarantined || !receipt.force_attempted || !receipt.torque_attempted)))
            return failed(L, "body receipt cleanup disposition is invalid");
        lua_createtable(L, 0, 10);
        lua_pushstring(L, cleanup); lua_setfield(L, -2, "cleanup_disposition");
        lua_pushstring(L, name(receipt.outcome)); lua_setfield(L, -2, "outcome");
        text_number(L, receipt.sequence); lua_setfield(L, -2, "sequence");
        text_number(L, receipt.requested.serial); lua_setfield(L, -2, "requested_serial");
        text_number(L, receipt.produced.serial); lua_setfield(L, -2, "produced_serial");
        lua_pushboolean(L, receipt.force_attempted); lua_setfield(L, -2, "force_attempted");
        lua_pushboolean(L, receipt.torque_attempted); lua_setfield(L, -2, "torque_attempted");
        lua_pushboolean(L, receipt.retained); lua_setfield(L, -2, "retained");
        lua_pushboolean(L, receipt.quarantined); lua_setfield(L, -2, "quarantined");
        if (receipt.successor_available) { push_sample(L, b, receipt.successor); lua_setfield(L, -2, "successor"); }
        return 1;
    }
    static int acknowledge(lua_State* L) {
        auto& p = plugin(L);
        const auto b = body(L, p, 1);
        return result(L, p.services_.game().body_acknowledge(p.instance(), b.handle, sequence(L, 2)));
    }
    static int release(lua_State* L) {
        auto& p = plugin(L);
        const auto b = body(L, p, 1);
        return result(L, p.services_.game().body_release(p.instance(), b.handle));
    }
};
void install_physics_api(Plugin&, lua_State* L) {
    metatable(L, handle_type);
    metatable(L, epoch_type);
    metatable(L, follow_type);
    luaL_newmetatable(L, hit_owner_type);
    lua_pushstring(L, "locked");
    lua_setfield(L, -2, "__metatable");
    lua_pushcfunction(L, hit_owner_equal, "hit owner equality");
    lua_setfield(L, -2, "__eq");
    lua_setreadonly(L, -1, true);
    lua_pop(L, 1);
    // reskate.world is read-only by now; add_functions opens it for the new field and closes it.
    lua_getfield(L, -1, "world");
    add_functions(L, "physics", {{"prepare", PhysicsApi::prepare}, {"create", PhysicsApi::create}, {"read", PhysicsApi::read}, {"submit", PhysicsApi::submit},
        {"receipt", PhysicsApi::receipt}, {"acknowledge", PhysicsApi::acknowledge}, {"release", PhysicsApi::release}, {"probe_batch", PhysicsApi::probe_batch},
        {"reserve_follow", PhysicsApi::reserve_follow}, {"publish_follow", PhysicsApi::publish_follow},
        {"read_follow", PhysicsApi::read_follow}, {"stop_follow", PhysicsApi::stop_follow}, {"acknowledge_follow", PhysicsApi::acknowledge_follow},
        {"renew_follow", PhysicsApi::renew_follow}, {"read_follow_lease", PhysicsApi::read_follow_lease},
        {"limits", PhysicsApi::limits}});
    lua_pop(L, 1);
}
} // namespace dingosdk::plugins
