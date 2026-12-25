// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionButtonFaceTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}
uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneProjection, RuneProjectionFamilies, RuneProjectionSync, RuneButtonFaces,
  RuneRibbon, RuneHostController, RuneBridge, RuneErrors;

const
  GreenSvg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect width="24" height="24" fill="#22dd44"/></svg>';
  RedSvg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect width="24" height="24" fill="#ee4422"/></svg>';
  Png = '89504e470d0a1a0a0000000d494844520000000200000002080600000072b60d240000001549444154789c6310f920f21f8819188044038801003a1405e043ecdda80000000049454e44ae426082';
var Checks: Integer;

procedure Need(B: Boolean; const Detail: UnicodeString);
begin
  Inc(Checks);
  if not B then raise Exception.Create({$IFDEF FPC}UTF8Encode(Detail){$ELSE}Detail{$ENDIF})
end;

type
  TFailureReceiver = class(TComponent)
  public
    Calls: Integer;
    procedure Event(Sender: TObject; const E: TRuneHostEvent);
  end;

procedure TFailureReceiver.Event(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(Calls);
  raise Exception.Create('Neutral retained callback failure')
end;

function ImageData(Corrupt: Boolean): TBytes;
var I: Integer;
begin
  Result:=nil;
  SetLength(Result, Length(Png) div 2);
  for I := 0 to High(Result) do
    Result[I] := StrToInt({$IFDEF FPC}UTF8Encode('$' + Copy(Png, I*2+1, 2)){$ELSE}'$' + Copy(Png, I*2+1, 2){$ENDIF});
  if Corrupt then Result[29] := Result[29] xor 1
end;

function Doc(const Caption: UnicodeString; const Face: TRuneButtonFace;
  const LabelText: UnicodeString; Corrupt: Boolean = False): TRuneProjectionDocument;
var I: Integer;
begin
  Result := TRuneProjectionDocument.Create;
  try
    Result.AddNode(-1,rpkForm,'root',0,0,360,200);
    I := Result.AddNode(0,rpkButton,'action',12,12,160,48);
    Result.SetButton(I, Caption, Face);
    I := Result.AddNode(0,rpkLabel,'status',12,75,160,28);
    Result.SetCaption(I, LabelText);
    Result.AddFamilyNode(0,TRuneProjectionFamilyState.Image(ImageData(Corrupt)),'image',190,12,48,48);
  except Result.Free; raise end
end;

function SameBytes(const A,B: TBytes): Boolean;
begin Result := (Length(A)=Length(B)) and ((Length(A)=0) or CompareMem(@A[0],@B[0],Length(A))) end;

function ReadFile(const FileName: UnicodeString): TBytes;
var F: TFileStream;
begin
  Result:=nil;
  F:=TFileStream.Create({$IFDEF FPC}UTF8Encode(FileName){$ELSE}FileName{$ENDIF},fmOpenRead or fmShareDenyWrite);
  try
    Need((F.Size>0) and (F.Size<1024*1024),'bounded neutral native PNG');
    SetLength(Result,F.Size); F.ReadBuffer(Result[0], Length(Result))
  finally F.Free end
end;

procedure Structural;
var D, Plain, Target: TRuneProjectionDocument; Face: TRuneButtonFace;
  Values: TRuneProjectionValues; S: UnicodeString; I, J: Integer; Failed, ASCII: Boolean;
begin
  D:=TRuneProjectionDocument.Create; Plain:=TRuneProjectionDocument.Create;
  try
    D.AddNode(-1,rpkForm,'root',0,0,200,100); Plain.AddNode(-1,rpkForm,'root',0,0,200,100);
    I:=D.AddNode(0,rpkButton,'action',0,0,120,36);
    J:=Plain.AddNode(0,rpkButton,'action',0,0,120,36);
    D.SetButton(I,'Legacy',TRuneButtonFace.None);
    Plain.SetCaption(J,'Legacy');
    Need(D.ToJson=Plain.ToJson,'legacy caption-only projection exact unchanged bytes');
    Need(not D.CopyValues[I].ButtonFace.Present,'legacy sparse face absent');
    Face:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(GreenSvg),20,4,rbipLeft,False,
      WideChar($0416)+WideChar($D83D)+WideChar($DE80));
    D.SetButton(I,'',Face);
    S:=D.ToJson;
    ASCII:=True; for J:=1 to Length(S) do if Ord(S[J])>=127 then ASCII:=False;
    Need(ASCII and (Pos('"button_face":{"icon":',S)>0) and (Pos('\u0416\uD83D\uDE80',S)>0),
      'typed configured face uses canonical ASCII Unicode JSON');
    Values:=D.CopyValues;
    Need(Values[I].ButtonFace.Present and (Values[I].ButtonFace.Encoded=Face.ToJson),'owned typed canonical snapshot');
    Values[I].ButtonFace:=Default(TRuneProjectionButtonFace);
    Need(D.CopyValues[I].ButtonFace.Present,'external value-array edit cannot alter document face');
    D.ValidateRefreshShape(Plain);
    D.SetButton(I,'Legacy',TRuneButtonFace.None);
    Need(D.ToJson=Plain.ToJson,'clear face restores exact legacy shape and wire budget');
    D.SetButton(I,'Save',TRuneButtonFace.Make(TRuneRibbonIcon.Svg(GreenSvg)));
    Failed:=False;
    try D.SetCaption(I,'') except on ERuneSerializationError do Failed:=True end;
    Need(Failed and (D.DiagnosticCount>0),'caption cannot invalidate opted-in accessible name');
  finally Plain.Free; D.Free end;
  Target:=TRuneProjectionDocument.Create;
  try
    Target.AddNode(-1,rpkForm,'root',0,0,200,100);
    I:=Target.AddNode(0,rpkLabel,'label',0,0,100,30);
    Failed:=False;
    try Target.SetButton(I,'Label',Face) except on ERuneSerializationError do Failed:=True end;
    Need(Failed and (Target.DiagnosticCount>0),'typed face prohibited on nonbutton');
  finally Target.Free end
