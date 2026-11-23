#include "Extension/UI/Overlay/overlay_internal.h"
#include "Extension/UI/Overlay/input_capture.h"
#include "Extension/UI/Overlay/scripted_pad.h"
#include "Extension/Throwdowns/throwdown_kit.h"
#include "Extension/Skater/native_input_pulse.h"
#include "Engine/Core/Log/logging.h"
#include <cstdio>
#include <cstdlib>

namespace {
[[noreturn]] void unrelated_entry() {
    std::fputs("FAIL unrelated UI or hook entry reached\n", stderr);
    std::abort();
}
}
// Source inclusion still names these unrelated leaves. Keep their fail-fast
// definitions separate so optimization does not diagnose the unused UI as unreachable.
namespace dingosdk::logging {
bool enabled(Level) noexcept { unrelated_entry(); }
void write(Level, Context, Channel, std::string_view) noexcept { unrelated_entry(); }
void write(Level, Channel, std::string_view) noexcept { unrelated_entry(); }
void printf(Level, Channel, const char*, ...) noexcept { unrelated_entry(); }
}
namespace dingosdk::overlay::detail {
thread_local unsigned overlay_input_access{};
State& state() { unrelated_entry(); }
bool install(Hook&, void*, void*) { unrelated_entry(); }
bool interactive_visible(const State&) { unrelated_entry(); }
bool owns_menu_cursor(const State&) { unrelated_entry(); }
}
namespace dingosdk::overlay {
bool scripted_pad_active() noexcept { unrelated_entry(); }
bool scripted_pad(DWORD, XINPUT_STATE&, input::PadAuthorship*, bool) noexcept { unrelated_entry(); }
bool held_stick(int&, SHORT&) noexcept { unrelated_entry(); }
bool scripted_buttons(WORD&) noexcept { unrelated_entry(); }
bool stand_in_connected() noexcept { unrelated_entry(); }
}
namespace dingosdk::multiplayer {
bool native_throwdown_gameplay_input_allowed() noexcept { unrelated_entry(); }
}
namespace dingosdk::throwdowns::kit {
Match match() noexcept { unrelated_entry(); }
}
namespace dingosdk::native_input_pulse {
void begin(bool, std::uint32_t, Poll&) noexcept { unrelated_entry(); }
void prepare_finish(Poll&) noexcept { unrelated_entry(); }
void finish(Poll&, bool, std::uint32_t, DWORD, std::uint64_t, DWORD, const XINPUT_GAMEPAD&,
    DWORD, XINPUT_STATE*, bool, std::uint64_t, bool) noexcept { unrelated_entry(); }
}
