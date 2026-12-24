// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRobustnessTests;

{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils, System.Classes, System.JSON,
  FMX.Forms, FMX.Types, FMX.StdCtrls, FMX.Layouts, FMX.Edit, FMX.ListBox, FMX.TabControl,
  RuneDataNavigation,
  RuneErrors in '..\..\delphi\RuneErrors.pas',
  RuneIdentity in '..\..\delphi\RuneIdentity.pas',
  RuneBridge in '..\..\delphi\RuneBridge.pas',
  FmxToRuneJson in '..\..\delphi\FmxToRuneJson.pas',
  RuneEventDispatch in '..\..\delphi\RuneEventDispatch.pas',
  RuneRibbonFmxFixture in 'RuneRibbonFmxFixture.pas',
  RuneGridEditFixture in 'RuneGridEditFixture.pas',
  RuneReadOnlyFixture in 'RuneReadOnlyFixture.pas',
  RuneVisibilityFixture in 'RuneVisibilityFixture.pas',
  RuneFmxLayoutFixture in 'RuneFmxLayoutFixture.pas';

const
  DefaultSeed = Cardinal($6C1D2026);
  StatusCases = 64;
  DispatchCases = 384;
  WireCases = 512;
  LayoutCases = 128;
  FixtureTree = '{"name":"Root","kind":"form","w":80,"h":60,"children":[' + '{"name":"Edit","kind":"edit","w":80,"h":20,"text":""},' +
    '{"name":"List","kind":"list","y":24,"w":80,"h":35,"items":[{"key":"r1","text":""}]}]}';

var
  Seed, State: Cardinal;
  Stage: string;
  CaseNo: Integer;

function Pick(Range: Cardinal): Cardinal;
begin
  State := Cardinal((UInt64(State) * 1664525 + 1013904223) and UInt64($FFFFFFFF));
  Result := (State shr 8) mod Range;
end;

procedure Require(OK: Boolean; const Msg: string);
begin
  if not OK then
    raise Exception.Create(Msg);
end;

function SampleText: string;
begin
  case Pick(7) of
    0:
      Result := '';
    1:
      Result := 'ASCII \ " slash /';
    2:
      Result := #$041B#$0438#$0434#$0438#$044F#$0020#$D83D#$DE00;
    3:
      Result := 'Combining e'#$0301;
    4:
      Result := 'A'#9'B'#13#10'C';
    5:
      Result := #$00E9#$0020#$03B1;
  else
    Result := 'item ' + UIntToStr(Pick(999999));
  end;
end;

function Bytes(const Value: string): UTF8String;
begin
  // Passing a typed string to PAnsiChar supplies its NUL terminator.
  Result := UTF8String(Value);
end;

function TextOnHost(Host: PRuneHost): string;
var
  Value: TJSONValue;
begin
  Value := TJSONObject.ParseJSONValue(ReadRuneEditJson(Host, 'Edit'));
  try
    Require(Value is TJSONObject, 'edit readback is not a JSON object');
    Result := TJSONObject(Value).GetValue<string>('text');
  finally
    Value.Free;
  end;
end;

procedure TestStatuses;
var
  Code, CaseIndex: Integer;
  CaughtError: Boolean;
begin
  Stage := 'native status typing';
  for CaseIndex := 1 to StatusCases do
  begin
    CaseNo := CaseIndex;
    if CaseNo <= 11 then
      Code := CaseNo - 9
    else
      Code := Integer(Pick(2001)) - 1000;
    CaughtError := False;
    try
      CheckRune('status test', Code);
    except
      on E: ERuneBridgeError do
      begin
        CaughtError := True;
        Require((E.Operation = 'status test') and (E.Status = Code), 'lost status or operation');
        case Code of
          - 1, -2, -3, -5, -6:
            Require(E is ERuneBridgeInputError, 'missing bad-input category');
          -4:
            Require(E is ERuneBridgeIOError, 'missing I/O category');
          -8:
            Require(E is ERuneBridgeBufferError, 'missing buffer category');
        else
          Require(E.ClassType = ERuneBridgeError, 'incorrect default category');
        end;
      end;
    end;
    Require(CaughtError = (Code <> RUNE_OK), 'CheckRune success contract changed');
  end;
  CaughtError := False;
  try
    CheckRuneWindow(RUNE_RUNTIME_ERROR);
  except
    on E: ERuneWindowError do
      CaughtError := (E.Operation = 'Rune window') and (E.Status = RUNE_RUNTIME_ERROR);
  end;
  Require(CaughtError, 'window failure is not distinguishable');
end;

function NativeEvent(Host: PRuneHost; const Id, Kind, Payload: string): Integer;
var
  A, B, C: UTF8String;
begin
  A := Bytes(Id);
  B := Bytes(Kind);
  C := Bytes(Payload);
  Result := rune_bridge_emit_test_event(Host, PAnsiChar(A), PAnsiChar(B), PAnsiChar(C));
end;

procedure TestDispatch;
var
  D: TRuneDispatcher;
  Host: PRuneHost;
  Payload, Last, A, B, Stem: string;
  HitA, HitB, CaseIndex: Integer;
  Rejected: Boolean;
  BadUtf8: array [0 .. 1] of AnsiChar;
begin
  Stage := 'event routing and recovery';
  D := TRuneDispatcher.Create(nil);
  try
    Host := rune_host_create(@RuneEventTrampoline, D);
    Require(Host <> nil, 'create event fixture host');
    try
      for CaseIndex := 1 to DispatchCases do
      begin
        CaseNo := CaseIndex;
        Stem := 'C' + UIntToStr(Pick(1000));
        A := Stem + ':b';
        B := Stem;
        Payload := SampleText;
        HitA := 0;
        HitB := 0;
        Last := '';
        D.RegisterHandler(A, 'c',
          procedure(const S: string)
          begin
            Inc(HitA);
            Last := S;
          end);
        D.RegisterHandler(B, 'b:c',
          procedure(const S: string)
          begin
            Inc(HitB);
            Last := S;
          end);
        CheckRune('synthetic event A', NativeEvent(Host, LowerCase(A), 'C', Payload));
        D.CheckCallbackError;
        Require((HitA = 1) and (HitB = 0) and (Last = Payload), 'ASCII alias, separated event key or UTF-8 payload mismatch');
        CheckRune('synthetic event B', NativeEvent(Host, LowerCase(B), 'B:C', Payload));
        D.CheckCallbackError;
        Require((HitA = 1) and (HitB = 1) and (Last = Payload), 'the second registry pair did not behave independently');
        D.RegisterHandler(A, 'c', nil);
        D.Dispatch(A, 'c', Payload);
        D.RegisterHandler(B, 'b:c', nil);
        Require((HitA = 1) and (HitB = 1), 'unregistration was ignored');
      end;

      // Unicode case folding here is Delphi's invariant alias policy only.
      Require(RuneIdKey(#$0401) = RuneIdKey(#$0451), 'Cyrillic invariant case');
      D.RegisterHandler('e'#$0301, 'press',
        procedure(const S: string)
        begin
          Inc(HitA);
        end);
      D.RegisterHandler(#$00E9, 'press',
        procedure(const S: string)
        begin
          Inc(HitB);
        end);
      D.Dispatch('E'#$0301, 'PRESS', '');
      D.Dispatch(#$00C9, 'PRESS', '');
      Require(HitB = 1, 'non-ASCII case variants must not alias an unrelated registered control');
      D.Dispatch(#$00E9, 'PRESS', '');
      Require((HitA = 2) and (HitB = 2), 'distinct Unicode spellings were collated together');

      D.RegisterHandler('BridgeFailure', 'press',
        procedure(const S: string)
        begin
          CheckRune('sample invalid target', RUNE_BAD_TARGET);
        end);
      D.RegisterHandler('AppFailure', 'press',
        procedure(const S: string)
        begin
          raise EInvalidOpException.Create('app sentinel');
        end);
      Rejected := False;
      try
        D.Dispatch('AppFailure', 'press', '');
      except
        on E: ERuneDispatchError do
          Rejected := (E.ControlName = 'AppFailure') and (E.EventKind = 'press') and (E.CauseClass = 'EInvalidOpException') and (E.CauseMessage = 'app sentinel') and not E.HasBridgeStatus;
      end;
      Require(Rejected, 'direct dispatch lost the original application exception');

      CheckRune('first error crossing C callback', NativeEvent(Host, 'BridgeFailure', 'press', '{}'));
      CheckRune('second error crossing C callback', NativeEvent(Host, 'AppFailure', 'press', '{}'));
      Rejected := False;
      try
        D.CheckCallbackError;
      except
        on E: ERuneDispatchError do
          Rejected := (E.ControlName = 'BridgeFailure') and (E.EventKind = 'press') and E.HasBridgeStatus and (E.BridgeStatus = RUNE_BAD_TARGET) and (E.BridgeOperation = 'sample invalid target') and
            (E.CauseClass = 'ERuneBridgeInputError');
      end;
      Require(Rejected, 'first callback failure or typed underlying status was lost');
      D.CheckCallbackError;

      BadUtf8[0] := AnsiChar($FF);
      BadUtf8[1] := #0;
      // The buffer is valid allocated memory with a NUL; only its text is malformed.
      RuneEventTrampoline(D, PAnsiChar(@BadUtf8[0]), 'press', nil);
      Rejected := False;
      try
        D.CheckCallbackError;
      except
        on E: ERuneDispatchError do
          Rejected := E.CauseClass = 'ERuneProtocolError';
      end;
      Require(Rejected, 'invalid callback UTF-8 was accepted');
      try
        D.Dispatch('bad'#0'name', 'press', '');
      except
        on ERuneDispatchError do
          Exit;
      end;
      Require(False, 'embedded NUL in a Delphi dispatch ID was accepted');
    finally
      rune_host_destroy(Host);
    end;
  finally
    D.Free;
  end;
end;

procedure TestWire;
const
  FixedRejected: array [0 .. 4] of UTF8String = ('{', '{"name":"f","kind":"unknown"}', '{"name":"","kind":"form"}',
    '{"name":"f","kind":"form","children":[{"name":"E","kind":"edit"},{"name":"e","kind":"edit"}]}', '{"name":"f","kind":"form","w":"not numeric"}');
var
  Host: PRuneHost;
  Payload, Raw: UTF8String;
  Wanted: string;
  Got, Expected, I, CaseIndex: Integer;
  Buf: array [0 .. 7] of Byte;
  Required: Cardinal;
  InvalidUtf8: array [0 .. 1] of AnsiChar;
  Rejected: Boolean;
begin
  Stage := 'ABI structured input fuzz';
  Host := rune_host_create(nil, nil);
  Require(Host <> nil, 'create fuzz fixture host');
  try
    CheckRune('initial fixture', rune_bridge_load_tree(Host, PAnsiChar(FixtureTree)));
    InvalidUtf8[0] := AnsiChar($FF);
    InvalidUtf8[1] := #0;
    for CaseIndex := 1 to WireCases do
    begin
      CaseNo := CaseIndex;
      Wanted := SampleText;
      Payload := Bytes(Wanted);
      Require(rune_bridge_edit_input(Host, 'Edit', PAnsiChar(Payload), Pick(20)) = RUNE_NO_CALLBACK, 'valid Unicode edit did not complete without a callback');
      Require(TextOnHost(Host) = Wanted, 'valid Unicode/empty text did not round-trip');
      case Pick(8) of
        0:
          begin
            Raw := FixedRejected[Pick(Length(FixedRejected))];
            Expected := RUNE_BAD_DATA;
            Got := rune_bridge_load_tree(Host, PAnsiChar(Raw));
          end;
        1:
          begin
            Raw := UTF8String('{"rev":' + UIntToStr(Pick(10000)) + ',"text":null}');
            Expected := RUNE_BAD_DATA;
            Got := rune_bridge_patch_edit(Host, 'Edit', PAnsiChar(Raw));
          end;
        2:
          begin
            Expected := RUNE_BAD_DATA;
            Got := rune_bridge_patch_list_items(Host, 'List', '[{"key":"same","text":"a"},{"key":"same","text":"b"}]');
          end;
        3:
          begin
            Expected := RUNE_BAD_TARGET;
            Got := rune_bridge_push_text(Host, 'edit', 'wrong case must not alias');
          end;
        4:
          begin
            Expected := RUNE_BAD_UTF8;
            Got := rune_bridge_push_text(Host, 'Edit', @InvalidUtf8[0]);
          end;
        5:
          begin
            Expected := RUNE_BAD_RANGE;
            Got := rune_bridge_select_item(Host, 'List', 1 + Pick(1000));
          end;
        6:
          begin
            FillChar(Buf, SizeOf(Buf), $A5);
            Expected := RUNE_BUFFER_TOO_SMALL;
            Got := rune_bridge_get_edit(Host, 'Edit', @Buf[0], Pick(7), @Required);
            Require(Required > SizeOf(Buf), 'short-buffer call did not report required size');
            for I := Low(Buf) to High(Buf) do
              Require(Buf[I] = $A5, 'short-buffer call changed its output');
          end;
      else
        Expected := RUNE_BAD_ARGUMENT;
        Got := rune_bridge_load_tree(Host, nil);
      end;
      Require(Got = Expected, Format('expected ABI status %d, received %d', [Expected, Got]));
      Require(TextOnHost(Host) = Wanted, 'rejected input changed the existing tree');
    end;

    CheckRune('near-high revision', rune_bridge_patch_edit(Host, 'Edit', '{"rev":18446744073709551614,"text":"limit"}'));
    Require(rune_bridge_edit_input(Host, 'Edit', 'not applied', 2) = RUNE_BAD_RANGE, 'oversized revision did not fail cleanly');
    Require(TextOnHost(Host) = 'limit', 'overflow attempt changed saved edit state');
    CheckRune('recover valid snapshot', rune_bridge_load_tree(Host, PAnsiChar(FixtureTree)));
    Require(TextOnHost(Host) = '', 'reload did not recover edit state');
    Rejected := False;
    try
      ReadRuneEditJson(Host, UTF8String('Edit'#0'other'));
    except
      on E: ERuneBridgeInputError do
        Rejected := E.Status = RUNE_BAD_ARGUMENT;
    end;
    Require(Rejected, 'wrapper accepted a truncated NUL name');
  finally
    rune_host_destroy(Host);
  end;
end;

type
  TFixture = class(TForm)
  private
    FClickCount: Integer;
  public
    procedure Fallback(Sender: TObject);
    procedure btnAmbiguous_press; overload;
    procedure btnAmbiguous_press(const Payload: string); overload;
    procedure btnFallback_press(var Payload: string);
  end;

procedure TFixture.Fallback(Sender: TObject);
begin
  Inc(FClickCount);
end;

procedure TFixture.btnAmbiguous_press;
begin
  raise Exception.Create('ambiguous RTTI should not be called');
end;

procedure TFixture.btnAmbiguous_press(const Payload: string);
begin
  raise Exception.Create('ambiguous RTTI overload should not be called');
end;

procedure TFixture.btnFallback_press(var Payload: string);
begin
  raise Exception.Create('ineligible RTTI var argument should not be called');
end;

procedure TestLayout;
var
  F: TFixture;
  Panel, Nest: TLayout;
  D: TRuneDispatcher;
  Host: PRuneHost;
  LabelControl: TLabel;
  Edit: TEdit;
  List: TListBox;
  Item: TListBoxItem;
  Btn, Duplicate: TButton;
  Tabs: TTabControl;
  ActivePage, InactivePage: TTabItem;
  C, I, CaseIndex: Integer;
  Snapshot: UTF8String;
  Rejected: Boolean;
begin
  Stage := 'FMX snapshot property cases';
  Application.Initialize;
  F := TFixture.CreateNew(nil);
  try
    F.Name := 'RobustnessForm';
    F.ClientWidth := 320;
    F.ClientHeight := 240;
    Host := rune_host_create(nil, nil);
    Require(Host <> nil, 'create layout fixture host');
    try
      for CaseIndex := 1 to LayoutCases do
      begin
        CaseNo := CaseIndex;
        Panel := TLayout.Create(F);
        try
          Panel.Parent := F;
          Panel.SetBounds(0, 0, 100 + Pick(150), 90 + Pick(100));
          LabelControl := TLabel.Create(Panel);
          LabelControl.Name := 'NamedLabel';
          LabelControl.Parent := Panel;
          LabelControl.SetBounds(2, 4, 76, 25);
          LabelControl.Text := SampleText;
          LabelControl.Visible := Pick(4) <> 0;
          Edit := TEdit.Create(Panel);
          Edit.Parent := Panel;
          Edit.SetBounds(2, 30, 78, 20);
          Edit.Text := SampleText;
          Edit.ReadOnly := Odd(CaseIndex);
          List := TListBox.Create(Panel);
          List.Name := 'Rows';
          List.Parent := Panel;
          List.SetBounds(2, 52, 80, 60);
          for I := 1 to 1 + Integer(Pick(5)) do
          begin
            Item := TListBoxItem.Create(List);
            Item.Parent := List;
            Item.Text := SampleText;
            if I = 1 then
              Item.Text := ''; // required text field, including empty rows
          end;
          if Pick(2) = 0 then
            List.ItemIndex := 0;
          Require(FindRuneControl(F, 'namedlabel') = LabelControl, 'named control lookup mismatch');
          Require(FindRuneControl(F, '@/0/1') = Edit, 'unnamed control path mismatch');
          Snapshot := Bytes(SerializeFormToRuneJson(F, Pick(2) = 0));
          CheckRune('round-trip FMX snapshot', rune_bridge_load_tree(Host, PAnsiChar(Snapshot)));
          // Exercise the real exported FMX property, not handwritten JSON.
          C := rune_bridge_edit_input(Host, '@/0/1', 'user edit', 4);
          if Edit.ReadOnly then
          begin
            Require(C = RUNE_BAD_TARGET, 'read-only TEdit accepted user input');
            CheckRune('application can refresh read-only TEdit', rune_bridge_push_text(Host, '@/0/1', 'new application value'));
          end
          else
            Require(C = RUNE_NO_CALLBACK, 'writable TEdit rejected user input');
        finally
          Panel.Free;
        end;
      end;
    finally
      rune_host_destroy(Host);
    end;

    Stage := 'dispatch ambiguity and RTTI signatures';
    Btn := TButton.Create(F);
    Btn.Name := 'btnFallback';
    Btn.Parent := F;
    Btn.OnClick := F.Fallback;
    D := TRuneDispatcher.Create(F);
    try
      D.Dispatch('btnFallback', 'press', '{}');
      Require(F.FClickCount = 1, 'RTTI var signature did not fall back to FMX OnClick');
      Rejected := False;
      try
        D.Dispatch('btnAmbiguous', 'press', '{}');
      except
        on E: ERuneDispatchError do
          Rejected := Pos('Ambiguous RTTI', E.Message) <> 0;
      end;
      Require(Rejected, 'eligible RTTI overloads must not be chosen arbitrarily');

      Duplicate := TButton.Create(Btn);
      try
        Duplicate.Name := 'BTNFALLBACK';
        Duplicate.Parent := F;
        Require(FindRuneControl(F, 'btnFallback') = nil, 'ambiguous live control had a target');
        D.Dispatch('btnFallback', 'press', '{}');
        Require(F.FClickCount = 1, 'ambiguous live control caused an unexpected click');
        Rejected := False;
        try
          SerializeFormToRuneJson(F);
        except
          on ERuneSerializationError do
            Rejected := True;
        end;
        Require(Rejected, 'duplicate control IDs did not fail with a serialization error');
      finally
        Duplicate.Free;
      end;

      Stage := 'delayed FMX click availability';
      Require(not F.Visible, 'test requires a hidden FMX blueprint');
      Panel := TLayout.Create(F);
      Panel.Parent := F;
      Btn.Parent := Panel;
      Btn.Enabled := False;
      D.Dispatch('btnFallback', 'press', '{}');
      Require(F.FClickCount = 1, 'disabled control received a delayed click');
      Btn.Enabled := True;
      Btn.Visible := False;
      D.Dispatch('btnFallback', 'press', '{}');
      Require(F.FClickCount = 1, 'hidden control received a delayed click');
      Btn.Visible := True;
      Panel.Enabled := False;
      D.Dispatch('btnFallback', 'press', '{}');
      Require(F.FClickCount = 1, 'disabled ancestor allowed a delayed click');
      Panel.Enabled := True;
      Panel.Visible := False;
      D.Dispatch('btnFallback', 'press', '{}');
      Require(F.FClickCount = 1, 'hidden ancestor allowed a delayed click');
      Panel.Visible := True;
      D.Dispatch('btnFallback', 'PRESS', '{}');
      Require(F.FClickCount = 2, 'restored control did not regain its callback');

      Tabs := TTabControl.Create(F);
      Tabs.Parent := F;
      ConfigureRuneTabStrip(Tabs);
      ActivePage := TTabItem.Create(Tabs);
      ActivePage.Parent := Tabs;
      InactivePage := TTabItem.Create(Tabs);
      InactivePage.Parent := Tabs;
      Btn.Parent := InactivePage;
      Tabs.TabIndex := 0;
      D.Dispatch('btnFallback', 'press', '{}');
      Require(F.FClickCount = 3, 'inactive blueprint page blocked an authored Rune click');
      InactivePage.Enabled := False;
      D.Dispatch('btnFallback', 'press', '{}');
      Require(F.FClickCount = 3, 'disabled authored tab allowed a delayed click');
    finally
      D.Free;
    end;

    Stage := 'bounded Delphi FMX nesting';
    Nest := TLayout.Create(F);
    Nest.Parent := F;
    for C := 2 to 63 do
    begin
      Panel := TLayout.Create(F);
      Panel.Parent := Nest;
      Nest := Panel;
    end;
    Rejected := False;
    try
      SerializeFormToRuneJson(F, True);
    except
      on ERuneSerializationError do
        Rejected := True;
    end;
    Require(Rejected, 'unsupported over-deep FMX snapshot was accepted');
  finally
    F.Free;
  end;
end;

procedure Run;
var
  S: UInt64;
begin
  Seed := DefaultSeed;
  if (ParamCount = 2) and (ParamStr(1) = '--layout-oracle') then
  begin
    Stage := 'native Delphi FMX resize oracle';
    Application.Initialize;
    WriteRuneFmxLayoutOracle(ParamStr(2));
    Writeln('FMX resize oracle saved.');
    Exit;
  end;
  if ParamCount > 1 then
    raise EArgumentException.Create('Usage: RuneRobustnessTests.exe [seed | --layout-oracle FILE]');
  if ParamCount = 1 then
  begin
    if not TryStrToUInt64(ParamStr(1), S) or (S > High(Cardinal)) then
      raise EArgumentException.Create('Seed must be an unsigned 32-bit decimal or $hex');
    Seed := Cardinal(S);
  end;
  State := Seed;
  TestStatuses;
  TestDispatch;
  TestWire;
  TestLayout;
  TestRuneFieldPolicies;
  TestRuneEditLength;
  TestRuneGridEdit;
  Stage := 'FMX adaptive serializer and native reference resize';
  CaseNo := 0;
  TestRuneResponsiveSerializer;
  Stage := 'FMX Ribbon projection';
  TestRuneRibbonProjection;
  Stage := 'FMX data visibility';
  TestRuneVisibleData;
  Writeln(Format('Delphi robustness PASS seed=$%.8x: %d status, %d dispatch, %d wire, %d FMX cases, plus fixed regressions.', [Seed, StatusCases, DispatchCases, WireCases, LayoutCases]));
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, Format('seed=$%.8x case=%d (%s): %s: %s', [Seed, CaseNo, Stage, E.ClassName, E.Message]));
      ExitCode := 1;
    end;
  end;

end.
