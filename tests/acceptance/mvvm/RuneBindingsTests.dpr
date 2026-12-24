// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneBindingsTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF UNIX}cthreads, {$ENDIF}
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneBindings, RuneBindingJson, RuneHostController, RuneViewModel, RuneBridge, RuneWireUtf8, RuneErrors;

const
  Tree = '{"name":"Doc","kind":"form","children":[' + '{"name":"Field","kind":"edit","text":"old"},' + '{"name":"OtherEdit","kind":"edit"},' + '{"name":"Check","kind":"checkbox","text":"flag"},' +
    '{"name":"Apply","kind":"button"},' + '{"name":"Label","kind":"label"},' + '{"name":"Other","kind":"button"}]}';

type
  TModel = class(TRuneViewModel)
  private
    FText: UnicodeString;
    FFlag, FApply: Boolean;
    FEvent: TNotifyEvent;
    FNumber: Integer;
    procedure SetText(const S: UnicodeString);
    procedure SetFlag(B: Boolean);
    procedure SetApply(B: Boolean);
    function GetDerived: UnicodeString;
    function GetStaged: UnicodeString;
  public
    Actions, Writes, WrongSender, ReadCount: Integer;
    GetterError: Boolean;
    Reenter: TRuneHostController;
    constructor Create(AOwner: TComponent); override;
    procedure Act(Sender: TObject);
  published
    property Input: UnicodeString read FText write SetText;
    property Derived: UnicodeString read GetDerived;
    property Staged: UnicodeString read GetStaged;
    property EnabledFlag: Boolean read FApply write SetApply;
    property Flag: Boolean read FFlag write SetFlag;
    property Number: Integer read FNumber;
    property OnApply: TNotifyEvent read FEvent write FEvent;
  end;

  TCounter = class(TComponent)
  public
    Calls: Integer;
    procedure Other(Sender: TObject; const E: TRuneHostEvent);
    procedure Foreign(Sender: TObject);
  end;

  TRetiring = class(TComponent)
  public
    Model: TModel;
    Mode: Integer;
    destructor Destroy; override;
    function NoEvent(const E: TRuneHostEvent): TRuneProjectionDecision;
  end;

  TChoicesModel = class(TRuneViewModel)
  private
    FCustomers, FOther: TRuneChoiceList;
    function GetSummary: string;
    function GetAlias: TRuneChoiceList;
  protected
    function AcceptChoice(const PropertyName, RequestedKey: string; var AcceptedKey: string): Boolean; override;
  public
    Mode, Requests: Integer;
    constructor Create(AOwner: TComponent); override;
    procedure SwapGetter;
  published
    property Customers: TRuneChoiceList read FCustomers;
    property Another: TRuneChoiceList read FOther;
    property Alias: TRuneChoiceList read GetAlias;
    property Summary: string read GetSummary;
  end;

  TChoiceRetiring = class(TComponent)
  public
    Model: TChoicesModel;
    destructor Destroy; override;
    function NoEvent(const E: TRuneHostEvent): TRuneProjectionDecision;
  end;

  TChoiceObserver = class(TComponent)
  public
    Choices, Computed: Integer;
    procedure Changed(Sender: TObject; const PropertyName: string);
  end;

  TForeignThread = class(TThread)
  public
    Model: TModel;
    Rejected: Boolean;
    procedure Execute; override;
  end;

var
  Checks: Integer;

procedure Check(B: Boolean; const CaseName: string);
begin
  Inc(Checks);
  if not B then
    raise Exception.Create('FAILED: ' + CaseName)
end;

constructor TModel.Create(AOwner: TComponent);
begin
  inherited;
  FApply := True;
  FText := 'initial';
  FEvent := Act;
  DependsOn('Derived', ['Input']);
  DependsOn('Staged', ['Input'])
end;

procedure TModel.SetText(const S: UnicodeString);
begin
  Inc(Writes);
  if S = '!' then
    Exit;
  if S = 'canonicalize' then
    SetField(FText, 'canonical', 'Input')
  else
    SetField(FText, S, 'Input');
  if S = 'assigned secret' then
    raise EAbort.Create('private submitted text')
end;

procedure TModel.SetFlag(B: Boolean);
begin
  SetField(FFlag, B, 'Flag')
end;

procedure TModel.SetApply(B: Boolean);
begin
  SetField(FApply, B, 'EnabledFlag')
end;

procedure TModel.Act(Sender: TObject);
begin
  Inc(Actions);
  if Sender <> Self then
    Inc(WrongSender)
end;

function TModel.GetDerived: UnicodeString;
begin
  Result := '[' + FText + ']'
end;

function TModel.GetStaged: UnicodeString;
begin
  Inc(ReadCount);
  if Reenter <> nil then
  begin
    Reenter.LoadTree(Tree);
    Reenter := nil
  end;
  if GetterError then
    raise EAbort.Create('private property value');
  Result := FText
end;

