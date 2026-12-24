// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEventDispatch;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.Rtti,
  FMX.Forms, FMX.Controls, RuneErrors;

type
  /// <summary>A Delphi event handler receiving the Unicode copy of a Rune payload.</summary>
  TRuneEventProc = reference to procedure(const APayload: string);

  /// <summary>Route Rune events to Delphi handlers, extended RTTI, and FMX clicks.</summary>
  /// <remarks>
  /// The dispatcher does not own the optional form. It observes its destruction and
  /// stops referring to it. Construct and use an FMX-bound dispatcher on the main
  /// thread. Destroy the Rust host before freeing this dispatcher when using it as
  /// callback userdata. Calls are synchronous; use CheckCallbackError after return.
  /// </remarks>
  TRuneDispatcher = class(TComponent)
  private
    FForm: TCommonCustomForm;
    FHandlers: TDictionary<string, TRuneEventProc>;
    FRttiCtx: TRttiContext;
    FCallbackError: ERuneDispatchError;
    FCallbackRecordingFailed: Integer;
    FOwnerThread: TThreadID;
    procedure RequireOwnerThread;
    procedure SaveCallbackError(const AControlName, AKind: string; ACause: TObject);
    class procedure ValidateNames(const AName, AKind: string); static;
    class function MakeKey(const AName, AKind: string): string; static;
    function TryInvokeRtti(const AName, AKind, APayload: string): Boolean;
    function TryInvokeControlOnClick(const AName, AKind: string): Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Bind the dispatcher to its current thread and optionally a Delphi form.</summary>
    /// <param name="AForm">Borrowed FMX root, or nil for registered handlers only.</param>
    constructor Create(AForm: TCommonCustomForm); reintroduce;
    /// <summary>Release the handler registry. Destroy the host before this object.</summary>
    destructor Destroy; override;
    /// <summary>Register or replace the handler for one control and event pair.</summary>
    /// <remarks>ASCII letters match independently of case; non-ASCII ID characters must match exactly. An unassigned handler removes
    /// the pair. Registration takes precedence over RTTI and FMX click fallback.</remarks>
    procedure RegisterHandler(const AControlName, AEventKind: string; const AHandler: TRuneEventProc);
    /// <summary>Dispatch a Delphi event on the thread that owns the dispatcher.</summary>
    /// <remarks>
    /// First tries a registered handler; then a public or published instance
    /// procedure named &lt;control&gt;_&lt;event&gt; with extended RTTI. A supported
    /// procedure takes no parameters or one Unicode string (value or const, not
    /// var/out). Two eligible overloads at the same declaring type are ambiguous.
    /// If no route matches, a press can reach a uniquely resolved live control's
    /// OnClick while the control and its authored parents are visible and
    /// enabled. The blueprint form itself may be hidden. Failures raise
    /// ERuneDispatchError with any original cause metadata.
    /// </remarks>
    procedure Dispatch(const AControlName, AEventKind, APayload: string); reintroduce;
    /// <summary>Raise and clear the first ERuneDispatchError captured by the C callback.</summary>
    /// <remarks>Check from the owning Delphi thread after a bridge call or window run.</remarks>
    procedure CheckCallbackError;
  end;

  /// <summary>Translate a Rust callback's borrowed UTF-8 data and dispatch it in Delphi.</summary>
  /// <param name="AUserData">A live TRuneDispatcher pointer, or nil for no dispatch.</param>
  /// <param name="AControlName">The borrowed NUL-terminated UTF-8 control ID.</param>
  /// <param name="AEventKind">The borrowed NUL-terminated UTF-8 event kind.</param>
  /// <param name="APayloadUtf8">Borrowed UTF-8 event data, or nil for an empty payload.</param>
  /// <remarks>The callback never lets a Delphi exception unwind into Rust. Check
  /// failures using CheckCallbackError after returning to Delphi.</remarks>
procedure RuneEventTrampoline(AUserData: Pointer; AControlName, AEventKind, APayloadUtf8: PAnsiChar); cdecl;

implementation

uses System.TypInfo, System.Generics.Defaults, System.SyncObjs, Winapi.Windows,
  FMX.Types, FmxToRuneJson, RuneIdentity;

constructor TRuneDispatcher.Create(AForm: TCommonCustomForm);
begin
  inherited Create(nil);
  FOwnerThread := TThread.CurrentThread.ThreadID;
  if (AForm <> nil) and (FOwnerThread <> MainThreadID) then
    raise ERuneDispatchError.Create('FMX dispatcher must be created on the main thread');
  FForm := AForm;
  if FForm <> nil then
    FForm.FreeNotification(Self);
  FHandlers := TDictionary<string, TRuneEventProc>.Create(TStringComparer.Ordinal);
  FRttiCtx := TRttiContext.Create;
