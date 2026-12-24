// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneHybridVclForm;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  Winapi.Windows, Winapi.Messages, System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls,
  Vcl.StdCtrls, Vcl.ExtCtrls, RuneTheme, RuneEmbeddedVcl, RuneControllerVcl, RuneHybridDemoShared;

type
  /// <summary>One native VCL window: a real Rune Ribbon HWND alongside real VCL controls.</summary>
  THybridVclForm = class(TForm)
  private
    FModel: THybridDemoModel;
    FRibbonPanel: TPanel;
    FSurface: TRuneVclHost;
    FBinding: TRuneVclBinding;
    FTitle: TEdit;
    FNotes: TMemo;
    FCategory: TListBox;
    FIncluded: TCheckBox;
    FIncludeLabel, FStatus: TLabel;
    FNativeApplies: Integer;
    FSyncing, FPaletteKnown, FDark, FThemeQueued: Boolean;
    function Dip(Value: Integer): Integer;
    procedure Shortcut(var Msg: TWMKey; var Handled: Boolean);
    procedure BuildControls;
    procedure ModelChanged(Sender: TObject);
    procedure NativeChange(Sender: TObject);
    procedure MarkClick(Sender: TObject);
    procedure NativeApply(Sender: TObject);
    procedure NativeReset(Sender: TObject);
    procedure RecreateClick(Sender: TObject);
    procedure DeferredClose(Sender: TObject);
    procedure SurfaceError(Sender: TObject; const Reason: string);
    procedure EventError(Sender: TObject; E: Exception);
    procedure UpdatePalette;
    procedure DisplayStatus(const S: string);
    procedure Shown(Sender: TObject);
{$IFDEF AUTOPILOT}
    function GetEvidence: string;
{$ENDIF}
  protected
    procedure WndProc(var Msg: TMessage); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
{$IFDEF AUTOPILOT}
  published
    /// <summary>Read-only diagnostics for an instrumented test build. Does not force a frame or change the document.</summary>
    property SurfaceWitness: string read GetEvidence;
{$ENDIF}
  end;

implementation

uses Vcl.Graphics;

const
  WM_SYNC_PALETTE = WM_APP + $351;

constructor THybridVclForm.Create(AOwner: TComponent);
begin
  inherited CreateScaledNew(AOwner);
  Name := 'HybridVcl';
  Caption := 'delphi-rune | Hybrid VCL';
  ClientWidth := Dip(900);
  ClientHeight := Dip(620);
  Constraints.MinWidth := Dip(650);
  Constraints.MinHeight := Dip(525);
  Position := poScreenCenter;
  Font.Name := 'Segoe UI';
  Font.Size := 10;
  FModel := THybridDemoModel.Create(Self);
  BuildControls;
  FModel.OnChanged := ModelChanged;
  ModelChanged(Self);
  OnShow := Shown;
  OnShortCut := Shortcut;
end;

function THybridVclForm.Dip(Value: Integer): Integer;
begin
  Result := MulDiv(Value, CurrentPPI, 96);
end;

procedure THybridVclForm.Shortcut(var Msg: TWMKey; var Handled: Boolean);
begin
  if (Msg.CharCode = VK_RETURN) and (GetKeyState(VK_CONTROL) < 0) and (GetKeyState(VK_SHIFT) < 0) and (GetKeyState(VK_MENU) >= 0) then
  begin
    Handled := True;
    if (Msg.KeyData and $40000000) = 0 then
      NativeApply(Self);
  end;
end;

procedure THybridVclForm.BuildControls;
  function AddLabel(const Id, S: string; X, Y: Integer): TLabel;
  begin
    Result := TLabel.Create(Self);
    Result.Name := Id;
    Result.Parent := Self;
    Result.Caption := S;
    Result.SetBounds(Dip(X), Dip(Y), Result.Width, Result.Height);
  end;
  procedure AddButton(const Id, S: string; X, W: Integer; Action: TNotifyEvent);
  var
    B: TButton;
  begin
    B := TButton.Create(Self);
    B.Name := Id;
    B.Parent := Self;
    B.Caption := S;
    B.SetBounds(Dip(X), Dip(548), Dip(W), Dip(32));
    B.Anchors := [akLeft, akBottom];
    B.OnClick := Action;
  end;

var
  L: TLabel;
