// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit VclToRuneJson;
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.Classes, System.Contnrs, System.Generics.Collections, Vcl.Controls, Vcl.Forms, RuneProjection, RuneProjectionFamilies, RuneHostController, RuneProjectionAdapters, RuneProjectionSync;

type
  /// <summary>Fixed or opt-in responsive snapshot of an existing, trusted VCL form. Keeps weak targets for typed Rune events.</summary>
  /// <remarks>Create and use on the VCL GUI thread. No DFM parser, class registration,
  /// layout mutation, RTTI invocation or file/stream loading. The caller owns the form.
  /// Recreate after changing structure or state. Named and anonymous dispatch targets
  /// must still match their exact snapshot name, path and owner form.</remarks>
  TVclRuneProjection = class(TComponent)
  private type
    TSourceEdge = record
      Node, ParentNode: Integer;
      HoverMask: Byte;
      Custom: Boolean;
      CustomState: TRuneProjectionLeafState;
      InternalChildren: TRuneProjectionLeafChildren end;
      TMeasuredEdit = record Height, PPI, FontHeight: Integer;
      Font, WindowFont: NativeUInt;
      Face: string;
      Anchors: TAnchors;
      Ctl3D: Boolean end;
    private
      FForm: TForm;
      FAdapters: TRuneProjectionAdapters;
      FInternalCount: Integer;
      FInternalLedgers: System.Contnrs.TObjectList;
      FDoc: TRuneProjectionDocument;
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

      FTargets: TDictionary<string, TControl>;
      FClaims: TDictionary<string, string>;
      FHoverClaims: TDictionary<string, Byte>; // Only for opted-in leaves; retained through target retirement.
      FMeasuredEdits: TDictionary<TControl, TMeasuredEdit>;
      FEdges: TDictionary<TControl, TSourceEdge>;
      FDiagnosticNames: TDictionary<string, string>;
      FScopes: string;
      FThread: Cardinal;
      procedure CheckLiveTopology;
      procedure RefreshValues(ExplicitRefresh: Boolean);
      procedure RefreshSource(Sender: TObject);
      function DispatchEventInternal(const Event: TRuneHostEvent; out FamilyAttempted: Boolean): TRuneProjectionDecision;
      function DispatchRuneEventCore(const AId, AKind, APayload: string; out FamilyAttempted: Boolean): Boolean;
      procedure Remember(C: TControl; Node, ParentNode: Integer);
      function CaptureCustom(C: TControl; const Adapter: IRuneProjectionLeafAdapter; Children: TRuneProjectionLeafChildren; out State: TRuneProjectionLeafState; out Family: TRuneProjectionFamilyState; out Prop, Reason: string): Boolean;
      function CheckFocusOrder(W: TWinControl; const Path: string; Depth: Integer): Boolean;
      procedure QueryClose(Sender: TObject; var AllowClose: Boolean);
      procedure RejectSource(C: TComponent; const Code, Path, Prop, Reason: string);
      function DiagnosticSummary: string;
      procedure ConfigureLayout(C: TControl; Index: Integer; const Path: string; IsRoot: Boolean);
      function GetDiagnosticCount: Integer;
      function GetDiagnostic(Index: Integer): TRuneProjectionDiagnostic;
      procedure CheckThread;
      procedure Scan(ParentControl: TWinControl; ParentNode: Integer; const Path: string; Depth: Integer);
      function CanDispatch(C: TControl): Boolean;
      function MeasuredEditCurrent(C: TControl): Boolean;
      function MatchesIdentity(C: TControl; const AId: string): Boolean;
    protected
      /// <summary>Retire references to removed source controls; another component with the same name does not inherit their event routes.</summary>
      procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    public
      /// <summary>Inspect the control instances already owned by a normally constructed application form.</summary>
      /// <remarks>Optional exact-class leaf adapters are copied into an independently retained recipe. Built-in controls remain authoritative.</remarks>
      constructor CreateProjection(AForm: TForm; const AScope: string = ''; Mode: TRuneProjectionMode = rpmFixed; Adapters: TRuneProjectionAdapters = nil);
      /// <summary>Release the snapshot and weak references, never the VCL form or its children.</summary>
      destructor Destroy; override;
      /// <summary>Publish the Rune JSON snapshot only when there are no blocking diagnostics.</summary>
      function ToJson: string;
      /// <summary>Apply a recognized press, change or opted-in leaf mouse enter/leave to the exact live VCL control; false means unhandled, stale or blocked.</summary>
      /// <remarks>No generic method invocation. Only the typed component's ordinary authored handler may run.
      /// Do not destroy the projection synchronously from that handler. Duplicate values are idempotent.</remarks>
      function DispatchRuneEvent(const AId, AKind, APayload: string): Boolean;
      /// <summary>Classify an exact projected event, retaining blocked or retired interactive claims after source removal.</summary>
      function DispatchHostEvent(const Event: TRuneHostEvent): TRuneProjectionDecision;
      /// <summary>Number of retained blocking diagnostics. An invalid snapshot cannot be published or dispatched.</summary>
      property DiagnosticCount: Integer read GetDiagnosticCount;
      /// <summary>Read a diagnostic by zero-based index without exposing a mutable snapshot.</summary>
      property Diagnostics[Index: Integer]: TRuneProjectionDiagnostic read GetDiagnostic;
      /// <summary>Find an exactly spelled wire ID. Returns -1 if no such node exists.</summary>
      function FindWireId(const AId: string): Integer;
      /// <summary>Read a copy of the wire ID, original component name and structural path.</summary>
      function SourceInfo(ANode: Integer): TRuneProjectionSource;
    end;

    /// <summary>Serialize a normally constructed trusted VCL form to fixed (default) or validated responsive Rune JSON.</summary>
    /// <remarks>The string contains layout and supported control state only. Use LoadVclForm to bind live events to a controller,
    /// or keep TVclRuneProjection when dispatching events yourself. Optional custom adapters describe only stock leaf semantics, not native paint.
    /// PrepareVclProjectionLayout may be required for a hidden responsive blueprint.</remarks>
  function SerializeVclFormToRuneJson(AForm: TForm; const AScope: string = ''; Mode: TRuneProjectionMode = rpmFixed; Adapters: TRuneProjectionAdapters = nil): string;

  /// <summary>Explicitly realize the native clients and settle their dock/anchor layout before projecting a hidden VCL form.</summary>
  /// <remarks>Trusted VCL main thread only. Creates HWNDs for the form, nonempty panels and supported AutoSize edits; never calls Show or pumps messages.
  /// Standard native creation and sizing callbacks may run. Keep the source alive, with alignment enabled, during the explicit operation.
  /// The read-only serializer never calls this routine. Already prepared live forms need not be prepared again.</remarks>
  procedure PrepareVclProjectionLayout(Blueprint: TForm; Adapters: TRuneProjectionAdapters = nil);

  /// <summary>Atomically load this trusted form with its typed event projection for the same document generation.</summary>
  /// <remarks>The source and controller CloseQuery may independently veto a user close. An OnClose present when the
  /// source is asked, including one assigned after loading, vetoes the request without running that native action.
  /// Retirement during the source query vetoes that attempt; an already destroyed source has no remaining veto.
  /// The caller still owns the blueprint; keep it alive to receive its authored events. A failed load retains the preceding document and receiver.
  /// Optional exact-class adapter registrations are copied into the generation; the caller may then release the registry.
  /// A custom leaf must preserve its kind and ordinary input constraints. Custom pointer/focus/keyboard contracts are not synthesized.
  /// TLabel, TEdit, TButton and TCheckBox leaves project only the mouse-enter/leave directions assigned at capture,
  /// with the original control as Sender. Reload to subscribe to another direction; forms and panels do not share native hover semantics.
  /// A responsive stock AutoSize edit needs an explicitly prepared native height, one vertical anchor, no docking and its ordinary single border.
  /// Reload after its source font, border or DPI changes. Call Controller.RefreshProjection to mirror the validated
  /// source's caption, ordinary edit text, checkbox value, enabled and visible flags; psAfterSourceEvent also refreshes
  /// once after an accepted outermost source event, for changed source values and captured edit/checkbox origins.
  /// Unrelated direct Rune patches are reconciled only by explicit refresh or a corresponding source change.
  /// The hidden blueprint root never becomes a hidden Rune window.
  /// Canonical visibility-driven docking and anchor reflow may refresh the existing responsive tree in one generation.
  /// Other changed topology, static input properties, authored dimensions, or custom geometry reject before patching;
  /// restore the supported reference layout or reload a compatible blueprint.
  /// Native/visible assignments are sequential (no transactional rollback); source callbacks are never replayed.
  /// Native primary and secondary shortcuts in an action list reached by the form's component-ownership walk are not projected.
  /// A registered action is rejected even with no visual client or a different owner. A late shortcut blocks claimed source events.
  /// Native updates of mapped action clients are not replayed: an assigned Action.OnUpdate, its actual action list OnUpdate,
  /// or Application.OnActionUpdate on a linked VCL action blocks publication and late claimed events. Unlinked actions
  /// and ordinary action-linked buttons without updates are not rejected for that reason.
  /// Use a native hybrid form to keep native keyboard shortcuts and the normal VCL action update lifecycle.</remarks>
  procedure LoadVclForm(Controller: TRuneHostController; Blueprint: TForm; const Scope: string = ''; Mode: TRuneProjectionMode = rpmFixed; SyncMode: TRuneProjectionSyncMode = psExplicit;
    Adapters: TRuneProjectionAdapters = nil);

