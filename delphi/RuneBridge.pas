// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneBridge;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  SysUtils{$IFDEF LINUX}, Math{$ENDIF}, RuneErrors;
{$ELSE}
  System.SysUtils, RuneErrors;
{$ENDIF}

type
  /// <summary>Failure to load or bind the native bridge; ErrorCode and Message describe why.</summary>
  EBridgeLoadError = RuneErrors.EBridgeLoadError;

  /// <summary>
  /// Opaque handle to a single Rune host. Treat it as a borrowed address except at
  /// create/destroy.
  /// </summary>
  /// <remarks>
  /// The Delphi owner must serialize destruction against every command, callback and
  /// native window run.
  /// </remarks>
  PRuneHost = Pointer;
  /// <summary>
  /// Receives a Rune event on the initiating thread after the state change, outside the
  /// queue lock.
  /// </summary>
  /// <remarks>
  /// All three string arguments are borrowed NUL-terminated UTF-8. Copy them inside the
  /// callback.
  /// Do not let a Delphi exception cross this ABI. Reentrant patch calls are allowed;
  /// destroy or window reentry is not.
  /// </remarks>
  TRuneEventCallback = procedure(AUserData: Pointer; AControlName, AEventKind, APayloadUtf8: PAnsiChar); cdecl;

  /// <summary>C ABI surface descriptor. Borrowed native handles are never destroyed by Rune.</summary>
  TRuneEmbedSurfaceV1 = record
    /// <summary>Set to SizeOf(TRuneEmbedSurfaceV1).</summary>
    Size: Cardinal;
    /// <summary>1 = ordinary Win32 child HWND, 2 = Xlib drawable, 3 reserved/unsupported, 4 = explicit trusted Win64 owner-cell adapter.</summary>
    Kind: Cardinal;
    /// <summary>On Xlib pass the Display* cast to NativeUInt; on Win32 pass zero.</summary>
    Display: NativeUInt;
    /// <summary>Borrowed child HWND on Windows, or a native XID on Xlib. Never a toolkit object pointer.</summary>
    Window: NativeUInt;
    /// <summary>Physical client width in pixels, 1..32768 at open or bind.</summary>
    WidthPx: Cardinal;
    /// <summary>Physical client height in pixels, 1..32768 at open or bind.</summary>
    HeightPx: Cardinal;
    /// <summary>Finite physical pixels per logical (DIP) unit, at least 1.</summary>
    Scale: Single;
    /// <summary>Must be zero.</summary>
    Reserved: Cardinal;
  end;

  /// <summary>Borrowed pointer to a surface descriptor, valid for this call only.</summary>
  PRuneEmbedSurfaceV1 = ^TRuneEmbedSurfaceV1;

  /// <summary>C ABI input descriptor. Text is borrowed UTF-8 with explicit byte length, not a C string.</summary>
  TRuneEmbedInputV1 = record
    /// <summary>Set to SizeOf(TRuneEmbedInputV1).</summary>
    Size: Cardinal;
    /// <summary>Toolkit-neutral event kind 1..14; V2 also supports actual scoped IME START kind 15.</summary>
    Kind: Cardinal;
    /// <summary>Bitmask: Shift=1, Control=2, Alt=4, Meta=8, repeated physical key=16.</summary>
    Modifiers: Cardinal;
    /// <summary>Boolean for focus/visibility/theme; preedit uses 1 + UTF-8 byte caret (zero = unknown). V1 and ordinary V2 keys use zero; explicit paired V2 printable keys have a separate packed code.</summary>
    /// <remarks>For V2 native key origin 3, kinds 7/8: bit 31 marks pairing, bits 0..7 hold the nonzero actual virtual key, bits 8..16 the actual scan (nonzero low byte; bit 8 is extended), bits 17..18 the original logical family (1 Text, 2 Command, 3 NoLogical), and bits 19..30 must be zero. Text/Command carry one non-control non-space Unicode scalar; NoLogical has empty text. Keep actual current modifiers and original family on the exact Up; do not synthesize or replay an edge. All other unspecified codes are zero.</remarks>
    Code: Cardinal;
    /// <summary>Local pointer x in DIPs, measured from the child viewport's left edge.</summary>
    X: Single;
    /// <summary>Local pointer y in DIPs, measured from the child viewport's top edge.</summary>
    Y: Single;
    /// <summary>Horizontal signed wheel delta in DIPs; zero for other kinds.</summary>
    DX: Single;
    /// <summary>Vertical signed wheel delta in DIPs; zero for other kinds.</summary>
    DY: Single;
    /// <summary>Valid only until the call returns. May be nil for an empty payload.</summary>
    Text: PAnsiChar;
    /// <summary>Number of UTF-8 bytes, excluding any terminator.</summary>
    TextLen: Cardinal;
    /// <summary>Must be zero.</summary>
    Reserved: Cardinal;
  end;

  /// <summary>Borrowed pointer to a single toolkit input event.</summary>
  PRuneEmbedInputV1 = ^TRuneEmbedInputV1;

  /// <summary>Native toolkit observation tied to one live attachment; never use for a synthetic or repeated V1 event.</summary>
  TRuneEmbedInputV2 = record
    /// <summary>V1 prefix. Input.Size must be SizeOf(TRuneEmbedInputV2). Paired printable keys use the packed Input.Code exception described on TRuneEmbedInputV1.Code; scoped IME START uses kind 15.</summary>
    Input: TRuneEmbedInputV1;
    /// <summary>Nonzero current embedded surface attachment generation.</summary>
    AttachmentGeneration: Cardinal;
    /// <summary>Origin: pointer=1, capture cancellation=2, key=3, text=4, IME=5, lifecycle=6.</summary>
    Origin: Cardinal;
    /// <summary>Strictly increasing nonzero native observation sequence for this attachment.</summary>
    NativeSequence: UInt64;
    /// <summary>Nondecreasing native observation time in milliseconds, independent of wall-clock changes.</summary>
    NativeTimeMs: UInt64;
    /// <summary>Actual mouse pointer identity 1, or zero for a nonpointer origin.</summary>
    PointerId: UInt64;
    /// <summary>Primary button 1 on down/up, otherwise zero.</summary>
    Button: Cardinal;
    /// <summary>Bit 0 verified capture; bit 1 actual native double-click primary Down, strict kind 4 only; bit 2 opt-in exact B1 admission result for permitted actual key or IME observations; other bits zero.</summary>
    Flags: Cardinal;
  end;

  /// <summary>Borrowed native input observation, valid for this call only.</summary>
  PRuneEmbedInputV2 = ^TRuneEmbedInputV2;
  /// <summary>One actual clipped popup rectangle in physical client pixels; right and bottom are exclusive.</summary>
  TRuneEmbedPopupRectV1 = record
    /// <summary>Inclusive left physical pixel boundary.</summary>
    Left: Cardinal;
    /// <summary>Inclusive top physical pixel boundary.</summary>
    Top: Cardinal;
    /// <summary>Exclusive right physical pixel boundary.</summary>
    Right: Cardinal;
    /// <summary>Exclusive bottom physical pixel boundary.</summary>
    Bottom: Cardinal;
  end;

  /// <summary>Atomic bounded popup geometry witness for an opt-in embedded Win64 menu presenter.</summary>
  /// <remarks>Exactly 592 bytes. Rectangles are meaningful only with RUNE_EMBED_POPUP_PRESENTED.
  /// No arbitrary monitor popup or pointer replay is implied.</remarks>
  TRuneEmbedPopupSnapshotV1 = record
    /// <summary>Returned structure size; zero when cleared after failure.</summary>
    Size: Cardinal;
    /// <summary>Closed, pending, presented or unsupported.</summary>
    Status: Cardinal;
    /// <summary>Binding generation of the current native surface.</summary>
    Generation: Cardinal;
    /// <summary>At most 33 actual popup rectangles.</summary>
    RectCount: Cardinal;
    /// <summary>Owner session identity.</summary>
    Session: UInt64;
    /// <summary>Current viewport identity, invalidated by surface changes.</summary>
    Viewport: UInt64;
    /// <summary>Last witnessed frame sequence.</summary>
    Frame: UInt64;
    /// <summary>Nonzero logical root popup gesture token when open.</summary>
    Popup: UInt64;
    /// <summary>Physical client width in pixels.</summary>
    WidthPx: Cardinal;
    /// <summary>Physical client height in pixels.</summary>
    HeightPx: Cardinal;
    /// <summary>Physical pixels per logical unit.</summary>
    Scale: Single;
    /// <summary>Reserved; always zero.</summary>
    Reserved: Cardinal;
    /// <summary>Physical popup rectangles; unused slots are zero.</summary>
    Rects: array[0..32] of TRuneEmbedPopupRectV1;
  end;
  /// <summary>Writable atomic snapshot buffer dedicated to this call.</summary>
  PRuneEmbedPopupSnapshotV1 = ^TRuneEmbedPopupSnapshotV1;
  /// <summary>Fixed 96-byte owner source receipt or actual applied native mask attestation.</summary>
  TRuneRibbonSourceClaimV1 = record
    /// <summary>Exactly 96; reserved fields must be zero.</summary>
    StructSize: Cardinal;
    /// <summary>1 reserve, 2 posted, 3 consume, 4 cancel, 5 finish, 6 applied mask, 7 revoke mask.</summary>
    Operation: Cardinal;
    /// <summary>1 date, 2 search submit, 3 multi-select close, 4 multi-select toggle, 5 owner editor draft; zero for mask operations.</summary>
    Kind: Cardinal;
    /// <summary>One only for authorized consume; otherwise zero.</summary>
    Permission: Cardinal;
    /// <summary>Exact native source receiver; zero for mask operations.</summary>
    Receiver: UInt64;
    /// <summary>Exact source receipt serial; zero for mask operations.</summary>
    Serial: UInt64;
    /// <summary>Reserved; zero.</summary>
    Reserved: UInt64;
    /// <summary>Actual embedded session; zero for receipt operations.</summary>
    NativeSession: UInt64;
    /// <summary>Actual binding, fitting UInt32; zero for receipt operations.</summary>
    NativeBinding: UInt64;
    /// <summary>Actual viewport epoch; zero for receipt operations.</summary>
    NativeViewport: UInt64;
    /// <summary>Actual applied frame; zero for receipt operations.</summary>
    NativeFrame: UInt64;
    /// <summary>Actual popup sequence; zero for genuine contracted strip or receipt operations.</summary>
    NativePopup: UInt64;
    /// <summary>Physical left, inclusive; zero for receipt operations.</summary>
    StripLeft: Cardinal;
    /// <summary>Physical top, inclusive; zero for receipt operations.</summary>
    StripTop: Cardinal;
    /// <summary>Physical right, exclusive; zero for receipt operations.</summary>
    StripRight: Cardinal;
    /// <summary>Physical bottom, exclusive; zero for receipt operations.</summary>
    StripBottom: Cardinal;
  end;
  /// <summary>Borrowed input record, readable only during the native call.</summary>
  PRuneRibbonSourceClaimV1 = ^TRuneRibbonSourceClaimV1;
  /// <summary>Exact 608-byte one-use native owner-cell claim. UTF-8 keys are length counted.</summary>
  TRuneTableCellClaimV1 = record
    /// <summary>Exactly 608 on a successful claim, zeroed on a failed valid-size call.</summary>
    Size: Cardinal;
    /// <summary>1 select, 2 press, 3 double activation, 4 Enter activation, 5 owner copy, 6 icon press, 7 leading-band press.</summary>
    Action: Cardinal;
    /// <summary>Actual stable row identity length in UTF-8 bytes.</summary>
    RowLen: Cardinal;
    /// <summary>Actual stable column identity length in UTF-8 bytes.</summary>
    ColumnLen: Cardinal;
    /// <summary>Nonzero one-use active owner command identity.</summary>
    ClaimId: UInt64;
    /// <summary>Original never-reused native proposal serial.</summary>
    Serial: UInt64;
    /// <summary>Owning table generation.</summary>
    Generation: UInt64;
    /// <summary>Exact selection/data revision seen by the gesture.</summary>
    Revision: UInt64;
    /// <summary>Finite displayed data incarnation.</summary>
    DataEpoch: UInt64;
    /// <summary>Rune presentation eligibility incarnation.</summary>
    ScopeEpoch: UInt64;
    /// <summary>Actual presented geometry incarnation.</summary>
    GeometryEpoch: UInt64;
    /// <summary>Nonzero current embedded attachment generation.</summary>
    Attachment: UInt64;
    /// <summary>Native focus lease incarnation.</summary>
    FocusEpoch: UInt64;
    /// <summary>Source-supplied exact incarnation, independent of native view revision.</summary>
    SourceEpoch: UInt64;
    /// <summary>Length-counted stable row UTF-8 identity; unused bytes are zero.</summary>
    Row: array[0..255] of Byte;
    /// <summary>Length-counted stable column UTF-8 identity; unused bytes are zero.</summary>
    Column: array[0..255] of Byte;
  end;
  /// <summary>Writable fixed claim buffer, valid only during the native claim call.</summary>
  PRuneTableCellClaimV1 = ^TRuneTableCellClaimV1;
  /// <summary>Exact 40-byte completion; source and presentation status are separate.</summary>
  TRuneTableCellReplyV1 = record
    /// <summary>Exactly 40 on success, zeroed on a failed valid-size call.</summary>
    Size: Cardinal;
    /// <summary>1 when the exact command is retired, 0 for a nonterminal source marker.</summary>
    Terminal: Cardinal;
    /// <summary>0 no effect, 1 committed, 2 indeterminate. Never replay committed/indeterminate.</summary>
    SourceStatus: Cardinal;
    /// <summary>0 unchanged, 1 synchronized, 2 retired/stale, 3 pending terminal acknowledgement.</summary>
    ViewStatus: Cardinal;
    /// <summary>Version generation of acknowledged or retired source view.</summary>
    Generation: UInt64;
    /// <summary>Version revision of acknowledged or retired source view.</summary>
    Revision: UInt64;
    /// <summary>Exact original claim identity.</summary>
    ClaimId: UInt64;
  end;
  /// <summary>Writable fixed reply buffer, valid only during the native reply call.</summary>
  PRuneTableCellReplyV1 = ^TRuneTableCellReplyV1;

  /// <summary>Writable session identifier for a successful open.</summary>
  PRuneEmbedSessionId = ^UInt64;
  /// <summary>Post one wake to the toolkit loop. May run on a worker; never call into Rune here.</summary>
  /// <remarks>Do not touch toolkit objects, block, wait or raise across this callback. Discard stale
  /// session/generation pairs in the UI loop. Context stays valid until a successful unbind or close.</remarks>
  TRuneEmbedWakeV1 = procedure(ACtx: Pointer; ASession: UInt64; AGeneration: Cardinal); cdecl;

  /// <summary>Delphi close query: return one to close, zero to keep editing. Do not raise across the ABI.</summary>
  TRuneCloseQuery = function(AContext: Pointer): Integer; cdecl;

  /// <summary>Logical transport state, independent of OS window visibility and physical presentation.</summary>
  TRuneAnimationPhase = (rapIdle, rapPlaying, rapPaused, rapAtTarget, rapStopped);

  /// <summary>One atomic sample of the logical timeline; positions are normalized from zero to one.</summary>
  TRuneAnimationState = record
    /// <summary>Idle until the first transport command; AtTarget does not certify screen presentation.</summary>
    Phase: TRuneAnimationPhase;
    /// <summary>Current normalized interpolated pose and destination.</summary>
    Position, Target: Single;
    /// <summary>Remaining active playback time in milliseconds, rounded up; excludes time paused.</summary>
    RemainingMs: Cardinal;
  end;

  /// <summary>Typed Delphi control of a Rune-owned linear translation and/or opacity track.</summary>
  /// <remarks>A lightweight borrowed binding, not a component. Keep the host alive through all calls.
  /// The ID resolves against the current tree on each call; reloading the tree resets its tracks.
  /// Bind records the host and validated name without looking up the node. Playback requires an authored motion or opacity_motion target.
  /// SetValue takes control back from the managed timeline. ReadState measures logical position, not presented frames.</remarks>
  TRuneAnimation = record
  private
    FHost: PRuneHost;
    FName: UTF8String;
    procedure Invoke(Command: Cardinal; Value: Single; DurationMs: Cardinal; Info: Pointer);
  public
    /// <summary>Bind a live host and a Delphi Unicode control name without starting playback. Empty or NUL-containing names and unpaired UTF-16 surrogates raise ERuneAnimationError.</summary>
    class function Bind(AHost: PRuneHost; const AName: string): TRuneAnimation; static;
    /// <summary>Run from the current logical pose to Target in DurationMs; zero duration lands immediately.</summary>
    procedure PlayTo(Target: Single; DurationMs: Cardinal);
    /// <summary>Hold the current pose and remaining travel time. Repeated pauses do not change it.</summary>
    procedure Pause;
    /// <summary>Continue a paused run. With no remaining run, this is a no-op.</summary>
    procedure Resume;
    /// <summary>Set a pose in 0..1 immediately. An active/paused run keeps its target, phase and rate;
    /// remaining time saturates at the maximum Cardinal milliseconds. Without a run the pose is held.</summary>
    procedure Seek(Position: Single);
    /// <summary>Cancel playback, reset to zero, and remove any pending resume target.</summary>
    procedure Stop;
    /// <summary>Read the logical pose without changing the model or waking the window.</summary>
    function ReadState: TRuneAnimationState;
  end;

