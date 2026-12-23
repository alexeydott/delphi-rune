unit RuneObservatory;

interface

uses System.Classes, FMX.Types, FMX.Controls, FMX.Forms, FMX.Layouts, FMX.StdCtrls,
  FMX.Memo, RuneBridge, RuneEventDispatch, RuneControls, RuneRibbon, RuneRichControls;

type
  /// <summary>A Delphi-designed field station. All five interactive surfaces belong to Rune;
  /// the owner accepts readings and notes but does not execute editor text or follow URLs.</summary>
  TObservatoryFrame = class(TFrame)
    obsHeader, obsCanvas, obsChart, obsMarkdown, obsMedia, obsGraph: TLayout;
    obsScroll: TVertScrollBox;
    obsCode: TMemo;
    obsHeading, obsOutcome, obsChartTitle, obsCodeTitle, obsCodeHint, obsMarkdownTitle,
      obsMediaTitle, obsGraphTitle: TLabel;
  private
    FHost: PRuneHost;
    FRibbon: TRuneRibbon;
    FTrace: TStream;
    FClip: TRuneMediaSource;
    FDefaultCode, FAcceptedCode, FReading, FMediaProblem: string;
    FGestures: UInt64;
    FEdited, FReadOnly, FMediaEngaged, FPublishedDirty, FPublishedLock: Boolean;
    function ChartModel: TRuneRichSpec;
    function GraphModel: TRuneRichSpec;
    function MarkdownText: string;
    procedure SyncMarkdown;
    procedure Status(const Notice: string);
    procedure PublishCommands;
    procedure Reset;
    procedure OnEvent(const Id, Family, Payload: string);
    procedure Trace(const Family, Key: string; const E: TRuneRichEvent);
  public
    /// <summary>Configure actual rich FMX projection descriptors before serializing the form.
    /// The only media input is the fixed local packaged sample, not a path read from markup.</summary>
    procedure Configure(const Assets: string);
    /// <summary>Borrow the live host and dispatcher. Optional event tracing excludes editor text,
    /// URLs, media bytes, system errors and user-assigned graph names.</summary>
    procedure Bind(Host: PRuneHost; Dispatch: TRuneDispatcher; Ribbon: TRuneRibbon; TraceStream: TStream);
    /// <summary>Accept an in-memory note, change editor protection, or restore the authored
    /// example. None of these commands writes a document or starts media playback.</summary>
    procedure Command(const Id: string);
    /// <summary>Pause requested playback on leaving this worksheet. Returning never starts it.</summary>
    procedure Leave;
    /// <summary>Count committed gestures only, not owner changes or asynchronous decoder statuses.</summary>
    property Gestures: UInt64 read FGestures;
    /// <summary>The owner's accepted text; the source editor is never a script execution surface.</summary>
    property AcceptedCode: string read FAcceptedCode;
    /// <summary>Contains the exact local recording copied into the initial descriptor.</summary>
    property Clip: TRuneMediaSource read FClip;
  end;

implementation

{$R *.fmx}

uses System.SysUtils, System.JSON, System.IOUtils, System.Hash, RuneAtlasDocument, RuneControlsFmx, RuneErrors;

const
  StationUri = 'app:atlas/station/north';
  ClipFile = 'observatory-transit.mp4';
  ClipSha = '8968f5079fc9869c932c2085caccfabd5ca0640b44f11fcd3508298aaa719789';

function CodePoints(const S: string): Integer;
var I: Integer;
begin
  Result := 0; I := 1;
  while I <= Length(S) do begin
    Inc(Result);
    if (Ord(S[I]) >= $D800) and (Ord(S[I]) <= $DBFF) and (I < Length(S)) and
       (Ord(S[I+1]) >= $DC00) and (Ord(S[I+1]) <= $DFFF) then Inc(I);
    Inc(I);
  end;
end;

