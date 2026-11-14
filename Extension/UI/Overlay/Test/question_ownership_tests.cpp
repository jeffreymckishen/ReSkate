#include "Extension/UI/Overlay/overlay_internal.h"
#include "Extension/UI/Overlay/overlay.h"
#include <initializer_list>
#include <utility>
#include <vector>

// Reuse the real capture broker fixture, with its single menu provider adapted
// to the actual production overlay predicate. No actor/native guards are real.
#define DINGOSDK_CAPTURE_NATIVE_REAL_OVERLAY_MENU
#define DINGOSDK_CAPTURE_NATIVE_NO_MAIN
#include "Engine/Game/Input/Test/input_lease_capture_native_tests.cpp"

extern "C" unsigned question_unavailable_calls() noexcept;
extern "C" bool question_unavailable_tls_clean() noexcept;

namespace {
namespace ui = dingosdk::overlay;
namespace detail = dingosdk::overlay::detail;
using fixture::check;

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
    capture_fixture::prime(1000);
    const auto handle = capture_fixture::lease_request();
    (void)capture_fixture::frame(1010);
    const auto sample = capture_fixture::sample(handle);
    check(sample.handle == handle, "all-clear fresh source yields a real issued broker snapshot");
    capture_fixture::source_cleanup(handle);
}

void fresh_refusal() {
    auto& s = detail::state();
    // The completed positive control precedes this transition. Do not refresh
    // render aggregates or client prompt capture after opening the question.
    s.hub_pointer.store(true);
    check(ui::interface_open(), "native page pointer initially owns the real overlay guard");
    const auto revision = capture_fixture::revision();
    ui::ask_question("FIXTURE", "QUESTION", "Unapplied changes", "YES", "NO", {});
    check(capture_fixture::revision() > revision,
        "actual question creation advances real publication authority immediately");
    s.hub_pointer.store(false);
    check(ui::question_asking() && !s.prompt_pointer && !s.prompt_input_active,
        "question remains active before either aggregate prompt poll");
    check(detail::interactive_visible(s) && ui::interface_open(),
        "actual question owns interface immediately after native page closes");
    lease::Handle blocked;
    lease::Reason reason{};
    check(!service::lease_request(21, 0, blocked, reason) && !blocked.sequence &&
        reason == lease::Reason::menu_open,
        "actual broker rejects fresh admission specifically through real overlay menu guard");
    ui::question_answer(false);
    check(!ui::question_asking() && !ui::interface_open(),
        "answer clears only the dedicated owner when other owners are absent");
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
        "answer preserves another actual prompt owner and the real admission fence");
    s.prompt_pointer.store(false);
    check(!ui::interface_open(), "only the test-owned remaining prompt is cleared afterward");
}

void reentrant() {
    unsigned first{}, second{};
    ui::ask_question("FIXTURE", "FIRST", "Reentrant answer", "YES", "NO",
        [&](bool yes) {
            check(yes && !service::publication_held(),
                "answer callback runs after the real publication gate is released");
            ++first;
            ui::ask_question("FIXTURE", "SECOND", "Created by callback", "YES", "NO",
                [&](bool answer) {
                    check(!answer && !service::publication_held(),
                        "nested question answer also runs without a publication token");
                    ++second;
                });
        });
    ui::question_answer(true);
    check(first == 1 && second == 0 && ui::question_asking() && ui::interface_open(),
        "callback-created question retains its independent immediate ownership");
    ui::question_answer(false);
    ui::question_answer(false);
    check(first == 1 && second == 1 && !ui::question_asking() && !ui::interface_open(),
        "each callback is consumed once and an empty answer cannot replay one");
    check(capture_fixture::revision() != 0 && !service::publication_held(),
        "reentrant callback never poisons or leaks the real nonrecursive gate");
}

std::vector<ui::PluginQuestion> plugin_questions(std::initializer_list<const char*> titles) {
    std::vector<ui::PluginQuestion> out;
    for (const auto* title : titles) {
        ui::PluginQuestion plugin;
        plugin.title = title;
        plugin.author = "Fixture";
        plugin.can.push_back({"Input", 1, {"Read the controller"}});
        out.push_back(std::move(plugin));
    }
    return out;
}
using PluginAnswer = std::pair<std::size_t, bool>;

void queue_blocks_admission() {
    lease::Handle blocked;
    lease::Reason reason{};
    check(ui::question_asking() && ui::interface_open() &&
        !service::lease_request(21, 0, blocked, reason) && !blocked.sequence && reason == lease::Reason::menu_open,
        "a plugin review immediately fences actual input admission without an aggregate UI poll");
}

