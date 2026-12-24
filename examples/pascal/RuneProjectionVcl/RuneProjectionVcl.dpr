// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionVcl;
{$APPTYPE GUI}
{$R *.res}

uses Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Generics.Collections, System.JSON, System.IOUtils, System.Math,
  Vcl.Forms, Vcl.Controls, Vcl.ExtCtrls, Vcl.StdCtrls, ProjectionVclFixture, VclToRuneJson,
  RuneErrors, RuneBridge, RuneProjection, RuneHostController;

type
  TProof = class
    Form: TProjectionVclForm;
    Projection: TVclRuneProjection;
    Controller: TRuneHostController;
    Output, Stage: string;
    LayoutMode: TRuneProjectionMode;
    SnapshotTests: Boolean;
    Emitted: Integer;
    BaseEdit, BaseToggle: Integer;
    constructor Create(const AOutput: string);
    destructor Destroy; override;
    procedure Publish;
    procedure RecordState;
    procedure ModelChanged(Sender: TObject);
    procedure SelfTest;
    procedure GUi;
  end;

procedure Need(X: Boolean; const Reason: string);
begin
  if not X then
    raise Exception.Create(Reason)
end;

procedure TProof.ModelChanged(Sender: TObject);
begin
  // A normal authored VCL model notification. No parsing or forwarding of native Rune events.
  Inc(Emitted);
  Controller.SetText('Details', Form.Details.Caption);
  RecordState;
end;

constructor TProof.Create(const AOutput: string);
begin
  inherited Create;
  Output := AOutput;
  Form := TProjectionVclForm.Create(nil); // VCL loads the linked, trusted DFM resource normally.
  Need((Form.Draft <> nil) and (Form.Draft.Parent = Form.Body), 'compiled DFM children did not load');
  Need(not Form.Visible and (Form.Shows = 0), 'source form was shown on construction');
  BaseEdit := Form.Edits;
  BaseToggle := Form.Toggles;
  Controller := TRuneHostController.Create(nil);
end;

destructor TProof.Destroy;
begin
  if Form <> nil then
    Form.OnModelChanged := nil;
  Controller.Free;
  Projection.Free;
  Form.Free;
  inherited
end;

procedure TProof.RecordState;
var
  J: TJSONObject;
begin
  if Output = '' then
    Exit; // A normal interactive run never emits acceptance artifacts.
  J := TJSONObject.Create;
  try
    if LayoutMode = rpmResponsive then
      J.AddPair('layout', 'responsive')
    else
      J.AddPair('layout', 'fixed');
    J.AddPair('title', Form.Draft.Text);
    J.AddPair('status', Form.Details.Caption);
    J.AddPair('checked', TJSONBool.Create(Form.Included.Checked));
    J.AddPair('edits', TJSONNumber.Create(Form.Edits - BaseEdit));
    J.AddPair('toggles', TJSONNumber.Create(Form.Toggles - BaseToggle));
    J.AddPair('applies', TJSONNumber.Create(Form.Applies));
    J.AddPair('events', TJSONNumber.Create(Emitted));
    J.AddPair('forbidden', TJSONNumber.Create(Form.Forbidden));
    J.AddPair('vcl_shows', TJSONNumber.Create(Form.Shows));
    J.AddPair('vcl_window_visible', TJSONBool.Create(Form.Visible or (Form.HandleAllocated and IsWindowVisible(Form.Handle))));
    J.AddPair('dpi', TJSONNumber.Create(Form.CurrentPPI));
    J.AddPair('thread', TJSONNumber.Create(Int64(GetCurrentThreadId)));
    TFile.WriteAllText(TPath.Combine(Output, 'state.json'), J.ToJSON, TEncoding.UTF8);
  finally
    J.Free
  end;
end;

procedure TProof.Publish;
begin
  // One SDK call couples the current projection and the native event generation.
  if LayoutMode = rpmResponsive then
    PrepareVclProjectionLayout(Form);
  LoadVclForm(Controller, Form, '', LayoutMode);
  Form.OnModelChanged := ModelChanged;
  if SnapshotTests then
  begin
    FreeAndNil(Projection);
    Projection := TVclRuneProjection.CreateProjection(Form)
  end;
  if Output <> '' then
    TFile.WriteAllText(TPath.Combine(Output, 'scene.json'), SerializeVclFormToRuneJson(Form, '', LayoutMode), TEncoding.UTF8);
  RecordState
