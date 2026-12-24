// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMfcXml;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$H+}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  SysUtils, Generics.Collections,
{$ELSE}
  System.SysUtils, System.Generics.Collections,
{$ENDIF}
  RuneErrors;

type
  /// <summary>A malformed, out-of-budget or unsupported MFC XML resource.</summary>
  EMfcXmlError = class(ERuneError);

  /// <summary>Owned immutable element in an unqualified AFX_RIBBON tree. Free only the root.</summary>
  TMfcNode = class
  private
    FName, FText: UnicodeString;
    FParent: TMfcNode;
    FOrdinal, FCount, FTextLen: Integer;
    FChildren: array of TMfcNode;
    FNextOrdinal: TDictionary<UnicodeString, Integer>;
    function ChildAt(Index: Integer): TMfcNode;
    procedure Adopt(Child: TMfcNode);
    procedure AppendText(P: PWideChar; N: Integer);
    procedure Seal;
  public
    /// <summary>Free this element and its owned subtree.</summary>
    destructor Destroy; override;
    /// <summary>Case-sensitive local element name, never a qualified name.</summary>
    property Name: UnicodeString read FName;
    /// <summary>XML character data before the first child element, like ElementTree.text.</summary>
    property Text: UnicodeString read FText;
    /// <summary>Borrowed parent, or nil for the root.</summary>
    property Parent: TMfcNode read FParent;
    /// <summary>One-based index among same-name siblings; zero for the root.</summary>
    property Ordinal: Integer read FOrdinal;
    /// <summary>Number of immediate element children (the source order is preserved).</summary>
    property Count: Integer read FCount;
    /// <summary>Borrowed zero-based child, not owned by the caller.</summary>
    property Children[Index: Integer]: TMfcNode read ChildAt; default;
    /// <summary>First match for slash-separated direct element names, or nil. Not an XPath evaluator.</summary>
    function Find(const Path: UnicodeString): TMfcNode;
    /// <summary>Trimmed leading text at Path or Fallback if absent/blank.</summary>
    function Value(const Path: UnicodeString; const Fallback: UnicodeString = ''): UnicodeString;
    /// <summary>Bounded diagnostic path with same-name ordinals, computed only on demand.</summary>
    function Location: UnicodeString;
  end;

  /// <summary>Parse original UTF-8/UTF-16 XML bytes, rejecting DTDs, external resources, namespaces
  /// and inputs above 4 MiB, 80000 elements, depth 96, 64-character names or 32 attributes.
  /// Requires exactly one direct RIBBON_BAR in AFX_RIBBON. Result is owned by the caller.
  /// On FPC/Linux the system libexpat.so.1 is loaded on demand; absence or missing exports raises EMfcXmlError.</summary>
function ParseMfcBytes(const Data: TBytes): TMfcNode;

implementation

uses
{$IFDEF MSWINDOWS}
  System.Classes, Winapi.Windows, Winapi.ActiveX;
{$ELSE}
  Classes, Dynlibs;
{$ENDIF}

const
  MaxInput = 4 * 1024 * 1024;
  MaxElements = 80000;
  MaxDepth = 96;
  MaxName = 64;
  MaxAttrs = 32;
  MaxLocation = 2048;

procedure RaiseMfcError(const Msg: UnicodeString);
begin
  raise EMfcXmlError.Create(Msg);
end;

function Scalars(const S: UnicodeString): Integer;
var
  I: Integer;
begin
  Result := Length(S);
  for I := 1 to Length(S) do
    if (Ord(S[I]) >= $D800) and (Ord(S[I]) <= $DBFF) then
      Dec(Result);
end;

function TMfcNode.ChildAt(Index: Integer): TMfcNode;
begin
  if (Index < 0) or (Index >= FCount) then
    RaiseMfcError('MFC child index out of range');
  Result := FChildren[Index];
end;

procedure TMfcNode.Adopt(Child: TMfcNode);
var
  N: Integer;
begin
  if FNextOrdinal = nil then
    FNextOrdinal := TDictionary<UnicodeString, Integer>.Create;
  if not FNextOrdinal.TryGetValue(Child.FName, N) then
    N := 0;
  Child.FOrdinal := N + 1;
  FNextOrdinal.AddOrSetValue(Child.FName, Child.FOrdinal);
  if FCount = Length(FChildren) then
    SetLength(FChildren, 4 + 2 * FCount);
  Child.FParent := Self;
  FChildren[FCount] := Child;
  Inc(FCount);
