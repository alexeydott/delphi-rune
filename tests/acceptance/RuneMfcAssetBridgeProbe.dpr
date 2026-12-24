// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneMfcAssetBridgeProbe;
// Independent public-API/pixel regression. Run via verify_mfc_asset_bridge.py.
// All input is synthetic and owned by this test; no resource search or display.
{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads, cwstring, {$ENDIF}SysUtils, Classes, {$ELSE}System.SysUtils, System.Classes, {$ENDIF}
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}RuneFpcFloatEnv, {$ENDIF}
  RuneBridge, RuneRibbon, RuneMfcRibbonImport, RuneMfcRibbonAssets, RuneMfcDigest;

const
  SourcePin = 'e46dacf512184ae17ebe2cb59ac0d17dd29de458a131b89e7fe2c616d18b54d7';
  GalleryId = 'mfc_c1_p1_e1';
  ButtonId = 'mfc_c1_p1_e2';
  CategoryPath = 'AFX_RIBBON/RIBBON_BAR[1]/CATEGORIES[1]/CATEGORY[1]';
  OccBase = CategoryPath + '/PANELS[1]/PANEL[1]/ELEMENTS[1]/ELEMENT';
  WarmHex = '89504e470d0a1a0a0000000d49484452000000080000000808020000004b6d29dc0000002c49444154789c63f8b7230582feeaaa411084cb8055142a81290a64336015454860dac4805514613909ae02007bc36ed5199d4b210000000049454e44ae426082';
  CoolEqual =
    '89504e470d0a1a0a0000000d49484452000000080000000808020000004b6d29dc0000002c49444154789c63483af30e8244f2ee401084cb8055142a81290a64336015454860dac4805514613909ae0200e2b570bd6c3286430000000049454e44ae426082';
  CoolDifferent =
    '89504e470d0a1a0a0000000d494844520000000d0000000908020000006618313d0000002e49444154789c63483af30e8244f2ee4010561106621441d511540452478c22209b8118455075c478856180fc0b008509cc7f48fa49800000000049454e44ae426082';

type
  TProvider = class
    Warm, Cool: TBytes;
    Unknown, ResolvedGallery, ResolvedButton: Integer;
    function Resolve(const Q: TMfcRibbonAssetRequest; out A: TMfcRibbonAssets): Boolean;
  end;

procedure Check(B: Boolean; const S: string);
begin
  if not B then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF})
end;

function Identical(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)))
end;

function Bytes(const S: string): TBytes;
var
  J: Integer;
begin
  Result := nil;
  SetLength(Result, Length(S) div 2);
  for J := 0 to High(Result) do
    Result[J] := Byte({$IFDEF FPC}StrToInt(UTF8Encode('$' + Copy(S, 2 * J + 1, 2))){$ELSE}StrToInt('$' + Copy(S, 2 * J + 1, 2)){$ENDIF})
end;

function TProvider.Resolve(const Q: TMfcRibbonAssetRequest; out A: TMfcRibbonAssets): Boolean;
begin
  Result := False;
  A := nil;
  if Q.SourceSHA256 <> SourcePin then
  begin
    Inc(Unknown);
    Exit
  end;
  if (Q.ControlId = GalleryId) and (Q.Occurrence = OccBase + '[1]') and (Q.ResourcePath = OccBase + '[1]/IMAGE[1]') and (Q.Use = mrauGalleryTiles) and (Q.ResourceName = 'IDB_TILES') and
    (Q.ResourceValue = '164') and (Q.Index = -1) and (Q.CellWidth = 32) and (Q.CellHeight = 32) then
  begin
    Inc(ResolvedGallery);
    SetLength(A, 2);
    A[0].Key := 'warm';
    A[0].Caption := 'Warm stripe';
    A[0].Tag := 'warm-tag';
    A[0].GroupKey := 'local';
    A[0].GroupCaption := 'Synthetic owner colors';
    A[0].Png := Warm;
    A[1] := A[0];
    A[1].Key := 'cool';
    A[1].Caption := 'Cool stripe';
    A[1].Tag := 'cool-tag';
    A[1].Png := Cool;
    Result := True
  end
  else if (Q.ControlId = ButtonId) and (Q.Occurrence = OccBase + '[2]') and (Q.ResourcePath = CategoryPath + '/IMAGE_SMALL[1]') and (Q.Use = mrauSmallCommand) and (Q.ResourceName = 'IDB_COMMANDS') and
    (Q.ResourceValue = '17') and (Q.Index = 0) then
  begin
    Inc(ResolvedButton);
    SetLength(A, 1);
    A[0].Png := Cool;
    Result := True
  end
  else
    raise Exception.Create('Unexpected resource request for known source')
