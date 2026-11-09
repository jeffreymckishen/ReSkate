#include "native_input_pulse_environment.h"
#include "Extension/Input/native_input_source.h"
#include "Extension/UI/Overlay/overlay.h"
#include "Extension/UI/Overlay/input_capture.h"
#include "Extension/UI/NativeMenu/throwdown_menu.h"

namespace dingosdk::native_input_pulse::environment {
std::uint64_t now() noexcept { return GetTickCount64(); }
DWORD thread() noexcept { return GetCurrentThreadId(); }
bool focused() noexcept {
    DWORD process{};
    const auto window = GetForegroundWindow();
    return window && GetWindowThreadProcessId(window, &process) && process == GetCurrentProcessId();
}
bool gameplay() noexcept { return multiplayer::native_throwdown_gameplay_input_allowed(); }
bool menu_closed() noexcept {
    // Overlay state cannot establish whether the native settings menu is shut.
    return !overlay::interface_open() && native_input_source::native_menu_closed(GetTickCount64());
}
bool interference_clear() noexcept { return overlay::detail::passive_source_available(); }
}