end;

procedure TMfcNode.AppendText(P: PWideChar; N: Integer);
var
  Needed, Cap: Integer;
begin
  if (N <= 0) or (FCount <> 0) then
    Exit;
  if (N > MaxInput - FTextLen) then
    RaiseMfcError('MFC XML text exceeds the input budget');
  Needed := FTextLen + N;
  if Needed > Length(FText) then
  begin
    Cap := Length(FText) * 2 + 16;
    if Cap < Needed then
      Cap := Needed;
    if Cap > MaxInput then
      Cap := MaxInput;
    SetLength(FText, Cap);
  end;
  Move(P^, FText[FTextLen + 1], N * SizeOf(WideChar));
  FTextLen := Needed;
end;

procedure TMfcNode.Seal;
begin
  FreeAndNil(FNextOrdinal);
  SetLength(FText, FTextLen);
end;

destructor TMfcNode.Destroy;
var
  I: Integer;
begin
  for I := 0 to FCount - 1 do
    FChildren[I].Free;
  FNextOrdinal.Free;
  inherited;
end;

function TMfcNode.Find(const Path: UnicodeString): TMfcNode;
var
  At, Fin, Steps: Integer;
  Parts: array [0 .. MaxDepth - 1] of UnicodeString;
  function Walk(Node: TMfcNode; Step: Integer): TMfcNode;
  var
    I: Integer;
    Child: TMfcNode;
  begin
    Result := nil;
    for I := 0 to Node.FCount - 1 do
    begin
      Child := Node.FChildren[I];
      if Child.FName <> Parts[Step] then
        Continue;
      if Step + 1 = Steps then
        Exit(Child);
      Result := Walk(Child, Step + 1);
      if Result <> nil then
        Exit;
    end;
  end;

begin
  Result := nil;
  At := 1;
  Steps := 0;
  if Path = '' then
    Exit;
  repeat
    Fin := At;
    while (Fin <= Length(Path)) and (Path[Fin] <> '/') do
      Inc(Fin);
    if (Fin = At) or (Fin - At > 2 * MaxName) or (Steps = MaxDepth) then
      Exit;
    Parts[Steps] := Copy(Path, At, Fin - At);
    Inc(Steps);
    if Fin > Length(Path) then
    begin
      Result := Walk(Self, 0);
      Exit
    end;
    At := Fin + 1;
  until At > Length(Path);
end;

function IsXmlTrimSpace(C: WideChar): Boolean;
begin
  // Python str.strip / Unicode White_Space including the XML whitespace set.
  case Ord(C) of
    9 .. 13, $1c .. $20, $85, $a0, $1680, $2000 .. $200a, $2028, $2029, $202f, $205f, $3000:
      Result := True;
  else
    Result := False
  end;
end;

function TMfcNode.Value(const Path, Fallback: UnicodeString): UnicodeString;
var
  N: TMfcNode;
  A, B: Integer;
begin
  N := Find(Path);
  if N <> nil then
  begin
    A := 1;
    B := Length(N.FText);
    while (A <= B) and IsXmlTrimSpace(N.FText[A]) do
      Inc(A);
    while (A <= B) and IsXmlTrimSpace(N.FText[B]) do
      Dec(B);
    if B >= A then
    begin
      Result := Copy(N.FText, A, B - A + 1);
      Exit
    end;
  end;
  Result := Fallback;
end;

function TMfcNode.Location: UnicodeString;
var
  N: TMfcNode;
  Part: UnicodeString;
  Used: Integer;
begin
  Result := '';
  Used := 0;
  N := Self;
  while N <> nil do
  begin
    Part := N.FName;
    if N.FParent <> nil then
      Part := Part + '[' + UnicodeString(IntToStr(N.FOrdinal)) + ']';
    if Result <> '' then
      Part := Part + '/';
    Inc(Used, Scalars(Part));
    if Used > MaxLocation then
      RaiseMfcError('MFC source path length exceeds 2048 characters');
    Result := Part + Result;
    N := N.FParent;
  end;
end;

