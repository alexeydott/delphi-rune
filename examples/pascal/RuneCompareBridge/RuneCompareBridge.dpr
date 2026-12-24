// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneCompareBridge;
{$APPTYPE GUI}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses System.SysUtils, System.JSON, System.IOUtils, Winapi.Windows, FMX.Forms, FMX.Platform.Win,
  RuneDemoRenderMode in '..\shared\RuneDemoRenderMode.pas',
  RuneCompareScene in '..\shared\RuneCompareScene.pas', RuneCompareTrace in '..\shared\RuneCompareTrace.pas',
  System.Classes, FmxToRuneJson, RuneBridge, RuneTheme, RuneEventDispatch;

type
  /// <summary>Ordinary public bridge API only. No private renderer or stress-scene entry points.</summary>
  TProjector = class
  private
    FHost: PRuneHost;
    FForm: TCompareForm;
  public
    constructor Create(H: PRuneHost; Form: TCompareForm);
    /// <summary>Marshal the precise field and its new text; reject every unsuccessful ABI result.</summary>
    procedure Push(Index: Integer; const NewText: string);
    /// <summary>Commit changed fills through the ordinary versioned public bridge API.</summary>
    function PushTiles(Count: Integer): Integer;
  end;

constructor TProjector.Create(H: PRuneHost; Form: TCompareForm);
begin
  inherited Create;
  FHost := H;
  FForm := Form
end;

procedure TProjector.Push(Index: Integer; const NewText: string);
var
  Id, S: UTF8String;
  Code: Integer;
begin
  Id := UTF8String(FForm.ControlId(Index));
  S := UTF8String(NewText);
  Code := rune_bridge_push_text(FHost, PAnsiChar(Id), PAnsiChar(S));
  if Code <> RUNE_OK then
    CheckRune('compare push ' + string(Id), Code);
end;

function TProjector.PushTiles(Count: Integer): Integer;
const
  MaxItems = 256;
var
  First, Limit, I: Integer;
  Json: TStringBuilder;
  Wire: UTF8String;
  Code: Integer;
begin
  Result := 0;
  First := 0;
  Json := TStringBuilder.Create;
  try
    while First < Count do
    begin
      Json.Clear;
      Json.Append('[');
      Limit := First + MaxItems;
      if Limit > Count then
        Limit := Count;
      for I := First to Limit - 1 do
      begin
        if I <> First then
          Json.Append(',');
        Json.Append('{"name":"').Append(FForm.TileId(I)).Append('","fill":"');
        if FForm.TileShowsB(I) then
          Json.Append('#39516cff"}')
        else
          Json.Append('#294562ff"}');
      end;
      Json.Append(']');
      Wire := UTF8String(Json.ToString);
      Code := rune_bridge_patch_fill(FHost, PAnsiChar(Wire));
      if Code <> RUNE_OK then
        CheckRune('compare tile fill', Code);
      Inc(Result);
      First := Limit;
    end;
  finally
    Json.Free
  end;
end;

function ExportTree(Form: TCompareForm): UTF8String;
var
  Root: TJSONObject;
  Kids: TJSONArray;
  Node: TJSONValue;
  Found: Boolean;
begin
  // The FMX form and TVertScrollBox do not expose a serialized fill.
  // Specify only their fallback backgrounds; the actual 800 label nodes,
  // responsive constraints and button come unmodified from the public exporter.
  Root := TJSONObject.ParseJSONValue(SerializeFormToRuneJson(Form, True)) as TJSONObject;
  if Root = nil then
    raise EInvalidOpException.Create('FMX fixture did not serialize to an object');
  try
    Root.AddPair('fill', '#151a22ff');
    Kids := Root.GetValue<TJSONArray>('children');
    Found := False;
    for Node in Kids do
      if Node.GetValue<string>('name') = 'BenchScroll' then
      begin
        TJSONObject(Node).AddPair('fill', '#151a22ff');
        Found := True;
        if Node.GetValue<TJSONArray>('children').Count <> CompareCells then
          raise EInvalidOpException.Create('Wrong serialized cell count');
      end;
    if not Found then
      raise EInvalidOpException.Create('BenchScroll missing from the FMX fixture');
    Result := UTF8String(Root.ToJSON);
  finally
    Root.Free
  end;
end;

procedure SetEnv(const Key, Value: string);
begin
  if Value = '' then
  begin
    if not Winapi.Windows.SetEnvironmentVariable(PChar(Key), nil) and (GetLastError <> ERROR_ENVVAR_NOT_FOUND) then
      RaiseLastOSError;
  end
  else if not Winapi.Windows.SetEnvironmentVariable(PChar(Key), PChar(Value)) then
    RaiseLastOSError;
end;

