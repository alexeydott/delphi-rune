// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionFamilies;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}SysUtils, {$ELSE}System.SysUtils, {$ENDIF}
  RuneControls, RuneErrors;

type
  /// <summary>Additional terminal projection families, independent of toolkit identity, geometry and routes.</summary>
  /// <remarks>The default record is invalid. The original six projection kinds and legacy leaf adapter contract remain compatible.</remarks>
  TRuneProjectionFamilyKind = (pfInvalid, pfProgress, pfImage, pfSlider, pfNumber, pfDate, pfCombo, pfRadio);

  /// <summary>Image placement modes already supported by the native image node.</summary>
  TRuneProjectionImageMode = (pimFit, pimStretch, pimCenter, pimPlace, pimOriginal, pimTile);

  /// <summary>Reconciliation plan between two captured snapshots of the same projected leaf.</summary>
  /// <remarks>None is a source comparison, not a guarantee of current native state. An explicit owner refresh
  /// or a rejected optimistic event may still require reconciliation using the current native state.</remarks>
  TRuneProjectionFamilyChange = (pfcNone, pfcReproject, pfcSetProgress, pfcSetImage, pfcPatchInput, pfcPatchComboOptions);

  /// <summary>Result of decoding an ordinary committed change; no application code has run.</summary>
  TRuneProjectionFamilyEvent = (pfeRejected, pfeEqual, pfeChanged);

  /// <summary>Validated, owned, typed snapshot of an additional stock Rune leaf. Construct with a named factory.</summary>
  /// <remarks>Static shape (kind, mode, domain, input constraints, radio choices, prompts) is separated from
  /// mutable state (progress, image bytes, numeric or date value, selection, dynamic combo choices).
  /// No source component, geometry, native handle or callback is retained. Array inputs and getters copy.
  /// This is a candidate for native validation, not a promise of successful full-tree publication. It does
  /// not read or mutate any source, invoke RTTI, authorize a route, or make a toolkit class supported.
  /// Empty image bytes mean clear; full PNG decode and whole-tree budgets remain native responsibilities.</remarks>
  TRuneProjectionFamilyState = record
  private
    FKind: TRuneProjectionFamilyKind;
    FImageMode: TRuneProjectionImageMode;
    FImage: TBytes;
    FImagePixels: UInt64;
    FProgress: Single;
    FMin, FMax, FStep, FNumber: Double;
    FInteger, FReadOnly: Boolean;
    FDate: TRuneCivil;
    FOptions: TRuneControlChoices;
    FSelected, FClosedPrompt, FSearch, FEmpty: UnicodeString;
    function SameOptions(const Other: TRuneProjectionFamilyState): Boolean;
    function FindOption(const Key: UnicodeString): Integer;
    function GetOptions: TRuneControlChoices;
    function GetImage: TBytes;
    procedure RequireValid;
    class function Selection(AKind: TRuneProjectionFamilyKind; const Options: TRuneControlChoices;
      const SelectedKey, ClosedPrompt, SearchPrompt, EmptyMessage: UnicodeString): TRuneProjectionFamilyState; static;
  public
    /// <summary>Create a horizontal determinate progress leaf with a normalized finite binary32 fraction in [0,1].</summary>
    class function Progress(Value: Single): TRuneProjectionFamilyState; static;
    /// <summary>Copy an encoded PNG candidate and its static placement. Nil or empty bytes clear the image.</summary>
    /// <remarks>Reject over-limit source bytes and malformed/over-limit IHDR early. The native decoder remains
    /// responsible for the complete PNG, chunk integrity, animation and aggregate raster budget.</remarks>
    class function Image(const Png: TBytes; Mode: TRuneProjectionImageMode = pimFit): TRuneProjectionFamilyState; static;
    /// <summary>Finite, horizontal slider. All four values must be exactly representable as binary32.</summary>
    /// <remarks>Min &lt; Max, finite binary32 span, nonnegative Step, and Value inside the inclusive domain.
    /// A source integer domain that cannot be represented exactly must be rejected, not silently rounded.</remarks>
    class function Slider(Minimum, Maximum, Step, Value: Double): TRuneProjectionFamilyState; static;
    /// <summary>Number field with a finite binary64 domain, positive step, and optional integral commits.</summary>
    /// <remarks>Integral requires an integral step and value. ReadOnly restricts user changes, not owner refresh.</remarks>
    class function Number(Minimum, Maximum, Step, Value: Double; Integral: Boolean = False;
      ReadOnly: Boolean = False): TRuneProjectionFamilyState; static;
    /// <summary>Nullable local Gregorian calendar date; no time, offset or timezone is inferred.</summary>
    /// <remarks>Use TRuneCivil.Empty for no date; unlike a date picker with native limits, the ordinary Rune
    /// input does not expose min/max constraints. Adapters must reject unsupported source constraints.</remarks>
    class function Date(const Value: TRuneCivil; ReadOnly: Boolean = False): TRuneProjectionFamilyState; static;
    /// <summary>Keyed, selection-only dynamic combo; empty SelectedKey clears selection.</summary>
    /// <remarks>Supply only authored visible choices, each with Visible=True. Disabled options may remain
    /// selected by the owner, but not by an interactive change. Keys are exact case-sensitive identities,
    /// not indexes or captions. ClosedPrompt is shown with no selection; SearchPrompt and EmptyMessage describe the popup.
    /// This is not an editable native combo with arbitrary text.</remarks>
    class function Combo(const Options: TRuneControlChoices; const SelectedKey: UnicodeString = '';
      const ClosedPrompt: UnicodeString = ''; const SearchPrompt: UnicodeString = '';
      const EmptyMessage: UnicodeString = ''): TRuneProjectionFamilyState; static;
    /// <summary>Keyed single-choice radio group. The ordered option set is static for this generation.</summary>
    class function Radio(const Options: TRuneControlChoices; const SelectedKey: UnicodeString = ''): TRuneProjectionFamilyState; static;
    /// <summary>False for the uninitialized default snapshot.</summary>
    function Valid: Boolean;
    /// <summary>Compare only static family contract, not geometry, source identity or mutable content.</summary>
    function SameShape(const Other: TRuneProjectionFamilyState): Boolean;
    /// <summary>Compare mutable values only for matching valid shapes, including dynamic combo choices.</summary>
    function SameValue(const Other: TRuneProjectionFamilyState): Boolean;
    /// <summary>Plan the minimal quiet native owner operation, or require reprojection for a changed shape.</summary>
    function DifferenceFrom(const Previous: TRuneProjectionFamilyState): TRuneProjectionFamilyChange;
    /// <summary>Serialize just the known family fields of one scene node. No caller-supplied JSON is accepted.</summary>
    /// <remarks>Containing projection document owns IDs, rectangles, layout, visibility, topology and total
    /// budgets; the bridge independently validates the complete tree before it can be published.</remarks>
    function ToNodeFieldsJson: UnicodeString;
    /// <summary>Serialize a quiet owner input update, with all choices and selection together only for a combo.</summary>
    /// <remarks>Call after same-shape, identity and generation preflight. IncludeComboOptions=True is valid
    /// only for Combo; an explicit owner patch can intentionally cancel a stale native gesture or draft.</remarks>
    function ToInputOwnerJson(IncludeComboOptions: Boolean = False): UnicodeString;
    /// <summary>Decode an exact ordinary change payload into an owned typed proposal; malformed and passive events reject.</summary>
    /// <remarks>Caller is responsible for live generation, exact source/route identity, visibility, enabled
    /// state, authoritative revalidation, source application and subsequent reconciliation. No callback occurs.
    /// Equal means identical to this source snapshot; it must not synthesize a second source event.
    /// A rejected event leaves Proposed unchanged; applications may retain a prior accepted proposal.</remarks>
    function DecodeChange(const EventName, Payload: UnicodeString; var Proposed: TRuneProjectionFamilyState): TRuneProjectionFamilyEvent;
    /// <summary>Family discriminant.</summary>
    property Kind: TRuneProjectionFamilyKind read FKind;
    /// <summary>Static image placement; meaningful for Image only.</summary>
    property ImageMode: TRuneProjectionImageMode read FImageMode;
    /// <summary>Independent copy of encoded image bytes (empty for other families).</summary>
    property ImagePng: TBytes read GetImage;
    /// <summary>Candidate pixel count from the bounded PNG IHDR; zero for empty images and other families.</summary>
    /// <remarks>Full PNG validation remains native; this count is for projection aggregate preflight only.</remarks>
    property ImagePixels: UInt64 read FImagePixels;
    /// <summary>Determinate fraction, meaningful for Progress only.</summary>
    property ProgressValue: Single read FProgress;
    /// <summary>Static numeric minimum, meaningful for Slider and Number.</summary>
    property Minimum: Double read FMin;
    /// <summary>Static numeric maximum, meaningful for Slider and Number.</summary>
    property Maximum: Double read FMax;
    /// <summary>Static step, meaningful for Slider and Number.</summary>
    property Step: Double read FStep;
    /// <summary>Current numeric value, meaningful for Slider and Number.</summary>
    property NumberValue: Double read FNumber;
    /// <summary>Whether Number accepts integral commits only.</summary>
    property Integral: Boolean read FInteger;
    /// <summary>Whether user input is read-only for Number or Date.</summary>
    property ReadOnly: Boolean read FReadOnly;
    /// <summary>Nullable civil date; meaningful for Date only.</summary>
    property DateValue: TRuneCivil read FDate;
    /// <summary>Independent ordered copy of authored visible choices.</summary>
    property Choices: TRuneControlChoices read GetOptions;
    /// <summary>Exact selection key; empty means no selection.</summary>
    property SelectedKey: UnicodeString read FSelected;
  end;

