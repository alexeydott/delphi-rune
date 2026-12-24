// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControlsGallery;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  RuneBridge, RuneEventDispatch;

type
  /// <summary>Handles gallery input independently of the atlas document and draft.</summary>
  /// <remarks>Owns no FMX window or files. The caller keeps the host and dispatcher live.</remarks>
  TControlsGallery = class
  private type
    TDropZone = (dzNone, dzA, dzB);
  private
    FHost: PRuneHost;
    FAssets, FCaptionDraft, FPointText: string;
    FHover, FPlaced: TDropZone;
    FDragging, FPlacedOnDrag: Boolean;
    procedure BindDrag(Dispatch: TRuneDispatcher);
    procedure PublishMarkers;
    procedure PointerMoved(const Payload: string);
    procedure PointerEntered;
    procedure PointerLeft;
    procedure StartDrag;
    procedure EndDrag(const Payload: string);
    procedure EnterZone(Zone: TDropZone);
    procedure LeaveZone(Zone: TDropZone);
    procedure DropInto(Zone: TDropZone; const Payload: string);
    procedure PlaceIn(Zone: TDropZone; FromKeyboard: Boolean);
    procedure ResetDrag;
    procedure SetLabel(const Name: UTF8String; const Value: string);
    procedure ShowSample(const Key: string);
    procedure UpdateCaption;
    procedure ChangeCaption(const Payload: string);
    procedure ChangeReady(const Payload: string);
    procedure SelectSample(const Payload: string);
  public
    /// <summary>Execute a registered gallery action without synthesizing input events.</summary>
    procedure ExecuteCommand(const Id: string);
    /// <summary>Connect the gallery's Rune events and load its bundled preview.</summary>
    constructor Create(Host: PRuneHost; Dispatch: TRuneDispatcher; const Assets: string);
  end;

implementation

uses
  System.SysUtils, System.Classes, System.JSON, System.IOUtils, System.Math,
  RuneAtlasDocument, RuneErrors;

function EventObject(const Payload: string): TJSONObject;
var
  Value: TJSONValue;
begin
  Value := TJSONObject.ParseJSONValue(Payload, True, True);
  if not(Value is TJSONObject) then
  begin
    Value.Free;
    raise ERuneProtocolError.Create('Expected a gallery event object.');
  end;
  Result := TJSONObject(Value);
end;

constructor TControlsGallery.Create(Host: PRuneHost; Dispatch: TRuneDispatcher; const Assets: string);
begin
  inherited Create;
  FHost := Host;
  FAssets := Assets;
  Dispatch.RegisterHandler('edtGalleryText', 'change',
    procedure(const Payload: string)
    begin
      ChangeCaption(Payload)
    end);
  Dispatch.RegisterHandler('btnGalleryCaption', 'press',
    procedure(const Payload: string)
    begin
      UpdateCaption
    end);
  Dispatch.RegisterHandler('chkGalleryReady', 'change',
    procedure(const Payload: string)
    begin
      ChangeReady(Payload)
    end);
  Dispatch.RegisterHandler('lstGallerySamples', 'select',
    procedure(const Payload: string)
    begin
      SelectSample(Payload)
    end);
  BindDrag(Dispatch);
  ShowSample('GalleryAlpine');
end;

procedure TControlsGallery.ExecuteCommand(const Id: string);
begin
  if Id = 'galleryCaption' then
    UpdateCaption
  else if Id = 'moveA' then
    PlaceIn(dzA, True)
  else if Id = 'moveB' then
    PlaceIn(dzB, True)
  else if Id = 'resetDrag' then
    ResetDrag
  else
    raise ERuneProtocolError.Create('Unknown Atlas gallery command: ' + Id);
end;

procedure TControlsGallery.BindDrag(Dispatch: TRuneDispatcher);
  procedure BindZone(const Name: string; Zone: TDropZone);
  begin
    Dispatch.RegisterHandler(Name, 'drag_enter',
      procedure(const Payload: string)
      begin
        EnterZone(Zone)
      end);
    Dispatch.RegisterHandler(Name, 'drag_leave',
      procedure(const Payload: string)
      begin
        LeaveZone(Zone)
      end);
    Dispatch.RegisterHandler(Name, 'drop',
      procedure(const Payload: string)
      begin
        DropInto(Zone, Payload)
      end);
  end;

