# Standalone Rune controls (v1)

These controls belong to the normal projected scene, not to Ribbon XML. Their
identity, layout, visibility and enabled state belong to the same named FMX
node as any other bridge control. The Windows host and Linux host implement
the same contract. No widget opens a file, launches a browser, installs a
font, changes the system clock or navigates on the application's behalf.

## Authored form and identity

An ordinary tree node has `kind: "widget"` and exactly one `widget` object.
Its required `type` selects the native Rune Kit control. A missing descriptor,
a descriptor on an incompatible node kind, an unknown type/field or malformed
value is an error, not a layout substitute. Node names and geometry follow the
existing tree contract. Child nodes contain normal `UiNode`s, not markup
inside strings. Stable option and section keys are opaque case-sensitive IDs,
never indexes or translated captions; duplicate labels are allowed.

| type | descriptor fields (default when omitted) |
| --- | --- |
| `link` | `label`, `href` (nonempty text; callback data only) |
| `badge` | `label`, `tone`: `neutral` (default), `accent`, `subtle`, `warning`, `danger`, `success` |
| `divider` | `orientation`: `horizontal` (default) or `vertical` |
| `card` | `title`, `description` (default empty), `accent` (default null; `#RRGGBB`); arbitrary authored children |
| `accordion` | `label`, `multiple` (false), `sections` array |
| `segmented` | `label`, `options` array, `selected` (null or stable enabled, visible key) |
| `spinner`, `loader` | `label`, `running` (true) |
| `skeleton` | `lines` (1; positive), `circle` (false; a circle has exactly one line), `running` (true) |
| `progress_circle` | `label`, `value` (finite fraction in [0,1], required) |
| `date_range` | `label`, `start`, `end`, `min`, `max` (all nullable; default null) |
| `time`, `date_time` | `label`, `value`, `min`, `max` (nullable, default null) |
| `hover_card`, `sheet` | `label` (anchor), `title`, `body` (empty), `open` (false). Content may be authored as children; HoverCard is informational. Sheet is a real bottom sheet on desktop. |
| `drawer` | same as sheet, plus `edge`: `left` (default) or `right` |

A segment is `{key,label,enabled:true,visible:true}`. An accordion section
adds `child` (exact direct child node name) and `expanded:false`. Every direct
child belongs to exactly one section. Reordering descriptors retains identity,
model and child state; dynamic replacement cannot orphan an authored child
or place the same child in two sections. When a single-mode section opens,
the previously expanded section closes in that same transaction. An expanded
disabled section can still be displayed by its owner, but its body is inert.
A hidden section cannot be expanded. Closed/hidden bodies do not receive
pointer, keyboard, animation, or accessibility actions. Only card, accordion,
hover_card, drawer and sheet accept children. Panel actions are ordinary
named children with their existing bridges: a panel containing an edit and
a Save button does not clone them as generic strings or callbacks.

A time is exactly `HH:mm:ss` (00:00:00 through 23:59:59). A date is exactly
the four-digit Gregorian year 0001..9999 and `-MM-DD`. A date/time uses
`YYYY-MM-DDTHH:mm:ss` with a literal T. All are local civil values, with
no timezone, offset, leap second, fractional second or locale conversion.
Limits are inclusive. Both ends of a committed range are present or both are
null. A reversed owner patch is rejected; two reversed genuine picks are
ordered before commitment. With no selected dates, the calendar uses the
pinned Kit's initial cursor (2026-01-01), clamped to the permitted range. It
does not read the system clock or silently select that date. The first click
or hover is a local draft, never an
owner change. In Time and DateTime, Enter or valid blur commits a complete
draft, Escape cancels, and Ctrl+Delete explicitly clears the complete value.
Deleting just one segment does not clear an owner value. DateRange has an
explicit Clear range command. Cancel, invalid drafts or stale sessions do
not publish.

## Optional C ABI and events

- `rune_bridge_control_get_v1(host,target,buffer,capacity,required)` uses the
  same UTF-8/length contract as `rune_bridge_ribbon_get_v1`: size includes
  NUL, null/0 queries size; short buffer is untouched. It yields
  `{version:1,id,generation,revision,widget:{type,...}}`.
