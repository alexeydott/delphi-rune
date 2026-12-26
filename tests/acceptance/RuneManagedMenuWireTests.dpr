// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneManagedMenuWireTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneBridge, RuneManagedMenus, RuneErrors, RuneRibbon;

const
  Requested = '{"ticket":18446744073709551615,"kind":"requested","mount":"ribbon",' +
    '"generation":1,"revision":0,"gui_scope":2,"gesture":3,"branch":4,"request":5,"provider":9007199254740993,' +
    '"path":["root"],"presented":false,"reason":null,"leaf":null,"pressed":null,"epoch":1,' +
    '"drawn_frame":null,"native_session":null,"native_binding":null,"native_viewport":null,' +
    '"native_frame":null,"native_popup":null,"profile":"regular","source_revision":null,'+
    '"checked_state":null,"dirty":false,"commit":false}';

type
  TProbe = class(TRuneManagedMenuProvider)
  public
    function AcceptOffer(const Offer: TRuneManagedMenuOffer): Boolean; override;
    function Deliver(const Offer: TRuneManagedMenuOffer; out Reply: TRuneManagedMenuReply): Boolean; override;
    function Attest(const Offer: TRuneManagedMenuOffer): Boolean;
    function Busy: Boolean;
    procedure Signal(Sender: TObject);
  end;
  TPlainTransport = class
    procedure Signal(Sender: TObject);
  end;

var Checks, WakeCalls: Integer;

function TProbe.AcceptOffer(const Offer: TRuneManagedMenuOffer): Boolean;
begin Result:=False end;
function TProbe.Deliver(const Offer: TRuneManagedMenuOffer; out Reply: TRuneManagedMenuReply): Boolean;
begin Reply:=Default(TRuneManagedMenuReply); Result:=False end;
function TProbe.Attest(const Offer: TRuneManagedMenuOffer): Boolean;
begin Result:=True end;
function TProbe.Busy: Boolean;
begin Result:=False end;
procedure TProbe.Signal(Sender: TObject);
begin Inc(WakeCalls) end;
procedure TPlainTransport.Signal(Sender: TObject);
begin Inc(WakeCalls) end;

procedure Check(Condition: Boolean; const MessageText: string);
begin
  Inc(Checks);
  if not Condition then raise ERuneProtocolError.Create(MessageText);
end;

function Replace(const Source, Old, NewValue: string): string;
var At: Integer;
begin
  At:=Pos(Old,Source);
  Check(At>0,'missing replacement anchor');
  Result:=Copy(Source,1,At-1)+NewValue+Copy(Source,At+Length(Old),MaxInt);
end;

procedure Reject(const Json: string);
var O: TRuneManagedMenuOffer; Raised: Boolean;
begin
  Raised:=False;
  try
    O:=DecodeRuneManagedMenuOffer(Json);
    if O.Ticket=0 then Halt(5);
  except
    on E: ERuneProtocolError do Raised:=True;
  end;
  Check(Raised,'invalid offer accepted');
end;

procedure WeakRoles;
var M:TRuneManagedMenus; Provider,Guard,Shared,Other:TProbe; Plain:TPlainTransport;
    Before:Integer; Raised:Boolean; D:TRuneManagedMenuDeclarations; R:TRuneMenuDrainResult;
