// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEmbedded;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  RuneBridge
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
    , RuneFpcFloatEnv
{$ENDIF}
    ;

type
  /// <summary>Native child surface descriptor shared by the typed API and the C ABI.</summary>
  TRuneEmbedSurfaceV1 = RuneBridge.TRuneEmbedSurfaceV1;
  /// <summary>Generation-tagged wake notification; post to the UI loop even if called on the UI thread.</summary>
  TRuneEmbedWakeV1 = RuneBridge.TRuneEmbedWakeV1;
  /// <summary>One clipped popup rectangle in physical child pixels, right and bottom exclusive.</summary>
  TRuneEmbedPopupRectV1 = RuneBridge.TRuneEmbedPopupRectV1;
  /// <summary>Atomic bounded menu geometry and a logical whole-popup dismissal fence.</summary>
  TRuneEmbedPopupSnapshotV1 = RuneBridge.TRuneEmbedPopupSnapshotV1;
  /// <summary>Owner-local receipt of one actual installed native Ribbon mask, including the contracted strip.</summary>
  /// <remarks>Not a raw ABI record or a business receipt. Never synthesize one from a logical popup snapshot.
  /// Incarnation is nonzero only while the presenter owns this exact physical mask; it is never recycled.</remarks>
  TRuneAppliedRibbonMask = record
    Snapshot: TRuneEmbedPopupSnapshotV1;
    Strip: TRuneEmbedPopupRectV1;
    Window: NativeUInt;
    Attachment: UInt64;
    Incarnation: UInt64;
    InputEpoch: UInt64;
  end;
  /// <summary>Exact native-owner close attestation; invalidation never commits owner checked state.</summary>
  TRunePopupDismissCause = (rpcInvalidated, rpcOutsideObserved, rpcOwnerDeactivated);

  /// <summary>Outcome of one on-demand frame. It is not a measurement of monitor scanout.</summary>
  TRuneEmbedFrameResult = record
    /// <summary>Bit set for a drawn frame, an active animation, or a close request (see RUNE_EMBED_* flags).</summary>
    Flags: Cardinal;
    /// <summary>Milliseconds to the next one-shot wake, or RUNE_EMBED_IDLE for no timer.</summary>
    NextMs: Cardinal;
  end;

const
  /// <summary>A Rune frame was drawn.</summary>
  RUNE_EMBED_DREW = 1;
  /// <summary>The embedded runtime reports active animation.</summary>
  RUNE_EMBED_ANIMATING = 2;
  /// <summary>The embedded runtime requested a host close. Let the toolkit apply its close policy.</summary>
  RUNE_EMBED_HOST_CLOSE = 4;
  /// <summary>No timer should remain armed. Actual model/input changes can post a new wake.</summary>
  RUNE_EMBED_IDLE = Cardinal($FFFFFFFF);
  /// <summary>Shift key is down.</summary>
  RUNE_EMBED_SHIFT = 1;
  /// <summary>Control key is down.</summary>
  RUNE_EMBED_CTRL = 2;
  /// <summary>Alt key is down.</summary>
  RUNE_EMBED_ALT = 4;
  /// <summary>Meta/Super/Windows key is down.</summary>
  RUNE_EMBED_META = 8;
  /// <summary>The physical key event is an auto-repeat.</summary>
  RUNE_EMBED_REPEAT = 16;

