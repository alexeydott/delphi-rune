// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionAdapters;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes, SysUtils, Generics.Collections, {$ELSE}System.Classes, System.SysUtils, System.Generics.Collections, {$ENDIF}
  RuneProjection, RuneProjectionFamilies, RuneErrors, RuneButtonFaces;

const
  /// <summary>Maximum declared implementation children of one custom leaf.</summary>
  RuneProjectionMaxInternalChildrenPerLeaf = 64;

type
  /// <summary>Typed custom leaf snapshot. Geometry and visibility remain owned by the toolkit projection.</summary>
  /// <remarks>Only label, button, edit and checkbox are valid. Supply text in Rune display form,
  /// not native mnemonic syntax. Never read protected data. Edit constraints have ordinary single-line semantics.</remarks>
  TRuneProjectionLeafState = record
    /// <summary>Stock Rune leaf kind. It must remain stable throughout a document generation.</summary>
    Kind: TRuneProjectionKind;
    /// <summary>Plain Unicode caption or current edit text.</summary>
    Text: UnicodeString;
    /// <summary>Optional caller-owned actual artwork of this exact registered button class. Never return a fake child button.</summary>
    ButtonFace: TRuneButtonFace;
    /// <summary>Single-line edit placeholder; empty for all other kinds.</summary>
    Placeholder: UnicodeString;
    /// <summary>Ordinary checkbox value; false for other kinds.</summary>
    Checked: Boolean;
    /// <summary>Read-only edit flag; false for other kinds.</summary>
    ReadOnly: Boolean;
    /// <summary>Edit length in UTF-16 code units, zero for unlimited or other kinds.</summary>
    MaxLength: Cardinal;
  end;

  /// <summary>Explicit trusted adapter for one exact native class; no RTTI invocation or raw JSON callbacks.</summary>
  /// <remarks>Implement Capture as a pure read, with no mutation, event dispatch, handle creation, or destruction.
  /// Return a metadata-only property and reason on rejection. Know the registered class and reject all
  /// semantics your adapter cannot preserve. Do not store borrowed Source references. Native drawing is not transferred.
  /// Event hooks receive an eligible source and typed input; invoke its actual behavior once and return True when accepted.
  /// For change events return True when the current value is already identical. Returning False rejects without fallback.
  /// Do not destroy/reparent the receiver or its owner synchronously; queue teardown after event dispatch.</remarks>
  IRuneProjectionLeafAdapter = interface
    ['{11E86E01-B70D-4F45-AFE4-4D17A18D0D85}']
    /// <summary>Validate and capture supported state without side effects.</summary>
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
    /// <summary>Handle a validated empty button press.</summary>
    function Press(Source: TComponent): Boolean;
    /// <summary>Handle one validated unprotected, writable single-line edit change.</summary>
    function ChangeText(Source: TComponent; const Text: UnicodeString): Boolean;
    /// <summary>Handle a validated two-state checkbox change.</summary>
    function ChangeChecked(Source: TComponent; Checked: Boolean): Boolean;
  end;

  /// <summary>Convenience base for a reference-counted adapter; override the relevant typed event method.</summary>
  TRuneProjectionLeafAdapter = class(TInterfacedObject, IRuneProjectionLeafAdapter)
  public
    /// <summary>Subclasses validate and capture their registered control.</summary>
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; virtual; abstract;
    /// <summary>Default rejects a press. Override for an interactive button.</summary>
    function Press(Source: TComponent): Boolean; virtual;
    /// <summary>Default rejects edit changes. Override for a writable edit.</summary>
    function ChangeText(Source: TComponent; const Text: UnicodeString): Boolean; virtual;
    /// <summary>Default rejects checkbox changes. Override for a checkbox.</summary>
    function ChangeChecked(Source: TComponent; Checked: Boolean): Boolean; virtual;
  end;

  /// <summary>Optional versioned interface for an exact-class, additional typed family leaf.</summary>
  /// <remarks>Register through the existing IRuneProjectionLeafAdapter recipe; the presence of this interface
  /// selects the family path exclusively, including when CaptureFamily refuses the source. No raw JSON, RTTI invocation
  /// or geometry/native handle ownership transfers. CaptureFamily has the same pure, metadata-only rejection and
  /// source lifetime requirements as the legacy interface. ApplyFamilyChange receives a validated differing committed
  /// value for the eligible source, not a draft or a raw payload; run authored source behavior exactly once.
  /// Returning False must not mutate source state. A validated live veto reconciles authoritative input in psAfterSourceEvent. Exceptions after possible source mutation cannot be rolled back;
  /// never replay a callback. Do not synchronously destroy/reparent the receiver or its owner.</remarks>
  IRuneProjectionFamilyAdapterV1 = interface
    ['{3CFB558A-870C-48A5-A7A0-C89969D7A695}']
    /// <summary>Capture a stock extended family shape and current state using its validated named factory.</summary>
    function CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
    /// <summary>Apply a differing validated user value to the original source; passive family leaves receive none.</summary>
    function ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean;
  end;

  /// <summary>Convenience base for a family-only exact-class adapter in the existing registry.</summary>
  TRuneProjectionFamilyLeafAdapter = class(TRuneProjectionLeafAdapter, IRuneProjectionFamilyAdapterV1)
  public
    /// <summary>Legacy capture explicitly rejects; the family path must be selected before calling it.</summary>
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    /// <summary>Implement the pure typed family capture for your registered class.</summary>
    function CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState; out UnsupportedProperty, Reason: UnicodeString): Boolean; virtual; abstract;
    /// <summary>Default refuses input; override only for a source with matching interactive semantics.</summary>
    function ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean; virtual;
  end;

  /// <summary>Optional opt-in for a trusted compound leaf with explicitly recognized implementation children.</summary>
  /// <remarks>This does not change IRuneProjectionLeafAdapter. Accept only current exact component
  /// identities known to the registered class as implementation details, never independent authored
  /// controls. Called on the GUI thread before state capture. The predicate must be pure: no text,
  /// RTTI reads, state/layout mutations, message pumping, handle creation or component destruction.
  /// Terminal direct children are checked independently; they receive no Rune node or event route.</remarks>
  IRuneProjectionCompoundLeafAdapter = interface
    ['{9CC6F9B0-E224-4445-B643-9F285ACDBDD8}']
    /// <summary>Allow this exact direct implementation child of Source; default policy is to reject.</summary>
    function AcceptInternalChild(Source, Child: TComponent): Boolean;
  end;

  /// <summary>Convenience base for a compound adapter that explicitly proves its internal child identities.</summary>
  TRuneProjectionCompoundLeafAdapter = class(TRuneProjectionLeafAdapter, IRuneProjectionCompoundLeafAdapter)
  public
    /// <summary>Implement the pure exact-identity predicate for a known terminal direct child.</summary>
    function AcceptInternalChild(Source, Child: TComponent): Boolean; virtual; abstract;
  end;

  /// <summary>Family adapter with the existing independent exact implementation-child policy.</summary>
  TRuneProjectionCompoundFamilyLeafAdapter = class(TRuneProjectionFamilyLeafAdapter, IRuneProjectionCompoundLeafAdapter)
  public
    /// <summary>Accept only a proved current terminal direct implementation child, not an authored child.</summary>
    function AcceptInternalChild(Source, Child: TComponent): Boolean; virtual; abstract;
  end;

  /// <summary>Toolkit-owned identity list, without any component ownership transfer.</summary>
  TRuneProjectionInternalChildArray = array of TComponent;

  /// <summary>Internal projection ledger for immutable direct implementation-child identities.</summary>
  /// <remarks>Toolkit adapters supply verified parent/ordinal/terminal-child lists. The ledger uses
  /// weak component notifications and permanently retires observed topology mismatches.
  /// It does not inspect child state, expose new event routes or create native windows.</remarks>
  TRuneProjectionLeafChildren = class(TComponent)
  private
    FSource, FSourceOwner, FParent: TComponent;
    FSourceName: TComponentName;
    FSourceOrdinal: Integer;
    FChildren, FChildOwners: TRuneProjectionInternalChildArray;
    FInvalid: Boolean;
  protected
    /// <summary>Retire all routes for this leaf after removal of its source or an internal child.</summary>
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Capture an already validated ordered identity list, including an empty list.</summary>
    constructor Create(AOwner, Source, Parent: TComponent; Ordinal: Integer; const Children: TRuneProjectionInternalChildArray); reintroduce;
    /// <summary>True only while the originally recorded source has not retired.</summary>
    function SourceAlive(Source: TComponent): Boolean;
    /// <summary>Check weak source, component owner, name and visual parent identity; return the captured sibling slot.</summary>
    /// <remarks>The toolkit independently verifies that its current visual slot still contains this exact source.</remarks>
    function SourcePosition(Source, Parent: TComponent; out Ordinal: Integer): Boolean;
    /// <summary>Invalidate this identity set until the projection is reloaded.</summary>
    procedure Invalidate;
    /// <summary>Compare the current verified identity list without calling adapter code.</summary>
    function Matches(Source: TComponent; const Children: TRuneProjectionInternalChildArray): Boolean;
    /// <summary>Query policy for one captured live child; toolkit checks topology before and after each query.</summary>
    function AllowsChild(const Adapter: IRuneProjectionLeafAdapter; Index: Integer): Boolean;
  end;

  /// <summary>Explicit exact-class registrations copied into each projection generation.</summary>
  /// <remarks>Construct/register/use/free on the GUI thread. Registry and active snapshots retain independent
  /// adapter interface references; after a successful load the caller may immediately free the registry.
  /// No global registration, class streaming, inheritance fallback, or shared mutable callback configuration.
  /// Adapter objects must remain stateless/immutable throughout all snapshots that retain them.</remarks>
  TRuneProjectionAdapters = class
  private
    FItems: TDictionary<TComponentClass, IRuneProjectionLeafAdapter>;
    FThread: NativeUInt;
    procedure CheckThread;
  public
    /// <summary>Create an empty application-owned registration recipe.</summary>
    constructor Create;
    /// <summary>Prevent releasing a recipe and its retained adapter interfaces from another thread.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Release this recipe's interface references, not those of live projection snapshots.</summary>
    destructor Destroy; override;
    /// <summary>Register a nonnil class and adapter; duplicate exact classes are errors.</summary>
    procedure RegisterAdapter(SourceClass: TComponentClass; const Adapter: IRuneProjectionLeafAdapter);
    /// <summary>Find an exact source class only, or return nil.</summary>
    function Find(SourceClass: TClass): IRuneProjectionLeafAdapter;
    /// <summary>Make an independent registration snapshot; caller owns the result.</summary>
    function Clone: TRuneProjectionAdapters;
  end;

  /// <summary>Read typed adapter state and enforce the common leaf contract; no source details in exceptional diagnostics.</summary>
