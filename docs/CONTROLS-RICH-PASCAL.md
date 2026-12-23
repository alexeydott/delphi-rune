# Chart, code, Markdown, video and graph from Delphi or FPC

Use `RuneRichControls` alongside `RuneControls` and `RuneBridge`. The two units use the same versioned get/patch ABI. No FMX dependency is introduced into a Linux or console client. IDs are case-sensitive Unicode strings; do not address rows by their labels.

## A minimal client

This runs on Win64 Delphi or Linux x86-64 FPC with the Pascal units and include files on the project's unit search path. Pass the absolute path to the native library as the sole argument. It creates no GUI and needs no private fonts, decoder, WideString manager or units from our demo.

```pascal
program RichClient;
{$IFDEF FPC}{$mode delphiunicode}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
uses {$IFDEF FPC}BaseUnix, SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneBridge, RuneErrors, RuneControls, RuneRichControls, RuneWireUtf8;
var H: PRuneHost; Spec: TRuneRichSpec; State: TRuneRichState; Tree: UTF8String; LibFile: UnicodeString;
{$IFDEF FPC}Info: Stat;{$ENDIF}
begin
  if ParamCount <> 1 then Halt(2);
{$IFDEF FPC}
  if not TryRuneUtf8Path(RawByteString(PAnsiChar(System.argv[1])), LibFile) then Halt(2);
  if Copy(LibFile, 1, 1) <> '/' then Halt(2);
  if fpStat(PAnsiChar(System.argv[1]), Info) <> 0 then Halt(2);
  if not fpS_ISREG(Info.st_mode) then Halt(2);
{$ELSE}
  LibFile := ExpandFileName(ParamStr(1));
  if not FileExists(LibFile) then Halt(2);
{$ENDIF}
  LoadBridgeLib(LibFile);
  if RuneBridgeLoadedPath <> LibFile then Halt(5);
  H := rune_host_create(nil, nil);
  if H = nil then Halt(4);
  try
    Spec := TRuneRichSpec.CodeEditor('Code', 'first', 'plain');
    Tree := WireEncode('{"kind":"form","name":"Root","w":500,"h":240,"children":['+
      Spec.ToNodeJson('Editor', 8, 8, 480, 200)+']}');
    CheckRune('load', rune_bridge_load_tree(H, PAnsiChar(Tree)));
    State := TRuneRichControl.ReadState(H, 'Editor');
    State.Widget.Text := 'second';
    State.Widget.Selection := TRuneCodeSelection.Make(6, 6);
    TRuneRichControl.ApplyAt(H, State, [rrfText, rrfSelection]);
    Writeln(TRuneRichControl.ReadState(H, 'Editor').Version.Revision);
  finally
    CheckRune('destroy host', rune_host_destroy(H));
  end;
end.
```

