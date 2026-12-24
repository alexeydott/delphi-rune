// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneFpcDemo;

{$mode delphiunicode}
{$codepage utf8}

uses
  cthreads, cwstring, SysUtils, Classes, Math, fpjson, jsonparser, RuneBridge, RuneErrors, RuneTheme, RuneDemoAppearance;

const
  DemoWidth = 760;
  DemoHeight = 440;
  DemoTitle = 'Rune FPC - Notebook';
  MaxNotes = 100;
  // Direct JSON: this sample uses neither FireMonkey nor Lazarus.
  Blueprint = '{"name":"Notebook","kind":"form","w":760,"h":440,"children":[' +
    '{"name":"Header","kind":"rect","align":"top","x":18,"y":18,"w":724,"h":62,"radius":9,"fill":"@tab","children":[@buttons@' +
    '{"name":"Title","kind":"label","x":16,"y":9,"w":400,"h":30,"font_size":23,"text":"Pascal notebook"},' +
    '{"name":"Subtitle","kind":"label","x":16,"y":38,"w":420,"h":17,"font_size":12,"text":"Free Pascal data / Rune Linux UI"}]},' +
    '{"name":"Workspace","kind":"layout","align":"client","x":18,"y":93,"w":724,"h":282,"children":[' +
    '{"name":"Editor","kind":"rect","align":"left","x":0,"y":0,"w":250,"h":282,"radius":8,"fill":"@panel","children":[' +
    '{"name":"EditorTitle","kind":"label","x":16,"y":12,"w":175,"h":25,"font_size":18,"text":"New note"},' +
    '{"name":"Draft","kind":"edit","x":16,"y":57,"w":218,"h":35,"placeholder":"Type a short note"},' + '{"name":"Save","kind":"button","x":16,"y":107,"w":65,"h":33,"text":"Save"},' +
    '{"name":"New","kind":"button","x":89,"y":107,"w":63,"h":33,"text":"New"},' + '{"name":"Delete","kind":"button","x":160,"y":107,"w":74,"h":33,"enabled":false,"text":"Delete"}]},' +
    '{"name":"Directory","kind":"rect","align":"client","x":262,"y":0,"w":462,"h":282,"radius":8,"fill":"@panel","children":[' +
    '{"name":"ListTitle","kind":"label","x":14,"y":10,"w":110,"h":25,"font_size":18,"text":"Notes"},' +
    '{"name":"Notes","kind":"list","x":14,"y":45,"w":434,"h":224,"item_height":42,"anchors":{"left":true,"right":true,"top":true,"bottom":true}}]}]},' +
    '{"name":"Footer","kind":"rect","align":"bottom","x":18,"y":387,"w":724,"h":35,"radius":6,"fill":"@tab","children":[' +
    '{"name":"Status","kind":"label","x":12,"y":4,"w":700,"h":26,"anchors":{"left":true,"right":true,"top":true},"text":"Ready"}]}]}';

type
  TNote = record
    Id: Integer;
    Text: UnicodeString;
  end;

  TNotebook = class
  private
    FHost: PRuneHost;
    FOwner: TThreadID;
    FNotes: array of TNote;
    FNextId, FSelected: Integer;
    FDraft, FStatus: UnicodeString;
    FFailure: UnicodeString;
    FFailed: Boolean;
    FChanges, FSaves, FSelections, FDeletes, FNew: Integer;
    procedure Bind;
    procedure AddInitial(const Text: UnicodeString);
    procedure PatchLabel(const Id: UTF8String; const Text: UnicodeString);
    procedure SetStatus(const Text: UnicodeString);
    procedure UpdateRows;
    procedure PatchDraft(ResetUndo: Boolean; const Error: UnicodeString = '');
    procedure Save;
    procedure NewDraft;
    procedure DeleteSelected;
    procedure Select(const Key: UTF8String);
    procedure HandleEvent(const Id, Kind, Payload: UTF8String);
    procedure CheckCallback;
    procedure WriteReport(const FileName: UnicodeString);
  public
    constructor Create(Mode: TRuneThemeMode);
    destructor Destroy; override;
    procedure RunHeadless(const FileName: UnicodeString);
    procedure RunGui(const ReportFile: UnicodeString);
  end;

