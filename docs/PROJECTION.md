# Reference form projection: shared model

`RuneProjection.pas` is a common Delphi and FPC writer for an already instantiated, trusted visual tree. It reads no DFM/LFM file, calls no component constructor or event, and owns no native window or live reference. It is **not** the same as native control embedding. The caller and the toolkit adapters retain all source objects.

- Supported reference node kinds: form, panel (plain layout), label, button, ordinary single-line edit, and two-state checkbox. Additional typed terminal families are available through `AddFamilyNode` and explicit family adapters: determinate progress, in-memory PNG image, horizontal slider, number, nullable civil date, keyed combo and radio. A plain panel is a container, not a promise to reproduce native paint, border styles or automatically support other source classes.
- Geometry is the resolved local parent-client rectangle in DIPs for one reference size. Responsive geometry is an explicit opt-in described below. The shared writer does not implement native tab order, owner-draw, menus, event dispatch or tool-specific bindings. Its image family accepts bounded in-memory PNG bytes, not native-window captures, arbitrary image sources or file paths. Such features need their own adapter/behavior contracts. No rasterized substitute or placeholder is emitted.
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

The typed family extension has separate regression consumers under `tests/acceptance/mvvm`:
`RuneProjectionFamilyTests` (pure value, shape and wire checks),
`RuneProjectionFamilyDocumentTests` (legacy byte compatibility, ASCII/tree budgets,
native family reconciliation and generation safety), and
`RuneProjectionFamilyToolkitTests` (exact VCL/LCL source adapters, compound identity
and typed event/refresh failures). Run without arguments for the pure path, or
with `--native <absolute matching bridge library> <existing scratch directory>`
for native checks. The toolkit test needs the selected VCL/LCL runtime; GTK2
can run under Xvfb. The optional native tests render local evidence but do not
install the library or package any test output.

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
their precedence. The helper does not replace `OnControlEvent`. A native close request first asks the projected source's close-query handler and then the controller's own close-query handler, if registered. Both can veto closure; an exception or a lost required receiver policy also vetoes it. If the still-live adapter has observed destruction of its blueprint, it allows the source vote on the next close request; stale events remain rejected and the application's query still runs. Source destruction during a query vetoes that request. Explicit controller teardown is not a user close request. In the default `psExplicit` mode, call `Doc.RefreshProjection` after changing the blueprint, or issue explicit `SetText`, `SetChecked`, `SetEnabled` and other view updates. To refresh the supported source values automatically after an accepted authored event, pass `psAfterSourceEvent`. Native property animation is not observed in either mode. For a one-shot JSON string without event ownership, use
`SerializeVclFormToRuneJson` or `SerializeLclFormToRuneJson`; the typed projection
classes remain available for diagnostics and direct dispatch. An invalid, stale or blocked origin does not run authored behavior or trigger unsafe recapture. Legacy adapter rejections retain the existing explicit-refresh behavior and may remain dirty for the next accepted reconciliation. A differing, validated live family value whose typed source hook returns False is reconciled immediately in `psAfterSourceEvent`; the native optimistic value returns to the unchanged authoritative source. A valid differing family change rejected before the source hook instead restores the last synchronized value only on the exact still-owned native generation and ID, without reading the stale source. In `psExplicit`, call `Doc.RefreshProjection` yourself. A stale event target with a changed ancestor must not dispatch.

For responsive projection use `rpmResponsive` explicitly. On VCL, call
`PrepareVclProjectionLayout(Blueprint)` before `LoadVclForm(Doc, Blueprint, '',
rpmResponsive)`. The preparation resolves hidden HWND layout; it may call the
application's native sizing events. Preparation itself never calls `Show`; the caller must keep the blueprint alive and hidden and must not destroy or restructure it from those handlers. The serializer
itself does not create HWNDs or mutate layout; it rejects unprepared responsive
sources. See [the VCL migration guide](VCL-MIGRATION.md) for the opt-in prepared, stock single-line `TEdit.AutoSize=True` case: single border, fixed measured height, undocked with one vertical anchor. It uses the native edit's existing height at the source DPI, not a Rune text measurement. Changing the source font, border or DPI requires a fresh prepared snapshot. This exception does not apply to labels, containers or GTK2. Custom native resize or alignment handlers are not projected. On LCL,
`LoadLclForm(Doc, Blueprint, '', rpmResponsive)` calculates the supported reference
layout read-only from Lazarus's authored anchor baseline, without realizing or
showing the form. For programmatically constructed LCL forms, set a container's intended
reference bounds before attaching anchored children, as an authored LFM would;
Lazarus's initial container size is part of the anchor baseline, not automatically
corrected by projection. Nonzero LCL BorderSpacing, linked AnchorSide targets, custom
ChildSizing and constraints are rejected. GTK2 intrinsic sizing also requires a real widget: in a compiled Lazarus 4.4 form, a stock `TEdit.AutoSize=True` was 21 px tall while hidden at both 96 and 144 DPI, but measured 25 and 32 px after GTK mapped it. A responsive reader must not use that stale height or display the hidden form to measure it. Set `AutoSize=False` and give the edit an explicit height, use fixed projection for the current source bounds, or keep the actual editor native alongside Rune if native measurement is required. Fixed mode remains the default in the
SDK helpers.