implementation

uses
  System.SysUtils, System.JSON, System.Actions, Winapi.Windows, Winapi.Messages, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Graphics, Vcl.ActnList, RuneErrors, RuneWireUtf8;

/// <summary>Serialize a trusted VCL form to fixed or opt-in responsive Rune JSON without retaining event binding.</summary>
function SerializeVclFormToRuneJson(AForm: TForm; const AScope: string; Mode: TRuneProjectionMode; Adapters: TRuneProjectionAdapters): string;
var
  Projection: TVclRuneProjection;
begin
  Projection := TVclRuneProjection.CreateProjection(AForm, AScope, Mode, Adapters);
  try
    Result := Projection.ToJson
  finally
    Projection.Free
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

function AutoEditShape(E: Vcl.StdCtrls.TEdit): Boolean;
begin
  // Only the ordinary fixed-height Windows edit, never a vertically stretched/docked native control.
  Result := E.AutoSize and (E.BorderStyle = bsSingle) and (E.Align = alNone) and ((akTop in E.Anchors) xor (akBottom in E.Anchors)) and (csFixedHeight in E.ControlStyle);
end;

/// <summary>Realize supported clients and resolve VCL geometry as an explicit owner operation.</summary>
/// <remarks>Does not show windows, but ordinary trusted VCL creation and layout callbacks may run.</remarks>
procedure PrepareVclProjectionLayout(Blueprint: TForm; Adapters: TRuneProjectionAdapters);
var
  Count, Work: Integer;
  procedure Tick;
  begin
    Inc(Work);
    if Work > RuneProjectionMaxNodes then
      raise ERuneSerializationError.Create('VCL projection topology grew during preparation')
  end;
  procedure Validate(W: TWinControl; Depth: Integer);
  var
    I: Integer;
    C: TControl;
  begin
    if (Depth >= RuneProjectionMaxDepth) or (W.ComponentState * [csLoading, csReading, csDestroying] <> []) or W.AlignDisabled then
      raise ERuneSerializationError.Create('VCL projection needs a completed form with alignment enabled');
    Inc(Count);
    if Count > RuneProjectionMaxNodes then
      raise ERuneSerializationError.Create('VCL projection source is too large');
    for I := 0 to W.ControlCount - 1 do
    begin
      C := W.Controls[I];
      if C.ClassType = TPanel then
        Validate(TWinControl(C), Depth + 1)
      else
      begin
        if not((C.ClassType = TLabel) or (C.ClassType = TButton) or (C.ClassType = TEdit) or (C.ClassType = TCheckBox)) and ((Adapters = nil) or (Adapters.Find(C.ClassType) = nil)) then
          raise ERuneSerializationError.CreateFmt('Unsupported VCL projection control %s (%s)', [C.Name, C.ClassName]);
        Inc(Count);
        if Count > RuneProjectionMaxNodes then
          raise ERuneSerializationError.Create('VCL projection source is too large');
      end;
    end;
  end;
  procedure Realize(W: TWinControl; Depth: Integer);
  var
    I: Integer;
    C: TControl;
  begin
    if (Depth >= RuneProjectionMaxDepth) or (W.ComponentState * [csLoading, csReading, csDestroying] <> []) or W.AlignDisabled then
      raise ERuneSerializationError.Create('VCL projection layout was changed during preparation');
    Tick;
    W.HandleNeeded;
    W.Realign;
    I := 0;
    while I < W.ControlCount do
    begin
      C := W.Controls[I];
      if (C.ClassType = TPanel) and (TWinControl(C).ControlCount > 0) then
        Realize(TWinControl(C), Depth + 1)
      else
      begin
        Tick;
        if (C.ClassType = TEdit) and AutoEditShape(TEdit(C)) then
          TEdit(C).HandleNeeded;
      end;
      Inc(I);
    end;
  end;

begin
  if Blueprint = nil then
    raise EArgumentNilException.Create('Blueprint');
  if GetCurrentThreadId <> MainThreadID then
    raise ERuneSerializationError.Create('VCL projection preparation requires the main thread');
  Count := 0;
  Work := 0;
  Validate(Blueprint, 0);
  Realize(Blueprint, 0);
  Count := 0;
  Validate(Blueprint, 0);
end;

/// <summary>Load the validated tree and transfer its typed event receiver only after a successful document replacement.</summary>
procedure LoadVclForm(Controller: TRuneHostController; Blueprint: TForm; const Scope: string; Mode: TRuneProjectionMode; SyncMode: TRuneProjectionSyncMode; Adapters: TRuneProjectionAdapters);
var
  P: TVclRuneProjection;
  J: string;
begin
  if Controller = nil then
    raise EArgumentNilException.Create('Controller');
  P := TVclRuneProjection.CreateProjection(Blueprint, Scope, Mode, Adapters);
  try
    J := P.ToJson;
    P.FLastValues := P.FDoc.CopyValues;
    P.FLastFamilies := P.FDoc.CopyFamilyValues;
    SetLength(P.FWitnesses, Length(P.FLastFamilies));
    P.FLastGeometry := P.FDoc.CopyGeometry;
    SetLength(P.FDirty, Length(P.FLastValues));
    P.FController := Controller;
    P.FSyncMode := SyncMode;
    Controller.LoadProjectedTree(J, P, P.DispatchHostEvent, P.QueryClose, P.RefreshSource);
    P.FGeneration := Controller.Generation;
    P := nil
  finally
    P.Free
  end;
end;

type
  TLayoutControl = class(TControl);
  TLayoutContainer = class(TWinControl);
  TShortcutAction = class(TCustomAction);
  TUpdateActionList = class(TCustomActionList);

function OwnedActionShortcut(Form: TForm; out Action: TCustomAction; out Path, Prop: string): Boolean;
var
  FoundList: TCustomActionList;
  FoundIndex: Integer;
  Owner: TComponent;
  function ShortcutProperty(A: TCustomAction): string;
  var
    I: Integer;
  begin
    if A.ShortCut <> 0 then
      Exit('ShortCut');
    // Reading SecondaryShortCuts blindly would allocate a list on an untouched action.
    if TShortcutAction(A).SecondaryShortCutsCreated then
      for I := 0 to A.SecondaryShortCuts.Count - 1 do
        if A.SecondaryShortCuts.ShortCuts[I] <> 0 then
          Exit('SecondaryShortCuts');
    Result := '';
  end;
  function Find(Owner: TComponent): Boolean;
  var
    I, J: Integer;
    C: TComponent;
    L: TCustomActionList;
    A: TCustomAction;
  begin
    // Match TCustomForm.IsShortCut: walk ownership, not the visual tree. Action lists
    // are terminal; their registrations can contain actions owned outside the form.
    for I := 0 to Owner.ComponentCount - 1 do
    begin
      C := Owner.Components[I];
      if C is TCustomActionList then
      begin
        L := TCustomActionList(C);
        for J := 0 to L.ActionCount - 1 do
          if L.Actions[J] is TCustomAction then
          begin
            A := TCustomAction(L.Actions[J]);
            Prop := ShortcutProperty(A);
            if Prop <> '' then
            begin
              Action := A;
              FoundList := L;
              FoundIndex := J;
              Exit(True)
            end;
          end
      end
      else if Find(C) then
        Exit(True);
    end;
    Result := False;
  end;

begin
  Action := nil;
  Path := '';
  Prop := '';
  Result := Find(Form);
  if not Result then
    Exit;
  Path := '/actions/' + IntToStr(FoundIndex);
  Owner := FoundList;
  while Owner <> Form do
  begin
    Path := '/components/' + IntToStr(Owner.ComponentIndex) + Path;
    Owner := Owner.Owner
  end;
  Path := 'root' + Path;
end;

// Do not introduce binary32 quantization into the responsive pixel-delta
// validator. Retain the existing fixed snapshot arithmetic.
function ProjectionDip(Value: Integer; Dpi: Integer; Mode: TRuneProjectionMode): Double; inline;
const
  Base: Double = 96.0;
begin
  if Mode = rpmResponsive then
    Result := Value * Base / Dpi
  else
    Result := Value * 96.0 / Dpi
end;

procedure TVclRuneProjection.ConfigureLayout(C: TControl; Index: Integer; const Path: string; IsRoot: Boolean);
var
  A: TRuneProjectionAlign;
  Edges: TRuneProjectionAnchors;
  Dpi, DockClients, I: Integer;
  Padding: TPadding;
  M: TMargins;
  Form: TForm;
  Panel: TPanel;
  W: TWinControl;
  procedure Reject(const Prop, Reason: string);
  begin
    RejectSource(C, 'unsupported-layout', Path, Prop, Reason)
  end;
  function Insets(L, T, R, B, D: Integer): TRuneProjectionInsets;
  begin
    Result := RuneProjectionInsets(ProjectionDip(L, D, rpmResponsive), ProjectionDip(T, D, rpmResponsive), ProjectionDip(R, D, rpmResponsive), ProjectionDip(B, D, rpmResponsive))
  end;

