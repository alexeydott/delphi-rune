// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAtlasRibbon;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, RuneBridge, RuneEventDispatch, RuneRibbon, RuneTheme;

type
  /// <summary>The Atlas binds its own commands and assets to a normal Rune Ribbon. It never replaces the document tree.</summary>
  TAtlasRibbon = class(TRuneRibbon)
  private
    FOriginals: array [0 .. 5] of TBytes;
  public
    /// <summary>Load the packaged XML and bind only the six named local studies; XML cannot choose a file path.</summary>
    procedure LoadAssets(const Directory: string);
    /// <summary>Attach one typed route per actual native event family on this mount.</summary>
    procedure BindTo(Dispatcher: TRuneDispatcher);
    /// <summary>Reflect the host's requested policy as three mutually exclusive utility commands in one revision.</summary>
    procedure PublishTheme(Mode: TRuneThemeMode);
    /// <summary>Atomically enable or disable all commands affected by the unapplied card draft.</summary>
    procedure PublishPending(Pending: Boolean);
    /// <summary>Return the original plate for a stable, known tile ID.</summary>
    function Original(const Key: string): TBytes;
    /// <summary>Publish the stable gallery selection matching the document artwork, or clear it for user media.</summary>
    procedure SyncArtwork(const Bytes: TBytes);
  end;

implementation

uses System.Classes, System.IOUtils, RuneErrors, RuneAtlasDocument, RuneDemoAppearance;

const
  MountName = 'AtlasRibbon';
  Keys: array [0 .. 5] of string = ('alpine', 'dunes', 'tidal', 'midnight', 'mesa', 'polar');

function KeyIndex(const Key: string): Integer;
var
  I: Integer;
begin
  for I := Low(Keys) to High(Keys) do
    if Keys[I] = Key then
      Exit(I);
  Result := -1;
end;

procedure TAtlasRibbon.LoadAssets(const Directory: string);
var
  S: TFileStream;
  Source: string;
  D: TRuneRibbonCollectionDelta;
  I, K: Integer;
  Seen: set of 0 .. 5;
  B: TBytes;
begin
  Source := TPath.Combine(Directory, 'atlas-ribbon.xml');
  S := TFileStream.Create(Source, fmOpenRead or fmShareDenyWrite);
  try
    LoadXml(S)
  finally
    S.Free
  end;
  D := Default (TRuneRibbonCollectionDelta);
  D.Fields := [rcfEntries];
  D.Data.Entries := ReadControl('studyGallery').Collection.Entries;
  if Length(D.Data.Entries) <> Length(Keys) then
    raise EAtlasDocument.Create('Atlas Ribbon: expected exactly six studies.');
  Seen := [];
  for I := 0 to High(D.Data.Entries) do
  begin
    K := KeyIndex(D.Data.Entries[I].Id);
    if (K < 0) or (D.Data.Entries[I].Tag <> D.Data.Entries[I].Id) then
      raise EAtlasDocument.Create('Atlas Ribbon: unknown study occurrence.');
    if K in Seen then
      raise EAtlasDocument.Create('Atlas Ribbon: repeated study occurrence.');
    Include(Seen, K);
    B := ReadLimited(TPath.Combine(TPath.Combine(Directory, 'thumbs'), Keys[K] + '.png'), 65536);
    ValidateAtlasPng(B);
    D.Data.Entries[I].Icon := TRuneRibbonIcon.Png(B);
    FOriginals[K] := ReadLimited(TPath.Combine(Directory, Keys[K] + '.png'), MaxPngBytes);
    ValidateAtlasPng(FOriginals[K]);
  end;
  UpdateCollection('studyGallery', D);
  SelectItem('workingView', 'balanced');
  SelectItem('featureSheet', 'TabInputs');
end;

procedure TAtlasRibbon.BindTo(Dispatcher: TRuneDispatcher);
  procedure BindFamily(const Kind: string);
  var
    Captured: string;
  begin
    Captured := Kind;
    Dispatcher.RegisterHandler(MountName, Captured,
      procedure(const Payload: string)
      begin
        Self.HandleEvent(MountName, Captured, Payload)
      end);
  end;

begin
  BindFamily('ribbon_select_tab');
  BindFamily('ribbon_action');
  BindFamily('ribbon_change');
  BindFamily('ribbon_preview');
  BindFamily('ribbon_navigation');
end;

procedure TAtlasRibbon.PublishTheme(Mode: TRuneThemeMode);
var
  D: TRuneRibbonModelDelta;
  M: TRuneThemeMode;
begin
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, Length(DemoThemeIds));
  for M := Low(M) to High(M) do
    with D.Controls[Ord(M)] do
    begin
      Id := DemoThemeIds[M];
      Delta.Fields := [rrPressed];
      Delta.Pressed := M = Mode;
    end;
  ApplyModel(D);
end;

procedure TAtlasRibbon.PublishPending(Pending: Boolean);
const
  Commands: array [0 .. 2] of string = ('btnApply', 'btnRevert', 'btnAdd');
var
  D: TRuneRibbonModelDelta;
  I: Integer;
begin
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, Length(Commands));
  for I := 0 to High(Commands) do
    with D.Controls[I] do
    begin
      Id := Commands[I];
      Delta.Fields := [rrEnabled];
      if I = 2 then
        Delta.Enabled := not Pending
      else
        Delta.Enabled := Pending;
    end;
  ApplyModel(D);
end;

function TAtlasRibbon.Original(const Key: string): TBytes;
var
  I: Integer;
begin
  I := KeyIndex(Key);
  if I < 0 then
    raise EAtlasDocument.Create('Atlas Ribbon: unknown study ID.');
  Result := FOriginals[I];
end;

procedure TAtlasRibbon.SyncArtwork(const Bytes: TBytes);
var
  I: Integer;
  Key: string;
begin
  Key := '';
  if Length(Bytes) > 0 then
    for I := Low(Keys) to High(Keys) do
      if (Length(FOriginals[I]) = Length(Bytes)) and CompareMem(@FOriginals[I][0], @Bytes[0], Length(Bytes)) then
      begin
        Key := Keys[I];
        Break;
      end;
  if ReadControl('studyGallery').Collection.SelectedId <> Key then
    SelectCollectionEntry('studyGallery', Key);
end;

end.
