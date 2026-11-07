#pragma once
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <tuple>
#include <utility>
#include <vector>

// A read-only graph policy. The adapter supplies reflected values and decides whether a node belongs
// to the current asset scope; this policy has no native model creation or publication interface.
namespace dingosdk::ui_asset_probe {
struct Node {
    std::uintptr_t type{}, value{};
    bool object{};
};
struct Child {
    Node node;
    std::string edge;
};
enum class NodeKind { leaf, structure, array, asset, record };
struct Candidate {
    std::uintptr_t asset{}, type{};
    std::uint16_t domain{};
    std::uint32_t schema{};
    unsigned kind{};
    std::size_t size{};
    unsigned label_mask{};
    std::string name, path;
    // Schema matches with incompatible shapes remain visible in the diagnostic result.
    bool accepted{};
};
struct Description {
    NodeKind kind{NodeKind::leaf};
    std::uint64_t children{};
    bool allowed{true};
    std::optional<Candidate> candidate;
};
struct Expected {
    std::uint32_t schema{};
    unsigned kind{};
    std::size_t size{};
    unsigned label_mask{};
};
struct Limits {
    std::size_t depth{12}, nodes{4096}, fields{128}, array_count{4096}, array_entries{64};
    // The native adapter applies parent_domains while finding current-domain roots. Output is a
    // separate formatting budget, applied through BoundedText after the borrowed read scope ends.
    std::size_t parent_domains{32}, candidates{32}, output{65536}, path{1024};
    double time_ms{20};
};
struct Counters {
    std::size_t nodes{}, unique_nodes{}, described{}, child_reads{}, cycles{}, foreign_nodes{}, unreadable_nodes{};
    std::size_t candidates_seen{}, schema_mismatches{}, shape_mismatches{}, label_mismatches{}, duplicate_candidates{};
};
struct LimitHits {
    bool nodes{}, depth{}, fields{}, array_count{}, array_entries{}, path{}, candidates{}, time{};
};
struct Result {
    std::vector<Candidate> candidates;
    Counters counters;
    LimitHits limits;
    bool truncated{}, unreadable{}, clock_invalid{};
    // Foreign branches are intentionally outside the requested scope, rather than missing coverage
    // inside it. Their count is reported independently.
    bool complete() const noexcept { return !truncated && !unreadable && !clock_invalid; }
};

class BoundedText {
    std::size_t limit_;
    std::string text_;
    bool truncated_{};
public:
    explicit BoundedText(std::size_t limit) : limit_(limit) {}
    bool append(std::string_view text) {
        const auto count = std::min(text.size(), remaining());
        text_.append(text.substr(0, count));
        if (count != text.size()) truncated_ = true;
        return count == text.size();
    }
    // A writer can keep complete records or reserve its closing syntax instead of splitting a line.
    bool append_exact(std::string_view text) {
        if (text.size() > remaining()) { truncated_ = true; return false; }
        text_.append(text);
        return true;
    }
    const std::string& str() const noexcept { return text_; }
    std::size_t remaining() const noexcept { return limit_ - text_.size(); }
    bool truncated() const noexcept { return truncated_; }
};

// Reader::describe(Node) and Reader::child(Node, index) are the only adapter operations used here.
// Clock returns milliseconds. Checks bracket each borrowed read; a slow read cannot be interrupted,
// but once it returns no later read or result adoption is allowed past the budget.
template<class Reader, class Clock>
Result walk(Reader& reader, const std::vector<Child>& roots, const Expected& expected, const Limits& limits, Clock&& clock) {
    Result result;
    bool stopped{};
    double start{}, previous{};
    const auto invalid_clock = [&] {
        result.clock_invalid = result.truncated = stopped = true;
    };
    if (!std::isfinite(limits.time_ms) || limits.time_ms < 0) { invalid_clock(); return result; }
    try { start = previous = clock(); } catch (...) { invalid_clock(); return result; }
    if (!std::isfinite(start)) { invalid_clock(); return result; }
    const auto in_time = [&] {
        double now{};
        try { now = clock(); } catch (...) { invalid_clock(); return false; }
        const double elapsed = now - start;
        if (!std::isfinite(now) || now < previous || !std::isfinite(elapsed)) { invalid_clock(); return false; }
        previous = now;
        if (elapsed >= limits.time_ms) {
            result.limits.time = result.truncated = stopped = true;
            return false;
        }
        return true;
    };
    const auto unreadable = [&] { ++result.counters.unreadable_nodes; result.unreadable = true; };
    const auto hit = [&](bool& flag) { flag = result.truncated = true; };
    using Key = std::tuple<std::uintptr_t, std::uintptr_t, bool>;
    std::set<Key> seen;
    std::set<std::pair<std::uintptr_t, std::uintptr_t>> candidates;
    struct Frame {
        Node node;
        std::string path;
        std::size_t depth{};
        std::uint64_t next{}, count{};
        bool entered{};
    };
    std::vector<Frame> stack;
    for (const auto& root : roots) {
        if (stopped || !in_time()) break;
        if (result.counters.nodes >= limits.nodes) { hit(result.limits.nodes); break; }
        if (root.edge.size() > limits.path) {
            ++result.counters.nodes;
            hit(result.limits.path);
            continue;
        }
        stack.push_back({root.node, root.edge});
        while (!stack.empty() && !stopped) {
            auto& frame = stack.back();
            if (!frame.entered) {
                if (!in_time()) break;
                if (result.counters.nodes >= limits.nodes) { hit(result.limits.nodes); stopped = true; break; }
                ++result.counters.nodes;
                if (!seen.emplace(frame.node.type, frame.node.value, frame.node.object).second) {
                    ++result.counters.cycles;
                    stack.pop_back();
                    continue;
                }
                ++result.counters.unique_nodes;
                Description description;
                try { description = reader.describe(frame.node); ++result.counters.described; }
                catch (...) { unreadable(); stack.pop_back(); continue; }
                if (!in_time()) break;
                if (!description.allowed) {
                    ++result.counters.foreign_nodes;
                    stack.pop_back();
                    continue;
                }
                if (description.candidate) {
                    ++result.counters.candidates_seen;
                    auto candidate = std::move(*description.candidate);
                    if (candidate.schema != expected.schema) ++result.counters.schema_mismatches;
                    else if (!candidates.emplace(candidate.asset, candidate.type).second) ++result.counters.duplicate_candidates;
                    else {
                        const bool shape = candidate.asset && candidate.type && candidate.kind == expected.kind && candidate.size == expected.size;
                        const bool labels = (candidate.label_mask & expected.label_mask) == expected.label_mask;
                        if (!shape) ++result.counters.shape_mismatches;
                        if (!labels) ++result.counters.label_mismatches;
                        candidate.accepted = shape && labels;
                        candidate.path = frame.path;
                        if (candidate.name.size() > limits.path) {
                            candidate.name.resize(limits.path);
                            candidate.accepted = false;
                            hit(result.limits.path);
                        }
                        if (result.candidates.size() >= limits.candidates) {
                            hit(result.limits.candidates);
                            stopped = true;
                            break;
                        }
                        result.candidates.push_back(std::move(candidate));
                    }
                }
                frame.entered = true;
                frame.count = description.children;
                if (description.kind == NodeKind::leaf) {
                    if (frame.count) unreadable();
                    frame.count = 0;
                } else if (description.kind == NodeKind::array) {
                    if (frame.count > limits.array_count) { hit(result.limits.array_count); frame.count = 0; }
                    else if (frame.count > limits.array_entries) { hit(result.limits.array_entries); frame.count = limits.array_entries; }
                } else if (frame.count > limits.fields) { hit(result.limits.fields); frame.count = 0; }
                if (frame.count && frame.depth >= limits.depth) { hit(result.limits.depth); frame.count = 0; }
            }
            if (frame.next >= frame.count) { stack.pop_back(); continue; }
            if (result.counters.nodes >= limits.nodes) { hit(result.limits.nodes); stopped = true; break; }
            if (!in_time()) break;
            Child child;
            const auto index = frame.next++;
            ++result.counters.child_reads;
            try { child = reader.child(frame.node, index); }
            catch (...) { unreadable(); continue; }
            if (!in_time()) break;
            const auto separator = frame.path.empty() || child.edge.empty() ? std::size_t{0} : std::size_t{1};
            const auto available = limits.path - frame.path.size();
            if (separator > available || child.edge.size() > available - separator) { hit(result.limits.path); continue; }
            std::string path = frame.path;
            if (separator) path += '/';
            path += child.edge;
            const auto depth = frame.depth + 1;
            stack.push_back({child.node, std::move(path), depth});
        }
        stack.clear();
    }
    return result;
}
} // namespace dingosdk::ui_asset_probe
