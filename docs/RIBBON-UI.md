# Ribbon UI: Office Ribbon XML import and Delphi ownership

For a retained source-owned Ribbon search, see the [SearchBox contract and typed Delphi integration](RIBBON-SEARCH-PASCAL.md). It is distinct from ordinary Ribbon editBox and does not submit on draft, Clear or blur.

The ribbon is a real Rune component rendered inside the same retained authored
control tree. It is not a Windows-only native control, Office automation, an
embedded browser or a second window. The supported RibbonX subset is explicitly
validated, rather than silently pretending to implement every Office control.

## Architecture

- A named `kind: "ribbon"` leaf in the existing UI JSON declares placement,
  anchors, size, visibility and inherited enabled state. The ribbon XML is
  loaded separately using the host and that node's name. XML IDs are scoped to
  that ribbon instance; two ribbons may have the same XML control IDs.
- The Rust importer parses and validates an XML document with a bounded parser.
  The document, resolved values and selection are an immutable model shared
  by snapshots. Import and property batches publish atomically through the
  existing FIFO worker. They do not replace the rest of the authored tree,
  lose draft text, or fire application callbacks.
- Every import receives a fresh generation; property changes use a revision.
  A gesture captured before an import, hide/disable, replacement or property
  update is checked against the current model and ancestor eligibility before
  it can affect state or emit a callback. No title/text is used as identity.
- The Rune view consumes the model, with ephemeral menu/focus/keytip state
  local to the live window; the rendered state is not a second application
  model. Headless rendering goes through the same widget path.
- A native-local user gesture commits the validated state first, then emits
  a message via the host's normal synchronous caller-thread event
  dispatcher. Explicit source-owned proposals instead retain authoritative
  prior state until their exact deferred owner receipt and checked readback
  settle; see [source-owned dates](RIBBON-SOURCE-DATES-PASCAL.md) for the
  opt-in profile and its acceptance scope. The Delphi
  handler can read the committed snapshot or apply another owner patch. XML
  callback names are metadata, not executable Rust code. Getters refresh
  explicitly on the Delphi/application side and publish resolved values.
  There are no foreign callbacks or XML parsing in the renderer.

## Low-level API

`rune_bridge_ribbon_load_v1(host,target,xml_utf8)` attaches a document to a
named ribbon leaf; `rune_bridge_ribbon_patch_v1(host,target,patch_json_utf8)`
changes owner properties; `rune_bridge_ribbon_get_v1(host,target,buffer,capacity,required)`
reads document/values as UTF-8 JSON. For get, the size includes a trailing NUL,
NULL/0 queries the size, and a short buffer is left unchanged. This mirrors
other host query contracts. The read can be retried if the model changed
between calls. Invalid imports, mismatched generation/revision and malformed
property batches do not partially change state. For delayed writes, send both fields from the same import. A successful reimport receives a new nonzero generation even across host recreation in the same loaded native library. Do not compare it to a tree generation, assume consecutive values, or persist it. See [guarded Pascal updates](RIBBON-COMMANDS-PASCAL.md).

Example authored host tree, before calling the import:

```json
{"kind":"form","name":"Main","w":960,"h":600,"fmx_layout":true,"children":[
  {"kind":"ribbon","name":"MainRibbon","align":"top","w":960,"h":160},
  {"kind":"edit","name":"Editor","y":160,"align":"client","w":960,"h":440,"multiline":true}
]}
```

With `"fmx_layout":true`, authored rectangles are the resolved reference
layout, including positions. At 960 x 600 the editor starts at `y:160`, just
below the 160-DIP top Ribbon. Docking (`align`) projects that reference as
the window resizes; it does not repair overlapping authored rectangles.

Example supported markup (names intentionally do not depend on captions):

```xml
<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui">
  <ribbon><tabs>
    <tab id="Home" label="Home" keytip="H">
      <group id="Format" label="Format">
        <button id="Save" label="Save" size="large" imageMso="FileSave" onAction="OnSave"/>
        <toggleButton id="Bold" label="Bold" imageMso="Bold" onAction="OnBold"/>
        <dropDown id="Theme" label="Theme" onAction="OnTheme">
          <item id="Light" label="Light"/><item id="Dark" label="Dark"/>
        </dropDown>
      </group>
    </tab>
  </tabs></ribbon>
</customUI>
```

Example owner transaction:

```json
{"controls":[{"id":"Save","enabled":false,"label":"Saving"},
             {"id":"Bold","pressed":true},
             {"id":"Theme","selected_id":"Dark"}]}
```

Use the returned generation/revision for compare-and-swap mutations when a
provider computes values from a snapshot. A user action targets the containing
ribbon node, with `ribbon_action`, `ribbon_select_tab`, `ribbon_preview` or `ribbon_change` and a JSON payload
containing the actual XML control ID, callback metadata and relevant committed
state. Programmatic updates are not user commands.

Group captions distinguish an omitted label from an explicit empty string.
For a RibbonX group (including a context group or a Backstage group),
`label=""` or an owner update with an empty label intentionally draws no
caption. The stable control ID still identifies events, readback and the
accessibility fallback name; it is not substituted into the visible caption.
If the label attribute is omitted at import, the ID remains the default label.
A blank group keeps its normal command layout and caption band, and its
collapsed disclosure remains operable. The MFC converter may author an
explicit fallback such as `Panel 1`; that nonempty caption is preserved.

