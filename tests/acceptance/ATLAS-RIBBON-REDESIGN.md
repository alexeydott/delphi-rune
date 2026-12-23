# Atlas Ribbon redesign: independent acceptance

## Frozen starting point

The installed Win64 files were inspected, not rebuilt or executed, at clean
canonical source `f6999cd2aa493d2e59887e927e38efaafdacad12`:

| Installed file | SHA-256 |
| --- | --- |
| `RuneGuiDemo.exe` | `b4f5d908d1940bcd1bb143b694373c089ff6a55a84d24208451f4ea3a9bf707a` |
| `rune_bridge.dll` | `e7ee1b8c0a37afc6a737a1062efa14e0c12e79dafac04f6e8e1450d74fe49c31` |
| `RuneCurrent-SHA256SUMS.txt` | `c8b2bfffa0be00f98b129fa9737461be891d6e458c16d71a2236af70aafdd7d1` |
| `atlas-samples/sample.atlas.json` | `2e8d8da2ce77b16a51aaf2ec6809cbf3a83d06fb884710c45eaa38fcb9ce4ae8` |
| `atlas-samples/alpine.png` | `bb50e0440251ecd198a3c5150b41b4f527dad3ab5942eeb436f14ad2e43457cc` |
| `atlas-samples/dunes.png` | `9794bad4cd4e5319a78870fc165ef91dd704aca00afd50fce506571861f4c6d7` |
| `atlas-samples/tidal.png` | `3319c4f12a79cf5838bde181777735f6a377145a081a7ef906e1f332e4a58ebe` |
| `atlas-samples/midnight.png` | `c8a3e1c180a93fd5ebaea971390b0ac5f2118b6dad18101644addaa0e1f67514` |
| `atlas-samples/mesa.png` | `2f441f898eed708f8d51f2f5cf00b01e786704a465f362239ade2609afef7dc8` |
| `atlas-samples/polar.png` | `8347649a31ef1620532ff04d89b684e465fc667bc70075790281dcf407e2e08e` |

Historical evidence is a regression oracle, not a pass on the redesign:
`build/bridge-audit/atlas-content-theme-win64-0270d5d7/receipt.json`
(`1b3a618f2e8c6907966a1ed36910e805bc71f0b6e81aca765aee0e3cc29ff7c2`)
documents actual Atlas content pixels and control interactions at 144 DPI on
the older pair. `ribbon-wave3-independent/scoped-pass-b1ab3ff-e7ee-ce2e.json`
(`75246d28bea7f293ba99c81b3fd4deadba19faad1d15e4a140af11cbeaf450a9`)
demonstrates standard Ribbon behavior on the current DLL, not the new Atlas.

## Acceptance matrix

All actions below refer to the unchanged **packaged RuneGuiDemo.exe** in a private
Win32 desktop, unless explicitly marked *instrumented*. Resolve visible actual
UIA control bounds for each action after layout or focus settles. Scope by native
role and actual UIA ancestor, not a fixed X/Y coordinate, a duplicate label, or a
Delphi method call that bypasses the GUI. A screenshot is corroboration, not a
substitute for a state/event check. Optional trace is an observation channel;
it must not manufacture clicks or owner decisions.

