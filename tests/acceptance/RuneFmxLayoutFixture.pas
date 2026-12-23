// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneFmxLayoutFixture;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

procedure TestRuneResponsiveSerializer;
procedure WriteRuneFmxLayoutOracle(const AFileName: string);

implementation

uses
  System.SysUtils, System.Types, System.UITypes, System.Math, System.JSON, System.IOUtils, System.Classes,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Layouts,
  FmxToRuneJson, RuneBridge;

const
  RefWidth = 940;
  RefHeight = 580;
  WideWidth = 1100;
  WideHeight = 690;
  NarrowWidth = 650;
  NarrowHeight = 440;
  AnchorBoth: TAnchors = [TAnchorKind.akLeft, TAnchorKind.akTop,
    TAnchorKind.akRight, TAnchorKind.akBottom];
  Names: array[TAlignLayout] of string = (
    'none', 'top', 'left', 'right', 'bottom', 'most_top', 'most_bottom',
    'most_left', 'most_right', 'client', 'contents', 'center', 'vert_center',
    'horz_center', 'horizontal', 'vertical', 'scale', 'fit', 'fit_left', 'fit_right');

type
  TOracleForm = class(TForm)
  public
    procedure SetViewport(W, H: Integer);
  end;

  // A deterministic replacement for a style resource whose dimensions can
  // vary across installed themes. FMX still performs its real FixedSizeAdjust.
  TFixedLayout = class(TLayout)
  protected
    function GetAdjustType: TAdjustType; override;
    function GetAdjustSizeValue: TSizeF; override;
  end;

procedure Require(OK: Boolean; const Msg: string);
begin
  if not OK then raise Exception.Create(Msg);
end;

function TFixedLayout.GetAdjustType: TAdjustType;
begin
  Result := TAdjustType.FixedSize;
end;

function TFixedLayout.GetAdjustSizeValue: TSizeF;
begin
  Result := TSizeF.Create(137, 21);
end;

procedure TOracleForm.SetViewport(W, H: Integer);
begin
  // On Win64 a hidden form can have a real FMX canvas with no visible window.
  // Assign client sizes only after allocating its handle.
  HandleNeeded;
  ClientWidth := W;
  ClientHeight := H;
  Realign;
  Require((not Visible) and (ClientWidth = W) and (ClientHeight = H),
    'FMX client size did not resolve on the hidden reference form');
end;

function NewLayout(AOwner: TComponent; AParent: TFmxObject; const AName: string;
  X, Y, W, H: Single; Mode: TAlignLayout = TAlignLayout.None): TLayout;
begin
  Result := TLayout.Create(AOwner);
  Result.Name := AName;
  Result.SetBounds(X, Y, W, H);
  Result.Parent := AParent;
  Result.Align := Mode;
end;

function BuildOracle: TOracleForm;
var
  Stage, Client, P, C: TLayout;
  Fixed: TFixedLayout;
  Grid: TGridLayout;
  Mode: TAlignLayout;
  I: Integer;
