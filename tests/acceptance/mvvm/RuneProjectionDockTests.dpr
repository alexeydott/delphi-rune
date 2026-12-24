// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionDockTests;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC}
  Interfaces, Forms, StdCtrls, ExtCtrls, Controls, Classes, SysUtils, LclToRuneJson,
{$ELSE}
  System.SysUtils, System.Classes, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Controls, VclToRuneJson,
{$ENDIF}
  RuneProjection, RuneHostController, RuneErrors, RuneBridge;

var
  Checks: Integer;

procedure Need(B: Boolean; const M: UnicodeString);
begin
  Inc(Checks);
  if not B then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(M){$ELSE}M{$ENDIF})
end;

type
  TFixture = class(TComponent)
  public
    Form: TForm;
    TopBand, BottomBand, LeftBand, RightBand, Body: TPanel;
    Draft, Other: TEdit;
    TopAction, BodyAction: TButton;
    Doc: TRuneHostController;
    Calls, ExactCalls: Integer;
    ToggleOnAction: Boolean;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Action(Sender: TObject);
    procedure Exact(Sender: TObject; const Event: TRuneHostEvent);
    procedure Load(InitiallyHidden: Boolean);
    procedure Input;
    function CanPress(const Id: UnicodeString): Boolean;
  end;

constructor TFixture.Create(AOwner: TComponent);
  function Panel(const Id: UnicodeString; X, Y, W, H: Integer; Align: TAlign): TPanel;
  begin
    Result := TPanel.Create(Form);
    Result.Parent := Form;
    Result.Name := {$IFDEF FPC}UTF8Encode(Id){$ELSE}Id{$ENDIF};
    Result.Caption := '';
    Result.BevelOuter := bvNone;
    Result.BevelInner := bvNone;
{$IFNDEF FPC}Result.ShowCaption := False; {$ENDIF}
    Result.AutoSize := False;
    Result.SetBounds(X, Y, W, H);
    Result.Align := Align;
  end;
  function Button(P: TPanel; const Id: UnicodeString): TButton;
  begin
    Result := TButton.Create(Form);
    Result.Parent := P;
    Result.Name := {$IFDEF FPC}UTF8Encode(Id){$ELSE}Id{$ENDIF};
    Result.Caption := 'Press';
    Result.SetBounds(8, 8, 80, 24);
    Result.OnClick := Action
  end;
  function Edit(const Id: UnicodeString; X, Y, W, H: Integer; A: TAnchors): TEdit;
  begin
    Result := TEdit.Create(Form);
    Result.Parent := Body;
    Result.Name := {$IFDEF FPC}UTF8Encode(Id){$ELSE}Id{$ENDIF};
    Result.AutoSize := False;
    Result.SetBounds(X, Y, W, H);
    Result.Anchors := A;
    Result.Text := 'draft'
  end;

begin
  inherited Create(AOwner);
  Doc := TRuneHostController.Create(nil);
  Form := TForm.CreateNew(nil);
  Form.Name := 'Root';
  Form.AutoScroll := False;
  Form.ClientWidth := 500;
  Form.ClientHeight := 360;
  TopBand := Panel('TopBand', 0, 0, 500, 48, alTop);
  BottomBand := Panel('BottomBand', 0, 324, 500, 36, alBottom);
  LeftBand := Panel('LeftBand', 0, 48, 72, 276, alLeft);
  RightBand := Panel('RightBand', 440, 48, 60, 276, alRight);
  Body := Panel('Body', 72, 48, 368, 276, alClient);
  TopAction := Button(TopBand, 'TopAction');
  BodyAction := Button(Body, 'BodyAction');
  Draft := Edit('Draft', 10, 50, 220, 26, [akLeft, akRight, akTop]);
  Other := Edit('Other', 180, 210, 130, 26, [akRight, akBottom]);
end;

destructor TFixture.Destroy;
begin
  Doc.Free;
  Form.Free;
  inherited
