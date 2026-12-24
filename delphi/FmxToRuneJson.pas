// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit FmxToRuneJson;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  FMX.Controls, FMX.Forms, FMX.ListBox;

/// <summary>Serialize a Delphi FMX form's logical control tree to JSON.</summary>
/// <param name="AForm">The form to inspect on its owning FMX thread after its
/// client size and controls are laid out. It can stay hidden. The caller retains
/// ownership; serialization does not resize, show, or realign the FMX form.</param>
/// <param name="AIncludeResponsiveLayout">Export native-window reflow metadata in
/// logical points: Align, Anchors, padding, margins, and available fixed style
/// dimensions. False keeps the original wire format and legacy sizing rules.</param>
/// <returns>Unicode JSON text. Convert it to UTF8String before using the C ABI.</returns>
/// <remarks>
/// Named controls keep their names and must be unique ignoring case. Anonymous IDs
/// follow logical child paths; re-export if the structure or order changes.
/// Includes rectangles, labels, buttons, edits, images, checkboxes, horizontal progress, lists, and scroll content.
/// Rune overlay buttons carry a typed descriptor, not pre-rendered popup children.
/// Other controls are layout containers; non-stored presentation objects are skipped.
/// Reference positions and sizes are resolved FMX geometry; native Rune windows
/// use the metadata on resize. Offscreen PNG rendering uses the reference geometry.
/// Docking (including Most*), Client vs. Contents, centering, one-axis fills,
/// Scale/Fit modes and independent edge anchors apply to ordinary layout containers.
/// Flow, grid, grid-panel and scaled containers keep resolved child positions/sizes.
/// Scroll viewports can reflow; their content is normally fixed, except for an
/// explicitly width-responsive vertical scroll document. This is not live FMX:
/// custom layout callbacks, transforms and style resources do not run in Rune.
/// Optional TagString values rune-fmx/pointer, rune-fmx/scroll-width,
/// rune-fmx/drag/&lt;group&gt; and rune-fmx/drop/&lt;group&gt; opt controls into native input
/// and responsive vertical content. Unrelated tags are left alone.
/// Single-line TEdit.MaxLength is measured in UTF-16 code units; 0 means no limit.
/// An opted-in TTabControl serializes stored controls from each visible TTabItem, including inactive pages.
/// The resolved FMX body bounds, ordinary Align/Anchors, and each child's ID are preserved.
/// Protected FMX edits (Password=True) are rejected before their text can enter the snapshot.
/// Invalid or excessively deep snapshots raise ERuneSerializationError.
/// </remarks>
function SerializeFormToRuneJson(AForm: TCommonCustomForm; AIncludeResponsiveLayout: Boolean = False): string;
/// <summary>Resolve a Rune control ID against the form's current logical tree.</summary>
/// <returns>The borrowed FMX control, or nil if no unique control matches.</returns>
/// <remarks>Use on the form's owning thread. IDs follow the same rules as
/// SerializeFormToRuneJson. Reload the tree after structural changes, especially
/// reordering anonymous controls. This does not resolve a list row or the form itself.</remarks>
function FindRuneControl(AForm: TCommonCustomForm; const AId: string): TControl;
/// <summary>Resolve a Rune list-row key to the current authored FMX ItemIndex.</summary>
/// <param name="AList">The list on its owning FMX thread, or nil.</param>
/// <param name="AKey">The exact key from a Rune select event, not its visible row index.</param>
/// <returns>The FMX source index of the visible row, or -1 for an unknown/hidden row.</returns>
/// <remarks>Named row keys survive reordering. An unnamed row uses its original
/// decimal FMX index; rebuild the Rune snapshot after reordering unnamed rows.</remarks>
function FindRuneListItemIndex(AList: TListBox; const AKey: string): Integer;

implementation

