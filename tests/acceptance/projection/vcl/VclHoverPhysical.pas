// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit VclHoverPhysical;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
procedure VerifyVclPointerGeometry(const Mode, Dir: string);

implementation

uses Winapi.Windows, Winapi.Messages, System.Classes, System.SysUtils, System.IOUtils, System.JSON,
  Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, RuneBridge, RuneHostController, RuneProjection,
  RuneControllerVcl, RuneEmbeddedVcl, VclToRuneJson;

type
  TAccess = class(TControl);

  TProbe = class
    Source, Shell: TForm;
    Panel: TPanel;
    Edit: TEdit;
    Button: TButton;
    Label_: TLabel;
    Box: TCheckBox;
    Doc: TRuneHostController;
    Slot: TRuneVclHost;
    Lines: TStringList;
    Inside: Boolean;
    Clicks, Leaks: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure BindHover(C: TControl);
    procedure Entered(Sender: TObject);
    procedure Left(Sender: TObject);
    procedure Clicked(Sender: TObject);
    procedure Other(Sender: TObject; const E: TRuneHostEvent);
    procedure Mount(Mode: TRuneProjectionMode);
    procedure ResizeSurface(W, H: Integer);
    procedure Crossings(Native: Boolean; J: TJSONObject);
    procedure Measured(PPI: Integer; Bottom: Boolean; J: TJSONArray);
  end;

procedure Require(X: Boolean; const Why: string);
begin
  if not X then
    raise Exception.Create(Why)
end;

constructor TProbe.Create;
begin
  inherited;
  Lines := TStringList.Create;
  Source := TForm.CreateNew(nil);
  Source.Name := 'HoverSheet';
  Source.AutoScroll := False;
  Source.ClientWidth := 400;
  Source.ClientHeight := 230;
  Panel := TPanel.Create(Source);
  Panel.Name := 'Nest';
  Panel.Parent := Source;
  Panel.ShowCaption := False;
  Panel.BevelOuter := bvNone;
  Panel.SetBounds(24, 25, 330, 170);
  Panel.Anchors := [akLeft, akTop, akRight, akBottom];
  Edit := TEdit.Create(Source);
  Edit.Name := 'Entry';
  Edit.Parent := Panel;
  Edit.AutoSize := False;
  Edit.SetBounds(12, 15, 122, 30);
  Edit.Anchors := [akLeft, akTop, akRight];
  Edit.Text := 'Entry';
  Button := TButton.Create(Source);
  Button.Name := 'Apply';
  Button.Parent := Panel;
  Button.SetBounds(155, 15, 80, 30);
  Button.Caption := 'Apply';
  Button.OnClick := Clicked;
  Label_ := TLabel.Create(Source);
  Label_.Name := 'HintLeaf';
  Label_.Parent := Panel;
  Label_.AutoSize := False;
  Label_.SetBounds(12, 63, 122, 25);
  Label_.Caption := 'Leaf label';
  Box := TCheckBox.Create(Source);
  Box.Name := 'Flag';
  Box.Parent := Panel;
  Box.SetBounds(155, 63, 92, 25);
  Box.Caption := 'Flag';
  BindHover(Edit);
  BindHover(Button);
  BindHover(Label_);
  BindHover(Box);
end;

destructor TProbe.Destroy;
begin
  Shell.Free;
  Doc.Free;
  Source.Free;
  Lines.Free;
  inherited
end;

procedure TProbe.BindHover(C: TControl);
begin
  TAccess(C).OnMouseEnter := Entered;
  TAccess(C).OnMouseLeave := Left
end;

procedure TProbe.Entered(Sender: TObject);
begin
  Require((Sender = Edit) or (Sender = Button) or (Sender = Label_) or (Sender = Box), 'wrong original enter sender');
  Lines.Add('enter:' + TControl(Sender).Name);
  if Sender = Edit then
    Inside := True
end;

procedure TProbe.Left(Sender: TObject);
begin
  Require((Sender = Edit) or (Sender = Button) or (Sender = Label_) or (Sender = Box), 'wrong original leave sender');
  Lines.Add('leave:' + TControl(Sender).Name);
  if Sender = Edit then
    Inside := False
end;

procedure TProbe.Clicked(Sender: TObject);
begin
  Require(Sender = Button, 'wrong click sender');
  Inc(Clicks)
end;

procedure TProbe.Other(Sender: TObject; const E: TRuneHostEvent);
begin
  if E.Kind.StartsWith('pointer_') then
    Inc(Leaks)
end;

procedure TProbe.ResizeSurface(W, H: Integer);
var
  DPI: Cardinal;
begin
  DPI := GetDpiForWindow(Slot.Handle);
  Require(DPI > 0, 'surface DPI');
  Shell.ClientWidth := MulDiv(W, DPI, 96);
  Shell.ClientHeight := MulDiv(H, DPI, 96);
  Application.ProcessMessages;
  Require((Slot.ClientWidth = Shell.ClientWidth) and (Slot.ClientHeight = Shell.ClientHeight), 'surface did not resize');
  Require(Slot.Session <> nil, 'missing native embedded session');
  Slot.Session.Frame
