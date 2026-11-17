    // Constructed host results only. Native admission and cleanup are tested separately.
    bool follow_writer_active{}, follow_held{};
    std::uint64_t follow_owner{}, follow_next{9007199254740994ULL};
    body_follow_api::Receipt follow_receipt{};
    unsigned follow_reserves{}, follow_publishes{}, follow_reads{}, follow_stops{}, follow_acks{};
    bool body_follow_reserve(std::uint64_t owner, const owned_body::Handle& body,
        const body_follow_api::Attachment& attachment, body_follow_api::Handle& handle,
        body_follow_api::Reason& reason) override {
        ++follow_reserves; handle = {}; reason = body_follow_api::Reason::unavailable;
        if (follow_writer_active || follow_owner) { reason = body_follow_api::Reason::busy; return false; }
        const auto* source = body_of(owner, body);
        if (!source || source->released || !body_follow_api::valid(attachment)) return false;
        follow_owner = owner; follow_receipt = {};
        follow_receipt.handle.sequence = ++follow_next;
        follow_receipt.reason = reason = body_follow_api::Reason::none;
        follow_receipt.claim_known = true;
        handle = follow_receipt.handle;
        return true;
    }
    bool body_follow_publish(std::uint64_t owner, body_follow_api::Handle handle,
        body_follow_api::Reason& reason) override {
        ++follow_publishes; reason = body_follow_api::Reason::unavailable;
        if (owner != follow_owner || handle.sequence != follow_receipt.handle.sequence ||
            follow_receipt.phase != body_follow_api::Phase::reserved) return false;
        follow_receipt.phase = body_follow_api::Phase::following;
        follow_held = true; reason = body_follow_api::Reason::none; return true;
    }
    bool body_follow_read(std::uint64_t owner, body_follow_api::Handle handle,
        body_follow_api::Receipt& out) override {
        ++follow_reads; out = {};
        if (owner != follow_owner || handle.sequence != follow_receipt.handle.sequence) return false;
        out = follow_receipt; return true;
    }
    bool body_follow_stop(std::uint64_t owner, body_follow_api::Handle handle) override {
        ++follow_stops;
        if (owner != follow_owner || handle.sequence != follow_receipt.handle.sequence) return false;
        if (follow_receipt.phase == body_follow_api::Phase::reserved) {
            follow_receipt.phase = body_follow_api::Phase::abandoned;
        } else {
            follow_receipt.phase = body_follow_api::Phase::completed;
            follow_receipt.park_observed = true;
        }
        follow_receipt.reason = body_follow_api::Reason::cancelled;
        follow_receipt.claim_known = false; follow_held = false;
        return true;
    }
    bool body_follow_acknowledge(std::uint64_t owner, body_follow_api::Handle handle) override {
        ++follow_acks;
        if (owner != follow_owner || handle.sequence != follow_receipt.handle.sequence ||
            !body_follow_api::terminal(follow_receipt.phase)) return false;
        follow_owner = 0; follow_receipt = {}; return true;
    }