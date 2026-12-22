unit RuneAtlasPresenter;

interface

uses System.SysUtils, RuneBridge, RuneEventDispatch, RuneAtlasDocument, RuneAtlasView, RuneControlsGallery, RuneEventGraphicsDemo;

type
  /// <summary>Delphi controller for the editable Field Atlas. Rune owns only presentation and input.</summary>
  TAtlasPresenter = class
  private type
    TPage = (apAtlas, apControls, apLayout, apFeatures);
  private
    FView: TAtlasForm;
    FHost: PRuneHost;
    FDispatch: TRuneDispatcher;
    FGallery: TControlsGallery;
    FEvents: TEventGraphicsDemo;
    FPage: TPage;
    FLayoutAccent: Boolean;
    FDoc: TAtlasDocument;
    FIndex: Integer;
    FDraft: TAtlasCard;
    FModified, FPending, FConfirming: Boolean;
    FApplyEnabled, FRevertEnabled: Boolean;
    FPath, FFile, FMessage, FAssets: string;
    procedure Bind;
    procedure SwitchPage(ARequestedPage: TPage);
    procedure SelectFeature(const APayload: string);
    procedure ToggleLayoutAccent;
    procedure Command(const Id: string);
    procedure RunCommand(const Id: string);
    procedure Changed(const Id, P: string);
    procedure Select(const P: string);
    procedure SetLabel(const Name: UTF8String; const Value: string);
    procedure Edit(const Name: UTF8String; const S: string);
    procedure Image(const Name: UTF8String; const Bytes: TBytes);
    procedure RefreshList;
    procedure Publish;
    procedure UpdatePendingButtons;
    procedure MarkPending;
    procedure Status(const S: string);
    procedure ClearPath;
    procedure UseDocument(D: TAtlasDocument; const Filename: string);
    function PermitDiscard: Boolean;
    function Filename(const Id: string; out NeedsOverwrite: Boolean): string;
    procedure Apply;
  public
    constructor Create(const Assets: string);
    destructor Destroy; override;
    procedure Run;
  end;

implementation

uses System.IOUtils, System.JSON, System.Types, System.Classes, System.StrUtils,
  Winapi.Windows, Winapi.CommDlg, RuneErrors, FmxToRuneJson,
  FMX.Types, FMX.Forms, FMX.TabControl, RuneControlsView, RuneInputGallery, RuneDataShowcase,
  RuneOverlayDemo, RuneEventGraphicsView, RuneDataNavigation, RuneDemoAppearance, RuneAtlasAppearance;

const
  Keys: array [0 .. 5] of string = ('alpine', 'dunes', 'tidal', 'midnight', 'mesa', 'polar');
  DraftChangedStatus = 'Draft changed. Apply keeps this card; Save as writes the collection.';

function IsOwnRuneWindow(H: HWND): Boolean;
var
  ClassName: array [0 .. 127] of Char;
  Pid: DWORD;
  Client: TRect;
begin
  Result := (H <> 0) and IsWindowVisible(H) and (GetWindowThreadProcessId(H, @Pid) = GetCurrentThreadId) and (Pid = GetCurrentProcessId) and (GetClassName(H, ClassName, Length(ClassName)) > 0) and
    (string(ClassName) = 'RuneWindow') and GetClientRect(H, Client) and not Client.IsEmpty;
end;

type
  PRuneWindowHandle = ^HWND;

function FindOwner(H: HWND; Param: LPARAM): BOOL; stdcall;
begin
  Result := True;
  if IsOwnRuneWindow(H) then
  begin
    PRuneWindowHandle(Param)^ := H;
    Result := False;
  end;
end;

function RuneOwner: HWND;
begin
  Result := GetActiveWindow;
  if IsOwnRuneWindow(Result) then
    Exit;
  // An inactive desktop or inactive main window legitimately has no active HWND.
  // Keep the dialog modal to our real Rune window; never adopt another process.
  Result := 0;
  EnumThreadWindows(GetCurrentThreadId, @FindOwner, LPARAM(@Result));
  if Result = 0 then
    raise EAtlasDocument.Create('The Rune window is not available for a dialog.');
