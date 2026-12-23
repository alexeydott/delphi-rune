# Host appearance: Delphi and Free Pascal

**Field Atlas (Windows):** The theme selector belongs to the top Ribbon, not
the document footer. Use **Системная**, **Светлая** or **Тёмная**; at narrow
widths open **Тема** first. These actions change this host’s theme. Switching
themes does not select a different card or recolour original PNGs, gallery
thumbnails or user-chosen swatches. **Возможности → Экспедиция** uses the
same semantic surface, text, disabled, focus and status colors. Switching the
policy does not change the worksheet's selected route, committed schedule or
checklist. Spinner/loader/skeleton indicate simulated work, not theme changes.
**Возможности → Обсерватория** uses the same theme switch for its chart, code editor,
Markdown, media chrome and graph. The original silent video itself is never
recoloured. Selecting a palette must not lose a journal draft or start playback.


A theme is a **per-host rendering policy**, not a change to the Windows or Linux desktop. It is independent of CPU/GPU selection, the FMX style, and the EXE's Windows manifest. A new host requests System. No user preference needs to be written to the registry.

## Runtime API

Use `RuneBridge`, `RuneTheme` and (if catching typed exceptions) `RuneErrors`. The two theme functions form a single optional extension. The ordinary bridge still works with a legacy dynamic library; missing theme support is not reported as a successful Dark theme.

```pascal
Host := rune_host_create(nil, nil);
if Host = nil then raise ERuneError.Create('Cannot create Rune host');
try
  if RuneBridgeSupportsTheme then
  begin
    SetRuneTheme(Host, rtmLight);  // also valid before loading a tree
    State := GetRuneTheme(Host);  // State: TRuneThemeState
    // State.Requested=rtmLight, State.Effective=retLight, State.Source=rtsExplicit
    SetRuneTheme(Host, rtmSystem);
  end;
  // Load your tree and run the window here. The same calls work from event handlers.
finally
  rune_host_destroy(Host);
end;
```

| Request | Effective | Source |
|---|---|---|
| `rtmLight` or `rtmDark` | Explicitly requested palette | `rtsExplicit` |
| `rtmSystem`, when a usable system preference is observed | Light or Dark | `rtsSystem` |
| `rtmSystem`, when no usable preference is available | Dark | `rtsFallback` |

Read the current state from the host, not from a guessed desktop setting. Under System the effective palette may change while the policy stays System. The setter does not reload the scene, change other hosts or echo an application event; equivalent sets are idempotent. Explicitly authored colors are content, not theme tokens. Do not expect image pixels, color swatches, or an explicitly colored application canvas to be inverted. The wrapper does not synthesize UI appearance on old libraries. A program which calls the typed API without checking availability gets `ERuneThemeUnavailableError` on an incomplete or absent extension. A program compiled with `RUNE_BRIDGE_STATIC` that uses this feature requires the matching shared library at process startup; optional discovery is for dynamic builds.

### What System means

Windows reads the current user's **app** appearance (`AppsUseLightTheme`), not the system-chrome accent; Rune listens for `WM_SETTINGCHANGE` on existing windows. On Linux the build listens to the XDG Settings portal over the session bus. When the portal is unavailable, the pinned Rune runtime tries a one-time native GTK/GSettings/KDE reading; on such desktops live changes to those fallback files may require restarting the application. A service, Xvfb or a minimal WSL session may have no desktop preference. An unspecified preference is reported as `rtsFallback`/Dark, never as a detected native Dark setting. Explicit Light/Dark work without a running desktop. Reading theme information does not write an OS preference or require opening a window. An application that needs reproducible screenshots should set Light or Dark before export.

A live switch updates widget surfaces, text, disabled/selected/hover/pressed/focused and validation colors, scroll chrome, open portals and the Ribbon; it is not a document edit. Existing selection, draft, caret, scroll offsets and authored image/vector colors remain. Color-font and SVG pixels retain their original colors. The bridge does not add a separate theme animation or continuously redraw a hidden window.

