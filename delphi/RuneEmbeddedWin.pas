// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEmbeddedWin;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$B-}
{$IF NOT (DEFINED(MSWINDOWS) AND DEFINED(CPUX64))}
{$MESSAGE FATAL 'RuneEmbeddedWin requires Delphi for Windows x64'}
{$ENDIF}

uses System.Classes, System.SysUtils, Winapi.Windows, Winapi.Messages,
  RuneBridge, RuneEmbedded, RuneOwnerEditors, RuneNativeImeFence;

type
  /// <summary>Reports a rendering/input failure on the host UI thread, after the original message returned.</summary>
  TRuneEmbeddedWinError = procedure(Sender: TObject; const AMessage: string) of object;
  /// <summary>Internal specialized native mask witness reader; never an application source callback.</summary>
  /// <remarks>Full reads only before the native bridge call; cached reads on the native stack are field/native-geometry only.
  /// No user callback, event loop, focus, capture or source work.</remarks>
  TRuneNativeModalMaskReader = function(const Expected:TRuneAppliedRibbonMask;
    Full:Boolean;out Actual:TRuneAppliedRibbonMask):Boolean of object;

  /// <summary>Binds a Rune session to an existing, toolkit-owned Win64 child HWND. Does not create a window or run an event loop.</summary>
  /// <remarks>Use only on the HWND owner thread. Keep the borrowed bridge host alive until Close. Unbind before destroying the child.
  /// Do not destroy the window, control or adapter from an immediate Ribbon callback: post the close operation to its owner instead.
  /// A native child occupies a separate rectangular drawing area; overlapping or transformed toolkit visuals are not composited.
  /// The SDK-owned masked Ribbon presenter specializes only the protected post-only unwind hook; arbitrary application
  /// overrides are not supported. Never enter Rune, pump messages, or invoke source work from that hook.</remarks>
  TRuneEmbeddedWin = class
  strict private type
    TLogicalKeyEdge = record
      Held, RepeatAllowed:Boolean;
      Name:string;
      Scan,Chord:Cardinal;
      Family:TRuneNativeKeyFamily;
      Layout:HKL;
      SessionId:UInt64;
      Generation:Cardinal;
    end;
  strict private
    FHost: PRuneHost;
    FSession: TRuneEmbeddedSession;
    FChild, FRoot: HWND;
    FAncestors: TArray<HWND>;
    FNeedAncestors: Boolean;
    FThread: DWORD;
    FWidth, FHeight, FDpi: Cardinal;
    FFrameCalls, FDrawnFrames, FDrawnSessionId: UInt64;
    FObserveClosedPopupDraws: Boolean;
    FClosedPopupDraw: UInt64;
    FClosedPopupGeometry: TRuneEmbedPopupSnapshotV1;
    FDrawnGeneration: Cardinal;
    FTimerArmed: Boolean;
    FBound, FClosed, FVisible, FFocused, FTracking, FFaulted, FInRust, FPosted: Boolean;
    FPublicClosePosted, FFramePosted, FFrameObserver, FNeedTheme, FThemeKnown, FDark, FPendingCancel: Boolean;
    FHigh: WideChar;
    FB1ImeFence:TRuneB1ImeFence;
    FB1ImeRejectedPointer:TRuneB1RejectedPointerTail;
    FB1ImeEpoch:UInt64;
    FB1ImeStartPending:Boolean;
    FLocalizePlainTextKeys,FPlainDeadPending,FPlainIme:Boolean;
    FLogicalKeys:array[0..255] of TLogicalKeyEdge;
    FInputRetired, FNativePrimaryHeld,FStrictOwnerCellInput,FStrictRejectedPrimary: Boolean;
    // Last successful ACK is retained for exact external retirement only;
    // the current actionable mask always comes from the presenter's local/native proof.
    FPendingRibbonMaskRevoke, FLastRibbonMask, FLastAcknowledgedRibbonMask: TRuneAppliedRibbonMask;
    FModalMaskReader:TRuneNativeModalMaskReader;
    FSourceNativeSettledOwed:Boolean;
    FEditorSourceTracking,FEditorSourceSyncDeferred:Boolean;
    FEditorDrawn:TRuneOwnerEditorNativeWitness;
    FModalPrimaryHeld,FModalRejectedPrimary:Boolean;
    FModalPrimaryMask:TRuneAppliedRibbonMask;
    FCaptureSerial,FPrimaryIngress,FModalCaptureSerial,FDeferredOwnedCaptureSerial,FCaptureReleaseRetrySerial:UInt64;
    FNativeInputEpoch: UInt64;
    FHeaderPair:TRuneHeaderFilterPairFence;
    FHeaderOuter:UInt64;
    FHeaderScope:TRuneHeaderFilterNativeWitness;
    FNativeObservationValid, FObservedShown, FObservedEnabled: Boolean;
    FObservedWindowRect, FObservedClientRect: TRect;
    FObservedDpi: Cardinal;
    FRibbonMaskFaulted, FRibbonMaskSyncDeferred, FRibbonMaskTracking: Boolean;
    FLastError: string;
    FOnError: TRuneEmbeddedWinError;
    FOnCloseRequested, FOnFrameReady: TNotifyEvent;
    procedure CutHeaderFilterInput;
    function B1ImeAttachment:TRuneB1ImeScope;
    function B1ImeCurrentScope(out Scope:TRuneB1ImeScope):Boolean;
    procedure CutB1Ime;
    procedure RetireB1Ime;
    procedure ObserveB1ImeScope;
    function StartB1Ime(ObservedTimeMs:UInt64):Boolean;
    function B1ImeComposition(Bits:LPARAM;ObservedTimeMs:UInt64):Boolean;
    function EndB1Ime(ObservedTimeMs:UInt64):Boolean;
    function SuppressB1ImeChar(Msg:UINT;W:WPARAM;ObservedTimeMs:UInt64):Boolean;
    function GetCallbackActive:Boolean;
    function BeginHeaderFilterMessage(Msg:UINT;W:WPARAM;L:LPARAM):UInt64;
    procedure EndHeaderFilterMessage(Ticket:UInt64;Msg:UINT);
    function HeaderScopeCurrent:Boolean;
    function ModalPrimaryValid(Child:HWND;SessionId:UInt64;Generation:Cardinal;
      InputEpoch,CaptureSerial,Ingress:UInt64;ExpectedCapture:HWND;const Mask:TRuneAppliedRibbonMask):Boolean;
    procedure RejectModalPrimary(Child:HWND;SessionId:UInt64;Generation:Cardinal;
      Ingress:UInt64);
    procedure RetireNestedMeaningfulInput;
    procedure CancelInputAndReleaseOwnedCapture;
    procedure ReleaseExactOwnedCapture(Child:HWND;SessionId:UInt64;Generation:Cardinal;Serial,Ingress:UInt64);
    procedure InvalidateNativeInput(RevokeMask: Boolean);
    procedure ObserveNativeGeometry;
    procedure RecordClosedPopupDraw;
    procedure RecordEditorDrawn(BeforeEpoch:UInt64);
    function GetNativeInputEpoch: UInt64;
    function SameRibbonMaskBinding(const Mask: TRuneAppliedRibbonMask): Boolean;
    procedure FlushRibbonMaskRevoke;
    procedure LeaveNativeCall;
    procedure CheckThread;
    procedure SetStrictOwnerCellInput(Value:Boolean);
    procedure SetLocalizePlainTextKeys(Value:Boolean);
    procedure ClearLogicalKeys;
    procedure RetireLogicalInput;
    procedure InvalidateLogicalRepeat;
    function NativeMessageKeyName(VirtualKey:Word;Data:LPARAM;Down:Boolean;KeyMods:Cardinal;
      out Scoped,Paired:Boolean;out Scan:Cardinal;out Family:TRuneNativeKeyFamily):string;
    procedure QueueSync;
    procedure UpdateAncestorHooks;
    procedure StopTimer;
    procedure Synchronize;
    procedure PaintFrame;
    procedure QueueFrameReady;
    function GetHasDrawnCurrentSurface: Boolean;
    procedure CancelInput;
    function SamePrimaryAttachment(Child:HWND;SessionId:UInt64;Generation:Cardinal):Boolean;
    function StrictPrimaryValid(Child:HWND;SessionId:UInt64;Generation:Cardinal):Boolean;
    procedure RejectStrictPrimary(Child:HWND;SessionId:UInt64;Generation:Cardinal);
    procedure Fault(const AMessage: string);
    function InputMessage(Msg: UINT; W: WPARAM; L: LPARAM; out AResult: LRESULT): Boolean;
    function ChildMessage(Msg: UINT; W: WPARAM; L: LPARAM; out AResult: LRESULT): Boolean;
    function TextUnit(C: WideChar; ObservedTimeMs: UInt64): Boolean;
    function ImeComposition(Bits: LPARAM; ObservedTimeMs: UInt64): Boolean;
    function Interactive: Boolean;
    class function ChildProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT; stdcall; static;
    class function RootProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT; stdcall; static;
  protected
    /// <summary>Specialized presenter post-only signal after native stack unwind. Ordinary adapters do nothing.</summary>
    procedure DoSourceNativeSettled;virtual;
  public
    /// <summary>Opt into sampling closed popup geometry on actual managed presenter draws.</summary>
    /// <remarks>Owner thread only. This changes local observation fields and performs no rendering.</remarks>
    procedure WatchClosedPopupDraws(Value: Boolean);
    /// <summary>True if this exact closed geometry was observed immediately after the latest actual Drawn.</summary>
    function MatchesClosedPopupDraw(const Live: TRuneEmbedPopupSnapshotV1): Boolean;
    /// <summary>Request one specialized source cleanup wake after the current native stack exits, without entering Rust.</summary>
    procedure RequestSourceNativeSettled;
    /// <summary>SDK-only full rectangular owner editor input witness, enabled before binding.</summary>
    procedure EnableEditorSourceTracking;
    /// <summary>SDK-only capture of the exact currently observed owner-editor native witness.</summary>
    function CaptureEditorSource(out W:TRuneOwnerEditorNativeWitness):Boolean;
    /// <summary>Verify whether a previously captured owner-editor native witness remains exactly current.</summary>
    function EditorSourceCurrent(const W:TRuneOwnerEditorNativeWitness):Boolean;
    /// <summary>Retains but does not own the existing Rune bridge host. The GPU surface is created only for a visible, nonzero child.</summary>
    constructor Create(AHost: PRuneHost);
    /// <summary>Detaches and closes the session on the owner thread.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Release the native adapter after the owner-thread Close check has completed.</summary>
    destructor Destroy; override;
    /// <summary>Bind a child HWND owned by this process/thread. Rebinding after Unbind preserves the session model.</summary>
    procedure Bind(AChild: HWND);
    /// <summary>Remove native message hooks and detach the GPU surface before the child is destroyed; keep the model reusable.</summary>
    procedure Unbind;
    /// <summary>Terminal, idempotent release. After this, the external Rune host can be destroyed.</summary>
    procedure Close;
    /// <summary>Queue a coalesced recheck after layout, DPI, visibility or parent changes.</summary>
    procedure Refresh;
    /// <summary>Request one paint; not a continuous animation timer.</summary>
    procedure RequestFrame;
    /// <summary>Permanently suppress input for this native adapter before a deferred terminal retirement.</summary>
    /// <remarks>Owner-thread only. This only changes local fields; no HWND, renderer, owner callback or message pump.
    /// Normal native hosts never call it. A later safe hide or detach retires any outstanding capture/composition.</remarks>
    procedure RetireInput;
    /// <summary>Acknowledge only the exact mask physically applied by the owner during the posted current FrameReady observer.</summary>
    /// <remarks>Returns False for unavailable or retired source authority; ordinary native controls retain their separate input contract.</remarks>
    function AcknowledgeRibbonMask(const Mask: TRuneAppliedRibbonMask): Boolean;
    /// <summary>Queue exact previously acknowledged external-mask revocation, without entering native code.</summary>
    /// <remarks>Call before concealing/disarming or changing native geometry. Normal native detach owns retirement if the binding is destroyed.</remarks>
    procedure QueueRibbonMaskRevoke(const Mask: TRuneAppliedRibbonMask);
    /// <summary>Install the specialized bound native presenter's pure applied-modal-mask reader before binding.</summary>
    /// <remarks>Internal adapter seam. Do not install owner business or reentrant code.</remarks>
    procedure SetModalMaskReader(const Reader:TRuneNativeModalMaskReader);
    /// <summary>Offer an intercepted framework dialog key to a focused Rune child. If false, the toolkit must perform its usual traversal.</summary>
    function ForwardDialogKey(AVirtualKey: Word): Boolean;
    /// <summary>Forward an actually intercepted native dialog-key edge once, preserving its observed time and repeat flag.</summary>
    /// <remarks>Toolkit message ingress only. A stale native observation must not be replayed as a manual dialog key.</remarks>
    function ForwardNativeDialogKey(AVirtualKey: Word; ARepeat: Boolean; AObservedTimeMs: UInt64): Boolean;
    /// <summary>Currently hooked HWND or zero when unbound. It remains owned by the toolkit.</summary>
    property Child: HWND read FChild;
    /// <summary>Strict native capture gate for an explicitly opted-in owner-cell host. Set before binding.</summary>
    property StrictOwnerCellInput:Boolean read FStrictOwnerCellInput write SetStrictOwnerCellInput;
    /// <summary>Exact negative witness only during the original actual raw Up callback.</summary>
    function CaptureHeaderFilterNative(out W:TRuneHeaderFilterNativeWitness):Boolean;
    /// <summary>Exact post-outer current native witness; does not consume a claim.</summary>
    function HeaderFilterNativeCurrent(const W:TRuneHeaderFilterNativeWitness):Boolean;
    /// <summary>Opt in to actual layout-aware physically paired printable Win32 keys before binding a Ribbon presenter.</summary>
    /// <remarks>Modified physical shortcuts, named navigation, and framework text/IME commits retain their distinct routes.</remarks>
    property LocalizePlainTextKeys:Boolean read FLocalizePlainTextKeys write SetLocalizePlainTextKeys;
    /// <summary>Borrowed session for diagnostics; nil before the first positive visible surface. Do not mutate, close, free or rebind it directly.</summary>
    property Session: TRuneEmbeddedSession read FSession;
    /// <summary>Last asynchronous failure. A fault suspends rendering until explicit unbind and rebind.</summary>
    property LastError: string read FLastError;
    /// <summary>UI-thread count of attempted Frame calls, not rendered images or monitor FPS.</summary>
    property FrameCalls: UInt64 read FFrameCalls;
    /// <summary>Owner-thread count of successful Frame calls reporting RUNE_EMBED_DREW. Kept across HWND recreation.</summary>
    /// <remarks>Scoped to this adapter, not a surface generation or monitor presentation count.</remarks>
    property DrawnFrames: UInt64 read FDrawnFrames;
    /// <summary>True after an explicit successful draw for the currently bound, visible surface and its physical size and DPI.</summary>
    /// <remarks>Read on the owner thread. False while unbound, faulted, suspended, resized pending a new draw, or inside a native call.
    /// This is a renderer witness, not a compositor visibility or pixel correctness test.</remarks>
    property HasDrawnCurrentSurface: Boolean read GetHasDrawnCurrentSurface;
    /// <summary>True while an embedded native call or frame observer is on the owner-thread stack.</summary>
    /// <remarks>Defer close, unbind and HWND destruction; read only on that owner thread.</remarks>
    property CallbackActive: Boolean read GetCallbackActive;
    /// <summary>Nonreused local native input incarnation, revoked synchronously even when native dispatch is busy.</summary>
    /// <remarks>Zero is terminal exhaustion. A compatible draw or the normal release after a completed primary Up does not increment it.</remarks>
    property NativeInputEpoch: UInt64 read GetNativeInputEpoch;
    /// <summary>True only while this adapter has a one-shot frame timer on the native child.</summary>
    property TimerArmed: Boolean read FTimerArmed;
    /// <summary>Deferred close request; the host decides whether to close its document or form.</summary>
    property OnCloseRequested: TNotifyEvent read FOnCloseRequested write FOnCloseRequested;
    /// <summary>Optional coalesced owner-thread notification after frame scheduling completes.</summary>
    /// <remarks>Posted with session and binding generation, including a successful no-draw
    /// call (an earlier immediate keyboard frame may have drawn). The callback may read
    /// the session's popup witness and HasDrawnCurrentSurface, but must not destroy/rebind the native adapter or pump
    /// messages. Ordinary hosts leave this nil and post no additional messages.</remarks>
    property OnFrameReady: TNotifyEvent read FOnFrameReady write FOnFrameReady;
    /// <summary>Deferred diagnostic notification on the UI thread. Exceptions never cross a Win32 callback boundary.</summary>
    property OnError: TRuneEmbeddedWinError read FOnError write FOnError;
  end;

