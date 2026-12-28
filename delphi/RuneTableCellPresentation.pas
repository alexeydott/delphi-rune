// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneTableCellPresentation;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}SysUtils, Math, Character, Generics.Collections, {$ELSE}System.SysUtils, System.Math, System.Character, System.Generics.Collections, {$ENDIF}
 RuneErrors, RuneBindingJson, RuneRibbon, RuneTableModel, RuneWireUtf8;
type
  /// <summary>Stable shared icon source, not a file name or per-cell duplicated raster.</summary>
  TRuneTableCellAsset=record
    Key:TRuneTableKey;
    Icon:TRuneRibbonIcon;
    /// <summary>Copy the active artwork variant.</summary>
    class function Make(const AKey:TRuneTableKey;const AIcon:TRuneRibbonIcon):TRuneTableCellAsset;static;
  end;
  /// <summary>Complete bounded source artwork catalogue.</summary>
  TRuneTableCellAssets=array of TRuneTableCellAsset;
  /// <summary>Explicit row height in DIP (12..512); unspecified rows use 28.</summary>
  TRuneTableCellRowHeight=record
    RowKey:TRuneTableKey;HeightDIP:Single;
    /// <summary>Construct a finite explicit height; no automatic text measurement.</summary>
    class function Make(const Row:TRuneTableKey;Height:Single):TRuneTableCellRowHeight;static;
  end;
  /// <summary>Sparse explicit heights.</summary>
  TRuneTableCellRowHeights=array of TRuneTableCellRowHeight;
  /// <summary>Display mode, independent of the owner's source cell text.</summary>
  TRuneTableCellVisualMode=(rtcvmText,rtcvmIconOnly,rtcvmIconText,rtcvmBlank);
  /// <summary>Passive hover hint region, without a source callback.</summary>
  TRuneTableCellHintRegion=(rtchrNone,rtchrCell,rtchrIcon,rtchrLeadingCenter);
  /// <summary>Optional opaque #RRGGBB source colors for one visual state.</summary>
  TRuneTableCellColorRole=record
    /// <summary>True only for an explicitly authored background.</summary>
    HasBackground:Boolean;
    /// <summary>True only for an explicitly authored foreground.</summary>
    HasForeground:Boolean;
    /// <summary>Opaque source RGB, no alpha or premultiplication.</summary>
    Background:Cardinal;
    /// <summary>Opaque source RGB, no alpha or premultiplication.</summary>
    Foreground:Cardinal;
    /// <summary>Construct exact optional source roles; absent fields must be zero.</summary>
    class function Make(AHasBackground:Boolean;ABackground:Cardinal;
      AHasForeground:Boolean;AForeground:Cardinal):TRuneTableCellColorRole;static;
    /// <summary>True if either source role exists.</summary>
    function Present:Boolean;
  end;
  /// <summary>Source color state follows the exact active cell or explicit active-row appearance.</summary>
  TRuneTableCellColorScope=(rtccsActiveCell,rtccsActiveRow);
  /// <summary>One sparse cell decoration. Optional icon or leading-band source action is exclusive.</summary>
  TRuneTableCellDecoration=record
    RowKey,ColumnKey,AssetKey:TRuneTableKey;
    Mode:TRuneTableCellVisualMode;
    IconSize,Gap:Integer;
    Wrap,IconAction:Boolean;
    AccessibleName,HintText:string;
    HintRegion:TRuneTableCellHintRegion;
    /// <summary>Independent passive centered hint geometry; zero otherwise.</summary>
    HintWidthDIP,HintHeightDIP:Single;
    /// <summary>Distinct leading-band release action, mutually exclusive with IconAction.</summary>
    BandAction:Boolean;
    /// <summary>Full leading strip DIP width, zero when absent.</summary>
    BandWidthDIP:Single;
    /// <summary>Required actual artwork; artless actions remain unsupported.</summary>
    BandRequiresArt:Boolean;
    /// <summary>Independent final normal and selected opaque source colors, not blended.</summary>
    BaseColors,SelectedColors:TRuneTableCellColorRole;
    /// <summary>Active-row appearance is explicit and does not alter semantic active selection.</summary>
    SelectedColorScope:TRuneTableCellColorScope;
    /// <summary>Text only; optional wrapping within explicit height.</summary>
    class function Text(const Row,Column:TRuneTableKey;WrapText:Boolean=False):TRuneTableCellDecoration;static;
    /// <summary>Visually blank cell, preserving source text and explicit meaningful name.</summary>
    class function Blank(const Row,Column:TRuneTableKey;const Name:string):TRuneTableCellDecoration;static;
    /// <summary>Icon only; meaningful accessible name required.</summary>
    class function IconOnly(const Row,Column,Asset:TRuneTableKey;const Name:string;Size:Integer=16):TRuneTableCellDecoration;static;
    /// <summary>Icon plus source text; blank source text requires an accessible name.</summary>
    class function IconText(const Row,Column,Asset:TRuneTableKey;Size:Integer=16;IconGap:Integer=4;WrapText:Boolean=False):TRuneTableCellDecoration;static;
    /// <summary>Set a meaningful explicit cell name.</summary>
    function WithAccessibleName(const Value:string):TRuneTableCellDecoration;
    /// <summary>Set a bounded passive hint; normalize CRLF, reject lone CR.</summary>
    function WithHint(const Value:string;Region:TRuneTableCellHintRegion=rtchrCell):TRuneTableCellDecoration;
    /// <summary>Opt into a distinct pointer-only icon-release action, never a body double-click.</summary>
    function WithIconAction:TRuneTableCellDecoration;
    /// <summary>Author a separate passive leading-centered hint, not an action region.</summary>
    function WithCenteredHint(const Value:string;WidthDIP,HeightDIP:Single):TRuneTableCellDecoration;
    /// <summary>Author an exclusive full leading-band pointer action with real contained artwork.</summary>
    function WithLeadingBand(WidthDIP:Single;RequiresArt:Boolean=True):TRuneTableCellDecoration;
    /// <summary>Set independent source normal and selected color roles; omitted roles use theme.</summary>
    function WithColors(const Base,Selected:TRuneTableCellColorRole; Scope:TRuneTableCellColorScope=rtccsActiveCell):TRuneTableCellDecoration;
  end;
  /// <summary>Sparse decorations keyed by exact source cell.</summary>
  TRuneTableCellDecorations=array of TRuneTableCellDecoration;
  /// <summary>One eligible visible owner column's local filter-settings affordance.
  /// Active means a committed filter; the explicit localized name includes state if applicable.</summary>
  TRuneTableCellHeaderFilter=record
    ColumnKey:TRuneTableKey;
    Active:Boolean;
    AccessibleName:string;
    /// <summary>Construct one visible column filter affordance with its committed active state and explicit accessible name.</summary>
    class function Make(const Column:TRuneTableKey;AActive:Boolean;
      const Name:string):TRuneTableCellHeaderFilter;static;
  end;
  /// <summary>Complete collection of eligible visible column filter affordances in the source presentation.</summary>
  TRuneTableCellHeaderFilters=array of TRuneTableCellHeaderFilter;
  /// <summary>Immutable optional presentation of a complete owner cell page.</summary>
  /// <remarks>Default/None omits presentation and clears old artwork on replacement.
  /// Make with empty arrays authors an explicit empty presentation. Native validates all
  /// retained artwork, page membership, geometry and accessibility before publication.</remarks>
  TRuneTableCellPresentation=record
  private
    FPresent:Boolean;
    FAssets:TRuneTableCellAssets;
    FHeights:TRuneTableCellRowHeights;
    FCells:TRuneTableCellDecorations;
    FHeaderFilters:TRuneTableCellHeaderFilters;
    function GetHeaderFilters:TRuneTableCellHeaderFilters;
    function GetAssets:TRuneTableCellAssets;
    function GetRowHeights:TRuneTableCellRowHeights;
    function GetCells:TRuneTableCellDecorations;
  public
    /// <summary>Omit presentation from a complete page.</summary>
    class function None:TRuneTableCellPresentation;static;
    /// <summary>Validate and privately copy a complete presentation.</summary>
    class function Make(const Assets:array of TRuneTableCellAsset;
      const Heights:array of TRuneTableCellRowHeight;
      const Decorations:array of TRuneTableCellDecoration):TRuneTableCellPresentation;static;
    /// <summary>Return an immutable copy with exact complete eligible column filter metadata.
    /// Empty removes all affordances; body rows and press capability are independent.</summary>
    function WithHeaderFilters(const Filters:array of TRuneTableCellHeaderFilter):TRuneTableCellPresentation;
    /// <summary>Validate exact stable row/column membership and names against the source page.</summary>
    procedure ValidateFor(const Data:TRuneTableSnapshot;PressEnabled:Boolean);
    /// <summary>Encode the bounded named object; None must be omitted instead.</summary>
    function ToJson:string;
    /// <summary>True when explicitly authored.</summary>
    property Present:Boolean read FPresent;
    /// <summary>Independent artwork copy including PNG bytes.</summary>
    property Assets:TRuneTableCellAssets read GetAssets;
    /// <summary>Independent explicit heights.</summary>
    property RowHeights:TRuneTableCellRowHeights read GetRowHeights;
    /// <summary>Independent sparse cell decorations.</summary>
    property Cells:TRuneTableCellDecorations read GetCells;
    /// <summary>Independent complete eligible visible column filter affordances.</summary>
    property HeaderFilters:TRuneTableCellHeaderFilters read GetHeaderFilters;
  end;
