// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneBindings;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  Classes, SysUtils, TypInfo, Generics.Collections,
{$ELSE}
  System.Classes, System.SysUtils, System.TypInfo, System.Generics.Collections,
{$ENDIF}
  RuneErrors, RuneHostController, RuneViewModel;

type
  /// <summary>A binding declaration, source type, or model-owned input could not be applied.</summary>
  ERuneBindingError = class(ERuneError);
  /// <summary>The new document was installed, but a post-commit model change could not be synchronized.</summary>
  ERuneBindingPostCommitError = class(ERuneBindingError);
  /// <summary>One-way bindings reject and restore an attempted input; two-way bindings use the published setter.</summary>
  TRuneBindingDirection = (rbOneWay, rbTwoWay);

  /// <summary>Supported scalar and command binding facets.</summary>
  TRuneBindingFacet = (bfCaption, bfEdit, bfCheck, bfEnabled, bfVisible, bfCommand, bfNotify, bfList, bfCombo);

  /// <summary>Declare model-owned bindings for one Rune tree without toolkit event thunks or expressions.</summary>
  /// <remarks>Use on the model and controller's owning thread. The builder may be reused or freed
  /// after loading; detach an embedded window before reloading. The active generation owns an immutable copy of its declarations. Source controls,
  /// their OnClick/OnChange handlers and a live projected form are not additional writers.
  /// Do not patch bound facets through the controller or destroy an endpoint from inside its own callback.
  /// Implement commands on the model. Model setters may normalize or refuse a value; model changes
  /// must notify through SetField or Changed. Getters must be side-effect free. One-way reads may use computed
  /// published getters. A reentrant input is not dispatched while another binding input is being handled.</remarks>
  TRuneBindings = class(TComponent)
  private type

    TSpec = record
      Id, Prop, Guard: string;
      Facet: TRuneBindingFacet;
      Direction: TRuneBindingDirection;
      Action: TNotifyEvent;
    end;

    TSpecs = array of TSpec;
  private
    FSpecs: TSpecs;
    FCommandWatch: TComponent; // ownerless weak observer, even if the model shares this builder's owner
    procedure RetireCommands(Target: TComponent);
    procedure Add(const Id, Prop: string; Facet: TRuneBindingFacet; Direction: TRuneBindingDirection; Action: TNotifyEvent; const Guard: string);
  public
    /// <summary>Release declarations and pre-load command watches; an installed generation is unaffected.</summary>
    destructor Destroy; override;
    /// <summary>Bind the text on a label, button or checkbox to a readable published UnicodeString.</summary>
    procedure Caption(const Id, PropertyName: string);
    /// <summary>Bind a plain, single-line edit's text. Two-way requires a writable published UnicodeString.</summary>
    /// <remarks>Input changes reach the model immediately, not on blur or Enter. Password and multiline
    /// edits are unsupported. Read-only edits accept one-way bindings only. MaxLength counts UTF-16 units.</remarks>
    procedure EditText(const Id, PropertyName: string; Direction: TRuneBindingDirection = rbTwoWay);
    /// <summary>Bind a checkbox to an exact published Boolean; Two-way requires a setter.</summary>
    procedure Checked(const Id, PropertyName: string; Direction: TRuneBindingDirection = rbTwoWay);
    /// <summary>Bind stock Rune list options and selected key to a registered TRuneChoiceList property.</summary>
    /// <remarks>Owns both items and selection. Two-way validates real native selection and runs AcceptChoice.
    /// One-way restores attempted native selections. Choice updates never synthesize select callbacks.</remarks>
    procedure ListChoice(const Id, PropertyName: string; Direction: TRuneBindingDirection = rbTwoWay);
    /// <summary>Bind a native searchable ComboBox to a registered TRuneChoiceList and its selected key.</summary>
    /// <remarks>Target is kind=input with input.type=combo. Up to 4096 options, keys at most 512 UTF-8 bytes,
    /// labels at most 4096 UTF-8 bytes. Secondary Detail is not displayed by ComboBox. The model owns options and
    /// selection; actual changes invalidate stale popup choices, and equal projected snapshots stay quiet.
    /// The search box filters the list, not an editable model value. One-way user choices are restored quietly.</remarks>
    procedure ComboChoice(const Id, PropertyName: string; Direction: TRuneBindingDirection = rbTwoWay);
    /// <summary>Bind a node's enabled state to a readable published Boolean.</summary>
    procedure Enabled(const Id, PropertyName: string);
    /// <summary>Bind subtree visibility to a readable published Boolean.</summary>
    procedure Visible(const Id, PropertyName: string);
    /// <summary>Bind a button to a method on this model; optional CanExecute also owns the button's Enabled facet.</summary>
    /// <remarks>The command receives the model as Sender, not a synthetic native control.</remarks>
    procedure Command(const Id: string; Handler: TNotifyEvent; const CanExecuteProperty: string = '');
    /// <summary>Bind an explicitly named published TNotifyEvent. The assigned receiver must be this model, not a form.</summary>
    /// <remarks>The exact event type, bound receiver and current CanExecute are checked, including at dispatch.
    /// No DFM method name, string expression or untyped method address is executed.</remarks>
    procedure NotifyCommand(const Id, EventProperty: string; const CanExecuteProperty: string = '');
    /// <summary>Validate all declarations, bake initial values into a candidate tree, then atomically replace the document.</summary>
    /// <remarks>IDs are exact wire names; property names are flat Pascal identifiers, resolved case-insensitively.
    /// JSON is bounded to 16 MiB in UTF-8, 128 levels and 1,048,576 values, with up to 65,536 tree nodes and bindings.
    /// The aggregate initial values must also fit the native tree budget. A failed validation or native
    /// load leaves the old document and its subscriptions active. Unbound JSON values retain their semantics.
    /// The native input path gates interactive state. The low-level emit_test_event diagnostic explicitly
    /// bypasses native hit testing and is not an authenticated substitute for real user input.
    /// A model mutation by a retiring receiver is synchronized after commit; a failed synchronization raises
    /// ERuneBindingPostCommitError with the new document already installed. A lost model rejects claimed inputs until the document is replaced; unrelated application routes still work.</remarks>
    procedure LoadBoundTree(Doc: TRuneHostController; Model: TRuneViewModel; const Json: string);
  end;

implementation

uses RuneBindingJson, RuneWireUtf8;

