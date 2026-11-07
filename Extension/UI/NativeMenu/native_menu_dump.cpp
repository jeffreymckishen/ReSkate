#include "native_menu_dump.h"
#include "native_menu_data.h"
#include "ui_asset_probe.h"
#include "Engine/Core/Log/logging.h"
#include "Engine/Core/Platform/path_text.h"
#include "Engine/Game/Abi/native_data.h"
#include "Engine/Game/Build/addresses.h"
#include "Engine/Game/Build/20260929/engine.h"
#include "Engine/Game/Build/20260929/hud_corner.h"
#include "Engine/Game/Build/20260929/reference_lists.h"
#include "Engine/Game/Build/20260929/score_hud.h"
#include "Engine/Core/Text/hex.h"

#include <Windows.h>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <limits>
#include <set>

namespace dingosdk::multiplayer {
namespace {
using namespace menu_data;
constexpr unsigned max_depth = 24, max_elements = 64, max_nodes = 400000;
// Native value kinds used by the model schemas. Everything else prints as bytes.
constexpr unsigned kind_structure = 2, kind_reference = 3, kind_array = 4, kind_text = 7, kind_handle = 18;
constexpr std::uint32_t record_schema = 0x7aab0d43;

std::mutex request_mutex;
std::string request_what;
std::atomic<bool> request_pending{false};
std::atomic<std::uint64_t> request_due{0};

std::uint32_t schema_of(Address type) { return read<std::uint32_t>(read<Address>(type)); }

namespace probe = ui_asset_probe;
namespace layout = addr::native_menu;
namespace score = addr::score_hud;
namespace corner = addr::hud_corner;
namespace references = addr::reference_lists;

Address probe_at(Address address, std::size_t offset) {
    require(address && offset <= std::numeric_limits<Address>::max() - address, "UI asset probe address differs.");
    return address + offset;
}
std::pair<Address, Address> probe_field(const Context& context, Address type, Address value, std::uint32_t hash) {
    const auto field = context.member(type, hash);
    return {field.type, probe_at(value, field.offset)};
}

// This adapter only reads typed links. Handles and actions are leaves: following
// them could leave the loaded asset graph that establishes a record's owner.
struct AssetProbeReader {
    const Context& context;
    const std::vector<std::uint16_t>& domains;

