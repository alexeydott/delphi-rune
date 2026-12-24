// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneHybridLcl;

{$mode objfpc}{$H+}{$codepage utf8}
{$if not (defined(LINUX) and defined(LCLgtk2))}
{$fatal This demo uses the Lazarus GTK2/X11 widgetset.}
{$endif}

uses
  cthreads, Interfaces, Classes, SysUtils, Types, Forms, Controls, StdCtrls, ExtCtrls,
  Graphics, LazUTF8, RuneControllerLcl, RuneEmbeddedLcl, RuneTheme, RuneHybridDemoShared;

type
  TDemoForm = class(TForm)
  private
    Model: THybridDemoModel;
    Surface: TRuneEmbeddedLclControl;
    Binding: TRuneLclBinding;
    TitleEdit: TEdit;
    NotesEdit: TMemo;
    Categories: TListBox;
    Included: TCheckBox;
    Themes: TComboBox;
    NativeApply, NativeReset, ToggleView, RenewView: TButton;
    Status: TLabel;
    FSyncing, Stopped, PaletteReady: Boolean;
    AppliedTheme: TRuneThemeMode;
    Log: TFileStream;
    LastMetrics: string;
    function Px(Dip: Integer): Integer;
    procedure Trace(const Line: string);
    procedure ReportControls;
    procedure ModelChanged(Sender: TObject);
    procedure RecordFocus(Sender: TObject);
    procedure TitleChanged(Sender: TObject);
    procedure NotesChanged(Sender: TObject);
    procedure CategoryChanged(Sender: TObject);
    procedure IncludedChanged(Sender: TObject);
    procedure ThemeChanged(Sender: TObject);
    procedure PerformAction(Sender: TObject);
    procedure SurfaceUpdated(Sender: TObject);
    procedure SurfaceFailed(Sender: TObject; const Detail: string);
    procedure EventFailed(Sender: TObject; E: Exception);
    procedure SizeChanged(Sender: TObject);
    procedure CloseFromRune(Sender: TObject);
    procedure Palette;
    procedure NewLabel(const S: string; X, Y: Integer);
    function NewButton(const S: string; X, Y, W: Integer): TButton;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

function TDemoForm.Px(Dip: Integer): Integer;
begin
  Result := Round(Dip * Screen.PixelsPerInch / 96.0)
end;

procedure TDemoForm.Trace(const Line: string);
var
  Bytes: RawByteString;
