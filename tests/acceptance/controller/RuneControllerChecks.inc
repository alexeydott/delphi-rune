// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
function ActiveImage: string;
{$IFDEF MSWINDOWS}
var
  H: HMODULE;
  N: Cardinal;
begin
  H := GetModuleHandleW('rune_bridge.dll');
  if H = 0 then
    Exit('');
  SetLength(Result, 32768);
  N := GetModuleFileNameW(H, PWideChar(Result), Length(Result));
  if (N = 0) or (N >= 32768) then
    Exit('!unknown');
  SetLength(Result, N)
end;
{$ELSE}

var
  F: TextFile;
  Line, Path: AnsiString;
  P: Integer;
begin
  Result := '';
  AssignFile(F, '/proc/self/maps');
  Reset(F);
  try
    while not EOF(F) do
    begin
      Readln(F, Line);
      P := Pos('/', Line);
      if P = 0 then
        Continue;
      Path := Copy(Line, P, Length(Line));
      if ExtractFileName(UTF8Decode(Path)) = 'librune_bridge.so' then
      begin
        if Result = '' then
          Result := UTF8Decode(Path)
        else if Result <> UTF8Decode(Path) then
          Exit('!multiple-images')
      end
    end
  finally
    CloseFile(F)
  end
end;
{$ENDIF}

type
  TRawGuardState = record
    Target: TRuneHostController;
    App: TRuneApplication;
    CloseBusy, FreeBusy, AppBusy, Unexpected: Boolean;
  end;

  PRawGuardState = ^TRawGuardState;

procedure MixedRawCallback(Ctx: Pointer; Id, Kind, Payload: PAnsiChar); cdecl;
var
  S: PRawGuardState;
begin
  if Ctx = nil then
    Exit;
  S := PRawGuardState(Ctx); // Deliberately bypass the portable callback trampoline.
  try
    try
      S.Target.Close
    except
      on E: ERuneBridgeBusyError do
        S.CloseBusy := E.Status = RUNE_BUSY
    end;
    try
      S.Target.Free
    except
      on E: ERuneBridgeBusyError do
        S.FreeBusy := E.Status = RUNE_BUSY
    end;
    try
      S.App.Free
    except
      on E: ERuneBridgeBusyError do
        S.AppBusy := E.Status = RUNE_BUSY
    end;
  except
    S.Unexpected := True
  end
end;

procedure ExerciseCheckedOwnership;
var
  A: TRuneApplication;
  C, D: TRuneHostController;
  R: TRuneRibbon;
  S: TRawGuardState;
  Raw: PRuneHost;
  G: UInt64;
begin
  A := TRuneApplication.Create(nil);
  Raw := nil;
  try
    C := A.NewDocument(Tree);
    D := A.NewDocument(Tree);
    R := C.Ribbon('Tools');
    R.LoadXml(Xml);
    G := C.Generation;
    S := Default (TRawGuardState);
    S.Target := C;
    S.App := A;
    Raw := rune_host_create(@MixedRawCallback, @S);
    Need(Raw <> nil, 'create independent non-controller raw host');
    CheckRune('legacy raw callback', rune_bridge_emit_test_event(Raw, 'external', 'press', '{}'));
    Need(S.CloseBusy and S.FreeBusy and S.AppBusy and not S.Unexpected, 'native checked destructor preserves all owners inside an unrelated raw callback');
    Need((A.Count = 2) and (A.Documents[0] = C) and (C.Generation = G) and C.HasTree and D.HasTree and (C.Ribbon('Tools') = R) and (Length(R.ReadState.Controls) > 1),
      'BUSY leaves controller, listeners, native pointer, Ribbon and complete application component graph alive');
    C.Press('Action');
    D.Press('Action');
    C.Close;
    Need(not C.HasTree, 'same controller closes normally once raw callback unwinds');
  finally
    CheckRune('destroy test raw host', rune_host_destroy(Raw));
    A.Free
  end
end;

procedure ExerciseDeferredRetirement;
var
  C, D: TRuneHostController;
  P: TProbe;
  H: PRuneHost;
begin
  C := TRuneHostController.Create(nil);
  D := TRuneHostController.Create(nil);
  P := TProbe.Create(nil);
  try
    C.LoadTree(Tree);
    D.LoadTree(Tree);
    P.C := C;
    P.RequeueSecond := True;
    H := C.BeginAttach(P.A);
    C.SetDeferredErrorSignal(P.A, P.Signal);
    C.RegisterHandler('Action', 'press', P.Fail);
    CheckRune('simulate raw event for cancellation', rune_bridge_press(H, 'Action'));
    D.RegisterHandler('Action', 'press', P.Mark);
    D.Press('Action');
    Need((P.Signals = 2) and P.SignalGuard, 'transport was requeued during the outer notification itself');
    C.EndAttach(P.A);
    C.Free;
    C := nil;
    P.C := D;
    D.RegisterHandler('Action', 'press', P.Exact);
    D.Press('Action');
    Need((P.Signals = 2) and (P.Calls = 1), 'later native callback cannot touch a retired controller ticket')
  finally
    if C <> nil then
    begin
      if C.Attached then
        C.EndAttach(P.A);
      C.Free
    end;
    P.Free;
    D.Free
  end
end;

procedure ExerciseApplication;
var
  A: TRuneApplication;
  D, E, X: TRuneHostController;
  P: TProbe;
  L: TRuneHostLease;
  Raised: Boolean;
begin
  A := TRuneApplication.Create(nil);
  try
    Need(A.Count = 0, 'empty optional document owner');
    D := A.NewDocument;
    E := A.NewDocument(Tree);
    Need((A.Count = 2) and (A.Documents[0] = D) and (A.Documents[1] = E) and not D.HasTree and E.HasTree, 'lazy and loaded documents under one owner');
    Raised := False;
    try
      A.NewDocument('{')
    except
      on ERuneBridgeInputError do
        Raised := True
    end;
    Need(Raised and (A.Count = 2), 'failed document load rolls back ownership');
    X := TRuneHostController.Create(nil);
    try
      Raised := False;
      try
        A.Run(X, 'foreign', 20, 20)
      except
        on ERuneBridgeInputError do
          Raised := True
      end;
      Need(Raised, 'standalone rejects foreign documents')
    finally
      X.Free
    end;
    E.BeginAttach(L);
    Raised := False;
    try
      A.Free
    except
      on ERuneBridgeBusyError do
        Raised := True
    end;
    Need(Raised and (A.Count = 2) and E.Attached, 'application preflight preserves all children when one is leased');
    E.EndAttach(L);
    D.LoadTree(Tree);
    E.Ribbon('Tools').LoadXml(Xml);
    P := TProbe.Create(nil);
    try
      P.C := E;
      P.ApplicationOwner := A;
      E.SetRibbonProvider('Tools', P.Provide);
      E.RefreshRibbon('Tools');
      Need((P.BusyOther > 0) and D.HasTree and E.HasTree and (A.Count = 2), 'pure Pascal provider on second document cannot partially close its first sibling')
    finally
      P.Free
    end;
    D.Free;
    Need((A.Count = 1) and (A.Documents[0] = E), 'list reflects early document destruction')
  finally
    A.Free
  end
end;
