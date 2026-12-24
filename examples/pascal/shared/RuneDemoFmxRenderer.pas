// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneDemoFmxRenderer;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneDemoRenderMode;

/// <summary>Configure FMX canvas selection before Application.Initialize.
/// CPU requests GDI+, GPU requests hardware Direct2D, Auto preserves FMX platform fallback.</summary>
procedure ConfigureFmxRenderer(Mode: TDemoRenderer);

implementation

uses FMX.Types;

procedure ConfigureFmxRenderer(Mode: TDemoRenderer);
begin
  case Mode of
    drCpu:
      begin
        GlobalUseDX := True;
        GlobalUseDXSoftware := True;
        GlobalUseDirect2D := False;
        GlobalUseGPUCanvas := False;
      end;
    drGpu:
      begin
        GlobalUseDX := True;
        GlobalUseDXSoftware := False;
        GlobalUseDirect2D := True;
        GlobalUseGPUCanvas := False;
      end;
  end; { default and Auto intentionally leave platform policy untouched }
end;

end.