procedure Require(OK: Boolean; const Detail: UnicodeString);
begin
  if not OK then
    raise ERuneError.Create('FPC demo: ' + Detail);
end;

function RequiredField(Obj: TJSONData; const Key: UTF8String): TJSONData;
begin
  if Obj.JSONType <> jtObject then
    raise ERuneProtocolError.Create('Expected a JSON object');
  Result := Obj.FindPath(Key);
  if Result = nil then
    raise ERuneProtocolError.Create('Missing event field: ' + UTF8Decode(Key));
end;

procedure NotebookCallback(Context: Pointer; Name, Kind, Data: PAnsiChar); cdecl;
var
  Notebook: TNotebook;
  E: TObject;
begin
  if Context = nil then
    Exit;
  Notebook := TNotebook(Context);
  // Never send a Pascal exception into Rust, even if diagnostic reporting fails.
  try
    try
      Notebook.HandleEvent(UTF8String(Name), UTF8String(Kind), UTF8String(Data));
    except
      if not Notebook.FFailed then
      begin
        Notebook.FFailed := True;
        E := ExceptObject;
        if E is Exception then
          Notebook.FFailure := UnicodeString(E.ClassName) + ': ' + UTF8Decode(UTF8String(Exception(E).Message));
      end;
    end;
  except
    Notebook.FFailed := True;
  end;
end;

constructor TNotebook.Create(Mode: TRuneThemeMode);
begin
  inherited Create;
  FOwner := GetCurrentThreadID;
  FSelected := -1;
  FNextId := 1;
  AddInitial('First note');
  AddInitial('Second note');
  FHost := rune_host_create(@NotebookCallback, Self);
  if FHost = nil then
    raise ERuneBridgeError.CreateStatus('create notebook host', RUNE_RUNTIME_ERROR);
  SetRuneTheme(FHost, Mode);
  Bind;
end;

destructor TNotebook.Destroy;
begin
  if FHost <> nil then
    rune_host_destroy(FHost);
  inherited;
end;

procedure TNotebook.Bind;
var
  Json: UTF8String;
begin
  Json := UTF8Encode(WithDemoThemes(Blueprint, 490, 15, True));
  CheckRune('load notebook view', rune_bridge_load_tree(FHost, PAnsiChar(Json)));
  SyncDemoThemeButtons(FHost);
  UpdateRows;
  SetStatus('Type a note. Save adds it; select a row to edit it.');
end;

procedure TNotebook.AddInitial(const Text: UnicodeString);
var
  Item: TNote;
begin
  Item.Id := FNextId;
  Item.Text := Text;
  Inc(FNextId);
  SetLength(FNotes, Length(FNotes) + 1);
  FNotes[High(FNotes)] := Item;
end;

procedure TNotebook.PatchLabel(const Id: UTF8String; const Text: UnicodeString);
var
  Bytes: UTF8String;
begin
  Bytes := UTF8Encode(Text);
  CheckRune('patch label', rune_bridge_push_text(FHost, PAnsiChar(Id), PAnsiChar(Bytes)));
end;

procedure TNotebook.SetStatus(const Text: UnicodeString);
begin
  FStatus := Text;
  PatchLabel('Status', Text);
end;

procedure TNotebook.UpdateRows;
var
  Rows: TJSONArray;
  Row: TJSONObject;
  I: Integer;
  Bytes: UTF8String;
