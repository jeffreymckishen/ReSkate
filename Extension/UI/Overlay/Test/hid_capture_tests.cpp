#include <Windows.h>
#include <cstdint>

extern "C" ULONGLONG WINAPI hid_capture_fixture_now() noexcept;
extern "C" HWND WINAPI hid_capture_fixture_foreground() noexcept;
extern "C" UINT WINAPI hid_capture_fixture_raw_info(HANDLE, UINT, LPVOID, PUINT);
extern "C" UINT WINAPI hid_capture_fixture_raw_data(HRAWINPUT, UINT, LPVOID, PUINT, UINT);

// Exercise the installed adapters' bodies without installing a hook, opening a
// device, or borrowing the desktop's foreground window or clock.
#ifndef DINGOSDK_HID_CAPTURE_SOURCE
#define DINGOSDK_HID_CAPTURE_SOURCE "Extension/UI/Overlay/input_capture.cpp"
#endif
#define GetTickCount64 hid_capture_fixture_now
#define GetForegroundWindow hid_capture_fixture_foreground
#define GetRawInputDeviceInfoW hid_capture_fixture_raw_info
#define GetRawInputData hid_capture_fixture_raw_data
#include DINGOSDK_HID_CAPTURE_SOURCE
#undef GetRawInputData
#undef GetRawInputDeviceInfoW
#undef GetForegroundWindow
#undef GetTickCount64

#include <algorithm>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <initializer_list>
#include <stdexcept>

extern "C" unsigned hid_capture_unavailable_calls() noexcept;