end;

function FindNode(J: TJSONObject; const Name: string): TJSONObject;
var
  N: TJSONValue;
  V: TJSONValue;
begin
  if (J.GetValue('name') <> nil) and (J.GetValue('name').Value = Name) then
    Exit(J);
  V := J.GetValue('children');
  if V is TJSONArray then
    for N in TJSONArray(V) do
    begin
      Result := FindNode(TJSONObject(N), Name);
      if Result <> nil then
        Exit
    end;
  Result := nil;
end;

function Num(J: TJSONObject; const N: string): Double;
begin
  Result := (J.GetValue(N) as TJSONNumber).AsDouble
end;

procedure TProof.SelfTest;
var
  Node, Root: TJSONObject;
  Source, S: string;
  P, Isolated: TVclRuneProjection;
  B, Another: TButton;
  A: TEdit;
  Dummy: TComboBox;
  H: PRuneHost;
  Lease: TRuneHostLease;
  X0, Y0, W0, H0, Tone, OriginalDpi, I: Integer;
  AnonymousId: string;
  O1, O2: TComponent;
  Dir: UTF8String;
  procedure Step(const Value: string);
  begin
    Stage := Value
  end;
  procedure NormalSnapshot;
  begin
    P := TVclRuneProjection.CreateProjection(Form);
    try
      Source := P.ToJson;
      Need(Source = SerializeVclFormToRuneJson(Form), 'simple serialization disagrees with retained projection');
      Root := TJSONObject.ParseJSONValue(Source) as TJSONObject;
      try
        Need(Root <> nil, 'invalid output JSON');
        Node := FindNode(Root, 'Draft');
        Need(Node <> nil, 'no edit');
        Need(Abs(Num(Node, 'x') - Form.Draft.Left * 96.0 / Form.Body.PixelsPerInch) < 0.0001, 'nested x scale');
        Need(Abs(Num(Node, 'y') - Form.Draft.Top * 96.0 / Form.Body.PixelsPerInch) < 0.0001, 'nested y scale');
        Need((Abs(Num(Node, 'x') - 16) < 1.0) and (Abs(Num(Node, 'y') - 42) < 1.0), 'DFM adaptive coordinate did not return to its reference DIP position');
        Need(Abs(Num(Node, 'w') - Form.Draft.Width * 96.0 / Form.Body.PixelsPerInch) < 0.0001, 'nested width scale');
        Need(Abs(Num(Root, 'w') - Form.ClientWidth * 96.0 / Form.PixelsPerInch) < 0.0001, 'form width scale');
        Need(Assigned(FindNode(Root, 'HiddenButton')) and Assigned(FindNode(Root, 'BlockedButton')), 'missing declared descendants');
        Need(FindNode(Root, 'HiddenGroup').GetValue('visible').Value = 'false', 'hidden local flag');
        Need(FindNode(Root, 'DisabledGroup').GetValue('enabled').Value = 'false', 'disabled local flag');
        Need(FindNode(Root, 'HiddenButton').GetValue('visible').Value = 'true', 'hidden parent erased local flag');
        Need(FindNode(Root, 'BlockedButton').GetValue('enabled').Value = 'true', 'disabled parent erased local flag');
        Need(Assigned(FindNode(Root, 'Draft').GetValue('max_length')), 'edit maximum missing');
      finally
        Root.Free
      end;
    finally
      P.Free
    end
  end;
  procedure MustReject(const Clue: string);
  var
    Q: TVclRuneProjection;
    I: Integer;
    Raised: Boolean;
  begin
    Q := TVclRuneProjection.CreateProjection(Form);
    try
      Raised := False;
      try
        S := Q.ToJson
      except
        on E: ERuneSerializationError do
        begin
          Raised := True;
          Need(Pos('private-fixture-sentinel', E.Message) = 0, 'rejection leaked secret');
        end
      end;
      Need(Raised and (Q.DiagnosticCount > 0), 'rejection missing: ' + Clue);
      for I := 0 to Q.DiagnosticCount - 1 do
        Need(Pos('private-fixture-sentinel', Q.Diagnostics[I].MessageText) = 0, 'diagnostic leaked secret')
    finally
      Q.Free
    end
  end;