procedure TCounter.Other(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(Calls)
end;

procedure TCounter.Foreign(Sender: TObject);
begin
  Inc(Calls)
end;

destructor TRetiring.Destroy;
begin
  if Model <> nil then
    case Mode of
      0:
        Model.Input := 'at commit';
      1:
        begin
          Model.GetterError := True;
          Model.Changed('Staged')
        end;
      2:
        Model.Free
    end;
  inherited
end;

procedure TForeignThread.Execute;
var
  Doc: TRuneHostController;
  Builder: TRuneBindings;
begin
  Doc := TRuneHostController.Create(nil);
  Builder := TRuneBindings.Create(nil);
  try
    Builder.EditText('Field', 'Staged', rbOneWay);
    try
      Builder.LoadBoundTree(Doc, Model, Tree)
    except
      on ERuneViewModelError do
        Rejected := True
    end
  finally
    Builder.Free;
    Doc.Free
  end
end;

function TRetiring.NoEvent(const E: TRuneHostEvent): TRuneProjectionDecision;
begin
  Result := rpdUnclaimed
end;

function EditState(D: TRuneHostController; const Id: string; out Rev, Caret: UInt64): string;
var
  J: TRuneBindingJson;
begin
  J := TRuneBindingJson.Create(D.ReadEditJson(Id));
  try
    Result := J.Root.Field('text').Text;
    Rev := RuneBindingUInt(J.Root.Field('rev'));
    Caret := RuneBindingUInt(J.Root.Field('caret'))
  finally
    J.Free
  end
end;

function TextOf(D: TRuneHostController; const Id: string): string;
var
  R, C: UInt64;
begin
  Result := EditState(D, Id, R, C)
end;

procedure Input(D: TRuneHostController; const Id, S: string; Caret: Cardinal);
var
  L: TRuneHostLease;
  H: PRuneHost;
  Id8, S8: UTF8String;
begin
  Id8 := WireEncode(Id);
  S8 := WireEncode(S);
  H := D.BeginAttach(L);
  try
    Check(rune_bridge_edit_input(H, PAnsiChar(Id8), PAnsiChar(S8), Caret) = RUNE_OK, 'native input accepted')
  finally
    D.EndAttach(L)
  end;
  D.CheckCallbackError
end;

procedure Emit(D: TRuneHostController; const Id, K, S: string);
var
  L: TRuneHostLease;
  H: PRuneHost;
  N, K8, S8: UTF8String;
begin
  N := WireEncode(Id);
  K8 := WireEncode(K);
  S8 := WireEncode(S);
  H := D.BeginAttach(L);
  try
    Check(rune_bridge_emit_test_event(H, PAnsiChar(N), PAnsiChar(K8), PAnsiChar(S8)) = RUNE_OK, 'test event delivered')
  finally
    D.EndAttach(L)
  end;
  D.CheckCallbackError
end;

procedure InvalidLoad(B: TRuneBindings; D: TRuneHostController; M: TModel; const S, CaseName: string);
var
  G: UInt64;
  Failed: Boolean;
begin
  G := D.Generation;
  Failed := False;
  try
    B.LoadBoundTree(D, M, S)
  except
    on ERuneError do
      Failed := True
  end;
  Check(Failed, CaseName);
  Check(D.Generation = G, CaseName + ' did not publish')
end;

constructor TChoicesModel.Create(AOwner: TComponent);
begin
  inherited;
  FCustomers := CreateChoices('Customers');
  FOther := CreateChoices('Another');
  DependsOn('Summary', ['Customers']);
end;

function TChoicesModel.GetSummary: string;
begin
  Result := FCustomers.SelectedKey
end;

function TChoicesModel.GetAlias: TRuneChoiceList;
begin
  Result := FCustomers
end;

procedure TChoicesModel.SwapGetter;
var
  C: TRuneChoiceList;
begin
  C := FCustomers;
  FCustomers := FOther;
  FOther := C
end;

function TChoicesModel.AcceptChoice(const PropertyName, RequestedKey: string; var AcceptedKey: string): Boolean;
begin
  if PropertyName <> 'Customers' then
    raise Exception.Create('unexpected registered choice property');
  Inc(Requests);
  Result := True;
  case Mode of
    1:
      Result := False;
    2:
      AcceptedKey := 'a';
    3:
      raise EAbort.Create('private choice exception');
    4:
      Customers.SelectedKey := 'a'; // reentrant mutation must be rejected
    5:
      AcceptedKey := 'missing';
    6:
      Customers.Free; // must fail before destroying the active collection
  end
end;

destructor TChoiceRetiring.Destroy;
begin
  Model.Customers.Replace([RuneChoice('retired', 'Newly committed')], 'retired');
  inherited
end;

function TChoiceRetiring.NoEvent(const E: TRuneHostEvent): TRuneProjectionDecision;
begin
  Result := rpdUnclaimed
end;

procedure TChoiceObserver.Changed(Sender: TObject; const PropertyName: string);
begin
  if PropertyName = 'Customers' then
    Inc(Choices);
  if PropertyName = 'Summary' then
    Inc(Computed)
end;

function NativeSelect(D: TRuneHostController; const Id: string; Row: Cardinal): Integer;
var
  L: TRuneHostLease;
  H: PRuneHost;
  N: UTF8String;
begin
  N := WireEncode(Id);
  H := D.BeginAttach(L);
  try
    Result := rune_bridge_select_item(H, PAnsiChar(N), Row)
  finally
    D.EndAttach(L)
  end;
  D.CheckCallbackError
end;

procedure ChoiceTests;
const
  ListTree = '{"name":"r","kind":"form","children":[' + '{"name":"CustomersList","kind":"list","items":[{"key":"obsolete","text":"old","selected":true}],"selected_index":0},' +
    '{"name":"Mirror","kind":"list"},' + '{"name":"Summary","kind":"edit","read_only":true}]}';
var
  M: TChoicesModel;
  D: TRuneHostController;
  B, Bad: TRuneBindings;
  O: TChoiceObserver;
  Other: TCounter;
  A, C: TRuneChoiceItems;
  Token, G: UInt64;
  N, I: Integer;
  Failed: Boolean;
  Msg: string;
  Retiring: TChoiceRetiring;
  procedure RejectLoad(const S, CaseName: string);
  begin
    G := D.Generation;
    Failed := False;
    try
      Bad.LoadBoundTree(D, M, S)
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed and (G = D.Generation), CaseName)
  end;

