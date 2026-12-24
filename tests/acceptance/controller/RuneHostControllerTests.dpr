// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneHostControllerTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads, {$ENDIF}
{$IFDEF FPC}SysUtils, Classes, {$ELSE}System.SysUtils, System.Classes, {$ENDIF}
{$IFDEF MSWINDOWS}{$IFDEF FPC}Windows, {$ELSE}Winapi.Windows, {$ENDIF}{$ENDIF}
  RuneBridge, RuneErrors, RuneWireUtf8, RuneHostController, RuneApplication, RuneRibbon, RuneTheme, RuneControls, RuneRichControls;

const
  Tree = '{"kind":"form","name":"root","w":640,"h":400,"children":[' + '{"kind":"button","name":"Action","text":"Run"},' + '{"kind":"button","name":"Other","text":"Other"},' +
    '{"kind":"label","name":"quote\"\\id","text":"Status"},' + '{"kind":"widget","name":"link","widget":{"type":"link","label":"Link","href":"app:help"}},' +
    '{"kind":"widget","name":"doc","widget":{"type":"markdown","label":"Doc","source":"# Original"}},' + '{"kind":"ribbon","name":"Tools","w":640,"h":120}]}';
  Xml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs><tab id="home" label="Home"><group id="work" label="Work"><button id="save" label="Save" getEnabled="CanSave" onAction="save"/><button id="other" label="Other" getEnabled="CanOther" onAction="other"/></group></tab></tabs></ribbon></customUI>';
  LinkEvent = '{"version":1,"id":"link","generation":1,"revision":1,"phase":"commit","type":"link","action":"activate","href":"app:help"}';
  DocEvent = '{"version":1,"id":"doc","generation":1,"revision":1,"phase":"commit","type":"markdown","action":"link","href":"app:help"}';
  RibbonEvent = '{"id":"save","kind":"button","generation":1,"revision":1}';
  BadRibbonEvent = '{"id":"save","kind":"button","generation":1,"revision":1,"phase":"commit"}';

var
  Checks, ProviderCalls: Integer;

procedure Need(OK: Boolean; const MessageText: string);
begin
  Inc(Checks);
  if not OK then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(MessageText){$ELSE}MessageText{$ENDIF})
end;

