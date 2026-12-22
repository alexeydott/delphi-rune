unit RuneEventGraphicsDemo;

interface

uses RuneBridge,RuneEventDispatch;

type
  /// <summary>Delphi-owned behavior for the Events and Graphics page.</summary>
  /// <remarks>No dropped file is opened, read, written or executed. The source remains untouched.</remarks>
  TEventGraphicsDemo=class
  private
    FHost:PRuneHost;
    FMoved,FAlternate:Boolean;
    FMarker:TRuneAnimation;
    procedure DescribeMarker;
    procedure MoveMarker(const By:string);
    procedure Draw;
    procedure FilesDropped(const Payload:string);
    procedure SetLabel(const Name:UTF8String;const Caption:string);
  public
    /// <summary>Connect the frame to a live, initialized Rune snapshot and dispatcher.</summary>
    constructor Create(Host:PRuneHost;Dispatch:TRuneDispatcher);
  end;

implementation
uses System.SysUtils,System.JSON,System.IOUtils,System.Generics.Collections,RuneEventGraphicsView,RuneErrors;

procedure TEventGraphicsDemo.SetLabel(const Name:UTF8String;const Caption:string);
var U:UTF8String;
begin U:=UTF8String(Caption);CheckRune(string(Name),rune_bridge_push_text(FHost,PAnsiChar(Name),PAnsiChar(U))) end;

procedure TEventGraphicsDemo.MoveMarker(const By:string);
var Dest:string;
begin
  CheckRune('marker',rune_bridge_set_value(FHost,'egMotion',Ord(not FMoved)));
  FMoved:=not FMoved;
  if FMoved then Dest:='справа' else Dest:='слева';
  SetLabel('egActionResult','Маркер '+Dest+' ('+By+')');
end;

procedure TEventGraphicsDemo.DescribeMarker;
const Names:array[TRuneAnimationPhase] of string=('Не запущена','Движение','Пауза','У цели','Остановлена');
var State:TRuneAnimationState;
begin
  State:=FMarker.ReadState;
  SetLabel('egActionResult',Format('%s: %.0f%%, цель %.0f%%', [Names[State.Phase],100*State.Position,100*State.Target]));
end;

procedure TEventGraphicsDemo.Draw;
var U:UTF8String;
begin
  U:=UTF8String(EventCanvasScene(not FAlternate));
  CheckRune('canvas',rune_bridge_patch_canvas(FHost,'egCanvas',PAnsiChar(U)));
  FAlternate:=not FAlternate;
  if FAlternate then SetLabel('egActionResult','Контур: закат') else SetLabel('egActionResult','Контур: утро');
end;

procedure TEventGraphicsDemo.FilesDropped(const Payload:string);
var O:TJSONValue;A:TJSONArray;
begin
  O:=TJSONObject.ParseJSONValue(Payload);
  try
    if not (O is TJSONObject) then Exit;
    if not TJSONObject(O).TryGetValue<TJSONArray>('paths',A) then Exit;
    if A.Count>0 then
      SetLabel('egDropResult',Format('Получено: %d. Первый файл: %s',[A.Count,TPath.GetFileName(A.Items[0].Value)]));
  finally O.Free end;
end;

constructor TEventGraphicsDemo.Create(Host:PRuneHost;Dispatch:TRuneDispatcher);
begin
  inherited Create;
  FHost:=Host;
  if TRuneAnimation.Supported then
  begin
    FMarker:=TRuneAnimation.Bind(Host,'egMotion');
    Dispatch.RegisterHandler('egPlay','press',
      procedure(const P:string)
      var Destination:Single;
      begin
        if FMarker.ReadState.Target>=1 then Destination:=0 else Destination:=1;
        FMarker.PlayTo(Destination,2500);FMoved:=Destination=1;DescribeMarker
      end);
    Dispatch.RegisterHandler('egPause','press',procedure(const P:string) begin FMarker.Pause;DescribeMarker end);
    Dispatch.RegisterHandler('egResume','press',procedure(const P:string) begin FMarker.Resume;DescribeMarker end);
    Dispatch.RegisterHandler('egSeek','press',procedure(const P:string) begin FMarker.Seek(0.5);DescribeMarker end);
    Dispatch.RegisterHandler('egStop','press',procedure(const P:string) begin FMarker.Stop;FMoved:=False;DescribeMarker end);
    Dispatch.RegisterHandler('egPose','press',procedure(const P:string) begin DescribeMarker end);
  end;
  Dispatch.RegisterHandler('egDrop','file_drop',procedure(const P:string) begin FilesDropped(P) end);
  Dispatch.RegisterHandler('egMove','press',procedure(const P:string) begin MoveMarker('кнопка') end);
  Dispatch.RegisterHandler('egMove','shortcut',procedure(const P:string)
    var O:TJSONValue; C:string;
    begin
      O:=TJSONObject.ParseJSONValue(P);
      try if (O is TJSONObject) and TJSONObject(O).TryGetValue<string>('chord',C) then MoveMarker(C)
      finally O.Free end;
    end);
  Dispatch.RegisterHandler('egDraw','press',procedure(const P:string) begin Draw end);
end;
end.
