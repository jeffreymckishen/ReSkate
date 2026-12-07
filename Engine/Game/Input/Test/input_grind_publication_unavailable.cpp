// BMX's stub file for upstream's two tests that compile the whole of input_capture.cpp.
// Linked by:
// - dingosdk_grind_input_publication_tests, beside grind_input_publication_tests.cpp,
//   grind_input_publication_stubs.cpp and the real native_input_source.cpp and
//   native_menu_observation.cpp, with DINGOSDK_INPUT_SOURCE_TEST defined for every source;
// - dingosdk_menu_gating_source_tests, beside menu_gating_source_tests.cpp and the real
//   native_menu_observation.cpp. That test defines DINGOSDK_INPUT_SOURCE_TEST inside its own
//   TU only, and stubs the source's gate there.
// Upstream's files already define the overlay state and hooks, owns_menu_cursor, the TLS
// input access count, the scripted pad, logging, the throwdown match and the throwdown
// gameplay check, so none of those may be defined here. This file adds only what BMX's part
// of input_capture.cpp references: the input pulse, which neither target links, and the
// native owner checks and window test of BMX's board handoffs. Both targets need the same
// set today, so nothing here is guarded by DINGOSDK_INPUT_SOURCE_TEST. Do not link the
// logging library into either target: both define their own logging functions.
// BMX's dingosdk_game_pad_commit_tests links the real input pulse beside this file and defines
// DINGOSDK_GAME_PAD_COMMIT_REAL_PULSE, which leaves out only the pass-through pulse below.
#include "Engine/Core/Debug/crash_report.h"
#include "Engine/Core/Debug/trace.h"
#include "Extension/UI/Overlay/overlay_internal.h"
#include "Extension/UI/Overlay/cursor.h"
#include "Extension/Skater/no_bail.h"
#include "Extension/Input/input_publication.h"
#include "Extension/Skater/native_input_pulse.h"
#include <Windows.h>
#include <Xinput.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>

namespace {
[[noreturn]] void unavailable(const char* name) noexcept {
    std::fputs("Unrelated native/UI path reached by an input capture regression: ", stderr);
    std::fputs(name, stderr); std::fputc('\n', stderr);
    std::abort();
}
}
// The input pulse holds no claim in these tests. Its wrapper hooks pass the report through:
// the staged candidate is what the game gets, as when no pulse is active.
#if !defined(DINGOSDK_GAME_PAD_COMMIT_REAL_PULSE)
namespace dingosdk::native_input_pulse {
Poll::~Poll() {}
void begin(bool, std::uint32_t, Poll&) noexcept {}
void prepare_finish(Poll&) noexcept {}
DWORD finish_staged(Poll&, const native_input_source::PublicationScope&, bool, std::uint32_t,
    DWORD, std::uint64_t, DWORD, const XINPUT_GAMEPAD&, DWORD returned_result,
    const XINPUT_STATE& candidate, std::uint64_t, XINPUT_STATE* output, bool, bool) noexcept {
    if (output && returned_result == ERROR_SUCCESS) *output = candidate;
    return returned_result;
}
void finish_private(Poll&, bool, std::uint32_t, DWORD, std::uint64_t, DWORD, const XINPUT_GAMEPAD&,
    DWORD, XINPUT_STATE*, bool) noexcept {}
}
#endif
// BMX's board handoffs ask whether the game window is in front; no test drives a handoff.
namespace dingosdk::overlay::detail {
bool game_window_foreground(HWND) { unavailable("overlay::detail::game_window_foreground"); }
}
namespace dingosdk {
bool inspect_no_bail_owner(std::uintptr_t, std::uintptr_t, NoBailSkater&, bool&) noexcept {
    unavailable("inspect_no_bail_owner");
}
bool inspect_bmx_switch_admission_owner(std::uintptr_t, std::uintptr_t,
    NoBailSkater&, BmxSwitchAdmissionProtection&) noexcept {
    unavailable("inspect_bmx_switch_admission_owner");
}
bool try_no_bail_skater(std::uintptr_t, NoBailSkater&, std::uintptr_t&) noexcept {
    unavailable("try_no_bail_skater");
}
}

// No input capture test may start crash collection or timing traces.
namespace dingosdk::crash_report {
StartResult start(const std::filesystem::path&) noexcept { unavailable("crash_report::start"); }
void stop() noexcept { unavailable("crash_report::stop"); }
void capture(EXCEPTION_POINTERS*) noexcept { unavailable("crash_report::capture"); }
}
namespace dingosdk::trace {
bool start() noexcept { unavailable("trace::start"); }
}