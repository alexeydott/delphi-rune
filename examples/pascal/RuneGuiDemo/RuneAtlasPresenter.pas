// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAtlasPresenter;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, RuneRibbon, RuneAtlasRibbon, RuneInputGallery, RuneDataShowcase, RuneFieldLab, RuneObservatory, RuneBridge, RuneEventDispatch, RuneAtlasDocument, RuneAtlasView,
  RuneControlsGallery, RuneEventGraphicsDemo;

type
  /// <summary>Delphi controller for the editable Field Atlas. Rune owns only presentation and input.</summary>
  TAtlasPresenter = class
  private type
    TPage = (apAtlas, apControls, apLayout, apFeatures);
  private
    FView: TAtlasForm;
    FHost: PRuneHost;
    FDispatch: TRuneDispatcher;
    FRibbon: TAtlasRibbon;
    FInputs: TInputGalleryFrame;
    FData: TDataShowcaseFrame;
    FFieldLab: TFieldLabFrame;
    FObservatory: TObservatoryFrame;
    FObservatorySelected: Boolean;
    FTrace: TStream;
    FGallery: TControlsGallery;
    FEvents: TEventGraphicsDemo;
    FPage: TPage;
    FLayoutAccent, FManualWidthKnown: Boolean;
    FIndexRatio, FProofRatio, FManualIndex, FManualProof: Single;
    FWorkingView: string;
    FDoc: TAtlasDocument;
    FIndex: Integer;
    FDraft: TAtlasCard;
    FModified, FPending, FConfirming: Boolean;
    FPublishedPending: Boolean;
    FPath, FFile, FMessage, FAssets: string;
    procedure Bind;
    procedure UpdateSheetTools(const Key: string);
    procedure RibbonEvent(const E: TRuneRibbonEvent);
    procedure TraceEvent(const E: TRuneRibbonEvent);
    procedure ShowSheet(const Key: string);
    procedure ReplaceArtwork(const Bytes: TBytes);
    procedure SetWorkspace(const Key: string);
    procedure SplitMoved(First: Boolean; const Payload: string);
    procedure FileFeedback(const Text: string);
    procedure CloseFile;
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
    constructor Create(const Assets: string; Trace: TStream = nil);
    destructor Destroy; override;
    /// <summary>Check both actual packaged worksheets, native controls and document isolation without opening a window.</summary>
    procedure VerifyWorksheets;
    procedure Run;
  end;

implementation

uses System.IOUtils, System.JSON, System.Types, System.StrUtils, RuneTheme, RuneRibbonFmx,
  Winapi.Windows, Winapi.CommDlg, RuneErrors, FmxToRuneJson,
  FMX.Types, FMX.Forms, FMX.TabControl, RuneControlsView,
  RuneOverlayDemo, RuneEventGraphicsView, RuneDataNavigation, RuneDemoAppearance, RuneAtlasAppearance, RuneFieldLabChecks, RuneObservatoryChecks;

const
  DraftChangedStatus = 'The draft has changed. Apply updates this card; Save As writes the collection to disk.';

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

