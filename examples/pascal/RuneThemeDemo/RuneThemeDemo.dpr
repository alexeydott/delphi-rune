// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneThemeDemo;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE GUI}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IFDEF FPC}
{$IFDEF UNIX}cthreads, cwstring, {$ENDIF} SysUtils, Math,
{$ELSE}
  System.SysUtils, Winapi.Windows,
{$ENDIF}
  RuneBridge, RuneTheme, RuneRibbon, RuneErrors;

const
  WindowTitle = 'Theme Lab - Delphi / Rune';
  Tree: UTF8String = '{"name":"ThemeLab","kind":"form","w":800,"h":485,"children":[' + '{"name":"System","kind":"button","text":"System","x":16,"y":12,"w":106,"h":32},' +
    '{"name":"Light","kind":"button","text":"Light","x":130,"y":12,"w":106,"h":32},' + '{"name":"Dark","kind":"button","text":"Dark","x":244,"y":12,"w":106,"h":32},' +
    '{"name":"Status","kind":"label","x":363,"y":12,"w":420,"h":32},' + '{"name":"Tools","kind":"ribbon","x":12,"y":54,"w":776,"h":126},' +
    '{"name":"Hint","kind":"label","text":"Edit the draft and select a row. Switch the theme without replacing the document.","x":16,"y":196,"w":745,"h":27},' +
    '{"name":"Draft","kind":"edit","text":"Unsaved draft","x":16,"y":231,"w":470,"h":38},' + '{"name":"Choice","kind":"list","x":16,"y":281,"w":470,"h":125,"item_height":32,' +
    '"items":[{"key":"one","text":"First row"},{"key":"two","text":"Second row"},{"key":"three","text":"Third row"},' +
    '{"key":"four","text":"Fourth row"},{"key":"five","text":"Fifth row"},{"key":"six","text":"Sixth row"},' +
    '{"key":"seven","text":"Seventh row"},{"key":"eight","text":"Eighth row"},{"key":"nine","text":"Ninth row"},' +
    '{"key":"ten","text":"Tenth row"},{"key":"eleven","text":"Eleventh row"},{"key":"twelve","text":"Twelfth row"}]},' +
    '{"name":"Flag","kind":"checkbox","text":"Selected state","x":510,"y":236,"w":245,"h":35,"value":1},' +
    '{"name":"Unavailable","kind":"button","text":"Disabled","x":510,"y":285,"w":234,"h":35,"enabled":false},' +
    '{"name":"Details","kind":"button","text":"Open details","x":510,"y":333,"w":234,"h":35,' +
    '"overlay":{"kind":"modal","title":"Theme details","body":"This dialog uses the same host palette.","dismiss_label":"Close"}},' +
    '{"name":"Arm","kind":"button","text":"Switch on next edit","x":510,"y":380,"w":234,"h":32},' + '{"name":"Last","kind":"label","text":"Ready","x":16,"y":424,"w":553,"h":32},' +
    '{"name":"EventCount","kind":"label","text":"Callbacks: 0","x":585,"y":424,"w":190,"h":32}]}';
  Xml = '<customUI><ribbon><tabs><tab id="home" label="Home"><group id="view" label="View">' + '<toggleButton id="pin" label="Pin" onAction="Pin" imageMso="FileSave"/>' +
    '</group></tab><tab id="notes" label="Notes"><group id="work" label="Document">' + '<button id="review" label="Review" onAction="Review"/></group></tab></tabs></ribbon></customUI>';

type
  TThemeLab = class
  private
    FHost: PRuneHost;
    FRibbon: TRuneRibbon;
    FCount: Integer;
    FCallbackFailed, FSwitchOnEdit: Boolean;
    FFailure: string;
    procedure PutLabel(const Name: UTF8String; const Value: string);
    procedure ShowTheme;
    procedure Route(const Name, Kind, Payload: string);
    procedure CheckCallback;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Run;
    procedure SelfTest;
  end;

procedure Require(Check: Boolean; const Detail: string);
begin
  if not Check then
    raise ERuneError.Create(Detail)
end;

function Text(P: PAnsiChar): string;
begin
  if P = nil then
    Exit('');
{$IFDEF FPC}
  Result := UTF8Decode(UTF8String(P));
{$ELSE}
  Result := UTF8ToString(P);
{$ENDIF}
end;

