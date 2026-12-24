// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneFieldLab;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.Classes, FMX.Types, FMX.Controls, FMX.Forms, FMX.Layouts, FMX.StdCtrls,
  RuneBridge, RuneEventDispatch, RuneRibbon, RuneControls;

type
  /// <summary>Designer-authored expedition worksheet. The visible controls are Rune widgets;
  /// the Delphi owner records route, schedule, checklist and review decisions in this session.</summary>
  TFieldLabFrame = class(TFrame)
    labHeader, labCanvas, labCard, labDivider, labAccordion: TLayout;
    labPlanBody, labGearBody, labSegment, labRange, labTime, labDateTime: TLayout;
    labSpinner, labLoader, labSkeleton, labHover, labDrawer, labSheet: TLayout;
    labBadge: TLabel;
    labLink: TButton;
    labCircle: TProgressBar;
    labScroll: TVertScrollBox;
    labHeading, labOutcome, labRouteTitle, labTravelTitle, labTimeTitle: TLabel;
    labRangeCaption, labTimeCaption, labDateTimeCaption, labProgressTitle, labProgressHint: TLabel;
    labPanelTitle, labHoverNote, labDrawerHint, labSheetHint: TLabel;
    labCheckMap, labCheckPack, labDrawerApply, labSheetConfirm: TButton;
  private
    FHost: PRuneHost;
    FRibbon: TRuneRibbon;
    FTrace: TStream;
    FChecked: Integer;
    FGestures: UInt64;
    FLocked, FMapChecked, FPackChecked, FScoutAssigned, FAccepted: Boolean;
    FTravel: string;
    FStart, FEnd, FDeparture, FContact: TRuneCivil;
    procedure Configure;
    procedure WriteOutcome(const Notice: string);
    procedure PublishProgress(Count: Integer; Locked: Boolean);
    procedure PublishCommands(Count: Integer; Locked: Boolean);
    procedure SetReadOnly(Locked: Boolean);
    procedure NextPoint;
    procedure Reset;
    procedure ClosePanel(const Id: string);
    procedure Act(const Id: string);
    procedure OnGesture(const RoutedName, Kind, Payload: string);
    procedure WriteTrace(const Kind, Id, Action, Key: string; const Version: TRuneControlVersion);
  public
    /// <summary>Create one projected instance of every expedition control. Opening the form never
    /// launches the sample link, changes OS settings, reads the clock or starts a worker.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Bind the live host and dispatcher after tree load; all parameters are borrowed.
    /// Optional trace records only stable control/action IDs and versions, never dates or free text.</summary>
    procedure Bind(Host: PRuneHost; Dispatch: TRuneDispatcher; Ribbon: TRuneRibbon; Trace: TStream);
    /// <summary>Execute the real Ribbon's advance, read-only or reset command.
    /// Changing worksheet state never replaces the tree or changes the Atlas document.</summary>
    procedure Command(const Id: string);
    /// <summary>Number of genuine typed widget callbacks observed; quiet owner patches do not increment this counter.</summary>
    property Gestures: UInt64 read FGestures;
  end;

implementation

{$R *.fmx}

uses
  System.SysUtils, System.JSON, RuneControlsFmx, RuneErrors;

const
  PointCount = 4;
  GuideUri = 'atlas:guide/expedition';

function PlanStart: TRuneCivil;
begin
  Result := TRuneCivil.Date(2028, 2, 28)
end;

function PlanEnd: TRuneCivil;
begin
  Result := TRuneCivil.Date(2028, 3, 1)
end;

function PlanTime: TRuneCivil;
begin
  Result := TRuneCivil.Time(8, 30, 0)
end;

function PlanContact: TRuneCivil;
begin
  Result := TRuneCivil.DateTime(2028, 2, 29, 14, 30, 0)
end;

function TravelName(const Key: string): string;
begin
  if Key = 'walk' then
    Exit('on foot');
  if Key = 'bike' then
    Exit('by bike');
  raise ERuneProtocolError.Create('Unknown expedition travel key: ' + Key);