begin
  Result := TOracleForm.CreateNew(nil);
  try
    Result.Name := 'OracleForm';
    Result.SetViewport(RefWidth, RefHeight);
    Result.Padding.Rect := TRectF.Create(17, 9, 23, 13);
    NewLayout(Result, Result, 'OuterTop', 0, 0, 100, 19, TAlignLayout.MostTop);
    C := NewLayout(Result, Result, 'OuterBottom', 0, 500, 100, 25, TAlignLayout.MostBottom);
    C.Margins.Rect := TRectF.Create(2, 1, 8, 3);
    NewLayout(Result, Result, 'OuterLeft', 0, 0, 81, 80, TAlignLayout.MostLeft);
    NewLayout(Result, Result, 'OuterRight', 880, 0, 32, 90, TAlignLayout.MostRight);
    C := NewLayout(Result, Result, 'ExtraDock', 4, 20, 200, 21, TAlignLayout.Top);
    C.Margins.Rect := TRectF.Create(7, 4, 11, 6);
    NewLayout(Result, Result, 'InnerTop', 0, 71, 220, 32, TAlignLayout.Top);
    NewLayout(Result, Result, 'InnerLeft', 5, 0, 44, 80, TAlignLayout.Left);
    NewLayout(Result, Result, 'InnerRight', 850, 0, 27, 90, TAlignLayout.Right);
    Client := NewLayout(Result, Result, 'Remaining', 0, 0, 420, 300, TAlignLayout.Client);
    Client.Margins.Rect := TRectF.Create(7, 3, 10, 5);
    Client.Padding.Rect := TRectF.Create(5, 11, 19, 17);

    C := NewLayout(Result, Client, 'DistanceToFarEdges', 175, 70, 38, 22);
    C.Anchors := [TAnchorKind.akRight, TAnchorKind.akBottom];
    C := NewLayout(Result, Client, 'TwoEdgeStretch', 24, 20, 280, 28);
    C.Anchors := AnchorBoth;
    C := NewLayout(Result, Client, 'ProportionalCenter', 150, 100, 65, 16);
    C.Anchors := [];
    NewLayout(Result, Client, '', 3, 3, 2, 2); // Anonymous ID survives resize.

    Stage := NewLayout(Result, Client, 'ModeFixtures', 10, 10, 330, 260);
    Stage.Anchors := AnchorBoth;
    for Mode := Low(TAlignLayout) to High(TAlignLayout) do
    begin
      I := Ord(Mode);
      // One independent host per mode, each with a genuine remaining client
      // rectangle, so the oracle doesn't compare overlapping peers by chance.
      P := NewLayout(Result, Stage, 'ModeHost' + IntToStr(I), 4, 9, 300, 240);
      P.Anchors := AnchorBoth;
      P.Padding.Rect := TRectF.Create(5, 7, 14, 11);
      NewLayout(Result, P, 'PrefillTop' + IntToStr(I), 0, 7, 60, 16, TAlignLayout.MostTop);
      NewLayout(Result, P, 'PrefillRight' + IntToStr(I), 260, 0, 16, 40, TAlignLayout.MostRight);
      C := NewLayout(Result, P, 'Mode' + IntToStr(I), 15, 44, 75, 29);
      C.Margins.Rect := TRectF.Create(3, 4, 6, 8);
      C.Align := Mode;
    end;

    P := NewLayout(Result, Client, 'FixedHost', 15, 34, 300, 240);
    P.Anchors := AnchorBoth;
    Fixed := TFixedLayout.Create(Result);
    Fixed.Name := 'FixedStyle';
    Fixed.SetBounds(18, 19, 137, 21);
    Fixed.Parent := P;
    Fixed.Align := TAlignLayout.Client;

    Grid := TGridLayout.Create(Result);
    Grid.Name := 'CustomGrid';
    Grid.SetBounds(11, 13, 400, 200);
    Grid.Parent := Client;
    Grid.Anchors := AnchorBoth;
    NewLayout(Result, Grid, 'Cell', 0, 0, 20, 20);
    NewLayout(Result, Grid, 'CellTwo', 0, 0, 20, 20);

    Result.SetViewport(RefWidth, RefHeight);
  except
    Result.Free;
    raise;
  end;
end;

function Snapshot(F: TOracleForm; AResponsive: Boolean): TJSONObject;
var V: TJSONValue;
begin
  V := TJSONObject.ParseJSONValue(SerializeFormToRuneJson(F, AResponsive), True, True);
  if V is TJSONObject then Exit(TJSONObject(V));
  V.Free;
  raise Exception.Create('Invalid FMX snapshot');
end;

function FindNode(Root: TJSONObject; const Id: string): TJSONObject;
var
  A: TJSONArray;
  E: TJSONValue;
