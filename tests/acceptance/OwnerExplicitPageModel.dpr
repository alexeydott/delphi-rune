// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program OwnerExplicitPageModel;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads,{$ENDIF}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneTableModel, RuneTableCellModel, RuneTableHeaderModel, RuneBindingJson;

const
  OwnerPageCapacity = 512; // example application policy, not an SDK limit
  RecordTotal = 9001;

type
  // Example application-owned lease: it is not a new Rune wire type.
  TOwnerPageLease = record
    Query, Data, Order, Layout, Permission: UInt64;
    RequestId, BodyDataEpoch: UInt64;
    Offset, Total: UInt64;
    Count: Cardinal;
    Version: TRuneTableVersion;
    SourceEpoch: UInt64;
    Header: TRuneHeaderStamp;
    function Matches(const Other: TOwnerPageLease): Boolean;
  end;
  TOwnerKeys = array of TRuneTableKey;

var
  Checks: Integer;

procedure Check(Condition: Boolean; const Name: string);
begin
  if not Condition then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(Name){$ELSE}Name{$ENDIF});
  Inc(Checks);
  Writeln('PASS ', Name)
end;

function TOwnerPageLease.Matches(const Other: TOwnerPageLease): Boolean;
begin
  Result := (Query = Other.Query) and (Data = Other.Data) and
    (Order = Other.Order) and (Layout = Other.Layout) and
    (Permission = Other.Permission) and (RequestId = Other.RequestId) and
    (BodyDataEpoch = Other.BodyDataEpoch) and (Offset = Other.Offset) and
    (Total = Other.Total) and (Count = Other.Count) and
    Version.Matches(Other.Version) and (SourceEpoch = Other.SourceEpoch) and
    Header.Matches(Other.Header)
end;

function MakeHeader(Total: UInt64): TRuneHeaderSnapshot;
var
  I: Integer;
begin
  Result := Default(TRuneHeaderSnapshot);
  Result.Stamp.Source := 1;
  Result.Stamp.Columns := 1;
  Result.Stamp.Filters := 1;
  Result.Stamp.Order := 1;
  Result.Stamp.Choices := 1;
  Result.SourceTotal := Total;
  Result.AllowZeroVisible := True;
  Result.AllowMultiSort := True;
  SetLength(Result.Columns, 3);
  for I := 0 to High(Result.Columns) do
  begin
    Result.Columns[I].Key := TRuneTableKey.Signed(10 + I);
    Result.Columns[I].Caption := 'Column ' + IntToStr(I);
    Result.Columns[I].Eligible := True;
    Result.Columns[I].Visible := I < 2;
    Result.Columns[I].Capabilities := [rhcVisibility, rhcSort, rhcFilter, rhcReadChoices];
    Result.Columns[I].MinWidth := 28;
    Result.Columns[I].MaxWidth := 4096;
    Result.Columns[I].EffectiveWidth := 100;
    Result.Columns[I].Operators := [rhoEqual, rhoIn];
    Result.Columns[I].ValueKinds := [rhsSigned];
    Result.Columns[I].EntryMode := rheExplicit
  end;
  SetLength(Result.VisibleOrder, 2);
  Result.VisibleOrder[0] := Result.Columns[1].Key;
  Result.VisibleOrder[1] := Result.Columns[0].Key;
  // Committed criteria and full sort include a hidden column.
  Result.Columns[2].FilterActive := True;
  Result.Columns[2].FilterSummary := 'Owner criterion';
  SetLength(Result.Criteria, 1);
  Result.Criteria[0].Column := Result.Columns[2].Key;
  Result.Criteria[0].OperatorKind := rhoIn;
  SetLength(Result.Criteria[0].Values, 2);
  Result.Criteria[0].Values[0] := TRuneHeaderScalar.Signed(9);
  Result.Criteria[0].Values[1] := TRuneHeaderScalar.Signed(512);
  SetLength(Result.Sort, 2);
  Result.Sort[0] := TRuneHeaderSortTerm.Make(Result.Columns[2].Key, True);
  Result.Sort[1] := TRuneHeaderSortTerm.Make(Result.Columns[0].Key, False);
  Result.Validate
