// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableController;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  Classes, SysUtils,
{$ELSE}
  System.Classes, System.SysUtils,
{$ENDIF}
  RuneBridge, RuneErrors, RuneHostController, RuneTableModel;

type
  /// <summary>Invalid state, declaration, lifetime or thread of a table controller.</summary>
  ERuneTableControllerError = class(ERuneError);

  /// <summary>The owner table generation or revision is stale; read current state before a new update.</summary>
  ERuneTableStaleError = class(ERuneBridgeError);

  /// <summary>The application's proposal handler raised; its external effects are not assumed rolled back.</summary>
  ERuneTableOwnerError = class(ERuneError)
  private
    FCauseClass, FCauseMessage: string;
  public
    /// <summary>Record copied error details without retaining the exception object or retrying it.</summary>
    constructor CreateCause(Cause: TObject);
    /// <summary>Original application exception type.</summary>
    property CauseClass: string read FCauseClass;
    /// <summary>Original application exception message.</summary>
    property CauseMessage: string read FCauseMessage;
  end;

  /// <summary>An acknowledged source commit was followed by a failed or uncertain view update.</summary>
  /// <remarks>Never repeat the business operation. Read the authoritative
  /// source and synchronize the view independently. A display failure cannot
  /// reverse a committed database transaction.</remarks>
  ERuneTableViewSyncError = class(ERuneTableOwnerError);

  /// <summary>Default is rejection. Mark an external commit as soon as it succeeds,
  /// then provide a complete snapshot. Neither method calls the bridge.</summary>
  TRuneTableReply = record
  private
    FCommitted, FPublish: Boolean;
    FSnapshot: TRuneTableSnapshot;
  public
    /// <summary>Record that a source operation cannot safely be replayed.
    /// Call immediately after success, before reading the replacement rows.</summary>
    procedure MarkSourceCommitted;
    /// <summary>Supply a detached complete replacement to publish at the proposal version.
    /// Without this call the proposal is rejected, or reported as a view sync error
    /// if a source commit was marked.</summary>
    procedure PublishSnapshot(const Value: TRuneTableSnapshot);
    /// <summary>True once the owner explicitly marked an external source commit.</summary>
    property SourceCommitted: Boolean read FCommitted;
    /// <summary>True when an authoritative replacement was provided.</summary>
    property HasSnapshot: Boolean read FPublish;
  end;

  /// <summary>Apply one accepted interactive proposal in application code, or leave Reply untouched to reject.</summary>
  /// <remarks>No automatic dataset cursor movement, sorting, editing, posting, or
  /// validation is performed by this SDK. Check domain authorization and source
  /// version in the handler. Do not pump messages or reconfigure/destroy the table
  /// controller in this callback. Use the deferred receipt path for modal or
  /// otherwise deferred work.</remarks>
  TRuneTableProposalHandler = procedure(const Proposal: TRuneTableProposal;
    const Current: TRuneTableState; var Reply: TRuneTableReply) of object;

  /// <summary>Opaque receipt tied to one controller attachment and capture sequence.</summary>
  /// <remarks>Copy and queue it on the owning UI thread. Consume in capture order at most once;
  /// a stale receipt is rejected rather than invoking a different or newer source.</remarks>
  TRuneTableReceipt = record
  private
    FAttachment, FSerial: UInt64;
    FProposal: TRuneTableProposal;
    function GetProposal: TRuneTableProposal;
  public
    /// <summary>Detached copy of the rendered proposal, including its width array.
    /// Editing this copy cannot change the captured receipt.</summary>
    property Proposal: TRuneTableProposal read GetProposal;
  end;

  /// <summary>Portable typed, source-owned table controller. One finite table node per instance.</summary>
  /// <remarks>The caller owns the table data and the document. Attach does not overwrite
  /// OnControlEvent; call HandleEvent from the document's existing route exactly once.
  /// For deferred work, call CaptureEvent then DispatchReceipt once in FIFO order outside
  /// native dispatch. Only rpdUnclaimed may fall through to other handlers. No RTTI action
  /// invocation, database observation, polling or implicit data modifications.
  /// The document and the optional handler receiver are weak component dependencies.
  /// All calls and component destruction are confined to the creating UI thread.</remarks>
  TRuneTableController = class(TComponent)
  private
    FDoc: TRuneHostController;
    FReceiver: TComponent;
    FHandler: TRuneTableProposalHandler;
    FId: string;
    FThread: NativeUInt;
    FTreeGeneration, FOwnerGeneration, FAttachment, FCaptured, FConsumed: UInt64;
    FBusy, FInputAllowed: Boolean;
    procedure SetInputAllowed(Value: Boolean);
    procedure CheckThread;
    procedure CheckIdle;
    function Attached: Boolean;
    procedure RequireAttachment;
    procedure RequireInstalled;
    function NativeRead: TRuneTableState;
    function NativePatch(const Json: string): TRuneTableVersion;
    function PublishAt(const Expected: TRuneTableVersion; const Snapshot: TRuneTableSnapshot): TRuneTableVersion;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Create a controller confined to its creating UI thread.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Release borrowed document and receiver registrations, not the native table itself.</summary>
    destructor Destroy; override;
    /// <summary>Reject destruction during an active operation.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Bind to an existing named table node, then explicitly Install.
    /// Receiver and Handler may both be nil for an owner-published display-only table.</summary>
    procedure Attach(Doc: TRuneHostController; const Id: string; Receiver: TComponent;
      Handler: TRuneTableProposalHandler);
    /// <summary>Bind to an already installed owner table. The native version is read, not reset.</summary>
    procedure AttachExisting(Doc: TRuneHostController; const Id: string; Receiver: TComponent;
      Handler: TRuneTableProposalHandler);
    /// <summary>Forget the attachment and its receipts. Does not delete the native table.</summary>
    procedure Detach;
    /// <summary>Retire all locally captured receipts without changing the native table or its version.
    /// Call when a native owner becomes hidden, inactive or blocked by a modal operation.</summary>
    procedure InvalidateReceipts;
    /// <summary>Install ownership once into the attached legacy table; return the committed version.</summary>
    function Install(const Snapshot: TRuneTableSnapshot): TRuneTableVersion;
    /// <summary>Read the current authoritative native snapshot and its eligibility interval.</summary>
    function ReadState: TRuneTableState; reintroduce;
    /// <summary>Publish a complete snapshot against an exact prior version.
    /// Return its committed version directly, without a second readback.</summary>
    function ReplaceAt(const Expected: TRuneTableVersion; const Snapshot: TRuneTableSnapshot): TRuneTableVersion;
    /// <summary>Claim and copy one matching table_proposal. Handled means captured, not committed.
    /// A malformed, stale-attachment or reentrant receipt is rejected without fallback.</summary>
    function CaptureEvent(const Event: TRuneHostEvent; out Receipt: TRuneTableReceipt): TRuneProjectionDecision;
    /// <summary>Revalidate the rendered version, eligibility interval and keys before invoking the owner,
    /// then publish its answer at that exact version. Consume each receipt once.</summary>
    function DispatchReceipt(const Receipt: TRuneTableReceipt): TRuneProjectionDecision;
    /// <summary>Immediate form of CaptureEvent followed by DispatchReceipt. No automatic retry.</summary>
    function HandleEvent(const Event: TRuneHostEvent): TRuneProjectionDecision;
    /// <summary>Exact attached node ID, retained as a claim if a dependency is destroyed.</summary>
    property NodeId: string read FId;
    /// <summary>Owner-supplied native input gate, true by default for standalone use.
    /// Disabling retires earlier receipts and prevents both capture and dispatch until enabled.
    /// Update this from native host visibility, activation and modal state; Rune's scope covers
    /// the Rune tree, not every external toolkit ancestor.</summary>
    property InputAllowed: Boolean read FInputAllowed write SetInputAllowed;
  end;

