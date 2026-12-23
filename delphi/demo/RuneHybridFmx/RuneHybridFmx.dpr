program RuneHybridFmx;

{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
  System.SysUtils, FMX.Forms, RuneEmbeddedFmx,
  {$IFDEF AUTOPILOT}Autopilot.Bridge.Fmx,{$ENDIF} RuneHybridFmxForm;

var Form: THybridFmxForm;
begin
  // The parent and the child use independent renderers: FMX GDI+, Rune's GPU LayerHost.
  ConfigureRuneFmxHostCanvas;
  Application.Initialize;
  Form:=THybridFmxForm.Create(nil);
  try
    Application.MainForm:=Form;
    Form.Show;
{$IFDEF AUTOPILOT}    StartBridge;try{$ENDIF}
    Application.Run;
{$IFDEF AUTOPILOT}    finally StopBridge end;{$ENDIF}
  finally Form.Free end;
end.