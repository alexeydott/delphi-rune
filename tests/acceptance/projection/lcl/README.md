# Lazarus responsive projection acceptance

Compile `ProjectionLclLayout.lpr` with the same Lazarus GTK2 units and checked bridge ABI as the other Linux demos. The linked LFM is trusted compiled application code; no arbitrary LFM input is parsed. Run:

```sh
python3 tests/acceptance/projection/lcl/verify-layout.py --exe /absolute/ProjectionLclLayout --lib /absolute/librune_bridge.so --dpi 96 --out /fresh/dir96
python3 tests/acceptance/projection/lcl/verify-layout.py --exe /absolute/ProjectionLclLayout --lib /absolute/librune_bridge.so --dpi 144 --out /fresh/dir144
```

Requires Xvfb, X11/XTest, dbus-run-session, xwininfo, xrdb, and Python Pillow. Each run creates its own display. First a separate real mapped GTK2 form measures native control rectangles. Then an independent process loads that same compiled blueprint **once** into a standalone Rune CPU window and never maps or changes the source form. The test records connected-fill pixel boundaries for eleven controls, not the JSON's authored bounds. Five window sizes cover wider/shorter, narrower/taller, and restoration. Per-size XTest input exercises ten different real source button handlers and a stretched editor. The text input's 1px outline is outside its sampled flat fill.

The test records the native form's layout DPI and the Rune X11 client pixels separately; a 144 DPI native reference does not imply a 1.5x Rune drawable. The restored native layout must match exactly. The receipt includes SHA-256 of the local ELF/library. Strict negative cases cover scroll/constraints/spacing, invalid order, event identity, obsolete/removed source controls, protected edits, and transactional replacement.

This LCL GTK2 adapter supports recordable positive reference extents, a single visible regular dock per side or client per parent, borderless panels, default child sizing, and undocked parent-relative anchors with at least one edge per axis. It uses Lazarus's authored base bounds/parent size to resolve hidden-form geometry without showing, realizing, or rearranging controls. Controls with intrinsic sizing, linked anchors, native resize/align callbacks, nonzero padding/spacing/constraints or mirrored layouts are rejected. Custom code-driven layout or out-of-range overlap when docking strips no longer fit is not promised. Fixed snapshots keep the previous opt-in behavior independently of responsive layout.


## Interaction contract

Build `ProjectionLclInteractions.lpr` with the **same FPC/GTK2 unit paths** used for the layout test. Then run:

```sh
python3 -B tests/acceptance/projection/lcl/verify-interactions.py --exe /absolute/ProjectionLclInteractions --lib /absolute/librune_bridge.so --out /fresh/interaction-run
```

The runner uses a private Xvfb display. It checks actual GTK mnemonic handling, rejected key filters, menus, focus and tab settings, same-position ancestor replacement, and transaction rollback. It directs close requests to three actual Rune windows, covering a native form veto, an independent document veto, a retired blueprint and disposal during the callback. A veto must keep the original XID alive. No implicit close of the source form is permitted. The receipt contains the exact library SHA-256. Run the same command with `--dpi 144` and another fresh output directory to repeat at 144 DPI (default: 96); it checks the actual source form's layout DPI and records physical client extents. A separate compiled LFM in that same run is shown once as a native GTK2 form and once in each Rune projection mode. Actual XTest motion crosses the label, edit, button, checkbox and empty background; the ordered callbacks, original source Sender, real clicks and edit are compared. The form/panel raw hover handlers remain rejected: GTK2 leaves a container's own hit area on crossing into a child, unlike Rune's ancestor hover. The RTTI matrix checks 93 published pointer/drag/dock/file-drop pairs per mode, eight mapped leaf boundary assignments and 85 refusals. It also exercises actual form-registered action lists, primary and secondary shortcut refusal (including externally owned actions and manually registered lists), removal and late assignment, and acceptance of unrelated/unregistered lists and ordinary actions. Two physical XTest keys F8/F9 invoke the original GTK action; the fixed and responsive projections must reject that same form with a named action path rather than silently omit keyboard behavior.

A separate action-update regression physically types the edit value expected by a linked button's `OnUpdate`, owning action-list `OnUpdate`, or `Application.OnActionUpdate`. Real GTK must enable the formerly disabled button and execute the authored action. Fixed and responsive Rune projection reject each unsupported assigned update policy by the affected control path and property. The runner also proves ordinary linked `OnExecute` still works in both modes. Its metadata matrix covers list-free and externally owned actions, unrelated/unlinked actions, late relinking, a disabled captured sibling, actionless editing blocked by a newly unsupported captured dependency, detached targets, atomic failed replacement, and removal restoring the previous route. No native idle updates are synthesized.

## Public example floating-point scope

On Linux x86-64, also compile and run `ProjectionFloatScope.lpr` against the Pascal SDK units, then run the rebuilt public `RuneProjectionLcl --self-test OUT` in private Xvfb with the matching bridge. The first test needs neither GTK2 nor the bridge library; it uses the public `RuneFpcFloatEnv` entry and leave functions and standard libc math `fenv` calls to verify nearest rounding and cleared flags inside, then original downward rounding and the original FE_INEXACT flag after cleanup. The second runs the actual example's full scope, document load, PNG rendering, typed handlers and form/controller teardown. These are separate checks, not a claim that the headless test directly reads the example process's FPU state.