implementation

uses
{$IFDEF FPC}Math, Generics.Collections, {$ELSE}System.Math, System.Generics.Collections, {$ENDIF}
  RuneBindingJson, RuneWireUtf8;

const
  MaxWireBytes = 16 * 1024 * 1024;
  MaxImageBytes = 2 * 1024 * 1024;
  MaxImagePixels = 2097152;
  MaxChoices = 4096;
  MaxChoiceKeyBytes = 512;
  MaxChoiceLabelBytes = 4096;
  MaxChangeUnits = 8192; // One bounded scalar field, including worst-case JSON escapes of a 512-byte key.
  MaxBinary32 = 3.4028234663852886E38;
  ImageModes: array[TRuneProjectionImageMode] of UnicodeString =
    ('fit', 'stretch', 'center', 'place', 'original', 'tile');
  InputNames: array[pfSlider..pfRadio] of UnicodeString =
    ('slider', 'number', 'date', 'combo', 'radio');

procedure Bad(const Detail: UnicodeString);
begin
  raise ERuneSerializationError.Create(Detail)
end;

function Finite(Value: Double): Boolean;
begin
  Result := not IsNan(Value) and not IsInfinite(Value)
end;

function ExactSingle(Value: Double): Boolean;
var S: Single;
  Widened: Double;
