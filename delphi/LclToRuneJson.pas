// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit LclToRuneJson;

{$mode objfpc}{$H+}{$codepage utf8}{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses Classes, Controls, Forms, Contnrs, RuneProjection, RuneProjectionFamilies, RuneHostController, RuneProjectionAdapters, RuneProjectionSync;

type
  /// <summary>Project an already instantiated, trusted LCL form as a Rune reference-layout snapshot.</summary>
  /// <remarks>Use only on the owner GUI thread. The caller owns the normally compiled form.
  /// Fixed snapshots read current positions. Responsive snapshots use the authored parent-anchor baseline and validated docks; they do not realize, show or rearrange a hidden form.
  /// No LFM streams, class factories, arbitrary RTTI method invocation, arbitrary components or pixel capture.</remarks>
  TLclRuneProjection = class(TComponent)
  private type
    TSourceNode = record
      Instance: TControl; // weak; cleared by TComponent.Notification, never re-bound
      ParentNode, ChildOrdinal: Integer;
      Kind: TRuneProjectionKind;
      TabBranch, HoverEnter, HoverLeave: Boolean;
      Custom: Boolean;
      CustomState: TRuneProjectionLeafState;
      InternalChildren: TRuneProjectionLeafChildren;
    end;
  private
    FForm: TForm;
    FAdapters: TRuneProjectionAdapters;
    FInternalCount: Integer;
    FInternalLedgers: Contnrs.TObjectList;
    FDoc: TRuneProjectionDocument;
    FWeakNodes: TFPHashList;
    FNodes: array of TSourceNode;
    FFirstFocus: TWinControl;
    FCachedDiagnosticText: UnicodeString;
    FScope: UnicodeString;
    FThread: TThreadID;
    FMode: TRuneProjectionMode;
    FController: TRuneHostController; // owned by this controller after successful LoadProjectedTree
    FGeneration: UInt64;
    FSyncMode: TRuneProjectionSyncMode;
    FLastValues: TRuneProjectionValues;
    FLastFamilies: TRuneProjectionFamilyValues;
    FWitnesses: TRuneProjectionFamilyWitnesses;
    FLastGeometry: TRuneProjectionGeometry;
    FDirty: TRuneProjectionDirty;
    FDispatchDepth: Integer;
    FRefreshing, FRefreshPending, FExplicitPending, FSyncInvalid: Boolean;
    FVetoRefreshPending, FAcceptedRefreshPending: Boolean;
    FSourceCount: Integer;
    FScanLimit: Boolean;
    procedure CheckLiveTopology;
    procedure RefreshValues(ExplicitRefresh: Boolean);
    procedure RefreshSource(Sender: TObject);
    function DispatchEventInternal(const Event: TRuneHostEvent; out FamilyAttempted: Boolean): TRuneProjectionDecision;
    function DispatchRuneEventCore(const AId, AKind, APayload: UnicodeString; out FamilyAttempted: Boolean): Boolean;
    procedure TrackNode(Control: TControl; Node, ParentNode, Ordinal: Integer; Kind: TRuneProjectionKind);
    function LiveNode(Control: TControl): Integer;
    function UnsupportedInteraction(Control: TControl; CustomKind: TRuneProjectionKind = rpkForm): UnicodeString;
    function CaptureCustom(C: TControl; const Adapter: IRuneProjectionLeafAdapter; Children: TRuneProjectionLeafChildren; out State: TRuneProjectionLeafState; out Family: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;
    function UnsupportedLinkedActionUpdate(Control: TControl; out Reason: UnicodeString): UnicodeString;
    function HasLiveLinkedActionUpdate: Boolean;
    function FindActionShortcut(out Path, SourceClass, Prop, Reason: UnicodeString): Boolean;
    procedure CheckTabSequence(Parent: TWinControl; ParentNode: Integer; const Path: UnicodeString);
    procedure QueryBlueprintClose(Sender: TObject; var AllowClose: Boolean);
    procedure CheckLayout(C: TControl; const Path: UnicodeString);
    procedure ApplyLayout(C: TControl; Node: Integer; const Path: UnicodeString);
    function FormatDiagnostics: UnicodeString;
    function GetDiagnosticCount: Integer;
    function GetDiagnostic(Index: Integer): TRuneProjectionDiagnostic;
    procedure CheckThread;
    procedure Scan(AParent: TWinControl; AParentNode: Integer; const APath: UnicodeString; ADepth: Integer; ParentW, ParentH: Int64);
    function CanDispatch(Node: Integer): Boolean;
  protected
    /// <summary>Retire removed source controls and their focus references; replacement components never inherit old event targets.</summary>
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Take a fixed or opt-in responsive snapshot of a trusted, fully loaded source form, including unshown children.</summary>
    /// <remarks>Optional exact-class leaf adapters are copied into an independently retained recipe. Built-in controls remain authoritative.</remarks>
    constructor CreateProjection(AForm: TForm; const AScope: UnicodeString = ''; AMode: TRuneProjectionMode = rpmFixed; Adapters: TRuneProjectionAdapters = nil);
    /// <summary>Drop the component map; ownership of the source form never transfers.</summary>
    destructor Destroy; override;
    /// <summary>Publish a complete validated JSON snapshot, or raise with structured diagnostics.</summary>
    function ToJson: UnicodeString;
    /// <summary>Forward recognized press, change and opted-in leaf hover events to the still-live original control.</summary>
    /// <remarks>Assigning an identical value is idempotent. Handlers own their native business logic;
    /// queue disposal until they return. Rebuild after any change to structure or projected properties.</remarks>
    function DispatchRuneEvent(const AId, AKind, APayload: UnicodeString): Boolean;
    /// <summary>Offer a copied host event to this projection. Unsupported event kinds remain available to the application.</summary>
    /// <remarks>A matching authored interaction that is stale, malformed, or disabled is consumed as rejected; it never falls through.</remarks>
    function DispatchHostEvent(const Event: TRuneHostEvent): TRuneProjectionDecision;
    /// <summary>Resolve a case-sensitive wire ID to the index in this snapshot, or -1.</summary>
    function FindWireId(const AId: UnicodeString): Integer;
    /// <summary>Read a source-control identity and structural path by snapshot index.</summary>
    function SourceInfo(ANode: Integer): TRuneProjectionSource;
    /// <summary>Number of blocking compatibility or validation diagnostics for this snapshot.</summary>
    property DiagnosticCount: Integer read GetDiagnosticCount;
    /// <summary>Read a checked diagnostic; component text is never included in error details.</summary>
    property Diagnostics[Index: Integer]: TRuneProjectionDiagnostic read GetDiagnostic;
  end;

  /// <summary>Serialize a trusted, already loaded LCL form as a one-shot snapshot with an optional encoded scope.</summary>
  /// <remarks>Use TLclRuneProjection for structured diagnostics or LoadLclForm to bind authored native events to a controller.</remarks>
function SerializeLclFormToRuneJson(AForm: TForm; const AScope: UnicodeString = ''; AMode: TRuneProjectionMode = rpmFixed; Adapters: TRuneProjectionAdapters = nil): UnicodeString;

/// <summary>Load a trusted, compiled LCL form and its events into a Rune controller in one validated operation.</summary>
/// <remarks>The controller owns the projection after success, never the caller's form. Keep the form alive for its authored events.
/// Call Controller.RefreshProjection to mirror supported validated source values, or opt into psAfterSourceEvent.
/// A refresh covers caption, ordinary edit text, checkbox value, enabled and visible flags. Automatic refresh
/// reconciles captured changes and source deltas; unrelated direct Rune patches require an explicit refresh.
/// Root visibility is not synced.
/// Canonical visibility-driven docking and anchor reflow may refresh the existing responsive tree in one generation.
/// Other topology, static input, authored dimension or custom geometry changes reject before patching; restore
/// the supported reference layout or reload a compatible blueprint. Native and visible assignments remain
/// sequential, never replay a source event or promise rollback. A rejected replacement preserves the previous document.
/// A user close request asks the live source form's CloseQuery on its GUI thread. It never closes, shows or destroys that form.
/// Button and two-state checkbox clicks are represented. A stock label, button, edit or checkbox with an assigned OnMouseEnter or OnMouseLeave receives that boundary notification with the original control as Sender. Reload to add a new direction. Form and panel hover cannot match native child crossings. Other assigned clicks, any double-click,
/// the unsupported mouse/wheel/drag/dock/file-drop callbacks, input filters, menus or focus semantics produce blocking diagnostics instead of an approximation.
/// For actual linked actions, assigned OnUpdate on the action or its action list, or Application.OnActionUpdate for a linked contained action, is unsupported. Unlinked actions without active native shortcuts do not block projection.
/// GTK2/Lazarus action lists registered with the form cannot have authored primary or secondary shortcuts: projection never replays their native keyboard route. Ordinary actions without nonzero shortcuts remain valid; custom secondary-shortcut properties that cannot be inspected safely are refused.
/// Optional adapter registrations are copied into the document generation; the original recipe can be freed.
/// Custom leaf behavior and static input constraints must remain portable.</remarks>
procedure LoadLclForm(Controller: TRuneHostController; Blueprint: TForm; const Scope: UnicodeString = ''; Mode: TRuneProjectionMode = rpmFixed; SyncMode: TRuneProjectionSyncMode = psExplicit;
  Adapters: TRuneProjectionAdapters = nil);

implementation

uses SysUtils, Types, ExtCtrls, StdCtrls, FPJSON, JSONParser, JSONScanner, RuneErrors, RuneWireUtf8, Gtk2, ActnList, TypInfo;

type
  ELclProjectionEncoding = class(ERuneSerializationError);
  TButtonAccess = class(TButton);
  TLclProjectionControlAccess = class(TControl);
  TLclProjectionWinAccess = class(TWinControl);
  TLclProjectionFormAccess = class(TForm);
  TLclProjectionActionListAccess = class(TCustomActionList);

  TReferenceBox = record
    X, Y, W, H: Int64 end;
    TDockReserve = record L, T, R, B: Int64
  end;

function Nonnegative(V: Int64): Int64; inline;
begin
  if V < 0 then
    Result := 0
  else
    Result := V
end;

function ReferenceBox(C: TControl; ParentW, ParentH: Int64; const Z: TDockReserve): TReferenceBox;
var
  B: TRect;
  PS: TSize;
  NearX, FarX, NearY, FarY: Boolean;
begin
  // Gtk2 deliberately postpones normal layout until a form is shown.
  // BaseBounds and BaseParentClientSize are Lazarus' authored anchor baseline, already PPI-adjusted.
  // Resolve only our audited subset without creating a widget, running a callback or changing source geometry.
  Result.X := C.Left;
  Result.Y := C.Top;
  Result.W := C.Width;
  Result.H := C.Height;
  case C.Align of
    alTop:
      begin
        Result.X := 0;
        Result.Y := 0;
        Result.W := ParentW
      end;
    alBottom:
      begin
        Result.X := 0;
        Result.Y := ParentH - Result.H;
        Result.W := ParentW
      end;
    alLeft:
      begin
        Result.X := 0;
        Result.Y := Z.T;
        Result.H := Nonnegative(ParentH - Z.T - Z.B)
      end;
    alRight:
      begin
        Result.X := ParentW - Result.W;
        Result.Y := Z.T;
        Result.H := Nonnegative(ParentH - Z.T - Z.B)
      end;
    alClient:
      begin
        Result.X := Z.L;
        Result.Y := Z.T;
        Result.W := Nonnegative(ParentW - Z.L - Z.R);
        Result.H := Nonnegative(ParentH - Z.T - Z.B)
      end;
    alNone:
      begin
        B := TLclProjectionControlAccess(C).BaseBounds;
        PS := TLclProjectionControlAccess(C).BaseParentClientSize;
        // A zero baseline on a dynamically created undocked control is not an authored reference.
        // CheckLayout rejects it instead of guessing the hidden-versus-realized widget size.
        if (PS.cx <= 0) or (PS.cy <= 0) then
          Exit;
        NearX := akLeft in C.Anchors;
        FarX := akRight in C.Anchors;
        NearY := akTop in C.Anchors;
        FarY := akBottom in C.Anchors;
        if NearX then
        begin
          Result.X := B.Left;
          if FarX then
            Result.W := Nonnegative(ParentW - PS.cx + B.Right - Result.X)
        end
        else if FarX then
          Result.X := ParentW - PS.cx + B.Right - Result.W;
        if NearY then
        begin
          Result.Y := B.Top;
          if FarY then
            Result.H := Nonnegative(ParentH - PS.cy + B.Bottom - Result.Y)
        end
        else if FarY then
          Result.Y := ParentH - PS.cy + B.Bottom - Result.H;
      end;
  end;
end;

// FPC can evaluate integer*96.0/Dpi using a binary32 intermediate. At a
// fractional DPI this destroys exact pixel-delta algebra for responsive reflow.
// Preserve legacy fixed serialization while using Double for responsive geometry.
function ProjectionDip(Value: Integer; Dpi: Integer; Mode: TRuneProjectionMode): Double; overload; inline;
const
  Base: Double = 96.0;
begin
  if Mode = rpmResponsive then
    Result := Value * Base / Dpi
  else
    Result := Value * 96.0 / Dpi
end;

function ProjectionDip(Value: Int64; Dpi: Integer; Mode: TRuneProjectionMode): Double; overload; inline;
const
  Base: Double = 96.0;
begin
  if Mode = rpmResponsive then
    Result := Value * Base / Dpi
  else
    Result := Value * 96.0 / Dpi
end;

function U(const S: string): UnicodeString;
var
  R: UTF8String;
begin
  Result := UTF8Decode(UTF8String(S));
  R := UTF8Encode(Result);
  if (Length(R) <> Length(S)) or ((S <> '') and (CompareByte(R[1], S[1], Length(S)) <> 0)) then
    raise ELclProjectionEncoding.Create('LCL source text is not valid UTF-8');
end;

function RuneCaption(const Caption: string; ParseAccel: Boolean; out Text: UnicodeString): Boolean;
var
  I, J: Integer;
  Decoded: UnicodeString;
begin
  Decoded := U(Caption);
  if not ParseAccel then
  begin
    Text := Decoded;
    Exit(True)
  end;
  SetLength(Text, Length(Decoded));
  I := 1;
  J := 0;
  while I <= Length(Decoded) do
  begin
    if Decoded[I] = '&' then
    begin
      if (I = Length(Decoded)) or (Decoded[I + 1] <> '&') then
      begin
        Text := '';
        Exit(False)
      end;
      Inc(I);
    end;
    Inc(J);
    Text[J] := Decoded[I];
    Inc(I);
  end;
  SetLength(Text, J);
  Result := True;
end;

function ProtectedEdit(E: TEdit): Boolean;
var
  W: PGtkWidget;
begin
  Result := (E.PasswordChar <> #0) or (E.EchoMode <> emNormal);
  if Result or not E.HandleAllocated then
    Exit;
  W := PGtkWidget(E.Handle);
  // GTK private entry masking can be applied directly without changing the LCL properties.
  // Never inspect native contents, nor create any widget to discover its mode.
  Result := (W = nil) or not GTK_IS_ENTRY(W) or not gtk_entry_get_visibility(PGtkEntry(W));
end;

constructor TLclRuneProjection.CreateProjection(AForm: TForm; const AScope: UnicodeString; AMode: TRuneProjectionMode; Adapters: TRuneProjectionAdapters);
var
  Root, Dpi: Integer;
  ShortcutPath, ShortcutClass, ShortcutProp, ShortcutReason, ActionIssue: UnicodeString;
begin
  inherited Create(nil);
  FThread := GetCurrentThreadId;
  CheckThread;
  if AForm = nil then
    raise ERuneSerializationError.Create('Missing trusted LCL source form');
  FForm := AForm;
  FSourceCount := 1;
  FScope := AScope;
  FMode := AMode;
  FDoc := TRuneProjectionDocument.Create;
  FInternalLedgers := Contnrs.TObjectList.Create(True);
  if Adapters <> nil then
    FAdapters := Adapters.Clone;
  if FMode = rpmResponsive then
    FDoc.EnableResponsiveLayout;
  FWeakNodes := TFPHashList.Create;
  FForm.FreeNotification(Self);
  if (FAdapters <> nil) and (FAdapters.Find(FForm.ClassType) <> nil) then
  begin
    FDoc.Reject('adapter-conflict', 'root', U(FForm.ClassName), 'ClassType', 'Form projection cannot be overridden');
    FCachedDiagnosticText := FormatDiagnostics;
    Exit
  end;
  Dpi := FForm.PixelsPerInch;
  if Dpi <= 0 then
  begin
    FDoc.Reject('invalid-dpi', 'root', U(FForm.ClassName), 'PixelsPerInch', 'The LCL form has no usable reference DPI');
    FCachedDiagnosticText := FormatDiagnostics;
    Exit
  end;
  try
    Root := FDoc.AddNode(-1, rpkForm, RuneProjectionId(FScope, U(FForm.Name), 'root'), 0, 0, ProjectionDip(FForm.ClientWidth, Dpi, FMode), ProjectionDip(FForm.ClientHeight, Dpi, FMode), True,
      FForm.Enabled);
    TrackNode(FForm, Root, -1, -1, rpkForm);
    FDoc.SetSource(Root, U(FForm.Name), 'root');
    if UnsupportedInteraction(FForm) <> '' then
      FDoc.Reject('unsupported-interaction', 'root', U(FForm.ClassName), UnsupportedInteraction(FForm), 'Native input, focus or menu behavior is not available in a standalone projection');
    ActionIssue := UnsupportedLinkedActionUpdate(FForm, ShortcutReason);
    if ActionIssue <> '' then
      FDoc.Reject('unsupported-interaction', 'root', U(FForm.ClassName), ActionIssue, ShortcutReason);
    if FindActionShortcut(ShortcutPath, ShortcutClass, ShortcutProp, ShortcutReason) then
      FDoc.Reject('unsupported-interaction', ShortcutPath, ShortcutClass, ShortcutProp, ShortcutReason);
    if FMode = rpmResponsive then
      CheckLayout(FForm, 'root');
    Scan(FForm, Root, 'root', 0, FForm.ClientWidth, FForm.ClientHeight);
    if (FDoc.DiagnosticCount = 0) and (FInternalLedgers.Count <> 0) then
      CheckLiveTopology;
    // A visible source commonly has its natural first control focused by GTK. Do not
    // mistake that toolkit default for an authored alternate initial target.
    if (FForm.ActiveControl <> nil) and ((not FForm.Showing) or (FForm.ActiveControl <> FFirstFocus)) then
      FDoc.Reject('unsupported-interaction', 'root', U(FForm.ClassName), 'ActiveControl', 'Authored initial keyboard focus is not projected');
  except
    on ELclProjectionEncoding do
      FDoc.Reject('invalid-utf8', 'root', U(FForm.ClassName), 'Name', 'LCL source name is not valid UTF-8');
    on ERuneSerializationError do
    begin
      if FDoc.DiagnosticCount = 0 then
        FDoc.Reject('invalid-form', 'root', U(FForm.ClassName), 'Name', 'Invalid source identity or tree');
    end
  end;
  FCachedDiagnosticText := FormatDiagnostics;
end;

procedure TLclRuneProjection.CheckThread;
begin
  if (GetCurrentThreadId <> FThread) or (FThread <> MainThreadID) then
    raise ERuneSerializationError.Create('LCL projection requires the owning GUI thread');
end;

procedure TLclRuneProjection.TrackNode(Control: TControl; Node, ParentNode, Ordinal: Integer; Kind: TRuneProjectionKind);
var
  C: TControl;
begin
  if Node >= Length(FNodes) then
    SetLength(FNodes, 2 * (Node + 1));
  FNodes[Node].Instance := Control;
  FNodes[Node].ParentNode := ParentNode;
  FNodes[Node].ChildOrdinal := Ordinal;
  FNodes[Node].Kind := Kind;
  if Kind in [rpkLabel, rpkButton, rpkEdit, rpkCheckBox] then
  begin
    FNodes[Node].HoverEnter := Assigned(TLclProjectionControlAccess(Control).OnMouseEnter);
    FNodes[Node].HoverLeave := Assigned(TLclProjectionControlAccess(Control).OnMouseLeave);
    if FNodes[Node].HoverEnter or FNodes[Node].HoverLeave then
      FDoc.SetTrackPointer(Node, True);
  end;
  FNodes[Node].TabBranch := Kind in [rpkButton, rpkEdit, rpkCheckBox];
  FWeakNodes.Add(ShortString(IntToHex(PtrUInt(Control), SizeOf(Pointer) * 2)), Pointer(PtrUInt(Node + 1)));
  if Control <> FForm then
    Control.FreeNotification(Self);
  if (FFirstFocus = nil) and FNodes[Node].TabBranch then
  begin
    C := Control;
    while (C <> nil) and (C <> FForm) and C.Enabled and C.Visible do
      C := C.Parent;
    if C = FForm then
      FFirstFocus := TWinControl(Control);
  end;
end;

function HoverLeaf(C: TControl): Boolean; inline;
begin
  Result := (C.ClassType = TLabel) or (C.ClassType = TEdit) or (C.ClassType = TButton) or (C.ClassType = TCheckBox);
end;

function TLclRuneProjection.LiveNode(Control: TControl): Integer;
var
  Item: Pointer;
begin
  Result := -1;
  if (Control = nil) or (FWeakNodes = nil) then
    Exit;
  Item := FWeakNodes.Find(ShortString(IntToHex(PtrUInt(Control), SizeOf(Pointer) * 2)));
  if Item <> nil then
  begin
    Result := Integer(PtrUInt(Item) - 1);
    if FNodes[Result].Instance <> Control then
      Result := -1;
  end;
end;

function TLclRuneProjection.FindActionShortcut(out Path, SourceClass, Prop, Reason: UnicodeString): Boolean;
var
  Lists: TList;
  L: TCustomActionList;
  A: TCustomAction;
  Item: TContainedAction;
  I, J, K: Integer;
  Info, StockInfo: PPropInfo;
  UnknownSecondary, HasSecondary: Boolean;
  Secondary: TShortCutList;
begin
  Result := False;
  if FForm = nil then
    Exit;
  // Lazarus 4.4 TCustomForm.IsShortCut iterates this protected registration list.
  // Ownership alone neither creates nor excludes a route (DoAddActionList can
  // register a non-owned list). Do not recurse into unrelated nonvisual components.
  Lists := TLclProjectionFormAccess(FForm).FActionLists;
  if Lists = nil then
    Exit;
  StockInfo := GetPropInfo(TAction.ClassInfo, 'SecondaryShortCuts');
  for I := 0 to Lists.Count - 1 do
  begin
    L := TCustomActionList(Lists[I]);
    if L = nil then
      Continue;
    for J := 0 to L.ActionCount - 1 do
    begin
      Item := L.Actions[J];
      if not(Item is TCustomAction) then
        Continue;
      A := TCustomAction(Item);
      UnknownSecondary := False;
      if A.ShortCut <> 0 then
        Prop := 'ShortCut'
      else
      begin
        // Only use the actual published, standard inherited TAction property.
        // Its stored predicate tests nil/count; its getter can allocate a list.
        // A custom/unpublished descriptor is not an inspected stock action.
        Info := GetPropInfo(A.ClassInfo, 'SecondaryShortCuts');
        UnknownSecondary := (StockInfo = nil) or (Info <> StockInfo);
        if UnknownSecondary then
          Prop := 'SecondaryShortCuts'
        else
        begin
          if not IsStoredProp(A, Info) then
            Continue;
          // Stored=True proves a nonempty list already exists. Only nonzero
          // shortcuts can match the toolkit's IsShortCut lookup.
          Secondary := A.SecondaryShortCuts;
          HasSecondary := False;
          for K := 0 to Secondary.Count - 1 do
            if Secondary.ShortCuts[K] <> 0 then
            begin
              HasSecondary := True;
              Break
            end;
          if not HasSecondary then
            Continue;
          Prop := 'SecondaryShortCuts';
        end;
      end;
      Path := 'root/@actionlists/' + U(IntToStr(I)) + '/actions/' + U(IntToStr(J));
      SourceClass := U(A.ClassName);
      if UnknownSecondary then
        Reason := 'Cannot safely inspect secondary shortcuts on registered custom action: '
      else
        Reason := 'Registered native action shortcut is not projected: ';
      Reason := Reason + U(L.Name) + '/' + U(A.Name);
      Exit(True);
    end;
  end;
end;

function TLclRuneProjection.UnsupportedLinkedActionUpdate(Control: TControl; out Reason: UnicodeString): UnicodeString;
var
  A: TBasicAction;
  L: TCustomActionList;
begin
  Result := '';
  Reason := '';
  // TControl.Action is the actual action link, not component ownership.
  // Rune does not run LCL idle updates or mirror the action's subsequent native properties.
  A := TLclProjectionControlAccess(Control).Action;
  if A = nil then
    Exit;
  if Assigned(A.OnUpdate) then
  begin
    Reason := 'Native action update is not projected: ' + U(A.Name);
    Exit('Action.OnUpdate')
  end;
  if A is TContainedAction then
  begin
    L := TContainedAction(A).ActionList;
    if (L <> nil) and Assigned(TLclProjectionActionListAccess(L).OnUpdate) then
    begin
      Reason := 'Linked action list update is not projected: ' + U(L.Name) + '/' + U(A.Name);
      Exit('Action.ActionList.OnUpdate')
    end;
    if (Application <> nil) and Assigned(Application.OnActionUpdate) then
    begin
      Reason := 'Native application action update is not projected for linked action: ' + U(A.Name);
      Exit('Application.OnActionUpdate')
    end;
  end;
end;

function TLclRuneProjection.HasLiveLinkedActionUpdate: Boolean;
var
  I, N, Parent, Ordinal, Depth: Integer;
  C: TControl;
  P: TWinControl;
  Unused: UnicodeString;
begin
  Result := False;
  // A mapped sibling (even a disabled command button) can depend on the edit being dispatched.
  // Inspect only the captured weak nodes, never a new or unrelated native component tree.
  for I := 0 to High(FNodes) do
  begin
    C := FNodes[I].Instance;
    if (C = nil) or (csDestroying in C.ComponentState) or (UnsupportedLinkedActionUpdate(C, Unused) = '') then
      Continue;
    N := I;
    Depth := 0;
    while (N >= 0) and (N < Length(FNodes)) do
    begin
      Inc(Depth);
      if Depth > RuneProjectionMaxDepth then
        Break;
      C := FNodes[N].Instance;
      if (C = nil) or (csDestroying in C.ComponentState) then
        Break;
      try
        if U(C.Name) <> FDoc.SourceInfo(N).SourceName then
          Break
      except
        on ELclProjectionEncoding do
          Break
      end;
      Parent := FNodes[N].ParentNode;
      if Parent < 0 then
      begin
        if C = FForm then
          Exit(True);
        Break
      end;
      P := C.Parent;
      Ordinal := FNodes[N].ChildOrdinal;
      if (P = nil) or (FNodes[Parent].Instance <> P) or (Ordinal < 0) or (Ordinal >= P.ControlCount) or (P.Controls[Ordinal] <> C) then
        Break;
      N := Parent;
    end;
  end;
end;

function TLclRuneProjection.UnsupportedInteraction(Control: TControl; CustomKind: TRuneProjectionKind): UnicodeString;
var
  C: TLclProjectionControlAccess;
  W: TLclProjectionWinAccess;
  F: TForm;
begin
  Result := '';
  C := TLclProjectionControlAccess(Control);
  // Projected buttons call Click; a changed GTK2 checkbox state notifies both OnChange and OnClick.
  // No projected interaction represents an arbitrary edit/label/panel/form click or any double-click.
  if Assigned(C.OnClick) and (Control.ClassType <> TButton) and (Control.ClassType <> TCheckBox) and not(CustomKind in [rpkButton, rpkCheckBox]) then
    Exit('OnClick');
  if Assigned(C.OnDblClick) then
    Exit('OnDblClick');
  // GTK input/drag handlers have no counterpart in the projection's press/change protocol.
  if Assigned(C.OnMouseDown) then
    Exit('OnMouseDown');
  if Assigned(C.OnMouseUp) then
    Exit('OnMouseUp');
  if Assigned(C.OnMouseMove) then
    Exit('OnMouseMove');
  // Rune's ancestor remains hovered over a child; GTK sends the container a leave.
  if not HoverLeaf(Control) then
  begin
    if Assigned(C.OnMouseEnter) then
      Exit('OnMouseEnter');
    if Assigned(C.OnMouseLeave) then
      Exit('OnMouseLeave');
  end;
  if Assigned(C.OnMouseWheel) then
    Exit('OnMouseWheel');
  if Assigned(C.OnMouseWheelUp) then
    Exit('OnMouseWheelUp');
  if Assigned(C.OnMouseWheelDown) then
    Exit('OnMouseWheelDown');
  if Assigned(C.OnDragOver) then
    Exit('OnDragOver');
  if Assigned(C.OnDragDrop) then
    Exit('OnDragDrop');
  if Assigned(C.OnStartDrag) then
    Exit('OnStartDrag');
  if Assigned(C.OnEndDrag) then
    Exit('OnEndDrag');
  if Assigned(C.OnMouseWheelHorz) then
    Exit('OnMouseWheelHorz');
  if Assigned(C.OnMouseWheelLeft) then
    Exit('OnMouseWheelLeft');
  if Assigned(C.OnMouseWheelRight) then
    Exit('OnMouseWheelRight');
  if Assigned(C.OnStartDock) then
    Exit('OnStartDock');
  if Assigned(C.OnEndDock) then
    Exit('OnEndDock');
  if C.PopupMenu <> nil then
    Exit('PopupMenu');
  if Assigned(C.OnContextPopup) then
    Exit('OnContextPopup');
  if (Control is TLabel) and (TLabel(Control).FocusControl <> nil) then
    Exit('FocusControl');
  if not(Control is TWinControl) then
    Exit;
  W := TLclProjectionWinAccess(Control);
  if Assigned(W.OnDockDrop) then
    Exit('OnDockDrop');
  if Assigned(W.OnDockOver) then
    Exit('OnDockOver');
  if Assigned(W.OnGetSiteInfo) then
    Exit('OnGetSiteInfo');
  if Assigned(W.OnUnDock) then
    Exit('OnUnDock');
  if Assigned(W.OnGetDockCaption) then
    Exit('OnGetDockCaption');
  if Assigned(W.OnKeyDown) then
    Exit('OnKeyDown');
  if Assigned(W.OnKeyUp) then
    Exit('OnKeyUp');
  if Assigned(W.OnKeyPress) then
    Exit('OnKeyPress');
  if Assigned(W.OnUTF8KeyPress) then
    Exit('OnUTF8KeyPress');
  if Assigned(W.OnEnter) then
    Exit('OnEnter');
  if Assigned(W.OnExit) then
    Exit('OnExit');
  if (Control is TEdit) and Assigned(TEdit(Control).OnEditingDone) then
    Exit('OnEditingDone');
  if (Control is TPanel) and W.TabStop then
    Exit('TabStop');
  if (CustomKind = rpkLabel) and W.TabStop then
    Exit('TabStop');
  if (Control.ClassType = TButton) or (Control.ClassType = TEdit) or (Control.ClassType = TCheckBox) or (CustomKind in [rpkButton, rpkEdit, rpkCheckBox]) then
    if not W.TabStop then
      Exit('TabStop');
  if Control = FForm then
  begin
    F := TForm(Control);
    if Assigned(F.OnDropFiles) then
      Exit('OnDropFiles');
    if F.Menu <> nil then
      Exit('Menu');
    if Assigned(F.OnShortcut) then
      Exit('OnShortcut');
    if Assigned(F.OnClose) then
      Exit('OnClose');
  end;
end;

procedure TLclRuneProjection.CheckTabSequence(Parent: TWinControl; ParentNode: Integer; const Path: UnicodeString);
var
  I, N, Previous, Order: Integer;
  C: TControl;
begin
  // Rune traverses children in tree order. Non-focusable decoration and empty
  // panels may have arbitrary sibling ordinals; they do not participate.
  Previous := -1;
  for I := 0 to Parent.ControlCount - 1 do
  begin
    C := Parent.Controls[I];
    N := LiveNode(C);
    if (N < 0) or not FNodes[N].TabBranch then
      Continue;
    FNodes[ParentNode].TabBranch := True;
    Order := TWinControl(C).TabOrder;
    if Order <= Previous then
    begin
      FDoc.Reject('unsupported-interaction', Path + '/' + U(IntToStr(I)), U(C.ClassName), 'TabOrder', 'Native keyboard traversal differs from the projected control tree order');
      Exit;
    end;
    Previous := Order;
  end;
end;

procedure TLclRuneProjection.QueryBlueprintClose(Sender: TObject; var AllowClose: Boolean);
var
  Source: TForm;
begin
  CheckThread;
  if not AllowClose then
    Exit;
  Source := FForm;
  // A retired blueprint is not a permanent invisible lock on the Rune window.
  // The controller will still ask the independent application close policy.
  if Source = nil then
    Exit;
  AllowClose := not(csDestroying in Source.ComponentState);
  if AllowClose then
  begin
    // OnClose is never synthesized, even if an application assigns it after publication.
    if Assigned(Source.OnClose) then
    begin
      AllowClose := False;
      Exit
    end;
    AllowClose := Source.CloseQuery;
    if FForm <> Source then
      AllowClose := False;
  end;
end;

// Inspect identities only. No Name, Caption, Text, handles or child input state are read.
function GatherInternalChildren(Source: TControl; out Children: TRuneProjectionInternalChildArray): Boolean;
var
  W: TWinControl;
  C: TControl;
  I: Integer;
begin
  Result := False;
  Children := nil;
  if (Source = nil) or (Source.ComponentState * [csLoading, csReading, csDestroying] <> []) then
    Exit;
  if not(Source is TWinControl) then
    Exit(True);
  W := TWinControl(Source);
  if W.ControlCount > RuneProjectionMaxInternalChildrenPerLeaf then
    Exit;
  SetLength(Children, W.ControlCount);
  for I := 0 to High(Children) do
  begin
    C := W.Controls[I];
    if (C = nil) or (C = Source) or (C.Parent <> W) or (C.ComponentState * [csLoading, csReading, csDestroying] <> []) or
      ((C is TWinControl) and (TWinControl(C).ControlCount <> 0)) then
      Exit;
    Children[I] := C
  end;
  Result := True
end;

function CheckLeafPosition(Source: TControl; Ledger: TRuneProjectionLeafChildren): Boolean;
var
  Parent: TWinControl;
  Ordinal: Integer;
begin
  Result := False;
  if (Ledger = nil) or not Ledger.SourceAlive(Source) then
    Exit;
  Parent := Source.Parent;
  if not Ledger.SourcePosition(Source, Parent, Ordinal) then
    Exit;
  if (Ordinal < 0) or (Ordinal >= Parent.ControlCount) or (Parent.Controls[Ordinal] <> Source) then
  begin
    Ledger.Invalidate;
    Exit
  end;
  Result := True
end;

function CheckInternalChildren(Source: TControl; Ledger: TRuneProjectionLeafChildren; const Adapter: IRuneProjectionLeafAdapter; CheckPolicy: Boolean = True): Boolean;
var
  Actual: TRuneProjectionInternalChildArray;
  Allowed: Boolean;
  I: Integer;
begin
  Result := False;
  if not CheckLeafPosition(Source, Ledger) then
    Exit;
  if not GatherInternalChildren(Source, Actual) then
  begin
    Ledger.Invalidate;
    Exit
  end;
  if not Ledger.Matches(Source, Actual) then
    Exit;
  if not CheckPolicy then
    Exit(True);
  for I := 0 to High(Actual) do
  begin
    Allowed := Ledger.AllowsChild(Adapter, I);
    // A trusted predicate must be pure. Still recheck all identities after
    // each invocation, before another child, state capture or source event.
    if not CheckLeafPosition(Source, Ledger) then
      Exit;
    if not GatherInternalChildren(Source, Actual) then
    begin
      Ledger.Invalidate;
      Exit
    end;
    if not Ledger.Matches(Source, Actual) or not Allowed then
      Exit
  end;
  Result := True
end;

function TLclRuneProjection.CaptureCustom(C: TControl; const Adapter: IRuneProjectionLeafAdapter; Children: TRuneProjectionLeafChildren; out State: TRuneProjectionLeafState; out Family: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;
var
  Captured: Boolean;
  Extended: IRuneProjectionFamilyAdapterV1;
  Behavior: TRuneProjectionKind;
  function Reject(const P, R: UnicodeString): Boolean;
  begin
    Prop := P;
    Reason := R;
    Result := False
  end;

begin
  Family := Default(TRuneProjectionFamilyState);
  if not CheckInternalChildren(C, Children, Adapter, False) then
    Exit(Reject('Controls', 'Custom leaf implementation-child identity rejected'));
  if C is TEdit then
  begin
    if ProtectedEdit(TEdit(C)) then
      Exit(Reject('EchoMode', 'A protected native edit cannot be projected'));
    if (TEdit(C).CharCase <> ecNormal) or TEdit(C).NumbersOnly then
      Exit(Reject('CharCase', 'Native character filters are not projected'))
  end
  else if C is TCustomEdit then
    Exit(Reject('ClassType', 'Only ordinary TEdit descendants have an inspectable native input contract'));
  if C is TPanel then
    Exit(Reject('ClassType', 'Native container subclasses need a separate layout contract'));
  if C is TButton then
    if TButton(C).Default or TButton(C).Cancel or (TButton(C).ModalResult <> mrNone) then
      Exit(Reject('ModalResult', 'Implicit native button behavior is not projected'));
  if C is TCheckBox then
    if TCheckBox(C).AllowGrayed or (TCheckBox(C).State = cbGrayed) then
      Exit(Reject('AllowGrayed', 'Tri-state selection is not portable'));
  if C is TLabel then
    if TLabel(C).FocusControl <> nil then
      Exit(Reject('FocusControl', 'Native focus association is not projected'));
  if not CheckInternalChildren(C, Children, Adapter) then
    Exit(Reject('Controls', 'Custom leaf implementation-child identity or policy rejected'));
  if Supports(Adapter, IRuneProjectionFamilyAdapterV1, Extended) then
  begin
    // Inherited ordinary native semantics cannot be silently remapped to a different family.
    if (C is TEdit) or (C is TButton) or (C is TCheckBox) or (C is TLabel) then
      Exit(Reject('Kind', 'Inherited stock control behavior must keep its stock leaf kind'));
    State := Default(TRuneProjectionLeafState);
    State.Kind := rpkFamily;
    Captured := CaptureRuneProjectionFamily(Extended, C, Family, Prop, Reason)
  end
  else
    Captured := CaptureRuneProjectionLeaf(Adapter, C, State, Prop, Reason);
  if not CheckInternalChildren(C, Children, Adapter) then
    Exit(Reject('Controls', 'Custom leaf implementation-child identity or policy changed'));
  if not Captured then
    Exit(False);
  if C is TEdit then
  begin
    if (State.Kind <> rpkEdit) or (State.ReadOnly <> TEdit(C).ReadOnly) or (State.MaxLength <> Cardinal(TEdit(C).MaxLength)) then
      Exit(Reject('Kind', 'A native edit adapter must retain its ordinary input constraints'))
  end;
  if ((C is TButton) and (State.Kind <> rpkButton)) or ((C is TCheckBox) and (State.Kind <> rpkCheckBox)) or ((C is TLabel) and (State.Kind <> rpkLabel)) then
    Exit(Reject('Kind', 'Inherited stock control behavior must keep its stock leaf kind'));
  Behavior := State.Kind;
  if Behavior = rpkFamily then Behavior := RuneProjectionFamilyBehaviorKind(Family);
  if (Behavior in [rpkButton, rpkEdit, rpkCheckBox]) and not(C is TWinControl) then
    Exit(Reject('TabStop', 'Interactive custom leaves require a windowed native tab stop'));
  Prop := UnsupportedInteraction(C, Behavior);
  if Prop <> '' then
  begin
    Reason := 'Native input, focus or menu behavior is not available for this adapter';
    Exit(False)
  end;
  Prop := UnsupportedLinkedActionUpdate(C, Reason);
  Result := Prop = ''
end;

procedure TLclRuneProjection.Scan(AParent: TWinControl; AParentNode: Integer; const APath: UnicodeString; ADepth: Integer; ParentW, ParentH: Int64);
var
  I, N, Dpi: Integer;
  C: TControl;
  K: TRuneProjectionKind;
  P, Id: UnicodeString;
  E: TEdit;
  B: TCheckBox;
  Panel: TPanel;
  Issue, Text, ActionReason: UnicodeString;
  Bounds: TReferenceBox;
  Z: TDockReserve;
  Seen: set of TAlign;
  Adapter: IRuneProjectionLeafAdapter;
  State: TRuneProjectionLeafState;
  Family: TRuneProjectionFamilyState;
  ActualChildren: TRuneProjectionInternalChildArray;
  Children: TRuneProjectionLeafChildren;
  Captured: Boolean;
  ParentCountAtCapture: Integer;
  SourceClassAtCapture: UnicodeString;
  Prop, Reason: UnicodeString;
  procedure Reject(const Code, Prop, Reason: UnicodeString);
  begin
    FDoc.Reject(Code, P, U(C.ClassName), Prop, Reason)
  end;

begin
  if FScanLimit then
    Exit;
  if AParent.ControlCount > RuneProjectionMaxNodes - FSourceCount then
  begin
    FScanLimit := True;
    FDoc.Reject('node-limit', APath, U(AParent.ClassName), 'Controls', 'Too many input controls');
    Exit;
  end;
  Inc(FSourceCount, AParent.ControlCount);
  if (AParent.ControlCount <> 0) and (ADepth >= RuneProjectionMaxDepth - 1) then
  begin
    FDoc.Reject('depth', APath, U(AParent.ClassName), 'Controls', 'Control tree too deep');
    Exit
  end;
  // LCL scales client coordinates for the whole form; use the form's layout DPI, not the screen's,
  // which can differ while a loaded form is deliberately unshown.
  Dpi := FForm.PixelsPerInch;
  Z := Default (TDockReserve);
  Seen := [];
  if FMode = rpmResponsive then
    for I := 0 to AParent.ControlCount - 1 do
    begin
      C := AParent.Controls[I];
      if not(C.Align in [alTop, alBottom, alLeft, alRight, alClient]) then
        Continue;
      P := APath + '/' + U(IntToStr(I));
      if C.Align in Seen then
        Reject('unsupported-layout', 'Align', 'Only one control may dock to each side or client of a parent')
      else
        Include(Seen, C.Align);
      if C.Visible then
        case C.Align of
          alTop:
            Z.T := C.Height;
          alBottom:
            Z.B := C.Height;
          alLeft:
            Z.L := C.Width;
          alRight:
            Z.R := C.Width
        else
          ;
        end;
    end;
  if (FMode = rpmResponsive) and ((Z.L + Z.R > ParentW) or (Z.T + Z.B > ParentH)) then
    FDoc.Reject('unsupported-layout', APath, U(AParent.ClassName), 'Bounds', 'Docked reference controls do not fit their parent');
  for I := 0 to AParent.ControlCount - 1 do
  begin
    if FScanLimit then
      Exit;
    C := AParent.Controls[I];
    P := APath + '/' + U(IntToStr(I));
    try
      if C.ClassType = TPanel then
        K := rpkPanel
      else if C.ClassType = TLabel then
        K := rpkLabel
      else if C.ClassType = TButton then
        K := rpkButton
      else if C.ClassType = TEdit then
        K := rpkEdit
      else if C.ClassType = TCheckBox then
        K := rpkCheckBox
      else
      begin
        Adapter := nil;
        if FAdapters <> nil then
          Adapter := FAdapters.Find(C.ClassType);
        if Adapter = nil then
        begin
          Reject('unsupported-class', '', 'Register an exact Rune leaf adapter or use a native hybrid for this LCL class');
          Continue
        end;
        if not GatherInternalChildren(C, ActualChildren) or (Length(ActualChildren) > RuneProjectionMaxNodes - FInternalCount) then
        begin
          Reject('unsupported-adapter', 'Controls', 'Invalid or excessive custom leaf implementation children');
          Continue
        end;
        Inc(FInternalCount, Length(ActualChildren));
        ParentCountAtCapture := AParent.ControlCount;
        SourceClassAtCapture := U(C.ClassName);
        Children := TRuneProjectionLeafChildren.Create(nil, C, AParent, I, ActualChildren);
        try
          FInternalLedgers.Add(Children)
        except
          Children.Free;
          raise
        end;
        Captured := CaptureCustom(C, Adapter, Children, State, Family, Prop, Reason);
        if not Children.SourceAlive(C) or (C.Parent <> AParent) or (AParent.ControlCount <> ParentCountAtCapture) or
          (I >= AParent.ControlCount) or (AParent.Controls[I] <> C) then
        begin
          FDoc.Reject('unsupported-adapter', P, SourceClassAtCapture, 'Parent', 'Custom source position changed during capture');
          raise ERuneSerializationError.Create('Custom source position changed during capture')
        end;
        if not Captured then
        begin
          FInternalLedgers.Delete(FInternalLedgers.Count - 1);
          Reject('unsupported-adapter', Prop, Reason);
          Continue
        end;
        Id := RuneProjectionId(FScope, U(C.Name), P);
        if FMode = rpmResponsive then
          Bounds := ReferenceBox(C, ParentW, ParentH, Z)
        else
        begin
          Bounds.X := C.Left;
          Bounds.Y := C.Top;
          Bounds.W := C.Width;
          Bounds.H := C.Height
        end;
        if State.Kind = rpkFamily then
          N := FDoc.AddFamilyNode(AParentNode, Family, Id, ProjectionDip(Bounds.X, Dpi, FMode), ProjectionDip(Bounds.Y, Dpi, FMode),
            ProjectionDip(Bounds.W, Dpi, FMode), ProjectionDip(Bounds.H, Dpi, FMode), C.Visible, C.Enabled)
        else
          N := FDoc.AddNode(AParentNode, State.Kind, Id, ProjectionDip(Bounds.X, Dpi, FMode), ProjectionDip(Bounds.Y, Dpi, FMode), ProjectionDip(Bounds.W, Dpi, FMode),
            ProjectionDip(Bounds.H, Dpi, FMode), C.Visible, C.Enabled);
        TrackNode(C, N, AParentNode, I, State.Kind);
        if State.Kind = rpkFamily then FNodes[N].TabBranch := RuneProjectionFamilyBehaviorKind(Family) = rpkEdit;
        FNodes[N].Custom := True;
        FNodes[N].CustomState := State;
        FNodes[N].InternalChildren := Children;
        FDoc.SetSource(N, U(C.Name), P);
        if FMode = rpmResponsive then
          ApplyLayout(C, N, P);
        if State.Kind <> rpkFamily then WriteRuneProjectionLeaf(FDoc, N, State);
        Continue
      end;
      if (FAdapters <> nil) and (FAdapters.Find(C.ClassType) <> nil) then
      begin
        Reject('adapter-conflict', 'ClassType', 'Built-in stock projection cannot be overridden');
        Continue
      end;
      Issue := UnsupportedInteraction(C);
      if Issue <> '' then
      begin
        Reject('unsupported-interaction', Issue, 'Native input, focus or menu behavior is not available in a standalone projection');
        Continue;
      end;
      Issue := UnsupportedLinkedActionUpdate(C, ActionReason);
      if Issue <> '' then
      begin
        Reject('unsupported-interaction', Issue, ActionReason);
        Continue
      end;
      Text := '';
      if K in [rpkLabel, rpkButton, rpkCheckBox] then
      begin
        if not RuneCaption(TLclProjectionControlAccess(C).Caption, (K <> rpkLabel) or TLabel(C).ShowAccelChar, Text) then
        begin
          Reject('unsupported-interaction', 'Caption', 'A native caption mnemonic is not represented; use escaped ampersands for literal text');
          Continue;
        end;
      end;
      if K = rpkEdit then
      begin
        E := TEdit(C);
        if ProtectedEdit(E) then
        begin
          Reject('protected-edit', 'EchoMode', 'A protected edit cannot be projected');
          Continue
        end;
        if E.CharCase <> ecNormal then
        begin
          Reject('unsupported-property', 'CharCase', 'Character case conversion is not represented');
          Continue
        end;
        if E.NumbersOnly then
        begin
          Reject('unsupported-property', 'NumbersOnly', 'Native numeric filtering is not projected');
          Continue
        end;
      end;
      if (K = rpkButton) and (TButton(C).Default or TButton(C).Cancel or (TButton(C).ModalResult <> mrNone)) then
      begin
        Reject('unsupported-property', 'ModalResult', 'Implicit default, cancel and modal form behavior are not projected');
        Continue
      end;
      if K = rpkPanel then
      begin
        Panel := TPanel(C);
        if Panel.Caption <> '' then
        begin
          Reject('unsupported-property', 'Caption', 'Use a child label for panel captions');
          Continue
        end;
        if (Panel.BorderStyle <> bsNone) or (Panel.BevelInner <> bvNone) or (Panel.BevelOuter <> bvNone) or (Panel.BorderWidth <> 0) then
        begin
          Reject('unsupported-property', 'BorderStyle', 'Nonzero panel frame insets are not represented by a Rune layout');
          Continue
        end;
      end;
      if K = rpkCheckBox then
      begin
        B := TCheckBox(C);
        if B.AllowGrayed or (B.State = cbGrayed) then
        begin
          Reject('unsupported-property', 'AllowGrayed', 'A tri-state control cannot be projected as a two-state checkbox');
          Continue
        end
      end;
      if (K <> rpkPanel) and (C is TWinControl) and (TWinControl(C).ControlCount <> 0) then
      begin
        Reject('unsupported-children', 'Controls', 'A projected leaf cannot contain child controls');
        Continue
      end;
      Id := RuneProjectionId(FScope, U(C.Name), P);
      if FMode = rpmResponsive then
        Bounds := ReferenceBox(C, ParentW, ParentH, Z)
      else
      begin
        Bounds.X := C.Left;
        Bounds.Y := C.Top;
        Bounds.W := C.Width;
        Bounds.H := C.Height
      end;
      N := FDoc.AddNode(AParentNode, K, Id, ProjectionDip(Bounds.X, Dpi, FMode), ProjectionDip(Bounds.Y, Dpi, FMode), ProjectionDip(Bounds.W, Dpi, FMode), ProjectionDip(Bounds.H, Dpi, FMode),
        C.Visible, C.Enabled);
      TrackNode(C, N, AParentNode, I, K);
      FDoc.SetSource(N, U(C.Name), P);
      if FMode = rpmResponsive then
        ApplyLayout(C, N, P);
      case K of
        rpkPanel:
          Scan(TPanel(C), N, P, ADepth + 1, Bounds.W, Bounds.H);
        rpkLabel, rpkButton:
          FDoc.SetCaption(N, Text);
        rpkCheckBox:
          begin
            B := TCheckBox(C);
            FDoc.SetCaption(N, Text);
            FDoc.SetChecked(N, B.Checked)
          end;
        rpkEdit:
          begin
            E := TEdit(C);
            FDoc.SetEdit(N, U(E.Text), U(E.TextHint), E.ReadOnly, E.MaxLength)
          end;
      end;
    except
      on ELclProjectionEncoding do
        Reject('invalid-utf8', 'Name/Text', 'LCL component text is not valid UTF-8')
    end;
  end;
  CheckTabSequence(AParent, AParentNode, APath);
end;

function SerializeLclFormToRuneJson(AForm: TForm; const AScope: UnicodeString; AMode: TRuneProjectionMode; Adapters: TRuneProjectionAdapters): UnicodeString;
var
  P: TLclRuneProjection;
begin
  P := TLclRuneProjection.CreateProjection(AForm, AScope, AMode, Adapters);
  try
    Result := P.ToJson
  finally
    P.Free
  end
end;

procedure LoadLclForm(Controller: TRuneHostController; Blueprint: TForm; const Scope: UnicodeString; Mode: TRuneProjectionMode; SyncMode: TRuneProjectionSyncMode; Adapters: TRuneProjectionAdapters);
var
  P: TLclRuneProjection;
  J: UnicodeString;
begin
  if Controller = nil then
    raise ERuneSerializationError.Create('Missing Rune host controller for LCL projection');
  P := TLclRuneProjection.CreateProjection(Blueprint, Scope, Mode, Adapters);
  try
    J := P.ToJson;
    P.FLastValues := P.FDoc.CopyValues;
    P.FLastFamilies := P.FDoc.CopyFamilyValues;
    SetLength(P.FWitnesses, Length(P.FLastFamilies));
    P.FLastGeometry := P.FDoc.CopyGeometry;
    SetLength(P.FDirty, Length(P.FLastValues));
    P.FController := Controller;
    P.FSyncMode := SyncMode;
    Controller.LoadProjectedTree(J, P, @P.DispatchHostEvent, @P.QueryBlueprintClose, @P.RefreshSource);
    P.FGeneration := Controller.Generation;
    P := nil
  finally
    P.Free
  end;
end;

procedure TLclRuneProjection.CheckLiveTopology;
var
  Count: Integer;
  procedure Walk(C: TControl; Parent, Depth, Ordinal: Integer);
  var
    Node, I: Integer;
    W: TWinControl;
    Source: TRuneProjectionSource;
  begin
    if (C = nil) or (Depth >= RuneProjectionMaxDepth) or (Count >= FDoc.NodeCount) or (csDestroying in C.ComponentState) then
      raise ERuneSerializationError.Create('Projected source retired or restructured; reload the blueprint');
    Node := Count;
    Inc(Count);
    if (Node >= Length(FNodes)) or (FNodes[Node].Instance <> C) or (FNodes[Node].ParentNode <> Parent) or (FNodes[Node].ChildOrdinal <> Ordinal) then
      raise ERuneSerializationError.Create('Projected source identity changed; reload the blueprint');
    Source := FDoc.SourceInfo(Node);
    if Source.SourceName <> U(C.Name) then
      raise ERuneSerializationError.Create('Projected source name changed; reload the blueprint');
    if FNodes[Node].Custom then
    begin
      if not CheckInternalChildren(C, FNodes[Node].InternalChildren, FAdapters.Find(C.ClassType), False) then
        raise ERuneSerializationError.Create('Custom leaf implementation children changed; reload the blueprint');
      Exit
    end;
    if C is TWinControl then
    begin
      W := TWinControl(C);
      if W.ControlCount > FDoc.NodeCount - Count then
        raise ERuneSerializationError.Create('Projected source grew; reload the blueprint');
      for I := 0 to W.ControlCount - 1 do
        Walk(W.Controls[I], Node, Depth + 1, I)
    end
  end;

begin
  Count := 0;
  Walk(FForm, -1, 0, -1);
  if Count <> FDoc.NodeCount then
    raise ERuneSerializationError.Create('Projected source shrank; reload the blueprint')
end;

procedure TLclRuneProjection.RefreshValues(ExplicitRefresh: Boolean);
var
  NextGeometry: TRuneProjectionGeometry;
  Candidate: TLclRuneProjection;
  I: Integer;
begin
  CheckThread;
  if (FController = nil) or (Owner = nil) or (FController.Generation <> FGeneration) then
    raise ERuneSerializationError.Create('Projection refresh requires the owning current generation');
  if FRefreshing then
    raise ERuneSerializationError.Create('Recursive projection refresh');
  FRefreshing := True;
  try
    try
      // Check original weak identities BEFORE constructing a candidate or reading edit properties.
      CheckLiveTopology;
      Candidate := TLclRuneProjection.CreateProjection(FForm, FScope, FMode, FAdapters);
      try
        if Candidate.DiagnosticCount <> 0 then
          Candidate.ToJson; // raises stored diagnostics without emitting JSON
        CheckLiveTopology;
        FDoc.ValidateRefreshShape(Candidate.FDoc, FLastGeometry);
        NextGeometry := Candidate.FDoc.CopyGeometry;
        for I := 0 to FDoc.NodeCount - 1 do
          if (FNodes[I].HoverEnter <> Candidate.FNodes[I].HoverEnter) or (FNodes[I].HoverLeave <> Candidate.FNodes[I].HoverLeave) then
            raise ERuneSerializationError.Create('Projected leaf hover directions changed; reload the blueprint');
        SyncRuneProjectionValues(FController, FLastValues, Candidate.FDoc.CopyValues, FDirty,
          FLastFamilies, Candidate.FDoc.CopyFamilyValues, FWitnesses, ExplicitRefresh, FGeneration);
        FLastGeometry := NextGeometry;
      finally
        Candidate.Free
      end;
      FSyncInvalid := False
    except
      FSyncInvalid := True;
      raise
    end
  finally
    FRefreshing := False
  end
end;

procedure TLclRuneProjection.RefreshSource(Sender: TObject);
begin
  CheckThread;
  if Sender <> FController then
    raise ERuneSerializationError.Create('Projection refresh sender mismatch');
  if FDispatchDepth <> 0 then
  begin
    FRefreshPending := True;
    FExplicitPending := True;
    Exit
  end;
  RefreshValues(True);
end;

function TLclRuneProjection.DispatchHostEvent(const Event: TRuneHostEvent): TRuneProjectionDecision;
var
  Completed, ExplicitRefresh, VetoOnly, FamilyAttempted: Boolean;
  Node, Slot: Integer;
  FailurePrefix: UnicodeString;
  procedure RestoreVetoBestEffort;
  begin
    // A live veto whose topology/recapture later fails cannot authorize another source read or action.
    // Keep the original reconciliation exception; the cached old generation may still be safely restored.
    if VetoOnly and FamilyAttempted and (FController <> nil) then
      try
        ReconcileRejectedRuneProjectionFamily(FController, FGeneration, FDoc, FLastFamilies, FDirty, FWitnesses, Event)
      except
        on Exception do FSyncInvalid := True
      end
  end;
begin
  CheckThread;
  // Capture a change's origin even if its payload is rejected or authored code raises.
  // Legacy rejection retains its existing explicit/next accepted refresh policy. A validated family
  // veto recaptures the live authoritative source; a pre-apply rejected valid family input can restore
  // its last synchronized native value without reading a stale source.
  if (FController <> nil) and (Event.Kind = 'change') then
  begin
    Node := FDoc.FindWireId(Event.ControlId);
    if (Node >= 0) and (Node < Length(FDirty)) and (FLastValues[Node].Kind in [rpkEdit, rpkCheckBox, rpkFamily]) then
    begin
      FDirty[Node] := True;
      Slot := FDoc.FamilyIndex(Node);
      if (Slot >= 0) and (Slot < Length(FWitnesses)) then
        FWitnesses[Slot] := Default(TRuneProjectionFamilyWitness)
    end
  end;
  Inc(FDispatchDepth);
  Completed := False;
  try
    Result := DispatchEventInternal(Event, FamilyAttempted);
    if (FController <> nil) and (FSyncMode = psAfterSourceEvent) and (Result = rpdRejected) and not FamilyAttempted then
      try
        ReconcileRejectedRuneProjectionFamily(FController, FGeneration, FDoc, FLastFamilies, FDirty, FWitnesses, Event)
      except
        FSyncInvalid := True;
        raise
      end;
    if (FController <> nil) and (Result = rpdHandled) and (FSyncMode = psAfterSourceEvent) then
    begin
      FRefreshPending := True;
      FAcceptedRefreshPending := True
    end;
    Completed := True
  finally
    Dec(FDispatchDepth);
    if FDispatchDepth = 0 then
    begin
      ExplicitRefresh := FExplicitPending;
      FExplicitPending := False;
      VetoOnly := FVetoRefreshPending and not FAcceptedRefreshPending;
      FVetoRefreshPending := False;
      FAcceptedRefreshPending := False;
      if FRefreshPending then
      begin
        FRefreshPending := False;
        // A source handler can retire its own sender/form. Never use a captured
        // control pointer after returning to this wrapper, and never replay it.
        if VetoOnly then FailurePrefix := 'Source input rejected; projection reconciliation failed: '
        else FailurePrefix := 'Source event completed; projection refresh failed: ';
        if Completed and (FForm = nil) and (Length(FLastFamilies) <> 0) then
        begin
          FSyncInvalid := True;
          RestoreVetoBestEffort;
          raise ERuneSerializationError.Create(FailurePrefix + 'source retired before refresh')
        end;
        if Completed and (FForm <> nil) then
          try
            RefreshValues(ExplicitRefresh)
          except
            on E: ERuneSerializationError do
            begin
              RestoreVetoBestEffort;
              raise ERuneSerializationError.Create(FailurePrefix + UTF8Decode(UTF8String(E.Message)));
            end;
            on E: ERuneBridgeError do
            begin
              RestoreVetoBestEffort;
              if Length(FLastFamilies) <> 0 then
                E.Message := UTF8Encode(FailurePrefix) + E.Message;
              raise
            end
          end
      end
    end
  end
end;

function TLclRuneProjection.DispatchEventInternal(const Event: TRuneHostEvent; out FamilyAttempted: Boolean): TRuneProjectionDecision;
var
  N: Integer;
  Node: TSourceNode;
  A: TLclProjectionControlAccess;
begin
  CheckThread;
  FamilyAttempted := False;
  N := FDoc.FindWireId(Event.ControlId);
  Result := rpdUnclaimed;
  if (N < 1) or (N >= Length(FNodes)) then
    Exit;
  Node := FNodes[N];
  if (Event.Kind = 'pointer_enter') or (Event.Kind = 'pointer_leave') then
  begin
    if not(Node.HoverEnter or Node.HoverLeave) then
    begin
      A := TLclProjectionControlAccess(Node.Instance);
      if (A = nil) or not HoverLeaf(A) or not(Assigned(A.OnMouseEnter) or Assigned(A.OnMouseLeave)) then
        Exit;
    end;
    if DispatchRuneEventCore(Event.ControlId, Event.Kind, Event.Payload, FamilyAttempted) then
      Exit(rpdHandled);
    Exit(rpdRejected);
  end;
  // Enabling track_pointer also enables these internal messages. They are not native LCL input.
  // An explicit controller registration has already taken precedence; do not leak them to fallback.
  if (Node.HoverEnter or Node.HoverLeave) and ((Event.Kind = 'pointer_move') or (Event.Kind = 'pointer_down') or (Event.Kind = 'pointer_end')) then
    Exit(rpdRejected);
  case Node.Kind of
    rpkButton:
      if Event.Kind <> 'press' then
        Exit;
    rpkEdit, rpkCheckBox, rpkFamily:
      if Event.Kind <> 'change' then
        Exit;
  else
    Exit;
  end;
  if DispatchRuneEventCore(Event.ControlId, Event.Kind, Event.Payload, FamilyAttempted) then
    Result := rpdHandled
  else
    Result := rpdRejected;
end;

function TLclRuneProjection.FindWireId(const AId: UnicodeString): Integer;
begin
  CheckThread;
  Result := FDoc.FindWireId(AId)
end;

function TLclRuneProjection.SourceInfo(ANode: Integer): TRuneProjectionSource;
begin
  CheckThread;
  Result := FDoc.SourceInfo(ANode)
end;

function TLclRuneProjection.GetDiagnosticCount: Integer;
begin
  CheckThread;
  Result := FDoc.DiagnosticCount
end;

function TLclRuneProjection.GetDiagnostic(Index: Integer): TRuneProjectionDiagnostic;
begin
  CheckThread;
  Result := FDoc.Diagnostics[Index]
end;

{ Responsive reference-layout subset for normal LCL controls. The source owns its native layout. }
procedure TLclRuneProjection.CheckLayout(C: TControl; const Path: UnicodeString);
var
  Side: TAnchorKind;
  W: TWinControl;
  procedure Reject(const Prop, Reason: UnicodeString);
  begin
    FDoc.Reject('unsupported-layout', Path, U(C.ClassName), Prop, Reason)
  end;

begin
  if C.BiDiMode <> bdLeftToRight then
    Reject('BiDiMode', 'Mirrored or contextual native layouts are not projected');
  if (C = FForm) and (FForm.BorderWidth <> 0) then
    Reject('BorderWidth', 'Nonzero native client border insets are not supported');
  if Assigned(TLclProjectionControlAccess(C).OnResize) or Assigned(TLclProjectionControlAccess(C).OnChangeBounds) or Assigned(TLclProjectionControlAccess(C).OnConstrainedResize) then
    Reject('OnResize', 'A native layout callback cannot be replayed by the Rune layout engine');
  if (C <> FForm) and (C.Align = alNone) and ((TLclProjectionControlAccess(C).BaseParentClientSize.cx <= 0) or (TLclProjectionControlAccess(C).BaseParentClientSize.cy <= 0)) then
    Reject('BaseParentClientSize', 'The control has no positive authored parent anchor baseline');
  if C.AutoSize then
    Reject('AutoSize', 'Intrinsic size negotiation is not available in a responsive projection');
  if (C.Constraints.MinWidth <> 0) or (C.Constraints.MinHeight <> 0) or (C.Constraints.MaxWidth <> 0) or (C.Constraints.MaxHeight <> 0) then
    Reject('Constraints', 'Native min/max constraints are not part of this layout mode');
  if (C.BorderSpacing.Left <> 0) or (C.BorderSpacing.Top <> 0) or (C.BorderSpacing.Right <> 0) or (C.BorderSpacing.Bottom <> 0) or (C.BorderSpacing.Around <> 0) or (C.BorderSpacing.InnerBorder <> 0)
    or (C.BorderSpacing.CellAlignHorizontal <> ccaFill) or (C.BorderSpacing.CellAlignVertical <> ccaFill) then
    Reject('BorderSpacing', 'Nonzero Lazarus border spacing requires a separate layout contract');
  for Side := Low(TAnchorKind) to High(TAnchorKind) do
    if (C.AnchorSide[Side] <> nil) and (C.AnchorSide[Side].Control <> nil) then
    begin
      Reject('AnchorSide', 'Linked anchors depend on native sibling layout');
      Break
    end;
  if C is TWinControl then
  begin
    W := TWinControl(C);
    if Assigned(TLclProjectionWinAccess(W).OnAlignPosition) or Assigned(TLclProjectionWinAccess(W).OnAlignInsertBefore) then
      Reject('OnAlignPosition', 'Custom alignment handlers cannot be projected');
    if (C = FForm) and (FForm.AutoScroll or (FForm.HorzScrollBar.Position <> 0) or (FForm.VertScrollBar.Position <> 0)) then
      Reject('AutoScroll', 'Scrolled native form coordinates are not part of responsive layout');
    if (W.ChildSizing.Layout <> cclNone) or (W.ChildSizing.LeftRightSpacing <> 0) or (W.ChildSizing.TopBottomSpacing <> 0) or (W.ChildSizing.HorizontalSpacing <> 0) or
      (W.ChildSizing.VerticalSpacing <> 0) then
      Reject('ChildSizing', 'Non-default Lazarus child layout and spacing are not mapped');
  end;
end;

procedure TLclRuneProjection.ApplyLayout(C: TControl; Node: Integer; const Path: UnicodeString);
var
  Align: TRuneProjectionAlign;
  Anchors, Authored: TRuneProjectionAnchors;
begin
  CheckLayout(C, Path);
  Authored := [];
  if akLeft in C.Anchors then
    Include(Authored, rpaLeftEdge);
  if akTop in C.Anchors then
    Include(Authored, rpaTopEdge);
  if akRight in C.Anchors then
    Include(Authored, rpaRightEdge);
  if akBottom in C.Anchors then
    Include(Authored, rpaBottomEdge);
  case C.Align of
    alNone:
      Align := rpaNone;
    alTop:
      Align := rpaTop;
    alBottom:
      Align := rpaBottom;
    alLeft:
      Align := rpaLeft;
    alRight:
      Align := rpaRight;
    alClient:
      Align := rpaClient;
  else
    begin
      FDoc.Reject('unsupported-layout', Path, U(C.ClassName), 'Align', 'Custom alignment requires the native layout engine');
      exit
    end;
  end;
  if Align = rpaNone then
  begin
    Anchors := Authored;
    if (Anchors * [rpaLeftEdge, rpaRightEdge] = []) or (Anchors * [rpaTopEdge, rpaBottomEdge] = []) then
    begin
      FDoc.Reject('unsupported-layout', Path, U(C.ClassName), 'Anchors', 'At least one edge per axis must be anchored');
      Exit
    end;
  end
  else
  begin
    Anchors := RuneProjectionDockAnchors(Align);
    if Authored <> Anchors then
    begin
      FDoc.Reject('unsupported-layout', Path, U(C.ClassName), 'Anchors', 'Noncanonical dock anchors are not mapped');
      Exit
    end;
  end;
  FDoc.SetNodeLayout(Node, Align, Anchors);
end;

function TLclRuneProjection.FormatDiagnostics: UnicodeString;
const
  MaxDisplayed = 4;
var
  D: TRuneProjectionDiagnostic;
  J, Count, Displayed: Integer;
  Details, SourceName: UnicodeString;
  function SnapshotName(const Path, SourceClass: UnicodeString): UnicodeString;
  var
    Item: TControl;
    I, Depth, N, Start: Integer;
  begin
    Result := '';
    Item := FForm;
    if Copy(Path, 1, 4) <> 'root' then
      Exit;
    I := 5;
    Depth := 0;
    while (Item <> nil) and (I <= Length(Path)) do
    begin
      Inc(Depth);
      if (Depth > RuneProjectionMaxDepth) or (Path[I] <> '/') or not(Item is TWinControl) then
        Exit;
      Inc(I);
      Start := I;
      while (I <= Length(Path)) and (Path[I] in ['0' .. '9']) do
        Inc(I);
      if not TryStrToInt(UTF8Encode(Copy(Path, Start, I - Start)), N) or (N < 0) or (N >= TWinControl(Item).ControlCount) then
        Exit;
      Item := TWinControl(Item).Controls[N];
    end;
    if (Item <> nil) and (U(Item.ClassName) = SourceClass) then
      try
        Result := U(Item.Name)
      except
        on ELclProjectionEncoding do
          Result := ''
      end;
  end;

begin
  Result := '';
  Count := FDoc.DiagnosticCount;
  if Count = 0 then
    Exit;
  Result := 'LCL projection rejected (' + U(IntToStr(Count)) + ' diagnostic';
  if Count <> 1 then
    Result := Result + 's';
  Result := Result + '): ';
  Displayed := Count;
  if Displayed > MaxDisplayed then
    Displayed := MaxDisplayed;
  // Freeze diagnostic identity during the snapshot, never by inspecting later live
  // controls at the same ordinal. No Caption, Hint or Text getter is called.
  for J := 0 to Displayed - 1 do
  begin
    D := FDoc.Diagnostics[J];
    SourceName := SnapshotName(D.Path, D.SourceClass);
    Details := D.SourceClass;
    if SourceName <> '' then
      Details := Details + ' ' + SourceName;
    if D.Path <> '' then
      Details := Details + ' at ' + D.Path;
    if D.PropertyName <> '' then
      Details := Details + ' [property ' + D.PropertyName + ']';
    if J <> 0 then
      Result := Result + '; ';
    Result := Result + '[' + D.Code + '] ' + Details + ': ' + D.MessageText;
  end;
  if Displayed < Count then
    Result := Result + '; +' + U(IntToStr(Count - Displayed)) + ' more';
end;

function TLclRuneProjection.ToJson: UnicodeString;
begin
  CheckThread;
  if FCachedDiagnosticText <> '' then
    raise ERuneSerializationError.Create(FCachedDiagnosticText);
  Result := FDoc.ToJson;
end;

function TLclRuneProjection.CanDispatch(Node: Integer): Boolean;
var
  C: TControl;
  P: TWinControl;
  ParentNode, Ordinal, Depth: Integer;
  Path, SourceClass, Prop, Reason: UnicodeString;
  Behavior: TRuneProjectionKind;
begin
  Result := False;
  if (FDoc.DiagnosticCount <> 0) or (FForm = nil) then
    Exit;
  Depth := 0;
  while (Node >= 0) and (Node < Length(FNodes)) do
  begin
    Inc(Depth);
    if Depth > RuneProjectionMaxDepth then
      Exit;
    C := FNodes[Node].Instance;
    if (C = nil) or (csDestroying in C.ComponentState) or not C.Enabled then
      Exit;
    try
      if U(C.Name) <> FDoc.SourceInfo(Node).SourceName then
        Exit
    except
      on ELclProjectionEncoding do
        Exit
    end;
    if FNodes[Node].Custom then
    begin
      Behavior := FNodes[Node].CustomState.Kind;
      if Behavior = rpkFamily then Behavior := RuneProjectionFamilyBehaviorKind(FDoc.FamilyValue(Node));
      if not CheckInternalChildren(C, FNodes[Node].InternalChildren, FAdapters.Find(C.ClassType), False) or
        (UnsupportedInteraction(C, Behavior) <> '') then
        Exit
    end
    else if UnsupportedInteraction(C) <> '' then
      Exit;
    if HoverLeaf(C) then
    begin
      if (Assigned(TLclProjectionControlAccess(C).OnMouseEnter) and not FNodes[Node].HoverEnter) or (Assigned(TLclProjectionControlAccess(C).OnMouseLeave) and not FNodes[Node].HoverLeave) then
        Exit;
      if (C is TWinControl) and (TWinControl(C).ControlCount <> 0) then
        Exit;
    end;
    ParentNode := FNodes[Node].ParentNode;
    if ParentNode < 0 then
      Exit((C = FForm) and not FindActionShortcut(Path, SourceClass, Prop, Reason) and not HasLiveLinkedActionUpdate);
    P := C.Parent;
    Ordinal := FNodes[Node].ChildOrdinal;
    if not C.Visible or (P = nil) or (FNodes[ParentNode].Instance <> P) or (Ordinal < 0) or (Ordinal >= P.ControlCount) or (P.Controls[Ordinal] <> C) then
      Exit;
    Node := ParentNode;
  end;
end;

function TLclRuneProjection.DispatchRuneEvent(const AId, AKind, APayload: UnicodeString): Boolean;
var FamilyAttempted: Boolean;
begin
  Result := DispatchRuneEventCore(AId, AKind, APayload, FamilyAttempted)
end;

function TLclRuneProjection.DispatchRuneEventCore(const AId, AKind, APayload: UnicodeString; out FamilyAttempted: Boolean): Boolean;
var
  I: Integer;
  C: TControl;
  J, V: TJSONData;
  E: TEdit;
  B: TCheckBox;
  T: UnicodeString;
  Want, IsPress: Boolean;
  Raw: UTF8String;
  Parser: TJSONParser;
  Notify: TNotifyEvent;
  Adapter: IRuneProjectionLeafAdapter;
  Actual: TRuneProjectionLeafState;
  Family, Reference, LastSource, Proposed: TRuneProjectionFamilyState;
  Extended: IRuneProjectionFamilyAdapterV1;
  Decoded: TRuneProjectionFamilyEvent;
  Slot: Integer;
  Prop, Reason: UnicodeString;
begin
  CheckThread;
  FamilyAttempted := False;
  Result := False;
  if FSyncInvalid or FRefreshing then
    Exit;
  I := FDoc.FindWireId(AId);
  if (I < 1) or not CanDispatch(I) then
    Exit;
  C := FNodes[I].Instance;
  if FNodes[I].Custom then
  begin
    Adapter := FAdapters.Find(C.ClassType);
    if not CaptureCustom(C, Adapter, FNodes[I].InternalChildren, Actual, Family, Prop, Reason) or not SameRuneProjectionLeafShape(FNodes[I].CustomState, Actual) then
      Exit;
    if not FNodes[I].InternalChildren.SourceAlive(C) or not CanDispatch(I) then
      Exit;
    if Actual.Kind = rpkFamily then
    begin
      if not Supports(Adapter, IRuneProjectionFamilyAdapterV1, Extended) then Exit;
      Reference := FDoc.FamilyValue(I);
      LastSource := Reference;
      Slot := FDoc.FamilyIndex(I);
      if FController <> nil then
      begin
        if (FController.Generation <> FGeneration) or (Slot < 0) or (Slot >= Length(FLastFamilies)) then Exit;
        LastSource := FLastFamilies[Slot].State
      end;
      Decoded := DecodeRuneProjectionFamilyChange(Reference, LastSource, Family, AKind, APayload, Proposed);
      if Decoded = pfeRejected then Exit;
      FamilyAttempted := True;
      if Decoded = pfeEqual then Result := True
      else Result := Extended.ApplyFamilyChange(C, Proposed);
      // No access to the source component after authored code. Only a successful accepted source
      // action can keep the native commit witness. A live validated veto must reconcile the already
      // committed native value in automatic mode; the later refresh independently checks topology.
      if (FController <> nil) and (FDispatchDepth > 0) and (FController.Generation = FGeneration) and
        (Slot >= 0) and (Slot < Length(FWitnesses)) then
      begin
        if Result then
        begin
          FWitnesses[Slot].Valid := True;
          FWitnesses[Slot].Value := Proposed
        end
        else if FSyncMode = psAfterSourceEvent then
        begin
          FRefreshPending := True;
          FVetoRefreshPending := True
        end
      end;
      Exit(Result)
    end;
    Exit(DispatchRuneProjectionLeaf(Adapter, C, Actual, AKind, APayload))
  end;
  if (AKind = 'pointer_enter') or (AKind = 'pointer_leave') then
  begin
    if not RuneProjectionEmptyNotifyPayload(APayload) then
      Exit;
    if C.ClassType = TEdit then
    begin
      E := TEdit(C);
      if ProtectedEdit(E) or (E.CharCase <> ecNormal) or E.NumbersOnly then
        Exit;
    end
    else if C.ClassType = TButton then
    begin
      if TButton(C).Default or TButton(C).Cancel or (TButton(C).ModalResult <> mrNone) then
        Exit;
    end
    else if C.ClassType = TCheckBox then
    begin
      B := TCheckBox(C);
      if B.AllowGrayed or (B.State = cbGrayed) then
        Exit;
    end;
    if AKind = 'pointer_enter' then
    begin
      if not FNodes[I].HoverEnter then
        Exit;
      Notify := TLclProjectionControlAccess(C).OnMouseEnter
    end
    else
    begin
      if not FNodes[I].HoverLeave then
        Exit;
      Notify := TLclProjectionControlAccess(C).OnMouseLeave
    end;
    if not Assigned(Notify) then
      Exit;
    Notify(C);
    Exit(True)
  end;
  IsPress := (C.ClassType = TButton) and (AKind = 'press');
  if not IsPress and ((AKind <> 'change') or ((C.ClassType <> TEdit) and (C.ClassType <> TCheckBox))) then
    Exit;
  if (Length(APayload) > RuneProjectionMaxBytes) or (Pos(#0, APayload) > 0) then
    Exit;
  try
    Raw := WireEncode(APayload);
    if Length(Raw) > RuneProjectionMaxBytes then
      Exit;
    if Pos('\u', APayload) > 0 then
      Raw := WireJsonUtf8(APayload);
    Parser := TJSONParser.Create(Raw, [joStrict]);
    try
      J := Parser.Parse
    finally
      Parser.Free
    end;
  except
    on EScannerError do
      Exit;
    on EJSONParser do
      Exit;
    on EJSON do
      Exit;
    on ERuneProtocolError do
      Exit
  end;
  try
    if (J = nil) or (J.JSONType <> jtObject) then
      Exit;
    if IsPress then
    begin
      if TJSONObject(J).Count <> 0 then
        Exit;
      if TButton(C).Default or TButton(C).Cancel or (TButton(C).ModalResult <> mrNone) then
        Exit;
      TButtonAccess(C).Click;
      Exit(True)
    end;
    if C.ClassType = TEdit then
    begin
      E := TEdit(C);
      if E.ReadOnly or ProtectedEdit(E) or (E.CharCase <> ecNormal) or E.NumbersOnly then
        Exit;
      V := TJSONObject(J).Find('text');
      if (V = nil) or (V.JSONType <> jtString) then
        Exit;
      try
        T := WireJsonString(UTF8String(V.AsString));
      except
        on ERuneProtocolError do
          Exit
      end;
      if (Pos(#0, T) > 0) or (Pos(#13, T) > 0) or (Pos(#10, T) > 0) or ((E.MaxLength > 0) and (Length(T) > E.MaxLength)) then
        Exit;
      if U(E.Text) <> T then
        E.Text := UTF8Encode(T);
    end
    else
    begin
      B := TCheckBox(C);
      if B.AllowGrayed or (B.State = cbGrayed) then
        Exit;
      V := TJSONObject(J).Find('checked');
      if (V = nil) or (V.JSONType <> jtBoolean) then
        Exit;
      Want := V.AsBoolean;
      if B.Checked <> Want then
        B.Checked := Want;
    end;
    Result := True;
  finally
    J.Free
  end;
end;

procedure TLclRuneProjection.Notification(AComponent: TComponent; Operation: TOperation);
var
  N: Integer;
begin
  inherited;
  if (Operation <> opRemove) or (FWeakNodes = nil) or not(AComponent is TControl) then
    Exit;
  N := LiveNode(TControl(AComponent));
  if N >= 0 then
    FNodes[N].Instance := nil;
  if AComponent = FForm then
    FForm := nil;
  if AComponent = FFirstFocus then
    FFirstFocus := nil;
end;

destructor TLclRuneProjection.Destroy;
begin
  FreeAndNil(FInternalLedgers);
  FreeAndNil(FAdapters);
  FreeAndNil(FWeakNodes);
  FreeAndNil(FDoc);
  inherited
end;

end.
