// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionAdapterTests;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC}cthreads, Interfaces, Forms, Classes, Controls, StdCtrls, SysUtils, LclToRuneJson, {$ELSE}
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, System.Classes, System.SysUtils, VclToRuneJson, {$ENDIF}
  RuneProjection, RuneProjectionAdapters, RuneBridge, RuneHostController, RuneErrors;

type
  TCustomDraft = class(TCustomControl)
  public
    Value: UnicodeString;
    Checked, Denied: Boolean;
    Kind: TRuneProjectionKind;
    Calls: Integer;
    procedure Apply; // genuine typed application action; does not depend on Rune
  end;

  TUnregisteredDescendant = class(TCustomDraft);
  TSecretEdit = class(TEdit);
  TCompoundNativeEdit = class(TEdit)
{$IFDEF FPC}
  protected
    function ChildClassAllowed(ChildClass: TClass): Boolean; override;
{$ENDIF}
  public
    constructor Create(AOwner: TComponent); override;
  end;

  TProtectedImplChild = class(TEdit)
  private
    function ReadProtectedText: TCaption;
{$IFDEF FPC}
  protected
    function ChildClassAllowed(ChildClass: TClass): Boolean; override;
{$ENDIF}
  public
    constructor Create(AOwner: TComponent); override;
  published
    property Text: TCaption read ReadProtectedText;
  end;

{$IFDEF FPC}
  TTestProjection = TLclRuneProjection;
{$ELSE}
  TTestProjection = TVclRuneProjection;
{$ENDIF}

  TCompoundDraft = class(TCustomDraft)
  public
    Internal: TProtectedImplChild;
    DenyChild, RetireOnCapture, RetireOnPolicy, MoveSourceOnPolicy, MoveSourceOnCapture, RenameSourceOnCapture: Boolean;
    procedure MakeInternal;
  end;

  TCompoundAdapter = class(TRuneProjectionCompoundLeafAdapter)
  public
    function AcceptInternalChild(Source, Child: TComponent): Boolean; override;
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function Press(Source: TComponent): Boolean; override;
  end;

  TNativeEditAdapter = class(TRuneProjectionLeafAdapter)
  public
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function ChangeText(Source: TComponent; const Text: UnicodeString): Boolean; override;
  end;

  TDraftAdapter = class(TRuneProjectionLeafAdapter)
  public
    destructor Destroy; override;
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function Press(Source: TComponent): Boolean; override;
    function ChangeText(Source: TComponent; const Text: UnicodeString): Boolean; override;
    function ChangeChecked(Source: TComponent; Checked: Boolean): Boolean; override;
  end;

  TRegistryThread = class(TThread)
  public
    Recipe: TRuneProjectionAdapters;
    Rejected: Boolean;
    procedure Execute; override;
  end;

  TEvents = class(TComponent)
  public
    Count: Integer;
    procedure Fallback(Sender: TObject; const Event: TRuneHostEvent);
  end;

var
  Checks, Destroyed, Captures, EditCaptures, CompoundCaptures, PolicyCalls, ProtectedReads: Integer;

procedure Need(Passed: Boolean; const MessageText: UnicodeString);
begin
  Inc(Checks);
  if not Passed then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(MessageText){$ELSE}MessageText{$ENDIF})
end;

procedure TCustomDraft.Apply;
begin
  Inc(Calls);
  Value := 'Applied'
end;

destructor TDraftAdapter.Destroy;
begin
  Inc(Destroyed);
  inherited
end;

function TDraftAdapter.Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
var
  C: TCustomDraft;
begin
  Inc(Captures);
  C := Source as TCustomDraft;
  State := Default (TRuneProjectionLeafState);
  UnsupportedProperty := '';
  Reason := '';
  Result := not C.Denied;
  if not Result then
  begin
    UnsupportedProperty := 'Denied';
    Reason := 'Custom semantics are unavailable';
    Exit
  end;
  State.Kind := C.Kind;
  State.Text := C.Value;
  if C.Kind = rpkCheckBox then
    State.Checked := C.Checked;
  if C.Kind = rpkEdit then
    State.MaxLength := 32
end;

function TDraftAdapter.Press(Source: TComponent): Boolean;
begin
  TCustomDraft(Source).Apply;
  Result := True
end;

