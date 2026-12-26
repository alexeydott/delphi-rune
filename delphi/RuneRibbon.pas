// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRibbon;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}
  SysUtils, Classes,
{$ELSE}
  System.SysUtils, System.Classes,
{$ENDIF}
  RuneBridge, RuneErrors, RuneControls, RuneRibbonDates;

type
  /// <summary>A dropdown value with a stable item ID independent of its position or translated label.</summary>
  TRuneRibbonItem = record
    Id, LabelText: string;
    Visible, Enabled: Boolean;
    /// <summary>Construct an enabled, visible item.</summary>
    class function Make(const AnId, ALabel: string): TRuneRibbonItem; static;
  end;

  /// <summary>Ordered owned dropdown items.</summary>
  TRuneRibbonItems = array of TRuneRibbonItem;
  /// <summary>Ordered control or tab IDs.</summary>
  TRuneRibbonIds = array of string;

  /// <summary>Opaque version of one loaded Ribbon document; both fields must match for a checked owner update.</summary>
  /// <remarks>A successful XML import obtains a nonzero generation distinct from other imports across hosts in the same loaded bridge module.
  /// A refresh or a value change does not replace that generation. Never synthesize, order or persist tokens; read them from this Ribbon.</remarks>
  TRuneRibbonVersion = record
    Generation, Revision: UInt64;
  end;

  /// <summary>Distinct owner search text state. Empty text is not Null or Unset.</summary>
  TRuneRibbonSearchValueKind = (rsvText,rsvNull,rsvUnset);
  /// <summary>Typed exact single-line owner value; explicit empty Text, Null and Unset remain distinct.</summary>
  TRuneRibbonSearchValue = record
    /// <summary>Exact Text, Null, or Unset state, including explicit empty Text.</summary>
    Kind:TRuneRibbonSearchValueKind;
    /// <summary>Exact single-line Unicode text; empty for Null and Unset.</summary>
    Text:string;
    /// <summary>Validate the explicit state, Unicode single-line text and bounded scalar form without changing it.</summary>
    procedure Validate;
    /// <summary>Construct and validate one typed owner value without invoking a source command.</summary>
    class function Make(AKind:TRuneRibbonSearchValueKind;const AText:string):TRuneRibbonSearchValue;static;
  end;
  /// <summary>Explicit native Search submit trigger: Enter, configured Shift+Enter, or authored submit glyph.</summary>
  TRuneRibbonSearchTrigger = (rstEnter,rstShiftEnter,rstGlyph);
  /// <summary>Local presentation-only draft or Clear event, never a Search submit or receipt.</summary>
  TRuneRibbonSearchLocalKind = (rslDraft,rslClear);
  /// <summary>Current authoritative search model metadata, not the retained edit draft.</summary>
  TRuneRibbonSearchState = record
    /// <summary>Current authoritative value, not the live retained draft.</summary>
    Value:TRuneRibbonSearchValue;
    /// <summary>Exact authored local draft, explicit submit, and composite-only Clear routes.</summary>
    OnDraft,OnSubmit,OnClear:string;
    /// <summary>Whether the field has two authored glyphs and accepts Shift+Enter submission.</summary>
    Composite,ShiftEnter:Boolean;
    /// <summary>Logical field width and exact maximum Unicode scalar count.</summary>
    Width,MaxLength:Integer;
  end;
  /// <summary>Owner search readback replaces value and explicit state atomically.</summary>
  TRuneRibbonSearchDelta = record
    /// <summary>New authoritative typed value to publish at the expected model version.</summary>
    Value:TRuneRibbonSearchValue;
    /// <summary>Create a typed authoritative Search value/state replacement for a checked model update.</summary>
    class function SetValue(const AValue:TRuneRibbonSearchValue):TRuneRibbonSearchDelta;static;
  end;
  /// <summary>Editor specialization. Other Ribbon controls use rekNone.</summary>
  TRuneRibbonEditorKind = (rekNone, rekEdit, rekCombo, rekSpin, rekFont, rekDate);
  /// <summary>Where Rune found a family, or rfsUnavailable for an absent selection.</summary>
  TRuneRibbonFontSource = (rfsUnavailable, rfsPrivate, rfsSystem);

  /// <summary>One canonical font family available to the model at XML import time.</summary>
  TRuneRibbonFontFamily = record
    Name: string;
    Source: TRuneRibbonFontSource;
  end;

  /// <summary>Independent copy of the sorted private/system font catalog. Reading it never installs a font.</summary>
  TRuneRibbonFontFamilies = array of TRuneRibbonFontFamily;

  /// <summary>Symbolic names declared in XML, never evaluated as Delphi methods by this wrapper.</summary>
  TRuneRibbonCallbacks = record
    OnAction, GetLabel, GetVisible, GetEnabled, GetPressed, GetItemCount, GetItemLabel, GetSelectedItemIndex: string;
    /// <summary>Slider preview route and optional numeric/indeterminate getters; empty if not declared.</summary>
    OnPreview, GetValue, GetIndeterminate: string;
    /// <summary>Editor commit route and committed text provider; neither is called for a draft or IME preedit.</summary>
    OnChange, GetText: string;
    /// <summary>Optional authored civil-date state getter. Never invoked by the wire decoder.</summary>
    GetDateValue: string;
  end;

  /// <summary>The source of a custom command icon. Built-in Office symbols remain available separately as ImageMso.</summary>
  TRuneRibbonIconKind = (rikNone, rikFont, rikSvg, rikPng);

  /// <summary>An exact font glyph/ligature, self-contained SVG text, or private PNG bytes. No filenames or URLs are resolved through the markup.</summary>
  TRuneRibbonIcon = record
    Kind: TRuneRibbonIconKind;
    FontFamily, GlyphText, SvgText: string;
    /// <summary>A private, encoded PNG file, not a filename. It is copied when crossing the ABI.</summary>
    PngBytes: TBytes;
    /// <summary>Describe a glyph or ligature from an explicitly registered private or installed family. The renderer does not substitute a fallback face.</summary>
    class function Font(const Family, Glyph: string): TRuneRibbonIcon; static;
    /// <summary>Describe an inline, self-contained vector icon validated by the native SVG reader.</summary>
    class function Svg(const Markup: string): TRuneRibbonIcon; overload; static;
    /// <summary>Read a bounded UTF-8 SVG from the current stream position, including non-seekable streams. Never opens a resource reference.</summary>
    class function Svg(Stream: TStream): TRuneRibbonIcon; overload; static;
    /// <summary>Copy a caller-provided PNG byte sequence (64 KiB maximum). Native validation checks the actual image before accepting the model.</summary>
    class function Png(const Bytes: TBytes): TRuneRibbonIcon; overload; static;
    /// <summary>Read at most 64 KiB of private PNG bytes from the current stream position; neither seeks nor takes ownership.</summary>
    class function Png(Stream: TStream): TRuneRibbonIcon; overload; static;
  end;

  /// <summary>Ribbon layout size of a button, toggle, menu or split button. Normal is the default.</summary>
  TRuneRibbonSize = (rrsNormal, rrsSmall, rrsLarge);
  /// <summary>Optional caption presentation for authored large buttons, toggles, menus and split buttons. Smaller responsive faces are unchanged.</summary>
  TRuneRibbonLargeLabelLayout = (rrllSingleLine, rrllWrap);
  /// <summary>Presentation of an existing binary toggle command. The checkbox face keeps the same pressed state and owner action.</summary>
  TRuneRibbonTogglePresentation = (rrtpButton, rrtpCheckbox);
{$I RuneRibbon.SurfaceTypes.inc}

  /// <summary>Copy of one ribbon control and its static metadata and current resolved state.</summary>
  TRuneRibbonControl = record
    Id, Parent, Kind, LabelText, Tag, Keytip, ImageMso, Size: string;
    /// <summary>Authored large-face caption preference; an omitted preference is single-line. Narrow or short surfaces may demote the face.</summary>
    LargeLabelLayout: TRuneRibbonLargeLabelLayout;
    /// <summary>Optional binary toggle presentation. An omitted property means the original toggle button.</summary>
    TogglePresentation: TRuneRibbonTogglePresentation;
    /// <summary>Application-owned hyperlink target and help text. No URL or command is launched by the bridge.</summary>
    Href, Tooltip: string;
    /// <summary>Signed 32-bit properties. Consult the corresponding Has flag before reading; zero is a valid value.</summary>
    Min, Max, Step, Value: Integer;
    /// <summary>Slider, spin and progress have bounds/value; slider and spin also have a step.</summary>
    HasMin, HasMax, HasStep, HasValue: Boolean;
    /// <summary>Progress display mode and slider zoom-button presentation respectively; false for other kinds.</summary>
    Indeterminate, ZoomButtons: Boolean;
    /// <summary>Committed text only, not the current edit/IME draft. An empty string is valid when HasText is true.</summary>
    Text: string;
    HasText: Boolean;
    /// <summary>Only a DateField has authoritative civil-date state. Empty is explicit null.</summary>
    HasDate: Boolean;
    DateState: TRuneRibbonDateState;
    /// <summary>Source-owned search composite or editor-only field, never a legacy edit.</summary>
    HasSearch:Boolean;
    /// <summary>Committed source model metadata only; never the live retained editor draft.</summary>
    SearchState:TRuneRibbonSearchState;
    /// <summary>Width in device-independent units and maximum permitted Unicode scalar count. Has flags distinguish absent properties.</summary>
    Width, MaxLength: Integer;
    HasWidth, HasMaxLength: Boolean;
    /// <summary>True for an editable combo, not a way to identify another editor. Consult HasEditable before reading.</summary>
    HasEditable, Editable: Boolean;
    /// <summary>Font picker only. An imported missing family retains its text, has FontAvailable=false and rfsUnavailable.</summary>
    HasFontAvailable, FontAvailable: Boolean;
    FontSource: TRuneRibbonFontSource;
    /// <summary>Resolved custom source, or rikNone when a built-in symbol or no icon is assigned.</summary>
    Icon: TRuneRibbonIcon;
    Visible, Enabled, Pressed: Boolean;
    /// <summary>Zero-based index or -1 for no selection.</summary>
    SelectedIndex: Integer;
    Items: TRuneRibbonItems;
    Children: TRuneRibbonIds;
    Callbacks: TRuneRibbonCallbacks;
    /// <summary>True only for a native collection (including an enabled recent-files page); an empty collection is not the same as an absent one.</summary>
    HasCollection: Boolean;
    /// <summary>Whether this page owns a recent-entry list and its authored width (DIP) and optional caption.</summary>
    Recent: Boolean;
    RecentWidth: Integer;
    RecentLabel: string;
    Collection: TRuneRibbonCollection;
    /// <summary>Optional contextual group accent; its presence does not imply the group is visible or active.</summary>
    Accent: TRuneRibbonOptionalColor;
    /// <summary>Inspect the structural or collection kind without testing translated labels.</summary>
    function SurfaceKind: TRuneRibbonSurfaceKind;
    /// <summary>Read the native size as a typed value; an omitted size defaults to normal.</summary>
    function ButtonSize: TRuneRibbonSize;
    /// <summary>Return the exact typed editor specialization without interpreting a caption or XML spelling.</summary>
    function EditorKind: TRuneRibbonEditorKind;
    /// <summary>Stable item ID for a selected dropdown/combobox item, or empty for a free-text/unselected value.</summary>
    function SelectedItemId: string;
  end;

  /// <summary>An owned array of control descriptions; ordered children and tabs retain their XML order.</summary>
  TRuneRibbonControls = array of TRuneRibbonControl;

  /// <summary>Owned copy of one atomic Ribbon state, including its import generation and document revision. Neither field identifies a control inside the Ribbon.</summary>
  TRuneRibbonSnapshot = record
    Generation, Revision: UInt64;
    ActiveTab: string;
    Tabs: TRuneRibbonIds;
    Controls: TRuneRibbonControls;
    /// <summary>A model-wide font list captured at import, not an operating-system install or a live polling API.</summary>
    FontFamilies: TRuneRibbonFontFamilies;
    /// <summary>Declared toolbars and navigation state. A null surface means it was not authored; missing snapshot fields are protocol errors.</summary>
    Qat: TRuneRibbonQat;
    Backstage: TRuneRibbonBackstage;
    /// <summary>Fixed utility placements; Present=False for markup without a utilities group.</summary>
    Utilities: TRuneRibbonUtilities;
    /// <summary>Ordered context group IDs. Read each via Control; its actual tabs are its Children.</summary>
    ContextGroups: TRuneRibbonIds;
    /// <summary>Commands declared outside tabs, including targets referenced by the Quick Access Toolbar.</summary>
    Commands: TRuneRibbonIds;
    /// <summary>Capture this Ribbon's version for a later UpdateAt. It is stale after reimport, tree replacement or host recreation, even when the new document reuses its IDs.</summary>
    function Version: TRuneRibbonVersion;
    /// <summary>Find an exact case-sensitive control ID without raising. On a miss Value is cleared. Structural events may identify a surface rather than a command.</summary>
    function TryControl(const Id: string; out Value: TRuneRibbonControl): Boolean;
    /// <summary>Resolve a fixed utility placement to its canonical control in this snapshot. On a miss Value is cleared; no host call is made.</summary>
    function TryUtilityTarget(const PlacementId: string; out Value: TRuneRibbonControl): Boolean;
    /// <summary>Find one exact, case-sensitive control ID, or raise ERuneRibbonError.</summary>
    function Control(const Id: string): TRuneRibbonControl;
  end;

  /// <summary>Transient preview/cancel, committed owner-visible change, an explicit request, or an ordinary legacy action.</summary>
  TRuneRibbonEventPhase = (repNone, repPreview, repCommit, repCancel, repRequest);

  /// <summary>Copied user event. A preview contains a candidate value; the committed snapshot is unchanged.</summary>
  TRuneRibbonEvent = record
    EventKind, Id, Kind, Callback, Tag, ItemId: string;
    /// <summary>SourceName preserves the raw protocol string. A fixed utility or QAT command carries the canonical Id and a distinct placement SourceId; it is one invocation.</summary>
    Source: TRuneRibbonEventSource;
    SourceName, SourceId, Action: string;
    /// <summary>The known structural action; raw Action is always retained for future values.</summary>
    SurfaceAction: TRuneRibbonSurfaceAction;

    /// <summary>The recent entry's application tag; a QAT move's destination ID (empty means end). No action is implied.</summary>
    ItemTag, BeforeId: string;
    /// <summary>QAT navigation state only when supplied in this event (including Pinned=False).</summary>
    HasPinned, Pinned, HasQatPosition: Boolean;
    QatPosition: TRuneRibbonQatPosition;
    /// <summary>Candidate or committed color and Automatic, as supplied by the actual event. Black and false are both valid values.</summary>
    Color: TRuneRibbonOptionalColor;
    HasAutomatic, Automatic: Boolean;
    /// <summary>Explicit No Color candidate/selection. It neither implies white nor overlaps Automatic.</summary>
    HasNoColor, NoColor: Boolean;
    /// <summary>Exact newest-first undo prefix. Count is supplied by the event, never inferred from an application history.</summary>
    UndoIds: TRuneRibbonIds;
    HasCount: Boolean;
    Count: Integer;
    /// <summary>Backstage navigation information; HasOpen disambiguates a close from an unrelated command.</summary>
    HasOpen, Open: Boolean;
    ActivePage: string;
    /// <summary>Original XML callbacks as reported by a numeric event; Callback is the actual route for this occurrence.</summary>
    DeclaredAction, DeclaredPreview: string;
    /// <summary>Original onChange name, when supplied. Callback is the actual dispatch route.</summary>
    DeclaredChange: string;
    /// <summary>Private/system provenance of a committed font choice. Empty font and other event kinds use rfsUnavailable.</summary>
    FontSource: TRuneRibbonFontSource;
    /// <summary>True even for a committed empty string. Spin events carry Value, not formatted text.</summary>
    HasText: Boolean;
    Text: string;
    /// <summary>Only a genuine native-local DateField commit carries this typed civil value and explicit reason.</summary>
    HasDate: Boolean;
    DateChange: TRuneRibbonDateChange;
    /// <summary>Hyperlink target as inert application data; absent for other actions.</summary>
    Href: string;
    /// <summary>Reported phase: transient preview/cancel, committed change or routed command, explicit owner request, or no phase on legacy actions.</summary>
    Phase: TRuneRibbonEventPhase;
    /// <summary>True only when this event carries a signed numeric value, including zero.</summary>
    HasValue: Boolean;
    /// <summary>Numeric candidate for preview or committed value for change. Undefined unless HasValue.</summary>
    Value: Integer;
    Generation, Revision: UInt64;
    HasPressed, Pressed: Boolean;
    /// <summary>Zero-based selected index, or -1 when the action has no list selection.</summary>
    SelectedIndex: Integer;
    /// <summary>Identify a compound or structural event without relying on the translated caption.</summary>
    function SurfaceKind: TRuneRibbonSurfaceKind;
    /// <summary>Version delivered with this event; use it for an optional guarded reentrant UpdateAt.</summary>
    function Version: TRuneRibbonVersion;
  end;

  /// <summary>State fields that a Delphi provider wants to replace together.</summary>
  TRuneRibbonField = (rrLabel, rrTag, rrKeytip, rrImage, rrEnabled, rrVisible, rrPressed, rrItems, rrSelection, rrIcon, rrSize, rrMin, rrMax, rrStep, rrValue, rrIndeterminate, rrZoomButtons, rrHref,
    rrTooltip, rrText, rrMaxLength, rrWidth, rrEditable, rrCollection, rrAccent, rrLargeLabelLayout, rrTogglePresentation, rrDate, rrSearch);
  /// <summary>Explicit field mask: false, an empty item list and clearing selection are distinct from omission.</summary>
  TRuneRibbonFields = set of TRuneRibbonField;

  /// <summary>Delta for a control. Empty SelectedId clears selection. Supply rrIcon or rrImage, never both. Clearing either removes any active icon.</summary>
  TRuneRibbonDelta = record
    Fields: TRuneRibbonFields;
    LabelText, Tag, Keytip, ImageMso, SelectedId: string;
    /// <summary>Editor text (empty clears), Unicode scalar limit, width in DIP and combo editable flag; omitted unless selected in Fields.</summary>
    Text: string;
    MaxLength, Width: Integer;
    Editable: Boolean;
    /// <summary>Only fields selected in Fields are submitted. Use rrTooltip with an empty string to clear a tooltip.</summary>
    Href, Tooltip: string;
    /// <summary>Signed 32-bit numeric fields. A complete range change can be applied atomically.</summary>
    Min, Max, Step, Value: Integer;
    /// <summary>Progress indicator and slider zoom controls; false is distinct from an omitted patch.</summary>
    Indeterminate, ZoomButtons: Boolean;
    Icon: TRuneRibbonIcon;
    Size: TRuneRibbonSize;
    /// <summary>Set rrLargeLabelLayout to update the authored large-face caption preference.</summary>
    LargeLabelLayout: TRuneRibbonLargeLabelLayout;
    /// <summary>Set rrTogglePresentation to select a binary toggle button or the checkbox face.</summary>
    TogglePresentation: TRuneRibbonTogglePresentation;
    /// <summary>Set rrDate to submit the selected date fields in the same checked Ribbon transaction.</summary>
    DateDelta: TRuneRibbonDateDelta;
    /// <summary>Set rrSearch to publish typed authoritative search text/state.</summary>
    SearchDelta:TRuneRibbonSearchDelta;
    Visible, Enabled, Pressed: Boolean;
    Items: TRuneRibbonItems;
    /// <summary>Control-local collection changes, submitted only when rrCollection is selected.</summary>
    Collection: TRuneRibbonCollectionDelta;
    /// <summary>Contextual tab accent. Select rrAccent and None to clear it if the model allows it.</summary>
    Accent: TRuneRibbonOptionalColor;
  end;

  /// <summary>One control delta inside a version-checked owner transaction.</summary>
  TRuneRibbonControlUpdate = record
    Id: string;
    Delta: TRuneRibbonDelta;
  end;

  /// <summary>Ordered control changes in one native patch, not a loop of intermediate revisions.</summary>
  TRuneRibbonControlUpdates = array of TRuneRibbonControlUpdate;
  /// <summary>Root-level changes explicitly supplied in a transaction; zero, false and empty lists do not mean omission.</summary>
  TRuneRibbonModelField = (rmfControls, rmfActiveTab, rmfQatItems, rmfQatPosition, rmfBackstageOpen, rmfBackstagePage, rmfQatVisible, rmfUtilitiesLabel, rmfUtilitiesKeytip, rmfUtilitiesVisible);
  /// <summary>The explicit set of transaction fields.</summary>
  TRuneRibbonModelFields = set of TRuneRibbonModelField;

  /// <summary>Document-wide transaction, optionally mixing canonical controls, utilities metadata, context/tab selection, QAT customization and Backstage navigation.</summary>
  TRuneRibbonModelDelta = record
    Fields: TRuneRibbonModelFields;
    Controls: TRuneRibbonControlUpdates;
    ActiveTab, BackstagePage: string;
    QatItems: TRuneRibbonQatItems;
    QatPosition: TRuneRibbonQatPosition;
    /// <summary>Set rmfQatVisible to hide/show the toolbar without replacing its placements.</summary>
    QatVisible: Boolean;
    BackstageOpen: Boolean;
    /// <summary>Optional group metadata. Label must be nonempty; an explicitly empty keytip disables its shortcut. Item IDs and order are immutable until reimport.</summary>
    UtilitiesLabel, UtilitiesKeytip: string;
    /// <summary>Used only with rmfUtilitiesVisible. Changing the group does not change any target's own visibility or enabled state.</summary>
    UtilitiesVisible: Boolean;
  end;

  /// <summary>The application handles the action after Rune commits it; reentrant reads and patches are permitted.</summary>
  TRuneRibbonAction = procedure(const Event: TRuneRibbonEvent) of object;
  /// <summary>Supply only fields requested by registered Delphi logic. No callback is invoked during drawing.</summary>
  TRuneRibbonProvider = procedure(const Current: TRuneRibbonControl; var Delta: TRuneRibbonDelta) of object;

  /// <summary>A thread-confined controller of one named Ribbon node on a borrowed host, independent of FMX.</summary>
  /// <remarks>Keep the host alive through callbacks and controller use. Do not destroy/reload it inside an action.
  /// Dispatch an incoming copied event via HandleEvent from the host callback or a registered TRuneDispatcher handler.
  /// Programmatic updates do not echo user actions. Owner lifecycle changes during a caller stream read
  /// or a synchronous Refresh provider must be deferred until the operation returns.</remarks>
  TRuneRibbon = class
  private
    FHost: PRuneHost;
    FName: string;
    FNameUtf8: UTF8String;
    FRefreshing, FReadingStream: Boolean;
    FOnAction, FOnPreview, FOnChange, FOnNavigation: TRuneRibbonAction;
    FOnResolve: TRuneRibbonProvider;
    procedure ApplyOne(const Id: string; const Delta: TRuneRibbonDelta);
    procedure ImportBytes(const Xml: UTF8String);
    procedure BeginStreamRead;
    function GetOperationActive: Boolean;
  public
    /// <summary>Attach to an existing named kind=ribbon node without loading or replacing the host tree.</summary>
    constructor Create(AHost: PRuneHost; const NodeName: string);
    /// <summary>Whether this wrapper is consuming a caller stream or resolving a property provider.</summary>
    /// <remarks>The owning controller refuses lifecycle transitions while this is true. Raw callers must
    /// still keep the borrowed host and wrapper alive through such operations.</remarks>
    property OperationActive: Boolean read GetOperationActive;
    /// <summary>Replace a host's entire tree with a form containing a single ribbon node. Call only when no other content needs preserving.</summary>
    class procedure PrepareStandalone(AHost: PRuneHost; const NodeName: string; ClientWidth: Integer = 960; ClientHeight: Integer = 220); static;
    /// <summary>Atomically import UTF-16 Delphi text. Unpaired surrogates, NUL and over-limit XML are rejected.</summary>
    procedure LoadXml(const Xml: string); overload;
    /// <summary>Read UTF-8 XML (optional BOM) from the current stream position to EOF. Supports nonseekable streams, up to 1 MiB; never closes or rewinds the stream.</summary>
    /// <remarks>A managed owning controller rejects close, reload, destruction and new attachment/window
    /// transitions during the stream read. The protection also applies to the icon stream overloads.</remarks>
    procedure LoadXml(Stream: TStream); overload;
    /// <summary>Read one consistent copy of the active tab, nodes, metadata and states.</summary>
    function ReadState: TRuneRibbonSnapshot;
    /// <summary>Read the current state and metadata of one exact XML control ID.</summary>
    function ReadControl(const Id: string): TRuneRibbonControl;
    /// <summary>Read the authoritative DateField state; other controls are rejected.</summary>
    function ReadDate(const Id: string): TRuneRibbonDateState;
    /// <summary>Read current authoritative search value and callback metadata.</summary>
    function ReadSearch(const Id:string):TRuneRibbonSearchState;
    /// <summary>Apply a schema-checked atomic JSON batch; top-level generation and revision optionally guard it.</summary>
    procedure ApplyJson(const Patch: string);
    /// <summary>Activate a visible tab without simulating a click or emitting a user event.</summary>
    procedure SetActiveTab(const Id: string);
    /// <summary>Replace a command, tab or group's label.</summary>
    procedure SetLabel(const Id, Value: string);
    /// <summary>Enable or disable a control; inherited parent state still applies.</summary>
    procedure SetEnabled(const Id: string; Value: Boolean);
    /// <summary>Show or hide a control; hiding the active tab may choose another visible tab.</summary>
    procedure SetVisible(const Id: string; Value: Boolean);
    /// <summary>Replace a toggle's checked state.</summary>
    procedure SetPressed(const Id: string; Value: Boolean);
    /// <summary>Replace a built-in or custom icon with a glyph/ligature from an exact, registered private or installed family. A missing face/glyph fails; this method takes no path.</summary>
    procedure SetFontIcon(const Id, Family, Glyph: string);
    /// <summary>Replace a command icon with self-contained SVG markup. No external resources or files are resolved.</summary>
    procedure SetSvgIcon(const Id, Markup: string); overload;
    /// <summary>Read up to 64 KiB of inline SVG from the current position of a borrowed UTF-8 stream, optionally with a BOM. Does not rewind, close, or own the stream.</summary>
    procedure SetSvgIcon(const Id: string; Stream: TStream); overload;
    /// <summary>Set a private, bounded encoded PNG. Bytes are copied; no path is opened.</summary>
    procedure SetPngIcon(const Id: string; const Bytes: TBytes); overload;
    /// <summary>Read a PNG from the current stream position without requiring seek or transferring ownership.</summary>
    procedure SetPngIcon(const Id: string; Stream: TStream); overload;
    /// <summary>Remove any custom or built-in icon without changing the label, size or command identity.</summary>
    procedure ClearIcon(const Id: string);
    /// <summary>Set the size for an existing button, toggle, menu or split button without replacing its callbacks or state.</summary>
    procedure SetSize(const Id: string; Value: TRuneRibbonSize);
    /// <summary>Set the optional two-line large-face caption presentation. Reset to rrllSingleLine for the default; command identity, full label and callbacks are unchanged.</summary>
    procedure SetLargeLabelLayout(const Id: string; Value: TRuneRibbonLargeLabelLayout);
    /// <summary>Set a binary toggle's checkbox or original button presentation. Checkbox requires normal size, no icon and default large caption layout. Use Update to change incompatible fields together.</summary>
    procedure SetTogglePresentation(const Id: string; Value: TRuneRibbonTogglePresentation);
    /// <summary>Quietly set one civil date or explicit null. Use UpdateAt/ApplyModelAt for checked or paired owner updates.</summary>
    procedure SetDateValue(const Id:string;const Value:TRuneCivil);
    /// <summary>Set committed edit/combobox text, or the font picker's available family name; no user event. A free-text assignment clears the combo item identity, even when labels match.</summary>
    procedure SetEditorText(const Id, NewText: string);
    /// <summary>Set an editor's width (24..2048 DIP) without modifying its committed value.</summary>
    procedure SetEditorWidth(const Id: string; Width: Integer);
    /// <summary>Set an edit/combo/font text limit in Unicode scalars, not UTF-16 code units. Use Update for an atomic text+limit change.</summary>
    procedure SetMaxLength(const Id: string; MaxLength: Integer);
    /// <summary>Enable free text or switch the combobox to selection-only; the existing state must be valid in the new mode.</summary>
    procedure SetComboEditable(const Id: string; Editable: Boolean);
    /// <summary>Assign an available canonical/private/system family (or clear with an empty string) to a font picker. Requires a font control; never installs or loads a font.</summary>
    procedure SetFontFamily(const Id, Family: string);
    /// <summary>Atomically set a numeric editor's bounds, step and value; the exact upper endpoint is allowed even off the regular lattice.</summary>
    procedure SetSpinRange(const Id: string; Min, Max, Step, Value: Integer);
    /// <summary>Set the committed value of a slider, spin editor or progress indicator without emitting a user event.</summary>
    procedure SetValue(const Id: string; Value: Integer);
    /// <summary>Atomically set slider bounds, step and committed value (both endpoints are selectable).</summary>
    procedure SetSliderRange(const Id: string; Min, Max, Step, Value: Integer);
    /// <summary>Atomically set progress bounds and value, without manufacturing an action.</summary>
    procedure SetProgressRange(const Id: string; Min, Max, Value: Integer);
    /// <summary>Set a progress indicator's indefinite display mode without losing its retained value.</summary>
    procedure SetIndeterminate(const Id: string; Value: Boolean);
    /// <summary>Show or hide the slider's incremental zoom buttons.</summary>
    procedure SetZoomButtons(const Id: string; Value: Boolean);
    /// <summary>Change a hyperlink's inert target. Applications decide whether or how to act on a user click.</summary>
    procedure SetHref(const Id, Value: string);
    /// <summary>Set a control's tooltip; an empty string clears the override.</summary>
    procedure SetTooltip(const Id, Value: string);
    /// <summary>Set or clear a dropdown selection by stable item ID; empty clears.</summary>
    procedure SelectItem(const Id, ItemId: string);
    /// <summary>Replace a dropdown's ordered items and selection in one transaction; empty selection clears it.</summary>
    procedure SetItems(const Id: string; const Items: TRuneRibbonItems; const SelectedId: string = '');
    /// <summary>Apply all selected fields atomically, including image, keytip and tag.</summary>
    procedure Update(const Id: string; const Delta: TRuneRibbonDelta);
    /// <summary>Submit an atomic typed update only if both version counters still match. A stale token raises ERuneRibbonStaleError with no mutation or echo.</summary>
    procedure UpdateAt(const Id: string; const Delta: TRuneRibbonDelta; const Expected: TRuneRibbonVersion);
    /// <summary>Submit all selected model and control changes together; no native user event is synthesized.</summary>
    procedure ApplyModel(const Delta: TRuneRibbonModelDelta);
    /// <summary>Commit all changes if both counters still match; a stale token raises ERuneRibbonStaleError with no partial changes.</summary>
    procedure ApplyModelAt(const Delta: TRuneRibbonModelDelta; const Expected: TRuneRibbonVersion);
    /// <summary>Update a color palette, gallery, undo list or recent list in one transaction without executing commands.</summary>
    procedure UpdateCollection(const Id: string; const Delta: TRuneRibbonCollectionDelta);
    /// <summary>Select a collection entry by stable ID, or clear with an empty string. No command is executed.</summary>
    procedure SelectCollectionEntry(const Id, EntryId: string);
    /// <summary>Set or clear a palette's explicit RGB selection. The native model validates availability and kind.</summary>
    procedure SetPaletteColor(const Id: string; const Value: TRuneRibbonOptionalColor);
    /// <summary>Select the authored automatic color choice, or clear the automatic binding.</summary>
    procedure SetPaletteAutomatic(const Id: string; Automatic: Boolean);
    /// <summary>Select the authored No Color option (not white); False clears only an existing No Color selection.</summary>
    procedure SetNoColor(const Id: string; NoColor: Boolean);
    /// <summary>Show or hide the declared fixed utilities group without changing the referenced commands or emitting a callback.</summary>
    procedure SetUtilitiesVisible(Visible: Boolean);
    /// <summary>Replace a complete QAT placement order and its position atomically; IDs reference the real commands.</summary>
    procedure SetQuickAccess(const Items: TRuneRibbonQatItems; Position: TRuneRibbonQatPosition);
    /// <summary>Change one known placement's pinned state, preserving all other placements with a version fence.</summary>
    procedure SetQuickAccessPinned(const PlacementId: string; Pinned: Boolean);
    /// <summary>Move an existing placement to a zero-based final position in the full ordered QAT (including unpinned rows).</summary>
    procedure MoveQuickAccess(const PlacementId: string; NewIndex: Integer);
    /// <summary>Open or close Backstage without selecting a different page or opening external files.</summary>
    procedure SetBackstageOpen(Open: Boolean);
    /// <summary>Choose a real Backstage page and its open state in a single owner transaction.</summary>
    procedure NavigateBackstage(const PageId: string; Open: Boolean = True);
    /// <summary>Show/hide a contextual tab group and optionally select one tab in the very same revision.</summary>
    procedure SetContextVisible(const GroupId: string; Visible: Boolean; const SelectTab: string = '');
    /// <summary>Change the accent of a contextual group, not the colors of individual commands.</summary>
    procedure SetContextAccent(const GroupId: string; const Accent: TRuneRibbonOptionalColor);
    /// <summary>Collect symbolic XML getter results from OnResolve on the calling thread, and submit one version-checked patch. Failure leaves the patch unapplied.</summary>
    procedure Refresh;
    /// <summary>Route commands, tabs, collection requests and Undo to OnAction; transient slider and collection states to OnPreview; committed values to OnChange; QAT customization and Backstage navigation to OnNavigation. Editor drafts, IME composition and discarded editor text are not owner events.
    /// Returns false for another node or event family. Providers and owner patches never emit these events.</summary>
    function HandleEvent(const NodeName, EventKind, Payload: string): Boolean;
    /// <summary>Handle ordinary, routed and tab actions, recent-item selection, explicit colour requests, apply-current and Undo commands. Undo and file actions are requests to the application, not implicit document changes.</summary>
    property OnAction: TRuneRibbonAction read FOnAction write FOnAction;
    /// <summary>Observe transient slider values and gallery, palette or Undo previews (including collection cancellation). A preview does not commit the proposed value or change the owner revision.</summary>
    property OnPreview: TRuneRibbonAction read FOnPreview write FOnPreview;
    /// <summary>Committed slider, editor, gallery or palette change. ReadState includes the new value; no draft, cancellation or owner patch echoes here.</summary>
    property OnChange: TRuneRibbonAction read FOnChange write FOnChange;
    /// <summary>Observe user navigation between Backstage pages, opening/closing File, and QAT pin, order or placement changes. Programmatic navigation never echoes.</summary>
    property OnNavigation: TRuneRibbonAction read FOnNavigation write FOnNavigation;
    /// <summary>Optional synchronous resolver for XML-declared getters, used only by an explicit Refresh. Its instance must outlive the current refresh; registration changes take effect on the next call.</summary>
    property OnResolve: TRuneRibbonProvider read FOnResolve write FOnResolve;
  end;