type
  TProbe = class(TComponent)
  public
    C, Other: TRuneHostController;
    ApplicationOwner: TRuneApplication;
    A: TRuneHostLease;
    Calls, Fallbacks, OrdinaryCount, RichCount, RibbonCount, RawRibbon, Signals, BusyOwn, BusyOther, BusyRearm, CloseQueries: Integer;
    SignalGuard, SelfProvider, RequeueSecond: Boolean;
    Last: TRuneHostEvent;
    procedure Exact(Sender: TObject; const E: TRuneHostEvent);
    procedure Miss(Sender: TObject; const E: TRuneHostEvent);
    procedure RawRibbonRoute(Sender: TObject; const E: TRuneHostEvent);
    procedure Fail(Sender: TObject; const E: TRuneHostEvent);
    procedure Guard(Sender: TObject; const E: TRuneHostEvent);
    procedure RemoveOwn(Sender: TObject; const E: TRuneHostEvent);
    procedure Mark(Sender: TObject; const E: TRuneHostEvent);
    procedure Signal(Sender: TObject);
    procedure Ordinary(Sender: TObject; const E: TRuneControlEvent);
    procedure Rich(Sender: TObject; const E: TRuneRichEvent);
    procedure Ribbon(const E: TRuneRibbonEvent);
    procedure Provide(const E: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
    procedure CloseQuery(Sender: TObject; var AllowClose: Boolean);
  end;

  TReadStream = class(TStream)
  public
    Data: UTF8String;
    At: Integer;
    C: TRuneHostController;
    Rejected: Integer;
    Left: Integer;
    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
  end;

  TWrongThread = class(TThread)
  public
    C: TRuneHostController;
    H: PRuneHost;
    Safe: Boolean;
    Status: Integer;
    procedure Execute; override;
  end;

  TLeaseOwner = class(TComponent)
  public
    C: TRuneHostController;
    A: TRuneHostLease;
    procedure Attach(Target: TRuneHostController);
    procedure Detach(Sender: TObject);
    destructor Destroy; override;
  end;

procedure TProbe.Exact(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(Calls);
  Last := E
end;

procedure TProbe.Miss(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(Fallbacks);
  Last := E
end;

procedure TProbe.RawRibbonRoute(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(RawRibbon)
end;

procedure TProbe.Fail(Sender: TObject; const E: TRuneHostEvent);
begin
  raise TObject.Create
end;

procedure TProbe.Guard(Sender: TObject; const E: TRuneHostEvent);
begin
  try
    C.Free
  except
    on ERuneBridgeBusyError do
      Inc(BusyOwn)
  end;
  try
    C.Close
  except
    on ERuneBridgeBusyError do
      Inc(BusyOwn)
  end;
  try
    C.LoadTree(Tree)
  except
    on ERuneBridgeBusyError do
      Inc(BusyOwn)
  end;
  try
    C.Press('Action')
  except
    on ERuneBridgeBusyError do
      Inc(BusyOwn)
  end;
  try
    Other.Close
  except
    on ERuneBridgeBusyError do
      Inc(BusyOther)
  end;
  try
    Other.Free
  except
    on ERuneBridgeBusyError do
      Inc(BusyOther)
  end;
  C.SetText('quote"\id', 'reentrant patch');
end;

procedure TProbe.RemoveOwn(Sender: TObject; const E: TRuneHostEvent);
begin
  Inc(Calls);
  C.Unregister(E.ControlId, E.Kind)
end;

procedure TProbe.Mark(Sender: TObject; const E: TRuneHostEvent);
begin
  C.DeferErrorSignal(A);
  C.DeferErrorSignal(A)
end;

procedure TProbe.Signal(Sender: TObject);
begin
  Inc(Signals);
  SignalGuard := C.CallbackActive;
  if RequeueSecond and (Signals = 2) then
    C.DeferErrorSignal(A);
  try
    C.Close
  except
    on ERuneBridgeBusyError do
      Inc(BusyRearm)
  end;
end;

procedure TProbe.Ordinary(Sender: TObject; const E: TRuneControlEvent);
begin
  if (E.TargetId = 'link') and (E.Href = 'app:help') then
    Inc(OrdinaryCount)
end;

procedure TProbe.Rich(Sender: TObject; const E: TRuneRichEvent);
begin
  if (E.TargetId = 'doc') and (E.Href = 'app:help') then
    Inc(RichCount)
end;

procedure TProbe.Ribbon(const E: TRuneRibbonEvent);
begin
  if E.Id = 'save' then
    Inc(RibbonCount)
end;

procedure TProbe.Provide(const E: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
begin
  Inc(ProviderCalls);
  if ApplicationOwner <> nil then
    try
      ApplicationOwner.Free
    except
      on ERuneBridgeBusyError do
        Inc(BusyOther)
    end;
  try
    C.Close
  except
    on ERuneBridgeBusyError do
      Inc(BusyOwn)
  end;
  if SelfProvider then
    Free
end;

procedure TProbe.CloseQuery(Sender: TObject; var AllowClose: Boolean);
begin
  Inc(CloseQueries);
  if CloseQueries = 1 then
  begin
    try
      C.Free
    except
      on ERuneBridgeBusyError do
        Inc(BusyOwn)
    end;
    AllowClose := False
  end
  else if CloseQueries = 2 then
    raise Exception.Create('close query test')
  else
    AllowClose := True;
end;

function TReadStream.Read(var Buffer; Count: Longint): Longint;
begin
  if C <> nil then
  begin
    try
      C.Close
    except
      on ERuneBridgeBusyError do
        Inc(Rejected)
    end;
    try
      C.Free
    except
      on ERuneBridgeBusyError do
        Inc(Rejected)
    end;
    try
      C.LoadTree('invalid')
    except
      on ERuneBridgeBusyError do
        Inc(Rejected)
    end;
    C := nil
  end;
  if Left > 0 then
  begin
    Result := Count;
    if Result > Left then
      Result := Left;
    FillChar(Buffer, Result, 32);
    Dec(Left, Result);
    Exit
  end;
  Result := Length(Data) - At;
  if Result > Count then
    Result := Count;
  if Result > 3 then
    Result := 3;
  if Result > 0 then
  begin
    Move(Data[At + 1], Buffer, Result);
    Inc(At, Result)
  end
end;

function TReadStream.Write(const Buffer; Count: Longint): Longint;
begin {$IFDEF FPC}Result := 0; {$ENDIF}raise EStreamError.Create('not writable')
end;

function TReadStream.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin {$IFDEF FPC}Result := -1; {$ENDIF}raise EStreamError.Create('nonseekable')
end;

procedure TWrongThread.Execute;
begin
  try
    C.Press('Action')
  except
    on ERuneBridgeThreadError do
      Safe := True
  end;
  Status := rune_bridge_press(H, 'Action');
end;

procedure TLeaseOwner.Attach(Target: TRuneHostController);
begin
  C := Target;
  C.BeginAttach(A);
  C.SetDetachHandler(A, Detach)
end;

procedure TLeaseOwner.Detach(Sender: TObject);
begin
  if C <> nil then
  begin
    C.EndAttach(A);
    C := nil
  end
end;

destructor TLeaseOwner.Destroy;
begin
  Detach(nil);
  inherited Destroy
end;

procedure ExerciseOwnerOrder(ControllerFirst: Boolean);
var
  O: TComponent;
  C: TRuneHostController;
  B: TLeaseOwner;
begin
  O := TComponent.Create(nil);
  try
    if ControllerFirst then
    begin
      C := TRuneHostController.Create(O);
      B := TLeaseOwner.Create(O)
    end
    else
    begin
      B := TLeaseOwner.Create(O);
      C := TRuneHostController.Create(O)
    end;
    C.LoadTree(Tree);
    B.Attach(C);
    Need(C.Attached, 'owner-order fixture attached');
  finally
    O.Free
  end;
  Need(True, 'ordinary component owner teardown, either sibling creation order')
end;

{$I RuneControllerChecks.inc}
{$I RuneProjectionDispatchChecks.inc}
{$I RuneProjectionCloseChecks.inc}
{$I RuneValueChecks.inc}

type
  TRibbonReadProbe = class(TMemoryStream)
  public
    Doc, Peer: TRuneHostController;
    Called, FailRead: Boolean;
    function Read(var Buffer; Count: Longint): Longint; override;
  end;

  TRibbonResolveProbe = class
  public
    Doc, Peer: TRuneHostController;
    Calls: Integer;
    procedure Resolve(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
  end;

procedure RequireRibbonLifecycleGuard(Doc, Peer: TRuneHostController);
var
  X: Boolean;
  Lease: TRuneHostLease;
  Serial: UInt64;
begin
  // The non-destructive preflight makes the RED fixture safe on old bindings.
  // Never finish a stream read through a retired wrapper.
  Serial := Doc.Generation;
  X := False;
  try
    Doc.CheckCanClose
  except
    on ERuneBridgeBusyError do
      X := True
  end;
  Need(X, 'active Ribbon operation must veto controller teardown preflight');
  X := False;
  try
    Doc.Close
  except
    on ERuneBridgeBusyError do
      X := True
  end;
  Need(X and Doc.HasTree and (Doc.Generation = Serial), 'active Ribbon operation must block Close');
  X := False;
  try
    Doc.LoadTree(Tree)
  except
    on ERuneBridgeBusyError do
      X := True
  end;
  Need(X and Doc.HasTree and (Doc.Generation = Serial), 'active Ribbon operation must block replacement');
  X := False;
  try
    Doc.BeginAttach(Lease);
    Doc.EndAttach(Lease)
  except
    on ERuneBridgeBusyError do
      X := True
  end;
  Need(X and not Doc.Attached, 'active Ribbon operation must block new attachment');
  // One controller's synchronous I/O/provider is not a native event callback.
  Peer.Close;
  Peer.LoadTree(Tree);
  Need(Peer.HasTree, 'independent document lifecycle remains usable');
end;

function TRibbonReadProbe.Read(var Buffer; Count: Longint): Longint;
var
  Rejected: Boolean;
begin
  if not Called then
  begin
    Called := True;
    Rejected := False;
    try
      Doc.Ribbon('Tools').LoadXml(TStream(nil))
    except
      on ERuneBridgeBusyError do
        Rejected := True
    end;
    Need(Rejected, 'nested stream read rejected before invoking another stream');
    // A failed nested guard must not release the enclosing stream's guard.
    RequireRibbonLifecycleGuard(Doc, Peer);
    if FailRead then
      raise EReadError.Create('scripted read failure');
  end;
  Result := inherited Read(Buffer, Count);
end;

procedure TRibbonResolveProbe.Resolve(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta);
begin
  Inc(Calls);
  RequireRibbonLifecycleGuard(Doc, Peer);
  Delta.Fields := [rrLabel];
  Delta.LabelText := 'Resolved ' + Current.Id;
end;

procedure ExerciseRibbonOperationGuard;
const
  SvgText = '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8" viewBox="0 0 8 8"><rect width="8" height="8" fill="#123456"/></svg>';
  HexPng = '89504E470D0A1A0A0000000D49484452000000010000000108060000001F15C4890000000D49444154789C63D06F3EFF1F0004E70281A59F24FC0000000049454E44AE426082';
var
  Doc, Peer: TRuneHostController;
  R: TRuneRibbon;
  S: TRibbonReadProbe;
  P: TRibbonResolveProbe;
  Old: TRuneRibbonVersion;
  Serial: UInt64;
  Data: UTF8String;
  I, J: Integer;
  X: Boolean;
begin
  Doc := TRuneHostController.Create(nil);
  Peer := TRuneHostController.Create(nil);
  P := TRibbonResolveProbe.Create;
  S := nil;
  try
    Doc.LoadTree(Tree);
    Peer.LoadTree(Tree);
    R := Doc.Ribbon('Tools');
    R.LoadXml(Xml);
    Serial := Doc.Generation;
    for I := 0 to 3 do
    begin
      S := TRibbonReadProbe.Create;
      try
        S.Doc := Doc;
        S.Peer := Peer;
        S.FailRead := I = 0;
        if I <= 1 then
          Data := UTF8String(Xml)
        else if I = 2 then
          Data := UTF8String(SvgText)
        else
        begin
          SetLength(Data, Length(HexPng) div 2);
          for J := 1 to Length(Data) do
            Data[J] := AnsiChar(StrToInt('$' + Copy(HexPng, J * 2 - 1, 2)));
        end;
        S.WriteBuffer(Data[1], Length(Data));
        S.Position := 0;
        Old := R.ReadState.Version;
        X := False;
        try
          case I of
            0, 1:
              R.LoadXml(S);
            2:
              R.SetSvgIcon('save', S);
            3:
              R.SetPngIcon('save', S);
          end
        except
          on E: ERuneRibbonError do
          begin
            if I <> 0 then
              raise;
            X := (E.Status = RUNE_IO_ERROR) and (Pos('scripted read failure', string(E.Message)) <> 0)
          end
        end;
        Need(S.Called and (Doc.Generation = Serial) and (Doc.Ribbon('Tools') = R), 'stream cannot retire its current Ribbon wrapper');
        if I = 0 then
          Need(X and (R.ReadState.Generation = Old.Generation) and (R.ReadState.Revision = Old.Revision), 'stream error leaves prior model and releases lifecycle guard');
        if I = 1 then
          Need(R.ReadState.Generation <> Old.Generation, 'fresh XML import after stream failure');
        if I = 2 then
          Need(R.ReadState.Control('save').Icon.Kind = rikSvg, 'guarded SVG stream applied');
        if I = 3 then
          Need(R.ReadState.Control('save').Icon.Kind = rikPng, 'guarded PNG stream applied');
        Doc.CheckCanClose; // finally released even on a failed virtual read
      finally
        FreeAndNil(S)
      end;
    end;
    // The raw resolver is also public; its lifetime is not tracked by the
    // managed RefreshRibbon transition flag when Refresh is called directly.
    P.Doc := Doc;
    P.Peer := Peer;
    R.OnResolve := P.Resolve;
    R.Refresh;
    Need((P.Calls = 2) and (R.ReadState.Control('save').LabelText = 'Resolved save'), 'direct Refresh protects its controller and publishes the provider batch');
    R.OnResolve := nil;
    Doc.Close;
    Doc.LoadTree(Tree);
    Need(Doc.HasTree, 'ordinary close and reload resume after Ribbon work');
  finally
    S.Free;
    Doc.Free;
    P.Free;
    Peer.Free
  end;
end;

procedure ExerciseReopenedReceipts;
var
  C: TRuneHostController;
  OldOrd, FreshOrd: TRuneControlState;
  OldRich, FreshRich: TRuneRichState;
  OldRibbon, FreshRibbon: TRuneRibbonVersion;
  Delta: TRuneRibbonDelta;
  PriorLifecycle: UInt64;
  OrdRejected, RichRejected, RibbonRejected: Boolean;
begin
  C := TRuneHostController.Create(nil);
  try
    C.LoadTree(Tree);
    C.Ribbon('Tools').LoadXml(Xml);
    OldOrd := C.ReadControl('link');
    OldRich := C.ReadRich('doc');
    OldRibbon := C.Ribbon('Tools').ReadState.Version;
    PriorLifecycle := C.Generation;

    C.Close;
    C.LoadTree(Tree);
    C.Ribbon('Tools').LoadXml(Xml); // Re-fetch: the old borrowed wrapper is dead.
    FreshOrd := C.ReadControl('link');
    FreshRich := C.ReadRich('doc');
    FreshRibbon := C.Ribbon('Tools').ReadState.Version;
    Need((C.Generation = PriorLifecycle + 2) and (OldOrd.Version.Revision = FreshOrd.Version.Revision) and (OldRich.Version.Revision = FreshRich.Version.Revision) and
      (OldRibbon.Revision = FreshRibbon.Revision), 'reopen advanced the Pascal lifecycle serial with matching initial native revisions');

    OldOrd.Widget.LabelText := 'Late from a retired document';
    OldRich.Widget.Source := '# Retired document';
    Delta := Default (TRuneRibbonDelta);
    Delta.Fields := [rrLabel];
    Delta.LabelText := 'Retired save';
    OrdRejected := False;
    RichRejected := False;
    RibbonRejected := False;
    try
      C.ApplyControl(OldOrd, [rcfLabel])
    except
      on E: ERuneControlStaleError do
        OrdRejected := E.Status = RUNE_STALE
    end;
    try
      C.ApplyRich(OldRich, [rrfSource])
    except
      on E: ERuneControlStaleError do
        RichRejected := E.Status = RUNE_STALE
    end;
    try
      C.Ribbon('Tools').UpdateAt('save', Delta, OldRibbon)
    except
      on E: ERuneRibbonStaleError do
        RibbonRejected := E.Status = RUNE_STALE
    end;
    Need(OrdRejected and (C.ReadControl('link').Widget.LabelText = 'Link'), 'retired ordinary receipt accepted or changed reopened document');
    Need(RichRejected and (C.ReadRich('doc').Widget.Source = '# Original'), 'retired rich receipt accepted or changed reopened document');
    Need(RibbonRejected and (C.Ribbon('Tools').ReadState.Control('save').LabelText = 'Save'), 'retired Ribbon receipt accepted or changed reopened document');

    FreshOrd.Widget.LabelText := 'Current link';
    C.ApplyControl(FreshOrd, [rcfLabel]);
    FreshRich.Widget.Source := '# Current document';
    C.ApplyRich(FreshRich, [rrfSource]);
    Delta.LabelText := 'Current save';
    C.Ribbon('Tools').UpdateAt('save', Delta, FreshRibbon);
    Need((C.ReadControl('link').Widget.LabelText = 'Current link') and (C.ReadRich('doc').Widget.Source = '# Current document') and
      (C.Ribbon('Tools').ReadState.Control('save').LabelText = 'Current save') and (C.Generation = PriorLifecycle + 2), 'fresh receipts update only current values, not the Pascal lifecycle serial');
  finally
    C.Free
  end
end;

procedure Actual;
var
  C, B: TRuneHostController;
  P, Q: TProbe;
  R: TRuneRibbon;
  L, L2, Stale: TRuneHostLease;
  H, H2: PRuneHost;
  G: UInt64;
  X: Boolean;
  N: Integer;
  S: TReadStream;
  Cs: TRuneControlState;
  Rs: TRuneRichState;
  W: TWrongThread;
  Bytes: UTF8String;
  Shared: TComponent;
  procedure Inject(const Id, K, Json: string);
  var
    I, EK, J: UTF8String;
  begin
    I := WireEncode(Id);
    EK := WireEncode(K);
    J := WireEncode(Json);
    CheckRune('test callback boundary', rune_bridge_emit_test_event(H, PAnsiChar(I), PAnsiChar(EK), PAnsiChar(J)))
  end;

begin
  C := TRuneHostController.Create(nil);
  B := TRuneHostController.Create(nil);
  P := TProbe.Create(nil);
{$IFNDEF RUNE_BRIDGE_STATIC}
  Need(ActiveImage = '', 'creating unconfigured controllers never loads the native bridge');
{$ENDIF}
  try
    P.C := C;
    P.Other := B;
    Need(not C.HasTree and (C.Generation = 0) and not C.Attached and not C.RunningStandalone, 'lazy initial state');
    X := False;
    try
      C.BeginAttach(L)
    except
      on ERuneBridgeInputError do
        X := True
    end;
    Need(X, 'attach without a tree rejected');
    C.Close;
    Need(C.Generation = 0, 'unused close is lazy');
    C.LoadTree(Tree);
    B.LoadTree(Tree);
    Need(C.HasTree and (C.Generation = 1) and (B.Generation = 1), 'two independently loaded hosts');
    Need(ExpandFileName(ActiveImage) = ExpandFileName(string(GetEnvironmentVariable('RUNE_BRIDGE_LIB_PATH'))), 'real loaded native image equals requested path');
    R := C.Ribbon('Tools');
    Need(R = C.Ribbon('Tools'), 'same generation Ribbon borrows the same named controller');
    R.LoadXml(Xml);
    G := C.Generation;
    X := False;
    try
      C.LoadTree('{')
    except
      on ERuneBridgeInputError do
        X := True
    end;
    Need(X and (C.Generation = G) and (R = C.Ribbon('Tools')) and (Length(R.ReadState.Controls) > 1), 'failed replacement preserved existing Ribbon and model');
    S := TReadStream.Create;
    try
      Bytes := UTF8String(Tree);
      SetLength(S.Data, 3 + Length(Bytes));
      S.Data[1] := AnsiChar($EF);
      S.Data[2] := AnsiChar($BB);
      S.Data[3] := AnsiChar($BF);
      Move(Bytes[1], S.Data[4], Length(Bytes));
      S.C := C;
      C.LoadTree(S);
      Need((S.At = Length(S.Data)) and (S.Rejected = 3), 'nonseekable bounded BOM stream; reentrant close/free/reload denied')
    finally
      S.Free
    end;
    Need(C.Generation = G + 1, 'successful stream invalidates previous generation');
    G := C.Generation;
    S := TReadStream.Create;
    try
      S.Data := '{"name":"x"}';
      S.Data[10] := AnsiChar($FF);
      X := False;
      try
        C.LoadTree(S)
      except
        on ERuneBridgeInputError do
          X := True
      end;
      Need(X and (C.Generation = G), 'invalid UTF-8 preserved generation')
    finally
      S.Free
    end;
    S := TReadStream.Create;
    try
      S.Left := 16 * 1024 * 1024 + 4;
      X := False;
      try
        C.LoadTree(S)
      except
        on ERuneProtocolError do
          X := True
      end;
      Need(X and (C.Generation = G), 'overlimit stream preserved tree')
    finally
      S.Free
    end;
    X := False;
    try
      C.LoadTree(Tree + #0 + '{}')
    except
      on ERuneProtocolError do
        X := True
    end;
    Need(X, 'reject NUL truncation');
    X := False;
    try
      C.LoadTree(string(Char($D800)))
    except
      on ERuneProtocolError do
        X := True
    end;
    Need(X, 'reject unpaired surrogate');
    C.SetTheme(rtmLight);
    B.SetTheme(rtmDark);
    Need((C.Theme.Effective = retLight) and (B.Theme.Effective = retDark), 'independent themes');
    C.SetText('quote"\id', '');
    C.SetVisible('quote"\id', False);
    C.SetVisible('quote"\id', True);
    C.RegisterHandler('Action', 'press', P.Exact);
    C.OnControlEvent := P.Miss;
    C.RegisterHandler('ACTION', 'press', P.Fail);
    C.Press('Action');
    X := False;
    try
      C.Press('action')
    except
      on ERuneBridgeInputError do
        X := True
    end;
    Need(X, 'wrong-case wire name rejected, registered routes do not alias');
    C.Press('Other');
    Need((P.Calls = 1) and (P.Fallbacks = 1) and (P.Last.ControlId = 'Other'), 'case-exact names; fallback only on miss');
    C.RegisterHandler('Action', 'press', P.RemoveOwn);
    C.Press('Action');
    C.Press('Action');
    Need((P.Calls = 2) and (P.Fallbacks = 2), 'safe self-unsubscribe');
    C.RegisterHandler('Action', 'press', P.Fail);
    X := False;
    try
      C.Press('Action')
    except
      on E: ERuneDispatchError do
        X := (E.CauseClass = 'TObject') and (E.ControlName = 'Action') and (E.EventKind = 'press')
    end;
    Need(X, 'non-Exception caught at cdecl and rethrown with identity');
    C.CheckCallbackError;
    C.RegisterHandler('Action', 'press', P.Guard);
    C.Press('Action');
    Need((P.BusyOwn = 4) and (P.BusyOther = 2) and C.HasTree and B.HasTree, 'own and peer destructive calls denied during callback');
    C.RegisterHandler('Action', 'press', P.Exact);
    C.Press('Action');
    Need(P.Calls = 3, 'controller still works after reentrant Free');
    C.SetEnabled('Action', False);
    X := False;
    try
      C.Press('Action')
    except
      on ERuneBridgeInputError do
        X := True
    end;
    Need(X and (P.Calls = 3), 'disabled cannot press');
    C.SetEnabled('Action', True);
    C.Press('Action');
    Need(P.Calls = 4, 'reenabled button');
    Q := TProbe.Create(nil);
    C.RegisterHandler('Action', 'press', Q.Exact);
    Q.Free;
    N := P.Fallbacks;
    C.Press('Action');
    Need(P.Fallbacks = N + 1, 'destroyed subscriber removed before dispatch');
    Cs := C.ReadControl('link');
    Need(Cs.Widget.Kind = rckLink, 'typed ordinary read');
    Cs.Widget.LabelText := 'Updated';
    C.ApplyControl(Cs, [rcfLabel]);
    Need(C.ReadControl('link').Widget.LabelText = 'Updated', 'typed ordinary update');
    Rs := C.ReadRich('doc');
    Need(Rs.Widget.Kind = rrkMarkdown, 'typed rich read');
    C.Ribbon('Tools').LoadXml(Xml);
    Q := TProbe.Create(nil);
    Q.C := C;
    Q.SelfProvider := True;
    C.SetRibbonProvider('Tools', Q.Provide);
    ProviderCalls := 0;
    C.RefreshRibbon('Tools');
    Need(ProviderCalls = 1, 'provider that freed its receiver is not called for later ribbon items');
    H := C.BeginAttach(L);
    P.A := L;
    H2 := B.BeginAttach(L2);
    Need((H <> nil) and (H2 <> nil) and (H <> H2), 'independent native host handles');
    X := False;
    try
      B.EndAttach(P.A)
    except
      on ERuneBridgeInputError do
        X := True
    end;
    Need(X and C.Attached and B.Attached, 'cross-controller lease rejected');
    B.EndAttach(L2);
    X := False;
    try
      C.Close
    except
      on ERuneBridgeBusyError do
        X := True
    end;
    Need(X and C.Attached, 'leased Close rejected');
    X := False;
    try
      C.Free
    except
      on ERuneBridgeBusyError do
        X := True
    end;
    Need(X and C.Attached, 'leased Free without safe detach rejected');
    X := False;
    try
      C.RunStandalone('forbidden', 100, 100)
    except
      on ERuneBridgeBusyError do
        X := True
    end;
    Need(X, 'cannot present standalone during embedding');
    X := False;
    try
      C.LoadTree(Tree)
    except
      on ERuneBridgeBusyError do
        X := True
    end;
    Need(X and (C.Generation = G), 'bound tree cannot silently replace the native surface');
    C.RegisterOrdinary('link', 'control_action', P.Ordinary);
    Inject('link', 'control_action', LinkEvent);
    C.CheckCallbackError;
    C.RegisterRich('doc', 'control_action', P.Rich);
    Inject('doc', 'control_action', DocEvent);
    C.CheckCallbackError;
    Need((P.OrdinaryCount = 1) and (P.RichCount = 1), 'typed rich and ordinary callbacks exactly once');
    N := P.Fallbacks;
    Inject('doc', 'control_action', '{}');
    X := False;
    try
      C.CheckCallbackError
    except
      on ERuneDispatchError do
        X := True
    end;
    Need(X and (P.RichCount = 1) and (P.Fallbacks = N), 'claimed malformed rich event has one error and no fallback');
    C.RegisterHandler('Tools', 'ribbon_action', P.RawRibbonRoute);
    C.SetRibbonHandler('Tools', rhAction, P.Ribbon);
    Inject('Tools', 'ribbon_action', RibbonEvent);
    C.CheckCallbackError;
    Need((P.RibbonCount = 1) and (P.RawRibbon = 0), 'registered Ribbon wins exactly once');
    X := False;
    Inject('Tools', 'ribbon_action', BadRibbonEvent);
    try
      C.CheckCallbackError
    except
      on E: ERuneDispatchError do
        X := (E.CauseClass = 'ERuneProtocolError') and (E.ControlName = 'Tools')
    end;
    Need(X and (P.RibbonCount = 1) and (P.RawRibbon = 0), 'invalid plain-button phase has one error, no fallback');
    Q := TProbe.Create(nil);
    C.SetRibbonHandler('Tools', rhAction, Q.Ribbon);
    Q.Free;
    Inject('Tools', 'ribbon_action', RibbonEvent);
    Need(P.RawRibbon = 1, 'destroyed Ribbon target falls back to exact route');
    C.SetDeferredErrorSignal(L, P.Signal);
    C.RegisterHandler('Action', 'press', P.Fail);
    rune_bridge_press(H, 'Action');
    rune_bridge_press(H, 'Action');
    Need((P.Signals = 1) and P.SignalGuard and (P.BusyRearm = 1), 'first pending error posts once, under callback guard');
    B.RegisterHandler('Action', 'press', P.Mark);
    B.Press('Action');
    Need((P.Signals = 2) and P.SignalGuard and (P.BusyRearm = 2), 'rearm once after other host callback; protected even through transport');
    X := False;
    try
      C.CheckCallbackError
    except
      on ERuneDispatchError do
        X := True
    end;
    Need(X, 'deferred error drains once');
    C.CheckCallbackError;
    W := TWrongThread.Create(True);
    try
      W.C := C;
      W.H := H;
      W.Start;
      W.WaitFor;
      Need(W.Safe and (W.Status = RUNE_OK), 'wrong-thread SDK call rejected and raw worker event contained')
    finally
      W.Free
    end;
    X := False;
    try
      C.CheckCallbackError
    except
      on E: ERuneDispatchError do
        X := E.BridgeStatus = RUNE_WRONG_THREAD
    end;
    Need(X and (P.Signals = 2), 'wrong-thread failure never invokes weak UI transport');
    Stale := L;
    C.EndAttach(L);
    H := C.BeginAttach(L);
    X := False;
    try
      C.EndAttach(Stale)
    except
      on ERuneBridgeInputError do
        X := True
    end;
    Need(X and C.Attached, 'stale lease cannot detach new generation');
    C.EndAttach(L);
    C.Close;
    Need(not C.HasTree and (C.Generation > G), 'native close invalidates tree generation');
    C.LoadTree(Tree);
    Need(C.HasTree, 'close followed by reuse');
    X := False;
    try
      C.RunStandalone('invalid dimensions', 0, 0)
    except
      on ERuneWindowError do
        X := True
    end;
    Need(X and not C.RunningStandalone, 'failed standalone returns to idle');
    Shared := TComponent.Create(nil);
    try
      Q := TProbe.Create(Shared);
      C.RegisterHandler('Action', 'press', Q.Exact);
      Q.Free;
      Need(True, 'explicit early receiver Free under owner')
    finally
      Shared.Free
    end;
    ExerciseOwnerOrder(True);
    ExerciseOwnerOrder(False);
    ExerciseApplication;
    ExerciseCheckedOwnership;
    ExerciseDeferredRetirement;
    ExerciseProjectionDispatch;
    ExerciseOwnerValueWrites;
    ExerciseReopenedReceipts;
    ExerciseRibbonOperationGuard
  finally
    if C.Attached then
      C.EndAttach(L);
    if B.Attached then
      B.EndAttach(L2);
    P.Free;
    B.Free;
    C.Free
  end
end;

procedure FakeWindow;
var
  C: TRuneHostController;
  P: TProbe;
  Failed: Boolean;
begin
  C := TRuneHostController.Create(nil);
  P := TProbe.Create(nil);
  try
    P.C := C;
    C.LoadTree(Tree);
    Need(ExpandFileName(ActiveImage) = ExpandFileName(string(GetEnvironmentVariable('RUNE_BRIDGE_LIB_PATH'))), 'fixture-only consumer resolved the explicit image');
    C.OnCloseQuery := P.CloseQuery;
    Failed := False;
    try
      C.RunStandalone('fixture', 640, 400)
    except
      on E: ERuneDispatchError do
        Failed := (E.EventKind = 'close_query') and (E.CauseClass = 'Exception')
    end;
    Need(Failed and (P.CloseQueries = 3) and (P.BusyOwn = 1) and not C.RunningStandalone, 'ABI fixture: veto, retain exception without unwind and veto, allow, then report');
  finally
    P.Free;
    C.Free
  end
end;

begin
  try
    if (ParamCount = 1) and (ParamStr(1) = '--loop-fixture') then
    begin
      FakeWindow;
      ExerciseProjectionCloseFixture
    end
    else if (ParamCount = 5) and (ParamStr(1) = '--projection-close-window') and (ParamStr(4) = '--trace') then
      RunProjectionCloseScript(ParamStr(2), ParamStr(3), ParamStr(5), False)
    else
      Actual;
    Writeln('PASS ', Checks, ' controller assertions')
  except
    on E: Exception do
    begin
      Writeln('FAIL after ', Checks, ': ', E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end

end.
