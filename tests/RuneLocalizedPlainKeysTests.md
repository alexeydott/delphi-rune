# Windows localized Ribbon key regression

This is a source-checkout-only Delphi Win64 console test. It calls the actual
Windows read-only no-state key translation helper and the native physical-edge
continuity classifier. It is not a GUI, physical key-injection, or Rust bridge
acceptance test.

From the checkout root in PowerShell with the RAD Studio build environment
initialized, build and run:

```powershell
msbuild tests\RuneLocalizedPlainKeysTests.dproj /t:Build /p:Platform=Win64 /p:Config=Debug
& .\target\demo-mcp\RuneLocalizedPlainKeysTests\Win64\Debug\RuneLocalizedPlainKeysTests.exe
```

Alternatively, open the same project in Delphi, select Win64 Debug, and build.
The project defines `RUNE_LOCALIZED_KEY_TEST` for the regression-only helpers.
It requires Windows 10 build 14393 or newer, and both the standard US English
and Russian keyboard layouts already loaded in the current Windows session.
The fixture only reads those layouts and translates keys without modifying
keyboard state. It never changes the active layout, installs a language,
injects keyboard input, or opens a GUI. An unavailable required layout is a
failed prerequisite, not a successful keyboard parity result; do not change
user settings automatically. The expected successful console summary is
`LOCALIZED PLAIN KEY PASS 48` and exit code zero.

Do not add this Win64-only fixture to FPC/Linux jobs. The separate retained
Rust tests cover packed input validation, logical release pairing and Cyrillic
KeyTip routing; a genuine Windows GUI comparator is still required for OS
keyboard parity.