type
  /// <summary>Original logical family of an actual paired native printable key edge.</summary>
  TRuneNativeKeyFamily = (rnkText,rnkCommand,rnkNoLogical);
  /// <summary>Opt-in native V2 detail. OrdinaryBoundary proves a new input boundary, not an edit or source effect.</summary>
  TRuneNativeInputAdmission=(niaNone,niaB1,niaOrdinaryBoundary);
  /// <summary>Borrowed pointer to the optional native admission result detail.</summary>
  PRuneNativeInputAdmission=^TRuneNativeInputAdmission;

  /// <summary>One observed toolkit input event, tied to its exact session and attachment.</summary>
  /// <remarks>Obtain once at actual native input ingestion and pass the same value
  /// to any attempted delivery. Do not promote manual input or mint a new stamp
  /// for a retry. A copied stamp cannot be delivered twice.</remarks>
  TRuneNativeInputStamp = record
  private
    FSessionId, FSequence, FObservedTimeMs: UInt64;
    FGeneration: Cardinal;
  end;

  /// <summary>Negative-only local witness for one actual strict primary pair.
  /// Not a raw ABI record, proposal, claim, or authority. The real owner-cell
  /// actor must independently accept the exact native glyph hit.</summary>
  TRuneHeaderFilterNativeWitness=record
    Host:PRuneHost;
    Adapter,Child:NativeUInt;
    Attachment,Session,Epoch,AdmissionEpoch:UInt64;
    Generation:Cardinal;
  end;
  /// <summary>SDK-only callback capturing the exact current local header-filter primary pair witness.</summary>
  TRuneHeaderFilterCapture=function(out W:TRuneHeaderFilterNativeWitness):Boolean of object;
  /// <summary>SDK-only callback checking whether the same captured header-filter witness remains current.</summary>
  TRuneHeaderFilterCurrent=function(const W:TRuneHeaderFilterNativeWitness):Boolean of object;

  /// <summary>Nonreused controller-local admission/registration stamp. Cut on
  /// every owner gate/invalidation/registration change, even after terminal.
  /// It never makes a native witness or actor claim.</summary>
  TRuneHeaderFilterAdmissionFence=record
  private
    FEpoch:UInt64;
  public
    /// <summary>Advance the nonreused local admission epoch and invalidate earlier witnesses.</summary>
    procedure Cut;
    /// <summary>Compare the exact nonzero local admission epoch.</summary>
    function Matches(Epoch:UInt64):Boolean;
    /// <summary>Current controller-local admission epoch, zero only when exhausted.</summary>
    property Epoch:UInt64 read FEpoch;
  end;

  /// <summary>Adapter-local negative continuity; pure field updates only.
  /// An exhausted epoch is terminal. No state here creates a source receipt.</summary>
  TRuneHeaderFilterPairFence=record
  private
    FEpoch:UInt64;
    FPhase:Byte;
  public
    /// <summary>Initialize the local negative primary-pair continuity ledger.</summary>
    procedure Initialize;
    /// <summary>Retire the earlier local primary pair and advance its nonreused epoch.</summary>
    procedure Cut;
    /// <summary>Start bookkeeping for the actual primary Down and return its local ticket.</summary>
    function BeginDown:UInt64;
    /// <summary>Record that the matching actual Down was accepted by the native adapter.</summary>
    procedure DownAccepted(Ticket:UInt64);
    /// <summary>Begin the matching Up only after the exact Down has completed.</summary>
    function BeginUp:UInt64;
    /// <summary>Record passage of the exact Up into the raw native call.</summary>
    procedure RawUp(Ticket:UInt64);
    /// <summary>Record the actual raw Up result or retire the local continuity.</summary>
    procedure RawReturn(Ticket:UInt64;Handled:Boolean);
    /// <summary>Expect the normal redundant capture release only after the matching handled Up.</summary>
    function ExpectRelease(Ticket:UInt64):Boolean;
    /// <summary>Record only the exact expected normal capture release edge.</summary>
    function ObserveRelease:Boolean;
    /// <summary>Finish the exact local primary edge and retire invalid continuity.</summary>
    procedure Finish(Ticket:UInt64);
    /// <summary>Check whether the current outer Down is still in its initial ingress phase.</summary>
    function DownOuter:Boolean;
    /// <summary>Check whether the exact local primary Up is in the raw callback capture phase.</summary>
    function Capturable(Ticket:UInt64):Boolean;
    /// <summary>Check the exact completed current local primary ticket; not an actor claim.</summary>
    function Current(Ticket:UInt64):Boolean;
    /// <summary>Current nonreused local pair epoch, zero on exhaustion.</summary>
    property Epoch:UInt64 read FEpoch;
  end;

  /// <summary>UI-thread owner of an embedded Rune GPU layer. The host and toolkit drawable are borrowed.</summary>
  /// <remarks>Use one real native child drawable per binding. Call Unbind before its destruction and
  /// Close before destroying the host. The callback only posts a tagged wake; on the UI thread discard
  /// old session/generation pairs. No event pump is started by this class. Keep callback context alive
  /// until successful Unbind/Close. Embedded calls from a synchronous event handler are busy; post them
  /// to the UI loop. Normal host model patches are permitted by the native event contract.
  /// Call Close explicitly before FreeAndNil, especially from teardown code that can be reentered.</remarks>
  TRuneEmbeddedSession = class
  private
    FSessionId: UInt64;
    FGeneration: Cardinal;
    FNativeSequence: UInt64;
    FOwnerThread: NativeUInt;
    FInCall: Boolean;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
    FFloatEnv: TRuneFpcFloatEnvironment;
{$ENDIF}
    procedure CheckAvailable(const Op: string);
    procedure CheckTextInput;
    procedure EnterCall(const Op: string);
    procedure LeaveCall;
    procedure RequireSession(const Op: string; Bound: Boolean);
    procedure ValidatePopupSnapshot(const Snapshot: TRuneEmbedPopupSnapshotV1);
    function DispatchInput(var E: TRuneEmbedInputV1): Boolean;
    function DispatchNativeInput(var E: TRuneEmbedInputV1; const Stamp: TRuneNativeInputStamp;
      Origin, Button, Flags: Cardinal; PointerId: UInt64; AAdmitted:PRuneNativeInputAdmission=nil): Boolean;
    function CommitTextCore(const AText: UnicodeString; const Stamp: TRuneNativeInputStamp; Origin: Cardinal;
      AAdmitted:PRuneNativeInputAdmission=nil): Boolean;
    function PreeditCore(const AText: UnicodeString; ACaretUtf8ByteOffset: Integer;
      const Stamp: TRuneNativeInputStamp; Origin: Cardinal; AAdmitted:PRuneNativeInputAdmission=nil): Boolean;
    function PointerEvent(Kind: Cardinal; X, Y, DX, DY: Single; Modifiers: Cardinal): Boolean;
    function FlagEvent(Kind, Code: Cardinal): Boolean;
    function TextEvent(Kind, Code, Modifiers: Cardinal; const Bytes: UTF8String): Boolean;
    function TextEventCore(Kind, Code, Modifiers: Cardinal; const Bytes: UTF8String;
      const Stamp: TRuneNativeInputStamp; Origin: Cardinal; AAdmitted:PRuneNativeInputAdmission=nil): Boolean;
    function PairedKeyCore(const AStamp:TRuneNativeInputStamp;ADown:Boolean;
      const AKey:UnicodeString;AModifiers,AVirtualKey,AScan:Cardinal;AFamily:TRuneNativeKeyFamily;
      AAdmitted:PRuneNativeInputAdmission):Boolean;
  public
    /// <summary>Borrow the loaded host and the current drawable; open the layer without running another message loop.</summary>
    constructor Create(AHost: PRuneHost; const ASurface: TRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer);
    /// <summary>Close on the owner thread before permitting destruction. A failed close must be retried, not ignored.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Resume a detached session on a replacement native drawable, preserving runtime state.</summary>
    procedure Bind(const ASurface: TRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer);
    /// <summary>Detach and disarm callbacks before the toolkit releases its child handle; safe to repeat while detached.</summary>
    procedure Unbind;
    /// <summary>Close a bound or detached session; safe to repeat. On error ownership and ID remain intact.</summary>
    procedure Close;
    /// <summary>Update physical dimensions (0..32768) and finite scale (at least 1 pixel per DIP). A zero extent suspends drawing.</summary>
    procedure Resize(AWidthPx, AHeightPx: Cardinal; AScale: Single);
    /// <summary>Process one frame. Respect visibility, result flags and the one-shot deadline; never continuously poll.</summary>
    function Frame: TRuneEmbedFrameResult;
    /// <summary>Explicitly enable or disable bounded popup geometry on a Win64 embedded session.</summary>
    /// <remarks>Disabled by default. This is not a second window or second model.
    /// Other platforms report ERuneBridgeUnsupportedError. The native owner is
    /// responsible for clipping and input policy; ordinary hosts must leave it disabled.</remarks>
    procedure EnablePopupGeometry(AEnabled: Boolean);
    /// <summary>Copy current actual frame geometry and logical popup identity atomically.</summary>
    /// <remarks>Only Presented carries rectangles; Pending is not permission to
    /// expose a larger native region. Coordinates are physical child pixels, not DIPs.
    /// Do not use this witness to synthesize clicks or authorize row actions.</remarks>
    function ReadPopupGeometry: TRuneEmbedPopupSnapshotV1;
    /// <summary>Dismiss the expected whole plain-menu gesture once without replaying a click.</summary>
    /// <remarks>Session, attachment and viewport must still match. A closed or
    /// replaced popup token is an idempotent false result. An older drawn-frame
    /// serial of the same still-open root is allowed for outside dismissal only.</remarks>
    function DismissPopup(const Witness: TRuneEmbedPopupSnapshotV1): Boolean;
    /// <summary>Close the exact actually applied popup due to a genuine observed native owner event.</summary>
    /// <remarks>OutsideObserved and OwnerDeactivated attest true native events; never use them for layout/fault
    /// invalidation or to manufacture an owner action. Requires same current native session and applied witness.</remarks>
    function DismissPopupObserved(const Witness:TRuneEmbedPopupSnapshotV1; Cause:TRunePopupDismissCause):Boolean;
    /// <summary>Capture one toolkit-observed input identity before delivering it.</summary>
    /// <param name="AObservedTimeMs">Monotonic native ingress time in milliseconds, not a wall clock.</param>
    /// <remarks>Toolkit adapters only; do not call for synthesized legacy input or reuse for another event.
    /// Sequence exhaustion is an error. A rebind starts a new generation and sequence.</remarks>
    function CaptureNativeInput(AObservedTimeMs: UInt64): TRuneNativeInputStamp;
    /// <summary>Deliver one actual toolkit mouse event (kinds 1 through 6).</summary>
    /// <remarks>Coordinates are logical DIPs. ACaptured is an observed native capture fact, not a request.
    /// ANativeDoubleDown is true only for an actual OS-classified primary double-click Down.
    /// A failed or stale call must never be delivered through the manual V1 path.</remarks>
    function NativePointerEvent(const AStamp: TRuneNativeInputStamp; AKind: Cardinal;
      AX, AY, ADX, ADY: Single; AModifiers: Cardinal; ACaptured: Boolean; ANativeDoubleDown:Boolean=False): Boolean;
    /// <summary>Deliver one physical logical key edge. This does not commit text.</summary>
    function NativeKeyEvent(const AStamp: TRuneNativeInputStamp; ADown: Boolean;
      const AKey: UnicodeString; AModifiers: Cardinal = 0): Boolean;overload;
    /// <summary>Opt-in exact native B1 admission; function result remains the ordinary handled/fallback bit.</summary>
    function NativeKeyEvent(const AStamp:TRuneNativeInputStamp;ADown:Boolean;
      const AKey:UnicodeString;AModifiers:Cardinal;out AAdmitted:TRuneNativeInputAdmission):Boolean;overload;
    /// <summary>Deliver one actual physical printable key edge with VK/scan and original logical family.</summary>
    /// <remarks>Trusted toolkit ingress only. Current modifiers remain truthful; AVirtualKey 1..255, AScan 1..511 with nonzero low byte and bit 8 extended. Text/Command carry one non-control non-space scalar; NoLogical carries empty text for a real dead/ambiguous key or blocked exact repeat. Never mix code-zero printable input and paired input in one native focus/cancel scope (named keys and literal ASCII space remain ordinary). On lost physical continuity, cancel native input before any later key; never manufacture stale/retried or unmatched edges.</remarks>
    function NativePairedKeyEvent(const AStamp:TRuneNativeInputStamp;ADown:Boolean;
      const AKey:UnicodeString;AModifiers,AVirtualKey,AScan:Cardinal;AFamily:TRuneNativeKeyFamily):Boolean;overload;
    /// <summary>Deliver one actual paired physical key edge with separate exact native admission detail; result remains handled or fallback.</summary>
    function NativePairedKeyEvent(const AStamp:TRuneNativeInputStamp;ADown:Boolean;
      const AKey:UnicodeString;AModifiers,AVirtualKey,AScan:Cardinal;AFamily:TRuneNativeKeyFamily;
      out AAdmitted:TRuneNativeInputAdmission):Boolean;overload;
    /// <summary>Deliver one observed OS text or IME commit, distinct from physical key input.</summary>
    function NativeCommitText(const AStamp: TRuneNativeInputStamp; const AText: UnicodeString;
      AFromIme: Boolean = False): Boolean;overload;
    /// <summary>Deliver one actual text or IME commit, with independent native admission detail for the exact observation.</summary>
    function NativeCommitText(const AStamp:TRuneNativeInputStamp;const AText:UnicodeString;
      AFromIme:Boolean;out AAdmitted:TRuneNativeInputAdmission):Boolean;overload;
    /// <summary>Deliver observed IME preedit, with a UTF-8 caret byte boundary or -1.</summary>
    function NativeIMEPreedit(const AStamp: TRuneNativeInputStamp; const AText: UnicodeString;
      ACaretUtf8ByteOffset: Integer = -1): Boolean;overload;
    /// <summary>Deliver observed IME preedit with separate exact native admission detail and UTF-8 caret boundary.</summary>
    function NativeIMEPreedit(const AStamp:TRuneNativeInputStamp;const AText:UnicodeString;
      ACaretUtf8ByteOffset:Integer;out AAdmitted:TRuneNativeInputAdmission):Boolean;overload;
    /// <summary>Native adapter only: one actual IME START observation; true only for the exact focused B1 editor.</summary>
    function NativeIMEStart(const AStamp:TRuneNativeInputStamp):Boolean;overload;
    /// <summary>Deliver one actual IME START with separate exact native admission detail; no synthetic composition.</summary>
    function NativeIMEStart(const AStamp:TRuneNativeInputStamp;out AAdmitted:TRuneNativeInputAdmission):Boolean;overload;
    /// <summary>Deliver observed IME cancellation or native focus/visibility/appearance (kinds 11 through 14).</summary>
    function NativeFlagEvent(const AStamp: TRuneNativeInputStamp; AKind, ACode: Cardinal): Boolean;
    /// <summary>Actual IME End only, with scoped admission detail and ordinary handled result.</summary>
    function NativeIMEEnd(const AStamp:TRuneNativeInputStamp;out AAdmitted:TRuneNativeInputAdmission):Boolean;
    /// <summary>Send a pointer move. All coordinates and wheel deltas are local logical DIPs.</summary>
    function PointerMove(AX, AY: Single; AModifiers: Cardinal = 0): Boolean;
    /// <summary>Send a primary-button press at a local DIP position.</summary>
    function PointerDown(AX, AY: Single; AModifiers: Cardinal = 0): Boolean;
    /// <summary>Send a primary-button release at a local DIP position.</summary>
    function PointerUp(AX, AY: Single; AModifiers: Cardinal = 0): Boolean;
    /// <summary>Notify that the pointer left the child drawable.</summary>
    function PointerLeave: Boolean;
    /// <summary>Cancel any captured primary pointer sequence.</summary>
    function CaptureLost: Boolean;
    /// <summary>Dispatch one wheel movement; return false to permit normal toolkit handling.</summary>
    function Wheel(AX, AY, ADX, ADY: Single; AModifiers: Cardinal = 0): Boolean;
    /// <summary>Send a physical key (Tab, ArrowLeft, F1, or one Unicode scalar). Does not insert text.</summary>
    function KeyDown(const AKey: UnicodeString; AModifiers: Cardinal = 0): Boolean;
    /// <summary>Release a physical key. Let the toolkit traverse focus when Tab is unhandled.</summary>
    function KeyUp(const AKey: UnicodeString; AModifiers: Cardinal = 0): Boolean;
    /// <summary>Commit OS text once, separately from physical keys. C0 and DEL controls are excluded.</summary>
    /// <remarks>This convenience method discards all C0 characters, including LF and Tab, and DEL so native
    /// character messages cannot duplicate Enter or Tab navigation. It is not a general multiline paste API.
    /// Use the toolkit/renderer clipboard path for paste; a custom adapter handling a confirmed multiline
    /// IME commit can use the length-counted raw rune_bridge_embed_input_v1 call, whose commit kind permits LF and Tab.</remarks>
    function CommitText(const AText: UnicodeString): Boolean;
    /// <summary>Set IME preedit without committing. Optional caret is a zero-based UTF-8 byte boundary, -1 when unknown.</summary>
    function IMEPreedit(const AText: UnicodeString; ACaretUtf8ByteOffset: Integer = -1): Boolean;
    /// <summary>Discard IME composition without inserting text.</summary>
    function IMECancel: Boolean;
    /// <summary>Notify the embedded runtime of toolkit focus gain/loss.</summary>
    procedure SetFocused(AValue: Boolean);
    /// <summary>Hide/show the drawable; cancel the toolkit's outstanding one-shot timer when hiding.</summary>
    procedure SetVisible(AValue: Boolean);
    /// <summary>Notify Rune of the OS appearance for its System theme; does not replace an explicit theme.</summary>
    procedure SystemThemeChanged(ADark: Boolean);
    /// <summary>Owner-thread session ID, stable across rebinds and zero after successful close.</summary>
    property SessionId: UInt64 read FSessionId;
    /// <summary>Current binding generation, or zero while detached/closed. Ignore stale queued notifications.</summary>
    property Generation: Cardinal read FGeneration;
  end;