type
  TMfcBuilder = class
  private
    Root, Current: TMfcNode;
    Nodes, Depth: Integer;
  public
    destructor Destroy; override;
    procedure OpenNode(const Name: UnicodeString; Attrs: Integer);
    procedure CloseNode;
    procedure Text(P: PWideChar; N: Integer);
    function TakeRoot: TMfcNode;
  end;

destructor TMfcBuilder.Destroy;
begin
  Root.Free;
  inherited
end;

procedure TMfcBuilder.OpenNode(const Name: UnicodeString; Attrs: Integer);
var
  N: TMfcNode;
begin
  if (Depth >= MaxDepth) or (Nodes >= MaxElements) then
    RaiseMfcError('MFC XML element/depth limit exceeded');
  if (Name = '') or (Scalars(Name) > MaxName) or (Attrs > MaxAttrs) then
    RaiseMfcError('MFC XML tag/attribute bound exceeded');
  if Pos(':', Name) > 0 then
    RaiseMfcError('Expected unqualified MFC Ribbon Designer XML');
  if (Current = nil) and (Root <> nil) then
    RaiseMfcError('Expected one MFC XML root');
  N := TMfcNode.Create;
  try
    N.FName := Name;
    if Current = nil then
      Root := N
    else
      Current.Adopt(N);
  except
    N.Free;
    raise
  end;
  Current := N;
  Inc(Nodes);
  Inc(Depth);
end;

procedure TMfcBuilder.CloseNode;
begin
  if Current = nil then
    RaiseMfcError('Malformed MFC XML nesting');
  Current.Seal;
  Current := Current.FParent;
  Dec(Depth);
end;

procedure TMfcBuilder.Text(P: PWideChar; N: Integer);
begin
  if Current <> nil then
    Current.AppendText(P, N)
end;

function TMfcBuilder.TakeRoot: TMfcNode;
var
  I, Bars: Integer;
begin
  if (Depth <> 0) or (Root = nil) or (Root.FName <> 'AFX_RIBBON') then
    RaiseMfcError('Expected AFX_RIBBON XML document');
  Bars := 0;
  for I := 0 to Root.FCount - 1 do
    if Root.FChildren[I].FName = 'RIBBON_BAR' then
      Inc(Bars);
  if Bars <> 1 then
    RaiseMfcError('Expected exactly one RIBBON_BAR');
  Result := Root;
  Root := nil;
end;

procedure CheckAttribute(const N: UnicodeString);
begin
  if (N = 'xmlns') or (Pos(':', N) <> 0) then
    RaiseMfcError('Expected unqualified attributes; XML namespaces are not supported');
end;

procedure CheckEncoding(const N: UnicodeString);
var
  A: UnicodeString;
  I: Integer;
begin
  // XML encoding names are ASCII; do not coerce Unicode via the system ANSI page.
  A := N;
  for I := 1 to Length(A) do
    if (A[I] >= 'a') and (A[I] <= 'z') then
      A[I] := WideChar(Ord(A[I]) - 32);
  if (A <> 'UTF-8') and (A <> 'UTF-16') and (A <> 'UTF-16BE') and (A <> 'UTF-16LE') then
    RaiseMfcError('MFC XML input encoding must be UTF-8 or UTF-16');
end;

{$IFDEF MSWINDOWS}

type
  // Minimal XmlLite pull-reader ABI, in SDK xmllite.idl vtable order.
  IMfcXmlLite = interface(IUnknown)
    ['{7279FC81-709D-4095-B63D-69FE4B0D9030}']
    function SetInput(const Input: IUnknown): HResult; stdcall;
    function GetProperty(Key: UINT; out V: NativeInt): HResult; stdcall;
    function SetProperty(Key: UINT; V: NativeInt): HResult; stdcall;
    function Read(out T: Integer): HResult; stdcall;
    function GetNodeType(out T: Integer): HResult; stdcall;
    function MoveToFirstAttribute: HResult; stdcall;
    function MoveToNextAttribute: HResult; stdcall;
    function MoveToAttributeByName(N, NS: PWideChar): HResult; stdcall;
    function MoveToElement: HResult; stdcall;
    function GetQualifiedName(out P: PWideChar; out N: UINT): HResult; stdcall;
    function GetNamespaceUri(out P: PWideChar; out N: UINT): HResult; stdcall;
    function GetLocalName(out P: PWideChar; out N: UINT): HResult; stdcall;
    function GetPrefix(out P: PWideChar; out N: UINT): HResult; stdcall;
    function GetValue(out P: PWideChar; out N: UINT): HResult; stdcall;
    function ReadValueChunk(P: PWideChar; N: UINT; out Got: UINT): HResult; stdcall;
    function GetBaseUri(out P: PWideChar; out N: UINT): HResult; stdcall;
    function IsDefault: BOOL; stdcall;
    function IsEmptyElement: BOOL; stdcall;
    function GetLineNumber(out N: UINT): HResult; stdcall;
    function GetLinePosition(out N: UINT): HResult; stdcall;
    function GetAttributeCount(out N: UINT): HResult; stdcall;
    function GetDepth(out N: UINT): HResult; stdcall;
    function IsEOF: BOOL; stdcall;
  end;