- `rune_bridge_control_patch_v1(host,target,utf8_json)` expects
  `{generation,revision,set:{...}}`. Both versions are required. The patch
  merges *descriptor* fields only, preserving unspecified fields, replacing
  arrays when mentioned and validating the entire candidate before publication.
  Duplicate object keys, including within replacement entries, are rejected.
  It cannot change type, target, topology or geometry. Use ordinary APIs for
  generic visibility, theme, layout and enabled state. Re-read after STALE;
  don't blindly replay a change against a replacement form. No-op patches
  retain the revision. A newly installed widget starts at revision 1. Its generation identifies the tree, not the widget or its host pointer. It does not repeat for a later tree in the same loaded bridge module; do not infer chronology or continuity across trees. See [receipt lifetime](CONTROLS-PASCAL.md#receipt-lifetime).
- These exports and all 16 widget types are mandatory in the paired DLL/SO.
  A different SDK contract fails to initialize; no unsupported placeholder is drawn.
  The product version is 0.5.0; use the contract fingerprint, not that version, to pair bindings.
- Genuine native events carry `{version:1,id,type,generation,revision,phase:"commit",action,...}`.
  A link sends `control_action` / `activate` / `href`; a real click is a
  request even if the href did not change. Stateful gestures send
  `control_change`: `select` + `key` (segmented, arrow navigation follows
  focus), `toggle` + `key,expanded` (accordion), `commit` + `value` or
  `start,end` (temporal), `open` or `close` + `open,reason` (overlays).
  The reason vocabulary is `trigger,hover,focus,escape,outside,close,swipe`.
  HoverCard distinguishes hover, focus and Escape. The pinned Drawer/Sheet Kit
  combines native Close, outside click, Escape and swipe in one dismissal
  callback: these report `close`, not a guessed input source. Repeated same
  state/selection, hover previews, invalid changes, rendering, owner patch,
  visibility changes, theme changes and ticks do not synthesize gestures.
  State is committed on the host FIFO before notifying Delphi; callbacks run
  outside the worker. They may re-enter, replace the tree or disable a branch.
  Each native input tracks its own continuous eligibility: changing an unrelated
  widget does not invalidate its time draft or the first range anchor. Hiding or
  disabling its ancestor (even briefly between GUI polls) retires the old
  interaction; showing it again does not restore an outdated gesture.
- An informational HoverCard does not detain focus; a Drawer/Sheet traps it
  inside the open modal and returns focus on dismissal when its origin is
  still eligible. Only one typed Drawer/Sheet can be open at a time; close it
  before opening a sibling. A legacy blocking overlay or Ribbon File blocks
  underlying typed controls. A nested dialog retains its typed parent, whereas
  a blocking surface from outside retires that panel quietly. A legacy tooltip
  outside the modal is discarded, not resurrected when it closes; normal
  tooltips inside the active panel still work. Stale input cannot
  act on a reopened session. Accessible
  labels/values and keyboard behavior come from the corresponding native Kit
  components, not invisible mirrored FMX widgets.

No rule caps the number of records displayed by a benchmark. These are native
allocation surfaces: descriptor strings use bounded UTF-8, and an individual
materialized collection/skeleton is limited to 4096 entries/lines (matching
the existing extended-input collection budget). A limit is an explicit
transaction rejection rather than truncation or an infinite timer.


### Bounds and diagnostics

Widget labels and link metadata are limited to 4096 UTF-8 bytes, stable
choice/section keys and referenced section-child names to 512 bytes, and
descriptions/panel text to 65536 bytes. Normal tree and patch requests already
share the bridge's 16 MiB input budget. The numerical progress contract is a
normalized fraction, not a percent. Bounds are checked before rounding to the
renderer's floating-point type. Short read buffers use BUFFER_SHORT (-8);
unrecognized targets return UNKNOWN_CONTROL (-5), malformed descriptors
INVALID_SCHEMA (-3), and exhausted allocation budgets OUT_OF_RANGE (-6).
STALE (2) means that the requested version or active emitting scope is no
longer current, not that any partial change was saved.
