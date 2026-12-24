// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneControlGallery;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE GUI}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IFDEF FPC}
{$IFDEF UNIX}cthreads, cwstring, {$ENDIF} SysUtils, Classes, Math,
{$ELSE}
  System.SysUtils, System.Classes, Winapi.Windows,
{$ENDIF}
  RuneBridge, RuneTheme, RuneErrors, RuneWireUtf8, RuneControls, RuneRichControls,
  GalleryStandard, GalleryRich;

const
  ClientWidth = 1100;
  ClientHeight = 700;
  PageCount = 6;
  Pages: array [0 .. PageCount - 1] of string = ('inputs', 'navigation', 'widgets', 'editors', 'data', 'media');
  Captions: array [0 .. PageCount - 1] of string = ('Inputs', 'Navigation', 'Widgets', 'Editors', 'Charts / graph', 'Local video');
  Modes: array [TRuneThemeMode] of string = ('System', 'Light', 'Dark');

type
  TGallery = class
  private
    FHost: PRuneHost;
    FPage: Integer;
    FCount: Integer;
    FTrace: TextFile;
    FTracing: Boolean;
    FFailure: string;
    procedure Log(const S: string);
    procedure LabelText(const Id, Value: string);
    procedure ShowPage(Index: Integer);
    procedure ShowTheme(Mode: TRuneThemeMode);
    procedure Event(const Id, Kind, Payload: string);
  public
    constructor Create(InitialPage: Integer; Mode: TRuneThemeMode; const TraceName, MediaPath: string);
    destructor Destroy; override;
    procedure Run;
    procedure SelfTest;
  end;

procedure Require(Condition: Boolean; const MessageText: string);
begin
  if not Condition then
    raise ERuneError.Create(MessageText);
end;

function FromUtf8(P: PAnsiChar): string;
begin
  if P = nil then
    Exit('');
{$IFDEF FPC}
  Result := UTF8Decode(UTF8String(P));
{$ELSE}
  Result := UTF8ToString(P);
{$ENDIF}
end;

function Number(I: Integer): string;
begin
  Result := string(IntToStr(I))
end;

function BoolText(Value: Boolean): string;
begin
  if Value then
    Result := 'true'
  else
    Result := 'false'
end;

function PageNumber(const Name: string): Integer;
var
  I: Integer;
begin
  for I := 0 to PageCount - 1 do
    if LowerCase(Name) = Pages[I] then
      Exit(I);
  raise ERuneError.Create('Unknown gallery page: ' + Name);
end;

