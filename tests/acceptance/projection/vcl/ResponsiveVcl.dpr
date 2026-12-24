// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program ResponsiveVcl;
{$APPTYPE GUI}
{$R *.res}

uses Winapi.Windows, System.Classes, System.SysUtils, System.Types, System.JSON, System.IOUtils,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, ResponsiveVclFixture,
  VclToRuneJson, RuneProjection, RuneHostController, RuneTheme, RuneErrors;

type
  TControlAccess = class(TControl);

  TRun = class
    Form: TResponsiveBlueprint;
    Controller: TRuneHostController;
    Output: string;
    BaseEdits, Fallbacks, NativeLayoutCallbacks: Integer;
    CounterA, CounterB, ExplicitCalls: Integer;
    procedure OriginClick(Sender: TObject);
    procedure ExplicitRoute(Sender: TObject; const E: TRuneHostEvent);
    procedure GenerationChecks;
    procedure Veto(Sender: TObject; var NewWidth, NewHeight: Integer; var Resize: Boolean);
    procedure Sized(Sender: TObject);
    constructor Create(const OutDir: string; PPI: Integer);
    destructor Destroy; override;
    procedure WriteJson(const Name: string; J: TJSONValue);
    procedure State(Sender: TObject);
    procedure Unclaimed(Sender: TObject; const E: TRuneHostEvent);
    procedure ResizeTo(W, H: Integer);
    procedure Oracle;
    procedure Checks;
    procedure Gui;
  end;

procedure Need(Value: Boolean; const Msg: string);
begin
  if not Value then
    raise Exception.Create(Msg)
end;

procedure TRun.WriteJson(const Name: string; J: TJSONValue);
begin
  try
    if Output <> '' then
      TFile.WriteAllText(TPath.Combine(Output, Name), J.ToJSON, TEncoding.UTF8)
  finally
    J.Free
  end;
end;

procedure TRun.Veto(Sender: TObject; var NewWidth, NewHeight: Integer; var Resize: Boolean);
begin
  Inc(NativeLayoutCallbacks)
end;

procedure TRun.Sized(Sender: TObject);
begin
  Inc(NativeLayoutCallbacks)
end;

constructor TRun.Create(const OutDir: string; PPI: Integer);
var
  Pre: TVclRuneProjection;
  Pending, Declared, After: Boolean;
  W0, ResizeCount: Integer;
  J: TJSONObject;
begin
  inherited Create;
  Output := OutDir;
  Form := TResponsiveBlueprint.Create(nil);
  Need(Assigned(Form.StretchEdit) and (Form.StretchEdit.Parent = Form.Canvas), 'trusted compiled DFM did not load');
  Form.HandleNeeded;
  Form.ScaleForPPI(PPI);
  Need(Form.PixelsPerInch = PPI, 'source layout PPI not applied');
  ResizeTo(840, 560);
  Pending := not Form.Canvas.HandleAllocated;
  W0 := Form.StretchEdit.Width;
  ResizeCount := NativeLayoutCallbacks;
  Pre := TVclRuneProjection.CreateProjection(Form, '', rpmResponsive);
  try
    Declared := Pre.DiagnosticCount > 0
  finally
    Pre.Free
  end;
  Need((not Pending) or Declared, 'unprepared nested source produced apparently valid geometry');
  Need((not Pending) or not Form.Canvas.HandleAllocated, 'read-only snapshot unexpectedly realized native clients');
  Need(NativeLayoutCallbacks = ResizeCount, 'serializer executed a sizing callback');
  Form.Canvas.OnResize := Sized;
  try
    PrepareVclProjectionLayout(Form)
  finally
    Form.Canvas.OnResize := nil
  end;
  After := Form.Canvas.HandleAllocated;
  Need(After, 'container client not realized');
  BaseEdits := Form.Edits;
  J := TJSONObject.Create;
  J.AddPair('canvas_pending_before', TJSONBool.Create(Pending));
  J.AddPair('declined_before', TJSONBool.Create(Declared));
  J.AddPair('client_realized_after', TJSONBool.Create(After));
  J.AddPair('edit_width_before', TJSONNumber.Create(W0));
  J.AddPair('edit_width_after', TJSONNumber.Create(Form.StretchEdit.Width));
  J.AddPair('explicit_native_sizing_callbacks', TJSONNumber.Create(NativeLayoutCallbacks - ResizeCount));
  J.AddPair('native_shows', TJSONNumber.Create(Form.Shows));
  WriteJson('preparation.json', J);
  Need(not IsWindowVisible(Form.Handle) and not Form.Visible and (Form.Shows = 0), 'native blueprint appeared');
  Form.OnWitness := State;
  Controller := TRuneHostController.Create(nil);
  Controller.OnControlEvent := Unclaimed;
