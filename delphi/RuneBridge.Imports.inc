// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// The private typed import table must cover every public native ABI entry point.
type
  TBridgeSymbol = (rbSdkContractV1, rbHostCreate, rbSetOverlayOpen, rbHostDestroy, rbLoadTree, rbPatchVisibility, rbPushText, rbPatchListItems, rbPatchEdit, rbPatchInput, rbDataNav,
    rbRenderHeadlessPng, rbEmitTestEvent, rbEditInput, rbGetEdit, rbPress, rbSelectItem, rbSetImagePng, rbValidatePng, rbPatchCanvas, rbSetValue, rbRunWindowChecked, rbRunWindow, rbSetEnabled,
    rbAnimationV1, rbPatchFill, rbRegisterFontV1, rbPatchLayoutV1, rbRibbonLoadV1, rbRibbonPatchV1, rbRibbonGetV1, rbThemeSetV1, rbThemeGetV1, rbControlPatchV1, rbControlGetV1, rbEmbedOpenV1,
    rbEmbedBindV1, rbEmbedUnbindV1, rbEmbedCloseV1, rbEmbedResizeV1, rbEmbedFrameV1, rbEmbedInputV1, rbEmbedPopupModeV1, rbEmbedPopupSnapshotV1, rbEmbedPopupDismissV1, rbEmbedPopupDismissV2, rbTableGetV1, rbTablePatchV1, rbRibbonMenuRegisterV1, rbRibbonMenuNextV1, rbRibbonMenuClaimV1, rbRibbonMenuReplyV1, rbRibbonMenuFinishV1, rbEmbedInputV2, rbTableCellGetV1, rbTableCellPatchV1, rbTableCellClaimV1, rbTableCellReplyV1, rbPatchButtonFacesV1, rbRibbonClaimEventV1, rbOwnerWindowV1, rbOwnerHeaderV1, rbOwnerEditorV1, rbOwnerTreeGetV1, rbOwnerTreePatchV1);
  TEmbedOpenV1 = function(AHost: PRuneHost; ASurface: PRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer; ASession: PRuneEmbedSessionId; AGeneration: PCardinal): Integer; cdecl;
  TEmbedBindV1 = function(ASession: UInt64; ASurface: PRuneEmbedSurfaceV1; AWake: TRuneEmbedWakeV1; ACtx: Pointer; AGeneration: PCardinal): Integer; cdecl;
  TEmbedUnbindV1 = function(ASession: UInt64): Integer; cdecl;
  TEmbedCloseV1 = function(ASession: UInt64): Integer; cdecl;
  TEmbedResizeV1 = function(ASession: UInt64; AWidthPx, AHeightPx: Cardinal; AScale: Single): Integer; cdecl;
  TEmbedFrameV1 = function(ASession: UInt64; AFlags, ANextMs: PCardinal): Integer; cdecl;
  TEmbedInputV1 = function(ASession: UInt64; AInput: PRuneEmbedInputV1; AHandled: PCardinal): Integer; cdecl;
  TEmbedInputV2 = function(ASession: UInt64; AInput: PRuneEmbedInputV2; AHandled: PCardinal): Integer; cdecl;
  TEmbedPopupModeV1 = function(ASession: UInt64; AGeneration, AEnabled: Cardinal): Integer; cdecl;
  TEmbedPopupSnapshotV1 = function(ASession: UInt64; AGeneration: Cardinal; AOut: PRuneEmbedPopupSnapshotV1; ASize: Cardinal): Integer; cdecl;
  TEmbedPopupDismissV1 = function(ASession: UInt64; AGeneration: Cardinal; AViewport, AFrame, AToken: UInt64; AChanged: PCardinal): Integer; cdecl;
  TEmbedPopupDismissV2 = function(ASession: UInt64; AGeneration: Cardinal; AViewport, AFrame, AToken: UInt64; ACause: Cardinal; AChanged: PCardinal): Integer; cdecl;
  TTableGetV1 = function(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TTablePatchV1 = function(AHost: PRuneHost; AName, APatch: PAnsiChar; AGeneration, ARevision: PRuneEmbedSessionId): Integer; cdecl;
  TTableCellGetV1 = function(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TTableCellPatchV1 = function(AHost: PRuneHost; AName, APatch: PAnsiChar; AGeneration, ARevision: PRuneEmbedSessionId): Integer; cdecl;
  TTableCellClaimV1 = function(AHost: PRuneHost; AName: PAnsiChar; ASerial, AExpectedGeneration, AExpectedRevision, AExpectedSource: UInt64; AOut: PRuneTableCellClaimV1; AOutSize: Cardinal): Integer; cdecl;
  TTableCellReplyV1 = function(AHost: PRuneHost; AName: PAnsiChar; AClaimId: UInt64; AReply: PAnsiChar; AOut: PRuneTableCellReplyV1; AOutSize: Cardinal): Integer; cdecl;
  TRibbonClaimEventV1 = function(AHost: PRuneHost; ARequest: PRuneRibbonSourceClaimV1): Integer; cdecl;
  TPatchButtonFacesV1 = function(AHost: PRuneHost; AData: PByte; ALength: NativeUInt): Integer; cdecl;
  TOwnerWindowV1 = function(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TOwnerHeaderV1 = function(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TOwnerEditorV1 = function(AHost: PRuneHost; ARequest: PByte; ARequestLen: Cardinal; AOutput: PByte; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TOwnerTreeGetV1 = function(AHost: PRuneHost; AName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TOwnerTreePatchV1 = function(AHost: PRuneHost; AName, APatch, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TBridgeProcs = array [TBridgeSymbol] of Pointer;
  TBridgeModule = NativeUInt;
  THostCreate = function(ACallback: TRuneEventCallback; AUserData: Pointer): PRuneHost; cdecl;
  TSetOverlayOpen = function(AHost: PRuneHost; AName: PAnsiChar; AOpen: Cardinal): Integer; cdecl;
  THostDestroy = function(AHost: PRuneHost): Integer; cdecl;
  TLoadTree = function(AHost: PRuneHost; AJsonUtf8: PAnsiChar): Integer; cdecl;
  TPatchVisibility = function(AHost: PRuneHost; APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  TPushText = function(AHost: PRuneHost; AControlName, ATextUtf8: PAnsiChar): Integer; cdecl;
  TPatchListItems = function(AHost: PRuneHost; AListName, AItemsJsonUtf8: PAnsiChar): Integer; cdecl;
  TPatchEdit = function(AHost: PRuneHost; AControlName, APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  TPatchInput = function(AHost: PRuneHost; AControlName, APatchJsonUtf8: PAnsiChar): Integer; cdecl;
  TDataNav = function(AHost: PRuneHost; AName, AAction: PAnsiChar): Integer; cdecl;
  TRenderHeadlessPng = function(AHost: PRuneHost; AWidth, AHeight: Cardinal; AOutPathUtf8: PAnsiChar): Integer; cdecl;
  TEmitTestEvent = function(AHost: PRuneHost; AControlName, AEventKind, APayloadUtf8: PAnsiChar): Integer; cdecl;
  TEditInput = function(AHost: PRuneHost; AControlName, ATextUtf8: PAnsiChar; ACaret: Cardinal): Integer; cdecl;
  TGetEdit = function(AHost: PRuneHost; AControlName, ABuffer: PAnsiChar; ACapacity: Cardinal; ARequired: PCardinal): Integer; cdecl;
  TPress = function(AHost: PRuneHost; AControlName: PAnsiChar): Integer; cdecl;
  TSelectItem = function(AHost: PRuneHost; AListName: PAnsiChar; AIndex: Cardinal): Integer; cdecl;
  TSetImagePng = function(AHost: PRuneHost; AName: PAnsiChar; AData: PByte; ALength: NativeUInt): Integer; cdecl;
  TValidatePng = function(AData: PByte; ALength: NativeUInt): Integer; cdecl;
  TPatchCanvas = function(AHost: PRuneHost; AName, ASceneJsonUtf8: PAnsiChar): Integer; cdecl;
  TSetValue = function(AHost: PRuneHost; AName: PAnsiChar; AValue: Single): Integer; cdecl;
  TRunWindowChecked = function(AHost: PRuneHost; ATitleUtf8: PAnsiChar; AClientWidth, AClientHeight: Cardinal; AQuery: TRuneCloseQuery; AContext: Pointer): Integer; cdecl;
  TRunWindow = function(AHost: PRuneHost; ATitleUtf8: PAnsiChar; AClientWidth, AClientHeight: Cardinal): Integer; cdecl;
  TSetEnabled = function(AHost: PRuneHost; AControlName: PAnsiChar; AEnabled: Cardinal): Integer; cdecl;

const
  BridgeExport: array [TBridgeSymbol] of PAnsiChar = ('rune_bridge_sdk_contract_v1', 'rune_host_create', 'rune_bridge_set_overlay_open', 'rune_host_destroy', 'rune_bridge_load_tree',
    'rune_bridge_patch_visibility', 'rune_bridge_push_text', 'rune_bridge_patch_list_items', 'rune_bridge_patch_edit', 'rune_bridge_patch_input', 'rune_bridge_data_nav',
    'rune_bridge_render_headless_png', 'rune_bridge_emit_test_event', 'rune_bridge_edit_input', 'rune_bridge_get_edit', 'rune_bridge_press', 'rune_bridge_select_item', 'rune_bridge_set_image_png',
    'rune_bridge_validate_png', 'rune_bridge_patch_canvas', 'rune_bridge_set_value', 'rune_bridge_run_window_checked', 'rune_bridge_run_window', 'rune_bridge_set_enabled', 'rune_bridge_animation_v1',
    'rune_bridge_patch_fill', 'rune_bridge_register_font_v1', 'rune_bridge_patch_layout_v1', 'rune_bridge_ribbon_load_v1', 'rune_bridge_ribbon_patch_v1', 'rune_bridge_ribbon_get_v1',
    'rune_bridge_set_theme_v1', 'rune_bridge_get_theme_v1', 'rune_bridge_control_patch_v1', 'rune_bridge_control_get_v1', 'rune_bridge_embed_open_v1', 'rune_bridge_embed_bind_v1',
    'rune_bridge_embed_unbind_v1', 'rune_bridge_embed_close_v1', 'rune_bridge_embed_resize_v1', 'rune_bridge_embed_frame_v1', 'rune_bridge_embed_input_v1', 'rune_bridge_embed_popup_mode_v1', 'rune_bridge_embed_popup_snapshot_v1', 'rune_bridge_embed_popup_dismiss_v1', 'rune_bridge_embed_popup_dismiss_v2', 'rune_bridge_table_get_v1', 'rune_bridge_table_patch_v1',
    'rune_bridge_ribbon_menu_register_v1', 'rune_bridge_ribbon_menu_next_v1', 'rune_bridge_ribbon_menu_claim_v1', 'rune_bridge_ribbon_menu_reply_v1', 'rune_bridge_ribbon_menu_finish_v1', 'rune_bridge_embed_input_v2', 'rune_bridge_table_cell_get_v1', 'rune_bridge_table_cell_patch_v1', 'rune_bridge_table_cell_claim_v1', 'rune_bridge_table_cell_reply_v1', 'rune_bridge_patch_button_faces_v1', 'rune_bridge_ribbon_claim_event_v1', 'rune_bridge_owner_window_v1', 'rune_bridge_owner_table_header_v1', 'rune_bridge_owner_editor_v1', 'rune_bridge_owner_tree_get_v1', 'rune_bridge_owner_tree_patch_v1');
