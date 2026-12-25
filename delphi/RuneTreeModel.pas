// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTreeModel;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  SysUtils, Generics.Collections,
{$ELSE}
  System.SysUtils, System.Generics.Collections,
{$ENDIF}
  RuneErrors, RuneBindingJson, RuneWireUtf8, RuneTableModel;

type
  /// <summary>A typed owner-outline declaration or identity is invalid.</summary>
  ERuneTreeModelError = class(ERuneError);

  /// <summary>Exact generation and revision of a bounded owner tree.</summary>
  TRuneTreeVersion = TRuneTableVersion;
  /// <summary>Stable occurrence identity, not caption, index, pointer or shared object ID.</summary>
  /// <remarks>Uses the same validated opaque/Signed/Unsigned/Text factories as the table key.</remarks>
  TRuneTreeKey = TRuneTableKey;
  /// <summary>Preserve, clear or select an exact reachable occurrence.</summary>
  TRuneTreeSelection = TRuneTableSelection;

  /// <summary>Authoritative branch state; no synthetic child represents a continuation.</summary>
  TRuneTreeChildKind = (rtcLeaf, rtcUnloaded, rtcComplete, rtcPartial, rtcLoading);

  /// <summary>Explicit source branch state and optional opaque continuation/request identities.</summary>
  TRuneTreeChildren = record
    Kind: TRuneTreeChildKind;
    Request, Continuation: TRuneTreeKey;
    HasContinuation: Boolean;
    /// <summary>Leaf; cannot have or expand children.</summary>
    class function Leaf: TRuneTreeChildren; static;
    /// <summary>An unexpanded branch whose children have not been loaded.</summary>
    class function Unloaded: TRuneTreeChildren; static;
    /// <summary>A complete branch, including a legitimately empty folder.</summary>
    class function Complete: TRuneTreeChildren; static;
    /// <summary>A loaded partial branch with an opaque next-page cursor.</summary>
    class function Partial(const Cursor: TRuneTreeKey): TRuneTreeChildren; static;
    /// <summary>Owner-issued initial load request with explicit null continuation.</summary>
    class function Loading(const RequestId: TRuneTreeKey): TRuneTreeChildren; static;
    /// <summary>Owner-issued additional page request for an exact continuation.</summary>
    class function LoadingPage(const RequestId, Cursor: TRuneTreeKey): TRuneTreeChildren; static;
  end;

  /// <summary>One ordered owner occurrence with explicit parent and branch metadata.</summary>
  TRuneTreeNode = record
    Key, ParentKey: TRuneTreeKey;
    HasParent: Boolean;
    Caption: string;
    Enabled, HasChildren, Expanded: Boolean;
    Children: TRuneTreeChildren;
    /// <summary>Create a root occurrence; parent is explicitly absent.</summary>
    class function Root(const AKey: TRuneTreeKey; const ACaption: string;
      const AChildren: TRuneTreeChildren; AExpanded: Boolean = False;
      AEnabled: Boolean = True): TRuneTreeNode; static;
    /// <summary>Create an occurrence beneath an exactly identified prior parent.</summary>
    class function Child(const AKey, AParent: TRuneTreeKey; const ACaption: string;
      const AChildren: TRuneTreeChildren; AExpanded: Boolean = False;
      AEnabled: Boolean = True): TRuneTreeNode; static;
  end;

  /// <summary>Parent-before-child declarations; siblings use source order.</summary>
  TRuneTreeNodes = array of TRuneTreeNode;

  /// <summary>Bounded complete loaded outline and explicit selection policy.</summary>
  TRuneTreeSnapshot = record
    Nodes: TRuneTreeNodes;
    Selection: TRuneTreeSelection;
    /// <summary>Detach the node array for independent edits.</summary>
    function Clone: TRuneTreeSnapshot;
    /// <summary>Find an exact occurrence, or return -1.</summary>
    function NodeIndex(const Key: TRuneTreeKey): Integer;
  end;

  /// <summary>Exact owner-issued asynchronous page identity, not a host's current revision.</summary>
  TRuneTreePageReceipt = record
    Expected: TRuneTreeVersion;
    ParentKey, Request, Continuation: TRuneTreeKey;
    HasContinuation: Boolean;
    /// <summary>Check nonzero version and exact fields with nullable cursor consistency.</summary>
    function Valid: Boolean;
    /// <summary>Compare the complete valid receipt, including prior version and continuation.</summary>
    function Matches(const Other: TRuneTreePageReceipt): Boolean;
  end;
  /// <summary>Ordered complete receipt identities, never deduplicated by token alone.</summary>
  TRuneTreePageReceipts = array of TRuneTreePageReceipt;

  /// <summary>Complete accepted publication output: exact prior retirements and new pending receipts.</summary>
  TRuneTreePublication = record
    Version: TRuneTreeVersion;
    Retired, Current: TRuneTreePageReceipts;
    /// <summary>Detach both receipt arrays for the owner registry.</summary>
    function Clone: TRuneTreePublication;
  end;

  /// <summary>Detached authoritative readback including the actual current input interval.</summary>
  TRuneTreeState = record
    Version: TRuneTreeVersion;
    Scope: UInt64;
    Interactive: Boolean;
    Snapshot: TRuneTreeSnapshot;
    Pending: TRuneTreePageReceipts;
    /// <summary>Detach the source and pending receipt arrays.</summary>
    function Clone: TRuneTreeState;
  end;

