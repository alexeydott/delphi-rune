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
  Checks, Destroyed, Captures, EditCaptures: Integer;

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

begin
  try
    Application.Initialize;
    Run;
    Writeln('PASS custom projection adapters: ', Checks, ' checks')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end

end.
