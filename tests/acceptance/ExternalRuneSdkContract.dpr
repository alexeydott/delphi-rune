// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program ExternalRuneSdkContract;

{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}

uses
{$IFDEF FPC}
  SysUtils, DynLibs, RuneFpcFloatEnv,
{$ELSE}
  System.SysUtils, System.Math, Winapi.Windows,
{$ENDIF}
  RuneBridge, RuneErrors, RuneRibbon;

type
  POwner = ^TOwner;

  TOwner = record
    Host: PRuneHost;
    Calls: Integer;
    Id, Kind, Payload: UTF8String;
    Reentry: Integer;
  end;
{$IFNDEF RUNE_BRIDGE_STATIC}

  TCount = function: UInt32; cdecl;
{$ENDIF}

procedure Need(Yes: Boolean; const Explanation: string);
begin
  if not Yes then
{$IFDEF FPC}
    raise Exception.Create(UTF8Encode(Explanation));
{$ELSE}
    raise Exception.Create(Explanation);
{$ENDIF}
end;

function Arg(N: Integer): string;
begin
{$IFDEF FPC}
  Result := UTF8Decode(UTF8String(ParamStr(N)));
{$ELSE}
  Result := ParamStr(N);
{$ENDIF}
end;

procedure Event(Context: Pointer; Id, Kind, Payload: PAnsiChar); cdecl;
var
  S: POwner;
begin
  S := POwner(Context);
  if S = nil then
    Exit;
  try
    Inc(S^.Calls);
    S^.Id := UTF8String(Id);
    S^.Kind := UTF8String(Kind);
    S^.Payload := UTF8String(Payload);
    S^.Reentry := rune_bridge_push_text(S^.Host, 'Output', 'owner callback applied');
  except
    S^.Reentry := -999;
  end;
end;

procedure Positive;
const
  Scene: UTF8String = '{"name":"Root","kind":"form","w":220,"h":96,"children":[' + '{"name":"Activate","kind":"button","text":"Activate","x":8,"y":12,"w":144,"h":32},' +
    '{"name":"Output","kind":"label","text":"Untouched","x":8,"y":48,"w":170,"h":24}]}';
  Xml = '<customUI><ribbon><tabs><tab id="home" label="Home"><group id="g" label="Tools">' + '<button id="a" label="Initial"/></group></tab></tabs></ribbon></customUI>';
var
  T: TOwner;
  R: TRuneRibbon;
  Before, After: TRuneRibbonSnapshot;
  D: TRuneRibbonDelta;
  Stored, Bad: string;
  I: Integer;
  Failed: Boolean;
  Bytes: array [0 .. 39] of Byte;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  Need(ParamCount = 0, 'linked client must not accept a replacement file');
  Need(RuneBridgeLoadedPath = '', 'linked manifest unexpectedly published a dynamic path');
{$ELSE}
  Need(ParamCount = 1, 'usage: exact absolute native library');
  Need(RuneBridgeLoadedPath = '', 'the program already chose a library');
  Need(LoadBridgeLib(Arg(1)) = 0, 'open exact extracted SDK');
  Need(RuneBridgeLoadedPath <> '', 'the dynamic module was not published');
{$ENDIF}
  FillChar(Bytes, SizeOf(Bytes), $9C);
  Need(rune_bridge_sdk_contract_v1(@Bytes[3], 31) = RUNE_BUFFER_TOO_SMALL, 'short bootstrap result');
  for I := 0 to High(Bytes) do
    Need(Bytes[I] = $9C, 'short bootstrap wrote a byte');
  Need(rune_bridge_sdk_contract_v1(@Bytes[3], 37) = RUNE_OK, 'complete bootstrap result');
  for I := 0 to 31 do
    Need(Bytes[I + 3] = RUNE_SDK_CONTRACT_V1[I], 'compiled Pascal include and binary differ');
  Need((Bytes[2] = $9C) and (Bytes[35] = $9C) and (Bytes[39] = $9C), 'bootstrap changed caller padding');

  T := Default (TOwner);
  T.Host := rune_host_create(@Event, @T);
  Need(T.Host <> nil, 'opaque host allocation');
  try
    CheckRune('load external scene', rune_bridge_load_tree(T.Host, PAnsiChar(Scene)));
    CheckRune('quiet owner text', rune_bridge_push_text(T.Host, 'Output', 'owner pre-state'));
    Need(T.Calls = 0, 'owner text echoed into Pascal');
    CheckRune('dispatch actual public action', rune_bridge_press(T.Host, 'Activate'));
    Need((T.Calls = 1) and (T.Id = UTF8String('Activate')) and (T.Kind = UTF8String('press')) and (T.Payload = UTF8String('{}')) and (T.Reentry = RUNE_OK),
      'typed callback/copy/reentrant owner patch');
    TRuneRibbon.PrepareStandalone(T.Host, 'tools');
    R := TRuneRibbon.Create(T.Host, 'tools');
    try
      R.LoadXml(Xml);
      Before := R.ReadState;
      Stored := 'Before ' + WideChar($0416) + WideChar($822A) + WideChar($D83D) + WideChar($DE42);
      R.SetLabel('a', Stored);
      After := R.ReadState;
      Need((After.Control('a').LabelText = Stored) and (After.Generation = Before.Generation) and (After.Revision = Before.Revision + 1) and (T.Calls = 1),
        'Unicode owner update or revision/quietness mismatch');
      for I := 0 to 2 do
      begin
        case I of
          0:
            Bad := WideChar($D800);
          1:
            Bad := WideChar($DC00);
        else
          Bad := WideChar($D83D) + 'X';
        end;
        Failed := False;
        try
          R.SetLabel('a', Bad)
        except
          on E: ERuneBridgeError do
            Failed := E.Status = RUNE_BAD_UTF8
        end;
        Need(Failed, 'malformed Delphi UTF-16 should be status -2');
        Need((R.ReadControl('a').LabelText = Stored) and (R.ReadState.Revision = After.Revision) and (T.Calls = 1), 'rejected input affected owner state or revision');
      end;
      D := Default (TRuneRibbonDelta);
      D.Fields := [rrLabel];
      D.LabelText := 'Stale value';
      Failed := False;
      try
        R.UpdateAt('a', D, Before.Version)
      except
        on E: ERuneRibbonStaleError do
          Failed := E.Status = RUNE_STALE
      end;
      Need(Failed and (R.ReadControl('a').LabelText = Stored) and (R.ReadState.Revision = After.Revision) and (T.Calls = 1), 'stored data changed on stale owner patch');
    finally
      R.Free
    end;
  finally
    rune_host_destroy(T.Host)
  end;
  Writeln('PASS external Pascal current SDK: ABI, callback+reentry, UTF16 -2, emoji, stale, no echo, host destruction');
