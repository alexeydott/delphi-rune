// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControllerVcl;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.SysUtils, System.Types, RuneBridge, RuneHostController,
  RuneControllerBinding, RuneEmbeddedVcl, RuneTableModel, RuneTableCellModel, RuneTableCellController;

type
  /// <summary>Exact passive zero-row finite model with an independently current actual VCL surface draw.</summary>
  /// <remarks>The screen-client viewport is an observation, never a hit or table Presented receipt.
  /// A dedicated body document's layout/visibility policy remains the application's responsibility.
  /// The surface draw is not a per-table compositor marker.</remarks>
  TRuneVclPassiveEmptyReceipt=record
    State:TRuneTableCellState;
    DocumentGeneration,Attachment,SessionId,DrawnFrames:UInt64;
    SessionGeneration,DPI:Cardinal;
    Window,RootWindow:NativeUInt;
    Viewport:TRect;
  end;

  /// <summary>Current actual header-only Drawn proof, not the disarmed
  /// passive blank-surface receipt and not an action/claim.</summary>
  TRuneVclHeaderOnlyReceipt=record
    State:TRuneTableCellState;
    DocumentGeneration,Attachment,SessionId,DrawnFrames,AdmissionEpoch:UInt64;
    SessionGeneration,DPI:Cardinal;
    Window,RootWindow:NativeUInt;
    Viewport:TRect;
  end;

  /// <summary>A VCL error receiver, invoked on the form thread outside controller-managed Rune callbacks.</summary>
  TRuneVclControllerError = TRuneBindingError;

  /// <summary>Slot-owned binding between a VCL child window and one portable controller.</summary>
  /// <remarks>VCL retains its normal application loop and native siblings. Close or free on the VCL main thread.</remarks>
  TRuneVclBinding = class(TRuneControllerBinding)
  private FStrictPolicy,FPreviousStrict:Boolean;
    function TryReadPassiveModelAt(Doc:TRuneHostController;Slot:TRuneVclHost;Cell:TRuneTableCellController;
      const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedAttachment,DrawnAfter:UInt64;
      WithVisibleSchema:Boolean;const ExpectedData:TRuneTableSnapshot;out Proof:TRuneVclPassiveEmptyReceipt):Boolean;
  protected
    /// <summary>Check whether the native child already holds a borrowed host.</summary>
    function SlotAttached(ASlot: TComponent): Boolean; override;
    /// <summary>Read the identity of the most recent successful raw host attachment.</summary>
    function SlotSerial(ASlot: TComponent): UInt64; override;
    /// <summary>Bind the borrowed host to the VCL child without opening a top-level Rune window.</summary>
    procedure AttachSlot(ASlot: TComponent; AHost: PRuneHost); override;
    /// <summary>Release the existing VCL presentation before returning its controller lease.</summary>
    procedure DetachSlot(ASlot: TComponent); override;
    /// <summary>Use the existing VCL Application.HandleException behavior for unhandled event errors.</summary>
    procedure DefaultError(E: Exception); override;
  public
    /// <summary>Attach one loaded controller to a free, parented VCL slot. The slot owns the binding.</summary>
    constructor Create(AController: TRuneHostController; ASlot: TRuneVclHost); reintroduce;
    /// <summary>Read exact empty body model plus fresh passive Drawn on this actual borrowed VCL slot.</summary>
    /// <remarks>Owner must control a dedicated body document, disarm and settle all earlier cell
    /// input, publish the exact empty page, capture DrawnAfter after publication and before the fresh frame,
    /// then await RequestFrame/current Drawn naturally. Never call during a native callback. No focus,
    /// input, native mutation, attachment, frame scheduling or source callback is performed here.
    /// This does not certify a table-specific renderer marker, physical visibility or input authority.
    /// False clears Proof; transport/read errors propagate without authorizing a retry of source work.</remarks>
    function TryReadPassiveEmptyAt(Doc:TRuneHostController;Slot:TRuneVclHost;Cell:TRuneTableCellController;
      const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedAttachment,DrawnAfter:UInt64;
      out Proof:TRuneVclPassiveEmptyReceipt):Boolean;
    /// <summary>Read exact zero-row finite body with real visible columns/sort and fresh passive surface Drawn.</summary>
    /// <remarks>Same dedicated body, current attachment, baseline, no-input and no-Presented/hit contract
    /// as TryReadPassiveEmptyAt. ExpectedData must be the complete current visible body snapshot with no rows.</remarks>
    function TryReadPassiveNoRowsAt(Doc:TRuneHostController;Slot:TRuneVclHost;Cell:TRuneTableCellController;
      const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedAttachment,DrawnAfter:UInt64;
      const ExpectedData:TRuneTableSnapshot;out Proof:TRuneVclPassiveEmptyReceipt):Boolean;
    /// <summary>Read independently current focused header-only surface and
    /// actual fully drawn glyph membership after fresh publication. Requires
    /// owner's global lifecycle permission and header opt-in, all row caps off.
    /// Not a pre-focus authorization, input synthesis or source receipt.</summary>
    function TryReadHeaderOnlyAt(Doc:TRuneHostController;Slot:TRuneVclHost;Cell:TRuneTableCellController;
      const Expected:TRuneTableVersion;ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedAttachment,DrawnAfter:UInt64;
      const ExpectedData:TRuneTableSnapshot;out Proof:TRuneVclHeaderOnlyReceipt):Boolean;
  end;

  /// <summary>Attach a loaded portable controller in a real VCL child window; the slot owns the resulting binding.</summary>
