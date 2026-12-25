// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTreeModelTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$APPTYPE CONSOLE}
{$B-}

uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneErrors, RuneBindingJson, RuneTableModel, RuneTreeModel, RuneWireUtf8;

var
  Pass: Integer;

procedure Check(Value: Boolean; const Name: string);
begin
  if not Value then raise Exception.Create(Name);
  Inc(Pass)
end;

function K(const S: string): TRuneTreeKey;
begin
  Result := TRuneTreeKey.FromWire(S)
end;

function Version(G, R: UInt64): TRuneTreeVersion;
begin
  Result.Generation := G;
  Result.Revision := R
end;

function Receipt(G, Rev: UInt64; const Parent, Request: string;
  HasCursor: Boolean; const Cursor: string): TRuneTreePageReceipt;
begin
  Result := Default(TRuneTreePageReceipt);
  Result.Expected := Version(G, Rev);
  Result.ParentKey := K(Parent);
  Result.Request := K(Request);
  Result.HasContinuation := HasCursor;
  if HasCursor then Result.Continuation := K(Cursor)
end;

function Fixture: TRuneTreeSnapshot;
begin
  Result := Default(TRuneTreeSnapshot);
  SetLength(Result.Nodes, 4);
  Result.Nodes[0] := TRuneTreeNode.Root(K('branch.b'), 'Same', TRuneTreeChildren.Complete, True);
  Result.Nodes[1] := TRuneTreeNode.Root(K('branch.a'), 'Same', TRuneTreeChildren.Loading(K('request.a')));
  Result.Nodes[2] := TRuneTreeNode.Child(K('occurrence.1'), K('branch.b'),
    'Same', TRuneTreeChildren.Leaf);
  Result.Nodes[3] := TRuneTreeNode.Child(K('occurrence.2'), K('branch.b'),
    'Same', TRuneTreeChildren.Leaf);
  Result.Selection := TRuneTreeSelection.Select(K('occurrence.2'))
end;

procedure RejectSnapshot(const S: TRuneTreeSnapshot; const Name: string);
var Failed: Boolean;
begin
  Failed := False;
  try ValidateRuneTreeSnapshot(S)
  except on ERuneError do Failed := True end;
  Check(Failed, Name)
end;

procedure RejectWrite(const S: TRuneTreeSnapshot; const Name: string);
var Failed: Boolean; J: string;
begin
  Failed := False;
  try J := RuneTreeInstallJson(S)
  except on ERuneError do Failed := True end;
  Check(Failed, Name)
end;

procedure RejectPublication(const J, Name: string);
var Failed: Boolean; R: TRuneTreePublication;
begin
  Failed := False;
  try R := ReadRuneTreePublication(J)
  except on ERuneError do Failed := True end;
  Check(Failed, Name)
end;

procedure RejectState(const J, Name: string);
var Failed: Boolean; R: TRuneTreeState;
begin
  Failed := False;
  try R := ReadRuneTreeState(J)
  except on ERuneError do Failed := True end;
  Check(Failed, Name)
end;

const
  G = '18446744073709551615';
  V1 = '{"generation":'+G+',"revision":1}';
  V2 = '{"generation":'+G+',"revision":2}';
  V3 = '{"generation":'+G+',"revision":3}';
  OldReceipt = '{"expected":'+V1+',"parent":"branch.b","request":"old","continuation":null}';
  NewReceipt = '{"expected":'+V2+',"parent":"branch.a","request":"new","continuation":"cursor"}';
  Publication = '{"version":'+V2+',"retired":['+OldReceipt+'],"current":['+NewReceipt+']}';
  NodeRoot = '{"key":"branch.b","parent":null,"label":"Same","enabled":true,"has_children":true,"expanded":true,"children":{"state":"complete"}}';
  NodeLeaf = '{"key":"occurrence.1","parent":"branch.b","label":"Same","enabled":true,"has_children":false,"expanded":false,"children":{"state":"leaf"}}';
  NodeLoading = '{"key":"branch.a","parent":null,"label":"Same","enabled":true,"has_children":true,"expanded":false,"children":{"state":"loading","request":"new","continuation":"cursor"}}';
  StatePrefix = '{"version":'+V2+',"scope":{"interactive":false,"token":'+G+'},"nodes":[';
  StateJson = StatePrefix+NodeRoot+','+NodeLoading+','+NodeLeaf+'],"selected":"occurrence.1","pending":['+NewReceipt+']}';