type
  ERuneInputCause = class(Exception)
  public
    CauseClass: string;
  end;

  TCommandWatch = class(TComponent)
  public
    Builder: TRuneBindings;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  end;

  TRule = record
    Spec: TRuneBindings.TSpec;
    Prop, Guard: PPropInfo;
    Node: TRuneJsonValue; // borrowed only during preflight
    MaxLength: Integer;
    LastText: string;
    LastChoices: TRuneChoiceItems;
    LastSelected: string;
    LastFlag, Pending: Boolean;
  end;

  TEditValue = record
    Text: string;
    Rev, Caret: UInt64 end;
    TSession = class(TComponent)private FDoc: TRuneHostController;
    FModel: TRuneViewModel;
    FGen, FToken: UInt64;
    FClaimCount, FBakedBytes: Integer;
    FRules: array of TRule;
    FClaims: TRuneRouteKeys;
    FReady, FDirty, FInitialChanged: Boolean;
    FBusy: Integer;
    function EndpointsValid: Boolean;
    procedure Verify;
    function ReadFlag(P: PPropInfo): Boolean;
    function ReadText(P: PPropInfo): string;
    function ReadAction(Index: Integer): TNotifyEvent;
    procedure ModelChanged(Sender: TObject; const Name: string);
    procedure Sync(Index: Integer; ForceInput: Boolean);
    procedure FlushChanges;
    procedure IndexTree(N: TRuneJsonValue; Map: TDictionary<string, TRuneJsonValue>);
    procedure Validate(Index: Integer; Map: TDictionary<string, TRuneJsonValue>; Written: TDictionary<string, Boolean>);
    procedure Bake(Index: Integer);
    function HandleInput(const E: TRuneHostEvent): TRuneProjectionDecision;
    function ApplyEvent(Index: Integer; const E: TRuneHostEvent): TRuneProjectionDecision;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor CreateSession(Doc: TRuneHostController; Model: TRuneViewModel; const Specs: TRuneBindings.TSpecs);
    procedure Load(const Json: string);
    procedure BeforeDestruction; override;
    destructor Destroy; override;
  end;

procedure Fail(const Msg: string);
begin
  raise ERuneBindingError.Create(Msg)
end;

function Identifier(const S: string): Boolean;
var
  I: Integer;
  C: Char;
begin
  Result := (S <> '') and (Length(S) <= 255);
  if not Result then
    Exit;
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if not(((C >= 'a') and (C <= 'z')) or ((C >= 'A') and (C <= 'Z')) or (C = '_') or ((I > 1) and (C >= '0') and (C <= '9'))) then
      Exit(False)
  end
end;

procedure TRuneBindings.Add(const Id, Prop: string; Facet: TRuneBindingFacet; Direction: TRuneBindingDirection; Action: TNotifyEvent; const Guard: string);
var
  N: Integer;
begin
  if (Id = '') or (Length(WireEncode(Id)) > 1024 * 1024) then
    Fail('A nonempty bounded control ID is required');
  if ((Facet <> bfCommand) and not Identifier(Prop)) or ((Guard <> '') and not Identifier(Guard)) then
    Fail('A flat published Pascal identifier is required for ' + Id);
  if (Facet = bfCommand) and not Assigned(Action) then
    Fail('A command handler is required for ' + Id);
  N := Length(FSpecs);
  if N >= 65536 then
    Fail('Binding declaration limit exceeded');
  SetLength(FSpecs, N + 1);
  FSpecs[N].Id := Id;
  FSpecs[N].Prop := Prop;
  FSpecs[N].Guard := Guard;
  FSpecs[N].Facet := Facet;
  FSpecs[N].Direction := Direction;
  FSpecs[N].Action := Action
end;

procedure TCommandWatch.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if (Operation = opRemove) and (Builder <> nil) then
    Builder.RetireCommands(AComponent);
  inherited
end;

procedure TRuneBindings.RetireCommands(Target: TComponent);
var
  I: Integer;
begin
  for I := 0 to High(FSpecs) do
    if (FSpecs[I].Facet = bfCommand) and (TMethod(FSpecs[I].Action).Data = Pointer(Target)) then
      FSpecs[I].Action := nil
end;

destructor TRuneBindings.Destroy;
begin
  FCommandWatch.Free;
  inherited
end;

procedure TRuneBindings.Caption(const Id, PropertyName: string);
begin
  Add(Id, PropertyName, bfCaption, rbOneWay, nil, '')
end;

procedure TRuneBindings.EditText(const Id, PropertyName: string; Direction: TRuneBindingDirection);
begin
  Add(Id, PropertyName, bfEdit, Direction, nil, '')
end;

procedure TRuneBindings.Checked(const Id, PropertyName: string; Direction: TRuneBindingDirection);
begin
  Add(Id, PropertyName, bfCheck, Direction, nil, '')
end;

procedure TRuneBindings.ListChoice(const Id, PropertyName: string; Direction: TRuneBindingDirection);
begin
  Add(Id, PropertyName, bfList, Direction, nil, '')
end;

procedure TRuneBindings.ComboChoice(const Id, PropertyName: string; Direction: TRuneBindingDirection);
begin
  Add(Id, PropertyName, bfCombo, Direction, nil, '')
end;

procedure TRuneBindings.Enabled(const Id, PropertyName: string);
begin
  Add(Id, PropertyName, bfEnabled, rbOneWay, nil, '')
end;

procedure TRuneBindings.Visible(const Id, PropertyName: string);
begin
  Add(Id, PropertyName, bfVisible, rbOneWay, nil, '')
end;

procedure TRuneBindings.Command(const Id: string; Handler: TNotifyEvent; const CanExecuteProperty: string);
var
  Target: TObject;
begin
  // A typed command must be a currently live method when registered, as for any TNotifyEvent.
  // Watch the exact object now, not just its address when a reusable builder is eventually loaded.
  if not Assigned(Handler) then
    Fail('A command handler is required for ' + Id);
  Target := TObject(TMethod(Handler).Data);
  if not(Target is TRuneViewModel) then
    Fail(Id + ': typed command requires a view model method');
  TRuneViewModel(Target).CheckAccess;
  if FCommandWatch = nil then
  begin
    FCommandWatch := TCommandWatch.Create(nil);
    TCommandWatch(FCommandWatch).Builder := Self
  end;
  TComponent(Target).FreeNotification(FCommandWatch);
  Add(Id, '', bfCommand, rbOneWay, Handler, CanExecuteProperty)
end;

