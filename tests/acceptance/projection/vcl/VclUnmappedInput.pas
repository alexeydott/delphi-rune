unit VclUnmappedInput;

interface

uses System.JSON, Vcl.Forms, Vcl.Controls, RuneProjection;

{ Receives the same known-good, prepared six-class fixture as the click checks. }
procedure AuditUnmappedVclInput(Results: TJSONObject; Form: TForm; const Controls: array of TControl;
  Mode: TRuneProjectionMode);

implementation

uses System.Classes, System.SysUtils, System.Types, System.TypInfo, Vcl.StdCtrls, Vcl.ExtCtrls,
  RuneErrors, RuneHostController, VclToRuneJson;

type
  THandlers = class
    Calls: Integer;
    procedure Notify(Sender: TObject);
    procedure Mouse(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer);
    procedure Move(Sender: TObject; Shift: TShiftState; X,Y: Integer);
    procedure Activate(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y,HitTest: Integer; var Response: TMouseActivate);
    procedure Wheel(Sender: TObject; Shift: TShiftState; Delta: Integer; Pos: TPoint; var Handled: Boolean);
    procedure WheelDir(Sender: TObject; Shift: TShiftState; Pos: TPoint; var Handled: Boolean);
    procedure Drop(Sender,Source: TObject; X,Y: Integer);
    procedure Over(Sender,Source: TObject; X,Y: Integer; State: TDragState; var Accept: Boolean);
    procedure StartDrag(Sender: TObject; var Obj: TDragObject);
    procedure StartDock(Sender: TObject; var Obj: TDragDockObject);
    procedure DockDrop(Sender: TObject; Obj: TDragDockObject; X,Y: Integer);
    procedure DockOver(Sender: TObject; Obj: TDragDockObject; X,Y: Integer; State: TDragState; var Accept: Boolean);
    procedure Site(Sender: TObject; Client: TControl; var Rect: TRect; Pos: TPoint; var CanDock: Boolean);
    procedure Undock(Sender: TObject; Client: TControl; Target: TWinControl; var Allow: Boolean);
    function MethodFor(Info: PPropInfo): TMethod;
  end;

procedure THandlers.Notify(Sender: TObject); begin Inc(Calls) end;
procedure THandlers.Mouse(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y: Integer); begin Inc(Calls) end;
procedure THandlers.Move(Sender: TObject; Shift: TShiftState; X,Y: Integer); begin Inc(Calls) end;
procedure THandlers.Activate(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X,Y,HitTest: Integer; var Response: TMouseActivate); begin Inc(Calls) end;
procedure THandlers.Wheel(Sender: TObject; Shift: TShiftState; Delta: Integer; Pos: TPoint; var Handled: Boolean); begin Inc(Calls) end;
procedure THandlers.WheelDir(Sender: TObject; Shift: TShiftState; Pos: TPoint; var Handled: Boolean); begin Inc(Calls) end;
procedure THandlers.Drop(Sender,Source: TObject; X,Y: Integer); begin Inc(Calls) end;
procedure THandlers.Over(Sender,Source: TObject; X,Y: Integer; State: TDragState; var Accept: Boolean); begin Inc(Calls) end;
procedure THandlers.StartDrag(Sender: TObject; var Obj: TDragObject); begin Inc(Calls) end;
procedure THandlers.StartDock(Sender: TObject; var Obj: TDragDockObject); begin Inc(Calls) end;
procedure THandlers.DockDrop(Sender: TObject; Obj: TDragDockObject; X,Y: Integer); begin Inc(Calls) end;
procedure THandlers.DockOver(Sender: TObject; Obj: TDragDockObject; X,Y: Integer; State: TDragState; var Accept: Boolean); begin Inc(Calls) end;
procedure THandlers.Site(Sender: TObject; Client: TControl; var Rect: TRect; Pos: TPoint; var CanDock: Boolean); begin Inc(Calls) end;
procedure THandlers.Undock(Sender: TObject; Client: TControl; Target: TWinControl; var Allow: Boolean); begin Inc(Calls) end;

function THandlers.MethodFor(Info: PPropInfo): TMethod;
var
  T: PTypeInfo; N: TNotifyEvent; M: TMouseEvent; MM: TMouseMoveEvent; A: TMouseActivateEvent;
  W: TMouseWheelEvent; WD: TMouseWheelUpDownEvent; DD: TDragDropEvent; DE: TEndDragEvent; DOv: TDragOverEvent;
  DS: TStartDragEvent; SD: TStartDockEvent; Dk: TDockDropEvent; Dko: TDockOverEvent;
  S: TGetSiteInfoEvent; U: TUnDockEvent;