end;

function Utf8Bytes(const S: UTF8String): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S))
end;

procedure CheckAsset(const B: TBytes; W, H: Byte; const Pin: string);
begin
  Check((Length(B) >= 33) and (B[16] = 0) and (B[17] = 0) and (B[18] = 0) and (B[19] = W) and (B[20] = 0) and (B[21] = 0) and (B[22] = 0) and (B[23] = H) and (MfcSHA256(B) = Pin),
    'owner PNG dimensions or exact bytes changed')
end;

procedure HostEvent(Ctx: Pointer; Node, Kind, Payload: PAnsiChar); cdecl;
begin
  if Ctx <> nil then
    Inc(PInteger(Ctx)^)
end;

procedure SavePng(H: PRuneHost; const Name: string);
var
  U: UTF8String;
begin
  U := UTF8Encode(Name);
  Check(rune_bridge_render_headless_png(H, 1120, 300, PAnsiChar(U)) = 0, 'render ' + Name)
end;

procedure Run(const Path, OutDir: string);
var
  H: PRuneHost;
  R: TRuneRibbon;
  P: TProvider;
  FS: TFileStream;
  M, XStream: TMemoryStream;
  V: TMfcRibbonResult;
  C, B: TRuneRibbonControl;
  J, I, Events: Integer;
  Skip: Byte;
  CaseName, Expected: string;
  X: UTF8String;
