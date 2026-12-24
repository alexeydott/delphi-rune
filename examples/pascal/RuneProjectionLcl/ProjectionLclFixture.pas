// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit ProjectionLclFixture;
{$mode objfpc}{$H+}{$codepage utf8}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses Classes, Forms, Controls, ExtCtrls, StdCtrls;

type
  TProjectionLclForm = class(TForm)
    Body, HiddenGroup, DisabledGroup: TPanel;
    Heading, Details: TLabel;
    Draft: TEdit;
    Apply, HiddenButton, BlockedButton: TButton;
    Included: TCheckBox;
    procedure DraftChange(Sender: TObject);
    procedure ApplyClick(Sender: TObject);
    procedure IncludeChange(Sender: TObject);
    procedure SourceShow(Sender: TObject);
    procedure ForbiddenClick(Sender: TObject);
  public
    OnDocumentChanged: TNotifyEvent;
    Edits, Applies, Toggles, Shows, Forbidden: Integer;
  end;

implementation

{$R *.lfm}

procedure TProjectionLclForm.DraftChange(Sender: TObject);
begin
  Inc(Edits);
  if Details <> nil then
    Details.Caption := 'Edited: ' + Draft.Text;
  if Assigned(OnDocumentChanged) then
    OnDocumentChanged(Self)
end;

procedure TProjectionLclForm.ApplyClick(Sender: TObject);
begin
  Inc(Applies);
  Details.Caption := 'Applied: ' + Draft.Text;
  if Assigned(OnDocumentChanged) then
    OnDocumentChanged(Self)
end;

procedure TProjectionLclForm.IncludeChange(Sender: TObject);
begin
  Inc(Toggles);
  if Included.Checked then
    Details.Caption := 'Included'
  else
    Details.Caption := 'Not included';
  if Assigned(OnDocumentChanged) then
    OnDocumentChanged(Self)
end;

procedure TProjectionLclForm.SourceShow(Sender: TObject);
begin
  Inc(Shows)
end;

procedure TProjectionLclForm.ForbiddenClick(Sender: TObject);
begin
  Inc(Forbidden)
end;

end.