end;

destructor TRuneDispatcher.Destroy;
begin
  if FForm <> nil then
    FForm.RemoveFreeNotification(Self);
  FCallbackError.Free;
  FHandlers.Free;
  FRttiCtx.Free;
  inherited;
end;

procedure TRuneDispatcher.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (AComponent = FForm) then
    FForm := nil;
end;

procedure TRuneDispatcher.RequireOwnerThread;
begin
  if TThread.CurrentThread.ThreadID <> FOwnerThread then
    raise ERuneDispatchError.Create('Dispatch Rune events on the thread that owns the dispatcher');
end;

procedure TRuneDispatcher.SaveCallbackError(const AControlName, AKind: string; ACause: TObject);
begin
  TMonitor.Enter(Self);
  try
    if (FCallbackError = nil) and (TInterlocked.CompareExchange(FCallbackRecordingFailed, 0, 0) = 0) then
      FCallbackError := ERuneDispatchError.CreateCause(AControlName, AKind, ACause);
  finally
    TMonitor.Exit(Self);
  end;
end;

class procedure TRuneDispatcher.ValidateNames(const AName, AKind: string);
begin
  if (AName = '') or (AKind = '') or (Pos(#0, AName) > 0) or (Pos(#0, AKind) > 0) then
    raise ERuneDispatchError.Create('A nonempty, NUL-free control name and event kind are required');
end;

class function TRuneDispatcher.MakeKey(const AName, AKind: string): string;
begin
  // C strings cannot contain NUL; unlike ':' this delimiter cannot collide.
  Result := RuneControlKey(AName) + #0 + RuneControlKey(AKind);
end;

procedure TRuneDispatcher.RegisterHandler(const AControlName, AEventKind: string; const AHandler: TRuneEventProc);
var
  Key: string;
begin
  RequireOwnerThread;
  ValidateNames(AControlName, AEventKind);
  Key := MakeKey(AControlName, AEventKind);
  if Assigned(AHandler) then
    FHandlers.AddOrSetValue(Key, AHandler)
  else
    FHandlers.Remove(Key);
end;

function CanInvokeRuneMethod(Method: TRttiMethod; out Arity: Integer): Boolean;
var
  Params: TArray<TRttiParameter>;
begin
  Result := False;
  Arity := 0;
  // Classic name-only RTTI cannot prove the signature. Never infer that
  // an unknown parameter list means no parameters.
  if not Method.HasExtendedInfo or (Method.MethodKind <> mkProcedure) or Method.IsClassMethod or Method.IsStatic or not(Method.Visibility in [mvPublic, mvPublished]) then
    Exit;
  Params := Method.GetParameters;
  Arity := Length(Params);
  if Arity = 0 then
    Exit(True);
  Result := (Arity = 1) and (Params[0].ParamType <> nil) and (Params[0].ParamType.Handle = TypeInfo(string)) and (Params[0].Flags * [pfVar, pfOut, pfArray, pfAddress, pfReference] = []);
end;

function TRuneDispatcher.TryInvokeRtti(const AName, AKind, APayload: string): Boolean;
var
  T: TRttiType;
  Method, Candidate: TRttiMethod;
  MethodName: string;
  NameFound: Boolean;
  Arity, CandidateArity: Integer;
begin
  Result := False;
  if (FForm = nil) or not IsValidIdent(AName) or not IsValidIdent(AKind) then
    Exit;
  MethodName := RuneControlKey(AName + '_' + AKind);
  T := FRttiCtx.GetType(FForm.ClassType);
  while T <> nil do
  begin
    NameFound := False;
    Candidate := nil;
    CandidateArity := 0;
    for Method in T.GetDeclaredMethods do
      if RuneControlKey(Method.Name) = MethodName then
      begin
        NameFound := True;
        if not CanInvokeRuneMethod(Method, Arity) then
          Continue;
        if Candidate <> nil then
          raise ERuneDispatchError.CreateEvent(AName, AKind, 'Ambiguous RTTI handler overloads');
        Candidate := Method;
        CandidateArity := Arity;
      end;
    if Candidate <> nil then
    begin
      if CandidateArity = 0 then
        Candidate.Invoke(FForm, [])
      else
        Candidate.Invoke(FForm, [TValue.From<string>(APayload)]);
      Exit(True);
    end;
    // Respect Delphi's nearest declaring type when a name is shadowed.
    if NameFound then
      Exit;
    T := T.BaseType;
  end;
end;

function IsLiveClickTarget(Control: TControl): Boolean;
var
  Node: TFmxObject;
begin
  // The blueprint form may be hidden; non-persisted FMX tab/scroll content
  // wrappers also carry presentation state, not the authored Rune state.
  Node := Control;
  while Node is TControl do
  begin
    if ((Node = Control) or Node.Stored) and (not TControl(Node).Enabled or not TControl(Node).Visible) then
      Exit(False);
    Node := Node.Parent;
  end;
  Result := True;
end;

function TRuneDispatcher.TryInvokeControlOnClick(const AName, AKind: string): Boolean;
var
  C: TControl;
begin
  Result := False;
  if (FForm = nil) or (RuneControlKey(AKind) <> 'press') then
    Exit;
  C := FindRuneControl(FForm, AName);
  if (C <> nil) and IsLiveClickTarget(C) and Assigned(C.OnClick) then
  begin
    C.OnClick(C);
    Result := True;
  end;
end;

procedure TRuneDispatcher.Dispatch(const AControlName, AEventKind, APayload: string);
var
  Handler: TRuneEventProc;
begin
  try
    RequireOwnerThread;
    ValidateNames(AControlName, AEventKind);
    if FHandlers.TryGetValue(MakeKey(AControlName, AEventKind), Handler) then
      Handler(APayload)
    else if not TryInvokeRtti(AControlName, AEventKind, APayload) then
      TryInvokeControlOnClick(AControlName, AEventKind);
  except
    on E: ERuneDispatchError do
      if (E.ControlName <> '') or (E.EventKind <> '') then
        raise
      else
        raise ERuneDispatchError.CreateCause(AControlName, AEventKind, E);
    else
      raise ERuneDispatchError.CreateCause(AControlName, AEventKind, ExceptObject);
  end;
end;

procedure TRuneDispatcher.CheckCallbackError;
var
  Pending: ERuneDispatchError;
  RecordingFailed: Boolean;
begin
  RequireOwnerThread;
  TMonitor.Enter(Self);
  try
    Pending := FCallbackError;
    FCallbackError := nil;
    RecordingFailed := TInterlocked.Exchange(FCallbackRecordingFailed, 0) <> 0;
  finally
    TMonitor.Exit(Self);
  end;
  if Pending <> nil then
    raise Pending;
  if RecordingFailed then
    raise ERuneDispatchError.Create('Rune event handler failed and its details could not be retained');
end;

function DecodeCallbackUtf8(Value: PAnsiChar): string;
var
  Size: Integer;
begin
  if Value = nil then
    Exit('');
  Size := MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, Value, -1, nil, 0);
  if Size <= 0 then
    raise ERuneProtocolError.Create('Invalid UTF-8 in the Rune callback');
  if Size = 1 then
    Exit('');
  SetLength(Result, Size);
  if MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, Value, -1, PWideChar(Result), Size) <> Size then
    raise ERuneProtocolError.Create('Could not decode the Rune callback');
  SetLength(Result, Size - 1);