procedure Callback(Context: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
var
  Lab: TThemeLab;
begin
  if Context = nil then
    Exit;
  Lab := TThemeLab(Context);
  // Do not unwind a Delphi exception through a cdecl callback.
  try
    try
      Lab.Route(Text(Name), Text(Kind), Text(Payload));
    except
      on E: Exception do
      begin
        if not Lab.FCallbackFailed then
          Lab.FFailure := string(E.Message);
        Lab.FCallbackFailed := True
      end;
    end;
  except
    Lab.FCallbackFailed := True
  end;
end;

constructor TThemeLab.Create;
var
  BeforeTree: TRuneThemeState;
begin
  inherited Create;
  FHost := rune_host_create(@Callback, Self);
  if FHost = nil then
    raise ERuneError.Create('Could not create theme host');
  BeforeTree := GetRuneTheme(FHost);
  Require(BeforeTree.Requested = rtmSystem, 'New host does not default to System');
  CheckRune('load scene', rune_bridge_load_tree(FHost, PAnsiChar(Tree)));
  FRibbon := TRuneRibbon.Create(FHost, 'Tools');
  FRibbon.LoadXml(Xml);
  ShowTheme;
end;

destructor TThemeLab.Destroy;
begin
  FRibbon.Free;
  rune_host_destroy(FHost);
  inherited;
end;

procedure TThemeLab.PutLabel(const Name: UTF8String; const Value: string);
var
  U: UTF8String;
begin
  U := UTF8Encode(Value);
  CheckRune('set label', rune_bridge_push_text(FHost, PAnsiChar(Name), PAnsiChar(U)))
end;

procedure TThemeLab.ShowTheme;
const
  Policies: array [TRuneThemeMode] of string = ('System', 'Light', 'Dark');
  Colors: array [TRuneEffectiveTheme] of string = ('Light', 'Dark');
  Sources: array [TRuneThemeSource] of string = ('explicit', 'system', 'fallback');
var
  S: TRuneThemeState;
begin
  S := GetRuneTheme(FHost);
  PutLabel('Status', Policies[S.Requested] + ' / ' + Colors[S.Effective] + ' (' + Sources[S.Source] + ')');
end;

procedure TThemeLab.Route(const Name, Kind, Payload: string);
var
  Mode: TRuneThemeMode;
  State: TRuneThemeState;
begin
  Inc(FCount);
  // Owner label writes do not emit user events. This reveals duplicate callbacks
  // without moving focus or adding a persistent trace file.
  PutLabel('EventCount', 'Callbacks: ' + string(IntToStr(FCount)));
  if (Kind = 'press') and (Name = 'Arm') then
  begin
    FSwitchOnEdit := True;
    PutLabel('Last', 'Armed: place the caret in the draft and type.');
    Exit;
  end;
  if FSwitchOnEdit and (Kind = 'change') and (Name = 'Draft') then
  begin
    // This real edit event is delivered while the editor owns focus. No move/reload/refocus.
    FSwitchOnEdit := False;
    State := GetRuneTheme(FHost);
    if State.Effective = retLight then
      Mode := rtmDark
    else
      Mode := rtmLight;
    SetRuneTheme(FHost, Mode);
    ShowTheme;
  end;
  if (Kind = 'press') and ((Name = 'System') or (Name = 'Light') or (Name = 'Dark')) then
  begin
    if Name = 'Light' then
      Mode := rtmLight
    else if Name = 'Dark' then
      Mode := rtmDark
    else
      Mode := rtmSystem;
    SetRuneTheme(FHost, Mode);
    ShowTheme;
    Exit;
  end;
  // Rune opens the declared modal after its normal button event.
  if (Name = 'Tools') and Assigned(FRibbon) then
    FRibbon.HandleEvent(Name, Kind, Payload);
  PutLabel('Last', 'Last event: ' + Name + ' / ' + Kind);
end;

procedure TThemeLab.CheckCallback;
begin
  if FCallbackFailed then
    raise ERuneError.Create('Theme Lab callback failed: ' + FFailure)
end;

procedure TThemeLab.Run;
begin
  CheckRuneWindow(rune_bridge_run_window(FHost, PAnsiChar(UTF8String(WindowTitle)), 800, 485));
  CheckCallback
end;

procedure TThemeLab.SelfTest;
var
  Initial, Other: TRuneThemeState;
  H2: PRuneHost;
  Edit, Ribbon: string;
  CountBefore: Integer;
  A, B, C: Cardinal;
begin
  H2 := rune_host_create(nil, nil);
  Require(H2 <> nil, 'Second host unavailable');
  try
    Initial := GetRuneTheme(H2);
    Require(Initial.Requested = rtmSystem, 'Independent host default');
    CheckRune('edit', rune_bridge_edit_input(FHost, 'Draft', 'Unsaved user text', 7));
    CheckRune('select', rune_bridge_select_item(FHost, 'Choice', 1));
    FRibbon.SetPressed('pin', True);
    Edit := ReadRuneEditJson(FHost, 'Draft');
    Ribbon := ReadRuneRibbonJson(FHost, 'Tools');
    CountBefore := FCount;
    SetRuneTheme(FHost, rtmLight);
    SetRuneTheme(FHost, rtmLight);
    Other := GetRuneTheme(FHost);
    Require((Other.Requested = rtmLight) and (Other.Effective = retLight) and (Other.Source = rtsExplicit), 'Explicit light');
    SetRuneTheme(FHost, rtmDark);
    Other := GetRuneTheme(FHost);
    Require((Other.Requested = rtmDark) and (Other.Effective = retDark) and (Other.Source = rtsExplicit), 'Explicit dark');
    Require(FCount = CountBefore, 'Theme commands generated user events');
    Require(GetRuneTheme(H2).Requested = rtmSystem, 'Theme leaked across hosts');
    CheckRune('theme button', rune_bridge_press(FHost, 'System'));
    CheckCallback;
    Require((GetRuneTheme(FHost).Requested = rtmSystem) and (FCount = CountBefore + 1), 'Reentrant theme change');
    Require((ReadRuneEditJson(FHost, 'Draft') = Edit) and (ReadRuneRibbonJson(FHost, 'Tools') = Ribbon), 'Theme switch replaced document state');
    SetRuneTheme(FHost, rtmDark);
    CountBefore := FCount;
    CheckRune('arm edit', rune_bridge_press(FHost, 'Arm'));
    CheckRune('first edited input', rune_bridge_edit_input(FHost, 'Draft', 'Before X after', 8));
    CheckCallback;
    Edit := ReadRuneEditJson(FHost, 'Draft');
    Require((GetRuneTheme(FHost).Effective = retLight) and (Pos('Before X after', Edit) > 0) and (Pos('"caret":8', Edit) > 0) and (FCount = CountBefore + 2),
      'Theme switch during edit lost state or emitted an event');
    CheckRune('second edited input', rune_bridge_edit_input(FHost, 'Draft', 'Before XY after', 9));
    CheckCallback;
    Require(GetRuneTheme(FHost).Effective = retLight, 'One-shot edit switch ran more than once');
    Require(rune_bridge_set_theme_v1(FHost, 99) = RUNE_BAD_RANGE, 'Unknown theme accepted');
    A := 50;
    B := 60;
    C := 70;
    Require(rune_bridge_get_theme_v1(FHost, @A, @A, @C) = RUNE_BAD_ARGUMENT, 'Aliased output');
    Require(rune_bridge_get_theme_v1(FHost, @A, nil, @C) = RUNE_BAD_ARGUMENT, 'Missing output');
    Require(rune_bridge_get_theme_v1(nil, @A, @B, @C) = RUNE_BAD_ARGUMENT, 'Missing host');
    Require((A = 50) and (B = 60) and (C = 70), 'Error modified output words');
  finally
    rune_host_destroy(H2)
  end;
  CheckCallback;
end;

procedure Main;
var
  Lab: TThemeLab;
{$IF DEFINED(FPC) AND DEFINED(LINUX)}Saved: TFPUExceptionMask; {$ENDIF}
begin
{$IF DEFINED(FPC) AND DEFINED(LINUX)}Saved := EnterRuneFpcFloatScope;
  try {$ENDIF}
    Lab := TThemeLab.Create;
    try
      if ParamCount = 0 then
        Lab.Run
      else if (ParamCount = 1) and (ParamStr(1) = '--selftest') then
        Lab.SelfTest
      else
        raise ERuneError.Create('Usage: RuneThemeDemo [--selftest]');
    finally
      Lab.Free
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
        MessageBoxW(0, PWideChar(E.ClassName + ': ' + E.Message), 'Rune Theme Lab', MB_OK or MB_ICONERROR)
      else
        OutputDebugStringW(PWideChar('RuneThemeDemo: ' + E.ClassName + ': ' + E.Message));
{$ELSE}
      WriteLn(StdErr, E.ClassName, ': ', E.Message);
{$ENDIF}
    end;
  end;

end.