procedure Callback(Context: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  G: TGallery;
begin
  if Context = nil then
    Exit;
  G := TGallery(Context);
  try
    try
      G.Event(FromUtf8(Name), FromUtf8(Kind), FromUtf8(Payload))
    except
      on E: Exception do
      begin
        if G.FFailure = '' then
          G.FFailure := string(E.ClassName) + ': ' + string(E.Message);
        G.Log('ERROR ' + G.FFailure);
      end;
    end;
  except
  end; // Exceptions must never cross the C boundary.
end;

function Button(const Id, Caption: string; X, Y, W: Integer): string;
begin
  Result := '{"name":"' + Id + '","kind":"button","text":"' + Caption + '","x":' + Number(X) + ',"y":' + Number(Y) + ',"w":' + Number(W) + ',"h":32}';
end;

function Scene(InitialPage: Integer): string;
var
  I: Integer;
  Members: string;
begin
  Result := '{"name":"Gallery","kind":"form","w":1100,"h":700,"children":[{"name":"GalleryViewport","kind":"scroll","align":"client","axis":"both","x":0,"y":0,"w":1100,"h":700,"children":[{"name":"GalleryCanvas","kind":"layout","x":0,"y":0,"w":1100,"h":700,"children":[';
  for I := 0 to PageCount - 1 do
  begin
    if I < 3 then
      Members := StandardPage(Pages[I])
    else if I < 5 then
      Members := RichPage(Pages[I])
    else
      Members := MediaPage;
    Require(Members <> '', 'Missing gallery page: ' + Pages[I]);
    Result := Result + '{"name":"Page' + Number(I) + '","kind":"layout","x":0,"y":0,"w":1100,"h":640,"visible":' + BoolText(I = InitialPage) + ',"children":[' + Members + ']},';
  end;
  Result := Result + '{"name":"GalleryTitle","kind":"label","x":16,"y":9,"w":550,"h":35,"font_size":25,"text":"Rune control gallery"},' +
    '{"name":"ThemeStatus","kind":"label","x":550,"y":10,"w":220,"h":32},' + Button('ThemeSystem', 'System', 782, 11, 94) + ',' + Button('ThemeLight', 'Light', 884, 11, 94) + ',' +
    Button('ThemeDark', 'Dark', 986, 11, 94) + ',';
  for I := 0 to PageCount - 1 do
  begin
    Result := Result + Button('Nav' + Number(I), Captions[I], 16 + I * 179, 56, 170) + ',';
  end;
  Result := Result + '{"name":"FooterTitle","kind":"label","x":16,"y":644,"w":1068,"h":20,"font_size":13,' + '"text":"Delphi / Free Pascal owner  |  Rune native controls and rendering"},' +
    '{"name":"OwnerStatus","kind":"label","x":16,"y":668,"w":885,"h":25,"text":"Ready"},' + '{"name":"EventCount","kind":"label","x":908,"y":668,"w":175,"h":25,"text":"Callbacks: 0"}]}]}]}';
end;

procedure TGallery.Log(const S: string);
begin
  if FTracing then
  begin
    Writeln(FTrace, UTF8Encode(S));
    Flush(FTrace)
  end;
end;

procedure TGallery.LabelText(const Id, Value: string);
var
  NameUtf8, ValueUtf8: UTF8String;
begin
  NameUtf8 := WireEncode(Id);
  ValueUtf8 := WireEncode(Value);
  CheckRune('set owner label', rune_bridge_push_text(FHost, PAnsiChar(NameUtf8), PAnsiChar(ValueUtf8)));
end;

procedure TGallery.ShowPage(Index: Integer);
var
  I: Integer;
  Patch, NameUtf8: UTF8String;
  Player: TRuneRichState;
begin
  Require((Index >= 0) and (Index < PageCount), 'Page out of range');
  if (FPage = 5) and (Index <> 5) then
  begin
    Player := TRuneRichControl.ReadState(FHost, 'GalleryMedia');
    if Player.Widget.Transport = rmtPlaying then
    begin
      Player.Widget.Transport := rmtPaused;
      TRuneRichControl.ApplyAt(FHost, Player, [rrfTransport]);
    end;
  end;
  Patch := '[';
  for I := 0 to PageCount - 1 do
  begin
    if I > 0 then
      Patch := Patch + ',';
    Patch := Patch + WireEncode('{"name":"Page' + Number(I) + '","visible":' + BoolText(Index = I) + '}');
  end;
  Patch := Patch + ']';
  CheckRune('switch page', rune_bridge_patch_visibility(FHost, PAnsiChar(Patch)));
  for I := 0 to PageCount - 1 do
  begin
    NameUtf8 := WireEncode('Nav' + Number(I));
    CheckRune('set navigation state', rune_bridge_set_enabled(FHost, PAnsiChar(NameUtf8), Cardinal(Ord(I <> Index))));
  end;
  FPage := Index;
  Log('page ' + Pages[Index]);
end;

procedure TGallery.ShowTheme(Mode: TRuneThemeMode);
var
  S: TRuneThemeState;
begin
  SetRuneTheme(FHost, Mode);
  S := GetRuneTheme(FHost);
  if S.Effective = retLight then
    LabelText('ThemeStatus', 'Theme: ' + Modes[Mode] + ' / Light')
  else
    LabelText('ThemeStatus', 'Theme: ' + Modes[Mode] + ' / Dark');
  Log('theme ' + Modes[Mode]);
end;

constructor TGallery.Create(InitialPage: Integer; Mode: TRuneThemeMode; const TraceName, MediaPath: string);
var
  J: UTF8String;
  Player: TRuneRichState;
  Stream: TFileStream;
begin
  inherited Create;
  if TraceName <> '' then
  begin
    Require(not FileExists(TraceName), 'Trace file already exists');
    AssignFile(FTrace, TraceName);
    Rewrite(FTrace);
    FTracing := True;
  end;
  FHost := rune_host_create(@Callback, Self);
  Require(FHost <> nil, 'Could not create native host');
  J := WireEncode(Scene(InitialPage));
  CheckRune('mount native controls', rune_bridge_load_tree(FHost, PAnsiChar(J)));
  if MediaPath <> '' then
  begin
    // Validate the optional local clip separately. A rejected clip must not
    // prevent mounting the other five pages.
    try
{$IFDEF FPC}
      Stream := TFileStream.Create(UTF8Encode(MediaPath), fmOpenRead or fmShareDenyWrite);
{$ELSE}
      Stream := TFileStream.Create(MediaPath, fmOpenRead or fmShareDenyWrite);
{$ENDIF}
      try
        Player := TRuneRichControl.ReadState(FHost, 'GalleryMedia');
        Player.Widget.MediaSource := TRuneMediaSource.Mp4Stream(Stream);
        TRuneRichControl.ApplyAt(FHost, Player, [rrfMediaSource]);
      finally
        Stream.Free
      end;
      LabelText('GalleryMediaSource', 'Local silent MP4 / ' + ExtractFileName(MediaPath));
    except
      on E: EStreamError do
      begin
        LabelText('GalleryMediaSource', 'Clip could not be read');
        Log('media source rejected')
      end;
      on E: ERuneBridgeInputError do
      begin
        LabelText('GalleryMediaSource', 'Unsupported local MP4');
        Log('media source rejected')
      end;
    end;
  end;
  ShowPage(InitialPage);
  ShowTheme(Mode);
  Log('ready');
end;

destructor TGallery.Destroy;
begin
  if FHost <> nil then
    rune_host_destroy(FHost);
  if FTracing then
    CloseFile(FTrace);
  inherited;
end;

procedure TGallery.Event(const Id, Kind, Payload: string);
var
  I: Integer;
  Detail: string;
  E: TRuneRichEvent;
  S: TRuneRichState;
begin
  Inc(FCount);
  Detail := Id + ' / ' + Kind;
  if Kind = 'press' then
  begin
    for I := 0 to PageCount - 1 do
      if Id = 'Nav' + Number(I) then
      begin
        ShowPage(I);
        Detail := 'Opened ' + Captions[I];
        Break
      end;
    if Id = 'ThemeSystem' then
      ShowTheme(rtmSystem)
    else if Id = 'ThemeLight' then
      ShowTheme(rtmLight)
    else if Id = 'ThemeDark' then
      ShowTheme(rtmDark);
  end;
  if TRuneRichControl.TryDecodeEvent(Id, Kind, Payload, E) then
  begin
    Detail := Id + ' / ' + RuneRichActionName(E.Action);
    case E.Action of
      rraCommit:
        Detail := Detail + ' | ' + Number(Length(E.Text)) + ' UTF-16 units';
      rraSelect:
        if E.Key <> '' then
          Detail := Detail + ' | ' + E.Key;
      rraStatus:
        begin
          Detail := Detail + ' | ' + RuneMediaStatusName(E.MediaStatus);
          if E.MediaError <> '' then
            Detail := Detail + ' | ' + E.MediaError;
          LabelText('GalleryMediaSource', Detail);
        end;
      rraLink:
        begin
          // Application-owned policy: a local document link changes an existing
          // native chart label. Never opens the network or launches an app.
          Detail := Detail + ' | ' + E.Href;
          if E.Href = 'app:gallery/data' then
          begin
            S := TRuneRichControl.ReadState(FHost, 'GalleryReadings');
            S.Widget.LabelText := 'Owner received document link';
            TRuneRichControl.ApplyAt(FHost, S, [rrfLabel]);
            ShowPage(4);
          end;
        end;
    end;
  end;
  if (Id = 'PressNotesLink') and (Kind = 'control_action') then
  begin
    ShowPage(1);
    Detail := 'Opened production notes (Pascal)';
  end;
  LabelText('OwnerStatus', 'Pascal received: ' + Detail);
  LabelText('EventCount', 'Callbacks: ' + Number(FCount));
  Log('event ' + Detail);
end;

procedure TGallery.Run;
begin
  CheckRuneWindow(rune_bridge_run_window(FHost, 'Rune control gallery - Pascal / Rune', ClientWidth, ClientHeight));
  Require(FFailure = '', FFailure);
  Log('closed');
end;

procedure TGallery.SelfTest;
var
  I, Before: Integer;
  Theme: TRuneThemeState;
  Ed, Player: TRuneRichState;
begin
  Before := FCount;
  for I := 0 to PageCount - 1 do
    ShowPage(I);
  Require(FCount = Before, 'Owner page change echoed an event');
  for I := 1 to 2 do
  begin
    ShowTheme(TRuneThemeMode(I));
    Theme := GetRuneTheme(FHost);
    Require(Ord(Theme.Requested) = I, 'Theme readback mismatch');
  end;
  Ed := TRuneRichControl.ReadState(FHost, 'GalleryCode');
  Ed.Widget.Text := 'owner edit';
  Ed.Widget.Selection := TRuneCodeSelection.Make(10, 10);
  TRuneRichControl.ApplyAt(FHost, Ed, [rrfText, rrfSelection]);
  ShowPage(0);
  ShowPage(3);
  Ed := TRuneRichControl.ReadState(FHost, 'GalleryCode');
  Require(Ed.Widget.Text = 'owner edit', 'Page change lost editor state');
  Require(FCount = Before, 'Owner control patch echoed event');
  Player := TRuneRichControl.ReadState(FHost, 'GalleryMedia');
  if not Player.Widget.MediaSource.IsEmpty then
  begin
    ShowPage(5);
    Player.Widget.Transport := rmtPlaying;
    TRuneRichControl.ApplyAt(FHost, Player, [rrfTransport]);
    ShowPage(3);
    Player := TRuneRichControl.ReadState(FHost, 'GalleryMedia');
    Require(Player.Widget.Transport = rmtPaused, 'Leaving video did not pause the requested transport');
  end;
  Require(FCount = Before, 'Owner media patch echoed an event');
  CheckRune('dispatch actual navigation API', rune_bridge_press(FHost, 'Nav0'));
  Require((FPage = 0) and (FCount = Before + 1) and (FFailure = ''), 'Navigation callback did not settle');
  Log('selftest passed');
end;

{$IF DEFINED(FPC) AND DEFINED(LINUX)}
function SetProcessEnv(Name, Value: PAnsiChar; Overwrite: Integer): Integer; cdecl; external 'c' name 'setenv';
{$ENDIF}

procedure SetRenderMode(const Value: string);
{$IF DEFINED(FPC) AND DEFINED(LINUX)}var
  U: UTF8String; {$ENDIF}
begin
{$IF DEFINED(FPC) AND DEFINED(LINUX)}
  U := WireEncode(Value);
  if SetProcessEnv('RUNE_CPU_FIRST', PAnsiChar(U), 1) <> 0 then
    raise ERuneError.Create('Could not set render mode');
{$ELSE}
  if not SetEnvironmentVariable('RUNE_CPU_FIRST', PChar(Value)) then
    RaiseLastOSError;
{$ENDIF}
end;

procedure Main;
var
  G: TGallery;
  I, Page: Integer;
  Mode: TRuneThemeMode;
  TraceName, MediaPath, Arg, Base, Renderer: string;
  SelfTest: Boolean;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}Saved: TFPUExceptionMask; {$ENDIF}
