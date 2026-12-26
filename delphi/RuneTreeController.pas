// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTreeController;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
  RuneBridge,RuneErrors,RuneHostController,RuneTreeModel,RuneTreePages,RuneTreePageScope;

type
  /// <summary>Exact typed publication outcome, including all prior source-job retirement results.</summary>
  TRuneTreePublishResult=record
    Outcome:TRuneTreeRegistryResult;
    NativeStatus:Integer;
    Publication:TRuneTreePublication; // only rtrAccepted
    Retired:TRuneTreePageRetirements;
    ErrorClass:string;
  end;
  /// <summary>Exact native read outcome; a state is usable only on accepted readback. Includes prior page retirement diagnostics.</summary>
  TRuneTreeReadResult=record
    Outcome:TRuneTreeRegistryResult;
    NativeStatus:Integer;
    State:TRuneTreeState; // only rtrAccepted
    Retired:TRuneTreePageRetirements;
    ErrorClass:string;
  end;
  /// <summary>Outcome of binding an exact asynchronous page job; only a bound result authorizes starting the job.</summary>
  TRuneTreeBindResult=record
    Outcome:TRuneTreeWorkBindResult;
    Retired:TRuneTreePageRetirements;
    ErrorClass:string;
  end;

  /// <summary>One bounded passive owner tree on one exact current document mount.</summary>
  /// <remarks>Caller owns this ownerless component and its actual source data.
  /// No implicit query, branch load, cursor action, ordinary stock proposal or
  /// optimistic selection is forwarded. All work is UI-owner-thread only.
  /// After native detach/replacement/close an old scope never reattaches;
  /// collect TakeRetiredPages and create a new scope on a fresh native tree.</remarks>
  TRuneTreeController=class(TRuneTreePageScope)
  private
    FDoc:TRuneHostController;
    FName:string;
    FExactAttachment:UInt64;
    function Ready:Boolean;
    function Publish(Kind:TRuneTreePublicationKind;const Expected:TRuneTreeVersion;
      const Completed:TRuneTreePageReceipt;const Json:string;InstallNodes:Cardinal):TRuneTreePublishResult;
    procedure FinishOwnerOperation;
  protected
    procedure Notification(AComponent:TComponent;Operation:TOperation);override;
  public
    /// <summary>Create an ownerless scope on the owner UI thread and register the exact current document tree node.</summary>
    constructor Create(Doc:TRuneHostController;const NodeName:string);reintroduce;
    /// <summary>Retire the exact current document attachment and reject destruction during an outstanding owner turn.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Release the retired scope and its weak document notification; collect terminal retirements before freeing the controller.</summary>
    destructor Destroy;override;
    /// <summary>Fresh passive source publication; cannot adopt an already-installed owner model.</summary>
    /// <remarks>The bounded size probe and one known-no-effect retry are owned by this controller.
    /// The caller must not repeat an accepted or uncertain source publication.</remarks>
    function Install(const Snapshot:TRuneTreeSnapshot):TRuneTreePublishResult;
    /// <summary>Exact compare-and-swap full loaded outline, no source business replay.</summary>
    function ReplaceAt(const Expected:TRuneTreeVersion;const Snapshot:TRuneTreeSnapshot):TRuneTreePublishResult;
    /// <summary>Complete one exact issued asynchronous page, not a rebased or reused token.</summary>
    function CompletePage(const Receipt:TRuneTreePageReceipt;const Snapshot:TRuneTreeSnapshot):TRuneTreePublishResult;
    /// <summary>Read and reattest exact native state and complete current owner page identities.</summary>
    function ReadState:TRuneTreeReadResult;reintroduce;
    /// <summary>Bind an independent source job before starting it; only rtwBound authorizes start.</summary>
    function BindPageWork(const Receipt:TRuneTreePageReceipt;const Work:IRuneTreePageCancellation):TRuneTreeBindResult;
    /// <summary>Explicitly retire this exact scope; never adopt or replay old work.</summary>
    procedure Detach;
    /// <summary>Exact document node name supplied when this controller was created.</summary>
    property NodeName:string read FName;
  end;

