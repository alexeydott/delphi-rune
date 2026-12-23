// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAtlasDocument;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.SysUtils, System.Classes, System.Generics.Collections, RuneErrors;

type
  /// <summary>A bounded, local Field Atlas document could not be read or saved.</summary>
  EAtlasDocument = class(ERuneError);

  /// <summary>One editable card. PNG is an owned static image embedded in the document.</summary>
  TAtlasCard = record
    Key, Title, Caption: string;
    Ready: Boolean;
    Png: TBytes;
  end;

  /// <summary>Delphi-owned collection with stable card keys, local files and transactional loading.</summary>
  TAtlasDocument = class
  private
    FRows: TList<TAtlasCard>;
    function GetRow(I: Integer): TAtlasCard;
    function GetCount: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    function Add(const Title: string): Integer;
    procedure Update(I: Integer; const Card: TAtlasCard);
    function Json: string;
    class function Load(const Path: string): TAtlasDocument; static;
    procedure SaveAs(const Path: string);
    property Rows[I: Integer]: TAtlasCard read GetRow; default;
    property Count: Integer read GetCount;
  end;

const
  MaxPngBytes = 2 * 1024 * 1024;
  MaxAtlasBytes = 12 * 1024 * 1024;
  MaxCards = 128;
function ReadLimited(const Path: string; Max: Integer): TBytes;
procedure ValidateAtlasPng(const Data: TBytes);

implementation

uses System.IOUtils, System.Json, System.NetEncoding, Winapi.Windows, RuneBridge;

function ReadLimited(const Path: string; Max: Integer): TBytes;
var
  S: TFileStream;
  N: Int64;
begin
  S := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    N := S.Size;
    if (N <= 0) or (N > Max) then
      raise EAtlasDocument.CreateFmt('Invalid file size (maximum %d bytes).', [Max]);
    SetLength(Result, Integer(N));
    S.ReadBuffer(Result[0], N);
  finally
    S.Free
  end;
end;

procedure ValidateAtlasPng(const Data: TBytes);
begin
  if (Length(Data) = 0) or (Length(Data) > MaxPngBytes) then
    raise EAtlasDocument.Create('Choose a nonempty PNG of at most 2 MiB.');
  if rune_bridge_validate_png(@Data[0], Length(Data)) <> RUNE_OK then
    raise EAtlasDocument.Create('Unsupported or damaged PNG. Use a static PNG up to 2 MiB and 2,097,152 pixels (maximum side 4096).');
end;

function Field(O: TJSONObject; const Name: string; K: TClass): TJSONValue;
var
  Pair: TJSONPair;
  Hits: Integer;
begin
  Result := nil;
  Hits := 0;
  for Pair in O do
    if Pair.JsonString.Value = Name then
    begin
      Inc(Hits);
      Result := Pair.JsonValue
    end;
  if (Hits <> 1) or (Result = nil) or (not Result.InheritsFrom(K)) then
    raise EAtlasDocument.Create('Invalid or missing field: ' + Name);
end;

procedure CheckText(const S: string; Max: Integer; Required: Boolean);
var
  C: Char;
begin
  if (Required and (Trim(S) = '')) or (Length(S) > Max) then
    raise EAtlasDocument.CreateFmt('Invalid text length (maximum %d).', [Max]);
  for C in S do
    if Ord(C) < 32 then
      raise EAtlasDocument.Create('Single-line text must not contain control characters.');
end;

procedure CheckCard(const C: TAtlasCard);
begin
  CheckText(C.Key, 80, True);
  CheckText(C.Title, 100, True);
  CheckText(C.Caption, 240, False);
end;

constructor TAtlasDocument.Create;
begin
  inherited;
  FRows := TList<TAtlasCard>.Create;
end;

destructor TAtlasDocument.Destroy;
begin
  FRows.Free;
  inherited;
end;

function TAtlasDocument.GetCount: Integer;
begin
  Result := FRows.Count;
end;

function TAtlasDocument.GetRow(I: Integer): TAtlasCard;
begin
  Result := FRows[I];
end;

function TAtlasDocument.Add(const Title: string): Integer;
var
  C: TAtlasCard;
begin
  if Count >= MaxCards then
    raise EAtlasDocument.Create('Maximum 128 cards per atlas.');
  C := Default (TAtlasCard);
  C.Key := TGUID.NewGuid.ToString;
  C.Title := Title;
  CheckCard(C);
  Result := FRows.Add(C);
end;

procedure TAtlasDocument.Update(I: Integer; const Card: TAtlasCard);
begin
  CheckCard(Card);
  if Card.Key <> Rows[I].Key then
    raise EAtlasDocument.Create('A card key cannot change.');
  FRows[I] := Card;
end;

function TAtlasDocument.Json: string;
var
  Root, Obj: TJSONObject;
  A: TJSONArray;
  C: TAtlasCard;
  Estimated: Int64;
