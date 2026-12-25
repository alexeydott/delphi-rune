# Owner window example (Delphi Win64 VCL)

Build the adjacent project in RAD Studio, Win64 / Release, with the matching
SDK library selected by `RUNE_BRIDGE_LIB_PATH`. Run the resulting executable
with the absolute path to `Layout.json` as its sole argument. This creates a
regular VCL host containing a Rune read-only paged grid, with 513 synthetic
records and deliberately duplicate captions. Use the visible record/page
controls to request a bounded next or previous window.

The provider checks source stamps and supplies data using typed Pascal records;
the application never handles raw wire JSON or manually claims a receipt.
The example has no database or row business actions. See [Owner windows](../../../docs/OWNER-WINDOW.md).
