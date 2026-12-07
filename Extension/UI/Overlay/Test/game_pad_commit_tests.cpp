#include <Windows.h>
#include <Xinput.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string_view>

// BMX: the game's XInput read (captured_xinput) through the real commit path. Unlike
// menu_gating_source_tests, the input source's publication gate, its capture finalizer and the
// input pulse's finish_staged are the actual ones, so a stale stage really gives the game the
// pulse's one neutral report. The poll's own retirement of a plugin's pad replacement must not
// be taken for such a foreign change.
#if !defined(DINGOSDK_INPUT_SOURCE_TEST)
#error "game_pad_commit needs DINGOSDK_INPUT_SOURCE_TEST for the source's test clock"
#endif

namespace {
ULONGLONG fixture_now = 1000;
bool fixture_foreground_ours = true;
// Stand-in window handles, never dereferenced: input_capture.cpp only asks which process owns
// the window in front, so the fixture decides whether plugin output is allowed without a window.
const HWND fixture_window = reinterpret_cast<HWND>(std::uintptr_t{0x5a50});
const HWND foreign_window = reinterpret_cast<HWND>(std::uintptr_t{0x5a60});
ULONGLONG WINAPI fixture_tick_count() noexcept { return fixture_now; }
HWND WINAPI fixture_foreground_window() noexcept { return fixture_foreground_ours ? fixture_window : foreign_window; }
DWORD WINAPI fixture_window_thread_process(HWND window, LPDWORD process) noexcept {
    if (window != fixture_window && window != foreign_window) return 0;
    // Another process's window: any id but ours.
    if (process) *process = window == fixture_window ? GetCurrentProcessId() : GetCurrentProcessId() ^ 0x4u;
    return GetCurrentThreadId();
}
}
#define GetTickCount64 fixture_tick_count
#define GetForegroundWindow fixture_foreground_window
#define GetWindowThreadProcessId fixture_window_thread_process
#include "Extension/UI/Overlay/input_capture.cpp"
#undef GetWindowThreadProcessId
#undef GetForegroundWindow
#undef GetTickCount64
#include "Extension/Input/input_source_environment.h"
#include "Extension/Skater/native_input_pulse_environment.h"
#include "Extension/Skater/actor_control.h"

