// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneCompareFmx;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses RuneDemoRenderMode in '..\shared\RuneDemoRenderMode.pas', RuneDemoFmxRenderer in '..\shared\RuneDemoFmxRenderer.pas', System.SysUtils, System.IOUtils, Winapi.Windows, FMX.Types, FMX.Forms,
  FMX.FontManager,
  RuneCompareTrace in '..\shared\RuneCompareTrace.pas', RuneCompareScene in '..\shared\RuneCompareScene.pas';

procedure Run;
var
  Opt: TCompareOptions;
  T: TCompareTrace;
  Form: TCompareForm;
  A, B: Int64;
  Registered: Boolean;
begin
  Opt := ReadCompareOptions('fmx');
  T := TCompareTrace.Create(Opt.TracePath, 'fmx');
  try
    try
      T.Meta('build_scope', 'FMX form and authored retained controls; initial layout/style/paint may be deferred until shown');
      if Opt.Tiles then
        T.Meta('profile', 'tiles')
      else
        T.Meta('profile', 'labels');
      T.Meta('model_nodes', '800');
      EnableCompareDpi;
      ConfigureFmxRenderer(Opt.Renderer);
      A := CompareClock;
      Application.Initialize;
      B := CompareClock;
      T.Stage('toolkit_init', A, B);
      Registered := TFile.Exists(Opt.FontPath) and TFontManager.IsSupported and TFontManager.AddCustomFontFromFile(Opt.FontPath) and TFontManager.HasCustomFont('Inter');
      if Registered then
        T.Meta('font', 'Inter Regular; FMX private font collection verified')
      else
        raise EInvalidOpException.Create('Exact Inter Regular could not be registered in FMX: ' + Opt.FontPath);
      begin
        A := CompareClock;
        Form := TCompareForm.CreateFixture(T, True, Opt.Tiles, Opt.TracePath = '', Opt.Load);
        try
          B := CompareClock;
          T.Stage('fmx_controls', A, B);
          T.Build(A, B);
          Application.MainForm := Form;
          Form.Show;
          if Opt.PostedWheel then
          begin
            Form.InstallPostedWheel;
            T.Meta('wheel_route', 'addressed Win32 screen coordinate to real FMX TVertScrollBox.MouseWheel');
            T.Meta('button_route', 'addressed release position via FMX MouseMove then normal WM_LBUTTONUP')
          end
          else
            T.Meta('wheel_route', 'FMX platform hit-test via global cursor');
          Application.Run;
          if Form.StepFailed then
            ExitCode := 1;
        finally
          Form.Free
        end;
      end;
    except
      on E: Exception do
      begin
        T.Error(E.ClassName + ': ' + E.Message);
        raise
      end
    end;
  finally
    try
      T.Flush
    finally
      T.Free
    end
  end;
end;

begin
  try
    Run
  except
    on E: Exception do
    begin
      CompareFailure(E.ClassName + ': ' + E.Message);
      ExitCode := 1
    end
  end;

end.