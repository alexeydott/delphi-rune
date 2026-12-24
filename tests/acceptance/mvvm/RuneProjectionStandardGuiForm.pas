// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionStandardGuiForm;

{$IFDEF FPC}{$mode delphi}{$H+}{$codepage utf8}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  Classes, SysUtils, Forms, Controls, StdCtrls, ComCtrls, ExtCtrls, RuneEmbeddedLcl, RuneControllerLcl,
{$ELSE}
  System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ComCtrls, Vcl.ExtCtrls,
  RuneEmbeddedVcl, RuneControllerVcl,
{$ENDIF}
  RuneHostController;

type
  TRuneStandardGuiForm = class(TForm)
  private
    Doc: TRuneHostController;
{$IFDEF FPC}
    Slot: TRuneEmbeddedLclControl;
    Binding: TRuneLclBinding;
    Witness: TTimer;
    StatePath, TracePath, LastJson: string;
{$ELSE}
    Slot: TRuneVclHost;
    Binding: TRuneVclBinding;
{$ENDIF}
    Blueprint: TForm;
    Progress, NativeMirror: TProgressBar;
    Summary: TLabel;
    Faults, BoundFallback, WrongSenders, OwnerChanges, ContractChecks: Integer;
    LastError: string;
    SourceRootAtSetup, SourceProgressAtSetup: Boolean;
    procedure BuildBlueprint;
    procedure CheckContracts;
    procedure LoadBlueprint;
    procedure BindSurface;
    procedure UpdateSummary;
    procedure ChangeProgress(AMin, AMax, APosition: Integer);
    procedure Changed(Sender: TObject);
    procedure Failed(Sender: TObject; E: Exception);
    procedure Fallback(Sender: TObject; const E: TRuneHostEvent);
    procedure Drive(Sender: TObject);
    procedure Arrange;
    function GetProbeState: string;
{$IFDEF FPC}
    procedure Save(Sender: TObject);
{$ELSE}
  protected
    procedure DoShow; override;
{$ENDIF}
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  published
    property ProbeState: string read GetProbeState;
  end;

var
  StandardForm: TRuneStandardGuiForm;

implementation

uses RuneProjection, RuneProjectionAdapters, RuneProjectionFamilies, RuneProjectionStandard, RuneErrors,
{$IFDEF FPC}
  LclToRuneJson, RuneProjectionStandardLcl, FPJSON;
{$ELSE}
  VclToRuneJson, RuneProjectionStandardVcl, Winapi.Windows, System.JSON;
{$ENDIF}

type
{$IFDEF FPC}
  TProjection = TLclRuneProjection;
{$ELSE}
  TProjection = TVclRuneProjection;
{$ENDIF}
  TDerivedProgress = class(TProgressBar);

procedure RegisterStandard(Recipe: TRuneProjectionAdapters);
begin
{$IFDEF FPC}
  RegisterRuneLclStandardScalarAdapters(Recipe, [rpsProgressBar])
{$ELSE}
  RegisterRuneVclStandardScalarAdapters(Recipe, [rpsProgressBar])
{$ENDIF}
end;

procedure SetupProgress(C: TProgressBar);
begin
  C.TabStop := False;
  C.ShowHint := False;
  C.Smooth := True;
  C.Orientation := pbHorizontal;
  C.Style := pbstNormal;
{$IFDEF FPC}
  C.ParentColor := True;
  C.AutoSize := False;
{$ENDIF}
  C.Min := -50;
  C.Max := 50;
  C.Position := -25
end;

constructor TRuneStandardGuiForm.Create(AOwner: TComponent);
const
  Names: array[0..9] of string = ('Zero','Half','Full','ShiftRange',
    'ToggleEnabled','ToggleVisible','FocusSurface','Quit','Quarter','ResetRange');
var
  B: TButton;
  I: Integer;
