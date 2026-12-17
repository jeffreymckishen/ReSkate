// Exercise public mod discovery, approved source capture and the actual client Luau VM.
// Game-facing calls receive constructed state. The test writes only to a fresh test profile.
#include "Extension/Plugins/plugin_discovery.h"
#include "Engine/Vfs/mod_list.h"
#include "Engine/Game/Input/controller_bindings.h"
#include <iostream>
#include <stdexcept>
using namespace dingosdk::plugins;
namespace fs = std::filesystem;
namespace {
void require_ok(bool value, const std::string& what) {
    if (!value) throw std::runtime_error(what);
}
struct EmptyLevel final : Game {
    dingosdk::ControllerComboLatch latch;
    dingosdk::ControllerInput input{};
    std::uint32_t binding{};
    std::string owner;
    int presses{};
    bool inhibited{};
    std::string bind(std::string_view plugin, std::string_view action, std::uint32_t value) override {
        if (action == "bmx_return") { binding = value; owner = plugin; }
        return {};
    }
    std::vector<std::pair<std::string, std::string>> take_presses() override {
        if (binding && latch.update(binding, input, inhibited)) {
            ++presses;
            return {{owner, "bmx_return"}};
        }
        return {};
    }
    bool input_allowed() override { return true; }
    InputFocus input_focus() override { return {true, false, true}; }
    GameMenu game_menu() override { return {false, false, {}, true}; }
    std::optional<PadInput> gamepad(int) override { return PadInput{}; }
};
struct TestHost final : Environment {
    EmptyLevel level;
    fs::path storage;
    bool show{};
    unsigned errors{}, pages{}, panels{}, draws{};
    double clock = 1000;
    Game& game() override { return level; }
    void log(LogLevel kind, std::string_view text) override {
        if (kind == LogLevel::error) ++errors;
        std::cout << "Host: " << text << '\n';
    }
    void console(std::string_view text) override { std::cout << text << '\n'; }
    std::optional<bool> approved(const Candidate&) override { return true; }
    double now_ms() override { return clock; }
    fs::path storage_root() override { return storage; }
    bool builtin_command(std::string_view) override { return false; }
    bool panels_shown() override { return show; }
    void publish_pages(std::vector<dingosdk::plugin_ui::PageEntry> p) override { if (!p.empty()) ++pages; }
    void publish_panels(std::vector<dingosdk::plugin_ui::Panel> p) override { if (!p.empty()) ++panels; }
    void publish_layers(std::vector<dingosdk::plugin_ui::Layer> p) override { if (!p.empty()) ++draws; }
};
}
int main(int argc, char** argv) {
    try {
        require_ok(argc == 3 || argc == 4, "usage: bmx_host_test package fresh-profile [imports]");
        const bool imports = argc == 4;
        const fs::path source = fs::absolute(argv[1]);
        const fs::path root = fs::absolute(argv[2]);
        require_ok(!fs::exists(root), "only a fresh test profile is allowed");
        fs::create_directories(root / "Mods");
        fs::copy(source, root / "Mods" / "BMX", fs::copy_options::recursive);
        require_ok(dingosdk::mods::set_mod_enabled(root / "Mods", "BMX", true), "failed to enable fixture mod");
        FileChecks checks;
        const auto found = discover(root, checks);
        require_ok(found.size() == 1 && found.front().sources, "discovery did not snapshot the scripts");
        require_ok(found.front().refusal.empty(), found.front().refusal);
        TestHost env;
        env.storage = root / "storage";
        Host host(env, Side::client);
        const auto validate = [&] {
            const auto statuses = host.status();
            require_ok(statuses.size() == 1, "mod is missing");
            const auto& s = statuses.front();
            require_ok(s.state == "running", s.id + " " + s.state + " " + s.reason);
            require_ok(env.errors == 0, "VM errors occurred");
        };
        host.apply(found);
        validate();
        for (int i = 0; i < 240; ++i) {
            env.clock += 16;
            if (i == 2) host.set_level("BMX flat test");
            if (i == 130) host.set_level("");
            if (i == 140) host.set_level("BMX level two");
            if (!imports && argc == 3) {
                // Frame-sampled F8, held for 20 frames. Suppression needs a neutral frame.
                env.level.inhibited = i >= 38 && i < 41;
                const bool held = (i >= 8 && i < 28) || (i >= 39 && i < 45) || (i == 54);
                env.level.input.keys[0x77/64] = held ? std::uint64_t{1} << (0x77%64) : 0;
            }
            env.show = i >= 60 && i < 90;
            host.tick(16);
            validate();
        }
        if (!imports) {
            require_ok(env.pages && env.panels, "BMX menu did not render");
            require_ok(env.level.binding == (dingosdk::keyboard_binding_tag | 0x77u), "BMX did not register F8");
            require_ok(env.level.presses == 2, "F8 edge, inhibit, or release mismatch");
            std::cout << "PASS F8 stock latch held, inhibited, release and re-press with simulated key samples\n";
        }
        std::cout << "PASS discovery, plugin manifest, entry, 240 ticks and level changes. Page frames " << env.pages
                  << ", menu frames " << env.panels << ", draw frames " << env.draws << '\n';
        host.apply({});
        require_ok(host.status().empty() && env.errors == 0, "unload failed");
        host.apply(found);
        host.tick(16);
        validate();
        host.shutdown();
        require_ok(env.errors == 0, "shutdown failed");
        std::cout << "PASS unload, reload and shutdown\n";
        return 0;
    } catch (const std::exception& e) { std::cerr << "FAIL " << e.what() << '\n'; return 1; }
}
