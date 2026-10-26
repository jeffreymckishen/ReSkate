// One-off: freezes the native reference rows three plugin Host tests compared the BMX Lua against, so
// the mod's Luau runner keeps those comparisons once ReSkate no longer has the native BMX code. It
// replays exactly the Host tests' own scenarios, as they are in Extension/Plugins/Test/plugin_tests.cpp
// at cb1c246 (and 6a19f97c, where the file is the same):
//   equipment  bmx_lua_equipment_requests_match_the_retained_gesture_rules       lines 5012-5057
//   force      bmx_lua_forces_use_actual_modules_and_match_the_portable_kernel  lines 5511-5623
//   spawn      bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement     lines 8292-8315
// Before it writes anything it finds each replayed block in the checkout's plugin_tests.cpp, ignoring
// layout and // comments, and refuses when one is missing or appears twice, so the copy here cannot
// drift from the test it stands for. It builds the same dingosdk::Json values and puts them through the
// same dump and parse the Host's reskate.json.decode gave that test's Lua, so each Lua data module it
// writes holds exactly what the Host test compared, a JSON null (a nonfinite number) included as nil.
// Each module records the ReSkate commit; the SHA-256, as git stores each file, of every header this
// program compiled, of json.cpp, of the Host test source and the lines of it replayed, and of
// External/manifest.json; the compiler, settings and RapidJSON that made the rows; this program's own
// files; and the JSON text the Host test embedded. It never overwrites: once the native code is gone the
// rows cannot be made again, so replacing them has to be a deliberate deletion first.
#include "Engine/Core/Json/json.h"
#include "Engine/Game/BMX/bmx_chassis_control.h"
#include "Engine/Game/BMX/bmx_interaction.h"
#include "Engine/Game/BMX/equipment_switch.h"
#include "Extension/BMX/bmx_world_transform.h"
#include "Extension/BMX/bmx_collision_envelope.h"

#include <algorithm>
#include <array>
#include <charconv>
#include <cmath>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <system_error>
#include <utility>
#include <vector>

#if !defined(BMX_ORACLE_RESKATE_SOURCE_DIR) || !defined(BMX_ORACLE_GENERATOR_ROOT) || !defined(BMX_ORACLE_GENERATOR_FOLDER) || \
    !defined(BMX_ORACLE_CONFIGURATION) || !defined(BMX_ORACLE_WINDOWS_SDK)
#error "Build bmx_oracle_freeze with contrib/bmx-lab/oracle-freeze/CMakeLists.txt, which names the ReSkate checkout"
#endif