function CanonicalText(const S: string): string;
begin
  Result := StringReplace(StringReplace(S,#13#10,#10,[rfReplaceAll]),#13,#10,[rfReplaceAll]);
end;

function ReadingText(const Key: string): string;
begin
  if Key = '' then Exit('не выбрано');
  if Key = 'dawn' then Exit('Рассвет · 18 лк');
  if Key = 'noon' then Exit('Полдень · 76 лк');
  if Key = 'dusk' then Exit('Сумерки · 32 лк');
  raise ERuneProtocolError.Create('Unknown observation category: ' + Key);
end;

function NodeText(const Key: string): string;
begin
  if Key = 'sensor' then Exit('Датчик');
  if Key = 'filter' then Exit('Фильтр');
  if Key = 'journal' then Exit('Журнал');
  Result := 'Узел'; // a graph callback can contain an ID owned by a different producer
end;

function TObservatoryFrame.ChartModel: TRuneRichSpec;
begin
  Result := TRuneRichSpec.Chart('Свет на станции', rchartBar, [
    TRuneChartCategory.Make('dawn','Рассвет'), TRuneChartCategory.Make('noon','Полдень'),
    TRuneChartCategory.Make('dusk','Сумерки')], [
    TRuneChartSeries.Make('lux','Освещённость, лк',[18,76,32])]);
  Result.SelectedKey := 'dawn';
end;

function TObservatoryFrame.GraphModel: TRuneRichSpec;
begin
  Result := TRuneRichSpec.NodeGraph('Схема телеметрии', [
    TRuneGraphNode.Make('sensor','Датчик',-236,-67,[],[TRuneGraphPort.Make('light','Свет','number')]),
    TRuneGraphNode.Make('filter','Фильтр',-54,-29,[TRuneGraphPort.Make('input','Вход','number')],
      [TRuneGraphPort.Make('sample','Отсчёт','number')]),
    TRuneGraphNode.Make('journal','Журнал',128,8,[TRuneGraphPort.Make('value','Запись','number'),
      TRuneGraphPort.Make('raw','Сырой','number')],[])], [
    TRuneGraphEdge.Make('sensor-filter','sensor','light','filter','input'),
    TRuneGraphEdge.Make('filter-journal','filter','sample','journal','value')]);
end;

function TObservatoryFrame.MarkdownText: string;
begin
  Result := '## Станция «Север»' + #10#10 + '**Последнее показание:** ' +
    ReadingText(FReading) + '.' + #10#10 + 'В журнале: ' + IntToStr(CodePoints(FAcceptedCode)) +
    ' симв. [Карточка станции](' + StationUri + ') · ' +
    '[Внешняя справка](https://example.invalid/rune-observatory)';
end;

procedure TObservatoryFrame.Configure(const Assets: string);
var S: TRuneRichSpec; B: TBytes; Digest: THashSHA2;
begin
  obsScroll.TagString := 'rune-fmx/scroll-width';
  FReading := 'dawn';
  obsCode.WordWrap := True;
  obsCode.ReadOnly := False;
  obsCode.Text := '// Заметка наблюдателя' + #10 + 'let min_lux = 12;' + #10 + 'let station = "north";';
  FDefaultCode := CanonicalText(obsCode.Text);
  FAcceptedCode := FDefaultCode;
  ConfigureRuneRichControl(obsChart, ChartModel);
  S := TRuneRichSpec.CodeEditor('Правило выборки', FDefaultCode, 'rust');
  S.Wrap := True;
  ConfigureRuneCodeMemo(obsCode, S);
  ConfigureRuneRichControl(obsMarkdown, TRuneRichSpec.Markdown('Сводка станции', MarkdownText));
  FClip := TRuneMediaSource.Empty;
  try
    B := ReadLimited(TPath.Combine(Assets, ClipFile), 128 * 1024);
    Digest := THashSHA2.Create; Digest.Update(B);
    if SameText(Digest.HashAsString,ClipSha) then FClip := TRuneMediaSource.Mp4Bytes(B)
    else FMediaProblem := 'Локальная демозапись отличается от комплектной. Видео не открыто.';
  except
    on E: EStreamError do FMediaProblem := 'Запись недоступна: проверьте локальный MP4.';
    on E: EAtlasDocument do FMediaProblem := 'Неверный размер локальной записи.';
    on E: ERuneBridgeInputError do FMediaProblem := 'Неподдерживаемый контейнер локальной записи.';
  end;
  if FMediaProblem <> '' then obsMediaTitle.Text := FMediaProblem;
  S := TRuneRichSpec.Media('Прохождение маяка');
  S.MediaSource := FClip;
  ConfigureRuneRichControl(obsMedia, S);
  ConfigureRuneRichControl(obsGraph, GraphModel);
end;

procedure TObservatoryFrame.Status(const Notice: string);
var U: UTF8String;
begin
  if Notice = obsOutcome.Text then Exit;
  U := UTF8String(Notice);
  CheckRune('publish observatory outcome', rune_bridge_push_text(FHost,'obsOutcome',PAnsiChar(U)));
  obsOutcome.Text := Notice;
end;

procedure TObservatoryFrame.PublishCommands;
var D: TRuneRibbonModelDelta; CanCommit: Boolean;
begin
  CanCommit := FEdited and not FReadOnly;
  if (CanCommit = FPublishedDirty) and (FReadOnly = FPublishedLock) then Exit;
  D := Default(TRuneRibbonModelDelta);
  D.Fields := [rmfControls]; SetLength(D.Controls, 2);
  D.Controls[0].Id := 'obsCommit'; D.Controls[0].Delta.Fields := [rrEnabled]; D.Controls[0].Delta.Enabled := CanCommit;
  D.Controls[1].Id := 'obsReadOnly'; D.Controls[1].Delta.Fields := [rrPressed]; D.Controls[1].Delta.Pressed := FReadOnly;
  FRibbon.ApplyModel(D);
  FPublishedDirty := CanCommit; FPublishedLock := FReadOnly;
end;

procedure TObservatoryFrame.SyncMarkdown;
var S: TRuneRichState; NewSource: string;
begin
  NewSource := MarkdownText;
  S := TRuneRichControl.ReadState(FHost, obsMarkdown.Name);
  if S.Widget.Source = NewSource then Exit;
  S.Widget.Source := NewSource;
  TRuneRichControl.ApplyAt(FHost, S, [rrfSource]);
end;

procedure TObservatoryFrame.Leave;
var S: TRuneRichState;
begin
  if not FMediaEngaged then Exit;
  S := TRuneRichControl.ReadState(FHost, obsMedia.Name);
  if S.Widget.Transport = rmtPlaying then begin
    S.Widget.Transport := rmtPaused;
    TRuneRichControl.ApplyAt(FHost, S, [rrfTransport]);
  end;
  FMediaEngaged := False;
end;

procedure TObservatoryFrame.Reset;
var S: TRuneRichState;
begin
  FMediaEngaged := False;
  S := TRuneRichControl.ReadState(FHost, obsMedia.Name);
  if (S.Widget.Transport <> rmtStopped) or (S.Widget.PositionMs <> 0) then begin
    S.Widget.Transport := rmtStopped; S.Widget.PositionMs := 0;
    TRuneRichControl.ApplyAt(FHost, S, [rrfTransport,rrfPositionMs]);
  end;
  S := TRuneRichControl.ReadState(FHost, obsChart.Name);
  if S.Widget.SelectedKey <> 'dawn' then begin
    S.Widget.SelectedKey := 'dawn'; TRuneRichControl.ApplyAt(FHost, S, [rrfSelectedKey])
  end;
  S := TRuneRichControl.ReadState(FHost, obsCode.Name);
  S.Widget.Text := FDefaultCode; S.Widget.ReadOnly := False; S.Widget.Selection := TRuneCodeSelection.Make(0,0);
  TRuneRichControl.ApplyAt(FHost, S, [rrfText,rrfReadOnly,rrfSelection]);
  S := TRuneRichControl.ReadState(FHost, obsGraph.Name);
  S.Widget := GraphModel;
  TRuneRichControl.ApplyAt(FHost, S, [rrfNodes,rrfEdges,rrfSelectedNodes,rrfSelectedEdges]);
  FAcceptedCode := FDefaultCode; FEdited := False; FReadOnly := False; FReading := 'dawn';
  obsCode.ReadOnly := False; obsCode.Text := FDefaultCode;
  SyncMarkdown; PublishCommands;
  Status('Исходные показания и схема восстановлены. Запись остановлена.');
end;

procedure TObservatoryFrame.Command(const Id: string);
var S: TRuneRichState;
begin
  if Id = 'obsReset' then begin Reset; Exit end;
  if (Id <> 'obsReadOnly') and (Id <> 'obsCommit') then
    raise ERuneProtocolError.Create('Unknown observatory command: ' + Id);
  S := TRuneRichControl.ReadState(FHost, obsCode.Name);
  if Id = 'obsReadOnly' then begin
    S.Widget.ReadOnly := not S.Widget.ReadOnly;
    TRuneRichControl.ApplyAt(FHost, S, [rrfReadOnly]);
    FReadOnly := S.Widget.ReadOnly;
    obsCode.ReadOnly := FReadOnly;
    FEdited := CanonicalText(S.Widget.Text) <> FAcceptedCode;
    if FReadOnly then Status('Текст защищён от изменений.') else Status('Редактор доступен.');
  end else begin
    if S.Widget.ReadOnly or (CanonicalText(S.Widget.Text) = FAcceptedCode) then Exit;
    FAcceptedCode := CanonicalText(S.Widget.Text); FEdited := False;
    SyncMarkdown;
    Status(Format('Запись принята в этой сессии · %d симв. Файл не изменён.', [CodePoints(FAcceptedCode)]));
  end;
  PublishCommands;
end;

procedure TObservatoryFrame.Trace(const Family, Key: string; const E: TRuneRichEvent);
var J: TJSONObject; Bytes: TBytes; SafeKey: string;
begin
  if FTrace = nil then Exit;
  SafeKey := '';
  if (Key = 'sensor') or (Key = 'filter') or (Key = 'journal') or (Key = 'dawn') or
     (Key = 'noon') or (Key = 'dusk') or (Key = 'sensor-filter') or (Key = 'filter-journal') then SafeKey := Key;
  J := TJSONObject.Create;
  try
    J.AddPair('event',Family); J.AddPair('id',E.TargetId); J.AddPair('source','widget');
    J.AddPair('source_id',E.TargetId); J.AddPair('action',RuneRichActionName(E.Action)); J.AddPair('item_id',SafeKey);
    J.AddPair('generation',TJSONNumber.Create(E.Version.Generation)); J.AddPair('revision',TJSONNumber.Create(E.Version.Revision));
    if E.Action = rraStatus then J.AddPair('status',RuneMediaStatusName(E.MediaStatus));
    Bytes := TEncoding.UTF8.GetBytes(J.ToJSON + #10);
    FTrace.WriteBuffer(Bytes[0], Length(Bytes));
  finally J.Free end;
end;

procedure TObservatoryFrame.OnEvent(const Id, Family, Payload: string);
var E: TRuneRichEvent; S: TRuneRichState; Msg, Key: string;
begin
  if not TRuneRichControl.TryDecodeEvent(Id,Family,Payload,E) then
    raise ERuneProtocolError.Create('Unexpected observatory event family');
  Key := ''; Msg := '';
  case E.Kind of
    rrkChart: begin
      Key := E.Key; Msg := 'Показание: ' + ReadingText(Key); FReading := Key; SyncMarkdown;
    end;
    rrkCodeEditor: begin
      obsCode.Text := E.Text; FEdited := CanonicalText(E.Text) <> FAcceptedCode; PublishCommands;
      if FEdited then Msg := Format('Черновик изменён · %d симв. «Принять запись» сохранит его в этой сессии.',[CodePoints(E.Text)])
      else Msg := 'Текст совпадает с принятой записью.';
    end;
    rrkMarkdown: begin
      if E.Href = StationUri then Msg := 'Северная станция · координаты: 67° с. ш., 33° в. д.'
      else Msg := 'Ссылка не относится к этой станции. Переход не выполнен.';
    end;
    rrkNodeGraph:
      case E.Action of
        rraSelect: begin
          if Length(E.SelectedNodes)>0 then begin Key := E.SelectedNodes[0]; Msg := 'Выбран узел: ' + NodeText(Key) end
          else if Length(E.SelectedEdges)>0 then begin Key := E.SelectedEdges[0]; Msg := 'Выбрана связь телеметрии.' end
          else Msg := 'Выбор на схеме снят.';
        end;
        rraMove: begin
          if Length(E.Moves)>0 then begin
            Key := E.Moves[0].Key;
            Msg := Format('Узел «%s» перемещён: %.0f, %.0f.',[NodeText(Key),E.Moves[0].X,E.Moves[0].Y])
          end;
        end;
        rraViewport: Msg := Format('Вид схемы: %.0f%%.',[E.Zoom * 100]);
        rraConnect,rraDelete: begin
          S := TRuneRichControl.ReadState(FHost, obsGraph.Name);
          Msg := Format('Схема обновлена: узлов %d, связей %d.',[Length(S.Widget.Nodes),Length(S.Widget.Edges)]);
        end;
      end;
    rrkMedia:
      case E.Action of
        rraPlay: begin FMediaEngaged := True; Msg := 'Запрошено воспроизведение записи.' end;
        rraPause: Msg := 'Запрошена пауза.';
        rraStop: begin FMediaEngaged := False; Msg := 'Запись остановлена.' end;
        rraSeek: begin FMediaEngaged := True; Msg := Format('Позиция записи: %d мс.',[Int64(E.PositionMs)]) end;
        rraStatus: begin
          case E.MediaStatus of
            rmsError:
              begin
                FMediaEngaged := False;
                if E.MediaError.StartsWith('Video playback requires a GPU renderer.') then
                  Msg := 'Показ видео недоступен на CPU. Запустите Атлас с --auto или --gpu.'
                else if E.MediaError.StartsWith('No GPU video surface became available.') then
                  Msg := 'GPU для видео недоступен. Остальные инструменты работают на CPU.'
                else
                  Msg := 'Ошибка воспроизведения: ' + Copy(E.MediaError,1,120);
              end;
            rmsEnded: begin FMediaEngaged := False; Msg := 'Запись завершена.' end;
            rmsPlaying: if FMediaEngaged then Msg := 'Декодер воспроизводит запись.';
            rmsPaused: if FMediaEngaged then Msg := 'На паузе.';
          end;
        end;
      end;
  end;
  if E.Action <> rraStatus then Inc(FGestures);
  Trace(Family,Key,E);
  if Msg <> '' then Status(Msg);
end;

procedure TObservatoryFrame.Bind(Host: PRuneHost; Dispatch: TRuneDispatcher; Ribbon: TRuneRibbon; TraceStream: TStream);
  procedure RegisterRoute(Control: TControl; const Family: string);
  var Id, EventName: string;
  begin
    Id := Control.Name; EventName := Family;
    Dispatch.RegisterHandler(Id, EventName, procedure(const P: string) begin OnEvent(Id,EventName,P) end);
  end;
begin
  FHost := Host; FRibbon := Ribbon; FTrace := TraceStream;
  RegisterRoute(obsChart,'control_change'); RegisterRoute(obsCode,'control_change');
  RegisterRoute(obsMarkdown,'control_action'); RegisterRoute(obsGraph,'control_change'); RegisterRoute(obsGraph,'control_action');
  RegisterRoute(obsMedia,'control_change'); RegisterRoute(obsMedia,'control_status');
end;

end.
