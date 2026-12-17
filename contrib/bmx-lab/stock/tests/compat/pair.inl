namespace {
void expect(bool condition, const std::string& reason) {
    if (!condition) throw std::runtime_error(reason);
}
constexpr std::string_view level = "Win32/levels/game/dingolevel_root/dingolevel_root.toc";

Bundle root_bundle(Audit& audit, int index) {
    const auto toc = fb::read_toc(read_file(audit.layer(index) / level));
    fb::verify_toc(toc);
    const auto found = std::ranges::find_if(toc.bundles, [](const auto& bundle) {
        return ascii_lower(bundle.name) == "win32/levels/game/dingolevel_root/dingolevel_root";
    });
    expect(found != toc.bundles.end(), "root bundle missing");
    auto result = audit.read_bundle(index, *found);
    expect(result.listing.has_value() && result.assets.size() == result.at.size(), "unreadable or duplicate root assets");
    return result;
}

template<class T> T number(const Bytes& bytes, std::size_t offset) {
    T value{};
    expect(offset <= bytes.size() && bytes.size() - offset >= sizeof(T), "truncated shader data");
    std::memcpy(&value, bytes.data() + offset, sizeof(T));
    return value;
}

using Rows = std::map<std::uint64_t, Bytes>;
Rows rows(const Bytes& bytes, const fb::BundleAsset& asset) {
    std::size_t at{};
    const bool programs = asset.resourceType == fb::shader::programLookupType;
    if (programs) {
        const auto& meta = asset.resourceMeta;
        at = std::size_t{number<std::uint32_t>(meta, 0)} + number<std::uint32_t>(meta, 4);
        expect(at + number<std::uint32_t>(meta, 8) == bytes.size(), "unexpected program table size");
    }
    const std::size_t count = programs ? number<std::uint32_t>(bytes, at) : bytes.size() / 16;
    if (programs) at += 4;
    Rows result;
    for (std::size_t i = 0; i < count; ++i) {
        const auto key = number<std::uint64_t>(bytes, at);
        const std::size_t length = programs ? 12 + 4ULL * number<std::uint32_t>(bytes, at + 8) : 16;
        expect(length <= bytes.size() - at, "truncated shader row");
        expect(result.emplace(key, Bytes(bytes.data() + at, bytes.data() + at + length)).second, "duplicate shader key");
        at += length;
    }
    expect(at == bytes.size(), "partial shader row");
    return result;
}

const Entry& same(const Bundle& bundle, const Entry& ref) {
    const auto found = bundle.at.find(key_of(*ref.asset));
    expect(found != bundle.at.end(), "missing " + name_of(*ref.asset));
    return bundle.assets.at(found->second);
}

void check_materials(Audit& audit, const Bundle& base, const Bundle& merged, const std::array<Bundle, 2>& mods_in_order) {
    std::set<std::uint64_t> keys;
    unsigned tables{};
    for (const auto& entry : merged.assets) {
        const auto& asset = *entry.asset;
        if (asset.kind != fb::AssetKind::resource ||
            (asset.resourceType != fb::shader::programLookupType && asset.resourceType != fb::shader::textureLookupType)) continue;
        const auto get_rows = [&](int source, const Bundle& bundle) {
            const auto& copy = same(bundle, entry);
            return rows(audit.payload(audit.place(source, copy.file)), *copy.asset);
        };
        auto expected = get_rows(0, base);
        const auto stock_count = expected.size();
        std::set<std::uint64_t> added;
        for (int index = 0; index < 2; ++index) {
            const auto inputs = get_rows(2 + index, mods_in_order[index]);
            std::size_t fresh{};
            for (const auto& [key, row] : inputs) {
                if (expected.contains(key)) {
                    expect(expected.at(key) == row && !added.contains(key), "conflicting material key");
                } else {
                    expected.emplace(key, row);
                    added.insert(key);
                    ++fresh;
                }
            }
            expect(fresh == 5, "expected five private rows from each mod");
        }
        expect(expected == get_rows(1, merged), "shader rows lost or changed in " + asset.name);
        if (tables == 0) keys = added;
        else expect(keys == added, "the two shader tables reference different materials");
        std::cout << "PASS " << asset.name << " stock=" << stock_count << " private=" << added.size()
                  << " all material rows preserved\n";
        ++tables;
    }
    expect(tables == 2, "expected two lookup tables");
}

void check_private(Audit& audit, const Bundle& merged, const std::array<Bundle, 2>& mods_in_order) {
    std::set<std::string> names;
    std::set<fb::Guid> files;
    std::set<std::uint64_t> resources;
    for (int index = 0; index < 2; ++index) {
        const auto& mod = audit.catalog.mods.at(index);
        const bool bike = mod.name == "BMX";
        const std::string prefix = bike ? "reskate/bmx/" : "reskate/drone/";
        std::size_t meshes{}, chunks{}, depots{}, textures{}, documents{}, databases{};
        for (const auto& entry : mods_in_order[index].assets) {
            if (!entry.file.location.patch) continue;
            const auto& asset = *entry.asset;
            if (asset.kind == fb::AssetKind::resource &&
               (asset.resourceType == fb::shader::programLookupType || asset.resourceType == fb::shader::textureLookupType)) continue;
            const auto& target = same(merged, entry);
            const auto source = audit.payload(audit.place(2 + index, entry.file));
            const auto dest = audit.payload(audit.place(1, target.file));
            const auto what = name_of(asset);
            expect(source == dest, "asset bytes changed: " + what);
            expect(names.insert(key_of(asset)).second, "shared private asset: " + what);
            if (asset.kind == fb::AssetKind::ebx) {
                const auto doc = fb::ebx::read_document(dest);
                expect(files.insert(doc.fileGuid).second, "duplicate EBX GUID: " + what);
                if (doc.rootType == "MeshVariationDatabase") ++databases;
                ++documents;
            } else if (asset.kind == fb::AssetKind::resource) {
                expect(resources.insert(asset.resourceId).second && asset.resourceId == target.asset->resourceId &&
                       asset.resourceMeta == target.asset->resourceMeta, "resource identity changed: " + what);
                if (asset.resourceType == 0x49b156d4) {
                    expect(asset.name.starts_with(prefix), "wrong namespace: " + what);
                    std::cout << "PASS mesh " << asset.name << '\n';
                    ++meshes;
                } else if (asset.resourceType == 0x73312045) ++depots;
                else if (asset.resourceType == 0x6bde20ba) ++textures;
            } else ++chunks;
        }
        std::cout << mod.name << " verified unchanged EBX=" << documents << " mesh=" << meshes
                  << " textures=" << textures << " depots=" << depots << " variation databases=" << databases
                  << " chunks=" << chunks << '\n';
        expect(meshes == (bike ? 8u : 1u) && textures == (bike ? 3u : 15u) && depots == 1 && databases == 1 &&
               chunks == meshes + textures, "unexpected native asset counts");
    }
}
} // namespace