| Area | Preserve or newly prove | Previous test to migrate/compare |
| --- | --- | --- |
| A01 real navigation | Atlas, Controls, Layout, Features are actual Ribbon tabs, not old FMX buttons. Illustrations are contextual to Atlas. File is a full Backstage pane with real pages and visible commands. A single F10/KeyTip/Tab/Enter/Escape/key press reaches exactly the expected action; File close returns focus and does not change the active normal tab. No duplicate/hidden background commands. | `features_native.py`, `gallery_native.py`, `gui_ribbon_surfaces_wave3_win64.py` |
| A02 File and persistence | Open, New, Save As, Import PNG, Export view, Add card, Apply/Revert still work. Empty optional path opens the native dialog owned by this exact HWND; Cancel keeps state. Safe generated test files exercise typed relative paths, Unicode, a full untruncated manual path, and the fresh-process round trip. Actual JSON asserts key, title, caption, ready state, order and original PNG bytes. Overwrite refusal, failed Save As, missing/malformed/empty Open and invalid import retain prior document, draft, file bytes and current visible art. Test protected samples only in a disposable copy if needed. | `atlas_native_edges.py`, `atlas_draft_transitions.py`, `RuneAtlasTests.dpr`, instrumented `autopilot/atlas.py` |
| A03 draft and undoable choices | First/repeated edit marks pending, enables Apply/Revert and updates the proof; attempted switch to another card (including scrolling to it) does not discard the draft. Revert restores the previous title/caption/ready and pixels; Apply keeps the work. Declining discard through New, Open, and Close leaves the current draft; affirming deliberate discard is tested with only fixture data. Verify revisions/action count where observed. | `atlas_draft_transitions.py`, `atlas_native_edges.py`, `atlas_index_resize.py` |
| A04 six real studies | Gallery has six distinct visible usable tile IDs (alpine, dunes, tidal, midnight, mesa, polar). If responsive layout collapses it, traverse the actual parent menu and reach with wheel/End as needed. Hover/Escape changes no draft or saved asset; each real choose then exported/saved file must contain the corresponding original PNG, not a generated thumbnail. PNG export uses design dimensions and well-characterized original RGBA pixels in the proof crop, without stale modal screenshot. | `atlas_image_modes.py`, `atlas_native_edges.py`, old optional sample strip in `autopilot/atlas.py` |
| A05 global appearance | A single shared Theme toolbar exists in the header across four main tabs **and while File is open**, at 940, 520, and requested 340 DIP. When insufficient width, real Theme menu remains focusable and works. System/Light/Dark requested policy vs effective palette, no old footer/theme duplicates or hidden background actions, no global OS setting changes. Preserve unsaved data, caret, selection, nested tab and popup focus semantics. Verify actual Light/Dark/System local pixels incl. active Data catalogue/note headings and selected diagnostic-card detail contrast >=4.5:1. | `demo_appearance_win64.py`, `atlas_content_theme_win64.py`, `atlas_selected_detail_win64.py` |
| A06 inputs, editors and search | Unicode control/table editors, normal/disabled toggle and checkbox, min/max/range slider, radio/switch/progress, number/date/color, popup input. In the actual searchable Controls/Features input (or any new card search), type an absent term and observe honest empty result/stable previous selection; choose a real result by ID. Edit F2/Enter/Tab; read-only/invalid/ESC drafts do not publish; verify Delphi-owned new value by reselecting it. Use native keyboards or returned Win messages honestly; no inference of OS IME. | `input_gallery_native.py`, `gallery_native.py`, instrumented `autopilot/features/{inputs,lower,grid}_profile.json` |
| A07 data, overlays and events | Tree expand/select (stable keys), table sort both directions/resize through grip, nested tabs, splitter, collapse, selection, hints and context menu. Popover/toast and dismissible modal; background commands inert while blocked. Every accepted action appears once, not a raw/hypothetical callback; preserve retained scroll and draft across navigation. | `data_nav_native.py`, `overlay_native.py`, instrumented `autopilot/features/{data,overlays,events}_profile.json` |
| A08 drag and drawing | Ordinary native internal held drag, outside release, A/B drop, Esc/reset, first-motion ownership. Optional existing instrumented OLE test uses the real registered DropTarget and two Unicode scratch files (not a fake callback/WM_DROPFILES, and not a literal mouse drag from Explorer). Vector action changes real pixel geometry while the SVG retains independent artwork. Verify animation play/pause/resume/seek/stop/reverse through visible distinct poses; no activity while invisible if measured with real frame counters. | `gallery_drag_native.py`, `features_native.py`, instrumented `autopilot/features/{pointer,events,animation}_profile.json` |
| A09 viewport and designer layout | 940, 520, and requested 340 DIP actual client bounds and observed DPI; old enlarged size and real anchor points when useful. Preserve workspace x/y scroll, inspector wheel/End, layout docking, nested horizontal scroll and the re-anchored action across sizes. The header does not block access to the page. A clamp is recorded as a product limit, not a pass at the requested width. True UIA geometry and old independent content crops (not stale coordinates), label contrast and outside-ROI invariants. | `atlas_index_resize.py`, `gallery_adaptive_native.py`, `RuneFmxLayoutFixture.pas` |
| A10 exact renderer and instruments | Same release binary exact loaded DLL via PID/module witness. CPU and GPU/Auto actual backend from supported telemetry (no claim from flags or timing alone; fallback reported separately). /evidence/ no external clicks, no changes to Windows DPI/profile/font installation or GPU preference. For Autopilot, use existing test-only Delphi build sharing the presenter and real Rune input; PID-scoped observation, only after launch. Do not equate instrumented with release, user desktop input, per-monitor transition or OS IME. | `check_renderer_modes_win64.py`, `autopilot/{atlas,gallery}.py`, `autopilot/features/README.md` |

