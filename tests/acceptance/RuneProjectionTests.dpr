// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneProjectionTests;
{$IFDEF FPC}{$mode delphiunicode}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$B-}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses {$IFDEF FPC}SysUtils, {$ELSE}System.SysUtils, {$ENDIF} RuneProjection, RuneErrors;

var
  Assertions: Integer;

procedure Need(B: Boolean; const Msg: UnicodeString);
begin
  Inc(Assertions);
  if not B then
    raise ERuneSerializationError.Create('assert: ' + Msg)
end;

function Fixture: UnicodeString;
var
  D: TRuneProjectionDocument;
  R, P, Q, L, B, E, C, I: Integer;
  S, H: UnicodeString;
  Info: TRuneProjectionSource;
begin
  D := TRuneProjectionDocument.Create;
  try
    R := D.AddNode(-1, rpkForm, 'Doc', 0, 0, 400, 264);
    P := D.AddNode(R, rpkPanel, 'FrameA', 0, 0, 180, 100);
    Q := D.AddNode(R, rpkPanel, 'FrameB', 180, 0, 180, 100, False, True);
    H := WideChar($D83D) + WideChar($DE42);
    S := 'quote " slash \ line' + #10 + #9 + WideChar($03B1) + H;
    L := D.AddNode(P, rpkLabel, RuneProjectionId('FrameA', 'Status', ''), 2.5, 3.25, 150, 24);
    D.SetCaption(L, S);
    B := D.AddNode(P, rpkButton, RuneProjectionId('FrameA', 'Apply', ''), 0, 33, 76, 22);
    D.SetCaption(B, 'Apply & save');
    E := D.AddNode(P, rpkEdit, 'Title', 0, 61, 142, 24, True, False);
    D.SetEdit(E, 'A' + H, 'input', True, 3);
    C := D.AddNode(Q, rpkCheckBox, 'Done', -5, 20, 90, 24);
    D.SetCaption(C, 'Ready');
    D.SetChecked(C, True);
    I := D.AddNode(Q, rpkButton, RuneProjectionId('FrameB', 'Apply', ''), 4, 48, 60, 22);
    D.SetCaption(I, 'Second');
    I := D.AddNode(Q, rpkLabel, RuneProjectionId('FrameB', WideChar($042F), 'irrelevant'), 1, 84, 60, 14);
    D.SetSource(I, WideChar($042F), 'Doc/' + WideChar($042F));
    Info := D.SourceInfo(I);
    Need((Info.WireId = 'FrameB/%D0%AF') and (Info.SourceName = WideChar($042F)) and (Info.SourcePath = 'Doc/' + WideChar($042F)), 'source ID/name/path');
    Need((D.FindWireId('FrameA/Apply') = B) and (D.FindWireId('frameA/Apply') = -1), 'only exact wire spelling maps events');
    Need(D.FindWireId('FrameB/Apply') <> B, 'different frame scopes');
    Result := D.ToJson;
    Need(Pos('2.5', Result) > 0, 'invariant decimal');
    Need(Pos('\u03B1\uD83D\uDE42', Result) > 0, 'Unicode retained');
    Need(Pos('\u000A\u0009', Result) > 0, 'newline and tab escaped');
    Need(Pos('Doc/', Result) = 0, 'private source paths omitted');
  finally
    D.Free
  end
end;

function BadDouble(Bits: UInt64): Double;
begin
  Move(Bits, Result, 8)
end;

procedure InvalidCase(CaseNo: Integer; const Code: UnicodeString);
var
  D: TRuneProjectionDocument;
  R, C, I, J: Integer;
  Failed: Boolean;
  S: UnicodeString;
  Di: TRuneProjectionDiagnostic;
