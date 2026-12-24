// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit ProjectionVclFixture;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, System.Classes;

type
  TProjectionVclForm = class(TForm)
    Body: TPanel;
    Heading: TLabel;
    Draft: TEdit;
    Apply: TButton;
    Included: TCheckBox;
    Details: TLabel;
    HiddenGroup: TPanel;
    HiddenButton: TButton;
    DisabledGroup: TPanel;
    BlockedButton: TButton;
    procedure DraftChange(Sender: TObject);
    procedure ApplyClick(Sender: TObject);
    procedure IncludeClick(Sender: TObject);
    procedure ForbiddenClick(Sender: TObject);
    procedure SourceShow(Sender: TObject);
  private
    procedure Changed;
  public
    /// <summary>Notifies the application once an authored native action changed the document.</summary>
    OnModelChanged: TNotifyEvent;
    Edits, Applies, Toggles, Shows, Forbidden: Integer;
  end;

implementation

{$R *.dfm}

uses System.SysUtils;

procedure TProjectionVclForm.Changed;
begin
  if Assigned(OnModelChanged) then
    OnModelChanged(Self)
end;

procedure TProjectionVclForm.DraftChange(Sender: TObject);
begin
  Inc(Edits);
  Details.Caption := 'Edited: ' + Draft.Text;
  Changed
end;

procedure TProjectionVclForm.ApplyClick(Sender: TObject);
begin
  Inc(Applies);
  Details.Caption := 'Applied: ' + Draft.Text;
  Changed
end;

procedure TProjectionVclForm.IncludeClick(Sender: TObject);
begin
  Inc(Toggles);
  if Included.Checked then
    Details.Caption := 'Included'
  else
    Details.Caption := 'Not included';
  Changed
end;

procedure TProjectionVclForm.ForbiddenClick(Sender: TObject);
begin
  Inc(Forbidden)
end;

procedure TProjectionVclForm.SourceShow(Sender: TObject);
begin
  Inc(Shows)
end;

end.
