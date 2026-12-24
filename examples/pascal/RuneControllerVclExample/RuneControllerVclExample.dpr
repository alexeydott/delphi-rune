// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControllerVclExample;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses System.Classes, System.SysUtils, Winapi.Windows, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls,
  RuneEmbeddedVcl, RuneControllerVcl, RuneHostController, RuneRibbon, RuneErrors;

type
  TDocumentForm = class(TForm)
  private
    FDocument: TEdit;
    FRune: TRuneHostController;
    FSlot: TRuneVclHost;
    FBinding: TRuneVclBinding;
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
  function Px(V: Integer): Integer;
  begin
    Result := MulDiv(V, CurrentPPI, 96)
  end;

begin
  inherited CreateNew(AOwner);
  ClientWidth := Px(700);
  ClientHeight := Px(320);
  FSlot := TRuneVclHost.Create(Self);
  FSlot.Parent := Self;
  FSlot.Align := alTop;
  FSlot.Height := Px(150);
  FSlot.OnSurfaceError := SurfaceError; // Frames can fail after BindRuneVcl returns.
  FRetry := TButton.Create(Self);
  FRetry.Parent := Self;
  FRetry.Align := alBottom;
  FRetry.Height := Px(40);
  FRetry.Visible := False;
  FRetry.Caption := 'Retry Rune view';
  FRetry.OnClick := BindView;
  FDocument := TEdit.Create(Self);
  FDocument.Parent := Self;
  FDocument.SetBounds(Px(16), Px(180), Px(430), Px(32));
  FDocument.Text := 'Untitled';
  FRune := TRuneHostController.Create(Self);
  FRune.LoadTree(Scene);
  FRune.Ribbon('Tools').LoadXml(Markup);
  FRune.SetRibbonHandler('Tools', rhAction, Apply);
  FDocument.OnChange := Edited;
  Edited(FDocument);
  BindView(nil);
end;

procedure TDocumentForm.BindView(Sender: TObject);
begin
  // Rebind on an explicit toolkit action, not inside a Rune/native surface callback.
  try
    if FBinding <> nil then
    begin
      FBinding.Close;
      FreeAndNil(FBinding)
    end;
    FSurfaceError := '';
    FRetry.Visible := False;
    UpdateCaption;
    FBinding := BindRuneVcl(FRune, FSlot); // Slot owns the binding. Keep the existing document.
  except
    on E: ERuneError do
      SurfaceError(Self, E.Message);
  end;
end;

procedure TDocumentForm.SurfaceError(Sender: TObject; const Detail: string);
begin
  FSurfaceError := Detail;
  FRetry.Visible := True;
  UpdateCaption;
end;

procedure TDocumentForm.UpdateCaption;
begin
  Caption := 'VCL document: ' + FDocument.Text;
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
    FDocument.Text := 'Applied in Rune'
end;

var
  Document: TDocumentForm;

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TDocumentForm, Document);
  Application.Run;

end.