/// <summary>Encode the exact toolkit-applied or externally revoked native mask; ordinary source actions use distinct receipt operations.</summary>
/// <remarks>Only the native presenter calls this after physical validation. No source mutation or popup opening is implied.</remarks>
function RuneRibbonMaskRequest(const Mask: TRuneAppliedRibbonMask; Revoke: Boolean): TRuneRibbonSourceClaimV1;
/// <summary>Local nonrenewing actual-frame floor: changed native input epoch needs a strictly newer actual frame.</summary>
/// <remarks>The last successful native ACK is data-only and survives local active-mask clearing. Not a source authorization.</remarks>
function RuneRibbonMaskFresh(const Last, Next: TRuneAppliedRibbonMask): Boolean;

/// <summary>Decode one matching native V2 result without conflating toolkit handled and opt-in B1 admission.</summary>
function RuneDecodeNativeInputResult(Requested:Boolean;Value:Cardinal;out Handled:Boolean;
  out Admitted:TRuneNativeInputAdmission):Boolean;
/// <summary>Describe a borrowed Win32 child HWND; nonzero physical dimensions up to 32768 and finite scale of at least 1 are required at bind.</summary>
function RuneEmbedWin32(AWindow: NativeUInt; AWidthPx, AHeightPx: Cardinal; AScale: Single): TRuneEmbedSurfaceV1;
/// <summary>Describe a borrowed Xlib Display* and drawable Window. Use physical dimensions 1..32768 and finite scale of at least 1. A GTK widget pointer is not an XID.</summary>
function RuneEmbedXlib(ADisplay, AWindow: NativeUInt; AWidthPx, AHeightPx: Cardinal; AScale: Single): TRuneEmbedSurfaceV1;

