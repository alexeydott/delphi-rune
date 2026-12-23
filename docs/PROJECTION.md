# Reference form projection: shared model

`RuneProjection.pas` is a common Delphi and FPC writer for an already instantiated, trusted visual tree. It reads no DFM/LFM file, calls no component constructor or event, and owns no native window or live reference. It is **not** the same as native control embedding. The caller and the toolkit adapters retain all source objects.

- Supported node kinds: form, panel (plain layout), label, button, ordinary single-line edit, and two-state checkbox. A plain panel is a container, not a promise to reproduce VCL/LCL paint or border styles.
- Geometry is the resolved local parent-client rectangle in DIPs for one reference size. Responsive geometry is an explicit opt-in described below. The shared writer does not implement tab order, owner-draw, images, menus, event dispatch or tool-specific bindings. Such features need their own adapter/behavior contracts. No rasterized substitute or placeholder is emitted.
- IDs are exact on the wire. `RuneProjectionId(scope, sourceName, structuralPath)` preserves a plain ASCII component name and percent-encodes UTF-8 for reserved or non-ASCII name characters. `FrameA/Apply` and `FrameB/Apply` identify separate owner scopes. An unnamed node uses a reserved `@` prefix plus its encoded structural path; its ID can change on structural edits. Do not use localized captions as keys.
- Call `SetSource(node, sourceName, sourcePath)` on each accepted node to retain the original Unicode identity and exact wire ID in the in-memory index. `SourceInfo` never serializes the path. `FindWireId` returns a node only for the **exact** spelling; wire IDs are rejected at construction if their ASCII-case variants collide. Two UTF-8 byte sequences are never silently collapsed by Windows/FPC locale folding.
- Rejections are structured: `Code`, `Path`, `SourceClass`, `PropertyName`, `MessageText`. Inspect `DiagnosticCount`/`Diagnostics[]`. `Reject` aggregates errors; invalid core calls raise `ERuneSerializationError`. A rejected document can never publish partial JSON. Pass no secrets to diagnostics. In particular, adapters must reject password/hidden-echo editors **before** reading their Text and reject unsupported tri-state or owner-drawn controls.
- Reference limits: finite geometry within ±1,048,576 DIPs, nonnegative extents, 32,768 nodes, 60 nested nodes including root, 4,096 encoded bytes per ID, 16 MiB serialized UTF-8, 256 retained diagnostics. Ordinary edit length uses UTF-16 code units; no independent cap when zero. No NUL or isolated surrogate may enter a property. A bounded ASCII JSON writer escapes non-ASCII text into standard Unicode escapes; decoding restores the original text, including supplementary characters. The writer does not read process-wide locale settings for the decimal separator.

## Responsive layout (explicit opt-in)

Use `rpmFixed` for a reference-size snapshot (the default). `rpmResponsive` lets a toolkit adapter describe **only the layout properties it understands**. Both modes start with the already resolved, parent-client rectangles in logical 96-DPI units. The root marker `fmx_layout:true` selects the existing Rune window layout engine; it does not create an FMX application, call the native toolkit on resize, or retain a native window. Fixed snapshots do not allocate or serialize the layout side table.

- A root or a panel with children needs reference width and height of at least 2^-126 DIP (the smallest normal binary32). A smaller positive Pascal Double would become zero or a platform-dependent subnormal when the native renderer reads its binary32 size. A form or panel may specify nonnegative inner padding. Each non-root child explicitly specifies None, Top, Bottom, Left, Right, or Client. Docking can have nonnegative outer margins. All distances are finite DIPs within the same geometry bound as the reference. Ordinary label/button content does not have a projected client area of its own.
- An undocked axis may be anchored to the near edge, the far edge, or both. A near edge fixes position, a far edge follows the parent-size delta, and both stretch and clamp the extent at zero. The two axes are independent. An axis with neither edge is **not** a portable centering contract: VCL/LCL semantics and rounding can differ. Docked controls use their effective dock mask, returned by `RuneProjectionDockAnchors`. The boundary is the source parent, not the top-level window.
- The shared writer deliberately has no `Constraints.MinWidth`, `MaxHeight`, automatic child-sizing, object-to-object anchors, custom docking or toolkit style measurement. The **adapter** must issue a structured diagnostic for properties it cannot map; storing a resolved size does not make a missing computation responsive. Do not infer support for toolkit-specific control classes, native constraints, RTL positioning or decorations from an accepted IR.
- In the low-level API call `EnableResponsiveLayout`, add the form and children, and call `SetNodeLayout` for each child. `SetPadding` and `SetMargins` accept `RuneProjectionInsets(L,T,R,B)`. Enablement is idempotent; a missing child layout, invalid dimensions or unrepresentable anchors invalidate the entire document. For a new independently laid-out source snapshot, create a new document rather than modifying already published native UI.
- The existing window layout projects changes from the **immutable reference rectangle**; it does not accumulate rounding from successive resizes. Native pixel rounding at different monitor scales must be tested in the relevant VCL/LCL adapter. Direct headless PNG uses reference geometry and is not an oracle for responsiveness.