/// <summary>Encode one typed caller-owned icon source as a JSON object, or null for rikNone.
/// The native worker validates the actual raster/vector/font before publishing it.</summary>
function RuneRibbonIconJson(const Icon: TRuneRibbonIcon): string;

/// <summary>Encode a typed Ribbon model delta with the exact expected generation and revision.</summary>
/// <remarks>Pure serialization, no native call or model mutation. Use a version read
/// from the same current source/model transaction. The native worker still validates
/// the candidate and exact model CAS before any publication.</remarks>
function RuneRibbonVersionedModelPatch(const Delta:TRuneRibbonModelDelta;const Expected:TRuneRibbonVersion):string;

implementation

uses
{$IFDEF FPC}
  fpjson, jsonparser, fgl, RuneWireUtf8;
{$ELSE}
  System.JSON, System.Generics.Collections;
{$ENDIF}

const
  MaxXml = 1024 * 1024;
  MaxSvg = 64 * 1024;

type
  // Free Pascal 3.2 TStringBuilder.Append uses RawByteString; do not pass
  // individual UTF-16 code units through a locale codepage (including surrogate pairs).
  TRibbonBuilder = class
  private
    Buffer: UnicodeString;
    Used: Integer;
  public
    procedure Append(const S: UnicodeString);
    function Finish: UnicodeString;
  end;

