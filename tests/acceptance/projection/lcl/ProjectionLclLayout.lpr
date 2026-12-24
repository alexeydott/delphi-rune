// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program ProjectionLclLayout;
{$mode objfpc}{$H+}{$codepage utf8}

uses cthreads, cwstring, Interfaces, Forms, Classes, SysUtils, Math, Controls, ExtCtrls, StdCtrls, fpjson,
  RuneBridge, RuneHostController, RuneProjection,
  LclToRuneJson, RuneErrors, ProjectionLayoutFixture;

type
  TApp = class
    Form: TProjectedLclLayout;
    P: TLclRuneProjection;
    Host: TRuneHostController;
    Dir: string;
    constructor Create;
    destructor Destroy; override;
    procedure Save(const Name, S: string);
    procedure State;
    procedure OnChanged(Sender: TObject);
    procedure OnEvent(Sender: TObject; const E: TRuneHostEvent);
    procedure Oracle;
    procedure Gui;
    procedure DispatchChecks;
  end;

procedure Need(C: Boolean; const S: string);
begin
  if not C then
    raise Exception.Create(S)
end;

constructor TApp.Create;
begin
  inherited;
  Dir := IncludeTrailingPathDelimiter(ExpandFileName(ParamStr(2)));
  ForceDirectories(Dir);
  Form := TProjectedLclLayout.Create(nil);
  Form.OnSnapshot := @OnChanged;
  Need(not Form.Visible and not Form.Showing, 'source form became visible')
end;

destructor TApp.Destroy;
begin
  Host.Free;
  P.Free;
  Form.Free;
  inherited
end;

procedure TApp.Save(const Name, S: string);
var
  F: TFileStream;
begin
  F := TFileStream.Create(Dir + Name + '.part', fmCreate);
  try
    if S <> '' then
      F.WriteBuffer(S[1], Length(S))
  finally
    F.Free
  end;
  Need(RenameFile(Dir + Name + '.part', Dir + Name), 'could not publish ' + Name)
end;

procedure TApp.State;
var
  J: TJSONObject;
begin
  J := TJSONObject.Create(['presses', Form.Presses, 'last', Form.Last, 'edits', Form.Edits, 'text', Form.StretchEdit.Text, 'source_dpi', Form.PixelsPerInch, 'visible', Form.Visible or Form.Showing]);
  try
    Save('state.json', J.AsJSON)
  finally
    J.Free
  end
end;

procedure TApp.OnChanged(Sender: TObject);
begin
  State
end;

procedure TApp.OnEvent(Sender: TObject; const E: TRuneHostEvent);
begin
  if ((E.ControlId = 'StretchEdit') and (E.Kind = 'change')) or ((E.ControlId = 'MoveSE') and (E.Kind = 'press')) then
    raise Exception.Create('Authored interaction leaked through projection into manual fallback')
end;

procedure TApp.Gui;
var
  I, OrigW: Integer;
  OrigB: TRect;
  HadHandle: Boolean;
begin
  P := TLclRuneProjection.CreateProjection(Form, '', rpmResponsive);
  for I := 0 to P.DiagnosticCount - 1 do
    Writeln(StdErr, UTF8Encode(P.Diagnostics[I].SourceClass), ' ', UTF8Encode(P.Diagnostics[I].PropertyName), ' ', UTF8Encode(P.Diagnostics[I].MessageText));
  Host := TRuneHostController.Create(nil);
  Host.OnControlEvent := @OnEvent;
  OrigW := Form.TopBand.Width;
  OrigB := Form.MoveSE.BoundsRect;
  HadHandle := Form.HandleAllocated;
  LoadLclForm(Host, Form, '', rpmResponsive);
  Need((OrigW = Form.TopBand.Width) and (OrigB.Left = Form.MoveSE.Left) and (OrigB.Top = Form.MoveSE.Top) and (HadHandle = Form.HandleAllocated) and not Form.Showing,
    'projection mutated or realized source');
  Save('scene.json', UTF8Encode(P.ToJson));
  State;
  if (ParamCount >= 4) and (ParamStr(3) = '--trace') then
    Save(ExtractFileName(ParamStr(4)), 'ready');
  Host.RunStandalone('Lazarus responsive layout oracle', 620, 390);
  Host.CheckCallbackError;
  State
end;

procedure TApp.DispatchChecks;
var
  G: TProjectedLclLayout;
  Button: TButton;
  Q: TLclRuneProjection;
  H: TRuneHostController;
  E: TRuneHostEvent;
  N: Integer;
  Generation: UInt64;
  Oversize: UnicodeString;
  procedure IsDecision(const Id, K, Payload: UnicodeString; D: TRuneProjectionDecision);
  begin
    E.ControlId := Id;
    E.Kind := K;
    E.Payload := Payload;
    Need(Q.DispatchHostEvent(E) = D, 'wrong source dispatch decision for ' + UTF8Encode(Id) + ' ' + UTF8Encode(K))
  end;

