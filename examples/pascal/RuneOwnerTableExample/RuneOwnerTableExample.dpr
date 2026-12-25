// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneOwnerTableExample;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneHostController, RuneTableModel, RuneTableController, RuneViewModel, RuneBindings, RuneBindingJson;

const
  Layout = '{"kind":"form","name":"Window","w":680,"h":420,"fmx_layout":true,"children":[' +
    '{"kind":"table","name":"Catalog","align":"client","w":680,"h":420,"data_nav":{"empty_view":true}}]}';

type
  TCatalog = class(TComponent)
  private
    FDoc: TRuneHostController;
    FTable: TRuneTableController;
    FData: TRuneTableSnapshot;
    procedure Propose(const P: TRuneTableProposal; const Current: TRuneTableState;
      var Reply: TRuneTableReply);
    procedure HostEvent(Sender: TObject; const Event: TRuneHostEvent);
  public
    constructor Create(AOwner: TComponent); override;
    procedure Run;
    procedure SelfTest;
  end;

function CatalogData: TRuneTableSnapshot;
begin
  Result := Default(TRuneTableSnapshot);
  SetLength(Result.Columns, 2);
  Result.Columns[0] := TRuneTableColumn.Make(TRuneTableKey.Text('title'), 'Title', 300, True);
  Result.Columns[1] := TRuneTableColumn.Make(TRuneTableKey.Text('section'), 'Section', 220);
  SetLength(Result.Rows, 3);
  Result.Rows[0] := TRuneTableRow.Make(TRuneTableKey.Signed(9), ['Notebook', 'Stationery']);
  Result.Rows[1] := TRuneTableRow.Make(TRuneTableKey.Signed(14), ['Notebook', 'Archive']);
  Result.Rows[2] := TRuneTableRow.Make(TRuneTableKey.Unsigned(High(UInt64)), ['Envelope', 'Office']);
  Result.Selection := TRuneTableSelection.Clear;
end;

constructor TCatalog.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FData := CatalogData;
  FDoc := TRuneHostController.Create(Self);
  FDoc.LoadTree(Layout);
  FTable := TRuneTableController.Create(Self);
  FTable.Attach(FDoc, 'Catalog', Self, Propose);
  FDoc.OnControlEvent := HostEvent;
  FTable.Install(FData)
end;

procedure TCatalog.Propose(const P: TRuneTableProposal; const Current: TRuneTableState;
  var Reply: TRuneTableReply);
var S: TRuneTableSnapshot;
  Row: TRuneTableRow;
  R, C, I, J: Integer;
begin
  // The source lives in Pascal. Duplicate labels do not identify records.
  // No implicit dataset navigation or sort occurs in the native widget.
  S := FData.Clone;
  case P.Kind of
    rtpSelect:
      begin
        if S.RowIndex(P.Key) < 0 then Exit;
        S.Selection := TRuneTableSelection.Select(P.Key)
      end;
    rtpSort:
      begin
        C := S.ColumnIndex(P.Key);
        if C < 0 then Exit;
        // A tiny in-memory example: stable insertion sort in the owner.
        for I := 1 to High(S.Rows) do
        begin
          Row := S.Rows[I];
          J := I;
          while J > 0 do
          begin
            if P.Descending then
            begin
              if S.Rows[J-1].Cells[C] >= Row.Cells[C] then Break
            end
            else if S.Rows[J-1].Cells[C] <= Row.Cells[C] then Break;
            S.Rows[J] := S.Rows[J-1];
            Dec(J)
          end;
          S.Rows[J] := Row
        end;
        S.Sort := TRuneTableSort.ByColumn(P.Key, P.Descending)
      end;
    rtpColumns:
      begin
        for I := 0 to High(P.Widths) do
        begin
          C := S.ColumnIndex(P.Widths[I].Key);
          if C < 0 then Exit;
          S.Columns[C].Width := P.Widths[I].Width
        end
      end;
    rtpEdit:
      begin
        R := S.RowIndex(P.RowKey);
        C := S.ColumnIndex(P.ColumnKey);
        if (R < 0) or (C < 0) or not S.Columns[C].Editable or
          (S.Rows[R].Cells[C] <> P.PreviousValue) or (Trim(P.Value) = '') then Exit;
        S.Rows[R].Cells[C] := P.Value
      end
  end;
  // This demo's authoritative source is only an in-memory record. For a real
  // database, perform its explicit validated transaction here and mark success
  // before obtaining the replacement snapshot. Do not retry a committed gesture.
  FData := S;
  Reply.MarkSourceCommitted;
  Reply.PublishSnapshot(FData)