function TDraftAdapter.ChangeText(Source: TComponent; const Text: UnicodeString): Boolean;
begin
  Inc(TCustomDraft(Source).Calls);
  TCustomDraft(Source).Value := UpperCase(Text);
  Result := True
end;

function TDraftAdapter.ChangeChecked(Source: TComponent; Checked: Boolean): Boolean;
begin
  Inc(TCustomDraft(Source).Calls);
  TCustomDraft(Source).Checked := Checked;
  Result := True
end;

function TNativeEditAdapter.Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
var
  C: TSecretEdit;
begin
  Inc(EditCaptures);
  C := Source as TSecretEdit;
  State := Default (TRuneProjectionLeafState);
  State.Kind := rpkEdit;
  State.Text := {$IFDEF FPC}UTF8Decode(UTF8String(C.Text)){$ELSE}C.Text{$ENDIF};
  State.ReadOnly := C.ReadOnly;
  State.MaxLength := C.MaxLength;
  UnsupportedProperty := '';
  Reason := '';
  Result := True
end;

function TNativeEditAdapter.ChangeText(Source: TComponent; const Text: UnicodeString): Boolean;
begin
  TSecretEdit(Source).Text := {$IFDEF FPC}UTF8Encode(Text){$ELSE}Text{$ENDIF};
  Result := True
end;

constructor TCompoundNativeEdit.Create(AOwner: TComponent);
begin
  inherited;
  // LCL protects ordinary native edits from programmatic visual children.
  // This synthetic subclass explicitly permits them, to test the SDK's
  // independent fail-closed policy without changing any real native widget.
  ControlStyle := ControlStyle + [csAcceptsControls]
end;

constructor TProtectedImplChild.Create(AOwner: TComponent);
begin
  inherited;
  ControlStyle := ControlStyle + [csAcceptsControls]
end;

{$IFDEF FPC}
function TCompoundNativeEdit.ChildClassAllowed(ChildClass: TClass): Boolean;
begin
  Result := ChildClass.InheritsFrom(TControl)
end;

function TProtectedImplChild.ChildClassAllowed(ChildClass: TClass): Boolean;
begin
  Result := ChildClass.InheritsFrom(TControl)
end;
{$ENDIF}

function TProtectedImplChild.ReadProtectedText: TCaption;
begin
  Inc(ProtectedReads);
  Result := TEdit(Self).Text
end;

procedure TCompoundDraft.MakeInternal;
begin
  Internal := TProtectedImplChild.Create(Self);
  Internal.Parent := Self;
  Internal.Name := 'InternalSecret';
  Internal.PasswordChar := '*';
  TEdit(Internal).Text := 'PRIVATE_CHILD_ONLY';
  Internal.TabStop := False;
  Internal.SetBounds(0, 0, 20, 20);
end;

function TCompoundAdapter.AcceptInternalChild(Source, Child: TComponent): Boolean;
var
  C: TCompoundDraft;
begin
  Inc(PolicyCalls);
  C := Source as TCompoundDraft;
  Result := (Child = C.Internal) and (Child.ClassType = TProtectedImplChild) and not C.DenyChild;
  // Deliberately violate the pure adapter contract in a regression fixture:
  // the post-predicate identity check must still fail before Capture.
  if C.RetireOnPolicy then
  begin
    C.RetireOnPolicy := False;
    C.Internal.Parent := nil
  end;
  if C.MoveSourceOnPolicy then
  begin
    C.MoveSourceOnPolicy := False;
    C.Parent := nil
  end
end;

function TCompoundAdapter.Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
var
  C: TCompoundDraft;
begin
  Inc(CompoundCaptures);
  C := Source as TCompoundDraft;
  State := Default(TRuneProjectionLeafState);
  State.Kind := rpkButton;
  State.Text := C.Value;
  UnsupportedProperty := '';
  Reason := '';
  if C.RetireOnCapture then
  begin
    C.RetireOnCapture := False;
    C.Internal.Parent := nil
  end;
  if C.MoveSourceOnCapture then
  begin
    C.MoveSourceOnCapture := False;
    C.Parent := nil
  end;
  if C.RenameSourceOnCapture then
  begin
    C.RenameSourceOnCapture := False;
    C.Name := 'RenamedDuringCapture'
  end;
  Result := True
end;

function TCompoundAdapter.Press(Source: TComponent): Boolean;
begin
  TCompoundDraft(Source).Apply;
  Result := True
end;