begin
  Result := False;
  if not Finite(Value) or (Abs(Value) > MaxBinary32) then
    Exit;
  try
    S := Value;
    Widened := S;
    Result := Widened = Value
  except
    on E: EMathError do Result := False
  end
end;

procedure CheckDomain(Minimum, Maximum, Step, Value: Double; IsSlider, Integral: Boolean);
var Span: Double;
begin
  if not Finite(Minimum) or not Finite(Maximum) or not Finite(Step) or not Finite(Value) then
    Bad('Projection numeric input must be finite');
  if (Minimum >= Maximum) or (Step < 0) or ((not IsSlider) and (Step = 0)) or
    (Value < Minimum) or (Value > Maximum) then
    Bad('Projection numeric input is outside its domain');
  Span := 0;
  try
    Span := Maximum - Minimum
  except
    on E: EMathError do
      Bad('Projection numeric domain span is not finite')
  end;
  if not Finite(Span) then
    Bad('Projection numeric domain span is not finite');
  if IsSlider and (not ExactSingle(Minimum) or not ExactSingle(Maximum) or
    not ExactSingle(Step) or not ExactSingle(Value) or (Span > MaxBinary32)) then
    Bad('Projection slider domain and value must fit binary32 without rounding');
  if Integral and ((Frac(Step) <> 0) or (Frac(Value) <> 0)) then
    Bad('Projection integral number requires whole steps and values')
