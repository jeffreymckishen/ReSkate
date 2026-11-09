#pragma once
#include <Windows.h>
#include <Xinput.h>

namespace dingosdk::native_input_pulse::transport {
// Fixed bounded POD leaves, not configurable callbacks. Tests link controlled
// failures at this boundary; production copies only one XINPUT_STATE.
bool read(const XINPUT_STATE*, XINPUT_STATE&) noexcept;
bool write(XINPUT_STATE*, const XINPUT_STATE&) noexcept;
}
