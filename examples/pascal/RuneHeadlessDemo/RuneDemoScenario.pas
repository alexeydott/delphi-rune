// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneDemoScenario;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneTheme;

/// <summary>Render the direct Rune sample into a PNG using this host's requested palette.</summary>
procedure RunHeadlessDemo(Mode: TRuneThemeMode = rtmSystem);
/// <summary>Render the hidden FMX-authored sample through Rune using the chosen palette.</summary>
procedure RunFmxDemo(Mode: TRuneThemeMode = rtmSystem);

implementation

uses
  System.SysUtils, System.Classes, System.JSON, System.UITypes,
  FMX.Forms, FMX.Controls, FMX.Types, FMX.Layouts, FMX.StdCtrls, FMX.Objects,
  FMX.ListBox, FMX.Edit, RuneBridge, FmxToRuneJson, RuneEventDispatch, RuneErrors;

const
  DemoWidth = 640;
  DemoHeight = 400;
  SampleTree = '{"name":"MainForm","kind":"form","w":640,"h":400,"children":[' + '{"name":"rectHeader","kind":"rect","x":16,"y":16,"w":608,"h":56,"fill":"@tab"},' +
    '{"name":"edtPhone","kind":"edit","x":16,"y":88,"w":300,"h":36,"text":"+7 999 000-00-00"},' + '{"name":"btnSave","kind":"button","x":332,"y":88,"w":120,"h":36,"text":"Save"},' +
    '{"name":"lstOrders","kind":"list","x":16,"y":140,"w":608,"h":220,"item_height":32,' + '"items":[{"key":"ord-1","text":"Order #1","selected":true},' +
    '{"key":"ord-2","text":"Order #2","selected":false}]}]}';
  PatchRows = '[{"key":"order1","text":"Order 1","detail":"Ready","selected":true},' + '{"key":"order2","text":"Order 2","detail":"Next"}]';

function Utf8Hex(const S: string): string;
var
  B: Byte;
begin
  Result := '';
  for B in TEncoding.UTF8.GetBytes(S) do
    Result := Result + IntToHex(B, 2);
end;

procedure Require(OK: Boolean; const Msg: string);
begin
  if not OK then
    raise Exception.Create('Verification failed: ' + Msg);
end;

function JsonObject(const S: string): TJSONObject;
var
  V: TJSONValue;
begin
  V := TJSONObject.ParseJSONValue(S);
  if not(V is TJSONObject) then
  begin
    V.Free;
    raise EConvertError.Create('Expected JSON object: ' + S);
  end;
  Result := TJSONObject(V);
end;

type
  // Published event methods demonstrate convention-based extended RTTI.
  TDemoForm = class(TForm)
  private
    FRttiCount, FClickCount, FZeroCount: Integer;
    procedure Saved(Sender: TObject);
  public
    Phone: TEdit;
    Orders: TListBox;
    AnonymousLabel: TLabel;
    procedure BuildTree;
  published
    procedure btnRtti_press(const Payload: string);
    procedure btnZero_press;
    procedure btnVar_press(var Payload: string);
  end;

procedure TDemoForm.BuildTree;
var
  Scroller: TVertScrollBox;
  Header: TRectangle;
  Btn: TButton;
  Row: TListBoxItem;