const
{$I RuneSdkContract.inc}
  /// <summary>Native library import name; retain the platform binary alongside the examples.</summary>
{$IFDEF LINUX}
  RUNE_BRIDGE_DLL = 'rune_bridge';
{$ELSE}
  RUNE_BRIDGE_DLL = 'rune_bridge.dll';
{$ENDIF}
  /// <summary>Filename used by the runtime search on this platform.</summary>
{$IFDEF LINUX}
  RUNE_BRIDGE_FILE_NAME = 'librune_bridge.so';
{$ELSE}
  RUNE_BRIDGE_FILE_NAME = RUNE_BRIDGE_DLL;
{$ENDIF}
  /// <summary>Dynamic loading was requested where it is unsupported.</summary>
  RUNE_LOAD_UNSUPPORTED = 50;
  /// <summary>No native bridge was found in the eligible absolute locations.</summary>
  RUNE_LOAD_NOT_FOUND = 2;
  /// <summary>The OS loader rejected the module and no more specific code is available.</summary>
  RUNE_LOAD_OPEN_FAILED = 126;
  /// <summary>A required C ABI entry point was not exported by the native bridge.</summary>
  RUNE_LOAD_MISSING_EXPORT = 127;
  /// <summary>The selected library returned a different SDK contract stamp or an invalid bootstrap response. No host was created.</summary>
  RUNE_LOAD_CONTRACT_MISMATCH = 1306;
  /// <summary>A native initialization routine attempted to load the bridge recursively.</summary>
  RUNE_LOAD_REENTRANT = 170;
  /// <summary>A different native bridge is already loaded in this Pascal module.</summary>
  RUNE_LOAD_ALREADY_INITIALIZED = 183;
  /// <summary>The call completed and any requested mutation was applied.</summary>
  RUNE_OK = 0;
  /// <summary>An event had no callback. Its local state mutation, if any, already happened.</summary>
  RUNE_NO_CALLBACK = 1;
  /// <summary>The revision or event is stale; the current value was retained.</summary>
  RUNE_STALE = 2;
  /// <summary>A required pointer, argument or value was invalid.</summary>
  RUNE_BAD_ARGUMENT = -1;
  /// <summary>A supplied C string was not valid UTF-8.</summary>
  RUNE_BAD_UTF8 = -2;
  /// <summary>The JSON did not satisfy the expected control or event schema.</summary>
  RUNE_BAD_DATA = -3;
  /// <summary>The PNG could not be written to the requested path.</summary>
  RUNE_IO_ERROR = -4;
  /// <summary>A control is missing, unavailable, or not of the kind required by the command.</summary>
  RUNE_BAD_TARGET = -5;
  /// <summary>An input, index, dimension or revision is outside the supported range.</summary>
  RUNE_BAD_RANGE = -6;
  /// <summary>The bridge could not complete host queue, render, or native window processing.</summary>
  RUNE_RUNTIME_ERROR = -7;
  /// <summary>
  /// A read buffer was too small; the needed count was returned without altering the
  /// buffer.
  /// </summary>
  RUNE_BUFFER_TOO_SMALL = -8;
  /// <summary>An incompatible host run, lifecycle transition or reentrant embedded call is active.</summary>
  RUNE_BUSY = -9;
  /// <summary>An owner-thread-only operation was invoked on another thread.</summary>
  RUNE_WRONG_THREAD = -10;
  /// <summary>The requested embedding kind/backend is unavailable on this platform.</summary>
  RUNE_UNSUPPORTED = -11;
  /// <summary>No current bounded popup.</summary>
  RUNE_EMBED_POPUP_CLOSED = 0;
  /// <summary>Popup has not yet been witnessed in a presented frame.</summary>
  RUNE_EMBED_POPUP_PENDING = 1;
  /// <summary>Snapshot contains current actual popup rectangles.</summary>
  RUNE_EMBED_POPUP_PRESENTED = 2;
  /// <summary>Active popup is outside the bounded plain-menu contract.</summary>
  RUNE_EMBED_POPUP_UNSUPPORTED = 3;
  /// <summary>Generic popup invalidation without persistent source commit.</summary>
  RUNE_EMBED_POPUP_DISMISS_INVALIDATED = 0;
  /// <summary>Genuine owner-native outside press on the exact applied popup.</summary>
  RUNE_EMBED_POPUP_DISMISS_OUTSIDE_OBSERVED = 1;
  /// <summary>Genuine owner deactivation on the exact applied popup.</summary>
  RUNE_EMBED_POPUP_DISMISS_OWNER_DEACTIVATED = 2;
  /// <summary>Explicit strict Win64 native owner-cell input adapter kind, never ordinary kind 1.</summary>
  RUNE_EMBED_WIN32_OWNER_CELL = 4;
  /// <summary>Open a GPU layer on an existing native child surface. On success the calling thread owns the session; the Pascal host remains borrowed.</summary>
