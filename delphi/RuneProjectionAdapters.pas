// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionAdapters;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes, SysUtils, Generics.Collections, {$ELSE}System.Classes, System.SysUtils, System.Generics.Collections, {$ENDIF}
  RuneProjection, RuneErrors;

type
  /// <summary>Typed custom leaf snapshot. Geometry and visibility remain owned by the toolkit projection.</summary>
  /// <remarks>Only label, button, edit and checkbox are valid. Supply text in Rune display form,
  /// not native mnemonic syntax. Never read protected data. Edit constraints have ordinary single-line semantics.</remarks>
  TRuneProjectionLeafState = record
    /// <summary>Stock Rune leaf kind. It must remain stable throughout a document generation.</summary>
    Kind: TRuneProjectionKind;
    /// <summary>Plain Unicode caption or current edit text.</summary>
    Text: UnicodeString;
    /// <summary>Single-line edit placeholder; empty for all other kinds.</summary>
    Placeholder: UnicodeString;
    /// <summary>Ordinary checkbox value; false for other kinds.</summary>
    Checked: Boolean;
    /// <summary>Read-only edit flag; false for other kinds.</summary>
    ReadOnly: Boolean;
    /// <summary>Edit length in UTF-16 code units, zero for unlimited or other kinds.</summary>
    MaxLength: Cardinal;
  end;

  /// <summary>Explicit trusted adapter for one exact native class; no RTTI invocation or raw JSON callbacks.</summary>
  /// <remarks>Implement Capture as a pure read, with no mutation, event dispatch, handle creation, or destruction.
  /// Return a metadata-only property and reason on rejection. Know the registered class and reject all
  /// semantics your adapter cannot preserve. Do not store borrowed Source references. Native drawing is not transferred.
  /// Event hooks receive an eligible source and typed input; invoke its actual behavior once and return True when accepted.
  /// For change events return True when the current value is already identical. Returning False rejects without fallback.
  /// Do not destroy/reparent the receiver or its owner synchronously; queue teardown after event dispatch.</remarks>
  IRuneProjectionLeafAdapter = interface
    ['{11E86E01-B70D-4F45-AFE4-4D17A18D0D85}']
    /// <summary>Validate and capture supported state without side effects.</summary>
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
    /// <summary>Handle a validated empty button press.</summary>
    function Press(Source: TComponent): Boolean;
    /// <summary>Handle one validated unprotected, writable single-line edit change.</summary>
    function ChangeText(Source: TComponent; const Text: UnicodeString): Boolean;
    /// <summary>Handle a validated two-state checkbox change.</summary>
    function ChangeChecked(Source: TComponent; Checked: Boolean): Boolean;
  end;

  /// <summary>Convenience base for a reference-counted adapter; override the relevant typed event method.</summary>
  TRuneProjectionLeafAdapter = class(TInterfacedObject, IRuneProjectionLeafAdapter)
  public
    /// <summary>Subclasses validate and capture their registered control.</summary>
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; virtual; abstract;
    /// <summary>Default rejects a press. Override for an interactive button.</summary>
    function Press(Source: TComponent): Boolean; virtual;
    /// <summary>Default rejects edit changes. Override for a writable edit.</summary>
    function ChangeText(Source: TComponent; const Text: UnicodeString): Boolean; virtual;
    /// <summary>Default rejects checkbox changes. Override for a checkbox.</summary>
    function ChangeChecked(Source: TComponent; Checked: Boolean): Boolean; virtual;
  end;

  /// <summary>Explicit exact-class registrations copied into each projection generation.</summary>
  /// <remarks>Construct/register/use/free on the GUI thread. Registry and active snapshots retain independent
  /// adapter interface references; after a successful load the caller may immediately free the registry.
  /// No global registration, class streaming, inheritance fallback, or shared mutable callback configuration.
  /// Adapter objects must remain stateless/immutable throughout all snapshots that retain them.</remarks>
  TRuneProjectionAdapters = class
  private
    FItems: TDictionary<TComponentClass, IRuneProjectionLeafAdapter>;
    FThread: NativeUInt;
    procedure CheckThread;
  public
    /// <summary>Create an empty application-owned registration recipe.</summary>
    constructor Create;
    /// <summary>Prevent releasing a recipe and its retained adapter interfaces from another thread.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Release this recipe's interface references, not those of live projection snapshots.</summary>
    destructor Destroy; override;
    /// <summary>Register a nonnil class and adapter; duplicate exact classes are errors.</summary>
    procedure RegisterAdapter(SourceClass: TComponentClass; const Adapter: IRuneProjectionLeafAdapter);
    /// <summary>Find an exact source class only, or return nil.</summary>
    function Find(SourceClass: TClass): IRuneProjectionLeafAdapter;
    /// <summary>Make an independent registration snapshot; caller owns the result.</summary>
    function Clone: TRuneProjectionAdapters;
  end;

  /// <summary>Read typed adapter state and enforce the common leaf contract; no source details in exceptional diagnostics.</summary>