## Checks

The following regression tests live in the full source checkout. For executable
source examples included in the SDK, start with the actual
[VCL DFM example](../examples/pascal/RuneProjectionVcl/README.md) or
[LCL LFM example](../examples/pascal/RuneProjectionLcl/README.md).

`RuneProjectionTests.dpr` builds in RAD Studio 23 Win64 and FPC 3.2.2 Linux. Independent `verify_projection.py EXE LIBRARY` parses the executable's `--fixture` output and feeds it to the actual bridge. It verifies the positive fixture and a negative edit-length mutation. It never installs a DLL or displays a window. Compiler outputs and captures are local and must not be packaged. The test project is under `tests/acceptance`; its outputs stay under the ignored project target directory.


The separate `RuneProjectionLayoutTests.dpr` exercises the responsive contract and 16 negative cases. `verify_projection_layout.py RESPONSIVE_EXE FIXED_EXE LIBRARY` verifies the clean wire bytes, all nine anchor combinations, compiled ABI, and unchanged fixed fixture. These are not physical resize measurements; the native VCL/LCL demonstration tests supply the compositor-side geometry oracle.

## Toolkit adapters and a hidden blueprint

The VCL reader lives in `delphi/VclToRuneJson.pas`; the Linux GTK2 Lazarus
reader is `delphi/LclToRuneJson.pas`. Both accept an already-created,
trusted form, use its **resolved parent-client geometry** and retain weak
typed event targets for that snapshot. The standalone window is drawn by
Rune. The toolkit source form remains hidden; this is separate from
[embedding real native controls](EMBEDDED-CONTROLS.md).

```pascal
// A normally constructed hidden form from your trusted DFM resource.
Doc := App.NewDocument;
LoadVclForm(Doc, Blueprint); // Lazarus: LoadLclForm(Doc, Blueprint)
Doc.RunStandalone('Projected document', 510, 300);
```

The helper creates and transfers a generation-bound projection to the controller.
The caller still owns `Blueprint`. An applicable accepted Rune event invokes the
authored native handler once; an invalid, stale or blocked event cannot be routed
a second time. Explicit controller event registrations and Ribbon handlers keep
their precedence. The helper does not replace `OnControlEvent`. A native close request first asks the projected source's close-query handler and then the controller's own close-query handler, if registered. Both can veto closure; an exception or a lost required receiver policy also vetoes it. If the still-live adapter has observed destruction of its blueprint, it allows the source vote on the next close request; stale events remain rejected and the application's query still runs. Source destruction during a query vetoes that request. Explicit controller teardown is not a user close request. For owner-driven
visible changes, patch the current Rune model using `SetText`, `SetChecked`, `SetEnabled`, or
other appropriate control APIs; native property animation is not automatically
mirrored. For a one-shot JSON string without event ownership, use
`SerializeVclFormToRuneJson` or `SerializeLclFormToRuneJson`; the typed projection
classes remain available for diagnostics and direct dispatch. An event rejected by the source does not roll back an edit already made in Rune; the application must publish the accepted value. A stale event target with a changed ancestor must not dispatch.

