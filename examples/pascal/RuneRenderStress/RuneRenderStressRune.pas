// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRenderStressRune;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneRenderStressModel;

/// <summary>Run only the native Rune window, lazily loading its sibling bridge.</summary>
procedure RunStressRune(const Options: TStressOptions);

implementation

uses RuneDemoRenderMode,
  System.SysUtils, System.Math, System.IOUtils, Winapi.Windows, RuneBridge, RuneTheme,
  RuneErrors;

const
  StressBridgeName = 'rune_bridge.dll';
  StressProtocolVersion = 2;
  RenderAutoFlag = 1;
  InitialLoadFlag = 2;
  FromAddressUnchangedReference = $00000004 or $00000002;

type
  TStressVersion = function: Cardinal; cdecl;
  TRunStress = function(Host: PRuneHost; TitleUtf8: PAnsiChar;
    Width, Height, Rows, Cols, Flags: Cardinal): Integer; cdecl;
  TRunStressTrace = function(Host: PRuneHost; TitleUtf8: PAnsiChar;
    Width, Height, Rows, Cols, Flags: Cardinal; TraceUtf8: PAnsiChar): Integer; cdecl;

function GetLoadedModule(Flags: DWORD; NameOrAddress: Pointer; out Lib: HMODULE): BOOL; stdcall;
  external 'kernel32.dll' name 'GetModuleHandleExW';

function OwnExport(Module: HMODULE; const EntryName: AnsiString): Pointer;
var OwnerModule: HMODULE;
begin
  Result := GetProcAddress(Module, PAnsiChar(EntryName));
  if Assigned(Result) and
    (not GetLoadedModule(FromAddressUnchangedReference, Result, OwnerModule) or
     (Module <> OwnerModule)) then Result := nil;
end;

procedure RunStressRune(const Options: TStressOptions);
var
  Requested, Loaded: string;
  Host: PRuneHost;
  Module: HMODULE;
  Version: TStressVersion;
  Symbol: Pointer;
  Start: TRunStress;
  StartTrace: TRunStressTrace;
  EntryName: AnsiString;
  Flags: Cardinal;
  Scene, Title, Trace: UTF8String;
  FpuMask: TFPUExceptionMask;
begin
{$IFDEF RUNE_BRIDGE_STATIC}
  raise EBridgeLoadError.CreateStatus('Rune stress bridge', RUNE_LOAD_UNSUPPORTED,
    'The standalone stress requires the dynamic bridge loader');
{$ENDIF}
  Requested := Options.BridgePath;
  if Requested = '' then
    Requested := TPath.Combine(ExtractFilePath(ParamStr(0)), StressBridgeName);
  if not FileExists(Requested) then
    raise EBridgeLoadError.CreateStatus('Rune stress bridge', RUNE_LOAD_NOT_FOUND,
      'Required standalone library not found: ' + Requested);
  // CLI policy has precedence without mutating the parent process or the FMX branch.
  ConfigureRuneRenderer(Options.Renderer);

  FpuMask := GetExceptionMask;
  SetExceptionMask([Low(TFPUException)..High(TFPUException)]);
  try
    LoadBridgeLib(Requested);
    Loaded := RuneBridgeLoadedPath;
    if (Loaded = '') or not GetLoadedModule($00000002, PChar(Loaded), Module) then
      raise EBridgeLoadError.CreateStatus('Rune stress bridge', RUNE_LOAD_OPEN_FAILED,
        'Could not identify the loaded module: ' + Loaded);
    Symbol := OwnExport(Module, 'rune_bridge_stress_protocol_version');
    if not Assigned(Symbol) then
      raise EBridgeLoadError.CreateStatus('Rune stress bridge', RUNE_LOAD_MISSING_EXPORT,
        'This Delphi stand requires the virtual-grid stress bridge protocol 2: ' + Loaded);
    Version := TStressVersion(Symbol);
    if Version() <> StressProtocolVersion then
      raise EBridgeLoadError.CreateStatus('Rune stress bridge', RUNE_LOAD_UNSUPPORTED,
        'Incompatible stress bridge protocol; expected version 2: ' + Loaded);
    if Options.TracePath = '' then
      EntryName := 'rune_bridge_run_stress'
    else
      EntryName := 'rune_bridge_run_stress_with_trace';
    Symbol := OwnExport(Module, EntryName);
    if not Assigned(Symbol) then
      raise EBridgeLoadError.CreateStatus('Rune stress bridge', RUNE_LOAD_MISSING_EXPORT,
        'Missing own export ' + string(EntryName) + ': ' + Loaded);

    Host := rune_host_create(nil, nil);
    if Host = nil then
      raise ERuneBridgeError.CreateStatus('Create stress host', RUNE_RUNTIME_ERROR);
    try
      // Fixed reference palette; this standalone benchmark is not a desktop theme demo.
      SetRuneTheme(Host, rtmDark);
      Scene := BuildStressScene(Options.Grid);
      CheckRune('Create stress scene', rune_bridge_load_tree(Host, PAnsiChar(Scene)));
      Flags := 0;
      if Options.Renderer=drAuto then Flags := Flags or RenderAutoFlag;
      if Options.Load then Flags := Flags or InitialLoadFlag;
      Title := 'Rune Render Stress - Rune';
      if Options.TracePath = '' then
      begin
        Start := TRunStress(Symbol);
        CheckRuneWindow(Start(Host, PAnsiChar(Title), StressWidth, StressHeight,
          Options.Grid.Rows, Options.Grid.Cols, Flags));
      end
      else
      begin
        StartTrace := TRunStressTrace(Symbol);
        Trace := UTF8String(Options.TracePath);
        CheckRuneWindow(StartTrace(Host, PAnsiChar(Title), StressWidth, StressHeight,
          Options.Grid.Rows, Options.Grid.Cols, Flags, PAnsiChar(Trace)));
      end;
    finally
      rune_host_destroy(Host);
    end;
  finally
    SetExceptionMask(FpuMask);
  end;
end;

end.