implementation


uses
  RuneErrors, RuneWireUtf8
{$IFNDEF FPC}, System.SyncObjs{$ENDIF}
{$IF DEFINED(MSWINDOWS)}
    , {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}
{$ELSE}
{$IFNDEF FPC}, System.Classes{$ENDIF}
{$ENDIF}
    ;

var NextHeaderFilterAdmission:Int64;

function RuneDecodeNativeInputResult(Requested:Boolean;Value:Cardinal;out Handled:Boolean;
  out Admitted:TRuneNativeInputAdmission):Boolean;
begin
  Handled:=False;Admitted:=niaNone;
  Result:=((Value and not Cardinal(7))=0) and ((Value and 6)<>6) and
    (Requested or ((Value and 6)=0));
  if Result then begin
    Handled:=(Value and 1)<>0;
    if (Value and 2)<>0 then Admitted:=niaB1
    else if (Value and 4)<>0 then Admitted:=niaOrdinaryBoundary
  end
end;

function AllocateHeaderFilterAdmission:UInt64;
var Old,NewValue,Seen:Int64;
begin
  Result:=0;
  repeat
    {$IFDEF FPC}Old:=InterlockedCompareExchange64(NextHeaderFilterAdmission,0,0);
    {$ELSE}Old:=TInterlocked.CompareExchange(NextHeaderFilterAdmission,Int64(0),Int64(0));{$ENDIF}
    if (Old<0)or(Old=High(Int64))then Exit; // terminal exhaustion, no wrap
    NewValue:=Old+1;
    {$IFDEF FPC}Seen:=InterlockedCompareExchange64(NextHeaderFilterAdmission,NewValue,Old);
    {$ELSE}Seen:=TInterlocked.CompareExchange(NextHeaderFilterAdmission,NewValue,Old);{$ENDIF}
  until Seen=Old;
  Result:=UInt64(NewValue)
end;

procedure TRuneHeaderFilterAdmissionFence.Cut;
begin FEpoch:=AllocateHeaderFilterAdmission end;
function TRuneHeaderFilterAdmissionFence.Matches(Epoch:UInt64):Boolean;
begin Result:=(Epoch<>0)and(Epoch=FEpoch)end;

procedure TRuneHeaderFilterPairFence.Initialize;
begin FEpoch:=1;FPhase:=0 end;
procedure TRuneHeaderFilterPairFence.Cut;
begin
  FPhase:=0;
  if FEpoch<>0 then
    if FEpoch=High(UInt64) then FEpoch:=0 else Inc(FEpoch)
end;
function TRuneHeaderFilterPairFence.BeginDown:UInt64;
begin Cut;Result:=FEpoch;if Result<>0 then FPhase:=1 end;
procedure TRuneHeaderFilterPairFence.DownAccepted(Ticket:UInt64);
begin if (Ticket<>0)and(Ticket=FEpoch)and(FPhase=1)then FPhase:=2 end;
function TRuneHeaderFilterPairFence.BeginUp:UInt64;
begin
  Result:=0;
  if (FEpoch<>0)and(FPhase=3)then begin FPhase:=4;Result:=FEpoch end
  else Cut
end;
procedure TRuneHeaderFilterPairFence.RawUp(Ticket:UInt64);
begin if (Ticket<>0)and(Ticket=FEpoch)and(FPhase=4)then FPhase:=5 end;
procedure TRuneHeaderFilterPairFence.RawReturn(Ticket:UInt64;Handled:Boolean);
begin
  if (Ticket=0)or(Ticket<>FEpoch)then Exit;
  if Handled and(FPhase=5)then FPhase:=6 else Cut
end;
function TRuneHeaderFilterPairFence.ExpectRelease(Ticket:UInt64):Boolean;
begin Result:=(Ticket<>0)and(Ticket=FEpoch)and(FPhase=6);if Result then FPhase:=7 end;
function TRuneHeaderFilterPairFence.ObserveRelease:Boolean;
begin Result:=(FEpoch<>0)and(FPhase=7);if Result then FPhase:=8 end;
procedure TRuneHeaderFilterPairFence.Finish(Ticket:UInt64);
begin
  if (Ticket=0)or(Ticket<>FEpoch)then Exit;
  case FPhase of
    2:FPhase:=3; // actual accepted Down, full native outer ended
    8:FPhase:=9; // actual accepted Up, exact own release, full outer ended
  else Cut end
end;
function TRuneHeaderFilterPairFence.DownOuter:Boolean;
begin Result:=(FEpoch<>0)and(FPhase=1)end;
function TRuneHeaderFilterPairFence.Capturable(Ticket:UInt64):Boolean;
begin Result:=(Ticket<>0)and(Ticket=FEpoch)and(FPhase=5)end;
function TRuneHeaderFilterPairFence.Current(Ticket:UInt64):Boolean;
begin Result:=(Ticket<>0)and(Ticket=FEpoch)and(FPhase=9)end;

function UIThreadIdentity: NativeUInt; inline;
begin
{$IF DEFINED(MSWINDOWS)}
  Result := GetCurrentThreadId;
{$ELSEIF DEFINED(FPC)}
  Result := System.GetCurrentThreadID;
{$ELSE}
  Result := TThread.CurrentThread.ThreadID;
{$ENDIF}
end;

function MakeSurface(Kind: Cardinal; Display, Window: NativeUInt; WidthPx, HeightPx: Cardinal; Scale: Single): TRuneEmbedSurfaceV1;
begin
  Result := Default (TRuneEmbedSurfaceV1);
  Result.Size := SizeOf(Result);
  Result.Kind := Kind;
  Result.Display := Display;
  Result.Window := Window;
  Result.WidthPx := WidthPx;
  Result.HeightPx := HeightPx;
  Result.Scale := Scale;
end;

function RuneRibbonMaskFresh(const Last,Next:TRuneAppliedRibbonMask):Boolean;
begin
  if (Next.Incarnation=0) or (Next.InputEpoch=0) or (Next.Snapshot.Frame=0) then Exit(False);
  if (Last.Incarnation=0) or (Last.Window<>Next.Window) or (Last.Attachment<>Next.Attachment) or
    (Last.Snapshot.Session<>Next.Snapshot.Session) or (Last.Snapshot.Generation<>Next.Snapshot.Generation) or
    (Last.Snapshot.Viewport<>Next.Snapshot.Viewport) then Exit(True);
  if Next.InputEpoch<>Last.InputEpoch then
    Result:=(Next.InputEpoch>Last.InputEpoch) and (Next.Snapshot.Frame>Last.Snapshot.Frame)
  else Result:=Next.Snapshot.Frame>=Last.Snapshot.Frame
end;