    bool allowed(Address asset) const {
        const auto domain = read<std::uint16_t>(probe_at(asset, layout::asset_domain));
        return std::find(domains.begin(), domains.end(), domain) != domains.end();
    }
    probe::ViewProof object_view(probe::Node node) const {
        struct Reader {
            const AssetProbeReader& assets;
            bool in_scope(Address asset) const { return assets.allowed(asset); }
            Address actual_type(Address asset) const { return read<Address>(probe_at(asset, references::asset_type)); }
            unsigned kind(Address type) const { return menu_data::kind(type); }
            Address super(Address type) const { return read<Address>(probe_at(type, layout::type_super)); }
        } reader{*this};
        return probe::inspect_object_view(reader, node, probe::Limits{}.inheritance, kind_reference);
    }
    unsigned labels(Address type) const {
        unsigned mask{};
        constexpr std::array fields{score::row_name, score::row_landing, score::row_stance, score::row_damage};
        for (unsigned index = 0; index < fields.size(); ++index) {
            try {
                const auto label = context.member(type, fields[index]);
                if (kind(label.type) != kind_structure || schema_of(label.type) != score::label_schema || size(label.type) != score::label_size) continue;
                const auto text = context.member(label.type, score::label_text);
                if (kind(text.type) == kind_text && size(text.type) == sizeof(Address)) mask |= 1U << index;
            } catch (const std::exception& error) {
                // A shape mismatch remains useful evidence, but an unreadable
                // field must make coverage incomplete rather than look absent.
                if (std::string_view(error.what()) == "Native menu memory is unavailable.") throw;
            }
        }
        return mask;
    }
    probe::Description describe(probe::Node node) const {
        Address superclass{};
        if (node.object) {
            // The actual header stays the origin type even when a field was
            // declared by an ancestor. Prove that view before reading metadata.
            const auto proof = object_view(node);
            if (proof.status == probe::ViewStatus::foreign) return {probe::NodeKind::asset, 0, false, {}};
            if (proof.status != probe::ViewStatus::valid) throw probe::LineageError(proof.status);
            superclass = proof.next_super;
        }
        const auto meta = read<Address>(probe_at(node.type, layout::type_metadata));
        const auto k = kind(node.type);
        if (node.object) {
            if (node.origin_type == context.base + layout::asset_record_type && node.type == node.origin_type) {
                const auto type = read<Address>(probe_at(node.value, layout::record_data_type));
                const auto data = read<Address>(probe_at(node.value, layout::record_data));
                require(type && data, "UI asset probe record data is unavailable.");
                probe::Candidate candidate;
                candidate.asset = node.value;
                candidate.type = type;
                candidate.domain = read<std::uint16_t>(probe_at(node.value, layout::asset_domain));
                candidate.schema = schema_of(type);
                candidate.kind = kind(type);
                candidate.size = size(type);
                if (candidate.schema == score::trick_row_schema && candidate.kind == kind_structure)
                    candidate.label_mask = labels(type);
                candidate.name = string(read<Address>(probe_at(node.value, layout::record_name)), 256);
                return {probe::NodeKind::record, 1, true, std::move(candidate)};
            }
            const auto count = read<std::uint16_t>(probe_at(meta, layout::metadata_fields_count));
            probe::Description description{probe::NodeKind::asset, count, true, {}};
            if (superclass) description.superclass = probe::Child{
                {superclass, node.value, true, node.origin_type}, "super:" + hex_number(superclass, 16)};
            return description;
        }
        if (k == kind_reference) {
            const auto asset = read<Address>(node.value);
            if (!asset) return {};
            if (!allowed(asset)) return {probe::NodeKind::asset, 0, false, {}};
            return {probe::NodeKind::asset, 1, true, {}};
        }
        if (k == kind_structure)
            return {probe::NodeKind::structure, read<std::uint16_t>(probe_at(meta, layout::metadata_fields_count)), true, {}};
        if (k == kind_array) {
            const auto array = read<Address>(node.value);
            if (!array) return {probe::NodeKind::array, 0, true, {}};
            require(array >= layout::array_count_before, "UI asset probe array differs.");
            const auto count = read<std::uint32_t>(array - layout::array_count_before) & ~references::array_count_flag;
            return {probe::NodeKind::array, count, true, {}};
        }
        return {};
    }
    probe::Child child(probe::Node node, std::uint64_t index) const {
        if (node.object) {
            const auto proof = object_view(node);
            if (proof.status != probe::ViewStatus::valid) throw probe::LineageError(proof.status);
        }
        const auto meta = read<Address>(probe_at(node.type, layout::type_metadata));
        const auto k = kind(node.type);
        if (k == kind_reference && !node.object) {
            require(index == 0, "UI asset probe reference index differs.");
            const auto asset = read<Address>(node.value);
            require(asset && allowed(asset), "UI asset probe reference owner changed.");
            const auto actual = read<Address>(probe_at(asset, references::asset_type));
            return {{actual, asset, true, actual}, "asset"};
        }
        if (node.object && node.origin_type == context.base + layout::asset_record_type && node.type == node.origin_type) {
            require(index == 0, "UI asset probe record index differs.");
            return {{read<Address>(probe_at(node.value, layout::record_data_type)),
                read<Address>(probe_at(node.value, layout::record_data)), false}, "record-data"};
        }
        if (k == kind_array) {
            const auto array = read<Address>(node.value);
            require(array >= layout::array_count_before, "UI asset probe array changed.");
            const auto count = read<std::uint32_t>(array - layout::array_count_before) & ~references::array_count_flag;
            require(count <= probe::Limits{}.array_count && index < count, "UI asset probe array count changed.");
            const auto element = read<Address>(probe_at(meta, layout::metadata_array_element));
            const auto stride = size(element);
            require(stride && stride <= 8192 && index <= std::numeric_limits<Address>::max() / stride,
                "UI asset probe array stride differs.");
            return {{element, probe_at(array, static_cast<std::size_t>(index) * stride), false},
                "[" + std::to_string(index) + "]"};
        }
        require(k == kind_structure || node.object, "UI asset probe child is not reflected.");
        const auto count = read<std::uint16_t>(probe_at(meta, layout::metadata_fields_count));
        require(count <= probe::Limits{}.fields && index < count, "UI asset probe field count changed.");
        const auto fields = read<Address>(probe_at(meta, node.object ? layout::metadata_asset_fields : layout::metadata_structure_fields));
        require(index <= std::numeric_limits<Address>::max() / layout::reflected_field_stride, "UI asset probe field index differs.");
        const auto entry = probe_at(fields, static_cast<std::size_t>(index) * layout::reflected_field_stride);
        const auto type = read<Address>(probe_at(entry, layout::reflected_field_type));
        const auto offset = read<std::uint16_t>(probe_at(entry, layout::reflected_field_offset));
        // Class field offsets apply to the original asset base, including fields
        // declared by ancestors. Reference size() is only pointer width.
        if (!node.object) require(std::size_t{offset} + size(type) <= size(node.type), "UI asset probe field exceeds its structure.");
        return {{type, probe_at(node.value, offset), false},
            hex_number(read<std::uint32_t>(probe_at(entry, layout::reflected_field_hash)), 8)};
    }
};

struct ScoreRowsProbe {
    struct Anchor { Handle root{}; Address asset{}; std::uint16_t domain{}; };
    Address registered_type{};
    std::string type_error, scope_error;
    double type_lookup_ms{}, traversal_ms{};
    std::size_t registry_records{}, registry_roots{}, unresolved_roots{};
    std::vector<Anchor> anchors;
    std::vector<std::uint16_t> domains;
    std::vector<Address> domain_owners;
    std::vector<std::string> roots;
    probe::Result result;
    bool scope_truncated{}, scope_unreadable{};
};

// A separate context lookup preserves its exact failure, including an incompatible
// registered type. Its bounded native registry scan is timed separately from the
// deadline-checked graph inspection; the command does not claim a hard deadline.
ScoreRowsProbe inspect_score_rows(const Context& context) {
    ScoreRowsProbe report;
    using Clock = std::chrono::steady_clock;
    auto started = Clock::now();
    try { report.registered_type = context.type({score::trick_row_schema, score::trick_row_size}); }
    catch (const std::exception& error) { report.type_error = error.what(); }
    report.type_lookup_ms = std::chrono::duration<double, std::milli>(Clock::now() - started).count();
    started = Clock::now();
    auto elapsed = [&] { return std::chrono::duration<double, std::milli>(Clock::now() - started).count(); };
    const probe::Limits limits;
    auto available = [&] {
        if (report.scope_truncated) return false;
        if (elapsed() < limits.time_ms) return true;
        report.scope_truncated = true;
        report.scope_error = "The checked traversal time budget was exhausted.";
        return false;
    };
    try {
        const auto first = read<Address>(probe_at(context.manager, layout::model_registry_begin));
        const auto last = read<Address>(probe_at(context.manager, layout::model_registry_end));
        const auto table = read<Address>(probe_at(context.manager, layout::type_registry_begin));
        const auto table_end = read<Address>(probe_at(context.manager, layout::type_registry_end));
        require(first && last >= first && (last - first) % layout::model_record_stride == 0 &&
            (last - first) / layout::model_record_stride <= 131072, "UI asset probe model registry differs.");
        require(table && table_end >= table && (table_end - table) % layout::type_registry_stride == 0 &&
            (table_end - table) / layout::type_registry_stride <= 65536, "UI asset probe type registry differs.");
        // Zero is a known non-HUD type only when its metadata was readable.
        // Unresolved eligible roots prevent any claim that an anchor is unique.
        std::map<std::uint16_t, std::pair<Address, bool>> types;
        auto unresolved = [&] {
            ++report.unresolved_roots;
            report.scope_unreadable = true;
            if (report.scope_error.empty()) report.scope_error = "An eligible root's type metadata could not be proved.";
        };
        for (auto at = first; at < last; at += layout::model_record_stride) {
            if (!available()) break;
            ++report.registry_records;
            if (read<std::uint32_t>(probe_at(at, layout::model_record_parent)) != UINT32_MAX ||
                !read<Address>(probe_at(at, layout::model_record_value))) continue;
            const auto type_index = read<std::uint16_t>(probe_at(at, layout::model_record_type_index));
            if (type_index >= (table_end - table) / layout::type_registry_stride) { unresolved(); continue; }
            auto [cached, inserted] = types.try_emplace(type_index, std::pair<Address, bool>{});
            if (inserted) {
                const auto entry = probe_at(table, std::size_t{type_index} * layout::type_registry_stride);
                const auto values = read<Address>(probe_at(entry, layout::type_registry_values));
                if (values) {
                    const auto candidate = read<Address>(values);
                    if (candidate) {
                        cached->second.second = true;
                        if (schema_of(candidate) == corner::hud_view_schema) cached->second.first = candidate;
                    }
                }
            }
            if (!cached->second.second) { unresolved(); continue; }
            const auto hud_type = cached->second.first;
            if (!hud_type) continue;
            const auto handle = read<Handle>(probe_at(at, layout::model_record_root));
            if (context.type_of(handle) != hud_type) continue;
            const auto value = game::native_data().models.value(context.manager, handle, 0, 0);
            // A matching root whose value disappeared cannot establish that a
            // different anchor is the only eligible current HUD.
            if (!value) { unresolved(); continue; }
            ++report.registry_roots;
            const auto stack = probe_field(context, hud_type, value, corner::dpad_scoring_stack);
            const auto items = probe_field(context, stack.first, stack.second, corner::stack_items);
            require(kind(items.first) == kind_array, "UI asset probe HUD stack differs.");
            const auto array = read<Address>(items.second);
            require(!array || array >= layout::array_count_before, "UI asset probe HUD array differs.");
            const auto count = array ? read<std::uint32_t>(array - layout::array_count_before) & ~references::array_count_flag : 0;
            if (count > 16) {
                report.scope_truncated = true;
                report.scope_error = "The HUD stack item limit was exceeded.";
                break;
            }
            const auto element = read<Address>(probe_at(read<Address>(items.first), layout::metadata_array_element));
            require(size(element) == stack_item.size, "UI asset probe HUD stack item differs.");
            for (unsigned index = 0; index < count && available(); ++index) {
                const auto item = probe_at(array, std::size_t{index} * stack_item.size);
                const auto content = probe_field(context, element, item, corner::item_content);
                const auto blueprint = probe_field(context, content.first, content.second, corner::content_blueprint);
                require(kind(blueprint.first) == kind_reference, "UI asset probe HUD blueprint differs.");
                const auto asset = read<Address>(blueprint.second);
                if (!asset || read<Address>(probe_at(asset, references::asset_type)) != context.base + layout::widget_blueprint_type ||
                    string(read<Address>(probe_at(asset, references::asset_name)), 256) != corner::dpad_widget) continue;
                if (report.anchors.size() >= 16) {
                    report.scope_truncated = true;
                    report.scope_error = "The HUD anchor limit was exceeded.";
                    break;
                }
                report.anchors.push_back({handle, asset, read<std::uint16_t>(probe_at(asset, layout::asset_domain))});
            }
        }
        // A second eligible HUD root needs a separate ownership explanation. A
        // first match alone must not silently select a possibly stale level.
        if (report.scope_truncated || report.scope_unreadable || report.anchors.size() != 1) {
            if (report.scope_error.empty()) report.scope_error = report.anchors.empty() ? "No eligible current HUD anchor was proved." :
                "HUD anchor ownership is ambiguous or its registry scan is incomplete.";
        } else {
            auto domain = report.anchors.front().domain;
            require(domain < layout::asset_domain_limit, "UI asset probe anchor domain differs.");
            while (domain < layout::asset_domain_limit && available()) {
                if (report.domains.size() >= limits.parent_domains ||
                    std::find(report.domains.begin(), report.domains.end(), domain) != report.domains.end()) {
                    report.scope_truncated = true;
                    report.scope_error = "The anchor domain chain repeats or exceeds its limit.";
                    break;
                }
                const auto owner = read<Address>(probe_at(context.base + addr::engine::domain_owners, std::size_t{domain} * sizeof(Address)));
                require(owner, "UI asset probe anchor domain owner is unavailable.");
                report.domain_owners.push_back(owner);
                // Formatting indexes owners by domain. Keep that relation valid
                // even when allocating the next domain entry fails.
                report.domains.push_back(domain);
                domain = read<std::uint16_t>(probe_at(owner, layout::domain_parent));
            }
            if (!report.scope_truncated) {
                std::vector<probe::Child> roots;
                const auto anchor = report.anchors.front().asset;
                const auto widget_type = context.base + layout::widget_blueprint_type;
                roots.push_back({{widget_type, anchor, true, widget_type}, std::string(corner::dpad_widget)});
                report.roots.push_back(std::string(corner::dpad_widget) + " = " + hex_number(anchor, 16));
                const auto find = game::native_data().find_asset;
                require(find != nullptr, "UI asset probe loaded asset lookup is unavailable.");
                for (const auto name : {score::score_widget, score::trick_row_widget}) {
                    Address found{};
                    for (const auto owner_domain : report.domains) {
                        if (!available()) break;
                        const auto asset = find(owner_domain, name.data());
                        if (!asset) continue;
                        require(read<Address>(probe_at(asset, references::asset_type)) == context.base + layout::widget_blueprint_type &&
                            string(read<Address>(probe_at(asset, references::asset_name)), 256) == name,
                            "UI asset probe named widget differs.");
                        AssetProbeReader reader{context, report.domains};
                        require(reader.allowed(asset), "UI asset probe named widget is outside its anchor domains.");
                        found = asset;
                        roots.push_back({{widget_type, asset, true, widget_type}, std::string(name)});
                        break;
                    }
                    report.roots.push_back(std::string(name) + " = " + (found ? hex_number(found, 16) : "not loaded in anchor domains"));
                }
                if (!report.scope_truncated) {
                    // Inspect the narrow row widget before broader HUD links can
                    // consume the shared graph budget.
                    std::reverse(roots.begin(), roots.end());
                    auto remaining = limits;
                    remaining.time_ms = std::max(0.0, limits.time_ms - elapsed());
                    AssetProbeReader reader{context, report.domains};
                    report.result = probe::walk(reader, roots,
                        probe::Expected{score::trick_row_schema, kind_structure, score::trick_row_size, 15}, remaining, elapsed);
                }
            }
        }
    } catch (const std::exception& error) {
        report.scope_unreadable = true;
        report.scope_error = error.what();
    }
    report.traversal_ms = elapsed();
    return report;
}

std::string score_rows_text(const ScoreRowsProbe& report) {
    const probe::Limits limits;
    // Keep the final coverage statement outside the bounded body so a truncated
    // report cannot be mistaken for a complete absence of an authored record.
    probe::BoundedText text(limits.output - 512);
    text.append("score-rows: read-only current HUD loaded-asset inspection\n");
    text.append("graph scope: reflected own fields, proved superclass views, and exact record payloads; each view is checked afresh\n");
    text.append("observations are borrowed and non-atomic; lineage proof lasts only for this read scope, not a later descriptor use\n");
    text.append("registered row type: " + hex_number(report.registered_type, 16) + "\nContext::type exception: " +
        (report.type_error.empty() ? "none" : report.type_error) + "\n");
    text.append("type lookup ms (outside traversal budget): " + std::to_string(report.type_lookup_ms) +
        "\nchecked traversal budget ms: " + std::to_string(limits.time_ms) + "; elapsed ms: " + std::to_string(report.traversal_ms) + "\n");
    text.append("registry records inspected: " + std::to_string(report.registry_records) + "; eligible HUD roots: " +
        std::to_string(report.registry_roots) + "; unresolved eligible roots: " + std::to_string(report.unresolved_roots) +
        "; anchors: " + std::to_string(report.anchors.size()) + "\n");
    for (const auto& anchor : report.anchors)
        text.append("anchor root " + hex_number(anchor.root, 16) + ", asset " + hex_number(anchor.asset, 16) + ", domain " + std::to_string(anchor.domain) + "\n");
    text.append("anchor domains:");
    for (std::size_t index = 0; index < report.domains.size(); ++index)
        text.append(" " + std::to_string(report.domains[index]) + "@" + hex_number(report.domain_owners[index], 16));
    text.append("\nscope note: " + (report.scope_error.empty() ? "none" : report.scope_error) + "\n");
    for (const auto& root : report.roots) text.append("loaded root " + root + "\n");
    for (const auto& candidate : report.result.candidates) {
        text.append("record " + candidate.name + ", asset " + hex_number(candidate.asset, 16) + ", domain " +
            std::to_string(candidate.domain) + ", type " + hex_number(candidate.type, 16) + ", schema " +
            hex_number(candidate.schema, 8) + ", kind " + std::to_string(candidate.kind) + ", size " +
            std::to_string(candidate.size) + ", labels " + hex_number(candidate.label_mask, 2) + ", compatible " +
            (candidate.accepted ? "yes" : "no") + "\npath " + candidate.path + "\n");
    }
    const auto& count = report.result.counters;
    text.append("graph nodes " + std::to_string(count.nodes) + ", described " + std::to_string(count.described) +
        ", cycles " + std::to_string(count.cycles) + ", foreign scope exclusions " + std::to_string(count.foreign_nodes) +
        ", unreadable " + std::to_string(count.unreadable_nodes) + ", schema mismatches " + std::to_string(count.schema_mismatches) + "\n");
    text.append("superclass edges " + std::to_string(count.superclass_edges) + ", lineage rejections " +
        std::to_string(count.lineage_rejections) + "\n");
    text.append("limits: depth=" + std::to_string(limits.depth) + ", nodes=" + std::to_string(limits.nodes) +
        ", fields=" + std::to_string(limits.fields) + ", array_count=" + std::to_string(limits.array_count) +
        ", array_entries=" + std::to_string(limits.array_entries) + ", domains=" + std::to_string(limits.parent_domains) +
        ", candidates=" + std::to_string(limits.candidates) + ", path=" + std::to_string(limits.path) +
        ", output=" + std::to_string(limits.output) + ", inheritance=" + std::to_string(limits.inheritance) + "\n");
    text.append("registry shape limits: root_records=131072, type_entries=65536, HUD_items=16, HUD_anchors=16\n");
    const auto& hit = report.result.limits;
    text.append("graph limits hit: nodes=" + std::to_string(hit.nodes) + ", depth=" + std::to_string(hit.depth) +
        ", fields=" + std::to_string(hit.fields) + ", array_count=" + std::to_string(hit.array_count) +
        ", array_entries=" + std::to_string(hit.array_entries) + ", path=" + std::to_string(hit.path) +
        ", candidates=" + std::to_string(hit.candidates) + ", time=" + std::to_string(hit.time) +
        ", inheritance=" + std::to_string(hit.inheritance) + "\n");
    const bool truncated = report.scope_truncated || report.result.truncated || text.truncated();
    const bool unreadable = report.scope_unreadable || report.result.unreadable;
    std::string out = text.str();
    out += "coverage: ";
    out += !truncated && !unreadable && !report.result.clock_invalid && report.scope_error.empty() ? "complete within stated scope" : "incomplete";
    out += "; truncated=" + std::to_string(truncated) + "; unreadable=" + std::to_string(unreadable) +
        "; clock_invalid=" + std::to_string(report.result.clock_invalid) + "\n";
    out += "No model was created, loaded, copied, published, or dispatched. A missing candidate is not evidence of absence outside this scope.\n";
    return out;
}

struct Walker {
    const Context& context;
    std::string out;
    std::set<std::pair<Address, Address>> visited;
    std::set<Handle> models;
    unsigned nodes{};

