# VCL DFM projection proof (Win64)

The sole visible window in this example is a standalone **Rune** window. Delphi constructs an ordinary, trusted VCL form from its compiled DFM and never shows that form. The VCL form is the layout blueprint and owns the edit, checkbox, and button handlers. This is a projection, not an embedded child window and not a DFM file importer.

## Two ways to consume the adapter

```pascal
// One-shot, validated reference snapshot; no object references escape.
Json := SerializeVclFormToRuneJson(Blueprint);

// Keep the adapter only if the editable Rune scene must route back to this form.
Projection := TVclRuneProjection.CreateProjection(Blueprint);
Controller := TRuneHostController.Create(nil);
Controller.OnControlEvent := HandleControlEvent;
Controller.LoadTree(Projection.ToJson);
Controller.RunStandalone('VCL DFM projected by Rune', 510, 300);
```

The callback is an ordinary Delphi method. It applies an exact typed press or change to the originating VCL control; an authored VCL handler updates its document. The owner publishes changed values explicitly. Assigning an identical edit or checked value does not replay the handler.

```pascal
procedure TProof.HandleControlEvent(Sender: TObject; const Event: TRuneHostEvent);
begin
  if Projection.DispatchRuneEvent(Event.ControlId, Event.Kind, Event.Payload) then
    Controller.SetText('Details', Form.Details.Caption);
end;
```

Create/use the projection on the VCL main thread; do not destroy the model, controller or adapter in their own event callback. Release the controller and projection before destroying your blueprint. The resizable Rune window uses a **fixed reference snapshot**: no live recreation of arbitrary VCL Align or Anchors, no generic RTTI calls, no automatic diffing of unrelated changes.

## Supported source contract

- A normal application TForm descendant as root; exact stock TPanel, TLabel, TButton, single-line TEdit and two-state TCheckBox as descendants. A panel may contain supported controls; unsupported visual classes block the whole snapshot even when hidden.
- Parent-client bounds are resolved at the actual VCL layout scale (PixelsPerInch); the native HWND monitor DPI need not match after a deliberate ScaleForPPI. No native window is shown to measure layout.
- Captions, edit Text/TextHint/ReadOnly/MaxLength (UTF-16 units), checked state, individual Visible/Enabled and their ancestors. The unshown blueprint root is conceptually visible. Plain double ampersands become a literal ampersand; an authored keyboard mnemonic or default/split/modal button does not silently degrade to a plain control.
- An optional owner scope disambiguates component names; nameless controls use deterministic structural paths. Duplicate names, protected edits (including a native password mask), unsupported semantics, ambiguous or invalid Unicode payloads do not dispatch. Rebuild a snapshot after renaming, reparenting, restructuring or changing projected properties.
- Non-client drawing, VCL style/font fidelity, tab order parity, custom painting, custom component subclasses, frames, grid items, accelerator emulation and arbitrary event names are **not** implemented by this first family. Do not read untrusted DFM input with this example. No new DLL entry point was needed.

## Run and verify

Run `RuneProjectionVcl.exe` from the Windows demo package. The default
interactive launch writes no report files. For tests, explicitly supply
`--self-test OUT` or `--gui OUT` with a new output directory. The matching SDK
library is the single canonical `build/win64/rune_bridge.dll`.

The repository acceptance script is
`tests/acceptance/verify_projection_vcl_win64.py --exe EXE --bridge DLL --capture-dll WGC_DLL --out OUT`.
Build the window-only Windows Graphics Capture helper with
`benchmarks/rune-animation/build-wgc.cmd` in a disposable directory.
The test sends target-specific messages to its own Rune HWND, compares actual
compositor pixels and checks the exact native module, authored VCL callbacks
and the hidden blueprint. It is not a physical-input latency benchmark.
