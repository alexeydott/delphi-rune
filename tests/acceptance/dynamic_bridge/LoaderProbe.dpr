// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program LoaderProbe;
{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
{$IFDEF FPC}
{$IFDEF UNIX}cthreads, cwstring, {$ENDIF} SysUtils, Classes, SyncObjs, Dynlibs,
{$ELSE}
  System.SysUtils, System.Classes, System.SyncObjs, Winapi.Windows,
{$ENDIF}
  RuneBridge, RuneTheme, RuneRibbon, RuneErrors;

const
  Scene: UTF8String = '{"kind":"form","name":"Root","w":180,"h":96,"children":[{"kind":"edit","name":"Entry","text":"initial","w":100,"h":33}]}';

type
  TProbeThread = class(TThread)
  private
    FPath: string;
    FReady, FStart: TEvent;
  public
    Status: Integer;
    Kind, Detail: string;
    constructor Create(const P: string; AStart: TEvent);
    destructor Destroy; override;
    procedure Execute; override;
  end;

function Arg(I: Integer): string;
begin
{$IFDEF FPC}
  Result := UTF8Decode(UTF8String(System.ParamStr(I)));
{$ELSE}
  Result := ParamStr(I);
{$ENDIF}
end;

function ExceptionText(E: Exception): string;
begin
{$IFDEF FPC} Result := UTF8Decode(UTF8String(E.Message)); {$ELSE} Result := E.Message; {$ENDIF}
end;

function Hex(const S: string): AnsiString;
const
  Table: AnsiString = '0123456789abcdef';
var
  U: UTF8String;
  I: Integer;
  B: Byte;
begin
  U := UTF8String(S);
  SetLength(Result, 2 * Length(U));
  for I := 1 to Length(U) do
  begin
    B := Ord(U[I]);
    Result[2 * I - 1] := Table[(B shr 4) + 1];
    Result[2 * I] := Table[(B and 15) + 1];
  end;
end;

procedure Show(const Name: AnsiString; const S: string);
begin
  Writeln(Name, '=', Hex(S));
end;

constructor TProbeThread.Create(const P: string; AStart: TEvent);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FPath := P;
  FStart := AStart;
  FReady := TEvent.Create(nil, True, False, '');
  Status := -900000;
end;

destructor TProbeThread.Destroy;
begin
  inherited Destroy;
  FReady.Free;
end;

procedure TProbeThread.Execute;
var
  H: PRuneHost;
{$IFNDEF FPC} OldMode: DWORD; {$ENDIF}
begin
  try
{$IFNDEF FPC}
    if not SetThreadErrorMode(SEM_NOOPENFILEERRORBOX, OldMode) then
      raise Exception.Create('Cannot establish worker error mode');
{$ENDIF}
    FReady.SetEvent;
    if FStart.WaitFor(15000) <> wrSignaled then
      raise Exception.Create('Barrier timeout');
    if FPath = '@AUTO' then
    begin
      H := rune_host_create(nil, nil);
      if H = nil then
        raise Exception.Create('Concurrent implicit ABI returned nil');
      rune_host_destroy(H);
      Status := 0
    end
    else
      Status := LoadBridgeLib(FPath);
  except
    on E: Exception do
    begin
      Kind := UnicodeString(E.ClassName);
      Detail := ExceptionText(E);
      if E is EBridgeLoadError then
        Status := EBridgeLoadError(E).ErrorCode;
    end
  end;
{$IFNDEF FPC}
  if GetThreadErrorMode <> SEM_NOOPENFILEERRORBOX then
  begin
    Status := -900001;
    Kind := 'ThreadErrorModeChanged';
    Detail := 'worker mode was not preserved';
  end;
{$ENDIF}
end;

procedure RealCall;
var
  H: PRuneHost;
  V: string;
  N: UTF8String;
begin
  H := rune_host_create(nil, nil);
  if H = nil then
    raise Exception.Create('Host nil');
  try
    if rune_bridge_load_tree(H, PAnsiChar(Scene)) <> RUNE_OK then
      raise Exception.Create('Valid scene rejected');
    N := 'Entry';
    if rune_bridge_push_text(H, PAnsiChar(N), 'QA-canary') <> RUNE_OK then
      raise Exception.Create('Valid edit update failed');
    V := ReadRuneEditJson(H, N);
    if Pos('QA-canary', V) = 0 then
      raise ERuneError.Create('Edit did not change: ' + V);
    Writeln('abi_ok=1');
  finally
    rune_host_destroy(H)
  end;
end;

// A synthetic incompatible module is held only so its test-local count remains observable.
procedure ProbeContract(const P: string);
type
  TCount = function: Cardinal; cdecl;
var
  D, Detail: string;
  RC: Integer;
  Count: TCount;
  H: PRuneHost;
{$IFDEF FPC} M: TLibHandle; {$ELSE} M: HMODULE; {$ENDIF}
begin
{$IFDEF FPC}
  M := Dynlibs.LoadLibrary(UTF8Encode(P));
{$ELSE}
  M := LoadLibraryW(PWideChar(P));
{$ENDIF}
  if M = 0 then
    raise Exception.Create('Cannot observe contract fixture');
  try
{$IFDEF FPC}
    Count := TCount(Dynlibs.GetProcedureAddress(M, 'qa_host_create_calls'));
{$ELSE}
    Count := TCount(GetProcAddress(M, 'qa_host_create_calls'));
{$ENDIF}
    if not Assigned(Count) then
      raise Exception.Create('Missing test counter');
    if Count() <> 0 then
      raise Exception.Create('Test fixture already used');
    if TryLoadRuneBridge(P, D, RC) then
      raise Exception.Create('Synthetic incompatible library was published');
    if RuneBridgeLoadedPath <> '' then
      raise Exception.Create('Partial table escaped failed verification');
    try
      H := rune_host_create(nil, nil);
      if H <> nil then
        rune_host_destroy(H);
      raise Exception.Create('Implicit host creation did not reject incompatible module');
    except
      on E: EBridgeLoadError do
      begin
        if E.ErrorCode <> RC then
          raise Exception.Create('Implicit and explicit rejection codes differ');
        Detail := ExceptionText(E);
        if Detail = '' then
          raise Exception.Create('No error detail');
      end
    end;
    Writeln('class=EBridgeLoadError');
    Writeln('errorcode=', RC);
    Show('error', D);
    Show('loaded', RuneBridgeLoadedPath);
    Writeln('hostcalls=', Count());
    if Count() <> 0 then
      raise Exception.Create('Failed verification called a host function');
  finally
{$IFDEF FPC}
    Dynlibs.UnloadLibrary(M)
{$ELSE}
    FreeLibrary(M)
{$ENDIF}
  end;
end;

procedure ProbeRibbon(const P: string);
var
  H: PRuneHost;
  Need: Cardinal;
  Code: Integer;
begin
  if P <> '' then
    LoadBridgeLib(P);
  H := rune_host_create(nil, nil);
  try
    CheckRune('test tree', rune_bridge_load_tree(H, '{"name":"f","kind":"form","children":[{"name":"tools","kind":"ribbon"}]}'));
    CheckRune('test XML', rune_bridge_ribbon_load_v1(H, 'tools', '<customUI><ribbon><tabs><tab id="t" label="T"/></tabs></ribbon></customUI>'));
    CheckRune('test patch', rune_bridge_ribbon_patch_v1(H, 'tools', '{"controls":[{"id":"t","label":"Edited"}]}'));
    Need := 0;
    Code := rune_bridge_ribbon_get_v1(H, 'tools', nil, 0, @Need);
    CheckRune('test snapshot', Code);
    if Need <= 1 then
      raise Exception.Create('Missing snapshot');
  finally
    rune_host_destroy(H)
  end;
  Writeln('ribbon_status=', Code);
end;

procedure SnapshotCapture(const P, Fixture: string);
var
  H: PRuneHost;
  R: TRuneRibbon;
  Stream: TFileStream;
begin
  LoadBridgeLib(P);
  H := rune_host_create(nil, nil);
  try
    TRuneRibbon.PrepareStandalone(H, 'tools', 800, 480);
    R := TRuneRibbon.Create(H, 'tools');
    try
      Stream := TFileStream.Create({$IFDEF FPC}UTF8Encode(Fixture){$ELSE}Fixture{$ENDIF}, fmOpenRead or fmShareDenyWrite);
      try
        R.LoadXml(Stream)
      finally
        Stream.Free
      end;
      Show('snapshot', ReadRuneRibbonJson(H, 'tools'))
    finally
      R.Free
    end
  finally
    rune_host_destroy(H)
  end
end;

procedure ProbeSnapshotShapes(const P, Fixture: string);
var
  H: PRuneHost;
  R: TRuneRibbon;
  State: TRuneRibbonSnapshot;
  Lines: TStringList;
  I, Sep, Accepted, Rejected: Integer;
  Row, Expected, Detail: string;
begin
  LoadBridgeLib(P);
  H := rune_host_create(nil, nil);
  Lines := TStringList.Create;
  try
    Accepted := 0;
    Rejected := 0;
    Lines.LoadFromFile({$IFDEF FPC}UTF8Encode(Fixture){$ELSE}Fixture{$ENDIF});
    for I := 0 to Lines.Count - 1 do
    begin
      Row := string(Lines[I]);
      Sep := Pos(#9, Row);
      if Sep < 2 then
        raise Exception.Create('Invalid fixture row');
      Expected := Copy(Row, 1, Sep - 1);
      R := TRuneRibbon.Create(H, Copy(Row, Sep + 1, MaxInt));
      try
        try
          State := R.ReadState;
          if Expected <> '-' then
            raise Exception.Create({$IFDEF FPC}UTF8Encode('Incomplete snapshot accepted: ' + Expected){$ELSE}'Incomplete snapshot accepted: ' + Expected{$ENDIF});
          if Length(State.Tabs) = 0 then
            raise Exception.Create('Positive fixture must contain a tab');
          Inc(Accepted);
        except
          on E: ERuneProtocolError do
          begin
            Detail := ExceptionText(E);
            if (Expected = '-') or (Pos(Expected, Detail) = 0) then
              raise Exception.Create({$IFDEF FPC}UTF8Encode('Unexpected snapshot diagnostic for ' + Expected + ': ' + Detail){$ELSE}'Unexpected snapshot diagnostic for ' + Expected + ': ' +
                Detail{$ENDIF});
            Inc(Rejected)
          end
        end;
      finally
        R.Free
      end;
    end;
    Writeln('accepted=', Accepted);
    Writeln('rejected=', Rejected)
  finally
    Lines.Free;
    rune_host_destroy(H)
  end
end;

procedure ProbeMalformedTheme(const P: string);
var
  H: PRuneHost;
  S: TRuneThemeState;
begin
  LoadBridgeLib(P);
  H := rune_host_create(nil, nil);
  if H = nil then
    raise Exception.Create('Invalid fixture: no host');
  try
    try
      S := GetRuneTheme(H);
      raise Exception.CreateFmt('Invalid theme accepted (requested %d)', [Ord(S.Requested)]);
    except
      on ERuneProtocolError do
        Writeln('protocol_error=1')
    end;
  finally
    rune_host_destroy(H)
  end;
end;

procedure ProbeTheme(const P: string);
var
  H: PRuneHost;
  A, B, C: Cardinal;
  State: TRuneThemeState;
  Code: Integer;
begin
  if P <> '' then
    LoadBridgeLib(P);
  H := rune_host_create(nil, nil);
  if H = nil then
    raise Exception.Create('Host nil');
  try
    State := GetRuneTheme(H);
    if State.Requested <> rtmSystem then
      raise Exception.Create('Not System by default');
    SetRuneTheme(H, rtmLight);
    State := GetRuneTheme(H);
    if (State.Requested <> rtmLight) or (State.Effective <> retLight) or (State.Source <> rtsExplicit) then
      raise Exception.Create('Explicit light not observed');
    SetRuneTheme(H, rtmDark);
    State := GetRuneTheme(H);
    if (State.Requested <> rtmDark) or (State.Effective <> retDark) or (State.Source <> rtsExplicit) then
      raise Exception.Create('Explicit dark not observed');
    SetRuneTheme(H, rtmSystem);
    Code := rune_bridge_get_theme_v1(H, @A, @B, @C);
    CheckRune('get System', Code);
    if (A <> 0) or (B < 1) or (B > 2) or (C < 1) or (C > 2) or ((C = 2) and (B <> 2)) then
      raise Exception.Create('System/fallback source invalid');
  finally
    rune_host_destroy(H)
  end;
  Writeln('theme_status=', Code);
end;

procedure ProbeLayout(const P: string);
var
  H: PRuneHost;
  Before: string;
  RC: Integer;
  Patch: UTF8String;
begin
  if P <> '' then
    LoadBridgeLib(P);
  H := rune_host_create(nil, nil);
  if H = nil then
    raise Exception.Create('Host nil');
  try
    CheckRune('scene', rune_bridge_load_tree(H, PAnsiChar(Scene)));
    CheckRune('draft', rune_bridge_push_text(H, 'Entry', 'draft'));
    Before := ReadRuneEditJson(H, 'Entry');
    Patch := '[{"name":"Entry","x":14,"w":81}]';
    RC := rune_bridge_patch_layout_v1(H, PAnsiChar(Patch));
    CheckRune('layout', RC);
    if ReadRuneEditJson(H, 'Entry') <> Before then
      raise Exception.Create('Layout changed edit state');
  finally
    rune_host_destroy(H)
  end;
  Writeln('layout_status=', RC);
end;

procedure LoadOne(const P: string);
var
  R: Integer;
begin
  try
    R := LoadBridgeLib(P);
    Writeln('code=', R);
  except
    on E: Exception do
    begin
      Writeln('class=', E.ClassName);
      if E is EBridgeLoadError then
        Writeln('errorcode=', EBridgeLoadError(E).ErrorCode);
      Show('error', ExceptionText(E))
    end
  end;
  Show('loaded', RuneBridgeLoadedPath);
end;

procedure Mix(const A, B: string);
const
  N = 16;
var
  Jobs: array [0 .. N - 1] of TProbeThread;
  I: Integer;
  Gate: TEvent;
  P: string;
begin
  FillChar(Jobs, SizeOf(Jobs), 0);
  Gate := TEvent.Create(nil, True, False, '');
  try
    for I := 0 to N - 1 do
    begin
      if I mod 2 = 0 then
        P := A
      else
        P := B;
      Jobs[I] := TProbeThread.Create(P, Gate);
      Jobs[I].Start
    end;
    for I := 0 to N - 1 do
      if Jobs[I].FReady.WaitFor(15000) <> wrSignaled then
        raise Exception.Create('Worker never ready');
    Gate.SetEvent;
    for I := 0 to N - 1 do
    begin
      Jobs[I].WaitFor;
      Writeln('thread', I, '=', Jobs[I].Status, ':', Jobs[I].Kind, ':', Hex(Jobs[I].Detail))
    end;
    Show('loaded', RuneBridgeLoadedPath);
    RealCall;
  finally
    Gate.SetEvent;
    for I := 0 to N - 1 do
      if Assigned(Jobs[I]) then
        Jobs[I].Free;
    Gate.Free;
  end;
end;
{$IFNDEF FPC}

// This mode is invoked only by the runner on an inactive private desktop.
// The owned fixture clears inherited process suppression so a regression
// cannot pass just because the test launcher already suppresses dialogs.
procedure ProbeErrorMode(const Bad, Good, Report: string; Mode: DWORD);
var
  OldMode, ProcessMode: DWORD;
  Code: Integer;
  Msg: string;
  Log: TStringList;
  H: PRuneHost;
  procedure Need(Ok: Boolean; const Why: string);
  begin
    if not Ok then
      raise Exception.Create(Why)
  end;
  procedure CheckMode(const Stage: string);
  begin
    Need((GetThreadErrorMode = Mode) and (GetErrorMode = ProcessMode), Stage + ': changed error mode');
    Log.Add(Stage + '=' + IntToStr(GetThreadErrorMode) + ',' + IntToStr(GetErrorMode));
  end;

begin
  Log := TStringList.Create;
  try
    SetErrorMode(0);
    ProcessMode := GetErrorMode;
    Need(ProcessMode = 0, 'Fixture process suppression still enabled');
    Need(SetThreadErrorMode(Mode, OldMode), 'Cannot set fixture thread mode');
    CheckMode('before');
    Need(SetEnvironmentVariableW('RUNE_BRIDGE_LIB_PATH', PWideChar(Good)), 'fixture environment');
    Need(not TryLoadRuneBridge(Bad, Msg, Code), 'Malformed library accepted');
    Need((Code = ERROR_BAD_EXE_FORMAT) and (Pos(Bad, Msg) > 0) and (RuneBridgeLoadedPath = ''), 'Wrong malformed-library diagnostic');
    Log.Add('try_error=' + IntToStr(Code));
    CheckMode('after_try');
    try
      LoadBridgeLib(Bad);
      raise Exception.Create('Malformed library accepted by throwing API');
    except
      on E: EBridgeLoadError do
      begin
        Need(E.ErrorCode = ERROR_BAD_EXE_FORMAT, 'Wrong throwing status');
        Log.Add('throw_error=' + IntToStr(E.ErrorCode));
      end
    end;
    CheckMode('after_throw');
    Need(LoadBridgeLib(Good) = 0, 'Valid retry failed');
    CheckMode('after_good');
    H := rune_host_create(nil, nil);
    Need(H <> nil, 'Valid retry did not publish host');
    rune_host_destroy(H);
    CheckMode('after_host');
    Log.Add('PASS');
    Log.SaveToFile(Report, TEncoding.UTF8);
  finally
    Log.Free
  end;
end;
{$ENDIF}

var
  M, P, D: string;
  Fit: Boolean;
  EC: Integer;

begin
  try
    M := Arg(1);
    P := Arg(2);
    if M = 'idle' then
    begin
      if rune_host_destroy(nil) <> RUNE_OK then
        raise Exception.Create('nil destroy must succeed without loading');
      Writeln('idle=1');
      Show('loaded', RuneBridgeLoadedPath)
    end
    else if M = 'load' then
    begin
      LoadOne(P);
      if RuneBridgeLoadedPath <> '' then
        RealCall
    end
    else if M = 'retry' then
    begin
      LoadOne(P);
{$IFNDEF FPC} Writeln('retained=', Ord(GetModuleHandleW(PWideChar(P)) <> 0)); {$ENDIF}
      if RuneBridgeLoadedPath = '' then
      begin
        Writeln('retrycode=', LoadBridgeLib(Arg(3)));
        Show('retry_path', RuneBridgeLoadedPath);
        RealCall
      end
    end
    else if M = 'first' then
    begin
      try
        RealCall;
      except
        on E: Exception do
        begin
          Writeln('class=', E.ClassName);
          if E is EBridgeLoadError then
            Writeln('errorcode=', EBridgeLoadError(E).ErrorCode);
          Show('error', ExceptionText(E))
        end
      end;
      Show('loaded', RuneBridgeLoadedPath)
    end
    else if M = 'try' then
    begin
      Fit := TryLoadRuneBridge(P, D, EC);
      Writeln('try=', Ord(Fit));
      Writeln('errorcode=', EC);
      Show('error', D);
      Show('loaded', RuneBridgeLoadedPath)
    end
    else if M = 'replace' then
    begin
      Writeln('initial=', LoadBridgeLib(P));
      if not RenameFile(Arg(3), P) then
        raise Exception.Create('Cannot replace isolated library fixture');
      Fit := TryLoadRuneBridge(P, D, EC);
      Writeln('try=', Ord(Fit));
      Writeln('errorcode=', EC);
      Show('error', D);
      Show('loaded', RuneBridgeLoadedPath);
      RealCall;
    end
{$IFNDEF FPC}
    else if M = 'error-mode' then
      ProbeErrorMode(P, Arg(3), Arg(4), StrToInt(Arg(5)))
{$ENDIF}
    else if M = 'mix' then
      Mix(P, Arg(3))
    else if M = 'layout-current' then
      ProbeLayout(P)
    else if M = 'theme-malformed' then
      ProbeMalformedTheme(P)
    else if M = 'theme-current' then
      ProbeTheme(P)
    else if M = 'snapshot-capture' then
      SnapshotCapture(P, Arg(3))
    else if M = 'snapshot-shapes' then
      ProbeSnapshotShapes(P, Arg(3))
    else if M = 'ribbon-current' then
      ProbeRibbon(P)
    else if M = 'contract' then
      ProbeContract(P)
    else if M = 'static' then
      RealCall
    else
      raise Exception.Create('Unknown mode');
  except
    on E: Exception do
    begin
      Writeln('fatal=', E.ClassName);
      Show('fatal_detail', ExceptionText(E));
      ExitCode := 2
    end
  end;

end.
