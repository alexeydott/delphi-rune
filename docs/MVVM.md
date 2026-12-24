# Bind a Rune view to a Pascal model

Use a view model when one piece of business state drives several widgets. In the [runnable draft example](../examples/pascal/RuneMvvmExample/README.md), editing a title and ticking a review box update the status label and the Apply button. The model knows nothing about node IDs, the controller, JSON events or the active renderer.

## Choose a single owner

| What should own this screen? | Entry point | What happens to existing form events? |
| --- | --- | --- |
| An existing VCL/LCL form and its tested handlers | `LoadVclForm` / `LoadLclForm` | Supported input uses the trusted source control and its authored handler. Use explicit refresh or opt in to refresh after a handled event. |
| A view model shared between platforms | `TRuneBindings.LoadBoundTree` | The Rune view uses the model's exact property/command bindings. A DFM/LFM can supply layout, but its old `OnClick`/`OnChange` handlers are **not** attached. |
| A native control that must keep its native behaviour | [Native embedding](EMBEDDED-CONTROLS.md) | Keep the native widget and its toolkit event loop; embed Rune only where needed. |

Do not install a live projection and then install model bindings on the same tree. These operations load different generations; they are not two layers of event handlers. A model-owned screen must move its input validation, authorization and business rules into the model or keep using the legacy path.

## First model

Derive from `TRuneViewModel` (`RuneViewModel`). Declare the properties needed by the view as `published`. Use `UnicodeString` or `Boolean` for scalar state and a model-owned `TRuneChoiceList` for a stock list. A read-only getter is enough for a computed caption or button guard. The following excerpt is from the [complete program](../examples/pascal/RuneMvvmExample/RuneMvvmExample.dpr):

```pascal
procedure TDraft.SetTitleText(const Value: UnicodeString);
begin
  SetField(FTitleText, Value, 'TitleText');
end;

constructor TDraft.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FReviewers := CreateChoices('Reviewers');
  FReviewers.Replace([RuneChoice('north', 'Alex'), RuneChoice('south', 'Alex')], 'south');
  DependsOn('ReviewerStatus', ['Reviewers']);
  DependsOn('CanApply', ['TitleText', 'Reviewed', 'AppliedTitle', 'AppliedReviewerKey', 'Reviewers']);
  DependsOn('StatusText', ['TitleText', 'Reviewed', 'AppliedTitle', 'AppliedReviewerKey', 'Reviewers']);
end;

function TDraft.GetCanApply: Boolean;
begin
  Result := FReviewed and (Trim(FTitleText) <> '') and (Reviewers.SelectedKey <> '') and
    ((FTitleText <> FAppliedTitle) or (Reviewers.SelectedKey <> FAppliedReviewerKey));
end;
```

`SetField` compares the old value before publishing a change. If existing code changes a value without a notifying setter, call `Changed('PropertyName')` after it finishes. A field write by itself is invisible: Pascal RTTI can discover metadata, not observe arbitrary memory writes. Declare dependencies in the constructor, before the first subscription. A binding load subscribes during preflight, so even a later native rejection can seal the dependency graph. Declare it once, before attempting to bind. The dependency list is explicit and acyclic; the getter computes the value. A display getter should be pure and cheap. For several related assignments:

```pascal
Draft.BeginUpdate;
try
  Draft.TitleText := 'Proposal';
  Draft.Reviewed := True;
finally
  Draft.EndUpdate;
end;
```

At the outermost `EndUpdate`, the changed names and their dependents are delivered once, dependency first. This is a **notification batch**, not a native render transaction or rollback of model assignments. Do not mutate or destroy the model from a property-change observer; change state from a command, setter or application code instead. Keep all model, binding and document operations on the creating UI thread.

## Connect the screen

```pascal
B := TRuneBindings.Create(nil);
try
  B.EditText('TitleEdit', 'TitleText');
  B.Checked('ReviewedCheck', 'Reviewed');
  B.Caption('Status', 'StatusText');
  B.Command('Apply', Draft.ApplyDraft, 'CanApply');
  B.LoadBoundTree(Doc, Draft, Tree);
finally
  B.Free;
end;
```

The left name is a **case-sensitive Rune node ID**, not a caption, a Pascal component pointer or an expression. The right name is a flat, readable, published property on `Draft`. Pascal RTTI looks up ASCII property identifiers case-insensitively (`TitleText` and `titletext` are the same property); the Rune IDs `Order/TitleEdit` and `order/titleedit` are different. The VM owns the initial value even when the serialized layout contains different text or a different checkbox value. The command is a typed `TNotifyEvent` method; `CanApply` is a readable Boolean computed property. The command never needs to parse a bridge payload.

