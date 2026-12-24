// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneHybridDemoShared;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC} SysUtils, Classes, {$ELSE} System.SysUtils, System.Classes, {$ENDIF}
  RuneHostController, RuneRibbon, RuneTheme, RuneErrors;

type
  /// <summary>Shared Pascal-owned document and Ribbon commands for the VCL, FMX and LCL demos.</summary>
  /// <remarks>Owns a portable Rune controller and a single document. The toolkit binding borrows that controller.
  /// OnChanged runs synchronously on the caller and must not destroy the host or its adapter.</remarks>
  THybridDemoModel = class(TComponent)
  private
    FDocument: TRuneHostController;
    FTitle, FNotes, FCategory, FStatus: string;
    FIncluded: Boolean;
    FLastLabel, FLastCategory: string;
    FLastIncluded, FLabelKnown, FCategoryKnown, FIncludedKnown: Boolean;
    FTheme: TRuneThemeMode;
    FEventCount: Integer;
    FOnChanged: TNotifyEvent;
    function GetRibbon: TRuneRibbon;
    procedure SyncRibbon;
    procedure Changed(const StatusText: string);
    procedure RibbonAction(const E: TRuneRibbonEvent);
    procedure InitializeDocument;
  public
    /// <summary>Create the Pascal document, import the Ribbon and wire its typed events.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Owner changes to actual native controls update the same live Ribbon model.</summary>
    procedure SetTitle(const Value: string);
    procedure SetNotes(const Value: string);
    procedure SetCategory(const Value: string);
    procedure SetIncluded(Value: Boolean);
    procedure SetTheme(Value: TRuneThemeMode);
    /// <summary>Native toolkit commands; no synthetic Rune user event is generated.</summary>
    procedure ApplyNative;
    procedure ResetNative;
    /// <summary>Borrow this controller for the form's managed toolkit binding.</summary>
    property Document: TRuneHostController read FDocument;
    /// <summary>The controller owns this Ribbon; use it for typed updates and snapshots.</summary>
    property Ribbon: TRuneRibbon read GetRibbon;
    property Title: string read FTitle;
    property Notes: string read FNotes;
    property Category: string read FCategory;
    property Included: Boolean read FIncluded;
    property Theme: TRuneThemeMode read FTheme;
    property Status: string read FStatus;
    property EventCount: Integer read FEventCount;
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;
  end;

implementation

const
  UiTree = '{"kind":"form","name":"NativeHost","w":900,"h":240,"fmx_layout":true,' + '"children":[{"kind":"ribbon","name":"Tools","align":"top","x":0,"y":0,"w":900,"h":132}]}';
  UiXml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>' + '<tab id="home" keytip="H" label="Home"><group id="doc" label="Native document">' +
    '<button id="apply" keytip="A" label="Apply to native edit" size="large" imageMso="FileSave" onAction="ApplyNative"/>' +
    '<menu id="options" keytip="O" label="Options"><button id="mark" label="Mark document" onAction="MarkNative"/>' + '<button id="reset" label="Reset document" onAction="ResetNative"/></menu>' +
    '</group><group id="appearance" label="Theme">' + '<button id="sys" label="System" onAction="ThemeSystem"/>' + '<button id="light" label="Light" onAction="ThemeLight"/>' +
    '<button id="dark" label="Dark" onAction="ThemeDark"/>' + '</group></tab>' + '<tab id="inspect" keytip="I" label="Inspect"><group id="device" label="Document details">' +
    '<button id="report" keytip="R" label="Report" size="large" onAction="ReportNative"/>' + '<label id="summary" label="Review"/></group></tab>' + '</tabs></ribbon></customUI>';

function Prefix(const S: string; Limit: Integer): string;
begin
  Result := Copy(S, 1, Limit);
  if (Length(Result) > 0) and (Ord(Result[Length(Result)]) >= $D800) and (Ord(Result[Length(Result)]) <= $DBFF) then
    SetLength(Result, Length(Result) - 1);
end;

constructor THybridDemoModel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  InitializeDocument;
  FTheme := rtmSystem;
  FStatus := 'Ready';
  FDocument := TRuneHostController.Create(Self);
  FDocument.LoadTree(UiTree);
  Ribbon.LoadXml(UiXml);
  FDocument.SetRibbonHandler('Tools', rhAction, RibbonAction);
  FDocument.SetRibbonHandler('Tools', rhChange, RibbonAction);
  FDocument.SetRibbonHandler('Tools', rhNavigation, RibbonAction);
  SyncRibbon;
