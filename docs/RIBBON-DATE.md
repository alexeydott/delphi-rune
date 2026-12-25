# Ribbon civil date field

**Acceptance scope:** the native-local civil-date contract and its real
retained Rune runtime tests pass in linked Windows and Linux builds. These
headless tests exercise the segmented editor, dirty same-day Enter, the
rendered calendar, Today, explicit empty commits and dismissal. They are
not physical desktop input or a paired VCL overlay test. The separate
source-owned profile has typed/structural receipt tests and native negative
checks for inert or invalid requests. Neutral paired Win64 physical
keyboard tests verified ordinary civil editing and exact deferred owner
readback, denial and setter-error handling. The source-owned calendar
correction has retained-runtime and controlled worker receipt evidence;
paired native calendar input and final package acceptance remain separate
checks. See [source-owned date integration](RIBBON-SOURCE-DATES-PASCAL.md).

A DateField represents a canonical Gregorian civil day, not an instant or
time zone. The XML attributes are exact ISO dates (YYYY-MM-DD); omit the
attribute for an empty optional day. Use the existing SDK civil record in
Delphi. A date-time value is not implicitly converted or truncated.

~~~xml
<dateField id="period_start" dateValue="2024-02-29"
    dateMin="1900-01-01" dateMax="2099-12-31"
    dateLocale="en-GB" allowEmpty="true" showToday="true"
    onChange="DateChanged"/>
~~~

The field has a local segmented editing draft and a calendar popup. The
committed value stays unchanged during incomplete edits, navigation,
Enter on an untouched draft, focus loss or ordinary dismissal. A dirty complete Enter,
an explicit calendar day, and the optional Today action have distinct
commit intents. A same-day explicit action is meaningful; it must not fake
a model revision. Whole-field keyboard clear is distinct from an incomplete
draft; it commits null on explicit Enter if empty is allowed. No extra clear
glyph is required. Opening the calendar seeds its view from a valid dirty
draft without committing that draft. Clicking the same calendar anchor to
close preserves it; Escape or outside dismissal discards it.

Minimum and maximum are optional inclusive limits. An invalid candidate does
not mutate the model. The optional Today override is a civil day (for an
owner clock or deterministic test); otherwise Today samples local time at
the actual action, not UTC. Locale is an optional bounded locale tag for the
pinned format resolver. It is not a filesystem/resource path or a promise
that every locale has a separate translation catalog.

## Typed Delphi state and update

Use RuneControls, RuneRibbonDates and RuneRibbon. ReadDate retrieves one
authoritative control state; SetDateValue quietly writes a day or explicit
empty value. TRuneRibbonDateDelta.Fields makes omission distinct from
clearing. The native model validates the final combined state atomically.
To synchronize a checked pair of values, use one normal typed Ribbon
transaction, not a sequence of independent calls:

~~~pascal
var
  Expected: TRuneRibbonVersion;
  Snapshot: TRuneRibbonSnapshot;
  Batch: TRuneRibbonModelDelta;
begin
  Snapshot := Ribbon.ReadState;
  Expected := Snapshot.Version;
  Batch := Default(TRuneRibbonModelDelta);
  Batch.Fields := [rmfControls];
  SetLength(Batch.Controls, 2);
  Batch.Controls[0].Id := 'period_start';
  Batch.Controls[0].Delta.Fields := [rrDate];
  Batch.Controls[0].Delta.DateDelta :=
    TRuneRibbonDateDelta.SetValue(TRuneCivil.Date(2024, 2, 29));
  Batch.Controls[1].Id := 'period_end';
  Batch.Controls[1].Delta.Fields := [rrDate];
  Batch.Controls[1].Delta.DateDelta :=
    TRuneRibbonDateDelta.SetValue(TRuneCivil.Empty);
  Ribbon.ApplyModelAt(Batch, Expected);
end;
~~~

This example requires the named controls in the loaded document and an
empty-enabled end field. Programmatic updates emit no user change. A
symbolic getDateValue callback can request an explicit date delta in the
ordinary checked provider refresh. A stale version rejects the whole batch.

## Native-local change vs source-owned proposal

The default, native-local DateField commits its civil state before its
explicit OnChange, with TRuneRibbonEvent.HasDate and DateChange exposing the
typed intent. DateChange.Changed describes civil state, not whether the user
acted. The same-day explicit action may report false.

The separate opt-in sourceOwned="true" profile proposes a typed candidate
and prior authoritative day; the candidate does not become accepted state
by merely arriving. ReadRuneRibbonDateProposal is a strict typed decoder (including receipt syntax and bounded symbolic metadata),
not authorization or source acceptance. The common owner-source receipt
scheduler must verify and reserve the exact native request, post/consume it
once on the authorized owner turn, then publish the source's authoritative
readback using a checked update. It must handle stale/declined callbacks,
retired UI occurrences, exceptions and unchanged display values without
replay. A terminal receipt resolves the gesture lifetime; it does not imply
the source succeeded. The legacy Ribbon event wrapper does not dispatch a
raw source-owned proposal through its native-local callback or a fallback.

For the Delphi registration, native overlay and receipt lifetime contract,
see [source-owned Ribbon dates](RIBBON-SOURCE-DATES-PASCAL.md).

Business date-pair normalization belongs to the source owner, not to the
generic field. A source setter exception is reported once on the caller's
toolkit error route; uncertain source state is not replayed or rolled back
as if it had never executed.