implementation

uses
{$IFDEF FPC}
  SyncObjs,
{$ELSE}
  System.SyncObjs,
{$IFDEF MSWINDOWS}
  Winapi.Windows,
{$ENDIF}
{$ENDIF}
  RuneWireUtf8;

var
  TicketLock: TCriticalSection;
  LastTicket: UInt64;

procedure Bad(const Why: string);
begin
  raise ERuneTableControllerError.Create(Why)
end;

procedure Stale(const Why: string);
begin
  raise ERuneTableStaleError.CreateStatus('owner table', RUNE_STALE, Why)
end;

function NewAttachment: UInt64;
begin
  TicketLock.Acquire;
  try
    if LastTicket = High(UInt64) then Bad('Owner table attachment identity exhausted');
    Inc(LastTicket);
    Result := LastTicket
  finally
    TicketLock.Release
  end
end;

function ThreadIdNow: NativeUInt;
begin
{$IFDEF FPC}
  Result := System.GetCurrentThreadID;
{$ELSE}
{$IFDEF MSWINDOWS}
  Result := GetCurrentThreadId;
{$ELSE}
  Result := TThread.CurrentThread.ThreadID;
{$ENDIF}
{$ENDIF}
end;

constructor ERuneTableOwnerError.CreateCause(Cause: TObject);
var Detail: string;
begin
  if Cause <> nil then
  begin
    FCauseClass := string(Cause.ClassName);
    if Cause is Exception then
      FCauseMessage := string(Exception(Cause).Message)
    else
      FCauseMessage := 'A non-Exception object was raised';
  end;
  if Cause = nil then
    Detail := 'No authoritative replacement snapshot was provided.'
  else
    Detail := FCauseClass + ': ' + FCauseMessage;
  if Self is ERuneTableViewSyncError then
    inherited Create('Owner source commit already succeeded; synchronize the table independently, never replay the operation. ' + Detail)
  else
    inherited Create('Owner table callback raised; its source effects are unknown. Do not automatically retry. ' + Detail)
