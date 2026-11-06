#pragma once
#if defined(DINGOSDK_DEV_TOOLS)
#include <cstdint>

// Research aid, development builds only (DINGOSDK_DEV_TOOLS): probe P2 of the score line design, for
// one private launch. Does skate.'s score HUD widget (ScoringHUD_Widget) draw a ScoringHUDViewModel
// of our own, and does its widget logic leave the game's model, line and stack alone?
//
// It starts when the runner's flag "p2_go" comes (score_probe.cpp takes the flags), and only on
// foot, offline, with no menu, replay editor or throwdown open. Then, timed from go (the flag + 1 s):
// - go-1 s: a copy of the game's ScoringHUDViewModel root, for the before and after;
// - pass A at go+0: our own model of the game root's type (its size checked, the authored defaults
//   copied in), our test values written, and our own item "RSHS" pushed into HudViewModel's
//   DpadScoringStack at the score priority with Content shaped as the game's own item; rows at +4 s;
//   every byte change of ours logged for 15 s; both models and items each tick from +14 to +18.5 s
//   (the pad's jump at about +15 s); our item out at +19 s; our models destroyed at +21.5 s;
// - pass A2 at go+40 s: the same, mounted the way mount_hud (throwdown_menu.cpp) mounts stock
//   widgets, in an anchored slot at the bottom left of FullAspectRatioStack, with an empty cover
//   item of ours beside the d-pad so it hides;
// - go+35 s and go+70 s: the game root compared with its go-1 s copy, live fields left out.
// Moments ("SCORE_P2 moment <pass>_<s>") at +1, +8, +16 and +21 s of each pass queue the score
// probe's dumps under "p2_<pass>_<s>" and are the runner's cue for a screenshot.
//
// It never writes the game's ScoringHUDViewModel, its handle, or any item of the game's: it writes
// models it made, and the stacks' Items arrays (our items in, then out), plus FullAspectRatioStack's
// MaxActiveItemCount while our slot is in (restored after), as throwdown_menu.cpp does. Its writes
// are inside ui::OwnUiWrites, so the trick feed ignores them. Every line starts "SCORE_P2 ".
namespace dingosdk::score_p2_probe {
// Client thread, every tick (tick_native_menu), after the score probe, under no lock (it takes it).
void tick(std::uintptr_t base, bool loading) noexcept;
// The flag "p2_go" was taken (score_probe.cpp's flag poll), client thread.
void go() noexcept;
// Before a map load (prepare_native_menu_level_load), client thread: ours out of every stack and
// destroyed while the HUD's models still exist.
void before_level_load(std::uintptr_t base) noexcept;
// Whether a ScoringHUDViewModel root is ours, so the game's readers (score_hud.cpp, hud_corner.cpp,
// the score probe) never take it for the game's. Any thread.
bool owns_model(std::uint64_t handle) noexcept;
} // namespace dingosdk::score_p2_probe
#endif
