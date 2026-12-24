// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControls;

{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneBridge, RuneErrors;

type
  /// <summary>Native widget kinds available through the required versioned control API; these are ordinary scene nodes, not Ribbon controls.</summary>
  TRuneControlKind = (rckLink, rckBadge, rckDivider, rckCard, rckAccordion, rckSegmented, rckSpinner, rckLoader, rckSkeleton, rckProgressCircle, rckDateRange, rckTime, rckDateTime, rckHoverCard,
    rckDrawer, rckSheet);
  /// <summary>Semantic theme tone; the native palette supplies the actual colors.</summary>
  TRuneBadgeTone = (rbtNeutral, rbtAccent, rbtSubtle, rbtWarning, rbtDanger, rbtSuccess);
  /// <summary>Axis along which a divider is drawn.</summary>
  TRuneControlOrientation = (rcoHorizontal, rcoVertical);
  /// <summary>Physical edge from which a native Drawer opens.</summary>
  TRuneDrawerEdge = (rdeLeft, rdeRight);
  /// <summary>Type of a local civil value. Missing differs from midnight and Gregorian year 0001.</summary>
  TRuneCivilKind = (rckEmptyCivil, rckCivilDate, rckCivilTime, rckCivilDateTime);

  /// <summary>Validated immutable calendar date / wall-clock time at whole-second precision, without time zone or locale.</summary>
  TRuneCivil = record
  private
    FKind: TRuneCivilKind;
    FText: string;
  public
    /// <summary>A missing value; valid as a clear or an unbounded interval endpoint.</summary>
    class function Empty: TRuneCivil; static;
    /// <summary>Make a Gregorian calendar date; valid years are 1 through 9999.</summary>
    class function Date(Year, Month, Day: Integer): TRuneCivil; static;
    /// <summary>Make a wall-clock time; leap seconds and fractions are not representable.</summary>
    class function Time(Hour, Minute, Second: Integer): TRuneCivil; static;
    /// <summary>Combine civil calendar and clock components; does not convert to or from UTC.</summary>
    class function DateTime(Year, Month, Day, Hour, Minute, Second: Integer): TRuneCivil; static;
    /// <summary>Parse canonical YYYY-MM-DD, HH:mm:ss, or YYYY-MM-DDTHH:mm:ss. Raises on any mismatch, invalid date or offset.</summary>
    class function Parse(AKind: TRuneCivilKind; const S: string): TRuneCivil; static;
    /// <summary>Typed discriminant including the empty value.</summary>
    property Kind: TRuneCivilKind read FKind;
    /// <summary>Canonical ISO text; an empty record returns the empty string, not an all-zero date.</summary>
    property Text: string read FText;
  end;

  /// <summary>Segment identity, accessible label and independent authored state. Labels need not be unique.</summary>
  TRuneControlChoice = record
    Key, LabelText: string;
    Enabled, Visible: Boolean;
    /// <summary>Make a segment using the exact, case-sensitive application identity.</summary>
    class function Make(const Key, LabelText: string; Enabled: Boolean = True; Visible: Boolean = True): TRuneControlChoice; static;
  end;

  /// <summary>Ordered, owned segment choices.</summary>
  TRuneControlChoices = array of TRuneControlChoice;

  /// <summary>An accordion section owns exactly one named direct scene child, including when collapsed.</summary>
  TRuneControlSection = record
    Key, LabelText, ChildName: string;
    Expanded, Enabled, Visible: Boolean;
    /// <summary>Associate an exact section key with a real, directly authored child node.</summary>
    class function Make(const Key, LabelText, ChildName: string; Expanded: Boolean = False; Enabled: Boolean = True; Visible: Boolean = True): TRuneControlSection; static;
  end;

  /// <summary>Ordered sections. Replacements must still name each original direct child exactly once.</summary>
  TRuneControlSections = array of TRuneControlSection;
  /// <summary>Fields that can participate in one quiet, checked owner transaction. Type and scene topology are not mutable here.</summary>
  TRuneControlField = (rcfLabel, rcfHref, rcfTone, rcfOrientation, rcfTitle, rcfDescription, rcfAccent, rcfMultiple, rcfSections, rcfOptions, rcfSelected, rcfRunning, rcfLines, rcfCircle, rcfValue,
    rcfStart, rcfEnd, rcfMin, rcfMax, rcfBody, rcfOpen, rcfEdge);
  /// <summary>Presence mask: omitted properties are untouched; present empty optionals are explicitly cleared.</summary>
  TRuneControlFields = set of TRuneControlField;

  /// <summary>One widget descriptor. Construct with its factory. Only properties defined for that kind may be submitted in a patch.</summary>
  TRuneControlSpec = record
    Kind: TRuneControlKind;
    LabelText, Href, Title, Description, Accent, SelectedKey, Body: string;
    Tone: TRuneBadgeTone;
    Orientation: TRuneControlOrientation;
    Edge: TRuneDrawerEdge;
    Multiple, Running, Circle, IsOpen: Boolean;
    Lines: Integer;
    Progress: Double;
    Options: TRuneControlChoices;
    Sections: TRuneControlSections;
    Value, StartDate, EndDate, Minimum, Maximum: TRuneCivil;
    /// <summary>Application-owned link: activation returns Href to the caller but never opens it.</summary>
    class function Link(const LabelText, Href: string): TRuneControlSpec; static;
    /// <summary>Passive text badge with a semantic palette tone.</summary>
    class function Badge(const LabelText: string; Tone: TRuneBadgeTone = rbtNeutral): TRuneControlSpec; static;
    /// <summary>Passive horizontal or vertical rule.</summary>
    class function Divider(Orientation: TRuneControlOrientation = rcoHorizontal): TRuneControlSpec; static;
    /// <summary>Card with real child nodes; an empty accent uses the theme, otherwise use #RRGGBB.</summary>
    class function Card(const Title: string; const Description: string = ''; const Accent: string = ''): TRuneControlSpec; static;
    /// <summary>Accordion with explicit associations between stable section keys and authored child Names.</summary>
    class function Accordion(const LabelText: string; Multiple: Boolean; const Sections: array of TRuneControlSection): TRuneControlSpec; static;
    /// <summary>Single selected segment; empty SelectedKey means unselected. Navigation uses stable IDs, not translated captions.</summary>
    class function Segmented(const LabelText: string; const Options: array of TRuneControlChoice; const SelectedKey: string = ''): TRuneControlSpec; static;
    /// <summary>Native busy spinner. Running is owner intent, not evidence that a hidden window draws frames.</summary>
    class function Spinner(const LabelText: string; Running: Boolean = True): TRuneControlSpec; static;
    /// <summary>Native activity loader. Turning Running off suppresses its motion.</summary>
    class function Loader(const LabelText: string; Running: Boolean = True): TRuneControlSpec; static;
    /// <summary>Line placeholder or single circular placeholder. Lines is between 1 and 4096.</summary>
    class function Skeleton(Lines: Integer = 1; Circle: Boolean = False; Running: Boolean = True): TRuneControlSpec; static;
    /// <summary>Determinate circular progress, using a finite fraction in [0,1].</summary>
    class function ProgressCircle(const LabelText: string; Value: Double): TRuneControlSpec; static;
    /// <summary>Inclusive local date range. Specify both endpoints or two Empty values; a lone endpoint is not a committed range.</summary>
    class function DateRange(const LabelText: string; const StartDate, EndDate: TRuneCivil): TRuneControlSpec; static;
    /// <summary>Nullable whole-second civil time. Set Minimum/Maximum to constrain the picker.</summary>
    class function Time(const LabelText: string; const Value: TRuneCivil): TRuneControlSpec; static;
    /// <summary>Nullable local date and time. No system time, offset or zone is read or changed.</summary>
    class function DateTime(const LabelText: string; const Value: TRuneCivil): TRuneControlSpec; static;
    /// <summary>Informational, nonmodal anchored hover card with optional real child content.</summary>
    class function HoverCard(const LabelText, Title: string; const Body: string = ''): TRuneControlSpec; static;
    /// <summary>Edge drawer with authored content and modal focus behavior.</summary>
    class function Drawer(const LabelText, Title, Body: string; Edge: TRuneDrawerEdge = rdeLeft): TRuneControlSpec; static;
    /// <summary>Bottom sheet with authored content and modal focus behavior on desktop.</summary>
    class function Sheet(const LabelText, Title: string; const Body: string = ''): TRuneControlSpec; static;
    /// <summary>Create just the widget JSON; the containing ordinary scene node owns name, dimensions, layout and children.</summary>
    function ToWidgetJson: string;
    /// <summary>Create an ordinary absolute-positioned leaf node using this descriptor. Use ToWidgetJson for authored containers and responsive scene layout.</summary>
    function ToNodeJson(const Name: string; X, Y, Width, Height: Double): string;
  end;

  /// <summary>Opaque optimistic-update token for a named ordinary or rich widget. Generation identifies its live tree; Revision identifies that widget's state.</summary>
  /// <remarks>Tree generations are nonzero and do not repeat across hosts in one loaded bridge module. They need not be consecutive.
  /// Compare for equality only, together with the original host and target ID. Never synthesize or persist these values.</remarks>
  TRuneControlVersion = record
    Generation, Revision: UInt64 end;
    /// <summary>Owned copy of one native snapshot; no borrowed JSON, strings or callback pointers are retained.</summary>
    TRuneControlState = record Id: string;
    Version: TRuneControlVersion;
    Widget: TRuneControlSpec;
  end;

  /// <summary>Committed application-facing actions. Hover previews, malformed input, dismissal drafts and owner updates are not fake commits.</summary>
  TRuneControlAction = (rcaActivate, rcaSelect, rcaToggle, rcaCommit, rcaOpen, rcaClose);
  /// <summary>User origin of an overlay open/close transition. Other control events carry rcrNone.</summary>
  TRuneControlReason = (rcrNone, rcrTrigger, rcrHover, rcrFocus, rcrEscape, rcrOutside, rcrClose, rcrSwipe);

  /// <summary>Typed user event. Id, kind, phase and payload are validated together before the event is returned.</summary>
  TRuneControlEvent = record
    TargetId: string;
    Kind: TRuneControlKind;
    Version: TRuneControlVersion;
    Action: TRuneControlAction;
    Href, Key: string;
    Expanded, IsOpen: Boolean;
    Reason: TRuneControlReason;
    Value, StartDate, EndDate: TRuneCivil;
  end;

  /// <summary>Portable control API. The caller owns the host, application thread and callback lifetime; no FMX dependency or second UI model.</summary>
  TRuneControl = record
    /// <summary>Read the native widget's current identity and owner-visible version; does not emit an event.</summary>
    class function ReadState(Host: PRuneHost; const TargetId: string): TRuneControlState; static;
    /// <summary>Commit only Fields of Desired.Widget against Desired.Id and Desired.Version. Omitted fields are untouched; present empty optionals clear.</summary>
    /// <remarks>ERuneControlStaleError leaves the current document intact. ReadState again and decide whether the intended edit still applies; never replay it automatically on a replacement host or tree.
    /// A rejected transaction leaves the native widget unchanged; a successful owner patch does not synthesize a user event.</remarks>
    class procedure ApplyAt(Host: PRuneHost; const Desired: TRuneControlState; Fields: TRuneControlFields); static;
    /// <summary>Recognize the two v1 event names before dispatching; all legacy event names remain independent.</summary>
    class function IsEvent(const EventName: string): Boolean; static;
    /// <summary>Decode a copied Unicode callback payload; rejects mismatched target, phase, action or incomplete state before calling application logic.</summary>
    class function DecodeEvent(const RoutedName, EventName, Payload: string): TRuneControlEvent; static;
  end;

  /// <summary>Wire spelling of a known ordinary widget type.</summary>
function RuneControlKindName(Kind: TRuneControlKind): string;
/// <summary>Wire spelling of a committed genuine user action.</summary>
function RuneControlActionName(Action: TRuneControlAction): string;
/// <summary>Wire reason of an overlay transition, or empty for an unrelated event.</summary>
function RuneControlReasonName(Reason: TRuneControlReason): string;

implementation

uses
{$IFDEF FPC} SysUtils, Math, fpjson, jsonparser,
{$ELSE} System.SysUtils, System.Math, System.JSON, System.Generics.Collections,
{$ENDIF}
  RuneWireUtf8;

const
  KindNames: array [TRuneControlKind] of string = ('link', 'badge', 'divider', 'card', 'accordion', 'segmented', 'spinner', 'loader', 'skeleton', 'progress_circle', 'date_range', 'time', 'date_time',
    'hover_card', 'drawer', 'sheet');
  ToneNames: array [TRuneBadgeTone] of string = ('neutral', 'accent', 'subtle', 'warning', 'danger', 'success');
  OrientationNames: array [TRuneControlOrientation] of string = ('horizontal', 'vertical');
  EdgeNames: array [TRuneDrawerEdge] of string = ('left', 'right');
  ActionNames: array [TRuneControlAction] of string = ('activate', 'select', 'toggle', 'commit', 'open', 'close');
  ReasonNames: array [TRuneControlReason] of string = ('', 'trigger', 'hover', 'focus', 'escape', 'outside', 'close', 'swipe');
  FieldNames: array [TRuneControlField] of string = ('label', 'href', 'tone', 'orientation', 'title', 'description', 'accent', 'multiple', 'sections', 'options', 'selected', 'running', 'lines',
    'circle', 'value', 'start', 'end', 'min', 'max', 'body', 'open', 'edge');
  Allowed: array [TRuneControlKind] of TRuneControlFields = ([rcfLabel, rcfHref], [rcfLabel, rcfTone], [rcfOrientation], [rcfTitle, rcfDescription, rcfAccent], [rcfLabel, rcfMultiple, rcfSections],
    [rcfLabel, rcfOptions, rcfSelected], [rcfLabel, rcfRunning], [rcfLabel, rcfRunning], [rcfLines, rcfCircle, rcfRunning], [rcfLabel, rcfValue], [rcfLabel, rcfStart, rcfEnd, rcfMin, rcfMax],
    [rcfLabel, rcfValue, rcfMin, rcfMax], [rcfLabel, rcfValue, rcfMin, rcfMax], [rcfLabel, rcfTitle, rcfBody, rcfOpen], [rcfLabel, rcfTitle, rcfBody, rcfOpen, rcfEdge],
    [rcfLabel, rcfTitle, rcfBody, rcfOpen]);
  JsonLimit = 16 * 1024 * 1024; // host tree bound; do not allocate unbounded input from an unmanaged callback

procedure Bad(const Detail: string);
begin
  raise ERuneBridgeInputError.CreateStatus('control v1', RUNE_BAD_DATA, Detail)
end;

procedure Protocol(const Detail: string);
begin
  raise ERuneProtocolError.Create('Invalid control v1 JSON: ' + Detail)
end;

function RuneControlKindName(Kind: TRuneControlKind): string;
begin
  if Ord(Kind) > Ord(High(KindNames)) then
    Bad('Unknown widget kind');
  Result := KindNames[Kind]
end;

function RuneControlActionName(Action: TRuneControlAction): string;
begin
  if Ord(Action) > Ord(High(ActionNames)) then
    Bad('Unknown widget action');
  Result := ActionNames[Action]
end;

function RuneControlReasonName(Reason: TRuneControlReason): string;
begin
  if Ord(Reason) > Ord(High(ReasonNames)) then
    Bad('Unknown transition reason');
  Result := ReasonNames[Reason]
end;

function Padded(V, Digits: Integer): string;
var
  I: Integer;
begin
  SetLength(Result, Digits);
  for I := Digits downto 1 do
  begin
    Result[I] := Char(48 + V mod 10);
    V := V div 10
  end
end;

class function TRuneCivil.Empty: TRuneCivil;
begin
  Result := Default (TRuneCivil)
end;

class function TRuneCivil.Date(Year, Month, Day: Integer): TRuneCivil;
var
  T: TDateTime;
begin
  if (Year < 1) or (Year > 9999) or (Month < 1) or (Month > 12) or (Day < 1) or (Day > 31) or not TryEncodeDate(Word(Year), Word(Month), Word(Day), T) then
    Bad('Invalid Gregorian date');
  Result.FKind := rckCivilDate;
  Result.FText := Padded(Year, 4) + '-' + Padded(Month, 2) + '-' + Padded(Day, 2);
end;

class function TRuneCivil.Time(Hour, Minute, Second: Integer): TRuneCivil;
begin
  if (Hour < 0) or (Hour > 23) or (Minute < 0) or (Minute > 59) or (Second < 0) or (Second > 59) then
    Bad('Invalid local time');
  Result.FKind := rckCivilTime;
  Result.FText := Padded(Hour, 2) + ':' + Padded(Minute, 2) + ':' + Padded(Second, 2);
end;

class function TRuneCivil.DateTime(Year, Month, Day, Hour, Minute, Second: Integer): TRuneCivil;
var
  D, T: TRuneCivil;
begin
  D := Date(Year, Month, Day);
  T := Time(Hour, Minute, Second);
  Result.FKind := rckCivilDateTime;
  Result.FText := D.Text + 'T' + T.Text
end;

class function TRuneCivil.Parse(AKind: TRuneCivilKind; const S: string): TRuneCivil;
  function Digits(At, N: Integer): Integer;
  var
    I: Integer;
  begin
    Result := 0;
    for I := At to At + N - 1 do
    begin
      if (S[I] < '0') or (S[I] > '9') then
        Bad('Expected ASCII date/time digits');
      Result := Result * 10 + Ord(S[I]) - 48;
    end
  end;

begin
  case AKind of
    rckCivilDate:
      begin
        if Length(S) <> 10 then
          Bad('Expected YYYY-MM-DD');
        Result := Date(Digits(1, 4), Digits(6, 2), Digits(9, 2))
      end;
    rckCivilTime:
      begin
        if Length(S) <> 8 then
          Bad('Expected HH:mm:ss');
        Result := Time(Digits(1, 2), Digits(4, 2), Digits(7, 2))
      end;
    rckCivilDateTime:
      begin
        if Length(S) <> 19 then
          Bad('Expected YYYY-MM-DDTHH:mm:ss');
        Result := DateTime(Digits(1, 4), Digits(6, 2), Digits(9, 2), Digits(12, 2), Digits(15, 2), Digits(18, 2))
      end;
    rckEmptyCivil:
      Result := Empty;
  else
    Bad('Unknown civil value type');
    Result := Empty
  end;
  if S <> Result.Text then
    Bad('Noncanonical civil value, timezone or fractional second');
end;

class function TRuneControlChoice.Make(const Key, LabelText: string; Enabled, Visible: Boolean): TRuneControlChoice;
begin
  Result.Key := Key;
  Result.LabelText := LabelText;
  Result.Enabled := Enabled;
  Result.Visible := Visible
end;

class function TRuneControlSection.Make(const Key, LabelText, ChildName: string; Expanded, Enabled, Visible: Boolean): TRuneControlSection;
begin
  Result.Key := Key;
  Result.LabelText := LabelText;
  Result.ChildName := ChildName;
  Result.Expanded := Expanded;
  Result.Enabled := Enabled;
  Result.Visible := Visible
end;

function NewSpec(K: TRuneControlKind; const L: string): TRuneControlSpec;
begin
  Result := Default (TRuneControlSpec);
  Result.Kind := K;
  Result.LabelText := L;
  Result.Running := True;
  Result.Lines := 1
end;

class function TRuneControlSpec.Link(const LabelText, Href: string): TRuneControlSpec;
begin
  Result := NewSpec(rckLink, LabelText);
  Result.Href := Href
end;

class function TRuneControlSpec.Badge(const LabelText: string; Tone: TRuneBadgeTone): TRuneControlSpec;
begin
  Result := NewSpec(rckBadge, LabelText);
  Result.Tone := Tone
end;

class function TRuneControlSpec.Divider(Orientation: TRuneControlOrientation): TRuneControlSpec;
begin
  Result := NewSpec(rckDivider, '');
  Result.Orientation := Orientation
end;

class function TRuneControlSpec.Card(const Title, Description, Accent: string): TRuneControlSpec;
begin
  Result := NewSpec(rckCard, '');
  Result.Title := Title;
  Result.Description := Description;
  Result.Accent := Accent
end;

class function TRuneControlSpec.Accordion(const LabelText: string; Multiple: Boolean; const Sections: array of TRuneControlSection): TRuneControlSpec;
var
  I: Integer;
begin
  if Length(Sections) > 4096 then
    Bad('Too many accordion sections');
  Result := NewSpec(rckAccordion, LabelText);
  Result.Multiple := Multiple;
  SetLength(Result.Sections, Length(Sections));
  for I := 0 to High(Sections) do
    Result.Sections[I] := Sections[I];
end;

class function TRuneControlSpec.Segmented(const LabelText: string; const Options: array of TRuneControlChoice; const SelectedKey: string): TRuneControlSpec;
var
  I: Integer;
begin
  if Length(Options) > 4096 then
    Bad('Too many segments');
  Result := NewSpec(rckSegmented, LabelText);
  Result.SelectedKey := SelectedKey;
  SetLength(Result.Options, Length(Options));
  for I := 0 to High(Options) do
    Result.Options[I] := Options[I];
end;

class function TRuneControlSpec.Spinner(const LabelText: string; Running: Boolean): TRuneControlSpec;
begin
  Result := NewSpec(rckSpinner, LabelText);
  Result.Running := Running
end;

class function TRuneControlSpec.Loader(const LabelText: string; Running: Boolean): TRuneControlSpec;
begin
  Result := NewSpec(rckLoader, LabelText);
  Result.Running := Running
end;

class function TRuneControlSpec.Skeleton(Lines: Integer; Circle, Running: Boolean): TRuneControlSpec;
begin
  Result := NewSpec(rckSkeleton, '');
  Result.Lines := Lines;
  Result.Circle := Circle;
  Result.Running := Running
end;

class function TRuneControlSpec.ProgressCircle(const LabelText: string; Value: Double): TRuneControlSpec;
begin
  Result := NewSpec(rckProgressCircle, LabelText);
  Result.Progress := Value
end;

class function TRuneControlSpec.DateRange(const LabelText: string; const StartDate, EndDate: TRuneCivil): TRuneControlSpec;
begin
  Result := NewSpec(rckDateRange, LabelText);
  Result.StartDate := StartDate;
  Result.EndDate := EndDate
end;

class function TRuneControlSpec.Time(const LabelText: string; const Value: TRuneCivil): TRuneControlSpec;
begin
  Result := NewSpec(rckTime, LabelText);
  Result.Value := Value
end;

class function TRuneControlSpec.DateTime(const LabelText: string; const Value: TRuneCivil): TRuneControlSpec;
begin
  Result := NewSpec(rckDateTime, LabelText);
  Result.Value := Value
end;

function Panel(K: TRuneControlKind; const L, T, B: string): TRuneControlSpec;
begin
  Result := NewSpec(K, L);
  Result.Title := T;
  Result.Body := B
end;

class function TRuneControlSpec.HoverCard(const LabelText, Title, Body: string): TRuneControlSpec;
begin
  Result := Panel(rckHoverCard, LabelText, Title, Body)
end;

class function TRuneControlSpec.Drawer(const LabelText, Title, Body: string; Edge: TRuneDrawerEdge): TRuneControlSpec;
begin
  Result := Panel(rckDrawer, LabelText, Title, Body);
  Result.Edge := Edge
end;

class function TRuneControlSpec.Sheet(const LabelText, Title, Body: string): TRuneControlSpec;
begin
  Result := Panel(rckSheet, LabelText, Title, Body)
end;

{$I RuneControls.Write.inc}
{$I RuneControls.Read.inc}

end.
