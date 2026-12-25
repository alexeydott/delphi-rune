// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjection;

{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneErrors, RuneProjectionFamilies, RuneButtonFaces;

const
  /// <summary>Maximum serialized ASCII JSON bytes, consistent with the tree ABI.</summary>
  RuneProjectionMaxBytes = 16 * 1024 * 1024;
  /// <summary>Maximum number of visual components in one reference snapshot.</summary>
  RuneProjectionMaxNodes = 32768;
  /// <summary>Maximum node depth, counting the root as one; leaves headroom for JSON arrays.</summary>
  RuneProjectionMaxDepth = 60;
  /// <summary>Maximum encoded size of a single stable component ID.</summary>
  RuneProjectionMaxId = 4096;
  /// <summary>Maximum aggregate candidate raster pixels in an authored projection tree.</summary>
  RuneProjectionMaxImagePixels = 8388608;

type
  /// <summary>Supported reference-geometry source controls. Panels export as Rune layouts.</summary>
  /// <remarks>rpkFamily is a typed extension sentinel, not a native kind; use AddFamilyNode. Original six ordinals are unchanged.</remarks>
  TRuneProjectionKind = (rpkForm, rpkPanel, rpkLabel, rpkButton, rpkEdit, rpkCheckBox, rpkFamily);

  /// <summary>Portable docking modes supported by the opt-in responsive projection.</summary>
  TRuneProjectionAlign = (rpaNone, rpaTop, rpaBottom, rpaLeft, rpaRight, rpaClient);
  /// <summary>Choose the original fixed snapshot or an explicitly validated, responsive projection.</summary>
  TRuneProjectionMode = (rpmFixed, rpmResponsive);

  /// <summary>Choose explicit source-property synchronization or automatic synchronization after accepted source events.</summary>
  /// <remarks>Explicit is the default and leaves existing event dispatch behavior unchanged.</remarks>
  TRuneProjectionSyncMode = (psExplicit, psAfterSourceEvent);

  /// <summary>Optional owned immutable button artwork and its canonical typed wire encoding.
  /// Default has no allocation. Copies share only private immutable state, never a toolkit object.</summary>
  TRuneProjectionButtonFace = record
  private
    // Zero-length by default. Neither the private typed array nor the
    // canonical Unicode string is exposed for mutable access.
    FBox: array of TRuneButtonFace;
    FJson: UnicodeString;
  public
    /// <summary>Capture one typed face without retaining source or exposing a mutable byte array.</summary>
    class function FromFace(const Face: TRuneButtonFace): TRuneProjectionButtonFace; static;
    /// <summary>True only for the opt-in artwork facet.</summary>
    function Present: Boolean;
    /// <summary>Copy the typed owned artwork, or None.</summary>
    function Face: TRuneButtonFace;
    /// <summary>Canonical generated object JSON; empty when no face is authored. No input raw JSON is accepted.</summary>
    function Encoded: UnicodeString;
    /// <summary>Exact source/placement/caption presentation equality, including both authored icon variants.</summary>
    function SameAs(const Other: TRuneProjectionButtonFace): Boolean;
  end;

  /// <summary>One validated snapshot of the supported mutable source values, in projection node order.</summary>
  TRuneProjectionValue = record
    /// <summary>Exact wire identity of the corresponding projected node.</summary>
    Id: UnicodeString;
    /// <summary>Control kind determining which properties can be synchronized.</summary>
    Kind: TRuneProjectionKind;
    /// <summary>Validated caption or ordinary non-protected single-line edit text.</summary>
    Text: UnicodeString;
    /// <summary>Sparse optional owned button face. Other kinds and legacy caption-only buttons have no allocation.</summary>
    ButtonFace: TRuneProjectionButtonFace;
    /// <summary>Authored visibility (the hidden blueprint root is always true), enabled and checked flags.</summary>
    Visible, Enabled, Checked: Boolean;
  end;

  /// <summary>Copied mutable source values in the existing projection node order.</summary>
  TRuneProjectionValues = array of TRuneProjectionValue;
  /// <summary>One sparse immutable family snapshot and its exact document node identity.</summary>
  TRuneProjectionFamilyValue = record
    /// <summary>Zero-based original document node index.</summary>
    NodeIndex: Integer;
    /// <summary>Exact wire identity of this leaf.</summary>
    Id: UnicodeString;
    /// <summary>Owned typed family shape and mutable state.</summary>
    State: TRuneProjectionFamilyState;
  end;
  /// <summary>Sparse family values in increasing original node order; legacy-only snapshots return nil.</summary>
  TRuneProjectionFamilyValues = array of TRuneProjectionFamilyValue;
  /// <summary>Indices of captured interactive controls requiring authoritative value reconciliation.</summary>
  TRuneProjectionDirty = array of Boolean;

  /// <summary>Reference or last accepted toolkit rectangle in parent-client DIPs.</summary>
  TRuneProjectionRect = record
    /// <summary>Offset from the parent client origin.</summary>
    X, Y: Double;
    /// <summary>Nonnegative width and height in DIPs.</summary>
    W, H: Double;
  end;

  /// <summary>Copied node rectangles in document order, with no live object handles.</summary>
  TRuneProjectionGeometry = array of TRuneProjectionRect;
  /// <summary>One edge of the immediate parent's client rectangle.</summary>
  TRuneProjectionAnchor = (rpaLeftEdge, rpaTopEdge, rpaRightEdge, rpaBottomEdge);
  /// <summary>Explicit edge anchors. Undocked controls require at least one edge on each axis.</summary>
  TRuneProjectionAnchors = set of TRuneProjectionAnchor;

  /// <summary>Four nonnegative, finite distances in device-independent pixels (96 DIPs per inch).</summary>
  TRuneProjectionInsets = record
    /// <summary>Distance from the left edge.</summary>
    Left: Double;
    /// <summary>Distance from the top edge.</summary>
    Top: Double;
    /// <summary>Distance from the right edge.</summary>
    Right: Double;
    /// <summary>Distance from the bottom edge.</summary>
    Bottom: Double;
  end;

  /// <summary>A diagnostic for an unsupported property or invalid tree; no source value is included by the SDK.</summary>
  TRuneProjectionDiagnostic = record
    /// <summary>Stable machine-readable diagnostic code.</summary>
    Code: UnicodeString;
    /// <summary>Component path supplied by the source adapter.</summary>
    Path: UnicodeString;
    /// <summary>Original toolkit component class, when available.</summary>
    SourceClass: UnicodeString;
    /// <summary>Original property responsible for the rejection, when available.</summary>
    PropertyName: UnicodeString;
    /// <summary>English explanation. Adapters must never include a protected edit's text.</summary>
    MessageText: UnicodeString;
  end;

  /// <summary>Map an exact case-sensitive wire ID back to original toolkit identities, independent of captions.</summary>
  TRuneProjectionSource = record
    /// <summary>Exact ASCII wire ID as serialized.</summary>
    WireId: UnicodeString;
    /// <summary>Original Unicode Name of the source component (empty if anonymous).</summary>
    SourceName: UnicodeString;
    /// <summary>Original Unicode structural path supplied by the source adapter.</summary>
    SourcePath: UnicodeString;
  end;

  /// <summary>Build one owned, bounded reference snapshot; it contains no live toolkit or native handles.</summary>
  /// <remarks>Use one toolkit thread for construction. Root index zero; all parents must already exist.
  /// All coordinates are resolved parent-client DIPs; no layout dialect is inferred. An adapter supplies
  /// authored/effective flags according to its documented policy, never OS window visibility for a hidden blueprint.
  /// Bad data poisons the document: create a new one to retry. No partial JSON is published.</remarks>
  TRuneProjectionDocument = class
  private type
    TNode = record
      Kind: TRuneProjectionKind;
      Id, Text, Placeholder, SourceName, SourcePath: UnicodeString;
      ButtonFace: TRuneProjectionButtonFace;
      X, Y, W, H: Double;
      First, Last, Next, Depth, TextBytes, FamilySlot: Integer;
      Visible, Enabled, Checked, ReadOnly, TrackPointer: Boolean;
      MaxLength: Cardinal;
    end;

    PNode = ^TNode;

    TLayout = record
      Align: TRuneProjectionAlign;
      Anchors: TRuneProjectionAnchors;
      Padding, Margins: TRuneProjectionInsets;
      HasLayout, HasPadding, HasMargins: Boolean;
    end;
  private
    FNodes: array of TNode;
    FFamilyStates: array of TRuneProjectionFamilyState;
    FFamilyCount, FButtonFaceCount: Integer;
    FFamilyImagePixels: UInt64;
    FSeen: array of Integer;
    FResponsive: Boolean;
    FLayouts: array of TLayout;
    FDiagnostics: array of TRuneProjectionDiagnostic;
    FCount, FDiagCount, FPayloadBytes, FSourceUnits: Integer;
    procedure RequireResponsive(ANode: Integer);
    procedure ValidateResponsive;
    procedure Fail(const Code, Path, Prop, Msg: UnicodeString);
    procedure GrowHash;
    function SearchId(const Id: UnicodeString): Integer;
    function GetDiagnostic(Index: Integer): TRuneProjectionDiagnostic;
    function GetTextBytes(Index: Integer; const Value: UnicodeString): Integer;
    procedure CheckIndex(Index: Integer);
    procedure AssignBudget(Index, NewSize: Integer);
    function AddNodeCore(AParent: Integer; AKind: TRuneProjectionKind; const AId: UnicodeString; AX, AY, AW, AH: Double; AVisible, AEnabled: Boolean): Integer;
  public
    /// <summary>Opt into native-window resize projection. Without this call the original fixed snapshot is unchanged.</summary>
    /// <remarks>This is idempotent. The root and any panel with children must have a positive reference client size representable as normal binary32 (at least 2^-126 DIP).
    /// Every child must have an explicit layout before publishing. No native layout managers, geometry constraints,
    /// DPI conversion or toolkit event handlers are inferred. The source adapter must diagnose unsupported properties.</remarks>
    procedure EnableResponsiveLayout;
    /// <summary>Set one child's explicit docking and anchors in the reference parent's client coordinate system.</summary>
    /// <remarks>For docking pass RuneProjectionDockAnchors(AAlign); for an undocked control at least one edge on each
    /// axis is required. Opposite edges stretch, far edges alone translate. No-edge proportional placement is not portable.</remarks>
    procedure SetNodeLayout(ANode: Integer; AAlign: TRuneProjectionAlign; AAnchors: TRuneProjectionAnchors);
    /// <summary>Set the inside docking insets of a form or panel. Zero means no padding and is not emitted.</summary>
    procedure SetPadding(ANode: Integer; const AInsets: TRuneProjectionInsets);
    /// <summary>Set the outside docking insets of a child. Undocked controls cannot consume margins; zero clears them.</summary>
    procedure SetMargins(ANode: Integer; const AInsets: TRuneProjectionInsets);
    /// <summary>Add one named node, returning its stable document index or raising on validation failure.</summary>
    /// <remarks>Use -1 once for the root. Only forms and panels accept children. Positions may be
    /// negative; sizes are nonnegative. Include named and anonymous frame scopes via RuneProjectionId.</remarks>
    function AddNode(AParent: Integer; AKind: TRuneProjectionKind; const AId: UnicodeString; AX, AY, AW, AH: Double; AVisible: Boolean = True; AEnabled: Boolean = True): Integer;
    /// <summary>Add one validated, terminal extended family leaf. The existing geometry/visibility/identity contract applies.</summary>
    /// <remarks>Accepts a typed state only, never arbitrary caller JSON. The family owns no children. Complete native decoding
    /// remains the authority before a tree can be published; the document independently bounds ASCII wire bytes and candidate raster area.</remarks>
    function AddFamilyNode(AParent: Integer; const State: TRuneProjectionFamilyState; const AId: UnicodeString; AX, AY, AW, AH: Double; AVisible: Boolean = True; AEnabled: Boolean = True): Integer;
    /// <summary>Attach the original Unicode source Name and structural path to this node (not serialized).</summary>
    procedure SetSource(ANode: Integer; const AName, APath: UnicodeString);
    /// <summary>Look up an exact wire ID; returns -1 if it doesn't exist or its spelling differs.</summary>
    function FindWireId(const AId: UnicodeString): Integer;
    /// <summary>Read the wire ID and optional original source identity, without retaining toolkit instances.</summary>
    function SourceInfo(ANode: Integer): TRuneProjectionSource;
    /// <summary>Set a Unicode label, button, or checkbox caption. This never executes source code.</summary>
    procedure SetCaption(ANode: Integer; const AText: UnicodeString);
    /// <summary>Atomically configure one ordinary button caption and optional caller-owned artwork.</summary>
    /// <remarks>Face.None preserves the original authored caption-only representation and its document text budget.
    /// An actual face requires a non-whitespace caption or accessible name and a caption of at most 4096 UTF-8 bytes
    /// of single-line plain text. Live atomic face changes (including removal with a new caption) use the same
    /// bounded caption wire; the legacy caption-only scalar API remains separate. No source component or raw JSON is accepted.</remarks>
    procedure SetButton(ANode: Integer; const AText: UnicodeString; const Face: TRuneButtonFace);
    /// <summary>Configure an unprotected single-line edit. Text and placeholder exclude CR/LF. MaxLength is in UTF-16 code units; zero means unlimited.</summary>
    /// <remarks>A toolkit adapter must reject protected edits before it reads the source Text property.</remarks>
    procedure SetEdit(ANode: Integer; const AText, APlaceholder: UnicodeString; AReadOnly: Boolean; AMaxLength: Cardinal);
    /// <summary>Opt a label, button, edit or checkbox into Rune's existing pointer stream. False is the default and emits no extra JSON.</summary>
    /// <remarks>The toolkit adapter owns the typed hover routes; this flag alone does not provide native mouse or container semantics.</remarks>
    procedure SetTrackPointer(ANode: Integer; AValue: Boolean);
    /// <summary>Set a two-state checkbox value; adapters must explicitly reject unsupported three-state behavior.</summary>
    procedure SetChecked(ANode: Integer; AValue: Boolean);
    /// <summary>Record a blocking diagnostic without throwing, allowing an adapter to report several incompatibilities.</summary>
    procedure Reject(const ACode, APath, AClassName, AProperty, AMessage: UnicodeString);
    /// <summary>Serialize a complete valid tree using locale-independent numbers and portable Unicode JSON escapes.</summary>
    function ToJson: UnicodeString;
    /// <summary>Return copied mutable values in document node order; no source objects or live windows are retained.</summary>
    function CopyValues: TRuneProjectionValues;
    /// <summary>Return independent sparse typed family snapshots in original node order.</summary>
    function CopyFamilyValues: TRuneProjectionFamilyValues;
    /// <summary>Return the zero-based sparse family index for a document node, or -1 for a nonfamily/unknown node.</summary>
    function FamilyIndex(ANode: Integer): Integer;
    /// <summary>Return the immutable typed family state of an existing extended node; reject other nodes.</summary>
    function FamilyValue(ANode: Integer): TRuneProjectionFamilyState;
    /// <summary>Return the copied reference rectangles in document order.</summary>
    function CopyGeometry: TRuneProjectionGeometry;
    /// <summary>Validate a compatible refresh without replacing the tree or reference rectangles.</summary>
    /// <remarks>Identities, topology, static input, hover and layout metadata must agree. Fixed geometry remains
    /// the reference. Responsive geometry may differ only by the expected visibility-driven dock and anchor reflow.
    /// Previous optionally contains the last accepted toolkit rectangles; hidden native children may retain those rectangles.
    /// The caller separately verifies live object identities and advances Previous only after successful synchronization.
    /// The original snapshot never changes; an invalid candidate may retain diagnostics.</remarks>
    procedure ValidateRefreshShape(Candidate: TRuneProjectionDocument; const Previous: TRuneProjectionGeometry = nil);
    /// <summary>Number of accepted nodes in document order.</summary>
    property NodeCount: Integer read FCount;
    /// <summary>The number of retained diagnostics; at most 256 are retained.</summary>
    property DiagnosticCount: Integer read FDiagCount;
    /// <summary>Read one retained diagnostic by zero-based index.</summary>
    property Diagnostics[Index: Integer]: TRuneProjectionDiagnostic read GetDiagnostic;
  end;

  /// <summary>True only for a complete empty JSON object, allowing JSON whitespace. A native hover notification has no payload fields.</summary>
function RuneProjectionEmptyNotifyPayload(const Payload: UnicodeString): Boolean;

/// <summary>Return the effective anchor mask for a dock; None defaults to left/top.</summary>
function RuneProjectionDockAnchors(AAlign: TRuneProjectionAlign): TRuneProjectionAnchors;
/// <summary>Construct left/top/right/bottom DIP distances; the document validates them when assigning to a node.</summary>
function RuneProjectionInsets(ALeft, ATop, ARight, ABottom: Double): TRuneProjectionInsets;

/// <summary>Build a stable wire ID in an optional encoded owner/frame scope.</summary>
/// <remarks>Simple component names are unchanged. Reserved and non-ASCII UTF-8 bytes in a source name
/// are percent-encoded, avoiding locale-dependent folding or path collisions. Anonymous IDs are '@'
/// followed by an encoded, nonempty structural path and must be rebuilt when the structure changes.
/// AScope is empty or an existing encoded ID, not a native component name or a display caption.</remarks>
function RuneProjectionId(const AScope, AName, APath: UnicodeString): UnicodeString;

implementation

uses {$IFDEF FPC}SysUtils, {$ELSE}System.SysUtils, {$ENDIF} RuneWireUtf8;

const
  Hex = '0123456789ABCDEF';
  MaxGeometry = 1048576.0;
  MaxDiagnostics = 256;
  WireAlign: array [TRuneProjectionAlign] of UnicodeString = ('none', 'top', 'bottom', 'left', 'right', 'client');
  WireKind: array [TRuneProjectionKind] of UnicodeString = ('form', 'layout', 'label', 'button', 'edit', 'checkbox', '');

function Plain(C: Integer): Boolean; inline;
begin
  Result := ((C >= 65) and (C <= 90)) or ((C >= 97) and (C <= 122)) or ((C >= 48) and (C <= 57)) or (C = 45) or (C = 46) or (C = 95)
end;

function HexValue(C: WideChar): Integer; inline;
begin
  case C of
    '0' .. '9':
      Result := Ord(C) - 48;
    'A' .. 'F':
      Result := Ord(C) - 55;
  else
    Result := -1
  end
end;

function ValidId(const S: UnicodeString): Boolean;
var
  I, H, L, B, Remain, LowNext, HighNext: Integer;
  Start: Boolean;
begin
  Result := False;
  if (Length(S) = 0) or (Length(S) > RuneProjectionMaxId) then
    Exit;
  I := 1;
  Start := True;
  Remain := 0;
  LowNext := $80;
  HighNext := $BF;
  while I <= Length(S) do
  begin
    if S[I] = '/' then
    begin
      if Start or (Remain <> 0) then
        Exit;
      Start := True;
      Inc(I);
      Continue
    end;
    if Start and (S[I] = '@') then
    begin
      Inc(I);
      if (I > Length(S)) or (S[I] = '/') then
        Exit
    end;
    Start := False;
    if S[I] = '%' then
    begin
      if I + 2 > Length(S) then
        Exit;
      H := HexValue(S[I + 1]);
      L := HexValue(S[I + 2]);
      if (H < 0) or (L < 0) then
        Exit;
      B := H * 16 + L;
      Inc(I, 3);
      if (B = 0) or Plain(B) then
        Exit;
      if Remain > 0 then
      begin
        if (B < LowNext) or (B > HighNext) then
          Exit;
        Dec(Remain);
        LowNext := $80;
        HighNext := $BF
      end
      else if B >= $80 then
      begin
        if (B >= $C2) and (B <= $DF) then
          Remain := 1
        else if (B >= $E0) and (B <= $EF) then
        begin
          Remain := 2;
          if B = $E0 then
            LowNext := $A0
          else if B = $ED then
            HighNext := $9F
        end
        else if (B >= $F0) and (B <= $F4) then
        begin
          Remain := 3;
          if B = $F0 then
            LowNext := $90
          else if B = $F4 then
            HighNext := $8F
        end
        else
          Exit
      end
    end
    else
    begin
      if (Remain <> 0) or not Plain(Ord(S[I])) then
        Exit;
      Inc(I)
    end
  end;
  Result := not Start and (Remain = 0)
end;

function RuneProjectionId(const AScope, AName, APath: UnicodeString): UnicodeString;
var
  S: UnicodeString;
  B: UTF8String;
  I, J, V: Integer;
begin
  if (AScope <> '') and not ValidId(AScope) then
    raise ERuneSerializationError.Create('Invalid encoded projection scope');
  if AName = '' then
    S := APath
  else
    S := AName;
  if (S = '') or (Length(S) > RuneProjectionMaxId) then
    raise ERuneSerializationError.Create('A projection ID needs a nonempty name or structural path within the size limit');
  try
    B := WireEncode(S)
  except
    on ERuneProtocolError do
      raise ERuneSerializationError.Create('Invalid Unicode in projection ID')
  end;
  SetLength(S, Length(B) * 3 + 1);
  J := 0;
  if AName = '' then
  begin
    Inc(J);
    S[J] := '@'
  end;
  for I := 1 to Length(B) do
  begin
    V := Ord(B[I]);
    if Plain(V) then
    begin
      Inc(J);
      S[J] := WideChar(V)
    end
    else
    begin
      S[J + 1] := '%';
      S[J + 2] := Hex[1 + (V shr 4)];
      S[J + 3] := Hex[1 + (V and 15)];
      Inc(J, 3)
    end
  end;
  SetLength(S, J);
  if AScope = '' then
    Result := S
  else
    Result := AScope + '/' + S;
  if Length(Result) > RuneProjectionMaxId then
    raise ERuneSerializationError.Create('Encoded projection ID exceeds the limit')
end;

function AsciiFold(C: WideChar): Cardinal; inline;
begin
  Result := Ord(C);
  if (Result >= 65) and (Result <= 90) then
    Inc(Result, 32)
end;

function SameId(const A, B: UnicodeString): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(A) <> Length(B) then
    Exit;
  for I := 1 to Length(A) do
    if AsciiFold(A[I]) <> AsciiFold(B[I]) then
      Exit;
  Result := True
end;

function HashId(const S: UnicodeString): Cardinal;
var
  I: Integer;
begin
  Result := 2166136261;
  for I := 1 to Length(S) do
    Result := Cardinal((UInt64(Result xor AsciiFold(S[I])) * 16777619) and $FFFFFFFF)
end;

function TRuneProjectionDocument.SearchId(const Id: UnicodeString): Integer;
var
  Mask: Integer;
begin
  Mask := Length(FSeen) - 1;
  Result := Integer(HashId(Id) and Cardinal(Mask));
  while FSeen[Result] <> 0 do
  begin
    if SameId(FNodes[FSeen[Result] - 1].Id, Id) then
      Exit;
    Result := (Result + 1) and Mask
  end
end;

procedure TRuneProjectionDocument.GrowHash;
var
  I, N: Integer;
begin
  N := Length(FSeen) * 2;
  if N < 16 then
    N := 16;
  SetLength(FSeen, N);
  FillChar(FSeen[0], N * SizeOf(Integer), 0);
  for I := 0 to FCount - 1 do
    FSeen[SearchId(FNodes[I].Id)] := I + 1
end;

procedure TRuneProjectionDocument.Reject(const ACode, APath, AClassName, AProperty, AMessage: UnicodeString);
begin
  if FDiagCount >= MaxDiagnostics then
    Exit;
  if FDiagCount = Length(FDiagnostics) then
    SetLength(FDiagnostics, FDiagCount * 2 + 1);
  with FDiagnostics[FDiagCount] do
  begin
    Code := Copy(ACode, 1, 128);
    Path := Copy(APath, 1, RuneProjectionMaxId);
    SourceClass := Copy(AClassName, 1, 256);
    PropertyName := Copy(AProperty, 1, 256);
    MessageText := Copy(AMessage, 1, 1024)
  end;
  Inc(FDiagCount)
end;

procedure TRuneProjectionDocument.Fail(const Code, Path, Prop, Msg: UnicodeString);
begin
  Reject(Code, Path, '', Prop, Msg);
  raise ERuneSerializationError.Create(Code + ' [' + Copy(Path, 1, 256) + ']: ' + Msg)
end;

function TRuneProjectionDocument.GetDiagnostic(Index: Integer): TRuneProjectionDiagnostic;
begin
  if (Index < 0) or (Index >= FDiagCount) then
    raise ERangeError.Create('Invalid projection diagnostic index');
  Result := FDiagnostics[Index]
end;

function Geometry(Value: Double; Extent: Boolean): Boolean;
var
  Bits: UInt64;
begin
  Move(Value, Bits, SizeOf(Bits));
  if ((Bits shr 52) and $7FF) = $7FF then
    Exit(False);
  Result := (Value <= MaxGeometry) and (Value >= -MaxGeometry) and (not Extent or (Value >= 0))
end;

function TryDockAnchors(AAlign: TRuneProjectionAlign; out Edges: TRuneProjectionAnchors): Boolean;
begin
  Result := True;
  case AAlign of
    rpaNone:
      Edges := [rpaLeftEdge, rpaTopEdge];
    rpaTop:
      Edges := [rpaLeftEdge, rpaTopEdge, rpaRightEdge];
    rpaBottom:
      Edges := [rpaLeftEdge, rpaRightEdge, rpaBottomEdge];
    rpaLeft:
      Edges := [rpaLeftEdge, rpaTopEdge, rpaBottomEdge];
    rpaRight:
      Edges := [rpaTopEdge, rpaRightEdge, rpaBottomEdge];
    rpaClient:
      Edges := [rpaLeftEdge, rpaTopEdge, rpaRightEdge, rpaBottomEdge];
  else
    begin
      Edges := [];
      Result := False
    end
  end
end;

function RuneProjectionDockAnchors(AAlign: TRuneProjectionAlign): TRuneProjectionAnchors;
begin
  if not TryDockAnchors(AAlign, Result) then
    raise ERuneSerializationError.Create('Unknown projection docking mode')
end;

function RuneProjectionInsets(ALeft, ATop, ARight, ABottom: Double): TRuneProjectionInsets;
begin
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Right := ARight;
  Result.Bottom := ABottom
end;

function ValidInsets(const V: TRuneProjectionInsets): Boolean;
begin
  Result := Geometry(V.Left, True) and Geometry(V.Top, True) and Geometry(V.Right, True) and Geometry(V.Bottom, True)
end;

function NonzeroInsets(const V: TRuneProjectionInsets): Boolean;
begin
  Result := (V.Left <> 0) or (V.Top <> 0) or (V.Right <> 0) or (V.Bottom <> 0)
end;

procedure TRuneProjectionDocument.EnableResponsiveLayout;
begin
  if not FResponsive then
  begin
    SetLength(FLayouts, Length(FNodes));
    FResponsive := True
  end
end;

procedure TRuneProjectionDocument.RequireResponsive(ANode: Integer);
begin
  CheckIndex(ANode);
  if not FResponsive then
    Fail('responsive-disabled', FNodes[ANode].Id, 'Layout', 'Enable responsive layout before assigning metadata')
end;

procedure TRuneProjectionDocument.SetNodeLayout(ANode: Integer; AAlign: TRuneProjectionAlign; AAnchors: TRuneProjectionAnchors);
var
  Expected: TRuneProjectionAnchors;
begin
  RequireResponsive(ANode);
  if ANode = 0 then
    Fail('root-docking', FNodes[ANode].Id, 'Align', 'The root is the viewport, not a docked child');
  if not TryDockAnchors(AAlign, Expected) then
    Fail('unsupported-align', FNodes[ANode].Id, 'Align', 'Unsupported portable docking mode');
  if AAlign = rpaNone then
  begin
    if ((AAnchors * [rpaLeftEdge, rpaRightEdge]) = []) or ((AAnchors * [rpaTopEdge, rpaBottomEdge]) = []) then
      Fail('unsupported-anchors', FNodes[ANode].Id, 'Anchors', 'At least one edge on each axis is required')
  end
  else if AAnchors <> Expected then
    Fail('dock-anchors', FNodes[ANode].Id, 'Anchors', 'A docked child must use the effective dock edge mask');
  FLayouts[ANode].Align := AAlign;
  FLayouts[ANode].Anchors := AAnchors;
  FLayouts[ANode].HasLayout := True
end;

procedure TRuneProjectionDocument.SetPadding(ANode: Integer; const AInsets: TRuneProjectionInsets);
begin
  RequireResponsive(ANode);
  if not(FNodes[ANode].Kind in [rpkForm, rpkPanel]) then
    Fail('leaf-padding', FNodes[ANode].Id, 'Padding', 'Only a form or panel has a docking client area');
  if not ValidInsets(AInsets) then
    Fail('invalid-insets', FNodes[ANode].Id, 'Padding', 'Expected four nonnegative finite bounded DIP distances');
  FLayouts[ANode].Padding := AInsets;
  FLayouts[ANode].HasPadding := NonzeroInsets(AInsets)
end;

procedure TRuneProjectionDocument.SetMargins(ANode: Integer; const AInsets: TRuneProjectionInsets);
begin
  RequireResponsive(ANode);
  if ANode = 0 then
    Fail('root-margin', FNodes[ANode].Id, 'Margins', 'The root cannot have docking margins');
  if not ValidInsets(AInsets) then
    Fail('invalid-insets', FNodes[ANode].Id, 'Margins', 'Expected four nonnegative finite bounded DIP distances');
  FLayouts[ANode].Margins := AInsets;
  FLayouts[ANode].HasMargins := NonzeroInsets(AInsets)
end;

function ResponsiveExtent(V: Double): Boolean;
var
  Bits: UInt64;
begin
  // 2^-126 is the smallest normal binary32. Integer comparison avoids
  // changing floating-point status or relying on the caller's subnormal mode.
  Move(V, Bits, SizeOf(Bits));
  Result := ((Bits shr 63) = 0) and (Bits >= (UInt64($38100000) shl 32))
end;

procedure TRuneProjectionDocument.ValidateResponsive;
var
  I: Integer;
begin
  for I := 0 to FCount - 1 do
  begin
    if (I <> 0) and not FLayouts[I].HasLayout then
      Fail('missing-layout', FNodes[I].Id, 'Layout', 'Every responsive child needs explicit docking and anchors');
    if (FLayouts[I].HasMargins) and (FLayouts[I].Align = rpaNone) then
      Fail('undocked-margin', FNodes[I].Id, 'Margins', 'Undocked controls do not consume docking margins');
    if ((I = 0) or (FNodes[I].First <> -1)) and (not ResponsiveExtent(FNodes[I].W) or not ResponsiveExtent(FNodes[I].H)) then
      Fail('responsive-reference', FNodes[I].Id, 'Bounds', 'Responsive reference extents must be positive normal binary32 DIPs')
  end
end;

// Family fields are generated only by the private-state typed model. They are a complete object with
// fixed ASCII syntax and valid Unicode inside literals. Escaping every non-ASCII code unit retains
// the document's original ASCII byte contract, including supplementary Unicode via surrogate pairs.
function FamilyBodyBytes(const Fields: UnicodeString): Integer;
var I: Integer;
begin
  if (Length(Fields) < 2) or (Fields[1] <> '{') or (Fields[Length(Fields)] <> '}') then
    raise ERuneSerializationError.Create('Invalid encoded projection family');
  Result := Length(Fields) - 2;
  for I := 2 to Length(Fields) - 1 do
    if Ord(Fields[I]) >= 127 then
    begin
      if Result > RuneProjectionMaxBytes - 5 then
        raise ERuneSerializationError.Create('Projection family exceeds ASCII wire limit');
      Inc(Result, 5)
    end
end;

function TRuneProjectionDocument.AddNode(AParent: Integer; AKind: TRuneProjectionKind; const AId: UnicodeString; AX, AY, AW, AH: Double; AVisible, AEnabled: Boolean): Integer;
begin
  if AKind = rpkFamily then
    Fail('unsupported-kind', AId, 'Class', 'Use AddFamilyNode for a typed extended leaf');
  Result := AddNodeCore(AParent, AKind, AId, AX, AY, AW, AH, AVisible, AEnabled)
end;

function TRuneProjectionDocument.AddFamilyNode(AParent: Integer; const State: TRuneProjectionFamilyState; const AId: UnicodeString; AX, AY, AW, AH: Double; AVisible, AEnabled: Boolean): Integer;
var N: Integer;
begin
  if not State.Valid then
    Fail('invalid-family', AId, 'Family', 'Expected a validated typed extended leaf');
  try
    N := FamilyBodyBytes(State.ToNodeFieldsJson) + 1
  except
    on ERuneError do
    begin
      Fail('byte-limit', AId, 'Family', 'Family fields exceed the ASCII wire budget');
      N := 0
    end
  end;
  if (Length(AId) > RuneProjectionMaxBytes - FPayloadBytes) or
    (N > RuneProjectionMaxBytes - FPayloadBytes - Length(AId)) then
    Fail('byte-limit', AId, 'Family', 'Projection family exceeds the total wire budget');
  if State.ImagePixels > UInt64(RuneProjectionMaxImagePixels) - FFamilyImagePixels then
    Fail('image-limit', AId, 'Image', 'Projection images exceed the candidate raster area budget');
  if FFamilyCount = Length(FFamilyStates) then
    SetLength(FFamilyStates, (FFamilyCount + 1) * 2);
  Result := AddNodeCore(AParent, rpkFamily, AId, AX, AY, AW, AH, AVisible, AEnabled);
  AssignBudget(Result, N);
  FFamilyStates[FFamilyCount] := State;
  Inc(FFamilyCount);
  FNodes[Result].FamilySlot := FFamilyCount;
  Inc(FFamilyImagePixels, State.ImagePixels)
end;

function TRuneProjectionDocument.AddNodeCore(AParent: Integer; AKind: TRuneProjectionKind; const AId: UnicodeString; AX, AY, AW, AH: Double; AVisible, AEnabled: Boolean): Integer;
var
  D, Bucket: Integer;
begin
  if not ValidId(AId) then
    Fail('invalid-id', AId, 'Name', 'Use a canonical ID returned by RuneProjectionId');
  if (Ord(AKind) > Ord(High(TRuneProjectionKind))) then
    Fail('unsupported-kind', AId, 'Class', 'Unknown projection kind');
  if FCount = 0 then
  begin
    if (AParent <> -1) or (AKind <> rpkForm) then
      Fail('invalid-root', AId, 'Parent', 'The first node must be the root form');
    D := 1
  end
  else
  begin
    if (AParent < 0) or (AParent >= FCount) or (AKind = rpkForm) then
      Fail('invalid-parent', AId, 'Parent', 'Expected one root and an existing parent');
    if not(FNodes[AParent].Kind in [rpkForm, rpkPanel]) then
      Fail('leaf-parent', AId, 'Parent', 'Only a form or panel can contain children');
    D := FNodes[AParent].Depth + 1
  end;
  if D > RuneProjectionMaxDepth then
    Fail('depth-limit', AId, 'Parent', 'Tree exceeds the depth limit');
  if FCount >= RuneProjectionMaxNodes then
    Fail('node-limit', AId, 'Children', 'Tree exceeds the node limit');
  if not Geometry(AX, False) or not Geometry(AY, False) or not Geometry(AW, True) or not Geometry(AH, True) then
    Fail('invalid-geometry', AId, 'Bounds', 'Expected finite bounded coordinates and nonnegative sizes');
  if (FCount + 1) * 2 > Length(FSeen) then
    GrowHash;
  Bucket := SearchId(AId);
  if FSeen[Bucket] <> 0 then
    Fail('duplicate-id', AId, 'Name', 'Case-insensitive wire ID already exists');
  if Length(AId) > RuneProjectionMaxBytes - FPayloadBytes then
    Fail('byte-limit', AId, 'Name', 'Projection payload exceeds the wire limit');
  if FCount = Length(FNodes) then
    SetLength(FNodes, (FCount + 1) * 2);
  if FResponsive and (Length(FLayouts) < Length(FNodes)) then
    SetLength(FLayouts, Length(FNodes));
  Result := FCount;
  with FNodes[Result] do
  begin
    Id := AId;
    Kind := AKind;
    X := AX;
    Y := AY;
    W := AW;
    H := AH;
    Visible := AVisible;
    Enabled := AEnabled;
    First := -1;
    Last := -1;
    Next := -1;
    Depth := D
  end;
  FSeen[Bucket] := Result + 1;
  Inc(FCount);
  Inc(FPayloadBytes, Length(AId));
  if AParent >= 0 then
  begin
    if FNodes[AParent].Last < 0 then
      FNodes[AParent].First := Result
    else
      FNodes[FNodes[AParent].Last].Next := Result;
    FNodes[AParent].Last := Result
  end
end;

procedure TRuneProjectionDocument.CheckIndex(Index: Integer);
begin
  if (Index < 0) or (Index >= FCount) then
    Fail('invalid-index', '', 'Node', 'Node index is out of range')
end;

class function TRuneProjectionButtonFace.FromFace(const Face: TRuneButtonFace): TRuneProjectionButtonFace;
begin
  Result := Default(TRuneProjectionButtonFace);
  if not Face.Present then Exit;
  SetLength(Result.FBox, 1);
  Result.FBox[0] := Face;
  Result.FJson := Face.ToJson
end;

function TRuneProjectionButtonFace.Present: Boolean;
begin Result := Length(FBox) = 1 end;

function TRuneProjectionButtonFace.Face: TRuneButtonFace;
begin
  if Present then Result := FBox[0] else Result := TRuneButtonFace.None
end;

function TRuneProjectionButtonFace.Encoded: UnicodeString;
begin
  if Present then Result := FJson else Result := ''
end;

function TRuneProjectionButtonFace.SameAs(const Other: TRuneProjectionButtonFace): Boolean;
begin
  Result := (Present = Other.Present) and (Encoded = Other.Encoded)
end;

function TRuneProjectionDocument.CopyValues: TRuneProjectionValues;
var
  I: Integer;
begin
  if (FDiagCount <> 0) or (FCount = 0) then
    raise ERuneSerializationError.Create('Cannot refresh an invalid projection');
  Result := nil;
  SetLength(Result, FCount);
  for I := 0 to FCount - 1 do
  begin
    Result[I].Id := FNodes[I].Id;
    Result[I].Kind := FNodes[I].Kind;
    Result[I].Text := FNodes[I].Text;
    Result[I].ButtonFace := FNodes[I].ButtonFace;
    Result[I].Visible := FNodes[I].Visible;
    Result[I].Enabled := FNodes[I].Enabled;
    Result[I].Checked := FNodes[I].Checked;
  end;
end;

function TRuneProjectionDocument.FamilyIndex(ANode: Integer): Integer;
begin
  Result := -1;
  if (ANode >= 0) and (ANode < FCount) and (FNodes[ANode].Kind = rpkFamily) then
    Result := FNodes[ANode].FamilySlot - 1
end;

function TRuneProjectionDocument.FamilyValue(ANode: Integer): TRuneProjectionFamilyState;
var N: Integer;
begin
  N := FamilyIndex(ANode);
  if (N < 0) or (N >= FFamilyCount) or (FDiagCount <> 0) then
    raise ERuneSerializationError.Create('Expected a validated projected family node');
  Result := FFamilyStates[N]
end;

function TRuneProjectionDocument.CopyFamilyValues: TRuneProjectionFamilyValues;
var I, N: Integer;
begin
  if (FDiagCount <> 0) or (FCount = 0) then
    raise ERuneSerializationError.Create('Cannot refresh an invalid projection');
  Result := nil;
  SetLength(Result, FFamilyCount);
  for I := 0 to FCount - 1 do
  begin
    N := FamilyIndex(I);
    if N < 0 then
      Continue;
    Result[N].NodeIndex := I;
    Result[N].Id := FNodes[I].Id;
    Result[N].State := FFamilyStates[N]
  end
end;

function TRuneProjectionDocument.CopyGeometry: TRuneProjectionGeometry;
var
  I: Integer;
begin
  if (FDiagCount <> 0) or (FCount = 0) then
    raise ERuneSerializationError.Create('Cannot copy invalid projection geometry');
  Result := nil;
  SetLength(Result, FCount);
  for I := 0 to FCount - 1 do
  begin
    Result[I].X := FNodes[I].X;
    Result[I].Y := FNodes[I].Y;
    Result[I].W := FNodes[I].W;
    Result[I].H := FNodes[I].H
  end
end;

procedure TRuneProjectionDocument.ValidateRefreshShape(Candidate: TRuneProjectionDocument; const Previous: TRuneProjectionGeometry);
type
  TIndices = array of Integer;

  TEdges = record
    L, T, R, B: Double end;

  var
    I: Integer;
    A, B: PNode;
    Original, Desired: TRuneProjectionGeometry;
    function Max0(V: Double): Double; inline;
    begin
      if V < 0 then
        Result := 0
      else
        Result := V
    end;
    function SameInsets(const X, Y: TRuneProjectionInsets): Boolean;
    begin
      Result := (X.Left = Y.Left) and (X.Top = Y.Top) and (X.Right = Y.Right) and (X.Bottom = Y.Bottom)
    end;
    function SameRect(const X, Y: TRuneProjectionRect): Boolean;

  const
    Eps = 1.0E-7; // numerical noise only; strictly below any toolkit physical pixel at an audited DPI
  begin
    Result := (Abs(X.X - Y.X) <= Eps) and (Abs(X.Y - Y.Y) <= Eps) and (Abs(X.W - Y.W) <= Eps) and (Abs(X.H - Y.H) <= Eps)
  end;
  procedure Reject(Index: Integer);
  begin
    raise ERuneSerializationError.Create('Projected source shape or static properties changed at ' + FNodes[Index].Id + '; reload the blueprint')
  end;
  function Rank(Mode: TRuneProjectionAlign): Integer;
  begin
    // The restricted modes use the same order as Rune layout/fmx.rs::ordered.
    if Mode = rpaNone then
      Exit(6);
    Result := Ord(Mode)
  end;
  function Before(U, V: Integer): Boolean;

  var
    Mode: TRuneProjectionAlign;
    D: Double;
  begin
    Mode := FLayouts[U].Align;
    if Mode <> FLayouts[V].Align then
      Exit(Rank(Mode) < Rank(FLayouts[V].Align));
    case Mode of
      rpaTop:
        D := Original[U].Y - Original[V].Y;
      rpaLeft:
        D := Original[U].X - Original[V].X;
      rpaBottom:
        D := Original[V].Y + Original[V].H - Original[U].Y - Original[U].H;
      rpaRight:
        D := Original[V].X + Original[V].W - Original[U].X - Original[U].W;
    else
      D := 0
    end;
    if D <> 0 then
      Exit(D < 0);
    if Mode in [rpaBottom, rpaRight] then
      Result := U > V
    else
      Result := U < V
  end;
  procedure Sort(var Items: TIndices; L, R: Integer);

  var
    X, Y, P, T: Integer;
  begin
    // Recurse on the smaller partition to keep stack bounded independently of docking order.
    while L < R do
    begin
      X := L;
      Y := R;
      P := Items[L + (R - L) div 2];
      repeat
        while Before(Items[X], P) do
          Inc(X);
        while Before(P, Items[Y]) do
          Dec(Y);
        if X <= Y then
        begin
          T := Items[X];
          Items[X] := Items[Y];
          Items[Y] := T;
          Inc(X);
          Dec(Y)
        end
        until X > Y;
        if Y - L < R - X then
        begin
          if L < Y then
            Sort(Items, L, Y);
          L := X
        end
        else
        begin
          if X < R then
            Sort(Items, X, R);
          R := Y
        end
      end
    end;

    function Client(const Parent: TRuneProjectionRect; const P: TRuneProjectionInsets): TEdges;
    begin
      Result.L := P.Left;
      Result.T := P.Top;
      Result.R := Parent.W - P.Right;
      Result.B := Parent.H - P.Bottom
    end;

    procedure AnchorAxis(var P, N: Double; Near, Far: Boolean; Delta: Double);
    begin
      if Far then
      begin
        if Near then
          N := Max0(N + Delta)
        else
          P := P + Delta
      end
    end;

    function Plan(Node: Integer; var E: TEdges; const Parent, Current: TRuneProjectionRect; Reserves: Boolean): TRuneProjectionRect;
    var
      M: TRuneProjectionInsets;
      W, H: Double;
      Mode: TRuneProjectionAlign;
      Edges: TRuneProjectionAnchors;
    begin
      Result := Original[Node];
      Mode := FLayouts[Node].Align;
      if Mode = rpaNone then
      begin
        Edges := FLayouts[Node].Anchors;
        AnchorAxis(Result.X, Result.W, rpaLeftEdge in Edges, rpaRightEdge in Edges, Current.W - Parent.W);
        AnchorAxis(Result.Y, Result.H, rpaTopEdge in Edges, rpaBottomEdge in Edges, Current.H - Parent.H);
        Exit
      end;
      M := FLayouts[Node].Margins;
      W := Result.W + M.Left + M.Right;
      H := Result.H + M.Top + M.Bottom;
      Result.X := E.L;
      Result.Y := E.T;
      Result.W := Max0(E.R - E.L);
      Result.H := Max0(E.B - E.T);
      case Mode of
        rpaTop:
          begin
            Result.H := H;
            if Reserves then
              E.T := E.T + H
          end;
        rpaBottom:
          begin
            Result.Y := E.B - H;
            Result.H := H;
            if Reserves then
              E.B := E.B - H
          end;
        rpaLeft:
          begin
            Result.W := W;
            if Reserves then
              E.L := E.L + W
          end;
        rpaRight:
          begin
            Result.X := E.R - W;
            Result.W := W;
            if Reserves then
              E.R := E.R - W
          end;
        rpaClient:
          ;
      end;
      Result.X := Result.X + M.Left;
      Result.Y := Result.Y + M.Top;
      Result.W := Max0(Result.W - M.Left - M.Right);
      Result.H := Max0(Result.H - M.Top - M.Bottom)
    end;

    procedure CheckRect(Node: Integer; const Expected: TRuneProjectionRect; Live: Boolean);
    var
      Hold: TRuneProjectionRect;
    begin
      if SameRect(Desired[Node], Expected) then
        Exit;
      if not Live then
      begin
        // Native hidden controls can retain their last realized bounds instead of receiving
        // ancestor layout. Never allow arbitrary geometry drift or a changed dock thickness.
        Hold := Original[Node];
        if Length(Previous) = FCount then
          Hold := Previous[Node];
        if SameRect(Desired[Node], Hold) then
          Exit
      end;
      Reject(Node)
    end;

    procedure Walk(Parent: Integer; const Current: TRuneProjectionRect; Live: Boolean);
    var
      Items: TIndices;
      N, C, J: Integer;
      OldClient, NewClient: TEdges;
      OldPlan, NewPlan, Expected: TRuneProjectionRect;
      ChildLive: Boolean;
    begin
      CheckRect(Parent, Current, Live);
      if FNodes[Parent].First < 0 then
        Exit;
      C := FNodes[Parent].First;
      N := 0;
      while C >= 0 do
      begin
        Inc(N);
        C := FNodes[C].Next
      end;
      SetLength(Items, N);
      C := FNodes[Parent].First;
      J := 0;
      while C >= 0 do
      begin
        Items[J] := C;
        Inc(J);
        C := FNodes[C].Next
      end;
      Sort(Items, 0, N - 1);
      OldClient := Client(Original[Parent], FLayouts[Parent].Padding);
      NewClient := Client(Current, FLayouts[Parent].Padding);
      for J := 0 to N - 1 do
      begin
        C := Items[J];
        OldPlan := Plan(C, OldClient, Original[Parent], Original[Parent], FNodes[C].Visible);
        NewPlan := Plan(C, NewClient, Original[Parent], Current, Candidate.FNodes[C].Visible);
        if (FLayouts[C].Align <> rpaNone) and not FNodes[C].Visible and Candidate.FNodes[C].Visible then
          Expected := NewPlan
        else
        begin
          Expected.X := Original[C].X + (NewPlan.X - OldPlan.X);
          Expected.Y := Original[C].Y + (NewPlan.Y - OldPlan.Y);
          Expected.W := Max0(Original[C].W + (NewPlan.W - OldPlan.W));
          Expected.H := Max0(Original[C].H + (NewPlan.H - OldPlan.H));
        end;
        ChildLive := Live and Candidate.FNodes[C].Visible;
        Walk(C, Expected, ChildLive)
      end
    end;
    begin
      if (Candidate = nil) or (FDiagCount <> 0) or (Candidate.FDiagCount <> 0) or (FCount = 0) or (FCount <> Candidate.FCount) or (FResponsive <> Candidate.FResponsive) or
        ((Length(Previous) <> 0) and (Length(Previous) <> FCount)) then
        raise ERuneSerializationError.Create('Projected source shape or static properties changed; reload the blueprint');
      if FResponsive then
        Candidate.ValidateResponsive;
      for I := 0 to FCount - 1 do
      begin
        A := @FNodes[I];
        B := @Candidate.FNodes[I];
        if (A^.Kind <> B^.Kind) or (A^.Id <> B^.Id) or (A^.SourceName <> B^.SourceName) or (A^.SourcePath <> B^.SourcePath) or (A^.First <> B^.First) or (A^.Last <> B^.Last) or (A^.Next <> B^.Next) or
          (A^.Depth <> B^.Depth) or (A^.Placeholder <> B^.Placeholder) or (A^.ReadOnly <> B^.ReadOnly) or (A^.MaxLength <> B^.MaxLength) or (A^.TrackPointer <> B^.TrackPointer) then
          Reject(I);
        if (A^.Kind = rpkFamily) and not FFamilyStates[A^.FamilySlot - 1].SameShape(Candidate.FFamilyStates[B^.FamilySlot - 1]) then
          Reject(I);
        if FResponsive then
        begin
          if (FLayouts[I].Align <> Candidate.FLayouts[I].Align) or (FLayouts[I].Anchors <> Candidate.FLayouts[I].Anchors) or (FLayouts[I].HasLayout <> Candidate.FLayouts[I].HasLayout) or
            (FLayouts[I].HasPadding <> Candidate.FLayouts[I].HasPadding) or (FLayouts[I].HasMargins <> Candidate.FLayouts[I].HasMargins) or
            not SameInsets(FLayouts[I].Padding, Candidate.FLayouts[I].Padding) or not SameInsets(FLayouts[I].Margins, Candidate.FLayouts[I].Margins) then
            Reject(I)
        end
      end;
      if not FResponsive then
        Exit;
      Original := CopyGeometry;
      Desired := Candidate.CopyGeometry;
      // The canonical Rune tree is immutable. Validate that the desired toolkit rectangles are
      // exactly the corresponding visibility-only reflow; never install a new reference rectangle.
      Walk(0, Original[0], True)
    end;

    function TRuneProjectionDocument.GetTextBytes(Index: Integer; const Value: UnicodeString): Integer;
    var
      I, C: Integer;
    begin
      if Length(Value) > RuneProjectionMaxBytes then
        Fail('byte-limit', FNodes[Index].Id, 'Text', 'Text exceeds the wire limit');
      I := 1;
      Result := 0;
      while I <= Length(Value) do
      begin
        C := Ord(Value[I]);
        Inc(I);
        if C = 0 then
          Fail('invalid-text', FNodes[Index].Id, 'Text', 'Embedded NUL is not supported');
        if (C >= $D800) and (C <= $DFFF) then
        begin
          if (C > $DBFF) or (I > Length(Value)) or (Ord(Value[I]) < $DC00) or (Ord(Value[I]) > $DFFF) then
            Fail('invalid-text', FNodes[Index].Id, 'Text', 'Unpaired UTF-16 surrogate');
          Inc(I);
          Inc(Result, 12)
        end
        else
          case C of
            34, 92:
              Inc(Result, 2);
            1 .. 31, 127 .. $D7FF, $E000 .. $FFFF:
              Inc(Result, 6);
          else
            Inc(Result)
          end;
        if Result > RuneProjectionMaxBytes then
          Fail('byte-limit', FNodes[Index].Id, 'Text', 'Escaped text exceeds the wire limit')
      end
    end;

    procedure TRuneProjectionDocument.AssignBudget(Index, NewSize: Integer);
    var
      Base: Integer;
    begin
      Base := FPayloadBytes - FNodes[Index].TextBytes;
      if NewSize > RuneProjectionMaxBytes - Base then
        Fail('byte-limit', FNodes[Index].Id, 'Text', 'Projection payload exceeds the wire limit');
      FPayloadBytes := Base + NewSize;
      FNodes[Index].TextBytes := NewSize
    end;

    procedure TRuneProjectionDocument.SetSource(ANode: Integer; const AName, APath: UnicodeString);
    var
      Base, N: Integer;
    begin
      CheckIndex(ANode);
      if (Length(AName) > RuneProjectionMaxId) or (Length(APath) > RuneProjectionMaxId) then
        Fail('source-limit', FNodes[ANode].Id, 'Path', 'Source identity exceeds the limit');
      try
        WireEncode(AName);
        WireEncode(APath)
      except
        on ERuneProtocolError do
          Fail('invalid-source', FNodes[ANode].Id, 'Path', 'Invalid Unicode in source identity')
      end;
      with FNodes[ANode] do
      begin
        Base := FSourceUnits - Length(SourceName) - Length(SourcePath);
        N := Length(AName) + Length(APath);
        if N > (RuneProjectionMaxBytes div 2) - Base then
          Fail('source-limit', Id, 'Path', 'Source index exceeds the limit');
        FSourceUnits := Base + N;
        SourceName := AName;
        SourcePath := APath
      end
    end;

    function TRuneProjectionDocument.FindWireId(const AId: UnicodeString): Integer;
    var
      Slot: Integer;
    begin
      Result := -1;
      if (FCount = 0) or not ValidId(AId) then
        Exit;
      Slot := FSeen[SearchId(AId)] - 1;
      if (Slot >= 0) and (FNodes[Slot].Id = AId) then
        Result := Slot
    end;

    function TRuneProjectionDocument.SourceInfo(ANode: Integer): TRuneProjectionSource;
    begin
      if (ANode < 0) or (ANode >= FCount) then
        raise ERangeError.Create('Invalid projection source index');
      with FNodes[ANode] do
      begin
        Result.WireId := Id;
        Result.SourceName := SourceName;
        Result.SourcePath := SourcePath
      end
    end;

    procedure TRuneProjectionDocument.SetCaption(ANode: Integer; const AText: UnicodeString);
    var N: Integer; AFace: TRuneButtonFace;
    begin
      CheckIndex(ANode);
      if not(FNodes[ANode].Kind in [rpkLabel, rpkButton, rpkCheckBox]) then
        Fail('invalid-property', FNodes[ANode].Id, 'Caption', 'This node has no caption');
      N := GetTextBytes(ANode, AText);
      if FNodes[ANode].ButtonFace.Present then
      begin
        AFace := FNodes[ANode].ButtonFace.Face;
        try AFace.ValidateCaption(AText) except
          on ERuneError do Fail('invalid-button-face', FNodes[ANode].Id, 'Caption', 'Invalid button face caption')
        end;
        Inc(N, FamilyBodyBytes(FNodes[ANode].ButtonFace.Encoded) + Length(',"button_face":{}'))
      end;
      AssignBudget(ANode, N);
      FNodes[ANode].Text := AText
    end;

    procedure TRuneProjectionDocument.SetButton(ANode: Integer; const AText: UnicodeString; const Face: TRuneButtonFace);
    var N, NextCount: Integer; Next: TRuneProjectionButtonFace;
    begin
      CheckIndex(ANode);
      if FNodes[ANode].Kind <> rpkButton then
        Fail('invalid-property', FNodes[ANode].Id, 'ButtonFace', 'Expected an ordinary button');
      NextCount := FButtonFaceCount;
      if FNodes[ANode].ButtonFace.Present then Dec(NextCount);
      if Face.Present then Inc(NextCount);
      if NextCount > 4096 then
        Fail('byte-limit', FNodes[ANode].Id, 'ButtonFace', 'Too many authored button faces');
      N := GetTextBytes(ANode, AText);
      if Face.Present and (Length(WireEncode(FNodes[ANode].Id)) > 256) then
        Fail('invalid-button-face', FNodes[ANode].Id, 'ButtonFace', 'Artwork requires an ID of at most 256 UTF-8 bytes');
      try
        Face.ValidateCaption(AText);
        Next := TRuneProjectionButtonFace.FromFace(Face);
        if Next.Present then Inc(N, FamilyBodyBytes(Next.Encoded) + Length(',"button_face":{}'))
      except
        on ERuneError do Fail('invalid-button-face', FNodes[ANode].Id, 'ButtonFace', 'Invalid authored button artwork or caption')
      end;
      // Validate the final combined caption + actual ASCII-escaped body budget
      // before changing either value or the face count.
      AssignBudget(ANode, N);
      FNodes[ANode].Text := AText;
      FNodes[ANode].ButtonFace := Next;
      FButtonFaceCount := NextCount
    end;

    procedure TRuneProjectionDocument.SetEdit(ANode: Integer; const AText, APlaceholder: UnicodeString; AReadOnly: Boolean; AMaxLength: Cardinal);
    var
      N: Integer;
    begin
      CheckIndex(ANode);
      if FNodes[ANode].Kind <> rpkEdit then
        Fail('invalid-property', FNodes[ANode].Id, 'Text', 'Expected an unprotected edit');
      if (Pos(#13, AText) <> 0) or (Pos(#10, AText) <> 0) or (Pos(#13, APlaceholder) <> 0) or (Pos(#10, APlaceholder) <> 0) then
        Fail('multiline-edit', FNodes[ANode].Id, 'Text', 'A single-line edit and its placeholder cannot contain CR or LF');
      if AMaxLength > Cardinal(High(Integer)) then
        Fail('invalid-limit', FNodes[ANode].Id, 'MaxLength', 'Edit length exceeds the bridge limit');
      if (AMaxLength <> 0) and (Cardinal(Length(AText)) > AMaxLength) then
        Fail('invalid-limit', FNodes[ANode].Id, 'MaxLength', 'Initial text exceeds its UTF-16 length limit');
      N := GetTextBytes(ANode, AText) + GetTextBytes(ANode, APlaceholder);
      AssignBudget(ANode, N);
      with FNodes[ANode] do
      begin
        Text := AText;
        Placeholder := APlaceholder;
        ReadOnly := AReadOnly;
        MaxLength := AMaxLength
      end
    end;

    function RuneProjectionEmptyNotifyPayload(const Payload: UnicodeString): Boolean;
    var
      I, N: Integer;
      procedure SkipSpace;
      begin
        while I <= N do
          case Ord(Payload[I]) of
            9, 10, 13, 32:
              Inc(I)
          else
            Break
          end
      end;

    begin
      Result := False;
      if (Length(Payload) < 2) or (Length(Payload) > RuneProjectionMaxBytes) then
        Exit;
      N := Length(Payload);
      I := 1;
      SkipSpace;
      if (I > N) or (Payload[I] <> '{') then
        Exit;
      Inc(I);
      SkipSpace;
      if (I > N) or (Payload[I] <> '}') then
        Exit;
      Inc(I);
      SkipSpace;
      Result := I > N;
    end;

    procedure TRuneProjectionDocument.SetTrackPointer(ANode: Integer; AValue: Boolean);
    begin
      CheckIndex(ANode);
      if AValue and not(FNodes[ANode].Kind in [rpkLabel, rpkButton, rpkEdit, rpkCheckBox]) then
        Fail('invalid-property', FNodes[ANode].Id, 'TrackPointer', 'Native container hover differs from Rune descendant hover');
      FNodes[ANode].TrackPointer := AValue
    end;

    procedure TRuneProjectionDocument.SetChecked(ANode: Integer; AValue: Boolean);
    begin
      CheckIndex(ANode);
      if FNodes[ANode].Kind <> rpkCheckBox then
        Fail('invalid-property', FNodes[ANode].Id, 'Checked', 'Expected a two-state checkbox');
      FNodes[ANode].Checked := AValue
    end;

    type
      TJsonSink = record
        Data: UnicodeString;
        Count: Integer;
        procedure Reserve(N: Integer);
        procedure Put(const S: UnicodeString);
        procedure Quoted(const S: UnicodeString);
        procedure FamilyBody(const Fields: UnicodeString);
      end;

    procedure TJsonSink.Reserve(N: Integer);
    var
      Need, Cap: Integer;
    begin
      if N > RuneProjectionMaxBytes - Count then
        raise ERuneSerializationError.Create('byte-limit: JSON exceeds the 16 MiB bridge limit');
      Need := Count + N;
      if Need <= Length(Data) then
        Exit;
      Cap := Length(Data) * 2;
      if Cap < 256 then
        Cap := 256;
      if Cap < Need then
        Cap := Need;
      if Cap > RuneProjectionMaxBytes then
        Cap := RuneProjectionMaxBytes;
      SetLength(Data, Cap)
    end;

    procedure TJsonSink.Put(const S: UnicodeString);
    var
      N: Integer;
    begin
      N := Length(S);
      if N = 0 then
        Exit;
      Reserve(N);
      Move(S[1], Data[Count + 1], N * SizeOf(WideChar));
      Inc(Count, N)
    end;

    procedure TJsonSink.Quoted(const S: UnicodeString);
    var
      I, C, J: Integer;
    begin
      Put('"');
      for I := 1 to Length(S) do
      begin
        C := Ord(S[I]);
        if (C >= 32) and (C < 127) and (C <> 34) and (C <> 92) then
        begin
          Reserve(1);
          Inc(Count);
          Data[Count] := WideChar(C)
        end
        else if (C = 34) or (C = 92) then
        begin
          Reserve(2);
          Data[Count + 1] := '\';
          Data[Count + 2] := WideChar(C);
          Inc(Count, 2)
        end
        else
        begin
          Reserve(6);
          Data[Count + 1] := '\';
          Data[Count + 2] := 'u';
          for J := 0 to 3 do
            Data[Count + 3 + J] := Hex[1 + ((C shr ((3 - J) * 4)) and 15)];
          Inc(Count, 6)
        end
      end;
      Put('"')
    end;

    procedure TJsonSink.FamilyBody(const Fields: UnicodeString);
    var
      I, C, J: Integer;
    begin
      Reserve(FamilyBodyBytes(Fields));
      for I := 2 to Length(Fields) - 1 do
      begin
        C := Ord(Fields[I]);
        if C < 127 then
        begin
          Inc(Count);
          Data[Count] := WideChar(C)
        end
        else
        begin
          Data[Count + 1] := '\';
          Data[Count + 2] := 'u';
          for J := 0 to 3 do
            Data[Count + 3 + J] := Hex[1 + ((C shr ((3 - J) * 4)) and 15)];
          Inc(Count, 6)
        end
      end
    end;

    function TRuneProjectionDocument.ToJson: UnicodeString;
    var
      S: TJsonSink;
      FS: TFormatSettings;
      D: TRuneProjectionDiagnostic;
      function Num(V: Double): UnicodeString;
      begin
        if V = 0 then
          Result := '0'
        else
          Result := UnicodeString(FloatToStr(V, FS))
      end;
      procedure BoolValue(B: Boolean);
      begin
        if B then
          S.Put('true')
        else
          S.Put('false')
      end;
      procedure PutInsets(const V: TRuneProjectionInsets);
      begin
        S.Put('{"left":');
        S.Put(Num(V.Left));
        S.Put(',"top":');
        S.Put(Num(V.Top));
        S.Put(',"right":');
        S.Put(Num(V.Right));
        S.Put(',"bottom":');
        S.Put(Num(V.Bottom));
        S.Put('}')
      end;
      procedure Node(I: Integer);
      var
        K: Integer;
      begin
        with FNodes[I] do
        begin
          S.Put('{"name":');
          S.Quoted(Id);
          if Kind = rpkFamily then
          begin
            S.Put(',');
            S.FamilyBody(FFamilyStates[FamilySlot - 1].ToNodeFieldsJson)
          end
          else
          begin
            S.Put(',"kind":');
            S.Quoted(WireKind[Kind])
          end;
          S.Put(',"x":');
          S.Put(Num(X));
          S.Put(',"y":');
          S.Put(Num(Y));
          S.Put(',"w":');
          S.Put(Num(W));
          S.Put(',"h":');
          S.Put(Num(H));
          S.Put(',"visible":');
          BoolValue(Visible);
          S.Put(',"enabled":');
          BoolValue(Enabled);
          if TrackPointer then
            S.Put(',"track_pointer":true');
          if FResponsive then
            with FLayouts[I] do
            begin
              if I = 0 then
                S.Put(',"fmx_layout":true')
              else
              begin
                S.Put(',"align":');
                S.Quoted(WireAlign[Align]);
                S.Put(',"anchors":{"left":');
                BoolValue(rpaLeftEdge in Anchors);
                S.Put(',"top":');
                BoolValue(rpaTopEdge in Anchors);
                S.Put(',"right":');
                BoolValue(rpaRightEdge in Anchors);
                S.Put(',"bottom":');
                BoolValue(rpaBottomEdge in Anchors);
                S.Put('}')
              end;
              if HasPadding then
              begin
                S.Put(',"padding":');
                PutInsets(Padding)
              end;
              if HasMargins then
              begin
                S.Put(',"margins":');
                PutInsets(Margins)
              end
            end;
          if Kind in [rpkButton, rpkLabel, rpkEdit, rpkCheckBox] then
          begin
            S.Put(',"text":');
            S.Quoted(Text)
          end;
          if ButtonFace.Present then
          begin
            S.Put(',"button_face":{');
            S.FamilyBody(ButtonFace.Encoded);
            S.Put('}')
          end;
          if Kind = rpkEdit then
          begin
            S.Put(',"placeholder":');
            S.Quoted(Placeholder);
            S.Put(',"read_only":');
            BoolValue(ReadOnly);
            if MaxLength <> 0 then
            begin
              S.Put(',"max_length":');
              S.Put(UnicodeString(IntToStr(Int64(MaxLength))))
            end
          end;
          if Kind = rpkCheckBox then
          begin
            S.Put(',"value":');
            if Checked then
              S.Put('1')
            else
              S.Put('0')
          end;
          K := First;
          if K <> -1 then
          begin
            S.Put(',"children":[');
            while K <> -1 do
            begin
              Node(K);
              K := FNodes[K].Next;
              if K <> -1 then
                S.Put(',')
            end;
            S.Put(']')
          end;
          S.Put('}')
        end
      end;

    begin
      if FDiagCount > 0 then
      begin
        D := FDiagnostics[0];
        raise ERuneSerializationError.Create(D.Code + ' [' + Copy(D.Path, 1, 256) + ']: ' + D.MessageText)
      end;
      if FCount = 0 then
        Fail('empty-tree', '', 'Root', 'Cannot publish an empty projection');
      if FResponsive then
        ValidateResponsive;
{$IFDEF FPC}FS := DefaultFormatSettings; {$ELSE}FS := TFormatSettings.Create; {$ENDIF}
      FS.DecimalSeparator := '.';
      FS.ThousandSeparator := #0;
      S.Count := 0;
      try
        Node(0)
      except
        on E: ERuneSerializationError do
        begin
          Reject('byte-limit', FNodes[0].Id, '', '', 'Serialized JSON exceeds its limit');
          raise
        end
      end;
      SetLength(S.Data, S.Count);
      Result := S.Data
    end;

end.