procedure TRibbonBuilder.Append(const S: UnicodeString);
var
  Needed, Cap: Integer;
begin
  if Length(S) = 0 then
    Exit;
  if Length(S) > MaxXml - Used then
    raise ERuneRibbonError.CreateStatus('build ribbon JSON', RUNE_BAD_RANGE, 'Patch exceeds 1 MiB');
  Needed := Used + Length(S);
  Cap := Length(Buffer);
  if Needed > Cap then
  begin
    if Cap < 32 then
      Cap := 32;
    if Cap <= MaxInt div 2 then
      Cap := Cap * 2
    else
      Cap := MaxInt;
    if Needed > Cap then
      Cap := Needed;
    SetLength(Buffer, Cap);
  end;
  Move(S[1], Buffer[Used + 1], Length(S) * SizeOf(WideChar));
  Used := Needed;
end;

function TRibbonBuilder.Finish: UnicodeString;
begin
  Result := Copy(Buffer, 1, Used);
end;

procedure Bad(const Operation, Detail: string; Status: Integer = RUNE_BAD_ARGUMENT);
begin
  raise ERuneRibbonError.CreateStatus(Operation, Status, Detail);
end;

function Encoded(const S: string): UTF8String;
var
  I, Ch: Integer;
begin
  I := 1;
  while I <= Length(S) do
  begin
    Ch := Ord(S[I]);
    if Ch = 0 then
      Bad('ribbon text', 'Embedded NUL');
    if (Ch >= $D800) and (Ch <= $DFFF) then
    begin
      if (Ch > $DBFF) or (I >= Length(S)) or (Ord(S[I + 1]) < $DC00) or (Ord(S[I + 1]) > $DFFF) then
        Bad('ribbon text', 'Unpaired Unicode surrogate', RUNE_BAD_UTF8);
      Inc(I);
    end;
    Inc(I);
  end;
  Result := UTF8Encode(S);
