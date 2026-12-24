// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTableControllerTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneErrors, RuneBridge, RuneHostController, RuneTableModel, RuneTableController;

const
  Tree = '{"kind":"form","name":"root","w":640,"h":400,"children":[' +
    '{"kind":"layout","name":"panel","w":640,"h":400,"children":[' +
    '{"kind":"table","name":"items","w":640,"h":400,"data_nav":{"empty_view":true}}]}]}';

var Checks: Integer;

procedure Need(OK: Boolean; const Msg: string);
begin
  Inc(Checks);
  if not OK then raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF})
end;

function FirstData: TRuneTableSnapshot;
begin
  Result := Default(TRuneTableSnapshot);
  SetLength(Result.Columns, 2);
  Result.Columns[0] := TRuneTableColumn.Make(TRuneTableKey.Text('title'), 'Name', 120, True);
  Result.Columns[1] := TRuneTableColumn.Make(TRuneTableKey.Text('code'), 'Code', 100, False);
  SetLength(Result.Rows, 2);
  Result.Rows[0] := TRuneTableRow.Make(TRuneTableKey.Signed(Low(Int64)), ['Same', 'A']);
  Result.Rows[1] := TRuneTableRow.Make(TRuneTableKey.Unsigned(High(UInt64)), ['Same', 'B']);
  Result.Selection := TRuneTableSelection.Clear;
  Result.Sort := TRuneTableSort.None
end;

function EditAction: string;
begin
  Result := '{"op":"edit_cells","edits":[{"row":"i:-9223372036854775808","column":"s:dGl0bGU","previous":"Same","value":"New"}]}'
end;

function Evt(const V: TRuneTableState; const Action: string): TRuneHostEvent;
begin
  Result := Default(TRuneHostEvent);
  Result.ControlId := 'items';
  Result.Kind := 'table_proposal';
  Result.Payload := '{"version":{"generation":'+string(UIntToStr(V.Version.Generation))+
    ',"revision":'+string(UIntToStr(V.Version.Revision))+'},"scope":'+
    string(UIntToStr(V.Scope))+',"action":'+Action+'}'
end;

type
  TMode = (tmReject, tmAccept, tmSourceThenBad, tmSourceThenRaise, tmSourceThenRace, tmOwnerError, tmClose);
  TOwner = class(TComponent)
  public
    Table: TRuneTableController;
    Doc: TRuneHostController;
    Calls, SourceCommits, HostEvents: Integer;
    LastWidth: Single;
    MutateProposalCopy: Boolean;
    Mode: TMode;
    procedure Observe(Sender: TObject; const E: TRuneHostEvent);
    procedure Propose(const P: TRuneTableProposal; const Current: TRuneTableState; var Reply: TRuneTableReply);
  end;