begin
  Dispatch.RegisterHandler('DragCard', 'pointer_enter',
    procedure(const Payload: string)
    begin
      PointerEntered
    end);
  Dispatch.RegisterHandler('DragCard', 'pointer_leave',
    procedure(const Payload: string)
    begin
      PointerLeft
    end);
  Dispatch.RegisterHandler('DragCard', 'pointer_move',
    procedure(const Payload: string)
    begin
      PointerMoved(Payload)
    end);
  Dispatch.RegisterHandler('DragCard', 'pointer_down',
    procedure(const Payload: string)
    begin
      SetLabel('lblDragMouse', 'Area: mouse button pressed')
    end);
  Dispatch.RegisterHandler('DragCard', 'pointer_end',
    procedure(const Payload: string)
    begin
      SetLabel('lblDragMouse', 'Area: mouse button released')
    end);
  Dispatch.RegisterHandler('btnDragSample', 'pointer_down',
    procedure(const Payload: string)
    begin
      SetLabel('lblDragMouse', 'Mouse: button pressed')
    end);
  Dispatch.RegisterHandler('btnDragSample', 'pointer_end',
    procedure(const Payload: string)
    begin
      SetLabel('lblDragMouse', 'Mouse: button released')
    end);
  Dispatch.RegisterHandler('btnDragSample', 'press',
    procedure(const Payload: string)
    begin
      SetLabel('lblDragMouse', 'Mouse: card clicked')
    end);
  Dispatch.RegisterHandler('btnDragSample', 'drag_start',
    procedure(const Payload: string)
    begin
      StartDrag
    end);
  Dispatch.RegisterHandler('btnDragSample', 'drag_end',
    procedure(const Payload: string)
    begin
      EndDrag(Payload)
    end);
  BindZone('DragDropA', dzA);
  BindZone('DragDropB', dzB);
  Dispatch.RegisterHandler('btnDragToA', 'press',
    procedure(const Payload: string)
    begin
      PlaceIn(dzA, True)
    end);
  Dispatch.RegisterHandler('btnDragToB', 'press',
    procedure(const Payload: string)
    begin
      PlaceIn(dzB, True)
    end);
  Dispatch.RegisterHandler('btnDragReset', 'press',
    procedure(const Payload: string)
    begin
      ResetDrag
    end);
end;

function VisibleJson(Value: Boolean): UTF8String;
begin
  if Value then
    Result := 'true'
  else
    Result := 'false';
end;

procedure TControlsGallery.PublishMarkers;
var
  Wire: UTF8String;
begin
  Wire := '[{"name":"markHoverA","visible":' + VisibleJson(FHover = dzA) + '},' + '{"name":"markHoverB","visible":' + VisibleJson(FHover = dzB) + '},' + '{"name":"markPlacedA","visible":' +
    VisibleJson(FPlaced = dzA) + '},' + '{"name":"markPlacedB","visible":' + VisibleJson(FPlaced = dzB) + '}]';
  CheckRune('gallery drag markers', rune_bridge_patch_visibility(FHost, PAnsiChar(Wire)));
end;

procedure TControlsGallery.PointerEntered;
begin
  SetLabel('lblDragMouse', 'Mouse: entered area');
end;

procedure TControlsGallery.PointerLeft;
begin
  // Keep the last reading for inspection; the separate event line reports that the mouse left.
  SetLabel('lblDragMouse', 'Mouse: left area');
end;

procedure TControlsGallery.PointerMoved(const Payload: string);
var
  E: TJSONObject;
  X, Y: Double;
  S: string;
begin
  E := EventObject(Payload);
  try
    X := E.GetValue<Double>('window_x');
    Y := E.GetValue<Double>('window_y');
  finally
    E.Free;
  end;
  if IsNan(X) or IsNan(Y) or IsInfinite(X) or IsInfinite(Y) or (Abs(X) > 1000000) or (Abs(Y) > 1000000) then
    Exit;
  S := Format('Window: X %d   Y %d DIP', [Round(X), Round(Y)]);
  if S <> FPointText then
  begin
    SetLabel('lblDragPoint', S);
    FPointText := S;
  end;
end;

procedure TControlsGallery.StartDrag;
begin
  FDragging := True;
  FPlacedOnDrag := False;
  SetLabel('lblDragMouse', 'Mouse: button held');
  SetLabel('lblDragEvent', 'Drag: card grabbed.');
end;

procedure TControlsGallery.EndDrag(const Payload: string);
var
  E: TJSONObject;
  Outcome: string;
begin
  E := EventObject(Payload);
  try
    Outcome := E.GetValue<string>('outcome');
  finally
    E.Free;
  end;
  FDragging := False;
  if (Outcome = 'dropped') or (Outcome = 'outside') then
    SetLabel('lblDragMouse', 'Mouse: button released')
  else
    SetLabel('lblDragMouse', 'Mouse: gesture ended');
  if FHover <> dzNone then
  begin
    FHover := dzNone;
    PublishMarkers;
  end;
  if Outcome = 'dropped' then
  begin
    if not FPlacedOnDrag then
      SetLabel('lblDragEvent', 'Drag: the zone did not accept the card.');
  end
  else if Outcome = 'escaped' then
    SetLabel('lblDragEvent', 'Drag: canceled with Esc.')
  else if Outcome = 'outside' then
    SetLabel('lblDragEvent', 'Drag: released outside the window.')
  else
    SetLabel('lblDragEvent', 'Drag: canceled; the card stayed in place.');
  FPlacedOnDrag := False;
end;

procedure TControlsGallery.EnterZone(Zone: TDropZone);
begin
  if not FDragging or (Zone = FHover) then
    Exit;
  FHover := Zone;
  PublishMarkers;
  if Zone = dzA then
    SetLabel('lblDragEvent', 'Drag: over zone A.')
  else
    SetLabel('lblDragEvent', 'Drag: over zone B.');
