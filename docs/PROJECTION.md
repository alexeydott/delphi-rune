# Reference form projection: shared model

`RuneProjection.pas` is a common Delphi and FPC writer for an already instantiated, trusted visual tree. It reads no DFM/LFM file, calls no component constructor or event, and owns no native window or live reference. It is **not** the same as native control embedding. The caller and the toolkit adapters retain all source objects.

- Supported node kinds: form, panel (plain layout), label, button, ordinary single-line edit, and two-state checkbox. A plain panel is a container, not a promise to reproduce VCL/LCL paint or border styles.
- Geometry is the resolved local parent-client rectangle in DIPs for one reference size. There is no responsive layout, tab-order, owner-draw, image, menu, event-dispatch or binding implementation in the shared writer. Such features need their own adapter/behavior contracts. No rasterized substitute or placeholder is emitted.
- IDs are exact on the wire. `RuneProjectionId(scope, sourceName, structuralPath)` preserves a plain ASCII component name and percent-encodes UTF-8 for reserved or non-ASCII name characters. `FrameA/Apply` and `FrameB/Apply` identify separate owner scopes. An unnamed node uses a reserved `@` prefix plus its encoded structural path; its ID can change on structural edits. Do not use localized captions as keys.
- Call `SetSource(node, sourceName, sourcePath)` on each accepted node to retain the original Unicode identity and exact wire ID in the in-memory index. `SourceInfo` never serializes the path. `FindWireId` returns a node only for the **exact** spelling; wire IDs are rejected at construction if their ASCII-case variants collide. Two UTF-8 byte sequences are never silently collapsed by Windows/FPC locale folding.
- Rejections are structured: `Code`, `Path`, `SourceClass`, `PropertyName`, `MessageText`. Inspect `DiagnosticCount`/`Diagnostics[]`. `Reject` aggregates errors; invalid core calls raise `ERuneSerializationError`. A rejected document can never publish partial JSON. Pass no secrets to diagnostics. In particular, adapters must reject password/hidden-echo editors **before** reading their Text and reject unsupported tri-state or owner-drawn controls.
- Reference limits: finite geometry within ±1,048,576 DIPs, nonnegative extents, 32,768 nodes, 60 nested nodes including root, 4,096 encoded bytes per ID, 16 MiB serialized UTF-8, 256 retained diagnostics. Ordinary edit length uses UTF-16 code units; no independent cap when zero. No NUL or isolated surrogate may enter a property. A bounded ASCII JSON writer escapes non-ASCII text into standard Unicode escapes; decoding restores the original text, including supplementary characters. The writer does not read process-wide locale settings for the decimal separator.

## Checks

`RuneProjectionTests.dpr` builds in RAD Studio 23 Win64 and FPC 3.2.2 Linux. Independent `verify_projection.py EXE LIBRARY` parses the executable's `--fixture` output and feeds it to the actual bridge. It verifies the positive fixture and a negative edit-length mutation. It never installs a DLL or displays a window. Compiler outputs and captures are local and must not be packaged. The test project is under `tests/acceptance`; its outputs stay under the ignored project target directory.


## Toolkit adapters and a hidden blueprint

The VCL reader lives in `delphi/VclToRuneJson.pas`; the Linux GTK2 Lazarus
reader is `delphi/LclToRuneJson.pas`. Both accept an already-created,
trusted form, use its **resolved parent-client geometry** and retain weak
typed event targets for that snapshot. The standalone window is drawn by
Rune. The toolkit source form remains hidden; this is separate from
[embedding real native controls](EMBEDDED-CONTROLS.md).

```pascal
// A normal form created from your application's trusted DFM or LFM.
Json := SerializeVclFormToRuneJson(Blueprint); // or SerializeLclFormToRuneJson
// For event routing, retain TVclRuneProjection or TLclRuneProjection:
// Controller.LoadTree(Projection.ToJson);
// Controller.OnControlEvent := HandleControlEvent;
// Controller.RunStandalone('Projected document', 510, 300);
```

The exact supported class family is the common form/panel/label/button/edit/
two-state-checkbox subset. Password or nonnormal echo, unsupported native
filters, hidden/disabled ancestor interactions, invalid IDs or event payloads
and unsupported control classes are rejected explicitly. This reference version
does not reproduce arbitrary native styles, control subclasses, tab ordering or
complex responsive layout; rebuild the snapshot if the trusted blueprint
structure or source properties change. There is no arbitrary DFM/LFM parser.