/// <summary>Decode a strict named presentation object from native page readback.</summary>
function ReadRuneTableCellPresentation(Node:TRuneJsonValue):TRuneTableCellPresentation;
implementation
const MaxAssets=128;MaxRows=4096;MaxColumns=64;MaxCells=32768;
 MaxMetadata=4*1024*1024;MaxWire=16*1024*1024;MaxIcon=65536;MaxName=2048;MaxHint=4096;
procedure Bad(const Why:string);
begin raise ERuneProtocolError.Create('Owner cell presentation: '+Why) end;
function ByteCount(const S:string):Integer;
begin if Length(S)>MaxWire then Bad('wire bound');Result:=Length(WireEncode(S)) end;
procedure Charge(var Bytes:Integer;Count,Limit:Integer);
begin if (Count<0) or (Count>Limit-Bytes) then Bad('resource limit');Inc(Bytes,Count) end;
function Meaningful(const S:string):Boolean;
var I,C:Integer;
begin
 for I:=1 to Length(S) do begin C:=Ord(S[I]);
  if not ((C>=9) and (C<=13)) and (C<>$20) and (C<>$85) and (C<>$A0) and
   (C<>$1680) and not ((C>=$2000) and (C<=$200A)) and (C<>$2028) and
   (C<>$2029) and (C<>$202F) and (C<>$205F) and (C<>$3000) then Exit(True)
 end;Result:=False
end;
procedure Plain(const S:string;Limit:Integer;Lines:Boolean);
var I,C,N:Integer;
begin
 if (Length(S)>Limit) or not Meaningful(S) or (ByteCount(S)>Limit) then Bad('invalid text');
 N:=1;for I:=1 to Length(S) do begin C:=Ord(S[I]);
  if Lines and (C=10) then Inc(N)
  else if (C<32) or ((C>=127) and (C<=159)) or (C=$2028) or (C=$2029) then Bad('unexpected text control')
 end;if N>16 then Bad('hint exceeds 16 lines')
end;
procedure RequireExplicitName(const Value:string);
var I:Integer;Found:Boolean;
begin
 Plain(Value,MaxName,False);I:=1;Found:=False;
 // The FPC indexed overload is 1-based. Delphi's nondeprecated Char
 // helper is 0-based (the old TCharacter overload forwarded Index-1).
 // Native remains authoritative for scalar validation.
 while I<=Length(Value) do begin
{$IFDEF FPC}
   if TCharacter.IsLetter(Value,I) or TCharacter.IsNumber(Value,I) then Found:=True;
{$ELSE}
   if Char.IsLetter(Value,I-1) or Char.IsNumber(Value,I-1) then Found:=True;
{$ENDIF}
   if (Ord(Value[I])>=$D800) and (Ord(Value[I])<=$DBFF) then Inc(I);Inc(I)
 end;
 if not Found then Bad('blank or art-independent cell needs meaningful accessible name')
