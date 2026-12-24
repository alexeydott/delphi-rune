// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneFpcFloatEnvTests;

{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ASMMODE INTEL}
{$IF NOT (DEFINED(LINUX) AND DEFINED(CPUX86_64))}{$FATAL Linux x86-64 oracle only}{$ENDIF}

uses cthreads, Classes, SysUtils, RuneFpcFloatEnv;

type
  TRegs = packed record
    CW, SW: Word;
    MXCSR: Cardinal;
  end;

  TSimulatedError = class(Exception);

  TCheckThread = class(TThread)
  public
    ForeignToken: ^TRuneFpcFloatEnvironment;
    Ok: Boolean;
    procedure Execute; override;
  end;

  // An independent Linux/glibc caller: observe x87 and SSE directly, and use
  // libm to install flags/traps. Never use the production save/restore routines
  // to manufacture the comparison result. All changes happen in this process.
function FeDisable(Mask: Integer): Integer; cdecl; external 'm' name 'fedisableexcept';
function FeEnable(Mask: Integer): Integer; cdecl; external 'm' name 'feenableexcept';
function FeClear(Mask: Integer): Integer; cdecl; external 'm' name 'feclearexcept';
function FeRaise(Mask: Integer): Integer; cdecl; external 'm' name 'feraiseexcept';
function FeRound(Mode: Integer): Integer; cdecl; external 'm' name 'fesetround';

procedure ReadRegs(out R: TRegs); cdecl; assembler;
nostackframe;
asm
  fnstcw [rdi]
  fnstsw [rdi+2]
  stmxcsr [rdi+4]
end;

procedure SetMXCSR(constref Value: Cardinal); cdecl; assembler;
nostackframe;
asm ldmxcsr [rdi] end;

procedure Check(Cond: Boolean; const Msg: AnsiString);
begin
  if not Cond then
    raise Exception.Create(Msg)
end;

function Same(const A, B: TRegs): Boolean;
begin
  Result := (A.CW = B.CW) and (A.SW = B.SW) and (A.MXCSR = B.MXCSR)
end;

procedure DifferentCaller(out R: TRegs);
var
  Bits: Cardinal;
begin
  Check((FeDisable($3D) >= 0) and (FeClear($3D) = 0) and (FeRound($400) = 0) and (FeRaise($20) = 0) and (FeEnable($0D) >= 0), 'Cannot create independent fenv');
  ReadRegs(R);
  // x87 down + inexact; SSE up + FTZ + underflow; invalid, zero-divide
  // and overflow remain unmasked. A saved trap mask alone cannot pass.
  Bits := (R.MXCSR and not Cardinal($603F)) or $4000 or $8000 or $10;
  SetMXCSR(Bits);
  ReadRegs(R);
  Check(((R.CW and $C00) = $400) and ((R.CW and $0D) = 0) and ((R.SW and $20) <> 0) and ((R.MXCSR and $E03F) = $C010), 'Sentinel did not differ between x87/SSE');
end;

procedure Scenario(RaiseInside: Boolean);
var
  Guard: TRuneFpcFloatEnvironment;
  Before, DuringFp, AfterFp: TRegs;
  Seen: Boolean;
begin
  DifferentCaller(Before);
  Seen := False;
  try
    Guard := EnterRuneFpcFloatEnvironment;
    try
      ReadRegs(DuringFp);
      Check((DuringFp.CW = $037F) and ((DuringFp.SW and $3F) = 0) and (DuringFp.MXCSR = $1F80), 'Native mode was not isolated');
      Check((FeRound($C00) = 0) and (FeRaise($01 or $20) = 0), 'Inside native mutation failed');
      if RaiseInside then
        raise TSimulatedError.Create('fixture');
    finally
      LeaveRuneFpcFloatEnvironment(Guard);
      ReadRegs(AfterFp);
    end;
  except
    on TSimulatedError do
      Seen := True
  end;
  Check((Seen = RaiseInside) and Same(Before, AfterFp), 'Caller flags/masks/rounding were not restored');
end;

procedure TCheckThread.Execute;
var
  Here: TRuneFpcFloatEnvironment;
  Before, AfterFp: TRegs;
  Refused: Boolean;
begin
  Here := EnterRuneFpcFloatEnvironment;
  try
    DifferentCaller(Before);
    Refused := False;
    try
      LeaveRuneFpcFloatEnvironment(ForeignToken^)
    except
      on ERuneFloatEnvironmentError do
        Refused := True
    end;
    ReadRegs(AfterFp);
    Ok := Refused and Same(Before, AfterFp);
  finally
    LeaveRuneFpcFloatEnvironment(Here)
  end;
end;

procedure Ownership;
var
  Outer, Inner: TRuneFpcFloatEnvironment;
  T: TCheckThread;
  Refused: Boolean;
  A, B: TRegs;
begin
  Outer := EnterRuneFpcFloatEnvironment;
  try
    Inner := EnterRuneFpcFloatEnvironment;
    try
      ReadRegs(A);
      Refused := False;
      try
        LeaveRuneFpcFloatEnvironment(Outer)
      except
        on ERuneFloatEnvironmentError do
          Refused := True
      end;
      ReadRegs(B);
      Check(Refused and Same(A, B), 'Out-of-order restore changed state');
      T := TCheckThread.Create(True);
      try
        T.ForeignToken := @Inner;
        T.Start;
        T.WaitFor;
        Check((T.FatalException = nil) and T.Ok, 'Foreign thread changed state');
      finally
        T.Free
      end;
    finally
      LeaveRuneFpcFloatEnvironment(Inner)
    end;
    Refused := False;
    ReadRegs(A);
    try
      LeaveRuneFpcFloatEnvironment(Inner)
    except
      on ERuneFloatEnvironmentError do
        Refused := True
    end;
    ReadRegs(B);
    Check(Refused and Same(A, B), 'Duplicate restore changed state');
  finally
    LeaveRuneFpcFloatEnvironment(Outer)
  end;
end;

procedure Run;
var
  Original: TRuneFpcFloatEnvironment;
  Before, AfterFp: TRegs;
begin
  ReadRegs(Before);
  Original := EnterRuneFpcFloatEnvironment;
  try
    Scenario(False);
    Scenario(True);
    Ownership
  finally
    LeaveRuneFpcFloatEnvironment(Original);
    ReadRegs(AfterFp)
  end;
  Check(Same(Before, AfterFp), 'Process entry FP environment changed');
end;

begin
  try
    Run;
    WriteLn('PASS full FPC fenv: x87+SSE, sticky flags, mixed rounding, traps, nested/error/thread ownership');
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end;

end.