function BindRuneVcl(AController: TRuneHostController; ASlot: TRuneVclHost): TRuneVclBinding;

implementation

uses Vcl.Forms, Winapi.Windows, RuneEmbedded;

constructor TRuneVclBinding.Create(AController: TRuneHostController; ASlot: TRuneVclHost);
begin
  if AController<>nil then FStrictPolicy:=AController.HasOwnerCellMode;
  inherited CreateBinding(AController, ASlot)
end;

function TRuneVclBinding.SlotAttached(ASlot: TComponent): Boolean;
begin
  Result := TRuneVclHost(ASlot).Host <> nil
end;

function TRuneVclBinding.SlotSerial(ASlot: TComponent): UInt64;
begin
  Result := TRuneVclHost(ASlot).AttachmentSerial
end;

procedure TRuneVclBinding.AttachSlot(ASlot: TComponent; AHost: PRuneHost);
begin
  FPreviousStrict:=TRuneVclHost(ASlot).StrictOwnerCellInput;
  TRuneVclHost(ASlot).StrictOwnerCellInput:=FStrictPolicy or FPreviousStrict;
  try TRuneVclHost(ASlot).AttachHost(AHost)
  except TRuneVclHost(ASlot).StrictOwnerCellInput:=FPreviousStrict;raise end
end;

procedure TRuneVclBinding.DetachSlot(ASlot: TComponent);
begin
  TRuneVclHost(ASlot).DetachHost;
  TRuneVclHost(ASlot).StrictOwnerCellInput:=FPreviousStrict
end;

procedure TRuneVclBinding.DefaultError(E: Exception);
begin
  Application.HandleException(Self)
end;

function TRuneVclBinding.TryReadPassiveModelAt(Doc:TRuneHostController;Slot:TRuneVclHost;
  Cell:TRuneTableCellController;const Expected:TRuneTableVersion;
  ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedAttachment,DrawnAfter:UInt64;
  WithVisibleSchema:Boolean;const ExpectedData:TRuneTableSnapshot;out Proof:TRuneVclPassiveEmptyReceipt):Boolean;
