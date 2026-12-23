/* C11 console/optional interactive example, no Rust or Delphi SDK required. */
#include "rune_loader.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <wchar.h>
#define PLAIN(s) L##s
#define same wcscmp
#else
#define PLAIN(s) s
#define same strcmp
#endif

static const char scene[] =
    "{\"name\":\"Form\",\"kind\":\"layout\",\"w\":460,\"h\":230,\"children\":["
    "{\"name\":\"Title\",\"kind\":\"label\",\"x\":16,\"y\":12,\"w\":420,\"h\":32,"
      "\"text\":\"External C11 owner: edit or choose a mode\"},"
    "{\"name\":\"Editor\",\"kind\":\"edit\",\"x\":16,\"y\":56,\"w\":420,\"h\":38},"
    "{\"name\":\"Mode\",\"kind\":\"widget\",\"x\":16,\"y\":110,\"w\":420,\"h\":44,"
      "\"widget\":{\"type\":\"segmented\",\"label\":\"Mode\",\"selected\":\"a\","
      "\"options\":[{\"key\":\"a\",\"label\":\"Alpha\"},{\"key\":\"b\",\"label\":\"Beta\"}]}},"
    "{\"name\":\"Apply\",\"kind\":\"button\",\"x\":16,\"y\":174,\"w\":125,\"h\":38,"
      "\"text\":\"Apply\"}]}";
/* Three Unicode scalar values; the last uses two UTF-16 code units. */
static const char sample[] = u8"\u03A9\u6F22\U0001F642";

typedef int32_t (RUNE_BRIDGE_CALL *JsonGetter)(RuneHost *, const char *, char *, uint32_t, uint32_t *);
typedef struct Owner {
    RuneLibrary *api;
    RuneHost *host;
    FILE *trace;
    int changes, presses, modes, closes, verify, failed;
} Owner;

/* A deliberately small sample budget for this fixed scene, not an SDK limit.
 * A writer may grow OR shrink the serialized object between the two calls. */
static char *read_json(Owner *owner, JsonGetter get, const char *name) {
    uint32_t needed = 0;
    int tries;
    if (get(owner->host, name, NULL, 0, &needed) != RUNE_BRIDGE_OK) return NULL;
    for (tries = 0; tries != 8 && needed > 0 && needed <= 1024u * 1024u; ++tries) {
        uint32_t cap = needed;
        char *bytes = (char *)malloc(cap);
        int32_t rc;
        if (!bytes) return NULL;
        rc = get(owner->host, name, bytes, cap, &needed);
        if (rc == RUNE_BRIDGE_OK && needed >= 1 && needed <= cap && bytes[needed - 1] == '\0')
            return bytes;
        free(bytes);
        if (rc != RUNE_BRIDGE_BUFFER_SHORT || needed <= cap) return NULL;
    }
    return NULL;
}

static void RUNE_BRIDGE_CALL on_event(void *user, const char *name, const char *kind, const char *payload) {
    Owner *o = (Owner *)user;
    JsonGetter get = NULL;
    fprintf(o->trace, "event\t%s\t%s\t%s\n", name, kind, payload);
    if (!strcmp(name, "Editor") && !strcmp(kind, "change")) {
        ++o->changes;
        get = o->api->rune_bridge_get_edit;
    } else if (!strcmp(name, "Apply") && !strcmp(kind, "press")) {
        ++o->presses;
    } else if (!strcmp(name, "Mode") && !strcmp(kind, "control_change")) {
        ++o->modes;
        get = o->api->rune_bridge_control_get_v1;
    }
    if (get) { /* Reentrant owner read, never a borrowed pointer saved beyond this call. */
        char *state = read_json(o, get, name);
        if (!state) o->failed = 1;
        else { fprintf(o->trace, "state\t%s\t%s\n", name, state); free(state); }
    }
    fflush(o->trace);
}
static int32_t RUNE_BRIDGE_CALL on_close(void *user) {
    Owner *o = (Owner *)user;
    char *snapshot = read_json(o, o->api->rune_bridge_control_get_v1, "Mode");
    int permit = !o->verify || o->closes != 0;
    if (!snapshot) o->failed = 1;
    free(snapshot);
    ++o->closes;
    fprintf(o->trace, "close\t%s\n", permit ? "allow" : "veto");
    fflush(o->trace);
    return permit;
}

