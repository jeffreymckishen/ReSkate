#include "Extension/Input/native_input_source.h"
#include "Extension/Input/native_input_capture.h"
#include "Extension/Input/input_publication.h"
#include "Extension/Input/pad_output_publication.h"
#include "Engine/Core/Log/logging.h"
#include "Engine/Game/Input/plugin_input_policy.h"
#include "Extension/Input/native_menu_observation.h"
#include "overlay_internal.h"
#include "input_capture.h"
#include "held_input.h"
#include "scripted_pad.h"
#include "Extension/Skater/native_input_pulse.h"
#include "Engine/Game/Input/pad_output.h"
#include "Extension/UI/NativeMenu/throwdown_menu.h"
#include "Extension/Throwdowns/throwdown_kit.h"
#include "Engine/Game/Input/playstation_report.h"
#include "Engine/Game/Input/bmx_input_sample.h"
#include "Engine/Game/Input/bmx_native_board_bridge.h"
#include "Extension/BMX/bmx_board_handoff_trace.h"
#include "cursor.h"
#include <cstdlib>
#include "Engine/Game/Input/owned_menu_input.h"
#include <hidsdi.h>
#include <atomic>
#include <cmath>
#include <format>
#include <array>
#include <cstring>
#include <string>
#include <mutex>
#include <set>
#include <span>
#include <tuple>