begin
  // This fixture exercises only real TComponent weak notifications and Wake's
  // post-only transport callback. The inert non-null borrowed host sentinel is
  // never used by a native FFI call.
  Provider:=TProbe.Create(nil); Guard:=TProbe.Create(nil);
  Shared:=nil; Other:=nil; Plain:=nil; M:=nil;
  try
    M:=TRuneManagedMenus.Create(nil,PRuneHost(Pointer(1)),'neutral',Provider,Guard.Busy);

    Shared:=TProbe.Create(nil);
    M.PresentationCheck:=Shared.Attest; M.OnWake:=Shared.Signal;
    M.PresentationCheck:=nil; // wake still borrows the same component
    FreeAndNil(Shared);
    Check(not Assigned(M.OnWake),'shared presentation/wake removal keeps live weak wake watch');
    Before:=WakeCalls; M.Wake;
    Check(WakeCalls=Before,'destroyed wake receiver never invoked');

    Shared:=TProbe.Create(nil); Other:=TProbe.Create(nil);
    M.PresentationCheck:=Shared.Attest; M.OnWake:=Shared.Signal;
    M.OnWake:=Other.Signal; // presentation still borrows old component
    FreeAndNil(Shared);
    Check(not Assigned(M.PresentationCheck),'replaced wake retains old presentation watch');
    Check(Assigned(M.OnWake),'unrelated current wake survives old presentation removal');
    Before:=WakeCalls; M.Wake;
    Check(WakeCalls=Before+1,'new real component wake called once');
    FreeAndNil(Other);
    Check(not Assigned(M.OnWake),'new component wake retirement');

    // The provider, presentation witness and transport may all own the same
    // method receiver. Removing only one role cannot remove its other watches.
    M.PresentationCheck:=Provider.Attest; M.OnWake:=Provider.Signal;
    M.PresentationCheck:=nil;
    Before:=WakeCalls; M.Wake;
    Check(WakeCalls=Before+1,'provider alias retains wake role');
    M.PresentationCheck:=Provider.Attest;
    Plain:=TPlainTransport.Create;
    M.OnWake:=Plain.Signal; // explicit caller-owned noncomponent transport
    FreeAndNil(Provider);
    Check((M.Provider=nil) and not Assigned(M.PresentationCheck),
      'provider/presentation alias retirement even when wake replaced');
    Check(Assigned(M.OnWake),'noncomponent transport replacement still installed');
    Before:=WakeCalls; M.Wake;
    Check(WakeCalls=Before+1,'noncomponent transport called once while borrowed');
    M.OnWake:=nil; // caller unregisters before releasing the noncomponent
    FreeAndNil(Plain);
    Before:=WakeCalls; M.Wake;
    Check(WakeCalls=Before,'explicit noncomponent transport retirement');

    // A separate live callback guard is itself borrowed. Its destruction
    // is terminal for wake/registration/drain, even if another transport
    // component is alive. The inert host sentinel must never reach FFI.
    Other:=TProbe.Create(nil); M.OnWake:=Other.Signal;
    FreeAndNil(Guard);
    Before:=WakeCalls; M.Wake;
    Check(WakeCalls=Before,'retired callback guard blocks live wake transport');
    R:=M.DrainOne;
    Check(R=rmdIdle,'retired callback guard refuses drain before native FFI');
    SetLength(D,1); D[0].Id:='root'; D[0].Provider:=1;
    Raised:=False;
    try M.RegisterAt(1,0,D)
    except on E:ERuneProtocolError do Raised:=True
    end;
    Check(Raised,'retired callback guard refuses registration before native FFI');
  finally
    // The inert host sentinel must still never reach FFI, even if an earlier
    // check failed. True provider removal permits dispatcher abandonment.
    Provider.Free;Provider:=nil;
    M.Free; Plain.Free; Other.Free; Shared.Free; Guard.Free;
  end;
end;

{$IFDEF RUNE_MANAGED_MENU_WIRE_TESTS}
procedure CheckedAcknowledgementUnicode;
var O:TRuneManagedMenuOffer; R:TRuneManagedMenuReply; U,Expected,RawId:UTF8String;
    Id,Special:UnicodeString; Raised:Boolean;
    Delta:TRuneRibbonModelDelta;
    Version:TRuneRibbonVersion;
{$IFDEF FPC}
    PreviousCodePage:TSystemCodePage;
{$ENDIF}
  procedure MustReject;
  begin
    Raised:=False;
    try U:=EncodeCheckedAcknowledgement(O,R)
    except on E:ERuneProtocolError do Raised:=True end;
    Check(Raised,'invalid checked acknowledgement rejected');
  end;
  function Bytes(const V:array of Byte):UTF8String;
  var I:Integer;
  begin
    SetLength(Result,Length(V));
    for I:=0 to High(V) do Result[I+1]:=AnsiChar(V[I]);
  end;
  function JoinRaw(const Parts:array of UTF8String):UTF8String;
  var I,N,At:Integer;
  begin
    N:=0;
    for I:=0 to High(Parts) do Inc(N,Length(Parts[I]));
    SetLength(Result,N); At:=1;
    for I:=0 to High(Parts) do
    begin
      N:=Length(Parts[I]);
      if N>0 then Move(Parts[I][1],Result[At],N);
      Inc(At,N);
    end;
  end;
  function SameRaw(const A,B:UTF8String):Boolean;
  begin
    Result:=(Length(A)=Length(B)) and
      ((Length(A)=0) or CompareMem(@A[1],@B[1],Length(A)));
  end;
