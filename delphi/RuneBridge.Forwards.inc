// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Helpers retain the prior named cdecl functions rather than exposing procedure variables.

function rune_bridge_embed_open_v1(AHost: PRuneHost; ASurface: PRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer; ASession: PRuneEmbedSessionId; AGeneration: PCardinal): Integer; cdecl;
begin
  Result := TEmbedOpenV1(RequireBridgeProc(rbEmbedOpenV1))(AHost, ASurface, AWake, ACtx, ASession, AGeneration);
end;

function rune_bridge_embed_bind_v1(ASession: UInt64; ASurface: PRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer; AGeneration: PCardinal): Integer; cdecl;
begin
  Result := TEmbedBindV1(RequireBridgeProc(rbEmbedBindV1))(ASession, ASurface, AWake, ACtx, AGeneration);
end;

function rune_bridge_embed_unbind_v1(ASession: UInt64): Integer; cdecl;
begin
  Result := TEmbedUnbindV1(RequireBridgeProc(rbEmbedUnbindV1))(ASession);
end;

function rune_bridge_embed_close_v1(ASession: UInt64): Integer; cdecl;
begin
  Result := TEmbedCloseV1(RequireBridgeProc(rbEmbedCloseV1))(ASession);
end;

function rune_bridge_embed_resize_v1(ASession: UInt64; AWidthPx, AHeightPx: Cardinal; AScale: Single): Integer; cdecl;
begin
  Result := TEmbedResizeV1(RequireBridgeProc(rbEmbedResizeV1))(ASession, AWidthPx, AHeightPx, AScale);
end;

function rune_bridge_embed_frame_v1(ASession: UInt64; AFlags, ANextMs: PCardinal): Integer; cdecl;
begin
  Result := TEmbedFrameV1(RequireBridgeProc(rbEmbedFrameV1))(ASession, AFlags, ANextMs);
end;

function rune_bridge_embed_input_v1(ASession: UInt64; AInput: PRuneEmbedInputV1; AHandled: PCardinal): Integer; cdecl;
begin
  Result := TEmbedInputV1(RequireBridgeProc(rbEmbedInputV1))(ASession, AInput, AHandled);
end;

function rune_bridge_embed_input_v2(ASession: UInt64; AInput: PRuneEmbedInputV2; AHandled: PCardinal): Integer; cdecl;
begin
  Result := TEmbedInputV2(RequireBridgeProc(rbEmbedInputV2))(ASession, AInput, AHandled);
end;

function rune_bridge_embed_popup_mode_v1(ASession: UInt64; AGeneration, AEnabled: Cardinal): Integer; cdecl;
begin
  Result := TEmbedPopupModeV1(RequireBridgeProc(rbEmbedPopupModeV1))(ASession, AGeneration, AEnabled);
end;

function rune_bridge_embed_popup_snapshot_v1(ASession: UInt64; AGeneration: Cardinal; AOut: PRuneEmbedPopupSnapshotV1; ASize: Cardinal): Integer; cdecl;
begin
  Result := TEmbedPopupSnapshotV1(RequireBridgeProc(rbEmbedPopupSnapshotV1))(ASession, AGeneration, AOut, ASize);
end;

function rune_bridge_embed_popup_dismiss_v1(ASession: UInt64; AGeneration: Cardinal; AViewport, AFrame, AToken: UInt64; AChanged: PCardinal): Integer; cdecl;
begin
  Result := TEmbedPopupDismissV1(RequireBridgeProc(rbEmbedPopupDismissV1))(ASession, AGeneration, AViewport, AFrame, AToken, AChanged);
end;

function rune_bridge_embed_popup_dismiss_v2(ASession: UInt64; AGeneration: Cardinal; AViewport, AFrame, AToken: UInt64; ACause: Cardinal; AChanged: PCardinal): Integer; cdecl;
begin
  Result := TEmbedPopupDismissV2(RequireBridgeProc(rbEmbedPopupDismissV2))(ASession, AGeneration, AViewport, AFrame, AToken, ACause, AChanged);
end;

function rune_bridge_table_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
begin
  Result := TTableGetV1(RequireBridgeProc(rbTableGetV1))(AHost, AName, ABuffer, ACapacity, ARequired);
end;

function rune_bridge_table_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar; AGeneration, ARevision: PRuneEmbedSessionId): Integer; cdecl;
begin
  Result := TTablePatchV1(RequireBridgeProc(rbTablePatchV1))(AHost, AName, APatch, AGeneration, ARevision);
end;

function rune_bridge_table_cell_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
begin
  Result := TTableCellGetV1(RequireBridgeProc(rbTableCellGetV1))(AHost, AName, ABuffer, ACapacity, ARequired);