begin
  D := TRuneHostController.Create(nil);
  M := TChoicesModel.Create(nil);
  B := TRuneBindings.Create(nil);
  O := TChoiceObserver.Create(nil);
  Other := TCounter.Create(nil);
  Bad := nil;
  try
    M.Customers.Replace([RuneChoice('a', 'Alex'), RuneChoice('b', 'Alex'), RuneChoice('c', 'Disabled', False)], 'b');
    Token := M.Subscribe(O.Changed);
    Check(Token <> 0, 'registered choice subscription');
    A := M.Customers.Snapshot;
    A[1].Caption := 'outside';
    Check(M.Customers.Snapshot[1].Caption = 'Alex', 'independent snapshot records');
    C := Copy(A, 0, Length(A));
    M.Customers.Replace(C);
    C[0].Key := 'outside';
    Check(M.Customers.Snapshot[0].Key = 'a', 'collection copies input records');
    Check(M.Customers.SelectedKey = 'b', 'preserve exact key on rename');
    M.Customers.Replace([RuneChoice('b', 'Renamed'), RuneChoice('a', 'Alex'), RuneChoice('c', 'Disabled', False)]);
    Check(M.Customers.SelectedKey = 'b', 'preserve exact key reordered');
    N := O.Choices;
    M.Customers.Replace(M.Customers.Snapshot);
    Check((O.Choices = N) and (O.Computed = O.Choices), 'equal snapshot emits nothing');
    Failed := False;
    try
      M.Customers.Replace([RuneChoice('a', 'first'), RuneChoice('a', 'duplicate')])
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed and (M.Customers.SelectedKey = 'b') and (O.Choices = N), 'duplicate keys rejected before change');
    Failed := False;
    try
      M.Customers.Replace([RuneChoice(WideChar($3000), 'blank')])
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed and (O.Choices = N), 'Unicode-only whitespace key rejected');
    Failed := False;
    try
      M.Customers.Replace([RuneChoice('x', 'One')], 'missing')
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed and (O.Choices = N) and (M.Customers.SelectedKey = 'b'), 'unknown explicit key atomic failure');
    Failed := False;
    try
      M.Customers.SelectedKey := 'unknown'
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed and (O.Choices = N), 'unknown selected key rejected');
    M.BeginUpdate;
    try
      M.Customers.SelectedKey := 'c';
      M.Customers.SelectedKey := 'a';
      M.Customers.Replace([RuneChoice('b', 'Renamed again'), RuneChoice('a', 'Alex'), RuneChoice('c', 'Disabled', False)]);
      Check(O.Choices = N, 'choice changes batched')
    finally
      M.EndUpdate
    end;
    Check((O.Choices = N + 1) and (O.Computed = O.Choices), 'batched list and derived notify once');
    M.Customers.SelectedKey := 'c';
    Check(M.Customers.SelectedKey = 'c', 'programmatic disabled selection retained');
    M.Customers.Replace([RuneChoice('a', 'Alex'), RuneChoice('b', 'Alex'), RuneChoice('c', 'Disabled', False)], 'b');
    D.OnControlEvent := Other.Other;
    B.ListChoice('CustomersList', 'customers');
    B.ListChoice('Mirror', 'Customers', rbOneWay);
    B.EditText('Summary', 'Summary', rbOneWay);
    B.LoadBoundTree(D, M, ListTree);
    Check(TextOf(D, 'Summary') = 'b', 'computed summary seed after list bake');
    N := O.Choices;
    I := M.Requests;
    Check(NativeSelect(D, 'CustomersList', 0) = RUNE_OK, 'real native selection');
    Check((M.Customers.SelectedKey = 'a') and (M.Requests = I + 1) and (O.Choices = N + 1) and (TextOf(D, 'Summary') = 'a'), 'duplicate caption identity + notification');
    Check((NativeSelect(D, 'CustomersList', 2) <> RUNE_OK) and (M.Requests = I + 1), 'native disabled choice rejected');
    Check(NativeSelect(D, 'Mirror', 1) = RUNE_OK, 'read-only UI optimistic selection');
    Check((M.Customers.SelectedKey = 'a') and (M.Requests = I + 1), 'one-way choice restores authoritative model');
    M.Customers.Replace([RuneChoice('b', 'Renamed'), RuneChoice('a', 'Alex'), RuneChoice('c', 'Disabled', False)]);
    Emit(D, 'CustomersList', 'select', '{"index":0,"key":"a","text":"Alex"}');
    Emit(D, 'CustomersList', 'select', '{"index":0,"key":"b","text":"Alex"}');
    Emit(D, 'CustomersList', 'select', '{"index":2,"key":"c","text":"Disabled"}');
    Emit(D, 'CustomersList', 'select', '{"index":0,"key":"b","text":"Renamed","extra":1}');
    Check((M.Requests = I + 1) and (Other.Calls = 0), 'forged invalid/stale/disabled/extra payloads consumed');
    Check(NativeSelect(D, 'CustomersList', 0) = RUNE_OK, 'new reordered native index');
    Check(M.Customers.SelectedKey = 'b', 'reordered and renamed native identity');
    M.Mode := 1;
    N := O.Choices;
    Check(NativeSelect(D, 'CustomersList', 1) = RUNE_OK, 'native selection followed by app veto');
    Check((M.Customers.SelectedKey = 'b') and (O.Choices = N), 'veto emits no model mutation');
    M.Mode := 2;
    Check(NativeSelect(D, 'CustomersList', 0) = RUNE_OK, 'native selection followed by app normalization');
    Check((M.Customers.SelectedKey = 'a') and (TextOf(D, 'Summary') = 'a'), 'canonical key readback');
    for I := 3 to 6 do
    begin
      M.Mode := I;
      Failed := False;
      Msg := '';
      try
        NativeSelect(D, 'CustomersList', 0)
      except
        on E: ERuneError do
        begin
          Failed := True;
          Msg := string(E.Message)
        end
      end;
      Check(Failed and (Pos('private', Msg) = 0) and (M.Customers.SelectedKey = 'a'), 'hook exception/reentrancy restores without payload')
    end;
    M.Mode := 0;
    M.Customers.Replace([RuneChoice('b', 'Renamed')]);
    Check((M.Customers.SelectedKey = '') and (TextOf(D, 'Summary') = ''), 'removed key clears selection');
    Check(NativeSelect(D, 'CustomersList', 0) = RUNE_OK, 'shrunk/replaced native list still selectable');
    Check((M.Customers.SelectedKey = 'b') and (Other.Calls = 0), 'native selection after replacement');
    Bad := TRuneBindings.Create(nil);
    Bad.ListChoice('CustomersList', 'Customers');
    RejectLoad(StringReplace(ListTree, '"obsolete","text":"old"', '"obsolete","text":5', [rfReplaceAll]), 'invalid original item not silently repaired');
    RejectLoad(StringReplace(ListTree, '"selected_index":0', '"selected_index":88', [rfReplaceAll]), 'invalid original selected index not silently repaired');
    RejectLoad(StringReplace(ListTree, '"selected_index":0', '"selected_index":-0', [rfReplaceAll]), 'negative zero index matches native schema rejection');
    Bad.ListChoice('CustomersList', 'Customers');
    RejectLoad(ListTree, 'duplicate list writer');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.ListChoice('CustomersList', 'Alias');
    RejectLoad(ListTree, 'unregistered alias not accepted');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.ListChoice('CustomersList', 'Customers');
    M.SwapGetter;
    RejectLoad(ListTree, 'property replacement/foreign facade rejected');
    M.SwapGetter;
    FreeAndNil(Bad);
    // Lowercase escaped native control characters must round trip in a real select callback.
    M.Customers.Replace([RuneChoice('control', #11 + WideChar($041F) + WideChar($D83D) + WideChar($DE00))]);
    Check((NativeSelect(D, 'CustomersList', 0) = RUNE_OK) and (M.Customers.SelectedKey = 'control'), 'native lowercase Unicode escape in caption');
    // A previously installed event adapter may update the new model during the commit/retirement boundary.
    D.LoadTree(ListTree);
    Retiring := TChoiceRetiring.Create(nil);
    Retiring.Model := M;
    D.LoadProjectedTree(ListTree, Retiring, Retiring.NoEvent);
    B.LoadBoundTree(D, M, ListTree);
    Check(TextOf(D, 'Summary') = 'retired', 'postcommit choice update reconciled');
    Check((NativeSelect(D, 'CustomersList', 0) = RUNE_OK) and (M.Customers.SelectedKey = 'retired'), 'postcommit native item list matches model');
    FreeAndNil(B);
    M.Customers.SelectedKey := '';
    Check(TextOf(D, 'Summary') = '', 'installed generation outlives builder');
    M.Customers.Free; // failure is deterministic even though the author's published field is now stale
    Bad := TRuneBindings.Create(nil);
    Bad.ListChoice('CustomersList', 'Customers');
    RejectLoad(ListTree, 'freed registered facade tombstoned');
    FreeAndNil(Bad);
    FreeAndNil(M);
    Emit(D, 'CustomersList', 'select', '{"index":0,"key":"b","text":"Renamed"}');
    Check(Other.Calls = 0, 'destroyed model consumes exact claimed list event')
  finally
    Bad.Free;
    B.Free;
    D.Free;
    M.Free;
    O.Free;
    Other.Free
  end
end;

function PngBytes(const Path: string): TBytes;
var
  F: TFileStream;
begin
  F := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, F.Size);
    if Length(Result) > 0 then
      F.ReadBuffer(Result[0], Length(Result))
  finally
    F.Free
  end
end;

function SamePng(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) > 0) and (Length(A) = Length(B)) and CompareMem(@A[0], @B[0], Length(A))
end;

procedure ComboTests;
const
  ComboTree = '{"name":"r","kind":"form","children":[' +
    '{"name":"Pick","kind":"input","placeholder":"Choose","input_search":"Filter","input":{"type":"combo","options":[{"key":"obsolete","label":"Old"}],"selected":"obsolete"}},' +
    '{"name":"Mirror","kind":"input","input":{"type":"combo","options":[]}},' + '{"name":"Summary","kind":"edit","read_only":true}]}';
var
  M: TChoicesModel;
  D: TRuneHostController;
  B, Bad: TRuneBindings;
  Other: TCounter;
  G: UInt64;
  N, I: Integer;
  Failed: Boolean;
  Items: TRuneChoiceItems;
  S, ImagePath: string;
  BeforeA, BeforeB, After: TBytes;
  procedure RejectLoad(const Source, CaseName: string);
  begin
    G := D.Generation;
    Failed := False;
    try
      Bad.LoadBoundTree(D, M, Source)
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed and (G = D.Generation), CaseName)
  end;
  function SelectionAccepted(const Id, Key: string): Boolean;
  begin
    try
      D.PatchInputJson(Id, '{"selected":' + RuneBindingQuote(Key) + '}');
      Result := True
    except
      on E: ERuneBridgeError do
      begin
        if E.Status <> RUNE_BAD_RANGE then
          raise;
        Result := False
      end
    end
  end;
  procedure TestChoose(const Id, Key: string);
  begin
    // Deliberately simulate the already-committed, native select callback for Pascal-only
    // behavior checks. Actual keyboard/popup/token behavior is tested independently in Rust and GUI.
    Check(SelectionAccepted(Id, Key), 'test starts with native key present');
    Emit(D, Id, 'change', '{"selected":' + RuneBindingQuote(Key) + '}')
  end;