begin
  if Log = nil then
    Exit;
  Bytes := RawByteString(Line + #10);
  Log.WriteBuffer(Bytes[1], Length(Bytes));
end;

procedure TDemoForm.NewLabel(const S: string; X, Y: Integer);
var
  L: TLabel;
begin
  L := TLabel.Create(Self);
  L.Parent := Self;
  L.Left := Px(X);
  L.Top := Px(Y);
  L.Caption := S
end;

function TDemoForm.NewButton(const S: string; X, Y, W: Integer): TButton;
begin
  Result := TButton.Create(Self);
  Result.Parent := Self;
  Result.Caption := S;
  Result.SetBounds(Px(X), Px(Y), Px(W), Px(34));
  Result.OnClick := @PerformAction;
end;

constructor TDemoForm.Create(AOwner: TComponent);
var
  I: Integer;
  P: string;
begin
  inherited CreateNew(AOwner, 1);
  I := 1;
  while I <= ParamCount do
  begin
    P := ParamStr(I);
    if (P = '--trace') and (I < ParamCount) then
    begin
      Inc(I);
      P := ParamStr(I);
      if (P = '') or FileExists(P) then
        raise Exception.Create('Trace requires a new file');
      if Log <> nil then
        raise Exception.Create('Duplicate --trace argument');
      Log := TFileStream.Create(P, fmCreate or fmShareDenyNone)
    end
    else
      raise Exception.Create('Usage: RuneHybridLcl [--trace NEW_FILE]');
    Inc(I)
  end;
  Caption := 'Rune Hybrid - Lazarus GTK2 / X11';
  Position := poScreenCenter;
  ClientWidth := Px(900);
  ClientHeight := Px(620);
  Constraints.MinWidth := Px(590);
  Constraints.MinHeight := Px(580);
  Surface := TRuneEmbeddedLclControl.Create(Self);
  Surface.Parent := Self;
  Surface.Align := alTop;
  Surface.Height := Px(240);
  Surface.OnCloseRequested := @CloseFromRune;
  Surface.OnFrame := @SurfaceUpdated;
  Surface.OnSurfaceError := @SurfaceFailed;
  NewLabel('Document title (native TEdit)', 16, 253);
  TitleEdit := TEdit.Create(Self);
  TitleEdit.Parent := Self;
  TitleEdit.SetBounds(Px(16), Px(278), ClientWidth - Px(268), Px(31));
  TitleEdit.Anchors := [akLeft, akTop, akRight];
  TitleEdit.OnChange := @TitleChanged;
  NewLabel('Notes (native TMemo)', 16, 320);
  NotesEdit := TMemo.Create(Self);
  NotesEdit.Parent := Self;
  NotesEdit.SetBounds(Px(16), Px(346), ClientWidth - Px(268), ClientHeight - Px(465));
  NotesEdit.ScrollBars := ssVertical;
  NotesEdit.Anchors := [akLeft, akTop, akRight, akBottom];
  NotesEdit.OnChange := @NotesChanged;
  Categories := TListBox.Create(Self);
  Categories.Parent := Self;
  Categories.SetBounds(ClientWidth - Px(232), Px(278), Px(214), Px(98));
  Categories.Anchors := [akRight, akTop];
  Categories.Items.Add('Draft');
  Categories.Items.Add('Review');
  Categories.Items.Add('Final');
  Categories.OnSelectionChange := nil;
  Categories.OnClick := @CategoryChanged;
  Included := TCheckBox.Create(Self);
  Included.Parent := Self;
  Included.Caption := 'Include document';
  Included.SetBounds(ClientWidth - Px(232), Px(393), Px(210), Px(30));
  Included.Anchors := [akRight, akTop];
  Included.OnChange := @IncludedChanged;
  Themes := TComboBox.Create(Self);
  Themes.Parent := Self;
  Themes.Style := csDropDownList;
  Themes.SetBounds(ClientWidth - Px(232), Px(445), Px(214), Px(31));
  Themes.Anchors := [akRight, akTop];
  Themes.Items.Add('System');
  Themes.Items.Add('Light');
  Themes.Items.Add('Dark');
  Themes.OnChange := @ThemeChanged;
  NativeApply := NewButton('Apply from LCL', 16, 516, 132);
  NativeReset := NewButton('Reset', 156, 516, 82);
  ToggleView := NewButton('Hide Ribbon', 246, 516, 128);
  RenewView := NewButton('Recreate surface', 382, 516, 155);
  NativeApply.Anchors := [akLeft, akBottom];
  NativeReset.Anchors := NativeApply.Anchors;
  ToggleView.Anchors := NativeApply.Anchors;
  RenewView.Anchors := NativeApply.Anchors;
  Status := TLabel.Create(Self);
  Status.Parent := Self;
  Status.SetBounds(Px(16), ClientHeight - Px(42), ClientWidth - Px(32), Px(32));
  Status.AutoSize := False;
  Status.Anchors := [akLeft, akRight, akBottom];
  // Place the embedded toolbar between the native title and native notes in
  // real toolkit focus order, not in a synthetic test-only traversal.
  TitleEdit.TabOrder := 0;
  Surface.TabOrder := 1;
  NotesEdit.TabOrder := 2;
  TitleEdit.OnEnter := @RecordFocus;
  NotesEdit.OnEnter := @RecordFocus;
  Surface.OnEnter := @RecordFocus;
  Model := THybridDemoModel.Create(Self);
  Model.OnChanged := @ModelChanged;
  ModelChanged(Self);
  Binding := BindRuneLcl(Model.Document, Surface);
  Binding.WatchErrors(Self, @EventFailed);
  OnResize := @SizeChanged;
  Trace('application-ready');
end;

destructor TDemoForm.Destroy;
begin
  Stopped := True;
  if Assigned(Model) then
    Model.OnChanged := nil;
  if Assigned(Surface) then
  begin
    Surface.OnFrame := nil;
    Surface.OnSurfaceError := nil
  end;
  FreeAndNil(Binding);
  FreeAndNil(Model);
  Trace('closed');
  FreeAndNil(Log);
  inherited Destroy;
end;

procedure TDemoForm.ReportControls;
var
  S: string;
  function R(C: TControl): string;
  begin
    Result := Format('%d,%d,%d,%d', [C.Left, C.Top, C.Width, C.Height])
  end;

begin
  if (Log = nil) or (Surface = nil) or not Assigned(Status) then
    Exit;
  S := Format('geometry form=%d,%d ppi=%d slot=%s title=%s memo=%s list=%s checkbox=%s theme=%s apply=%s reset=%s toggle=%s renew=%s',
    [ClientWidth, ClientHeight, Screen.PixelsPerInch, R(Surface), R(TitleEdit), R(NotesEdit), R(Categories), R(Included), R(Themes), R(NativeApply), R(NativeReset), R(ToggleView), R(RenewView)]);
  if S <> LastMetrics then
  begin
    LastMetrics := S;
    Trace(S)
  end;
end;

procedure TDemoForm.SurfaceUpdated(Sender: TObject);
begin
  ReportControls;
  if Assigned(Log) then
    Trace(Format('frame id=%d gen=%d drawn=%d', [Surface.SessionId, Surface.Generation, Surface.DrawnFrames]));
end;

procedure TDemoForm.SurfaceFailed(Sender: TObject; const Detail: string);
begin
  Status.Caption := 'Rune: ' + Detail;
  Trace('error ' + Detail)
end;

procedure TDemoForm.EventFailed(Sender: TObject; E: Exception);
begin
  SurfaceFailed(Sender, E.Message)
end;

procedure TDemoForm.CloseFromRune(Sender: TObject);
begin
  Trace('rune-close-request');
  Close
end;

procedure TDemoForm.SizeChanged(Sender: TObject);
begin
  ReportControls
end;

procedure TDemoForm.Palette;
var
  Bg, Fg, EditBg: TColor;
  I: Integer;
  C: TControl;
begin
  if PaletteReady and (AppliedTheme = Model.Theme) then
    Exit;
  PaletteReady := True;
  AppliedTheme := Model.Theme;
  case Model.Theme of
    rtmDark:
      begin
        Bg := $00231d19;
        Fg := $00eee7df;
        EditBg := $00372d27
      end;
    rtmLight:
      begin
        Bg := $00fff9f4;
        Fg := $00251d16;
        EditBg := clWhite
      end;
  else
    begin
      Bg := clBtnFace;
      Fg := clWindowText;
      EditBg := clWindow
    end;
  end;
  Color := Bg;
  // GTK2 owns button and combo chrome. Do not inherit light-on-dark form text
  // on a native button that still uses the system's light button background.
  for I := 0 to ControlCount - 1 do
  begin
    C := Controls[I];
    if (C is TLabel) or (C is TCheckBox) then
      C.Font.Color := Fg
    else if (C is TButton) or (C is TComboBox) then
      C.Font.Color := clBtnText
  end;
  TitleEdit.Color := EditBg;
  TitleEdit.Font.Color := Fg;
  NotesEdit.Color := EditBg;
  NotesEdit.Font.Color := Fg;
  Categories.Color := EditBg;
  Categories.Font.Color := Fg;
end;

procedure TDemoForm.ModelChanged(Sender: TObject);
begin
  if Stopped or FSyncing then
    Exit;
  FSyncing := True;
  try
    if TitleEdit.Text <> UTF8Encode(Model.Title) then
      TitleEdit.Text := UTF8Encode(Model.Title);
    if NotesEdit.Text <> UTF8Encode(Model.Notes) then
      NotesEdit.Text := UTF8Encode(Model.Notes);
    Categories.ItemIndex := Categories.Items.IndexOf(UTF8Encode(Model.Category));
    Included.Checked := Model.Included;
    Themes.ItemIndex := Ord(Model.Theme);
    Palette;
    Status.Caption := Format('%s | Rune events: %d', [UTF8Encode(Model.Status), Model.EventCount]);
    Trace(Format('model events=%d theme=%d included=%d category=%s status=%s title=%s', [Model.EventCount, Ord(Model.Theme), Ord(Model.Included), UTF8Encode(Model.Category), UTF8Encode(Model.Status),
      UTF8Encode(Model.Title)]));
    Surface.RefreshRune;
  finally
    FSyncing := False
  end
end;

procedure TDemoForm.RecordFocus(Sender: TObject);
begin
  if Sender = Surface then
    Trace('focus rune')
  else if Sender = TitleEdit then
    Trace('focus title')
  else if Sender = NotesEdit then
    Trace('focus notes')
end;

procedure TDemoForm.TitleChanged(Sender: TObject);
begin
  if not FSyncing and Assigned(Model) then
    Model.SetTitle(UTF8Decode(TitleEdit.Text))
end;

procedure TDemoForm.NotesChanged(Sender: TObject);
begin
  if not FSyncing and Assigned(Model) then
    Model.SetNotes(UTF8Decode(NotesEdit.Text))
end;

procedure TDemoForm.CategoryChanged(Sender: TObject);
begin
  if not FSyncing and Assigned(Model) and (Categories.ItemIndex >= 0) then
    Model.SetCategory(UTF8Decode(Categories.Items[Categories.ItemIndex]))
end;

procedure TDemoForm.IncludedChanged(Sender: TObject);
begin
  if not FSyncing and Assigned(Model) then
    Model.SetIncluded(Included.Checked)
end;

procedure TDemoForm.ThemeChanged(Sender: TObject);
begin
  if not FSyncing and Assigned(Model) and (Themes.ItemIndex in [0 .. 2]) then
    Model.SetTheme(TRuneThemeMode(Themes.ItemIndex))
end;

procedure RecreateOwnedControl(C: TWinControl);
begin
  Controls.RecreateWnd(C)
end;

procedure TDemoForm.PerformAction(Sender: TObject);
begin
  if Sender = NativeApply then
    Model.ApplyNative
  else if Sender = NativeReset then
    Model.ResetNative
  else if Sender = ToggleView then
  begin
    Surface.Visible := not Surface.Visible;
    if Surface.Visible then
      ToggleView.Caption := 'Hide Ribbon'
    else
      ToggleView.Caption := 'Show Ribbon';
    Trace('visible ' + IntToStr(Ord(Surface.Visible)))
  end
  else if Sender = RenewView then
  begin
    RecreateOwnedControl(Surface);
    Trace('recreate requested');
  end;
end;

var
  MainForm: TDemoForm;

begin
  Application.Initialize;
  Application.CreateForm(TDemoForm, MainForm);
  Application.Run

end.
