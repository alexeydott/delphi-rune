# RuneRibbonDemo - interactive document and schedule

Launch the existing `RuneRibbonDemo` demo from the Delphi Win64 package (or run
the matching Linux/FPC example). Build with the existing demo build entry
point and the matching Rune bridge. No external data or configuration is needed.

- **Home:** save (in-memory demonstration), read-only toggle, format dropdown,
  and nested commands that rename/restore the Save caption.
- **View:** switch Home, toggle the Export group and use its split-button menu.
- **Schedule:** edit a title, choose a real civil date in the segmented date
  field/calendar, pick a format from the selection-only combo, step copies,
  and toggle Include notes. The committed Ribbon values appear in the draft
  preview. Apply plan updates the in-memory applied preview; an unchanged
  repeat is a no-op, and incomplete title/date/format cannot replace it.
  Manage plan can reset all five draft values with one checked Ribbon batch
  or restore the last applied plan. Neither command applies a plan again.
  Date blank is an explicit empty value, not a midnight timestamp.
- Toggle System, Light and Dark themes; resize the native window narrower
  and wider to explore the same automatic Ribbon group sizing/overflow without
  replacing tabs, command identities or the neighbouring document text.
- Use the normal close button to exit the standalone host; there are no
  managed product bindings, background workers or real scheduled jobs.

The schedule uses native-local typed Ribbon events and actual committed state
readback. It does not register a source-owned provider or send files, messages,
reports, reminders, or network requests. The plan is deliberately synthetic.

Run `RuneRibbonDemo --selftest` for the pre-existing XML/stream, getters,
checked-state and event-handoff checks plus Schedule defaults, exact quiet
multi-control update, stale-batch rejection, explicit Apply/no-op/incomplete
rejection, Restore/Reset, theme and neighbouring document preservation.
Synthetic command events test the ABI/Delphi handoff only; a genuine click,
calendar, narrow-layout and ordinary window close remain separate visual
acceptance steps. Optional `--trace <new absolute path>` keeps the existing
create-exclusive command/state trace; it does not include entered title or
document text.
