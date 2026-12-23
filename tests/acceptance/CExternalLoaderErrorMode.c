#include "rune_loader.h"
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

/* Invoked only by the inactive-desktop observer. No application-wide policy
 * changes here affect the user or fixture launcher. */
int wmain(int argc, wchar_t **argv) {
    RuneLibrary api = {0};
    char message[256];
    DWORD previous, mode;
    FILE *report = NULL;
    if (argc != 6 || _wfopen_s(&report, argv[4], L"w") != 0 || !report) return 1;
    mode = (DWORD)wcstoul(argv[5], NULL, 10);
    SetErrorMode(0);
    if (GetErrorMode() != 0 || !SetThreadErrorMode(mode, &previous)) return 2;
#define CHECK_MODE(tag) do { \
    if (GetThreadErrorMode() != mode || GetErrorMode() != 0) return 3; \
    (void)fprintf(report, "%s=%lu,0\n", tag, (unsigned long)mode); \
} while (0)
    CHECK_MODE("before");
    if (rune_example_open(&api, argv[1], message, sizeof message) || api.module ||
            !strstr(message, "Win32 error 193")) return 4;
    (void)fprintf(report, "bad_image=193\n"); CHECK_MODE("after_bad");
    if (rune_example_open(&api, argv[2], message, sizeof message) || api.module ||
            !strstr(message, "SDK contract mismatch")) return 5;
    CHECK_MODE("after_wrong_stamp");
    if (!rune_example_open(&api, argv[3], message, sizeof message) || !api.module) return 6;
    CHECK_MODE("after_good"); rune_example_close(&api);
    CHECK_MODE("after_close");
    (void)fprintf(report, "PASS\n");
    return fclose(report) != 0;
}
