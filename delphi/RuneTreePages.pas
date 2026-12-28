// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTreePages;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC} Classes, SysUtils, SyncObjs, Generics.Collections,
{$ELSE} System.Classes, System.SysUtils, System.SyncObjs, System.Generics.Collections, {$ENDIF}
  RuneErrors, RuneTreeModel;

type
  /// <summary>Independent cancellation handle for one exact source page job.</summary>
  /// <remarks>Not a source component or input receipt. Bind before starting the job.
  /// Cancel must not replay source business or pump/destroy/rebind the registry.
  /// The registry calls a bound handle at most once; the owner retains no
  /// borrowed native pointer in this interface. Reference counting must not
  /// invoke owner business; release occurs under the same reentry guard.
  /// A failed release is reported separately, never implicitly retried.</remarks>
  IRuneTreePageCancellation = interface
    ['{5BF679CE-32C5-4ECA-9DB2-272687F80218}']
    /// <summary>Request cancellation of the supplied exact detached page job once, without replaying source work or reentering the registry.</summary>
    procedure Cancel(const Receipt: TRuneTreePageReceipt);
  end;

  /// <summary>Exact page retirement outcome; failures are never retried implicitly.</summary>
  TRuneTreePageRetireKind = (rprNoWork, rprCanceled, rprCancelFailed, rprCompleted);
  /// <summary>Full retired identity and copied diagnostic class, never a stale owner pointer.</summary>
  TRuneTreePageRetirement = record
    Receipt: TRuneTreePageReceipt;
    Kind: TRuneTreePageRetireKind;
    ErrorClass: string;
    /// <summary>Release of the exact detached owned handle was uncertain.</summary>
    ReleaseFailed: Boolean;
    /// <summary>Copied release exception class, independent of cancellation status.</summary>
    ReleaseErrorClass: string;
  end;
  /// <summary>Ordered detached retirement reports for exact prior page receipts, including cancellation and release failures.</summary>
  TRuneTreePageRetirements = array of TRuneTreePageRetirement;

  /// <summary>Registry result following an actual accepted native publication.</summary>
  /// <remarks>Stale means this registry/attachment is not the supplied exact one.
  /// Uncertain means an accepted response failed prior-registry proof; all old
  /// current jobs were retired without granting new work. Never replay source.</remarks>
  TRuneTreeRegistryResult = (rtrStale, rtrAccepted, rtrUncertain, rtrNoEffect);

  /// <summary>Exact native publication turn; only the controller that began it can finish it once.</summary>
  TRuneTreePublicationTurn = record
  private
    FRegistry, FSerial: UInt64;
  end;
  /// <summary>Kind of exact native tree publication: fresh install, full replacement or completion of an issued page.</summary>
  TRuneTreePublicationKind = (rtpkInstall, rtpkReplace, rtpkComplete);
  /// <summary>Classify native return before decoding; unknown effect is never a reason to retry.</summary>
  TRuneTreeNativePublication = (rtnKnownNoEffect, rtnAccepted, rtnAcceptedOutputLost, rtnUnknown);
  /// <summary>Uncertain reference acquisition retires all old known work; no new job may start.</summary>
  TRuneTreeWorkBindResult = (rtwRejected, rtwBound, rtwUncertain);

  /// <summary>Owner-thread registry of actual accepted full source page receipts.</summary>
  /// <remarks>This is not an ordinary input dispatcher or an independent source
  /// authority. The typed controller calls Accept only after native success,
  /// leaves registry unchanged on known-no-effect native short/reject, and
  /// invokes Retire before successful document replacement/detach/destruction.
  /// Exact raw publication and source token lifetimes remain owner controlled.</remarks>
  TRuneTreePageRegistry = class
  private type
    TEntry = record
      Receipt: TRuneTreePageReceipt;
      Work: IRuneTreePageCancellation;
    end;
    TEntries = array of TEntry;
  private
    FThread: NativeUInt;
    FRegistry, FTurnSerial: UInt64;
    FAttachment, FHighAttachment: UInt64;
    FVersion: TRuneTreeVersion;
    FEntries: TEntries;
    FRetirementReserve: TRuneTreePageRetirements;
    FTurn: TRuneTreePublicationTurn;
    FTurnKind: TRuneTreePublicationKind;
    FTurnCompleteIndex: Integer;
    FBusy: Boolean;
    procedure OwnerOnly;
    procedure OwnerIdle;
    function SameAttachment(Attachment: UInt64): Boolean;
    function Find(const Receipt: TRuneTreePageReceipt): Integer;
    function PrepareCurrent(const Publication: TRuneTreePublication;
      out Entries: TEntries; out Reserve: TRuneTreePageRetirements): Boolean;
    function MatchRetired(const Publication: TRuneTreePublication;
      CompleteIndex: Integer): Boolean;
    procedure CancelDetached(var Old: TEntries; CompleteIndex: Integer;
      var Retired: TRuneTreePageRetirements);
    function LoseCurrent(CompleteIndex: Integer;
      out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
    function ExactTurn(const Turn: TRuneTreePublicationTurn): Boolean;
    function GetNativeTurnActive:Boolean;
    procedure ClearTurn;
  public
    /// <summary>Create on the owner UI thread.</summary>
    constructor Create;
    /// <summary>Forbid accidental destruction with live registry, not normal controller teardown.</summary>
    /// <remarks>The controller must call Retire and report the returned exact debt outcomes first.</remarks>
    procedure BeforeDestruction; override;
    /// <summary>Begin a new exact nonrecycled controller attachment after retiring the prior one.</summary>
    procedure Attach(Attachment: UInt64);
    /// <summary>Read-only preflight for an exact fresh installation.</summary>
    function CanInstall(Attachment: UInt64): Boolean;
    /// <summary>Read-only preflight for a replacement of the current exact version.</summary>
    function CanReplace(Attachment: UInt64; const Expected: TRuneTreeVersion): Boolean;
    /// <summary>Read-only preflight for the same exact issued page, not a reused source token.</summary>
    function CanComplete(Attachment: UInt64; const Receipt: TRuneTreePageReceipt): Boolean;
    /// <summary>Lock exact prior state and its preallocated ordered retirement debt before calling native.</summary>
    /// <remarks>Always finish this turn once, including known-no-effect short/reject and uncertain exceptions.
    /// No user callback or other publication may mutate this registry during the native call and decode.</remarks>
    function BeginPublication(Attachment: UInt64; Kind: TRuneTreePublicationKind;
      const Expected: TRuneTreeVersion; const Completed: TRuneTreePageReceipt;
      out Turn: TRuneTreePublicationTurn): Boolean;
    /// <summary>Spend the matching exact turn and publish only a verified accepted response.</summary>
    /// <remarks>Native success before an invalid/lost output is accepted-output-lost; unknown native effect
    /// retires all prior exact jobs and grants no new work. Known no-effect preserves the registry.</remarks>
    function FinishPublication(const Turn: TRuneTreePublicationTurn; Native: TRuneTreeNativePublication;
      const Publication: TRuneTreePublication; out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
    /// <summary>Apply accepted native install output; no new jobs are started implicitly.</summary>
    function AcceptInstall(Attachment: UInt64; const Publication: TRuneTreePublication;
      out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
    /// <summary>Apply accepted full replacement and retire every exact old receipt.</summary>
    function AcceptReplace(Attachment: UInt64; const Expected: TRuneTreeVersion;
      const Publication: TRuneTreePublication;
      out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
    /// <summary>Apply accepted completion; exact completed work is not canceled.</summary>
    function AcceptComplete(Attachment: UInt64; const Receipt: TRuneTreePageReceipt;
      const Publication: TRuneTreePublication;
      out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
    /// <summary>Accepted/uncertain native response without trustworthy decoded retirement output.</summary>
    /// <remarks>No new work. An exactly known completed receipt may be excluded from cancellation
    /// only if native completion was verified accepted. Otherwise pass HasKnownCompleted=False.</remarks>
    function LoseAccepted(Attachment: UInt64; const Expected: TRuneTreeVersion;
      HasKnownCompleted: Boolean; const Completed: TRuneTreePageReceipt;
      out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
    /// <summary>Bind an independent cancellation handle to the exact currently issued page once.</summary>
    /// <remarks>Bind before starting work; only rtwBound permits a job. Rejection leaves the caller's
    /// handle untouched. An uncertain reference acquisition retires all known prior jobs and reports
    /// their exact debt; never cancel/release/retry the unaccepted handle or start its job.</remarks>
    function BindWork(Attachment: UInt64; const Receipt: TRuneTreePageReceipt;
      const Work: IRuneTreePageCancellation; out Retired: TRuneTreePageRetirements;
      out ErrorClass: string): TRuneTreeWorkBindResult;
    /// <summary>Detached accepted current receipts, in exact publication order.</summary>
    function Current(Attachment: UInt64): TRuneTreePageReceipts;
    /// <summary>Retire the matching attachment once; cancel all actual bound prior jobs outside the worker.</summary>
    function Retire(Attachment: UInt64; out Retired: TRuneTreePageRetirements): Boolean;
    /// <summary>Current nonrecycled controller attachment, or zero after retirement.</summary>
    property Attachment: UInt64 read FAttachment;
    /// <summary>Accepted exact version; invalid before installation/after retirement.</summary>
    property Version: TRuneTreeVersion read FVersion;
    /// <summary>True while old detached cancellation handles are being settled.</summary>
    property Busy: Boolean read FBusy;
    /// <summary>True only during the prepared native call/decode turn, never owner cancellation/reference work or Finish.</summary>
    property NativeTurnActive:Boolean read GetNativeTurnActive;
    /// <summary>Internal nonrecycled registry instance identity for scoped raw permits.</summary>
    property Identity:UInt64 read FRegistry;
  end;

implementation

{$IF DEFINED(MSWINDOWS)}
uses {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF};
{$ENDIF}

const MaxNodes = 4096;

var RegistryLock: {$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF};
  LastRegistry: UInt64;

function ThreadNow: NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}
  Result := GetCurrentThreadId
{$ELSEIF DEFINED(FPC)}
  Result := System.GetCurrentThreadID
{$ELSE}
  Result := TThread.CurrentThread.ThreadID
{$ENDIF}
end;

procedure Bad(const Msg: string);
begin
  raise ERuneTreeModelError.Create(Msg)
end;

constructor TRuneTreePageRegistry.Create;
begin
  inherited Create;
  FThread := ThreadNow;
  RegistryLock.Acquire;
  try
    if LastRegistry = High(UInt64) then Bad('Tree page registry identity exhausted');
    Inc(LastRegistry); FRegistry := LastRegistry
  finally RegistryLock.Release end
end;

procedure TRuneTreePageRegistry.OwnerOnly;
begin
  if ThreadNow <> FThread then Bad('Tree page registry requires its owner thread')
end;

procedure TRuneTreePageRegistry.OwnerIdle;
begin
  OwnerOnly;
  if FBusy then Bad('Tree page retirement callback is active')
end;

procedure TRuneTreePageRegistry.BeforeDestruction;
begin
  OwnerIdle;
  if (FAttachment <> 0) or (Length(FEntries) <> 0) or (Length(FRetirementReserve) <> 0) then
    Bad('Retire the exact tree page registry before destroying it');
  inherited
end;

function TRuneTreePageRegistry.SameAttachment(Attachment: UInt64): Boolean;
begin
  Result := (Attachment <> 0) and (Attachment = FAttachment)
end;

procedure TRuneTreePageRegistry.Attach(Attachment: UInt64);
begin
  OwnerIdle;
  if (FAttachment <> 0) or (Length(FEntries) <> 0) or (Length(FRetirementReserve) <> 0) or
     (Attachment = 0) or (Attachment <= FHighAttachment) then
    Bad('Tree page attachment is live, invalid or recycled');
  FHighAttachment := Attachment;
  FAttachment := Attachment;
  FVersion := Default(TRuneTreeVersion)
end;

function TRuneTreePageRegistry.Find(const Receipt: TRuneTreePageReceipt): Integer;
var I: Integer;
begin
  Result := -1;
  if not Receipt.Valid then Exit;
  for I := 0 to High(FEntries) do
    if FEntries[I].Receipt.Matches(Receipt) then Exit(I)
end;

function TRuneTreePageRegistry.CanInstall(Attachment: UInt64): Boolean;
begin
  OwnerIdle;
  Result := SameAttachment(Attachment) and not FVersion.Valid and (Length(FEntries) = 0)
end;

function TRuneTreePageRegistry.CanReplace(Attachment: UInt64;
  const Expected: TRuneTreeVersion): Boolean;
begin
  OwnerIdle;
  Result := SameAttachment(Attachment) and Expected.Valid and FVersion.Matches(Expected)
end;

function TRuneTreePageRegistry.CanComplete(Attachment: UInt64;
  const Receipt: TRuneTreePageReceipt): Boolean;
begin
  Result := CanReplace(Attachment, Receipt.Expected) and (Find(Receipt) >= 0)
end;

function TRuneTreePageRegistry.PrepareCurrent(const Publication: TRuneTreePublication;
  out Entries: TEntries; out Reserve: TRuneTreePageRetirements): Boolean;
var I: Integer; R: TRuneTreePageReceipt;
  Parents, Requests, PriorRequests: TDictionary<string, Boolean>;
begin
  Result := False; Entries := nil; Reserve := nil;
  if not Publication.Version.Valid or (Length(Publication.Current) > MaxNodes) or
     (Length(Publication.Retired) > MaxNodes) then Exit;
  Parents := TDictionary<string, Boolean>.Create;
  try
    Requests := TDictionary<string, Boolean>.Create;
    try
      PriorRequests := TDictionary<string, Boolean>.Create;
      try
        for I := 0 to High(FEntries) do PriorRequests.Add(FEntries[I].Receipt.Request.Wire, True);
        SetLength(Entries, Length(Publication.Current));
        // Every future old-debt report is fully allocated at admission,
        // before the next irreversible native publication can even begin.
        SetLength(Reserve, Length(Publication.Current));
        for I := 0 to High(Publication.Current) do
        begin
          R := Publication.Current[I];
          if not R.Valid or not R.Expected.Matches(Publication.Version) or
             Parents.ContainsKey(R.ParentKey.Wire) or Requests.ContainsKey(R.Request.Wire) or
             PriorRequests.ContainsKey(R.Request.Wire) then Exit;
          Parents.Add(R.ParentKey.Wire, True);
          Requests.Add(R.Request.Wire, True);
          Entries[I].Receipt := R; Reserve[I].Receipt := R
        end;
        Result := True
      finally PriorRequests.Free end
    finally Requests.Free end
  finally Parents.Free end
end;

function TRuneTreePageRegistry.MatchRetired(const Publication: TRuneTreePublication;
  CompleteIndex: Integer): Boolean;
var I, J, ExpectedCount: Integer;
begin
  Result := False;
  if (CompleteIndex < -1) or (CompleteIndex >= Length(FEntries)) then Exit;
  ExpectedCount := Length(FEntries);
  if CompleteIndex >= 0 then Dec(ExpectedCount);
  if Length(Publication.Retired) <> ExpectedCount then Exit;
  J := 0;
  for I := 0 to High(FEntries) do
    if I <> CompleteIndex then
    begin
      if not Publication.Retired[J].Matches(FEntries[I].Receipt) then Exit;
      Inc(J)
    end;
  Result := J = ExpectedCount
end;

procedure TRuneTreePageRegistry.CancelDetached(var Old: TEntries; CompleteIndex: Integer;
  var Retired: TRuneTreePageRetirements);
var I: Integer;
begin
  // All result storage was allocated before local registry publication.
  // Already-detached exact work handles can't be started/rebound here.
  FBusy := True;
  try
    for I := 0 to High(Old) do
    begin
      if I = CompleteIndex then Retired[I].Kind := rprCompleted
      else if Old[I].Work = nil then Retired[I].Kind := rprNoWork
      else
      begin
        try
          Old[I].Work.Cancel(Old[I].Receipt);
          Retired[I].Kind := rprCanceled
        except
          on E: Exception do
          begin
            Retired[I].Kind := rprCancelFailed;
            try Retired[I].ErrorClass := string(E.ClassName) except end
          end
        else Retired[I].Kind := rprCancelFailed end
      end;
      // Release every detached handle under the same reentry/destruction
      // guard, independently of cancellation. Delphi _IntfClear clears the
      // owned slot before _Release. If another runtime leaves it nonnil on
      // a throwing release, disarm that slot without a second _Release:
      // the external release effect is unknown, never safe to retry.
      try
        Old[I].Work := nil
      except
        on E: Exception do
        begin
          Retired[I].ReleaseFailed := True;
          try Retired[I].ReleaseErrorClass := string(E.ClassName) except end
        end
      else Retired[I].ReleaseFailed := True end;
      if Old[I].Work <> nil then
      begin
        Retired[I].ReleaseFailed := True;
        Pointer(Old[I].Work) := nil
      end;
    end;
    Old := nil
  finally FBusy := False end
end;

function TRuneTreePageRegistry.LoseCurrent(CompleteIndex: Integer;
  out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
var Old: TEntries;
begin
  Old := FEntries;
  Retired := FRetirementReserve;
  FRetirementReserve := nil;
  FEntries := nil;
  FVersion := Default(TRuneTreeVersion);
  FAttachment := 0;
  CancelDetached(Old, CompleteIndex, Retired);
  Result := rtrUncertain
end;

function TRuneTreePageRegistry.ExactTurn(const Turn: TRuneTreePublicationTurn): Boolean;
begin
  Result := FBusy and (FTurn.FSerial <> 0) and (Turn.FRegistry = FRegistry) and
    (Turn.FRegistry = FTurn.FRegistry) and (Turn.FSerial = FTurn.FSerial)
end;

function TRuneTreePageRegistry.GetNativeTurnActive:Boolean;
begin Result:=FBusy and(FTurn.FSerial<>0) end;

procedure TRuneTreePageRegistry.ClearTurn;
begin
  FTurn := Default(TRuneTreePublicationTurn);
  FTurnCompleteIndex := -1
end;

function TRuneTreePageRegistry.BeginPublication(Attachment: UInt64;
  Kind: TRuneTreePublicationKind; const Expected: TRuneTreeVersion;
  const Completed: TRuneTreePageReceipt; out Turn: TRuneTreePublicationTurn): Boolean;
var I, CompleteIndex: Integer;
begin
  Turn := Default(TRuneTreePublicationTurn);
  OwnerIdle;
  Result := False; CompleteIndex := -1;
  case Kind of
    rtpkInstall: if not CanInstall(Attachment) or (Expected.Generation <> 0) or
      (Expected.Revision <> 0) then Exit;
    rtpkReplace: if not CanReplace(Attachment, Expected) then Exit;
    rtpkComplete:
      begin
        if not CanReplace(Attachment, Expected) or not Completed.Expected.Matches(Expected) then Exit;
        CompleteIndex := Find(Completed);
        if CompleteIndex < 0 then Exit
      end;
  else Exit end;
  // No irreversible raw call until all exact old identities already have
  // allocated terminal report slots. No callbacks or extra AddRef here.
  if Length(FRetirementReserve) <> Length(FEntries) then Bad('Tree page retirement reserve mismatch');
  for I := 0 to High(FEntries) do
    if not FRetirementReserve[I].Receipt.Matches(FEntries[I].Receipt) then
      Bad('Tree page retirement reserve identity mismatch');
  if FTurnSerial = High(UInt64) then Bad('Tree page native turn identity exhausted');
  Inc(FTurnSerial);
  FTurn.FRegistry := FRegistry; FTurn.FSerial := FTurnSerial;
  FTurnKind := Kind; FTurnCompleteIndex := CompleteIndex;
  FBusy := True; Turn := FTurn; Result := True
end;

function TRuneTreePageRegistry.FinishPublication(const Turn: TRuneTreePublicationTurn;
  Native: TRuneTreeNativePublication; const Publication: TRuneTreePublication;
  out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
var Next, Old: TEntries; NextReserve: TRuneTreePageRetirements;
  Kind: TRuneTreePublicationKind; CompleteIndex: Integer; Valid: Boolean;
begin
  Retired := nil; OwnerOnly;
  if not ExactTurn(Turn) then Exit(rtrStale);
  Kind := FTurnKind; CompleteIndex := FTurnCompleteIndex;
  ClearTurn; // consume once before any potential source work/destructor
  try
    if Native = rtnKnownNoEffect then Exit(rtrNoEffect);
    if Native = rtnUnknown then Exit(LoseCurrent(-1, Retired));
    if Native = rtnAcceptedOutputLost then Exit(LoseCurrent(CompleteIndex, Retired));
    if Native <> rtnAccepted then Exit(LoseCurrent(-1, Retired));
    // Native success is irreversible. Any decode/next-state preparation
    // failure still owns preallocated prior debt, never old live authority.
    try
      if Kind = rtpkInstall then
        Valid := (Publication.Version.Revision = 1) and (Length(Publication.Retired) = 0)
      else
        Valid := (FVersion.Revision <> High(UInt64)) and
          (Publication.Version.Generation = FVersion.Generation) and
          (Publication.Version.Revision = FVersion.Revision + 1) and
          MatchRetired(Publication, CompleteIndex);
      if Valid then Valid := PrepareCurrent(Publication, Next, NextReserve)
    except Valid := False end;
    if not Valid then Exit(LoseCurrent(CompleteIndex, Retired));
    Old := FEntries;
    Retired := FRetirementReserve;
    // Atomic owner bookkeeping, without allocation or source callback.
    FEntries := Next; FRetirementReserve := NextReserve; FVersion := Publication.Version;
    CancelDetached(Old, CompleteIndex, Retired);
    Result := rtrAccepted
  finally FBusy := False end
end;

function TRuneTreePageRegistry.AcceptInstall(Attachment: UInt64;
  const Publication: TRuneTreePublication;
  out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
var Turn: TRuneTreePublicationTurn;
begin
  Retired := nil;
  if not BeginPublication(Attachment,rtpkInstall,Default(TRuneTreeVersion),
    Default(TRuneTreePageReceipt),Turn) then Exit(rtrStale);
  Result := FinishPublication(Turn,rtnAccepted,Publication,Retired)
end;

function TRuneTreePageRegistry.AcceptReplace(Attachment: UInt64; const Expected: TRuneTreeVersion;
  const Publication: TRuneTreePublication;
  out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
var Turn: TRuneTreePublicationTurn;
begin
  Retired := nil;
  if not BeginPublication(Attachment,rtpkReplace,Expected,Default(TRuneTreePageReceipt),Turn) then Exit(rtrStale);
  Result := FinishPublication(Turn,rtnAccepted,Publication,Retired)
end;

function TRuneTreePageRegistry.AcceptComplete(Attachment: UInt64; const Receipt: TRuneTreePageReceipt;
  const Publication: TRuneTreePublication;
  out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
var Turn: TRuneTreePublicationTurn;
begin
  Retired := nil;
  if not BeginPublication(Attachment,rtpkComplete,Receipt.Expected,Receipt,Turn) then Exit(rtrStale);
  Result := FinishPublication(Turn,rtnAccepted,Publication,Retired)
end;

function TRuneTreePageRegistry.LoseAccepted(Attachment: UInt64; const Expected: TRuneTreeVersion;
  HasKnownCompleted: Boolean; const Completed: TRuneTreePageReceipt;
  out Retired: TRuneTreePageRetirements): TRuneTreeRegistryResult;
var Turn: TRuneTreePublicationTurn; Kind: TRuneTreePublicationKind;
begin
  Retired := nil;
  OwnerIdle;
  if HasKnownCompleted then Kind := rtpkComplete
  else if FVersion.Valid then Kind := rtpkReplace
  else Kind := rtpkInstall;
  if not BeginPublication(Attachment,Kind,Expected,Completed,Turn) then Exit(rtrStale);
  Result := FinishPublication(Turn,rtnAcceptedOutputLost,Default(TRuneTreePublication),Retired)
end;

function TRuneTreePageRegistry.BindWork(Attachment: UInt64; const Receipt: TRuneTreePageReceipt;
  const Work: IRuneTreePageCancellation; out Retired: TRuneTreePageRetirements;
  out ErrorClass: string): TRuneTreeWorkBindResult;
var I, J: Integer;
begin
  OwnerIdle;
  Result := rtwRejected; Retired := nil; ErrorClass := '';
  if not SameAttachment(Attachment) or (Work = nil) then Exit;
  I := Find(Receipt);
  if (I < 0) or (FEntries[I].Work <> nil) then Exit;
  for J := 0 to High(FEntries) do
    if FEntries[J].Work = Work then Exit; // one live exact handle, one job
  // A user-defined reference count implementation is not allowed to
  // destroy/reconfigure this exact registry during ownership transfer.
  FBusy := True;
  try
    try
      FEntries[I].Work := Work;
      Result := rtwBound
    except
      on E: Exception do
      begin
        try ErrorClass := string(E.ClassName) except end;
        Result := rtwUncertain
      end
    else Result := rtwUncertain end;
    if Result = rtwUncertain then
    begin
      // No job was authorized. A throwing AddRef gives no proof that an
      // acquired reference is owed. Never Cancel or Release this uncertain
      // new slot. Retire every OTHER previously accepted exact work handle.
      Pointer(FEntries[I].Work) := nil;
      LoseCurrent(-1, Retired)
    end
  finally FBusy := False end
end;

function TRuneTreePageRegistry.Current(Attachment: UInt64): TRuneTreePageReceipts;
var I: Integer;
begin
  OwnerIdle;
  Result := nil;
  if not SameAttachment(Attachment) then Exit;
  SetLength(Result, Length(FEntries));
  for I := 0 to High(FEntries) do Result[I] := FEntries[I].Receipt
end;

function TRuneTreePageRegistry.Retire(Attachment: UInt64;
  out Retired: TRuneTreePageRetirements): Boolean;
begin
  OwnerIdle;
  Retired := nil;
  Result := SameAttachment(Attachment);
  if Result then LoseCurrent(-1, Retired)
end;

initialization
  RegistryLock := {$IFDEF FPC}SyncObjs.TCriticalSection{$ELSE}System.SyncObjs.TCriticalSection{$ENDIF}.Create;
finalization
  RegistryLock.Free;

end.