begin
  G := TProjectedLclLayout.Create(nil);
  Q := nil;
  H := nil;
  try
    H := TRuneHostController.Create(nil);
    H.OnControlEvent := @OnEvent;
    LoadLclForm(H, G, '', rpmResponsive);
    Generation := H.Generation;
    G.MoveNE.Anchors := [];
    try
      LoadLclForm(H, G, '', rpmResponsive);
      Need(False, 'invalid replacement accepted')
    except
      on ERuneSerializationError do;
    end;
    Need(H.Generation = Generation, 'failed load advanced generation');
    G.MoveNE.Anchors := [akTop, akRight];
    H.Press('MoveSE');
    H.CheckCallbackError;
    Need(G.Presses = 1, 'previous valid projection lost');
    Q := TLclRuneProjection.CreateProjection(G, '', rpmResponsive);
    Need(Q.DiagnosticCount = 0, 'repaired form still invalid');
    IsDecision('North', 'press', '{}', rpdHandled);
    Need(G.Presses = 2, 'button press not delivered');
    IsDecision('North', 'press', ' { } ', rpdHandled);
    Need(G.Presses = 3, 'valid JSON whitespace rejected');
    IsDecision('North', 'press', '{"unexpected":1}', rpdRejected);
    IsDecision('North', 'press', '[]', rpdRejected);
    IsDecision('North', 'press', 'null', rpdRejected);
    SetLength(Oversize, RuneProjectionMaxBytes + 1);
    IsDecision('North', 'press', Oversize, rpdRejected);
    Oversize := '';
    IsDecision('north', 'press', '{}', rpdUnclaimed);
    IsDecision('North', 'other', '{}', rpdUnclaimed);
    G.Body.Enabled := False;
    IsDecision('MoveSE', 'press', '{}', rpdRejected);
    G.Body.Enabled := True;
    Button := G.MoveSE;
    Button.Name := 'MovedName';
    IsDecision('MoveSE', 'press', '{}', rpdRejected);
    Button.Name := 'MoveSE';
    G.StretchEdit.ReadOnly := True;
    IsDecision('StretchEdit', 'change', '{"text":"no"}', rpdRejected);
    G.StretchEdit.ReadOnly := False;
    G.StretchEdit.PasswordChar := '*';
    IsDecision('StretchEdit', 'change', '{"text":"no"}', rpdRejected);
    G.StretchEdit.PasswordChar := #0;
    G.StretchEdit.EchoMode := emNormal;
    N := G.Edits;
    IsDecision('StretchEdit', 'change', '{"text":"value"}', rpdHandled);
    IsDecision('StretchEdit', 'change', '{"text":"value"}', rpdHandled);
    Need(G.Edits = N + 1, 'idempotent native edit was repeated');
    G.MoveSE.Parent := G.EditorClient;
    IsDecision('MoveSE', 'press', '{}', rpdRejected);
    G.MoveSE.Free;
    IsDecision('MoveSE', 'press', '{}', rpdRejected);
    FreeAndNil(G);
    IsDecision('North', 'press', '{}', rpdRejected);
    H.Press('MoveSE');
    H.CheckCallbackError; // Same ID still exists in Rune; stale source must not reach manual fallback.
  finally
    H.Free;
    Q.Free;
    G.Free
  end;
end;

procedure TApp.Oracle;
const
  WS: array [0 .. 4] of Integer = (620, 830, 535, 700, 620);
  HS: array [0 .. 4] of Integer = (390, 355, 485, 420, 390);
var
  A: TJSONArray;
  J, R, Anch: TJSONObject;
  I, W, H, D, Pause: Integer;
  C: TControl;
  S: UnicodeString;
  ToolkitRejected: Boolean;
  procedure Scan(WC: TWinControl; PX, PY: Integer);
  var
    K, AX, AY: Integer;
  begin
    for K := 0 to WC.ControlCount - 1 do
    begin
      C := WC.Controls[K];
      AX := PX + C.Left;
      AY := PY + C.Top;
      R.Add(C.Name, TJSONArray.Create([AX, AY, C.Width, C.Height]));
      Anch.Add(C.Name, TJSONArray.Create([Ord(C.Align), Ord(akLeft in C.Anchors) + 2 * Ord(akTop in C.Anchors) + 4 * Ord(akRight in C.Anchors) + 8 * Ord(akBottom in C.Anchors)]));
      if C is TWinControl then
        Scan(TWinControl(C), AX, AY);
    end
  end;
  procedure Reject(const Name: string);
  var
    Q: TLclRuneProjection;
    I: Integer;
    Mat: Boolean;
  begin
    Q := TLclRuneProjection.CreateProjection(Form, '', rpmResponsive);
    try
      Mat := False;
      for I := 0 to Q.DiagnosticCount - 1 do
        if Q.Diagnostics[I].PropertyName = UnicodeString(Name) then
          Mat := True;
      Need(Mat, 'missing rejection ' + Name)
    finally
      Q.Free
    end
  end;