end;

procedure TFixture.Action(Sender: TObject);
begin
  Inc(Calls);
  if ToggleOnAction then
    TopBand.Visible := not TopBand.Visible
end;

procedure TFixture.Exact(Sender: TObject; const Event: TRuneHostEvent);
begin
  Inc(ExactCalls)
end;

procedure TFixture.Load(InitiallyHidden: Boolean);
begin
  TopBand.Visible := not InitiallyHidden;
{$IFDEF FPC}
  LoadLclForm(Doc, Form, '', rpmResponsive, psAfterSourceEvent);
{$ELSE}
  PrepareVclProjectionLayout(Form);
  LoadVclForm(Doc, Form, '', rpmResponsive, psAfterSourceEvent);
{$ENDIF}
end;

procedure TFixture.Input;
var
  Lease: TRuneHostLease;
  Host: PRuneHost;
begin
  Host := Doc.BeginAttach(Lease);
  try
    CheckRune('test input', rune_bridge_edit_input(Host, 'Draft', 'accepted draft', 3));
    Doc.CheckCallbackError
  finally
    Doc.EndAttach(Lease)
  end
end;

function TFixture.CanPress(const Id: UnicodeString): Boolean;
begin
  try
    Doc.Press(Id);
    Result := True
  except
    on E: ERuneBridgeError do
      Result := False
  end
end;

procedure Run(InitiallyHidden: Boolean);
var
  F: TFixture;
  G: UInt64;
  EditSnap: UnicodeString;
  I, OldY: Integer;
  Rejected: Boolean;
  Before: Integer;
begin
  F := TFixture.Create(nil);
  try
    F.Load(InitiallyHidden);
    G := F.Doc.Generation;
    F.Input;
    EditSnap := F.Doc.ReadEditJson('Draft');
    Need(Pos('"text":"accepted draft"', EditSnap) > 0, 'source edit accepted');
    Need(F.CanPress('TopAction') = not InitiallyHidden, 'initial top eligibility');
    // Real native source visibility, both independent dock axes and nested anchors.
    for I := 1 to 3 do
    begin
      F.TopBand.Visible := False;
      F.RightBand.Visible := False;
      F.Doc.RefreshProjection;
      Need(not F.CanPress('TopAction'), 'hidden top child is ineligible');
      Need(F.CanPress('BodyAction'), 'client child remains usable');
      Need(F.Doc.Generation = G, 'hide preserves generation');
      Need(F.Doc.ReadEditJson('Draft') = EditSnap, 'hide preserves edit text/revision/caret');
      F.TopBand.Visible := True;
      F.RightBand.Visible := True;
      F.Doc.RefreshProjection;
      Need(F.CanPress('TopAction'), 'shown child is eligible again');
      Need(F.Doc.Generation = G, 'show preserves generation');
      Need(F.Doc.ReadEditJson('Draft') = EditSnap, 'show preserves edit text/revision/caret')
    end;
    F.BottomBand.Visible := False;
    F.LeftBand.Visible := False;
    F.Doc.RefreshProjection;
    Need(F.CanPress('BodyAction'), 'bottom/left hide still permits client action');
    F.BottomBand.Visible := True;
    F.LeftBand.Visible := True;
    F.Doc.RefreshProjection;
    Need(F.Doc.Generation = G, 'opposite dock sides preserve generation');
    F.ToggleOnAction := True;
    F.Doc.Press('BodyAction');
    Need(not F.CanPress('TopAction'), 'auto refresh applies authored dock visibility');
    F.Doc.Press('BodyAction');
    F.ToggleOnAction := False;
    Need(F.CanPress('TopAction'), 'auto refresh restores authored dock visibility');
    Need(F.Doc.Generation = G, 'auto refresh preserves generation');
    // Deliberately drift an unrelated authored rectangle while changing visibility.
    // A known explicit native route exposes the still-visible old model even when
    // the source control can no longer receive an authored click.
    F.Doc.RegisterHandler('TopAction', 'press', F.Exact);
    Before := F.ExactCalls;
    F.TopBand.Visible := False;
    OldY := F.Draft.Top;
    F.Draft.Top := OldY + 5;
    Rejected := False;
    try
      F.Doc.RefreshProjection
    except
      on E: ERuneSerializationError do
        Rejected := True
    end;
    Need(Rejected, 'visibility cannot authorize arbitrary geometry drift');
    Need(F.CanPress('TopAction') and (F.ExactCalls = Before + 1), 'invalid late geometry sent no visibility update');
    Need((F.Doc.Generation = G) and (F.Doc.ReadEditJson('Draft') = EditSnap), 'invalid geometry preserves generation and edit');
    F.Draft.Top := OldY;
    F.Doc.RefreshProjection;
    Need(not F.CanPress('TopAction'), 'corrected source refreshes without reload');
    F.TopBand.Visible := True;
    F.Doc.RefreshProjection;
    Before := F.ExactCalls;
    Need(F.CanPress('TopAction') and (F.ExactCalls = Before + 1), 'existing exact handler survives hide/show');
    Need(F.Doc.ReadEditJson('Draft') = EditSnap, 'recovery preserves edit receipt');
    // Visibility must not leak past late protected-input rejection.
    F.TopBand.Visible := False;
    F.Other.PasswordChar := '*';
    Rejected := False;
    Before := F.ExactCalls;
    try
      F.Doc.RefreshProjection
    except
      on ERuneSerializationError do
        Rejected := True
    end;
    Need(Rejected, 'protected sibling preflight refuses dock batch');
    Need(F.CanPress('TopAction') and (F.ExactCalls = Before + 1), 'protected sibling sent no visibility update');
    F.Other.PasswordChar := #0;
    F.Doc.RefreshProjection;
    Need(not F.CanPress('TopAction'), 'protected sibling recovery applies previously refused dock visibility');
  finally
    F.Free
  end
