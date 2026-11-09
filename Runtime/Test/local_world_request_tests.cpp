// The actual submit_local implementation over executable thunks and a pure
// session ledger. No game image, native body, session or loader is executed.
#include "Extension/Multiplayer/Session/local_physics_session.h"
#include "Runtime/level_requests.cpp"
#include <cstdlib>
#include <cstring>
#include <iostream>

namespace local_request_fixture {
namespace session = dingosdk::owned_body_session;
namespace rt = dingosdk::addr::runtime;
namespace engine = dingosdk::addr::engine;
using Request = dingosdk::runtime::LoadRequest;

[[noreturn]] void fail(const char* message) noexcept {
    std::fprintf(stderr, "FAIL local world request: %s\n", message);
    std::abort();
}
void require(bool value, const char* message) noexcept { if (!value) fail(message); }

struct NativeIdentity {
    std::uintptr_t client{}, game_world{}, physics_world{};
    bool operator==(const NativeIdentity&) const = default;
};
enum class Stage { idle, initialized, assigning, prepared, fenced, invoked, destroyed };
struct Fixture {
    session::Ledger ledger;
    session::Snapshot admitted;
    NativeIdentity identity, admitted_identity, replacement_identity;
    Request request;
    std::array<std::string, 4> assigned;
    void* description{};
    Stage stage{Stage::idle};
    unsigned assignments{}, fences{}, invocations{}, destructions{};
    std::uint8_t flag{};
    bool active{};
} fixture;

void* description_init(void* description) {
    auto& f = fixture;
    require(f.stage == Stage::idle && !f.description, "unexpected description constructor");
    require(f.ledger.current == f.admitted, "world fence changed before request construction");
    f.description = description;
    std::memset(description, 0, 0x30);
    f.stage = Stage::initialized;
    return description;
}
void description_destroy(void* description) {
    auto& f = fixture;
    require(f.stage == Stage::invoked && description == f.description, "description destroyed out of order");
    f.description = nullptr;
    ++f.destructions;
    f.stage = Stage::destroyed;
}
void string_assign(void* destination, const char* text, std::uint32_t length) {
    auto& f = fixture;
    require((f.stage == Stage::initialized || f.stage == Stage::assigning) && f.assignments < 4,
        "unexpected description string assignment");
    constexpr std::array<std::uintptr_t, 4> offsets{0x10, 8, 0x20, 0x18};
    require(reinterpret_cast<std::uintptr_t>(destination) ==
        reinterpret_cast<std::uintptr_t>(f.description) + offsets[f.assignments], "description string slot changed");
    require(f.ledger.current == f.admitted, "world fence changed during request construction");
    f.assigned[f.assignments++].assign(text, length);
    f.stage = Stage::assigning;
}
void local_request(std::uintptr_t client, const void* description, const void* extra, std::uint32_t flags) {
    auto& f = fixture;
    require(f.stage == Stage::fenced && f.fences == 1, "native request entered without its immediate world fence");
    require(client == f.admitted_identity.client && description == f.description && !extra && flags == 0,
        "native request ABI arguments changed");
    require(static_cast<const unsigned char*>(description)[0x2c] == f.flag, "selected level flag was not preserved");
    require(!f.ledger.current.ready && f.ledger.current.native_revision == f.admitted.native_revision + 1,
        "native request saw reusable world authority");
    require(f.identity == f.admitted_identity, "native identity changed before request entry");
    ++f.invocations;

    // A complete synchronous A-B-A can return every observable native address
    // and all ready session facts to their prior values before the caller reads.
    f.identity = f.replacement_identity;
    require(f.identity != f.admitted_identity, "constructed native world did not change during ABA");
    f.identity = f.admitted_identity;
    f.ledger.publish(f.admitted);
    require(f.identity == f.admitted_identity && session::qualified(f.ledger.current, f.active),
        "constructed ABA did not restore identical ready native facts");
    auto facts_without_fences = f.ledger.current;
    facts_without_fences.revision = f.admitted.revision;
    facts_without_fences.native_revision = f.admitted.native_revision;
    require(facts_without_fences == f.admitted, "constructed ABA changed a non-fence session fact");
    require(!session::same(f.admitted, f.ledger.current, f.active), "complete world ABA revived pre-request authority");
    f.stage = Stage::invoked;
}

class Image {
    void* storage_{};
    std::size_t page_{};
public:
    Image() {
        static_assert(sizeof(std::uintptr_t) == 8, "constructed image uses the supported x64 ABI");
        SYSTEM_INFO information{};
        GetSystemInfo(&information);
        page_ = information.dwPageSize;
        require(page_ && (page_ & (page_ - 1)) == 0, "unsupported page size");
        static_assert(rt::level_description_init > rt::level_description_destroy &&
            rt::level_description_init > rt::local_level_request && rt::level_description_init > engine::string_assign);
        const auto bytes = (rt::level_description_init + page_) & ~(page_ - 1);
        storage_ = VirtualAlloc(nullptr, bytes, MEM_RESERVE, PAGE_NOACCESS);
        require(storage_ != nullptr, "could not reserve constructed image");
        thunk(rt::level_description_init, &description_init);
        thunk(rt::level_description_destroy, &description_destroy);
        thunk(engine::string_assign, &string_assign);
        thunk(rt::local_level_request, &local_request);
    }
    ~Image() { if (storage_) (void)VirtualFree(storage_, 0, MEM_RELEASE); }
    Image(const Image&) = delete;
    Image& operator=(const Image&) = delete;
    std::uintptr_t base() const noexcept { return reinterpret_cast<std::uintptr_t>(storage_); }
private:
    template<class Function> void thunk(std::uintptr_t offset, Function target) {
        // x64 mov rax, destination; jmp rax preserves all four ABI arguments and
        // the original return address. Only four pages of the reservation commit.
        std::array<unsigned char, 12> code{0x48, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xe0};
        const auto destination = reinterpret_cast<std::uintptr_t>(target);
        std::memcpy(code.data() + 2, &destination, sizeof(destination));
        auto* page = reinterpret_cast<void*>(base() + (offset & ~(page_ - 1)));
        require(VirtualAlloc(page, page_, MEM_COMMIT, PAGE_READWRITE) == page, "could not commit thunk page");
        auto* entry = reinterpret_cast<void*>(base() + offset);
        std::memcpy(entry, code.data(), code.size());
        DWORD previous{};
        require(VirtualProtect(page, page_, PAGE_EXECUTE_READ, &previous) != 0, "could not protect thunk page");
        require(FlushInstructionCache(GetCurrentProcess(), entry, code.size()) != 0, "could not flush thunk code");
    }
};

void run(const Image& image, bool active, std::uint8_t flag, Request request) {
    auto& f = fixture;
    f = {};
    std::array<std::uintptr_t, 5> identities{};
    f.identity = {reinterpret_cast<std::uintptr_t>(&identities[0]), reinterpret_cast<std::uintptr_t>(&identities[1]),
        reinterpret_cast<std::uintptr_t>(&identities[2])};
    f.admitted_identity = f.identity;
    f.replacement_identity = {f.identity.client, reinterpret_cast<std::uintptr_t>(&identities[3]),
        reinterpret_cast<std::uintptr_t>(&identities[4])};
    f.active = active;
    if (active) f.ledger.publish({true, true, true, 0, 41, 53, 67, f.identity.client});
    f.admitted = f.ledger.current;
    f.flag = flag;
    f.request = std::move(request);
    require(session::qualified(f.admitted, active), "initial admission is not qualified");
    dingosdk::runtime::detail::submit_local(image.base(), f.identity.client, f.request, flag);
    require(f.stage == Stage::destroyed && !f.description && f.assignments == 4 && f.fences == 1 &&
        f.invocations == 1 && f.destructions == 1, "local request was omitted, duplicated or retained its description");
    require(f.identity == f.admitted_identity && f.ledger.current.native_revision == f.admitted.native_revision + 1 &&
        !session::same(f.admitted, f.ledger.current, active), "returning to the same world removed its fence");
}
} // namespace local_request_fixture