end;

procedure TCatalog.HostEvent(Sender: TObject; const Event: TRuneHostEvent);
begin
  if FTable.HandleEvent(Event) = rpdUnclaimed then
  begin
    // Other document events, if any, belong to their existing owner.
  end
end;

procedure TCatalog.Run;
begin
  FDoc.RunStandalone('Source-owned catalog', 680, 420)
end;

procedure TCatalog.SelfTest;
var Current, After: TRuneTableState;
  E: TRuneHostEvent;
  S: TRuneTableSnapshot;
  V: TRuneTableVersion;
  procedure Need(OK: Boolean; const Msg: string);
  begin
    if not OK then raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF})
  end;
begin
  Current := FTable.ReadState;
  Need((Length(Current.Snapshot.Rows)=3) and
    Current.Snapshot.Rows[2].Key.Matches(TRuneTableKey.Unsigned(High(UInt64))),
    'native source snapshot and exact UInt64 key');
  // A synthetic decoded packet exercises the same typed callback as the GUI.
  E := Default(TRuneHostEvent);
  E.ControlId := 'Catalog';
  E.Kind := 'table_proposal';
  E.Payload := '{"version":{"generation":'+string(UIntToStr(Current.Version.Generation))+
    ',"revision":'+string(UIntToStr(Current.Version.Revision))+'},"scope":'+
    string(UIntToStr(Current.Scope))+',"action":{"op":"select","key":"u:18446744073709551615"}}';
  Need(FTable.HandleEvent(E)=rpdHandled,'owner selection proposal');
  After:=FTable.ReadState;
  Need((After.Version.Revision=Current.Version.Revision+1) and
    After.Snapshot.Selection.Key.Matches(TRuneTableKey.Unsigned(High(UInt64))),
    'selection published at a new exact version');
  Need(FTable.HandleEvent(E)=rpdRejected,'stale rendered packet is inert');
  S:=FData.Clone;
  S.Rows[0].Cells[1]:='Updated source';
  V:=FTable.ReplaceAt(After.Version,S);
  FData:=S;
  Current:=FTable.ReadState;
  Need(V.Matches(Current.Version) and
    (Current.Snapshot.Rows[0].Cells[1]='Updated source'),'explicit source-driven replacement');
  Writeln('PASS owner catalog selftest')
end;

// Separate first-use business workflow over exactly the same disposable catalog.
// The view model owns filtering and draft state; the controller owns only the
// table view. Search, reorder, select and edit never commit the source.
const
  WorkflowLayout = '{"kind":"form","name":"Root","w":680,"h":420,"children":['+
    '{"kind":"edit","name":"Query","x":12,"y":10,"w":270,"h":34},'+
    '{"kind":"button","name":"Search","text":"Search","x":294,"y":10,"w":110,"h":34},'+
    '{"kind":"button","name":"Reorder","text":"Reverse order","x":416,"y":10,"w":240,"h":34},'+
    '{"kind":"table","name":"Catalog","x":12,"y":54,"w":644,"h":300,"data_nav":{"empty_view":true}},'+
    '{"kind":"button","name":"Cancel","text":"Cancel draft","x":12,"y":366,"w":145,"h":34},'+
    '{"kind":"button","name":"VetoSelection","text":"Veto next selection","x":168,"y":366,"w":155,"h":34},'+
    '{"kind":"button","name":"VetoSave","text":"Veto next save","x":334,"y":366,"w":155,"h":34},'+
    '{"kind":"button","name":"Save","text":"Save selected draft","x":500,"y":366,"w":156,"h":34}]}';

