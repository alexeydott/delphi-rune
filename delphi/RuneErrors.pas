unit RuneErrors;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}

interface

uses
{$IFDEF FPC}
  SysUtils;
{$ELSE}
  System.SysUtils;
{$ENDIF}

type
  /// <summary>Base class for failures reported by the Delphi Rune framework.</summary>
{$IFDEF FPC}
  ERuneError = class(Exception)
  public
    constructor Create(const Msg: UnicodeString); reintroduce;
  end;
{$ELSE}
  ERuneError = class(Exception);
{$ENDIF}

  /// <summary>A raw bridge call returned a non-success status.</summary>
  /// <remarks>Operation and Status preserve the exact native status and its context.</remarks>
  ERuneBridgeError = class(ERuneError)
  private
    FOperation: string;
    FStatus: Integer;
  public
    /// <summary>Create an exception with the failing operation and native status.</summary>
    constructor CreateStatus(const AOperation: string; AStatus: Integer;
      const ADetail: string = '');
    /// <summary>The Delphi-side name of the failed call or operation.</summary>
    property Operation: string read FOperation;
    /// <summary>The unchanged integer status from the bridge ABI.</summary>
    property Status: Integer read FStatus;
  end;

  /// <summary>A managed animation capability, target, argument, or native playback command failed.</summary>
  ERuneAnimationError = class(ERuneBridgeError);
  /// <summary>The selected bridge does not provide the optional rectangle fill API.</summary>
  ERuneFillUnavailableError = class(ERuneBridgeError);
  /// <summary>The selected bridge does not provide in-place layout updates for existing controls.</summary>
  ERuneLayoutUnavailableError = class(ERuneBridgeError);

  /// <summary>The selected library is missing all or part of the optional theme v1 API.</summary>
  ERuneThemeUnavailableError = class(ERuneBridgeError);

  /// <summary>The selected library lacks at least one of the two typed control v1 entry points.</summary>
  ERuneControlUnavailableError = class(ERuneBridgeError);
  /// <summary>The control generation/revision no longer matches. Read the current control before retrying.</summary>
  ERuneControlStaleError = class(ERuneBridgeError);

  /// <summary>A Ribbon import, state update, or action failed. Operation and Status preserve the failed call.</summary>
  ERuneRibbonError = class(ERuneBridgeError);
  /// <summary>The Ribbon generation or revision changed. Read the current snapshot before retrying an application-owned update.</summary>
  ERuneRibbonStaleError = class(ERuneRibbonError);
  /// <summary>The loaded DLL does not implement all three v1 Ribbon entry points.</summary>
  ERuneRibbonUnavailableError = class(ERuneRibbonError);

  /// <summary>The native bridge could not be found, loaded, or fully resolved.</summary>
  /// <remarks>No partially resolved bridge is exposed; Message describes the failing lookup,
  /// candidate or required export. The positive ErrorCode is not a Rust operation status.</remarks>
  EBridgeLoadError = class(ERuneBridgeError)
  private
    function GetErrorCode: Integer;
  public
    /// <summary>A Win32 loader error or a platform-independent RUNE_LOAD_* code.</summary>
    property ErrorCode: Integer read GetErrorCode;
  end;

  /// <summary>The host rejected an argument, encoding, schema, target or range.</summary>
  ERuneBridgeInputError = class(ERuneBridgeError);

  /// <summary>A bridge operation failed to write its requested output.</summary>
  ERuneBridgeIOError = class(ERuneBridgeError);

  /// <summary>The supplied output buffer cannot hold the current result.</summary>
  ERuneBridgeBufferError = class(ERuneBridgeError);

  /// <summary>The blocking native Rune window call did not complete successfully.</summary>
  ERuneWindowError = class(ERuneBridgeError);

  /// <summary>A Delphi-Rust payload or buffer violated the bridge protocol.</summary>
  ERuneProtocolError = class(ERuneError);

  /// <summary>The FMX design cannot be represented by the bridge snapshot.</summary>
  ERuneSerializationError = class(ERuneError);

  /// <summary>An event could not be dispatched, or its Delphi handler failed.</summary>
  /// <remarks>The cause is copied, never retained as a live Delphi exception object.</remarks>
  ERuneDispatchError = class(ERuneError)
  private
    FControlName, FEventKind: string;
    FCauseClass, FCauseMessage, FBridgeOperation: string;
    FHasBridgeStatus: Boolean;
    FBridgeStatus: Integer;
  public
    /// <summary>Describe a dispatch error with its control and event context.</summary>
    constructor CreateEvent(const AControlName, AEventKind, AMessage: string);
    /// <summary>Copy information from a caught exception for synchronous reporting.</summary>
    constructor CreateCause(const AControlName, AEventKind: string; ACause: TObject);
    /// <summary>The routed control ID, when it was known.</summary>
    property ControlName: string read FControlName;
    /// <summary>The routed event kind, when it was known.</summary>
    property EventKind: string read FEventKind;
    /// <summary>The original handler exception's class name, if any.</summary>
    property CauseClass: string read FCauseClass;
    /// <summary>The original handler exception's diagnostic text, if any.</summary>
    property CauseMessage: string read FCauseMessage;
    /// <summary>Whether the cause was a typed native status error.</summary>
    property HasBridgeStatus: Boolean read FHasBridgeStatus;
    /// <summary>The original status when HasBridgeStatus is true.</summary>
    property BridgeStatus: Integer read FBridgeStatus;
    /// <summary>The original bridge operation when HasBridgeStatus is true.</summary>
    property BridgeOperation: string read FBridgeOperation;
  end;

