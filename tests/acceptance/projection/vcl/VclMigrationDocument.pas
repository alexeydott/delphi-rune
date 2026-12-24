// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit VclMigrationDocument;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, Vcl.Forms, Vcl.StdCtrls, RuneHostController, RuneRibbon;

type
  TMigrationDocument = class(TForm)
    Filename: TEdit;
    CommitName: TButton;
    Feedback: TLabel;
    procedure FilenameKeyPress(Sender: TObject; var Key: Char);
    procedure FilenameChange(Sender: TObject);
    procedure CommitClick(Sender: TObject);
    procedure CheckDirty(Sender: TObject; var CanClose: Boolean);
  private
    FStarted, FProjection, FDirty: Boolean;
    FCommitted: string;
    FController: TRuneHostController;
    procedure Publish;
    procedure ApplyFile(const Trigger: string);
    procedure RibbonCommand(const E: TRuneRibbonEvent);
    procedure BeginEditing(Projected: Boolean; Document: TRuneHostController);
    procedure AddRibbon;
  end;

  // Called by the process entry point on its UI thread, not from an application event.
procedure RunMigrationDocument(const Mode, DirectoryName: string);

implementation

uses System.SysUtils, System.IOUtils, Winapi.Windows, Vcl.Controls,
  RuneProjection, VclToRuneJson, RuneEmbeddedVcl, RuneControllerVcl;
{$R *.dfm}

var
  TracePath: string;

procedure Trace(const S: string);
begin
  TFile.AppendAllText(TracePath, S + sLineBreak, TEncoding.UTF8);
end;

procedure TMigrationDocument.Publish;
begin
  if FDirty then
    Feedback.Caption := 'Pending: ' + Filename.Text
  else
    Feedback.Caption := 'Saved: ' + FCommitted;
  if FProjection then
    FController.SetText('Feedback', Feedback.Caption)
  else if FDirty then
    FController.Ribbon('FileBar').SetLabel('write', 'Write draft')
  else
    FController.Ribbon('FileBar').SetLabel('write', 'Write file');
end;

procedure TMigrationDocument.BeginEditing(Projected: Boolean; Document: TRuneHostController);
begin
  FProjection := Projected;
  FController := Document;
  FCommitted := Filename.Text;
  FStarted := True;
  Publish;
  Trace('ready|' + FCommitted);
end;

procedure TMigrationDocument.FilenameKeyPress(Sender: TObject; var Key: Char);
begin
  if CharInSet(Key, [':', '?']) then
  begin
    Trace('filtered|' + Key);
    Key := #0
  end;
end;

procedure TMigrationDocument.FilenameChange(Sender: TObject);
begin
  if not FStarted then
    Exit;
  FDirty := Filename.Text <> FCommitted;
  Publish;
  Trace('edit|' + Feedback.Caption);
end;

procedure TMigrationDocument.ApplyFile(const Trigger: string);
begin
  FCommitted := Filename.Text;
  FDirty := False;
  Publish;
  Trace('apply|' + Trigger + '|' + Feedback.Caption);
end;

procedure TMigrationDocument.CommitClick(Sender: TObject);
begin
  ApplyFile('vcl');
end;

procedure TMigrationDocument.RibbonCommand(const E: TRuneRibbonEvent);
begin
  if (E.Id = 'write') and (E.Callback = 'WriteCurrent') then
    ApplyFile('ribbon');
end;

procedure TMigrationDocument.CheckDirty(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := not FDirty;
  Trace('close|' + BoolToStr(CanClose, True) + '|sourceVisible=' + BoolToStr(Visible, True) + '|sourceSender=' + BoolToStr(Sender = Self, True));
end;

procedure TMigrationDocument.AddRibbon;
const
  Scene = '{"kind":"form","name":"ToolbarRoot","w":480,"h":132,"fmx_layout":true,' + '"children":[{"kind":"ribbon","name":"FileBar","align":"top","w":480,"h":132}]}';
  Xml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>' + '<tab id="files" label="Files"><group id="pending" label="Changes">' +
    '<button id="write" size="large" imageMso="FileSave" label="Write file" onAction="WriteCurrent"/>' + '</group></tab></tabs></ribbon></customUI>';
var
  Surface: TRuneVclHost;
  Document: TRuneHostController;
begin
  Document := TRuneHostController.Create(Self);
  Document.LoadTree(Scene);
  Document.Ribbon('FileBar').LoadXml(Xml);
  Document.SetRibbonHandler('FileBar', rhAction, RibbonCommand);
  Surface := TRuneVclHost.Create(Self);
  Surface.Parent := Self;
  Surface.Align := alTop;
  Surface.Height := MulDiv(132, CurrentPPI, 96);
  BindRuneVcl(Document, Surface);
  BeginEditing(False, Document);
end;

procedure RunMigrationDocument(const Mode, DirectoryName: string);
var
  Form: TMigrationDocument;
  Doc: TRuneHostController;
begin
  TracePath := TPath.Combine(DirectoryName, 'actions.txt');
  if Mode = '--document-hybrid' then
  begin
    Application.MainFormOnTaskbar := True;
    Application.ShowMainForm := True;
    Application.CreateForm(TMigrationDocument, Form);
    Form.AddRibbon;
    Application.Run;
  end
  else
  begin
    Form := TMigrationDocument.Create(nil);
    try
      Doc := TRuneHostController.Create(nil);
      try
        // Intentionally a different document variant with no mandatory filename filter.
        // Never strip native validation merely to make the original form projectable.
        Form.Filename.OnKeyPress := nil;
        if Mode = '--document-fixed' then
          LoadVclForm(Doc, Form)
        else if Mode = '--document-responsive' then
        begin
          PrepareVclProjectionLayout(Form);
          LoadVclForm(Doc, Form, '', rpmResponsive);
        end
        else
          raise EArgumentException.Create('Unknown document mode: ' + Mode);
        Form.BeginEditing(True, Doc);
        try
          Doc.RunStandalone(Form.Caption, 480, 278)
        finally
          Form.FStarted := False;
          Form.FController := nil
        end;
      finally
        Doc.Free
      end;
    finally
      Form.Free
    end;
  end;
  Trace('normal-exit');
end;

end.
