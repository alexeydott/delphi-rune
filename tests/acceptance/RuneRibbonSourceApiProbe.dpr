// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonSourceApiProbe;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IFDEF FPC} SysUtils, {$ELSE} System.SysUtils, {$ENDIF}
  RuneBridge,RuneControls,RuneRibbonSources,RuneHostController
{$IFNDEF FPC},RuneVclRibbonSources{$ENDIF};
var C:TRuneHostController;R:TRuneRibbonSourceDateReadback;
begin
  try
    R:=Default(TRuneRibbonSourceDateReadback);
    if (R.SourceToken<>0) or(R.Value.Kind<>rckEmptyCivil) or(Ord(rsoDeclined)<>0) then
      raise Exception.Create('Unexpected default source receipt values');
    C:=TRuneHostController.Create(nil);
    try
      if C.RibbonSourceClaimBlocked or C.RibbonSourceNewBusinessBlocked or C.CallbackActive then
        raise Exception.Create('Idle controller source guard');
      if C.BeginOwnerCellSourceTurn('unclaimed',1) then raise Exception.Create('Alien owner-cell turn');
      C.EndOwnerCellSourceTurn('unclaimed',1);
      if C.CallbackActive or(RuneBridgeLoadedPath<>'') then raise Exception.Create('Pure API probe entered native bridge')
    finally C.Free end;
    Writeln('PASS production Ribbon source dispatcher API; no native library or business')
  except on E:Exception do begin Writeln(E.ClassName,': ',E.Message);Halt(1) end end
end.