begin
  Need(SerializeLclFormToRuneJson(Form) = SerializeLclFormToRuneJson(Form, '', rpmFixed), 'fixed default changed');
  Form.Show;
  for I := 0 to 12 do
  begin
    Application.ProcessMessages;
    Sleep(5)
  end;
  Need(Form.Showing, 'native geometry reference has no GTK window');
  D := Form.PixelsPerInch;
  A := TJSONArray.Create;
  try
    for I := 0 to High(WS) do
    begin
      W := Round(WS[I] * D / 96);
      H := Round(HS[I] * D / 96);
      Form.ClientWidth := W;
      Form.ClientHeight := H;
      Form.Realign;
      for Pause := 0 to 12 do
      begin
        Application.ProcessMessages;
        Sleep(5)
      end;
      J := TJSONObject.Create(['w', WS[I], 'h', HS[I], 'ppi', D, 'actual_width', Form.ClientWidth, 'actual_height', Form.ClientHeight]);
      R := TJSONObject.Create;
      Anch := TJSONObject.Create;
      J.Add('rects', R);
      J.Add('properties', Anch);
      A.Add(J);
      Scan(Form, 0, 0);
      Need(Form.Showing, 'native oracle was not actually mapped');
    end;
    Form.Hide;
    Save('oracle.json', A.AsJSON)
  finally
    A.Free
  end;
  Form.MoveSE.Anchors := [];
  Reject('Anchors');
  Form.MoveSE.Anchors := [akRight, akBottom];
  Form.MoveSE.Constraints.MinWidth := 1;
  Reject('Constraints');
  Form.MoveSE.Constraints.MinWidth := 0;
  Form.Body.BorderSpacing.Left := 2;
  Reject('BorderSpacing');
  Form.Body.BorderSpacing.Left := 0;
  Form.Body.ChildSizing.HorizontalSpacing := 2;
  Reject('ChildSizing');
  Form.Body.ChildSizing.HorizontalSpacing := 0;
  Form.MoveSW.AnchorSide[akLeft].Control := Form.StretchV;
  Reject('AnchorSide');
  Form.MoveSW.AnchorSide[akLeft].Control := nil;
  Form.AutoScroll := True;
  Reject('AutoScroll');
  Form.AutoScroll := False;
  Form.BorderWidth := 2;
  Reject('BorderWidth');
  Form.BorderWidth := 0;
  Form.MoveSW.BiDiMode := bdRightToLeft;
  Reject('BiDiMode');
  Form.MoveSW.BiDiMode := bdLeftToRight;
  ToolkitRejected := False;
  try
    try
      Form.FixedNW.Left := 2000000
    except
      on ELayoutException do
        ToolkitRejected := True
    end;
    if not ToolkitRejected then
      Reject('Bounds');
  finally
    Form.FixedNW.Left := Round(10 * Form.PixelsPerInch / 96)
  end;
  Form.OnResize := @OnChanged;
  Reject('OnResize');
  Form.OnResize := nil;
  Form.Body.BorderSpacing.InnerBorder := 3;
  Reject('BorderSpacing');
  Form.Body.BorderSpacing.InnerBorder := 0;
  Form.MoveSW.AutoSize := True;
  Reject('AutoSize');
  Form.MoveSW.AutoSize := False;
  Form.MoveSW.OnResize := @OnChanged;
  Reject('OnResize');
  Form.MoveSW.OnResize := nil;
  Form.TopBand.Visible := False;
  S := SerializeLclFormToRuneJson(Form, '', rpmResponsive);
  Need(S <> '', 'hidden dock now has an authored reference');
  Form.TopBand.Visible := True;
  Form.RightBand.Align := alLeft;
  Reject('Align');
  Form.RightBand.Align := alRight;
  Form.MoveNE.Align := alCustom;
  Reject('Align');
  Form.MoveNE.Align := alNone;
  DispatchChecks;
  S := SerializeLclFormToRuneJson(Form, '', rpmFixed);
  Need(S <> '', 'fixed failed');
  Writeln('PASS native geometry oracle')
end;

var
  A: TApp;
  Scope: TFPUExceptionMask;

begin
  try
    Scope := EnterRuneFpcFloatScope;
    try
      Need(ParamCount >= 2, 'Usage: ProjectionLclLayout --oracle|--gui DIR');
      Application.Scaled := True;
      Application.Initialize;
      Application.ShowMainForm := False;
      A := TApp.Create;
      try
        if ParamStr(1) = '--oracle' then
          A.Oracle
        else if ParamStr(1) = '--gui' then
          A.Gui
        else
          raise Exception.Create('bad mode')
      finally
        A.Free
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
  end

end.
