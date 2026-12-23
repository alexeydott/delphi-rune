/* Independent clean-SDK C11 consumer. Compile the shipped rune_loader.c,
   not a curated source copy from a workstation checkout. */
#ifndef _WIN32
#define _GNU_SOURCE 1
#endif
#include "rune_loader.h"
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>
#define TXT(x) L##x
#define CMP wcscmp
#else
#include <dlfcn.h>
#define TXT(x) x
#define CMP strcmp
#endif

_Static_assert(sizeof(void *) == 8, "SDK assumes an x64 consumer");
_Static_assert(sizeof(int32_t) == 4 && sizeof(uint32_t) == 4, "wire widths");
_Static_assert(sizeof(size_t) == 8, "binary input span uses size_t");
_Static_assert(sizeof(RuneAnimationInfo) == 16 &&
    offsetof(RuneAnimationInfo, remaining_ms) == 12, "native C layout");

typedef int32_t (RUNE_BRIDGE_CALL *CountFn)(void);

static void need(int ok, const char *why) {
    if (!ok) {
        (void)fprintf(stderr, "external C11: %s\n", why);
        exit(1);
    }
}

static void stamp(const RuneLibrary *lib) {
    static const uint8_t expected[] = RUNE_BRIDGE_CONTRACT_BYTES;
    const uint32_t sizes[] = {0, 1, 31, 32, 63};
    size_t i;
    need(sizeof(expected) == 32, "shipped marker format");
    need(lib->rune_bridge_sdk_contract_v1(NULL, 64) == -1, "null marker contract");
    for (i = 0; i < sizeof(sizes) / sizeof(*sizes); i++) {
        uint8_t got[79], want[79];
        const uint32_t cap = sizes[i];
        memset(got, 0xD6, sizeof(got));
        memset(want, 0xD6, sizeof(want));
        if (cap >= 32) memcpy(want + 5, expected, 32);
        need(lib->rune_bridge_sdk_contract_v1(got + 5, cap) == (cap < 32 ? -8 : 0),
             "wrong marker code for capacity");
        need(memcmp(got, want, sizeof(got)) == 0, "marker mutated caller boundary");
    }
}

typedef struct Owner {
    const RuneLibrary *api;
    RuneHost *host;
    unsigned calls;
    int32_t echoed_status;
    char copied_id[64];
    char copied_kind[64];
    char copied_payload[128];
} Owner;

static void RUNE_BRIDGE_CALL event(void *data, const char *name,
                                  const char *kind, const char *body) {
    Owner *sink = (Owner *)data;
    if (sink == NULL || name == NULL || kind == NULL || body == NULL) return;
    sink->calls++;
    (void)snprintf(sink->copied_id, sizeof(sink->copied_id), "%s", name);
    (void)snprintf(sink->copied_kind, sizeof(sink->copied_kind), "%s", kind);
    (void)snprintf(sink->copied_payload, sizeof(sink->copied_payload), "%s", body);
    /* Copy borrowed payload first. A synchronous programmatic action has the
       same legal owner reentry as a Rune-window callback. */
    sink->echoed_status = sink->api->rune_bridge_push_text(sink->host, "Caption", "callback readback");
}

static uint64_t field_u64(const char *json, const char *key) {
    const char *p = strstr(json, key);
    char *end = NULL;
    unsigned long long v;
    need(p != NULL, key);
    p = strchr(p, ':');
    need(p != NULL, "JSON field separator");
    v = strtoull(p + 1, &end, 10);
    need(end != p + 1 && v != 0, "missing snapshot authority token");
    return (uint64_t)v;
}

static void state(RuneLibrary *lib, RuneHost *host, char *out, uint32_t cap) {
    uint32_t bytes = 0, got = 0;
    uint8_t small[17], guard[17];
    memset(small, 0xBA, sizeof(small));
    memset(guard, 0xBA, sizeof(guard));
    need(lib->rune_bridge_control_get_v1(host, "Mood", NULL, 0, &bytes) == 0 &&
         2 < bytes && bytes < cap, "bounded public snapshot sizing");
    need(lib->rune_bridge_control_get_v1(host, "Mood", (char *)small + 3, 5, &got) == -8 &&
         got == bytes && memcmp(small, guard, sizeof(small)) == 0, "short output wrote data");
    memset(out, 0xAB, cap);
    need(lib->rune_bridge_control_get_v1(host, "Mood", out, cap, &got) == 0 &&
         got == bytes && out[bytes - 1] == '\0' &&
         (unsigned char)out[bytes] == 0xABu, "output count includes exactly its UTF-8 terminator");
}