begin
  if Assigned(TLayoutControl(C).OnResize) then
  begin
    Reject('OnResize', 'Rune does not replay custom native resizing logic');
    Exit
  end;
  if Assigned(TLayoutControl(C).OnCanResize) then
  begin
    Reject('OnCanResize', 'Native resize veto or size substitution is not portable');
    Exit
  end;
  if Assigned(TLayoutControl(C).OnConstrainedResize) then
  begin
    Reject('OnConstrainedResize', 'Native runtime constraints cannot be transferred');
    Exit
  end;
  if C is TWinControl then
  begin
    if Assigned(TLayoutContainer(C).OnAlignPosition) then
    begin
      Reject('OnAlignPosition', 'Native custom docking positions are not projected');
      Exit
    end;
    if Assigned(TLayoutContainer(C).OnAlignInsertBefore) then
    begin
      Reject('OnAlignInsertBefore', 'Native custom docking order is not projected');
      Exit
    end;
  end;
  if (C.ClassType = TEdit) and TEdit(C).AutoSize then
  begin
    if not AutoEditShape(TEdit(C)) then
    begin
      Reject('AutoSize', 'Only an undocked single-border edit with one vertical anchor has a reusable measured height');
      Exit
    end;
    if not TEdit(C).HandleAllocated or (C.Height <= 0) then
    begin
      Reject('HandleAllocated', 'PrepareVclProjectionLayout must realize the AutoSize edit before measuring it');
      Exit
    end;
  end
  else if TLayoutControl(C).AutoSize or ((C.ClassType = TLabel) and TLabel(C).AutoSize) then
  begin
    Reject('AutoSize', 'Runtime content sizing needs toolkit measurement');
    Exit
  end;
  if (C.Constraints.MinWidth <> 0) or (C.Constraints.MaxWidth <> 0) or (C.Constraints.MinHeight <> 0) or (C.Constraints.MaxHeight <> 0) then
  begin
    Reject('Constraints', 'A constrained control can redistribute its siblings');
    Exit
  end;
  if C.BiDiMode <> bdLeftToRight then
  begin
    Reject('BiDiMode', 'Mirrored native layout is not covered by this projection');
    Exit
  end;
  if IsRoot then
  begin
    Form := TForm(C);
    if Form.AutoScroll or (Form.VertScrollBar.Position <> 0) or (Form.HorzScrollBar.Position <> 0) then
    begin
      Reject('AutoScroll', 'Native scrolling changes the form client origin');
      Exit
    end;
    if Form.BorderWidth <> 0 then
    begin
      Reject('BorderWidth', 'Native client border insets are not projected');
      Exit
    end;
  end
  else
  begin
    case C.Align of
      alNone:
        A := rpaNone;
      alTop:
        A := rpaTop;
      alBottom:
        A := rpaBottom;
      alLeft:
        A := rpaLeft;
      alRight:
        A := rpaRight;
      alClient:
        A := rpaClient;
    else
      Reject('Align', 'Custom native docking requires application layout callbacks');
      Exit
    end;
    Edges := [];
    if akLeft in C.Anchors then
      Include(Edges, rpaLeftEdge);
    if akTop in C.Anchors then
      Include(Edges, rpaTopEdge);
    if akRight in C.Anchors then
      Include(Edges, rpaRightEdge);
    if akBottom in C.Anchors then
      Include(Edges, rpaBottomEdge);
    if (A = rpaNone) and (((Edges * [rpaLeftEdge, rpaRightEdge]) = []) or ((Edges * [rpaTopEdge, rpaBottomEdge]) = [])) then
    begin
      Reject('Anchors', 'An unanchored native axis uses integer proportional centering');
      Exit
    end;
    if (A <> rpaNone) and (Edges <> RuneProjectionDockAnchors(A)) then
    begin
      Reject('Anchors', 'Noncanonical anchors on an aligned VCL control change its native pre-layout');
      Exit
    end;
    if C.AlignWithMargins then
    begin
      M := C.Margins;
      if (A = rpaNone) and ((M.Left <> 0) or (M.Top <> 0) or (M.Right <> 0) or (M.Bottom <> 0)) then
      begin
        Reject('AlignWithMargins', 'Margins on an undocked control alter native anchor rules');
        Exit
      end;
    end;
    FDoc.SetNodeLayout(Index, A, Edges);
    if C.AlignWithMargins and (A <> rpaNone) then
    begin
      Dpi := C.Parent.PixelsPerInch;
      M := C.Margins;
      FDoc.SetMargins(Index, Insets(M.Left, M.Top, M.Right, M.Bottom, Dpi));
    end;
  end;
  if IsRoot or (C.ClassType = TPanel) then
  begin
    W := TWinControl(C);
    if (W.ControlCount > 0) and (not W.HandleAllocated or W.AlignDisabled) then
    begin
      Reject('HandleAllocated', 'Call PrepareVclProjectionLayout after completing native layout; no source HWND is created by the serializer');
      Exit
    end;
    if C.ClassType = TPanel then
    begin
      Panel := TPanel(C);
      if (Panel.BorderWidth <> 0) or (Panel.BevelInner <> bvNone) or (Panel.BevelOuter <> bvNone) then
      begin
        Reject('Bevel', 'Native panel borders/bevels add client offsets');
        Exit
      end;
    end;
    DockClients := 0;
    for I := 0 to W.ControlCount - 1 do
      if W.Controls[I].Visible and (W.Controls[I].Align = alClient) then
        Inc(DockClients);
    if DockClients > 1 then
    begin
      Reject('Align', 'Multiple visible client-fill siblings are ambiguous');
      Exit
    end;
    Padding := TLayoutContainer(W).Padding;
    FDoc.SetPadding(Index, Insets(Padding.Left, Padding.Top, Padding.Right, Padding.Bottom, W.PixelsPerInch));
  end;
end;

const
  HoverEnter = 1;
  HoverLeave = 2;

function HoverLeaf(C: TControl): Boolean; inline;
begin
  Result := (C.ClassType = TLabel) or (C.ClassType = TButton) or (C.ClassType = TEdit) or (C.ClassType = TCheckBox)
end;

function HoverInterests(C: TControl): Byte;
begin
  Result := 0;
  if Assigned(TLayoutControl(C).OnMouseEnter) then
    Result := HoverEnter;
  if Assigned(TLayoutControl(C).OnMouseLeave) then
    Result := Result or HoverLeave;
end;

// Typed reads also catch callbacks assigned from code to non-published base properties.
// The projection never recreates native pointer coordinates, drag objects or docking decisions.
function UnmappedPointerProperty(C: TControl): string;
var
  A: TLayoutControl;
  W: TLayoutContainer;
begin
  A := TLayoutControl(C);
  if Assigned(A.OnMouseActivate) then
    Exit('OnMouseActivate');
  if Assigned(A.OnMouseDown) then
    Exit('OnMouseDown');
  if Assigned(A.OnMouseUp) then
    Exit('OnMouseUp');
  if Assigned(A.OnMouseMove) then
    Exit('OnMouseMove');
  if not HoverLeaf(C) then
  begin // Native leaves a container on entry into a child; Rune's ancestor remains hovered.
    if Assigned(A.OnMouseEnter) then
      Exit('OnMouseEnter');
    if Assigned(A.OnMouseLeave) then
      Exit('OnMouseLeave');
  end;
  if Assigned(A.OnMouseWheel) then
    Exit('OnMouseWheel');
  if Assigned(A.OnMouseWheelDown) then
    Exit('OnMouseWheelDown');
  if Assigned(A.OnMouseWheelUp) then
    Exit('OnMouseWheelUp');
  if Assigned(A.OnDragDrop) then
    Exit('OnDragDrop');
  if Assigned(A.OnDragOver) then
    Exit('OnDragOver');
  if Assigned(A.OnStartDrag) then
    Exit('OnStartDrag');
  if Assigned(A.OnEndDrag) then
    Exit('OnEndDrag');
  if Assigned(A.OnStartDock) then
    Exit('OnStartDock');
  if Assigned(A.OnEndDock) then
    Exit('OnEndDock');
  if C is TWinControl then
  begin
    W := TLayoutContainer(C);
    if Assigned(W.OnDockDrop) then
      Exit('OnDockDrop');
    if Assigned(W.OnDockOver) then
      Exit('OnDockOver');
    if Assigned(W.OnGetSiteInfo) then
      Exit('OnGetSiteInfo');
    if Assigned(W.OnUnDock) then
      Exit('OnUnDock');
  end;
  Result := '';
end;

// Only a real action link participates in the native client's idle update route.
function MappedActionUpdate(C: TControl): string;
var
  A: TBasicAction;
  L: TCustomActionList;
