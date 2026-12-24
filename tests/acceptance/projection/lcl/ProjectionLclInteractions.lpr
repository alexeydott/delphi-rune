// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program ProjectionLclInteractions;
{$mode objfpc}{$H+}{$codepage utf8}{$B-}

uses cthreads, cwstring, Interfaces, Forms, Controls, LCLType, LCLProc, LMessages, Types, Gtk2, GLib2, Classes, SysUtils, Menus, ActnList, StdCtrls, ExtCtrls, FPJSON, TypInfo,
  RuneBridge, RuneHostController, RuneProjection, LclToRuneJson, RuneErrors, ProjectionHoverFixture;

type
  TClickProbeAccess = class(TControl);
  TWinClickProbeAccess = class(TWinControl);
  TClickProbeFormAccess = class(TForm);

  TProbe = class(TComponent)
  private
    F: TForm;
    Body: TPanel;
    Edit: TEdit;
    Button: TButton;
    Header: TLabel;
    H: TRuneHostController;
    Dir, Trace: string;
    Presses, FilterCalls, Queries, OwnerVotes: Integer;
    Checks, Scenario, BoxClicks, BoxChanges, HoverCalls: Integer;
    LastHover: TObject;
    procedure CountHover(Sender: TObject);
    procedure CountBoxClick(Sender: TObject);
    procedure CountBoxChange(Sender: TObject);
    procedure ObserveMouseButton(Sender: TObject; ABtn: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ObserveMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure ObserveWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure ObserveWheelDirection(Sender: TObject; Shift: TShiftState; MousePos: TPoint; var Handled: Boolean);
    procedure ObserveDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
    procedure ObserveDragLocation(Sender, Source: TObject; X, Y: Integer);
    procedure ObserveDragStart(Sender: TObject; var DragObject: TDragObject);
    procedure ObserveDockStart(Sender: TObject; var DragObject: TDragDockObject);
    procedure ObserveDockDrop(Sender: TObject; Source: TDragDockObject; X, Y: Integer);
    procedure ObserveDockOver(Sender: TObject; Source: TDragDockObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
    procedure ObserveSite(Sender: TObject; DockClient: TControl; var InfluenceRect: TRect; MousePos: TPoint; var CanDock: Boolean);
    procedure ObserveUndock(Sender: TObject; Client: TControl; NewTarget: TWinControl; var Allow: Boolean);
    procedure ObserveDockTitle(Sender: TObject; Control: TControl; var Caption: string);
    procedure ObserveFiles(Sender: TObject; const FileNames: array of string);
    procedure CheckClickContracts;
    procedure CheckHoverLifetime;
    procedure CheckActionShortcuts;
    procedure CheckLinkedActionUpdates;
    procedure ObserveActionUpdate(A: TBasicAction; var Handled: Boolean);
    procedure SaveProbeState;
    procedure ButtonClick(Sender: TObject);
    procedure KeyFilter(Sender: TObject; var Key: Char);
    procedure WideFilter(Sender: TObject; var Key: TUTF8Char);
    procedure PhysicalKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure Entered(Sender: TObject);
    procedure Shortcut(var Msg: TLMKey; var Handled: Boolean);
    procedure Context(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
    procedure NativeAmpersandOracle;
    procedure CloseBody(Sender: TObject; var Action: TCloseAction);
    procedure SourceVote(Sender: TObject; var CanClose: Boolean);
    procedure OwnerVote(Sender: TObject; var CanClose: Boolean);
    procedure Check(C: Boolean; const Description: string);
    procedure ExpectReject(const Prop: string);
    procedure CheckAtomic;
    procedure CheckReplacement;
    procedure CheckFrozenDiagnostic;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Cases;
    procedure CloseScenario(Id: Integer);
  end;

procedure TProbe.Check(C: Boolean; const Description: string);
begin
  Inc(Checks);
  if not C then
    raise Exception.Create(Description)
end;

constructor TProbe.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  F := TForm.CreateNew(nil);
  F.Name := 'Blueprint';
  F.ClientWidth := 400;
  F.ClientHeight := 160;
  Body := TPanel.Create(F);
  Body.Name := 'Body';
  Body.Parent := F;
  Body.Caption := '';
  Body.BevelOuter := bvNone;
  Body.SetBounds(0, 0, 390, 150);
  Edit := TEdit.Create(F);
  Edit.Name := 'Draft';
  Edit.Parent := Body;
  Edit.SetBounds(12, 9, 180, 28);
  Edit.Text := 'Original';
  Header := TLabel.Create(F);
  Header.Name := 'Header';
  Header.Parent := Body;
  Header.Caption := 'A projected form';
  Header.SetBounds(205, 12, 100, 26);
  Button := TButton.Create(F);
  Button.Name := 'Apply';
  Button.Parent := Body;
  Button.SetBounds(12, 54, 130, 38);
  Button.Caption := 'Apply';
  Button.OnClick := @ButtonClick;
  H := TRuneHostController.Create(nil);
end;

destructor TProbe.Destroy;
begin
  H.Free;
  F.Free;
  inherited
end;

procedure TProbe.ButtonClick(Sender: TObject);
begin
  Inc(Presses)
end;

procedure TProbe.CountBoxClick(Sender: TObject);
begin
  Inc(BoxClicks)
end;

procedure TProbe.CountBoxChange(Sender: TObject);
begin
  Inc(BoxChanges)
end;

procedure TProbe.CountHover(Sender: TObject);
begin
  LastHover := Sender;
  Inc(HoverCalls)
end;

procedure TProbe.ObserveMouseButton(Sender: TObject; ABtn: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveWheelDirection(Sender: TObject; Shift: TShiftState; MousePos: TPoint; var Handled: Boolean);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveDragOver(Sender, Source: TObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveDragLocation(Sender, Source: TObject; X, Y: Integer);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveDragStart(Sender: TObject; var DragObject: TDragObject);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveDockStart(Sender: TObject; var DragObject: TDragDockObject);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveDockDrop(Sender: TObject; Source: TDragDockObject; X, Y: Integer);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveDockOver(Sender: TObject; Source: TDragDockObject; X, Y: Integer; State: TDragState; var Accept: Boolean);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveSite(Sender: TObject; DockClient: TControl; var InfluenceRect: TRect; MousePos: TPoint; var CanDock: Boolean);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveUndock(Sender: TObject; Client: TControl; NewTarget: TWinControl; var Allow: Boolean);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveDockTitle(Sender: TObject; Control: TControl; var Caption: string);
begin
  Inc(FilterCalls)
end;

procedure TProbe.ObserveFiles(Sender: TObject; const FileNames: array of string);
begin
  Inc(FilterCalls)
end;

procedure TProbe.KeyFilter(Sender: TObject; var Key: Char);
begin
  Inc(FilterCalls);
  Key := #0
end;

procedure TProbe.WideFilter(Sender: TObject; var Key: TUTF8Char);
begin
  Inc(FilterCalls);
  Key := ''
end;

procedure TProbe.PhysicalKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  Inc(FilterCalls);
  Key := 0
end;

procedure TProbe.Entered(Sender: TObject);
begin
  Inc(FilterCalls)
end;

procedure TProbe.Shortcut(var Msg: TLMKey; var Handled: Boolean);
begin
  Inc(FilterCalls);
  Handled := True
end;

procedure TProbe.Context(Sender: TObject; MousePos: TPoint; var Handled: Boolean);
begin
  Inc(FilterCalls);
  Handled := True
end;

function GtkLabelText(W: PGtkWidget; out Value: string): Boolean;
var
  L, It: PGList;
begin
  Result := False;
  if W = nil then
    Exit;
  if GTK_IS_LABEL(W) then
  begin
    Value := gtk_label_get_text(PGtkLabel(W));
    Exit(True)
  end;
  if not GTK_IS_CONTAINER(W) then
    Exit;
  L := gtk_container_get_children(PGtkContainer(W));
  try
    It := L;
    while It <> nil do
    begin
      if GtkLabelText(PGtkWidget(It^.data), Value) then
        Exit(True);
      It := It^.next
    end;
  finally
    g_list_free(L)
  end;
end;

procedure TProbe.NativeAmpersandOracle;
var
  Sample: TForm;
  NativeButton: TButton;
  NativeCheck: TCheckBox;
  Text: string;
  J: Integer;
begin
  // An actual GTK2 label oracle distinguishes literal && rendering from string substitution alone.
  Sample := TForm.CreateNew(nil);
  try
    NativeButton := TButton.Create(Sample);
    NativeButton.Parent := Sample;
    NativeButton.SetBounds(0, 0, 180, 30);
    NativeButton.Caption := 'Save && send';
    NativeCheck := TCheckBox.Create(Sample);
    NativeCheck.Parent := Sample;
    NativeCheck.SetBounds(0, 36, 180, 30);
    NativeCheck.Caption := 'R&&D';
    Sample.Show;
    for J := 0 to 4 do
      Application.ProcessMessages;
    Check(GtkLabelText(PGtkWidget(NativeButton.Handle), Text) and (Text = 'Save & send'), 'GTK button escaped ampersand oracle: ' + Text);
    Check(GtkLabelText(PGtkWidget(NativeCheck.Handle), Text) and (Text = 'R&D'), 'GTK check escaped ampersand oracle: ' + Text);
  finally
    Sample.Free
  end;
end;

procedure TProbe.CloseBody(Sender: TObject; var Action: TCloseAction);
begin
  Inc(FilterCalls);
  Action := caNone
end;

procedure TProbe.ExpectReject(const Prop: string);
var
  P: TLclRuneProjection;
  I: Integer;
  Found, Refused: Boolean;
begin
  P := TLclRuneProjection.CreateProjection(F);
  try
    Found := False;
    for I := 0 to P.DiagnosticCount - 1 do
      if P.Diagnostics[I].PropertyName = UnicodeString(Prop) then
        Found := True;
    Check(Found, 'no blocking diagnostic for ' + Prop);
    Refused := False;
    try
      P.ToJson
    except
      on ERuneSerializationError do
        Refused := True
    end;
    Check(Refused, 'invalid ' + Prop + ' snapshot was published');
  finally
    P.Free
  end;
end;

procedure TProbe.CheckAtomic;
var
  P: TLclRuneProjection;
  Old: UInt64;
  Ev: TRuneHostEvent;
  Rejected: Boolean;
begin
  LoadLclForm(H, F);
  Old := H.Generation;
  P := TLclRuneProjection.CreateProjection(F);
  try
    Edit.OnKeyPress := @KeyFilter;
    Ev.ControlId := 'Draft';
    Ev.Kind := 'change';
    Ev.Payload := '{"text":"bypassed"}';
    Check(P.DispatchHostEvent(Ev) = rpdRejected, 'live keyboard filter was bypassed');
    Rejected := False;
    try
      LoadLclForm(H, F)
    except
      on E: ERuneSerializationError do
      begin
        Rejected := True;
        Check((Pos('Draft', E.Message) > 0) and (Pos('TEdit', E.Message) > 0) and (Pos('OnKeyPress', E.Message) > 0) and (Pos('Original', E.Message) = 0),
          'actionable safe rejection missing: ' + E.Message)
      end
    end;
    Check(Rejected and (H.Generation = Old) and (Edit.Text = 'Original') and (FilterCalls = 0), 'invalid replacement or filter mutated the source');
    Edit.OnKeyPress := nil;
    H.Press('Apply');
    H.CheckCallbackError;
    Check(Presses = 1, 'valid prior projection did not survive rejection');
    Ev.ControlId := 'Apply';
    Ev.Kind := 'press';
    Ev.Payload := '{}';
    Body.OnEnter := @Entered;
    Check(P.DispatchHostEvent(Ev) = rpdRejected, 'changed ancestor focus callback bypassed');
    Body.OnEnter := nil;
  finally
    P.Free
  end;
end;

procedure TProbe.CheckClickContracts;
const
  RawNames: array [0 .. 22] of string = ('OnMouseDown', 'OnMouseUp', 'OnMouseMove', 'OnMouseEnter', 'OnMouseLeave', 'OnMouseWheel', 'OnMouseWheelUp', 'OnMouseWheelDown', 'OnDragOver', 'OnDragDrop',
    'OnStartDrag', 'OnEndDrag', 'OnMouseWheelHorz', 'OnMouseWheelLeft', 'OnMouseWheelRight', 'OnStartDock', 'OnEndDock', 'OnDockDrop', 'OnDockOver', 'OnGetSiteInfo', 'OnUnDock', 'OnGetDockCaption',
    'OnDropFiles');
var
  P: TLclRuneProjection;
  Box: TCheckBox;
  Ev: TRuneHostEvent;
  Mode: TRuneProjectionMode;
  BeforePress, BeforeClick, BeforeChange, J, K, Pairs, MappedPairs: Integer;
  Old: UInt64;
  Rejected, OldEditAuto, OldLabelAuto: Boolean;
  Sources: array [0 .. 5] of TControl;
  procedure RawHook(C: TControl; Index: Integer; Install: Boolean);
  var
    A: TClickProbeAccess;
  begin
    A := TClickProbeAccess(C);
    // Typed assignments ensure this fixture never installs an incompatible method via RTTI.
    case Index of
      0:
        if Install then
          A.OnMouseDown := @ObserveMouseButton
        else
          A.OnMouseDown := nil;
      1:
        if Install then
          A.OnMouseUp := @ObserveMouseButton
        else
          A.OnMouseUp := nil;
      2:
        if Install then
          A.OnMouseMove := @ObserveMouseMove
        else
          A.OnMouseMove := nil;
      3:
        if Install then
          A.OnMouseEnter := @CountHover
        else
          A.OnMouseEnter := nil;
      4:
        if Install then
          A.OnMouseLeave := @CountHover
        else
          A.OnMouseLeave := nil;
      5:
        if Install then
          A.OnMouseWheel := @ObserveWheel
        else
          A.OnMouseWheel := nil;
      6:
        if Install then
          A.OnMouseWheelUp := @ObserveWheelDirection
        else
          A.OnMouseWheelUp := nil;
      7:
        if Install then
          A.OnMouseWheelDown := @ObserveWheelDirection
        else
          A.OnMouseWheelDown := nil;
      8:
        if Install then
          A.OnDragOver := @ObserveDragOver
        else
          A.OnDragOver := nil;
      9:
        if Install then
          A.OnDragDrop := @ObserveDragLocation
        else
          A.OnDragDrop := nil;
      10:
        if Install then
          A.OnStartDrag := @ObserveDragStart
        else
          A.OnStartDrag := nil;
      11:
        if Install then
          A.OnEndDrag := @ObserveDragLocation
        else
          A.OnEndDrag := nil;
      12:
        if Install then
          A.OnMouseWheelHorz := @ObserveWheel
        else
          A.OnMouseWheelHorz := nil;
      13:
        if Install then
          A.OnMouseWheelLeft := @ObserveWheelDirection
        else
          A.OnMouseWheelLeft := nil;
      14:
        if Install then
          A.OnMouseWheelRight := @ObserveWheelDirection
        else
          A.OnMouseWheelRight := nil;
      15:
        if Install then
          A.OnStartDock := @ObserveDockStart
        else
          A.OnStartDock := nil;
      16:
        if Install then
          A.OnEndDock := @ObserveDragLocation
        else
          A.OnEndDock := nil;
      17:
        if Install then
          TWinClickProbeAccess(C).OnDockDrop := @ObserveDockDrop
        else
          TWinClickProbeAccess(C).OnDockDrop := nil;
      18:
        if Install then
          TWinClickProbeAccess(C).OnDockOver := @ObserveDockOver
        else
          TWinClickProbeAccess(C).OnDockOver := nil;
      19:
        if Install then
          TWinClickProbeAccess(C).OnGetSiteInfo := @ObserveSite
        else
          TWinClickProbeAccess(C).OnGetSiteInfo := nil;
      20:
        if Install then
          TWinClickProbeAccess(C).OnUnDock := @ObserveUndock
        else
          TWinClickProbeAccess(C).OnUnDock := nil;
      21:
        if Install then
          TWinClickProbeAccess(C).OnGetDockCaption := @ObserveDockTitle
        else
          TWinClickProbeAccess(C).OnGetDockCaption := nil;
      22:
        if Install then
          TForm(C).OnDropFiles := @ObserveFiles
        else
          TForm(C).OnDropFiles := nil;
    end
  end;
  procedure CheckInteraction(C: TControl; const Prop: string; RawIndex: Integer = -1);
  var
    Bad: TLclRuneProjection;
    I, Before, OppositeIndex: Integer;
    Found, Refused: Boolean;
    D: TRuneProjectionDiagnostic;
    Msg: TRuneHostEvent;
    Direction, Other: UnicodeString;
  begin
    if RawIndex >= 0 then
      RawHook(C, RawIndex, True)
    else if Prop = 'OnClick' then
      TClickProbeAccess(C).OnClick := @Entered
    else
      TClickProbeAccess(C).OnDblClick := @Entered;
    try
      Bad := TLclRuneProjection.CreateProjection(F, '', Mode);
      try
        if (RawIndex in [3, 4]) and (C <> F) and (C <> Body) then
        begin
          Inc(MappedPairs);
          Before := HoverCalls;
          LastHover := nil;
          Check(Bad.DiagnosticCount = 0, 'supported leaf ' + C.Name + '.' + Prop + ' rejected');
          Check(Pos('"track_pointer":true', Bad.ToJson) > 0, 'missing track_pointer for ' + C.Name);
          if RawIndex = 3 then
          begin
            Direction := 'pointer_enter';
            Other := 'pointer_leave';
            OppositeIndex := 4
          end
          else
          begin
            Direction := 'pointer_leave';
            Other := 'pointer_enter';
            OppositeIndex := 3
          end;
          Msg.ControlId := UTF8Decode(C.Name);
          Msg.Kind := Direction;
          Msg.Payload := '{}';
          Check((Bad.DispatchHostEvent(Msg) = rpdHandled) and (HoverCalls = Before + 1) and (LastHover = C), 'wrong hover sender or count');
          Msg.Payload := '{}{}';
          Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'trailing hover payload accepted');
          Msg.Payload := '{"unused":true}';
          Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'invented hover fields accepted');
          Msg.Payload := '{}';
          Msg.Kind := Other;
          Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'unrequested hover boundary leaked');
          Msg.Kind := 'pointer_move';
          Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'move leaked to fallback');
          Msg.Kind := 'pointer_down';
          Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'down leaked to fallback');
          Msg.Kind := 'pointer_end';
          Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'end leaked to fallback');
          Msg.Kind := 'custom';
          Check(Bad.DispatchHostEvent(Msg) = rpdUnclaimed, 'unrelated fallback claimed');
          Msg.Kind := Other;
          RawHook(C, OppositeIndex, True);
          try
            Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'a new boundary on an already tracked leaf needs a reload')
          finally
            RawHook(C, OppositeIndex, False)
          end;
          Msg.Kind := Direction;
          C.Enabled := False;
          try
            Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'disabled hover target')
          finally
            C.Enabled := True
          end;
          C.Visible := False;
          try
            Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'hidden hover target')
          finally
            C.Visible := True
          end;
          Body.Enabled := False;
          try
            Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'disabled hover ancestor')
          finally
            Body.Enabled := True
          end;
          RawHook(C, RawIndex, False);
          Check(Bad.DispatchHostEvent(Msg) = rpdRejected, 'removed hover callback was invoked');
          Check(HoverCalls = Before + 1, 'blocked hover called application code');
          Exit
        end;
        Found := False;
        for I := 0 to Bad.DiagnosticCount - 1 do
        begin
          D := Bad.Diagnostics[I];
          if (D.Code = 'unsupported-interaction') and (D.PropertyName = UnicodeString(Prop)) and (D.SourceClass = UnicodeString(C.ClassName)) and (D.Path <> '') then
            Found := True
        end;
        Check(Found, 'missing class/path/property for ' + C.Name + '.' + Prop);
        Refused := False;
        try
          Bad.ToJson
        except
          on E: ERuneSerializationError do
            Refused := (Pos(C.Name, E.Message) > 0) and (Pos(Prop, E.Message) > 0)
        end;
        Check(Refused, 'unsafe projection did not identify ' + C.Name + '.' + Prop);
      finally
        Bad.Free
      end;
    finally
      if RawIndex >= 0 then
        RawHook(C, RawIndex, False)
      else if Prop = 'OnClick' then
        TClickProbeAccess(C).OnClick := nil
      else
        TClickProbeAccess(C).OnDblClick := nil
    end
  end;

