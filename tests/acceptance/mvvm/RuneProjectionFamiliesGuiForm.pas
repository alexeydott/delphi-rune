// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionFamiliesGuiForm;
{$IFDEF FPC}{$mode delphi}{$H+}{$codepage utf8}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, RuneEmbeddedLcl, RuneControllerLcl,
{$ELSE}
  System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, RuneEmbeddedVcl, RuneControllerVcl,
{$ENDIF}
  RuneControls, RuneProjectionFamilies, RuneProjectionAdapters, RuneHostController;

type
  /// Synthetic business components, independent of the Rune visual tree.
  TFamilyLeaf = class(TCustomControl)
  public
    Value: TRuneProjectionFamilyState;
    Attempts, Accepted: Integer;
    LastNumber: Double;
    LastKey: UnicodeString;
    Refuse: Boolean;
    OnCommitted: TNotifyEvent;
    function Commit(const Proposed: TRuneProjectionFamilyState): Boolean;
  end;

  TProtectedImplementation = class(TEdit)
  private
    function ReadProtectedText: TCaption;
  published
    property Text: TCaption read ReadProtectedText;
  end;

  TChoiceLeaf = class(TFamilyLeaf)
  public
    Internal: TProtectedImplementation;
    procedure MakeInternal;
  end;

  TBasicFamilyAdapter = class(TRuneProjectionFamilyLeafAdapter)
  public
    function CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState;
      out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean; override;
  end;

  TCompoundChoiceAdapter = class(TRuneProjectionCompoundFamilyLeafAdapter)
  public
    function AcceptInternalChild(Source, Child: TComponent): Boolean; override;
    function CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState;
      out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean; override;
  end;

  TRuneFamilyGuiForm = class(TForm)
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
    Slider, Number: TFamilyLeaf;
    Choice: TChoiceLeaf;
    Summary: TLabel;
    Delay: TTimer;
    Pending: Integer;
    Faults, BoundFallback, WrongSenders, ChoiceUpdates, Reloads, ChildReplacements: Integer;
    LastError: string;
    procedure BuildBlueprint;
    procedure LoadBlueprint;
    procedure BindSurface;
    procedure UpdateSummary;
    procedure Committed(Sender: TObject);
    procedure Failed(Sender: TObject; E: Exception);
    procedure Fallback(Sender: TObject; const E: TRuneHostEvent);
    procedure Drive(Sender: TObject);
    procedure Tick(Sender: TObject);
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
  FamilyForm: TRuneFamilyGuiForm;

implementation

uses RuneProjection, RuneErrors,
{$IFDEF FPC}LclToRuneJson, FPJSON{$ELSE}VclToRuneJson, Winapi.Windows, System.JSON{$ENDIF};

var
  ProtectedReads: Integer;

function TFamilyLeaf.Commit(const Proposed: TRuneProjectionFamilyState): Boolean;
var
  N: Int64;
  Options: TRuneControlChoices;
  I: Integer;
begin
  if not Proposed.SameShape(Value) then
    raise Exception.Create('Fixture received an incompatible family proposal');
  Inc(Attempts);
  LastNumber := Proposed.NumberValue;
  LastKey := Proposed.SelectedKey;
  if Refuse then
    Exit(False); // telemetry only: no application/projection state change
  case Value.Kind of
    pfSlider:
      Value := Proposed;
    pfNumber:
      begin
        // Application normalization deliberately disagrees with the proposed
        // odd number, so the next real step must start from the owner's value.
        N := Round(Proposed.NumberValue);
        if Odd(N) then
          Inc(N);
        Value := TRuneProjectionFamilyState.Number(0, 100, 1, N, True)
      end;
    pfCombo:
      begin
        Options := Value.Choices;
        for I := 0 to High(Options) do
          if Options[I].Key = Proposed.SelectedKey then
            Options[I].LabelText := 'Owner accepted ' + Proposed.SelectedKey;
        Value := TRuneProjectionFamilyState.Combo(Options, Proposed.SelectedKey, 'Pick a choice', 'Find choice', 'No matches')
      end
  else
    raise Exception.Create('Unexpected fixture family');
  end;
  Inc(Accepted);
  if Assigned(OnCommitted) then
    OnCommitted(Self);
  Result := True
end;

function TProtectedImplementation.ReadProtectedText: TCaption;
begin
  Inc(ProtectedReads);
  Result := TEdit(Self).Text
end;

procedure TChoiceLeaf.MakeInternal;
begin
  Internal := TProtectedImplementation.Create(Self);
  Internal.Name := 'InternalSecret';
  Internal.Parent := Self;
  Internal.PasswordChar := '*';
  Internal.TabStop := False;
  TEdit(Internal).Text := 'SYNTHETIC PRIVATE VALUE';
  Internal.SetBounds(0, 0, 20, 20)