// The source's facts admit and run on the fixture clock. No lease is requested, so the source
// stays unarmed and its finalizer hands back the wrapper's report.
namespace dingosdk::native_input_source::environment {
Facts sample() noexcept { return {fixture_now, GetCurrentThreadId(), true, true, true, true}; }
bool trusted_capture() noexcept { return false; }
std::uint64_t test_tick_now() noexcept { return fixture_now; }
std::uint32_t test_tick_thread() noexcept { return GetCurrentThreadId(); }
}
// The pulse's facts admit too. No pulse is requested, so the pulse holds no claim and its
// finish_staged only decides between the staged report and the stale-stage neutral one.
namespace dingosdk::native_input_pulse::environment {
std::uint64_t now() noexcept { return fixture_now; }
DWORD thread() noexcept { return GetCurrentThreadId(); }
bool focused() noexcept { return true; }
bool gameplay() noexcept { return true; }
bool menu_closed() noexcept { return true; }
bool interference_clear() noexcept { return true; }
}
// The pulse links against the native actor services; with no request none is reached, and each refuses.
namespace dingosdk::actor_control_native {
bool acquire(std::uint64_t, std::uint64_t, Admission, Actor& actor, Reason& reason, Continuity) noexcept {
    actor = {}; reason = Reason::unavailable; return false;
}
bool inspect(std::uint64_t, std::uint64_t, const Actor&, Actor& actor, State& state, Reason& reason,
    Observation& observation, bool) noexcept {
    actor = {}; state = {}; reason = Reason::unavailable; observation = {}; return false;
}
bool enter(std::uint64_t, std::uint64_t, const Actor&, actor_control::Call&, Observation& observation) noexcept {
    observation = {}; return false;
}
bool retire(std::uint64_t, std::uint64_t, const Actor&, bool) noexcept { return false; }
bool enable_clock(std::uint64_t, std::uint64_t, const Actor&, Reason& reason) noexcept {
    reason = Reason::unavailable; return false;
}
bool read_clock(std::uint64_t, std::uint64_t, const Actor&, Clock& value) noexcept { value = {}; return false; }
bool disable_clock(std::uint64_t, std::uint64_t, const Actor&) noexcept { return false; }
}
// The overlay, throwdown, scripted-pad, multiplayer and logging stubs, as menu_gating_source_tests has them.
namespace dingosdk::overlay::detail {
thread_local unsigned overlay_input_access{};
State& state() { static auto* value = new State; return *value; }
bool owns_menu_cursor(const State&) { return false; }
bool interactive_visible(const State&) { return false; }
bool install(Hook&, void*, void*) { return false; }
}
namespace dingosdk::throwdowns::kit {
Match match() noexcept { return {}; }
}
namespace dingosdk::overlay {
bool scripted_pad(DWORD, XINPUT_STATE&, bool* sdk_written) noexcept {
    if (sdk_written) *sdk_written = false;
    return false;
}
bool held_stick(int&, SHORT&) noexcept { return false; }
bool scripted_pad_active() noexcept { return false; }
bool scripted_buttons(WORD&) noexcept { return false; }
bool stand_in_connected() noexcept { return false; }
}
namespace dingosdk::multiplayer {
bool native_throwdown_gameplay_input_allowed() noexcept { return true; }
}
namespace dingosdk::logging {
bool enabled(Level) noexcept { return false; }
void write(Level, Context, Channel, std::string_view) noexcept {}
void write(Level, Channel, std::string_view) noexcept {}
void printf(Level, Channel, const char*, ...) noexcept {}
}

