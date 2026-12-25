# Owner tree: passive typed outline

Use `TRuneTreeController` for an application-owned ordered outline with
stable occurrence keys (not captions or indices). Existing authored/static
layouts and VCL/LCL projection can contain the named tree node; the
application's model supplies its data through typed Pascal records.
See [the complete portable model example](../examples/pascal/RuneOwnerDataModelExample/README.md).

- `TRuneTreeSnapshot` is a complete bounded loaded hierarchy, parent before
  child. Use `TRuneTreeNode.Root` / `Child`, explicit branch state and
  `TRuneTreeSelection`. Distinct occurrences may share a caption.
- Create a controller for the exact current document/node; `Install` once,
  `ReadState` for canonical data, and `ReplaceAt` with its exact prior version.
  Treat stale, known-no-effect and uncertain outcomes separately. Do not
  silently replay an uncertain publication.
- For owner-issued page loading, use the exact source request and
  continuation recorded in the model; `BindPageWork` registers the job
  before starting it. Only an accepted binding permits source work.
  `CompletePage` accepts the exact issued receipt; detach, replacement and
  close retire prior work once. The registry calls the typed cancellation
  interface on the owner thread. Collect retirement outcomes and never
  reuse retired tokens.
- Release the controller on its owner thread before discarding the document.

The typed model and page registry are portable on Delphi Win64 and FPC
Linux x86-64. This version is passive: stock click/key/expand proposals are
not source commands. A future interactive outline must carry genuine source authority.
No implicit database query, action, cursor movement or automatic source
selection is performed by installing or reading a model.