end;

function WhitespaceOnly(const S: UnicodeString): Boolean;
var I: Integer;
begin
  // The native input validator uses Unicode White_Space, not the process locale or ASCII Trim.
  for I := 1 to Length(S) do
    case Ord(S[I]) of
      $0009..$000D, $0020, $0085, $00A0, $1680, $2000..$200A, $2028, $2029,
      $202F, $205F, $3000: ;
    else
      Exit(False)
    end;
  Result := True
end;

procedure CheckUtf8(const S: UnicodeString; MaxBytes: Integer);
begin
  if (Length(S) > MaxBytes) or (Length(WireEncode(S)) > MaxBytes) then
    Bad('Projection input text exceeds its UTF-8 budget')
end;

function NumberJson(Value: Double): UnicodeString;
var F: TFormatSettings;
begin
{$IFDEF FPC}
  F := DefaultFormatSettings;
{$ELSE}
  F := TFormatSettings.Invariant;
{$ENDIF}
  F.DecimalSeparator := '.';
  F.ThousandSeparator := #0;
  Result := UnicodeString(FloatToStrF(Value, ffGeneral, 17, 0, F))
end;

function ReadNumber(N: TRuneJsonValue; out Value: Double): Boolean;
var F: TFormatSettings;
begin
  Value := 0;
  if (N = nil) or (N.Kind <> jkNumber) then
    Exit(False);
{$IFDEF FPC}
  F := DefaultFormatSettings;
{$ELSE}
  F := TFormatSettings.Invariant;
{$ENDIF}
  F.DecimalSeparator := '.';
  F.ThousandSeparator := #0;
  Result := TryStrToFloat({$IFDEF FPC}UTF8Encode(N.Text){$ELSE}N.Text{$ENDIF}, Value, F) and Finite(Value)
end;

function Nullable(const S: UnicodeString): UnicodeString;
begin
  if S = '' then
    Result := 'null'
  else
    Result := RuneBindingQuote(S)
end;

function Flag(Value: Boolean): UnicodeString;
begin
  if Value then
    Result := 'true'
  else
    Result := 'false'
end;

function CheckPngCandidate(const B: TBytes): UInt64;
const Sign: array[0..7] of Byte = ($89, $50, $4E, $47, $0D, $0A, $1A, $0A);
var W, H: Cardinal;
  function Read32(At: Integer): Cardinal;
  begin
    Result := (Cardinal(B[At]) shl 24) or (Cardinal(B[At+1]) shl 16) or
      (Cardinal(B[At+2]) shl 8) or Cardinal(B[At+3])
  end;
begin
  if Length(B) = 0 then
    Exit(0);
  if (Length(B) > MaxImageBytes) or (Length(B) < 33) then
    Bad('Projection PNG candidate has invalid encoded size');
  if not CompareMem(@B[0], @Sign[0], SizeOf(Sign)) or (Read32(8) <> 13) or (Read32(12) <> $49484452) then
    Bad('Projection PNG candidate has no valid signature and IHDR');
  W := Read32(16);
  H := Read32(20);
  if (W = 0) or (H = 0) or (W > 4096) or (H > 4096) or (UInt64(W) * UInt64(H) > MaxImagePixels) then
    Bad('Projection PNG candidate exceeds raster dimensions');
  Result := UInt64(W) * UInt64(H)
