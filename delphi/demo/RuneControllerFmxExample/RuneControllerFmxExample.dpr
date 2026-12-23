program RuneControllerFmxExample;

{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
  System.Classes, System.SysUtils, FMX.Forms, FMX.Types, FMX.Controls, FMX.Edit, FMX.Edit.Win,
  RuneEmbeddedFmx, RuneControllerFmx, RuneHostController, RuneRibbon;

type
  TDocumentForm = class(TForm)
  private
    FDocument: TEdit;
    FRune: TRuneHostController;
    procedure Edited(Sender: TObject);
    procedure Apply(const Event: TRuneRibbonEvent);
  public
    constructor Create(AOwner: TComponent); override;
  end;

const
  Scene = '{"kind":"form","name":"Shell","w":700,"h":150,"fmx_layout":true,'+
    '"children":[{"kind":"ribbon","name":"Tools","x":0,"y":0,"w":700,"h":132,"align":"top"}]}';
  Markup = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui">'+
    '<ribbon><tabs><tab id="home" label="Home"><group id="doc" label="Document">'+
    '<button id="apply" label="Apply" size="large" onAction="Apply"/>'+
    '</group></tab></tabs></ribbon></customUI>';

constructor TDocumentForm.Create(AOwner: TComponent);
var Slot: TRuneFmxHost;
begin
  inherited CreateNew(AOwner);
  ClientWidth := 700;
  ClientHeight := 320;
  Slot := TRuneFmxHost.Create(Self);
  Slot.Parent := Self;
  Slot.Align := TAlignLayout.Top;
  Slot.Height := 150;
  FDocument := TEdit.Create(Self);
  FDocument.ControlType := FMX.Controls.TControlType.Platform;
  FDocument.Parent := Self;
  FDocument.SetBounds(16, 180, 430, 32);
  FDocument.Text := 'Untitled';

  FRune := TRuneHostController.Create(Self);
  FRune.LoadTree(Scene);
  FRune.Ribbon('Tools').LoadXml(Markup);
  FRune.SetRibbonHandler('Tools', rhAction, Apply);
  BindRuneFmx(FRune, Slot); // The slot owns the binding; no message-loop hook is needed.
  FDocument.OnChangeTracking := Edited;
  Edited(FDocument);
end;

procedure TDocumentForm.Edited(Sender: TObject);
begin
  FRune.Ribbon('Tools').SetLabel('apply', 'Apply ' + Copy(FDocument.Text, 1, 18));
  Caption := 'FMX document: ' + FDocument.Text;
end;

procedure TDocumentForm.Apply(const Event: TRuneRibbonEvent);
begin
  if Event.Callback = 'Apply' then
    FDocument.Text := 'Applied in Rune';
end;

var Document: TDocumentForm;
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