end;

function VisibleCivil(const Value: TRuneCivil): string;
begin
  Result := Value.Text;
  if Result = '' then
    Result := 'not set';
end;

constructor TFieldLabFrame.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  labScroll.TagString := 'rune-fmx/scroll-width';
  FTravel := 'walk';
  FStart := PlanStart;
  FEnd := PlanEnd;
  FDeparture := PlanTime;
  FContact := PlanContact;
  Configure;
end;

procedure TFieldLabFrame.Configure;
var
  Spec: TRuneControlSpec;
  Archive: TRuneControlChoice;
begin
  ConfigureRuneControl(labCard, TRuneControlSpec.Card('Route card', 'Practice route · four waypoints'));
  ConfigureRuneBadge(labBadge, rbtNeutral);
  ConfigureRuneLink(labLink, GuideUri);
  ConfigureRuneControl(labDivider, TRuneControlSpec.Divider(rcoHorizontal));
  ConfigureRuneControl(labAccordion, TRuneControlSpec.Accordion('Route preparation', False, [TRuneControlSection.Make('map', 'Route map', labPlanBody.Name, True),
    TRuneControlSection.Make('gear', 'Equipment', labGearBody.Name, False)]));
  Archive := TRuneControlChoice.Make('archive', 'Archive');
  Archive.Enabled := False;
  ConfigureRuneControl(labSegment, TRuneControlSpec.Segmented('Travel mode', [TRuneControlChoice.Make('walk', 'On foot'), TRuneControlChoice.Make('bike', 'By bike'), Archive], FTravel));
  ConfigureRuneProgressCircle(labCircle, 'Waypoints checked');
  ConfigureRuneControl(labSpinner, TRuneControlSpec.Spinner('Gathering the team', True));
  ConfigureRuneControl(labLoader, TRuneControlSpec.Loader('Checking entries', True));
  ConfigureRuneControl(labSkeleton, TRuneControlSpec.Skeleton(3, False, True));
  Spec := TRuneControlSpec.DateRange('Expedition dates', FStart, FEnd);
  Spec.Minimum := TRuneCivil.Date(2028, 1, 1);
  Spec.Maximum := TRuneCivil.Date(2028, 12, 31);
  ConfigureRuneControl(labRange, Spec);
  Spec := TRuneControlSpec.Time('Observation start', FDeparture);
  Spec.Minimum := TRuneCivil.Time(6, 0, 0);
  Spec.Maximum := TRuneCivil.Time(22, 0, 0);
  ConfigureRuneControl(labTime, Spec);
  Spec := TRuneControlSpec.DateTime('Radio check', FContact);
  Spec.Minimum := TRuneCivil.DateTime(2028, 1, 1, 0, 0, 0);
  Spec.Maximum := TRuneCivil.DateTime(2028, 12, 31, 23, 59, 59);
  ConfigureRuneControl(labDateTime, Spec);
  ConfigureRuneControl(labHover, TRuneControlSpec.HoverCard('Info', 'What to pack', 'Hover over this item or give it keyboard focus.'));
  ConfigureRuneControl(labDrawer, TRuneControlSpec.Drawer('Duty roster', 'Team contact', 'Assign a contact for the route.', rdeRight));
  ConfigureRuneControl(labSheet, TRuneControlSpec.Sheet('Trip plan', 'Confirm plan', 'Check the route and assign a contact.'));
end;

procedure TFieldLabFrame.WriteOutcome(const Notice: string);
var
  S: string;
  B: UTF8String;
begin
  S := Format('%d/%d · %s · %s', [FChecked, PointCount, TravelName(FTravel), Notice]);
  if FLocked then
    S := 'Read only · ' + S;
  if S = labOutcome.Text then
    Exit;
  B := UTF8String(S);
  CheckRune('publish expedition status', rune_bridge_push_text(FHost, 'labOutcome', PAnsiChar(B)));
  labOutcome.Text := S;
end;

