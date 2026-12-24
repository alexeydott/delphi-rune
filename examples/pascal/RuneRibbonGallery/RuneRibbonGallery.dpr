// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonGallery;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE GUI}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}

uses
{$IFDEF FPC}
{$IFDEF UNIX}cthreads, cwstring, BaseUnix, {$ENDIF} SysUtils, Classes, fpjson, jsonparser,
{$ELSE}
  Winapi.Windows, System.SysUtils, System.Classes, System.JSON,
{$ENDIF}
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)} RuneFpcFloatEnv, {$ENDIF}
  RuneBridge, RuneRibbon, RuneErrors, RuneTheme, RuneDemoAppearance, RuneDemoSurfaceDocument;

const
  Prefix = 'ribbon-sample-';
  SignFamily = 'RuSignsFont Hybrid';
  FontName = 'RuSignsFont-Regular.ttf';
  PreviewSvg = '<svg xmlns=''http://www.w3.org/2000/svg'' width=''24'' height=''24'' viewBox=''0 0 24 24''>' +
    '<path fill=''#22B8CF'' d=''M12 1L23 12L12 23L1 12Z''/><path fill=''#172433'' d=''M5 11H19V13H5Z''/></svg>';
  BuiltInCount = 4;
  Keys: array [0 .. 3] of string = ('inspection', 'publication', 'drafting', 'records');
  Titles: array [0 .. 3] of string = ('Microlight', 'Folio Desk', 'Contour Desk', 'Ledger Bench');
  Themes: array [0 .. 3] of string = ('Image inspection', 'Document publishing', 'CAD drafting', 'Data records');
  Presets: array [0 .. 3, 0 .. 2] of string = (('Center patch', 'Left edge', 'Full frame'), ('Reader proof', 'Editor proof', 'Print proof'), ('Plan view', 'Reflected view', 'Section view'),
    ('Working set', 'Needs review', 'Archived set'));
  Aw = '"anchors":{"left":true,"right":true,"top":true,"bottom":false}';
  PickerStep = 115; // all nine shipped titles fit the 1044 DIP selector at desktop width
  TreeStart = '{"kind":"form","name":"Gallery","w":1080,"h":500,"fmx_layout":true,"children":[@buttons@' +
    '{"kind":"label","name":"Heading","x":18,"y":7,"w":812,"h":26,"font_size":18,"text":"Ribbon gallery",' + Aw + '},' + '{"kind":"list","name":"Samples","axis":"x","font_size":13,"item_height":';
  TreeEnd = ',"x":18,"y":38,"w":1044,"h":43,"items":[],' + Aw + '},' + '{"kind":"ribbon","name":"Tools","x":0,"y":90,"w":1080,"h":136,' + Aw + '},' +
    '{"kind":"scroll","name":"Inspector","stretch_scroll_width":true,"axis":"y","x":0,"y":233,"w":1080,"h":267,"anchors":{"left":true,"right":true,"top":true,"bottom":true},"children":[' +
    '{"kind":"label","name":"Summary","x":18,"y":6,"w":1044,"h":26,"font_size":17,"text":"",' + Aw + '},' + '{"kind":"label","name":"Status","x":18,"y":39,"w":1044,"h":24,"text":"",' + Aw + '},' +
    '{"kind":"label","name":"HistoryCaption","x":18,"y":77,"w":1044,"h":23,"text":"Recent events (newest first)",' + Aw + '},' +
    '{"kind":"label","name":"History0","x":18,"y":104,"w":1044,"h":22,"text":"",' + Aw + '},' + '{"kind":"label","name":"History1","x":18,"y":129,"w":1044,"h":22,"text":"",' + Aw + '},' +
    '{"kind":"label","name":"History2","x":18,"y":154,"w":1044,"h":22,"text":"",' + Aw + '},' +
    '{"kind":"edit","name":"Notes","x":18,"y":207,"w":1044,"h":37,"placeholder":"Session notes stay here when you switch ribbons.",' + Aw + '}]}]}';
  MaxXmlBytes = 1024 * 1024;

type
  TSample = record
    Key, Title, Theme, FileName: string;
    BuiltIn: Integer; // -1: custom XML, no application-specific callbacks
  end;

  TGallery = class
  private
    FHost: PRuneHost;
    FRibbon: TRuneRibbon;
    FSamples: array of TSample;
    FCurrent: Integer;
    FLoadedGeneration: UInt64;
    FHistory: array [0 .. 2] of string;
    FActions: Integer;
    FError, FFontError: string;
    FFontReady: Boolean;
    FStudio: TStudioSurfaceDocument;
    FPrintEvents: Boolean;
    FTrace: THandleStream;
    FMirrorFrom, FMirrorTo, FContextGroup, FContextTab: string;
    procedure UpdateStudio(const E: TRuneRibbonEvent; var S: TRuneRibbonSnapshot);
    procedure VerifyStudio;
    procedure UpdateDiagnosticContext(const E: TRuneRibbonEvent; var S: TRuneRibbonSnapshot);
    procedure Add(const Key, Title, Theme, FileName: string; BuiltIn: Integer);
    procedure Scan(const Dir, Extra: string);
    function IndexOf(const Key: string): Integer;
    procedure UpdatePicker;
    procedure RegisterSignFont(const Dir, ExplicitFile: string);
    function Available(I: Integer): Boolean;
    procedure VerifyIconSample;
    procedure Put(const Name, S: string);
    procedure AddHistory(const S: string);
    procedure ShowSummary(const S: TRuneRibbonSnapshot);
    procedure Action(const E: TRuneRibbonEvent);
    procedure TraceLine(const S: string);
    procedure TraceEvent(const E: TRuneRibbonEvent; const S: TRuneRibbonSnapshot);
    procedure UpdateGadgetProgress(const E: TRuneRibbonEvent; const S: TRuneRibbonSnapshot);
    procedure Receive(const Name, Kind, Payload: string);
    procedure ReportError(const S: string);
    procedure LoadDocument(I: Integer; Doc: TMemoryStream);
    procedure OpenSample(I: Integer);
  public
    constructor Create(const Dir, Extra, Initial, FontFile: string; PrintEvents: Boolean);
    destructor Destroy; override;
    procedure OpenTrace(const FileName: string);
    procedure ConfigureMirror(const SourceId, TargetId: string);
    procedure ConfigureContext(const GroupId, TabId: string);
    procedure Run(const Initial: string);
    procedure SelfTest(const Initial: string);
  end;

procedure Require(OK: Boolean; const MessageText: string);
begin
  if not OK then
    raise ERuneError.Create(MessageText)
end;

function Number(I: Integer): string;
begin
  Result := string(IntToStr(I))
end;

function Clean(const S: string; Limit: Integer = 180): string;
var
  I: Integer;
begin
  Result := Copy(S, 1, Limit);
  if (Length(Result) < Length(S)) and (Length(Result) > 0) and (Ord(Result[Length(Result)]) >= $D800) and (Ord(Result[Length(Result)]) <= $DBFF) then
    SetLength(Result, Length(Result) - 1);
  for I := 1 to Length(Result) do
    if Ord(Result[I]) < 32 then
      Result[I] := ' ';
  if Length(S) > Limit then
    Result := Result + '...';
end;

function Q(const S: string): string;
var
  I: Integer;
begin
  Result := '"';
  for I := 1 to Length(S) do
    case S[I] of
      '"':
        Result := Result + '\"';
      '\':
        Result := Result + '\\';
      #0 .. #31:
        Result := Result + '\u' + string(IntToHex(Ord(S[I]), 4));
    else
      Result := Result + S[I]
    end;
  Result := Result + '"';
end;

function Flag(B: Boolean): string;
begin
  if B then
    Result := 'true'
  else
    Result := 'false'
end;

function KeyChar(C: Char): Boolean;
begin
  Result := ((C >= 'a') and (C <= 'z')) or ((C >= '0') and (C <= '9')) or (C = '-') or (C = '_')
end;

function ValidKey(const S: string): Boolean;
var
  I: Integer;
begin
  Result := (Length(S) > 0) and (Length(S) <= 64);
  if not Result then
    Exit;
  for I := 1 to Length(S) do
    if not KeyChar(S[I]) then
      Exit(False);
end;

function ExtraTitle(const K: string): string;
var
  I: Integer;