end;

procedure TRuneTableReply.MarkSourceCommitted;
begin
  FCommitted := True
end;

procedure TRuneTableReply.PublishSnapshot(const Value: TRuneTableSnapshot);
begin
  FSnapshot := Value.Clone;
  FPublish := True
end;

function TRuneTableReceipt.GetProposal: TRuneTableProposal;
begin
  Result := FProposal;
  Result.Widths := Copy(FProposal.Widths, 0, Length(FProposal.Widths))
end;

constructor TRuneTableController.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FThread := ThreadIdNow;
  FInputAllowed := True
end;

procedure TRuneTableController.CheckThread;
begin
  if FThread <> ThreadIdNow then Bad('Owner table requires its creating UI thread')
end;

procedure TRuneTableController.CheckIdle;
begin
  CheckThread;
  if FBusy then Bad('Cannot reconfigure an owner table during an active operation')
end;

procedure TRuneTableController.BeforeDestruction;
begin
  CheckIdle;
  inherited
end;

destructor TRuneTableController.Destroy;
begin
  Detach;
  inherited
end;

procedure TRuneTableController.Notification(AComponent: TComponent; Operation: TOperation);
begin
  if Operation = opRemove then
  begin
    if AComponent = FDoc then FDoc := nil;
    if AComponent = FReceiver then
    begin
      FReceiver := nil;
      FHandler := nil
    end
  end;
  inherited
end;

function TRuneTableController.Attached: Boolean;
begin
  Result := (FDoc <> nil) and not (csDestroying in FDoc.ComponentState) and
    FDoc.HasTree and (FDoc.Generation = FTreeGeneration) and (FAttachment <> 0)
end;

procedure TRuneTableController.RequireAttachment;
begin
  CheckThread;
  if not Attached then Stale('explicit attachment to a current document is required')
end;

procedure TRuneTableController.RequireInstalled;
begin
  RequireAttachment;
  if FOwnerGeneration = 0 then Bad('Install or attach to an existing owner table first')
end;

procedure TRuneTableController.Attach(Doc: TRuneHostController; const Id: string;
  Receiver: TComponent; Handler: TRuneTableProposalHandler);
