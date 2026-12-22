# Ribbon UI (alpha): Office Ribbon XML import and Delphi ownership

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
- A user gesture commits the validated state first, then emits a message via
  the host's normal synchronous caller-thread event dispatcher. The Delphi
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
property batches do not partially change state.

Example authored host tree, before calling the import:

```json
{"kind":"form","name":"Main","w":960,"h":600,"fmx_layout":true,"children":[
  {"kind":"ribbon","name":"MainRibbon","align":"top","w":960,"h":160},
  {"kind":"edit","name":"Editor","align":"client","w":960,"h":440,"multiline":true}
]}
```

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
ribbon node, with `ribbon_action` or `ribbon_select_tab` and a JSON payload
containing the actual XML control ID, callback metadata and relevant committed
state. Programmatic updates are not user commands.

## Proposal audit

The scratch proposal is preserved as an original research input, not a second
maintained product. Important defects to avoid in the integrated implementation:
invalid git URL and obsolete Rune methods, reparsing on view/keypress, duplicate
IDs and unchecked hierarchy, unbounded item callbacks, guessed popup coordinates,
recursive mixed controls lost by the menu collector, stale hover timers, and
capturing mutable foreign application state in render closures. The bridge
implementation uses the pinned Rune APIs and existing lifetime/queue contract.

The Delphi façade exposes string/UTF-8 stream import, owner state operations and
explicit callback/provider refresh. The `RuneRibbonDemo` exercises embedding and
bidirectional application commands without installing Office. See its source and
the Delphi public XML documentation for the exact typed API. This is a supported
RibbonX subset, not Microsoft's entire schema or its built-in command library.

## Delphi and FMX usage

`RuneRibbon.pas` is platform-independent (Delphi and Free Pascal). For an
ordinary FireMonkey form, create or stream the `TRuneRibbonLayout` marker from
`RuneRibbonFmx.pas`, set its Name, Align, Anchors and bounds, serialize the form
using the existing FMX-to-Rune projector, then attach
`TRuneRibbon.Create(Host, Marker.Name)` and call `LoadXml(String)` or
`LoadXml(TStream)`. The marker is a leaf: FMX child controls belong in its
siblings, not inside it; imported Ribbon XML describes its internal controls.
For a standalone host use `TRuneRibbon.PrepareStandalone` before loading XML.
`RuneRibbonDemo` shows both ordinary editor state and the ribbon surviving
owner updates; `--selftest` exercises typed methods and UTF-8 streams; optional
`--trace` takes a new absolute file and logs actual demo actions without editor
text or XML payloads.

The supported XML dialect recognizes Office 2006/01 and 2009/07 namespaces,
no namespace, and the original proposal alias `http://microsoft.com` (not mixed
namespaces). It supports tab, group, button, toggleButton, dropDown/item, menu,
splitButton, separator and menuSeparator. Attributes are schema-checked;
explicit KeyTips are one to three alphanumeric characters. XML and owner patch
requests are limited to 1 MiB, 4096 controls and 4096 total item IDs, with a
maximum authoring depth of 32. Unknown attributes, DTDs and invalid hierarchy
fail without replacing the active document.

Owner values can include label, tag, imageMso symbol, KeyTip, visible, enabled,
pressed, item list/selection and active tab. `selected_id:null` or
`selected_index:null` clears selection; only one may be supplied. Reordering
items preserves selected IDs where possible. If the active tab is no longer
available, the first eligible visible/enabled tab is chosen. XML symbolic
getters `getLabel`, `getVisible`, `getEnabled`, `getPressed`, `getItemCount`,
`getItemLabel`, and `getSelectedItemIndex` are exposed in Delphi metadata.
`Refresh` invokes the application provider and publishes a single generation-
and-revision-checked owner transaction. It is not a render callback.

Programmatic patches do not simulate user command invocation or forcing focus
and popup state. Reimport XML to replace structural layout, including XML `size` (normal/large). The application
can use its own command methods for programmatic execution, with owner state
published through the ribbon controller. The live UI owns transient menu and
keyboard navigation. This avoids reentrant renderer calls and feedback loops.
