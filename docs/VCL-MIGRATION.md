# Migrate an existing VCL application to Rune

Do not start by converting every form. The SDK offers two different integration paths. The most useful path for a large existing application is often mixed: migrate a self-contained toolbar or Ribbon first, keep existing VCL editors and data-aware controls, and project only the forms with supported controls.

## 1. Choose the integration per form

| Existing form | Use | Who draws and owns input? |
| --- | --- | --- |
| Forms with DB grids, custom controls, native menus, native keyboard filters, or other VCL-specific behavior | [Embed a Rune surface](EMBEDDED-CONTROLS.md) into the existing form | VCL keeps its existing controls and `Application.Run`; Rune draws only the embedded surface. |
| A normal trusted DFM containing supported panels, labels, buttons, plain single-line edits and two-state checkboxes | [Project the form](PROJECTION.md) with `LoadVclForm` | Rune draws a separate window; the hidden blueprint owns business logic and receives supported typed actions. |
| A supported DFM whose business logic will move to a shared Pascal model | Serialize the layout with `SerializeVclFormToRuneJson` and install [model bindings](MVVM.md) | Rune owns the visible tree. The view model owns values and commands; native source handlers do not run. |
| A screen that needs richer Rune widgets, custom layout or new interactions | Build a new Rune tree with `TRuneHostController` and the [control APIs](CONTROLS-PASCAL.md) | Rune draws the entire tree; Pascal explicitly owns state and routes events. |

