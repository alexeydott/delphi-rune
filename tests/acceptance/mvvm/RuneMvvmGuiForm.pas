// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMvvmGuiForm;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls,
  RuneHostController, RuneEmbeddedVcl, RuneControllerVcl, RuneMvvmGuiModel, RuneMvvmGuiLegacy, RuneMvvmGuiChoices;

type
  TRuneMvvmGuiForm = class(TForm)
  private
    FDoc: TRuneHostController;
    FSlot: TRuneVclHost;
    FBinding: TRuneVclBinding;
    FModel: TGuiModel;
    FChoices: TGuiChoices;
    FSource: TLegacyGuiSource;
    FFallback, FBoundFallback, FErrors, FCollisions, FInvalid, FRefused: Integer;
    FError: string;
    procedure Raw(Sender: TObject; const E: TRuneHostEvent);
    procedure Failed(Sender: TObject; E: Exception);
    procedure Drive(Sender: TObject);
    procedure Attach;
    procedure RestartModel;
    procedure CheckInvalidCandidate;
    function GetProbeState: string;
  protected
    procedure DoShow; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  published
    property ProbeState: string read GetProbeState;
  end;

var
  ProbeForm: TRuneMvvmGuiForm;

implementation

uses Winapi.Windows, System.JSON, RuneBindings, RuneErrors;

constructor TRuneMvvmGuiForm.Create(AOwner: TComponent);
const
  Buttons: array [0 .. 7] of string = ('FocusSurface', 'BatchModel', 'DropModel', 'ReloadModel', 'LateDisable', 'LatePassword', 'Quit', 'ClearTitle');
var
  I: Integer;
  B: TButton;
  function Px(N: Integer): Integer;
  begin
    Result := MulDiv(N, CurrentPPI, 96)
  end;

begin
  inherited CreateNew(AOwner);
  Name := 'MvvmProbe';
  Caption := 'Delphi Rune MVVM acceptance';
  ClientWidth := Px(610);
  ClientHeight := Px(344);
  FDoc := TRuneHostController.Create(Self);
  FDoc.OnControlEvent := Raw;
  FSlot := TRuneVclHost.Create(Self);
  FSlot.Name := 'Surface';
  FSlot.Parent := Self;
  FSlot.SetBounds(0, 0, Px(480), Px(230));
  for I := Low(Buttons) to High(Buttons) do
  begin
    B := TButton.Create(Self);
    B.Tag := I;
    B.Name := Buttons[I];
    if ParamStr(1) = '--list' then
      case I of
        1:
          B.Name := 'ReorderChoices';
        2:
          B.Name := 'RetireChoices';
        4:
          B.Name := 'RemoveSelected';
        7:
          B.Name := 'VetoNext';
      end;
    if (ParamStr(1) = '--legacy') and (I = 7) then
      B.Name := 'RefreshSource';
    B.Caption := B.Name;
    B.Parent := Self;
    B.SetBounds(Px(6 + (I mod 4) * 148), Px(245 + (I div 4) * 44), Px(140), Px(36));
    B.OnClick := Drive;
  end;
  if ParamStr(1) = '--legacy' then
  begin
    FSource := TLegacyGuiSource.Create;
    FSource.Load(FDoc);
    Attach;
  end
  else if ParamStr(1) = '--list' then
  begin
    FChoices := TGuiChoices.Create(nil);
    FChoices.Load(FDoc);
    Attach;
  end
  else
  begin
    RestartModel;
  end;
end;

procedure TRuneMvvmGuiForm.DoShow;
var
  Dpi, I, Index: Integer;
  B: TButton;
  function Px(N: Integer): Integer;
  begin
    Result := MulDiv(N, Dpi, 96)
  end;

begin
  inherited DoShow;
  // CreateNew may run before Win32 assigns the real monitor DPI. Fit the entire
  // Rune surface inside the parent client area, including the rightmost action.
  Dpi := GetDpiForWindow(Handle);
  if Dpi = 0 then
    RaiseLastOSError;
  ClientWidth := Px(610);
  ClientHeight := Px(344);
  FSlot.SetBounds(0, 0, Px(480), Px(230));
  for I := 0 to ComponentCount - 1 do
    if Components[I] is TButton then
    begin
      B := TButton(Components[I]);
      Index := B.Tag;
      B.SetBounds(Px(6 + (Index mod 4) * 148), Px(245 + (Index div 4) * 44), Px(140), Px(36));
    end;
end;

destructor TRuneMvvmGuiForm.Destroy;
begin
  FreeAndNil(FBinding);
  FreeAndNil(FDoc);
  FreeAndNil(FModel);
  FreeAndNil(FSource);
  FreeAndNil(FChoices);
  inherited Destroy;
end;

procedure TRuneMvvmGuiForm.Raw(Sender: TObject; const E: TRuneHostEvent);
begin
  if (E.ControlId = 'Unbound') and (E.Kind = 'press') then
    Inc(FFallback)
  else if ((E.ControlId = 'Apply') and (E.Kind = 'press')) or (((E.ControlId = 'Field') or (E.ControlId = 'Flag')) and (E.Kind = 'change')) or
    (((E.ControlId = 'Writable') or (E.ControlId = 'ReadOnlyList')) and (E.Kind = 'select')) then
    Inc(FBoundFallback);
end;

procedure TRuneMvvmGuiForm.Failed(Sender: TObject; E: Exception);
begin
  Inc(FErrors);
  FError := E.ClassName + ': ' + E.Message;
end;

procedure TRuneMvvmGuiForm.CheckInvalidCandidate;
var
  Before: UInt64;
  B: TRuneBindings;
