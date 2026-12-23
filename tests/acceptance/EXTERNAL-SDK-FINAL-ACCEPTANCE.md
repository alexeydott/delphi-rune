# Independent acceptance: executable private alpha SDK

The release version/filename alone does not establish compatibility. Verify the
exact immutable DLL/SO, the generated C headers/prototypes, the Pascal include
and the 32-byte canonical manifest digest together. The platform build owner
checks the 39 physical exports (35 application including the mandatory bootstrap,
4 separate diagnostics). These tests use no older bridge builds.

- Run verify_external_sdk_final.py with distinct archive files made twice from the
  same inputs, full commit SHA, both native hashes, frozen contract SHA and a new
  output directory. It compares actual archive bytes, rejects unsafe extraction
  names, checks their independently read SHA256SUMS, linked identity, header/include
  agreement, packing omissions, debug files/private publisher paths, and extracts
  exactly one SDK. This attests repeatable ZIP bytes from frozen inputs, not
  independent native compiler reproducibility or permission to redistribute.
- Build the C11 reference example and external_sdk_c11.c with only the extracted
  include directory, the shipped examples/c/rune_loader headers and C source,
  and the target OS compiler/loader. For a real stable C programmatic action,
  require one copied callback, reentrant owner patch, no owner echo, an intact
  Unicode snapshot, stale return 2, malformed UTF-8 return -2, and clean close.
  Missing/wrong/bad-status/incomplete synthetic modules are owned test fixtures,
  not historical SDKs. Reject each before host creation; the counted sentinel
  remains zero, no table is published. Physical C window input and checked close
  are separate from programmatic press.
- Build the shipped Pascal example plus ExternalRuneSdkContract.dpr from separate
  source/outputs under the clean consumer directory, for RAD23 Win64 and FPC
  Linux, direct and dynamic where supplied. Search paths are installed RTL and
  the extracted Delphi units only. The dynamic case passes an absolute file;
  the direct case inspects the exact linked library, staged beside its Win
  process or resolved by a per-binary ELF RUNPATH under the clean directory:
  no persistent environment or checkout units. The Pascal Unicode oracle
  uses genuine UTF-16 code units, not an already substituted ASCII value.
  It expects -2 for lone high/low/mismatched surrogates, preserves a valid emoji,
  and verifies no stale or rejected change/owner echo. Incompatible synthetic
  dynamic fixtures are exact 127/1306/no host; an absent file without discovery
  candidates is 2. A missing direct-import library/export may fail before main.
- ExternalRuneFmxProof.dpr authored with shipped FMX units must compile via real
  RAD23 (unpacked sources). The GUI test is gui_external_sdk_fmx_win64.py; one
  real Rune button from FMX geometry updates its source owner and projects back
  the visible Unicode label. The actual close returns normally. Autopilot is
  appropriate for an instrumented Delphi form; the projected retail HWND is
  independently verified by Win UIA instead.
- The separate exact retail stage uses the current SDK contract: bounded
  Atlas File cancellation and Expedition, Observatory default Auto real frames,
  pause/seek/minimize/resume/close and explicit CPU graceful error. Do not infer
  playback from the status string, rendered poster or headless image codec.
  Linux physical media receipts come from the separate actual Vulkan/X11 owner.

Record exact input/output checksums, emitted diagnostic status, actual files and
compile paths, GUI outcomes, process cleanup and evidence limits. Keep compact
receipts outside the only temporary project worktree. No install or push.