| Binding | Model property | Direction |
| --- | --- | --- |
| `Caption` | `UnicodeString` | Model to caption on a label, button or checkbox. |
| `EditText` | `UnicodeString` | Plain single-line, non-password edit. Model to edit and accepted user edit back to the setter. |
| `Checked` | `Boolean` | Model to a two-state checkbox and accepted user toggle back to the setter. |
| `ListChoice` | Read-only `TRuneChoiceList` property | Stock list options and selection from the model; an accepted user selection returns its stable key, not its index or caption. |
| `ComboChoice` | Read-only `TRuneChoiceList` property | Searchable Rune combo options and selection; accepts stable keys, not free-form text. |
| `Enabled` / `Visible` | `Boolean` | Model to view. |
| `Command` | Typed method, optional Boolean guard | Button press to command; the guard controls availability and is checked on dispatch. |

`EditText`, `Checked`, `ListChoice` and `ComboChoice` default to `rbTwoWay`. Pass `rbOneWay` as the third argument for a model-authoritative value: an attempted change is restored, not written to the view model. To prevent interaction rather than restore it, also disable the control. For a Delphi/FPC object with an assigned published **`TNotifyEvent` property**, `NotifyCommand('Apply', 'OnApply', 'CanApply')` is the restricted RTTI alternative; the assigned receiver must be the model itself. The command sender is the model. Unknown method names, incompatible signatures and handlers targeting unrelated objects are not dynamic actions.

A read-only property is unsuitable for a two-way edit/check binding. Bind an allowed kind, not an unrelated node that happens to expose a value. Do not bind both `Enabled` and a command guard to the same enabled facet. Use one writer per facet, including application code: avoid manual `Doc.SetText`/`SetChecked` calls on facets controlled by a model.

## Bind choices by key, not by their caption

In the draft editor two reviewers are initially named **Alex**. Their stable keys are `north` and `south`. The view model, not the currently visible row number, identifies the reviewer. The constructor creates one list for a read-only published property:

```pascal
// TDraft.private:   FReviewers: TRuneChoiceList;
// TDraft.published: property Reviewers: TRuneChoiceList read FReviewers;
FReviewers := CreateChoices('Reviewers');
FReviewers.Replace([RuneChoice('north', 'Alex'), RuneChoice('south', 'Alex')], 'south');
DependsOn('ReviewerStatus', ['Reviewers']);
// In the binding recipe:
B.ListChoice('ReviewersList', 'Reviewers');
B.ComboChoice('ReviewersCombo', 'Reviewers');
```

`ListChoice` targets a Rune `list`. `ComboChoice` targets a Rune `input` node whose `input.type` is `combo`, for example `{"name":"ReviewersCombo","kind":"input","input":{"type":"combo","options":[],"selected":null}}`. Both default to `rbTwoWay`; they may bind the same collection. This is a searchable choice control, not an editable text combo or a Ribbon combo. It does not project a native VCL/LCL list box or combo box automatically. Accepting a user choice changes `SelectedKey` and notifies `Reviewers`; a derived caption can depend on that property. A second view can bind the same collection; pass `rbOneWay` if user input there should restore the model's selection rather than change it. The model owns the list. Do not replace its object or free it yourself. `Snapshot` returns a copy of the option records.

- `Replace(Items)` replaces the current options and preserves the selected **key** when still present. Renaming a row or moving it to another index does not change its identity. If the selected key is removed, selection clears. To select a different row as part of the same change, use `Replace(Items, NewKey)`.
- `SelectedKey := ''` clears selection without deleting options. `Replace([])` clears both. Repopulating the list does not select the first row. An unknown nonempty key or duplicate key is an error, not a fallback to a caption; captions may be identical. Keep keys stable and do not recycle the same key for another business object. Keys are exact Unicode strings, nonblank and at most 1,024 UTF-16 code units. A collection accepts at most 65,536 items and a conservative 16 MiB encoded snapshot budget. Invalid keys, unknown selections, duplicate keys or over-budget replacements fail before publishing the replacement. Use well-formed Unicode for captions and details too.
- A user cannot select a disabled row. Model code may intentionally retain or set such a valid key. An optional protected `AcceptChoice` override can veto a user request or normalize it to another valid key; do not mutate the model inside validation. For business permissions, recheck the state in the command.
- A native selection is checked against the *current* row identity and eligibility. There is no historical list event token for an old view of an otherwise identical row, and no row-by-row virtualization claim. The searchable combo has a different native contract: at most 4,096 options, keys at most 512 UTF-8 bytes, captions at most 4,096 UTF-8 bytes; the optional list detail does not render in the combo. A model collection can be larger than that. Validate destination-specific limits before changing a shared model in application code: a model assignment that exceeds the combo limit can succeed in the model and fail during its view notification. The invalid native replacement is not published. The binding reports the failed observer notification, retains the last valid combo snapshot and can restore that view if subsequent input still targets the failed model state. Repair the collection to a destination-valid snapshot and notify it again rather than assuming a rollback of the model. A genuine options or selection change closes the old native popup and invalidates its pending interaction token. An identical quiet full snapshot preserves the popup. Update the model to change options or selection; don't call the low-level input patch on bound facets.

