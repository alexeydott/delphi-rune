// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionLcl;
{$mode objfpc}{$H+}{$codepage utf8}{$B-}

uses cthreads, cwstring, Interfaces, Forms, Classes, SysUtils, Math, StdCtrls, ExtCtrls, Controls,
  FPJSON, JSONParser, Gtk2, RuneBridge, RuneFpcFloatEnv, RuneHostController, RuneProjection, RuneErrors, LclToRuneJson, ProjectionLclFixture;

type
  TProjectionDemo = class
    F: TProjectionLclForm;
    Host: TRuneHostController;
    Mode: TRuneProjectionMode;
    BaseEdits, BaseToggles, Events: Integer;
    OutputPath, TraceName: string;
    constructor Create(const AOutput, ATrace: string; AMode: TRuneProjectionMode);
    destructor Destroy; override;
    procedure DocumentChanged(Sender: TObject);
    procedure Preview(const Name: string);
    procedure Publish;
    procedure State;
    procedure SelfTest;
    procedure GUI;
  end;

procedure Need(C: Boolean; const Msg: string);
begin
  if not C then
    raise Exception.Create(Msg)
end;

function U(const S: string): UnicodeString; inline;
begin
  Result := UTF8Decode(UTF8String(S))
end;

procedure WriteUtf(const Path, S: string);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(Path, fmCreate);
  try
    if Length(S) > 0 then
      Stream.WriteBuffer(S[1], Length(S))
  finally
    Stream.Free
  end
end;

procedure TProjectionDemo.DocumentChanged(Sender: TObject);
begin
  // The source's authored OnChange/OnClick already ran. Publish the resulting application state once.
  Inc(Events);
  Host.SetText('Details', U(F.Details.Caption));
  State;
end;

procedure TProjectionDemo.Preview(const Name: string);
begin
  Host.RenderHeadlessPng(U(OutputPath + Name), 510, 300)
end;

constructor TProjectionDemo.Create(const AOutput, ATrace: string; AMode: TRuneProjectionMode);
begin
  inherited Create;
  if AOutput <> '' then
    OutputPath := IncludeTrailingPathDelimiter(AOutput);
  TraceName := ATrace;
  F := TProjectionLclForm.Create(nil);
  Need((F.Draft <> nil) and (F.Draft.Parent = F.Body) and Assigned(F.Apply.OnClick), 'compiled LFM did not bind authored controls/events');
  Need(not F.Visible and not F.Showing and (F.Shows = 0), 'source blueprint is visible');
  BaseEdits := F.Edits;
  BaseToggles := F.Toggles;
  Mode := AMode;
  Host := TRuneHostController.Create(nil);
end;

destructor TProjectionDemo.Destroy;
begin
  if F <> nil then
    F.OnDocumentChanged := nil;
  Host.Free;
  F.Free;
  inherited
end;

procedure TProjectionDemo.State;
var
  J: TJSONObject;
  VisibleNative: Boolean;
  Target: string;
begin
  if (OutputPath = '') and (TraceName = '') then
    Exit;
  VisibleNative := F.HandleAllocated and GTK_WIDGET_VISIBLE(PGtkWidget(F.Handle));
  J := TJSONObject.Create(['title', F.Draft.Text, 'status', F.Details.Caption, 'checked', F.Included.Checked, 'edits', F.Edits - BaseEdits, 'toggles', F.Toggles - BaseToggles, 'applies', F.Applies,
    'events', Events, 'forbidden', F.Forbidden, 'lcl_shows', F.Shows, 'lcl_visible', F.Visible or F.Showing or VisibleNative, 'source_dpi', F.PixelsPerInch, 'screen_dpi', Screen.PixelsPerInch,
    'width', F.ClientWidth, 'height', F.ClientHeight]);
  try
    Target := OutputPath + 'state.json';
    WriteUtf(Target + '.partial', J.AsJSON);
    Need(RenameFile(Target + '.partial', Target), 'state rename failed');
    if TraceName <> '' then
      WriteUtf(TraceName, J.AsJSON);
  finally
    J.Free
  end;
end;

procedure TProjectionDemo.Publish;
begin
  LoadLclForm(Host, F, '', Mode);
  F.OnDocumentChanged := @DocumentChanged;
  if OutputPath <> '' then
    WriteUtf(OutputPath + 'scene.json', UTF8Encode(SerializeLclFormToRuneJson(F, '', Mode)));
  State;
end;
{$I ProjectionLclSelfTest.inc}

procedure TProjectionDemo.GUI;
begin
  Publish;
  Host.RunStandalone('LCL LFM projected by Rune', 510, 300);
  Host.CheckCallbackError;
  Need((F.Shows = 0) and not F.Visible and not F.Showing, 'source form became visible');
  State
end;

var
  A: TProjectionDemo;
  Context: TRuneFpcFloatEnvironment;
  OutDir, Trace, Command: string;
  I, Remain: Integer;
  Mode: TRuneProjectionMode;

begin
  try
    Context := EnterRuneFpcFloatEnvironment;
    try
      I := 1;
      Mode := rpmResponsive;
      if ParamStr(I) = '--responsive' then
        Inc(I);
      Remain := ParamCount - I + 1;
      OutDir := '';
      Trace := '';
      Command := '';
      if not(Remain in [0, 2, 4]) then
        raise Exception.Create('Usage: RuneProjectionLcl [--responsive] [--self-test|--gui OUT [--trace PATH]]');
      if Remain >= 2 then
      begin
        Command := ParamStr(I);
        if (Command <> '--self-test') and (Command <> '--gui') then
          raise Exception.Create('Unknown mode');
        OutDir := ExpandFileName(ParamStr(I + 1));
        ForceDirectories(OutDir);
        if Remain = 4 then
        begin
          if ParamStr(I + 2) <> '--trace' then
            raise Exception.Create('Expected --trace');
          Trace := ExpandFileName(ParamStr(I + 3));
        end;
      end;
      Application.Scaled := True;
      Application.Initialize;
      Application.ShowMainForm := False;
      A := TProjectionDemo.Create(OutDir, Trace, Mode);
      try
        if Command = '--self-test' then
          A.SelfTest
        else
          A.GUI;
      finally
        A.Free
      end;
    finally
      LeaveRuneFpcFloatEnvironment(Context)
    end;
  except
    on E: Exception do
    begin
      DumpExceptionBackTrace(StdErr);
      Writeln(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end;

end.
