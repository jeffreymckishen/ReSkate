#pragma once
#include <cstdint>
#include <string_view>

namespace dingosdk::game::build::v20260929::hud_corner {
// Supported SHA-256 fbce74d5e28ef525dbba2cb4adbebc13405bdbd88f31bc940bca45e4ae88b8f9.
// skate.'s HUD in the bottom left corner is HudViewModel's DpadScoringStack (UI/Features/HUD/
// HudViewModel; PersistentHUDCore's DpadScoring_Stack shows it), a stack view model
// (UI/Foundations/Components/Stack/StackViewModel) of stack item view models. In free roam it holds
// the d-pad menu (HUDDpad_Widget) at priority 1; a scoring line pushes the score HUD
// (ScoringHUD_Widget) at priority 3. HudViewModel has two roots; the d-pad lives in one of them.
//
// What shows, read from the widgets' own logic and measured in play on 2026-10-07:
// - the d-pad hides itself while it is not alone: HUDDpad_Widget's Root_Container shows only while
//   the stack's items it counts number exactly 1 (CompareInt A=B, B 1). An item at priority 2
//   counts; one at priority 4 does not (it stays in the stack, active, and changes nothing).
// - the score HUD never hides for the stack: it shows by ScoringHUDViewModel alone (below).
inline constexpr std::uint32_t hud_view_schema = 0xe4c44873;    // HudViewModel
inline constexpr std::uint32_t dpad_scoring_stack = 0xeae7b84f; // its DpadScoringStack
inline constexpr std::string_view dpad_widget = "UI/Features/HUD/Dpad/Widgets/HUDDpad_Widget";
inline constexpr std::int32_t dpad_priority = 1, score_priority = 3;
// StackViewModel
inline constexpr std::uint32_t stack_items = 0x61742cb4;        // Items
inline constexpr std::uint32_t default_transition = 0x54c9abee; // DefaultTransitionStyle, which a push gives each item
// StackItemViewModel
inline constexpr std::uint32_t item_key = 0x1e95752c;        // uint32 Key: the stack tells its items apart by it
inline constexpr std::uint32_t item_priority = 0x644a8875;   // int32 Priority
inline constexpr std::uint32_t item_transition = 0xd78d240b; // Transition
inline constexpr std::uint32_t item_content = 0x716496c8;    // Content: a presenter (its blueprint and data)
inline constexpr std::uint32_t content_blueprint = 0x8d1441c7;

// The score HUD (ui/features/hud/scoring/ScoringHUD_Widget) shows the game's UI model
// ScoringHUDViewModel, one root of the UI model registry, which its own widget logic writes on its
// own thread (expression functions on score events: no native code names the fields).
// HudWidgetActive shows the HUD (its multiplier ring and trick list); the line label shows only
// while ExtraInfoStyle is LineScore (0; 1 ScoreInfo shows the extra info instead, 2 None neither).
// The sequence banner (a trick's name, and the scoring tier as a line ends) shows by SequenceState
// alone, 0 while it is down.
inline constexpr std::uint32_t score_view_schema = 0x9b74fc7c; // ScoringHUDViewModel
inline constexpr std::uint32_t hud_widget_active = 0x3aa2f739; // bool HudWidgetActive
inline constexpr std::uint32_t extra_info_style = 0x0426783f;  // int32 ScoringWidgetExtraInfoStyle
inline constexpr std::int32_t extra_info_none = 2;
inline constexpr std::uint32_t sequence_state = 0x7f3e74e7; // int32 SequenceState
inline constexpr std::int32_t sequence_down = 0;
}