begin
{$IFDEF FPC}
  PreviousCodePage:=DefaultSystemCodePage;
  SetMultiByteConversionCodePage(1252);
  try
    Check(DefaultSystemCodePage=1252,'non-UTF8 default codepage');
{$ENDIF}
    // Cyrillic U+0416, CJK U+4E2D, Deseret U+10400: all are alphanumeric
    // in the native stable ID grammar. Build from code units, not source ACP.
    Id:=UnicodeString(WideChar($0416))+WideChar($4E2D)+WideChar($D801)+WideChar($DC00);
    RawId:=Bytes([$D0,$96,$E4,$B8,$AD,$F0,$90,$90,$80]);
    O:=Default(TRuneManagedMenuOffer); R:=Default(TRuneManagedMenuReply);
    O.SourceRevision:=9007199254740993; R.SelectionRevision:=High(UInt64);
    SetLength(O.CheckedState,2); SetLength(R.Selection,2);
    O.CheckedState[0].Id:=Id; O.CheckedState[1].Id:='ordinary';
    R.Selection[0].Id:=Id; R.Selection[0].Pressed:=True;
    R.Selection[1].Id:='ordinary'; R.Selection[1].Pressed:=False;
    Expected:=JoinRaw([UTF8String('<checkedState sourceRevision="18446744073709551615"><item id="'),
      RawId,UTF8String('" pressed="true"/><item id="ordinary" pressed="false"/></checkedState>')]);
    U:=EncodeCheckedAcknowledgement(O,R);
    Check(SameRaw(U,Expected),'checked acknowledgement exact Unicode UTF8 bytes');
    // &, <, and quote are NOT accepted native stable IDs. This separately
    // tests the private serializer's defensive XML attribute escaping.
    Special:=Id+'&<"'; O.CheckedState[0].Id:=Special; R.Selection[0].Id:=Special;
    Expected:=JoinRaw([UTF8String('<checkedState sourceRevision="18446744073709551615"><item id="'),
      RawId,UTF8String('&amp;&lt;&quot;" pressed="true"/><item id="ordinary" pressed="false"/></checkedState>')]);
    Check(SameRaw(EncodeCheckedAcknowledgement(O,R),Expected),'defensive XML attribute escape preserves Unicode');
    R.SelectionRevision:=O.SourceRevision; MustReject;
    R.SelectionRevision:=High(UInt64);
    R.Selection[0].Id:='ordinary'; R.Selection[1].Id:=Special; MustReject;
    R.Selection[1].Id:='ordinary';
    O.CheckedState[0].Id:=UnicodeString(WideChar($D801)); R.Selection[0].Id:=O.CheckedState[0].Id; MustReject;
    O.CheckedState[0].Id:=UnicodeString(WideChar(0)); R.Selection[0].Id:=O.CheckedState[0].Id; MustReject;
    // Exact typed versioned pure model delta; no ad-hoc JSON/ACP conversion.
    Delta:=Default(TRuneRibbonModelDelta);Version:=Default(TRuneRibbonVersion);
    Version.Generation:=9007199254740993;Version.Revision:=High(UInt64);
    Delta.Fields:=[rmfControls];SetLength(Delta.Controls,1);
    Delta.Controls[0].Id:='target';Delta.Controls[0].Delta.Fields:=[rrLabel];
    Delta.Controls[0].Delta.LabelText:=Id+'&<">';
    Expected:=JoinRaw([UTF8String('<rootSwitchSourcePatch>{"generation":9007199254740993,"revision":18446744073709551615,"controls":[{"id":"target","label":"'),
      RawId,UTF8String('&amp;&lt;\"&gt;"}]}</rootSwitchSourcePatch>')]);
    Check(SameRaw(EncodeRootSwitchSourcePatch(Delta,Version),Expected),'typed source patch exact versioned UTF8/XML bytes');
    Version.Revision:=0;Raised:=False;
    try U:=EncodeRootSwitchSourcePatch(Delta,Version) except on E:ERuneProtocolError do Raised:=True end;
    Check(Raised,'typed source patch missing revision refused');
    Version.Revision:=1;Delta.Fields:=[];Raised:=False;
    try U:=EncodeRootSwitchSourcePatch(Delta,Version) except on E:ERuneProtocolError do Raised:=True end;
    Check(Raised,'typed source patch empty delta refused');
{$IFDEF FPC}
  finally
    SetMultiByteConversionCodePage(PreviousCodePage);
  end;
  Check(DefaultSystemCodePage=PreviousCodePage,'default codepage restored');
{$ENDIF}
end;
{$ENDIF}