begin
  // A real toolkit ancestor exercises hide/show, clipping and handle recreation
  // even when the embedded HWND and top-level form stay alive.
  FRibbonPanel := TPanel.Create(Self);
  FRibbonPanel.Name := 'RibbonPanel';
  FRibbonPanel.Parent := Self;
  FRibbonPanel.Align := alTop;
  FRibbonPanel.Height := Dip(240);
  FRibbonPanel.Caption := '';
  FRibbonPanel.BevelOuter := bvNone;
  FRibbonPanel.TabStop := False;
  FSurface := TRuneVclHost.Create(Self);
  FSurface.Name := 'RibbonSurface';
  FSurface.Parent := FRibbonPanel;
  FSurface.Align := alClient;
  FSurface.OnCloseRequested := DeferredClose;
  FSurface.OnSurfaceError := SurfaceError;

  L := AddLabel('Heading', 'Native VCL document', 20, 246);
  L.Font.Style := [fsBold];
  L.Font.Size := 15;
  L := AddLabel('TitleLabel', '&Title', 20, 285);
  FTitle := TEdit.Create(Self);
  FTitle.Name := 'TitleEdit';
  FTitle.Parent := Self;
  FTitle.SetBounds(Dip(20), Dip(306), Dip(587), Dip(28));
  FTitle.Anchors := [akLeft, akTop, akRight];
  L.FocusControl := FTitle;
  FTitle.OnChange := NativeChange;

  L := AddLabel('NotesLabel', '&Notes', 20, 347);
  FNotes := TMemo.Create(Self);
  FNotes.Name := 'NotesMemo';
  FNotes.Parent := Self;
  FNotes.SetBounds(Dip(20), Dip(370), Dip(587), Dip(146));
  FNotes.Anchors := [akLeft, akTop, akRight, akBottom];
  FNotes.ScrollBars := ssVertical;
  FNotes.WantTabs := False;
  L.FocusControl := FNotes;
  FNotes.OnChange := NativeChange;

  L := AddLabel('CategoryLabel', '&Category', 630, 285);
  L.Anchors := [akTop, akRight];
  FCategory := TListBox.Create(Self);
  FCategory.Name := 'CategoryList';
  FCategory.Parent := Self;
  FCategory.SetBounds(Dip(630), Dip(306), Dip(250), Dip(110));
  FCategory.Anchors := [akTop, akRight];
  FCategory.Items.Add('Draft');
  FCategory.Items.Add('Review');
  FCategory.Items.Add('Final');
  FCategory.OnClick := NativeChange;
  L.FocusControl := FCategory;

  // Keep the OS-themed native checkbox glyph. An associated VCL label lets the
  // application apply an explicit text color, even under a stock Windows theme.
  FIncluded := TCheckBox.Create(Self);
  FIncluded.Name := 'IncludeCheck';
  FIncluded.Parent := Self;
  FIncluded.Caption := 'Include in report';
  FIncluded.SetBounds(Dip(630), Dip(432), Dip(17), Dip(25));
  FIncluded.Anchors := [akTop, akRight];
  FIncluded.OnClick := NativeChange;
  FIncludeLabel := AddLabel('IncludeLabel', 'Include in &report', 651, 435);
  FIncludeLabel.Anchors := [akTop, akRight];
  FIncludeLabel.FocusControl := FIncluded;
  FIncludeLabel.OnClick := MarkClick;

  AddButton('ApplyButton', 'Apply from VCL', 20, 141, NativeApply);
  AddButton('ResetButton', 'Reset document', 171, 142, NativeReset);
  AddButton('RecreateButton', 'Recreate surface', 323, 152, RecreateClick);

  FStatus := AddLabel('Status', '', 20, 589);
  FStatus.AutoSize := False;
  FStatus.Width := Dip(860);
  FStatus.Height := Dip(22);
  FStatus.Anchors := [akLeft, akRight, akBottom];
  FStatus.EllipsisPosition := epEndEllipsis;
end;

procedure THybridVclForm.Shown(Sender: TObject);
begin
  // OnShow can repeat after hide/show; it must not acquire a second lease.
  if FBinding = nil then
  begin
    FBinding := BindRuneVcl(FModel.Document, FSurface);
    FBinding.WatchErrors(Self, EventError);
  end;
  if not FThemeQueued then
    FThemeQueued := PostMessage(Handle, WM_SYNC_PALETTE, 0, 0);
  ActiveControl := FTitle;
end;

procedure THybridVclForm.DisplayStatus(const S: string);
const
  Names: array [TRuneThemeMode] of string = ('System', 'Light', 'Dark');
begin
  FStatus.Caption := Format('%s  |  Theme: %s  |  Rune events: %d', [S, Names[FModel.Theme], FModel.EventCount]);
end;

procedure THybridVclForm.UpdatePalette;
var
  Dark: Boolean;
  Ink, Paper, Field: TColor;
  I: Integer;
