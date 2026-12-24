// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
{ One Pascal consumer is used by OS window tests and the local ABI scheduling fixture.
  The fixture also tests permanently vetoed states without leaking a live window. }
type
  TClosePolicyState = record
    Document: TRuneHostController;
    TraceFile, History: string;
    ReleaseOnQuery: TComponent;
    ReplacementQuery: TRuneHostCloseQuery;
  end;

  PClosePolicyState = ^TClosePolicyState;

  TProjectionCloseProbe = class(TComponent)
  public
    State: PClosePolicyState;
    Role: Char;
    Plan: string;
    Calls: Integer;
    function Consume(const Event: TRuneHostEvent): TRuneProjectionDecision;
    procedure Query(Sender: TObject; var AllowClose: Boolean);
  end;

const
  PolicyTree = '{"kind":"form","name":"root","w":420,"h":200,"children":[' + '{"kind":"button","name":"ClosePolicy","x":16,"y":12,"w":166,"h":44,"text":"Close policy"}]}';

procedure WritePolicyLog(var State: TClosePolicyState; const Item: string);
var
  S: TFileStream;
  B: UTF8String;
begin
  State.History := State.History + Item + ';';
  if State.TraceFile = '' then
    Exit;
  B := UTF8String(Item + #10);
  if FileExists(State.TraceFile) then
    S := TFileStream.Create({$IFDEF FPC}UTF8Encode(State.TraceFile){$ELSE}State.TraceFile{$ENDIF}, fmOpenReadWrite or fmShareDenyNone)
  else
    S := TFileStream.Create({$IFDEF FPC}UTF8Encode(State.TraceFile){$ELSE}State.TraceFile{$ENDIF}, fmCreate or fmShareDenyNone);
  try
    S.Seek(0, soEnd);
    S.WriteBuffer(B[1], Length(B))
  finally
    S.Free
  end;
end;

function TProjectionCloseProbe.Consume(const Event: TRuneHostEvent): TRuneProjectionDecision;
begin
  Result := rpdUnclaimed
end;

procedure TProjectionCloseProbe.Query(Sender: TObject; var AllowClose: Boolean);
var
  Step: Char;
  WasBusy: Boolean;
begin
  Need((Sender = State^.Document) and State^.Document.RunningStandalone and State^.Document.CallbackActive and AllowClose, 'close policy runs with a fresh vote on the owner callback');
  Inc(Calls);
  if Calls <= Length(Plan) then
    Step := Plan[Calls]
  else
    Step := 'A';
  WritePolicyLog(State^, Role + string(IntToStr(Calls)) + Step);
  case Step of
    'V':
      AllowClose := False;
    'E':
      raise Exception.Create('scripted close-query error');
    'D':
      FreeAndNil(State^.ReleaseOnQuery);
    'R':
      State^.Document.OnCloseQuery := State^.ReplacementQuery;
    'C':
      State^.Document.OnCloseQuery := nil;
    'S':
      State^.Document.OnCloseQuery := Query;
    'G':
      begin
        WasBusy := False;
        try
          State^.Document.Close
        except
          on ERuneBridgeBusyError do
            WasBusy := True
        end;
        Need(WasBusy, 'projected close query cannot destroy a running document');
        AllowClose := False
      end;
  end;
end;

procedure RunProjectionCloseScript(const Mode, Title, TraceFile: string; Synthetic: Boolean);
var
  C: TRuneHostController;
  State: TClosePolicyState;
  P, Ordinary, Candidate, NextPolicy: TProjectionCloseProbe;
  Lease: TRuneHostLease;
  Serial: UInt64;
  Guard: Boolean;
  Observed, Expected, ExpectedError: string;
  function NewProbe(Role: Char; const Plan: string): TProjectionCloseProbe;
  begin
    Result := TProjectionCloseProbe.Create(nil);
    Result.State := @State;
    Result.Role := Role;
    Result.Plan := Plan
  end;

begin
  State := Default (TClosePolicyState);
  C := TRuneHostController.Create(nil);
  P := nil;
  Ordinary := nil;
  Candidate := nil;
  NextPolicy := nil;
  try
    State.Document := C;
    State.TraceFile := TraceFile;
    Candidate := NewProbe('X', 'E');
    C.LoadProjectedTree(PolicyTree, Candidate, Candidate.Consume, Candidate.Query);
    Candidate := nil;
    P := NewProbe('P', '');
    Ordinary := NewProbe('U', '');
    C.OnCloseQuery := Ordinary.Query;
    ExpectedError := '';
    if Mode = 'matrix' then
    begin
      P.Plan := 'GAEAA';
      Ordinary.Plan := 'AVAEA';
      Expected := 'P1G;U1A;P2A;U2V;P3E;U3A;P4A;U4E;P5A;U5A;';
      ExpectedError := 'projection_close_query'
    end
    else if Mode = 'alone' then
    begin
      P.Plan := 'VA';
      C.OnCloseQuery := nil;
      Expected := 'P1V;P2A;'
    end
    else if (Mode = 'orphan') or (Mode = 'destroying') then
      Expected := 'U1A;U2A;'
    else if Mode = 'user-destroying' then
      Expected := 'P1A;P2A;'
    else if (Mode = 'optional') or (Mode = 'raw-replacement') then
      Expected := 'U1A;'
    else if Mode = 'same' then
    begin
      P.Plan := 'VA';
      C.OnCloseQuery := P.Query;
      Expected := 'P1V;P2A;'
    end
    else if Mode = 'remove-user' then
    begin
      P.Plan := 'DA';
      Expected := 'P1D;P2A;'
    end
    else if Mode = 'remove-adapter-in-ordinary' then
    begin
      Ordinary.Plan := 'DA';
      Expected := 'P1A;U1D;U2A;'
    end
    else if Mode = 'replace-ordinary' then
    begin
      NextPolicy := NewProbe('N', 'VA');
      State.ReplacementQuery := NextPolicy.Query;
      Ordinary.Plan := 'R';
      Expected := 'U1R;N1V;N2A;'
    end
    else if Mode = 'remove-ordinary' then
    begin
      Ordinary.Plan := 'C';
      Expected := 'U1C;'
    end
    else if Mode = 'same-ordinary' then
    begin
      Ordinary.Plan := 'S';
      Expected := 'U1S;'
    end
    else
      raise EArgumentException.Create('Unknown close-script mode');

    if Mode = 'optional' then
      C.LoadProjectedTree(PolicyTree, P, P.Consume)
    else
      C.LoadProjectedTree(PolicyTree, P, P.Consume, P.Query);
    // Old X is retired. A rejected receiver and invalid native JSON must not replace P.
    Candidate := NewProbe('Y', 'E');
    Serial := C.Generation;
    Guard := False;
    try
      C.LoadProjectedTree(PolicyTree, Candidate, Candidate.Consume, Ordinary.Query)
    except
      on ERuneProtocolError do
        Guard := True
    end;
    Need(Guard and (Candidate.Owner = nil) and (C.Generation = Serial), 'foreign projection close method was not adopted');
    if not Synthetic then
    begin
      Guard := False;
      try
        C.LoadProjectedTree('{bad', Candidate, Candidate.Consume, Candidate.Query)
      except
        on ERuneBridgeInputError do
          Guard := True
      end;
      Need(Guard and (Candidate.Owner = nil) and (C.Generation = Serial), 'native rejection preserves previous close policy');
    end;
    FreeAndNil(Candidate);
    if Mode = 'remove-user' then
    begin
      State.ReleaseOnQuery := Ordinary;
      Ordinary := nil
    end;
    if Mode = 'remove-adapter-in-ordinary' then
      State.ReleaseOnQuery := P;
    if Mode = 'user-destroying' then
      Ordinary.Destroying;
    if (Mode = 'orphan') or (Mode = 'optional') then
    begin
      P.Free;
      P := nil
    end
    else if Mode = 'destroying' then
    begin
      P.Destroying;
      P := nil
    end
    else
    begin
      P := nil;
      if (Mode = 'raw-replacement') or (Mode = 'replace-ordinary') or (Mode = 'remove-ordinary') or (Mode = 'same-ordinary') then
        C.LoadTree(PolicyTree)
    end;
    C.BeginAttach(Lease);
    C.EndAttach(Lease);
    Need(State.History = '', 'no close queries from tree replacement or attaching/detaching');
    if TraceFile <> '' then
      WritePolicyLog(State, 'ready');
    State.History := '';
    Observed := '';
    try
      C.RunStandalone(Title, 420, 200)
    except
      on E: ERuneDispatchError do
        Observed := E.EventKind
    end;
    Need((Observed = ExpectedError) and (State.History = Expected) and not C.RunningStandalone, 'wrong close order, decision, retained error or registration: ' + State.History + ' / ' + Observed);
    C.Close;
    Need(State.History = Expected, 'explicit host Close did not invoke either close policy');
    if TraceFile <> '' then
      WritePolicyLog(State, 'done');
  finally
    if (P <> nil) and (P.Owner = nil) then
      P.Free;
    Candidate.Free;
    State.ReleaseOnQuery.Free;
    Ordinary.Free;
    NextPolicy.Free;
    C.Free;
  end;
end;

procedure ExerciseProjectionCloseFixture;
begin
  RunProjectionCloseScript('matrix', '@00001', '', True);
  RunProjectionCloseScript('alone', '@01', '', True);
  RunProjectionCloseScript('orphan', '@00', '', True);
  RunProjectionCloseScript('destroying', '@00', '', True);
  RunProjectionCloseScript('user-destroying', '@00', '', True);
  RunProjectionCloseScript('optional', '@1', '', True);
  RunProjectionCloseScript('same', '@01', '', True);
  RunProjectionCloseScript('remove-user', '@01', '', True);
  RunProjectionCloseScript('remove-adapter-in-ordinary', '@00', '', True);
  RunProjectionCloseScript('raw-replacement', '@1', '', True);
  RunProjectionCloseScript('replace-ordinary', '@001', '', True);
  RunProjectionCloseScript('remove-ordinary', '@01', '', True);
  RunProjectionCloseScript('same-ordinary', '@1', '', True);
end;