begin
  OldEditAuto := Edit.AutoSize;
  OldLabelAuto := Header.AutoSize;
  Box := TCheckBox.Create(F);
  try
    // Responsive projection intentionally excludes toolkit intrinsic-size negotiation.
    Edit.AutoSize := False;
    Header.AutoSize := False;
    Box.Name := 'ClickCheck';
    Box.Parent := Body;
    Box.AutoSize := False;
    Box.SetBounds(158, 55, 120, 28);
    Box.OnClick := @CountBoxClick;
    Box.OnChange := @CountBoxChange;
    Sources[0] := F;
    Sources[1] := Body;
    Sources[2] := Header;
    Sources[3] := Button;
    Sources[4] := Edit;
    Sources[5] := Box;
    // Hidden blueprint lifetime callbacks are not raw pointer/docking callbacks.
    F.OnShow := @Entered;
    F.OnHide := @Entered;
    for Mode := rpmFixed to rpmResponsive do
    begin
      Box.Checked := False;
      LoadLclForm(H, F, '', Mode);
      Old := H.Generation;
      P := TLclRuneProjection.CreateProjection(F, '', Mode);
      try
        Check(P.DiagnosticCount = 0, 'supported native button/checkbox click rejected');
        CheckInteraction(F, 'OnClick');
        CheckInteraction(Body, 'OnClick');
        CheckInteraction(Header, 'OnClick');
        CheckInteraction(Edit, 'OnClick');
        CheckInteraction(F, 'OnDblClick');
        CheckInteraction(Body, 'OnDblClick');
        CheckInteraction(Header, 'OnDblClick');
        CheckInteraction(Edit, 'OnDblClick');
        CheckInteraction(Button, 'OnDblClick');
        CheckInteraction(Box, 'OnDblClick');
        Ev.ControlId := 'Draft';
        Ev.Kind := 'change';
        Ev.Payload := '{"text":"must not run"}';
        // Enumerate only *published* stock LFM class/property pairs for this Lazarus.
        // A label has no recognized command event; for it, only the publication rejection applies.
        Pairs := 0;
        MappedPairs := 0;
        for K := Low(Sources) to High(Sources) do
          for J := Low(RawNames) to High(RawNames) do
          begin
            if GetPropInfo(Sources[K], RawNames[J]) = nil then
              Continue;
            Inc(Pairs);
            CheckInteraction(Sources[K], RawNames[J], J);
            if Sources[K] = Header then
              Continue;
            if Sources[K] = Button then
            begin
              Ev.ControlId := 'Apply';
              Ev.Kind := 'press';
              Ev.Payload := '{}'
            end
            else if Sources[K] = Box then
            begin
              Ev.ControlId := 'ClickCheck';
              Ev.Kind := 'change';
              Ev.Payload := '{"checked":true}'
            end
            else
            begin
              Ev.ControlId := 'Draft';
              Ev.Kind := 'change';
              Ev.Payload := '{"text":"must not run"}'
            end;
            RawHook(Sources[K], J, True);
            try
              Check(P.DispatchHostEvent(Ev) = rpdRejected, 'late ' + Sources[K].ClassName + '.' + RawNames[J] + ' bypassed')
            finally
              RawHook(Sources[K], J, False)
            end;
          end;
        Check(Pairs > 0, 'empty published input property matrix');
        Check(MappedPairs = 8, 'expected two hover notifications for each of four stock leaves');
        Writeln('Stock LCL published pointer/drag/dock/file-drop pairs, mode ', Ord(Mode), ': ', Pairs, ', mapped hover=', MappedPairs, ', refused=', Pairs - MappedPairs);
        Ev.ControlId := 'Draft';
        Ev.Kind := 'change';
        Ev.Payload := '{"text":"must not run"}';
        Edit.OnClick := @Entered;
        try
          Check(P.DispatchHostEvent(Ev) = rpdRejected, 'late edit click filter bypassed');
          Rejected := False;
          try
            LoadLclForm(H, F, '', Mode)
          except
            on ERuneSerializationError do
              Rejected := True
          end;
          Check(Rejected and (H.Generation = Old) and (Edit.Text <> 'must not run'), 'invalid click reload changed document');
        finally
          Edit.OnClick := nil
        end;
        Ev.ControlId := 'Apply';
        Ev.Kind := 'press';
        Ev.Payload := '{}';
        BeforePress := Presses;
        Body.OnDblClick := @Entered;
        try
          Check(P.DispatchHostEvent(Ev) = rpdRejected, 'late ancestor double-click filter bypassed')
        finally
          Body.OnDblClick := nil
        end;
        H.Press('Apply');
        H.CheckCallbackError;
        Check(Presses = BeforePress + 1, 'old projection no longer delivers one native button click');
        Ev.ControlId := 'ClickCheck';
        Ev.Kind := 'change';
        Ev.Payload := '{"checked":true}';
        BeforeClick := BoxClicks;
        BeforeChange := BoxChanges;
        Check(P.DispatchHostEvent(Ev) = rpdHandled, 'legitimate check change rejected');
        Check(P.DispatchHostEvent(Ev) = rpdHandled, 'idempotent check change rejected');
        Check(Box.Checked and (BoxClicks = BeforeClick + 1) and (BoxChanges = BeforeChange + 1), 'checkbox must keep exactly one native click and change');
      finally
        P.Free
      end;
    end;
  finally
    F.OnShow := nil;
    F.OnHide := nil;
    Box.Free;
    Edit.AutoSize := OldEditAuto;
    Header.AutoSize := OldLabelAuto
  end;
  CheckHoverLifetime;
