# Source-owned Ribbon civil dates in Delphi

**Acceptance scope:** linked native-local DateField retained-runtime tests
pass on Windows and Linux (see [the civil-date contract](RIBBON-DATE.md)).
The source-owned profile has typed receipt, structural scheduler and native
negative checks. Neutral paired Win64 keyboard tests verified explicit
same-day owner actions, a changed civil day with authoritative peer
readback, explicit empty commits, a denied proposal followed by a fresh
authorized action, and one original source-setter exception without replay
or fallback. The calendar geometry correction is verified by isolated
retained-runtime rendering and controlled internal worker receipt tests;
paired native calendar keyboard/pointer and final package acceptance are
separate checks. Ordinary native-local DateField uses typed Ribbon OnChange.
A source-owned DateField explicitly opts into the shared source receipt
transport (sourceOwned="true") and its registered application provider.
It never invokes a source through ordinary Ribbon OnChange or a fallback.

For a live VCL overlay, BindRuneVclRibbonSources(Controller, Overlay,
MountName, Provider) returns an ownerless binding. Keep it alive and free it
before replacement of the borrowed presenter/controller. Read the current
Ribbon generation and register each source-owned DateField using
Sources.RegisterDateAt with its exact ID, live source component and
nonrecycled SourceToken. Remove or replace weak registrations on source
replacement. Document reimport requires a new generation registration; old
receipt and old date identities cannot inherit it.

Implement DateEligible as a read-only, non-pumping check of current source
identity/token, prior authoritative state and owner permission. DeliverDate
runs once on the deferred owner turn after consuming an exact native receipt.
It may call the original source setter once. Return rsoApplied only with
authoritative post-action readback for the acted-on date and any registered
peer normalized by the owner; each row includes its original SourceToken.
One typed checked multi-control update is submitted at the original native
version. Same displayed day can be an explicit source action and a no-op
model revision.

Source-owned fields reserve measured fixed segment widths at the actual font
and locale from their first eligible Drawn. A genuine proposed candidate is
shown as a read-only pending draft, never as committed source state; exact
owner resolution restores or replaces it. If the measured segments cannot
fit, or font metrics are unsettled, new source input is inert. The owner
receipt still requires unchanged exact actual geometry throughout the pending
turn. Native-local date fields retain the original intrinsic segment layout.

The embedded date calendar exposes one uniquely marked dialog panel and
a distinct retained picker identity for its day and Today actions. The
native-interactive panel does not run a presence transition while the
bounded popup presenter is enabled. Its actual full clip edges must match
the complete presented rectangle before the native mask can be authorized;
a genuinely clipped panel is inert. The ordinary standalone picker retains
its Kit animation. Logical opening alone never attests an installed native
region.

Return rsoDeclined only before changing the source. Return rsoIndeterminate
if the actual result cannot be established; no model acceptance or business
retry follows. Report the original source exception through the toolkit
error path once. ERuneRibbonSourceViewError means the source applied, but
the checked authoritative view write failed. Do not re-execute a setter to
repair a view.

One native exact receipt is admitted. Terminal Finish is separate from
source success. If Finish fails, keep its exact consumed debt, try at most
one additional cleanup, and admit no new source business while unresolved.
Never repeat source; close the actual native host if terminal communication
cannot be restored. Overlay retirement disables capture/business immediately
but can post cleanup without any future frame. Native stack unwind also
posts one opted-in cleanup wake; that wake is not a presentation witness.
Existing managed menus and owner-cell provider use actual owner-turn guards
and reciprocal post-only wakes. Unresolved owner-cell claim debt may deny
fresh Date business but never prevents exact old terminal cleanup.

The Win64 native mask receipt is a transport attestation, not an
application command. `rune_bridge_ribbon_claim_event_v1` operation 6
checks the exact current embedded session, binding, viewport and Drawn
frame, popup sequence and physical strip. The paired VCL presenter must
first actually install and verify the window region (HRGN) for that mask;
Rust cannot infer this from logical popup state or a headless Drawn
snapshot alone. A contracted strip explicitly uses popup sequence zero.
Operation 7 retires only the exact prior applied mask; a wake from native
stack unwind or an ordinary frame notification is not new source authority.
Native C negative checks validate malformed/alien receipts and inert
source-owned readback with no source callbacks; they do not demonstrate an
accepted physical gesture or actual VCL region.

The portable RuneRibbonSourceApiProbe compiles against production source
(no test hooks), checks the idle API and does not load a native library.
The separate development-only structural fixture uses exact conditional
overrides in an isolated build, never production SDK binaries; it does not
replace actual native DateField/presentation/source/input acceptance.