end;

function rune_bridge_table_cell_patch_v1(AHost: PRuneHost; AName, APatch: PAnsiChar; AGeneration, ARevision: PRuneEmbedSessionId): Integer; cdecl;
begin
  Result := TTableCellPatchV1(RequireBridgeProc(rbTableCellPatchV1))(AHost, AName, APatch, AGeneration, ARevision);
end;

function rune_bridge_table_cell_claim_v1(AHost: PRuneHost; AName: PAnsiChar; ASerial, AExpectedGeneration, AExpectedRevision, AExpectedSource: UInt64; AOut: PRuneTableCellClaimV1; AOutSize: Cardinal): Integer; cdecl;
begin
  Result := TTableCellClaimV1(RequireBridgeProc(rbTableCellClaimV1))(AHost, AName, ASerial, AExpectedGeneration, AExpectedRevision, AExpectedSource, AOut, AOutSize);
end;

function rune_bridge_table_cell_reply_v1(AHost: PRuneHost; AName: PAnsiChar; AClaimId: UInt64; AReply: PAnsiChar; AOut: PRuneTableCellReplyV1; AOutSize: Cardinal): Integer; cdecl;
begin
  Result := TTableCellReplyV1(RequireBridgeProc(rbTableCellReplyV1))(AHost, AName, AClaimId, AReply, AOut, AOutSize);
end;

function rune_bridge_ribbon_claim_event_v1(AHost: PRuneHost; ARequest: PRuneRibbonSourceClaimV1): Integer; cdecl;
begin
  Result := TRibbonClaimEventV1(RequireBridgeProc(rbRibbonClaimEventV1))(AHost, ARequest);
end;