function CreateXmlReader(const IID: TGUID; out R: IMfcXmlLite; Alloc: Pointer): HResult; stdcall; external 'xmllite.dll';

const
  IID_Reader: TGUID = '{7279FC81-709D-4095-B63D-69FE4B0D9030}';

procedure Checked(H: HResult);
begin
  if H < 0 then
    RaiseMfcError('MFC XML reader failed (0x' + UnicodeString(IntToHex(Cardinal(H), 8)) + ')');
end;

procedure ParseNative(const Data: TBytes; B: TMfcBuilder);
var
  R: IMfcXmlLite;
  Stream: IStream;
  Init, H: HResult;
  K: Integer;
  N, Attrs: UINT;
  P: PWideChar;
  Name, A: UnicodeString;
  Empty: Boolean;
begin
  Init := CoInitializeEx(nil, COINIT_MULTITHREADED);
  if Init <> RPC_E_CHANGED_MODE then
    Checked(Init);
  try
    Checked(CreateXmlReader(IID_Reader, R, nil));
    Checked(R.SetProperty(1, 2)); // XmlReaderProperty_ConformanceLevel=document
    Checked(R.SetProperty(3, 0)); // no XML resolver
    Checked(R.SetProperty(4, 0)); // DtdProcessing_Prohibit, even an empty DTD
    Checked(R.SetProperty(6, MaxDepth));
    Checked(R.SetProperty(7, MaxInput));
    Stream := TStreamAdapter.Create(TBytesStream.Create(Data), soOwned) as IStream;
    Checked(R.SetInput(Stream));
    repeat
      H := R.Read(K);
      if H = S_FALSE then
        Break;
      Checked(H);
      case K of
        1:
          begin
            Checked(R.GetQualifiedName(P, N));
            if N > 2 * MaxName then
              RaiseMfcError('MFC XML tag/attribute bound exceeded');
            SetString(Name, P, N);
            Checked(R.GetNamespaceUri(P, N));
            if N <> 0 then
              RaiseMfcError('Expected unqualified MFC Ribbon Designer XML');
            Checked(R.GetAttributeCount(Attrs));
            if Attrs > MaxAttrs then
              RaiseMfcError('MFC XML tag/attribute bound exceeded');
            Empty := R.IsEmptyElement;
            if Attrs <> 0 then
            begin
              H := R.MoveToFirstAttribute;
              while H = S_OK do
              begin
                Checked(R.GetQualifiedName(P, N));
                SetString(A, P, N);
                CheckAttribute(A);
                Checked(R.GetNamespaceUri(P, N));
                if N <> 0 then
                  RaiseMfcError('Namespaced XML attribute');
                H := R.MoveToNextAttribute;
              end;
              Checked(H);
              Checked(R.MoveToElement);
            end;
            B.OpenNode(Name, Attrs);
            if Empty then
              B.CloseNode;
          end;
        3, 4, 13:
          begin
            Checked(R.GetValue(P, N));
            B.Text(P, N)
          end;
        10:
          RaiseMfcError('DTD and external entities are not accepted');
        15:
          B.CloseNode;
        17:
          begin
            H := R.MoveToAttributeByName('encoding', nil);
            if H = S_OK then
            begin
              Checked(R.GetValue(P, N));
              SetString(A, P, N);
              CheckEncoding(A);
              Checked(R.MoveToElement);
            end
            else
              Checked(H);
          end;
      end;
    until False;
  finally
    R := nil;
    Stream := nil;
    if Init >= 0 then
      CoUninitialize;
  end;
