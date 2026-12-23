# Project a Lazarus form into Rune

`RuneProjectionLcl` displays a standalone Rune window, not a native GTK child surface. The normally compiled LFM stays hidden. Its Lazarus `TEdit.OnChange`, `TCheckBox.OnChange`, and `TButton.OnClick` remain the application logic. Native form and control instances remain owned by the application.

The default **responsive** layout stretches the editor and retains the Apply button against the right edge. Pass `--responsive` explicitly if desired. Applications that need a fixed snapshot can pass `rpmFixed` to the same SDK helper. Without other arguments the program launches without writing a report.

```pascal
LoadLclForm(Host, Blueprint, '', rpmResponsive);
Host.RunStandalone('LCL LFM projected by Rune', 510, 300);
```

`LoadLclForm` validates before replacing the controller's current document. It binds supported events to the current source generation; no manual event forwarding or string dispatch is needed. The compiled source's application-level change notification calls `Host.SetText` to update the visible status label. Protected edits and unsupported layouts fail with structured diagnostics instead of silently changing behavior.

Build with the project's optional Lazarus GTK2/X11 support. For automated tests, `--self-test OUT` runs negative and CPU-render checks; `--gui OUT` opens the same actual Rune window with opt-in evidence output. This is an LCL GTK2/X11 example, not Qt or Wayland support. See [projection support](../../../docs/PROJECTION.md) for the exact control and layout subset.


### Native input and close behavior

Supported controls use the same keyboard traversal order as their projected tree. A button or checkbox uses its caption as plain display text: write `Save && send` for a literal ampersand. A label with `ShowAccelChar=False` keeps its caption verbatim. Authored mnemonics (such as `&Save`), label `FocusControl`, keyboard filters (including UTF-8 input), enter/exit handlers, and attached main or popup menus are rejected rather than silently ignored. An unused menu component does not affect the form.

A user closing the standalone window asks the live source form's `CloseQuery`, followed by the document's own close policy. Either may veto. The adapter does not invoke `Form.Close`, synthesize `OnClose`, or destroy the blueprint. If the application has already destroyed the blueprint, only the document policy applies; destruction during a query vetoes that attempt. Rebuild the projection after changing names, parents, traversal, or projected properties. Events addressed to a removed or reparented control cannot call a replacement at the same tree position.

Rejected input reports a component class, name when known, structural path and property. The diagnostic does not include field contents. Inspect `TLclRuneProjection.Diagnostics` for the full list.