{$IFDEF RUNE_LOCALIZED_KEY_TEST}
function RuneTestPhysicalKeyName(VirtualKey:Word):string;
function RuneTestDecodePlainScalar(const Buffer:string;Count:Integer):string;
function RuneTestLogicalEdgeContinuity(Held,Exact,Down,RepeatKey:Boolean;Scan:Cardinal):Boolean;
function RuneTestNestedInputRetirement(Bound,Localized,EditorTracking,RibbonTracking:Boolean;out ClearKeys:Boolean):Integer;
function RuneTestTranslatePlainKey(VirtualKey,Scan:UINT;const State:TKeyboardState;Layout:HKL;out Dead:Boolean):string;
{$ENDIF}

implementation

uses System.Math, System.Types, System.Win.Registry, Winapi.CommCtrl, Winapi.Imm, RuneErrors;

var
  MsgWake, MsgSync, MsgFault, MsgClose, MsgFrameReady: UINT;

procedure Wake(AContext: Pointer; ASession: UInt64; AGeneration: Cardinal); cdecl;
begin
  // The context is just the HWND value, never a Delphi object or pointer into its storage.
  // Reused handles cannot accept another session's wake: verify both tokens on the UI thread.
  PostMessage(HWND(NativeUInt(AContext)), MsgWake, WPARAM(ASession), LPARAM(AGeneration));
end;

function ReadWindowsDark(out Value: Boolean): Boolean;
var
  R: TRegistry;
begin
  Result := False;
  R := TRegistry.Create(KEY_QUERY_VALUE);
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKeyReadOnly('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') and (R.GetDataType('AppsUseLightTheme') = rdInteger) then
    begin
      Value := R.ReadInteger('AppsUseLightTheme') = 0;
      Result := True
    end;
  finally
    R.Free
  end;
end;

function Mods(const RepeatKey: Boolean = False): Cardinal;
begin
  Result := 0;
  if GetKeyState(VK_SHIFT) < 0 then
    Result := 1;
  if GetKeyState(VK_CONTROL) < 0 then
    Result := Result or 2;
  if GetKeyState(VK_MENU) < 0 then
    Result := Result or 4;
  if (GetKeyState(VK_LWIN) < 0) or (GetKeyState(VK_RWIN) < 0) then
    Result := Result or 8;
  if RepeatKey then
    Result := Result or 16;
end;

function KeyName(K: Word): string;
var
  V: UINT;
begin
  case K of
    VK_TAB:
      Exit('Tab');
    VK_RETURN:
      Exit('Enter');
    VK_ESCAPE:
      Exit('Escape');
    VK_BACK:
      Exit('Backspace');
    VK_DELETE:
      Exit('Delete');
    VK_INSERT:
      Exit('Insert');
    VK_LEFT:
      Exit('ArrowLeft');
    VK_RIGHT:
      Exit('ArrowRight');
    VK_UP:
      Exit('ArrowUp');
    VK_DOWN:
      Exit('ArrowDown');
    VK_HOME:
      Exit('Home');
    VK_END:
      Exit('End');
    VK_PRIOR:
      Exit('PageUp');
    VK_NEXT:
      Exit('PageDown');
    VK_SPACE:
      Exit(' ');
    VK_SHIFT, VK_LSHIFT, VK_RSHIFT:
      Exit('Shift');
    VK_CONTROL, VK_LCONTROL, VK_RCONTROL:
      Exit('Control');
    VK_MENU, VK_LMENU, VK_RMENU:
      Exit('Alt');
    VK_LWIN, VK_RWIN:
      Exit('Meta');
    VK_F1 .. VK_F24:
      Exit('F' + IntToStr(K - VK_F1 + 1));
  end;
  if (K >= Ord('A')) and (K <= Ord('Z')) then
    Exit(Char(K + 32));
  V := MapVirtualKeyEx(K, MAPVK_VK_TO_CHAR, GetKeyboardLayout(0));
  if (V >= 32) and (V <= $FFFF) and not((V >= $D800) and (V <= $DFFF)) then
    Exit(WideChar(V));
  Result := '';
end;

function MeaningfulNestedKey(K:Word):Boolean;
begin
  // Same as the ordinary trusted V2 source arrival: modifier/lock-only
  // edges and unrepresented keys are not independent source commands.
  case K of
    VK_SHIFT,VK_LSHIFT,VK_RSHIFT,VK_CONTROL,VK_LCONTROL,VK_RCONTROL,
    VK_MENU,VK_LMENU,VK_RMENU,VK_LWIN,VK_RWIN,VK_CAPITAL,VK_NUMLOCK,VK_SCROLL:Exit(False);
  end;
  Result:=KeyName(K)<>''
end;

function B1ImeOrdinaryKeyBoundary(K:Word):Boolean;
begin
  // An actual new ordinary Down after End must not inherit a previous
  // result tail (including printable OEM and Unicode packet input).
  case K of
    0,VK_SHIFT,VK_LSHIFT,VK_RSHIFT,VK_CONTROL,VK_LCONTROL,VK_RCONTROL,
    VK_MENU,VK_LMENU,VK_RMENU,VK_LWIN,VK_RWIN,VK_CAPITAL,VK_NUMLOCK,VK_SCROLL,
    VK_PROCESSKEY:Exit(False);
  end;
  Result:=True
end;

function B1ImePointerButton(Msg:UINT;W:WPARAM):TRuneB1PointerButton;
begin
  case Msg of
    WM_LBUTTONDOWN,WM_LBUTTONDBLCLK,WM_LBUTTONUP:Result:=ribPrimary;
    WM_RBUTTONDOWN,WM_RBUTTONDBLCLK,WM_RBUTTONUP:Result:=ribSecondary;
    WM_MBUTTONDOWN,WM_MBUTTONDBLCLK,WM_MBUTTONUP:Result:=ribMiddle;
    WM_XBUTTONDOWN,WM_XBUTTONDBLCLK,WM_XBUTTONUP:
      case HIWORD(W) of
        1:Result:=ribX1; // Win32 XBUTTON1 high-word identity
        2:Result:=ribX2; // Win32 XBUTTON2 high-word identity
      else Result:=ribNone end;
  else Result:=ribNone end
end;

function B1ImePointerUp(Msg:UINT):Boolean;
begin
  Result:=(Msg=WM_LBUTTONUP) or (Msg=WM_RBUTTONUP) or (Msg=WM_MBUTTONUP) or (Msg=WM_XBUTTONUP)
end;

// ToUnicodeEx flag 4 is the no-keyboard-state-change option starting
// Windows 10 build 14393. Never call an older mutating translation API.
function NoStateTranslationAvailable:Boolean;
begin
  Result:=(TOSVersion.Major>10) or
    ((TOSVersion.Major=10) and (TOSVersion.Build>=14393));
end;

function DecodePlainScalar(Buffer:PWideChar;Count:Integer):string;
var A,B:Cardinal;
begin
  Result:='';
  if (Buffer=nil) or not (Count in [1,2]) then Exit;
  A:=Ord(Buffer[0]);
  if Count=1 then
  begin
    if (A<=32) or ((A>=127) and (A<=159)) or ((A>=$D800) and (A<=$DFFF)) then Exit;
    Result:=Buffer[0];
    Exit;
  end;
  B:=Ord(Buffer[1]);
  if (A>=$D800) and (A<=$DBFF) and (B>=$DC00) and (B<=$DFFF) then
    SetString(Result,Buffer,2);
end;

function LogicalEdgeContinuity(Held,Exact,Down,RepeatKey:Boolean;Scan:Cardinal):Boolean;
begin
  Result:=(Scan<=511) and ((Scan and $FF)<>0);
  if not Result then Exit;
  if Down then Result:=(Held=RepeatKey) and (not Held or Exact)
  else Result:=Held and Exact and not RepeatKey;
end;

function TranslatePlainKey(VirtualKey,Scan:UINT;const State:TKeyboardState;
  Layout:HKL;out Dead:Boolean):string;
const NoStateChange=4;
var Buffer:array[0..7] of WideChar; Count:Integer;
begin
  Result:=''; Dead:=False;
  if not NoStateTranslationAvailable or (Layout=0) or (Scan=0) then Exit;
  // This function is only for plain logical keys. Never reinterpret
  // Ctrl/Alt/Meta/AltGr shortcuts as locale-produced text.
  if ((State[VK_CONTROL] and $80)<>0) or ((State[VK_LCONTROL] and $80)<>0) or
     ((State[VK_RCONTROL] and $80)<>0) or ((State[VK_MENU] and $80)<>0) or
     ((State[VK_LMENU] and $80)<>0) or ((State[VK_RMENU] and $80)<>0) or
     ((State[VK_LWIN] and $80)<>0) or ((State[VK_RWIN] and $80)<>0) then Exit;
  Count:=ToUnicodeEx(VirtualKey,Scan,State,@Buffer[0],Length(Buffer),NoStateChange,Layout);
  Dead:=Count<0;
  if not Dead then Result:=DecodePlainScalar(@Buffer[0],Count);
end;

{$IFDEF RUNE_LOCALIZED_KEY_TEST}
function RuneTestPhysicalKeyName(VirtualKey:Word):string;
begin Result:=KeyName(VirtualKey) end;

function RuneTestDecodePlainScalar(const Buffer:string;Count:Integer):string;
begin
  Result:='';if (Count>0) and (Count<=Length(Buffer)) then
    Result:=DecodePlainScalar(PWideChar(Buffer),Count);
end;

function RuneTestLogicalEdgeContinuity(Held,Exact,Down,RepeatKey:Boolean;Scan:Cardinal):Boolean;
begin Result:=LogicalEdgeContinuity(Held,Exact,Down,RepeatKey,Scan) end;

function RuneTestTranslatePlainKey(VirtualKey,Scan:UINT;const State:TKeyboardState;
  Layout:HKL;out Dead:Boolean):string;
begin Result:=TranslatePlainKey(VirtualKey,Scan,State,Layout,Dead) end;
{$ENDIF}

constructor TRuneEmbeddedWin.Create(AHost: PRuneHost);
begin
  inherited Create;
  if AHost = nil then
    raise EArgumentNilException.Create('AHost');
  FHost := AHost;
  FThread := GetCurrentThreadId;
  FNativeInputEpoch:=1;FCaptureSerial:=1;FPrimaryIngress:=1;FHeaderPair.Initialize;
  FB1ImeEpoch:=1;
end;

procedure TRuneEmbeddedWin.BeforeDestruction;
begin
  if FHeaderOuter<>0 then begin CutHeaderFilterInput;raise ERuneError.Create('Defer native adapter destruction until the original primary outer returns') end;
  if (FThread <> 0) and not FClosed then
    Close;
  inherited;
end;

destructor TRuneEmbeddedWin.Destroy;
begin
  if (FThread <> 0) and not FClosed then
    Close;
  inherited;
end;

procedure TRuneEmbeddedWin.CheckThread;
begin
  if GetCurrentThreadId <> FThread then
    raise ERuneError.Create('The embedded window must be used on its owner UI thread');
end;

procedure TRuneEmbeddedWin.QueueSync;
begin
  if (FChild <> 0) and not FPosted and (not FFaulted or (FPendingRibbonMaskRevoke.Incarnation<>0)) then
    FPosted := PostMessage(FChild, MsgSync, 0, 0);
end;

procedure RequireWindowApi(Ok: BOOL; const Operation: string; Wnd: HWND);
var
  Code: DWORD;
begin
  if Ok then
    Exit;
  Code := GetLastError;
  if Code <> 0 then
    raise ERuneError.CreateFmt('%s failed for HWND %p: %s (%d)', [Operation, Pointer(Wnd), SysErrorMessage(Code), Code])
  else
    raise ERuneError.CreateFmt('%s returned false for HWND %p (no Win32 error code)', [Operation, Pointer(Wnd)]);
end;

procedure TRuneEmbeddedWin.UpdateAncestorHooks;
var
  Chain: TArray<HWND>;
  H: HWND;
  Count, I: Integer;
  Pid: DWORD;
  Same: Boolean;
begin
  if FChild = 0 then
    Exit;
  H := GetParent(FChild);
  Count := 0;
  while H <> 0 do
  begin
    if (GetWindowThreadProcessId(H, @Pid) <> FThread) or (Pid <> GetCurrentProcessId) then
      raise ERuneError.Create('Native embedded ancestors must share the child UI thread');
    SetLength(Chain, Count + 1);
    Chain[Count] := H;
    Inc(Count);
    if (GetWindowLongPtr(H, GWL_STYLE) and WS_CHILD) = 0 then
      Break;
    H := GetParent(H);
  end;
  if Count = 0 then
    raise ERuneError.Create('The embedded child has lost its native parent');
  Same := Length(FAncestors) = Count;
  if Same then
    for I := 0 to Count - 1 do
      if FAncestors[I] <> Chain[I] then
      begin
        Same := False;
        Break
      end;
  if not Same then
  begin
    for H in FAncestors do
      if IsWindow(H) then
        RemoveWindowSubclass(H, @RootProc, UINT_PTR(Self));
    FAncestors := nil;
    for H in Chain do
    begin
      SetLastError(ERROR_SUCCESS);
      RequireWindowApi(SetWindowSubclass(H, @RootProc, UINT_PTR(Self), DWORD_PTR(Self)), 'Installing embedded ancestor subclass', H);
      SetLength(FAncestors, Length(FAncestors) + 1);
      FAncestors[High(FAncestors)] := H;
    end;
  end;
  FRoot := Chain[High(Chain)];
  FNeedAncestors := False;
end;

procedure TRuneEmbeddedWin.Bind(AChild: HWND);
var
  Pid: DWORD;
  Root: HWND;
  ICC: TInitCommonControlsEx;
begin
  CheckThread;
  if FClosed then
    raise ERuneError.Create('Cannot bind a closed embedded window');
  if (AChild = 0) or not IsWindow(AChild) or (GetWindowLongPtr(AChild, GWL_STYLE) and WS_CHILD = 0) then
    raise ERuneError.Create('An existing WS_CHILD window is required');
  if (GetWindowThreadProcessId(AChild, @Pid) <> FThread) or (Pid <> GetCurrentProcessId) then
    raise ERuneError.Create('The child HWND must belong to this process and UI thread');
  Root := GetAncestor(AChild, GA_ROOT);
  if (Root = 0) or (Root = AChild) then
    raise ERuneError.Create('The child HWND must already have a native parent');
  if (FChild = AChild) and (FRoot = Root) then
  begin
    Refresh;
    Exit
  end;
  Unbind;
  FChild := AChild;
  FRoot := Root;
  FNeedTheme := True;
  FFaulted := False;
  FLastError := '';
  try
    // RAD 23's SetWindowSubclass wrapper does not initialize its private ComCtl32 module handle.
    ICC := Default (TInitCommonControlsEx);
    ICC.dwSize := SizeOf(ICC);
    ICC.dwICC := ICC_STANDARD_CLASSES;
    SetLastError(ERROR_SUCCESS);
    RequireWindowApi(InitCommonControlsEx(ICC), 'Initializing common-controls subclass support', FChild);
    SetLastError(ERROR_SUCCESS);
    RequireWindowApi(SetWindowSubclass(FChild, @ChildProc, UINT_PTR(Self), DWORD_PTR(Self)), 'Installing embedded child subclass', FChild);
    SetLastError(ERROR_SUCCESS);
    FNeedAncestors := True;
    UpdateAncestorHooks;
    Synchronize;
  except
    Unbind;
    raise;
  end;
end;

procedure TRuneEmbeddedWin.StopTimer;
begin
  if (FChild <> 0) and FTimerArmed then
    KillTimer(FChild, UINT_PTR(Self));
  FTimerArmed := False;
end;

procedure TRuneEmbeddedWin.Unbind;
var
  Ancestor: HWND;
begin
  CheckThread;
  if FChild = 0 then
    Exit;
  if FInRust or(FHeaderOuter<>0)then
  begin CutHeaderFilterInput;raise ERuneError.Create('Defer native HWND destruction until the current embedded event returns') end;
  CutHeaderFilterInput;ClearLogicalKeys;
  InvalidateNativeInput(False); // exact native unbind owns worker retirement
  StopTimer;
  if FBound then
  begin
    FSession.Unbind;
    FDrawnGeneration := 0;
    FBound := False
  end;
  if IsWindow(FChild) then
    RemoveWindowSubclass(FChild, @ChildProc, UINT_PTR(Self));
  for Ancestor in FAncestors do
    if IsWindow(Ancestor) then
      RemoveWindowSubclass(Ancestor, @RootProc, UINT_PTR(Self));
  FAncestors := nil;
  FNeedAncestors := False;
  FChild := 0;
  FRoot := 0;
  FWidth := 0;
  FHeight := 0;
  FDpi := 0;
  FHigh := #0;
  FB1ImeFence.Clear;FB1ImeRejectedPointer.Clear;FB1ImeStartPending:=False;
  FVisible := False;
  FFocused := False;
  FTracking := False;
  FPosted := False;
  FPublicClosePosted := False;
  FFramePosted := False;
  FThemeKnown := False;
  FPendingCancel := False;
  FNativePrimaryHeld := False;
  FStrictRejectedPrimary:=False;
  FModalPrimaryHeld:=False;FModalRejectedPrimary:=False;FModalPrimaryMask:=Default(TRuneAppliedRibbonMask);
  FModalCaptureSerial:=0;FDeferredOwnedCaptureSerial:=0;FCaptureReleaseRetrySerial:=0;FSourceNativeSettledOwed:=False;FEditorSourceSyncDeferred:=False;FEditorDrawn:=Default(TRuneOwnerEditorNativeWitness);
  FPendingRibbonMaskRevoke:=Default(TRuneAppliedRibbonMask);
  FLastRibbonMask:=Default(TRuneAppliedRibbonMask);
  FLastAcknowledgedRibbonMask:=Default(TRuneAppliedRibbonMask);
  FRibbonMaskFaulted:=False;
  FRibbonMaskSyncDeferred:=False;
  FNativeObservationValid:=False;
