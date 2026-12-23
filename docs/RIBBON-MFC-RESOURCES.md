# MFC Ribbon resources: what the converter actually imports

In the full source checkout, the four licensed `.mfcribbon-ms` files in `examples/pascal/RuneRibbonGallery/samples` contain UI definitions, not the original application code, resource DLLs or bitmap strips. The standalone `MfcRibbonToRibbonX` (Windows) / `mfc-ribbon-to-ribbonx` (Linux)
belongs to the complete demo build; the private SDK archive includes only the
reusable Pascal converter units, not these sample files or the converter EXE.
Both routes can recreate a command surface without guessing the application's data. The following counts are **occurrences** per original file, not counts of distinct bitmap files:

| Source | Color palettes | Galleries | Undo lists | Bitmap references |
| --- | ---: | ---: | ---: | ---: |
| BIM | 0 | 0 | 0 | 10 |
| FBX | 1 | 0 | 0 | 8 |
| RibbonGadgets | 10 | 5 | 1 | 22 |
| Tulip | 0 | 0 | 0 | 15 |

### Color, galleries and Undo

* Each `Button_Color` becomes a real `colorPalette`. Decimal MFC R,G,B is preserved as `#RRGGBB`, including black. A nonempty Automatic or Other label creates the corresponding option; the option's tooltip, placement, border and sample RGB are copied when present. Gadgets command **32930** calls its *Automatic* option “No Color” and supplies white. The converter keeps that label and sample; it does not infer a transparent color or the distinct Rune `noColor` state.
* Each `Button_Gallery` becomes a `gallery`. The five examples name native strip **164** and give 64×48 cell dimensions. None contains tile records, pixels, captions or stable tile IDs. All five therefore start empty. Gadgets command **32885** also has three real child commands (**32864/32865/32866**); these remain buttons inside the gallery, not fictitious thumbnails.
* `Button_Undo` becomes an `undoList`. Its entries and the application's undo operations belong to the owner. Seeing an Undo button is not evidence that any particular history entry exists.
* The converter retains `DEFAULT_COMMAND` as `defaultCommand` (split primary vs. disclosure only), `BUTTON_MODE` as the inverse of `inline`, genuine cell/column hints, `ALWAYS_LARGE`, menu resize direction, tooltip and original command identity. `ICONS_IN_ROW=-1` is represented by automatic columns (0); native `SIZE_ICON=0,0` does not invent a cell size. A source `menuResize` preference is a hint, not a guarantee of Win32 popup geometry. A bound collection routes commits to the adapter name `MfcCommand` and transient previews to `MfcPreview`. These names are metadata for Delphi, not C++ callbacks discovered in the resource. No code is invoked during conversion.
* The source fields are retained in `nodes[].mfc_collection`. Notices distinguish owner-supplied swatches, thumbnails and history from missing data. Unrecognized native `GROUPS/ITEMS/COLORS/HISTORY` dialects are reported rather than silently interpreted. For actual Rune collection population and event handling, see [the Pascal owner API](RIBBON-COMMANDS-PASCAL.md).

### QAT, File and contextual tabs

All four sources produce a real Quick Access Toolbar and Backstage/File page. The 18 QAT placements reference their original command (including the primary part of a split), not copies with separate state. Three Gadgets placements are initially unpinned; a hidden occurrence is not a disabled command. A unique QAT-only source ID can declare a command under `commands`. Missing or ambiguous references are reported and not rebound to a different control. Repeating the same command in the QAT is rejected, regardless of pin visibility. The limit is 256 placements.

Backstage keeps the File commands and the resource's recent-list label and width. It never searches the machine for recently opened files. The Delphi owner supplies real recent entries and decides how to handle a selected entry. Tulip has four actual context groups with unchanged child tab labels. They start hidden unless `--show-contexts` is requested; that switch does not undo an explicit source `VISIBLE=FALSE`. An MFC accent enum such as 0 is not a literal RGB color. The remaining `TAB_ELEMENTS` application/tab-row commands have one documented compatibility group (seven top-level commands, 32 elements including nested commands across all four sources). They are not represented as QAT placements or File entries.

### Optional: provide real bitmaps from your Delphi/FPC application

A numeric resource ID is neither a path nor artwork. The CLI has **no asset search path**: no resource DLL, archive, URL or companion report is loaded. A short exact command-name whitelist can produce a *semantic Rune symbol*, never the original bitmap. All 55 original image references in those source-checkout, asset-free samples explicitly report `resolution: "unresolved"`.

The in-process Pascal entry points `ConvertMfcRibbonBytes/Text/Stream` and `ConvertMfcRibbonFile` accept an optional final `TMfcRibbonAssetResolver`. Use the original **bytes or stream** when binding an exact file SHA-256; the text overload uses the hash of the canonical UTF-8 input instead. The importer supplies the source hash, occurrence path, strip path and name/value, generated control ID and use. A command also has a zero-based tile index; a gallery instead has index −1 and any declared cell dimensions. Do not select artwork by numeric ID alone: the same number is reusable in unrelated MFC projects.

```pascal
uses RuneMfcRibbonAssets, RuneMfcRibbonImport, RuneRibbon;

function TMyForm.ResolveTile(const Q: TMfcRibbonAssetRequest;
  out Tiles: TMfcRibbonAssets): Boolean;
begin
  Result := False;
  Tiles := nil;
  if (Q.Use <> mrauGalleryTiles) or (Q.SourceSHA256 <> FVerifiedSourceHash)
    or (Q.ControlId <> FVerifiedGalleryId) or (Q.ResourceValue <> '164') then Exit;

  // Already in memory. The owner supplied and licensed these actual pixels
  // and knows what they mean. FTilePng is a single static PNG, not a strip.
  SetLength(Tiles, 1);
  Tiles[0].Key := 'overview';
  Tiles[0].Caption := 'Overview';
  Tiles[0].Tag := 'show-overview';
  Tiles[0].Png := FTilePng;
  Result := True;
end;

// In a method of TMyForm; Source is an already-open TStream.
Converted := ConvertMfcRibbonStream(Source, False, ResolveTile);
Ribbon.LoadXml(UTF8ToString(Converted.RibbonXml));
```

Return false for an unknown request. For a command, return exactly one pre-cropped PNG; an explicit valid tile replaces any semantic Rune fallback. For a gallery, return actual ordered, labelled entries with unique keys (up to 64 ASCII letters, digits, dot, underscore or hyphen). Optional adjacent entries may share `GroupKey` and `GroupCaption`. Keys are scoped under the control occurrence. To provide data after import instead, use the normal Delphi owner API. The converter does not read or crop a sprite sheet on your behalf, install fonts, locate files by name, or know what a row of pixels represents.

Input limits per static PNG: 64 KiB, dimensions 1–256 pixels. The converter checks PNG chunks, CRCs, ordering and bounded decompression of the declared scanlines. The document limits are 128 PNG uses, 512 KiB of source bytes, 1,179,648 raster pixels and the usual 1 MiB RibbonX output (PNG bytes are hex-encoded). A PNG resolution failure, raised callback error or rejected shape aborts the conversion **before file publication**. A missing asset is not an error: the report retains its source identity and `supplied_uses` count. An invalid resource key (including a path/URL) is reported and never passed to the resolver. The callback runs synchronously in the caller's process; only the application controls where its input bytes originate.

`RuneMfcRibbonApiTests` exercises both success and failure with a **synthetic two-pixel image**, malformed PNGs, a grouped two-entry gallery, source-identity matching, partial data, and a failed resolution with existing output files. This is a pixel-supply test, not a claim that the original MFC bitmaps are included.