/// <summary>Validate finite hierarchy, explicit branch state and eligible selection.</summary>
/// <remarks>Does not dispatch a source action, perform a query or mutate the owner.</remarks>
procedure ValidateRuneTreeSnapshot(const Snapshot: TRuneTreeSnapshot);
/// <summary>Encode a fresh bounded owner-tree installation, not an owner action.</summary>
function RuneTreeInstallJson(const Snapshot: TRuneTreeSnapshot): string;
/// <summary>Encode a complete detached replacement at the exact known version.</summary>
function RuneTreeReplaceJson(const Expected: TRuneTreeVersion;
  const Snapshot: TRuneTreeSnapshot): string;
/// <summary>Encode a full detached completion for the exact previously issued page receipt.</summary>
function RuneTreeCompletePageJson(const Receipt: TRuneTreePageReceipt;
  const Snapshot: TRuneTreeSnapshot): string;
/// <summary>Decode bounded publication and validate receipt shapes/versions/uniqueness.</summary>
/// <remarks>The controller must compare the entire prior accepted registry to attest retirement completeness.</remarks>
function ReadRuneTreePublication(const Json: string): TRuneTreePublication;
/// <summary>Decode exact bounded owner state and verify all pending receipts against the outline.</summary>
function ReadRuneTreeState(const Json: string): TRuneTreeState;

implementation

const
  MaxNodes = 4096;
  MaxDepth = 64;
  MaxLabelBytes = 4096;
  MaxInputBytes = 16 * 1024 * 1024;
  MaxSnapshotBytes = MaxInputBytes - 1024;

procedure Bad(const Why: string);
begin
  raise ERuneTreeModelError.Create(Why)
end;

procedure Protocol(const Why: string);
begin
  raise ERuneProtocolError.Create('Owner tree: ' + Why)
end;

procedure RequireKey(const K: TRuneTreeKey);
var Checked: TRuneTreeKey;
begin
  if not K.Valid then Bad('Missing stable tree occurrence or source token');
  Checked := TRuneTreeKey.FromWire(K.Wire);
  if not Checked.Matches(K) then Bad('Invalid exact tree identity')
end;

procedure RequireAbsentKey(const K: TRuneTreeKey);
begin
  if K.Valid then Bad('An absent tree field cannot carry an identity')
end;