namespace dingosdk::loading_screen {
void prepare(std::uintptr_t client, std::string_view root, std::string_view detached) noexcept {
    auto& f = local_request_fixture::fixture;
    using local_request_fixture::require;
    require(f.stage == local_request_fixture::Stage::assigning && f.assignments == 4,
        "loading preparation did not follow complete description construction");
    require(client == f.identity.client && root == f.request.asset && detached == f.request.lm_level,
        "loading preparation lost its local destination");
    require(f.assigned[0] == f.request.asset && f.assigned[1] == f.request.start &&
        f.assigned[2] == f.request.lm_level && f.assigned[3] == f.request.lm_start, "native request strings changed");
    require(f.ledger.current == f.admitted, "world fence ran before loading preparation");
    f.stage = local_request_fixture::Stage::prepared;
}
}
namespace dingosdk::multiplayer {
void note_local_physics_world_loss() noexcept {
    auto& f = local_request_fixture::fixture;
    using local_request_fixture::require;
    require(f.stage == local_request_fixture::Stage::prepared && f.ledger.current == f.admitted,
        "world fence did not run immediately before native submission");
    f.ledger.invalidate_world();
    require(f.ledger.current.native_revision == f.admitted.native_revision + 1 && !f.ledger.current.ready,
        "world loss did not advance the pure native fence");
    ++f.fences;
    f.stage = local_request_fixture::Stage::fenced;
}
// The included translation unit also defines queue/catalog paths. Keep their
// link leaves explicit and fatal: this fixture may execute only submit_local,
// never a real session provider, runtime singleton or request scheduler.
bool queue_command(std::string_view, std::string_view, std::string_view) {
    local_request_fixture::fail("unexpected multiplayer queue_command reached");
}
MultiplayerModel model() {
    local_request_fixture::fail("unexpected multiplayer model reached");
}
std::uint64_t map_hash(std::string_view) noexcept {
    local_request_fixture::fail("unexpected multiplayer map_hash reached");
}
bool valid_map_destination(std::string_view) noexcept {
    local_request_fixture::fail("unexpected multiplayer map validation reached");
}
}
namespace dingosdk::runtime::detail {
Runtime& runtime() {
    local_request_fixture::fail("unexpected runtime singleton reached");
}
RequestContext request_context(const Runtime&) {
    local_request_fixture::fail("unexpected runtime request context reached");
}
void record(const std::string&) {
    local_request_fixture::fail("unexpected runtime record reached");
}
void activity_line(ConsoleSource, std::string_view, ConsoleSeverity) {
    local_request_fixture::fail("unexpected runtime activity line reached");
}
bool equals(std::string, std::string) {
    local_request_fixture::fail("unexpected runtime catalog comparison reached");
}
}

int main() {
    using namespace local_request_fixture;
    const Image image;
    for (const bool active : {false, true}) {
        run(image, active, 0, {"Levels/Test/Root", "", "", ""});
        run(image, active, 1, {"Levels/Test/Root", "root-start", "Levels/Test/Detached", "detached-start"});
        // An unexpected selected flag may make the game refuse the load; that
        // cannot justify preserving old native-world authority before the call.
        run(image, active, 0xff, {"Levels/Test/Root", "", "Levels/Test/Detached", ""});
    }
    std::cout << "Local world request: 6 constructed actual-submit cases; no game loader executed\n";
}
