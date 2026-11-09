#include "Extension/Boot/native_settings_observer.h"
#include "Extension/Boot/native_settings_observer_detours.h"
#include "Engine/Game/Profile/local_settings_observer_policy.h"
#if defined(DINGOSDK_DEV_TOOLS) || defined(DINGOSDK_NATIVE_SETTINGS_OBSERVER_AVAILABLE)
#error Production headers must not expose native settings research declarations.
#endif
int main() { return 0; }
