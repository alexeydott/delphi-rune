# Ribbon collections, File view and command surfaces

These are retained Rune controls in the same window and owner model as the existing Ribbon. They run through the same load/get/patch ABI on Windows and Linux. They are **not** Office automation, an enumeration of a user's recent files, or a built-in document undo engine.

| Surface | User interaction | What the application owns |
| --- | --- | --- |
| Color palette | Pick a real swatch; navigate labeled groups; optionally choose Automatic, No Color, or request a custom color | Actual colors and labels; whether special choices exist; the native/custom dialog and its returned color |
| Gallery | Select an image tile by stable ID, via the expanded grid or available inline tiles; larger grids scroll | Item order, groups, labels, tags, actual images and the selected ID |
| Undo history | Hover/focus to preview a contiguous newest-first prefix; commit a single request to undo that prefix | The history and the actual document operation. Publish new history only after it succeeds |
| Quick Access Toolbar (QAT) | Invoke pinned commands, customize which are pinned, move them earlier/later, place the toolbar above/below the Ribbon | One authoritative command per target, ordered placements, and persisted preferences if desired |
| File / Backstage | Open the **full client** File pane, navigate its pages, invoke page commands or choose an owner-supplied recent item. Back/Esc returns to the document | Page visibility and content, currently selected page, recent titles and identifiers, whether to close after executing a command |
| Context tabs | Tab headers appear and disappear with their contextual group; the optional accent and group caption identify related tabs | Which groups are visible, their colors and the selected tab. No duplicate copy of the commands |

## Try Studio surfaces in the complete demo build