implementation
uses RuneWireUtf8;

const MaxBytes=16*1024*1024;

procedure Bad(const Detail:string);
begin raise ERuneProtocolError.Create('Owner tree controller: '+Detail) end;

function DecodeOutput(const Data:TBytes;Required:Cardinal):string;
var U:UTF8String;I:Integer;
begin
  if(Required<2)or(Required>MaxBytes)or(Required>Cardinal(Length(Data)))then Bad('invalid native output size');
  if Data[Required-1]<>0 then Bad('missing output NUL');
  for I:=0 to Integer(Required)-2 do if Data[I]=0 then Bad('embedded output NUL');
  SetLength(U,Integer(Required)-1);Move(Data[0],U[1],Length(U));
{$IFDEF FPC}Result:=UTF8Decode(U);{$ELSE}Result:=UTF8ToString(U);{$ENDIF}
  if WireEncode(Result)<>U then Bad('invalid native UTF8 output')
end;

constructor TRuneTreeController.Create(Doc:TRuneHostController;const NodeName:string);
begin
  inherited Create;
  if(Doc=nil)or(csDestroying in Doc.ComponentState)then Bad('live document required');
  FDoc:=Doc;FName:=NodeName;FDoc.FreeNotification(Self);
  FExactAttachment:=FDoc.RegisterTreePageScope(NodeName,Self)
end;

function TRuneTreeController.Ready:Boolean;
begin
  CheckOwnerThread;
  Result:=(FDoc<>nil)and(Attachment<>0)and(PageRegistry.Attachment=Attachment)and
    not Busy and FDoc.TreePageScopeLive(Self,Attachment)
end;

procedure TRuneTreeController.Notification(AComponent:TComponent;Operation:TOperation);
begin
  inherited;
  if(Operation=opRemove)and(AComponent=FDoc)then FDoc:=nil;
  // No source work in component notification. Normal host terminal has
  // already retired pages; unexpected weak loss fails Ready closed.
end;

procedure TRuneTreeController.Detach;
begin
  CheckOwnerThread;
  if Busy then Bad('defer detach until owner page turn returns');
  if FExactAttachment=0 then Exit;
  if FDoc<>nil then FDoc.ReleaseTreePageScope(Self,FExactAttachment)
  else RetireNativeAttachment(FExactAttachment)
end;

procedure TRuneTreeController.BeforeDestruction;
begin Detach; inherited end;

destructor TRuneTreeController.Destroy;
begin
  if FDoc<>nil then FDoc.RemoveFreeNotification(Self);
  FDoc:=nil;inherited
end;

procedure TRuneTreeController.FinishOwnerOperation;
begin
  EndOperation;
  if FDoc<>nil then
  begin
    // Prior unknown/accepted-output-lost result already owns its exact old
    // retirement report. Revoke the matching document route, no second cancel.
    if(PageRegistry.Attachment=0)and(Attachment<>0)then
      FDoc.ReleaseTreePageScope(Self,FExactAttachment)
    else FDoc.TreePageDeliverySettled
  end
end;

function TRuneTreeController.Publish(Kind:TRuneTreePublicationKind;const Expected:TRuneTreeVersion;
  const Completed:TRuneTreePageReceipt;const Json:string;InstallNodes:Cardinal):TRuneTreePublishResult;