end;

procedure TProbe.CheckHoverLifetime;
var
  Fm: TProjectionHoverForm;
  P: TLclRuneProjection;
  Ev: TRuneHostEvent;
  Mode: TRuneProjectionMode;
  Old: Integer;
begin
  for Mode := rpmFixed to rpmResponsive do
  begin
    Fm := TProjectionHoverForm.Create(nil);
    P := nil;
    try
      Fm.Field.OnMouseEnter := @CountHover;
      P := TLclRuneProjection.CreateProjection(Fm, 'shared', Mode);
      Ev.ControlId := 'shared/Field';
      Ev.Kind := 'pointer_enter';
      Ev.Payload := '{}';
      Old := HoverCalls;
      Check(P.DispatchHostEvent(Ev) = rpdHandled, 'fresh scoped hover rejected');
      Check((HoverCalls = Old + 1) and (LastHover = Fm.Field), 'fresh scoped hover sender changed');
      Fm.Group.OnMouseEnter := @CountHover;
      try
        Check(P.DispatchHostEvent(Ev) = rpdRejected, 'late incompatible container semantics accepted')
      finally
        Fm.Group.OnMouseEnter := nil
      end;
      Fm.Field.PasswordChar := '*';
      try
        Check(P.DispatchHostEvent(Ev) = rpdRejected, 'late password edit reached owner hover handler')
      finally
        Fm.Field.PasswordChar := #0;
        Fm.Field.EchoMode := emNormal
      end;
      Fm.Field.Parent := Fm;
      Check(P.DispatchHostEvent(Ev) = rpdRejected, 'reparented hover target accepted');
      FreeAndNil(Fm.Field);
      Fm.Field := TEdit.Create(Fm);
      Fm.Field.Name := 'Field';
      Fm.Field.Parent := Fm.Group;
      Fm.Field.OnMouseEnter := @CountHover;
      Check(P.DispatchHostEvent(Ev) = rpdRejected, 'same-name replacement inherited old hover subscription');
      FreeAndNil(Fm);
      Check(P.DispatchHostEvent(Ev) = rpdRejected, 'retired source hover reached fallback');
      Check(HoverCalls = Old + 1, 'a stale hover callback ran');
    finally
      P.Free;
      Fm.Free
    end
  end