type
  TCatalogWorkflow = class(TRuneViewModel)
  private
    FDoc: TRuneHostController;
    FTable: TRuneTableController;
    FSource, FPage: TRuneTableSnapshot;
    FQuery, FAppliedQuery, FOriginalTitle: UnicodeString;
    FReverse, FDirty, FVetoSelection, FVetoSave: Boolean;
    FCommits, FProposalCalls, FSaveRequests: Integer;
    FLastCommittedKey: TRuneTableKey;
    procedure SetQuery(const Value: UnicodeString);
    function FilteredPage: TRuneTableSnapshot;
    procedure RefreshPage;
    procedure Search(Sender: TObject);
    procedure Reorder(Sender: TObject);
    procedure Cancel(Sender: TObject);
    procedure VetoSelection(Sender: TObject);
    procedure VetoSave(Sender: TObject);
    procedure Save(Sender: TObject);
    procedure Propose(const P: TRuneTableProposal; const Current: TRuneTableState;
      var Reply: TRuneTableReply);
    procedure HostEvent(Sender: TObject; const Event: TRuneHostEvent);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Run;
    procedure SelfTestBusiness;
  published
    property Query: UnicodeString read FQuery write SetQuery;
  end;

constructor TCatalogWorkflow.Create(AOwner: TComponent);
var B: TRuneBindings;
begin
  inherited Create(AOwner);
  FSource := CatalogData;
  FDoc := TRuneHostController.Create(Self);
  B := TRuneBindings.Create(nil);
  try
    B.EditText('Query', 'Query');
    B.Command('Search', Search);
    B.Command('Reorder', Reorder);
    B.Command('Cancel', Cancel);
    B.Command('VetoSelection', VetoSelection);
    B.Command('VetoSave', VetoSave);
    B.Command('Save', Save);
    B.LoadBoundTree(FDoc, Self, WorkflowLayout);
  finally B.Free end;
  FTable := TRuneTableController.Create(Self);
  FTable.Attach(FDoc, 'Catalog', Self, Propose);
  FDoc.OnControlEvent := HostEvent;
  FPage := FilteredPage;
  FTable.Install(FPage);
end;

destructor TCatalogWorkflow.Destroy;
begin
  if FDoc <> nil then FDoc.OnControlEvent := nil;
  FreeAndNil(FTable);
  FreeAndNil(FDoc);
  inherited;
end;

procedure TCatalogWorkflow.SetQuery(const Value: UnicodeString);
begin
  SetField(FQuery, Value, 'Query');
end;

function TCatalogWorkflow.FilteredPage: TRuneTableSnapshot;
var SourceCopy: TRuneTableSnapshot; I, Index, N: Integer; Row: TRuneTableRow;
begin
  SourceCopy := FSource.Clone;
  Result := Default(TRuneTableSnapshot);
  Result.Columns := SourceCopy.Columns;
  Result.Selection := TRuneTableSelection.Clear;
  for I := 0 to High(SourceCopy.Rows) do
  begin
    Index := I;
    if FReverse then Index := High(SourceCopy.Rows) - I;
    Row := SourceCopy.Rows[Index];
    if (FAppliedQuery <> '') and (Pos(LowerCase(FAppliedQuery), LowerCase(Row.Cells[0])) = 0) then Continue;
    N := Length(Result.Rows);
    SetLength(Result.Rows, N + 1);
    Result.Rows[N] := Row;
  end;
  // Preserve existing *key*, not position or duplicate display caption.
  if (FPage.Selection.Kind = rtsKey) and (Result.RowIndex(FPage.Selection.Key) >= 0) then
    Result.Selection := TRuneTableSelection.Select(FPage.Selection.Key);
end;

procedure TCatalogWorkflow.RefreshPage;
var Current: TRuneTableState; Page: TRuneTableSnapshot;
begin
  Current := FTable.ReadState;
  Page := FilteredPage;
  FTable.ReplaceAt(Current.Version, Page);
  FPage := Page;
end;

procedure TCatalogWorkflow.Search(Sender: TObject);
begin
  if FDirty then Exit; // finish/cancel the current draft first
  FAppliedQuery := Trim(FQuery);
  RefreshPage;
