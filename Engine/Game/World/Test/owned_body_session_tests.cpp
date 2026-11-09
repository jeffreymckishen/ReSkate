#include "Engine/Game/World/owned_body_session.h"
#include <cstdlib>
#include <iostream>
#include <limits>
#include <string_view>

namespace session = dingosdk::owned_body_session;
namespace {
unsigned checks{};
void check(bool value, std::string_view why) {
    ++checks;
    if (!value) { std::cerr << "owned body session: " << why << '\n'; std::exit(1); }
}
session::Snapshot playing() { return {true, true, true, 1, 71, 3, 97, 0x10000}; }
void qualification_requires_a_complete_trusted_context() {
    session::Ledger ledger;
    check(session::qualified(ledger.current, false), "bootstrap admits only the independently checked offline service");
    check(!session::qualified({}, true), "unknown cannot be multiplayer clearance");
    const auto live = playing();
    check(session::qualified(live, true) && !session::qualified(live, false), "multiplayer needs the slot's explicit policy");
    for (unsigned missing = 0; missing != 8; ++missing) {
        auto value = live;
        switch (missing) {
        case 0: value.known = false; break;
        case 1: value.ready = false; break;
        case 2: value.revision = 0; break;
        case 3: value.epoch = 0; break;
        case 4: value.world = 0; break;
        case 5: value.map = 0; break;
        case 6: value.context = 0; break;
        case 7: value.native_revision = 0; break;
        }
        check(!session::qualified(value, true), "every active qualification field is independently required");
    }
    auto offline = ledger.current;
    offline.epoch = live.epoch;
    check(!session::qualified(offline, true), "an epoch retained by Session.stop is not an offline qualification");
    offline = ledger.current; offline.context = live.context;
    check(!session::qualified(offline, true), "offline has a canonical identity; native context belongs to the body proof");
}
void repeated_publication_does_not_end_a_live_body() {
    session::Ledger ledger;
    ledger.publish(playing());
    const auto bound = ledger.current;
    for (unsigned tick = 0; tick != 100; ++tick) ledger.publish(playing());
    check(session::same(bound, ledger.current, true), "fresh ticks with identical identities preserve an admitted body");
    for (unsigned changed = 0; changed != 7; ++changed) {
        auto other = bound;
        switch (changed) {
        case 0: ++other.revision; break;
        case 1: ++other.epoch; break;
        case 2: ++other.world; break;
        case 3: ++other.map; break;
        case 4: ++other.context; break;
        case 5: other.ready = false; break;
        case 6: ++other.native_revision; break;
        }
        check(!session::same(bound, other, true), "a changed session/native-context qualification cannot adopt a live body");
    }
}
void aborted_transitions_cannot_revive_an_old_incarnation() {
    session::Ledger ledger;
    const auto offline = ledger.current;
    // A browser join can start and fail between two client publications.
    ledger.invalidate();
    check(!session::qualified(ledger.current, true), "join invalidation revokes before any new session exists");
    ledger.publish(offline);
    check(session::qualified(ledger.current, false) && !session::same(offline, ledger.current, false),
        "offline-join-offline cannot reuse the old offline stamp");
    ledger.publish(playing());
    const auto bound = ledger.current;
    // Acceptance itself fences a reload; cancellation cannot prove native
    // unloading never began, even with every observation restored unchanged.
    ledger.invalidate_world(); ledger.invalidate(); ledger.publish(bound);
    check(ledger.current.epoch == bound.epoch && ledger.current.world == bound.world && ledger.current.map == bound.map &&
        ledger.current.context == bound.context && ledger.current.native_revision > bound.native_revision &&
        !session::same(bound, ledger.current, true),
        "begin/cancel retains native-loss uncertainty when every observed identity returns unchanged");
    const auto resumed = ledger.current;
    // Two accepted host-readiness packets can be processed in one network pump.
    ledger.invalidate(); ledger.invalidate(); ledger.publish(resumed);
    check(!session::same(resumed, ledger.current, true), "ready-false-ready packet ABA cannot hide at end of tick");
    const auto before_stop = ledger.current;
    ledger.invalidate(); ledger.publish(offline); ledger.invalidate(); ledger.publish(before_stop);
    check(!session::same(before_stop, ledger.current, true), "stop/start cannot revive a copied old active stamp");
}
void native_loss_is_distinct_and_cannot_be_published_away() {
    session::Ledger ledger;
    ledger.publish(playing());
    const auto before = ledger.current;
    ledger.invalidate(); ledger.publish(before);
    const auto stopped = ledger.current;
    check(stopped.native_revision == before.native_revision && !session::same(before, stopped, true),
        "a Session-only stop without native reload revokes motion while leaving native cleanup separately provable");
    ledger.invalidate_world();
    check(!ledger.current.ready && ledger.current.native_revision > before.native_revision,
        "native-world loss invalidates current motion and advances its independent cleanup fence");
    ledger.publish(before);
    check(session::qualified(ledger.current, true) && ledger.current.context == before.context &&
        ledger.current.epoch == before.epoch && ledger.current.world == before.world &&
        ledger.current.native_revision > before.native_revision && !session::same(before, ledger.current, true),
        "same-address and same-session return cannot erase an intervening native-world loss");
    const auto native = ledger.current.native_revision;
    auto facts = playing(); facts.native_revision = std::numeric_limits<std::uint64_t>::max();
    ledger.publish(facts);
    check(ledger.current.native_revision == native, "ordinary publication cannot manufacture or reset the native lifecycle counter");
    ledger.current.native_revision = std::numeric_limits<std::uint64_t>::max() - 1;
    ledger.invalidate_world();
    check(ledger.current.native_revision == std::numeric_limits<std::uint64_t>::max() && !ledger.exhausted,
        "the last native revision is issued without wrapping");
    ledger.publish(playing());
    check(session::qualified(ledger.current, true), "the final native incarnation remains explicit and nonzero");
    ledger.invalidate_world();
    check(ledger.exhausted && !ledger.current.known, "another native loss exhausts permanently instead of wrapping");
    ledger.publish(playing()); ledger.invalidate();
    check(ledger.exhausted && ledger.current == session::Snapshot{}, "Session-only recovery cannot revive an exhausted native fence");
}
void revision_exhaustion_is_permanent() {
    session::Ledger ledger;
    ledger.current = playing();
    ledger.current.revision = std::numeric_limits<std::uint64_t>::max() - 1;
    ledger.invalidate();
    check(ledger.current.revision == std::numeric_limits<std::uint64_t>::max() && !ledger.current.ready,
        "the last revision can revoke but never wraps");
    ledger.publish(playing());
    check(ledger.exhausted && !ledger.current.known && !session::qualified(ledger.current, true),
        "no revision remains to re-admit after the final invalidation");
    ledger.invalidate(); ledger.publish({true, false, true, 1, 0, 0, 0, 0});
    check(ledger.exhausted && ledger.current == session::Snapshot{}, "neither offline publication nor a later invalidation resets exhaustion");
}
}
int main() {
    qualification_requires_a_complete_trusted_context();
    repeated_publication_does_not_end_a_live_body();
    aborted_transitions_cannot_revive_an_old_incarnation();
    native_loss_is_distinct_and_cannot_be_published_away();
    revision_exhaustion_is_permanent();
    std::cout << "owned body session: " << checks << " checks passed\n";
}