begin
  inherited CreateNew(AOwner);
  Name := 'StandardProbe';
  Caption := 'Rune standard progress acceptance';
{$IFDEF FPC}
  if ParamStr(1) <> '--standard' then
    raise Exception.Create('Missing fixture mode');
  StatePath := ExpandFileName(ParamStr(2));
  if ParamStr(3) <> '--trace' then raise Exception.Create('Missing fixture state paths');
  TracePath := ExpandFileName(ParamStr(4));
{$ENDIF}
  Doc := TRuneHostController.Create(Self);
  Doc.OnControlEvent := Fallback;
{$IFDEF FPC}
  Slot := TRuneEmbeddedLclControl.Create(Self);
{$ELSE}
  Slot := TRuneVclHost.Create(Self);
{$ENDIF}
  Slot.Name := 'Surface';
  Slot.Parent := Self;
  NativeMirror := TProgressBar.Create(Self);
  NativeMirror.Name := 'NativeMirror';
  NativeMirror.Parent := Self;
  SetupProgress(NativeMirror);
  for I := 0 to High(Names) do
  begin
    B := TButton.Create(Self);
    B.Name := Names[I]; B.Caption := B.Name; B.Parent := Self;
    B.Tag := I; B.OnClick := Drive
  end;
  Arrange;
  BuildBlueprint;
  CheckContracts;
  LoadBlueprint;
  BindSurface;
{$IFDEF FPC}
  Witness := TTimer.Create(Self);
  Witness.Enabled := False;
  Witness.Interval := 75;
  Witness.OnTimer := Save;
  Witness.Enabled := True
{$ENDIF}
end;

procedure TRuneStandardGuiForm.Arrange;
var
  I, N, Dpi: Integer;
  B: TButton;
  function Px(V: Integer): Integer;
  begin Result := Round(V * Dpi / 96) end;
begin
  Dpi := PixelsPerInch;
{$IFNDEF FPC}
  if HandleAllocated then Dpi := GetDpiForWindow(Handle);
{$ENDIF}
  if Dpi <= 0 then Dpi := 96;
  ClientWidth := Px(480); ClientHeight := Px(460);
  Slot.SetBounds(0, 0, Px(480), Px(300));
  NativeMirror.SetBounds(Px(20), Px(430), Px(400), Px(20));
  for I := 0 to ComponentCount - 1 do
    if Components[I] is TButton then
    begin
      B := TButton(Components[I]); N := B.Tag;
      B.SetBounds(Px(4+(N mod 4)*118), Px(304+(N div 4)*40), Px(110), Px(34))
    end
end;

{$IFNDEF FPC}
procedure TRuneStandardGuiForm.DoShow;
begin inherited; Arrange end;
{$ENDIF}

procedure TRuneStandardGuiForm.BuildBlueprint;
var
  Dpi: Integer;
  function Px(V: Integer): Integer;
  begin Result := Round(V * Dpi / 96) end;
begin
  Blueprint := TForm.CreateNew(nil); Blueprint.Name := 'StandardBlueprint';
  Dpi := Blueprint.PixelsPerInch; if Dpi <= 0 then Dpi := 96;
  Blueprint.ClientWidth := Px(480); Blueprint.ClientHeight := Px(300);
  Progress := TProgressBar.Create(Blueprint);
  Progress.Name := 'Progress'; Progress.Parent := Blueprint;
  Progress.SetBounds(Px(20), Px(40), Px(400), Px(32));
  SetupProgress(Progress);
{$IFNDEF FPC}
  Progress.OnChange := Changed;
{$ENDIF}
  Summary := TLabel.Create(Blueprint);
  Summary.Name := 'Summary'; Summary.Parent := Blueprint; Summary.AutoSize := False;
  Summary.SetBounds(Px(20), Px(110), Px(440), Px(32));
  UpdateSummary;
  // The VCL form's ordinary ClientWidth/Height initialization may realize
  // its root HWND. Record it before projection, and require the stock child
  // to be unallocated and the root to remain unchanged throughout.
  SourceRootAtSetup := Blueprint.HandleAllocated;
  SourceProgressAtSetup := Progress.HandleAllocated
end;

procedure TRuneStandardGuiForm.CheckContracts;
var
  Recipe: TRuneProjectionAdapters;
  Snapshot: TProjection;
  Event: TRuneHostEvent;
  F: TForm;
  Other: TDerivedProgress;
  Track: TTrackBar;
  NegativeRootAtSetup: Boolean;
  Bare: TProgressBar;
  Family: IRuneProjectionFamilyAdapterV1;
  Captured: TRuneProjectionFamilyState;
  Prop, Reason: UnicodeString;
  procedure Need(Ok: Boolean; const Msg: string);
  begin
    Inc(ContractChecks);
    if not Ok then raise Exception.Create(Msg)
  end;