end;

procedure ReferenceGeometry;
  function Snapshot(Hide, Drift: Boolean): TRuneProjectionDocument;
  var
    Root, Top, Left, Body, N, XMask, YMask: Integer;
    X, Y, W, H: Double;
    A: TRuneProjectionAnchors;
  begin
    Result := TRuneProjectionDocument.Create;
    try
      Result.EnableResponsiveLayout;
      Root := Result.AddNode(-1, rpkForm, 'Root', 0, 0, 400, 300);
      Result.SetPadding(Root, RuneProjectionInsets(5, 6, 7, 8));
      Top := Result.AddNode(Root, rpkPanel, 'Top', 7, 9, 382, 30, not Hide);
      Result.SetNodeLayout(Top, rpaTop, RuneProjectionDockAnchors(rpaTop));
      Result.SetMargins(Top, RuneProjectionInsets(2, 3, 4, 5));
      Left := Result.AddNode(Root, rpkPanel, 'Left', 7, 46, 40, 244, not Hide);
      Result.SetNodeLayout(Left, rpaLeft, RuneProjectionDockAnchors(rpaLeft));
      Result.SetMargins(Left, RuneProjectionInsets(2, 2, 2, 2));
      if Hide then
        Body := Result.AddNode(Root, rpkPanel, 'Body', 5, 6, 388, 286)
      else
        Body := Result.AddNode(Root, rpkPanel, 'Body', 49, 44, 344, 248);
      Result.SetNodeLayout(Body, rpaClient, RuneProjectionDockAnchors(rpaClient));
      for XMask := 1 to 3 do
        for YMask := 1 to 3 do
        begin
          X := 10 * XMask;
          Y := 12 * YMask;
          W := 42;
          H := 18;
          A := [];
          if XMask and 1 <> 0 then
            Include(A, rpaLeftEdge);
          if XMask and 2 <> 0 then
            Include(A, rpaRightEdge);
          if YMask and 1 <> 0 then
            Include(A, rpaTopEdge);
          if YMask and 2 <> 0 then
            Include(A, rpaBottomEdge);
          if Hide then
          begin
            if XMask = 2 then
              X := X + 44
            else if XMask = 3 then
              W := W + 44;
            if YMask = 2 then
              Y := Y + 38
            else if YMask = 3 then
              H := H + 38
          end;
          if Drift and (XMask = 3) and (YMask = 3) then
            X := X + 1;
          N := Result.AddNode(Body, rpkLabel, 'L' + IntToStr(3 * XMask + YMask), X, Y, W, H);
          Result.SetNodeLayout(N, rpaNone, A);
        end;
    except
      Result.Free;
      raise
    end;
  end;