var Ticket: UInt64;
begin
  CheckIdle;
  if FAttachment <> 0 then Bad('Detach the current owner table first');
  if (Doc = nil) or (csDestroying in Doc.ComponentState) or not Doc.HasTree or
     (Length(WireEncode(Id)) = 0) then Bad('A live document and exact table ID are required');
  if (Receiver = nil) <> (not Assigned(Handler)) then
    Bad('Provide both the receiver and its typed callback, or neither');
  if (Receiver <> nil) and ((Receiver = Self) or (csDestroying in Receiver.ComponentState) or
     (TMethod(Handler).Data <> Pointer(Receiver))) then
    Bad('The proposal callback must belong to its explicitly supplied live receiver');
  Ticket := NewAttachment;
  Doc.FreeNotification(Self);
  try
    if (Receiver <> nil) and (Receiver <> Doc) then Receiver.FreeNotification(Self);
  except
    Doc.RemoveFreeNotification(Self);
    raise
  end;
  FDoc := Doc;
  FReceiver := Receiver;
  FHandler := Handler;
  FId := Id;
  FAttachment := Ticket;
  FTreeGeneration := Doc.Generation;
  FOwnerGeneration := 0;
  FCaptured := 0;
  FConsumed := 0
end;

procedure TRuneTableController.AttachExisting(Doc: TRuneHostController; const Id: string;
  Receiver: TComponent; Handler: TRuneTableProposalHandler);
var S: TRuneTableState;
begin
  Attach(Doc, Id, Receiver, Handler);
  try
    S := NativeRead;
    FOwnerGeneration := S.Version.Generation
  except
    Detach;
    raise
  end
end;

procedure TRuneTableController.Detach;
var Doc: TRuneHostController;
  Receiver: TComponent;
begin
  CheckIdle;
  Doc := FDoc;
  Receiver := FReceiver;
  FDoc := nil;
  FReceiver := nil;
  FHandler := nil;
  FId := '';
  FAttachment := 0;
  FTreeGeneration := 0;
  FOwnerGeneration := 0;
  FCaptured := 0;
  FConsumed := 0;
  if Doc <> nil then Doc.RemoveFreeNotification(Self);
  if (Receiver <> nil) and (Receiver <> Doc) then Receiver.RemoveFreeNotification(Self)
end;

procedure TRuneTableController.InvalidateReceipts;
begin
  CheckThread;
  // Captures up to this point are retired; future captures have larger serials.
  // This cannot roll back an owner action already executing.
  FConsumed := FCaptured
end;

procedure TRuneTableController.SetInputAllowed(Value: Boolean);
begin
  CheckThread;
  FInputAllowed := Value;
  if not Value then InvalidateReceipts
end;

function TRuneTableController.NativeRead: TRuneTableState;
begin
  RequireAttachment;
  Result := ReadRuneTableState(FDoc.ReadTableJson(FId));
  if (FOwnerGeneration <> 0) and (Result.Version.Generation <> FOwnerGeneration) then
    Stale('the attached owner table was replaced')
end;

function TRuneTableController.NativePatch(const Json: string): TRuneTableVersion;
begin
  RequireAttachment;
  try
    FDoc.PatchTableJson(FId, Json, Result.Generation, Result.Revision)
  except
    on E: ERuneBridgeError do
      if E.Status = RUNE_STALE then
        Stale('the expected owner table version no longer matches')
      else
        raise
  end;
  if not Result.Valid then
    raise ERuneProtocolError.Create('Owner table patch returned an invalid committed version')
end;

function TRuneTableController.ReadState: TRuneTableState;
begin
  RequireInstalled;
  Result := NativeRead
end;

function TRuneTableController.Install(const Snapshot: TRuneTableSnapshot): TRuneTableVersion;
begin
  CheckIdle;
  RequireAttachment;
  if FOwnerGeneration <> 0 then Bad('Ownership already installed; use ReplaceAt');
  FBusy := True;
  try
    Result := NativePatch(RuneTableInstallJson(Snapshot));
    FOwnerGeneration := Result.Generation
  finally
    FBusy := False
  end
end;

function TRuneTableController.PublishAt(const Expected: TRuneTableVersion;
  const Snapshot: TRuneTableSnapshot): TRuneTableVersion;
begin
  RequireInstalled;
  if (not Expected.Valid) or (Expected.Generation <> FOwnerGeneration) then
    Stale('expected owner table generation does not match the attachment');
  Result := NativePatch(RuneTableReplaceJson(Expected, Snapshot));
  if (Result.Generation <> Expected.Generation) or (Expected.Revision = High(UInt64)) or
     (Result.Revision <> Expected.Revision + 1) then
    raise ERuneProtocolError.Create('Owner table patch returned an inconsistent committed version')