end;

procedure TProbe.Mount(Mode: TRuneProjectionMode);
begin
  if Mode = rpmResponsive then
    PrepareVclProjectionLayout(Source);
  Doc := TRuneHostController.Create(nil);
  LoadVclForm(Doc, Source, '', Mode);
  Doc.OnControlEvent := Other;
  Shell := TForm.CreateNew(nil);
  Shell.Name := 'RunePointerHost';
  Shell.Caption := 'Projection pointer coordinate witness';
  Slot := TRuneVclHost.Create(Shell);
  Slot.Parent := Shell;
  Slot.Align := alClient;
  BindRuneVcl(Doc, Slot);
  Shell.Show;
  Application.ProcessMessages;
  ResizeSurface(400, 230);
  Require(not Source.Visible and (not Source.HandleAllocated or not IsWindowVisible(Source.Handle)), 'source unexpectedly visible');
end;

procedure TProbe.Crossings(Native: Boolean; J: TJSONObject);
const
  X: array [0 .. 9] of Integer = (7, 295, 68, 76, 210, 218, 84, 211, 295, 7);
  Y: array [0 .. 9] of Integer = (8, 148, 52, 55, 55, 58, 99, 100, 148, 8);
  Expected = 'enter:Entry,leave:Entry,enter:Apply,leave:Apply,enter:HintLeaf,leave:HintLeaf,enter:Flag,leave:Flag';
var
  I: Integer;
  A: TJSONArray;
  S: string;
begin
  if Native then
  begin
    Source.Show;
    Application.ProcessMessages
  end;
  Lines.Clear;
  // One uninterrupted UI turn: an inactive Windows desktop has no system cursor of its own.
  // Never synthesize CM_MOUSEENTER/LEAVE, a Pascal callback or a Rune event name.
  for I := 0 to High(X) do
  begin
    if Native then
      SendMessage(Source.Handle, WM_MOUSEMOVE, 0, LPARAM((MulDiv(Y[I], Source.ClientHeight, 230) shl 16) or MulDiv(X[I], Source.ClientWidth, 400)))
    else
    begin
      Slot.Session.PointerMove(X[I], Y[I]);
      Slot.Session.Frame
    end;
  end;
  if Native then
    SendMessage(Source.Handle, WM_MOUSELEAVE, 0, 0)
  else
  begin
    Slot.Session.PointerLeave;
    Slot.Session.Frame
  end;
  Require(Lines.CommaText = Expected, 'real coordinate crossing sequence: ' + Lines.CommaText);
  A := TJSONArray.Create;
  J.AddPair('leaf_sequence', A);
  for S in Lines do
    A.Add(S);
  if not Native then
  begin
    Slot.Session.PointerMove(210, 55);
    Slot.Session.PointerDown(210, 55);
    Slot.Session.PointerUp(210, 55);
    Slot.Session.Frame;
    Require((Leaks = 0) and (Clicks = 1), 'tracking leaked to OnControlEvent or swallowed the button press');
    J.AddPair('clicks', TJSONNumber.Create(Clicks));
    J.AddPair('pointer_fallbacks', TJSONNumber.Create(Leaks))
  end;
end;

procedure TProbe.Measured(PPI: Integer; Bottom: Boolean; J: TJSONArray);
const
  W: array [0 .. 3] of Integer = (400, 460, 520, 400);
  H: array [0 .. 3] of Integer = (230, 280, 230, 260);
var
  I, H0: Integer;
  OldAnchors: TAnchors;
  L, T, R, B: Double;
  O: TJSONObject;
  Baseline: TVclRuneProjection;
  V: TRuneHostEvent;
  procedure RejectAuto;
  var
    Q: TVclRuneProjection;
    K: Integer;
    Found: Boolean;
  begin
    Q := TVclRuneProjection.CreateProjection(Source, '', rpmResponsive);
    try
      Found := False;
      for K := 0 to Q.DiagnosticCount - 1 do
        if Q.Diagnostics[K].PropertyName = 'AutoSize' then
          Found := True;
      Require(Found, 'unsafe stock edit geometry accepted')
    finally
      Q.Free
    end
  end;
  procedure Probe(X, Y: Double; Want: Boolean);
  begin
    Slot.Session.PointerMove(X, Y);
    Slot.Session.Frame;
    Require(Inside = Want, Format('real Rune hit mismatches native edit at source %d PPI: %.2f,%.2f expected %s', [PPI, X, Y, BoolToStr(Want, True)]))
  end;

