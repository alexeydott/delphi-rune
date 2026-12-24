// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneTableModelTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}SysUtils, {$ELSE}System.SysUtils, {$ENDIF}
  RuneErrors, RuneTableModel, RuneBindingJson, RuneWireUtf8;

var Checks: Integer;

procedure Need(Condition: Boolean; const Msg: string);
begin
  Inc(Checks);
  if not Condition then raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF})
end;

procedure BadWire(const S: string);
var Failed: Boolean;
begin
  Failed := False;
  try TRuneTableKey.FromWire(S) except on ERuneError do Failed := True end;
  Need(Failed, 'invalid opaque key rejected')
end;

procedure BadProposal(const S: string);
var Failed: Boolean;
begin
  Failed := False;
  try ReadRuneTableProposal(S) except on ERuneProtocolError do Failed := True end;
  Need(Failed, 'invalid proposal rejected')
end;

procedure BadState(const S: string);
var Failed: Boolean;
begin
  Failed := False;
  try ReadRuneTableState(S) except on ERuneProtocolError do Failed := True end;
  Need(Failed, 'invalid readback rejected')
end;

procedure Keys;
var K: TRuneTableKey;
  I: Int64;
  U: UInt64;
  S, T: string;
  Failed: Boolean;
begin
  K := TRuneTableKey.Signed(Low(Int64));
  Need((K.Wire = 'i:-9223372036854775808') and K.TrySigned(I) and (I = Low(Int64)), 'minimum signed identity');
  K := TRuneTableKey.Signed(High(Int64));
  Need((K.Wire = 'i:9223372036854775807') and K.TrySigned(I) and (I = High(Int64)), 'maximum signed identity');
  K := TRuneTableKey.Unsigned(High(UInt64));
  Need((K.Wire = 'u:18446744073709551615') and K.TryUnsigned(U) and (U = High(UInt64)), 'maximum unsigned identity');
  Need(not TRuneTableKey.Signed(1).Matches(TRuneTableKey.Unsigned(1)), 'distinct numeric namespaces');
  Need(not TRuneTableKey.FromWire('i:-0').TrySigned(I), 'negative zero is not a canonical signed key');
  Need(not TRuneTableKey.FromWire('i:01').TrySigned(I), 'leading zeros rejected');
  Need(not TRuneTableKey.FromWire('i:9223372036854775808').TrySigned(I), 'signed positive overflow rejected');
  Need(not TRuneTableKey.FromWire('i:-9223372036854775809').TrySigned(I), 'signed negative overflow rejected');
  Need(not TRuneTableKey.FromWire('u:18446744073709551616').TryUnsigned(U), 'unsigned overflow rejected');
  Need(not TRuneTableKey.FromWire('u:-1').TryUnsigned(U), 'unsigned negative rejected');
  S := WideChar($0416); S := S + WideChar($D83D) + WideChar($DE80) + WideChar($0301);
  K := TRuneTableKey.Text(S);
  Need(K.TryText(T) and (T = S), 'Unicode and supplementary scalar roundtrip');
  K := TRuneTableKey.Text('');
  Need(K.Valid and K.TryText(T) and (T = '') and (K.Wire = 's:'), 'empty text distinct from absent identity');
  Need(not Default(TRuneTableKey).Valid, 'default key invalid');
  K := TRuneTableKey.Text(string(StringOfChar('a', 190)));
  Need((Length(K.Wire) = 256) and K.TryText(T) and (T = string(StringOfChar('a', 190))), 'exact bounded text key');
  Failed := False;
  try TRuneTableKey.Text(string(StringOfChar('a', 191))) except on ERuneError do Failed := True end;
  Need(Failed, 'text key one byte over maximum');
  Failed := False;
  try TRuneTableKey.Text(string(WideChar($D800))) except on ERuneError do Failed := True end;
  Need(Failed, 'unpaired surrogate rejected');
  Need(not TRuneTableKey.FromWire('s:_w').TryText(T), 'invalid UTF-8 bytes rejected');
  Need(not TRuneTableKey.FromWire('s:YR').TryText(T), 'noncanonical trailing bits rejected');
  Need(not TRuneTableKey.FromWire('s:A').TryText(T), 'invalid base64 length rejected');
  Need(not TRuneTableKey.FromWire('s:YQ=').TryText(T), 'padded base64 rejected');
  Need(TRuneTableKey.FromWire('external').Wire = 'external', 'independent C client opaque key');
  BadWire('');
  BadWire('   ');
  BadWire(string(WideChar($3000)));
  BadWire('a' + #10 + 'b');
  BadWire(string(StringOfChar('a', 257)))
end;

const
  VersionJson = '{"generation":18446744073709551615,"revision":9223372036854775809}';
  CurrentJson = '{"version":' + VersionJson + ',"interactive":true,"scope":18446744073709551614,' +
    '"columns":[{"key":"s:Yw","label":"Column","width":80.5,"editable":true}],' +
    '"rows":[{"key":"i:-9223372036854775808","cells":["Old"]}],"selected":"i:-9223372036854775808","sort":null}';
  ProposalHead = '{"version":' + VersionJson + ',"scope":18446744073709551614,"action":';

procedure ModelAndWire;
var Cur, CopyState: TRuneTableState;
  S, C: TRuneTableSnapshot;
  P: TRuneTableProposal;
  V: TRuneTableVersion;
  Json: string;
  D: TRuneBindingJson;
  Failed: Boolean;
  N, I: Integer;
begin
  Cur := ReadRuneTableState(CurrentJson);
  Need((Cur.Version.Generation = High(UInt64)) and
    (Cur.Version.Revision = UInt64(High(Int64)) + 2) and
    (Cur.Scope = High(UInt64) - 1) and Cur.Interactive, 'version and scope exact integer tokens');
  Need((Length(Cur.Snapshot.Columns) = 1) and (Cur.Snapshot.Columns[0].Width = 80.5) and
    (Cur.Snapshot.Selection.Kind = rtsKey), 'typed readback');
  S := Cur.Snapshot;
  C := S.Clone;
  C.Rows[0].Cells[0] := 'Edited';
  Need(S.Rows[0].Cells[0] = 'Old', 'snapshot clone detaches nested dynamic arrays');
  C.Selection := TRuneTableSelection.Keep;
  C.Sort := TRuneTableSort.ByColumn(C.Columns[0].Key, True);
  Json := RuneTableReplaceJson(Cur.Version, C);
  D := TRuneBindingJson.Create(Json);
  try
    Need(D.Root.Field('op').Text = 'replace', 'replace operation');
    V := Cur.Version;
    Need(RuneBindingUInt(D.Root.Field('expected').Field('generation')) = V.Generation, 'exact CAS generation');
    Need(D.Root.Field('snapshot').Field('selection').Text = 'keep', 'explicit keep selection');
    Need(D.Root.Field('snapshot').Field('rows').Child(0).Field('cells').Child(0).Text = 'Edited', 'owner-supplied display text')
  finally
    D.Free
  end;

  P := ReadRuneTableProposal(ProposalHead+'{"op":"edit_cells","edits":[{"row":"i:-9223372036854775808","column":"s:Yw","previous":"Old","value":"New"}]}}');
  Need((P.Kind = rtpEdit) and P.Eligible(Cur), 'current typed cell edit');
  CopyState := Cur; Inc(CopyState.Version.Revision);
  Need(not P.Eligible(CopyState), 'stale version rejected');
  CopyState := Cur; Dec(CopyState.Scope);
  Need(not P.Eligible(CopyState), 'stale input interval rejected');
  CopyState := Cur; CopyState.Interactive := False;
  Need(not P.Eligible(CopyState), 'hidden or disabled table rejected');
  CopyState := Cur; CopyState.Snapshot := C;
  Need(not P.Eligible(CopyState), 'mismatched previous value rejected');
  CopyState := Cur; CopyState.Snapshot := S.Clone; CopyState.Snapshot.Columns[0].Editable := False;
  Need(not P.Eligible(CopyState), 'read-only cell rejected');
  P := ReadRuneTableProposal(ProposalHead + '{"op":"columns","widths":[["s:Yw",100.125]]}}');
  Need(P.Eligible(Cur) and (P.Widths[0].Width = 100.125), 'column width proposal');
  P := ReadRuneTableProposal(ProposalHead + '{"op":"sort","key":"s:Yw","descending":true}}');
  Need(P.Eligible(Cur) and P.Descending, 'sort proposal');
  P := ReadRuneTableProposal(ProposalHead + '{"op":"select","key":"i:-9223372036854775808"}}');
  Need(P.Eligible(Cur), 'select exact row');
  P.Key := TRuneTableKey.Unsigned(0);
  Need(not P.Eligible(Cur), 'unknown row rejected');

  BadProposal(ProposalHead+'{"op":"split","ratio":0.5}}');
  BadProposal(ProposalHead+'{"op":"columns","widths":[["s:Yw",100],["s:Yw",110]]}}');
  BadProposal(ProposalHead+'{"op":"columns","widths":[["s:Yw",1e999]]}}');
  BadProposal(ProposalHead+'{"op":"edit_cells","edits":[]}}');
  BadProposal(ProposalHead+'{"op":"edit_cells","edits":[{"row":"r","column":"c","previous":"Old","value":"a\nb"}]}}');
  BadProposal(ProposalHead+'{"op":"select","key":"r","key":"duplicate"}}');
  BadProposal(string(StringReplace(ProposalHead,'18446744073709551615','18446744073709551616',[]))+'{"op":"select","key":"r"}}');
  BadState(string(StringReplace(CurrentJson,'"width":80.5','"width":0',[])));
  BadState(string(StringReplace(CurrentJson,'"selected":"i:-9223372036854775808"','"selected":"unknown"',[])));
  BadState(string(StringReplace(CurrentJson,'["Old"]','[]',[])));

  C := S.Clone;
  SetLength(C.Columns, 2);
  C.Columns[1] := C.Columns[0];
  Failed := False;
  try RuneTableInstallJson(C) except on ERuneError do Failed := True end;
  Need(Failed, 'duplicate model column rejected before serialization');

  // Actual encoded string budget, not merely item count. Repeated Unicode
  // values share the caller's source storage, but every cell is serialized.
  C := Default(TRuneTableSnapshot);
  SetLength(C.Columns, 64);
  for I := 0 to 63 do C.Columns[I] := TRuneTableColumn.Make(TRuneTableKey.Unsigned(UInt64(I)), '', 80);
  SetLength(C.Rows, 128);
  SetLength(Json,2048);
  for I := 1 to Length(Json) do Json[I] := WideChar($0416);
  Need(Length(WireEncode(Json))=4096, 'test uses actual multibyte UTF-8 cells');
  for N := 0 to High(C.Rows) do
  begin
    C.Rows[N].Key := TRuneTableKey.Unsigned(UInt64(N));
    SetLength(C.Rows[N].Cells, 64);
    for I := 0 to 63 do C.Rows[N].Cells[I] := Json
  end;
  Failed := False;
  try RuneTableInstallJson(C) except on ERuneError do Failed := True end;
  Need(Failed, 'expanded UTF-8 snapshot budget')
end;

begin
  try
    Keys;
    ModelAndWire;
    Writeln('PASS owner table model ', Checks, ' checks')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end
end.