begin
  if (FModel = nil) or (FStatus = nil) then
    Exit;
  Dark := FModel.Document.Theme.Effective = retDark;
  if FPaletteKnown and (Dark = FDark) then
    Exit;
  FPaletteKnown := True;
  FDark := Dark;
  if Dark then
  begin
    Paper := $0028201B;
    Field := $003F342C;
    Ink := $00F3ECE8;
  end
  else
  begin
    Paper := clBtnFace;
    Field := clWindow;
    Ink := clWindowText;
  end;
  Color := Paper;
  for I := 0 to ControlCount - 1 do
    if Controls[I] is TLabel then
      TLabel(Controls[I]).Font.Color := Ink;
  FTitle.Color := Field;
  FTitle.Font.Color := Ink;
  FNotes.Color := Field;
  FNotes.Font.Color := Ink;
  FCategory.Color := Field;
  FCategory.Font.Color := Ink;
end;

procedure THybridVclForm.ModelChanged(Sender: TObject);
begin
  if (FModel = nil) or FSyncing then
    Exit;
  FSyncing := True;
  try
    if FTitle.Text <> FModel.Title then
      FTitle.Text := FModel.Title;
    if FNotes.Text <> FModel.Notes then
      FNotes.Text := FModel.Notes;
    FCategory.ItemIndex := FCategory.Items.IndexOf(FModel.Category);
    FIncluded.Checked := FModel.Included;
    DisplayStatus(FModel.Status);
    UpdatePalette;
    FSurface.RequestFrame;
  finally
    FSyncing := False
  end;
end;

procedure THybridVclForm.NativeChange(Sender: TObject);
begin
  if FSyncing or (FModel = nil) then
    Exit;
  if Sender = FTitle then
    FModel.SetTitle(FTitle.Text)
  else if Sender = FNotes then
    FModel.SetNotes(FNotes.Text)
  else if Sender = FIncluded then
    FModel.SetIncluded(FIncluded.Checked)
  else if (Sender = FCategory) and (FCategory.ItemIndex >= 0) then
    FModel.SetCategory(FCategory.Items[FCategory.ItemIndex]);
end;

procedure THybridVclForm.MarkClick(Sender: TObject);
begin
  FIncluded.SetFocus;
  FIncluded.Checked := not FIncluded.Checked;
end;

procedure THybridVclForm.NativeApply(Sender: TObject);
begin
  Inc(FNativeApplies);
  FModel.ApplyNative;
end;

procedure THybridVclForm.NativeReset(Sender: TObject);
begin
  FModel.ResetNative;
end;

procedure THybridVclForm.RecreateClick(Sender: TObject);
begin
  FSurface.RecreateSurface;
  DisplayStatus('Surface recreated; the Rune session and document were retained');
end;

procedure THybridVclForm.DeferredClose(Sender: TObject);
begin
  PostMessage(Handle, WM_CLOSE, 0, 0);
end;

procedure THybridVclForm.SurfaceError(Sender: TObject; const Reason: string);
begin
  DisplayStatus('Rune surface error: ' + Reason);
end;

procedure THybridVclForm.EventError(Sender: TObject; E: Exception);
begin
  DisplayStatus('Rune event error: ' + E.Message);
end;

procedure THybridVclForm.WndProc(var Msg: TMessage);
begin
  if Msg.Msg = WM_SYNC_PALETTE then
  begin
    FThemeQueued := False;
    if not(csDestroying in ComponentState) then
      UpdatePalette;
    Msg.Result := 0;
    Exit;
  end;
  inherited;
  if (Msg.Msg = WM_SETTINGCHANGE) or (Msg.Msg = WM_THEMECHANGED) then
    if HandleAllocated and not FThemeQueued and not(csDestroying in ComponentState) then
      FThemeQueued := PostMessage(Handle, WM_SYNC_PALETTE, 0, 0);
end;

{$IFDEF AUTOPILOT}

function THybridVclForm.GetEvidence: string;
var
  Id: UInt64;
  Gen: Cardinal;
begin
  Id := 0;
  Gen := 0;
  if FSurface.Session <> nil then
  begin
    Id := FSurface.Session.SessionId;
    Gen := FSurface.Session.Generation;
  end;
  Result := UIntToStr(Id) + '|' + UIntToStr(Gen) + '|' + UIntToStr(FSurface.FrameCalls) + '|' + IntToStr(Ord(FSurface.TimerArmed)) + '|' + IntToStr(FModel.EventCount) + '|' +
    IntToStr(Ord(FModel.Theme)) + '|' + IntToStr(FNativeApplies) + '|' + FModel.Status;
end;
{$ENDIF}

destructor THybridVclForm.Destroy;
begin
  if FModel <> nil then
    FModel.OnChanged := nil;
  FreeAndNil(FBinding);
  FreeAndNil(FModel);
  inherited;
end;

end.