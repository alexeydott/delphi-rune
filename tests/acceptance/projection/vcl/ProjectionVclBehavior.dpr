// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program ProjectionVclBehavior;
{$APPTYPE GUI}
{$R *.res}

uses Winapi.Windows, Winapi.Messages, System.Classes, System.Generics.Collections, System.SysUtils, System.IOUtils, System.JSON,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Menus,
  RuneProjection, RuneErrors, RuneHostController, VclToRuneJson, VclPointerContract, VclMigrationDocument, VclHoverPhysical, VclActionShortcuts, VclActionUpdate;

type
  TFormAccess = class(TForm);

  TBehavior = class
    Blueprint: TForm;
    Panel: TPanel;
    Button: TButton;
    Edit: TEdit;
    NativeClicks, Keys, Queries, AppQueries, CloseBodyCalls: Integer;
    Host: TRuneHostController;
    Output: string;
    Data: TJSONObject;
    SourceVote, ControllerVote, RetireInQuery, LateCloseAction: Boolean;
    constructor Create(const Dir: string);
    destructor Destroy; override;
    procedure Filter(Sender: TObject; var Key: Char);
    procedure KeyHandler(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure Click(Sender: TObject);
    procedure Focused(Sender: TObject);
    procedure CloseAction(Sender: TObject; var Action: TCloseAction);
    procedure Query(Sender: TObject; var Allow: Boolean);
    procedure AppQuery(Sender: TObject; var Allow: Boolean);
    procedure PublishClose(const Marker: string);
    procedure Audit;
    procedure RunClose;
  end;

procedure Need(Value: Boolean; const Why: string);
begin
  if not Value then
    raise Exception.Create(Why)
end;

constructor TBehavior.Create(const Dir: string);
begin
  inherited Create;
  Output := Dir;
  Data := TJSONObject.Create;
  Blueprint := TForm.CreateNew(nil);
  Blueprint.Name := 'BehaviorForm';
  Blueprint.ClientWidth := 430;
  Blueprint.ClientHeight := 180;
  Blueprint.AutoScroll := False;
  Panel := TPanel.Create(Blueprint);
  Panel.Name := 'Area';
  Panel.Parent := Blueprint;
  Panel.SetBounds(0, 0, 410, 150);
  Panel.BevelOuter := bvNone;
  Panel.ShowCaption := False;
  Edit := TEdit.Create(Blueprint);
  Edit.Name := 'NameEdit';
  Edit.Parent := Panel;
  Edit.SetBounds(12, 18, 240, 28);
  Edit.AutoSize := False;
  Edit.Text := 'a';
  Button := TButton.Create(Blueprint);
  Button.Name := 'Commit';
  Button.Parent := Panel;
  Button.SetBounds(12, 60, 95, 32);
  Button.Caption := 'Commit';
  Button.OnClick := Click;
  Host := TRuneHostController.Create(nil);
end;

destructor TBehavior.Destroy;
begin
  Host.Free;
  Blueprint.Free;
  Data.Free;
  inherited
end;

procedure TBehavior.Click(Sender: TObject);
begin
  Inc(NativeClicks)
end;

procedure TBehavior.Focused(Sender: TObject);
begin
  Inc(Keys)
end;

procedure TBehavior.CloseAction(Sender: TObject; var Action: TCloseAction);
begin
  Inc(CloseBodyCalls);
  Action := caNone
end;

procedure TBehavior.KeyHandler(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  Inc(Keys);
  Key := 0
end;

procedure TBehavior.Filter(Sender: TObject; var Key: Char);
begin
  Inc(Keys);
  if Key = 'x' then
    Key := #0
end;

procedure TBehavior.PublishClose(const Marker: string);
var
  J: TJSONObject;
begin
  J := TJSONObject.Create;
  try
    J.AddPair('source_queries', TJSONNumber.Create(Queries));
    J.AddPair('controller_queries', TJSONNumber.Create(AppQueries));
    J.AddPair('source_allows', TJSONBool.Create(SourceVote));
    J.AddPair('controller_allows', TJSONBool.Create(ControllerVote));
    J.AddPair('native_alive', TJSONBool.Create(Blueprint <> nil));
    J.AddPair('close_body_calls', TJSONNumber.Create(CloseBodyCalls));
    J.AddPair('native_visible', TJSONBool.Create((Blueprint <> nil) and (Blueprint.Visible or (Blueprint.HandleAllocated and IsWindowVisible(Blueprint.Handle)))));
    TFile.WriteAllText(TPath.Combine(Output, Marker + '.json'), J.ToJSON, TEncoding.UTF8)
  finally
    J.Free
  end;
end;

procedure TBehavior.Query(Sender: TObject; var Allow: Boolean);
begin
  Inc(Queries);
  if RetireInQuery then
  begin
    FreeAndNil(Blueprint);
    Allow := True
  end
  else
    Allow := LateCloseAction or (Queries >= 2);
  SourceVote := Allow;
  PublishClose('source-' + IntToStr(Queries))
end;

procedure TBehavior.AppQuery(Sender: TObject; var Allow: Boolean);
begin
  Inc(AppQueries);
  // Removing a late native action here cannot rescind the source's earlier veto.
  if LateCloseAction and (AppQueries = 1) then
    Blueprint.OnClose := nil;
  Allow := LateCloseAction or RetireInQuery or (AppQueries <> 2);
  ControllerVote := Allow;
  PublishClose('vote-' + IntToStr(AppQueries))
end;

procedure TBehavior.RunClose;
begin
  Blueprint.OnCloseQuery := Query;
  Host.OnCloseQuery := AppQuery;
  LoadVclForm(Host, Blueprint);
  if LateCloseAction then
    Blueprint.OnClose := CloseAction;
  PublishClose('ready');
  Host.RunStandalone('Projection close ownership', 430, 180);
  PublishClose('returned');
  Host.CheckCallbackError;
  PublishClose('done')
end;

procedure TBehavior.Audit;
var
  M: TMainMenu;
  Pop: TPopupMenu;
  P: TVclRuneProjection;
  E: TRuneHostEvent;
  Bad: TComboBox;
  FailedMessage: string;
  OriginalAddress: NativeUInt;
  NewPanel: TPanel;
  J: TJSONObject;
  Before, I: Integer;
  Declared: Boolean;
  procedure Capability(const LabelName, Prop: string; ExpectRejection: Boolean = True);
  var
    Pr: TVclRuneProjection;
    C, I: Integer;
    Entry: TJSONObject;
    Hit: Boolean;
    S, Name: string;
    Mode: TRuneProjectionMode;
  begin
    for Mode := Low(TRuneProjectionMode) to High(TRuneProjectionMode) do
    begin
      Pr := TVclRuneProjection.CreateProjection(Blueprint, '', Mode);
      try
        C := Pr.DiagnosticCount;
        Hit := False;
        S := '';
        for I := 0 to C - 1 do
        begin
          if I <> 0 then
            S := S + ',';
          S := S + Pr.Diagnostics[I].PropertyName;
          if Pr.Diagnostics[I].PropertyName = Prop then
            Hit := True
        end;
        Entry := TJSONObject.Create;
        Entry.AddPair('accepted', TJSONBool.Create(C = 0));
        Entry.AddPair('properties', S);
        Entry.AddPair('correct', TJSONBool.Create((ExpectRejection and Hit) or (not ExpectRejection and (C = 0))));
        if Mode = rpmFixed then
          Name := 'fixed: '
        else
          Name := 'responsive: ';
        Data.AddPair(Name + LabelName, Entry)
      finally
        Pr.Free
      end
    end;
  end;

begin
  AuditVclPointerContract(Data);
  AuditVclActionShortcuts(Data);
  AuditVclActionUpdate(Data);
  PrepareVclProjectionLayout(Blueprint);
  Capability('stock defaults', '', False);
  P := TVclRuneProjection.CreateProjection(Blueprint);
  try
    Edit.HandleNeeded;
    Edit.OnKeyPress := Filter;
    Edit.SelStart := Length(Edit.Text);
    Edit.Perform(WM_CHAR, Ord('x'), 1);
    Need((Edit.Text = 'a') and (Keys = 1), 'actual native filter did not reject x once');
    Capability('native filter', 'OnKeyPress');
    E.ControlId := 'NameEdit';
    E.Kind := 'change';
    E.Payload := '{"text":"ax"}';
    Data.AddPair('filter_after_load_rejected', TJSONBool.Create((P.DispatchHostEvent(E) = rpdRejected) and (Edit.Text = 'a')));
  finally
    Edit.OnKeyPress := nil;
    P.Free
  end;
  Edit.OnKeyDown := KeyHandler;
  try
    Capability('edit key down', 'OnKeyDown')
  finally
    Edit.OnKeyDown := nil
  end;
  Edit.OnKeyUp := KeyHandler;
  try
    Capability('edit key up', 'OnKeyUp')
  finally
    Edit.OnKeyUp := nil
  end;
  Blueprint.KeyPreview := True;
  Blueprint.OnKeyPress := Filter;
  try
    Capability('form key preview', 'OnKeyPress')
  finally
    Blueprint.KeyPreview := False;
    Blueprint.OnKeyPress := nil
  end;
  Edit.OnEnter := Focused;
  try
    Capability('focus handler', 'OnEnter')
  finally
    Edit.OnEnter := nil
  end;
  Edit.OnExit := Focused;
  try
    Capability('focus validation', 'OnExit')
  finally
    Edit.OnExit := nil
  end;
  Edit.TabStop := False;
  try
    Capability('edit skipped from tab order', 'TabStop')
  finally
    Edit.TabStop := True
  end;
  Button.TabOrder := 0;
  try
    Capability('reordered focusable siblings', 'TabOrder')
  finally
    Button.TabOrder := 1
  end;
  Blueprint.ActiveControl := Button;
  try
    Capability('authored initial native focus', 'ActiveControl')
  finally
    Blueprint.ActiveControl := nil
  end;
  Panel.TabStop := True;
  try
    Capability('focusable container', 'TabStop')
  finally
    Panel.TabStop := False
  end;
  M := TMainMenu.Create(nil);
  try
    Need(Blueprint.Menu = nil, 'menu claimed to be unlinked was linked');
    Capability('unlinked nonvisual menu', '', False);
    Blueprint.Menu := M;
    try
      Capability('bound main menu', 'Menu')
    finally
      Blueprint.Menu := nil
    end
  finally
    M.Free
  end;
  Pop := TPopupMenu.Create(Blueprint);
  try
    Panel.PopupMenu := Pop;
    try
      Capability('ancestor popup', 'PopupMenu')
    finally
      Panel.PopupMenu := nil
    end;
    Edit.PopupMenu := Pop;
    try
      Capability('edit popup', 'PopupMenu')
    finally
      Edit.PopupMenu := nil
    end;
  finally
    Pop.Free
  end;
  Blueprint.OnClose := CloseAction;
  try
    Capability('close action is not query', 'OnClose')
  finally
    Blueprint.OnClose := nil
  end;
  Blueprint.OnCloseQuery := Query;
  try
    Capability('supported source veto', '', False);
    Need(Queries = 0, 'snapshot ran CloseQuery')
  finally
    Blueprint.OnCloseQuery := nil
  end;
  Bad := TComboBox.Create(Blueprint);
  try
    Bad.Parent := Blueprint;
    Bad.Name := 'FormatPicker';
    Bad.Text := 'PRIVATE:DO-NOT-DISCLOSE';
    Edit.PasswordChar := '*';
    Edit.Text := 'PRIVATE:PROTECTED-TEXT';
    try
      FailedMessage := '';
      try
        LoadVclForm(Host, Blueprint)
      except
        on X: ERuneSerializationError do
          FailedMessage := X.Message
      end;
      Data.AddPair('actionable_safe_diagnostic', TJSONBool.Create((Pos('FormatPicker', FailedMessage) > 0) and (Pos('TComboBox', FailedMessage) > 0) and (Pos('NameEdit', FailedMessage) > 0) and
        (Pos('PasswordChar', FailedMessage) > 0) and (Pos('PRIVATE:PROTECTED-TEXT', FailedMessage) = 0) and (Pos('PRIVATE:DO-NOT-DISCLOSE', FailedMessage) = 0)));
    finally
      Edit.PasswordChar := #0;
      Edit.Text := 'a'
    end;
  finally
    Bad.Free
  end;
  P := TVclRuneProjection.CreateProjection(Blueprint);
  try
    NewPanel := TPanel.Create(Blueprint);
    NewPanel.Parent := Blueprint;
    NewPanel.BevelOuter := bvNone;
    NewPanel.ShowCaption := False;
    Edit.Parent := NewPanel;
    Button.Parent := NewPanel;
    FreeAndNil(Panel);
    NewPanel.Name := 'Area';
    E.ControlId := 'Commit';
    E.Kind := 'press';
    E.Payload := '{}';
    Before := NativeClicks;
    Data.AddPair('same_index_replaced_ancestor_rejected', TJSONBool.Create((P.DispatchHostEvent(E) = rpdRejected) and (NativeClicks = Before)));
  finally
    P.Free
  end;
  Panel := NewPanel;
  P := TVclRuneProjection.CreateProjection(Blueprint);
  try
    E.ControlId := 'Commit';
    E.Kind := 'press';
    E.Payload := '{}';
    Before := NativeClicks;
    Panel.Name := 'RenamedArea';
    Data.AddPair('renamed_ancestor_rejected', TJSONBool.Create((P.DispatchHostEvent(E) = rpdRejected) and (NativeClicks = Before)));
    Panel.Name := 'Area';
    Edit.Parent := Blueprint;
    Button.Parent := Blueprint;
    OriginalAddress := NativeUInt(Panel);
    FreeAndNil(Panel);
    Panel := TPanel.Create(Blueprint);
    Panel.Name := 'Area';
    Panel.Parent := Blueprint;
    Panel.BevelOuter := bvNone;
    Panel.ShowCaption := False;
    Edit.Parent := Panel;
    Button.Parent := Panel;
    Data.AddPair('ancestor_was_freed_before_replacement', TJSONBool.Create((P.DispatchHostEvent(E) = rpdRejected) and (NativeClicks = Before)));
    TFile.WriteAllText(TPath.Combine(Output, 'allocator.txt'), BoolToStr(OriginalAddress = NativeUInt(Panel), True), TEncoding.ASCII);
  finally
    P.Free
  end;
  Need((Keys = 1) and (CloseBodyCalls = 0), 'introspection invoked a source handler');
  Data.AddPair('filter_verified_with_real_wm_char', TJSONBool.Create(True));
  TFile.WriteAllText(TPath.Combine(Output, 'audit.json'), Data.ToJSON, TEncoding.UTF8);
  // Writing the complete matrix before returning failure also makes this a useful pre-fix witness.
  for I := 0 to Data.Count - 1 do
  begin
    if Data.Pairs[I].JsonValue is TJSONObject then
    begin
      J := TJSONObject(Data.Pairs[I].JsonValue);
      Declared := J.GetValue('correct').AsType<Boolean>
    end
    else
      Declared := Data.Pairs[I].JsonValue.AsType<Boolean>;
    Need(Declared, 'failed: ' + Data.Pairs[I].JsonString.Value);
  end;
end;

var
  Test: TBehavior;
  Mode, OutDir: string;

begin
  ExitCode := 1;
  OutDir := '';
  try
    Need(ParamCount = 2, 'Usage: ProjectionVclBehavior MODE OUTPUT');
    Mode := ParamStr(1);
    OutDir := ExpandFileName(ParamStr(2));
    ForceDirectories(OutDir);
    Application.Initialize;
    Application.ShowMainForm := False;
    if (Mode = '--hover-native') or (Mode = '--hover-fixed') or (Mode = '--hover-responsive') or (Mode = '--hover-measured') then
      VerifyVclPointerGeometry(Mode, OutDir)
    else if (Mode = '--document-hybrid') or (Mode = '--document-fixed') or (Mode = '--document-responsive') then
      RunMigrationDocument(Mode, OutDir)
    else
    begin
      Need((Mode = '--audit') or (Mode = '--close') or (Mode = '--close-retire') or (Mode = '--close-late-action'), 'Unknown mode: ' + Mode);
      Test := TBehavior.Create(OutDir);
      try
        Test.RetireInQuery := Mode = '--close-retire';
        Test.LateCloseAction := Mode = '--close-late-action';
        if Mode = '--audit' then
          Test.Audit
        else
          Test.RunClose;
      finally
        Test.Free
      end;
    end;
    ExitCode := 0;
  except
    on E: Exception do
      if OutDir <> '' then
        TFile.WriteAllText(TPath.Combine(OutDir, 'failure.txt'), E.ClassName + ': ' + E.Message, TEncoding.UTF8)
  end;

end.
