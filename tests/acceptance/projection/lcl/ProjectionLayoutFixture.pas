// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit ProjectionLayoutFixture;
{$mode objfpc}{$H+}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses Classes, Controls, Forms, StdCtrls, ExtCtrls;

type
  TProjectedLclLayout = class(TForm)
    TopBand, BottomBand, LeftBand, RightBand, Body, Header, EditorClient: TPanel;
    North, South, West, East, FixedNW, MoveNE, StretchV, StretchBoth, MoveSW, MoveSE: TButton;
    StretchEdit: TEdit;
    procedure FieldChange(Sender: TObject);
    procedure MarkerClick(Sender: TObject);
  public
    OnSnapshot: TNotifyEvent;
    Last: string;
    Presses, Edits: Integer;
  end;

implementation

{$R *.lfm}

procedure TProjectedLclLayout.FieldChange(Sender: TObject);
begin
  Inc(Edits);
  if Assigned(OnSnapshot) then
    OnSnapshot(Self)
end;

procedure TProjectedLclLayout.MarkerClick(Sender: TObject);
begin
  Last := TControl(Sender).Name;
  Inc(Presses);
  if Assigned(OnSnapshot) then
    OnSnapshot(Self)
end;

end.
