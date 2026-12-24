// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
{ Private GTK2 event and widget lifetime implementation. Included by RuneEmbeddedLcl. }

type
  TWheelAccess = class(TControl);

function TRuneEmbeddedLclControl.RouteNativeWheel(Event: Pointer): Boolean;
var
  Ev: PGdkEventScroll;
  W: TControl;
  PointOnScreen, Local: TPoint;
  Shift: TShiftState;
  Delta: Integer;
  Horizontal: Boolean;
begin
  Result := False;
  Ev := PGdkEventScroll(Event);
  // GtkScrolledWindow swallows unclaimed real wheel events before they reach LCL.
  // Use LCL's normal wheel handlers for the control and its ancestors, exactly
  // until the first one accepts. Native GTK may still handle an entirely unused event.
  case Ev^.direction of
    GDK_SCROLL_UP:
      begin
        Horizontal := False;
        Delta := 120
      end;
    GDK_SCROLL_DOWN:
      begin
        Horizontal := False;
        Delta := -120
      end;
    GDK_SCROLL_LEFT:
      begin
        Horizontal := True;
        Delta := -120
      end;
    GDK_SCROLL_RIGHT:
      begin
        Horizontal := True;
        Delta := 120
      end;
  else
    Exit;
  end;
  PointOnScreen := ClientToScreen(Point(Trunc(Ev^.x), Trunc(Ev^.y)));
  Shift := Gtk2Proc.GTKEventStateToShiftState(Ev^.state) - [ssCaps, ssNum, ssScroll];
  W := Self;
  while W <> nil do
  begin
    Local := W.ScreenToClient(PointOnScreen);
    if Horizontal then
      Result := TWheelAccess(W).DoMouseWheelHorz(Shift, Delta, Local)
    else
      Result := TWheelAccess(W).DoMouseWheel(Shift, Delta, Local);
    if Result then
      Exit;
    W := W.Parent;
  end;
end;

function TRuneEmbeddedLclControl.RoutePointer(Event: Pointer; Kind: Integer): Boolean;
var
  X, Y: Double;
  M: cuint;
  Mods: Cardinal;
  DX, DY: Single;
  ObservedTimeMs: UInt64;
  Stamp: TRuneNativeInputStamp;
begin
  Result := False;
  if not CanSend then
    Exit;
  ObservedTimeMs := GetTickCount64;
  if Kind = PtrGrabLost then
  begin
    FPrimaryDown := False;
    Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
    Result := FSession.NativePointerEvent(Stamp, 5, 0, 0, 0, 0, 0, False);
    if Result then
      Schedule;
    Exit
  end;
  if Kind = PtrLeave then
  begin
    Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
    Result := FSession.NativePointerEvent(Stamp, 4, 0, 0, 0, 0, 0, False);
    if Result then
      Schedule;
    Exit
  end;
  if (Event = nil) or not rune_coords(Event, @X, @Y) then
    Exit;
  M := 0;
  rune_state(Event, @M);
  Mods := 0;
  if (M and GDK_SHIFT_MASK) <> 0 then
    Mods := Mods or 1;
  if (M and GDK_CONTROL_MASK) <> 0 then
    Mods := Mods or 2;
  if (M and GDK_MOD1_MASK) <> 0 then
    Mods := Mods or 4;
  if (M and (1 shl 26)) <> 0 then
    Mods := Mods or 8;
  // GTK2 X11 coordinates are in physical pixels; the embedded input ABI expects DIPs.
  X := X / FScale;
  Y := Y / FScale;
  case Kind of
    PtrMotion:
      begin
        Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
        // GTK2's implicit grab is not a verified continuous native capture.
        Result := FSession.NativePointerEvent(Stamp, 1, X, Y, 0, 0, Mods, False);
      end;
    PtrDown, PtrUp:
      begin
        if PGdkEventButton(Event)^.button <> 1 then
          Exit;
        if Kind = PtrDown then
        begin
          // GDK delivers a physical BUTTON_PRESS and may then emit an extra
          // 2BUTTON_PRESS/3BUTTON_PRESS classification for that same down.
          // Never mint a second native sequence for its classification.
          if PGdkEventButton(Event)^._type <> GDK_BUTTON_PRESS then
            Exit(True);
          if CanFocus then
            SetFocus;
          FPrimaryDown := True;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          Result := FSession.NativePointerEvent(Stamp, 2, X, Y, 0, 0, Mods, False)
        end
        else
        begin
          if not FPrimaryDown then
            Exit;
          FPrimaryDown := False;
          Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
          Result := FSession.NativePointerEvent(Stamp, 3, X, Y, 0, 0, Mods, False)
        end;
      end;
    PtrScroll:
      begin
        DX := 0;
        DY := 0;
        // GTK2 discrete wheel notches do not carry a precision delta.
        case PGdkEventScroll(Event)^.direction of
          GDK_SCROLL_UP:
            DY := 40;
          GDK_SCROLL_DOWN:
            DY := -40;
          GDK_SCROLL_LEFT:
            DX := 40;
          GDK_SCROLL_RIGHT:
            DX := -40;
        else
          Exit;
        end;
        Stamp := FSession.CaptureNativeInput(ObservedTimeMs);
        Result := FSession.NativePointerEvent(Stamp, 6, X, Y, DX, DY, Mods, False);
        if not Result then
        begin
          Result := RouteNativeWheel(Event);
          Exit
        end;
      end;
  end;
  // Unhandled pointer motion must not continuously request no-op frames. A native
  // repaint required without a claim (such as wheel bubbling) posts the Rune waker.
  if Result then
    Schedule;
