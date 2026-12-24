// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneOverlayProbe;
{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  FMX.Forms, FMX.Types, FMX.StdCtrls, RuneOverlayControls, RuneBridge, FmxToRuneJson, RuneEventDispatch, RuneOverlayDemo;

const
  Caption = 'Rune FMX - popup interaction probe';

procedure Event(Ctx: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  Row: TJSONObject;
begin
  // Keep the live trial observable without a testing command in the shipped DLL or demo.
  try
    Row := TJSONObject.Create;
    try
      Row.AddPair('name', string(UTF8String(Name)));
      Row.AddPair('event', string(UTF8String(Kind)));
      Row.AddPair('payload', TJSONObject.ParseJSONValue(string(UTF8String(Payload))));
      TFile.AppendAllText('overlay-events.jsonl', Row.ToJSON + sLineBreak, TEncoding.UTF8);
    finally
      Row.Free
    end;
    RuneEventTrampoline(Ctx, Name, Kind, Payload);
  except
    // A trace or encoding failure must never unwind into Rust.
    TFile.WriteAllText('overlay-trace-error.txt', 'Could not log a native event.');
  end;
end;

procedure RequireTest(Ok: Boolean; const MessageText: string);
begin
  if not Ok then
    raise Exception.Create(MessageText)
end;

procedure CheckDescriptorOwnership(Form: TForm; Frame: TRuneOverlayDemoFrame);
var
  Btn: TButton;
  Node: TJSONObject;
  Overlay: TJSONObject;
  Owned: Integer;
begin
  Btn := TButton.Create(Form);
  try
    Btn.TagString := 'rune-fmx/drag/cards';
    Owned := Btn.ComponentCount;
    ConfigureRuneOverlay(Btn, rokModal, 'First', '', []);
    ConfigureRuneOverlay(Btn, rokModal, 'Second', '', []);
    RequireTest((Btn.TagString = 'rune-fmx/drag/cards') and (Btn.ComponentCount = Owned + 1), 'typed overlays destroyed application metadata or leaked an owned binding');
    Node := TJSONObject.Create;
    try
      AddRuneOverlayDescriptor(Btn, Node);
      Overlay := Node.GetValue<TJSONObject>('overlay');
      RequireTest(Overlay.GetValue<string>('title') = 'Second', 'reconfiguration did not replace the declaration');
    finally
      Node.Free
    end;
  finally
    Btn.Free
  end;
  Frame.ovpHint.TagString := 'rune-fmx/pointer';
  Frame.ovpMenu.TagString := 'application-specific-tag';
  RequireTest(Frame.ovpHint.ShowHint and (Frame.ovpHint.Hint <> ''), 'expected a stock FMX hint');
end;

procedure Probe;
var
  Form: TForm;
  Frame: TRuneOverlayDemoFrame;
  Dispatcher: TRuneDispatcher;
  Host: PRuneHost;
  Json: UTF8String;
begin
  Application.Initialize;
  Form := TForm.CreateNew(nil);
  Dispatcher := nil;
  Host := nil;
  try
    Form.Name := 'PopupAcceptanceProbe';
    Form.ClientWidth := 750;
    Form.ClientHeight := 460;
    Frame := TRuneOverlayDemoFrame.Create(Form);
    Frame.Parent := Form;
    Frame.Align := TAlignLayout.Contents;
    Dispatcher := TRuneDispatcher.Create(Form);
    Host := rune_host_create(@Event, Dispatcher);
    if Host = nil then
      raise Exception.Create('No Rune host');
    CheckDescriptorOwnership(Form, Frame);
    Json := UTF8String(SerializeFormToRuneJson(Form, True));
    TFile.WriteAllText('blueprint.json', string(Json), TEncoding.UTF8);
    CheckRune('load popup test design', rune_bridge_load_tree(Host, PAnsiChar(Json)));
    Frame.Bind(Host, Dispatcher);
    CheckRuneWindow(rune_bridge_run_window_checked(Host, Caption, 750, 460, nil, nil));
    Dispatcher.CheckCallbackError;
  finally
    if Host <> nil then
      rune_host_destroy(Host);
    Dispatcher.Free;
    Form.Free
  end;
end;

begin
  try
    Probe;
  except
    on E: Exception do
    begin
      TFile.WriteAllText('overlay-error.txt', E.ClassName + ': ' + E.Message);
      ExitCode := 1
    end
  end;

end.