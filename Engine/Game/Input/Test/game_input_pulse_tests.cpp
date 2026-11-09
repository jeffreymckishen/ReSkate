#include "Extension/Skater/native_input_pulse.h"
#include "Extension/Skater/native_input_pulse_environment.h"
#include "Extension/Skater/actor_control.h"
#include "Extension/Skater/native_input_pulse_transport.h"
#include "Extension/Input/native_input_capture.h"
#include "Extension/Input/input_source_environment.h"
#include "Extension/Input/input_publication.h"
#include "Extension/Input/pad_output_publication.h"
#include <array>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string_view>

namespace service = dingosdk::native_input_pulse;
namespace model = dingosdk::game_input_pulse;
namespace pulse_policy = dingosdk::input_pulse;
namespace actor = dingosdk::actor_control_native;
namespace control = dingosdk::actor_control;
namespace clock_policy = dingosdk::actor_clock;
namespace source = dingosdk::native_input_source;
namespace lease = dingosdk::input_lease;
namespace capture = dingosdk::input_lease_capture;

// The actual Windows service is linked below against these private providers.
// Constructed actor/source facts do not qualify any real game's native guards.
namespace fixture {
unsigned checks{};
void check(bool value, const char* why) {
    ++checks;
    if (!value) { std::cerr << "game input pulse: " << why << '\n'; std::exit(1); }
}
struct Environment {
    std::uint64_t wall{100}, last_step{}, clock_sequence{}, owner{};
    bool focus{true}, gameplay{true}, menu{true}, interference{true};
    bool native_menu_known{true}, native_menu_open{}, refresh_menu{true};
    unsigned pulse_writes{};
    enum class Write { full, refused, partial } write{Write::full};
    bool acquire_ok{true}, inspect_ok{true}, enter_ok{true}, enable_ok{true}, retire_ok{true}, clock_enabled{};
    actor::Reason acquire_reason{actor::Reason::unavailable};
    actor::Observation inspect_failure{dingosdk::actor_observation::Phase::capture, actor::Reason::unavailable};
    actor::Observation enter_failure{dingosdk::actor_observation::Phase::enter_owner_lock, actor::Reason::unavailable};
    bool forged_enter_observation{};
    DWORD thread_override{};
    unsigned acquire_calls{}, enable_calls{}, inspect_calls{}, retire_calls{}, disable_calls{}, clock_reads{};
    unsigned reads_before_jump{};
    std::uint64_t jump_to{};
    actor::Actor current;
    control::Arbiter arbiter;
    clock_policy::Ledger<actor::Actor> clock;
    clock_policy::Key<actor::Actor> clock_key;
} env;

bool owns(std::uint64_t owner, std::uint64_t sequence, const actor::Actor& value) noexcept {
    return owner == env.owner && sequence == env.clock_sequence && value == env.current &&
        env.arbiter.owns(owner, value.ticket, control::Domain::equipment);
}
void time(std::uint64_t ms) {
    env.wall = ms;
    if (!env.clock_enabled) return;
    clock_policy::Feed<actor::Actor> feed;
    const double dt = env.last_step && ms > env.last_step && ms - env.last_step <= 100 ?
        static_cast<double>(ms - env.last_step) / 1000 : 1.0 / 60;
    check(env.clock.begin(env.clock_key, feed) && env.clock.publish(feed, dt, ms), "fixture publishes a real qualified-clock ledger sample");
    env.last_step = ms;
}
struct Buffer {
    XINPUT_STATE value{};
    std::array<std::uint64_t, 4> tail{0x1122334455667788ULL, 2, 3, 4};
};
struct Frame {
    DWORD original{ERROR_SUCCESS}, returned{ERROR_SUCCESS}, raw_packet{7}, prior_packet{7};
    XINPUT_GAMEPAD raw{}, transformed{};
    bool outer{true}, clean{true};
    std::uint32_t user{};
    std::uint64_t original_ms{}, revision{};
};
void refresh_source() {
    if (env.refresh_menu) source::tick(1, 2, true, {env.native_menu_known, env.native_menu_open});
}
lease::Pad source_pad(const XINPUT_GAMEPAD& value) {
    return {value.wButtons, value.bLeftTrigger, value.bRightTrigger,
        value.sThumbLX, value.sThumbLY, value.sThumbRX, value.sThumbRY};
}
bool publish_capture(void* destination, std::uint32_t packet, const lease::Pad& pad) noexcept {
    check(source::publication_held(), "capture writes under shared publication gate");
    *static_cast<XINPUT_STATE*>(destination) = {packet, {pad.buttons, pad.left_trigger, pad.right_trigger,
        pad.left_x, pad.left_y, pad.right_x, pad.right_y}};
    return true;
}
Buffer finish(service::Poll& cookie, Frame frame) {
    Buffer output; output.value.dwPacketNumber = frame.prior_packet; output.value.Gamepad = frame.transformed;
    const auto tail = output.tail;
    source::Poll passive; source::begin(frame.outer, frame.user, passive);
    const auto revision = frame.revision ? frame.revision : source::publication_revision();
    service::prepare_finish(cookie);
    const bool known = frame.original == ERROR_SUCCESS;
    const auto selected = source::finish_capture(passive, frame.original, known, frame.raw_packet, source_pad(frame.raw),
        frame.returned, frame.returned == ERROR_SUCCESS, frame.prior_packet, source_pad(frame.transformed),
        revision, &output.value, &publish_capture);
    service::finish(cookie, frame.outer, frame.user, frame.original,
        frame.original_ms ? frame.original_ms : env.wall, frame.raw_packet, frame.raw,
        selected, &output.value, frame.clean, revision, known);
    check(output.tail == tail, "actual services preserve trailing fields beyond XINPUT_STATE");
    return output;
}
Buffer frame(std::uint64_t ms, Frame value = {}) {
    time(ms); refresh_source();
    service::Poll cookie; service::begin(value.outer, value.user, cookie);
    return finish(cookie, value);
}
void prime(std::uint64_t ms, std::uint32_t user = 0) {
    time(ms); refresh_source(); service::tick(1, 2, true);
    Frame value; value.user = user; (void)frame(ms, value);
}
model::Handle request(std::uint64_t owner = 1, std::uint32_t user = 0, std::uint16_t button = 0x1000) {
    model::Handle handle; model::Reason reason{};
    check(service::request(owner, user, button, handle, reason) && handle.sequence && reason == model::Reason::none,
        "actual service admits an owned generic report request");
    return handle;
}
model::Receipt read(model::Handle handle, std::uint64_t owner = 1) {
    model::Receipt receipt;
    check(service::read(owner, handle, receipt) && receipt.handle == handle, "owner reads exact actual-service receipt");
    return receipt;
}
model::Handle press(std::uint64_t owner = 1, std::uint64_t base = 100) {
    prime(base); const auto handle = request(owner);
    for (const auto offset : {0u, 34u, 67u}) check(frame(base + offset).value.Gamepad.wButtons == 0, "warmup preserves neutral");
    check(frame(base + 100).value.Gamepad.wButtons == 0x1000, "actual service publishes the selected button after warmup");
    check(read(handle, owner).press_publications == 1, "receipt counts the actual first buffer write");
    return handle;
}
void retire(std::uint64_t ms) {
    time(ms); refresh_source(); service::tick(1, 2, true);
    check(env.arbiter.publication_allowed(), "actual service retires the real shared claim after calls drain");
}
}