procedure Run;
var
  Opt: TCompareOptions;
  T: TCompareTrace;
  Form: TCompareForm;
  H: PRuneHost;
  D: TRuneDispatcher;
  P: TProjector;
  Title, Tree: UTF8String;
  A, B, C, Z: Int64;
  W: HWND;
  Style: LONG_PTR;
  Code: Integer;
begin
  Opt := ReadCompareOptions('bridge');
  T := TCompareTrace.Create(Opt.TracePath, 'bridge');
  try
    try
      T.Meta('build_scope', 'Delphi retained controls through production serialize and bridge load_tree; excludes DLL load and window/first paint');
      if Opt.Tiles then
        T.Meta('profile', 'tiles')
      else
        T.Meta('profile', 'labels');
      T.Meta('model_nodes', '800');
      // The optional telemetry adapter never participates in input or state.
      if Opt.TracePath = '' then
      begin
        SetEnv('RUNE_COMPARE_TRACE', '');
        SetEnv('RUNE_FMX_STRESS_TRACE', '');
        if Opt.Load then
          SetEnv('RUNE_COMPARE_INTERACTIVE', 'load')
        else
          SetEnv('RUNE_COMPARE_INTERACTIVE', 'idle');
      end
      else
      begin
        SetEnv('RUNE_COMPARE_INTERACTIVE', '');
        SetEnv('RUNE_COMPARE_TRACE', Opt.TracePath + '.render.csv');
      end;
      SetEnv('RUNE_COMPARE_RENDERER', RendererName(Opt.Renderer));
      ConfigureRuneRenderer(Opt.Renderer);
      EnableCompareDpi;
      A := CompareClock;
      Application.Initialize;
      W := ApplicationHWND;
      if W <> 0 then
      begin
        ShowWindow(W, SW_HIDE);
        Style := GetWindowLongPtr(W, GWL_EXSTYLE);
        SetWindowLongPtr(W, GWL_EXSTYLE, (Style and not LONG_PTR(WS_EX_APPWINDOW)) or WS_EX_TOOLWINDOW)
      end;
      B := CompareClock;
      T.Stage('toolkit_init', A, B);
      if Opt.BridgePath = '' then
        Opt.BridgePath := TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)), 'rune_bridge.dll'));
      if not TFile.Exists(Opt.BridgePath) then
        raise EFileNotFoundException.Create('Missing comparison DLL: ' + Opt.BridgePath);
      A := CompareClock;
      LoadBridgeLib(Opt.BridgePath);
      B := CompareClock;
      T.Stage('load_dll', A, B);

      A := CompareClock;
      Form := TCompareForm.CreateFixture(T, False, Opt.Tiles, Opt.TracePath = '', Opt.Load);
      try
        B := CompareClock;
        T.Stage('fmx_controls', A, B);
        D := TRuneDispatcher.Create(Form);
        try
          C := CompareClock;
          H := rune_host_create(@RuneEventTrampoline, D);
          if H = nil then
            raise EInvalidOpException.Create('rune_host_create failed');
          try
            Z := CompareClock;
            T.Stage('host_create', C, Z);
            // Theme must not vary with the desktop during reproducible pixel/FPS runs.
            C := CompareClock;
            SetRuneTheme(H, rtmDark);
            Z := CompareClock;
            T.Stage('theme_policy', C, Z);
            P := TProjector.Create(H, Form);
            try
              Form.Publisher := P.Push;
              Form.TilePublisher := P.PushTiles;
              C := CompareClock;
              Tree := ExportTree(Form);
              Z := CompareClock;
              T.Stage('serialize_utf8', C, Z);
              C := CompareClock;
              CheckRune('compare load tree', rune_bridge_load_tree(H, PAnsiChar(Tree)));
              Z := CompareClock;
              T.Stage('load_tree', C, Z);
              T.Build(A, Z);
              Tree := '';
              Title := UTF8String(Form.Caption);
              Code := rune_bridge_run_window(H, PAnsiChar(Title), CompareWidth, CompareHeight);
              D.CheckCallbackError;
              CheckRuneWindow(Code);
            finally
              Form.Publisher := nil;
              Form.TilePublisher := nil;
              P.Free
            end;
          finally
            rune_host_destroy(H)
          end;
        finally
          D.Free
        end;
      finally
        Form.Free
      end;
    except
      on E: Exception do
      begin
        T.Error(E.ClassName + ': ' + E.Message);
        raise
      end
    end;
  finally
    try
      T.Flush
    finally
      T.Free
    end
  end;
end;

begin
  try
    Run
  except
    on E: Exception do
    begin
      CompareFailure(E.ClassName + ': ' + E.Message);
      ExitCode := 1
    end
  end;

end.