    void indent(unsigned depth) { out.append(std::size_t{depth} * 2 + 2, ' '); }
    void describe(Address type) {
        out += " <" + hex_number(schema_of(type), 8) + " k" + std::to_string(kind(type)) + ' ' +
            std::to_string(size(type)) + '>';
    }
    void bytes(Address value, unsigned length) {
        out += " = ";
        for (unsigned i = 0; i < std::min(length, 32U); ++i)
            out += hex_number(read<std::uint8_t>(value + i), 2).substr(2);
    }
    // An asset reference is one pointer. The referenced header carries its real
    // type at +8; named records keep their name at +0x28 and their typed data
    // at +0x20, other assets (widgets, styles, textures) at +0x18.
    void reference(Address value, unsigned depth) {
        const auto asset = read<Address>(value);
        if (!asset) { out += " = null\n"; return; }
        const auto actual = read<Address>(asset + 8);
        if (!actual || kind(actual) != kind_reference) { out += " = " + hex_number(asset, 16) + "\n"; return; }
        if (schema_of(actual) == record_schema) {
            out += " = record " + string(read<Address>(asset + 0x28), 256) + '\n';
            const auto type = read<Address>(asset + 0x18), data = read<Address>(asset + 0x20);
            if (!type || !data || depth >= max_depth) return;
            indent(depth + 1);
            out += "(record data)";
            describe(type);
            out += '\n';
            walk(type, data, depth + 2);
            return;
        }
        out += " = asset " + string(read<Address>(asset + 0x18), 256) + '\n';
    }
    void handle(Address value, unsigned depth) {
        const auto id = read<Handle>(value);
        out += " = " + hex_number(id, 16) + '\n';
        if (!id || depth >= max_depth || !models.insert(id).second) return;
        const auto type = context.type_of(id);
        if (!type) return;
        const auto data = game::native_data().models.value(context.manager, id, 0, 0);
        if (!data) return;
        indent(depth + 1);
        out += "(model) -> handle " + hex_number(id, 16);
        describe(type);
        out += '\n';
        walk(type, data, depth + 2);
    }
    void walk(Address type, Address value, unsigned depth) {
        if (!type || !value || depth > max_depth || ++nodes > max_nodes) return;
        if (!visited.emplace(type, value).second) return;
        try {
            const auto meta = read<Address>(type);
            switch (kind(type)) {
            case kind_structure: {
                const auto count = read<std::uint16_t>(meta + 0x2a);
                if (count > 128) return;
                const auto fields = read<Address>(meta + 0x60);
                for (unsigned i = 0; i < count; ++i) {
                    const auto entry = fields + i * 24;
                    const auto field_type = read<Address>(entry + 16);
                    const auto offset = read<std::uint16_t>(entry + 8);
                    if (!field_type) continue;
                    indent(depth);
                    out += hex_number(read<std::uint32_t>(entry), 8) + '@' + hex_number(offset, 4);
                    describe(field_type);
                    leaf(field_type, value + offset, depth);
                }
                return;
            }
            case kind_array: {
                const auto at = read<Address>(value);
                const auto count = at ? read<std::uint32_t>(at - 4) & 0x7fffffffU : 0;
                const auto element = read<Address>(meta + 0x30);
                const auto stride = element ? size(element) : 0;
                out += " [" + std::to_string(count) + "]\n";
                if (!at || !stride || stride > 8192 || count > 4096) return;
                for (unsigned i = 0; i < std::min(count, max_elements); ++i) {
                    indent(depth + 1);
                    out += '[' + std::to_string(i) + ']';
                    describe(element);
                    leaf(element, at + std::size_t{stride} * i, depth + 1);
                }
                return;
            }
            default: return;
            }
        } catch (const std::exception&) { /* Unloaded optional branches are expected. */ }
    }
    // Prints one value in place, then recurses when it has structure.
    void leaf(Address type, Address value, unsigned depth) {
        try {
            switch (kind(type)) {
            case kind_structure: out += '\n'; walk(type, value, depth + 1); return;
            case kind_reference: reference(value, depth); return;
            case kind_array: walk(type, value, depth); return;
            case kind_text: out += " = \"" + string(read<Address>(value), 256) + "\"\n"; return;
            case kind_handle: handle(value, depth); return;
            default: bytes(value, size(type)); out += '\n'; return;
            }
        } catch (const std::exception&) { out += " = <unreadable>\n"; }
    }
};

std::filesystem::path dump_path(const std::string& what, std::uint64_t tick) {
    std::array<wchar_t, 32768> module{};
    if (!GetModuleFileNameW(nullptr, module.data(), static_cast<DWORD>(module.size()))) return {};
    std::wstring tag;
    for (const auto c : what) tag += (c >= '0' && c <= 'z') ? static_cast<wchar_t>(c) : L'-';
    return logging::log_directory(std::filesystem::path(module.data()).parent_path()) /
        (L"ui-dump-" + tag + L'-' + std::to_wstring(tick) + L".txt");
}
} // namespace

std::string request_ui_dump(std::string_view what, unsigned delay_seconds) {
    std::lock_guard lock(request_mutex);
    request_what = what.empty() ? "all" : std::string(what);
    const auto delay = std::min(delay_seconds, 600U);
    request_due.store(GetTickCount64() + delay * 1000ULL, std::memory_order_relaxed);
    request_pending.store(true, std::memory_order_release);
    return "UI dump queued (" + request_what + ")" +
        (delay ? ", firing in " + std::to_string(delay) + "s" : "") +
        ". The file lands in the game's logs folder.";
}

void run_pending_ui_dump(std::uintptr_t base) noexcept {
    if (!request_pending.load(std::memory_order_acquire)) return;
    if (GetTickCount64() < request_due.load(std::memory_order_relaxed)) return;
    std::string what;
    {
        std::lock_guard lock(request_mutex);
        if (!request_pending.exchange(false, std::memory_order_acq_rel)) return;
        what = request_what;
    }
    try {
        const auto ui = read<Address>(base + addr::engine::ui_manager);
        const auto manager = ui ? read<Address>(ui + 0x140) : 0;
        if (!manager || !game::native_data().models.value) {
            logging::write(logging::Level::warning, logging::Channel::ui,
                "UI dump: the native model manager is not available yet.");
            return;
        }
        const Context context(base, manager);
        if (what == "score-rows") {
            ScoreRowsProbe report;
            {
                game::ModelWriteLock lock(manager);
                report = inspect_score_rows(context);
            }
            const auto text = score_rows_text(report);
            const auto path = dump_path(what, GetTickCount64());
            require(text.size() <= probe::Limits{}.output, "UI asset probe output exceeds its limit.");
            // A repeated tick must not overwrite a previous inspection. Keep a
            // partial new file too, so an I/O failure still has inspectable evidence.
            const auto file = CreateFileW(path.c_str(), GENERIC_WRITE, FILE_SHARE_READ, nullptr,
                CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
            if (file == INVALID_HANDLE_VALUE) throw std::runtime_error("UI asset probe report could not be created exclusively: " + path_utf8(path));
            DWORD written{};
            const bool complete = WriteFile(file, text.data(), static_cast<DWORD>(text.size()), &written, nullptr) && written == text.size();
            const bool closed = CloseHandle(file) != 0;
            if (!complete || !closed) throw std::runtime_error("UI asset probe report write was incomplete; new file preserved: " + path_utf8(path));
            logging::log(logging::Level::info, logging::Channel::ui,
                "UI dump: current HUD row asset inspection written to {}.", path_utf8(path));
            return;
        }
        // "asset:<name>": a loaded data asset by name, from whichever asset domain holds it.
        if (what.starts_with("asset:")) {
            const auto name = what.substr(6);
            const auto find = game::native_data().find_asset;
            std::string text;
            for (std::uint16_t domain = 0; domain < 0xbbf && find; ++domain) {
                if (!read<Address>(base + addr::engine::domain_owners + domain * 8ULL)) continue;
                const auto asset = find(domain, name.c_str());
                if (!asset) continue;
                const auto type = read<Address>(asset + 8);
                Walker walker{context};
                walker.out = "asset " + name + " in domain " + std::to_string(domain) + " at " + hex_number(asset, 16) +
                             " type <" + hex_number(type ? schema_of(type) : 0, 8) + " k" + std::to_string(type ? kind(type) : 0) +
                             " " + std::to_string(type ? size(type) : 0) + ">\n";
                Address words[12]{};
                memory::read_bytes(asset, words, sizeof(words));
                walker.out += "header:";
                for (const auto word : words) walker.out += ' ' + hex_number(word, 16);
                walker.out += '\n';
                // Each header word that points at another object: its first words, to find the data.
                for (unsigned index = 0; index < 12; ++index) {
                    Address inner[6]{};
                    if (!words[index] || !memory::read_bytes(words[index], inner, sizeof(inner))) continue;
                    walker.out += "  +" + hex_number(index * 8, 2) + " ->";
                    for (const auto word : inner) walker.out += ' ' + hex_number(word, 16);
                    walker.out += '\n';
                }
                // A record keeps its real type at +0x18 and its data at +0x20.
                try {
                    const auto data_type = words[3], data = words[4];
                    if (data_type && data) {
                        walker.out += "data <" + hex_number(schema_of(data_type), 8) + " k" + std::to_string(kind(data_type)) + " " +
                                      std::to_string(size(data_type)) + ">\n";
                        walker.walk(data_type, data, 1);
                    }
                } catch (const std::exception &error) {
                    walker.out += std::string("data walk failed: ") + error.what() + '\n';
                }
                text += walker.out;
                break;
            }
            if (text.empty()) text = "asset " + name + " is not loaded in any domain\n";
            const auto path = dump_path("asset", GetTickCount64());
            std::ofstream(path, std::ios::trunc) << text;
            logging::log(logging::Level::info, logging::Channel::ui, "UI dump: asset {} written to {}.", name, path_utf8(path));
            return;
        }
        std::uint32_t only_schema{};
        if (what.size() > 2 && what[0] == '0' && (what[1] == 'x' || what[1] == 'X'))
            only_schema = static_cast<std::uint32_t>(std::stoul(what.substr(2), nullptr, 16));
        const auto filter = only_schema || what == "all" || what == "roots" ? std::string{} : what;
        std::string text;
        unsigned roots{}, written{};
        {
            game::ModelWriteLock lock(manager);
            for (const auto& root : context.roots()) {
                ++roots;
                const auto schema = schema_of(root.model.type);
                if (only_schema && schema != only_schema) continue;
                std::string header = "root " + hex_number(root.model.handle, 16) + " <" + hex_number(schema, 8) + ' ' +
                    std::to_string(size(root.model.type)) + ">\n";
                if (what == "roots") { text += header; ++written; continue; }
                Walker walker{context};
                walker.walk(root.model.type, root.value, 0);
                if (!filter.empty() && walker.out.find(filter) == std::string::npos) continue;
                text += header + walker.out;
                ++written;
            }
        }
        const auto path = dump_path(what, GetTickCount64());
        std::ofstream out(path, std::ios::trunc);
        out << "roots " << roots << ", written " << written << ", filter " << (what.empty() ? "all" : what) << "\n"
            << text;
        logging::log(logging::Level::info, logging::Channel::ui,
            "UI dump: {} of {} roots written to {}.", written, roots, path_utf8(path));
    } catch (const std::exception& error) {
        logging::log(logging::Level::warning, logging::Channel::ui, "UI dump failed: {}.", error.what());
    }
}
} // namespace dingosdk::multiplayer