namespace dingosdk::native_input_pulse::environment {
std::uint64_t now() noexcept {
    auto& value = fixture::env;
    if (value.jump_to) {
        if (!value.reads_before_jump) { value.wall = value.jump_to; value.jump_to = 0; }
        else --value.reads_before_jump;
    }
    return value.wall;
}
DWORD thread() noexcept { return fixture::env.thread_override ? fixture::env.thread_override : GetCurrentThreadId(); }
bool focused() noexcept { return fixture::env.focus; }
bool gameplay() noexcept { return fixture::env.gameplay; }
bool menu_closed() noexcept { return fixture::env.menu; }
bool interference_clear() noexcept { return fixture::env.interference; }
}

namespace dingosdk::native_input_source::environment {
Facts sample() noexcept {
    return {fixture::env.wall, GetCurrentThreadId(), fixture::env.focus,
        fixture::env.gameplay, fixture::env.menu, fixture::env.interference};
}
bool trusted_capture() noexcept { return false; }
bool preview_report_valid(std::uint64_t, std::uint64_t) noexcept { return false; }
}
namespace dingosdk::native_input_pulse::transport {
bool read(const XINPUT_STATE* from, XINPUT_STATE& target) noexcept {
    if (!from) return false;
    target = *from; return true;
}
bool write(XINPUT_STATE* target, const XINPUT_STATE& value) noexcept {
    fixture::check(source::publication_held(), "pulse transport is fenced by the capture publication gate");
    ++fixture::env.pulse_writes;
    if (fixture::env.write == fixture::Environment::Write::refused) return false;
    target->dwPacketNumber = value.dwPacketNumber;
    if (fixture::env.write == fixture::Environment::Write::partial) return false;
    target->Gamepad = value.Gamepad; return true;
}
}

