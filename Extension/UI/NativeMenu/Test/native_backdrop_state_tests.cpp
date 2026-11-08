#include "Extension/UI/NativeMenu/native_backdrop_state.h"
#include <initializer_list>
#include <iostream>
#include <stdexcept>

using namespace dingosdk::multiplayer::backdrop_state;
namespace {
void check(bool value, const char* why) { if (!value) throw std::runtime_error(why); }
constexpr Model first{1, 0x10001, 3}, next_root{1, 0x20001, 3}, next_registry{4, 0x10001, 3}, next_type{1, 0x10001, 5};
using Pair = Fields<2>;

void the_same_model_is_restored() {
    Pair fields;
    Pair::Values current{1, 0};
    unsigned writes{};
    const auto write = [&](std::size_t i, std::int64_t value) { current[i] = value; ++writes; };
    fields.apply(first, current, {3, 1}, write);
    check(fields.active() && current == Pair::Values{3, 1}, "The room choice was not applied");
    check(fields.restore(first, current, write) == Restore::restored && current == Pair::Values{1, 0} && !fields.active(),
          "The exact model did not get its earlier room choice back");
    check(writes == 4 && fields.restore(first, current, write) == Restore::none && writes == 4,
          "Completed cleanup was applied again");
}
void a_replacement_model_never_inherits_cleanup() {
    for (const auto model : {next_root, next_registry, next_type}) {
        Pair fields;
        Pair::Values current{1, 0};
        const auto write = [&](std::size_t i, std::int64_t value) { current[i] = value; };
        fields.apply(first, current, {3, 1}, write);
        current = {4, 1};
        unsigned writes{};
        check(fields.restore(model, current, [&](std::size_t, std::int64_t) { ++writes; }) == Restore::none &&
                  writes == 0 && current == Pair::Values{4, 1} && !fields.active(),
              "An old restoration value reached another model, registry or handle generation");
        current = {2, 0};
        fields.apply(model, current, {3, 1}, write);
        fields.restore(model, current, write);
        check(current == Pair::Values{2, 0}, "The replacement model did not capture its own earlier values");
    }
}
void a_game_change_to_either_field_wins() {
    for (const Pair::Values changed : {Pair::Values{4, 1}, Pair::Values{3, 0}}) {
        Pair fields;
        Pair::Values current{1, 0};
        fields.apply(first, current, {3, 1}, [&](std::size_t i, std::int64_t value) { current[i] = value; });
        unsigned writes{};
        check(fields.restore(first, changed, [&](std::size_t, std::int64_t) { ++writes; }) == Restore::changed &&
                  writes == 0 && !fields.active(),
              "Cleanup overwrote the game's change to one field of the room choice");
    }
}
void a_partial_apply_keeps_only_completed_writes() {
    Pair fields;
    Pair::Values current{1, 0};
    bool failed{};
    try {
        fields.apply(first, current, {3, 1}, [&](std::size_t i, std::int64_t value) {
            if (i == 1) throw std::runtime_error("constructed second-field failure");
            current[i] = value;
        });
    } catch (const std::runtime_error&) { failed = true; }
    check(failed && fields.active() && current == Pair::Values{3, 0}, "A partial apply lost its completed field");
    unsigned writes{};
    fields.restore(first, current, [&](std::size_t i, std::int64_t value) { current[i] = value; ++writes; });
    check(current == Pair::Values{1, 0} && writes == 1 && !fields.active(), "A partial apply did not clean up exactly its field");
}
void a_partial_restore_retries_only_what_is_left() {
    Pair fields;
    Pair::Values current{1, 0};
    const auto write = [&](std::size_t i, std::int64_t value) { current[i] = value; };
    fields.apply(first, current, {3, 1}, write);
    bool failed{};
    try {
        fields.restore(first, current, [&](std::size_t i, std::int64_t value) {
            if (i == 1) throw std::runtime_error("constructed second-field restore failure");
            current[i] = value;
        });
    } catch (const std::runtime_error&) { failed = true; }
    check(failed && fields.active() && current == Pair::Values{1, 1}, "A failed restore lost its remaining field");
    unsigned writes{};
    fields.restore(first, current, [&](std::size_t i, std::int64_t value) { current[i] = value; ++writes; });
    check(current == Pair::Values{1, 0} && writes == 1 && !fields.active(), "The retry wrote an already restored field");
}
void preview_and_level_retirement_are_model_bound() {
    Fields<1> preview;
    Fields<1>::Values section{0};
    const auto write = [&](std::size_t, std::int64_t value) { section[0] = value; };
    preview.apply(first, section, {2}, write);
    check(preview.restore(next_root, section, write) == Restore::none && section[0] == 2,
          "The old preview selection reached a replacement root");
    section[0] = 1;
    preview.apply(next_root, section, {2}, write);
    preview.forget();
    check(preview.restore(next_root, section, write) == Restore::none && section[0] == 2,
          "Level retirement kept restoration data for a recycled model identity");
    unsigned writes{};
    preview.apply({}, section, {2}, [&](std::size_t, std::int64_t) { ++writes; });
    check(!preview.active() && writes == 0, "An invalid model acquired restoration state");
}
} // namespace
int main() {
    try {
        the_same_model_is_restored();
        a_replacement_model_never_inherits_cleanup();
        a_game_change_to_either_field_wins();
        a_partial_apply_keeps_only_completed_writes();
        a_partial_restore_retries_only_what_is_left();
        preview_and_level_retirement_are_model_bound();
        std::cout << "Native menu backdrop state: all checks passed\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
