// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
{ Functional controller writes: compare genuine CPU-rendered PNGs of the same tree.
  Each step varies exactly one control. The ordinary event sink stays connected. }
procedure ExerciseOwnerValueWrites;
const
  ValueTree = '{"kind":"form","name":"Root","w":220,"h":110,"children":[' + '{"kind":"progress","name":"Completion","x":7,"y":7,"w":180,"h":14},' +
    '{"kind":"checkbox","name":"Pinned","x":7,"y":35,"w":150,"h":25,"text":"Pinned"},' + '{"kind":"button","name":"Action","x":7,"y":68,"w":120,"h":28,"text":"Test"}]}';
var
  Doc: TRuneHostController;
  Sink: TProbe;
  Stamp: TGUID;
  FileName: string;
  Base, Progress, Checked: TBytes;
  Guard: Boolean;
  Bits: Cardinal;
  Nonfinite: Single;
  function Snapshot: TBytes;
  var
    F: TFileStream;
  begin
    Result := nil;
    Doc.RenderHeadlessPng(FileName, 220, 110);
    F := TFileStream.Create({$IFDEF FPC}UTF8Encode(FileName){$ELSE}FileName{$ENDIF}, fmOpenRead or fmShareDenyNone);
    try
      Need((F.Size > 8) and (F.Size < 1024 * 1024), 'bounded PNG rendered by the actual host');
      SetLength(Result, Integer(F.Size));
      F.ReadBuffer(Result[0], Length(Result));
    finally
      F.Free; {$IFDEF FPC}SysUtils{$ELSE}System.SysUtils{$ENDIF}.DeleteFile(FileName)
    end;
  end;
  function Same(const A, B: TBytes): Boolean;
  begin
    Result := (Length(A) = Length(B)) and (Length(A) > 0) and CompareMem(@A[0], @B[0], Length(A))
  end;

begin
  if CreateGUID(Stamp) <> 0 then
    raise Exception.Create('Cannot allocate a unique test output name');
  FileName := 'rune-controller-values-' + string(GUIDToString(Stamp)) + '.png';
  Doc := TRuneHostController.Create(nil);
  Sink := TProbe.Create(nil);
  try
    Guard := False;
    try
      Doc.SetChecked('Pinned', True)
    except
      on ERuneBridgeInputError do
        Guard := True
    end;
    Need(Guard, 'SetChecked cannot bypass RequireTree');
    Doc.LoadTree(ValueTree);
    Doc.OnControlEvent := Sink.Miss;
    Base := Snapshot;
    Doc.SetValue('Completion', 0.5);
    Progress := Snapshot;
    Need(not Same(Base, Progress), 'SetValue changes the rendered progress fill');
    Doc.SetValue('Completion', 0);
    Need(Same(Base, Snapshot), 'zero progress restores the exact rendered frame');
    Doc.SetChecked('Pinned', True);
    Checked := Snapshot;
    Need(not Same(Base, Checked), 'SetChecked changes the rendered checkbox state');
    Doc.SetChecked('Pinned', True);
    Need(Same(Checked, Snapshot), 'repeated SetChecked is idempotent');
    Doc.SetChecked('Pinned', False);
    Need(Same(Base, Snapshot), 'unchecked restores the exact original frame');
    Guard := False;
    try
      Doc.SetValue('Pinned', 0.5)
    except
      on E: ERuneBridgeInputError do
        Guard := E.Status = RUNE_BAD_RANGE
    end;
    Need(Guard, 'native checkbox range is exactly zero or one');
    Guard := False;
    try
      Doc.SetValue('Completion', 1.25)
    except
      on E: ERuneBridgeInputError do
        Guard := E.Status = RUNE_BAD_RANGE
    end;
    Need(Guard, 'normalized progress >1 rejected without clamping');
    Guard := False;
    try
      Doc.SetValue('Completion', -0.1)
    except
      on E: ERuneBridgeInputError do
        Guard := E.Status = RUNE_BAD_RANGE
    end;
    Need(Guard, 'negative normalized progress rejected');
    Bits := $7FC00000;
    Move(Bits, Nonfinite, SizeOf(Nonfinite));
    Guard := False;
    try
      Doc.SetValue('Completion', Nonfinite)
    except
      on E: ERuneBridgeInputError do
        Guard := E.Status = RUNE_BAD_RANGE
    end;
    Need(Guard, 'normalized progress rejects NaN');
    Bits := $7F800000;
    Move(Bits, Nonfinite, SizeOf(Nonfinite));
    Guard := False;
    try
      Doc.SetValue('Completion', Nonfinite)
    except
      on E: ERuneBridgeInputError do
        Guard := E.Status = RUNE_BAD_RANGE
    end;
    Need(Guard, 'normalized progress rejects infinity');
    Guard := False;
    try
      Doc.SetChecked('Action', False)
    except
      on E: ERuneBridgeInputError do
        Guard := E.Status = RUNE_BAD_TARGET
    end;
    Need(Guard, 'native non-value target returns its normal status');
    Guard := False;
    try
      Doc.SetValue('', 0)
    except
      on ERuneProtocolError do
        Guard := True
    end;
    Need(Guard and (Sink.Fallbacks = 0), 'reject empty identifier; all owner state writes and rejections emit no user event');
    Doc.Press('Action');
    Need((Sink.Fallbacks = 1) and (Sink.Last.ControlId = 'Action'), 'ordinary user-action route was live during the no-echo check');
  finally
    Sink.Free;
    Doc.Free;
    if FileExists(FileName) then {$IFDEF FPC}SysUtils{$ELSE}System.SysUtils{$ENDIF}.DeleteFile(FileName)
  end;
end;