end;

function Quoted(const S: string): string;
var
  I: Integer;
  B: TRibbonBuilder;
  C: Char;
begin
  B := TRibbonBuilder.Create;
  try
    B.Append('"');
    for I := 1 to Length(S) do
    begin
      C := S[I];
      case C of
        '"':
          B.Append('\"');
        '\':
          B.Append('\\');
        #0 .. #31:
          B.Append('\u' + string(IntToHex(Ord(C), 4)));
      else
        B.Append(C)
      end;
    end;
    B.Append('"');
    Result := B.Finish;
  finally
    B.Free
  end;
end;

function BoolText(V: Boolean): string;
begin
  if V then
    Result := 'true'
  else
    Result := 'false';
end;

procedure Checked(const Op: string; Code: Integer);
begin
  if Code = RUNE_STALE then
    raise ERuneRibbonStaleError.CreateStatus(Op, Code);
  if Code <> RUNE_OK then
    raise ERuneRibbonError.CreateStatus(Op, Code);
end;

class function TRuneRibbonItem.Make(const AnId, ALabel: string): TRuneRibbonItem;
begin
  Result.Id := AnId;
  Result.LabelText := ALabel;
  Result.Visible := True;
  Result.Enabled := True;
end;

class function TRuneRibbonIcon.Font(const Family, Glyph: string): TRuneRibbonIcon;
begin
  Result := Default (TRuneRibbonIcon);
  Result.Kind := rikFont;
  Result.FontFamily := Family;
  Result.GlyphText := Glyph;
end;

class function TRuneRibbonIcon.Svg(const Markup: string): TRuneRibbonIcon;
begin
  Result := Default (TRuneRibbonIcon);
  Result.Kind := rikSvg;
  Result.SvgText := Markup;
end;

function TRuneRibbonControl.ButtonSize: TRuneRibbonSize;
begin
  if (Size = 'normal') or (Size = '') then
    Exit(rrsNormal);
  if Size = 'small' then
    Exit(rrsSmall);
  if Size = 'large' then
    Exit(rrsLarge);
  raise ERuneProtocolError.Create('Unknown ribbon size: ' + Size);
end;

function TRuneRibbonControl.EditorKind: TRuneRibbonEditorKind;
begin
  if Kind = 'editBox' then
    Exit(rekEdit);
  if Kind = 'comboBox' then
    Exit(rekCombo);
  if Kind = 'spinBox' then
    Exit(rekSpin);
  if Kind = 'fontComboBox' then
    Exit(rekFont);
  if Kind = 'dateField' then
    Exit(rekDate);
  Result := rekNone;
end;

function TRuneRibbonControl.SelectedItemId: string;
begin
  if HasCollection then
    Exit(Collection.SelectedId);
  if SelectedIndex = -1 then
    Exit('');
  if (SelectedIndex < 0) or (SelectedIndex >= Length(Items)) then
    raise ERuneProtocolError.Create('Invalid ribbon selected item index');
  Result := Items[SelectedIndex].Id;
end;

function TRuneRibbonSnapshot.Version: TRuneRibbonVersion;
begin
  Result.Generation := Generation;
  Result.Revision := Revision
end;

function TRuneRibbonEvent.Version: TRuneRibbonVersion;
begin
  Result.Generation := Generation;
  Result.Revision := Revision
end;

function TRuneRibbonSnapshot.TryControl(const Id: string; out Value: TRuneRibbonControl): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(Controls) do
    if Controls[I].Id = Id then
    begin
      Value := Controls[I];
      Exit(True)
    end;
  Value := Default (TRuneRibbonControl);
  Value.SelectedIndex := -1;
  Result := False;
end;

function TRuneRibbonSnapshot.TryUtilityTarget(const PlacementId: string; out Value: TRuneRibbonControl): Boolean;
var
  I: Integer;
begin
  I := Utilities.PlacementIndex(PlacementId);
  if I >= 0 then
    Exit(TryControl(Utilities.Items[I].CommandId, Value));
  Value := Default (TRuneRibbonControl);
  Value.SelectedIndex := -1;
  Result := False;
end;

function TRuneRibbonSnapshot.Control(const Id: string): TRuneRibbonControl;
begin
  if not TryControl(Id, Result) then
    Bad('ribbon control', Id, RUNE_BAD_TARGET);
end;

constructor TRuneRibbon.Create(AHost: PRuneHost; const NodeName: string);
begin
  inherited Create;
  if (AHost = nil) or (NodeName = '') then
    Bad('bind ribbon', 'A host and a nonempty target name are required');
  FName := NodeName;
  FNameUtf8 := Encoded(NodeName);
  FHost := AHost;
end;

class procedure TRuneRibbon.PrepareStandalone(AHost: PRuneHost; const NodeName: string; ClientWidth, ClientHeight: Integer);
var
  Tree: UTF8String;
  RootName: string;
begin
  if (AHost = nil) or (NodeName = '') or (ClientWidth < 1) or (ClientHeight < 1) then
    Bad('standalone ribbon', 'Expected host, target and positive dimensions');
  RootName := NodeName + '_window';
  Tree := Encoded('{"kind":"form","fmx_layout":true,"name":' + Quoted(RootName) + ',"w":' + string(IntToStr(ClientWidth)) + ',"h":' + string(IntToStr(ClientHeight)) +
    ',"children":[{"kind":"ribbon","name":' + Quoted(NodeName) + ',"align":"client","w":' + string(IntToStr(ClientWidth)) + ',"h":' + string(IntToStr(ClientHeight)) + '}]}');
  Checked('standalone ribbon', rune_bridge_load_tree(AHost, PAnsiChar(Tree)));
end;

procedure TRuneRibbon.ImportBytes(const Xml: UTF8String);
var
  I, Offset: Integer;
begin
  if (Length(Xml) = 0) or (Length(Xml) > MaxXml) then
    Bad('load ribbon XML', 'Expected 1..1048576 UTF-8 bytes', RUNE_BAD_RANGE);
  for I := 1 to Length(Xml) do
    if Xml[I] = #0 then
      Bad('load ribbon XML', 'Embedded NUL in UTF-8 XML');
  Offset := 0;
  if (Length(Xml) >= 3) and (Byte(Xml[1]) = $EF) and (Byte(Xml[2]) = $BB) and (Byte(Xml[3]) = $BF) then
    Offset := 3;
  Checked('load ribbon XML', rune_bridge_ribbon_load_v1(FHost, PAnsiChar(FNameUtf8), PAnsiChar(Xml) + Offset));
end;

procedure TRuneRibbon.LoadXml(const Xml: string);
begin
  if Length(Xml) > MaxXml then
    Bad('load ribbon XML', 'XML exceeds 1 MiB', RUNE_BAD_RANGE);
  ImportBytes(Encoded(Xml));
end;

function ReadBounded(Stream: TStream; const Op: string; Limit: Integer): UTF8String;
var
  Bytes: UTF8String;
  Buf: array [0 .. 8191] of Byte;
  Used, Got, Capacity: Integer;
begin
  if Stream = nil then
    Bad(Op, 'Nil stream');
  Used := 0;
  Capacity := 0;
  Bytes := '';
  repeat
    try
      Got := Stream.Read(Buf[0], Longint(SizeOf(Buf)))
    except
      on E: EStreamError do
        raise ERuneRibbonError.CreateStatus(Op, RUNE_IO_ERROR, string(E.Message))
    end;
    if (Got < 0) or (Got > SizeOf(Buf)) then
      Bad(Op, 'Invalid read count', RUNE_IO_ERROR);
    if Got = 0 then
      Break;
    if Used > Limit - Got then
      Bad(Op, 'Stream exceeds ' + string(IntToStr(Limit)) + ' bytes', RUNE_BAD_RANGE);
    if Used + Got > Capacity then
    begin
      if Capacity = 0 then
        Capacity := SizeOf(Buf)
      else
        Capacity := Capacity * 2;
      if Capacity < Used + Got then
        Capacity := Used + Got;
      if Capacity > Limit then
        Capacity := Limit;
      SetLength(Bytes, Capacity);
    end;
    Move(Buf[0], Bytes[Used + 1], Got);
    Inc(Used, Got);
  until False;
  SetLength(Bytes, Used);
  Result := Bytes;
end;

function TRuneRibbon.GetOperationActive: Boolean;
begin
  Result := FReadingStream or FRefreshing
end;

procedure TRuneRibbon.BeginStreamRead;
begin
  if FReadingStream then
    raise ERuneBridgeBusyError.CreateStatus('read Ribbon stream', RUNE_BUSY, 'defer nested stream reads until the current operation returns');
  FReadingStream := True;
end;

procedure TRuneRibbon.LoadXml(Stream: TStream);
begin
  BeginStreamRead;
  try
    ImportBytes(ReadBounded(Stream, 'load ribbon stream', MaxXml))
  finally
    FReadingStream := False
  end;
end;

type
{$IFDEF FPC}
  TNode = TJSONData;
{$ELSE}
  TNode = TJSONValue;
{$ENDIF}

procedure InvalidJson(const Field: string);
begin
  raise ERuneProtocolError.Create('Invalid ribbon JSON field: ' + Field);
end;

function Parse(const Text: string): TNode;
begin
  try
{$IFDEF FPC}
    Result := GetJSON(WireJsonUtf8(Text), False);
{$ELSE}
    Result := TJSONObject.ParseJSONValue(Text, True);
{$ENDIF}
  except
    on E: Exception do
      raise ERuneProtocolError.Create('Invalid ribbon JSON: ' + string(E.Message))
  end;
  if not(Result is TJSONObject) then
  begin
    Result.Free;
    InvalidJson('root object')
  end;
end;

function Field(N: TNode; const Key: string): TNode;
begin
  if not(N is TJSONObject) then
    InvalidJson(Key);
{$IFDEF FPC}
  Result := TJSONObject(N).Find(UTF8Encode(Key));
{$ELSE}
  Result := TJSONObject(N).GetValue(Key);
{$ENDIF}
end;