#ifdef _WIN32
int wmain(int argc, wchar_t **argv)
#else
int main(int argc, char **argv)
#endif
{
    RuneLibrary api = {0};
    Owner owner = {0};
    int i, window = 0, result = 1;
    char error[512];
    const RunePathChar *trace_path = NULL;
    FILE *trace = stdout;
    char *before = NULL, *after = NULL;
    if (argc < 2) {
        fputs("Usage: rune-example ABSOLUTE_LIBRARY [--window|--verify-window] [--trace NEW_FILE]\n", stderr);
        return 2;
    }
    for (i = 2; i < argc; ++i) {
        if (same(argv[i], PLAIN("--window")) == 0 && !window) window = 1;
        else if (same(argv[i], PLAIN("--verify-window")) == 0 && !window) window = owner.verify = 1;
        else if (same(argv[i], PLAIN("--trace")) == 0 && !trace_path && i + 1 < argc) trace_path = argv[++i];
        else { fputs("Unknown, duplicate or incomplete option\n", stderr); return 2; }
    }
    if (!rune_example_open(&api, argv[1], error, sizeof error)) {
        fprintf(stderr, "%s\n", error); return 3;
    }
    if (trace_path) {
#ifdef _WIN32
        if (_wfopen_s(&trace, trace_path, L"wbx") != 0) trace = NULL;
#else
        trace = fopen(trace_path, "wbx");
#endif
        if (!trace) { fputs("Cannot create new trace file\n", stderr); goto done; }
    }
    owner.trace = trace;
    owner.api = &api;
    owner.host = api.rune_host_create(on_event, &owner);
    if (!owner.host || api.rune_bridge_load_tree(owner.host, scene) != RUNE_BRIDGE_OK) goto done;

    /* Exercise normal input (not emit_test_event), its reentrant callback and
     * rejected stale edit. In this fixed new tree rev=0 before the first edit.
     * A general editor uses its JSON parser to read the actual rev/tokens. */
    if (api.rune_bridge_edit_input(owner.host, "Editor", sample, UINT32_MAX) != RUNE_BRIDGE_OK ||
        owner.changes != 1 || api.rune_bridge_press(owner.host, "Apply") != RUNE_BRIDGE_OK ||
        owner.presses != 1) goto done;
    before = read_json(&owner, api.rune_bridge_get_edit, "Editor");
    if (!before || api.rune_bridge_patch_edit(owner.host, "Editor",
            "{\"rev\":0,\"text\":\"obsolete\"}") != RUNE_BRIDGE_STALE) goto done;
    after = read_json(&owner, api.rune_bridge_get_edit, "Editor");
    if (!after || strcmp(before, after) != 0) goto done;
    fprintf(trace, "stale\tunchanged\t%s\n", after);
    fflush(trace);
    if (window) {
        if (api.rune_bridge_run_window_checked(owner.host, "Rune SDK C11", 460, 230,
                on_close, &owner) != RUNE_BRIDGE_OK || owner.closes < 1) goto done;
        if (owner.verify && (owner.modes != 1 || owner.closes != 2)) goto done;
    }
    if (!owner.failed) { fputs("owner\tcomplete\n", trace); result = 0; }
done:
    /* The window call and every synchronous callback have already returned. */
    if (owner.host != NULL && api.rune_host_destroy(owner.host) != RUNE_BRIDGE_OK) {
        fputs("Host is still busy; cannot unload Rune.\n", stderr);
        return 1;
    }
    free(before); free(after);
    if (trace && trace != stdout && fclose(trace) != 0) result = 1;
    rune_example_close(&api);
    if (result) fputs("C11 owner verification failed\n", stderr);
    return result;
}