function rune_bridge_embed_open_v1(AHost: PRuneHost; ASurface: PRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer; ASession: PRuneEmbedSessionId; AGeneration: PCardinal): Integer; cdecl;
{$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Bind a detached session to a new surface on its owner thread. A fresh generation fences stale posted wakes.</summary>
function rune_bridge_embed_bind_v1(ASession: UInt64; ASurface: PRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer; AGeneration: PCardinal): Integer; cdecl;
{$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Detach before the toolkit destroys its surface. Success fences this generation and releases its native context.</summary>
function rune_bridge_embed_unbind_v1(ASession: UInt64): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Close on the opening thread; do not destroy the host or callback context after a failed close.</summary>
function rune_bridge_embed_close_v1(ASession: UInt64): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Update native drawable size (0..32768 physical pixels per dimension) and scale (at least 1 pixel per DIP). Zero width or height suspends drawing.</summary>
function rune_bridge_embed_resize_v1(ASession: UInt64; AWidthPx, AHeightPx: Cardinal; AScale: Single): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Render on demand. Flags describe draw, animation and host close; $FFFFFFFF means no next timer.</summary>
function rune_bridge_embed_frame_v1(ASession: UInt64; AFlags, ANextMs: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Dispatch one typed input synchronously. Only consume the toolkit event if the returned handled flag is set.</summary>
function rune_bridge_embed_input_v1(ASession: UInt64; AInput: PRuneEmbedInputV1; AHandled: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Dispatch one trusted native observation. Stale sequence or attachment is rejected without replay through V1.</summary>
/// <remarks>Ordinary opt-in paired printable keys require a current focused live surface, not strict owner-cell mode. Strict integrated B1 separately admits only the exact current editor and supported actual edges. Original logical family and physical identity pair the exact Down/Up with truthful modifiers. Do not mix code-zero and paired printable lanes within one focus/cancel scope. Named keys, modifiers and ordinary Space retain their route. Lost continuity requires actual native cancellation or focus loss. With the explicit V2 request flag bit 2, the output bit 0 remains the handled/fallback result; bit 1 denotes exact B1 admission and bit 2 an admitted ordinary scope boundary, mutually exclusive. Unflagged output is always zero or one. These details never authorize a source effect, replay or arbitrary caller as OS input.</remarks>
function rune_bridge_embed_input_v2(ASession: UInt64; AInput: PRuneEmbedInputV2; AHandled: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Explicitly opt in or out of bounded Win64 popup geometry on the owner thread.</summary>
function rune_bridge_embed_popup_mode_v1(ASession: UInt64; AGeneration, AEnabled: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Read one atomic geometry witness. Wrong size writes nothing; presented rectangles alone may expand the client region.</summary>
function rune_bridge_embed_popup_snapshot_v1(ASession: UInt64; AGeneration: Cardinal; AOut: PRuneEmbedPopupSnapshotV1; ASize: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Cancel a matching logical plain-menu gesture without replaying input.</summary>
function rune_bridge_embed_popup_dismiss_v1(ASession: UInt64; AGeneration: Cardinal; AViewport, AFrame, AToken: UInt64; AChanged: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
  /// <summary>Observe exact applied native popup dismissal cause. Cause zero retains v1 invalidation; other causes require a genuine owner observation.</summary>
  function rune_bridge_embed_popup_dismiss_v2(ASession: UInt64; AGeneration: Cardinal; AViewport, AFrame, AToken: UInt64; ACause: Cardinal; AChanged: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Read the owner table state. Required bytes include the final NUL; short buffers are not written.</summary>
function rune_bridge_table_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Install or compare-and-swap the owner table snapshot, returning the committed generation and revision without a callback.</summary>
function rune_bridge_table_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar; AGeneration, ARevision: PRuneEmbedSessionId): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Read an exact detached owner-cell snapshot. Nil/zero queries required bytes including NUL.</summary>
function rune_bridge_table_cell_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Enable mode, replace the finite page or change active cell at an exact version.</summary>
function rune_bridge_table_cell_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar; AGeneration, ARevision: PRuneEmbedSessionId): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Reserve, acknowledge, consume, cancel or finish an exact native source receipt, or attest the applied native mask.</summary>
function rune_bridge_ribbon_claim_event_v1(AHost: PRuneHost; ARequest: PRuneRibbonSourceClaimV1): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Read or publish one exact external owner window. Get uses explicit UTF-8 lengths without NUL; mutations return status only.</summary>
/// <remarks>Win64 only; the Linux export returns RUNE_UNSUPPORTED. Prefer TRuneOwnerWindowController.
/// A raw request or receipt alone does not grant source work or input authority.</remarks>
function rune_bridge_owner_window_v1(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Opt-in integrated owner grid header exchange. Read-only requests omit final NUL; mutations are status-only.</summary>
/// <remarks>Matched Win64 bridge required. Prefer TRuneIntegratedGridController; the length-delimited exchange includes separate read-only detail and complete flat facet token lifecycles. Raw JSON never mints native input or a source action; acknowledge exact terminal identities.</remarks>
function rune_bridge_owner_table_header_v1(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Read or publish an exact owner editor cohort using length-delimited UTF-8; Get has no final NUL and mutation is status only.</summary>
/// <remarks>The portable model is separate from the optional actual focused presentation.
/// Use the typed owner editor API; only the current native dispatcher can authorize a source callback.</remarks>
function rune_bridge_owner_editor_v1(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Read an exact passive owner tree; measured output includes NUL and a short buffer is not written.</summary>
function rune_bridge_owner_tree_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Install, compare-and-swap or complete an issued passive owner-tree page; short output is known no effect.</summary>
/// <remarks>Output includes NUL. A fresh Install size probe can reserve a discarded generation,
/// so the next response can require more bytes. The typed controller bounds its one retry.
/// Never replay an accepted or uncertain response.</remarks>
function rune_bridge_owner_tree_patch_v1(AHost: PRuneHost; AName, APatch, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Claim one exact native receipt outside callbacks; wrong/short output consumes nothing.</summary>
function rune_bridge_table_cell_claim_v1(AHost: PRuneHost; AName: PAnsiChar; ASerial, AExpectedGeneration, AExpectedRevision, AExpectedSource: UInt64; AOut: PRuneTableCellClaimV1; AOutSize: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Mark source committed or finish one exact claimed command; never retry irreversible source effects.</summary>
function rune_bridge_table_cell_reply_v1(AHost: PRuneHost; AName: PAnsiChar; AClaimId: UInt64; AReply: PAnsiChar; AOut: PRuneTableCellReplyV1; AOutSize: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Atomically replace optional artwork and captions of exact current ordinary buttons from a length-delimited UTF-8 batch.</summary>
/// <remarks>No source callbacks or tree replacement. The synchronous owner must serialize tree retirement; this is not async CAS.</remarks>
function rune_bridge_patch_button_faces_v1(AHost: PRuneHost; AData: PByte; ALength: NativeUInt): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Read the current SDK contract's 32 raw digest bytes. Nil returns RUNE_BAD_ARGUMENT; insufficient capacity returns RUNE_BUFFER_TOO_SMALL without writes.</summary>
/// <remarks>The SDK loader verifies this digest and every required owned symbol before accepting the library. It is not a GPU, codec or operating-system capability flag.</remarks>
function rune_bridge_sdk_contract_v1(ABuffer: PByte; ACapacity: Cardinal): Integer; cdecl;
/// <summary>Read a versioned widget snapshot. Sizes include the final NUL; the usual two-pass buffer contract applies.</summary>
function rune_bridge_control_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
/// <summary>Apply a generation/revision-checked UTF-8 property patch to one widget. No application callback is emitted.</summary>
function rune_bridge_control_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
/// <summary>Copy a native control snapshot into owned Unicode text, validating length, UTF-8 and retryable sizing.</summary>
function ReadRuneControlJson(AHost: PRuneHost; const AName: UTF8String): string;
/// <summary>Read an owned Unicode owner-table snapshot with strict UTF-8 and bounded size retries.</summary>
function ReadRuneTableJson(AHost: PRuneHost; const AName: UTF8String): string;
/// <summary>Read a detached owner-cell snapshot with bounded strict UTF-8 sizing retries.</summary>
function ReadRuneTableCellJson(AHost: PRuneHost; const AName: UTF8String): string;

/// <summary>Request System=0, Light=1, or Dark=2 for this live host; emits no event and does not reload the UI.</summary>
/// <remarks>May be used before loading a tree and while the window is running. An unrecognised mode returns RUNE_BAD_RANGE.</remarks>
function rune_bridge_set_theme_v1(AHost: PRuneHost; Requested: Cardinal): Integer; cdecl;
/// <summary>Read one coherent snapshot: requested (0/1/2), effective (1/2), and source (explicit=0, system=1, fallback=2).</summary>
/// <remarks>Pass three distinct, aligned, writable Cardinals. Errors do not publish partial output.</remarks>
function rune_bridge_get_theme_v1(AHost: PRuneHost; Requested, Effective, Source: PCardinal): Integer; cdecl;

/// <summary>Atomically import NUL-terminated UTF-8 RibbonX into the named ribbon node on a live host.</summary>
function rune_bridge_ribbon_load_v1(AHost: PRuneHost; AName, AXml: PAnsiChar): Integer; cdecl;
/// <summary>Atomically patch a named ribbon with NUL-terminated UTF-8 JSON. Programmatic updates do not emit user events.</summary>
function rune_bridge_ribbon_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
/// <summary>Read the current ribbon snapshot as UTF-8 JSON; nil/zero queries the required size including the terminator.</summary>
function rune_bridge_ribbon_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
/// <summary>Register owner-managed regular menu declarations on the exact current ribbon generation and revision.</summary>
function rune_bridge_ribbon_menu_register_v1(AHost: PRuneHost; ATarget: PAnsiChar; AGeneration, ARevision: UInt64; ADeclarations: PAnsiChar): Integer; cdecl;
/// <summary>Read the current bounded inert owner offer; nil/zero measures, required zero means no offer.</summary>
function rune_bridge_ribbon_menu_next_v1(AHost: PRuneHost; ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
/// <summary>Accept or decline the exact offer on the owning UI thread outside the native event callback.</summary>
function rune_bridge_ribbon_menu_claim_v1(AHost: PRuneHost; ATicket: UInt64; AAccept: Cardinal): Integer; cdecl;
/// <summary>Stage a strict bounded XML reply and nested provider declarations for a claimed menu request.</summary>
function rune_bridge_ribbon_menu_reply_v1(AHost: PRuneHost; ATicket: UInt64; AContents, ANestedDeclarations: PAnsiChar): Integer; cdecl;
/// <summary>Finish the claimed owner callback; success commits only a valid current staged reply.</summary>
function rune_bridge_ribbon_menu_finish_v1(AHost: PRuneHost; ATicket: UInt64; ASuccess: Cardinal): Integer; cdecl;
/// <summary>Read an owned Unicode snapshot of the named ribbon, retrying boundedly if it grows between calls.</summary>
function ReadRuneRibbonJson(AHost: PRuneHost; const AName: UTF8String): string;

/// <summary>Atomically change geometry, type size and display-label text on existing named nodes without remounting them.</summary>
/// <param name="AHost">A live host with the current tree loaded.</param>
/// <param name="APatchJsonUtf8">Borrowed, NUL-terminated UTF-8 JSON array, up to 32768 objects. Each has an exact,
/// unique name and one or more of x, y, w, h, font_size or text. Only display labels accept text; use the edit API for live input.
/// Dimensions are nonnegative; positions are signed. Size and absolute position cannot exceed 1048576; font_size is in (0, 256].</param>
/// <returns>RUNE_OK for a change or a no-op; invalid batches change nothing. Use CheckRune for a typed exception.</returns>
function rune_bridge_patch_layout_v1(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;

/// <summary>Apply a content-only JSON batch of up to 256 named rectangle fill changes.</summary>
/// <param name="AHost">A live host whose tree contains all target rectangles.</param>
/// <param name="APatchJsonUtf8">NUL-terminated UTF-8 array; each object has name and fill.
/// Use #RRGGBB or #RRGGBBAA, straight alpha. Duplicate names are not accepted.</param>
/// <returns>RUNE_OK for a change or an idempotent retry. All targets are validated before
/// any change. An unknown target or invalid data/range returns
/// its status code. Pass the result to CheckRune for a typed exception.</returns>
function rune_bridge_patch_fill(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;

/// <summary>Register one process-private, bounded TTF/OTF face in Rune before the first native window or headless PNG render without changing the OS font list.</summary>
/// <param name="Data">Borrowed pointer to valid SFNT bytes for the duration of this call.</param>
/// <param name="Size">Byte count, at most 16 MiB. Registration lives until process exit.</param>
/// <param name="Family">UTF-8, NUL-terminated real family name. CSS aliases are not accepted.</param>
/// <returns>Zero on success. A changed font with an already registered family is rejected. Deploy the library paired with these units. Native error statuses refer to the font operation, not a feature probe.</returns>
function rune_bridge_register_font_v1(Data: Pointer; Size: NativeUInt; Family: PAnsiChar): Integer; cdecl;

/// <summary>Initialize the matching bridge for this Pascal module on first use; a subsequent call with an empty path is a no-op.</summary>
/// <param name="APath">Optional absolute filename or directory. An absent path falls back to
/// RUNE_BRIDGE_LIB_PATH, absolute PATH entries, the executable directory, then system directories.</param>
/// <returns>Zero on success. A failure raises EBridgeLoadError with the code and diagnostic.</returns>
/// <remarks>
/// First use is synchronized across threads. The function publishes a library only after checking the
/// SDK fingerprint and required exports. An existing but invalid library stops the search. If loading fails,
/// correct the path or deployment and retry; no partial binding is published. A successful binding is not unloadable.
/// An explicit reload is idempotent for the same physical file, not for a newer file
/// installed at the same path; restart the process to use that replacement.
/// On Windows, the lazy loader suppresses OS critical-error dialogs only around the native open on
/// the calling thread, reports the loader failure through the existing typed diagnostic and restores
/// the previous thread error mode. Direct OS imports at startup are outside this scope.
/// RUNE_BRIDGE_STATIC selects load-time imports of the same shared library, not a statically linked copy.
/// Direct imports accept only
/// the empty path because the OS selected the library at startup. Unit initialization checks the SDK fingerprint and every required application export. The OS may reject a missing direct import before Pascal executes.
/// </remarks>
function LoadBridgeLib(const APath: string = ''): Integer;

/// <summary>Like LoadBridgeLib, but return the failure diagnostic instead of raising it.</summary>
/// <remarks>On success, AError is empty.</remarks>
function TryLoadRuneBridge(const APath: string; out AError: string): Boolean; overload;

/// <summary>Like TryLoadRuneBridge, with the exact positive loader or OS error code on failure.</summary>
/// <remarks>On success, AError is empty and AErrorCode is zero.</remarks>
function TryLoadRuneBridge(const APath: string; out AError: string; out AErrorCode: Integer): Boolean; overload;

/// <summary>Return the absolute filename that was loaded, without triggering a load.</summary>
/// <remarks>Empty before success and when using RUNE_BRIDGE_STATIC.</remarks>
function RuneBridgeLoadedPath: string;

/// <summary>Create a host and its command worker. ACallback may be nil.</summary>
/// <remarks>
/// AUserData is borrowed, not owned. Keep any Delphi context alive until after
/// destruction.
/// </remarks>
/// <returns>A live host handle, or nil on failure.</returns>
function rune_host_create(ACallback: TRuneEventCallback; AUserData: Pointer): PRuneHost; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Show (1) or dismiss (0) a named Rune overlay declared by a snapshot trigger. Calls do not emit user events.</summary>
/// <remarks>The trigger and all ancestors must be visible and enabled to open. Opening replaces the current popup or toast in its own slot. Hidden owners and reloaded trees retire open overlays.</remarks>
function rune_bridge_set_overlay_open(AHost: PRuneHost; AName: PAnsiChar; AOpen: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Try to consume an idle host and join its command worker. Nil always returns RUNE_OK.</summary>
/// <remarks>
/// Close all embedded sessions and the standalone window first; wait for every call and callback to return. Destroy
/// once; do not reuse the address. On RUNE_BUSY the host and context remain owned by the caller: retry after the
/// callback has returned or the target window/session has closed. No cross-thread lifetime synchronization is implied.
/// </remarks>
/// <returns>RUNE_OK consumes a non-nil handle; RUNE_BUSY leaves it valid and owned by the caller.</returns>
function rune_host_destroy(AHost: PRuneHost): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>
/// Synchronously replace the control snapshot from an AJsonUtf8 NUL-terminated JSON
/// object.
/// </summary>
/// <remarks>
/// Loads in FIFO order. Names must be unique; a successful load resets the tree's
/// edits and selections to the snapshot.
/// </remarks>
function rune_bridge_load_tree(AHost: PRuneHost; AJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Apply up to 32,768 visibility flags as a single transaction without reloading the tree.</summary>
/// <remarks>
/// Pass a NUL-terminated UTF-8 JSON array of unique name/visible objects.
/// Unknown or invalid entries leave all flags unchanged. In a responsive FMX
/// window a hidden dock can release space to its siblings; the reference
/// geometry is unchanged. Hidden descendants cannot receive user input; their
/// data and edit revisions are kept. No user event is emitted.
/// </remarks>
function rune_bridge_patch_visibility(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Replace a label, button, checkbox caption or edit text without emitting a user event.</summary>
/// <remarks>
/// Control name and text are NUL-terminated UTF-8. An edit update creates a newer
/// revision; use patch_edit for explicit revision and caret handling. A checkbox caption update preserves the checked value.
/// </remarks>
function rune_bridge_push_text(AHost: PRuneHost; AControlName, ATextUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Replace the list's rows from an UTF-8 JSON array with stable, unique keys.</summary>
/// <remarks>The first selected row is the primary selection. No select event is emitted.</remarks>
function rune_bridge_patch_list_items(AHost: PRuneHost; AListName, AItemsJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>
/// Apply a Delphi edit patch with rev and text, and optional caret, force, error and
/// reset_undo.
/// </summary>
/// <remarks>
/// Caret is a zero-based Unicode scalar offset. Stale revisions are ignored unless
/// force is set. Reset undo explicitly when switching edit contexts with identical
/// visible text. Remote patches never echo a change event.
/// </remarks>
/// <returns>RUNE_OK if applied, RUNE_STALE if ignored, or a negative error status.</returns>
function rune_bridge_patch_edit(AHost: PRuneHost; AControlName, APatchJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Atomically patch a typed Rune field using its kind-specific JSON; never echoes a user change.</summary>
/// <remarks>A complete ComboBox {options, selected} snapshot replaces both fields atomically; an equal
/// snapshot leaves the popup and input token unchanged. A changed snapshot retires old popup gestures.
/// The existing selection-only input patch intentionally overrides unfinished interaction state.</remarks>
function rune_bridge_patch_input(AHost: PRuneHost; AControlName, APatchJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Apply a typed data/navigation patch with no user callback. The edit_cells operation compares previous values before atomically applying changes to writable columns.</summary>
function rune_bridge_data_nav(AHost: PRuneHost; AName, AAction: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Render the current fixed-geometry snapshot to a PNG after all earlier commands.</summary>
/// <remarks>
/// The output path is NUL-terminated UTF-8. This operation does not create a window,
/// redo FMX alignment, or accept user input.
/// </remarks>
function rune_bridge_render_headless_png(AHost: PRuneHost; AWidth, AHeight: Cardinal; AOutPathUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Deliver a synthetic event to the configured callback without changing host state.</summary>
/// <remarks>
/// Test helper only. It does not simulate native input, verify hit testing, or
/// validate that the target belongs to the current view.
/// </remarks>
function rune_bridge_emit_test_event(AHost: PRuneHost; AControlName, AEventKind, APayloadUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Apply local UTF-8 edit input and emit a change event with text, rev and caret.</summary>
/// <remarks>
/// ACaret is the zero-based number of Unicode scalar values before the caret, not
/// UTF-16 code units. The resulting offset is clamped to text length.
/// </remarks>
function rune_bridge_edit_input(AHost: PRuneHost; AControlName, ATextUtf8: PAnsiChar; ACaret: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Read edit state as UTF-8 JSON into a caller-owned buffer.</summary>
/// <remarks>
/// Query with ABuffer=nil and ACapacity=0. ARequired must point to a writable
/// Cardinal; it receives the byte count including the terminating NUL. Retry if the
/// state grows. Output ranges must not overlap.
/// </remarks>
function rune_bridge_get_edit(AHost: PRuneHost; AControlName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;
{$ENDIF}
/// <summary>Emit a press event on a visible, enabled target through the current host callback.</summary>
/// <remarks>
/// The payload is an empty JSON object. Native pointer and keyboard hit testing are
/// separate window responsibilities.
/// </remarks>
function rune_bridge_press(AHost: PRuneHost; AControlName: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Select an enabled row by zero-based index and emit a select event.</summary>
/// <remarks>
/// AIndex, the emitted index and wire selected_index use positions in the
/// current items array (visible rows only for an FMX snapshot). The event key
/// identifies the source row; resolve it with FindRuneListItemIndex before
/// assigning FMX ItemIndex. Hidden or disabled ancestry blocks the action.
/// </remarks>
function rune_bridge_select_item(AHost: PRuneHost; AListName: PAnsiChar; AIndex: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>
/// Require RUNE_OK, or raise a typed ERuneBridgeError with the operation and native status.
/// </summary>
/// <remarks>
/// Use explicit status handling instead if a nonzero informational result is
/// expected.
/// </remarks>
procedure CheckRune(const Operation: string; Code: Integer);
/// <summary>
/// Read the edit JSON using the size-query protocol and return a Delphi Unicode
/// string.
/// </summary>
/// <remarks>
/// The helper owns the temporary buffer and retries boundedly if the edit grows.
/// Invalid native statuses produce ERuneBridgeError; invalid result buffers or
/// UTF-8 produce ERuneProtocolError.
/// </remarks>
function ReadRuneEditJson(AHost: PRuneHost; const AName: UTF8String): string;

/// <summary>Replace an image control's pixels from a borrowed static PNG; nil/zero clears the image.</summary>
/// <remarks>The bridge validates bounded dimensions/bytes before publishing; failure leaves the prior image.</remarks>
function rune_bridge_set_image_png(AHost: PRuneHost; AName: PAnsiChar; AData: PByte; ALength: NativeUInt): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Validate a borrowed static PNG for this renderer without changing any control.</summary>
function rune_bridge_validate_png(AData: PByte; ALength: NativeUInt): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Replace a vector canvas scene atomically without remounting its host or emitting an event.</summary>
/// <remarks>Use the canvas schema: size, paths with finite points, optional RGBA fill/stroke and stroke width.</remarks>
function rune_bridge_patch_canvas(AHost: PRuneHost; AName, ASceneJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Set normalized progress, a motion destination (0..1), or a checkbox (0 or 1), without a user change.</summary>
function rune_bridge_set_value(AHost: PRuneHost; AName: PAnsiChar; AValue: Single): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Run a Rune window with an owning-thread close query. The context must outlive the call.</summary>
/// <remarks>
/// Like rune_bridge_run_window, this projects the loaded layout into the current
/// logical client area. A resize is not a tree reload and needs no Delphi callback.
/// </remarks>
function rune_bridge_run_window_checked(AHost: PRuneHost; ATitleUtf8: PAnsiChar; AClientWidth, AClientHeight: Cardinal; AQuery: TRuneCloseQuery; AContext: Pointer): Integer; cdecl;
{$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Run a native Rune window from the current host snapshot until it closes.</summary>
/// <remarks>
/// Load a tree first. ATitleUtf8 is NUL-terminated UTF-8; width and height are
/// initial logical client dimensions in device-independent units. When the snapshot
/// contains responsive layout metadata, Rune recomputes control geometry on resize
/// without mutating the reference tree, edit revisions or named control identities.
/// The source FMX form is not resized by this function.
/// </remarks>
/// <remarks>
/// This is a blocking owning-thread loop, not an FMX message-loop adapter. The caller
/// does not show the source form; callbacks execute on the caller's thread, where it
/// may patch the view. Do not start another window or destroy the host from a
/// callback.
/// </remarks>
/// <returns>RUNE_OK after normal closure, or a negative status if the window did not complete.</returns>
function rune_bridge_run_window(AHost: PRuneHost; ATitleUtf8: PAnsiChar; AClientWidth, AClientHeight: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Change whether a control can be interacted with without reloading the tree.</summary>
/// <remarks>
/// AControlName is NUL-terminated UTF-8. Pass 1 to enable or 0 to disable. Disabling
/// a parent disables descendant interactions. Does not emit an event.
/// </remarks>
function rune_bridge_set_enabled(AHost: PRuneHost; AControlName: PAnsiChar; AEnabled: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL; {$ENDIF}
/// <summary>Raise ERuneWindowError if the blocking window call did not complete successfully.</summary>
procedure CheckRuneWindow(Code: Integer);

{$IF DEFINED(FPC) AND DEFINED(LINUX)}
/// <summary>Temporarily use the nontrapping floating-point environment expected by native Rune.</summary>
/// <remarks>Free Pascal normally enables several hardware FP traps. Call this on
/// the owning thread before creating a host, keep it active during callbacks and
/// native window processing, then restore the returned trap mask after destroying
/// the host. This helper is thread-local and does not change window or Rust ABI.</remarks>
function EnterRuneFpcFloatScope: TFPUExceptionMask;
/// <summary>Clear pending floating exceptions and restore the caller's saved FPC trap mask.</summary>
/// <remarks>Call on the same thread, in a finally block after all Rune activity.
/// Sticky FP status flags are cleared, not restored.</remarks>
procedure LeaveRuneFpcFloatScope(SavedMask: TFPUExceptionMask);
{$ENDIF}

implementation

uses
  RuneWireUtf8
{$IFDEF MSWINDOWS}
    , {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}
{$ENDIF}
{$IFNDEF RUNE_BRIDGE_STATIC}
    , {$IFDEF FPC}SyncObjs{$IFDEF LINUX}, BaseUnix{$ENDIF}{$ELSE}System.SyncObjs{$ENDIF}
{$ENDIF}
    ;

type
  TNativeAnimationInfo = record
    Phase: Cardinal;
    Position, Target: Single;
    RemainingMs: Cardinal;
  end;

  TNativeThemeSet = function(AHost: PRuneHost; Requested: Cardinal): Integer; cdecl;
  TNativeThemeGet = function(AHost: PRuneHost; Requested, Effective, Source: PCardinal): Integer; cdecl;
  TNativeJsonWrite = function(AHost: PRuneHost; AName, AValue: PAnsiChar): Integer; cdecl;
  TNativeJsonRead = function(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TNativeRibbonMenuRegister = function(AHost: PRuneHost; ATarget: PAnsiChar; AGeneration, ARevision: UInt64; ADeclarations: PAnsiChar): Integer; cdecl;
  TNativeRibbonMenuNext = function(AHost: PRuneHost; ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TNativeRibbonMenuDecision = function(AHost: PRuneHost; ATicket: UInt64; AAccept: Cardinal): Integer; cdecl;
  TNativeRibbonMenuReply = function(AHost: PRuneHost; ATicket: UInt64; AContents, ANestedDeclarations: PAnsiChar): Integer; cdecl;
  TNativeLayoutPatch = function(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  TNativeFill = function(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  TNativeAnimation = function(Host: PRuneHost; Name: PAnsiChar; Op: Cardinal; Value: Single; DurationMs: Cardinal; Info: Pointer): Integer; cdecl;
{$IFDEF RUNE_BRIDGE_STATIC}
function NativeThemeSet(AHost: PRuneHost; Requested: Cardinal): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_set_theme_v1';
function NativeThemeGet(AHost: PRuneHost; Requested, Effective, Source: PCardinal): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_get_theme_v1';
function NativeRibbonLoad(AHost: PRuneHost; AName, AXml: PAnsiChar): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_load_v1';
function NativeRibbonPatch(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_patch_v1';
function NativeRibbonGet(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_get_v1';
function NativeRibbonMenuRegister(AHost: PRuneHost; ATarget: PAnsiChar; AGeneration, ARevision: UInt64; ADeclarations: PAnsiChar): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_menu_register_v1';
function NativeRibbonMenuNext(AHost: PRuneHost; ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_menu_next_v1';
function NativeRibbonMenuClaim(AHost: PRuneHost; ATicket: UInt64; AAccept: Cardinal): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_menu_claim_v1';
function NativeRibbonMenuReply(AHost: PRuneHost; ATicket: UInt64; AContents, ANestedDeclarations: PAnsiChar): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_menu_reply_v1';
function NativeRibbonMenuFinish(AHost: PRuneHost; ATicket: UInt64; ASuccess: Cardinal): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_menu_finish_v1';
function NativeControlPatch(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_control_patch_v1';
function NativeControlGet(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_control_get_v1';
function NativeLayoutPatch(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_patch_layout_v1';
function NativeFill(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_patch_fill';
function NativeAnimation(Host: PRuneHost; Name: PAnsiChar; Op: Cardinal; Value: Single; DurationMs: Cardinal; Info: Pointer): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_animation_v1';
{$ENDIF}
{$I RuneBridge.Imports.inc}
{$I RuneBridge.Contract.inc}
{$IFNDEF RUNE_BRIDGE_STATIC}
{$I RuneBridge.Loader.inc}
{$ELSE}

function DoLoadBridge(const APath: string; out AError: string): Integer;
begin
  AError := '';
  Result := 0;
  if APath <> '' then
  begin
    AError := 'RUNE_BRIDGE_STATIC links the library at startup; a runtime filename cannot be selected';
    Result := RUNE_LOAD_UNSUPPORTED;
  end;
end;

function RuneBridgeLoadedPath: string;
begin
  Result := '';
end;
{$ENDIF}

function LoadBridgeLib(const APath: string): Integer;
var
  Detail: string;
begin
  Result := DoLoadBridge(APath, Detail);
  if Result <> 0 then
    raise EBridgeLoadError.CreateStatus('load Rune bridge', Result, Detail);
end;

function TryLoadRuneBridge(const APath: string; out AError: string): Boolean;
var
  Code: Integer;
begin
  Result := TryLoadRuneBridge(APath, AError, Code);
end;

function TryLoadRuneBridge(const APath: string; out AError: string; out AErrorCode: Integer): Boolean;
begin
  AErrorCode := DoLoadBridge(APath, AError);
  Result := AErrorCode = 0;
end;

{$IFNDEF RUNE_BRIDGE_STATIC}
{$I RuneBridge.Forwards.inc}
{$ENDIF}

function rune_bridge_sdk_contract_v1(ABuffer: PByte; ACapacity: Cardinal): Integer; cdecl;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := DirectSdkContract(ABuffer, ACapacity);
{$ELSE}
  Result := TNativeSdkContract(RequireBridgeProc(rbSdkContractV1))(ABuffer, ACapacity);
{$ENDIF}
end;

{$IFNDEF MSWINDOWS}

function IsStrictUtf8(const Data: TBytes; Len: Integer): Boolean;
var
  I, Following, J: Integer;
  Lead, Next: Byte;
begin
  Result := False;
  I := 0;
  while I < Len do
  begin
    Lead := Data[I];
    if Lead <= $7F then
    begin
      Inc(I);
      Continue;
    end;
    case Lead of
      $C2 .. $DF:
        Following := 1;
      $E0 .. $EF:
        Following := 2;
      $F0 .. $F4:
        Following := 3;
    else
      Exit;
    end;
    if Following >= Len - I then
      Exit;
    Next := Data[I + 1];
    // Reject overlong encodings, encoded surrogate values, and > U+10FFFF.
    if ((Lead = $E0) and (Next < $A0)) or ((Lead = $ED) and (Next > $9F)) or ((Lead = $F0) and (Next < $90)) or ((Lead = $F4) and (Next > $8F)) then
      Exit;
    for J := 1 to Following do
      if (Data[I + J] and $C0) <> $80 then
        Exit;
    Inc(I, Following + 1);
  end;
  Result := True;
end;
{$ENDIF}
{$IF DEFINED(FPC) AND DEFINED(LINUX)}

function EnterRuneFpcFloatScope: TFPUExceptionMask;
begin
  Result := GetExceptionMask;
  SetExceptionMask([Low(TFPUException) .. High(TFPUException)]);
  ClearExceptions(False);
end;

procedure LeaveRuneFpcFloatScope(SavedMask: TFPUExceptionMask);
begin
  ClearExceptions(False);
  SetExceptionMask(SavedMask);
end;
{$ENDIF}

function rune_bridge_set_theme_v1(AHost: PRuneHost; Requested: Cardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeThemeSet; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeThemeSet(AHost, Requested);
{$ELSE}
  Proc := TNativeThemeSet(RequireBridgeProc(rbThemeSetV1));
  Result := Proc(AHost, Requested);
{$ENDIF}
end;

function rune_bridge_get_theme_v1(AHost: PRuneHost; Requested, Effective, Source: PCardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeThemeGet; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeThemeGet(AHost, Requested, Effective, Source);
{$ELSE}
  Proc := TNativeThemeGet(RequireBridgeProc(rbThemeGetV1));
  Result := Proc(AHost, Requested, Effective, Source);
{$ENDIF}
end;

function rune_bridge_control_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeJsonWrite; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeControlPatch(AHost, AName, APatch);
{$ELSE}
  Proc := TNativeJsonWrite(RequireBridgeProc(rbControlPatchV1));
  Result := Proc(AHost, AName, APatch);
{$ENDIF}
end;

function rune_bridge_control_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeJsonRead; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeControlGet(AHost, AName, ABuffer, ACapacity, ARequired);
{$ELSE}
  Proc := TNativeJsonRead(RequireBridgeProc(rbControlGetV1));
  Result := Proc(AHost, AName, ABuffer, ACapacity, ARequired);
{$ENDIF}
end;

function rune_bridge_ribbon_load_v1(AHost: PRuneHost; AName, AXml: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeJsonWrite; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonLoad(AHost, AName, AXml);
{$ELSE}
  Proc := TNativeJsonWrite(RequireBridgeProc(rbRibbonLoadV1));
  Result := Proc(AHost, AName, AXml);
{$ENDIF}
end;

function rune_bridge_ribbon_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeJsonWrite; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonPatch(AHost, AName, APatch);
{$ELSE}
  Proc := TNativeJsonWrite(RequireBridgeProc(rbRibbonPatchV1));
  Result := Proc(AHost, AName, APatch);
{$ENDIF}
end;

function rune_bridge_ribbon_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeJsonRead; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonGet(AHost, AName, ABuffer, ACapacity, ARequired);
{$ELSE}
  Proc := TNativeJsonRead(RequireBridgeProc(rbRibbonGetV1));
  Result := Proc(AHost, AName, ABuffer, ACapacity, ARequired);
{$ENDIF}
end;

function rune_bridge_ribbon_menu_register_v1(AHost: PRuneHost; ATarget: PAnsiChar; AGeneration, ARevision: UInt64; ADeclarations: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeRibbonMenuRegister; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonMenuRegister(AHost, ATarget, AGeneration, ARevision, ADeclarations);
{$ELSE}
  Proc := TNativeRibbonMenuRegister(RequireBridgeProc(rbRibbonMenuRegisterV1));
  Result := Proc(AHost, ATarget, AGeneration, ARevision, ADeclarations);
{$ENDIF}
end;

function rune_bridge_ribbon_menu_next_v1(AHost: PRuneHost; ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeRibbonMenuNext; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonMenuNext(AHost, ABuffer, ACapacity, ARequired);
{$ELSE}
  Proc := TNativeRibbonMenuNext(RequireBridgeProc(rbRibbonMenuNextV1));
  Result := Proc(AHost, ABuffer, ACapacity, ARequired);
{$ENDIF}
end;

function rune_bridge_ribbon_menu_claim_v1(AHost: PRuneHost; ATicket: UInt64; AAccept: Cardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeRibbonMenuDecision; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonMenuClaim(AHost, ATicket, AAccept);
{$ELSE}
  Proc := TNativeRibbonMenuDecision(RequireBridgeProc(rbRibbonMenuClaimV1));
  Result := Proc(AHost, ATicket, AAccept);
{$ENDIF}
end;

function rune_bridge_ribbon_menu_reply_v1(AHost: PRuneHost; ATicket: UInt64; AContents, ANestedDeclarations: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeRibbonMenuReply; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonMenuReply(AHost, ATicket, AContents, ANestedDeclarations);
{$ELSE}
  Proc := TNativeRibbonMenuReply(RequireBridgeProc(rbRibbonMenuReplyV1));
  Result := Proc(AHost, ATicket, AContents, ANestedDeclarations);
{$ENDIF}
end;

function rune_bridge_ribbon_menu_finish_v1(AHost: PRuneHost; ATicket: UInt64; ASuccess: Cardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeRibbonMenuDecision; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonMenuFinish(AHost, ATicket, ASuccess);
{$ELSE}
  Proc := TNativeRibbonMenuDecision(RequireBridgeProc(rbRibbonMenuFinishV1));
  Result := Proc(AHost, ATicket, ASuccess);
{$ENDIF}
end;

function rune_bridge_patch_layout_v1(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeLayoutPatch; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeLayoutPatch(AHost, APatchJsonUtf8);
{$ELSE}
  Proc := TNativeLayoutPatch(RequireBridgeProc(rbPatchLayoutV1));
  Result := Proc(AHost, APatchJsonUtf8);
{$ENDIF}
end;

type
  TNativePrivateFont = function(Data: Pointer; Size: NativeUInt; Family: PAnsiChar): Integer; cdecl;
{$IFDEF RUNE_BRIDGE_STATIC}
function NativePrivateFont(Data: Pointer; Size: NativeUInt; Family: PAnsiChar): Integer; cdecl; external RUNE_BRIDGE_DLL name 'rune_bridge_register_font_v1';
{$ENDIF}

function rune_bridge_register_font_v1(Data: Pointer; Size: NativeUInt; Family: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativePrivateFont; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativePrivateFont(Data, Size, Family);
{$ELSE}
  Proc := TNativePrivateFont(RequireBridgeProc(rbRegisterFontV1));
  Result := Proc(Data, Size, Family);
{$ENDIF}
end;

function rune_bridge_patch_fill(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var
  Proc: TNativeFill; {$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeFill(AHost, APatchJsonUtf8);
{$ELSE}
  Proc := TNativeFill(RequireBridgeProc(rbPatchFill));
  Result := Proc(AHost, APatchJsonUtf8);
{$ENDIF}
end;

class function TRuneAnimation.Bind(AHost: PRuneHost; const AName: string): TRuneAnimation;
begin
  if (AHost = nil) or (AName = '') or (Pos(#0, AName) > 0) then
    raise ERuneAnimationError.CreateStatus('bind animation', RUNE_BAD_ARGUMENT, 'A live host and nonempty name without NUL are required');
  Result.FHost := AHost;
  try
    Result.FName := WireEncode(AName);
  except
    on ERuneProtocolError do
      raise ERuneAnimationError.CreateStatus('bind animation', RUNE_BAD_UTF8, 'Unpaired UTF-16 surrogate in the control name');
  end;
end;

procedure TRuneAnimation.Invoke(Command: Cardinal; Value: Single; DurationMs: Cardinal; Info: Pointer);
var
  Code: Integer;
{$IFNDEF RUNE_BRIDGE_STATIC}Proc: TNativeAnimation; {$ENDIF}
begin
  if (FHost = nil) or (Length(FName) = 0) then
    raise ERuneAnimationError.CreateStatus('animation', RUNE_BAD_ARGUMENT, 'Unbound animation');
{$IFDEF RUNE_BRIDGE_STATIC}
  Code := NativeAnimation(FHost, PAnsiChar(FName), Command, Value, DurationMs, Info);
{$ELSE}
  Proc := TNativeAnimation(RequireBridgeProc(rbAnimationV1));
  Code := Proc(FHost, PAnsiChar(FName), Command, Value, DurationMs, Info);
{$ENDIF}
  if Code <> RUNE_OK then
    raise ERuneAnimationError.CreateStatus('animation ' + string(FName), Code);
end;

procedure TRuneAnimation.PlayTo(Target: Single; DurationMs: Cardinal);
begin
  Invoke(1, Target, DurationMs, nil)
end;

procedure TRuneAnimation.Pause;
begin
  Invoke(2, 0, 0, nil)
end;

procedure TRuneAnimation.Resume;
begin
  Invoke(3, 0, 0, nil)
end;

procedure TRuneAnimation.Seek(Position: Single);
begin
  Invoke(4, Position, 0, nil)
end;

procedure TRuneAnimation.Stop;
begin
  Invoke(5, 0, 0, nil)
end;

function TRuneAnimation.ReadState: TRuneAnimationState;
var
  V: TNativeAnimationInfo;
begin
  Invoke(0, 0, 0, @V);
  if V.Phase > Cardinal(Ord(High(TRuneAnimationPhase))) then
    raise ERuneAnimationError.CreateStatus('animation state', RUNE_BAD_DATA, 'Unknown native phase');
  Result.Phase := TRuneAnimationPhase(V.Phase);
  Result.Position := V.Position;
  Result.Target := V.Target;
  Result.RemainingMs := V.RemainingMs;
end;

procedure CheckRuneWindow(Code: Integer);
begin
  if Code <> RUNE_OK then
    raise ERuneWindowError.CreateStatus('Rune window', Code);
end;

procedure CheckRune(const Operation: string; Code: Integer);
begin
  case Code of
    RUNE_OK:
      Exit;
    RUNE_BAD_ARGUMENT, RUNE_BAD_UTF8, RUNE_BAD_DATA, RUNE_BAD_TARGET, RUNE_BAD_RANGE:
      raise ERuneBridgeInputError.CreateStatus(Operation, Code);
    RUNE_BUSY:
      raise ERuneBridgeBusyError.CreateStatus(Operation, Code, 'another run or reentrant operation is active');
    RUNE_WRONG_THREAD:
      raise ERuneBridgeThreadError.CreateStatus(Operation, Code, 'use the session owner thread');
    RUNE_UNSUPPORTED:
      raise ERuneBridgeUnsupportedError.CreateStatus(Operation, Code, 'requested native surface/backend is unavailable');
    RUNE_IO_ERROR:
      raise ERuneBridgeIOError.CreateStatus(Operation, Code);
    RUNE_BUFFER_TOO_SMALL:
      raise ERuneBridgeBufferError.CreateStatus(Operation, Code);
  else
    raise ERuneBridgeError.CreateStatus(Operation, Code);
  end;
end;

function ReadRuneJson(ARead: TNativeJsonRead; AHost: PRuneHost; const AName: UTF8String; const Op: string; MaxReadJsonBytes: Cardinal = 128 * 1024 * 1024): string;
const
  MaxReadAttempts = 8;
var
  Required, Size: Cardinal;
  Data: TBytes;
  Code, Attempt, I, Utf8Length: Integer;
{$IFDEF MSWINDOWS}
  WideLength: Integer;
{$ELSE}
  Utf8: UTF8String;
{$ENDIF}
begin
  if (Length(AName) = 0) or (Pos(#0, string(AName)) > 0) then
    raise ERuneBridgeInputError.CreateStatus(Op, RUNE_BAD_ARGUMENT, 'a nonempty, NUL-free control name is required');
  Required := 0;
  CheckRune(Op + '(size)', ARead(AHost, PAnsiChar(AName), nil, 0, @Required));
  for Attempt := 1 to MaxReadAttempts do
  begin
    if (Required < 2) or (Required > MaxReadJsonBytes) then
      raise ERuneProtocolError.Create(Op + ' returned an invalid buffer size');
    Size := Required;
    SetLength(Data, Integer(Size));
    Code := ARead(AHost, PAnsiChar(AName), PAnsiChar(@Data[0]), Size, @Required);
    if Code <> RUNE_BUFFER_TOO_SMALL then
      Break;
    if Required <= Size then
      raise ERuneProtocolError.Create(Op + ' rejected a buffer without giving a larger size');
    if Attempt = MaxReadAttempts then
      raise ERuneProtocolError.Create(Op + ' changed size repeatedly; retry when the state settles');
  end;
  CheckRune(Op, Code);
  if (Required < 2) or (Required > Size) then
    raise ERuneProtocolError.Create(Op + ' returned an inconsistent byte count');
  if Data[Required - 1] <> 0 then
    raise ERuneProtocolError.Create(Op + ' result is not NUL terminated');
  for I := 0 to Integer(Required) - 2 do
    if Data[I] = 0 then
      raise ERuneProtocolError.Create(Op + ' result contains an embedded NUL');
  Utf8Length := Integer(Required) - 1;
{$IFDEF MSWINDOWS}
  WideLength := MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, PAnsiChar(@Data[0]), Utf8Length, nil, 0);
  if WideLength <= 0 then
    raise ERuneProtocolError.Create(Op + ' returned invalid UTF-8');
  SetLength(Result, WideLength);
  if MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, PAnsiChar(@Data[0]), Utf8Length, PWideChar(Result), WideLength) <> WideLength then
    raise ERuneProtocolError.Create('Could not decode ' + Op);
{$ELSE}
  if not IsStrictUtf8(Data, Utf8Length) then
    raise ERuneProtocolError.Create(Op + ' returned invalid UTF-8');
  SetString(Utf8, PAnsiChar(@Data[0]), Utf8Length);
  Result := UTF8Decode(Utf8);
{$ENDIF}
end;

function ReadRuneControlJson(AHost: PRuneHost; const AName: UTF8String): string;
begin
  Result := ReadRuneJson(rune_bridge_control_get_v1, AHost, AName, 'get_control');
end;

function ReadRuneEditJson(AHost: PRuneHost; const AName: UTF8String): string;
begin
  Result := ReadRuneJson(rune_bridge_get_edit, AHost, AName, 'get_edit');
end;

function ReadRuneRibbonJson(AHost: PRuneHost; const AName: UTF8String): string;
begin
  Result := ReadRuneJson(rune_bridge_ribbon_get_v1, AHost, AName, 'get_ribbon');
end;

function ReadRuneTableJson(AHost: PRuneHost; const AName: UTF8String): string;
begin
  Result := ReadRuneJson(rune_bridge_table_get_v1, AHost, AName, 'get_owner_table', 16 * 1024 * 1024);
end;

function ReadRuneTableCellJson(AHost: PRuneHost; const AName: UTF8String): string;
begin
  Result := ReadRuneJson(rune_bridge_table_cell_get_v1, AHost, AName, 'get_owner_cell', 16 * 1024 * 1024);
end;

initialization

{$IFDEF RUNE_BRIDGE_STATIC}
{$IFDEF MSWINDOWS}
try
  CheckDirectBridgeContract;
except
  on E: EBridgeLoadError do
  begin
    ReportDirectContractFailure(E);
    raise
  end
end;
{$ELSE}
  CheckDirectBridgeContract;
{$ENDIF}
{$ELSE}
BridgeLock := TCriticalSection.Create;

finalization

// The native module remains resident until the process exits (handles, callbacks, workers).
BridgeLock.Free;
{$ENDIF}

end.