function rune_bridge_owner_window_v1(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
begin
  Result := TOwnerWindowV1(RequireBridgeProc(rbOwnerWindowV1))(AHost, ARequest, ARequestLen, AOutput, ACapacity, ARequired);
end;

function rune_bridge_owner_table_header_v1(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
begin
  Result := TOwnerHeaderV1(RequireBridgeProc(rbOwnerHeaderV1))(AHost, ARequest, ARequestLen, AOutput, ACapacity, ARequired);
end;

function rune_bridge_owner_editor_v1(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
begin
  Result := TOwnerEditorV1(RequireBridgeProc(rbOwnerEditorV1))(AHost, ARequest, ARequestLen, AOutput, ACapacity, ARequired);
end;

function rune_bridge_owner_tree_get_v1(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
begin
  Result := TOwnerTreeGetV1(RequireBridgeProc(rbOwnerTreeGetV1))(AHost, AName, ABuffer, ACapacity, ARequired);
end;

function rune_bridge_owner_tree_patch_v1(AHost: PRuneHost; AName, APatch, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
begin
  Result := TOwnerTreePatchV1(RequireBridgeProc(rbOwnerTreePatchV1))(AHost, AName, APatch, ABuffer, ACapacity, ARequired);
end;

function rune_bridge_patch_button_faces_v1(AHost: PRuneHost; AData: PByte; ALength: NativeUInt): Integer; cdecl;
begin
  Result := TPatchButtonFacesV1(RequireBridgeProc(rbPatchButtonFacesV1))(AHost, AData, ALength);
end;

function rune_host_create(ACallback: TRuneEventCallback; AUserData: Pointer): PRuneHost; cdecl;
begin
  Result := THostCreate(RequireBridgeProc(rbHostCreate))(ACallback, AUserData);
end;

function rune_bridge_set_overlay_open(AHost: PRuneHost; AName: PAnsiChar; AOpen: Cardinal): Integer; cdecl;
begin
  Result := TSetOverlayOpen(RequireBridgeProc(rbSetOverlayOpen))(AHost, AName, AOpen);
end;

function rune_host_destroy(AHost: PRuneHost): Integer; cdecl;
begin
  if AHost = nil then
    Exit(RUNE_OK); // Freeing nil never causes a lazy load.
  Result := THostDestroy(RequireBridgeProc(rbHostDestroy))(AHost);
end;

function rune_bridge_load_tree(AHost: PRuneHost; AJsonUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TLoadTree(RequireBridgeProc(rbLoadTree))(AHost, AJsonUtf8);
end;

function rune_bridge_patch_visibility(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TPatchVisibility(RequireBridgeProc(rbPatchVisibility))(AHost, APatchJsonUtf8);
end;

function rune_bridge_push_text(AHost: PRuneHost; AControlName, ATextUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TPushText(RequireBridgeProc(rbPushText))(AHost, AControlName, ATextUtf8);
end;

function rune_bridge_patch_list_items(AHost: PRuneHost; AListName, AItemsJsonUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TPatchListItems(RequireBridgeProc(rbPatchListItems))(AHost, AListName, AItemsJsonUtf8);
end;

function rune_bridge_patch_edit(AHost: PRuneHost; AControlName, APatchJsonUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TPatchEdit(RequireBridgeProc(rbPatchEdit))(AHost, AControlName, APatchJsonUtf8);
end;

function rune_bridge_patch_input(AHost: PRuneHost; AControlName, APatchJsonUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TPatchInput(RequireBridgeProc(rbPatchInput))(AHost, AControlName, APatchJsonUtf8);
end;

function rune_bridge_data_nav(AHost: PRuneHost; AName, AAction: PAnsiChar): Integer; cdecl;
begin
  Result := TDataNav(RequireBridgeProc(rbDataNav))(AHost, AName, AAction);
end;

function rune_bridge_render_headless_png(AHost: PRuneHost; AWidth, AHeight: Cardinal; AOutPathUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TRenderHeadlessPng(RequireBridgeProc(rbRenderHeadlessPng))(AHost, AWidth, AHeight, AOutPathUtf8);
end;

function rune_bridge_emit_test_event(AHost: PRuneHost; AControlName, AEventKind, APayloadUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TEmitTestEvent(RequireBridgeProc(rbEmitTestEvent))(AHost, AControlName, AEventKind, APayloadUtf8);
end;

function rune_bridge_edit_input(AHost: PRuneHost; AControlName, ATextUtf8: PAnsiChar; ACaret: Cardinal): Integer; cdecl;
begin
  Result := TEditInput(RequireBridgeProc(rbEditInput))(AHost, AControlName, ATextUtf8, ACaret);
end;

function rune_bridge_get_edit(AHost: PRuneHost; AControlName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
begin
  Result := TGetEdit(RequireBridgeProc(rbGetEdit))(AHost, AControlName, ABuffer, ACapacity, ARequired);
end;

function rune_bridge_press(AHost: PRuneHost; AControlName: PAnsiChar): Integer; cdecl;
begin
  Result := TPress(RequireBridgeProc(rbPress))(AHost, AControlName);
end;

function rune_bridge_select_item(AHost: PRuneHost; AListName: PAnsiChar; AIndex: Cardinal): Integer; cdecl;
begin
  Result := TSelectItem(RequireBridgeProc(rbSelectItem))(AHost, AListName, AIndex);
end;

function rune_bridge_set_image_png(AHost: PRuneHost; AName: PAnsiChar; AData: PByte; ALength: NativeUInt): Integer; cdecl;
begin
  Result := TSetImagePng(RequireBridgeProc(rbSetImagePng))(AHost, AName, AData, ALength);
end;

function rune_bridge_validate_png(AData: PByte; ALength: NativeUInt): Integer; cdecl;
begin
  Result := TValidatePng(RequireBridgeProc(rbValidatePng))(AData, ALength);
end;

function rune_bridge_patch_canvas(AHost: PRuneHost; AName, ASceneJsonUtf8: PAnsiChar): Integer; cdecl;
begin
  Result := TPatchCanvas(RequireBridgeProc(rbPatchCanvas))(AHost, AName, ASceneJsonUtf8);
end;

function rune_bridge_set_value(AHost: PRuneHost; AName: PAnsiChar; AValue: Single): Integer; cdecl;
begin
  Result := TSetValue(RequireBridgeProc(rbSetValue))(AHost, AName, AValue);
end;

function rune_bridge_run_window_checked(AHost: PRuneHost; ATitleUtf8: PAnsiChar; AClientWidth, AClientHeight: Cardinal; AQuery: TRuneCloseQuery; AContext: Pointer): Integer; cdecl;
begin
  Result := TRunWindowChecked(RequireBridgeProc(rbRunWindowChecked))(AHost, ATitleUtf8, AClientWidth, AClientHeight, AQuery, AContext);
end;

function rune_bridge_run_window(AHost: PRuneHost; ATitleUtf8: PAnsiChar; AClientWidth, AClientHeight: Cardinal): Integer; cdecl;
begin
  Result := TRunWindow(RequireBridgeProc(rbRunWindow))(AHost, ATitleUtf8, AClientWidth, AClientHeight);
end;

function rune_bridge_set_enabled(AHost: PRuneHost; AControlName: PAnsiChar; AEnabled: Cardinal): Integer; cdecl;
begin
  Result := TSetEnabled(RequireBridgeProc(rbSetEnabled))(AHost, AControlName, AEnabled);
end;
