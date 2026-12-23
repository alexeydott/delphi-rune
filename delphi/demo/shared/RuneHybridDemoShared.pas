unit RuneHybridDemoShared;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$B-}

interface

uses
{$IFDEF FPC} SysUtils, Classes, {$ELSE} System.SysUtils, System.Classes, {$ENDIF}
  RuneBridge, RuneRibbon, RuneTheme, RuneErrors;

type
  /// <summary>Shared Pascal-owned document and Ribbon commands for the VCL, FMX and LCL demos.</summary>
  /// <remarks>One GUI owner thread. Detach and close the embedded session before freeing this model.
  /// OnChanged runs synchronously on the caller and must not destroy the host or its adapter.</remarks>
  THybridDemoModel = class
  private
    FHost: PRuneHost;
    FRibbon: TRuneRibbon;
    FTitle, FNotes, FCategory, FStatus, FFailure: string;
    FIncluded: Boolean;
    FLastLabel, FLastCategory: string;
    FLastIncluded, FLabelKnown, FCategoryKnown, FIncludedKnown: Boolean;
    FTheme: TRuneThemeMode;
    FEventCount: Integer;
    FOnChanged: TNotifyEvent;
    procedure SyncRibbon;
    procedure Changed(const StatusText: string);
    procedure RibbonAction(const E: TRuneRibbonEvent);
    procedure InitializeDocument;
  public
    constructor Create;
    destructor Destroy; override;
    /// <summary>Owner changes to actual native controls update the same live Ribbon model.</summary>
    procedure SetTitle(const Value: string);
    procedure SetNotes(const Value: string);
    procedure SetCategory(const Value: string);
    procedure SetIncluded(Value: Boolean);
    procedure SetTheme(Value: TRuneThemeMode);
    /// <summary>Native toolkit commands; no synthetic Rune user event is generated.</summary>
    procedure ApplyNative;
    procedure ResetNative;
    /// <summary>Raise the first callback error captured at the C boundary, if any.</summary>
    procedure CheckCallback;
    property Host: PRuneHost read FHost;
    property Ribbon: TRuneRibbon read FRibbon;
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
  UiTree: UTF8String = '{"kind":"form","name":"NativeHost","w":900,"h":240,"fmx_layout":true,'+
    '"children":[{"kind":"ribbon","name":"Tools","align":"top","x":0,"y":0,"w":900,"h":132}]}';
  UiXml = '<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>'+
    '<tab id="home" keytip="H" label="Home"><group id="doc" label="Native document">'+
      '<button id="apply" keytip="A" label="Apply to native edit" size="large" imageMso="FileSave" onAction="ApplyNative"/>'+
      '<menu id="options" keytip="O" label="Options"><button id="mark" label="Mark document" onAction="MarkNative"/>'+
      '<button id="reset" label="Reset document" onAction="ResetNative"/></menu>'+
    '</group><group id="appearance" label="Theme">'+
      '<button id="sys" label="System" onAction="ThemeSystem"/>'+
      '<button id="light" label="Light" onAction="ThemeLight"/>'+
      '<button id="dark" label="Dark" onAction="ThemeDark"/>'+
    '</group></tab>'+
    '<tab id="inspect" keytip="I" label="Inspect"><group id="device" label="Document details">'+
      '<button id="report" keytip="R" label="Report" size="large" onAction="ReportNative"/>'+
      '<label id="summary" label="Review"/></group></tab>'+
    '</tabs></ribbon></customUI>';

function U(P: PAnsiChar): string;
begin
  if P=nil then Exit('');
{$IFDEF FPC}
  Result:=UTF8Decode(UTF8String(P));
{$ELSE}
  Result:=UTF8ToString(P);
{$ENDIF}
end;

function Prefix(const S: string; Limit: Integer): string;
begin
  Result:=Copy(S,1,Limit);
  if (Length(Result)>0) and (Ord(Result[Length(Result)])>=$D800) and (Ord(Result[Length(Result)])<=$DBFF) then
    SetLength(Result,Length(Result)-1);
end;

procedure Callback(Context: Pointer; Name,Kind,Payload: PAnsiChar); cdecl;
var Model: THybridDemoModel;
begin
  if Context=nil then Exit;
  Model:=THybridDemoModel(Context);
  try
    try
      if Model.FRibbon<>nil then Model.FRibbon.HandleEvent(U(Name),U(Kind),U(Payload));
    except on E:Exception do
      if Model.FFailure='' then Model.FFailure:=string(E.ClassName)+': '+string(E.Message);
    end;
  except end;