procedure TRuneBindings.NotifyCommand(const Id, EventProperty: string; const CanExecuteProperty: string);
begin
  Add(Id, EventProperty, bfNotify, rbOneWay, nil, CanExecuteProperty)
end;

function GetPublished(Model: TRuneViewModel; const Prop, Id: string; Expected: PTypeInfo; Write: Boolean): PPropInfo;
var
  Kind: PTypeInfo;
begin
  Result := GetPropInfo(Model.ClassInfo, {$IFDEF FPC}UTF8Encode(Prop){$ELSE}Prop{$ENDIF});
  if Result = nil then
    Fail(Id + ': unknown published property ' + Prop);
  Kind := {$IFDEF FPC}Result^.PropType{$ELSE}Result^.PropType^{$ENDIF};
  if (Kind <> Expected) or {$IFDEF FPC}not IsReadableProp(Result) or (Write and not IsWriteableProp(Result)){$ELSE}(Result^.GetProc = nil) or (Write and (Result^.SetProc = nil)){$ENDIF} then
    Fail(Id + ': incompatible or inaccessible published property ' + Prop)
end;

function RequireField(N: TRuneJsonValue; const Name: string; K: TRuneJsonKind): TRuneJsonValue;
begin
  Result := N.Field(Name);
  if (Result = nil) or (Result.Kind <> K) then
    Fail('Missing or invalid JSON field ' + Name)
end;

function OptionalFlag(N: TRuneJsonValue; const Name: string; Default: Boolean): Boolean;
var
  V: TRuneJsonValue;
begin
  V := N.Field(Name);
  if V = nil then
    Exit(Default);
  if V.Kind <> jkBoolean then
    Fail('Expected Boolean JSON field ' + Name);
  Result := V.Text = 'true'
end;

