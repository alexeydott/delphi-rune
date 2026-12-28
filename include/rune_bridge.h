/* Delphi/Rune Bridge public C ABI. Distribute this header and its two
 * generated neighbors from the SAME SDK. Supported targets: Windows x64,
 * Linux x86-64. No Rust types, C++ runtime, COM, FMX or OS headers required.
 * RUNE_BRIDGE_ENABLE_DIAGNOSTICS exposes separate benchmark-only prototypes.
 * A release or filename is NOT an ABI check: see examples/c/rune_loader.c. */
#ifndef RUNE_BRIDGE_H
#define RUNE_BRIDGE_H

#include <stddef.h>
#include <stdint.h>
#include "rune_bridge_contract.h"

#if defined(_WIN32)
#  define RUNE_BRIDGE_CALL __cdecl
#else
#  define RUNE_BRIDGE_CALL
#endif
#ifdef __cplusplus
extern "C" {
#endif

/* An incomplete type: never allocate, copy or dereference a host. NULL from
 * rune_host_create means creation failed. Keep its module loaded until every
 * host, window, in-flight call and callback is finished, then destroy once.
 * rune_host_destroy(NULL) is OK. BUSY leaves a live handle owned by the caller;
 * only OK consumes it. Never retry a consumed handle. A non-null handle passed
 * from an event, close-query or wake callback on this thread, even on another
 * host, returns BUSY. A target with a retained embedded/standalone window lease
 * also returns BUSY. The caller must serialize against users on other threads. */
typedef struct RuneHost RuneHost;

/* These three strings are borrowed, NUL-terminated UTF-8 valid ONLY until
 * return. Their contents are not necessarily all JSON (see the event schema).
 * user_data is yours; the host never frees or serializes it. Direct input
 * emits synchronously on the calling thread; window events/close queries run
 * on the thread blocking in run_window[_checked]. Concurrent input calls may
 * have concurrent callbacks. Synchronize shared state accordingly. The state
 * worker does not call you; a callback may GET or PATCH the live host. Never
 * destroy a host, unload its module, open a nested window, or unwind/longjmp
 * through a callback. For a close veto, return exactly 1 to permit closing. */
typedef void (RUNE_BRIDGE_CALL *RuneEventCallback)(void *user_data,
    const char *control_name, const char *kind, const char *payload);
typedef int32_t (RUNE_BRIDGE_CALL *RuneCloseQuery)(void *user_data);

/* Borrowed native surface; Pascal/native toolkit owns the window and event loop.
 * On Win32, display=0 and window is a dedicated live child HWND; Xlib uses
 * matching Display* and child XID. Never pass a toolkit widget object in place
 * of a native handle. Wayland is reserved until a native adapter is accepted.
 * Kind 4 explicitly declares a trusted Win64 owner-cell native adapter; kind 1 remains ordinary.
 * Scale must be finite and >= 1.0. Open/bind requires nonzero dimensions;
 * a zero resize suspends drawing. The owner must unbind BEFORE destroying or recreating the native handle. */
typedef struct RuneEmbedSurfaceV1 {
    uint32_t size, kind;
    uintptr_t display, window;
    uint32_t width_px, height_px;
    float scale;
    uint32_t reserved;
} RuneEmbedSurfaceV1;

/* Explicit borrowed UTF-8 span. Coordinates and wheel deltas are DIPs.
 * Named keys use portable ASCII names; a printable key can be one Unicode
 * scalar. Text commit/IME preedit use UTF-8, at most 65536 bytes. No
 * implicit terminator. A physical key is not a text commit. Set size to
 * sizeof(record), unused fields including reserved to zero. */
typedef struct RuneEmbedInputV1 {
    uint32_t size, kind, modifiers, code;
    float x, y, dx, dy;
    const char *text;
    uint32_t text_len, reserved;
} RuneEmbedInputV1;

/* Native toolkit observation; V1 prefix size must be sizeof(RuneEmbedInputV2).
 * The sequence is nonzero and strictly increasing for the current attachment.
 * Do not promote synthetic or retried V1 input into this entry point.
 * Origin: 1 pointer, 2 capture cancel, 3 key, 4 text, 5 IME, 6 lifecycle.
 * pointer_id is 1 for mouse/capture cancel, otherwise zero. button is 1 on
 * primary down/up, otherwise zero. flags are documented below; other bits are
 * reserved and zero. V2-only B1 IME START uses kind 15, origin 5, empty text,
 * zero code/modifiers/pointer/button/coordinates; V1 kinds are unchanged. */
/* flags: 1 verified capture; 2 actual native WM_LBUTTONDBLCLK Down, strict kind 4 only.
 * 4 opt-in exact B1 admission result on strict native kinds7..11 or 15 only.
 * If unflagged, out_handled is the unchanged Boolean 0 or 1. If requested,
 * output bit0 is old handled/native fallback, bit1 exact positive B1 admitted
 * event, bit2 exact positive ordinary presented focus boundary. Bits1/2 are
 * mutually exclusive; neither is an owner or ordinary business-effect proof.
 * Denied/stale/retired/synthetic events never acquire admission. Errors zero
 * the result. Read the matching semantic contract before using the extension. */
#define RUNE_EMBED_REQUEST_B1_ADMISSION 4u
#define RUNE_EMBED_RESULT_HANDLED 1u
#define RUNE_EMBED_RESULT_B1_ADMITTED 2u
#define RUNE_EMBED_RESULT_ORDINARY_BOUNDARY 4u
/* Optional V2 native printable key pair: input.code marker bit31, physical
 * VK bits0..7 (nonzero), actual scan bits8..16 (nonzero low byte, bit8 extended),
 * original family bits17..18 (1 Text, 2 Command, 3 NoLogical), bits19..30 zero.
 * Only native key origin3 and key Down/Up kinds7/8 on ordinary live focused
 * surface or exact opted-in B1 current draft/retired-tail scoped route. Other
 * strict owner-cell surfaces still deny packed keys. Text/Command use one non-control non-space scalar; NoLogical is
 * empty. Current modifiers remain actual; exact Up carries original family.
 * Known blocked physical repeat may use NoLogical, retaining original Up.
 * V1/code0-only behavior unchanged; printable code0 and paired edges must
 * not mix in the same native focus/cancel scope. Named keys and literal ASCII
 * space retain their ordinary code-zero route (paired space invalid).
 * Lost physical continuity or mixed printable lanes retires the key ledger:
 * perform actual native cancellation/focus loss before any later key, never
 * replay or synthesize Up. Toolkit provenance is not OS caller authentication. */
#define RUNE_EMBED_KEY_PAIR_MARKER UINT32_C(0x80000000)
#define RUNE_EMBED_KEY_PAIR_TEXT 1u
#define RUNE_EMBED_KEY_PAIR_COMMAND 2u
#define RUNE_EMBED_KEY_PAIR_NO_LOGICAL 3u
typedef struct RuneEmbedInputV2 {
    RuneEmbedInputV1 input;
    uint32_t attachment_generation, origin;
    uint64_t native_sequence, native_time_ms, pointer_id;
    uint32_t button, flags;
} RuneEmbedInputV2;

/* Half-open physical client bounds. Only PRESENTED snapshots authorize
 * region expansion. A snapshot does not authorize replaying pointer input. */
typedef struct RuneEmbedPopupRectV1 {
    uint32_t left, top, right, bottom;
} RuneEmbedPopupRectV1;
typedef struct RuneEmbedPopupSnapshotV1 {
    uint32_t size, status, generation, rect_count;
    uint64_t session, viewport, frame, popup;
    uint32_t width_px, height_px;
    float scale;
    uint32_t reserved;
    RuneEmbedPopupRectV1 rects[33];
} RuneEmbedPopupSnapshotV1;

/* Exact 96-byte source receipt claim or actual applied native mask attestation.
 * Kind 5 owner editor draft requires actual embedded focus/source proof for an authorized Consume.
 * Kinds 1..4 and mask operations retain their existing meanings; see SDK wire contract. */
typedef struct RuneRibbonSourceClaimV1 {
    uint32_t struct_size;
    uint32_t operation;
    uint32_t kind;
    uint32_t permission;
    uint64_t receiver;
    uint64_t serial;
    uint64_t reserved;
    uint64_t native_session;
    uint64_t native_binding;
    uint64_t native_viewport;
    uint64_t native_frame;
    uint64_t native_popup;
    uint32_t strip_left;
    uint32_t strip_top;
    uint32_t strip_right;
    uint32_t strip_bottom;
} RuneRibbonSourceClaimV1;

typedef struct RuneTableCellClaimV1 {
    uint32_t size;
    uint32_t action;
    uint32_t row_len;
    uint32_t column_len;
    uint64_t claim_id;
    uint64_t serial;
    uint64_t generation;
    uint64_t revision;
    uint64_t data_epoch;
    uint64_t scope_epoch;
    uint64_t geometry_epoch;
    uint64_t attachment;
    uint64_t focus_epoch;
    uint64_t source_epoch;
    uint8_t row[256];
    uint8_t column[256];
} RuneTableCellClaimV1;

typedef struct RuneTableCellReplyV1 {
    uint32_t size;
    uint32_t terminal;
    uint32_t source_status;
    uint32_t view_status;
    uint64_t generation;
    uint64_t revision;
    uint64_t claim_id;
} RuneTableCellReplyV1;

/* May execute on a worker. Only post/coalesce a wake to the owner UI thread.
 * Ignore obsolete session/generation. Do not access GUI widgets, reenter the
 * embedding API or destroy a host here. Keep ctx valid until successful
 * unbind or close; do not throw across C. */
typedef void (RUNE_BRIDGE_CALL *RuneEmbedWakeV1)(void *ctx,
    uint64_t session, uint32_t generation);

typedef struct RuneAnimationInfo {
    uint32_t phase;       /* See RUNE_ANIM_... phase constants below. */
    float position;
    float target;
    uint32_t remaining_ms;
} RuneAnimationInfo;

#if defined(__cplusplus)
#  define RUNE_BRIDGE_ASSERT(e, m) static_assert(e, m)
#else
#  define RUNE_BRIDGE_ASSERT(e, m) _Static_assert(e, m)
#endif
RUNE_BRIDGE_ASSERT(sizeof(float) == 4 && sizeof(RuneAnimationInfo) == 16 &&
    offsetof(RuneAnimationInfo, phase) == 0 &&
    offsetof(RuneAnimationInfo, position) == 4 &&
    offsetof(RuneAnimationInfo, target) == 8 &&
    offsetof(RuneAnimationInfo, remaining_ms) == 12, "Invalid RuneAnimationInfo ABI");
RUNE_BRIDGE_ASSERT(sizeof(uintptr_t) == 8 && sizeof(RuneEmbedSurfaceV1) == 40 &&
    offsetof(RuneEmbedSurfaceV1, size) == 0 && offsetof(RuneEmbedSurfaceV1, kind) == 4 &&
    offsetof(RuneEmbedSurfaceV1, display) == 8 && offsetof(RuneEmbedSurfaceV1, window) == 16 &&
    offsetof(RuneEmbedSurfaceV1, width_px) == 24 && offsetof(RuneEmbedSurfaceV1, height_px) == 28 &&
    offsetof(RuneEmbedSurfaceV1, scale) == 32 && offsetof(RuneEmbedSurfaceV1, reserved) == 36,
    "Invalid RuneEmbedSurfaceV1 ABI");
RUNE_BRIDGE_ASSERT(sizeof(RuneEmbedInputV1) == 48 &&
    offsetof(RuneEmbedInputV1, size) == 0 && offsetof(RuneEmbedInputV1, kind) == 4 &&
    offsetof(RuneEmbedInputV1, modifiers) == 8 && offsetof(RuneEmbedInputV1, code) == 12 &&
    offsetof(RuneEmbedInputV1, x) == 16 && offsetof(RuneEmbedInputV1, y) == 20 &&
    offsetof(RuneEmbedInputV1, dx) == 24 && offsetof(RuneEmbedInputV1, dy) == 28 &&
    offsetof(RuneEmbedInputV1, text) == 32 && offsetof(RuneEmbedInputV1, text_len) == 40 &&
    offsetof(RuneEmbedInputV1, reserved) == 44, "Invalid RuneEmbedInputV1 ABI");
RUNE_BRIDGE_ASSERT(sizeof(RuneEmbedInputV2) == 88 &&
    offsetof(RuneEmbedInputV2, input) == 0 &&
    offsetof(RuneEmbedInputV2, attachment_generation) == 48 &&
    offsetof(RuneEmbedInputV2, origin) == 52 &&
    offsetof(RuneEmbedInputV2, native_sequence) == 56 &&
    offsetof(RuneEmbedInputV2, native_time_ms) == 64 &&
    offsetof(RuneEmbedInputV2, pointer_id) == 72 &&
    offsetof(RuneEmbedInputV2, button) == 80 &&
    offsetof(RuneEmbedInputV2, flags) == 84, "Invalid RuneEmbedInputV2 ABI");
RUNE_BRIDGE_ASSERT(sizeof(RuneEmbedPopupRectV1) == 16 &&
    offsetof(RuneEmbedPopupRectV1, left) == 0 && offsetof(RuneEmbedPopupRectV1, top) == 4 &&
    offsetof(RuneEmbedPopupRectV1, right) == 8 && offsetof(RuneEmbedPopupRectV1, bottom) == 12,
    "Invalid RuneEmbedPopupRectV1 ABI");
RUNE_BRIDGE_ASSERT(sizeof(RuneRibbonSourceClaimV1) == 96 &&
    offsetof(RuneRibbonSourceClaimV1, struct_size) == 0 &&
    offsetof(RuneRibbonSourceClaimV1, operation) == 4 &&
    offsetof(RuneRibbonSourceClaimV1, kind) == 8 &&
    offsetof(RuneRibbonSourceClaimV1, permission) == 12 &&
    offsetof(RuneRibbonSourceClaimV1, receiver) == 16 &&
    offsetof(RuneRibbonSourceClaimV1, serial) == 24 &&
    offsetof(RuneRibbonSourceClaimV1, reserved) == 32 &&
    offsetof(RuneRibbonSourceClaimV1, native_session) == 40 &&
    offsetof(RuneRibbonSourceClaimV1, native_binding) == 48 &&
    offsetof(RuneRibbonSourceClaimV1, native_viewport) == 56 &&
    offsetof(RuneRibbonSourceClaimV1, native_frame) == 64 &&
    offsetof(RuneRibbonSourceClaimV1, native_popup) == 72 &&
    offsetof(RuneRibbonSourceClaimV1, strip_left) == 80 &&
    offsetof(RuneRibbonSourceClaimV1, strip_top) == 84 &&
    offsetof(RuneRibbonSourceClaimV1, strip_right) == 88 &&
    offsetof(RuneRibbonSourceClaimV1, strip_bottom) == 92, "Invalid RuneRibbonSourceClaimV1 ABI");
RUNE_BRIDGE_ASSERT(sizeof(RuneTableCellClaimV1) == 608 &&
    offsetof(RuneTableCellClaimV1, size) == 0 &&
    offsetof(RuneTableCellClaimV1, action) == 4 &&
    offsetof(RuneTableCellClaimV1, row_len) == 8 &&
    offsetof(RuneTableCellClaimV1, column_len) == 12 &&
    offsetof(RuneTableCellClaimV1, claim_id) == 16 &&
    offsetof(RuneTableCellClaimV1, serial) == 24 &&
    offsetof(RuneTableCellClaimV1, generation) == 32 &&
    offsetof(RuneTableCellClaimV1, revision) == 40 &&
    offsetof(RuneTableCellClaimV1, data_epoch) == 48 &&
    offsetof(RuneTableCellClaimV1, scope_epoch) == 56 &&
    offsetof(RuneTableCellClaimV1, geometry_epoch) == 64 &&
    offsetof(RuneTableCellClaimV1, attachment) == 72 &&
    offsetof(RuneTableCellClaimV1, focus_epoch) == 80 &&
    offsetof(RuneTableCellClaimV1, source_epoch) == 88 &&
    offsetof(RuneTableCellClaimV1, row) == 96 &&
    offsetof(RuneTableCellClaimV1, column) == 352, "Invalid RuneTableCellClaimV1 ABI");
RUNE_BRIDGE_ASSERT(sizeof(RuneTableCellReplyV1) == 40 &&
    offsetof(RuneTableCellReplyV1, size) == 0 &&
    offsetof(RuneTableCellReplyV1, terminal) == 4 &&
    offsetof(RuneTableCellReplyV1, source_status) == 8 &&
    offsetof(RuneTableCellReplyV1, view_status) == 12 &&
    offsetof(RuneTableCellReplyV1, generation) == 16 &&
    offsetof(RuneTableCellReplyV1, revision) == 24 &&
    offsetof(RuneTableCellReplyV1, claim_id) == 32, "Invalid RuneTableCellReplyV1 ABI");
RUNE_BRIDGE_ASSERT(sizeof(RuneEmbedPopupSnapshotV1) == 592 &&
    offsetof(RuneEmbedPopupSnapshotV1, size) == 0 && offsetof(RuneEmbedPopupSnapshotV1, status) == 4 &&
    offsetof(RuneEmbedPopupSnapshotV1, generation) == 8 && offsetof(RuneEmbedPopupSnapshotV1, rect_count) == 12 &&
    offsetof(RuneEmbedPopupSnapshotV1, session) == 16 && offsetof(RuneEmbedPopupSnapshotV1, viewport) == 24 &&
    offsetof(RuneEmbedPopupSnapshotV1, frame) == 32 && offsetof(RuneEmbedPopupSnapshotV1, popup) == 40 &&
    offsetof(RuneEmbedPopupSnapshotV1, width_px) == 48 && offsetof(RuneEmbedPopupSnapshotV1, height_px) == 52 &&
    offsetof(RuneEmbedPopupSnapshotV1, scale) == 56 && offsetof(RuneEmbedPopupSnapshotV1, reserved) == 60 &&
    offsetof(RuneEmbedPopupSnapshotV1, rects) == 64, "Invalid RuneEmbedPopupSnapshotV1 ABI");
#undef RUNE_BRIDGE_ASSERT

/* Exports return int32_t, not an enum. Nonzero is not uniformly an error:
 * NO_CALLBACK may follow an accepted input; STALE means the write was
 * rejected. Reread the object; never apply an old edit to a replacement. */
enum {
    RUNE_BRIDGE_OK = 0, RUNE_BRIDGE_NO_CALLBACK = 1, RUNE_BRIDGE_STALE = 2,
    RUNE_BRIDGE_BAD_ARGUMENT = -1, RUNE_BRIDGE_BAD_UTF8 = -2,
    RUNE_BRIDGE_INVALID_SCHEMA = -3, RUNE_BRIDGE_IO_ERROR = -4,
    RUNE_BRIDGE_UNKNOWN_CONTROL = -5, RUNE_BRIDGE_OUT_OF_RANGE = -6,
    RUNE_BRIDGE_HOST_ERROR = -7, RUNE_BRIDGE_BUFFER_SHORT = -8,
    RUNE_BRIDGE_BUSY = -9, RUNE_BRIDGE_WRONG_THREAD = -10, RUNE_BRIDGE_UNSUPPORTED = -11
};
enum { RUNE_THEME_SYSTEM = 0, RUNE_THEME_LIGHT = 1, RUNE_THEME_DARK = 2 };
enum { RUNE_ANIM_QUERY, RUNE_ANIM_PLAY_TO, RUNE_ANIM_PAUSE, RUNE_ANIM_RESUME,
       RUNE_ANIM_SEEK, RUNE_ANIM_STOP };
enum { RUNE_ANIM_DORMANT, RUNE_ANIM_PLAYING, RUNE_ANIM_PAUSED,
       RUNE_ANIM_AT_TARGET, RUNE_ANIM_STOPPED };

enum { RUNE_EMBED_WIN32 = 1, RUNE_EMBED_XLIB = 2, RUNE_EMBED_WAYLAND_RESERVED = 3, RUNE_EMBED_WIN32_OWNER_CELL = 4 };
enum { RUNE_EMBED_FRAME_DRAWN = 1, RUNE_EMBED_FRAME_ANIMATING = 2,
       RUNE_EMBED_FRAME_HOST_CLOSE_REQUESTED = 4 };
#define RUNE_EMBED_IDLE UINT32_MAX
enum { RUNE_EMBED_POPUP_CLOSED = 0, RUNE_EMBED_POPUP_PENDING = 1,
       RUNE_EMBED_POPUP_PRESENTED = 2, RUNE_EMBED_POPUP_UNSUPPORTED = 3 };
/* Observed native close cause, not an arbitrary business command. */
enum { RUNE_EMBED_POPUP_DISMISS_INVALIDATED = 0,
       RUNE_EMBED_POPUP_DISMISS_OUTSIDE_OBSERVED = 1,
       RUNE_EMBED_POPUP_DISMISS_OWNER_DEACTIVATED = 2 };
enum { RUNE_EMBED_POINTER_MOVE = 1, RUNE_EMBED_LEFT_DOWN = 2,
       RUNE_EMBED_LEFT_UP = 3, RUNE_EMBED_POINTER_LEAVE = 4,
       RUNE_EMBED_LOST_CAPTURE = 5, RUNE_EMBED_WHEEL = 6,
       RUNE_EMBED_KEY_DOWN = 7, RUNE_EMBED_KEY_UP = 8, RUNE_EMBED_TEXT_COMMIT = 9,
       RUNE_EMBED_IME_PREEDIT = 10, RUNE_EMBED_IME_CANCEL = 11,
       RUNE_EMBED_FOCUS = 12, RUNE_EMBED_VISIBLE = 13, RUNE_EMBED_SYSTEM_DARK = 14 };
enum { RUNE_EMBED_SHIFT = 1, RUNE_EMBED_CONTROL = 2, RUNE_EMBED_ALT = 4,
       RUNE_EMBED_META = 8, RUNE_EMBED_REPEAT = 16 };

/* One retained embedded session per host. Open/bind borrow a native surface,
 * and return an owned opaque session ID and a generation. All session
 * operations run on the creator GUI thread. After successful unbind the
 * native surface and old wake context can be destroyed; bind a new surface
 * to retain the session state. Close the session before rune_host_destroy.
 * BUSY means retry/defer after a callback returns, not permission to destroy;
 * WRONG_THREAD and UNSUPPORTED are explicit errors, not silent no-ops.
 * Frame returns separate status, bit flags and one-shot delay in milliseconds;
 * RUNE_EMBED_IDLE means no timer. Never drive hidden/detached frames.
 * Focus/visibility/system_dark use code=0 or 1. An input result handled=0
 * leaves normal native routing to the application (e.g. Tab). Embedded
 * LayerHost needs a GPU-capable compositor and cannot promise CpuPainter
 * fallback. Host owns popup/close policy and theme of native siblings.
 * Opt-in popup mode is Win64 only and uses a fixed 592-byte snapshot. Explicitly
 * validate generation, viewport, frame and status; closed/pending/unsupported
 * snapshots have no rectangles. Wrong out_size writes nothing. Dismiss is a
 * logical cancellation of the matching current gesture, never pointer replay. */

/* Optional integrated owner grid detail (Win64): the existing length-delimited
 * owner_table_header_v1 exchange accepts the exact nested op:"detail" envelope.
 * Depth-zero root commands remain distinct. Query small state or full child
 * separately; mutations are status-only. A table_detail_load callback carries
 * a native-issued exact stable occurrence token on the same root; copy/post the
 * token, never call a provider inline or synthesize an offer. Child scope and
 * Install/adopt are read-only, no ordinary child input. Cancel/discard/collapse
 * require exact terminal identity and ACK before disabling/teardown. Reserved
 * table_header_offer and table_detail_load cannot be injected by test_event. */

/* Unless explicitly length-counted (RuneEmbedInputV1.text or RuneEmbedInputV2.input.text), input strings
 * are readable, NUL-terminated UTF-8; lengths for binary
 * PNG/font input are size_t BYTES. All input spans are borrowed until the
 * function returns. Supply live aligned nonoverlapping output spans.
 * get_edit, ribbon_get_v1, control_get_v1 and table_get_v1 use a uint32_t byte capacity
 * and required count INCLUDING the terminator. Query with NULL,0; a short
 * output is untouched and returns BUFFER_SHORT with the latest required
 * count. Between calls the state can change: retry growth, allow shrink.
 * The contract stamp is instead exactly 32 BINARY bytes, not a C string.
 * run_window is blocking; serialize its lifetime against destruction.
 * Animation queries require an aligned output, all other ops require NULL.
 * Diagnostic/private benchmark contracts are NOT application entry points. */
#define RUNE_SDK_APP(name, ret, args) ret RUNE_BRIDGE_CALL name args;
#ifdef RUNE_BRIDGE_ENABLE_DIAGNOSTICS
#  define RUNE_SDK_DIAGNOSTIC(name, ret, args) RUNE_SDK_APP(name, ret, args)
#else
#  define RUNE_SDK_DIAGNOSTIC(name, ret, args)
#endif
#include "rune_bridge_exports.inc"
#undef RUNE_SDK_DIAGNOSTIC
#undef RUNE_SDK_APP

#ifdef __cplusplus
}
#endif
#endif