begin
  Events := 0;
  H := rune_host_create(@HostEvent, @Events);
  Check(H <> nil, 'create');
  try
    TRuneRibbon.PrepareStandalone(H, 'tools', 1120, 300);
    R := TRuneRibbon.Create(H, 'tools');
    try
      P := TProvider.Create;
      try
        M := TMemoryStream.Create;
        try
          FS := TFileStream.Create({$IFDEF FPC}UTF8Encode(Path){$ELSE}Path{$ENDIF}, fmOpenRead);
          try
            M.CopyFrom(FS, 0)
          finally
            FS.Free
          end;
          for J := 0 to 1 do
          begin
            P.Warm := Bytes(WarmHex);
            if J = 0 then
            begin
              P.Cool := Bytes(CoolEqual);
              CaseName := 'equal';
              Expected := '36f5cabaff9d245e7315ab99da9d5559e1a663a4ac7f1a001525658b016d939a'
            end
            else
            begin
              P.Cool := Bytes(CoolDifferent);
              CaseName := 'different';
              Expected := '78b6deea88bdd6d43f22920d2aeb7720489748419765f210754bdc86f5afff12'
            end;
            CheckAsset(P.Warm, 8, 8, 'e20397f54858b9c5d4b2c068ec2bb0f21c6ea67aec125cc128e42c772349dcc4');
            if J = 0 then
              CheckAsset(P.Cool, 8, 8, '021464562c26233daff19213a59b758014c290c7d91c00d92daa8ed82cbb1d0c')
            else
              CheckAsset(P.Cool, 13, 9, '934b0c811cb9700a1104815b305522e023da47a52818e5d1096ca376f1d4cc59');
            M.Position := 0;
            V := ConvertMfcRibbonStream(M, False, P.Resolve);
            Check(MfcSHA256(Utf8Bytes(V.RibbonXml)) = Expected, 'actual XML differs from original resolver fixture');
            Check((M.Position = M.Size) and (V.Nodes = 7) and (P.ResolvedGallery = J + 1) and (P.ResolvedButton = J + 1) and (Pos(UTF8String(Expected), V.ReportJson) > 0), 'conversion identity/uses');
            if J = 0 then
              R.LoadXml(UTF8ToString(V.RibbonXml))
            else
            begin
              X := V.RibbonXml;
              XStream := TMemoryStream.Create;
              try
                XStream.WriteBuffer(X[1], Length(X));
                XStream.Position := 0;
                R.LoadXml(XStream)
              finally
                XStream.Free
              end
            end;
            C := R.ReadControl(GalleryId);
            B := R.ReadControl(ButtonId);
            Check(C.HasCollection and C.Collection.InlineMode and (C.Collection.ResourceRef = '164') and (C.Tag = '20') and (B.Tag = '21'), 'control identity');
            Check((Length(C.Collection.Groups) = 1) and (C.Collection.Groups[0].Id = GalleryId + '_ag_local') and (C.Collection.Groups[0].LabelText = 'Synthetic owner colors') and
              (Length(C.Collection.Entries) = 2), 'gallery grouping');
            for I := 0 to 1 do
              Check((C.Collection.Entries[I].GroupId = C.Collection.Groups[0].Id) and (C.Collection.Entries[I].Icon.Kind = rikPng), 'icon/group type');
            Check((C.Collection.Entries[0].Id = GalleryId + '_asset_warm') and (C.Collection.Entries[0].LabelText = 'Warm stripe') and (C.Collection.Entries[0].Tag = 'warm-tag') and
              Identical(C.Collection.Entries[0].Icon.PngBytes, P.Warm), 'warm readback');
            Check((C.Collection.Entries[1].Id = GalleryId + '_asset_cool') and (C.Collection.Entries[1].LabelText = 'Cool stripe') and (C.Collection.Entries[1].Tag = 'cool-tag') and
              Identical(C.Collection.Entries[1].Icon.PngBytes, P.Cool), 'cool readback');
            Check((B.Icon.Kind = rikPng) and Identical(B.Icon.PngBytes, P.Cool), 'duplicate reference');
            SavePng(H, OutDir + CaseName + '-before.png');
            R.SetPngIcon(ButtonId, P.Warm);
            SavePng(H, OutDir + CaseName + '-after.png');
            Check(Identical(R.ReadControl(ButtonId).Icon.PngBytes, P.Warm) and Identical(R.ReadControl(GalleryId).Collection.Entries[1].Icon.PngBytes, P.Cool), 'isolated command patch');
          end;
          M.Position := 0;
          V := ConvertMfcRibbonStream(M);
          R.LoadXml(UTF8ToString(V.RibbonXml));
          Check((Length(R.ReadControl(GalleryId).Collection.Entries) = 0) and (R.ReadControl(GalleryId).Collection.ResourceRef = '164') and (R.ReadControl(ButtonId).Icon.Kind = rikNone) and
            (Pos('imagePng', UTF8ToString(V.RibbonXml)) = 0), 'no resolver fabricated artwork');
          M.Position := M.Size;
          Skip := 32;
          M.WriteBuffer(Skip, 1);
          M.Position := 0;
          V := ConvertMfcRibbonStream(M, False, P.Resolve);
          R.LoadXml(UTF8ToString(V.RibbonXml));
          Check((P.Unknown = 2) and (Length(R.ReadControl(GalleryId).Collection.Entries) = 0) and (R.ReadControl(ButtonId).Icon.Kind = rikNone), 'same IDs different file fabricated artwork');
          Check(Events = 0, 'owner updates echoed events');
          Writeln('PASS: typed Pascal source, resolver, XML, readback, both PNG sets, mutation, absent/mismatched owner; no callbacks');
        finally
          M.Free
        end;
      finally
        P.Free
      end;
    finally
      R.Free
    end
  finally
    rune_host_destroy(H)
  end
end;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}var
  E: TRuneFpcFloatEnvironment; {$ENDIF}

begin
  try
    Check(ParamCount = 3, 'args: absolute-library source output-dir');
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}E := EnterRuneFpcFloatEnvironment;
    try {$ENDIF}
      Check(LoadBridgeLib(ParamStr(1)) = 0, 'library');
      Check(ExpandFileName(RuneBridgeLoadedPath) = ExpandFileName(ParamStr(1)), 'explicit library mismatch');
      Run(ParamStr(2), IncludeTrailingPathDelimiter(ParamStr(3)));
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)} finally
      LeaveRuneFpcFloatEnvironment(E)
    end; {$ENDIF}
  except
    on Err: Exception do
    begin
      Writeln(Err.ClassName, ': ', Err.Message);
      ExitCode := 1
    end
  end

end.