end;

function ImageHex(const B: TBytes): UnicodeString;
const Digits = '0123456789abcdef';
var I: Integer;
begin
  SetLength(Result, Length(B)*2);
  for I := 0 to High(B) do
  begin
    Result[I*2+1] := Digits[(B[I] shr 4)+1];
    Result[I*2+2] := Digits[(B[I] and 15)+1]
  end
end;

procedure AppendOptions(B: TRuneJsonBuilder; const Options: TRuneControlChoices);
var I: Integer;
begin
  B.Append('[');
  for I := 0 to High(Options) do
  begin
    if I <> 0 then
      B.Append(',');
    B.Append('{"key":');
    B.Append(RuneBindingQuote(Options[I].Key));
    B.Append(',"label":');
    B.Append(RuneBindingQuote(Options[I].LabelText));
    B.Append(',"enabled":');
    B.Append(Flag(Options[I].Enabled));
    B.Append('}')
  end;
  B.Append(']')
end;

class function TRuneProjectionFamilyState.Progress(Value: Single): TRuneProjectionFamilyState;
begin
  if not Finite(Value) or (Value < 0) or (Value > 1) then
    Bad('Projection progress must be a normalized finite fraction');
  Result := Default(TRuneProjectionFamilyState);
  Result.FKind := pfProgress;
  Result.FProgress := Value
end;

class function TRuneProjectionFamilyState.Image(const Png: TBytes; Mode: TRuneProjectionImageMode): TRuneProjectionFamilyState;
begin
  if not (Mode in [Low(TRuneProjectionImageMode)..High(TRuneProjectionImageMode)]) then
    Bad('Unknown projection image mode');
  Result := Default(TRuneProjectionFamilyState);
  Result.FImagePixels := CheckPngCandidate(Png);
  Result.FKind := pfImage;
  Result.FImageMode := Mode;
  Result.FImage := Copy(Png)
end;

class function TRuneProjectionFamilyState.Slider(Minimum, Maximum, Step, Value: Double): TRuneProjectionFamilyState;
begin
  CheckDomain(Minimum, Maximum, Step, Value, True, False);
  Result := Default(TRuneProjectionFamilyState);
  Result.FKind := pfSlider;
  Result.FMin := Minimum;
  Result.FMax := Maximum;
  Result.FStep := Step;
  Result.FNumber := Value
end;

class function TRuneProjectionFamilyState.Number(Minimum, Maximum, Step, Value: Double;
  Integral, ReadOnly: Boolean): TRuneProjectionFamilyState;
begin
  CheckDomain(Minimum, Maximum, Step, Value, False, Integral);
  Result := Default(TRuneProjectionFamilyState);
  Result.FKind := pfNumber;
  Result.FMin := Minimum;
  Result.FMax := Maximum;
  Result.FStep := Step;
  Result.FNumber := Value;
  Result.FInteger := Integral;
  Result.FReadOnly := ReadOnly
end;

class function TRuneProjectionFamilyState.Date(const Value: TRuneCivil; ReadOnly: Boolean): TRuneProjectionFamilyState;
begin
  if not (Value.Kind in [rckEmptyCivil, rckCivilDate]) then
    Bad('Projection date requires a civil date or Empty');
  Result := Default(TRuneProjectionFamilyState);
  Result.FKind := pfDate;
  Result.FDate := TRuneCivil.Parse(Value.Kind, Value.Text);
  Result.FReadOnly := ReadOnly
end;

class function TRuneProjectionFamilyState.Selection(AKind: TRuneProjectionFamilyKind;
  const Options: TRuneControlChoices; const SelectedKey, ClosedPrompt, SearchPrompt,
  EmptyMessage: UnicodeString): TRuneProjectionFamilyState;
