bool eligible_state(const actor_control_native::State& state) noexcept { return state.known; }
bool warmup_lock_contention(const Entry& entry, const model::ActorObservation& observation) noexcept {
    using Phase = actor_observation::Phase;
    using Reason = actor_control_native::Reason;
    const auto& receipt = entry.receipt;
    // Only the exact owner/profile Try-lock refusals may wait without output.
    // Skipped actor/clock facts remain absent; none becomes ready by waiting.
    const bool untouched = entry.started && entry.ending == model::Status::released && !entry.rejection_recorded &&
        receipt.status == model::Status::warming && !receipt.press_candidates && !receipt.press_publications &&
        !receipt.neutral_publications && !receipt.report_debt && !receipt.orphaned && !receipt.quarantined &&
        !receipt.claim_released && receipt.first_rejection_mask == 0 &&
        receipt.first_rejection_stage == model::RejectionStage::none &&
        observation.known && observation.owner_present && !observation.inspect_succeeded && !observation.actor_equal &&
        !observation.clock_attempted && !observation.clock_known;
    const bool owner_lock = !observation.call_active &&
        observation.enter.phase == Phase::enter_owner_lock && observation.enter.reason == Reason::unavailable &&
        !observation.inspect_attempted && observation.inspect.phase == Phase::not_attempted &&
        observation.inspect.reason == Reason::none;
    const bool inspection_lock = observation.call_active &&
        observation.enter.phase == Phase::qualified && observation.enter.reason == Reason::none &&
        observation.inspect_attempted && observation.inspect.reason == Reason::unavailable &&
        (observation.inspect.phase == Phase::inspect_owner_lock ||
            observation.inspect.phase == Phase::controls_profile_lock);
    return untouched && (owner_lock || inspection_lock);
}
model::Reason native_issue(actor_control_native::Reason reason) noexcept {
    using Native = actor_control_native::Reason;
    switch (reason) {
    case Native::busy: case Native::motion_owned: return model::Reason::busy;
    case Native::focus_changed: return model::Reason::focus_lost;
    case Native::actor_changed: case Native::actor_destroyed: case Native::world_changed:
    case Native::native_lifetime_changed: case Native::context_changed: return model::Reason::actor_changed;
    case Native::protection_conflict: case Native::request_bits_conflict: return model::Reason::interference;
    default: return model::Reason::actor_unavailable;
    }
}
void remember_rejection(Entry& entry, std::uint32_t mask, model::RejectionStage stage,
    const model::ActorObservation* observation = nullptr) noexcept {
    if (entry.rejection_recorded) return;
    entry.rejection_recorded = true;
    entry.receipt.first_rejection_mask = mask;
    entry.receipt.first_rejection_stage = stage;
    if (observation) entry.receipt.first_actor_observation = *observation;
}
model::Reason policy_reason(std::uint32_t mask) noexcept {
    using Check = policy::FailedCheck;
    // A combined failure stays generic. The mask retains every observed failed
    // check, without guessing which provider or condition caused another one.
    if (mask == policy::failure_bit(Check::focus)) return model::Reason::focus_lost;
    if (mask == policy::failure_bit(Check::menu)) return model::Reason::menu_open;
    if (mask == policy::failure_bit(Check::gameplay)) return model::Reason::gameplay_inactive;
    if (mask == policy::failure_bit(Check::interference) || mask == policy::failure_bit(Check::physical_activity))
        return model::Reason::interference;
    if (mask == policy::failure_bit(Check::actor)) return model::Reason::actor_changed;
    if (mask == policy::failure_bit(Check::native_clock)) return model::Reason::clock_unavailable;
    if (mask == policy::failure_bit(Check::native_continuity)) return model::Reason::clock_regressed;
    if (mask == policy::failure_bit(Check::deadline)) return model::Reason::deadline;
    return model::Reason::unavailable;
}
void remember_policy_rejection(Entry& entry, model::RejectionStage stage, const model::ActorObservation& observation) noexcept {
    const auto mask = shared.pulse.first_rejection_mask();
    if (mask) remember_rejection(entry, mask, stage, &observation);
}
void revoke(Entry& entry, model::Status ending, model::Reason reason) noexcept {
    if (model::terminal(entry.receipt.status)) return;
    if (entry.ending == model::Status::released) {
        remember_rejection(entry, 0, model::RejectionStage::none);
        entry.ending = ending;
        entry.receipt.reason = reason;
    }
    if (entry.started) (void)shared.pulse.revoke(key(entry));
    entry.receipt.report_debt = entry.started && shared.pulse.release_debt();
    entry.receipt.status = model::Status::releasing;
}
