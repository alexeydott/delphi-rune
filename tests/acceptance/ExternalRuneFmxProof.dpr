// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program ExternalRuneFmxProof;
{$APPTYPE GUI}

uses
  System.SysUtils, System.Classes, System.IOUtils, System.Math,
  Winapi.Windows, FMX.Forms, FMX.StdCtrls, FMX.Controls,
  RuneBridge, RuneTheme, FmxToRuneJson;

type
  PProof = ^TProof;

  TProof = record
    Host, IdleHost: PRuneHost;
    SourceStatus: TLabel;
    Trace: THandleStream;
    Presses, Closes: Integer;
    Failed: Boolean;
  end;

procedure Require(B: Boolean; const MessageText: string);
begin
  if not B then
    raise Exception.Create(MessageText)
end;

procedure RecordProof(P: PProof; const S: UTF8String);
var
  Line: UTF8String;
begin
  Line := S + #10;
  P^.Trace.WriteBuffer(Line[1], Length(Line));
end;

procedure Receive(Context: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  P: PProof;
  Value: UTF8String;
begin
  P := PProof(Context);
  if P = nil then
    Exit;
  try
    if (UTF8String(Name) <> 'SdkButton') or (UTF8String(Kind) <> 'press') or (UTF8String(Payload) <> '{}') then
      raise Exception.Create('wrong native owner callback');
    Inc(P^.Presses);
    if P^.Presses <> 1 then
      raise Exception.Create('duplicate user callback');
    P^.SourceStatus.Text := 'Owner accepted ' + WideChar($D83D) + WideChar($DE42);
    Value := UTF8Encode(P^.SourceStatus.Text);
    CheckRune('owner projects updated FMX label back to Rune', rune_bridge_push_text(P^.Host, 'SdkStatus', PAnsiChar(Value)));
    Require(Length(P^.SourceStatus.Text) = 17, 'external FMX lost the surrogate pair');
    RecordProof(P, 'press=1; source UTF16=17; live Rune owner patch completed');
  except
    P^.Failed := True
  end;
end;

function ConfirmClose(Context: Pointer): Integer; cdecl;
var
  P: PProof;
  Status: Integer;
begin
  Result := 0;
  P := PProof(Context);
  if P = nil then
    Exit;
  try
    Inc(P^.Closes);
    // A real WM_CLOSE callback must not consume another, idle host either.
    Status := rune_host_destroy(P^.IdleHost);
    if Status = RUNE_OK then
      P^.IdleHost := nil; // never retry a consumed address on a failure path
    if Status <> RUNE_BUSY then
    begin
      P^.Failed := True;
      Exit(1)
    end;
    if (P^.Presses = 1) and not P^.Failed then
    begin
      RecordProof(P, 'close accepted after real owner action');
      Result := 1;
    end;
  except
    P^.Failed := True
  end;
end;

procedure Run;
var
  F: TForm;
  B: TButton;
  P: TProof;
  A: THandle;
  Scene: UTF8String;
  Saved: TFPUExceptionMask;
begin
  Require(ParamCount = 2, 'ExternalRuneFmxProof ABSOLUTE_LIBRARY NEW_ABSOLUTE_TRACE');
  Require(TPath.IsPathRooted(ParamStr(2)), 'expected a fresh absolute trace filename');
  LoadBridgeLib(ParamStr(1));
  A := CreateFileW(PWideChar(ParamStr(2)), GENERIC_WRITE, FILE_SHARE_READ, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  if A = INVALID_HANDLE_VALUE then
    RaiseLastOSError;
  P := Default (TProof);
  Saved := GetExceptionMask;
  try
    P.Trace := THandleStream.Create(A);
    try
      SetExceptionMask([Low(TFPUException) .. High(TFPUException)]);
      Application.Initialize;
      // The FMX form is an authoring model. The only visible demo is the Rune HWND.
      F := TForm.CreateNew(nil);
      try
        F.Name := 'SdkAuthoringForm';
        F.Width := 420;
        F.Height := 200;
        B := TButton.Create(F);
        B.Parent := F;
        B.Name := 'SdkButton';
        B.Text := 'Apply SDK example';
        B.Position.X := 22;
        B.Position.Y := 28;
        B.Width := 220;
        B.Height := 42;
        P.SourceStatus := TLabel.Create(F);
        P.SourceStatus.Parent := F;
        P.SourceStatus.Name := 'SdkStatus';
        P.SourceStatus.Text := 'FMX owner waiting';
        P.SourceStatus.Position.X := 22;
        P.SourceStatus.Position.Y := 88;
        P.SourceStatus.Width := 270;
        P.SourceStatus.Height := 28;
        Scene := UTF8Encode(SerializeFormToRuneJson(F, True));
        P.Host := rune_host_create(@Receive, @P);
        Require(P.Host <> nil, 'native host creation');
        try
          P.IdleHost := rune_host_create(nil, nil);
          Require(P.IdleHost <> nil, 'second idle host');
          SetRuneTheme(P.Host, rtmLight);
          CheckRune('load standalone FMX snapshot', rune_bridge_load_tree(P.Host, PAnsiChar(Scene)));
          Require(P.Presses = 0, 'projection echoed a user action');
          RecordProof(@P, 'ready: authored FMX presenter; native Rune visible viewport');
          CheckRune('checked window', rune_bridge_run_window_checked(P.Host, 'External SDK FMX Proof', 420, 200, @ConfirmClose, @P));
          Require((P.Presses = 1) and (P.Closes = 1) and not P.Failed, 'unexpected owner action or close count');
          Require(P.SourceStatus.Text = ('Owner accepted ' + WideChar($D83D) + WideChar($DE42)), 'FMX owner state not updated');
        finally
          CheckRune('consume second idle host', rune_host_destroy(P.IdleHost));
          CheckRune('consume owner host', rune_host_destroy(P.Host));
        end;
      finally
        F.Free
      end;
    finally
      P.Trace.Free
    end;
  finally
    SetExceptionMask(Saved);
    CloseHandle(A);
  end;
end;

begin
  try
    Run
  except
    on E: Exception do
    begin
      OutputDebugStringW(PWideChar(E.ClassName + ': ' + E.Message));
      ExitCode := 1;
    end
  end

end.