constructor TAtlasPresenter.Create(const Assets: string; Trace: TStream);
var
  Tree: UTF8String;
  InitialMessage: string;
  D: TAtlasDocument;
  GalleryView: TControlsView;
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
  FTrace := Trace;
  FAssets := TPath.GetFullPath(Assets);
  FView := TAtlasForm.Create(nil);
  // TVertScrollBox.TagString is public, not a streamed RAD 23 published property.
  FView.Inspector.TagString := 'rune-fmx/scroll-width';
  ConfigureRuneRibbon(FView.AtlasRibbon);
  ConfigureRuneSplitPane(FView.Workspace, 0.18, sdHorizontal, 'Index and document');
  ConfigureRuneSplitPane(FView.ProofInspector, 0.70, sdHorizontal, 'Proof and editor');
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
  FInputs := TInputGalleryFrame.Create(FView);
  Mount(FInputs, 'InputGalleryPage', FView.TabInputs);
  FData := TDataShowcaseFrame.Create(FView);
  Mount(FData, 'DataShowcasePage', FView.TabData);
  Overlays := TRuneOverlayDemoFrame.Create(FView);
  Mount(Overlays, 'OverlayShowcasePage', FView.TabOverlays);
  Events := TEventGraphicsView.Create(FView);
  Mount(Events, 'EventsPage', FView.TabEvents);
  FFieldLab := TFieldLabFrame.Create(FView);
  Mount(FFieldLab, 'FieldLabPage', FView.TabFieldLab);
  FObservatory := TObservatoryFrame.Create(FView);
  FObservatory.Configure(FAssets);
  Mount(FObservatory, 'ObservatoryPage', FView.TabObservatory);
  FDispatch := TRuneDispatcher.Create(FView);
  FHost := rune_host_create(@RuneEventTrampoline, FDispatch);
  if FHost = nil then
    raise ERuneBridgeError.CreateStatus('create atlas host', RUNE_RUNTIME_ERROR);
  Tree := UTF8Encode(AtlasAppearanceTree(SerializeFormToRuneJson(FView, True)));
  CheckRune('load atlas design', rune_bridge_load_tree(FHost, PAnsiChar(Tree)));
  FRibbon := TAtlasRibbon.Create(FHost, 'AtlasRibbon');
  FRibbon.LoadAssets(FAssets);
  FIndexRatio := 0.18;
  FProofRatio := 0.70;
  FWorkingView := 'balanced';
  FRibbon.PublishTheme(GetRuneTheme(FHost).Requested);
  FMessage := FView.lblStatus.Text;
  Bind;
  FGallery := TControlsGallery.Create(FHost, FDispatch, FAssets);
  FInputs.Bind(FHost, FDispatch);
  FData.Bind(FHost, FDispatch);
  FFieldLab.Bind(FHost, FDispatch, FRibbon, FTrace);
  FObservatory.Bind(FHost, FDispatch, FRibbon, FTrace);
  Overlays.Bind(FHost, FDispatch);
  FEvents := TEventGraphicsDemo.Create(FHost, FDispatch);
  InitialMessage := 'Sample atlas. Select a card to edit its title or illustration.';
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
  FRibbon.Free;
  FDispatch.Free;
  FGallery.Free;
  FEvents.Free;
  FView.Free;
  FDoc.Free;
  inherited
end;

procedure TAtlasPresenter.Bind;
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
  FRibbon.OnAction := RibbonEvent;
  FRibbon.OnChange := RibbonEvent;
  FRibbon.OnNavigation := RibbonEvent;
  FRibbon.BindTo(FDispatch);
  Field('edtPath');
  Field('edtTitle');
  Field('edtCaption');
  Field('chkReady');
  FDispatch.RegisterHandler('lstCards', 'select',
    procedure(const P: string)
    begin
      Select(P)
    end);
  FDispatch.RegisterHandler('FeatureTabs', 'select', SelectFeature);
  FDispatch.RegisterHandler('Workspace', 'split',
    procedure(const P: string)
    begin
      SplitMoved(True, P)
    end);
  FDispatch.RegisterHandler('ProofInspector', 'split',
    procedure(const P: string)
    begin
      SplitMoved(False, P)
    end);
end;

procedure TAtlasPresenter.SwitchPage(ARequestedPage: TPage);
const
  Pages: array [TPage] of string = ('AtlasPage', 'ControlsPage', 'LayoutPage', 'FeaturesPage');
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
    end;
    Wire := UTF8String(Patch.ToJSON);
  finally
    Patch.Free;
  end;
  if (FPage = apFeatures) and FObservatorySelected and (ARequestedPage <> apFeatures) then
    FObservatory.Leave;
  CheckRune('switch demo page', rune_bridge_patch_visibility(FHost, PAnsiChar(Wire)));
  if (FPage = apAtlas) <> (ARequestedPage = apAtlas) then
    FRibbon.SetContextVisible('pictureTools', ARequestedPage = apAtlas);
  FPage := ARequestedPage;