end;

procedure TRuneEmbeddedWin.SetLocalizePlainTextKeys(Value:Boolean);
begin
  CheckThread;
  if ((FChild<>0) or (FSession<>nil)) and (Value<>FLocalizePlainTextKeys) then
    raise ERuneError.Create('Set plain logical key policy before opening the native session');
  FLocalizePlainTextKeys:=Value;
end;

procedure TRuneEmbeddedWin.ClearLogicalKeys;
var I:Integer;
begin
  if not FLocalizePlainTextKeys then Exit;
  for I:=Low(FLogicalKeys) to High(FLogicalKeys) do
    FLogicalKeys[I]:=Default(TLogicalKeyEdge);
  FPlainDeadPending:=False; FPlainIme:=False;
end;

procedure TRuneEmbeddedWin.InvalidateLogicalRepeat;
var I:Integer;
begin
  if FLocalizePlainTextKeys then
    for I:=Low(FLogicalKeys) to High(FLogicalKeys) do
      FLogicalKeys[I].RepeatAllowed:=False;
end;

procedure TRuneEmbeddedWin.RetireLogicalInput;
begin
  if not FLocalizePlainTextKeys then Exit;
  ClearLogicalKeys;
  // Existing native lifecycle cancellation owns matching runtime retirement.
  if FBound then begin FPendingCancel:=True;QueueSync end;
end;

function NativePrintableCandidate(VirtualKey:Word;const Base:string):Boolean;
begin
  // Empty native OEM name can be a real dead key; preserve its non-logical
  // boundary, never invent ASCII or treat VK_PACKET/IME as a press.
  Result:=((Length(Base)=1) and (VirtualKey<>VK_SPACE)) or
    ((Base='') and (((VirtualKey>=VK_OEM_1) and (VirtualKey<=VK_OEM_3)) or
     ((VirtualKey>=VK_OEM_4) and (VirtualKey<=VK_OEM_8)) or (VirtualKey=VK_OEM_102)));
end;

function TRuneEmbeddedWin.NativeMessageKeyName(VirtualKey:Word;Data:LPARAM;
  Down:Boolean;KeyMods:Cardinal;out Scoped,Paired:Boolean;out Scan:Cardinal;out Family:TRuneNativeKeyFamily):string;
var Base,Current:string;Edge:TLogicalKeyEdge;Chord:Cardinal;Layout:HKL;
    State:TKeyboardState;Dead,RepeatKey:Boolean;
  function ExactEdge(const E:TLogicalKeyEdge):Boolean;
  begin Result:=E.Held and (E.SessionId=FSession.SessionId) and
    (E.Generation=FSession.Generation) and (E.Scan=Scan) end;
  function Translate:string;
  begin
    Result:='';
    if FPlainDeadPending or FPlainIme or (Layout=0) or not GetKeyboardState(State) then Exit;
    if ((State[VK_SHIFT] and $80)<>0)<>((KeyMods and 1)<>0) then Exit;
    Result:=TranslatePlainKey(VirtualKey,Scan and $FF,State,Layout,Dead);
    if Dead then FPlainDeadPending:=True;
    if GetKeyboardLayout(0)<>Layout then Result:='';
  end;
begin
  Base:=KeyName(VirtualKey);Result:=Base;Scoped:=False;Paired:=False;Scan:=0;Family:=rnkNoLogical;
  if not FLocalizePlainTextKeys or (VirtualKey>High(FLogicalKeys)) then Exit;
  Edge:=FLogicalKeys[VirtualKey];Scoped:=Edge.Held or NativePrintableCandidate(VirtualKey,Base);
  if not Scoped then Exit;
  Result:='';
  if (FSession=nil) or (GetFocus<>FChild) then begin RetireNestedMeaningfulInput;Exit end;
  Scan:=(NativeUInt(Data) shr 16) and $1FF;
  RepeatKey:=Down and ((KeyMods and 16)<>0);
  if (VirtualKey=0) or not LogicalEdgeContinuity(Edge.Held,ExactEdge(Edge),Down,RepeatKey,Scan) then
  begin
    // Missing scan, fresh nonrepeat with held VK, stale repeat or mismatched
    // Up means native continuity was lost. Never release an older press on
    // behalf of this ambiguous edge, or silently leave a source offer live.
    RetireNestedMeaningfulInput;Exit;
  end;
  Chord:=KeyMods and $E;
  if not Down then
  begin
    Paired:=True;Family:=Edge.Family;Result:=Edge.Name;
    FLogicalKeys[VirtualKey]:=Default(TLogicalKeyEdge);
    // Original exact logical family and physical identity; current actual mods.
    Exit;
  end;
  Layout:=GetKeyboardLayout(0);
  if RepeatKey then
  begin
    Paired:=True; // exact physical repeat boundary, even when blocked logically
    if not Edge.RepeatAllowed or (Edge.Chord<>Chord) or (Edge.Layout<>Layout) then
    begin FLogicalKeys[VirtualKey].RepeatAllowed:=False;Exit end;
    if Chord=0 then Current:=Translate else Current:=DecodePlainScalar(PWideChar(Base),Length(Base));
    if (Current='') or (Current<>Edge.Name) then
    begin FLogicalKeys[VirtualKey].RepeatAllowed:=False;Exit end;
    Family:=Edge.Family;Result:=Edge.Name;Exit;
  end;
  if Chord<>0 then Current:=DecodePlainScalar(PWideChar(Base),Length(Base)) else Current:=Translate;
  if Current<>'' then
    if ((Chord and 2)<>0) and ((Chord and 4)=0) then Family:=rnkCommand else Family:=rnkText;
  Edge:=Default(TLogicalKeyEdge);Edge.Held:=True;Edge.RepeatAllowed:=Current<>'';
  Edge.Name:=Current;Edge.Family:=Family;Edge.Scan:=Scan;Edge.Chord:=Chord;Edge.Layout:=Layout;
  Edge.SessionId:=FSession.SessionId;Edge.Generation:=FSession.Generation;
  FLogicalKeys[VirtualKey]:=Edge;Paired:=True;Result:=Current;
end;

procedure TRuneEmbeddedWin.SetStrictOwnerCellInput(Value:Boolean);
begin
  CheckThread;
  if ((FChild<>0) or (FSession<>nil)) and (Value<>FStrictOwnerCellInput) then raise ERuneError.Create('Set strict owner-cell input before opening the native session');
  FStrictOwnerCellInput:=Value
end;

procedure TRuneEmbeddedWin.Close;
begin
  CheckThread;
  if FHeaderOuter<>0 then begin CutHeaderFilterInput;raise ERuneError.Create('Defer native adapter close until the original primary outer returns') end;
  if FClosed then
    Exit;
  Unbind;
  if FSession <> nil then
    FSession.Close;
  FreeAndNil(FSession);
  FHost := nil;
  FClosed := True;
end;

function TRuneEmbeddedWin.GetNativeInputEpoch:UInt64;
begin
  CheckThread;Result:=FNativeInputEpoch
end;

procedure TRuneEmbeddedWin.InvalidateNativeInput(RevokeMask:Boolean);
var Old:TRuneAppliedRibbonMask;
begin
  CutB1Ime;
  CutHeaderFilterInput;
  if not(FRibbonMaskTracking or FEditorSourceTracking)then Exit;
  if FEditorSourceTracking then FEditorDrawn:=Default(TRuneOwnerEditorNativeWitness);
  // Pure owner-local retirement before the deferred V2 focus/capture/layout
  // transport. No native source callback or business call here.
  if FNativeInputEpoch<>0 then
  begin
    if FNativeInputEpoch=High(UInt64) then FNativeInputEpoch:=0
    else Inc(FNativeInputEpoch)
  end;
  if RevokeMask and (FLastRibbonMask.Incarnation<>0) then
  begin
    Old:=FLastRibbonMask;FLastRibbonMask:=Default(TRuneAppliedRibbonMask);
    QueueRibbonMaskRevoke(Old)
  end
end;

procedure TRuneEmbeddedWin.ObserveNativeGeometry;
var ClientRect,WindowRect:TRect;Dpi:Cardinal;Shown,Enabled:Boolean;H:HWND;
begin
  ObserveB1ImeScope;
  if not(FRibbonMaskTracking or FEditorSourceTracking)or(FChild=0)then Exit;
  if not GetClientRect(FChild,ClientRect) or not GetWindowRect(FChild,WindowRect) then
  begin
    if FNativeObservationValid then InvalidateNativeInput(True);
    FNativeObservationValid:=False;Exit
  end;
  Dpi:=GetDpiForWindow(FChild);if Dpi=0 then Dpi:=96;
  Shown:=IsWindowVisible(FChild) and (FRoot<>0) and IsWindowVisible(FRoot) and not IsIconic(FRoot);
  Enabled:=True;H:=FChild;
  while H<>0 do
  begin
    if not IsWindowEnabled(H) then begin Enabled:=False;Break end;
    if H=FRoot then Break;
    H:=GetParent(H)
  end;
  if FNativeObservationValid and
    ((not EqualRect(FObservedWindowRect,WindowRect)) or
     (not EqualRect(FObservedClientRect,ClientRect)) or (FObservedDpi<>Dpi) or
     (FObservedShown and not Shown) or (FObservedEnabled and not Enabled)) then
    InvalidateNativeInput(True);
  FObservedWindowRect:=WindowRect;FObservedClientRect:=ClientRect;
  FObservedDpi:=Dpi;FObservedShown:=Shown;FObservedEnabled:=Enabled;FNativeObservationValid:=True
end;

function TRuneEmbeddedWin.SameRibbonMaskBinding(const Mask: TRuneAppliedRibbonMask): Boolean;
begin
  Result:=(Mask.Incarnation<>0) and FBound and (FHost<>nil) and (FChild<>0) and
    (Mask.Window=NativeUInt(FChild)) and (FSession<>nil) and
    (Mask.Snapshot.Session=FSession.SessionId) and (Mask.Snapshot.Generation=FSession.Generation)
end;

function TRuneEmbeddedWin.AcknowledgeRibbonMask(const Mask: TRuneAppliedRibbonMask): Boolean;
var Req: TRuneRibbonSourceClaimV1; Code: Integer;
begin
  CheckThread;
  Result:=False;
  if not FFrameObserver or not FInRust then Exit;
  // Ordinary embeds have no mask lane and incur no extra geometry probes.
  // The first actual presenter ACK attempt starts this opt-in observation.
  if FEditorSourceTracking then Exit(False); // never mix full rectangle with HRGN receipt
  if not FRibbonMaskTracking then
  begin
    FRibbonMaskTracking:=True;
    ObserveNativeGeometry
  end;
  if FRibbonMaskFaulted or FInputRetired or
    (FPendingRibbonMaskRevoke.Incarnation<>0) or (FNativeInputEpoch=0) or
    (Mask.InputEpoch<>FNativeInputEpoch) or not SameRibbonMaskBinding(Mask) or
    not RuneRibbonMaskFresh(FLastAcknowledgedRibbonMask,Mask) or not GetHasDrawnCurrentSurface then Exit;
  Req:=RuneRibbonMaskRequest(Mask,False);
  Code:=rune_bridge_ribbon_claim_event_v1(FHost,@Req);
  if Code=RUNE_OK then
  begin
    // Keep the observed-frame floor even on local authority clear, focus
    // loss, or an exact queued revoke. Never re-ACK the same old Drawn.
    FLastAcknowledgedRibbonMask:=Mask;
    FLastRibbonMask:=Mask;
    if not FFrameObserver or not FInRust or not SameRibbonMaskBinding(Mask) or
      (FNativeInputEpoch<>Mask.InputEpoch) or not GetHasDrawnCurrentSurface then
    begin
      QueueRibbonMaskRevoke(Mask);
      Exit(False)
    end;
    Exit(True)
  end;
  // No source or switch may execute on this mask after an unavailable ACK.
  // This opt-in source fence never faults unrelated rectangular input.
  if (Code<>RUNE_STALE) and (Code<>RUNE_BUSY) then FRibbonMaskFaulted:=True
end;

procedure TRuneEmbeddedWin.QueueRibbonMaskRevoke(const Mask: TRuneAppliedRibbonMask);
begin
  CheckThread;
  if not SameRibbonMaskBinding(Mask) then Exit;
  if (FLastRibbonMask.Incarnation=Mask.Incarnation) and (FLastRibbonMask.Snapshot.Frame=Mask.Snapshot.Frame) then
    FLastRibbonMask:=Default(TRuneAppliedRibbonMask);
  if FPendingRibbonMaskRevoke.Incarnation=0 then FPendingRibbonMaskRevoke:=Mask
  else if (FPendingRibbonMaskRevoke.Incarnation<>Mask.Incarnation) or
    (FPendingRibbonMaskRevoke.Snapshot.Frame<>Mask.Snapshot.Frame) then
    FRibbonMaskFaulted:=True; // no overwrite of older exact owed retirement
  QueueSync
end;

procedure TRuneEmbeddedWin.FlushRibbonMaskRevoke;
var Req:TRuneRibbonSourceClaimV1;Code:Integer;Mask:TRuneAppliedRibbonMask;
begin
  if FInRust or (FPendingRibbonMaskRevoke.Incarnation=0) then Exit;
  Mask:=FPendingRibbonMaskRevoke;
  if not SameRibbonMaskBinding(Mask) then
  begin
    // Session unbind/close already retires the old worker/native authority.
    FPendingRibbonMaskRevoke:=Default(TRuneAppliedRibbonMask);
    Exit
  end;
  Req:=RuneRibbonMaskRequest(Mask,True);
  Code:=rune_bridge_ribbon_claim_event_v1(FHost,@Req);
  if Code=RUNE_BUSY then
  begin
    // Another actual native callback is still unwinding. Preserve the exact
    // request. Do not spin the message loop on a rejected callback.
    FRibbonMaskSyncDeferred:=True;
    Exit
  end;
  FPendingRibbonMaskRevoke:=Default(TRuneAppliedRibbonMask);
  if (Code<>RUNE_OK) and (Code<>RUNE_STALE) then FRibbonMaskFaulted:=True
end;

procedure TRuneEmbeddedWin.EnableEditorSourceTracking;
begin
  CheckThread;
  if(FChild<>0)or(FSession<>nil)or FRibbonMaskTracking then raise ERuneError.Create('Select full editor source before binding');
  FEditorSourceTracking:=True
end;

procedure TRuneEmbeddedWin.RecordEditorDrawn(BeforeEpoch:UInt64);
begin
  if not FEditorSourceTracking then Exit;
  FEditorDrawn:=Default(TRuneOwnerEditorNativeWitness);
  if(BeforeEpoch=0)or(BeforeEpoch<>FNativeInputEpoch)or(FDrawnFrames=0)or(FChild=0)or(FRoot=0)or
    (FSession=nil)or not FBound or not FNativeObservationValid or not FObservedShown or not FObservedEnabled or
    FInputRetired or FFaulted or FPendingCancel or(GetFocus<>FChild)or(GetForegroundWindow<>FRoot)then Exit;
  FEditorDrawn.Child:=FChild;FEditorDrawn.Root:=FRoot;FEditorDrawn.SessionId:=FDrawnSessionId;
  FEditorDrawn.Binding:=FDrawnGeneration;FEditorDrawn.InputEpoch:=BeforeEpoch;FEditorDrawn.Drawn:=FDrawnFrames;
  FEditorDrawn.Dpi:=FDpi;FEditorDrawn.Width:=FWidth;FEditorDrawn.Height:=FHeight
end;

function TRuneEmbeddedWin.CaptureEditorSource(out W:TRuneOwnerEditorNativeWitness):Boolean;
begin
  CheckThread;W:=Default(TRuneOwnerEditorNativeWitness);
  // Native callback: field-only copy of actual earlier Drawn. No Rust read,
  // frame, activation, HWND manipulation, pump or new authority minted.
  Result:=FEditorSourceTracking and FInRust and FBound and FVisible and not FInputRetired and not FFaulted and
    not FPendingCancel and(FEditorDrawn.InputEpoch<>0)and(FEditorDrawn.InputEpoch=FNativeInputEpoch)and
    (FEditorDrawn.Child=FChild)and(FEditorDrawn.Root=FRoot);
  if Result then W:=FEditorDrawn
end;