end;

procedure Native(const LibPath, Directory: UnicodeString);
var D, Target, BadDoc, BadFamily: TRuneProjectionDocument;
  C: TRuneHostController; Receiver: TFailureReceiver;
  Last, Desired, FaultLast, FaultDesired: TRuneProjectionValues;
  LastFamilies, DesiredFamilies: TRuneProjectionFamilyValues;
  Dirty: TRuneProjectionDirty; Witnesses: TRuneProjectionFamilyWitnesses;
  Green, Red: TRuneButtonFace; Before, Changed: TBytes; Gen: UInt64; Failed: Boolean;
  P: TRuneButtonFacePatches; Lease: TRuneHostLease; H: PRuneHost; Path: UnicodeString;
  function Render: TBytes;
  begin C.RenderHeadlessPng(Path,360,200); Result:=ReadFile(Path) end;
  procedure Sync(const V: TRuneProjectionValues; const Families: TRuneProjectionFamilyValues);
  begin SyncRuneProjectionValues(C,Last,V,Dirty,LastFamilies,Families,Witnesses,False,Gen) end;
begin
  Need(LoadBridgeLib(LibPath)=0,'explicit paired native bridge');
  Need(RuneBridgeLoadedPath=LibPath,'verified matched bridge path');
  Green:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(GreenSvg),24,4,rbipLeft);
  Red:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(RedSvg),24,4,rbipRight);
  D:=nil; Target:=nil; BadDoc:=nil; BadFamily:=nil;
  C:=TRuneHostController.Create(nil);Receiver:=TFailureReceiver.Create(nil);
  try
    D:=Doc('Save',Green,'old');
    Target:=Doc('Stored',Red,'new');
    D.ValidateRefreshShape(Target);
    C.LoadTree(D.ToJson);Gen:=C.Generation;
    Last:=D.CopyValues;LastFamilies:=D.CopyFamilyValues;
    Desired:=Target.CopyValues;DesiredFamilies:=Target.CopyFamilyValues;
    SetLength(Dirty,Length(Last));SetLength(Witnesses,Length(LastFamilies));
    Path:=IncludeTrailingPathDelimiter(Directory)+'projection-button-face.png';
    Before:=Render; Sync(Desired,DesiredFamilies); Changed:=Render;
    Need((Gen=C.Generation) and not SameBytes(Before,Changed),'real face+caption change without remount');
    Need(Last[1].ButtonFace.SameAs(Desired[1].ButtonFace) and (Last[1].Text='Stored'),'successful atomic face/caption cache');
    Sync(Desired,DesiredFamilies);
    Need(SameBytes(Changed,Render),'identical automatic source refresh unchanged pixels');
    BadDoc:=Doc('Invalid',TRuneButtonFace.Make(TRuneRibbonIcon.Svg('<svg broken')), 'should not write');
    Failed:=False;
    try Sync(BadDoc.CopyValues,BadDoc.CopyFamilyValues) except on ERuneBridgeError do Failed:=True end;
    Need(Failed and SameBytes(Changed,Render),'invalid native artwork prevents all mutation');
    Need((Last[1].Text='Stored') and (Last[2].Text='new'),'failed face batch cache unchanged');
    BadFamily:=Doc('Old face',Green,'family failure',True);
    Failed:=False;
    try Sync(BadFamily.CopyValues,BadFamily.CopyFamilyValues) except on ERuneBridgeError do Failed:=True end;
    Need(Failed and SameBytes(Changed,Render),'invalid native family preflight prevents face and scalar changes');
    Need(Last[1].ButtonFace.SameAs(Desired[1].ButtonFace),'family preflight failure preserves face cache');
    // Adversarial transport mismatch fixture: simulate a raw caller violating
    // the source topology contract, not a production source authorization path.
    // An independently rejected later native scalar target must not roll back
    // the already-successful face cache, or advance failed scalar cache.
    FaultLast:=Copy(Last); FaultDesired:=D.CopyValues;
    FaultLast[2].Id:='missing'; FaultDesired[2].Id:='missing';
    Failed:=False;
    try SyncRuneProjectionValues(C,FaultLast,FaultDesired,Dirty,LastFamilies,D.CopyFamilyValues,Witnesses,False,Gen)
    except on ERuneBridgeError do Failed:=True end;
    Need(Failed and FaultLast[1].ButtonFace.SameAs(FaultDesired[1].ButtonFace) and
      (FaultLast[1].Text='Save') and (FaultLast[2].Text='new'),'partial independent transport failure preserves actual successful face cache only');
    // Restore current exact tree for subsequent explicit generation/old-error oracle.
    C.LoadTree(Target.ToJson);
    Changed:=Render;
    SetLength(P,1);P[0]:=TRuneButtonFacePatch.SetFaceAndText('action',Green,'Old generation');
    Failed:=False;
    try C.PatchButtonFacesAt(Gen,P) except on ERuneBridgeError do Failed:=True end;
    Need(Failed and SameBytes(Changed,Render),'retired generation cannot change same-ID replacement');
    Failed:=False;
    try SyncRuneProjectionValues(C,Last,D.CopyValues,Dirty,LastFamilies,D.CopyFamilyValues,Witnesses,False,Gen)
    except on ERuneSerializationError do Failed:=True end;
    Need(Failed and SameBytes(Changed,Render),'retired source projection sync rejected before writes');
    C.OnControlEvent:=Receiver.Event;
    H:=C.BeginAttach(Lease);
    try
      Need(rune_bridge_press(H,PAnsiChar(UTF8String('action')))=RUNE_OK,'raw native press with deferred owner exception');
      Need(Receiver.Calls=1,'actual original failure callback once');
      Failed:=False;
      try C.PatchButtonFacesAt(C.Generation,P) except on ERuneDispatchError do Failed:=True end;
      Need(Failed,'old pending callback error surfaced before visual mutation');
    finally C.EndAttach(Lease) end;
    Need(SameBytes(Changed,Render),'old deferred callback error did not commit face mutation');
    C.OnControlEvent:=nil;
    C.PatchButtonFacesAt(C.Generation,P);
    Need(not SameBytes(Changed,Render),'fresh current generation remains usable');
  finally Receiver.Free;C.Free;BadFamily.Free;BadDoc.Free;Target.Free;D.Free end
end;

begin
  try
    Structural;
    if ParamCount=2 then Native(ParamStr(1),ParamStr(2));
    Writeln('PASS TOTAL ',Checks)
  except on E:Exception do begin Writeln(E.ClassName,': ',E.Message);Halt(1) end end;
end.
