// The actual native transition wrapper over a refused/contended observer and a
// counted original. No hook, game, worker or native asset provider is started.
#include "Extension/World/level_loading.cpp"
#include <atomic>
#include <cstdlib>
#include <iostream>

namespace fixture {
dingosdk::owned_body_session::Ledger ledger;
dingosdk::owned_body_session::Snapshot before;
unsigned notifications{}, callbacks{}, originals{};
bool expect_loss{};
void check(bool value, const char* reason) {
    if (!value) { std::cerr << reason << '\n'; std::exit(1); }
}
[[noreturn]] void unexpected() noexcept { std::abort(); }
void assert_fence() {
    check((ledger.current.native_revision > before.native_revision) == expect_loss,
        "the native world fence must change before cleanup and the original, only for asset-loss states");
}
void before_transition(std::uintptr_t, unsigned) noexcept {
    ++callbacks;
    assert_fence();
}
void original(std::uintptr_t, std::uint32_t, std::uint32_t) {
    ++originals;
    assert_fence();
    check(GetLastError() == 73, "the native original must receive the incoming last error");
    SetLastError(91);
}
}

namespace dingosdk::multiplayer {
void note_local_physics_world_loss() noexcept {
    ++fixture::notifications;
    fixture::ledger.invalidate_world();
    SetLastError(41); // The wrapper must preserve its native ABI error contract.
}
}
int main() {
    using namespace dingosdk;
    using namespace fixture;
    auto& observed = observer();
    check(!level_transition_observer_ready(), "a missing exact transition hook cannot qualify multiplayer physics");
    observed.active.store(true);
    check(level_transition_observer_ready(), "trusted readiness reads the actual installed-hook publication");
    observed.original = &fixture::original;
    observed.before_transition = &fixture::before_transition;
    for (const bool contended : {false, true}) {
        for (const unsigned next : {3u, 14u, 22u, 24u, 25u, 13u, 21u, 4u}) {
            ledger = {};
            const owned_body_session::Snapshot facts{true, true, true, 1, 7, 8, 9, 0x10000};
            ledger.publish(facts);
            before = ledger.current;
            notifications = callbacks = originals = 0;
            expect_loss = next == 3 || next == 14 || next == 22 || next == 24 || next == 25;
            std::atomic<bool> locked{}, release{};
            std::thread holder;
            if (contended) {
                holder = std::thread([&] {
                    std::lock_guard lock(observed.mutex);
                    locked.store(true, std::memory_order_release);
                    while (!release.load(std::memory_order_acquire)) std::this_thread::yield();
                });
                while (!locked.load(std::memory_order_acquire)) std::this_thread::yield();
            }
            const auto dropped = observed.dropped.load();
            SetLastError(73);
            transition(0, next, 13); // Refused client; native/asset reads cannot run.
            const auto outgoing = GetLastError();
            if (contended) {
                release.store(true, std::memory_order_release);
                holder.join();
                check(observed.dropped.load() == dropped + 1, "the observer really was contended");
            }
            check(notifications == static_cast<unsigned>(expect_loss) && callbacks == 1 && originals == 1,
                "the fence and original run exactly once even when logging cannot observe the transition");
            check(outgoing == 91, "the wrapper must return the native outgoing last error");
            ledger.publish(facts); // A complete same-address ready return between ticks.
            check(owned_body_session::same(before, ledger.current, true) == !expect_loss,
                "publishing identical ready addresses must never restore old cleanup authority after native loss");
        }
    }
    observed.active.store(false);
    check(!level_transition_observer_ready(), "an unavailable hook remains fail closed");
    std::cout << "local native transition fence checks passed\n";
}
