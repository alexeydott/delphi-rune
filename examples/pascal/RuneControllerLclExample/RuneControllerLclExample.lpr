// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControllerLclExample;
{$mode objfpc}{$H+}{$codepage utf8}

uses cthreads, cwstring, Interfaces, Forms, Classes, SysUtils, Controls, StdCtrls, Math,
  RuneFpcFloatEnv, RuneHostController, RuneControllerLcl, RuneEmbeddedLcl, RuneRibbon;

const
  Tree = '{"name":"Example","kind":"form","w":650,"h":150,"children":[' + '{"name":"Tools","kind":"ribbon","align":"top","x":0,"y":0,"w":650,"h":132}]}';
  Markup = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>' + '<tab id="home" label="Home"><group id="doc" label="Document">' +
    '<button id="apply" label="Apply" size="large" imageMso="FileSave" onAction="ApplyDoc"/>' + '</group></tab></tabs></ribbon></customUI>';

type
  TDocumentForm = class(TForm)
  private
    Controller: TRuneHostController;
    RibbonView: TRuneEmbeddedLclControl;
    Link: TRuneLclBinding;
    TitleEdit: TEdit;
    SurfaceStatus: TMemo;
    procedure SurfaceFailed(Sender: TObject; const Detail: string);
    procedure Apply(const Event: TRuneRibbonEvent);
    procedure UseTitle(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

constructor TDocumentForm.Create(AOwner: TComponent);
var
  B: TButton;
begin
  inherited CreateNew(AOwner, 1);
  Caption := 'Rune Ribbon and Lazarus controls';
  ClientWidth := 650;
  ClientHeight := 274;
  Position := poScreenCenter;
  Controller := TRuneHostController.Create(Self);
  Controller.LoadTree(Tree);
  Controller.Ribbon('Tools').LoadXml(Markup);
  Controller.SetRibbonHandler('Tools', rhAction, @Apply);
  RibbonView := TRuneEmbeddedLclControl.Create(Self);
  RibbonView.Parent := Self;
  RibbonView.SetBounds(0, 0, ClientWidth, 150);
  RibbonView.Anchors := [akLeft, akTop, akRight];
  TitleEdit := TEdit.Create(Self);
  TitleEdit.Parent := Self;
  TitleEdit.SetBounds(12, 170, 325, 30);
  TitleEdit.Text := 'Native document';
  B := TButton.Create(Self);
  B.Parent := Self;
  B.SetBounds(350, 169, 155, 32);
  B.Caption := 'Use native title';
  B.OnClick := @UseTitle;
  SurfaceStatus := TMemo.Create(Self);
  SurfaceStatus.Parent := Self;
  SurfaceStatus.SetBounds(12, 208, ClientWidth - 24, 56);
  SurfaceStatus.Anchors := [akLeft, akTop, akRight];
  SurfaceStatus.ReadOnly := True;
  SurfaceStatus.WordWrap := True;
  SurfaceStatus.Visible := False;
  RibbonView.OnSurfaceError := @SurfaceFailed; // first bind/frame is asynchronous
  Link := BindRuneLcl(Controller, RibbonView);
end;

procedure TDocumentForm.SurfaceFailed(Sender: TObject; const Detail: string);
begin
  Caption := 'Rune Ribbon unavailable';
  SurfaceStatus.Text := 'The embedded Ribbon needs GTK2/X11 and a working Vulkan compositor.' + LineEnding + Detail;
  SurfaceStatus.Visible := True;
end;

procedure TDocumentForm.Apply(const Event: TRuneRibbonEvent);
begin
  if Event.Callback = 'ApplyDoc' then
    TitleEdit.Text := 'Updated by Rune'
end;

procedure TDocumentForm.UseTitle(Sender: TObject);
begin
  Controller.Ribbon('Tools').SetLabel('apply', UTF8Decode(UTF8String(TitleEdit.Text)));
  RibbonView.RequestFrame;
end;

destructor TDocumentForm.Destroy;
begin
  FreeAndNil(Link);
  inherited Destroy
end;

var
  F: TDocumentForm;
  Env: TRuneFpcFloatEnvironment;

begin
  Env := EnterRuneFpcFloatEnvironment;
  try
    Application.Initialize;
    Application.CreateForm(TDocumentForm, F);
    try
      Application.Run
    finally
      FreeAndNil(F)
    end; // detach and destroy the controller before restoring FP state
  finally
    LeaveRuneFpcFloatEnvironment(Env)
  end;

end.
