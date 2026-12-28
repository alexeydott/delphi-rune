// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneNativeImeFence;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
type
  /// <summary>Adapter-local observation only; not authorization to mint native input or an owner receipt.</summary>
  TRuneB1ImeScope=record
    Session,Epoch:UInt64;
    Generation,Dpi:Cardinal;
    Child:NativeUInt;
    Left,Top,Right,Bottom,ClientWidth,ClientHeight:Integer;
    /// <summary>Check that the local observed attachment, epoch, DPI and geometry are structurally valid.</summary>
    function Valid:Boolean;
    /// <summary>Compare native session, generation and child attachment identity independently of current geometry.</summary>
    function SameAttachment(const Other:TRuneB1ImeScope):Boolean;
    /// <summary>Compare the exact observed attachment, input epoch, DPI and geometry.</summary>
    function Matches(const Other:TRuneB1ImeScope):Boolean;
  end;
  /// <summary>Separate Windows IME character and ordinary character duplicate-tail channels.</summary>
  TRuneB1ImeTailChannel=(ritcImeChar,ritcChar);
  /// <summary>Observed physical pointer button identity for rejecting only matching old release tails.</summary>
  TRuneB1PointerButton=(ribNone,ribPrimary,ribSecondary,ribMiddle,ribX1,ribX2);
  /// <summary>Only the actual consumed old Down owns its matching Up, never a new gesture.</summary>
  TRuneB1RejectedPointerTail=record
  private
    FScope:TRuneB1ImeScope;
    FButtons:set of TRuneB1PointerButton;
    procedure ObserveAttachment(const Scope:TRuneB1ImeScope);
  public
    /// <summary>Forget all adapter-local rejected pointer tails; no native effect.</summary>
    procedure Clear;
    /// <summary>Record the rejected exact Down for one attachment and button.</summary>
    procedure Mark(const Scope:TRuneB1ImeScope;Button:TRuneB1PointerButton);
    /// <summary>Retire the matching old tail when a genuine new Down is observed.</summary>
    procedure ObserveDown(const Scope:TRuneB1ImeScope;Button:TRuneB1PointerButton);
    /// <summary>Consume only the retained rejected Up for this same attachment and button.</summary>
    function ConsumeUp(const Scope:TRuneB1ImeScope;Button:TRuneB1PointerButton):Boolean;
  end;
  /// <summary>Exact bounded duplicate suppression for actual positively acknowledged B1 composition segments.</summary>
  /// <remarks>Caller supplies an actual current Windows scope and only calls StartAck after the scoped raw kind15 ACK.
  /// ResultSeen prevents resend before a genuine nonempty preedit re-arms the segment.
  /// The stored UTF-16 text is solely for matching actual WM_IME_CHAR/WM_CHAR tails, never source data or a draft authority.</remarks>
  TRuneB1ImeFence=record
  private
    FScope:TRuneB1ImeScope;
    FActive,FCancelled,FCancelledEndSeen,FCancelledCharFence,FEndedCharFence,FSegmentSeen,FSegmentAccepted:Boolean;
    FSegmentText,FTail:UnicodeString;
    FImeAt,FCharAt:Integer;
    FTailSince:UInt64;
    procedure DropTail;
    procedure NewOrdinaryInput;
  public
    /// <summary>Reset local composition and duplicate-tail bookkeeping; do not send native input.</summary>
    procedure Clear;
    /// <summary>Retire the current local composition while retaining necessary cancellation fences.</summary>
    procedure Abandon;
    /// <summary>Start tracking the actual positively acknowledged native B1 composition for the valid scope.</summary>
    function StartAck(const Scope:TRuneB1ImeScope):Boolean;
    /// <summary>Positive raw START whose original local scope was lost before return; retain cancellation only.</summary>
    procedure RejectAckedStart(const Scope:TRuneB1ImeScope);
    /// <summary>Check for an active acknowledged composition in the exact current scope.</summary>
    function ActiveFor(const Scope:TRuneB1ImeScope):Boolean;
    /// <summary>Report locally tracked active composition; not a native readiness witness.</summary>
    function HasActive:Boolean;
    /// <summary>Report retained local composition context or character fence.</summary>
    function HasContext:Boolean;
    /// <summary>Report the late character exclusion fence after actual End.</summary>
    function HasEndedCharFence:Boolean;
    /// <summary>Compare the retained local context with the exact current scope.</summary>
    function ContextMatches(const Scope:TRuneB1ImeScope):Boolean;
    /// <summary>Report a cancelled composition for the observed attachment.</summary>
    function CancelledFor(const Scope:TRuneB1ImeScope):Boolean;
    /// <summary>Ambiguous late ordinary character from cancelled ACKed composition, same attachment only.</summary>
    function CancelledCharFor(const Scope:TRuneB1ImeScope):Boolean;
    /// <summary>Record an actual End for the previously cancelled composition.</summary>
    procedure EndCancelled(const Scope:TRuneB1ImeScope);
    /// <summary>One actual result per current segment; mark before the raw call. Empty is not a native commit.</summary>
    function BeginResult(const Scope:TRuneB1ImeScope;const Value:UnicodeString;NowMs:UInt64):Boolean;
    /// <summary>Recognize a duplicate result already observed for the same segment and exact scope.</summary>
    function DuplicateResult(const Scope:TRuneB1ImeScope;const Value:UnicodeString):Boolean;
    /// <summary>Store only the actual result positively consumed by the native B1 editor.</summary>
    function ResultAck(const Scope:TRuneB1ImeScope;const Value:UnicodeString;NowMs:UInt64):Boolean;
    /// <summary>Only an actual nonempty acknowledged continuation makes a later genuine result eligible.</summary>
    function PreeditAck(const Scope:TRuneB1ImeScope;const Value:UnicodeString):Boolean;
    /// <summary>Actual End observation. Native decides whether the latest segment may mature; local tail remains only for duplicates.</summary>
    function EndObserved(const Scope:TRuneB1ImeScope):Boolean;
    /// <summary>Release only on an actual fresh represented and admitted native boundary with unchanged current scope.</summary>
    procedure ObserveOrdinaryBoundary(Fresh,Represented,Admitted,ScopeCurrent:Boolean);
    /// <summary>Consume only an exact acknowledged UTF-16 duplicate tail on its proper native character channel.</summary>
    function SuppressDuplicate(const Scope:TRuneB1ImeScope;Channel:TRuneB1ImeTailChannel;
      Value:WideChar;NowMs:UInt64):Boolean;
  end;