var Keys: TDictionary<UnicodeString, Byte>;
  I, Budget: Integer;
  procedure Reserve(N: Integer);
  begin
    if N > MaxWireBytes - Budget then
      Bad('Projection choices exceed their JSON budget');
    Inc(Budget, N)
  end;
begin
  if Length(Options) > MaxChoices then
    Bad('Projection choice count exceeds 4096');
  CheckUtf8(SelectedKey, MaxChoiceKeyBytes);
  CheckUtf8(ClosedPrompt, MaxChoiceLabelBytes);
  CheckUtf8(SearchPrompt, MaxChoiceLabelBytes);
  CheckUtf8(EmptyMessage, MaxChoiceLabelBytes);
  // Leave headroom for this leaf's field names, booleans and enclosing node.
  // The containing projection separately accounts the complete document.
  Budget := 512;
  Reserve(RuneBindingQuotedBytes(SelectedKey));
  Reserve(RuneBindingQuotedBytes(ClosedPrompt));
  Reserve(RuneBindingQuotedBytes(SearchPrompt));
  Reserve(RuneBindingQuotedBytes(EmptyMessage));
  Keys := TDictionary<UnicodeString, Byte>.Create;
  try
    for I := 0 to High(Options) do
    begin
      CheckUtf8(Options[I].Key, MaxChoiceKeyBytes);
      CheckUtf8(Options[I].LabelText, MaxChoiceLabelBytes);
      if not Options[I].Visible or WhitespaceOnly(Options[I].Key) or Keys.ContainsKey(Options[I].Key) then
        Bad('Projection choices require visible options and unique nonblank keys');
      Keys.Add(Options[I].Key, 0);
      Reserve(40); // Exact field syntax costs less than 40 bytes per choice.
      Reserve(RuneBindingQuotedBytes(Options[I].Key));
      Reserve(RuneBindingQuotedBytes(Options[I].LabelText))
    end;
    if (SelectedKey <> '') and not Keys.ContainsKey(SelectedKey) then
      Bad('Projection selected key is not present in choices')
  finally
    Keys.Free
  end;
  Result := Default(TRuneProjectionFamilyState);
  Result.FKind := AKind;
  Result.FOptions := Copy(Options);
  Result.FSelected := SelectedKey;
  Result.FClosedPrompt := ClosedPrompt;
  Result.FSearch := SearchPrompt;
  Result.FEmpty := EmptyMessage
end;

class function TRuneProjectionFamilyState.Combo(const Options: TRuneControlChoices;
  const SelectedKey, ClosedPrompt, SearchPrompt, EmptyMessage: UnicodeString): TRuneProjectionFamilyState;
begin
  Result := Selection(pfCombo, Options, SelectedKey, ClosedPrompt, SearchPrompt, EmptyMessage)
end;

class function TRuneProjectionFamilyState.Radio(const Options: TRuneControlChoices;
  const SelectedKey: UnicodeString): TRuneProjectionFamilyState;
begin
  Result := Selection(pfRadio, Options, SelectedKey, '', '', '')
end;

function TRuneProjectionFamilyState.GetOptions: TRuneControlChoices;
begin
  Result := Copy(FOptions)
end;

function TRuneProjectionFamilyState.GetImage: TBytes;
begin
  Result := Copy(FImage)
end;

function TRuneProjectionFamilyState.FindOption(const Key: UnicodeString): Integer;
var I: Integer;
begin
  for I := 0 to High(FOptions) do
    if FOptions[I].Key = Key then
      Exit(I);
  Result := -1
end;

function TRuneProjectionFamilyState.SameOptions(const Other: TRuneProjectionFamilyState): Boolean;
var I: Integer;
begin
  if Length(FOptions) <> Length(Other.FOptions) then
    Exit(False);
  for I := 0 to High(FOptions) do
    if (FOptions[I].Key <> Other.FOptions[I].Key) or (FOptions[I].LabelText <> Other.FOptions[I].LabelText) or
      (FOptions[I].Enabled <> Other.FOptions[I].Enabled) then
      Exit(False);
  Result := True
