# Project a VCL form into a Rune window (Win64)

Delphi constructs a normal form from its **compiled, trusted DFM**. The form is never shown. Its button, edit and checkbox handlers remain ordinary VCL code; Rune draws the only visible window. This example is a projection, not an embedded native child and not an importer for arbitrary DFM files.

```pascal
Controller := TRuneHostController.Create(Self);
PrepareVclProjectionLayout(Blueprint);
LoadVclForm(Controller, Blueprint, '', rpmResponsive);  // geometry and typed events
Controller.RunStandalone('VCL DFM projected by Rune', 510, 300);
```

Editing the field, toggling the checkbox or pressing **Apply** updates the hidden VCL document. An authored model notification calls `Controller.SetText('Details', Blueprint.Details.Caption)` to publish its result without rebuilding the tree. There is no event trampoline or global application hook. Explicit controller routes take precedence; an event for a retired, hidden, protected or disabled source control cannot escape to the app fallback. A failed replacement preserves the preceding document and receiver. A successful ordinary `LoadTree` detaches the previous projection. Keep the source form alive while its commands should work.

For one-way serialization use `SerializeVclFormToRuneJson(Blueprint)`. `TVclRuneProjection` also exposes diagnostics, exact wire IDs, original names and source paths. Use a scope when distinct components reuse local names. Reproject after changing hierarchy; editing or checking does not require a rebuild.

### Responsive VCL layout

```pascal
PrepareVclProjectionLayout(Blueprint); // explicit VCL owner operation, not serialization
LoadVclForm(Controller, Blueprint, '', rpmResponsive);
```

Preparation realizes the native **container** client HWNDs and settles deferred docking. It does not show the form or pump messages; ordinary VCL creation and sizing handlers can run. Keep the source alive throughout the call. The responsive serializer only reads current bounds and rejects unprepared clients, active layout transactions and unsupported settings. Already prepared live forms do not need this step again.

Supported controls: form, plain panel, label, plain nonmodal push button, single-line nonpassword edit and two-state checkbox. Geometry supports standard top/bottom/left/right/client docking, container padding and docked margins, and an undocked control anchored to the near edge, far edge or both on each axis. Rune supplies the actual widget style. This is not an emulator for native AutoSize, constraints, custom resize/docking code, mirrored or scrolled native layout, native border/bevel metrics, mnemonic/default commands, or a negative client area after docking strips consume the window. Unsupported standard properties produce diagnostics rather than approximate behavior. Layout-changing subclass code outside observable properties is not transferred. See the [native vs. rendered geometry test](../../../tests/acceptance/projection/vcl/README.md).

Run the EXE without arguments for the example; it creates no report in the working directory. `--self-test OUTPUT` runs the independent typed-API checks and emits two 510?300 reference PNGs and a state file. `--gui OUTPUT` emits GUI acceptance evidence for the same scene. The normal demo uses responsive geometry: resize the window to stretch the edit and keep Apply at its right edge. Pass `--fixed` to compare the original fixed snapshot, or `--responsive` to select the default explicitly. Either option can be combined with an acceptance run. The separate differential fixture tests a larger nested DFM.