const
  /// <summary>Maximum UTF-16 units retained for bounded composition duplicate suppression.</summary>
  RuneB1ImeMaxUnits=4096;
/// <summary>Validate text length and Unicode unit pairing for bounded native IME bookkeeping.</summary>
function RuneB1ImeTextValid(const Value:UnicodeString):Boolean;
implementation
function TRuneB1ImeScope.Valid:Boolean;
begin Result:=(Session<>0) and (Epoch<>0) and (Generation<>0) and (Child<>0) and (Dpi<>0) and
 (Right>Left) and (Bottom>Top) and (ClientWidth>0) and (ClientHeight>0) end;
function TRuneB1ImeScope.SameAttachment(const Other:TRuneB1ImeScope):Boolean;
begin Result:=(Session<>0) and (Session=Other.Session) and (Generation<>0) and
 (Generation=Other.Generation) and (Child<>0) and (Child=Other.Child) end;
function TRuneB1ImeScope.Matches(const Other:TRuneB1ImeScope):Boolean;
begin Result:=Valid and Other.Valid and SameAttachment(Other) and (Epoch=Other.Epoch) and (Dpi=Other.Dpi) and
 (Left=Other.Left) and (Top=Other.Top) and (Right=Other.Right) and (Bottom=Other.Bottom) and
 (ClientWidth=Other.ClientWidth) and (ClientHeight=Other.ClientHeight) end;