end;

procedure TProbe.CheckActionShortcuts;
var
  List, Inert, External: TActionList;
  A, Unused: TAction;
  Outside: TComponent;
  P, Q: TLclRuneProjection;
  Mode: TRuneProjectionMode;
  E: TRuneHostEvent;
  Before: Integer;
  Generation: UInt64;
  Rejected: Boolean;
  D: TRuneProjectionDiagnostic;
  procedure RejectShortcut(const Prop: string);
  var
    Found: Boolean;
    I: Integer;
  begin
    Q := TLclRuneProjection.CreateProjection(F, '', Mode);
    try
      Found := False;
      for I := 0 to Q.DiagnosticCount - 1 do
      begin
        D := Q.Diagnostics[I];
        if (D.Code = 'unsupported-interaction') and (D.SourceClass = 'TAction') and (D.PropertyName = UTF8Decode(Prop)) and (Pos('root/@actionlists/', D.Path) = 1) and
          (Pos('ExportAction', D.MessageText) > 0) then
          Found := True
      end;
      Check(Found, 'missing registered list/action shortcut diagnostic ' + Prop);
      Rejected := False;
      try
        LoadLclForm(H, F, '', Mode)
      except
        on X: ERuneSerializationError do
          Rejected := (Pos('ExportAction', X.Message) > 0) and (Pos(Prop, X.Message) > 0)
      end;
      Check(Rejected and (H.Generation = Generation), 'shortcut reload changed prior document');
      Check(P.DispatchHostEvent(E) = rpdRejected, 'late registered shortcut did not block old native route')
    finally
      Q.Free
    end
  end;