var A,B,C:TRuneVclPassiveEmptyReceipt;S1,S2:TRuneTableCellState;
  function ModelNow(out State:TRuneTableCellState):Boolean;
  begin
    if WithVisibleSchema then Result:=Cell.TryReadPassiveNoRowsAt(Doc,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedData,State)
    else Result:=Cell.TryReadPassiveEmptyAt(Doc,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,State)
  end;
  function NativeNow(out V:TRuneVclPassiveEmptyReceipt):Boolean;
  var H,R:HWND;P,RP:DWORD;Bounds:TRect;TL,BR:TPoint;Session:TRuneEmbeddedSession;
  begin
    V:=Default(TRuneVclPassiveEmptyReceipt);Result:=False;
    if not OwnsCurrentAttachment(Doc,Slot,ExpectedAttachment) then Exit;
    if Cell=nil then Exit;
    if (csDestroying in Cell.ComponentState) or Doc.CallbackActive or Slot.CallbackActive
      or Cell.InputAllowed or Cell.Active or not Slot.HandleAllocated
      or not Slot.HasDrawnCurrentSurface then Exit;
    H:=Slot.Handle;R:=GetAncestor(H,GA_ROOT);
    P:=0;RP:=0;
    if (H=0) or (R=0) or (R=H) or not IsWindow(H) or not IsWindow(R)
      or (GetWindowThreadProcessId(H,@P)<>GetCurrentThreadId)
      or (GetWindowThreadProcessId(R,@RP)<>GetCurrentThreadId)
      or (P<>GetCurrentProcessId) or (RP<>P)
      or not IsWindowVisible(H) or not IsWindowVisible(R) or IsIconic(R) then Exit;
    if not GetClientRect(H,Bounds) then Exit;
    if (Bounds.Right<=Bounds.Left) or (Bounds.Bottom<=Bounds.Top) then Exit;
    TL:=System.Types.Point(Bounds.Left,Bounds.Top);BR:=System.Types.Point(Bounds.Right,Bounds.Bottom);
    if not ClientToScreen(H,TL) or not ClientToScreen(H,BR) then Exit;
    V.Viewport:=System.Types.Rect(TL.X,TL.Y,BR.X,BR.Y);
    if (V.Viewport.Right-V.Viewport.Left<>Bounds.Right-Bounds.Left)
      or (V.Viewport.Bottom-V.Viewport.Top<>Bounds.Bottom-Bounds.Top) then Exit;
    V.DPI:=GetDpiForWindow(H);Session:=Slot.Session;
    if (V.DPI=0) or (Session=nil) then Exit;
    V.DocumentGeneration:=Doc.Generation;V.Attachment:=Slot.AttachmentSerial;
    V.SessionId:=Session.SessionId;V.SessionGeneration:=Session.Generation;
    V.Window:=NativeUInt(H);V.RootWindow:=NativeUInt(R);V.DrawnFrames:=Slot.DrawnFrames;
    Result:=(V.DocumentGeneration<>0) and (V.Attachment=ExpectedAttachment)
      and (V.SessionId<>0) and (V.SessionGeneration<>0) and (V.DrawnFrames>DrawnAfter)
  end;
  function SameNative(const X,Y:TRuneVclPassiveEmptyReceipt):Boolean;
  begin
    Result:=(X.DocumentGeneration=Y.DocumentGeneration) and (X.Attachment=Y.Attachment)
      and (X.SessionId=Y.SessionId) and (X.SessionGeneration=Y.SessionGeneration)
      and (X.Window=Y.Window) and (X.RootWindow=Y.RootWindow) and (X.DPI=Y.DPI)
      and (X.DrawnFrames=Y.DrawnFrames)
      and (X.Viewport.Left=Y.Viewport.Left) and (X.Viewport.Top=Y.Viewport.Top)
      and (X.Viewport.Right=Y.Viewport.Right) and (X.Viewport.Bottom=Y.Viewport.Bottom)
  end;
begin
  Proof:=Default(TRuneVclPassiveEmptyReceipt);Result:=False;
  // The protected binding check is also the creator-thread guard, before any borrowed endpoint use.
  if not NativeNow(A) then Exit;
  if not ModelNow(S1) then Exit;
  if not NativeNow(B) or not SameNative(A,B) then Exit;
  if not ModelNow(S2)
    or not S1.Stamp.Matches(S2.Stamp) then Exit;
  if not NativeNow(C) or not SameNative(B,C) then Exit;
  C.State:=S2;Proof:=C;Result:=True
end;

function TRuneVclBinding.TryReadPassiveEmptyAt(Doc:TRuneHostController;Slot:TRuneVclHost;
  Cell:TRuneTableCellController;const Expected:TRuneTableVersion;
  ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedAttachment,DrawnAfter:UInt64;
  out Proof:TRuneVclPassiveEmptyReceipt):Boolean;