end;

function SafePointer(Data, Ev: Pointer; Kind: Integer): LongBool;
var
  C: TRuneEmbeddedLclControl;
begin
  C := TRuneEmbeddedLclControl(Data);
  Result := False;
  if C.FDestroyingWidget then
    Exit;
  try
    Result := C.RoutePointer(Ev, Kind)
  except
    on E: Exception do
    begin
      // Native input was already targeted; never replay a rejected V2 event
      // through GTK's ordinary pointer route.
      Result := True;
      C.Report(E.Message);
    end;
  end
end;

function DownCB(W, Ev, U: Pointer): LongBool; cdecl;
begin
  Result := SafePointer(U, Ev, PtrDown)
end;

function UpCB(W, Ev, U: Pointer): LongBool; cdecl;
begin
  Result := SafePointer(U, Ev, PtrUp)
end;

function MoveCB(W, Ev, U: Pointer): LongBool; cdecl;
begin
  Result := SafePointer(U, Ev, PtrMotion)
end;

function LeaveCB(W, Ev, U: Pointer): LongBool; cdecl;
begin
  Result := SafePointer(U, Ev, PtrLeave)
end;

function ScrollCB(W, Ev, U: Pointer): LongBool; cdecl;
begin
  Result := SafePointer(U, Ev, PtrScroll)
end;

function GrabCB(W, Ev, U: Pointer): LongBool; cdecl;
begin
  Result := SafePointer(U, Ev, PtrGrabLost)
end;

function ExposeCB(W, Ev, U: Pointer): LongBool; cdecl;
begin
  Result := True;
  TRuneEmbeddedLclControl(U).Schedule
end;

procedure SizeCB(W, Allocation, U: Pointer); cdecl;
begin
  TRuneEmbeddedLclControl(U).Schedule
end;

procedure ThemeCB(W, Param, U: Pointer); cdecl;
begin
  TRuneEmbeddedLclControl(U).Schedule
end;

procedure CommitCB(Context: Pointer; S: PChar; U: Pointer); cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  C := TRuneEmbeddedLclControl(U);
  try
    if S <> nil then
      C.RememberCommit(UTF8String(S))
  except
    on E: Exception do
      C.Report(E.Message)
  end;
end;

procedure PreeditCB(Context, U: Pointer); cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  C := TRuneEmbeddedLclControl(U);
  try
    C.ReadPreedit(False)
  except
    on E: Exception do
      C.Report(E.Message)
  end
end;