end;

function TRuneProjectionFamilyState.Valid: Boolean;
begin
  Result := FKind in [pfProgress..pfRadio]
end;

procedure TRuneProjectionFamilyState.RequireValid;
begin
  if not Valid then
    Bad('Uninitialized projection family state')
end;

function TRuneProjectionFamilyState.SameShape(const Other: TRuneProjectionFamilyState): Boolean;
begin
  Result := False;
  if not Valid or not Other.Valid or (FKind <> Other.FKind) then
    Exit;
  case FKind of
    pfImage: Result := FImageMode = Other.FImageMode;
    pfSlider, pfNumber: Result := (FMin = Other.FMin) and (FMax = Other.FMax) and (FStep = Other.FStep) and
      (FInteger = Other.FInteger) and (FReadOnly = Other.FReadOnly);
    pfDate: Result := FReadOnly = Other.FReadOnly;
    pfCombo: Result := (FClosedPrompt = Other.FClosedPrompt) and (FSearch = Other.FSearch) and (FEmpty = Other.FEmpty);
    pfRadio: Result := SameOptions(Other);
  else
    Result := True
  end
end;

function TRuneProjectionFamilyState.SameValue(const Other: TRuneProjectionFamilyState): Boolean;
begin
  Result := DifferenceFrom(Other) = pfcNone
end;

function TRuneProjectionFamilyState.DifferenceFrom(const Previous: TRuneProjectionFamilyState): TRuneProjectionFamilyChange;
begin
  if not SameShape(Previous) then
    Exit(pfcReproject);
  Result := pfcNone;
  case FKind of
    pfProgress:
      if FProgress <> Previous.FProgress then Result := pfcSetProgress;
    pfImage:
      if (Length(FImage) <> Length(Previous.FImage)) or ((Length(FImage) <> 0) and
        not CompareMem(@FImage[0], @Previous.FImage[0], Length(FImage))) then Result := pfcSetImage;
    pfSlider, pfNumber:
      if FNumber <> Previous.FNumber then Result := pfcPatchInput;
    pfDate:
      if (FDate.Kind <> Previous.FDate.Kind) or (FDate.Text <> Previous.FDate.Text) then Result := pfcPatchInput;
    pfCombo:
      if not SameOptions(Previous) then Result := pfcPatchComboOptions
      else if FSelected <> Previous.FSelected then Result := pfcPatchInput;
    pfRadio:
      if FSelected <> Previous.FSelected then Result := pfcPatchInput
  end
end;

function TRuneProjectionFamilyState.ToNodeFieldsJson: UnicodeString;
var B: TRuneJsonBuilder;
begin
  RequireValid;
  B := TRuneJsonBuilder.Create;
  try
    case FKind of
      pfProgress: B.Append('{"kind":"progress","value":' + NumberJson(FProgress) + '}');
      pfImage:
        begin
          B.Append('{"kind":"image","image_mode":' + RuneBindingQuote(ImageModes[FImageMode]));
          if Length(FImage) <> 0 then B.Append(',"image_png_hex":"' + ImageHex(FImage) + '"');
          B.Append('}')
        end;
    else
      B.Append('{"kind":"input"');
      if FReadOnly then B.Append(',"read_only":true');
      if FClosedPrompt <> '' then B.Append(',"placeholder":' + RuneBindingQuote(FClosedPrompt));
      if FSearch <> '' then B.Append(',"input_search":' + RuneBindingQuote(FSearch));
      if FEmpty <> '' then B.Append(',"input_empty":' + RuneBindingQuote(FEmpty));
      B.Append(',"input":{"type":' + RuneBindingQuote(InputNames[FKind]));
      case FKind of
        pfSlider, pfNumber:
          begin
            B.Append(',"min":' + NumberJson(FMin) + ',"max":' + NumberJson(FMax) + ',"step":' + NumberJson(FStep));
            if FKind = pfNumber then B.Append(',"integer":' + Flag(FInteger));
            B.Append(',"value":' + NumberJson(FNumber))
          end;
        pfDate: B.Append(',"value":' + Nullable(FDate.Text));
        pfCombo, pfRadio:
          begin
            B.Append(',"options":');
            AppendOptions(B, FOptions);
            B.Append(',"selected":' + Nullable(FSelected))
          end
      end;
      B.Append('}}')
    end;
    Result := B.Value
  finally
    B.Free
  end
