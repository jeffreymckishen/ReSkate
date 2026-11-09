#pragma once

#if defined(DINGOSDK_DEV_TOOLS)
#define DINGOSDK_NATIVE_SETTINGS_OBSERVER_AVAILABLE 1
#include <cstdint>
#include <string>

namespace dingosdk {
// Development-only, explicit pre-resume observation. No native result or
// production local-settings authority is changed by these hooks.
bool start_native_settings_observer(std::uintptr_t image_base, std::string& error) noexcept;
}
#endif
