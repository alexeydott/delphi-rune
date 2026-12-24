// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionStandardGuiLcl;
{$mode delphi}{$H+}
uses cthreads, cwstring, Interfaces, Forms, RuneProjectionStandardGuiForm;
begin
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TRuneStandardGuiForm, StandardForm);
  Application.Run
end.