end;
function HasArt(Mode:TRuneTableCellVisualMode):Boolean;
begin Result:=Mode in [rtcvmIconOnly,rtcvmIconText] end;
function ValidRegion(Value:Single):Boolean;
begin Result:=not IsNan(Value) and not IsInfinite(Value) and (Value>=4) and (Value<=128) end;
function TRuneTableCellColorRole.Present:Boolean;
begin Result:=HasBackground or HasForeground end;
class function TRuneTableCellColorRole.Make(AHasBackground:Boolean;ABackground:Cardinal;
 AHasForeground:Boolean;AForeground:Cardinal):TRuneTableCellColorRole;
begin
 if (ABackground>$FFFFFF) or (AForeground>$FFFFFF) or (not AHasBackground and (ABackground<>0)) or
   (not AHasForeground and (AForeground<>0)) then Bad('invalid opaque source color');
 Result.HasBackground:=AHasBackground;Result.Background:=ABackground;
 Result.HasForeground:=AHasForeground;Result.Foreground:=AForeground
end;
procedure CheckColorRole(const Role:TRuneTableCellColorRole);
begin TRuneTableCellColorRole.Make(Role.HasBackground,Role.Background,Role.HasForeground,Role.Foreground) end;
function CopyIcon(const I:TRuneRibbonIcon):TRuneRibbonIcon;
begin
 case I.Kind of
  rikFont:begin Plain(I.FontFamily,256,False);Plain(I.GlyphText,96,False);Result:=TRuneRibbonIcon.Font(I.FontFamily,I.GlyphText) end;
  rikSvg:begin if (I.SvgText='') or (Length(I.SvgText)>MaxIcon) or (ByteCount(I.SvgText)>MaxIcon) then Bad('invalid SVG');Result:=TRuneRibbonIcon.Svg(I.SvgText) end;
  rikPng:begin if (Length(I.PngBytes)=0) or (Length(I.PngBytes)>MaxIcon) then Bad('invalid PNG');Result:=TRuneRibbonIcon.Png(I.PngBytes) end;
 else Bad('artwork required');Result:=Default(TRuneRibbonIcon) end
end;
class function TRuneTableCellAsset.Make(const AKey:TRuneTableKey;const AIcon:TRuneRibbonIcon):TRuneTableCellAsset;
begin if not AKey.Valid then Bad('invalid artwork key');Result.Key:=AKey;Result.Icon:=CopyIcon(AIcon) end;
class function TRuneTableCellRowHeight.Make(const Row:TRuneTableKey;Height:Single):TRuneTableCellRowHeight;
begin if not Row.Valid or IsNan(Height) or IsInfinite(Height) or (Height<12) or (Height>512) then Bad('invalid height');
 Result.RowKey:=Row;Result.HeightDIP:=Height end;
class function TRuneTableCellDecoration.Text(const Row,Column:TRuneTableKey;WrapText:Boolean):TRuneTableCellDecoration;
begin if not Row.Valid or not Column.Valid then Bad('invalid cell');Result:=Default(TRuneTableCellDecoration);
 Result.RowKey:=Row;Result.ColumnKey:=Column;Result.Wrap:=WrapText end;
class function TRuneTableCellDecoration.Blank(const Row,Column:TRuneTableKey;const Name:string):TRuneTableCellDecoration;
begin Result:=Text(Row,Column);RequireExplicitName(Name);Result.Mode:=rtcvmBlank;Result.AccessibleName:=Name end;
class function TRuneTableCellDecoration.IconOnly(const Row,Column,Asset:TRuneTableKey;const Name:string;Size:Integer):TRuneTableCellDecoration;
begin Result:=Text(Row,Column);if not Asset.Valid or (Size<4) or (Size>96) then Bad('invalid icon');
 Plain(Name,MaxName,False);Result.Mode:=rtcvmIconOnly;Result.AssetKey:=Asset;Result.IconSize:=Size;Result.AccessibleName:=Name end;
class function TRuneTableCellDecoration.IconText(const Row,Column,Asset:TRuneTableKey;Size,IconGap:Integer;WrapText:Boolean):TRuneTableCellDecoration;
begin Result:=Text(Row,Column,WrapText);if not Asset.Valid or (Size<4) or (Size>96) or (IconGap<0) or (IconGap>32) then Bad('invalid icon layout');
 Result.Mode:=rtcvmIconText;Result.AssetKey:=Asset;Result.IconSize:=Size;Result.Gap:=IconGap end;
function TRuneTableCellDecoration.WithAccessibleName(const Value:string):TRuneTableCellDecoration;
begin Plain(Value,MaxName,False);Result:=Self;Result.AccessibleName:=Value end;
function TRuneTableCellDecoration.WithHint(const Value:string;Region:TRuneTableCellHintRegion):TRuneTableCellDecoration;
var S:string;I,N:Integer;
begin
 if (Length(Value)>2*MaxHint) or (Region in [rtchrNone,rtchrLeadingCenter]) or ((Region=rtchrIcon) and not HasArt(Mode)) then Bad('invalid hint');
 SetLength(S,Length(Value));I:=1;N:=0;
 while I<=Length(Value) do begin
  if Value[I]=#13 then begin if (I=Length(Value)) or (Value[I+1]<>#10) then Bad('lone CR');Inc(I) end;
  Inc(N);S[N]:=Value[I];Inc(I)
 end;SetLength(S,N);Plain(S,MaxHint,True);Result:=Self;Result.HintText:=S;Result.HintRegion:=Region;Result.HintWidthDIP:=0;Result.HintHeightDIP:=0