procedure TFieldLabFrame.PublishCommands(Count: Integer; Locked: Boolean);
var
  D: TRuneRibbonModelDelta;
begin
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, 2);
  D.Controls[0].Id := 'labStep';
  D.Controls[0].Delta.Fields := [rrEnabled];
  D.Controls[0].Delta.Enabled := not Locked and (Count < PointCount);
  D.Controls[1].Id := 'labLock';
  D.Controls[1].Delta.Fields := [rrPressed];
  D.Controls[1].Delta.Pressed := Locked;
  FRibbon.ApplyModel(D);
end;

procedure TFieldLabFrame.PublishProgress(Count: Integer; Locked: Boolean);
  procedure RunIndicator(C: TControl; Running: Boolean);
  var
    S: TRuneControlState;
  begin
    S := TRuneControl.ReadState(FHost, C.Name);
    if S.Widget.Running = Running then
      Exit;
    S.Widget.Running := Running;
    TRuneControl.ApplyAt(FHost, S, [rcfRunning]);
  end;

var
  S: TRuneControlState;
  Busy: Boolean;
begin
  S := TRuneControl.ReadState(FHost, labCircle.Name);
  S.Widget.Progress := Count / PointCount;
  TRuneControl.ApplyAt(FHost, S, [rcfValue]);
  S := TRuneControl.ReadState(FHost, labBadge.Name);
  if Count = 0 then
  begin
    S.Widget.LabelText := 'Draft';
    S.Widget.Tone := rbtNeutral
  end
  else if Count = PointCount then
  begin
    S.Widget.LabelText := 'All waypoints';
    S.Widget.Tone := rbtSuccess
  end
  else
  begin
    S.Widget.LabelText := 'On route';
    S.Widget.Tone := rbtAccent
  end;
  TRuneControl.ApplyAt(FHost, S, [rcfLabel, rcfTone]);
  Busy := not Locked and (Count < PointCount);
  RunIndicator(labSpinner, Busy);
  RunIndicator(labLoader, Busy);
  RunIndicator(labSkeleton, Busy);
  PublishCommands(Count, Locked);
  labCircle.Value := Count;
  labBadge.Text := S.Widget.LabelText;
end;

procedure TFieldLabFrame.SetReadOnly(Locked: Boolean);
begin
  if Locked = FLocked then
    Exit;
  // The scroll surface, live status and Ribbon controls are outside the disabled
  // subtree. Reviewers can still inspect the entire document and unlock it.
  CheckRune('set expedition read-only', rune_bridge_set_enabled(FHost, 'labCanvas', Ord(not Locked)));
  try
    PublishProgress(FChecked, Locked);
  except
    CheckRune('restore expedition access', rune_bridge_set_enabled(FHost, 'labCanvas', Ord(not FLocked)));
    PublishProgress(FChecked, FLocked);
    raise;
  end;
  FLocked := Locked;
  labCanvas.Enabled := not Locked;
end;

procedure TFieldLabFrame.NextPoint;
begin
  if FLocked or (FChecked >= PointCount) then
    Exit;
  try
    PublishProgress(FChecked + 1, False)
  except
    PublishProgress(FChecked, False);
    raise;
  end;
  Inc(FChecked);
  if FChecked = PointCount then
    WriteOutcome('All waypoints checked')
  else
    WriteOutcome('Next waypoint marked');
end;

procedure TFieldLabFrame.ClosePanel(const Id: string);
var
  S: TRuneControlState;
begin
  S := TRuneControl.ReadState(FHost, Id);
  if not S.Widget.IsOpen then
    Exit;
  S.Widget.IsOpen := False;
  TRuneControl.ApplyAt(FHost, S, [rcfOpen]);
end;

procedure TFieldLabFrame.Reset;
var
  S: TRuneControlState;
  I: Integer;
