// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneOwnerEditorBindingCompileProbe;
{$APPTYPE CONSOLE}
uses System.SysUtils, RuneVclOwnerEditorSources;
begin
  // Compile and link the actual Win64 VCL adapter unit, no form/host/input.
  if (TRuneVclOwnerEditorHost.ClassName = '') or (TRuneVclOwnerEditorBinding.ClassName = '') then
    raise Exception.Create('Owner editor VCL types unavailable');
  Writeln('PASS actual owner-editor VCL adapter classes');
end.
