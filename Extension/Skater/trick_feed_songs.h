#pragma once
#include <cstddef>
#include <deque>
#include <string>
#include <string_view>

// The songs' titles the trick feed can identify among rejected name writes (trick_feed.cpp).
// The game's music writes a title to the same field number as a trick name in another model.
// The earlier per-field RecordGate lost real names; actual row-entry proof now admits them.
// Keep the incoming bounded title catalog alongside that proof to explain song-title rejections.
// A title match alone never overrides a row the score HUD actually held, because a real trick
// and a song can share a name. Pure, so it tests.
namespace dingosdk::tricks::feed {
class SongTitles {
public:
    static constexpr std::size_t most = 64;

    // A song begun or shown: its title, and its artist when known.
    void add(std::string_view artist, std::string_view title) {
        const auto t = trimmed(title);
        if (t.empty()) return;
        keep(std::string(t));
        if (const auto a = trimmed(artist); !a.empty()) keep(std::string(a) + " - " + std::string(t));
    }
    // Whether a name the trick list's field was given is one of the songs' titles.
    bool is_song(std::string_view text) const {
        const auto t = trimmed(text);
        if (t.empty()) return false;
        for (const auto& title : titles_)
            if (same(title, t)) return true;
        return false;
    }
    std::size_t size() const noexcept { return titles_.size(); }

private:
    static std::string_view trimmed(std::string_view text) noexcept {
        while (!text.empty() && (text.front() == ' ' || text.front() == '\t')) text.remove_prefix(1);
        while (!text.empty() && (text.back() == ' ' || text.back() == '\t')) text.remove_suffix(1);
        return text;
    }
    static char lower(char c) noexcept { return c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c; }
    static bool same(std::string_view a, std::string_view b) noexcept {
        if (a.size() != b.size()) return false;
        for (std::size_t i = 0; i < a.size(); ++i)
            if (lower(a[i]) != lower(b[i])) return false;
        return true;
    }
    // The newest last; a title heard again moves to the end, the oldest goes when there are too many.
    void keep(std::string title) {
        for (auto it = titles_.begin(); it != titles_.end(); ++it)
            if (same(*it, title)) {
                titles_.erase(it);
                break;
            }
        titles_.push_back(std::move(title));
        if (titles_.size() > most) titles_.pop_front();
    }
    std::deque<std::string> titles_;
};
} // namespace dingosdk::tricks::feed