procedure TRuneB1RejectedPointerTail.Clear;
begin FScope:=Default(TRuneB1ImeScope);FButtons:=[] end;
procedure TRuneB1RejectedPointerTail.ObserveAttachment(const Scope:TRuneB1ImeScope);
begin if not FScope.SameAttachment(Scope) then Clear end;
procedure TRuneB1RejectedPointerTail.Mark(const Scope:TRuneB1ImeScope;Button:TRuneB1PointerButton);
begin
 ObserveAttachment(Scope);
 if (Button<>ribNone) and Scope.SameAttachment(Scope) then begin FScope:=Scope;Include(FButtons,Button) end
end;
procedure TRuneB1RejectedPointerTail.ObserveDown(const Scope:TRuneB1ImeScope;Button:TRuneB1PointerButton);
begin ObserveAttachment(Scope);Exclude(FButtons,Button) end;
function TRuneB1RejectedPointerTail.ConsumeUp(const Scope:TRuneB1ImeScope;Button:TRuneB1PointerButton):Boolean;
begin
 ObserveAttachment(Scope);Result:=(Button<>ribNone) and (Button in FButtons);
 if Result then Exclude(FButtons,Button)
end;
function RuneB1ImeTextValid(const Value:UnicodeString):Boolean;
var I,C,N:Integer;
begin
 Result:=False;if Length(Value)>RuneB1ImeMaxUnits then Exit;
 I:=1;while I<=Length(Value) do begin
  C:=Ord(Value[I]);if (C<32) or (C=127) then Exit;Inc(I);
  if (C>=$D800) and (C<=$DBFF) then begin
   if I>Length(Value) then Exit;N:=Ord(Value[I]);if (N<$DC00) or (N>$DFFF) then Exit;Inc(I)
  end else if (C>=$DC00) and (C<=$DFFF) then Exit
 end;Result:=True
end;
procedure TRuneB1ImeFence.DropTail;
begin FTail:='';FImeAt:=0;FCharAt:=0;FTailSince:=0 end;
procedure TRuneB1ImeFence.Clear;
begin FScope:=Default(TRuneB1ImeScope);FActive:=False;FCancelled:=False;FCancelledEndSeen:=False;FCancelledCharFence:=False;FEndedCharFence:=False;
 FSegmentSeen:=False;FSegmentAccepted:=False;FSegmentText:='';DropTail end;
procedure TRuneB1ImeFence.Abandon;
begin
 if not HasContext and not FCancelled then begin Clear;Exit end;
 // A later stale old COMPOSITION/END on the same attachment is not
 // allowed to become a new ordinary composition merely because local focus was lost.
 // An independently converted old WM_CHAR may be queued even after End.
 // Retain only an ambiguous-char fence through End until a genuine new input boundary.
 if not FCancelled then begin FCancelledEndSeen:=not FActive;FCancelledCharFence:=True end;
 FActive:=False;FCancelled:=True;FEndedCharFence:=False;FSegmentSeen:=False;FSegmentAccepted:=False;FSegmentText:='';DropTail
end;
function TRuneB1ImeFence.StartAck(const Scope:TRuneB1ImeScope):Boolean;
begin
 Clear;Result:=Scope.Valid;if Result then begin FScope:=Scope;FActive:=True end
end;
procedure TRuneB1ImeFence.RejectAckedStart(const Scope:TRuneB1ImeScope);
begin Clear;if Scope.Valid then begin FScope:=Scope;FCancelled:=True;FCancelledCharFence:=True end end;
function TRuneB1ImeFence.ActiveFor(const Scope:TRuneB1ImeScope):Boolean;
begin Result:=FActive and FScope.Matches(Scope) end;
function TRuneB1ImeFence.HasActive:Boolean;
begin Result:=FActive end;
function TRuneB1ImeFence.HasContext:Boolean;
begin Result:=FActive or FEndedCharFence or (FTail<>'') end;
function TRuneB1ImeFence.HasEndedCharFence:Boolean;
begin Result:=FEndedCharFence end;
function TRuneB1ImeFence.ContextMatches(const Scope:TRuneB1ImeScope):Boolean;
begin Result:=HasContext and FScope.Matches(Scope) end;
function TRuneB1ImeFence.CancelledFor(const Scope:TRuneB1ImeScope):Boolean;
begin Result:=FCancelled and FScope.SameAttachment(Scope) end;
function TRuneB1ImeFence.CancelledCharFor(const Scope:TRuneB1ImeScope):Boolean;
begin Result:=FCancelledCharFence and CancelledFor(Scope) end;
procedure TRuneB1ImeFence.EndCancelled(const Scope:TRuneB1ImeScope);
begin
 if CancelledFor(Scope) then begin
  FCancelledEndSeen:=True;if not FCancelledCharFence then Clear
 end