function TRuneEmbeddedWin.EditorSourceCurrent(const W:TRuneOwnerEditorNativeWitness):Boolean;
begin
  CheckThread;Result:=False;
  if not FEditorSourceTracking or FInRust or not FBound or FInputRetired or FFaulted or FPendingCancel or
    (W.InputEpoch=0)or(W.Drawn=0)or not SamePrimaryAttachment(W.Child,W.SessionId,W.Binding)then Exit;
  ObserveNativeGeometry; // field-only retire on changed physical size/position/DPI
  Result:=(W.InputEpoch=FNativeInputEpoch)and(W.InputEpoch=FEditorDrawn.InputEpoch)and
    (W.Child=FEditorDrawn.Child)and(W.Root=FRoot)and(W.Root=FEditorDrawn.Root)and
    (W.SessionId=FEditorDrawn.SessionId)and(W.Binding=FEditorDrawn.Binding)and
    (W.Dpi=FEditorDrawn.Dpi)and(W.Width=FEditorDrawn.Width)and(W.Height=FEditorDrawn.Height)and
    (FEditorDrawn.Drawn>=W.Drawn)and FNativeObservationValid and FObservedEnabled and FObservedShown and
    (GetFocus=FChild)and(GetForegroundWindow=FRoot)and Interactive and GetHasDrawnCurrentSurface
  // The Rust Session independently reattests exact actual retained field
  // focus/selection/Drawn/exposure. This local witness alone never authorizes.
end;

procedure TRuneEmbeddedWin.DoSourceNativeSettled;
begin end;

procedure TRuneEmbeddedWin.RequestSourceNativeSettled;
begin
  CheckThread;
  if not(FRibbonMaskTracking or FEditorSourceTracking)or not FBound then Exit;
  if FInRust then FSourceNativeSettledOwed:=True
  else
    // Specialized presenter posts owner work only. No claim or business.
    try DoSourceNativeSettled except InvalidateNativeInput(True) end
end;

procedure TRuneEmbeddedWin.LeaveNativeCall;
begin
  FInRust:=False;
  // Only an explicitly queued exact retirement needs this once. Normal
  // native input and frame scheduling retain their existing behavior.
  if FRibbonMaskSyncDeferred then
  begin
    FRibbonMaskSyncDeferred:=False;
    QueueSync
  end;
  if FEditorSourceSyncDeferred then begin FEditorSourceSyncDeferred:=False;QueueSync end;
  if FSourceNativeSettledOwed then
  begin
    FSourceNativeSettledOwed:=False;
    // This is still a native window-procedure stack. Specialized hook only
    // posts a later owner turn, even if no compatible frame can be drawn.
    try DoSourceNativeSettled except InvalidateNativeInput(True) end
  end
end;

procedure TRuneEmbeddedWin.RetireInput;
begin
  CutHeaderFilterInput;FInputRetired := True;
  ClearLogicalKeys;
  InvalidateNativeInput(True);
  FHigh := #0;
  // No native or renderer call is allowed here: this can run from a component
  // removal notification. Normal synchronization or detach owns cancellation.
  if FBound then FPendingCancel := True;
end;

function TRuneEmbeddedWin.Interactive: Boolean;
var
  H: HWND;
begin
  Result := not FInputRetired and FBound and FVisible and not FFaulted and (FChild <> 0) and IsWindowVisible(FChild) and not IsIconic(FRoot);
  H := FChild;
  while Result and (H <> 0) do
  begin
    if not IsWindowEnabled(H) then
      Exit(False);
    if H = FRoot then
      Break;
    H := GetParent(H);
  end;
end;

procedure TRuneEmbeddedWin.Synchronize;
var
  R: TRect;
  W, H, D: Cardinal;
  S: Single;
  V, Focused, Created, Dark: Boolean;
  Surface:TRuneEmbedSurfaceV1;
begin
  if FChild = 0 then Exit;
  if FInRust then
  begin
    if FPendingRibbonMaskRevoke.Incarnation<>0 then FRibbonMaskSyncDeferred:=True
    else QueueSync;
    Exit
  end;
  ObserveNativeGeometry;
  FlushRibbonMaskRevoke; // owner thread, before any new binding or actual draw
  if FFaulted then Exit;
  if FNeedAncestors then
    UpdateAncestorHooks;
  if not GetClientRect(FChild, R) then
    Exit;
  W := Max(0, R.Right - R.Left);
  H := Max(0, R.Bottom - R.Top);
  V := (W > 0) and (H > 0) and IsWindowVisible(FChild) and IsWindowVisible(FRoot) and not IsIconic(FRoot);
  if not V and not FBound then
    Exit;
  D := GetDpiForWindow(FChild);
  if D = 0 then
    D := 96;
  S := D / 96;
  Focused := V and not FInputRetired and (GetFocus = FChild);
  FInRust := True;
  try
    Created := False;
    if FBound and FPendingCancel then
    begin
      FPendingCancel := False;
      CancelInputAndReleaseOwnedCapture;
      if FFaulted then Exit
    end;
    if not FBound then
    begin
      ClearLogicalKeys;
      Surface:=RuneEmbedWin32(FChild,W,H,S);
      if FStrictOwnerCellInput then Surface.Kind:=RUNE_EMBED_WIN32_OWNER_CELL; // explicit Win64 trusted owner-cell adapter
      if FSession = nil then
        FSession := TRuneEmbeddedSession.Create(FHost, Surface, Wake, Pointer(FChild))
      else
        FSession.Bind(Surface, Wake, Pointer(FChild));
      FDrawnGeneration := 0;
      FBound := True;
      Created := True;
      FWidth := W;
      FHeight := H;
      FDpi := D;
    end;
    if not V then
    begin
      StopTimer;
      if FVisible then
      begin
        CancelInputAndReleaseOwnedCapture;
        if FFaulted then Exit;
        FDrawnGeneration := 0;
        FSession.NativeFlagEvent(FSession.CaptureNativeInput(GetTickCount64), 13, 0)
      end;
      FVisible := False;
      FFocused := False;
      Exit;
    end;
    if Created or not FVisible then
    begin
      FSession.NativeFlagEvent(FSession.CaptureNativeInput(GetTickCount64), 13, 1);
      InvalidateRect(FChild, nil, False)
    end;
    FVisible := True;
    if (FWidth <> W) or (FHeight <> H) or (FDpi <> D) then
    begin
      FDrawnGeneration := 0;
      FSession.Resize(W, H, S);
      FWidth := W;
      FHeight := H;
      FDpi := D;
      InvalidateRect(FChild, nil, False);
    end;
    if Created or (Focused <> FFocused) then
    begin
      if FFocused and not Focused then
      begin
        CancelInputAndReleaseOwnedCapture;
        if FFaulted then Exit
      end
      else
        FSession.NativeFlagEvent(FSession.CaptureNativeInput(GetTickCount64), 12, Ord(Focused));
      FFocused := Focused;
    end;
    if FNeedTheme or Created then
    begin
      FNeedTheme := False;
      if ReadWindowsDark(Dark) and (Created or not FThemeKnown or (Dark <> FDark)) then
      begin
        FSession.NativeFlagEvent(FSession.CaptureNativeInput(GetTickCount64), 14, Ord(Dark));
        FDark := Dark;
        FThemeKnown := True;
        InvalidateRect(FChild, nil, False);
      end;
    end;
  finally
    LeaveNativeCall
  end;
end;

procedure TRuneEmbeddedWin.Refresh;
begin
  CheckThread;
  FNeedAncestors := True;
  QueueSync
end;

procedure TRuneEmbeddedWin.RequestFrame;
begin
  CheckThread;
  if (FChild <> 0) and not FFaulted and IsWindowVisible(FChild) and not IsIconic(FRoot) then
    InvalidateRect(FChild, nil, False);
end;

procedure TRuneEmbeddedWin.CancelInput;
var ObservedTimeMs: UInt64;
begin
  CutB1Ime;
  CutHeaderFilterInput;
  ObservedTimeMs := GetTickCount64;
  ClearLogicalKeys;
  FNativePrimaryHeld := False;
  FHigh := #0;
  FTracking := False;
  if FBound then
  begin
    FSession.NativePointerEvent(FSession.CaptureNativeInput(ObservedTimeMs), 5, 0, 0, 0, 0, 0, False);
    FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 11, 0);
    FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 12, 0);
  end;
  FFocused := False;
end;

procedure TRuneEmbeddedWin.ReleaseExactOwnedCapture(Child:HWND;SessionId:UInt64;Generation:Cardinal;Serial,Ingress:UInt64);
begin
  if not SamePrimaryAttachment(Child,SessionId,Generation) or (Serial=0) or (Serial<>FCaptureSerial) or
    (Ingress<>FPrimaryIngress) or (GetCapture<>Child) then Exit;
  FDeferredOwnedCaptureSerial:=Serial;
  ReleaseCapture;
  // Successful loss is synchronously observed by WM_CAPTURECHANGED. Never
  // clear a replacement serial; retain this exact debt if Win32 did not release.
  if SamePrimaryAttachment(Child,SessionId,Generation) and (Serial=FCaptureSerial) then
  begin
    if GetCapture<>Child then begin FDeferredOwnedCaptureSerial:=0;FCaptureReleaseRetrySerial:=0 end
    else if FCaptureReleaseRetrySerial<>Serial then
    begin
      FCaptureReleaseRetrySerial:=Serial;InvalidateNativeInput(True);
      FPendingCancel:=True;FRibbonMaskSyncDeferred:=True;QueueSync
    end
    else Fault('Cannot release exact owned Ribbon native capture') // bounded retry, fail closed
  end
end;

procedure TRuneEmbeddedWin.CancelInputAndReleaseOwnedCapture;
var Child:HWND; SessionId,Serial,Ingress:UInt64; Generation:Cardinal; Own:Boolean;
begin
  if not FRibbonMaskTracking then
  begin
    CancelInput;
    if GetCapture=FChild then ReleaseCapture;
    Exit
  end;
  // Capture ownership is continuous and exact, never just the HWND alias.
  Child:=FChild;SessionId:=FSession.SessionId;Generation:=FSession.Generation;
  Serial:=FCaptureSerial;Ingress:=FPrimaryIngress;
  Own:=(Serial<>0) and (GetCapture=Child) and
    ((FDeferredOwnedCaptureSerial=Serial) or (FNativePrimaryHeld and
      ((not FModalPrimaryHeld) or (FModalCaptureSerial=Serial))));
  if Own then FDeferredOwnedCaptureSerial:=Serial;
  if FModalPrimaryHeld then FModalRejectedPrimary:=True;
  FModalPrimaryHeld:=False;FModalPrimaryMask:=Default(TRuneAppliedRibbonMask);FModalCaptureSerial:=0;
  try CancelInput
  finally
    if Own then ReleaseExactOwnedCapture(Child,SessionId,Generation,Serial,Ingress)
  end
end;

procedure TRuneEmbeddedWin.WatchClosedPopupDraws(Value: Boolean);
begin
  CheckThread;
  if Value = FObserveClosedPopupDraws then Exit;
  FObserveClosedPopupDraws := Value;
  FClosedPopupDraw := 0;
end;

procedure TRuneEmbeddedWin.RecordClosedPopupDraw;
var Captured: TRuneEmbedPopupSnapshotV1;
begin
  FClosedPopupDraw := 0;
  if not FObserveClosedPopupDraws then Exit;
  // Frame returned DREW, and no window message or owner callback intervened.
  // Popup status is live. Capture it here before later input can change the logical plan.
  try
    Captured := FSession.ReadPopupGeometry;
  except
    on E: ERuneBridgeError do
      if (E.Status = RUNE_STALE) or (E.Status = RUNE_BUSY) or (E.Status = RUNE_UNSUPPORTED) then Exit
      else raise;
  end;
  if (Captured.Status <> RUNE_EMBED_POPUP_CLOSED) or (Captured.Popup <> 0) or
    (Captured.RectCount <> 0) or (Captured.Frame = 0) or
    (Captured.Session <> FDrawnSessionId) or (Captured.Generation <> FDrawnGeneration) then Exit;
  FClosedPopupGeometry := Captured;
  FClosedPopupDraw := FDrawnFrames;
end;

function TRuneEmbeddedWin.MatchesClosedPopupDraw(const Live: TRuneEmbedPopupSnapshotV1): Boolean;
begin
  CheckThread;
  Result := (FClosedPopupDraw <> 0) and (FClosedPopupDraw = FDrawnFrames) and
    (Live.Status = RUNE_EMBED_POPUP_CLOSED) and (Live.Popup = 0) and (Live.RectCount = 0) and
    (Live.Session = FClosedPopupGeometry.Session) and (Live.Generation = FClosedPopupGeometry.Generation) and
    (Live.Viewport = FClosedPopupGeometry.Viewport) and (Live.Frame = FClosedPopupGeometry.Frame) and
    (Live.WidthPx = FClosedPopupGeometry.WidthPx) and (Live.HeightPx = FClosedPopupGeometry.HeightPx) and
    (Live.Scale = FClosedPopupGeometry.Scale);
end;

procedure TRuneEmbeddedWin.QueueFrameReady;
begin
  if Assigned(FOnFrameReady) and not FFramePosted and FBound and FVisible
    and not FFaulted and (FChild <> 0) then
  begin
    FFramePosted := PostMessage(FChild, MsgFrameReady, WPARAM(FSession.SessionId),
      LPARAM(FSession.Generation));
    if not FFramePosted then
      raise ERuneError.Create('Cannot queue embedded frame notification');
  end;
end;

procedure TRuneEmbeddedWin.PaintFrame;
var
  R: TRuneEmbedFrameResult;
  Delay: Cardinal;
  EditorEpoch:UInt64;
begin
  if FInRust then
  begin
    QueueSync;
    Exit
  end;
  Synchronize;
  if not FBound or not FVisible or FFaulted then
    Exit;
  StopTimer;
  EditorEpoch:=FNativeInputEpoch;
  FInRust := True;
  try
    Inc(FFrameCalls);
    R := FSession.Frame;
    if (R.Flags and RUNE_EMBED_DREW) <> 0 then
    begin
      if FEditorSourceTracking and(FDrawnFrames=High(UInt64))then begin
        FNativeInputEpoch:=0;FEditorDrawn:=Default(TRuneOwnerEditorNativeWitness)
      end;
      Inc(FDrawnFrames);
      FDrawnSessionId := FSession.SessionId;
      FDrawnGeneration := FSession.Generation;
      if FObserveClosedPopupDraws then RecordClosedPopupDraw;
      RecordEditorDrawn(EditorEpoch);
    end;
  finally
    LeaveNativeCall
  end;
  if (R.Flags and RUNE_EMBED_HOST_CLOSE) <> 0 then
  begin
    if not FPublicClosePosted then
      FPublicClosePosted := PostMessage(FChild, MsgClose, WPARAM(FSession.SessionId), LPARAM(FSession.Generation));
    Exit;
  end;
  Delay := R.NextMs;
  if Delay <> RUNE_EMBED_IDLE then
  begin
    // 0 means another animation frame is already due. A timer yields to input and coalesces wakeups.
    FTimerArmed := SetTimer(FChild, UINT_PTR(Self), Max(Cardinal(1), Delay), nil) <> 0;
    if not FTimerArmed then
      raise ERuneError.Create('Cannot schedule the next Rune frame');
  end;
  QueueFrameReady;
end;

function TRuneEmbeddedWin.GetHasDrawnCurrentSurface: Boolean;
var
  R: TRect;
  D: Cardinal;
  Root: HWND;
begin
  CheckThread;
  Result := False;
  if not FBound or not FVisible or FFaulted or (FInRust and not FFrameObserver) or (FChild = 0) or
    (FDrawnGeneration = 0) or (FSession = nil) then
    Exit;
  if (FSession.SessionId <> FDrawnSessionId) or (FSession.Generation <> FDrawnGeneration) then
    Exit;
  Root := GetAncestor(FChild, GA_ROOT);
  // Check native geometry as well as the last synchronized state: a native
  // layout/visibility message can arrive before our coalesced synchronization.
  if (Root = 0) or (Root = FChild) or not IsWindowVisible(FChild) or
    not IsWindowVisible(Root) or IsIconic(Root) or not GetClientRect(FChild, R) then
    Exit;
  D := GetDpiForWindow(FChild);
  if D = 0 then
    D := 96;
  Result := (R.Width > 0) and (R.Height > 0) and (Cardinal(R.Width) = FWidth) and
    (Cardinal(R.Height) = FHeight) and (D = FDpi);
end;

procedure TRuneEmbeddedWin.Fault(const AMessage: string);
begin
  CutHeaderFilterInput;
  if FFaulted then
    Exit;
  ClearLogicalKeys;
  InvalidateNativeInput(True);
  FFaulted := True;
  FDrawnGeneration := 0;
  FLastError := AMessage;
  StopTimer;
  if FChild <> 0 then
    PostMessage(FChild, MsgFault, 0, 0);
end;

function TRuneEmbeddedWin.B1ImeAttachment:TRuneB1ImeScope;
begin
  Result:=Default(TRuneB1ImeScope);
  if not FStrictOwnerCellInput or not FBound or (FSession=nil) or (FChild=0) then Exit;
  Result.Child:=NativeUInt(FChild);Result.Session:=FSession.SessionId;
  Result.Generation:=FSession.Generation;Result.Epoch:=FB1ImeEpoch
end;

