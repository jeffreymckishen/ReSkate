#pragma once
#if defined(DINGOSDK_DEV_TOOLS)
#include <cstdint>

// Research aid, development builds only (DINGOSDK_DEV_TOOLS): probe P2 of the score line design, for
// one private launch. Does skate.'s score HUD widget (ScoringHUD_Widget) draw a ScoringHUDViewModel
// of our own, and does its widget logic leave the game's model, line and stack alone?
//
// It starts when the runner's flag "p2_go" comes (score_probe.cpp takes the flags), and only on
// foot, offline, in an active world (no native level transition), with no menu, replay editor or
// throwdown open, and with the game idle: no line of the game's on (HudWidgetActive, LineTimer above
// 0, rows in its trick list or second stack, or its score item in DpadScoringStack), so neither the
// before copy nor our model's copy of the root carries the game's rows. Then, timed from go (armed + 1 s):
// - at arming: a copy of the game's ScoringHUDViewModel root, for the before and after;
// - pass A at go+0: our own model of the game root's type (its size checked, the authored defaults
//   copied in, any copied list emptied), our test values written, and our own item "RSHS" pushed into
//   HudViewModel's DpadScoringStack at the score priority with Content shaped as the game's own item;
//   rows at +4 s; every byte change of ours logged for 15 s; both models and items each tick from
//   +14 to +18.5 s of the pass's time (the pad's jump at about +15 s) and whenever the game's line is
//   on; our item out at +19 s; our models destroyed at +21.5 s;
// - pass A2 at go+40 s: the same, mounted the way mount_hud (throwdown_menu.cpp) mounts stock
//   widgets, in an anchored slot at the bottom left of FullAspectRatioStack, with an empty cover
//   item of ours beside the d-pad so it hides;
// - from go+35 s and go+70 s: the game root compared with its copy, live fields left out, each with
//   a moment "after_a" / "after_a2" once the jump's line and the game's item are gone (at most 2 s
//   late), the d-pad back.
// A pass waits while the game is not idle or a refusal holds, up to 10 s after its time; its rows,
// moments, take-out and destroy are then timed from when it began. Moments ("SCORE_P2 moment <tag>
// t=") at +1, +8, +16 and +21 s of each pass, and the two after moments, queue the score probe's
// dumps under "p2_<tag>" and are the runner's cue for a screenshot.
//
// It never writes the game's ScoringHUDViewModel, its handle, or any item of the game's: it writes
// models it made, and the stacks' Items arrays (our items in, then out), plus FullAspectRatioStack's
// MaxActiveItemCount while our slot is in (restored after), as throwdown_menu.cpp does. Its writes
// are inside ui::OwnUiWrites, so the trick feed ignores them. Once flagged, any map load, native level
// transition or change of the UI model registry ends it for the launch, whether or not anything of
// ours is in, so nothing it found of one level is used in another. Every line starts "SCORE_P2 ".
namespace dingosdk::score_p2_probe {
// Client thread, every tick (tick_native_menu), after the score probe, under no lock (it takes it).
// `transition`: the native menu's lifetime is blocked (a native level transition is under way, from
// its cleanup until state 13 or 21 announces the next active world).
void tick(std::uintptr_t base, bool loading, bool transition) noexcept;
// The flag "p2_go" was taken (score_probe.cpp's flag poll), client thread.
void go() noexcept;
// Before a map load (prepare_native_menu_level_load, also run by a native transition's cleanup),
// client thread: ours out of every stack and destroyed while the HUD's models still exist, and P2
// ended.
void before_level_load(std::uintptr_t base) noexcept;
// Whether a ScoringHUDViewModel root is ours, so the game's readers (score_hud.cpp, hud_corner.cpp,
// the score probe) never take it for the game's. Any thread.
bool owns_model(std::uint64_t handle) noexcept;
} // namespace dingosdk::score_p2_probe
#endif
