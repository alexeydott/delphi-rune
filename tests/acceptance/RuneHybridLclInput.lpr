// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneHybridLclInput;

{$mode objfpc}{$H+}{$codepage utf8}

{ Acceptance-only live input fixture; not installed with the interactive demo. }
uses cthreads, Interfaces, Classes, SysUtils, Types, Forms, Controls, StdCtrls,
  RuneBridge, RuneEmbeddedLcl, RuneErrors;

type
  TInputForm = class(TForm)
  private
    View: TRuneEmbeddedLclControl;
    Editor: TEdit;
    Host: PRuneHost;
    TraceFile: TFileStream;
    procedure Line(const S: string);
    procedure Frame(Sender: TObject);
    procedure Fault(Sender: TObject; const S: string);
    procedure NativeWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure NativeHWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure EditFocus(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

procedure Event(P: Pointer; Node, Kind, Payload: PAnsiChar); cdecl;
begin
  try
    TInputForm(P).Line('event ' + string(Node) + ' ' + string(Kind) + ' ' + string(Payload))
  except { keep exceptions inside callback } end;
end;

procedure TInputForm.Line(const S: string);
var
  B: RawByteString;
begin
  if TraceFile = nil then
    Exit;
  B := RawByteString(S + #10);
  TraceFile.WriteBuffer(B[1], Length(B))
end;

constructor TInputForm.Create(AOwner: TComponent);
var
  Tree: UTF8String;
  X, Y: Integer;
  N, TileColor: string;
begin
  inherited CreateNew(AOwner, 1);
  if (ParamCount <> 2) or (ParamStr(1) <> '--trace') or FileExists(ParamStr(2)) then
    raise Exception.Create('Usage: RuneHybridLclInput --trace NEW_FILE');
  TraceFile := TFileStream.Create(ParamStr(2), fmCreate or fmShareDenyNone);
  Caption := 'Rune Hybrid Input Fixture';
  ClientWidth := 520;
  ClientHeight := 300;
  View := TRuneEmbeddedLclControl.Create(Self);
  View.Parent := Self;
  View.Align := alTop;
  View.Height := 214;
  View.OnFrame := @Frame;
  View.OnSurfaceError := @Fault;
  OnMouseWheel := @NativeWheel;
  OnMouseWheelHorz := @NativeHWheel;
  Editor := TEdit.Create(Self);
  Editor.Parent := Self;
  Editor.SetBounds(15, 234, 240, 30);
  Editor.Text := 'Native sibling';
  Editor.OnEnter := @EditFocus;
  Host := rune_host_create(@Event, Self);
  if Host = nil then
    raise Exception.Create('Cannot create input fixture host');
  Tree := '{"name":"Root","kind":"form","w":520,"h":214,"children":[' + '{"name":"Viewport","kind":"scroll","axis":"xy","x":12,"y":16,"w":200,"h":128,"children":[';
  { Each 40-DIP tile has a unique, predictable fill independent of scrollbars or text. }
  for Y := 0 to 8 do
    for X := 0 to 11 do
    begin
      if (X <> 0) or (Y <> 0) then
        Tree := Tree + ',';
      N := Format('T%d_%d', [X, Y]);
      TileColor := Format('#%.2x%.2x%.2x', [28 + X * 12, 39 + Y * 21, 180 - X * 5]);
      Tree := Tree + UTF8String(Format('{"name":"%s","kind":"rect","x":%d,"y":%d,"w":40,"h":40,"fill":"%s"}', [N, X * 40, Y * 40, TileColor]))
    end;
  Tree := Tree + ']},{"name":"Editor","kind":"edit","x":232,"y":22,"w":250,"h":38,"text":""},' + '{"name":"Action","kind":"button","x":232,"y":75,"w":180,"h":40,"text":"Rune action"}]}';
  CheckRune('load hybrid input fixture', rune_bridge_load_tree(Host, PAnsiChar(Tree)));
  View.AttachHost(Host)
end;

procedure TInputForm.Frame(Sender: TObject);
begin
  Line(Format('draw %d gen %d', [View.DrawnFrames, View.Generation]))
end;

procedure TInputForm.Fault(Sender: TObject; const S: string);
begin
  Line('error ' + S)
end;

procedure TInputForm.EditFocus(Sender: TObject);
begin
  Line('native-focus')
end;

procedure TInputForm.NativeWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  Line('native-wheel ' + IntToStr(WheelDelta));
  Handled := True
end;

procedure TInputForm.NativeHWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  Line('native-hwheel ' + IntToStr(WheelDelta));
  Handled := True
end;

destructor TInputForm.Destroy;
begin
  if View <> nil then
    View.DetachHost;
  if Host <> nil then
    rune_host_destroy(Host);
  Line('closed');
  FreeAndNil(TraceFile);
  inherited
end;

var
  Main: TInputForm;

begin
  Application.Initialize;
  Application.CreateForm(TInputForm, Main);
  Application.Run

end.