end;

function TRuneProjectionFamilyState.ToInputOwnerJson(IncludeComboOptions: Boolean): UnicodeString;
var B: TRuneJsonBuilder;
begin
  RequireValid;
  if not (FKind in [pfSlider..pfRadio]) or (IncludeComboOptions and (FKind <> pfCombo)) then
    Bad('Projection owner input update does not match family');
  B := TRuneJsonBuilder.Create;
  try
    B.Append('{');
    case FKind of
      pfSlider, pfNumber: B.Append('"value":' + NumberJson(FNumber));
      pfDate: B.Append('"value":' + Nullable(FDate.Text));
      pfCombo, pfRadio:
        begin
          if IncludeComboOptions then
          begin
            B.Append('"options":');
            AppendOptions(B, FOptions);
            B.Append(',')
          end;
          B.Append('"selected":' + Nullable(FSelected))
        end
    end;
    B.Append('}');
    Result := B.Value
  finally
    B.Free
  end
end;

function TRuneProjectionFamilyState.DecodeChange(const EventName, Payload: UnicodeString;
  var Proposed: TRuneProjectionFamilyState): TRuneProjectionFamilyEvent;
var J: TRuneBindingJson;
  N: TRuneJsonValue;
  Candidate: TRuneProjectionFamilyState;
  V: Double;
  I: Integer;
begin
  Result := pfeRejected;
  if not (FKind in [pfSlider..pfRadio]) or FReadOnly or (EventName <> 'change') or
    (Length(Payload) = 0) or (Length(Payload) > MaxChangeUnits) then
    Exit;
  Candidate := Self;
  try
    J := TRuneBindingJson.Create(Payload);
    try
      if (J.Root.Kind <> jkObject) or (J.Root.Count <> 1) then
        Exit;
      case FKind of
        pfSlider, pfNumber:
          begin
            if not ReadNumber(J.Root.Field('value'), V) or (V < FMin) or (V > FMax) or
              ((FKind = pfSlider) and not ExactSingle(V)) or (FInteger and (Frac(V) <> 0)) then
              Exit;
            Candidate.FNumber := V
          end;
        pfDate:
          begin
            N := J.Root.Field('value');
            if N = nil then Exit;
            if N.Kind = jkNull then Candidate.FDate := TRuneCivil.Empty
            else if N.Kind = jkString then Candidate.FDate := TRuneCivil.Parse(rckCivilDate, N.Text)
            else Exit
          end;
        pfCombo, pfRadio:
          begin
            N := J.Root.Field('selected');
            if N = nil then Exit;
            if N.Kind = jkNull then Candidate.FSelected := ''
            else if N.Kind = jkString then
            begin
              if N.Text = '' then Exit;
              I := FindOption(N.Text);
              if (I < 0) or not FOptions[I].Enabled then Exit;
              Candidate.FSelected := N.Text
            end
            else Exit
          end
      end
    finally
      J.Free
    end
  except
    on ERuneError do Exit;
    on EMathError do Exit;
    on EConvertError do Exit
  end;
  if Candidate.SameValue(Self) then Result := pfeEqual
  else Result := pfeChanged;
  Proposed := Candidate
end;

end.