function TRuneEmbeddedWin.B1ImeCurrentScope(out Scope:TRuneB1ImeScope):Boolean;
var ClientRect,WindowRect:TRect;
begin
  Scope:=B1ImeAttachment;Result:=False;
  if (Scope.Epoch=0) or (Scope.Session=0) or FPendingCancel or not Interactive or
    (GetFocus<>FChild) or (FRoot=0) or (GetForegroundWindow<>FRoot) or
    not GetClientRect(FChild,ClientRect) or not GetWindowRect(FChild,WindowRect) then Exit;
  Scope.Dpi:=GetDpiForWindow(FChild);Scope.Left:=WindowRect.Left;Scope.Top:=WindowRect.Top;
  Scope.Right:=WindowRect.Right;Scope.Bottom:=WindowRect.Bottom;
  Scope.ClientWidth:=ClientRect.Right-ClientRect.Left;Scope.ClientHeight:=ClientRect.Bottom-ClientRect.Top;
  Result:=Scope.Valid
end;

procedure TRuneEmbeddedWin.CutB1Ime;
begin
  if not FStrictOwnerCellInput then Exit;
  FB1ImeFence.Abandon;
  if FB1ImeEpoch<>0 then
    if FB1ImeEpoch=High(UInt64) then FB1ImeEpoch:=0 else Inc(FB1ImeEpoch)
end;

procedure TRuneEmbeddedWin.RetireB1Ime;
begin
  CutB1Ime;FHigh:=#0;
  // Field-only retirement: existing deferred native cancellation owns
  // the worker's old composition and cannot execute a source effect.
  if FBound then begin FPendingCancel:=True;QueueSync end
end;

procedure TRuneEmbeddedWin.ObserveB1ImeScope;
var Scope:TRuneB1ImeScope;
begin
  if FB1ImeStartPending then begin RetireB1Ime;Exit end;
  if not FB1ImeFence.HasContext then Exit;
  if not B1ImeCurrentScope(Scope) or not FB1ImeFence.ContextMatches(Scope) then
    if FB1ImeFence.HasActive then RetireB1Ime else CutB1Ime
end;

function TRuneEmbeddedWin.StartB1Ime(ObservedTimeMs:UInt64):Boolean;
var Scope,Actual:TRuneB1ImeScope;Admission:TRuneNativeInputAdmission;
begin
  Result:=False;if not FStrictOwnerCellInput then Exit;
  CutB1Ime;FB1ImeFence.Clear;
  if not B1ImeCurrentScope(Scope) then Exit;
  FB1ImeStartPending:=True;
  try
    Result:=FSession.NativeIMEStart(FSession.CaptureNativeInput(ObservedTimeMs),Admission)
  finally
    FB1ImeStartPending:=False
  end;
  // False is ordinary/unowned START. Only a positive scoped native ACK
  // creates local ownership, and reentrant focus/geometry/input cuts win.
  if Admission=niaB1 then begin
    if not Result or not B1ImeCurrentScope(Actual) or not Scope.Matches(Actual) or not FB1ImeFence.StartAck(Scope) then
      begin FB1ImeFence.RejectAckedStart(Scope);RetireB1Ime end
    else FHigh:=#0;
    Result:=True
  end else if Result or FPendingCancel or FInputRetired then
    Result:=True // consumed stale original START, not an ACK and no ownership
end;

function TRuneEmbeddedWin.B1ImeComposition(Bits:LPARAM;ObservedTimeMs:UInt64):Boolean;
var Scope,Actual:TRuneB1ImeScope;Ctx:HIMC;S:UnicodeString;N:Integer;Admission:TRuneNativeInputAdmission;
  function ReadExactText(Kind:Cardinal;out Value:UnicodeString):Boolean;
  var Bytes,Got:Longint;
  begin
    Value:='';Result:=False;Bytes:=ImmGetCompositionStringW(Ctx,Kind,nil,0);
    if (Bytes<0) or Odd(Bytes) or (Bytes div SizeOf(WideChar)>RuneB1ImeMaxUnits) then Exit;
    if Bytes=0 then Exit(True);
    SetLength(Value,Bytes div SizeOf(WideChar));
    Got:=ImmGetCompositionStringW(Ctx,Kind,PWideChar(Value),Bytes);
    Result:=(Got=Bytes) and RuneB1ImeTextValid(Value)
  end;
  function SameScope:Boolean;
  begin Result:=B1ImeCurrentScope(Actual) and Scope.Matches(Actual) and FB1ImeFence.ActiveFor(Scope) end;
begin
  Result:=False;
  if FB1ImeFence.CancelledFor(B1ImeAttachment) then Exit(True);
  if not FB1ImeFence.HasActive then Exit;
  Result:=True; // this actual composition was locally ACKed; no stock retry
  if not B1ImeCurrentScope(Scope) or not FB1ImeFence.ActiveFor(Scope) then begin RetireB1Ime;Exit end;
  Ctx:=ImmGetContext(HWND(Scope.Child));if Ctx=0 then begin RetireB1Ime;Exit end;
  try
    if (Bits and GCS_RESULTSTR)<>0 then begin
      if not ReadExactText(GCS_RESULTSTR,S) then begin RetireB1Ime;Exit end;
      if not FB1ImeFence.DuplicateResult(Scope,S) then begin
        if not FB1ImeFence.BeginResult(Scope,S,ObservedTimeMs) then begin RetireB1Ime;Exit end;
        FHigh:=#0;
        // An empty result is not a native commit or early End. The real
        // later End tells the worker that this segment has no result.
        if S<>'' then begin
          if not FSession.NativeCommitText(FSession.CaptureNativeInput(ObservedTimeMs),S,True,Admission) or
            (Admission<>niaB1) or
            not SameScope or not FB1ImeFence.ResultAck(Scope,S,ObservedTimeMs) then begin RetireB1Ime;Exit end
        end
      end
    end;
    // Win32 may deliver the result and a continuing preedit in the same
    // message. Preserve that order. Only a real nonempty accepted preedit
    // re-arms the next segment; an empty tail cannot.
    if ((Bits and (GCS_COMPSTR or GCS_CURSORPOS))<>0) then begin
      if not SameScope or not ReadExactText(GCS_COMPSTR,S) then begin RetireB1Ime;Exit end;
      N:=ImmGetCompositionStringW(Ctx,GCS_CURSORPOS,nil,0);
      if (N< -1) or (N>Length(S)) then begin RetireB1Ime;Exit end;
      if N>=0 then begin
        if (N>0) and (N<Length(S)) and (Ord(S[N])>=$D800) and (Ord(S[N])<=$DBFF) then Dec(N);
        N:=Length(UTF8String(Copy(S,1,N)))
      end;
      if not FSession.NativeIMEPreedit(FSession.CaptureNativeInput(ObservedTimeMs),S,N,Admission) or
        (Admission<>niaB1) or
        not SameScope or not FB1ImeFence.PreeditAck(Scope,S) then begin RetireB1Ime;Exit end
    end
  finally
    ImmReleaseContext(HWND(Scope.Child),Ctx)
  end
end;

function TRuneEmbeddedWin.EndB1Ime(ObservedTimeMs:UInt64):Boolean;
var Scope,Actual:TRuneB1ImeScope;Admission:TRuneNativeInputAdmission;
begin
  Result:=False;Scope:=B1ImeAttachment;
  if FB1ImeFence.CancelledFor(Scope) then begin FB1ImeFence.EndCancelled(Scope);Exit(True) end;
  if not FB1ImeFence.HasActive then Exit;
  Result:=True;
  if not B1ImeCurrentScope(Scope) or not FB1ImeFence.EndObserved(Scope) then begin RetireB1Ime;Exit end;
  FHigh:=#0;
  // One actual End (existing kind11). The Rust worker decides whether
  // the latest segment result and key tails permit a draft, or cancel.
  if not FSession.NativeIMEEnd(FSession.CaptureNativeInput(ObservedTimeMs),Admission) or
    (Admission<>niaB1) then begin RetireB1Ime;Exit end;
  if not B1ImeCurrentScope(Actual) or not Scope.Matches(Actual) then CutB1Ime
end;

function TRuneEmbeddedWin.SuppressB1ImeChar(Msg:UINT;W:WPARAM;ObservedTimeMs:UInt64):Boolean;
var Scope:TRuneB1ImeScope;Channel:TRuneB1ImeTailChannel;
begin
  Result:=False;if not FB1ImeFence.HasContext then Exit;
  if not B1ImeCurrentScope(Scope) or not FB1ImeFence.ContextMatches(Scope) then begin ObserveB1ImeScope;Exit end;
  if W>$FFFF then Exit;
  if Msg=WM_IME_CHAR then Channel:=ritcImeChar else Channel:=ritcChar;
  Result:=FB1ImeFence.SuppressDuplicate(Scope,Channel,WideChar(W),ObservedTimeMs);
  if Result then FHigh:=#0
end;

function TRuneEmbeddedWin.TextUnit(C: WideChar; ObservedTimeMs: UInt64): Boolean;
var
  S: UnicodeString;
begin
  if (Ord(C) >= $D800) and (Ord(C) <= $DBFF) then
  begin
    FHigh := C;
    Exit(True)
  end;
  if (Ord(C) >= $DC00) and (Ord(C) <= $DFFF) then
  begin
    if FHigh = #0 then
      Exit(True);
    S := FHigh + C;
    FHigh := #0;
  end
  else
  begin
    FHigh := #0;
    if (C < ' ') or (Ord(C) = $7F) then
      Exit(False);
    S := C
  end;
  Result := FSession.NativeCommitText(FSession.CaptureNativeInput(ObservedTimeMs), S);
end;

function TRuneEmbeddedWin.ImeComposition(Bits: LPARAM; ObservedTimeMs: UInt64): Boolean;
var
  Ctx: HIMC;
  S: string;
  N: Integer;
  function ReadText(Kind: Cardinal): UnicodeString;
  var
    Bytes, Got: Longint;
  begin
    Result := '';
    Bytes := ImmGetCompositionStringW(Ctx, Kind, nil, 0);
    if (Bytes <= 0) or Odd(Bytes) then
      Exit;
    SetLength(Result, Bytes div SizeOf(WideChar));
    Got := ImmGetCompositionStringW(Ctx, Kind, PWideChar(Result), Bytes);
    if Got < 0 then
      Result := ''
    else
      SetLength(Result, Got div SizeOf(WideChar));
  end;

begin
  Result := False;
  Ctx := ImmGetContext(FChild);
  if Ctx = 0 then
    Exit;
  try
    if (Bits and GCS_RESULTSTR) <> 0 then
    begin
      S := ReadText(GCS_RESULTSTR);
      if FInputRetired then Exit(True);
      FHigh := #0;
      if S <> '' then
        Result := FSession.NativeCommitText(FSession.CaptureNativeInput(ObservedTimeMs), S, True)
      else
        Result := FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 11, 0);
    end;
    if not FInputRetired and ((Bits and (GCS_COMPSTR or GCS_CURSORPOS)) <> 0) then
    begin
      S := ReadText(GCS_COMPSTR);
      N := ImmGetCompositionStringW(Ctx, GCS_CURSORPOS, nil, 0);
      if N >= 0 then
      begin
        N := Min(N, Length(S));
        if (N > 0) and (N < Length(S)) and (Ord(S[N]) >= $D800) and (Ord(S[N]) <= $DBFF) then
          Dec(N);
        N := Length(UTF8String(Copy(S, 1, N)));
      end;
      if FInputRetired then Exit(True);
      Result := FSession.NativeIMEPreedit(FSession.CaptureNativeInput(ObservedTimeMs), S, N) or Result;
    end;
  finally
    ImmReleaseContext(FChild, Ctx)
  end;
end;

function TRuneEmbeddedWin.ForwardDialogKey(AVirtualKey: Word): Boolean;
var
  Name: string;
begin
  CheckThread;CutHeaderFilterInput;
  Result := False;
  if not Interactive or (GetFocus <> FChild) or FInRust then
    Exit;
  Name := KeyName(AVirtualKey);
  if Name = '' then
    Exit;
  FInRust := True;
  try
    Result := FSession.KeyDown(Name, Mods)
  finally
    LeaveNativeCall
  end;
  if Result and not FInputRetired then
    RequestFrame;
end;

function TRuneEmbeddedWin.ForwardNativeDialogKey(AVirtualKey: Word; ARepeat: Boolean; AObservedTimeMs: UInt64): Boolean;
var
  Name: string;
  Stamp: TRuneNativeInputStamp;
begin
  CheckThread;CutHeaderFilterInput;
  Result := False;
  if not Interactive or (GetFocus <> FChild) then
    Exit;
  if FInRust then
  begin
    if MeaningfulNestedKey(AVirtualKey) then RetireNestedMeaningfulInput;
    Exit(True) // targeted reentrant toolkit key never falls back to VCL
  end;
  if FPendingCancel then
  begin
    QueueSync;
    Exit(True);
  end;
  Name := KeyName(AVirtualKey);
  if Name = '' then
    Exit;
  FInRust := True;
  try
    Stamp := FSession.CaptureNativeInput(AObservedTimeMs);
    Result := FSession.NativeKeyEvent(Stamp, True, Name, Mods(ARepeat))
  finally
    LeaveNativeCall
  end;
  if Result and not FInputRetired then
    RequestFrame;
end;

function TargetedInputMessage(Msg: UINT): Boolean;
begin
  Result := ((Msg >= WM_MOUSEFIRST) and (Msg <= WM_MOUSELAST)) or
    ((Msg >= WM_KEYFIRST) and (Msg <= WM_KEYLAST)) or (Msg = WM_MOUSELEAVE) or
    (Msg = WM_UNICHAR) or (Msg = WM_IME_STARTCOMPOSITION) or
    (Msg = WM_IME_COMPOSITION) or (Msg = WM_IME_ENDCOMPOSITION) or
    (Msg = WM_IME_CHAR) or (Msg = WM_IME_KEYDOWN) or (Msg = WM_IME_KEYUP);
end;

function MeaningfulNestedInput(Msg:UINT;W:WPARAM):Boolean;
begin
  // No passive move/leave, modifiers/locks or matching key-release churn.
  // A swallowed pointer release cannot settle its actual held pair; treat it
  // as cancellation rather than advancing a normal matching Up receipt.
  case Msg of
    WM_LBUTTONDOWN,WM_LBUTTONUP,WM_LBUTTONDBLCLK,
    WM_RBUTTONDOWN,WM_RBUTTONUP,WM_RBUTTONDBLCLK,WM_MBUTTONDOWN,WM_MBUTTONUP,WM_MBUTTONDBLCLK,
    WM_XBUTTONDOWN,WM_XBUTTONUP,WM_XBUTTONDBLCLK,WM_MOUSEWHEEL,WM_MOUSEHWHEEL,
    WM_CHAR,WM_IME_STARTCOMPOSITION,WM_IME_COMPOSITION,
    WM_IME_ENDCOMPOSITION,WM_IME_CHAR:Result:=True;
    WM_KEYDOWN,WM_SYSKEYDOWN,WM_IME_KEYDOWN:Result:=MeaningfulNestedKey(Word(W));
    WM_UNICHAR:Result:=W<>$FFFF;
  else Result:=False end
end;

type
  TNestedInputRetirementRoute=(nirrNone,nirrLocalized,nirrEditor,nirrRibbon);
  TNestedInputRetirementPlan=record ClearKeys:Boolean;Route:TNestedInputRetirementRoute end;

function NestedInputRetirementPlan(Bound,Localized,EditorTracking,RibbonTracking:Boolean):TNestedInputRetirementPlan;
begin
  Result.ClearKeys:=Localized;Result.Route:=nirrNone;
  if not Bound then Exit;
  // Full-child editor and masked Ribbon tracking remain exclusive in their
  // existing enable/ACK paths. Prefer editor retirement if both are ever
  // observed, never fabricate an HRGN witness from a full-child attachment.
  if EditorTracking then Result.Route:=nirrEditor
  else if RibbonTracking then Result.Route:=nirrRibbon
  else if Localized then Result.Route:=nirrLocalized
end;

{$IFDEF RUNE_LOCALIZED_KEY_TEST}
function RuneTestNestedInputRetirement(Bound,Localized,EditorTracking,RibbonTracking:Boolean;out ClearKeys:Boolean):Integer;
var Plan:TNestedInputRetirementPlan;
begin
  Plan:=NestedInputRetirementPlan(Bound,Localized,EditorTracking,RibbonTracking);
  ClearKeys:=Plan.ClearKeys;Result:=Ord(Plan.Route)
end;
{$ENDIF}