For responsive projection use `rpmResponsive` explicitly. On VCL, call
`PrepareVclProjectionLayout(Blueprint)` before `LoadVclForm(Doc, Blueprint, '',
rpmResponsive)`. The preparation resolves hidden HWND layout; it may call the
application's native sizing events. Preparation itself never calls `Show`; the caller must keep the blueprint alive and hidden and must not destroy or restructure it from those handlers. The serializer
itself does not create HWNDs or mutate layout; it rejects unprepared responsive
sources. See [the VCL migration guide](VCL-MIGRATION.md) for the opt-in prepared, stock single-line `TEdit.AutoSize=True` case: single border, fixed measured height, undocked with one vertical anchor. It uses the native edit's existing height at the source DPI, not a Rune text measurement. Changing the source font, border or DPI requires a fresh prepared snapshot. This exception does not apply to labels, containers or GTK2. Custom native resize or alignment handlers are not projected. On LCL,
`LoadLclForm(Doc, Blueprint, '', rpmResponsive)` calculates the supported reference
layout read-only from Lazarus's authored anchor baseline, without realizing or
showing the form. Nonzero LCL BorderSpacing, linked AnchorSide targets, custom
ChildSizing and constraints are rejected. GTK2 intrinsic sizing also requires a real widget: in a compiled Lazarus 4.4 form, a stock `TEdit.AutoSize=True` was 21 px tall while hidden at both 96 and 144 DPI, but measured 25 and 32 px after GTK mapped it. A responsive reader must not use that stale height or display the hidden form to measure it. Set `AutoSize=False` and give the edit an explicit height, use fixed projection for the current source bounds, or keep the actual editor native alongside Rune if native measurement is required. Fixed mode remains the default in the
SDK helpers.

The exact supported class family is the common form/panel/label/button/edit/
two-state-checkbox subset. Password or nonnormal echo, unsupported native
filters, hidden/disabled ancestor interactions, invalid IDs or event payloads
and unsupported control classes are rejected explicitly. Neither mode
reproduces arbitrary native styles, control subclasses, tab ordering or
unsupported native layout policies. Review your form's event assignments as well as its control classes. Rebuild the snapshot if the trusted blueprint
structure or source properties change. There is no arbitrary DFM/LFM parser.

### Which native input handlers survive projection?

In both fixed and responsive DFM/LFM projection, a button press calls the source `TButton.OnClick`, an accepted edit change calls `TEdit.OnChange`, and a changed two-state checkbox uses the native setter. This preserves `TCheckBox.OnClick` and, on GTK2/LCL, the checkbox's `OnChange` as well. A native form's `OnCloseQuery` is a separate close policy; it is not a click.

An exact stock `TLabel`, `TButton`, `TEdit` or `TCheckBox` can also publish an assigned `OnMouseEnter` and/or `OnMouseLeave`. A real crossing of that leaf calls the corresponding original handler with the source control as `Sender`. Moving within the same leaf does not re-enter it; a hover is not a click, an OS coordinates callback, or a change to the hidden control's native mouse state. Only the directions assigned when the snapshot was loaded are bound. Reload after adding a new direction. If a target is hidden, disabled, retired or reparented, the old route does not call it. An explicit matching controller registration still takes precedence; ancillary pointer stream messages do not spill into the application's fallback handler.

Supported Tab traversal does not guarantee native selection-on-focus or
caret placement. On an LCL/GTK2 stock edit with `AutoSelect=True`, moving
keyboard focus back to the edit selects its existing text natively; the
tested projected edit did not automatically select all. Do not rely on
native `AutoSelect` semantics in a projection. Keep the real editor native
if the application requires that behavior.

The projected edit's `MaxLength` is measured in **UTF-16 code units**. With
`MaxLength=2`, a native GTK2 edit accepted `A` followed by U+1F319 (two
Unicode scalar values); the same projected edit rejected the supplementary
character because the combined text occupies three UTF-16 code units. This
is the wire contract, not GTK's native length accounting. Revisit limits and
acceptance checks when migrating Unicode input, or keep the native editor
when its exact limit is required.

The projection forwards these commands and leaf boundaries, **not** the toolkit's raw mouse, drag or docking stream. In both fixed and responsive mode, an assignment to an unrepresentable handler in the following table blocks publication. The diagnostic identifies both the source path and the property.

