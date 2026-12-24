// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneOverlayDemo;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, FMX.Forms, FMX.Types, FMX.Controls, FMX.StdCtrls, FMX.Layouts,
  RuneBridge, RuneEventDispatch;

type
  /// <summary>FMX Designer blueprint for five native Rune popup surfaces.</summary>
  /// <remarks>All visible application changes run through Delphi handlers, with live feedback in the frame.
  /// Bind once after the containing form has been loaded. The caller owns the host and dispatcher.</remarks>
  TRuneOverlayDemoFrame = class(TFrame)
    ovpScroll: TVertScrollBox;
    ovpCanvas: TLayout;
    ovpHeading, ovpGuide, ovpStatus, ovpAction: TLabel;
    ovpMenu, ovpHint, ovpDetails, ovpToast, ovpDialog: TButton;
  private
    FHost: PRuneHost;
    FCount: Integer;
    FPinned, FReviewed, FPublished: Boolean;
    procedure BindSource(Dispatch: TRuneDispatcher; const AName: string);
    procedure Output(const AName: UTF8String; const Msg: string);
    procedure Action(const AName, Payload: string);
  public
    /// <summary>Load the stock FMX Designer frame and describe its native Rune surfaces.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Connect the real window's epoch-checked events to this session's local model.</summary>
    procedure Bind(Host: PRuneHost; Dispatch: TRuneDispatcher);
  end;

implementation

{$R *.fmx}

uses System.SysUtils, System.JSON, RuneOverlayControls;

constructor TRuneOverlayDemoFrame.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  // FMX TagString is public, not published in the stock Delphi 12 components.
  // Leave placement and styling in the Designer; attach safe typed descriptors once here.
  ovpScroll.TagString := 'rune-fmx/scroll-width';
  ConfigureRuneOverlay(ovpMenu, rokContextMenu, 'Card actions', '', [TRuneOverlayAction.Make('review', 'Mark as reviewed'), TRuneOverlayAction.Make('pin', 'Pin / unpin')]);
  ovpHint.Hint := 'Actions affect the selected card.';
  ovpHint.ShowHint := True;
  ConfigureRuneOverlay(ovpDetails, rokPopover, 'Card details', 'Check the current card''s status.', [TRuneOverlayAction.Make('inspect', 'Inspect')]);
  ConfigureRuneOverlay(ovpToast, rokToast, 'Card ready', 'You can keep working.', [TRuneOverlayAction.Make('ack', 'Got it')], '', 4500);
  ConfigureRuneOverlay(ovpDialog, rokModal, 'Publish card?', 'Only the demo state will change.', [TRuneOverlayAction.Make('publish', 'Publish'), TRuneOverlayAction.Make('cancel', 'Cancel')], 'Close');
end;

procedure TRuneOverlayDemoFrame.Output(const AName: UTF8String; const Msg: string);
var
  V: UTF8String;
begin
  V := UTF8String(Msg);
  CheckRune('update popup feedback', rune_bridge_push_text(FHost, PAnsiChar(AName), PAnsiChar(V)));
end;

procedure TRuneOverlayDemoFrame.Action(const AName, Payload: string);
var
  V: TJSONValue;
  Id, MessageText: string;
begin
  V := TJSONObject.ParseJSONValue(Payload);
  try
    if not(V is TJSONObject) or not TJSONObject(V).TryGetValue<string>('id', Id) then
      Exit;
  finally
    V.Free
  end;
  if (AName = 'ovpMenu') and (Id = 'pin') then
  begin
    FPinned := not FPinned;
    if FPinned then
      MessageText := 'Card pinned'
    else
      MessageText := 'Card unpinned';
  end
  else if (AName = 'ovpMenu') and (Id = 'review') then
  begin
    if FReviewed then
      MessageText := 'Card already reviewed'
    else
      MessageText := 'Card marked as reviewed';
    FReviewed := True;
  end
  else if (AName = 'ovpDialog') and (Id = 'publish') then
  begin
    if FPublished then
      MessageText := 'Card already published'
    else
      MessageText := 'Card published';
    FPublished := True;
    CheckRune('notify after publishing', rune_bridge_set_overlay_open(FHost, 'ovpToast', 1));
  end
  else if (AName = 'ovpDialog') and (Id = 'cancel') then
    MessageText := 'Publishing canceled'
  else if (AName = 'ovpDetails') and (Id = 'inspect') then
  begin
    if FPublished then
      MessageText := 'Card: published'
    else
      MessageText := 'Card: draft';
    if FReviewed then
      MessageText := MessageText + ' / reviewed';
    if FPinned then
      MessageText := MessageText + ' / pinned';
  end
  else if (AName = 'ovpToast') and (Id = 'ack') then
    MessageText := 'Notification read'
  else
    Exit;
  Inc(FCount);
  Output('ovpAction', Format('Action %d: %s', [FCount, MessageText]));
  Output('ovpStatus', 'Ready');

end;

procedure TRuneOverlayDemoFrame.BindSource(Dispatch: TRuneDispatcher; const AName: string);
var
  Source, Caption: string;
begin
  Source := AName;
  if Source = 'ovpMenu' then
    Caption := 'Context menu'
  else if Source = 'ovpHint' then
    Caption := 'Tooltip'
  else if Source = 'ovpDetails' then
    Caption := 'Card details'
  else if Source = 'ovpDialog' then
    Caption := 'Publish dialog'
  else
    Caption := 'Notification';
  Dispatch.RegisterHandler(Source, 'overlay_action',
    procedure(const P: string)
    begin
      Action(Source, P)
    end);
  Dispatch.RegisterHandler(Source, 'overlay_open',
    procedure(const P: string)
    begin
      Output('ovpStatus', 'Opened: ' + Caption)
    end);
  Dispatch.RegisterHandler(Source, 'overlay_close',
    procedure(const P: string)
    begin
      Output('ovpStatus', 'Closed: ' + Caption)
    end);
end;

procedure TRuneOverlayDemoFrame.Bind(Host: PRuneHost; Dispatch: TRuneDispatcher);
begin
  FHost := Host;
  BindSource(Dispatch, 'ovpMenu');
  BindSource(Dispatch, 'ovpHint');
  BindSource(Dispatch, 'ovpDetails');
  BindSource(Dispatch, 'ovpToast');
  BindSource(Dispatch, 'ovpDialog');
end;

end.
