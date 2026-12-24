// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program ProjectionFloatScope;

{$mode objfpc}{$H+}

uses cthreads, SysUtils, RuneFpcFloatEnv;

// Standard Linux x86-64 fenv calls, not compiler-private register or stack access.
// Match the public example's outer full scope and check both entry and restoration.
const
  FE_ALL_EXCEPT = $3d;
  FE_INEXACT = $20;
  FE_DOWNWARD = $400;
  FE_TONEAREST = 0;
function feclearexcept(Mask: LongInt): LongInt; cdecl; external 'm';
function feraiseexcept(Mask: LongInt): LongInt; cdecl; external 'm';
function fetestexcept(Mask: LongInt): LongInt; cdecl; external 'm';
function fegetround: LongInt; cdecl; external 'm';
function fesetround(Mode: LongInt): LongInt; cdecl; external 'm';

procedure Need(Condition: Boolean; const Description: string);
begin
  if not Condition then
    raise Exception.Create(Description)
end;

var
  Outer, NativeContext: TRuneFpcFloatEnvironment;
  BeforeRound, BeforeFlags, InnerRound, InnerFlags, AfterRound, AfterFlags: LongInt;

begin
  try
    Outer := EnterRuneFpcFloatEnvironment;
    try
      Need(feclearexcept(FE_ALL_EXCEPT) = 0, 'clear flags');
      Need(fesetround(FE_DOWNWARD) = 0, 'set rounding');
      Need(feraiseexcept(FE_INEXACT) = 0, 'raise expected flag');
      BeforeRound := fegetround;
      BeforeFlags := fetestexcept(FE_ALL_EXCEPT);
      NativeContext := EnterRuneFpcFloatEnvironment;
      try
        InnerRound := fegetround;
        InnerFlags := fetestexcept(FE_ALL_EXCEPT)
      finally
        LeaveRuneFpcFloatEnvironment(NativeContext)
      end;
      AfterRound := fegetround;
      AfterFlags := fetestexcept(FE_ALL_EXCEPT);
      Need((BeforeRound = FE_DOWNWARD) and (InnerRound = FE_TONEAREST) and (AfterRound = BeforeRound), 'rounding not preserved');
      Need((BeforeFlags = FE_INEXACT) and (InnerFlags = 0) and (AfterFlags = BeforeFlags), 'sticky exception flags not preserved');
    finally
      LeaveRuneFpcFloatEnvironment(Outer)
    end;
    WriteLn('PASS public FPC environment: rounding ', BeforeRound, '/', InnerRound, '/', AfterRound, '; flags ', BeforeFlags, '/', InnerFlags, '/', AfterFlags)
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.Message);
      ExitCode := 1
    end
  end

end.