uses
  System.SysUtils, System.Classes, System.JSON, System.Types, System.UITypes, System.Math, RuneErrors, RuneIdentity,
  System.Generics.Collections, System.Generics.Defaults, RuneInputs, RuneOverlayControls, RuneEventGraphics, RuneDataNavigation, RuneRibbonFmx, RuneControlsFmx,
  FMX.Types, FMX.Graphics, FMX.TabControl, FMX.StdCtrls, FMX.Objects, FMX.Layouts, FMX.Edit;

type
  TTabAccess = class(TTabItem);

  TScrollAccess = class(TCustomScrollBox)
  public
    property Content;
  end;

const
  // Two JSON levels per FMX node, with space for list item/style objects.
  MaxSnapshotDepth = 62;

procedure CheckSnapshotDepth(Depth: Integer);
begin
  if Depth > MaxSnapshotDepth then
    raise ERuneSerializationError.CreateFmt('A Rune layout may nest at most %d controls', [MaxSnapshotDepth]);
end;

procedure AddFinite(ANode: TJSONObject; const AField: string; AValue: Double);
begin
  if IsNan(AValue) or IsInfinite(AValue) then
    raise ERuneSerializationError.CreateFmt('Non-finite FMX layout value for "%s"', [AField]);
  ANode.AddPair(AField, TJSONNumber.Create(AValue));
end;

function ColorToHexRgba(AColor: TAlphaColor): string;
var
  R: TAlphaColorRec;
begin
  R := TAlphaColorRec(AColor);
  Result := Format('#%.2x%.2x%.2x%.2x', [R.R, R.G, R.B, R.A]);
end;

procedure AddImage(Image: TImage; Obj: TJSONObject);
const
  Mode: array [TImageWrapMode] of string = ('original', 'fit', 'stretch', 'tile', 'center', 'place');
var
  S: TMemoryStream;
  Hex: string;
begin
  Obj.AddPair('kind', 'image');
  Obj.AddPair('image_mode', Mode[Image.WrapMode]);
  if Image.Bitmap.IsEmpty then
    Exit;
  if (Image.Bitmap.Width > 4096) or (Image.Bitmap.Height > 4096) or (Int64(Image.Bitmap.Width) * Image.Bitmap.Height > 2097152) then
    raise ERuneSerializationError.Create('Designer bitmap exceeds the Rune image limit.');
  S := TMemoryStream.Create;
  try
    Image.Bitmap.SaveToStream(S);
    if (S.Size <= 0) or (S.Size > 2 * 1024 * 1024) then
      raise ERuneSerializationError.Create('Designer image exceeds the Rune PNG limit.');
    SetLength(Hex, S.Size * 2);
    BinToHex(PByte(S.Memory), PChar(Hex), Integer(S.Size));
    Obj.AddPair('image_png_hex', Hex);
  finally
    S.Free
  end;
end;

function AlignToStr(AAlign: TAlignLayout; AResponsive: Boolean): string;
const
  ResponsiveNames: array [TAlignLayout] of string = ('none', 'top', 'left', 'right', 'bottom', 'most_top', 'most_bottom', 'most_left', 'most_right', 'client', 'contents', 'center', 'vert_center',
    'horz_center', 'horizontal', 'vertical', 'scale', 'fit', 'fit_left', 'fit_right');
begin
  if AResponsive then
    Exit(ResponsiveNames[AAlign]);
  // The old fixed snapshot format recognized only these modes. Retain it
  // verbatim for older clients and for reference PNGs.
  case AAlign of
    TAlignLayout.Top:
      Result := 'top';
    TAlignLayout.Bottom:
      Result := 'bottom';
    TAlignLayout.Left:
      Result := 'left';
    TAlignLayout.Right:
      Result := 'right';
    TAlignLayout.Client, TAlignLayout.Contents:
      Result := 'client';
  else
    Result := 'none';
  end;
end;

function NodeId(AObject: TFmxObject; const APath: string): string;
begin
  if AObject.Name <> '' then
    Result := AObject.Name
  else
    Result := '@' + APath;
end;

