#pragma once
#include "Engine/Game/Build/addresses.h"
#include "Engine/Game/Build/20260929/offline_dev_profile.h"
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>

// What the offline development profile reads before it adapts the game's settings gate: the first
// settings query and the primary native user. Reads only; no native call, write or ownership.
namespace dingosdk::offline_dev_profile_guard {
namespace layout = addr::offline_dev_profile;
inline constexpr std::uintptr_t highest_address = 0x00007fffffffffffULL;
// Our own bounds on the native user tree and records, not the game's.
inline constexpr std::size_t maximum_tree_nodes = 64, maximum_user_records = 64;
inline bool span(std::uintptr_t p, std::size_t size) noexcept {
    return p >= 0x10000 && size && size <= highest_address && p <= highest_address - size;
}

struct ProfileQuery {
    const char* status{"unavailable"};
    std::uintptr_t manager{}, begin{}, end{}, object{}, vtable{}, function{};
    bool coherent{};
};
// Native 8544b0 -> 5c67f0(manager, 0) reads the first asynchronous profile-settings query and
// invokes its vtable + 8. Observe its identity only; an object or a function address does not
// establish that the query succeeded. global is where the image keeps its settings manager.
template<class Read> ProfileQuery inspect_profile_query(std::uintptr_t global, Read&& read) noexcept {
    ProfileQuery out;
    const auto get = [&read]<class T>(std::uintptr_t p, T& v) noexcept {
        return span(p, sizeof(T)) && read(p, &v, sizeof(T));
    };
    if (global % 8 || !get(global, out.manager)) return out;
    if (out.manager) {
        if (out.manager % 8 || !span(out.manager, layout::manager_queries_end + 8) ||
            !get(out.manager + layout::manager_queries_begin, out.begin) ||
            !get(out.manager + layout::manager_queries_end, out.end) ||
            out.begin % 8 || out.end % 8 || out.end < out.begin || out.end - out.begin > layout::maximum_queries * 8 ||
            (out.begin && !span(out.begin, out.begin == out.end ? 1 : out.end - out.begin))) return out;
        if (out.begin != out.end) {
            if (!get(out.begin, out.object)) return out;
            if (out.object && (out.object % 8 || !get(out.object, out.vtable) ||
                out.vtable % 8 || !span(out.vtable, layout::query_method_slot + 8) ||
                !get(out.vtable + layout::query_method_slot, out.function) || !span(out.function, 1))) return out;
        }
    }
    std::uintptr_t manager_again{}, begin_again{}, end_again{}, object_again{}, vtable_again{}, function_again{};
    const auto same_queries = [&]() {
        return get(out.manager + layout::manager_queries_begin, begin_again) && begin_again == out.begin &&
            get(out.manager + layout::manager_queries_end, end_again) && end_again == out.end;
    };
    if (!get(global, manager_again) || manager_again != out.manager ||
        (out.manager && !same_queries()) ||
        (out.begin != out.end && (!get(out.begin, object_again) || object_again != out.object)) ||
        (out.object && (!get(out.object, vtable_again) || vtable_again != out.vtable ||
            !get(out.vtable + layout::query_method_slot, function_again) || function_again != out.function)) ||
        (out.object && (!get(out.object, vtable_again) || vtable_again != out.vtable)) ||
        (out.begin != out.end && (!get(out.begin, object_again) || object_again != out.object)) ||
        (out.manager && !same_queries()) ||
        !get(global, manager_again) || manager_again != out.manager) {
        out.status = "changed"; return out;
    }
    out.status = "complete"; out.coherent = true;
    return out;
}

struct NativeProfileQuery {
    const char* status{"unavailable"};
    bool coherent{}, storage_present{};
    std::uint8_t completed{}, deferred_load{}, deferred_save{};
    std::uint32_t list_request{}, read_request{}, load_state{}, save_state{};
};
// Only the settings query type has a proven completion byte. Observe the request state without
// invoking its update or completion methods.
template<class Read> NativeProfileQuery inspect_native_profile_query(std::uintptr_t image_base,
    const ProfileQuery& query, Read&& read) noexcept {
    NativeProfileQuery out;
    if (!query.coherent || !query.object || image_base < 0x10000 ||
        image_base > highest_address - (layout::settings_manager + 8) ||
        query.vtable != image_base + layout::settings_query_vtable ||
        query.function != image_base + layout::settings_query_completed ||
        !span(query.object, layout::settings_query_size)) return out;
    std::array<std::uint8_t, layout::settings_query_completed_prefix.size()> actual_prefix{};
    std::array<std::uint8_t, layout::settings_query_size> first{}, second{};
    if (!read(query.function, actual_prefix.data(), actual_prefix.size()) ||
        actual_prefix != layout::settings_query_completed_prefix ||
        !read(query.object, first.data(), first.size()) || !read(query.object, second.data(), second.size()) ||
        first != second || first[layout::query_completed] > 1 || first[layout::query_deferred_load] > 1 ||
        first[layout::query_deferred_save] > 1) return out;
    const auto scalar = [&first]<class T>(std::uintptr_t offset) noexcept {
        T result{}; std::memcpy(&result, first.data() + offset, sizeof(result)); return result;
    };
    if (scalar.template operator()<std::uintptr_t>(0) != query.vtable) return out;
    const auto again = inspect_profile_query(image_base + layout::settings_manager, read);
    if (!again.coherent || again.manager != query.manager || again.begin != query.begin || again.end != query.end ||
        again.object != query.object || again.vtable != query.vtable || again.function != query.function) {
        out.status = "changed"; return out;
    }
    out.storage_present = scalar.template operator()<std::uintptr_t>(layout::query_storage) != 0;
    out.completed = first[layout::query_completed];
    out.deferred_load = first[layout::query_deferred_load];
    out.deferred_save = first[layout::query_deferred_save];
    out.list_request = scalar.template operator()<std::uint32_t>(layout::query_list_request);
    out.read_request = scalar.template operator()<std::uint32_t>(layout::query_read_request);
    out.load_state = scalar.template operator()<std::uint32_t>(layout::query_load_state);
    out.save_state = scalar.template operator()<std::uint32_t>(layout::query_save_state);
    out.status = "complete"; out.coherent = true; return out;
}

struct PrimaryUser {
    const char* status{"unavailable"};
    bool coherent{}, eligible{};
    std::uintptr_t manager{}, service{}, user{}, provider{}, global_provider{};
    std::uint32_t visited_nodes{}, record_count{}, native_index{};
    std::uint8_t guest{};
};
namespace detail {
template<class T, std::size_t N> T field(const std::array<std::uint8_t, N>& bytes, std::size_t offset) noexcept {
    T value{}; std::memcpy(&value, bytes.data() + offset, sizeof(value)); return value;
}
struct User {
    std::uintptr_t vtable{}, method{}, provider{};
    std::uint32_t index{};
    std::uint8_t guest{};
    std::array<std::uint8_t, layout::user_guest_method_prefix.size()> code{};
    bool operator==(const User&) const = default;
};
struct Node { std::uintptr_t address{}; std::array<std::uint8_t, layout::tree_node_size> bytes{}; };
}
// Mirrors the native service lower_bound and 18ac790's first index-0, nonremoved, nonnull user
// selection. Eligibility describes only that exact unsupported-provider local-settings case: the
// primary user is a Guest with no provider of its own and no global provider. It is not login,
// storage, spawn or gameplay readiness.
// No native functions, reference-count operations or writes occur. Repeated reads establish
// agreement, not a native lock or ownership: callers must use this only at their validated
// boundary and recheck before a dependent action.
template<class Read> PrimaryUser inspect_primary_user(std::uintptr_t base, Read&& read) noexcept {
    PrimaryUser out;
    try {
        const auto raw = [&read](std::uintptr_t p, void* bytes, std::size_t size) {
            return span(p, size) && read(p, bytes, size);
        };
        const auto get = [&raw]<class T>(std::uintptr_t p, T& value) {
            return raw(p, &value, sizeof(value));
        };
        const auto pointer = [](std::uintptr_t p) { return !(p % 8) && span(p, 1); };
        if (base % 8 || !span(base, layout::global_provider + 8) ||
            !get(base + layout::user_manager, out.manager) ||
            !get(base + layout::global_provider, out.global_provider)) return out;
        constexpr auto record_size = layout::user_record_size;
        std::uintptr_t head{}, key{}, candidate{}, service_table{}, service_method{}, begin{}, end{};
        std::array<detail::Node, maximum_tree_nodes> nodes{};
        std::array<std::uint8_t, maximum_user_records * record_size> records{};
        detail::User user;
        const auto read_user = [&](detail::User& value) {
            std::uintptr_t table_again{}, method_again{};
            return pointer(out.user) && span(out.user, layout::user_guest + 1) && get(out.user, value.vtable) &&
                value.vtable == base + layout::user_vtable &&
                get(value.vtable + layout::user_guest_method_slot, value.method) &&
                value.method == base + layout::user_guest_method &&
                raw(value.method, value.code.data(), value.code.size()) &&
                value.code == layout::user_guest_method_prefix && get(out.user + layout::user_index, value.index) &&
                get(out.user + layout::user_provider, value.provider) &&
                get(out.user + layout::user_guest, value.guest) && value.guest <= 1 &&
                get(out.user, table_again) && table_again == value.vtable &&
                get(value.vtable + layout::user_guest_method_slot, method_again) && method_again == value.method;
        };
        if (out.manager) {
            if (!pointer(out.manager) || !span(out.manager, layout::manager_service_key + 8) ||
                !get(out.manager + layout::manager_tree_root, head) ||
                !get(out.manager + layout::manager_service_key, key)) return out;
            candidate = out.manager + layout::manager_tree_anchor;
            auto node = head;
            while (node) {
                for (std::uint32_t i = 0; i < out.visited_nodes; ++i)
                    if (nodes[i].address == node) { out.status = "cycle"; return out; }
                if (out.visited_nodes == nodes.size()) { out.status = "node_limit"; return out; }
                auto& saved = nodes[out.visited_nodes]; saved.address = node;
                if (!pointer(node) || !raw(node, saved.bytes.data(), saved.bytes.size())) return out;
                ++out.visited_nodes;
                if (detail::field<std::uintptr_t>(saved.bytes, layout::node_key) >= key) {
                    candidate = node; node = detail::field<std::uintptr_t>(saved.bytes, layout::node_left);
                } else node = detail::field<std::uintptr_t>(saved.bytes, layout::node_right);
            }
            if (candidate != out.manager + layout::manager_tree_anchor) {
                for (std::uint32_t i = 0; i < out.visited_nodes; ++i)
                    if (nodes[i].address == candidate && detail::field<std::uintptr_t>(nodes[i].bytes, layout::node_key) == key)
                        out.service = detail::field<std::uintptr_t>(nodes[i].bytes, layout::node_service);
            }
        }
        if (out.service) {
            if (!pointer(out.service) || !span(out.service, layout::service_records_end + 8) ||
                !get(out.service, service_table) || service_table != base + layout::user_service_vtable ||
                !get(service_table + layout::user_service_method_slot, service_method) ||
                service_method != base + layout::user_service_method ||
                !get(out.service + layout::service_records_begin, begin) ||
                !get(out.service + layout::service_records_end, end) || begin % 8 || end % 8 || end < begin ||
                (end - begin) % record_size || (begin && !span(begin, begin == end ? 1 : end - begin))) return out;
            if ((end - begin) / record_size > maximum_user_records) { out.status = "record_limit"; return out; }
            out.record_count = static_cast<std::uint32_t>((end - begin) / record_size);
            const auto size = std::size_t{out.record_count} * record_size;
            if (size && !raw(begin, records.data(), size)) return out;
            for (std::uint32_t i = 0; i < out.record_count; ++i) {
                const auto offset = std::size_t{i} * record_size;
                const auto user_pointer = detail::field<std::uintptr_t>(records, offset + layout::record_user);
                if (!records[offset + layout::record_removed] &&
                    !detail::field<std::uint32_t>(records, offset + layout::record_index) && user_pointer) {
                    out.user = user_pointer; break;
                }
            }
            if (out.user && !read_user(user)) return out;
        }
        const auto changed = [&]() { out.status = "changed"; return out; };
        // Validate dependent payloads before rerooting. A second user read
        // after record/node rereads catches replacement during those reads.
        detail::User current_user;
        if (out.user && (!read_user(current_user) || current_user != user)) return changed();
        if (out.record_count) {
            std::array<std::uint8_t, maximum_user_records * record_size> again{};
            if (!raw(begin, again.data(), std::size_t{out.record_count} * record_size) || again != records) return changed();
        }
        for (std::uint32_t i = 0; i < out.visited_nodes; ++i) {
            std::array<std::uint8_t, layout::tree_node_size> again{};
            if (!raw(nodes[i].address, again.data(), again.size()) || again != nodes[i].bytes) return changed();
        }
        if (out.user && (!read_user(current_user) || current_user != user)) return changed();
        std::uintptr_t value{};
        if (out.service && (!get(out.service, value) || value != service_table ||
            !get(service_table + layout::user_service_method_slot, value) || value != service_method ||
            !get(out.service + layout::service_records_begin, value) || value != begin ||
            !get(out.service + layout::service_records_end, value) || value != end))
            return changed();
        if (out.manager && (!get(out.manager + layout::manager_tree_root, value) || value != head ||
            !get(out.manager + layout::manager_service_key, value) || value != key)) return changed();
        if (!get(base + layout::global_provider, value) || value != out.global_provider ||
            !get(base + layout::user_manager, value) || value != out.manager) return changed();
        out.native_index = user.index; out.guest = user.guest; out.provider = user.provider;
        out.coherent = true; out.status = "complete";
        out.eligible = out.user && !out.native_index && out.guest == 1 && !out.provider && !out.global_provider;
    } catch (...) { out.status = "reader_exception"; }
    return out;
}
}