begin
  D := TRuneProjectionDocument.Create;
  try
    Failed := False;
    try
      if CaseNo <> 1 then
        R := D.AddNode(-1, rpkForm, 'Main', 0, 0, 100, 40)
      else
        R := -1;
      case CaseNo of
        1:
          D.ToJson;
        2:
          begin
            D.AddNode(R, rpkLabel, 'LabelA', 0, 0, 20, 20);
            D.AddNode(R, rpkButton, 'labela', 0, 0, 20, 20)
          end;
        3:
          D.AddNode(R, rpkLabel, 'NaN', BadDouble(UInt64($7FF80000) shl 32), 0, 20, 20);
        4:
          D.AddNode(R, rpkLabel, 'Inf', 0, 0, BadDouble(UInt64($7FF00000) shl 32), 20);
        5:
          D.AddNode(R, rpkLabel, 'TooFar', 1048577, 0, 20, 20);
        6:
          D.AddNode(R, rpkPanel, 'Negative', 0, 0, -1, 20);
        7:
          begin
            C := R;
            for I := 2 to RuneProjectionMaxDepth + 1 do
              C := D.AddNode(C, rpkPanel, 'N' + UnicodeString(IntToStr(I)), 0, 0, 1, 1)
          end;
        8:
          begin
            for I := 2 to RuneProjectionMaxNodes + 1 do
              D.AddNode(R, rpkLabel, 'N' + UnicodeString(IntToStr(I)), 0, 0, 1, 1)
          end;
        9:
          begin
            C := D.AddNode(R, rpkEdit, 'E', 0, 0, 1, 1);
            D.SetEdit(C, WideChar($D800), '', False, 0)
          end;
        10:
          begin
            C := D.AddNode(R, rpkLabel, 'L', 0, 0, 1, 1);
            D.SetCaption(C, 'a' + #0 + 'b')
          end;
        11:
          begin
            C := D.AddNode(R, rpkEdit, 'E', 0, 0, 1, 1);
            D.SetEdit(C, '', '', False, High(Cardinal))
          end;
        12:
          begin
            C := D.AddNode(R, rpkEdit, 'E', 0, 0, 1, 1);
            D.SetEdit(C, ('A' + WideChar($D83D) + WideChar($DE42)), '', False, 2)
          end;
        13:
          begin
            C := D.AddNode(R, rpkLabel, 'L', 0, 0, 1, 1);
            D.AddNode(C, rpkButton, 'B', 0, 0, 1, 1)
          end;
        14:
          begin
            C := D.AddNode(R, rpkButton, 'B', 0, 0, 1, 1);
            D.SetChecked(C, True)
          end;
        15:
          begin
            D.Reject('password-edit', 'Panel/Edit', 'TEdit', 'PasswordChar', 'Protected edit was not read');
            D.ToJson
          end;
        16:
          begin
            C := D.AddNode(R, rpkLabel, 'L', 0, 0, 1, 1);
            SetLength(S, RuneProjectionMaxBytes - 10);
            for J := 1 to Length(S) do
              S[J] := 'A';
            D.SetCaption(C, S);
            D.ToJson
          end;
        17:
          D.AddNode(999, rpkEdit, 'Orphan', 0, 0, 1, 1);
        18:
          D.AddNode(R, rpkButton, 'Bad/@/id', 0, 0, 1, 1);
        19:
          D.AddNode(R, rpkButton, 'Bad/%C0%80', 0, 0, 1, 1);
        20:
          begin
            C := D.AddNode(R, rpkEdit, 'E', 0, 0, 1, 1);
            D.SetEdit(C, 'a' + #10 + 'b', '', False, 0)
          end;
        21:
          begin
            C := D.AddNode(R, rpkEdit, 'E', 0, 0, 1, 1);
            D.SetEdit(C, 'a' + #13 + 'b', '', False, 0)
          end;
        22:
          begin
            C := D.AddNode(R, rpkEdit, 'E', 0, 0, 1, 1);
            D.SetEdit(C, 'a', 'one' + #13#10 + 'two', False, 0)
          end;
        23:
          D.SetTrackPointer(R, True);
      end;
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed, 'invalid case accepted ' + UnicodeString(IntToStr(CaseNo)));
    Need(D.DiagnosticCount > 0, 'missing diagnostic ' + Code);
    Di := D.Diagnostics[0];
    Need(Di.Code = Code, 'code ' + Di.Code + ' expected ' + Code);
    if CaseNo = 15 then
      Need((Di.SourceClass = 'TEdit') and (Di.PropertyName = 'PasswordChar') and (Di.Path = 'Panel/Edit'), 'semantic diagnostic details');
    Failed := False;
    try
      D.ToJson
    except
      on ERuneSerializationError do
        Failed := True
    end;
    Need(Failed, 'invalid document should never publish');
  finally
    D.Free
  end
end;

procedure TestPointer;
var
  D: TRuneProjectionDocument;
  R, C: Integer;
  Plain: UnicodeString;
begin
  D := TRuneProjectionDocument.Create;
  try
    R := D.AddNode(-1, rpkForm, 'Root', 0, 0, 320, 200);
    C := D.AddNode(R, rpkLabel, 'Leaf', 0, 0, 80, 20);
    Plain := D.ToJson;
    D.SetTrackPointer(C, True);
    Need(Pos('"track_pointer":true', D.ToJson) > 0, 'opted-in leaf tracking was omitted');
    D.SetTrackPointer(C, False);
    Need(D.ToJson = Plain, 'cleared tracking did not restore exact old JSON');
    Need(RuneProjectionEmptyNotifyPayload(' {} ') and RuneProjectionEmptyNotifyPayload(#9'{ '#10'}'#13), 'valid empty notify');
    Need(not RuneProjectionEmptyNotifyPayload('{}{}') and not RuneProjectionEmptyNotifyPayload('{"x":0}') and not RuneProjectionEmptyNotifyPayload(WideChar($0120) + '{}') and
      not RuneProjectionEmptyNotifyPayload('{}' + #0), 'malformed notify');
  finally
    D.Free
  end
end;

procedure TestId;
var
  H: UnicodeString;
  B: Boolean;
begin
  Need(RuneProjectionId('', 'Go', '/a/b') = 'Go', 'name unaffected by structural path');
  Need(RuneProjectionId('A/B', '', '/0/2') = 'A/B/@%2F0%2F2', 'anonymous path escaped');
  Need(RuneProjectionId('', 'A/B', '') = 'A%2FB', 'literal slash not scope');
  Need(RuneProjectionId('', '@1', '') = '%401', 'explicit and anonymous cannot collide');
  Need(RuneProjectionId('', '%41', '') = '%2541', 'literal percent not escape');
  H := WideChar($D83D) + WideChar($DE42);
  Need(RuneProjectionId('', H, '') = '%F0%9F%99%82', 'astral name reversible');
  B := False;
  try
    RuneProjectionId('', WideChar($D800), '')
  except
    on ERuneSerializationError do
      B := True
  end;
  Need(B, 'invalid name');
  B := False;
  try
    RuneProjectionId('A//B', 'C', '')
  except
    on ERuneSerializationError do
      B := True
  end;
  Need(B, 'invalid scope');
end;

begin
  try
    if (ParamCount = 1) and (ParamStr(1) = '--fixture') then
    begin
      WriteLn(Fixture);
      Halt(0)
    end;
    TestId;
    TestPointer;
    Fixture;
    InvalidCase(1, 'empty-tree');
    InvalidCase(2, 'duplicate-id');
    InvalidCase(3, 'invalid-geometry');
    InvalidCase(4, 'invalid-geometry');
    InvalidCase(5, 'invalid-geometry');
    InvalidCase(6, 'invalid-geometry');
    InvalidCase(7, 'depth-limit');
    InvalidCase(8, 'node-limit');
    InvalidCase(9, 'invalid-text');
    InvalidCase(10, 'invalid-text');
    InvalidCase(11, 'invalid-limit');
    InvalidCase(12, 'invalid-limit');
    InvalidCase(13, 'leaf-parent');
    InvalidCase(14, 'invalid-property');
    InvalidCase(15, 'password-edit');
    InvalidCase(16, 'byte-limit');
    InvalidCase(17, 'invalid-parent');
    InvalidCase(18, 'invalid-id');
    InvalidCase(19, 'invalid-id');
    InvalidCase(20, 'multiline-edit');
    InvalidCase(21, 'multiline-edit');
    InvalidCase(22, 'multiline-edit');
    InvalidCase(23, 'invalid-property');
    WriteLn('PASS projection assertions=', Assertions);
  except
    on X: Exception do
    begin
      WriteLn(X.ClassName, ': ', X.Message);
      Halt(1)
    end
  end

end.