begin
  A := TLayoutControl(C).Action;
  if A = nil then
    Exit('');
  if Assigned(A.OnUpdate) then
    Exit('Action.OnUpdate');
  if A is TCustomAction then
  begin
    L := TCustomAction(A).ActionList;
    if (L <> nil) and Assigned(TUpdateActionList(L).OnUpdate) then
      Exit('Action.ActionList.OnUpdate');
    if (Application <> nil) and Assigned(Application.OnActionUpdate) then
      Exit('Application.OnActionUpdate');
  end;
  Result := '';
end;

// Metadata-only capability preflight. Never realizes a source window or invokes an authored handler.
function UnsupportedBehavior(C: TControl; out Prop, Reason: string; CustomKind: TRuneProjectionKind = rpkForm): Boolean;
var
  W: TLayoutContainer;
  F: TForm;
  function Reject(const P, R: string): Boolean;
  begin
    Prop := P;
    Reason := R;
    Result := True
  end;

begin
  Prop := MappedActionUpdate(C);
  Reason := '';
  if Prop <> '' then
  begin
    Reason := 'Native action updates require the showing VCL client idle lifecycle; use a hybrid form';
    Exit(True)
  end;
  if TLayoutControl(C).PopupMenu <> nil then
    Exit(Reject('PopupMenu', 'A native context menu is attached; project its commands explicitly'));
  if Assigned(TLayoutControl(C).OnContextPopup) then
    Exit(Reject('OnContextPopup', 'Native context-menu routing is not projected'));
  // A press on a button and a changed checkbox value run their native Click.
  // Other click handlers, and every native double-click, have no projected action.
  if Assigned(TLayoutControl(C).OnClick) and (C.ClassType <> TButton) and (C.ClassType <> TCheckBox) and not(CustomKind in [rpkButton, rpkCheckBox]) then
    Exit(Reject('OnClick', 'Only button and checkbox click actions are projected'));
  if Assigned(TLayoutControl(C).OnDblClick) then
    Exit(Reject('OnDblClick', 'A native double-click action is not projected'));
  Prop := UnmappedPointerProperty(C);
  if Prop <> '' then
  begin
    Reason := 'Native mouse, drag or docking callbacks cannot be replayed by this projection';
    Exit(True)
  end;
  if C is TWinControl then
  begin
    W := TLayoutContainer(C);
    if Assigned(W.OnKeyPress) then
      Exit(Reject('OnKeyPress', 'A native character filter cannot run after Rune has committed text'));
    if Assigned(W.OnKeyDown) then
      Exit(Reject('OnKeyDown', 'Native pre-input key processing is not projected'));
    if Assigned(W.OnKeyUp) then
      Exit(Reject('OnKeyUp', 'Native key release processing is not projected'));
    if Assigned(W.OnEnter) then
      Exit(Reject('OnEnter', 'Native focus entry callbacks are not replayed by a projection'));
    if Assigned(W.OnExit) then
      Exit(Reject('OnExit', 'Native focus validation callbacks are not replayed by a projection'));
    if ((C.ClassType = TButton) or (C.ClassType = TEdit) or (C.ClassType = TCheckBox) or (CustomKind in [rpkButton, rpkEdit, rpkCheckBox])) and not W.TabStop then
      Exit(Reject('TabStop', 'This interactive Rune control cannot be skipped in native tab traversal'));
    if (CustomKind = rpkLabel) and W.TabStop then
      Exit(Reject('TabStop', 'A custom Rune label cannot retain a native tab stop'));
    if (C.ClassType = TPanel) and W.TabStop then
      Exit(Reject('TabStop', 'A Rune layout panel is not a native tab stop'));
  end;
  if C is TForm then
  begin
    F := TForm(C);
    if F.Menu <> nil then
      Exit(Reject('Menu', 'A linked TMainMenu is not a projected menu or Ribbon'));
    if Assigned(F.OnShortCut) then
      Exit(Reject('OnShortCut', 'Native form shortcut handling is not forwarded'));
    if F.KeyPreview then
      Exit(Reject('KeyPreview', 'Native form keyboard preview is not forwarded'));
    if F.ActiveControl <> nil then
      Exit(Reject('ActiveControl', 'A preselected native focus target cannot be transferred'));
    if Assigned(F.OnClose) then
      Exit(Reject('OnClose', 'Only CloseQuery is bound; projection never closes, hides or frees the source form'));
    if F.FormStyle in [fsMDIForm, fsMDIChild] then
      Exit(Reject('FormStyle', 'MDI child lifecycle is not a standalone projection'));
  end;
  Result := False;
end;

procedure TVclRuneProjection.RejectSource(C: TComponent; const Code, Path, Prop, Reason: string);
begin
  // Only metadata for the first four displayed entries is retained; never capture Caption, Text or a property value.
  if FDoc.DiagnosticCount < 4 then
    FDiagnosticNames.AddOrSetValue(Path, C.Name);
  FDoc.Reject(Code, Path, C.ClassName, Prop, Reason);
end;

function TVclRuneProjection.DiagnosticSummary: string;
var
  I, Limit: Integer;
  D: TRuneProjectionDiagnostic;
  N, S: string;
begin
  Limit := FDoc.DiagnosticCount;
  if Limit > 4 then
    Limit := 4;
  Result := 'VCL projection rejected (' + IntToStr(FDoc.DiagnosticCount) + ' diagnostics): ';
  for I := 0 to Limit - 1 do
  begin
    D := FDoc.Diagnostics[I];
    if I <> 0 then
      Result := Result + '; ';
    S := '[' + D.Code + '] ';
    if D.SourceClass <> '' then
      S := S + D.SourceClass
    else
      S := S + 'node';
    if FDiagnosticNames.TryGetValue(D.Path, N) and (N <> '') then
      S := S + ' ' + Copy(N, 1, 128);
    S := S + ' at ' + Copy(D.Path, 1, 256);
    if D.PropertyName <> '' then
      S := S + ' property ' + D.PropertyName;
    Result := Result + S + ': ' + D.MessageText;
  end;
  if FDoc.DiagnosticCount > Limit then
    Result := Result + '; +' + IntToStr(FDoc.DiagnosticCount - Limit) + ' more';
end;

procedure TVclRuneProjection.Remember(C: TControl; Node, ParentNode: Integer);
var
  Edge: TSourceEdge;
  Measured: TMeasuredEdit;
  E: TEdit;
begin
  Edge := Default (TSourceEdge);
  Edge.Node := Node;
  Edge.ParentNode := ParentNode;
  Edge.HoverMask := HoverInterests(C);
  FEdges.Add(C, Edge);
  if (FMode = rpmResponsive) and (C.ClassType = TEdit) then
  begin
    E := TEdit(C);
    if not AutoEditShape(E) or not E.HandleAllocated then
      Exit;
    Measured.Height := E.Height;
    Measured.PPI := E.Parent.PixelsPerInch;
    Measured.Anchors := E.Anchors;
    Measured.Face := E.Font.Name;
    Measured.FontHeight := E.Font.Height;
    Measured.Ctl3D := E.Ctl3D;
    Measured.Font := NativeUInt(E.Font.Handle);
    Measured.WindowFont := NativeUInt(SendMessage(E.Handle, WM_GETFONT, 0, 0));
    if FMeasuredEdits = nil then
      FMeasuredEdits := TDictionary<TControl, TMeasuredEdit>.Create;
    FMeasuredEdits.Add(C, Measured);
  end;
end;

function TVclRuneProjection.MeasuredEditCurrent(C: TControl): Boolean;
var
  E: TEdit;
  M: TMeasuredEdit;
begin
  if (FMode <> rpmResponsive) or (C.ClassType <> TEdit) then
    Exit(True);
  E := TEdit(C);
  if (FMeasuredEdits = nil) or not FMeasuredEdits.TryGetValue(C, M) then
    Exit(not E.AutoSize);
  Result := AutoEditShape(E) and E.HandleAllocated and (E.Parent <> nil) and (E.Height = M.Height) and (E.Parent.PixelsPerInch = M.PPI) and (E.Anchors = M.Anchors) and (E.Ctl3D = M.Ctl3D) and
    (E.Font.Name = M.Face) and (E.Font.Height = M.FontHeight) and (NativeUInt(E.Font.Handle) = M.Font) and (NativeUInt(SendMessage(E.Handle, WM_GETFONT, 0, 0)) = M.WindowFont);
end;

function TVclRuneProjection.CheckFocusOrder(W: TWinControl; const Path: string; Depth: Integer): Boolean;
var
  I, Prev, T: Integer;
  C: TControl;
  P: string;
  Branch: Boolean;
  Edge: TSourceEdge;