namespace dingosdk::actor_control_native {
bool acquire(std::uint64_t owner, std::uint64_t sequence, Admission admission, Actor& out, Reason& reason,
    Continuity continuity) noexcept {
    auto& f = fixture::env; ++f.acquire_calls; out = {}; reason = f.acquire_reason;
    fixture::check(continuity == Continuity::observed_context,
        "report publication explicitly requests sampled context continuity, not native write lifetime");
    State state; state.known = true; state.value = 42;
    if (!f.acquire_ok || !admission || !admission(state)) return false;
    control::Ticket ticket;
    if (!f.arbiter.reserve(owner, control::Domain::equipment, ticket)) return false;
    Actor value;
    value.base = 1; value.client = 2; value.entity = 3; value.player = 4; value.player_handle = 5;
    value.component = 6; value.core = 7; value.context = 8; value.selector = 9; value.causes = 10;
    value.rig = 11; value.game_context = 12; value.world = 13; value.world_state = 14;
    value.world_generation = value.lifetime_epoch = value.actor_epoch = 1; value.ticket = ticket;
    value.continuity = continuity;
    if (!f.arbiter.publish(owner, ticket)) { (void)f.arbiter.abandon(owner, ticket); return false; }
    f.owner = owner; f.clock_sequence = sequence; f.current = value; out = value; reason = Reason::none;
    SetLastError(0x7654); // The real service must preserve its caller's error across providers.
    return true;
}
bool inspect(std::uint64_t owner, std::uint64_t sequence, const Actor& expected,
    Actor& out, State& state, Reason& reason, bool) noexcept {
    ++fixture::env.inspect_calls; out = {}; state = {}; reason = fixture::env.inspect_failure.reason;
    SetLastError(0x8765); // Exercise the service's preservation across a refusing provider too.
    if (!fixture::env.inspect_ok || !fixture::owns(owner, sequence, expected)) return false;
    out = expected; state.known = true; state.value = 42; reason = Reason::none; return true;
}
bool enter(std::uint64_t owner, std::uint64_t sequence, const Actor& value, control::Call& call) noexcept {
    return fixture::env.enter_ok && fixture::owns(owner, sequence, value) && fixture::env.arbiter.enter(owner, value.ticket, call);
}
bool inspect(std::uint64_t owner, std::uint64_t sequence, const Actor& expected,
    Actor& out, State& state, Reason& reason, Observation& observation, bool cleanup) noexcept {
    const bool result = inspect(owner, sequence, expected, out, state, reason, cleanup);
    observation = result ? Observation{dingosdk::actor_observation::Phase::qualified, Reason::none} : fixture::env.inspect_failure;
    return result;
}
bool enter(std::uint64_t owner, std::uint64_t sequence, const Actor& value, control::Call& call, Observation& observation) noexcept {
    const bool result = enter(owner, sequence, value, call);
    observation = result && !fixture::env.forged_enter_observation ?
        Observation{dingosdk::actor_observation::Phase::qualified, Reason::none} : fixture::env.enter_failure;
    return result;
}
bool retire(std::uint64_t owner, std::uint64_t sequence, const Actor& value, bool duty_resolved) noexcept {
    auto& f = fixture::env; ++f.retire_calls;
    if (!f.retire_ok || !duty_resolved || !fixture::owns(owner, sequence, value)) return false;
    if (!f.arbiter.revoke(owner, value.ticket) || !f.arbiter.retire(owner, value.ticket)) return false;
    f.owner = f.clock_sequence = 0; f.current = {}; return true;
}
bool enable_clock(std::uint64_t owner, std::uint64_t sequence, const Actor& value, Reason& reason) noexcept {
    auto& f = fixture::env; ++f.enable_calls; reason = Reason::unavailable;
    if (!f.enable_ok || !fixture::owns(owner, sequence, value)) return false;
    f.clock_key = {owner, sequence, value.ticket.generation, value};
    if (!f.clock.enable(f.clock_key)) return false;
    f.last_step = 0; f.clock_enabled = true; reason = Reason::none; return true;
}
bool read_clock(std::uint64_t owner, std::uint64_t sequence, const Actor& value, Clock& out) noexcept {
    ++fixture::env.clock_reads; out = {};
    return fixture::env.clock_enabled && fixture::owns(owner, sequence, value) &&
        fixture::env.clock.read(fixture::env.clock_key, fixture::env.wall, out);
}
bool disable_clock(std::uint64_t owner, std::uint64_t sequence, const Actor& value) noexcept {
    auto& f = fixture::env; ++f.disable_calls;
    if (!fixture::owns(owner, sequence, value)) return false;
    f.clock_enabled = false; return f.clock.disable(f.clock_key);
}
}

