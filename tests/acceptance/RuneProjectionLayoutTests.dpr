// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionLayoutTests;
{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses {$IFDEF FPC}SysUtils, {$ELSE}System.SysUtils, {$ENDIF} RuneErrors, RuneProjection;

var
  Assertions: Integer;

procedure Need(Ok: Boolean; const Why: UnicodeString);
begin
  Inc(Assertions);
  if not Ok then
    raise ERuneSerializationError.Create('assert: ' + Why)
end;

function Fixture: UnicodeString;
var
  D: TRuneProjectionDocument;
  R, P, I, N, J: Integer;
  A: TRuneProjectionAlign;
  E: TRuneProjectionAnchors;
  X, Y: Integer;
  S, U: UnicodeString;
const
  Ids: array [TRuneProjectionAlign] of UnicodeString = ('Free', 'Header', 'Footer', 'LeftPane', 'RightPane', 'Body');
begin
  D := TRuneProjectionDocument.Create;
  try
    R := D.AddNode(-1, rpkForm, 'Form', 0, 0, 512, 320);
    D.EnableResponsiveLayout;
    D.EnableResponsiveLayout; {valid even with an existing root}
    D.SetPadding(R, RuneProjectionInsets(8, 6, 4, 2));
    P := -1;
    for A := rpaNone to rpaClient do
    begin
      if A = rpaNone then
        Continue;
      if A = rpaClient then
        I := D.AddNode(R, rpkPanel, Ids[A], 87, 32, 342, 255)
      else
        I := D.AddNode(R, rpkLabel, Ids[A], 8, 6, 48, 22);
      D.SetNodeLayout(I, A, RuneProjectionDockAnchors(A));
      if A = rpaTop then
        D.SetMargins(I, RuneProjectionInsets(2, 1.5, 3, 2));
      if A = rpaClient then
      begin
        P := I;
        D.SetPadding(P, RuneProjectionInsets(4, 4, 4, 4));
      end;
    end;
    Need(P > 0, 'client panel');
    N := 0;
    for Y := 1 to 3 do
      for X := 1 to 3 do
      begin
        E := [];
        if (X and 1) <> 0 then
          Include(E, rpaLeftEdge);
        if (X and 2) <> 0 then
          Include(E, rpaRightEdge);
        if (Y and 1) <> 0 then
          Include(E, rpaTopEdge);
        if (Y and 2) <> 0 then
          Include(E, rpaBottomEdge);
        Inc(N);
        I := D.AddNode(P, rpkButton, 'Button' + UnicodeString(IntToStr(N)), X * 36, Y * 25, 32, 20);
        D.SetNodeLayout(I, rpaNone, E);
        D.SetCaption(I, 'Press ' + UnicodeString(IntToStr(N)));
      end;
    I := D.AddNode(P, rpkPanel, 'HiddenLeft', 4, 4, 20, 70, False);
    D.SetNodeLayout(I, rpaLeft, RuneProjectionDockAnchors(rpaLeft));
    D.SetMargins(I, RuneProjectionInsets(1, 2, 3, 4));
    D.SetMargins(I, RuneProjectionInsets(0, 0, 0, 0));
    D.SetPadding(I, RuneProjectionInsets(1, 2, 3, 4));
    D.SetPadding(I, RuneProjectionInsets(0, 0, 0, 0));
    J := D.FindWireId('Button8');
    Need(J >= 0, 'indices stable');
    U := 'Title ' + WideChar($D83D) + WideChar($DE42);
    D.SetCaption(J, U);
    S := D.ToJson;
    Need(D.ToJson = S, 'repeat projection stable');
    Result := S
  finally
    D.Free
  end
end;

function BadD(Bits: UInt64): Double;
begin
  Move(Bits, Result, 8)
end;

procedure Invalid(N: Integer; const Expected: UnicodeString);
var
  D: TRuneProjectionDocument;
  R, C, P: Integer;
  B: Boolean;
  Bad: TRuneProjectionAlign;
  Raw: Cardinal;
begin
  D := TRuneProjectionDocument.Create;
  try
    if N <> 1 then
      D.EnableResponsiveLayout;
    R := D.AddNode(-1, rpkForm, 'Root', 0, 0, 64, 64);
    C := D.AddNode(R, rpkButton, 'Button', 4, 4, 20, 14);
    if N <> 1 then
      D.SetNodeLayout(C, rpaNone, [rpaLeftEdge, rpaTopEdge]);
    B := False;
    try
      case N of
        1:
          D.SetNodeLayout(C, rpaNone, [rpaLeftEdge, rpaTopEdge]);
        2:
          D.SetNodeLayout(R, rpaNone, [rpaLeftEdge, rpaTopEdge]);
        3:
          D.SetPadding(C, RuneProjectionInsets(0, 1, 0, 0));
        4:
          D.SetMargins(R, RuneProjectionInsets(0, 0, 0, 1));
        5:
          begin
            D.AddNode(R, rpkLabel, 'Omitted', 0, 0, 1, 1);
            D.ToJson
          end;
        6:
          D.SetNodeLayout(C, rpaNone, [rpaLeftEdge]);
        7:
          D.SetNodeLayout(C, rpaNone, [rpaTopEdge]);
        8:
          D.SetNodeLayout(C, rpaRight, [rpaLeftEdge, rpaBottomEdge]);
        9:
          D.SetPadding(R, RuneProjectionInsets(-1, 1, 2, 3));
        10:
          D.SetMargins(C, RuneProjectionInsets(0, BadD(UInt64($7FF00000) shl 32), 0, 0));
        11:
          D.SetPadding(R, RuneProjectionInsets(0, 0, BadD(UInt64($7FF80000) shl 32), 0));
        12:
          D.SetMargins(C, RuneProjectionInsets(0, 0, 0, 1048577));
        13:
          begin
            P := D.AddNode(R, rpkPanel, 'Empty', 1, 1, 0, 10);
            D.SetNodeLayout(P, rpaNone, [rpaLeftEdge, rpaTopEdge]);
            C := D.AddNode(P, rpkLabel, 'Inside', 0, 0, 1, 1);
            D.SetNodeLayout(C, rpaNone, [rpaLeftEdge, rpaTopEdge]);
            D.ToJson
          end;
        14:
          begin
            D.SetMargins(C, RuneProjectionInsets(1, 0, 0, 0));
            D.ToJson
          end;
        15:
          begin
            Raw := 254;
            Move(Raw, Bad, SizeOf(Bad));
            D.SetNodeLayout(C, Bad, [rpaLeftEdge, rpaTopEdge])
          end;
        16:
          begin
            D.Reject('unsupported-constraints', 'Root/Button', 'TButton', 'Constraints.MinWidth', 'No responsive equivalent');
            D.ToJson
          end;
      end
    except
      on ERuneSerializationError do
        B := True
    end;
    Need(B, 'expected rejection ' + UnicodeString(IntToStr(N)));
    Need(D.DiagnosticCount > 0, 'no structured diagnostic ' + Expected);
    Need(D.Diagnostics[0].Code = Expected, 'unexpected error ' + D.Diagnostics[0].Code + ' versus ' + Expected);
    B := False;
    try
      D.ToJson
    except
      on ERuneSerializationError do
        B := True
    end;
    Need(B, 'invalid state published');
  finally
    D.Free
  end
end;

procedure ReferenceCutoff;
var
  I, R, P, N: Integer;
  D: TRuneProjectionDocument;
  Bits: UInt64;
  V: Double;
  Failed: Boolean;
  J: UnicodeString;
begin
  for I := 0 to 3 do
  begin
    Bits := UInt64($38100000) shl 32;
    case I of
      0:
        V := 1e-300; // Positive normal binary64, zero in binary32.
      1:
        V := BadD(Bits - 1); // Conservatively below the normal binary32 lower bound.
      2:
        V := BadD(Bits); // First normal binary32 is accepted.
    else
      V := BadD(UInt64($38000000) shl 32)
    end; // Positive binary32 subnormal: unsuitable as parent baseline.
    D := TRuneProjectionDocument.Create;
    try
      if I = 3 then
      begin
        R := D.AddNode(-1, rpkForm, 'Top', 0, 0, 8, 8);
        P := D.AddNode(R, rpkPanel, 'Nested', 0, 0, 4, V);
        N := D.AddNode(P, rpkButton, 'Child', 0, 0, 1, 1)
      end
      else
      begin
        D.AddNode(-1, rpkForm, 'Top', 0, 0, V, 4);
        P := -1;
        N := -1
      end;
      J := D.ToJson;
      Need(Length(J) > 0, 'fixed snapshots preserve prior extent contract');
      D.EnableResponsiveLayout;
      if P >= 0 then
      begin
        D.SetNodeLayout(P, rpaClient, RuneProjectionDockAnchors(rpaClient));
        D.SetNodeLayout(N, rpaNone, RuneProjectionDockAnchors(rpaNone))
      end;
      Failed := False;
      try
        J := D.ToJson
      except
        on ERuneSerializationError do
          Failed := True
      end;
      Need(Failed = (I <> 2), 'binary32 responsive reference threshold');
      if Failed then
        Need((D.DiagnosticCount = 1) and (D.Diagnostics[0].Code = 'responsive-reference'), 'typed tiny-reference diagnostic')
      else
        Need(Pos('"fmx_layout":true', J) > 0, 'normal binary32 reference emits responsive marker');
    finally
      D.Free
    end
  end
end;

procedure ZeroAndSize;
var
  D: TRuneProjectionDocument;
  R, N, L: Integer;
  S, Caption: UnicodeString;
  Failed: Boolean;
begin
  D := TRuneProjectionDocument.Create;
  try
    D.AddNode(-1, rpkForm, 'Zero', 0, 0, 100, 0);
    D.EnableResponsiveLayout;
    Failed := False;
    try
      S := D.ToJson
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed and (D.Diagnostics[0].Code = 'responsive-reference'), 'zero root');
  finally
    D.Free
  end;
  D := TRuneProjectionDocument.Create;
  try
    R := D.AddNode(-1, rpkForm, 'Form', 0, 0, 100, 100);
    N := D.AddNode(R, rpkLabel, 'Label', 0, 0, 20, 20);
    S := D.ToJson;
    L := RuneProjectionMaxBytes - Length(S) - 16;
    SetLength(Caption, L);
    for R := 1 to L do
      Caption[R] := 'x';
    D.SetCaption(N, Caption);
    S := D.ToJson;
    Need(Length(S) = RuneProjectionMaxBytes - 16, 'near-limit static payload');
    S := '';
    D.EnableResponsiveLayout;
    D.SetNodeLayout(N, rpaNone, [rpaLeftEdge, rpaTopEdge]);
    Failed := False;
    try
      S := D.ToJson
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed and (D.Diagnostics[0].Code = 'byte-limit'), 'responsive metadata counts against global wire limit');
  finally
    D.Free
  end