begin
  Button.Visible := False;
  Box.Visible := False;
  Label_.Visible := False;
  Edit.AutoSize := True;
  if Bottom then
    Edit.Anchors := [akLeft, akRight, akBottom];
  Source.ScaleForPPI(PPI);
  PrepareVclProjectionLayout(Source);
  Require(Edit.HandleAllocated, 'native measurement did not realize edit');
  H0 := Edit.Height;
  Mount(rpmResponsive);
  for I := 0 to High(W) do
  begin
    Source.ClientWidth := MulDiv(W[I], PPI, 96);
    Source.ClientHeight := MulDiv(H[I], PPI, 96);
    if I = 1 then
      Edit.Text := StringOfChar('w', 130)
    else if I = 2 then
      Edit.Text := '';
    ResizeSurface(W[I], H[I]);
    Require(Edit.Height = H0, 'native AutoSize edit height changed on resize or text');
    // Native source bounds are the oracle. Query the actual Rune hit-test on both sides of all four edges.
    L := (Panel.Left + Edit.Left) * 96.0 / PPI;
    T := (Panel.Top + Edit.Top) * 96.0 / PPI;
    R := L + Edit.Width * 96.0 / PPI;
    B := T + Edit.Height * 96.0 / PPI;
    Probe(L - 2, (T + B) / 2, False);
    Probe(L + 2, (T + B) / 2, True);
    Probe(R - 2, (T + B) / 2, True);
    Probe(R + 2, (T + B) / 2, False);
    Probe((L + R) / 2, T - 2, False);
    Probe((L + R) / 2, T + 2, True);
    Probe((L + R) / 2, B - 2, True);
    Probe((L + R) / 2, B + 2, False);
    O := TJSONObject.Create;
    J.AddElement(O);
    O.AddPair('source_ppi', TJSONNumber.Create(PPI));
    O.AddPair('width_dip', TJSONNumber.Create(W[I]));
    O.AddPair('width_native_px', TJSONNumber.Create(Edit.Width));
    O.AddPair('left_native_px', TJSONNumber.Create(Panel.Left + Edit.Left));
    O.AddPair('top_native_px', TJSONNumber.Create(Panel.Top + Edit.Top));
    O.AddPair('height_native_px', TJSONNumber.Create(Edit.Height));
    O.AddPair('bottom_anchor', TJSONBool.Create(Bottom));
    O.AddPair('edge_probes', TJSONNumber.Create(8));
  end;
  Baseline := TVclRuneProjection.CreateProjection(Source, '', rpmResponsive);
  try
    V.ControlId := 'Entry';
    V.Kind := 'change';
    V.Payload := '{"text":"stale"}';
    Edit.BorderStyle := bsNone;
    Require((Baseline.DispatchHostEvent(V) = rpdRejected) and (Edit.Text <> 'stale'), 'stale border was accepted');
    RejectAuto;
    Edit.BorderStyle := bsSingle;
  finally
    Baseline.Free
  end;
  OldAnchors := Edit.Anchors;
  Edit.Anchors := [akLeft, akTop, akRight, akBottom];
  try
    RejectAuto
  finally
    Edit.Anchors := OldAnchors
  end;
  Edit.Align := alTop;
  try
    RejectAuto
  finally
    Edit.Align := alNone;
    Edit.Anchors := OldAnchors
  end;
  PrepareVclProjectionLayout(Source);
  Baseline := TVclRuneProjection.CreateProjection(Source, '', rpmResponsive);
  try
    if Baseline.DiagnosticCount <> 0 then
      Baseline.ToJson; // include the exact toolkit diagnostic
    Edit.Font.Size := Edit.Font.Size + 6;
    Require((Edit.Height <> H0) and (Baseline.DispatchHostEvent(V) = rpdRejected) and (Edit.Text <> 'stale'), 'stale measured font was accepted')
  finally
    Baseline.Free
  end;
end;

procedure VerifyVclPointerGeometry(const Mode, Dir: string);
var
  P: TProbe;
  J: TJSONObject;
  A: TJSONArray;
  DPI: Integer;
  Bottom: Boolean;
begin
  J := TJSONObject.Create;
  try
    if Mode <> '--hover-native' then
    begin
      LoadBridgeLib(GetEnvironmentVariable('RUNE_BRIDGE_LIB_PATH'));
      J.AddPair('dll', RuneBridgeLoadedPath)
    end;
    if Mode = '--hover-measured' then
    begin
      A := TJSONArray.Create;
      J.AddPair('measured', A);
      for DPI in [96, 144, 192] do
        for Bottom := False to True do
        begin
          P := TProbe.Create;
          try
            P.Measured(DPI, Bottom, A)
          finally
            P.Free
          end
        end;
    end
    else
    begin
      P := TProbe.Create;
      try
        if Mode = '--hover-fixed' then
          P.Mount(rpmFixed)
        else if Mode = '--hover-responsive' then
          P.Mount(rpmResponsive);
        P.Crossings(Mode = '--hover-native', J)
      finally
        P.Free
      end;
    end;
    J.AddPair('complete', TJSONBool.Create(True));
    TFile.WriteAllText(TPath.Combine(Dir, 'hover.json'), J.ToJSON, TEncoding.UTF8)
  finally
    J.Free
  end;
end;

end.