### Authoring semantic surfaces and text

In a scene's `fill` and `text_color`, a literal hex color remains fixed. For an application-styled card or caption that should follow the host, use a case-sensitive role instead, for example `{"kind":"rect","fill":"@panel","text_color":"@muted"}`. Supported roles: `@window`, `@panel`, `@tab`, `@field`, `@ink`, `@muted`, `@edge`, `@icon`, `@focus` (`@accent`), `@button`, `@button_ink`, `@button_hover`, `@button_press`, `@selected`, `@selected_ink`, `@selected_row`, `@error`, `@hover`, `@press`, `@check`, `@track`, `@row`, `@row_alt`, `@keytip`, `@keytip_ink`. Roles work for ordinary nodes and the Ribbon's own surface/text. Unknown optional colors retain the existing default behavior. Batch fill patches, SVG/canvas paint, literal color-picker values and image pixels retain their existing literal-color contracts.

Tab pages, trees, tables, split panes, disclosure sections and extended inputs have transparent wrappers by default. In a region not occupied by the widget, you see the parent surface. To give that region its own surface, set the node's `fill` to a role such as `@panel`, or to a literal `#RRGGBB` or `#RRGGBBAA`. Opaque black (`#000000`) and transparent black (`#00000000`) are deliberately different. This applies both to live windows and to PNG export; controls still paint their own tracks, cells and selection highlights.

### C ABI v1

The pair is `rune_bridge_set_theme_v1(host, requested)` and `rune_bridge_get_theme_v1(host, &requested, &effective, &source)`. Values are 32-bit unsigned integers; return statuses are signed 32-bit values. Request is System=0, Light=1, Dark=2; effective is Light=1 or Dark=2; source is explicit=0, system=1, fallback=2. All three writable output words must be non-null and distinct. Failure does not partially fill them. Read/write the palette while the host is alive and coordinate its destruction with all clients, as for other bridge functions. Never pass pointers to Pascal enum fields to the native getter: their storage size depends on compiler settings.

## Deterministic stress tests

The Delphi Bridge comparison, animation and render-stress programs request Dark on their own host before loading the test scene, when this extension is present. Older, dark-only dynamic libraries remain usable. The standalone native Rune comparison and animation windows and the native render-stress executable also explicitly request Dark. The FMX-only programs do not load Rune and keep the authored benchmark scene colors. This separates interactive application defaults (System) from reference captures and steady-state timing; startup timing can include the one-time policy setup. The policy does not alter pixel data, fonts or the requested CPU/GPU backend.

## Theme Lab

`delphi/demo/RuneThemeDemo.dpr` is a small standalone Delphi/FPC application using the real bridge. Start `RuneThemeDemo.exe` from the complete Win64 build, or `rune-theme-demo` from the Linux build. The top row selects the policy and shows the effective palette and its source when selected. The rest of the window contains an editable draft, list, checkbox, disabled button, modal trigger, and a Ribbon with two tabs. Change their state, choose a theme and check that the document was not reconstructed. To exercise keyboard focus without clicking a theme button, choose **Switch on next edit**, place the caret inside the draft and type two characters. The first edit toggles the palette once; the second continues in the same editor without refocusing or losing the caret.

`RuneThemeDemo --selftest` runs without opening a window. It checks default/explicit policy, reentrant switching, per-host isolation, edit text/caret and Ribbon state, no synthetic event on explicit theme changes and absence of partial getter writes on invalid arguments. This is a contract test, not a visual test of every control. The dynamic loader suite additionally checks partial/absent export groups and direct imports.

On Linux the release gate also exercises a **real X11 window** on Xvfb using only a private D-Bus session: `/usr/bin/python3 -B tests/acceptance/LinuxThemePortal.py /absolute/path/librune_bridge.so`. It asserts the same XID and actual light/dark pixels across portal updates, explicit override, return to System and the no-preference fallback, without touching desktop settings.