end;

// DCC64 takes XML documentation for this cdecl callback from its implementation.
/// <summary>Copy borrowed UTF-8 data and route the callback to its Delphi dispatcher.</summary>
/// <param name="AUserData">A live TRuneDispatcher pointer, or nil to ignore the event.</param>
/// <param name="AControlName">The borrowed NUL-terminated UTF-8 control ID.</param>
/// <param name="AEventKind">The borrowed NUL-terminated UTF-8 event kind.</param>
/// <param name="APayloadUtf8">Borrowed UTF-8 event data, or nil for an empty payload.</param>
/// <remarks>No Delphi exception may cross the C callback. Check errors with CheckCallbackError.</remarks>
procedure RuneEventTrampoline(AUserData: Pointer; AControlName, AEventKind, APayloadUtf8: PAnsiChar); cdecl;
var
  D: TRuneDispatcher;
  ControlName, EventKind, Payload: string;
begin
  if AUserData = nil then
    Exit;
  D := TRuneDispatcher(AUserData);
  // Even an exception while constructing diagnostic text must not unwind
  // through Rust. The owner will get a typed fallback after the call.
  try
    try
      D.RequireOwnerThread;
      if (AControlName = nil) or (AEventKind = nil) then
        raise ERuneDispatchError.Create('Missing event name');
      ControlName := DecodeCallbackUtf8(AControlName);
      EventKind := DecodeCallbackUtf8(AEventKind);
      Payload := DecodeCallbackUtf8(APayloadUtf8);
      D.Dispatch(ControlName, EventKind, Payload);
    except
      D.SaveCallbackError(ControlName, EventKind, ExceptObject);
    end;
  except
    TInterlocked.Exchange(D.FCallbackRecordingFailed, 1);
  end;
end;

end.
