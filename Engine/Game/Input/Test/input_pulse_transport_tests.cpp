#include "Extension/Skater/native_input_pulse_transport.h"
#include <array>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <iostream>

namespace {
bool held{};
unsigned checks{};
void check(bool value, const char* why) {
    ++checks;
    if (!value) { std::cerr << "input pulse transport: " << why << '\n'; std::exit(1); }
}
}
namespace dingosdk::native_input_source {
bool publication_held() noexcept { return held; }
}
int main() {
    namespace transport = dingosdk::native_input_pulse::transport;
    struct Buffer { XINPUT_STATE state{}; std::array<unsigned char, 16> tail; } buffer;
    buffer.tail.fill(0xa5);
    const auto tail = buffer.tail;
    const XINPUT_STATE report{0x12345678, {0x8000, 22, 123, -32768, 32767, -1234, 2345}};
    check(!transport::write(&buffer.state, report) && buffer.state.dwPacketNumber == 0,
        "actual transport refuses outside publication ownership without touching the buffer");
    held = true;
    check(transport::write(&buffer.state, report) && std::memcmp(&buffer.state, &report, sizeof(report)) == 0 && buffer.tail == tail,
        "actual transport copies exactly the ordinary report and preserves trailing GetStateEx fields");
    XINPUT_STATE copied{};
    check(transport::read(&buffer.state, copied) && std::memcmp(&copied, &report, sizeof(report)) == 0,
        "actual protected read copies the complete report");
    check(!transport::read(nullptr, copied) && !transport::write(nullptr, report), "null buffers refuse");
    auto* invalid = reinterpret_cast<XINPUT_STATE*>(static_cast<std::uintptr_t>(1));
    check(!transport::read(invalid, copied) && !transport::write(invalid, report), "inaccessible buffers refuse through SEH");

    SYSTEM_INFO info{}; GetSystemInfo(&info);
    const auto page = static_cast<std::size_t>(info.dwPageSize);
    auto* memory = static_cast<unsigned char*>(VirtualAlloc(nullptr, page * 2, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
    check(memory != nullptr, "fault fixture allocated isolated pages");
    DWORD previous{};
    check(VirtualProtect(memory + page, page, PAGE_NOACCESS, &previous) != FALSE, "fault fixture protects only its own second page");
    auto* crossing = reinterpret_cast<XINPUT_STATE*>(memory + page - sizeof(DWORD));
    check(!transport::write(crossing, report) && !transport::read(crossing, copied),
        "a potentially partial cross-page copy returns failure rather than a success witness");
    check(VirtualFree(memory, 0, MEM_RELEASE) != FALSE, "fault fixture releases only its own allocation");
    std::cout << "input_pulse_transport checks=" << checks << '\n';
}