end;

procedure TCatalogWorkflow.Reorder(Sender: TObject);
begin
  if FDirty then Exit;
  FReverse := not FReverse;
  RefreshPage;
end;

procedure TCatalogWorkflow.Cancel(Sender: TObject);
begin
  FDirty := False;
  FOriginalTitle := '';
  RefreshPage;
end;

procedure TCatalogWorkflow.VetoSelection(Sender: TObject);
begin
  FVetoSelection := True;
end;

procedure TCatalogWorkflow.VetoSave(Sender: TObject);
begin
  FVetoSave := True;
end;

procedure TCatalogWorkflow.Save(Sender: TObject);
var Current: TRuneTableState; Key: TRuneTableKey; SourceIndex, DraftIndex, ViewIndex: Integer;
    Title: UnicodeString;
begin
  Inc(FSaveRequests);
  if not FDirty or (FPage.Selection.Kind <> rtsKey) then Exit;
  if FVetoSave then
  begin
    FVetoSave := False;
    Exit; // original owner validation opposes the transaction, no source effect
  end;
  Key := FPage.Selection.Key;
  Current := FTable.ReadState;
  SourceIndex := FSource.RowIndex(Key);
  DraftIndex := FPage.RowIndex(Key);
  ViewIndex := Current.Snapshot.RowIndex(Key);
  if (SourceIndex < 0) or (DraftIndex < 0) or (ViewIndex < 0) or
    (Current.Snapshot.Selection.Kind <> rtsKey) or
    not Current.Snapshot.Selection.Key.Matches(Key) then Exit;
  Title := FPage.Rows[DraftIndex].Cells[0];
  if (Trim(Title) = '') or (FSource.Rows[SourceIndex].Cells[0] <> FOriginalTitle) or
    (Current.Snapshot.Rows[ViewIndex].Cells[0] <> Title) then Exit;
  // The only irreversible business operation in this example: write the
  // selected exact source occurrence once. Real applications substitute their
  // validated repository transaction here. A view update cannot repeat it.
  FSource.Rows[SourceIndex].Cells[0] := Title;
  FLastCommittedKey := Key;
  Inc(FCommits);
  FDirty := False;
  FOriginalTitle := '';
  RefreshPage;
end;

procedure TCatalogWorkflow.Propose(const P: TRuneTableProposal; const Current: TRuneTableState;
  var Reply: TRuneTableReply);
var Page: TRuneTableSnapshot; R, C, SourceIndex, ViewIndex: Integer;
begin
  Inc(FProposalCalls);
  Page := FPage.Clone;
  case P.Kind of
    rtpSelect:
      begin
        if FVetoSelection then
        begin
          FVetoSelection := False;
          Exit;
        end;
        if (Page.RowIndex(P.Key) < 0) or
          (FDirty and ((Page.Selection.Kind <> rtsKey) or not P.Key.Matches(Page.Selection.Key))) then Exit;
        Page.Selection := TRuneTableSelection.Select(P.Key);
      end;
    rtpEdit:
      begin
        if (Page.Selection.Kind <> rtsKey) or not Page.Selection.Key.Matches(P.RowKey) then Exit;
        R := Page.RowIndex(P.RowKey);
        C := Page.ColumnIndex(P.ColumnKey);
        SourceIndex := FSource.RowIndex(P.RowKey);
        ViewIndex := Current.Snapshot.RowIndex(P.RowKey);
        if (R < 0) or (C <> 0) or (SourceIndex < 0) or (ViewIndex < 0) or
          (Page.Rows[R].Cells[0] <> P.PreviousValue) or
          (Current.Snapshot.Rows[ViewIndex].Cells[0] <> P.PreviousValue) or (Trim(P.Value) = '') then Exit;
        if not FDirty then FOriginalTitle := FSource.Rows[SourceIndex].Cells[0];
        Page.Rows[R].Cells[0] := P.Value;
        FDirty := P.Value <> FOriginalTitle;
        if not FDirty then FOriginalTitle := '';
      end;
  else
    Exit;
  end;
  // This is a reversible local draft, not an irreversible business commit.
  // The typed table controller publishes a detached view at the proposal CAS.
  FPage := Page;
  Reply.PublishSnapshot(FPage);