namespace {
using namespace fixture;
void lifecycle() {
    model::Handle handle; model::Reason reason;
    check(!service::request(0, 0, 0x1000, handle, reason) && reason == model::Reason::invalid_owner,
        "zero owner refuses before a claim");
    check(!service::request(1, 4, 0x1000, handle, reason) && reason == model::Reason::invalid_source,
        "source slot bounds refuse");
    check(!service::request(1, 0, 0x10, handle, reason) && reason == model::Reason::invalid_button,
        "the menu button is not synthetic output");
    check(!service::request(1, 0, 3, handle, reason) && reason == model::Reason::invalid_button,
        "button chords refuse");
    check(!service::request(1, 0, 0x1000, handle, reason) && reason == model::Reason::client_not_ready,
        "startup alone grants no input source");
    prime(100);
    env.thread_override = GetCurrentThreadId() + 1;
    check(!service::request(1, 0, 0x1000, handle, reason) && reason == model::Reason::wrong_thread,
        "unqualified request thread refuses");
    env.thread_override = 0;
    SetLastError(0x1234); handle = request();
    check(GetLastError() == 0x1234 && source::pulse_output_reserved(), "request preserves error and owns shared output gate");
    model::Receipt foreign;
    check(!service::read(2, handle, foreign) && !service::cancel(2, handle) && !service::acknowledge(2, handle),
        "another owner cannot operate the handle");
    for (const auto ms : {100u, 134u, 167u}) {
        const auto output = frame(ms);
        check(output.value.Gamepad.wButtons == 0 && !env.pulse_writes, "warming preserves the original without a redundant write");
    }
    check(frame(200).value.Gamepad.wButtons == 0x1000 && read(handle).press_publications == 1,
        "four advancing qualified samples over 100 ms publish one press");
    for (const auto ms : {250u, 300u, 350u}) (void)frame(ms);
    const auto returned = frame(400);
    check(!returned.value.Gamepad.wButtons && returned.value.dwPacketNumber == 7 && !read(handle).report_debt,
        "bounded press returns the exact raw packet and clears only confirmed release debt");
    check(!service::acknowledge(1, handle) && source::pulse_output_reserved(), "neutral publication alone cannot retire the native claim");
    retire(401);
    check(read(handle).status == model::Status::released && read(handle).claim_released && !source::pulse_output_reserved(),
        "client-phase claim retirement releases shared controller ownership");
    check(service::acknowledge(1, handle), "terminal owner may acknowledge after debt and claim drain");
    const auto before = env.pulse_writes;
    Frame physical; physical.raw = physical.transformed = {0x8020, 121, 22, -23456, 14567, 321, -123};
    physical.raw_packet = physical.prior_packet = 0xabcdef01;
    const auto passthrough = frame(430, physical);
    check(env.pulse_writes == before && passthrough.value.dwPacketNumber == physical.raw_packet &&
        std::memcmp(&passthrough.value.Gamepad, &physical.raw, sizeof(physical.raw)) == 0,
        "retired pulse never keeps translating or rewriting a physical report");
}
void native_menu_guards() {
    for (unsigned fault = 0; fault < 3; ++fault) {
        const auto base = 100 + static_cast<std::uint64_t>(fault) * 1500;
        const auto handle = press(1, base);
        const auto writes = env.pulse_writes;
        if (fault == 0) env.native_menu_open = true;
        if (fault == 1) env.native_menu_known = false;
        if (fault == 2) env.refresh_menu = false;
        Frame physical; physical.raw = physical.transformed = {0x2010, 80, 33, 23456, -124, -2345, 1234};
        physical.raw_packet = physical.prior_packet = 0x88112233;
        const auto output = frame(base + (fault == 2 ? 201 : 140), physical);
        check(env.pulse_writes == writes && output.value.dwPacketNumber == physical.raw_packet &&
            std::memcmp(&output.value.Gamepad, &physical.raw, sizeof(physical.raw)) == 0,
            "open, unknown and stale native menus preserve every physical control and packet");
        const auto refused = read(handle);
        check(refused.report_debt && !refused.neutral_publications && !service::acknowledge(1, handle),
            "menu pass-through is not invented pulse release evidence");
        env.native_menu_open = false; env.native_menu_known = env.refresh_menu = true;
        (void)frame(base + 230); retire(base + 231);
        const auto ended = read(handle);
        check(ended.status == model::Status::revoked && !ended.report_debt && ended.neutral_publications == 1 &&
            ended.first_rejection_stage == refused.first_rejection_stage && ended.first_rejection_mask == refused.first_rejection_mask &&
            service::acknowledge(1, handle), "a later clean same-stream handback resolves debt without changing first refusal");
    }
    prime(5100);
    env.native_menu_open = true; refresh_source();
    model::Handle refused; model::Reason reason;
    const auto calls = env.acquire_calls;
    check(!service::request(1, 0, 0x1000, refused, reason) && reason == model::Reason::menu_open && env.acquire_calls == calls,
        "request cannot acquire an actor while native settings are open");
}
void physical_start() {
    const auto handle = press();
    const auto writes = env.pulse_writes;
    Frame physical; physical.raw = physical.transformed = {0x10, 15, 30, 1200, -2000, -1000, 2000};
    const auto output = frame(240, physical);
    check(env.pulse_writes == writes && output.value.dwPacketNumber == physical.raw_packet &&
        std::memcmp(&output.value.Gamepad, &physical.raw, sizeof(physical.raw)) == 0,
        "physical Start or Options immediately reaches the game, including in an active press");
    check(read(handle).press_publications == 1 && read(handle).report_debt,
        "physical menu intent stops assertions without claiming a neutral handback");
    env.native_menu_open = true;
    (void)frame(260, physical);
    check(env.pulse_writes == writes, "opening settings never reasserts the plugin button");
    env.native_menu_open = false;
    (void)frame(280); retire(281);
    check(service::acknowledge(1, handle), "protected menu path leaves a resolvable stopped pulse");
}
void publication_race() {
    const auto handle = press();
    time(230); refresh_source();
    service::Poll pending; service::begin(true, 0, pending);
    source::PublishedAtomic<bool> filter;
    filter.store(true); filter.store(false);
    // The real wrappers stage only after original returns. Even that fresh
    // revision cannot erase a writer change during the already-entered call.
    Frame value; value.revision = source::publication_revision();
    const auto writes = env.pulse_writes;
    (void)finish(pending, value);
    check(env.pulse_writes == writes && read(handle).report_debt && !read(handle).neutral_publications,
        "a filter's A-to-B-to-A change invalidates the staged candidate and cannot confirm cleanup");
    const auto rejected = read(handle);
    (void)frame(260);
    // The old native call is still counted even after its output decision.
    time(261); refresh_source(); service::tick(1, 2, true);
    check(source::pulse_output_reserved() && !read(handle).claim_released,
        "retained wrapper call prevents actor/output ownership from being released");
    check(rejected.first_rejection_stage == model::RejectionStage::core_plan &&
        rejected.first_rejection_mask == pulse_policy::failure_bit(pulse_policy::FailedCheck::interference),
        "publication-race refusal is retained as interference, not native consumption");
}
lease::Handle lease_only(std::uint64_t owner) {
    lease::Handle handle; lease::Reason reason;
    check(source::lease_request(owner, 0, handle, reason), "passive source request is separate from pulse ownership");
    (void)frame(env.wall + 1);
    lease::Snapshot sample;
    check(source::lease_read(owner, handle, sample, reason), "later original report warms the issued passive lease");
    return handle;
}
void capture_interlock() {
    const auto handle = press();
    const auto passive = lease_only(2);
    lease::Snapshot sample; lease::Reason reason;
    check(source::lease_read(2, passive, sample, reason), "passive original remains readable during a pulse");
    capture::Reason capture_reason;
    check(!source::capture_request(2, passive, sample, capture_reason) && capture_reason == capture::Reason::busy,
        "capture cannot reserve over an active pulse");
    dingosdk::input::PadOutput replacement;
    check(!source::write_pad_output("replacement", 0, replacement, env.wall).empty(),
        "direct pad replacement cannot race active pulse output");
    check(service::cancel(1, handle), "pulse cancellation is accepted");
    (void)frame(240);
    env.retire_ok = false;
    time(241); refresh_source(); service::tick(1, 2, true);
    check(!read(handle).report_debt && !read(handle).claim_released &&
        !source::write_pad_output("replacement", 0, replacement, env.wall).empty(),
        "confirmed output release does not discharge a failed actor retirement");
    env.retire_ok = true; retire(242);
    check(service::acknowledge(1, handle) && source::lease_acknowledge(2, passive, reason), "retired claims can be acknowledged independently");
    check(source::write_pad_output("replacement", 0, replacement, env.wall).empty(), "replacement ownership is available after exact pulse retirement");
    model::Handle blocked; model::Reason why;
    check(!service::request(1, 0, 0x1000, blocked, why) && why == model::Reason::busy,
        "pulse cannot reserve over an existing replacement even with equal report bytes");
    source::release_pad_output("replacement");

    prime(1600);
    const auto other = lease_only(2);
    check(source::lease_read(2, other, sample, reason) && source::capture_request(2, other, sample, capture_reason),
        "capture may reserve when pulse ownership is absent");
    check(!service::request(1, 0, 0x1000, blocked, why) && why == model::Reason::busy,
        "pulse cannot reserve over even a waiting capture");
    check(source::capture_release(2, other), "capture owner releases its own reservation");
    (void)frame(1630);
    check(source::capture_acknowledge(2, other) && source::lease_acknowledge(2, other, reason),
        "capture and passive handles retain separate completion");
}
void original_inflight() {
    prime(100);
    {
        source::Poll original; source::begin(true, 0, original);
        model::Handle denied; model::Reason reason;
        const auto calls = env.acquire_calls;
        check(!service::request(1, 0, 0x1000, denied, reason) && reason == model::Reason::busy &&
            !source::pulse_output_reserved() && env.acquire_calls == calls,
            "a selected original begun before reservation must drain before a new pulse can acquire the actor");
    }
    (void)frame(110);
    const auto handle = request();
    check(service::cancel(1, handle), "a later fresh original admits after the exact earlier callback drained");
    retire(111);
    check(service::acknowledge(1, handle), "unasserted admission leaves no retained output duty");
}
void callback_overlap() {
    const auto handle = press();
    time(230); refresh_source();
    {
        // Represents an outer original still running, including one that began
        // while actor admission had not yet published a pulse cookie.
        source::Poll earlier; source::begin(true, 0, earlier);
        const auto writes = env.pulse_writes;
        (void)frame(240);
        check(env.pulse_writes == writes && read(handle).report_debt && !read(handle).neutral_publications,
            "another selected original in flight prevents assertions and release evidence at the final output boundary");
        source::finish(earlier, ERROR_SUCCESS, true, 7, {}, ERROR_SUCCESS, true, 7, {});
    }
    (void)frame(270); retire(271);
    check(service::acknowledge(1, handle), "only a later clean report after the exact earlier callback drains can hand back");
}
void readiness_loss() {
    const auto handle = press();
    const auto asserted = read(handle);
    const auto writes = env.pulse_writes;
    time(230);
    source::tick(1, 2, false);
    service::tick(1, 2, false);
    const auto stopped = read(handle);
    check(stopped.status == model::Status::releasing && stopped.report_debt && !stopped.claim_released &&
        stopped.first_rejection_stage == model::RejectionStage::tick_ready && source::pulse_output_reserved(),
        "paired readiness loss stops an asserted request without discarding output duty or actor ownership");
    check(stopped.handle == asserted.handle && stopped.requested_ms == asserted.requested_ms &&
        stopped.expires_ms == asserted.expires_ms && stopped.press_publications == 1 && !stopped.neutral_publications,
        "lost readiness preserves the original request and does not invent a neutral publication");

    // A normal frame helper refreshes readiness. Keep that disabled while the
    // actual services are deliberately invalidated by the paired false tick.
    env.refresh_menu = false;
    Frame physical; physical.raw = physical.transformed = {0x2010, 90, 31, 23456, -124, -2345, 1234};
    physical.raw_packet = physical.prior_packet = 0x44228811;
    const auto output = frame(240, physical);
    check(env.pulse_writes == writes && output.value.dwPacketNumber == physical.raw_packet &&
        std::memcmp(&output.value.Gamepad, &physical.raw, sizeof(physical.raw)) == 0,
        "unready services leave physical menu entry, sticks, triggers and packet numbering untouched");
    (void)frame(250);
    check(read(handle).report_debt && !read(handle).neutral_publications && env.pulse_writes == writes &&
        !service::acknowledge(1, handle), "an unready neutral report cannot discharge retained pulse debt");

    env.refresh_menu = true;
    time(260); refresh_source(); service::tick(1, 2, true);
    model::Handle other; model::Reason reason;
    const auto acquired = env.acquire_calls;
    check(!service::request(2, 0, 0x2000, other, reason) && reason == model::Reason::busy &&
        env.acquire_calls == acquired, "restored readiness does not let a replacement owner take the unresolved request");
    check(read(handle).status == model::Status::releasing && read(handle).report_debt &&
        read(handle).press_publications == 1, "restored readiness never revives the stopped assertion");
    (void)frame(270);
    const auto handback = read(handle);
    check(!handback.report_debt && handback.neutral_publications == 1 && !handback.claim_released &&
        handback.press_publications == 1 && handback.first_rejection_stage == stopped.first_rejection_stage &&
        handback.first_rejection_mask == stopped.first_rejection_mask,
        "one later clean handback resolves only output duty and retains the original readiness refusal");
    const auto handed_back_writes = env.pulse_writes;
    (void)frame(280);
    check(env.pulse_writes == handed_back_writes && read(handle).press_publications == 1,
        "a stopped request cannot publish another press after its debt is cleared");
    retire(281);
    const auto retired = read(handle);
    check(retired.status == model::Status::revoked && retired.claim_released && !retired.report_debt &&
        retired.reason == stopped.reason && !source::pulse_output_reserved() && service::acknowledge(1, handle),
        "the original revoked request becomes acknowledgeable only after confirmed handback and actor retirement");
}
void unload_inflight() {
    const auto handle = press();
    time(230); refresh_source();
    {
        service::Poll retained; service::begin(true, 0, retained);
        check(retained.call.active(), "unload fixture retains an actual actor Call from an entered wrapper");
        // A wrapper can finish its passive source accounting before its native
        // actor Call leaves. The two services must keep these duties separate.
        source::Poll original; source::begin(true, 0, original);
        source::finish(original, ERROR_SUCCESS, true, 7, {}, ERROR_SUCCESS, true, 7, {});
        service::release_all(1);
        const auto orphan = read(handle);
        check(orphan.orphaned && orphan.status == model::Status::releasing && orphan.report_debt &&
            !orphan.claim_released && orphan.reason == model::Reason::cancelled && source::pulse_output_reserved(),
            "owner unload cancels assertions but retains the orphan's exact output and actor duties");
        model::Receipt foreign;
        check(!service::read(2, handle, foreign) && !service::cancel(2, handle) && !service::acknowledge(2, handle),
            "a fresh VM cannot read, cancel or acknowledge an orphan's handle");
        model::Handle replacement; model::Reason reason;
        const auto acquired = env.acquire_calls;
        check(!service::request(2, 0, 0x2000, replacement, reason) && reason == model::Reason::busy &&
            env.acquire_calls == acquired, "an unresolved orphan blocks fresh-owner admission before another actor claim");

        (void)frame(240);
        const auto handback = read(handle);
        check(handback.orphaned && !handback.report_debt && handback.neutral_publications == 1 &&
            !handback.claim_released && handback.press_publications == 1,
            "a real same-stream neutral handback pays output duty without erasing the retained actor Call");
        time(241); refresh_source(); service::tick(1, 2, true);
        check(source::pulse_output_reserved() && !env.arbiter.publication_allowed() &&
            !read(handle).claim_released && !service::acknowledge(1, handle),
            "client retirement cannot release publication ownership before the exact retained Call drains");
        check(!service::request(2, 0, 0x2000, replacement, reason) && reason == model::Reason::busy &&
            env.acquire_calls == acquired, "paid output debt alone cannot admit a new VM while actor cleanup is retained");

        const auto writes = env.pulse_writes;
        const auto neutral_publications = read(handle).neutral_publications;
        (void)finish(retained, {});
        service::release_all(1);
        const auto repeated = read(handle);
        check(env.pulse_writes == writes && repeated.orphaned && !repeated.report_debt &&
            repeated.neutral_publications == neutral_publications && repeated.reason == orphan.reason &&
            repeated.first_rejection_mask == orphan.first_rejection_mask &&
            repeated.first_rejection_stage == orphan.first_rejection_stage && retained.call.active(),
            "late wrapper completion and repeated owner close cannot reassert, double-credit cleanup or rewrite the first stop");
        time(242); refresh_source(); service::tick(1, 2, true);
        check(source::pulse_output_reserved() && !read(handle).claim_released,
            "returning an output decision is still not the retained Call's scope exit");
    }
    retire(243);
    model::Receipt removed;
    check(!service::read(1, handle, removed) && !service::read(2, handle, removed) &&
        !source::pulse_output_reserved(), "only exact Call drain and actor retirement reclaim the orphan's record and output reservation");

    prime(260);
    const auto fresh = request(2);
    check(fresh != handle && !service::read(2, handle, removed) && read(fresh, 2).press_publications == 0,
        "a later VM receives a new independent handle rather than adopting the completed orphan");
    check(service::cancel(2, fresh), "fresh owner may cancel only its own new request");
    retire(261);
    check(service::acknowledge(2, fresh), "fresh unasserted cancellation retires normally after orphan cleanup");
}
void uncertain_write() {
    for (const auto mode : {Environment::Write::refused, Environment::Write::partial}) {
        const auto base = mode == Environment::Write::refused ? 100u : 1600u;
        prime(base); const auto handle = request();
        for (const auto delta : {0u, 34u, 67u}) (void)frame(base + delta);
        env.write = mode;
        (void)frame(base + 100);
        auto receipt = read(handle);
        check(receipt.report_debt && !receipt.press_publications && !receipt.neutral_publications &&
            receipt.first_rejection_stage == model::RejectionStage::publication && !service::acknowledge(1, handle),
            "refused and partial first writes retain uncertain output duty and first refusal");
        env.write = Environment::Write::full;
        (void)frame(base + 130);
        check(read(handle).report_debt && !read(handle).neutral_publications,
            "first confirmed neutral after an uncertain write establishes packet history, not handback");
        (void)frame(base + 160); retire(base + 161);
        receipt = read(handle);
        check(receipt.status == model::Status::revoked && !receipt.report_debt && receipt.neutral_publications == 1 &&
            receipt.first_rejection_stage == model::RejectionStage::publication && service::acknowledge(1, handle),
            "a later exact raw handback and actor drain complete uncertain-write cleanup");
    }
}
void disconnect() {
    const auto handle = press(); const auto writes = env.pulse_writes;
    Frame lost; lost.original = lost.returned = ERROR_DEVICE_NOT_CONNECTED;
    (void)frame(240, lost);
    check(read(handle).report_debt && read(handle).quarantined && env.pulse_writes == writes,
        "source loss cannot fabricate a neutral publication");
    (void)frame(280);
    Frame physical; physical.raw = physical.transformed = {0x10, 200, 123, -1234, 23456, 0, 1};
    const auto output = frame(300, physical);
    time(1300); refresh_source(); service::tick(1, 2, true);
    check(read(handle).report_debt && !read(handle).neutral_publications && read(handle).quarantined &&
        !service::acknowledge(1, handle) && source::pulse_output_reserved() && env.pulse_writes == writes &&
        std::memcmp(&output.value.Gamepad, &physical.raw, sizeof(physical.raw)) == 0,
        "replacement stream never pays old debt, while its settings controls remain untouched beyond the deadline");
}
void rate_and_capacity(bool capacity) {
    const unsigned count = capacity ? 8 : 4;
    for (unsigned i = 0; i < count; ++i) {
        const auto base = 100 + static_cast<std::uint64_t>(i) * (capacity ? 1100 : 10);
        prime(base); const auto handle = request();
        check(service::cancel(1, handle), "unpublished request may cancel");
        retire(base + 1);
        check(!read(handle).report_debt && read(handle).claim_released, "unpublished cancellation needs no invented output write");
        if (!capacity) check(service::acknowledge(1, handle), "rate fixture releases retained metadata");
    }
    model::Handle handle; model::Reason reason;
    prime(capacity ? 9000 : 140);
    check(!service::request(1, 0, 0x1000, handle, reason) &&
        reason == (capacity ? model::Reason::capacity : model::Reason::rate_limited),
        "global retained capacity and rolling starts are independently enforced");
}
void provider_failure() {
    prime(100); env.acquire_ok = false;
    model::Handle handle; model::Reason reason;
    check(!service::request(1, 0, 0x1000, handle, reason) && !source::pulse_output_reserved(),
        "a refused actor acquisition releases the unpublished output reservation");
    env.acquire_ok = true; env.enable_ok = false;
    check(!service::request(1, 0, 0x1000, handle, reason) && !source::pulse_output_reserved() && env.arbiter.publication_allowed(),
        "a failed clock enable abandons the exact acquired actor before releasing output ownership");
    env.enable_ok = true; prime(1200); handle = request();
    (void)frame(1200); (void)frame(1234); (void)frame(1267);
    env.inspect_ok = false;
    (void)frame(1300);
    const auto rejected = read(handle);
    check(!rejected.report_debt && !rejected.press_publications && rejected.first_actor_observation.inspect_attempted &&
        !rejected.first_actor_observation.inspect_succeeded && !rejected.first_actor_observation.clock_attempted,
        "failed native inspection never becomes a successful clock or publication witness");
    env.inspect_ok = true; retire(1301);
    check(service::acknowledge(1, handle), "unasserted actor failure retires without synthetic cleanup");
}
void warmup_contention() {
    using Phase = dingosdk::actor_observation::Phase;
    for (unsigned fault = 0; fault < 3; ++fault) {
        const auto base = 100 + static_cast<std::uint64_t>(fault) * 1500;
        prime(base); const auto handle = request(); (void)frame(base);
        env.enter_ok = fault != 0;
        env.inspect_ok = false;
        env.inspect_failure = {fault == 1 ? Phase::inspect_owner_lock : Phase::controls_profile_lock,
            actor::Reason::unavailable};
        const auto writes = env.pulse_writes;
        for (const auto delta : {20u, 40u, 60u}) (void)frame(base + delta);
        const auto waiting = read(handle);
        check(waiting.status == model::Status::warming && waiting.warmup_deferrals == 3 &&
            !waiting.first_rejection_mask && waiting.first_rejection_stage == model::RejectionStage::none &&
            !waiting.first_actor_observation.known && !waiting.report_debt && env.pulse_writes == writes &&
            waiting.expires_ms == base + 1000,
            "only exact untouched owner/profile lock misses defer without writes, fabricated observations or deadline renewal");
        env.enter_ok = env.inspect_ok = true;
        for (const auto delta : {94u, 127u, 160u})
            check(frame(base + delta).value.Gamepad.wButtons == 0, "resumed warmup requires an entirely new dwell");
        check(frame(base + 194).value.Gamepad.wButtons == 0x1000 && read(handle).warmup_deferrals == 3,
            "four fresh advancing native observations may resume the same untouched request");
        check(service::cancel(1, handle), "resumed request remains cancellable");
        (void)frame(base + 220); retire(base + 221);
        check(service::acknowledge(1, handle), "deferred request completes normal output and actor cleanup");
    }
}
}

int main(int argc, char** argv) {
    if (argc != 2) { std::cerr << "one named scenario is required\n"; return 2; }
    const std::string_view mode(argv[1]);
    if (mode == "lifecycle") lifecycle();
    else if (mode == "native_menu") native_menu_guards();
    else if (mode == "physical_start") physical_start();
    else if (mode == "publication_race") publication_race();
    else if (mode == "capture_interlock") capture_interlock();
    else if (mode == "original_inflight") original_inflight();
    else if (mode == "callback_overlap") callback_overlap();
    else if (mode == "readiness_loss") readiness_loss();
    else if (mode == "unload_inflight") unload_inflight();
    else if (mode == "uncertain_write") uncertain_write();
    else if (mode == "disconnect") disconnect();
    else if (mode == "rate") rate_and_capacity(false);
    else if (mode == "capacity") rate_and_capacity(true);
    else if (mode == "provider_failure") provider_failure();
    else if (mode == "warmup_contention") warmup_contention();
    else { std::cerr << "unknown scenario\n"; return 2; }
    std::cout << "game_input_pulse " << mode << " checks=" << fixture::checks << " native_actions=0\n";
}