begin
  SetReadOnly(False);
  ClosePanel(labDrawer.Name);
  ClosePanel(labSheet.Name);
  ClosePanel(labHover.Name);
  S := TRuneControl.ReadState(FHost, labSegment.Name);
  S.Widget.SelectedKey := 'walk';
  TRuneControl.ApplyAt(FHost, S, [rcfSelected]);
  S := TRuneControl.ReadState(FHost, labAccordion.Name);
  for I := 0 to High(S.Widget.Sections) do
    S.Widget.Sections[I].Expanded := S.Widget.Sections[I].Key = 'map';
  TRuneControl.ApplyAt(FHost, S, [rcfSections]);
  S := TRuneControl.ReadState(FHost, labRange.Name);
  S.Widget.StartDate := PlanStart;
  S.Widget.EndDate := PlanEnd;
  TRuneControl.ApplyAt(FHost, S, [rcfStart, rcfEnd]);
  S := TRuneControl.ReadState(FHost, labTime.Name);
  S.Widget.Value := PlanTime;
  TRuneControl.ApplyAt(FHost, S, [rcfValue]);
  S := TRuneControl.ReadState(FHost, labDateTime.Name);
  S.Widget.Value := PlanContact;
  TRuneControl.ApplyAt(FHost, S, [rcfValue]);
  PublishProgress(0, False);
  FTravel := 'walk';
  FChecked := 0;
  FStart := PlanStart;
  FEnd := PlanEnd;
  FDeparture := PlanTime;
  FContact := PlanContact;
  FMapChecked := False;
  FPackChecked := False;
  FScoutAssigned := False;
  FAccepted := False;
  WriteOutcome('Plan reset; document unchanged');
end;

procedure TFieldLabFrame.Command(const Id: string);
begin
  if Id = 'labStep' then
    NextPoint
  else if Id = 'labLock' then
  begin
    SetReadOnly(not FLocked);
    if FLocked then
      WriteOutcome('Input locked')
    else
      WriteOutcome('Input unlocked');
  end
  else if Id = 'labReset' then
    Reset
  else
    raise ERuneProtocolError.Create('Unknown field journal command: ' + Id);
end;

procedure TFieldLabFrame.Act(const Id: string);
begin
  if FLocked then
    Exit;
  if Id = labCheckMap.Name then
  begin
    FMapChecked := True;
    WriteOutcome('Map checked')
  end
  else if Id = labCheckPack.Name then
  begin
    FPackChecked := True;
    WriteOutcome('Kit checked')
  end
  else if Id = labDrawerApply.Name then
  begin
    FScoutAssigned := True;
    ClosePanel(labDrawer.Name);
    WriteOutcome('Contact assigned')
  end
  else if Id = labSheetConfirm.Name then
  begin
    ClosePanel(labSheet.Name);
    if not FMapChecked then
      WriteOutcome('Check the route map first')
    else if not FPackChecked then
      WriteOutcome('Check the kit first')
    else if not FScoutAssigned then
      WriteOutcome('Assign a contact first')
    else if FAccepted then
      WriteOutcome('Plan already accepted')
    else
    begin
      FAccepted := True;
      WriteOutcome('Plan accepted · ' + VisibleCivil(FStart) + ' / ' + VisibleCivil(FEnd))
    end;
  end
  else
    raise ERuneProtocolError.Create('Unknown expedition body action: ' + Id);
end;

procedure TFieldLabFrame.WriteTrace(const Kind, Id, Action, Key: string; const Version: TRuneControlVersion);
var
  J: TJSONObject;
  Bytes: TBytes;