namespace dingosdk::overlay::detail {
// Window messages do not cover the game's independently polled input devices.
// Only the overlay's own Win32 backend and binding reader may bypass these gates.
thread_local HRAWINPUT noted_raw_input = nullptr;
native_input_source::PublishedAtomic<ULONGLONG> mode_input_paused_until{};
native_input_source::PublishedAtomic<std::uint16_t> mode_hidden_buttons{}, mode_held_buttons{};
std::atomic<int> mode_mouse_wheel{};
native_input_source::PublishedAtomic<bool> challenge_menu_capture{};
native_input_source::PublishedAtomic<bool> challenge_native_panel{};
native_input_source::PublishedAtomic<bool> challenge_menu_release{};
native_input_source::PublishedAtomic<bool> countdown_capture{};
bool suppress_challenge_menu() noexcept {
    return !overlay_input_access && (challenge_menu_capture.load(std::memory_order_relaxed) || challenge_menu_release.load(std::memory_order_relaxed));
}
bool challenge_menu_key(int key) noexcept {
    return key==VK_ESCAPE && suppress_challenge_menu();
}
bool challenge_panel_owns_input() noexcept {
    return challenge_native_panel.load(std::memory_order_relaxed);
}
// Keys kept from the game (hide_game_keys): their presses are dropped from every way it reads the
// keyboard. Releases pass, so a key the game saw go down still comes up. The mouse's buttons are
// kept the same way, by their virtual keys: out of the raw packets, the polled state and the
// window's messages.
std::array<std::atomic<std::uint64_t>, 4> hidden_keys{};
bool key_hidden(unsigned key) noexcept {
    return key != VK_ESCAPE && key < 256 && !overlay_input_access &&
        (hidden_keys[key / 64].load(std::memory_order_relaxed) >> (key % 64) & 1) != 0 &&
        !native_menu_observation::known_open(GetTickCount64());
}
namespace {
// A raw keyboard packet the game is not to have: a hidden key's press, and its release too when the
// game never had the press. (Only presses were kept back, and every release went through: Skate
// takes any key going up for the player being on the keyboard, and left its controller way of
// taking input each time a hidden key was let go, seen 2026-11-16: a plugin handing those keys to
// the game as a controller had the game going back and forth between the two many times a second.)
bool hidden_press(const RAWKEYBOARD& keyboard) noexcept {
    static std::array<std::atomic<bool>, 256> game_has{};
    const unsigned key = keyboard.VKey;
    if (key >= game_has.size()) return false;
    if (!(keyboard.Flags & RI_KEY_BREAK)) {
        if (key_hidden(key)) return true;
        game_has[key].store(true, std::memory_order_relaxed);
        return false;
    }
    const bool had = game_has[key].exchange(false, std::memory_order_relaxed);
    return key_hidden(key) && !had;
}
// The presses of hidden buttons taken out of a raw mouse packet; its movement, wheel and releases stay.
void hide_mouse_presses(RAWMOUSE& mouse) noexcept {
    static constexpr std::array<unsigned, 5> keys{VK_LBUTTON, VK_RBUTTON, VK_MBUTTON, VK_XBUTTON1, VK_XBUTTON2};
    static constexpr std::array<unsigned, 5> downs{RI_MOUSE_BUTTON_1_DOWN, RI_MOUSE_BUTTON_2_DOWN, RI_MOUSE_BUTTON_3_DOWN,
                                                   RI_MOUSE_BUTTON_4_DOWN, RI_MOUSE_BUTTON_5_DOWN};
    for (std::size_t i = 0; i < keys.size(); ++i)
        if ((mouse.usButtonFlags & downs[i]) && key_hidden(keys[i])) mouse.usButtonFlags = static_cast<USHORT>(mouse.usButtonFlags & ~downs[i]);
}
// While a plugin holds the pointer for a view of its own (read_mouse_look's hold), the game is not
// told that the mouse moved: Skate takes any mouse movement for the player being on mouse and
// keyboard, lets the raw mouse go and shows its pointer, and takes the next controller input for the
// player being back on the controller (seen 2026-11-16: with a plugin walking the skater by a
// stand-in controller and the mouse turning its view, the game went from one to the other many
// times a second, and the view stuck and jumped with it). The movement is taken out of the packet;
// true when nothing is left in it for the game (no button either), so that it is not handed over.
bool held_mouse_packet(RAWMOUSE& mouse) noexcept {
    const auto now = GetTickCount64();
    if (overlay_input_access || now >= state().pointer_held_until.load(std::memory_order_relaxed) ||
        native_menu_observation::known_open(now)) return false;
    mouse.lLastX = 0;
    mouse.lLastY = 0;
    return mouse.usButtonFlags == 0;
}
// The DirectInput keyboard's scan code (DIK_) of a hidden key.
bool scan_hidden(DWORD scan) noexcept {
    const auto key = MapVirtualKeyW(scan, MAPVK_VSC_TO_VK_EX);
    return key && key_hidden(key);
}
}
namespace {
std::atomic<unsigned> prompt_xinput{}, prompt_direct{}, prompt_hid{}, prompt_raw{};
native_input_source::PublishedAtomic<std::uint64_t> bmx_capture_until{};
native_input_source::PublishedAtomic<std::uint64_t> bmx_interaction_until{};
native_input_source::PublishedAtomic<std::uint64_t> bmx_quick_switch_until{};
// A read the game made while a card held its input: counted, by the way it read.
void note_prompt_read(std::atomic<unsigned>& count) {
    if (!overlay_input_access && state().prompt_input_active.load(std::memory_order_relaxed)) count.fetch_add(1, std::memory_order_relaxed);
}
}
PromptReads take_prompt_reads() noexcept {
    return {prompt_xinput.exchange(0), 0, prompt_direct.exchange(0), prompt_hid.exchange(0), prompt_raw.exchange(0)};
}
bool bmx_private_pad_reserved() noexcept;
bool mode_input_capture_active() noexcept {
    if(overlay_input_access)return false;
    const auto hidden=mode_hidden_buttons.load(std::memory_order_relaxed);
    return game::owned_menu_countdown_capture(throwdowns::kit::match().input_lock,challenge_panel_owns_input()) ||
        GetTickCount64()<mode_input_paused_until.load(std::memory_order_relaxed) ||
        (hidden & mode_held_buttons.load(std::memory_order_relaxed)) ||
        (hidden && bmx_private_pad_reserved());
}
// The two reasons the game's polled input is taken from it. ReSkate's own: one of its menus has the
// cursor, a prompt is up, or a countdown holds the input. Gameplay's: the free camera has the pad, or a
// plugin paused the input or holds buttons down. The first is as it always was. The second stops while
// a game menu is known to be open, and never takes the game's menu controls.
bool trusted_polled_capture() {
    countdown_capture.store(game::owned_menu_countdown_capture(
        throwdowns::kit::match().input_lock, challenge_panel_owns_input()), std::memory_order_relaxed);
    return owns_menu_cursor(state()) || state().prompt_input_active.load(std::memory_order_relaxed) ||
        countdown_capture.load(std::memory_order_relaxed);
}
// The game's menu controls (the pad's Start, the keyboard's Escape) reach the game while only gameplay
// input is kept from it. They do not while one of ReSkate's own menus holds the input, or while the
// challenge panel keeps them for itself.
bool trusted_capture_flags() noexcept {
    const auto& s = state();
    return (s.input_attached.load() && !s.stop.load() && !s.failed.load() && interactive_visible(s)) ||
        s.prompt_input_active.load() || countdown_capture.load();
}
bool menu_controls_pass() { return !trusted_polled_capture() && !suppress_challenge_menu(); }
bool gameplay_capture() noexcept {
    const auto now = GetTickCount64();
    return state().freecam_controller_active.load(std::memory_order_relaxed) ||
        now < mode_input_paused_until.load(std::memory_order_relaxed) ||
        (mode_hidden_buttons.load(std::memory_order_relaxed) & mode_held_buttons.load(std::memory_order_relaxed));
}
std::uint16_t gameplay_hidden_buttons() noexcept {
    const auto hidden = mode_hidden_buttons.load(std::memory_order_relaxed);
    return hidden && !native_menu_observation::known_open(GetTickCount64()) ? hidden : 0;
}
// BMX: the polled input's capture by category. ReSkate's own menus, prompts and countdowns take all
// of it; gameplay's captures (the free camera, a paused input, held buttons, the private pad's
// hidden buttons) and BMX's own riding and interaction captures stand aside while a game menu is
// known to be open.
input::BmxNativeCapture polled_capture() {
    const auto error = GetLastError();
    const bool open = native_menu_observation::known_open(GetTickCount64());
    const bool private_hidden = mode_hidden_buttons.load(std::memory_order_relaxed) && bmx_private_pad_reserved();
    const auto capture = overlay_input_access ? input::BmxNativeCapture::none : input::bmx_native_capture(false,
        trusted_polled_capture() || (!open && (gameplay_capture() || private_hidden)), false, false,
        bmx_input_capture_active() && !open, bmx_interaction_capture_active() && !open);
    SetLastError(error);
    return capture;
}
// BEGIN PRIVATE NATIVE BOARD INPUT BRIDGE
namespace bridge_policy = input::native_board_bridge;
struct PrivateBoardInputReport {
    std::uint64_t wall{},ordinal{};unsigned phase{};DWORD user{},before_packet{},after_packet{};
    bridge_policy::Pad before_pad{},after_pad{};std::uint32_t physics{};
    bool pulse_offer{},packet_translated{},terminal{},physics_observed{};
};
struct PrivateBoardReadinessCount {std::uint64_t count{},deferred{},first_ms{},last_ms{};};
struct PrivateBoardInputBridge {
    std::atomic<bool> bound{};
    native_input_source::PublishedAtomic<bool> requested{};
    SRWLOCK lock=SRWLOCK_INIT;
    bridge_policy::Pulse pulse;
    std::array<PrivateBoardReadinessCount,static_cast<unsigned>(bridge_policy::ReadinessReason::count)> readiness_counts{};
    bridge_policy::ReadinessReason last_readiness=bridge_policy::ReadinessReason::not_evaluated;
    const char* last_readiness_stage="not_evaluated";
    bool last_readiness_identity{},last_readiness_focused{},last_readiness_ready{},last_readiness_armable{};
    std::atomic<std::uint64_t> queue_lock_refusals{},queue_last_attempt_ms{};
    std::atomic<const char*> queue_issue{"not_requested"};
    bridge_policy::PacketContinuity packets;
    std::array<std::uintptr_t,6> owner{};
    static constexpr std::size_t pulse_report_capacity=128;
    // One extra reserved row records the first actual terminal return, even
    // when the pulse ledger itself filled. Later physical returns are counted
    // and the latest is retained; no unbounded full-session ledger is claimed.
    std::array<PrivateBoardInputReport,pulse_report_capacity+1> reports{};std::size_t count{};
    std::uint64_t translated_returns{},terminal_returns{};
    bool terminal_emitted{};PrivateBoardInputReport last_terminal{};
};
PrivateBoardInputBridge& private_board_input_bridge() {static PrivateBoardInputBridge value;return value;}
bool bridge_environment_one(const wchar_t* name) noexcept {
    wchar_t value[2]{};return GetEnvironmentVariableW(name,value,2)==1&&value[0]==L'1';
}
bool bridge_environment_exact(const wchar_t* name,std::wstring_view expected) noexcept {
    wchar_t value[32]{};const auto n=GetEnvironmentVariableW(name,value,32);
    return n<32&&std::wstring_view(value,n)==expected;
}
void bind_private_bmx_native_input_handoff() noexcept;
void bind_human_native_handoff() noexcept;
void bind_private_board_input_bridge() noexcept {
    bind_private_bmx_native_input_handoff();
    bind_human_native_handoff();
    auto& bridge=private_board_input_bridge();
    if(!bridge.bound.exchange(true,std::memory_order_acq_rel))
        bridge.requested.store(bridge_environment_one(L"RESKATE_BMX_NATIVE_BOARD_INPUT_BRIDGE"),std::memory_order_release);
}
struct BridgeReadiness {
    bool identity{},focused{},ready{},armable{},physics_available{};std::uint32_t physics{};
    std::array<std::uintptr_t,6> owner{};
    bridge_policy::ReadinessReason reason=bridge_policy::ReadinessReason::not_evaluated;
};
BridgeReadiness private_board_input_readiness(const std::array<std::uintptr_t,6>* expected=nullptr) noexcept {
    using Reason=bridge_policy::ReadinessReason;
    BridgeReadiness result;
    const auto fail=[&](Reason reason){result.reason=reason;return result;};
    auto& bridge=private_board_input_bridge();
    if(!bridge.requested.load(std::memory_order_acquire))return fail(Reason::bridge_not_latched);
    if(private_bmx_native_input_handoff_requested()||!bridge_environment_one(L"RESKATE_BMX_NATIVE_BOARD_INPUT_BRIDGE"))return fail(Reason::bridge_flag_changed);
    if(!bridge_environment_one(L"RESKATE_BMX_NATIVE_CHASSIS"))return fail(Reason::native_chassis_flag_changed);
    if(!bridge_environment_exact(L"RESKATE_BMX_LAUNCH_MODE",L"human-ride"))return fail(Reason::launch_mode_changed);
    const auto& overlay_state=state();const auto window=overlay_state.window.load(std::memory_order_relaxed);
    if(!window)return fail(Reason::window_unavailable);
    if(!overlay_state.started.load(std::memory_order_relaxed)||!overlay_state.input_attached.load(std::memory_order_relaxed)||
       overlay_state.stop.load(std::memory_order_relaxed)||overlay_state.failed.load(std::memory_order_relaxed))return fail(Reason::overlay_not_running);
    if(!game_window_foreground(window))return fail(Reason::foreground_lost);
    bool escape{};{OverlayInputAccess access;escape=(GetAsyncKeyState(VK_ESCAPE)&0x8000)!=0;}
    if(escape)return fail(Reason::escape_held);
    result.focused=true;
    namespace trace=bmx::board_handoff_trace;
    if(!trace::store.enabled.load(std::memory_order_acquire))return fail(Reason::trace_not_initialized);
    if(trace::store.mode!=trace::Mode::native_only)return fail(Reason::trace_not_native_only);
    if(trace::store.automated_native_board)return fail(Reason::trace_automated_control);
    if(!trace::store.deferred_native_board_arm)return fail(Reason::trace_deferred_arm_disabled);
    if(!trace::selected())return fail(Reason::trace_scope_revalidation_failed);
    if(trace::store.sealed.load(std::memory_order_acquire))return fail(Reason::trace_sealed);
    NoBailSkater skater;std::uintptr_t client{};
    // This existing nonblocking owner API conflates publication contention and
    // invalid ownership. Do NOT guess that its failure is safe to defer.
    if(!try_no_bail_skater(0,skater,client))return fail(Reason::owner_unavailable);
    bool protected_now{};NoBailSkater rechecked;
    if(!inspect_no_bail_owner(client,skater.entity,rechecked,protected_now))return fail(Reason::owner_validation_failed);
    if(protected_now)return fail(Reason::owner_protected);
    if(rechecked.base!=skater.base||rechecked.entity!=skater.entity||rechecked.core!=skater.core||
       rechecked.context!=skater.context||rechecked.rig!=skater.rig)return fail(Reason::owner_chain_changed);
    result.owner={skater.base,client,skater.entity,skater.core,skater.context,skater.rig};
    if(expected&&result.owner!=*expected)return fail(Reason::owner_changed);
    trace::ClientState sdk;bool armed{},lease_active{};
    {
        trace::TryGuard guard;if(!guard.held)return fail(Reason::trace_busy);
        sdk=trace::store.sdk;armed=trace::store.armed.load(std::memory_order_acquire);
        result.armable=!trace::store.ever_armed&&!trace::store.control_arm_requested.load(std::memory_order_acquire);
        if(armed){
            bool found{};
            for(auto n=trace::store.count;n;--n)if(trace::store.rows[n-1].kind==trace::Kind::client){
                const auto& row=trace::store.rows[n-1];const auto now=GetTickCount64();
                if(now<row.wall_ms)return fail(Reason::client_row_clock_future);
                if(now-row.wall_ms>250)return fail(Reason::client_row_stale);
                lease_active=row.lease.active;found=true;break;
            }
            if(!found)return fail(Reason::client_row_missing);
        }
    }
    const auto now=GetTickCount64();
    if(!sdk.sampled_ms)return fail(Reason::client_snapshot_missing);
    if(now<sdk.sampled_ms)return fail(Reason::client_snapshot_clock_future);
    if(now-sdk.sampled_ms>250)return fail(Reason::client_snapshot_stale);
    if(sdk.active||sdk.pending||sdk.stepping_off||sdk.board_pending||sdk.capture||sdk.parts||sdk.motion_updates||
       sdk.pose_updates||sdk.render_updates||sdk.board_hide_updates||sdk.chassis_allocations||sdk.chassis_mounts||lease_active)
        return fail(Reason::bmx_activity_or_lease);
    if(!sdk.gameplay)return fail(Reason::client_gameplay_false);
    if(!sdk.solo)return fail(Reason::client_not_solo);
    // Preserve a current canonical owner/protection and physics check AFTER
    // the copied observer/client gates, not merely the earlier retry screen.
    NoBailSkater final_owner;bool final_protected{};
    if(!inspect_no_bail_owner(client,skater.entity,final_owner,final_protected))return fail(Reason::owner_revalidation_failed);
    if(final_protected)return fail(Reason::owner_revalidation_protected);
    if(final_owner.base!=skater.base||final_owner.entity!=skater.entity||final_owner.core!=skater.core||
       final_owner.context!=skater.context||final_owner.rig!=skater.rig)return fail(Reason::owner_revalidation_changed);
    if(!memory::peek(skater.context+0x1414,result.physics))return fail(Reason::physics_unavailable);
    result.physics_available=true;
    result.identity=true;
    // SDK focus includes source availability; console capture deliberately
    // leaves that sample unavailable even with the game window foreground.
    // Treat it as a preparation readiness wait AFTER owner/physics identity.
    // Pulse::poll still aborts any lost readiness after its first offer.
    if(!sdk.focused)return fail(Reason::client_focus_false);
    if(!armed)return fail(Reason::waiting_observer_arm);
    if(sdk.menu)return fail(Reason::waiting_menu);
    if(!sdk.native_control_input_allowed)return fail(Reason::waiting_native_input);
    if(polled_capture()!=input::BmxNativeCapture::none)return fail(Reason::waiting_capture);
    result.ready=true;result.reason=Reason::ready;return result;
}
void note_private_board_readiness(PrivateBoardInputBridge& bridge,const BridgeReadiness& readiness,const char* stage) noexcept {
    const auto now=GetTickCount64();const auto index=static_cast<unsigned>(readiness.reason);
    auto& count=bridge.readiness_counts[index];if(!count.count)count.first_ms=now;
    ++count.count;count.last_ms=now;
    if(!bridge.pulse.begun&&bridge_policy::preparation_retryable(readiness.reason))++count.deferred;
    bridge.last_readiness=readiness.reason;bridge.last_readiness_stage=stage;
    bridge.last_readiness_identity=readiness.identity;bridge.last_readiness_focused=readiness.focused;
    bridge.last_readiness_ready=readiness.ready;bridge.last_readiness_armable=readiness.armable;
}
bool queue_private_native_board_input() noexcept {
    struct Preserve {DWORD value=GetLastError();~Preserve(){SetLastError(value);}} preserve;
    auto& bridge=private_board_input_bridge();
    bridge.queue_last_attempt_ms=GetTickCount64();
    if(!TryAcquireSRWLockExclusive(&bridge.lock)){++bridge.queue_lock_refusals;bridge.queue_issue="queue_lock_busy";return false;}
    bool accepted{};
    try {
        const auto readiness=private_board_input_readiness();
        note_private_board_readiness(bridge,readiness,"queue");
        bridge.queue_issue=bridge_policy::name(readiness.reason);
        // The console is intentionally still open. The passive observer arms
        // only after it closes; no scenario report is emitted while waiting.
        if(readiness.identity&&readiness.focused&&readiness.physics==504&&readiness.armable) {
            accepted=bridge.pulse.queue(GetTickCount64(),0); // Explicit private slot0 only.
            if(accepted){bridge.owner=readiness.owner;bridge.queue_issue="queued";}
            else bridge.queue_issue="one_shot_already_used_or_invalid_queue_time";
        }else if(readiness.identity&&readiness.focused)bridge.queue_issue=readiness.physics!=504?
            "queue_native_state_not_504":"queue_observer_already_armed_or_requested";
    }catch(...){bridge.queue_issue="queue_exception";}
    ReleaseSRWLockExclusive(&bridge.lock);return accepted;
}
void cancel_private_native_board_input() noexcept {
    auto& bridge=private_board_input_bridge();AcquireSRWLockExclusive(&bridge.lock);
    if(bridge.pulse.live())bridge.pulse.abort("explicit_cancel");
    ReleaseSRWLockExclusive(&bridge.lock);
}
bridge_policy::Pad private_board_pad(const XINPUT_GAMEPAD& p) noexcept {
    return {p.wButtons,p.bLeftTrigger,p.bRightTrigger,p.sThumbLX,p.sThumbLY,p.sThumbRX,p.sThumbRY};
}
void apply_private_native_board_input(bool outer,DWORD user,const XINPUT_GAMEPAD& raw,XINPUT_STATE* output) noexcept {
    if(!outer||!output||user!=0)return;
    auto& bridge=private_board_input_bridge();if(!bridge.requested.load(std::memory_order_acquire))return;
    struct Preserve {DWORD value=GetLastError();~Preserve(){SetLastError(value);}} preserve;
    // Never fail open for one poll and then resume Y: that would introduce an
    // unrecorded release/re-press. All opted-in slot0 returns share one ordering
    // point. Lock holders do not call XInput or acquire the game's UI model.
    AcquireSRWLockExclusive(&bridge.lock);
    const auto before_packet=output->dwPacketNumber;const auto before_pad=private_board_pad(output->Gamepad);
    bridge_policy::Result result;std::uint32_t physics{};bool physics_observed{};
    if(bridge.pulse.live()&&bridge.count>=bridge.pulse_report_capacity)
        bridge.pulse.abort("report_capacity_exhausted");
    if(bridge.pulse.live()) {
        const auto readiness=private_board_input_readiness(&bridge.owner);
        const bool quiet=(raw.wButtons&~0x0fu)==0&&raw.bLeftTrigger<=12&&raw.bRightTrigger<=12&&
            std::abs(int(raw.sThumbLX))<=1638&&std::abs(int(raw.sThumbLY))<=1638&&
            std::abs(int(raw.sThumbRX))<=1638&&std::abs(int(raw.sThumbRY))<=1638;
        note_private_board_readiness(bridge,readiness,bridge.pulse.begun?"transaction":"preparation");
        physics=readiness.physics;physics_observed=readiness.physics_available;
        result=bridge.pulse.poll(GetTickCount64(),user,readiness.identity,
            readiness.focused,readiness.ready,quiet,readiness.physics,
            bridge_policy::preparation_retryable(readiness.reason),bridge_policy::name(readiness.reason));
        if(result.rewrite) {
            // Keep every existing filter result, including D-pad. Never
            // forge a connected slot or change ReSkate's own bypass reads.
            auto& pad=output->Gamepad;
            pad.wButtons=static_cast<WORD>((pad.wButtons&~0x8000u)|(result.north?0x8000u:0));
        }
    }
    if(bridge.packets.active||result.rewrite) {
        const auto after_pad=private_board_pad(output->Gamepad);
        output->dwPacketNumber=bridge.packets.translate(before_packet,after_pad);
        const bool terminal=!bridge.pulse.live();
        const PrivateBoardInputReport report{GetTickCount64(),++bridge.translated_returns,
            static_cast<unsigned>(bridge.pulse.phase),user,before_packet,output->dwPacketNumber,
            before_pad,after_pad,physics,result.rewrite,true,terminal,physics_observed};
        if(result.rewrite)bridge.reports[bridge.count++]=report;
        if(terminal) {
            ++bridge.terminal_returns;bridge.last_terminal=report;
            if(!bridge.terminal_emitted) {
                bridge.reports[bridge.count++]=report;bridge.terminal_emitted=true;
            }
        }
    }
    ReleaseSRWLockExclusive(&bridge.lock);
}
std::string private_native_board_input_status() {
    auto& bridge=private_board_input_bridge();AcquireSRWLockShared(&bridge.lock);
    auto reports=bridge.reports;const auto count=bridge.count;const auto owner=bridge.owner;
    const auto pulse=bridge.pulse;const auto packets=bridge.packets;
    const auto translated_returns=bridge.translated_returns,terminal_returns=bridge.terminal_returns;
    const auto terminal_emitted=bridge.terminal_emitted;const auto last_terminal=bridge.last_terminal;
    const auto requested=bridge.requested.load(std::memory_order_acquire);
    const auto readiness_counts=bridge.readiness_counts;const auto last_readiness=bridge.last_readiness;
    const auto last_stage=bridge.last_readiness_stage;
    const auto last_identity=bridge.last_readiness_identity,last_focused=bridge.last_readiness_focused;
    const auto last_ready=bridge.last_readiness_ready,last_armable=bridge.last_readiness_armable;
    const auto queue_issue=bridge.queue_issue.load();const auto queue_lock_refusals=bridge.queue_lock_refusals.load();
    const auto queue_last_attempt_ms=bridge.queue_last_attempt_ms.load();
    ReleaseSRWLockShared(&bridge.lock);
    const auto pad_json=[](const bridge_policy::Pad& p){return Json::array({p.buttons,p.left_trigger,p.right_trigger,
        p.left_x,p.left_y,p.right_x,p.right_y});};
    const auto report_json=[&](const PrivateBoardInputReport& r){return Json{
        {"wall_ms",r.wall},{"ordinal",r.ordinal},{"phase",r.phase},{"xinput_slot",r.user},{"before_packet",r.before_packet},
        {"after_packet",r.after_packet},{"before_pad",pad_json(r.before_pad)},{"after_pad",pad_json(r.after_pad)},
        {"observed_physics",r.physics_observed?Json(r.physics):Json(nullptr)},
        {"pulse_offer",r.pulse_offer},{"packet_translated",r.packet_translated},
        {"terminal_physical_passthrough",r.terminal}};};
    Json rows=Json::array();for(std::size_t i=0;i<count;++i)rows.push_back(report_json(reports[i]));
    Json readiness=Json::array();for(unsigned i=0;i<readiness_counts.size();++i){const auto& r=readiness_counts[i];if(r.count)readiness.push_back(Json{
        {"reason",bridge_policy::name(static_cast<bridge_policy::ReadinessReason>(i))},{"count",r.count},
        {"preparation_retryable_observations",r.deferred},{"first_ms",r.first_ms},{"last_ms",r.last_ms}});}
    return Json{{"schema",3},{"event","bmx_private_native_board_input"},{"enabled_at_install",requested},
        {"phase",static_cast<unsigned>(pulse.phase)},{"issue",pulse.issue},{"owner",owner},
        {"queue_issue",queue_issue},{"queue_lock_refusals",queue_lock_refusals},{"queue_last_attempt_ms",queue_last_attempt_ms},
        {"last_readiness_reason",bridge_policy::name(last_readiness)},{"last_readiness_stage",last_stage},
        {"last_readiness_identity",last_identity},{"last_readiness_focused",last_focused},
        {"last_readiness_ready",last_ready},{"last_readiness_armable",last_armable},{"readiness_counts",std::move(readiness)},
        {"preparation_retry_policy","classified observer unavailable reads only, before first offer; original preparation deadline unchanged"},
        {"xinput_slot",0},{"scope","private_XInput_only_not_native_PlayStation_HID"},
        {"queued_ms",pulse.queued},{"started_ms",pulse.started},{"preparation_limit_ms",bridge_policy::preparation_ms},
        {"transaction_limit_ms",bridge_policy::transaction_ms},{"press_reports",pulse.press_reports},
        {"release_reports",pulse.release_reports},{"rows",std::move(rows)},
        {"packet_domain_persistent",packets.active},{"latest_packet",packets.packet},
        {"translated_returns",translated_returns},{"terminal_physical_returns",terminal_returns},
        {"terminal_report_emitted",terminal_emitted},{"last_terminal_return",terminal_emitted?report_json(last_terminal):Json(nullptr)},
        {"terminal_history_scope","first and latest retained; intervening returns counted, not fully recorded"},
        {"input_consumed",nullptr},{"native_quality",nullptr}}.dump();
}
// END PRIVATE NATIVE BOARD INPUT BRIDGE
#include "private_bmx_native_input_handoff.inl"
#include "human_bmx_native_handoff.inl"

bool block_polled_input() {
    const auto capture=polled_capture();
    return capture==input::BmxNativeCapture::all||capture==input::BmxNativeCapture::controls;
}
bool bmx_input_capture_active() noexcept {
    const auto& s = state();
    return input::bmx_capture_live(bmx_capture_until.load(std::memory_order_acquire), GetTickCount64(),
        s.started.load(std::memory_order_relaxed) && !s.stop.load(std::memory_order_relaxed) &&
        !s.failed.load(std::memory_order_relaxed));
}
bool bmx_interaction_capture_active() noexcept {
    const auto& s=state();
    return input::bmx_north_capture_live(bmx_interaction_until.load(std::memory_order_acquire),
        bmx_quick_switch_until.load(std::memory_order_acquire),GetTickCount64(),
        s.started.load(std::memory_order_relaxed)&&!s.stop.load(std::memory_order_relaxed)&&
        !s.failed.load(std::memory_order_relaxed));
}
bool block_polled_key(unsigned key) {
    return block_polled_input() && (key != VK_ESCAPE || !menu_controls_pass());
}

void note_input_record(const RAWINPUT& record) noexcept;
HeldInput& held_input() { static auto* value = new HeldInput; return *value; }

struct InputCaptureHooks {
    Hook hid_attributes, read_file, overlapped, overlapped_ex, completion, completion_ex, close_handle;
    struct HidRead { HANDLE file; void* buffer; DWORD capacity; PlayStationPad kind; };
    std::mutex hid_mutex;
    std::map<HANDLE, PlayStationPad> hid_devices;
    std::map<OVERLAPPED*, HidRead> hid_reads;
    Hook register_raw;
    Hook async_key, key, keyboard, raw_data, raw_buffer, capture, release_capture, cursor, show_cursor, physical_cursor, cursor_position;
    std::array<Hook, 5> xinput_state, xinput_extended, xinput_keystroke, xinput_capabilities;
    // Hooks other programs put in front of those, hooked in turn (keep_xinput_capture_first).
    static constexpr std::size_t front_slots = 8;
    std::array<Hook, front_slots> xinput_front;
    std::mutex front_mutex;
    Hook direct_create;
    std::array<Hook, 2> device_create;
    // Mouse/keyboard and A/W devices may have distinct implementations. Slots
    // describe callable addresses, not the CreateDevice interface index.
    static constexpr std::size_t device_slots = 8;
    std::array<Hook, device_slots> device_state, device_data, device_format;
    struct Format {
        DWORD size{}; bool keyboard{}; std::vector<DIOBJECTDATAFORMAT> objects;
        bool gamepad{};std::vector<DWORD> north_offsets;
    };
    std::mutex formats_mutex;
    std::map<void*, Format> formats;
};
InputCaptureHooks& input_hooks() { static auto* hooks = new InputCaptureHooks; return *hooks; }

BOOLEAN __stdcall captured_hid_attributes(HANDLE file, PHIDD_ATTRIBUTES attributes) {
    const auto result = original<decltype(&HidD_GetAttributes)>(input_hooks().hid_attributes)(file, attributes);
    const auto error = GetLastError();
    if (result && attributes) {
        const auto kind = playstation_pad(attributes->VendorID, attributes->ProductID);
        if (kind != PlayStationPad::none) {
            std::lock_guard lock(input_hooks().hid_mutex);
            input_hooks().hid_devices[file] = kind;
        }
    }
    SetLastError(error);
    return result;
}
native_input_source::PublishedAtomic<dingosdk::overlay::GamepadFilter>& gamepad_filter() {
    static native_input_source::PublishedAtomic<dingosdk::overlay::GamepadFilter> value{};
    return value;
}
void neutral_hid(const InputCaptureHooks::HidRead& read, DWORD size) {
    const auto capture=polled_capture();
    const bool menu=suppress_challenge_menu();
    if ((capture==input::BmxNativeCapture::none&&!menu) || !read.buffer || size > read.capacity) return;
    auto* bytes = static_cast<std::uint8_t*>(read.buffer);
    // USB or Bluetooth decides where the buttons are in a report with id 1. It is the device's
    // report length that tells them apart, and Windows pads every read to that length, so it
    // is how many bytes were read: not how large a buffer the game happens to read into. A
    // game reading a USB DualSense into a larger buffer had its d-pad byte written as "up"
    // here, and placed a session marker whenever a menu took the input. (Nothing is asked of
    // the game's handle for this: 2.0.4 did, as the pad was first read.)
    const bool bluetooth = playstation_bluetooth(size);
    // The pad's own buttons are read before the BMX filter rewrites the report. The filter parses
    // the same report again and empties one it cannot parse, so that case is not passed on as it came.
    const auto physical = parse_playstation_report(read.kind, bluetooth, bytes, size);
    if(!input::bmx_filter_playstation_report(read.kind,bluetooth,bytes,size,capture)||!physical)return;
    // (Which layout a DualSense's report 0x01 has is told as the parser tells it, by what is in the
    // report: playstation_report.h dualsense_usb_layout.)
    const bool sense_full = read.kind == PlayStationPad::dualsense &&
        (bytes[0] == 0x31 || (bytes[0] == 1 && dualsense_usb_layout(bytes, size, bluetooth)));
    if(menu) {
        const unsigned offset=bytes[0]==0x31?2:bytes[0]==0x11?3:1;
        bytes[offset+(sense_full?8:5)]&=std::uint8_t{0xdf}; // Options/Start only.
    }
    // Options, the report's Start, stays as the pad has it while only gameplay or BMX input is kept
    // from the game (the bit the branch above clears for the challenge panel).
    if ((capture==input::BmxNativeCapture::all||capture==input::BmxNativeCapture::controls) && menu_controls_pass() &&
        (physical->buttons & input::menu_button)) {
        const unsigned offset=bytes[0]==0x31?2:bytes[0]==0x11?3:1;
        bytes[offset+(sense_full?8:5)]|=std::uint8_t{0x20};
    }
    refresh_playstation_bluetooth_crc(bytes, size);
    static std::atomic<bool> reported{};
    if (capture!=input::BmxNativeCapture::none && !reported.exchange(true)) logging::printf(logging::Level::info, logging::Channel::input,
        "Native PlayStation HID report neutralized; overlay retains its independent input stream. (%s over %s by its length, report 0x%02x "
        "of %lu bytes in the %s layout, the game's buffer %lu.)", read.kind == PlayStationPad::dualsense ? "DualSense" : "DualShock 4",
        bluetooth ? "Bluetooth" : "USB", bytes[0], size, sense_full ? "DualSense" : "DualShock 4", read.capacity);
}
// Raw HID uses a device handle, not the ReadFile enumeration handle. Only the
// already supported Sony report layouts may pass; unknown devices stay blocked.
enum class RawHidFilter { unrecognized, filtered, invalid };
RawHidFilter filter_bmx_raw_hid(RAWINPUT& raw,UINT available,input::BmxNativeCapture capture) noexcept {
    struct Error {DWORD value=GetLastError();~Error(){SetLastError(value);}} error;
    constexpr auto payload=offsetof(RAWINPUT,data)+offsetof(RAWHID,bRawData);
    if(raw.header.dwType!=RIM_TYPEHID||available<payload||raw.header.dwSize< payload||
       raw.header.dwSize>available||!raw.data.hid.dwSizeHid||raw.data.hid.dwSizeHid>547||
       !raw.data.hid.dwCount||raw.data.hid.dwCount>64||
       raw.data.hid.dwCount>(raw.header.dwSize-payload)/raw.data.hid.dwSizeHid)return RawHidFilter::invalid;
    RID_DEVICE_INFO info{};info.cbSize=sizeof(info);UINT size=sizeof(info);
    if(GetRawInputDeviceInfoW(raw.header.hDevice,RIDI_DEVICEINFO,&info,&size)==UINT(-1)||
       info.dwType!=RIM_TYPEHID||info.hid.usUsagePage!=1||info.hid.usUsage!=5||
       info.hid.dwVendorId>0xffff||info.hid.dwProductId>0xffff)return RawHidFilter::unrecognized;
    const auto kind=playstation_pad(static_cast<std::uint16_t>(info.hid.dwVendorId),static_cast<std::uint16_t>(info.hid.dwProductId));
    if(kind==PlayStationPad::none)return RawHidFilter::unrecognized;
    for(DWORD i=0;i<raw.data.hid.dwCount;++i)
        if(!input::bmx_filter_playstation_report(kind,playstation_bluetooth(raw.data.hid.dwSizeHid),
            raw.data.hid.bRawData+i*raw.data.hid.dwSizeHid,raw.data.hid.dwSizeHid,capture))return RawHidFilter::invalid;
    return RawHidFilter::filtered;
}
bool bmx_dpad_raw_message(HRAWINPUT handle) noexcept {
    const auto error=GetLastError();
    const auto permitted=[&] {
        if(polled_capture()!=input::BmxNativeCapture::controls)return false;
        alignas(RAWINPUT) std::array<std::byte,4096> bytes{};UINT size=static_cast<UINT>(bytes.size());
        UINT got{};
        {OverlayInputAccess access;got=GetRawInputData(handle,RID_INPUT,bytes.data(),&size,sizeof(RAWINPUTHEADER));}
        if(got==UINT(-1)||got>bytes.size()||got<sizeof(RAWINPUTHEADER))return false;
        return filter_bmx_raw_hid(*reinterpret_cast<RAWINPUT*>(bytes.data()),got,input::BmxNativeCapture::controls)==RawHidFilter::filtered;
    }();
    SetLastError(error);return permitted;
}
void dark_pop_hide_hat(std::uint8_t& byte) noexcept;
// Dark Pop: the hat nibble of a PlayStation report the game read, hidden the same way as the XInput D-pad.
void hide_hid_dpad(const InputCaptureHooks::HidRead& read, DWORD size) {
    if (overlay_input_access || bmx_input_capture_active() || bmx_interaction_capture_active() ||
        !read.buffer || size > read.capacity || read.kind == PlayStationPad::none) return;
    if (native_menu_observation::known_open(GetTickCount64())) return; // the game's menu has the D-pad
    auto* bytes = static_cast<std::uint8_t*>(read.buffer);
    const bool bluetooth = playstation_bluetooth(size);
    if (!parse_playstation_report(read.kind, bluetooth, bytes, size)) return;
    const bool sense_full = read.kind == PlayStationPad::dualsense &&
        (bytes[0] == 0x31 || (bytes[0] == 1 && dualsense_usb_layout(bytes, size, bluetooth)));
    const unsigned offset = bytes[0] == 0x31 ? 2 : bytes[0] == 0x11 ? 3 : 1;
    auto* data = bytes + offset;
    auto& hat = data[sense_full ? 7 : 4];
    const auto before = hat;
    dark_pop_hide_hat(hat);
    if (hat == before) return;
    refresh_playstation_bluetooth_crc(bytes, size);
}
// The buttons a plugin keeps from the game (reskate.input.game_buttons, hide_game_buttons): let go in a
// native PlayStation report the game read too, as they are in its XInput reads. Without this a
// DualShock 4 or DualSense read natively still reached the game with them (D-pad right opened Quick
// Drop while the Filmer had it).
void hide_hid_buttons(const InputCaptureHooks::HidRead& read, DWORD size) {
    const auto hidden = gameplay_hidden_buttons();
    if (!hidden || overlay_input_access || !read.buffer || size > read.capacity || read.kind == PlayStationPad::none) return;
    // A playing script's presses (the room walk's) pass, as they do on XInput, where the scripted pad is answered first.
    if (stand_in_connected()) return;
    (void)hide_playstation_buttons(read.kind, playstation_bluetooth(size), static_cast<std::uint8_t*>(read.buffer), size, hidden);
}
// The gamepad filter (DingoSDKOverlaySetGamepadFilter) on the game's own native PlayStation
// reads, as filter_pad applies it to XInput: a DualShock 4 or DualSense read without Steam Input
// never goes through XInput. The report is parsed into XInput's layout, filtered, and what the
// filter changed (triggers, left stick X) is written back in the report's own layout.
inline constexpr unsigned hid_filter_slot = 3; // the filter's pad slot for native PlayStation pads
// Input replacements have lower priority than every menu/camera capture. A menu observation
// discards the lease, so returning to play always needs a fresh publication from the plugin.
bool output_allowed() noexcept {
    DWORD process{};
    const auto window = GetForegroundWindow();
    return window && GetWindowThreadProcessId(window, &process) && process == GetCurrentProcessId() &&
        !native_menu_observation::known_open(GetTickCount64()) &&
        !block_polled_input() && !owns_menu_cursor(state()) && multiplayer::native_throwdown_gameplay_input_allowed();
}
void replace_pad(unsigned controller, dingosdk::overlay::GamepadValues& pad) noexcept {
    if (overlay_input_access) return;
    const auto saved_error = GetLastError();
    const auto output = native_input_source::read_pad_output(controller, GetTickCount64(), output_allowed());
    SetLastError(saved_error);
    if (output) pad = {input::preserve_menu_button(pad.buttons, output->buttons), output->left_trigger, output->right_trigger,
        output->left_x, output->left_y, output->right_x, output->right_y};
}
void filter_hid(const InputCaptureHooks::HidRead& read, DWORD size) noexcept {
    const auto filter = gamepad_filter().load(std::memory_order_acquire);
    if (overlay_input_access || !read.buffer || !size || size > read.capacity) return;
    auto* bytes = static_cast<std::uint8_t*>(read.buffer);
    const bool bluetooth = playstation_bluetooth(size);
    const auto parsed = parse_playstation_report(read.kind, bluetooth, bytes, size);
    if (!parsed) return;
    const dingosdk::overlay::GamepadValues before{parsed->buttons, parsed->left_trigger, parsed->right_trigger,
        parsed->left_x, parsed->left_y, parsed->right_x, parsed->right_y};
    auto pad = before;
    // A plugin's replacement comes first, outside the bypass, so replace_pad still sees a game read.
    replace_pad(input::PadOutputs::playstation, pad);
    if (filter) {
        // A native extension can read XInput while filtering. Such reads are
        // SDK bypasses, not a second outer game poll or recursive filter call.
        OverlayInputAccess access;
        filter(hid_filter_slot, pad);
    }
    const PlayStationGamepad replacement{input::preserve_menu_button(before.buttons, pad.buttons),
        pad.left_trigger, pad.right_trigger, pad.left_x, pad.left_y, pad.right_x, pad.right_y};
    if (replace_playstation_report(read.kind, bluetooth, bytes, size, replacement)) refresh_playstation_bluetooth_crc(bytes, size);
}
// A finished native PlayStation read of the game's: neutral while a menu holds the input, else
// through the gamepad filter.
void handle_hid(const InputCaptureHooks::HidRead& read, DWORD size) noexcept {
    const auto capture=polled_capture();
    if(capture==input::BmxNativeCapture::none) {
        filter_hid(read,size);
        if(suppress_challenge_menu())neutral_hid(read,size);
        else {
            int stick{};
            SHORT value{};
            if (!overlay_input_access && read.buffer && size <= read.capacity && held_stick(stick, value)) {
                auto* bytes = static_cast<std::uint8_t*>(read.buffer);
                if (set_playstation_stick(read.kind, playstation_bluetooth(size), bytes, size, stick, value)) {
                    static std::atomic<bool> reported{};
                    if (!reported.exchange(true)) logging::write(logging::Level::info, logging::Channel::input,
                        "Menu preview stick hold reached a native PlayStation HID read.");
                }
            }
        }
    }
    else {
        // BMX's interaction capture still lets the filter and plugin replacements through. A menu
        // or camera that holds the input (block_polled_input) discards every plugin replacement,
        // so returning to play needs a fresh publication.
        if(capture==input::BmxNativeCapture::interaction)filter_hid(read,size);
        else (void)native_input_source::read_pad_output(input::PadOutputs::playstation,GetTickCount64(),false);
        neutral_hid(read,size);
    }
    // A scripted press (the character room's walk: RB from page to page) reaches a PlayStation pad the game reads itself too,
    // as it reaches XInput, ahead of any hold: such a player's game never polls XInput, so the walk's presses went nowhere and
    // the room did not open.
    WORD scripted{};
    if (!overlay_input_access && read.buffer && size <= read.capacity && scripted_buttons(scripted)) {
        auto* bytes = static_cast<std::uint8_t*>(read.buffer);
        const bool bluetooth = playstation_bluetooth(size);
        if (auto pad = parse_playstation_report(read.kind, bluetooth, bytes, size)) {
            pad->buttons = scripted;
            if (replace_playstation_report(read.kind, bluetooth, bytes, size, *pad)) refresh_playstation_bluetooth_crc(bytes, size);
            static std::atomic<bool> reported{};
            if (!reported.exchange(true)) logging::write(logging::Level::info, logging::Channel::input,
                "A scripted pad press reached a native PlayStation HID read.");
        }
    }
}
void complete_hid(OVERLAPPED* request, DWORD bytes, bool success, bool finished) {
    auto& h = input_hooks();
    InputCaptureHooks::HidRead read{};
    {
        std::lock_guard lock(h.hid_mutex);
        const auto found = h.hid_reads.find(request);
        if (found == h.hid_reads.end()) return;
        read = found->second;
        if (finished) h.hid_reads.erase(found);
    }
    if (success) handle_hid(read, bytes);
    if (success) hide_hid_dpad(read, bytes);
    if (success) hide_hid_buttons(read, bytes);
}
BOOL WINAPI captured_read_file(HANDLE file, LPVOID buffer, DWORD size, LPDWORD bytes, LPOVERLAPPED request) {
    auto& h = input_hooks();
    InputCaptureHooks::HidRead read{file, buffer, size, PlayStationPad::none};
    if (!overlay_input_access) {
        // Some readers inspect a temporary enumeration handle, then open a
        // second handle for reports. Identify that handle as well, by a read
        // the size of a Sony pad's reports: up to a DualShock 4's over
        // Bluetooth, which Windows pads to 547 bytes.
        bool known{};
        {
            std::lock_guard lock(h.hid_mutex);
            known = h.hid_devices.contains(file);
        }
        if (!known && size >= 10 && size <= dualshock4_bluetooth_read_length) {
            const auto error = GetLastError();
            HIDD_ATTRIBUTES attributes{sizeof(attributes)};
            const auto okay = original<decltype(&HidD_GetAttributes)>(h.hid_attributes)(file, &attributes);
            const auto kind = okay ? playstation_pad(attributes.VendorID, attributes.ProductID) : PlayStationPad::none;
            {
                std::lock_guard lock(h.hid_mutex);
                h.hid_devices[file] = kind;
            }
            SetLastError(error);
        }
        std::lock_guard lock(h.hid_mutex);
        const auto found = h.hid_devices.find(file);
        if (found != h.hid_devices.end() && found->second != PlayStationPad::none) {
            read.kind = found->second;
            if (request) h.hid_reads[request] = read;
        }
    }
    const auto result = original<decltype(&ReadFile)>(h.read_file)(file, buffer, size, bytes, request);
    const auto error = GetLastError();
    if (read.kind != PlayStationPad::none) {
        if (result) handle_hid(read, bytes ? *bytes : request ? static_cast<DWORD>(request->InternalHigh) : 0);
        if (!result && error != ERROR_IO_PENDING && request) complete_hid(request, 0, false, true);
    }
    SetLastError(error);
    return result;
}
BOOL WINAPI captured_overlapped(HANDLE file, LPOVERLAPPED request, LPDWORD bytes, BOOL wait) {
    const auto result = original<decltype(&GetOverlappedResult)>(input_hooks().overlapped)(file, request, bytes, wait);
    const auto error = GetLastError();
    complete_hid(request, result && bytes ? *bytes : 0, result != FALSE, result || error != ERROR_IO_INCOMPLETE);
    SetLastError(error); return result;
}
BOOL WINAPI captured_overlapped_ex(HANDLE file, LPOVERLAPPED request, LPDWORD bytes, DWORD timeout, BOOL alertable) {
    const auto result = original<decltype(&GetOverlappedResultEx)>(input_hooks().overlapped_ex)(file, request, bytes, timeout, alertable);
    const auto error = GetLastError();
    complete_hid(request, result && bytes ? *bytes : 0, result != FALSE,
        result || (error != ERROR_IO_INCOMPLETE && error != WAIT_TIMEOUT && error != WAIT_IO_COMPLETION));
    SetLastError(error); return result;
}
BOOL WINAPI captured_completion(HANDLE port, LPDWORD bytes, PULONG_PTR key, LPOVERLAPPED* request, DWORD timeout) {
    const auto result = original<decltype(&GetQueuedCompletionStatus)>(input_hooks().completion)(port, bytes, key, request, timeout);
    const auto error = GetLastError();
    if (request && *request) complete_hid(*request, result && bytes ? *bytes : 0, result != FALSE, true);
    SetLastError(error); return result;
}
BOOL WINAPI captured_completion_ex(HANDLE port, LPOVERLAPPED_ENTRY entries, ULONG count, PULONG removed, DWORD timeout, BOOL alertable) {
    const auto result = original<decltype(&GetQueuedCompletionStatusEx)>(input_hooks().completion_ex)(port, entries, count, removed, timeout, alertable);
    const auto error = GetLastError();
    if (result && entries && removed) for (ULONG i = 0; i < *removed; ++i)
        complete_hid(entries[i].lpOverlapped, entries[i].dwNumberOfBytesTransferred,
            static_cast<LONG>(entries[i].Internal) >= 0, true);
    SetLastError(error); return result;
}
BOOL WINAPI captured_close_handle(HANDLE file) {
    auto& h = input_hooks();
    {
        std::lock_guard lock(h.hid_mutex);
        if (h.hid_devices.erase(file))
            std::erase_if(h.hid_reads, [&](const auto& entry) { return entry.second.file == file; });
    }
    return original<decltype(&CloseHandle)>(h.close_handle)(file);
}

// Where the jump at an entry point goes, through any stubs on the way: the first address inside
// a module, and that module. Null when the entry point is not hooked (or cannot be read).
struct Landing { void* at{}; HMODULE module{}; };
Landing hook_landing(void* entry) {
    const auto self = GetCurrentProcess();
    const auto read = [&](const void* at, void* out, std::size_t size) {
        SIZE_T got{};
        return ReadProcessMemory(self, at, out, size, &got) && got == size;
    };
    auto* at = static_cast<std::uint8_t*>(entry);
    for (int hop = 0; hop < 8; ++hop) {
        std::uint8_t code[16]{};
        if (!read(at, code, sizeof(code))) return {};
        std::uint8_t* next{};
        if (code[0] == 0xe9) {
            std::int32_t offset; std::memcpy(&offset, code + 1, 4);
            next = at + 5 + offset;
        } else if (code[0] == 0xff && code[1] == 0x25) {
            std::int32_t offset; std::memcpy(&offset, code + 2, 4);
            if (!read(at + 6 + offset, &next, sizeof(next))) return {};
        } else if (code[0] == 0x48 && code[1] == 0xb8 && code[10] == 0xff && code[11] == 0xe0) {
            std::memcpy(&next, code + 2, 8);
        } else return {};
        at = next;
        HMODULE module{};
        if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                               reinterpret_cast<LPCWSTR>(at), &module) && module) return {at, module};
    }
    return {};
}
HMODULE module_of(const void* address) {
    HMODULE module{};
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCWSTR>(address), &module);
    return module;
}
std::string module_name(HMODULE module) {
    wchar_t path[MAX_PATH]{};
    GetModuleFileNameW(module, path, MAX_PATH);
    const wchar_t* name = path;
    for (const wchar_t* c = path; *c; ++c) if (*c == L'\\') name = c + 1;
    std::string text;
    for (; *name; ++name) text += static_cast<char>(*name);
    return text;
}
std::string xinput_entry_owners() {
    std::string text;
    const auto& h = input_hooks();
    const auto owner = [](void* entry) {
        const auto landing = hook_landing(entry);
        return landing.module ? module_name(landing.module) : std::string("not hooked");
    };
    constexpr std::array names{"xinput1_4", "xinput1_3", "xinput9_1_0", "xinput1_2", "xinput1_1"};
    for (std::size_t i = 0; i < names.size(); ++i) {
        if (h.xinput_state[i].target) text += (text.empty() ? "" : ", ") + std::string(names[i]) + " " + owner(h.xinput_state[i].target);
        if (h.xinput_extended[i].target) text += (text.empty() ? "" : ", ") + std::string(names[i]) + " (extended) " + owner(h.xinput_extended[i].target);
    }
    return text.empty() ? "none" : text;
}