procedure PreeditEndCB(Context, U: Pointer); cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  C := TRuneEmbeddedLclControl(U);
  try
    C.ReadPreedit(True)
  except
    on E: Exception do
      C.Report(E.Message)
  end
end;

function IsCurrentTopEvent(C: TRuneEmbeddedLclControl; W, Ev: Pointer): Boolean;
begin
  Result := not C.FDestroyingWidget and (W = C.FTopWidget) and (Ev <> nil) and (Pointer(PGdkEventAny(Ev)^.window) = gtk_widget_get_window(W));
end;

function TopMappedCB(W, Ev, U: Pointer): LongBool; cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  Result := False;
  C := TRuneEmbeddedLclControl(U);
  if IsCurrentTopEvent(C, W, Ev) then
  begin
    C.FTopUnmapped := False;
    C.Schedule
  end
end;

function TopUnmappedCB(W, Ev, U: Pointer): LongBool; cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  Result := False;
  C := TRuneEmbeddedLclControl(U);
  if IsCurrentTopEvent(C, W, Ev) then
  begin
    C.FTopUnmapped := True;
    C.Schedule
  end
end;

function TopStateCB(W, Ev, U: Pointer): LongBool; cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  Result := False;
  C := TRuneEmbeddedLclControl(U);
  if not IsCurrentTopEvent(C, W, Ev) then
    Exit;
  C.FTopIconified := (PGdkEventWindowState(Ev)^.new_window_state and GDK_WINDOW_STATE_ICONIFIED) <> 0;
  // A reparenting window manager may remap its own frame, not the GTK client.
  C.ReadTopMapState;
  C.Schedule
end;

procedure AncestorVisibleCB(W, Param, U: Pointer); cdecl;
begin
  TRuneEmbeddedLclControl(U).Schedule
end;

procedure HierarchyCB(W, Previous, U: Pointer); cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  C := TRuneEmbeddedLclControl(U);
  if C.FDestroyingWidget then
    Exit;
  try
    C.WatchHierarchy;
    C.Schedule
  except
    on E: Exception do
      C.Report(E.Message)
  end;
end;

procedure TRuneEmbeddedLclControl.ReleaseHierarchy;
var
  I: Integer;
begin
  if FTopWidget <> nil then
  begin
    for I := Low(FTopSignals) to High(FTopSignals) do
      if FTopSignals[I] <> 0 then
      begin
        g_signal_handler_disconnect(FTopWidget, FTopSignals[I]);
        FTopSignals[I] := 0
      end;
    FTopWidget := nil; // owned by the last ancestor reference, released below
  end;
  for I := High(FAncestors) downto 0 do
    with FAncestors[I] do
    begin
      if VisibilitySignal <> 0 then
        g_signal_handler_disconnect(Widget, VisibilitySignal);
      if ParentSignal <> 0 then
        g_signal_handler_disconnect(Widget, ParentSignal);
      weak_release(Widget);
    end;
  SetLength(FAncestors, 0);
end;

procedure TRuneEmbeddedLclControl.ReadTopMapState;
var
  G, D: Pointer;
  Attr: TXWindowAttributes;
  Got, Err: cint;
begin
  // Only on GTK hierarchy/WM state transitions, never in the frame or input path.
  G := gtk_widget_get_window(FTopWidget);
  if G = nil then
    Exit;
  D := gdk_x11_display_get_xdisplay(gtk_widget_get_display(FTopWidget));
  if D = nil then
    Exit;
  native_error_push;
  try
    Got := XGetWindowAttributes(PDisplay(D), gdk_x11_drawable_get_xid(G), @Attr)
  finally
    Err := native_error_pop
  end;
  if (Got <> 0) and (Err = 0) then
    FTopUnmapped := Attr.map_state <> x.IsViewable
end;

procedure TRuneEmbeddedLclControl.WatchHierarchy;
var
  W, G: Pointer;
  I: Integer;
  Same: Boolean;
