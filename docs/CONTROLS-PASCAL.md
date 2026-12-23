# Standalone widgets from Delphi and Free Pascal

Use `RuneControls` for the portable typed API. Only a FireMonkey designer/blueprint
needs `RuneControlsFmx` and `FmxToRuneJson`. These are **ordinary window controls**,
not Ribbon XML. The [v1 wire reference](CONTROLS-WAVE4.md) defines the same input
and event contracts for a C client. No network, system clock or shell action is
implied by a control.

## Small client, no FMX

This program loads the library lazily, mounts a badge, reads what the host accepted,
and changes just its label. For a minimal FPC console client neither `cthreads`
nor `cwstring` is needed for this headless path. Use the paired Win64 DLL or
x86-64 Linux .so; do not copy it or generate a new copy for every demo.

```pascal
program BadgeExample;
{$IFDEF FPC}{$mode delphiunicode}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
uses {$IFDEF FPC}BaseUnix,{$ELSE}System.SysUtils,{$ENDIF}
  RuneBridge, RuneControls, RuneWireUtf8;
var H: PRuneHost; State: TRuneControlState; Tree: UTF8String; LibFile: UnicodeString;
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
  if H = nil then Halt(3);
  try
    Tree := WireEncode('{"kind":"form","name":"Root","w":320,"h":120,"children":[' +
      TRuneControlSpec.Badge('Ready', rbtSuccess).ToNodeJson('Status',16,16,160,40) + ']}');
    CheckRune('load badge', rune_bridge_load_tree(H, PAnsiChar(Tree)));
    State := TRuneControl.ReadState(H, 'Status');
    State.Widget.LabelText := 'Saved';
    TRuneControl.ApplyAt(H, State, [rcfLabel]); { no application callback }
    Writeln(TRuneControl.ReadState(H, 'Status').Widget.LabelText); { Saved }
  finally
    CheckRune('destroy host', rune_host_destroy(H));
  end;
end.
```

