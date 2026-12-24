// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneSignsFmx;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.Classes, System.SysUtils, System.IOUtils, Winapi.Windows,
  FMX.Types, FMX.Forms, FMX.FontManager,
  RuneDemoRenderMode in '..\shared\RuneDemoRenderMode.pas', RuneDemoFmxRenderer in '..\shared\RuneDemoFmxRenderer.pas',
  RuneSignCatalog in '..\shared\RuneSignCatalog.pas',
  RuSignsFmxUiFont in 'RuSignsFmxUiFont.pas',
  RuSignsFmxDrawing in 'RuSignsFmxDrawing.pas',
  RuSignsFmxPrivateFace in 'RuSignsFmxPrivateFace.pas',
  RuSignsFmxVerify in 'RuSignsFmxVerify.pas',
  RuSignsFmxView in 'RuSignsFmxView.pas'
{$IFDEF AUTOPILOT}, Autopilot.Bridge.Fmx{$ENDIF};

var
  Assets, FontName, CatalogName, Output, ErrorFile, UiFamily: string;
  Headless, ForcePrivate: Boolean;
  Renderer: TDemoRenderer;

procedure ReadArgs;
var
  I: Integer;
  function Value: string;
  begin
    Inc(I);
    if I > ParamCount then
      raise EArgumentException.Create('A filename or directory is required for ' + ParamStr(I - 1));
    Result := ParamStr(I)
  end;

begin
  Assets := DefaultSignAssetDir;
  I := 1;
  while I <= ParamCount do
  begin
    if TryRendererSwitch(ParamStr(I), Renderer) then
    begin
    end
    else if SameText(ParamStr(I), '--assets') then
      Assets := Value
    else if SameText(ParamStr(I), '--font') then
      FontName := Value
    else if SameText(ParamStr(I), '--catalog') then
      CatalogName := Value
    else if SameText(ParamStr(I), '--verify-render') then
    begin
      Headless := True;
      Output := Value
    end
    else if SameText(ParamStr(I), '--explicit-private') then
      ForcePrivate := True
    else if SameText(ParamStr(I), '--error-log') then
      ErrorFile := Value
    else
      raise EArgumentException.Create('Unknown switch: ' + ParamStr(I));
    Inc(I);
  end;
  if FontName = '' then
    FontName := TPath.Combine(Assets, 'RuSignsFont-Regular.ttf');
  if CatalogName = '' then
    CatalogName := TPath.Combine(Assets, 'signs-catalog.json');
end;

procedure Run;
var
  C: TRuneSignCatalog;
  Form: TRuSignsFmxForm;
  FontStream: TBytesStream;
  Probe: TSignPaintCheck;
begin
  ReadArgs;
  if Headless and (Renderer <> drDefault) then
    raise EArgumentException.Create('Renderer switches apply to the GUI only, not --verify-render');
  ConfigureFmxRenderer(Renderer);
  Application.Initialize;
  C := TRuneSignCatalog.Create(FontName, CatalogName);
  try
    UiFamily := LoadPrivateUiFont(TPath.Combine(ExtractFilePath(ParamStr(0)), 'Inter-Regular.ttf'), ForcePrivate);
    FontStream := TBytesStream.Create(C.FontBytes);
    try
      if not TFontManager.IsSupported or not TFontManager.AddCustomFontFromStream(FontStream) or not TFontManager.HasCustomFont(C.Family) then
        raise ERuneSignAssetError.Create('Failed to load private font "' + C.Family + '" from ' + C.FontPath);
    finally
      FontStream.Free
    end;
    ConfigurePrivateFace(C.Family, ForcePrivate);
    Probe := CheckSignPaint(C, 0);
    if not Probe.SameInk and not ExplicitPrivateFace then
    begin
      { Some Windows FMX canvases cannot apply the private font's GSUB.
        Ask DirectWrite for the verified private face instead of showing digits. }
      ConfigurePrivateFace(C.Family, True);
      Probe := CheckSignPaint(C, 0);
    end;
    if not Probe.SameInk then
      raise ERuneSignAssetError.Create('Cannot render the private RuSignsFont ligatures on this Windows system');
    if Headless then
    begin
      if not VerifyFmxSigns(C, Output) then
        ExitCode := 2;
      Exit
    end;
    Form := TRuSignsFmxForm.CreateSpecimen(nil, C, UiFamily);
    try
      Application.Title := 'RuSignsFont · FMX';
      Application.MainForm := Form;
      Form.Show;
{$IFDEF AUTOPILOT}Autopilot.Bridge.Fmx.StartBridge; {$ENDIF}
      Application.Run;
    finally
      Form.Free
    end;
  finally
    ClosePrivateFace;
    C.Free
  end;
end;

begin
  try
    Run
  except
    on E: Exception do
    begin
      ExitCode := 1;
      if ErrorFile <> '' then
        try
          TFile.WriteAllText(ErrorFile, E.ClassName + ': ' + E.Message, TEncoding.UTF8);
        except
          OutputDebugString(PChar(E.Message))
        end;
      if not Headless then
        MessageBox(0, PChar(E.Message), 'RuSignsFont · FMX', MB_OK or MB_ICONERROR);
    end
  end;

end.