end;

procedure TAtlasPresenter.SelectFeature(const APayload: string);
var
  Payload: TJSONObject;
  Key: string;
  I: Integer;
begin
  Payload := Event(APayload);
  try
    if not Payload.TryGetValue<string>('key', Key) then
      raise ERuneProtocolError.Create('Missing demo feature key');
    for I := 0 to FView.FeatureTabs.TabCount - 1 do
      if FView.FeatureTabs.Tabs[I].Name = Key then
      begin
        // Keep the hidden Delphi blueprint ready for re-serialization. Rune already switched pages.
        UpdateSheetTools(Key);
        FView.FeatureTabs.TabIndex := I;
        FRibbon.SelectItem('featureSheet', Key);
        Exit;
      end;
    raise ERuneProtocolError.Create('Unknown demo feature key');
  finally
    Payload.Free
  end;
end;

procedure TAtlasPresenter.FileFeedback(const Text: string);
var
  D: TRuneRibbonModelDelta;
  I: Integer;
  Brief: string;
const
  Ids: array [0 .. 1] of string = ('fileFeedback', 'mediaFeedback');
begin
  // File owns a modal scope; the same feedback must also be visible from any ordinary QAT tab.
  Status(Text);
  Brief := Copy(Text, 1, 240);
  if (Brief <> '') and (Ord(Brief[Length(Brief)]) >= $D800) and (Ord(Brief[Length(Brief)]) <= $DBFF) then
    SetLength(Brief, Length(Brief) - 1);
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, Length(Ids));
  for I := 0 to High(Ids) do
    with D.Controls[I] do
    begin
      Id := Ids[I];
      Delta.Fields := [rrLabel];
      Delta.LabelText := Brief;
    end;
  FRibbon.ApplyModel(D);
end;

procedure TAtlasPresenter.CloseFile;
var
  D: TRuneRibbonModelDelta;
begin
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfBackstageOpen];
  D.BackstageOpen := False;
  FRibbon.ApplyModel(D);
end;

procedure TAtlasPresenter.UpdateSheetTools(const Key: string);
const
  Groups: array [0 .. 3] of string = ('observatoryActions', 'fieldActions', 'sheetTools', 'motion');
var
  ShowRich: Boolean;
  D: TRuneRibbonModelDelta;
  I: Integer;
begin
  ShowRich := Key = 'TabObservatory';
  if ShowRich = FObservatorySelected then
    Exit;
  if not ShowRich then
    FObservatory.Leave;
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, Length(Groups));
  for I := Low(Groups) to High(Groups) do
  begin
    D.Controls[I].Id := Groups[I];
    D.Controls[I].Delta.Fields := [rrVisible];
    D.Controls[I].Delta.Visible := (I = 0) = ShowRich;
  end;
  FRibbon.ApplyModel(D);
  FObservatorySelected := ShowRich;
end;

procedure TAtlasPresenter.ShowSheet(const Key: string);
var
  I: Integer;
begin
  for I := 0 to FView.FeatureTabs.TabCount - 1 do
    if FView.FeatureTabs.Tabs[I].Name = Key then
    begin
      if FView.FeatureTabs.TabIndex <> I then
      begin
        SetRuneActiveTab(FHost, 'FeatureTabs', Key);
        FView.FeatureTabs.TabIndex := I;
      end;
      UpdateSheetTools(Key);
      if FRibbon.ReadControl('featureSheet').SelectedItemId <> Key then
        FRibbon.SelectItem('featureSheet', Key);
      Exit;
    end;
  raise ERuneProtocolError.Create('Unknown Atlas worksheet: ' + Key);
end;

procedure TAtlasPresenter.SetWorkspace(const Key: string);
var
  IndexRatio, ProofRatio: Single;