end;

function TBasicFamilyAdapter.CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState;
  out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  UnsupportedProperty := '';
  Reason := '';
  State := (Source as TFamilyLeaf).Value;
  Result := State.Valid
end;

function TBasicFamilyAdapter.ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean;
begin
  Result := (Source as TFamilyLeaf).Commit(Proposed)
end;

function TCompoundChoiceAdapter.AcceptInternalChild(Source, Child: TComponent): Boolean;
begin
  Result := (Child = TChoiceLeaf(Source).Internal) and (Child.ClassType = TProtectedImplementation)
end;

function TCompoundChoiceAdapter.CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState;
  out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  UnsupportedProperty := '';
  Reason := '';
  State := (Source as TChoiceLeaf).Value;
  Result := State.Valid
end;

function TCompoundChoiceAdapter.ApplyFamilyChange(Source: TComponent; const Proposed: TRuneProjectionFamilyState): Boolean;
begin
  Result := (Source as TChoiceLeaf).Commit(Proposed)
end;

constructor TRuneFamilyGuiForm.Create(AOwner: TComponent);
const
  Names: array [0..7] of string = ('ScheduleChoices','ToggleNumber','ToggleVeto','ToggleSlider',
    'FocusSurface','Quit','ScheduleReload','ReplaceChild');
var
  B: TButton;
  I: Integer;
begin
  inherited CreateNew(AOwner);
  Name := 'FamilyProbe';
  Caption := 'Rune typed family acceptance';
{$IFDEF FPC}
  if ParamStr(1) <> '--families' then
    raise Exception.Create('Missing fixture mode');
  StatePath := ExpandFileName(ParamStr(2));
  if ParamStr(3) <> '--trace' then
    raise Exception.Create('Missing fixture state paths');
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
  for I := 0 to High(Names) do
  begin
    B := TButton.Create(Self);
    B.Name := Names[I];
    B.Caption := B.Name;
    B.Parent := Self;
    B.Tag := I;
    B.OnClick := Drive
  end;
  Arrange;
  BuildBlueprint;
  LoadBlueprint;
  BindSurface;
  Delay := TTimer.Create(Self);
  Delay.Enabled := False;
  Delay.Interval := 3000;
  Delay.OnTimer := Tick;
{$IFDEF FPC}
  Witness := TTimer.Create(Self);
  Witness.Enabled := False;
  Witness.Interval := 75;
  Witness.OnTimer := Save;
  Witness.Enabled := True
{$ENDIF}
end;

procedure TRuneFamilyGuiForm.Arrange;
var
  I, N, Dpi: Integer;
  B: TButton;
  function Px(V: Integer): Integer;
  begin
    Result := Round(V * Dpi / 96)
  end;
begin
  Dpi := PixelsPerInch;
{$IFNDEF FPC}
  if HandleAllocated then
    Dpi := GetDpiForWindow(Handle);
{$ENDIF}
  if Dpi <= 0 then Dpi := 96;
  ClientWidth := Px(480);
  ClientHeight := Px(388);
  Slot.SetBounds(0, 0, Px(480), Px(300));
  for I := 0 to ComponentCount - 1 do
    if Components[I] is TButton then
    begin
      B := TButton(Components[I]);
      N := B.Tag;
      B.SetBounds(Px(4+(N mod 4)*118), Px(304+(N div 4)*40), Px(110), Px(34))
    end
end;

{$IFNDEF FPC}
procedure TRuneFamilyGuiForm.DoShow;
begin
  inherited;
  Arrange
end;
{$ENDIF}

procedure TRuneFamilyGuiForm.BuildBlueprint;
var
  Options: TRuneControlChoices;
  Dpi: Integer;
  function Px(V: Integer): Integer;
  begin
    Result := Round(V * Dpi / 96)
  end;