begin
  Rows := TJSONArray.Create;
  try
    for I := 0 to High(FNotes) do
    begin
      Row := TJSONObject.Create;
      Rows.Add(Row);
      Row.Add('key', UTF8String(IntToStr(FNotes[I].Id)));
      Row.Add('text', UTF8Encode(FNotes[I].Text));
      Row.Add('selected', I = FSelected);
    end;
    Bytes := Rows.AsJSON;
    CheckRune('update notebook list', rune_bridge_patch_list_items(FHost, 'Notes', PAnsiChar(Bytes)));
  finally
    Rows.Free;
  end;
  CheckRune('delete availability', rune_bridge_set_enabled(FHost, 'Delete', Ord(FSelected >= 0)));
  if FSelected < 0 then
    PatchLabel('EditorTitle', 'New note')
  else
    PatchLabel('EditorTitle', 'Edit note');
end;

procedure TNotebook.PatchDraft(ResetUndo: Boolean; const Error: UnicodeString);
var
  Obj: TJSONObject;
  Bytes: UTF8String;
begin
  Obj := TJSONObject.Create;
  try
    Obj.Add('rev', 0);
    Obj.Add('text', UTF8Encode(FDraft));
    Obj.Add('force', True);
    // Let Rust clamp the large caret index to the Unicode-scalar length.
    if Error = '' then
      Obj.Add('caret', Length(FDraft));
    if ResetUndo then
      Obj.Add('reset_undo', True);
    if Error <> '' then
      Obj.Add('error', UTF8Encode(Error));
    Bytes := Obj.AsJSON;
    CheckRune('replace note draft', rune_bridge_patch_edit(FHost, 'Draft', PAnsiChar(Bytes)));
  finally
    Obj.Free;
  end;
end;

procedure TNotebook.Save;
var
  Note: UnicodeString;
begin
  Note := Trim(FDraft);
  if Note = '' then
  begin
    PatchDraft(False, 'Type a note first.');
    SetStatus('Nothing saved: type a note first.');
    Exit;
  end;
  if (Length(Note) > 160) or ((FSelected < 0) and (Length(FNotes) >= MaxNotes)) then
  begin
    PatchDraft(False, 'Note or notebook limit reached.');
    SetStatus('Nothing saved: the note or notebook limit was reached.');
    Exit;
  end;
  if FSelected < 0 then
  begin
    AddInitial(Note);
    FSelected := High(FNotes);
  end
  else
    FNotes[FSelected].Text := Note;
  FDraft := Note;
  Inc(FSaves);
  UpdateRows;
  PatchDraft(False);
  SetStatus('Saved in the Pascal model.');
end;

procedure TNotebook.NewDraft;
begin
  FSelected := -1;
  FDraft := '';
  Inc(FNew);
  UpdateRows;
  PatchDraft(True);
  SetStatus('New draft. Existing notes are unchanged.');
end;

procedure TNotebook.DeleteSelected;
var
  I: Integer;
begin
  if FSelected < 0 then
    Exit;
  for I := FSelected to High(FNotes) - 1 do
    FNotes[I] := FNotes[I + 1];
  SetLength(FNotes, Length(FNotes) - 1);
  Inc(FDeletes);
  FSelected := -1;
  FDraft := '';
  UpdateRows;
  PatchDraft(True);
  SetStatus('Deleted the selected note.');
end;

procedure TNotebook.Select(const Key: UTF8String);
var
  Id, I: Integer;
  ResetUndo: Boolean;
begin
  if not TryStrToInt(AnsiString(Key), Id) then
    raise ERuneDispatchError.CreateEvent('Notes', 'select', 'Invalid note key');
  for I := 0 to High(FNotes) do
    if FNotes[I].Id = Id then
    begin
      ResetUndo := FSelected <> I;
      FSelected := I;
      FDraft := FNotes[I].Text;
      Inc(FSelections);
      UpdateRows;
      PatchDraft(ResetUndo);
      SetStatus('Selected a note. Save updates it.');
      Exit;
    end;
  raise ERuneDispatchError.CreateEvent('Notes', 'select', 'Note no longer exists');
end;

procedure TNotebook.HandleEvent(const Id, Kind, Payload: UTF8String);
var
  Event: TJSONData;
  ControlId, EventKind: UnicodeString;