begin
  Result := False;
  Prev := -1;
  if Depth >= RuneProjectionMaxDepth then
    Exit;
  // VCL traverses each container's native TabOrder depth-first. Empty, hidden/disabled and nonfocusable branches do not constrain it.
  for I := 0 to W.ControlCount - 1 do
  begin
    C := W.Controls[I];
    if not C.Visible or not C.Enabled then
      Continue;
    P := Path + '/' + IntToStr(I);
    if C.ClassType = TPanel then
      Branch := CheckFocusOrder(TWinControl(C), P, Depth + 1)
    else
      Branch := (C.ClassType = TButton) or (C.ClassType = TEdit) or (C.ClassType = TCheckBox) or
        (FEdges.TryGetValue(C, Edge) and Edge.Custom and
          ((Edge.CustomState.Kind in [rpkButton, rpkEdit, rpkCheckBox]) or
            ((Edge.CustomState.Kind = rpkFamily) and (RuneProjectionFamilyBehaviorKind(FDoc.FamilyValue(Edge.Node)) = rpkEdit))));
    if not Branch then
      Continue;
    T := TWinControl(C).TabOrder;
    if T <= Prev then
      RejectSource(C, 'unsupported-focus', P, 'TabOrder', 'Native focus order differs from Rune tree order; preserve relative order of focusable branches');
    Prev := T;
    Result := True;
  end;
end;

procedure TVclRuneProjection.QueryClose(Sender: TObject; var AllowClose: Boolean);
var
  Source: TForm;
begin
  CheckThread;
  if not AllowClose then
    Exit;
  Source := FForm;
  if Source = nil then
    Exit; // Already retired: no native document remains to protect.
  AllowClose := False;
  // Native OnClose can hide or free the blueprint; never synthesize or silently bypass this late policy.
  if (csDestroying in Source.ComponentState) or Assigned(Source.OnClose) then
    Exit;
  AllowClose := Source.CloseQuery;
  if FForm <> Source then
    AllowClose := False; // Retired part-way through this close attempt.
end;

function ProtectedEdit(E: TEdit): Boolean;
begin
  Result := E.PasswordChar <> #0;
  if (not Result) and E.HandleAllocated then
    Result := ((GetWindowLongPtr(E.Handle, GWL_STYLE) and ES_PASSWORD) <> 0) or (SendMessage(E.Handle, EM_GETPASSWORDCHAR, 0, 0) <> 0);
end;

// VCL captions use '&' for access keys (except labels with ShowAccelChar disabled).
// Rendering it literally would change both the visible label and keyboard semantics.
function RuneCaption(const Source: string; UsesAccelerators: Boolean; out VisibleCaption: string): Boolean;
var
  I, N: Integer;
begin
  if not UsesAccelerators then
  begin
    VisibleCaption := Source;
    Exit(True)
  end;
  SetLength(VisibleCaption, Length(Source));
  I := 1;
  N := 0;
  while I <= Length(Source) do
  begin
    if Source[I] = '&' then
    begin
      if (I = Length(Source)) or (Source[I + 1] <> '&') then
        Exit(False);
      Inc(I);
    end;
    Inc(N);
    VisibleCaption[N] := Source[I];
    Inc(I)
  end;
  SetLength(VisibleCaption, N);
  Result := True;
end;

function PlainButton(B: TButton): Boolean; inline;
begin
  Result := (B.Style = TCustomButton.TButtonStyle.bsPushButton) and not B.Default and not B.Cancel and (B.ModalResult = 0) and (B.DropDownMenu = nil);
end;

function TVclRuneProjection.CaptureCustom(C: TControl; const Adapter: IRuneProjectionLeafAdapter; Children: TRuneProjectionLeafChildren; out State: TRuneProjectionLeafState; out Family: TRuneProjectionFamilyState; out Prop, Reason: string): Boolean;
var
  Captured: Boolean;
  Extended: IRuneProjectionFamilyAdapterV1;
  Behavior: TRuneProjectionKind;
  function Reject(const P, R: string): Boolean;
  begin
    Prop := P;
    Reason := R;
    Result := False
  end;

begin
  Family := Default(TRuneProjectionFamilyState);
  if not CheckInternalChildren(C, Children, Adapter, False) then
    Exit(Reject('Controls', 'Custom leaf implementation-child identity rejected'));
  // Reuse the existing native password/mask probe before any registered subclass getter runs.
  if C is TEdit then
  begin
    if ProtectedEdit(TEdit(C)) then
      Exit(Reject('PasswordChar', 'A protected native edit cannot be projected'));
    if (TEdit(C).CharCase <> ecNormal) or TEdit(C).NumbersOnly then
      Exit(Reject('CharCase', 'Native character filters are not projected'))
  end
  else if C is TCustomEdit then
    Exit(Reject('ClassType', 'Only ordinary TEdit descendants have an inspectable native input contract'));
  if C is TPanel then
    Exit(Reject('ClassType', 'Native container subclasses require a separate layout contract'));
  if C is TButton then
    if not PlainButton(TButton(C)) then
      Exit(Reject('Style', 'Only plain, non-modal native button semantics are portable'));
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
  Result := not UnsupportedBehavior(C, Prop, Reason, Behavior);
end;

constructor TVclRuneProjection.CreateProjection(AForm: TForm; const AScope: string; Mode: TRuneProjectionMode; Adapters: TRuneProjectionAdapters);
var
  Index: Integer;
  Prop, Reason, Path: string;
  Action: TCustomAction;
begin
  inherited Create(nil);
  if AForm = nil then
    raise EArgumentNilException.Create('AForm');
  FThread := GetCurrentThreadId;
  CheckThread;
  FForm := AForm;
  FScopes := AScope;
  FMode := Mode;
  if Adapters <> nil then
    FAdapters := Adapters.Clone;
  FDoc := TRuneProjectionDocument.Create;
  FInternalLedgers := System.Contnrs.TObjectList.Create(True);
  if FMode = rpmResponsive then
    FDoc.EnableResponsiveLayout;
  FTargets := TDictionary<string, TControl>.Create;
  FClaims := TDictionary<string, string>.Create;
  FEdges := TDictionary<TControl, TSourceEdge>.Create;
  FDiagnosticNames := TDictionary<string, string>.Create;
  FForm.FreeNotification(Self);
  if (FAdapters <> nil) and (FAdapters.Find(FForm.ClassType) <> nil) then
  begin
    RejectSource(FForm, 'adapter-conflict', 'root', 'ClassType', 'Form projection cannot be overridden');
    Exit
  end;
  if UnsupportedBehavior(FForm, Prop, Reason) then
  begin
    RejectSource(FForm, 'unsupported-behavior', 'root', Prop, Reason);
    Exit
  end;
  if OwnedActionShortcut(FForm, Action, Path, Prop) then
  begin
    RejectSource(Action, 'unsupported-behavior', Path, Prop, 'Native action-list keyboard shortcuts are not projected');
    Exit
  end;
  if (Mode = rpmResponsive) and (not FForm.HandleAllocated or FForm.AlignDisabled or (FForm.ComponentState * [csLoading, csReading, csDestroying] <> [])) then
  begin
    RejectSource(FForm, 'unprepared-layout', 'root', 'HandleAllocated', 'Call PrepareVclProjectionLayout after completing source setup');
    Exit
  end;
  if FForm.PixelsPerInch <= 0 then
  begin
    RejectSource(FForm, 'invalid-dpi', 'root', 'PixelsPerInch', 'The form has no usable layout DPI');
    Exit;
  end;
  // The window is deliberately allowed to stay unshown. Child Visible flags remain meaningful.
  try
    Index := FDoc.AddNode(-1, rpkForm, RuneProjectionId(FScopes, FForm.Name, 'root'), 0, 0, ProjectionDip(FForm.ClientWidth, FForm.PixelsPerInch, FMode),
      ProjectionDip(FForm.ClientHeight, FForm.PixelsPerInch, FMode), True, FForm.Enabled);
    FDoc.SetSource(Index, FForm.Name, 'root');
    Remember(FForm, Index, -1);
    if FMode = rpmResponsive then
      ConfigureLayout(FForm, Index, 'root', True);
    Scan(FForm, Index, 'root', 0);
    if (FDoc.DiagnosticCount = 0) and (FInternalLedgers.Count <> 0) then
      CheckLiveTopology;
    if FDoc.DiagnosticCount = 0 then
      CheckFocusOrder(FForm, 'root', 0);
  except
    on ERuneSerializationError do
    begin
      // The validated IR has retained the first failing invariant. Never publish or dispatch a partial tree.
      if FDoc.DiagnosticCount = 0 then
        RejectSource(FForm, 'invalid-form', 'root', 'Name', 'Invalid source identity or tree');
    end
  end;
end;

procedure TVclRuneProjection.CheckThread;
begin
  if (GetCurrentThreadId <> FThread) or (GetCurrentThreadId <> MainThreadID) then
    raise ERuneSerializationError.Create('VCL projection requires its owning main thread');
end;

procedure TVclRuneProjection.Scan(ParentControl: TWinControl; ParentNode: Integer; const Path: string; Depth: Integer);
var
  I, N, Dpi: Integer;
  C: TControl;
  K: TRuneProjectionKind;
  P, Id, Caption, Prop, Reason: string;
  E: TEdit;
  B: TCheckBox;
  Panel: TPanel;
  Mask: Byte;
  Adapter: IRuneProjectionLeafAdapter;
  State: TRuneProjectionLeafState;
  Family: TRuneProjectionFamilyState;
  ActualChildren: TRuneProjectionInternalChildArray;
  Children: TRuneProjectionLeafChildren;
  Captured: Boolean;
  ParentCountAtCapture: Integer;
  SourceClassAtCapture: string;
  Edge: TSourceEdge;
