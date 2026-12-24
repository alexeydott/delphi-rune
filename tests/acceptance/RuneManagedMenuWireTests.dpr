// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneManagedMenuWireTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneBridge, RuneManagedMenus, RuneErrors;

const
  Requested = '{"ticket":18446744073709551615,"kind":"requested","mount":"ribbon",' +
    '"generation":1,"revision":0,"gui_scope":2,"gesture":3,"branch":4,"request":5,"provider":9007199254740993,' +
    '"path":["root"],"presented":false,"reason":null,"leaf":null,"pressed":null,"epoch":1,' +
    '"drawn_frame":null,"native_session":null,"native_binding":null,"native_viewport":null,' +
    '"native_frame":null,"native_popup":null}';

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
    M.Free; Plain.Free; Other.Free; Shared.Free; Guard.Free; Provider.Free;
  end;
end;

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
  SetLength(D,0);
  Check(EncodeRuneManagedMenuDeclarations(D)=UTF8String('{"providers":[]}'),'empty nested declarations');
end;

begin
  try
    Run;
    WeakRoles;
    Writeln('Managed menu wire checks=',Checks);
  except
    on E: Exception do
    begin
      Writeln(E.ClassName,': ',E.Message);
      Halt(1);
    end;
  end;
end.
