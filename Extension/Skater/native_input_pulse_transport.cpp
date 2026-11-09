#include "native_input_pulse_transport.h"
#include "Extension/Input/input_publication.h"

namespace dingosdk::native_input_pulse::transport {
bool read(const XINPUT_STATE* source, XINPUT_STATE& target) noexcept {
    if (!source) return false;
    __try { target = *source; return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
bool write(XINPUT_STATE* destination, const XINPUT_STATE& value) noexcept {
    if (!destination || !native_input_source::publication_held()) return false;
    __try { *destination = value; return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
}