// Unlike a sparse event, required members of a current snapshot are emitted by serde.
// Nullable required metadata uses an explicit JSON null; missing required members are protocol errors.
// Documented opt-in metadata may be omitted at its default (e.g. large_label_layout).
function SnapshotField(N: TNode; const Key: string): TNode;
begin
  Result := Field(N, Key);
  if Result = nil then
    InvalidJson(Key);
end;

function IsNull(N: TNode): Boolean;
begin
{$IFDEF FPC}
  Result := (N = nil) or (N.JSONType = jtNull);
{$ELSE}
  Result := (N = nil) or (N is TJSONNull);
{$ENDIF}
end;

function StrNode(N: TNode; const Key: string; Optional: Boolean): string;
begin
  if Optional and IsNull(N) then
    Exit('');
  if not(N is TJSONString) then
    InvalidJson(Key);
{$IFDEF FPC}
  Result := WireJsonString(UTF8String(N.AsString));
{$ELSE}
  Result := N.Value;
{$ENDIF}
end;

function Str(N: TNode; const Key: string; Optional: Boolean = False): string;
begin
  Result := StrNode(Field(N, Key), Key, Optional);
end;

function SnapshotStr(N: TNode; const Key: string; Nullable: Boolean = False): string;
begin
  Result := StrNode(SnapshotField(N, Key), Key, Nullable)
end;

function Bool(N: TNode; const Key: string): Boolean;
var
  V: TNode;
begin
  V := Field(N, Key);
{$IFDEF FPC}
  if (V = nil) or (V.JSONType <> jtBoolean) then
    InvalidJson(Key);
  Result := V.AsBoolean;
{$ELSE}
  if not(V is TJSONBool) then
    InvalidJson(Key);
  Result := TJSONBool(V).AsBoolean;
{$ENDIF}
end;

function Number(N: TNode; const Key: string): UInt64;
var
  V: TNode;
  S: string;
begin
  V := Field(N, Key);
{$IFDEF FPC}
  if (V = nil) or (V.JSONType <> jtNumber) then
    InvalidJson(Key);
  S := UTF8Decode(UTF8String(V.AsString));
{$ELSE}
  if not(V is TJSONNumber) then
    InvalidJson(Key);
  S := V.Value;
{$ENDIF}
  if (S = '') or (S[1] < '0') or (S[1] > '9') or not TryStrToUInt64({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF}, Result) then
    InvalidJson(Key);
end;

function SignedNumber(N: TNode; const Key: string; out Value: Integer; InSnapshot: Boolean = False): Boolean;
var
  V: TNode;
  S: string;
  Wide: Int64;
  I: Integer;
begin
  if InSnapshot then
    V := SnapshotField(N, Key)
  else
    V := Field(N, Key);
  Value := 0;
  if IsNull(V) then
    Exit(False);
{$IFDEF FPC}
  if V.JSONType <> jtNumber then
    InvalidJson(Key);
  S := UTF8Decode(UTF8String(V.AsString));
{$ELSE}
  if not(V is TJSONNumber) then
    InvalidJson(Key);
  S := V.Value;
{$ENDIF}
  if S = '' then
    InvalidJson(Key);
  I := 1;
  if S[1] = '-' then
    I := 2;
  if I > Length(S) then
    InvalidJson(Key);
  while I <= Length(S) do
  begin
    if (S[I] < '0') or (S[I] > '9') then
      InvalidJson(Key);
    Inc(I)
  end;
  if not TryStrToInt64({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF}, Wide) then
    InvalidJson(Key);
  if (Wide < Low(Integer)) or (Wide > High(Integer)) then
    InvalidJson(Key);
  Value := Integer(Wide);
  Result := True;
end;

function OptIndex(N: TNode; const Key: string; InSnapshot: Boolean = False): Integer;
var
  U: UInt64;
  V: TNode;
begin
  if InSnapshot then
    V := SnapshotField(N, Key)
  else
    V := Field(N, Key);
  if IsNull(V) then
    Exit(-1);
  U := Number(N, Key);
  if U > UInt64(MaxInt) then
    InvalidJson(Key);
  Result := Integer(U);
end;

function ArraySize(N: TNode; const Key: string): Integer;
begin
  if not(N is TJSONArray) then
    InvalidJson(Key);
  Result := TJSONArray(N).Count;
end;

function Ids(N: TNode; const Key: string): TRuneRibbonIds;
var
  A: TNode;
  I: Integer;
begin
  A := Field(N, Key);
  Result := nil;
  SetLength(Result, ArraySize(A, Key));
  for I := 0 to High(Result) do
    Result[I] := StrNode(TJSONArray(A).Items[I], Key, False);
end;

function DeltaJson(const Id: string; const D: TRuneRibbonDelta): string; forward;
{$I RuneRibbon.SurfaceWire.inc}

function RuneRibbonIconJson(const Icon: TRuneRibbonIcon): string;
begin
  // Bound the active variant before building its escaped JSON. Validation of
  // the actual SVG/PNG/font and the final retained cohort remains native.
  case Icon.Kind of
    rikNone: ;
    rikFont:
      if (Length(Icon.FontFamily) > 256) or (Length(Icon.GlyphText) > 96) or
        (Length(Encoded(Icon.FontFamily)) > 256) or (Length(Encoded(Icon.GlyphText)) > 96) then
        Bad('icon source', 'Font source exceeds its UTF-8 bound');
    rikSvg:
      if (Length(Icon.SvgText) > MaxSvg) or (Length(Encoded(Icon.SvgText)) > MaxSvg) then
        Bad('icon source', 'SVG source exceeds its UTF-8 bound');
    rikPng:
      if Length(Icon.PngBytes) > MaxSvg then Bad('icon source', 'PNG source exceeds its encoded bound');
  end;
  Result := SurfaceIconJson(Icon)
end;

function DecodeFontSource(const S: string; Optional: Boolean): TRuneRibbonFontSource;
begin
  if S = 'private' then
    Exit(rfsPrivate);
  if S = 'system' then
    Exit(rfsSystem);
  if Optional and (S = '') then
    Exit(rfsUnavailable);
  InvalidJson('font_source');
  Result := rfsUnavailable;
end;

function DecodeFontCatalog(N: TNode): TRuneRibbonFontFamilies;
var
  A, AnySources, V: TNode;
  Sources: TJSONObject;
{$IFDEF FPC}
  Map: TFPGMap<UnicodeString, TRuneRibbonFontSource>;
  Index: Integer;
{$ELSE}
  Map: TDictionary<string, TRuneRibbonFontSource>;
{$ENDIF}
  I, Count: Integer;
  K: string;
  Source: TRuneRibbonFontSource;
begin
  Result := nil;
  A := SnapshotField(N, 'font_families');
  AnySources := SnapshotField(N, 'font_sources');
  Count := ArraySize(A, 'font_families');
  if Count > 4096 then
    InvalidJson('font_families length');
  if not(AnySources is TJSONObject) then
    InvalidJson('font_sources');
  Sources := TJSONObject(AnySources);
  if Sources.Count <> Count then
    InvalidJson('font_sources length');
  SetLength(Result, Count);
{$IFDEF FPC}
  Map := TFPGMap<UnicodeString, TRuneRibbonFontSource>.Create;
{$ELSE}
  Map := TDictionary<string, TRuneRibbonFontSource>.Create;
{$ENDIF}
  try
    for I := 0 to Sources.Count - 1 do
    begin
{$IFDEF FPC}
      K := WireJsonString(UTF8String(Sources.Names[I]));
      V := Sources.Items[I];
{$ELSE}
      K := Sources.Pairs[I].JsonString.Value;
      V := Sources.Pairs[I].JsonValue;
{$ENDIF}
      if K = '' then
        InvalidJson('font_sources name');
{$IFNDEF FPC}
      if Map.ContainsKey(K) then
        InvalidJson('font_sources name');
{$ENDIF}
      Map.Add(K, DecodeFontSource(StrNode(V, 'font_sources', False), False));
    end;
{$IFDEF FPC}
    // Build unsorted, sort once. No locale conversions of keys and no linear
    // search per family; catalog strings remain Unicode on both compilers.
    Map.Sorted := True;
    for I := 1 to Map.Count - 1 do
      if Map.Keys[I - 1] = Map.Keys[I] then
        InvalidJson('font_sources duplicate');
{$ENDIF}
    for I := 0 to High(Result) do
    begin
      K := StrNode(TJSONArray(A).Items[I], 'font_families', False);
{$IFDEF FPC}
      Index := Map.IndexOf(K);
      if Index < 0 then
        InvalidJson('font_families name');
      Source := Map.Data[Index];
      if Source = rfsUnavailable then
        InvalidJson('font_families duplicate');
      Map.Data[Index] := rfsUnavailable;
{$ELSE}
      if not Map.TryGetValue(K, Source) then
        InvalidJson('font_families name');
      Map.Remove(K);
{$ENDIF}
      Result[I].Name := K;
      Result[I].Source := Source;
    end;
  finally
    Map.Free
  end;
end;

procedure TRuneRibbonSearchValue.Validate;
var I,N,U:Integer;
begin
  if not(Kind in [rsvText,rsvNull,rsvUnset])then InvalidJson('unknown search value state');
  if (Kind<>rsvText) and(Text<>'') then InvalidJson('nontext search state');
  if Length(Text)>8192 then InvalidJson('search text length');
  I:=1;N:=0;
  while I<=Length(Text) do begin
    U:=Ord(Text[I]);Inc(I);Inc(N);
    if(U<$20)or((U>=$7F)and(U<=$9F))or(U=$2028)or(U=$2029)then InvalidJson('search single-line text');
    if(U>=$D800)and(U<=$DBFF)then begin
      if(I>Length(Text))or(Ord(Text[I])<$DC00)or(Ord(Text[I])>$DFFF)then InvalidJson('search Unicode');Inc(I)
    end else if(U>=$DC00)and(U<=$DFFF)then InvalidJson('search Unicode');
    if N>4096 then InvalidJson('search scalar budget')
  end
end;
class function TRuneRibbonSearchValue.Make(AKind:TRuneRibbonSearchValueKind;const AText:string):TRuneRibbonSearchValue;
begin Result.Kind:=AKind;Result.Text:=AText;Result.Validate end;
class function TRuneRibbonSearchDelta.SetValue(const AValue:TRuneRibbonSearchValue):TRuneRibbonSearchDelta;
begin AValue.Validate;Result.Value:=AValue end;
function DecodeSearchValueKind(const S:string):TRuneRibbonSearchValueKind;
begin
  if S='text' then Result:=rsvText else if S='null' then Result:=rsvNull else if S='unset' then Result:=rsvUnset
  else begin Result:=rsvText;InvalidJson('search value state') end
end;
function SearchValueKindName(K:TRuneRibbonSearchValueKind):string;
begin case K of rsvText:Result:='text';rsvNull:Result:='null';rsvUnset:Result:='unset';else Result:='';InvalidJson('search value state') end end;
function DecodeRibbonSearchState(N:TNode):TRuneRibbonSearchState;
var V:TNode;Mode:string;
begin
  Result:=Default(TRuneRibbonSearchState);
  if not(N is TJSONObject) then InvalidJson('search state');
  Mode:=SnapshotStr(N,'presentation');
  if (Mode<>'composite') and(Mode<>'editorOnly') then InvalidJson('search presentation');
  Result.Composite:=Mode='composite';Result.ShiftEnter:=Bool(N,'shift_enter');
  Result.Value:=TRuneRibbonSearchValue.Make(DecodeSearchValueKind(SnapshotStr(N,'value_state')),SnapshotStr(N,'text'));
  Result.OnDraft:=SnapshotStr(N,'on_draft');Result.OnSubmit:=SnapshotStr(N,'on_submit');
  V:=Field(N,'on_clear');if V<>nil then Result.OnClear:=StrNode(V,'on_clear',False);
  if (Result.OnDraft='')or(Result.OnSubmit='')or(Result.Composite<>(Result.OnClear<>'')) then InvalidJson('search callback');
  if not SignedNumber(N,'width',Result.Width,True)or not SignedNumber(N,'max_length',Result.MaxLength,True)or
    (Result.Width<24)or(Result.Width>2048)or(Result.MaxLength<1)or(Result.MaxLength>4096) then InvalidJson('search size');
  if Result.Composite then begin
    V:=Field(N,'submit');if not(V is TJSONObject) then InvalidJson('search submit glyph');
    V:=Field(N,'clear');if not(V is TJSONObject) then InvalidJson('search clear glyph')
  end else if (Field(N,'submit')<>nil)or(Field(N,'clear')<>nil) then InvalidJson('editor-only search glyph')