begin
  if K = 'surfaces' then
    Exit('Studio surfaces');
  if K = 'mfc-fbx' then
    Exit('FbxModelViewer');
  if K = 'mfc-bim' then
    Exit('BIM Viewer');
  if K = 'mfc-tulip' then
    Exit('Tulip');
  if K = 'mfc-gadgets' then
    Exit('RibbonGadgets');
  Result := K;
  for I := 1 to Length(Result) do
    if Result[I] = '-' then
      Result[I] := ' ';
end;

function KeyFromEvent(const Payload: string): string;
{$IFDEF FPC}var
  J, V: TJSONData; {$ELSE}var
  J, V: TJSONValue; {$ENDIF}
begin
{$IFDEF FPC} J := GetJSON(UTF8Encode(Payload), True); {$ELSE} J := TJSONObject.ParseJSONValue(Payload, True); {$ENDIF}
  try
    Require(J is TJSONObject, 'Invalid sample selection');
{$IFDEF FPC}
    V := TJSONObject(J).Find('key');
    Require(V is TJSONString, 'Missing sample key');
    Result := UTF8Decode(UTF8String(V.AsString));
{$ELSE}
    V := TJSONObject(J).GetValue('key');
    Require(V is TJSONString, 'Missing sample key');
    Result := V.Value;
{$ENDIF}
  finally
    J.Free
  end;
end;

function EventText(P: PAnsiChar): string;
begin
  if P = nil then
    Exit('');
{$IFDEF FPC}Result := UTF8Decode(UTF8String(P)); {$ELSE}Result := UTF8ToString(P); {$ENDIF}
end;

procedure Output(const S: string);
{$IFNDEF FPC}var
  H: THandle;
  W: Cardinal;
  U: UTF8String; {$ENDIF}