begin
  Outside := TComponent.Create(nil);
  List := TActionList.Create(F);
  Inert := TActionList.Create(Body);
  External := TActionList.Create(Outside);
  P := nil;
  try
    List.Name := 'DocumentActions';
    Inert.Name := 'InactiveList';
    External.Name := 'ExternalList';
    A := TAction.Create(Outside);
    A.Name := 'ExportAction';
    A.ActionList := List;
    A.OnExecute := @Entered;
    Unused := TAction.Create(Inert);
    Unused.ShortCut := Menus.ShortCut(VK_F8, []);
    Unused.SecondaryShortCuts.Add('F9');
    Edit.AutoSize := False;
    Header.AutoSize := False;
    for Mode := rpmFixed to rpmResponsive do
    begin
      A.ShortCut := 0;
      // This ordinary unbound action has never had a secondary list until the test assigns one.
      LoadLclForm(H, F, '', Mode);
      Generation := H.Generation;
      P := TLclRuneProjection.CreateProjection(F, '', Mode);
      try
        Check(P.DiagnosticCount = 0, 'innocent nonvisual/nested action list rejected');
        E.ControlId := 'Apply';
        E.Kind := 'press';
        E.Payload := '{}';
        Before := Presses;
        Check(P.DispatchHostEvent(E) = rpdHandled, 'ordinary non-shortcut action list blocked legitimate button');
        A.ShortCut := Menus.ShortCut(VK_F8, []);
        RejectShortcut('ShortCut');
        A.ShortCut := 0;
        A.SecondaryShortCuts.Add('F9');
        RejectShortcut('SecondaryShortCuts');
        A.SecondaryShortCuts.Clear;
        A.SecondaryShortCuts.Add('');
        Check(P.DispatchHostEvent(E) = rpdHandled, 'empty/zero secondary shortcut blocked an ordinary action');
        A.SecondaryShortCuts.Clear;
        // An external list can become part of the actual form shortcut routing without ownership transfer.
        A.ActionList := External;
        A.ShortCut := Menus.ShortCut(VK_F8, []);
        Check(P.DispatchHostEvent(E) = rpdHandled, 'unregistered external action list blocked');
        // Normal LCL form notification is the registration hook. This verifies
        // actual list membership even when the owner remains another component.
        TClickProbeFormAccess(F).Notification(External, opInsert);
        try
          RejectShortcut('ShortCut')
        finally
          TClickProbeFormAccess(F).Notification(External, opRemove)
        end;
        Check(P.DispatchHostEvent(E) = rpdHandled, 'unregister did not restore old projection');
        A.ShortCut := 0;
        A.ActionList := List;
        H.Press('Apply');
        H.CheckCallbackError;
        Check(Presses = Before + 5, 'previous working document/press route was lost')
      finally
        FreeAndNil(P)
      end;
    end
  finally
    P.Free;
    External.Free;
    Inert.Free;
    List.Free;
    Outside.Free
  end
end;

procedure TProbe.ObserveActionUpdate(A: TBasicAction; var Handled: Boolean);
begin
  Inc(FilterCalls);
  Handled := True
end;