end;
function TRuneTableCellDecoration.WithIconAction:TRuneTableCellDecoration;
begin if not HasArt(Mode) or BandAction then Bad('icon action needs exclusive artwork');Result:=Self;Result.IconAction:=True end;
function TRuneTableCellDecoration.WithCenteredHint(const Value:string;WidthDIP,HeightDIP:Single):TRuneTableCellDecoration;
begin
 if not ValidRegion(WidthDIP) or not ValidRegion(HeightDIP) then Bad('invalid centered hint geometry');
 Result:=WithHint(Value,rtchrCell);Result.HintRegion:=rtchrLeadingCenter;Result.HintWidthDIP:=WidthDIP;Result.HintHeightDIP:=HeightDIP
end;
function TRuneTableCellDecoration.WithLeadingBand(WidthDIP:Single;RequiresArt:Boolean):TRuneTableCellDecoration;
begin
 if not RequiresArt then Bad('art-independent source region actions are unsupported');
 if not ValidRegion(WidthDIP) or not HasArt(Mode) or IconAction then Bad('invalid exclusive leading band');
 Result:=Self;Result.BandAction:=True;Result.BandWidthDIP:=WidthDIP;Result.BandRequiresArt:=True
end;
function TRuneTableCellDecoration.WithColors(const Base,Selected:TRuneTableCellColorRole;Scope:TRuneTableCellColorScope):TRuneTableCellDecoration;
begin
 CheckColorRole(Base);CheckColorRole(Selected);if not (Scope in [rtccsActiveCell,rtccsActiveRow]) or ((Scope=rtccsActiveRow) and not (Base.Present or Selected.Present)) then Bad('invalid selected color scope');Result:=Self;Result.BaseColors:=Base;Result.SelectedColors:=Selected;Result.SelectedColorScope:=Scope
end;
procedure CheckDecoration(const C:TRuneTableCellDecoration;var Bytes:Integer);
begin
 if not C.RowKey.Valid or not C.ColumnKey.Valid then Bad('invalid decorated cell');
 Charge(Bytes,ByteCount(C.RowKey.Wire),MaxMetadata);Charge(Bytes,ByteCount(C.ColumnKey.Wire),MaxMetadata);
 if C.AccessibleName<>'' then begin Plain(C.AccessibleName,MaxName,False);Charge(Bytes,ByteCount(C.AccessibleName),MaxMetadata) end;
 case C.HintRegion of
  rtchrNone:if (C.HintText<>'') or (C.HintWidthDIP<>0) or (C.HintHeightDIP<>0) then Bad('hint region required');
  rtchrCell,rtchrIcon:begin
   if (C.HintWidthDIP<>0) or (C.HintHeightDIP<>0) then Bad('hint geometry requires leading center');
   Plain(C.HintText,MaxHint,True);Charge(Bytes,ByteCount(C.HintText),MaxMetadata) end;
  rtchrLeadingCenter:begin
   if not ValidRegion(C.HintWidthDIP) or not ValidRegion(C.HintHeightDIP) then Bad('invalid centered hint geometry');
   Plain(C.HintText,MaxHint,True);Charge(Bytes,ByteCount(C.HintText),MaxMetadata);Charge(Bytes,32,MaxMetadata) end;
 else Bad('invalid hint region') end;
 case C.Mode of
  rtcvmText,rtcvmBlank:begin
   if C.AssetKey.Valid or (C.IconSize<>0) or (C.Gap<>0) or C.IconAction or (C.HintRegion=rtchrIcon) then Bad('plain cell has icon fields');
   if C.Mode=rtcvmBlank then begin if C.Wrap then Bad('blank cell cannot wrap');RequireExplicitName(C.AccessibleName) end
  end;
  rtcvmIconOnly,rtcvmIconText:begin
   if not C.AssetKey.Valid or (C.IconSize<4) or (C.IconSize>96) or (C.Gap<0) or (C.Gap>32) then Bad('invalid icon layout');
   if (C.Mode=rtcvmIconOnly) and ((C.AccessibleName='') or C.Wrap or (C.Gap<>0)) then Bad('icon-only requires name, no gap or wrap');
   Charge(Bytes,ByteCount(C.AssetKey.Wire),MaxMetadata)
  end;
 else Bad('invalid display mode') end;
 if C.BandAction then begin
  if not C.BandRequiresArt then Bad('art-independent source region actions are unsupported');
  if C.IconAction or not HasArt(C.Mode) or not ValidRegion(C.BandWidthDIP) then Bad('invalid exclusive leading band');
  Charge(Bytes,48,MaxMetadata)
 end else if C.BandRequiresArt or (C.BandWidthDIP<>0) then Bad('leading band action required');
 CheckColorRole(C.BaseColors);CheckColorRole(C.SelectedColors);
 if not (C.SelectedColorScope in [rtccsActiveCell,rtccsActiveRow]) or ((C.SelectedColorScope=rtccsActiveRow) and not (C.BaseColors.Present or C.SelectedColors.Present)) then Bad('invalid selected color scope');
 if C.BaseColors.Present or C.SelectedColors.Present then Charge(Bytes,96,MaxMetadata)
end;
class function TRuneTableCellPresentation.None:TRuneTableCellPresentation;
begin Result:=Default(TRuneTableCellPresentation) end;
class function TRuneTableCellPresentation.Make(const Assets:array of TRuneTableCellAsset;const Heights:array of TRuneTableCellRowHeight;
 const Decorations:array of TRuneTableCellDecoration):TRuneTableCellPresentation;
