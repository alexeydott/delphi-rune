# Lazarus responsive projection acceptance

Compile `ProjectionLclLayout.lpr` with the same Lazarus GTK2 units and checked bridge ABI as the other Linux demos. The linked LFM is trusted compiled application code; no arbitrary LFM input is parsed. Run:

```sh
python3 tests/acceptance/projection/lcl/verify-layout.py --exe /absolute/ProjectionLclLayout --lib /absolute/librune_bridge.so --dpi 96 --out /fresh/dir96
python3 tests/acceptance/projection/lcl/verify-layout.py --exe /absolute/ProjectionLclLayout --lib /absolute/librune_bridge.so --dpi 144 --out /fresh/dir144
```

Requires Xvfb, X11/XTest, dbus-run-session, xwininfo, xrdb, and Python Pillow. Each run creates its own display. First a separate real mapped GTK2 form measures native control rectangles. Then an independent process loads that same compiled blueprint **once** into a standalone Rune CPU window and never maps or changes the source form. The test records connected-fill pixel boundaries for eleven controls, not the JSON's authored bounds. Five window sizes cover wider/shorter, narrower/taller, and restoration. Per-size XTest input exercises ten different real source button handlers and a stretched editor. The text input's 1px outline is outside its sampled flat fill.

The test records the native form's layout DPI and the Rune X11 client pixels separately; a 144 DPI native reference does not imply a 1.5x Rune drawable. The restored native layout must match exactly. The receipt includes SHA-256 of the local ELF/library. Strict negative cases cover scroll/constraints/spacing, invalid order, event identity, obsolete/removed source controls, protected edits, and transactional replacement.

This LCL GTK2 adapter supports recordable positive reference extents, a single visible regular dock per side or client per parent, borderless panels, default child sizing, and undocked parent-relative anchors with at least one edge per axis. It uses Lazarus's authored base bounds/parent size to resolve hidden-form geometry without showing, realizing, or rearranging controls. Controls with intrinsic sizing, linked anchors, native resize/align callbacks, nonzero padding/spacing/constraints or mirrored layouts are rejected. Custom code-driven layout or out-of-range overlap when docking strips no longer fit is not promised. Fixed snapshots keep the previous opt-in behavior independently of responsive layout.