end;

function WireCardKey(const Key: string): string;
begin
  // Domain keys may be supplied by another author. UI-only rows use a disjoint namespace.
  Result := 'card:' + Key;
end;

function Ask(const Msg: string): Boolean;
begin
  Result := MessageBoxW(RuneOwner, PChar(Msg), 'Field Atlas', MB_YESNO or MB_ICONQUESTION or MB_DEFBUTTON2) = IDYES
end;

function CloseQuery(Ctx: Pointer): Integer; cdecl;
begin
  try
    Result := Ord(TAtlasPresenter(Ctx).PermitDiscard);
  except
    Result := 0
  end; // exceptions must not cross Rust
end;

function Event(const P: string): TJSONObject;
var
  V: TJSONValue;
begin
  V := TJSONObject.ParseJSONValue(P, True, True);
  if not(V is TJSONObject) then
  begin
    V.Free;
    raise ERuneProtocolError.Create('Invalid Rune event');
  end;
  Result := TJSONObject(V);
end;

constructor TAtlasPresenter.Create(const Assets: string);
var
  Tree: UTF8String;
  InitialMessage: string;
  D: TAtlasDocument;
  GalleryView: TControlsView;
  Inputs: TInputGalleryFrame;
  Data: TDataShowcaseFrame;
  Overlays: TRuneOverlayDemoFrame;
  Events: TEventGraphicsView;
  procedure Mount(AFrame: TFrame; const AName: string; Page: TTabItem);
  begin
    AFrame.Name := AName;
    AFrame.Parent := Page;
    AFrame.Align := TAlignLayout.Contents;

  end;
begin
  inherited Create;
  FAssets := TPath.GetFullPath(Assets);
  FView := TAtlasForm.Create(nil);
  ConfigureRuneTabStrip(FView.FeatureTabs);
  FView.FeatureTabs.TabIndex := 0;
  GalleryView := TControlsView.Create(FView);
  // A Designer save may rename the frame root; keep the bridge ID stable.
  GalleryView.Name := 'ControlsPage';
  GalleryView.Parent := FView.PageHost;
  GalleryView.lstGallerySamples.ItemIndex := 0;
  // FMX exposes TListBoxItem.Enabled in code, not in the Designer stream.
  GalleryView.GalleryLocked.Enabled := False;
  GalleryView.Visible := False;
  Inputs := TInputGalleryFrame.Create(FView);
  Mount(Inputs, 'InputGalleryPage', FView.TabInputs);
  Data := TDataShowcaseFrame.Create(FView);
  Mount(Data, 'DataShowcasePage', FView.TabData);
  Overlays := TRuneOverlayDemoFrame.Create(FView);
  Mount(Overlays, 'OverlayShowcasePage', FView.TabOverlays);
  Events := TEventGraphicsView.Create(FView);
  Mount(Events, 'EventsPage', FView.TabEvents);
  FDispatch := TRuneDispatcher.Create(FView);
  FHost := rune_host_create(@RuneEventTrampoline, FDispatch);
  if FHost = nil then
    raise ERuneBridgeError.CreateStatus('create atlas host', RUNE_RUNTIME_ERROR);
  Tree := UTF8Encode(AtlasAppearanceTree(SerializeFormToRuneJson(FView, True)));
  CheckRune('load atlas design', rune_bridge_load_tree(FHost, PAnsiChar(Tree)));
  SyncDemoThemeButtons(FHost);
  // Seed the last published values from the accepted designer snapshot.
  FApplyEnabled := FView.btnApply.Enabled;
  FRevertEnabled := FView.btnRevert.Enabled;
  FMessage := FView.lblStatus.Text;
  Bind;
  FGallery := TControlsGallery.Create(FHost, FDispatch, FAssets);
  Inputs.Bind(FHost, FDispatch);
  Data.Bind(FHost, FDispatch);
  Overlays.Bind(FHost, FDispatch);
  FEvents := TEventGraphicsDemo.Create(FHost, FDispatch);
  InitialMessage := 'Sample collection. Select a card, change its title or image, then Save as.';
  try
    D := TAtlasDocument.Load(TPath.Combine(FAssets, 'sample.atlas.json'));
  except
    on E: Exception do
    begin
      InitialMessage := 'Sample unavailable: ' + E.Message;
      D := TAtlasDocument.Create;
      D.Add('Untitled');
    end
  end;
  UseDocument(D, '');
  Status(InitialMessage);