function RuneRibbonMaskRequest(const Mask: TRuneAppliedRibbonMask; Revoke: Boolean): TRuneRibbonSourceClaimV1;
var S: TRuneEmbedPopupSnapshotV1;
begin
  S:=Mask.Snapshot;
  if (Mask.Incarnation=0) or (Mask.InputEpoch=0) or (Mask.Window=0) or (Mask.Attachment=0) or (S.Size<>SizeOf(S)) or
    (S.Session=0) or (S.Generation=0) or (S.Viewport=0) or (S.Frame=0) or
    (Mask.Strip.Left>=Mask.Strip.Right) or (Mask.Strip.Top>=Mask.Strip.Bottom) or
    (Mask.Strip.Right>S.WidthPx) or (Mask.Strip.Bottom>S.HeightPx) or
    (Mask.Strip.Right>Cardinal(High(Integer))) or (Mask.Strip.Bottom>Cardinal(High(Integer))) or
    not (((S.Status=RUNE_EMBED_POPUP_CLOSED) and (S.Popup=0) and (S.RectCount=0)) or
         ((S.Status=RUNE_EMBED_POPUP_PRESENTED) and (S.Popup<>0) and (S.RectCount>0) and (S.RectCount<=33))) then
    raise ERuneProtocolError.Create('Invalid applied Ribbon mask identity or physical strip');
  Result:=Default(TRuneRibbonSourceClaimV1);
  Result.StructSize:=SizeOf(Result);if Revoke then Result.Operation:=7 else Result.Operation:=6;
  Result.NativeSession:=S.Session;Result.NativeBinding:=S.Generation;
  Result.NativeViewport:=S.Viewport;Result.NativeFrame:=S.Frame;Result.NativePopup:=S.Popup;
  Result.StripLeft:=Mask.Strip.Left;Result.StripTop:=Mask.Strip.Top;
  Result.StripRight:=Mask.Strip.Right;Result.StripBottom:=Mask.Strip.Bottom
end;

function RuneEmbedWin32(AWindow: NativeUInt; AWidthPx, AHeightPx: Cardinal; AScale: Single): TRuneEmbedSurfaceV1;
begin
  Result := MakeSurface(1, 0, AWindow, AWidthPx, AHeightPx, AScale);
end;

function RuneEmbedXlib(ADisplay, AWindow: NativeUInt; AWidthPx, AHeightPx: Cardinal; AScale: Single): TRuneEmbedSurfaceV1;
begin
  Result := MakeSurface(2, ADisplay, AWindow, AWidthPx, AHeightPx, AScale);
end;

procedure TRuneEmbeddedSession.CheckAvailable(const Op: string);
begin
  if FOwnerThread <> UIThreadIdentity then
    raise ERuneBridgeThreadError.CreateStatus(Op, RUNE_WRONG_THREAD, 'use the session owner thread');
  if FInCall then
    raise ERuneBridgeBusyError.CreateStatus(Op, RUNE_BUSY, 'defer embedded calls until the event handler has returned');
end;

procedure TRuneEmbeddedSession.CheckTextInput;
begin
  { Check identity/lifecycle before allocating or validating caller text, just as
    for pointer input. An invalid string cannot mask a wrong-thread/busy error. }
  CheckAvailable('embed input');
  RequireSession('embed input', True);
end;

procedure TRuneEmbeddedSession.EnterCall(const Op: string);
begin
  CheckAvailable(Op);
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
  FFloatEnv := EnterRuneFpcFloatEnvironment;
{$ENDIF}
  FInCall := True;
end;

procedure TRuneEmbeddedSession.LeaveCall;
begin
  FInCall := False;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}
  LeaveRuneFpcFloatEnvironment(FFloatEnv);
{$ENDIF}
end;

procedure TRuneEmbeddedSession.RequireSession(const Op: string; Bound: Boolean);
begin
  if FSessionId = 0 then
    raise ERuneBridgeInputError.CreateStatus(Op, RUNE_BAD_TARGET, 'session is closed');
  if Bound and (FGeneration = 0) then
    raise ERuneBridgeInputError.CreateStatus(Op, RUNE_BAD_TARGET, 'session is detached');
end;

constructor TRuneEmbeddedSession.Create(AHost: PRuneHost; const ASurface: TRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer);
var
  Id: UInt64;
  Gen: Cardinal;
begin
  inherited Create;
  FOwnerThread := UIThreadIdentity;
  if (AHost = nil) or not Assigned(AWake) then
    raise ERuneBridgeInputError.CreateStatus('embed open', RUNE_BAD_ARGUMENT, 'host and wake callback are required');
  Id := 0;
  Gen := 0;
  EnterCall('embed open');
  try
    CheckRune('embed open', rune_bridge_embed_open_v1(AHost, @ASurface, AWake, ACtx, @Id, @Gen));
    FSessionId := Id;
    FGeneration := Gen;
  finally
    LeaveCall;
  end;
end;

procedure TRuneEmbeddedSession.BeforeDestruction;
begin
  if FSessionId <> 0 then
    Close;
  inherited;
end;

procedure TRuneEmbeddedSession.Bind(const ASurface: TRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer);
var
  Gen: Cardinal;
begin
  EnterCall('embed bind');
  try
    RequireSession('embed bind', False);
    if FGeneration <> 0 then
      raise ERuneBridgeBusyError.CreateStatus('embed bind', RUNE_BUSY, 'unbind the existing child surface first');
    if not Assigned(AWake) then
      raise ERuneBridgeInputError.CreateStatus('embed bind', RUNE_BAD_ARGUMENT, 'wake callback is required');
    Gen := 0;
    CheckRune('embed bind', rune_bridge_embed_bind_v1(FSessionId, @ASurface, AWake, ACtx, @Gen));
    FGeneration := Gen;
    FNativeSequence := 0;
  finally
    LeaveCall;
  end;
end;

procedure TRuneEmbeddedSession.Unbind;
begin
  EnterCall('embed unbind');
  try
    RequireSession('embed unbind', False);
    if FGeneration = 0 then
      Exit;
    CheckRune('embed unbind', rune_bridge_embed_unbind_v1(FSessionId));
    FGeneration := 0;
  finally
    LeaveCall;
  end;
end;

procedure TRuneEmbeddedSession.Close;
begin
  EnterCall('embed close');
  try
    if FSessionId = 0 then
      Exit;
    CheckRune('embed close', rune_bridge_embed_close_v1(FSessionId));
    FSessionId := 0;
    FGeneration := 0;
  finally
    LeaveCall;
  end;
end;

procedure TRuneEmbeddedSession.Resize(AWidthPx, AHeightPx: Cardinal; AScale: Single);
begin
  EnterCall('embed resize');
  try
    RequireSession('embed resize', True);
    CheckRune('embed resize', rune_bridge_embed_resize_v1(FSessionId, AWidthPx, AHeightPx, AScale));
  finally
    LeaveCall;
  end;
end;

function TRuneEmbeddedSession.Frame: TRuneEmbedFrameResult;
begin
  EnterCall('embed frame');
  try
    RequireSession('embed frame', True);
    Result.Flags := 0;
    Result.NextMs := RUNE_EMBED_IDLE;
    CheckRune('embed frame', rune_bridge_embed_frame_v1(FSessionId, @Result.Flags, @Result.NextMs));
  finally
    LeaveCall;
  end;
end;

procedure TRuneEmbeddedSession.ValidatePopupSnapshot(const Snapshot: TRuneEmbedPopupSnapshotV1);
var
  I: Integer;
  Bits: Cardinal;
  R: TRuneEmbedPopupRectV1;
