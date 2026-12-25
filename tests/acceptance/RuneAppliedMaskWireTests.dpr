// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneAppliedMaskWireTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IFDEF FPC}SysUtils,{$ELSE}System.SysUtils,{$ENDIF}
  RuneBridge,RuneEmbedded,RuneErrors;
var Last,Next,Local:TRuneAppliedRibbonMask;Req:TRuneRibbonSourceClaimV1;
    Checks:Integer; Raised:Boolean;
procedure Check(B:Boolean;const Name:string);
begin
  if not B then raise Exception.Create({$IFDEF FPC}UTF8Encode(Name){$ELSE}Name{$ENDIF});
  Inc(Checks)
end;
function Mask:TRuneAppliedRibbonMask;
begin
  Result:=Default(TRuneAppliedRibbonMask);
  Result.Snapshot.Size:=SizeOf(Result.Snapshot);Result.Snapshot.Status:=RUNE_EMBED_POPUP_CLOSED;
  Result.Snapshot.Session:=10;Result.Snapshot.Generation:=2;Result.Snapshot.Viewport:=3;Result.Snapshot.Frame:=4;
  Result.Snapshot.WidthPx:=640;Result.Snapshot.HeightPx:=480;Result.Snapshot.Scale:=1.5;
  Result.Strip.Right:=640;Result.Strip.Bottom:=80;Result.Window:=1;Result.Attachment:=1;
  Result.Incarnation:=1;Result.InputEpoch:=8
end;
begin
  try
    Check(SizeOf(Req)=96,'exact 96-byte record');
    Check(NativeUInt(@Req.NativeSession)-NativeUInt(@Req)=40,'session offset');
    Check(NativeUInt(@Req.NativePopup)-NativeUInt(@Req)=72,'popup offset');
    Check(NativeUInt(@Req.StripLeft)-NativeUInt(@Req)=80,'strip left offset');
    Check(NativeUInt(@Req.StripBottom)-NativeUInt(@Req)=92,'strip bottom offset');
    Last:=Mask;Req:=RuneRibbonMaskRequest(Last,False);
    Check((Req.StructSize=96) and (Req.Operation=6) and (Req.NativePopup=0),'actual closed strip ACK shape');
    Check((Req.Kind=0) and (Req.Permission=0) and (Req.Receiver=0) and (Req.Serial=0) and (Req.Reserved=0),'no source fields in mask attestation');
    Check((Req.NativeSession=10) and (Req.NativeBinding=2) and (Req.NativeViewport=3) and (Req.NativeFrame=4),'exact native identity');
    Check((Req.StripLeft=0) and (Req.StripTop=0) and (Req.StripRight=640) and (Req.StripBottom=80),'half-open physical strip');
    Req:=RuneRibbonMaskRequest(Last,True);Check(Req.Operation=7,'explicit external revocation');
    Next:=Last;Check(RuneRibbonMaskFresh(Last,Next),'same epoch exact repeated actual frame');
    Next.Snapshot.Frame:=3;Check(not RuneRibbonMaskFresh(Last,Next),'no backward frame');
    Next:=Last;Inc(Next.InputEpoch);Check(not RuneRibbonMaskFresh(Last,Next),'focus ABA needs new Drawn');
    // The active local witness may be cleared; keep the durable last successful ACK floor.
    Local:=Default(TRuneAppliedRibbonMask);Check(Local.Incarnation=0,'local authority erased');
    Check(not RuneRibbonMaskFresh(Last,Next),'repeated FrameReady with old frame still denied after clear');
    Check(not RuneRibbonMaskFresh(Last,Next),'no second-try same-frame rearm');
    Inc(Next.Snapshot.Frame);Check(RuneRibbonMaskFresh(Last,Next),'strictly newer actual frame after native epoch');
    Next:=Last;Dec(Next.InputEpoch);Inc(Next.Snapshot.Frame);
    Check(not RuneRibbonMaskFresh(Last,Next),'old epoch denied even with newer frame');
    Next:=Last;Inc(Next.Snapshot.Generation);Check(RuneRibbonMaskFresh(Last,Next),'new native binding uses distinct actual frame domain');
    Next:=Last;Inc(Next.Snapshot.Viewport);Check(RuneRibbonMaskFresh(Last,Next),'new viewport exact separate domain');
    Next:=Last;Next.InputEpoch:=0;Check(not RuneRibbonMaskFresh(Last,Next),'exhausted native epoch never eligible');
    Next:=Last;Next.Strip.Right:=641;Raised:=False;
    try Req:=RuneRibbonMaskRequest(Next,False) except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'reject strip beyond physical extent');
    Next:=Last;Next.Snapshot.Status:=RUNE_EMBED_POPUP_PENDING;Raised:=False;
    try Req:=RuneRibbonMaskRequest(Next,False) except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'logical pending never an ACK');
    Writeln('PASS ',Checks,' structural applied-mask wire and local frame floor checks')
  except on E:Exception do begin Writeln(E.ClassName,': ',E.Message);Halt(1) end end
end.