Save the listing as `RichClient.dpr` and use the same compiler, search paths and matching library as the [SDK quick start](PRIVATE-SDK.md#start-without-an-ide-project). The selected file must match the requested library. On Linux its argument is UTF-8, independent of the current locale. The program prints the host's revision after the edit, not a document length or a frame count.

The matching alpha SDK includes all five rich control kinds; there is no disposable feature-probe host. The loader verifies the fixed-width ABI, event/JSON schema and exact contract fingerprint before creating the first host. A matching SDK does not guarantee that the current machine can decode or present a video: handle the real media status/error event separately.

## State and events

| Factory | What application code controls | What the application receives |
|---|---|---|
| `Chart` | `TRuneChartCategory.Make` and `TRuneChartSeries.Make`; ordered samples, optional RGB, horizontal bars, stable `SelectedKey` (empty = no selection) | `rraSelect` and the category `Key`. Hover isn't a selection. Line charts may have multiple series; a populated native bar chart has exactly one. |
| `CodeEditor` | Text, language, read-only, wrap and `TRuneCodeSelection.Make(Anchor,Focus)`. Positions are zero-based **UTF-16 units**; reversed selections work, offsets halfway through a surrogate pair do not. | `rraCommit` with complete text and selection after Ctrl+Enter or blur. Enter inserts a newline; Escape cancels. Draft changes don't echo. Unknown language names use plain rendering; highlighting never runs code. |
| `Markdown` | Document source, including headings, lists, emphasis, links and fenced code supported by the pinned renderer. | `rraLink` and inert `Href` (HTTPS with validated authority, mailto or app). The bridge doesn't open files, browsers, arbitrary markup or remote images. |
| `Media` | `TRuneMediaSource.Mp4Bytes` or `Mp4Stream`, requested `Transport` and `PositionMs`. Source bytes are copied; streams are read from their **current** position to EOF and are never owned or rewound. | User `rraPlay/Pause/Stop/Seek` commits are separate from asynchronous `rraStatus` observations. Read `MediaStatus`, `HasDuration`, `DurationMs`, `MediaError`; no guessed capability/duration and no per-frame event. |
| `NodeGraph` | Typed nodes, ports, edges, selection and read-only; opt in separately to cycles, self-loops and parallel connections. Edge ends are stable output→input IDs and nonempty data types must agree. The graph-wide budget is 16,384 ports; a single node may use 4,097 or more in one direction within that total. | Select, move (absolute coordinates), connect and delete give typed ID arrays, edge and move records. A `rraViewport` observation has `PanX/PanY/Zoom` but doesn't mutate topology or its version. |

Media accepts only bounded **local, self-contained, non-fragmented AVC MP4 video** supplied by the owner (up to 6 MiB). A path or URL is not a source. The transport is initially stopped; replacing the source does not start playback. Media Foundation on Windows or GStreamer plus its video/app, ISO demuxer and H.264 decoder on Linux still have to decode the actual bitstream. Video presentation requires a negotiated GPU-capable renderer. An explicitly CPU-only window reports a playback error instead of faking running frames. There is no audio-device output or network player in this ABI. Observed error/ended is not an implicit replay request. See [the full wire contract and runtime prerequisites](CONTROLS-WAVE5.md) for all field limits and supported behavior.

Use `Desired := TRuneRichControl.ReadState(...)`, edit `Desired.Widget`, then `ApplyAt(Host, Desired, [fields])`. Read again to get the current version. Rich and ordinary widgets share the [receipt lifetime rules](CONTROLS-PASCAL.md#receipt-lifetime), including invalidation across host recreation. Read and patch don't generate application input events. A stale revision or tree generation raises `ERuneControlStaleError`: re-read and decide whether the action still applies. Never automatically replay against a replaced document. Invalid policy/selection/edges reject the whole transaction; remove a node and its edges in one change. Omitted fields are left to the native policy (for example a removed chart selection is dropped). Pascal record assignment shares dynamic arrays; use `Widget.Clone` if you need an independently editable descriptor. Caller-supplied media bytes cannot be modified through the getter.

From the existing `cdecl` event callback, copy the three UTF-8 strings before returning, then call `TRuneRichControl.TryDecodeEvent(RoutedId, EventName, Payload, E)`. For `control_change` or `control_action`, `E.Kind` and `E.Action` select the typed payload; `control_status`/`phase=status` is a backend observation, not user input. For unrelated families and known ordinary types the decoder returns false; malformed claimed events raise `ERuneProtocolError`. Never unwind a Pascal exception over the C boundary. Events carry `E.Version`; a version-checked owner patch in a callback is silent. Keep host and UI-thread ownership explicit and do not destroy a host from its callback; defer teardown until window processing returns. For a real Linux FPC window see the scoped, restoring `RuneFpcFloatEnv` usage in the probe below.

### Playback: don't poll the full snapshot

`ReadState` is a full materialization: for a 6 MiB clip the native JSON contains **8 MiB of Base64** before the surrounding metadata, and the Pascal reader decodes a new byte array. A graph Get similarly includes all nodes, ports and edges. Do not call it from a frame/timer handler. For a live video indicator consume the **small** `control_status` payload: `E.MediaStatus`, `E.HasDuration`, `E.DurationMs`, `E.PositionMs`, `E.MediaError` and `E.Version`. The bridge does not attach clip bytes to this callback. It reports actual changes of backend status, duration or error; the playback frame clock is local. A position on its own is not a continuous progress feed. Seek/pause/stop also yield the small committed transport event. Do not treat either kind as evidence of physical display timing.

If the owner needs to send a new transport request in response to that **same** control's event, it need not fetch the clip again: construct the patch from its event token and the one field to write:

```pascal
Desired := Default(TRuneRichState);
Desired.Id := E.TargetId;
Desired.Version := E.Version;
Desired.Widget.Kind := rrkMedia;
Desired.Widget.Transport := rmtPaused;
TRuneRichControl.ApplyAt(Host, Desired, [rrfTransport]);
```

This example is an explicit application policy, **not** something to run on every status notification. A user command or concurrent owner update may already have superseded the token; in that case report or reconcile the stale command, don't automatically resend it.

## FMX and verification

`RuneControlsFmx.ConfigureRuneRichControl(Control, Spec)` binds a copied descriptor to a real FMX leaf, preserving its name, bounds/align, anchors, visibility and disabled state. It does not set `Tag`. For an actual `TMemo`, `ConfigureRuneCodeMemo(Memo, Spec)` projects its current text, ReadOnly, WordWrap and forward SelStart/SelLength at serialization; `ConfigureRuneMarkdownMemo` projects its current text as document source. For an explicitly backward code selection use a typed descriptor instead of inferring direction from SelStart. These are **Rune widgets projected from FMX**, not claims that FMX has a native Markdown/video/node-graph component. Authored children of any rich leaf cause a serialization error rather than disappearing.

From the root of the source tree, build `tests/acceptance/RuneRichControlsTests.dproj` and `RuneRichControlsFmxTests.dproj` as Win64 Release, or compile the standalone consumer with FPC `-B -O2 -Fudelphi` and separate unit/output directories.

* `RuneRichControlsTests --wire` checks portable typed validation. It checks valid Unicode round-trips and the nonzero UTF-8 diagnostic for lone UTF-16 surrogates.
* `RuneRichControlsTests --native <absolute lib> examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4` reads all five actual controls and checks CAS, quiet owner updates, Unicode, byte/stream provenance, rollback and callback reentry. The callback-boundary injection in this test is **not** a user click.
* `RuneRichControlsFmxTests --native <absolute DLL>` checks the real projected FMX form and native readback.
* Compile `tests/acceptance/RuneRichInteractionProbe.dpr` with Linux FPC; run `python3 tests/acceptance/LinuxRichControlsGui.py PATH_TO_PROBE PATH_TO_LIB` for genuine XTest input on a disposable Xvfb. It exercises editor cancel/commit/blur, Markdown owner reentry and stable chart selection. It is not a physical IME, decoder, scanout or performance test.
