# Source-owned Ribbon SearchBox in Delphi

A SearchBox is a retained single-line source-owned field. Ordinary editBox
continues to use its existing change/commit behavior. SearchBox offers
explicit draft, Clear and Submit routes instead: typing, Clear and blur do
not submit a query. An unchanged or empty explicit Submit is meaningful.

## Author the field

Use the group-level searchBox kind with an exact ID, meaningful label and
onDraft/onSubmit callbacks. The editor-only profile has no glyphs, onClear
or clearVisibility. For example:

    <searchBox id="find" label="Search" presentation="editorOnly"
      text="" valueState="text" width="180" maxLength="256"
      shiftEnter="true" onDraft="SearchDraft" onSubmit="SearchSubmit"/>

The default composite profile instead requires exactly two real authored
glyphs (one submit, one clear), an onClear callback, and an accessible label
for each glyph. Set clearVisibility to nonEmpty, asciiTrimmedNonEmpty, or
unicodeTrimmedNonEmpty as the owner's intended visual rule. Supply exactly
one supported icon descriptor for each glyph, such as the imageSvg example
below. The glyphs belong to this field; they have no independent generic
action IDs and no synthesized caption fallback if an authored asset is
unavailable.

    <searchBox id="find" label="Search" presentation="composite"
      text="" valueState="text" width="180" maxLength="256"
      clearVisibility="nonEmpty" onDraft="SearchDraft"
      onSubmit="SearchSubmit" onClear="SearchClear">
      <glyph role="submit" label="Find" tooltip="Run search" width="22"
        imageSvg="&lt;svg xmlns='http://www.w3.org/2000/svg' width='16' height='16' viewBox='0 0 16 16'&gt;&lt;circle cx='6.5' cy='6.5' r='4.5' fill='none' stroke='#465368' stroke-width='2'/&gt;&lt;path d='M10 10 L15 15' stroke='#465368' stroke-width='2'/&gt;&lt;/svg&gt;"/>
      <glyph role="clear" label="Clear" tooltip="Clear draft" width="22"
        imageSvg="&lt;svg xmlns='http://www.w3.org/2000/svg' width='16' height='16' viewBox='0 0 16 16'&gt;&lt;path d='M4 4 L12 12 M12 4 L4 12' stroke='#465368' stroke-width='2'/&gt;&lt;/svg&gt;"/>
    </searchBox>

SearchBox text is bounded in Unicode scalars (1–4096 authored limit, 256
default), and single-line control characters and line separators are
rejected. This is distinct from the stock edit/memo UTF-16 code-unit budget.
The plain input policy is the default. An explicit asciiDigits policy takes
a bounded digitLimit and permits partial and empty drafts. Width is in
logical dips (24–2048), glyph widths 16–64 dips. Shift+Enter only submits
when the profile enables it; an explicit submit glyph requires the
composite profile.

TRuneRibbonSearchValue preserves rsvText, rsvNull and rsvUnset. Empty Text
is not Null or Unset. Nontext states require empty text. ReadSearch returns
current **authoritative model metadata**, not the renderer's retained draft.
A named search_box model patch may update the typed value and authored
glyph fields; callback or input/submit policy changes require a new import.
Patch silently and atomically at the exact current version using rrSearch
and TRuneRibbonSearchDelta.SetValue. Do not use an ordinary editBox patch
or a generic onChange/onAction route.

## Bind a live source

For a live VCL Ribbon overlay, BindRuneVclRibbonSources(Controller,
Overlay, MountName, Provider) installs the actual native mask transport on
the common controller-owned dispatcher. Retain the returned ownerless
binding until before replacement or destruction of the borrowed presenter
and controller. Implement TRuneRibbonSearchSourceProvider for a
Search-only source, or TRuneRibbonSourceProvider to combine Date and Search
on the same dispatcher. The distinct ordinary owner-editor dispatcher is
not a Search transport.

Read the exact current Ribbon document generation; register the exact
Search ID, weak source TComponent and a nonrecycled owner SourceToken with
RegisterSearchAt. Reimport or source replacement requires fresh exact
registration. Never store an old receipt or infer permission from a
caption, token, or a visible editor alone.

- SearchLocal receives typed completed retained draft Text or Clear Null
  on a deferred owner turn, after revalidation of actual native transport,
  current model revision, registered callback and prior authoritative
  value. Retain only the actual local data and Sequence as needed. Do not
  perform a query, update the source business model, pump messages, mutate
  the Ribbon model, or manufacture a submit. A local event has no source
  receipt and is not an authority token.
- SearchEligible is a pure exact source identity and current permission
  check. DeliverSearch runs once on the deferred owner turn only after
  consuming a genuine current native SearchSubmit receipt (kind 2).
  Use Offer.Value and Offer.Trigger, including unchanged or empty explicit
  submissions, rather than invoking an ordinary hidden native editor.
  Return rsoApplied only with exact post-action authoritative Id,
  SourceToken and typed Value. Return rsoDeclined only when no source
  mutation occurred. If the effect is uncertain, return rsoIndeterminate;
  never infer acceptance or retry.
- Owner publication uses the same checked source version; an
  ERuneRibbonSourceViewError indicates applied source, failed view write.
  Do not re-execute the source to repair a view. Native receipt Finish is
  separate lifetime debt; existing dispatcher cleanup remains responsible.

An unrelated adjacent revision can carry only local presentation data
when the unchanged immutable Search and every ancestor, owner scope and
geometry remain exact. A fresh current occurrence and actual Drawn are
always needed for new native input. Explicit value, ownership, policy,
visibility or reimport change, skipped revisions, uncertain or pending
source scope retire the draft rather than replay its callback.

## Optional local presentation handoff

SearchDraftAcknowledged is an owner-thread, field-only, exact-idle proof
that the dispatcher has no unacknowledged current Search draft observation
for the registered source/token/provider/transport and the supplied actual
owner sequence. It does not return renderer text, verify authoritative
model text, claim input, authorize source work or persist draft data. The
caller independently reattests the real current model generation,
registration, native owner scope and detached typed draft before transfer
or native restoration. A true result never replaces those checks.

The owner records the actual delivered SearchLocal sequence only after
handling that callback. Malformed, pending, denied, retired or newer
local ingress cannot be acknowledged by an older completion. An actual
successful authoritative Submit publication can settle the same observed
epoch. On actual owner/native-scope loss, call
RetireSearchDraftAcknowledgments; a dirty or uncertain draft is not
acknowledged merely because the route was retired or re-registered in the
same generation. Voluntary handoff may defer while evidence is unknown.
Never restore a guessed stale value or invoke an old source callback.

## Validation and support scope

The headless retained-runtime tests exercise actual current Drawn and
internal native input/receipt sequencing, independent of whether a
particular toolkit bridge has been physically exercised. The portable
Search protocol probe checks typed parsing, value and exact current
model guards. The linked acknowledgment probe tests pure state, actual
controller/dispatcher terminal lifetime and clearly synthetic wrapper
ingress denials; its synthetic data is not a successful native gesture.
The external C11 probe checks exact generated SDK identity, headless
SearchBox import, authored glyphs, typed atomic patch/readback and zero
source callbacks. Actual toolkit-native physical interaction and each
matched platform's build/consumer acceptance remain separate.

See [source-owned civil dates](RIBBON-SOURCE-DATES-PASCAL.md) for the common
deferred receipt and VCL region authority, and [Ribbon XML](RIBBON-UI.md)
for the ordinary Ribbon schema.