end;

function TRuneTableController.ReplaceAt(const Expected: TRuneTableVersion;
  const Snapshot: TRuneTableSnapshot): TRuneTableVersion;
begin
  CheckIdle;
  FBusy := True;
  try
    Result := PublishAt(Expected, Snapshot)
  finally
    FBusy := False
  end
end;

function TRuneTableController.CaptureEvent(const Event: TRuneHostEvent;
  out Receipt: TRuneTableReceipt): TRuneProjectionDecision;
begin
  CheckThread;
  Receipt := Default(TRuneTableReceipt);
  Result := rpdUnclaimed;
  if (FId = '') or (Event.ControlId <> FId) or (Event.Kind <> 'table_proposal') then Exit;
  Result := rpdRejected;
  if FBusy or not FInputAllowed or not Attached or (FOwnerGeneration = 0) or
     (FReceiver = nil) or not Assigned(FHandler) then Exit;
  try
    Receipt.FProposal := ReadRuneTableProposal(Event.Payload)
  except
    on ERuneProtocolError do Exit
  end;
  if Receipt.FProposal.Version.Generation <> FOwnerGeneration then Exit;
  if FCaptured = High(UInt64) then Bad('Owner table receipt identity exhausted');
  Inc(FCaptured);
  Receipt.FAttachment := FAttachment;
  Receipt.FSerial := FCaptured;
  Result := rpdHandled
end;

function TRuneTableController.DispatchReceipt(const Receipt: TRuneTableReceipt): TRuneProjectionDecision;
var
  Current: TRuneTableState;
  Proposal: TRuneTableProposal;
  Reply: TRuneTableReply;
  Owner: TComponent;
  Handler: TRuneTableProposalHandler;
begin
  CheckThread;
  Result := rpdRejected;
  if FBusy or not FInputAllowed or not Attached or (FOwnerGeneration = 0) or
     (Receipt.FAttachment <> FAttachment) or (Receipt.FSerial <= FConsumed) or
     (Receipt.FSerial > FCaptured) or (FReceiver = nil) or
     (csDestroying in FReceiver.ComponentState) or not Assigned(FHandler) then Exit;
  // Consumed even if the proposal is stale, the source rejects it, or a subsequent
  // source/bridge call raises. Never automatically replay the captured user action.
  FConsumed := Receipt.FSerial;
  FBusy := True;
  Reply := Default(TRuneTableReply);
  try
    try
      Current := ReadState;
    except
      on ERuneTableStaleError do Exit
    end;
    Proposal := Receipt.GetProposal;
    if not FInputAllowed or not Proposal.Eligible(Current) or not Attached or
       (FReceiver = nil) or not Assigned(FHandler) then Exit;
    Owner := FReceiver;
    Handler := FHandler;
    try
      Handler(Proposal, Current, Reply)
    except
      if Reply.SourceCommitted then
        raise ERuneTableViewSyncError.CreateCause(ExceptObject)
      else
        raise ERuneTableOwnerError.CreateCause(ExceptObject)
    end;
    if not Reply.HasSnapshot then
    begin
      if Reply.SourceCommitted then raise ERuneTableViewSyncError.CreateCause(nil);
      Exit
    end;
    try
      if not Attached or (FReceiver <> Owner) then
        Stale('the owner table attachment changed while handling the proposal');
      PublishAt(Receipt.FProposal.Version, Reply.FSnapshot)
    except
      if Reply.SourceCommitted then
        raise ERuneTableViewSyncError.CreateCause(ExceptObject)
      else
        raise
    end;
    Result := rpdHandled
  finally
    FBusy := False
  end
end;

function TRuneTableController.HandleEvent(const Event: TRuneHostEvent): TRuneProjectionDecision;
var Receipt: TRuneTableReceipt;
begin
  Result := CaptureEvent(Event, Receipt);
  if Result = rpdHandled then Result := DispatchReceipt(Receipt)
end;

initialization
  TicketLock := TCriticalSection.Create;
finalization
  TicketLock.Free;

end.
