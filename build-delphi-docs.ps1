[CmdletBinding()]
param(
    [string] $DelphiRoot = '',
    [string] $OutputDir = '',
    [string] $ReceiptOut = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$root = $PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot
$delphi = Join-Path $root 'delphi'
$demo = Join-Path $root 'examples\pascal'
$compiler = Join-Path $DelphiRoot 'bin\dcc64.exe'
$rtl = Join-Path $DelphiRoot 'lib\win64\release'
if (-not (Test-Path -LiteralPath $compiler -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $rtl 'FMX.Forms.dcu') -PathType Leaf)) {
    throw "Delphi Win64 compiler or FMX RTL not found under $DelphiRoot."
}

# Keep the documentation build's DCUs and EXE isolated. This compiles the
# GUI DPR without executing it or modifying the existing packaged EXEs.
$scratch = Join-Path $root ('target\win64-build-stage-xmldoc-'+[Guid]::NewGuid().ToString('N'))
$raw = Join-Path $scratch 'xml'
$dcu = Join-Path $scratch 'dcu'
$output = if (-not $OutputDir) { Join-Path $root 'build\local\xmldoc' }
          elseif ([IO.Path]::IsPathRooted($OutputDir)) { [IO.Path]::GetFullPath($OutputDir) }
          else { [IO.Path]::GetFullPath((Join-Path $root $OutputDir)) }
# Generated help and validation receipts must never enter a release tree.
function Assert-RuneLocalXmlOutput([string]$candidate) {
    $base=[IO.Path]::GetFullPath((Join-Path $root 'build\local')).TrimEnd('\')
    $full=[IO.Path]::GetFullPath($candidate).TrimEnd('\')
    if(-not $full.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase)){
        throw 'Generated XMLDoc and its receipt must be under the ignored build/local directory.'
    }
    for($p=$full;$p -ine $root;$p=Split-Path -Parent $p){
        $item=Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        if($null -ne $item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
            throw "Refusing a link in local XMLDoc output: $p"
        }
    }
}
Assert-RuneLocalXmlOutput $output
if (-not $ReceiptOut) { $ReceiptOut=Join-Path $output 'dcc-inputs.json' }
$r=if ([IO.Path]::IsPathRooted($ReceiptOut)) {[IO.Path]::GetFullPath($ReceiptOut)} else {[IO.Path]::GetFullPath((Join-Path $root $ReceiptOut))}
Assert-RuneLocalXmlOutput $r
if ([IO.Path]::GetExtension($r) -ine '.json' -or (Test-Path -LiteralPath $r -PathType Container)) {
    throw 'Select a .json file under build/local for the local validation receipt.'
}
try {
[void] [IO.Directory]::CreateDirectory($raw)
[void] [IO.Directory]::CreateDirectory($dcu)
# Bind this local verification to the exact public units/includes
# (Git LF and a Windows CRLF checkout are equivalent Pascal input here).
function Get-RuneDocSources {
    $result = [ordered]@{}
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        foreach ($p in (Get-ChildItem -LiteralPath $delphi -File | Where-Object { $_.Extension -in @('.pas','.inc') -and $_.Name -ine 'user_defines.inc' } | Sort-Object Name)) {
            $bytes = [IO.File]::ReadAllBytes($p.FullName)
            $str = [Text.UTF8Encoding]::new($false,$true).GetString($bytes).Replace("`r`n","`n")
            $result["delphi/"+$p.Name] = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($str)))).Replace('-','').ToLowerInvariant()
        }
    } finally { $sha.Dispose() }
    return $result
}
# Check and capture the same manifest/generated semantic identity used by
# the C, Rust and Pascal clients, not the product version or export count.
function Get-RuneDocContract {
    $generator = Join-Path $root 'tools/generate_sdk_contract.py'
    function Read-RuneDocContractInputs {
        $files = [ordered]@{}
        foreach ($rel in @('sdk/rune_bridge_contract.json','tools/generate_sdk_contract.py',
        'src/sdk_contract_generated.rs','include/rune_bridge_contract.h',
        'include/rune_bridge_exports.inc','delphi/RuneSdkContract.inc')) {
            $files[$rel] = (Get-FileHash -LiteralPath (Join-Path $root $rel) -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        return $files
    }
    $files = Read-RuneDocContractInputs
    & python -B $generator --check | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Generated SDK contract is not current for XMLDoc.' }

    $inc = [IO.File]::ReadAllText((Join-Path $root 'delphi/RuneSdkContract.inc'))
    $match = [regex]::Matches($inc, "(?m)^\s*RUNE_SDK_CONTRACT_HEX\s*=\s*'([0-9a-f]{64})';\r?$")
    if ($match.Count -ne 1) { throw 'Cannot identify the generated Pascal SDK contract.' }
    $checked = Read-RuneDocContractInputs
    if (($files|ConvertTo-Json -Compress) -cne ($checked|ConvertTo-Json -Compress)) {
        throw 'SDK contract inputs changed during XMLDoc preflight.'
    }
    return [ordered]@{semantic_sha256=$match[0].Groups[1].Value;inputs=$files}
}
$docContractBefore = Get-RuneDocContract
$sourceBefore = Get-RuneDocSources
$started = [DateTime]::UtcNow
Push-Location -LiteralPath $demo
try {
    foreach ($name in @('RuneGuiDemo','RuneGridDemo','RuneRibbonDemo','RuneThemeDemo','RuneHybridVcl','RuneHybridFmx','RuneProjectionVcl','RuneControllerDemo','RuneMvvmExample','RuneControllerVclExample','RuneControllerFmxExample','MfcRibbonToRibbonX','RuneOwnerTableExample','RuneOwnerWindowExample','RuneOwnerDataModelExample','RuneHeaderCompanionExample')) {
        $entry=Join-Path $demo "$name\$name.dproj"
        Invoke-RuneDelphiWin64Build $DelphiRoot $entry $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    }
    foreach ($test in @('RuneRibbonCommandBindingsTests','RuneTableModelTests','RuneTableControllerTests','RuneProjectionFamilyToolkitTests','RuneProjectionStandardScalarTests','RuneProjectionButtonFaceTests')) {
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root "tests/acceptance/mvvm/$test.dproj") $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    }
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneVclPopupRegionTests.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneVclManagedMenuTests.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneRibbonDateWireTests.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneAppliedMaskWireTests.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneRibbonSourceApiProbe.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneTableCellModelTests.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/controller/RuneIntegratedFlatFacetOwnerGateTests.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneButtonFaceWireTests.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneOwnerCellVclTests.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/RuneOwnerEditorBindingCompileProbe.dproj') $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    foreach ($test in @('RuneProjectionTests','RuneProjectionLayoutTests')) {
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root "tests/acceptance/$test.dproj") $scratch $dcu @("/p:DCC_OutputXMLDocumentation=true", "/p:DCC_XMLOutput=$raw")
    }
} finally {
    Pop-Location
}