end;
function RibbonSearchDeltaJson(const D:TRuneRibbonSearchDelta):string;
begin D.Value.Validate;Result:='{"text":'+Quoted(D.Value.Text)+',"value_state":'+Quoted(SearchValueKindName(D.Value.Kind))+'}' end;

function DecodeRibbonDateState(N:TNode):TRuneRibbonDateState;
  function Civil(const Key:string):TRuneCivil;
  var V:TNode;
  begin
    V:=SnapshotField(N,Key);
    if IsNull(V) then Result:=TRuneCivil.Empty
    else Result:=RuneRibbonCivilDate(StrNode(V,Key,False))
  end;
  function OptionalNonempty(const Key:string):string;
  var V:TNode;
  begin
    V:=SnapshotField(N,Key);
    if IsNull(V) then Exit('');
    Result:=StrNode(V,Key,False);if Result='' then InvalidJson(Key)
  end;
begin
  Result:=Default(TRuneRibbonDateState);
  if not(N is TJSONObject) or (TJSONObject(N).Count<>10) then InvalidJson('date state');
  Result.Value:=Civil('value');Result.Minimum:=Civil('min');Result.Maximum:=Civil('max');Result.Today:=Civil('today');
  Result.Locale:=OptionalNonempty('locale');Result.Getter:=OptionalNonempty('get_value');
  Result.AllowEmpty:=Bool(N,'allow_empty');Result.ReadOnly:=Bool(N,'read_only');
  Result.ShowToday:=Bool(N,'show_today');Result.SourceOwned:=Bool(N,'source_owned');
  Result.Validate
end;

function DecodeControl(N: TNode): TRuneRibbonControl;
var
  A, Item: TNode;
  I: Integer;
  Editor: TRuneRibbonEditorKind;
  LayoutName: string;
begin
  Result := Default (TRuneRibbonControl);
  Result.Id := SnapshotStr(N, 'id');
  Result.Parent := SnapshotStr(N, 'parent', True);
  Result.Kind := SnapshotStr(N, 'kind');
  Result.LabelText := SnapshotStr(N, 'label');
  Editor := Result.EditorKind;
  A:=Field(N,'date');
  Result.HasDate:=Editor=rekDate;
  if Result.HasDate then
  begin
    if IsNull(A) then InvalidJson('date state');
    Result.DateState:=DecodeRibbonDateState(A)
  end
  else if A<>nil then InvalidJson('unexpected date state');
  A:=Field(N,'search_box');Result.HasSearch:=Result.Kind='searchBox';
  if Result.HasSearch then begin
    if IsNull(A) then InvalidJson('search state');Result.SearchState:=DecodeRibbonSearchState(A)
  end else if A<>nil then InvalidJson('unexpected search state');
  Result.HasText := not IsNull(SnapshotField(N, 'text'));
  Result.Text := SnapshotStr(N, 'text', True);
  Result.HasWidth := SignedNumber(N, 'width', Result.Width, True);
  Result.HasMaxLength := SignedNumber(N, 'max_length', Result.MaxLength, True);
  Result.HasEditable := not IsNull(SnapshotField(N, 'editable'));
  if Result.HasEditable then
    Result.Editable := Bool(N, 'editable');
  Result.HasFontAvailable := not IsNull(SnapshotField(N, 'font_available'));
  if Result.HasFontAvailable then
    Result.FontAvailable := Bool(N, 'font_available');
  Result.FontSource := DecodeFontSource(SnapshotStr(N, 'font_source', True), True);
  if Editor <> rekNone then
  begin
    if not Result.HasWidth or (Result.Width < 24) or (Result.Width > 2048) then
      InvalidJson('editor width');
    if Result.HasText <> (Editor in [rekEdit, rekCombo, rekFont]) then
      InvalidJson('editor text');
    if Result.HasMaxLength <> Result.HasText then
      InvalidJson('editor max_length');
    if Result.HasMaxLength and ((Result.MaxLength < 1) or (Result.MaxLength > 4096)) then
      InvalidJson('editor max_length');
    if Result.HasEditable <> (Editor = rekCombo) then
      InvalidJson('combo editable');
    if Result.HasFontAvailable <> (Editor = rekFont) then
      InvalidJson('font availability');
    if Result.FontAvailable <> (Result.FontSource <> rfsUnavailable) then
      InvalidJson('font_source');
  end;
  Result.HasMin := SignedNumber(N, 'min', Result.Min, True);
  Result.HasMax := SignedNumber(N, 'max', Result.Max, True);
  Result.HasStep := SignedNumber(N, 'step', Result.Step, True);
  Result.HasValue := SignedNumber(N, 'value', Result.Value, True);
  Result.Indeterminate := Bool(N, 'indeterminate');
  Result.ZoomButtons := Bool(N, 'zoom_buttons');
  Result.Tooltip := SnapshotStr(N, 'tooltip', True);
  Result.Href := SnapshotStr(N, 'href', True);
  if (Result.Kind = 'slider') or (Result.Kind = 'progress') or (Editor = rekSpin) then
  begin
    if not(Result.HasMin and Result.HasMax and Result.HasValue) then
      InvalidJson('numeric bounds/value');
    if (Result.Min >= Result.Max) or (Result.Value < Result.Min) or (Result.Value > Result.Max) then
      InvalidJson('numeric range');
    if (Result.Kind = 'slider') or (Editor = rekSpin) then
    begin
      if not Result.HasStep or (Result.Step <= 0) then
        InvalidJson('step');
      if (Result.Value <> Result.Max) and (((Int64(Result.Value) - Result.Min) mod Result.Step) <> 0) then
        InvalidJson('numeric value/step');
    end
    else if Result.HasStep then
      InvalidJson('progress step');
  end;
  if (Result.Kind = 'hyperlink') and (Result.Href = '') then
    InvalidJson('href');
  Result.Tag := SnapshotStr(N, 'tag');
  Result.Keytip := SnapshotStr(N, 'keytip');
  Result.ImageMso := SnapshotStr(N, 'image_mso', True);
  Result.Size := SnapshotStr(N, 'size');
  A := Field(N, 'large_label_layout');
  if A <> nil then
  begin
    if not((Result.Kind = 'button') or (Result.Kind = 'toggleButton') or (Result.Kind = 'menu') or (Result.Kind = 'splitButton')) then
      InvalidJson('large_label_layout');
    LayoutName := StrNode(A, 'large_label_layout', False);
    if LayoutName = 'wrap' then
      Result.LargeLabelLayout := rrllWrap
    else if LayoutName = 'single_line' then
      Result.LargeLabelLayout := rrllSingleLine
    else
      InvalidJson('large_label_layout')
  end;
  Result.Icon := SurfaceIcon(SnapshotField(N, 'icon'));
  A := Field(N, 'toggle_presentation');
  if A <> nil then
  begin
    if Result.Kind <> 'toggleButton' then
      InvalidJson('toggle_presentation');
    LayoutName := StrNode(A, 'toggle_presentation', False);
    if LayoutName = 'checkbox' then
      Result.TogglePresentation := rrtpCheckbox
    else if LayoutName = 'button' then
      Result.TogglePresentation := rrtpButton
    else
      InvalidJson('toggle_presentation');
    if (Result.TogglePresentation = rrtpCheckbox) and
      ((Result.Size <> 'normal') or (Result.ImageMso <> '') or (Result.Icon.Kind <> rikNone) or
      (Result.LargeLabelLayout <> rrllSingleLine)) then
      InvalidJson('toggle_presentation')
  end;
  if (Result.Icon.Kind <> rikNone) and (Result.ImageMso <> '') then
    InvalidJson('icon and image_mso');
  Result.HasCollection := not IsNull(SnapshotField(N, 'collection'));
  Result.Collection := SurfaceCollection(SnapshotField(N, 'collection'));
  Result.Accent := SurfaceOptColor(N, 'accent', True);
  Result.Recent := Bool(N, 'recent');
  Result.RecentWidth := SurfaceInt(N, 'recent_width');
  Result.RecentLabel := SnapshotStr(N, 'recent_label', True);
  Result.Visible := Bool(N, 'visible');
  Result.Enabled := Bool(N, 'enabled');
  Result.Pressed := Bool(N, 'pressed');
  Result.SelectedIndex := OptIndex(N, 'selected_index', True);
  Result.Children := Ids(N, 'children');
  A := SnapshotField(N, 'items');
  SetLength(Result.Items, ArraySize(A, 'items'));
  for I := 0 to High(Result.Items) do
  begin
    Item := TJSONArray(A).Items[I];
    Result.Items[I].Id := SnapshotStr(Item, 'id');
    Result.Items[I].LabelText := SnapshotStr(Item, 'label');
    Result.Items[I].Visible := Bool(Item, 'visible');
    Result.Items[I].Enabled := Bool(Item, 'enabled');
  end;
  if Result.SelectedIndex >= Length(Result.Items) then
    InvalidJson('selected_index');
  if (Editor = rekCombo) and not Result.Editable and (Result.SelectedIndex < 0) and
    (Result.Text <> '') then
    InvalidJson('read-only combo text');
  Result.Callbacks.OnChange := SnapshotStr(N, 'on_change', True);
  Result.Callbacks.GetText := SnapshotStr(N, 'get_text', True);
  if Result.HasDate then Result.Callbacks.GetDateValue:=Result.DateState.Getter;
  Result.Callbacks.OnAction := SnapshotStr(N, 'on_action', True);
  Result.Callbacks.OnPreview := SnapshotStr(N, 'on_preview', True);
  Result.Callbacks.GetValue := SnapshotStr(N, 'get_value', True);
  Result.Callbacks.GetIndeterminate := SnapshotStr(N, 'get_indeterminate', True);
  Result.Callbacks.GetLabel := SnapshotStr(N, 'get_label', True);
  Result.Callbacks.GetVisible := SnapshotStr(N, 'get_visible', True);
  Result.Callbacks.GetEnabled := SnapshotStr(N, 'get_enabled', True);
  Result.Callbacks.GetPressed := SnapshotStr(N, 'get_pressed', True);
  Result.Callbacks.GetItemCount := SnapshotStr(N, 'get_item_count', True);
  Result.Callbacks.GetItemLabel := SnapshotStr(N, 'get_item_label', True);
  Result.Callbacks.GetSelectedItemIndex := SnapshotStr(N, 'get_selected_item_index', True);
end;

function TRuneRibbon.ReadState: TRuneRibbonSnapshot;
var
  Root, Controls, Value: TNode;
  Obj: TJSONObject;
  I: Integer;
  S: string;
begin
  try
    S := ReadRuneRibbonJson(FHost, FNameUtf8)
  except
    on E: EBridgeLoadError do
      raise;
    on E: ERuneBridgeError do
      raise ERuneRibbonError.CreateStatus('read ribbon', E.Status, string(E.Message));
  end;
  Root := Parse(S);
  try
    Result.Generation := Number(Root, 'generation');
    Result.Revision := Number(Root, 'revision');
    Result.FontFamilies := DecodeFontCatalog(Root);
    SurfaceRoots(Root, Result);
    Result.ActiveTab := SnapshotStr(Root, 'active_tab', True);
    Result.Tabs := Ids(Root, 'tabs');
    Controls := Field(Root, 'controls');
    if not(Controls is TJSONObject) then
      InvalidJson('controls');
    Obj := TJSONObject(Controls);
    SetLength(Result.Controls, Obj.Count);
    for I := 0 to High(Result.Controls) do
    begin
{$IFDEF FPC}
      Value := Obj.Items[I];
{$ELSE}
      Value := Obj.Pairs[I].JsonValue;
{$ENDIF}
      Result.Controls[I] := DecodeControl(Value);
    end;
  finally
    Root.Free
  end;