end;

begin
  try
    if (ParamCount = 1) and (ParamStr(1) = '--fixture') then
    begin
      WriteLn(Fixture);
      Halt(0)
    end;
    Need(RuneProjectionDockAnchors(rpaNone) = [rpaLeftEdge, rpaTopEdge], 'free defaults');
    Need(RuneProjectionDockAnchors(rpaTop) = [rpaLeftEdge, rpaTopEdge, rpaRightEdge], 'top dock');
    Need(RuneProjectionDockAnchors(rpaBottom) = [rpaLeftEdge, rpaBottomEdge, rpaRightEdge], 'bottom dock');
    Need(RuneProjectionDockAnchors(rpaLeft) = [rpaLeftEdge, rpaTopEdge, rpaBottomEdge], 'left dock');
    Need(RuneProjectionDockAnchors(rpaRight) = [rpaRightEdge, rpaTopEdge, rpaBottomEdge], 'right dock');
    Need(RuneProjectionDockAnchors(rpaClient) = [rpaLeftEdge, rpaTopEdge, rpaRightEdge, rpaBottomEdge], 'client dock');
    Fixture;
    Invalid(1, 'responsive-disabled');
    Invalid(2, 'root-docking');
    Invalid(3, 'leaf-padding');
    Invalid(4, 'root-margin');
    Invalid(5, 'missing-layout');
    Invalid(6, 'unsupported-anchors');
    Invalid(7, 'unsupported-anchors');
    Invalid(8, 'dock-anchors');
    Invalid(9, 'invalid-insets');
    Invalid(10, 'invalid-insets');
    Invalid(11, 'invalid-insets');
    Invalid(12, 'invalid-insets');
    Invalid(13, 'responsive-reference');
    Invalid(14, 'undocked-margin');
    Invalid(15, 'unsupported-align');
    Invalid(16, 'unsupported-constraints');
    ReferenceCutoff;
    ZeroAndSize;
    WriteLn('PASS responsive projection assertions=', Assertions);
  except
    on X: Exception do
    begin
      WriteLn(X.ClassName, ': ', X.Message);
      Halt(1)
    end
  end

end.
