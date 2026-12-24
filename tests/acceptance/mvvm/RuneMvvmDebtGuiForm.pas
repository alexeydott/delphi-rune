// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMvvmDebtGuiForm;
{$IFDEF FPC}{$mode delphi}{$H+}{$codepage utf8}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, RuneEmbeddedLcl, RuneControllerLcl{$ELSE}
    System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, RuneEmbeddedVcl, RuneControllerVcl{$ENDIF},
  RuneHostController, RuneMvvmDebtGuiSource, RuneMvvmDebtGuiModel;

type
  TRuneMvvmDebtForm = class(TForm)
  private
    Doc: TRuneHostController;
{$IFDEF FPC}Slot: TRuneEmbeddedLclControl;
    Binding: TRuneLclBinding; {$ELSE}
    Slot: TRuneVclHost;
    Binding: TRuneVclBinding; {$ENDIF}
    Source: TDebtSource;
    Model: TComboModel;
    Delay: TTimer;
{$IFDEF FPC}Witness: TTimer; {$ENDIF}
    Faults, Unbound, BoundFallback, Transitions: Integer;
    LastError, Mode: string;
{$IFDEF FPC}StatePath, TracePath, LastJson: string; {$ENDIF}
    procedure Failed(Sender: TObject; E: Exception);
    procedure Fallback(Sender: TObject; const E: TRuneHostEvent);
    procedure Drive(Sender: TObject);
    procedure Tick(Sender: TObject);
{$IFDEF FPC} procedure Save(Sender: TObject); {$ENDIF}
    procedure Arrange(SurfaceW, SurfaceH: Integer);
    function GetProbeState: string;
{$IFNDEF FPC}protected
    procedure DoShow; override; {$ENDIF}
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  published
    property ProbeState: string read GetProbeState;
  end;

var
  DebtForm: TRuneMvvmDebtForm;

implementation

uses {$IFDEF FPC}FPJSON, JSONParser{$ELSE}Winapi.Windows, System.JSON{$ENDIF};

constructor TRuneMvvmDebtForm.Create(AOwner: TComponent);
const
  Names: array [0 .. 7] of string = ('Schedule', 'Remove', 'Veto', 'Unknown', 'FocusSurface', 'Quit', 'ResizeSurface', 'ReplaceChild');
var
  B: TButton;
  I: Integer;
begin
  inherited CreateNew(AOwner);
  Name := 'DebtProbe';
  Caption := 'Rune MVVM debt acceptance';
  Mode := ParamStr(1);
{$IFDEF FPC}
  StatePath := ExpandFileName(ParamStr(2));
  if ParamStr(3) <> '--trace' then
    raise Exception.Create('Missing private state paths');
  TracePath := ExpandFileName(ParamStr(4));
{$ENDIF}
  Doc := TRuneHostController.Create(Self);
  Doc.OnControlEvent := Fallback;
{$IFDEF FPC}Slot := TRuneEmbeddedLclControl.Create(Self); {$ELSE}Slot := TRuneVclHost.Create(Self); {$ENDIF}
  Slot.Name := 'Surface';
  Slot.Parent := Self;
  for I := 0 to High(Names) do
  begin
    B := TButton.Create(Self);
    B.Name := Names[I];
    B.Caption := B.Name;
    B.Parent := Self;
    B.Tag := I;
    B.OnClick := Drive;
  end;
  Arrange(480, 300);
  if Mode = '--combo' then
  begin
    Model := TComboModel.Create(nil);
    Model.Load(Doc)
  end
  else if (Mode = '--custom') or (Mode = '--dock') or (Mode = '--dockhidden') then
  begin
    Source := TDebtSource.Create(Mode = '--custom', Mode = '--dockhidden');
    Source.Load(Doc)
  end
  else
    raise Exception.Create('Unknown fixture mode');
{$IFDEF FPC}Binding := BindRuneLcl(Doc, Slot); {$ELSE}Binding := BindRuneVcl(Doc, Slot); {$ENDIF}
  Binding.WatchErrors(Self, Failed);
  Delay := TTimer.Create(Self);
  Delay.Enabled := False;
  Delay.Interval := 2500;
{$IFDEF FPC} if PixelsPerInch > 96 then
    Delay.Interval := 4000; {$ENDIF}Delay.OnTimer := Tick;
{$IFDEF FPC}
  Witness := TTimer.Create(Self);
  Witness.Enabled := False;
  Witness.Interval := 75;
  Witness.OnTimer := Save;
  Witness.Enabled := True;
{$ENDIF}
end;

