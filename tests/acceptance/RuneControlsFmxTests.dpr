// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControlsFmxTests;
{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses System.SysUtils, System.Classes, System.JSON, System.Types, System.UITypes, System.Generics.Collections, FMX.Forms, FMX.Types, FMX.Controls, FMX.Layouts,
  FMX.StdCtrls, FMX.DateTimeCtrls, RuneBridge, RuneControls, RuneControlsFmx, FmxToRuneJson, RuneErrors, RuneWireUtf8;

procedure Check(OK: Boolean; const M: string);
begin
  if not OK then
    raise Exception.Create(M)
end;

function FindNode(O: TJSONObject; const Id: string): TJSONObject;
var
  A: TJSONArray;
  I: Integer;
begin
  if O.GetValue<string>('name', '') = Id then
    Exit(O);
  Result := nil;
  A := O.GetValue('children') as TJSONArray;
  if A = nil then
    Exit;
  for I := 0 to A.Count - 1 do
  begin
    Result := FindNode(A.Items[I] as TJSONObject, Id);
    if Result <> nil then
      Exit
  end;
end;

procedure Verify(UseNative: Boolean);
var
  F: TForm;
  Card, Mount, A, B: TLayout;
  L: TLabel;
  Link: TButton;
  Circle, Bar: TProgressBar;
  Time: TTimeEdit;
  Ind: TAniIndicator;
  Failed: Boolean;
  S: TRuneControlSpec;
  Wire: string;
  Root, N: TJSONObject;
  V: TJSONValue;
  H: PRuneHost;
  U: UTF8String;
  State: TRuneControlState;
begin
  Application.Initialize;
  F := TForm.CreateNew(nil);
  try
    F.Name := 'ActualForm';
    F.ClientWidth := 900;
    F.ClientHeight := 620;
    Card := TLayout.Create(F);
    Card.Parent := F;
    Card.Name := 'Card';
    Card.SetBounds(14, 18, 520, 260);
    Card.Anchors := [TAnchorKind.akLeft, TAnchorKind.akTop, TAnchorKind.akRight];
    Card.Margins.Left := 7;
    Card.Padding.Top := 4;
    ConfigureRuneControl(Card, TRuneControlSpec.Card('Real card', 'Real children'));
    Link := TButton.Create(F);
    Link.Parent := Card;
    Link.Name := 'Details';
    Link.ShowHint := True;
    Link.Hint := 'No conflicting legacy overlay';
    Link.Text := 'Original';
    ConfigureRuneLink(Link, 'app:local');
    Link.Text := 'Live button';
    L := TLabel.Create(F);
    L.Parent := Card;
    L.Name := 'Badge';
    L.Text := 'Initial';
    L.Tag := 274;
    ConfigureRuneBadge(L, rbtSuccess);
    L.Text := 'Changed';
    L.Enabled := False;
    L.Visible := False;
    L.Align := TAlignLayout.Top;
    Circle := TProgressBar.Create(F);
    Circle.Parent := Card;
    Circle.Name := 'Circle';
    Circle.Min := 10;
    Circle.Max := 30;
    Circle.Value := 15;
    ConfigureRuneProgressCircle(Circle, 'Work');
    Circle.Value := 25;
    Bar := TProgressBar.Create(F);
    Bar.Parent := Card;
    Bar.Name := 'PlainBar';
    Time := TTimeEdit.Create(F);
    Time.Parent := Card;
    Time.Name := 'Clock';
    Time.UseNowTime := False;
    Time.IsEmpty := False;
    Time.Time := EncodeTime(3, 14, 15, 0);
    ConfigureRuneTimeEdit(Time, 'Local time');
    Time.Time := EncodeTime(9, 26, 53, 0);
    Ind := TAniIndicator.Create(F);
    Ind.Parent := Card;
    Ind.Name := 'Busy';
    ConfigureRuneActivityIndicator(Ind, 'Activity');
    Ind.Enabled := False;
    Mount := TLayout.Create(F);
    Mount.Parent := F;
    Mount.Name := 'Acc';
    A := TLayout.Create(F);
    A.Parent := Mount;
    A.Name := 'SectionA';
    B := TLayout.Create(F);
    B.Parent := Mount;
    B.Name := 'SectionB';
    S := TRuneControlSpec.Accordion('Acc', False, [TRuneControlSection.Make('one', 'Same', 'SectionA', True), TRuneControlSection.Make('two', 'Same', 'SectionB')]);
    ConfigureRuneControl(Mount, S);
    S.Sections[0].ChildName := 'changedAfterBinding';
    Wire := SerializeFormToRuneJson(F, True);
    V := TJSONObject.ParseJSONValue(Wire);
    try
      Root := V as TJSONObject;
      N := FindNode(Root, 'Card');
      Check((N <> nil) and N.GetValue<TJSONObject>('anchors').GetValue<Boolean>('right') and (N.GetValue<TJSONObject>('margins').GetValue<Double>('left') = 7), 'FMX right anchor/margins');
      N := FindNode(Root, 'Details');
      Check((N.GetValue('overlay') = nil) and (N.GetValue<TJSONObject>('widget').GetValue<string>('label') = 'Live button'), 'button text and no incompatible overlay');
      N := FindNode(Root, 'Badge');
      Check((N.GetValue<string>('align') = 'top') and not N.GetValue<Boolean>('visible') and not N.GetValue<Boolean>('enabled') and (L.Tag = 274) and
        (N.GetValue<TJSONObject>('widget').GetValue<string>('label') = 'Changed'), 'ordinary FMX properties and live label');
      N := FindNode(Root, 'Circle');
      Check(Abs(N.GetValue<TJSONObject>('widget').GetValue<Double>('value') - 0.75) < 1e-6, 'TProgressBar live fraction');
      Check(FindNode(Root, 'PlainBar').GetValue<string>('kind') = 'progress', 'ordinary progress behavior unchanged');
      Check(FindNode(Root, 'Clock').GetValue<TJSONObject>('widget').GetValue<string>('value') = '09:26:53', 'actual TTimeEdit value');
      Check(not FindNode(Root, 'Busy').GetValue<TJSONObject>('widget').GetValue<Boolean>('running'), 'native animation intent');
      Check((FindNode(Root, 'SectionA') <> nil) and (FindRuneControl(F, 'SectionA') = A), 'actual accordion child identity');
    finally
      V.Free
    end;
    if UseNative then
    begin
      H := rune_host_create(nil, nil);
      Check(H <> nil, 'real host');
      try
        U := WireEncode(Wire);
        CheckRune('load actual FMX projection', rune_bridge_load_tree(H, PAnsiChar(U)));
        State := TRuneControl.ReadState(H, 'Acc');
        Check((Length(State.Widget.Sections) = 2) and (State.Widget.Sections[0].ChildName = 'SectionA'), 'native associated actual FMX children');
        Check(TRuneControl.ReadState(H, 'Clock').Widget.Value.Text = '09:26:53', 'native actual FMX time');
      finally
        rune_host_destroy(H)
      end;
    end;
    Time.ReadOnly := True;
    Failed := False;
    try
      SerializeFormToRuneJson(F, True)
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Check(Failed, 'never silently export read-only source as interactive');
    Time.ReadOnly := False;
    B.Name := 'WrongChild';
    Failed := False;
    try
      SerializeFormToRuneJson(F, True)
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Check(Failed, 'reject missing accordion child');
    B.Name := 'SectionB';
    Link := TButton.Create(F);
    Link.Parent := L;
    Link.Name := 'ShouldNotDisappear';
    Failed := False;
    try
      SerializeFormToRuneJson(F, True)
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Check(Failed, 'a stored child must not silently disappear under a leaf');
  finally
    F.Free
  end;
  Writeln('PASS real FMX: streamed-type source, actual Label/Button/TimeEdit/AniIndicator/ProgressBar values, named child topology, layout/visibility/anchors, nonmutation, readonly and missing-child failures.');
end;

begin
  try
    if (ParamCount = 2) and (ParamStr(1) = '--native') then
    begin
      LoadBridgeLib(ParamStr(2));
      Verify(True)
    end
    else if (ParamCount = 1) and (ParamStr(1) = '--wire') then
      Verify(False)
    else
      raise Exception.Create('Usage: RuneControlsFmxTests --wire | --native LIB');
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end;

end.