end;

destructor TRun.Destroy;
begin
  Controller.Free;
  Form.Free;
  inherited
end;

procedure TRun.ResizeTo(W, H: Integer);
var
  X, Y: Integer;
begin
  X := MulDiv(W, Form.PixelsPerInch, 96);
  Y := MulDiv(H, Form.PixelsPerInch, 96);
  Form.SetBounds(Form.Left, Form.Top, Form.Width + X - Form.ClientWidth, Form.Height + Y - Form.ClientHeight);
  Form.Realign;
  Need((Form.ClientWidth = X) and (Form.ClientHeight = Y), Format('VCL native client size mismatch, wanted %dx%d got %dx%d', [X, Y, Form.ClientWidth, Form.ClientHeight]));
end;

procedure TRun.State(Sender: TObject);
var
  J: TJSONObject;
begin
  J := TJSONObject.Create;
  J.AddPair('text', Form.StretchEdit.Text);
  J.AddPair('edits', TJSONNumber.Create(Form.Edits - BaseEdits));
  J.AddPair('source_shows', TJSONNumber.Create(Form.Shows));
  J.AddPair('fallbacks', TJSONNumber.Create(Fallbacks));
  J.AddPair('source_visible', TJSONBool.Create(Form.Visible or IsWindowVisible(Form.Handle)));
  WriteJson('state.json', J);
end;