function ContentOf(AParent: TFmxObject): TFmxObject;
begin
  if IsConfiguredRuneControl(AParent) then
  begin
    if RuneWidgetIsLeaf(AParent) then
      Exit(nil)
    else
      Exit(AParent);
  end;
  if IsRuneRibbonLayout(AParent) then
    Exit(nil);
  if (AParent is TControl) and RuneIsInputLeaf(TControl(AParent)) then
    Exit(nil);
  if IsRuneTabControl(AParent) then
    Exit(AParent);
  if AParent is TTabItem then
    Exit(TTabAccess(AParent).Content);
  if RuneDataOwnsItems(AParent) then
    Exit(nil);
  if AParent is TListBox then
    Exit(nil); // Items have their own schema.
  if AParent is TCustomScrollBox then
    Exit(TScrollAccess(AParent).Content);
  Result := AParent;
end;

// Walk only persisted logical controls, not non-stored style resources.
function NextChild(Container: TFmxObject; var Index: Integer): TControl;
var
  C: TFmxObject;
  Tab: TTabItem;
  Body: TControl;
  J: Integer;
begin
  Result := nil;
  if Container = nil then
    Exit;
  if IsRuneTabControl(Container) then
  begin
    while Index < TTabControl(Container).TabCount do
    begin
      Tab := TTabControl(Container).Tabs[Index];
      Inc(Index);
      if not Tab.Visible then
        Continue;
      Body := TTabAccess(Tab).Content;
      // Content.Visible is FMX's active-page switch, not author visibility.
      if Body <> nil then
        for J := 0 to Body.ControlsCount - 1 do
          if Body.Controls[J].Stored then
            Exit(Tab);
    end;
    Exit;
  end;
  while Index < Container.ChildrenCount do
  begin
    C := Container.Children[Index];
    Inc(Index);
    if (C is TControl) and C.Stored then
      Exit(TControl(C));
  end;
end;

// Walk the full logical tree before returning a borrowed control: a live FMX
// design can gain a duplicate between snapshots. Never click the first match
// arbitrarily when another object has the same ID.
function FindUniqueChild(Parent: TFmxObject; const ParentPath, Id: string; Depth: Integer; var Found: TControl): Boolean;
var
  Container: TFmxObject;
  C: TControl;
  Path: string;
  Index, LogicalIndex: Integer;
begin
  CheckSnapshotDepth(Depth);
  Container := ContentOf(Parent);
  Index := 0;
  LogicalIndex := 0;
  C := NextChild(Container, Index);
  while C <> nil do
  begin
    if IsRuneTabControl(Parent) then
      Path := ParentPath + '/tab.' + IntToStr(Index - 1)
    else
      Path := ParentPath + '/' + IntToStr(LogicalIndex);
    if RuneControlKey(NodeId(C, Path)) = Id then
    begin
      if Found <> nil then
        Exit(False);
      Found := C;
    end;
    if not FindUniqueChild(C, Path, Id, Depth + 1, Found) then
      Exit(False);
    Inc(LogicalIndex);
    C := NextChild(Container, Index);
  end;
  Result := True;
end;

function FindRuneControl(AForm: TCommonCustomForm; const AId: string): TControl;
begin
  Result := nil;
  if (AForm = nil) or (AId = '') then
    Exit;
  if not FindUniqueChild(AForm, '', RuneControlKey(AId), 0, Result) then
    Result := nil;
end;

function ListItemKey(AItem: TListBoxItem; ASourceIndex: Integer): string;
begin
  Result := AItem.Name;
  if Result = '' then
    Result := IntToStr(ASourceIndex);
end;

function FindRuneListItemIndex(AList: TListBox; const AKey: string): Integer;
var
  I: Integer;
  Item: TListBoxItem;
begin
  if (AList <> nil) and (AKey <> '') then
    for I := 0 to AList.Count - 1 do
    begin
      Item := AList.ListItems[I];
      if (Item <> nil) and Item.Visible and (ListItemKey(Item, I) = AKey) then
        Exit(I);
    end;
  Result := -1;
end;