procedure TestTyped;
var S,T: TRuneTreeSnapshot; J,E: string; D: TRuneBindingJson; N: TRuneJsonValue; Rc: TRuneTreePageReceipt;
begin
  S := Fixture;
  ValidateRuneTreeSnapshot(S);
  Check(S.NodeIndex(K('occurrence.2')) = 3, 'stable repeated labels distinct');
  Check(S.Nodes[2].Caption = S.Nodes[3].Caption, 'same caption real distinct identities');
  Check(S.NodeIndex(K('unknown')) = -1, 'missing occurrence');
  T := S.Clone;
  T.Nodes[2].Caption := 'Changed';
  Check(S.Nodes[2].Caption = 'Same', 'detached snapshot copy');
  Check(TRuneTreeKey.Signed(Low(Int64)).Valid and TRuneTreeKey.Unsigned(High(UInt64)).Valid, 'exact typed integer keys');
  Check(TRuneTreeKey.Text('').Valid, 'legitimate typed empty text identity');
  E := 'Quote "' + #92 + #$0416 + #$D83D + #$DE00;
  T.Nodes[2].Caption := E;
  J := RuneTreeReplaceJson(Version(High(UInt64), High(UInt64)-1), T);
  D := TRuneBindingJson.Create(J);
  try
    N := D.Root;
    Check(N.Count = 3, 'replace exact object shape');
    Check(N.Field('op').Text = 'replace', 'replace op');
    Check(RuneBindingUInt(N.Field('expected').Field('generation')) = High(UInt64), 'exact uint64 generation');
    Check(RuneBindingUInt(N.Field('expected').Field('revision')) = High(UInt64)-1, 'exact uint64 revision');
    Check(N.Field('snapshot').Field('nodes').Child(2).Field('label').Text = E, 'escaped unicode label');
    Check(N.Field('snapshot').Field('nodes').Child(1).Field('children').Field('continuation').Kind = jkNull,
      'initial page continuation explicit null');
    Check(N.Field('snapshot').Field('nodes').Child(0).Field('parent').Kind = jkNull,
      'root parent explicit null')
  finally D.Free end;
  Rc := Receipt(High(UInt64), 2, 'branch.a', 'new', True, 'cursor');
  J := RuneTreeCompletePageJson(Rc, S);
  D := TRuneBindingJson.Create(J);
  try
    N := D.Root.Field('receipt');
    Check(D.Root.Field('op').Text = 'complete_page', 'page op');
    Check(N.Count = 4, 'full exact receipt shape');
    Check(RuneBindingUInt(N.Field('expected').Field('generation')) = High(UInt64), 'page exact generation');
    Check(N.Field('continuation').Text = 'cursor', 'opaque page continuation')
  finally D.Free end;
  Rc := Receipt(High(UInt64), 1, 'branch.b', 'old', False, '');
  J := RuneTreeCompletePageJson(Rc, S);
  D := TRuneBindingJson.Create(J);
  try Check(D.Root.Field('receipt').Field('continuation').Kind = jkNull, 'page receipt explicit null')
  finally D.Free end;
end;