var Turn:TRuneTreePublicationTurn;Native:TRuneTreeNativePublication;
  U:UTF8String;Data:TBytes;Required,Capacity:Cardinal;Growth:UInt64;Entered,Returned:Boolean;
  Pub:TRuneTreePublication;Code:Integer;
  procedure CallPatch(Buffer:PAnsiChar;Bytes:Cardinal);
  var Permit:TRuneTreeRawPermit;
  begin
    Entered:=False;Returned:=False;
    Permit:=ReserveRawCall(rtrkPatch);
    try Code:=FDoc.OwnerTreeRawPatch(Self,FExactAttachment,Permit,U,Buffer,Bytes,Required,Entered)
    finally DiscardRawCall(Permit) end;
    Returned:=True;Result.NativeStatus:=Code;
    // Native success is recorded before any decode/allocation/diagnostic.
    if Code=RUNE_OK then Native:=rtnAcceptedOutputLost
    else if not Entered then Native:=rtnKnownNoEffect
    else case Code of
      RUNE_BUFFER_TOO_SMALL,RUNE_BUSY,RUNE_BAD_ARGUMENT,RUNE_BAD_UTF8,RUNE_BAD_DATA,
      RUNE_BAD_RANGE,RUNE_WRONG_THREAD,RUNE_UNSUPPORTED:Native:=rtnKnownNoEffect;
      // Stale/missing exact prior authority is not permission to continue
      // issuing work from an unverified old source, even if this call did not mutate.
      RUNE_STALE,RUNE_BAD_TARGET:Native:=rtnUnknown;
    else Native:=rtnUnknown end
  end;
begin
  Result:=Default(TRuneTreePublishResult);Result.NativeStatus:=RUNE_STALE;
  if not Ready then Exit;
  U:=WireEncode(Json); // validate/encode before opening native turn
  BeginOperation;
  try
    if not PageRegistry.BeginPublication(FExactAttachment,Kind,Expected,Completed,Turn)then Exit;
    Native:=rtnKnownNoEffect;Entered:=False;Returned:=False;Pub:=Default(TRuneTreePublication);
    try
      try
        // First call is a bounded size preflight with no mutation. The same
        // exact registry stays locked. Retry ONLY known BUFFER_TOO_SMALL,
        // not unknown or accepted output, and at most once in this operation.
        CallPatch(nil,0);
        if Code=RUNE_BUFFER_TOO_SMALL then
        begin
          if(Required<2)or(Required>MaxBytes)then Bad('invalid patch size preflight');
          Capacity:=Required;
          if Kind=rtpkInstall then
          begin
            // Every rejected/short Install reserves a nonreused UInt64
            // generation. Between the size probe and this one retry it may
            // grow to 20 decimal digits (even due to other native hosts).
            // The Install response has one version plus at most one pending
            // expected version per validated snapshot node, and no retired
            // receipts. Reserve every possible extra digit without inventing
            // an identity or retrying any accepted/unknown-effect result.
            Growth:=(UInt64(InstallNodes)+1)*19;
            if Growth>UInt64(MaxBytes-Required) then Capacity:=MaxBytes
            else Capacity:=Required+Cardinal(Growth)
          end;
          SetLength(Data,Integer(Capacity));
          CallPatch(PAnsiChar(@Data[0]),Capacity);
          if Code=RUNE_OK then begin
            Pub:=ReadRuneTreePublication(DecodeOutput(Data,Required));Native:=rtnAccepted
          end
        end
      except
        on E:Exception do begin
          if Entered and not Returned then begin Native:=rtnUnknown;Result.NativeStatus:=RUNE_RUNTIME_ERROR end;
          try Result.ErrorClass:=string(E.ClassName)except end
        end
      else
        if Entered and not Returned then begin Native:=rtnUnknown;Result.NativeStatus:=RUNE_RUNTIME_ERROR end
      end
    finally
      // Always consume exact turn, including malformed/short/unknown response.
      // Known no-effect preserves prior authority; accepted-output-lost and
      // unknown consume its preallocated exact old retirement reserve.
      Result.Outcome:=PageRegistry.FinishPublication(Turn,Native,Pub,Result.Retired)
    end;
    if Result.Outcome=rtrAccepted then Result.Publication:=Pub
  finally
    try FinishOwnerOperation
    except on E:Exception do begin
      // A post-return cleanup fault cannot rewrite an already accepted/unknown
      // native outcome or discard the exact retirement report.
      try if Result.ErrorClass=''then Result.ErrorClass:=string(E.ClassName)except end
    end end
  end
end;