procedure TRegistryThread.Execute;
var
  A: IRuneProjectionLeafAdapter;
begin
  try
    A := Recipe.Find(TCustomDraft)
  except
    on ERuneSerializationError do
      Rejected := True
  end
end;

procedure TEvents.Fallback(Sender: TObject; const Event: TRuneHostEvent);
begin
  Inc(Count)
end;

procedure Load(Doc: TRuneHostController; F: TForm; R: TRuneProjectionAdapters);
begin
{$IFDEF FPC}LoadLclForm(Doc, F, '', rpmFixed, psAfterSourceEvent, R); {$ELSE}LoadVclForm(Doc, F, '', rpmFixed, psAfterSourceEvent, R); {$ENDIF}
end;

function Serialize(F: TForm; R: TRuneProjectionAdapters): UnicodeString;
begin
{$IFDEF FPC}Result := SerializeLclFormToRuneJson(F, '', rpmFixed, R); {$ELSE}Result := SerializeVclFormToRuneJson(F, '', rpmFixed, R); {$ENDIF}
end;

procedure Inject(Doc: TRuneHostController; const Id, Kind, Payload: UTF8String);
var
  Lease: TRuneHostLease;
  H: PRuneHost;
begin
  H := Doc.BeginAttach(Lease);
  try
    CheckRune('adapter test event', rune_bridge_emit_test_event(H, PAnsiChar(Id), PAnsiChar(Kind), PAnsiChar(Payload)));
    Doc.CheckCallbackError
  finally
    Doc.EndAttach(Lease)
  end
end;

procedure Change(Doc: TRuneHostController; const Value: UTF8String);
var
  Lease: TRuneHostLease;
  H: PRuneHost;
begin
  H := Doc.BeginAttach(Lease);
  try
    CheckRune('adapter edit', rune_bridge_edit_input(H, 'CustomEdit', PAnsiChar(Value), Length(Value)));
    Doc.CheckCallbackError
  finally
    Doc.EndAttach(Lease)
  end
end;

function Add(F: TForm; N: UnicodeString; K: TRuneProjectionKind; Y: Integer): TCustomDraft;
begin
  Result := TCustomDraft.Create(F);
  Result.Parent := F;
  Result.Name := {$IFDEF FPC}UTF8Encode(N){$ELSE}N{$ENDIF};
  Result.Kind := K;
  Result.TabStop := K <> rpkLabel;
  Result.Value := 'start';
  Result.SetBounds(12, Y, 180, 32)
end;

procedure Run;
var
  F: TForm;
  R: TRuneProjectionAdapters;
  D: TRuneHostController;
  E: TEvents;
  B, C, T: TCustomDraft;
  U: TUnregisteredDescendant;
  Secret: TSecretEdit;
  Good: IRuneProjectionLeafAdapter;
  G: UInt64;
  J: UnicodeString;
  Failed: Boolean;
  Before: Integer;
  Worker: TRegistryThread;