begin
  if Depth >= 60 then
  begin
    RejectSource(ParentControl, 'depth', Path, 'Controls', 'Control tree too deep');
    Exit
  end;
  // VCL PixelsPerInch is the actual layout DPI. CurrentPPI may instead return the hidden HWND's monitor DPI
  // after ScaleForPPI targets another DPI. Child offsets are in the PARENT client's logical coordinate basis.
  Dpi := ParentControl.PixelsPerInch;
  if Dpi <= 0 then
  begin
    RejectSource(ParentControl, 'invalid-dpi', Path, 'PixelsPerInch', 'Invalid parent DPI');
    Exit
  end;
  for I := 0 to ParentControl.ControlCount - 1 do
  begin
    C := ParentControl.Controls[I];
    P := Path + '/' + IntToStr(I);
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
        RejectSource(C, 'unsupported-class', P, '', 'Register an exact Rune leaf adapter or use a native hybrid for this VCL class');
        Continue
      end;
      if not GatherInternalChildren(C, ActualChildren) or (Length(ActualChildren) > RuneProjectionMaxNodes - FInternalCount) then
      begin
        RejectSource(C, 'unsupported-adapter', P, 'Controls', 'Invalid or excessive custom leaf implementation children');
        Continue
      end;
      Inc(FInternalCount, Length(ActualChildren));
      ParentCountAtCapture := ParentControl.ControlCount;
      SourceClassAtCapture := C.ClassName;
      Children := TRuneProjectionLeafChildren.Create(nil, C, ParentControl, I, ActualChildren);
      try
        FInternalLedgers.Add(Children)
      except
        Children.Free;
        raise
      end;
      Captured := CaptureCustom(C, Adapter, Children, State, Family, Prop, Reason);
      if not Children.SourceAlive(C) or (C.Parent <> ParentControl) or (ParentControl.ControlCount <> ParentCountAtCapture) or
        (I >= ParentControl.ControlCount) or (ParentControl.Controls[I] <> C) then
      begin
        FDoc.Reject('unsupported-adapter', P, SourceClassAtCapture, 'Parent', 'Custom source position changed during capture');
        raise ERuneSerializationError.Create('Custom source position changed during capture')
      end;
      if not Captured then
      begin
        FInternalLedgers.Delete(FInternalLedgers.Count - 1);
        RejectSource(C, 'unsupported-adapter', P, Prop, Reason);
        Continue
      end;
      Id := RuneProjectionId(FScopes, C.Name, P);
      if State.Kind = rpkFamily then
        N := FDoc.AddFamilyNode(ParentNode, Family, Id, ProjectionDip(C.Left, Dpi, FMode), ProjectionDip(C.Top, Dpi, FMode),
          ProjectionDip(C.Width, Dpi, FMode), ProjectionDip(C.Height, Dpi, FMode), C.Visible, C.Enabled)
      else
        N := FDoc.AddNode(ParentNode, State.Kind, Id, ProjectionDip(C.Left, Dpi, FMode), ProjectionDip(C.Top, Dpi, FMode), ProjectionDip(C.Width, Dpi, FMode), ProjectionDip(C.Height, Dpi, FMode),
          C.Visible, C.Enabled);
      FDoc.SetSource(N, C.Name, P);
      if FMode = rpmResponsive then
        ConfigureLayout(C, N, P, False);
      if State.Kind <> rpkFamily then WriteRuneProjectionLeaf(FDoc, N, State);
      FTargets.Add(Id, C);
      Remember(C, N, ParentNode);
      C.FreeNotification(Self);
      Edge := FEdges[C];
      Edge.Custom := True;
      Edge.CustomState := State;
      Edge.InternalChildren := Children;
      FEdges.AddOrSetValue(C, Edge);
      if State.Kind = rpkButton then
        FClaims.Add(Id, 'press')
      else if State.Kind in [rpkEdit, rpkCheckBox, rpkFamily] then
        FClaims.Add(Id, 'change');
      Continue
    end;
    if (FAdapters <> nil) and (FAdapters.Find(C.ClassType) <> nil) then
    begin
      RejectSource(C, 'adapter-conflict', P, 'ClassType', 'Built-in stock projection cannot be overridden');
      Continue
    end;
    if UnsupportedBehavior(C, Prop, Reason) then
    begin
      RejectSource(C, 'unsupported-behavior', P, Prop, Reason);
      Continue
    end;
    if K in [rpkLabel, rpkButton, rpkCheckBox] then
    begin
      case K of
        rpkLabel:
          begin
            if TLabel(C).FocusControl <> nil then
            begin
              RejectSource(C, 'unsupported-property', P, 'FocusControl', 'Native label focus association is not projected');
              Continue
            end;
            if not RuneCaption(TLabel(C).Caption, TLabel(C).ShowAccelChar, Caption) then
            begin
              RejectSource(C, 'unsupported-property', P, 'Caption', 'An authored mnemonic requires keyboard binding');
              Continue
            end;
          end;
        rpkButton:
          begin
            if not PlainButton(TButton(C)) then
            begin
              RejectSource(C, 'unsupported-property', P, 'Style', 'Only plain, non-modal push buttons are projected');
              Continue
            end;
            if not RuneCaption(TButton(C).Caption, True, Caption) then
            begin
              RejectSource(C, 'unsupported-property', P, 'Caption', 'An authored mnemonic requires keyboard binding');
              Continue
            end;
          end;
        rpkCheckBox:
          if not RuneCaption(TCheckBox(C).Caption, True, Caption) then
          begin
            RejectSource(C, 'unsupported-property', P, 'Caption', 'An authored mnemonic requires keyboard binding');
            Continue
          end;
      end;
    end;
    if K = rpkEdit then
    begin
      E := TEdit(C);
      // Check before reading any potentially protected contents, even in an invisible ancestor.
      if ProtectedEdit(E) then
      begin
        RejectSource(C, 'protected-edit', P, 'PasswordChar', 'A protected edit cannot be projected');
        Continue
      end;
      if E.CharCase <> ecNormal then
      begin
        RejectSource(C, 'unsupported-property', P, 'CharCase', 'Rune input does not mirror native case conversion');
        Continue
      end;
      if E.NumbersOnly then
      begin
        RejectSource(C, 'unsupported-property', P, 'NumbersOnly', 'Numeric filtering is not part of this projection');
        Continue
      end;
    end;
    if K = rpkPanel then
    begin
      Panel := TPanel(C);
      if Panel.ShowCaption and (Panel.Caption <> '') then
      begin
        RejectSource(C, 'unsupported-property', P, 'Caption', 'Use a separate label for text inside a projected panel');
        Continue
      end;
      if (Panel.BorderStyle <> bsNone) or (Panel.BevelKind <> bkNone) then
      begin
        RejectSource(C, 'unsupported-property', P, 'BorderStyle', 'Native non-client frame is not projected');
        Continue
      end;
    end;
    if (K = rpkCheckBox) and (TCheckBox(C).AllowGrayed or (TCheckBox(C).State = cbGrayed)) then
    begin
      RejectSource(C, 'unsupported-property', P, 'AllowGrayed', 'Tri-state selection is not a two-state checkbox');
      Continue
    end;
    if (K <> rpkPanel) and (C is TWinControl) and (TWinControl(C).ControlCount <> 0) then
    begin
      RejectSource(C, 'unsupported-children', P, 'Controls', 'Projected leaf cannot contain child controls');
      Continue
    end;
    Id := RuneProjectionId(FScopes, C.Name, P);
    N := FDoc.AddNode(ParentNode, K, Id, ProjectionDip(C.Left, Dpi, FMode), ProjectionDip(C.Top, Dpi, FMode), ProjectionDip(C.Width, Dpi, FMode), ProjectionDip(C.Height, Dpi, FMode), C.Visible,
      C.Enabled);
    FDoc.SetSource(N, C.Name, P);
    if FMode = rpmResponsive then
      ConfigureLayout(C, N, P, False);
    // Only the document may decide whether publication is valid. Store the first exact ID until validated.
    if not FTargets.ContainsKey(Id) then
    begin
      FTargets.Add(Id, C);
      Remember(C, N, ParentNode);
      C.FreeNotification(Self);
      Mask := HoverInterests(C);
      if Mask <> 0 then
      begin
        if FHoverClaims = nil then
          FHoverClaims := TDictionary<string, Byte>.Create;
        FHoverClaims.Add(Id, Mask);
        FDoc.SetTrackPointer(N, True)
      end;
      if K = rpkButton then
        FClaims.Add(Id, 'press')
      else if K in [rpkEdit, rpkCheckBox] then
        FClaims.Add(Id, 'change');
    end;
    case K of
      rpkPanel:
        Scan(TPanel(C), N, P, Depth + 1);
      rpkLabel, rpkButton:
        FDoc.SetCaption(N, Caption);
      rpkEdit:
        begin
          E := TEdit(C);
          FDoc.SetEdit(N, E.Text, E.TextHint, E.ReadOnly, E.MaxLength)
        end;
      rpkCheckBox:
        begin
          B := TCheckBox(C);
          FDoc.SetCaption(N, Caption);
          FDoc.SetChecked(N, B.Checked)
        end;
    end;
  end;