begin
  Recipe := TRuneProjectionAdapters.Create;
  try
    RegisterStandard(Recipe);
    Need(Recipe.Find(TProgressBar) <> nil, 'Progress exact registration missing');
    Need(Recipe.Find(TDerivedProgress) = nil, 'Unexpected inherited registration');
    Need(Recipe.Find(TTrackBar) = nil, 'Non-equivalent stock trackbar must remain unsupported');
    Bare := TProgressBar.Create(nil);
    try
      SetupProgress(Bare);
      Need(not Bare.HandleAllocated and Supports(Recipe.Find(TProgressBar), IRuneProjectionFamilyAdapterV1, Family),
        'Unparented stock progress must expose the typed adapter without a native peer');
      Need(CaptureRuneProjectionFamily(Family, Bare, Captured, Prop, Reason) and
        (Captured.ProgressValue = 0.25) and not Bare.HandleAllocated, 'Unparented capture realized a native peer or returned wrong fraction')
    finally Bare.Free end;
    Snapshot := TProjection.CreateProjection(Blueprint, '', rpmFixed, Recipe);
    try
      Need(Snapshot.DiagnosticCount = 0, 'Valid stock progress rejected');
      Need(Length(Snapshot.ToJson) > 0, 'Stock progress cannot serialize');
      Event.ControlId := 'Progress'; Event.Kind := 'change'; Event.Payload := '{"value":0.5}';
      Need(Snapshot.DispatchHostEvent(Event) = rpdRejected, 'A passive family must reject a hostile change packet');
      Event.Payload := '{"value":"not a number"}';
      Need(Snapshot.DispatchHostEvent(Event) = rpdRejected, 'Passive malformed change accepted');
      Need(OwnerChanges = 0, 'Hostile passive packet ran source OnChange');
      Need(not SourceProgressAtSetup and not Progress.HandleAllocated and
        (Blueprint.HandleAllocated = SourceRootAtSetup),
        Format('Read-only projection changed hidden handles: root setup=%s now=%s; progress setup=%s now=%s',
          [BoolToStr(SourceRootAtSetup,True),BoolToStr(Blueprint.HandleAllocated,True),
           BoolToStr(SourceProgressAtSetup,True),BoolToStr(Progress.HandleAllocated,True)]))
    finally Snapshot.Free end;
    Snapshot := TProjection.CreateProjection(Blueprint, '', rpmFixed);
    try Need(Snapshot.DiagnosticCount > 0, 'Stock progress was registered implicitly')
    finally Snapshot.Free end;
    F := TForm.CreateNew(nil);
    try
      F.ClientWidth := 300; F.ClientHeight := 140;
      Other := TDerivedProgress.Create(F); Other.Name := 'Derived'; Other.Parent := F;
      Other.SetBounds(20,20,200,20); SetupProgress(Other);
      Track := TTrackBar.Create(F); Track.Name := 'StockTrack'; Track.Parent := F;
      Track.SetBounds(20,60,200,45);
      NegativeRootAtSetup := F.HandleAllocated;
      Snapshot := TProjection.CreateProjection(F, '', rpmFixed, Recipe);
      try
        Need(Snapshot.DiagnosticCount = 2, 'Unsupported exact classes did not fail closed');
        Need(Snapshot.Diagnostics[0].Code = 'unsupported-class', 'Subclass rejection not diagnosed');
        Need(Snapshot.Diagnostics[1].Code = 'unsupported-class', 'Stock trackbar rejection not diagnosed')
      finally Snapshot.Free end;
      Need((F.HandleAllocated = NegativeRootAtSetup) and not Other.HandleAllocated and not Track.HandleAllocated,
        'Rejected controls allocated new hidden handles')
    finally F.Free end
  finally Recipe.Free end
end;

procedure TRuneStandardGuiForm.LoadBlueprint;
var Recipe: TRuneProjectionAdapters;
begin
  Recipe := TRuneProjectionAdapters.Create;
  try
    RegisterStandard(Recipe);
{$IFDEF FPC}
    LoadLclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent, Recipe)
{$ELSE}
    LoadVclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent, Recipe)
{$ENDIF}
  finally Recipe.Free end
end;

procedure TRuneStandardGuiForm.BindSurface;
begin
{$IFDEF FPC}
  Binding := BindRuneLcl(Doc, Slot);
{$ELSE}
  Binding := BindRuneVcl(Doc, Slot);
{$ENDIF}
  Binding.WatchErrors(Self, Failed)
end;

procedure TRuneStandardGuiForm.UpdateSummary;
begin
  Summary.Caption := Format('Position %d in [%d, %d]', [Progress.Position, Progress.Min, Progress.Max])
end;

procedure TRuneStandardGuiForm.ChangeProgress(AMin, AMax, APosition: Integer);
begin
  // The owner changes the real source and the native comparison control. The
  // projected progress does not create callbacks or change source values.
  Progress.Min := AMin; Progress.Max := AMax; Progress.Position := APosition;
  NativeMirror.Min := AMin; NativeMirror.Max := AMax; NativeMirror.Position := APosition;
  UpdateSummary;
  Doc.RefreshProjection
end;