end;

{$IFNDEF RUNE_BRIDGE_STATIC}

procedure Negative;
{$IFNDEF FPC}
const
  QALibrarySearchLoadDirectory = $00000100;
  QALibrarySearchDefaults = $00001000;
{$ENDIF}
var
  Code, Expected: Integer;
  MessageText, FileName, Mode: string;
  CountCalls: TCount;
{$IFDEF FPC}
  H: TLibHandle;
  U: UTF8String;
{$ELSE}
  H: HMODULE;
{$ENDIF}
begin
  FileName := Arg(1);
  Mode := Arg(2);
  if Mode = 'absent' then
  begin
    Need(not TryLoadRuneBridge(FileName, MessageText, Code) and (Code = RUNE_LOAD_NOT_FOUND) and (MessageText <> '') and (RuneBridgeLoadedPath = ''),
      'missing module unexpectedly initialized or produced the wrong diagnostic');
    Writeln('PASS prehost refusal ', Code, ': ', MessageText);
    Exit;
  end;
  if (Mode = 'missing-marker') or (Mode = 'missing-required') then
    Expected := RUNE_LOAD_MISSING_EXPORT
  else if (Mode = 'wrong-stamp') or (Mode = 'bad-marker-status') then
    Expected := RUNE_LOAD_CONTRACT_MISMATCH
  else
    raise Exception.Create('Unknown synthetic fixture mode');
{$IFDEF FPC}
  U := UTF8Encode(FileName);
  H := DynLibs.LoadLibrary(AnsiString(U));
{$ELSE}
  H := LoadLibraryExW(PWideChar(FileName), 0, QALibrarySearchLoadDirectory or QALibrarySearchDefaults);
{$ENDIF}
  Need(H <> 0, 'cannot acquire owned synthetic module witness');
  try
{$IFDEF FPC}
    CountCalls := TCount(DynLibs.GetProcedureAddress(H, 'qa_host_create_calls'));
{$ELSE}
    CountCalls := TCount(Winapi.Windows.GetProcAddress(H, 'qa_host_create_calls'));
{$ENDIF}
    Need(Assigned(CountCalls) and (CountCalls() = 0), 'synthetic host sentinel not idle');
    Need(not TryLoadRuneBridge(FileName, MessageText, Code) and (Code = Expected) and (MessageText <> '') and (RuneBridgeLoadedPath = '') and (CountCalls() = 0),
      'incompatible module was partially accepted or created a host');
    Writeln('PASS prehost refusal ', Code, ': ', MessageText);
  finally
{$IFDEF FPC}
    DynLibs.UnloadLibrary(H);
{$ELSE}
    Winapi.Windows.FreeLibrary(H);
{$ENDIF}
  end;
end;
{$ENDIF}

procedure Run;
{$IFDEF FPC}
var
  Saved: TRuneFpcFloatEnvironment;
{$ELSE}
var
  Saved: TFPUExceptionMask;
{$ENDIF}
begin
{$IFDEF FPC}
  Saved := EnterRuneFpcFloatEnvironment;
{$ELSE}
  Saved := GetExceptionMask;
  SetExceptionMask([Low(TFPUException) .. High(TFPUException)]);
{$ENDIF}
  try
{$IFNDEF RUNE_BRIDGE_STATIC}
    if ParamCount = 2 then
      Negative
    else
{$ENDIF}
      Positive;
  finally
{$IFDEF FPC}
    LeaveRuneFpcFloatEnvironment(Saved);
{$ELSE}
    SetExceptionMask(Saved);
{$ENDIF}
  end;
end;

begin
  try
    Run
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end

end.