procedure TProbe.CheckLinkedActionUpdates;
var
  L: TActionList;
  A, Unused: TAction;
  Outside: TComponent;
  P, Q: TLclRuneProjection;
  Mode: TRuneProjectionMode;
  E: TRuneHostEvent;
  Before: Integer;
  Generation: UInt64;
  OldApp: TActionEvent;
  procedure RejectUpdate(const Prop, NamedAction: string);
  var
    Found, Refused: Boolean;
    I: Integer;
    D: TRuneProjectionDiagnostic;
  begin
    Q := TLclRuneProjection.CreateProjection(F, '', Mode);
    try
      Found := False;
      for I := 0 to Q.DiagnosticCount - 1 do
      begin
        D := Q.Diagnostics[I];
        if (D.Code = 'unsupported-interaction') and (D.SourceClass = 'TButton') and (D.PropertyName = UTF8Decode(Prop)) and (Pos('root/', D.Path) = 1) and
          (Pos(UTF8Decode(NamedAction), D.MessageText) > 0) then
          Found := True
      end;
      Check(Found, 'missing affected control/action diagnostic ' + Prop);
      Refused := False;
      try
        LoadLclForm(H, F, '', Mode)
      except
        on X: ERuneSerializationError do
          Refused := (Pos('TButton Apply', X.Message) > 0) and (Pos(NamedAction, X.Message) > 0) and (Pos(Prop, X.Message) > 0)
      end;
      Check(Refused and (H.Generation = Generation), 'invalid action-update replacement lost old generation');
      Check(P.DispatchHostEvent(E) = rpdRejected, 'late ' + Prop + ' bypassed native update guard')
    finally
      Q.Free
    end
  end;

begin
  Outside := TComponent.Create(nil);
  OldApp := Application.OnActionUpdate;
  L := TActionList.Create(Outside);
  L.Name := 'ExternalActions';
  A := TAction.Create(Outside);
  A.Name := 'ApplyAction';
  A.Caption := 'Apply';
  A.OnExecute := @ButtonClick;
  A.ActionList := L;
  Unused := TAction.Create(F);
  Unused.Name := 'UnlinkedAction';
  Unused.OnUpdate := @Entered;
  P := nil;
  try
    Edit.AutoSize := False;
    Header.AutoSize := False;
    for Mode := rpmFixed to rpmResponsive do
    begin
      Button.Action := nil;
      Button.OnClick := @ButtonClick;
      Application.OnActionUpdate := @ObserveActionUpdate;
      L.OnUpdate := @ObserveActionUpdate;
      A.OnUpdate := @Entered;
      LoadLclForm(H, F, '', Mode);
      Generation := H.Generation;
      P := TLclRuneProjection.CreateProjection(F, '', Mode);
      E.ControlId := 'Apply';
      E.Kind := 'press';
      E.Payload := '{}';
      Before := Presses;
      Check(P.DiagnosticCount = 0, 'unlinked native actions blocked ordinary form');
      Check(P.DispatchHostEvent(E) = rpdHandled, 'global update hook blocked ordinary unlinked button');
      Application.OnActionUpdate := OldApp;
      L.OnUpdate := nil;
      // Relink the existing snapshot to a previously unlinked dynamic action.
      Button.OnClick := nil;
      Button.Action := A;
      RejectUpdate('Action.OnUpdate', 'ApplyAction');
      A.OnUpdate := nil;
      FreeAndNil(P);
      // A clean ordinary action link remains supported.
      LoadLclForm(H, F, '', Mode);
      Generation := H.Generation;
      P := TLclRuneProjection.CreateProjection(F, '', Mode);
      Check(P.DiagnosticCount = 0, 'ordinary linked action rejected');
      Check(P.DispatchHostEvent(E) = rpdHandled, 'ordinary action execution rejected');
      A.OnUpdate := @Entered;
      RejectUpdate('Action.OnUpdate', 'ApplyAction');
      A.OnUpdate := nil;
      A.ActionList := nil;
      A.OnUpdate := @Entered;
      RejectUpdate('Action.OnUpdate', 'ApplyAction');
      A.OnUpdate := nil;
      A.ActionList := L;
      L.OnUpdate := @ObserveActionUpdate;
      RejectUpdate('Action.ActionList.OnUpdate', 'ExternalActions/ApplyAction');
      L.OnUpdate := nil;
      Application.OnActionUpdate := @ObserveActionUpdate;
      RejectUpdate('Application.OnActionUpdate', 'ApplyAction');
      E.ControlId := 'Draft';
      E.Kind := 'change';
      E.Payload := '{"text":"ordinary edit"}';
      Check(P.DispatchHostEvent(E) = rpdRejected, 'edit bypassed changed sibling action-update policy');
      E.ControlId := 'Apply';
      E.Kind := 'press';
      E.Payload := '{}';
      Application.OnActionUpdate := OldApp;
      E.ControlId := 'Draft';
      E.Kind := 'change';
      E.Payload := '{"text":"ordinary edit"}';
      Check(P.DispatchHostEvent(E) = rpdHandled, 'removing update policy did not restore sibling edit');
      A.Enabled := False;
      A.OnUpdate := @Entered;
      Check(P.DispatchHostEvent(E) = rpdRejected, 'disabled captured action still controls sibling policy');
      A.OnUpdate := nil;
      A.Enabled := True;
      E.ControlId := 'Apply';
      E.Kind := 'press';
      E.Payload := '{}';
      H.Press('Apply');
      H.CheckCallbackError;
      Check(Presses = Before + 3, 'ordinary action or retained prior generation did not execute exactly once');
      Button.Parent := nil;
      A.OnUpdate := @Entered;
      E.ControlId := 'Draft';
      E.Kind := 'change';
      E.Payload := '{"text":"still active"}';
      try
        Check(P.DispatchHostEvent(E) = rpdHandled, 'detached action node incorrectly blocked remaining captured edit')
      finally
        A.OnUpdate := nil;
        Button.Parent := Body
      end;
      FreeAndNil(P);
    end
  finally
    Application.OnActionUpdate := OldApp;
    P.Free;
    Button.Action := nil;
    Button.OnClick := @ButtonClick;
    Unused.Free;
    Outside.Free
  end
end;

procedure TProbe.CheckFrozenDiagnostic;
var
  Sample: TForm;
  B: TButton;
  Snapshot: TLclRuneProjection;
  I: Integer;
  MessageText: string;