begin
  F := TForm.CreateNew(nil);
  R := TRuneProjectionAdapters.Create;
  D := TRuneHostController.Create(nil);
  E := TEvents.Create(nil);
  try
    F.Name := 'Blueprint';
    F.ClientWidth := 400;
    F.ClientHeight := 260;
    B := Add(F, 'CustomButton', rpkButton, 10);
    T := Add(F, 'CustomEdit', rpkEdit, 55);
    C := Add(F, 'CustomCheck', rpkCheckBox, 100);
    Good := TDraftAdapter.Create;
    R.RegisterAdapter(TCustomDraft, Good);
    Worker := TRegistryThread.Create(True);
    try
      Worker.Recipe := R;
      Worker.Start;
      Worker.WaitFor;
      Need(Worker.Rejected, 'cross-thread registry access rejected')
    finally
      Worker.Free
    end;
    Failed := False;
    try
      R.RegisterAdapter(TCustomDraft, Good)
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed, 'duplicates rejected');
    Failed := False;
    try
      R.RegisterAdapter(nil, Good)
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed, 'nil class rejected');
    Failed := False;
    Before := Captures;
    try
      Serialize(F, nil)
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed and (Before = Captures), 'unregistered source never read');
    U := TUnregisteredDescendant.Create(F);
    U.Parent := F;
    U.Name := 'Subclass';
    Failed := False;
    try
      Serialize(F, R)
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed, 'registration is exact class, not inheritance');
    U.Free;
    Secret := TSecretEdit.Create(F);
    Secret.Parent := F;
    Secret.Name := 'Secret';
    Secret.PasswordChar := '*';
    R.RegisterAdapter(TSecretEdit, TNativeEditAdapter.Create);
    Failed := False;
    Before := EditCaptures;
    try
      Serialize(F, R)
    except
      on Ex: ERuneSerializationError do
      begin
        Failed := Pos('protected native edit', Ex.Message) > 0
      end
    end;
    Need(Failed and (Before = EditCaptures), 'protected native edit rejected before its adapter');
    Secret.PasswordChar := #0;
    Secret.Text := 'ordinary';
    Secret.AutoSize := False;
    Secret.SetBounds(12, 145, 180, 30);
    J := Serialize(F, R);
    Need((Pos('ordinary', J) > 0) and (EditCaptures > Before), 'registered ordinary TEdit descendant is supported');
    Need((Pos('CustomEdit', J) > 0) and (Pos('CustomButton', J) > 0), 'custom typed leaves serialize');
    D.OnControlEvent := E.Fallback;
    Load(D, F, R);
    G := D.Generation;
    T.Denied := True;
    Failed := False;
    try
      Load(D, F, R)
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed and (D.Generation = G), 'failed adapter candidate preserves existing generation');
    T.Denied := False;
    FreeAndNil(R);
    Good := nil;
    Need(Destroyed = 0, 'generation retained adapter after recipe released');
    Secret.PasswordChar := '*';
    Before := EditCaptures;
    Inject(D, 'Secret', 'change', '{"text":"unsafe"}');
    Need((Before = EditCaptures) and (Secret.Text = 'ordinary') and (E.Count = 0), 'late protected native edit rejected before adapter and without fallback');
    Secret.PasswordChar := #0;
    D.RefreshProjection;
    D.Press('CustomButton');
    Need((B.Calls = 1) and (B.Value = 'Applied'), 'typed native press once');
    Change(D, 'mixed');
    Need(T.Value = 'MIXED', 'native change normalized by actual source');
    Need(Pos('MIXED', D.ReadEditJson('CustomEdit')) > 0, 'normalized edit restored in native buffer');
    Change(D, 'MIXED');
    Need(T.Calls = 1, 'duplicate edit idempotent');
    Inject(D, 'CustomCheck', 'change', '{"checked":true}');
    Need(C.Checked and (C.Calls = 1), 'checked typed input');
    Inject(D, 'CustomCheck', 'change', '{"checked":true,"checked":false}');
    Need(C.Checked and (C.Calls = 1) and (E.Count = 0), 'duplicate field rejected without fallback');
    Inject(D, 'CustomEdit', 'change', '{"text":"bad","text":"second"}');
    Need((T.Value = 'MIXED') and (E.Count = 0), 'invalid edit rejected');
    B.Enabled := False;
    D.RefreshProjection;
    Inject(D, 'CustomButton', 'press', '{}');
    Need((B.Calls = 1) and (E.Count = 0), 'disabled custom claim consumed');
    B.Enabled := True;
    B.Visible := False;
    D.RefreshProjection;
    Inject(D, 'CustomButton', 'press', '{}');
    Need(B.Calls = 1, 'hidden custom claim blocked');
    B.Visible := True;
    T.Denied := True;
    G := D.Generation;
    Failed := False;
    try
      D.RefreshProjection
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed and (D.Generation = G), 'invalid custom state blocks refresh; no generation replacement');
    T.Denied := False;
    D.RefreshProjection;
    D.Press('CustomButton');
    Need(B.Calls = 2, 'explicit recovery');
    B.Name := 'RetiredName';
    Inject(D, 'CustomButton', 'press', '{}');
    Need((B.Calls = 2) and (E.Count = 0), 'renamed source does not inherit claim');
    D.LoadTree('{"name":"NewRoot","kind":"form","w":100,"h":100}');
    Need(Destroyed = 1, 'generation retirement released final adapter reference')
  finally
    D.Free;
    E.Free;
    R.Free;
    F.Free
  end
end;

// Independent toolkit test path: no Rust library, calls the real projection
// validator/dispatcher directly. Useful when a native ABI candidate is still building.
procedure RunCompoundDirect;
var
  F: TForm;
  C: TCompoundDraft;
  OtherOwner: TComponent;
  R: TRuneProjectionAdapters;
  P: TTestProjection;
  S: TCompoundNativeEdit;
  Internal: TProtectedImplChild;
  Before, AtPolicy: Integer;
  Failed: Boolean;
  J: UnicodeString;
