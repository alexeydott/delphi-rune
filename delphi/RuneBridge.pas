unit RuneBridge;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface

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
  TRuneEventCallback = procedure(AUserData: Pointer;
    AControlName, AEventKind, APayloadUtf8: PAnsiChar); cdecl;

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
  /// Missing controls do not receive events. Legacy set_value explicitly takes control back.</remarks>
  TRuneAnimation = record
  private
    FHost: PRuneHost;
    FName: UTF8String;
    procedure Invoke(Command: Cardinal; Value: Single; DurationMs: Cardinal; Info: Pointer);
  public
    /// <summary>Test the optional v1 extension. A missing or invalid library still raises EBridgeLoadError.</summary>
    class function Supported: Boolean; static;
    /// <summary>Bind a host and UTF-8 encoded control name without starting or loading an animation.</summary>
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
  /// <summary>The loaded bridge has no optional animation-control v1 entry point.</summary>
  RUNE_ANIMATION_UNAVAILABLE = -9;
  /// <summary>The loaded dynamic library lacks rectangle fill batches; static applications require the matching current DLL.</summary>
  RUNE_FILL_UNAVAILABLE = -10;
  /// <summary>The selected dynamic library does not export the optional retained-layout v1 API.</summary>
  RUNE_LAYOUT_UNAVAILABLE = -11;
  /// <summary>The selected dynamic library lacks the complete optional Ribbon v1 group.</summary>
  RUNE_RIBBON_UNAVAILABLE = -12;
  /// <summary>The selected dynamic library lacks the complete optional per-host theme v1 group.</summary>
  RUNE_THEME_UNAVAILABLE = -13;
  /// <summary>The loaded dynamic library lacks the complete optional control read/patch group.</summary>
  RUNE_CONTROL_UNAVAILABLE = -14;

/// <summary>Whether the two control v1 entry points are both available. Dynamic loading remains lazy.</summary>
function RuneBridgeSupportsControls: Boolean;
/// <summary>Read a versioned widget snapshot. Sizes include the final NUL; the usual two-pass buffer contract applies.</summary>
function rune_bridge_control_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar;
  ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
/// <summary>Apply a generation/revision-checked UTF-8 property patch to one widget. No application callback is emitted.</summary>
function rune_bridge_control_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
/// <summary>Copy a native control snapshot into owned Unicode text, validating length, UTF-8 and retryable sizing.</summary>
function ReadRuneControlJson(AHost: PRuneHost; const AName: UTF8String): string;

/// <summary>Whether the selected native library provides both theme v1 operations.</summary>
/// <remarks>Probing lazily loads the library. A missing/broken library is a load error, not an unsupported feature.</remarks>
function RuneBridgeSupportsTheme: Boolean;
/// <summary>Request System=0, Light=1, or Dark=2 for this live host; emits no event and does not reload the UI.</summary>
/// <remarks>May be used before loading a tree and while the window is running. An unrecognised mode returns RUNE_BAD_RANGE.</remarks>
function rune_bridge_set_theme_v1(AHost: PRuneHost; Requested: Cardinal): Integer; cdecl;
/// <summary>Read one coherent snapshot: requested (0/1/2), effective (1/2), and source (explicit=0, system=1, fallback=2).</summary>
/// <remarks>Pass three distinct, aligned, writable Cardinals. Errors do not publish partial output.
/// Dynamic mode returns RUNE_THEME_UNAVAILABLE when either entry point is missing.</remarks>
function rune_bridge_get_theme_v1(AHost: PRuneHost; Requested, Effective, Source: PCardinal): Integer; cdecl;

/// <summary>Whether the selected bridge supports XML import, atomic patches and state reads as one capability.</summary>
function RuneBridgeSupportsRibbon: Boolean;
/// <summary>Atomically import NUL-terminated UTF-8 RibbonX into the named ribbon node on a live host.</summary>
function rune_bridge_ribbon_load_v1(AHost: PRuneHost; AName, AXml: PAnsiChar): Integer; cdecl;
/// <summary>Atomically patch a named ribbon with NUL-terminated UTF-8 JSON. Programmatic updates do not emit user events.</summary>
function rune_bridge_ribbon_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
/// <summary>Read the current ribbon snapshot as UTF-8 JSON; nil/zero queries the required size including the terminator.</summary>
function rune_bridge_ribbon_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar;
  ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