end;

function MakeLease(const H: TRuneHeaderSnapshot; Offset: UInt64;
  Revision, DataEpoch, RequestId: UInt64): TOwnerPageLease;
var
  Remaining: UInt64;
begin
  if Offset > H.SourceTotal then
    raise ERuneTableModelError.Create('owner offset exceeds total');
  Remaining := H.SourceTotal - Offset;
  Result := Default(TOwnerPageLease);
  // Detached example owner/query identities are distinct from view readback.
  Result.Query := 7;
  Result.Data := 11;
  Result.Order := H.Stamp.Order;
  Result.Layout := H.Stamp.Columns;
  Result.Permission := 13;
  Result.RequestId := RequestId;
  Result.BodyDataEpoch := DataEpoch;
  Result.Offset := Offset;
  Result.Total := H.SourceTotal;
  if Remaining > OwnerPageCapacity then
    Result.Count := OwnerPageCapacity
  else
    Result.Count := Cardinal(Remaining);
  // These detached example values model exact readback, not a real session.
  Result.Version.Generation := 1;
  Result.Version.Revision := Revision;
  Result.SourceEpoch := H.Stamp.Source;
  Result.Header := H.Stamp
end;

function BuildPage(const H: TRuneHeaderSnapshot; const Keys: TOwnerKeys;
  const Current, Expected: TOwnerPageLease): TRuneTableSnapshot;
var
  I, J, K: Integer;
  Remaining: UInt64;
begin
  // Current is the independently trusted owner/readback state; Expected is
  // copied by the initiating request. Never construct Current from Expected.
  if not Current.Matches(Expected) then
    raise ERuneTableModelError.Create('stale owner page request');
  H.Validate;
  if not Current.Version.Valid or (Current.Query = 0) or (Current.Data = 0) or
    (Current.Order = 0) or (Current.Layout = 0) or (Current.Permission = 0) or
    (Current.RequestId = 0) or (Current.BodyDataEpoch = 0) or
    (Current.SourceEpoch = 0) or not H.Stamp.Matches(Current.Header) or
    (Current.Total <> H.SourceTotal) or
    (UInt64(Length(Keys)) <> Current.Total) or (Current.Offset > Current.Total) then
    raise ERuneTableModelError.Create('owner page lease mismatch');
  Remaining := Current.Total - Current.Offset;
  if Remaining > OwnerPageCapacity then Remaining := OwnerPageCapacity;
  if Current.Count <> Remaining then
    raise ERuneTableModelError.Create('owner page count mismatch');
  Result := Default(TRuneTableSnapshot);
  Result.Selection := TRuneTableSelection.Clear;
  // The body cannot encode this complete multi-column/hidden sort vector.
  Result.Sort := TRuneTableSort.None;
  SetLength(Result.Columns, Length(H.VisibleOrder));
  for I := 0 to High(Result.Columns) do
  begin
    K := H.ColumnIndex(H.VisibleOrder[I]);
    Result.Columns[I] := TRuneTableColumn.Make(H.Columns[K].Key,
      H.Columns[K].Caption, H.Columns[K].EffectiveWidth, False)
  end;
  if Length(Result.Columns) = 0 then Exit;
  SetLength(Result.Rows, Integer(Current.Count));
  for I := 0 to High(Result.Rows) do
  begin
    Result.Rows[I].Key := Keys[Integer(Current.Offset) + I];
    SetLength(Result.Rows[I].Cells, Length(Result.Columns));
    for J := 0 to High(Result.Columns) do
      // Duplicate display text deliberately does not identify a record.
      Result.Rows[I].Cells[J] := 'Same display text'
  end
end;

function ActiveFor(const Body: TRuneTableSnapshot;
  const Row, Col: TRuneTableKey): TRuneTableActiveCell;
begin
  Result := TRuneTableActiveCell.None;
  if (Body.RowIndex(Row) >= 0) and (Body.ColumnIndex(Col) >= 0) then
    Result := TRuneTableActiveCell.Select(TRuneTableCellAddress.Make(Row, Col))
end;