begin
  Name := 'DemoForm';
  ClientWidth := DemoWidth;
  ClientHeight := DemoHeight;
  Header := TRectangle.Create(Self);
  Header.Name := 'rectHeader';
  Header.Parent := Self;
  Header.SetBounds(16, 16, 608, 52);
  Header.Fill.Color := TAlphaColor($FF22304A);
  Header.XRadius := 7;
  Header.YRadius := 7;
  AnonymousLabel := TLabel.Create(Header);
  AnonymousLabel.Parent := Header;
  // This authored blue sample is deliberately invariant, so give its title invariant contrasting ink.
  AnonymousLabel.StyledSettings := AnonymousLabel.StyledSettings - [TStyledSetting.FontColor];
  AnonymousLabel.TextSettings.FontColor := TAlphaColor($FFF3F6FA);
  AnonymousLabel.Text := 'Orders';
  AnonymousLabel.SetBounds(8, 8, 160, 32);

  Phone := TEdit.Create(Self);
  Phone.Name := 'edtPhone';
  Phone.Parent := Self;
  Phone.Text := 'Start';
  Phone.TextPrompt := 'Number';
  Phone.SetBounds(16, 80, 260, 34);
  Btn := TButton.Create(Self);
  Btn.Name := 'btnSave';
  Btn.Parent := Self;
  Btn.Text := 'Save';
  Btn.SetBounds(300, 80, 100, 34);
  Btn.OnClick := Saved;
  Btn := TButton.Create(Self);
  Btn.Name := 'btnRtti';
  Btn.Parent := Self;
  Btn.Text := 'RTTI';
  Btn.SetBounds(420, 80, 100, 34);
  Btn.OnClick := Saved;

  Scroller := TVertScrollBox.Create(Self);
  Scroller.Name := 'scrollOrders';
  Scroller.Parent := Self;
  Scroller.SetBounds(16, 132, 608, 238);
  // Nested owner: form.FindComponent('btnFallback') intentionally cannot
  // find it. The bridge follows visual containment inside scroll content.
  Btn := TButton.Create(Scroller);
  Btn.Name := 'btnFallback';
  Btn.Parent := Scroller;
  Btn.Text := 'OnClick';
  Btn.SetBounds(8, 6, 112, 30);
  Btn.OnClick := Saved;
  Orders := TListBox.Create(Scroller);
  Orders.Name := 'lstOrders';
  Orders.Parent := Scroller;
  Orders.SetBounds(8, 46, 580, 150);
  Orders.ItemHeight := 32;
  Row := TListBoxItem.Create(Orders);
  Row.Name := 'order1';
  Row.Text := 'First';
  Row.ItemData.Detail := '01';
  Row.Parent := Orders;
  Row := TListBoxItem.Create(Orders);
  Row.Name := 'orderHidden';
  Row.Text := 'Not exported';
  Row.Parent := Orders;
  Row.Visible := False;
  Row := TListBoxItem.Create(Orders);
  Row.Name := 'order2';
  Row.Text := 'Second';
  Row.ItemData.Detail := '02';
  Row.Parent := Orders;
  Orders.ItemIndex := 0;
end;

procedure TDemoForm.Saved(Sender: TObject);
begin
  Require((Sender is TButton) and (TButton(Sender).Name = 'btnFallback'), 'OnClick receives its nested sender only after dictionary/RTTI fallbacks');
  Inc(FClickCount);
end;

procedure TDemoForm.btnRtti_press(const Payload: string);
begin
  Require(Payload = '{}', 'RTTI receives press payload');
  Inc(FRttiCount);
end;

procedure TDemoForm.btnZero_press;
begin
  Inc(FZeroCount);
end;

procedure TDemoForm.btnVar_press(var Payload: string);
begin
  raise Exception.Create('Ineligible var-parameter method was called');
end;

procedure ExerciseHost(Form: TDemoForm; const Tree, Output: string; Mode: TRuneThemeMode);
var
  D: TRuneDispatcher;
  Host: PRuneHost;
  SaveCount, EditCount, SelectCount: Integer;
  State: TJSONObject;
  Path: UTF8String;