Try **Rename / reorder** while `south` is selected: the highlighted row moves and its caption changes, but the status still says `south`. Click **Clear list**, then **Rename / reorder** to refill: the label still says no selection until you pick a reviewer.

## Migrate an existing form

**Keep the handlers:** for a compiled, trusted blueprint, use the [projection guide](PROJECTION.md). In opt-in sync mode the SDK refreshes the supported source properties after an accepted authored event. For unrelated changes such as a timer, explicitly refresh the document after the source mutation. This does not mirror every published native property or guarantee an update after a rejected event.

**Move the handlers to a model:** assume the trusted, compiled DFM/LFM contains a plain edit named `TitleEdit` and a button named `Apply`. The model exposes published `TitleText: UnicodeString` and `CanApply: Boolean`. This helper reuses the layout; it does not attach the form's handlers. It can be added to an already initialized VCL/LCL application:

```pascal
uses
  {$IFDEF FPC}Classes, Forms, LclToRuneJson,{$ELSE}
  System.Classes, Vcl.Forms, VclToRuneJson,{$ENDIF}
  RuneHostController, RuneViewModel, RuneBindings;

procedure BindOrderLayout(Doc: TRuneHostController; BlueprintClass: TFormClass;
  Model: TRuneViewModel; ApplyDraft: TNotifyEvent);
var
  Blueprint: TForm;
  Json: UnicodeString;
  B: TRuneBindings;
begin
  Blueprint := BlueprintClass.Create(nil);
  try
    {$IFDEF FPC}
    Json := SerializeLclFormToRuneJson(Blueprint, 'Order');
    {$ELSE}
    Json := SerializeVclFormToRuneJson(Blueprint, 'Order');
    {$ENDIF}
  finally
    Blueprint.Free; // only the serialized layout is needed after this point
  end;
  B := TRuneBindings.Create(nil);
  try
    B.EditText('Order/TitleEdit', 'TitleText');
    B.Command('Order/Apply', ApplyDraft, 'CanApply');
    B.LoadBoundTree(Doc, Model, Json);
  finally
    B.Free;
  end;
end;

// In the existing application, with Doc and Draft kept alive:
// BindOrderLayout(Doc, TOrderForm, Draft, Draft.ApplyDraft);
```

The scope `Order` prefixes the wire IDs; it is not a model property path. Give interactive controls explicit stable component names. Names invented for unnamed nodes depend on their structural positions. Use a hidden blueprint (`Visible = False`) that is safe to construct and destroy; normal form creation/destruction code still runs.

**Layout-only is not a way around validation.** The serializer checks the same classes, supported properties, assigned events and shortcut policies as a live projection. For example, a VCL `TLabel.OnClick` is not a supported projected label interaction and can reject serialization even though the model will own the screen. Move the behavior to an actual supported action and its model command, then remove or replace the unsupported assignment in a dedicated trusted blueprint; alternatively keep the native control. Do not silently clear all handlers or disable validation. This is neither an arbitrary DFM/LFM parser nor an automatic port of native handlers.

## Errors, routes and lifetime