begin
  if FDestroyingWidget or FWatchingHierarchy or (FArea = nil) then
    Exit;
  FWatchingHierarchy := True;
  try
    // Native reparent notifications can arrive before a new toplevel exists.
    W := parent_widget(FArea);
    I := 0;
    Same := True;
    while W <> nil do
    begin
      if (I >= Length(FAncestors)) or (FAncestors[I].Widget <> W) then
      begin
        Same := False;
        Break
      end;
      Inc(I);
      W := parent_widget(W)
    end;
    if Same and (I = Length(FAncestors)) then
      Exit;
    ReleaseHierarchy;
    FTopUnmapped := True;
    FTopIconified := False;
    W := parent_widget(FArea);
    while W <> nil do
    begin
      I := Length(FAncestors);
      SetLength(FAncestors, I + 1);
      FAncestors[I].Widget := strong_ref(W);
      FAncestors[I].VisibilitySignal := g_signal_connect_data(W, 'notify::visible', @AncestorVisibleCB, Self, nil, 0);
      FAncestors[I].ParentSignal := g_signal_connect_data(W, 'parent-set', @HierarchyCB, Self, nil, 0);
      if (FAncestors[I].VisibilitySignal = 0) or (FAncestors[I].ParentSignal = 0) then
        raise ERuneError.Create('Cannot observe GTK2 ancestor visibility');
      if gtk_widget_is_toplevel(W) then
      begin
        FTopWidget := W;
        FTopSignals[0] := g_signal_connect_data(W, 'map-event', @TopMappedCB, Self, nil, 0);
        FTopSignals[1] := g_signal_connect_data(W, 'unmap-event', @TopUnmappedCB, Self, nil, 0);
        FTopSignals[2] := g_signal_connect_data(W, 'window-state-event', @TopStateCB, Self, nil, 0);
        if (FTopSignals[0] = 0) or (FTopSignals[1] = 0) or (FTopSignals[2] = 0) then
          raise ERuneError.Create('Cannot observe GTK2 top-level visibility');
        FTopUnmapped := not gtk_widget_get_mapped(W);
        G := gtk_widget_get_window(W);
        if G <> nil then
        begin
          FTopIconified := (native_window_state(G) and GDK_WINDOW_STATE_ICONIFIED) <> 0;
          ReadTopMapState;
        end
      end;
      W := parent_widget(W)
    end;
  finally
    FWatchingHierarchy := False
  end;
end;

procedure MapCB(W, U: Pointer); cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  C := TRuneEmbeddedLclControl(U);
  try
    C.ConfigureVisibility(True)
  except
    on E: Exception do
      C.Report(E.Message)
  end
end;

procedure UnmapCB(W, U: Pointer); cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  C := TRuneEmbeddedLclControl(U);
  try
    C.ConfigureVisibility(False)
  except
    on E: Exception do
      C.Report(E.Message)
  end
end;

procedure UnrealizeCB(W, U: Pointer); cdecl;
var
  C: TRuneEmbeddedLclControl;
begin
  C := TRuneEmbeddedLclControl(U);
  try
    C.DropBinding
  except
    on E: Exception do
      C.Report(E.Message)
  end
end;

procedure TRuneEmbeddedLclControl.CreateWnd;
var
  Client: Pointer;
  procedure Hook(Index: Integer; Name: PChar; Callback: Pointer);
  begin
    FSignals[Index] := g_signal_connect_data(FArea, Name, Callback, Self, nil, 0);
    if FSignals[Index] = 0 then
      raise ERuneError.Create('Cannot attach GTK2 surface signal ' + UnicodeString(Name))
  end;