begin
  Blueprint := TForm.CreateNew(nil);
  Blueprint.Name := 'FamilyBlueprint';
  Dpi := Blueprint.PixelsPerInch;
  if Dpi <= 0 then Dpi := 96;
  Blueprint.ClientWidth := Px(480);
  Blueprint.ClientHeight := Px(300);
  Slider := TFamilyLeaf.Create(Blueprint);
  Slider.Name := 'Slider';
  Slider.Parent := Blueprint;
  Slider.TabStop := True;
  Slider.SetBounds(Px(20), Px(16), Px(340), Px(44));
  Slider.Value := TRuneProjectionFamilyState.Slider(0, 10, 1, 2);
  Slider.OnCommitted := Committed;
  Number := TFamilyLeaf.Create(Blueprint);
  Number.Name := 'Number';
  Number.Parent := Blueprint;
  Number.TabStop := True;
  Number.SetBounds(Px(20), Px(68), Px(240), Px(54));
  Number.Value := TRuneProjectionFamilyState.Number(0, 100, 1, 10, True);
  Number.OnCommitted := Committed;
  Choice := TChoiceLeaf.Create(Blueprint);
  Choice.Name := 'Choice';
  Choice.Parent := Blueprint;
  Choice.TabStop := True;
  Choice.SetBounds(Px(20), Px(126), Px(260), Px(54));
  SetLength(Options, 3);
  Options[0] := TRuneControlChoice.Make('A', 'Same');
  Options[1] := TRuneControlChoice.Make('a', 'Same');
  Options[2] := TRuneControlChoice.Make('blocked', 'Unavailable', False);
  Choice.Value := TRuneProjectionFamilyState.Combo(Options, 'A', 'Pick a choice', 'Find choice', 'No matches');
  Choice.OnCommitted := Committed;
  Choice.MakeInternal;
  Summary := TLabel.Create(Blueprint);
  Summary.Name := 'Summary';
  Summary.Parent := Blueprint;
  Summary.AutoSize := False;
  Summary.SetBounds(Px(20), Px(204), Px(440), Px(32));
  UpdateSummary
end;

procedure TRuneFamilyGuiForm.LoadBlueprint;
var
  Recipe: TRuneProjectionAdapters;
begin
  Recipe := TRuneProjectionAdapters.Create;
  try
    Recipe.RegisterAdapter(TFamilyLeaf, TBasicFamilyAdapter.Create);
    Recipe.RegisterAdapter(TChoiceLeaf, TCompoundChoiceAdapter.Create);
{$IFDEF FPC}
    LoadLclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent, Recipe)
{$ELSE}
    LoadVclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent, Recipe)
{$ENDIF}
  finally
    Recipe.Free
  end
end;

procedure TRuneFamilyGuiForm.BindSurface;
begin
{$IFDEF FPC}
  Binding := BindRuneLcl(Doc, Slot);
{$ELSE}
  Binding := BindRuneVcl(Doc, Slot);
{$ENDIF}
  Binding.WatchErrors(Self, Failed)
end;

procedure TRuneFamilyGuiForm.UpdateSummary;
var
  S: UnicodeString;
begin
  S := 'Slider ' + UnicodeString(IntToStr(Round(Slider.Value.NumberValue))) +
    ' | Number ' + UnicodeString(IntToStr(Round(Number.Value.NumberValue))) +
    ' | Choice ' + Choice.Value.SelectedKey;
{$IFDEF FPC}
  Summary.Caption := UTF8Encode(S)
{$ELSE}
  Summary.Caption := S
{$ENDIF}
end;

procedure TRuneFamilyGuiForm.Committed(Sender: TObject);
begin
  if (Sender <> Slider) and (Sender <> Number) and (Sender <> Choice) then
    Inc(WrongSenders);
  UpdateSummary
end;

procedure TRuneFamilyGuiForm.Failed(Sender: TObject; E: Exception);
begin
  Inc(Faults);
  LastError := E.ClassName + ': ' + E.Message
end;

procedure TRuneFamilyGuiForm.Fallback(Sender: TObject; const E: TRuneHostEvent);
begin
  if (E.Kind = 'change') and ((E.ControlId = 'Slider') or (E.ControlId = 'Number') or (E.ControlId = 'Choice')) then
    Inc(BoundFallback)
end;

procedure TRuneFamilyGuiForm.Drive(Sender: TObject);
begin
  try
    case TButton(Sender).Tag of
      0,6:
        begin
          if Delay.Enabled then
            raise Exception.Create('Fixture timer already scheduled');
          Pending := TButton(Sender).Tag;
          Delay.Enabled := True
        end;
      1:
        begin
          Number.Visible := not Number.Visible;
          Doc.RefreshProjection
        end;
      2:
        Number.Refuse := not Number.Refuse;
      3:
        begin
          Slider.Enabled := not Slider.Enabled;
          if not Slider.Enabled then
            Slider.Value := TRuneProjectionFamilyState.Slider(0, 10, 1, 2);
          UpdateSummary;
          Doc.RefreshProjection
        end;
      4: Slot.SetFocus;
      5: Close;
      7:
        begin
          Choice.Internal.Free;
          Choice.MakeInternal;
          Inc(ChildReplacements)
        end
    end
  except
    on E: Exception do Failed(Self, E)
  end
end;

procedure TRuneFamilyGuiForm.Tick(Sender: TObject);
var
  Options: TRuneControlChoices;