end;

function TVclRuneProjection.GetDiagnosticCount: Integer;
begin
  CheckThread;
  Result := FDoc.DiagnosticCount
end;

function TVclRuneProjection.GetDiagnostic(Index: Integer): TRuneProjectionDiagnostic;
begin
  CheckThread;
  Result := FDoc.Diagnostics[Index]
end;

function TVclRuneProjection.FindWireId(const AId: string): Integer;
begin
  CheckThread;
  Result := FDoc.FindWireId(AId)
end;

function TVclRuneProjection.SourceInfo(ANode: Integer): TRuneProjectionSource;
begin
  CheckThread;
  Result := FDoc.SourceInfo(ANode)
end;

function TVclRuneProjection.ToJson: string;
begin
  CheckThread;
  if FDoc.DiagnosticCount <> 0 then
    raise ERuneSerializationError.Create(DiagnosticSummary);
  try
    Result := FDoc.ToJson
  except
    on ERuneSerializationError do
    begin
      if FDoc.DiagnosticCount <> 0 then
        raise ERuneSerializationError.Create(DiagnosticSummary)
      else
        raise;
    end
  end;
end;

function TVclRuneProjection.CanDispatch(C: TControl): Boolean;
var
  Prop, Reason, Path: string;
  Edge: TSourceEdge;
  Action: TCustomAction;
  Mapped: TControl;
  Behavior: TRuneProjectionKind;
begin
  if (FDoc.DiagnosticCount <> 0) or (FForm = nil) or (C = nil) then
    Exit(False);
  // A newly configured shortcut changes the keyboard policy of the entire blueprint.
  // Never run an obsolete claimed event against it, or let it escape to the fallback.
  if OwnedActionShortcut(FForm, Action, Path, Prop) then
    Exit(False);
  // A mapped client's authored idle update may depend on any other control. Reject
  // the stale document's claimed events, including an edit to another control.
  for Mapped in FTargets.Values do
    if not(csDestroying in Mapped.ComponentState) and (MappedActionUpdate(Mapped) <> '') then
      Exit(False);
  while C <> nil do
  begin
    if (csDestroying in C.ComponentState) or not C.Enabled or not FEdges.TryGetValue(C, Edge) then
      Exit(False);
    if Edge.Custom then
    begin
      Behavior := Edge.CustomState.Kind;
      if Behavior = rpkFamily then Behavior := RuneProjectionFamilyBehaviorKind(FDoc.FamilyValue(Edge.Node));
      if not CheckInternalChildren(C, Edge.InternalChildren, FAdapters.Find(C.ClassType), False) or
        UnsupportedBehavior(C, Prop, Reason, Behavior) then
        Exit(False)
    end
    else if UnsupportedBehavior(C, Prop, Reason) then
      Exit(False);
    if HoverLeaf(C) and (C is TWinControl) and (TWinControl(C).ControlCount <> 0) then
      Exit(False);
    if not FEdges.TryGetValue(C, Edge) or ((HoverInterests(C) and not Edge.HoverMask) <> 0) or not MeasuredEditCurrent(C) then
      Exit(False);
    if C = FForm then
      Exit(True);
    if not C.Visible then
      Exit(False);
    C := C.Parent
  end;
  Result := False;
end;

function TVclRuneProjection.MatchesIdentity(C: TControl; const AId: string): Boolean;
var
  I, Depth, Node, Expected: Integer;
  Parent: TWinControl;
  Path, NameAtEvent: string;
  Source: TRuneProjectionSource;
  Edge: TSourceEdge;
begin
  // The ID of a named control survives a rebuilt snapshot; an obsolete snapshot
  // must not route events after any rename, reparent or change of sibling order.
  Node := FDoc.FindWireId(AId);
  if Node < 0 then
    Exit(False);
  Source := FDoc.SourceInfo(Node);
  NameAtEvent := C.Name;
  if Source.SourceName <> NameAtEvent then
    Exit(False);
  Path := '';
  Depth := 0;
  Expected := Node;
  while C <> FForm do
  begin
    if not FEdges.TryGetValue(C, Edge) or (Edge.Node <> Expected) or (FDoc.SourceInfo(Edge.Node).SourceName <> C.Name) then
      Exit(False);
    Expected := Edge.ParentNode;
    Parent := C.Parent;
    if (Parent = nil) or (Depth >= RuneProjectionMaxDepth) then
      Exit(False);
    I := 0;
    while (I < Parent.ControlCount) and (Parent.Controls[I] <> C) do
      Inc(I);
    if I = Parent.ControlCount then
      Exit(False);
    Path := '/' + IntToStr(I) + Path;
    Inc(Depth);
    C := Parent;
  end;
  if not FEdges.TryGetValue(C, Edge) or (Edge.Node <> Expected) or (FDoc.SourceInfo(Edge.Node).SourceName <> C.Name) then
    Exit(False);
  Path := 'root' + Path;
  Result := (Source.SourcePath = Path) and (RuneProjectionId(FScopes, NameAtEvent, Path) = AId);
end;

function UniqueValue(O: TJSONObject; const Field: string): TJSONValue;
var
  I: Integer;
  P: TJSONPair;
begin
  Result := nil;
  for I := 0 to O.Count - 1 do
  begin
    P := O.Pairs[I];
    if P.JsonString.Value = Field then
    begin
      if Result <> nil then
        Exit(nil);
      Result := P.JsonValue
    end;
  end;
end;

function TVclRuneProjection.DispatchRuneEvent(const AId, AKind, APayload: string): Boolean;
var FamilyAttempted: Boolean;
begin
  Result := DispatchRuneEventCore(AId, AKind, APayload, FamilyAttempted)
end;

function TVclRuneProjection.DispatchRuneEventCore(const AId, AKind, APayload: string; out FamilyAttempted: Boolean): Boolean;
var
  C: TControl;
  V: TJSONValue;
  J: TJSONObject;
  E: TEdit;
  B: TCheckBox;
  T: string;
  Checked: Boolean;
  Raw: UTF8String;
  Bytes: TBytes;
  Mask, Bit: Byte;
  Notify: TNotifyEvent;
  Edge: TSourceEdge;
  Adapter: IRuneProjectionLeafAdapter;
  Actual: TRuneProjectionLeafState;
  Family, Reference, LastSource, Proposed: TRuneProjectionFamilyState;
  Extended: IRuneProjectionFamilyAdapterV1;
  Decoded: TRuneProjectionFamilyEvent;
  Slot: Integer;
  Prop, Reason: string;