// ---- The score HUD's fields, mapped on foot in the score map trial (2026-11-06, P1: the score
// probe's ReSkate.log, ui-dump-*-0x9b74fc7c/-0xe4c44873 and the moment screenshots in
// E:\RESKATE DEV\claude-chop\runs\LuaBmxChop_20261105_scoremap1). Measured: each field's offset,
// kind and what moved with what on screen (Jump, Roll, Slam, Slide and Back Pose actions). Not
// measured: the board and the bike, and what a field the game never wrote (SequenceHeader,
// ExtraInfoStyle) does when written. Code finds every offset by hash from the type at run time.
namespace dingosdk::game::build::v20260929::hud_corner {
inline constexpr std::uint16_t score_view_size = 896; // the type's size, checked before a model is made
// The score HUD's widget, the Content blueprint of the game's own DpadScoringStack item (P1's
// "stack 1 item 1" lines, and ui-dump-m3_1-asset: domain 7, type 0x5a080e4d).
inline constexpr std::string_view score_widget = "UI/Features/HUD/Scoring/ScoringHUD_Widget";
// The game's item for it, as P1 read it one tick after HudWidgetActive rose: priority 3 (score_priority),
// a fresh key from the game's shared counter (0x8000....), Transition the same Ref {null, the stack's
// Stack_TransitionStyle model} as the d-pad's item, item_unknown_float 0, item_active 1, Content
// {score_widget, Ref {null, the ScoringHUDViewModel root's handle}}. The game took it out 2.3 s after
// the line ended.
inline constexpr std::uint32_t item_active = 0x369babfe;        // bool, 1 on every item seen
inline constexpr std::uint32_t item_unknown_float = 0x99f9d6ee; // f32, 0 on every item seen
inline constexpr std::uint32_t item_in = 0x8c0583ee, item_out = 0xc5c7cc11; // the stack's own in/out progress
inline constexpr std::uint32_t progress_linear = 0x20247753, progress_eased = 0x2426103f, progress_flag = 0x1e3ce013;
inline constexpr std::uint32_t stack_max_active = 0x6a93bc8a; // int32: 3 in DpadScoringStack while the score item was in (m3_1)
// The trick list: a stack (StackViewModel) in the root whose Items are stack items of
// trick_row_widget, each bound to a row model; newest at [0], at most 5 kept, 3 drawn.
inline constexpr std::uint32_t trick_list = 0x84db5623;
inline constexpr std::string_view trick_row_widget = "UI/Features/HUD/Scoring/TrickHistoryStackItem";
inline constexpr std::uint32_t trick_row_schema = 0xbf5e8a16;
inline constexpr std::uint16_t trick_row_size = 2048;
inline constexpr std::uint32_t trick_row_name = 0x53bac52d; // label: the row's name ("Jump"), drawn
// A row's handle back into its score model (P1: 0x0001000103270001 in each row, the game root's
// handle with 1, its trick list), so a row of ours is never left pointing into the game's.
inline constexpr std::uint32_t trick_row_back = 0xb99b6691;
inline constexpr unsigned trick_rows_kept = 5, trick_rows_drawn = 3;
// The ScoringHUDViewModel root's fields (offsets as P1 read them, for the reader of a log).
inline constexpr std::uint32_t action_points_label = 0x7d1e237c; // label @0x108: the big number, the current action's points as text
inline constexpr std::uint32_t multiplier_label = 0x9acb7cf0;    // label @0x170: the ring's "x1.5" ("0" at rest)
inline constexpr std::uint32_t multiplier = 0x6a41d8c6;          // f32 @0x1d8 Multiplier, written with the text
inline constexpr std::uint32_t sequence_header = 0xb3e9db3c;     // label @0xa0 SequenceHeader, never written on foot
inline constexpr std::uint32_t sequence_descriptor = 0xe8264626; // label @0x1e0 SequenceDescriptor: a string id ("ID_SCORING_SLAM_TIER_1", drawn "OUCH")
inline constexpr std::int32_t sequence_up = 1;                   // SequenceState @0x248 while an action runs (only 0 and 1 seen)
inline constexpr std::uint32_t line_timer = 0xbd9da937;          // f32 @0x24c LineTimer, 0..1: the ring's white arc
inline constexpr std::uint32_t action_active = 0x7aab675c;       // bool @0x250 ActionActive, as SequenceState on foot
inline constexpr std::uint32_t line_score = 0x40bff667;          // f32 @0x2a0 LineScore: the line's points without the multiplier
inline constexpr std::uint32_t line_total = 0x9a6daa54;          // f32 @0x2a4: the number of "LINE: N", shown while > 0, kept 2 s after a line
inline constexpr std::uint32_t action_fill = 0x739c95e8;         // f32 @0x364: the ring's orange fill, points / 400 (800 after tier 1)
inline constexpr std::uint32_t is_slam = 0xaf6e13b9;             // bool @0x37a IsSlam: true from the first Jump on
inline constexpr std::uint32_t scoring_data = 0xcdffb552;        // Ref @0x290 {ScoringDataResource/ActiveScoringData, the game's live scoring model}
inline constexpr std::int32_t extra_info_line_score = 0;         // ExtraInfoStyle: the LINE label shows (always 0 on foot)
// What moves with live play, so a before and after of the game's root leave it out: these fields
// whole, a label's Text only, and in a stack every member but its DefaultTransitionStyle.
inline constexpr std::uint32_t second_stack = 0x1a93e458; // a second stack @0x50, always empty on foot
inline constexpr std::uint32_t live_line_on = 0xa0bfc5b4, live_multiplier_on = 0x2a7d50b4; // bools @0x251, @0x252
inline constexpr std::uint32_t live_fields[] = {action_points_label, multiplier_label, multiplier, sequence_header, sequence_descriptor,
    sequence_state, line_timer, action_active, live_line_on, live_multiplier_on, line_score, line_total, action_fill, hud_widget_active,
    is_slam, trick_list, second_stack};
// LabelViewModel (P1's dumps): Text, and a bool false in every game label on this HUD that the
// SDK sets true for plain text (throwdown_menu.cpp plain_label; native_menu_rows.cpp).
inline constexpr std::uint32_t label_schema = 0xbfe23948;
inline constexpr std::uint16_t label_size = 104;
inline constexpr std::uint32_t label_text = 0x4d8e01b9;       // kind 7 @+0
inline constexpr std::uint32_t label_plain_text = 0x042924a4; // bool @+0x5c

// HudViewModel's FullAspectRatioStack and the anchored presenter the SDK mounts stock widgets in
// there (throwdown_menu.cpp mount_hud and hud_surface_slot, which use these hashes inline).
inline constexpr std::uint32_t full_aspect_ratio_stack = 0x44736c13;
inline constexpr std::string_view anchored_widget = "UI/Foundations/Templates/Layouts/Anchored/AnchoredContentPresenter_Widget";
inline constexpr std::uint32_t anchor_schema = 0x0e3be640;
inline constexpr std::uint16_t anchor_size = 192;
inline constexpr std::uint32_t anchor_widget = 0x214d4984;   // presenter: what it shows
inline constexpr std::uint32_t anchor_extent = 0x1cff7243;   // float[2]: width, height
inline constexpr std::uint32_t anchor_unknown_flag = 0x144aee01; // bool, false in mount_hud
inline constexpr std::uint32_t anchor_horizontal = 0xde7d30c7, anchor_vertical = 0x185a5736;
inline constexpr std::uint32_t axis_at_min = 0x99bbed5a, axis_at_max = 0x49943bed; // 0..1 of the safe frame
inline constexpr std::uint32_t axis_inset_start = 0x40bfbff4, axis_inset_end = 0x1d233266;
inline constexpr std::uint32_t axis_pivot = 0xfec5e0b1, axis_scale = 0xd01f4a21;
}
