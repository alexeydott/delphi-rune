// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAtlasAppearance;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Bind the Field Atlas blueprint's application chrome to host palette roles once,
/// while retaining the authored colours of swatches, artwork, layout examples and media.</summary>
/// <remarks>The returned tree is loaded once. System and explicit theme transitions do not
/// reserialize the FMX form, replace Rune controls, or reset the user's edits and viewport.</remarks>
function AtlasAppearanceTree(const Blueprint: string): string;

implementation

uses System.SysUtils, System.JSON, System.StrUtils;

function AtlasAppearanceTree(const Blueprint: string): string;
var
  Root: TJSONValue;
  procedure SetRole(O: TJSONObject; const Key, Role: string);
  begin
    O.RemovePair(Key).Free;
    O.AddPair(Key, Role);
  end;
  procedure Visit(O: TJSONObject);
  var
    Id, Kind, Role: string;
    Children: TJSONArray;
    Child: TJSONValue;
  begin
    Id := O.GetValue<string>('name', '');
    Kind := O.GetValue<string>('kind', '');
    // These are demonstrative coloured objects, not UI chrome; descendants must stay authored too.
    if StartsStr('Swatch', Id) or StartsStr('GalleryStrip', Id) or StartsStr('GallerySquare', Id) or StartsStr('GalleryYCell', Id) or StartsStr('markHover', Id) or StartsStr('markPlaced', Id) or
      MatchStr(Id, ['LayoutStretchBase', 'LayoutStretchAlt', 'LayoutStretchLabel', 'LayoutCenterMark', 'egMotion']) or MatchStr(Kind, ['image', 'svg', 'canvas', 'color']) then
      Exit;
    if Kind = 'form' then
      SetRole(O, 'fill', '@window')
    else if Kind = 'rect' then
    begin
      if MatchStr(Id, ['AddressBar', 'Foot', 'DockFooter']) then
        Role := '@tab'
      else if MatchStr(Id, ['LayoutPage', 'GallerySurface', 'inpPageBody', 'DockMain']) then
        Role := '@window'
      else if Id = 'ProofRule' then
        Role := '@focus'
      else if MatchStr(Id, ['DockEast', 'DockWest', 'egDrop', 'DragDropA', 'DragDropB']) then
        Role := '@selected'
      else
        Role := '@panel';
      SetRole(O, 'fill', Role);
    end
    else if Kind = 'label' then
    begin
      if ContainsText(Id, 'hint') or ContainsText(Id, 'guide') or ContainsText(Id, 'help') or ContainsText(Id, 'caption') or ContainsText(Id, 'count') or ContainsText(Id, 'legend') or
        MatchStr(Id, ['Subtitle', 'InspectEnd', 'ProofFooter', 'GalleryIntro']) then
        Role := '@muted'
      else
        Role := '@ink';
      SetRole(O, 'text_color', Role);
    end;
    if O.TryGetValue<TJSONArray>('children', Children) then
      for Child in Children do
        if Child is TJSONObject then
          Visit(TJSONObject(Child));
  end;

begin
  Root := TJSONObject.ParseJSONValue(Blueprint);
  try
    if not(Root is TJSONObject) then
      raise EConvertError.Create('The Atlas blueprint must be a JSON object');
    Visit(TJSONObject(Root));
    Result := Root.ToJSON;
  finally
    Root.Free
  end;
end;

end.