begin
  if (Count < 1) or (Count > MaxCards) then
    raise EAtlasDocument.Create('Expected 1..128 cards.');
  Estimated := 0;
  for C in FRows do
  begin
    Inc(Estimated, ((Length(C.Png) + 2) div 3) * 4);
    if Estimated > MaxAtlasBytes then
      raise EAtlasDocument.Create('Atlas is too large to save (12 MiB).');
  end;
  Root := TJSONObject.Create;
  try
    Root.AddPair('format', 'rune-field-atlas');
    Root.AddPair('version', TJSONNumber.Create(1));
    A := TJSONArray.Create;
    Root.AddPair('cards', A);
    for C in FRows do
    begin
      Obj := TJSONObject.Create;
      A.AddElement(Obj);
      Obj.AddPair('key', C.Key);
      Obj.AddPair('title', C.Title);
      Obj.AddPair('caption', TJSONString.Create(C.Caption));
      Obj.AddPair('ready', TJSONBool.Create(C.Ready));
      Obj.AddPair('png', TJSONString.Create(TNetEncoding.Base64String.EncodeBytesToString(C.Png)));
    end;
    Result := Root.ToJSON;
  finally
    Root.Free
  end;
end;

class function TAtlasDocument.Load(const Path: string): TAtlasDocument;
var
  Bytes: TBytes;
  Text, S: string;
  V, E: TJSONValue;
  Root, O: TJSONObject;
  A: TJSONArray;
  C, Existing: TAtlasCard;
  Skip: Integer;
begin
  Bytes := ReadLimited(Path, MaxAtlasBytes);
  Skip := 0;
  if (Length(Bytes) >= 3) and (Bytes[0] = $EF) and (Bytes[1] = $BB) and (Bytes[2] = $BF) then
    Skip := 3;
  if (Length(Bytes) = Skip) or (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, PAnsiChar(@Bytes[Skip]), Length(Bytes) - Skip, nil, 0) = 0) then
    raise EAtlasDocument.Create('Atlas is not UTF-8.');
  Text := TEncoding.UTF8.GetString(Bytes, Skip, Length(Bytes) - Skip);
  V := TJSONObject.ParseJSONValue(Text, True, True);
  try
    if not(V is TJSONObject) then
      raise EAtlasDocument.Create('Invalid atlas document.');
    Root := TJSONObject(V);
    if (Field(Root, 'format', TJSONString).Value <> 'rune-field-atlas') or (Field(Root, 'version', TJSONNumber).Value <> '1') then
      raise EAtlasDocument.Create('Unsupported atlas format or version.');
    A := TJSONArray(Field(Root, 'cards', TJSONArray));
    if (A.Count < 1) or (A.Count > MaxCards) then
      raise EAtlasDocument.Create('Expected 1..128 cards.');
    Result := TAtlasDocument.Create;
    try
      for E in A do
      begin
        if not(E is TJSONObject) then
          raise EAtlasDocument.Create('Invalid card.');
        O := TJSONObject(E);
        C := Default (TAtlasCard);
        C.Key := Field(O, 'key', TJSONString).Value;
        C.Title := Field(O, 'title', TJSONString).Value;
        C.Caption := Field(O, 'caption', TJSONString).Value;
        C.Ready := TJSONBool(Field(O, 'ready', TJSONBool)).AsBoolean;
        CheckCard(C);
        for Existing in Result.FRows do
          if Existing.Key = C.Key then
            raise EAtlasDocument.Create('Duplicate card key.');
        S := Field(O, 'png', TJSONString).Value;
        if S <> '' then
        begin
          if Length(S) > ((MaxPngBytes + 2) div 3) * 4 then
            raise EAtlasDocument.Create('Embedded image is too large.');
          C.Png := TNetEncoding.Base64String.DecodeStringToBytes(S);
          if TNetEncoding.Base64String.EncodeBytesToString(C.Png) <> S then
            raise EAtlasDocument.Create('Invalid base64 image.');
          ValidateAtlasPng(C.Png);
        end;
        Result.FRows.Add(C);
      end;
    except
      Result.Free;
      raise
    end;
  finally
    V.Free
  end;
end;

procedure TAtlasDocument.SaveAs(const Path: string);
var
  Temp, Dest: string;
  Bytes: TBytes;
  H: THandle;
  Written: DWORD;
begin
  Dest := TPath.GetFullPath(Path);
  Bytes := TEncoding.UTF8.GetBytes(Json);
  if Length(Bytes) > MaxAtlasBytes then
    raise EAtlasDocument.Create('Atlas is too large (12 MiB).');
  Temp := TPath.Combine(ExtractFilePath(Dest), '.field-atlas-' + TGUID.NewGuid.ToString + '.tmp');
  H := CreateFile(PChar(Temp), GENERIC_WRITE, 0, nil, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  if H = INVALID_HANDLE_VALUE then
    RaiseLastOSError;
  try
    try
      if not WriteFile(H, Bytes[0], Length(Bytes), Written, nil) then
        RaiseLastOSError;
      if Written <> DWORD(Length(Bytes)) then
        raise EAtlasDocument.Create('Incomplete write.');
      if not FlushFileBuffers(H) then
        RaiseLastOSError;
    finally
      CloseHandle(H)
    end;
    if not MoveFileEx(PChar(Temp), PChar(Dest), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      RaiseLastOSError;
  finally
    if TFile.Exists(Temp) then
      Winapi.Windows.DeleteFile(PChar(Temp));
  end;
end;

end.