implementation

{$IFDEF FPC}
constructor ERuneError.Create(const Msg: UnicodeString);
begin
  inherited Create(UTF8Encode(Msg));
end;
{$ENDIF}

constructor ERuneBridgeError.CreateStatus(const AOperation: string; AStatus: Integer;
  const ADetail: string);
var Msg: string;
begin
  FOperation := AOperation;
  FStatus := AStatus;
{$IFDEF FPC}
  Msg := AOperation + ' failed (rune_bridge status ' + UnicodeString(IntToStr(AStatus)) + ')';
{$ELSE}
  Msg := Format('%s failed (rune_bridge status %d)', [AOperation, AStatus]);
{$ENDIF}
  if ADetail <> '' then Msg := Msg + ': ' + ADetail;
  inherited Create(Msg);
end;

function EBridgeLoadError.GetErrorCode: Integer;
begin
  Result := Status;
end;

function EventMessage(const AControlName, AEventKind, ADetail: string): string;
begin
  if (AControlName = '') and (AEventKind = '') then
    Result := 'Rune event: ' + ADetail
  else
{$IFDEF FPC}
    Result := 'Rune event "' + AControlName + '" / "' + AEventKind + '": ' + ADetail;
{$ELSE}
    Result := Format('Rune event "%s" / "%s": %s', [AControlName, AEventKind, ADetail]);
{$ENDIF}
end;

constructor ERuneDispatchError.CreateEvent(const AControlName, AEventKind, AMessage: string);
begin
  FControlName := AControlName;
  FEventKind := AEventKind;
  inherited Create(EventMessage(FControlName, FEventKind, AMessage));
end;

constructor ERuneDispatchError.CreateCause(const AControlName, AEventKind: string; ACause: TObject);
var
  Existing: ERuneDispatchError;
  Info, Msg: string;
begin
  FControlName := AControlName;
  FEventKind := AEventKind;
  if ACause is ERuneDispatchError then
  begin
    Existing := ERuneDispatchError(ACause);
    if Existing.ControlName <> '' then FControlName := Existing.ControlName;
    if Existing.EventKind <> '' then FEventKind := Existing.EventKind;
    FCauseClass := Existing.CauseClass;
    FCauseMessage := Existing.CauseMessage;
    FHasBridgeStatus := Existing.HasBridgeStatus;
    FBridgeStatus := Existing.BridgeStatus;
    FBridgeOperation := Existing.BridgeOperation;
    // The trampoline may copy a failure already wrapped by public Dispatch.
    // Do not prepend another event prefix or lose the original native cause.
    if (Existing.ControlName <> '') or (Existing.EventKind <> '') then
      Msg := UnicodeString(Existing.Message)
    else
      Msg := EventMessage(FControlName, FEventKind, UnicodeString(Existing.Message));
  end
  else
  begin
    if ACause <> nil then FCauseClass := UnicodeString(ACause.ClassName);
    if ACause is Exception then FCauseMessage := UnicodeString(Exception(ACause).Message)
    else FCauseMessage := 'A non-Exception object was raised';
    if ACause is ERuneBridgeError then
    begin
      FHasBridgeStatus := True;
      FBridgeStatus := ERuneBridgeError(ACause).Status;
      FBridgeOperation := ERuneBridgeError(ACause).Operation;
    end;
    Info := FCauseMessage;
    if FCauseClass <> '' then Info := FCauseClass + ': ' + Info;
    Msg := EventMessage(FControlName, FEventKind, Info);
  end;
  inherited Create(Msg);
end;

end.