begin
  Move(Snapshot.Scale, Bits, SizeOf(Bits));
  if (SizeOf(Snapshot) <> 592) or (Snapshot.Size <> SizeOf(Snapshot)) or
    (Snapshot.Reserved <> 0) or (Snapshot.Session <> FSessionId) or
    (Snapshot.Generation <> FGeneration) or (Snapshot.Viewport = 0) or
    (Snapshot.Status > RUNE_EMBED_POPUP_UNSUPPORTED) or (Snapshot.RectCount > 33) or
    (Snapshot.WidthPx > 32768) or (Snapshot.HeightPx > 32768) or
    ((Bits and $7F800000) = $7F800000) or (Snapshot.Scale < 1.0) then
    raise ERuneProtocolError.Create('Invalid embedded popup geometry envelope');
  case Snapshot.Status of
    RUNE_EMBED_POPUP_CLOSED, RUNE_EMBED_POPUP_UNSUPPORTED:
      if (Snapshot.RectCount <> 0) or (Snapshot.Popup <> 0) then
        raise ERuneProtocolError.Create('Inactive embedded popup has rectangles or a token');
    RUNE_EMBED_POPUP_PENDING:
      if (Snapshot.RectCount <> 0) or (Snapshot.Popup = 0) then
        raise ERuneProtocolError.Create('Pending embedded popup has invalid geometry');
    RUNE_EMBED_POPUP_PRESENTED:
      if (Snapshot.RectCount = 0) or (Snapshot.Popup = 0) or (Snapshot.Frame = 0) then
        raise ERuneProtocolError.Create('Presented embedded popup lacks a frame or identity');
  end;
  for I := Low(Snapshot.Rects) to High(Snapshot.Rects) do
  begin
    R := Snapshot.Rects[I];
    if Cardinal(I) < Snapshot.RectCount then
    begin
      if (R.Left >= R.Right) or (R.Top >= R.Bottom) or
        (R.Right > Snapshot.WidthPx) or (R.Bottom > Snapshot.HeightPx) then
        raise ERuneProtocolError.Create('Embedded popup rectangle exceeds the physical client');
    end
    else
      if (R.Left <> 0) or (R.Top <> 0) or (R.Right <> 0) or (R.Bottom <> 0) then
        raise ERuneProtocolError.Create('Unused embedded popup rectangle is not zero');
  end;
end;

procedure TRuneEmbeddedSession.EnablePopupGeometry(AEnabled: Boolean);
begin
  EnterCall('embed popup mode');
  try
    RequireSession('embed popup mode', True);
    CheckRune('embed popup mode', rune_bridge_embed_popup_mode_v1(FSessionId,
      FGeneration, Ord(AEnabled)));
  finally
    LeaveCall;
  end;
end;

function TRuneEmbeddedSession.ReadPopupGeometry: TRuneEmbedPopupSnapshotV1;
begin
  EnterCall('embed popup snapshot');
  try
    RequireSession('embed popup snapshot', True);
    Result := Default(TRuneEmbedPopupSnapshotV1);
    if SizeOf(Result) <> 592 then
      raise ERuneProtocolError.Create('Incompatible embedded popup snapshot size');
    CheckRune('embed popup snapshot', rune_bridge_embed_popup_snapshot_v1(FSessionId,
      FGeneration, @Result, SizeOf(Result)));
    ValidatePopupSnapshot(Result);
  finally
    LeaveCall;
  end;
end;

function TRuneEmbeddedSession.DismissPopup(const Witness: TRuneEmbedPopupSnapshotV1): Boolean;
var
  Changed: Cardinal;
begin
  EnterCall('embed popup dismiss');
  try
    RequireSession('embed popup dismiss', True);
    if (Witness.Session <> FSessionId) or (Witness.Generation <> FGeneration) then
      raise ERuneBridgeInputError.CreateStatus('embed popup dismiss', RUNE_STALE,
        'the popup belongs to a different attachment');
    ValidatePopupSnapshot(Witness);
    if Witness.Popup = 0 then
      Exit(False);
    Changed := 0;
    CheckRune('embed popup dismiss', rune_bridge_embed_popup_dismiss_v1(FSessionId,
      FGeneration, Witness.Viewport, Witness.Frame, Witness.Popup, @Changed));
    if Changed > 1 then
      raise ERuneProtocolError.Create('Embedded popup dismissal returned a non-Boolean flag');
    Result := Changed <> 0;
  finally
    LeaveCall;
  end;
end;

function TRuneEmbeddedSession.DismissPopupObserved(const Witness:TRuneEmbedPopupSnapshotV1;
  Cause:TRunePopupDismissCause):Boolean;
var Changed:Cardinal;
begin
  if Cause=rpcInvalidated then Exit(DismissPopup(Witness));
  EnterCall('embed observed popup dismiss');
  try
    RequireSession('embed observed popup dismiss',True);
    if (Witness.Session<>FSessionId) or (Witness.Generation<>FGeneration) then
      raise ERuneBridgeInputError.CreateStatus('embed observed popup dismiss',RUNE_STALE);
    ValidatePopupSnapshot(Witness);
    if (Witness.Status<>RUNE_EMBED_POPUP_PRESENTED) or (Witness.Popup=0) or (Witness.Frame=0) then Exit(False);
    Changed:=0;
    CheckRune('embed observed popup dismiss',rune_bridge_embed_popup_dismiss_v2(FSessionId,FGeneration,
      Witness.Viewport,Witness.Frame,Witness.Popup,Ord(Cause),@Changed));
    if Changed>1 then raise ERuneProtocolError.Create('Embedded observed popup dismissal returned a non-Boolean flag');
    Result:=Changed<>0;
  finally LeaveCall end;
end;

function TRuneEmbeddedSession.DispatchInput(var E: TRuneEmbedInputV1): Boolean;
var
  Handled: Cardinal;
begin
  EnterCall('embed input');
  try
    RequireSession('embed input', True);
    E.Size := SizeOf(E);
    Handled := 0;
    CheckRune('embed input', rune_bridge_embed_input_v1(FSessionId, @E, @Handled));
    if Handled > 1 then
      raise ERuneProtocolError.Create('embed input returned a non-Boolean handled flag');
    Result := Handled <> 0;
  finally
    LeaveCall;
  end;
end;

function TRuneEmbeddedSession.CaptureNativeInput(AObservedTimeMs: UInt64): TRuneNativeInputStamp;
begin
  CheckAvailable('embed native observation');
  RequireSession('embed native observation', True);
  if FNativeSequence = High(UInt64) then
    raise ERuneBridgeInputError.CreateStatus('embed native observation', RUNE_BAD_RANGE, 'native input sequence exhausted');
  Inc(FNativeSequence);
  Result.FSessionId := FSessionId;
  Result.FGeneration := FGeneration;
  Result.FSequence := FNativeSequence;
  Result.FObservedTimeMs := AObservedTimeMs;
end;

function TRuneEmbeddedSession.DispatchNativeInput(var E: TRuneEmbedInputV1;
  const Stamp: TRuneNativeInputStamp; Origin, Button, Flags: Cardinal; PointerId: UInt64;
  AAdmitted:PRuneNativeInputAdmission): Boolean;
var
  Event: TRuneEmbedInputV2;
  Handled: Cardinal;
  WasHandled:Boolean;
  WasAdmitted:TRuneNativeInputAdmission;
begin
  if AAdmitted<>nil then AAdmitted^:=niaNone;
  EnterCall('embed native input');
  try
    RequireSession('embed native input', True);
    if (Stamp.FSessionId <> FSessionId) or (Stamp.FGeneration <> FGeneration) or
      (Stamp.FSequence = 0) or (Stamp.FSequence > FNativeSequence) then
      raise ERuneBridgeError.CreateStatus('embed native input', RUNE_STALE, 'stale or foreign native observation');
    Event := Default(TRuneEmbedInputV2);
    Event.Input := E;
    Event.Input.Size := SizeOf(Event);
    Event.AttachmentGeneration := Stamp.FGeneration;
    Event.Origin := Origin;
    Event.NativeSequence := Stamp.FSequence;
    Event.NativeTimeMs := Stamp.FObservedTimeMs;
    Event.PointerId := PointerId;
    Event.Button := Button;
    Event.Flags := Flags;
    if AAdmitted<>nil then Event.Flags:=Event.Flags or 4; // request_b1_admission (native V2 only)
    Handled := 0;
    CheckRune('embed native input', rune_bridge_embed_input_v2(FSessionId, @Event, @Handled));
    if not RuneDecodeNativeInputResult(AAdmitted<>nil,Handled,WasHandled,WasAdmitted) then begin
      if AAdmitted=nil then raise ERuneProtocolError.Create('embed native input returned a non-Boolean handled flag');
      raise ERuneProtocolError.Create('embed native input returned invalid handled/admission flags')
    end;
    if (WasAdmitted=niaOrdinaryBoundary) and not
      (((E.Kind=7) and (Origin=3) and (E.Code=0) and (E.TextLen<>0) and ((E.Modifiers and RUNE_EMBED_REPEAT)=0)) or
       ((E.Kind=9) and (Origin=4) and WasHandled)) then
      raise ERuneProtocolError.Create('embed native input returned an incompatible ordinary boundary');
    if (WasAdmitted=niaB1) and (E.Kind in [9,10,11,15]) and not WasHandled then
      raise ERuneProtocolError.Create('embed native input returned unhandled B1 composition admission');
    if AAdmitted<>nil then AAdmitted^:=WasAdmitted;
    Result:=WasHandled;
  finally
    LeaveCall;
  end;
