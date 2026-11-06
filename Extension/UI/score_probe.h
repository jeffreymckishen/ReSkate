#pragma once
#if defined(DINGOSDK_DEV_TOOLS)
#include <cstdint>
#include <string_view>

// Research aid, development builds only (DINGOSDK_DEV_TOOLS): the score probe, for one private launch
// that maps skate.'s score HUD (which ScoringHUDViewModel field shows what, what HudViewModel's
// DpadScoringStack holds while a line runs and while none does, and how its values move through a
// board trick). Read only toward the game: it publishes, writes and creates no UI model value, pushes
// and removes no stack item, and adds no hook. It reads under the model lock the game's writers take,
// through menu_data's Context and memory::peek, as hud_corner.cpp and score_hud.cpp do.
//
// Every line it logs starts "SCORE_PROBE ", at most 8000 in all (said once when the cap is hit):
// - each change of the game root's text (kind 7), enum (8), bool (10), integer (11 to 17) and float
//   (19, 20) fields (one level into its structures too),
//   its arrays' counts, its labels' Text (by the member's hash and by the first 8 bytes), and of the
//   stack's items, with QPC milliseconds and the skater's physics state;
// - every member of ScoringHUDViewModel's type once at bind;
// - moments: m3 300 ms after SequenceState rises from 0, m4 as LineScore rises from 0.5 or less, m5
//   1 s after it is back at 0.5 or less, m6 6 s after m5, at most 6 of each; each queues UI dumps of
//   HudViewModel and ScoringHUDViewModel (and once the score widget's asset) tagged "<m>_<n>";
// - the same dumps for each "<tag>.flag" put in E:\RESKATE DEV\scripts\score-probe\flags, which it
//   deletes (looked at about once a second); "p2_go.flag" also starts probe P2 (score_p2_probe.h).
// It never takes a ScoringHUDViewModel of P2's for the game's.
namespace dingosdk::score_probe {
// Client thread, every tick (tick_native_menu), before the queued UI dumps run.
void tick(std::uintptr_t base, bool loading) noexcept;

// Any thread.
std::int64_t now_ms() noexcept; // QueryPerformanceCounter, in milliseconds
// "SCORE_PROBE " + line into ReSkate.log. Ordinary lines stop at 7400, so the last 600 stay for
// essential ones (moments, dumps, binds); the trick feed's taps have at most 3000 of the ordinary.
void say(std::string_view line) noexcept;
void say_essential(std::string_view line) noexcept;
void say_tap(std::string_view line) noexcept;
// The game's ScoringHUDViewModel root's LineScore field handle, for its model record (0: none bound).
std::uint64_t game_line_score_handle() noexcept;
// Probe P2 (score_p2_probe.h): queues the moment dumps (HudViewModel, ScoringHUDViewModel) under `tag`
// and says "dump <tag> queued", as a moment of the score probe's own does. Client thread.
void queue_moment_dumps(std::string_view tag) noexcept;
} // namespace dingosdk::score_probe
#endif