procedure TRuneMvvmDebtForm.Arrange(SurfaceW, SurfaceH: Integer);
var
  I, N, Dpi: Integer;
  B: TButton;
  function Px(X: Integer): Integer;
  begin
    Result := Round(X * Dpi / 96)
  end;

begin
  Dpi := PixelsPerInch;
{$IFNDEF FPC} if HandleAllocated then
    Dpi := GetDpiForWindow(Handle); {$ENDIF}
  if Dpi <= 0 then
    Dpi := 96;
  ClientWidth := Px(SurfaceW);
  ClientHeight := Px(SurfaceH + 88);
  Slot.SetBounds(0, 0, Px(SurfaceW), Px(SurfaceH));
  for I := 0 to ComponentCount - 1 do
    if Components[I] is TButton then
    begin
      B := TButton(Components[I]);
      N := B.Tag;
      B.SetBounds(Px(4 + (N mod 4) * 118), Px(SurfaceH + 4 + (N div 4) * 40), Px(110), Px(34));
    end;
end;

{$IFNDEF FPC}

procedure TRuneMvvmDebtForm.DoShow;
begin
  inherited DoShow;
  Arrange(480, 300)
end;
{$ENDIF}

destructor TRuneMvvmDebtForm.Destroy;
begin
  if Delay <> nil then
    Delay.Enabled := False;
{$IFDEF FPC} if Witness <> nil then
    Witness.Enabled := False; {$ENDIF}
  FreeAndNil(Binding);
  FreeAndNil(Doc);
  FreeAndNil(Model);
  FreeAndNil(Source);
  inherited Destroy;
end;

procedure TRuneMvvmDebtForm.Failed(Sender: TObject; E: Exception);
begin
  Inc(Faults);
  LastError := E.ClassName + ': ' + E.Message
end;

procedure TRuneMvvmDebtForm.Fallback(Sender: TObject; const E: TRuneHostEvent);
begin
  if (E.ControlId = 'Unbound') and (E.Kind = 'press') then
    Inc(Unbound)
  else if (((E.ControlId = 'Writable') or (E.ControlId = 'ReadOnly') or (E.ControlId = 'Field')) and (E.Kind = 'change')) or ((E.ControlId = 'Action') and (E.Kind = 'press')) then
    Inc(BoundFallback)
end;

procedure TRuneMvvmDebtForm.Drive(Sender: TObject);
begin
  try
    case TButton(Sender).Tag of
      0:
        begin
          if Delay.Enabled then
            raise Exception.Create('Already scheduled');
          Delay.Enabled := True
        end;
      1:
        if Model <> nil then
          Model.RemoveSelected
        else if (Source <> nil) and (Mode = '--custom') then
        begin
          Source.Action.Visible := False;
          Doc.RefreshProjection
        end;
      2:
        if Model <> nil then
          Model.Veto
        else if (Source <> nil) and (Mode = '--custom') then
        begin
          Source.Action.Visible := True;
          Source.Action.Enabled := True;
          Doc.RefreshProjection
        end;
      3:
        if Mode = '--custom' then
          Source.TryUnknown(Doc);
      4:
        Slot.SetFocus;
      5:
        Close;
      6:
        Arrange(600, 330);
      7:
        if Mode = '--custom' then
          Source.ReplaceImplementationChild;
    end;
  except
    on E: Exception do
      Failed(Self, E)
  end;
end;

procedure TRuneMvvmDebtForm.Tick(Sender: TObject);
begin
  Delay.Enabled := False;
  try
    if (Mode = '--dock') or (Mode = '--dockhidden') then
      Source.HideOrShowDock(Doc)
    else if Mode = '--combo' then
      Model.Reorder
    else
      raise Exception.Create('Invalid scheduled fixture mode');
    Inc(Transitions);
  except
    on E: Exception do
      Failed(Self, E)
  end;