end;
function TRuneB1ImeFence.BeginResult(const Scope:TRuneB1ImeScope;const Value:UnicodeString;NowMs:UInt64):Boolean;
begin
 Result:=False;if not ActiveFor(Scope) or FSegmentSeen or not RuneB1ImeTextValid(Value) then Exit;
 if (FTail<>'') and (NowMs<FTailSince) then Exit;
 if Length(Value)>RuneB1ImeMaxUnits-Length(FTail) then Exit;
 FSegmentSeen:=True;FSegmentAccepted:=False;FSegmentText:=Value;Result:=True
end;
function TRuneB1ImeFence.DuplicateResult(const Scope:TRuneB1ImeScope;const Value:UnicodeString):Boolean;
begin Result:=ActiveFor(Scope) and FSegmentSeen and (FSegmentText=Value) end;
function TRuneB1ImeFence.ResultAck(const Scope:TRuneB1ImeScope;const Value:UnicodeString;NowMs:UInt64):Boolean;
begin
 Result:=False;if not ActiveFor(Scope) or not FSegmentSeen or FSegmentAccepted or (Value='') or
  (Value<>FSegmentText) or (Length(Value)>RuneB1ImeMaxUnits-Length(FTail)) or
  ((FTail<>'') and (NowMs<FTailSince)) then Exit;
 if FTail='' then begin FImeAt:=1;FCharAt:=1 end;
 FTail:=FTail+Value;FTailSince:=NowMs;
 FSegmentAccepted:=True;Result:=True
end;
function TRuneB1ImeFence.PreeditAck(const Scope:TRuneB1ImeScope;const Value:UnicodeString):Boolean;
begin
 Result:=ActiveFor(Scope) and RuneB1ImeTextValid(Value);
 if Result and (Value<>'') then begin FSegmentSeen:=False;FSegmentAccepted:=False;FSegmentText:='' end
end;
function TRuneB1ImeFence.EndObserved(const Scope:TRuneB1ImeScope):Boolean;
begin
 Result:=ActiveFor(Scope);if Result then begin FActive:=False;FEndedCharFence:=True;FSegmentSeen:=False;FSegmentAccepted:=False;FSegmentText:='' end
end;
procedure TRuneB1ImeFence.NewOrdinaryInput;
begin
 DropTail;FEndedCharFence:=False;
 if FCancelled then begin
  FCancelledCharFence:=False;if FCancelledEndSeen then Clear
 end
end;
procedure TRuneB1ImeFence.ObserveOrdinaryBoundary(Fresh,Represented,Admitted,ScopeCurrent:Boolean);
begin if not FActive and Fresh and Represented and Admitted and ScopeCurrent then NewOrdinaryInput end;
function TRuneB1ImeFence.SuppressDuplicate(const Scope:TRuneB1ImeScope;Channel:TRuneB1ImeTailChannel;
 Value:WideChar;NowMs:UInt64):Boolean;
var At:Integer;
begin
 Result:=False;if FTail='' then Exit;
 // No arbitrary timeout: a real queued duplicate may arrive late after End.
 // Scope, size and actual new-input boundaries bound this exact expectation.
 if not FScope.Matches(Scope) or (NowMs<FTailSince) then begin DropTail;Exit end;
 if Channel=ritcImeChar then At:=FImeAt else At:=FCharAt;
 if (At=0) or (At>Length(FTail)) or (FTail[At]<>Value) then begin DropTail;Exit end;
 if Channel=ritcImeChar then Inc(FImeAt) else Inc(FCharAt);
 if (FImeAt>Length(FTail)) and (FCharAt>Length(FTail)) then DropTail;
 Result:=True
end;
end.