begin
  IndexRatio := 0.18;
  ProofRatio := 0.70;
  if Key = 'indexOnly' then
    IndexRatio := 1
  else if Key = 'proofOnly' then
  begin
    IndexRatio := 0;
    ProofRatio := 1
  end
  else if Key = 'inspectorOnly' then
  begin
    IndexRatio := 0;
    ProofRatio := 0
  end
  else if (Key = 'custom') and FManualWidthKnown then
  begin
    IndexRatio := FManualIndex;
    ProofRatio := FManualProof
  end
  else if Key <> 'balanced' then
    raise ERuneProtocolError.Create('Unknown Atlas pane: ' + Key);
  try
    if FIndexRatio <> IndexRatio then
      SetRuneSplitRatio(FHost, 'Workspace', IndexRatio);
    if FProofRatio <> ProofRatio then
      SetRuneSplitRatio(FHost, 'ProofInspector', ProofRatio);
  except
    SetRuneSplitRatio(FHost, 'Workspace', FIndexRatio);
    SetRuneSplitRatio(FHost, 'ProofInspector', FProofRatio);
    FRibbon.SelectItem('workingView', FWorkingView);
    raise;
  end;
  FIndexRatio := IndexRatio;
  FProofRatio := ProofRatio;
  FWorkingView := Key;
end;

procedure TAtlasPresenter.SplitMoved(First: Boolean; const Payload: string);
var
  J: TJSONObject;
  Ratio: Single;
  Key: string;
  Items: TRuneRibbonItems;
  I: Integer;
const
  Epsilon = 0.0001;
begin
  J := Event(Payload);
  try
    Ratio := J.GetValue<Double>('ratio')
  finally
    J.Free
  end;
  if not((Ratio >= 0) and (Ratio <= 1)) then
    raise ERuneProtocolError.Create('Invalid Atlas splitter position');
  if First then
    FIndexRatio := Ratio
  else
    FProofRatio := Ratio;
  if Abs(FIndexRatio - 1) < Epsilon then
    Key := 'indexOnly'
  else if (FIndexRatio < Epsilon) and (Abs(FProofRatio - 1) < Epsilon) then
    Key := 'proofOnly'
  else if (FIndexRatio < Epsilon) and (FProofRatio < Epsilon) then
    Key := 'inspectorOnly'
  else if (Abs(FIndexRatio - 0.18) < Epsilon) and (Abs(FProofRatio - 0.70) < Epsilon) then
    Key := 'balanced'
  else
    Key := 'custom';
  if Key = 'custom' then
  begin
    FManualIndex := FIndexRatio;
    FManualProof := FProofRatio;
    if not FManualWidthKnown then
    begin
      Items := FRibbon.ReadControl('workingView').Items;
      for I := 0 to High(Items) do
        if Items[I].Id = 'custom' then
          Items[I].Enabled := True;
      FRibbon.SetItems('workingView', Items, Key);
      FManualWidthKnown := True;
      FWorkingView := Key;
    end;
  end;
  // Rune already positioned the divider. Never feed an owner geometry patch back into a drag.
  if Key <> FWorkingView then
  begin
    FRibbon.SelectItem('workingView', Key);
    FWorkingView := Key
  end;
end;

procedure TAtlasPresenter.ReplaceArtwork(const Bytes: TBytes);
var
  Old: TBytes;
  WasPending: Boolean;
begin
  Old := FDraft.Png;
  WasPending := FPending;
  if (Length(Bytes) = Length(Old)) and (Length(Bytes) > 0) and CompareMem(@Bytes[0], @Old[0], Length(Bytes)) then
    Exit;
  try
    Image('imgCard', Bytes);
    Image('imgMini', Bytes);
    FDraft.Png := Bytes;
    FRibbon.SyncArtwork(Bytes);
    MarkPending;
    Status(DraftChangedStatus);
  except
    FDraft.Png := Old;
    FPending := WasPending;
    Image('imgCard', Old);
    Image('imgMini', Old);
    FRibbon.SyncArtwork(Old);
    UpdatePendingButtons;
    raise;
  end;
