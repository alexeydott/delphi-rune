# Independent Wave 3 Ribbon acceptance

Baseline: source 1389a176 of Wave 2 and its immutable acceptance receipts.
All new runtime observations must name the actual bridge/library, consumer,
platform, current GUI geometry, fixture and, when applicable, asset digest.
A baseline observation does not become a pass for a successor library.

## Licensed starting point

| Resource | Color / Gallery / Undo | Quick Access | Application/File | Context groups | Bitmap references |
| --- | ---: | --- | --- | ---: | ---: |
| BIM | 0 / 0 / 0 | 2 in source order | 4 command occurrences and an empty, declared Recent page | 0 | 10 |
| FBX | 1 / 0 / 0 | 4 in source order | 10 commands (including nested Print actions), existing passive label/separator, original Japanese recent caption | 0 | 8 |
| RibbonGadgets | 10 / 5 / 1 | 6, including 3 originally unpinned | 10 commands, existing passive label and empty, declared Recent page | 0 | 22 |
| Tulip | 0 / 0 / 0 | 6 in source order | 18 commands including nested File actions; retain passive label/separators | 4 (Dialog, Flowchart, Network, UML) | 15 |

All five licensed Gallery controls reference an external bitmap resource,
number 164, while the licensed XML supplies neither image bytes nor an item
catalogue. Only Gallery 32885 has three genuine secondary commands
32864, 32865 and 32866, not invented thumbnail IDs. The licensed Undo command
32919 contains no application undo history. The recent-document metadata is not
a request for the app to load or enumerate actual user files. Some original
command IDs legitimately occur in more than one placement; compare both stable
Ribbon occurrence ID and original MFC ID.

Run the fixture-only inventory first:
    python -B tests/acceptance/ribbon_wave3_inventory.py

## Acceptance gates

| Gate | Expected witness and refusal conditions |
| --- | --- |
| MFC cumulative | Use the actual compiled RAD/FPC converter in both context modes for all four sources. Verify exact source-to-compound identity, supported metadata and unchanged semantic children. All original 55 bitmap provenance entries remain present, and missing gallery tiles are not invented. QAT uses canonical command references rather than cloned independent state; preserve original order and pinned bits. File's relocated command subtree, split/default commands, passive labels and menu items, and untouched context category IDs retain their semantics. Exact unaffected structure and old Wave 1/2 typed values are compared independently, not merely counted. Invalid input must not replace prior files. |
| Color | Shown palette really uses grouped swatches, accessible names, valid per-option state and a distinct automatic/default or empty choice where supported. Verify literal RGB, any supported automatic behavior and owner-managed Other; never convert an unknown/no-color option into a silent white commit. Hover/arrow preview is opt-in and transient, with a matching cancellation when appropriate; Enter/click yields only one changed commit. |
| Gallery | A separate authored true bitmap verifies actual image tiles through the renderer and keyboard-selectable cells; at least two distinguishable tiles, group navigation, stable IDs even when captions coincide, explicit disabled and missing asset variants, responsive column change and usable popup. The released MFC Gallery 32885 must still invoke its genuine secondary commands even without the bitmap. Missing named asset yields an honest unsupported/unavailable state, not an ordinary button hiding a fabricated choice. |
| Undo | Populate a bounded newest-first fixture, then highlight and preview a multi-step contiguous prefix. The accepted action publishes the exact ordered IDs/count to the owner without silently mutating the list or document. Test hard stop at unavailable prefix, both noncommittal hover/key preview and explicit Escape, stale re-entrant edits, reopened history, disabled/empty state and one-step behavior only if it is actually authored. |
| QAT | Render a separate toolbar and owner-readable customization state rather than a duplicated Ribbon group. Test pin/unpin/reorder and above/below placement; click invokes the shared original ID/tag plus the QAT occurrence ID and works for eligible commands on an inactive tab without navigating there. Hidden/disabled original or ancestor cannot be executed through QAT. Reject stale/unknown references without partial update; owner updates are silent. |
| Backstage | File opens a distinct full client pane with real pages, not an ordinary submenu; proof includes background coverage, focus/navigation, active page readback, original nested command, inert owner-supplied recent item and return to invoking control. Owner navigation/close does not echo; a user command does not close the pane or open local paths unless the owner does so. |
| Context | Authored group stays hidden until its visibility is enabled. Show label/accent and actual eligible tabs; access same tab IDs in both modes, without synthetic duplicated title. Verify hiding the active context chooses a real visible normal tab, does not act on old controls, and disabled/hidden group or child never becomes actionable. Use honest 144 DPI pixels; 96-DIP raster alone is not a per-monitor proof. |
| Asset and API gutters | Exact public ABI on paired Win64/ELF: coexistence with Wave 1 and Wave 2, strict type and bounded size checks, no half-published patch, no change on equal data, stale generation/revision refuses across load, and state-before-callback. Compare a true local PNG in a positive fixture with the missing MFC sprite, invalid encoding/replacement and oversize inputs. A same-image decode-once claim additionally requires a decode counter or equivalent renderer instrumentation; PNG equality or elapsed time alone cannot establish caching. |
| Real consumers and prior paths | Existing Delphi/FPC ABI and Win64 real window/trace; include true Linux X11 input by its owner. The shipped Studio sample must route a real QAT command; make a deliberate custom ink request and observe the owner choose actual ink; undo two edits and then the remaining edit in the real demo document; show and hide its actual Picture context. These owner interactions differ from the no-auto-mutation synthetic fixture. Native Escape, Tab, arrows, actual popup clones, disabled/visible state and Light/Dark/System at a narrow and a regular width are separately checked. Previous edit/Combo IME and pure command typeahead gates remain scoped and may not be waived. A native HWND receiving translated text is not an OS IME preedit/candidate proof. |

No acceptance item is marked complete by this plan. Tests provide synthetic
owner-managed asset and state fixtures; they never execute arbitrary paths,
launch a real document/application, alter Windows keyboard profiles, or use
desktop ownership outside the scoped test window.
