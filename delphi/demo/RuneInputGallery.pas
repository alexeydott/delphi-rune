unit RuneInputGallery;

interface

uses
  System.Classes, FMX.Types, FMX.Controls, FMX.Forms, FMX.Layouts, FMX.Objects, FMX.StdCtrls,
  FMX.ListBox, FMX.Memo, FMX.NumberBox, FMX.DateTimeCtrls, FMX.Colors, RuneBridge, RuneEventDispatch, RuneInputs;

type
  /// <summary>Responsive designer-authored input worksheet; Rune renders and Delphi owns its values.</summary>
  TInputGalleryFrame = class(TFrame)
    inpMemo: TMemo;
    inpSlider, inpLow, inpHigh: TTrackBar;
    inpPageScroll: TVertScrollBox;
    inpRange, inpRadio: TLayout;
    inpSwitch: TSwitch;
    inpBrief, inpFull, inpRaw: TRadioButton;
    inpSearch: TComboBox;
    inpNumber: TNumberBox;
    inpDate: TDateEdit;
    inpColor: TColorPanel;
    lblInputStatus: TLabel;
    btnInputReset: TButton;
  private
    FHost: PRuneHost;
    procedure BindOne(Dispatch: TRuneDispatcher; C: TControl);
    procedure Changed(C: TControl; const Payload: string);
    procedure SetStatus(const S: string);
    procedure Defaults;
  public
    /// <summary>Reset this worksheet using the same owner path as its in-page control.</summary>
    procedure Reset;
    /// <summary>Read the FMX resource, then set the reproducible starting values of the worksheet.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Connect the live host and dispatcher on their owning thread. They must outlive the frame.</summary>
    procedure Bind(AHost: PRuneHost; ADispatch: TRuneDispatcher);
  end;

implementation

{$R *.fmx}

uses
  System.SysUtils, System.JSON, System.DateUtils, System.UITypes, RuneErrors;

constructor TInputGalleryFrame.Create(AOwner: TComponent);
begin
  inherited;
  inpPageScroll.TagString := 'rune-fmx/scroll-width';
  ConfigureRuneRange(inpRange);
  ConfigureRuneRadio(inpRadio);
  ConfigureRuneSearch(inpSearch,'Выберите место','Поиск по названию','Совпадений нет');
  Defaults;
end;

procedure TInputGalleryFrame.Defaults;
begin
  inpMemo.Text := 'Наблюдения' + sLineBreak + 'Новая строка: клавиша Enter';
  inpSlider.Value := 42; inpLow.Value := 20; inpHigh.Value := 75;
  inpBrief.IsChecked := True; inpFull.IsChecked := False; inpRaw.IsChecked := False;
  inpSwitch.IsChecked := True;
  inpSearch.ItemIndex := 1;
  inpNumber.Value := 3;
  inpDate.Date := EncodeDate(2026,12,21); inpDate.IsEmpty := False;
  inpColor.Color := $FF4C9CA6;
end;

procedure TInputGalleryFrame.SetStatus(const S: string);
var B: UTF8String;
begin
  lblInputStatus.Text := S; B := UTF8String(S);
  CheckRune('input worksheet status',rune_bridge_push_text(FHost,'lblInputStatus',PAnsiChar(B)));
end;

procedure TInputGalleryFrame.BindOne(Dispatch: TRuneDispatcher; C: TControl);
begin
  Dispatch.RegisterHandler(C.Name,'change',
    procedure(const Payload: string) begin Changed(C,Payload) end);
end;

procedure TInputGalleryFrame.Bind(AHost: PRuneHost; ADispatch: TRuneDispatcher);
begin
  FHost := AHost;
  BindOne(ADispatch, inpMemo); BindOne(ADispatch, inpSlider); BindOne(ADispatch, inpRange);
  BindOne(ADispatch, inpRadio); BindOne(ADispatch, inpSwitch); BindOne(ADispatch, inpSearch);
  BindOne(ADispatch, inpNumber); BindOne(ADispatch, inpDate); BindOne(ADispatch, inpColor);
  ADispatch.RegisterHandler(btnInputReset.Name,'press',procedure(const Payload: string) begin Reset end);
end;

