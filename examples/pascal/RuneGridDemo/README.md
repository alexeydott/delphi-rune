# Rune Grid Demo (Delphi Win64 / VCL)

A normal interactive window with 37 deterministic in-memory inventory rows and ten owner columns. Seven start visible. No dataset, database, external assets or test application is required. Close the window normally when finished.

## Build and launch

Open RuneGridDemo.dproj in RAD Studio 23 or newer, select **Win64 / Release**, and build. It uses the SDK units under the repository's delphi directory. The project writes to target/demo-mcp/RuneGridDemo/Win64/Release by default. The matching Win64 Rune bridge must be available through the SDK's standard runtime loader (for example, the same directory as the executable or RUNE_BRIDGE_LIB_PATH). Build the bridge and recompile the demo (including its DCUs) from the same SDK source before launching; a different semantic contract is not interchangeable even with the same raw export roster. The demo uses the existing paged/root owner path, not the separately opted-in C2 V1/V2 family or its selection callback. See the [integrated owner grid guide](../../../docs/INTEGRATED-OWNER-HEADER-DEV.md).

The project also follows the existing repository build convention, so its output can be relocated by the normal Win64 aggregate build. There are no project-specific DLLs or platform resources.

## Try it

- When the grid becomes ready, click column headers to sort. The compact corner column menu can hide/show columns and apply the Default preset. The owner also supports zero visible columns.
- Drag a visible column's trailing header boundary to resize. The **Column** and **DIP** controls select an actual owner column (including a hidden column) and request the same typed width operation using **Set width**.
- **Owner update + refresh** demonstrates a second legitimate path: the application updates its authoritative stored width, then asks the controller to adopt the whole updated pair via RefreshFromOwner. It does not dispatch the business action again.
- Initial ID and Item columns demonstrate an integer-pixel owner at a fixed synthetic 144 PPI. Width requests normalize to that owner's exact lattice before reservation. Other columns accept continuous DIP; monitor DPI and owner storage policy are separate.
- The Item filter has delayed text entry; Quantity supports equals and greater-or-equal; Start date supports equals and greater-or-equal with the calendar picker. The demo's calendar uses a fixed reference date (15 December 2026) to make its synthetic data repeatable.
- Use the Category header's distinct-value popup, choose include/exclude or MatchNone, and apply. Pages contain up to two actual category values to make continuation visible. Clear removes that criterion, whereas MatchNone selects no rows. The four-value catalogue is intentionally complete and immutable; counts are omitted rather than presenting a page as a total.
- Enable the hidden **Grouped date** column through the column menu. It is distinct from the scalar Start date and the flat Category chooser. Its complete synthetic date/null domain is paged by year, month and day, with at most two children per page. A branch changes its enumerated current leaves only, even across pages/search. **All current** applies an explicit finite selection; **Clear** removes the criterion and **MatchNone** selects zero rows. None of these gestures infers a future date or a database domain.
- Select cells with the mouse or arrows, and Ctrl+C copies the retained valid pressed cell using the D1 owner action. System, Light and Dark change the Rune grid theme; the surrounding toolbar uses native VCL controls.

The bottom status line is read from the adopted header/body and D1 selection, displaying actual row/column counts, filters, selection and owner width counters. The width editor shows the current adopted effective width when it is not being edited.

## Developer recipe

RuneGridDemoOwner.pas is the application-side provider. It holds one detached TRuneHeaderSnapshot, creates an exact matching TRuneIntegratedBodyValue, publishes explicit inline/paged policies and owns every actual source effect. Identity comes from typed stable row/column keys, never displayed text. The demo's filter, sort, visibility and resize actions construct a candidate state, validate header and body, then make one authoritative assignment and mark the source committed. Its paged read returns typed complete-domain values, explicit search and an opaque cursor bound to the exact previous catalogue/query. It does not write the source.

RuneGridDemo.dpr is the small VCL host. It installs the passive raw body, waits for an actual focused native Drawn frame and exact interactive raw readback, calls AttachPagedFacetFilters with body actions enabled, and waits for the actual adopted pair's next frame. It does not implement another renderer or synthesize readiness. The native OnWake callback only posts a message; the owner turn runs Pump outside callbacks.

Use SetColumnWidth for ordinary external programmatic width requests, not a second local visual setter. For genuinely external authoritative state updates, use RefreshFromOwner only after the source has committed its exact matching header/body. The owner policy advertises rhcResize and bounded width; native dragging and programmatic operations use the same rhaSetWidth validation and paired publication. See ../../../docs/INTEGRATED-OWNER-HEADER-DEV.md for full API and limits.

CloseQuery is a read-only availability check; the actual close retires the exact Grid first, then closes the native VCL binding, then the document. A pending or failed exact owner receipt is not bypassed by destroying the slot. Retry cleanup is an explicit SDK cleanup action, never a source Apply retry. If native binding/document closure becomes unknown, the demo retains the owner rather than forcing teardown.

## Detached check

RuneGridDemo.exe --selftest performs 28 deterministic provider-only assertions (the original 17 plus 11 grouped date controls) (initial typed profiles, distinct pages, stale cursor, paired width, visibility, quantity/date/category mutations and clears, illegal initial Include rejection, MatchNone then valid Include, external owner width). It does not create a window, load business data, write the clipboard or simulate a native owner receipt. Exit 0 means all detached assertions passed; exit 1 means failure (the diagnostic is sent to the debugger). Physical drag, focus, Drawn, popup rendering and normal window close are separate interactive checks.

The grouped date provider controls cover the hidden typed column, exact root/child pages, durable finite full-domain Include, zero MatchNone, leap date Include, rejected ancestor and Clear. They do not mint a native All current receipt or authorize physical popup input; actual mounted verification remains separate.

The example deliberately demonstrates a finite root grid, not all master-detail, virtual row providers or business transactions. There is no claim that synthetic checks substitute for a live owner's source semantics.