begin
  Page := 0;
  Mode := rtmSystem;
  TraceName := '';
  MediaPath := '';
  Renderer := '';
  SelfTest := False;
  I := 1;
  Base := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  if FileExists(Base + 'media-samples' + PathDelim + 'observatory-transit.mp4') then
    MediaPath := Base + 'media-samples' + PathDelim + 'observatory-transit.mp4'
  else if FileExists(Base + 'atlas-samples' + PathDelim + 'observatory-transit.mp4') then
    MediaPath := Base + 'atlas-samples' + PathDelim + 'observatory-transit.mp4';
  while I <= ParamCount do
  begin
    Arg := ParamStr(I);
    if Arg = '--selftest' then
      SelfTest := True
    else if (Arg = '--cpu') or (Arg = '--gpu') or (Arg = '--auto') then
    begin
      Require(Renderer = '', 'Choose only one renderer');
      if Arg = '--cpu' then
        Renderer := 'only'
      else if Arg = '--gpu' then
        Renderer := 'off'
      else
        Renderer := 'auto';
    end
    else
    begin
      Require(I < ParamCount, 'Missing option value: ' + Arg);
      Inc(I);
      if Arg = '--page' then
        Page := PageNumber(ParamStr(I))
      else if Arg = '--theme' then
      begin
        if LowerCase(ParamStr(I)) = 'light' then
          Mode := rtmLight
        else if LowerCase(ParamStr(I)) = 'dark' then
          Mode := rtmDark
        else if LowerCase(ParamStr(I)) = 'system' then
          Mode := rtmSystem
        else
          raise ERuneError.Create('Unknown theme');
      end
      else if Arg = '--media' then
        MediaPath := ParamStr(I)
      else if Arg = '--trace' then
        TraceName := ParamStr(I)
      else
        raise ERuneError.Create('Unknown option: ' + Arg);
    end;
    Inc(I);
  end;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}Saved := EnterRuneFpcFloatScope;
  try {$ENDIF}
    if Renderer <> '' then
      SetRenderMode(Renderer)
    else if GetEnvironmentVariable('RUNE_CPU_FIRST') = '' then
      SetRenderMode('auto');
    G := TGallery.Create(Page, Mode, TraceName, MediaPath);
    try
      if SelfTest then
        G.SelfTest
      else
        G.Run
    finally
      G.Free
    end;
{$IF DEFINED(FPC) AND DEFINED(LINUX)} finally
    LeaveRuneFpcFloatScope(Saved)
  end; {$ENDIF}
end;

begin
  try
    Main;
  except
    on E: Exception do
    begin
      ExitCode := 1;
{$IF DEFINED(MSWINDOWS) AND NOT DEFINED(FPC)}
      if ParamCount = 0 then
        MessageBoxW(0, PWideChar(E.ClassName + ': ' + E.Message), 'Rune control gallery', MB_OK or MB_ICONERROR)
      else
        OutputDebugStringW(PWideChar(E.ClassName + ': ' + E.Message));
{$ELSE}
      Writeln(StdErr, E.ClassName, ': ', E.Message);
{$ENDIF}
    end
  end;

end.
