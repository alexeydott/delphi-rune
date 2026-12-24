// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneMvvmDebtGuiLcl;
{$mode delphi}{$H+}

uses cthreads, cwstring, Interfaces, Forms, RuneMvvmDebtGuiForm;

begin
  Application.Scaled := True;
  Application.Initialize;
  Application.CreateForm(TRuneMvvmDebtForm, DebtForm);
  Application.Run;

end.