begin
  Step('layout-DPI and serialization');
  OriginalDpi := Form.PixelsPerInch;
  Need(OriginalDpi > 0, 'no form DPI');
  X0 := Form.Draft.Left;
  Y0 := Form.Draft.Top;
  W0 := Form.Draft.Width;
  H0 := Form.Draft.Height;
  Tone := Form.Edits;
  NormalSnapshot;
  Need((X0 = Form.Draft.Left) and (Y0 = Form.Draft.Top) and (W0 = Form.Draft.Width) and (H0 = Form.Draft.Height) and (Tone = Form.Edits), 'measurement mutated hidden blueprint');
  Form.ScaleForPPI(192);
  Need(Form.PixelsPerInch = 192, 'VCL failed requested real DPI scale');
  NormalSnapshot;
  Form.ScaleForPPI(96);
  Need(Form.PixelsPerInch = 96, 'VCL failed second real DPI scale');
  NormalSnapshot;
  Form.ScaleForPPI(OriginalDpi);
  NormalSnapshot;
  Step('unsupported class');
  Dummy := TComboBox.Create(Form);
  try
    Dummy.Name := 'Unsupported';
    Dummy.Parent := Form.HiddenGroup;
    MustReject('unsupported class')
  finally
    Dummy.Free
  end;
  Step('published protected edit');
  A := TEdit.Create(Form);
  try
    A.Name := 'Protected';
    A.Parent := Form.HiddenGroup;
    A.PasswordChar := '*';
    A.Text := 'private-fixture-sentinel';
    MustReject('protected text')
  finally
    A.Free
  end;
  Step('native protected edit');
  A := TEdit.Create(Form);
  try
    A.Name := 'RuntimeProtected';
    A.Parent := Form.HiddenGroup;
    A.HandleNeeded;
    SendMessage(A.Handle, EM_SETPASSWORDCHAR, Ord('*'), 0);
    A.Text := 'private-fixture-sentinel';
    Need(A.PasswordChar = #0, 'runtime mask test accidentally set the published property');
    MustReject('runtime protected edit');
  finally
    A.Free
  end;
  Step('button behavior');
  Form.Apply.Default := True;
  try
    MustReject('default button must not degrade to press')
  finally
    Form.Apply.Default := False
  end;
  Form.Apply.Caption := '&Apply';
  try
    MustReject('native mnemonic must not be silently dropped')
  finally
    Form.Apply.Caption := 'Apply'
  end;
  Step('caption escaping');
  Form.Heading.Caption := 'R&&D';
  try
    P := TVclRuneProjection.CreateProjection(Form);
    try
      Root := TJSONObject.ParseJSONValue(P.ToJson) as TJSONObject;
      try
        Need(FindNode(Root, 'Heading').GetValue('text').Value = 'R&D', 'escaped mnemonic character was not displayed literally')
      finally
        Root.Free
      end;
    finally
      P.Free
    end;
  finally
    Form.Heading.Caption := 'Compiled VCL form rendered by Rune'
  end;
  Step('duplicate source names');
  O1 := TComponent.Create(nil);
  O2 := TComponent.Create(nil);
  try
    B := TButton.Create(O1);
    B.Name := 'Duplicate';
    B.Parent := Form.Body;
    Another := TButton.Create(O2);
    Another.Name := 'dUPLICATE';
    Another.Parent := Form.DisabledGroup;
    MustReject('ambiguous controls')
  finally
    O1.Free;
    O2.Free
  end;
  Form.Included.AllowGrayed := True;
  try
    MustReject('tri-state')
  finally
    Form.Included.AllowGrayed := False
  end;
  Step('scoped identity/lifetime');
  B := TButton.Create(nil);
  try
    B.Parent := Form.Body;
    Isolated := TVclRuneProjection.CreateProjection(Form, 'FrameOne');
    try
      S := Isolated.ToJson;
      Need(Pos('FrameOne/Draft', S) > 0, 'scoped exact named identity');
      I := Isolated.FindWireId('FrameOne/Draft');
      Need((I >= 0) and (Isolated.SourceInfo(I).SourceName = 'Draft') and (Isolated.FindWireId('frameone/Draft') = -1), 'public provenance map lost exact identity');
      Need(Pos('FrameOne/@', S) > 0, 'anonymous identity not encoded');
      Need(S = Isolated.ToJson, 'IDs not deterministic');
      Root := TJSONObject.ParseJSONValue(S) as TJSONObject;
      try
        Node := FindNode(Root, 'FrameOne/Body');
        Need(Node <> nil, 'missing scoped projected body');
        AnonymousId := '';
        for I := 0 to (Node.GetValue('children') as TJSONArray).Count - 1 do
        begin
          S := ((Node.GetValue('children') as TJSONArray).Items[I] as TJSONObject).GetValue('name').Value;
          if Pos('FrameOne/@', S) = 1 then
            AnonymousId := S;
        end;
      finally
        Root.Free
      end;
      Need(AnonymousId <> '', 'no anonymous ID');
      B.Parent := Form;
      Need(not Isolated.DispatchRuneEvent(AnonymousId, 'press', '{}'), 'anonymous target moved after snapshot');
      Another := Form.Apply;
      Another.Name := 'RenamedApply';
      try
        Need(not Isolated.DispatchRuneEvent('FrameOne/Apply', 'press', '{}'), 'renamed target dispatched')
      finally
        Another.Name := 'Apply'
      end;
      FreeAndNil(B);
      Need(not Isolated.DispatchRuneEvent(AnonymousId, 'press', '{}'), 'freed target dispatched')
    finally
      Isolated.Free
    end;
  finally
    B.Free
  end;

  Step('named target reparent');
  B := TButton.Create(nil);
  try
    B.Name := 'NamedMoved';
    B.Parent := Form.Body;
    B.OnClick := Form.ForbiddenClick;
    Isolated := TVclRuneProjection.CreateProjection(Form);
    try
      B.Parent := Form;
      Need(not Isolated.DispatchRuneEvent('NamedMoved', 'press', '{}'), 'reparented named target dispatched during stale tree');
    finally
      Isolated.Free
    end;
  finally
    B.Free
  end;
  Publish;
  Step('typed dispatch false cases');
  Need(not Projection.DispatchRuneEvent('HiddenButton', 'press', '{}'), 'hidden target dispatched');
  Need(not Projection.DispatchRuneEvent('BlockedButton', 'press', '{}'), 'disabled target dispatched');
  Need(not Projection.DispatchRuneEvent('draft', 'change', '{"text":"wrong case"}'), 'wire lookup was not exact');
  Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":5}'), 'invalid edit payload accepted');
  Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":"x\ny"}'), 'single-line accepted newline');
  Form.Draft.ReadOnly := True;
  try
    Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":"forbidden"}'), 'readonly edit accepted')
  finally
    Form.Draft.ReadOnly := False
  end;
  Step('invalid event Unicode');
  Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":"\uD800"}'), 'unpaired escaped surrogate accepted');
  Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":"' + #$D800 + '"}'), 'unpaired literal surrogate accepted');
  Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":"a","text":"b"}'), 'ambiguous duplicate text accepted');
  Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":"\u0000"}'), 'escaped NUL accepted');
  Form.Draft.NumbersOnly := True;
  try
    Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":"not numeric"}'), 'mutated numeric filter ignored')
  finally
    Form.Draft.NumbersOnly := False
  end;
  Step('fresh control filter');
  Form.Draft.CharCase := ecUpperCase;
  try
    Need(not Projection.DispatchRuneEvent('Draft', 'change', '{"text":"source sent lowercase"}'), 'mutated case filter ignored')
  finally
    Form.Draft.CharCase := ecNormal
  end;
  Step('controller/ABI');
  Need(Form.Edits = Tone, 'validation dispatched spurious edit events');
  // Test-only: headless rendering and low-level edit input borrow this same controller host.
  H := Controller.BeginAttach(Lease);
  try
    Need(rune_bridge_press(H, 'HiddenButton') <> 0, 'Rune host accepted invisible descendant');
    Need(rune_bridge_press(H, 'BlockedButton') <> 0, 'Rune host accepted disabled descendant');
    Dir := UTF8Encode(TPath.Combine(Output, 'before.png'));
    CheckRune('standalone Rune headless reference', rune_bridge_render_headless_png(H, 510, 300, PAnsiChar(Dir)));
    CheckRune('real Rune input ABI', rune_bridge_edit_input(H, 'Draft', PAnsiChar(UTF8String('ABI round trip')), 14));
    Controller.CheckCallbackError;
    Need((Form.Draft.Text = 'ABI round trip') and (Form.Edits - BaseEdit = 1), 'typed native OnChange did not fire exactly once: ' + IntToStr(Form.Edits - BaseEdit));
    Need(Projection.DispatchRuneEvent('Draft', 'change', '{"text":"ABI round trip"}') and (Form.Edits - BaseEdit = 1), 'duplicate edit callback');
    Need(Projection.DispatchRuneEvent('Included', 'change', '{"checked":true}') and (Form.Toggles - BaseToggle = 1), 'typed native checkbox did not fire once');
    Need(Projection.DispatchRuneEvent('Included', 'change', '{"checked":true}') and (Form.Toggles - BaseToggle = 1), 'duplicate check notification');
    Controller.Press('Apply');
    Controller.CheckCallbackError;
    Need((Form.Applies = 1) and (Form.Details.Caption = 'Applied: ABI round trip'), 'bound authored VCL handler failed');
    Dir := UTF8Encode(TPath.Combine(Output, 'after.png'));
    CheckRune('standalone updated reference', rune_bridge_render_headless_png(H, 510, 300, PAnsiChar(Dir)));
  finally
    Controller.EndAttach(Lease)
  end;
  Need((Form.Shows = 0) and not Form.Visible and (Form.Forbidden = 0), 'native UI was shown or a blocked handler ran');
  RecordState;
  TFile.WriteAllText(TPath.Combine(Output, 'selftest.txt'), 'PASS: real compiled DFM; reference 96/192 DPI; checked properties, safety bounds and actual typed callbacks.', TEncoding.UTF8)
end;

procedure TProof.Gui;
begin
  Publish;
  Controller.RunStandalone('VCL DFM projected by Rune', 510, 300);
  Controller.CheckCallbackError;
  Need((Form.Shows = 0) and not Form.Visible, 'native form became visible');
  RecordState
end;

var
  A: TProof;
  OutDir, Option: string;
  SelfTest, HasLayout, HasRun: Boolean;
  Mode: TRuneProjectionMode;
  Index: Integer;

begin
  ExitCode := 1;
  OutDir := '';
  SelfTest := False;
  HasLayout := False;
  HasRun := False;
  Mode := rpmResponsive;
  try
    Index := 1;
    while Index <= ParamCount do
    begin
      Option := ParamStr(Index);
      if (Option = '--fixed') or (Option = '--responsive') then
      begin
        Need(not HasLayout, 'Choose only one layout mode');
        HasLayout := True;
        if Option = '--fixed' then
          Mode := rpmFixed
        else
          Mode := rpmResponsive;
      end
      else if (Option = '--self-test') or (Option = '--gui') then
      begin
        Need(not HasRun and (Index < ParamCount), 'Choose one run mode and its output directory');
        HasRun := True;
        SelfTest := Option = '--self-test';
        Inc(Index);
        Need((ParamStr(Index) <> '') and (Copy(ParamStr(Index), 1, 2) <> '--'), 'Missing output directory');
        OutDir := ExpandFileName(ParamStr(Index));
      end
      else
        raise Exception.Create('Usage: RuneProjectionVcl [--fixed|--responsive] [--self-test|--gui OUTPUT_DIRECTORY]');
      Inc(Index);
    end;
    if OutDir <> '' then
      ForceDirectories(OutDir);
    Application.Initialize;
    Application.ShowMainForm := False;
    A := TProof.Create(OutDir);
    try
      A.SnapshotTests := SelfTest;
      A.LayoutMode := Mode;
      try
        if SelfTest then
          A.SelfTest
        else
          A.Gui
      except
        on E: Exception do
          raise Exception.Create(A.Stage + ': ' + E.ClassName + ': ' + E.Message)
      end;
    finally
      A.Free
    end;
    ExitCode := 0;
  except
    on E: Exception do
    begin
      if OutDir <> '' then
        TFile.WriteAllText(TPath.Combine(OutDir, 'failure.txt'), E.ClassName + ': ' + E.Message, TEncoding.UTF8)
      else if ParamCount = 0 then
        Application.ShowException(E);
    end
  end;

end.
