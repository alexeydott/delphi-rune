# A native Lazarus form with a Rune Ribbon

`RuneControllerLclExample.lpr` runs one normal Lazarus application: GTK2 owns the top-level window, edit and button; Rune draws the Ribbon into one dedicated native child. **Apply** changes the real GTK edit; **Use native title** copies that edit's text to the Rune button. The short application code has no C callback, event loop replacement or manual native session management. This is different from the separate LFM-to-Rune form projection.

```pascal
Controller := TRuneHostController.Create(Form);
Controller.LoadTree(Tree);
Controller.Ribbon('Tools').LoadXml(Markup);
Controller.SetRibbonHandler('Tools', rhAction, @Apply);
Binding := BindRuneLcl(Controller, RibbonView);
```

The slot owns the binding (it may also be freed explicitly). A loaded controller can have one attachment. Explicitly close before rebinding; a stale binding cannot detach a subsequent raw attachment, even when the OS reuses a handle. Normal disposal order is symmetric. Destroy views or owners only on the GUI thread and outside a Rune callback. Use an ordinary posted application action for destructive work.

The first native bind/frame is asynchronous. A successful `BindRuneLcl` is not proof of a painted Ribbon. The example installs `RibbonView.OnSurfaceError` **before** binding. If a drawable or renderer fails, its native error panel shows the actual operation and status; the ordinary Lazarus editor is still available. Embedded rendering has no CPU fallback. On GTK2/X11, check that the process can load a Vulkan compositor. After correcting the cause, close the binding and bind again; `RequestFrame` does not clear a latched surface error.

The example explicitly frees its main form after `Application.Run` and before restoring the FPC floating-point environment. Returning from the LCL event loop alone does not destroy that form.

Optional `Binding.WatchErrors(Recipient, @Handler)` delivers retained application errors on the GUI thread after controller-managed callbacks have unwound; do not pump GTK from third-party raw bridge callbacks. The recipient must own the handler and is weakly observed. Without a recipient the existing LCL exception policy runs. The binding installs no global application event delegate, timer or idle poll. The independent GTK idle ticket coalesces, has a GLib-held lifetime while queued and is explicitly revoked when the binding closes.

Platform: Linux x86-64, Free Pascal 3.2.2, Lazarus 4.4, GTK2/X11; use the matching checked-destruction SDK library. The acceptance-only `RuneControllerLclProbe` adds deliberate handler and lifecycle checks. Do not copy those controls into a production application. No Qt/Wayland support is claimed.