end;

destructor TAtlasPresenter.Destroy;
begin
  if FHost <> nil then
    rune_host_destroy(FHost);
  FDispatch.Free;
  FGallery.Free;
  FEvents.Free;
  FView.Free;
  FDoc.Free;
  inherited
end;

procedure TAtlasPresenter.Bind;
const
  Ids: array [0 .. 13] of string = ('btnNew', 'btnOpen', 'btnSave', 'btnImport', 'btnExport', 'btnApply', 'btnRevert', 'btnAdd', 'btnStudy0', 'btnStudy1', 'btnStudy2', 'btnStudy3', 'btnStudy4',
    'btnStudy5');
var
  Id: string;
  procedure Button(const Name: string);
  var
    CopyId: string;
  begin
    CopyId := Name;
    FDispatch.RegisterHandler(Name, 'press',
      procedure(const P: string)
      begin
        Command(CopyId)
      end);
  end;
  procedure Field(const Name: string);
  var
    CopyId: string;
  begin
    CopyId := Name;
    FDispatch.RegisterHandler(Name, 'change',
      procedure(const P: string)
      begin
        Changed(CopyId, P)
      end);
  end;

begin
  for Id in Ids do
    Button(Id);
  for Id in DemoThemeIds do Button(Id);
  Field('edtPath');
  Field('edtTitle');
  Field('edtCaption');
  Field('chkReady');
  FDispatch.RegisterHandler('lstCards', 'select',
    procedure(const P: string)
    begin
      Select(P)
    end);
  FDispatch.RegisterHandler('btnTabAtlas', 'press',
    procedure(const P: string)
    begin
      SwitchPage(apAtlas)
    end);
  FDispatch.RegisterHandler('btnTabControls', 'press',
    procedure(const P: string)
    begin
      SwitchPage(apControls)
    end);
  FDispatch.RegisterHandler('btnTabLayout', 'press',
    procedure(const P: string)
    begin
      SwitchPage(apLayout)
    end);
  FDispatch.RegisterHandler('btnTabFeatures', 'press',
    procedure(const P: string)
    begin
      SwitchPage(apFeatures)
    end);
  FDispatch.RegisterHandler('FeatureTabs', 'select', SelectFeature);
  FDispatch.RegisterHandler('btnLayoutAccent', 'press',
    procedure(const P: string)
    begin
      ToggleLayoutAccent
    end);
end;

procedure TAtlasPresenter.SwitchPage(ARequestedPage: TPage);
const
  Pages: array [TPage] of string = ('AtlasPage', 'ControlsPage', 'LayoutPage', 'FeaturesPage');
  Marks: array [TPage] of string = ('markTabAtlas', 'markTabControls', 'markTabLayout', 'markTabFeatures');
var
  Patch: TJSONArray;
  Page: TPage;
  Wire: UTF8String;
  procedure AddFlag(const AName: string; AVisible: Boolean);
  var
    Entry: TJSONObject;
  begin
    Entry := TJSONObject.Create;
    Patch.AddElement(Entry);
    Entry.AddPair('name', AName);
    Entry.AddPair('visible', TJSONBool.Create(AVisible));
  end;

begin
  if ARequestedPage = FPage then
    Exit;
  Patch := TJSONArray.Create;
  try
    for Page := Low(TPage) to High(TPage) do
    begin
      AddFlag(Pages[Page], Page = ARequestedPage);
      AddFlag(Marks[Page], Page = ARequestedPage);
    end;
    Wire := UTF8String(Patch.ToJSON);
  finally
    Patch.Free;
  end;
  CheckRune('switch demo page', rune_bridge_patch_visibility(FHost, PAnsiChar(Wire)));
  FPage := ARequestedPage;
