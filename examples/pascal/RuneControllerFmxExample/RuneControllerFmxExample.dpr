// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControllerFmxExample;

{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
  System.Classes, System.SysUtils, FMX.Forms, FMX.Types, FMX.Controls, FMX.Edit, FMX.Edit.Win, FMX.StdCtrls,
  RuneEmbeddedFmx, RuneControllerFmx, RuneHostController, RuneRibbon, RuneErrors;

type
  TDocumentForm = class(TForm)
  private
    FDocument: TEdit;
    FRune: TRuneHostController;
    FSlot: TRuneFmxHost;
    FBinding: TRuneFmxBinding;
    FRetry: TButton;
    FSurfaceError: string;
    procedure BindView(Sender: TObject);
    procedure SurfaceError(Sender: TObject; const Detail: string);
    procedure UpdateCaption;
    procedure Edited(Sender: TObject);
    procedure Apply(const Event: TRuneRibbonEvent);
  public
    constructor Create(AOwner: TComponent); override;
  end;

const
  Scene = '{"kind":"form","name":"Shell","w":700,"h":150,"fmx_layout":true,' + '"children":[{"kind":"ribbon","name":"Tools","x":0,"y":0,"w":700,"h":132,"align":"top"}]}';
  Markup = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui">' + '<ribbon><tabs><tab id="home" label="Home"><group id="doc" label="Document">' +
    '<button id="apply" label="Apply" size="large" onAction="Apply"/>' + '</group></tab></tabs></ribbon></customUI>';

constructor TDocumentForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  ClientWidth := 700;
  ClientHeight := 320;
  FSlot := TRuneFmxHost.Create(Self);
  FSlot.Parent := Self;
  FSlot.Align := TAlignLayout.Top;
  FSlot.Height := 150;
  FSlot.OnHostError := SurfaceError; // A later frame can fail after BindRuneFmx returns.
  FRetry := TButton.Create(Self);
  FRetry.Parent := Self;
  FRetry.Align := TAlignLayout.Bottom;
  FRetry.Height := 40;
  FRetry.Visible := False;
  FRetry.Text := 'Retry Rune view';
  FRetry.OnClick := BindView;
  FDocument := TEdit.Create(Self);
  FDocument.ControlType := FMX.Controls.TControlType.Platform;
  FDocument.Parent := Self;
  FDocument.SetBounds(16, 180, 430, 32);
  FDocument.Text := 'Untitled';

  FRune := TRuneHostController.Create(Self);
  FRune.LoadTree(Scene);
  FRune.Ribbon('Tools').LoadXml(Markup);
  FRune.SetRibbonHandler('Tools', rhAction, Apply);
  FDocument.OnChangeTracking := Edited;
  Edited(FDocument);
  BindView(nil);
end;

procedure TDocumentForm.BindView(Sender: TObject);
begin
  // Only from form setup or an explicit toolkit button, never from a Rune callback.
  try
    if FBinding <> nil then
    begin
      FBinding.Close;
      FreeAndNil(FBinding)
    end;
    FSurfaceError := '';
    FRetry.Visible := False;
    UpdateCaption;
    FBinding := BindRuneFmx(FRune, FSlot); // Slot-owned; keep the same document and model.
  except
    on E: ERuneError do
      SurfaceError(Self, E.Message);
  end;
end;

procedure TDocumentForm.SurfaceError(Sender: TObject; const Detail: string);
begin
  FSurfaceError := Detail;
  FRetry.Visible := True;
  UpdateCaption; // The native edit remains available; no automatic retry or modal dialog.
end;

procedure TDocumentForm.UpdateCaption;
begin
  Caption := 'FMX document: ' + FDocument.Text;
  if FSurfaceError <> '' then
    Caption := Caption + ' | Rune view unavailable: ' + FSurfaceError;
end;

procedure TDocumentForm.Edited(Sender: TObject);
begin
  FRune.Ribbon('Tools').SetLabel('apply', 'Apply ' + Copy(FDocument.Text, 1, 18));
  UpdateCaption;
end;

procedure TDocumentForm.Apply(const Event: TRuneRibbonEvent);
begin
  if Event.Callback = 'Apply' then
    FDocument.Text := 'Applied in Rune';
end;

var
  Document: TDocumentForm;

begin
  ConfigureRuneFmxHostCanvas; // Explicit application opt-in, before any FMX initialization.
  Application.Initialize;
  Document := TDocumentForm.Create(nil);
  try
    Application.MainForm := Document;
    Document.Show;
    Application.Run;
  finally
    Document.Free;
  end;

end.