- Create the document and model on the UI thread. Use `TRuneApplication` to own related components, or keep them alive explicitly. The builder is a recipe: after a successful load it may be freed. A successful replacement retires the old generation; use fresh bindings for the replacement. Free UI resources only outside dispatch, after closing windows or detaching borrowed views.
- Fix an invalid ID, wrong property type, unwriteable target or conflicting claim at load time. A failed candidate must not replace the previously active document. Bound edit/toggle/press/list-selection routes are exclusive exact ID/event pairs, not wildcard interception: an existing controller handler on the same pair conflicts. An unrelated route or the controller fallback remains usable. A lost target is not an excuse to invoke another handler for an event the binding owned.
- Distinguish **before** and **after** publication. Validation or native load failure leaves the old document active. If retiring the previous receiver causes a model change and the required catch-up refresh subsequently fails, `ERuneBindingPostCommitError` means **the new document is already installed**. Fix the faulty getter/state; do not use or restore handles from the old generation.
- The diagnostic C ABI `rune_bridge_emit_test_event` injects synthetic events and bypasses native widget eligibility/state. It is neither normal application input nor an authorization check. Use real keyboard/pointer input or public controller commands such as `Press` for interaction; keep authorization in the model command, which also checks its named guard at dispatch.
- Notification can reach more than one widget. If a native patch or application setter fails, do not assume that prior changes to other widgets or model fields rolled back. A direct model notification can report `ERuneViewModelError`. Native callbacks cannot raise through the C boundary; if driving a borrowed/native view manually, check `Doc.CheckCallbackError` as described in the [controller guide](HOST-CONTROLLER.md). After fixing a model getter or observer, explicitly call `Model.Changed('PropertyName')` to retry that notification. Assigning the same field value normally does **not** notify. Do not call `Doc.RefreshProjection` on a model-owned tree, and do not repeat a business command just to repaint. There is no cross-widget atomic commit. A failed preflight preserves the live SDK document, not side effects caused by application code inside a getter or retiring component. Keep getters pure.
- Do not free or reload a document, model or owner from its own input callback. For example, have the command **request** closure from a longer-lived application coordinator. On Delphi, `TThread.ForceQueue` defers work even on the main thread (`Queue` can run inline); on LCL use `Application.QueueAsyncCall`. Queue a document key and generation, not a borrowed view/model pointer. When the callback has returned, resolve the still-live document, check its generation and that no callback or borrowed view prevents closure, then close it. Keep the receiving coordinator alive or cancel its pending callbacks before its destruction; never capture a form that is about to be freed.
- There is no polling, eval of Pascal/JavaScript strings, arbitrary method invocation, automatic nested/indexed paths, collection virtualization or implicit dependency capture. This layer does not claim a rendering-performance improvement or make unsupported widgets projectable.

## Where the SDK uses RTTI

| Path | What is inspected | What it does **not** do |
| --- | --- | --- |
| Portable view-model properties and commands | [Model](../delphi/RuneViewModel.pas) and [bindings](../delphi/RuneBindings.pas) resolve the explicitly named published property, validate its exact scalar, registered choice-list or event type and the required read/write accessor. | No form-wide event scan; no automatic notification when a field changes; no published method invocation by an arbitrary name. |
| Trusted VCL/LCL form projection | Built-in adapters map specific native classes and properties. For example, the [LCL adapter](../delphi/LclToRuneJson.pas) inspects the standard published secondary-shortcut property so an unsupported native shortcut cannot disappear silently. | Publishing a new control or property does not make its layout, event arguments, keyboard policy or paint implementation portable. |
| Existing FMX dispatcher | [TRuneDispatcher](../delphi/RuneEventDispatch.pas) can use Delphi extended RTTI as a fallback for a conventionally named, compatible method on its bound form. | This is an FMX integration option, not the portable view-model command API, and not a way to import a DFM/LFM. |
| Controller, ordinary/Ribbon events | Prefer typed, exact routes and the [controller](HOST-CONTROLLER.md) or [Ribbon API](RIBBON-UI.md). | They do not need a global application hook or a reflective mirror of the entire form. |

For an existing business object that is not a `TRuneViewModel`, keep it as a field in a small view model. Forward the supported published properties to the object, and call `Changed` after a successful object mutation. The business object need not acquire a GUI dependency.

## Design references: what is different here?

[Sigma Sciences' KnockoutOP source](https://github.com/SigmaSciences/KnockoutOP/tree/c9abaec19a79d5a033e80221f89ac2d89b440e9d) provides another Object Pascal binding implementation. The useful overlap is **one binding per aspect of a control**, initial synchronization, update-on-change, a separate availability rule, and a clear point to stop observing a removed view. The Rune SDK uses portable published RTTI and typed events; it does not depend on that project or its HTML renderer, inspect generic type names, or execute arbitrary nested methods. The Rune stock-list binding applies its options and resolves selection by stable key together, so equal captions or moved rows do not select another object. Dynamic searchable combo options use the same stable-key model with an atomic option/selection patch; general nested collections and arbitrary editable combo text remain outside the current binding contract.

The [interactive acceptance scenarios](../tests/acceptance/mvvm/RuneMvvmGui.md) in the source checkout distinguish actual keyboard, pointer and native widget events from the headless `--selftest`.

The design borrows the separation of view and observable state from Knockout's [observables](https://knockoutjs.com/documentation/observables.html), [computed dependencies](https://knockoutjs.com/documentation/computed-dependency-tracking.html) and [disposal](https://knockoutjs.com/documentation/custom-bindings-disposal.html). Unlike Knockout's JavaScript getter tracking, Pascal dependencies here are declared explicitly. Neither JavaScript nor Knockout is a runtime dependency.