end;

function TRuneMvvmDebtForm.GetProbeState: string;
var
  J: TJSONObject;
  procedure Str(const K: string; const V: UnicodeString);
  begin {$IFDEF FPC}J.Add(K, UTF8Encode(V)){$ELSE}J.AddPair(K, V){$ENDIF} end;
  procedure Num(const K: string; const V: Int64);
  begin {$IFDEF FPC}J.Add(K, V){$ELSE}J.AddPair(K, TJSONNumber.Create(V)){$ENDIF} end;
  procedure Flag(const K: string; const V: Boolean);
  begin {$IFDEF FPC}J.Add(K, V){$ELSE}J.AddPair(K, TJSONBool.Create(V)){$ENDIF} end;

begin
  J := TJSONObject.Create;
  try
    Num('generation', Int64(Doc.Generation));
    Num('dpi', PixelsPerInch);
    Num('surface_width', Slot.Width);
    Num('surface_height', Slot.Height);
    Num('errors', Faults);
    Str('error', {$IFDEF FPC}UTF8Decode(LastError){$ELSE}LastError{$ENDIF});
    Num('fallback', Unbound);
    Num('bound_fallback', BoundFallback);
    Num('transitions', Transitions);
    Flag('scheduled', Delay.Enabled);
    if Model <> nil then
    begin
      Str('selected', Model.Choices.SelectedKey);
      Str('summary', Model.Summary);
      Num('requests', Model.Requests);
      Num('changes', Model.Notifies);
    end
    else if Source <> nil then
    begin
{$IFDEF FPC}J.Add('edit', GetJSON(UTF8Encode(Doc.ReadEditJson('Field')))); {$ELSE}
      J.AddPair('edit', TJSONObject.ParseJSONValue(Doc.ReadEditJson('Field'))); {$ENDIF}
      Num('changes', Source.Changes);
      Num('calls', Source.Calls);
      Num('wrong_sender', Source.WrongSenders);
      Num('rejected', Source.Rejected);
      Flag('source_visible', Source.Blueprint.Visible);
      Num('source_dpi', Source.Blueprint.PixelsPerInch);
      if Source.Body <> nil then
      begin
        Num('source_body_width', Source.Body.Width);
        Num('source_edit_width', Source.Edit.Width);
        Num('source_client_width', Source.Blueprint.ClientWidth)
      end;
      Str('summary', {$IFDEF FPC}UTF8Decode(Source.Summary.Caption){$ELSE}Source.Summary.Caption{$ENDIF});
      if Mode = '--custom' then
      begin
        Str('title', Source.Editor.Value);
        Str('action_caption', Source.Action.Display);
        Flag('action_enabled', Source.Action.Enabled);
        Flag('action_visible', Source.Action.Visible);
        Num('child_replacements', Source.ChildReplacements);
        Num('internal_text_reads', Source.ProtectedTextReads)
      end
      else
      begin
        Str('title', {$IFDEF FPC}UTF8Decode(Source.Edit.Text){$ELSE}Source.Edit.Text{$ENDIF});
        Flag('dock_visible', Source.Dock.Visible);
        Num('body_top', Round(Source.Body.Top * 96 / Source.Blueprint.PixelsPerInch));
      end;
    end;
{$IFDEF FPC}Result := J.AsJSON; {$ELSE}Result := J.ToJSON; {$ENDIF}
  finally
    J.Free
  end;
end;

{$IFDEF FPC}

procedure TRuneMvvmDebtForm.Save(Sender: TObject);
var
  S: TStringList;
  Data: string;
begin
  if not FileExists(TracePath) then
  begin
    S := TStringList.Create;
    try
      S.Add('READY');
      S.SaveToFile(TracePath)
    finally
      S.Free
    end
  end;
  Data := GetProbeState;
  if Data = LastJson then
    Exit;
  S := TStringList.Create;
  try
    S.Text := Data;
    S.SaveToFile(StatePath + '.pending');
    if not RenameFile(StatePath + '.pending', StatePath) then
      RaiseLastOSError;
    LastJson := Data;
  finally
    S.Free
  end;
end;
{$ENDIF}

end.