namespace {
namespace fs = std::filesystem;
using dingosdk::Json;

void check(bool value, const std::string& why) {
    if (!value) throw std::runtime_error(why);
}

std::string read_file(const fs::path& file) {
    std::ifstream stream(file, std::ios::binary);
    check(stream.good(), "cannot read " + file.generic_string());
    std::string text{std::istreambuf_iterator<char>(stream), std::istreambuf_iterator<char>()};
    check(!stream.bad(), "cannot read " + file.generic_string());
    return text;
}

// A text file as git stores it: each CRLF read as LF. A checkout made with core.autocrlf=true has CRLF
// on disk, so a hash of the disk bytes is one that `git cat-file blob` never prints, on this clone or
// any other. Every file hashed this way is stored with LF (`git ls-files --eol` shows i/lf); a lone CR
// would leave the stored form unclear, so it is refused.
std::string stored_text(const fs::path& file) {
    const auto text = read_file(file);
    std::string out;
    out.reserve(text.size());
    for (std::size_t i = 0; i < text.size(); ++i) {
        if (text[i] != '\r') {
            out += text[i];
            continue;
        }
        check(i + 1 < text.size() && text[i + 1] == '\n', file.generic_string() + " has a carriage return that does not end a line");
    }
    return out;
}

std::vector<std::string> lines_of(const std::string& text) {
    std::vector<std::string> lines;
    std::size_t start = 0;
    while (start < text.size()) {
        const auto end = text.find('\n', start);
        if (end == std::string::npos) {
            lines.push_back(text.substr(start));
            break;
        }
        lines.push_back(text.substr(start, end - start));
        start = end + 1;
    }
    return lines;
}

// FIPS 180-4 SHA-256, written out so the provenance needs no library and reads the same everywhere.
std::string sha256(std::string_view data) {
    static constexpr std::array<std::uint32_t, 64> k{
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};
    std::array<std::uint32_t, 8> h{0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
    std::string message(data);
    const std::uint64_t bits = static_cast<std::uint64_t>(data.size()) * 8;
    message.push_back(static_cast<char>(0x80));
    while (message.size() % 64 != 56) message.push_back('\0');
    for (int shift = 56; shift >= 0; shift -= 8) message.push_back(static_cast<char>((bits >> shift) & 0xff));
    const auto rotr = [](std::uint32_t x, int n) { return (x >> n) | (x << (32 - n)); };
    for (std::size_t offset = 0; offset < message.size(); offset += 64) {
        std::array<std::uint32_t, 64> w{};
        for (std::size_t i = 0; i < 16; ++i) {
            std::uint32_t word = 0;
            for (std::size_t j = 0; j < 4; ++j)
                word = (word << 8) | static_cast<std::uint32_t>(static_cast<unsigned char>(message[offset + i * 4 + j]));
            w[i] = word;
        }
        for (std::size_t i = 16; i < 64; ++i) {
            const auto s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
            const auto s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }
        auto a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], last = h[7];
        for (std::size_t i = 0; i < 64; ++i) {
            const auto s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
            const auto choose = (e & f) ^ (~e & g);
            const auto t1 = last + s1 + choose + k[i] + w[i];
            const auto s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
            const auto majority = (a & b) ^ (a & c) ^ (b & c);
            const auto t2 = s0 + majority;
            last = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
        }
        h[0] += a; h[1] += b; h[2] += c; h[3] += d; h[4] += e; h[5] += f; h[6] += g; h[7] += last;
    }
    constexpr std::string_view hex = "0123456789abcdef";
    std::string out;
    for (const auto word : h)
        for (int shift = 28; shift >= 0; shift -= 4) out += hex[(word >> shift) & 0xf];
    return out;
}

struct Digest {
    std::string path, sha256;
    bool direct{};
};

// The quoted includes of one file. Angle-bracket includes are the standard library.
std::vector<std::string> quoted_includes(const std::string& text) {
    std::vector<std::string> names;
    std::istringstream lines(text);
    std::string line;
    while (std::getline(lines, line)) {
        const auto start = line.find_first_not_of(" \t");
        if (start == std::string::npos || line.compare(start, 8, "#include") != 0) continue;
        const auto open = line.find('"', start + 8);
        if (open == std::string::npos) continue;
        const auto close = line.find('"', open + 1);
        check(close != std::string::npos, "an unterminated #include: " + line);
        names.push_back(line.substr(open + 1, close - open - 1));
    }
    return names;
}

// Every repository header the oracle code compiles, directly or through another, found the way the
// compiler finds a quoted include here: beside the including file first, then from the checkout root.
std::vector<Digest> header_closure(const fs::path& root, const std::vector<std::string>& direct) {
    std::map<std::string, Digest> headers;
    std::vector<std::string> pending;
    for (const auto& path : direct) {
        headers.try_emplace(path, Digest{path, {}, true});
        pending.push_back(path);
    }
    while (!pending.empty()) {
        const std::string relative = pending.back();
        pending.pop_back();
        const auto text = stored_text(root / relative);
        headers.at(relative).sha256 = sha256(text);
        for (const auto& name : quoted_includes(text)) {
            const auto beside = (fs::path(relative).parent_path() / name).lexically_normal().generic_string();
            const auto from_root = fs::path(name).lexically_normal().generic_string();
            const std::string next = fs::is_regular_file(root / beside) ? beside : from_root;
            check(fs::is_regular_file(root / next), name + ", included by " + relative + ", is not in " + root.generic_string());
            if (headers.try_emplace(next, Digest{next, {}, false}).second) pending.push_back(next);
        }
    }
    std::vector<Digest> out;
    for (auto& entry : headers) out.push_back(std::move(entry.second));
    return out;
}

Digest source_digest(const fs::path& root, const std::string& relative) {
    return {relative, sha256(stored_text(root / relative)), false};
}

// One line's code without its // comment and without the spaces outside string and character literals,
// so a block can be compared with its copy whatever the layout. Both sides go through it, so a literal it
// could misread (none of the replayed lines has a raw string or a digit separator) reads alike on both.
std::string squash(std::string_view line) {
    std::string out;
    char quote = 0;
    for (std::size_t i = 0; i < line.size(); ++i) {
        const char c = line[i];
        if (quote != 0) {
            out += c;
            if (c == '\\' && i + 1 < line.size()) out += line[++i];
            else if (c == quote) quote = 0;
        } else if (c == '"' || c == '\'') {
            quote = c;
            out += c;
        } else if (c == '/' && i + 1 < line.size() && line[i + 1] == '/') {
            break;
        } else if (c != ' ' && c != '\t') {
            out += c;
        }
    }
    return out;
}

std::string trimmed(std::string_view line) {
    const auto first = line.find_first_not_of(" \t");
    if (first == std::string_view::npos) return {};
    return std::string(line.substr(first, line.find_last_not_of(" \t") - first + 1));
}

// The squashed code this program replays for one Host test: the lines between its "host-block <name>
// begins" and "host-block <name> ends" comments below.
std::string replayed_block(const std::vector<std::string>& own, const std::string& name) {
    const std::string begins = "// host-block " + name + " begins", ends = "// host-block " + name + " ends";
    std::size_t at = 0;
    while (at < own.size() && trimmed(own[at]) != begins) ++at;
    check(at < own.size(), "oracle_freeze.cpp has no \"" + begins + "\" line");
    std::string block;
    for (++at; at < own.size() && trimmed(own[at]) != ends; ++at) block += squash(own[at]);
    check(at < own.size() && !block.empty(), "oracle_freeze.cpp has no code before \"" + ends + "\"");
    return block;
}

// Where the Host test's code that a block replays sits in plugin_tests.cpp, and its hash.
struct HostLines {
    std::size_t first{}, last{};
    std::string sha256;
};

// The block must appear in plugin_tests.cpp exactly once, starting and ending on whole lines. Those
// lines are hashed as git stores them, as `sed -n <first>,<last>p` prints them from the blob.
HostLines host_lines(const std::vector<std::string>& host, const std::string& block, const std::string& name) {
    std::string joined;
    std::vector<std::size_t> starts;
    starts.reserve(host.size() + 1);
    for (const auto& line : host) {
        starts.push_back(joined.size());
        joined += squash(line);
    }
    starts.push_back(joined.size());
    const auto at = joined.find(block);
    check(at != std::string::npos, "the replayed " + name + " block is no longer in plugin_tests.cpp: the Host test changed, "
          "so copy its code into this program again before freezing");
    check(joined.find(block, at + 1) == std::string::npos, "the replayed " + name + " block appears more than once in plugin_tests.cpp");
    const auto end = at + block.size();
    std::size_t first = 0;
    while (first < host.size() && starts[first + 1] <= at) ++first;
    std::size_t last = first;
    while (last < host.size() && starts[last + 1] < end) ++last;
    check(first < host.size() && starts[first] == at && last < host.size() && starts[last + 1] == end,
          "the replayed " + name + " block matches plugin_tests.cpp only partway through a line");
    std::string text;
    for (std::size_t line = first; line <= last; ++line) text += host[line] + '\n';
    return {first + 1, last + 1, sha256(text)};
}

struct Rapidjson {
    std::string commit;
    std::size_t files{};
};

// RapidJSON wrote and read every number the Host's Lua received. Its files are kept byte for byte
// (-text in .gitattributes), so each must have the SHA-256 that External/manifest.json pins, and no
// unlisted file may sit beside them, as the Luau runner checks External/luau.
Rapidjson pinned_rapidjson(const fs::path& root, const Json& manifest) {
    const auto& entry = manifest.at("rapidjson");
    const auto& listed = entry.at("files").items();
    const auto folder = root / "External" / "rapidjson";
    std::string problems;
    for (const auto& [name, expected] : listed) {
        if (!fs::is_regular_file(folder / name)) problems += "\n  missing " + name;
        else if (sha256(read_file(folder / name)) != expected.string()) problems += "\n  changed " + name;
    }
    for (const auto& file : fs::recursive_directory_iterator(folder)) {
        if (!file.is_regular_file()) continue;
        const auto name = file.path().lexically_relative(folder).generic_string();
        if (!listed.contains(name)) problems += "\n  not in the manifest: " + name;
    }
    check(problems.empty(), "External/rapidjson does not match External/manifest.json:" + problems);
    return {entry.at("commit").string(), listed.size()};
}

// What made the rows besides the code: the compiler and its settings did the arithmetic, the C runtime
// (here the static UCRT of the Windows SDK) gave sin, cos and atan2, and RapidJSON wrote the number text.
// Another of any of them may change a last bit.
struct Build {
    std::string compiler, configuration, standard, architecture, floating_point, windows_sdk;
    Rapidjson rapidjson;
};

Build build_settings(Rapidjson rapidjson) {
    Build out;
#if defined(__clang__)
    out.compiler = std::string("clang ") + __clang_version__;
#elif defined(_MSC_FULL_VER)
    out.compiler = "MSVC " + std::to_string(_MSC_FULL_VER / 10000000) + '.' + std::to_string(_MSC_FULL_VER / 100000 % 100) + '.' +
        std::to_string(_MSC_FULL_VER % 100000) + '.' + std::to_string(_MSC_BUILD);
#elif defined(__GNUC__)
    out.compiler = std::string("GCC ") + __VERSION__;
#else
    out.compiler = "unknown";
#endif
#if defined(_MSVC_LANG)
    out.standard = std::to_string(_MSVC_LANG);
#else
    out.standard = std::to_string(__cplusplus);
#endif
#if defined(_M_X64) || defined(__x86_64__)
    out.architecture = "x64";
#elif defined(_M_ARM64) || defined(__aarch64__)
    out.architecture = "arm64";
#elif defined(_M_IX86) || defined(__i386__)
    out.architecture = "x86";
#else
    out.architecture = "unknown";
#endif
#if defined(_M_FP_FAST) || defined(__FAST_MATH__)
    out.floating_point = "fast";
#elif defined(_M_FP_STRICT)
    out.floating_point = "strict";
#elif defined(_M_FP_PRECISE)
    out.floating_point = "precise";
#else
    out.floating_point = "compiler default";
#endif
    out.configuration = BMX_ORACLE_CONFIGURATION;
    out.windows_sdk = BMX_ORACLE_WINDOWS_SDK;
    out.rapidjson = std::move(rapidjson);
    return out;
}

// --- The three Host scenarios, replayed. Each block is the Host test's own code; main() refuses to run
// when a block between its host-block comments no longer appears in plugin_tests.cpp. ---

// plugin_tests.cpp:5012-5057: eight scenarios of twenty rows through the retained quick switch,
// ordinary press and toggle; the Lua compares 6 fields of each of the 160 rows.
Json equipment_reference() {
    namespace bmx = dingosdk::bmx;
    // host-block equipment begins
    Json reference = Json::array();
    for (unsigned scenario = 0; scenario < 8; ++scenario) {
        bmx::BikeQuickSwitchButton quick;
        bmx::BikeInteractionButton ordinary;
        bmx::EquipmentToggleKey toggle;
        unsigned device = 1;
        std::uint64_t clock = 100, wall = 100;
        bool allowed = true;
        unsigned owner_id = 1;
        for (unsigned row = 0; row < 20; ++row) {
            const bool reset = row == 0;
            bool quick_reset = false;
            const bool north = row == 1 || row == 2 || row == 6 || row == 7 || row == 8 ||
                row == 11 || row == 12 || row == 15 || row == 16 || row == 17;
            const bool shoulder = row == 2 || row == 5 || row == 6 || row == 7 ||
                row == 11 || row == 12 || row == 15 || row == 16 || row == 17;
            if (row == 2 || row == 7) { clock += 600; wall += 600; }
            if (row == 11) {
                if (scenario == 0) owner_id = 2;
                if (scenario == 1) owner_id = 0;
                if (scenario == 2) clock = 1;
                if (scenario == 3) { quick.reset(); quick_reset = true; }
                if (scenario == 4) device = 2;
                if (scenario == 5) allowed = false;
                if (scenario == 6) device = 0;
            }
            if (row == 12) { allowed = true; if (scenario == 1) owner_id = 1; if (scenario == 6) device = 1; }
            if (row == 15) device = 3;
            if (row == 16) allowed = false;
            if (row == 17) allowed = true;
            const bool observed = quick.owner_sample_needed(north, shoulder);
            const auto owner = owner_id == 0 ? bmx::BikeQuickSwitchOwner{} : bmx::BikeQuickSwitchOwner{1, 2, 3, 4, owner_id};
            const auto event = quick.update(north, shoulder, allowed, device, observed, owner, clock);
            // The original composition requires a valid source for both latches.
            const auto interaction = ordinary.update(north, allowed && device != 0 && !event.suppress_north, wall);
            const bool toggled = toggle.update(north, allowed && device != 0);
            const char* action = interaction == bmx::BikeInteraction::tap ? "tap" : interaction == bmx::BikeInteraction::hold ? "hold" : "none";
            reference.push_back(Json{{"reset", reset}, {"quick_reset", quick_reset}, {"north", north}, {"shoulder", shoulder},
                {"allowed", allowed}, {"device", device}, {"owner", owner_id == 0 ? "" : owner_id == 1 ? "rider-a" : "rider-b"},
                {"clock", clock}, {"wall", wall}, {"observed", observed}, {"pressed", event.pressed},
                {"suppress", event.suppress_north}, {"capture", event.capture_north}, {"interaction", action}, {"toggle", toggled}});
            ++clock; ++wall;
        }
    }
    // host-block equipment ends
    return reference;
}

struct ForceOracle {
    Json reference, projections;
};

// plugin_tests.cpp:5511-5623: 83 controller steps of the portable chassis kernel and 18 direct
// coupled-brake projections.
ForceOracle force_reference() {
    namespace chassis = dingosdk::bmx::chassis_control;
    // host-block force begins
    Json reference = Json::array();
    const auto append = [&](double speed, chassis::Controls controls, const char* status = "hit", double separation = 0,
                            double h = chassis::verified_native_seconds, double bank = 0, double tilt = 0,
                            double longitudinal = 1, double lateral = 1, unsigned variant = 0) {
        auto body = chassis::proposed_body(); body.center_of_mass = {0, .9, -.05}; body.linear_velocity = {0, 0, speed};
        body.orientation = {std::cos(bank / 2) * std::sin(tilt / 2), std::sin(bank / 2) * std::sin(tilt / 2),
                            std::sin(bank / 2) * std::cos(tilt / 2), std::cos(bank / 2) * std::cos(tilt / 2)};
        const auto turn = [&](chassis::Vec v) { return chassis::detail::turn(body.orientation, v); };
        body.center_of_mass = turn(body.center_of_mass); body.linear_velocity = turn(body.linear_velocity);
        if (bank != 0 || tilt != 0) body.angular_velocity = turn({.07, -.11, .03});
        auto wheels = chassis::proposed_wheels(); for (auto& wheel : wheels) wheel.angular_speed = speed / wheel.radius;
        if (variant) {
            body.inertia_body = variant == 7 ? chassis::Vec{1e9, 1e9, 1e9} : chassis::Vec{11, 37, 5};
            body.center_of_mass = chassis::detail::add(body.center_of_mass, {3, 1, -2});
            wheels[0].radius *= .9; wheels[0].inertia *= .7; wheels[1].radius *= 1.1; wheels[1].inertia *= 1.3;
            for (auto& wheel : wheels) wheel.angular_speed = speed / wheel.radius;
        }
        std::array<chassis::ContactSample, 2> samples{};
        for (unsigned i = 0; i < 2; ++i) {
            auto& sample = samples[i]; sample.separation = separation;
            sample.contact.status = std::string_view(status) == "hit" ? dingosdk::bmx::tire::ContactStatus::hit :
                std::string_view(status) == "clear" ? dingosdk::bmx::tire::ContactStatus::clear : dingosdk::bmx::tire::ContactStatus::unavailable;
            sample.contact.point = turn({0, 0, i == 0 ? .525 : -.525});
            sample.contact.normal = turn({0, 1, 0}); sample.contact.forward = turn({0, 0, 1});
            if (variant) sample.contact.point = chassis::detail::add(sample.contact.point, {3, 1, -2});
            if (variant && variant % 3 == i + 1) sample.contact.status = dingosdk::bmx::tire::ContactStatus::clear;
        }
        chassis::Tuning tuning; tuning.friction = {longitudinal, lateral};
        if (variant) {
            tuning.contact_iterations = variant % 2 ? 1 : 3;
            tuning.brake_iterations = variant % 3 == 0 ? 96 : variant % 2 ? 1 : 3;
            if (variant % 4 == 1) tuning.front_brake_torque = 0;
            if (variant % 4 == 2) tuning.rear_brake_torque = 0;
            if (variant == 6) tuning.force_limit = 100;
        }
        chassis::Controller controller{tuning};
        const auto out = controller.step(h, body, wheels, samples, controls);
        Json expected{{"valid", out.valid}, {"grounded", out.grounded}, {"hop_applied", out.hop_applied},
            {"force", out.force}, {"torque", out.torque}, {"hop_impulse", out.hop_impulse},
            {"normal_load", out.normal_load}, {"normal_impulse", out.normal_impulse}, {"longitudinal_impulse", out.longitudinal_impulse},
            {"lateral_impulse", out.lateral_impulse}, {"brake_impulse", out.brake_impulse}, {"front_steer_angle", out.front_steer_angle},
            {"requested_front_steer_angle", out.requested_front_steer_angle}, {"turning_lean_angle", out.turning_lean_angle},
            {"contact_scale", out.contact_scale}, {"spin", Json::array({out.wheels[0].angular_speed, out.wheels[1].angular_speed})}};
        constexpr const char* issues[]{"none", "unsupported_step", "invalid_sample", "unavailable_contact", "penetration_limit", "output_limit"};
        expected["issue"] = issues[static_cast<unsigned>(out.issue)]; expected["consumed_hop"] = controller.consumed_hop_event_id();
        Json input{{"enabled", controls.enabled}, {"pedal", controls.pedal}, {"brake", controls.brake}, {"steer", controls.steer},
            {"manual", controls.manual}, {"nose_manual", controls.nose_manual}, {"air_yaw", controls.air_yaw},
            {"hop_strength", controls.hop_strength}, {"hop_event_id", controls.hop_event_id}};
        Json input_body{{"mass", body.mass}, {"inertia_body", body.inertia_body}, {"orientation", body.orientation},
            {"center_of_mass", body.center_of_mass}, {"linear_velocity", body.linear_velocity}, {"angular_velocity", body.angular_velocity}};
        Json input_wheels = Json::array(), input_samples = Json::array();
        for (unsigned i = 0; i < 2; ++i) {
            input_wheels.push_back(Json{{"radius", wheels[i].radius}, {"inertia", wheels[i].inertia}, {"angular_speed", wheels[i].angular_speed}});
            const auto& s = samples[i];
            const char* actual_status = s.contact.status == dingosdk::bmx::tire::ContactStatus::hit ? "hit" :
                s.contact.status == dingosdk::bmx::tire::ContactStatus::clear ? "clear" : "unavailable";
            input_samples.push_back(Json{{"contact", Json{{"status", actual_status}, {"point", s.contact.point}, {"normal", s.contact.normal},
                {"forward", s.contact.forward}, {"surface_velocity", s.contact.surface_velocity}}}, {"separation", separation}});
        }
        reference.push_back(Json{{"body", input_body}, {"wheels", input_wheels}, {"samples", input_samples}, {"h", h},
            {"tuning", Json{{"friction", Json{{"longitudinal_friction", longitudinal}, {"lateral_friction", lateral}}},
                {"contact_iterations", tuning.contact_iterations}, {"brake_iterations", tuning.brake_iterations}, {"front_brake_torque", tuning.front_brake_torque},
                {"rear_brake_torque", tuning.rear_brake_torque}, {"force_limit", tuning.force_limit}}}, {"controls", input}, {"result", expected}});
    };
    append(0, {});
    append(5, chassis::Controls{.pedal = 1});
    for (double speed : {-8., 2., 8.}) for (double steer : {-1., 1.}) append(speed, chassis::Controls{.steer = steer});
    append(5, chassis::Controls{.brake = 1}); append(-5, chassis::Controls{.brake = 1});
    append(0, chassis::Controls{.manual = 1}); append(0, chassis::Controls{.nose_manual = 1});
    append(0, chassis::Controls{.hop_strength = 1, .hop_event_id = 1});
    append(0, chassis::Controls{.hop_strength = .25, .hop_event_id = 1});
    append(0, chassis::Controls{.air_yaw = 1}, "clear"); append(0, chassis::Controls{.manual = 1}, "clear");
    append(0, {}, "unavailable"); append(0, {}, "hit", 0, chassis::verified_native_seconds * 2);
    append(0, chassis::Controls{.hop_strength = 1, .hop_event_id = 1}, "hit", .01);
    for (double bank : {-.2, .2}) for (double tilt : {-.15, .15}) for (double speed : {-4., 4.})
        for (const auto friction : {std::array<double, 2>{0, 1}, std::array<double, 2>{1, 0}, std::array<double, 2>{.3, .8}}) {
            append(speed, chassis::Controls{.brake = 1, .steer = .5}, "hit", -.002, chassis::verified_native_seconds, bank, tilt, friction[0], friction[1]);
            append(speed, chassis::Controls{.steer = -.7, .manual = .2}, "hit", 0, chassis::verified_native_seconds, bank, tilt, friction[0], friction[1]);
        }
    for (unsigned variant = 1; variant <= 7; ++variant) {
        append(3, chassis::Controls{.brake = 1, .steer = -.4}, "hit", -.001, chassis::verified_native_seconds, .2, -.15, .7, .3, variant);
        append(-3, chassis::Controls{.steer = .4}, "hit", 0, chassis::verified_native_seconds, -.2, .15, .3, .7, variant);
    }
    append(0, chassis::Controls{.hop_strength = 1, .hop_event_id = 7}, "clear");
    append(0, chassis::Controls{.enabled = false, .hop_strength = 1, .hop_event_id = 7});
    Json projections = Json::array();
    const auto projection = [&](chassis::coupled_brake::Matrix k, std::array<double, 3> g, std::array<double, 3> limits) {
        std::array<double, 3> impulse{};
        const bool valid = chassis::coupled_brake::detail::constrained(k, g, limits, impulse);
        projections.push_back(Json{{"k", k}, {"g", g}, {"limits", limits}, {"valid", valid}, {"impulse", impulse}});
    };
    const chassis::coupled_brake::Matrix identity{{{{1, 0, 0}}, {{0, 1, 0}}, {{0, 0, 1}}}};
    const chassis::coupled_brake::Matrix nonsymmetric{{{{2, .25, -.5}}, {{.3, 1, -.2}}, {{-.4, -.3, 2}}}};
    projection(identity, {.2, .1, 100}, {1, 1, 1}); projection(identity, {.2, .1, -100}, {1, 1, 1});
    projection(nonsymmetric, {2, 1, 100}, {1, 1, 1}); projection(nonsymmetric, {2, 1, -100}, {1, 1, 1});
    projection(identity, {.2, -.3, .1}, {1, 1, 1});
    projection(identity, {.2, .1, 1 + 1e-13}, {1, 1, 1}); projection(identity, {.2, .1, -1 - 1e-13}, {1, 1, 1});
    projection({{{{1, 0, 2}}, {{0, 1, 0}}, {{2, 0, 1}}}}, {0, 0, 100}, {1, 1, 1});
    projection(identity, {10, 3, 100}, {0, 1, 1}); projection(identity, {3, 10, 100}, {1, 0, 1});
    projection(identity, {10, 3, 100}, {1, 1, 0});
    projection({{{{1e200, 0, 0}}, {{0, 1e-200, 0}}, {{0, 0, 1}}}}, {1e199, 0, 0}, {1, 1, 1});
    projection({{{{1e-200, 0, 0}}, {{0, 1e-200, 0}}, {{0, 0, 1}}}}, {1, 1, 0}, {1, 1, 1});
    projection({{{{1, 0, 0}}, {{0, 1e-14, 0}}, {{0, 0, 1}}}}, {3, 1e-10, .5}, {1, 1, 1});
    projection(identity, {2, 1, -10}, {0, 0, 1});
    projection({{{{1, 2, 0}}, {{2, 1, 0}}, {{0, 0, 1}}}}, {0, 0, 100}, {1, 1, 1});
    // Actual slope solves reached these valid brackets only two to nine ULPs
    // wide. Endpoint stagnation or twelve valid probes must retain refinement.
    projection({{{{1.225284966024359, -3.683471955280575e-17, 0}},
                  {{-3.683471955280575e-17, .4929425291155018, 0}}, {{0, 0, 1}}}},
               {17.01065392498224, 2.800646359863398, 0}, {1, 1, 1});
    projection({{{{2.3255356081490772, -.02506090728327499, 0}},
                  {{-.02506090728327499, .18581329903843272, 0}}, {{0, 0, 1}}}},
               {3.2303603001549694, 2.4246027387432054, 0}, {1, 1, 1});
    // host-block force ends
    return {std::move(reference), std::move(projections)};
}

// plugin_tests.cpp:8292-8315: eight authored frames through the native world transforms, with the
// collision capsules relative to the centre of mass.
Json spawn_reference() {
    namespace world = dingosdk::bmx::world;
    // host-block spawn begins
    Json references = Json::array();
    for (unsigned test = 0; test < 8; ++test) {
        dingosdk::bmx::visual::Frame frame;
        const auto angle = static_cast<float>(test) * .17f;
        frame.position = {test % 2 ? 1000.f : 0.f, 2.f, -3.f};
        frame.chassis_quaternion_available = true;
        frame.chassis_quaternion = {.2f * std::sin(angle), .4f * std::sin(angle), .894427191f * std::sin(angle), std::cos(angle)};
        frame.steer = angle; frame.front_wheel_phase = -angle * 2; frame.rear_wheel_phase = angle * 3;
        frame.crank_phase = angle * 4; frame.barspin = -angle; frame.tailwhip = angle * .5f;
        frame.movement_bike_pitch = angle * .3f; frame.movement_bike_roll = -angle * .7f;
        std::array<world::Matrix, world::part_count> expected;
        check(world::transforms(frame, expected), "authored reference math accepts fixture");
        auto row = Json::object(); row["root"] = frame.position; row["q"] = frame.chassis_quaternion; row["expected"] = expected;
        row["capsules"] = Json::array();
        for (const auto& capsule : dingosdk::bmx::collision_envelope::capsules) {
            auto a = capsule.a, b = capsule.b;
            for (unsigned axis = 0; axis < 3; ++axis) { a[axis] -= dingosdk::bmx::geometry::com_from_root[axis]; b[axis] -= dingosdk::bmx::geometry::com_from_root[axis]; }
            row["capsules"].push_back(Json{{"a", a}, {"b", b}, {"radius", capsule.radius}});
        }
        row["pose"] = {{"steer", frame.steer}, {"front_wheel_phase", frame.front_wheel_phase}, {"rear_wheel_phase", frame.rear_wheel_phase},
            {"crank_phase", frame.crank_phase}, {"barspin", frame.barspin}, {"tailwhip", frame.tailwhip},
            {"movement_bike_pitch", frame.movement_bike_pitch}, {"movement_bike_roll", frame.movement_bike_roll}};
        references.push_back(row);
    }
    // host-block spawn ends
    return references;
}

// --- What the Host's Lua received, and its Lua spelling. ---

// The Host test embedded value.dump() in its main.lua; reskate.json.decode parsed it with these
// limits (plugin_api.cpp, decode) and pushed every number as a double and every null as nil.
struct Embedded {
    std::string field, text;
    Json value;
    unsigned nulls{};
};

unsigned count_nulls(const Json& value) {
    if (value.is_null()) return 1;
    unsigned nulls = 0;
    if (value.is_array()) {
        for (const auto& item : value) nulls += count_nulls(item);
    } else if (value.is_object()) {
        for (const auto& entry : value.items()) nulls += count_nulls(entry.second);
    }
    return nulls;
}

Embedded as_embedded(std::string field, const Json& value) {
    Embedded out{std::move(field), value.dump(), {}, 0};
    out.value = Json::parse(out.text, dingosdk::JsonLimits{16u << 20, 64, 1u << 20});
    out.nulls = count_nulls(out.value);
    // Without a nonfinite number the round trip must give back every value unchanged.
    check(out.nulls != 0 || out.value == value, "the JSON round trip of " + out.field + " changed a value");
    return out;
}

// Shortest round-trip digits: a correctly rounding strtod, as Luau's compiler uses, reads back the
// exact double. Zero keeps its sign, as RapidJSON's "-0.0" did.
std::string lua_number(double value) {
    check(std::isfinite(value), "a nonfinite number reached the Lua writer");
    if (value == 0) return std::signbit(value) ? "-0.0" : "0";
    std::array<char, 64> text{};
    const auto result = std::to_chars(text.data(), text.data() + text.size(), value);
    check(result.ec == std::errc{}, "a number could not be written");
    return std::string(text.data(), result.ptr);
}

// Every byte outside printable ASCII, and the quote and backslash, as a three-digit decimal escape.
std::string lua_string(std::string_view text) {
    std::string out = "\"";
    for (const char c : text) {
        const auto byte = static_cast<unsigned char>(c);
        if (byte >= 0x20 && byte < 0x7f && c != '"' && c != '\\') {
            out += c;
            continue;
        }
        out += '\\';
        out += static_cast<char>('0' + byte / 100);
        out += static_cast<char>('0' + byte / 10 % 10);
        out += static_cast<char>('0' + byte % 10);
    }
    return out + '"';
}

std::string lua_key(std::string_view key) {
    static constexpr std::array<std::string_view, 21> reserved{"and", "break", "do", "else", "elseif", "end", "false",
        "for", "function", "if", "in", "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"};
    const auto letter = [](char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'; };
    bool name = !key.empty() && letter(key.front()) &&
        std::find(reserved.begin(), reserved.end(), key) == reserved.end();
    for (const char c : key) name = name && (letter(c) || (c >= '0' && c <= '9'));
    return name ? std::string(key) : "[" + lua_string(key) + "]";
}

void lua_value(std::string& out, const Json& value) {
    if (value.is_null()) out += "nil";
    else if (value.is_boolean()) out += value.get<bool>() ? "true" : "false";
    else if (value.is_number()) out += lua_number(value.get<double>());
    else if (value.is_string()) out += lua_string(value.string());
    else {
        out += '{';
        bool first = true;
        if (value.is_array()) {
            for (const auto& item : value) {
                if (!first) out += ',';
                first = false;
                lua_value(out, item);
            }
        } else {
            for (const auto& [key, item] : value.items()) {
                if (!first) out += ',';
                first = false;
                out += lua_key(key);
                out += '=';
                lua_value(out, item);
            }
        }
        out += '}';
    }
}

struct Context {
    std::string commit;
    std::vector<Digest> headers, sources, generator;
    bool generator_in_source{};
    Build build;
};

void lua_digests(std::string& out, std::string_view indent, const std::vector<Digest>& digests) {
    for (const auto& digest : digests) {
        out += indent;
        out += "{path = " + lua_string(digest.path) + ", sha256 = " + lua_string(digest.sha256) +
               (digest.direct ? ", direct = true" : "") + "},\n";
    }
}

// One data module: provenance first, then each embedded list, one row per line.
std::string lua_module(std::string_view oracle, std::string_view host_test, std::string_view summary, const Context& context,
                       const HostLines& lines, const std::vector<Embedded>& fields,
                       const std::vector<std::pair<std::string, std::size_t>>& counts) {
    std::string out;
    out += "-- Generated by contrib/bmx-lab/oracle-freeze (bmx_oracle_freeze). Do not edit: the native code that\n";
    out += "-- made these rows is gone from ReSkate, so they cannot be made again. See contrib/bmx-lab/test-data.\n";
    out += "-- ";
    out += summary;
    out += "\nreturn {\n    provenance = {\n";
    out += "        format = \"bmx-oracle-rows-v1\",\n";
    out += "        oracle = " + lua_string(oracle) + ",\n";
    out += "        host_test = " + lua_string(host_test) + ",\n";
    out += "        source_commit = " + lua_string(context.commit) + ",\n";
    out += "        file_hashes = \"SHA-256 of each file as git stores it: CRLF read as LF, External/rapidjson byte for byte\",\n";
    out += "        host_lines = {path = \"Extension/Plugins/Test/plugin_tests.cpp\", first = " + std::to_string(lines.first) +
           ", last = " + std::to_string(lines.last) + ", sha256 = " + lua_string(lines.sha256) + "},\n";
    unsigned nulls = 0;
    for (const auto& field : fields) nulls += field.nulls;
    out += "        nulls = " + std::to_string(nulls) + ",\n";
    for (const auto& [name, count] : counts) out += "        " + name + " = " + std::to_string(count) + ",\n";
    out += "        json = {\n";
    for (const auto& field : fields)
        out += "            {field = " + lua_string(field.field) + ", bytes = " + std::to_string(field.text.size()) +
               ", sha256 = " + lua_string(sha256(field.text)) + "},\n";
    const auto& build = context.build;
    out += "        },\n        build = {\n";
    out += "            compiler = " + lua_string(build.compiler) + ",\n";
    out += "            configuration = " + lua_string(build.configuration) + ",\n";
    out += "            standard = " + lua_string(build.standard) + ",\n";
    out += "            architecture = " + lua_string(build.architecture) + ",\n";
    out += "            floating_point = " + lua_string(build.floating_point) + ",\n";
    out += "            windows_sdk = " + lua_string(build.windows_sdk) + ",\n";
    out += "            rapidjson = " + lua_string(build.rapidjson.commit) + ",\n";
    out += "            rapidjson_files = " + std::to_string(build.rapidjson.files) + ",\n";
    out += "        },\n        headers = {\n";
    lua_digests(out, "            ", context.headers);
    out += "        },\n        sources = {\n";
    lua_digests(out, "            ", context.sources);
    out += "        },\n        generator = {\n";
    out += std::string("            in_source_checkout = ") + (context.generator_in_source ? "true" : "false") + ",\n";
    out += "            files = {\n";
    lua_digests(out, "                ", context.generator);
    out += "            },\n        },\n    },\n";
    for (const auto& field : fields) {
        out += "    " + field.field + " = {\n";
        for (const auto& row : field.value) {
            out += "        ";
            lua_value(out, row);
            out += ",\n";
        }
        out += "    },\n";
    }
    out += "}\n";
    return out;
}

std::size_t count_valid(const Json& rows, bool nested) {
    std::size_t valid = 0;
    for (const auto& row : rows) {
        const auto& flag = nested ? row.at("result").at("valid") : row.at("valid");
        if (flag.is_boolean() && flag.get<bool>()) ++valid;
    }
    return valid;
}

bool valid_commit(std::string_view text) {
    return text.size() == 40 && std::all_of(text.begin(), text.end(), [](char c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'); });
}
}

int main(int argc, char** argv) {
    try {
        const std::vector<std::string_view> arguments(argv + 1, argv + argc);
        std::string commit;
        fs::path out_folder;
        bool usage = arguments.size() != 4;
        for (std::size_t i = 0; !usage && i < arguments.size(); i += 2) {
            if (arguments[i] == "--source-commit") commit = std::string(arguments[i + 1]);
            else if (arguments[i] == "--out") out_folder = fs::path(arguments[i + 1]);
            else usage = true;
        }
        if (usage || commit.empty() || out_folder.empty())
            throw std::runtime_error("usage: bmx_oracle_freeze --source-commit <full commit of the ReSkate checkout> --out <test-data folder>");
        check(valid_commit(commit), "--source-commit must be the full 40-character lowercase commit, as git rev-parse HEAD prints it");
        const fs::path root = BMX_ORACLE_RESKATE_SOURCE_DIR;
        check(fs::is_directory(root), "the ReSkate checkout this program was built from is gone: " + root.generic_string());
        check(fs::is_directory(out_folder), "the --out folder does not exist: " + out_folder.generic_string());

        const auto equipment_file = out_folder / "equipment_reference_rows.lua";
        const auto force_file = out_folder / "force_reference_rows.lua";
        const auto spawn_file = out_folder / "spawn_reference_rows.lua";
        for (const auto& file : {equipment_file, force_file, spawn_file})
            check(!fs::exists(file), file.generic_string() + " exists. Frozen rows are made once; delete them on purpose first to make them again.");

        // This program's own files, named from the checkout that holds it, which is not the source checkout
        // when RESKATE_SOURCE_DIR names another one.
        const fs::path generator_root = BMX_ORACLE_GENERATOR_ROOT;
        const std::string generator_folder = BMX_ORACLE_GENERATOR_FOLDER;
        const auto own_text = stored_text(generator_root / generator_folder / "oracle_freeze.cpp");
        std::error_code same_checkout_error;
        const bool generator_in_source = fs::equivalent(root, generator_root, same_checkout_error);

        // The replayed code must still be the Host test's, and RapidJSON the pinned one, before any row is made.
        const auto host = lines_of(stored_text(root / "Extension/Plugins/Test/plugin_tests.cpp"));
        const auto own = lines_of(own_text);
        const auto equipment_lines = host_lines(host, replayed_block(own, "equipment"), "equipment");
        const auto force_lines = host_lines(host, replayed_block(own, "force"), "force");
        const auto spawn_lines = host_lines(host, replayed_block(own, "spawn"), "spawn");
        const auto manifest = Json::parse(stored_text(root / "External/manifest.json"));

        Context context{commit,
            header_closure(root, {"Engine/Core/Json/json.h", "Engine/Game/BMX/bmx_chassis_control.h", "Engine/Game/BMX/bmx_interaction.h",
                "Engine/Game/BMX/equipment_switch.h", "Extension/BMX/bmx_world_transform.h", "Extension/BMX/bmx_collision_envelope.h"}),
            {source_digest(root, "Engine/Core/Json/json.cpp"), source_digest(root, "Extension/Plugins/Test/plugin_tests.cpp"),
                source_digest(root, "External/manifest.json")},
            {source_digest(generator_root, generator_folder + "/CMakeLists.txt"),
                {generator_folder + "/oracle_freeze.cpp", sha256(own_text), false}},
            generator_in_source, build_settings(pinned_rapidjson(root, manifest))};

        const auto equipment = as_embedded("reference", equipment_reference());
        check(equipment.value.size() == 160, "the equipment oracle is 8 scenarios of 20 rows");
        const auto force = force_reference();
        const auto force_rows = as_embedded("reference", force.reference);
        const auto projections = as_embedded("projections", force.projections);
        check(force_rows.value.size() == 83 && projections.value.size() == 18, "the force oracle is 83 steps and 18 projections");
        const auto spawn = as_embedded("reference", spawn_reference());
        check(spawn.value.size() == 8, "the spawn oracle is 8 authored frames");

        const auto valid_steps = count_valid(force_rows.value, true);
        const auto valid_projections = count_valid(projections.value, false);
        const std::vector<std::pair<fs::path, std::string>> modules{
            {equipment_file, lua_module("equipment", "bmx_lua_equipment_requests_match_the_retained_gesture_rules",
                "Retained C++ gesture rules (quick switch, ordinary press, toggle) for equipment_tests.run(reference).",
                context, equipment_lines, {equipment}, {{"rows", equipment.value.size()}})},
            {force_file, lua_module("force", "bmx_lua_forces_use_actual_modules_and_match_the_portable_kernel",
                "Portable C++ chassis kernel steps and coupled-brake projections for force_tests.run(reference, projections).",
                context, force_lines, {force_rows, projections},
                {{"rows", force_rows.value.size()}, {"valid_rows", valid_steps},
                 {"projection_rows", projections.value.size()}, {"valid_projection_rows", valid_projections}})},
            {spawn_file, lua_module("spawn", "bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement",
                "Authored C++ part transforms and collision capsules for the runner's spawn_math_tests.",
                context, spawn_lines, {spawn}, {{"rows", spawn.value.size()}})}};
        for (const auto& [file, text] : modules) {
            std::ofstream stream(file, std::ios::binary);
            stream.write(text.data(), static_cast<std::streamsize>(text.size()));
            stream.close();
            check(!stream.fail(), "could not write " + file.generic_string());
            std::cout << "bmx_oracle_freeze: wrote " << file.generic_string() << " (" << text.size() << " bytes)\n";
        }
        std::cout << "bmx_oracle_freeze: equipment rows=160, force rows=83 valid=" << valid_steps << " projections=18 valid="
                  << valid_projections << ", spawn frames=8 (2048 comparisons), nulls="
                  << equipment.nulls + force_rows.nulls + projections.nulls + spawn.nulls << ", headers=" << context.headers.size()
                  << ", Host lines " << equipment_lines.first << '-' << equipment_lines.last << ' ' << force_lines.first << '-'
                  << force_lines.last << ' ' << spawn_lines.first << '-' << spawn_lines.last << ", " << context.build.compiler << ' '
                  << context.build.configuration << ", source commit " << commit << '\n';
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "bmx_oracle_freeze failed: " << error.what() << '\n';
        return 1;
    }
}