begin
  Delay.Enabled := False;
  try
    if Pending = 0 then
    begin
      if ChoiceUpdates = 0 then
      begin
        SetLength(Options, 4);
        Options[0] := TRuneControlChoice.Make('a', 'Retained owner a');
        Options[1] := TRuneControlChoice.Make('A', 'First');
        Options[2] := TRuneControlChoice.Make('blocked', 'Unavailable', False);
        Options[3] := TRuneControlChoice.Make('new', 'New choice');
        Choice.Value := TRuneProjectionFamilyState.Combo(Options, Choice.Value.SelectedKey,
          'Pick a choice', 'Find choice', 'No matches')
      end
      else
        Choice.Value := TRuneProjectionFamilyState.Combo(Choice.Value.Choices, '',
          'Pick a choice', 'Find choice', 'No matches');
      Inc(ChoiceUpdates);
      UpdateSummary;
      Doc.RefreshProjection
    end
    else if Pending = 6 then
    begin
      // Tree replacement requires an explicit detach, not an implicit second
      // native surface. Rebind the same host control to the freshly published generation.
      FreeAndNil(Binding);
      LoadBlueprint;
      BindSurface;
      Inc(Reloads)
    end
    else
      raise Exception.Create('Unknown scheduled test action')
  except
    on E: Exception do Failed(Self, E)
  end
end;

function TRuneFamilyGuiForm.GetProbeState: string;
var
  J: TJSONObject;
  procedure Str(const K: string; const V: UnicodeString);
  begin {$IFDEF FPC}J.Add(K, UTF8Encode(V)){$ELSE}J.AddPair(K, V){$ENDIF} end;
  procedure Num(const K: string; V: Int64);
  begin {$IFDEF FPC}J.Add(K, V){$ELSE}J.AddPair(K, TJSONNumber.Create(V)){$ENDIF} end;
  procedure Flag(const K: string; V: Boolean);
  begin {$IFDEF FPC}J.Add(K, V){$ELSE}J.AddPair(K, TJSONBool.Create(V)){$ENDIF} end;
begin
  J := TJSONObject.Create;
  try
    Num('generation', Int64(Doc.Generation));
    Num('dpi', PixelsPerInch);
    Num('surface_width', Slot.Width);
    Num('surface_height', Slot.Height);
    Num('source_dpi', Blueprint.PixelsPerInch);
    Flag('source_visible', Blueprint.Visible);
    Num('errors', Faults);
    Str('error', UnicodeString(LastError));
    Num('bound_fallback', BoundFallback);
    Num('wrong_sender', WrongSenders);
    Num('slider', Round(Slider.Value.NumberValue));
    Num('slider_attempts', Slider.Attempts);
    Num('slider_calls', Slider.Accepted);
    Flag('slider_enabled', Slider.Enabled);
    Num('number', Round(Number.Value.NumberValue));
    Num('number_proposal', Round(Number.LastNumber));
    Num('number_attempts', Number.Attempts);
    Num('number_calls', Number.Accepted);
    Flag('number_visible', Number.Visible);
    Flag('number_refuse', Number.Refuse);
    Str('choice', Choice.Value.SelectedKey);
    Str('choice_proposal', Choice.LastKey);
    Num('choice_attempts', Choice.Attempts);
    Num('choice_calls', Choice.Accepted);
    Num('choice_updates', ChoiceUpdates);
    Num('reloads', Reloads);
    Num('child_replacements', ChildReplacements);
    Num('protected_reads', ProtectedReads);
    Flag('scheduled', Delay.Enabled);
{$IFDEF FPC}
    Str('summary', UTF8Decode(Summary.Caption));
    Result := J.AsJSON
{$ELSE}
    Str('summary', Summary.Caption);
    Result := J.ToJSON
{$ENDIF}
  finally
    J.Free
  end
end;

{$IFDEF FPC}
procedure TRuneFamilyGuiForm.Save(Sender: TObject);
var
  S: TStringList;
  Data: string;
begin
  if not FileExists(TracePath) then
  begin
    S := TStringList.Create;
    try
      S.Add('READY');
      S.SaveToFile(TracePath)
    finally
      S.Free
    end
  end;
  Data := GetProbeState;
  if Data = LastJson then Exit;
  S := TStringList.Create;
  try
    S.Text := Data;
    S.SaveToFile(StatePath+'.pending');
    if not RenameFile(StatePath+'.pending', StatePath) then
      RaiseLastOSError;
    LastJson := Data
  finally
    S.Free
  end
end;
{$ENDIF}

destructor TRuneFamilyGuiForm.Destroy;
begin
  if Delay <> nil then Delay.Enabled := False;
{$IFDEF FPC}
  if Witness <> nil then Witness.Enabled := False;
{$ENDIF}
  FreeAndNil(Binding);
  FreeAndNil(Doc);
  FreeAndNil(Blueprint);
  inherited
end;

end.