end;

function TRuneRibbon.ReadControl(const Id: string): TRuneRibbonControl;
var
  State: TRuneRibbonSnapshot;
begin
  State := ReadState;
  Result := State.Control(Id);
end;

procedure TRuneRibbon.ApplyJson(const Patch: string);
var
  U: UTF8String;
begin
  U := Encoded(Patch);
  if (Length(U) = 0) or (Length(U) > MaxXml) then
    Bad('patch ribbon', 'Expected 1..1048576 UTF-8 bytes', RUNE_BAD_RANGE);
  Checked('patch ribbon', rune_bridge_ribbon_patch_v1(FHost, PAnsiChar(FNameUtf8), PAnsiChar(U)));
end;

function TRuneRibbon.ReadDate(const Id:string):TRuneRibbonDateState;
var C:TRuneRibbonControl;
begin
  C:=ReadControl(Id);
  if not C.HasDate then raise ERuneProtocolError.Create('The Ribbon control is not a DateField');
  Result:=C.DateState
end;

function TRuneRibbon.ReadSearch(const Id:string):TRuneRibbonSearchState;
var C:TRuneRibbonControl;
begin C:=ReadControl(Id);if not C.HasSearch then InvalidJson('current SearchBox required');Result:=C.SearchState end;

function DeltaJson(const Id: string; const D: TRuneRibbonDelta): string;
var
  I: Integer;
  B: TRibbonBuilder;
  procedure Add(const Key, Raw: string);
  begin
    B.Append(',"');
    B.Append(Key);
    B.Append('":');
    B.Append(Raw)
  end;

begin
  B := TRibbonBuilder.Create;
  try
    B.Append('{"id":');
    B.Append(Quoted(Id));
    if (rrText in D.Fields) and (rrSelection in D.Fields) then
      Bad('patch ribbon editor', 'Specify committed text or item selection, not both');
    if rrText in D.Fields then
      Add('text', Quoted(D.Text));
    if rrMaxLength in D.Fields then
      Add('max_length', string(IntToStr(D.MaxLength)));
    if rrWidth in D.Fields then
      Add('width', string(IntToStr(D.Width)));
    if rrEditable in D.Fields then
      Add('editable', BoolText(D.Editable));
    if rrLabel in D.Fields then
      Add('label', Quoted(D.LabelText));
    if rrTag in D.Fields then
      Add('tag', Quoted(D.Tag));
    if rrKeytip in D.Fields then
      Add('keytip', Quoted(D.Keytip));
    if (rrImage in D.Fields) and (rrIcon in D.Fields) then
      Bad('ribbon icon', 'Specify rrImage or rrIcon, not both');
    if rrIcon in D.Fields then
      Add('icon', SurfaceIconJson(D.Icon));
    if rrCollection in D.Fields then
      Add('collection', SurfaceCollectionJson(D.Collection));
    if rrDate in D.Fields then
      Add('date', RuneRibbonDateDeltaJson(D.DateDelta));
    if rrSearch in D.Fields then
      Add('search_box',RibbonSearchDeltaJson(D.SearchDelta));
    if rrAccent in D.Fields then
      Add('accent', SurfaceColorJson(D.Accent));
    if rrSize in D.Fields then
      case D.Size of
        rrsSmall:
          Add('size', '"small"');
        rrsNormal:
          Add('size', '"normal"');
        rrsLarge:
          Add('size', '"large"');
      else
        Bad('ribbon size', 'Unknown command size')
      end;
    if rrLargeLabelLayout in D.Fields then
      case D.LargeLabelLayout of
        rrllSingleLine:
          Add('large_label_layout', '"single_line"');
        rrllWrap:
          Add('large_label_layout', '"wrap"');
      else
        Bad('ribbon large label layout', 'Unknown caption layout')
      end;
    if rrTogglePresentation in D.Fields then
      case D.TogglePresentation of
        rrtpButton:
          Add('toggle_presentation', '"button"');
        rrtpCheckbox:
          Add('toggle_presentation', '"checkbox"');
      else
        Bad('ribbon toggle presentation', 'Unknown toggle presentation')
      end;
    if rrImage in D.Fields then
      if D.ImageMso = '' then
        Add('image_mso', 'null')
      else
        Add('image_mso', Quoted(D.ImageMso));
    if rrMin in D.Fields then
      Add('min', string(IntToStr(D.Min)));
    if rrMax in D.Fields then
      Add('max', string(IntToStr(D.Max)));
    if rrStep in D.Fields then
      Add('step', string(IntToStr(D.Step)));
    if rrValue in D.Fields then
      Add('value', string(IntToStr(D.Value)));
    if rrIndeterminate in D.Fields then
      Add('indeterminate', BoolText(D.Indeterminate));
    if rrZoomButtons in D.Fields then
      Add('zoom_buttons', BoolText(D.ZoomButtons));
    if rrHref in D.Fields then
      Add('href', Quoted(D.Href));
    if rrTooltip in D.Fields then
      if D.Tooltip = '' then
        Add('tooltip', 'null')
      else
        Add('tooltip', Quoted(D.Tooltip));
    if rrVisible in D.Fields then
      Add('visible', BoolText(D.Visible));
    if rrEnabled in D.Fields then
      Add('enabled', BoolText(D.Enabled));
    if rrPressed in D.Fields then
      Add('pressed', BoolText(D.Pressed));
    if rrItems in D.Fields then
    begin
      B.Append(',"items":[');
      for I := 0 to High(D.Items) do
      begin
        if I <> 0 then
          B.Append(',');
        B.Append('{"id":');
        B.Append(Quoted(D.Items[I].Id));
        Add('label', Quoted(D.Items[I].LabelText));
        Add('visible', BoolText(D.Items[I].Visible));
        Add('enabled', BoolText(D.Items[I].Enabled));
        B.Append('}');
      end;
      B.Append(']');
    end;
    if rrSelection in D.Fields then
      if D.SelectedId = '' then
        Add('selected_id', 'null')
      else
        Add('selected_id', Quoted(D.SelectedId));
    B.Append('}');
    Result := B.Finish;
  finally
    B.Free
  end;
end;

procedure TRuneRibbon.ApplyOne(const Id: string; const Delta: TRuneRibbonDelta);
begin
  ApplyJson('{"controls":[' + DeltaJson(Id, Delta) + ']}');
end;

procedure TRuneRibbon.Update(const Id: string; const Delta: TRuneRibbonDelta);
begin
  ApplyOne(Id, Delta);
end;

procedure TRuneRibbon.UpdateAt(const Id: string; const Delta: TRuneRibbonDelta; const Expected: TRuneRibbonVersion);
begin
  ApplyJson('{"generation":' + string(UIntToStr(Expected.Generation)) + ',"revision":' + string(UIntToStr(Expected.Revision)) + ',"controls":[' + DeltaJson(Id, Delta) + ']}');
end;

procedure TRuneRibbon.SetActiveTab(const Id: string);
begin
  ApplyJson('{"active_tab":' + Quoted(Id) + '}');
end;

procedure TRuneRibbon.SetLabel(const Id, Value: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrLabel];
  D.LabelText := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetEnabled(const Id: string; Value: Boolean);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrEnabled];
  D.Enabled := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetVisible(const Id: string; Value: Boolean);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrVisible];
  D.Visible := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetPressed(const Id: string; Value: Boolean);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrPressed];
  D.Pressed := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetFontIcon(const Id, Family, Glyph: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrIcon];
  D.Icon := TRuneRibbonIcon.Font(Family, Glyph);
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetSvgIcon(const Id, Markup: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrIcon];
  D.Icon := TRuneRibbonIcon.Svg(Markup);
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetSvgIcon(const Id: string; Stream: TStream);
var
  D: TRuneRibbonDelta;
begin
  BeginStreamRead;
  try
    D.Fields := [rrIcon];
    D.Icon := TRuneRibbonIcon.Svg(Stream);
    ApplyOne(Id, D)
  finally
    FReadingStream := False
  end;
end;

procedure TRuneRibbon.SetPngIcon(const Id: string; const Bytes: TBytes);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrIcon];
  D.Icon := TRuneRibbonIcon.Png(Bytes);
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetPngIcon(const Id: string; Stream: TStream);
var
  D: TRuneRibbonDelta;
begin
  BeginStreamRead;
  try
    D.Fields := [rrIcon];
    D.Icon := TRuneRibbonIcon.Png(Stream);
    ApplyOne(Id, D)
  finally
    FReadingStream := False
  end;
end;

procedure TRuneRibbon.ClearIcon(const Id: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrIcon];
  D.Icon := Default (TRuneRibbonIcon);
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetSize(const Id: string; Value: TRuneRibbonSize);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrSize];
  D.Size := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetLargeLabelLayout(const Id: string; Value: TRuneRibbonLargeLabelLayout);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrLargeLabelLayout];
  D.LargeLabelLayout := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetTogglePresentation(const Id: string; Value: TRuneRibbonTogglePresentation);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrTogglePresentation];
  D.TogglePresentation := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetDateValue(const Id:string;const Value:TRuneCivil);
var D:TRuneRibbonDelta;
begin
  D:=Default(TRuneRibbonDelta);D.Fields:=[rrDate];D.DateDelta:=TRuneRibbonDateDelta.SetValue(Value);Update(Id,D)
end;

procedure TRuneRibbon.SetEditorText(const Id, NewText: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrText];
  D.Text := NewText;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetEditorWidth(const Id: string; Width: Integer);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrWidth];
  D.Width := Width;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetMaxLength(const Id: string; MaxLength: Integer);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrMaxLength];
  D.MaxLength := MaxLength;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetComboEditable(const Id: string; Editable: Boolean);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrEditable];
  D.Editable := Editable;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetFontFamily(const Id, Family: string);
var
  D: TRuneRibbonDelta;
  S: TRuneRibbonSnapshot;
begin
  S := ReadState;
  if S.Control(Id).EditorKind <> rekFont then
    Bad('set ribbon font family', Id, RUNE_BAD_TARGET);
  D.Fields := [rrText];
  D.Text := Family;
  UpdateAt(Id, D, S.Version);
end;

procedure TRuneRibbon.SetSpinRange(const Id: string; Min, Max, Step, Value: Integer);
var
  D: TRuneRibbonDelta;
  S: TRuneRibbonSnapshot;
begin
  S := ReadState;
  if S.Control(Id).EditorKind <> rekSpin then
    Bad('set ribbon spin range', Id, RUNE_BAD_TARGET);
  D.Fields := [rrMin, rrMax, rrStep, rrValue];
  D.Min := Min;
  D.Max := Max;
  D.Step := Step;
  D.Value := Value;
  UpdateAt(Id, D, S.Version);
end;

procedure TRuneRibbon.SetValue(const Id: string; Value: Integer);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrValue];
  D.Value := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetSliderRange(const Id: string; Min, Max, Step, Value: Integer);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrMin, rrMax, rrStep, rrValue];
  D.Min := Min;
  D.Max := Max;
  D.Step := Step;
  D.Value := Value;
  ApplyOne(Id, D);
end;

procedure TRuneRibbon.SetProgressRange(const Id: string; Min, Max, Value: Integer);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrMin, rrMax, rrValue];
  D.Min := Min;
  D.Max := Max;
  D.Value := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetIndeterminate(const Id: string; Value: Boolean);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrIndeterminate];
  D.Indeterminate := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetZoomButtons(const Id: string; Value: Boolean);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrZoomButtons];
  D.ZoomButtons := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetHref(const Id, Value: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrHref];
  D.Href := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetTooltip(const Id, Value: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrTooltip];
  D.Tooltip := Value;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SelectItem(const Id, ItemId: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrSelection];
  D.SelectedId := ItemId;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SetItems(const Id: string; const Items: TRuneRibbonItems; const SelectedId: string);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrItems, rrSelection];
  D.Items := Items;
  D.SelectedId := SelectedId;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.Refresh;
var
  S: TRuneRibbonSnapshot;
  B: TRibbonBuilder;
  I, N: Integer;
  D: TRuneRibbonDelta;
  C: TRuneRibbonCallbacks;
  Provider: TRuneRibbonProvider;