procedure TRuneStandardGuiForm.Changed(Sender: TObject);
begin
  if Sender <> Progress then Inc(WrongSenders);
  Inc(OwnerChanges)
end;

procedure TRuneStandardGuiForm.Failed(Sender: TObject; E: Exception);
begin Inc(Faults); LastError := E.ClassName + ': ' + E.Message end;

procedure TRuneStandardGuiForm.Fallback(Sender: TObject; const E: TRuneHostEvent);
begin
  if (E.ControlId = 'Progress') and ((E.Kind = 'change') or (E.Kind = 'press')) then
    Inc(BoundFallback)
end;

procedure TRuneStandardGuiForm.Drive(Sender: TObject);
begin
  try
    case TButton(Sender).Tag of
      0: ChangeProgress(Progress.Min, Progress.Max, Progress.Min);
      1: ChangeProgress(Progress.Min, Progress.Max, Progress.Min + (Progress.Max - Progress.Min) div 2);
      2: ChangeProgress(Progress.Min, Progress.Max, Progress.Max);
      3: ChangeProgress(-100, 100, 0);
      4: begin Progress.Enabled := not Progress.Enabled; Doc.RefreshProjection end;
      5: begin Progress.Visible := not Progress.Visible; Doc.RefreshProjection end;
      6: Slot.SetFocus;
      7: Close;
      8: ChangeProgress(Progress.Min, Progress.Max, Progress.Min + (Progress.Max - Progress.Min) div 4);
      9: ChangeProgress(-50, 50, -25)
    end
  except on E: Exception do Failed(Self, E) end
end;

function TRuneStandardGuiForm.GetProbeState: string;
var J: TJSONObject;
  procedure Num(const K: string; V: Int64);
  begin {$IFDEF FPC}J.Add(K,V){$ELSE}J.AddPair(K,TJSONNumber.Create(V)){$ENDIF} end;
  procedure Flag(const K: string; V: Boolean);
  begin {$IFDEF FPC}J.Add(K,V){$ELSE}J.AddPair(K,TJSONBool.Create(V)){$ENDIF} end;
begin
  J := TJSONObject.Create;
  try
    Num('generation', Int64(Doc.Generation)); Num('dpi', PixelsPerInch);
    Num('surface_width',Slot.Width); Num('surface_height',Slot.Height);
    Num('source_dpi',Blueprint.PixelsPerInch);
    Flag('source_visible',Blueprint.Visible);
    Flag('source_allocated',(Blueprint.HandleAllocated <> SourceRootAtSetup) or Progress.HandleAllocated);
    Flag('source_root_at_setup',SourceRootAtSetup);
    Flag('source_root_allocated',Blueprint.HandleAllocated);
    Flag('source_progress_at_setup',SourceProgressAtSetup);
    Flag('source_progress_allocated',Progress.HandleAllocated);
    Flag('mirror_allocated',NativeMirror.HandleAllocated);
    Num('errors',Faults); Num('wrong_sender',WrongSenders); Num('bound_fallback',BoundFallback);
    Num('contract_checks',ContractChecks); Num('owner_changes',OwnerChanges);
    Num('progress',Progress.Position); Num('minimum',Progress.Min); Num('maximum',Progress.Max);
    Num('mirror',NativeMirror.Position); Num('mirror_minimum',NativeMirror.Min); Num('mirror_maximum',NativeMirror.Max);
    Flag('progress_visible',Progress.Visible); Flag('progress_enabled',Progress.Enabled);
{$IFDEF FPC}
    Flag('has_owner_change',False); J.Add('error',LastError); Result := J.AsJSON
{$ELSE}
    Flag('has_owner_change',True); J.AddPair('error',LastError); Result := J.ToJSON
{$ENDIF}
  finally J.Free end
end;

{$IFDEF FPC}
procedure TRuneStandardGuiForm.Save(Sender: TObject);
var S: TStringList; Data: string;
begin
  if not FileExists(TracePath) then
  begin
    S := TStringList.Create;
    try S.Add('READY'); S.SaveToFile(TracePath) finally S.Free end
  end;
  Data := GetProbeState;
  if Data = LastJson then Exit;
  S := TStringList.Create;
  try
    S.Text := Data; S.SaveToFile(StatePath+'.pending');
    if not RenameFile(StatePath+'.pending',StatePath) then RaiseLastOSError;
    LastJson := Data
  finally S.Free end
end;
{$ENDIF}

destructor TRuneStandardGuiForm.Destroy;
begin
{$IFDEF FPC}
  if Witness <> nil then Witness.Enabled := False;
{$ENDIF}
  FreeAndNil(Binding); FreeAndNil(Doc); FreeAndNil(Blueprint);
  inherited
end;

end.