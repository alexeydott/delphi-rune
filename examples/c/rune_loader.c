/* A peer SDK can use a direct linker import or runtime lookup. This example
 * chooses an explicit local module, verifies its stamp first, then its entire
 * application table, and publishes nothing on failure. A matching stamp is
 * compatibility metadata, NOT authentication of untrusted code. */
#ifndef _WIN32
#define _GNU_SOURCE 1 /* dlinfo, dladdr (Linux/glibc) */
#endif
#include "rune_loader.h"
#include <stdio.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>
#else
#include <dlfcn.h>
#include <link.h>
#endif

static void problem(char *out, size_t n, const char *what, const char *detail) {
    if (out != NULL && n != 0) (void)snprintf(out, n, "%s%s", what, detail ? detail : "");
}

#ifdef _WIN32
static int absolute_path(const wchar_t *s) {
    return s && ((s[0] == L'\\' && s[1] == L'\\') ||
        (((s[0] >= L'A' && s[0] <= L'Z') || (s[0] >= L'a' && s[0] <= L'z')) &&
         s[1] == L':' && (s[2] == L'\\' || s[2] == L'/')));
}
static void *owned_symbol(void *module, const char *name) {
    FARPROC f = GetProcAddress((HMODULE)module, name);
    MEMORY_BASIC_INFORMATION info;
    void *p = NULL;
    _Static_assert(sizeof f == sizeof p, "Windows symbol representation");
    memcpy(&p, &f, sizeof p);
    if (!p || !VirtualQuery(p, &info, sizeof info) || info.AllocationBase != module) return NULL;
    return p;
}
static void close_module(void *m) { (void)FreeLibrary((HMODULE)m); }
#else
static int absolute_path(const char *s) { return s && s[0] == '/'; }
static void *owned_symbol(void *module, const char *name) {
    struct link_map *map = NULL;
    Dl_info info;
    void *p = dlsym(module, name);
    if (!p || dlinfo(module, RTLD_DI_LINKMAP, &map) != 0 || !map ||
        !dladdr(p, &info) || (uintptr_t)info.dli_fbase != (uintptr_t)map->l_addr) return NULL;
    return p;
}
static void close_module(void *m) { (void)dlclose(m); }
#endif

int rune_example_open(RuneLibrary *lib, const RunePathChar *path, char *message, size_t n) {
    static const uint8_t expected[] = RUNE_BRIDGE_CONTRACT_BYTES;
    uint8_t actual[RUNE_BRIDGE_CONTRACT_SIZE];
    RuneLibrary next = {0};
    void *p;
    _Static_assert(sizeof expected == RUNE_BRIDGE_CONTRACT_SIZE, "contract digest length");
    if (lib == NULL || lib->module != NULL || !absolute_path(path)) {
        problem(message, n, "Need a closed loader and an absolute library path", NULL);
        return 0;
    }
#ifdef _WIN32
    /* Avoid a system Bad Image dialog without changing the process-wide policy. */
    DWORD old_mode = GetThreadErrorMode();
    DWORD load_error, restore_error = ERROR_SUCCESS;
    char number[64];
    if (!SetThreadErrorMode(old_mode | SEM_FAILCRITICALERRORS, &old_mode)) {
        (void)snprintf(number, sizeof number, "%lu", (unsigned long)GetLastError());
        problem(message, n, "Cannot set thread error mode; Win32 error ", number);
        return 0;
    }
    next.module = (void *)LoadLibraryExW(path, NULL,
        LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    load_error = next.module ? ERROR_SUCCESS : GetLastError();
    if (!SetThreadErrorMode(old_mode, NULL)) {
        restore_error = GetLastError();
        if (restore_error == ERROR_SUCCESS) restore_error = ERROR_INVALID_PARAMETER;
    }
    if (restore_error != ERROR_SUCCESS) {
        if (next.module) close_module(next.module);
        (void)snprintf(number, sizeof number, "%lu; load error %lu",
            (unsigned long)restore_error, (unsigned long)load_error);
        problem(message, n, "Cannot restore thread error mode; Win32 error ", number);
        return 0;
    }
    if (next.module == NULL) {
        (void)snprintf(number, sizeof number, "%lu", (unsigned long)load_error);
        problem(message, n, "Cannot load module; Win32 error ", number);
        return 0;
    }
#else
    next.module = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (next.module == NULL) { problem(message, n, "Cannot load module: ", dlerror()); return 0; }
#endif
#define BIND(name) do { \
    p = owned_symbol(next.module, #name); \
    if (p == NULL) { problem(message, n, "Missing local SDK export: ", #name); goto fail; } \
    _Static_assert(sizeof(next.name) == sizeof p, "symbol representation"); \
    memcpy(&next.name, &p, sizeof next.name); \
} while (0)
    BIND(rune_bridge_sdk_contract_v1);
    /* A provider must overwrite EVERY byte, including zeros in a future digest. */
    for (size_t i = 0; i != sizeof actual; ++i) actual[i] = (uint8_t)~expected[i];
    if (next.rune_bridge_sdk_contract_v1(actual, (uint32_t)sizeof actual) != RUNE_BRIDGE_OK ||
        memcmp(actual, expected, sizeof actual) != 0) {
        problem(message, n, "SDK contract mismatch", NULL); goto fail;
    }
#define RUNE_SDK_APP(name, ret, args) BIND(name);
#define RUNE_SDK_DIAGNOSTIC(name, ret, args)
#include "rune_bridge_exports.inc"
#undef RUNE_SDK_DIAGNOSTIC
#undef RUNE_SDK_APP
#undef BIND
    *lib = next;
    problem(message, n, "", NULL);
    return 1;
fail:
    close_module(next.module);
    return 0;
}

void rune_example_close(RuneLibrary *lib) {
    if (lib && lib->module) {
        void *module = lib->module;
        RuneLibrary empty = {0};
        *lib = empty;
        close_module(module);
    }
}