# These are the reusable Delphi bridge units. The compiler also emits XML
# for the Field Atlas application; don't publish sample code as framework API.
$required = [ordered] @{
    RuneBridge = @(
        'TRuneEventCallback', 'TRuneCloseQuery', 'TRuneAnimationPhase', 'TRuneAnimationState', 'TRuneAnimation',
        'Bind', 'PlayTo', 'Pause', 'Resume', 'Seek', 'Stop', 'ReadState',
        'RUNE_SDK_CONTRACT_SIZE', 'RUNE_SDK_CONTRACT_V1', 'RUNE_SDK_CONTRACT_HEX', 'RUNE_LOAD_CONTRACT_MISMATCH',
        'rune_bridge_sdk_contract_v1', 'rune_bridge_set_theme_v1', 'rune_bridge_get_theme_v1',
        'rune_bridge_control_get_v1', 'rune_bridge_control_patch_v1', 'ReadRuneControlJson',
        'rune_bridge_ribbon_load_v1',
        'rune_bridge_ribbon_patch_v1', 'rune_bridge_ribbon_get_v1', 'ReadRuneRibbonJson',
        'rune_bridge_ribbon_menu_register_v1','rune_bridge_ribbon_menu_next_v1','rune_bridge_ribbon_menu_claim_v1','rune_bridge_ribbon_menu_reply_v1','rune_bridge_ribbon_menu_finish_v1',
        'TRuneRibbonSourceClaimV1','PRuneRibbonSourceClaimV1','rune_bridge_ribbon_claim_event_v1',
        'rune_bridge_patch_fill', 'rune_bridge_register_font_v1', 'rune_bridge_patch_layout_v1', 'rune_bridge_patch_button_faces_v1',
        'RUNE_BRIDGE_DLL', 'RUNE_BRIDGE_FILE_NAME', 'RUNE_LOAD_UNSUPPORTED', 'RUNE_LOAD_NOT_FOUND',
        'RUNE_LOAD_OPEN_FAILED', 'RUNE_LOAD_MISSING_EXPORT', 'RUNE_LOAD_REENTRANT',
        'RUNE_LOAD_ALREADY_INITIALIZED', 'LoadBridgeLib', 'TryLoadRuneBridge', 'RuneBridgeLoadedPath',
        'RUNE_OK', 'RUNE_NO_CALLBACK', 'RUNE_STALE',
        'RUNE_BAD_ARGUMENT', 'RUNE_BAD_UTF8', 'RUNE_BAD_DATA', 'RUNE_IO_ERROR',
        'RUNE_BAD_TARGET', 'RUNE_BAD_RANGE', 'RUNE_RUNTIME_ERROR', 'RUNE_BUFFER_TOO_SMALL',
        'RUNE_BUSY', 'RUNE_WRONG_THREAD', 'RUNE_UNSUPPORTED', 'TRuneEmbedSurfaceV1','TRuneEmbedInputV1','TRuneEmbedWakeV1',
        'rune_bridge_embed_open_v1','rune_bridge_embed_bind_v1','rune_bridge_embed_unbind_v1','rune_bridge_embed_close_v1',
        'rune_bridge_embed_resize_v1','rune_bridge_embed_frame_v1','rune_bridge_embed_input_v1','rune_bridge_embed_input_v2','TRuneEmbedInputV2','PRuneEmbedInputV2',
        'TRuneEmbedPopupRectV1','TRuneEmbedPopupSnapshotV1','PRuneEmbedPopupSnapshotV1','rune_bridge_embed_popup_mode_v1','rune_bridge_embed_popup_snapshot_v1','rune_bridge_embed_popup_dismiss_v1','rune_bridge_embed_popup_dismiss_v2',
        'rune_bridge_table_get_v1','rune_bridge_table_patch_v1','ReadRuneTableJson', 'rune_bridge_owner_table_header_v1',
        'rune_bridge_table_cell_get_v1','rune_bridge_table_cell_patch_v1','rune_bridge_table_cell_claim_v1','rune_bridge_table_cell_reply_v1','ReadRuneTableCellJson',
        'TRuneTableCellClaimV1','PRuneTableCellClaimV1','TRuneTableCellReplyV1','PRuneTableCellReplyV1',
        'rune_host_create', 'rune_host_destroy', 'rune_bridge_load_tree', 'rune_bridge_patch_visibility',
        'rune_bridge_set_overlay_open', 'rune_bridge_patch_input', 'rune_bridge_patch_canvas',
        'rune_bridge_set_image_png', 'rune_bridge_validate_png', 'rune_bridge_set_value', 'rune_bridge_push_text', 'rune_bridge_patch_list_items', 'rune_bridge_patch_edit',
        'rune_bridge_render_headless_png', 'rune_bridge_emit_test_event',
        'rune_bridge_edit_input', 'rune_bridge_get_edit', 'rune_bridge_press',
        'rune_bridge_select_item', 'CheckRune', 'ReadRuneEditJson',
        'rune_bridge_run_window_checked', 'rune_bridge_run_window', 'rune_bridge_set_enabled', 'CheckRuneWindow'
    )
    RuneViewModel = @('TRuneViewModel','TRuneViewModelChanged','TRuneChoiceItem','TRuneChoiceItems','TRuneChoiceList','CreateChoices','AcceptChoice','ResolveChoices','SelectedKey','Snapshot','Replace','SelectFromUser','RuneChoice','CheckAccess','Changed','DependsOn','SetField','BeginUpdate','EndUpdate','Subscribe','Unsubscribe')
    RuneBindingJson = @('TRuneBindingJson','TRuneJsonKind','TRuneJsonValue','Field','Child','SetString','SetFlag','SetBit')
    RuneBindings = @('TRuneBindings','ERuneBindingError','ERuneBindingPostCommitError','TRuneBindingDirection','Caption','EditText','Checked','Enabled','Visible','Command','NotifyCommand','ListChoice','ComboChoice','LoadBoundTree')
    RuneProjectionAdapters = @('TRuneProjectionLeafState','IRuneProjectionLeafAdapter','TRuneProjectionLeafAdapter','IRuneProjectionCompoundLeafAdapter','TRuneProjectionCompoundLeafAdapter','IRuneProjectionFamilyAdapterV1','TRuneProjectionFamilyLeafAdapter','TRuneProjectionCompoundFamilyLeafAdapter','CaptureFamily','ApplyFamilyChange','AcceptInternalChild','TRuneProjectionAdapters','Capture','Press','ChangeText','ChangeChecked','RegisterAdapter','Clone','Find','BeforeDestruction','CaptureRuneProjectionLeaf','WriteRuneProjectionLeaf','SameRuneProjectionLeafShape','DispatchRuneProjectionLeaf')
    RuneRibbonCommandBindings = @('ERuneRibbonBindingError','TRuneRibbonBindingResult','TRuneRibbonCommandState','TRuneRibbonCommandQuery','TRuneRibbonCommandExecute','TRuneRibbonCommandBindings','Bind','Attach','Detach','Dispatch','Refresh')
    RuneProjectionStandard = @('TRuneProjectionStandardKind','TRuneProjectionStandardKinds','CaptureRuneStandardProgress')
    RuneProjectionStandardVcl = @('TRuneVclProgressBarAdapter','CaptureFamily','RegisterRuneVclStandardScalarAdapters')
    RuneProjectionFamilies = @('TRuneProjectionFamilyKind','TRuneProjectionImageMode','TRuneProjectionFamilyChange','TRuneProjectionFamilyEvent','TRuneProjectionFamilyState','Progress','Image','Slider','Number','Date','Combo','Radio','Valid','SameShape','SameValue','DifferenceFrom','ToNodeFieldsJson','ToInputOwnerJson','DecodeChange')
    RuneProjectionSync = @('TRuneProjectionFamilyWitness','TRuneProjectionFamilyWitnesses','SyncRuneProjectionValues','ReconcileRejectedRuneProjectionFamily')
    RuneTableModel = @('ERuneTableModelError','TRuneTableVersion','TRuneTableKey','TRuneTableColumn','TRuneTableRow','TRuneTableSelection','TRuneTableSort','TRuneTableSnapshot','TRuneTableState','TRuneTableProposal','Matches','Signed','Unsigned','Text','FromWire','TrySigned','TryUnsigned','TryText','Clone','RowIndex','ColumnIndex','Eligible','RuneTableInstallJson','RuneTableReplaceJson','ReadRuneTableState','ReadRuneTableProposal')
    RuneTableController = @('ERuneTableControllerError','ERuneTableStaleError','ERuneTableOwnerError','ERuneTableViewSyncError','TRuneTableReply','TRuneTableProposalHandler','TRuneTableReceipt','TRuneTableController','Attach','AttachExisting','Detach','Install','ReplaceAt','ReadState','CaptureEvent','DispatchReceipt','HandleEvent','MarkSourceCommitted','PublishSnapshot','InvalidateReceipts','InputAllowed','Proposal')
    RuneTableCellModel = @('TRuneTableCellAddress','TRuneTableActiveCell','TRuneTableCellCapabilities','TRuneTableCellStamp','TRuneTableCellAction','TRuneTableCellProposal','TRuneTableCellState','TRuneTableCellSourceStatus','TRuneTableCellViewStatus','TRuneTableCellOutcome','Make','Valid','Matches','None','Select','ReadOnlyPress','NativeValid','RuneTableCellEnableJson','RuneTableCellReplaceJson','RuneTableCellEnablePresentedJson','RuneTableCellReplacePresentedJson','RuneTableCellSelectJson','ReadRuneTableCellProposal','ReadRuneTableCellState','VerifyRuneTableCellClaim','ReadRuneTableCellOutcome','RuneTableCellAcceptJson')
    RuneTableCellController = @('ERuneTableCellCommandError','TRuneTableCellCommand','TRuneTableCellProvider','TRuneTableCellDrainResult','TRuneTableCellController','CreateOutcome','Outcome','Proposal','MarkSourceCommitted','AcceptSelection','AcknowledgeCommand','Reject','ReportIndeterminate','Accept','Deliver','Attach','AttachExisting','Detach','Enable','ReplaceAt','EnablePresented','ReplacePresentedAt','SelectAt','ReadState','CaptureEvent','DispatchPending','InvalidateReceipts','InputAllowed','Active')
    RuneOwnerEditors = @('TRuneOwnerEditorSelection','TRuneOwnerEditorField','TRuneOwnerEditorGroup','TRuneOwnerEditorPresented','TRuneOwnerEditorSnapshot','TRuneOwnerEditorOffer','TRuneOwnerEditorOutcome','TRuneOwnerEditorProvider','TRuneOwnerEditorNativeWitness','RequireCreatorThread','InvokeEligible','InvokeDeliver','EditorEligible','DeliverEditor','ReadRuneOwnerEditorOffer','ReadRuneOwnerEditorSnapshot','RuneOwnerEditorGroupJson','RuneOwnerEditorGetJson','RuneOwnerEditorInstallJson','RuneOwnerEditorReplyJson','RuneOwnerEditorExactOffer','RuneOwnerEditorGet','RuneOwnerEditorInstallAt','RuneOwnerEditorReply')
    RuneOwnerWindowController = @('TRuneOwnerWindowProvider','TRuneOwnerWindowDrain','TRuneOwnerWindowController','Accept','ReadPage','StageNew','SetAllowed','RetireBeforeSourceMutation','DrainOne','RetryCleanup','Active','Retired','HasFinishDebt','LastPublicationAccepted')
    RuneOwnerWindowModel = @('TRuneWindowMode','TRuneWindowProfile','TRuneWindowStamp','TRuneWindowVersion','TRuneWindowRange','TRuneWindowAnchor','TRuneWindowReceipt','TRuneWindowHeightRun','TRuneWindowFont','TRuneWindowStyle','TRuneWindowOrder','TRuneWindowState','Matches','Valid','ReadRuneWindowReceipt','ReadRuneWindowState','RuneWindowGetJson','RuneWindowInstallJson','RuneWindowReceiptJson','RuneWindowClaimJson','RuneWindowDeclineJson','RuneWindowFinishJson','RuneWindowExactFinishSettled','RuneWindowRetireJson','RuneWindowPublishJson','RuneWindowMutation','RuneWindowRead')
    RuneOwnerWindowScope = @('TRuneWindowRawKind','TRuneWindowRawPermit','TRuneOwnerWindowScope','BindWindowRegistration','RetireWindowRegistration','ConsumeRawCall','RuneOwnerActualTurnBlocksDetach')
    RuneTreeController = @('TRuneTreePublishResult','TRuneTreeReadResult','TRuneTreeBindResult','TRuneTreeController','Create','BeforeDestruction','Destroy','Install','ReplaceAt','CompletePage','ReadState','BindPageWork','Detach','NodeName')
    RuneTreeModel = @('ERuneTreeModelError','TRuneTreeChildKind','TRuneTreeChildren','Leaf','Unloaded','Complete','Partial','Loading','LoadingPage','TRuneTreeNode','Root','Child','TRuneTreeNodes','TRuneTreeSnapshot','Clone','NodeIndex','TRuneTreePageReceipt','Valid','Matches','TRuneTreePageReceipts','TRuneTreePublication','TRuneTreeState','ValidateRuneTreeSnapshot','RuneTreeInstallJson','RuneTreeReplaceJson','RuneTreeCompletePageJson','ReadRuneTreePublication','ReadRuneTreeState')
    RuneTreePageScope = @('TRuneTreeRawKind','TRuneTreeRawPermit','TRuneTreePageScope','Create','BeforeDestruction','Destroy','BindNativeAttachment','RetireNativeAttachment','ConsumeRawCall','TakeRetiredPages','Attachment','Busy','HasRetirementDebt')
    RuneTreePages = @('IRuneTreePageCancellation','Cancel','TRuneTreePageRetireKind','TRuneTreePageRetirement','TRuneTreePageRetirements','TRuneTreeRegistryResult','TRuneTreePublicationTurn','TRuneTreePublicationKind','TRuneTreeNativePublication','TRuneTreeWorkBindResult','TRuneTreePageRegistry','Create','BeforeDestruction','Attach','CanInstall','CanReplace','CanComplete','BeginPublication','FinishPublication','AcceptInstall','AcceptReplace','AcceptComplete','LoseAccepted','BindWork','Current','Retire','Attachment','Version','Busy','NativeTurnActive','Identity')
    RuneVclOwnerEditorSources = @('TRuneVclOwnerEditorHost','TRuneVclOwnerEditorBinding','Sources')
    RuneTableHeaderModel = @('ERuneHeaderError','TRuneHeaderKeys','TRuneHeaderStamp','TRuneHeaderScalarKind','TRuneHeaderScalarKinds','TRuneHeaderScalar','TRuneHeaderScalars','TRuneHeaderOperator','TRuneHeaderOperators','TRuneHeaderEntryMode','TRuneHeaderCapability','TRuneHeaderCapabilities','TRuneHeaderColumn','TRuneHeaderColumns','TRuneHeaderSortTerm','TRuneHeaderSortTerms','TRuneHeaderCriterion','TRuneHeaderCriteria','TRuneHeaderPreset','TRuneHeaderPresets','TRuneHeaderChoice','TRuneHeaderChoices','TRuneHeaderSnapshot','TRuneHeaderOptionPage','TRuneHeaderActionKind','TRuneHeaderAction','Valid','Matches','Null','Text','BooleanValue','Signed','Unsigned','Decimal','Binary64','Date','OwnerToken','Validate','Clone','SameState','ColumnIndex','EligibleCount','HasVisibleBody','ChoiceIndex','ValidateFor')
    RuneTableHeaderController = @('TRuneHeaderOrigin','TRuneHeaderIngress','TRuneHeaderEffect','TRuneHeaderViewResult','TRuneHeaderResult','TRuneHeaderReply','TRuneHeaderProvider','TRuneHeaderReceipt','TRuneTableHeaderController','MarkRejected','MarkUnchanged','MarkSourceCommitted','Current','ReadState','ReadChoices','AcceptIngress','CanApply','SettleAndDisarm','Apply','Publish','Retire','Attach','Close','Snapshot','LoadChoices','Capture','CaptureProgrammatic','ReserveNativeViewIngress','Cancel','Dispatch','RetryCleanup','Active','Attachment','Pending','CleanupPending')
    RuneIntegratedHeaderModel = @('TRuneIntegratedScope','TRuneIntegratedPairStamp','TRuneIntegratedBodyValue','TRuneIntegratedReadState','TRuneIntegratedReceipt','TRuneIntegratedFilterProfile','TRuneIntegratedDatePickerPresentation','TRuneIntegratedDistinctValues','TRuneIntegratedFacetToken','TRuneIntegratedFacetPage','TRuneIntegratedFacetWitness','TRuneIntegratedDetailLoadToken','TRuneIntegratedDetailInstance',
        'TRuneIntegratedPagedToken','TRuneIntegratedPagedPage','TRuneIntegratedPagedOwnerCustody','TRuneIntegratedDetailTreeOccurrence','TRuneIntegratedDetailTreePath','TRuneIntegratedDetailTreeBranchScope','TRuneIntegratedDetailTreeToken','TRuneIntegratedDetailTreePublication','TRuneIntegratedDetailTreeTerminal','TRuneIntegratedDetailTreeState','TRuneIntegratedDetailTreeChild','TRuneIntegratedDetailTreeRequest',
        'TRuneDetailTreeV2Witness','TRuneDetailTreeV2View','TRuneDetailTreeV2Action','TRuneDetailTreeV2Receipt','TRuneDetailTreeV2Snapshot','TRuneDetailTreeV2Effect','TRuneDetailTreeV2Outcome','TRuneDetailTreeV2Terminal','TRuneDetailTreeV2Phase','TRuneDetailTreeV2LeafState','TRuneDetailTreeV2ChildRole','TRuneDetailTreeV2LeafChild','TRuneDetailTreeV2LeafOp','TRuneDetailTreeV2LeafRequest','TRuneDetailTreeV2StableMount','TRuneDetailTreeV2StableFamily','TRuneDetailTreeV2MountedChild','TRuneDetailTreeV2FamilyUnion','TRuneDetailTreeV2FamilyTerminal','TRuneDetailTreeV2FamilyDebt','TRuneDetailTreeV2FamilyMount','TRuneDetailTreeV2FamilyState','TRuneDetailTreeV2ReadOp','TRuneDetailTreeV2ReadRequest',
        'RuneIntegratedNormalizeColumnWidth','RuneIntegratedColumnWidthPixels','ValidateRuneIntegratedProgrammaticWidthFor')
    RuneIntegratedDetailTreeLane = @('TRuneDetailTreeStatus','TRuneDetailTreeDrain','TRuneDetailTreeOwnerPort','TRuneIntegratedDetailTreeLane','Enable','Capture','CaptureNegative','Pump','RequestClose','Tracking','Enabled','CleanupPending','MountedCount','LocalBorrowActive')
    RuneIntegratedDetailTreeV2Selection = @('TRuneDetailTreeV2BorrowAdmission','TRuneDetailTreeV2Port','TRuneDetailTreeV2SelectionDrain','TRuneDetailTreeV2Selection','TRuneDetailTreeV2FamilyStatus','TRuneDetailTreeV2FamilyDrain','TRuneDetailTreeV2FamilyPort','TRuneDetailTreeV2Family','AddSettledMount','ForgetCollapsedMount','Capture','CaptureIgnored','CaptureLoad','CaptureIgnoredLoad','CaptureLeaf','CaptureIgnoredLeaf','Pump','RequestClose','Tracking','CleanupPending','LocalBorrowActive','LocalReadActive','MountCount','MountedCount')
    RuneIntegratedGridController = @('TRuneIntegratedGridProvider','TRuneIntegratedGridController','ReadState','ReadBody','ReadInlineFilterProfile','ReadFilterFacet','ReadDetailRelations','ReadDetail','Attach','AttachInlineFilters','AttachFacetFilters','EnableDetails','Pump','PumpDetails','PumpFacets','Close','RetryCleanup',
        'ReadFilterFacetPage','SupportsPagedReceiptCustody','BeginPagedReceiptCustody','CompletePagedReceiptCustody','AttachPagedFacetFilters','AttachCustodialPagedFacetFilters','PumpPagedFacets','AttachBodyActions','ReadBodyActionProfile','CanApplyBody','SettleAndDisarmBody','ApplyBody',
        'ReadDetailTreeRelations','ReadDetailTreeChild','DetailTreeBranchCurrent','SupportsDetailTreeV2','ReadDetailTreeV2Relations','ObserveDetailTreeV2LoadWitness','ReadDetailTreeV2Child','ObserveDetailTreeV2Witness','CanApplyDetailTreeV2Selection','BeginDetailTreeV2SelectionBorrow','ApplyDetailTreeV2Selection','ReadDetailTreeV2SelectionAfter','EndDetailTreeV2SelectionBorrow','EnableDetailTree','EnableDetailTreeV2','DisableDetailTree','PumpDetailTree','DetailTreeTracking','DetailTreeMountedCount','DetailTreeCleanupPending','SetColumnWidth','RefreshFromOwner','ReadNativeReadiness')
    RuneTableHeaderCompanion = @('TRuneHeaderNativeWitness','TRuneHeaderClock','TRuneHeaderCaptionCompare','TRuneHeaderCompanionTurn','TRuneHeaderPaneMode','TRuneHeaderPanePhase','TRuneHeaderPaneRequest','TRuneHeaderPaneWitness','TRuneHeaderPaneValidate','TRuneHeaderCompanion','ConfigureCollapsibleToolbar','CollapsibleToolbar','PaneMode','Attach','InstallDetached','TryReadPaneRequest','TryTakePaneRequest','CommitPaneDetached','CancelPaneRequest','ConfirmPaneDrawn','RetirePaneDetached','Pump','Close','NeedsTurn','Compact')
    RuneButtonFaces = @('TRuneButtonIconPosition','TRuneButtonFace','TRuneButtonFacePatch','TRuneButtonFacePatches','RuneButtonFaceMaxPatchBytes','None','Make','WithDisabledIcon','ValidateCaption','ToJson','Present','SetFace','SetFaceAndText','RuneButtonFacesPatchJson')
    RuneTableCellPresentation = @('TRuneTableCellAsset','TRuneTableCellAssets','TRuneTableCellRowHeight','TRuneTableCellRowHeights','TRuneTableCellVisualMode','TRuneTableCellHintRegion','TRuneTableCellColorRole','TRuneTableCellColorScope','TRuneTableCellDecoration','TRuneTableCellDecorations','TRuneTableCellPresentation','Make','Text','Blank','IconOnly','IconText','WithAccessibleName','WithHint','WithIconAction','WithCenteredHint','WithLeadingBand','WithColors','None','ValidateFor','ToJson','Present','Assets','RowHeights','Cells','ReadRuneTableCellPresentation')
    RuneVclPopupRegion = @('ERunePopupRegionError','TRuneVclPopupExtent','TRuneVclPopupRegion','ReadExtent','IsCurrent','Apply','Conceal','ObserveOutsideDown','Installed','PopupOpen')
    RuneVclRibbonOverlay = @('TRuneVclRibbonOverlay','RuneRibbonOverlayTree','InputAllowed','BeginLayoutChange','SyncLayout','ObserveMessage','NotifyDeactivate','CallbackActive','Surface','Controller','Failed','Failure','OnFallback','OnFrameSettled','TryGetAppliedPopupWitness','TryGetAppliedMaskWitness','CaptureSourceInputAuthority','SourceInputAuthorityCurrent','OnSourceWorkSettled','RequestSourceNativeSettled')
    RuneManagedMenus = @('TRuneManagedMenuKind','TRuneManagedMenuCloseReason','TRuneManagedMenuProfile','TRuneManagedCheckedRow','TRuneManagedMenuDeclaration','TRuneManagedMenuOffer','TRuneManagedMenuReply','TRuneManagedMenuProvider','TRuneMenuDrainResult','TRuneManagedMenus','HasNativeWitness','AcceptOffer','Deliver','RegisterAt','Wake','DrainOne','Retire','Mount','Provider','Active','PresentationCheck','OnWake','DecodeRuneManagedMenuOffer','EncodeRuneManagedMenuDeclarations','RootSwitchSourceExecution','RootSwitchDelta','RootSwitchExpected')
    RuneVclManagedMenus = @('TRuneVclManagedMenuBinding','BindRuneVclManagedMenus','Menus')
    RuneVclRibbonSources = @('TRuneVclRibbonSourceBinding','BindRuneVclRibbonSources','Sources')
    RuneRibbonSources = @(
        'TRuneRibbonSourceDateOffer','TRuneRibbonSourceDateReadback','TRuneRibbonSourceDateReadbacks',
        'TRuneRibbonSourceOutcome','TRuneRibbonSourceProvider','DateEligible','DeliverDate',
        'TRuneRibbonSourceSearchOffer','TRuneRibbonSourceSearchReadback','TRuneRibbonSourceSearchLocal','TRuneRibbonSearchSourceProvider',
        'TRuneRibbonSearchAck','Observe','Unknown','RetireDraft','Complete','Commit','Acknowledged','Observation','SeenSequence',
        'SearchEligible','DeliverSearch','SearchLocal','RegisterSearchAt','UnregisterSearch','CaptureSearchLocal',
        'RuneRibbonSearchLocalMatches','RuneRibbonSearchLocalDecode','SearchDraftAcknowledged','RetireSearchDraftAcknowledgments',
        'ERuneRibbonSourceViewError','ERuneRibbonSourceOutcomeError','ERuneRibbonSourceFinishError',
        'TRuneRibbonSourceBlocked','TRuneRibbonSourceCapture','TRuneRibbonSourceCurrent','TRuneRibbonSourceDrain',
        'TRuneRibbonSources','RegisterDateAt','UnregisterDate','AttachTransport','DetachTransport',
        'RetireTransportAuthority','CaptureOffer','Wake','DeclinePending','DrainOne','Retire','Mount','Provider','Active','HasFinishDebt'
    )
    RuneApplication = @('TRuneApplication','NewDocument','Run','Count','Documents[Index]')
    RuneHostController = @('TRuneHostEvent','TRuneRouteKey','TRuneRouteKeys','TRuneNodeVisibility','TRuneNodeVisibilities','TRuneProjectionDecision','TRuneProjectionEventHandler','TRuneHostEventHandler','TRuneOrdinaryEventHandler','TRuneRichEventHandler','TRuneHostCloseQuery','TRuneHostRibbonHandlerKind','TRuneHostLease','TRuneHostController','LoadTree','LoadProjectedTree','LoadClaimedTree','RefreshProjection','ReadEditJson','PatchEditJson','ReadTableJson','PatchTableJson','ReadTableCellJson','IsCurrentOwnerCellEvent','PatchTableCellJson','ClaimTableCellRaw','ReplyTableCellRaw','HasOwnerCellMode','SetImagePng','ClearImage','PatchButtonFaces','PatchButtonFacesAt','SetButtonFace','PatchListItemsJson','PatchInputJson','SetVisibilityBatch','Close','SetRibbonHandler','SetRibbonProvider','RefreshRibbon','Ribbon','ManagedMenus','DeferManagedMenuWake','RibbonSources','DeferRibbonSourceWake','RibbonSourceClaimBlocked','RibbonSourceNewBusinessBlocked','SourceDeliverySettled','ManagedDeliverySettled','BeginOwnerCellSourceTurn','EndOwnerCellSourceTurn','RegisterHandler','Unregister','BeginAttach','EndAttach','DeferErrorSignal','SetDeferredErrorSignal','CheckCallbackError','SetDetachHandler','RunStandalone','RenderHeadlessPng',
        'RegisterIntegratedDetailTreeTransport','UnregisterIntegratedDetailTreeTransport','IntegratedDetailTreeTransportCurrent','IntegratedDetailTreeLocalDebt','BeginIntegratedDetailTreeCapture','AbandonIntegratedDetailTreeCapture','PeekIntegratedDetailTreeIgnored','BeginIntegratedDetailTreeIgnored','IntegratedDetailTreeRead','IntegratedDetailTreeStatus','EndIntegratedDetailTreeTerminal',
        'RegisterIntegratedDetailTreeV2Transport','UnregisterIntegratedDetailTreeV2Transport','IntegratedDetailTreeV2TransportCurrent','BeginIntegratedDetailTreeV2LoadCapture','PeekIntegratedDetailTreeV2IgnoredLoad','BeginIntegratedDetailTreeV2IgnoredLoad','IntegratedDetailTreeV2FamilyState','IntegratedDetailTreeV2ReadChild','IntegratedDetailTreeV2ReadStatus','EndIntegratedDetailTreeV2ReadTerminal','BeginIntegratedDetailTreeV2LeafCapture','BeginIntegratedDetailTreeV2IgnoredLeaf','PeekIntegratedDetailTreeV2IgnoredLeaf','IntegratedDetailTreeV2LeafState','IntegratedDetailTreeV2LeafChild','IntegratedDetailTreeV2LeafStatus','IntegratedDetailTreeV2StableMount','IntegratedDetailTreeV2CollapsedMount','EndIntegratedDetailTreeV2LeafTerminal'
    )
    RuneControllerQueue = @('IRuneQueuedDelivery','SignalHandler','Cancel','CreateRuneQueuedDelivery')
    RuneControllerBinding = @('TRuneBindingError','TRuneControllerBinding','CreateBinding','Close','WatchErrors','Active')
    RuneControllerVcl = @('TRuneVclBinding','BindRuneVcl')
    RuneControllerFmx = @('TRuneFmxBinding','BindRuneFmx')
    VclToRuneJson = @('TVclRuneProjection','CreateProjection','DispatchRuneEvent','DispatchHostEvent','ToJson','FindWireId','SourceInfo','DiagnosticCount','Diagnostics[Index]','SerializeVclFormToRuneJson','PrepareVclProjectionLayout','LoadVclForm')
    RuneProjection = @('TRuneProjectionAlign','TRuneProjectionMode','TRuneProjectionSyncMode','TRuneProjectionRect','TRuneProjectionGeometry','CopyGeometry','ValidateRefreshShape','TRuneProjectionAnchor','TRuneProjectionAnchors','TRuneProjectionInsets','EnableResponsiveLayout','SetNodeLayout','SetPadding','SetMargins','RuneProjectionDockAnchors','RuneProjectionInsets','TRuneProjectionKind','TRuneProjectionDiagnostic','TRuneProjectionSource','TRuneProjectionDocument','RuneProjectionId','AddNode','AddFamilyNode','TRuneProjectionFamilyValue','TRuneProjectionFamilyValues','CopyFamilyValues','FamilyIndex','FamilyValue','SetSource','FindWireId','SourceInfo','SetCaption','SetButton','TRuneProjectionButtonFace','FromFace','SameAs','Encoded','SetEdit','SetChecked','Reject','ToJson','DiagnosticCount','Diagnostics[Index]')
    RuneEmbedded = @('TRuneEmbedFrameResult','TRuneEmbeddedSession','Close','Unbind','Frame','CommitText','IMEPreedit','NativePointerEvent','RuneEmbedWin32','RuneEmbedXlib','EnablePopupGeometry','ReadPopupGeometry','DismissPopup','TRunePopupDismissCause','DismissPopupObserved','TRuneAppliedRibbonMask','RuneRibbonMaskRequest','RuneRibbonMaskFresh','TRuneNativeKeyFamily','NativePairedKeyEvent')
    RuneEmbeddedWin = @('TRuneEmbeddedWinError','TRuneEmbeddedWin','StrictOwnerCellInput','Bind','Unbind','Close','RequestFrame','RetireInput','ForwardDialogKey','DrawnFrames','HasDrawnCurrentSurface','CallbackActive','OnFrameReady','RequestSourceNativeSettled','LocalizePlainTextKeys')
    RuneEmbeddedVcl = @('TRuneVclHost','StrictOwnerCellInput','AttachHost','DetachHost','Close','RecreateSurface','RequestFrame','OnSurfaceError','AttachmentSerial','DrawnFrames','HasDrawnCurrentSurface','CallbackActive','OnFrameReady','LocalizesPlainTextKeys')
    RuneEmbeddedFmx = @('TRuneFmxHost','AttachHost','DetachHost','RequestFrame','OnHostError','ConfigureRuneFmxHostCanvas','AttachmentSerial','DrawnFrames','HasDrawnCurrentSurface')
    RuneTheme = @('TRuneThemeMode', 'TRuneEffectiveTheme', 'TRuneThemeSource', 'TRuneThemeState', 'SetRuneTheme', 'GetRuneTheme')
    RuneRibbonFmx = @('TRuneRibbonLayout', 'ConfigureRuneRibbon', 'IsRuneRibbonLayout', 'ValidateRuneRibbonLeaf')
    RuneRibbon = @(
        'TRuneRibbonItem', 'TRuneRibbonItems', 'TRuneRibbonIds', 'TRuneRibbonCallbacks', 'TRuneRibbonControl',
        'TRuneRibbonIconKind', 'TRuneRibbonIcon', 'RuneRibbonIconJson','TRuneRibbonSize', 'Font', 'Svg', 'ButtonSize',
        'TRuneRibbonControls', 'TRuneRibbonSnapshot', 'TRuneRibbonEventPhase', 'TRuneRibbonEvent', 'TRuneRibbonField', 'TRuneRibbonFields',
        'TRuneRibbonSearchValueKind','TRuneRibbonSearchValue','TRuneRibbonSearchTrigger','TRuneRibbonSearchLocalKind',
        'TRuneRibbonSearchState','TRuneRibbonSearchDelta','ReadSearch','Make','Validate',
        'TRuneRibbonVersion','TRuneRibbonEditorKind','SetEditorText','SetEditorWidth','SetMaxLength','SetComboEditable','SetFontFamily','SetSpinRange','UpdateAt','ReadDate','SetDateValue','RuneRibbonVersionedModelPatch',
        'TRuneRibbonColor','TRuneRibbonOptionalColor','TRuneRibbonCollectionEntry','TRuneRibbonCollectionDelta','TRuneRibbonQat','TRuneRibbonBackstage','TRuneRibbonModelDelta',
        'TRuneRibbonUtilityItem','TRuneRibbonUtilityItems','TRuneRibbonUtilities','TryUtilityTarget','SetUtilitiesVisible',
        'ApplyModelAt','UpdateCollection','SetNoColor','SetQuickAccessPinned','NavigateBackstage','SetContextVisible','TryControl','Png',
        'TRuneRibbonDelta', 'TRuneRibbonAction', 'TRuneRibbonProvider', 'TRuneRibbon', 'PrepareStandalone',
        'LoadXml', 'ReadState', 'ReadControl', 'ApplyJson', 'SetActiveTab', 'SetLabel', 'SetEnabled', 'SetVisible',
        'SetLargeLabelLayout','SetTogglePresentation','TRuneRibbonLargeLabelLayout','TRuneRibbonTogglePresentation','SetPressed', 'SelectItem', 'SetItems', 'SetValue', 'SetSliderRange', 'SetProgressRange', 'SetIndeterminate', 'SetZoomButtons', 'SetHref', 'SetTooltip', 'SetFontIcon', 'SetSvgIcon', 'ClearIcon', 'SetSize', 'Update', 'Refresh', 'HandleEvent', 'OnAction', 'OnPreview', 'OnChange', 'OnResolve'
    )
    RuneRibbonDates = @(
        'TRuneRibbonDateState','TRuneRibbonDateField','TRuneRibbonDateFields','TRuneRibbonDateDelta',
        'TRuneRibbonDateIntent','TRuneRibbonDateChange','Validate','SetValue',
        'RuneRibbonDateDeltaJson','RuneRibbonCivilDate','ReadRuneRibbonDateCommit','ReadRuneRibbonDateProposal'
    )
    RuneMfcRibbonImport = @('TMfcRibbonResult','EMfcRibbonError','ConvertMfcRibbonBytes','ConvertMfcRibbonText','ConvertMfcRibbonStream')
    RuneMfcRibbonAssets = @('TMfcRibbonAssetUse','TMfcRibbonAssetRequest','TMfcRibbonAsset','TMfcRibbonAssets','TMfcRibbonAssetResolver','TMfcRibbonAssetBudget','MfcResourceKeyValid','MfcTileKeyValid','MfcPngHex')
    RuneMfcRibbonFiles = @('ConvertMfcRibbonFile')
    RuneIdentity = @('RuneIdKey','RuneControlKey')
    RuneErrors = @(
        'ERuneError', 'ERuneBridgeError', 'ERuneRibbonError', 'ERuneControlStaleError', 'ERuneAnimationError', 'ERuneBridgeInputError', 'ERuneBridgeIOError',
        'ERuneBridgeBufferError', 'ERuneWindowError', 'ERuneProtocolError', 'EBridgeLoadError', 'ErrorCode',
        'ERuneSerializationError', 'ERuneDispatchError', 'CreateStatus', 'Operation',
        'Status', 'CreateEvent', 'CreateCause', 'ControlName', 'EventKind', 'CauseClass',
        'CauseMessage', 'HasBridgeStatus', 'BridgeStatus', 'BridgeOperation'
    )
    RuneWireUtf8 = @('WireEncode')
    RuneControls = @(
        'TRuneControlKind','TRuneBadgeTone','TRuneControlOrientation','TRuneDrawerEdge','TRuneCivilKind','TRuneCivil',
        'Empty','Date','Time','DateTime','Parse','TRuneControlChoice','TRuneControlSection','TRuneControlChoices','TRuneControlSections',
        'TRuneControlField','TRuneControlFields','TRuneControlSpec','TRuneControlVersion','TRuneControlState',
        'TRuneControlAction','TRuneControlReason','TRuneControlEvent','TRuneControl','Make',
        'Link','Badge','Divider','Card','Accordion','Segmented','Spinner','Loader','Skeleton','ProgressCircle','DateRange',
        'HoverCard','Drawer','Sheet','ToWidgetJson','ToNodeJson','ReadState','ApplyAt','IsEvent','DecodeEvent',
        'RuneControlKindName','RuneControlActionName','RuneControlReasonName'
    )
    RuneRichControls = @(
        'TRuneRichStrings','TRuneChartValues','TRuneChartCategories','TRuneChartSeriesList',
        'TRuneGraphPorts','TRuneGraphNodes','TRuneGraphEdges','TRuneGraphMoves',
        'TRuneRichKind','TRuneChartKind','TRuneChartCategory','TRuneChartSeries','TRuneCodeSelection','TRuneGraphNode','TRuneGraphPort',
        'TRuneGraphEdge','TRuneGraphMove','TRuneMediaTransport','TRuneMediaStatus','TRuneMediaSource','TRuneRichField','TRuneRichFields',
        'TRuneRichSpec','TRuneRichState','TRuneRichAction','TRuneRichEvent','TRuneRichControl','Chart','CodeEditor','Markdown',
        'Media','NodeGraph','Mp4Bytes','Mp4Stream','ReadState','ApplyAt','TryDecodeEvent','ToWidgetJson','ToNodeJson',
        'RuneRichKindName','RuneRichActionName','RuneMediaStatusName','RuneMediaTransportName'
    )
    RuneControlsFmx = @(
        'ConfigureRuneRichControl','ConfigureRuneCodeMemo','ConfigureRuneMarkdownMemo',
        'TRuneWidgetLayout','ConfigureRuneControl','ConfigureRuneLink','ConfigureRuneBadge','ConfigureRuneProgressCircle',
        'ConfigureRuneTimeEdit','ConfigureRuneActivityIndicator','IsConfiguredRuneControl','RuneWidgetIsLeaf','TryWriteRuneControl'
    )
    RuneInputs = @(
        'TRuneRangeLayout', 'TRuneRadioLayout', 'TRuneSearchComboBox',
        'ConfigureRuneRadio', 'ConfigureRuneRange', 'ConfigureRuneSearch',
        'RuneIsInputLeaf', 'AddRuneInput', 'SetRuneInputNumber', 'SetRuneInputRange',
        'SetRuneInputChecked', 'SetRuneInputChoice', 'SetRuneInputDate', 'SetRuneInputColor'
    )
    RuneDataNavigation = @(
        'TRuneSplitDirection', 'TRuneSplitPane', 'TRuneDisclosure', 'RuneDataOwnsItems',
        'TryWriteRuneDataControl', 'ConfigureRuneTabStrip', 'ConfigureRuneSplitPane',
        'ConfigureRuneDisclosure', 'SetRuneActiveTab', 'SelectRuneDataItem',
        'SetRuneTreeExpanded', 'SortRuneGrid', 'SetRuneColumnWidth', 'SetRuneSplitRatio',
        'SetRuneDisclosureOpen'
    )
    RuneOverlayControls = @(
        'TRuneOverlayKind', 'TRuneOverlayAction', 'Make', 'ConfigureRuneOverlay',
        'AddRuneOverlayDescriptor'
    )
    RuneEventGraphics = @('ConfigureRuneEventGraphics', 'ExportRuneEventGraphics')
    FmxToRuneJson = @('SerializeFormToRuneJson', 'FindRuneControl', 'FindRuneListItemIndex')
    RuneEventDispatch = @(
        'TRuneEventProc', 'TRuneDispatcher', 'Create', 'Destroy', 'RegisterHandler',
        'Dispatch', 'CheckCallbackError', 'RuneEventTrampoline'
    )
}
function Read-Dcc64Xml([IO.FileInfo] $File) {
    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $xml = [System.Xml.XmlDocument]::new()
    $xml.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create($File.FullName, $settings)
    try { $xml.Load($reader) } finally { $reader.Dispose() }
    return ,$xml
}