end;

constructor THybridDemoModel.Create;
begin
  inherited Create;
  InitializeDocument;
  FTheme:=rtmSystem;
  FStatus:='Ready';
  FHost:=rune_host_create(@Callback,Self);
  if FHost=nil then raise ERuneError.Create('Could not create Rune host');
  CheckRune('load hybrid Ribbon tree',rune_bridge_load_tree(FHost,PAnsiChar(UiTree)));
  FRibbon:=TRuneRibbon.Create(FHost,'Tools');
  FRibbon.OnAction:=RibbonAction;
  FRibbon.OnChange:=RibbonAction;
  FRibbon.OnNavigation:=RibbonAction;
  FRibbon.LoadXml(UiXml);
  SyncRibbon;
end;

destructor THybridDemoModel.Destroy;
begin
  FRibbon.Free;
  if FHost<>nil then rune_host_destroy(FHost);
  inherited;
end;

procedure THybridDemoModel.InitializeDocument;
begin
  FTitle:='Native Pascal document';
  FNotes:='Edit the native controls. Rune commands update this document.';
  FCategory:='Review';
  FIncluded:=True;
end;

procedure THybridDemoModel.SyncRibbon;
var LabelText: string;
begin
  LabelText:='Apply '+Prefix(FTitle,24);
  if not FLabelKnown or (FLastLabel<>LabelText) then begin
    FRibbon.SetLabel('apply',LabelText);
    FLastLabel:=LabelText; FLabelKnown:=True;
  end;
  if not FIncludedKnown or (FLastIncluded<>FIncluded) then begin
    FRibbon.SetEnabled('mark',FIncluded);
    FLastIncluded:=FIncluded; FIncludedKnown:=True;
  end;
  if not FCategoryKnown or (FLastCategory<>FCategory) then begin
    FRibbon.SetLabel('summary',FCategory);
    FLastCategory:=FCategory; FCategoryKnown:=True;
  end;
end;

procedure THybridDemoModel.Changed(const StatusText: string);
begin
  SyncRibbon;
  FStatus:=StatusText;
  if Assigned(FOnChanged) then FOnChanged(Self);
end;

procedure THybridDemoModel.SetTitle(const Value: string);
begin
  if FTitle=Value then Exit;
  FTitle:=Value; Changed('Native edit -> Rune label');
end;

procedure THybridDemoModel.SetNotes(const Value: string);
begin
  if FNotes=Value then Exit;
  FNotes:=Value; Changed('Native notes changed');
end;

procedure THybridDemoModel.SetCategory(const Value: string);
begin
  if not ((Value='Draft') or (Value='Review') or (Value='Final')) then
    raise ERuneError.Create('Unknown document category');
  if FCategory=Value then Exit;
  FCategory:=Value; Changed('Native selection -> Ribbon summary: '+Value);
end;

procedure THybridDemoModel.SetIncluded(Value: Boolean);
begin
  if FIncluded=Value then Exit;
  FIncluded:=Value; Changed('Native checkbox -> Ribbon Mark availability');
end;

procedure THybridDemoModel.SetTheme(Value: TRuneThemeMode);
begin
  SetRuneTheme(FHost,Value);
  FTheme:=Value; Changed('Theme policy changed by Pascal');
end;

procedure THybridDemoModel.ApplyNative;
begin
  FTitle:='From native button';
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
  if E.Callback='ApplyNative' then begin
    FTitle:='From Rune: ApplyNative'; Changed('Ribbon Apply -> native edit');
  end else if E.Callback='MarkNative' then begin
    FNotes:=FNotes+sLineBreak+'Marked by Rune'; Changed('Ribbon Mark -> native memo');
  end else if E.Callback='ResetNative' then begin
    InitializeDocument; Changed('Ribbon Reset -> native controls');
  end else if E.Callback='ReportNative' then begin
    FNotes:='Category: '+FCategory+sLineBreak+'Title: '+FTitle;
    Changed('Ribbon Report -> native memo');
  end else if E.Callback='ThemeSystem' then SetTheme(rtmSystem)
  else if E.Callback='ThemeLight' then SetTheme(rtmLight)
  else if E.Callback='ThemeDark' then SetTheme(rtmDark)
  else begin
    FStatus:='Rune event: '+E.EventKind+' / '+E.Id;
    if Assigned(FOnChanged) then FOnChanged(Self);
  end;
end;

procedure THybridDemoModel.CheckCallback;
begin
  if FFailure<>'' then raise ERuneError.Create(FFailure);
end;

end.