namespace hid_capture_fixture {
namespace detail = dingosdk::overlay::detail;
namespace pulse = dingosdk::native_input_pulse;
constexpr DWORD report_size = 78;
constexpr DWORD read_capacity = report_size + 4;
using Buffer = std::array<std::uint8_t, report_size + 8>;
std::uint64_t now{};
bool menu_owned{};
unsigned checks{}, filter_calls{}, io_calls{}, completion_calls{}, io_violations{};
unsigned raw_data_calls{}, raw_buffer_calls{}, raw_info_calls{};
unsigned direct_state_calls{}, direct_data_calls{};
DWORD direct_flags{};
unsigned observed_slot{};
std::uint16_t observed_buttons{};
bool filter_bypass{};
int device_token{};
HANDLE device() noexcept { return &device_token; }

void check(bool value, const char* why) {
    ++checks;
    if (!value) throw std::runtime_error(why);
}

// A separate CRC oracle also checks the standard check vector. It never calls
// the report writer whose transport checksum is under test.
std::uint32_t crc32(const std::uint8_t* bytes, std::size_t size) noexcept {
    static const auto table = [] {
        std::array<std::uint32_t, 256> value{};
        for (std::size_t i = 0; i < value.size(); ++i) {
            auto row = static_cast<std::uint32_t>(i);
            for (unsigned bit = 0; bit < 8; ++bit)
                row = (row >> 1) ^ ((row & 1) ? 0xedb88320u : 0);
            value[i] = row;
        }
        return value;
    }();
    std::uint32_t value = 0xffffffffu;
    for (std::size_t i = 0; i < size; ++i)
        value = table[(value ^ bytes[i]) & 0xffu] ^ (value >> 8);
    return value ^ 0xffffffffu;
}

std::uint32_t report_crc(const Buffer& report) noexcept {
    std::array<std::uint8_t, 75> framed{};
    framed[0] = 0xa1;
    std::copy_n(report.begin(), 74, framed.begin() + 1);
    return crc32(framed.data(), framed.size());
}

void write_crc(Buffer& report) noexcept {
    const auto value = report_crc(report);
    for (unsigned byte = 0; byte < 4; ++byte)
        report[74 + byte] = static_cast<std::uint8_t>(value >> (byte * 8));
}

void check_crc(const Buffer& report) {
    std::uint32_t stored{};
    for (unsigned byte = 0; byte < 4; ++byte)
        stored |= static_cast<std::uint32_t>(report[74 + byte]) << (byte * 8);
    check(stored == report_crc(report), "The returned Bluetooth report has its own current wire CRC");
}

struct Report {
    Buffer bytes{};
    dingosdk::PlayStationPad kind = dingosdk::PlayStationPad::dualsense;
    unsigned sticks = 1, face = 8, shoulder = 9;
    bool bluetooth_crc{};
};

Report report(bool bluetooth = false, bool dualshock = false) {
    Report value;
    value.bytes.fill(0xcd);
    for (DWORD at = 0; at < report_size; ++at)
        value.bytes[at] = static_cast<std::uint8_t>(at * 17 + 31);
    value.kind = dualshock ? dingosdk::PlayStationPad::dualshock4 : dingosdk::PlayStationPad::dualsense;
    value.bytes[0] = dualshock ? 0x11 : bluetooth ? 0x31 : 0x01;
    value.sticks = dualshock ? 3u : bluetooth ? 2u : 1u;
    value.face = value.sticks + (dualshock ? 4u : 7u);
    value.shoulder = value.face + 1;
    auto* data = value.bytes.data() + value.sticks;
    data[0] = 17; data[1] = 231; data[2] = 42; data[3] = 195;
    value.bytes[value.face] = 0xf2; // All face buttons and D-pad Right, never Up.
    value.bytes[value.shoulder] = 0xff; // Includes physical Options/Start.
    if (dualshock) {
        data[6] = 0xc3; data[7] = 41; data[8] = 203;
    } else {
        data[4] = 41; data[5] = 203; data[6] = 99;
        // Nonzero post-button fields identify a long USB report by content.
        data[10] = 0x22; data[11] = 0x33;
    }
    value.bluetooth_crc = bluetooth || dualshock;
    if (value.bluetooth_crc) write_crc(value.bytes);
    return value;
}

dingosdk::PlayStationGamepad parsed(const Report& source, const Buffer& bytes) {
    const auto pad = dingosdk::parse_playstation_report(source.kind, true, bytes.data(), report_size);
    check(pad.has_value(), "The adapter returned a recognized complete report");
    return *pad;
}

detail::InputCaptureHooks::HidRead read(Buffer& bytes, dingosdk::PlayStationPad kind) noexcept {
    return {device(), bytes.data(), read_capacity, kind};
}

void unchanged_except(const Buffer& before, const Buffer& after, std::initializer_list<std::size_t> changed) {
    for (std::size_t at = 0; at < before.size(); ++at)
        if (std::find(changed.begin(), changed.end(), at) == changed.end())
            check(before[at] == after[at], "Controls outside the requested mask, transport bytes and canaries stay intact");
}

void neutral_transport(const Buffer& before, const Buffer& after) {
    for (std::size_t at = 0; at < before.size(); ++at) {
        // These are the long USB controls, motion samples and touch contacts.
        const bool captured = (at >= 1 && at <= 6) || (at >= 8 && at <= 11) ||
            (at >= 16 && at <= 27) || (at >= 33 && at <= 40);
        if (!captured) check(before[at] == after[at], "Capture preserves USB sequence, timestamps, status and read canaries");
    }
}

enum class ReadResult { immediate, pending, failure };
enum class Completion { success, incomplete, failure };
struct Io {
    Report source;
    ReadResult result = ReadResult::immediate;
    Completion completion = Completion::success;
    void* buffer{};
    OVERLAPPED* request{};
    DWORD reported = report_size;
    bool delivered{};
} io;
constexpr DWORD read_error = 0x5a01, completion_error = 0x5a02;

void deliver() noexcept {
    if (io.delivered) return;
    std::memcpy(io.buffer, io.source.bytes.data(), report_size);
    io.delivered = true;
}

BOOL WINAPI original_read(HANDLE file, LPVOID buffer, DWORD capacity, LPDWORD bytes, LPOVERLAPPED request) {
    ++io_calls;
    if (file != device() || !buffer || capacity != read_capacity) {
        ++io_violations; SetLastError(ERROR_INVALID_PARAMETER); return FALSE;
    }
    io.buffer = buffer; io.request = request;
    if (bytes) *bytes = 0;
    if (io.result == ReadResult::failure) { SetLastError(ERROR_ACCESS_DENIED); return FALSE; }
    if (io.result == ReadResult::pending) { SetLastError(ERROR_IO_PENDING); return FALSE; }
    deliver();
    if (bytes) *bytes = io.reported;
    if (request) request->InternalHigh = 0x55555555; // Reserved data is not a byte-count contract.
    SetLastError(read_error);
    return TRUE;
}

BOOL WINAPI original_completion(HANDLE file, LPOVERLAPPED request, LPDWORD bytes, BOOL) {
    ++completion_calls;
    if (file != device() || request != io.request) {
        ++io_violations; SetLastError(ERROR_INVALID_PARAMETER); return FALSE;
    }
    if (bytes) *bytes = 0;
    if (io.completion == Completion::incomplete) { SetLastError(ERROR_IO_INCOMPLETE); return FALSE; }
    if (io.completion == Completion::failure) { SetLastError(ERROR_OPERATION_ABORTED); return FALSE; }
    deliver();
    if (bytes) *bytes = io.reported;
    SetLastError(completion_error);
    return TRUE;
}

constexpr UINT raw_payload = static_cast<UINT>(offsetof(RAWINPUT, data) + offsetof(RAWHID, bRawData));
constexpr UINT raw_packet_size = raw_payload + report_size;
struct RawPacket {
    alignas(RAWINPUT) std::array<std::uint8_t, raw_payload + 2 * report_size + 16> bytes{};
    RAWINPUT& value() noexcept { return *reinterpret_cast<RAWINPUT*>(bytes.data()); }
    const RAWINPUT& value() const noexcept { return *reinterpret_cast<const RAWINPUT*>(bytes.data()); }
};
RawPacket raw_source;
bool sony_device = true;
constexpr DWORD raw_data_error = 0x5a03, raw_buffer_error = 0x5a04;

RawPacket raw_packet(const Report& source) {
    RawPacket packet;
    packet.bytes.fill(0xcd);
    RAWINPUT header{};
    header.header.dwType = RIM_TYPEHID;
    header.header.dwSize = raw_packet_size;
    header.header.hDevice = device();
    header.header.wParam = RIM_INPUT;
    header.data.hid.dwSizeHid = report_size;
    header.data.hid.dwCount = 1;
    std::memcpy(packet.bytes.data(), &header, raw_payload);
    std::memcpy(packet.bytes.data() + raw_payload, source.bytes.data(), report_size);
    return packet;
}

UINT raw_data(HRAWINPUT input, UINT command, LPVOID data, PUINT size, UINT header_size) {
    ++raw_data_calls;
    if (input != reinterpret_cast<HRAWINPUT>(device()) || command != RID_INPUT ||
        !size || header_size != sizeof(RAWINPUTHEADER)) {
        ++io_violations; SetLastError(ERROR_INVALID_PARAMETER); return UINT(-1);
    }
    const auto actual_size = raw_source.value().header.dwSize;
    if (!data) { *size = actual_size; SetLastError(raw_data_error); return 0; }
    if (*size < actual_size) { *size = actual_size; SetLastError(ERROR_INSUFFICIENT_BUFFER); return UINT(-1); }
    std::memcpy(data, raw_source.bytes.data(), actual_size);
    *size = actual_size;
    SetLastError(raw_data_error);
    return actual_size;
}

UINT WINAPI original_raw_buffer(PRAWINPUT data, PUINT size, UINT header_size) {
    ++raw_buffer_calls;
    const auto actual_size = raw_source.value().header.dwSize;
    if (!data || !size || *size < actual_size || header_size != sizeof(RAWINPUTHEADER)) {
        ++io_violations; SetLastError(ERROR_INVALID_PARAMETER); return UINT(-1);
    }
    std::memcpy(data, raw_source.bytes.data(), actual_size);
    *size = actual_size;
    SetLastError(raw_buffer_error);
    return 1;
}

UINT raw_info(HANDLE file, UINT command, LPVOID data, PUINT size) {
    ++raw_info_calls;
    if (file != device() || command != RIDI_DEVICEINFO || !data || !size || *size < sizeof(RID_DEVICE_INFO)) {
        std::fputs("Constructed raw HID test attempted an unexpected device query\n", stderr);
        std::abort();
    }
    auto& info = *static_cast<RID_DEVICE_INFO*>(data);
    info = {}; info.cbSize = sizeof(info); info.dwType = RIM_TYPEHID;
    info.hid.dwVendorId = sony_device ? dingosdk::sony_vendor_id : 0x1234;
    info.hid.dwProductId = 0x0df2;
    info.hid.usUsagePage = 1; info.hid.usUsage = 5;
    *size = sizeof(info);
    SetLastError(0x5a05);
    return sizeof(info);
}

HRESULT STDMETHODCALLTYPE original_device_state(void* input_device, DWORD size, LPVOID data) {
    ++direct_state_calls;
    if (input_device != device() || !data || !size || size > sizeof(DIJOYSTATE2)) {
        ++io_violations; return DIERR_INVALIDPARAM;
    }
    std::memset(data, 0xa5, size);
    return S_OK;
}

std::array<DIDEVICEOBJECTDATA, 2> direct_events() noexcept {
    std::array<DIDEVICEOBJECTDATA, 2> events{};
    events[0].dwOfs = 9; events[0].dwData = 0x80; events[0].dwTimeStamp = 123; events[0].dwSequence = 4;
    events[1].dwOfs = 0; events[1].dwData = 21845; events[1].dwTimeStamp = 124; events[1].dwSequence = 5;
    return events;
}

HRESULT STDMETHODCALLTYPE original_device_data(void* input_device, DWORD size, LPDIDEVICEOBJECTDATA data,
    LPDWORD count, DWORD flags) {
    ++direct_data_calls; direct_flags = flags;
    if (input_device != device() || size != sizeof(DIDEVICEOBJECTDATA) || !data || !count || *count < 2) {
        ++io_violations; return DIERR_INVALIDPARAM;
    }
    const auto events = direct_events();
    std::memcpy(data, events.data(), sizeof(events));
    *count = static_cast<DWORD>(events.size());
    return S_OK;
}

BOOLEAN __stdcall forbidden_attributes(HANDLE, PHIDD_ATTRIBUTES) {
    std::fputs("Constructed HID test attempted device discovery\n", stderr);
    std::abort();
}

void observe_filter(unsigned slot, dingosdk::overlay::GamepadValues& pad) noexcept {
    ++filter_calls;
    observed_slot = slot;
    observed_buttons = pad.buttons;
    filter_bypass = detail::overlay_input_access != 0;
}

void reset(const Report& source = report()) {
    now += 1000;
    menu_owned = false;
    auto& s = detail::state();
    s.started.store(true); s.stop.store(false); s.failed.store(false);
    s.freecam_controller_active.store(false); s.prompt_input_active.store(false);
    detail::bmx_capture_until.store(0); detail::bmx_interaction_until.store(0); detail::bmx_quick_switch_until.store(0);
    detail::mode_input_paused_until.store(0); detail::mode_hidden_buttons.store(0); detail::mode_held_buttons.store(0);
    detail::plugin_capture_active.store(false);
    detail::challenge_menu_capture.store(false); detail::challenge_menu_release.store(false); detail::challenge_native_panel.store(false);
    detail::gamepad_filter().store(nullptr);
    pulse::observe_native_menu(false, false, now);
    io = {}; io.source = source;
    filter_calls = io_calls = completion_calls = io_violations = observed_slot = 0;
    raw_data_calls = raw_buffer_calls = raw_info_calls = 0;
    direct_state_calls = direct_data_calls = 0; direct_flags = 0;
    sony_device = true; raw_source = raw_packet(source);
    observed_buttons = 0; filter_bypass = false;
    auto& hooks = detail::input_hooks();
    std::lock_guard lock(hooks.hid_mutex);
    hooks.hid_reads.clear(); hooks.hid_devices.clear(); hooks.hid_devices.emplace(device(), source.kind);
    hooks.read_file.original = reinterpret_cast<void*>(&original_read);
    hooks.overlapped.original = reinterpret_cast<void*>(&original_completion);
    hooks.hid_attributes.original = reinterpret_cast<void*>(&forbidden_attributes);
    hooks.raw_data.original = reinterpret_cast<void*>(&hid_capture_fixture_raw_data);
    hooks.raw_buffer.original = reinterpret_cast<void*>(&original_raw_buffer);
    hooks.device_state[0].original = reinterpret_cast<void*>(&original_device_state);
    hooks.device_data[0].original = reinterpret_cast<void*>(&original_device_data);
    // Only this fixture owns the synthetic device and its cached format.
    std::lock_guard formats_lock(hooks.formats_mutex);
    hooks.formats.clear();
}

void fresh_hidden_buttons() {
    // The public setter must refuse to hide the player's route into Settings.
    dingosdk::overlay::hide_game_buttons(XINPUT_GAMEPAD_DPAD_RIGHT | XINPUT_GAMEPAD_Y | XINPUT_GAMEPAD_START);
    check(detail::mode_hidden_buttons.load() == (XINPUT_GAMEPAD_DPAD_RIGHT | XINPUT_GAMEPAD_Y),
        "A plugin cannot reserve Options/Start through hidden buttons");
    pulse::observe_native_menu(true, false, ++now);
}

void check_hidden(const Report& source, const Buffer& bytes) {
    const auto pad = parsed(source, bytes);
    check(!(pad.buttons & (XINPUT_GAMEPAD_DPAD_RIGHT | XINPUT_GAMEPAD_Y | XINPUT_GAMEPAD_DPAD_UP)),
        "Each actual HID adapter hides the requested controls without inventing D-pad Up");
    check((pad.buttons & XINPUT_GAMEPAD_START) != 0, "Plugin button hiding leaves physical Options/Start available");
    if (source.bluetooth_crc) {
        unchanged_except(source.bytes, bytes, {source.face, source.shoulder, 74, 75, 76, 77});
        check_crc(bytes);
    } else unchanged_except(source.bytes, bytes, {source.face, source.shoulder});
    check(filter_calls == 1 && observed_slot == detail::hid_filter_slot && filter_bypass,
        "The real adapter calls its native filter once under SDK bypass");
    check((observed_buttons & (XINPUT_GAMEPAD_DPAD_RIGHT | XINPUT_GAMEPAD_Y | XINPUT_GAMEPAD_START)) ==
        (XINPUT_GAMEPAD_DPAD_RIGHT | XINPUT_GAMEPAD_Y | XINPUT_GAMEPAD_START),
        "The native filter observes the physical snapshot before hidden-button mutation");
}

void neutralization() {
    const auto source = report();
    check(dingosdk::playstation_pad(dingosdk::sony_vendor_id, 0x0df2) == source.kind,
        "The constructed long USB report follows the supported Edge device route");
    reset(source);
    pulse::observe_native_menu(true, false, ++now);
    detail::bmx_capture_until.store(now + 250);
    auto bytes = source.bytes;
    check(detail::polled_capture() == dingosdk::input::BmxNativeCapture::controls, "The fixture reaches gameplay-only capture");
    detail::neutral_hid(read(bytes, source.kind), report_size);
    auto pad = parsed(source, bytes);
    check(pad.buttons == (XINPUT_GAMEPAD_START | XINPUT_GAMEPAD_DPAD_RIGHT),
        "Actual long USB capture retains physical Start and the physical D-pad direction");
    check(bytes[1] == 128 && bytes[2] == 128 && bytes[3] == 128 && bytes[4] == 128 && bytes[5] == 0 && bytes[6] == 0,
        "Gameplay capture releases sticks and both analog triggers in the USB layout");
    neutral_transport(source.bytes, bytes);
    bytes = source.bytes; bytes[source.shoulder] &= 0xdf;
    detail::neutral_hid(read(bytes, source.kind), report_size);
    check(!(parsed(source, bytes).buttons & XINPUT_GAMEPAD_START), "Capture does not invent a missing physical Start press");

    reset(source);
    pulse::observe_native_menu(true, false, ++now);
    detail::bmx_interaction_until.store(now + 250);
    bytes = source.bytes;
    detail::neutral_hid(read(bytes, source.kind), report_size);
    pad = parsed(source, bytes);
    check(pad.buttons == (parsed(source, source.bytes).buttons & ~XINPUT_GAMEPAD_Y),
        "Actual interaction capture removes only North and preserves Start");
    unchanged_except(source.bytes, bytes, {source.face});

    reset(source);
    menu_owned = true;
    bytes = source.bytes;
    check(detail::polled_capture() == dingosdk::input::BmxNativeCapture::all, "The fixture reaches trusted SDK menu capture");
    detail::neutral_hid(read(bytes, source.kind), report_size);
    check(parsed(source, bytes).buttons == 0 && (bytes[source.face] & 0x0f) == 8,
        "A trusted full menu releases Start and all buttons without a synthetic Up press");
    neutral_transport(source.bytes, bytes);

    reset(source);
    pulse::observe_native_menu(true, false, ++now);
    detail::mode_input_paused_until.store(now + 250);
    bytes = source.bytes;
    detail::neutral_hid(read(bytes, source.kind), report_size);
    check(parsed(source, bytes).buttons == XINPUT_GAMEPAD_START,
        "A gameplay pause alone cannot impersonate trusted menu ownership and remove Start");
}

void menu_observations() {
    const auto source = report();
    reset(source);
    fresh_hidden_buttons();
    const auto observed = now;
    const auto hidden = [&](bool expected) {
        auto bytes = source.bytes;
        detail::hide_hid_buttons(read(bytes, source.kind), report_size);
        check((bytes != source.bytes) == expected, "Only a current, known native-menu-closed observation permits HID hiding");
        if (expected) check((parsed(source, bytes).buttons & XINPUT_GAMEPAD_START) != 0, "Hidden controls leave menu escape available");
    };
    hidden(true);
    now = observed + 100; hidden(true);
    now = observed + 101; hidden(false);
    now = observed - 1; hidden(false); // Deliberately regress the polling clock, not an observation.
    now = observed + 102;
    pulse::observe_native_menu(true, true, now); hidden(false);
    pulse::observe_native_menu(true, false, observed); hidden(false);
    pulse::observe_native_menu(true, false, now); hidden(false);
    pulse::observe_native_menu(true, false, ++now); hidden(true);
    pulse::observe_native_menu(false, false, ++now); hidden(false);
    pulse::observe_native_menu(true, false, now); hidden(false);
    pulse::observe_native_menu(true, false, now - 1); hidden(false);
    pulse::observe_native_menu(true, false, ++now); hidden(true);
}

void synchronous() {
    for (const auto source : {report(), report(true), report(true, true)}) {
        reset(source);
        fresh_hidden_buttons();
        detail::gamepad_filter().store(&observe_filter);
        Buffer bytes{}; bytes.fill(0xcd);
        DWORD got{};
        const auto okay = detail::captured_read_file(device(), bytes.data(), read_capacity, &got, nullptr);
        const auto error = GetLastError();
        check(okay && got == report_size && error == read_error && io_calls == 1,
            "Synchronous HID keeps the original return, count and LastError");
        check_hidden(source, bytes);
        check(detail::input_hooks().hid_reads.empty() && io_violations == 0, "A synchronous read owns no completion entry");
    }
}

void gameplay_cannot_capture_a_menu() {
    const auto source = report();
    for (unsigned observation = 0; observation < 4; ++observation) {
        reset(source);
        fresh_hidden_buttons();
        if (observation == 0) pulse::observe_native_menu(true, true, ++now);
        else if (observation == 1) pulse::observe_native_menu(false, false, ++now);
        else if (observation == 2) now += 101;
        else pulse::observe_native_menu(true, false, now + 10);
        // Even a caller renewing all gameplay reservations cannot own a menu.
        detail::mode_input_paused_until.store(now + 250);
        detail::bmx_capture_until.store(now + 250);
        detail::bmx_interaction_until.store(now + 250);
        detail::bmx_quick_switch_until.store(now + 250);
        check(!detail::gameplay_input_paused() && !detail::bmx_input_capture_active() &&
            !detail::bmx_interaction_capture_active() && detail::polled_capture() == dingosdk::input::BmxNativeCapture::none,
            "Open, unknown, stale and future menu observations deny every gameplay capture reservation");
        Buffer bytes{}; bytes.fill(0xcd);
        DWORD got{};
        const auto okay = detail::captured_read_file(device(), bytes.data(), read_capacity, &got, nullptr);
        const auto error = GetLastError();
        check(okay && error == read_error && got == report_size && bytes == source.bytes,
            "Actual HID menu reads retain every physical navigation byte despite renewed gameplay reservations");
        menu_owned = true;
        detail::neutral_hid(read(bytes, source.kind), report_size);
        check(parsed(source, bytes).buttons == 0 && (bytes[source.face] & 0x0f) == 8,
            "Trusted SDK menu capture still releases all buttons while gameplay reservations are denied");
    }
}

void immediate_overlapped() {
    const auto source = report(true);
    reset(source);
    fresh_hidden_buttons();
    detail::gamepad_filter().store(&observe_filter);
    Buffer bytes{}; bytes.fill(0xcd);
    OVERLAPPED request{};
    DWORD got{};
    const auto okay = detail::captured_read_file(device(), bytes.data(), read_capacity, &got, &request);
    const auto error = GetLastError();
    check(okay && error == read_error && got == report_size && request.InternalHigh == 0x55555555,
        "Immediate overlapped success uses its actual byte count and preserves unrelated reserved data");
    check_hidden(source, bytes);
    check(detail::input_hooks().hid_reads.empty(), "Immediate success retires its owned completion entry");
    const auto returned = bytes;
    const auto completed = detail::captured_overlapped(device(), &request, &got, FALSE);
    const auto completed_error = GetLastError();
    check(completed && completed_error == completion_error && got == report_size && completion_calls == 1,
        "A later completion query keeps its own original result and LastError");
    check(filter_calls == 1 && bytes == returned, "A completed immediate request cannot filter or mutate the report twice");
}

void immediate_without_count() {
    const auto source = report(true);
    reset(source);
    fresh_hidden_buttons();
    detail::gamepad_filter().store(&observe_filter);
    Buffer bytes{}; bytes.fill(0xcd);
    OVERLAPPED request{};
    const auto okay = detail::captured_read_file(device(), bytes.data(), read_capacity, nullptr, &request);
    const auto error = GetLastError();
    check(okay && error == read_error && request.InternalHigh == 0x55555555 && bytes == source.bytes && filter_calls == 0 &&
        detail::input_hooks().hid_reads.contains(&request),
        "Success without a byte count keeps raw bytes and completion ownership instead of trusting InternalHigh");
    DWORD got{};
    const auto completed = detail::captured_overlapped(device(), &request, &got, FALSE);
    const auto completed_error = GetLastError();
    check(completed && completed_error == completion_error && got == report_size && detail::input_hooks().hid_reads.empty(),
        "A later completion supplying the actual count processes and retires the deferred immediate report");
    check_hidden(source, bytes);
    const auto returned = bytes;
    (void)detail::captured_overlapped(device(), &request, &got, FALSE);
    check(filter_calls == 1 && bytes == returned, "The deferred immediate report still filters exactly once");
}

void pending_overlapped() {
    const auto source = report();
    reset(source);
    fresh_hidden_buttons();
    detail::gamepad_filter().store(&observe_filter);
    io.result = ReadResult::pending;
    Buffer bytes{}; bytes.fill(0xcd);
    const auto empty = bytes;
    OVERLAPPED request{};
    DWORD got{};
    const auto pending = detail::captured_read_file(device(), bytes.data(), read_capacity, &got, &request);
    const auto pending_error = GetLastError();
    check(!pending && pending_error == ERROR_IO_PENDING && filter_calls == 0 && bytes == empty,
        "Pending reads leave the uncompleted report alone");
    check(detail::input_hooks().hid_reads.contains(&request), "Pending I/O retains only its owned request");
    io.completion = Completion::incomplete;
    const auto incomplete = detail::captured_overlapped(device(), &request, &got, FALSE);
    const auto incomplete_error = GetLastError();
    check(!incomplete && incomplete_error == ERROR_IO_INCOMPLETE && bytes == empty && filter_calls == 0 &&
        detail::input_hooks().hid_reads.contains(&request), "An incomplete query cannot retire or filter the pending report");
    io.completion = Completion::success;
    const auto completed = detail::captured_overlapped(device(), &request, &got, FALSE);
    const auto completed_error = GetLastError();
    check(completed && completed_error == completion_error && got == report_size,
        "A successful pending completion keeps its native result and LastError");
    check_hidden(source, bytes);
    check(detail::input_hooks().hid_reads.empty(), "A completed pending request is retired");
    const auto returned = bytes;
    (void)detail::captured_overlapped(device(), &request, &got, FALSE);
    check(filter_calls == 1 && bytes == returned, "Repeated completion notification cannot reprocess its retired report");
}

void failed_and_oversized() {
    reset();
    io.result = ReadResult::failure;
    Buffer bytes{}; bytes.fill(0xcd);
    const auto empty = bytes;
    OVERLAPPED request{};
    DWORD got{};
    const auto failed = detail::captured_read_file(device(), bytes.data(), read_capacity, &got, &request);
    const auto error = GetLastError();
    check(!failed && error == ERROR_ACCESS_DENIED && bytes == empty && detail::input_hooks().hid_reads.empty(),
        "Immediate transport failure preserves the buffer and retires its request");

    reset();
    io.result = ReadResult::pending;
    (void)detail::captured_read_file(device(), bytes.data(), read_capacity, &got, &request);
    io.completion = Completion::failure;
    const auto cancelled = detail::captured_overlapped(device(), &request, &got, FALSE);
    const auto cancelled_error = GetLastError();
    check(!cancelled && cancelled_error == ERROR_OPERATION_ABORTED && bytes == empty && detail::input_hooks().hid_reads.empty(),
        "Failed pending completion preserves bytes and retires its request");

    reset();
    fresh_hidden_buttons();
    detail::gamepad_filter().store(&observe_filter);
    io.reported = read_capacity + 1;
    const auto oversized = detail::captured_read_file(device(), bytes.data(), read_capacity, &got, &request);
    const auto oversized_error = GetLastError();
    check(oversized && oversized_error == read_error && got == read_capacity + 1 && filter_calls == 0 &&
        bytes == io.source.bytes && detail::input_hooks().hid_reads.empty(),
        "A count beyond the supplied capacity is never parsed or mutated by capture");
}

void sdk_bypass() {
    const auto source = report(true);
    reset(source);
    fresh_hidden_buttons();
    detail::gamepad_filter().store(&observe_filter);
    detail::bmx_capture_until.store(now + 250);
    menu_owned = true;
    auto bytes = source.bytes;
    {
        detail::OverlayInputAccess access;
        detail::neutral_hid(read(bytes, source.kind), report_size);
        detail::hide_hid_buttons(read(bytes, source.kind), report_size);
        check(bytes == source.bytes, "An SDK read bypasses both native neutralization and plugin-hidden buttons");
        DWORD got{};
        const auto okay = detail::captured_read_file(device(), bytes.data(), read_capacity, &got, nullptr);
        const auto error = GetLastError();
        check(okay && got == report_size && error == read_error && bytes == source.bytes && filter_calls == 0,
            "The actual ReadFile adapter preserves an independent SDK input stream");
    }
    check(detail::overlay_input_access == 0 && io_violations == 0 && detail::input_hooks().hid_reads.empty(),
        "Bypass ownership and constructed I/O accounting are balanced");
}

void plugin_capture_origin() {
    const auto source = report();
    reset(source);
    pulse::observe_native_menu(true, false, ++now);
    dingosdk::overlay::set_plugin_input_capture(true);
    check(detail::plugin_capture_active.load() && detail::polled_capture() == dingosdk::input::BmxNativeCapture::all &&
        !detail::trusted_polled_capture(), "The actual plugin setter admits only gameplay capture, without trusted camera ownership");
    auto bytes = source.bytes;
    detail::neutral_hid(read(bytes, source.kind), report_size);
    check(parsed(source, bytes).buttons == XINPUT_GAMEPAD_START, "Plugin camera capture retains physical Start");

    // Neutralization removes the sensor sample, but released touch contacts
    // still identify the full USB layout. The physical escape stays in that layout.
    auto sparse = source.bytes;
    std::fill(sparse.begin() + 11, sparse.begin() + 64, std::uint8_t{});
    sparse[16] = 1;
    check(dingosdk::dualsense_usb_layout(sparse.data(), report_size, true), "The sparse fixture begins as extended USB");
    detail::neutral_hid(read(sparse, source.kind), report_size);
    check((sparse[source.shoulder] & 0x20) != 0 && sparse[5] == 0 && sparse[6] == 0 &&
        (sparse[source.face] & 0x0f) == 8,
        "Actual HID restoration keeps Start at the pre-write USB shoulder offset without creating trigger input");
    check(sparse[16] == 0 && sparse[33] == 0x80 && sparse[37] == 0x80 &&
        sparse[34] == 0 && sparse[35] == 0 && sparse[36] == 0 &&
        sparse[38] == 0 && sparse[39] == 0 && sparse[40] == 0 &&
        dingosdk::dualsense_usb_layout(sparse.data(), report_size, true),
        "Released USB contacts retain layout evidence after the sensor sample is cleared");
    const auto sparse_pad = parsed(source, sparse);
    check(sparse_pad.buttons == XINPUT_GAMEPAD_START && sparse_pad.left_trigger == 0 && sparse_pad.right_trigger == 0,
        "Reparsing the neutral USB report keeps only physical Menu and no trigger input");

    pulse::observe_native_menu(true, true, ++now);
    bytes = source.bytes;
    detail::neutral_hid(read(bytes, source.kind), report_size);
    check(bytes == source.bytes && detail::polled_capture() == dingosdk::input::BmxNativeCapture::none,
        "Opening the native menu stops an already active plugin capture from changing navigation");
    dingosdk::overlay::set_plugin_input_capture(true);
    check(!detail::plugin_capture_active.load(), "A plugin cannot renew capture while the native menu is open");
    pulse::observe_native_menu(false, false, ++now);
    dingosdk::overlay::set_plugin_input_capture(true);
    check(!detail::plugin_capture_active.load(), "A plugin cannot admit capture with an unknown native menu");
    // Model the adapter release that Runtime requests on menu loss. Closing a
    // menu alone cannot stand in for a new capture publication from its caller.
    pulse::observe_native_menu(true, true, ++now);
    dingosdk::overlay::set_plugin_input_capture(false);
    pulse::observe_native_menu(true, false, ++now);
    check(!detail::plugin_capture_active.load() && detail::polled_capture() == dingosdk::input::BmxNativeCapture::none,
        "A fresh closed-menu observation cannot rearm an explicitly released plugin capture");
    dingosdk::overlay::set_plugin_input_capture(true);
    check(detail::plugin_capture_active.load() && detail::polled_capture() == dingosdk::input::BmxNativeCapture::all,
        "Rearming plugin capture requires a new explicit setter publication");
    dingosdk::overlay::set_plugin_input_capture(false);
    menu_owned = true;
    bytes = source.bytes;
    detail::neutral_hid(read(bytes, source.kind), report_size);
    check(parsed(source, bytes).buttons == 0, "Trusted SDK menu ownership remains stronger than the denied plugin capture");
}

void raw_escape_routes() {
    const auto source = report();
    reset(source);
    pulse::observe_native_menu(true, false, ++now);
    detail::mode_input_paused_until.store(now + 250);
    check(detail::polled_capture() == dingosdk::input::BmxNativeCapture::all && !detail::trusted_polled_capture(),
        "The raw fixture reaches untrusted gameplay full capture");
    const auto retained = [&](const RawPacket& packet) {
        check(packet.value().data.hid.dwCount == 1, "A recognized Sony raw report keeps its physical menu escape route");
        Buffer returned{};
        std::memcpy(returned.data(), packet.bytes.data() + raw_payload, returned.size());
        check(parsed(source, returned).buttons == XINPUT_GAMEPAD_START && (returned[source.face] & 0x0f) == 8,
            "Untrusted full raw capture passes physical Start and releases other buttons without inventing Up");
        neutral_transport(source.bytes, returned);
        for (std::size_t at = raw_packet_size; at < packet.bytes.size(); ++at)
            check(packet.bytes[at] == 0xcd, "Raw capture leaves every byte beyond the reported packet untouched");
    };
    auto packet = raw_source;
    SetLastError(raw_data_error);
    const auto filtered = detail::filter_bmx_raw_hid(packet.value(), raw_packet_size, dingosdk::input::BmxNativeCapture::all);
    const auto filtered_error = GetLastError();
    check(filtered == detail::RawHidFilter::filtered && filtered_error == raw_data_error,
        "The actual raw HID filter preserves LastError while restoring menu escape");
    retained(packet);

    packet.bytes.fill(0xcd);
    UINT available = static_cast<UINT>(packet.bytes.size());
    const auto got = detail::captured_raw_data(reinterpret_cast<HRAWINPUT>(device()), RID_INPUT,
        packet.bytes.data(), &available, sizeof(RAWINPUTHEADER));
    const auto data_error = GetLastError();
    check(got == raw_packet_size && data_error == raw_data_error && raw_data_calls == 1,
        "The actual single raw-packet adapter preserves the original count and LastError");
    retained(packet);

    packet.bytes.fill(0xcd); available = static_cast<UINT>(packet.bytes.size());
    const auto count = detail::captured_raw_buffer(&packet.value(), &available, sizeof(RAWINPUTHEADER));
    const auto buffer_error = GetLastError();
    check(count == 1 && buffer_error == raw_buffer_error && raw_buffer_calls == 1,
        "The actual raw-buffer adapter keeps one recognized gameplay menu-escape packet");
    retained(packet);
    SetLastError(read_error);
    const auto eligible = detail::bmx_dpad_raw_message(reinterpret_cast<HRAWINPUT>(device()));
    const auto message_error = GetLastError();
    check(eligible && message_error == read_error && raw_data_calls == 2,
        "The actual WM_INPUT eligibility gate permits a known gameplay menu-escape report and preserves LastError");

    menu_owned = true;
    packet.bytes.fill(0xcd); available = static_cast<UINT>(packet.bytes.size());
    (void)detail::captured_raw_data(reinterpret_cast<HRAWINPUT>(device()), RID_INPUT,
        packet.bytes.data(), &available, sizeof(RAWINPUTHEADER));
    check(packet.value().data.hid.dwCount == 0, "Trusted SDK menu capture withholds the complete raw HID packet");
    packet.bytes.fill(0xcd); available = static_cast<UINT>(packet.bytes.size());
    check(detail::captured_raw_buffer(&packet.value(), &available, sizeof(RAWINPUTHEADER)) == 0 &&
        !detail::bmx_dpad_raw_message(reinterpret_cast<HRAWINPUT>(device())),
        "Trusted SDK full capture drops raw-buffer packets and denies WM_INPUT eligibility");
    menu_owned = false;
    sony_device = false;
    packet.bytes.fill(0xcd); available = static_cast<UINT>(packet.bytes.size());
    (void)detail::captured_raw_data(reinterpret_cast<HRAWINPUT>(device()), RID_INPUT,
        packet.bytes.data(), &available, sizeof(RAWINPUTHEADER));
    check(packet.bytes == raw_source.bytes && detail::bmx_dpad_raw_message(reinterpret_cast<HRAWINPUT>(device())),
        "Untrusted capture preserves an unknown device's complete raw report and message so its menu button still works");
    packet.bytes.fill(0xcd); available = static_cast<UINT>(packet.bytes.size());
    check(detail::captured_raw_buffer(&packet.value(), &available, sizeof(RAWINPUTHEADER)) == 1 && packet.bytes == raw_source.bytes,
        "Untrusted raw-buffer capture likewise leaves unknown devices untouched");
    sony_device = true;
    raw_source.value().data.hid.dwSizeHid = report_size + 1;
    packet.bytes.fill(0xcd); available = static_cast<UINT>(packet.bytes.size());
    (void)detail::captured_raw_data(reinterpret_cast<HRAWINPUT>(device()), RID_INPUT,
        packet.bytes.data(), &available, sizeof(RAWINPUTHEADER));
    check(packet.bytes == raw_source.bytes && detail::bmx_dpad_raw_message(reinterpret_cast<HRAWINPUT>(device())),
        "A malformed raw report is declined without deleting its unknown menu route or changing its bytes");

    raw_source = raw_packet(source);
    raw_source.value().header.dwSize = raw_payload + 2 * report_size;
    raw_source.value().data.hid.dwCount = 2;
    std::memcpy(raw_source.bytes.data() + raw_payload + report_size, source.bytes.data(), report_size);
    raw_source.bytes[raw_payload + report_size] = 0x7f;
    packet = raw_source;
    check(detail::filter_bmx_raw_hid(packet.value(), raw_source.value().header.dwSize,
        dingosdk::input::BmxNativeCapture::all) == detail::RawHidFilter::invalid && packet.bytes == raw_source.bytes,
        "A later invalid report prevents mutation of every earlier report in the same raw packet");
    packet.bytes.fill(0xcd); available = static_cast<UINT>(packet.bytes.size());
    check(detail::captured_raw_data(reinterpret_cast<HRAWINPUT>(device()), RID_INPUT, packet.bytes.data(),
        &available, sizeof(RAWINPUTHEADER)) == raw_source.value().header.dwSize && packet.bytes == raw_source.bytes,
        "The actual raw-data adapter preserves a mixed valid/invalid packet atomically");
    packet.bytes.fill(0xcd); available = static_cast<UINT>(packet.bytes.size());
    check(detail::captured_raw_buffer(&packet.value(), &available, sizeof(RAWINPUTHEADER)) == 1 && packet.bytes == raw_source.bytes,
        "The actual raw-buffer adapter preserves the same mixed packet atomically");
    check(io_violations == 0 && raw_info_calls != 0, "Raw adapters used only constructed device information and I/O");
}

void direct_input_escape_routes() {
    for (const bool registered : {false, true}) {
        for (const bool pause : {false, true}) {
            reset();
            pulse::observe_native_menu(true, false, ++now);
            if (pause) detail::mode_input_paused_until.store(now + 250);
            else detail::bmx_capture_until.store(now + 250);
            if (registered) {
                // A cached gamepad identity is a constructed boundary. No COM
                // interface or device-specific Start index is fabricated here.
                detail::InputCaptureHooks::Format format;
                format.size = 32; format.gamepad = true;
                std::lock_guard lock(detail::input_hooks().formats_mutex);
                detail::input_hooks().formats.emplace(device(), std::move(format));
            }
            std::array<std::uint8_t, 40> state{}; state.fill(0xcd);
            const auto result = detail::captured_device_state<0>(device(), 32, state.data());
            check(result == S_OK && direct_state_calls == 1 &&
                std::all_of(state.begin(), state.begin() + 32, [](auto byte) { return byte == 0xa5; }) &&
                std::all_of(state.begin() + 32, state.end(), [](auto byte) { return byte == 0xcd; }),
                "Gameplay capture preserves registered and unknown DirectInput state, including its device-specific menu button");
            std::array<DIDEVICEOBJECTDATA, 3> events{};
            events[2].dwSequence = 0xcafebabe;
            const auto expected = direct_events();
            DWORD count = 2;
            const auto data_result = detail::captured_device_data<0>(device(), sizeof(DIDEVICEOBJECTDATA), events.data(), &count, DIGDD_PEEK);
            check(data_result == S_OK && count == 2 && direct_data_calls == 1 && direct_flags == DIGDD_PEEK &&
                std::memcmp(events.data(), expected.data(), sizeof(expected)) == 0 && events[2].dwSequence == 0xcafebabe,
                "Gameplay capture preserves DirectInput events, caller flags and the next-record canary");

            menu_owned = true;
            state.fill(0xcd);
            check(detail::captured_device_state<0>(device(), 32, state.data()) == S_OK &&
                std::all_of(state.begin(), state.begin() + 32, [](auto byte) { return byte == 0; }) &&
                std::all_of(state.begin() + 32, state.end(), [](auto byte) { return byte == 0xcd; }),
                "Trusted SDK menu capture still neutralizes the complete DirectInput state within its capacity");
            count = 2;
            check(detail::captured_device_data<0>(device(), sizeof(DIDEVICEOBJECTDATA), events.data(), &count, DIGDD_PEEK) == S_OK &&
                count == 0 && !(direct_flags & DIGDD_PEEK) && events[2].dwSequence == 0xcafebabe,
                "Trusted SDK menu capture drains DirectInput events and does not replay them after closing");
            check(io_violations == 0, "DirectInput adapter tests used only constructed original calls");
        }
    }
    for (const DWORD size : {static_cast<DWORD>(sizeof(DIJOYSTATE)), static_cast<DWORD>(sizeof(DIJOYSTATE2))}) {
        reset();
        pulse::observe_native_menu(true, false, ++now);
        detail::mode_input_paused_until.store(now + 250);
        std::array<std::uint8_t, sizeof(DIJOYSTATE2) + 8> state{}; state.fill(0xcd);
        check(detail::captured_device_state<0>(device(), size, state.data()) == S_OK &&
            std::all_of(state.begin(), state.begin() + size, [](auto byte) { return byte == 0xa5; }) &&
            std::all_of(state.begin() + size, state.end(), [](auto byte) { return byte == 0xcd; }),
            "Standard DirectInput joystick layouts retain physical menu navigation during untrusted gameplay pause");
    }
}
} // namespace hid_capture_fixture