begin
  F := TForm.CreateNew(nil);
  R := TRuneProjectionAdapters.Create;
  P := nil;
  OtherOwner := TComponent.Create(nil);
  try
    F.Name := 'DirectBlueprint';
    F.ClientWidth := 300;
    F.ClientHeight := 180;
    C := TCompoundDraft.Create(F);
    C.Parent := F;
    C.Name := 'DirectAction';
    C.Kind := rpkButton;
    C.TabStop := True;
    C.Value := 'Direct action';
    C.SetBounds(10, 12, 180, 36);
    C.MakeInternal;
    ProtectedReads := 0;
    R.RegisterAdapter(TCompoundDraft, TCompoundAdapter.Create);
    P := TTestProjection.CreateProjection(F, '', rpmFixed, R);
    J := P.ToJson;
    Need((Pos('Direct action', J) > 0) and (Pos('PRIVATE_CHILD_ONLY', J) = 0), 'pure toolkit serializes only declared compound source state');
    Need(P.DispatchRuneEvent('DirectAction', 'press', '{}') and (C.Calls = 1), 'pure toolkit valid compound event once');
    Before := CompoundCaptures;
    C.Internal.Free;
    C.MakeInternal;
    Need(not P.DispatchRuneEvent('DirectAction', 'press', '{}') and (C.Calls = 1) and (CompoundCaptures = Before), 'pure toolkit weak same-name replacement rejected before capture');
    FreeAndNil(P);
    P := TTestProjection.CreateProjection(F, '', rpmFixed, R);
    Need(P.DispatchRuneEvent('DirectAction', 'press', '{}') and (C.Calls = 2), 'fresh pure projection uses the new current child');
    Before := CompoundCaptures;
    F.RemoveComponent(C);
    OtherOwner.InsertComponent(C);
    if C.Parent <> F then
      C.Parent := F;
    Need((C.Owner = OtherOwner) and (C.Parent = F), 'test changes only native component owner, not visual parent');
    Need(not P.DispatchRuneEvent('DirectAction', 'press', '{}') and (C.Calls = 2) and (CompoundCaptures = Before), 'source owner change rejects stale position before Capture');
    OtherOwner.RemoveComponent(C);
    F.InsertComponent(C);
    if C.Parent <> F then
      C.Parent := F;
    Need(not P.DispatchRuneEvent('DirectAction', 'press', '{}'), 'observed source ownership change retired until reload');
    FreeAndNil(P);
    P := TTestProjection.CreateProjection(F, '', rpmFixed, R);
    C.Parent := nil;
    Need(not P.DispatchRuneEvent('DirectAction', 'press', '{}') and (C.Calls = 2), 'source moved out of original visual slot cannot dispatch');
    C.Parent := F;
    Need(not P.DispatchRuneEvent('DirectAction', 'press', '{}'), 'observed source visual retirement cannot revive old route');
    FreeAndNil(P);
    C.Free;
    S := TCompoundNativeEdit.Create(F);
    S.Parent := F;
    S.Name := 'ProtectedCompoundRoot';
    S.PasswordChar := '*';
    S.AutoSize := False;
    S.SetBounds(10, 12, 180, 36);
    Internal := TProtectedImplChild.Create(S);
    Internal.Parent := S;
    Internal.PasswordChar := '*';
    TEdit(Internal).Text := 'PRIVATE_CHILD_ONLY';
    // Deliberately use an incompatible adapter: even its child predicate must
    // never run for a known protected native source.
    R.RegisterAdapter(TCompoundNativeEdit, TCompoundAdapter.Create);
    Before := CompoundCaptures;
    AtPolicy := PolicyCalls;
    Failed := False;
    try
      Serialize(F, R)
    except
      on Ex: ERuneSerializationError do
        Failed := Pos('protected native edit', Ex.Message) > 0
    end;
    Need(Failed and (CompoundCaptures = Before) and (PolicyCalls = AtPolicy), 'native protected compound parent denied before optional policy or Capture');
    Need(ProtectedReads = 0, 'pure toolkit never reads protected implementation child');
  finally
    P.Free;
    R.Free;
    OtherOwner.Free;
    F.Free
  end
end;