procedure ValidateEdit(const Text: string; MaxLength: Integer);
begin
  WireEncode(Text);
  if (Pos(#13, Text) > 0) or (Pos(#10, Text) > 0) or ((MaxLength > 0) and (Length(Text) > MaxLength)) then
    Fail('Text does not fit the declared single-line edit')
end;

function ScalarCount(const S: string): UInt64;
var
  I: Integer;
begin
  Result := 0;
  for I := 1 to Length(S) do
    if (Ord(S[I]) < $DC00) or (Ord(S[I]) > $DFFF) then
      Inc(Result)
end;

function ParseEdit(N: TRuneJsonValue; MaxLength: Integer): TEditValue;
begin
  if N.Kind <> jkObject then
    Fail('Expected edit state object');
  Result.Text := RequireField(N, 'text', jkString).Text;
  ValidateEdit(Result.Text, MaxLength);
  Result.Rev := RuneBindingUInt(N.Field('rev'));
  Result.Caret := RuneBindingUInt(N.Field('caret'));
  if (Result.Rev = High(UInt64)) or (Result.Caret > ScalarCount(Result.Text)) then
    Fail('Invalid edit revision or caret')
end;

function NativeEdit(Doc: TRuneHostController; const Id: string; MaxLength: Integer): TEditValue;
var
  J: TRuneBindingJson;
begin
  J := TRuneBindingJson.Create(Doc.ReadEditJson(Id));
  try
    Result := ParseEdit(J.Root, MaxLength)
  finally
    J.Free
  end
end;

constructor TSession.CreateSession(Doc: TRuneHostController; Model: TRuneViewModel; const Specs: TRuneBindings.TSpecs);
var
  I: Integer;
begin
  inherited Create(nil);
  FDoc := Doc;
  FModel := Model;
  FDoc.FreeNotification(Self);
  FModel.FreeNotification(Self);
  FGen := FDoc.Generation;
  SetLength(FRules, Length(Specs));
  for I := 0 to High(Specs) do
    FRules[I].Spec := Specs[I]
end;

procedure TSession.BeforeDestruction;
begin
  if FBusy <> 0 then
    Fail('Defer binding session destruction until its callback returns');
  inherited
end;

destructor TSession.Destroy;
begin
  if (FModel <> nil) and (FToken <> 0) then
    FModel.Unsubscribe(FToken);
  inherited
end;

procedure TSession.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if Operation = opRemove then
  begin
    if AComponent = FModel then
    begin
      FModel := nil;
      FToken := 0
    end;
    if AComponent = FDoc then
      FDoc := nil
  end;
  inherited
end;

function TSession.EndpointsValid: Boolean;
begin
  Result := (FDoc <> nil) and (FModel <> nil) and (FGen = FDoc.Generation) and not(csDestroying in FModel.ComponentState) and not(csDestroying in FDoc.ComponentState)
end;

procedure TSession.Verify;
begin
  if not EndpointsValid then
    Fail('Binding model or document generation is no longer live')
end;

function TSession.ReadFlag(P: PPropInfo): Boolean;
begin
  Verify;
  Result := GetOrdProp(FModel, P) <> 0;
  Verify
end;

function TSession.ReadText(P: PPropInfo): string;
begin
  Verify;
  Result := {$IFDEF FPC}GetUnicodeStrProp{$ELSE}GetStrProp{$ENDIF}(FModel, P);
  Verify
end;

function TSession.ReadAction(Index: Integer): TNotifyEvent;
var
  M: TMethod;
begin
  Verify;
  if FRules[Index].Spec.Facet = bfCommand then
    Result := FRules[Index].Spec.Action
  else
  begin
    M := GetMethodProp(FModel, FRules[Index].Prop);
    Verify;
    TMethod(Result) := M
  end;
  if not Assigned(Result) or (TMethod(Result).Data <> Pointer(FModel)) then
    Fail(FRules[Index].Spec.Id + ': command receiver must be this model')
end;

procedure TSession.IndexTree(N: TRuneJsonValue; Map: TDictionary<string, TRuneJsonValue>);
var
  K: TRuneJsonValue;
  I: Integer;
  Id: string;
begin
  if N.Kind <> jkObject then
    Fail('Tree node must be an object');
  Id := RequireField(N, 'name', jkString).Text;
  RequireField(N, 'kind', jkString);
  if Id = '' then
    Fail('Missing tree node identifier');
  if Map.ContainsKey(Id) then
    Fail('Duplicate tree node ID: ' + Id);
  if Map.Count >= 65536 then
    Fail('Binding tree node limit exceeded');
  Map.Add(Id, N);
  K := N.Field('children');
  if K = nil then
    Exit;
  if K.Kind <> jkArray then
    Fail('Tree children must be an array');
  for I := 0 to K.Count - 1 do
    IndexTree(K.Child(I), Map)
end;

function IsBitNumber(V: TRuneJsonValue): Boolean;
var
  I, J, PointAt, FirstNonZero, MantissaDigits, Exponent, Digit, Count: Integer;
  NegativeExponent, Negative: Boolean;
  C: Char;
  S: string;
begin
  Result := False;
  if (V = nil) or (V.Kind <> jkNumber) then
    Exit;
  S := V.Text;
  I := 1;
  Negative := S[I] = '-';
  if Negative then
    Inc(I);
  PointAt := -1;
  FirstNonZero := -1;
  MantissaDigits := 0;
  Count := 0;
  while I <= Length(S) do
  begin
    C := S[I];
    if (C = 'e') or (C = 'E') then
      Break;
    Inc(I);
    if C = '.' then
    begin
      PointAt := MantissaDigits;
      Continue
    end;
    if C <> '0' then
    begin
      Inc(Count);
      if C <> '1' then
        Exit;
      FirstNonZero := MantissaDigits
    end;
    Inc(MantissaDigits)
  end;
  if Count = 0 then
    Exit(True);
  if Negative or (Count <> 1) then
    Exit;
  if PointAt < 0 then
    PointAt := MantissaDigits;
  Exponent := 0;
  NegativeExponent := False;
  if I <= Length(S) then
  begin
    Inc(I);
    if S[I] = '-' then
    begin
      NegativeExponent := True;
      Inc(I)
    end
    else if S[I] = '+' then
      Inc(I);
    for J := I to Length(S) do
    begin
      Digit := Ord(S[J]) - Ord('0');
      if Exponent > 16777216 then
        Exit;
      Exponent := Exponent * 10 + Digit
    end;
    if NegativeExponent then
      Exponent := -Exponent
  end;
  Result := (PointAt - FirstNonZero - 1 + Exponent) = 0
end;

function ChoiceArrayBytes(const Items: TRuneChoiceItems): Integer;
var
  I, N: Integer;
begin
  Result := 2;
  for I := 0 to High(Items) do
  begin
    N := 96 + RuneBindingQuotedBytes(Items[I].Key) + RuneBindingQuotedBytes(Items[I].Caption) + RuneBindingQuotedBytes(Items[I].Detail);
    if N > 16 * 1024 * 1024 - Result then
      Fail('Choice snapshot exceeds native list budget');
    Inc(Result, N)
  end
end;

function ChoiceArray(const Items: TRuneChoiceItems; const Selected: string; out SelectedIndex: Integer): string;
var
  B: TRuneJsonBuilder;
  I: Integer;
begin
  ChoiceArrayBytes(Items);
  SelectedIndex := -1;
  B := TRuneJsonBuilder.Create;
  try
    B.Append('[');
    for I := 0 to High(Items) do
    begin
      if I <> 0 then
        B.Append(',');
      B.Append('{"key":');
      B.Append(RuneBindingQuote(Items[I].Key));
      B.Append(',"text":');
      B.Append(RuneBindingQuote(Items[I].Caption));
      B.Append(',"detail":');
      B.Append(RuneBindingQuote(Items[I].Detail));
      if Items[I].Enabled then
        B.Append(',"enabled":true')
      else
        B.Append(',"enabled":false');
      if Items[I].Key = Selected then
      begin
        SelectedIndex := I;
        B.Append(',"selected":true}')
      end
      else
        B.Append(',"selected":false}')
    end;
    B.Append(']');
    Result := B.Value
  finally
    B.Free
  end
end;

function SameChoices(const A, B: TRuneChoiceItems): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(A) <> Length(B) then
    Exit;
  for I := 0 to High(A) do
    if (A[I].Key <> B[I].Key) or (A[I].Caption <> B[I].Caption) or (A[I].Detail <> B[I].Detail) or (A[I].Enabled <> B[I].Enabled) then
      Exit;
  Result := True
end;

procedure ValidateSourceList(N: TRuneJsonValue);
var
  Arr, Item, V: TRuneJsonValue;
  Keys: TDictionary<string, Boolean>;
  I, Count: Integer;
  Key: string;
  Index: UInt64;
begin
  Arr := N.Field('items');
  Count := 0;
  if Arr <> nil then
  begin
    if Arr.Kind <> jkArray then
      Fail('Expected stock list items array');
    Count := Arr.Count;
    if Count > 65536 then
      Fail('Stock list source exceeds choice count limit');
    Keys := TDictionary<string, Boolean>.Create;
    try
      for I := 0 to Count - 1 do
      begin
        Item := Arr.Child(I);
        if Item.Kind <> jkObject then
          Fail('Expected list item object');
        Key := RequireField(Item, 'key', jkString).Text;
        if not RuneChoiceKeyValid(Key) or Keys.ContainsKey(Key) then
          Fail('Invalid source list key');
        Keys.Add(Key, True);
        RequireField(Item, 'text', jkString);
        V := Item.Field('detail');
        if (V <> nil) and (V.Kind <> jkString) then
          Fail('Invalid source list detail');
        OptionalFlag(Item, 'selected', False);
        OptionalFlag(Item, 'enabled', True)
      end
    finally
      Keys.Free
    end
  end;
  V := N.Field('selected_index');
  if (V <> nil) and (V.Kind <> jkNull) and (V.Text <> '-1') then
  begin
    Index := RuneBindingUInt(V);
    if Index >= UInt64(Count) then
      Fail('Invalid source list selection index')
  end
  else if (V <> nil) and (V.Kind <> jkNull) and (V.Kind <> jkNumber) then
    Fail('Invalid source list selection index')
end;

function ComboArrayBytes(const Items: TRuneChoiceItems): Integer;
var
  I, N: Integer;
begin
  if Length(Items) > 4096 then
    Fail('ComboBox accepts at most 4096 options');
  Result := 2;
  for I := 0 to High(Items) do
  begin
    if (Length(Items[I].Key) > 512) or (Length(WireEncode(Items[I].Key)) > 512) or (Length(Items[I].Caption) > 4096) or (Length(WireEncode(Items[I].Caption)) > 4096) then
      Fail('ComboBox key or caption exceeds its UTF-8 limit');
    N := 80 + RuneBindingQuotedBytes(Items[I].Key) + RuneBindingQuotedBytes(Items[I].Caption);
    if N > 16 * 1024 * 1024 - Result then
      Fail('ComboBox options exceed native JSON budget');
    Inc(Result, N)
  end
end;

function ComboArray(const Items: TRuneChoiceItems): string;
var
  B: TRuneJsonBuilder;
  I: Integer;
begin
  ComboArrayBytes(Items);
  B := TRuneJsonBuilder.Create;
  try
    B.Append('[');
    for I := 0 to High(Items) do
    begin
      if I <> 0 then
        B.Append(',');
      B.Append('{"key":');
      B.Append(RuneBindingQuote(Items[I].Key));
      B.Append(',"label":');
      B.Append(RuneBindingQuote(Items[I].Caption));
      if Items[I].Enabled then
        B.Append(',"enabled":true}')
      else
        B.Append(',"enabled":false}')
    end;
    B.Append(']');
    Result := B.Value
  finally
    B.Free
  end
end;

function ComboPatch(const Items: TRuneChoiceItems; const Selected: string): string;
var
  Key: string;
begin
  if Selected = '' then
    Key := 'null'
  else
    Key := RuneBindingQuote(Selected);
  Result := '{"options":' + ComboArray(Items) + ',"selected":' + Key + '}'
end;

function SameComboOptions(const A, B: TRuneChoiceItems): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(A) <> Length(B) then
    Exit;
  for I := 0 to High(A) do
    if (A[I].Key <> B[I].Key) or (A[I].Caption <> B[I].Caption) or (A[I].Enabled <> B[I].Enabled) then
      Exit;
  Result := True
end;

function HasEnabledChoice(const Items: TRuneChoiceItems; const Key: string): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(Items) do
    if Items[I].Key = Key then
      Exit(Items[I].Enabled);
  Result := False
end;

procedure ValidateSourceCombo(N: TRuneJsonValue);
var
  Spec, Arr, Option, V: TRuneJsonValue;
  Keys: TDictionary<string, Boolean>;
  I, Expected: Integer;
  Key, Caption: string;
begin
  Spec := RequireField(N, 'input', jkObject);
  if RequireField(Spec, 'type', jkString).Text <> 'combo' then
    Fail('ComboChoice requires input type combo');
  V := Spec.Field('selected');
  Expected := 2;
  if V <> nil then
    Inc(Expected);
  if Spec.Count <> Expected then
    Fail('Unknown field in ComboBox input');
  Arr := RequireField(Spec, 'options', jkArray);
  if Arr.Count > 4096 then
    Fail('ComboBox source exceeds options limit');
  Keys := TDictionary<string, Boolean>.Create;
  try
    for I := 0 to Arr.Count - 1 do
    begin
      Option := Arr.Child(I);
      if Option.Kind <> jkObject then
        Fail('Expected ComboBox option object');
      Key := RequireField(Option, 'key', jkString).Text;
      Caption := RequireField(Option, 'label', jkString).Text;
      if not RuneChoiceKeyValid(Key) or (Length(WireEncode(Key)) > 512) or (Length(WireEncode(Caption)) > 4096) or Keys.ContainsKey(Key) then
        Fail('Invalid duplicate or overlong ComboBox source option');
      Expected := 2;
      if Option.Field('enabled') <> nil then
        Inc(Expected);
      if Option.Count <> Expected then
        Fail('Unknown field in ComboBox source option');
      OptionalFlag(Option, 'enabled', True);
      Keys.Add(Key, True)
    end;
    if V <> nil then
      if (V.Kind <> jkNull) and ((V.Kind <> jkString) or (not Keys.ContainsKey(V.Text))) then
        Fail('Invalid ComboBox source selection')
  finally
    Keys.Free
  end
end;

procedure TSession.Validate(Index: Integer; Map: TDictionary<string, TRuneJsonValue>; Written: TDictionary<string, Boolean>);
var
  R: ^TRule;
  N, V: TRuneJsonValue;
  Id, K, Key: string;
  Max: UInt64;
  procedure Own(const Facet: string);
  var
    FacetKey: string;
  begin
    FacetKey := Id + #0 + Facet;
    if Written.ContainsKey(FacetKey) then
      Fail(Id + ': repeated writer for ' + Facet);
    Written.Add(FacetKey, True)
  end;
  procedure Claim(const EventKind: string);
  begin
    FClaims[FClaimCount].ControlId := Id;
    FClaims[FClaimCount].Kind := EventKind;
    Inc(FClaimCount)
  end;
  procedure TextSource(CheckLength: Boolean);
  begin
    V := N.Field('text');
    if V = nil then
      Exit;
    if V.Kind = jkNull then
      Exit; // serde Option<String>
    if V.Kind <> jkString then
      Fail(Id + ': expected text string');
    if CheckLength then
      ValidateEdit(V.Text, R^.MaxLength)
  end;

begin
  R := @FRules[Index];
  Id := R^.Spec.Id;
  if not Map.TryGetValue(Id, N) then
    Fail('Binding target not found: ' + Id);
  R^.Node := N;
  K := RequireField(N, 'kind', jkString).Text;
  case R^.Spec.Facet of
    bfCaption:
      begin
        Own('text');
        if (K <> 'label') and (K <> 'button') and (K <> 'checkbox') then
          Fail(Id + ': caption requires label, button or checkbox');
        TextSource(False);
        R^.Prop := GetPublished(FModel, R^.Spec.Prop, Id, TypeInfo(UnicodeString), False)
      end;
    bfEdit:
      begin
        Own('text');
        if K <> 'edit' then
          Fail(Id + ': edit binding requires edit');
        if OptionalFlag(N, 'password', False) or OptionalFlag(N, 'multiline', False) then
          Fail(Id + ': protected or multiline edit not supported');
        if OptionalFlag(N, 'read_only', False) and (R^.Spec.Direction = rbTwoWay) then
          Fail(Id + ': cannot write read-only edit');
        V := N.Field('max_length');
        if V <> nil then
        begin
          Max := RuneBindingUInt(V);
          if Max > UInt64(MaxInt) then
            Fail(Id + ': invalid max_length');
          R^.MaxLength := Integer(Max)
        end;
        TextSource(True);
        R^.Prop := GetPublished(FModel, R^.Spec.Prop, Id, TypeInfo(UnicodeString), R^.Spec.Direction = rbTwoWay);
        Claim('change')
      end;
    bfCheck:
      begin
        Own('value');
        if K <> 'checkbox' then
          Fail(Id + ': checked binding requires checkbox');
        V := N.Field('value');
        if (V <> nil) and not IsBitNumber(V) then
          Fail(Id + ': expected checkbox value 0 or 1');
        R^.Prop := GetPublished(FModel, R^.Spec.Prop, Id, TypeInfo(Boolean), R^.Spec.Direction = rbTwoWay);
        Claim('change')
      end;
    bfList:
      begin
        Own('items');
        Own('selected_index');
        if K <> 'list' then
          Fail(Id + ': ListChoice requires a stock list');
        ValidateSourceList(N);
        R^.Prop := GetPublished(FModel, R^.Spec.Prop, Id, TypeInfo(TRuneChoiceList), False);
        Claim('select')
      end;
    bfCombo:
      begin
        Own('input');
        if K <> 'input' then
          Fail(Id + ': ComboChoice requires an authored input');
        ValidateSourceCombo(N);
        R^.Prop := GetPublished(FModel, R^.Spec.Prop, Id, TypeInfo(TRuneChoiceList), False);
        Claim('change')
      end;
    bfEnabled, bfVisible:
      begin
        if R^.Spec.Facet = bfEnabled then
          Key := 'enabled'
        else
          Key := 'visible';
        OptionalFlag(N, Key, True);
        Own(Key);
        R^.Prop := GetPublished(FModel, R^.Spec.Prop, Id, TypeInfo(Boolean), False)
      end;
    bfCommand, bfNotify:
      begin
        Own('press');
        if K <> 'button' then
          Fail(Id + ': command requires a button');
        if R^.Spec.Facet = bfNotify then
          R^.Prop := GetPublished(FModel, R^.Spec.Prop, Id, TypeInfo(TNotifyEvent), False);
        if R^.Spec.Guard <> '' then
        begin
          Own('enabled');
          OptionalFlag(N, 'enabled', True);
          R^.Guard := GetPublished(FModel, R^.Spec.Guard, Id, TypeInfo(Boolean), False)
        end;
        Claim('press')
      end
  end;
  if R^.Prop <> nil then
    R^.Spec.Prop := string(R^.Prop^.Name);
  if R^.Guard <> nil then
    R^.Spec.Guard := string(R^.Guard^.Name)
end;

procedure TSession.Bake(Index: Integer);
var
  R: ^TRule;
  Choices: TRuneChoiceList;
  At: Integer;
  Data: string;
  procedure Reserve(N: Integer);
  begin
    if N > 16 * 1024 * 1024 - FBakedBytes then
      Fail('Combined initial binding values exceed the native tree budget');
    Inc(FBakedBytes, N)
  end;

begin
  R := @FRules[Index];
  case R^.Spec.Facet of
    bfCaption, bfEdit:
      begin
        R^.LastText := ReadText(R^.Prop);
        Reserve(RuneBindingQuotedBytes(R^.LastText));
        if R^.Spec.Facet = bfEdit then
          ValidateEdit(R^.LastText, R^.MaxLength);
        R^.Node.SetString('text', R^.LastText)
      end;
    bfCheck:
      begin
        Reserve(1);
        R^.LastFlag := ReadFlag(R^.Prop);
        R^.Node.SetBit('value', R^.LastFlag)
      end;
    bfList:
      begin
        Choices := FModel.ResolveChoices(R^.Spec.Prop);
        Verify;
        R^.LastChoices := Choices.Snapshot;
        R^.LastSelected := Choices.SelectedKey;
        Verify;
        Reserve(ChoiceArrayBytes(R^.LastChoices) + 16);
        Data := ChoiceArray(R^.LastChoices, R^.LastSelected, At);
        R^.Node.SetArrayJson('items', Data);
        R^.Node.SetInteger('selected_index', At)
      end;
    bfCombo:
      begin
        Choices := FModel.ResolveChoices(R^.Spec.Prop);
        Verify;
        R^.LastChoices := Choices.Snapshot;
        R^.LastSelected := Choices.SelectedKey;
        Verify;
        Reserve(ComboArrayBytes(R^.LastChoices) + RuneBindingQuotedBytes(R^.LastSelected) + 32);
        Data := ComboArray(R^.LastChoices);
        R^.Node.Field('input').SetArrayJson('options', Data);
        R^.Node.Field('input').SetNullableString('selected', R^.LastSelected)
      end;
    bfEnabled:
      begin
        Reserve(5);
        R^.LastFlag := ReadFlag(R^.Prop);
        R^.Node.SetFlag('enabled', R^.LastFlag)
      end;
    bfVisible:
      begin
        Reserve(5);
        R^.LastFlag := ReadFlag(R^.Prop);
        R^.Node.SetFlag('visible', R^.LastFlag)
      end;
    bfCommand, bfNotify:
      begin
        ReadAction(Index);
        if R^.Guard <> nil then
        begin
          Reserve(5);
          R^.LastFlag := ReadFlag(R^.Guard);
          R^.Node.SetFlag('enabled', R^.LastFlag)
        end
      end
  end;
  R^.Node := nil
end;

procedure TSession.Load(const Json: string);
var
  J: TRuneBindingJson;
  Map: TDictionary<string, TRuneJsonValue>;
  Written: TDictionary<string, Boolean>;
  I: Integer;
  Encoded: string;
begin
  J := nil;
  Map := nil;
  Written := nil;
  Inc(FBusy);
  try
    J := TRuneBindingJson.Create(Json);
    Map := TDictionary<string, TRuneJsonValue>.Create;
    Written := TDictionary<string, Boolean>.Create;
    IndexTree(J.Root, Map);
    SetLength(FClaims, Length(FRules));
    for I := 0 to High(FRules) do
    begin
      Verify;
      Validate(I, Map, Written)
    end;
    SetLength(FClaims, FClaimCount);
    Verify;
    FToken := FModel.Subscribe(ModelChanged);
    for I := 0 to High(FRules) do
      Bake(I);
    Verify;
    if FInitialChanged then
      Fail('The model changed during binding preflight; getters must be pure');
    Encoded := J.Encode;
    Verify;
    FDoc.LoadClaimedTree(Encoded, Self, HandleInput, FClaims);
    // Retiring the previous document can run its destructor after the native commit.
    // A retiring observer may have changed the candidate model, or destroyed it.
    FGen := FDoc.Generation;
    FReady := True;
    if (FModel <> nil) and FInitialChanged then
    begin
      for I := 0 to High(FRules) do
        FRules[I].Pending := True;
      FDirty := True;
      try
        FlushChanges
      except
        on X: Exception do
          raise ERuneBindingPostCommitError.Create('New tree installed; model refresh failed (' + string(X.ClassName) + ')')
      end
    end
  finally
    Written.Free;
    Map.Free;
    J.Free;
    Dec(FBusy)
  end
end;

procedure TRuneBindings.LoadBoundTree(Doc: TRuneHostController; Model: TRuneViewModel; const Json: string);
var
  S: TSession;
begin
  if (Doc = nil) or (Model = nil) then
    Fail('Document and model are required');
  Doc.CheckCanClose;
  Model.CheckAccess;
  if (csDestroying in Doc.ComponentState) or (csDestroying in Model.ComponentState) then
    Fail('Binding endpoint is being destroyed');
  S := TSession.CreateSession(Doc, Model, FSpecs);
  try
    S.Load(Json)
  except
    if S.Owner = nil then
      S.Free;
    raise
  end
end;

procedure TSession.Sync(Index: Integer; ForceInput: Boolean);
var
  R: ^TRule;
  S: string;
  Flag: Boolean;
  Current: TEditValue;
  Choices: TRuneChoiceList;
  Items: TRuneChoiceItems;
  At: Integer;
  Data: string;
begin
  Verify;
  R := @FRules[Index];
  case R^.Spec.Facet of
    bfCaption:
      begin
        S := ReadText(R^.Prop);
        if S = R^.LastText then
          Exit;
        FDoc.SetText(R^.Spec.Id, S);
        Verify;
        R^.LastText := S
      end;
    bfEdit:
      begin
        S := ReadText(R^.Prop);
        ValidateEdit(S, R^.MaxLength);
        if not ForceInput and (S = R^.LastText) then
          Exit;
        Current := NativeEdit(FDoc, R^.Spec.Id, R^.MaxLength);
        Verify;
        if S <> Current.Text then
        begin
          FDoc.PatchEditJson(R^.Spec.Id, '{"rev":' + UnicodeString(UIntToStr(Current.Rev)) + ',"text":' + RuneBindingQuote(S) + '}');
          Verify
        end;
        R^.LastText := S
      end;
    bfCheck:
      begin
        Flag := ReadFlag(R^.Prop);
        if Flag = R^.LastFlag then
          Exit;
        FDoc.SetChecked(R^.Spec.Id, Flag);
        Verify;
        R^.LastFlag := Flag
      end;
    bfList:
      begin
        Choices := FModel.ResolveChoices(R^.Spec.Prop);
        Verify;
        Items := Choices.Snapshot;
        S := Choices.SelectedKey;
        Verify;
        if not ForceInput and (S = R^.LastSelected) and SameChoices(Items, R^.LastChoices) then
          Exit;
        Data := ChoiceArray(Items, S, At);
        FDoc.PatchListItemsJson(R^.Spec.Id, Data);
        Verify;
        R^.LastChoices := Items;
        R^.LastSelected := S
      end;
    bfCombo:
      begin
        Choices := FModel.ResolveChoices(R^.Spec.Prop);
        Verify;
        Items := Choices.Snapshot;
        S := Choices.SelectedKey;
        Verify;
        if not ForceInput and (S = R^.LastSelected) and SameComboOptions(Items, R^.LastChoices) then
          Exit;
        Data := ComboPatch(Items, S);
        FDoc.PatchInputJson(R^.Spec.Id, Data);
        Verify;
        R^.LastChoices := Items;
        R^.LastSelected := S
      end;
    bfEnabled, bfVisible, bfCommand, bfNotify:
      begin
        if R^.Spec.Facet in [bfCommand, bfNotify] then
        begin
          if R^.Guard = nil then
            Exit;
          Flag := ReadFlag(R^.Guard)
        end
        else
          Flag := ReadFlag(R^.Prop);
        if Flag = R^.LastFlag then
          Exit;
        if R^.Spec.Facet = bfVisible then
          FDoc.SetVisible(R^.Spec.Id, Flag)
        else
          FDoc.SetEnabled(R^.Spec.Id, Flag);
        Verify;
        R^.LastFlag := Flag
      end
  end
end;

procedure TSession.FlushChanges;
var
  I, Pass: Integer;
  FirstFailure: string;
begin
  Pass := 0;
  FirstFailure := '';
  while FDirty do
  begin
    Inc(Pass);
    if Pass > 16 then
      Fail('Binding reads must not recursively change the model');
    FDirty := False;
    for I := 0 to High(FRules) do
      if FRules[I].Pending then
      begin
        FRules[I].Pending := False;
        try
          Sync(I, False)
        except
          on X: Exception do
            if FirstFailure = '' then
              FirstFailure := FRules[I].Spec.Id + ' (' + string(X.ClassName) + ')'
        end;
        if not EndpointsValid then
        begin
          FDirty := False;
          Break
        end
      end
  end;
  // Other bindings for the same property still get one delivery. Changed can retry a failed read.
  if FirstFailure <> '' then
    Fail('Model binding update failed: ' + FirstFailure)
end;

procedure TSession.ModelChanged(Sender: TObject; const Name: string);
var
  I: Integer;
begin
  if not FReady then
  begin
    FInitialChanged := True;
    Exit
  end;
  if (Sender <> FModel) or not EndpointsValid then
    Exit;
  FDoc.CallbackActive; // asserts owner thread, including notifications not originating from Rune
  for I := 0 to High(FRules) do
    if (FRules[I].Spec.Prop = Name) or (FRules[I].Spec.Guard = Name) then
    begin
      FRules[I].Pending := True;
      FDirty := True
    end;
  if FBusy <> 0 then
    Exit;
  Inc(FBusy);
  try
    FlushChanges
  finally
    Dec(FBusy)
  end
end;

function TSession.ApplyEvent(Index: Integer; const E: TRuneHostEvent): TRuneProjectionDecision;
var
  R: ^TRule;
  J: TRuneBindingJson;
  Incoming, Current: TEditValue;
  Flag: Boolean;
  Action: TNotifyEvent;
  FirstFailure: string;
  Cause: ERuneInputCause;
  At: UInt64;
  Key, Caption, PreviousSelected: string;
  Choices: TRuneChoiceList;
  Accepted, ForceCorrection: Boolean;
begin
  R := @FRules[Index];
  Result := rpdRejected;
  // A typed getter or user action is never called for malformed or stale input.
  J := nil;
  Flag := False;
  try
    try
      J := TRuneBindingJson.Create(E.Payload);
      if J.Root.Kind <> jkObject then
        Exit;
      case R^.Spec.Facet of
        bfCommand, bfNotify:
          if J.Root.Count <> 0 then
            Exit;
        bfEdit:
          begin
            if J.Root.Count <> 3 then
              Exit;
            Incoming := ParseEdit(J.Root, R^.MaxLength);
            Current := NativeEdit(FDoc, R^.Spec.Id, R^.MaxLength);
            Verify;
            if (Current.Rev <> Incoming.Rev) or (Current.Caret <> Incoming.Caret) or (Current.Text <> Incoming.Text) then
              Exit
          end;
        bfList:
          begin
            if J.Root.Count <> 3 then
              Exit;
            At := RuneBindingUInt(J.Root.Field('index'));
            Key := RequireField(J.Root, 'key', jkString).Text;
            Caption := RequireField(J.Root, 'text', jkString).Text;
            if At >= UInt64(Length(R^.LastChoices)) then
              Exit;
            if (R^.LastChoices[Integer(At)].Key <> Key) or (R^.LastChoices[Integer(At)].Caption <> Caption) or not R^.LastChoices[Integer(At)].Enabled then
              Exit
          end;
        bfCombo:
          begin
            if J.Root.Count <> 1 then
              Exit;
            Key := RequireField(J.Root, 'selected', jkString).Text;
            if not HasEnabledChoice(R^.LastChoices, Key) then
              Exit
          end;
        bfCheck:
          begin
            if J.Root.Count <> 1 then
              Exit;
            Flag := RequireField(J.Root, 'checked', jkBoolean).Text = 'true'
          end;
      else
        Exit
      end;
    except
      on ERuneProtocolError do
        Exit;
      on ERuneBindingError do
        Exit
    end;
    if R^.Spec.Facet in [bfCommand, bfNotify] then
    begin
      // Resolve a published event before the final CanExecute check. No callback target is guessed.
      Action := ReadAction(Index);
      if (R^.Guard <> nil) and not ReadFlag(R^.Guard) then
        Exit;
      Verify;
      Action(FModel);
      Verify;
      Exit(rpdHandled)
    end;
    if R^.Spec.Facet in [bfList, bfCombo] then
    begin
      // Genuine select callbacks follow native optimistic selection of exactly this item.
      // Use observed native key as cache until successful readback/correction.
      PreviousSelected := R^.LastSelected;
      R^.LastSelected := Key;
      Accepted := False;
      FirstFailure := '';
      try
        if R^.Spec.Direction = rbTwoWay then
        begin
          Choices := FModel.ResolveChoices(R^.Spec.Prop);
          Verify;
          Accepted := Choices.SelectFromUser(Key);
          Verify
        end
      except
        on X: Exception do
          FirstFailure := string(X.ClassName)
      end;
      ForceCorrection := not Accepted or (FirstFailure <> '');
      if EndpointsValid then
        try
          Sync(Index, ForceCorrection)
        except
          on X: Exception do
          begin
            if FirstFailure = '' then
              FirstFailure := string(X.ClassName);
            // A shared choice model can validly exceed the narrower ComboBox destination limits.
            // The model remains authoritative, but cannot replace this view. Restore the last
            // successfully applied native snapshot after the optimistic gesture if possible.
            if (R^.Spec.Facet = bfCombo) and EndpointsValid then
              try
                FDoc.PatchInputJson(R^.Spec.Id, ComboPatch(R^.LastChoices, PreviousSelected));
                Verify;
                R^.LastSelected := PreviousSelected
              except
                on Exception do; // Keep the first failure. The next valid model snapshot may recover.
              end
          end
        end;
      if FirstFailure <> '' then
      begin
        Cause := ERuneInputCause.Create('Bound list input failed');
        Cause.CauseClass := FirstFailure;
        raise Cause
      end;
      if Accepted then
        Result := rpdHandled;
      Exit
    end;
    if R^.Spec.Facet = bfCheck then
      R^.LastFlag := Flag;
    FirstFailure := '';
    try
      if R^.Spec.Direction = rbTwoWay then
      begin
        if R^.Spec.Facet = bfEdit then
        begin
          if ReadText(R^.Prop) <> Incoming.Text then {$IFDEF FPC}SetUnicodeStrProp{$ELSE}SetStrProp{$ENDIF}(FModel, R^.Prop, Incoming.Text)
        end
        else if ReadFlag(R^.Prop) <> Flag then
          SetOrdProp(FModel, R^.Prop, Ord(Flag));
        Verify;
        Result := rpdHandled
      end
    except
      on X: Exception do
        FirstFailure := string(X.ClassName)
    end;
    // Reconcile with the authoritative getter even when the setter assigned before raising.
    // Do not lose the first cause if the correction itself also fails.
    if EndpointsValid then
      try
        Sync(Index, True)
      except
        on X: Exception do
          if FirstFailure = '' then
            FirstFailure := string(X.ClassName)
      end;
    if FirstFailure <> '' then
    begin
      Cause := ERuneInputCause.Create('Bound input failed');
      Cause.CauseClass := FirstFailure;
      raise Cause
    end;
  finally
    J.Free
  end
end;

function TSession.HandleInput(const E: TRuneHostEvent): TRuneProjectionDecision;
var
  I: Integer;
  Match: Boolean;
  FirstFailure: string;
begin
  Result := rpdRejected;
  if not FReady or not EndpointsValid or (FBusy <> 0) then
    Exit;
  FDoc.CallbackActive;
  for I := 0 to High(FRules) do
    if FRules[I].Spec.Id = E.ControlId then
    begin
      Match := ((E.Kind = 'change') and (FRules[I].Spec.Facet in [bfEdit, bfCheck, bfCombo])) or ((E.Kind = 'press') and (FRules[I].Spec.Facet in [bfCommand, bfNotify])) or
        ((E.Kind = 'select') and (FRules[I].Spec.Facet = bfList));
      if not Match then
        Continue;
      Inc(FBusy);
      try
        FirstFailure := '';
        try
          Result := ApplyEvent(I, E)
        except
          // Only this own internally generated safe class name is retained; user text is never copied.
          on X: ERuneInputCause do
            FirstFailure := X.CauseClass;
          on X: Exception do
            FirstFailure := string(X.ClassName)
        end;
        if EndpointsValid then
          try
            FlushChanges
          except
            on X: Exception do
              if FirstFailure = '' then
                FirstFailure := string(X.ClassName)
          end;
        if FirstFailure <> '' then
          Fail(E.ControlId + '/' + E.Kind + ': binding callback failed (' + FirstFailure + ')')
      finally
        Dec(FBusy)
      end;
      Exit
    end
end;

end.