begin
  if GetCurrentThreadID <> FOwner then
    raise ERuneDispatchError.Create('Callback did not run on the Free Pascal owning thread');
  ControlId := UTF8Decode(Id);
  EventKind := UTF8Decode(Kind);
  if HandleDemoTheme(FHost, ControlId, EventKind) then
    Exit;
  if (ControlId = 'Draft') and (EventKind = 'change') then
  begin
    Event := GetJSON(Payload);
    try
      FDraft := RequiredField(Event, 'text').AsUnicodeString;
      Inc(FChanges);
    finally
      Event.Free;
    end;
    if FStatus <> 'Draft changed. Save to keep it.' then
      SetStatus('Draft changed. Save to keep it.');
  end
  else if (ControlId = 'Notes') and (EventKind = 'select') then
  begin
    Event := GetJSON(Payload);
    try
      Select(RequiredField(Event, 'key').AsString);
    finally
      Event.Free;
    end;
  end
  else if EventKind = 'press' then
  begin
    if ControlId = 'Save' then
      Save
    else if ControlId = 'New' then
      NewDraft
    else if ControlId = 'Delete' then
      DeleteSelected;
  end;
end;

procedure TNotebook.CheckCallback;
begin
  if FFailed then
    raise ERuneDispatchError.Create('Free Pascal callback failed: ' + FFailure);
end;

procedure TNotebook.WriteReport(const FileName: UnicodeString);
var
  Obj, Row: TJSONObject;
  Rows: TJSONArray;
  I: Integer;
  Stream: TFileStream;
  Bytes: UTF8String;
begin
  Obj := TJSONObject.Create;
  try
    Rows := TJSONArray.Create;
    Obj.Add('notes', Rows);
    Obj.Add('theme', UTF8Encode(DemoThemeCaptions[GetRuneTheme(FHost).Requested]));
    for I := 0 to High(FNotes) do
    begin
      Row := TJSONObject.Create;
      Rows.Add(Row);
      Row.Add('id', FNotes[I].Id);
      Row.Add('text', UTF8Encode(FNotes[I].Text));
    end;
    Obj.Add('draft', UTF8Encode(FDraft));
    Obj.Add('status', UTF8Encode(FStatus));
    Obj.Add('change_count', FChanges);
    Obj.Add('save_count', FSaves);
    Obj.Add('selection_count', FSelections);
    Obj.Add('delete_count', FDeletes);
    Obj.Add('new_count', FNew);
    Bytes := Obj.AsJSON;
    Stream := TFileStream.Create(UTF8Encode(FileName), fmCreate);
    try
      Stream.WriteBuffer(Bytes[1], Length(Bytes));
    finally
      Stream.Free;
    end;
  finally
    Obj.Free;
  end;
end;

procedure TNotebook.RunGui(const ReportFile: UnicodeString);
var
  Status: Integer;
begin
  Status := rune_bridge_run_window(FHost, PAnsiChar(UTF8String(DemoTitle)), DemoWidth, DemoHeight);
  CheckCallback;
  CheckRuneWindow(Status);
  if ReportFile <> '' then
    WriteReport(ReportFile);
end;

procedure TNotebook.RunHeadless(const FileName: UnicodeString);
const
  Sample: UnicodeString = 'A'#$D83D#$DE00#$00E9;
var
  Value: TJSONData;
  OutputFile: UTF8String;
  Rejected: Boolean;