var Keys,Rows,Seen:TDictionary<string,Boolean>;Kinds:TDictionary<string,TRuneRibbonIconKind>;I,Bytes:Integer;C:TRuneTableCellDecoration;K:string;Pair:TPair<string,Boolean>;
begin
 if (Length(Assets)>MaxAssets) or (Length(Heights)>MaxRows) or (Length(Decorations)>MaxCells) then Bad('too many presentation records');
 Result:=Default(TRuneTableCellPresentation);Keys:=nil;Rows:=nil;Seen:=nil;Kinds:=nil;Bytes:=0;
 try
  Keys:=TDictionary<string,Boolean>.Create;Rows:=TDictionary<string,Boolean>.Create;Seen:=TDictionary<string,Boolean>.Create;Kinds:=TDictionary<string,TRuneRibbonIconKind>.Create;
  SetLength(Result.FAssets,Length(Assets));SetLength(Result.FHeights,Length(Heights));SetLength(Result.FCells,Length(Decorations));
  for I:=0 to High(Assets) do begin
   Result.FAssets[I]:=TRuneTableCellAsset.Make(Assets[I].Key,Assets[I].Icon);
   K:=Assets[I].Key.Wire;if Keys.ContainsKey(K) then Bad('duplicate artwork');Keys.Add(K,False);Kinds.Add(K,Assets[I].Icon.Kind);Charge(Bytes,ByteCount(K),MaxMetadata);
   if Assets[I].Icon.Kind=rikFont then begin Charge(Bytes,ByteCount(Assets[I].Icon.FontFamily),MaxMetadata);Charge(Bytes,ByteCount(Assets[I].Icon.GlyphText),MaxMetadata) end
  end;
  for I:=0 to High(Heights) do begin
   Result.FHeights[I]:=TRuneTableCellRowHeight.Make(Heights[I].RowKey,Heights[I].HeightDIP);
   K:=Heights[I].RowKey.Wire;if Rows.ContainsKey(K) then Bad('duplicate height');Rows.Add(K,True);Charge(Bytes,ByteCount(K),MaxMetadata)
  end;
  for I:=0 to High(Decorations) do begin
   C:=Decorations[I];CheckDecoration(C,Bytes);K:=C.RowKey.Wire+#0+C.ColumnKey.Wire;
   if Seen.ContainsKey(K) then Bad('duplicate cell decoration');Seen.Add(K,True);
   if HasArt(C.Mode) then begin K:=C.AssetKey.Wire;if not Keys.ContainsKey(K) then Bad('unknown artwork');if C.BandAction and (Kinds[K]=rikFont) then Bad('leading band needs validated PNG or SVG artwork');Keys[K]:=True end;
   Result.FCells[I]:=C
  end;
  for Pair in Keys do if not Pair.Value then Bad('unused artwork');
  Result.FPresent:=True
 finally Kinds.Free;Seen.Free;Rows.Free;Keys.Free end
end;
function TRuneTableCellPresentation.GetAssets:TRuneTableCellAssets;
var I:Integer;
begin Result:=nil;SetLength(Result,Length(FAssets));for I:=0 to High(FAssets) do Result[I]:=TRuneTableCellAsset.Make(FAssets[I].Key,FAssets[I].Icon) end;
function TRuneTableCellPresentation.GetRowHeights:TRuneTableCellRowHeights;
begin Result:=Copy(FHeights,0,Length(FHeights)) end;
function TRuneTableCellPresentation.GetCells:TRuneTableCellDecorations;
begin Result:=Copy(FCells,0,Length(FCells)) end;
class function TRuneTableCellHeaderFilter.Make(const Column:TRuneTableKey;AActive:Boolean;
  const Name:string):TRuneTableCellHeaderFilter;
begin
 if not Column.Valid then Bad('invalid header filter column');
 RequireExplicitName(Name);
 Result.ColumnKey:=Column;Result.Active:=AActive;Result.AccessibleName:=Name
end;
function TRuneTableCellPresentation.GetHeaderFilters:TRuneTableCellHeaderFilters;
begin Result:=Copy(FHeaderFilters,0,Length(FHeaderFilters)) end;
function TRuneTableCellPresentation.WithHeaderFilters(const Filters:array of TRuneTableCellHeaderFilter):TRuneTableCellPresentation;
var Seen:TDictionary<string,Boolean>;I,Bytes:Integer;A:TRuneTableCellAsset;H:TRuneTableCellRowHeight;D:TRuneTableCellDecoration;F:TRuneTableCellHeaderFilter;
begin
 if Length(Filters)>MaxColumns then Bad('too many header filter columns');
 Result:=Self;Result.FHeaderFilters:=nil;Bytes:=0;
 // Same metadata budget as Make, including existing complete sparse artwork.
 for A in FAssets do begin Charge(Bytes,ByteCount(A.Key.Wire),MaxMetadata);
  if A.Icon.Kind=rikFont then begin Charge(Bytes,ByteCount(A.Icon.FontFamily),MaxMetadata);Charge(Bytes,ByteCount(A.Icon.GlyphText),MaxMetadata) end
 end;
 for H in FHeights do Charge(Bytes,ByteCount(H.RowKey.Wire),MaxMetadata);
 for D in FCells do CheckDecoration(D,Bytes);
 Seen:=TDictionary<string,Boolean>.Create;
 try
  SetLength(Result.FHeaderFilters,Length(Filters));
  for I:=0 to High(Filters) do begin
   F:=TRuneTableCellHeaderFilter.Make(Filters[I].ColumnKey,Filters[I].Active,Filters[I].AccessibleName);
   if Seen.ContainsKey(F.ColumnKey.Wire) then Bad('duplicate header filter column');
   Seen.Add(F.ColumnKey.Wire,True);Charge(Bytes,ByteCount(F.ColumnKey.Wire),MaxMetadata);Charge(Bytes,ByteCount(F.AccessibleName),MaxMetadata);
   Result.FHeaderFilters[I]:=F
  end
 finally Seen.Free end;
 if Length(Filters)>0 then Result.FPresent:=True
end;
procedure TRuneTableCellPresentation.ValidateFor(const Data:TRuneTableSnapshot;PressEnabled:Boolean);
var Rows,Cols:TDictionary<string,Integer>;I,R,C:Integer;D:TRuneTableCellDecoration;H:TRuneTableCellRowHeight;HF:TRuneTableCellHeaderFilter;Height:Double;
 Actual:TArray<Single>;W,RowH,PX,PY,AW,AH,Art,Gap:Single;