begin
  CheckThread;
  FamilyAttempted := False;
  Result := False;
  if FSyncInvalid or FRefreshing then
    Exit;
  if not FTargets.TryGetValue(AId, C) or not CanDispatch(C) then
    Exit;
  if not MatchesIdentity(C, AId) then
    Exit;
  if FEdges.TryGetValue(C, Edge) and Edge.Custom then
  begin
    Adapter := FAdapters.Find(C.ClassType);
    if not CaptureCustom(C, Adapter, Edge.InternalChildren, Actual, Family, Prop, Reason) or not SameRuneProjectionLeafShape(Edge.CustomState, Actual) then
      Exit;
    if not Edge.InternalChildren.SourceAlive(C) or not MatchesIdentity(C, AId) then
      Exit;
    if Actual.Kind = rpkFamily then
    begin
      if not CanDispatch(C) or not Supports(Adapter, IRuneProjectionFamilyAdapterV1, Extended) then Exit;
      Reference := FDoc.FamilyValue(Edge.Node);
      LastSource := Reference;
      Slot := FDoc.FamilyIndex(Edge.Node);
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
    if (FHoverClaims = nil) or not FHoverClaims.TryGetValue(AId, Mask) then
      Exit;
    if AKind = 'pointer_enter' then
    begin
      Bit := HoverEnter;
      Notify := TLayoutControl(C).OnMouseEnter
    end
    else
    begin
      Bit := HoverLeave;
      Notify := TLayoutControl(C).OnMouseLeave
    end;
    if ((Mask and Bit) = 0) or not Assigned(Notify) or not RuneProjectionEmptyNotifyPayload(APayload) then
      Exit;
    if (C.ClassType = TEdit) and (ProtectedEdit(TEdit(C)) or TEdit(C).NumbersOnly or (TEdit(C).CharCase <> ecNormal)) then
      Exit;
    if (C.ClassType = TButton) and not PlainButton(TButton(C)) then
      Exit;
    if (C.ClassType = TCheckBox) and (TCheckBox(C).AllowGrayed or (TCheckBox(C).State = cbGrayed)) then
      Exit;
    Notify(C);
    Exit(True); // No C access after the authored callback: it may retire its sender.
  end;
  if (C.ClassType = TButton) and (AKind = 'press') then
  begin
    if not PlainButton(TButton(C)) then
      Exit;
    // A native ordinary button has no payload fields; parsing precedes any authored action.
  end
  else if (AKind <> 'change') or ((C.ClassType <> TEdit) and (C.ClassType <> TCheckBox)) then
    Exit;
  if (Length(APayload) > RuneProjectionMaxBytes) or (Pos(#0, APayload) > 0) then
    Exit;
  try
    Raw := WireEncode(APayload)
  except
    on ERuneProtocolError do
      Exit
  end;
  if (Length(Raw) = 0) or (Length(Raw) > RuneProjectionMaxBytes) then
    Exit;
  // ParseJSONValue may accept a valid prefix. Parse on an object returns the consumed bytes, including trailing JSON whitespace.
  SetLength(Bytes, Length(Raw));
  Move(PAnsiChar(Raw)^, Bytes[0], Length(Raw));
  J := TJSONObject.Create;
  try
    if J.Parse(Bytes, 0, Length(Bytes), True) <> Length(Bytes) then
      Exit;
    if C.ClassType = TButton then
    begin
      if J.Count <> 0 then
        Exit;
      TButton(C).Click;
      Exit(True)
    end;
    if C.ClassType = TEdit then
    begin
      E := TEdit(C);
      if E.ReadOnly or ProtectedEdit(E) or (E.CharCase <> ecNormal) or E.NumbersOnly then
        Exit;
      V := UniqueValue(J, 'text');
      if (V = nil) or (V.ClassType <> TJSONString) then
        Exit; // RAD 23 TJSONNumber is a TJSONString subclass.
      T := V.Value;
      // Includes escaped unpaired surrogate/NUL coming from an otherwise valid ASCII envelope.
      try
        WireEncode(T)
      except
        on ERuneProtocolError do
          Exit
      end;
      if (Pos(#0, T) <> 0) or (Pos(#13, T) <> 0) or (Pos(#10, T) <> 0) or ((E.MaxLength > 0) and (Length(T) > E.MaxLength)) then
        Exit;
      if E.Text <> T then
      begin
        // The actual VCL TEdit emits its Windows EN_CHANGE from the hidden peer. Creating this
        // child never shows an unshown form. Do not call its event explicitly as well.
        E.HandleNeeded;
        E.Text := T;
      end;
    end
    else
    begin
      V := UniqueValue(J, 'checked');
      if not(V is TJSONBool) then
        Exit;
      B := TCheckBox(C);
      if B.AllowGrayed or (B.State = cbGrayed) then
        Exit;
      Checked := TJSONBool(V).AsBoolean;
      if B.Checked <> Checked then
        B.Checked := Checked;
    end;
    Result := True;
  finally
    J.Free
  end;
end;

procedure TVclRuneProjection.CheckLiveTopology;
var
  Count: Integer;
  procedure Walk(C: TControl; Parent, Depth: Integer);
  var
    Node, I: Integer;
    W: TWinControl;
    Source: TRuneProjectionSource;
    Edge: TSourceEdge;
  begin
    if (C = nil) or (Depth >= RuneProjectionMaxDepth) or (Count >= FDoc.NodeCount) or (csDestroying in C.ComponentState) then
      raise ERuneSerializationError.Create('Projected source retired or restructured; reload the blueprint');
    Node := Count;
    Inc(Count);
    if not FEdges.TryGetValue(C, Edge) or (Edge.Node <> Node) or (Edge.ParentNode <> Parent) then
      raise ERuneSerializationError.Create('Projected source identity changed; reload the blueprint');
    Source := FDoc.SourceInfo(Node);
    if Source.SourceName <> C.Name then
      raise ERuneSerializationError.Create('Projected source name changed; reload the blueprint');
    if not MeasuredEditCurrent(C) then
      raise ERuneSerializationError.Create('Projected intrinsic edit layout changed; reload the blueprint');
    if Edge.Custom then
    begin
      if not CheckInternalChildren(C, Edge.InternalChildren, FAdapters.Find(C.ClassType), False) then
        raise ERuneSerializationError.Create('Custom leaf implementation children changed; reload the blueprint');
      Exit
    end;
    if C is TWinControl then
    begin
      W := TWinControl(C);
      if W.ControlCount > FDoc.NodeCount - Count then
        raise ERuneSerializationError.Create('Projected source grew; reload the blueprint');
      for I := 0 to W.ControlCount - 1 do
        Walk(W.Controls[I], Node, Depth + 1)
    end
  end;

begin
  Count := 0;
  Walk(FForm, -1, 0);
  if Count <> FDoc.NodeCount then
    raise ERuneSerializationError.Create('Projected source shrank; reload the blueprint')
end;

procedure TVclRuneProjection.RefreshValues(ExplicitRefresh: Boolean);
var
  NextGeometry: TRuneProjectionGeometry;
  Candidate: TVclRuneProjection;
  C: TControl;
  A, B: TSourceEdge;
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
      Candidate := TVclRuneProjection.CreateProjection(FForm, FScopes, FMode, FAdapters);
      try
        if Candidate.DiagnosticCount <> 0 then
          Candidate.ToJson; // raises stored diagnostics without emitting JSON
        CheckLiveTopology;
        FDoc.ValidateRefreshShape(Candidate.FDoc, FLastGeometry);
        NextGeometry := Candidate.FDoc.CopyGeometry;
        for C in FEdges.Keys do
        begin
          A := FEdges[C];
          if not Candidate.FEdges.TryGetValue(C, B) or (A.HoverMask <> B.HoverMask) then
            raise ERuneSerializationError.Create('Projected leaf hover directions changed; reload the blueprint')
        end;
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

procedure TVclRuneProjection.RefreshSource(Sender: TObject);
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

function TVclRuneProjection.DispatchHostEvent(const Event: TRuneHostEvent): TRuneProjectionDecision;
var
  Completed, ExplicitRefresh, VetoOnly, FamilyAttempted: Boolean;
  Node, Slot: Integer;
  FailurePrefix: string;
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
              raise ERuneSerializationError.Create(FailurePrefix + E.Message);
            end;
            on E: ERuneBridgeError do
            begin
              RestoreVetoBestEffort;
              if Length(FLastFamilies) <> 0 then
                E.Message := FailurePrefix + E.Message;
              raise
            end
          end
      end
    end
  end
end;

function TVclRuneProjection.DispatchEventInternal(const Event: TRuneHostEvent; out FamilyAttempted: Boolean): TRuneProjectionDecision;
var
  Claim: string;
  C: TControl;
begin
  CheckThread;
  FamilyAttempted := False;
  if (Event.Kind = 'pointer_enter') or (Event.Kind = 'pointer_leave') then
  begin
    if (FHoverClaims <> nil) and FHoverClaims.ContainsKey(Event.ControlId) then
    begin
      if DispatchRuneEventCore(Event.ControlId, Event.Kind, Event.Payload, FamilyAttempted) then
        Exit(rpdHandled);
      Exit(rpdRejected)
    end;
    // A handler first assigned after capture has no live native subscription. Do not invent delivery.
    if FTargets.TryGetValue(Event.ControlId, C) and (HoverInterests(C) <> 0) then
      Exit(rpdRejected);
  end
  else if ((Event.Kind = 'pointer_move') or (Event.Kind = 'pointer_down') or (Event.Kind = 'pointer_end')) and (FHoverClaims <> nil) and FHoverClaims.ContainsKey(Event.ControlId) then
    Exit(rpdRejected);
  if not FClaims.TryGetValue(Event.ControlId, Claim) or (Claim <> Event.Kind) then
    Exit(rpdUnclaimed);
  if DispatchRuneEventCore(Event.ControlId, Event.Kind, Event.Payload, FamilyAttempted) then
    Result := rpdHandled
  else
    Result := rpdRejected;
end;

procedure TVclRuneProjection.Notification(AComponent: TComponent; Operation: TOperation);
var
  Pair: TPair<string, TControl>;
  Key: string;
begin
  inherited;
  if (Operation <> opRemove) or (FTargets = nil) then
    Exit;
  if AComponent = FForm then
  begin
    FForm := nil;
    FTargets.Clear;
    if FEdges <> nil then
      FEdges.Clear;
    if FMeasuredEdits <> nil then
      FMeasuredEdits.Clear;
    Exit
  end;
  if not(AComponent is TControl) then
    Exit;
  if FEdges <> nil then
    FEdges.Remove(TControl(AComponent));
  if FMeasuredEdits <> nil then
    FMeasuredEdits.Remove(TControl(AComponent));
  Key := '';
  for Pair in FTargets do
    if Pair.Value = AComponent then
    begin
      Key := Pair.Key;
      Break
    end;
  if Key <> '' then
    FTargets.Remove(Key);
end;

destructor TVclRuneProjection.Destroy;
begin
  FreeAndNil(FInternalLedgers);
  FreeAndNil(FAdapters);
  FreeAndNil(FMeasuredEdits);
  FreeAndNil(FHoverClaims);
  FreeAndNil(FDiagnosticNames);
  FreeAndNil(FEdges);
  FreeAndNil(FClaims);
  FreeAndNil(FTargets);
  FreeAndNil(FDoc);
  inherited;
end;

end.