A projection is not VCL emulation. For a custom native leaf whose behavior fits a stock Rune label/button/edit/checkbox, the application can supply an [explicit exact-class adapter](PROJECTION.md#register-a-custom-leaf-adapter). This still does not draw native controls, bind arbitrary RTTI methods or support full native containers. Never ship a form that accepted a JSON snapshot but lost behavior the application depends on. Check diagnostics and use native embedding for unsupported controls and behavior rather than removing validation or authorization logic.

## 2. Add the SDK to a Delphi project

Build for **Win64** using a Pascal SDK and `rune_bridge.dll` from the same build. Place the DLL next to the executable or explicitly load a trusted absolute path. Add the repository's `delphi/` directory to the Delphi unit and include search paths; the reusable SDK is not located under `examples/pascal/`. If using the private SDK archive, use its own `delphi/` and `bin/win64/` directories. See [SDK quick start](PRIVATE-SDK.md) for loading, ABI verification and failure handling.

Open [RuneControllerVclExample.dproj](../examples/pascal/RuneControllerVclExample/RuneControllerVclExample.dproj) in RAD Studio, select Win64 Release, then build. Before launching an SDK-built example, set the exact bundled DLL path from the archive root in PowerShell:

```powershell
$env:RUNE_BRIDGE_LIB_PATH=(Resolve-Path .\bin\win64\rune_bridge.dll).Path
```

For IDE launch, set the same environment variable in the IDE launch environment, or copy that matching DLL beside the generated EXE. A PowerShell variable set after the IDE has started is **not** inherited by its child processes. In a source checkout, the library path is `build/win64/rune_bridge.dll`, not `bin/win64/rune_bridge.dll`. The VCL example's project places its Win64 Release EXE in `target/demo-mcp/RuneControllerVclExample/Win64/Release/` relative to the project collection root; it does not stage the DLL.

In the example source, `TRuneVclHost` is an ordinary VCL control parented to the document form; `BindRuneVcl` creates an owned binding. It demonstrates both directions: the actual VCL editor changes a Ribbon command label, and the Ribbon changes the actual VCL editor. Existing native keyboard filtering, focus, menu and application lifecycle events remain the responsibility of VCL, not the bridge.

## 3. Project a simple existing DFM

Keep the original DFM in the project, normally constructed by VCL. Its source form remains hidden. Do not feed untrusted DFM data to `LoadVclForm` or the Delphi streaming system. For example, assume `DocumentForm.pas` declares `TDocumentForm` and references its trusted compiled DFM:

```pascal
uses
  Vcl.Forms, DocumentForm, VclToRuneJson, RuneHostController;

var
  Blueprint: TDocumentForm;
  Doc: TRuneHostController;
begin
  Application.Initialize;
  Blueprint := TDocumentForm.Create(nil);
  try
    Doc := TRuneHostController.Create(nil);
    try
      LoadVclForm(Doc, Blueprint); // fixed geometry, no layout preparation
      Blueprint.Controller := Doc; // a nullable form property
      try
        Doc.RunStandalone(Blueprint.Caption, 640, 480);
      finally
        Blueprint.Controller := nil;
      end;
    finally
      Doc.Free;
    end;
  finally
    Blueprint.Free;
  end;
end.
```

This path deliberately does not call `Application.CreateForm` or `Application.Run` for the hidden source. `RunStandalone` owns the native blocking window on the current thread. The default `rpmFixed` captures the design geometry; the controls will not reflow when the Rune window resizes.

**Need resize behavior?** Fixed projection captures the current bounds. A prepared responsive form can also keep a stock single-line TEdit's default AutoSize: use its ordinary single border, no docking, and exactly one vertical anchor (top or bottom). Horizontal anchors may stretch its width. Rune reuses the height measured by VCL; editing the text or resizing the window does not remeasure a font. Docking, vertical stretching and content-sized labels still require an explicit fixed size or a native control. Add `RuneProjection` to the uses list and replace the single load above with:

```pascal
PrepareVclProjectionLayout(Blueprint);
LoadVclForm(Doc, Blueprint, '', rpmResponsive);
```

Preparation can create hidden VCL handles and run ordinary sizing callbacks. Keep the blueprint alive and unshown. A change to the measured edit's font, border, source DPI or native height makes its old event route invalid. Prepare and reload after such a change. If a form needs continuous native content measurement, keep that control native.

**Which existing commands survive?** A plain button's `OnClick`, an actual change to a two-state checkbox (its `OnClick`), a plain edit's `OnChange`, and the form's `OnCloseQuery` use the original VCL handlers. A click on a form, panel, label or edit and an authored `OnDblClick` have no equivalent projected action: the loader rejects the assigned event by name. A stock TLabel, TEdit, TButton or TCheckBox can keep OnMouseEnter and OnMouseLeave. Assign the needed handlers before loading; they receive the original control as Sender. Reload to subscribe to a new kind of boundary event. Forms and panels still reject these handlers because VCL and Rune treat entry into a child differently. Mouse activation, button, move, wheel, drag/drop and docking handlers also remain unsupported: Rune does not recreate their native coordinates, drag object or docking decision. For example, keep a filename editor with an `OnKeyPress` filter or double-click file picker on the native side; an embedded Rune Ribbon can call the same document commands.

**What about existing `TActionList` or `TActionManager` shortcuts?** Rune
does not run VCL's native keyboard shortcut dispatcher for a hidden projected
form. Both fixed and responsive projection reject a reachable registered
`TCustomAction` with a nonzero `ShortCut` or a nonzero entry in
`SecondaryShortCuts`, even when the action is disabled. Reachability follows
the form's recursively owned components and registrations inside its action
lists, not the visual control tree or whether an action's owner is outside the
form. A native action linked to an ordinary button can still run through
that button's supported click route when neither a conflicting shortcut nor an unsupported action update is present.
If a shortcut is added after publication, subsequent mapped events fail
closed while that registration exists; it does not become a Rune shortcut.

Keep action-list keyboard dispatch on a native VCL form with an embedded
Rune Ribbon, or migrate those commands explicitly into Rune-owned bindings.
Do not add an extra generic click handler as a keyboard fallback. See the
[projection contract](PROJECTION.md#which-native-input-handlers-survive-projection).

**What about action updates?** The hidden projection does not run VCL's
native action-client update loop. A mapped control's linked action with
`OnUpdate` is rejected; for a linked VCL `TCustomAction`, a handler on its
actual action list or `Application.OnActionUpdate` also blocks publication.
Diagnostics identify the mapped control and the specific property
(`Action.OnUpdate`, `Action.ActionList.OnUpdate` or
`Application.OnActionUpdate`). An initially disabled action is not exempt:
its native idle update could later reenable it.

A late update handler or relink to such an action invalidates the current
mapped routes, including edits that could drive the action's enabled rule.
Removing the unsupported dependency lets the existing valid routes resume.
Unlinked actions without conflicting registered shortcuts and ordinary
action-linked controls without update handlers are not refused merely for
using actions. Preserve the native idle update loop in a hybrid application,
or explicitly publish command enabled/caption state from the Pascal model
through the Rune controller rather than expecting hidden VCL callbacks to
update the renderer.

Inspect [RuneProjectionVcl.dpr](../examples/pascal/RuneProjectionVcl/RuneProjectionVcl.dpr) for an actual form with existing VCL handlers, expected layout and error checks. An altered control hierarchy requires a new projection; do not keep sending events to an obsolete snapshot. The application still owns the source form; free the controller before freeing the form. A native window close request consults the blueprint's existing OnCloseQuery and any controller close-query handler; either may refuse it. The source must normally remain alive until RunStandalone returns; if its destruction is observed while the adapter still exists, the orphaned window can be closed on a later request but cannot dispatch source events. Explicit controller shutdown is not a request to close the source form. Unsupported native OnClose actions require native embedding or an explicit application lifecycle action.

## 4. Explicit state updates and events

VCL callbacks are invoked on the source control for supported events; the source remains an ordinary Delphi object. In the default `psExplicit` mode, a snapshot is not a two-way data binding. For a label, a native business callback can still change its `Caption`; publish the resulting value to the visible Rune tree with `Doc.SetText('StatusLabel', Blueprint.StatusLabel.Caption)`. The example's `ModelChanged` handler shows that pattern. Likewise `SetChecked('Included', Blueprint.Included.Checked)`, `SetEnabled`, or another typed Rune control API updates the projected view when application state changes. Use stable named controls and distinct scopes for independent projections, not guessed names for newly created controls. One scope prefixes the entire document; it cannot resolve duplicate component names within the same snapshot. The helper projects the full form, not a subtree beside another native control.

An edit event already changed Rune's visible edit buffer when the Pascal handler runs. A rejected projection event is not a transactional rollback. If the source normalizes or rejects text, explicitly publish the accepted value back to Rune through your owner-thread logic. A rejection before dispatch will not invoke the source OnChange handler. For example, an existing model change notification can synchronize the text without generating another edit callback:

```pascal
procedure TDocumentForm.DraftChange(Sender: TObject);
begin
  if FUpdatingDraft then
    Exit;
  FUpdatingDraft := True;
  try
    Draft.Text := UpperCase(Draft.Text);
    if Assigned(Controller) then
      Controller.SetText('Draft', Draft.Text);
  finally
    FUpdatingDraft := False;
  end;
end;
```

Here FUpdatingDraft is a Boolean field, Controller is a nullable property backed by a form field, and the guard prevents re-entering the native OnChange handler. Connect Controller only after LoadVclForm succeeds and disconnect it before destroying the controller, as in the preceding example, so creation and destruction callbacks cannot patch an absent tree. Do not call SetFocus on the hidden blueprint: Rune owns the focus of the visible window. Use native embedding if existing handlers depend on native dialogs or native focus behavior.

Use [the controller guide](HOST-CONTROLLER.md) for typed routes and owner-thread rules. Don't free or replace the controller inside a native callback. For structural replacement, a standalone window must first close and return from RunStandalone. With an embedded view, defer until outside the callback, detach the current binding, load the replacement tree, then bind again. For ordinary dynamic UI, prebuild the tree and use SetVisible and other model updates instead of replacing its structure during a window session. Rune and VCL may have different focus/tab, validation, resize, editing and window lifecycle semantics; unsupported behavior must remain native or be explicitly implemented using the Rune APIs. Testing only accepted JSON is insufficient; test the authored handlers, user-visible state, and closure behavior.

### Avoid writing a patch for every changed control

If the form remains the authority, use `LoadVclForm(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent)` (enums from `RuneProjection`) to synchronize supported values after each handled source event. Call `Doc.RefreshProjection` explicitly after an application-initiated source update, such as a timer changing a label. Do not keep the old handler's manual patches to the same widgets when switching to automatic synchronization. The same refresh also reconciles supported visibility-driven dock reflow in `rpmResponsive`; it does not make arbitrary native geometry or lifecycle operations portable. For a low-level alternative or deliberately independent Rune state, leave the default (`psExplicit`) and use the existing explicit API.

If the goal is to **remove form-state coupling**, use [MVVM](MVVM.md) instead: extract a small business model, move validation and button behavior there, serialize the DFM's supported layout once, and bind the named controls. Layout-only serialization still validates assigned handlers, control kinds and shortcuts. If a projected label has an unsupported `OnClick`, move that action to a supported button or keep it native; do not strip all handlers. A form handler and a model command must not both own the same action. The [draft starter](../examples/pascal/RuneMvvmExample/README.md) demonstrates the resulting edit/toggle/command flow using only the portable units.

## 5. Acceptance checklist

- Build from a fresh checkout or SDK archive with no search paths into an old checkout.
- Ensure the correct DLL is loaded and the original form is not unexpectedly shown.
- For each command, verify the original handler runs once and updates the actual application model.
- Exercise malformed or rejected changes, disabled/hidden controls, focus, resizing, and closing with unsaved changes.
- Rebuild or reload the projection after moving, freeing or replacing controls; old event targets must not dispatch.
- In a mixed form, verify the original application event loop still owns the native windows and closes them safely.

For reproducible checks, use [projection acceptance](../tests/acceptance/projection/vcl/README.md), [binding acceptance](../tests/acceptance/controller/README-WIN-BINDINGS.md), and the [development guide](DEVELOPMENT.md). The complete example catalog is [examples/pascal](../examples/pascal/README.md).

## Integrated owner grid (development)

For the opt-in native owner grid development profiles (passive or explicit owner body actions, inline filters, optional calendar, flat/paged facets, width policy and separate C1/C2 detail modes), see [Integrated owner-header development guide](INTEGRATED-OWNER-HEADER-DEV.md). C2 is exclusive and defaults to denied; V2 selection is a separate owner callback, not native editing. Physical toolkit validation and application migration remain separate gates. Rebuild the Pascal client and native library against one generated semantic contract, even if the export names match.
