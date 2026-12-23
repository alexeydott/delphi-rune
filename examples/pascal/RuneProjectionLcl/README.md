# Project a Lazarus form into Rune

`RuneProjectionLcl` displays a standalone Rune window, not a native GTK child surface. The normally compiled LFM stays hidden. Its Lazarus `TEdit.OnChange`, `TCheckBox.OnChange`, and `TButton.OnClick` remain the application logic. Native form and control instances remain owned by the application.

The default **responsive** layout stretches the editor and retains the Apply button against the right edge. Pass `--responsive` explicitly if desired. Applications that need a fixed snapshot can pass `rpmFixed` to the same SDK helper. Without other arguments the program launches without writing a report.

```pascal
LoadLclForm(Host, Blueprint, '', rpmResponsive);
Host.RunStandalone('LCL LFM projected by Rune', 510, 300);
```

`LoadLclForm` validates before replacing the controller's current document. It binds supported events to the current source generation; no manual event forwarding or string dispatch is needed. The compiled source's application-level change notification calls `Host.SetText` to update the visible status label. Protected edits and unsupported layouts fail with structured diagnostics instead of silently changing behavior.

Build with the project's optional Lazarus GTK2/X11 support. For automated tests, `--self-test OUT` runs negative and CPU-render checks; `--gui OUT` opens the same actual Rune window with opt-in evidence output. This is an LCL GTK2/X11 example, not Qt or Wayland support. See [projection support](../../../docs/PROJECTION.md) for the exact control and layout subset.