procedure Run;
var O: TRuneManagedMenuOffer; J,S: string; D: TRuneManagedMenuDeclarations; U: UTF8String;
begin
  O:=DecodeRuneManagedMenuOffer(Requested);
  Check(O.Kind=rmmRequested,'request kind');
  Check(O.Ticket=High(UInt64),'exact UInt64 ticket');
  Check(O.Provider=UInt64(9007199254740993),'exact provider above binary64 precision');
  Check((Length(O.Path)=1) and (O.Path[0]='root'),'exact path');
  Check(not O.Presented and not O.HasNativeWitness and (O.DrawnFrame=0),'request has no presentation');
  J:=Replace(Requested,'"kind":"requested"','"kind":"opened"');
  J:=Replace(J,'"drawn_frame":null','"drawn_frame":8');
  O:=DecodeRuneManagedMenuOffer(J);
  Check((O.Kind=rmmOpened) and (O.DrawnFrame=8) and not O.Presented,'opened awaits acknowledgement');
  J:=Replace(J,'"native_session":null','"native_session":41');
  J:=Replace(J,'"native_binding":null','"native_binding":2');
  J:=Replace(J,'"native_viewport":null','"native_viewport":7');
  J:=Replace(J,'"native_frame":null','"native_frame":9');
  J:=Replace(J,'"native_popup":null','"native_popup":12');
  O:=DecodeRuneManagedMenuOffer(J);
  Check(O.HasNativeWitness and (O.NativeSession=41) and (O.NativeBinding=2) and
    (O.NativeViewport=7) and (O.NativeFrame=9) and (O.NativePopup=12),'exact bounded witness');
  S:=Replace(J,'"native_frame":9','"native_frame":null');
  Reject(S);
  Reject(Replace(J,'"native_binding":2','"native_binding":4294967296'));
  S:=Replace(J,'"kind":"opened"','"kind":"action"');
  S:=Replace(S,'"presented":false','"presented":true');
  S:=Replace(S,'"leaf":null','"leaf":"leaf"');
  S:=Replace(S,'"pressed":null','"pressed":false');
  O:=DecodeRuneManagedMenuOffer(S);
  Check((O.Kind=rmmAction) and (O.Leaf='leaf') and O.HasPressed and not O.Pressed,'exact toggle desired state');
  Reject(Replace(S,'"presented":true','"presented":false'));
  Reject(Replace(Requested,'"kind":"requested"','"kind":"unknown"'));
  Reject(Replace(Requested,'"ticket":18446744073709551615','"ticket":0'));
  Reject(Replace(Requested,'"provider":9007199254740993','"provider":9007199254740993.0'));
  Reject(Replace(Requested,'"revision":0','"revision":0,"revision":1'));
  Reject(Replace(Requested,'"reason":null','"reason":"dismissed"'));
  Reject(Replace(Requested,'"leaf":null','"leaf":"alien"'));
  Reject(Replace(Requested,'"path":["root"]','"path":[]'));
  Reject(Replace(Requested,'"drawn_frame":null','"unknown":null'));
  SetLength(D,2);
  D[0].Id:='root'; D[0].Provider:=UInt64(9007199254740993);
  D[1].Id:='a"b'; D[1].Provider:=High(UInt64);
  U:=EncodeRuneManagedMenuDeclarations(D);
  Check(U=UTF8String('{"providers":[{"id":"root","provider":9007199254740993},{"id":"a\"b","provider":18446744073709551615}]}'),
    'exact declaration encoding/escaping');
  D[0].Profile:=rmpPersistentChecked;
  Check(EncodeRuneManagedMenuDeclarations(D)=UTF8String('{"providers":[{"id":"root","provider":9007199254740993,"profile":"persistent_checked"},{"id":"a\"b","provider":18446744073709551615}]}'),
    'explicit checked profile declaration');

  // Exact new checked profile receipts: null only before source population;
  // complete ordered distinct rows and an actual desired inverse state.
  J:=Replace(Requested,'"profile":"regular"','"profile":"persistent_checked"');
  O:=DecodeRuneManagedMenuOffer(J);
  Check((O.Profile=rmpPersistentChecked) and (O.SourceRevision=0) and not O.Dirty and not O.Commit,'checked request initial snapshot absent');
  Reject(Replace(J,'"source_revision":null','"source_revision":0'));
  Reject(Replace(J,'"dirty":false','"dirty":true'));
  Reject(Replace(J,'"commit":false','"commit":true'));
  S:=Replace(J,'"kind":"requested"','"kind":"action"');
  S:=Replace(S,'"presented":false','"presented":true');
  S:=Replace(S,'"drawn_frame":null','"drawn_frame":8');
  S:=Replace(S,'"leaf":null','"leaf":"one"');
  S:=Replace(S,'"pressed":null','"pressed":true');
  S:=Replace(S,'"source_revision":null','"source_revision":9007199254740993');
  S:=Replace(S,'"checked_state":null','"checked_state":[{"id":"one","pressed":false},{"id":"two","pressed":true}]');
  O:=DecodeRuneManagedMenuOffer(S);
  Check((O.Kind=rmmAction) and O.HasPressed and O.Pressed and
    (O.SourceRevision=UInt64(9007199254740993)) and (Length(O.CheckedState)=2) and
    (O.CheckedState[0].Id='one') and not O.CheckedState[0].Pressed and
    (O.CheckedState[1].Id='two') and O.CheckedState[1].Pressed,'exact checked desired action receipt');
  Reject(Replace(S,'"leaf":"one"','"leaf":"alien"'));
  Reject(Replace(S,'"pressed":true','"pressed":false'));
  Reject(Replace(S,'"id":"two"','"id":"one"'));
  Reject(Replace(S,'"id":"two"','"id":"two","unknown":true'));
  Reject(Replace(S,'"source_revision":9007199254740993','"source_revision":null'));
  Reject(Replace(S,'"checked_state":[','"unknown":['));
  Reject(Replace(S,'"commit":false','"commit":true'));
  J:=Replace(S,'"kind":"action"','"kind":"closed"');
  J:=Replace(J,'"leaf":"one"','"leaf":null');
  J:=Replace(J,'"pressed":true','"pressed":null');
  J:=Replace(J,'"reason":null','"reason":"outside_observed"');
  J:=Replace(J,'"dirty":false','"dirty":true');
  J:=Replace(J,'"commit":false','"commit":true');
  // A committing actual native outside/deactivation close without the full
  // applied native proof is malformed, even with Presented=true.
  Reject(J);
  Reject(Replace(J,'"reason":"outside_observed"','"reason":"owner_deactivated"'));
  Reject(Replace(J,'"reason":"outside_observed"','"reason":"replaced"'));
  J:=Replace(J,'"native_session":null','"native_session":41');
  J:=Replace(J,'"native_binding":null','"native_binding":2');
  J:=Replace(J,'"native_viewport":null','"native_viewport":7');
  J:=Replace(J,'"native_frame":null','"native_frame":9');
  J:=Replace(J,'"native_popup":null','"native_popup":12');
  Reject(Replace(J,'"native_frame":9','"native_frame":null'));
  O:=DecodeRuneManagedMenuOffer(J);
  Check((O.Kind=rmmClosed) and O.Commit and O.Dirty and (O.Reason=rmcOutsideObserved),'exact dirty checked outside source close');
  O:=DecodeRuneManagedMenuOffer(Replace(J,'"reason":"outside_observed"','"reason":"owner_deactivated"'));
  Check(O.Reason=rmcOwnerDeactivated,'exact native owner deactivation close');
  O:=DecodeRuneManagedMenuOffer(Replace(J,'"reason":"outside_observed"','"reason":"replaced"'));
  Check(O.Commit and (O.Reason=rmcReplaced) and O.HasNativeWitness and (O.NativeFrame=9),'exact applied root replacement close');
  Reject(Replace(Replace(J,'"reason":"outside_observed"','"reason":"replaced"'),'"native_frame":9','"native_frame":null'));
  Reject(Replace(J,'"reason":"outside_observed"','"reason":"deactivated"'));
  Reject(Replace(J,'"reason":"outside_observed"','"reason":"invalidated"'));
  Reject(Replace(J,'"dirty":true','"dirty":false'));
  Reject(Replace(J,'"presented":true','"presented":false'));
  Reject(Replace(J,'"profile":"persistent_checked"','"profile":"regular"'));
  SetLength(D,0);
  Check(EncodeRuneManagedMenuDeclarations(D)=UTF8String('{"providers":[]}'),'empty nested declarations');
end;

begin
  try
    Run;
    WeakRoles;
{$IFDEF RUNE_MANAGED_MENU_WIRE_TESTS}
    CheckedAcknowledgementUnicode;
{$ENDIF}
    Writeln('Managed menu wire checks=',Checks);
  except
    on E: Exception do
    begin
      Writeln(E.ClassName,': ',E.Message);
      Halt(1);
    end;
  end;
end.