end;

procedure TCatalogWorkflow.HostEvent(Sender: TObject; const Event: TRuneHostEvent);
begin
  FTable.HandleEvent(Event); // only an exact Catalog proposal is claimed
end;

procedure TCatalogWorkflow.Run;
begin
  FDoc.RunStandalone('Catalog - search, choose, draft, save', 680, 420);
end;

procedure TCatalogWorkflow.SelfTestBusiness;
var S, BeforeReorder: TRuneTableState; Calls: Integer; E: TRuneHostEvent;
  Intended, Other: TRuneTableKey;
  procedure Need(OK: Boolean; const Msg: string);
  begin
    if not OK then raise Exception.Create({$IFDEF FPC}UTF8Encode(Msg){$ELSE}Msg{$ENDIF})
  end;
  // Test-only decoded packet, same existing public catalog fixture approach.
  // No OS/GUI/focused input or fabricated raw authority is claimed.
  function Proposal(const Current: TRuneTableState; const Action: string): TRuneHostEvent;
  begin
    Result := Default(TRuneHostEvent);
    Result.ControlId := 'Catalog';
    Result.Kind := 'table_proposal';
    Result.Payload := '{"version":{"generation":' + string(UIntToStr(Current.Version.Generation)) +
      ',"revision":' + string(UIntToStr(Current.Version.Revision)) + '},"scope":' +
      string(UIntToStr(Current.Scope)) + ',"action":' + Action + '}';
  end;
  function SelectPacket(const Current: TRuneTableState; const Key: TRuneTableKey): TRuneHostEvent;
  begin
    Result := Proposal(Current, '{"op":"select","key":' + RuneBindingQuote(Key.Wire) + '}');
  end;
  function EditPacket(const Current: TRuneTableState; const Key: TRuneTableKey;
    const NewTitle: string): TRuneHostEvent;
  var I: Integer;
  begin
    I := Current.Snapshot.RowIndex(Key);
    Need(I >= 0, 'test edit key current');
    Result := Proposal(Current, '{"op":"edit_cells","edits":[{"row":' + RuneBindingQuote(Key.Wire) +
      ',"column":' + RuneBindingQuote(Current.Snapshot.Columns[0].Key.Wire) +
      ',"previous":' + RuneBindingQuote(Current.Snapshot.Rows[I].Cells[0]) +
      ',"value":' + RuneBindingQuote(NewTitle) + '}]}');
  end;
  function SourceTitle(const Key: TRuneTableKey): string;
  var I: Integer;
  begin
    I := FSource.RowIndex(Key);
    Need(I >= 0, 'source occurrence exists');
    Result := FSource.Rows[I].Cells[0];
  end;