begin
  Sample := TForm.CreateNew(nil);
  Snapshot := nil;
  try
    Sample.Name := 'InvalidBlueprint';
    Sample.SetBounds(0, 0, 320, 220);
    for I := 0 to 5 do
    begin
      B := TButton.Create(Sample);
      B.Name := 'Authored' + IntToStr(I);
      B.Parent := Sample;
      B.Caption := 'PRIVATE &Run';
      B.SetBounds(0, I * 30, 120, 28);
    end;
    Snapshot := TLclRuneProjection.CreateProjection(Sample);
    Check(Snapshot.DiagnosticCount = 6, 'expected six independent caption diagnostics');
    B.Name := 'UnrelatedReplacement';
    FreeAndNil(Sample);
    MessageText := '';
    try
      Snapshot.ToJson
    except
      on E: ERuneSerializationError do
        MessageText := E.Message
    end;
    Check((Pos('6 diagnostics', MessageText) > 0) and (Pos('TButton Authored0', MessageText) > 0) and (Pos('TButton Authored3', MessageText) > 0) and (Pos('Authored4', MessageText) = 0) and
      (Pos('property Caption', MessageText) > 0) and (Pos('+2 more', MessageText) > 0), 'bounded diagnostics lost snapshot identity after source destruction: ' + MessageText);
    Check((Pos('PRIVATE', MessageText) = 0) and (Pos('UnrelatedReplacement', MessageText) = 0), 'diagnostics exposed field values or read source after destruction');
  finally
    Snapshot.Free;
    Sample.Free
  end;
end;

procedure TProbe.CheckReplacement;
var
  Q: TLclRuneProjection;
  Temp: TPanel;
  Ev: TRuneHostEvent;
  Before, I: Integer;
begin
  Q := TLclRuneProjection.CreateProjection(F);
  try
    Ev.ControlId := 'Apply';
    Ev.Kind := 'press';
    Ev.Payload := '{}';
    Check(Q.DispatchHostEvent(Ev) = rpdHandled, 'control missing before reparent');
    Before := -1;
    for I := 0 to Body.ControlCount - 1 do
      if Body.Controls[I] = Button then
        Before := I;
    Check(Before >= 0, 'missing initial index');
    Temp := TPanel.Create(F);
    Temp.Name := 'Replacement';
    Temp.Parent := F;
    Temp.Caption := '';
    Temp.BevelOuter := bvNone;
    // Same ordinal inside the same ordinal branch; same source/component names after the old parent is freed.
    Edit.Parent := Temp;
    Header.Parent := Temp;
    Button.Parent := Temp;
    Body.Free;
    Body := Temp;
    Body.Name := 'Body';
    Check((F.Controls[0] = Temp) and (Before < Temp.ControlCount) and (Temp.Controls[Before] = Button), 'fixture did not recreate the original path');
    Check(Q.DispatchHostEvent(Ev) = rpdRejected, 'a live child was rebound through a different parent at its original path');
    Check(Presses = 2, 'retired producer reached the author handler');
  finally
    Q.Free
  end;
  Q := TLclRuneProjection.CreateProjection(F);
  try
    Check(Q.DispatchHostEvent(Ev) = rpdHandled, 'explicitly rebuilt projection did not reconnect the new parent');
  finally
    Q.Free
  end;
end;

procedure TProbe.Cases;
var
  P: TLclRuneProjection;
  Menu: TMainMenu;
  Popup: TPopupMenu;
  Tab: TTabOrder;
  W: TPanel;
  OldTab: TTabOrder;
  Json: UnicodeString;
  Data: TJSONData;
begin
  P := TLclRuneProjection.CreateProjection(F);
  try
    Check(P.DiagnosticCount = 0, 'normal GTK defaults rejected')
  finally
    P.Free
  end;
  F.KeyPreview := True;
  P := TLclRuneProjection.CreateProjection(F);
  try
    Check(P.DiagnosticCount = 0, 'inert KeyPreview rejected with no callback')
  finally
    P.Free
  end;
  F.OnKeyDown := @PhysicalKey;
  ExpectReject('OnKeyDown');
  F.OnKeyDown := nil;
  F.KeyPreview := False;
  Edit.OnKeyUp := @PhysicalKey;
  ExpectReject('OnKeyUp');
  Edit.OnKeyUp := nil;
  Edit.OnKeyPress := @KeyFilter;
  ExpectReject('OnKeyPress');
  Edit.OnKeyPress := nil;
  Edit.OnUTF8KeyPress := @WideFilter;
  ExpectReject('OnUTF8KeyPress');
  Edit.OnUTF8KeyPress := nil;
  Edit.OnEditingDone := @Entered;
  ExpectReject('OnEditingDone');
  Edit.OnEditingDone := nil;
  Edit.OnExit := @Entered;
  ExpectReject('OnExit');
  Edit.OnExit := nil;
  Body.OnEnter := @Entered;
  ExpectReject('OnEnter');
  Body.OnEnter := nil;
  F.OnClose := @CloseBody;
  ExpectReject('OnClose');
  F.OnClose := nil;
  F.OnShortCut := @Shortcut;
  ExpectReject('OnShortcut');
  F.OnShortCut := nil;
  Body.OnContextPopup := @Context;
  ExpectReject('OnContextPopup');
  Body.OnContextPopup := nil;
  Header.FocusControl := Edit;
  ExpectReject('FocusControl');
  Header.FocusControl := nil;
  Button.Caption := 'SECRET &Save';
  P := TLclRuneProjection.CreateProjection(F);
  try
    try
      P.ToJson;
      Check(False, 'mnemonic was silently dropped')
    except
      on E: ERuneSerializationError do
        Check((Pos('Apply', E.Message) > 0) and (Pos('Caption', E.Message) > 0) and (Pos('SECRET', E.Message) = 0), 'unsafe or ambiguous caption diagnostic')
    end;
  finally
    P.Free
  end;
  Button.Caption := 'Save && send';
  Header.ShowAccelChar := True;
  Header.Caption := '&Field';
  ExpectReject('Caption');
  Header.ShowAccelChar := False;
  Header.Caption := 'A && B';
  Edit.Text := 'Original';
  Json := SerializeLclFormToRuneJson(F);
  Data := GetJSON(UTF8Encode(Json));
  try
    Check(Pos('Save & send', Data.AsJSON) > 0, 'escaped command ampersand was not rendered literally');
    Check(Pos('A && B', Data.AsJSON) > 0, 'ShowAccelChar=False lost literal markers');
  finally
    Data.Free
  end;
  Header.Caption := 'Heading';
  Button.Caption := 'Apply';
  Menu := TMainMenu.Create(F);
  F.Menu := nil;
  P := TLclRuneProjection.CreateProjection(F);
  try
    Check(P.DiagnosticCount = 0, 'unattached main menu was rejected')
  finally
    P.Free
  end;
  F.Menu := Menu;
  ExpectReject('Menu');
  F.Menu := nil;
  Menu.Free;
  Popup := TPopupMenu.Create(F);
  P := TLclRuneProjection.CreateProjection(F);
  try
    Check(P.DiagnosticCount = 0, 'unattached popup menu was rejected')
  finally
    P.Free
  end;
  Body.PopupMenu := Popup;
  ExpectReject('PopupMenu');
  Body.PopupMenu := nil;
  Popup.Free;
  Edit.TabStop := False;
  ExpectReject('TabStop');
  Edit.TabStop := True;
  Body.TabStop := True;
  ExpectReject('TabStop');
  Body.TabStop := False;
  Edit.TabOrder := 0;
  Button.TabOrder := 1;
  Tab := Button.TabOrder;
  Button.TabOrder := 0;
  ExpectReject('TabOrder');
  Button.TabOrder := Tab;
  W := TPanel.Create(F);
  W.Parent := Body;
  W.Caption := '';
  W.BevelOuter := bvNone;
  Edit.TabOrder := 0;
  Button.TabOrder := 1;
  OldTab := W.TabOrder;
  W.TabOrder := 0;
  Check(Edit.TabOrder < Button.TabOrder, 'test did not restore native interactive order');
  P := TLclRuneProjection.CreateProjection(F);
  try
    if P.DiagnosticCount <> 0 then
      P.ToJson;
    Check(P.DiagnosticCount = 0, 'focus-neutral empty panel caused spurious TabOrder rejection')
  finally
    P.Free
  end;
  W.TabOrder := OldTab;
  W.Free;
  F.ActiveControl := Button;
  ExpectReject('ActiveControl');
  F.ActiveControl := nil;
  CheckAtomic;
  CheckReplacement;
  CheckFrozenDiagnostic;
  NativeAmpersandOracle;
  CheckClickContracts;
  CheckActionShortcuts;
  CheckLinkedActionUpdates;
  Check(FilterCalls = 0, 'projection invoked an unsupported native callback');
  Writeln('PASS ', Checks, ' LCL projection interaction assertions');