end;

procedure TAtlasPresenter.SelectFeature(const APayload: string);
var Payload: TJSONObject; Key: string; I: Integer;
begin
  Payload := Event(APayload);
  try
    if not Payload.TryGetValue<string>('key', Key) then
      raise ERuneProtocolError.Create('Missing demo feature key');
    for I := 0 to FView.FeatureTabs.TabCount - 1 do
      if FView.FeatureTabs.Tabs[I].Name = Key then begin
        // Keep the hidden Delphi blueprint ready for re-serialization. Rune already switched pages.
        FView.FeatureTabs.TabIndex := I;
        Exit;
      end;
    raise ERuneProtocolError.Create('Unknown demo feature key');
  finally Payload.Free end;
end;

procedure TAtlasPresenter.ToggleLayoutAccent;
const
  Patches: array [Boolean] of UTF8String = ('[{"name":"LayoutStretchAlt","visible":false}]', '[{"name":"LayoutStretchAlt","visible":true}]');
var
  NextAccent: Boolean;
begin
  NextAccent := not FLayoutAccent;
  CheckRune('change layout rail color', rune_bridge_patch_visibility(FHost, PAnsiChar(Patches[NextAccent])));
  FLayoutAccent := NextAccent;
end;

procedure TAtlasPresenter.Status(const S: string);
begin
  if FMessage = S then
    Exit;
  SetLabel('lblStatus', S);
  FMessage := S;
end;

procedure TAtlasPresenter.SetLabel(const Name: UTF8String; const Value: string);
var
  S: UTF8String;
begin
  S := UTF8String(Value);
  CheckRune(string(Name), rune_bridge_push_text(FHost, PAnsiChar(Name), PAnsiChar(S)));
end;

procedure TAtlasPresenter.Edit(const Name: UTF8String; const S: string);
var
  J: TJSONObject;
  B: UTF8String;
begin
  J := TJSONObject.Create;
  try
    J.AddPair('rev', TJSONNumber.Create(0));
    J.AddPair('force', TJSONBool.Create(True));
    J.AddPair('reset_undo', TJSONBool.Create(True));
    J.AddPair('caret', TJSONNumber.Create(Length(S)));
    J.AddPair('text', TJSONString.Create(S));
    B := UTF8String(J.ToJSON);
  finally
    J.Free
  end;
  CheckRune(string(Name), rune_bridge_patch_edit(FHost, PAnsiChar(Name), PAnsiChar(B)));
end;

procedure TAtlasPresenter.Image(const Name: UTF8String; const Bytes: TBytes);
var
  Data: PByte;
begin
  Data := nil;
  if Length(Bytes) > 0 then
    Data := @Bytes[0];
  CheckRune(string(Name), rune_bridge_set_image_png(FHost, PAnsiChar(Name), Data, Length(Bytes)));
end;

procedure TAtlasPresenter.ClearPath;
begin
  FPath := '';
  Edit('edtPath', '');
end;

procedure TAtlasPresenter.RefreshList;
var
  A: TJSONArray;
  O: TJSONObject;
  I, Ready: Integer;
  Row: TAtlasCard;
  Bytes: UTF8String;
begin
  A := TJSONArray.Create;
  Ready := 0;
  try
    for I := 0 to FDoc.Count - 1 do
    begin
      Row := FDoc[I];
      O := TJSONObject.Create;
      A.AddElement(O);
      O.AddPair('key', WireCardKey(Row.Key));
      O.AddPair('text', Row.Title);
      if Row.Ready then
      begin
        Inc(Ready);
        O.AddPair('detail', 'Print ready');
      end
      else
        O.AddPair('detail', 'In progress');
      O.AddPair('selected', TJSONBool.Create(I = FIndex));
    end;
    O := TJSONObject.Create;
    A.AddElement(O);
    O.AddPair('key', '::atlas-index-footer');
    O.AddPair('text', 'End of index');
    O.AddPair('enabled', TJSONBool.Create(False));
    Bytes := UTF8String(A.ToJSON);
  finally
    A.Free
  end;
  CheckRune('list', rune_bridge_patch_list_items(FHost, 'lstCards', PAnsiChar(Bytes)));
  SetLabel('lblCount', IntToStr(FDoc.Count) + ' cards');
  SetLabel('lblProgress', Format('%d / %d ready', [Ready, FDoc.Count]));
  CheckRune('progress', rune_bridge_set_value(FHost, 'progressReady', Ready / FDoc.Count));
