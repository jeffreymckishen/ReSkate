// Keep aborting provider leaves in a separate object: the production wrapper
// must compile against their real returning contracts, not inferred noreturn.
#include "Engine/Game/World/world_model.h"
#include "Engine/Core/Hooks/hooks.h"
#include "Engine/Core/Log/logging.h"
#include "Engine/Core/Debug/trace.h"
#include "Engine/Core/Debug/crash_report.h"
#include "Engine/Vfs/mod_catalog.h"
#include "Extension/Assets/map_download.h"
#include "Extension/Boot/exit_watch.h"

namespace fixture { [[noreturn]] void unexpected() noexcept; }
// Refusal/lock contention must stop before every one of these leaves. None
// fabricates a successful native description, hook, log sink or provider result.
namespace dingosdk {
WorldDescription read_world_description(HANDLE, std::uintptr_t) { fixture::unexpected(); }
HookStatus WINAPI hook_prepare(void*, void*, void**) { fixture::unexpected(); }
HookStatus WINAPI hook_enable(void*) { fixture::unexpected(); }
HookStatus WINAPI hook_remove(void*) { fixture::unexpected(); }
HookFailure hook_last_failure() noexcept { fixture::unexpected(); }
}
namespace dingosdk::logging {
bool enabled(Level) noexcept { fixture::unexpected(); }
void write(Level, Channel, std::string_view) noexcept { fixture::unexpected(); }
void write(Level, Context, Channel, std::string_view) noexcept { fixture::unexpected(); }
}
namespace dingosdk::mods {
const Catalog& catalog(const MergeObserver&) noexcept { fixture::unexpected(); }
const Mod* mod_registering(const Catalog&, std::string_view) noexcept { fixture::unexpected(); }
}
namespace dingosdk::trace {
FramePacing take_frame_pacing() noexcept { fixture::unexpected(); }
void flush(std::chrono::milliseconds) noexcept { fixture::unexpected(); }
void record(std::string_view, std::string_view, std::chrono::milliseconds, bool, Tags, Measurements) noexcept {
    fixture::unexpected();
}
}
namespace dingosdk::crash_report {
void set_destination(std::wstring_view) noexcept { fixture::unexpected(); }
bool capture_stuck_load(std::wstring_view, DWORD) noexcept { fixture::unexpected(); }
}
namespace dingosdk::map_download {
View view() { fixture::unexpected(); }
}
namespace dingosdk::exit_watch {
void when_closing(CloseNotice) noexcept { fixture::unexpected(); }
}