int main(int argc, char** argv) try {
    expect(argc == 4, "usage: bmx_fpv_check GAME TEST_MODS FIRST");
    Audit audit;
    audit.root = fs::canonical(argv[1]);
    audit.base = audit.root / "Data";
    auto& catalog = audit.catalog;
    catalog.data_root = audit.root;
    catalog.root = fs::canonical(argv[2]);
    expect(catalog.root.filename() == "Mods" &&
           catalog.root.parent_path().filename().string().starts_with("pair-") &&
           catalog.root.parent_path().parent_path() == fs::canonical(fs::current_path()) &&
           !fs::exists(catalog.root / mods::generated_folder), "expected a fresh test folder");
    catalog.present = true;
    for (const std::string mod : {"BMX", "FPV"}) {
        catalog.mods.push_back(mods::describe_mod(catalog.root / mod, mod, catalog.notes));
        expect(catalog.mods.back().provides_layout, "mod has no layout");
    }
    if (std::string(argv[3]) == "FPV") std::ranges::reverse(catalog.mods);
    mods::MergeOptions options;
    options.conflicts_first = true;
    const auto report = mods::merge_mods(catalog, {}, options);
    for (const auto& note : report.notes) std::cout << note << '\n';
    for (const auto& row : report.conflicts) std::cout << "CONFLICT " << row.kept << " vs " << row.lost << " " << row.asset << '\n';
    for (const auto& [mod, problems] : report.problems)
        for (const auto& problem : problems) std::cout << mod << " " << problem << '\n';
    expect(report.built && report.conflicts.empty() && !report.stopped_for_conflicts && report.issue.empty()
           && report.problems.empty() && !report.reused, "merge failed: " + report.issue);
    audit.out = catalog.root / mods::generated_folder;
    audit.mergedLayout = vfs::read_layout(audit.out / "layout.toc");
    audit.store = std::make_unique<CasStore>(audit.base, audit.out, audit.mergedLayout.root);
    const auto base = root_bundle(audit, 0);
    const auto merged = root_bundle(audit, 1);
    const std::array<Bundle, 2> inputs{root_bundle(audit, 2), root_bundle(audit, 3)};
    check_private(audit, merged, inputs);
    check_materials(audit, base, merged, inputs);
    const auto records = Audit::records_of(merged);
    expect(records.has_value(), "unreadable chunk records");
    const auto order = audit.texture_records(1, merged, *records);
    expect(order.misplaced == 0 && order.mips == 0 && order.textures >= 18, "bad texture metadata: " + order.example);
    std::cout << "PASS chunk records " << order.textures << " textures\n";
    return 0;
} catch (const std::exception& error) {
    std::cerr << "FAIL " << error.what() << '\n';
    return 1;
}