end;

procedure TProbe.SaveProbeState;
var
  J: TJSONObject;
  Stream: TFileStream;
  S: string;
begin
  J := TJSONObject.Create(['source', Queries, 'owner', OwnerVotes, 'form_alive', F <> nil, 'form_visible', (F <> nil) and F.Visible, 'close_body_calls', FilterCalls]);
  try
    S := J.AsJSON
  finally
    J.Free
  end;
  Stream := TFileStream.Create(Dir + 'state.tmp', fmCreate);
  try
    Stream.WriteBuffer(S[1], Length(S))
  finally
    Stream.Free
  end;
  if not RenameFile(Dir + 'state.tmp', Dir + 'state.json') then
    RaiseLastOSError;
end;

procedure TProbe.SourceVote(Sender: TObject; var CanClose: Boolean);
begin
  Inc(Queries);
  if Scenario = 2 then
  begin
    CanClose := True;
    FreeAndNil(F)
  end
  else
    CanClose := Queries <> 1;
  SaveProbeState
end;

procedure TProbe.OwnerVote(Sender: TObject; var CanClose: Boolean);
begin
  Inc(OwnerVotes);
  case Scenario of
    0:
      CanClose := OwnerVotes <> 2;
    1:
      CanClose := OwnerVotes > 1;
    2:
      CanClose := True;
  end;
  SaveProbeState
end;

procedure TProbe.CloseScenario(Id: Integer);
var
  S: TFileStream;
begin
  Scenario := Id;
  Dir := IncludeTrailingPathDelimiter(ExpandFileName(ParamStr(2)));
  ForceDirectories(Dir);
  F.OnCloseQuery := @SourceVote;
  H.OnCloseQuery := @OwnerVote;
  LoadLclForm(H, F);
  if Scenario = 1 then
    FreeAndNil(F);
  SaveProbeState;
  if (ParamCount = 4) and (ParamStr(3) = '--trace') then
  begin
    Trace := ExpandFileName(ParamStr(4));
    S := TFileStream.Create(Trace, fmCreate);
    S.Free
  end;
  H.RunStandalone('LCL projection close policy', 400, 160);
  H.CheckCallbackError;
  SaveProbeState;
  case Scenario of
    0:
      Check((Queries = 3) and (OwnerVotes = 3) and (F <> nil) and not F.Visible, 'unexpected standalone close or source destruction');
    1:
      Check((Queries = 0) and (OwnerVotes = 2) and (F = nil), 'a retired blueprint stalled or overrode the remaining application policy');
    2:
      Check((Queries = 1) and (OwnerVotes = 2) and (F = nil), 'mid-query disposal accepted the same transition or permanently locked window');
  end;
end;

var
  P: TProbe;
  Scope: TFPUExceptionMask;

begin
  try
    Scope := EnterRuneFpcFloatScope;
    try
      if Copy(ParamStr(1), 1, 8) = '--hover-' then
        Application.Scaled := True;
      Application.Initialize;
      Application.ShowMainForm := False;
      if Copy(ParamStr(1), 1, 9) = '--update-' then
      begin
        if (ParamCount <> 4) or (ParamStr(3) <> '--trace') then
          raise Exception.Create('Expected --update-MODE DIR --trace FILE');
        RunUpdateFixture(ParamStr(1), ParamStr(4));
      end
      else if Copy(ParamStr(1), 1, 9) = '--action-' then
      begin
        if (ParamCount <> 4) or (ParamStr(3) <> '--trace') then
          raise Exception.Create('Expected --action-MODE DIR --trace FILE');
        RunShortcutFixture(ParamStr(1), ParamStr(4));
      end
      else if Copy(ParamStr(1), 1, 8) = '--hover-' then
      begin
        if (ParamCount <> 4) or (ParamStr(3) <> '--trace') then
          raise Exception.Create('Expected --hover-MODE DIR --trace FILE');
        RunHoverFixture(ParamStr(1), ParamStr(4));
      end
      else
      begin
        P := TProbe.Create(nil);
        try
          if ParamStr(1) = '--self-test' then
            P.Cases
          else if ParamStr(1) = '--close' then
            P.CloseScenario(0)
          else if ParamStr(1) = '--retired-close' then
            P.CloseScenario(1)
          else if ParamStr(1) = '--dispose-during-close' then
            P.CloseScenario(2)
          else
            raise Exception.Create('Use --self-test, --close-mode DIR or --hover-native|--hover-fixed|--hover-responsive DIR --trace FILE');
        finally
          P.Free
        end
      end;
    finally
      LeaveRuneFpcFloatScope(Scope)
    end;
  except
    on E: Exception do
    begin
      Writeln(StdErr, E.ClassName, ': ', E.Message);
      DumpExceptionBackTrace(StdErr);
      ExitCode := 1
    end
  end;

end.