procedure RequireLabel(const S: string);
begin
  if (Length(S) > MaxLabelBytes) or (Length(WireEncode(S)) > MaxLabelBytes) or
     (Pos(#10, S) <> 0) or (Pos(#13, S) <> 0) then
    Bad('Tree caption must fit 4096 UTF-8 bytes and one line')
end;

procedure CheckChildren(const C: TRuneTreeChildren);
begin
  case C.Kind of
    rtcLeaf, rtcUnloaded, rtcComplete:
      begin
        RequireAbsentKey(C.Request);
        if C.HasContinuation then Bad('Unexpected tree continuation');
        RequireAbsentKey(C.Continuation)
      end;
    rtcPartial:
      begin
        RequireAbsentKey(C.Request);
        if not C.HasContinuation then Bad('Partial branch requires continuation');
        RequireKey(C.Continuation)
      end;
    rtcLoading:
      begin
        RequireKey(C.Request);
        if C.HasContinuation then RequireKey(C.Continuation)
        else RequireAbsentKey(C.Continuation)
      end
  else Bad('Unknown branch state')
  end
end;

class function TRuneTreeChildren.Leaf: TRuneTreeChildren;
begin
  Result := Default(TRuneTreeChildren);
  Result.Kind := rtcLeaf
end;

class function TRuneTreeChildren.Unloaded: TRuneTreeChildren;
begin
  Result := Leaf;
  Result.Kind := rtcUnloaded
end;

class function TRuneTreeChildren.Complete: TRuneTreeChildren;
begin
  Result := Leaf;
  Result.Kind := rtcComplete
end;

class function TRuneTreeChildren.Partial(const Cursor: TRuneTreeKey): TRuneTreeChildren;
begin
  RequireKey(Cursor);
  Result := Leaf;
  Result.Kind := rtcPartial;
  Result.HasContinuation := True;
  Result.Continuation := Cursor
end;

class function TRuneTreeChildren.Loading(const RequestId: TRuneTreeKey): TRuneTreeChildren;
begin
  RequireKey(RequestId);
  Result := Leaf;
  Result.Kind := rtcLoading;
  Result.Request := RequestId
end;

class function TRuneTreeChildren.LoadingPage(const RequestId, Cursor: TRuneTreeKey): TRuneTreeChildren;
begin
  RequireKey(Cursor);
  Result := Loading(RequestId);
  Result.HasContinuation := True;
  Result.Continuation := Cursor
end;

class function TRuneTreeNode.Root(const AKey: TRuneTreeKey; const ACaption: string;
  const AChildren: TRuneTreeChildren; AExpanded, AEnabled: Boolean): TRuneTreeNode;
begin
  RequireKey(AKey);
  RequireLabel(ACaption);
  CheckChildren(AChildren);
  if AExpanded and (AChildren.Kind in [rtcLeaf, rtcUnloaded]) then
    Bad('Leaf or unloaded branch cannot be expanded');
  Result := Default(TRuneTreeNode);
  Result.Key := AKey;
  Result.Caption := ACaption;
  Result.Children := AChildren;
  Result.HasChildren := AChildren.Kind <> rtcLeaf;
  Result.Expanded := AExpanded;
  Result.Enabled := AEnabled
end;

class function TRuneTreeNode.Child(const AKey, AParent: TRuneTreeKey;
  const ACaption: string; const AChildren: TRuneTreeChildren;
  AExpanded, AEnabled: Boolean): TRuneTreeNode;
begin
  RequireKey(AParent);
  Result := Root(AKey, ACaption, AChildren, AExpanded, AEnabled);
  Result.HasParent := True;
  Result.ParentKey := AParent
end;

function TRuneTreeSnapshot.Clone: TRuneTreeSnapshot;
begin
  Result := Self;
  Result.Nodes := Copy(Nodes, 0, Length(Nodes))
end;

function TRuneTreeSnapshot.NodeIndex(const Key: TRuneTreeKey): Integer;
var I: Integer;
begin
  for I := 0 to High(Nodes) do
    if Nodes[I].Key.Matches(Key) then Exit(I);
  Result := -1
end;

function TRuneTreePageReceipt.Valid: Boolean;
begin
  Result := Expected.Valid and ParentKey.Valid and Request.Valid and
    ((HasContinuation and Continuation.Valid) or
     (not HasContinuation and not Continuation.Valid))
end;

function TRuneTreePageReceipt.Matches(const Other: TRuneTreePageReceipt): Boolean;
begin
  Result := Valid and Other.Valid and Expected.Matches(Other.Expected) and
    ParentKey.Matches(Other.ParentKey) and Request.Matches(Other.Request) and
    (HasContinuation = Other.HasContinuation) and
    ((not HasContinuation) or Continuation.Matches(Other.Continuation))
end;

function TRuneTreePublication.Clone: TRuneTreePublication;
begin
  Result := Self;
  Result.Retired := Copy(Retired, 0, Length(Retired));
  Result.Current := Copy(Current, 0, Length(Current))
end;

function TRuneTreeState.Clone: TRuneTreeState;
begin
  Result := Self;
  Result.Snapshot := Snapshot.Clone;
  Result.Pending := Copy(Pending, 0, Length(Pending))
end;

procedure ValidateRuneTreeSnapshot(const Snapshot: TRuneTreeSnapshot);
var
  Ids: TDictionary<string, Integer>;
  Requests: TDictionary<string, Boolean>;
  Depth, ChildCount: TArray<Integer>;
  Visible: TArray<Boolean>;
  N: TRuneTreeNode;
  I, P: Integer;
begin
  if Length(Snapshot.Nodes) > MaxNodes then Bad('Owner tree allows at most 4096 loaded nodes');
  SetLength(Depth, Length(Snapshot.Nodes));
  SetLength(ChildCount, Length(Snapshot.Nodes));
  SetLength(Visible, Length(Snapshot.Nodes));
  Ids := TDictionary<string, Integer>.Create;
  try
    Requests := TDictionary<string, Boolean>.Create;
    try
      for I := 0 to High(Snapshot.Nodes) do
      begin
        N := Snapshot.Nodes[I];
        RequireKey(N.Key);
        RequireLabel(N.Caption);
        CheckChildren(N.Children);
        if Ids.ContainsKey(N.Key.Wire) then Bad('Duplicate tree occurrence');
        if N.HasChildren <> (N.Children.Kind <> rtcLeaf) then Bad('Inconsistent branch flag');
        if N.Expanded and (N.Children.Kind in [rtcLeaf, rtcUnloaded]) then
          Bad('Leaf or unloaded branch cannot be expanded');
        if N.Children.Kind = rtcLoading then
        begin
          if Requests.ContainsKey(N.Children.Request.Wire) then Bad('Duplicate pending request');
          Requests.Add(N.Children.Request.Wire, True)
        end;
        if N.HasParent then
        begin
          RequireKey(N.ParentKey);
          if not Ids.TryGetValue(N.ParentKey.Wire, P) then Bad('Parent must precede child');
          if not Snapshot.Nodes[P].HasChildren then Bad('A leaf cannot have children');
          Depth[I] := Depth[P] + 1;
          if Depth[I] > MaxDepth then Bad('Owner tree depth exceeds 64');
          Inc(ChildCount[P]);
          Visible[I] := Visible[P] and Snapshot.Nodes[P].Expanded
        end
        else
        begin
          RequireAbsentKey(N.ParentKey);
          Depth[I] := 0;
          Visible[I] := True
        end;
        Ids.Add(N.Key.Wire, I)
      end;
      for I := 0 to High(Snapshot.Nodes) do
        if (ChildCount[I] > 0) and
           ((Snapshot.Nodes[I].Children.Kind = rtcUnloaded) or
            ((Snapshot.Nodes[I].Children.Kind = rtcLoading) and
             not Snapshot.Nodes[I].Children.HasContinuation)) then
          Bad('Initial unloaded branch cannot contain loaded children');
      case Snapshot.Selection.Kind of
        rtsKeep, rtsClear: RequireAbsentKey(Snapshot.Selection.Key);
        rtsKey:
          begin
            RequireKey(Snapshot.Selection.Key);
            if not Ids.TryGetValue(Snapshot.Selection.Key.Wire, I) then
              Bad('Selected occurrence is unknown');
            if not Visible[I] or not Snapshot.Nodes[I].Enabled then
              Bad('Selected occurrence is not eligible')
          end
      else Bad('Unknown tree selection policy')
      end
    finally
      Requests.Free
    end
  finally
    Ids.Free
  end
end;

type
  TTreeWriter = class
  private
    B: TRuneJsonBuilder;
    FBytes: Integer;
    procedure Reserve(N: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const Ascii: string);
    procedure Quote(const Value: string);
    function Finish: string;
    property ByteCount: Integer read FBytes;
  end;

constructor TTreeWriter.Create;
begin
  inherited Create;
  B := TRuneJsonBuilder.Create
end;

destructor TTreeWriter.Destroy;
begin
  B.Free;
  inherited
end;

procedure TTreeWriter.Reserve(N: Integer);
begin
  if (N < 0) or (N > MaxInputBytes - FBytes) then Bad('Tree patch exceeds UTF-8 envelope');
  Inc(FBytes, N)
end;

procedure TTreeWriter.Add(const Ascii: string);
var I: Integer;
begin
  for I := 1 to Length(Ascii) do
    if Ord(Ascii[I]) > 127 then Bad('Non-ASCII internal tree grammar literal');
  Reserve(Length(Ascii));
  B.Append(Ascii)
end;

procedure TTreeWriter.Quote(const Value: string);
begin
  Reserve(RuneBindingQuotedBytes(Value));
  B.Append(RuneBindingQuote(Value))
end;

function TTreeWriter.Finish: string;
begin
  Result := B.Value
end;

function BoolText(V: Boolean): string;
begin
  if V then Result := 'true' else Result := 'false'
end;

procedure WriteVersion(W: TTreeWriter; const V: TRuneTreeVersion);
begin
  if not V.Valid then Bad('Invalid exact tree version');
  W.Add('{"generation":' + string(UIntToStr(V.Generation)) +
    ',"revision":' + string(UIntToStr(V.Revision)) + '}')
end;

procedure WriteNullableKey(W: TTreeWriter; Present: Boolean; const K: TRuneTreeKey);
begin
  if Present then
  begin
    RequireKey(K);
    W.Quote(K.Wire)
  end
  else
  begin
    RequireAbsentKey(K);
    W.Add('null')
  end
end;

procedure WriteChildren(W: TTreeWriter; const C: TRuneTreeChildren);
begin
  CheckChildren(C);
  case C.Kind of
    rtcLeaf: W.Add('{"state":"leaf"}');
    rtcUnloaded: W.Add('{"state":"unloaded"}');
    rtcComplete: W.Add('{"state":"complete"}');
    rtcPartial:
      begin
        W.Add('{"state":"partial","continuation":');
        W.Quote(C.Continuation.Wire);
        W.Add('}')
      end;
    rtcLoading:
      begin
        W.Add('{"state":"loading","request":');
        W.Quote(C.Request.Wire);
        W.Add(',"continuation":');
        WriteNullableKey(W, C.HasContinuation, C.Continuation);
        W.Add('}')
      end
  else Bad('Unknown branch state')
  end
end;

procedure WriteReceipt(W: TTreeWriter; const R: TRuneTreePageReceipt);
begin
  if not R.Valid then Bad('Invalid page receipt');
  W.Add('{"expected":');
  WriteVersion(W, R.Expected);
  W.Add(',"parent":');
  W.Quote(R.ParentKey.Wire);
  W.Add(',"request":');
  W.Quote(R.Request.Wire);
  W.Add(',"continuation":');
  WriteNullableKey(W, R.HasContinuation, R.Continuation);
  W.Add('}')
end;

procedure WriteSnapshot(W: TTreeWriter; const S: TRuneTreeSnapshot);
var I, Start: Integer; N: TRuneTreeNode;
begin
  ValidateRuneTreeSnapshot(S);
  Start := W.ByteCount;
  W.Add('{"nodes":[');
  for I := 0 to High(S.Nodes) do
  begin
    if I <> 0 then W.Add(',');
    N := S.Nodes[I];
    W.Add('{"key":');
    W.Quote(N.Key.Wire);
    W.Add(',"parent":');
    WriteNullableKey(W, N.HasParent, N.ParentKey);
    W.Add(',"label":');
    W.Quote(N.Caption);
    W.Add(',"enabled":' + BoolText(N.Enabled) + ',"has_children":' +
      BoolText(N.HasChildren) + ',"expanded":' + BoolText(N.Expanded) + ',"children":');
    WriteChildren(W, N.Children);
    W.Add('}')
  end;
  W.Add('],"selection":');
  case S.Selection.Kind of
    rtsKeep: W.Add('"keep"');
    rtsClear: W.Add('"clear"');
    rtsKey:
      begin
        W.Add('{"key":');
        W.Quote(S.Selection.Key.Wire);
        W.Add('}')
      end
  else Bad('Unknown tree selection policy')
  end;
  W.Add('}');
  if W.ByteCount - Start > MaxSnapshotBytes then Bad('Tree snapshot exceeds UTF-8 budget')
end;

function RuneTreeInstallJson(const Snapshot: TRuneTreeSnapshot): string;
var W: TTreeWriter;
begin
  W := TTreeWriter.Create;
  try
    W.Add('{"op":"install","snapshot":');
    WriteSnapshot(W, Snapshot);
    W.Add('}');
    Result := W.Finish
  finally W.Free end
end;

function RuneTreeReplaceJson(const Expected: TRuneTreeVersion;
  const Snapshot: TRuneTreeSnapshot): string;
var W: TTreeWriter;
begin
  W := TTreeWriter.Create;
  try
    W.Add('{"op":"replace","expected":');
    WriteVersion(W, Expected);
    W.Add(',"snapshot":');
    WriteSnapshot(W, Snapshot);
    W.Add('}');
    Result := W.Finish
  finally W.Free end
end;

function RuneTreeCompletePageJson(const Receipt: TRuneTreePageReceipt;
  const Snapshot: TRuneTreeSnapshot): string;
var W: TTreeWriter;
begin
  W := TTreeWriter.Create;
  try
    W.Add('{"op":"complete_page","receipt":');
    WriteReceipt(W, Receipt);
    W.Add(',"snapshot":');
    WriteSnapshot(W, Snapshot);
    W.Add('}');
    Result := W.Finish
  finally W.Free end
end;

procedure RequireShape(N: TRuneJsonValue; Kind: TRuneJsonKind; Count: Integer = -1);
begin
  if (N = nil) or (N.Kind <> Kind) or ((Count >= 0) and (N.Count <> Count)) then
    Protocol('unexpected JSON shape')
end;

function Required(N: TRuneJsonValue; const Name: string; Kind: TRuneJsonKind): TRuneJsonValue;
begin
  Result := N.Field(Name);
  RequireShape(Result, Kind)
end;

function ReadString(N: TRuneJsonValue; const Name: string): string;
begin
  Result := Required(N, Name, jkString).Text
end;

function ReadBool(N: TRuneJsonValue; const Name: string): Boolean;
begin
  Result := Required(N, Name, jkBoolean).Text = 'true'
end;

function ReadKey(N: TRuneJsonValue; const Name: string): TRuneTreeKey;
begin
  Result := TRuneTreeKey.FromWire(ReadString(N, Name))
end;

procedure ReadNullableKey(N: TRuneJsonValue; const Name: string;
  out Present: Boolean; out Key: TRuneTreeKey);
var V: TRuneJsonValue;
begin
  V := N.Field(Name);
  if V = nil then Protocol('missing explicit nullable field ' + Name);
  Present := V.Kind <> jkNull;
  Key := Default(TRuneTreeKey);
  if Present then
  begin
    RequireShape(V, jkString);
    Key := TRuneTreeKey.FromWire(V.Text)
  end
end;

function ReadVersion(N: TRuneJsonValue): TRuneTreeVersion;
begin
  RequireShape(N, jkObject, 2);
  Result.Generation := RuneBindingUInt(Required(N, 'generation', jkNumber));
  Result.Revision := RuneBindingUInt(Required(N, 'revision', jkNumber));
  if not Result.Valid then Protocol('invalid version')
end;

function ReadChildren(N: TRuneJsonValue): TRuneTreeChildren;
var S: string;
begin
  RequireShape(N, jkObject);
  S := ReadString(N, 'state');
  Result := Default(TRuneTreeChildren);
  if (S = 'leaf') or (S = 'unloaded') or (S = 'complete') then
  begin
    RequireShape(N, jkObject, 1);
    if S = 'leaf' then Result := TRuneTreeChildren.Leaf
    else if S = 'unloaded' then Result := TRuneTreeChildren.Unloaded
    else Result := TRuneTreeChildren.Complete
  end
  else if S = 'partial' then
  begin
    RequireShape(N, jkObject, 2);
    Result := TRuneTreeChildren.Partial(ReadKey(N, 'continuation'))
  end
  else if S = 'loading' then
  begin
    RequireShape(N, jkObject, 3);
    Result.Kind := rtcLoading;
    Result.Request := ReadKey(N, 'request');
    ReadNullableKey(N, 'continuation', Result.HasContinuation, Result.Continuation)
  end
  else Protocol('unknown branch state');
  CheckChildren(Result)
end;

function ReadNodes(A: TRuneJsonValue): TRuneTreeNodes;
var I: Integer; N: TRuneJsonValue; R: TRuneTreeNode;
begin
  RequireShape(A, jkArray);
  if A.Count > MaxNodes then Protocol('too many tree nodes');
  Result := nil;
  SetLength(Result, A.Count);
  for I := 0 to A.Count - 1 do
  begin
    N := A.Child(I);
    RequireShape(N, jkObject, 7);
    R := Default(TRuneTreeNode);
    R.Key := ReadKey(N, 'key');
    ReadNullableKey(N, 'parent', R.HasParent, R.ParentKey);
    R.Caption := ReadString(N, 'label');
    RequireLabel(R.Caption);
    R.Enabled := ReadBool(N, 'enabled');
    R.HasChildren := ReadBool(N, 'has_children');
    R.Expanded := ReadBool(N, 'expanded');
    R.Children := ReadChildren(Required(N, 'children', jkObject));
    Result[I] := R
  end
end;

function ReadReceipt(N: TRuneJsonValue): TRuneTreePageReceipt;
begin
  RequireShape(N, jkObject, 4);
  Result := Default(TRuneTreePageReceipt);
  Result.Expected := ReadVersion(Required(N, 'expected', jkObject));
  Result.ParentKey := ReadKey(N, 'parent');
  Result.Request := ReadKey(N, 'request');
  ReadNullableKey(N, 'continuation', Result.HasContinuation, Result.Continuation);
  if not Result.Valid then Protocol('invalid receipt')
end;

function ReadReceipts(A: TRuneJsonValue): TRuneTreePageReceipts;
var I: Integer; R: TRuneTreePageReceipt;
  Parents, Requests: TDictionary<string, Boolean>;
begin
  RequireShape(A, jkArray);
  if A.Count > MaxNodes then Protocol('too many receipts');
  Result := nil;
  SetLength(Result, A.Count);
  Parents := TDictionary<string, Boolean>.Create;
  try
    Requests := TDictionary<string, Boolean>.Create;
    try
      for I := 0 to A.Count - 1 do
      begin
        R := ReadReceipt(A.Child(I));
        if Parents.ContainsKey(R.ParentKey.Wire) or Requests.ContainsKey(R.Request.Wire) then
          Protocol('duplicate exact parent or request');
        Parents.Add(R.ParentKey.Wire, True);
        Requests.Add(R.Request.Wire, True);
        Result[I] := R
      end
    finally Requests.Free end
  finally Parents.Free end
end;

procedure CheckExternalJson(const Json: string);
begin
  if (Length(Json) = 0) or (Length(Json) >= MaxInputBytes) or
     (Length(WireEncode(Json)) >= MaxInputBytes) then Protocol('readback exceeds bounded NUL-inclusive output')
end;

function ReadRuneTreePublication(const Json: string): TRuneTreePublication;
var D: TRuneBindingJson; N: TRuneJsonValue; R: TRuneTreePageReceipt;
  CurrentRequests: TDictionary<string, Boolean>;
begin
  CheckExternalJson(Json);
  D := TRuneBindingJson.Create(Json);
  try
    N := D.Root;
    RequireShape(N, jkObject, 3);
    Result := Default(TRuneTreePublication);
    Result.Version := ReadVersion(Required(N, 'version', jkObject));
    Result.Retired := ReadReceipts(Required(N, 'retired', jkArray));
    Result.Current := ReadReceipts(Required(N, 'current', jkArray));
    CurrentRequests := TDictionary<string, Boolean>.Create;
    try
      for R in Result.Current do
      begin
        if not R.Expected.Matches(Result.Version) then Protocol('current receipt version differs');
        CurrentRequests.Add(R.Request.Wire, True)
      end;
      for R in Result.Retired do
        if (Result.Version.Revision <= 1) or
           (R.Expected.Generation <> Result.Version.Generation) or
           (R.Expected.Revision <> Result.Version.Revision - 1) or
           CurrentRequests.ContainsKey(R.Request.Wire) then Protocol('retired receipt differs or was reused')
    finally CurrentRequests.Free end
  finally D.Free end
end;

function ReadRuneTreeState(const Json: string): TRuneTreeState;
var D: TRuneBindingJson; N, S: TRuneJsonValue;
  Selected: TRuneTreeKey; HasSelected: Boolean; R, Expected: TRuneTreePageReceipt;
  Node: TRuneTreeNode; I: Integer;
begin
  CheckExternalJson(Json);
  D := TRuneBindingJson.Create(Json);
  try
    N := D.Root;
    RequireShape(N, jkObject, 5);
    Result := Default(TRuneTreeState);
    Result.Version := ReadVersion(Required(N, 'version', jkObject));
    S := Required(N, 'scope', jkObject);
    RequireShape(S, jkObject, 2);
    Result.Interactive := ReadBool(S, 'interactive');
    Result.Scope := RuneBindingUInt(Required(S, 'token', jkNumber));
    if Result.Interactive and (Result.Scope = 0) then Protocol('missing interactive scope token');
    Result.Snapshot.Nodes := ReadNodes(Required(N, 'nodes', jkArray));
    ReadNullableKey(N, 'selected', HasSelected, Selected);
    if HasSelected then Result.Snapshot.Selection := TRuneTreeSelection.Select(Selected)
    else Result.Snapshot.Selection := TRuneTreeSelection.Clear;
    ValidateRuneTreeSnapshot(Result.Snapshot);
    Result.Pending := ReadReceipts(Required(N, 'pending', jkArray));
    I := 0;
    for Node in Result.Snapshot.Nodes do
      if Node.Children.Kind = rtcLoading then
      begin
        if I >= Length(Result.Pending) then Protocol('missing pending receipt');
        R := Result.Pending[I];
        Expected := Default(TRuneTreePageReceipt);
        Expected.Expected := Result.Version;
        Expected.ParentKey := Node.Key;
        Expected.Request := Node.Children.Request;
        Expected.HasContinuation := Node.Children.HasContinuation;
        Expected.Continuation := Node.Children.Continuation;
        if not R.Matches(Expected) then Protocol('pending receipt differs from source order or identity');
        Inc(I)
      end;
    if I <> Length(Result.Pending) then Protocol('unexpected pending receipt')
  finally D.Free end
end;

end.
