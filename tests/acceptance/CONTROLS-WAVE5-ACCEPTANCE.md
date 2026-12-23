# Wave5 independent acceptance: native working surfaces

This is a test plan, not a feature claim. Exact model vocabulary, fixture IDs,
runtime dependencies and results belong to the frozen candidate's receipt.
Starting Bridge checkout: `c1aecb9f8815932ee8ce97871478c0d6a73cd264`.
On-disk Rune pin: `d2cf2fd99fc7b7307d5809ee8af0edaabce84461`.
A feature in the dependency, a successful link, or a headless snapshot does
not by itself establish the packaged interactive feature.

## Verified capabilities of the dependency, not yet of the Bridge

| Surface | Pinned implementation | Particular trap |
| --- | --- | --- |
| Chart | `rune-kit-core/src/chart/{bar,line,mod}.rs`, Kit feature `chart`. Real shared x-axis bands, finite axis math in f64, native label/legend and hover readout, signed bars starting at zero. | Kit hover only supplies an index. A committed pointer/key selection needs the real visible band's stable authored ID, not “whatever was last hovered.” |
| Code editor | `rune-kit-core/src/code_editor/{mod,view,edit,highlight}.rs`, Kit `code-editor` and independently `syntax` for built-in lexers, backed by Rune TextEdit. | `CodeView` is read-only, not an editor. Native readonly allows focus/selection. Disabled alone does **not** prevent the upstream pending `syntax-tick` (`view.rs:326,545`); test the adapter's actual disabled/hidden schedule. |
| Markdown | Kit `markdown` → `rune-markdown`; renderer and handlers under `rune-kit-core/src/markdown`. `syntax` is independent; do not infer mermaid/math from a rendered heading. | Kit `link_menu(true)` defaults to native Open Link/Copy Link on right-click or the context key even with an inert owner link handler. Explicit allowed destinations, `link_menu(false)` and **no external resolver** are required. No behavior from HTML tags, local paths or remote image declarations. |
| Media | Kit `media-viewer` is aspect/pane/input layout with supplied Els; separately Rune `media`, on Win `windows-media` (Media Foundation), on Linux runtime GStreamer (`rune-media-av/src/video/{mod.rs,linux}`). | Loaded viewer, poster, requested seek, or synthetic progress is not playback. `Player::video_only(MediaStream)` is an explicit no-audio-device local-bytes path. Linux core library presence alone is not a usable appsink/container/H.264 stack. |
| Node graph | Kit `node-graph` + `rune-headless/src/node_graph`, real camera, nodes/ports/edges, connection validator and `NodeGraphChange` phases. | `NodeGraphState.add_edge` directly inserts/replaces by ID without validation. Native `read_only` need not stop camera/selection. Validate all owner topology first and separately gate disabled/hidden inputs and stale drag/connection commits. |

The initial Bridge manifest did not enable these Kit surfaces, syntax or media
capabilities. The shipped package must enable its **specific** features and
document available backends. Do not silently use the broad studio/default
bundle as a proxy for exposed controls.

## Gates

1. **Exact transport and owner state (Win64 and Linux).** Verify the published
   C exports on the hashed DLL/SO, and Delphi/FPC on the same pair. Query size,
   buffer boundaries/NUL, version, generation and revision. A valid initial
   tree must contain all five distinct native widget kinds. Exercise real
   typed ownership, same-value/no-op, new epoch, stale, wrong kind, strict data
   limits and duplicate arrays/object keys. Confirm atomic rollback by
   comparing the full before/after state and a later legal recovery. Owner
   updates must not generate user events, reset unrelated fields, or enable an
   older library to masquerade as Wave5 simply because it has the Wave4 exports.
2. **Chart.** Use separated data/keys, a real signed bar through the correct
   zero line, and a disjoint multi-series line fixture. Cross-check axes/marks
   from actual cropped pixels and accessible value/label bands, not the title.
   Live hover updates native readout only; no revision or owner selection until
   one actual click or keyboard activation of that band. Check click on a
   different band without reusing stale hover, stable identity under reorder,
   disabled and hidden targets, empty/constant values per contract, data shape,
   nonfinite/overflow/ranges and narrow readable layout. C headless after one
   owner data change must change plot (not only caption pixels) while leaving
   an adjacent old-control crop unchanged.
3. **Code Editor.** Read actual multiline access/value and line gutter, type a
   disposable Unicode line with supplementary and combining scalars, select
   using real keyboard/focus, then actual undo/redo of that edit. Confirm model
   text and exact selection meaning, multiline and over-budget validation,
   no splitting surrogate/UTF-8 sequence. A language change alone must produce
   visible token colour differences in the same words, not just a “syntax”
   toggle/label. Check readonly selection but no mutation; disabled/no focus;
   hide/rebind retires stale edit callbacks. Independent owner reentry must not
   accidentally rebuild away a surviving caret, or allow a stale view to
   overwrite authoritative replacement text. Actual Windows text messages do
   not constitute system IME validation. Don't test source with private code.