end;

procedure TAtlasPresenter.Publish;
begin
  RefreshList;
  Edit('edtTitle', FDraft.Title);
  Edit('edtCaption', FDraft.Caption);
  CheckRune('checked', rune_bridge_set_value(FHost, 'chkReady', Ord(FDraft.Ready)));
  Image('imgCard', FDraft.Png);
  Image('imgMini', FDraft.Png);
  SetLabel('lblCard', FDraft.Title);
  SetLabel('lblCaption', FDraft.Caption);
  UpdatePendingButtons;
end;

procedure TAtlasPresenter.UpdatePendingButtons;
begin
  // Each flag describes the last successful bridge write, not just the desired
  // draft state. A later publish or rollback can repair a partial update.
  if FApplyEnabled <> FPending then
  begin
    CheckRune('apply', rune_bridge_set_enabled(FHost, 'btnApply', Ord(FPending)));
    FApplyEnabled := FPending;
  end;
  if FRevertEnabled <> FPending then
  begin
    CheckRune('revert', rune_bridge_set_enabled(FHost, 'btnRevert', Ord(FPending)));
    FRevertEnabled := FPending;
  end;
end;

procedure TAtlasPresenter.MarkPending;
begin
  FPending := True;
  UpdatePendingButtons;
end;

procedure TAtlasPresenter.Changed(const Id, P: string);
var
  J: TJSONObject;
  Value: string;
begin
  J := Event(P);
  try
    if Id = 'chkReady' then
      FDraft.Ready := J.GetValue<Boolean>('checked')
    else
    begin
      Value := J.GetValue<string>('text');
      if Id = 'edtPath' then
      begin
        FPath := Value;
        Exit
      end;
      if Id = 'edtTitle' then
      begin
        FDraft.Title := Value;
        SetLabel('lblCard', Value)
      end
      else
      begin
        FDraft.Caption := Value;
        SetLabel('lblCaption', Value)
      end;
    end;
  finally
    J.Free
  end;
  MarkPending;
  Status(DraftChangedStatus);
end;

procedure TAtlasPresenter.Select(const P: string);
var
  J: TJSONObject;
  I: Integer;
begin
  J := Event(P);
  try
    for I := 0 to FDoc.Count - 1 do
      if WireCardKey(FDoc[I].Key) = J.GetValue<string>('key') then
      begin
        if I = FIndex then
          Exit;
        if FPending then
        begin
          RefreshList;
          Status('Apply or revert the current card before selecting another.');
          Exit
        end;
        FIndex := I;
        FDraft := FDoc[I];
        Publish;
        Status('Selected: ' + FDraft.Title);
        Exit
      end;
  finally
    J.Free
  end;
end;

procedure TAtlasPresenter.UseDocument(D: TAtlasDocument; const Filename: string);
var
  Previous: TAtlasDocument;
  OldDraft: TAtlasCard;
  OldIndex: Integer;
  OldFilename: string;
  WasPending, WasModified: Boolean;
begin
  // Takes ownership of D, including on failure. Do not lose an edited atlas if
  // the new card or a bridge update fails after part of the view was published.
  Previous := FDoc;
  OldDraft := FDraft;
  OldIndex := FIndex;
  OldFilename := FFile;
  WasPending := FPending;
  WasModified := FModified;
  try
    if (D = nil) or (D.Count = 0) then
      raise EAtlasDocument.Create('An atlas must contain at least one card.');
    FDoc := D;
    FIndex := 0;
    FDraft := D[0];
    FFile := Filename;
    FPending := False;
    FModified := False;
    Publish;
  except
    FDoc := Previous;
    FDraft := OldDraft;
    FIndex := OldIndex;
    FFile := OldFilename;
    FPending := WasPending;
    FModified := WasModified;
    D.Free;
    if Previous <> nil then
      Publish;
    raise;
  end;
  Previous.Free;