begin
  inherited CreateWnd;
  CheckThread;
  FDestroyingWidget := False;
  Client := Gtk2Proc.GetFixedWidget(Pointer(Handle));
  if (Client = nil) or not g_type_check_instance_is_a(Client, gtk_fixed_get_type) then
    raise ERuneError.Create('LCL GTK2 client is not the expected GtkFixed; cannot embed safely');
  FArea := gtk_drawing_area_new();
  if FArea = nil then
    raise ERuneError.Create('GTK2 drawing area allocation failed');
  // The GtkFixed now owns the child; the control releases it before destroying its own handle.
  gtk_fixed_put(Client, FArea, 0, 0);
  try
    gtk_widget_set_app_paintable(FArea, True);
    gtk_widget_set_double_buffered(FArea, False);
    gtk_widget_set_size_request(FArea, ClientWidth, ClientHeight);
    gtk_widget_add_events(FArea, GDK_BUTTON_PRESS_MASK or GDK_BUTTON_RELEASE_MASK or GDK_POINTER_MOTION_MASK or GDK_LEAVE_NOTIFY_MASK or GDK_SCROLL_MASK or GDK_EXPOSURE_MASK);
    Hook(0, 'button-press-event', @DownCB);
    Hook(1, 'button-release-event', @UpCB);
    Hook(2, 'motion-notify-event', @MoveCB);
    Hook(3, 'leave-notify-event', @LeaveCB);
    Hook(4, 'scroll-event', @ScrollCB);
    Hook(5, 'grab-broken-event', @GrabCB);
    Hook(6, 'expose-event', @ExposeCB);
    Hook(7, 'size-allocate', @SizeCB);
    Hook(8, 'map', @MapCB);
    Hook(9, 'unmap', @UnmapCB);
    Hook(10, 'unrealize', @UnrealizeCB);
    Hook(11, 'hierarchy-changed', @HierarchyCB);
    Hook(12, 'parent-set', @HierarchyCB);
    WatchHierarchy;
    FThemeSettings := gtk_widget_get_settings(FArea);
    if FThemeSettings <> nil then
      FThemeSignal := g_signal_connect_data(FThemeSettings, 'notify::gtk-theme-name', @ThemeCB, Self, nil, 0);
    // Observe LCL's existing GTK IM context. Do not create a second IM context
    // or feed the same hardware key twice. Final committed text arrives through UTF8KeyPress.
    if Gtk2Globals.im_context <> nil then
    begin
      FIMContext := strong_ref(Gtk2Globals.im_context);
      FCommitSignal := g_signal_connect_data(FIMContext, 'commit', @CommitCB, Self, nil, 0);
      FPreeditSignal := g_signal_connect_data(FIMContext, 'preedit-changed', @PreeditCB, Self, nil, 0);
      FPreeditEndSignal := g_signal_connect_data(FIMContext, 'preedit-end', @PreeditEndCB, Self, nil, 0)
    end;
    gtk_widget_show(FArea);
    FMapped := gtk_widget_get_mapped(FArea);
    Schedule;
  except
    DetachArea;
    raise
  end;
end;

procedure TRuneEmbeddedLclControl.DetachArea;
var
  I: Integer;
begin
  FDestroyingWidget := True;
  FMapped := False;
  DropBinding;
  ReleaseHierarchy;
  if FIMContext <> nil then
  begin
    if FCommitSignal <> 0 then
      g_signal_handler_disconnect(FIMContext, FCommitSignal);
    FCommitSignal := 0;
    if FPreeditSignal <> 0 then
      g_signal_handler_disconnect(FIMContext, FPreeditSignal);
    if FPreeditEndSignal <> 0 then
      g_signal_handler_disconnect(FIMContext, FPreeditEndSignal);
    FPreeditSignal := 0;
    FPreeditEndSignal := 0;
    weak_release(FIMContext);
    FIMContext := nil;
  end;
  if FThemeSignal <> 0 then
  begin
    g_signal_handler_disconnect(FThemeSettings, FThemeSignal);
    FThemeSignal := 0
  end;
  FThemeSettings := nil;
  if FArea <> nil then
  begin
    for I := Low(FSignals) to High(FSignals) do
      if FSignals[I] <> 0 then
      begin
        g_signal_handler_disconnect(FArea, FSignals[I]);
        FSignals[I] := 0
      end;
    gtk_widget_destroy(FArea);
    FArea := nil
  end;
end;

procedure TRuneEmbeddedLclControl.DestroyWnd;
begin
  CheckThread;
  DetachArea;
  inherited DestroyWnd
end;