procedure TRuneEmbeddedWin.RetireNestedMeaningfulInput;
var Plan:TNestedInputRetirementPlan;
begin
  if FB1ImeStartPending or FB1ImeFence.HasActive then RetireB1Ime
  else if FB1ImeFence.HasContext then CutB1Ime;
  Plan:=NestedInputRetirementPlan(FBound,FLocalizePlainTextKeys,FEditorSourceTracking,FRibbonMaskTracking);
  if Plan.ClearKeys then ClearLogicalKeys;
  case Plan.Route of
    nirrNone:Exit;
    nirrEditor:
      begin
        // No HRGN state, no synthetic input. Exact local witness is immediately
        // invalidated; existing deferred native cancel retires the worker lane.
        InvalidateNativeInput(False);FPendingCancel:=True;FEditorSourceSyncDeferred:=True;Exit
      end;
    nirrLocalized:
      begin FPendingCancel:=True;QueueSync;Exit end;
    nirrRibbon:begin end; // only the exact existing mask route below
  else Exit end;
  // Field-only, synchronous local revocation; no nested raw call or source
  // callback. The still-owed old Closed cleanup belongs to the worker.
  if FPrimaryIngress<>0 then
    if FPrimaryIngress=High(UInt64) then FPrimaryIngress:=0 else Inc(FPrimaryIngress);
  InvalidateNativeInput(True);
  FPendingCancel:=True;
  FModalRejectedPrimary:=True;
  // Keep exact original held ownership for deferred cancellation; it cannot
  // release replacement capture after a real WM_CAPTURECHANGED/ingress.
  FRibbonMaskSyncDeferred:=True;
  QueueSync
end;

function TRuneEmbeddedWin.SamePrimaryAttachment(Child:HWND;SessionId:UInt64;Generation:Cardinal):Boolean;
begin
  Result:=FBound and (FChild=Child) and (Child<>0) and (FSession<>nil) and
    (FSession.SessionId=SessionId) and (FSession.Generation=Generation)
end;

function TRuneEmbeddedWin.StrictPrimaryValid(Child:HWND;SessionId:UInt64;Generation:Cardinal):Boolean;
begin
  Result:=SamePrimaryAttachment(Child,SessionId,Generation) and not FInputRetired and
    not FFaulted and not FPendingCancel and IsWindow(Child) and (GetFocus=Child) and
    ((GetCapture=0) or (GetCapture=Child))
end;

procedure TRuneEmbeddedWin.RejectStrictPrimary(Child:HWND;SessionId:UInt64;Generation:Cardinal);
begin
  // Alien/stale old native stacks may consume their own message, never alter
  // flags, capture or authority of a replacement session sharing the HWND.
  if not SamePrimaryAttachment(Child,SessionId,Generation) then Exit;
  FNativePrimaryHeld:=False;FStrictRejectedPrimary:=True;
  if FInputRetired or FFaulted then begin FPendingCancel:=FBound;QueueSync end
  else FSession.NativePointerEvent(FSession.CaptureNativeInput(GetTickCount64),5,0,0,0,0,0,False)
end;

procedure TRuneEmbeddedWin.SetModalMaskReader(const Reader:TRuneNativeModalMaskReader);
begin
  CheckThread;
  if (FChild<>0) or (FSession<>nil) then raise ERuneError.Create('Set native modal reader before binding');
  FModalMaskReader:=Reader
end;

function ModalStripPoint(const Mask:TRuneAppliedRibbonMask;const P:TPoint):Boolean;
var I:Integer;X,Y:Cardinal;
begin
  Result:=False;
  if (Mask.Incarnation=0) or (Mask.Snapshot.Status<>RUNE_EMBED_POPUP_PRESENTED) or
    (Mask.Snapshot.Popup=0) or (Mask.Snapshot.RectCount=0) or (Mask.Snapshot.RectCount>33) or
    (P.X<0) or (P.Y<0) then Exit;
  X:=Cardinal(P.X);Y:=Cardinal(P.Y);
  if (X<Mask.Strip.Left) or (X>=Mask.Strip.Right) or (Y<Mask.Strip.Top) or (Y>=Mask.Strip.Bottom) then Exit;
  for I:=0 to Integer(Mask.Snapshot.RectCount)-1 do
    with Mask.Snapshot.Rects[I] do
      if (X>=Left) and (X<Right) and (Y>=Top) and (Y<Bottom) then Exit;
  Result:=True
end;

function CompatibleModalPrimary(const Old,Current:TRuneAppliedRibbonMask):Boolean;
var I:Integer;
begin
  Result:=False;
  if (Old.Incarnation=0) or (Current.Incarnation=0) or (Old.InputEpoch=0) or
    (Old.InputEpoch<>Current.InputEpoch) or (Old.Window<>Current.Window) or (Old.Attachment<>Current.Attachment) or
    (Old.Snapshot.Status<>RUNE_EMBED_POPUP_PRESENTED) or (Current.Snapshot.Status<>RUNE_EMBED_POPUP_PRESENTED) or
    (Old.Snapshot.Session<>Current.Snapshot.Session) or (Old.Snapshot.Generation<>Current.Snapshot.Generation) or
    (Old.Snapshot.Viewport<>Current.Snapshot.Viewport) or (Old.Snapshot.Popup=0) or
    (Old.Snapshot.Popup<>Current.Snapshot.Popup) or (Current.Snapshot.Frame<Old.Snapshot.Frame) or
    (Old.Snapshot.WidthPx<>Current.Snapshot.WidthPx) or (Old.Snapshot.HeightPx<>Current.Snapshot.HeightPx) or
    (Old.Snapshot.Scale<>Current.Snapshot.Scale) or (Old.Snapshot.RectCount=0) or
    (Old.Snapshot.RectCount>33) or (Old.Snapshot.RectCount<>Current.Snapshot.RectCount) or
    not CompareMem(@Old.Strip,@Current.Strip,SizeOf(Old.Strip)) then Exit;
  for I:=0 to Integer(Old.Snapshot.RectCount)-1 do
    if not CompareMem(@Old.Snapshot.Rects[I],@Current.Snapshot.Rects[I],SizeOf(Old.Snapshot.Rects[I])) then Exit;
  Result:=True
end;

function TRuneEmbeddedWin.ModalPrimaryValid(Child:HWND;SessionId:UInt64;Generation:Cardinal;
  InputEpoch,CaptureSerial,Ingress:UInt64;ExpectedCapture:HWND;const Mask:TRuneAppliedRibbonMask):Boolean;
var Actual:TRuneAppliedRibbonMask;
begin
  // Only the pure cached reader may run on this native stack. An actual
  // announced compatible later frame is permitted at Up, never during this call.
  Result:=SamePrimaryAttachment(Child,SessionId,Generation) and not FInputRetired and
    not FFaulted and not FPendingCancel and (InputEpoch<>0) and (InputEpoch=FNativeInputEpoch) and
    (Mask.InputEpoch=InputEpoch) and (CaptureSerial<>0) and (CaptureSerial=FCaptureSerial) and
    (Ingress<>0) and (Ingress=FPrimaryIngress) and IsWindow(Child) and (GetFocus=Child) and
    (GetCapture=ExpectedCapture) and Assigned(FModalMaskReader) and
    FModalMaskReader(Mask,False,Actual) and (Actual.Incarnation=Mask.Incarnation) and
    (Actual.Snapshot.Frame=Mask.Snapshot.Frame) and CompatibleModalPrimary(Mask,Actual)
end;

procedure TRuneEmbeddedWin.RejectModalPrimary(Child:HWND;SessionId:UInt64;Generation:Cardinal;
  Ingress:UInt64);
var ReleaseOwn:Boolean;CaptureSerial:UInt64;
begin
  // Never release/modify a foreign or replacement native capture. The exact
  // originating targeted tail is consumed and the actual V2 receipt canceled.
  if not SamePrimaryAttachment(Child,SessionId,Generation) or (Ingress<>FPrimaryIngress) then Exit;
  CaptureSerial:=FCaptureSerial;
  ReleaseOwn:=FModalPrimaryHeld and FNativePrimaryHeld and SameRibbonMaskBinding(FModalPrimaryMask) and
    (CaptureSerial<>0) and (CaptureSerial=FModalCaptureSerial) and (GetCapture=Child);
  if ReleaseOwn then FDeferredOwnedCaptureSerial:=CaptureSerial;
  FNativePrimaryHeld:=False;FModalPrimaryHeld:=False;FModalRejectedPrimary:=True;
  FModalPrimaryMask:=Default(TRuneAppliedRibbonMask);FModalCaptureSerial:=0;
  try
    if FInputRetired or FFaulted then begin FPendingCancel:=FBound;QueueSync end
    else FSession.NativePointerEvent(FSession.CaptureNativeInput(GetTickCount64),5,0,0,0,0,0,False)
  finally
    if ReleaseOwn then ReleaseExactOwnedCapture(Child,SessionId,Generation,CaptureSerial,Ingress)
  end
end;

function TRuneEmbeddedWin.GetCallbackActive:Boolean;
begin Result:=FInRust or(FHeaderOuter<>0) end;

procedure TRuneEmbeddedWin.CutHeaderFilterInput;
begin
  if FStrictOwnerCellInput then begin FHeaderPair.Cut;FHeaderScope:=Default(TRuneHeaderFilterNativeWitness) end
end;

function TRuneEmbeddedWin.HeaderScopeCurrent:Boolean;
begin
  Result:=FStrictOwnerCellInput and not FRibbonMaskTracking and
    (FHeaderScope.Host=FHost)and(FHeaderScope.Adapter=NativeUInt(Self))and
    SamePrimaryAttachment(HWND(FHeaderScope.Child),FHeaderScope.Session,FHeaderScope.Generation)and
    not FInputRetired and not FFaulted and not FPendingCancel
end;

function TRuneEmbeddedWin.BeginHeaderFilterMessage(Msg:UINT;W:WPARAM;L:LPARAM):UInt64;
begin
  Result:=0;if not FStrictOwnerCellInput then Exit;
  // The one expected nested own release is permitted only after the original
  // raw Up returned handled, before the actual ReleaseCapture call completes.
  if Msg=WM_CAPTURECHANGED then
  begin
    if (FHeaderOuter<>0)and FInRust and not FNativePrimaryHeld and (L=0)and
      (GetCapture=0)and HeaderScopeCurrent and FHeaderPair.ObserveRelease then Exit;
    CutHeaderFilterInput;Exit
  end;
  // Normal focus gain from this very Down before raw delivery is not loss.
  // Any old focus-loss/cancel or later reentrant gain still cuts the pair.
  if (Msg=WM_SETFOCUS)and(FHeaderOuter<>0)and FHeaderPair.DownOuter and FInRust and
    HeaderScopeCurrent and(GetFocus=FChild)then Exit;
  if (Msg=WM_LBUTTONDOWN)or(Msg=WM_LBUTTONUP)then
  begin
    if FInRust or(FHeaderOuter<>0)or not FBound or(FSession=nil)or FRibbonMaskTracking or
      FInputRetired or FFaulted or FPendingCancel or not Interactive then begin CutHeaderFilterInput;Exit end;
    if Msg=WM_LBUTTONDOWN then
    begin
      Result:=FHeaderPair.BeginDown;
      if Result<>0 then
      begin
        FHeaderScope:=Default(TRuneHeaderFilterNativeWitness);
        FHeaderScope.Host:=FHost;FHeaderScope.Adapter:=NativeUInt(Self);
        FHeaderScope.Child:=NativeUInt(FChild);FHeaderScope.Session:=FSession.SessionId;
        FHeaderScope.Generation:=FSession.Generation;FHeaderScope.Epoch:=Result
      end
    end
    else if HeaderScopeCurrent and FNativePrimaryHeld and(GetCapture=FChild)then Result:=FHeaderPair.BeginUp
    else CutHeaderFilterInput;
    if Result<>0 then FHeaderOuter:=Result;
    Exit
  end;
  if (Msg=WM_MOUSEACTIVATE)or(Msg=WM_KILLFOCUS)or(Msg=WM_SETFOCUS)or(Msg=WM_CANCELMODE)or
    (Msg=WM_WINDOWPOSCHANGED)or(Msg=WM_SIZE)or(Msg=WM_SHOWWINDOW)or(Msg=WM_ENABLE)or
    (Msg=WM_DPICHANGED_AFTERPARENT)or(Msg=WM_DESTROY)or(Msg=WM_INPUTLANGCHANGE)or
    (Msg=WM_THEMECHANGED)or(Msg=WM_SETTINGCHANGE)or
    (TargetedInputMessage(Msg)and((Msg<>WM_MOUSEMOVE)or FInRust or(FHeaderOuter<>0)))then
    CutHeaderFilterInput
end;

procedure TRuneEmbeddedWin.EndHeaderFilterMessage(Ticket:UInt64;Msg:UINT);
begin
  if (Ticket=0)or(FHeaderOuter<>Ticket)then Exit;
  // Called only after the complete child subclass wrapper (including any
  // default processing, native notifications and LeaveNativeCall) returns.
  // No callable user/worker/native operation follows successful Finish.
  if FInRust or not HeaderScopeCurrent then CutHeaderFilterInput
  else if FHeaderPair.Epoch=Ticket then
  begin
    if Msg=WM_LBUTTONDOWN then
    begin if not FNativePrimaryHeld or(GetCapture<>FChild)then CutHeaderFilterInput end
    else if (Msg<>WM_LBUTTONUP)or FNativePrimaryHeld or(GetCapture<>0)then CutHeaderFilterInput;
    if FHeaderPair.Epoch=Ticket then FHeaderPair.Finish(Ticket)
  end;
  FHeaderOuter:=0
end;

function TRuneEmbeddedWin.CaptureHeaderFilterNative(out W:TRuneHeaderFilterNativeWitness):Boolean;
begin
  CheckThread;W:=Default(TRuneHeaderFilterNativeWitness);
  Result:=FInRust and(FHeaderOuter<>0)and FHeaderPair.Capturable(FHeaderOuter)and
    HeaderScopeCurrent and FNativePrimaryHeld and(GetCapture=FChild)and(GetFocus=FChild)and
    (FDrawnSessionId=FHeaderScope.Session)and(FDrawnGeneration=FHeaderScope.Generation);
  if Result then W:=FHeaderScope
end;

function TRuneEmbeddedWin.HeaderFilterNativeCurrent(const W:TRuneHeaderFilterNativeWitness):Boolean;
begin
  CheckThread;
  Result:=(FHeaderOuter=0)and not FInRust and HeaderScopeCurrent and FHeaderPair.Current(W.Epoch)and
    (W.Host=FHeaderScope.Host)and(W.Adapter=FHeaderScope.Adapter)and(W.Child=FHeaderScope.Child)and
    (W.Session=FHeaderScope.Session)and(W.Generation=FHeaderScope.Generation)and
    (W.Epoch=FHeaderScope.Epoch)and not FNativePrimaryHeld and(GetCapture=0)and(GetFocus=FChild)and
    Interactive and GetHasDrawnCurrentSurface
end;

function TRuneEmbeddedWin.InputMessage(Msg: UINT; W: WPARAM; L: LPARAM; out AResult: LRESULT): Boolean;
var
  X, Y, S, DX, DY: Single;
  P: TPoint;
  Tracker: TTrackMouseEvent;
  K: string;
  WasCaptured, HadCapture,ModalCandidate,ModalUpValid,AcquiredByThis,GuardedIngress,ScopedKey,PairedKey,KeyDownNow:Boolean;
  ModalMask,ModalHint:TRuneAppliedRibbonMask;
  Code,KeyMods,KeyScan:Cardinal;
  KeyFamily:TRuneNativeKeyFamily;
  ObservedTimeMs: UInt64;
  ObservedChild,PreviousCapture:HWND;
  ObservedGeneration:Cardinal;
  ObservedSession,ObservedInputEpoch,ObservedCaptureSerial,ObservedIngress:UInt64;
  Stamp: TRuneNativeInputStamp;
  B1Pointer:TRuneB1PointerButton;
  B1Scope,B1Actual:TRuneB1ImeScope;
  B1BoundaryCandidate:Boolean;
  B1Admission:TRuneNativeInputAdmission;