## Value controls and event ownership

These controls extend the supported subset; they do not depend on Office, FMX presentation or platform launch services. For editable text, numeric spin controls, editable or list-only combos and local font pickers, see the [Ribbon editor contract](RIBBON-EDITORS.md) and [Delphi/FPC editor API](RIBBON-EDITORS-PASCAL.md).

| Markup | Typed state and owner operations | User interaction |
|---|---|---|
| `label` or `labelControl` | Read `Kind='label'`; set text or tooltip | Passive: no command or keytip |
| `slider` | Signed `Min/Max/Step/Value`, `ZoomButtons`; use `SetSliderRange`, `SetValue` and `SetZoomButtons` | `OnPreview` is transient when XML declares `onPreview`; `OnChange` receives one changed committed value |
| `progress` | `Min/Max/Value` and `Indeterminate`; use `SetProgressRange`, `SetValue`, `SetIndeterminate` | Passive, including indeterminate mode |
| `hyperlink` | Nonempty `Href` (`SetHref`) and optional tooltip | Delivers `OnAction` with the inert target string; never opens files or URLs |
| `dateField` | Optional Gregorian civil day, inclusive bounds, locale, explicit empty policy; typed `ReadDate`, `SetDateValue` and checked date delta | Native-local editing and calendar commit intents; [civil-date contract and acceptance scope](RIBBON-DATE.md). The separate [source-owned profile and acceptance scope](RIBBON-SOURCE-DATES-PASCAL.md) has paired ordinary keyboard evidence; native calendar acceptance is separate |

```xml
<group id="levels" label="Levels">
  <labelControl id="caption" label="Output" tooltip="Local output level"/>
  <slider id="gain" min="-10" max="13" step="4" value="-2" zoomButtons="true"
          onPreview="PreviewGain" onAction="CommitGain" getValue="ReadGain"/>
  <progress id="done" min="0" max="100" value="0" getIndeterminate="Busy"/>
  <hyperlink id="details" label="Details" href="app:details" onAction="Inspect"/>
</group>
```

`TRuneRibbon.OnPreview` is independent of `OnChange` and `OnAction`. A moved slider does not repeatedly trigger an existing command handler. The routed symbolic name is in `Event.Callback`. For the slider, `Event.Phase` distinguishes `repPreview` from `repCommit`, and `Event.HasValue` distinguishes a real zero. A color palette, gallery or Undo history can also send a preview or a `repCancel` notification through `OnPreview`. See [collection event routing](RIBBON-SURFACES.md). A preview has not mutated the owner snapshot or revision; the changed commit is visible before its event. A canceled or unchanged gesture does not manufacture a committed command. Raw calls and `Set*` methods change owner state without event echo. Virtual names, links and tags are data; the application must explicitly decide what to do with them.

`HasMin/HasMax/HasStep/HasValue` distinguish null properties from zero. Bounds use signed 32-bit integers. Owners must pass min < max, a positive slider step, and an in-range value on the min-based lattice or the exact maximum. There is no implicit rounding of an invalid programmatic value. Change all dependent fields in one call or one `TRuneRibbonDelta`; rejected operations preserve the revision and the previous values. Set `rrTooltip` with an empty string (or call `SetTooltip(Id,'')`) to clear. Set `OnResolve` and explicitly call `Refresh` to resolve XML `getValue`/`getIndeterminate` via `rrValue`/`rrIndeterminate` in one revision-checked batch. The current paired library implements all documented kinds; old SDK libraries are not a supported deployment.

In the Gadgets gallery of the complete demo build (not part of the private SDK archive), the two **Show Progress** commands exercise the Delphi owner; the hyperlink target is displayed, never launched. Optional `--trace <new absolute path>` preserves the usual history and adds `RibbonEvent:` JSON records with event and snapshot revisions/values; `RibbonOwner:` records identify the resulting progress update. No event stream is saved unless requested. `RuneRibbonWaveTests` checks the typed API on both Delphi and Free Pascal. From a full Linux source checkout, run `python3 -B tests/acceptance/LinuxRibbonWaveGui.py <gallery> <librune_bridge.so> <samples-dir>` from a writable directory (use an absolute script path if needed). It starts its own Xvfb and session bus, drags and cancels a real slider, activates a hyperlink by KeyTip and checks the owner callbacks, inert target and normal window close.

### Acceptance checks

These developer-only tests are in the full source checkout, not the SDK archive.

Release CI, the Linux build and the Windows *Robustness* build run the inexpensive
typed ABI check against the just-built library (Python 3 is needed for these
checks, not for the installed applications). It asserts document/revision
atomicity, no owner callback echo, typed fields and explicit theme selection.
For a separate manual run, point it at that exact DLL or SO:

```powershell
python -B tests/acceptance/verify_ribbon_controls_wave1.py --bridge $bridge
```

Use `--bridge-sha256` to enforce the build receipt's digest and `--headless-out`
with a new directory to save actual 920/300-DIP PNGs for dark/light and owner
changes. These software-rendered images do not certify system DPI, native
interaction, or animation while a host is hidden.

