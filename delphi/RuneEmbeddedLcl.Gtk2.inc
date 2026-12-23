{ Private GTK2 event and widget lifetime implementation. Included by RuneEmbeddedLcl. }

type
  TWheelAccess=class(TControl);

function TRuneEmbeddedLclControl.RouteNativeWheel(Event:Pointer):Boolean;
var Ev: PGdkEventScroll; W:TControl; PointOnScreen, Local:TPoint; Shift:TShiftState;
    Delta:Integer; Horizontal:Boolean;
begin
  Result:=False;Ev:=PGdkEventScroll(Event);
  // GtkScrolledWindow swallows unclaimed real wheel events before they reach LCL.
  // Use LCL's normal wheel handlers for the control and its ancestors, exactly
  // until the first one accepts. Native GTK may still handle an entirely unused event.
  case Ev^.direction of
    GDK_SCROLL_UP:begin Horizontal:=False;Delta:=120 end;
    GDK_SCROLL_DOWN:begin Horizontal:=False;Delta:=-120 end;
    GDK_SCROLL_LEFT:begin Horizontal:=True;Delta:=-120 end;
    GDK_SCROLL_RIGHT:begin Horizontal:=True;Delta:=120 end;
    else Exit;
  end;
  PointOnScreen:=ClientToScreen(Point(Trunc(Ev^.x),Trunc(Ev^.y)));
  Shift:=Gtk2Proc.GTKEventStateToShiftState(Ev^.state)-[ssCaps,ssNum,ssScroll];W:=Self;
  while W<>nil do begin
    Local:=W.ScreenToClient(PointOnScreen);
    if Horizontal then Result:=TWheelAccess(W).DoMouseWheelHorz(Shift,Delta,Local)
    else Result:=TWheelAccess(W).DoMouseWheel(Shift,Delta,Local);
    if Result then Exit;
    W:=W.Parent;
  end;
end;

function TRuneEmbeddedLclControl.RoutePointer(Event:Pointer;Kind:Integer):Boolean;
var X,Y:Double; M:cuint; Mods:Cardinal; DX,DY:Single;
begin
  Result:=False; if not CanSend then Exit;
  if Kind=PtrGrabLost then begin
    FPrimaryDown:=False; Result:=FSession.CaptureLost; if Result then Schedule; Exit
  end;
  if Kind=PtrLeave then begin Result:=FSession.PointerLeave; if Result then Schedule; Exit end;
  if not rune_coords(Event,@X,@Y) then Exit;
  M:=0; rune_state(Event,@M); Mods:=0;
  if (M and GDK_SHIFT_MASK)<>0 then Mods:=Mods or 1;
  if (M and GDK_CONTROL_MASK)<>0 then Mods:=Mods or 2;
  if (M and GDK_MOD1_MASK)<>0 then Mods:=Mods or 4;
  if (M and (1 shl 26))<>0 then Mods:=Mods or 8;
  // GTK2 X11 coordinates are in physical pixels; the embedded input ABI expects DIPs.
  X:=X/FScale; Y:=Y/FScale;
  case Kind of
    PtrMotion: Result:=FSession.PointerMove(X,Y,Mods);
    PtrDown,PtrUp:begin
      if PGdkEventButton(Event)^.button<>1 then Exit;
      if Kind=PtrDown then begin
        if CanFocus then SetFocus;
        FPrimaryDown:=True; Result:=FSession.PointerDown(X,Y,Mods)
      end else begin
        if not FPrimaryDown then Exit;
        FPrimaryDown:=False; Result:=FSession.PointerUp(X,Y,Mods)
      end;
    end;
    PtrScroll:begin
      DX:=0; DY:=0;
      // GTK2 discrete wheel notches do not carry a precision delta.
      case PGdkEventScroll(Event)^.direction of
        GDK_SCROLL_UP:DY:=40; GDK_SCROLL_DOWN:DY:=-40;
        GDK_SCROLL_LEFT:DX:=40; GDK_SCROLL_RIGHT:DX:=-40;
        else Exit;
      end;
      Result:=FSession.Wheel(X,Y,DX,DY,Mods);
      if not Result then begin Result:=RouteNativeWheel(Event);Exit end;
    end;
  end;
  // Unhandled pointer motion must not continuously request no-op frames. A native
  // repaint required without a claim (such as wheel bubbling) posts the Rune waker.
  if Result then Schedule;