procedure Towner.Observe(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(HostEvents)
end;

procedure Towner.Propose(const P: TRuneTableProposal; const Current: TRuneTableState; var Reply: TRuneTableReply);
var S: TRuneTableSnapshot;
  R, C: Integer;
  G, V: UInt64;
  CopyProposal: TRuneTableProposal;
begin
  Inc(Calls);
  if P.Kind=rtpColumns then
  begin
    LastWidth:=P.Widths[0].Width;
    if MutateProposalCopy then
    begin
      CopyProposal:=P;
      CopyProposal.Widths[0].Width:=999
    end
  end;
  if Mode = tmReject then Exit;
  if Mode = tmOwnerError then raise Exception.Create('simulated owner error');
  S := Current.Snapshot.Clone;
  if P.Kind = rtpSelect then
    S.Selection := TRuneTableSelection.Select(P.Key)
  else if P.Kind = rtpEdit then
  begin
    R := S.RowIndex(P.RowKey);
    C := S.ColumnIndex(P.ColumnKey);
    S.Rows[R].Cells[C] := P.Value
  end;
  // Test only: this counter witnesses a simulated external source commit.
  Inc(SourceCommits);
  Reply.MarkSourceCommitted;
  if Mode = tmSourceThenRaise then raise Exception.Create('capture after acknowledged source commit failed');
  if Mode = tmSourceThenRace then
    Doc.PatchTableJson('items', RuneTableReplaceJson(Current.Version,Current.Snapshot),G,V);
  if Mode = tmSourceThenBad then
    S.Rows[0].Key := S.Rows[1].Key;
  if Mode = tmClose then Doc.Close;
  Reply.PublishSnapshot(S)
end;

procedure Run;
var
  D: TRuneHostController;
  T: TRuneTableController;
  O: TOwner;
  S: TRuneTableState;
  V: TRuneTableVersion;
  A, B: TRuneTableReceipt;
  P, Exposed: TRuneTableProposal;
  E: TRuneHostEvent;
  Failed: Boolean;
  Calls, Commits: Integer;
  X: UInt64;
begin
  D := TRuneHostController.Create(nil);
  T := TRuneTableController.Create(nil);
  O := Towner.Create(nil);
  try
    O.Table := T; O.Doc := D;
    D.LoadTree(Tree);
    Failed := False;
    try T.Attach(D, 'items', nil, O.Propose) except on ERuneTableControllerError do Failed := True end;
    Need(Failed, 'receiver method requires explicit ownership');
    T.Attach(D, 'items', O, O.Propose);
    V := T.Install(FirstData);
    S := T.ReadState;
    Need(V.Valid and (V.Revision = 1) and V.Matches(S.Version) and S.Interactive, 'install committed version matches real readback');
    Need(S.Snapshot.Rows[0].Key.Matches(TRuneTableKey.Signed(Low(Int64))) and
      S.Snapshot.Rows[1].Key.Matches(TRuneTableKey.Unsigned(High(UInt64))), 'native exact stable identities');

    E := Evt(S, EditAction);
    E.Kind := 'other';
    Need(T.HandleEvent(E) = rpdUnclaimed, 'unrelated event untouched');
    E := Evt(S, '{"op":"split","ratio":0.5}');
    Need(T.HandleEvent(E) = rpdRejected, 'invalid claimed payload never falls through');
    E := Evt(S, EditAction);
    O.Mode := tmReject;
    Need(T.CaptureEvent(E, A) = rpdHandled, 'capture does not invoke owner');
    Need(O.Calls = 0, 'capture inert');
    Need(T.DispatchReceipt(A) = rpdRejected, 'owner rejects edit');
    Need(T.DispatchReceipt(A) = rpdRejected, 'same captured receipt may not replay');
    Need(O.Calls = 1, 'single rejected call consumed once');
    Need(T.HandleEvent(E) = rpdRejected, 'separate real gesture at same version can reach owner');
    Need(O.Calls = 2, 'distinct capture not deduped by revision');
    Need(S.Version.Matches(T.ReadState.Version), 'rejected proposals do not mutate native state');

    // Both the public reader and the callback must get detached width arrays.
    E := Evt(S,'{"op":"columns","widths":[["s:dGl0bGU",123.5]]}');
    Need(T.CaptureEvent(E,A)=rpdHandled,'capture actual width proposal');
    Exposed:=A.Proposal;
    Exposed.Widths[0].Width:=333;
    P:=A.Proposal;
    Need(P.Widths[0].Width=123.5,'inspection copy cannot change captured proposal');
    O.MutateProposalCopy:=True;
    Calls:=O.Calls;
    Need(T.DispatchReceipt(A)=rpdRejected,'owner rejects width proposal');
    Need((O.Calls=Calls+1) and (O.LastWidth=123.5),'owner sees original captured width');
    P:=A.Proposal;
    Need(P.Widths[0].Width=123.5,'callback array alias cannot change captured receipt');
    Need((T.DispatchReceipt(A)=rpdRejected) and (O.Calls=Calls+1),'copied receipt still only dispatched once');
    O.MutateProposalCopy:=False;
    E := Evt(S,EditAction);

    Calls:=O.Calls;
    Need(T.CaptureEvent(E,A)=rpdHandled,'capture before native owner barrier');
    T.InvalidateReceipts;
    Need(T.DispatchReceipt(A)=rpdRejected,'explicit native receipt invalidation');
    Need((O.Calls=Calls) and S.Version.Matches(T.ReadState.Version),'local barrier no owner call or version change');
    Need(T.CaptureEvent(E,A)=rpdHandled,'new capture after barrier');
    T.InputAllowed:=False;
    Need(T.HandleEvent(E)=rpdRejected,'disabled native owner denies immediate dispatch');
    Need(T.DispatchReceipt(A)=rpdRejected,'disabled native owner denies queued dispatch');
    T.InputAllowed:=True;
    Need(T.DispatchReceipt(A)=rpdRejected,'reenabling native owner does not restore retired receipt');
    Need((O.Calls=Calls) and S.Version.Matches(T.ReadState.Version),'native gate no owner effects');
    Need(T.HandleEvent(E)=rpdRejected,'new proposal after gate reopens is handled by rejecting owner');
    Need(O.Calls=Calls+1,'fresh receipt reaches owner after reenable');

    O.Mode := tmAccept;
    T.CaptureEvent(E, A);
    T.CaptureEvent(E, B);
    Need(T.DispatchReceipt(A) = rpdHandled, 'owner-authoritative accepted edit');
    Need(T.DispatchReceipt(B) = rpdRejected, 'queued old rendered revision rejected');
    S := T.ReadState;
    Need((S.Snapshot.Rows[0].Cells[0] = 'New') and (O.SourceCommits = 1) and
      (S.Version.Revision = V.Revision + 1), 'one source commit and one native revision');
    V := S.Version;
    Failed := False;
    try
      X := 123;
      D.PatchTableJson('items', RuneTableReplaceJson(V, S.Snapshot), X, X)
    except
      on E: ERuneBridgeError do Failed := E.Status = RUNE_BAD_ARGUMENT
    end;
    Need(Failed and (X = 0) and V.Matches(T.ReadState.Version), 'aliased version outputs rejected before native mutation');
    Inc(V.Revision);
    Failed := False;
    try T.ReplaceAt(V, S.Snapshot) except on ERuneTableStaleError do Failed := True end;
    Need(Failed and S.Version.Matches(T.ReadState.Version), 'stale CAS no publication');

    // Hide/show changes eligibility interval even though ownership revision stays.
    E := Evt(S,'{"op":"select","key":"u:18446744073709551615"}');
    Need(T.CaptureEvent(E, A) = rpdHandled, 'capture before hide');
    D.SetVisible('panel', False);
    Need(not T.ReadState.Interactive, 'hidden ancestor reflected in authoritative input scope');
    Calls := O.Calls;
    D.SetVisible('panel', True);
    Need((S.Scope <> T.ReadState.Scope) and S.Version.Matches(T.ReadState.Version), 'hide/show changes scope without data version');
    Need(T.DispatchReceipt(A) = rpdRejected, 'old hide/show eligibility scope retired');
    S := T.ReadState;
    E := Evt(S,'{"op":"select","key":"u:18446744073709551615"}');
    D.SetVisible('panel',False);
    Need(T.HandleEvent(E) = rpdRejected, 'hidden proposal does not invoke owner');
    V := T.ReplaceAt(S.Version,S.Snapshot);
    Need((V.Revision = S.Version.Revision+1) and not T.ReadState.Interactive, 'owner publication while hidden');
    D.SetVisible('panel',True);
    Need(O.Calls = Calls, 'no hidden owner effects');
    S := T.ReadState;
    E := Evt(S,'{"op":"select","key":"u:18446744073709551615"}');

    O.Mode := tmSourceThenBad;
    Commits := O.SourceCommits;
    Need(T.CaptureEvent(E, A) = rpdHandled, 'capture for postcommit failure');
    Failed := False;
    try T.DispatchReceipt(A) except on ERuneTableViewSyncError do Failed := True end;
    Need(Failed and (O.SourceCommits = Commits + 1) and S.Version.Matches(T.ReadState.Version), 'source committed, invalid view patch did not publish');
    Need(T.DispatchReceipt(A) = rpdRejected, 'postcommit failure cannot replay captured command');
    O.Mode := tmSourceThenRaise;
    Failed := False;
    try T.HandleEvent(E) except on ERuneTableViewSyncError do Failed := True end;
    Need(Failed and (O.SourceCommits = Commits + 2), 'snapshot capture exception after source is distinct');
    O.Mode := tmOwnerError;
    Failed := False;
    try T.HandleEvent(E)
    except
      on X: ERuneTableViewSyncError do Need(False,'unacknowledged owner error is not claimed committed');
      on ERuneTableOwnerError do Failed := True
    end;
    Need(Failed and (O.SourceCommits = Commits + 2), 'owner callback error distinct, no automatic retry');

    O.Mode := tmSourceThenRace;
    Need(T.CaptureEvent(E,A)=rpdHandled, 'capture before competing owner publication');
    Failed := False;
    try T.DispatchReceipt(A) except on ERuneTableViewSyncError do Failed:=True end;
    Need(Failed and (O.SourceCommits=Commits+3) and (T.ReadState.Version.Revision=S.Version.Revision+1),
      'source commit plus real CAS stale is view-sync error, not another source operation');
    Need(T.DispatchReceipt(A)=rpdRejected, 'source commit plus CAS failure cannot replay');
    S:=T.ReadState;
    E:=Evt(S,'{"op":"select","key":"u:18446744073709551615"}');

    O.Mode := tmReject;
    T.CaptureEvent(E, A);
    T.Detach;
    T.AttachExisting(D,'items',O,O.Propose);
    Need(T.DispatchReceipt(A) = rpdRejected, 'old attachment cannot dispatch into new owner');
    O.Free; O := nil;
    Need(T.HandleEvent(E) = rpdRejected, 'dead receiver tombstone, matching event still claimed');
    Need(S.Version.Matches(T.ReadState.Version), 'destroyed receiver did not destroy borrowed table');

    T.Detach;
    O := Towner.Create(nil);
    O.Table := T; O.Doc := D; O.Mode := tmClose;
    T.AttachExisting(D,'items',O,O.Propose);
    T.CaptureEvent(E, A);
    Failed := False;
    // This direct call takes place outside the native callback stack.
    try T.DispatchReceipt(A) except on ERuneTableViewSyncError do Failed := True end;
    Need(Failed and not D.HasTree and (O.SourceCommits = 1), 'source can close doc after commit, no stale native access');
    Need(T.DispatchReceipt(A) = rpdRejected, 'closed document never consumes old receipt again')
  finally
    O.Free;
    D.Free;
    T.Free
  end
end;

function TinyPng: TBytes;
const H = '89504E470D0A1A0A0000000D49484452000000010000000108060000001F15C4890000000D49444154789C63D06F3EFF1F0004E70281A59F24FC0000000049454E44AE426082';
var I: Integer;
begin
  Result:=nil;
  SetLength(Result,Length(H) div 2);
  for I:=0 to High(Result) do Result[I]:=Byte(StrToInt('$'+Copy(H,I*2+1,2)))
end;

function FileBytes(const Name: string): TBytes;
var F: TFileStream;
begin
  Result:=nil;
  F:=TFileStream.Create({$IFDEF FPC}UTF8Encode(Name){$ELSE}Name{$ENDIF},fmOpenRead);
  try
    if (F.Size<=0) or (F.Size>1024*1024) then
      raise Exception.Create('Unexpected image witness size');
    SetLength(Result,Integer(F.Size));
    F.ReadBuffer(Result[0],Length(Result))
  finally
    F.Free
  end
end;

function EqualBytes(const A,B:TBytes):Boolean;
begin
  Result:=(Length(A)=Length(B)) and
    ((Length(A)=0) or CompareMem(@A[0],@B[0],Length(A)))
end;

procedure RemoveWitness(const Name:string);
begin
  if Name<>'' then
    {$IFDEF FPC}SysUtils.DeleteFile(UTF8Encode(Name)){$ELSE}System.SysUtils.DeleteFile(Name){$ENDIF}
end;

procedure ImageWitness;
const
  ImageTree = '{"kind":"form","name":"Root","w":96,"h":96,"children":['+
    '{"kind":"image","name":"Picture","x":0,"y":0,"w":96,"h":96}]}';
var
  D: TRuneHostController;
  O: Towner;
  G: TGuid;
  Stem, BeforeName, AfterName, ClearName: string;
  P, Bad, BeforeBytes, AfterBytes, ClearBytes:TBytes;
  Failed:Boolean;
begin
  D:=TRuneHostController.Create(nil);
  O:=Towner.Create(nil);
  try
    CreateGUID(G);
    Stem:=IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)))+'table-image-'+string(GUIDToString(G));
    BeforeName:=Stem+'-before.png';
    AfterName:=Stem+'-after.png';
    ClearName:=Stem+'-clear.png';
    D.LoadTree(ImageTree);
    D.OnControlEvent:=O.Observe;
    P:=TinyPng;
    D.SetImagePng('Picture',P);
    D.RenderHeadlessPng(BeforeName,96,96);
    BeforeBytes:=FileBytes(BeforeName);
    Bad:=Copy(P,0,Length(P));
    Bad[32]:=Bad[32] xor $FF;
    Failed:=False;
    try D.SetImagePng('Picture',Bad) except on ERuneBridgeError do Failed:=True end;
    Need(Failed,'invalid PNG rejected by actual native decoder');
    D.RenderHeadlessPng(AfterName,96,96);
    AfterBytes:=FileBytes(AfterName);
    Need(EqualBytes(BeforeBytes,AfterBytes),'invalid PNG leaves identical rendered image');
    D.ClearImage('Picture');
    D.RenderHeadlessPng(ClearName,96,96);
    ClearBytes:=FileBytes(ClearName);
    Need(not EqualBytes(BeforeBytes,ClearBytes),'explicit native image clear changes the rendering');
    Need(O.HostEvents=0,'image patch and clear do not issue user callbacks')
  finally
    RemoveWitness(BeforeName);
    RemoveWitness(AfterName);
    RemoveWitness(ClearName);
    D.Free;
    O.Free
  end
end;

begin
  try
    Run;
    ImageWitness;
    Writeln('PASS owner table controller ', Checks, ' checks')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end
end.