void plugin_queue_admission() {
    capture_fixture::prime(2000);
    const auto handle = capture_fixture::lease_request();
    (void)capture_fixture::frame(2010);
    (void)capture_fixture::sample(handle);
    const auto before = capture_fixture::revision();
    std::vector<PluginAnswer> answers;
    ui::ask_plugins(plugin_questions({"FIRST", "SECOND"}), [&](std::size_t at, bool on) {
        check(!service::publication_held(), "a plugin answer callback runs after publication ownership is released");
        check(at == 1 || ui::question_asking(), "an intermediate answer never drops the question owner");
        answers.emplace_back(at, on);
    });
    check(capture_fixture::revision() > before, "new plugin review publishes interference before any render or client poll");
    lease::Receipt receipt;
    lease::Reason reason{};
    check(service::lease_state(21, handle, receipt, reason) && receipt.status == lease::Status::revoked,
        "plugin review creation revokes an already issued passive source lease");
    capture_fixture::no_lease_read(handle);
    queue_blocks_admission();
    check(ui::question_back() && ui::question_picked(), "a plugin review starts with Keep off as the default and back answer");
    const auto opened = capture_fixture::revision();
    ui::question_pick(false);
    ui::question_answer(false);
    check(answers == std::vector<PluginAnswer>{{0, true}} && ui::question_picked(),
        "Turn on answers only the current index and resets the next card to Keep off");
    queue_blocks_admission();
    ui::question_step_back();
    ui::question_answer(true);
    check(answers == std::vector<PluginAnswer>{{0, true}, {0, false}} && capture_fixture::revision() == opened,
        "going back reanswers the previous index without releasing and reacquiring input ownership");
    queue_blocks_admission();
    auto& s = detail::state();
    s.prompt_pointer.store(true);
    const auto before_last = capture_fixture::revision();
    ui::question_answer(ui::question_back());
    check(answers == std::vector<PluginAnswer>{{0, true}, {0, false}, {1, false}} &&
        !ui::question_asking() && s.prompt_pointer && ui::interface_open() && capture_fixture::revision() > before_last,
        "the last Keep off answer publishes the close while retaining a different prompt owner");
    s.prompt_pointer.store(false);
    check(!ui::interface_open(), "clearing the remaining test-owned prompt restores the actual all-clear predicate");
    capture_fixture::source_cleanup(handle);
}

void plugin_queue_reentrant() {
    unsigned replaced{}, ordinary{};
    ui::ask_plugins(plugin_questions({"REPLACED", "UNANSWERED"}), [&](std::size_t at, bool on) {
        check(at == 0 && on && !service::publication_held(),
            "an intermediate plugin callback receives only its submitted answer outside the publication gate");
        ++replaced;
        ui::ask_question("FIXTURE", "REPLACEMENT", "Created by plugin callback", "YES", "NO", [&](bool yes) {
            check(!yes && !service::publication_held(), "replacement ordinary callback runs outside the gate");
            ++ordinary;
        });
    });
    ui::question_answer(false);
    check(replaced == 1 && !ordinary && ui::question_asking() && !ui::question_back(),
        "an intermediate callback can replace the review without later cleanup erasing its new question");
    ui::question_answer(false);
    check(replaced == 1 && ordinary == 1 && !ui::question_asking(),
        "replacement drops the unanswered plugin without inventing an approval callback");

    unsigned final{};
    std::vector<PluginAnswer> nested;
    ui::ask_plugins(plugin_questions({"LAST"}), [&](std::size_t at, bool on) {
        check(at == 0 && on && !service::publication_held() && !ui::question_asking(),
            "a final plugin callback observes its old owner closed and the gate released");
        ++final;
        ui::ask_plugins(plugin_questions({"NESTED FIRST", "NESTED SECOND"}), [&](std::size_t index, bool enabled) {
            check(!service::publication_held(), "a callback-created review also answers without a publication token");
            nested.emplace_back(index, enabled);
        });
    });
    ui::question_answer(false);
    queue_blocks_admission();
    ui::question_answer(true);
    queue_blocks_admission();
    ui::question_answer(false);
    ui::question_answer(false);
    check(final == 1 && nested == std::vector<PluginAnswer>{{0, false}, {1, true}} &&
        !ui::question_asking() && !ui::interface_open(),
        "a final callback's new review survives and consumes each actual answer without replay");
}