extern "C" ULONGLONG WINAPI hid_capture_fixture_now() noexcept { return hid_capture_fixture::now; }
extern "C" HWND WINAPI hid_capture_fixture_foreground() noexcept { return nullptr; }
extern "C" UINT WINAPI hid_capture_fixture_raw_info(HANDLE file, UINT command, LPVOID data, PUINT size) {
    return hid_capture_fixture::raw_info(file, command, data, size);
}
extern "C" UINT WINAPI hid_capture_fixture_raw_data(HRAWINPUT input, UINT command, LPVOID data, PUINT size, UINT header_size) {
    return hid_capture_fixture::raw_data(input, command, data, size, header_size);
}

namespace dingosdk::overlay::detail {
State& state() { static auto* value = new State; return *value; }
bool owns_menu_cursor(const State&) { return hid_capture_fixture::menu_owned; }
}
namespace dingosdk::throwdowns::kit {
Match match() noexcept { return {}; }
}

int main() {
    using namespace hid_capture_fixture;
    try {
        constexpr std::uint8_t check_vector[]{'1','2','3','4','5','6','7','8','9'};
        check(crc32(check_vector, sizeof(check_vector)) == 0xcbf43926u, "The independent CRC oracle matches CRC-32's check vector");
        neutralization();
        menu_observations();
        synchronous();
        gameplay_cannot_capture_a_menu();
        immediate_overlapped();
        immediate_without_count();
        pending_overlapped();
        failed_and_oversized();
        sdk_bypass();
        plugin_capture_origin();
        raw_escape_routes();
        direct_input_escape_routes();
        check(hid_capture_unavailable_calls() == 0 && !pulse::publication_held(),
            "Constructed HID coverage never entered an unrelated native path or retained publication ownership");
        std::printf("HID capture adapter tests passed (%u checks; constructed reports only)\n", checks);
        return 0;
    } catch (const std::exception& error) {
        std::fprintf(stderr, "HID capture adapter test failed: %s\n", error.what());
        return 1;
    }
}
