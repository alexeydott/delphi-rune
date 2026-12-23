#ifndef RUNE_EXAMPLE_LOADER_H
#define RUNE_EXAMPLE_LOADER_H
#include "rune_bridge.h"

/* Standalone example loader, not a DLL export. It has no global singleton.
 * Use one caller-owned, zero-initialized object per module; serialize its
 * open/close with every use. The path must be absolute. Never unload while
 * any host or callback remains alive. */
#ifdef _WIN32
typedef wchar_t RunePathChar;
#else
typedef char RunePathChar;
#endif
typedef struct RuneLibrary {
    void *module;
#define RUNE_SDK_APP(name, ret, args) ret (RUNE_BRIDGE_CALL *name) args;
#define RUNE_SDK_DIAGNOSTIC(name, ret, args)
#include "rune_bridge_exports.inc"
#undef RUNE_SDK_DIAGNOSTIC
#undef RUNE_SDK_APP
} RuneLibrary;

int rune_example_open(RuneLibrary *lib, const RunePathChar *path,
                      char *message, size_t capacity);
void rune_example_close(RuneLibrary *lib);
#endif