begin
  AResult := 0;
  Result := False;
  B1Pointer:=B1ImePointerButton(Msg,W);
  if FStrictOwnerCellInput and (B1Pointer<>ribNone) then begin
    B1Scope:=B1ImeAttachment;
    if B1ImePointerUp(Msg) then begin
      if FB1ImeRejectedPointer.ConsumeUp(B1Scope,B1Pointer) then begin
        if B1Pointer in [ribX1,ribX2] then AResult:=1;
        Exit(True)
      end
    end else FB1ImeRejectedPointer.ObserveDown(B1Scope,B1Pointer)
  end;
  if FInputRetired then
  begin
    // Already targeted input is stale. Do not replay it through another
    // toolkit, and do not enter the renderer before deferred native concealment.
    Result := TargetedInputMessage(Msg);
    Exit;
  end;
  if FInRust then
  begin
    if (B1Pointer<>ribNone) and not B1ImePointerUp(Msg) and
      (FB1ImeFence.HasActive or FB1ImeStartPending) then begin
      FB1ImeRejectedPointer.Mark(B1ImeAttachment,B1Pointer);
      if B1Pointer in [ribX1,ribX2] then AResult:=1
    end;
    if MeaningfulNestedInput(Msg,W) or (FLocalizePlainTextKeys and
       ((Msg=WM_KEYDOWN) or (Msg=WM_SYSKEYDOWN) or (Msg=WM_KEYUP) or (Msg=WM_SYSKEYUP) or
        (Msg=WM_DEADCHAR) or (Msg=WM_SYSDEADCHAR))) or
       ((FB1ImeStartPending or FB1ImeFence.HasActive) and
        ((Msg=WM_KEYUP) or (Msg=WM_SYSKEYUP) or (Msg=WM_IME_KEYUP))) then RetireNestedMeaningfulInput;
    Exit(TargetedInputMessage(Msg))
  end;
  if FB1ImeFence.CancelledFor(B1ImeAttachment) and
    ((Msg=WM_IME_COMPOSITION) or (Msg=WM_IME_ENDCOMPOSITION) or (Msg=WM_IME_CHAR)) then begin
    if Msg=WM_IME_ENDCOMPOSITION then begin
      FB1ImeFence.EndCancelled(B1ImeAttachment);
      if FLocalizePlainTextKeys then begin FPlainIme:=False;FPlainDeadPending:=False end;
      FHigh:=#0
    end;
    Exit(True)
  end;
  if (Msg=WM_CHAR) and FB1ImeFence.CancelledCharFor(B1ImeAttachment) then
    Exit(True); // exact prior ACKed attachment, ambiguous old converted char until real new input
  if not Interactive then
    Exit;
  // Stamp ingress before SetFocus, model callbacks or any synchronous draw.
  // GetTickCount64 is monotonic and does not wrap at the 32-bit message clock.
  ObservedTimeMs := GetTickCount64;
  if FPendingCancel then
  begin
    // Do not admit a new gesture while a prior native loss is still deferred.
    QueueSync;
    Exit(TargetedInputMessage(Msg));
  end;
  if FB1ImeFence.HasContext and
    ((Msg=WM_LBUTTONDOWN) or (Msg=WM_LBUTTONDBLCLK) or (Msg=WM_RBUTTONDOWN) or (Msg=WM_RBUTTONDBLCLK) or
     (Msg=WM_MBUTTONDOWN) or (Msg=WM_MBUTTONDBLCLK) or (Msg=WM_XBUTTONDOWN) or (Msg=WM_XBUTTONDBLCLK) or
     (Msg=WM_MOUSEWHEEL) or (Msg=WM_MOUSEHWHEEL)) then begin
    // An actual pointer path has native focus/capture/dispatch early exits.
    // Do not silence End of an ACKed composition and merely assume its raw
    // cancellation. This one old composition gesture retires via the existing
    // deferred native cancel; a fresh new gesture follows after it settles.
    if FB1ImeFence.HasActive then begin
      if B1Pointer<>ribNone then FB1ImeRejectedPointer.Mark(B1ImeAttachment,B1Pointer);
      if B1Pointer in [ribX1,ribX2] then AResult:=1;
      RetireB1Ime;Exit(True)
    end
    else CutB1Ime
  end;
  S := FDpi / 96;
  if S <= 0 then
    Exit;
  X := SmallInt(LOWORD(NativeUInt(L))) / S;
  Y := SmallInt(HIWORD(NativeUInt(L))) / S;
  ModalCandidate:=False;ModalUpValid:=False;GuardedIngress:=False;
  ModalMask:=Default(TRuneAppliedRibbonMask);ModalHint:=Default(TRuneAppliedRibbonMask);
  ObservedChild:=0;ObservedSession:=0;ObservedGeneration:=0;
  ObservedInputEpoch:=0;ObservedCaptureSerial:=0;ObservedIngress:=0;
  // Full actual applied-mask read before FInRust and any native focus/capture.
  // Ordinary embeds incur no read. FLastRibbonMask alone is never authority:
  // the old known receipt can only help fail closed on an unavailable proof.
  if FRibbonMaskTracking and Assigned(FModalMaskReader) and
    ((Msg=WM_LBUTTONDOWN) or (Msg=WM_LBUTTONDBLCLK) or (Msg=WM_LBUTTONUP)) then
  begin
    // Capture original native stack before any full mask reader, including
    // false or now-closed readback. A newer ingress never inherits this message.
    GuardedIngress:=True;
    if FPrimaryIngress<>0 then
      if FPrimaryIngress=High(UInt64) then FPrimaryIngress:=0 else Inc(FPrimaryIngress);
    ObservedChild:=FChild;ObservedSession:=FSession.SessionId;ObservedGeneration:=FSession.Generation;
    ObservedInputEpoch:=FNativeInputEpoch;ObservedCaptureSerial:=FCaptureSerial;ObservedIngress:=FPrimaryIngress;
    if (Msg=WM_LBUTTONDOWN) or (Msg=WM_LBUTTONDBLCLK) then
    begin
      P:=Point(SmallInt(LOWORD(NativeUInt(L))),SmallInt(HIWORD(NativeUInt(L))));
      if FModalPrimaryHeld then ModalCandidate:=True
      else
      begin
        // An exact pending external revoke or durable last ACK is only a
        // denial hint. A newer closed/different region never retargets this
        // original old-modal press into an ordinary current stock control.
        if SameRibbonMaskBinding(FPendingRibbonMaskRevoke) and ModalStripPoint(FPendingRibbonMaskRevoke,P) then
          ModalHint:=FPendingRibbonMaskRevoke
        else if SameRibbonMaskBinding(FLastAcknowledgedRibbonMask) and ModalStripPoint(FLastAcknowledgedRibbonMask,P) then
          ModalHint:=FLastAcknowledgedRibbonMask;
        if ModalHint.Incarnation<>0 then
        begin
          ModalCandidate:=True;
          if (FPendingRibbonMaskRevoke.Incarnation<>0) or
            not FModalMaskReader(Default(TRuneAppliedRibbonMask),True,ModalMask) or
            not CompatibleModalPrimary(ModalHint,ModalMask) or not ModalStripPoint(ModalMask,P) then
            ModalMask:=Default(TRuneAppliedRibbonMask)
        end
      end
    end
    else if (Msg=WM_LBUTTONUP) and FModalPrimaryHeld and not FModalRejectedPrimary then
      ModalUpValid:=FModalMaskReader(Default(TRuneAppliedRibbonMask),True,ModalMask) and
        CompatibleModalPrimary(FModalPrimaryMask,ModalMask) and (FModalCaptureSerial=ObservedCaptureSerial);
    if not SamePrimaryAttachment(ObservedChild,ObservedSession,ObservedGeneration) or
      (ObservedIngress<>FPrimaryIngress) then Exit(True);
    if (ObservedIngress=0) or (ObservedInputEpoch<>FNativeInputEpoch) or
      (ObservedCaptureSerial<>FCaptureSerial) then
    begin
      // A real native loss in this exact old stack, never a replacement's flags.
      FInRust:=True;
      try RejectModalPrimary(ObservedChild,ObservedSession,ObservedGeneration,ObservedIngress)
      finally LeaveNativeCall end;
      Exit(True)
    end
  end;
  FInRust := True;
  try
    case Msg of
      WM_MOUSEMOVE:
        begin
          if not FTracking then
          begin
            Tracker := Default (TTrackMouseEvent);
            Tracker.cbSize := SizeOf(Tracker);
            Tracker.dwFlags := TME_LEAVE;
            Tracker.hwndTrack := FChild;
            FTracking := TrackMouseEvent(Tracker);
          end;
          if FInputRetired then Exit(True);
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          FSession.NativePointerEvent(Stamp, 1, X, Y, 0, 0, Mods, GetCapture = FChild);
          Result := True;
        end;
      WM_MOUSELEAVE:
        begin
          FTracking := False;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          FSession.NativePointerEvent(Stamp, 4, 0, 0, 0, 0, 0, False);
          Result := True
        end;
      WM_LBUTTONDOWN, WM_LBUTTONDBLCLK:
        begin
          if not GuardedIngress then begin
            ObservedChild:=FChild;ObservedSession:=FSession.SessionId;ObservedGeneration:=FSession.Generation;
          end;
          if FStrictOwnerCellInput and not ModalCandidate then
          begin
            if (GetCapture<>0) and (GetCapture<>ObservedChild) then
            begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
          end;
          FStrictRejectedPrimary:=False;FModalRejectedPrimary:=False;
          if ModalCandidate and ((GetCapture<>0) or (ModalMask.Incarnation=0) or
            not ModalPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration,ObservedInputEpoch,ObservedCaptureSerial,ObservedIngress,0,ModalMask)) then
          begin RejectModalPrimary(ObservedChild,ObservedSession,ObservedGeneration,ObservedIngress);Exit(True) end;
          Winapi.Windows.SetFocus(FChild);
          if GuardedIngress and (ObservedIngress<>FPrimaryIngress) then Exit(True);
          if ModalCandidate and not ModalPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration,ObservedInputEpoch,ObservedCaptureSerial,ObservedIngress,0,ModalMask) then
          begin RejectModalPrimary(ObservedChild,ObservedSession,ObservedGeneration,ObservedIngress);Exit(True) end;
          if FStrictOwnerCellInput and not ModalCandidate and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
          begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
          if FInputRetired then Exit(True);
          if GetFocus = FChild then
          begin
            if not FFocused then
              FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 12, 1);
            if GuardedIngress and (ObservedIngress<>FPrimaryIngress) then Exit(True);
            if FStrictOwnerCellInput and not ModalCandidate and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
            begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
            FFocused := True
          end;
          if FInputRetired then Exit(True);
          if FStrictOwnerCellInput and not ModalCandidate and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
          begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
          if ModalCandidate and not ModalPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration,ObservedInputEpoch,ObservedCaptureSerial,ObservedIngress,0,ModalMask) then
          begin RejectModalPrimary(ObservedChild,ObservedSession,ObservedGeneration,ObservedIngress);Exit(True) end;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          Result := FSession.NativePointerEvent(Stamp, 2, X, Y, 0, 0, Mods, GetCapture = FChild, FStrictOwnerCellInput and (Msg=WM_LBUTTONDBLCLK));
          if GuardedIngress and (ObservedIngress<>FPrimaryIngress) then Exit(True);
          if ModalCandidate and not ModalPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration,ObservedInputEpoch,ObservedCaptureSerial,ObservedIngress,0,ModalMask) then
          begin RejectModalPrimary(ObservedChild,ObservedSession,ObservedGeneration,ObservedIngress);Exit(True) end;
          if FStrictOwnerCellInput and not ModalCandidate and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
          begin RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);Exit(True) end;
          if Result and not FInputRetired then
          begin
            HadCapture:=GetCapture=ObservedChild;
            PreviousCapture:=Winapi.Windows.SetCapture(FChild);
            // Capture may succeed while a nested actual message retires the
            // gesture. Retain only the exact continuous acquisition from none
            // as a release-only tombstone, never as a held source receipt.
            AcquiredByThis:=GuardedIngress and not HadCapture and (PreviousCapture=0) and
              (GetCapture=ObservedChild) and SamePrimaryAttachment(ObservedChild,ObservedSession,ObservedGeneration) and
              (ObservedCaptureSerial<>0) and (ObservedCaptureSerial=FCaptureSerial);
            if AcquiredByThis then FDeferredOwnedCaptureSerial:=ObservedCaptureSerial;
            if GuardedIngress and ((ObservedIngress<>FPrimaryIngress) or
              not SamePrimaryAttachment(ObservedChild,ObservedSession,ObservedGeneration) or
              (ObservedCaptureSerial<>FCaptureSerial)) then Exit(True);
            if ModalCandidate and (not AcquiredByThis or not ModalPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration,ObservedInputEpoch,ObservedCaptureSerial,ObservedIngress,ObservedChild,ModalMask)) then
            begin
              try RejectModalPrimary(ObservedChild,ObservedSession,ObservedGeneration,ObservedIngress)
              finally
                if AcquiredByThis then ReleaseExactOwnedCapture(ObservedChild,ObservedSession,ObservedGeneration,ObservedCaptureSerial,ObservedIngress)
              end;
              Exit(True)
            end;
            if FStrictOwnerCellInput and not ModalCandidate and not StrictPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration) then
            begin
              RejectStrictPrimary(ObservedChild,ObservedSession,ObservedGeneration);
              if GuardedIngress then begin
                if AcquiredByThis then ReleaseExactOwnedCapture(ObservedChild,ObservedSession,ObservedGeneration,ObservedCaptureSerial,ObservedIngress)
              end else if (GetCapture=ObservedChild) and SamePrimaryAttachment(ObservedChild,ObservedSession,ObservedGeneration) then ReleaseCapture;
              Exit(True)
            end;
            FNativePrimaryHeld := GetCapture = FChild;
            if (Msg=WM_LBUTTONDOWN)and not ModalCandidate and not GuardedIngress and
              FNativePrimaryHeld and not HadCapture and(PreviousCapture=0)and HeaderScopeCurrent then
              FHeaderPair.DownAccepted(FHeaderOuter);
            if ModalCandidate then
            begin
              FModalPrimaryHeld:=FNativePrimaryHeld;
              if FModalPrimaryHeld then begin FModalPrimaryMask:=ModalMask;FModalCaptureSerial:=FCaptureSerial end
              else begin RejectModalPrimary(ObservedChild,ObservedSession,ObservedGeneration,ObservedIngress);Exit(True) end;
            end
            else if not FNativePrimaryHeld then
              // Native capture failed; explicitly cancel, never synthesize a release.
              FSession.NativePointerEvent(FSession.CaptureNativeInput(GetTickCount64), 5, 0, 0, 0, 0, 0, False);
          end
          else if ModalCandidate then FModalRejectedPrimary:=True;
          Result := True;
        end;
      WM_LBUTTONUP:
        begin
          if FStrictRejectedPrimary or FModalRejectedPrimary then
          begin
            FStrictRejectedPrimary:=False;FModalRejectedPrimary:=False;FModalPrimaryHeld:=False;
            FModalPrimaryMask:=Default(TRuneAppliedRibbonMask);FModalCaptureSerial:=0;
            Exit(True)
          end;
          ModalCandidate:=FModalPrimaryHeld;
          if ModalCandidate then
          begin
            if not GuardedIngress then Exit(True);
            if not ModalUpValid or (GetCapture<>ObservedChild) or not ModalPrimaryValid(ObservedChild,ObservedSession,ObservedGeneration,ObservedInputEpoch,ObservedCaptureSerial,ObservedIngress,ObservedChild,ModalMask) then
            begin
              RejectModalPrimary(ObservedChild,ObservedSession,ObservedGeneration,ObservedIngress);
              if SamePrimaryAttachment(ObservedChild,ObservedSession,ObservedGeneration) and (ObservedIngress=FPrimaryIngress) then
                FModalRejectedPrimary:=False; // this exact Up already consumed its tail
              // RejectModalPrimary releases only known original continuous
              // capture, never another capture reacquired by this HWND.
              Exit(True)
            end;
          end;
          HadCapture := GetCapture = FChild;
          WasCaptured := FNativePrimaryHeld and HadCapture;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          if WasCaptured and not ModalCandidate and not GuardedIngress and HeaderScopeCurrent then
            FHeaderPair.RawUp(FHeaderOuter);
          // The raw result retains its ordinary meaning. Only an actual true
          // primary Up can continue this negative continuity record.
          if FSession.NativePointerEvent(Stamp, 3, X, Y, 0, 0, Mods, WasCaptured) then
            FHeaderPair.RawReturn(FHeaderOuter,True)
          else FHeaderPair.RawReturn(FHeaderOuter,False);
          if GuardedIngress and (not SamePrimaryAttachment(ObservedChild,ObservedSession,ObservedGeneration) or
            (ObservedIngress<>FPrimaryIngress) or (ObservedCaptureSerial<>FCaptureSerial)) then Exit(True);
          FNativePrimaryHeld := False;
          if ModalCandidate then begin FModalPrimaryHeld:=False;FModalPrimaryMask:=Default(TRuneAppliedRibbonMask);FModalCaptureSerial:=0 end;
          if GuardedIngress then
          begin
            if WasCaptured or (FDeferredOwnedCaptureSerial=ObservedCaptureSerial) then
              ReleaseExactOwnedCapture(ObservedChild,ObservedSession,ObservedGeneration,ObservedCaptureSerial,ObservedIngress)
          end
          else if HadCapture and (GetCapture=FChild) then
          begin
            FHeaderPair.ExpectRelease(FHeaderOuter);
            if not ReleaseCapture then CutHeaderFilterInput
          end;
          Result := True;
        end;
      WM_MOUSEWHEEL, WM_MOUSEHWHEEL:
        begin
          P := Point(SmallInt(LOWORD(NativeUInt(L))), SmallInt(HIWORD(NativeUInt(L))));
          if not ScreenToClient(FChild, P) then
            Exit;
          DX := 0;
          DY := 0;
          if Msg = WM_MOUSEWHEEL then
            DY := SmallInt(HIWORD(W)) * 48.0 / WHEEL_DELTA
          else
            DX := -SmallInt(HIWORD(W)) * 48.0 / WHEEL_DELTA;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          Result := FSession.NativePointerEvent(Stamp, 6, P.X / S, P.Y / S, DX, DY, Mods, False);
        end;
      WM_KEYDOWN, WM_SYSKEYDOWN, WM_KEYUP, WM_SYSKEYUP:
        begin
          KeyDownNow:=(Msg=WM_KEYDOWN) or (Msg=WM_SYSKEYDOWN);
          B1BoundaryCandidate:=KeyDownNow and ((NativeUInt(L) and $C0000000)=0) and
            (LOWORD(NativeUInt(L))=1) and (((NativeUInt(L) shr 16) and $1FF)<>0) and
            (FB1ImeFence.HasContext or FB1ImeFence.CancelledFor(B1ImeAttachment)) and
            not FB1ImeFence.HasActive and B1ImeOrdinaryKeyBoundary(Word(W)) and B1ImeCurrentScope(B1Scope);
          KeyMods:=Mods(KeyDownNow and ((L and $40000000)<>0));
          K:=NativeMessageKeyName(Word(W),L,KeyDownNow,KeyMods,ScopedKey,PairedKey,KeyScan,KeyFamily);
          if not PairedKey and (K='') then Exit(ScopedKey);
          B1BoundaryCandidate:=B1BoundaryCandidate and (K<>'') and
            (not PairedKey or (KeyFamily<>rnkNoLogical));
          Stamp:=FSession.CaptureNativeInput(ObservedTimeMs);
          if B1BoundaryCandidate then begin
            if PairedKey then
              Result:=FSession.NativePairedKeyEvent(Stamp,KeyDownNow,K,KeyMods,Word(W),KeyScan,KeyFamily,B1Admission)
            else Result:=FSession.NativeKeyEvent(Stamp,KeyDownNow,K,KeyMods,B1Admission);
            if (B1Admission<>niaNone) and B1ImeCurrentScope(B1Actual) then
              FB1ImeFence.ObserveOrdinaryBoundary(True,True,True,B1Scope.Matches(B1Actual))
          end else if PairedKey then Result:=FSession.NativePairedKeyEvent(Stamp,KeyDownNow,K,KeyMods,Word(W),KeyScan,KeyFamily)
          else Result:=FSession.NativeKeyEvent(Stamp,KeyDownNow,K,KeyMods);
        end;
      WM_DEADCHAR, WM_SYSDEADCHAR:
        begin
          if FLocalizePlainTextKeys then FPlainDeadPending:=True
        end;
      WM_CHAR:
        begin
          if SuppressB1ImeChar(Msg,W,ObservedTimeMs) then Exit(True);
          if FPendingCancel or FInputRetired or FB1ImeFence.CancelledCharFor(B1ImeAttachment) or
            FB1ImeFence.HasEndedCharFence then Exit(True);
          if FB1ImeFence.HasActive then begin
            // Unexpected ordinary character in an ACKed composition:
            // cancel this ambiguous old authority, not a second source commit.
            RetireB1Ime;Exit(True)
          end;
          // Only the actual valid native commit (or paired low surrogate)
          // ends dead-char suppression. Mark before the existing callback.
          if FLocalizePlainTextKeys and (W>=32) and (W<=$FFFF) and
             not ((W>=127) and (W<=159)) and
             (not ((W>=$D800) and (W<=$DFFF)) or
              ((W>=$DC00) and (W<=$DFFF) and (Ord(FHigh)>=$D800) and (Ord(FHigh)<=$DBFF))) then
            FPlainDeadPending:=False;
          Result:=TextUnit(WideChar(W),ObservedTimeMs);
        end;
      WM_IME_CHAR:
        begin
          if SuppressB1ImeChar(Msg,W,ObservedTimeMs) then Exit(True);
          if FPendingCancel or FInputRetired or FB1ImeFence.CancelledFor(B1ImeAttachment) or
            FB1ImeFence.HasEndedCharFence then Exit(True);
          if FB1ImeFence.HasActive then begin RetireB1Ime;Exit(True) end;
          // No owned exact B1 result tail: preserve default Win32 conversion.
          Result:=False
        end;
      WM_UNICHAR:
        begin
          if (W>$10FFFF) and (FB1ImeFence.HasContext or FB1ImeFence.CancelledFor(B1ImeAttachment)) then
            Exit(True); // no truncation to a valid scalar at an owned old fence
          Code := Cardinal(W);
          if Code = $FFFF then
          begin
            AResult := 1;
            Exit(True)
          end;
          if FB1ImeFence.HasActive then begin RetireB1Ime;Exit(True) end;
          FHigh := #0;
          if (Code < $20) or (Code = $7F) or (Code > $10FFFF) or ((Code >= $D800) and (Code <= $DFFF)) then
            Exit;
          B1BoundaryCandidate:=FB1ImeFence.HasContext or FB1ImeFence.CancelledFor(B1ImeAttachment);
          if B1BoundaryCandidate and not B1ImeCurrentScope(B1Scope) then begin ObserveB1ImeScope;Exit(True) end;
          if FLocalizePlainTextKeys then FPlainDeadPending:=False;
          if Code <= $FFFF then K:=WideChar(Code)
          else
          begin
            Dec(Code, $10000);
            K:=WideChar($D800 + (Code shr 10)) + WideChar($DC00 + (Code and $3FF))
          end;
          Stamp:=FSession.CaptureNativeInput(ObservedTimeMs);
          if B1BoundaryCandidate then begin
            Result:=FSession.NativeCommitText(Stamp,K,False,B1Admission);
            if (B1Admission<>niaNone) and B1ImeCurrentScope(B1Actual) then
              FB1ImeFence.ObserveOrdinaryBoundary(True,True,True,B1Scope.Matches(B1Actual))
          end else Result:=FSession.NativeCommitText(Stamp,K);
        end;
      WM_IME_STARTCOMPOSITION:
        begin
          if FLocalizePlainTextKeys then FPlainIme:=True;
          if FStrictOwnerCellInput then Result:=StartB1Ime(ObservedTimeMs)
        end;
      WM_IME_COMPOSITION:
        begin
          if FLocalizePlainTextKeys then FPlainIme:=True;
          if FB1ImeFence.HasActive or FB1ImeFence.CancelledFor(B1ImeAttachment) then
            Result:=B1ImeComposition(L,ObservedTimeMs)
          else Result:=ImeComposition(L,ObservedTimeMs)
        end;
      WM_IME_ENDCOMPOSITION:
        begin
          if FLocalizePlainTextKeys then begin FPlainIme:=False;FPlainDeadPending:=False end;
          if FB1ImeFence.HasActive or FB1ImeFence.CancelledFor(B1ImeAttachment) then
            Result:=EndB1Ime(ObservedTimeMs)
          else FSession.NativeFlagEvent(FSession.CaptureNativeInput(ObservedTimeMs), 11, 0);
          FHigh := #0
        end;
    end;
  finally
    LeaveNativeCall
  end;
  // Do not force every pointer move to draw: the Rune Waker and scheduling result own dirty work.