begin
 if not FPresent then Exit;
 if (Length(Data.Rows)>MaxRows) or (Length(Data.Columns)>MaxColumns) then Bad('source page bound');
 Rows:=nil;Cols:=nil;
 try
  Rows:=TDictionary<string,Integer>.Create;Cols:=TDictionary<string,Integer>.Create;
  for I:=0 to High(Data.Rows) do begin
   if not Data.Rows[I].Key.Valid or (Length(Data.Rows[I].Cells)<>Length(Data.Columns)) or Rows.ContainsKey(Data.Rows[I].Key.Wire) then Bad('invalid source row');
   Rows.Add(Data.Rows[I].Key.Wire,I)
  end;
  for I:=0 to High(Data.Columns) do begin
   if not Data.Columns[I].Key.Valid or Cols.ContainsKey(Data.Columns[I].Key.Wire) then Bad('invalid source column');
   Cols.Add(Data.Columns[I].Key.Wire,I)
  end;
  for HF in FHeaderFilters do if not Cols.ContainsKey(HF.ColumnKey.Wire) then Bad('unknown header filter column');
  Height:=28.0*Length(Data.Rows);SetLength(Actual,Length(Data.Rows));for I:=0 to High(Actual) do Actual[I]:=28;
  for H in FHeights do begin
   if not Rows.TryGetValue(H.RowKey.Wire,R) then Bad('unknown height row');
   Actual[R]:=H.HeightDIP;Height:=Height-28.0+H.HeightDIP
  end;
  if Height>1048576.0 then Bad('row height prefix exceeds geometry bound');
  for D in FCells do begin
   if not Rows.TryGetValue(D.RowKey.Wire,R) or not Cols.TryGetValue(D.ColumnKey.Wire,C) then Bad('unknown decorated cell');
   if (D.Mode=rtcvmIconText) and not Meaningful(Data.Rows[R].Cells[C]) and (D.AccessibleName='') then Bad('blank icon-text needs name');
   if (D.IconAction or D.BandAction) and not PressEnabled then Bad('source action needs press capability');
   W:=Data.Columns[C].Width;RowH:=Actual[R];
   if (D.HintRegion=rtchrLeadingCenter) and ((D.HintWidthDIP>W) or (D.HintHeightDIP>RowH)) then Bad('hint exceeds cell extent');
   if D.BandAction then begin
    PX:=Min(5.0,W*0.25);PY:=Min(5.0,RowH*0.25);AW:=Max(0.0,W-2*PX);AH:=Max(0.0,RowH-2*PY);Art:=D.IconSize;
    if (D.BandWidthDIP>W) or (Art>AW) or (Art>AH) then Bad('leading band artwork does not fit');
    if D.Mode=rtcvmIconOnly then begin if (W+Art)*0.5>D.BandWidthDIP then Bad('centered artwork outside band') end
    else begin Gap:=Min(D.Gap,Max(0.0,AW-2.0)/3.0);if (Art>Max(0.0,AW-Gap)*0.5) or (PX+Art>D.BandWidthDIP) then Bad('leading artwork outside band') end
   end
  end
 finally Cols.Free;Rows.Free end
end;
function BoolWire(B:Boolean):string;
begin if B then Result:='true' else Result:='false' end;
function FloatWire(V:Single):string;
var F:TFormatSettings;
begin {$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF} F.DecimalSeparator:='.';F.ThousandSeparator:=#0;Result:=string(FloatToStrF(V,ffGeneral,9,0,F)) end;
function TRuneTableCellPresentation.ToJson:string;
const Modes:array[TRuneTableCellVisualMode]of string=('text','icon_only','icon_text','blank');
var W:TRuneJsonBuilder;I,Bytes:Integer;D:TRuneTableCellDecoration;
 procedure Add(const S:string);begin Charge(Bytes,ByteCount(S),MaxWire-1024);W.Append(S) end;
 procedure Comma(Index:Integer);begin if Index>0 then Add(',') end;
 procedure ColorRole(const Role:TRuneTableCellColorRole);
 begin Add('{');if Role.HasBackground then Add('"background":"#'+LowerCase(string(IntToHex(Role.Background,6)))+'"');
  if Role.HasForeground then begin if Role.HasBackground then Add(',');Add('"foreground":"#'+LowerCase(string(IntToHex(Role.Foreground,6)))+'"') end;Add('}')
 end;
begin
 if not FPresent then Bad('absent presentation must be omitted');
 W:=TRuneJsonBuilder.Create;Bytes:=0;
 try
  Add('{"assets":[');
  for I:=0 to High(FAssets) do begin Comma(I);Add('{"key":'+RuneBindingQuote(FAssets[I].Key.Wire)+',"icon":'+RuneRibbonIconJson(FAssets[I].Icon)+'}') end;
  Add('],"row_heights":[');
  for I:=0 to High(FHeights) do begin Comma(I);Add('{"row":'+RuneBindingQuote(FHeights[I].RowKey.Wire)+',"height_dip":'+FloatWire(FHeights[I].HeightDIP)+'}') end;
  Add('],"cells":[');
  for I:=0 to High(FCells) do begin D:=FCells[I];Comma(I);
   Add('{"row":'+RuneBindingQuote(D.RowKey.Wire)+',"column":'+RuneBindingQuote(D.ColumnKey.Wire)+',"mode":"'+Modes[D.Mode]+'"');
   if HasArt(D.Mode) then begin
    Add(',"icon":'+RuneBindingQuote(D.AssetKey.Wire)+',"icon_size":'+string(IntToStr(D.IconSize)));
    if D.Mode=rtcvmIconText then Add(',"gap":'+string(IntToStr(D.Gap)))
   end;
   Add(',"wrap":'+BoolWire(D.Wrap)+',"icon_action":'+BoolWire(D.IconAction));
   if D.AccessibleName<>'' then Add(',"accessible_name":'+RuneBindingQuote(D.AccessibleName));
   if D.HintRegion<>rtchrNone then begin
    case D.HintRegion of rtchrCell:Add(',"hint":{"region":"cell","text":');
     rtchrIcon:Add(',"hint":{"region":"icon","text":');
     rtchrLeadingCenter:Add(',"hint":{"region":"leading_center","text":');
    end;
    Add(RuneBindingQuote(D.HintText));
    if D.HintRegion=rtchrLeadingCenter then Add(',"width_dip":'+FloatWire(D.HintWidthDIP)+',"height_dip":'+FloatWire(D.HintHeightDIP));
    Add('}')
   end;
   if D.BandAction then Add(',"action_region":{"kind":"leading_band","width_dip":'+FloatWire(D.BandWidthDIP)+',"requires_art":true}');
   if D.BaseColors.Present or D.SelectedColors.Present then begin
    Add(',"colors":{');if D.BaseColors.Present then begin Add('"base":');ColorRole(D.BaseColors) end;
    if D.SelectedColors.Present then begin if D.BaseColors.Present then Add(',');Add('"selected":');ColorRole(D.SelectedColors) end;
    if D.SelectedColorScope=rtccsActiveRow then Add(',"selected_scope":"active_row"');
    Add('}')
   end;Add('}')
  end;Add(']');
  if Length(FHeaderFilters)>0 then begin
   Add(',"header_filters":[');
   for I:=0 to High(FHeaderFilters) do begin Comma(I);
    Add('{"column":'+RuneBindingQuote(FHeaderFilters[I].ColumnKey.Wire)+',"active":'+BoolWire(FHeaderFilters[I].Active)+
      ',"accessible_name":'+RuneBindingQuote(FHeaderFilters[I].AccessibleName)+'}')
   end;
   Add(']')
  end;Add('}');Result:=W.Value
 finally W.Free end