begin
  // The provider may unsubscribe or replace itself during its first call.
  // Capture the route for this one transaction; the new route applies on the next Refresh.
  Provider := FOnResolve;
  if not Assigned(Provider) then
    Exit;
  if FRefreshing then
    Bad('refresh ribbon', 'Refresh is already in progress');
  FRefreshing := True;
  try
    S := ReadState;
    B := TRibbonBuilder.Create;
    try
      B.Append('{"generation":');
      B.Append(string(UIntToStr(S.Generation)));
      B.Append(',"revision":');
      B.Append(string(UIntToStr(S.Revision)));
      B.Append(',"controls":[');
      N := 0;
      for I := 0 to High(S.Controls) do
      begin
        C := S.Controls[I].Callbacks;
        if (C.GetLabel = '') and (C.GetVisible = '') and (C.GetEnabled = '') and (C.GetPressed = '') and (C.GetItemCount = '') and (C.GetItemLabel = '') and (C.GetSelectedItemIndex = '') and
          (C.GetValue = '') and (C.GetIndeterminate = '') and (C.GetText = '') and (C.GetDateValue='') then
          Continue;
        D := Default (TRuneRibbonDelta);
        Provider(S.Controls[I], D);
        if D.Fields = [] then
          Continue;
        if N <> 0 then
          B.Append(',');
        Inc(N);
        B.Append(DeltaJson(S.Controls[I].Id, D));
      end;
      B.Append(']}');
      if N > 0 then
        ApplyJson(B.Finish);
    finally
      B.Free
    end;
  finally
    FRefreshing := False
  end;
end;

function TRuneRibbon.HandleEvent(const NodeName, EventKind, Payload: string): Boolean;
var
  N: TNode;
  E: TRuneRibbonEvent;
  Route: TRuneRibbonAction;
  RawPhase: string;
begin
  Result := False;
  if NodeName <> FName then
    Exit;
  // Source-owned requests have their own exact common receipt scheduler.
  // A bare legacy wrapper never dispatches them or lets them fall through.
  if EventKind='ribbon_source_offer' then Exit(True);
  if (EventKind = 'ribbon_action') or (EventKind = 'ribbon_select_tab') then
    Route := FOnAction
  else if EventKind = 'ribbon_preview' then
    Route := FOnPreview
  else if EventKind = 'ribbon_change' then
    Route := FOnChange
  else if EventKind = 'ribbon_navigation' then
    Route := FOnNavigation
  else
    Exit;
  Result := True;
  if not Assigned(Route) then
    Exit;
  E := Default (TRuneRibbonEvent);
  N := Parse(Payload);
  try
    E.EventKind := EventKind;
    E.Id := Str(N, 'id');
    E.Kind := Str(N, 'kind');
    // DateField has only the explicit native-local commit event. In
    // particular, the legacy phase-less generic action is not a Date action.
    if (E.Kind='dateField') and (EventKind<>'ribbon_change') then InvalidJson('date event route');
    E.Callback := Str(N, 'callback', True);
    E.Tag := Str(N, 'tag', True);
    E.ItemId := Str(N, 'item_id', True);
    E.Generation := Number(N, 'generation');
    E.Revision := Number(N, 'revision');
    E.HasText := not IsNull(Field(N, 'text'));
    E.Text := Str(N, 'text', True);
    E.DeclaredChange := Str(N, 'on_change', True);
    E.FontSource := DecodeFontSource(Str(N, 'font_source', True), True);
    E.DeclaredAction := Str(N, 'on_action', True);
    E.DeclaredPreview := Str(N, 'on_preview', True);
    E.Href := Str(N, 'href', True);
    E.HasValue := SignedNumber(N, 'value', E.Value);
    E.SelectedIndex := OptIndex(N, 'selected_index');
    E.SourceName := Str(N, 'source', True);
    if E.SourceName = 'control' then
      E.Source := rsoControl
    else if E.SourceName = 'qat' then
      E.Source := rsoQuickAccess
    else if E.SourceName = 'backstage' then
      E.Source := rsoBackstage
    else if E.SourceName = 'utilities' then
      E.Source := rsoUtilities
    else if E.SourceName <> '' then
      E.Source := rsoOther;
    E.SourceId := Str(N, 'source_id', True);
    E.Action := Str(N, 'action', True);
    if E.Action = 'other_color' then
      E.SurfaceAction := rsaOtherColor
    else if E.Action = 'pin' then
      E.SurfaceAction := rsaPin
    else if E.Action = 'move' then
      E.SurfaceAction := rsaMove
    else if E.Action = 'position' then
      E.SurfaceAction := rsaPosition
    else if E.Action = 'open' then
      E.SurfaceAction := rsaOpen
    else if E.Action = 'page' then
      E.SurfaceAction := rsaPage
    else if E.Action = 'no_color' then
      E.SurfaceAction := rsaNoColor
    else if E.Action = 'apply_current' then
      E.SurfaceAction := rsaApplyCurrent
    else if E.Action <> '' then
      E.SurfaceAction := rsaUnknown;
    E.ItemTag := Str(N, 'item_tag', True);
    E.BeforeId := Str(N, 'before_id', True);
    E.Color := SurfaceOptColor(N, 'color');
    E.HasAutomatic := not IsNull(Field(N, 'automatic'));
    if E.HasAutomatic then
      E.Automatic := Bool(N, 'automatic');
    E.HasNoColor := not IsNull(Field(N, 'no_color'));
    if E.HasNoColor then
      E.NoColor := Bool(N, 'no_color');
    if E.NoColor and (E.Automatic or E.Color.HasValue or (E.ItemId <> '')) then
      InvalidJson('conflicting no_color selection');
    E.HasPinned := not IsNull(Field(N, 'pinned'));
    if E.HasPinned then
      E.Pinned := Bool(N, 'pinned');
    E.HasQatPosition := not IsNull(Field(N, 'position'));
    if E.HasQatPosition then
    begin
      RawPhase := Str(N, 'position');
      if RawPhase = 'above' then
        E.QatPosition := rqpAbove
      else if RawPhase = 'below' then
        E.QatPosition := rqpBelow
      else
        InvalidJson('QAT position');
    end;
    E.HasOpen := not IsNull(Field(N, 'open'));
    if E.HasOpen then
      E.Open := Bool(N, 'open');
    E.ActivePage := Str(N, 'active_page', True);
    E.HasCount := SignedNumber(N, 'count', E.Count);
    if not IsNull(Field(N, 'undo_ids')) then
      E.UndoIds := Ids(N, 'undo_ids');
    if E.HasCount and ((E.Count < 0) or (E.Count <> Length(E.UndoIds))) then
      InvalidJson('undo prefix count');
    RawPhase := Str(N, 'phase', True);
    if E.Source = rsoUtilities then
    begin
      if (EventKind <> 'ribbon_action') or (RawPhase <> 'commit') or (E.Id = '') or (E.SourceId = '') or (E.SourceId = E.Id) or (E.Action <> '') or
        ((E.Kind <> 'button') and (E.Kind <> 'toggleButton') and (E.Kind <> 'hyperlink')) then
        InvalidJson('utilities command');
    end;
    if EventKind = 'ribbon_preview' then
    begin
      if E.Kind = 'slider' then
      begin
        if not E.HasValue or (RawPhase <> 'preview') then
          InvalidJson('slider preview');
        E.Phase := repPreview;
      end
      else if SurfaceKindOf(E.Kind) in [rskGallery, rskColorPalette, rskUndoList] then
      begin
        if RawPhase = 'preview' then
          E.Phase := repPreview
        else if RawPhase = 'cancel' then
        begin
          if (E.ItemId <> '') or E.Color.HasValue or (Length(E.UndoIds) <> 0) then
            InvalidJson('cancelled preview');
          E.Phase := repCancel
        end
        else
          InvalidJson('collection preview phase');
        if (E.Kind = 'undoList') and (E.Phase = repPreview) and (not E.HasCount or (E.Count = 0)) then
          InvalidJson('undo preview prefix');
      end
      else
        InvalidJson('preview control');
    end
    else if EventKind = 'ribbon_change' then
    begin
      if RawPhase <> 'commit' then
        InvalidJson('commit phase');
      if (E.Kind = 'slider') or (E.Kind = 'spinBox') then
      begin
        if not E.HasValue or E.HasText then
          InvalidJson('numeric commit');
      end
      else if (E.Kind = 'editBox') or (E.Kind = 'comboBox') or (E.Kind = 'fontComboBox') then
      begin
        if not E.HasText or E.HasValue then
          InvalidJson('text commit');
        if (E.Kind = 'fontComboBox') and ((E.Text <> '') <> (E.FontSource <> rfsUnavailable)) then
          InvalidJson('font commit source');
        if E.Kind = 'comboBox' then
        begin
          if (E.SelectedIndex >= 0) <> (E.ItemId <> '') then
            InvalidJson('combo item identity');
        end
        else if (E.ItemId <> '') or (E.SelectedIndex >= 0) then
          InvalidJson('unexpected editor selection');
      end
      else if E.Kind='dateField' then
      begin
        if E.HasText or E.HasValue or (E.ItemId<>'') or (E.SelectedIndex>=0) then
          InvalidJson('date commit');
        E.DateChange:=ReadRuneRibbonDateCommit(Payload);
        E.HasDate:=True
      end
      else if E.Kind = 'gallery' then
      begin
        if E.ItemId = '' then
          InvalidJson('gallery selection')
      end
      else if E.Kind = 'colorPalette' then
      begin
        if not E.HasAutomatic then
          InvalidJson('palette selection')
      end
      else
        InvalidJson('commit control');
      E.Phase := repCommit;
    end
    else if EventKind = 'ribbon_navigation' then
    begin
      if (RawPhase <> 'commit') or not(E.Source in [rsoQuickAccess, rsoBackstage]) then
        InvalidJson('navigation');
      E.Phase := repCommit;
    end
    else if (EventKind = 'ribbon_action') and (RawPhase = 'request') and (E.Action = 'other_color') and (E.Kind = 'colorPalette') then
      E.Phase := repRequest
    else if (EventKind = 'ribbon_action') and (RawPhase = 'commit') and (E.SurfaceAction = rsaApplyCurrent) and (E.SurfaceKind in [rskColorPalette, rskGallery]) then
      E.Phase := repCommit
    else if (EventKind = 'ribbon_action') and (RawPhase = 'commit') and (E.Kind = 'undoList') then
    begin
      if not E.HasCount or (E.Count = 0) then
        InvalidJson('undo prefix');
      if E.UndoIds[E.Count - 1] <> E.ItemId then
        InvalidJson('undo terminal entry');
      E.Phase := repCommit;
    end
    else if (EventKind = 'ribbon_action') and (RawPhase = 'commit') and (E.Source = rsoBackstage) and (E.Kind = 'page') then
    begin
      if E.ItemId = '' then
        InvalidJson('recent item');
      E.Phase := repCommit;
    end
    else if (EventKind = 'ribbon_action') and (RawPhase = 'commit') and (E.Source in [rsoQuickAccess, rsoBackstage, rsoUtilities]) and (E.Action = '') and
      ((E.Kind = 'button') or (E.Kind = 'toggleButton') or (E.Kind = 'hyperlink') or ((E.Source = rsoBackstage) and (E.Kind = 'dropDown'))) then
    begin
      { An alias dispatches the target's ordinary action, not a second selection. }
      if (E.Source = rsoQuickAccess) and (E.SourceId = '') then
        InvalidJson('QAT placement');
      if (E.Kind = 'toggleButton') and IsNull(Field(N, 'pressed')) then
        InvalidJson('toggle pressed');
      if (E.Kind = 'dropDown') and ((E.SelectedIndex < 0) or (E.ItemId = '')) then
        InvalidJson('dropdown selection');
      E.Phase := repCommit;
    end
    else if RawPhase <> '' then
      InvalidJson('phase');
    if (E.Kind = 'hyperlink') and (E.Href = '') then
      InvalidJson('href');
    E.HasPressed := not IsNull(Field(N, 'pressed'));
    if E.HasPressed then
      E.Pressed := Bool(N, 'pressed');
  finally
    N.Free
  end;
  Route(E);
end;

end.