end;

function TRuneEmbeddedWin.ChildMessage(Msg: UINT; W: WPARAM; L: LPARAM; out AResult: LRESULT): Boolean;
var
  Ps: TPaintStruct;
  Cb: TNotifyEvent;
  Eb: TRuneEmbeddedWinError;
begin
  Result := False;
  AResult := 0;
  if Msg = MsgSync then
  begin
    FPosted := False;
    Synchronize;
    Exit(True)
  end;
  if Msg = MsgWake then
  begin
    if FBound and not FFaulted and (FSession.SessionId = UInt64(W)) and (FSession.Generation = Cardinal(L)) then
      RequestFrame;
    Exit(True);
  end;
  if Msg = MsgFrameReady then
  begin
    if FBound and (FSession.SessionId = UInt64(W)) and (FSession.Generation = Cardinal(L)) then
    begin
      FFramePosted := False;
      Cb := FOnFrameReady;
      if FVisible and not FFaulted and not FInRust and Assigned(Cb) then
      begin
        // Native code is no longer on the stack, so a read-only session call
        // is safe. Keep the adapter lifecycle busy across synchronous HWND
        // updates made by the observer.
        FInRust := True;
        FFrameObserver := True;
        try
          Cb(Self);
        finally
          FFrameObserver := False;
          LeaveNativeCall;
        end;
      end;
    end;
    Exit(True);
  end;
  if Msg = MsgFault then
  begin
    Eb := FOnError;
    if FFaulted and Assigned(Eb) then
      Eb(Self, FLastError);
    Exit(True);
  end;
  if Msg = MsgClose then
  begin
    if FBound and (FSession.SessionId = UInt64(W)) and (FSession.Generation = Cardinal(L)) then
    begin
      FPublicClosePosted := False;
      Cb := FOnCloseRequested;
      if Assigned(Cb) then
        Cb(Self);
    end;
    Exit(True);
  end;
  case Msg of
    WM_PAINT:
      begin
        BeginPaint(FChild, Ps);
        EndPaint(FChild, Ps);
        if not FFaulted then
          PaintFrame;
        Exit(True)
      end;
    WM_ERASEBKGND:
      begin
        AResult := 1;
        Exit(True)
      end;
    WM_TIMER:
      if W = UINT_PTR(Self) then
      begin
        StopTimer;
        RequestFrame;
        Exit(True)
      end;
    WM_WINDOWPOSCHANGED:
      begin
        ObserveNativeGeometry;
        FNeedAncestors := True;
        QueueSync
      end;
    WM_SIZE, WM_SHOWWINDOW, WM_ENABLE, WM_DPICHANGED_AFTERPARENT:
      begin
        // Compare actual native observations so benign repeated window
        // messages or the normal wake after an applied mask do not retire it.
        if ((Msg=WM_ENABLE) or (Msg=WM_SHOWWINDOW)) and (W=0) then
        begin RetireLogicalInput;InvalidateNativeInput(True) end;
        ObserveNativeGeometry;
        QueueSync
      end;
    WM_THEMECHANGED, WM_SETTINGCHANGE:
      begin
        if FB1ImeFence.HasActive then RetireB1Ime
        else if FB1ImeFence.HasContext then CutB1Ime;
        FNeedTheme := True;
        QueueSync
      end;
    WM_INPUTLANGCHANGE:
      begin
        if FB1ImeFence.HasActive then RetireB1Ime
        else if FB1ImeFence.HasContext then CutB1Ime;
        InvalidateLogicalRepeat
      end;
    WM_SETFOCUS:
      begin
        if FB1ImeFence.HasActive or FB1ImeStartPending then RetireB1Ime
        else if FB1ImeFence.HasContext then CutB1Ime;
        ClearLogicalKeys;
        if FBound and not FInputRetired then QueueSync;
      end;
    WM_KILLFOCUS, WM_CANCELMODE:
      begin
        ClearLogicalKeys;
        // Ordinary actions cannot survive actual focus-away/back or cancel
        // even if the queued V2 retirement is delayed by a native callback.
        // An observed close may still need its separate durable old mask.
        InvalidateNativeInput(False);
      if FInputRetired then
        FPendingCancel := FBound
      else if FBound and not FFaulted and FInRust then
      begin
        FPendingCancel := True;
        QueueSync
      end
      else if FBound and not FFaulted then
      begin
        FInRust := True;
        try
          if FRibbonMaskTracking then CancelInputAndReleaseOwnedCapture else CancelInput
        finally
          LeaveNativeCall
        end;
        if not FRibbonMaskTracking and (GetCapture=FChild) then ReleaseCapture;
      end;
      end;
    WM_CAPTURECHANGED:
      begin
        if FB1ImeFence.HasActive or FB1ImeStartPending then begin
          if FInRust or FInputRetired or FFaulted or not FBound then RetireB1Ime
          else CutB1Ime // existing actual nonnested capture-loss kind5 below
        end else if FB1ImeFence.HasContext then CutB1Ime;
        // Every actual own native capture transition advances its independent
        // continuous-capture serial, even when a cancel is already in flight.
        // Normal own release changes this serial, not source input authority.
        if FRibbonMaskTracking then
        begin
          FDeferredOwnedCaptureSerial:=0;FCaptureReleaseRetrySerial:=0;
          if FCaptureSerial<>0 then
            if FCaptureSerial=High(UInt64) then FCaptureSerial:=0 else Inc(FCaptureSerial)
        end;
        // A normal release clears FNativePrimaryHeld before ReleaseCapture.
        // A reentrant external loss must be reconciled before another input.
        // Normal ReleaseCapture occurs with FNativePrimaryHeld=False.
        if FNativePrimaryHeld then InvalidateNativeInput(False);
        if FInputRetired then
          FPendingCancel := FBound
        else if FBound and not FFaulted and FInRust and FNativePrimaryHeld then
        begin
          FNativePrimaryHeld := False;
          FPendingCancel := True;
          QueueSync;
        end
        else if FBound and not FInRust and not FFaulted then
        begin
          FNativePrimaryHeld := False;
          FInRust := True;
          try
            FSession.NativePointerEvent(FSession.CaptureNativeInput(GetTickCount64), 5, 0, 0, 0, 0, 0, False)
          finally
            LeaveNativeCall
          end;
        end;
      end;
    WM_DESTROY:
      begin
        Unbind;
        Exit(False)
      end;
  else
    Result := InputMessage(Msg, W, L, AResult)
  end;
end;

class function TRuneEmbeddedWin.ChildProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT;
var
  A: TRuneEmbeddedWin;
  HeaderOuter:UInt64;
begin
  A := TRuneEmbeddedWin(Pointer(Data));
  HeaderOuter:=0;
  try
    try
      HeaderOuter:=A.BeginHeaderFilterMessage(Msg,W,L);
      if A.ChildMessage(Msg, W, L, Result) then Exit
    except
      on E: Exception do
      begin
        A.Fault(E.ClassName + ': ' + E.Message);
        if (Msg = WM_PAINT) or TargetedInputMessage(Msg) then Exit(0)
      end
    end;
    // Unsupported/unhandled primary input is negative before entering any
    // foreign/default chain that may synchronously destroy the adapter.
    // No access to A follows that chain when our ticket has been cut.
    if HeaderOuter<>0 then
    begin A.CutHeaderFilterInput;A.EndHeaderFilterMessage(HeaderOuter,Msg);HeaderOuter:=0 end;
    Result := DefSubclassProc(Wnd, Msg, W, L);
  finally
    if HeaderOuter<>0 then A.EndHeaderFilterMessage(HeaderOuter,Msg)
  end
end;

class function TRuneEmbeddedWin.RootProc(Wnd: HWND; Msg: UINT; W: WPARAM; L: LPARAM; Id: UINT_PTR; Data: DWORD_PTR): LRESULT;
var
  A: TRuneEmbeddedWin;
begin
  A := TRuneEmbeddedWin(Pointer(Data));
  try
    if (Msg=WM_DESTROY)or(Msg=WM_WINDOWPOSCHANGED)or(Msg=WM_SHOWWINDOW)or(Msg=WM_SIZE)or
      (Msg=WM_DPICHANGED)or(Msg=WM_ENABLE)or(Msg=WM_INPUTLANGCHANGE)or
      (Msg=WM_THEMECHANGED)or(Msg=WM_SETTINGCHANGE)or
      ((Msg=WM_ACTIVATE)and(LOWORD(W)=WA_INACTIVE))or((Msg=WM_ACTIVATEAPP)and(W=0))then
      A.CutHeaderFilterInput;
    case Msg of
      WM_DESTROY:
        if (A.FChild <> 0) and IsChild(Wnd, A.FChild) then
          A.Unbind
        else
        begin
          A.FNeedAncestors := True;
          A.QueueSync
        end;
      WM_WINDOWPOSCHANGED:
        begin
          A.ObserveNativeGeometry;
          A.FNeedAncestors := True;
          A.QueueSync
        end;
      WM_SHOWWINDOW, WM_SIZE, WM_DPICHANGED, WM_ENABLE:
        begin
          if ((Msg=WM_ENABLE) or (Msg=WM_SHOWWINDOW)) and (W=0) then
          begin A.RetireLogicalInput;A.InvalidateNativeInput(True) end;
          A.ObserveNativeGeometry;
          A.QueueSync
        end;
      WM_INPUTLANGCHANGE:
        A.InvalidateLogicalRepeat;
      WM_ACTIVATE:
        if LOWORD(W)=WA_INACTIVE then begin A.RetireLogicalInput;A.InvalidateNativeInput(False) end;
      WM_ACTIVATEAPP:
        if W=0 then begin A.RetireLogicalInput;A.InvalidateNativeInput(False) end;
      WM_THEMECHANGED, WM_SETTINGCHANGE:
        begin
          A.FNeedTheme := True;
          A.QueueSync
        end;
    end;
  except
    on E: Exception do
      A.Fault(E.ClassName + ': ' + E.Message)
  end;
  Result := DefSubclassProc(Wnd, Msg, W, L);
end;

initialization

MsgWake := RegisterWindowMessage('delphi-rune.embed.wake.v1');
MsgSync := RegisterWindowMessage('delphi-rune.embed.sync.v1');
MsgFault := RegisterWindowMessage('delphi-rune.embed.fault.v1');
MsgClose := RegisterWindowMessage('delphi-rune.embed.close.v1');
MsgFrameReady := RegisterWindowMessage('delphi-rune.embed.frame-ready.v1');
if (MsgWake = 0) or (MsgSync = 0) or (MsgFault = 0) or (MsgClose = 0) or (MsgFrameReady = 0) then
  RaiseLastOSError;

end.