begin
  T := Info.PropType^;
  if T = TypeInfo(TNotifyEvent) then begin N := Notify; Exit(TMethod(N)) end;
  if T = TypeInfo(TMouseEvent) then begin M := Mouse; Exit(TMethod(M)) end;
  if T = TypeInfo(TMouseMoveEvent) then begin MM := Move; Exit(TMethod(MM)) end;
  if T = TypeInfo(TMouseActivateEvent) then begin A := Activate; Exit(TMethod(A)) end;
  if T = TypeInfo(TMouseWheelEvent) then begin W := Wheel; Exit(TMethod(W)) end;
  if T = TypeInfo(TMouseWheelUpDownEvent) then begin WD := WheelDir; Exit(TMethod(WD)) end;
  if T = TypeInfo(TDragDropEvent) then begin DD := Drop; Exit(TMethod(DD)) end;
  if T = TypeInfo(TEndDragEvent) then begin DE := Drop; Exit(TMethod(DE)) end;
  if T = TypeInfo(TDragOverEvent) then begin DOv := Over; Exit(TMethod(DOv)) end;
  if T = TypeInfo(TStartDragEvent) then begin DS := StartDrag; Exit(TMethod(DS)) end;
  if T = TypeInfo(TStartDockEvent) then begin SD := StartDock; Exit(TMethod(SD)) end;
  if T = TypeInfo(TDockDropEvent) then begin Dk := DockDrop; Exit(TMethod(Dk)) end;
  if T = TypeInfo(TDockOverEvent) then begin Dko := DockOver; Exit(TMethod(Dko)) end;
  if T = TypeInfo(TGetSiteInfoEvent) then begin S := Site; Exit(TMethod(S)) end;
  if T = TypeInfo(TUnDockEvent) then begin U := Undock; Exit(TMethod(U)) end;
  raise Exception.Create('Unknown published input event type: ' + string(Info.Name));
end;

procedure AuditUnmappedVclInput(Results: TJSONObject; Form: TForm; const Controls: array of TControl;
  Mode: TRuneProjectionMode);
var
  H: THandlers; C: TControl; Name,Prefix: string; I,Count,Surveyed: Integer; L: PPropList;
  Props: TStringList; Plain: TVclRuneProjection; Edit: TEdit; Panel: TPanel;

  procedure Check(const Key: string; Ok: Boolean);
  begin Results.AddPair(Prefix+Key,TJSONBool.Create(Ok)) end;

  function Path(Control: TControl): string;
  var J: Integer;
  begin
    if Control=Form then Exit('root');
    for J:=0 to Control.Parent.ControlCount-1 do
      if Control.Parent.Controls[J]=Control then Exit(Path(Control.Parent)+'/'+IntToStr(J));
    raise Exception.Create('Invalid fixture parent');
  end;

  procedure AssignedProperty(Control: TControl; Info: PPropInfo);
  var Before: TMethod; Pr: TVclRuneProjection; D: TRuneProjectionDiagnostic; N: string; Exact,Rejected: Boolean;
  begin
    N:=string(Info.Name);Before:=GetMethodProp(Control,Info);
    SetMethodProp(Control,Info,H.MethodFor(Info));
    try
      Pr:=TVclRuneProjection.CreateProjection(Form,'',Mode);
      try
        Exact:=Pr.DiagnosticCount=1;
        if Exact then begin
          D:=Pr.Diagnostics[0];Exact:=(D.Code='unsupported-behavior') and (D.SourceClass=Control.ClassName)
            and (D.PropertyName=N) and (D.Path=Path(Control));
        end;
        Rejected:=False;
        try Pr.ToJson except on ERuneSerializationError do Rejected:=True end;
        Check(Control.ClassName+'.'+N,Exact and Rejected);
      finally Pr.Free end;
    finally SetMethodProp(Control,Info,Before) end;
  end;

  function Change(const Value: string): TRuneProjectionDecision;
  var E: TRuneHostEvent;
  begin
    E.ControlId:=Edit.Name;E.Kind:='change';E.Payload:='{"text":"'+Value+'"}';Result:=Plain.DispatchHostEvent(E);
  end;

begin
  if Mode=rpmFixed then Prefix:='fixed unmapped: ' else Prefix:='responsive unmapped: ';
  H:=THandlers.Create;Props:=TStringList.Create;
  try
    Props.Sorted:=True;Props.Duplicates:=dupIgnore;Surveyed:=0;
    for C in Controls do begin
      Count:=GetPropList(C.ClassInfo,[tkMethod],nil);GetMem(L,Count*SizeOf(Pointer));
      try
        GetPropList(C.ClassInfo,[tkMethod],L);
        for I:=0 to Count-1 do begin
          Name:=string(L^[I]^.Name);
          if Name.StartsWith('OnMouse') or Name.Contains('Drag') or Name.Contains('Dock') or (Name='OnGetSiteInfo') then begin
            AssignedProperty(C,L^[I]);Props.Add(Name);Inc(Surveyed);
          end;
        end;
      finally FreeMem(L) end;
    end;
    Check('real RAD23 mouse and drag properties surveyed',(Props.Count>=19) and (Surveyed>=81));
    Check('preflight did not invoke handlers',H.Calls=0);
    Edit:=TEdit(Form.FindComponent('Draft'));Panel:=TPanel(Form.FindComponent('Body'));
    Plain:=TVclRuneProjection.CreateProjection(Form,'',Mode);
    try
      Edit.OnMouseDown:=H.Mouse;
      try Check('late target mouse down blocks edit',(Change('blocked')=rpdRejected) and (Edit.Text='initial'))
      finally Edit.OnMouseDown:=nil end;
      Panel.OnDragOver:=H.Over;
      try Check('late ancestor drag over blocks edit',(Change('blocked')=rpdRejected) and (Edit.Text='initial'))
      finally Panel.OnDragOver:=nil end;
      Form.OnMouseWheel:=H.Wheel;
      try Check('late root wheel blocks edit',(Change('blocked')=rpdRejected) and (Edit.Text='initial'))
      finally Form.OnMouseWheel:=nil end;
      { A no-op target change checks recovery without firing the good fixture's OnChange. }
      Check('removing the unsupported callbacks restores the valid route',(Change('initial')=rpdHandled) and
        (Edit.Text='initial') and (H.Calls=0));
    finally Plain.Free end;
  finally Props.Free;H.Free end;
end;

end.