begin
  Result := nil;
  if Root.GetValue<string>('name', '') = Id then Exit(Root);
  if Root.TryGetValue<TJSONArray>('children', A) then
    for E in A do
      if E is TJSONObject then
      begin
        Result := FindNode(TJSONObject(E), Id);
        if Result <> nil then Exit;
      end;
end;

function Node(Root: TJSONObject; const Id: string): TJSONObject;
begin
  Result := FindNode(Root, Id);
  Require(Result <> nil, 'Missing snapshot node ' + Id);
end;

function Number(O: TJSONObject; const Key: string): Double;
var V: TJSONValue;
begin
  V := O.Values[Key];
  Require(V is TJSONNumber, 'Missing numeric field ' + Key);
  Result := TJSONNumber(V).AsDouble;
end;

function Flag(O: TJSONObject; const Key: string): Boolean;
var V: TJSONValue;
begin
  V := O.Values[Key];
  Require(V is TJSONBool, 'Missing Boolean field ' + Key);
  Result := TJSONBool(V).AsBoolean;
end;

procedure Near(Expected, Actual: Double; const What: string);
begin
  Require(SameValue(Expected, Actual, 0.02),
    Format('%s: expected %g, got %g', [What, Expected, Actual]));
end;

procedure TestRuneResponsiveSerializer;
var
  F: TOracleForm;
  R, L, W, Fxd, C, A: TJSONObject;
  Mode: TAlignLayout;
  Id, FixedName: string;
  Host: PRuneHost;
  Raw: UTF8String;
begin
  F := BuildOracle;
  try
    R := Snapshot(F, True);
    try
      L := Snapshot(F, False);
      try
        Require(Flag(R, 'fmx_layout') and (L.Values['fmx_layout'] = nil),
          'Legacy and responsive roots are not distinguishable');
        Near(RefWidth, Number(R, 'w'), 'reference width');
        Near(RefHeight, Number(R, 'h'), 'reference height');
        Near(17, Number(R.Values['padding'] as TJSONObject, 'left'), 'form padding');
        Near(11, Number(Node(R, 'ExtraDock').Values['margins'] as TJSONObject, 'right'),
          'designer margin must be preserved');
        for Mode := Low(TAlignLayout) to High(TAlignLayout) do
        begin
          Id := 'Mode' + IntToStr(Ord(Mode));
          C := Node(R, Id);
          Require(C.GetValue<string>('align') = Names[Mode], 'Missing mode ' + Names[Mode]);
          case Mode of
            TAlignLayout.Top, TAlignLayout.Left, TAlignLayout.Right, TAlignLayout.Bottom:
              FixedName := Names[Mode];
            TAlignLayout.Client, TAlignLayout.Contents: FixedName := 'client';
          else FixedName := 'none';
          end;
          Require(Node(L, Id).GetValue<string>('align') = FixedName,
            'Legacy layout changed for mode ' + Names[Mode]);
          Near(Number(Node(L, Id), 'x'), Number(C, 'x'), 'reference x ' + Id);
          Near(Number(Node(L, Id), 'w'), Number(C, 'w'), 'reference width ' + Id);
        end;
        A := Node(R, 'DistanceToFarEdges').Values['anchors'] as TJSONObject;
        Require(not Flag(A, 'left') and not Flag(A, 'top') and Flag(A, 'right') and Flag(A, 'bottom'),
          'Far-only anchors lost real authored flags');
        Require((FindNode(R, '@/8/3') <> nil) and (FindRuneControl(F, '@/8/3') <> nil),
          'Stable anonymous control ID missing from logical FMX tree');
        A := Node(R, 'ProportionalCenter').Values['anchors'] as TJSONObject;
        Require(not (Flag(A, 'left') or Flag(A, 'top') or Flag(A, 'right') or Flag(A, 'bottom')),
          'An explicit empty anchor set was defaulted');
        Require(Node(R, 'CustomGrid').GetValue<string>('layout_children') = 'fixed',
          'Custom grid children must not be interpreted by generic layout');
        Require(Node(R, 'Remaining').Values['layout_children'] = nil,
          'Ordinary controls incorrectly freeze descendants');
        Fxd := Node(R, 'FixedStyle').Values['layout_adjust'] as TJSONObject;
        Near(137, Number(Fxd, 'width'), 'fixed style width');
        Near(21, Number(Fxd, 'height'), 'fixed style height');
        Require(Node(L, 'FixedStyle').Values['layout_adjust'] = nil,
          'Legacy snapshot unexpectedly got fixed-style metadata');

        Host := rune_host_create(nil, nil);
        Require(Host <> nil, 'Failed to create Rune test host');
        try
          Raw := UTF8String(R.ToJSON);
          CheckRune('load complete FMX adaptive fixture', rune_bridge_load_tree(Host, PAnsiChar(Raw)));
        finally
          rune_host_destroy(Host);
        end;
      finally
        L.Free;
      end;

      F.SetViewport(WideWidth, WideHeight);
      W := Snapshot(F, True);
      try
        Near(WideWidth - RefWidth, Number(Node(W, 'DistanceToFarEdges'), 'x') -
          Number(Node(R, 'DistanceToFarEdges'), 'x'), 'native FMX right anchor moved');
        Near(WideHeight - RefHeight, Number(Node(W, 'DistanceToFarEdges'), 'y') -
          Number(Node(R, 'DistanceToFarEdges'), 'y'), 'native FMX bottom anchor moved');
        Near(WideWidth - RefWidth, Number(Node(W, 'TwoEdgeStretch'), 'w') -
          Number(Node(R, 'TwoEdgeStretch'), 'w'), 'native FMX both anchors stretched');
        Near((Number(Node(R, 'ProportionalCenter'), 'x') + 32.5) *
          Number(Node(W, 'Remaining'), 'w') / Number(Node(R, 'Remaining'), 'w') - 32.5,
          Number(Node(W, 'ProportionalCenter'), 'x'), 'native FMX no-edge center ratio');
        Require(FindNode(W, '@/8/3') <> nil, 'Resize changed an anonymous ID');
        Near(137, Number(Node(W, 'FixedStyle'), 'w'), 'native FMX fixed style width');
      finally
        W.Free;
      end;
    finally
      R.Free;
    end;
  finally
    F.Free;
  end;
