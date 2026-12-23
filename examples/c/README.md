# C11: own a Rune window without Delphi, FMX or Rust

Keep the three files in `include/` together. This example uses only those
headers, a C11 compiler, the OS loader and **the matching local x64 library**.
It does not load a library by basename or search the working directory. Supply
a trusted absolute path; the contract check is not a signature or a sandbox.

**Windows**, from the extracted SDK in an x64 Developer Command Prompt:

~~~bat
cl /nologo /std:c11 /utf-8 /O2 /W4 /WX /Iinclude ^
  examples\c\rune_example.c examples\c\rune_loader.c /Fe:rune-example.exe && rune-example.exe "%CD%\bin\win64\rune_bridge.dll"
~~~

`wmain` and `LoadLibraryExW` accept Windows Unicode paths. The operating
system selects DLL dependencies; the loader never falls back to another
application library after a failed contract check.

**Linux** (x86-64, glibc):

~~~sh
cc -std=c11 -O2 -Wall -Wextra -Wpedantic -Werror -Iinclude \
  examples/c/rune_example.c examples/c/rune_loader.c -ldl -o rune-example &&
./rune-example "$PWD/bin/linux-x64/librune_bridge.so"
~~~

These commands run without a display and never run an old executable after a failed compile. To open a window on a working desktop, rerun the compiled example with the same absolute library path and append `--window`. Both modes send real edit/button
input, synchronously read the changed UTF-8 text back during its callback,
and reject a stale revision without overwriting the edit. The three-scalar
fixture contains Greek omega, a CJK character and a supplementary emoji; its
caret offset is 3, not 4 UTF-16 units or 9 UTF-8 bytes.

In window mode, choose **Beta** to receive `control_change` with its stable
key, then close normally. The C owner reads back the typed control state
inside the callback. A close query can veto, but do not destroy/unload from
inside it. Only after the window returns does the owner destroy the host
and release the library. Frames, codecs, developer tools, extra fonts and
the media runtime are not required for this scene. `--trace NEW_FILE` writes
the example's output to a new file rather than overwriting an existing one.

For an automated GUI check only, `--verify-window` expects **one** genuine
segment change, vetoes the first close request and permits the second. It
does not synthesize the selection or the close.

The dynamic example requests the contract fingerprint, compares all 32 bytes
with this header, and resolves all application exports from that same module
before publishing any function pointers. Optional test/benchmark APIs are
not used by this consumer. The JSON state is printed intact: applications
should use their normal UTF-8 JSON parser, not infer values by splitting the
serialized text. GET can grow **or shrink** between its size and read calls.