procedure RunCompound;
var
  F: TForm;
  C: TCompoundDraft;
  R, Legacy: TRuneProjectionAdapters;
  D: TRuneHostController;
  E: TEvents;
  Stranger: TLabel;
  Nested: TLabel;
  J: UnicodeString;
  G: UInt64;
  Before, Calls, I: Integer;
  Extra: array[0..RuneProjectionMaxInternalChildrenPerLeaf] of TLabel;
  procedure NeedBadSnapshot(Recipe: TRuneProjectionAdapters; const Description: UnicodeString; CaptureForbidden: Boolean = True);
  var
    AtStart: Integer;
    Bad: Boolean;
  begin
    AtStart := CompoundCaptures;
    Bad := False;
    try
      Serialize(F, Recipe)
    except
      on ERuneSerializationError do
        Bad := True
    end;
    Need(Bad and ((not CaptureForbidden) or (CompoundCaptures = AtStart)) and (ProtectedReads = 0), Description)
  end;
  procedure NeedRejected(const Description: UnicodeString; CaptureForbidden: Boolean = True);
  var
    AtStart, AtCalls, AtFallback: Integer;
  begin
    AtStart := CompoundCaptures;
    AtCalls := C.Calls;
    AtFallback := E.Count;
    Inject(D, 'Compound', 'press', '{}');
    Need((C.Calls = AtCalls) and (E.Count = AtFallback) and ((not CaptureForbidden) or (CompoundCaptures = AtStart)), Description)
  end;
  procedure NeedRefreshRejected;
  var
    AtStart: Integer;
    Bad: Boolean;
  begin
    AtStart := CompoundCaptures;
    Bad := False;
    try
      D.RefreshProjection
    except
      on ERuneSerializationError do
        Bad := True
    end;
    Need(Bad and (D.Generation = G) and (CompoundCaptures = AtStart), 'invalid topology rejects refresh before any custom state capture')
  end;