end;

procedure TAtlasPresenter.Apply;
begin
  FDoc.Update(FIndex, FDraft);
  FPending := False;
  FModified := True;
  Publish;
  Status('Applied to collection. Save as to write the atlas.');
end;

function TAtlasPresenter.PermitDiscard: Boolean;
begin
  if not(FPending or FModified) then
    Exit(True);
  if FConfirming then
    Exit(False);
  FConfirming := True;
  try
    Result := Ask('Discard unsaved changes to this atlas?');
  finally
    FConfirming := False
  end;
end;

function TAtlasPresenter.Filename(const Id: string; out NeedsOverwrite: Boolean): string;
var
  O: TOpenFilenameW;
  Buf: TArray<Char>;
  Filter, Ext, Title: string;
  Saving, OK: Boolean;
  Err: DWORD;
begin
  NeedsOverwrite := False;
  Saving := (Id = 'btnSave') or (Id = 'btnExport');
  if (Id = 'btnImport') or (Id = 'btnExport') then
  begin
    Filter := 'PNG image (*.png)'#0'*.png'#0#0;
    Ext := 'png'
  end
  else
  begin
    Filter := 'Field Atlas (*.atlas.json)'#0'*.atlas.json'#0#0;
    Ext := 'atlas.json'
  end;
  if Trim(FPath) <> '' then
  begin
    Result := ExpandFileName(Trim(FPath));
    NeedsOverwrite := Saving and TFile.Exists(Result);
  end
  else
  begin
    SetLength(Buf, 32768);
    if (Id = 'btnSave') and (FFile <> '') then
      StringToWideChar(FFile, PChar(Buf), Length(Buf));
    FillChar(O, SizeOf(O), 0);
    O.lStructSize := SizeOf(O);
    O.hwndOwner := RuneOwner;
    O.lpstrFilter := PChar(Filter);
    O.nFilterIndex := 1;
    O.lpstrFile := PChar(Buf);
    O.nMaxFile := Length(Buf);
    O.lpstrDefExt := PChar(Ext);
    if Id = 'btnSave' then
      Title := 'Save atlas as'
    else if Id = 'btnOpen' then
      Title := 'Open atlas'
    else if Id = 'btnImport' then
      Title := 'Import a PNG'
    else
      Title := 'Export current view';
    O.lpstrTitle := PChar(Title);
    O.Flags := OFN_EXPLORER or OFN_NOCHANGEDIR or OFN_PATHMUSTEXIST or OFN_HIDEREADONLY;
    if Saving then
    begin
      O.Flags := O.Flags or OFN_OVERWRITEPROMPT;
      OK := GetSaveFileNameW(O)
    end
    else
    begin
      O.Flags := O.Flags or OFN_FILEMUSTEXIST;
      OK := GetOpenFileNameW(O)
    end;
    if not OK then
    begin
      Err := CommDlgExtendedError;
      if Err <> 0 then
        raise EAtlasDocument.CreateFmt('Windows file chooser error %d.', [Err]);
      Exit('')
    end;
    Result := PChar(Buf);
  end;
  if not EndsText('.' + Ext, Result) then
    raise EAtlasDocument.Create('Expected a file ending in .' + Ext);
  if Saving and StartsText(IncludeTrailingPathDelimiter(FAssets), Result) then
    raise EAtlasDocument.Create('Choose a destination outside the bundled samples.');
end;

procedure TAtlasPresenter.Command(const Id: string);
begin
  try
    RunCommand(Id);
  except
    on E: Exception do
      Status('Not completed: ' + E.Message);
  end;
end;