end;

{$ELSE}

const
  Expat = 'libexpat.so.1';

type
  TStart = procedure(U: Pointer; Name: PAnsiChar; Attrs: PPAnsiChar); cdecl;
  TEnd = procedure(U: Pointer; Name: PAnsiChar); cdecl;
  TChars = procedure(U: Pointer; P: PAnsiChar; N: LongInt); cdecl;
  TDoc = procedure(U: Pointer; Name, Sys, Pub: PAnsiChar; Internal: LongInt); cdecl;
  TDecl = procedure(U: Pointer; Ver, Encoding: PAnsiChar; Standalone: LongInt); cdecl;

  // Linux system parser is optional until this import API is called. Resolve
  // the complete ABI before using a single pointer. Other SDK features must
  // still start if libexpat is missing/incomplete; never load a resource path.
  TExpatApi = class
  private
    Lib: TLibHandle;
    procedure Bind(var Slot; const Name: AnsiString);
  public
    XML_ParserCreate: function(Encoding: PAnsiChar): Pointer; cdecl;
    XML_ParserFree: procedure(P: Pointer); cdecl;
    XML_SetUserData: procedure(P, U: Pointer); cdecl;
    XML_SetElementHandler: procedure(P: Pointer; A: TStart; Z: TEnd); cdecl;
    XML_SetCharacterDataHandler: procedure(P: Pointer; F: TChars); cdecl;
    XML_SetStartDoctypeDeclHandler: procedure(P: Pointer; F: TDoc); cdecl;
    XML_SetXmlDeclHandler: procedure(P: Pointer; F: TDecl); cdecl;
    XML_SetParamEntityParsing: function(P: Pointer; V: LongInt): LongInt; cdecl;
    XML_Parse: function(P: Pointer; Data: PAnsiChar; Len, Final: LongInt): LongInt; cdecl;
    XML_StopParser: function(P: Pointer; Resume: Byte): LongInt; cdecl;
    XML_GetErrorCode: function(P: Pointer): LongInt; cdecl;
    XML_ErrorString: function(V: LongInt): PAnsiChar; cdecl;
    constructor Create;
    destructor Destroy; override;
  end;

  PParseCtx = ^TParseCtx;

  TParseCtx = record
    API: TExpatApi;
    Parser: Pointer;
    Builder: TMfcBuilder;
    Error: UnicodeString end;

    procedure TExpatApi.Bind(var Slot; const Name: AnsiString);
    begin
      PPointer(@Slot)^ := GetProcedureAddress(Lib, Name);
      if PPointer(@Slot)^ = nil then
        RaiseMfcError('System libexpat.so.1 lacks required export: ' + UnicodeString(Name));
    end;

    constructor TExpatApi.Create;
    begin
      inherited Create;
      Lib := LoadLibrary(Expat);
      if Lib = NilHandle then
        RaiseMfcError('MFC XML import requires system libexpat.so.1');
      Bind(XML_ParserCreate, 'XML_ParserCreate');
      Bind(XML_ParserFree, 'XML_ParserFree');
      Bind(XML_SetUserData, 'XML_SetUserData');
      Bind(XML_SetElementHandler, 'XML_SetElementHandler');
      Bind(XML_SetCharacterDataHandler, 'XML_SetCharacterDataHandler');
      Bind(XML_SetStartDoctypeDeclHandler, 'XML_SetStartDoctypeDeclHandler');
      Bind(XML_SetXmlDeclHandler, 'XML_SetXmlDeclHandler');
      Bind(XML_SetParamEntityParsing, 'XML_SetParamEntityParsing');
      Bind(XML_Parse, 'XML_Parse');
      Bind(XML_StopParser, 'XML_StopParser');
      Bind(XML_GetErrorCode, 'XML_GetErrorCode');
      Bind(XML_ErrorString, 'XML_ErrorString');
    end;

    destructor TExpatApi.Destroy;
    begin
      if Lib <> NilHandle then
        UnloadLibrary(Lib);
      inherited
    end;

    function WideZ(P: PAnsiChar): UnicodeString;
    begin
      Result := UTF8Decode(UTF8String(P))
    end;

    procedure Reject(C: PParseCtx; const Msg: UnicodeString);
    begin
      if C^.Error = '' then
        C^.Error := Msg;
      C^.API.XML_StopParser(C^.Parser, 0);
    end;

    procedure OnOpen(U: Pointer; Name: PAnsiChar; Attrs: PPAnsiChar); cdecl;

  var
    C: PParseCtx;
    N: Integer;
  begin
    C := U;
    if C^.Error <> '' then
      Exit;
    try
      N := 0;
      while (Attrs <> nil) and (Attrs^ <> nil) do
      begin
        Inc(N);
        if N > MaxAttrs then
          RaiseMfcError('MFC XML tag/attribute bound exceeded');
        CheckAttribute(WideZ(Attrs^));
        Inc(Attrs, 2);
      end;
      C^.Builder.OpenNode(WideZ(Name), N);
    except
      on E: Exception do
        Reject(C, UnicodeString(E.Message))
    end;
  end;

  procedure OnClose(U: Pointer; Name: PAnsiChar); cdecl;

  var
    C: PParseCtx;
  begin
    C := U;
    if C^.Error <> '' then
      Exit;
    try
      C^.Builder.CloseNode
    except
      on E: Exception do
        Reject(C, UnicodeString(E.Message))
    end;
  end;

  procedure OnText(U: Pointer; P: PAnsiChar; N: LongInt); cdecl;

  var
    C: PParseCtx;
    S: UTF8String;
    V: UnicodeString;
  begin
    C := U;
    if C^.Error <> '' then
      Exit;
    try
      SetString(S, P, N);
      V := UTF8Decode(S);
      C^.Builder.Text(PWideChar(V), Length(V));
    except
      on E: Exception do
        Reject(C, UnicodeString(E.Message))
    end;
  end;

  procedure OnDtd(U: Pointer; Name, Sys, Pub: PAnsiChar; Internal: LongInt); cdecl;
  begin
    Reject(U, 'DTD and external entities are not accepted')
  end;

  procedure OnDecl(U: Pointer; Ver, Encoding: PAnsiChar; Standalone: LongInt); cdecl;
  begin
    if Encoding = nil then
      Exit;
    try
      CheckEncoding(WideZ(Encoding))
    except
      on E: Exception do
        Reject(U, UnicodeString(E.Message))
    end;
  end;

  procedure ParseNative(const Data: TBytes; B: TMfcBuilder);

  var
    C: TParseCtx;
    V: LongInt;
  begin
    C.API := TExpatApi.Create;
    try
      C.Parser := C.API.XML_ParserCreate(nil);
      C.Builder := B;
      C.Error := '';
      if C.Parser = nil then
        RaiseMfcError('Could not allocate MFC XML reader');
      try
        C.API.XML_SetUserData(C.Parser, @C);
        C.API.XML_SetElementHandler(C.Parser, @OnOpen, @OnClose);
        C.API.XML_SetCharacterDataHandler(C.Parser, @OnText);
        C.API.XML_SetStartDoctypeDeclHandler(C.Parser, @OnDtd);
        C.API.XML_SetXmlDeclHandler(C.Parser, @OnDecl);
        C.API.XML_SetParamEntityParsing(C.Parser, 0); // NEVER; no external entity resolver is installed.
        V := C.API.XML_Parse(C.Parser, PAnsiChar(@Data[0]), Length(Data), 1);
        if C.Error <> '' then
          RaiseMfcError(C.Error);
        if V <> 1 then
          RaiseMfcError('Invalid MFC XML: ' + WideZ(C.API.XML_ErrorString(C.API.XML_GetErrorCode(C.Parser))));
      finally
        C.API.XML_ParserFree(C.Parser)
      end;
    finally
      C.API.Free
    end;
  end;
{$ENDIF}
  function ParseMfcBytes(const Data: TBytes): TMfcNode;

  var
    B: TMfcBuilder;
  begin
    if Length(Data) = 0 then
      RaiseMfcError('Empty MFC XML input');
    if Length(Data) > MaxInput then
      RaiseMfcError('MFC input exceeds 4 MiB');
    B := TMfcBuilder.Create;
    try
      ParseNative(Data, B);
      Result := B.TakeRoot
    finally
      B.Free
    end;
  end;

end.