var
  Base, Hidden, Bad: TRuneProjectionDocument;
  Previous: TRuneProjectionGeometry;
  Rejected: Boolean;
begin
  Base := Snapshot(False, False);
  Hidden := nil;
  Bad := nil;
  try
    Previous := Base.CopyGeometry;
    Hidden := Snapshot(True, False);
    Base.ValidateRefreshShape(Hidden, Previous);
    Need(True, 'padding, margins, two dock axes and all nine undocked anchor masks reflow');
    Previous := Hidden.CopyGeometry;
    Base.ValidateRefreshShape(Base, Previous);
    Need(True, 'restored source compares to immutable reference, not previous layout');
    Bad := Snapshot(True, True);
    Rejected := False;
    try
      Base.ValidateRefreshShape(Bad, Previous)
    except
      on ERuneSerializationError do
        Rejected := True
    end;
    Need(Rejected, 'one-DIP drift rejected in docked margin/anchor fixture')
  finally
    Bad.Free;
    Hidden.Free;
    Base.Free
  end
end;

procedure LargeBatch;
var
  D: TRuneHostController;
  Vis: TRuneNodeVisibilities;
  J: UnicodeString;
  I: Integer;
  Rejected: Boolean;
  G: UInt64;
begin
  D := TRuneHostController.Create(nil);
  try
    J := '{"name":"root","kind":"form","children":[';
    SetLength(Vis, 300);
    for I := 0 to High(Vis) do
    begin
      Vis[I].Id := 'B' + IntToStr(I);
      Vis[I].Visible := False;
      if I <> 0 then
        J := J + ',';
      J := J + '{"name":"' + Vis[I].Id + '","kind":"button"}'
    end;
    D.LoadTree(J + ']}');
    G := D.Generation;
    Vis[High(Vis)].Id := 'Missing';
    Rejected := False;
    try
      D.SetVisibilityBatch(Vis)
    except
      on ERuneBridgeError do
        Rejected := True
    end;
    Need(Rejected, 'large batch unknown last ID rejected');
    D.Press('B0');
    Vis[High(Vis)].Id := 'B299';
    D.SetVisibilityBatch(Vis);
    Rejected := False;
    try
      D.Press('B0')
    except
      on ERuneBridgeError do
        Rejected := True
    end;
    Need(Rejected, 'large batch applied first node');
    Rejected := False;
    try
      D.Press('B299')
    except
      on ERuneBridgeError do
        Rejected := True
    end;
    Need(Rejected, 'large batch applied last node');
    for I := 0 to High(Vis) do
      Vis[I].Visible := True;
    D.SetVisibilityBatch(Vis);
    D.Press('B0');
    D.Press('B299');
    Need(D.Generation = G, 'large batch preserves generation')
  finally
    D.Free
  end
end;

begin
  try
{$IFDEF FPC}Application.Scaled := True; {$ENDIF}
    Application.Initialize;
    Application.ShowMainForm := False;
    if (ParamCount > 0) and (ParamStr(1) = '--large-batch') then
      LargeBatch
    else
    begin
      ReferenceGeometry;
      Run(False);
      Run(True)
    end;
    Writeln('PASS ', Checks, ' dock projection assertions')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end

end.