begin
  F := TForm.CreateNew(nil);
  R := TRuneProjectionAdapters.Create;
  Legacy := TRuneProjectionAdapters.Create;
  D := TRuneHostController.Create(nil);
  E := TEvents.Create(nil);
  try
    F.Name := 'CompoundBlueprint';
    F.ClientWidth := 320;
    F.ClientHeight := 180;
    C := TCompoundDraft.Create(F);
    C.Parent := F;
    C.Name := 'Compound';
    C.Kind := rpkButton;
    C.TabStop := True;
    C.Value := 'Activate';
    C.SetBounds(10, 12, 180, 36);
    C.MakeInternal;
    ProtectedReads := 0;
    R.RegisterAdapter(TCompoundDraft, TCompoundAdapter.Create);
    Legacy.RegisterAdapter(TCompoundDraft, TDraftAdapter.Create);
    Before := Captures;
    NeedBadSnapshot(Legacy, 'legacy adapter without opt-in rejects compound');
    Need(Captures = Before, 'no legacy state capture before topology policy');
    Stranger := TLabel.Create(C);
    Stranger.Parent := C;
    Stranger.Name := 'IndependentChild';
    NeedBadSnapshot(R, 'unknown authored child rejects compound');
    Stranger.Free;
    Before := PolicyCalls;
    for I := Low(Extra) to High(Extra) do
    begin
      Extra[I] := TLabel.Create(C);
      Extra[I].Parent := C
    end;
    NeedBadSnapshot(R, 'per-leaf implementation-child limit enforced');
    Need(PolicyCalls = Before, 'excessive child count rejected before invoking policy');
    for I := Low(Extra) to High(Extra) do
      Extra[I].Free;
    C.DenyChild := True;
    NeedBadSnapshot(R, 'explicit policy denial rejects child');
    C.DenyChild := False;
    Nested := TLabel.Create(C.Internal);
    Nested.Parent := C.Internal;
    NeedBadSnapshot(R, 'nested children cannot be silently omitted');
    Nested.Free;
    C.RetireOnPolicy := True;
    NeedBadSnapshot(R, 'topology changed during pure policy rejected before Capture');
    C.Internal.Parent := C;
    C.RetireOnCapture := True;
    NeedBadSnapshot(R, 'topology changed during Capture rejected', False);
    C.Internal.Parent := C;
    C.MoveSourceOnPolicy := True;
    NeedBadSnapshot(R, 'source moved during policy: reject before any source state capture');
    C.Parent := F;
    C.MoveSourceOnCapture := True;
    NeedBadSnapshot(R, 'source moved during Capture: no stale snapshot published', False);
    C.Parent := F;
    C.RenameSourceOnCapture := True;
    NeedBadSnapshot(R, 'source renamed during Capture: no stale snapshot published', False);
    C.Name := 'Compound';
    J := Serialize(F, R);
    Need((Pos('Compound', J) > 0) and (Pos('Activate', J) > 0) and (Pos('InternalSecret', J) = 0) and (Pos('PRIVATE_CHILD_ONLY', J) = 0), 'exactly the compound leaf state is serialized');
    Need((ProtectedReads = 0) and (PolicyCalls > 0), 'protected implementation child never read');
    D.OnControlEvent := E.Fallback;
    Load(D, F, R);
    G := D.Generation;
    D.Press('Compound');
    Need((C.Calls = 1) and (C.Value = 'Applied'), 'actual compound press reaches source once');
    C.Value := 'Refresh';
    D.RefreshProjection;
    Need(D.Generation = G, 'valid compound refresh retains generation');
    Stranger := TLabel.Create(C);
    Stranger.Parent := C;
    NeedRejected('late unknown control consumed without fallback or state capture');
    NeedRefreshRejected;
    Stranger.Free;
    NeedRejected('observed topology change tombstoned until reload');
    Load(D, F, R);
    G := D.Generation;
    C.Internal.Parent := F;
    NeedRejected('reparented internal child cannot be routed');
    NeedRefreshRejected;
    C.Internal.Parent := C;
    Load(D, F, R);
    G := D.Generation;
    C.RemoveComponent(C.Internal);
    F.InsertComponent(C.Internal);
    NeedRejected('changed component owner cannot inherit the old internal identity');
    NeedRefreshRejected;
    F.RemoveComponent(C.Internal);
    C.InsertComponent(C.Internal);
    Load(D, F, R);
    G := D.Generation;
    C.Internal.Free; // allocator may reuse the same address, but the weak ledger is retired
    C.MakeInternal;
    NeedRejected('same-name replacement does not inherit stale compound routes');
    NeedRefreshRejected;
    Load(D, F, R);
    G := D.Generation;
    C.DenyChild := True;
    NeedRejected('late policy denial consumes event');
    C.DenyChild := False;
    D.Press('Compound');
    Need(C.Calls = 2, 'nonstructural policy restored without replay');
    C.RetireOnCapture := True;
    NeedRejected('mutation during Capture cannot dispatch', False);
    C.Internal.Parent := C;
    Load(D, F, R);
    G := D.Generation;
    C.Internal.Free;
    C.Internal := nil;
    NeedRejected('retired child cannot dispatch');
    NeedRefreshRejected;
    Load(D, F, R); // empty set also receives a ledger
    G := D.Generation;
    C.MakeInternal;
    NeedRejected('late implementation child after empty capture rejected');
    NeedRefreshRejected;
    Load(D, F, R);
    Calls := C.Calls;
    D.Press('Compound');
    Need(C.Calls = Calls + 1, 'new valid generation can use current child');
    Before := CompoundCaptures;
    FreeAndNil(C);
    Inject(D, 'Compound', 'press', '{}');
    Need((CompoundCaptures = Before) and (E.Count = 0), 'retired compound source weak claim consumed');
    C := TCompoundDraft.Create(F);
    C.Parent := F;
    C.Name := 'Compound';
    C.Kind := rpkButton;
    C.TabStop := True;
    C.Value := 'Replacement';
    C.SetBounds(10, 12, 180, 36);
    C.MakeInternal;
    Inject(D, 'Compound', 'press', '{}');
    Need((CompoundCaptures = Before) and (C.Calls = 0) and (E.Count = 0), 'same-name source recreation cannot inherit stale claim');
    Need(ProtectedReads = 0, 'protected implementation child getter never called by projection')
  finally
    D.Free;
    E.Free;
    Legacy.Free;
    R.Free;
    F.Free
  end
end;

begin
  try
    Application.Initialize;
    if (ParamCount = 1) and (ParamStr(1) = '--projection-only') then
      RunCompoundDirect
    else
    begin
      Run;
      RunCompoundDirect;
      RunCompound
    end;
    Writeln('PASS custom projection adapters: ', Checks, ' checks')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end

end.