begin
  Result:=TryReadPassiveModelAt(Doc,Slot,Cell,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,
    ExpectedAttachment,DrawnAfter,False,Default(TRuneTableSnapshot),Proof)
end;

function TRuneVclBinding.TryReadPassiveNoRowsAt(Doc:TRuneHostController;Slot:TRuneVclHost;
  Cell:TRuneTableCellController;const Expected:TRuneTableVersion;
  ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedAttachment,DrawnAfter:UInt64;
  const ExpectedData:TRuneTableSnapshot;out Proof:TRuneVclPassiveEmptyReceipt):Boolean;
begin
  Result:=TryReadPassiveModelAt(Doc,Slot,Cell,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,
    ExpectedAttachment,DrawnAfter,True,ExpectedData,Proof)
end;

function TRuneVclBinding.TryReadHeaderOnlyAt(Doc:TRuneHostController;Slot:TRuneVclHost;
  Cell:TRuneTableCellController;const Expected:TRuneTableVersion;
  ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedAttachment,DrawnAfter:UInt64;
  const ExpectedData:TRuneTableSnapshot;out Proof:TRuneVclHeaderOnlyReceipt):Boolean;
var A,B,C:TRuneVclHeaderOnlyReceipt;S1,S2:TRuneTableCellState;
  function ModelNow(out State:TRuneTableCellState):Boolean;
  begin
    Result:=Cell.TryReadHeaderOnlyAt(Doc,Expected,ExpectedDataEpoch,ExpectedSourceEpoch,ExpectedData,State)
  end;
  // Read the actual native owner-thread lifecycle only. A cached focus HWND
  // alone is not sufficient when an ancestor is disabled or the root is inactive.
  function NativeHeaderReady(H,R:HWND):Boolean;
  var Wnd:HWND;Info:TGUIThreadInfo;
  begin
    Result:=False;
    if (Application.ModalLevel<>0)or(GetFocus<>H)or(GetForegroundWindow<>R)or(GetActiveWindow<>R)or(GetCapture<>0)then Exit;
    Wnd:=H;
    while Wnd<>0 do
    begin
      if not IsWindow(Wnd)or not IsWindowEnabled(Wnd)or not IsWindowVisible(Wnd)then Exit;
      if Wnd=R then Break;
      Wnd:=GetParent(Wnd)
    end;
    if Wnd<>R then Exit;
    Info:=Default(TGUIThreadInfo);Info.cbSize:=SizeOf(Info);
    if not GetGUIThreadInfo(GetCurrentThreadId,Info)then Exit;
    Result:=((Info.flags and (GUI_INMOVESIZE or GUI_INMENUMODE or GUI_SYSTEMMENUMODE or GUI_POPUPMENUMODE))=0)and
      (Info.hwndActive=R)and(Info.hwndFocus=H)and(Info.hwndCapture=0)and(Info.hwndMenuOwner=0)and(Info.hwndMoveSize=0)
  end;
  function NativeNow(out V:TRuneVclHeaderOnlyReceipt):Boolean;
  var H,R:HWND;P,RP:DWORD;Bounds:TRect;TL,BR:TPoint;Session:TRuneEmbeddedSession;
  begin
    V:=Default(TRuneVclHeaderOnlyReceipt);Result:=False;
    if not OwnsCurrentAttachment(Doc,Slot,ExpectedAttachment) then Exit;
    if Cell=nil then Exit;
    if (csDestroying in Cell.ComponentState) or Doc.CallbackActive or Slot.CallbackActive
      or not Slot.StrictOwnerCellInput
      or not Cell.HeaderFilterGuardMatches(Slot,Slot.CaptureNativeHeaderFilter,Slot.NativeHeaderFilterCurrent)
      or Cell.Active or not Slot.HandleAllocated
      or not Slot.HasDrawnCurrentSurface then Exit;
    H:=Slot.Handle;R:=GetAncestor(H,GA_ROOT);if GetFocus<>H then Exit;
    P:=0;RP:=0;
    if (H=0) or (R=0) or (R=H) or not IsWindow(H) or not IsWindow(R)
      or (GetWindowThreadProcessId(H,@P)<>GetCurrentThreadId)
      or (GetWindowThreadProcessId(R,@RP)<>GetCurrentThreadId)
      or (P<>GetCurrentProcessId) or (RP<>P)
      or not IsWindowVisible(H) or not IsWindowVisible(R) or IsIconic(R)
      or not NativeHeaderReady(H,R) then Exit;
    if not GetClientRect(H,Bounds) then Exit;
    if (Bounds.Right<=Bounds.Left) or (Bounds.Bottom<=Bounds.Top) then Exit;
    TL:=System.Types.Point(Bounds.Left,Bounds.Top);BR:=System.Types.Point(Bounds.Right,Bounds.Bottom);
    if not ClientToScreen(H,TL) or not ClientToScreen(H,BR) then Exit;
    V.Viewport:=System.Types.Rect(TL.X,TL.Y,BR.X,BR.Y);
    if (V.Viewport.Right-V.Viewport.Left<>Bounds.Right-Bounds.Left)
      or (V.Viewport.Bottom-V.Viewport.Top<>Bounds.Bottom-Bounds.Top) then Exit;
    V.DPI:=GetDpiForWindow(H);Session:=Slot.Session;
    if (V.DPI=0) or (Session=nil) then Exit;
    V.DocumentGeneration:=Doc.Generation;V.Attachment:=Slot.AttachmentSerial;
    V.SessionId:=Session.SessionId;V.SessionGeneration:=Session.Generation;
    V.Window:=NativeUInt(H);V.RootWindow:=NativeUInt(R);V.DrawnFrames:=Slot.DrawnFrames;V.AdmissionEpoch:=Cell.HeaderFilterAdmissionEpoch;
    Result:=(V.DocumentGeneration<>0) and (V.Attachment=ExpectedAttachment)
      and (V.SessionId<>0) and (V.SessionGeneration<>0) and(V.AdmissionEpoch<>0)and (V.DrawnFrames>DrawnAfter)
  end;
  function SameNative(const X,Y:TRuneVclHeaderOnlyReceipt):Boolean;
  begin
    Result:=(X.DocumentGeneration=Y.DocumentGeneration) and (X.Attachment=Y.Attachment)
      and (X.SessionId=Y.SessionId) and (X.SessionGeneration=Y.SessionGeneration)
      and (X.Window=Y.Window) and (X.RootWindow=Y.RootWindow) and (X.DPI=Y.DPI)
      and (X.DrawnFrames=Y.DrawnFrames)and(X.AdmissionEpoch=Y.AdmissionEpoch)
      and (X.Viewport.Left=Y.Viewport.Left) and (X.Viewport.Top=Y.Viewport.Top)
      and (X.Viewport.Right=Y.Viewport.Right) and (X.Viewport.Bottom=Y.Viewport.Bottom)
  end;
  function SameKeys(const X,Y:TRuneTableCellHeaderColumns):Boolean;
  var I:Integer;
  begin
    Result:=False;if Length(X)<>Length(Y)then Exit;
    for I:=0 to High(X)do if not X[I].Matches(Y[I])then Exit;
    Result:=True
  end;
begin
  Proof:=Default(TRuneVclHeaderOnlyReceipt);Result:=False;
  // The protected binding check is also the creator-thread guard, before any borrowed endpoint use.
  if not NativeNow(A) then Exit;
  if not ModelNow(S1) then Exit;
  if not NativeNow(B) or not SameNative(A,B) then Exit;
  if not ModelNow(S2)
    or not S1.Stamp.Matches(S2.Stamp)or not SameKeys(S1.HeaderFilterPresented,S2.HeaderFilterPresented)then Exit;
  if not NativeNow(C) or not SameNative(B,C) or(S2.Stamp.Attachment<>UInt64(C.SessionGeneration))then Exit;
  C.State:=S2;Proof:=C;Result:=True
end;

function BindRuneVcl(AController: TRuneHostController; ASlot: TRuneVclHost): TRuneVclBinding;
begin
  Result := TRuneVclBinding.Create(AController, ASlot)
end;

end.
