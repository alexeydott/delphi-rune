// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneFieldLabChecks;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneBridge, RuneRibbon, RuneFieldLab;

/// <summary>Run the installed Atlas worksheet's own quiet preflight on an already loaded real host.
/// Does not open a window or synthesize human input. A native GUI test remains necessary.</summary>
procedure VerifyFieldLab(Host: PRuneHost; Ribbon: TRuneRibbon; Lab: TFieldLabFrame);

implementation

uses System.SysUtils, RuneControls, RuneErrors;

procedure VerifyFieldLab(Host: PRuneHost; Ribbon: TRuneRibbon; Lab: TFieldLabFrame);
const
  Ids: array [TRuneControlKind] of string = ('labLink', 'labBadge', 'labDivider', 'labCard', 'labAccordion', 'labSegment', 'labSpinner', 'labLoader', 'labSkeleton', 'labCircle', 'labRange', 'labTime',
    'labDateTime', 'labHover', 'labDrawer', 'labSheet');
var
  K: TRuneControlKind;
  W: TRuneControlState;
  Generation, Callbacks: UInt64;
  I: Integer;
  procedure Require(Value: Boolean; const Detail: string);
  begin
    if not Value then
      raise ERuneProtocolError.Create('Expedition selftest: ' + Detail);
  end;
  function At(const Name: string): TRuneControlSpec;
  begin
    Result := TRuneControl.ReadState(Host, Name).Widget
  end;
  procedure Ready(Busy: Boolean; Progress: Double; const LabelText: string);
  begin
    Require(At('labSpinner').Running = Busy, 'spinner');
    Require(At('labLoader').Running = Busy, 'loader');
    Require(At('labSkeleton').Running = Busy, 'skeleton');
    Require(At('labCircle').Progress = Progress, 'progress');
    Require(At('labBadge').LabelText = LabelText, 'badge');
  end;

begin
  Generation := 0;
  Callbacks := Lab.Gestures;
  for K := Low(K) to High(K) do
  begin
    W := TRuneControl.ReadState(Host, Ids[K]);
    Require((W.Id = Ids[K]) and (W.Widget.Kind = K) and (W.Version.Revision > 0), 'missing or incorrect native descriptor for ' + Ids[K]);
    if Generation = 0 then
      Generation := W.Version.Generation;
    Require((Generation > 0) and (Generation = W.Version.Generation), 'mixed scene generations');
  end;
  Ready(True, 0, 'Draft');
  W := TRuneControl.ReadState(Host, 'labAccordion');
  Require((Length(W.Widget.Sections) = 2) and (W.Widget.Sections[0].ChildName = 'labPlanBody') and (W.Widget.Sections[1].ChildName = 'labGearBody'), 'accordion child identity');
  W := TRuneControl.ReadState(Host, 'labSegment');
  Require((Length(W.Widget.Options) = 3) and (W.Widget.SelectedKey = 'walk') and not W.Widget.Options[2].Enabled, 'selected/disabled segments');
  Lab.Command('labStep');
  Ready(True, 0.25, 'On route');
  Lab.Command('labLock');
  Require(Ribbon.ReadControl('labLock').Pressed and not Ribbon.ReadControl('labStep').Enabled, 'read-only commands');
  Lab.Command('labStep'); // disabled command does not mutate owner state, even when called directly
  Ready(False, 0.25, 'On route');
  Lab.Command('labLock');
  for I := 2 to 4 do
    Lab.Command('labStep');
  Ready(False, 1, 'All waypoints');
  Require(not Ribbon.ReadControl('labStep').Enabled, 'completion');
  // Exercise an actual typed owner update, then require Reset to restore
  // a disabled choice and the complete original dates/value, not just captions.
  W := TRuneControl.ReadState(Host, 'labSegment');
  W.Widget.SelectedKey := 'bike';
  TRuneControl.ApplyAt(Host, W, [rcfSelected]);
  W := TRuneControl.ReadState(Host, 'labRange');
  W.Widget.StartDate := TRuneCivil.Empty;
  W.Widget.EndDate := TRuneCivil.Empty;
  TRuneControl.ApplyAt(Host, W, [rcfStart, rcfEnd]);
  Lab.Command('labReset');
  Ready(True, 0, 'Draft');
  Require(Ribbon.ReadControl('labStep').Enabled and not Ribbon.ReadControl('labLock').Pressed, 'reset commands');
  Require(At('labSegment').SelectedKey = 'walk', 'reset move mode');
  Require((At('labRange').StartDate.Text = '2028-02-28') and (At('labRange').EndDate.Text = '2028-03-01'), 'reset dates');
  Require((At('labTime').Value.Text = '08:30:00') and (At('labDateTime').Value.Text = '2028-02-29T14:30:00'), 'civil values');
  Require(not At('labDrawer').IsOpen and not At('labSheet').IsOpen, 'closed panels');
  Require(Lab.Gestures = Callbacks, 'owner mutation emitted a user gesture');
end;

end.
