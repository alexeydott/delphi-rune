// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionFamiliesGuiLcl;
{$mode delphi}{$H+}
uses cthreads, cwstring, Interfaces, Forms, RuneProjectionFamiliesGuiForm;
begin
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TRuneFamilyGuiForm, FamilyForm);
  Application.Run
end.