On Windows, run the real Delphi Gallery probe with the paired executable and
library digests from the build receipt. Run from the repository root and use a
new evidence directory:

```powershell
python -B tests/acceptance/gui_ribbon_controls_win64.py --gallery $gallery --bridge $bridge `
    --samples-dir (Resolve-Path .\examples\pascal\RuneRibbonGallery\samples) --out $evidence `
    --exe-sha256 $gallerySha --bridge-sha256 $bridgeSha
```

It opens its own inactive desktop, reads UI Automation and verifies actual
pointer/keyboard events, progress pixels, narrow groups, and minimized and
explicitly hidden window behavior. `--expect-dpi` makes a chosen real DPI a
requirement. Its owned-process cycle comparison is a performance diagnostic,
not a frame counter; the Rune scheduler test separately checks that inactive,
collapsed, disabled and reduced-motion progress does not request animation wakes.

## Proposal audit

The scratch proposal is preserved as an original research input, not a second
maintained product. Important defects to avoid in the integrated implementation:
invalid git URL and obsolete Rune methods, reparsing on view/keypress, duplicate
IDs and unchecked hierarchy, unbounded item callbacks, guessed popup coordinates,
recursive mixed controls lost by the menu collector, stale hover timers, and
capturing mutable foreign application state in render closures. The bridge
implementation uses the pinned Rune APIs and existing lifetime/queue contract.