This Gallery and its sample assets belong to the full source checkout or the
complete demo package, not the private SDK archive. In the SDK, use the
[starter applications](HOST-CONTROLLER.md#minimal-native-application-examples)
with the markup below.

Choose **Studio surfaces** in Ribbon Gallery, or start it directly:

~~~text
Windows: RuneRibbonGallery.exe --sample surfaces
Linux:   ./rune-ribbon-gallery --sample surfaces
~~~

This is an original, self-contained sample, not one of the four MFC imports. **Cover styles** displays three original vector designs and one embedded 32 x 24 RGBA check pattern. **Ink** has genuine swatches, Automatic, No ink, and a request that the Delphi owner answers with its named studio color, #8E3B63. It does not open a system color dialog. Under **Edit history**, first point to an older entry to preview the requested prefix, then activate it: Delphi restores the proof's previous name and position and publishes its remaining history. Reopen this sample to reset the fictional document. **Show picture tools** reveals and selects the contextual Picture tab; its Close command hides it and returns to Studio. **File > Recent proofs** lists two authored example titles. No action in this sample reads, saves or reopens a user file.

## Authoring

Use a normal Ribbon XML document. There is one `<ribbon>` and one `<tabs>` element; a document that only needs File or QAT may use `<tabs/>`. The optional sibling `<commands>` contains genuine reusable button, toggle-button or hyperlink commands that need no ordinary tab placement. A QAT `ref` may also point to a compatible command already declared on a real tab or File page.

~~~xml
<customUI><ribbon>
  <commands>
    <button id="save" label="Save document" onAction="SaveDocument"/>
  </commands>
  <qat id="quick" position="above">
    <item id="pinSave" ref="save" pinned="true"/>
  </qat>
  <tabs>
    <tab id="home" label="Home" keytip="H"><group id="format" label="Format">
      <colorPalette id="ink" label="Ink" onAction="SetInk" onPreview="PreviewInk"
        automaticLabel="Automatic" otherLabel="More colors" columns="3">
        <itemGroup id="basic" label="Basic colors">
          <item id="red" label="Red" color="#C03020"/>
          <item id="blue" label="Blue" color="#2050A0"/>
        </itemGroup>
      </colorPalette>
      <gallery id="styles" label="Style" inline="true" itemWidth="48" itemHeight="32"
               onAction="SetStyle">
        <item id="plain" label="Plain"/>
        <item id="diamond" label="Diamond"
          imageSvg="&lt;svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'&gt;&lt;path d='M8 1 15 8 8 15 1 8Z' fill='#5791ce'/&gt;&lt;/svg&gt;"/>
      </gallery>
      <undoList id="undo" label="Undo" onPreview="PreviewUndo" onAction="UndoDocument">
        <item id="resizeOp" label="Resize"/><item id="renameOp" label="Rename"/>
      </undoList>
    </group></tab>
    <contextGroup id="pictures" label="Picture tools" visible="false" accent="#347D71">
      <tab id="picture" label="Picture"><group id="photoGroup" label="Photo">
        <button id="crop" label="Crop" onAction="CropSelection"/>
      </group></tab>
    </contextGroup>
  </tabs>
  <backstage id="file" label="File" keytip="F" onAction="FileView">
    <page id="info" label="Info"><button id="props" label="Properties" onAction="Properties"/></page>
    <page id="recent" label="Recent" recent="true" recentLabel="Recent documents"
          recentWidth="300" onAction="OpenRecent">
      <item id="recentA" label="Draft" tag="owner-document-key"/>
    </page>
  </backstage>
</ribbon></customUI>
~~~

Control IDs, collection entries, groups and QAT occurrences have stable document-scoped identities. Labels can repeat or change; never use the label, current index, or the widget's screen coordinates as the persistent key. Reimport creates a new generation.

### Owner transactions

The Pascal [typed API](RIBBON-COMMANDS-PASCAL.md) supports these surfaces without hand-building JSON. The equivalent low-level operations use the existing `rune_bridge_ribbon_patch_v1`. All fields in a batch are validated together. The following are three independent bodies; supply the current `generation` and `revision` when writing state derived from a snapshot:

~~~json
{"controls":[{"id":"pictures","visible":true}],"active_tab":"picture"}
~~~
~~~json
{"qat":{"position":"below","items":[{"id":"pinSave","command_id":"save","pinned":true}]},"backstage":{"open":true,"active_page":"recent"}}
~~~
~~~json
{"controls":[{"id":"undo","collection":{"entries":[{"id":"moveOp","label":"Move"},{"id":"resizeOp","label":"Resize"}]}}]}
~~~

- A QAT list replacement includes the full candidate order, **including unpinned placements**. The target's own enabled/visible state is checked when painting and again when dispatching. Inactive-page placement is fine; a hidden/disabled ancestor is not. Declaring a reference does not clone a toggle or create a second onAction callback.
- If a selected context tab becomes unavailable, the first visible and enabled tab in authored order takes its place. With none available the active tab is absent. A requested hidden/disabled tab is rejected without applying the rest of the batch.
- Backstage opening and page selection are independent from the ordinary tab selection. A quiet owner patch can open/navigate/close it. Its recent page is usable even with no supplied entries: it shows an empty state and does not inspect the operating system.
- `collection.entries` replaces that ordered list; `collection.groups` binds group definitions by ID. The owner may preserve an existing selection by stable ID across reorder. A removed/ineligible selected item is cleared rather than rebound to the next item at its former position. Explicit selection of an ineligible entry is rejected.
- Colors use `#RRGGBB`. Automatic is a distinct selection with an optional authored representative RGB. Choosing Other asks the owner to supply a color; dismissing that owner dialog need not alter the previous selection. Use `noneLabel` / `noneTooltip` to offer an explicit No Color entry. The optional initial `noColor="true"` and owner `no_color:true` select it. Its commit has `action:"no_color",no_color:true,color:null`; an unset choice has `no_color:false`. A source literally labeled “No Color” with an encoded white automatic value is **not** transparently converted to no color.

### User gestures and reentrancy

Owner imports/patches **do not** generate user events. A real user gesture is checked against the mount, generation, revision, effective visibility/enabled state and, for transient choices, the current popup occurrence. A late action from a closed/reopened or replaced surface is not applied. The foreign callback runs after the accepted state is visible in the snapshot; it can reenter and publish a new model. A host without a Delphi event sink still commits its native state and receives the committed revision; a missing callback does not undo the model change.

| Native event | Meaning |
| --- | --- |
| `ribbon_preview`, `phase:"preview"` / `"cancel"` | Ephemeral preview for an authored `onPreview`; it does not select, advance the owner revision, pop undo entries or dispatch a commit |
| `ribbon_change`, `phase:"commit"` | Valid Gallery/Palette selection changed; read the stable `item_id`, color/automatic semantics and returned revision |
| `ribbon_action`, `phase:"commit"` | Invoke an operation. Undo sends `undo_ids` and `count`, newest first. A hidden or disabled history entry breaks the prefix; it may **not** be silently skipped |
| `ribbon_action`, `phase:"request",action:"other_color"` | Open an application-defined picker; the bridge does not install a dialog or synthesize an RGB value |
| `ribbon_navigation`, `phase:"commit"` | User changed File open/page state or QAT pin/order/position. This is separate from application command dispatch |

Set `defaultCommand="true"` (owner field `default_command`) for a split face: the primary reapplies the committed swatch, Automatic/No Color, the selected Gallery tile, or the newest eligible Undo entry; the **separate arrow** opens choices without applying anything. With no applicable value the primary is disabled, not the arrow. A repeat press is a real `ribbon_action` with `phase:"commit",action:"apply_current"`; it does not pretend a selection changed. Undo includes the exact one-entry prefix. A basic non-split button simply discloses its collection.

QAT command invocation reports the original command's `id`, callback and tag with `source:"qat"`, `source_id` set to the placement. File recent activation reports `source:"backstage"`, the page ID and selected `item_id`/`item_tag`. A path-looking tag is opaque data. The application decides whether it denotes an authorized document and what action to take.

### Art, resources and limits

Gallery entries may carry `imageSvg`, registered private `imageFont` + `imageGlyph`, an explicitly supported `imageMso`, or exact local PNG bytes as hexadecimal `imagePng`. An asset can be supplied from a Delphi stream; XML filenames/URIs never grant implicit filesystem or network access. Assets are validated/decoded at import or owner patch, not read from disk on hover or per frame. Equal raster content can be reused within one document transaction; replacing a document need not keep a global image cache alive.

A PNG is at most 64 KiB before hex encoding and 256 × 256 pixels. SVG/PNG together are bounded to 128 distinct validated raster sources, 512 KiB distinct source bytes before PNG hex encoding and 1,179,648 distinct raster pixels per document. Each distinct SVG conservatively reserves the full 96 x 96 raster area, even for a smaller output. Equal SVG strings and equivalent validated PNG hex strings (case-insensitive) share one immutable raster. To keep expanded snapshots bounded, all icon references together are also limited to 1 MiB of SVG UTF-8 or PNG hex source bytes, including repeated placements. The document/patch itself still has its separate 1 MiB UTF-8 input limit. These are runtime model limits; the MFC import converter has its own independent 128-image-use conversion limit and does not accept arbitrary numbers of image-bearing source placements merely because the runtime can share their pixels. There are at most 4,096 controls and 4,096 entries/placements/groups under their applicable budgets; at most 256 QAT placements. Colors, geometry, target kind, duplicate IDs and reference integrity are checked at the bridge boundary.

`resourceRef` preserves an unresolved owner/MFC identifier. It is not a request to read a DLL, download a bitmap or display an unrelated generic icon. Text-only Gallery entries remain legitimate. If there are no item bytes or labels, the imported Gallery can report the missing resource and accept a later owner collection; secondary command buttons are not promoted to fake thumbnails.

### What the source-checkout MFC resources actually contain

| Markup | Count in four licensed inputs |
| --- | ---: |
| Color buttons | 11 |
| Galleries | 5 |
| Undo controls | 1 |
| QAT candidate references | 18 (15 initially pinned) |
| File main categories with recent-file slots | 4 |
| Context groups | 4, all in Tulip |

The five RibbonGadgets galleries reference resource 164 (64 × 48 source cell size), but the XML supplies neither the bitmap bytes nor a tile catalogue. One gallery has three genuine secondary commands. The Undo control supplies no history; all four File recent slots supply no filenames. Bundle contents do not prove these application-provided resources exist. See [MFC resource resolution](RIBBON-MFC-RESOURCES.md) for supplying actual images, and the sample provenance next to the executable for the independently licensed files.