end;

function TRuneEmbeddedSession.NativePointerEvent(const AStamp: TRuneNativeInputStamp; AKind: Cardinal;
  AX, AY, ADX, ADY: Single; AModifiers: Cardinal; ACaptured: Boolean; ANativeDoubleDown:Boolean): Boolean;
var
  E: TRuneEmbedInputV1;
  Origin, Button, Flags: Cardinal;
begin
  E := Default(TRuneEmbedInputV1);
  E.Kind := AKind;
  E.Modifiers := AModifiers;
  E.X := AX;
  E.Y := AY;
  E.DX := ADX;
  E.DY := ADY;
  Origin := 1;
  if AKind = 5 then Origin := 2;
  Button := Ord((AKind = 2) or (AKind = 3));
  Flags := Ord(ACaptured);
  if ANativeDoubleDown then begin if AKind<>2 then raise ERuneError.Create('Native double edge requires primary Down');Flags:=Flags or 2 end;
  Result := DispatchNativeInput(E, AStamp, Origin, Button, Flags, 1);
end;

function TRuneEmbeddedSession.NativeKeyEvent(const AStamp: TRuneNativeInputStamp; ADown: Boolean;
  const AKey: UnicodeString; AModifiers: Cardinal): Boolean;
begin
  CheckTextInput;
  Result := TextEventCore(8 - Ord(ADown), 0, AModifiers, WireEncode(AKey), AStamp, 3);
end;

function TRuneEmbeddedSession.NativeKeyEvent(const AStamp:TRuneNativeInputStamp;ADown:Boolean;
  const AKey:UnicodeString;AModifiers:Cardinal;out AAdmitted:TRuneNativeInputAdmission):Boolean;
begin
  AAdmitted:=niaNone;CheckTextInput;
  Result:=TextEventCore(8-Ord(ADown),0,AModifiers,WireEncode(AKey),AStamp,3,@AAdmitted)
end;

function TRuneEmbeddedSession.NativePairedKeyEvent(const AStamp:TRuneNativeInputStamp;ADown:Boolean;
  const AKey:UnicodeString;AModifiers,AVirtualKey,AScan:Cardinal;AFamily:TRuneNativeKeyFamily):Boolean;
begin Result:=PairedKeyCore(AStamp,ADown,AKey,AModifiers,AVirtualKey,AScan,AFamily,nil) end;

function TRuneEmbeddedSession.NativePairedKeyEvent(const AStamp:TRuneNativeInputStamp;ADown:Boolean;
 const AKey:UnicodeString;AModifiers,AVirtualKey,AScan:Cardinal;AFamily:TRuneNativeKeyFamily;
 out AAdmitted:TRuneNativeInputAdmission):Boolean;
begin
 AAdmitted:=niaNone;Result:=PairedKeyCore(AStamp,ADown,AKey,AModifiers,AVirtualKey,AScan,AFamily,@AAdmitted)
end;

function TRuneEmbeddedSession.PairedKeyCore(const AStamp:TRuneNativeInputStamp;ADown:Boolean;
 const AKey:UnicodeString;AModifiers,AVirtualKey,AScan:Cardinal;AFamily:TRuneNativeKeyFamily;
 AAdmitted:PRuneNativeInputAdmission):Boolean;
var Code,Family:Cardinal;
begin
  CheckTextInput;
  if (AVirtualKey=0) or (AVirtualKey>255) or (AScan>511) or ((AScan and $FF)=0) then
    raise ERuneError.Create('Invalid physical native key identity');
  case AFamily of rnkText:Family:=1;rnkCommand:Family:=2;rnkNoLogical:Family:=3;
  else raise ERuneError.Create('Invalid native logical key family') end;
  if (AFamily=rnkNoLogical)<>(AKey='') then raise ERuneError.Create('Invalid native key text shape');
  Code:=$80000000 or AVirtualKey or (AScan shl 8) or (Family shl 17);
  Result:=TextEventCore(8-Ord(ADown),Code,AModifiers,WireEncode(AKey),AStamp,3,AAdmitted);
end;

function TRuneEmbeddedSession.NativeCommitText(const AStamp: TRuneNativeInputStamp;
  const AText: UnicodeString; AFromIme: Boolean): Boolean;
begin
  Result := CommitTextCore(AText, AStamp, 4 + Ord(AFromIme));
end;

function TRuneEmbeddedSession.NativeCommitText(const AStamp:TRuneNativeInputStamp;
 const AText:UnicodeString;AFromIme:Boolean;out AAdmitted:TRuneNativeInputAdmission):Boolean;
begin
 AAdmitted:=niaNone;Result:=CommitTextCore(AText,AStamp,4+Ord(AFromIme),@AAdmitted)
end;

function TRuneEmbeddedSession.NativeIMEPreedit(const AStamp: TRuneNativeInputStamp;
  const AText: UnicodeString; ACaretUtf8ByteOffset: Integer): Boolean;
begin
  Result := PreeditCore(AText, ACaretUtf8ByteOffset, AStamp, 5);
end;

function TRuneEmbeddedSession.NativeIMEPreedit(const AStamp:TRuneNativeInputStamp;
 const AText:UnicodeString;ACaretUtf8ByteOffset:Integer;out AAdmitted:TRuneNativeInputAdmission):Boolean;
begin
 AAdmitted:=niaNone;Result:=PreeditCore(AText,ACaretUtf8ByteOffset,AStamp,5,@AAdmitted)
end;

function TRuneEmbeddedSession.NativeIMEStart(const AStamp:TRuneNativeInputStamp):Boolean;
var E:TRuneEmbedInputV1;
begin
  E:=Default(TRuneEmbedInputV1);E.Kind:=15;
  Result:=DispatchNativeInput(E,AStamp,5,0,0,0)
end;

function TRuneEmbeddedSession.NativeIMEStart(const AStamp:TRuneNativeInputStamp;out AAdmitted:TRuneNativeInputAdmission):Boolean;
var E:TRuneEmbedInputV1;
begin
  AAdmitted:=niaNone;E:=Default(TRuneEmbedInputV1);E.Kind:=15;
  Result:=DispatchNativeInput(E,AStamp,5,0,0,0,@AAdmitted)
end;

function TRuneEmbeddedSession.NativeIMEEnd(const AStamp:TRuneNativeInputStamp;out AAdmitted:TRuneNativeInputAdmission):Boolean;
var E:TRuneEmbedInputV1;
begin
 AAdmitted:=niaNone;E:=Default(TRuneEmbedInputV1);E.Kind:=11;
 Result:=DispatchNativeInput(E,AStamp,5,0,0,0,@AAdmitted)
end;

function TRuneEmbeddedSession.NativeFlagEvent(const AStamp: TRuneNativeInputStamp; AKind, ACode: Cardinal): Boolean;
var E: TRuneEmbedInputV1;
begin
  E := Default(TRuneEmbedInputV1);
  E.Kind := AKind;
  E.Code := ACode;
  if AKind = 11 then
    Result := DispatchNativeInput(E, AStamp, 5, 0, 0, 0)
  else
    Result := DispatchNativeInput(E, AStamp, 6, 0, 0, 0);