begin
  Intended := TRuneTableKey.Signed(14);
  Other := TRuneTableKey.Signed(9);
  Query := 'Notebook'; // typed VM input, not a fabricated key event
  FDoc.Press('Search'); // real native button event -> bound typed Search
  BeforeReorder := FTable.ReadState;
  Need((Length(BeforeReorder.Snapshot.Rows) = 2) and
    BeforeReorder.Snapshot.Rows[0].Key.Matches(Other) and
    BeforeReorder.Snapshot.Rows[1].Key.Matches(Intended) and
    (BeforeReorder.Snapshot.Rows[0].Cells[0] = BeforeReorder.Snapshot.Rows[1].Cells[0]) and
    (FCommits = 0), 'search returns exact duplicate-caption source rows without commit');
  E := SelectPacket(BeforeReorder, Other);
  FDoc.Press('Reorder');
  S := FTable.ReadState;
  Need((Length(S.Snapshot.Rows) = 2) and S.Snapshot.Rows[0].Key.Matches(Intended) and
    S.Snapshot.Rows[1].Key.Matches(Other) and not S.Version.Matches(BeforeReorder.Version),
    'reorder changes exact visible positions and revision');
  Calls := FProposalCalls;
  Need((FTable.HandleEvent(E) = rpdRejected) and (FProposalCalls = Calls),
    'stale decoded pre-reorder occurrence does not invoke owner');
  FDoc.Press('VetoSelection');
  Need(FTable.HandleEvent(SelectPacket(S, Other)) = rpdRejected, 'owner veto rejects selection');
  S := FTable.ReadState;
  Need((S.Snapshot.Selection.Kind = rtsClear) and (FCommits = 0),
    'veto does not select or commit');
  Need(FTable.HandleEvent(SelectPacket(S, Intended)) = rpdHandled, 'fresh intended key selected');
  S := FTable.ReadState;
  Need((S.Snapshot.Selection.Kind = rtsKey) and S.Snapshot.Selection.Key.Matches(Intended),
    'duplicate display label never selects the other occurrence');
  Need(FTable.HandleEvent(EditPacket(S, Intended, 'Notebook draft')) = rpdHandled,
    'owner accepts reversible draft');
  S := FTable.ReadState;
  Need(FDirty and (S.Snapshot.Rows[S.Snapshot.RowIndex(Intended)].Cells[0] = 'Notebook draft') and
    (SourceTitle(Intended) = 'Notebook') and (FCommits = 0), 'draft view differs from unchanged source');
  FDoc.Press('Cancel');
  S := FTable.ReadState;
  Need(not FDirty and (FCommits = 0) and S.Snapshot.Selection.Key.Matches(Intended) and
    (S.Snapshot.Rows[S.Snapshot.RowIndex(Intended)].Cells[0] = 'Notebook') and
    (SourceTitle(Intended) = 'Notebook') and (SourceTitle(Other) = 'Notebook'),
    'cancel restores selected draft without source commit');
  E := EditPacket(S, Intended, 'Notebook saved');
  Need(FTable.HandleEvent(E) = rpdHandled, 'fresh draft for explicit save');
  FDoc.Press('VetoSave');
  FDoc.Press('Save');
  Need((FSaveRequests = 1) and (FCommits = 0) and FDirty and
    (SourceTitle(Intended) = 'Notebook'), 'save veto leaves source unchanged and draft intact');
  FDoc.Press('Save');
  S := FTable.ReadState;
  Need((FSaveRequests = 2) and (FCommits = 1) and not FDirty and
    FLastCommittedKey.Matches(Intended) and (SourceTitle(Intended) = 'Notebook saved') and
    (SourceTitle(Other) = 'Notebook') and S.Snapshot.Selection.Key.Matches(Intended) and
    (S.Snapshot.Rows[S.Snapshot.RowIndex(Intended)].Cells[0] = 'Notebook saved'),
    'explicit validated save commits only intended source occurrence and publishes readback');
  FDoc.Press('Save');
  Need((FSaveRequests = 3) and (FCommits = 1), 'repeat save has no additional business effect');
  Calls := FProposalCalls;
  Need((FTable.HandleEvent(E) = rpdRejected) and (FProposalCalls = Calls) and (FCommits = 1),
    'retired draft packet cannot replay business');
  Writeln('PASS owner catalog business: duplicate keys, search/reorder, veto/cancel zero commits, explicit save one');
end;

var Catalog: TCatalog; Workflow: TCatalogWorkflow;
begin
  try
    if (ParamCount = 1) and ((ParamStr(1) = '--workflow') or (ParamStr(1) = '--business-selftest')) then
    begin
      Workflow := TCatalogWorkflow.Create(nil);
      try
        if ParamStr(1) = '--business-selftest' then Workflow.SelfTestBusiness
        else Workflow.Run;
      finally Workflow.Free end;
    end
    else
    begin
      Catalog := TCatalog.Create(nil);
      try
        if (ParamCount=1) and (ParamStr(1)='--selftest') then Catalog.SelfTest
        else if ParamCount=0 then Catalog.Run
        else raise Exception.Create('usage: RuneOwnerTableExample [--selftest | --workflow | --business-selftest]');
      finally Catalog.Free end;
    end
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end
end.