begin
  CheckRune('Unicode input', rune_bridge_edit_input(FHost, 'Draft', PAnsiChar(UTF8Encode(Sample)), 2));
  CheckCallback;
  Require((FChanges = 1) and (FDraft = Sample), 'Unicode change callback');
  Value := GetJSON(UTF8Encode(ReadRuneEditJson(FHost, 'Draft')));
  try
    Require((RequiredField(Value, 'text').AsUnicodeString = Sample) and (RequiredField(Value, 'caret').AsInteger = 2), 'UTF-8 readback and code-point caret');
  finally
    Value.Free;
  end;
  Require(rune_bridge_patch_edit(FHost, 'Draft', '{"rev":0,"text":"old edit"}') = RUNE_STALE, 'stale revision must not overwrite');
  Rejected := False;
  try
    CheckRune('reject bad source', rune_bridge_load_tree(FHost, '{'));
  except
    on E: ERuneBridgeInputError do
      Rejected := (E.Operation = 'reject bad source') and (E.Status = RUNE_BAD_DATA);
  end;
  Require(Rejected, 'typed ABI error was not retained');
  CheckRune('save by Pascal callback', rune_bridge_press(FHost, 'Save'));
  CheckCallback;
  Require((Length(FNotes) = 3) and (FNotes[2].Text = Sample) and (FSaves = 1) and (FChanges = 1), 'callback mutation or unexpected edit echo');
  CheckRune('select by Pascal callback', rune_bridge_select_item(FHost, 'Notes', 2));
  CheckCallback;
  Require((FSelections = 1) and (FDraft = Sample), 'select callback restores note');
  OutputFile := UTF8Encode(FileName);
  CheckRune('headless Rune PNG', rune_bridge_render_headless_png(FHost, DemoWidth, DemoHeight, PAnsiChar(OutputFile)));
  Writeln('FPC/Linux headless PASS: UTF-8, edit revision, status, callbacks, PNG: ', OutputFile);
end;

procedure Run;
const
  Usage = 'rune-fpc-demo [--png FILE | --gui [--report FILE]] [--theme system|light|dark]';
var
  Book: TNotebook;
  Gui, HasTheme, HasPng, HasReport: Boolean;
  Mode: TRuneThemeMode;
  OutFile: UnicodeString;
  I: Integer;
  Arg: UnicodeString;
begin
  Mode := rtmSystem;
  Gui := False;
  HasTheme := False;
  HasPng := False;
  HasReport := False;
  OutFile := '';
  I := 1;
  if (ParamCount = 1) and (ParamStr(1) = '--help') then
  begin
    Writeln(Usage);
    Exit
  end;
  while I <= ParamCount do
  begin
    Arg := UTF8Decode(UTF8String(ParamStr(I)));
    Inc(I);
    if (Arg = '--theme') and not HasTheme and (I <= ParamCount) then
    begin
      Mode := ParseDemoTheme(UTF8Decode(UTF8String(ParamStr(I))));
      HasTheme := True;
      Inc(I);
    end
    else if (Arg = '--gui') and not Gui then
      Gui := True
    else if ((Arg = '--png') or (Arg = '--report')) and (not HasPng) and (not HasReport) and (I <= ParamCount) then
    begin
      HasPng := Arg = '--png';
      HasReport := Arg = '--report';
      OutFile := UTF8Decode(UTF8String(ParamStr(I)));
      Inc(I);
      if OutFile = '' then
        raise EArgumentException.Create(Usage);
    end
    else
      raise EArgumentException.Create(Usage);
  end;
  if (Gui and HasPng) or (HasReport and not Gui) then
    raise EArgumentException.Create(Usage);
  if not Gui and not HasPng then
    OutFile := 'fpc-preview.png';
  Book := TNotebook.Create(Mode);
  try
    if Gui then
      Book.RunGui(OutFile)
    else
      Book.RunHeadless(OutFile);
  finally
    Book.Free;
  end;
end;

procedure RunWithNativeFloatScope;
var
  SavedMask: TFPUExceptionMask;
begin
  SavedMask := EnterRuneFpcFloatScope;
  try
    Run;
  finally
    LeaveRuneFpcFloatScope(SavedMask);
  end;
  Require(GetExceptionMask = SavedMask, 'native float scope did not restore the caller mask');
end;

begin
  try
    RunWithNativeFloatScope;
  except
    on E: Exception do
    begin
      Writeln(StdErr, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;

end.