procedure TInputGalleryFrame.Changed(C: TControl; const Payload: string);
var J: TJSONValue; O: TJSONObject; S, Caption: string; I: Integer; D:TDateTime;
begin
  J:=TJSONObject.ParseJSONValue(Payload,False,True);
  try
    if not (J is TJSONObject) then raise ERuneProtocolError.Create('Expected a typed input payload');
    O:=TJSONObject(J);
    if C=inpMemo then begin
      inpMemo.Text:=O.GetValue<string>('text'); Caption:='Строк в заметке: '+IntToStr(inpMemo.Lines.Count);
    end else if C=inpSlider then begin
      inpSlider.Value:=O.GetValue<Double>('value'); Caption:='Уровень: '+FloatToStr(inpSlider.Value);
    end else if C=inpRange then begin
      inpLow.Value:=O.GetValue<Double>('low'); inpHigh.Value:=O.GetValue<Double>('high');
      Caption:='Диапазон: '+FloatToStr(inpLow.Value)+' … '+FloatToStr(inpHigh.Value);
    end else if C=inpSwitch then begin
      inpSwitch.IsChecked:=O.GetValue<Boolean>('checked');
      if inpSwitch.IsChecked then Caption:='Публикация включена' else Caption:='Публикация выключена';
    end else if C=inpRadio then begin
      S:=O.GetValue<string>('selected'); inpBrief.IsChecked:=S=inpBrief.Name; inpFull.IsChecked:=S=inpFull.Name; inpRaw.IsChecked:=S=inpRaw.Name;
      if inpBrief.IsChecked then Caption:=inpBrief.Text else if inpFull.IsChecked then Caption:=inpFull.Text else Caption:=inpRaw.Text;
      Caption:='Формат: '+Caption;
    end else if C=inpSearch then begin
      S:=O.GetValue<string>('selected'); inpSearch.ItemIndex:=-1;
      for I:=0 to inpSearch.Count-1 do
        if inpSearch.ListItems[I].Name=S then begin inpSearch.ItemIndex:=I; Break end;
      if inpSearch.ItemIndex<0 then raise ERuneProtocolError.Create('Unknown sample key: '+S);
      Caption:='Место: '+inpSearch.ListItems[inpSearch.ItemIndex].Text;
    end else if C=inpNumber then begin
      inpNumber.Value:=O.GetValue<Double>('value'); Caption:='Экземпляров: '+FloatToStr(inpNumber.Value);
    end else if C=inpDate then begin
      if O.GetValue('value') is TJSONNull then begin inpDate.IsEmpty:=True;Caption:='Дата не назначена' end
      else begin
        S:=O.GetValue<string>('value');
        if (Length(S)<>10) or not TryEncodeDate(StrToInt(Copy(S,1,4)),StrToInt(Copy(S,6,2)),StrToInt(Copy(S,9,2)),D) then
          raise ERuneProtocolError.Create('Invalid ISO calendar date: '+S);
        inpDate.Date:=D; inpDate.IsEmpty:=False; Caption:='Дата: '+S;
      end;
    end else begin
      S:=O.GetValue<string>('value'); inpColor.Color:=TAlphaColor(StrToInt64('$FF'+Copy(S,2,6))); Caption:='Цвет: '+S;
    end;
    SetStatus(Caption);
  finally J.Free end;
end;

procedure TInputGalleryFrame.Reset;
var B:UTF8String;
begin
  Defaults;
  B:=UTF8String(StringReplace(inpMemo.Text,#13#10,#10,[rfReplaceAll]));
  CheckRune('reset memo',rune_bridge_push_text(FHost,'inpMemo',PAnsiChar(B)));
  SetRuneInputNumber(FHost,inpSlider.Name,inpSlider.Value);
  SetRuneInputRange(FHost,inpRange.Name,inpLow.Value,inpHigh.Value);
  SetRuneInputChoice(FHost,inpRadio.Name,inpBrief.Name);
  SetRuneInputChecked(FHost,inpSwitch.Name,inpSwitch.IsChecked);
  SetRuneInputChoice(FHost,inpSearch.Name,inpSearch.ListItems[inpSearch.ItemIndex].Name);
  SetRuneInputNumber(FHost,inpNumber.Name,inpNumber.Value);
  SetRuneInputDate(FHost,inpDate.Name,inpDate.Date);
  SetRuneInputColor(FHost,inpColor.Name,inpColor.Color);
  SetStatus('Восстановлены исходные значения');
end;

end.