$files = @()
$coverage = 0
foreach ($unit in $required.Keys) {
    $file = Get-Item -LiteralPath (Join-Path $raw "$unit.xml")
    if ($file.LastWriteTimeUtc -lt $started.AddSeconds(-1)) {
        throw "$unit.xml was not regenerated."
    }
    $xml = Read-Dcc64Xml $file
    if ($xml.DocumentElement.LocalName -ne 'namespace' -or
        $xml.DocumentElement.GetAttribute('name') -ne $unit -or
        $xml.DocumentElement.GetAttribute('platform') -ne 'Win64') {
        throw "Unexpected DCC64 XML header in $unit.xml."
    }

    # DCC64 emits pointer aliases as signature-only nodes, even if the
    # Pascal alias carries comments. Its lifetime rules are in create/destroy.
    if ($unit -eq 'RuneBridge' -and
        $null -eq $xml.SelectSingleNode("/namespace/pointer[@name='PRuneHost']")) {
        throw 'DCC64 XML is missing the opaque PRuneHost type.'
    }
    foreach ($symbol in $required[$unit]) {
        # DCC64 omits devnotes for dynamic-array aliases, even with source summaries.
        # Check both the actual exported array type and the corresponding source XML-doc.
        if (($unit -eq 'RuneRibbon' -and $symbol -in @('TRuneRibbonItems','TRuneRibbonIds','TRuneRibbonControls','TRuneRibbonUtilityItems')) -or
            ($unit -eq 'RuneHostController' -and $symbol -in @('TRuneRouteKeys','TRuneNodeVisibilities')) -or
            ($unit -eq 'RuneProjection' -and $symbol -in @('TRuneProjectionGeometry','TRuneProjectionFamilyValues')) -or
            ($unit -eq 'RuneProjectionSync' -and $symbol -eq 'TRuneProjectionFamilyWitnesses') -or
            ($unit -eq 'RuneButtonFaces' -and $symbol -eq 'TRuneButtonFacePatches') -or
            ($unit -eq 'RuneTableCellPresentation' -and $symbol -in @('TRuneTableCellAssets','TRuneTableCellRowHeights','TRuneTableCellDecorations')) -or
            ($unit -eq 'RuneRibbonSources' -and $symbol -eq 'TRuneRibbonSourceDateReadbacks') -or
            ($unit -eq 'RuneViewModel' -and $symbol -eq 'TRuneChoiceItems') -or
            ($unit -eq 'RuneControls' -and $symbol -in @('TRuneControlChoices','TRuneControlSections')) -or
            ($unit -eq 'RuneRichControls' -and $symbol -in @('TRuneRichStrings','TRuneChartValues','TRuneChartCategories','TRuneChartSeriesList','TRuneGraphPorts','TRuneGraphNodes','TRuneGraphEdges','TRuneGraphMoves')) -or
            ($unit -eq 'RuneTableHeaderModel' -and $symbol -in @('TRuneHeaderKeys','TRuneHeaderScalars','TRuneHeaderColumns','TRuneHeaderSortTerms','TRuneHeaderCriteria','TRuneHeaderPresets','TRuneHeaderChoices')) -or
            ($unit -eq 'RuneTreeModel' -and $symbol -in @('TRuneTreeNodes','TRuneTreePageReceipts')) -or
            ($unit -eq 'RuneTreePages' -and $symbol -eq 'TRuneTreePageRetirements') -or
            ($unit -eq 'RuneMfcRibbonAssets' -and $symbol -eq 'TMfcRibbonAssets')) {
            $declFile = if ($symbol -eq 'TRuneRibbonUtilityItems') { 'RuneRibbon.SurfaceTypes.inc' } else { $unit+'.pas' }
            $pas = [IO.File]::ReadAllText((Join-Path $delphi $declFile))
            $pattern = '(?m)^\s*/// <summary>[^<]+</summary>\r?\n\s*'+[regex]::Escape($symbol)+'\s*=\s*array of '
            if ($null -eq $xml.SelectSingleNode("/namespace/array[@name='$symbol']") -or $pas -notmatch $pattern) {
                throw "Missing documented array alias $unit.$symbol."
            }
            $coverage += 1
            continue
        }
        $summary = $xml.SelectSingleNode("//*[@name='$symbol']/devnotes/summary")
        if ($null -eq $summary -or [string]::IsNullOrWhiteSpace($summary.InnerText)) {
            throw "Missing XML summary for $unit.$symbol."
        }
        $coverage += 1
    }
    $files += $file
}