begin
  SaveCount := 0;
  EditCount := 0;
  SelectCount := 0;
  D := TRuneDispatcher.Create(Form);
  try
    Host := rune_host_create(@RuneEventTrampoline, D);
    Require(Host <> nil, 'create host');
    try
      SetRuneTheme(Host, Mode);
      D.RegisterHandler('btnSave', 'press',
        procedure(const S: string)
        begin
          Require(S = '{}', 'dictionary handler receives press payload');
          Inc(SaveCount);
        end);
      D.RegisterHandler('edtPhone', 'change',
        procedure(const S: string)
        var
          O: TJSONObject;
        begin
          O := JsonObject(S);
          try
            Require((Utf8Hex(O.GetValue<string>('text')) = '41F09F9880C3A9') and (O.GetValue<Integer>('caret') = 2) and (O.GetValue<Integer>('rev') = 1), 'Unicode edit payload and scalar caret');
            if Form <> nil then
              Form.Phone.Text := O.GetValue<string>('text');
            // Synchronous Delphi-side acknowledgement while still inside the
            // callback. A remote patch must not trigger another change.
            CheckRune('reentrant edit acknowledgement', rune_bridge_patch_edit(Host, 'edtPhone', PAnsiChar(UTF8String(S))));
            Inc(EditCount);
          finally
            O.Free;
          end;
        end);
      D.RegisterHandler('lstOrders', 'select',
        procedure(const S: string)
        var
          O: TJSONObject;
          SourceIndex: Integer;
        begin
          O := JsonObject(S);
          try
            Require((O.GetValue<string>('key') = 'order2') and (O.GetValue<Integer>('index') = 1) and (Utf8Hex(O.GetValue<string>('text')) = '4F726465722032'), 'selected updated list row');
            if Form <> nil then
            begin
              SourceIndex := FindRuneListItemIndex(Form.Orders, O.GetValue<string>('key'));
              Require(SourceIndex >= 0, 'selected row still exists in the authored list');
              Form.Orders.ItemIndex := SourceIndex;
            end;
            Inc(SelectCount);
          finally
            O.Free;
          end;
        end);
      CheckRune('load tree', rune_bridge_load_tree(Host, PAnsiChar(UTF8String(Tree))));
      CheckRune('patch list', rune_bridge_patch_list_items(Host, 'lstOrders', PAnsiChar(UTF8String(PatchRows))));
      CheckRune('push button text', rune_bridge_push_text(Host, 'btnSave', 'Saved'));
      CheckRune('edit input', rune_bridge_edit_input(Host, 'edtPhone', PAnsiChar(UTF8String('A😀é')), 2));
      D.CheckCallbackError;
      CheckRune('remote edit', rune_bridge_patch_edit(Host, 'edtPhone', PAnsiChar(UTF8String('{"rev":3,"text":"Ready","caret":1}'))));
      Require(rune_bridge_patch_edit(Host, 'edtPhone', '{"rev":1,"text":"stale"}') = RUNE_STALE, 'stale edit does not replace newer text');
      State := JsonObject(ReadRuneEditJson(Host, 'edtPhone'));
      try
        Require((Utf8Hex(State.GetValue<string>('text')) = '5265616479') and (State.GetValue<Integer>('rev') = 3) and (State.GetValue<Integer>('caret') = 1),
          'read revision, caret and UTF-8 text back through DLL');
      finally
        State.Free;
      end;
      CheckRune('press button', rune_bridge_press(Host, 'btnSave'));
      D.CheckCallbackError;
      CheckRune('choose row', rune_bridge_select_item(Host, 'lstOrders', 1));
      D.CheckCallbackError;
      Require((SaveCount = 1) and (EditCount = 1) and (SelectCount = 1), 'one callback per user action, no edit echo');
      if Form <> nil then
      begin
        CheckRune('press RTTI', rune_bridge_press(Host, 'btnRtti'));
        D.CheckCallbackError;
        CheckRune('press OnClick', rune_bridge_press(Host, 'btnFallback'));
        D.CheckCallbackError;
        Require((Form.FRttiCount = 1) and (Form.FClickCount = 1) and (Form.Orders.ItemIndex = 2) and (Utf8Hex(Form.Phone.Text) = '41F09F9880C3A9'),
          'dictionary > RTTI > live nested OnClick; FMX state updated');
      end;
      Path := UTF8String(ExpandFileName(Output));
      CheckRune('render PNG', rune_bridge_render_headless_png(Host, DemoWidth, DemoHeight, PAnsiChar(Path)));
      Require(FileExists(string(Path)), 'PNG must exist before render returns');
      Writeln('Verified edit revisions, list selection, event dispatch and PNG: ', Output);
    finally
      rune_host_destroy(Host);
    end;
  finally
    D.Free;
  end;
end;

procedure RunHeadlessDemo(Mode: TRuneThemeMode);
begin
  // No TForm, message loop, window creation, sleeps or timing assumptions.
  ExerciseHost(nil, SampleTree, 'headless_preview.png', Mode);
end;

procedure CheckFmxContracts(F: TDemoForm);
var
  D: TRuneDispatcher;
  Failed, DuplicateRejected: Boolean;
  Duplicate, NonStored: TLabel;
  CountA, CountB: Integer;
  Worker: TThread;