end;

procedure TAtlasPresenter.TraceEvent(const E: TRuneRibbonEvent);
var
  J: TJSONObject;
  B: TBytes;
begin
  if FTrace = nil then
    Exit;
  J := TJSONObject.Create;
  try
    J.AddPair('event', E.EventKind);
    J.AddPair('id', E.Id);
    J.AddPair('source', E.SourceName);
    J.AddPair('source_id', E.SourceId);
    J.AddPair('action', E.Action);
    J.AddPair('item_id', E.ItemId);
    J.AddPair('revision', TJSONNumber.Create(E.Revision));
    J.AddPair('generation', TJSONNumber.Create(E.Generation));
    B := TEncoding.UTF8.GetBytes(J.ToJSON + #10);
    FTrace.WriteBuffer(B[0], Length(B));
  finally
    J.Free
  end;
end;

procedure TAtlasPresenter.RibbonEvent(const E: TRuneRibbonEvent);
var
  M, Previous: TRuneThemeMode;
  Key: string;
begin
  // Only copied, committed native inputs reach the document. No callbacks are fabricated when reflecting state.
  TraceEvent(E);
  if E.EventKind = 'ribbon_navigation' then
    Exit;
  if E.Phase in [repPreview, repCancel] then
    Exit;
  try
    if E.EventKind = 'ribbon_select_tab' then
    begin
      if (E.Id = 'atlas') or (E.Id = 'picture') then
        SwitchPage(apAtlas)
      else if E.Id = 'controls' then
        SwitchPage(apControls)
      else if E.Id = 'layout' then
        SwitchPage(apLayout)
      else if E.Id = 'features' then
        SwitchPage(apFeatures)
      else
        raise ERuneProtocolError.Create('Unknown Atlas tab: ' + E.Id);
      Exit;
    end;
    for M := Low(M) to High(M) do
      if E.Id = DemoThemeIds[M] then
      begin
        Previous := GetRuneTheme(FHost).Requested;
        try
          if Previous <> M then
            SetRuneTheme(FHost, M);
          FRibbon.PublishTheme(GetRuneTheme(FHost).Requested);
        except
          SetRuneTheme(FHost, Previous);
          FRibbon.PublishTheme(Previous);
          raise;
        end;
        Exit;
      end;
    if E.Id = 'studyGallery' then
    begin
      Key := E.ItemId;
      if (Key = '') and (E.SurfaceAction = rsaApplyCurrent) then
        Key := FRibbon.ReadControl(E.Id).Collection.SelectedId;
      if Key <> '' then
        ReplaceArtwork(FRibbon.Original(Key));
      Exit;
    end;
    if E.Id = 'workingView' then
      SetWorkspace(E.ItemId)
    else if E.Id = 'featureSheet' then
      ShowSheet(E.ItemId)
    else if E.Id = 'openPicture' then
      FRibbon.SetActiveTab('picture')
    else if E.Id = 'returnAtlas' then
      FRibbon.SetActiveTab('atlas')
    else if E.Id = 'btnLayoutAccent' then
      ToggleLayoutAccent
    else if MatchStr(E.Id, ['galleryCaption', 'moveA', 'moveB', 'resetDrag']) then
      FGallery.ExecuteCommand(E.Id)
    else if E.Id = 'resetInputs' then
    begin
      ShowSheet('TabInputs');
      FInputs.Reset
    end
    else if MatchStr(E.Id, ['labStep', 'labLock', 'labReset']) then
    begin
      ShowSheet('TabFieldLab');
      FFieldLab.Command(E.Id);
    end
    else if MatchStr(E.Id, ['obsCommit', 'obsReadOnly', 'obsReset']) then
    begin
      ShowSheet('TabObservatory');
      FObservatory.Command(E.Id);
    end
    else if E.Id = 'resetData' then
    begin
      ShowSheet('TabData');
      FData.ResetView
    end
    else if MatchStr(E.Id, ['showToast', 'showModal']) then
    begin
      ShowSheet('TabOverlays');
      if E.Id = 'showToast' then
        CheckRune('notification', rune_bridge_set_overlay_open(FHost, 'ovpToast', 1))
      else
        CheckRune('publish dialog', rune_bridge_set_overlay_open(FHost, 'ovpDialog', 1));
    end
    else if MatchStr(E.Id, ['eventDraw', 'eventMove', 'egPlay', 'egPause', 'egResume', 'egSeek', 'egStop', 'egPose']) then
    begin
      ShowSheet('TabEvents');
      FEvents.ExecuteCommand(E.Id);
    end
    else if E.Id = 'ctxImport' then
      Command('btnImport')
    else if MatchStr(E.Id, ['btnNew', 'btnOpen', 'btnSave', 'btnImport', 'btnExport', 'btnApply', 'btnRevert', 'btnAdd']) then
      Command(E.Id)
    else
      raise ERuneProtocolError.Create('Unknown Atlas command: ' + E.Id);
  except
    on Err: Exception do
      Status('Action failed: ' + Err.Message);
  end;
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
        O.AddPair('detail', 'Ready to print');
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
  SetLabel('lblCount', 'Cards: ' + IntToStr(FDoc.Count));
  SetLabel('lblProgress', Format('Ready: %d / %d', [Ready, FDoc.Count]));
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
  FRibbon.SyncArtwork(FDraft.Png);
  UpdatePendingButtons;
end;

procedure TAtlasPresenter.UpdatePendingButtons;
begin
  if FPublishedPending = FPending then
    Exit;
  FRibbon.PublishPending(FPending);
  FPublishedPending := FPending;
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
          Status('Apply or revert your edits before selecting another card.');
          Exit
        end;
        FIndex := I;
        FDraft := FDoc[I];
        Publish;
        Status('Selected card: ' + FDraft.Title);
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
  Status('Edits applied. Use Save As to write the atlas to disk.');
end;

function TAtlasPresenter.PermitDiscard: Boolean;
begin
  if not(FPending or FModified) then
    Exit(True);
  if FConfirming then
    Exit(False);
  FConfirming := True;
  try
    Result := Ask('Discard unsaved changes to the atlas?');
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
      Title := 'Import PNG'
    else
      Title := 'Export snapshot';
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
        raise EAtlasDocument.CreateFmt('Windows file dialog error: %d.', [Err]);
      Exit('')
    end;
    Result := PChar(Buf);
  end;
  if not EndsText('.' + Ext, Result) then
    raise EAtlasDocument.Create('Choose a file with the extension .' + Ext);
  if Saving and StartsText(IncludeTrailingPathDelimiter(FAssets), Result) then
    raise EAtlasDocument.Create('Choose a location outside the samples folder.');
end;

procedure TAtlasPresenter.Command(const Id: string);
begin
  try
    RunCommand(Id);
  except
    on E: Exception do
      if MatchStr(Id, ['btnOpen', 'btnNew', 'btnSave', 'btnImport', 'btnExport']) then
        FileFeedback('Action failed: ' + E.Message)
      else
        Status('Action failed: ' + E.Message);
  end;
end;

procedure TAtlasPresenter.RunCommand(const Id: string);
var
  Path: string;
  Data: TBytes;
  NewDoc: TAtlasDocument;
  Prev: TAtlasCard;
  PreviousFile: TRuneRibbonBackstage;
  NeedsOverwrite: Boolean;
  Dest: UTF8String;
begin
  if Id = 'btnNew' then
  begin
    if not PermitDiscard then
    begin
      FileFeedback('The current atlas remains open.');
      Exit
    end;
    NewDoc := TAtlasDocument.Create;
    NewDoc.Add('Untitled');
    UseDocument(NewDoc, '');
    CloseFile;
    FRibbon.SetActiveTab('atlas');
    SwitchPage(apAtlas);
    ClearPath;
    FileFeedback('New atlas. On the Illustration tab, choose a sample or import a PNG.');
    Exit
  end;
  if Id = 'btnAdd' then
  begin
    if FPending then
    begin
      Status('Apply or revert your edits before adding a card.');
      Exit
    end;
    FIndex := FDoc.Add('Card ' + IntToStr(FDoc.Count + 1));
    FDraft := FDoc[FIndex];
    FModified := True;
    Publish;
    Status('Card added. Enter a title and choose an illustration.');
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
    Status('Edits reverted.');
    Exit
  end;
  if not MatchStr(Id, ['btnOpen', 'btnSave', 'btnImport', 'btnExport']) then
    raise ERuneProtocolError.Create('Unknown Atlas file command: ' + Id);
  Path := Filename(Id, NeedsOverwrite);
  if Path = '' then
  begin
    FileFeedback('Canceled. Nothing changed.');
    Exit
  end;
  if NeedsOverwrite and not Ask('Replace ' + ExtractFileName(Path) + '?') then
  begin
    FileFeedback('Replacement canceled. The original file was kept.');
    Exit;
  end;
  if Id = 'btnOpen' then
  begin
    NewDoc := TAtlasDocument.Load(Path);
    if not PermitDiscard then
    begin
      NewDoc.Free;
      FileFeedback('The current atlas remains open.');
      Exit
    end;
    UseDocument(NewDoc, Path);
    CloseFile;
    FRibbon.SetActiveTab('atlas');
    SwitchPage(apAtlas);
    ClearPath;
    FileFeedback('Opened: ' + ExtractFileName(Path));
    Exit
  end;
  if Id = 'btnImport' then
  begin
    Data := ReadLimited(Path, MaxPngBytes);
    ValidateAtlasPng(Data);
    ReplaceArtwork(Data);
    CloseFile;
    ClearPath;
    FileFeedback('Imported: ' + ExtractFileName(Path) + '. Apply or save your changes.');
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
    CloseFile;
    ClearPath;
    FileFeedback('Saved: ' + ExtractFileName(Path));
    Exit
  end;
  if Id = 'btnExport' then
  begin
    // Export the normal document chrome, not the inactive Ribbon face under File.
    // Transient popup layers are not part of the design-size preview.
    PreviousFile := FRibbon.ReadState.Backstage;
    if PreviousFile.Open then
      CloseFile;
    Dest := UTF8String(Path);
    try
      CheckRune('export snapshot', rune_bridge_render_headless_png(FHost, FView.ClientWidth, FView.ClientHeight, PAnsiChar(Dest)));
    except
      if PreviousFile.Open then
        FRibbon.NavigateBackstage(PreviousFile.ActivePage, True);
      raise;
    end;
    ClearPath;
    FileFeedback('Snapshot exported: ' + ExtractFileName(Path));
    Exit
  end;
end;

procedure TAtlasPresenter.VerifyWorksheets;
var
  Baseline: string;
  Index: Integer;
  Pending, Modified: Boolean;
  Starter: TAtlasDocument;
begin
  Baseline := FDoc.Json;
  Index := FIndex;
  Pending := FPending;
  Modified := FModified;
  Starter := TAtlasDocument.Load(TPath.Combine(FAssets, 'sample.atlas.json'));
  try
    if (Starter.Count < 1) or (Starter.Json <> Baseline) then
      raise ERuneProtocolError.Create('Field Atlas did not load the packaged starter');
  finally
    Starter.Free
  end;
  VerifyFieldLab(FHost, FRibbon, FFieldLab);
  VerifyObservatory(FHost, FRibbon, FObservatory);
  FDispatch.CheckCallbackError;
  if (FDoc.Json <> Baseline) or (FIndex <> Index) or (FPending <> Pending) or (FModified <> Modified) then
    raise ERuneProtocolError.Create('Worksheet preflight mutated the Atlas document');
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