# Validate each actually declared type, routine/overload and property separately.
# Preserved named checks above additionally guard against removing known symbols.
$reported = & python -B (Join-Path $root 'ci/verify_delphi_xmldoc.py') --xml-dir $raw --source $delphi --units @($required.Keys)
if ($LASTEXITCODE -ne 0) { throw "Delphi XMLDoc declaration audit failed: $reported" }
$details = $reported | ConvertFrom-Json

# Do not overwrite a previously valid local result with a mixed-source build.
    $sourceAfter = Get-RuneDocSources
    $docContractAfter = Get-RuneDocContract
    if (($docContractBefore|ConvertTo-Json -Depth 4 -Compress) -cne ($docContractAfter|ConvertTo-Json -Depth 4 -Compress)) {
        throw 'The SDK semantic contract or generated inputs changed while DCC XML was compiling.'
    }
    if (($sourceBefore|ConvertTo-Json -Compress) -cne ($sourceAfter|ConvertTo-Json -Compress)) {
        throw 'Public Pascal inputs changed while DCC XML was compiling.'
    }
[void] [IO.Directory]::CreateDirectory($output)

# an incremental update may still have the generated XML for the former unit.
# Remove that one known output only, not a similarly named user file or link.
$retiredPath = Join-Path $output 'RuneWindowBridge.xml'
if (Test-Path -LiteralPath $retiredPath) {
    $retired = Get-Item -LiteralPath $retiredPath
    if ($retired.PSIsContainer -or ($retired.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Will not remove a non-file or link at $retiredPath."
    }
    $legacy = Read-Dcc64Xml $retired
    if ($null -eq $legacy.DocumentElement -or
        $legacy.DocumentElement.LocalName -ne 'namespace' -or
        $legacy.DocumentElement.GetAttribute('name') -ne 'RuneWindowBridge' -or
        $legacy.DocumentElement.GetAttribute('platform') -ne 'Win64') {
        throw "Will not remove an unrecognized file at $retiredPath."
    }
    Remove-Item -LiteralPath $retired.FullName
}
foreach ($file in $files) {
    $dest=Join-Path $output $file.Name
    Assert-RuneLocalXmlOutput $dest
    Copy-Item -LiteralPath $file.FullName -Destination $dest -Force
}
if ($ReceiptOut) {
    $xmlHashes = [ordered]@{}
    foreach ($file in $files) {
        $xmlHashes[$file.Name]=(Get-FileHash -LiteralPath (Join-Path $output $file.Name) -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    $inventory = [ordered]@{format=2;compiler='DCC64';platform='Win64';named_contract_checks=$coverage;coverage=$details;sdk_contract=$docContractAfter;pascal_sources=$sourceAfter;xml=$xmlHashes}
    $r=if ([IO.Path]::IsPathRooted($ReceiptOut)) {[IO.Path]::GetFullPath($ReceiptOut)} else {[IO.Path]::GetFullPath((Join-Path $root $ReceiptOut))}
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $r))
    [IO.File]::WriteAllText($r, ($inventory|ConvertTo-Json -Depth 4)+"`n", [Text.UTF8Encoding]::new($false))
}
} finally {
    if (Test-Path -LiteralPath $scratch) { Remove-RuneBuildStage $root $scratch }
}
Write-Output "Validated $($details.compiled_declaration_summaries) compiled summaries, $($details.source_checked_aliases) aliases, $($details.fpc_only_source_summaries) FPC-only source summaries, and $coverage named API checks."
Write-Output "Delphi XML documentation: $output"