function WireActiveMatches(const L: TOwnerPageLease; const Body: TRuneTableSnapshot;
  const Active: TRuneTableActiveCell): Boolean;
var
  D: TRuneBindingJson;
  A: TRuneJsonValue;
begin
  D := TRuneBindingJson.Create(RuneTableCellReplaceJson(L.Version,
    L.SourceEpoch, Body, Active));
  try
    A := D.Root.Field('snapshot').Field('active');
    Result := (A <> nil) and
      (((not Active.Present) and (A.Kind = jkNull)) or
       (Active.Present and (A.Kind = jkObject) and
        (A.Field('row').Text = Active.Cell.RowKey.Wire) and
        (A.Field('column').Text = Active.Cell.ColumnKey.Wire)))
  finally
    D.Free
  end
end;

function RejectOffPage(const L: TOwnerPageLease; const Body: TRuneTableSnapshot;
  const Row, Col: TRuneTableKey): Boolean;
begin
  Result := False;
  try
    RuneTableCellReplaceJson(L.Version, L.SourceEpoch, Body,
      TRuneTableActiveCell.Select(TRuneTableCellAddress.Make(Row, Col)))
  except on ERuneTableModelError do Result := True end
end;

function RejectBadLease(const H: TRuneHeaderSnapshot; const Keys: TOwnerKeys;
  const Current, Expected: TOwnerPageLease): Boolean;
begin
  Result := False;
  try
    BuildPage(H, Keys, Current, Expected)
  except on ERuneTableModelError do Result := True end
end;

function MakeChoices(const H: TRuneHeaderSnapshot): TRuneHeaderOptionPage;
var
  I: Integer;
begin
  Result := Default(TRuneHeaderOptionPage);
  Result.Stamp := H.Stamp;
  Result.Column := H.Columns[2].Key;
  Result.Offset := 512;
  Result.Total := 5001;
  Result.Complete := False;
  SetLength(Result.Choices, 512);
  SetLength(Result.CommittedKeys, 2);
  Result.CommittedKeys[0] := TRuneTableKey.Signed(9); // off-page
  Result.CommittedKeys[1] := TRuneTableKey.Signed(512); // on-page
  for I := 0 to High(Result.Choices) do
  begin
    Result.Choices[I].Key := TRuneTableKey.Signed(512 + I);
    Result.Choices[I].Value := TRuneHeaderScalar.Signed(512 + I);
    Result.Choices[I].Caption := 'Repeated caption';
    Result.Choices[I].Enabled := True;
    Result.Choices[I].Checked := I = 0
  end;
  Result.ValidateFor(H)
end;

function RejectChoices(const H: TRuneHeaderSnapshot;
  const P: TRuneHeaderOptionPage): Boolean;
begin
  Result := False;
  try P.ValidateFor(H)
  except on ERuneHeaderError do Result := True end
end;

procedure Run;
var
  Keys, EmptyKeys: TOwnerKeys;
  H, InitialHeader, NoVisible, NoRecords: TRuneHeaderSnapshot;
  L, Expected, Old, Changed: TOwnerPageLease;
  Body: TRuneTableSnapshot;
  GlobalKey, GlobalColumn, Swap: TRuneTableKey;
  Active: TRuneTableActiveCell;
  Choices, BadChoices: TRuneHeaderOptionPage;
  I: Integer;