end;

function THybridDemoModel.GetRibbon: TRuneRibbon;
begin
  Result := FDocument.Ribbon('Tools');
end;

procedure THybridDemoModel.InitializeDocument;
begin
  FTitle := 'Native Pascal document';
  FNotes := 'Edit the native controls. Rune commands update this document.';
  FCategory := 'Review';
  FIncluded := True;
end;

procedure THybridDemoModel.SyncRibbon;
var
  LabelText: string;
begin
  LabelText := 'Apply ' + Prefix(FTitle, 24);
  if not FLabelKnown or (FLastLabel <> LabelText) then
  begin
    Ribbon.SetLabel('apply', LabelText);
    FLastLabel := LabelText;
    FLabelKnown := True;
  end;
  if not FIncludedKnown or (FLastIncluded <> FIncluded) then
  begin
    Ribbon.SetEnabled('mark', FIncluded);
    FLastIncluded := FIncluded;
    FIncludedKnown := True;
  end;
  if not FCategoryKnown or (FLastCategory <> FCategory) then
  begin
    Ribbon.SetLabel('summary', FCategory);
    FLastCategory := FCategory;
    FCategoryKnown := True;
  end;
end;

procedure THybridDemoModel.Changed(const StatusText: string);
begin
  SyncRibbon;
  FStatus := StatusText;
  if Assigned(FOnChanged) then
    FOnChanged(Self);
end;

procedure THybridDemoModel.SetTitle(const Value: string);
begin
  if FTitle = Value then
    Exit;
  FTitle := Value;
  Changed('Native edit -> Rune label');
end;

procedure THybridDemoModel.SetNotes(const Value: string);
begin
  if FNotes = Value then
    Exit;
  FNotes := Value;
  Changed('Native notes changed');
end;

procedure THybridDemoModel.SetCategory(const Value: string);
begin
  if not((Value = 'Draft') or (Value = 'Review') or (Value = 'Final')) then
    raise ERuneError.Create('Unknown document category');
  if FCategory = Value then
    Exit;
  FCategory := Value;
  Changed('Native selection -> Ribbon summary: ' + Value);
end;

procedure THybridDemoModel.SetIncluded(Value: Boolean);
begin
  if FIncluded = Value then
    Exit;
  FIncluded := Value;
  Changed('Native checkbox -> Ribbon Mark availability');
end;

procedure THybridDemoModel.SetTheme(Value: TRuneThemeMode);
begin
  FDocument.SetTheme(Value);
  FTheme := Value;
  Changed('Theme policy changed by Pascal');
end;

procedure THybridDemoModel.ApplyNative;
begin
  FTitle := 'From native button';
  Changed('Native button -> Rune label');
end;

procedure THybridDemoModel.ResetNative;
begin
  InitializeDocument;
  Changed('Native Reset restored the document');
end;

procedure THybridDemoModel.RibbonAction(const E: TRuneRibbonEvent);
begin
  Inc(FEventCount);
  if E.Callback = 'ApplyNative' then
  begin
    FTitle := 'From Rune: ApplyNative';
    Changed('Ribbon Apply -> native edit');
  end
  else if E.Callback = 'MarkNative' then
  begin
    FNotes := FNotes + sLineBreak + 'Marked by Rune';
    Changed('Ribbon Mark -> native memo');
  end
  else if E.Callback = 'ResetNative' then
  begin
    InitializeDocument;
    Changed('Ribbon Reset -> native controls');
  end
  else if E.Callback = 'ReportNative' then
  begin
    FNotes := 'Category: ' + FCategory + sLineBreak + 'Title: ' + FTitle;
    Changed('Ribbon Report -> native memo');
  end
  else if E.Callback = 'ThemeSystem' then
    SetTheme(rtmSystem)
  else if E.Callback = 'ThemeLight' then
    SetTheme(rtmLight)
  else if E.Callback = 'ThemeDark' then
    SetTheme(rtmDark)
  else
  begin
    FStatus := 'Rune event: ' + E.EventKind + ' / ' + E.Id;
    if Assigned(FOnChanged) then
      FOnChanged(Self);
  end;
end;

end.
