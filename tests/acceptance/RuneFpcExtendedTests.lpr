// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneFpcExtendedTests;

{$mode delphiunicode}
{$codepage utf8}

uses
  cthreads, cwstring, SysUtils, Classes, Math, RuneBridge, RuneErrors;

const
  Scene: UTF8String =
    '{"name":"Root","kind":"form","w":180,"h":96,"children":[' +
    '{"name":"Switch","kind":"input","x":16,"y":16,"w":100,"h":34,' +
    '"input":{"type":"switch","checked":false}}]}';

procedure Require(OK: Boolean; const Detail: string);
begin
  if not OK then
    raise ERuneError.Create('FPC extended ABI test: ' + Detail);
end;

function ReadFile(const Name: string): TBytes;
var
  Stream: TFileStream;
begin
  Result := nil;
  Stream := TFileStream.Create(UTF8Encode(Name), fmOpenRead or fmShareDenyWrite);
  try
    Require((Stream.Size > 32) and (Stream.Size < 262144), 'invalid PNG size');
    SetLength(Result, Stream.Size);
    Stream.ReadBuffer(Result[0], Length(Result));
    Require((Result[0] = $89) and (Result[1] = Ord('P')) and
      (Result[2] = Ord('N')) and (Result[3] = Ord('G')), 'invalid PNG signature');
  finally
    Stream.Free;
  end;
end;

function EqualBytes(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and CompareMem(@A[0], @B[0], Length(A));
end;

function Preview(Host: PRuneHost; const Name: UTF8String; Width: Cardinal = 180;
  Height: Cardinal = 96): TBytes;
begin
  CheckRune('extended PNG', rune_bridge_render_headless_png(
    Host, Width, Height, PAnsiChar(Name)));
  Result := ReadFile(string(Name));
end;

// A real Pascal consumer of the same stable C export used by FMX: render, compare
// and set while a tab is hidden, then check stale & read-only rejection pixel-for-pixel.
procedure TestTabAndGrid(Host: PRuneHost);
const
  TabGrid: UTF8String =
    '{"kind":"form","name":"Root","w":288,"h":190,"children":[{"kind":"tabs","name":"Tabs",' +
    '"w":288,"h":190,"data_nav":{"active":"grid","tab_header":{"position":"top","height":32},' +
    '"entries":[{"key":"grid","label":"Data","page":"BodyA"},{"key":"notes","label":"Notes","page":"BodyB"}]},' +
    '"children":[{"kind":"layout","name":"BodyA","y":32,"w":288,"h":158,"children":[' +
    '{"kind":"table","name":"Inventory","w":286,"h":155,"data_nav":{"title":"Stock",' +
    '"columns":[{"key":"label","label":"Item","width":160,"editable":true},{"key":"qty","label":"Qty","width":78}],' +
    '"rows":[{"key":"shelf.1","cells":["Paper","3"]},{"key":"shelf.2","cells":["Brush","12"]}]}}]},' +
    '{"kind":"layout","name":"BodyB","y":32,"w":288,"h":158,"children":[' +
    '{"kind":"rect","name":"NoteBox","x":7,"y":7,"w":145,"h":84,"fill":"#764611"}]}]}]}';
  ToGrid: UTF8String = '{"op":"select","key":"grid"}';
  ToNotes: UTF8String = '{"op":"select","key":"notes"}';
  Edit: UTF8String =
    '{"op":"edit_cells","edits":[{"row":"shelf.2","column":"label","previous":"Brush","value":"Журнал"}]}';
  ReadOnlyEdit: UTF8String =
    '{"op":"edit_cells","edits":[{"row":"shelf.1","column":"label","previous":"Paper","value":"MustNotStick"},' +
    '{"row":"shelf.2","column":"qty","previous":"12","value":"999"}]}';
var
  Original, InNotes, Updated, Same: TBytes;
begin
  CheckRune('load direct Pascal tab/table model', rune_bridge_load_tree(Host, PAnsiChar(TabGrid)));
  Original := Preview(Host, 'switch-before.png', 288, 190);
  CheckRune('switch to notes', rune_bridge_data_nav(Host, 'Tabs', PAnsiChar(ToNotes)));
  InNotes := Preview(Host, 'switch-after.png', 288, 190);
  Require(not EqualBytes(Original, InNotes), 'select did not change page body');
  // Programmatic writes may prepare an inactive page, but must not paint it.
  CheckRune('edit hidden stable row', rune_bridge_data_nav(Host, 'Inventory', PAnsiChar(Edit)));
  Same := Preview(Host, 'switch-after-rejected.png', 288, 190);
  Require(EqualBytes(InNotes, Same), 'inactive page painted through active page');
  CheckRune('switch back to grid', rune_bridge_data_nav(Host, 'Tabs', PAnsiChar(ToGrid)));
  Updated := Preview(Host, 'switch-after.png', 288, 190);
  Require(not EqualBytes(Original, Updated), 'acknowledged cell still paints original text');
  Require(rune_bridge_data_nav(Host, 'Inventory', PAnsiChar(Edit)) = RUNE_STALE, 'stale old value not reported');
  Require(rune_bridge_data_nav(Host, 'Inventory', PAnsiChar(ReadOnlyEdit)) < 0, 'batch with a read-only column was accepted');
  Same := Preview(Host, 'switch-after-rejected.png', 288, 190);
  Require(EqualBytes(Updated, Same), 'rejected edit batch changed displayed cells');
end;

procedure Run;
var
  Host: PRuneHost;
  Before, After, AfterRejected: TBytes;
  SavedMask: TFPUExceptionMask;
begin
  SavedMask := EnterRuneFpcFloatScope;
  try
    Host := rune_host_create(nil, nil);
    Require(Host <> nil, 'host creation');
    try
      CheckRune('typed input snapshot', rune_bridge_load_tree(Host, PAnsiChar(Scene)));
      Before := Preview(Host, 'switch-before.png');
      CheckRune('typed input write',
        rune_bridge_patch_input(Host, 'Switch', '{"checked":true}'));
      After := Preview(Host, 'switch-after.png');
      Require(not EqualBytes(Before, After), 'typed write did not affect the rendered control');
      Require(rune_bridge_patch_input(Host, 'Switch', '{"checked":"yes"}') < 0,
        'invalid typed write was accepted');
      AfterRejected := Preview(Host, 'switch-after-rejected.png');
      Require(EqualBytes(After, AfterRejected), 'rejected write changed the rendered control');
      TestTabAndGrid(Host);
    finally
      rune_host_destroy(Host);
    end;
  finally
    LeaveRuneFpcFloatScope(SavedMask);
  end;
end;

begin
  try
    Run;
    WriteLn('FPC extended ABI: PASS');
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
      Halt(1);
    end;
  end;
end.