// The game's own read only: not ReSkate's (overlay_input_access) and not an inner layer of a
// read already being answered (Steam's hook going on to XInput runs inside OverlayInputAccess).
void filter_pad(bool outer, DWORD user, XINPUT_STATE* output) noexcept {
    if (!outer || !output) return;
    const auto filter = gamepad_filter().load(std::memory_order_acquire);
    auto& g = output->Gamepad;
    dingosdk::overlay::GamepadValues pad{g.wButtons, g.bLeftTrigger, g.bRightTrigger, g.sThumbLX, g.sThumbLY, g.sThumbRX, g.sThumbRY};
    // A plugin's replacement comes first, outside the bypass, so replace_pad still sees a game read.
    replace_pad(static_cast<unsigned>(user), pad);
    if (filter) {
        // A native extension can read XInput while filtering. Such reads are
        // SDK bypasses, not a second outer game poll or recursive filter call.
        OverlayInputAccess access;
        filter(static_cast<unsigned>(user), pad);
    }
    g.wButtons = input::preserve_menu_button(g.wButtons, pad.buttons);
    g.bLeftTrigger = pad.left_trigger;
    g.bRightTrigger = pad.right_trigger;
    g.sThumbLX = pad.left_x;
    g.sThumbLY = pad.left_y;
    g.sThumbRX = pad.right_x;
    g.sThumbRY = pad.right_y;
    // Synthetic changes must be noticed even when the physical packet stays unchanged.
    // Keep physical packet numbers when no replacement is active.
    if (native_input_source::read_pad_output(static_cast<unsigned>(user), GetTickCount64(), true))
        output->dwPacketNumber = static_cast<DWORD>(GetTickCount64());
}
// Another program's hook on XInput that was put in front of the capture's own after it was
// installed (Steam's overlay does, for Steam Input, and answers the game with its own pad
// without going on to XInput): the capture then never sees the game's reads, and a menu that
// holds the game's input does not hold its controller. That hook's own function is hooked
// then, so the capture is in front of it again.
void game_pad_read(DWORD user, XINPUT_STATE* output) noexcept;
void note_xinput(DWORD user, const XINPUT_STATE& state) noexcept;
bool bmx_private_pad_reserved() noexcept {
    return bmx_input_capture_active() || bmx_interaction_capture_active() ||
        private_bmx_native_input_handoff_requested() || human_native_handoff_requested() ||
        private_board_input_bridge().requested.load(std::memory_order_acquire);
}
bool native_pad_authorship() noexcept;
std::uint64_t native_pad_deadline() noexcept;
bool input_pulse_available() noexcept {
    const auto& s = state();
    // Client readiness alone can return on the next tick after the overlay
    // detached or stopped. Its current lifetime must still admit publication.
    return s.started.load() && s.input_attached.load() && !s.stop.load() && !s.failed.load() &&
        s.window.load() && !s.selected_window_destroyed.load() &&
        !overlay_input_access && polled_capture() == input::BmxNativeCapture::none &&
        !mode_hidden_buttons.load(std::memory_order_relaxed) &&
        !mode_held_buttons.load(std::memory_order_relaxed) &&
        !mode_input_capture_active() && !suppress_challenge_menu() &&
        !bmx_private_pad_reserved() && !block_polled_input() && !overlay::interface_open() &&
        !gamepad_filter().load(std::memory_order_acquire) && !native_pad_authorship() &&
        !scripted_pad_active();
}