begin
  M := TChoicesModel.Create(nil);
  B := TRuneBindings.Create(nil);
  D := TRuneHostController.Create(nil);
  Other := TCounter.Create(nil);
  Bad := nil;
  try
    M.Customers.Replace([RuneChoice('a', 'Same'), RuneChoice('b', 'Same'), RuneChoice('off', 'Disabled', False)], 'b');
    D.OnControlEvent := Other.Other;
    B.ComboChoice('Pick', 'Customers');
    B.ComboChoice('Mirror', 'Customers', rbOneWay);
    B.EditText('Summary', 'Summary', rbOneWay);
    B.LoadBoundTree(D, M, ComboTree);
    Check(TextOf(D, 'Summary') = 'b', 'combo initial selected key from model');
    Check(not SelectionAccepted('Pick', 'obsolete'), 'authored stale options replaced by model');
    N := M.Requests;
    TestChoose('Pick', 'a');
    Check((M.Customers.SelectedKey = 'a') and (M.Requests = N + 1) and (TextOf(D, 'Summary') = 'a'), 'combo duplicate caption stable identity');
    TestChoose('Mirror', 'b');
    Check((M.Customers.SelectedKey = 'a') and (M.Requests = N + 1), 'combo one-way restores model selection');
    Emit(D, 'Pick', 'change', '{"selected":"off"}');
    Emit(D, 'Pick', 'change', '{"selected":"missing"}');
    Emit(D, 'Pick', 'change', '{"selected":null}');
    Emit(D, 'Pick', 'change', '{"selected":"b","other":true}');
    Emit(D, 'Pick', 'change', '{"options":[]}');
    Check((M.Requests = N + 1) and (Other.Calls = 0), 'malformed/disabled/unknown combo change consumed');
    M.Customers.Replace([RuneChoice('b', 'Renamed'), RuneChoice('a', 'Same'), RuneChoice('off', 'Disabled', False)]);
    M.Mode := 1;
    TestChoose('Pick', 'b');
    Check(M.Customers.SelectedKey = 'a', 'combo veto');
    M.Mode := 2;
    TestChoose('Pick', 'b');
    Check(M.Customers.SelectedKey = 'a', 'combo canonical normalization');
    M.Mode := 3;
    Failed := False;
    try
      TestChoose('Pick', 'b')
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed and (M.Customers.SelectedKey = 'a'), 'combo acceptance exception');
    M.Mode := 0;
    M.Customers.Replace([RuneChoice('b', 'Renamed'), RuneChoice('new', 'New')]);
    Check((M.Customers.SelectedKey = '') and (TextOf(D, 'Summary') = ''), 'removed selected combo key clears');
    Check(not SelectionAccepted('Pick', 'a'), 'old key absent from actual native options');
    TestChoose('Pick', 'new');
    Check(M.Customers.SelectedKey = 'new', 'new option actually present and selected');
    M.Customers.Replace([]);
    Check(not SelectionAccepted('Pick', 'new'), 'empty collection deletes actual native options');
    M.Customers.Replace([RuneChoice('restored', 'Restored')], 'restored');
    Check(SelectionAccepted('Pick', 'restored'), 'repopulate empty combo');
    M.Customers.Replace([RuneChoice('restored', 'Restored', True, 'Secondary text ignored')]);
    Check(M.Customers.SelectedKey = 'restored', 'detail-only change preserves model selection');

    Bad := TRuneBindings.Create(nil);
    Bad.ComboChoice('Pick', 'Customers');
    RejectLoad(StringReplace(ComboTree, '"type":"combo"', '"type":"radio"', [rfReplaceAll]), 'combo declaration rejects radio input');
    RejectLoad(StringReplace(ComboTree, '"label":"Old"', '"label":"Old","detail":"not native"', [rfReplaceAll]), 'invalid source detail not silently repaired');
    RejectLoad(StringReplace(ComboTree, '"selected":"obsolete"', '"selected":"missing"', [rfReplaceAll]), 'invalid source selected key not repaired');
    RejectLoad(StringReplace(ComboTree, '"selected":"obsolete"', '"selected":"obsolete","extra":1', [rfReplaceAll]), 'unknown source combo property');
    Bad.ComboChoice('Pick', 'Customers');
    RejectLoad(ComboTree, 'duplicate combo writer');
    FreeAndNil(Bad);

    // General choice models have a wider contract than the destination ComboBox.
    // A failed runtime sync retains the preceding native options and reports a model observer failure.
    Failed := False;
    try
      M.Customers.Replace([RuneChoice(StringOfChar('x', 513), 'Overlong')])
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Check(Failed and SelectionAccepted('Pick', 'restored'), 'overlong model key retained last valid native snapshot');
    M.Customers.Replace([RuneChoice('restored', 'Restored')], 'restored');
    Failed := False;
    SetLength(S, 2049);
    for I := 1 to Length(S) do
      S[I] := WideChar($041F);
    try
      M.Customers.Replace([RuneChoice('a', S)])
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Check(Failed and SelectionAccepted('Pick', 'restored'), 'native label limit is bytes not UTF-16 length');
    M.Customers.Replace([RuneChoice('restored', 'Restored')], 'restored');
    SetLength(Items, 4097);
    for I := 0 to High(Items) do
      Items[I] := RuneChoice('k' + string(IntToStr(I)), 'Item');
    Failed := False;
    try
      M.Customers.Replace(Items)
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Check(Failed and SelectionAccepted('Pick', 'restored'), '4097 choices fail without partial native mutation');
    M.Customers.Replace([RuneChoice('last', 'Last')], 'last');
    Check(not SelectionAccepted('Pick', 'restored'), 'valid later collection recovers');
    FreeAndNil(B);
    Check(SelectionAccepted('Pick', 'last'), 'active generation outlives combo builder');

    // Witness the actual selected label from a deterministic native headless render.
    // Distinct baseline images establish the oracle is sensitive to this selection.
    Bad := TRuneBindings.Create(nil);
    Bad.ComboChoice('Pick', 'Customers');
    M.Customers.Replace([RuneChoice('a', 'First choice'), RuneChoice('b', 'SECOND choice')], 'a');
    Bad.LoadBoundTree(D, M, '{"kind":"form","name":"f","w":240,"h":110,"children":[{"kind":"input","name":"Pick","x":12,"y":12,"w":216,"h":44,"input":{"type":"combo","options":[]}}]}');
    ImagePath := ExtractFilePath(ExpandFileName(ParamStr(0))) + 'combo-choice-fallback.png';
    if FileExists(ImagePath) then
      raise Exception.Create('Refusing to overwrite existing test PNG');
    try
      D.RenderHeadlessPng(ImagePath, 240, 110);
      BeforeA := PngBytes(ImagePath);
      Check(SelectionAccepted('Pick', 'b'), 'native alternative selected for oracle');
      D.RenderHeadlessPng(ImagePath, 240, 110);
      BeforeB := PngBytes(ImagePath);
      Check(not SamePng(BeforeA, BeforeB), 'native pixels discriminate selected captions');
      Check(SelectionAccepted('Pick', 'a'), 'reset actual native selection to first key');
      Failed := False;
      try
        M.Customers.Replace([RuneChoice('a', 'First choice'), RuneChoice('b', 'SECOND choice'), RuneChoice(StringOfChar('x', 513), 'Too long')])
      except
        on ERuneViewModelError do
          Failed := True
      end;
      Check(Failed, 'destination-invalid dynamic model snapshot reported');
      Failed := False;
      try
        TestChoose('Pick', 'b')
      except
        on ERuneError do
          Failed := True
      end;
      Check(Failed and (M.Customers.SelectedKey = 'b'), 'invalid model is not rolled back after a failed user gesture');
      D.RenderHeadlessPng(ImagePath, 240, 110);
      After := PngBytes(ImagePath);
      Check(SamePng(BeforeA, After), 'failed canonical sync restores the prior visible native choice');
      M.Customers.Replace([RuneChoice('a', 'First choice'), RuneChoice('b', 'SECOND choice')], 'b');
      D.RenderHeadlessPng(ImagePath, 240, 110);
      After := PngBytes(ImagePath);
      Check(SamePng(BeforeB, After), 'valid next model snapshot restores requested selection')
    finally
      if FileExists(ImagePath) then
        DeleteFile(ImagePath)
    end;
    FreeAndNil(Bad);
    FreeAndNil(M);
    Emit(D, 'Pick', 'change', '{"selected":"last"}');
    Check(Other.Calls = 0, 'dead model combo exact claim stays reserved')
  finally
    Bad.Free;
    B.Free;
    D.Free;
    M.Free;
    Other.Free
  end