procedure TAtlasPresenter.RunCommand(const Id: string);
var
  Path: string;
  Data: TBytes;
  NewDoc: TAtlasDocument;
  Prev: TAtlasCard;
  NeedsOverwrite: Boolean;
  I: Integer;
  Dest: UTF8String;
begin
  if HandleDemoTheme(FHost,Id,'press') then Exit;
  if Id = 'btnNew' then
  begin
    if not PermitDiscard then
      Exit;
    NewDoc := TAtlasDocument.Create;
    NewDoc.Add('Untitled');
    UseDocument(NewDoc, '');
    ClearPath;
    Status('New atlas. Import a PNG or choose a study below.');
    Exit
  end;
  if Id = 'btnAdd' then
  begin
    if FPending then
    begin
      Status('Apply or revert the draft before adding a card.');
      Exit
    end;
    FIndex := FDoc.Add('New card ' + IntToStr(FDoc.Count + 1));
    FDraft := FDoc[FIndex];
    FModified := True;
    Publish;
    Status('New card added. Edit the title and import an illustration.');
    Exit
  end;
  if Id = 'btnApply' then
  begin
    Apply;
    Exit
  end;
  if Id = 'btnRevert' then
  begin
    FDraft := FDoc[FIndex];
    FPending := False;
    Publish;
    Status('Draft reverted.');
    Exit
  end;
  if StartsText('btnStudy', Id) then
  begin
    I := StrToInt(Copy(Id, 9, 2));
    Data := ReadLimited(TPath.Combine(FAssets, Keys[I] + '.png'), MaxPngBytes);
    ValidateAtlasPng(Data);
    FDraft.Png := Data;
    Image('imgCard', Data);
    Image('imgMini', Data);
    MarkPending;
    Status(DraftChangedStatus);
    Exit
  end;
  Path := Filename(Id, NeedsOverwrite);
  if Path = '' then
  begin
    Status('Cancelled. No changes were made.');
    Exit
  end;
  if NeedsOverwrite and not Ask('Replace ' + ExtractFileName(Path) + '?') then
    Exit;
  if Id = 'btnOpen' then
  begin
    NewDoc := TAtlasDocument.Load(Path);
    if not PermitDiscard then
    begin
      NewDoc.Free;
      Exit
    end;
    UseDocument(NewDoc, Path);
    ClearPath;
    Status('Opened ' + ExtractFileName(Path));
    Exit
  end;
  if Id = 'btnImport' then
  begin
    Data := ReadLimited(Path, MaxPngBytes);
    ValidateAtlasPng(Data);
    FDraft.Png := Data;
    Image('imgCard', Data);
    Image('imgMini', Data);
    MarkPending;
    ClearPath;
    Status('Imported ' + ExtractFileName(Path) + '. Apply or Save as to keep it.');
    Exit
  end;
  if Id = 'btnSave' then
  begin
    Prev := FDoc[FIndex];
    FDoc.Update(FIndex, FDraft);
    try
      FDoc.SaveAs(Path);
    except
      FDoc.Update(FIndex, Prev);
      raise
    end;
    FFile := Path;
    FPending := False;
    FModified := False;
    Publish;
    ClearPath;
    Status('Saved ' + ExtractFileName(Path));
    Exit
  end;
  if Id = 'btnExport' then
  begin
    Dest := UTF8String(Path);
    CheckRune('export snapshot', rune_bridge_render_headless_png(FHost, FView.ClientWidth, FView.ClientHeight, PAnsiChar(Dest)));
    ClearPath;
    Status('Exported design-size snapshot: ' + ExtractFileName(Path));
    Exit
  end;
end;

procedure TAtlasPresenter.Run;
var
  Title: UTF8String;
  Code: Integer;
begin
  Title := UTF8String(FView.Caption);
  Code := rune_bridge_run_window_checked(FHost, PAnsiChar(Title), FView.ClientWidth, FView.ClientHeight, @CloseQuery, Self);
  FDispatch.CheckCallbackError;
  CheckRuneWindow(Code);
end;

end.