function SerializeListItems(AList: TListBox; out SelectedIndex: Integer): TJSONArray;
var
  I: Integer;
  Item: TListBoxItem;
  O: TJSONObject;
begin
  Result := TJSONArray.Create;
  try
    SelectedIndex := -1;
    for I := 0 to AList.Count - 1 do
    begin
      Item := AList.ListItems[I];
      if Item = nil then
        raise ERuneSerializationError.CreateFmt('List "%s" has no item at index %d', [AList.Name, I]);
      if not Item.Visible then
        Continue;
      if I = AList.ItemIndex then
        SelectedIndex := Result.Count;
      O := TJSONObject.Create;
      Result.AddElement(O);
      O.AddPair('key', ListItemKey(Item, I));
      O.AddPair('text', Item.Text);
      O.AddPair('detail', Item.ItemData.Detail);
      O.AddPair('selected', TJSONBool.Create(Item.IsSelected));
      O.AddPair('enabled', TJSONBool.Create(Item.Enabled));
    end;
  except
    Result.Free;
    raise;
  end;
end;

function InsetsJson(ABounds: TBounds): TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    AddFinite(Result, 'left', ABounds.Left);
    AddFinite(Result, 'top', ABounds.Top);
    AddFinite(Result, 'right', ABounds.Right);
    AddFinite(Result, 'bottom', ABounds.Bottom);
  except
    Result.Free;
    raise;
  end;
end;

procedure AddFixedStyleDimensions(AControl: TControl; ANode: TJSONObject);
var
  Alignable: IAlignableObject;
  Adjust: TAdjustType;
  Size: TSizeF;
  FixedWidth, FixedHeight: Boolean;
  Dims: TJSONObject;
begin
  if not Supports(AControl, IAlignableObject, Alignable) then
    Exit;
  Adjust := Alignable.AdjustType;
  if Adjust = TAdjustType.None then
    Exit;
  Size := Alignable.AdjustSizeValue;
  FixedWidth := (Adjust in [TAdjustType.FixedSize, TAdjustType.FixedWidth]) and (Size.Width > 0);
  FixedHeight := (Adjust in [TAdjustType.FixedSize, TAdjustType.FixedHeight]) and (Size.Height > 0);
  if not(FixedWidth or FixedHeight) then
    Exit;
  Dims := TJSONObject.Create;
  ANode.AddPair('layout_adjust', Dims);
  if FixedWidth then
    AddFinite(Dims, 'width', Size.Width);
  if FixedHeight then
    AddFinite(Dims, 'height', Size.Height);
end;

procedure AddResponsiveLayout(AControl: TControl; ANode: TJSONObject);
var
  Anchors: TJSONObject;
  Settings: ITextSettings;
begin
  Anchors := TJSONObject.Create;
  ANode.AddPair('anchors', Anchors);
  Anchors.AddPair('left', TJSONBool.Create(TAnchorKind.akLeft in AControl.Anchors));
  Anchors.AddPair('top', TJSONBool.Create(TAnchorKind.akTop in AControl.Anchors));
  Anchors.AddPair('right', TJSONBool.Create(TAnchorKind.akRight in AControl.Anchors));
  Anchors.AddPair('bottom', TJSONBool.Create(TAnchorKind.akBottom in AControl.Anchors));
  ANode.AddPair('padding', InsetsJson(AControl.Padding));
  ANode.AddPair('margins', InsetsJson(AControl.Margins));
  AddFixedStyleDimensions(AControl, ANode);

  // These containers override DoRealign with custom algorithms (their
  // children do not follow the standard FMX Align/Anchors contract).
  if (AControl is TGridLayout) or (AControl is TGridPanelLayout) or (AControl is TFlowLayout) or (AControl is TScaledLayout) then
    ANode.AddPair('layout_children', 'fixed');

  // Styles themselves are not ported. Only pass sizes/colors whose author
  // explicitly opted out of the platform default for that attribute.
  if Supports(AControl, ITextSettings, Settings) then
  begin
    if (not(TStyledSetting.Family in Settings.StyledSettings)) and (Trim(Settings.TextSettings.Font.Family) <> '') then
      ANode.AddPair('font_family', Settings.TextSettings.Font.Family);
    if not(TStyledSetting.Size in Settings.StyledSettings) then
      AddFinite(ANode, 'font_size', Settings.TextSettings.Font.Size);
    if not(TStyledSetting.FontColor in Settings.StyledSettings) then
      ANode.AddPair('text_color', ColorToHexRgba(Settings.TextSettings.FontColor));
  end;
