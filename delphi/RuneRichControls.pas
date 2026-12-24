// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRichControls;

{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneBridge, RuneControls, RuneErrors;

type
  /// <summary>Ordinary native widgets which use the existing versioned control transport.</summary>
  TRuneRichKind = (rrkChart, rrkCodeEditor, rrkMarkdown, rrkMedia, rrkNodeGraph);
  /// <summary>Chart presentation. Only bars support horizontal orientation.</summary>
  TRuneChartKind = (rchartLine, rchartBar);
  /// <summary>Ordered, owned string list. IDs are exact Unicode, never translated captions.</summary>
  TRuneRichStrings = array of string;
  /// <summary>Finite chart samples in category order. One sample per category in each series.</summary>
  TRuneChartValues = array of Double;

  /// <summary>Stable X category and its display label.</summary>
  TRuneChartCategory = record
    Key, LabelText: string;
    /// <summary>Create one category; captions need not be unique.</summary>
    class function Make(const Key, LabelText: string): TRuneChartCategory; static;
  end;

  /// <summary>Ordered copy of bridge chart categories.</summary>
  TRuneChartCategories = array of TRuneChartCategory;

  /// <summary>Stable series, its label and samples; empty Color selects the theme palette.</summary>
  TRuneChartSeries = record
    Key, LabelText, Color: string;
    Values: TRuneChartValues;
    /// <summary>Copy sample values; custom color is exactly #RRGGBB.</summary>
    class function Make(const Key, LabelText: string; const Values: array of Double; const Color: string = ''): TRuneChartSeries; static;
  end;

  /// <summary>Ordered bridge chart series and their samples.</summary>
  TRuneChartSeriesList = array of TRuneChartSeries;

  /// <summary>Zero-based UTF-16 boundary offsets, not bytes or code points. A backwards selection is valid.</summary>
  TRuneCodeSelection = record
    Anchor, Focus: Cardinal;
    /// <summary>Make a caret or selection. Boundaries are verified against actual text when applied.</summary>
    class function Make(Anchor, Focus: Cardinal): TRuneCodeSelection; static;
  end;

  /// <summary>A named graph port. Empty DataType has no type restriction.</summary>
  TRuneGraphPort = record
    Key, LabelText, DataType: string;
    /// <summary>Make an input or output for use in its owning node array.</summary>
    class function Make(const Key, LabelText: string; const DataType: string = ''): TRuneGraphPort; static;
  end;

  /// <summary>Ordered ports belonging to a single node.</summary>
  TRuneGraphPorts = array of TRuneGraphPort;

  /// <summary>Graph node identified by Key, positioned in graph coordinates; input/output ports retain their logical IDs.</summary>
  TRuneGraphNode = record
    Key, LabelText: string;
    X, Y: Double;
    Inputs, Outputs: TRuneGraphPorts;
    /// <summary>Make a node and copy its ordered input/output arrays.</summary>
    class function Make(const Key, LabelText: string; X, Y: Double; const Inputs, Outputs: array of TRuneGraphPort): TRuneGraphNode; static;
  end;

  /// <summary>Ordered graph nodes with stable identities.</summary>
  TRuneGraphNodes = array of TRuneGraphNode;

  /// <summary>Stable edge from an output port to an input port. No URL or code is executed.</summary>
  TRuneGraphEdge = record
    Key, FromNode, FromPort, ToNode, ToPort: string;
    /// <summary>Connect exact node and port keys, independent of labels or screen coordinates.</summary>
    class function Make(const Key, FromNode, FromPort, ToNode, ToPort: string): TRuneGraphEdge; static;
  end;

  /// <summary>Ordered directed graph edges.</summary>
  TRuneGraphEdges = array of TRuneGraphEdge;

  /// <summary>One committed graph movement; coordinates are absolute in the graph model.</summary>
  TRuneGraphMove = record
    Key: string;
    X, Y: Double end;
    /// <summary>Committed movements, addressed by stable node keys.</summary>
    TRuneGraphMoves = array of TRuneGraphMove;

    /// <summary>Requested media transport; distinct from the decoder status.</summary>
    TRuneMediaTransport = (rmtStopped, rmtPaused, rmtPlaying);
    /// <summary>Native decoder/clip state. An accepted owner patch is not evidence that video decoded.</summary>
    TRuneMediaStatus = (rmsUnloaded, rmsLoading, rmsReady, rmsPlaying, rmsPaused, rmsEnded, rmsError);
    /// <summary>Application-supplied local video bytes. Neither a URL nor a path, and never an implicit autoplay request.</summary>
    TRuneMediaSource = record private FData: TBytes;
  public
    /// <summary>An explicitly empty media source.</summary>
    class function Empty: TRuneMediaSource; static;
    /// <summary>Copy a nonempty local MP4 of at most 6 MiB. The container prefix is checked; only actual playback tests decoder support.</summary>
    class function Mp4Bytes(const Bytes: TBytes): TRuneMediaSource; static;
    /// <summary>Read a nonempty MP4 of at most 6 MiB from the current stream position to EOF. Never seeks, rewinds or closes the supplied stream.</summary>
    class function Mp4Stream(Stream: TStream): TRuneMediaSource; static;
    /// <summary>True when there is no clip. Empty input bytes are not a nonempty clip.</summary>
    function IsEmpty: Boolean;
    /// <summary>Return an independent copy of the owner's bytes.</summary>
    function Bytes: TBytes;
    /// <summary>Clip byte length, excluding base64 representation.</summary>
    function ByteCount: Integer;
  end;

  /// <summary>Presence mask fields. Cross-field and collection constraints are enforced atomically by the host.</summary>
  TRuneRichField = (rrfLabel, rrfChartKind, rrfCategories, rrfSeries, rrfHorizontal, rrfSelectedKey, rrfText, rrfLanguage, rrfReadOnly, rrfWrap, rrfSelection, rrfSource, rrfMediaSource, rrfTransport,
    rrfPositionMs, rrfNodes, rrfEdges, rrfSelectedNodes, rrfSelectedEdges, rrfAllowCycles, rrfAllowParallelEdges, rrfAllowSelfLoops);
  /// <summary>Explicit fields to include in a single atomic owner patch.</summary>
  TRuneRichFields = set of TRuneRichField;

  /// <summary>An owned chart, editor, document, video or graph descriptor. Use the factory for the intended kind.</summary>
  TRuneRichSpec = record
    Kind: TRuneRichKind;
    LabelText: string;
    ChartKind: TRuneChartKind;
    Categories: TRuneChartCategories;
    Series: TRuneChartSeriesList;
    Horizontal: Boolean;
    SelectedKey: string;
    Text, Language, Source: string;
    ReadOnly, Wrap: Boolean;
    Selection: TRuneCodeSelection;
    MediaSource: TRuneMediaSource;
    Transport: TRuneMediaTransport;
    PositionMs: UInt64;
    /// <summary>Observed media status: read-only at the ABI, never sent as an owner change.</summary>
    MediaStatus: TRuneMediaStatus;
    /// <summary>Whether the real backend supplied a duration. Unknown differs from zero.</summary>
    HasDuration: Boolean;
    /// <summary>Observed millisecond duration when HasDuration; never a guessed fallback.</summary>
    DurationMs: UInt64;
    /// <summary>Copied native error; empty means no recorded error.</summary>
    MediaError: string;
    Nodes: TRuneGraphNodes;
    Edges: TRuneGraphEdges;
    SelectedNodes, SelectedEdges: TRuneRichStrings;
    AllowCycles, AllowParallelEdges, AllowSelfLoops: Boolean;
    /// <summary>Create a native line or bar chart with real stable categories/series. Each series has exactly one value per category.</summary>
    class function Chart(const LabelText: string; ChartKind: TRuneChartKind; const Categories: array of TRuneChartCategory; const Series: array of TRuneChartSeries): TRuneRichSpec; static;
    /// <summary>Create an editable code surface; document text is limited to 1 MiB of UTF-8. Rune does not evaluate the text or run a compiler.</summary>
    /// <remarks>Selection offsets are in UTF-16 code units, not UTF-8 bytes; neither endpoint may split a surrogate pair.</remarks>
    class function CodeEditor(const LabelText, Text: string; const Language: string = 'plain'): TRuneRichSpec; static;
    /// <summary>Create a locally rendered Markdown document from up to 1 MiB of UTF-8. A link gesture reports the target to the owner; Rune does not open it.</summary>
    class function Markdown(const LabelText, Source: string): TRuneRichSpec; static;
    /// <summary>Create a stopped media control without a source or decoder session.</summary>
    class function Media(const LabelText: string): TRuneRichSpec; static;
    /// <summary>Create a native node graph from stable node/port/edge records, not an image or bitmap.</summary>
    class function NodeGraph(const LabelText: string; const Nodes: array of TRuneGraphNode; const Edges: array of TRuneGraphEdge): TRuneRichSpec; static;
    /// <summary>Deep-copy all mutable Pascal arrays, including nested samples/ports. Media bytes are immutable and can be copied out with Bytes.</summary>
    function Clone: TRuneRichSpec;
    /// <summary>Serialize a validated authored descriptor. Read-only backend status is not authored.</summary>
    function ToWidgetJson: string;
    /// <summary>Serialize a single named ordinary leaf node. Use an FMX control or the existing layout API for anchors/alignment.</summary>
    function ToNodeJson(const Name: string; X, Y, Width, Height: Double): string;
  end;

  /// <summary>One named widget's coherent snapshot. Version is a live TRuneControlVersion, not a document ID or a token for saved files.</summary>
  TRuneRichState = record
    Id: string;
    Version: TRuneControlVersion;
    Widget: TRuneRichSpec end;
    /// <summary>Genuine committed user action or asynchronous backend status; do not treat status as a user gesture.</summary>
    TRuneRichAction = (rraSelect, rraCommit, rraLink, rraMove, rraConnect, rraDelete, rraPlay, rraPause, rraStop, rraSeek, rraStatus, rraViewport);
    /// <summary>Typed callback copied from the raw C envelope. Only fields appropriate for Kind and Action have meaning.</summary>
    TRuneRichEvent = record TargetId: string;
    Kind: TRuneRichKind;
    Action: TRuneRichAction;
    Version: TRuneControlVersion;
    Key, Href, Text: string;
    Selection: TRuneCodeSelection;
    /// <summary>Observed graph camera gesture, not a topology change. Zoom is strictly positive.</summary>
    PanX, PanY, Zoom: Double;
    SelectedNodes, SelectedEdges, NodeKeys, EdgeKeys: TRuneRichStrings;
    Moves: TRuneGraphMoves;
    Edge: TRuneGraphEdge;
    Transport: TRuneMediaTransport;
    PositionMs: UInt64;
    MediaStatus: TRuneMediaStatus;
    HasDuration: Boolean;
    DurationMs: UInt64;
    MediaError: string;
  end;

  /// <summary>Typed application access to already declared rich controls. Does not own the host or call application callbacks for owner patches.</summary>
  TRuneRichControl = record
    /// <summary>Copy an exact native snapshot; no indexes/identities inferred from captions.</summary>
    class function ReadState(Host: PRuneHost; const TargetId: string): TRuneRichState; static;
    /// <summary>Atomically update the selected fields of Desired.Widget, using the ID, generation and revision returned by ReadState.</summary>
    /// <remarks>ERuneControlStaleError rejects an obsolete widget revision or tree, including after closing and reopening a controller. Read the current snapshot and decide whether the original edit still belongs to this document.
    /// Media transport is the request; read MediaStatus or observe control_status for the decoder's actual response.</remarks>
    class procedure ApplyAt(Host: PRuneHost; const Desired: TRuneRichState; Fields: TRuneRichFields); static;
    /// <summary>Decode known rich events. Returns False for unrelated event families/known ordinary widget types, but raises a protocol error for malformed claimed rich payloads.</summary>
    class function TryDecodeEvent(const RoutedName, EventName, Payload: string; out Event: TRuneRichEvent): Boolean; static;
  end;

  /// <summary>Wire spelling of the native rich kind.</summary>
function RuneRichKindName(Kind: TRuneRichKind): string;
/// <summary>Wire spelling of a typed application action or status.</summary>
function RuneRichActionName(Action: TRuneRichAction): string;
/// <summary>Canonical spelling of the requested transport.</summary>
function RuneMediaTransportName(Value: TRuneMediaTransport): string;
/// <summary>Canonical spelling of the observed backend status.</summary>
function RuneMediaStatusName(Value: TRuneMediaStatus): string;

implementation

uses {$IFDEF FPC}Math, fpjson, jsonparser, {$ELSE}System.Math, System.JSON, System.Generics.Collections, {$ENDIF}RuneWireUtf8;

const
  JsonLimit = 16 * 1024 * 1024;
  RichNames: array [TRuneRichKind] of string = ('chart', 'code_editor', 'markdown', 'media', 'node_graph');
  ChartNames: array [TRuneChartKind] of string = ('line', 'bar');
  TransportNames: array [TRuneMediaTransport] of string = ('stopped', 'paused', 'playing');
  StatusNames: array [TRuneMediaStatus] of string = ('unloaded', 'loading', 'ready', 'playing', 'paused', 'ended', 'error');
  ActionNames: array [TRuneRichAction] of string = ('select', 'commit', 'link', 'move', 'connect', 'delete', 'play', 'pause', 'stop', 'seek', 'status', 'viewport');
  Applicable: array [TRuneRichKind] of TRuneRichFields = ([rrfLabel, rrfChartKind, rrfCategories, rrfSeries, rrfHorizontal, rrfSelectedKey],
    [rrfLabel, rrfText, rrfLanguage, rrfReadOnly, rrfWrap, rrfSelection], [rrfLabel, rrfSource], [rrfLabel, rrfMediaSource, rrfTransport, rrfPositionMs],
    [rrfLabel, rrfNodes, rrfEdges, rrfSelectedNodes, rrfSelectedEdges, rrfReadOnly, rrfAllowCycles, rrfAllowParallelEdges, rrfAllowSelfLoops]);

procedure Bad(const S: string);
begin
  raise ERuneBridgeInputError.CreateStatus('rich control v1', RUNE_BAD_DATA, S)
end;

procedure Protocol(const S: string);
begin
  raise ERuneProtocolError.Create('Invalid rich control v1: ' + S)
end;

function RuneRichKindName(Kind: TRuneRichKind): string;
begin
  Result := RichNames[Kind]
end;

function RuneRichActionName(Action: TRuneRichAction): string;
begin
  Result := ActionNames[Action]
end;

function RuneMediaTransportName(Value: TRuneMediaTransport): string;
begin
  Result := TransportNames[Value]
end;

function RuneMediaStatusName(Value: TRuneMediaStatus): string;
begin
  Result := StatusNames[Value]
end;

{$I RuneControlWire.Write.inc}
{$I RuneControlWire.Read.inc}
{$I RuneRichControls.Data.inc}
{$I RuneRichControls.Write.inc}
{$I RuneRichControls.Read.inc}

end.
