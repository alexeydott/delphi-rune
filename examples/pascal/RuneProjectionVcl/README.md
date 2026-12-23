# Project a VCL form into a Rune window (Win64)

Delphi constructs a normal form from its **compiled, trusted DFM**. The form is never shown. Its button, edit and checkbox handlers remain ordinary VCL code; Rune draws the only visible window. This example is a projection, not an embedded native child and not an importer for arbitrary DFM files.

```pascal
Controller := TRuneHostController.Create(Self);
PrepareVclProjectionLayout(Blueprint);
LoadVclForm(Controller, Blueprint, '', rpmResponsive);  // geometry and typed events
Controller.RunStandalone('VCL DFM projected by Rune', 510, 300);
```

Editing the field, toggling the checkbox or pressing **Apply** updates the hidden VCL document. An authored model notification calls `Controller.SetText('Details', Blueprint.Details.Caption)` to publish its result without rebuilding the tree. There is no event trampoline or global application hook. Explicit controller routes take precedence; an event for a retired, hidden, protected or disabled source control cannot escape to the app fallback. A failed replacement preserves the preceding document and receiver. A successful ordinary `LoadTree` detaches the previous projection. Keep the source form alive while its commands should work.

For one-way serialization use `SerializeVclFormToRuneJson(Blueprint)`. `TVclRuneProjection` also exposes diagnostics, exact wire IDs, original names and source paths. A scope namespaces the **entire document**. It does not fix duplicate names within one form, including controls from different frames: every wire ID in the snapshot must be unique. Reproject after changing hierarchy; editing or checking does not require a rebuild.

### Native behavior and close ownership

* A projected single-line edit reports committed text. It cannot replay VCL pre-input filters (`OnKeyPress`, `OnKeyDown`, `OnKeyUp`). Custom key handling, `KeyPreview`, focus handlers, and an explicit initial active control are rejected instead of silently ignored.
* Stock tab navigation works for the supported interactive controls. Disabling a normally interactive tab stop, making a panel a tab stop, or changing the relative traversal order away from the projected tree is rejected. Numeric gaps and nonfocusable siblings are not failures. Reproject after changing source navigation.
* An attached main menu, popup menu or context-menu handler is unsupported. An unassigned nonvisual menu is not part of the tree. Use Rune menu or ribbon commands for a Rune window. In mnemonic-aware captions `&&` becomes a literal ampersand and an unescaped mnemonic is rejected. Edit text is never interpreted as a caption.
* A user close request consults the live blueprint's virtual `CloseQuery` and the controller's optional `OnCloseQuery`. Either can veto it. The projection never closes, hides or frees the source form; an assigned native `OnClose` cannot be replayed and is rejected. Assigning it after projection vetoes a close request while it is present, without running the native `OnClose` body. If the source destroys itself during its query that attempt is refused. When the weak source is already gone, a later close can proceed unless the controller vetoes it. Explicit controller shutdown is not a user close request.
* `SerializeVclFormToRuneJson` only produces a snapshot. It installs no event receiver or close policy. Use `LoadVclForm` for the live connection.

Unsupported semantics reject the entire snapshot. Diagnostics identify the source class, component name, structural path and property where available; they do not include caption or field contents.

### Responsive VCL layout

```pascal
PrepareVclProjectionLayout(Blueprint); // explicit VCL owner operation, not serialization
LoadVclForm(Controller, Blueprint, '', rpmResponsive);
```

Preparation realizes the hidden native container client HWNDs and eligible measured-height Edit HWNDs, and settles deferred docking. It does not show the form or pump messages; ordinary VCL creation and sizing handlers can run. Keep the source alive throughout the call. The responsive serializer only reads current bounds and rejects unprepared clients, active layout transactions and unsupported settings. Already prepared live forms do not need this step again unless native geometry or required measured-height inputs change.

Supported controls: form, plain panel, label, plain nonmodal push button, single-line nonpassword edit and two-state checkbox. Geometry supports standard top/bottom/left/right/client docking, container padding and docked margins, and an undocked control anchored to the near edge, far edge or both on each axis. Rune supplies the actual widget style. For a prepared exact stock single-line TEdit, VCL AutoSize may supply the measured height when the border is single, the control is undocked and there is exactly one vertical anchor. Width may stretch; Rune does not continuously remeasure it. This narrow measured-height case is not general native AutoSize support. The adapter does not emulate constraints, custom resize/docking code, mirrored or scrolled native layout, native border/bevel metrics, mnemonic/default commands, or a negative client area after docking strips consume the window. Unsupported standard properties produce diagnostics rather than approximate behavior. Layout-changing subclass code outside observable properties is not transferred. A registered native action-list shortcut reachable from this form is rejected, not forwarded. See [VCL migration](../../../docs/VCL-MIGRATION.md#3-project-a-simple-existing-dfm) for primary/secondary shortcut and event scope. See the full source checkout's [native vs. rendered geometry test](../../../tests/acceptance/projection/vcl/README.md).

Run the EXE without arguments for the example; it creates no report in the working directory. `--self-test OUTPUT` runs the independent typed-API checks and emits two 510?300 reference PNGs and a state file. `--gui OUTPUT` emits GUI acceptance evidence for the same scene. The normal demo uses responsive geometry: resize the window to stretch the edit and keep Apply at its right edge. Pass `--fixed` to compare the original fixed snapshot, or `--responsive` to select the default explicitly. Either option can be combined with an acceptance run. The separate differential fixture tests a larger nested DFM.
