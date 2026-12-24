// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit ResponsiveVclFixture;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls;

type
  TResponsiveBlueprint = class(TForm)
  published
    Roof: TPanel;
    TopMark: TButton;
    SecondRoof: TPanel;
    SecondTopMark: TButton;
    Foot: TPanel;
    BottomMark: TButton;
    Nav: TPanel;
    LeftMark: TButton;
    Tools: TPanel;
    RightMark: TButton;
    MainArea: TPanel;
    Canvas: TPanel;
    StretchEdit: TEdit;
    Anchor00: TButton;
    Anchor01: TButton;
    Anchor02: TButton;
    Anchor10: TButton;
    Anchor11: TButton;
    Anchor12: TButton;
    Anchor20: TButton;
    Anchor21: TButton;
    Anchor22: TButton;
    procedure EditChanged(Sender: TObject);
    procedure SourceShown(Sender: TObject);
  public
    Shows, Edits: Integer;
    OnWitness: TNotifyEvent;
  end;

implementation

{$R *.dfm}

procedure TResponsiveBlueprint.EditChanged(Sender: TObject);
begin
  Inc(Edits);
  if Assigned(OnWitness) then
    OnWitness(Self)
end;

procedure TResponsiveBlueprint.SourceShown(Sender: TObject);
begin
  Inc(Shows)
end;

end.