function CaptureRuneProjectionLeaf(const Adapter: IRuneProjectionLeafAdapter; Source: TComponent; out State: TRuneProjectionLeafState; out Prop, Reason: UnicodeString): Boolean;
/// <summary>Write validated leaf fields through the existing strict projection document.</summary>
procedure WriteRuneProjectionLeaf(Doc: TRuneProjectionDocument; Node: Integer; const State: TRuneProjectionLeafState);
/// <summary>Check stable kind and static edit input constraints before a claimed event or refresh.</summary>
function SameRuneProjectionLeafShape(const Expected, Actual: TRuneProjectionLeafState): Boolean;
/// <summary>Validate a stock event envelope and pass only its typed value to the trusted adapter.</summary>
function DispatchRuneProjectionLeaf(const Adapter: IRuneProjectionLeafAdapter; Source: TComponent; const State: TRuneProjectionLeafState; const Kind, Payload: UnicodeString): Boolean;

implementation

uses RuneBindingJson{$IF DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}, Winapi.Windows{$ENDIF};

function AdapterThread: NativeUInt;
begin
{$IFDEF FPC}Result := System.GetCurrentThreadID; {$ELSE}
{$IFDEF MSWINDOWS}Result := GetCurrentThreadId; {$ELSE}Result := TThread.CurrentThread.ThreadID; {$ENDIF}
{$ENDIF}
end;

procedure TRuneProjectionAdapters.CheckThread;
begin
  if FThread <> AdapterThread then
    raise ERuneSerializationError.Create('Projection adapter registry belongs to another thread')
end;

function TRuneProjectionLeafAdapter.Press(Source: TComponent): Boolean;
begin
  Result := False
end;

function TRuneProjectionLeafAdapter.ChangeText(Source: TComponent; const Text: UnicodeString): Boolean;
begin
  Result := False
end;

function TRuneProjectionLeafAdapter.ChangeChecked(Source: TComponent; Checked: Boolean): Boolean;
begin
  Result := False
end;

constructor TRuneProjectionAdapters.Create;
begin
  inherited Create;
  FThread := AdapterThread;
  FItems := TDictionary<TComponentClass, IRuneProjectionLeafAdapter>.Create
end;

procedure TRuneProjectionAdapters.BeforeDestruction;
begin
  CheckThread;
  inherited
end;

destructor TRuneProjectionAdapters.Destroy;
begin
  FItems.Free;
  inherited
end;

procedure TRuneProjectionAdapters.RegisterAdapter(SourceClass: TComponentClass; const Adapter: IRuneProjectionLeafAdapter);
begin
  CheckThread;
  if (SourceClass = nil) or (Adapter = nil) then
    raise ERuneSerializationError.Create('Projection adapter registration requires a class and adapter');
  if FItems.ContainsKey(SourceClass) then
    raise ERuneSerializationError.Create('Projection adapter already registered for this exact class');
  FItems.Add(SourceClass, Adapter)
end;

function TRuneProjectionAdapters.Find(SourceClass: TClass): IRuneProjectionLeafAdapter;
begin
  CheckThread;
  Result := nil;
  if (SourceClass <> nil) and SourceClass.InheritsFrom(TComponent) then
    FItems.TryGetValue(TComponentClass(SourceClass), Result)
end;

function TRuneProjectionAdapters.Clone: TRuneProjectionAdapters;
var
  Pair: TPair<TComponentClass, IRuneProjectionLeafAdapter>;
begin
  CheckThread;
  Result := TRuneProjectionAdapters.Create;
  try
    for Pair in FItems do
      Result.RegisterAdapter(Pair.Key, Pair.Value)
  except
    Result.Free;
    raise
  end
end;

