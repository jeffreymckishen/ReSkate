#pragma once
#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>

// The menu room's temporary scalar writes belong to one exact model, not the next root found
// after a level change. This policy is apart from native model access so its cleanup can be tested.
namespace dingosdk::multiplayer::backdrop_state {
struct Model {
    std::uintptr_t manager{};
    std::uint64_t handle{};
    std::uintptr_t type{};
    bool valid() const noexcept { return manager && handle && type; }
    bool operator==(const Model&) const = default;
};
enum class Restore { none, restored, changed };

template <std::size_t Count> class Fields {
    static_assert(Count > 0);
public:
    using Values = std::array<std::int64_t, Count>;
    bool active() const noexcept {
        return std::any_of(owned_.begin(), owned_.end(), [](bool owned) { return owned; });
    }
    // A registry, handle generation or type change retires every old restoration value.
    void bind(Model model) noexcept {
        if (model_ != model) {
            forget();
            model_ = model;
        }
    }
    void forget() noexcept {
        model_ = {};
        before_ = {};
        written_ = {};
        owned_.fill(false);
    }
    template <class Write> void apply(Model model, const Values& now, const Values& wanted, Write&& write) {
        bind(model);
        if (!model_.valid()) return;
        if (!active()) before_ = now;
        for (std::size_t i = 0; i < Count; ++i) {
            write(i, wanted[i]);
            // Record each completed write separately: a later field can fail without losing cleanup.
            written_[i] = wanted[i];
            owned_[i] = true;
        }
    }
    template <class Write> Restore restore(Model model, const Values& now, Write&& write) {
        bind(model);
        if (!model_.valid() || !active()) return Restore::none;
        for (std::size_t i = 0; i < Count; ++i) {
            // A pair is one room choice. If the game changed either field, leave both as it chose.
            const auto expected = owned_[i] ? written_[i] : before_[i];
            if (now[i] != expected) {
                owned_.fill(false);
                return Restore::changed;
            }
        }
        for (std::size_t i = 0; i < Count; ++i) {
            if (!owned_[i]) continue;
            if (before_[i] != written_[i]) write(i, before_[i]);
            // A failed restore keeps the remaining field pending for a later pass on this model.
            owned_[i] = false;
        }
        return Restore::restored;
    }
private:
    Model model_;
    Values before_{}, written_{};
    std::array<bool, Count> owned_{};
};
} // namespace dingosdk::multiplayer::backdrop_state
