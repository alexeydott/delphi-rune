program RuneControllerDemo;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFDEF MSWINDOWS}{$APPTYPE GUI}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
 {$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads,{$ENDIF}
 {$IFDEF FPC}SysUtils,Classes,{$ELSE}System.SysUtils,System.Classes,{$ENDIF}
 RuneApplication,RuneHostController;

const Tree='{"kind":"form","name":"root","w":480,"h":160,"children":['+
  '{"kind":"label","name":"Status","x":20,"y":20,"w":420,"h":42,"text":"Press the button to count"},'+
  '{"kind":"button","name":"Increment","x":20,"y":80,"w":180,"h":44,"text":"Add one"}]}';

type
  TCounter=class(TComponent)
  private FCount:Integer;
  public
    procedure Click(Sender:TObject;const Event:TRuneHostEvent);
  end;

procedure TCounter.Click(Sender:TObject;const Event:TRuneHostEvent);
begin
  Inc(FCount);
  TRuneHostController(Sender).SetText('Status','Count: '+string(IntToStr(FCount)));
end;

var A:TRuneApplication;Doc:TRuneHostController;Counter:TCounter;
begin
  A:=TRuneApplication.Create(nil);
  try
    Doc:=A.NewDocument(Tree);
    Counter:=TCounter.Create(A);
    Doc.RegisterHandler('Increment','press',Counter.Click);
    if (ParamCount=2) and (ParamStr(1)='--headless-out') then begin
      Doc.Press('Increment');
      Doc.RenderHeadlessPng(string(ParamStr(2)),480,160);
    end else A.Run(Doc,'Rune counter',480,160);
  finally A.Free end
end.
