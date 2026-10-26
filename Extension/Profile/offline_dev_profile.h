#pragma once
#include <cstdint>
#include <string>

namespace dingosdk {
// Local storage for an isolated offline development launch (--offline with --dev-data-root).
// There the game's primary user is a Guest with no account provider, and the game's settings gate
// refuses it local storage, so the first settings query never loads and the game waits on it: MPR
// stays on "Loading...". This answers that gate for the real primary Guest at its two inspected
// callers, and lets the game configure its storage only for a path inside the development data
// root. Any other launch keeps the game's own answers and installs nothing.
bool initialize_offline_dev_profile(std::uintptr_t image_base) noexcept;
// One line of state and counters, for diagnostics.
std::string offline_dev_profile_status();
}