end;

procedure TControlsGallery.LeaveZone(Zone: TDropZone);
begin
  if FHover <> Zone then
    Exit;
  FHover := dzNone;
  PublishMarkers;
  if FDragging and not FPlacedOnDrag then
    SetLabel('lblDragEvent', 'Drag: pointer left the zone.');
end;

procedure TControlsGallery.DropInto(Zone: TDropZone; const Payload: string);
var
  E: TJSONObject;
begin
  if not FDragging then
    Exit;
  E := EventObject(Payload);
  try
    if E.GetValue<string>('source') <> 'btnDragSample' then
      Exit;
  finally
    E.Free;
  end;
  FPlacedOnDrag := True;
  PlaceIn(Zone, False);
end;

procedure TControlsGallery.PlaceIn(Zone: TDropZone; FromKeyboard: Boolean);
var
  ZoneName, Origin: string;
begin
  FPlaced := Zone;
  PublishMarkers;
  if Zone = dzA then
    ZoneName := 'A'
  else
    ZoneName := 'B';
  if FromKeyboard then
    Origin := ' (button)'
  else
    Origin := '';
  SetLabel('lblDragEvent', 'Drag: card in zone ' + ZoneName + Origin + '.');
end;

procedure TControlsGallery.ResetDrag;
begin
  FHover := dzNone;
  FPlaced := dzNone;
  FDragging := False;
  FPlacedOnDrag := False;
  PublishMarkers;
  SetLabel('lblDragEvent', 'Drag: reset; both zones are empty.');
end;

procedure TControlsGallery.SetLabel(const Name: UTF8String; const Value: string);
var
  Wire: UTF8String;
begin
  Wire := UTF8String(Value);
  CheckRune(string(Name), rune_bridge_push_text(FHost, PAnsiChar(Name), PAnsiChar(Wire)));
end;

procedure TControlsGallery.ChangeCaption(const Payload: string);
var
  E: TJSONObject;
begin
  E := EventObject(Payload);
  try
    FCaptionDraft := E.GetValue<string>('text');
  finally
    E.Free;
  end;
end;

procedure TControlsGallery.UpdateCaption;
begin
  if FCaptionDraft.Trim.IsEmpty then
  begin
    SetLabel('lblGalleryStatus', 'Enter text to update the illustration caption.');
    Exit;
  end;
  SetLabel('lblGalleryCaption', FCaptionDraft);
  SetLabel('lblGalleryStatus', 'Caption updated. The atlas has not changed.');
end;

procedure TControlsGallery.ChangeReady(const Payload: string);
var
  E: TJSONObject;
  Checked: Boolean;
begin
  E := EventObject(Payload);
  try
    Checked := E.GetValue<Boolean>('checked');
  finally
    E.Free;
  end;
  if Checked then
  begin
    CheckRune('gallery progress', rune_bridge_set_value(FHost, 'prgGalleryReady', 1));
    SetLabel('lblGalleryProgress', '100 %');
  end
  else
  begin
    CheckRune('gallery progress', rune_bridge_set_value(FHost, 'prgGalleryReady', 0.25));
    SetLabel('lblGalleryProgress', '25 %');
  end;
end;

procedure TControlsGallery.SelectSample(const Payload: string);
var
  E: TJSONObject;
begin
  E := EventObject(Payload);
  try
    ShowSample(E.GetValue<string>('key'));
  finally
    E.Free;
  end;
end;

procedure TControlsGallery.ShowSample(const Key: string);
var
  Filename, Caption: string;
  Bytes: TBytes;
begin
  if Key = 'GalleryAlpine' then
  begin
    Filename := 'alpine.png';
    Caption := 'Alps';
  end
  else if Key = 'GalleryDunes' then
  begin
    Filename := 'dunes.png';
    Caption := 'Dunes';
  end
  else if Key = 'GalleryTides' then
  begin
    Filename := 'tidal.png';
    Caption := 'Tidal pool';
  end
  else
    Exit;
  try
    Bytes := ReadLimited(TPath.Combine(FAssets, Filename), MaxPngBytes);
    CheckRune('gallery image', rune_bridge_set_image_png(FHost, 'imgGallerySample', @Bytes[0], Length(Bytes)));
  except
    on E: EAtlasDocument do
    begin
      SetLabel('lblGalleryStatus', 'Illustration unavailable: ' + Filename);
      Exit;
    end;
    on E: EStreamError do
    begin
      SetLabel('lblGalleryStatus', 'Illustration unavailable: ' + Filename);
      Exit;
    end;
    on E: ERuneBridgeInputError do
    begin
      SetLabel('lblGalleryStatus', 'Could not read PNG: ' + Filename);
      Exit;
    end;
  end;
  SetLabel('lblGalleryCaption', Caption);
  SetLabel('lblGalleryStatus', 'Gallery: ' + Caption + '. This preview does not change the atlas.');
end;

end.