end;

function TRuneEmbeddedSession.PointerEvent(Kind: Cardinal; X, Y, DX, DY: Single; Modifiers: Cardinal): Boolean;
var
  E: TRuneEmbedInputV1;
begin
  E := Default (TRuneEmbedInputV1);
  E.Kind := Kind;
  E.Modifiers := Modifiers;
  E.X := X;
  E.Y := Y;
  E.DX := DX;
  E.DY := DY;
  Result := DispatchInput(E);
end;

function TRuneEmbeddedSession.FlagEvent(Kind, Code: Cardinal): Boolean;
var
  E: TRuneEmbedInputV1;
begin
  E := Default (TRuneEmbedInputV1);
  E.Kind := Kind;
  E.Code := Code;
  Result := DispatchInput(E);
end;

function TRuneEmbeddedSession.TextEvent(Kind, Code, Modifiers: Cardinal; const Bytes: UTF8String): Boolean;
begin
  Result := TextEventCore(Kind, Code, Modifiers, Bytes, Default(TRuneNativeInputStamp), 0);
end;

function TRuneEmbeddedSession.TextEventCore(Kind, Code, Modifiers: Cardinal; const Bytes: UTF8String;
  const Stamp: TRuneNativeInputStamp; Origin: Cardinal; AAdmitted:PRuneNativeInputAdmission): Boolean;
var
  E: TRuneEmbedInputV1;
begin
  if UInt64(Length(Bytes)) > High(Cardinal) then
    raise ERuneBridgeInputError.CreateStatus('embed input', RUNE_BAD_RANGE, 'UTF-8 length exceeds the ABI');
  E := Default (TRuneEmbedInputV1);
  E.Kind := Kind;
  E.Code := Code;
  E.Modifiers := Modifiers;
  E.TextLen := Cardinal(Length(Bytes));
  if E.TextLen <> 0 then
    E.Text := PAnsiChar(Bytes);
  if Origin = 0 then
    Result := DispatchInput(E)
  else
    Result := DispatchNativeInput(E, Stamp, Origin, 0, 0, 0,AAdmitted);
end;

function TRuneEmbeddedSession.PointerMove(AX, AY: Single; AModifiers: Cardinal): Boolean;
begin
  Result := PointerEvent(1, AX, AY, 0, 0, AModifiers);
end;

function TRuneEmbeddedSession.PointerDown(AX, AY: Single; AModifiers: Cardinal): Boolean;
begin
  Result := PointerEvent(2, AX, AY, 0, 0, AModifiers);
end;

function TRuneEmbeddedSession.PointerUp(AX, AY: Single; AModifiers: Cardinal): Boolean;
begin
  Result := PointerEvent(3, AX, AY, 0, 0, AModifiers);
end;

function TRuneEmbeddedSession.PointerLeave: Boolean;
begin
  Result := FlagEvent(4, 0);
end;

function TRuneEmbeddedSession.CaptureLost: Boolean;
begin
  Result := FlagEvent(5, 0);
end;

function TRuneEmbeddedSession.Wheel(AX, AY, ADX, ADY: Single; AModifiers: Cardinal): Boolean;
begin
  Result := PointerEvent(6, AX, AY, ADX, ADY, AModifiers);
end;

function TRuneEmbeddedSession.KeyDown(const AKey: UnicodeString; AModifiers: Cardinal): Boolean;
begin
  CheckTextInput;
  Result := TextEvent(7, 0, AModifiers, WireEncode(AKey));
end;

function TRuneEmbeddedSession.KeyUp(const AKey: UnicodeString; AModifiers: Cardinal): Boolean;
begin
  CheckTextInput;
  Result := TextEvent(8, 0, AModifiers, WireEncode(AKey));
end;

function TRuneEmbeddedSession.CommitText(const AText: UnicodeString): Boolean;
begin
  Result := CommitTextCore(AText, Default(TRuneNativeInputStamp), 0);
end;

function TRuneEmbeddedSession.CommitTextCore(const AText: UnicodeString;
  const Stamp: TRuneNativeInputStamp; Origin: Cardinal; AAdmitted:PRuneNativeInputAdmission): Boolean;
var
  I, J: NativeInt;
  Text: UnicodeString;
  C: Word;
  Bytes: UTF8String;
begin
  CheckTextInput;
  { Preserve surrogate boundaries when removing control characters. Two invalid
    halves separated by a control must never become a valid scalar. }
  Text := AText;
  J := 0;
  for I := 1 to Length(AText) do
  begin
    C := Ord(AText[I]);
    if (C >= $D800) and (C <= $DBFF) then
      if (I = Length(AText)) or (Ord(AText[I + 1]) < $DC00) or (Ord(AText[I + 1]) > $DFFF) then
        raise ERuneProtocolError.Create('embed commit contains an unpaired UTF-16 high surrogate');
    if (C >= $DC00) and (C <= $DFFF) then
      if (I = 1) or (Ord(AText[I - 1]) < $D800) or (Ord(AText[I - 1]) > $DBFF) then
        raise ERuneProtocolError.Create('embed commit contains an unpaired UTF-16 low surrogate');
    if (C < 32) or (C = 127) then
      Continue;
    Inc(J);
    if I <> J then
      Text[J] := AText[I];
  end;
  if J = 0 then
    Exit(False);
  if J <> Length(Text) then
    SetLength(Text, J);
  Bytes := UTF8Encode(Text);
  Result := TextEventCore(9, 0, 0, Bytes, Stamp, Origin,AAdmitted);
end;

function TRuneEmbeddedSession.IMEPreedit(const AText: UnicodeString; ACaretUtf8ByteOffset: Integer): Boolean;
begin
  Result := PreeditCore(AText, ACaretUtf8ByteOffset, Default(TRuneNativeInputStamp), 0);
end;

function TRuneEmbeddedSession.PreeditCore(const AText: UnicodeString; ACaretUtf8ByteOffset: Integer;
  const Stamp: TRuneNativeInputStamp; Origin: Cardinal; AAdmitted:PRuneNativeInputAdmission): Boolean;
var
  Bytes: UTF8String;
  Code: Cardinal;
begin
  CheckTextInput;
  Bytes := WireEncode(AText);
  if (ACaretUtf8ByteOffset < -1) or (ACaretUtf8ByteOffset > Length(Bytes)) or
    ((ACaretUtf8ByteOffset >= 0) and (ACaretUtf8ByteOffset < Length(Bytes)) and ((Byte(Bytes[NativeInt(ACaretUtf8ByteOffset) + 1]) and $C0) = $80)) then
    raise ERuneBridgeInputError.CreateStatus('embed preedit', RUNE_BAD_RANGE, 'caret must be -1 or a UTF-8 byte boundary');
  if ACaretUtf8ByteOffset < 0 then
    Code := 0
  else
    Code := Cardinal(ACaretUtf8ByteOffset) + 1;
  Result := TextEventCore(10, Code, 0, Bytes, Stamp, Origin,AAdmitted);
end;

function TRuneEmbeddedSession.IMECancel: Boolean;
begin
  Result := FlagEvent(11, 0);
end;

procedure TRuneEmbeddedSession.SetFocused(AValue: Boolean);
begin
  FlagEvent(12, Ord(AValue));
end;

procedure TRuneEmbeddedSession.SetVisible(AValue: Boolean);
begin
  FlagEvent(13, Ord(AValue));
end;

procedure TRuneEmbeddedSession.SystemThemeChanged(ADark: Boolean);
begin
  FlagEvent(14, Ord(ADark));
end;

end.
