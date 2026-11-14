#include "Engine/Core/Debug/crash_report.h"
#include "Engine/Core/Debug/trace.h"
#include "Extension/UI/Overlay/overlay_internal.h"
#include "Extension/UI/Overlay/input_capture.h"
#include "Extension/UI/Overlay/cursor.h"
#include "Extension/Skater/no_bail.h"
#include "Extension/Skater/actor_control.h"
#include "Extension/Skater/native_input_pulse_environment.h"
#include <atomic>
#include <cstdio>
#include <cstdlib>

extern "C" ULONGLONG WINAPI hid_capture_fixture_now() noexcept;

namespace {
std::atomic<unsigned> unavailable_calls{};
[[noreturn]] void unavailable(const char* name) noexcept {
    unavailable_calls.fetch_add(1);
    std::fputs("Unrelated native/UI path reached by constructed HID regression: ", stderr);
    std::fputs(name, stderr); std::fputc('\n', stderr);
    std::abort();
}
}
extern "C" unsigned hid_capture_unavailable_calls() noexcept { return unavailable_calls.load(); }

namespace dingosdk::overlay::detail {
// Production defines this in its device reader; this fixture opens no reader.
thread_local unsigned overlay_input_access = 0;
bool install(Hook&, void*, void*) { unavailable("overlay::detail::install"); }
bool interactive_visible(const State&) { unavailable("overlay::detail::interactive_visible"); }
bool game_window_foreground(HWND) { unavailable("overlay::detail::game_window_foreground"); }
}
namespace dingosdk::multiplayer {
bool native_throwdown_gameplay_input_allowed() noexcept { unavailable("multiplayer::native_throwdown_gameplay_input_allowed"); }
}
namespace dingosdk {
bool inspect_no_bail_owner(std::uintptr_t, std::uintptr_t, NoBailSkater&, bool&) noexcept {
    unavailable("inspect_no_bail_owner");
}
bool inspect_bmx_switch_admission_owner(std::uintptr_t, std::uintptr_t,
    NoBailSkater&, BmxSwitchAdmissionProtection&) noexcept {
    unavailable("inspect_bmx_switch_admission_owner");
}
bool try_no_bail_skater(std::uintptr_t, NoBailSkater&, std::uintptr_t&) noexcept { unavailable("try_no_bail_skater"); }
}

// Link the real publication gate. Its actor and environment admission paths
// remain unavailable; no successful game, focus or ownership guard is invented.
namespace dingosdk::native_input_pulse::environment {
std::uint64_t now() noexcept { return hid_capture_fixture_now(); }
DWORD thread() noexcept { unavailable("native_input_pulse::environment::thread"); }
bool focused() noexcept { unavailable("native_input_pulse::environment::focused"); }
bool gameplay() noexcept { unavailable("native_input_pulse::environment::gameplay"); }
bool menu_closed() noexcept { unavailable("native_input_pulse::environment::menu_closed"); }
bool interference_clear() noexcept { unavailable("native_input_pulse::environment::interference_clear"); }
}
namespace dingosdk::actor_control_native {
bool acquire(std::uint64_t, std::uint64_t, Admission, Actor&, Reason&, Continuity) noexcept { unavailable("actor_control_native::acquire"); }
bool inspect(std::uint64_t, std::uint64_t, const Actor&, Actor&, State&, Reason&, Observation&, bool) noexcept {
    unavailable("actor_control_native::inspect");
}
bool enter(std::uint64_t, std::uint64_t, const Actor&, actor_control::Call&, Observation&) noexcept { unavailable("actor_control_native::enter"); }
bool retire(std::uint64_t, std::uint64_t, const Actor&, bool) noexcept { unavailable("actor_control_native::retire"); }
bool enable_clock(std::uint64_t, std::uint64_t, const Actor&, Reason&) noexcept { unavailable("actor_control_native::enable_clock"); }
bool read_clock(std::uint64_t, std::uint64_t, const Actor&, Clock&) noexcept { unavailable("actor_control_native::read_clock"); }
bool disable_clock(std::uint64_t, std::uint64_t, const Actor&) noexcept { unavailable("actor_control_native::disable_clock"); }
}

// Ordinary in-memory logging is genuine; crash collection and tracing never run.
namespace dingosdk::crash_report {
StartResult start(const std::filesystem::path&) noexcept { unavailable("crash_report::start"); }
void stop() noexcept { unavailable("crash_report::stop"); }
void capture(EXCEPTION_POINTERS*) noexcept { unavailable("crash_report::capture"); }
}
namespace dingosdk::trace {
bool start() noexcept { unavailable("trace::start"); }
}
