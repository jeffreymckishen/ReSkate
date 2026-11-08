#pragma once
#include <array>
#include <cstddef>
#include <stdexcept>
#include <type_traits>

namespace dingosdk::score_line {
// A failed native write can already have changed a live row. Keep every source
// root until publication commits or its references are proved detached.
template<class Root, std::size_t Capacity> class RowPublication {
    static_assert(std::is_nothrow_copy_assignable_v<Root> && std::is_nothrow_default_constructible_v<Root>);
    std::array<Root, Capacity> roots_{};
    std::size_t size_{};
    bool blocked_{};

    template<class Keep, class Destroy> void release_unneeded(Keep&& keep, Destroy&& destroy) {
        for (auto at = size_; at;) {
            --at;
            if (keep(roots_[at])) continue;
            destroy(roots_[at]);
            // Pop only after checked destruction. Preserve creation order so
            // an item's source root is released before the model it presents.
            for (auto next = at + 1; next < size_; ++next) roots_[next - 1] = roots_[next];
            roots_[--size_] = {};
        }
    }
public:
    std::size_t size() const noexcept { return size_; }
    bool empty() const noexcept { return !size_; }
    bool blocked() const noexcept { return blocked_; }
    void require_room(std::size_t count) const {
        if (blocked_) throw std::runtime_error("Native row cleanup is still pending.");
        if (count > Capacity - size_) throw std::runtime_error("Native row source limit was reached.");
    }
    void track(Root root) {
        require_room(1);
        roots_[size_++] = root;
    }
    template<class Visit> void each(Visit&& visit) const {
        for (std::size_t index = 0; index < size_; ++index) visit(roots_[index]);
    }
    template<class Write, class Verify, class Commit, class Keep, class Destroy>
    void publish(std::size_t actual, std::size_t cached, std::size_t wanted,
        Write&& write, Verify&& verify, Commit&& commit, Keep&& keep, Destroy&& destroy) {
        static_assert(std::is_nothrow_invocable_v<Commit&>);
        require_room(0);
        blocked_ = true;
        if (actual != cached) throw std::runtime_error("Native row count no longer matches its cache.");
        write(actual == wanted);
        if (!verify()) throw std::runtime_error("Native row bindings did not match publication.");
        commit();
        release_unneeded(keep, destroy);
        blocked_ = false;
    }
    template<class Detach, class Destroy> void clear(Detach&& detach, Destroy&& destroy) {
        blocked_ = true;
        if (!detach()) throw std::runtime_error("Native row references remain attached.");
        release_unneeded([](const Root&) { return false; }, destroy);
        blocked_ = false;
    }
    // Only manager retirement permits forgetting roots without native cleanup.
    void manager_replaced() noexcept { size_ = 0; blocked_ = false; }
};
} // namespace dingosdk::score_line