| Toolkit | Rejected assignments |
| --- | --- |
| VCL and GTK2/LCL | `OnClick` on a form, panel, label or edit; `OnDblClick` on any supported class. |
| VCL and GTK2/LCL | `OnMouseEnter` and `OnMouseLeave` on a form or panel. Moving from the panel's own background onto a child leaves the native panel's direct hit area, but Rune still considers the ancestor hovered. |
| VCL and GTK2/LCL | `OnMouseDown`, `OnMouseUp`, `OnMouseMove`, `OnMouseWheel`, `OnMouseWheelUp`, `OnMouseWheelDown`; `OnStartDrag`, `OnEndDrag`, `OnDragOver`, `OnDragDrop`. |
| Both; toolkit exposure differs | `OnStartDock`, `OnEndDock`, `OnDockDrop`, `OnDockOver`, `OnGetSiteInfo`, `OnUnDock`. On VCL the last four apply to windowed controls. |
| VCL only | `OnMouseActivate`. |
| GTK2/LCL only | `OnMouseWheelHorz`, `OnMouseWheelLeft`, `OnMouseWheelRight`; `OnGetDockCaption` on a stock `TPanel`, and `OnDropFiles` on a stock `TForm`. |

Apart from `OnClick` and `OnDblClick`, RAD Studio 23 VCL publishes 81 class/property pairs across 19 named callbacks on the six accepted stock classes; Lazarus 4.4 GTK2/LCL publishes 93 across 23. In each mode and toolkit, eight pairs are the two supported leaf boundaries on four classes. The other 73 VCL or 85 LCL assignments are rejected. These are configuration and routing checks, not a claim that OS drop or docking gestures are forwarded.

For example, adding `OnMouseDown` to an edit *after* publication blocks its next mapped change; adding it to a parent blocks the corresponding change from its descendant. It does not create a new Rune gesture. These checks are not a general audit of native lifecycle, touch, owner-draw or third-party events. If existing code depends on pointer coordinates, a drag object or a docking decision, keep that control native alongside a [Rune surface](EMBEDDED-CONTROLS.md), or expose an equivalent application command explicitly in Rune.

### Registered native keyboard shortcuts

Projection does not run the hidden form's native action-list keyboard
dispatcher. Both fixed and responsive projection refuse a relevant registered
`TCustomAction` with a nonzero primary `ShortCut` or any individually decoded
nonzero entry in `SecondaryShortCuts`, even when the action is disabled. A
stock empty or all-zero secondary list does not install a shortcut.

- VCL checks action lists (including action managers) reached by recursively
  following component ownership from the form, and the actions actually
  registered in those lists. An action can have an owner outside the form.
- GTK2/LCL checks the form's actual native list registration, not arbitrary
  ownership recursion. A registered external list is checked; an unrelated
  unregistered list is not. A registered custom action whose secondary
  shortcut descriptor is unpublished or changed from the stock `TAction`
  descriptor is refused without calling an unknown getter.

A failed publication leaves the preceding document intact. Adding such a
registration or shortcut after publication blocks subsequent mapped source
events while the unsupported state remains. Removing it allows the existing
valid routes again; reload after changing projected properties or hierarchy.
Ordinary action-linked buttons without conflicting registered shortcuts or
unsupported action updates retain their supported click route. This is not a general keyboard mapping:
keep native action dispatch on a native form with an
[embedded Rune surface](EMBEDDED-CONTROLS.md), or make explicit Rune-owned
application commands.

### Native action updates

A hidden projected form does not run the native visible action-client idle
update loop. Both fixed and responsive projection reject a mapped control
with an actual linked action whose `OnUpdate` is assigned. For a linked
VCL `TCustomAction` or LCL `TContainedAction`, a handler on its actual action
list or on `Application.OnActionUpdate` also blocks publication. The list
can be externally owned. These checks do not reject an unlinked action
without a conflicting native shortcut, or an application update handler
when there is no corresponding linked action client.

The diagnostics identify the mapped source and the actual unsupported
property: `Action.OnUpdate`, `Action.ActionList.OnUpdate` or
`Application.OnActionUpdate`. An initially disabled action is not exempt:
its native update could later enable it. A failed publication preserves the
previous document.

If an unsupported update is assigned or a mapped client is relinked after
publication, captured mapped source events fail closed without falling
through to a generic application handler. This includes an edit to another
mapped control, which could drive an action's enabled rule. Removing the
unsupported dependency restores the existing valid routes. This is a
capability check for the documented handler assignments, not an emulation
of native action update dispatch or a general audit of custom action
overrides and application hooks.

Keep the real native action-update loop on a hybrid form, or compute
application command state in Pascal and explicitly publish updates
(`Doc.SetEnabled`, `Doc.SetText`, or a typed Ribbon state update).