namespace {
using namespace dingosdk;
namespace capture = dingosdk::overlay::detail;
namespace menu = dingosdk::native_menu_observation;
namespace source = dingosdk::native_input_source;

// The physical pad: buttons, a trigger and two stick axes, so neither a replacement nor the
// all-neutral report can be mistaken for it.
constexpr WORD physical_buttons = XINPUT_GAMEPAD_A | XINPUT_GAMEPAD_START;
constexpr DWORD physical_packet = 7;
DWORD WINAPI fake_xinput(DWORD, XINPUT_STATE* output) {
    *output = {};
    output->dwPacketNumber = physical_packet;
    output->Gamepad.wButtons = physical_buttons;
    output->Gamepad.bLeftTrigger = 30;
    output->Gamepad.sThumbLX = 5000;
    output->Gamepad.sThumbRY = -4000;
    return ERROR_SUCCESS;
}
// A plugin's replacement: X, the left trigger and the left stick. Start is not in it.
constexpr input::PadOutput replacement{XINPUT_GAMEPAD_X, 200, 0, 12000, -12000, 0, 0};

unsigned checks{};
struct Read {
    DWORD result{};
    XINPUT_STATE state{};
};
void check(bool value, const char* why, const Read* read = nullptr) {
    ++checks;
    if (value) return;
    std::fprintf(stderr, "FAIL %s\n", why);
    if (read) {
        const auto& g = read->state.Gamepad;
        std::fprintf(stderr, "  result=%lu packet=%lu buttons=0x%04x lt=%u rt=%u lx=%d ly=%d rx=%d ry=%d\n",
            read->result, read->state.dwPacketNumber, g.wButtons, g.bLeftTrigger, g.bRightTrigger,
            g.sThumbLX, g.sThumbLY, g.sThumbRX, g.sThumbRY);
    }
    std::exit(1);
}
Read poll() {
    Read read;
    read.state.dwPacketNumber = 0xdead;
    read.result = capture::captured_xinput<0>(0, &read.state);
    return read;
}
bool physical(const Read& read) {
    const auto& g = read.state.Gamepad;
    return read.result == ERROR_SUCCESS && g.wButtons == physical_buttons && g.bLeftTrigger == 30 &&
        g.bRightTrigger == 0 && g.sThumbLX == 5000 && g.sThumbLY == 0 && g.sThumbRX == 0 && g.sThumbRY == -4000;
}
// filter_pad takes every value from the replacement, but keeps the physical pad's Start.
bool replaced(const Read& read) {
    const auto& g = read.state.Gamepad;
    return read.result == ERROR_SUCCESS && g.wButtons == (XINPUT_GAMEPAD_X | XINPUT_GAMEPAD_START) &&
        g.bLeftTrigger == 200 && g.bRightTrigger == 0 && g.sThumbLX == 12000 && g.sThumbLY == -12000 &&
        g.sThumbRX == 0 && g.sThumbRY == 0;
}
// Plugin output is allowed: our window is in front and the game's menu is published closed.
void allow_output() {
    fixture_foreground_ours = true;
    menu::publish(menu::State::closed, fixture_now);
}
void write_replacement() {
    check(source::write_pad_output("fixture", 0, replacement, fixture_now).empty(), "the fixture's replacement is written");
}

void plain() {
    for (int i = 0; i < 4; ++i) {
        fixture_now += 16;
        const auto read = poll();
        check(physical(read), "with nothing active the game gets its physical pad", &read);
        check(read.state.dwPacketNumber == physical_packet, "with nothing active the game gets the physical packet number", &read);
    }
}
void replacement_expiry() {
    allow_output();
    write_replacement();
    auto read = poll();
    check(replaced(read), "a live replacement reaches the game", &read);
    fixture_now += input::PadOutputs::lifetime_ms;
    allow_output();
    const auto before = source::publication_revision();
    read = poll();
    check(source::publication_revision() > before, "the poll that retired the expired replacement published");
    check(physical(read), "the poll that retires an expired replacement gives the game its physical pad", &read);
    fixture_now += 16;
    allow_output();
    read = poll();
    check(physical(read), "after the expiry the game keeps its physical pad", &read);
}
void replacement_refused() {
    allow_output();
    write_replacement();
    auto read = poll();
    check(replaced(read), "a live replacement reaches the game", &read);
    // Still well inside its lifetime: only the refusal retires it.
    fixture_now += 16;
    fixture_foreground_ours = false;
    const auto before = source::publication_revision();
    read = poll();
    check(source::publication_revision() > before, "the poll that refused the replacement published its retirement");
    check(physical(read), "the poll that refuses a replacement gives the game its physical pad", &read);
    fixture_now += 16;
    allow_output();
    read = poll();
    check(physical(read), "a refused replacement is not replayed when output is allowed again", &read);
}
// A plugin's pause hands the game only its Start, as menu_gating_source_tests has it, also on the
// first poll after a replacement was written (that poll retires the replacement).
void held() {
    allow_output();
    write_replacement();
    overlay::pause_game_input(true);
    for (int i = 0; i < 2; ++i) {
        const auto read = poll();
        check(read.result == ERROR_SUCCESS && read.state.Gamepad.wButtons == XINPUT_GAMEPAD_START,
            "a paused input gives the game only its Start", &read);
        fixture_now += 16;
    }
    overlay::pause_game_input(false);
    allow_output();
    const auto read = poll();
    check(physical(read), "after the pause the old replacement is not replayed", &read);
}
}

int main(int argc, char** argv) {
    if (argc != 2) { std::fputs("one game_pad_commit scenario required\n", stderr); return 2; }
    capture::input_hooks().xinput_state[0].original = reinterpret_cast<void*>(&fake_xinput);
    const std::string_view scenario(argv[1]);
    if (scenario == "plain") plain();
    else if (scenario == "replacement_expiry") replacement_expiry();
    else if (scenario == "replacement_refused") replacement_refused();
    else if (scenario == "held") held();
    else { std::fputs("unknown game_pad_commit scenario\n", stderr); return 2; }
    std::printf("game_pad_commit %s checks=%u\n", argv[1], checks);
    return 0;
}