function TRuneTreeController.Install(const Snapshot:TRuneTreeSnapshot):TRuneTreePublishResult;
begin Result:=Publish(rtpkInstall,Default(TRuneTreeVersion),Default(TRuneTreePageReceipt),RuneTreeInstallJson(Snapshot),Length(Snapshot.Nodes)) end;

function TRuneTreeController.ReplaceAt(const Expected:TRuneTreeVersion;const Snapshot:TRuneTreeSnapshot):TRuneTreePublishResult;
begin Result:=Publish(rtpkReplace,Expected,Default(TRuneTreePageReceipt),RuneTreeReplaceJson(Expected,Snapshot),0) end;

function TRuneTreeController.CompletePage(const Receipt:TRuneTreePageReceipt;const Snapshot:TRuneTreeSnapshot):TRuneTreePublishResult;
begin Result:=Publish(rtpkComplete,Receipt.Expected,Receipt,RuneTreeCompletePageJson(Receipt,Snapshot),0) end;

function TRuneTreeController.ReadState:TRuneTreeReadResult;
var Required,Capacity:Cardinal;Data:TBytes;S:TRuneTreeState;Current:TRuneTreePageReceipts;
  I:Integer;Code:Integer;Retire:Boolean;
  function CallGet(Buffer:PAnsiChar;Bytes:Cardinal):Integer;
  var Permit:TRuneTreeRawPermit;
  begin
    Permit:=ReserveRawCall(rtrkGet);
    try Result:=FDoc.OwnerTreeRawGet(Self,FExactAttachment,Permit,Buffer,Bytes,Required)
    finally DiscardRawCall(Permit) end
  end;
begin
  Result:=Default(TRuneTreeReadResult);Result.NativeStatus:=RUNE_STALE;
  if not Ready or not PageRegistry.Version.Valid then Exit;
  BeginOperation;Retire:=False;
  try
    try
      Code:=CallGet(nil,0);Result.NativeStatus:=Code;
      if Code=RUNE_OK then
      begin
        if(Required<2)or(Required>MaxBytes)then Bad('invalid read size');
        Capacity:=Required;SetLength(Data,Integer(Capacity));
        Code:=CallGet(PAnsiChar(@Data[0]),Capacity);Result.NativeStatus:=Code;
        if Code=RUNE_OK then
        begin
          S:=ReadRuneTreeState(DecodeOutput(Data,Required));
          Current:=PageRegistry.Current(FExactAttachment);
          Retire:=S.Interactive or not S.Version.Matches(PageRegistry.Version)or(Length(Current)<>Length(S.Pending));
          if not Retire then for I:=0 to High(Current)do
            if not Current[I].Matches(S.Pending[I])then begin Retire:=True;Break end;
          if not Retire then begin Result.State:=S;Result.Outcome:=rtrAccepted end
        end
      end;
      if(Code<>RUNE_OK)and(Code<>RUNE_BUSY)and(Code<>RUNE_BUFFER_TOO_SMALL)then Retire:=True
    except on E:Exception do begin
      Retire:=True;try Result.ErrorClass:=string(E.ClassName)except end
    end else Retire:=True end;
    if Retire then begin
      PageRegistry.Retire(FExactAttachment,Result.Retired);Result.Outcome:=rtrUncertain
    end else if Result.Outcome<>rtrAccepted then Result.Outcome:=rtrNoEffect
  finally
    try FinishOwnerOperation except on E:Exception do try if Result.ErrorClass=''then Result.ErrorClass:=string(E.ClassName)except end end
  end
end;

function TRuneTreeController.BindPageWork(const Receipt:TRuneTreePageReceipt;const Work:IRuneTreePageCancellation):TRuneTreeBindResult;
begin
  Result:=Default(TRuneTreeBindResult);
  if not Ready then Exit;
  BeginOperation;
  try
    Result.Outcome:=PageRegistry.BindWork(FExactAttachment,Receipt,Work,Result.Retired,Result.ErrorClass)
  finally
    try FinishOwnerOperation except on E:Exception do try if Result.ErrorClass=''then Result.ErrorClass:=string(E.ClassName)except end end
  end
end;
end.