The Delphi façade exposes string/UTF-8 stream import, owner state operations and
explicit callback/provider refresh. The [included native application starters](HOST-CONTROLLER.md#minimal-native-application-examples)
demonstrate owner state and bidirectional Ribbon commands without Office. The
full source checkout also provides the extended `RuneRibbonDemo`. Read the
XMLDoc comments in the included Pascal units for the exact typed API. This is a supported
RibbonX subset, not Microsoft's entire schema or its built-in command library.

## Delphi and FMX usage

`RuneRibbon.pas` is platform-independent (Delphi and Free Pascal). For an
ordinary FireMonkey form, create or stream the `TRuneRibbonLayout` marker from
`RuneRibbonFmx.pas`, set its Name, Align, Anchors and bounds, serialize the form
using the existing FMX-to-Rune projector, then attach
`TRuneRibbon.Create(Host, Marker.Name)` and call `LoadXml(String)` or
`LoadXml(TStream)`. The marker is a leaf: FMX child controls belong in its
siblings, not inside it; imported Ribbon XML describes its internal controls.
**Do not call `PrepareStandalone` on an existing composite tree.**
`TRuneRibbon.PrepareStandalone(Host, 'Bar')` replaces the entire native tree
with a new form containing only one Ribbon node. Use that helper only for a
fresh, ribbon-only host or when deliberately discarding all previous content.
It is a separate tree publication, not part of the subsequent XML import.

In a standalone *window with other controls*, load your ordinary tree once
(including the named `kind: "ribbon"` leaf). Then import into that existing
node, not a new tree. For a Pascal controller that owns the existing tree:

```pascal
// Doc: TRuneHostController; the existing tree already contains kind "ribbon", name "Bar".
Doc.Ribbon('Bar').LoadXml(XmlText);  // or LoadXml(Stream)
```

With a borrowed raw `PRuneHost`, `TRuneRibbon.Create(Host, 'Bar')` binds to the
same existing leaf; retain the wrapper for event handling and free it before
the host. Other controls and their state survive the Ribbon import. The
[included starters](HOST-CONTROLLER.md#minimal-native-application-examples)
use the controller route.

In the complete demo build (not the private SDK archive), `RuneRibbonDemo`
shows both ordinary editor state and the ribbon surviving
owner updates; `--selftest` exercises typed methods and UTF-8 streams; optional
`--trace` takes a new absolute file and logs actual demo actions without editor
text or XML payloads.

The supported XML dialect recognizes Office 2006/01 and 2009/07 namespaces,
no namespace, and the original proposal alias `http://microsoft.com` (not mixed
namespaces). It supports tab, group, button, toggleButton, checkBox, dropDown/item, menu,
splitButton, separator and menuSeparator. Attributes are schema-checked;
explicit KeyTips are one to three alphanumeric characters. XML and owner patch
requests are limited to 1 MiB, 4096 controls and 4096 total item IDs, with a
maximum authoring depth of 32. Unknown attributes, DTDs and invalid hierarchy
fail without replacing the active document.

While focused Ribbon tab or command KeyTips are active, a partial key sequence
is tied to its recognized code-to-target mapping. If responsive layout or an
owner update changes that mapping, the next continuation key clears the
partial sequence and is consumed, rather than invoking a reassigned command
or a standalone shortcut. Enter a fresh sequence using the current badges.
Unchanged mappings survive redraws and resizes.

For Windows embedded-Ribbon keyboard regressions, see the
[localized key console test](../tests/RuneLocalizedPlainKeysTests.md).
It validates translation and key-edge bookkeeping, not OS-level GUI parity.

Owner values can include label, tag, imageMso symbol, KeyTip, visible, enabled,
pressed, item list/selection and active tab. `selected_id:null` or
`selected_index:null` clears selection; only one may be supplied. Reordering
items preserves selected IDs where possible. If the active tab is no longer
available, the first eligible visible/enabled tab is chosen. XML symbolic
getters `getLabel`, `getVisible`, `getEnabled`, `getPressed`, `getItemCount`,
`getItemLabel`, and `getSelectedItemIndex` are exposed in Delphi metadata.
`Refresh` invokes the application provider and publishes a single generation-
and-revision-checked owner transaction. It is not a render callback.

For a controller-owned Ribbon, custom `TStream` reads in `LoadXml`, `SetSvgIcon`
and `SetPngIcon`, and application providers called by `Refresh`, may run your
Pascal code synchronously. Finish that call before closing, freeing or
reloading its owning document, attaching a new view or starting its standalone
window. A reentrant transition raises `ERuneBridgeBusyError`. The guard is
released as the outer call exits, including when a stream raises. Defer the
lifecycle change to a later owner-thread turn. Use `Doc.RefreshRibbon` for a
controller-managed provider. A raw Ribbon still borrows its native host:
keep that host alive through the operation.

Programmatic patches do not simulate user command invocation or forcing focus
and popup state. Reimport XML to replace structural layout; command size itself can be patched without reimport. The application
can use its own command methods for programmatic execution, with owner state
published through the ribbon controller. The live UI owns transient menu and
keyboard navigation. This avoids reentrant renderer calls and feedback loops.

## Interactive gallery and existing MFC resources

The following gallery and sample files belong to the full source checkout or
a separately built complete demo package; they are not in the private SDK
archive. SDK users can import their own XML through `RuneRibbon.pas` instead.

`RuneRibbonGallery.exe` (Windows) / `rune-ribbon-gallery` (Linux/FPC) opens a
sample selector and keeps the ordinary Delphi-owned notes editor and event
history while switching ribbon documents. Select `inspection`, `publication`,
`drafting` or `records`, or switch to one of the adapted real MFC resources.
Use `--sample <key>` to select a sample at launch, `--xml <absolute-or-relative-file>`
to inspect another local RibbonX document, and `--samples-dir <dir>` to select
an alternate set of the sample files. The gallery logs commands; it never
invokes arbitrary method names embedded in foreign XML.

The shared renderer uses a compact tab row, grouped mixed-size commands,
small commands in columns of stacked rows and large commands with icon above
label. Group titles and separators show command relationships. As space gets
tight, layouts become compact and groups can collapse into menus; the remaining
strip can scroll. Rune draws and handles all the widgets. The recommended
Ribbon leaf height is approximately 132 DIP. See [Microsoft Ribbon design
principles](https://learn.microsoft.com/en-us/windows/win32/uxguide/cmd-ribbons)
for the native UI pattern; this is a Rune rendering of the concept, not a
Win32/MFC control.

## MFC Ribbon Designer import

MFC Ribbon Designer `*.mfcribbon-ms` uses an `AFX_RIBBON` document, not the
Office `customUI` RibbonX namespace. The converter's Pascal units are included
in the SDK; call the owner API below to convert from a stream, bytes or text.
The standalone executable and Gallery used in the following commands belong
to the full source checkout or complete demo build, not the private SDK
archive. The converter needs neither Python, the Rune bridge nor an Office/MFC installation:

```powershell
build/win64/MfcRibbonToRibbonX.exe input.mfcribbon-ms -o converted.xml --report converted.json
build/win64/RuneRibbonGallery.exe --xml converted.xml
```

To build only the command-line tool on Windows, run `.\build-mfc-converter-win64.ps1` (optional `-Test`). On Linux from a source checkout, `mkdir -p target/mfc/units && fpc -B -O2 -Fudelphi -FUtarget/mfc/units -FEtarget/mfc -omfc-ribbon-to-ribbonx examples/pascal/MfcRibbonToRibbonX/MfcRibbonToRibbonX.dpr` builds the standalone executable without compiling Rust, without needing Python, and without launching a display.

On Linux the same CLI is `build/linux-x64/mfc-ribbon-to-ribbonx` (or the output directory selected for `build-linux.sh`). Windows uses the system XmlLite parser and Delphi SHA-256; Linux loads the local Expat (`libexpat.so.1`) and OpenSSL (`libcrypto.so.3` or `libcrypto.so.1.1`) runtime libraries on first use and reports missing libraries without making network requests. On Ubuntu install `libexpat1` and the system package providing `libcrypto.so.3` (e.g. `libssl3t64` on 24.04).

In Delphi/FPC, call `ConvertMfcRibbonBytes` on the original bytes, `ConvertMfcRibbonStream` on a borrowed stream, or `ConvertMfcRibbonText` on already-decoded Unicode text. They return a `TMfcRibbonResult` with UTF-8 `RibbonXml`, UTF-8 `ReportJson`, notices and counts. All three are local synchronous conversions; no Rune host is needed to convert, and no UI is modified implicitly:

```pascal
uses RuneMfcRibbonImport, RuneRibbon;
// Source: TStream (current position is consumed); Ribbon: TRuneRibbon.
Converted := ConvertMfcRibbonStream(Source);
Ribbon.LoadXml(UTF8ToString(Converted.RibbonXml));
```

MFC `Edit` becomes a single-line `editBox`, or a numeric `spinBox` when `SPIN_BUTTONS` is set. `ComboBox` becomes a genuine `comboBox`: `EDIT_BOX=FALSE` permits list selection but not free text. A unique, enabled, visible match to the initial `VALUE` becomes `selectedId`; otherwise an editable combo keeps the exact text. An unresolved nonempty selection-only value is reported, not guessed. A combo with no static items remains empty for the owner to populate. `ComboBox_Font` becomes a `fontComboBox` backed by the local font catalog; the requested family in the resource is not proof of installation. These fields use `onChange="MfcCommand"` with the original command ID in `tag`.

The report records original editor properties under `nodes[].mfc_input`. Native floaty widths, resizable popup flags, nonzero styles and font filters are retained there and reported when Rune cannot reproduce them. An original `READ_ONLY` flag is reported rather than silently changing the control to disabled.

The compound MFC controls now become real Rune color palettes, galleries and Undo lists. Quick Access entries reference the original actions; the File menu becomes Backstage, and labelled context groups keep their original child tabs. Actual swatch lists, gallery artwork, Undo and recent entries must come from real source/owner data. See [MFC resources and the optional in-memory PNG resolver](RIBBON-MFC-RESOURCES.md) for the mapping and a Delphi/FPC example.

The text API canonicalizes a declared encoding to UTF-8; only bytes/streams preserve the original file digest. Input is limited to 4 MiB, 80,000 elements and 96 levels. RibbonX is limited to 1 MiB, 32 control levels, 4096 controls and 4096 dropdown items. A 64 MiB ceiling on the diagnostic report and a maximum of 160,000 source occurrence visits bound repeated QAT references. The CLI stages outputs beside their destinations and replaces each file atomically, publishing XML first. No filesystem can atomically replace both paths in this operation: validate `ribbonx_sha256` before using the sidecar. Omit `--report` to print all mapping notices to stderr. Wrong input, unsupported budgets or an I/O failure exit with code 2.

On Windows, pass ordinary drive or UNC paths, absolute or relative. The converter handles long paths internally, including staging or backup names that exceed 259 characters even when the requested output does not. No registry change or long-path manifest is required. Caller-supplied device namespaces, extended path prefixes and alternate data streams are rejected. A failed report replacement restores the previous XML when possible. The Win64 converter `-Test` verifies this with ordinary long paths and a locked report.

Migration: replace the old `python tools/mfc_ribbon_to_ribbonx.py` command with the compiled executable; its positional input, `-o/--output`, `--report` and `--show-contexts` flags are unchanged. The frozen pre-port Python source lives under `tests/acceptance/reference/` only for independent regression comparisons.

The converter works on local files. It does not resolve external entities,
load MFC DLLs or graphics resources, run external software, or fabricate an
application's dynamic choices. Command occurrence IDs are unique, while `tag`
retains the original MFC command name or numeric ID and `onAction` is the
literal `MfcCommand` metadata. Use `--show-contexts` for an exploratory gallery that exposes contextual tabs. Without it, context groups are hidden until the Delphi owner makes them visible. The JSON report records original fields, unresolved bitmap IDs, unsupported placements and projection choices (including the remaining tab-row compatibility group). The generic gallery does not automatically apply reports. Older reports could carry a selection patch; the converter now writes an unambiguous original combo selection in the RibbonX itself. The source and derived examples, attribution and notices can
be found in `examples/pascal/RuneRibbonGallery/samples/ribbon-sample-sources.md` in the source checkout, or in a complete demo package at `ribbon-samples/ribbon-sample-sources.md`.

## Command icons and sizes (Rune extension)

A command or ordinary menu leaf may use one visual source: an `imageMso`
symbolic name, a registered private or explicitly available installed font
with `imageFont` and `imageGlyph`, inline SVG XML in `imageSvg` (escape XML
quotes and angle brackets), or complete local PNG bytes encoded as hexadecimal
in `imagePng`. PNG data is not a filename, URI or Base64 string. For example:

```xml
<button id="save" label="Save" imageMso="FileSave" size="large"/>
<button id="sign" label="Railway crossing" imageFont="RuSignsFont Hybrid" imageGlyph="&#xE000;" size="normal"/>
<button id="pin" label="Pin" imageSvg="&lt;svg xmlns=&quot;http://www.w3.org/2000/svg&quot; viewBox=&quot;0 0 24 24&quot;&gt;&lt;circle cx=&quot;12&quot; cy=&quot;12&quot; r=&quot;8&quot; fill=&quot;#53BAC8&quot;/&gt;&lt;/svg&gt;" size="small"/>
```

For a portable private font, register its bytes and exact family with `rune_bridge_register_font_v1`
before loading font icons and before the process renders its first window/PNG.
Private fonts do not get installed or searched by filename. For system icon
fonts, use the exact available family name and glyph; Rune checks the resolved glyph and rejects silent fallback. Windows can use
[Segoe Fluent Icons](https://learn.microsoft.com/en-us/windows/apps/design/style/segoe-fluent-icons-font)
or [Segoe MDL2 Assets](https://learn.microsoft.com/en-us/windows/uwp/style/segoe-ui-symbol-font)
when present, without bundling or installing Microsoft fonts. Linux does not
provide a universal equivalent; desktop icon themes (e.g. Adwaita/Breeze)
can supply local SVG assets explicitly read by the host or a portable private
icon font. `imageMso` uses a finite built-in symbol table; an unrecognized
name produces a generic command symbol, not the original application's
artwork. The SDK does not resolve external image-list indices or fetch Office
glyphs, so the owner must supply the actual artwork when needed.

The renderer uses Rune text shaping for the validated font glyph. SVG icons
use a safe self-contained geometry/gradient/clip subset. PNG and SVG sources
are validated and prepared before publishing a model; rendering does not read
files or fetch external resources. PNG images must be complete, at most
64 KiB, with both dimensions between 1 and 256 pixels. SVG source text is
also limited to 64 KiB. Raster artwork (including managed menu and gallery
entries) shares document-wide limits of 128 unique sources, 512 KiB of
unique source bytes and 1,179,648 total decoded pixels (128 x 96 x 96);
each SVG counts as a 96 x 96 raster. Repeated references reuse identical prepared artwork
within the document transaction, but every reference still counts towards
the separate 1 MiB expanded raster source limit (including PNG hex).
An individual XML import or JSON patch is also limited to 1 MiB of UTF-8.
Preflight the complete model when migrating a large image list rather than
silently omitting artwork. Invalid or over-budget updates are rejected
atomically.

Size is an authored preference: large commands use an icon above a caption,
normal commands use a small icon plus label, and small commands can be compact icon-only
when their icon is identifiable. Narrow windows may adapt further. A label and
accessible command identity remain available independently of visual size.

For large command captions that need more room, opt into two-line layout:

```xml
<button id="prepare" size="large" largeLabelLayout="wrap"
        label="Prepare analysis packet" imageMso="FileSave"/>
```

`largeLabelLayout="wrap"` is supported on buttons, toggle buttons, menus and
split buttons. The default (`singleLine`, also used when omitted) preserves
the existing single-line presentation. This is a presentation preference,
not a hard size constraint: the expanded command deck measures the actual
caption, reserves space for up to two lines and a 24- or 32-DIP icon, and may
demote the command if the window or deck is too small. A split button retains
separate primary and menu hit targets; the parent or its visible command can
opt in. Long captions can still be ellipsized, with the full accessible name
and truncation help retained. Decoded labels reject control characters.
The quick-access bar, collapsed groups, collection faces and menu rows retain
their existing layouts.

Use `Ribbon.SetLargeLabelLayout('prepare', rrllWrap)` in Pascal, or
`{"controls":[{"id":"prepare","large_label_layout":"wrap"}]}` in a native
owner patch. Reset with `rrllSingleLine` or `"single_line"`; the snapshot
omits the default preference. Invalid values, null and unsupported control
kinds reject the entire patch.

For a binary option shown as a checkbox, use the standard RibbonX spelling
`<checkBox id="details" label="Include details" pressed="true" onAction="Toggle"/>`
or `<toggleButton id="details" label="Include details" togglePresentation="checkbox"/>`.
Both normalize to the existing `toggleButton` kind and emit the same
`ribbon_action` with its committed `pressed` Boolean; `SetPressed` and
`getPressed` work unchanged. Expanded deck, Quick Access and utility occurrences
show a native checkbox role, check mark and label. A collapsed group or menu
presents a native checkable menu item. The checkbox is never reduced to an
unlabelled icon-only toggle. Keyboard Space, Enter and KeyTips use the same
guarded command activation. A disabled checkbox still reflects its current
checked state but cannot be activated.

The default presentation (`button`, omitted from snapshots) retains existing
toggle buttons. Checkbox presentation requires normal authored size, no icon,
default large-caption layout and no split-primary or gallery placement. An
incompatible owner update is rejected transactionally instead of dropping an
icon or a split action. Use `Ribbon.SetTogglePresentation('details',
rrtpCheckbox)` or `{"controls":[{"id":"details","toggle_presentation":"checkbox"}]}`,
and reset with `rrtpButton` or `"button"`. To change an incompatible toggle's
presentation, clear the icon, select normal size and reset large-caption layout
in the same owner delta. No additional command or callback is synthesized.

The owner can patch the same command without rebuilding the surrounding tree:

```json
{"controls":[{"id":"sign","size":"large","icon":{"kind":"font","family":"RuSignsFont Hybrid","glyph":"\ue00d"}}]}
```

or use `{"id":"pin","icon":{"kind":"svg","svg":"<svg ...>...</svg>"}}`.
A PNG patch uses `icon.kind = "png"` and the `icon.png` hexadecimal string.
`icon:null` removes an icon, and `image_mso` remains the backward-compatible
symbolic icon property. The two sources are mutually exclusive. Invalid icons
or sizes leave the batch unchanged.

In Delphi or Free Pascal, `Ribbon.SetPngIcon(Id, Bytes)` (or the stream
overload) and `Ribbon.ClearIcon(Id)` update the current control. For a
version-checked owner update, initialize a `TRuneRibbonDelta` named `Delta`,
set `Delta.Fields := [rrIcon]` and `Delta.Icon := TRuneRibbonIcon.Png(Bytes)`, then call
`Ribbon.UpdateAt(Id, Delta, Snapshot.Version)`. Use
`TRuneRibbonModelDelta` with `rmfControls` and `ApplyModelAt` to publish
multiple icon and appearance changes together. The ordinary command binding
refresh covers caption, enabled, visible and checked state, not icon bytes;
the owner supplies changed artwork explicitly instead of reimporting the
Ribbon. The `Icon Studio` sample includes an owner-driven visual change.

An optional system-font-only example (not auto-imported and not required for Linux/CI) is in the complete Windows demo package as `ribbon-samples/ribbon-sample-system-fonts-win.ribbonx` (not the SDK archive). On a PC with both families installed, open it using `RuneRibbonGallery.exe --xml <path>`. No Microsoft font files are copied.

## Owner-managed menus

A regular menu may have content that is only known when the user opens it.
Author an empty menu and declare its owner provider explicitly after importing
the Ribbon. Do not populate an ordinary menu in response to an unguarded
generic click or execute application code from a native callback.

```xml
<menu id="recent" label="Recent items" size="large"/>
```

Create a component derived from `TRuneManagedMenuProvider` (unit
`RuneManagedMenus`). Its `AcceptOffer` validates the exact provider token,
menu path and current source permission without doing business work.
`Deliver` handles the accepted offer:

- `rmmRequested`: return a complete `<menuContents>...</menuContents>` fragment
  with stable explicit child IDs and nested declarations, or return False.
  The supported dynamic content is ordinary menus, buttons, toggle buttons
  (including `checkBox`) and separators; the provider supplies current state
  and artwork, not `get*` callbacks in the transient fragment.
- `rmmOpened`: the toolkit has acknowledged the actual visible presentation.
- `rmmClosed`: inspect `Presented` and `Reason`; a cancelled unpresented
  request must not be treated as a shown native menu.
- `rmmAction`: handle the exact leaf ID and optional desired checked state
  once. No ordinary Ribbon action is synthesized for this transient entry.

For a bounded Win64 VCL Ribbon island, use `RuneVclManagedMenus`. After loading
the tree and importing XML, attach the existing overlay and bind the provider:

```pascal
Binding := BindRuneVclManagedMenus(Self, Controller, Overlay, 'Ribbon', Provider);
Snapshot := Controller.Ribbon('Ribbon').ReadState;
SetLength(Declarations, 1);
Declarations[0].Id := 'recent';
Declarations[0].Provider := 101; // application-owned, non-reused incarnation
Binding.Menus.RegisterAt(Snapshot.Generation, Snapshot.Revision, Declarations);
```

The binding posts work to the existing GUI loop and acknowledges Opened only
after the exact native region, current attachment and actual frame are proved.
The provider receives copied data outside all native Rune callbacks. It must
not destroy the borrowed controller or binding during its active owner turn.
Retain the provider for pending cleanup; do not recycle a provider token for a
different source. Reimport requires registration at the new exact native
generation and revision. The first managed-menu protocol supports one
explicitly registered ordinary menu mount per host.

### Retiring a managed VCL presenter

Call `Binding.BeginRelease` on the owner thread while the original provider,
controller, visible slot and presenter can still serve their existing window.
The call disables input immediately, including when requested during provider validation. The application continues its normal
message loop. An open popup uses the normal frame path for dismissal and a later actual draw
to confirm closure. An already-closed current draw can be reused after checking
the same session, geometry and applied window region. The managed adapter
samples closed geometry at the return of a native draw and compares the later
frame notification with it. Input or a resize between those two points can
invalidate the sample. The dispatcher
settles the original accepted requests in native close order. This includes a
request whose `Opened` was never acknowledged. Its provider receives
`Closed` with `Presented = False`. Retirement declines incoming `Requested`,
`Opened` and `Action` tickets before provider validation. An earlier entitled
`Closed` retains its original native reason and commit authorization. A new
root-switch source transaction cannot begin during retirement.

Keep the original references until `Binding.ReleaseReady` returns true on a
later owner turn. The owning form can defer its initial close request, then
resume that request when ready. It can then free the binding and presenter,
change the slot's parent, or install a successor. A recreated HWND in the
original attachment requires a fresh closed frame for the new generation.
A stalled or hidden presenter may have to be restored to a drawable state.
Avoid blocking the GUI thread while waiting.

Direct `Free` is supported for an unused binding with an empty queue and for a
settled binding with an empty queue and a proven current closed presentation.
A pending offer, outstanding close or ongoing release raises
`ERuneBridgeBusyError` before destruction of the binding, presenter or native
surface. Keep the reference when handling this error. Delphi's `FreeAndNil`
clears its variable before it calls the destructor. Use it after successful
preparation. Closing an enclosing form or changing its parent requires the
same ordering. An application must retain its original provider to receive its
close events. If the provider itself is destroyed, no substitute receives its
events. In that case readiness reports detachment without provider delivery.
Leave the binding's installed wake and presentation handlers in place until it
is ready. The published `Surface`, `Session`, and managed dispatcher are borrowed.
Direct dispatcher `Free` or `Retire` and controller close/destruction also veto
an installed transport, pending native offer or original claimed close credits
before altering the original live host. A detached transport has its exact
completed release proof; only the original controller can attest that its native
host has actually been destroyed. An unexpectedly missing dispatcher/controller
while its watched provider survives is not successful release. Actual weak
removal of the original provider is distinct from that loss, and permits final
cleanup without inventing a replacement or replaying an event. Readiness denotes
transport settlement, not that an application's own business callback succeeded:
an original provider may decline or raise, and the application must preserve its
existing uncertain-source/failure policy before exposing native values.
Use the owning presenter's release protocol for lifecycle changes.

A manual full-window native transport (not `BindRuneVclManagedMenus`) owns the
same ordering. Before detach, retain its original receiver and exact session,
check `NoPendingOffer` and zero `OutstandingCloses`, and fence new source
work using `BeginTerminalDrain` with its existing presentation method and
exact original scope. Disarm input while the surface is still drawable. A
served menu requires a genuine current **closed Drawn** and live window geometry
after settlement, not merely a negative open witness or an idle queue. The
unused no-pending/no-credit transport needs no invented Drawn. Recheck the
same scope/credits/pending before paired `ReleaseTransport`; only then may
the application detach the native slot or close its controller. A later
reattachment starts a new transport and exact current declaration registration;
keep input disarmed until a new actual Drawn. A canceled or incomplete owner
close is not permission to resume the old retiring transport. An unsuccessful,
unexpected endpoint removal is not a completed native close even with zero
recorded credits; only the admitted successful guarded native close, or actual
original provider removal, can resolve that terminal endpoint disposition.
The masked presenter observes the original guard receiver independently of the
component owner's sibling notification list. Actual ownership removal of either
endpoint retires only its exact installed guard and frame method, and fences the
former still-live presenter against further input; it does not synthesize a
successful native close. A subsequently detached original provider cannot leave
a method pointing at the freed binding even if the old presenter survives.

A raw owner uses the five `rune_bridge_ribbon_menu_*_v1` functions. The
`ribbon_menu_wake` event is only a post/wake signal. Read the bounded inert
offer, validate the source and actual presentation, claim the exact ticket,
stage a Requested reply if appropriate, then finish the claim once. A stale
or declined ticket never authorizes a new application action. Pending requests and unacknowledged presentation expire. An unclaimed action
expires five seconds after the leaf is consumed, even if no offer is read;
an owed Closed cleanup remains bounded and pending until exact claim, explicit
decline or receiver detachment. Closed cleanup preserves reverse branch order.
A claimed owner callback is not automatically retried. Registration, replies and owner declarations are
strictly bounded and transactional. The native wire schema describes the
precise fields and limits.

The VCL binding uses the existing bounded, rectangular ordinary-menu overlay.
An unmanaged or standalone transport must not claim a visible native popup
from a logical open alone. Compound editor palettes, arbitrary native
floating windows and application-specific source focus or commit rules need
their own explicitly supported integration; do not substitute ordinary menu
buttons for them. The current source-owned Ribbon editor profile is
`dateField` only. Ordinary edit, single-selection combo, spin and font
combo editors use the native-local commit contract. A searchable
multi-selection combo or a dedicated source-owned search/submit editor is
not an ordinary managed menu.

### Persistent owner-checked menus

For a menu whose checked rows stay open while the owner changes its selection,
set `Declarations[0].Profile := rmpPersistentChecked` before `RegisterAt`.
The default `rmpRegular` remains a one-shot ordinary menu. The persistent
profile supports direct `toggleButton` rows and separators, not arbitrary
editors or nested providers within that checked level. A regular parent can
declare a distinct persistent child provider. Each provider retains its own
exact source, branch and checked-state revision.

For a persistent `rmmRequested`, return a complete fragment with a positive,
application-owned source revision and exact stable row IDs. For example:

```xml
<menuContents sourceRevision="1">
  <toggleButton id="showNames" label="Show names" pressed="true"/>
  <toggleButton id="showLabels" label="Show labels" pressed="false"/>
</menuContents>
```

For `rmmAction`, verify `SourceRevision` and the current owner selection
against `CheckedState`, including disabled and hidden rows. `Leaf` and
`Pressed` identify the exact requested change. Execute the owner operation
once, then return `Reply.SelectionRevision` (strictly greater than the
offered source revision) and `Reply.Selection`, a **complete authoritative
readback** in the same stable-ID order. The readback may reflect related
owner-side changes. Leave `ContentsXml` and `Nested` empty for this action.
The renderer keeps the checked menu open, disables its pending action surface
until the owner result is resolved, and does not optimistically change checked
state. A stale, failed or uncertain result is never replayed.

The receipt's `Dirty` flag is sticky after an accepted action, even if the
selection later returns to its initial values. For `rmmClosed`, execute a
source close-commit only when `Offer.Commit` is True and the exact source
incarnation remains valid. A clean close, unpresented cancellation, invalidation,
or uncertain owner result is cleanup only. `Presented` alone does **not**
authorize business commit. A genuine Escape, native outside gesture, or true
owner deactivation may commit the accepted dirty selection once. For a bounded
native outside/deactivation commit the offer carries the exact applied frame,
session, binding, viewport and popup witness; validate those identities as
part of the source gate, rather than treating any focus loss as a source close.
A provider's return and source-side errors do not authorize an automatic retry.

For the initial interactive adapter use the bounded Win64 VCL Ribbon binding.
See the neutral persistent-menu acceptance fixture for deferred owner delivery,
native sibling click/focus, Escape, clean close, dirty toggle-back, deactivation
and invalidation. This does not claim support for arbitrary floating windows,
compound editors, or application-specific focus rules.
