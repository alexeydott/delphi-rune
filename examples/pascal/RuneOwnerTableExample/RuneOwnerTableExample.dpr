// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneOwnerTableExample;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneHostController, RuneTableModel, RuneTableController;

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

constructor TCatalog.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  SetLength(FData.Columns, 2);
  FData.Columns[0] := TRuneTableColumn.Make(TRuneTableKey.Text('title'), 'Title', 300, True);
  FData.Columns[1] := TRuneTableColumn.Make(TRuneTableKey.Text('section'), 'Section', 220);
  SetLength(FData.Rows, 3);
  FData.Rows[0] := TRuneTableRow.Make(TRuneTableKey.Signed(9), ['Notebook', 'Stationery']);
  FData.Rows[1] := TRuneTableRow.Make(TRuneTableKey.Signed(14), ['Notebook', 'Archive']);
  FData.Rows[2] := TRuneTableRow.Make(TRuneTableKey.Unsigned(High(UInt64)), ['Envelope', 'Office']);
  FData.Selection := TRuneTableSelection.Clear;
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

var Catalog: TCatalog;
begin
  try
    Catalog := TCatalog.Create(nil);
    try
      if (ParamCount=1) and (ParamStr(1)='--selftest') then
        Catalog.SelfTest
      else if ParamCount=0 then
        Catalog.Run
      else
        raise Exception.Create('usage: RuneOwnerTableExample [--selftest]')
    finally
      Catalog.Free
    end
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end
end.
