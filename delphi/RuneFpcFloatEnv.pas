// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneFpcFloatEnv;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}

uses RuneErrors;

type
  /// <summary>Opaque snapshot of the calling Linux x86-64 thread's x87 environment and complete MXCSR.</summary>
  /// <remarks>Pair each entry with exactly one leave on that thread, in LIFO order. Do not copy or overwrite a live snapshot.</remarks>
  TRuneFpcFloatEnvironment = record
  private
    FRegisters: array [0 .. 3] of UInt64;
    FToken, FParent: Int64;
  end;

  /// <summary>An FPC native float environment was restored twice, out of order or on the wrong thread.</summary>
  ERuneFloatEnvironmentError = class(ERuneError);

  /// <summary>Enter nontrapping, round-to-nearest native code while retaining the caller's original x87 and SSE state.</summary>
  /// <remarks>The saved state includes sticky exception flags, individual masks and rounding, plus SSE DAZ/FTZ. Only the calling thread changes.</remarks>
function EnterRuneFpcFloatEnvironment: TRuneFpcFloatEnvironment;

/// <summary>Restore exactly the saved calling-thread environment without merging native sticky flags.</summary>
/// <remarks>Use in a finally after destroying the host. A wrong thread or unmatched scope raises ERuneFloatEnvironmentError before any hardware state changes.</remarks>
procedure LeaveRuneFpcFloatEnvironment(var Saved: TRuneFpcFloatEnvironment);
{$ENDIF}

implementation

{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}

var
  // Only tickets are shared; a token is never reused when a thread exits.
  NextToken: Int64;
  threadvar ActiveToken: Int64;

const
  StdX87: Word = $037F;
  StdMxcsr: Cardinal = $1F80;

{$PUSH}{$ASMMODE INTEL}

  // SysV x86-64 cdecl: RDI = snapshot, RSI and RDX point to native defaults.
  // The 28-byte nonwaiting x87 image (CW, SW, tag and metadata) is followed by
  // 4 bytes of SSE MXCSR. No x87 data register, XMM value or stack is modified.
procedure SaveAndMaskFp(State, X87Defaults, SseDefaults: Pointer); cdecl; assembler;
nostackframe;
asm
  stmxcsr [rdi+28]
  fnstenv [rdi]
  fnclex
  fldcw [rsi]
  ldmxcsr [rdx]
end;

procedure RestoreFp(State: Pointer); cdecl; assembler;
nostackframe;
asm
  fldenv [rdi]
  ldmxcsr [rdi+28]
end;
{$POP}

function EnterRuneFpcFloatEnvironment: TRuneFpcFloatEnvironment;
begin
  Result.FToken := InterlockedIncrement64(NextToken);
  if Result.FToken <= 0 then
    raise ERuneFloatEnvironmentError.Create('FPC float scope sequence exhausted');
  Result.FParent := ActiveToken;
  SaveAndMaskFp(@Result.FRegisters[0], @StdX87, @StdMxcsr);
  ActiveToken := Result.FToken;
end;

procedure LeaveRuneFpcFloatEnvironment(var Saved: TRuneFpcFloatEnvironment);
begin
  if (Saved.FToken <= 0) or (Saved.FToken <> ActiveToken) then
    raise ERuneFloatEnvironmentError.Create('FPC float scope must be left once, on its owner thread, in LIFO order');
  ActiveToken := Saved.FParent;
  Saved.FToken := 0;
  RestoreFp(@Saved.FRegisters[0]);
end;
{$ENDIF}

end.
