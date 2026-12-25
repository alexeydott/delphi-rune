# Owner editor: typed source-owned field cohort

Separate the view from the owner that knows how a draft affects dependent
fields. A `TRuneOwnerEditorGroup` holds precisely two fields in this version:
draft, raw value, committed value, display, validation and UTF-16 selection
for the editable field. Model revision and occurrence are exact identities.
The optional actual `Presented` record is a separate focused retained
observation, not a synonym for desired model text.

See [the complete portable model example](../examples/pascal/RuneOwnerDataModelExample/README.md).
Load a normal view, call `OwnerEditorModel` with the current controller
generation to obtain the document epoch, then `InstallOwnerEditorAt` once
with the initial typed group (initial generation and occurrence zero).
Read back through `OwnerEditorModel`. The model API is portable on Delphi
Win64 and FPC Linux x86-64. Headless code has no actual focus, input receipt
or source action.

## Native provider (Delphi Win64 VCL)

For the supported ordinary focused editor path, derive from
`TRuneOwnerEditorProvider`, create a `TRuneVclOwnerEditorHost`, bind it with
`BindRuneVcl`, then register `TRuneVclOwnerEditorBinding.Create(Doc, Surface,
Target, Provider)`. The existing shared source dispatcher captures and
consumes the actual current native offer; it, not the application's callback,
owns publication and terminal cleanup.

Implement `EditorEligible` as an exact pure owner permission check. In
`DeliverEditor` call the original application business operation once,
return the whole authoritative cohort and choose `reoApplied`,
`reoKnownNoEffect` or `reoIndeterminate`. Equal text does not independently
prove no source effect. Do not synthesize input, manually publish or retry
after uncertain effects. Dispose the binding/provider only on the creator
thread after actual callbacks and terminal debt settle. This is a narrow
two-field ordinary-editor profile, not a general IME or Ribbon-editor parity
claim. The portable model example and VCL adapter class compile probe do
not establish actual native keyboard or application callback acceptance.