The built-in exact supported class family is the common form/panel/label/button/edit/
two-state-checkbox subset. Explicit [custom leaf adapters](#register-a-custom-leaf-adapter) can opt in additional trusted exact classes; there is no blanket support for toolkit subclasses. Password or nonnormal echo, unsupported native
filters, hidden/disabled ancestor interactions, invalid IDs or event payloads
and unsupported control classes are rejected explicitly. Neither mode
reproduces arbitrary native styles, undocumented subclass behavior, tab ordering or
unsupported native layout policies. Review your form's event assignments as well as its control classes. Rebuild the snapshot if the trusted blueprint
structure, projected layout or unsupported properties change. For supported scalar state use refresh instead. There is no arbitrary DFM/LFM parser.

### Refresh the existing form, or replace its event logic?

```pascal
// RuneProjection supplies rpmFixed and psAfterSourceEvent.
LoadVclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent);
// On Lazarus call LoadLclForm with the same final two arguments.
// A timer or service completion changed the hidden source on the GUI thread:
Blueprint.StatusLabel.Caption := 'Ready';
Doc.RefreshProjection;
```

The source remains authoritative. Refresh covers text on labels, buttons and checkboxes, edit text, checkbox state and supported child Enabled/Visible values. Explicit typed family adapters additionally synchronize determinate progress, PNG bytes (including clear), slider/number values, civil dates, keyed selection and dynamic combo choices. The hidden source form's Visible flag never hides the Rune root. Refresh checks the original control identities; it does not replace the canonical geometry or attach handlers to a replacement object with an old ID. In responsive mode it can accept the separately validated visibility-driven reflow below. A source value accepted unchanged by the edit buffer is not echoed merely to repaint it. A genuine committed family input accepted unchanged by the source likewise does not echo a redundant input patch. All changed family PNGs undergo native validation before any writes, and owner image shrinks/clears are applied before growth. A complete dynamic combo options-and-selection update is atomic for that combo. Explicit button artwork and caption changes form one bounded atomic cohort. Other scalar updates are sequential; the visibility group is also submitted atomically across nodes. This is not a transaction covering every changed control and property. Routed explicit controller events are not source events and do not trigger the automatic pass. Automatic synchronization compares source changes and reconciles the originating edit, checkbox or typed family input. It is not a poll for unrelated raw changes made directly to Rune. Those may remain until the source changes or you call `Doc.RefreshProjection`. Do not mix manual view writes and automatic source synchronization for the same state.

With `rpmResponsive`, source visibility changes can reflow supported anchors and docked siblings in the existing Rune window. For example, hide a native side panel and call `Doc.RefreshProjection`: the remaining client expands without replacing the document. Initially hidden docks are accepted when their authored geometry and docking configuration are representable. Rune retains the original reference rectangle and visibility; it calculates the actual layout at the current window size. The adapter checks the candidate source geometry against the predicted visibility-only reflow, including retained toolkit rectangles of hidden objects. Changing the layout policies, arbitrarily moving or resizing a control, changing source DPI or rebuilding the source hierarchy is not part of this synchronization. A rejected snapshot preflight sends no partial scalar updates. Restore the accepted structure/layout (or prepare and load a new valid snapshot) before refreshing. `rpmFixed` remains a fixed snapshot; it does not reflow docked space.

All supported child visibility changes are passed as one validated `SetVisibilityBatch` operation (at most 32,768 distinct IDs). No generation is replaced. Hidden controls cannot accept current input; showing the same legacy-only node does not create a new generation or guarantee a new historical event identity. Sequential writes of other scalar properties are not part of that atomic native operation. An exception during those writes does not undo earlier successful writes.

If an authored Save handler has already saved data and its post-event refresh then fails (for example, a sibling became protected or moved), **do not press Save again**. Fix the source and call `Doc.RefreshProjection` or reload. The business operation has already happened; a display error cannot roll it back.

For a model-owned screen, call the layout-only `SerializeVclFormToRuneJson`/`SerializeLclFormToRuneJson` and then `Bindings.LoadBoundTree`. The [MVVM migration guide](MVVM.md#migrate-an-existing-form) shows what happens to the old handlers and how to keep validation.

## Register a custom leaf adapter

Use a custom adapter when an existing **trusted** VCL or LCL class has a small set of behavior that fits an ordinary Rune label, button, single-line edit or two-state checkbox, or one of the additional [typed families](#additional-typed-leaf-families). This is an explicit per-projection mapping, not a way to translate native painting, arbitrary RTTI, native layouts, data-bound grids or third-party controls automatically. Keep the real widget in a [hybrid application](EMBEDDED-CONTROLS.md) if its native behavior is essential.

For example, an application's custom `TOrderAction` is a leaf control with known display text and its own command. In a Delphi/FPC unit use `RuneProjection`, `RuneProjectionAdapters`, `RuneHostController`, together with either `System.Classes, Vcl.Controls, Vcl.Forms, VclToRuneJson` or `Classes, Controls, Forms, LclToRuneJson` (in FPC use Unicode Delphi mode). The example deliberately uses a separate field for plain presentation text and a typed application action rather than reading arbitrary published state.

```pascal
type
  TOrderAction = class(TCustomControl)
  public
    DisplayText: UnicodeString;
    procedure Apply;
  end;
  TOrderActionAdapter = class(TRuneProjectionLeafAdapter)
  public
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState;
      out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function Press(Source: TComponent): Boolean; override;
  end;

procedure TOrderAction.Apply;
begin
  // The application's own command. Replace this demonstration state change.
  DisplayText := 'Applied';
end;

function TOrderActionAdapter.Capture(Source: TComponent;
  out State: TRuneProjectionLeafState;
  out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  State := Default(TRuneProjectionLeafState);
  UnsupportedProperty := '';
  Reason := '';
  State.Kind := rpkButton;
  State.Text := TOrderAction(Source).DisplayText;
  Result := True;
end;

function TOrderActionAdapter.Press(Source: TComponent): Boolean;
begin
  TOrderAction(Source).Apply;
  Result := True;
end;

procedure LoadOrder(Doc: TRuneHostController; Blueprint: TForm);
var Adapters: TRuneProjectionAdapters;
begin
  Adapters := TRuneProjectionAdapters.Create;
  try
    Adapters.RegisterAdapter(TOrderAction, TOrderActionAdapter.Create);
    {$IFDEF FPC}
    LoadLclForm(Doc, Blueprint, 'Order', rpmFixed, psAfterSourceEvent, Adapters);
    {$ELSE}
    LoadVclForm(Doc, Blueprint, 'Order', rpmFixed, psAfterSourceEvent, Adapters);
    {$ENDIF}
  finally
    Adapters.Free;
  end;
end;
```

For an explicitly registered button adapter, set the optional `State.ButtonFace` using `RuneButtonFaces.TRuneButtonFace` and an actual source artwork value from `RuneRibbon.TRuneRibbonIcon` (font, SVG or PNG bytes). A compatible manually authored projection uses `Projection.SetButton(Node, Caption, Face)` on the projection document. No automatic conversion of arbitrary native artwork or a fake extra child button is performed. Caption plus face form one validated atomic cohort in source refresh, with a bounded batch and exact captured controller generation; successful cohort cache is advanced only after the actual native commit. Other independent scalar/family writes are separate and cannot roll that cohort back after success. Legacy caption-only adapters remain unchanged. See [button artwork](HOST-CONTROLLER.md#ordinary-button-artwork).

The caller owns the hidden, normally constructed blueprint. For this sample, its named `TOrderAction` leaf has `TabStop=True`, an explicit size and no assigned native input-processing handlers, and the application's code initializes its display field. Its Rune command forwards to the existing typed application method. A real adapter must validate **its own class's** unsupported modes, business and input constraints before reading captured values; the trivial sample has no such optional modes. Invalid configuration returns False with metadata-only property/reason. Do not include protected control values in errors.

- Registration is **exact-class**, never inheritance-based. It cannot override a built-in stock adapter, and duplicate registrations fail. Pass the recipe to the matching `LoadVclForm`/`LoadLclForm`, serializer or projection constructor. If preparing a responsive VCL form, pass the same recipe to `PrepareVclProjectionLayout`. Native container subclasses and arbitrary native painting remain outside this API.
- Interface references are copied into the active projection. The temporary registry is freeable after load; the active adapter remains live until its generation retires. Keep adapters stateless/immutable, GUI-thread-only and do not keep borrowed source component pointers. The form and its controls remain externally owned. Retired, replaced or reparented objects cannot inherit stale event routes.
- The toolkit checks native interaction and geometry restrictions. Registered ordinary `TEdit` descendants can use the edit kind only with their actual native ReadOnly and MaxLength and without native character filters. Password/hidden echo is rejected before calling a custom capture getter. Other `TCustomEdit` subclasses are not inspectable by this path. Use explicit native size for responsive adapted edits; the stock VCL prepared AutoSize exception is not a custom measurement API. Custom leaf native mouse, hover, keyboard, focus and docking handlers are not replayed. Non-label interactive leaves must be tab stops.
- `Capture` is a pure read of trusted application objects, never a GUI mutation or method invocation by string. The supplied `Press`, `ChangeText`, and `ChangeChecked` hooks are typed; return True on accepted or identical input, False on rejection (no fallback dispatch). Override only the hooks appropriate for the leaf. Don't destroy or reparent controls or their owner from a callback. With `psAfterSourceEvent` supported captured values synchronize from the source. Changing static fields such as kind, read-only mode, max length or placeholder requires a new validated snapshot.

### Additional typed leaf families

`RuneProjectionFamilies` supplies `TRuneProjectionFamilyState`. Construct the
record with a named factory; array inputs and getters are independent copies.
A family snapshot contains no component, native window, raw caller JSON,
position, layout or callback. The shared writer's typed `AddFamilyNode` accepts
it as a terminal leaf; geometry, visibility and identity still belong to the
toolkit projection.

For an already designed **application-owned exact class**, inherit
`TRuneProjectionFamilyLeafAdapter`. It implements the optional
`IRuneProjectionFamilyAdapterV1`; the original `IRuneProjectionLeafAdapter`
contract and registration recipe remain compatible. The example below maps
a business-owned integer amount to a Rune number field. `TAmountControl` and
`TrySetAmount` are the application's existing trusted class and logic, not SDK
components. Use `RuneProjectionFamilies`, `RuneProjectionAdapters`,
`RuneControls`, and the same toolkit units as above.

```pascal
type
  TAmountAdapter = class(TRuneProjectionFamilyLeafAdapter)
  public
    function CaptureFamily(Source: TComponent;
      out State: TRuneProjectionFamilyState;
      out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function ApplyFamilyChange(Source: TComponent;
      const Proposed: TRuneProjectionFamilyState): Boolean; override;
  end;

function TAmountAdapter.CaptureFamily(Source: TComponent;
  out State: TRuneProjectionFamilyState;
  out UnsupportedProperty, Reason: UnicodeString): Boolean;
var C: TAmountControl;
begin
  C := TAmountControl(Source);
  UnsupportedProperty := '';
  Reason := '';
  State := TRuneProjectionFamilyState.Number(0, 100, 1, C.Amount,
    True, C.ReadOnly);
  Result := True;
end;

function TAmountAdapter.ApplyFamilyChange(Source: TComponent;
  const Proposed: TRuneProjectionFamilyState): Boolean;
begin
  // The application's usual checked setter/notification, not a second UI model.
  Result := TAmountControl(Source).TrySetAmount(Trunc(Proposed.NumberValue));
end;

// Register the exact class in the usual recipe, then LoadVclForm / LoadLclForm.
Adapters.RegisterAdapter(TAmountControl, TAmountAdapter.Create);
```

The actual source class must have matching input semantics and an ordinary
native tab stop. Passive families must not retain an independent tab stop.
Validate unsupported modes, custom constraints and protected state before
capture. Do not register an arbitrary native `TEdit`/button/checkbox/label
subclass as another family to bypass its legacy native interaction contract.

| Factory | Mutable source state | Static shape / restrictions |
| --- | --- | --- |
| Progress | Normalized determinate fraction | Horizontal, finite 0..1; no user action |
| Image | Owned encoded PNG bytes or empty (clear) | Placement mode; bounded 2 MiB static PNG, native validation, no input |
| Slider | Committed numeric value | Finite exact binary32 min/max/step/value, horizontal domain |
| Number | Committed numeric value | Finite binary64 domain, positive step, integral option and read-only policy |
| Date | Civil Gregorian date or `TRuneCivil.Empty` | Read-only policy; no time, zone, custom native date bounds |
| Combo | Exact selection key and ordered dynamic choices | Selection-only, static prompts; no arbitrary editable text |
| Radio | Exact selection key | Static ordered choices |

Use `TRuneControlChoice.Make(Key, LabelText, Enabled)` to build the visible
choice array; all supplied choices must have Visible=True. Empty selection is
distinct from a key; `ClosedPrompt` is the visible unselected combo placeholder.
Use stable **application identities**: duplicate captions are fine, duplicate
keys are rejected. Never use a caption, raw pointer or mutable item index as a
dynamic key. A disabled choice may remain selected by an owner update but
cannot be selected interactively. A radio collection change requires a fresh
projection; a combo's choices and selection are updated together. A source
choice list that changed before synchronization does not accept a stale choice event.

There is no automatic support here for every VCL/LCL spin edit, date picker,
combo box, image style or vendor class. These are explicit adapters for the
supported family semantics, not blanket class mappings. For an actual compound
family use `TRuneProjectionCompoundFamilyLeafAdapter` and the same exact
implementation-child policy described below.

With `psAfterSourceEvent`, apply a differing validated user value once or return
False without changing the source. A live veto reconciles the already
committed native value from the authoritative source. A strictly valid differing
input rejected before source application (for example, hidden, disabled or
retired source identity) restores the last synchronized value on the exact
still-owned native generation and ID, without source recapture. Malformed,
read-only, passive or unrecognized events cannot supply such a rollback value.
If a live veto's source reconciliation fails, the old native value is restored
best-effort from the same cache, the projection becomes invalid and the original
reconciliation error remains visible; no replacement generation is touched.
An identical accepted source value does not generate another source
action or needlessly interrupt a live gesture. A refresh or source exception
never replays an action or rolls back a business operation already performed.
Use `psExplicit` for caller-controlled refresh. Do not write the same family
fields through competing raw bridge calls; explicit refresh is authoritative
and can cancel pending input drafts.

Candidate family images and ASCII-expanded JSON are budgeted by the document:
the total candidate pixel area is at most 8,388,608 and the original 16 MiB
document byte limit remains. Native full PNG decoding is required before tree
publication and before changed-image synchronization.

### Register stock determinate progress

An explicit standard scalar recipe can project an exact stock VCL or LCL
`TProgressBar` without a custom adapter. Add `RuneProjectionStandard` and the appropriate
`RuneProjectionStandardVcl` or `RuneProjectionStandardLcl` unit to the application.
For example, with VCL:

```pascal
Recipe := TRuneProjectionAdapters.Create;
try
  RegisterRuneVclStandardScalarAdapters(Recipe, [rpsProgressBar]);
  LoadVclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent, Recipe);
finally
  Recipe.Free; // The successful load retains its own recipe.
end;

// Later, on the same GUI thread:
Blueprint.ProgressBar1.Position := 75;
Doc.RefreshProjection;
```

For LCL use the same recipe with `RegisterRuneLclStandardScalarAdapters` and
`LoadLclForm`. Omit the optional set to register all currently implemented
standard scalar kinds (currently only `rpsProgressBar`). The ordinary
projection is unchanged without this opt-in. Recipe registrations match the
exact class only; subclasses and duplicate exact-class registration are not
accepted. Applications may register their own explicitly qualified custom
adapter instead.

The supported stock progress shape is horizontal, left-to-right,
determinate and passive; the source has no tab stop, native hint, custom
drag/dock, size negotiation, or incompatible pointer/key/focus callbacks.
The usual projection geometry checks still apply. Use ordinary theme
presentation: VCL `State = pbsNormal`, default `BarColor` and
`BackgroundColor`, no `SmoothReverse` or style overrides, and no native
gesture routing. LCL requires `BarShowText = False`, inherited background
color and no editing callback. Native decorative `Smooth` does not select a
different Rune paint style. Vertical, reversed, marquee, error/paused and
text-bearing progress bars are not silently approximated.

The current integer `Position` must be inside `[Min, Max]`, and
`0 < Int64(Max) - Min <= High(Integer)`. The adapter widens arithmetic
before computing the normalized fraction and supports negative ranges. Rune
paints its ordinary themed fill; this is not a pixel copy of the native
progress bar. Capture does not create an HWND/widget or invoke source
events. Existing toolkit operations such as VCL form client sizing or
explicit layout preparation may realize hidden source windows.
Owner code should use the actual source properties and then refresh. In
particular, VCL `StepIt` and `StepBy` require an existing native progress
HWND to advance the stock position; assignment to `Position` works
without one. No step or `OnChange` is manufactured by the adapter.
Passive drawing never produces a user value change.

An exact stock `TTrackBar` is intentionally **not** registered. Real stock
Win64 VCL and GTK2 LCL controls move down in value on Up and Page Up, and up
in value on Down and Page Down; Rune's ordinary slider has the opposite
vertical-arrow and page-key convention. A generic typed slider adapter
remains available for source controls whose actual semantics match Rune.
Stock trackbar support requires a separately validated, per-control
keyboard policy rather than a silent change to every existing slider.

### Opt in to implementation children of a compound leaf

A trusted exact-class adapter may map a **compound leaf** to one ordinary Rune
control even when its native implementation contains terminal child controls.
Ordinary adapters still reject all children. Opt in explicitly with the optional
`IRuneProjectionCompoundLeafAdapter` interface, or inherit
`TRuneProjectionCompoundLeafAdapter` instead of `TRuneProjectionLeafAdapter`.
For additional typed families the corresponding convenience base is
`TRuneProjectionCompoundFamilyLeafAdapter`.
The existing `Capture` and typed event methods are unchanged. For example, if a
hypothetical `TOrderAction` now exposes its own `InternalIndicator` field of the
exact class `TIndicator`, its adapter can implement:

```pascal
function TOrderActionAdapter.AcceptInternalChild(Source, Child: TComponent): Boolean;
begin
  Result := (Child = TOrderAction(Source).InternalIndicator) and
    (Child.ClassType = TIndicator);
end;
```

Override this method in the adapter's declaration and register the same exact
source class as before. Do not accept a child merely because it has a familiar
name or matching class. Only the source class knows which current object is an
implementation detail. The predicate must be a pure identity/class check:
never read child text (including protected edit text), invoke RTTI, create
handles, pump messages, change focus, mutate properties or modify topology.
The parent adapter still validates and captures its own ordinary supported
state, and is responsible for ensuring that none of its children requires an
independent input, command, focus or presentation contract.

- Every direct child must be explicitly accepted, live, have that source as
  its actual parent, and be terminal (no nested visual controls). A nested
  subtree, an unknown authored child, a native container subclass, and an
  independently interactive child are not a single portable leaf.
- The projection records exact ordered weak identities for the source and
  its implementation children, including an empty set. It also records the
  source's component owner, visual parent, exact name and sibling slot.
  Verify live ancestry, component ownership and child policy before reading
  custom state; the toolkit rechecks after every predicate and after capture.
  A custom predicate or capture must never change the source itself, its
  ownership, slot or surrounding topology; an observed change rejects the
  snapshot or claimed event. A child never becomes a Rune node,
  independent event route or layout measurement. No internal HWND is created
  by the serializer.
- Refresh preflights the entire recorded identity topology before recapturing
  source values. Dispatch revalidates the addressed compound leaf, including
  the predicate and source state, before calling its typed event hook.
  An observed insertion, removal, reorder, retirement, reparent, ownership
  change or same-name replacement invalidates the old identity set until a
  fresh successful projection load. Rejected claimed events do not fall
  through. A policy that merely declines otherwise unchanged identities
  can later accept again. These checks run at capture, refresh and dispatch
  boundaries; they are not a native topology observer.
- At most 64 implementation children per custom leaf and
  `RuneProjectionMaxNodes` implementation children per projection are tracked.
  Keep them separate from authored controls; this is not arbitrary native GUI
  translation or a substitute for a hybrid component.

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