begin
  if FTrace = nil then
    Exit;
  J := TJSONObject.Create;
  try
    J.AddPair('event', Kind);
    J.AddPair('id', Id);
    J.AddPair('source', 'widget');
    J.AddPair('source_id', Id);
    J.AddPair('action', Action);
    J.AddPair('item_id', Key);
    J.AddPair('generation', TJSONNumber.Create(Version.Generation));
    J.AddPair('revision', TJSONNumber.Create(Version.Revision));
    Bytes := TEncoding.UTF8.GetBytes(J.ToJSON + #10);
    FTrace.WriteBuffer(Bytes[0], Length(Bytes));
  finally
    J.Free
  end;
end;

procedure TFieldLabFrame.OnGesture(const RoutedName, Kind, Payload: string);
var
  E: TRuneControlEvent;
  Msg: string;
begin
  E := TRuneControl.DecodeEvent(RoutedName, Kind, Payload);
  Inc(FGestures);
  WriteTrace(Kind, E.TargetId, RuneControlActionName(E.Action), E.Key, E.Version);
  if FLocked then
    Exit;
  if RoutedName = labLink.Name then
  begin
    if (E.Action <> rcaActivate) or (E.Href <> GuideUri) then
      raise ERuneProtocolError.Create('Unknown expedition guide');
    Msg := 'Checklist: check the map, check the kit, then assign a contact.'
  end
  else if RoutedName = labSegment.Name then
  begin
    TravelName(E.Key); // validate before accepting a new review plan
    FTravel := E.Key;
    FAccepted := False;
    Msg := 'Travel mode changed'
  end
  else if RoutedName = labAccordion.Name then
  begin
    if E.Key = 'map' then
      Msg := 'Route map'
    else if E.Key = 'gear' then
      Msg := 'Equipment'
    else
      raise ERuneProtocolError.Create('Unknown expedition section: ' + E.Key);
    if E.Expanded then
      Msg := Msg + ': open'
    else
      Msg := Msg + ': closed'
  end
  else if RoutedName = labRange.Name then
  begin
    FStart := E.StartDate;
    FEnd := E.EndDate;
    FAccepted := False;
    Msg := 'Dates: ' + VisibleCivil(FStart) + ' / ' + VisibleCivil(FEnd)
  end
  else if RoutedName = labTime.Name then
  begin
    FDeparture := E.Value;
    FAccepted := False;
    Msg := 'Departure: ' + VisibleCivil(FDeparture)
  end
  else if RoutedName = labDateTime.Name then
  begin
    FContact := E.Value;
    FAccepted := False;
    Msg := 'Radio check: ' + VisibleCivil(FContact)
  end
  else
  begin
    if RoutedName = labHover.Name then
      Msg := 'Info'
    else if RoutedName = labDrawer.Name then
      Msg := 'Duty roster'
    else if RoutedName = labSheet.Name then
      Msg := 'Trip plan'
    else
      raise ERuneProtocolError.Create('Unknown expedition gesture: ' + RoutedName);
    if E.IsOpen then
      Msg := Msg + ': open'
    else
      Msg := Msg + ': closed';
  end;
  WriteOutcome(Msg);
end;

procedure TFieldLabFrame.Bind(Host: PRuneHost; Dispatch: TRuneDispatcher; Ribbon: TRuneRibbon; Trace: TStream);
  procedure Gesture(C: TControl; const Kind: string);
  var
    Id, EventKind: string;
  begin
    Id := C.Name;
    EventKind := Kind;
    Dispatch.RegisterHandler(Id, EventKind,
      procedure(const P: string)
      begin
        OnGesture(Id, EventKind, P)
      end);
  end;
  procedure ChildCommand(C: TControl);
  var
    Id: string;
  begin
    Id := C.Name;
    Dispatch.RegisterHandler(Id, 'press',
      procedure(const P: string)
      begin
        Act(Id)
      end);
  end;

begin
  FHost := Host;
  FRibbon := Ribbon;
  FTrace := Trace;
  Gesture(labLink, 'control_action');
  Gesture(labAccordion, 'control_change');
  Gesture(labSegment, 'control_change');
  Gesture(labRange, 'control_change');
  Gesture(labTime, 'control_change');
  Gesture(labDateTime, 'control_change');
  Gesture(labHover, 'control_change');
  Gesture(labDrawer, 'control_change');
  Gesture(labSheet, 'control_change');
  ChildCommand(labCheckMap);
  ChildCommand(labCheckPack);
  ChildCommand(labDrawerApply);
  ChildCommand(labSheetConfirm);
  WriteOutcome('Route draft');
end;

end.