bool copy_xinput(const XINPUT_STATE* input, XINPUT_STATE& output) noexcept {
    __try { output = *input; return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}

// A menu or camera that holds the game's input (block_polled_input) discards every plugin pad
// replacement (pad_output.h), so returning to play needs a fresh publication from the plugin.
// BMX's interaction capture still lets replacements through filter_pad.
void discard_held_pad_outputs(input::BmxNativeCapture capture) noexcept {
    if (capture == input::BmxNativeCapture::all || capture == input::BmxNativeCapture::controls)
        (void)native_input_source::read_pad_output(0, GetTickCount64(), false);
}

// Both wrapper lanes share this derivation. Normal reports stay local until the
// shared finalizer commits them. The explicit legacy private branch keeps its
// live-buffer offers. Original calls and extension callbacks never hold the gate.
// sdk_written tells the source's capture finalizer that ReSkate itself wrote this
// report (a script's walk or the private lanes), so a capture leaves it as it is.
DWORD finish_game_pad(native_input_pulse::Poll& poll, bool outer, DWORD user,
    DWORD original_result, std::uint64_t original_ms, XINPUT_STATE* output, bool* sdk_written) noexcept {
    *sdk_written = false;
    XINPUT_STATE raw_state{};
    const bool original_output_known = original_result == ERROR_SUCCESS && output && copy_xinput(output, raw_state);
    const auto raw_pad = original_output_known ? raw_state.Gamepad : XINPUT_GAMEPAD{};
    const auto raw_packet = original_output_known ? raw_state.dwPacketNumber : 0;
    if (original_output_known) note_xinput(user, raw_state);
    note_private_bmx_original_xinput(user, original_result, original_output_known ? &raw_state : nullptr);
    note_human_native_original(outer, user, original_result, original_output_known ? &raw_state : nullptr);
    if (!outer) return original_result;
    // This poll's own reads retire a plugin's pad replacement that has expired or is no longer
    // allowed, and retiring one publishes. Do that before the stage's revision is read, so the
    // finalizer does not take this poll's own change for a foreign one and blank the report.
    (void)native_input_source::read_pad_output(static_cast<unsigned>(user), GetTickCount64(), output_allowed());

    auto capture = input::BmxNativeCapture::none;
    std::uint16_t hidden{};
    bool private_reserved{};
    std::uint64_t authored_deadline{};
    std::uint64_t staged_revision{};
    {
        // One consistent view of the flags and the revision they were read at. Nothing here
        // depends on owns(): a stubbed gate in the overlay tests never owns it.
        native_input_source::PublicationScope snapshot;
        capture = polled_capture();
        hidden = static_cast<std::uint16_t>(gameplay_hidden_buttons() |
            (suppress_challenge_menu() ? XINPUT_GAMEPAD_START : 0));
        private_reserved = bmx_private_pad_reserved();
        authored_deadline = native_pad_deadline();
        staged_revision = native_input_source::publication_revision();
    }
    // The game's menu control (Start/Options) still reaches it under a gameplay or BMX
    // capture, unless one of ReSkate's own menus or the challenge panel holds the input.
    const bool start_passes = (capture == input::BmxNativeCapture::all || capture == input::BmxNativeCapture::controls) &&
        menu_controls_pass();
    if (private_reserved) {
        // Existing private diagnostics record their own live-buffer offers.
        // Keep that ordering and their receipts intact; they never supply
        // generic source or capture authority, including a neutral release.
        if (original_output_known) {
            if (capture != input::BmxNativeCapture::none) {
                discard_held_pad_outputs(capture);
                if (capture == input::BmxNativeCapture::interaction) filter_pad(true, user, output);
                input::bmx_filter_native_pad(output->Gamepad, capture);
                if (start_passes) output->Gamepad.wButtons |= static_cast<WORD>(raw_pad.wButtons & input::menu_button);
            } else game_pad_read(user, output);
            if (hidden) output->Gamepad.wButtons &= static_cast<WORD>(~hidden);
            output->dwPacketNumber ^= input::bmx_native_packet_tag(capture, hidden);
            apply_private_native_board_input(true, user, raw_pad, output);
            apply_private_bmx_native_input_handoff(true, user, raw_packet, raw_pad, output);
            apply_human_native_handoff(true, user, raw_packet, raw_pad, output);
        }
        native_input_pulse::finish_private(poll, outer, user, original_result,
            original_ms, raw_packet, raw_pad, original_result, output, original_output_known);
        // The private lanes wrote this report; a source capture must not replace it.
        *sdk_written = true;
        return original_result;
    }
    XINPUT_STATE candidate = raw_state;
    const bool scripted = output && !private_reserved && scripted_pad(user, candidate, sdk_written);
    // A scripted report is not built from the flags read at the snapshot, so it does not
    // fall back to a stale stage: any publication up to here, the script's own included,
    // is taken in. A change after this point still yields the neutral fallback.
    if (scripted) staged_revision = native_input_source::publication_revision();
    const auto returned_result = scripted ? ERROR_SUCCESS : original_result;
    if (!scripted && original_output_known) {
        if (capture != input::BmxNativeCapture::none) {
            discard_held_pad_outputs(capture);
            if (capture == input::BmxNativeCapture::interaction) filter_pad(true, user, &candidate);
            input::bmx_filter_native_pad(candidate.Gamepad, capture);
            if (start_passes) candidate.Gamepad.wButtons |= static_cast<WORD>(raw_pad.wButtons & input::menu_button);
        } else game_pad_read(user, &candidate);
        if (hidden) candidate.Gamepad.wButtons &= static_cast<WORD>(~hidden);
        candidate.dwPacketNumber ^= input::bmx_native_packet_tag(capture, hidden);
    }
    native_input_pulse::prepare_finish(poll);
    native_input_source::PublicationScope publication;
    // A deadline can elapse without another script call to change the revision.
    // Expired scripted success uses the same bounded stale-stage fallback.
    if (scripted && !scripted_pad_active()) staged_revision = 0;
    if (authored_deadline && GetTickCount64() >= authored_deadline) staged_revision = 0;
    // If a setter changed during staging, the finalizer selects one neutral
    // report on original success, or preserves the original transport failure.
    return native_input_pulse::finish_staged(poll, publication, outer, user,
        original_result, original_ms, raw_packet, raw_pad, returned_result, candidate,
        staged_revision, output, !scripted && input_pulse_available(), original_output_known);
}

namespace {
input_lease::Pad passive_pad(const XINPUT_GAMEPAD& pad) noexcept {
    return {pad.wButtons, pad.bLeftTrigger, pad.bRightTrigger,
        pad.sThumbLX, pad.sThumbLY, pad.sThumbRX, pad.sThumbRY};
}
bool capture_publish(void* destination, std::uint32_t packet, const input_lease::Pad& pad) noexcept {
    if (!destination) return false;
    const XINPUT_STATE value{packet, {pad.buttons, pad.left_trigger, pad.right_trigger,
        pad.left_x, pad.left_y, pad.right_x, pad.right_y}};
    __try { *static_cast<XINPUT_STATE*>(destination) = value; return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
#if defined(DINGOSDK_INPUT_SOURCE_TEST)
std::atomic<unsigned> passive_copy_calls{};
#endif
bool passive_copy(const XINPUT_STATE* source, XINPUT_STATE& target) noexcept {
#if defined(DINGOSDK_INPUT_SOURCE_TEST)
    passive_copy_calls.fetch_add(1, std::memory_order_relaxed);
#endif
    if (!source) return false;
    __try { target = *source; return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
}
template<std::size_t I>
DWORD WINAPI captured_front(DWORD user, XINPUT_STATE* output) {
    const auto entry_error = GetLastError();
    const bool outer = overlay_input_access == 0;
    native_input_pulse::Poll pulse_poll;
    native_input_pulse::begin(outer, user, pulse_poll);
    native_input_source::Poll passive_poll;
    native_input_source::begin(outer, user, passive_poll);
    note_prompt_read(prompt_xinput);
    DWORD result;
    { // It may go on to XInput's own entry point, which is hooked as well.
        OverlayInputAccess access;
        SetLastError(entry_error);
        result = original<DWORD(WINAPI*)(DWORD, XINPUT_STATE*)>(input_hooks().xinput_front[I])(user, output);
    }
    const auto original_error = GetLastError();
    const auto original_ms = GetTickCount64();
    XINPUT_STATE raw{};
    const bool raw_known = passive_poll.observed() && result == ERROR_SUCCESS && passive_copy(output, raw);
    const auto staged_revision = passive_poll.observed() ? native_input_source::publication_revision() : 0;
    bool sdk_written{};
    // finish_game_pad also discards plugin pad replacements while a menu holds the input.
    const auto returned_result = finish_game_pad(pulse_poll, outer, user, result, original_ms, output, &sdk_written);
    XINPUT_STATE returned{};
    const bool returned_known = passive_poll.observed() && returned_result == ERROR_SUCCESS && passive_copy(output, returned);
    const auto published_result = native_input_source::finish_capture(passive_poll, result, raw_known,
        raw.dwPacketNumber, passive_pad(raw.Gamepad), returned_result, returned_known,
        returned.dwPacketNumber, passive_pad(returned.Gamepad), staged_revision, output, &capture_publish, sdk_written);
    SetLastError(original_error);
    return published_result;
}
void keep_xinput_capture_first() {
    auto& h = input_hooks();
    static const HMODULE self = module_of(&keep_xinput_capture_first);
    const auto detours = []<std::size_t... I>(std::index_sequence<I...>) {
        return std::array{reinterpret_cast<void*>(captured_front<I>)...};
    }(std::make_index_sequence<InputCaptureHooks::front_slots>{});
    std::lock_guard lock(h.front_mutex);
    const auto guard = [&](void* entry) {
        if (!entry) return;
        const auto landing = hook_landing(entry);
        // Not hooked over, the capture's own, or a jump inside XInput itself.
        if (!landing.at || landing.module == self || landing.module == module_of(entry)) return;
        for (const auto& hook : h.xinput_front) if (hook.target == landing.at) return;
        for (std::size_t slot = 0; slot < h.xinput_front.size(); ++slot) {
            if (h.xinput_front[slot].target) continue;
            const bool okay = install(h.xinput_front[slot], landing.at, detours[slot]);
            logging::printf(okay ? logging::Level::info : logging::Level::warning, logging::Channel::input,
                okay ? "XInput is answered by %s ahead of ReSkate: its reads are now held with the rest of the game's input."
                     : "XInput is answered by %s ahead of ReSkate, and that could not be hooked: a controller may reach the game behind a menu.",
                module_name(landing.module).c_str());
            return;
        }
    };
    for (std::size_t i = 0; i < h.xinput_state.size(); ++i) guard(h.xinput_state[i].target), guard(h.xinput_extended[i].target);
}
SHORT WINAPI captured_async_key(int key) {
    const auto value = original<SHORT(WINAPI*)(int)>(input_hooks().async_key)(key);
    return block_polled_key(static_cast<unsigned>(key)) || challenge_menu_key(key) || key_hidden(static_cast<unsigned>(key)) ? 0 : value;
}
SHORT WINAPI captured_key(int key) {
    const auto value = original<SHORT(WINAPI*)(int)>(input_hooks().key)(key);
    return block_polled_key(static_cast<unsigned>(key)) || challenge_menu_key(key) || key_hidden(static_cast<unsigned>(key)) ? 0 : value;
}
BOOL WINAPI captured_keyboard(PBYTE keys) {
    const auto result = original<BOOL(WINAPI*)(PBYTE)>(input_hooks().keyboard)(keys);
    if (result && keys && block_polled_input()) {
        const auto escape = keys[VK_ESCAPE];
        std::memset(keys, 0, 256);
        if (menu_controls_pass()) keys[VK_ESCAPE] = escape;
    }
    else if(result && keys && challenge_menu_key(VK_ESCAPE))keys[VK_ESCAPE]=0;
    if (result && keys)
        for (unsigned key = 0; key < 256; ++key)
            if (key_hidden(key)) keys[key] = 0;
    return result;
}
UINT WINAPI captured_raw_data(HRAWINPUT input, UINT command, LPVOID data, PUINT size, UINT header_size) {
    const auto result = original<UINT(WINAPI*)(HRAWINPUT, UINT, LPVOID, PUINT, UINT)>(
        input_hooks().raw_data)(input, command, data, size, header_size);
    if (result != UINT(-1) && data && command == RID_INPUT && !overlay_input_access && input != noted_raw_input &&
        result >= offsetof(RAWINPUT, data) + sizeof(RAWMOUSE) &&
        static_cast<RAWINPUT*>(data)->header.dwType == RIM_TYPEMOUSE)
        note_raw_mouse_packet(static_cast<RAWINPUT*>(data)->data.mouse);
    if (result != UINT(-1) && data && command == RID_INPUT && !overlay_input_access &&
        result >= offsetof(RAWINPUT, data) + sizeof(RAWKEYBOARD))
        note_input_record(*static_cast<RAWINPUT*>(data));
    if (result != UINT(-1) && data && command == RID_INPUT && result >= sizeof(RAWINPUTHEADER)) {
        auto* raw = static_cast<RAWINPUT*>(data);
        const bool mouse = raw->header.dwType == RIM_TYPEMOUSE && result >= offsetof(RAWINPUT, data) + sizeof(RAWMOUSE);
        const bool keyboard =
            raw->header.dwType == RIM_TYPEKEYBOARD && result >= offsetof(RAWINPUT, data) + sizeof(RAWKEYBOARD);
        const auto capture=polled_capture();
        if (mouse) hide_mouse_presses(raw->data.mouse);
        // (A hidden key, and the held pointer's movement: the read fails, as for a packet that is gone.
        // Handed over as an empty keyboard packet, as it was, it still told Skate the keyboard was in use.)
        // (Asked once a packet: hidden_press keeps count of which presses the game has had.)
        const bool hidden_key = keyboard && hidden_press(raw->data.keyboard);
        if (!block_polled_input() && ((hidden_key && !challenge_menu_key(raw->data.keyboard.VKey)) ||
                                      (mouse && held_mouse_packet(raw->data.mouse)))) {
            std::memset(data, 0, result);
            return UINT(-1);
        }
        if(keyboard && (challenge_menu_key(raw->data.keyboard.VKey) || hidden_key)) {
            raw->data.keyboard={};raw->data.keyboard.VKey=255;
            raw->data.keyboard.Flags=RI_KEY_BREAK;raw->data.keyboard.Message=WM_KEYUP;
        } else if (capture==input::BmxNativeCapture::none||
            (capture==input::BmxNativeCapture::interaction&&(mouse||keyboard))||
            (keyboard && raw->data.keyboard.VKey == VK_ESCAPE && menu_controls_pass())) {
            if ((mouse || keyboard) && !overlay_input_access) held_input().seen(*raw);
        } else if(capture==input::BmxNativeCapture::interaction) {
            if(raw->header.dwType==RIM_TYPEHID&&result>=offsetof(RAWINPUT,data)+8&&
                filter_bmx_raw_hid(*raw,result,capture)==RawHidFilter::invalid)raw->data.hid.dwCount=0;
        } else if ((mouse || keyboard) && held_input().release_only(*raw)) {
            // A key or button the game holds still comes up; presses stay blocked.
        } else if (mouse)
            raw->data.mouse = {};
        else if (keyboard) {
            raw->data.keyboard = {};
            raw->data.keyboard.VKey = 255; // documented discard packet; never synthesize a key press
            raw->data.keyboard.Flags = RI_KEY_BREAK;
            raw->data.keyboard.Message = WM_KEYUP;
        } else if (raw->header.dwType == RIM_TYPEHID && result >= offsetof(RAWINPUT, data) + 8) {
            if(capture!=input::BmxNativeCapture::controls||
                filter_bmx_raw_hid(*raw,result,capture)!=RawHidFilter::filtered)raw->data.hid.dwCount=0;
        }
    }
    return result;
}
// The latest keyboard and mouse input the game read, with the device it came from, for the
// log line when the game switches to mouse and keyboard: which input made it switch. Raw
// input injected by software (SendInput: Steam Input's desktop layout, macro tools) carries
// no device handle.
struct LastInput {
    std::atomic<ULONGLONG> key_at{}, mouse_at{}, message_at{};
    std::atomic<std::uint32_t> key{}; // virtual key | make code << 16
    std::atomic<std::int32_t> mouse_x{}, mouse_y{};
    std::atomic<std::uint32_t> mouse_buttons{};
    std::atomic<HANDLE> key_device{}, mouse_device{};
    std::atomic<std::uint32_t> message{}, message_key{}; // the game window's last input message
};
LastInput& last_input() { static auto* value = new LastInput; return *value; }
std::atomic<ULONGLONG> controls_at{};
namespace {
struct PadSeen {
    bool known{};
    std::uint32_t buttons{};
    std::array<float, 6> axes{};
};
}
void note_controls() noexcept { controls_at.store(GetTickCount64(), std::memory_order_relaxed); }
// A controller counts as worked when a button changes, or a stick or trigger moves an eighth of
// its travel from where it was last worked: one left resting off centre, or a little noise, does not.
void note_pad(std::size_t slot, std::uint32_t buttons, const std::array<float, 6>& axes) noexcept {
    static std::mutex mutex;
    static std::array<PadSeen, 6> seen{};
    if (slot >= seen.size()) return;
    bool moved{};
    {
        // Activity observation is best-effort; a native input read must not wait for it.
        std::unique_lock lock(mutex, std::try_to_lock);
        if (!lock.owns_lock()) return;
        auto& was = seen[slot];
        moved = was.known && was.buttons != buttons;
        for (std::size_t i = 0; i < axes.size() && was.known; ++i) moved = moved || std::abs(axes[i] - was.axes[i]) > 0.125f;
        if (!was.known || moved) was = {true, buttons, axes};
    }
    if (moved) note_controls();
}
void note_xinput(DWORD user, const XINPUT_STATE& state) noexcept {
    const auto& g = state.Gamepad;
    const auto stick = [](SHORT v) { return static_cast<float>(v) / 32768.0f; };
    note_pad(user, g.wButtons, {stick(g.sThumbLX), stick(g.sThumbLY), stick(g.sThumbRX), stick(g.sThumbRY),
                                g.bLeftTrigger / 255.0f, g.bRightTrigger / 255.0f});
}
void note_input_record(const RAWINPUT& record) noexcept {
    auto& last = last_input();
    if (record.header.dwType == RIM_TYPEKEYBOARD) {
        note_controls();
        last.key.store(record.data.keyboard.VKey | (std::uint32_t{record.data.keyboard.MakeCode} << 16),
                       std::memory_order_relaxed);
        last.key_device.store(record.header.hDevice, std::memory_order_relaxed);
        last.key_at.store(GetTickCount64(), std::memory_order_relaxed);
    } else if (record.header.dwType == RIM_TYPEMOUSE &&
               (record.data.mouse.lLastX || record.data.mouse.lLastY || record.data.mouse.usButtonFlags)) {
        last.mouse_x.store(record.data.mouse.lLastX, std::memory_order_relaxed);
        last.mouse_y.store(record.data.mouse.lLastY, std::memory_order_relaxed);
        last.mouse_buttons.store(record.data.mouse.usButtonFlags, std::memory_order_relaxed);
        last.mouse_device.store(record.header.hDevice, std::memory_order_relaxed);
        last.mouse_at.store(GetTickCount64(), std::memory_order_relaxed);
        note_controls();
        if ((record.data.mouse.usButtonFlags & RI_MOUSE_WHEEL) &&
            GetTickCount64() < mode_input_paused_until.load(std::memory_order_relaxed))
            mode_mouse_wheel.fetch_add(static_cast<SHORT>(record.data.mouse.usButtonData) / WHEEL_DELTA, std::memory_order_relaxed);
    }
}
std::string input_device_name(HANDLE device) {
    if (!device) return "no device (injected by software)";
    std::array<wchar_t, 256> name{};
    UINT size = static_cast<UINT>(name.size());
    if (GetRawInputDeviceInfoW(device, RIDI_DEVICENAME, name.data(), &size) == UINT(-1)) return "an unknown device";
    std::string text;
    for (const wchar_t* c = name.data(); *c && text.size() < 120; ++c) text.push_back(*c < 128 ? static_cast<char>(*c) : '?');
    return text;
}
void note_input_message(UINT message, WPARAM wp) noexcept {
    auto& last = last_input();
    last.message.store(message, std::memory_order_relaxed);
    last.message_key.store(static_cast<std::uint32_t>(wp), std::memory_order_relaxed);
    last.message_at.store(GetTickCount64(), std::memory_order_relaxed);
    // (Windows sends a mouse move message without the mouse moving, as a window comes or goes under it.)
    if (message != WM_MOUSEMOVE) note_controls();
}
// What the game last read from the keyboard and mouse, within the 3 s before now.
std::string recent_input() {
    auto& last = last_input();
    const auto now = GetTickCount64();
    std::string text;
    const auto age = [&](ULONGLONG at) { return std::to_string(now - at) + " ms before"; };
    if (const auto at = last.key_at.load(); at && now - at <= 3000) {
        const auto key = last.key.load();
        text += std::format("key 0x{:02x} (scan 0x{:02x}) from {}, {}", key & 0xffff, key >> 16,
                            input_device_name(last.key_device.load()), age(at));
    }
    if (const auto at = last.mouse_at.load(); at && now - at <= 3000) {
        if (!text.empty()) text += "; ";
        text += std::format("mouse move ({}, {}) buttons 0x{:x} from {}, {}", last.mouse_x.load(), last.mouse_y.load(),
                            last.mouse_buttons.load(), input_device_name(last.mouse_device.load()), age(at));
    }
    if (const auto at = last.message_at.load(); at && now - at <= 3000) {
        if (!text.empty()) text += "; ";
        text += std::format("window message 0x{:x} ({:#x}), {}", last.message.load(), last.message_key.load(), age(at));
    }
    return text.empty() ? "no keyboard or mouse input in the 3 s before" : text;
}
UINT WINAPI captured_raw_buffer(PRAWINPUT data, PUINT size, UINT header_size) {
    // Calling the API drains queued input. While the overlay owns input the game gets only the
    // releases of keys and buttons it holds (HeldInput), so nothing pressed in the menu or chat
    // replays when it closes and nothing pressed before it stays stuck.
    const auto result = original<UINT(WINAPI*)(PRAWINPUT, PUINT, UINT)>(
        input_hooks().raw_buffer)(data, size, header_size);
    const auto capture = result != UINT(-1) && data ? polled_capture() : input::BmxNativeCapture::none;
    note_prompt_read(prompt_raw);
    if (result != UINT(-1) && data && header_size == sizeof(RAWINPUTHEADER)) {
        // Skate drains its mouse here; read the packets on the way past.
        // NEXTRAWINPUTBLOCK: records are 8-byte aligned on x64.
        const auto align = [](std::uintptr_t at) { return (at + 7) & ~std::uintptr_t{7}; };
        auto* record = data;
        auto write = reinterpret_cast<std::uintptr_t>(data);
        UINT kept{};
        for (UINT i = 0; i < result && record; ++i) {
            const auto bytes = record->header.dwSize;
            const auto next = align(reinterpret_cast<std::uintptr_t>(record) + bytes);
            if (record->header.dwType == RIM_TYPEMOUSE) note_raw_mouse_packet(record->data.mouse);
            note_input_record(*record);
            const bool mouse = record->header.dwType == RIM_TYPEMOUSE && bytes >= offsetof(RAWINPUT, data) + sizeof(RAWMOUSE);
            const bool keyboard =
                record->header.dwType == RIM_TYPEKEYBOARD && bytes >= offsetof(RAWINPUT, data) + sizeof(RAWKEYBOARD);
            if (mouse) hide_mouse_presses(record->data.mouse);
            // (A hidden key, and the held pointer's movement, are taken out of the buffer: see held_mouse_packet.)
            // (Asked once a packet: hidden_press keeps count of which presses the game has had.)
            const bool hidden_key = keyboard && hidden_press(record->data.keyboard);
            const bool withheld = (capture==input::BmxNativeCapture::none || capture==input::BmxNativeCapture::interaction) &&
                ((hidden_key && !challenge_menu_key(record->data.keyboard.VKey)) || (mouse && held_mouse_packet(record->data.mouse)));
            if(!withheld && keyboard && (challenge_menu_key(record->data.keyboard.VKey) || hidden_key)) {
                record->data.keyboard={};record->data.keyboard.VKey=255;
                record->data.keyboard.Flags=RI_KEY_BREAK;record->data.keyboard.Message=WM_KEYUP;
            }
            if(capture==input::BmxNativeCapture::interaction) {
                if (!withheld) {
                    if((mouse||keyboard)&&!overlay_input_access)held_input().seen(*record);
                    if(record->header.dwType!=RIM_TYPEHID||
                        filter_bmx_raw_hid(*record,bytes,capture)!=RawHidFilter::invalid) {
                        if(write!=reinterpret_cast<std::uintptr_t>(record))std::memmove(reinterpret_cast<void*>(write),record,bytes);
                        write=align(write+bytes);++kept;
                    }
                }
            } else if (capture==input::BmxNativeCapture::none) {
                if (!withheld) {
                    if ((mouse || keyboard) && !overlay_input_access) held_input().seen(*record);
                    if (write != reinterpret_cast<std::uintptr_t>(record))
                        std::memmove(reinterpret_cast<void*>(write), record, bytes);
                    write = align(write + bytes);
                    ++kept;
                }
            } else if (const bool escape = keyboard && record->data.keyboard.VKey == VK_ESCAPE && menu_controls_pass();
                       escape || ((mouse || keyboard) && held_input().release_only(*record))) {
                // Escape stays the game's while only gameplay or BMX input is kept from it, and a key
                // or button the game holds still comes up.
                if (escape && !overlay_input_access) held_input().seen(*record);
                // Kept records move forward over the dropped ones, in the same layout.
                if (write != reinterpret_cast<std::uintptr_t>(record))
                    std::memmove(reinterpret_cast<void*>(write), record, bytes);
                write = align(write + bytes);
                ++kept;
            } else if(capture==input::BmxNativeCapture::controls&&
                filter_bmx_raw_hid(*record,bytes,capture)==RawHidFilter::filtered) {
                if(write!=reinterpret_cast<std::uintptr_t>(record))std::memmove(reinterpret_cast<void*>(write),record,bytes);
                write=align(write+bytes);++kept;
            }
            record = reinterpret_cast<RAWINPUT*>(next);
        }
        return kept; // (what is left: all of it, when nothing was withheld)
    }
    return capture!=input::BmxNativeCapture::none ? 0 : result;
}
// The game's latest mouse registration, and whether the overlay has replaced
// it with a cursor-moving one.
struct RawMouse {
    std::mutex mutex;
    RAWINPUTDEVICE game{};
    bool known{}, overridden{};
};
RawMouse& raw_mouse() { static auto* value = new RawMouse; return *value; }
constexpr DWORD cursor_blocking_flags = RIDEV_NOLEGACY | RIDEV_CAPTUREMOUSE | RIDEV_NOHOTKEYS;
bool is_mouse(const RAWINPUTDEVICE& device) { return device.usUsagePage == 1 && device.usUsage == 2; }

// Logs how the game registers raw input (flags change with its input mode),
// once per distinct registration.
BOOL WINAPI captured_register_raw(PCRAWINPUTDEVICE devices, UINT count, UINT size) {
    const auto register_raw = original<BOOL(WINAPI*)(PCRAWINPUTDEVICE, UINT, UINT)>(input_hooks().register_raw);
    BOOL result{};
    if (devices && count && size == sizeof(RAWINPUTDEVICE) && count <= 64) {
        std::vector<RAWINPUTDEVICE> requested(devices, devices + count);
        auto& mouse = raw_mouse();
        std::lock_guard lock(mouse.mutex);
        for (auto& device : requested) {
            if (!is_mouse(device)) continue;
            if (device.dwFlags & RIDEV_REMOVE) mouse.known = false;
            else { mouse.game = device; mouse.known = true; }
            // While the overlay owns the pointer the cursor must keep moving.
            if (mouse.overridden && !(device.dwFlags & RIDEV_REMOVE)) device.dwFlags &= ~cursor_blocking_flags;
        }
        result = register_raw(requested.data(), count, size);
        if (result)
            for (const auto& device : requested)
                if (is_mouse(device))
                    state().mouse_legacy_blocked.store(!(device.dwFlags & RIDEV_REMOVE) &&
                        (device.dwFlags & RIDEV_NOLEGACY) == RIDEV_NOLEGACY);
        // Skate re-registers the mouse whenever it switches between controller and
        // mouse/keyboard: the one trace of which input it thinks the player uses.
        static DWORD last_mode = ~0ul;
        for (const auto& device : devices ? std::span(devices, count) : std::span<const RAWINPUTDEVICE>{})
            if (is_mouse(device) && device.dwFlags != last_mode) {
                last_mode = device.dwFlags;
                // Leaving controller mode: say what input came just before.
                const auto cause = device.dwFlags & RIDEV_NOLEGACY ? std::string{} : "; last input: " + recent_input();
                dingosdk::logging::printf(dingosdk::logging::Level::info, dingosdk::logging::Channel::input,
                    "Game input mode: mouse registered with flags 0x%lx (%s)%s%s.", device.dwFlags,
                    device.dwFlags & RIDEV_REMOVE ? "removed"
                    : (device.dwFlags & RIDEV_NOLEGACY) ? "controller: no Windows mouse messages" : "mouse and keyboard",
                    mouse.overridden ? "; the overlay owns the pointer" : "", cause.c_str());
            }
    } else {
        result = register_raw(devices, count, size);
    }
    try {
        static std::mutex mutex;
        static std::set<std::tuple<USHORT, USHORT, DWORD>> seen;
        for (UINT i = 0; devices && size == sizeof(RAWINPUTDEVICE) && i < count; ++i) {
            const auto& device = devices[i];
            {
                std::lock_guard lock(mutex);
                if (!seen.emplace(device.usUsagePage, device.usUsage, device.dwFlags).second) continue;
            }
            dingosdk::logging::printf(dingosdk::logging::Level::debug, dingosdk::logging::Channel::input,
                "Game raw input registration: page=%u usage=%u flags=0x%lx window=%p result=%d",
                device.usUsagePage, device.usUsage, device.dwFlags, device.hwndTarget, result ? 1 : 0);
        }
    } catch (...) {}
    return result;
}
void apply_raw_mouse(RawMouse& mouse, bool overlay) {
    auto device = mouse.game;
    if (overlay) device.dwFlags &= ~cursor_blocking_flags;
    const auto register_raw = original<BOOL(WINAPI*)(PCRAWINPUTDEVICE, UINT, UINT)>(input_hooks().register_raw);
    OverlayInputAccess access;
    const bool applied = register_raw ? register_raw(&device, 1, sizeof(device)) != FALSE
                                      : RegisterRawInputDevices(&device, 1, sizeof(device)) != FALSE;
    if (applied) state().mouse_legacy_blocked.store((device.dwFlags & RIDEV_NOLEGACY) == RIDEV_NOLEGACY);
    dingosdk::logging::printf(dingosdk::logging::Level::info, dingosdk::logging::Channel::input,
        "Raw mouse registration %s (flags=0x%lx, %s, Windows error %lu).",
        overlay ? "released for the overlay" : "returned to the game", device.dwFlags, applied ? "ok" : "failed",
        applied ? 0ul : GetLastError());
}
HWND WINAPI captured_capture(HWND window) {
    if (block_polled_input() || (overlay_input_access &&
        GetWindowThreadProcessId(window, nullptr) != GetCurrentThreadId())) return GetCapture();
    return original<HWND(WINAPI*)(HWND)>(input_hooks().capture)(window);
}
BOOL WINAPI captured_release_capture() {
    if (block_polled_input()) return TRUE;
    return original<BOOL(WINAPI*)()>(input_hooks().release_capture)();
}
HCURSOR WINAPI captured_cursor(HCURSOR cursor) {
    if (block_polled_input()) return GetCursor();
    return original<HCURSOR(WINAPI*)(HCURSOR)>(input_hooks().cursor)(cursor);
}
int WINAPI captured_show_cursor(BOOL show) {
    // ImGui draws the menu cursor. Do not let the game change the OS display
    // counter while it is open; the counter resumes unchanged on close.
    if (block_polled_input()) return show ? 0 : -1;
    return original<int(WINAPI*)(BOOL)>(input_hooks().show_cursor)(show);
}
BOOL WINAPI captured_physical_cursor(int x, int y) {
    if (block_polled_input()) return TRUE;
    return original<BOOL(WINAPI*)(int, int)>(input_hooks().physical_cursor)(x, y);
}
BOOL WINAPI captured_cursor_position(LPPOINT output) {
    thread_local POINT last{};
    thread_local bool sampled = false;
    if (output && block_polled_input() && sampled) { *output = last; return TRUE; }
    const auto result = original<BOOL(WINAPI*)(LPPOINT)>(input_hooks().cursor_position)(output);
    if (result && output && !overlay_input_access) { last = *output; sampled = true; }
    return result;
}
// ---- Dark Pop: the D-pad hidden from the game in the air -----------------------------------------------------
// skate. opens the Quick Drop radial on D-pad Right (and Down, held), and in keyboard/mouse mode letting the radial
// go selects what the cursor sits on: the object browser. Dark Pop arms on a D-pad press in the air, so while the
// local skater is in the air with Dark Pop on (a lease the physics selector hook renews every call, see
// DingoSDKOverlayDarkPopAir) the game's own polls see D-pad Left, Down and Right let go, and a press still held at
// the landing stays hidden until it is really let go, so its release is never a tap. On the ground the D-pad is the
// game's. ReSkate's own readers (overlay_input_access), which Dark Pop reads through, always get the real pad.
struct DarkPopHide {
    native_input_source::PublishedAtomic<std::uint64_t> until{};   // GetTickCount64 the air lease runs to; 0 = no lease
    native_input_source::PublishedAtomic<bool> latched{};          // a hidden press is still held past the lease
    std::atomic<std::uint64_t> hidden{};  // game polls changed so far (for the log)
};
DarkPopHide& dark_pop_hide() { static auto* value = new DarkPopHide; return *value; }
constexpr std::uint64_t dark_pop_air_lease = 120; // ms; the selector hook runs every physics step
constexpr WORD dark_pop_xinput_dpad = 0x0004 | 0x0002 | 0x0008; // XINPUT_GAMEPAD_DPAD_LEFT | DOWN | RIGHT
// Whether the D-pad (Left, Down or Right, `down` = one of them is pressed in this poll) is hidden from this poll.
bool dark_pop_hiding(bool down) noexcept {
    auto& h = dark_pop_hide();
    if (GetTickCount64() < h.until.load(std::memory_order_relaxed)) {
        h.latched.store(down, std::memory_order_relaxed); // a press let go in the air leaves nothing to carry past the landing
        return down;
    }
    if (!h.latched.load(std::memory_order_relaxed)) return false;
    if (!down) { h.latched.store(false, std::memory_order_relaxed); return false; }
    return true;
}
// A PlayStation report's hat nibble: 0 up, 1 up-right, 2 right, 3 down-right, 4 down, 5 down-left, 6 left, 7 up-left,
// 8 released. Left, Down and Right (and their diagonals) are hidden; Up stays.
void dark_pop_hide_hat(std::uint8_t& byte) noexcept {
    const unsigned hat = byte & 0x0f;
    if (!dark_pop_hiding(hat >= 1 && hat <= 7)) return;
    const unsigned shown = (hat == 1 || hat == 7) ? 0u : 8u;
    byte = static_cast<std::uint8_t>((byte & 0xf0) | shown);
    dark_pop_hide().hidden.fetch_add(1, std::memory_order_relaxed);
}
// ---- The sticks on a grind (the trainer's "Grinds feel like Skate 3" and its lean into a ramp) -----------------
// Both rewrites below only last while the trainer keeps asking for them: each `on` is good for half a second, so a
// trainer that has stopped ticking cannot leave the game's own polls rewritten.
constexpr std::uint64_t stick_lease = 500;
// How many of the game's polls were given a made-up right stick so far.
std::atomic<std::uint64_t>& grind_stick_mirrored() { static std::atomic<std::uint64_t> value{0}; return value; }
// Skate 3's turn on a grind: while on, the game's own polls see a right stick whose sideways part is the trainer's (`x`,
// from the left stick) and whose up and down is the player's own, times `y_scale`, plus `y_add`. For 150 ms after the
// player's right stick jumps (the flick of a pop) the game sees the stick as it is. `sent_*` is what the game last saw.
struct GrindStickTurn {
    native_input_source::PublishedAtomic<bool> on{};
    native_input_source::PublishedAtomic<std::uint64_t> until{};
    std::atomic<float> x{}, y_add{}, y_scale{1.0f};
    std::atomic<float> sent_x{}, sent_y{}, raw_y{};
    std::atomic<int> last_ry{0};
    std::atomic<std::uint64_t> flicked_at{0};
};
GrindStickTurn& grind_stick_turn() { static auto* value = new GrindStickTurn; return *value; }
bool turn_grind_stick(XINPUT_GAMEPAD& pad) noexcept {
    auto& turn = grind_stick_turn();
    const auto now = GetTickCount64();
    if (!turn.on.load(std::memory_order_relaxed) || now >= turn.until.load(std::memory_order_relaxed)) return false;
    const int ry = pad.sThumbRY;
    if (std::abs(ry - turn.last_ry.exchange(ry, std::memory_order_relaxed)) > 5000) turn.flicked_at.store(now, std::memory_order_relaxed);
    const float raw_y = static_cast<float>(ry) / 32767.0f;
    turn.raw_y.store(raw_y, std::memory_order_relaxed);
    if (now - turn.flicked_at.load(std::memory_order_relaxed) >= 150) {
        // The game flips the stick's sideways sign while the stick is held down (the nose is to point where the stick
        // does): flipped here first, so the left stick turns the board the same way in a 5-0 as in a nose grind.
        const float x = std::clamp(turn.x.load(std::memory_order_relaxed), -1.0f, 1.0f) * (raw_y < -0.2f ? -1.0f : 1.0f);
        const float y = std::clamp(raw_y * turn.y_scale.load(std::memory_order_relaxed) + turn.y_add.load(std::memory_order_relaxed), -1.0f, 1.0f);
        pad.sThumbRX = static_cast<SHORT>(x * 32767.0f);
        pad.sThumbRY = static_cast<SHORT>(y * 32767.0f);
        grind_stick_mirrored().fetch_add(1, std::memory_order_relaxed);
    }
    turn.sent_x.store(static_cast<float>(pad.sThumbRX) / 32767.0f, std::memory_order_relaxed);
    turn.sent_y.store(static_cast<float>(pad.sThumbRY) / 32767.0f, std::memory_order_relaxed);
    return true;
}
// Leaning into the ramp on a coping grind: while on, the game's own polls see the left stick held at (x, y) for as long
// as the player's own left stick is at rest (a stick the player moves is theirs). `raw_*` is the player's own stick as
// the last poll had it, for the trainer's own reads of the left stick.
struct GrindStickLean {
    native_input_source::PublishedAtomic<bool> on{};
    native_input_source::PublishedAtomic<std::uint64_t> until{};
    std::atomic<float> x{}, y{}, raw_x{}, raw_y{};
    std::atomic<std::uint64_t> given{0};
};
GrindStickLean& grind_stick_lean() { static auto* value = new GrindStickLean; return *value; }
bool native_pad_authorship() noexcept {
    const auto now = GetTickCount64();
    const auto& dark = dark_pop_hide();
    const auto& turn = grind_stick_turn();
    const auto& lean = grind_stick_lean();
    return now < dark.until.load(std::memory_order_relaxed) || dark.latched.load(std::memory_order_relaxed) ||
        (turn.on.load(std::memory_order_relaxed) && now < turn.until.load(std::memory_order_relaxed)) ||
        (lean.on.load(std::memory_order_relaxed) && now < lean.until.load(std::memory_order_relaxed));
}
std::uint64_t native_pad_deadline() noexcept {
    const auto now = GetTickCount64();
    std::uint64_t deadline{};
    const auto remember = [&](std::uint64_t until) {
        if (now < until && (!deadline || until < deadline)) deadline = until;
    };
    remember(dark_pop_hide().until.load(std::memory_order_relaxed));
    const auto& turn = grind_stick_turn();
    const auto& lean = grind_stick_lean();
    if (turn.on.load(std::memory_order_relaxed)) remember(turn.until.load(std::memory_order_relaxed));
    if (lean.on.load(std::memory_order_relaxed)) remember(lean.until.load(std::memory_order_relaxed));
    return deadline;
}
void lean_grind_stick(XINPUT_GAMEPAD& pad) noexcept {
    auto& lean = grind_stick_lean();
    if (!lean.on.load(std::memory_order_relaxed) || GetTickCount64() >= lean.until.load(std::memory_order_relaxed)) return;
    lean.raw_x.store(static_cast<float>(pad.sThumbLX) / 32767.0f, std::memory_order_relaxed);
    lean.raw_y.store(static_cast<float>(pad.sThumbLY) / 32767.0f, std::memory_order_relaxed);
    constexpr int idle = 8000; // about a quarter of the stick
    if (std::abs(int{pad.sThumbLX}) > idle || std::abs(int{pad.sThumbLY}) > idle) return;
    pad.sThumbLX = static_cast<SHORT>(std::clamp(lean.x.load(std::memory_order_relaxed), -1.0f, 1.0f) * 32767.0f);
    pad.sThumbLY = static_cast<SHORT>(std::clamp(lean.y.load(std::memory_order_relaxed), -1.0f, 1.0f) * 32767.0f);
    lean.given.fetch_add(1, std::memory_order_relaxed);
}
// The game's own read of a controller (not ReSkate's and not an inner layer of one): ReSkate's gamepad filter, then
// Dark Pop's D-pad hiding in the air and the grind sticks. From captured_xinput, and from captured_front when
// another program's XInput hook (Steam's overlay) answers the game first.
void game_pad_read(DWORD user, XINPUT_STATE* output) noexcept {
    filter_pad(true, user, output);
    // Dark Pop and the grind sticks are for riding: a game menu that is open has the pad as it is.
    if (native_menu_observation::known_open(GetTickCount64())) return;
    if (dark_pop_hiding((output->Gamepad.wButtons & dark_pop_xinput_dpad) != 0)) {
        output->Gamepad.wButtons = static_cast<WORD>(output->Gamepad.wButtons & ~dark_pop_xinput_dpad);
        dark_pop_hide().hidden.fetch_add(1, std::memory_order_relaxed);
    }
    (void)turn_grind_stick(output->Gamepad);
    lean_grind_stick(output->Gamepad);
}
bool passive_source_available() noexcept {
    const auto& s = state();
    const auto now = GetTickCount64();
    return s.started.load() && s.input_attached.load() && !s.stop.load() && !s.failed.load() &&
        s.window.load() && !s.selected_window_destroyed.load() && !overlay_input_access &&
        !mode_hidden_buttons.load() && !mode_held_buttons.load() &&
        now >= mode_input_paused_until.load() && !suppress_challenge_menu() &&
        !block_polled_input() && !overlay::interface_open() && !gamepad_filter().load() &&
        now >= dark_pop_hide().until.load() && !dark_pop_hide().latched.load() &&
        !(grind_stick_turn().on.load() && now < grind_stick_turn().until.load()) &&
        !(grind_stick_lean().on.load() && now < grind_stick_lean().until.load()) &&
        !scripted_pad_active() && !input::pad_outputs().active(now) &&
        // BMX: a lease never observes a report that BMX's own captures, private lanes or
        // native helpers wrote.
        polled_capture() == input::BmxNativeCapture::none && !mode_input_capture_active() &&
        !bmx_private_pad_reserved() && !native_pad_authorship();
}
template<std::size_t I, bool Extended = false>
DWORD WINAPI captured_xinput(DWORD user, XINPUT_STATE* output) {
    const auto entry_error = GetLastError();
    const auto& hook = Extended ? input_hooks().xinput_extended[I] : input_hooks().xinput_state[I];
    const bool outer = overlay_input_access == 0;
    native_input_pulse::Poll pulse_poll;
    native_input_pulse::begin(outer, user, pulse_poll);
    native_input_source::Poll passive_poll;
    native_input_source::begin(outer, user, passive_poll);
    note_prompt_read(prompt_xinput);
    DWORD result;
    { // XInput exports can forward through another hooked XInput export.
        OverlayInputAccess access;
        SetLastError(entry_error);
        result = original<DWORD(WINAPI*)(DWORD, XINPUT_STATE*)>(hook)(user, output);
    }
    const auto original_error = GetLastError();
    const auto original_ms = GetTickCount64();
    XINPUT_STATE raw{};
    const bool raw_known = passive_poll.observed() && result == ERROR_SUCCESS && passive_copy(output, raw);
    const auto staged_revision = passive_poll.observed() ? native_input_source::publication_revision() : 0;
    bool sdk_written{};
    // finish_game_pad also discards plugin pad replacements while a menu holds the input.
    const auto returned_result = finish_game_pad(pulse_poll, outer, user, result, original_ms, output, &sdk_written);
    XINPUT_STATE returned{};
    const bool returned_known = passive_poll.observed() && returned_result == ERROR_SUCCESS && passive_copy(output, returned);
    const auto published_result = native_input_source::finish_capture(passive_poll, result, raw_known,
        raw.dwPacketNumber, passive_pad(raw.Gamepad), returned_result, returned_known,
        returned.dwPacketNumber, passive_pad(returned.Gamepad), staged_revision, output, &capture_publish, sdk_written);
    SetLastError(original_error);
    return published_result;
}
template<std::size_t I>
DWORD WINAPI captured_capabilities(DWORD user, DWORD flags, XINPUT_CAPABILITIES* output) {
    const auto result = original<DWORD(WINAPI*)(DWORD, DWORD, XINPUT_CAPABILITIES*)>(input_hooks().xinput_capabilities[I])(user, flags, output);
    // The stand-in pad is connected while a script plays (the character room's walk): a game that has no controller reads
    // only pads it has seen arrive (scripted_pad.h, wake_controller_reads).
    if (result != ERROR_SUCCESS && user == 0 && output && stand_in_connected()) {
        *output = {};
        output->Type = XINPUT_DEVTYPE_GAMEPAD;
        output->SubType = XINPUT_DEVSUBTYPE_GAMEPAD;
        output->Gamepad.wButtons = 0xF3FF;
        output->Gamepad.bLeftTrigger = output->Gamepad.bRightTrigger = 0xFF;
        output->Gamepad.sThumbLX = output->Gamepad.sThumbLY = output->Gamepad.sThumbRX = output->Gamepad.sThumbRY = static_cast<SHORT>(0xFFC0);
        output->Vibration.wLeftMotorSpeed = output->Vibration.wRightMotorSpeed = 0xFF;
        return ERROR_SUCCESS;
    }
    return result;
}
template<std::size_t I>
DWORD WINAPI captured_keystroke(DWORD user, DWORD reserved, PXINPUT_KEYSTROKE output) {
    const auto result = original<DWORD(WINAPI*)(DWORD, DWORD, PXINPUT_KEYSTROKE)>(
        input_hooks().xinput_keystroke[I])(user, reserved, output);
    if (result == ERROR_SUCCESS && output) {
        // Start reaches the game under a gameplay or BMX capture, as it does in the pad's state.
        const auto capture = polled_capture();
        if (!input::bmx_native_dpad_keystroke(output->VirtualKey, capture) &&
            !((capture == input::BmxNativeCapture::all || capture == input::BmxNativeCapture::controls) &&
              output->VirtualKey == VK_PAD_START && menu_controls_pass())) { *output = {}; return ERROR_EMPTY; }
    }
    if(result==ERROR_SUCCESS && output && suppress_challenge_menu() && output->VirtualKey==VK_PAD_START) {
        *output={};return ERROR_EMPTY;
    }
    // The buttons a plugin keeps from the game: their presses and releases are not the game's either (a
    // menu of the game's that reads keystrokes, not the pad's state, still opened on them).
    if (result == ERROR_SUCCESS && output && !overlay_input_access) {
        if (const auto hidden = gameplay_hidden_buttons()) {
            WORD bit = 0;
            switch (output->VirtualKey) {
            case VK_PAD_A: bit = XINPUT_GAMEPAD_A; break;
            case VK_PAD_B: bit = XINPUT_GAMEPAD_B; break;
            case VK_PAD_X: bit = XINPUT_GAMEPAD_X; break;
            case VK_PAD_Y: bit = XINPUT_GAMEPAD_Y; break;
            case VK_PAD_RSHOULDER: bit = XINPUT_GAMEPAD_RIGHT_SHOULDER; break;
            case VK_PAD_LSHOULDER: bit = XINPUT_GAMEPAD_LEFT_SHOULDER; break;
            case VK_PAD_DPAD_UP: bit = XINPUT_GAMEPAD_DPAD_UP; break;
            case VK_PAD_DPAD_DOWN: bit = XINPUT_GAMEPAD_DPAD_DOWN; break;
            case VK_PAD_DPAD_LEFT: bit = XINPUT_GAMEPAD_DPAD_LEFT; break;
            case VK_PAD_DPAD_RIGHT: bit = XINPUT_GAMEPAD_DPAD_RIGHT; break;
            case VK_PAD_START: bit = XINPUT_GAMEPAD_START; break;
            case VK_PAD_BACK: bit = XINPUT_GAMEPAD_BACK; break;
            case VK_PAD_LTHUMB_PRESS: bit = XINPUT_GAMEPAD_LEFT_THUMB; break;
            case VK_PAD_RTHUMB_PRESS: bit = XINPUT_GAMEPAD_RIGHT_THUMB; break;
            default: break;
            }
            if (bit & hidden) { *output = {}; return ERROR_EMPTY; }
        }
    }
    // VK_PAD_DPAD_DOWN 0x5811, LEFT 0x5812, RIGHT 0x5813 (UP 0x5810 stays), while Dark Pop hides the D-pad.
    // Preserve BMX's native D-pad route; Dark Pop owns these only outside that lease.
    if (result == ERROR_SUCCESS && output && !overlay_input_access && !bmx_input_capture_active() &&
        !bmx_interaction_capture_active() && output->VirtualKey >= 0x5811 && output->VirtualKey <= 0x5813 &&
        !native_menu_observation::known_open(GetTickCount64()) &&
        dark_pop_hiding((output->Flags & XINPUT_KEYSTROKE_KEYUP) == 0)) { *output = {}; return ERROR_EMPTY; }
    return result;
}

template<std::size_t I>
HRESULT STDMETHODCALLTYPE captured_device_format(void* device, const DIDATAFORMAT* format) {
    const auto result = original<HRESULT(STDMETHODCALLTYPE*)(void*, const DIDATAFORMAT*)>(
        input_hooks().device_format[I])(device, format);
    if (SUCCEEDED(result) && format && format->dwSize == sizeof(DIDATAFORMAT) &&
        format->dwObjSize == sizeof(DIOBJECTDATAFORMAT) && format->dwNumObjs <= 1024 &&
        (!format->dwNumObjs || format->rgodf)) {
        InputCaptureHooks::Format copy;
        copy.size = format->dwDataSize;
        bool absolute_axis=false,pov=false;
        for (DWORD i = 0; i < format->dwNumObjs; ++i) {
            const auto& object=format->rgodf[i];copy.objects.push_back(object);
            absolute_axis=absolute_axis||(object.dwType&DIDFT_ABSAXIS)!=0;
            pov=pov||(object.dwType&DIDFT_POV)!=0;
            if(object.pguid&&IsEqualGUID(*object.pguid,GUID_Button)&&
                input::bmx_north_button((object.dwType&DIDFT_BUTTON)!=0,DIDFT_GETINSTANCE(object.dwType)))
                copy.north_offsets.push_back(object.dwOfs);
        }
        // Typed joystick axes+POV distinguish a pad from keyboard scan-code
        // buttons and relative mouse buttons. No state-size-only inference.
        copy.gamepad=absolute_axis&&pov;
        copy.keyboard = copy.size == 256 && copy.objects.size() == 256 &&
            std::all_of(copy.objects.begin(), copy.objects.end(), [](const auto& object) {
                return object.dwOfs < 256 && (object.dwType & DIDFT_BUTTON) != 0;
            });
        std::lock_guard lock(input_hooks().formats_mutex);
        input_hooks().formats[device] = std::move(copy);
    }
    return result;
}
template<std::size_t I>
HRESULT STDMETHODCALLTYPE captured_device_state(void* device, DWORD size, LPVOID data) {
    const auto result = original<HRESULT(STDMETHODCALLTYPE*)(void*, DWORD, LPVOID)>(
        input_hooks().device_state[I])(device, size, data);
    note_prompt_read(prompt_direct);
    const auto capture=polled_capture();
    if (SUCCEEDED(result) && data && capture!=input::BmxNativeCapture::none) {
        std::lock_guard lock(input_hooks().formats_mutex);
        const auto found = input_hooks().formats.find(device);
        if(capture==input::BmxNativeCapture::interaction) {
            if(found!=input_hooks().formats.end()&&found->second.gamepad&&found->second.size==size)
                for(const auto offset:found->second.north_offsets)(void)input::bmx_clear_north_byte(data,size,offset);
            else if(size==256) {
                if(challenge_menu_key(VK_ESCAPE))static_cast<std::uint8_t*>(data)[DIK_ESCAPE]=0;
                for(DWORD scan=1;scan<256;++scan)if(scan_hidden(scan))static_cast<std::uint8_t*>(data)[scan]=0;
            }
            return result;
        }
        // Four POVs are the standard DIJOYSTATE/2 layout. Preserve only typed
        // POV values; buttons/axes/padding always receive the normal neutral.
        std::array<std::pair<DWORD,DWORD>,4> povs{};std::size_t pov_count{};
        if(capture==input::BmxNativeCapture::controls) {
            const auto remember=[&](DWORD offset) {
                if(offset>size||size-offset<sizeof(DWORD)||pov_count==povs.size())return;
                DWORD value{};std::memcpy(&value,static_cast<std::byte*>(data)+offset,sizeof(value));
                povs[pov_count++]={offset,input::bmx_native_pov(value,capture)};
            };
            if(found!=input_hooks().formats.end()&&found->second.size==size) {
                for(const auto& object:found->second.objects)if(object.dwType&DIDFT_POV)remember(object.dwOfs);
            } else if(size==sizeof(DIJOYSTATE)||size==sizeof(DIJOYSTATE2)) {
                for(DWORD i=0;i<4;++i)remember(static_cast<DWORD>(offsetof(DIJOYSTATE,rgdwPOV))+i*sizeof(DWORD));
            }
        }
        // A keyboard's Escape stays the game's while only gameplay input is kept from it. Only a
        // keyboard's layout is known here: any other device's state is emptied whole.
        const bool keyboard = found != input_hooks().formats.end() && found->second.keyboard && size == 256;
        const std::uint8_t escape = keyboard && menu_controls_pass() ? static_cast<std::uint8_t*>(data)[DIK_ESCAPE] : 0;
        std::memset(data, 0, size);
        if (keyboard) static_cast<std::uint8_t*>(data)[DIK_ESCAPE] = escape;
        if (found != input_hooks().formats.end() && found->second.size == size) {
            for (const auto& object : found->second.objects) {
                if (object.dwOfs > size || size - object.dwOfs < 4) continue;
                DWORD neutral = 0;
                if (object.dwType & DIDFT_POV) neutral = 0xffffffffu;
                else if (object.dwType & DIDFT_ABSAXIS) {
                    neutral = 32767; // Standard DirectInput axis midpoint if range lookup fails.
                    DIPROPRANGE range{};
                    range.diph = {sizeof(range), sizeof(range.diph), object.dwOfs, DIPH_BYOFFSET};
                    auto** vtable = *reinterpret_cast<void***>(device);
                    using GetProperty = HRESULT(STDMETHODCALLTYPE*)(void*, REFGUID, LPDIPROPHEADER);
                    if (SUCCEEDED(reinterpret_cast<GetProperty>(vtable[5])(device, DIPROP_RANGE, &range.diph)))
                        neutral = static_cast<DWORD>((static_cast<std::int64_t>(range.lMin) + range.lMax) / 2);
                } else continue;
                std::memcpy(static_cast<std::byte*>(data) + object.dwOfs, &neutral, 4);
            }
        } else if (size == sizeof(DIJOYSTATE) || size == sizeof(DIJOYSTATE2)) {
            // A zeroed DirectInput axis is full travel, not the center. Some
            // controllers use the standard joystick layout without a format
            // record we can inspect; keep those pads neutral while captured.
            auto* bytes = static_cast<std::byte*>(data);
            const DWORD center = 32767;
            const DWORD released_pov = 0xffffffffu;
            for (std::size_t offset = 0; offset < 8 * sizeof(DWORD); offset += sizeof(DWORD))
                std::memcpy(bytes + offset, &center, sizeof(center));
            for (std::size_t offset = 8 * sizeof(DWORD); offset < 12 * sizeof(DWORD); offset += sizeof(DWORD))
                std::memcpy(bytes + offset, &released_pov, sizeof(released_pov));
        }
        for(std::size_t i=0;i<pov_count;++i)std::memcpy(static_cast<std::byte*>(data)+povs[i].first,&povs[i].second,sizeof(DWORD));
    } else if (SUCCEEDED(result) && data && size == 256) {
        if (challenge_menu_key(VK_ESCAPE)) static_cast<std::uint8_t*>(data)[DIK_ESCAPE] = 0;
        for (DWORD scan = 1; scan < 256; ++scan)
            if (scan_hidden(scan)) static_cast<std::uint8_t*>(data)[scan] = 0;
    }
    return result;
}
template<std::size_t I>
HRESULT STDMETHODCALLTYPE captured_device_data(void* device, DWORD size, LPDIDEVICEOBJECTDATA data, LPDWORD count, DWORD flags) {
    const auto capture = polled_capture();
    const auto capacity=count?*count:0;
    const auto result = original<HRESULT(STDMETHODCALLTYPE*)(void*, DWORD, LPDIDEVICEOBJECTDATA, LPDWORD, DWORD)>(
        input_hooks().device_data[I])(device, size, data, count,
            capture!=input::BmxNativeCapture::none&&capture!=input::BmxNativeCapture::interaction?flags&~DIGDD_PEEK:flags);
    if (SUCCEEDED(result) && capture!=input::BmxNativeCapture::none && count) {
        if(capture==input::BmxNativeCapture::interaction) {
            if(data&&*count<=capacity&&*count<=1024&&(size==sizeof(DIDEVICEOBJECTDATA)||size==4*sizeof(DWORD))) {
                std::lock_guard lock(input_hooks().formats_mutex);
                const auto found=input_hooks().formats.find(device);
                if(found!=input_hooks().formats.end()&&found->second.gamepad)for(DWORD i=0;i<*count;++i) {
                    auto* record=reinterpret_cast<std::byte*>(data)+i*size;DWORD offset{};
                    std::memcpy(&offset,record,sizeof(offset));
                    const bool north=offset<found->second.size&&
                        std::find(found->second.north_offsets.begin(),found->second.north_offsets.end(),offset)!=found->second.north_offsets.end();
                    if(north){const DWORD released=0;std::memcpy(record+sizeof(DWORD),&released,sizeof(released));}
                }
                else if(found!=input_hooks().formats.end()&&found->second.size==256&&size==sizeof(DIDEVICEOBJECTDATA)) {
                    const bool escape=challenge_menu_key(VK_ESCAPE);DWORD kept{};
                    for(DWORD i=0;i<*count;++i)
                        if(!(escape&&data[i].dwOfs==DIK_ESCAPE)&&!((data[i].dwData&0x80)&&scan_hidden(data[i].dwOfs)))data[kept++]=data[i];
                    *count=kept;
                }
            }
            return result;
        }
        DWORD kept{};
        // A keyboard's Escape events stay the game's while only gameplay or BMX input is kept from it.
        // (Asked before the formats lock: the question can take the input publication gate.)
        const bool escape_passes=size==sizeof(DIDEVICEOBJECTDATA)&&menu_controls_pass();
        if(data&&*count<=capacity&&*count<=1024&&(size==sizeof(DIDEVICEOBJECTDATA)||size==4*sizeof(DWORD))) {
            std::lock_guard lock(input_hooks().formats_mutex);
            const auto found=input_hooks().formats.find(device);
            if(found!=input_hooks().formats.end()&&found->second.keyboard) {
                if(escape_passes)for(DWORD i=0;i<*count;++i)if(data[i].dwOfs==DIK_ESCAPE)data[kept++]=data[i];
            } else if(capture==input::BmxNativeCapture::controls&&found!=input_hooks().formats.end())for(DWORD i=0;i<*count;++i) {
                auto* record=reinterpret_cast<std::byte*>(data)+i*size;DWORD offset{},value{};
                std::memcpy(&offset,record,sizeof(offset));
                const bool pov=std::any_of(found->second.objects.begin(),found->second.objects.end(),[&](const auto& object) {
                    return (object.dwType&DIDFT_POV)&&object.dwOfs==offset&&offset<=found->second.size&&found->second.size-offset>=sizeof(DWORD);
                });
                if(!pov)continue;
                std::memcpy(&value,record+sizeof(DWORD),sizeof(value));value=input::bmx_native_pov(value,capture);
                auto* target=reinterpret_cast<std::byte*>(data)+kept*size;
                if(target!=record)std::memmove(target,record,size);
                std::memcpy(target+sizeof(DWORD),&value,sizeof(value));++kept;
            }
        }
        *count=kept;
    } else if (SUCCEEDED(result) && data && count && *count<=capacity && *count<=1024 && size == sizeof(DIDEVICEOBJECTDATA)) {
        std::lock_guard lock(input_hooks().formats_mutex);
        const auto format = input_hooks().formats.find(device);
        if (format != input_hooks().formats.end() && format->second.size == 256) {
            const bool escape = challenge_menu_key(VK_ESCAPE);
            DWORD kept{};
            for (DWORD i = 0; i < *count; ++i)
                if (!(escape && data[i].dwOfs == DIK_ESCAPE) && !((data[i].dwData & 0x80) && scan_hidden(data[i].dwOfs))) data[kept++] = data[i];
            *count = kept;
        }
    }
    return result;
}
bool install_device_capture(void* device) {
    auto** table = *reinterpret_cast<void***>(device);
    auto& hooks = input_hooks();
    const auto states = []<std::size_t... I>(std::index_sequence<I...>) {
        return std::array{reinterpret_cast<void*>(captured_device_state<I>)...};
    }(std::make_index_sequence<InputCaptureHooks::device_slots>{});
    const auto data = []<std::size_t... I>(std::index_sequence<I...>) {
        return std::array{reinterpret_cast<void*>(captured_device_data<I>)...};
    }(std::make_index_sequence<InputCaptureHooks::device_slots>{});
    const auto formats = []<std::size_t... I>(std::index_sequence<I...>) {
        return std::array{reinterpret_cast<void*>(captured_device_format<I>)...};
    }(std::make_index_sequence<InputCaptureHooks::device_slots>{});
    const auto add = [&](auto& family, void* target, const auto& detours) {
        for (const auto& hook : family) if (hook.target == target) return true;
        for (std::size_t slot = 0; slot < family.size(); ++slot)
            if (!family[slot].target) return install(family[slot], target, detours[slot]);
        return false;
    };
    // Keep installing independent methods if one fails. Report the exact gap.
    const bool state_ready = add(hooks.device_state, table[9], states);
    const bool data_ready = add(hooks.device_data, table[10], data);
    const bool format_ready = add(hooks.device_format, table[11], formats);
    if (!state_ready || !data_ready || !format_ready)
        logging::log(logging::Level::warning, logging::Channel::input,
            "DirectInput capture incomplete: state={}, buffered={}, format={}; mouse input may reach the game while the menu is open.",
            state_ready, data_ready, format_ready);
    std::lock_guard formats_lock(hooks.formats_mutex);
    hooks.formats.erase(device); // COM addresses can be reused after Release.
    return state_ready && data_ready && format_ready;
}

template<std::size_t I>
HRESULT STDMETHODCALLTYPE captured_device_create(void* owner, REFGUID guid, void** output, LPUNKNOWN outer) {
    const auto result = original<HRESULT(STDMETHODCALLTYPE*)(void*, REFGUID, void**, LPUNKNOWN)>(
        input_hooks().device_create[I])(owner, guid, output, outer);
    if (SUCCEEDED(result) && output && *output) {
        std::lock_guard lock(state().hook_mutex);
        install_device_capture(*output);
    }
    return result;
}

bool prepare_standard_devices(HMODULE direct) {
    using Create = HRESULT(WINAPI*)(HINSTANCE, DWORD, REFIID, void**, IUnknown*);
    const auto create = reinterpret_cast<Create>(GetProcAddress(direct, "DirectInput8Create"));
    if (!create) return false;
    bool ready = true;
    std::array<void*, 2> create_targets{};
    std::size_t create_count{};
    for (const auto& iid : {IID_IDirectInput8A, IID_IDirectInput8W}) {
        ComPtr<IUnknown> owner;
        if (FAILED(create(GetModuleHandleW(nullptr), DIRECTINPUT_VERSION, iid,
            reinterpret_cast<void**>(owner.GetAddressOf()), nullptr))) { ready = false; continue; }
        auto** table = *reinterpret_cast<void***>(owner.Get());
        create_targets[create_count++] = table[3];
        using CreateDevice = HRESULT(STDMETHODCALLTYPE*)(void*, REFGUID, void**, IUnknown*);
        for (const auto& guid : {GUID_SysMouse, GUID_SysKeyboard}) {
            ComPtr<IUnknown> device;
            if (FAILED(reinterpret_cast<CreateDevice>(table[3])(owner.Get(), guid,
                reinterpret_cast<void**>(device.GetAddressOf()), nullptr))) { ready = false; continue; }
            // No Acquire or cooperative-level change: these temporary objects
            // identify shared implementations before the game starts workers.
            if (!install_device_capture(device.Get())) ready = false;
        }
    }
    auto& family = input_hooks().device_create;
    const std::array detours{reinterpret_cast<void*>(captured_device_create<0>),
        reinterpret_cast<void*>(captured_device_create<1>)};
    for (std::size_t i = 0; i < create_count; ++i) {
        if (std::any_of(family.begin(), family.end(), [&](const auto& hook) { return hook.target == create_targets[i]; })) continue;
        const auto slot = std::find_if(family.begin(), family.end(), [](const auto& hook) { return !hook.target; });
        if (slot == family.end() || !install(*slot, create_targets[i], detours[slot - family.begin()])) ready = false;
    }
    return ready;
}

HRESULT WINAPI captured_direct_create(HINSTANCE instance, DWORD version, REFIID iid, LPVOID* output, LPUNKNOWN outer) {
    const auto result = original<HRESULT(WINAPI*)(HINSTANCE, DWORD, REFIID, LPVOID*, LPUNKNOWN)>(
        input_hooks().direct_create)(instance, version, iid, output, outer);
    if (SUCCEEDED(result) && output && *output) {
        auto** table = *reinterpret_cast<void***>(*output);
        std::lock_guard lock(state().hook_mutex);
        auto& hooks = input_hooks();
        // A/W implementations sometimes share their callable address.
        for (const auto& hook : hooks.device_create) if (hook.target == table[3]) return result;
        if (!hooks.device_create[0].target)
            install(hooks.device_create[0], table[3], reinterpret_cast<void*>(captured_device_create<0>));
        else install(hooks.device_create[1], table[3], reinterpret_cast<void*>(captured_device_create<1>));
    }
    return result;
}

namespace {
// `owns_pointer` is asked only when the packet moves a cursor Windows is not moving.
template<class OwnsPointer> void note_packet(const RAWMOUSE& mouse, OwnsPointer&& owns_pointer) {
    auto& s = state();
    const bool relative = !(mouse.usFlags & MOUSE_MOVE_ABSOLUTE);
    if (relative) {
        s.raw_mouse_x.fetch_add(mouse.lLastX);
        s.raw_mouse_y.fetch_add(mouse.lLastY);
        s.look_mouse_x.fetch_add(mouse.lLastX);
        s.look_mouse_y.fetch_add(mouse.lLastY);
    }
    if (mouse.usButtonFlags & RI_MOUSE_WHEEL) s.look_wheel_raw.fetch_add(static_cast<SHORT>(mouse.usButtonData));
    auto buttons = s.raw_mouse_buttons.load();
    const auto flags = mouse.usButtonFlags;
    if (flags & RI_MOUSE_LEFT_BUTTON_DOWN) buttons |= 1u;
    if (flags & RI_MOUSE_LEFT_BUTTON_UP) buttons &= ~1u;
    if (flags & RI_MOUSE_RIGHT_BUTTON_DOWN) buttons |= 2u;
    if (flags & RI_MOUSE_RIGHT_BUTTON_UP) buttons &= ~2u;
    if (flags & RI_MOUSE_MIDDLE_BUTTON_DOWN) buttons |= 4u;
    if (flags & RI_MOUSE_MIDDLE_BUTTON_UP) buttons &= ~4u;
    s.raw_mouse_buttons.store(buttons);
    s.raw_mouse_time.store(GetTickCount64());
    // Windows is not moving the cursor (RIDEV_NOLEGACY): move it for the
    // overlay so its pointer and the editor's hover keep working.
    if (relative && (mouse.lLastX || mouse.lLastY) && s.mouse_legacy_blocked.load() && owns_pointer()) {
        OverlayInputAccess access;
        POINT cursor{};
        if (GetCursorPos(&cursor)) SetCursorPos(cursor.x + mouse.lLastX, cursor.y + mouse.lLastY);
    }
}
} // namespace

void note_raw_mouse_packet(const RAWMOUSE& mouse) {
    note_packet(mouse, [] { return owns_menu_cursor(state()); });
}

void note_raw_mouse_packet(const RAWMOUSE& mouse, bool overlay_owns_pointer) {
    note_packet(mouse, [overlay_owns_pointer] { return overlay_owns_pointer; });
}

void sync_raw_mouse_registration() {
    sync_raw_mouse_registration(owns_menu_cursor(state()));
}

void sync_raw_mouse_registration(bool overlay_owns_pointer) {
    try {
        auto& mouse = raw_mouse();
        std::lock_guard lock(mouse.mutex);
        const bool overlay = overlay_owns_pointer;
        if (overlay == mouse.overridden) return;
        mouse.overridden = overlay;
        // Only a registration that actually blocks the cursor needs replacing.
        if (!mouse.known || !(mouse.game.dwFlags & cursor_blocking_flags)) return;
        apply_raw_mouse(mouse, overlay);
    } catch (...) {}
}

bool install_input_capture() {
    bind_private_board_input_bridge();
    auto& h = input_hooks();
    const auto hid = LoadLibraryExW(L"hid.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    const auto kernel = GetModuleHandleW(L"kernel32.dll");
    if (!hid || !install(h.hid_attributes, reinterpret_cast<void*>(GetProcAddress(hid, "HidD_GetAttributes")),
            reinterpret_cast<void*>(captured_hid_attributes))) return false;
    const auto kernel_hook = [&](Hook& hook, const char* name, void* detour) {
        return install(hook, reinterpret_cast<void*>(GetProcAddress(kernel, name)), detour);
    };
    if (!kernel_hook(h.read_file, "ReadFile", reinterpret_cast<void*>(captured_read_file)) ||
        !kernel_hook(h.overlapped, "GetOverlappedResult", reinterpret_cast<void*>(captured_overlapped)) ||
        !kernel_hook(h.overlapped_ex, "GetOverlappedResultEx", reinterpret_cast<void*>(captured_overlapped_ex)) ||
        !kernel_hook(h.completion, "GetQueuedCompletionStatus", reinterpret_cast<void*>(captured_completion)) ||
        !kernel_hook(h.completion_ex, "GetQueuedCompletionStatusEx", reinterpret_cast<void*>(captured_completion_ex)) ||
        !kernel_hook(h.close_handle, "CloseHandle", reinterpret_cast<void*>(captured_close_handle))) return false;
    const auto user32 = GetModuleHandleW(L"user32.dll");
    const auto add = [&](Hook& hook, const char* name, void* detour) {
        const bool okay = install(hook, reinterpret_cast<void*>(GetProcAddress(user32, name)), detour);
        if (!okay) dingosdk::logging::write(dingosdk::logging::Level::warning, dingosdk::logging::Channel::input, name);
        return okay;
    };
    add(h.register_raw, "RegisterRawInputDevices", reinterpret_cast<void*>(captured_register_raw));
    if (!add(h.async_key, "GetAsyncKeyState", reinterpret_cast<void*>(captured_async_key)) ||
        !add(h.key, "GetKeyState", reinterpret_cast<void*>(captured_key)) ||
        !add(h.keyboard, "GetKeyboardState", reinterpret_cast<void*>(captured_keyboard)) ||
        !add(h.raw_data, "GetRawInputData", reinterpret_cast<void*>(captured_raw_data)) ||
        !add(h.raw_buffer, "GetRawInputBuffer", reinterpret_cast<void*>(captured_raw_buffer)) ||
        !add(h.capture, "SetCapture", reinterpret_cast<void*>(captured_capture)) ||
        !add(h.release_capture, "ReleaseCapture", reinterpret_cast<void*>(captured_release_capture)) ||
        !add(h.cursor, "SetCursor", reinterpret_cast<void*>(captured_cursor)) ||
        !add(h.cursor_position, "GetCursorPos", reinterpret_cast<void*>(captured_cursor_position)) ||
        !add(h.show_cursor, "ShowCursor", reinterpret_cast<void*>(captured_show_cursor))) return false;
    // Some Windows builds alias both cursor-position exports to one function,
    // which is already intercepted by the overlay's SetCursorPos hook.
    const auto physical = GetProcAddress(user32, "SetPhysicalCursorPos");
    if (physical && physical != GetProcAddress(user32, "SetCursorPos") &&
        !add(h.physical_cursor, "SetPhysicalCursorPos", reinterpret_cast<void*>(captured_physical_cursor))) return false;
    const std::array<void*, 5> states{reinterpret_cast<void*>(captured_xinput<0>), reinterpret_cast<void*>(captured_xinput<1>),
        reinterpret_cast<void*>(captured_xinput<2>), reinterpret_cast<void*>(captured_xinput<3>), reinterpret_cast<void*>(captured_xinput<4>)};
    const std::array<void*, 5> extended{reinterpret_cast<void*>(captured_xinput<0, true>), reinterpret_cast<void*>(captured_xinput<1, true>),
        reinterpret_cast<void*>(captured_xinput<2, true>), reinterpret_cast<void*>(captured_xinput<3, true>), reinterpret_cast<void*>(captured_xinput<4, true>)};
    const std::array<void*, 5> strokes{reinterpret_cast<void*>(captured_keystroke<0>), reinterpret_cast<void*>(captured_keystroke<1>),
        reinterpret_cast<void*>(captured_keystroke<2>), reinterpret_cast<void*>(captured_keystroke<3>), reinterpret_cast<void*>(captured_keystroke<4>)};
    const std::array<void*, 5> capabilities{reinterpret_cast<void*>(captured_capabilities<0>), reinterpret_cast<void*>(captured_capabilities<1>),
        reinterpret_cast<void*>(captured_capabilities<2>), reinterpret_cast<void*>(captured_capabilities<3>), reinterpret_cast<void*>(captured_capabilities<4>)};
    const std::array names{L"xinput1_4.dll", L"xinput1_3.dll", L"xinput9_1_0.dll", L"xinput1_2.dll", L"xinput1_1.dll"};
    std::vector<void*> seen;
    for (std::size_t i = 0; i < names.size(); ++i) {
        const auto module = LoadLibraryExW(names[i], nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!module) continue;
        const auto hook_export = [&](Hook& hook, const char* name, void* detour) {
            const auto target = reinterpret_cast<void*>(GetProcAddress(module, name));
            if (!target || std::find(seen.begin(), seen.end(), target) != seen.end()) return true;
            if (!install(hook, target, detour)) { dingosdk::logging::printf(dingosdk::logging::Level::error, dingosdk::logging::Channel::input, "XInput input hook failed: module=%zu target=%p", i, target); return false; }
            seen.push_back(target); return true;
        };
        if (!hook_export(h.xinput_state[i], "XInputGetState", states[i]) ||
            !hook_export(h.xinput_extended[i], MAKEINTRESOURCEA(100), extended[i]) ||
            !hook_export(h.xinput_keystroke[i], "XInputGetKeystroke", strokes[i])) return false;
        // Answers as XInput does, except for the stand-in pad while a script plays (captured_capabilities). Not needed for
        // the rest of the capture, so one that cannot be hooked is said and passed over.
        if (!hook_export(h.xinput_capabilities[i], "XInputGetCapabilities", capabilities[i]))
            dingosdk::logging::printf(dingosdk::logging::Level::warning, dingosdk::logging::Channel::input,
                "XInputGetCapabilities is not hooked (module %zu): the character room's walk may not reach a game with no controller.", i);
    }
    const auto direct = LoadLibraryExW(L"dinput8.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (direct) {
        if (prepare_standard_devices(direct))
            logging::write(logging::Level::info, logging::Channel::input, "DirectInput mouse/keyboard capture prepared before game startup.");
        else logging::write(logging::Level::warning, logging::Channel::input,
            "DirectInput startup preparation incomplete; device creation will retry the missing hooks.");
        if (!install(h.direct_create, reinterpret_cast<void*>(GetProcAddress(direct, "DirectInput8Create")),
            reinterpret_cast<void*>(captured_direct_create))) return false;
    }
    dingosdk::logging::write(dingosdk::logging::Level::info, dingosdk::logging::Channel::input, "Menu input capture installed: keyboard, raw input, XInput, DirectInput, PlayStation HID and cursor ownership.");
    return true;
}

}

namespace dingosdk::overlay {
// A plugin's overlay dialog is up: it owns the cursor and the pad. (The old name stays until
// every caller uses this one.)
void set_plugin_dialog_active(bool active) noexcept { detail::state().plugin_dialog_visible.store(active); }
bool interface_open() noexcept {
    const auto& s = detail::state();
    // A requested menu and a native hub pointer already own the interaction
    // boundary, including the interval before the next overlay render shows it.
    return detail::interactive_visible(s) || s.hub_pointer.load() || menu_open_flag().load();
}
bool text_entry_open() noexcept {
    const auto& s = detail::state();
    return s.chat_visible.load() || s.console_visible.load() || s.hub_typing.load() || s.item_search_visible.load();
}
void hide_game_buttons(std::uint16_t buttons) noexcept {
    detail::mode_hidden_buttons.store(static_cast<std::uint16_t>(buttons & ~input::menu_button), std::memory_order_relaxed);
}
void capture_challenge_menu_input(bool active,bool native_panel,bool opening_key_down) noexcept {
    detail::challenge_menu_release.store(game::owned_menu_release_latch(
        detail::challenge_menu_release.load(std::memory_order_relaxed),active,opening_key_down),std::memory_order_relaxed);
    detail::challenge_menu_capture.store(active,std::memory_order_relaxed);
    detail::challenge_native_panel.store(native_panel,std::memory_order_relaxed);
}
void hide_game_keys(std::span<const std::uint8_t> keys) noexcept {
    std::array<std::uint64_t, 4> bits{};
    for (const auto key : keys) bits[key / 64] |= std::uint64_t{1} << (key % 64);
    for (std::size_t i = 0; i < bits.size(); ++i) detail::hidden_keys[i].store(bits[i], std::memory_order_relaxed);
}
void hold_game_buttons(std::uint16_t held) noexcept {
    detail::mode_held_buttons.store(static_cast<std::uint16_t>(held & ~input::menu_button), std::memory_order_relaxed);
}
void pause_game_input(bool paused) noexcept {
    detail::mode_input_paused_until.store(paused ? GetTickCount64() + 500 : 0, std::memory_order_relaxed);
}
// (A mouse button: Windows' own state of it stops while Skate takes the mouse raw, its controller
// mode, so the buttons the raw packets last said are down count too, while those are coming.)
bool key_down(int virtual_key) noexcept {
    detail::OverlayInputAccess access;
    if ((GetAsyncKeyState(virtual_key) & 0x8000) != 0) return true;
    const unsigned bit = virtual_key == VK_LBUTTON ? 1u : virtual_key == VK_RBUTTON ? 2u : virtual_key == VK_MBUTTON ? 4u : 0u;
    if (!bit) return false;
    const auto& s = detail::state();
    const auto time = s.raw_mouse_time.load();
    return time && GetTickCount64() < time + 10000 && (s.raw_mouse_buttons.load() & bit) != 0;
}
int take_mouse_wheel() noexcept { return detail::mode_mouse_wheel.exchange(0, std::memory_order_relaxed); }
}

// Dark Pop: the local skater is in the air with the D-pad hide on; renewed every physics step (see DarkPopHide).
extern "C" void DingoSDKOverlayDarkPopAir() noexcept {
    dingosdk::overlay::detail::dark_pop_hide().until.store(GetTickCount64() + dingosdk::overlay::detail::dark_pop_air_lease, std::memory_order_relaxed);
}
// Game polls (XInput states, keystrokes, PlayStation reports) whose D-pad Dark Pop hid so far.
extern "C" std::uint64_t DingoSDKOverlayDarkPopHidden() noexcept {
    return dingosdk::overlay::detail::dark_pop_hide().hidden.load(std::memory_order_relaxed);
}
// Skate 3's turn on a grind: the right stick the game's own polls see (see GrindStickTurn). Asked for again every tick.
extern "C" void DingoSDKOverlaySetGrindStickTurn(bool on, float x, float y_add, float y_scale) noexcept {
    auto& turn = dingosdk::overlay::detail::grind_stick_turn();
    turn.x.store(x, std::memory_order_relaxed);
    turn.y_add.store(y_add, std::memory_order_relaxed);
    turn.y_scale.store(y_scale, std::memory_order_relaxed);
    // The trainer also refreshes disabled helpers. Idle deadlines must not revoke an input lease.
    turn.until.store(on ? GetTickCount64() + dingosdk::overlay::detail::stick_lease : 0, std::memory_order_relaxed);
    turn.on.store(on, std::memory_order_relaxed);
}
// What the game's last poll saw of the right stick (x, y) and the player's own right stick up / down.
extern "C" void DingoSDKOverlayGrindStickSent(float* values) noexcept {
    auto& turn = dingosdk::overlay::detail::grind_stick_turn();
    values[0] = turn.sent_x.load(std::memory_order_relaxed);
    values[1] = turn.sent_y.load(std::memory_order_relaxed);
    values[2] = turn.raw_y.load(std::memory_order_relaxed);
}
// Leaning into the ramp on a coping grind: the left stick the game's own polls see while the player's is at rest.
extern "C" void DingoSDKOverlaySetGrindStickLean(bool on, float x, float y) noexcept {
    auto& lean = dingosdk::overlay::detail::grind_stick_lean();
    lean.x.store(x == x ? x : 0.0f, std::memory_order_relaxed);
    lean.y.store(y == y ? y : 0.0f, std::memory_order_relaxed);
    lean.until.store(on ? GetTickCount64() + dingosdk::overlay::detail::stick_lease : 0, std::memory_order_relaxed);
    lean.on.store(on, std::memory_order_relaxed);
}
// The player's own left stick as the game's last poll had it, while the lean is on (false: it is off, read the controller).
extern "C" bool DingoSDKOverlayGrindStickLeanRaw(float* values) noexcept {
    auto& lean = dingosdk::overlay::detail::grind_stick_lean();
    if (!lean.on.load(std::memory_order_relaxed) || GetTickCount64() >= lean.until.load(std::memory_order_relaxed)) return false;
    values[0] = lean.raw_x.load(std::memory_order_relaxed);
    values[1] = lean.raw_y.load(std::memory_order_relaxed);
    return true;
}
// How many of the game's polls were given the lean so far.
extern "C" std::uint64_t DingoSDKOverlayGrindStickLeaned() noexcept {
    return dingosdk::overlay::detail::grind_stick_lean().given.load(std::memory_order_relaxed);
}
// How many of the game's polls were given a made-up right stick so far.
extern "C" std::uint64_t DingoSDKOverlayGrindStickMirrored() noexcept {
    return dingosdk::overlay::detail::grind_stick_mirrored().load(std::memory_order_relaxed);
}
extern "C" void DingoSDKOverlaySetGamepadFilter(dingosdk::overlay::GamepadFilter filter) {
    dingosdk::overlay::detail::gamepad_filter().store(filter, std::memory_order_release);
}

extern "C" void DingoSDKOverlaySetBmxInputCapture(bool active) {
    using namespace dingosdk::overlay::detail;
    const auto& s = state();
    const bool alive = s.started.load(std::memory_order_relaxed) && !s.stop.load(std::memory_order_relaxed) &&
        !s.failed.load(std::memory_order_relaxed);
    const auto until = active && alive ? GetTickCount64() + dingosdk::input::bmx_capture_lease_ms : 0;
    (void)bmx_capture_until.exchange(until, std::memory_order_acq_rel);
}

extern "C" void DingoSDKOverlaySetBmxInteractionCapture(bool active) {
    using namespace dingosdk::overlay::detail;
    const auto& s=state();
    const bool alive=s.started.load(std::memory_order_relaxed)&&!s.stop.load(std::memory_order_relaxed)&&
        !s.failed.load(std::memory_order_relaxed);
    const auto until = active && alive ? GetTickCount64() + dingosdk::input::bmx_capture_lease_ms : 0;
    (void)bmx_interaction_until.exchange(until, std::memory_order_acq_rel);
}

extern "C" void DingoSDKOverlaySetBmxQuickSwitchCapture(bool active) {
    using namespace dingosdk::overlay::detail;
    const auto& s=state();
    const bool alive=s.started.load(std::memory_order_relaxed)&&!s.stop.load(std::memory_order_relaxed)&&
        !s.failed.load(std::memory_order_relaxed);
    const auto until = active && alive ? GetTickCount64() + dingosdk::input::bmx_capture_lease_ms : 0;
    (void)bmx_quick_switch_until.exchange(until, std::memory_order_acq_rel);
}