void plugin_queue_replacement() {
    unsigned cancelled{}, ordinary{};
    ui::ask_plugins(plugin_questions({"UNANSWERED FIRST", "UNANSWERED SECOND"}), [&](std::size_t, bool) { ++cancelled; });
    const auto opened = capture_fixture::revision();
    ui::ask_plugins({}, {});
    check(ui::question_asking() && ui::question_back() && capture_fixture::revision() == opened,
        "an empty plugin list leaves the current review and its ownership unchanged");
    ui::ask_question("FIXTURE", "ORDINARY", "Replaces review", "YES", "NO", [&](bool yes) {
        check(yes && !service::publication_held(), "ordinary replacement answer is forwarded outside the gate");
        ++ordinary;
    });
    ui::question_answer(true);
    check(!cancelled && ordinary == 1 && !ui::question_asking(),
        "replacing a review with an ordinary question never submits its unanswered plugin choices");

    ui::ask_plugins(plugin_questions({"NO CALLBACK FIRST", "NO CALLBACK SECOND"}), {});
    ui::question_answer(true);
    queue_blocks_admission();
    check(ui::question_picked(), "an empty callback still advances to the next card with Keep off selected");
    ui::question_answer(false);
    ui::question_answer(false);
    check(!ui::question_asking() && !ui::interface_open() && !cancelled && ordinary == 1,
        "an empty callback does not fall through to another question or replay a cancelled answer");
}

void plugin_queue_gate() {
    const auto before = capture_fixture::revision();
    check(before != 0, "publication begins with a valid revision before the recursive attempt");
    unsigned answers{};
    {
        service::PublicationScope held;
        check(held.owns(), "fixture holds the actual nonrecursive publication token");
        ui::ask_plugins(plugin_questions({"NOT ADMITTED"}), [&](std::size_t, bool) { ++answers; });
        check(!ui::question_asking() && !ui::question_back() && !ui::interface_open() &&
            service::publication_revision(held) == 0,
            "recursive admission poisons publication without partially replacing question or review state");
    }
    ui::ask_plugins(plugin_questions({"ADMITTED"}), [&](std::size_t at, bool on) {
        check(at == 0 && on && !service::publication_held(), "later valid admission retains its exact callback outside the gate");
        ++answers;
    });
    {
        service::PublicationScope held;
        check(held.owns() && service::publication_revision(held) == 0,
            "a later owned token does not recover the poisoned publication revision");
        ui::question_answer(false);
        check(!answers && ui::question_asking() && service::publication_revision(held) == 0,
            "a recursive answer retains both the poisoned revision and the unconsumed review");
    }
    ui::question_answer(false);
    check(answers == 1 && !ui::question_asking() && !ui::interface_open() && !service::publication_held(),
        "the later valid answer closes the review without leaking its publication token");
    // The UI may still close, but a failed recursive scope must never rearm broker admission.
    {
        service::PublicationScope held;
        check(held.owns() && service::publication_revision(held) == 0,
            "closing the review leaves the process-wide publication failure in place");
    }
    lease::Handle blocked;
    lease::Reason reason{};
    check(!service::lease_request(21, 0, blocked, reason) && !blocked.sequence && reason != lease::Reason::none,
        "the poisoned publication gate still refuses fresh input leases after the UI closes");
}

void no_unexpected_work() {
    capture_fixture::no_actor_calls();
    check(!question_unavailable_calls() && question_unavailable_tls_clean(),
        "unexpected hooks, native calls and unrelated UI paths remain untouched");
}
}

int main(int argc, char** argv) {
    if (argc != 2) { std::cerr << "one question scenario required\n"; return 2; }
    positive_control();
    const std::string_view scenario(argv[1]);
    if (scenario == "fresh_refusal") fresh_refusal();
    else if (scenario == "other_prompt") other_prompt();
    else if (scenario == "reentrant") reentrant();
    else if (scenario == "plugin_queue_admission") plugin_queue_admission();
    else if (scenario == "plugin_queue_reentrant") plugin_queue_reentrant();
    else if (scenario == "plugin_queue_replacement") plugin_queue_replacement();
    else if (scenario == "plugin_queue_gate") plugin_queue_gate();
    else { std::cerr << "unknown question scenario\n"; return 2; }
    no_unexpected_work();
    std::cout << "question_ownership " << scenario << " checks=" << fixture::checks
              << " native_actions=0\n";
}