begin
  Before := FDoc.Generation;
  B := TRuneBindings.Create(nil);
  try
    B.Caption('Summary', 'NoSuchPublishedProperty');
    try
      B.LoadBoundTree(FDoc, FModel, ProbeTree)
    except
      on ERuneError do
        Inc(FInvalid)
    end;
  finally
    B.Free
  end;
  if FDoc.Generation <> Before then
    raise Exception.Create('Rejected candidate changed the live generation');
  try
    FDoc.RegisterHandler('Apply', 'press', Raw)
  except
    on ERuneError do
      Inc(FCollisions)
  end;
end;

procedure TRuneMvvmGuiForm.RestartModel;
var
  Previous: TGuiModel;
begin
  FreeAndNil(FBinding);
  Previous := FModel;
  FModel := TGuiModel.Create(nil);
  try
    BindModel(FDoc, FModel);
    CheckInvalidCandidate;
    Attach;
  finally
    Previous.Free
  end;
end;

procedure TRuneMvvmGuiForm.Attach;
begin
  FBinding := BindRuneVcl(FDoc, FSlot);
  FBinding.WatchErrors(Self, Failed);
end;

procedure TRuneMvvmGuiForm.Drive(Sender: TObject);
var
  Cmd: string;
begin
  Cmd := TComponent(Sender).Name;
  if Cmd = 'FocusSurface' then
  begin
    BringToFront;
    FSlot.SetFocus
  end
  else if Cmd = 'Quit' then
    Close
  else if Cmd = 'RefreshSource' then
    FDoc.RefreshProjection
  else if Cmd = 'ReorderChoices' then
    FChoices.Reorder
  else if Cmd = 'RetireChoices' then
    FreeAndNil(FChoices)
  else if Cmd = 'RemoveSelected' then
    FChoices.RemoveSelected
  else if Cmd = 'VetoNext' then
    FChoices.VetoNext
  else if Cmd = 'ClearTitle' then
    FModel.Title := ''
  else if Cmd = 'BatchModel' then
    FModel.Batch
  else if Cmd = 'DropModel' then
    FreeAndNil(FModel)
  else if Cmd = 'ReloadModel' then
    RestartModel
  else if Cmd = 'LateDisable' then
    FSource.Apply.Enabled := False
  else if Cmd = 'LatePassword' then
  begin
    FSource.Field.PasswordChar := '*';
    try
      FDoc.RefreshProjection
    except
      on ERuneSerializationError do
        Inc(FRefused)
    end;
  end;
end;

function TRuneMvvmGuiForm.GetProbeState: string;
var
  J: TJSONObject;
begin
  J := TJSONObject.Create;
  try
    if ParamStr(1) <> '--list' then
      J.AddPair('edit', TJSONObject.ParseJSONValue(FDoc.ReadEditJson('Field')));
    if FChoices <> nil then
    begin
      J.AddPair('selected', FChoices.Customers.SelectedKey);
      J.AddPair('summary', FChoices.Summary);
      J.AddPair('changes', TJSONNumber.Create(FChoices.Notifies));
      J.AddPair('requests', TJSONNumber.Create(FChoices.Requests));
    end;
    J.AddPair('generation', TJSONNumber.Create(FDoc.Generation));
    J.AddPair('frames', TJSONNumber.Create(FSlot.FrameCalls));
    J.AddPair('errors', TJSONNumber.Create(FErrors));
    J.AddPair('last_error', FError);
    J.AddPair('fallback', TJSONNumber.Create(FFallback));
    J.AddPair('bound_fallback', TJSONNumber.Create(FBoundFallback));
    J.AddPair('invalid', TJSONNumber.Create(FInvalid));
    J.AddPair('collisions', TJSONNumber.Create(FCollisions));
    J.AddPair('refused', TJSONNumber.Create(FRefused));
    if FSource <> nil then
    begin
      J.AddPair('source_visible', TJSONBool.Create(FSource.Blueprint.Visible));
      J.AddPair('spare', TJSONObject.ParseJSONValue(FDoc.ReadEditJson('Spare')));
      J.AddPair('toggles', TJSONNumber.Create(FSource.Toggles));
      if FSource.Field.PasswordChar = #0 then
        J.AddPair('title', FSource.Field.Text)
      else
        J.AddPair('protected_source', TJSONBool.Create(True));
      J.AddPair('summary', FSource.Summary.Caption);
      J.AddPair('allowed', TJSONBool.Create(FSource.Flag.Checked));
      J.AddPair('calls', TJSONNumber.Create(FSource.Calls));
      J.AddPair('writes', TJSONNumber.Create(FSource.Writes));
      J.AddPair('wrong_sender', TJSONNumber.Create(FSource.WrongSenders));
    end
    else if FModel <> nil then
    begin
      J.AddPair('title', FModel.Title);
      J.AddPair('summary', FModel.Summary);
      J.AddPair('allowed', TJSONBool.Create(FModel.Allowed));
      J.AddPair('can_toggle', TJSONBool.Create(FModel.CanToggle));
      J.AddPair('can_apply', TJSONBool.Create(FModel.CanApply));
      J.AddPair('flag_writes', TJSONNumber.Create(FModel.AllowedWrites));
      J.AddPair('calls', TJSONNumber.Create(FModel.Calls));
      J.AddPair('writes', TJSONNumber.Create(FModel.TitleWrites));
      J.AddPair('wrong_sender', TJSONNumber.Create(FModel.WrongSenders));
    end;
    Result := J.ToJSON;
  finally
    J.Free
  end;
end;

end.