begin
{$IFDEF FPC}Writeln(UTF8Encode(S)); {$ELSE}
  H := GetStdHandle(STD_OUTPUT_HANDLE);
  if (H = 0) or (H = INVALID_HANDLE_VALUE) then
    Exit;
  U := UTF8Encode(S + #13#10);
  WriteFile(H, U[1], Length(U), W, nil);
{$ENDIF}
end;

procedure Callback(P: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
begin
  if P = nil then
    Exit;
  try
    try
      TGallery(P).Receive(EventText(Name), EventText(Kind), EventText(Payload));
    except
      on E: Exception do
        TGallery(P).ReportError(string(E.Message))
    end;
  except
    // Neither a callback nor a failure while publishing an error may unwind into Rust.
    ExitCode := 1;
  end;
end;

function PathIn(const Dir, FileName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Dir) + FileName
end;

function TGallery.IndexOf(const Key: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FSamples) do
    if FSamples[I].Key = Key then
      Exit(I);
  Result := -1;
end;

procedure TGallery.Add(const Key, Title, Theme, FileName: string; BuiltIn: Integer);
var
  I: Integer;
begin
  Require(IndexOf(Key) < 0, 'Duplicate gallery key: ' + Key);
  I := Length(FSamples);
  SetLength(FSamples, I + 1);
  FSamples[I].Key := Key;
  FSamples[I].Title := Title;
  FSamples[I].Theme := Theme;
  FSamples[I].FileName := FileName;
  FSamples[I].BuiltIn := BuiltIn;
end;

procedure TGallery.Scan(const Dir, Extra: string);
var
  I, R: Integer;
  F: TSearchRec;
  Names: TStringList;
  K, N: string;
begin
  for I := 0 to BuiltInCount - 1 do
    Add(Keys[I], Titles[I], Themes[I], PathIn(Dir, Prefix + Keys[I] + '.xml'), I);
  Names := TStringList.Create;
  try
    Names.Sorted := True;
    Names.Duplicates := dupIgnore;
    R := FindFirst({$IFDEF FPC}UTF8Encode(PathIn(Dir, Prefix + '*.xml')){$ELSE}PathIn(Dir, Prefix + '*.xml'){$ENDIF}, faAnyFile, F);
    if R = 0 then
      try
        repeat
          N := string(F.Name);
          if ((F.Attr and faDirectory) = 0) and (Copy(N, 1, Length(Prefix)) = Prefix) and (ExtractFileExt(N) = '.xml') then
          begin
            K := Copy(N, Length(Prefix) + 1, Length(N) - Length(Prefix) - 4);
            if ValidKey(K) and (IndexOf(K) < 0) and (K <> 'icons') then
              Names.Add({$IFDEF FPC}UTF8Encode(K){$ELSE}K{$ENDIF});
          end;
          R := FindNext(F);
        until R <> 0;
      finally
        FindClose(F)
      end;
    for I := 0 to Names.Count - 1 do
    begin
      K := string(Names[I]);
      Add(K, ExtraTitle(K), 'Imported RibbonX', PathIn(Dir, Prefix + K + '.xml'), -1)
    end;
  finally
    Names.Free
  end;
  if FileExists(PathIn(Dir, Prefix + 'icons.xml')) then
    Add('icons', 'Icon Studio', 'Private font / SVG', PathIn(Dir, Prefix + 'icons.xml'), -1);
  if Extra <> '' then
    Add('@file', Clean(ExtractFileName(Extra), 48), 'Local RibbonX file', ExpandFileName(Extra), -1);
end;

function TGallery.Available(I: Integer): Boolean;
begin
  Result := FileExists(FSamples[I].FileName) and ((FSamples[I].Key <> 'icons') or FFontReady)
end;

procedure TGallery.RegisterSignFont(const Dir, ExplicitFile: string);
var
  F: TFileStream;
  Bytes: TBytes;
  Size: Int64;
  FileName, Parent, Repo, Family: string;
  U: UTF8String;
begin
  // Only a fixed shipped asset or an explicit application argument may touch the filesystem.
  // Never interpret SVG content, XML attributes, font family, or callback names as paths.
  FileName := ExplicitFile;
  if FileName = '' then
  begin
    FileName := PathIn(PathIn(ExtractFilePath(ExpandFileName(ParamStr(0))), 'ru-signs-font'), FontName);
    if not FileExists(FileName) then
    begin
      Repo := ExcludeTrailingPathDelimiter(ExpandFileName(Dir));
      Parent := ExtractFileDir(Repo);
      if (ExtractFileName(Repo) = 'samples') and (ExtractFileName(Parent) = 'RuneRibbonGallery') then
      begin
        Repo := ExtractFileDir(Parent);
        Parent := ExtractFileDir(Repo);
        if (ExtractFileName(Repo) = 'pascal') and (ExtractFileName(Parent) = 'examples') then
          FileName := PathIn(PathIn(PathIn(ExtractFileDir(Parent), 'tests'), 'ru-signs-font'), FontName);
      end;
    end;
  end;
  FFontError := 'Icon Studio needs its private ' + FontName + '; use --font <file>';
  if (ExplicitFile = '') and not FileExists(FileName) then
    Exit;
  try
    F := TFileStream.Create({$IFDEF FPC}UTF8Encode(FileName){$ELSE}FileName{$ENDIF}, fmOpenRead or fmShareDenyWrite);
    try
      Size := F.Size;
      Require((Size > 0) and (Size <= 16 * 1024 * 1024), 'Private font must contain 1 byte to 16 MiB');
      SetLength(Bytes, Integer(Size));
      F.ReadBuffer(Bytes[0], Length(Bytes));
    finally
      F.Free
    end;
    Family := SignFamily;
    U := UTF8Encode(Family);
    CheckRune('register gallery private font', rune_bridge_register_font_v1(@Bytes[0], Length(Bytes), PAnsiChar(U)));
    FFontReady := True;
    FFontError := '';
  except
    on E: Exception do
    begin
      FFontError := string(E.Message);
      if ExplicitFile <> '' then
        raise
    end
  end;
end;

constructor TGallery.Create(const Dir, Extra, Initial, FontFile: string; PrintEvents: Boolean);
var
  I: Integer;
  Offset: Int64;
  U: UTF8String;
begin
  inherited Create;
  FCurrent := -1;
  FPrintEvents := PrintEvents;
  Scan(Dir, Extra);
  I := IndexOf(Initial);
  Require(I >= 0, 'Unknown --sample: ' + Clean(Initial));
  // Native scroll clamps the requested starting offset to its actual extent.
  // Never synthesize a selection event or replace/reorder rows to bring one into view.
  Offset := Int64(I) * PickerStep;
  if Offset > 1048576 then
    Offset := 1048576; // bridge geometry ceiling
  U := UTF8Encode(WithDemoThemes(TreeStart, 850, 5, True) + Number(PickerStep) + ',"scroll_x":' + string(IntToStr(Offset)) + TreeEnd);
  if (FontFile <> '') or (IndexOf('icons') >= 0) then
    RegisterSignFont(Dir, FontFile);
  FHost := rune_host_create(@Callback, Self);
  Require(FHost <> nil, 'Unable to create Rune host');
  CheckRune('gallery tree', rune_bridge_load_tree(FHost, PAnsiChar(U)));
  SyncDemoThemeButtons(FHost);
  FRibbon := TRuneRibbon.Create(FHost, 'Tools');
  FRibbon.OnAction := Action;
  FRibbon.OnPreview := Action;
  FRibbon.OnChange := Action;
  FRibbon.OnNavigation := Action;
  UpdatePicker;
end;

destructor TGallery.Destroy;
begin
  FreeAndNil(FRibbon);
  if FHost <> nil then
    rune_host_destroy(FHost);
  if Assigned(FTrace) then
  begin
    FileClose(FTrace.Handle);
    FTrace.Free
  end;
  inherited
end;

procedure TGallery.OpenTrace(const FileName: string);
var
  H: THandle;
begin
  Require((FileName <> '') and (ExpandFileName(FileName) = FileName), 'Trace needs a new, absolute filename');
{$IFDEF FPC}
{$IFDEF UNIX}
  H := fpOpen(PAnsiChar(UTF8Encode(FileName)), O_WrOnly or O_Creat or O_Excl, &600);
  if H < 0 then
    RaiseLastOSError;
{$ELSE}raise ERuneError.Create('Trace is supported on Windows/Delphi or Linux/FPC'); {$ENDIF}
{$ELSE}
  H := CreateFileW(PWideChar(FileName), GENERIC_WRITE, FILE_SHARE_READ, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  if H = INVALID_HANDLE_VALUE then
    RaiseLastOSError;
{$ENDIF}
  try
    FTrace := THandleStream.Create(H)
  except
    FileClose(H);
    raise
  end;
end;

procedure TGallery.Put(const Name, S: string);
var
  N, V: UTF8String;
begin
  N := UTF8Encode(Name);
  V := UTF8Encode(S);
  CheckRune('update ' + Name, rune_bridge_push_text(FHost, PAnsiChar(N), PAnsiChar(V)))
end;

procedure TGallery.UpdatePicker;
var
  I: Integer;
  Rows: string;
  U: UTF8String;
begin
  Rows := '[';
  for I := 0 to High(FSamples) do
  begin
    if I > 0 then
      Rows := Rows + ',';
    Rows := Rows + '{"key":' + Q(FSamples[I].Key) + ',"text":' + Q(FSamples[I].Title) + ',"selected":' + Flag(I = FCurrent) + ',"enabled":' + Flag(Available(I)) + '}';
  end;
  U := UTF8Encode(Rows + ']');
  CheckRune('sample list', rune_bridge_patch_list_items(FHost, 'Samples', PAnsiChar(U)));
end;

procedure TGallery.AddHistory(const S: string);
var
  I: Integer;
  U: UTF8String;
begin
  FHistory[2] := FHistory[1];
  FHistory[1] := FHistory[0];
  FHistory[0] := Clean(S, 275);
  if FPrintEvents then
    Output(FHistory[0]);
  if Assigned(FTrace) then
  begin
    U := UTF8Encode(FHistory[0] + #10);
    FTrace.WriteBuffer(U[1], Length(U))
  end;
  for I := 0 to High(FHistory) do
    Put('History' + Number(I), FHistory[I]);
end;

procedure TGallery.ShowSummary(const S: TRuneRibbonSnapshot);
var
  A: string;
begin
  if S.ActiveTab <> '' then
    A := S.Control(S.ActiveTab).LabelText
  else
    A := '(none)';
  if FSamples[FCurrent].Key = 'surfaces' then
  begin
    Put('Summary', 'Studio document: ' + FStudio.State.Description + ' | Undo: ' + Number(FStudio.Count) + ' | Active tab: ' + Clean(A, 80));
    Exit
  end;
  Put('Summary', FSamples[FCurrent].Title + '  |  ' + Number(Length(S.Tabs)) + ' tabs, ' + Number(Length(S.Controls)) + ' controls  |  active tab: ' + Clean(A, 80));
end;

procedure TGallery.ReportError(const S: string);
begin
  FError := Clean(S);
  UpdatePicker;
  Put('Status', 'Not applied: ' + FError);
  AddHistory('Error: ' + FError);
end;

procedure ValidateStudio(const S: TRuneRibbonSnapshot);
var
  H, C: TRuneRibbonControl;
begin
  H := S.Control('surface_undo');
  C := S.Control('surface_picture');
  Require((H.SurfaceKind = rskUndoList) and (Length(H.Collection.Entries) = 3), 'Studio fixture requires the three author-owned undo records');
  Require((H.Collection.Entries[0].Id = 'surface_move') and (H.Collection.Entries[1].Id = 'surface_rename') and (H.Collection.Entries[2].Id = 'surface_create'),
    'Studio undo order does not match the document');
  Require((S.Control('surface_ink').SurfaceKind = rskColorPalette) and (S.Control('surface_document').Kind = 'label') and (C.Parent = 'surface_picture_tools') and (C.Kind = 'tab') and
    (S.Control('surface_picture_tools').SurfaceKind = rskContextGroup), 'Invalid Studio sample surface contract');
end;

procedure PrepareBuiltIn(R: TRuneRibbon; I: Integer);
var
  S: TRuneRibbonSnapshot;
  Items: TRuneRibbonItems;
  K: string;
  J: Integer;
begin
  K := Keys[I];
  S := R.ReadState;
  Require((Length(S.Tabs) >= 2) and (S.Tabs[0] = K + '_home'), 'Invalid built-in tab contract: ' + K);
  Require((S.Control(K + '_apply').Callbacks.OnAction = 'ApplyPrimary') and (S.Control(K + '_lock').Kind = 'toggleButton') and (S.Control(K + '_lock').Callbacks.OnAction = 'SetLocked') and
    (S.Control(K + '_preset').Kind = 'dropDown') and (S.Control(K + '_preset').Callbacks.GetItemCount = 'PresetCount') and (S.Control(K + '_preset').Callbacks.GetItemLabel = 'PresetLabel') and
    (S.Control(K + '_preset').Callbacks.GetSelectedItemIndex = 'SelectedPreset') and (S.Control(K + '_details').Callbacks.OnAction = 'ShowDetails') and
    (S.Control(K + '_detail_group').Callbacks.GetVisible = 'DetailsVisible'), 'Invalid built-in command contract: ' + K);
  SetLength(Items, 3);
  for J := 0 to High(Items) do
    Items[J] := TRuneRibbonItem.Make(K + '_preset_' + Number(J), Presets[I, J]);
  R.SetItems(K + '_preset', Items, Items[0].Id);
end;

procedure TGallery.LoadDocument(I: Integer; Doc: TMemoryStream);
var
  StageHost: PRuneHost;
  Stage: TRuneRibbon;
  State: TRuneRibbonSnapshot;
  N: Integer;
begin
  Require((I >= 0) and (I < Length(FSamples)), 'Unknown gallery choice');
  // Preflight the exact captured bytes, including owner binding for supplied examples.
  // A malformed replacement or mismatched example never touches the visible ribbon.
  StageHost := rune_host_create(nil, nil);
  Require(StageHost <> nil, 'Cannot validate document');
  try
    TRuneRibbon.PrepareStandalone(StageHost, 'Check');
    Stage := TRuneRibbon.Create(StageHost, 'Check');
    try
      Doc.Position := 0;
      Stage.LoadXml(Doc);
      N := FSamples[I].BuiltIn;
      if N >= 0 then
        PrepareBuiltIn(Stage, N);
      State := Stage.ReadState;
      if FSamples[I].Key = 'surfaces' then
        ValidateStudio(State);
    finally
      Stage.Free
    end;
  finally
    rune_host_destroy(StageHost)
  end;
  // Do not reload the real host or recreate its controller, input models, notes or window.
  Doc.Position := 0;
  FRibbon.LoadXml(Doc);
  if N >= 0 then
    FRibbon.SetItems(Keys[N] + '_preset', State.Control(Keys[N] + '_preset').Items, Keys[N] + '_preset_0');
  State := FRibbon.ReadState;
  if FSamples[I].Key = 'surfaces' then
  begin
    FStudio.Reset;
    if State.Control('surface_document').LabelText <> FStudio.State.Description then
    begin
      FRibbon.SetLabel('surface_document', FStudio.State.Description);
      State := FRibbon.ReadState
    end;
  end;
  FLoadedGeneration := State.Generation;
  FCurrent := I;
  FError := '';
  UpdatePicker;
  // State is explicit even after a manual scroll or resize hides the selected card.
  // The secondary description lives here, never beneath the selector's horizontal thumb.
  Put('Heading', FSamples[I].Title + '  |  ' + Number(I + 1) + ' / ' + Number(Length(FSamples)) + '  |  ' + FSamples[I].Theme + '  |  Ribbon gallery');
  ShowSummary(State);
  if FSamples[I].Key = 'surfaces' then
    Put('Status', 'Choose ink or artwork, undo document edits, or show Picture Tools. File and Quick Access share real commands.')
  else if FSamples[I].Key = 'icons' then
    Put('Status', 'Click Change icon or a size; Delphi updates the Preview command in place.')
  else if N >= 0 then
    Put('Status', 'Delphi owns presets, locking and details. Other commands are reported below.')
  else
    Put('Status', 'Local RibbonX: commands are reported, not executed. Native toggles and selections remain interactive.');
  AddHistory('Opened: ' + FSamples[I].Title);
end;

procedure TGallery.OpenSample(I: Integer);
var
  F: TFileStream;
  M: TMemoryStream;
  Bytes: Int64;
begin
  Require((I >= 0) and (I < Length(FSamples)), 'No such sample');
  if FSamples[I].Key = 'icons' then
    Require(FFontReady, FFontError);
  M := TMemoryStream.Create;
  try
    F := TFileStream.Create({$IFDEF FPC}UTF8Encode(FSamples[I].FileName){$ELSE}FSamples[I].FileName{$ENDIF}, fmOpenRead or fmShareDenyWrite);
    try
      Bytes := F.Size;
      Require((Bytes > 0) and (Bytes <= MaxXmlBytes), 'RibbonX must contain 1 byte to 1 MiB');
      // Bounded copy. Even a changing file cannot allocate beyond the UTF-8 ABI limit.
      M.CopyFrom(F, Bytes);
      Require((M.Size = Bytes) and (F.Position = F.Size), 'XML changed while it was read');
    finally
      F.Free
    end;
    LoadDocument(I, M);
  finally
    M.Free
  end;
end;

function JsonTextOrNull(const S: string): string;
begin
  if S = '' then
    Result := 'null'
  else
    Result := Q(S)
end;

function JsonPresentText(Present: Boolean; const S: string): string;
begin
  if Present then
    Result := Q(S)
  else
    Result := 'null'
end;

function JsonFontSource(Source: TRuneRibbonFontSource): string;
begin
  case Source of
    rfsPrivate:
      Result := '"private"';
    rfsSystem:
      Result := '"system"';
  else
    Result := 'null'
  end
end;

function JsonIntOrNull(Present: Boolean; Value: Integer): string;
begin
  if Present then
    Result := Number(Value)
  else
    Result := 'null'
end;

function JsonBoolOrNull(Present, Value: Boolean): string;
begin
  if Present then
    Result := Flag(Value)
  else
    Result := 'null'
end;

function JsonColor(const C: TRuneRibbonOptionalColor): string;
begin
  if C.HasValue then
    Result := Q(C.Color.Hex)
  else
    Result := 'null'
end;

function JsonIds(const IDs: TRuneRibbonIds): string;
var
  I: Integer;
begin
  Result := '[';
  for I := 0 to High(IDs) do
  begin
    if I <> 0 then
      Result := Result + ',';
    Result := Result + Q(IDs[I])
  end;
  Result := Result + ']'
end;

function JsonQatIds(const Qat: TRuneRibbonQat; OnlyPinned: Boolean): string;
var
  I: Integer;
  First: Boolean;
begin
  Result := '[';
  First := True;
  for I := 0 to High(Qat.Items) do
  begin
    if OnlyPinned and not Qat.Items[I].Pinned then
      Continue;
    if not First then
      Result := Result + ',';
    First := False;
    Result := Result + Q(Qat.Items[I].Id)
  end;
  Result := Result + ']'
end;

function JsonPosition(Present: Boolean; P: TRuneRibbonQatPosition): string;
begin
  if not Present then
    Exit('null');
  if P = rqpAbove then
    Result := '"above"'
  else
    Result := '"below"'
end;

procedure TGallery.TraceLine(const S: string);
var
  U: UTF8String;
begin
  if FTrace = nil then
    Exit;
  U := UTF8Encode(S + #10);
  FTrace.WriteBuffer(U[1], Length(U));
end;

procedure TGallery.TraceEvent(const E: TRuneRibbonEvent; const S: TRuneRibbonSnapshot);
var
  C: TRuneRibbonControl;
  Phase: string;
begin
  if FTrace = nil then
    Exit;
  if not S.TryControl(E.Id, C) then
    C.SelectedIndex := -1;
  case E.Phase of
    repPreview:
      Phase := 'preview';
    repCommit:
      Phase := 'commit';
    repRequest:
      Phase := 'request';
    repCancel:
      Phase := 'cancel';
  else
    Phase := ''
  end;
  TraceLine('RibbonEvent: {"event":' + Q(E.EventKind) + ',"id":' + Q(E.Id) + ',"kind":' + Q(E.Kind) + ',"value":' + JsonIntOrNull(E.HasValue, E.Value) + ',"phase":' + JsonTextOrNull(Phase) +
    ',"href":' + JsonTextOrNull(E.Href) + ',"generation":' + string(UIntToStr(E.Generation)) + ',"revision":' + string(UIntToStr(E.Revision)) + ',"callback":' + JsonTextOrNull(E.Callback) + ',"tag":'
    + JsonTextOrNull(E.Tag) + ',"text":' + JsonPresentText(E.HasText, E.Text) + ',"font_source":' + JsonFontSource(E.FontSource) + ',"snapshot_font_source":' + JsonFontSource(C.FontSource) +
    ',"item_id":' + JsonTextOrNull(E.ItemId) + ',"selected_index":' + JsonIntOrNull(E.SelectedIndex >= 0, E.SelectedIndex) + ',"snapshot_text":' + JsonPresentText(C.HasText, C.Text) +
    ',"snapshot_selected_id":' + JsonTextOrNull(C.SelectedItemId) + ',"snapshot_selected_index":' + JsonIntOrNull(C.SelectedIndex >= 0, C.SelectedIndex) + ',"snapshot_value":' +
    JsonIntOrNull(C.HasValue, C.Value) + ',"source":' + JsonTextOrNull(E.SourceName) + ',"source_id":' + JsonTextOrNull(E.SourceId) + ',"action":' + JsonTextOrNull(E.Action) + ',"color":' +
    JsonColor(E.Color) + ',"automatic":' + JsonBoolOrNull(E.HasAutomatic, E.Automatic) + ',"no_color":' + JsonBoolOrNull(E.HasNoColor, E.NoColor) + ',"snapshot_no_color":' +
    JsonBoolOrNull(C.HasCollection, C.Collection.NoColor) + ',"undo_ids":' + JsonIds(E.UndoIds) + ',"count":' + JsonIntOrNull(E.HasCount, E.Count) + ',"item_tag":' + JsonTextOrNull(E.ItemTag) +
    ',"pinned":' + JsonBoolOrNull(E.HasPinned, E.Pinned) + ',"position":' + JsonPosition(E.HasQatPosition, E.QatPosition) + ',"before_id":' + JsonTextOrNull(E.BeforeId) + ',"open":' +
    JsonBoolOrNull(E.HasOpen, E.Open) + ',"active_page":' + JsonTextOrNull(E.ActivePage) + ',"snapshot_color":' + JsonColor(C.Collection.Color) + ',"snapshot_automatic":' +
    JsonBoolOrNull(C.HasCollection, C.Collection.Automatic) + ',"snapshot_qat_position":' + JsonPosition(S.Qat.Present, S.Qat.Position) + ',"snapshot_qat_ids":' + JsonQatIds(S.Qat, False) +
    ',"snapshot_qat_pinned":' + JsonQatIds(S.Qat, True) + ',"snapshot_backstage_open":' + JsonBoolOrNull(S.Backstage.Present, S.Backstage.Open) + ',"snapshot_backstage_page":' +
    JsonTextOrNull(S.Backstage.ActivePage) + ',"snapshot_active_tab":' + JsonTextOrNull(S.ActiveTab) + ',"snapshot_revision":' + string(UIntToStr(S.Revision)) + '}');
end;

procedure TGallery.ConfigureMirror(const SourceId, TargetId: string);
begin
  Require((FTrace <> nil) and (SourceId <> '') and (TargetId <> '') and (SourceId <> TargetId), 'Mirror requires a trace and two different editor IDs');
  FMirrorFrom := SourceId;
  FMirrorTo := TargetId;
end;

procedure TGallery.ConfigureContext(const GroupId, TabId: string);
begin
  Require((FTrace <> nil) and (GroupId <> '') and (TabId <> '') and (GroupId <> TabId), 'Context probe requires a trace and group/tab IDs');
  FContextGroup := GroupId;
  FContextTab := TabId;
end;

procedure TGallery.UpdateDiagnosticContext(const E: TRuneRibbonEvent; var S: TRuneRibbonSnapshot);
var
  D: TRuneRibbonModelDelta;
  C, T: TRuneRibbonControl;
  ShowContext: Boolean;
begin
  if (FContextGroup = '') or (FSamples[FCurrent].Key <> '@file') or (E.EventKind <> 'ribbon_action') or (E.Kind <> 'button') or (E.Callback <> 'ToggleContext') then
    Exit;
  C := S.Control(FContextGroup);
  T := S.Control(FContextTab);
  Require((C.SurfaceKind = rskContextGroup) and (T.Kind = 'tab') and (T.Parent = C.Id), '--toggle-context requires the declared group and one of its own tabs');
  ShowContext := not C.Visible;
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, 1);
  D.Controls[0].Id := C.Id;
  D.Controls[0].Delta.Fields := [rrVisible];
  D.Controls[0].Delta.Visible := ShowContext;
  if ShowContext then
  begin
    Include(D.Fields, rmfActiveTab);
    D.ActiveTab := T.Id
  end;
  FRibbon.ApplyModelAt(D, E.Version);
  S := FRibbon.ReadState;
  C := S.Control(FContextGroup);
  TraceLine('RibbonOwner: {"event":"context_toggle","source_id":' + Q(E.Id) + ',"context_id":' + Q(C.Id) + ',"context_visible":' + Flag(C.Visible) + ',"active_tab":' + JsonTextOrNull(S.ActiveTab) +
    ',"generation":' + string(UIntToStr(S.Generation)) + ',"source_revision":' + string(UIntToStr(E.Revision)) + ',"revision":' + string(UIntToStr(S.Revision)) + '}');
end;

procedure TGallery.UpdateStudio(const E: TRuneRibbonEvent; var S: TRuneRibbonSnapshot);
var
  D: TRuneRibbonModelDelta;
  C: TRuneRibbonControl;
  Next: TStudioSurfaceDocument;
  BecomingVisible: Boolean;
  Operation, OldDoc: string;
  OldCount: Integer;
begin
  if (E.EventKind <> 'ribbon_action') or (FSamples[FCurrent].Key <> 'surfaces') then
    Exit;
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, 1);
  Next := FStudio;
  OldDoc := FStudio.State.Description;
  OldCount := FStudio.Count;
  if (E.Kind = 'button') and (E.Callback = 'TogglePictureTools') and ((E.Id = 'surface_show_picture') or (E.Id = 'surface_hide_picture')) then
  begin
    Operation := 'studio_context';
    BecomingVisible := E.Id = 'surface_show_picture';
    D.Controls[0].Id := 'surface_picture_tools';
    D.Controls[0].Delta.Fields := [rrVisible];
    D.Controls[0].Delta.Visible := BecomingVisible;
    if BecomingVisible then
    begin
      Include(D.Fields, rmfActiveTab);
      D.ActiveTab := 'surface_picture'
    end;
  end
  else if (E.SurfaceKind = rskColorPalette) and (E.Id = 'surface_ink') and (E.Callback = 'ChooseStudioInk') and (E.Phase = repRequest) and (E.SurfaceAction = rsaOtherColor) then
  begin
    // An explicit choice by this author, not an OS color dialog or a general XML handler.
    Operation := 'studio_ink';
    D.Controls[0].Id := E.Id;
    D.Controls[0].Delta.Fields := [rrCollection];
    D.Controls[0].Delta.Collection.Fields := [rcfColor];
    D.Controls[0].Delta.Collection.Data.Color := TRuneRibbonOptionalColor.Some(TRuneRibbonColor.FromHex('#8E3B63'));
  end
  else if (E.SurfaceKind = rskUndoList) and (E.Id = 'surface_undo') and (E.Phase = repCommit) then
  begin
    C := S.Control(E.Id);
    if (E.Callback = '') or (C.Callbacks.OnAction <> E.Callback) then
      Exit;
    Require(E.HasCount and (E.Count = Length(E.UndoIds)) and FStudio.TryUndo(C.Collection.Entries, E.UndoIds, Next), 'Undo request no longer matches the Studio document; nothing changed');
    Operation := 'studio_undo';
    SetLength(D.Controls, 2);
    D.Controls[0].Id := E.Id;
    D.Controls[0].Delta.Fields := [rrCollection];
    D.Controls[0].Delta.Collection.Fields := [rcfEntries];
    D.Controls[0].Delta.Collection.Data.Entries := Copy(C.Collection.Entries, E.Count, Next.Count);
    D.Controls[1].Id := 'surface_document';
    D.Controls[1].Delta.Fields := [rrLabel];
    D.Controls[1].Delta.LabelText := Next.State.Description;
  end
  else
    Exit;
  // No hidden application work in the renderer. If the event is stale both the Ribbon and journal stay at the prior version.
  FRibbon.ApplyModelAt(D, E.Version);
  FStudio := Next;
  S := FRibbon.ReadState;
  if FTrace <> nil then
    TraceLine('RibbonOwner: {"event":' + Q(Operation) + ',"source_id":' + Q(E.Id) + ',"generation":' + string(UIntToStr(S.Generation)) + ',"source_revision":' + string(UIntToStr(E.Revision)) +
      ',"revision":' + string(UIntToStr(S.Revision)) + ',"active_tab":' + JsonTextOrNull(S.ActiveTab) + ',"context_visible":' + Flag(S.Control('surface_picture_tools').Visible) + ',"old_document":' +
      Q(OldDoc) + ',"document":' + Q(FStudio.State.Description) + ',"previous_undo_count":' + Number(OldCount) + ',"undo_count":' + Number(FStudio.Count) + ',"ink":' +
      JsonColor(S.Control('surface_ink').Collection.Color) + '}');
end;

procedure TGallery.UpdateGadgetProgress(const E: TRuneRibbonEvent; const S: TRuneRibbonSnapshot);
var
  Target: string;
  I: Integer;
  Next, Span: Int64;
  C: TRuneRibbonControl;
  After: TRuneRibbonSnapshot;
begin
  // Only these two known buttons update their own in-memory indicator; hyperlinks
  // are always inert, including targets that look like executables or URLs.
  if (E.EventKind <> 'ribbon_action') or (E.Kind <> 'button') or (E.Callback <> 'MfcCommand') then
    Exit;
  if (E.Id = 'mfc_c6_p5_e3') and (E.Tag = '32926') then
    Target := 'mfc_c6_p5_e2'
  else if (E.Id = 'mfc_c6_p5_e7') and (E.Tag = '32928') then
    Target := 'mfc_c6_p5_e6'
  else
    Exit;
  for I := 0 to High(S.Controls) do
  begin
    C := S.Controls[I];
    if (C.Id <> Target) or (C.Kind <> 'progress') then
      Continue;
    if E.Tag = '32928' then
      FRibbon.SetIndeterminate(Target, not C.Indeterminate)
    else
    begin
      Span := Int64(C.Max) - Int64(C.Min);
      Next := Int64(C.Value) + (Span + 9) div 10;
      if C.Value = C.Max then
        Next := C.Min
      else if Next > C.Max then
        Next := C.Max;
      FRibbon.SetValue(Target, Integer(Next));
    end;
    if FTrace <> nil then
    begin
      After := FRibbon.ReadState;
      C := After.Control(Target);
      TraceLine('RibbonOwner: {"event":"progress_update","id":' + Q(Target) + ',"value":' + Number(C.Value) + ',"indeterminate":' + Flag(C.Indeterminate) + ',"revision":' +
        string(UIntToStr(After.Revision)) + '}');
    end;
    Exit;
  end;
end;

procedure TGallery.Action(const E: TRuneRibbonEvent);
var
  S: TRuneRibbonSnapshot;
  L, K: string;
  C: TRuneRibbonControl;
  N: Integer;
  D: TRuneRibbonDelta;
begin
  if (FCurrent < 0) or (E.Generation <> FLoadedGeneration) then
    Exit;
  if E.Phase in [repPreview, repCancel] then
  begin
    // Do not write to the Ribbon, churn history, or reread a large document on every
    // mouse move. Only an explicitly requested diagnostic trace takes a snapshot.
    if FTrace <> nil then
    begin
      S := FRibbon.ReadState;
      TraceEvent(E, S)
    end;
    if E.Phase = repCancel then
      L := 'Preview cancelled'
    else if E.HasValue then
      L := 'Preview ' + Number(E.Value)
    else if E.Kind = 'undoList' then
      L := 'Undo preview: ' + Number(E.Count)
    else if E.Color.HasValue then
      L := 'Color preview: ' + E.Color.Color.Hex
    else
      L := 'Preview ' + Clean(E.ItemId, 75);
    Put('Status', L + ' | ' + Clean(E.Id, 75) + ' (not committed)');
    Exit;
  end;
  S := FRibbon.ReadState;
  if E.Generation <> S.Generation then
    Exit; // late event from a previously loaded XML
  TraceEvent(E, S);
  Inc(FActions);
  UpdateDiagnosticContext(E, S);
  // Only an explicitly requested diagnostic on the caller's custom document.
  // It demonstrates a guarded owner write during a real native commit, not a second event.
  if (FMirrorFrom <> '') and (FSamples[FCurrent].Key = '@file') and (E.Id = FMirrorFrom) and (E.Phase = repCommit) and E.HasText then
  begin
    C := S.Control(FMirrorTo);
    Require(C.EditorKind = rekEdit, 'Mirror target must be an editBox');
    D := Default (TRuneRibbonDelta);
    D.Fields := [rrText];
    D.Text := E.Text;
    FRibbon.UpdateAt(FMirrorTo, D, E.Version);
    S := FRibbon.ReadState;
    C := S.Control(FMirrorTo);
    TraceLine('RibbonOwner: {"event":"editor_mirror","id":' + Q(FMirrorTo) + ',"source_id":' + Q(E.Id) + ',"text":' + Q(C.Text) + ',"generation":' + string(UIntToStr(S.Generation)) +
      ',"source_revision":' + string(UIntToStr(E.Revision)) + ',"revision":' + string(UIntToStr(S.Revision)) + '}');
  end;
  L := Clean(E.Id, 75) + ' | ' + Clean(E.Kind, 28);
  if E.Callback <> '' then
    L := L + ' | callback: ' + Clean(E.Callback, 75);
  if E.Tag <> '' then
    L := L + ' | ' + Clean(E.Tag, 64);
  if E.HasValue then
    L := L + ' | value=' + Number(E.Value);
  if E.SourceName <> '' then
    L := L + ' | from ' + Clean(E.SourceName, 30);
  if E.Color.HasValue then
    L := L + ' | ' + E.Color.Color.Hex;
  if (Length(E.UndoIds) > 0) then
    L := L + ' | undo requested: ' + Number(E.Count);
  if E.Action <> '' then
    L := L + ' | ' + Clean(E.Action, 40);
  if E.HasText then
    L := L + ' | text=' + Clean(E.Text, 90);
  if E.Href <> '' then
    L := L + ' | target (not opened): ' + Clean(E.Href, 70);
  if E.HasPressed then
    L := L + ' | pressed=' + Flag(E.Pressed);
  if E.SelectedIndex >= 0 then
    L := L + ' | item=' + Clean(E.ItemId, 52) + ' (#' + Number(E.SelectedIndex) + ')';
  N := FSamples[FCurrent].BuiltIn;
  // Only these literal, shipped demo IDs have application effects; custom XML
  // cannot invoke methods, save/open a user file or choose an executable.
  if FSamples[FCurrent].Key = 'surfaces' then
    UpdateStudio(E, S)
  else if FSamples[FCurrent].Key = 'icons' then
  begin
    if (E.Id = 'icons_cycle') and (E.Callback = 'ChangeIcon') then
    begin
      D := Default (TRuneRibbonDelta);
      D.Fields := [rrIcon, rrSize];
      C := S.Control('icons_preview');
      if C.Icon.Kind = rikFont then
      begin
        D.Icon := TRuneRibbonIcon.Svg(PreviewSvg);
        D.Size := rrsSmall;
        L := L + ' | preview=svg/small'
      end
      else
      begin
        D.Icon := TRuneRibbonIcon.Font(SignFamily, #$E00D);
        D.Size := rrsLarge;
        L := L + ' | preview=font/large'
      end;
      FRibbon.Update('icons_preview', D)
    end
    else if (E.Id = 'icons_clear') and (E.Callback = 'ClearIcon') then
    begin
      FRibbon.ClearIcon('icons_preview');
      L := L + ' | preview=none'
    end
    else if E.Callback = 'SetIconSize' then
    begin
      if E.Id = 'icons_small' then
        FRibbon.SetSize('icons_preview', rrsSmall)
      else if E.Id = 'icons_normal' then
        FRibbon.SetSize('icons_preview', rrsNormal)
      else if E.Id = 'icons_large' then
        FRibbon.SetSize('icons_preview', rrsLarge);
      L := L + ' | preview size=' + FRibbon.ReadControl('icons_preview').Size
    end;
  end
  else if FSamples[FCurrent].Key = 'mfc-gadgets' then
    UpdateGadgetProgress(E, S)
  else if N >= 0 then
  begin
    K := Keys[N];
    if (E.Id = K + '_lock') and (E.Callback = 'SetLocked') and E.HasPressed then
      FRibbon.SetEnabled(K + '_apply', not E.Pressed)
    else if (E.Id = K + '_details') and (E.Callback = 'ShowDetails') and E.HasPressed then
      FRibbon.SetVisible(K + '_detail_group', E.Pressed)
    else if (E.Id = K + '_reset') and (E.Callback = 'ResetSample') then
    begin
      OpenSample(FCurrent);
      AddHistory(L + ' | defaults restored');
      Exit
    end;
  end;
  ShowSummary(S);
  if S.TryControl(E.Id, C) then
    Put('Status', Clean(C.LabelText, 100) + ' | id: ' + Clean(E.Id, 80) + ' | enabled=' + Flag(C.Enabled) + ' | visible=' + Flag(C.Visible))
  else
    Put('Status', Clean(L, 220));
  AddHistory(L);
end;

procedure TGallery.Receive(const Name, Kind, Payload: string);
var
  I: Integer;
  K: string;
begin
  if HandleDemoTheme(FHost, Name, Kind) then
    Exit;
  if (Name = 'Samples') and (Kind = 'select') then
  begin
    K := KeyFromEvent(Payload);
    I := IndexOf(K);
    Require(I >= 0, 'Unknown selection key');
    if FCurrent <> I then
      OpenSample(I);
    Exit
  end;
  if Assigned(FRibbon) then
    FRibbon.HandleEvent(Name, Kind, Payload);
end;

procedure TGallery.Run(const Initial: string);
begin
  Require(IndexOf(Initial) >= 0, 'Unknown --sample: ' + Clean(Initial));
  OpenSample(IndexOf(Initial));
  CheckRuneWindow(rune_bridge_run_window(FHost, 'Ribbon Gallery - Delphi / Rune', 1080, 500));
end;

procedure TGallery.VerifyStudio;
var
  S: TRuneRibbonSnapshot;
  U: UTF8String;
  procedure Dispatch(const Id, Kind, Callback, More: string);
  begin
    S := FRibbon.ReadState;
    U := UTF8Encode('{"generation":' + string(UIntToStr(S.Generation)) + ',"revision":' + string(UIntToStr(S.Revision)) + ',"id":' + Q(Id) + ',"kind":' + Q(Kind) + ',"callback":' + Q(Callback) +
      More + '}');
    CheckRune('Studio owner selftest', rune_bridge_emit_test_event(FHost, 'Tools', 'ribbon_action', PAnsiChar(U)));
    S := FRibbon.ReadState;
    Require(FError = '', 'Studio callback failed: ' + FError);
  end;

begin
  S := FRibbon.ReadState;
  ValidateStudio(S);
  Require((FStudio.Count = 3) and (S.Control('surface_document').LabelText = 'Cover proof at (24, 12)'), 'Initial Studio document mismatch');
  Dispatch('surface_show_picture', 'button', 'TogglePictureTools', '');
  Require(S.ActiveTab = 'surface_picture', 'Studio context did not show');
  Dispatch('surface_hide_picture', 'button', 'TogglePictureTools', '');
  Require(S.ActiveTab = 'surface_home', 'Studio ordinary-tab fallback');
  Dispatch('surface_ink', 'colorPalette', 'ChooseStudioInk', ',"source":"control","phase":"request","action":"other_color"');
  Require(S.Control('surface_ink').Collection.Color.HasValue and (S.Control('surface_ink').Collection.Color.Color.Hex = '#8E3B63'), 'Owner color request not honored');
  Dispatch('surface_undo', 'undoList', S.Control('surface_undo').Callbacks.OnAction, ',"phase":"commit","count":2,"item_id":"surface_rename","undo_ids":["surface_move","surface_rename"]');
  Require((FStudio.State.Name = 'Untitled') and (FStudio.State.X = 0) and (FStudio.Count = 1) and (S.Control('surface_document').LabelText = 'Untitled at (0, 0)') and
    (Length(S.Control('surface_undo').Collection.Entries) = 1), 'Owner undo did not change both document and history');
  Dispatch('surface_undo', 'undoList', S.Control('surface_undo').Callbacks.OnAction, ',"phase":"commit","action":"apply_current","count":1,"item_id":"surface_create","undo_ids":["surface_create"]');
  Require(not FStudio.State.Present and (FStudio.Count = 0) and (S.Control('surface_document').LabelText = 'Blank document') and (Length(S.Control('surface_undo').Collection.Entries) = 0),
    'Owner primary undo did not restore blank document');
end;

procedure TGallery.VerifyIconSample;
var
  C, Original: TRuneRibbonControl;
  D: TRuneRibbonDelta;
  S, T: TRuneRibbonSnapshot;
  Failed: Boolean;
  U: UTF8String;
begin
  Require(FFontReady, FFontError);
  Original := FRibbon.ReadControl('icons_preview');
  Require((Original.Icon.Kind = rikFont) and (Original.Icon.FontFamily = SignFamily) and (Original.Icon.GlyphText = #$E000) and (Original.ButtonSize = rrsLarge),
    'Private PUA icon did not round-trip');
  C := FRibbon.ReadControl('icons_ligature');
  Require((C.Icon.Kind = rikFont) and (C.Icon.GlyphText = '1.1') and (C.ButtonSize = rrsSmall), 'Private ligature icon did not round-trip');
  C := FRibbon.ReadControl('icons_vector');
  Require((C.Icon.Kind = rikSvg) and (C.Icon.SvgText <> '') and (C.ButtonSize = rrsNormal), 'Inline SVG icon did not round-trip');
  S := FRibbon.ReadState;
  U := UTF8Encode('{"generation":' + string(UIntToStr(S.Generation)) + ',"revision":' + string(UIntToStr(S.Revision)) + ',"id":"icons_cycle","kind":"button","callback":"ChangeIcon","tag":""}');
  CheckRune('demo change icon', rune_bridge_emit_test_event(FHost, 'Tools', 'ribbon_action', PAnsiChar(U)));
  C := FRibbon.ReadControl('icons_preview');
  Require((C.Icon.Kind = rikSvg) and (C.ButtonSize = rrsSmall) and (C.LabelText = Original.LabelText) and (C.Callbacks.OnAction = Original.Callbacks.OnAction),
    'Delphi action did not change just icon and size');
  FRibbon.SetFontIcon('icons_preview', SignFamily, #$E00D);
  Require(FRibbon.ReadControl('icons_preview').Icon.GlyphText = #$E00D, 'Second registered PUA glyph missing');
  S := FRibbon.ReadState;
  Failed := False;
  try
    FRibbon.SetFontIcon('icons_preview', 'No such private gallery face', #$E000)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  T := FRibbon.ReadState;
  Require(Failed and (T.Revision = S.Revision) and (T.Control('icons_preview').Icon.GlyphText = #$E00D), 'Unregistered family was accepted or damaged the previous icon');
  FRibbon.ClearIcon('icons_preview');
  C := FRibbon.ReadControl('icons_preview');
  Require((C.Icon.Kind = rikNone) and (C.ImageMso = ''), 'Failed to clear private icon');
  D := Default (TRuneRibbonDelta);
  D.Fields := [rrImage];
  D.ImageMso := 'FileSave';
  FRibbon.Update('icons_preview', D);
  FRibbon.SetFontIcon('icons_preview', SignFamily, '1.1');
  C := FRibbon.ReadControl('icons_preview');
  Require((C.Icon.Kind = rikFont) and (C.ImageMso = ''), 'Private icon did not replace built-in');
end;

procedure TGallery.SelfTest(const Initial: string);
var
  I, J, H, BeforeCount: Integer;
  S, T: TRuneRibbonSnapshot;
  C: TRuneRibbonControl;
  K, Notes, Expected: string;
  M: TMemoryStream;
  Bad: UTF8String;
  Rejected: Boolean;
begin
  Require(IndexOf(Initial) >= 0, 'Unknown startup sample');
  Notes := ReadRuneEditJson(FHost, 'Notes');
  H := 0;
  for I := 0 to High(FSamples) do
  begin
    // Exercise the same selection ABI + callback as a clicked list row.
    if FSamples[I].Key = 'icons' then
      Require(FFontReady, FFontError);
    CheckRune('choose sample', rune_bridge_select_item(FHost, 'Samples', I));
    Require((FCurrent = I) and (FError = ''), 'Switch failed for ' + FSamples[I].Key + ': ' + FError);
    S := FRibbon.ReadState;
    if I = 0 then
    begin
      BeforeCount := FActions;
      CheckRune('gallery dark', rune_bridge_emit_test_event(FHost, 'ThemeDark', 'press', '{}'));
      Require(GetRuneTheme(FHost).Requested = rtmDark, 'Gallery cannot select dark');
      CheckRune('gallery light', rune_bridge_emit_test_event(FHost, 'ThemeLight', 'press', '{}'));
      Require(GetRuneTheme(FHost).Requested = rtmLight, 'Gallery cannot select light');
      CheckRune('gallery system', rune_bridge_emit_test_event(FHost, 'ThemeSystem', 'press', '{}'));
      T := FRibbon.ReadState;
      Require((GetRuneTheme(FHost).Requested = rtmSystem) and (S.Generation = T.Generation) and (S.Revision = T.Revision) and (BeforeCount = FActions) and (FCurrent = I) and
        (ReadRuneEditJson(FHost, 'Notes') = Notes), 'Appearance changed gallery state');
    end;
    Require((Length(S.Tabs) > 0) and (Length(S.Controls) >= Length(S.Tabs)), 'No ribbon content: ' + FSamples[I].Key);
    if S.ActiveTab <> '' then
      Require(S.Control(S.ActiveTab).Kind = 'tab', 'Invalid active tab');
    if FSamples[I].BuiltIn >= 0 then
    begin
      K := FSamples[I].Key;
      C := S.Control(K + '_preset');
      Require((C.SelectedIndex = 0) and (Length(C.Items) = 3), 'Missing owner presets');
      FRibbon.SelectItem(K + '_preset', C.Items[2].Id);
      Require(FRibbon.ReadControl(K + '_preset').SelectedIndex = 2, 'Owner cannot select preset');
      BeforeCount := FActions;
      S := FRibbon.ReadState;
      Expected := '{"generation":' + string(UIntToStr(S.Generation)) + ',"revision":' + string(UIntToStr(S.Revision)) + ',"id":' + Q(K + '_lock') +
        ',"kind":"toggleButton","callback":"SetLocked","pressed":true,"tag":""}';
      Bad := UTF8Encode(Expected);
      CheckRune('exercise owner callback', rune_bridge_emit_test_event(FHost, 'Tools', 'ribbon_action', PAnsiChar(Bad)));
      Require((FError = '') and (FActions = BeforeCount + 1) and not FRibbon.ReadControl(K + '_apply').Enabled, 'Owner lock action failed: ' + FError);
      Inc(H);
    end
    else if FSamples[I].Key = 'icons' then
      VerifyIconSample
    else if FSamples[I].Key = 'surfaces' then
      VerifyStudio
    else
    begin
      for J := 0 to High(S.Controls) do
      begin
        C := S.Controls[J];
        if (C.Kind <> 'button') and (C.Kind <> 'toggleButton') then
          Continue;
        BeforeCount := FActions;
        Expected := '{"generation":' + string(UIntToStr(S.Generation)) + ',"revision":' + string(UIntToStr(S.Revision)) + ',"id":' + Q(C.Id) + ',"kind":' + Q(C.Kind) + ',"callback":' +
          Q(C.Callbacks.OnAction) + ',"tag":""}';
        Bad := UTF8Encode(Expected);
        CheckRune('report generic callback', rune_bridge_emit_test_event(FHost, 'Tools', 'ribbon_action', PAnsiChar(Bad)));
        Require((FError = '') and (FActions = BeforeCount + 1) and (FRibbon.ReadState.Revision = S.Revision), 'Generic markup triggered an owner operation');
        Break;
      end;
    end;
    Output('PASS ' + FSamples[I].Key + ': ' + Number(Length(S.Tabs)) + ' tabs, ' + Number(Length(S.Controls)) + ' controls; ' + S.ActiveTab);
  end;
  Require(H = BuiltInCount, 'Missing bundled sample');
  M := TMemoryStream.Create;
  try
    Bad := '<customUI><ribbon>';
    M.WriteBuffer(Bad[1], Length(Bad));
    S := FRibbon.ReadState;
    Rejected := False;
    try
      LoadDocument(0, M)
    except
      on ERuneRibbonError do
        Rejected := True
    end;
    T := FRibbon.ReadState;
    Require(Rejected and (FCurrent = High(FSamples)) and (S.Generation = T.Generation) and (S.Revision = T.Revision), 'Failed import replaced the visible ribbon');
  finally
    M.Free
  end;
  Require(ReadRuneEditJson(FHost, 'Notes') = Notes, 'Switching replaced the neighboring editor');
  Output('PASS gallery: ' + Number(Length(FSamples)) + ' imports; picker, owner commands and transactional failure; one host');
end;

function DefaultDir: string;
var
  Base, Sub: string;
begin
  Base := ExtractFilePath(ExpandFileName(ParamStr(0)));
  Sub := PathIn(Base, 'ribbon-samples');
  if DirectoryExists(Sub) or not FileExists(PathIn(Base, Prefix + Keys[0] + '.xml')) then
    Result := Sub
  else
    Result := Base;
end;

var
  G: TGallery;
  Dir, Initial, Extra, Arg, Value, TracePath, FontFile, MirrorFrom, MirrorTo, ContextGroup, ContextTab: string;
  I: Integer;
  Testing, GotDir, GotSample, Help, PrintEvents: Boolean;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}SavedFloat: TRuneFpcFloatEnvironment; {$ENDIF}

begin
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}SavedFloat := EnterRuneFpcFloatEnvironment;
  try {$ENDIF}
    Testing := False;
    Help := False;
    GotDir := False;
    GotSample := False;
    PrintEvents := False;
    try
      Dir := DefaultDir;
      Initial := Keys[0];
      Extra := '';
      TracePath := '';
      FontFile := '';
      MirrorFrom := '';
      MirrorTo := '';
      ContextGroup := '';
      ContextTab := '';
      I := 1;
      while I <= ParamCount do
      begin
        Arg := ParamStr(I);
        if Arg = '--selftest' then
        begin
          Require(not Testing, 'Duplicate --selftest');
          Testing := True
        end
        else if Arg = '--events' then
          PrintEvents := True
        else if Arg = '--toggle-context' then
        begin
          Require((ContextGroup = '') and (I + 2 <= ParamCount), '--toggle-context requires two IDs once');
          ContextGroup := ParamStr(I + 1);
          ContextTab := ParamStr(I + 2);
          Inc(I, 2);
          Require((ContextGroup <> '') and (ContextTab <> '') and (ContextGroup <> ContextTab) and (Copy(ContextGroup, 1, 2) <> '--') and (Copy(ContextTab, 1, 2) <> '--'),
            'Invalid --toggle-context IDs');
        end
        else if Arg = '--mirror-edit' then
        begin
          Require((MirrorFrom = '') and (I + 2 <= ParamCount), '--mirror-edit requires exactly two IDs and may be specified once');
          MirrorFrom := ParamStr(I + 1);
          MirrorTo := ParamStr(I + 2);
          Inc(I, 2);
          Require((MirrorFrom <> '') and (MirrorTo <> '') and (MirrorFrom <> MirrorTo) and (Copy(MirrorFrom, 1, 2) <> '--') and (Copy(MirrorTo, 1, 2) <> '--'), 'Invalid --mirror-edit IDs');
        end
        else if (Arg = '--help') or (Arg = '-h') then
          Help := True
        else
        begin
          Require((Arg = '--samples-dir') or (Arg = '--sample') or (Arg = '--xml') or (Arg = '--trace') or (Arg = '--font'), 'Unknown argument: ' + Arg);
          Inc(I);
          Require((I <= ParamCount) and (ParamStr(I) <> ''), 'Missing value: ' + Arg);
          Value := ParamStr(I);
          if Arg = '--samples-dir' then
          begin
            Require(not GotDir, 'Duplicate --samples-dir');
            Dir := ExpandFileName(Value);
            GotDir := True
          end
          else if Arg = '--sample' then
          begin
            Require(not GotSample, 'Duplicate --sample');
            GotSample := True;
            Initial := Value
          end
          else if Arg = '--font' then
          begin
            Require(FontFile = '', 'Duplicate --font');
            FontFile := ExpandFileName(Value)
          end
          else if Arg = '--trace' then
          begin
            Require(TracePath = '', 'Duplicate --trace');
            TracePath := Value
          end
          else
          begin
            Require(Extra = '', 'Duplicate --xml');
            Extra := ExpandFileName(Value)
          end;
        end;
        Inc(I);
      end;
      if Help then
        Output('RuneRibbonGallery [--sample <key> | --xml <local RibbonX>] [--samples-dir <dir>] [--font <private RuSignsFont TTF>] [--events] [--trace <new absolute path>] [--mirror-edit <source-id> <target-id>] [--toggle-context <group-id> <tab-id>] [--selftest]')
      else
      begin
        Require(not(GotSample and (Extra <> '')), 'Use either --sample or --xml');
        if MirrorFrom <> '' then
          Require((TracePath <> '') and (Extra <> '') and not Testing, '--mirror-edit is only available with --trace and --xml in a real window');
        if ContextGroup <> '' then
          Require((TracePath <> '') and (Extra <> '') and not Testing, '--toggle-context is only available with --trace and --xml in a real window');
        if Extra <> '' then
          Initial := '@file';
        G := TGallery.Create(Dir, Extra, Initial, FontFile, PrintEvents);
        try
          if TracePath <> '' then
            G.OpenTrace(TracePath);
          if MirrorFrom <> '' then
            G.ConfigureMirror(MirrorFrom, MirrorTo);
          if ContextGroup <> '' then
            G.ConfigureContext(ContextGroup, ContextTab);
          if Testing then
            G.SelfTest(Initial)
          else
            G.Run(Initial)
        finally
          G.Free
        end;
      end;
    except
      on E: Exception do
      begin
        Output('FAIL ' + string(E.ClassName) + ': ' + string(E.Message));
{$IFNDEF FPC}
        if ParamCount = 0 then
          MessageBoxW(0, PWideChar(E.ClassName + ': ' + E.Message), 'Ribbon Gallery', MB_OK or MB_ICONERROR);
{$ENDIF}
        ExitCode := 1;
      end
    end;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)} finally
    LeaveRuneFpcFloatEnvironment(SavedFloat)
  end; {$ENDIF}

end.