end;

function SafePointer(Data,Ev:Pointer;Kind:Integer):LongBool;
var C:TRuneEmbeddedLclControl;
begin
  C:=TRuneEmbeddedLclControl(Data); Result:=False;
  if C.FDestroyingWidget then Exit;
  try Result:=C.RoutePointer(Ev,Kind) except on E:Exception do C.Report(E.Message) end
end;

function DownCB(W,Ev,U:Pointer):LongBool;cdecl;begin Result:=SafePointer(U,Ev,PtrDown) end;
function UpCB(W,Ev,U:Pointer):LongBool;cdecl;begin Result:=SafePointer(U,Ev,PtrUp) end;
function MoveCB(W,Ev,U:Pointer):LongBool;cdecl;begin Result:=SafePointer(U,Ev,PtrMotion) end;
function LeaveCB(W,Ev,U:Pointer):LongBool;cdecl;begin Result:=SafePointer(U,Ev,PtrLeave) end;
function ScrollCB(W,Ev,U:Pointer):LongBool;cdecl;begin Result:=SafePointer(U,Ev,PtrScroll) end;
function GrabCB(W,Ev,U:Pointer):LongBool;cdecl;begin Result:=SafePointer(U,Ev,PtrGrabLost) end;
function ExposeCB(W,Ev,U:Pointer):LongBool;cdecl;
begin Result:=True; TRuneEmbeddedLclControl(U).Schedule end;
procedure SizeCB(W,Allocation,U:Pointer);cdecl;begin TRuneEmbeddedLclControl(U).Schedule end;
procedure ThemeCB(W,Param,U:Pointer);cdecl;begin TRuneEmbeddedLclControl(U).Schedule end;
procedure CommitCB(Context:Pointer; S:PChar; U:Pointer);cdecl;
var C:TRuneEmbeddedLclControl;
begin
  C:=TRuneEmbeddedLclControl(U);
  try if S<>nil then C.RememberCommit(UTF8String(S))
  except on E:Exception do C.Report(E.Message) end;
end;
procedure PreeditCB(Context,U:Pointer);cdecl;
var C:TRuneEmbeddedLclControl;begin C:=TRuneEmbeddedLclControl(U);try C.ReadPreedit(False) except on E:Exception do C.Report(E.Message) end end;
procedure PreeditEndCB(Context,U:Pointer);cdecl;
var C:TRuneEmbeddedLclControl;begin C:=TRuneEmbeddedLclControl(U);try C.ReadPreedit(True) except on E:Exception do C.Report(E.Message) end end;
procedure MapCB(W,U:Pointer);cdecl;
var C:TRuneEmbeddedLclControl;
begin C:=TRuneEmbeddedLclControl(U);try C.ConfigureVisibility(True) except on E:Exception do C.Report(E.Message) end end;
procedure UnmapCB(W,U:Pointer);cdecl;
var C:TRuneEmbeddedLclControl;
begin C:=TRuneEmbeddedLclControl(U);try C.ConfigureVisibility(False) except on E:Exception do C.Report(E.Message) end end;
procedure UnrealizeCB(W,U:Pointer);cdecl;
var C:TRuneEmbeddedLclControl;
begin C:=TRuneEmbeddedLclControl(U);try C.DropBinding except on E:Exception do C.Report(E.Message) end end;

procedure TRuneEmbeddedLclControl.CreateWnd;
var Client:Pointer;
  procedure Hook(Index:Integer;Name:PChar;Callback:Pointer);
  begin
    FSignals[Index]:=g_signal_connect_data(FArea,Name,Callback,Self,nil,0);
    if FSignals[Index]=0 then raise ERuneError.Create('Cannot attach GTK2 surface signal '+UnicodeString(Name))
  end;
