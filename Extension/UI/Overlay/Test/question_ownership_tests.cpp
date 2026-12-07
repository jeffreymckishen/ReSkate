#include "Extension/UI/Overlay/overlay_internal.h"
#include "Extension/UI/Overlay/overlay.h"
#include "Extension/Input/native_input_source.h"
#include "Extension/Input/input_publication.h"
#include "Extension/Input/input_source_environment.h"
#include "Extension/Input/native_menu_observation.h"
#include <Windows.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string_view>

// The real overlay, message card and passive source are linked. The source runs on this
// fixture's clock and client thread, so the target must define DINGOSDK_INPUT_SOURCE_TEST.
#if !defined(DINGOSDK_INPUT_SOURCE_TEST)
#error "question_ownership needs DINGOSDK_INPUT_SOURCE_TEST for the source's test clock"
#endif

extern "C" unsigned question_unavailable_calls() noexcept;
extern "C" bool question_unavailable_tls_clean() noexcept;

namespace {
namespace ui = dingosdk::overlay;
namespace detail = dingosdk::overlay::detail;
namespace source = dingosdk::native_input_source;
namespace lease = dingosdk::input_lease;
namespace menu = dingosdk::native_menu_observation;
constexpr std::uint64_t owner = 21;
std::uint64_t fixture_now = 1000;
unsigned checks{};
void check(bool value, const char* why) {
    ++checks;
    if (!value) { std::fprintf(stderr, "FAIL %s\n", why); std::exit(1); }
}

// The runtime publishes the game's menu state and ticks the source before plugins run.
void client_tick() {
    menu::publish(menu::State::closed, fixture_now);
    source::tick(1, 2, true);
}
// One outer game poll whose original report passes unchanged, as the XInput wrapper reports it.
void report() {
    source::Poll poll;
    source::begin(true, 0, poll);
    ++fixture_now;
    const lease::Pad pad{};
    source::finish(poll, 0, true, 7, pad, 0, true, 7, pad);
}
bool request(lease::Handle& handle, lease::Reason& reason) {
    client_tick();
    return source::lease_request(owner, 0, handle, reason);
}

void all_owners_clear() {
    const auto& s = detail::state();
    check(!s.visible && !s.console_visible && !s.editor_visible && !s.chat_visible &&
        !s.hub_typing && !s.hub_pointer && !s.prompt_pointer && !s.item_search_visible &&
        !s.plugin_screen_visible && !s.plugin_dialog_visible && !s.prompt_input_active &&
        !ui::menu_open_flag() && !ui::question_asking() && !ui::message_asking(),
        "fresh process has every actual interactive owner clear");
    check(!detail::interactive_visible(s) && !ui::interface_open(),
        "actual overlay guard admits the all-clear positive control");
}

void positive_control() {
    all_owners_clear();
    client_tick(); report();
    lease::Handle handle;
    lease::Reason why{};
    if (!source::lease_request(owner, 0, handle, why) && why == lease::Reason::source_unavailable) {
        // The first request arms the source; the next original is then registered.
        report();
        (void)source::lease_request(owner, 0, handle, why);
    }
    check(handle.sequence && why == lease::Reason::none,
        "all-clear real source admits a passive lease");
    check(source::lease_release(owner, handle, why) && source::lease_acknowledge(owner, handle, why),
        "the positive control's lease releases and is acknowledged");
}

void fresh_refusal() {
    auto& s = detail::state();
    // The completed positive control precedes this transition. Do not refresh
    // render aggregates or client prompt capture after opening the question.
    s.hub_pointer.store(true);
    check(ui::interface_open(), "native page pointer initially owns the real overlay guard");
    ui::ask_question("FIXTURE", "QUESTION", "Unapplied changes", "YES", "NO", {});
    s.hub_pointer.store(false);
    check(ui::question_asking() && !s.prompt_pointer && !s.prompt_input_active,
        "question remains active before either aggregate prompt poll");
    check(detail::interactive_visible(s) && ui::interface_open(),
        "actual question owns interface immediately after native page closes");
    lease::Handle blocked;
    lease::Reason reason{};
    check(!request(blocked, reason) && !blocked.sequence && reason == lease::Reason::menu_open,
        "actual source rejects fresh admission specifically through real overlay menu guard");
    // That request armed the source, so the answer is a publication other readers see.
    check(source::publication_needed(), "a refused request leaves the source armed");
    const auto revision = source::publication_revision();
    ui::question_answer(false);
    check(source::publication_revision() > revision,
        "the actual answer advances real publication authority immediately");
    check(!ui::question_asking() && !ui::interface_open(),
        "answer clears only the dedicated owner when other owners are absent");
    // With no fresh original since the answer the source has nothing to admit, but the
    // menu fence itself is gone.
    lease::Handle later;
    check(!request(later, reason) && !later.sequence && reason != lease::Reason::menu_open,
        "after the answer the refusal is no longer the menu guard");
}

void other_prompt() {
    auto& s = detail::state();
    s.prompt_pointer.store(true);
    unsigned answers{};
    ui::ask_question("FIXTURE", "QUESTION", "Another prompt exists", "YES", "NO",
        [&](bool yes) { check(!yes, "actual callback receives its selected answer"); ++answers; });
    ui::question_answer(false);
    check(answers == 1 && !ui::question_asking() && s.prompt_pointer &&
        detail::interactive_visible(s) && ui::interface_open(),
        "answer preserves another actual prompt owner");
    lease::Handle blocked;
    lease::Reason reason{};
    check(!request(blocked, reason) && !blocked.sequence && reason == lease::Reason::menu_open,
        "the remaining prompt keeps the real admission fence");
    s.prompt_pointer.store(false);
    check(!ui::interface_open(), "only the test-owned remaining prompt is cleared afterward");
    check(!request(blocked, reason) && !blocked.sequence && reason != lease::Reason::menu_open,
        "clearing the last owner lifts the menu fence");
}

void reentrant() {
    unsigned first{}, second{};
    ui::ask_question("FIXTURE", "FIRST", "Reentrant answer", "YES", "NO",
        [&](bool yes) {
            check(yes && !source::publication_held(),
                "answer callback runs after the real publication gate is released");
            ++first;
            ui::ask_question("FIXTURE", "SECOND", "Created by callback", "YES", "NO",
                [&](bool answer) {
                    check(!answer && !source::publication_held(),
                        "nested question answer also runs without a publication token");
                    ++second;
                });
        });
    lease::Handle blocked;
    lease::Reason reason{};
    // Arm the source, so each answer below takes the publication gate.
    check(!request(blocked, reason) && reason == lease::Reason::menu_open && source::publication_needed(),
        "the first question fences admission and the refused request arms the source");
    ui::question_answer(true);
    check(first == 1 && second == 0 && ui::question_asking() && ui::interface_open(),
        "callback-created question retains its independent immediate ownership");
    check(!request(blocked, reason) && reason == lease::Reason::menu_open,
        "the callback-created question keeps the admission fence");
    ui::question_answer(false);
    ui::question_answer(false);
    check(first == 1 && second == 1 && !ui::question_asking() && !ui::interface_open(),
        "each callback is consumed once and an empty answer cannot replay one");
    check(source::publication_revision() != 0 && !source::publication_held(),
        "reentrant callback never poisons or leaks the real nonrecursive gate");
    // A leaked gate token would make the source refuse busy without taking the gate.
    check(!request(blocked, reason) && !blocked.sequence &&
        reason != lease::Reason::menu_open && reason != lease::Reason::busy,
        "after both answers the source takes its gate and the fence is gone");
}

void no_unexpected_work() {
    check(!question_unavailable_calls() && question_unavailable_tls_clean(),
        "unexpected hooks, native calls and unrelated UI paths remain untouched");
}
}

// The real sample reads the foreground window, which a test process does not own. The other
// facts are fixed here, so the overlay alone decides menu_closed, through interface_open() as
// in the game.
namespace dingosdk::native_input_source::environment {
Facts sample() noexcept {
    return {fixture_now, GetCurrentThreadId(), true, true, !dingosdk::overlay::interface_open(), true};
}
bool trusted_capture() noexcept { return false; }
std::uint64_t test_tick_now() noexcept { return fixture_now; }
std::uint32_t test_tick_thread() noexcept { return GetCurrentThreadId(); }
}

int main(int argc, char** argv) {
    if (argc != 2) { std::fputs("one question scenario required\n", stderr); return 2; }
    positive_control();
    const std::string_view scenario(argv[1]);
    if (scenario == "fresh_refusal") fresh_refusal();
    else if (scenario == "other_prompt") other_prompt();
    else if (scenario == "reentrant") reentrant();
    else { std::fputs("unknown question scenario\n", stderr); return 2; }
    no_unexpected_work();
    std::printf("question_ownership %s checks=%u native_actions=0\n", argv[1], checks);
}