/// <summary>Read typed adapter state and enforce the common leaf contract; exceptional diagnostics exclude source details.</summary>
function CaptureRuneProjectionLeaf(const Adapter: IRuneProjectionLeafAdapter; Source: TComponent; out State: TRuneProjectionLeafState; out Prop, Reason: UnicodeString): Boolean;
begin
  State := Default (TRuneProjectionLeafState);
  Prop := '';
  Reason := '';
  Result := False;
  if (Adapter = nil) or (Source = nil) then
    Exit;
  try
    if not Adapter.Capture(Source, State, Prop, Reason) then
    begin
      if Reason = '' then
        Reason := 'Registered adapter declined the source control';
      Exit
    end;
    if not(State.Kind in [rpkLabel, rpkButton, rpkEdit, rpkCheckBox]) then
    begin
      Prop := 'Kind';
      Reason := 'Adapter must describe a stock leaf';
      Exit
    end;
    if (State.Kind <> rpkEdit) and ((State.Placeholder <> '') or State.ReadOnly or (State.MaxLength <> 0)) then
    begin
      Prop := 'Edit';
      Reason := 'Only an edit has edit constraints';
      Exit
    end;
    if (State.Kind <> rpkCheckBox) and State.Checked then
    begin
      Prop := 'Checked';
      Reason := 'Only a checkbox has a checked value';
      Exit
    end;
    if State.Kind = rpkEdit then
    begin
      if (Pos(#13, State.Text) <> 0) or (Pos(#10, State.Text) <> 0) or (Pos(#13, State.Placeholder) <> 0) or (Pos(#10, State.Placeholder) <> 0) or
        ((State.MaxLength <> 0) and (Cardinal(Length(State.Text)) > State.MaxLength)) then
      begin
        Prop := 'Text';
        Reason := 'A custom edit must have ordinary bounded single-line state';
        Exit
      end
    end;
    RuneBindingQuotedBytes(State.Text);
    RuneBindingQuotedBytes(State.Placeholder);
    Result := True
  except
    on E: Exception do
    begin
      Prop := 'Capture';
      Reason := 'Registered adapter could not capture a valid leaf';
      Result := False
    end
  end
end;

procedure WriteRuneProjectionLeaf(Doc: TRuneProjectionDocument; Node: Integer; const State: TRuneProjectionLeafState);
begin
  case State.Kind of
    rpkLabel, rpkButton:
      Doc.SetCaption(Node, State.Text);
    rpkCheckBox:
      begin
        Doc.SetCaption(Node, State.Text);
        Doc.SetChecked(Node, State.Checked)
      end;
    rpkEdit:
      Doc.SetEdit(Node, State.Text, State.Placeholder, State.ReadOnly, State.MaxLength);
  else
    raise ERuneSerializationError.Create('Unsupported adapter leaf kind')
  end
end;

function SameRuneProjectionLeafShape(const Expected, Actual: TRuneProjectionLeafState): Boolean;
begin
  Result := (Expected.Kind = Actual.Kind) and (Expected.ReadOnly = Actual.ReadOnly) and (Expected.MaxLength = Actual.MaxLength) and (Expected.Placeholder = Actual.Placeholder)
end;

function DispatchRuneProjectionLeaf(const Adapter: IRuneProjectionLeafAdapter; Source: TComponent; const State: TRuneProjectionLeafState; const Kind, Payload: UnicodeString): Boolean;
var
  J: TRuneBindingJson;
  V: TRuneJsonValue;
  Text: UnicodeString;
  Checked: Boolean;
begin
  Result := False;
  if (Adapter = nil) or (Source = nil) then
    Exit;
  if State.Kind = rpkButton then
  begin
    if (Kind = 'press') and RuneProjectionEmptyNotifyPayload(Payload) then
      Result := Adapter.Press(Source);
    Exit
  end;
  if (Kind <> 'change') or not(State.Kind in [rpkEdit, rpkCheckBox]) or State.ReadOnly then
    Exit;
  Text := '';
  Checked := False;
  try
    J := TRuneBindingJson.Create(Payload)
  except
    on ERuneProtocolError do
      Exit
  end;
  try
    if J.Root.Kind <> jkObject then
      Exit;
    if State.Kind = rpkEdit then
    begin
      V := J.Root.Field('text');
      if (V = nil) or (V.Kind <> jkString) then
        Exit;
      Text := V.Text;
      if (Pos(#13, Text) <> 0) or (Pos(#10, Text) <> 0) or ((State.MaxLength <> 0) and (Cardinal(Length(Text)) > State.MaxLength)) then
        Exit
    end
    else
    begin
      V := J.Root.Field('checked');
      if (V = nil) or (V.Kind <> jkBoolean) then
        Exit;
      Checked := V.Text = 'true'
    end
  finally
    J.Free
  end;
  if State.Kind = rpkEdit then
  begin
    if Text = State.Text then
      Exit(True);
    Result := Adapter.ChangeText(Source, Text)
  end
  else
  begin
    if Checked = State.Checked then
      Exit(True);
    Result := Adapter.ChangeChecked(Source, Checked)
  end
end;

end.