begin
  inherited CreateWnd; CheckThread;
  FDestroyingWidget:=False;
  Client:=Gtk2Proc.GetFixedWidget(Pointer(Handle));
  if (Client=nil) or not g_type_check_instance_is_a(Client,gtk_fixed_get_type) then
    raise ERuneError.Create('LCL GTK2 client is not the expected GtkFixed; cannot embed safely');
  FArea:=gtk_drawing_area_new(); if FArea=nil then raise ERuneError.Create('GTK2 drawing area allocation failed');
  // The GtkFixed now owns the child; the control releases it before destroying its own handle.
  gtk_fixed_put(Client,FArea,0,0);
  try
    gtk_widget_set_app_paintable(FArea,True);gtk_widget_set_double_buffered(FArea,False);
    gtk_widget_set_size_request(FArea,ClientWidth,ClientHeight);
    gtk_widget_add_events(FArea,GDK_BUTTON_PRESS_MASK or GDK_BUTTON_RELEASE_MASK or GDK_POINTER_MOTION_MASK
                                    or GDK_LEAVE_NOTIFY_MASK or GDK_SCROLL_MASK or GDK_EXPOSURE_MASK);
    Hook(0,'button-press-event',@DownCB); Hook(1,'button-release-event',@UpCB); Hook(2,'motion-notify-event',@MoveCB);
    Hook(3,'leave-notify-event',@LeaveCB); Hook(4,'scroll-event',@ScrollCB); Hook(5,'grab-broken-event',@GrabCB);
    Hook(6,'expose-event',@ExposeCB); Hook(7,'size-allocate',@SizeCB);
    Hook(8,'map',@MapCB); Hook(9,'unmap',@UnmapCB); Hook(10,'unrealize',@UnrealizeCB);
    FThemeSettings:=gtk_widget_get_settings(FArea);
    if FThemeSettings<>nil then FThemeSignal:=g_signal_connect_data(FThemeSettings,'notify::gtk-theme-name',@ThemeCB,Self,nil,0);
    // Observe LCL's existing GTK IM context. Do not create a second IM context
    // or feed the same hardware key twice. Final committed text arrives through UTF8KeyPress.
    if Gtk2Globals.im_context<>nil then begin
      FIMContext:=strong_ref(Gtk2Globals.im_context);
      FCommitSignal:=g_signal_connect_data(FIMContext,'commit',@CommitCB,Self,nil,0);
      FPreeditSignal:=g_signal_connect_data(FIMContext,'preedit-changed',@PreeditCB,Self,nil,0);
      FPreeditEndSignal:=g_signal_connect_data(FIMContext,'preedit-end',@PreeditEndCB,Self,nil,0)
    end;
    gtk_widget_show(FArea);
    FMapped:=gtk_widget_get_mapped(FArea); Schedule;
  except
    DetachArea;
    raise
  end;
end;

procedure TRuneEmbeddedLclControl.DetachArea;
var I:Integer;
begin
  FDestroyingWidget:=True; FMapped:=False; DropBinding;
  if FIMContext<>nil then begin
    if FCommitSignal<>0 then g_signal_handler_disconnect(FIMContext,FCommitSignal);
    FCommitSignal:=0;
    if FPreeditSignal<>0 then g_signal_handler_disconnect(FIMContext,FPreeditSignal);
    if FPreeditEndSignal<>0 then g_signal_handler_disconnect(FIMContext,FPreeditEndSignal);
    FPreeditSignal:=0;FPreeditEndSignal:=0;weak_release(FIMContext);FIMContext:=nil;
  end;
  if FThemeSignal<>0 then begin
    g_signal_handler_disconnect(FThemeSettings,FThemeSignal); FThemeSignal:=0
  end;
  FThemeSettings:=nil;
  if FArea<>nil then begin
    for I:=Low(FSignals) to High(FSignals) do
      if FSignals[I]<>0 then begin g_signal_handler_disconnect(FArea,FSignals[I]); FSignals[I]:=0 end;
    gtk_widget_destroy(FArea); FArea:=nil
  end;
end;

procedure TRuneEmbeddedLclControl.DestroyWnd;
begin CheckThread; DetachArea; inherited DestroyWnd end;
