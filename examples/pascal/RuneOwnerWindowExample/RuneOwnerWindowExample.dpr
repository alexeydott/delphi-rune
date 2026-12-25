// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneOwnerWindowExample;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls,
  RuneEmbeddedVcl, RuneControllerVcl, RuneHostController, RuneOwnerWindowController,
  RuneOwnerWindowModel, RuneTableModel, RuneTableCellPresentation;

type
  // The application owns the ordered records. The Rune view holds only a page.
  TPageSource = class(TRuneOwnerWindowProvider)
  private
    FOrder: TRuneWindowOrder;
  public
    constructor Create(AOwner: TComponent); override;
    function Page(const Span: TRuneWindowRange): TRuneTableSnapshot;
    function Accept(const Receipt: TRuneWindowReceipt; const Current: TRuneWindowState): Boolean; override;
    function ReadPage(const Receipt: TRuneWindowReceipt; const Current: TRuneWindowState;
      out Data: TRuneTableSnapshot; out Presentation: TRuneTableCellPresentation): Boolean; override;
  end;

  TWindowForm = class(TForm)
  private
    FDoc: TRuneHostController;
    FSlot: TRuneVclHost;
    FBinding: TRuneVclBinding;
    FSource: TPageSource;
    FWindow: TRuneOwnerWindowController;
    procedure CanClose(Sender: TObject; var Allowed: Boolean);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

constructor TPageSource.Create(AOwner: TComponent);
begin
  inherited;
  FOrder.Total := 513;
  FOrder.Capacity := 16;
  FOrder.Stamp.SourceEpoch := 1;
  FOrder.Stamp.OrderEpoch := 1;
  FOrder.Stamp.ContentRevision := 1;
  FOrder.Stamp.ExtentEpoch := 1;
  FOrder.Profile := rwpIntrinsicOrdinal;
  FOrder.LayoutEpoch := 1;
  FOrder.Sort := TRuneTableSort.None;
  SetLength(FOrder.Columns, 2);
  FOrder.Columns[0] := TRuneTableColumn.Make(TRuneTableKey.Text('title'), 'Title', 180);
  FOrder.Columns[1] := TRuneTableColumn.Make(TRuneTableKey.Text('detail'), 'Detail', 420);
  SetLength(FOrder.Styles, 2);
  FOrder.Styles[0].Size := 13;
  FOrder.Styles[0].Family := rwfRuneSans;
  FOrder.Styles[1] := FOrder.Styles[0];
  FOrder.Styles[1].Wrap := True;
end;

function TPageSource.Page(const Span: TRuneWindowRange): TRuneTableSnapshot;
var I: Integer; Key: Int64;
begin
  if (Span.Start >= FOrder.Total) or (Span.Count = 0) or
    (Span.Count > FOrder.Capacity) or (UInt64(Span.Count) > FOrder.Total - Span.Start) then
    raise EArgumentException.Create('Outside the current source order');
  Result := Default(TRuneTableSnapshot);
  Result.Columns := Copy(FOrder.Columns);
  Result.Sort := FOrder.Sort;
  Result.Selection := TRuneTableSelection.Clear;
  SetLength(Result.Rows, Span.Count);
  for I := 0 to High(Result.Rows) do
  begin
    Key := Int64(Span.Start) + I + 1;
    Result.Rows[I] := TRuneTableRow.Make(TRuneTableKey.Signed(Key),
      ['Item ' + IntToStr(Key mod 4), 'Record ' + IntToStr(Key) + #10 + 'Read-only source detail']);
  end;
end;

function TPageSource.Accept(const Receipt: TRuneWindowReceipt;
  const Current: TRuneWindowState): Boolean;
begin
  // Pure permission check. No query, cursor movement, message pump or action.
  Result := (Receipt.Mode = rwmIntrinsicOrdinal) and
    Receipt.Order.Matches(FOrder.Stamp) and Current.Order.Matches(FOrder.Stamp) and
    Receipt.Page.Matches(Current.Page) and (Current.Total = FOrder.Total) and
    (Current.Capacity = FOrder.Capacity) and (Current.Profile = FOrder.Profile) and
    (Current.LayoutEpoch = FOrder.LayoutEpoch) and (Receipt.Range.Start < FOrder.Total) and
    (Receipt.Range.Count > 0) and (Receipt.Range.Count <= FOrder.Capacity) and
    (UInt64(Receipt.Range.Count) <= FOrder.Total - Receipt.Range.Start);
end;

function TPageSource.ReadPage(const Receipt: TRuneWindowReceipt; const Current: TRuneWindowState;
  out Data: TRuneTableSnapshot; out Presentation: TRuneTableCellPresentation): Boolean;
begin
  Data := Default(TRuneTableSnapshot);
  Presentation := TRuneTableCellPresentation.None;
  Result := Accept(Receipt, Current);
  if Result then Data := Page(Receipt.Range);
end;

constructor TWindowForm.Create(AOwner: TComponent);
var Layout: TFileStream; Span: TRuneWindowRange; Anchor: TRuneWindowAnchor;
begin
  inherited CreateNew(AOwner);
  Caption := 'Owner window - read-only records';
  ClientWidth := 680;
  ClientHeight := 460;
  FDoc := TRuneHostController.Create(nil);
  Layout := TFileStream.Create(ParamStr(1), fmOpenRead or fmShareDenyWrite);
  try FDoc.LoadTree(Layout) finally Layout.Free end;
  FSource := TPageSource.Create(nil);
  Span.Start := 0;
  Span.Count := FSource.FOrder.Capacity;
  Anchor := Default(TRuneWindowAnchor);
  FWindow := TRuneOwnerWindowController.StageNew(FDoc, 'Grid', FSource,
    FSource.Page(Span), FSource.FOrder, Span, Anchor);
  FWindow.SetAllowed(True);
  FSlot := TRuneVclHost.Create(Self);
  FSlot.Parent := Self;
  FSlot.Align := alClient;
  FBinding := BindRuneVcl(FDoc, FSlot);
  OnCloseQuery := CanClose;
end;

procedure TWindowForm.CanClose(Sender: TObject; var Allowed: Boolean);
begin
  // Never destroy a borrowed source or discard an unresolved exact Finish.
  Allowed := (FWindow = nil) or not FWindow.Active;
  if Allowed and (FWindow <> nil) and FWindow.HasFinishDebt then
    Allowed := FWindow.RetryCleanup;
  if Allowed and (FDoc <> nil) then Allowed := not FDoc.CallbackActive;
  if Allowed and (FSlot <> nil) then Allowed := not FSlot.CallbackActive;
end;

destructor TWindowForm.Destroy;
begin
  OnCloseQuery := nil;
  if FWindow <> nil then FWindow.SetAllowed(False);
  if FBinding <> nil then
  begin
    FBinding.Close;
    FreeAndNil(FBinding);
  end;
  FWindow.Free;
  FSource.Free;
  FDoc.Free;
  inherited;
end;

var MainForm: TWindowForm;
begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  if ParamCount <> 1 then raise EArgumentException.Create('Pass the path to Layout.json');
  Application.CreateForm(TWindowForm, MainForm);
  Application.Run;
end.