/// <summary>Read an owned Unicode snapshot of the named ribbon, retrying boundedly if it grows between calls.</summary>
function ReadRuneRibbonJson(AHost: PRuneHost; const AName: UTF8String): string;

/// <summary>Whether the selected bridge can patch existing node geometry without loading a new tree.</summary>
/// <remarks>Dynamic builds probe on first use; loading a missing or invalid library raises EBridgeLoadError.
/// Static builds using this function require the corresponding current OS import.</remarks>
function RuneBridgeSupportsLayout: Boolean;

/// <summary>Atomically change geometry, type size and display-label text on existing named nodes without remounting them.</summary>
/// <param name="AHost">A live host with the current tree loaded.</param>
/// <param name="APatchJsonUtf8">Borrowed, NUL-terminated UTF-8 JSON array, up to 32768 objects. Each has an exact,
/// unique name and one or more of x, y, w, h, font_size or text. Only display labels accept text; use the edit API for live input.
/// Dimensions are nonnegative; positions are signed. Size and absolute position cannot exceed 1048576; font_size is in (0, 256].</param>
/// <returns>RUNE_OK for a change or a no-op; invalid batches change nothing. A dynamic bridge without the entry point
/// returns RUNE_LAYOUT_UNAVAILABLE. Use CheckRune for the corresponding exception.</returns>
function rune_bridge_patch_layout_v1(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;

/// <summary>Whether this bridge can atomically change the fills of named rectangle controls.</summary>
/// <remarks>Dynamic mode probes the loaded module on first use; a missing library still raises
/// EBridgeLoadError. A RUNE_BRIDGE_STATIC application imports the current bridge ABI,
/// including this function, at process startup; ship the matching library.</remarks>
function RuneBridgeSupportsFill: Boolean;

/// <summary>Apply a content-only JSON batch of up to 256 named rectangle fill changes.</summary>
/// <param name="AHost">A live host whose tree contains all target rectangles.</param>
/// <param name="APatchJsonUtf8">NUL-terminated UTF-8 array; each object has name and fill.
/// Use #RRGGBB or #RRGGBBAA, straight alpha. Duplicate names are not accepted.</param>
/// <returns>RUNE_OK for a change or an idempotent retry. All targets are validated before
/// any change. An unknown target, invalid data/range, or unavailable extension returns
/// its status code. Pass the result to CheckRune for a typed exception.</returns>
function rune_bridge_patch_fill(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;

/// <summary>Register one process-private, bounded TTF/OTF face in Rune before the first native window or headless PNG render without changing the OS font list.</summary>
/// <param name="Data">Borrowed pointer to valid SFNT bytes for the duration of this call.</param>
/// <param name="Size">Byte count, at most 16 MiB. Registration lives until process exit.</param>
/// <param name="Family">UTF-8, NUL-terminated real family name. CSS aliases are not accepted.</param>
/// <returns>Zero on success. A changed font with an already registered family is rejected. Dynamic mode returns -32 if the capability is unavailable; static applications require the matching current DLL.</returns>
function rune_bridge_register_font_v1(Data:Pointer; Size:NativeUInt; Family:PAnsiChar):Integer;cdecl;

/// <summary>Load the native bridge on demand, or return 0 if already loaded.</summary>
/// <param name="APath">Optional absolute filename or directory. An absent path falls back to
/// RUNE_BRIDGE_LIB_PATH, absolute PATH entries, the executable directory, then system directories.</param>
/// <returns>Zero on success. A failure raises EBridgeLoadError with the code and diagnostic.</returns>
/// <remarks>
/// Regular bridge calls load lazily when no explicit load was made. An existing but invalid
/// library is reported, not skipped. The selected module cannot be changed or unloaded.
/// An explicit reload is idempotent for the same physical file, not for a newer file
/// installed at the same path; restart the process to use that replacement.
/// Define RUNE_BRIDGE_STATIC to use the former OS imports instead. Static imports accept only
/// the empty path because the OS already selected the library at process startup.
/// </remarks>
function LoadBridgeLib(const APath: string = ''): Integer;

/// <summary>Like LoadBridgeLib, but return the failure diagnostic instead of raising it.</summary>
/// <remarks>On success, AError is empty.</remarks>
function TryLoadRuneBridge(const APath: string; out AError: string): Boolean; overload;

/// <summary>Like TryLoadRuneBridge, with the exact positive loader or OS error code on failure.</summary>
/// <remarks>On success, AError is empty and AErrorCode is zero.</remarks>
function TryLoadRuneBridge(const APath: string; out AError: string;
  out AErrorCode: Integer): Boolean; overload;

/// <summary>Return the absolute filename that was loaded, without triggering a load.</summary>
/// <remarks>Empty before success and when using RUNE_BRIDGE_STATIC.</remarks>
function RuneBridgeLoadedPath: string;

/// <summary>Create a host and its command worker. ACallback may be nil.</summary>
/// <remarks>
/// AUserData is borrowed, not owned. Keep any Delphi context alive until after
/// destruction.
/// </remarks>
/// <returns>A live host handle, or nil on failure.</returns>
function rune_host_create(ACallback: TRuneEventCallback; AUserData: Pointer): PRuneHost; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Show (1) or dismiss (0) a named Rune overlay declared by a snapshot trigger. Calls do not emit user events.</summary>
/// <remarks>The trigger and all ancestors must be visible and enabled to open. Opening replaces the current popup or toast in its own slot. Hidden owners and reloaded trees retire open overlays.</remarks>
function rune_bridge_set_overlay_open(AHost: PRuneHost; AName: PAnsiChar; AOpen: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}

/// <summary>Destroy and join the command worker of a live host. Nil is a no-op.</summary>
/// <remarks>
/// Close the window first and wait for every call and callback to return. Destroy
/// once; do not reuse the address.
/// </remarks>
procedure rune_host_destroy(AHost: PRuneHost); cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>
/// Synchronously replace the control snapshot from an AJsonUtf8 NUL-terminated JSON
/// object.
/// </summary>
/// <remarks>
/// Loads in FIFO order. Names must be unique; a successful load resets the tree's
/// edits and selections to the snapshot.
/// </remarks>
function rune_bridge_load_tree(AHost: PRuneHost; AJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Apply up to 256 visibility flags as a single transaction without reloading the tree.</summary>
/// <remarks>
/// Pass a NUL-terminated UTF-8 JSON array of unique name/visible objects.
/// Unknown or invalid entries leave all flags unchanged. In a responsive FMX
/// window a hidden dock can release space to its siblings; the reference
/// geometry is unchanged. Hidden descendants cannot receive user input; their
/// data and edit revisions are kept. No user event is emitted.
/// </remarks>
function rune_bridge_patch_visibility(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Replace a label, button or edit's text without emitting a user event.</summary>
/// <remarks>
/// Control name and text are NUL-terminated UTF-8. An edit update creates a newer
/// revision; use patch_edit for explicit revision and caret handling.
/// </remarks>
function rune_bridge_push_text(AHost: PRuneHost; AControlName, ATextUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Replace the list's rows from an UTF-8 JSON array with stable, unique keys.</summary>
/// <remarks>The first selected row is the primary selection. No select event is emitted.</remarks>
function rune_bridge_patch_list_items(AHost: PRuneHost; AListName, AItemsJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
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
function rune_bridge_patch_edit(AHost: PRuneHost; AControlName, APatchJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Atomically patch a typed Rune field using its kind-specific JSON; never echoes a user change.</summary>
function rune_bridge_patch_input(AHost: PRuneHost; AControlName, APatchJsonUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Apply a typed data/navigation patch with no user callback. The edit_cells operation compares previous values before atomically applying changes to writable columns.</summary>
function rune_bridge_data_nav(AHost: PRuneHost; AName, AAction: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}

/// <summary>Render the current fixed-geometry snapshot to a PNG after all earlier commands.</summary>
/// <remarks>
/// The output path is NUL-terminated UTF-8. This operation does not create a window,
/// redo FMX alignment, or accept user input.
/// </remarks>
function rune_bridge_render_headless_png(AHost: PRuneHost; AWidth, AHeight: Cardinal; AOutPathUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Deliver a synthetic event to the configured callback without changing host state.</summary>
/// <remarks>
/// Test helper only. It does not simulate native input, verify hit testing, or
/// validate that the target belongs to the current view.
/// </remarks>
function rune_bridge_emit_test_event(AHost: PRuneHost; AControlName, AEventKind, APayloadUtf8: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}

/// <summary>Apply local UTF-8 edit input and emit a change event with text, rev and caret.</summary>
/// <remarks>
/// ACaret is the zero-based number of Unicode scalar values before the caret, not
/// UTF-16 code units. The resulting offset is clamped to text length.
/// </remarks>
function rune_bridge_edit_input(AHost: PRuneHost; AControlName, ATextUtf8: PAnsiChar;
  ACaret: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Read edit state as UTF-8 JSON into a caller-owned buffer.</summary>
/// <remarks>
/// Query with ABuffer=nil and ACapacity=0. ARequired must point to a writable
/// Cardinal; it receives the byte count including the terminating NUL. Retry if the
/// state grows. Output ranges must not overlap.
/// </remarks>
function rune_bridge_get_edit(AHost: PRuneHost; AControlName, ABuffer: PAnsiChar;
  ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Emit a press event on a visible, enabled target through the current host callback.</summary>
/// <remarks>
/// The payload is an empty JSON object. Native pointer and keyboard hit testing are
/// separate window responsibilities.
/// </remarks>
function rune_bridge_press(AHost: PRuneHost; AControlName: PAnsiChar): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Select an enabled row by zero-based index and emit a select event.</summary>
/// <remarks>
/// AIndex, the emitted index and wire selected_index use positions in the
/// current items array (visible rows only for an FMX snapshot). The event key
/// identifies the source row; resolve it with FindRuneListItemIndex before
/// assigning FMX ItemIndex. Hidden or disabled ancestry blocks the action.
/// </remarks>
function rune_bridge_select_item(AHost: PRuneHost; AListName: PAnsiChar;
  AIndex: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}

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
function rune_bridge_set_image_png(AHost: PRuneHost; AName: PAnsiChar; AData: PByte; ALength: NativeUInt): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Validate a borrowed static PNG for this renderer without changing any control.</summary>
function rune_bridge_validate_png(AData: PByte; ALength: NativeUInt): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Replace a vector canvas scene atomically without remounting its host or emitting an event.</summary>
/// <remarks>Use the canvas schema: size, paths with finite points, optional RGBA fill/stroke and stroke width.</remarks>
function rune_bridge_patch_canvas(AHost:PRuneHost; AName,ASceneJsonUtf8:PAnsiChar):Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Set normalized progress, a motion destination (0..1), or a checkbox (0 or 1), without a user change.</summary>
function rune_bridge_set_value(AHost: PRuneHost; AName: PAnsiChar; AValue: Single): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}

/// <summary>Run a Rune window with an owning-thread close query. The context must outlive the call.</summary>
/// <remarks>
/// Like rune_bridge_run_window, this projects the loaded layout into the current
/// logical client area. A resize is not a tree reload and needs no Delphi callback.
/// </remarks>
function rune_bridge_run_window_checked(AHost: PRuneHost; ATitleUtf8: PAnsiChar;
  AClientWidth, AClientHeight: Cardinal; AQuery: TRuneCloseQuery; AContext: Pointer): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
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
function rune_bridge_run_window(AHost: PRuneHost; ATitleUtf8: PAnsiChar;
  AClientWidth, AClientHeight: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}
/// <summary>Change whether a control can be interacted with without reloading the tree.</summary>
/// <remarks>
/// AControlName is NUL-terminated UTF-8. Pass 1 to enable or 0 to disable. Disabling
/// a parent disables descendant interactions. Does not emit an event.
/// </remarks>
function rune_bridge_set_enabled(AHost: PRuneHost; AControlName: PAnsiChar;
  AEnabled: Cardinal): Integer; cdecl; {$IFDEF RUNE_BRIDGE_STATIC}external RUNE_BRIDGE_DLL;{$ENDIF}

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

{$IF DEFINED(MSWINDOWS) OR NOT DEFINED(RUNE_BRIDGE_STATIC)}
uses
{$IFDEF MSWINDOWS}
  {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}
  {$IFNDEF RUNE_BRIDGE_STATIC},{$ENDIF}
{$ENDIF}
{$IFNDEF RUNE_BRIDGE_STATIC}
  {$IFDEF FPC}
    SyncObjs{$IFDEF LINUX}, BaseUnix{$ENDIF}
  {$ELSE}
    System.SyncObjs
  {$ENDIF}
{$ENDIF}
  ;
{$ENDIF}

type
  TNativeAnimationInfo = record
    Phase: Cardinal;
    Position, Target: Single;
    RemainingMs: Cardinal;
  end;
  TNativeThemeSet = function(AHost: PRuneHost; Requested: Cardinal): Integer; cdecl;
  TNativeThemeGet = function(AHost: PRuneHost; Requested, Effective, Source: PCardinal): Integer; cdecl;
  TNativeJsonWrite = function(AHost: PRuneHost; AName, AValue: PAnsiChar): Integer; cdecl;
  TNativeJsonRead = function(AHost: PRuneHost; AName, ABuffer: PAnsiChar;
    ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TNativeLayoutPatch = function(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  TNativeFill = function(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  TNativeAnimation = function(Host: PRuneHost; Name: PAnsiChar; Op: Cardinal;
    Value: Single; DurationMs: Cardinal; Info: Pointer): Integer; cdecl;
{$IFDEF RUNE_BRIDGE_STATIC}
function NativeThemeSet(AHost: PRuneHost; Requested: Cardinal): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_set_theme_v1';
function NativeThemeGet(AHost: PRuneHost; Requested, Effective, Source: PCardinal): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_get_theme_v1';
function NativeRibbonLoad(AHost: PRuneHost; AName, AXml: PAnsiChar): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_load_v1';
function NativeRibbonPatch(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_patch_v1';
function NativeRibbonGet(AHost: PRuneHost; AName, ABuffer: PAnsiChar;
  ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_ribbon_get_v1';
function NativeControlPatch(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_control_patch_v1';
function NativeControlGet(AHost: PRuneHost; AName, ABuffer: PAnsiChar;
  ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_control_get_v1';
function NativeLayoutPatch(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_patch_layout_v1';
function NativeFill(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_patch_fill';
function NativeAnimation(Host: PRuneHost; Name: PAnsiChar; Op: Cardinal;
  Value: Single; DurationMs: Cardinal; Info: Pointer): Integer; cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_animation_v1';
{$ENDIF}

{$IFNDEF RUNE_BRIDGE_STATIC}
{$I RuneBridge.Imports.inc}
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

function TryLoadRuneBridge(const APath: string; out AError: string;
  out AErrorCode: Integer): Boolean;
begin
  AErrorCode := DoLoadBridge(APath, AError);
  Result := AErrorCode = 0;
end;

{$IFNDEF RUNE_BRIDGE_STATIC}
{$I RuneBridge.Forwards.inc}
{$ENDIF}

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
    if Lead <= $7F then begin Inc(I); Continue; end;
    case Lead of
      $C2..$DF: Following := 1;
      $E0..$EF: Following := 2;
      $F0..$F4: Following := 3;
    else Exit;
    end;
    if Following >= Len - I then Exit;
    Next := Data[I+1];
    // Reject overlong encodings, encoded surrogate values, and > U+10FFFF.
    if ((Lead = $E0) and (Next < $A0)) or ((Lead = $ED) and (Next > $9F)) or
       ((Lead = $F0) and (Next < $90)) or ((Lead = $F4) and (Next > $8F)) then Exit;
    for J := 1 to Following do
      if (Data[I+J] and $C0) <> $80 then Exit;
    Inc(I, Following + 1);
  end;
  Result := True;
end;
{$ENDIF}

{$IF DEFINED(FPC) AND DEFINED(LINUX)}
function EnterRuneFpcFloatScope: TFPUExceptionMask;
begin
  Result := GetExceptionMask;
  SetExceptionMask([Low(TFPUException)..High(TFPUException)]);
  ClearExceptions(False);
end;

procedure LeaveRuneFpcFloatScope(SavedMask: TFPUExceptionMask);
begin
  ClearExceptions(False);
  SetExceptionMask(SavedMask);
end;
{$ENDIF}

function RuneBridgeSupportsTheme: Boolean;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := True; // Direct imports require a matching native module at startup.
{$ELSE}
  Result := RequireBridgeProc(rbThemeSetV1) <> nil;
{$ENDIF}
end;

function rune_bridge_set_theme_v1(AHost: PRuneHost; Requested: Cardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeThemeSet;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeThemeSet(AHost, Requested);
{$ELSE}
  Proc := TNativeThemeSet(RequireBridgeProc(rbThemeSetV1));
  if Assigned(Proc) then Result := Proc(AHost, Requested) else Result := RUNE_THEME_UNAVAILABLE;
{$ENDIF}
end;

function rune_bridge_get_theme_v1(AHost: PRuneHost; Requested, Effective, Source: PCardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeThemeGet;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeThemeGet(AHost, Requested, Effective, Source);
{$ELSE}
  Proc := TNativeThemeGet(RequireBridgeProc(rbThemeGetV1));
  if Assigned(Proc) then Result := Proc(AHost, Requested, Effective, Source) else Result := RUNE_THEME_UNAVAILABLE;
{$ENDIF}
end;

function RuneBridgeSupportsControls: Boolean;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := True;
{$ELSE}
  Result := RequireBridgeProc(rbControlGetV1) <> nil;
{$ENDIF}
end;

function rune_bridge_control_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeJsonWrite;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeControlPatch(AHost, AName, APatch);
{$ELSE}
  Proc := TNativeJsonWrite(RequireBridgeProc(rbControlPatchV1));
  if Assigned(Proc) then Result := Proc(AHost,AName,APatch) else Result := RUNE_CONTROL_UNAVAILABLE;
{$ENDIF}
end;

function rune_bridge_control_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar;
  ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeJsonRead;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeControlGet(AHost,AName,ABuffer,ACapacity,ARequired);
{$ELSE}
  Proc := TNativeJsonRead(RequireBridgeProc(rbControlGetV1));
  if Assigned(Proc) then Result := Proc(AHost,AName,ABuffer,ACapacity,ARequired) else Result := RUNE_CONTROL_UNAVAILABLE;
{$ENDIF}
end;

function RuneBridgeSupportsRibbon: Boolean;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := True;
{$ELSE}
  Result := RequireBridgeProc(rbRibbonLoadV1) <> nil;
{$ENDIF}
end;

function rune_bridge_ribbon_load_v1(AHost: PRuneHost; AName, AXml: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeJsonWrite;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonLoad(AHost, AName, AXml);
{$ELSE}
  Proc := TNativeJsonWrite(RequireBridgeProc(rbRibbonLoadV1));
  if Assigned(Proc) then Result := Proc(AHost, AName, AXml) else Result := RUNE_RIBBON_UNAVAILABLE;
{$ENDIF}
end;

function rune_bridge_ribbon_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeJsonWrite;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonPatch(AHost, AName, APatch);
{$ELSE}
  Proc := TNativeJsonWrite(RequireBridgeProc(rbRibbonPatchV1));
  if Assigned(Proc) then Result := Proc(AHost, AName, APatch) else Result := RUNE_RIBBON_UNAVAILABLE;
{$ENDIF}
end;

function rune_bridge_ribbon_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar;
  ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeJsonRead;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeRibbonGet(AHost, AName, ABuffer, ACapacity, ARequired);
{$ELSE}
  Proc := TNativeJsonRead(RequireBridgeProc(rbRibbonGetV1));
  if Assigned(Proc) then Result := Proc(AHost, AName, ABuffer, ACapacity, ARequired) else Result := RUNE_RIBBON_UNAVAILABLE;
{$ENDIF}
end;

function RuneBridgeSupportsLayout: Boolean;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := True;
{$ELSE}
  Result := RequireBridgeProc(rbPatchLayoutV1) <> nil;
{$ENDIF}
end;

function rune_bridge_patch_layout_v1(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeLayoutPatch;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeLayoutPatch(AHost, APatchJsonUtf8);
{$ELSE}
  Proc := TNativeLayoutPatch(RequireBridgeProc(rbPatchLayoutV1));
  if Assigned(Proc) then Result := Proc(AHost, APatchJsonUtf8)
  else Result := RUNE_LAYOUT_UNAVAILABLE;
{$ENDIF}
end;

function RuneBridgeSupportsFill: Boolean;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := True;
{$ELSE}
  Result := RequireBridgeProc(rbPatchFill) <> nil;
{$ENDIF}
end;

type TNativePrivateFont = function(Data:Pointer; Size:NativeUInt; Family:PAnsiChar):Integer;cdecl;
{$IFDEF RUNE_BRIDGE_STATIC}
function NativePrivateFont(Data:Pointer; Size:NativeUInt; Family:PAnsiChar):Integer;cdecl;
  external RUNE_BRIDGE_DLL name 'rune_bridge_register_font_v1';
{$ENDIF}
function rune_bridge_register_font_v1(Data:Pointer; Size:NativeUInt; Family:PAnsiChar):Integer;cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc:TNativePrivateFont;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result:=NativePrivateFont(Data,Size,Family);
{$ELSE}
  Proc:=TNativePrivateFont(RequireBridgeProc(rbRegisterFontV1));
  if Assigned(Proc) then Result:=Proc(Data,Size,Family) else Result:=-32;
{$ENDIF}
end;

function rune_bridge_patch_fill(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
{$IFNDEF RUNE_BRIDGE_STATIC}var Proc: TNativeFill;{$ENDIF}
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := NativeFill(AHost, APatchJsonUtf8);
{$ELSE}
  Proc := TNativeFill(RequireBridgeProc(rbPatchFill));
  if Assigned(Proc) then Result := Proc(AHost, APatchJsonUtf8)
  else Result := RUNE_FILL_UNAVAILABLE;
{$ENDIF}
end;

class function TRuneAnimation.Supported: Boolean;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Result := True; // Programs using this extension require its OS import in static mode.
{$ELSE}
  Result := RequireBridgeProc(rbAnimationV1) <> nil;
{$ENDIF}
end;

class function TRuneAnimation.Bind(AHost: PRuneHost; const AName: string): TRuneAnimation;
begin
  if (AHost = nil) or (AName = '') or (Pos(#0,AName) > 0) then
    raise ERuneAnimationError.CreateStatus('bind animation', RUNE_BAD_ARGUMENT, 'A live host and nonempty name without NUL are required');
  Result.FHost := AHost;
  Result.FName := UTF8Encode(AName);
end;

procedure TRuneAnimation.Invoke(Command: Cardinal; Value: Single; DurationMs: Cardinal; Info: Pointer);
var Code: Integer;
{$IFNDEF RUNE_BRIDGE_STATIC}Proc: TNativeAnimation;{$ENDIF}
begin
  if (FHost = nil) or (Length(FName) = 0) then
    raise ERuneAnimationError.CreateStatus('animation', RUNE_BAD_ARGUMENT, 'Unbound animation');
{$IFDEF RUNE_BRIDGE_STATIC}
  Code := NativeAnimation(FHost, PAnsiChar(FName), Command, Value, DurationMs, Info);
{$ELSE}
  Proc := TNativeAnimation(RequireBridgeProc(rbAnimationV1));
  if not Assigned(Proc) then
    raise ERuneAnimationError.CreateStatus('animation', RUNE_ANIMATION_UNAVAILABLE, 'Upgrade the native bridge: animation v1 is not exported');
  Code := Proc(FHost, PAnsiChar(FName), Command, Value, DurationMs, Info);
{$ENDIF}
  if Code <> RUNE_OK then
    raise ERuneAnimationError.CreateStatus('animation ' + string(FName), Code);
end;

procedure TRuneAnimation.PlayTo(Target: Single; DurationMs: Cardinal);
begin Invoke(1,Target,DurationMs,nil) end;

procedure TRuneAnimation.Pause;
begin Invoke(2,0,0,nil) end;

procedure TRuneAnimation.Resume;
begin Invoke(3,0,0,nil) end;

procedure TRuneAnimation.Seek(Position: Single);
begin Invoke(4,Position,0,nil) end;

procedure TRuneAnimation.Stop;
begin Invoke(5,0,0,nil) end;

function TRuneAnimation.ReadState: TRuneAnimationState;
var V: TNativeAnimationInfo;
begin
  Invoke(0,0,0,@V);
  if V.Phase > Cardinal(Ord(High(TRuneAnimationPhase))) then
    raise ERuneAnimationError.CreateStatus('animation state', RUNE_BAD_DATA, 'Unknown native phase');
  Result.Phase := TRuneAnimationPhase(V.Phase);
  Result.Position := V.Position;
  Result.Target := V.Target;
  Result.RemainingMs := V.RemainingMs;
end;

procedure CheckRuneWindow(Code: Integer);
begin
  if Code <> RUNE_OK then raise ERuneWindowError.CreateStatus('Rune window', Code);
end;

procedure CheckRune(const Operation: string; Code: Integer);
begin
  case Code of
    RUNE_OK: Exit;
    RUNE_BAD_ARGUMENT, RUNE_BAD_UTF8, RUNE_BAD_DATA, RUNE_BAD_TARGET, RUNE_BAD_RANGE:
      raise ERuneBridgeInputError.CreateStatus(Operation, Code);
    RUNE_IO_ERROR:
      raise ERuneBridgeIOError.CreateStatus(Operation, Code);
    RUNE_CONTROL_UNAVAILABLE:
      raise ERuneControlUnavailableError.CreateStatus(Operation, Code, 'Use a rune_bridge library with both control v1 entry points');
    RUNE_THEME_UNAVAILABLE:
      raise ERuneThemeUnavailableError.CreateStatus(Operation, Code, 'Use a rune_bridge library with both theme v1 entry points');
    RUNE_RIBBON_UNAVAILABLE:
      raise ERuneRibbonUnavailableError.CreateStatus(Operation, Code, 'Use a rune_bridge library with the complete Ribbon v1 API');
    RUNE_LAYOUT_UNAVAILABLE:
      raise ERuneLayoutUnavailableError.CreateStatus(Operation, Code,
        'The loaded Rune bridge lacks layout v1. Use the paired rune_bridge library');
    RUNE_FILL_UNAVAILABLE:
      raise ERuneFillUnavailableError.CreateStatus(Operation, Code, 'Upgrade the native bridge or enable the static fill import');
    RUNE_BUFFER_TOO_SMALL:
      raise ERuneBridgeBufferError.CreateStatus(Operation, Code);
  else
    raise ERuneBridgeError.CreateStatus(Operation, Code);
  end;
end;

function ReadRuneJson(ARead: TNativeJsonRead; AHost: PRuneHost; const AName: UTF8String;
  const Op: string): string;
const
  MaxReadAttempts = 8;
  // The host accepts 16 MiB text. JSON may expand each input byte to 6
  // characters (e.g. escaped ASCII control codes); reserve extra headroom.
  MaxReadJsonBytes = 128 * 1024 * 1024;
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
    raise ERuneBridgeInputError.CreateStatus(Op, RUNE_BAD_ARGUMENT,
      'a nonempty, NUL-free control name is required');
  Required := 0;
  CheckRune(Op + '(size)', ARead(AHost, PAnsiChar(AName), nil, 0, @Required));
  for Attempt := 1 to MaxReadAttempts do
  begin
    if (Required < 2) or (Required > MaxReadJsonBytes) then
      raise ERuneProtocolError.Create(Op + ' returned an invalid buffer size');
    Size := Required;
    SetLength(Data, Integer(Size));
    Code := ARead(AHost, PAnsiChar(AName), PAnsiChar(@Data[0]), Size, @Required);
    if Code <> RUNE_BUFFER_TOO_SMALL then Break;
    if Required <= Size then
      raise ERuneProtocolError.Create(Op + ' rejected a buffer without giving a larger size');
    if Attempt = MaxReadAttempts then
      raise ERuneProtocolError.Create(Op + ' changed size repeatedly; retry when the state settles');
  end;
  CheckRune(Op, Code);
  if (Required < 2) or (Required > Size) then
    raise ERuneProtocolError.Create(Op + ' returned an inconsistent byte count');
  if Data[Required-1] <> 0 then
    raise ERuneProtocolError.Create(Op + ' result is not NUL terminated');
  for I := 0 to Integer(Required)-2 do
    if Data[I] = 0 then raise ERuneProtocolError.Create(Op + ' result contains an embedded NUL');
  Utf8Length := Integer(Required) - 1;
{$IFDEF MSWINDOWS}
  WideLength := MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
    PAnsiChar(@Data[0]), Utf8Length, nil, 0);
  if WideLength <= 0 then raise ERuneProtocolError.Create(Op + ' returned invalid UTF-8');
  SetLength(Result, WideLength);
  if MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
    PAnsiChar(@Data[0]), Utf8Length, PWideChar(Result), WideLength) <> WideLength then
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

{$IFNDEF RUNE_BRIDGE_STATIC}
initialization
  BridgeLock := TCriticalSection.Create;
finalization
  // The native module remains resident until the process exits (handles, callbacks, workers).
  BridgeLock.Free;
{$ENDIF}
end.
