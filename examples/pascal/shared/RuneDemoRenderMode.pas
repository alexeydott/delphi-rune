// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneDemoRenderMode;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, Winapi.Windows;

type
  /// <summary>Requested startup renderer. Default preserves the host's default policy.</summary>
  TDemoRenderer = (drDefault, drCpu, drGpu, drAuto);

  /// <summary>Recognize one renderer switch and reject duplicate or conflicting settings.</summary>
function TryRendererSwitch(const Arg: string; var Mode: TDemoRenderer): Boolean;
/// <summary>Parse the entire renderer-only command line, using CPU by default.</summary>
function ReadRuneRenderer: TDemoRenderer;
/// <summary>Canonical name for trace metadata and diagnostics.</summary>
function RendererName(Mode: TDemoRenderer): string;
/// <summary>Set the Rune startup policy before opening the native window. This is process-local.</summary>
procedure ConfigureRuneRenderer(Mode: TDemoRenderer);

implementation

function TryRendererSwitch(const Arg: string; var Mode: TDemoRenderer): Boolean;
var
  Next: TDemoRenderer;
begin
  Result := True;
  if SameText(Arg, '--cpu') then
    Next := drCpu
  else if SameText(Arg, '--gpu') then
    Next := drGpu
  else if SameText(Arg, '--auto') then
    Next := drAuto
  else
    Exit(False);
  if Mode <> drDefault then
    raise EArgumentException.Create('Choose exactly one of --cpu, --gpu, --auto');
  Mode := Next;
end;

function ReadRuneRenderer: TDemoRenderer;
var
  I: Integer;
begin
  Result := drDefault;
  for I := 1 to ParamCount do
    if not TryRendererSwitch(ParamStr(I), Result) then
      raise EArgumentException.Create('Unknown switch: ' + ParamStr(I));
  if Result = drDefault then
    Result := drCpu;
end;

function RendererName(Mode: TDemoRenderer): string;
begin
  case Mode of
    drCpu:
      Result := 'cpu';
    drGpu:
      Result := 'gpu';
    drAuto:
      Result := 'auto';
  else
    Result := 'default'
  end;
end;

procedure ConfigureRuneRenderer(Mode: TDemoRenderer);
var
  Value: string;
begin
  case Mode of
    drGpu:
      Value := 'off'; { GPU renderer directly; no CpuPainter fallback }
    drAuto:
      Value := 'auto';
  else
    Value := 'only'
  end;
  if not SetEnvironmentVariable('RUNE_CPU_FIRST', PChar(Value)) then
    RaiseLastOSError;
  if (Mode = drCpu) or (Mode = drDefault) then
    if not SetEnvironmentVariable('WGPU_ADAPTER_NAME', nil) and (GetLastError <> ERROR_ENVVAR_NOT_FOUND) then
      RaiseLastOSError;
end;

end.