end;
procedure Shape(N:TRuneJsonValue;K:TRuneJsonKind;Count:Integer=-1);
begin if (N=nil) or (N.Kind<>K) or ((Count>=0) and (N.Count<>Count)) then Bad('unexpected JSON shape') end;
function Field(N:TRuneJsonValue;const Name:string;K:TRuneJsonKind):TRuneJsonValue;
begin Shape(N,jkObject);Result:=N.Field(Name);Shape(Result,K) end;
function ReadKey(N:TRuneJsonValue;const Name:string):TRuneTableKey;
begin try Result:=TRuneTableKey.FromWire(Field(N,Name,jkString).Text) except on E:ERuneTableModelError do Bad(string(E.Message)) end end;
function ReadUInt(N:TRuneJsonValue;const Name:string;Max:UInt64):Integer;
var V:UInt64;
begin V:=RuneBindingUInt(Field(N,Name,jkNumber));if V>Max then Bad('layout bound');Result:=Integer(V) end;
function ReadBool(N:TRuneJsonValue;const Name:string):Boolean;
begin Result:=Field(N,Name,jkBoolean).Text='true' end;
function Hex(C:Char):Integer;
begin case C of '0'..'9':Result:=Ord(C)-Ord('0');'a'..'f':Result:=Ord(C)-Ord('a')+10;
 'A'..'F':Result:=Ord(C)-Ord('A')+10;else Bad('invalid PNG hex');Result:=0 end end;
function ReadIcon(N:TRuneJsonValue):TRuneRibbonIcon;
var K,S:string;B:TBytes;I:Integer;
begin
 Shape(N,jkObject);K:=Field(N,'kind',jkString).Text;
 if K='font' then begin Shape(N,jkObject,3);Result:=TRuneRibbonIcon.Font(Field(N,'family',jkString).Text,Field(N,'glyph',jkString).Text) end
 else if K='svg' then begin Shape(N,jkObject,2);Result:=TRuneRibbonIcon.Svg(Field(N,'svg',jkString).Text) end
 else if K='png' then begin Shape(N,jkObject,2);S:=Field(N,'png',jkString).Text;
  if (Length(S)=0) or (Length(S)>2*MaxIcon) or Odd(Length(S)) then Bad('invalid PNG hex length');
  SetLength(B,Length(S) div 2);for I:=0 to High(B) do B[I]:=Byte(Hex(S[2*I+1])*16+Hex(S[2*I+2]));
  Result:=TRuneRibbonIcon.Png(B)
 end else begin Bad('unknown artwork');Result:=Default(TRuneRibbonIcon) end
end;
function ReadRegionDIP(N:TRuneJsonValue;const Name:string):Single;
var F:TFormatSettings;V:Double;S:string;
begin
 {$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF}F.DecimalSeparator:='.';F.ThousandSeparator:=#0;
 S:=Field(N,Name,jkNumber).Text;
 if not TryStrToFloat({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF},V,F) or IsNan(V) or IsInfinite(V) or (V<4) or (V>128) then Bad('invalid region geometry');
 Result:=V
end;
function ReadRGB(N:TRuneJsonValue):Cardinal;
var S:string;I:Integer;
begin Shape(N,jkString);S:=N.Text;if (Length(S)<>7) or (S[1]<>'#') then Bad('invalid opaque source color');
 Result:=0;for I:=2 to 7 do Result:=Result*16+Cardinal(Hex(S[I]))
end;
function ReadColorRole(N:TRuneJsonValue):TRuneTableCellColorRole;
var V:TRuneJsonValue;HB,HF:Boolean;B,F:Cardinal;Count:Integer;
begin
 Shape(N,jkObject);B:=0;F:=0;Count:=0;V:=N.Field('background');HB:=V<>nil;if HB then begin B:=ReadRGB(V);Inc(Count) end;
 V:=N.Field('foreground');HF:=V<>nil;if HF then begin F:=ReadRGB(V);Inc(Count) end;
 Shape(N,jkObject,Count);if Count=0 then Bad('empty color role');Result:=TRuneTableCellColorRole.Make(HB,B,HF,F)