begin
  // Different owners can each have an FMX control of the same name. Refuse an
  // ambiguous snapshot rather than routing a press to the wrong live object.
  Duplicate := TLabel.Create(F.Phone);
  try
    Duplicate.Name := 'btnSave';
    Duplicate.Parent := F;
    DuplicateRejected := False;
    try
      SerializeFormToRuneJson(F);
    except
      on E: ERuneSerializationError do
        DuplicateRejected := Pos('btnSave', E.Message) <> 0;
    end;
    Require(DuplicateRejected, 'duplicate control IDs must be rejected');
  finally
    Duplicate.Free;
  end;

  NonStored := TLabel.Create(F);
  try
    NonStored.Name := 'InternalStyleProbe';
    NonStored.Stored := False;
    NonStored.Parent := F;
    Require((Pos('"InternalStyleProbe"', SerializeFormToRuneJson(F)) = 0) and (FindRuneControl(F, 'InternalStyleProbe') = nil), 'presentation-only controls are skipped');
  finally
    NonStored.Free;
  end;

  CountA := 0;
  CountB := 0;
  D := TRuneDispatcher.Create(F);
  try
    D.RegisterHandler('a:b', 'c',
      procedure(const S: string)
      begin
        Inc(CountA)
      end);
    D.RegisterHandler('a', 'b:c',
      procedure(const S: string)
      begin
        Inc(CountB)
      end);
    RuneEventTrampoline(D, 'A:B', 'C', nil);
    D.CheckCallbackError;
    Require((CountA = 1) and (CountB = 0), 'event key components are independent');
    D.RegisterHandler('raises', 'press',
      procedure(const S: string)
      begin
        raise Exception.Create('test handler failure')
      end);
    RuneEventTrampoline(D, 'raises', 'press', nil);
    Failed := False;
    try
      D.CheckCallbackError;
    except
      on E: Exception do
        Failed := Pos('test handler failure', E.Message) > 0;
    end;
    Require(Failed, 'callback failure is observable after returning across the C ABI');
    D.CheckCallbackError; // acknowledgement consumes the saved error
    RuneEventTrampoline(D, 'btnZero', 'press', nil);
    D.CheckCallbackError;
    Require(F.FZeroCount = 1, 'eligible parameterless RTTI method');
    RuneEventTrampoline(D, 'btnVar', 'press', nil);
    D.CheckCallbackError; // ineligible var parameter must not be invoked

    Worker := TThread.CreateAnonymousThread(
      procedure
      begin
        RuneEventTrampoline(D, 'A:B', 'C', nil)
      end);
    Worker.FreeOnTerminate := False;
    try
      Worker.Start;
      Worker.WaitFor;
    finally
      Worker.Free;
    end;
    Failed := False;
    try
      D.CheckCallbackError;
    except
      on E: Exception do
        Failed := Pos('thread', E.Message) > 0;
    end;
    Require(Failed and (CountA = 1), 'foreign thread does not execute FMX handlers');
  finally
    D.Free;
  end;
end;

procedure RunFmxDemo(Mode: TRuneThemeMode);
var
  F: TDemoForm;
  Tree: string;
begin
  Application.Initialize;
  F := TDemoForm.CreateNew(nil);
  try
    F.BuildTree;
    Require((Utf8Hex(F.AnonymousLabel.Text) = '4F7264657273') and (Utf8Hex(F.Phone.TextPrompt) = '4E756D626572'), 'FMX source labels');
    CheckFmxContracts(F);
    Require(not F.Visible, 'serializer needs no visible FMX form');
    Tree := SerializeFormToRuneJson(F);
    Require((Pos('"name":"btnFallback"', Tree) > 0) and (Pos('"name":"scrollOrders"', Tree) > 0) and (Pos('"axis":"y"', Tree) > 0), 'logical scrollbox contents present');
    Require(FindRuneControl(F, '@/0/0') = F.AnonymousLabel, 'anonymous logical child address resolves on the same form');
    ExerciseHost(F, Tree, 'fmx_preview.png', Mode);
    Writeln('Verified runtime FMX serialization and all three dispatch routes.');
  finally
    F.Free;
  end;
end;

end.