end;

procedure WriteRuneFmxLayoutOracle(const AFileName: string);
var
  Report: TJSONObject;
  Cases: TJSONArray;
  F: TOracleForm;

  procedure AddCase(const Name: string; W, H: Integer; HideExtraDock: Boolean = False);
  var Entry: TJSONObject;
  begin
    F := BuildOracle;
    try
      if HideExtraDock then FindRuneControl(F, 'ExtraDock').Visible := False;
      F.SetViewport(W, H);
      Entry := TJSONObject.Create;
      Cases.AddElement(Entry);
      Entry.AddPair('name', Name);
      Entry.AddPair('hide_extra_dock', TJSONBool.Create(HideExtraDock));
      Entry.AddPair('fmx', Snapshot(F, True));
    finally
      F.Free;
    end;
  end;

begin
  Report := TJSONObject.Create;
  try
    F := BuildOracle;
    try
      Report.AddPair('reference', Snapshot(F, True));
    finally
      F.Free;
    end;
    Cases := TJSONArray.Create;
    Report.AddPair('cases', Cases);
    AddCase('wide', WideWidth, WideHeight);
    AddCase('medium', 780, 510);
    AddCase('narrow', NarrowWidth, NarrowHeight);
    AddCase('hide-dock-reference-size', RefWidth, RefHeight, True);
    AddCase('hide-dock-narrow', NarrowWidth, NarrowHeight, True);
    TFile.WriteAllText(AFileName, Report.ToJSON, TEncoding.UTF8);
  finally
    Report.Free;
  end;
end;

end.