end;

procedure Parser;
var
  J, K: TRuneBindingJson;
  S: string;
  Bad: array [0 .. 7] of string;
  I: Integer;
  Failed: Boolean;
begin
  S := '{"\u0061":"\uD83D\uDE80","wide":18446744073709551614,"fraction":1e-299,"rest":[-0.0,null]}';
  J := TRuneBindingJson.Create(S);
  try
    Check(J.Root.Field('a').Text = WideChar($D83D) + WideChar($DE80), 'escaped supplementary scalar');
    Check(RuneBindingUInt(J.Root.Field('wide')) = High(UInt64) - 1, 'unsigned 64 exact');
    K := TRuneBindingJson.Create('"\u00e9\u041f\ud83d\ude00\u000b"');
    try
      Check(K.Root.Text = WideChar($00E9) + WideChar($041F) + WideChar($D83D) + WideChar($DE00) + #11, 'lowercase hex Unicode escapes')
    finally
      K.Free
    end;
    J.Root.SetString('a', #9 + WideChar($03A9) + WideChar($D83D) + WideChar($DE80));
    K := TRuneBindingJson.Create(J.Encode);
    try
      Check(K.Root.Field('a').Text = #9 + WideChar($03A9) + WideChar($D83D) + WideChar($DE80), 'Unicode overlay');
      Check(K.Root.Field('fraction').Text = '1e-299', 'preserve exponent');
      Check(K.Root.Field('rest').Child(0).Text = '-0.0', 'preserve negative zero');
    finally
      K.Free
    end
  finally
    J.Free
  end;
  Bad[0] := '{"x":1,"\u0078":2}';
  Bad[1] := '{"s":"\uD800"}';
  Bad[2] := '[1,]';
  Bad[3] := '['#0']';
  Bad[4] := '[01]';
  Bad[5] := '{}{}';
  Bad[6] := '{"s":"\u0000"}';
  Bad[7] := '{"s":"\uDC00"}';
  for I := 0 to High(Bad) do
  begin
    Failed := False;
    try
      J := TRuneBindingJson.Create(Bad[I]);
      J.Free
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed, 'strict JSON ' + IntToStr(I))
  end
end;

procedure Run;
var
  D: TRuneHostController;
  M, M2: TModel;
  B, Bad: TRuneBindings;
  Other: TCounter;
  Retire: TRetiring;
  R, C, G: UInt64;
  Failed: Boolean;
  N: Integer;
  Msg, AuxTree: string;
  Thread: TForeignThread;
begin
  D := TRuneHostController.Create(nil);
  M := TModel.Create(nil);
  M2 := nil;
  B := TRuneBindings.Create(nil);
  Other := TCounter.Create(nil);
  Bad := nil;
  try
    D.OnControlEvent := Other.Other;
    Thread := TForeignThread.Create(True);
    try
      Thread.Model := M;
      Thread.Start;
      Thread.WaitFor;
      Check(Thread.Rejected and (M.ReadCount = 0), 'foreign model rejected before getters or subscriptions')
    finally
      Thread.Free
    end;
    B.EditText('Field', 'input');
    B.EditText('OtherEdit', 'Derived', rbOneWay);
    B.Caption('Label', 'Derived');
    B.Checked('Check', 'Flag');
    B.NotifyCommand('Apply', 'OnApply', 'EnabledFlag');
    B.LoadBoundTree(D, M, Tree);
    Check(TextOf(D, 'Field') = 'initial', 'seeded edit');
    Check(TextOf(D, 'OtherEdit') = '[initial]', 'seeded computed');
    M.Input := WideChar($03A9) + WideChar($D83D) + WideChar($DE80);
    Check(TextOf(D, 'Field') = M.Input, 'observable Unicode update');
    Input(D, 'Field', 'canonicalize', 4);
    Check(M.Input = 'canonical', 'input setter normalizes');
    Check(EditState(D, 'Field', R, C) = 'canonical', 'canonical document');
    Check(C = 4, 'canonical caret kept');
    Check(TextOf(D, 'OtherEdit') = '[canonical]', 'computed propagated');
    N := M.Writes;
    Input(D, 'Field', '!', 1);
    Check((M.Input = 'canonical') and (TextOf(D, 'Field') = 'canonical') and (M.Writes = N + 1), 'silent rejection restores');
    N := M.Writes;
    Input(D, 'OtherEdit', 'typed', 3);
    Check((TextOf(D, 'OtherEdit') = '[canonical]') and (M.Writes = N), 'one-way optimistic input restored');
    G := R;
    Check(EditState(D, 'Field', R, C) = 'canonical', 'read current edit');
    M.Changed('Input');
    N := M.Writes;
    Check(EditState(D, 'Field', G, C) = 'canonical', 'equal notification text');
    Check((G = R) and (M.Writes = N), 'equal notification preserves revision');
    Emit(D, 'Field', 'change', '{"text":"stale","rev":18446744073709551614,"caret":0}');
    Emit(D, 'Field', 'change', '{"text":"canonical","rev":1,"caret":999}');
    Emit(D, 'Check', 'change', '{"checked":"true"}');
    Emit(D, 'Check', 'change', '{"checked":true,"extra":2}');
    Emit(D, 'Apply', 'press', '{"unexpected":true}');
    Check((M.Writes = N) and not M.Flag and (M.Actions = 0) and (Other.Calls = 0), 'invalid claimed events do not fall through');
    Emit(D, 'Check', 'change', '{"checked":true}');
    Check(M.Flag, 'validated checkbox payload');
    D.Press('Apply');
    Check((M.Actions = 1) and (M.WrongSender = 0), 'typed event sender is this model');
    M.EnabledFlag := False;
    Emit(D, 'Apply', 'press', '{}');
    Check(M.Actions = 1, 'CanExecute revalidated for injected event');
    M.EnabledFlag := True;
    M.OnApply := Other.Foreign;
    Failed := False;
    try
      D.Press('Apply')
    except
      on ERuneError do
        Failed := True
    end;
    Check(Failed and (Other.Calls = 0), 'changed foreign published event never called');
    M.OnApply := M.Act;
    D.Press('Other');
    Check(Other.Calls = 1, 'unbound fallback');
    Failed := False;
    Msg := '';
    try
      Input(D, 'Field', 'assigned secret', 8)
    except
      on E: ERuneError do
      begin
        Failed := True;
        Msg := string(E.Message)
      end
    end;
    Check(Failed and (Pos('private', Msg) = 0) and (Pos('secret', Msg) = 0), 'setter error reported without submitted text');
    Check((M.Input = 'assigned secret') and (TextOf(D, 'OtherEdit') = '[assigned secret]'), 'post-assignment exception preserves authoritative model and dependents');

    Bad := TRuneBindings.Create(nil);
    Bad.EditText('Field', 'Input');
    InvalidLoad(Bad, D, M, StringReplace(Tree, '"text":"old"', '"text":1', [rfReplaceAll]), 'invalid shadowed source text');
    InvalidLoad(Bad, D, M, StringReplace(Tree, '"text":"old"', '"text":"old","read_only":true', [rfReplaceAll]), 'read-only edit');
    InvalidLoad(Bad, D, M, StringReplace(Tree, '"text":"old"', '"text":"old","password":true', [rfReplaceAll]), 'protected edit');
    InvalidLoad(Bad, D, M, StringReplace(Tree, '"text":"old"', '"text":"old","multiline":true', [rfReplaceAll]), 'multiline exclusion');
    InvalidLoad(Bad, D, M, StringReplace(Tree, '"text":"old"', '"text":"old","max_length":2', [rfReplaceAll]), 'invalid original max length');
    InvalidLoad(Bad, D, M, StringReplace(Tree, '"kind":"form"', '"kind":"unknown"', [rfReplaceAll]), 'native failure rollback');
    Bad.EditText('Field', 'Input');
    InvalidLoad(Bad, D, M, Tree, 'duplicate writer');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.EditText('Field', 'Number');
    InvalidLoad(Bad, D, M, Tree, 'wrong RTTI type');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.EditText('Field', 'Derived');
    InvalidLoad(Bad, D, M, Tree, 'read-only property');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.Enabled('Apply', 'Flag');
    Bad.Command('Apply', M.Act, 'EnabledFlag');
    InvalidLoad(Bad, D, M, Tree, 'CanExecute cannot compete for enabled');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.Caption('Label', 'DoesNotExist');
    InvalidLoad(Bad, D, M, Tree, 'unknown property');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.Caption('Missing', 'Input');
    InvalidLoad(Bad, D, M, Tree, 'unknown target');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.NotifyCommand('Apply', 'Input');
    InvalidLoad(Bad, D, M, Tree, 'not a TNotifyEvent');
    FreeAndNil(Bad);
    Bad := TRuneBindings.Create(nil);
    Bad.Checked('Check', 'Flag');
    AuxTree := StringReplace(Tree, '"text":"flag"', '"text":"flag","value":0.001e3', [rfReplaceAll]);
    Bad.LoadBoundTree(D, M, AuxTree);
    Check(M.Flag, 'valid exponent expression for bit one');
    Bad.LoadBoundTree(D, M, StringReplace(AuxTree, '0.001e3', '1e0', [rfReplaceAll]));
    Check(M.Flag, 'exponent one');
    Bad.LoadBoundTree(D, M, StringReplace(AuxTree, '0.001e3', '1.00', [rfReplaceAll]));
    Check(M.Flag, 'decimal one');
    Bad.LoadBoundTree(D, M, StringReplace(AuxTree, '0.001e3', '-0', [rfReplaceAll]));
    Check(M.Flag, 'negative zero source overridden by model');
    InvalidLoad(Bad, D, M, StringReplace(AuxTree, '0.001e3', '1.00000000000001', [rfReplaceAll]), 'no rounded bit coercion');
    InvalidLoad(Bad, D, M, StringReplace(AuxTree, '0.001e3', '0.001e2', [rfReplaceAll]), 'reject non-bit fraction');
    B.LoadBoundTree(D, M, Tree);
    FreeAndNil(Bad);
    D.Press('Apply');
    Check(M.Actions = 2, 'previous generation retains command after failed loads');

    // A retired receiver can notify the candidate model while the new native tree is committed.
    D.LoadTree(Tree);
    Retire := TRetiring.Create(nil);
    Retire.Model := M;
    D.LoadProjectedTree(Tree, Retire, Retire.NoEvent);
    M.Input := 'before commit';
    B.LoadBoundTree(D, M, Tree);
    Check((M.Input = 'at commit') and (TextOf(D, 'Field') = 'at commit'), 'postcommit retirement change reconciled');

    Retire := TRetiring.Create(nil);
    Retire.Mode := 1;
    Retire.Model := M;
    D.LoadProjectedTree(Tree, Retire, Retire.NoEvent);
    Bad := TRuneBindings.Create(nil);
    Bad.EditText('Field', 'Staged', rbOneWay);
    G := D.Generation;
    Failed := False;
    try
      Bad.LoadBoundTree(D, M, Tree)
    except
      on ERuneBindingPostCommitError do
        Failed := True
    end;
    Check(Failed and (D.Generation = G + 1), 'postcommit failure identifies already installed generation');
    M.GetterError := False;
    M.Input := 'restored';
    Check(TextOf(D, 'Field') = 'restored', 'postcommit generation accepts refresh');
    FreeAndNil(Bad);

    // Force one failing read among two facets of the same Changed property and retry explicitly.
    Bad := TRuneBindings.Create(nil);
    Bad.EditText('Field', 'Staged', rbOneWay);
    Bad.EditText('OtherEdit', 'Input');
    Bad.LoadBoundTree(D, M, Tree);
    M.GetterError := True;
    Failed := False;
    try
      M.Input := 'independent'
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Check(Failed and (TextOf(D, 'OtherEdit') = 'independent'), 'independent observer updated despite failed getter');
    M.GetterError := False;
    M.Changed('Staged');
    Check(TextOf(D, 'Field') = 'independent', 'failed read retry');
    FreeAndNil(Bad);
    M.Input := 'x';
    Bad := TRuneBindings.Create(nil);
    Bad.EditText('Field', 'Input');
    Bad.EditText('OtherEdit', 'Input');
    Bad.LoadBoundTree(D, M, StringReplace(Tree, '"text":"old"', '"text":"x","max_length":2', [rfReplaceAll]));
    Failed := False;
    try
      M.Input := 'too long'
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Check(Failed and (TextOf(D, 'Field') = 'x') and (TextOf(D, 'OtherEdit') = 'too long'), 'failing facet does not starve sibling facet on same property');
    M.Input := 'ok';
    Check(TextOf(D, 'Field') = 'ok', 'later valid model value clears target failure');
    FreeAndNil(Bad);

    // The budget is cumulative across outputs, not just per scalar. No change to live tree on rejection.
    D.LoadTree(Tree);
    M.Input := StringOfChar('x', 5 * 1024 * 1024);
    Bad := TRuneBindings.Create(nil);
    Bad.Caption('a', 'Input');
    Bad.Caption('b', 'Input');
    Bad.Caption('c', 'Input');
    Bad.Caption('d', 'Input');
    InvalidLoad(Bad, D, M, '{"name":"r","kind":"form","children":[{"name":"a","kind":"label"},{"name":"b","kind":"label"},' + '{"name":"c","kind":"label"},{"name":"d","kind":"label"}]}',
      'large fanout budget');
    M.Input := 'small';
    FreeAndNil(Bad);

    B.LoadBoundTree(D, M, Tree);
    FreeAndNil(B);
    M.Input := 'still bound';
    Check(TextOf(D, 'Field') = 'still bound', 'free builder does not detach snapshot');
    B := TRuneBindings.Create(nil);
    B.Command('Apply', M.Act);
    B.LoadBoundTree(D, M, Tree);
    FreeAndNil(M);
    Emit(D, 'Apply', 'press', '{}');
    D.Press('Other');
    Check(Other.Calls = 2, 'lost model tombstones only claimed input');
    M2 := TModel.Create(nil);
    InvalidLoad(B, D, M2, Tree, 'typed receiver lifetime retires before later builder reuse');
    D.LoadTree(Tree);
    D.Press('Apply');
    Check(Other.Calls = 3, 'claim released by document replacement');
    FreeAndNil(B);
    B := TRuneBindings.Create(nil);
    B.Command('Apply', M2.Act);
    Retire := TRetiring.Create(nil);
    Retire.Mode := 2;
    Retire.Model := M2;
    D.LoadProjectedTree(Tree, Retire, Retire.NoEvent);
    B.LoadBoundTree(D, M2, Tree);
    M2 := nil;
    D.Press('Apply');
    D.Press('Other');
    Check(Other.Calls = 4, 'model lost during commit tombstones only exact command')
  finally
    Bad.Free;
    B.Free;
    D.Free;
    M2.Free;
    M.Free;
    Other.Free
  end
end;

begin
  try
    Parser;
    Run;
    ChoiceTests;
    ComboTests;
    Writeln('PASS: ', Checks, ' binding assertions')
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end

end.