begin
  H := MakeHeader(RecordTotal);
  InitialHeader := H.Clone;
  SetLength(Keys, RecordTotal);
  for I := 0 to High(Keys) do
    Keys[I] := TRuneTableKey.Unsigned(UInt64(9007199254740993) + UInt64(I) * 17);
  GlobalKey := Keys[700];
  GlobalColumn := H.VisibleOrder[0];

  L := MakeLease(H, 0, 1, 101, 1001);
  Expected := L;
  Body := BuildPage(H, Keys, L, Expected);
  Active := ActiveFor(Body, GlobalKey, GlobalColumn);
  Check((Length(Body.Rows) = 512) and (H.SourceTotal = RecordTotal),
    'first finite page is not the source total');
  Check(Body.Columns[0].Key.Matches(H.Columns[1].Key) and
    Body.Columns[1].Key.Matches(H.Columns[0].Key),
    'visible columns follow owner order, not catalog ordinal');
  Check(not Active.Present and WireActiveMatches(L, Body, Active),
    'off-page owner selection serializes nullable active cell');
  Check(RejectOffPage(L, Body, GlobalKey, GlobalColumn),
    'existing SDK rejects off-page active-cell fabrication');
  Check(not Body.Sort.Present and (Length(H.Sort) = 2) and
    H.Sort[0].Column.Matches(H.Columns[2].Key) and
    H.Criteria[0].Column.Matches(H.Columns[2].Key),
    'hidden criterion and multi-sort remain in full header');

  Old := L;
  L := MakeLease(H, 512, 2, 102, 1002);
  Expected := L;
  Body := BuildPage(H, Keys, L, Expected);
  Active := ActiveFor(Body, GlobalKey, GlobalColumn);
  Check(Body.Rows[0].Key.Matches(Keys[512]) and
    (Body.RowIndex(GlobalKey) = 188), 'exact second ordered slice');
  Check(Active.Present and Active.Cell.RowKey.Matches(GlobalKey) and
    WireActiveMatches(L, Body, Active), 'restore exact global cell on page');
  Check(RejectBadLease(H, Keys, L, Old) and H.SameState(InitialHeader),
    'old page request rejected while committed header remains unchanged');
  Changed := L;
  Inc(Changed.Permission);
  Check(RejectBadLease(H, Keys, L, Changed), 'permission incarnation rejects stale request');
  Changed := L;
  Inc(Changed.Data);
  Check(RejectBadLease(H, Keys, L, Changed), 'owner data revision rejects stale request');
  Changed := L;
  Inc(Changed.Layout);
  Check(RejectBadLease(H, Keys, L, Changed), 'owner layout revision rejects stale request');
  Changed := L;
  Inc(Changed.Query);
  Check(RejectBadLease(H, Keys, L, Changed), 'owner query incarnation rejects stale request');
  Changed := L;
  Inc(Changed.Order);
  Check(RejectBadLease(H, Keys, L, Changed), 'owner order revision rejects stale request');
  Changed := L;
  Inc(Changed.SourceEpoch);
  Check(RejectBadLease(H, Keys, L, Changed), 'body source epoch rejects stale request');
  Changed := L;
  Inc(Changed.Header.Source);
  Check(RejectBadLease(H, Keys, L, Changed), 'header source incarnation rejects stale request');
  Changed := L;
  Inc(Changed.Version.Generation);
  Check(RejectBadLease(H, Keys, L, Changed), 'body generation rejects stale request');
  Changed := L;
  Inc(Changed.Version.Revision);
  Check(RejectBadLease(H, Keys, L, Changed), 'body revision rejects stale request');
  Changed := L;
  Inc(Changed.BodyDataEpoch);
  Check(RejectBadLease(H, Keys, L, Changed), 'body data epoch rejects stale request');
  Changed := L;
  Inc(Changed.RequestId);
  Check(RejectBadLease(H, Keys, Changed, Expected), 'old request identity rejected at same body revision');

  Old := L;
  L := MakeLease(H, 8704, 3, 103, 1003);
  Expected := L;
  Body := BuildPage(H, Keys, L, Expected);
  Active := ActiveFor(Body, GlobalKey, GlobalColumn);
  Check((Length(Body.Rows) = 297) and Body.Rows[296].Key.Matches(Keys[9000]),
    'last page is exact remainder without truncation');
  Check(not Active.Present and WireActiveMatches(L, Body, Active) and
    GlobalKey.Matches(Keys[700]), 'off-page selection remains owner-owned');
  Changed := L;
  Changed.Count := 513;
  Check(RejectBadLease(H, Keys, Changed, Changed), 'oversize owner page rejected');
  Changed := L;
  Changed.Offset := H.SourceTotal + 1;
  Check(RejectBadLease(H, Keys, Changed, Changed), 'out-of-range owner offset rejected');

  Swap := Keys[10];
  Keys[10] := Keys[700];
  Keys[700] := Swap;
  Inc(H.Stamp.Order);
  L := MakeLease(H, 0, 4, 104, 1004);
  Check(RejectBadLease(H, Keys, L, Old), 'old exact header order stamp rejected');
  Check(RejectBadLease(H, Keys, Old, Old), 'stale header cannot be made current by equal leases');
  Expected := L;
  Body := BuildPage(H, Keys, L, Expected);
  Active := ActiveFor(Body, GlobalKey, GlobalColumn);
  Check((Body.RowIndex(GlobalKey) = 10) and Active.Present and
    WireActiveMatches(L, Body, Active), 'reordered source restores stable key, not ordinal');

  NoVisible := H.Clone;
  Inc(NoVisible.Stamp.Columns);
  for I := 0 to High(NoVisible.Columns) do NoVisible.Columns[I].Visible := False;
  SetLength(NoVisible.VisibleOrder, 0);
  NoVisible.Validate;
  L := MakeLease(NoVisible, 0, 5, 105, 1005);
  Expected := L;
  Body := BuildPage(NoVisible, Keys, L, Expected);
  Check((Length(Body.Columns) = 0) and (Length(Body.Rows) = 0) and
    (NoVisible.SourceTotal = RecordTotal) and (Length(NoVisible.Columns) = 3) and
    WireActiveMatches(L, Body, ActiveFor(Body, GlobalKey, GlobalColumn)),
    'zero visible body does not erase full catalog or source total');
  EmptyKeys := nil;
  NoRecords := H.Clone;
  Inc(NoRecords.Stamp.Source);
  NoRecords.SourceTotal := 0;
  NoRecords.Validate;
  L := MakeLease(NoRecords, 0, 6, 106, 1006);
  Expected := L;
  Body := BuildPage(NoRecords, EmptyKeys, L, Expected);
  Check((Length(Body.Columns) = 2) and (Length(Body.Rows) = 0) and
    WireActiveMatches(L, Body, ActiveFor(Body, GlobalKey, GlobalColumn)),
    'zero records retain visible column definitions');

  Choices := MakeChoices(H);
  Check((Choices.Total = 5001) and (Length(Choices.Choices) = 512) and
    (Choices.Total <> H.SourceTotal) and (Choices.PageToken = 0) and
    (Choices.ChoiceIndex(Choices.CommittedKeys[0]) < 0) and
    Choices.Choices[0].Checked and (H.Criteria[0].OperatorKind = rhoIn) and
    (Length(H.Criteria[0].Values) = 2) and
    H.Criteria[0].Values[0].Matches(TRuneHeaderScalar.Signed(9)) and
    H.Criteria[0].Values[1].Matches(TRuneHeaderScalar.Signed(512)) and
    Choices.CommittedKeys[0].Matches(TRuneTableKey.Signed(9)) and
    Choices.CommittedKeys[1].Matches(TRuneTableKey.Signed(512)),
    'choice universe independent of body with coherent global checked criterion');
  BadChoices := Choices.Clone;
  Inc(BadChoices.Stamp.Choices);
  Check(RejectChoices(H, BadChoices), 'stale choice incarnation rejected');
  BadChoices := Choices.Clone;
  BadChoices.Complete := True;
  Check(RejectChoices(H, BadChoices), 'partial option page cannot claim complete');
  BadChoices := Choices.Clone;
  BadChoices.Choices[0].Checked := False;
  Check(RejectChoices(H, BadChoices), 'page-local check cannot contradict global selection');
  BadChoices := Choices.Clone;
  SetLength(BadChoices.CommittedKeys, 4097);
  for I := 0 to High(BadChoices.CommittedKeys) do
    BadChoices.CommittedKeys[I] := TRuneTableKey.Signed(I);
  Check(RejectChoices(H, BadChoices), 'existing SDK rejects committed set beyond exact bound')
end;

begin
  try
    Run;
    if Checks <> 33 then raise Exception.Create('unexpected test count');
    Writeln('PASS total ', Checks)
  except
    on E: Exception do
    begin
      Writeln('FAIL ', E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end
end.