end;
function ReadDecoration(N:TRuneJsonValue):TRuneTableCellDecoration;
var Mode,Name,Region,Hint:string;R,C,A:TRuneTableKey;V,H,Z:TRuneJsonValue;Count,RoleCount:Integer;W,Action:Boolean;Base,Selected:TRuneTableCellColorRole;Scope:TRuneTableCellColorScope;
begin
 Shape(N,jkObject);R:=ReadKey(N,'row');C:=ReadKey(N,'column');Mode:=Field(N,'mode',jkString).Text;
 W:=ReadBool(N,'wrap');Action:=ReadBool(N,'icon_action');Count:=5;Name:='';
 V:=N.Field('accessible_name');if V<>nil then begin Shape(V,jkString);Name:=V.Text;Plain(Name,MaxName,False);Inc(Count) end;
 if Mode='text' then Result:=TRuneTableCellDecoration.Text(R,C,W)
 else if Mode='blank' then begin if W then Bad('blank cell cannot wrap');Result:=TRuneTableCellDecoration.Blank(R,C,Name) end
 else begin A:=ReadKey(N,'icon');Inc(Count,2);
  if Mode='icon_only' then begin if W then Bad('icon-only wrap');Result:=TRuneTableCellDecoration.IconOnly(R,C,A,Name,ReadUInt(N,'icon_size',96)) end
  else if Mode='icon_text' then begin Inc(Count);Result:=TRuneTableCellDecoration.IconText(R,C,A,ReadUInt(N,'icon_size',96),ReadUInt(N,'gap',32),W) end
  else begin Bad('unknown display mode');Result:=Default(TRuneTableCellDecoration) end
 end;
 if Name<>'' then Result:=Result.WithAccessibleName(Name);H:=N.Field('hint');
 if H<>nil then begin Inc(Count);Shape(H,jkObject);Region:=Field(H,'region',jkString).Text;Hint:=Field(H,'text',jkString).Text;
  Plain(Hint,MaxHint,True);
  if Region='leading_center' then begin Shape(H,jkObject,4);Result:=Result.WithCenteredHint(Hint,ReadRegionDIP(H,'width_dip'),ReadRegionDIP(H,'height_dip')) end
  else begin Shape(H,jkObject,2);if Region='cell' then Result:=Result.WithHint(Hint,rtchrCell) else if Region='icon' then Result:=Result.WithHint(Hint,rtchrIcon) else Bad('unknown hint region') end
 end;
 if Action then Result:=Result.WithIconAction;
 V:=N.Field('action_region');if V<>nil then begin Inc(Count);Shape(V,jkObject,3);
  if Field(V,'kind',jkString).Text<>'leading_band' then Bad('unknown action region');
  Result:=Result.WithLeadingBand(ReadRegionDIP(V,'width_dip'),ReadBool(V,'requires_art'))
 end;
 V:=N.Field('colors');if V<>nil then begin Inc(Count);Shape(V,jkObject);RoleCount:=0;Base:=Default(TRuneTableCellColorRole);Selected:=Base;
  Z:=V.Field('base');if Z<>nil then begin Inc(RoleCount);Base:=ReadColorRole(Z) end;
  Z:=V.Field('selected');if Z<>nil then begin Inc(RoleCount);Selected:=ReadColorRole(Z) end;
  if RoleCount=0 then Bad('empty color roles');Scope:=rtccsActiveCell;
  Z:=V.Field('selected_scope');if Z<>nil then begin Inc(RoleCount);Shape(Z,jkString);
   if Z.Text='active_row' then Scope:=rtccsActiveRow else if Z.Text<>'active_cell' then Bad('invalid selected color scope')
  end;
  Shape(V,jkObject,RoleCount);Result:=Result.WithColors(Base,Selected,Scope)
 end;Shape(N,jkObject,Count)
end;
function ReadRuneTableCellPresentation(Node:TRuneJsonValue):TRuneTableCellPresentation;
var A,H,C,N,FH:TRuneJsonValue;Assets:TRuneTableCellAssets;Heights:TRuneTableCellRowHeights;Cells:TRuneTableCellDecorations;
 Filters:TRuneTableCellHeaderFilters;I:Integer;F:TFormatSettings;V:Double;Height:Single;
begin
 Shape(Node,jkObject);FH:=Node.Field('header_filters');
 if FH=nil then Shape(Node,jkObject,3) else begin Shape(Node,jkObject,4);Shape(FH,jkArray);
  if FH.Count>MaxColumns then Bad('too many header filter columns') end;
 A:=Field(Node,'assets',jkArray);H:=Field(Node,'row_heights',jkArray);C:=Field(Node,'cells',jkArray);
 if (A.Count>MaxAssets) or (H.Count>MaxRows) or (C.Count>MaxCells) then Bad('too many readback records');
 SetLength(Assets,A.Count);SetLength(Heights,H.Count);SetLength(Cells,C.Count);
 for I:=0 to A.Count-1 do begin N:=A.Child(I);Shape(N,jkObject,2);Assets[I]:=TRuneTableCellAsset.Make(ReadKey(N,'key'),ReadIcon(N.Field('icon'))) end;
 {$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF} F.DecimalSeparator:='.';F.ThousandSeparator:=#0;
 for I:=0 to H.Count-1 do begin N:=H.Child(I);Shape(N,jkObject,2);
  if not TryStrToFloat({$IFDEF FPC}UTF8Encode(Field(N,'height_dip',jkNumber).Text){$ELSE}Field(N,'height_dip',jkNumber).Text{$ENDIF},V,F) or IsNan(V) or IsInfinite(V) or (V<12) or (V>512) then Bad('invalid height');
  Height:=V;Heights[I]:=TRuneTableCellRowHeight.Make(ReadKey(N,'row'),Height)
 end;
 for I:=0 to C.Count-1 do Cells[I]:=ReadDecoration(C.Child(I));
 Result:=TRuneTableCellPresentation.Make(Assets,Heights,Cells);
 if FH<>nil then begin
  SetLength(Filters,FH.Count);
  for I:=0 to FH.Count-1 do begin N:=FH.Child(I);Shape(N,jkObject,3);
   Filters[I]:=TRuneTableCellHeaderFilter.Make(ReadKey(N,'column'),ReadBool(N,'active'),Field(N,'accessible_name',jkString).Text)
  end;
  Result:=Result.WithHeaderFilters(Filters)
 end
end;
end.