function CaptureRuneProjectionLeaf(const Adapter: IRuneProjectionLeafAdapter; Source: TComponent; out State: TRuneProjectionLeafState; out Prop, Reason: UnicodeString): Boolean;
/// <summary>Read and validate a typed family candidate. Exceptional diagnostics never include source values.</summary>
function CaptureRuneProjectionFamily(const Adapter: IRuneProjectionFamilyAdapterV1; Source: TComponent; out State: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;
/// <summary>Return the equivalent basic interaction category for native toolkit capability and tab-stop checks.</summary>
/// <remarks>Passive image/progress are nonfocusable; all typed input families use a normal input focus branch.
/// This does not authorize arbitrary key, focus, hover, double-click or native mouse callbacks.</remarks>
function RuneProjectionFamilyBehaviorKind(const State: TRuneProjectionFamilyState): TRuneProjectionKind;
/// <summary>Validate shape and synchronized dynamic choice identities before decoding an ordinary family event.</summary>
/// <remarks>Reject a combo whose source choices changed before the owner synchronized them. No source invocation occurs;
/// the caller independently checks the live toolkit identity, event scope and eligibility.</remarks>
function DecodeRuneProjectionFamilyChange(const Reference, LastSource, Current: TRuneProjectionFamilyState;
  const Kind, Payload: UnicodeString; var Proposed: TRuneProjectionFamilyState): TRuneProjectionFamilyEvent;
/// <summary>Write validated leaf fields through the existing strict projection document.</summary>
procedure WriteRuneProjectionLeaf(Doc: TRuneProjectionDocument; Node: Integer; const State: TRuneProjectionLeafState);
/// <summary>Check stable kind and static edit input constraints before a claimed event or refresh.</summary>
function SameRuneProjectionLeafShape(const Expected, Actual: TRuneProjectionLeafState): Boolean;
/// <summary>Validate a stock event envelope and pass only its typed value to the trusted adapter.</summary>
function DispatchRuneProjectionLeaf(const Adapter: IRuneProjectionLeafAdapter; Source: TComponent; const State: TRuneProjectionLeafState; const Kind, Payload: UnicodeString): Boolean;

implementation

uses RuneBindingJson{$IF DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}, Winapi.Windows{$ENDIF};

function AdapterThread: NativeUInt;
begin
{$IFDEF FPC}Result := System.GetCurrentThreadID; {$ELSE}
{$IFDEF MSWINDOWS}Result := GetCurrentThreadId; {$ELSE}Result := TThread.CurrentThread.ThreadID; {$ENDIF}
{$ENDIF}
end;

procedure TRuneProjectionAdapters.CheckThread;
begin
  if FThread <> AdapterThread then
    raise ERuneSerializationError.Create('Projection adapter registry belongs to another thread')
end;

function TRuneProjectionLeafAdapter.Press(Source: TComponent): Boolean;
begin
  Result := False
end;

function TRuneProjectionLeafAdapter.ChangeText(Source: TComponent; const Text: UnicodeString): Boolean;
begin
  Result := False
end;

function TRuneProjectionLeafAdapter.ChangeChecked(Source: TComponent; Checked: Boolean): Boolean;
begin
  Result := False
end;

constructor TRuneProjectionLeafChildren.Create(AOwner, Source, Parent: TComponent; Ordinal: Integer; const Children: TRuneProjectionInternalChildArray);
var
  I, J: Integer;
begin
  inherited Create(AOwner);
  if (Source = nil) or (Parent = nil) or (Source = Parent) or (Ordinal < 0) or (Length(Children) > RuneProjectionMaxInternalChildrenPerLeaf) then
    raise ERuneSerializationError.Create('Invalid implementation-child identity set');
  FSource := Source;
  FSourceOwner := Source.Owner;
  FSourceName := Source.Name;
  FSourceOrdinal := Ordinal;
  FParent := Parent;
  FSource.FreeNotification(Self);
  FParent.FreeNotification(Self);
  if (FSourceOwner <> nil) and (FSourceOwner <> FParent) then
    FSourceOwner.FreeNotification(Self);
  FChildren := Copy(Children, 0, Length(Children));
  SetLength(FChildOwners, Length(FChildren));
  for I := 0 to High(FChildren) do
  begin
    if (FChildren[I] = nil) or (FChildren[I] = Source) then
      raise ERuneSerializationError.Create('Invalid implementation-child identity');
    for J := 0 to I - 1 do
      if FChildren[J] = FChildren[I] then
        raise ERuneSerializationError.Create('Duplicate implementation-child identity');
    FChildOwners[I] := FChildren[I].Owner;
    if (FChildOwners[I] <> nil) and (FChildOwners[I] <> FSource) then
      FChildOwners[I].FreeNotification(Self);
    FChildren[I].FreeNotification(Self)
  end
end;

procedure TRuneProjectionLeafChildren.Notification(AComponent: TComponent; Operation: TOperation);
var
  I: Integer;
begin
  inherited;
  if Operation <> opRemove then
    Exit;
  if AComponent = FSource then
  begin
    FSource := nil;
    FInvalid := True
  end;
  if AComponent = FSourceOwner then
  begin
    FSourceOwner := nil;
    FInvalid := True
  end;
  if AComponent = FParent then
  begin
    FParent := nil;
    FInvalid := True
  end;
  for I := 0 to High(FChildren) do
  begin
    if FChildren[I] = AComponent then
    begin
      FChildren[I] := nil;
      FInvalid := True
    end;
    if FChildOwners[I] = AComponent then
    begin
      FChildOwners[I] := nil;
      FInvalid := True
    end
  end
end;

function TRuneProjectionLeafChildren.SourceAlive(Source: TComponent): Boolean;
begin
  Result := (Source <> nil) and (FSource = Source) and not(csDestroying in Source.ComponentState)
end;

function TRuneProjectionLeafChildren.SourcePosition(Source, Parent: TComponent; out Ordinal: Integer): Boolean;
begin
  Ordinal := -1;
  Result := not FInvalid and SourceAlive(Source) and (Parent <> nil) and (Parent = FParent) and
    not(csDestroying in Parent.ComponentState) and (Source.Owner = FSourceOwner) and (Source.Name = FSourceName);
  if Result then
    Ordinal := FSourceOrdinal
  else
    Invalidate
end;

procedure TRuneProjectionLeafChildren.Invalidate;
begin
  FInvalid := True
end;

function TRuneProjectionLeafChildren.Matches(Source: TComponent; const Children: TRuneProjectionInternalChildArray): Boolean;
var
  I: Integer;
begin
  Result := False;
  if FInvalid then
    Exit;
  if not SourceAlive(Source) or (Source.Owner <> FSourceOwner) or (Source.Name <> FSourceName) or (Length(Children) <> Length(FChildren)) then
  begin
    Invalidate;
    Exit
  end;
  for I := 0 to High(FChildren) do
    if (FChildren[I] = nil) or (FChildren[I] <> Children[I]) or (csDestroying in Children[I].ComponentState) or (Children[I].Owner <> FChildOwners[I]) then
    begin
      Invalidate;
      Exit
    end;
  Result := True
end;

function TRuneProjectionLeafChildren.AllowsChild(const Adapter: IRuneProjectionLeafAdapter; Index: Integer): Boolean;
var
  Policy: IRuneProjectionCompoundLeafAdapter;
begin
  Result := False;
  if FInvalid or not SourceAlive(FSource) or (Index < 0) or (Index >= Length(FChildren)) or (FChildren[Index] = nil) then
    Exit;
  try
    if not Supports(Adapter, IRuneProjectionCompoundLeafAdapter, Policy) then
      Exit;
    if FInvalid or not SourceAlive(FSource) or (FChildren[Index] = nil) then
      Exit;
    Result := Policy.AcceptInternalChild(FSource, FChildren[Index]) and not FInvalid and SourceAlive(FSource)
  except
    on E: Exception do
      Result := False
  end
end;

function TRuneProjectionFamilyLeafAdapter.Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  State := Default(TRuneProjectionLeafState);
  UnsupportedProperty := 'Family';
  Reason := 'Use the versioned typed family adapter path';
  Result := False
end;

function TRuneProjectionFamilyLeafAdapter.ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean;
begin
  Result := False
end;

function CaptureRuneProjectionFamily(const Adapter: IRuneProjectionFamilyAdapterV1; Source: TComponent; out State: TRuneProjectionFamilyState; out Prop, Reason: UnicodeString): Boolean;
begin
  State := Default(TRuneProjectionFamilyState);
  Prop := '';
  Reason := '';
  Result := False;
  if (Adapter = nil) or (Source = nil) then
    Exit;
  try
    if not Adapter.CaptureFamily(Source, State, Prop, Reason) then
    begin
      if Reason = '' then Reason := 'Registered family adapter declined the source control';
      Exit
    end;
    if not State.Valid then
    begin
      Prop := 'Family';
      Reason := 'Registered adapter must describe a valid stock extended family';
      Exit
    end;
    Result := True
  except
    on E: Exception do
    begin
      Prop := 'CaptureFamily';
      Reason := 'Registered adapter could not capture a valid extended family';
      Result := False
    end
  end
end;

function RuneProjectionFamilyBehaviorKind(const State: TRuneProjectionFamilyState): TRuneProjectionKind;
begin
  case State.Kind of
    pfProgress, pfImage: Result := rpkLabel;
    pfSlider..pfRadio: Result := rpkEdit;
  else
    raise ERuneSerializationError.Create('Expected a validated projected family state')
  end
end;

function DecodeRuneProjectionFamilyChange(const Reference, LastSource, Current: TRuneProjectionFamilyState;
  const Kind, Payload: UnicodeString; var Proposed: TRuneProjectionFamilyState): TRuneProjectionFamilyEvent;
begin
  if not Reference.SameShape(Current) or not Reference.SameShape(LastSource) then
    Exit(pfeRejected);
  if (Current.Kind = pfCombo) and (Current.DifferenceFrom(LastSource) = pfcPatchComboOptions) then
    Exit(pfeRejected);
  Result := Current.DecodeChange(Kind, Payload, Proposed)
end;

constructor TRuneProjectionAdapters.Create;
begin
  inherited Create;
  FThread := AdapterThread;
  FItems := TDictionary<TComponentClass, IRuneProjectionLeafAdapter>.Create
end;

procedure TRuneProjectionAdapters.BeforeDestruction;
begin
  CheckThread;
  inherited
end;

destructor TRuneProjectionAdapters.Destroy;
begin
  FItems.Free;
  inherited
end;

procedure TRuneProjectionAdapters.RegisterAdapter(SourceClass: TComponentClass; const Adapter: IRuneProjectionLeafAdapter);
begin
  CheckThread;
  if (SourceClass = nil) or (Adapter = nil) then
    raise ERuneSerializationError.Create('Projection adapter registration requires a class and adapter');
  if FItems.ContainsKey(SourceClass) then
    raise ERuneSerializationError.Create('Projection adapter already registered for this exact class');
  FItems.Add(SourceClass, Adapter)
end;

function TRuneProjectionAdapters.Find(SourceClass: TClass): IRuneProjectionLeafAdapter;
begin
  CheckThread;
  Result := nil;
  if (SourceClass <> nil) and SourceClass.InheritsFrom(TComponent) then
    FItems.TryGetValue(TComponentClass(SourceClass), Result)
end;

function TRuneProjectionAdapters.Clone: TRuneProjectionAdapters;
var
  Pair: TPair<TComponentClass, IRuneProjectionLeafAdapter>;
begin
  CheckThread;
  Result := TRuneProjectionAdapters.Create;
  try
    for Pair in FItems do
      Result.RegisterAdapter(Pair.Key, Pair.Value)
  except
    Result.Free;
    raise
  end
end;

/// <summary>Read typed adapter state and enforce the common leaf contract; exceptional diagnostics exclude source details.</summary>
function CaptureRuneProjectionLeaf(const Adapter: IRuneProjectionLeafAdapter; Source: TComponent; out State: TRuneProjectionLeafState; out Prop, Reason: UnicodeString): Boolean;
begin
  State := Default (TRuneProjectionLeafState);
  Prop := '';
  Reason := '';
  Result := False;
  if (Adapter = nil) or (Source = nil) then
    Exit;
  try
    if not Adapter.Capture(Source, State, Prop, Reason) then
    begin
      if Reason = '' then
        Reason := 'Registered adapter declined the source control';
      Exit
    end;
    if not(State.Kind in [rpkLabel, rpkButton, rpkEdit, rpkCheckBox]) then
    begin
      Prop := 'Kind';
      Reason := 'Adapter must describe a stock leaf';
      Exit
    end;
    if (State.Kind <> rpkEdit) and ((State.Placeholder <> '') or State.ReadOnly or (State.MaxLength <> 0)) then
    begin
      Prop := 'Edit';
      Reason := 'Only an edit has edit constraints';
      Exit
    end;
    if State.ButtonFace.Present then
    begin
      if State.Kind <> rpkButton then
      begin Prop := 'ButtonFace'; Reason := 'Only an ordinary button supports artwork'; Exit end;
      try State.ButtonFace.ValidateCaption(State.Text)
      except on ERuneError do
      begin Prop := 'ButtonFace'; Reason := 'Invalid ordinary button face caption or accessible name'; Exit end
      end;
    end;
    if (State.Kind <> rpkCheckBox) and State.Checked then
    begin
      Prop := 'Checked';
      Reason := 'Only a checkbox has a checked value';
      Exit
    end;
    if State.Kind = rpkEdit then
    begin
      if (Pos(#13, State.Text) <> 0) or (Pos(#10, State.Text) <> 0) or (Pos(#13, State.Placeholder) <> 0) or (Pos(#10, State.Placeholder) <> 0) or
        ((State.MaxLength <> 0) and (Cardinal(Length(State.Text)) > State.MaxLength)) then
      begin
        Prop := 'Text';
        Reason := 'A custom edit must have ordinary bounded single-line state';
        Exit
      end
    end;
    RuneBindingQuotedBytes(State.Text);
    RuneBindingQuotedBytes(State.Placeholder);
    Result := True
  except
    on E: Exception do
    begin
      Prop := 'Capture';
      Reason := 'Registered adapter could not capture a valid leaf';
      Result := False
    end
  end
end;

procedure WriteRuneProjectionLeaf(Doc: TRuneProjectionDocument; Node: Integer; const State: TRuneProjectionLeafState);
begin
  case State.Kind of
    rpkLabel:
      Doc.SetCaption(Node, State.Text);
    rpkButton:
      Doc.SetButton(Node, State.Text, State.ButtonFace);
    rpkCheckBox:
      begin
        Doc.SetCaption(Node, State.Text);
        Doc.SetChecked(Node, State.Checked)
      end;
    rpkEdit:
      Doc.SetEdit(Node, State.Text, State.Placeholder, State.ReadOnly, State.MaxLength);
  else
    raise ERuneSerializationError.Create('Unsupported adapter leaf kind')
  end
end;

function SameRuneProjectionLeafShape(const Expected, Actual: TRuneProjectionLeafState): Boolean;
begin
  Result := (Expected.Kind = Actual.Kind) and (Expected.ReadOnly = Actual.ReadOnly) and (Expected.MaxLength = Actual.MaxLength) and (Expected.Placeholder = Actual.Placeholder)
end;

function DispatchRuneProjectionLeaf(const Adapter: IRuneProjectionLeafAdapter; Source: TComponent; const State: TRuneProjectionLeafState; const Kind, Payload: UnicodeString): Boolean;
var
  J: TRuneBindingJson;
  V: TRuneJsonValue;
  Text: UnicodeString;
  Checked: Boolean;
begin
  Result := False;
  if (Adapter = nil) or (Source = nil) then
    Exit;
  if State.Kind = rpkButton then
  begin
    if (Kind = 'press') and RuneProjectionEmptyNotifyPayload(Payload) then
      Result := Adapter.Press(Source);
    Exit
  end;
  if (Kind <> 'change') or not(State.Kind in [rpkEdit, rpkCheckBox]) or State.ReadOnly then
    Exit;
  Text := '';
  Checked := False;
  try
    J := TRuneBindingJson.Create(Payload)
  except
    on ERuneProtocolError do
      Exit
  end;
  try
    if J.Root.Kind <> jkObject then
      Exit;
    if State.Kind = rpkEdit then
    begin
      V := J.Root.Field('text');
      if (V = nil) or (V.Kind <> jkString) then
        Exit;
      Text := V.Text;
      if (Pos(#13, Text) <> 0) or (Pos(#10, Text) <> 0) or ((State.MaxLength <> 0) and (Cardinal(Length(Text)) > State.MaxLength)) then
        Exit
    end
    else
    begin
      V := J.Root.Field('checked');
      if (V = nil) or (V.Kind <> jkBoolean) then
        Exit;
      Checked := V.Text = 'true'
    end
  finally
    J.Free
  end;
  if State.Kind = rpkEdit then
  begin
    if Text = State.Text then
      Exit(True);
    Result := Adapter.ChangeText(Source, Text)
  end
  else
  begin
    if Checked = State.Checked then
      Exit(True);
    Result := Adapter.ChangeChecked(Source, Checked)
  end
end;

end.