procedure TRun.Unclaimed(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(Fallbacks);
  State(nil)
end;

function PointPair(A, B: Integer): TJSONArray;
begin
  Result := TJSONArray.Create;
  Result.Add(A);
  Result.Add(B)
end;

procedure TRun.Oracle;
const
  W: array [0 .. 3] of Integer = (840, 960, 764, 840);
  H: array [0 .. 3] of Integer = (560, 494, 640, 560);
var
  J, One, Entry: TJSONObject;
  States, Nodes, Box: TJSONArray;
  I, K: Integer;
  C: TControl;
  Local, Origin: TPoint;
begin
  J := TJSONObject.Create;
  J.AddPair('ppi', TJSONNumber.Create(Form.PixelsPerInch));
  J.AddPair('shown', TJSONNumber.Create(Form.Shows));
  States := TJSONArray.Create;
  J.AddPair('states', States);
  for K := 0 to 3 do
  begin
    ResizeTo(W[K], H[K]);
    One := TJSONObject.Create;
    States.Add(One);
    One.AddPair('dip', PointPair(W[K], H[K]));
    One.AddPair('px', PointPair(Form.ClientWidth, Form.ClientHeight));
    Origin := Form.ClientToScreen(Point(0, 0));
    Nodes := TJSONArray.Create;
    One.AddPair('nodes', Nodes);
    // Actual native bounds. No anchor/docking formula or JSON geometry is used by the oracle.
    for I := 0 to Form.ComponentCount - 1 do
      if (Form.Components[I] is TButton) or (Form.Components[I] is TEdit) then
      begin
        C := TControl(Form.Components[I]);
        Local := C.Parent.ClientToScreen(Point(C.Left, C.Top));
        Dec(Local.X, Origin.X);
        Dec(Local.Y, Origin.Y);
        Entry := TJSONObject.Create;
        Nodes.Add(Entry);
        Entry.AddPair('id', C.Name);
        Entry.AddPair('class', C.ClassName);
        Box := TJSONArray.Create;
        Box.Add(Local.X);
        Box.Add(Local.Y);
        Box.Add(Local.X + C.Width);
        Box.Add(Local.Y + C.Height);
        Entry.AddPair('box', Box);
      end;
  end;
  Need((Form.Shows = 0) and not IsWindowVisible(Form.Handle), 'hidden oracle shown');
  WriteJson('oracle.json', J);
end;

procedure TRun.Checks;
var
  S: string;
  A: TAnchors;
  NCallbacks: Integer;
  P: TVclRuneProjection;
  E: TRuneHostEvent;
  Temp: TButton;
  procedure Expect(const PropertyName: string);
  var
    N: Integer;
    Found: Boolean;
  begin
    P := TVclRuneProjection.CreateProjection(Form, '', rpmResponsive);
    try
      Found := False;
      for N := 0 to P.DiagnosticCount - 1 do
        if P.Diagnostics[N].PropertyName = PropertyName then
          Found := True;
      Need(Found, 'missing fail-closed diagnostic for ' + PropertyName);
      try
        P.ToJson;
        Need(False, 'published invalid ' + PropertyName)
      except
        on ERuneSerializationError do;
      end;
    finally
      P.Free
    end
  end;

begin
  S := SerializeVclFormToRuneJson(Form);
  Need(Pos('fmx_layout', S) = 0, 'fixed projection wire changed');
  P := TVclRuneProjection.CreateProjection(Form, '', rpmResponsive);
  try
    S := P.ToJson;
    Need(Pos('"fmx_layout":true', S) > 0, 'root has no responsive metadata');
    E.ControlId := 'StretchEdit';
    E.Kind := 'change';
    E.Payload := '{"text":17}';
    Need(P.DispatchHostEvent(E) = rpdRejected, 'invalid edit was unclaimed');
    E.Kind := 'hover';
    Need(P.DispatchHostEvent(E) = rpdUnclaimed, 'unrelated edit kind claimed');
    E.Kind := 'change';
    E.ControlId := 'Foreign';
    Need(P.DispatchHostEvent(E) = rpdUnclaimed, 'unknown claimed');
    E.ControlId := 'Anchor00';
    E.Kind := 'press';
    E.Payload := 'not JSON';
    Need(P.DispatchHostEvent(E) = rpdRejected, 'malformed press accepted');
    E.Payload := '{}junk';
    Need(P.DispatchHostEvent(E) = rpdRejected, 'press accepted trailing bytes');
    E.Payload := '[1]';
    Need(P.DispatchHostEvent(E) = rpdRejected, 'array press accepted');
    E.Payload := 'null';
    Need(P.DispatchHostEvent(E) = rpdRejected, 'null press accepted');
    E.Payload := '{"action":"bogus"}';
    Need(P.DispatchHostEvent(E) = rpdRejected, 'foreign press property accepted');
    E.Payload := StringOfChar(' ', RuneProjectionMaxBytes + 1);
    Need(P.DispatchHostEvent(E) = rpdRejected, 'oversized press accepted');
    E.Payload := ' { } ';
    Need(P.DispatchHostEvent(E) = rpdHandled, 'valid empty object unhandled');
  finally
    P.Free
  end;
  Temp := TButton.Create(Form);
  try
    Temp.Parent := Form.Canvas;
    Temp.Name := 'RetiredTarget';
    P := TVclRuneProjection.CreateProjection(Form);
    try
      FreeAndNil(Temp);
      E.ControlId := 'RetiredTarget';
      E.Kind := 'press';
      E.Payload := '{}';
      Need(P.DispatchHostEvent(E) = rpdRejected, 'retired claim lost')
    finally
      P.Free
    end;
  finally
    Temp.Free
  end;
  NCallbacks := NativeLayoutCallbacks;
  Form.OnResize := Sized;
  try
    Expect('OnResize')
  finally
    Form.OnResize := nil
  end;
  TControlAccess(Form.StretchEdit).OnCanResize := Veto;
  try
    Expect('OnCanResize')
  finally
    TControlAccess(Form.StretchEdit).OnCanResize := nil
  end;
  Need(NativeLayoutCallbacks = NCallbacks, 'read-only rejection executed the custom handler');
  A := Form.Anchor00.Anchors;
  Form.Anchor00.Anchors := [akLeft];
  try
    Expect('Anchors')
  finally
    Form.Anchor00.Anchors := A
  end;
  Form.Anchor01.Constraints.MinWidth := 8;
  try
    Expect('Constraints')
  finally
    Form.Anchor01.Constraints.MinWidth := 0
  end;
  Form.Anchor20.AlignWithMargins := True;
  try
    Expect('AlignWithMargins')
  finally
    Form.Anchor20.AlignWithMargins := False
  end;
  Form.Canvas.BevelOuter := bvRaised;
  try
    Expect('Bevel')
  finally
    Form.Canvas.BevelOuter := bvNone
  end;
  Form.StretchEdit.AutoSize := True;
  A := Form.StretchEdit.Anchors;
  Form.StretchEdit.Anchors := A + [akBottom];
  try
    Expect('AutoSize')
  finally
    Form.StretchEdit.Anchors := A;
    Form.StretchEdit.AutoSize := False
  end;
end;

procedure TRun.OriginClick(Sender: TObject);
begin
  if TComponent(Sender).Owner.Name = 'OwnerA' then
    Inc(CounterA)
  else
    Inc(CounterB)
end;

procedure TRun.ExplicitRoute(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(ExplicitCalls)
end;

procedure TRun.GenerationChecks;
var
  A, B: TForm;
  AButton, BButton: TButton;
  Bad: TComboBox;
  Before: Integer;
  Plain: string;
  procedure Build(const N: string; out F: TForm; out Button: TButton);
  begin
    F := TForm.CreateNew(nil);
    F.Name := N;
    F.ClientWidth := 220;
    F.ClientHeight := 120;
    Button := TButton.Create(F);
    Button.Name := 'SharedAction';
    Button.Parent := F;
    Button.OnClick := OriginClick
  end;
  procedure Press;
  begin
    Controller.Press('SharedAction');
    Controller.CheckCallbackError
  end;

begin
  A := nil;
  B := nil;
  Before := Fallbacks;
  try
    Build('OwnerA', A, AButton);
    Build('OwnerB', B, BButton);
    LoadVclForm(Controller, A);
    Press;
    Need((CounterA = 1) and (CounterB = 0), 'first authored receiver');
    Bad := TComboBox.Create(B);
    try
      Bad.Parent := B;
      Bad.Name := 'Unsupported';
      try
        LoadVclForm(Controller, B);
        Need(False, 'invalid replacement succeeded')
      except
        on ERuneSerializationError do;
      end;
      Press;
      Need((CounterA = 2) and (CounterB = 0), 'failed replacement lost live VCL receiver')
    finally
      Bad.Free
    end;
    AButton.Enabled := False;
    Press;
    Need((CounterA = 2) and (Fallbacks = Before), 'disabled known action escaped to fallback');
    AButton.Free;
    Press;
    Need((CounterA = 2) and (Fallbacks = Before), 'destroyed known target escaped to fallback');
    LoadVclForm(Controller, B);
    Press;
    Need((CounterB = 1) and (CounterA = 2), 'same ID after successful reload');
    Controller.RegisterHandler('SharedAction', 'press', ExplicitRoute);
    Press;
    Need((ExplicitCalls = 1) and (CounterB = 1), 'explicit route did not take precedence');
    Controller.Unregister('SharedAction', 'press');
    Press;
    Need(CounterB = 2, 'projection not restored after explicit unregistration');
    Plain := SerializeVclFormToRuneJson(B);
    FreeAndNil(B);
    Press;
    Need((CounterB = 2) and (Fallbacks = Before), 'gone form escaped to fallback');
    Controller.LoadTree(Plain);
    Press;
    Need((Fallbacks = Before + 1) and (CounterB = 2), 'ordinary LoadTree did not invalidate prior generation');
  finally
    B.Free;
    A.Free
  end;
end;

procedure TRun.Gui;
begin
  if Output <> '' then
    TFile.WriteAllText(TPath.Combine(Output, 'authored.json'), SerializeVclFormToRuneJson(Form, '', rpmResponsive), TEncoding.UTF8);
  LoadVclForm(Controller, Form, '', rpmResponsive);
  Controller.SetTheme(rtmDark);
  State(nil);
  Controller.RunStandalone('VCL responsive projection', 840, 560);
  Controller.CheckCallbackError;
  State(nil);
  Need((Form.Shows = 0) and not IsWindowVisible(Form.Handle), 'native form shown');
end;

var
  App: TRun;
  Dir, Mode: string;
  PPI: Integer;

begin
  ExitCode := 1;
  Dir := '';
  Mode := '--gui';
  PPI := 96;
  try
    if ParamCount <> 0 then
    begin
      if (ParamCount <> 3) or not((ParamStr(1) = '--oracle') or (ParamStr(1) = '--gui')) then
        raise Exception.Create('Usage: ResponsiveVcl [--oracle|--gui OUTPUT SOURCE_LAYOUT_PPI]');
      Mode := ParamStr(1);
      Dir := ExpandFileName(ParamStr(2));
      ForceDirectories(Dir);
      PPI := StrToInt(ParamStr(3));
      Need((PPI = 96) or (PPI = 144) or (PPI = 192), 'Unsupported test fixture DPI');
    end;
    Application.Initialize;
    Application.ShowMainForm := False;
    App := TRun.Create(Dir, PPI);
    try
      if Mode = '--oracle' then
      begin
        App.Oracle;
        App.Checks;
        App.GenerationChecks;
        App.State(nil)
      end
      else
        App.Gui
    finally
      App.Free
    end;
    ExitCode := 0;
  except
    on E: Exception do
    begin
      if Dir <> '' then
        TFile.WriteAllText(TPath.Combine(Dir, 'failure.txt'), E.ClassName + ': ' + E.Message, TEncoding.UTF8)
      else
        Application.ShowException(E)
    end
  end;

end.