4. **Markdown.** Actual heading, paragraph/ordered list and inline/fenced code
   visibly and semantically differentiated. Harmless inert reference selects
   the exact destination in one owner callback (mouse and key). Separately
   verify that a default **Open Link** context menu does not appear on right-click
   or context-menu key; do not click a browser-launching action to “test”
   safety. Plain/display-only refused URI stays noninteractive. Broken image alt
   text, benign raw HTML and a reserved invalid external host do not open,
   fetch or produce executable layout. No owner callback at mere hover or on a
   disabled/hidden surface. Owner text update preserves separate live editor
   state; narrow wheel/long line can reach relevant content. Do not imply
   Open Link launched, downloaded images, HTML DOM, or PDF output.
5. **Media.** Positive sample is only the immutable authored `observatory-transit.mp4`
   (192×108, 12 FPS × 5 s, one H.264 video track, no audio). Read back the shipped
   sample's SHA and exact selected backend. Verify pre-Play idle (a genuine
   static poster is allowed, but no advancement), real Play advancing source
   time **and native displayed content**, pause with unchanged time and the
   media crop across a dwell, real seek to a different decoded image, stop/end,
   and source replacement/invalidation. The upper sky channels distinguish
   blue around 0.4 s, amber around 2.4 s, green around 4.1 s; a fixed reticle and
   the disk's horizontal displacement independently tie the decoded pixels to
   the authored clip. Sample only inside the actual 16:9 video area, excluding
   controls, overlays and letterbox. No audible tests, no network sources, no
   system volume/config changes. A bounded invalid clip must report failure not
   autoplay or a fake success. Hidden page/native invisible window and disabled
   control must stop or retire playback as specified; absence of displayed
   progress alone does not demonstrate released decoder or zero CPU. Explicitly
   distinguish runtime source failures, captured video frames, and CPU/GPU
   backend; no exact screen claim from media status or a thumbnail. If a
   Linux runtime is missing, test the exact failure path and report playback
   unverified, not green.
6. **Node Graph.** Visible edges/routes and ports tied to actual owning labels.
   Native selected ID, move gesture preview then one committed delta, cancel
   restores model and pixels, and a real eligible output→input connection
   creates exactly one stable new edge. Separate negatives for same direction,
   missing node/port, duplicate/reversed endpoint as specified, incompatible types,
   full port/cycle when rules apply and nonfinite/oversize data. Reject the
   *whole* contradictory patch; neither C owner edit nor invalid drag emits a
   fake change. Fresh correct connection remains possible; changed generation,
   hidden/disabled ancestor, or changed graph state fences an old release.
   Readonly viewing navigation is not necessarily disabled. Don't claim a
   topology API capability merely because an upstream type supports it.
7. **Stock compatibility and regression.** Exact real RuneGuiDemo.exe, loaded
   bridge DLL path/hash, authored scene and video hashes, actual 144 DPI at
   normal sheet and one low/narrow window. Use native owner callback/visible
   state and reliable scroll/geometry after settle. Move through Light/Dark/System
   without duplicating toolbar actions, then one real legacy Atlas File
   cancellation, Expedition entry/ordinary input tool, and meaningful retained
   scope (no repeated prior full suite). Asset/FFmpeg output validation alone is
   not a GUI pass. Actual Linux FPC typed/X11 and Win64 owned HWND/UIA evidence
   stay distinct; Autopilot may exercise instrumented Delphi ownership, not
   replace testing the separate retail Rune HWND. Archive compact receipts and
   before/after evidence outside the temporary checkout, not complete trial logs.

Retail playback has two independent cohorts: (--only media) does not pass a renderer option (just opt-in observation trace) and must capture decoded pixels; (--only media-cpu) explicitly requests pure SoftwareCPU and expects a truthful visible failure, no fake play status, and a working Chart in the same window. Real OS renderer adapter/tier is reported only if separately witnessed by attached-surface telemetry. Status notifications and user transport commits are counted in distinct trace lanes.

On a private inactive Windows desktop, posted input reaches the owned HWND,
but a posted move is not a physical pointer hover. Chart commands have an
independent required direct-click and keyboard cohort; the strict hover-only
diagnostic is opt-in there and genuine numeric hover is checked by the
physical X11 runner. Windows UIA exposes CRLF for a multiline input; the
native driver compares logical LF without normalizing other Unicode or
weakening the distinct UTF-16 owner-ABI checks.

The physical video rectangle comes from the actual Kit primary-media UIA
node. Only a single one-physical-pixel alignment on either axis may be
derived from the first source reticle; that same rectangle is locked for
all later frame, pause and seek assertions. A backend status or EoS caption
alone does not pass the window video test.

For the actual Windows resume gate, minimize the test-owned top-level
RuneWindow while an amber frame is playing, observe the native pause, and
restore that same window without Play. Its numeric position must stay
nonzero and stationary. One explicit Play must produce a changed amber
frame, then green and the real end. A retained paused poster, observed blue
frame, restarted clock or a state-only callback cannot pass. Read-only UIA
also polls the stable clock while opening; malformed status punctuation
fails, and a loading label faster than the UIA provider is reported as an
observation limit, not inferred from the backend Loading event.
