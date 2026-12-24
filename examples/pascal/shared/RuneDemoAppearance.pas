// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneDemoAppearance;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneBridge, RuneTheme;

/// <summary>Three stable control identifiers shared by desktop examples and GUI tests.</summary>
const
  DemoThemeIds: array [TRuneThemeMode] of string = ('ThemeSystem', 'ThemeLight', 'ThemeDark');
  DemoThemeCaptions: array [TRuneThemeMode] of string = ('System', 'Light', 'Dark');

  /// <summary>Emit the three button nodes, ending with a comma so another child must follow.</summary>
  /// <remarks>Only integers and fixed, non-user strings are emitted. Coordinates are in DIPs.
  /// AnchoredRight moves the whole strip with the right edge, never stretching the buttons.</remarks>
function DemoThemeButtons(X, Y: Integer; AnchoredRight: Boolean): string;
/// <summary>Insert the three controls at the one marker in a trusted, authored JSON template.</summary>
function WithDemoThemes(const Blueprint: string; X, Y: Integer; AnchoredRight: Boolean): string;
/// <summary>Parse the closed CLI set system, light and dark. Unknown/empty values are errors.</summary>
function ParseDemoTheme(const Text: string): TRuneThemeMode;
/// <summary>Reflect the host policy in the existing controls; no tree reload or synthetic click.</summary>
/// <remarks>The selected policy is not a redundant Tab stop. Call only after these named nodes have been loaded.</remarks>
procedure SyncDemoThemeButtons(Host: PRuneHost);
/// <summary>Apply a real button press to its owning host only. Returns False for unrelated events.</summary>
function HandleDemoTheme(Host: PRuneHost; const Id, Kind: string): Boolean;

implementation

uses {$IFDEF FPC}SysUtils{$ELSE}System.SysUtils{$ENDIF};

function DemoThemeButtons(X, Y: Integer; AnchoredRight: Boolean): string;
const
  DX: array [TRuneThemeMode] of Integer = (0, 78, 148);
  Width: array [TRuneThemeMode] of Integer = (72, 64, 62);
var
  Mode: TRuneThemeMode;
  A: string;
begin
  if AnchoredRight then
    A := ',"anchors":{"left":false,"top":true,"right":true,"bottom":false}'
  else
    A := '';
  Result := '';
  for Mode := Low(Mode) to High(Mode) do
    Result := Result + '{"name":"' + DemoThemeIds[Mode] + '","kind":"button","text":"' + DemoThemeCaptions[Mode] + '","x":' + string(IntToStr(X + DX[Mode])) + ',"y":' + string(IntToStr(Y)) + ',"w":' +
      string(IntToStr(Width[Mode])) + ',"h":30,"font_size":13' + A + '},';
end;

function WithDemoThemes(const Blueprint: string; X, Y: Integer; AnchoredRight: Boolean): string;
const
  Marker = '@buttons@';
var
  Index: Integer;
begin
  Index := Pos(Marker, Blueprint);
  if Index = 0 then
    raise EArgumentException.Create('Missing demo appearance anchor');
  Result := Copy(Blueprint, 1, Index - 1) + DemoThemeButtons(X, Y, AnchoredRight) + Copy(Blueprint, Index + Length(Marker), MaxInt);
end;

function ParseDemoTheme(const Text: string): TRuneThemeMode;
var
  I: Integer;
  Value: string;
begin
  Value := Text;
  for I := 1 to Length(Value) do
    if (Value[I] >= 'A') and (Value[I] <= 'Z') then
      Value[I] := Char(Ord(Value[I]) + 32);
  if Value = 'system' then
    Exit(rtmSystem);
  if Value = 'light' then
    Exit(rtmLight);
  if Value = 'dark' then
    Exit(rtmDark);
  raise EArgumentException.Create('Expected --theme system, light or dark');
end;

procedure SyncDemoThemeButtons(Host: PRuneHost);
var
  Selected, Mode: TRuneThemeMode;
  Enabled: Boolean;
  Id: UTF8String;
begin
  Selected := GetRuneTheme(Host).Requested;
  for Mode := Low(Mode) to High(Mode) do
  begin
    Enabled := Selected <> Mode;
    Id := UTF8Encode(DemoThemeIds[Mode]);
    CheckRune('reflect demo theme control', rune_bridge_set_enabled(Host, PAnsiChar(Id), Ord(Enabled)));
  end;
end;

function HandleDemoTheme(Host: PRuneHost; const Id, Kind: string): Boolean;
var
  Mode: TRuneThemeMode;
begin
  if Kind = 'press' then
    for Mode := Low(Mode) to High(Mode) do
      if Id = DemoThemeIds[Mode] then
      begin
        if GetRuneTheme(Host).Requested <> Mode then
        begin
          SetRuneTheme(Host, Mode);
          SyncDemoThemeButtons(Host)
        end;
        Exit(True);
      end;
  Result := False;
end;

end.