static void positive(const RunePathChar *path) {
    RuneLibrary api = {0};
    Owner owner = {0};
    uint64_t ep, rev;
    char message[192], before[2048], current[2048], request[512];
    const char tree[] =
        "{\"name\":\"Form\",\"kind\":\"form\",\"w\":220,\"h\":124,\"children\":["
        "{\"name\":\"Action\",\"kind\":\"button\",\"text\":\"Run SDK proof\",\"x\":6,\"y\":6,\"w\":120,\"h\":26},"
        "{\"name\":\"Caption\",\"kind\":\"label\",\"text\":\"Awaiting\",\"x\":6,\"y\":40,\"w\":180,\"h\":24},"
        "{\"name\":\"Mood\",\"kind\":\"widget\",\"widget\":{\"type\":\"badge\",\"label\":\"Initial\"},"
        "\"x\":6,\"y\":74,\"w\":120,\"h\":28}]}";
    if (!rune_example_open(&api, path, message, sizeof(message))) {
        (void)fprintf(stderr, "shipped C loader refused verified SDK: %s\n", message);
        exit(1);
    }
    stamp(&api);
    owner.api = &api;
    owner.host = api.rune_host_create(event, &owner);
    need(owner.host != NULL, "host allocation");
    need(api.rune_bridge_load_tree(owner.host, tree) == 0, "headless owner loaded real scene");
    state(&api, owner.host, before, (uint32_t)sizeof(before));
    ep = field_u64(before, "\"generation\"");
    rev = field_u64(before, "\"revision\"");
    need(snprintf(request, sizeof(request),
           "{\"generation\":%" PRIu64 ",\"revision\":%" PRIu64
           ",\"set\":{\"label\":\"Ready \xD0\x96 \xF0\x9F\x99\x82\"}}", ep, rev) > 0,
         "patch formatting");
    need(api.rune_bridge_control_patch_v1(owner.host, "Mood", request) == 0 && owner.calls == 0,
         "owner Unicode patch echoed or failed");
    state(&api, owner.host, current, (uint32_t)sizeof(current));
    need(strstr(current, "Ready \xD0\x96 \xF0\x9F\x99\x82") != NULL &&
         field_u64(current, "\"revision\"") == rev + 1, "UTF-8 roundtrip/reset");
    need(api.rune_bridge_control_patch_v1(owner.host, "Mood", request) == 2,
         "stale authority token was accepted");
    need(api.rune_bridge_push_text(owner.host, "Caption", "\xED\xA0\x80") == -2 &&
         owner.calls == 0, "surrogate UTF-8 accepted or echoed");
    state(&api, owner.host, before, (uint32_t)sizeof(before));
    need(strcmp(current, before) == 0, "rejected requests mutated authoritative state");

    need(api.rune_bridge_set_enabled(owner.host, "Action", 0) == 0 && owner.calls == 0,
         "owner disable echoed");
    need(api.rune_bridge_press(owner.host, "Action") != 0 && owner.calls == 0,
         "disabled action called external owner");
    need(api.rune_bridge_set_enabled(owner.host, "Action", 1) == 0 && owner.calls == 0,
         "owner enable echoed");
    need(api.rune_bridge_press(owner.host, "Action") == 0 && owner.calls == 1,
         "actual public action did not reach exactly one owner callback");
    need(strcmp(owner.copied_id, "Action") == 0 && strcmp(owner.copied_kind, "press") == 0 &&
         strcmp(owner.copied_payload, "{}") == 0 && owner.echoed_status == 0,
         "borrowed callback payload/reentrant owner patch");
    need(api.rune_host_destroy(owner.host) == RUNE_BRIDGE_OK, "host destruction did not consume ownership");
    owner.host = NULL;
    rune_example_close(&api);
    need(api.module == NULL && api.rune_host_create == NULL, "close retained the stale table");
    puts("PASS C11 external current SDK: ABI stamp, UTF-8, atomic stale, no echo, one programmatic owner callback, close");
}

static void negative(const RunePathChar *path, const RunePathChar *which) {
    RuneLibrary api = {0};
    CountFn host_calls = NULL;
    char msg[256];
    const char *expected = NULL;
#ifdef _WIN32
    HMODULE hold = LoadLibraryExW(path, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    FARPROC f;
    need(hold != NULL, "synthetic input failed to open in QA");
    f = GetProcAddress(hold, "qa_host_create_calls");
    _Static_assert(sizeof(host_calls) == sizeof(f), "fixture pointer width");
    memcpy(&host_calls, &f, sizeof(f));
#else
    void *hold = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    void *f;
    need(hold != NULL, "synthetic input failed to open in QA");
    f = dlsym(hold, "qa_host_create_calls");
    _Static_assert(sizeof(host_calls) == sizeof(f), "fixture pointer width");
    memcpy(&host_calls, &f, sizeof(f));
#endif
    need(host_calls != NULL && host_calls() == 0, "synthetic host start sentinel");
    if (CMP(which, TXT("missing-marker")) == 0)
        expected = "Missing local SDK export: rune_bridge_sdk_contract_v1";
    if (CMP(which, TXT("wrong-stamp")) == 0 || CMP(which, TXT("bad-marker-status")) == 0)
        expected = "SDK contract mismatch";
    if (CMP(which, TXT("missing-required")) == 0)
        expected = "Missing local SDK export: ";
    need(expected != NULL, "unknown synthetic case");
    need(rune_example_open(&api, path, msg, sizeof(msg)) == 0 &&
         api.module == NULL && api.rune_host_create == NULL, "published an incompatible SDK table");
    need(strstr(msg, expected) == msg && host_calls() == 0,
         "wrong early refusal reason or host creation before handshake");
    printf("PASS early no-host C11 refusal: %s\n", msg);
#ifdef _WIN32
    (void)FreeLibrary(hold);
#else
    (void)dlclose(hold);
#endif
}

#ifdef _WIN32
int wmain(int argc, wchar_t **argv)
#else
int main(int argc, char **argv)
#endif
{
    if (argc == 2) positive(argv[1]);
    else if (argc == 3) negative(argv[1], argv[2]);
    else need(0, "SDK_LIBRARY [synthetic-case]");
    return 0;
}