procedure TestTopology;
var S,T: TRuneTreeSnapshot; I: Integer; LabelText: string;
begin
  S := Fixture;
  T := S.Clone; T.Nodes[3].Key := T.Nodes[2].Key; RejectSnapshot(T, 'duplicate occurrence');
  T := S.Clone; T.Nodes[2].ParentKey := K('unknown'); RejectSnapshot(T,'missing parent');
  T := S.Clone; T.Nodes[2].ParentKey := T.Nodes[2].Key; RejectSnapshot(T,'self parent');
  T := S.Clone; T.Nodes[2].ParentKey := T.Nodes[3].Key; RejectSnapshot(T,'future parent');
  T := S.Clone; T.Nodes[0].HasChildren := False; RejectSnapshot(T,'branch flag mismatch');
  T := S.Clone; T.Nodes[2].Expanded := True; RejectSnapshot(T,'expanded leaf');
  T := S.Clone; T.Nodes[0].Expanded := False; RejectSnapshot(T,'selected collapsed descendant');
  T := S.Clone; T.Nodes[3].Enabled := False; RejectSnapshot(T,'disabled selected occurrence');
  T := S.Clone; T.Nodes[0].Enabled := False; ValidateRuneTreeSnapshot(T);
  Check(True,'enabled descendant under expanded disabled owner branch');
  T := S.Clone; T.Nodes[0].Children := TRuneTreeChildren.Unloaded; T.Nodes[0].Expanded := False;
  T.Selection := TRuneTreeSelection.Clear; RejectSnapshot(T,'unloaded branch cannot contain children');
  T := S.Clone; T.Nodes[0].Children := TRuneTreeChildren.Loading(K('new.loading'));
  T.Nodes[0].Expanded := False; T.Selection := TRuneTreeSelection.Clear;
  RejectSnapshot(T,'initial loading branch cannot contain children');
  T := S.Clone; T.Nodes[0].Children := TRuneTreeChildren.LoadingPage(K('request.a'),K('cursor'));
  RejectSnapshot(T,'duplicate loading token across branches');
  T := S.Clone; T.Nodes[0].ParentKey := K('extra'); RejectSnapshot(T,'absent parent cannot hide extra key');
  T := S.Clone; T.Nodes[2].Children.HasContinuation := True;
  T.Nodes[2].Children.Continuation := K('unexpected'); RejectSnapshot(T,'leaf cannot carry cursor');
  T := S.Clone; T.Nodes[2].Caption := 'bad' + #10; RejectSnapshot(T,'single-line cell caption');
  T := S.Clone; T.Selection.Kind := rtsClear; RejectSnapshot(T,'non-key selection cannot hide old key');
  T := Default(TRuneTreeSnapshot); T.Selection := TRuneTreeSelection.Clear;
  SetLength(T.Nodes, 65);
  T.Nodes[0] := TRuneTreeNode.Root(TRuneTreeKey.Unsigned(0),'Root',TRuneTreeChildren.Complete,True);
  for I := 1 to High(T.Nodes) do
    T.Nodes[I] := TRuneTreeNode.Child(TRuneTreeKey.Unsigned(I),TRuneTreeKey.Unsigned(I-1),
      'Branch',TRuneTreeChildren.Complete,True);
  ValidateRuneTreeSnapshot(T); Check(True,'depth64 accepted');
  SetLength(T.Nodes,66);
  T.Nodes[65] := TRuneTreeNode.Child(TRuneTreeKey.Unsigned(65),TRuneTreeKey.Unsigned(64),
    'Too deep',TRuneTreeChildren.Leaf);
  RejectSnapshot(T,'depth65 rejected');
  SetLength(T.Nodes,4096);
  for I := 0 to High(T.Nodes) do
    T.Nodes[I] := TRuneTreeNode.Root(TRuneTreeKey.Unsigned(I),'Row',TRuneTreeChildren.Leaf);
  ValidateRuneTreeSnapshot(T); Check(True,'4096 nodes accepted');
  SetLength(T.Nodes,4097);
  T.Nodes[4096] := TRuneTreeNode.Root(TRuneTreeKey.Unsigned(4096),'Too many',TRuneTreeChildren.Leaf);
  RejectSnapshot(T,'4097 nodes rejected');
  SetLength(T.Nodes,4096);
  LabelText := StringOfChar(#92,4096);
  for I := 0 to High(T.Nodes) do T.Nodes[I].Caption := LabelText;
  RejectWrite(T,'escaped total byte budget rejected without publication')
end;

procedure TestWire;
var P,Q: TRuneTreePublication; S,T: TRuneTreeState; R: TRuneTreePageReceipt;
begin
  P := ReadRuneTreePublication(Publication);
  Check(P.Version.Generation = High(UInt64),'publication exact uint64');
  Check((Length(P.Retired)=1) and (Length(P.Current)=1),'complete publication receipts');
  Check(P.Retired[0].Matches(Receipt(High(UInt64),1,'branch.b','old',False,'')),'old exact full receipt');
  Check(P.Current[0].Matches(Receipt(High(UInt64),2,'branch.a','new',True,'cursor')),'new exact full receipt');
  R := P.Current[0]; R.Expected.Revision := 3;
  Check(not R.Matches(P.Current[0]),'same token stale revision distinct');
  R := P.Current[0]; R.Continuation := K('other');
  Check(not R.Matches(P.Current[0]),'same token different continuation distinct');
  Q := P.Clone; Q.Current[0].Request := K('other');
  Check(P.Current[0].Request.Matches(K('new')),'detached publication arrays');
  S := ReadRuneTreeState(StateJson);
  Check(not S.Interactive and (S.Scope=High(UInt64)), 'exact read scope uint64');
  Check(S.Snapshot.Selection.Key.Matches(K('occurrence.1')),'actual selected occurrence');
  Check((Length(S.Pending)=1) and S.Pending[0].Matches(P.Current[0]),'pending matches branch exactly');
  T := S.Clone; T.Snapshot.Nodes[0].Caption := 'Other'; T.Pending[0].Request := K('other');
  Check(S.Snapshot.Nodes[0].Caption = 'Same','detached state nodes');
  Check(S.Pending[0].Request.Matches(K('new')),'detached state receipts');
  RejectPublication('['+V2+',[],[]]','positional publication');
  RejectPublication(StringReplace(Publication,'"retired":','"unknown":',[]),'unknown publication field');
  RejectPublication(StringReplace(Publication,'"retired":','"version":'+V2+',"retired":',[]),'duplicate version field');
  RejectPublication(StringReplace(Publication,NewReceipt,OldReceipt,[]),'current stale version');
  RejectPublication(StringReplace(Publication,'"request":"new"','"request":"old"',[]),'retired request reused');
  RejectPublication(StringReplace(Publication,NewReceipt,NewReceipt+','+NewReceipt,[]),'duplicate current request/parent');
  RejectPublication(StringReplace(Publication,',"continuation":"cursor"','',[]),'missing explicit continuation');
  RejectPublication(StringReplace(Publication,'"revision":2','"revision":2.0',[]),'fractional version');
  RejectPublication(StringReplace(Publication,'"revision":2','"revision":2e0',[]),'exponential version');
  RejectPublication(StringReplace(Publication,G,'18446744073709551616',[]),'uint64 overflow');
  RejectPublication(StringReplace(Publication,V2,V1,[]),'retirement on initial version');
  RejectState(StringReplace(StateJson,'"selected":"occurrence.1",','',[]),'missing selected nullable');
  RejectState(StringReplace(StateJson,'"selected":"occurrence.1"','"selected":"unknown"',[]),'unknown selection');
  RejectState(StringReplace(StateJson,NewReceipt,'',[]),'missing pending source receipt');
  RejectState(StringReplace(StateJson,NewReceipt,OldReceipt,[]),'stale pending version');
  RejectState(StringReplace(StateJson,NewReceipt,StringReplace(NewReceipt,'"cursor"','"other"',[]),[]),'pending continuation mismatch');
  RejectState(StringReplace(StateJson,NodeLeaf,StringReplace(NodeLeaf,'"parent":"branch.b"','"parent":"unknown"',[]),[]),'invalid parent topology in readback');
  RejectState(StringReplace(StateJson,NodeRoot,StringReplace(NodeRoot,'"expanded":true','"expanded":false',[]),[]),'hidden selection readback');
  RejectState(StringReplace(StateJson,'"interactive":false,"token":'+G,'"interactive":true,"token":0',[]),'zero interactive scope');
  RejectState(StringReplace(StateJson,'"label":"Same"','"label":"\uD800"',[]),'unpaired surrogate JSON escape');
  RejectState(StringReplace(StateJson,'"label":"Same"','"label":"\q"',[]),'malformed JSON escape');
  RejectState(StringReplace(StateJson,'"label":"Same"','"label":"Same","label":"duplicate"',[]),'duplicate node field');
  S := ReadRuneTreeState(StringReplace(StateJson,'"interactive":false,"token":'+G,'"interactive":false,"token":0',[]));
  Check(not S.Interactive and (S.Scope=0),'passive scope does not grant input');
  RejectState(StringOfChar(' ',16*1024*1024),'NUL-inclusive output cap')
end;

begin
  try
    TestTyped;
    TestTopology;
    TestWire;
    Writeln('RuneTreeModel tests PASS ',Pass)
  except
    on E:Exception do begin Writeln('FAIL: ',E.ClassName,': ',E.Message); Halt(1) end
  end
end.