Save the listing as `BadgeExample.dpr`. Use the compiler setup and library location from the [SDK quick start](PRIVATE-SDK.md#start-without-an-ide-project); on Linux include both `-Fu/path/to/delphi` and `-Fi/path/to/delphi`. Run with the matching library's absolute path. The file is checked before discovery and the selected name is checked before creating a host. On Linux the argument is decoded as UTF-8 even in the C locale. Expected output: `Saved`.
The SDK uses the stock FCL JSON units. No per-machine locale is used for dates,
numbers or Unicode identifiers. `ToNodeJson` emits one absolutely positioned
node. For an authored container, embed `ToWidgetJson` as the ordinary node's
`widget` member and supply real `children` and layout, or use the FMX exporter.

### Which factory?

| Need | Factory; mutable properties |
| --- | --- |
| Application-owned link / status / separator | `Link(Label,Href)`, `Badge(Label,Tone)`, `Divider(Orientation)`. An href is inert until the application acts on it. |
| Card with real children | `Card(Title,Description,Accent)`; an empty accent uses the theme. |
| Accordion / single choice | `Accordion(Label,Multiple,[TRuneControlSection.Make(Key,Label,ChildName,Expanded)])`; `Segmented(Label,[TRuneControlChoice.Make(Key,Label)],SelectedKey)`. Stable keys, not labels or row numbers, carry identity. Empty selected key clears. |
| Activity / placeholders | `Spinner(Label)`, `Loader(Label)`, `Skeleton(Lines,Circle)`; update `Running` via `rcfRunning`. Circular skeletons have one line. |
| Progress | `ProgressCircle(Label,0.75)`; write a finite fraction to `Progress` using `rcfValue`. |
| Date range / time / date-time | `DateRange(Label,StartDate,EndDate)`, `Time(Label,Value)`, `DateTime(Label,Value)`. Use `TRuneCivil.Date`, `.Time`, `.DateTime`, or `.Empty`. |
| Panels | `HoverCard(Label,Title,Body)`, `Drawer(Label,Title,Body,rdeRight)`, `Sheet(Label,Title,Body)`. Set `IsOpen` with `rcfOpen` for a quiet owner transition. Hover content is informational only; dialog/drawer content may include interactive children. |

The Pascal snapshot owns `Options` and `Sections`. When making *another* locally
editable snapshot, remember that Pascal dynamic-array assignment shares storage:
use `Copy(Old.Widget.Options,0,Length(Old.Widget.Options))` if both copies must
remain independent. Patching `rcfOptions` or `rcfSections` replaces that
collection atomically; associated accordion children still belong to the scene and
must all be named exactly once. A failed operation does not partially publish.

Date/time values are local civil data, **not** a `TDateTime` timestamp or a UTC
instant. A missing value is distinct from midnight. Dates must be real Gregorian
dates in years 0001..9999; clocks are 00:00:00..23:59:59. Fractional seconds,
offsets, partial/reversed committed ranges and out-of-bounds inputs are rejected.
For one date-range change set both `StartDate` and `EndDate`, then use
`[rcfStart,rcfEnd]`. Use `rcfMin` / `rcfMax` to change limits in the same patch
as the new value when required.

## FireMonkey scene and in-place updates

```pascal
ConfigureRuneControl(CardLayout, TRuneControlSpec.Card('Notes', 'Editable content'));
ConfigureRuneLink(HelpButton, 'app:local-help'); { reads the actual button Text }
ConfigureRuneBadge(StatusLabel, rbtSuccess);
ConfigureRuneProgressCircle(TransferProgress, 'Transfer');
ConfigureRuneTimeEdit(TimeEdit, 'Meeting');
```

Serialize the owning form with `SerializeFormToRuneJson(Form,True)` and pass that
tree to the normal host. The last argument enables responsive geometry; the
widget's Name, Align, Anchors, padding, margins, Enabled, Visible and actual
children are projected like other nodes. A `TLayout` can hold a Card, Accordion,
Drawer, Sheet or HoverCard. Leaves reject authored visual children rather than
dropping them. A descriptor bound to a source control is owned by that control,
not a global dictionary; it does not overwrite Tag, TagObject, RTTI or OnClick.
Reconfiguring a source affects the next export, not an already running window.

The five stock-control helpers preserve the real FMX sources: `TButton.Text`,
`TLabel.Text`, `TProgressBar.Value` normalized using the current Min/Max,
`TTimeEdit.Time/IsEmpty` at second precision and `TAniIndicator.Enabled` as
running intent. A plain unbound TProgressBar stays linear and a TDateEdit stays a
date-only field. A live-clock, read-only or unchecked TTimeEdit cannot safely
be projected as independently editable and fails explicitly; use a read-only
label or an explicitly disabled widget where appropriate. Configure an explicit
`TRuneControlSpec` on a normal TLayout for unmatched native widget types. These
are runtime widgets; the Delphi IDE does not acquire a native Rune designer.

## Receipt lifetime

A control snapshot carries a **generation** for its loaded tree and a **revision** for the named widget's state. Use the pair returned by `ReadState` on that host and keep the original target ID. Two widgets in one tree share its generation and may happen to have the same revision; their versions are not interchangeable. A Ribbon has a separate generation for its imported XML, not the generation of its containing tree.

Consider two documents with the same `Status` ID. After closing A and loading B, applying A's saved snapshot against B fails with `ERuneControlStaleError`; it does not change B. Read B's actual state and decide whether the action still belongs there. A rejected tree replacement, on the other hand, leaves the current tree and its receipts intact.

Generations are nonzero and unique for the lifetime of the **loaded native library**, including across host destruction and recreation. Compare them for equality only: neither an initial value nor consecutive numbers are guaranteed. Do not save generations or revisions in documents, transmit them to another process, or reconstruct them by adding one. Persist business data and stable application IDs instead. The Pascal controller's `Generation` property is a separate local lifecycle serial.

## Events, stale work and lifetime

Route `control_action` / `control_change` to
`TRuneControl.DecodeEvent(RoutedName,EventName,UnicodePayload)`; use
`TRuneControl.IsEvent` to leave unrelated callback families alone. The result
includes `TargetId`, `Kind`, `Version.Generation`, `Version.Revision`, typed
`Action` and the relevant `Href`, `Key`, `Expanded`, `IsOpen/Reason` or
`TRuneCivil` fields. On an app-owned link let application policy decide what to
do with the href; **nothing opens automatically**. Unrelated or malformed data
and half-ranges are not interpreted as valid actions. There is no application
event for repainting a spinner, hovering a date draft or calling an owner setter.

A genuine event is emitted after the host commits. Capture the desired version
in the callback if application work may be delayed. To patch the same control
against that event, read its current state, verify the ID and version still equal
the event and submit `ApplyAt`; on stale, read again and let the application
decide whether the original intent is still appropriate. Do not copy tokens to
other hosts/IDs or blindly retry against a replacement form. A quiet owner patch
can be made from inside the callback, including on a different node using its own
snapshot. Keep the host and userdata alive until the window returns; destroy
the host **outside** the callback. Copy borrowed UTF-8 before return, catch
exceptions before the C boundary, and marshal application/UI work to its owning
thread as required. Never share mutable Pascal records or FMX components between
threads without synchronization. For real Linux FPC GUI execution, use the
calling-thread guard from unit `RuneFpcFloatEnv`, as shown by the included
[Lazarus starter](../examples/pascal/RuneControllerLclExample/RuneControllerLclExample.lpr)
for a native toolkit loop. The standalone `TRuneHostController` establishes and
restores the environment for its native window call.

All 16 ordinary widget kinds and both versioned entry points belong to the same mandatory alpha SDK contract. `LoadBridgeLib` reports a mismatched native module before any host is created. Do not select different widget implementations based on a DLL release number.

### Repeat the consumer checks

These test projects and Python runners are only in the full source checkout.

- `tests/acceptance/RuneControlsConsumerTests.dpr`, built with the project
  search path `delphi/`: `--wire` or `--native <absolute paired library>`.
  Use the binary distributed with the units. This does not pretend an injected callback
  is physical user input.
- `tests/acceptance/RuneControlsFmxTests.dproj`, RAD Studio Win64:
  `--wire` tests real FMX objects and serialization, `--native <DLL>` adds an
  actual bridge round trip of that blueprint.
- `tests/acceptance/LinuxStandaloneControlsGui.py <RuneControlsInteractionProbe> <SO>`
  exercises real X11 pointer/keyboard delivery on a private Xvfb. It never uses
  the owner's desktop, launches a link, changes system settings, or substitutes
  screenshots for state assertions.