### Running and reporting

Do not run the old positional Atlas scripts against the redesigned UI without
migrating their locators. In particular the former top buttons, bottom Studies
strip and footer Theme controls are supposed to be absent. Preserve the old
expected outcomes instead of changing the old clicks until screenshots look
plausible. For complex renderer controls, derive within-widget coordinates
(slider track, resize grip, alpha pixel region, drag destination) from the
presented semantic box and measured client dimensions.

A successful independent GUI receipt names package and sample hashes, exact
loaded module, actual client geometry/DPI, tested paths and their state/event
and content evidence. Keep raw diagnostic screenshots, generated documents, and
any test-only Delphi executable in ignored project-local staging; preserve a
small verified receipt before cleanup. No current-redesign outcomes are asserted
by this baseline inventory.



## Running the new suites

Use the hashes of the staged **Win64 package**, not of an installed older test program.
Run a named arm alone for a bounded reproduction; omit --only for the five primary arms.

    python -B tests/acceptance/gui_atlas_ribbon_win64.py --exe build/win64/RuneGuiDemo.exe --exe-sha <exe-sha256> --dll-sha <dll-sha256> --out target/atlas-exact-qa --only shell
    python -B tests/acceptance/gui_atlas_ribbon_win64.py --exe build/win64/RuneGuiDemo.exe --exe-sha <exe-sha256> --dll-sha <dll-sha256> --out target/atlas-document-qa --only document

The runner verifies the module actually loaded by its own HWND. Add --expect-dpi 144
only when the monitor really has that scale. It does not change Windows settings,
invoke UIA patterns to mutate the model, send global input, or touch packaged
assets. It uses real UIA data, targeted Win32 input, actual application-created
JSON/PNG, and PrintWindow pixels; these are not physical input, native IME, or
compositor scanout. Failures retain receipts and the last screenshots. A scope
with only visible worksheet buttons is not a pass for all its editor controls.

The separate test-only Autopilot check needs an instrumented RuneAutopilotDemo.exe
built from the same Atlas presenter, an explicitly chosen Autopilot.Mcp.exe, and
the pinned package's assets and bridge:

    python -B tests/acceptance/autopilot/ribbon.py --exe <RuneAutopilotDemo.exe> --bridge <rune_bridge.dll> --autopilot <Autopilot.Mcp.exe> --assets <atlas-samples> --exe-sha <fixture-sha256> --dll-sha <dll-sha256> --out target/atlas-autopilot-qa --extended

The MCP driver resolves its clickable Ribbon roles from the live private window,
checks client size and DPI before sending a click, and confirms the real state
afterwards. It does not reuse historical absolute coordinates. No old profile is
counted as migrated simply because an instrumented program can start.

Use --only layout or --only smoke for a successor with only layout or packaging
changes, without rerunning the whole matrix. Layout geometry is picked from live
UIA and painted anchor regions across three sizes, and the lower caption must
not overlap the rail.

With --extended, the instrumented runner verifies actual owner statuses for
vector redraw, independent SVG pixels, and owner animation play/pause/seek/stop.
It uses the test-only pre-existing Win32 OLE probe to hand two fixed Unicode
local files to this process's real registered IDropTarget, tests leave/no-op,
and verifies the exact input hashes have not changed. This does not claim
physical mouse dragging from Explorer or system IME coverage.