end;

procedure AddNativeOptions(C: TControl; O: TJSONObject);
const
  DragPrefix = 'rune-fmx/drag/';
  DropPrefix = 'rune-fmx/drop/';
var
  Tag: string;
begin
  Tag := C.TagString;
  if Tag = 'rune-fmx/pointer' then
    O.AddPair('track_pointer', TJSONBool.Create(True))
  else if Tag = 'rune-fmx/scroll-width' then
  begin
    if not(C is TVertScrollBox) then
      raise ERuneSerializationError.Create('Responsive scroll width requires TVertScrollBox.');
    O.AddPair('stretch_scroll_width', TJSONBool.Create(True));
  end
  else if Tag.StartsWith(DragPrefix) then
    O.AddPair('drag_group', Tag.Substring(Length(DragPrefix)))
  else if Tag.StartsWith(DropPrefix) then
    O.AddPair('drop_group', Tag.Substring(Length(DropPrefix)));
end;

function SerializeFormToRuneJson(AForm: TCommonCustomForm; AIncludeResponsiveLayout: Boolean): string;
var
  Root: TJSONObject;
  Seen: TDictionary<string, Byte>;
  procedure AddName(Obj: TJSONObject; C: TFmxObject; const Path: string);
  var
    Id, Key: string;
  begin
    Id := NodeId(C, Path);
    // Reject exact/ASCII duplicates here without collapsing valid Unicode IDs.
    // The Rust importer remains the final authority for Unicode duplicate checks.
    Key := RuneControlKey(Id);
    if Seen.ContainsKey(Key) then
      raise ERuneSerializationError.CreateFmt('Duplicate Rune control name "%s" at %s', [Id, Path]);
    Seen.Add(Key, 0);
    Obj.AddPair('name', Id);
  end;
  procedure WriteTabPage(Tab: TTabItem; Tabs: TTabControl; TabIndex: Integer; const Path: string; ParentJSON, Page: TJSONObject);
  var
    Nav, Head, Entry, Anchors: TJSONObject;
    Entries: TJSONArray;
    Body: TControl;
    I: Integer;
    Key, PosName: string;
    P: TPointF;
    HeaderHeight: Single;
  begin
    Body := TTabAccess(Tab).Content;
    Nav := ParentJSON.GetValue<TJSONObject>('data_nav');
    Entries := Nav.GetValue<TJSONArray>('entries');
    Key := Tab.Name;
    if Key = '' then
      Key := 'tab.' + IntToStr(TabIndex);
    Entry := nil;
    for I := 0 to Entries.Count - 1 do
      if Entries.Items[I].GetValue<string>('key') = Key then
      begin
        Entry := Entries.Items[I] as TJSONObject;
        Break
      end;
    if Entry = nil then
      raise ERuneSerializationError.CreateFmt('Missing Rune tab header %s.', [Key]);
    Entry.AddPair('page', NodeId(Tab, Path));
    if Nav.GetValue('tab_header') = nil then
    begin
      case Tabs.EffectiveTabPosition of
        TTabPosition.Top:
          PosName := 'top';
        TTabPosition.Bottom:
          PosName := 'bottom';
        TTabPosition.None:
          PosName := 'none';
      else
        raise ERuneSerializationError.Create('Rune tab pages support Top, Bottom or None headers, not FMX dot indicators.');
      end;
      HeaderHeight := Max(0.0, Tabs.TabBarRect.Height);
      Head := TJSONObject.Create;
      Nav.AddPair('tab_header', Head);
      Head.AddPair('position', PosName);
      AddFinite(Head, 'height', HeaderHeight);
    end;
    // FMX places each style-owned content surface in its header's local coordinates.
    // Normalize back to the common tab control instead of using the individual header origin.
    P := Tabs.AbsoluteToLocal(Body.LocalToAbsolute(PointF(0, 0)));
    Page.AddPair('kind', 'layout');
    Page.AddPair('enabled', TJSONBool.Create(Tab.Enabled));
    Page.AddPair('align', 'none');
    Anchors := TJSONObject.Create;
    Page.AddPair('anchors', Anchors);
    Anchors.AddPair('left', TJSONBool.Create(True));
    Anchors.AddPair('top', TJSONBool.Create(True));
    Anchors.AddPair('right', TJSONBool.Create(True));
    Anchors.AddPair('bottom', TJSONBool.Create(True));
    AddFinite(Page, 'x', P.X);
    AddFinite(Page, 'y', P.Y);
    AddFinite(Page, 'w', Body.Width);
    AddFinite(Page, 'h', Body.Height);
  end;
  procedure WriteChildren(Owner: TFmxObject; const ParentPath: string; ParentJSON: TJSONObject; Depth: Integer);
  var
    Arr: TJSONArray;
    Container: TFmxObject;
    C: TControl;
    Path: string;
    Index, LogicalIndex: Integer;
    O: TJSONObject;
    List: TListBox;
    SelectedIndex: Integer;
    View: TPointF;
  begin
    CheckSnapshotDepth(Depth);
    Container := ContentOf(Owner);
    Index := 0;
    LogicalIndex := 0;
    C := NextChild(Container, Index);
    if C = nil then
      Exit;
    Arr := TJSONArray.Create;
    ParentJSON.AddPair('children', Arr);
    while C <> nil do
    begin
      // The wire edit, callbacks, snapshots and headless output are plain text.
      // Fail before serializing any content or presentation children of a password edit.
      if (C is TCustomEdit) and TCustomEdit(C).Password then
        raise ERuneSerializationError.CreateFmt('Rune cannot export password edit "%s": protected input is unsupported.', [C.Name]);
      if IsRuneTabControl(Owner) then
        Path := ParentPath + '/tab.' + IntToStr(Index - 1)
      else
        Path := ParentPath + '/' + IntToStr(LogicalIndex);
      Inc(LogicalIndex);
      O := TJSONObject.Create;
      Arr.AddElement(O);
      AddName(O, C, Path);
      if IsRuneTabControl(Owner) and (C is TTabItem) then
      begin
        WriteTabPage(TTabItem(C), TTabControl(Owner), Index - 1, Path, ParentJSON, O);
        WriteChildren(C, Path, O, Depth + 1);
        C := NextChild(Container, Index);
        Continue;
      end;
      O.AddPair('visible', TJSONBool.Create(C.Visible));
      O.AddPair('enabled', TJSONBool.Create(C.Enabled));
      O.AddPair('align', AlignToStr(C.Align, AIncludeResponsiveLayout));
      AddFinite(O, 'x', C.Position.X);
      AddFinite(O, 'y', C.Position.Y);
      AddFinite(O, 'w', C.Width);
      AddFinite(O, 'h', C.Height);
      AddFinite(O, 'opacity', C.Opacity);
      if AIncludeResponsiveLayout then
        AddResponsiveLayout(C, O);
      AddNativeOptions(C, O);
      // An explicitly bound modern widget owns its own native surface; a stock
      // FMX ShowHint must not attach an incompatible legacy button overlay.
      if not IsConfiguredRuneControl(C) then
        AddRuneOverlayDescriptor(C, O);
      if C is TCustomScrollBox then
      begin
        View := TCustomScrollBox(C).ViewportPosition;
        AddFinite(O, 'scroll_x', View.X);
        AddFinite(O, 'scroll_y', View.Y);
      end;
      if TryWriteRuneControl(C, O) then
      begin { Ordinary native widget; layout, parent and named children are preserved. } end
      else if IsRuneRibbonLayout(C) then
      begin
        ValidateRuneRibbonLeaf(C);
        O.AddPair('kind', 'ribbon');
      end
      else if ExportRuneEventGraphics(C, O) then
      begin { Custom drawable kind supplied by the descriptor. } end
      else if TryWriteRuneDataControl(C, O) then
      begin { Complete typed data/navigation control. } end
      else if AddRuneInput(C, O) then
      begin { complete typed input; FMX presentation children are not separate controls } end
      else if C is TListBox then
      begin
        List := TListBox(C);
        O.AddPair('kind', 'list');
        O.AddPair('axis', 'y');
        AddFinite(O, 'item_height', List.ItemHeight);
        O.AddPair('items', SerializeListItems(List, SelectedIndex));
        O.AddPair('selected_index', TJSONNumber.Create(SelectedIndex));
      end
      else if C is TCustomScrollBox then
      begin
        O.AddPair('kind', 'scroll');
        if C is THorzScrollBox then
          O.AddPair('axis', 'x')
        else if C is TVertScrollBox then
          O.AddPair('axis', 'y')
        else
          O.AddPair('axis', 'both');
      end
      else if C is TImage then
        AddImage(TImage(C), O)
      else if C is TCheckBox then
      begin
        O.AddPair('kind', 'checkbox');
        O.AddPair('text', TCheckBox(C).Text);
        O.AddPair('value', TJSONNumber.Create(Ord(TCheckBox(C).IsChecked)));
      end
      else if C is TProgressBar then
      begin
        O.AddPair('kind', 'progress');
        if TProgressBar(C).Max > TProgressBar(C).Min then
          AddFinite(O, 'value', EnsureRange((TProgressBar(C).Value - TProgressBar(C).Min) / (TProgressBar(C).Max - TProgressBar(C).Min), 0.0, 1.0))
        else
          AddFinite(O, 'value', 0.0);
      end
      else if C is TLabel then
      begin
        O.AddPair('kind', 'label');
        O.AddPair('text', TLabel(C).Text);
      end
      else if C is TButton then
      begin
        O.AddPair('kind', 'button');
        O.AddPair('text', TButton(C).Text);
      end
      else if C is TEdit then
      begin
        O.AddPair('kind', 'edit');
        O.AddPair('text', TEdit(C).Text);
        O.AddPair('placeholder', TEdit(C).TextPrompt);
        if TEdit(C).MaxLength > 0 then
          O.AddPair('max_length', TJSONNumber.Create(TEdit(C).MaxLength));
        if TEdit(C).ReadOnly then
          O.AddPair('read_only', TJSONBool.Create(True));
      end
      else if C is TRectangle then
      begin
        O.AddPair('kind', 'rect');
        O.AddPair('fill', ColorToHexRgba(TRectangle(C).Fill.Color));
        AddFinite(O, 'radius', TRectangle(C).XRadius);
      end
      else
        O.AddPair('kind', 'layout');
      WriteChildren(C, Path, O, Depth + 1);
      C := NextChild(Container, Index);
    end;
  end;

begin
  if AForm = nil then
    raise ERuneSerializationError.Create('Cannot serialize a nil FMX form');
  Seen := TDictionary<string, Byte>.Create(TStringComparer.Ordinal);
  try
    Root := TJSONObject.Create;
    try
      AddName(Root, AForm, '');
      Root.AddPair('kind', 'form');
      Root.AddPair('w', TJSONNumber.Create(AForm.ClientWidth));
      Root.AddPair('h', TJSONNumber.Create(AForm.ClientHeight));
      if AIncludeResponsiveLayout then
      begin
        Root.AddPair('fmx_layout', TJSONBool.Create(True));
        Root.AddPair('padding', InsetsJson(AForm.Padding));
      end;
      WriteChildren(AForm, '', Root, 0);
      Result := Root.ToJSON;
    finally
      Root.Free;
    end;
  finally
    Seen.Free;
  end;
end;

end.
