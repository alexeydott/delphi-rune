// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneIntegratedHeaderModel;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
uses
{$IFDEF FPC}SysUtils,Math,Generics.Collections,{$ELSE}System.SysUtils,System.Math,System.Generics.Collections,{$ENDIF}
 RuneErrors,RuneBindingJson,RuneWireUtf8,RuneTableModel,RuneTableHeaderModel,
 RuneTableHeaderController,RuneTableCellModel,RuneTableCellPresentation;

type
  /// <summary>Detached version of the read-only body paired with the owner header.</summary>
  TRuneIntegratedBodyStamp=record
    Version:TRuneTableVersion;
    DataEpoch,SourceEpoch:UInt64;
    /// <summary>Copy the actual raw cell version, data epoch and source epoch, without predicting a revision.</summary>
    class function FromCell(const Stamp:TRuneTableCellStamp):TRuneIntegratedBodyStamp;static;
    /// <summary>Check nonzero body version and source/data epochs; does not establish current native authority.</summary>
    function Valid:Boolean;
    /// <summary>Compare the complete exact body stamp, independent of native frame geometry.</summary>
    function Matches(const Other:TRuneIntegratedBodyStamp):Boolean;
    /// <summary>Validate actual native advancement; never assigns or predicts a version.</summary>
    function SuccessorOf(const Previous:TRuneIntegratedBodyStamp):Boolean;
    /// <summary>Encode the exact body stamp as canonical named JSON.</summary>
    function ToJson:string;
  end;
  /// <summary>Complete owner header and actual body version, independent of frame geometry.</summary>
  TRuneIntegratedPairStamp=record
    Header:TRuneHeaderStamp;Body:TRuneIntegratedBodyStamp;
    /// <summary>Check body and header stamp structure; freshness is established separately.</summary>
    function Valid:Boolean;
    /// <summary>Compare the exact paired header and body version without considering geometry.</summary>
    function Matches(const Other:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Encode the complete paired stamp as canonical named JSON.</summary>
    function ToJson:string;
  end;
  /// <summary>Native-issued live standalone grid scope. The root identifier is persistent; the lease is not.</summary>
  TRuneIntegratedScope=record
    Root:string;
    Lease,OwnerIncarnation,Attachment,DocumentGeneration:UInt64;
    /// <summary>Validate the root-only scope identity and its nonzero lease and incarnation.</summary>
    function Valid:Boolean;
    /// <summary>Compare the exact root, lease, attachment, document generation and owner incarnation.</summary>
    function Matches(const Other:TRuneIntegratedScope):Boolean;
    /// <summary>Encode the exact root scope; does not mint its lease.</summary>
    function ToJson:string;
  end;
  /// <summary>Native-issued read-only facet token bound to one exact root pair, column and catalogue.</summary>
  TRuneIntegratedFacetToken=record
    Scope:TRuneIntegratedScope;Pair:TRuneIntegratedPairStamp;Column,GroupingId:TRuneTableKey;
    CatalogRevision,Nonce:UInt64;CatalogFingerprint:string;
    /// <summary>Validate facet token structure, pair incarnation, stable keys and catalogue identity.</summary>
    function Valid:Boolean;
    /// <summary>Compare every exact field of the delivered facet token.</summary>
    function Matches(const Other:TRuneIntegratedFacetToken):Boolean;
    /// <summary>Check that the absent-token sentinel contains no retained payload.</summary>
    function EmptyPayload:Boolean;
    /// <summary>Encode the exact delivered facet token; encoding never authorizes a read.</summary>
    function ToJson:string;
  end;
  /// <summary>Identity of one native-issued immutable facet publication for an exact delivered token.</summary>
  TRuneIntegratedFacetPublicationId=record
    Token:TRuneIntegratedFacetToken;Serial:UInt64;
    /// <summary>Validate the publication serial and its complete facet token.</summary>
    function Valid:Boolean;
    /// <summary>Compare the exact facet token and publication serial.</summary>
    function Matches(const Other:TRuneIntegratedFacetPublicationId):Boolean;
    /// <summary>Encode the existing facet publication identity without creating one.</summary>
    function ToJson:string;
  end;
  /// <summary>Read-only facet request lifecycle before publication; None means no pending token.</summary>
  TRuneIntegratedFacetPendingPhase=(rifppNone,rifppOffered,rifppExecuting);
  /// <summary>Facet page publication lifecycle before and after exact adoption.</summary>
  TRuneIntegratedFacetPublicationPhase=(rifpubNone,rifpubPendingAdoption,rifpubAdopted);
  /// <summary>Terminal facet disposition, separate from root business outcome or source effect.</summary>
  TRuneIntegratedFacetTerminalKind=(riftermNone,riftermResolved,riftermCancelled,riftermRejected,riftermDiscarded);
  /// <summary>One exact facet read terminal identity with optional issued page publication.</summary>
  TRuneIntegratedFacetTerminal=record
    Token:TRuneIntegratedFacetToken;Kind:TRuneIntegratedFacetTerminalKind;
    HasPublication:Boolean;Publication:TRuneIntegratedFacetPublicationId;
    /// <summary>Check the terminal kind, token and required publication identity consistency.</summary>
    function Valid:Boolean;
    /// <summary>Compare the complete exact facet terminal identity.</summary>
    function Matches(const Other:TRuneIntegratedFacetTerminal):Boolean;
    /// <summary>Encode the observed terminal identity for exact acknowledgement.</summary>
    function ToJson:string;
  end;
  /// <summary>Detached native readback of current facet registry, pending token, publication and ACK tombstone.</summary>
  TRuneIntegratedFacetRegistryRead=record
    Scope:TRuneIntegratedScope;Pair:TRuneIntegratedPairStamp;
    PendingPhase:TRuneIntegratedFacetPendingPhase;Pending:TRuneIntegratedFacetToken;
    PublicationPhase:TRuneIntegratedFacetPublicationPhase;Publication:TRuneIntegratedFacetPublicationId;
    HasTerminal,HasLastAck:Boolean;Terminal,LastAck:TRuneIntegratedFacetTerminal;
    /// <summary>Match the exact current offered or executing read token.</summary>
    function MatchesPending(const Token:TRuneIntegratedFacetToken):Boolean;
    /// <summary>Require the same current adopted page and exact positive resolved ACK.</summary>
    function MatchesReadyPage(const Id:TRuneIntegratedFacetPublicationId):Boolean;
  end;
  /// <summary>Typed facet action intent; selection, match-none and clear are distinct.</summary>
  TRuneIntegratedFacetIntent=(rifiNone,rifiSelection,rifiMatchNone,rifiClear);
  /// <summary>Exact adopted-page and touched-key witness accompanying one root facet action.</summary>
  TRuneIntegratedFacetWitness=record
    Present:Boolean;Publication:TRuneIntegratedFacetPublicationId;DraftRevision:UInt64;
    Intent:TRuneIntegratedFacetIntent;TouchedKeys:TRuneHeaderKeys;
    /// <summary>Check that the absent-witness sentinel contains no authority or payload.</summary>
    function EmptyPayload:Boolean;
    /// <summary>Validate the exact publication, revision, intent and canonical touched key list.</summary>
    function Valid:Boolean;
    /// <summary>Compare every field of the exact facet-action witness.</summary>
    function Matches(const Other:TRuneIntegratedFacetWitness):Boolean;
    /// <summary>Encode the existing facet witness for its root receipt; no new authority.</summary>
    function ToJson:string;
  end;
  /// <summary>One exact native offer. The numbers alone do not authorize native ingress.</summary>
  TRuneIntegratedReceipt=record
    Serial:UInt64;Scope:TRuneIntegratedScope;Expected:TRuneIntegratedPairStamp;
    Action:TRuneHeaderAction;FacetWitness:TRuneIntegratedFacetWitness;
    /// <summary>Validate a complete root-only receipt and any required exact facet witness.</summary>
    function Valid:Boolean;
    /// <summary>Compare exact root scope, receipt serial, expected pair, typed action and facet witness.</summary>
    function Matches(const Other:TRuneIntegratedReceipt):Boolean;
    /// <summary>Encode one existing root receipt; never mint a native receipt by encoding.</summary>
    function ToJson:string;
  end;
  /// <summary>Root receipt lifecycle from offer through exact terminal or retained cleanup.</summary>
  TRuneIntegratedTransactionPhase=(ritNone,ritOffered,ritClaimed,ritExecuting,
    ritPublished,ritAdopted,ritTerminal,ritCleanupPending);
  /// <summary>Detached readback of the exact root transaction, phase and optional marked effect or view.</summary>
  TRuneIntegratedTransaction=record
    Phase:TRuneIntegratedTransactionPhase;
    Receipt:TRuneIntegratedReceipt;
    HasEffect,HasView,HasActual:Boolean;
    Effect:TRuneHeaderEffect;View:TRuneHeaderViewResult;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Test whether this transaction describes the exact supplied root receipt.</summary>
    function MatchesReceipt(const Value:TRuneIntegratedReceipt):Boolean;
  end;
  /// <summary>Distinguish the first pair installation from an explicit same-owner refresh.</summary>
  TRuneIntegratedPublicationKind=(ripInstall,ripRefresh);
  /// <summary>Native-issued root publication lifecycle, including exact retirement.</summary>
  TRuneIntegratedPublicationPhase=(rippNone,rippPendingAdoption,rippAdopted,rippRetired);
  /// <summary>Native-issued publication identity, distinct from a user action receipt.</summary>
  TRuneIntegratedPublicationId=record
    Serial:UInt64;Kind:TRuneIntegratedPublicationKind;Scope:TRuneIntegratedScope;
    PriorHasHeader:Boolean;PriorHeader:TRuneHeaderStamp;PriorBody:TRuneIntegratedBodyStamp;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Validate the issued publication identity and actual body successor.</summary>
    function Valid:Boolean;
    /// <summary>Compare exact root scope, serial, publication kind, predecessor and actual pair.</summary>
    function Matches(const Other:TRuneIntegratedPublicationId):Boolean;
    /// <summary>Encode one exact native-issued root publication identity.</summary>
    function ToJson:string;
  end;
  /// <summary>Readback of a native root publication identity and adoption or retirement phase.</summary>
  TRuneIntegratedPublication=record
    Phase:TRuneIntegratedPublicationPhase;Identity:TRuneIntegratedPublicationId;
  end;
  /// <summary>Detached finite read-only body. Selection, activation, copy and icon/band commands are disabled.</summary>
  TRuneIntegratedBodyValue=record
    Data:TRuneTableSnapshot;Presentation:TRuneTableCellPresentation;
    /// <summary>Deep-copy the detached finite body snapshot and presentation.</summary>
    function Clone:TRuneIntegratedBodyValue;
    /// <summary>Validate the complete read-only body against its exact authoritative header and logical count.</summary>
    procedure ValidateFor(const Header:TRuneHeaderSnapshot);
    /// <summary>Compare complete detached body data and presentation content.</summary>
    function SameContent(const Other:TRuneIntegratedBodyValue):Boolean;
    /// <summary>Encode a body replacement against the exact supplied predecessor stamp.</summary>
    function ReplaceJson(const Old:TRuneIntegratedBodyStamp):string;
  end;
  /// <summary>Exact same-version native readback. ProjectedHeader is a canonical projection, not the full owner criteria/model.</summary>
  TRuneIntegratedReadState=record
    Scope:TRuneIntegratedScope;BodyStamp:TRuneIntegratedBodyStamp;
    HasPair:Boolean;Actual:TRuneIntegratedPairStamp;
    ProjectedHeader:string;Body:TRuneIntegratedBodyValue;
    Transaction:TRuneIntegratedTransaction;Publication:TRuneIntegratedPublication;
    SourceUncertain,Retired,Presented,Enabled:Boolean;
    /// <summary>Check the native readback against the expected exact scope, authoritative header and complete body.</summary>
    function MatchesPair(const ExpectedScope:TRuneIntegratedScope;
      const Header:TRuneHeaderSnapshot;const ExpectedBody:TRuneIntegratedBodyValue):Boolean;
  end;
  /// <summary>Tagged root receipt operations; no operation mints native authority from caller data.</summary>
  TRuneIntegratedReceiptOp=(riroGet,riroClaim,riroBegin,riroDecline,riroRetire);
  /// <summary>Tagged root publication read, adoption and retirement operations.</summary>
  TRuneIntegratedPublicationOp=(ripoGet,ripoAdopt,ripoRetire);
  /// <summary>Internal status attempt discriminator used for exact installation or provisional abort tracking.</summary>
  TRuneIntegratedStatusAttempt=(risaOrdinary,risaInstall,risaAbort);

  /// <summary>B1 is opt-in; detached values confer no native input authority.</summary>
  TRuneIntegratedFilterEditor=(rifeNone,rifeText,rifeOwnerRaw,rifeBoolean,rifeSigned,
    rifeUnsigned,rifeDecimal,rifeDate,rifeFacet);
  /// <summary>Owner policy for empty scalar text: reject, literal empty value, or permitted Clear.</summary>
  TRuneIntegratedFilterEmptyPolicy=(rifepReject,rifepLiteral,rifepClear);
  /// <summary>Committed filter projection: absent, exactly representable, or display-only opaque.</summary>
  TRuneIntegratedFilterCommittedKind=(rifckAbsent,rifckExact,rifckOpaque);
  /// <summary>Typed owner-declared filter editor, permitted operators and kinds, and submission policy.</summary>
  TRuneIntegratedFilterPolicy=record
    Editor:TRuneIntegratedFilterEditor;
    Operators:TRuneHeaderOperators;
    ValueKinds:TRuneHeaderScalarKinds;
    EntryMode:TRuneHeaderEntryMode;
    DelayMs:Cardinal;
    EmptyPolicy:TRuneIntegratedFilterEmptyPolicy;
    /// <summary>Validate the editor's operator, scalar, entry mode, delay and empty policy combination.</summary>
    procedure Validate;
    /// <summary>Require that the typed presentation is a permitted subset of the exact owner column.</summary>
    procedure ValidateFor(const Col:TRuneHeaderColumn);
    /// <summary>Check whether the typed criterion is representable by this policy.</summary>
    function Supports(const Criterion:TRuneHeaderCriterion):Boolean;
    /// <summary>Compare the complete typed filter policy.</summary>
    function Matches(const Other:TRuneIntegratedFilterPolicy):Boolean;
  end;
  /// <summary>Explicit owner date calendar presentation on a typed date field. Absent is the old B1 behavior.</summary>
  TRuneIntegratedDatePickerPresentation=record
    Present,ShowToday:Boolean;
    LocaleTag,MinISO,MaxISO,TodayISO:string;
    /// <summary>Validate optional locale, Gregorian ISO dates, inclusive bounds and owner-provided Today.</summary>
    procedure Validate;
    /// <summary>Require date-picker metadata only on a compatible typed date comparison policy.</summary>
    procedure ValidateForPolicy(HasPolicy:Boolean;const Policy:TRuneIntegratedFilterPolicy);
    /// <summary>Compare exact locale, bounds, Today value and presentation opt-in.</summary>
    function Matches(const Other:TRuneIntegratedDatePickerPresentation):Boolean;
    /// <summary>Check whether an exact civil ISO date falls within any supplied date bounds.</summary>
    function CanSelect(const ISODate:string):Boolean;
    /// <summary>Only an explicit, owner-provided canonical Today inside bounds is selectable.</summary>
    function TodaySelectable:Boolean;
  end;
  /// <summary>Explicit complete flat facet presentation; catalog identity is owner-issued, not a computed row hash.</summary>
  TRuneIntegratedDistinctValues=record
    Present,AllowInclude,AllowExclude,AllowMatchNone:Boolean;
    GroupingId:TRuneTableKey;
    CatalogRevision:UInt64;
    CatalogFingerprint:string;
    MaxRules:Cardinal;
    /// <summary>Validate explicit complete-flat catalogue identity, revision, fingerprint and mode/rule bounds.</summary>
    procedure Validate;
    /// <summary>Require symmetric opt-in between facet editor and distinct-value metadata.</summary>
    procedure ValidateForPolicy(HasPolicy:Boolean;const Policy:TRuneIntegratedFilterPolicy);
    /// <summary>Check whether the exact typed facet selection is permitted by the catalogue and policy.</summary>
    function Supports(const Selection:TRuneHeaderFacetSelection;const Policy:TRuneIntegratedFilterPolicy):Boolean;
    /// <summary>Compare the stable facet grouping, mode permissions and rule limit.</summary>
    function MatchesPolicy(const Other:TRuneIntegratedDistinctValues):Boolean;
    /// <summary>Compare the current catalogue revision and fingerprint under the stable grouping identity.</summary>
    function MatchesChoices(const Other:TRuneIntegratedDistinctValues):Boolean;
    /// <summary>Reject a regressing or conflicting catalogue identity on a same-owner transition.</summary>
    procedure ValidateChoiceSuccessor(const Other:TRuneIntegratedDistinctValues);
  end;
  /// <summary>One exact stable column's filter presentation, optional calendar or complete flat facet metadata.</summary>
  TRuneIntegratedFilterColumnProfile=record
    Column:TRuneTableKey;
    ClearAllowed,HasPolicy:Boolean;
    Policy:TRuneIntegratedFilterPolicy;
    DatePicker:TRuneIntegratedDatePickerPresentation;
    DistinctValues:TRuneIntegratedDistinctValues;
    /// <summary>Check whether the column's typed projection can represent the criterion exactly.</summary>
    function Supports(const Criterion:TRuneHeaderCriterion):Boolean;
    /// <summary>Compare editor and stable column policy metadata independently of choices revision.</summary>
    function MatchesColumns(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
    /// <summary>Compare the exact current choices metadata independently of the stable column policy.</summary>
    function MatchesChoices(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
    /// <summary>Validate this presentation against the corresponding authoritative header column.</summary>
    procedure ValidateFor(const Col:TRuneHeaderColumn);
    /// <summary>Compare the complete column presentation, including policy and catalogue metadata.</summary>
    function Matches(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
  end;
  /// <summary>Detached array of column-specific owner filter presentation policies.</summary>
  TRuneIntegratedFilterColumnProfiles=array of TRuneIntegratedFilterColumnProfile;
  /// <summary>Owner-supplied subset of the existing typed column permissions; disabled by default.</summary>
  TRuneIntegratedFilterProfile=record
    Enabled:Boolean;
    Columns:TRuneIntegratedFilterColumnProfiles;
    /// <summary>Deep-copy the complete detached filter profile.</summary>
    function Clone:TRuneIntegratedFilterProfile;
    /// <summary>Validate the complete declared profile against the authoritative header; reject unsupported opt-in.</summary>
    procedure ValidateFor(const State:TRuneHeaderSnapshot);
    /// <summary>Return the detached profile for one stable column key, or an absent presentation.</summary>
    function ForColumn(const Key:TRuneTableKey):TRuneIntegratedFilterColumnProfile;
  end;
  /// <summary>Exact readback for one stable column. Opaque never exposes a surrogate typed criterion.</summary>
  TRuneIntegratedFilterColumnProjection=record
    Profile:TRuneIntegratedFilterColumnProfile;
    Kind:TRuneIntegratedFilterCommittedKind;
    Criterion:TRuneHeaderCriterion;
    Summary:string;
    /// <summary>Validate the committed absent/exact/opaque projection against actual column state and summary.</summary>
    procedure Validate(const Key:TRuneTableKey;Active:Boolean;const ActualSummary:string);
    /// <summary>Compare exact committed filter state and presentation metadata.</summary>
    function Matches(const Other:TRuneIntegratedFilterColumnProjection):Boolean;
    /// <summary>Presentation only; null/blank/opaque committed state is clear-only for this popup.</summary>
    function DatePickerAvailable:Boolean;
    /// <summary>Report whether a typed flat facet popup can be offered; no native input or Apply authority.</summary>
    function FacetAvailable:Boolean; // presentation only; no native authority until witness phase
  end;
  /// <summary>Detached array of exact per-column committed filter projections.</summary>
  TRuneIntegratedFilterColumns=array of TRuneIntegratedFilterColumnProjection;
  /// <summary>Native-visible header catalogue and typed committed projections; not a substitute for owner criteria.</summary>
  TRuneIntegratedFilterHeaderProjection=record
    Base:TRuneHeaderSnapshot; // projected catalog only, NOT the full source authority model
    Columns:TRuneIntegratedFilterColumns;
  end;

  /// <summary>One stable distinct-value key, exact typed scalar, display caption, enabled flag and optional owner count.</summary>
  TRuneIntegratedFacetNode=record
    Key:TRuneTableKey;Value:TRuneHeaderScalar;Caption:string;Enabled,HasRowCount:Boolean;RowCount:UInt64;
  end;
  /// <summary>Detached array of complete flat distinct-value nodes.</summary>
  TRuneIntegratedFacetNodes=array of TRuneIntegratedFacetNode;
  /// <summary>Complete finite owner facet catalogue; stable fingerprint and exact total must match the delivered token.</summary>
  TRuneIntegratedFacetPage=record
    Complete:Boolean;CatalogFingerprint:string;Total:Cardinal;Nodes:TRuneIntegratedFacetNodes;
    /// <summary>Deep-copy the detached complete facet page and its node array.</summary>
    function Clone:TRuneIntegratedFacetPage;
    /// <summary>Validate completeness, unique typed selectors and keys, captions, counts and bounds.</summary>
    procedure Validate;
    /// <summary>Validate the complete page for the exact delivered token, current owner state and declared profile.</summary>
    procedure ValidateFor(const Token:TRuneIntegratedFacetToken;const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile);
    /// <summary>Compare page identity and every exact typed node, caption, permission and optional count.</summary>
    function Matches(const Other:TRuneIntegratedFacetPage):Boolean;
    /// <summary>Count charged UTF-16 text units for this detached page.</summary>
    function TextUnits:Int64;
    /// <summary>Encode the validated complete typed facet page as canonical named JSON.</summary>
    function ToJson:string;
  end;
  /// <summary>Readback of an exact issued facet publication and its detached complete page.</summary>
  TRuneIntegratedFacetPageReply=record
    Publication:TRuneIntegratedFacetPublicationId;Page:TRuneIntegratedFacetPage;
  end;
  /// <summary>Tagged facet read token actions: begin, cancel or reject; no owner business mutation.</summary>
  TRuneIntegratedFacetTokenOp=(riftoBegin,riftoCancel,riftoReject);
  /// <summary>Tagged facet publication actions: read page or adopt the exact issued page.</summary>
  TRuneIntegratedFacetPublicationOp=(rifpoPage,rifpoAdopt);
  /// <summary>C1 first slice: one immutable relation on an exact displayed master occurrence.</summary>
  TRuneIntegratedDetailRelation=record
    Occurrence,Slot:string;
    Revision:UInt64;
    /// <summary>Validate stable parent occurrence, relation slot and positive owner relation revision.</summary>
    function Valid:Boolean;
    /// <summary>Compare the exact displayed parent occurrence, relation slot and revision.</summary>
    function Matches(const Other:TRuneIntegratedDetailRelation):Boolean;
  end;
  /// <summary>Detached complete relation catalogue for the current displayed root body.</summary>
  TRuneIntegratedDetailRelations=array of TRuneIntegratedDetailRelation;
  /// <summary>Exactly one child path component; ordinary root Scope remains depth zero.</summary>
  TRuneIntegratedDetailInstance=record
    Root,MasterOccurrence,Relation:string;
    /// <summary>Validate the root and exactly one child occurrence path component.</summary>
    function Valid:Boolean;
    /// <summary>Compare the exact root, master occurrence and relation slot.</summary>
    function Matches(const Other:TRuneIntegratedDetailInstance):Boolean;
    /// <summary>Encode the identified child instance; never use it as a root-only receipt scope.</summary>
    function ToJson:string;
  end;
  /// <summary>Native-issued read-only child load token bound to exact parent pair, occurrence and relation revision.</summary>
  TRuneIntegratedDetailLoadToken=record
    Parent:TRuneIntegratedScope;
    ParentPair:TRuneIntegratedPairStamp;
    Instance:TRuneIntegratedDetailInstance;
    RelationRevision,RegistryIncarnation,Nonce:UInt64;
    /// <summary>Validate the exact child load token structure and its parent-pair incarnation.</summary>
    function Valid:Boolean;
    /// <summary>Compare every field of the exact delivered child load token.</summary>
    function Matches(const Other:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Match the current root scope, parent pair, registry incarnation and authorized relation catalogue.</summary>
    function MatchesBinding(const RootScope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;
      Incarnation:UInt64;const Relations:TRuneIntegratedDetailRelations):Boolean;
    /// <summary>Encode the exact delivered child load token; no source read authority is created.</summary>
    function ToJson:string;
  end;
  /// <summary>Native-issued child scope. It can share the parent's attachment, never its identity.</summary>
  TRuneIntegratedDetailScope=record
    Instance:TRuneIntegratedDetailInstance;
    Lease,OwnerIncarnation,Attachment,DocumentGeneration:UInt64;
    /// <summary>Validate the separate depth-one child scope without loosening root-only scope validation.</summary>
    function Valid:Boolean;
    /// <summary>Compare the exact logical child instance and lease identity.</summary>
    function Matches(const Other:TRuneIntegratedDetailScope):Boolean;
    /// <summary>Match a child scope to the delivered parent occurrence and live relation token.</summary>
    function MatchesToken(const Token:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Encode the exact logical child scope as a named JSON record.</summary>
    function ToJson:string;
  end;
  /// <summary>Install-only child publication; no ordinary root publication parser or Refresh authority.</summary>
  TRuneIntegratedDetailPublicationId=record
    Serial:UInt64;
    Scope:TRuneIntegratedDetailScope;
    PriorBody:TRuneIntegratedBodyStamp;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Validate the issued child install publication and its actual child body successor.</summary>
    function Valid:Boolean;
    /// <summary>Compare the exact child publication scope, predecessor, actual pair and serial.</summary>
    function Matches(const Other:TRuneIntegratedDetailPublicationId):Boolean;
    /// <summary>Match the issued child publication with the original exact load token.</summary>
    function MatchesToken(const Token:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Encode the exact native-issued child publication identity.</summary>
    function ToJson:string;
  end;
  /// <summary>Terminal child read disposition: cancellation, rejection, discard or collapse.</summary>
  TRuneIntegratedDetailTerminalKind=(ridtCancelled,ridtRejected,ridtDiscarded,ridtCollapsed);
  /// <summary>Exact delivered terminal identity, retained until native acknowledges this same identity.</summary>
  TRuneIntegratedDetailTerminal=record
    Token:TRuneIntegratedDetailLoadToken;
    Kind:TRuneIntegratedDetailTerminalKind;
    HasPublication:Boolean;
    Publication:TRuneIntegratedDetailPublicationId;
    /// <summary>Validate the terminal disposition and its required child publication.</summary>
    function Valid:Boolean;
    /// <summary>Compare the complete exact child terminal identity.</summary>
    function Matches(const Other:TRuneIntegratedDetailTerminal):Boolean;
    /// <summary>Encode the observed terminal identity for exact acknowledgement.</summary>
    function ToJson:string;
  end;
  /// <summary>Native readback of current detail registry, pending or mounted child and retained terminal.</summary>
  TRuneIntegratedDetailRegistryRead=record
    Scope:TRuneIntegratedScope;
    Enabled,HasPending,HasMounted,HasTerminal,TerminalAcknowledged:Boolean;
    ParentPair:TRuneIntegratedPairStamp;
    RegistryIncarnation:UInt64;
    Pending,Mounted:TRuneIntegratedDetailLoadToken;
    Terminal:TRuneIntegratedDetailTerminal;
    /// <summary>Match the exact registered root scope and current paired parent version.</summary>
    function MatchesBinding(const RootScope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Match the exact pending child read token.</summary>
    function MatchesPending(const Token:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Match the exact currently mounted occurrence token.</summary>
    function MatchesMounted(const Token:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Match the retained terminal belonging to the exact child token.</summary>
    function MatchesTerminal(const Token:TRuneIntegratedDetailLoadToken):Boolean;
  end;
  /// <summary>Readback of the independently keyed child scope, issued publication and detached child header/body.</summary>
  TRuneIntegratedDetailChildRead=record
    Scope:TRuneIntegratedDetailScope;
    BodyStamp:TRuneIntegratedBodyStamp;
    HasPair,SourceUncertain,Retired:Boolean;
    Actual:TRuneIntegratedPairStamp;
    ProjectedHeader:string;
    Body:TRuneIntegratedBodyValue;
    PublicationPhase:TRuneIntegratedPublicationPhase;
    Publication:TRuneIntegratedDetailPublicationId;
    /// <summary>Verify the exact resolved child publication and detached content against the delivered load token.</summary>
    function MatchesResolved(const Token:TRuneIntegratedDetailLoadToken;
      const Header:TRuneHeaderSnapshot;const ExpectedBody:TRuneIntegratedBodyValue):Boolean;
  end;
  /// <summary>Explicit detail catalogue enable or same-owner rebind request.</summary>
  TRuneIntegratedDetailCatalogueOp=(ridcoEnable,ridcoRebind);
  /// <summary>Read child publication or cancel one exact delivered child token.</summary>
  TRuneIntegratedDetailTokenOp=(ridtoChild,ridtoCancel);
  /// <summary>Adopt or discard an exact issued child publication.</summary>
  TRuneIntegratedDetailPublicationOp=(ridpoAdopt,ridpoDiscard);

/// <summary>Project only the reviewed chooser capabilities; keep full typed filters in the owner model.</summary>
function RuneIntegratedHeaderJson(const State:TRuneHeaderSnapshot):string;
/// <summary>Validate the exact chooser-only subset and complete mutable visibility set.</summary>
procedure ValidateRuneIntegratedAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot);
/// <summary>Encode a validated ordinary typed root action as canonical JSON without dispatching it.</summary>
function RuneIntegratedActionJson(const Action:TRuneHeaderAction):string;
/// <summary>Absence may settle only a provisional registration or an abort attempted after an exact empty-scope read.
/// It can never replace a positive retired read for a known pair or issued publication.</summary>
function RuneIntegratedMayAcceptRegistrationAbsence(HavePair,PublicationIssued,InstallAttempted,AbortAfterExactEmptyRead:Boolean):Boolean;
/// <summary>Internal attempt marker immediately before invoking the registered transport; a local guard denial never records an attempt.</summary>
function RuneIntegratedRecordStatusAttempt(TransportCurrent,NativeCallbackActive:Boolean;Operation:TRuneIntegratedStatusAttempt;
 var InstallAttempted,AbortAttempted:Boolean):Boolean;
/// <summary>Match only a native-issued install publication linked to this controller's actual attempted install.</summary>
function RuneIntegratedMayLearnInstallPublication(InstallAttempted:Boolean;const Scope:TRuneIntegratedScope;
 const Prior:TRuneIntegratedBodyStamp;const Actual:TRuneIntegratedPairStamp;const Identity:TRuneIntegratedPublicationId):Boolean;
/// <summary>Encode a read-only root grid state request for one exact root identifier.</summary>
function RuneIntegratedGetJson(const Root:string):string;
/// <summary>Encode explicit root registration against the existing actual body stamp.</summary>
function RuneIntegratedRegisterJson(const Root:string;const Expected:TRuneIntegratedBodyStamp):string;
/// <summary>Encode exact provisional registration abort; does not retire a published effect.</summary>
function RuneIntegratedAbortRegistrationJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Encode first paired header/body installation for the exact registered scope.</summary>
function RuneIntegratedInstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
  const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Encode a tagged operation on an existing exact root receipt.</summary>
function RuneIntegratedReceiptJson(Op:TRuneIntegratedReceiptOp;const Receipt:TRuneIntegratedReceipt):string;
/// <summary>Encode a tagged operation on an existing native-issued root publication.</summary>
function RuneIntegratedPublicationJson(Op:TRuneIntegratedPublicationOp;const Id:TRuneIntegratedPublicationId):string;
/// <summary>Encode the actual owner-marked outcome for one exact receipt.</summary>
function RuneIntegratedMarkEffectJson(const Receipt:TRuneIntegratedReceipt;Effect:TRuneHeaderEffect):string;
/// <summary>Encode the authoritative paired header/body publication following an exact owner receipt.</summary>
function RuneIntegratedPublishJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;
  const Body:TRuneIntegratedBodyValue):string;
/// <summary>Encode acknowledgement of the actual adopted root pair for the exact receipt.</summary>
function RuneIntegratedAdoptedJson(const Receipt:TRuneIntegratedReceipt;const Actual:TRuneIntegratedPairStamp):string;
/// <summary>Encode the exact observed root terminal effect and view acknowledgement.</summary>
function RuneIntegratedFinishJson(const Receipt:TRuneIntegratedReceipt;Effect:TRuneHeaderEffect;View:TRuneHeaderViewResult):string;
/// <summary>Encode retirement of one exact existing root pair.</summary>
function RuneIntegratedRetireAtJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp):string;
/// <summary>Read and validate one complete root receipt, optionally using the typed inline profile.</summary>
function ReadRuneIntegratedReceipt(const Json:string;InlineB1:Boolean=False):TRuneIntegratedReceipt;
/// <summary>Read the exact root transaction and its phase/outcome; no new source effect.</summary>
function ReadRuneIntegratedTransaction(const Json:string;InlineB1:Boolean=False):TRuneIntegratedTransaction;
/// <summary>Read one exact native-issued root publication identity and phase.</summary>
function ReadRuneIntegratedPublication(const Json:string):TRuneIntegratedPublication;
/// <summary>Read the complete native root header/body state with optional typed inline projection.</summary>
function ReadRuneIntegratedState(const Json:string;InlineB1:Boolean=False):TRuneIntegratedReadState;

/// <summary>Read-only child relation catalogue is bound to actual complete retained parent body.</summary>
procedure ValidateRuneIntegratedDetailRelations(const Relations:TRuneIntegratedDetailRelations;
  const ParentBody:TRuneIntegratedBodyValue);
/// <summary>No child input/Apply, B1 profile or mutable header permissions in the first C1 slice.</summary>
procedure ValidateRuneIntegratedDetailBody(const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue);
/// <summary>Encode explicit detail catalogue enable or rebind against the current exact parent pair.</summary>
function RuneIntegratedDetailCatalogueJson(Op:TRuneIntegratedDetailCatalogueOp;const Scope:TRuneIntegratedScope;
  const Pair:TRuneIntegratedPairStamp;const Relations:TRuneIntegratedDetailRelations;
  const ParentBody:TRuneIntegratedBodyValue):string;
/// <summary>Encode a read-only detail registry state query for the exact root.</summary>
function RuneIntegratedDetailStateJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Encode a read or cancel operation for one exact delivered child token.</summary>
function RuneIntegratedDetailTokenJson(Op:TRuneIntegratedDetailTokenOp;const Token:TRuneIntegratedDetailLoadToken):string;
/// <summary>Encode detached child resolution bound to the exact delivered token and authoritative child body.</summary>
function RuneIntegratedDetailResolveJson(const Token:TRuneIntegratedDetailLoadToken;
  const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Encode exact child publication adoption or discard; does not mint a publication.</summary>
function RuneIntegratedDetailPublicationJson(Op:TRuneIntegratedDetailPublicationOp;
  const Token:TRuneIntegratedDetailLoadToken;const Publication:TRuneIntegratedDetailPublicationId):string;
/// <summary>Encode exact child collapse against the mounted child scope and actual pair.</summary>
function RuneIntegratedDetailCollapseJson(const Token:TRuneIntegratedDetailLoadToken;
  const Scope:TRuneIntegratedDetailScope;const Actual:TRuneIntegratedPairStamp):string;
/// <summary>Encode acknowledgement of the exact observed child terminal identity.</summary>
function RuneIntegratedDetailAckJson(const Terminal:TRuneIntegratedDetailTerminal):string;
/// <summary>Encode explicit detail registry disable after exact child cleanup.</summary>
function RuneIntegratedDetailDisableJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Read a validated child load token from strict named JSON.</summary>
function ReadRuneIntegratedDetailToken(const Json:string):TRuneIntegratedDetailLoadToken;
/// <summary>Decode one validated child load token from an exact parsed JSON value.</summary>
function ReadRuneIntegratedDetailTokenValue(N:TRuneJsonValue):TRuneIntegratedDetailLoadToken;
/// <summary>Read a validated child terminal identity from strict named JSON.</summary>
function ReadRuneIntegratedDetailTerminal(const Json:string):TRuneIntegratedDetailTerminal;
/// <summary>Decode a validated child terminal identity from an exact parsed JSON value.</summary>
function ReadRuneIntegratedDetailTerminalValue(N:TRuneJsonValue):TRuneIntegratedDetailTerminal;
/// <summary>Decode a validated root-only scope; never admit a child path here.</summary>
function ReadRuneIntegratedRootScopeValue(N:TRuneJsonValue):TRuneIntegratedScope;
/// <summary>Decode one validated facet read token from an exact parsed JSON value.</summary>
function ReadRuneIntegratedFacetTokenValue(N:TRuneJsonValue):TRuneIntegratedFacetToken;
/// <summary>Read a validated facet token from strict named JSON.</summary>
function ReadRuneIntegratedFacetToken(const Json:string):TRuneIntegratedFacetToken;
/// <summary>Decode a complete exact facet publication identity from parsed JSON.</summary>
function ReadRuneIntegratedFacetPublicationValue(N:TRuneJsonValue):TRuneIntegratedFacetPublicationId;
/// <summary>Decode a validated facet terminal identity from parsed JSON.</summary>
function ReadRuneIntegratedFacetTerminalValue(N:TRuneJsonValue):TRuneIntegratedFacetTerminal;
/// <summary>Read an exact facet terminal identity from strict named JSON.</summary>
function ReadRuneIntegratedFacetTerminal(const Json:string):TRuneIntegratedFacetTerminal;
/// <summary>Decode a validated adopted-page and touched-key witness from parsed JSON.</summary>
function ReadRuneIntegratedFacetWitnessValue(N:TRuneJsonValue):TRuneIntegratedFacetWitness;
/// <summary>Read and validate native facet registry state and retained ACK identity.</summary>
function ReadRuneIntegratedFacetState(const Json:string):TRuneIntegratedFacetRegistryRead;
/// <summary>Read an exact issued facet page and its publication identity.</summary>
function ReadRuneIntegratedFacetPage(const Json:string):TRuneIntegratedFacetPageReply;
/// <summary>Encode a read-only facet registry state query for the exact root scope.</summary>
function RuneIntegratedFacetStateJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Encode begin, cancel or reject on the exact existing delivered facet token.</summary>
function RuneIntegratedFacetTokenJson(Op:TRuneIntegratedFacetTokenOp;const Token:TRuneIntegratedFacetToken):string;
/// <summary>Encode page read or exact adoption on an already issued facet publication.</summary>
function RuneIntegratedFacetPublicationJson(Op:TRuneIntegratedFacetPublicationOp;const Id:TRuneIntegratedFacetPublicationId):string;
/// <summary>Encode detached complete facet page resolution for the exact delivered token.</summary>
function RuneIntegratedFacetResolveJson(const Token:TRuneIntegratedFacetToken;const Page:TRuneIntegratedFacetPage):string;
/// <summary>Encode acknowledgement of one exact observed facet terminal.</summary>
function RuneIntegratedFacetAckJson(const Terminal:TRuneIntegratedFacetTerminal):string;
/// <summary>Pure size of the same four serialized reservations and duplicated text charged by the native facet actor. No current-page authority.</summary>
procedure RuneIntegratedFacetReserveSize(const Receipt:TRuneIntegratedReceipt;const Page:TRuneIntegratedFacetPage;
 out TextUnits,JsonBytes:Int64);
/// <summary>Validate the exact facet receipt witness against the current complete adopted page and owner policy.</summary>
procedure ValidateRuneIntegratedFacetWitness(const Receipt:TRuneIntegratedReceipt;const Page:TRuneIntegratedFacetPage;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile);
/// <summary>Read the exact native detail registry state from strict named JSON.</summary>
function ReadRuneIntegratedDetailRegistry(const Json:string):TRuneIntegratedDetailRegistryRead;
/// <summary>Read the independently scoped child publication and its detached header and body.</summary>
function ReadRuneIntegratedDetailChild(const Json:string):TRuneIntegratedDetailChildRead;
/// <summary>Local one-shot provider gate. The actual current owner and native parent pair still require fresh readback.</summary>
function RuneIntegratedDetailMayReadProvider(const Token:TRuneIntegratedDetailLoadToken;
 const State:TRuneIntegratedDetailRegistryRead;const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;
 Registry:UInt64;const Relations:TRuneIntegratedDetailRelations;AlreadyRead,CloseRequested:Boolean):Boolean;
/// <summary>Cleanup only; an exact delivered terminal may never create/adopt a child or imply a business effect.</summary>
function RuneIntegratedDetailMayAcceptTerminal(const Terminal:TRuneIntegratedDetailTerminal;
 const Token:TRuneIntegratedDetailLoadToken;const KnownPublication:TRuneIntegratedDetailPublicationId;
 ResolveAttempted,AdoptAttempted,CollapseAttempted:Boolean):Boolean;
/// <summary>Check whether the exact observed child terminal has a positively acknowledged native readback.</summary>
function RuneIntegratedDetailTerminalAcknowledged(const State:TRuneIntegratedDetailRegistryRead;
 const Terminal:TRuneIntegratedDetailTerminal;AckAttempted:Boolean):Boolean;
/// <summary>Conservative callback-local monotonic age; the worker remains authoritative for its original mint deadline.</summary>
function RuneIntegratedDetailReadWithinAge(Observed,NowTick,TicksPerSecond:UInt64):Boolean;
/// <summary>Compare fresh complete owner content (not just a header stamp) after a read-only relation callback.</summary>
function RuneIntegratedDetailParentContentCurrent(const Retained,Fresh:TRuneHeaderSnapshot;
 const RetainedBody,FreshBody:TRuneIntegratedBodyValue;InlineB1:Boolean;
 const RetainedProfile,FreshProfile:TRuneIntegratedFilterProfile):Boolean;

/// <summary>Derive exact/absent/opaque from actual owner state; do not infer from captions.</summary>
function RuneIntegratedProjectFilter(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Column:TRuneTableKey):TRuneIntegratedFilterColumnProjection;
/// <summary>Validate only a proposed B1 action; the existing header controller still owns source admission and Apply.</summary>
procedure ValidateRuneIntegratedFilterAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile);
/// <summary>Pure typed candidate; never creates a receipt or dispatches a source action.</summary>
function TryRuneIntegratedFilterText(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Column:TRuneTableKey;OperatorKind:TRuneHeaderOperator;const Value:string;out Action:TRuneHeaderAction):Boolean;
/// <summary>Strict detached action wire for B1; separate from the existing chooser-only active transport.</summary>
function RuneIntegratedB1ActionJson(const Action:TRuneHeaderAction):string;
/// <summary>Decode a typed inline or facet filter action from strict named JSON; no native offer is created.</summary>
function ReadRuneIntegratedB1Action(const Json:string):TRuneHeaderAction;
/// <summary>Explicit B1 projection or exact original chooser JSON when the profile is disabled.</summary>
function RuneIntegratedB1HeaderJson(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile):string;
/// <summary>Decode the native-visible header catalogue and exact committed filter projections.</summary>
function ReadRuneIntegratedB1Header(const Json:string):TRuneIntegratedFilterHeaderProjection;
/// <summary>Compare the native projected filter header against the exact current owner state and declared profile.</summary>
function RuneIntegratedB1HeaderReadbackMatches(const ActualJson:string;const State:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile):Boolean;
/// <summary>Explicit B1 wire publication; the passive chooser entry points remain unchanged.</summary>
function RuneIntegratedB1InstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Encode the authoritative typed inline or facet header/body publication for an exact receipt.</summary>
function RuneIntegratedB1PublishJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Actual versioned detached B1 readback, not a prediction of Drawn or permission.</summary>
function RuneIntegratedB1MatchesPair(const Readback:TRuneIntegratedReadState;const Scope:TRuneIntegratedScope;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Body:TRuneIntegratedBodyValue):Boolean;
/// <summary>Fresh complete owner values must still equal the retained pair, independent of the header stamp alone.</summary>
function RuneIntegratedB1OwnerContentCurrent(const Retained,Fresh:TRuneHeaderSnapshot;
 const RetainedProfile,FreshProfile:TRuneIntegratedFilterProfile;
 const RetainedBody,FreshBody:TRuneIntegratedBodyValue):Boolean;
/// <summary>Exact pre-effect native transaction and complete current adopted pair, outside a callback.</summary>
function RuneIntegratedB1ExecutionMatches(const Readback:TRuneIntegratedReadState;
 const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Receipt:TRuneIntegratedReceipt;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):Boolean;
/// <summary>Validate changed exposed facets independently; count-only data refresh is not a filter change.</summary>
procedure ValidateRuneIntegratedB1HeaderTransition(const Before,After:TRuneHeaderSnapshot;
 const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile);
/// <summary>Known committed effect qualification only. No result permits a retry or source mutation.</summary>
procedure ValidateRuneIntegratedFilterCommit(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const PriorBody,ActualBody:TRuneIntegratedBodyStamp;const ActualValue:TRuneIntegratedBodyValue);
/// <summary>Pre-publication owner readback check. Never predicts a future body stamp.</summary>
procedure ValidateRuneIntegratedFilterCommitContent(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const ActualValue:TRuneIntegratedBodyValue);
/// <summary>Unchanged proves only an already-exact requested criterion and unchanged complete owner/body content.
/// The actual body publication still advances its independent CAS stamp; active Clear cannot qualify.</summary>
procedure ValidateRuneIntegratedFilterUnchanged(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const PriorBody,ActualBody:TRuneIntegratedBodyStamp;const PriorValue,ActualValue:TRuneIntegratedBodyValue);
/// <summary>Validate that an unchanged filter outcome has the same canonical owner criterion and detached body content.</summary>
procedure ValidateRuneIntegratedFilterUnchangedContent(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const PriorValue,ActualValue:TRuneIntegratedBodyValue);

implementation
const MaxWire=16*1024*1024;
procedure Bad(const MessageText:string);
begin raise ERuneProtocolError.Create('Integrated owner grid: '+MessageText) end;
function Bound(const S:string):string;
begin if (Length(S)>MaxWire) or (Length(WireEncode(S))>MaxWire) then Bad('wire bound');Result:=S end;
function Q(const S:string):string;begin Result:=RuneBindingQuote(S) end;
function U(N:UInt64):string;begin Result:=string(UIntToStr(N)) end;
function B(Value:Boolean):string;begin if Value then Result:='true' else Result:='false' end;
function W(Value:Single):string;
var F:TFormatSettings;
begin
  if IsNan(Value) or IsInfinite(Value) or (Value<28) or (Value>4096) then Bad('width');
{$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF}
  F.DecimalSeparator:='.';F.ThousandSeparator:=#0;
  Result:=string(FloatToStrF(Value,ffGeneral,9,0,F))
end;
function RootJson(const Root:string):string;
begin
  if (Root='') or (Length(Root)>256) or (Length(WireEncode(Root))>256) then Bad('standalone root');
  Result:='{"root":'+Q(Root)+',"path":[]}'
end;
function HeaderStampJson(const Stamp:TRuneHeaderStamp):string;
begin
  if not Stamp.Valid then Bad('header stamp');
  Result:='{"source":'+U(Stamp.Source)+',"columns":'+U(Stamp.Columns)+',"filters":'+U(Stamp.Filters)+
    ',"order":'+U(Stamp.Order)+',"choices":'+U(Stamp.Choices)+'}'
end;
class function TRuneIntegratedBodyStamp.FromCell(const Stamp:TRuneTableCellStamp):TRuneIntegratedBodyStamp;
begin Result.Version:=Stamp.Version;Result.DataEpoch:=Stamp.DataEpoch;Result.SourceEpoch:=Stamp.SourceEpoch end;
function TRuneIntegratedBodyStamp.Valid:Boolean;
begin Result:=Version.Valid and (DataEpoch<>0) and (SourceEpoch<>0) end;
function TRuneIntegratedBodyStamp.Matches(const Other:TRuneIntegratedBodyStamp):Boolean;
begin Result:=Version.Matches(Other.Version) and (DataEpoch=Other.DataEpoch) and (SourceEpoch=Other.SourceEpoch) end;
function TRuneIntegratedBodyStamp.SuccessorOf(const Previous:TRuneIntegratedBodyStamp):Boolean;
begin Result:=Valid and Previous.Valid and (Version.Generation=Previous.Version.Generation) and
  (SourceEpoch=Previous.SourceEpoch) and (Previous.Version.Revision<High(UInt64)) and (Previous.DataEpoch<High(UInt64)) and
  (Version.Revision=Previous.Version.Revision+1) and (DataEpoch=Previous.DataEpoch+1) end;
function TRuneIntegratedBodyStamp.ToJson:string;
begin
  if not Valid then Bad('body stamp');
  Result:='{"version":{"generation":'+U(Version.Generation)+',"revision":'+U(Version.Revision)+
    '},"data_epoch":'+U(DataEpoch)+',"source_epoch":'+U(SourceEpoch)+'}'
end;
function TRuneIntegratedPairStamp.Valid:Boolean;begin Result:=Header.Valid and Body.Valid end;
function TRuneIntegratedPairStamp.Matches(const Other:TRuneIntegratedPairStamp):Boolean;
begin Result:=Header.Matches(Other.Header) and Body.Matches(Other.Body) end;
function TRuneIntegratedPairStamp.ToJson:string;
begin Result:='{"header":'+HeaderStampJson(Header)+',"body":'+Body.ToJson+'}' end;
function TRuneIntegratedScope.Valid:Boolean;
begin Result:=(Root<>'') and (Lease<>0) and (OwnerIncarnation<>0) and (Attachment<>0) and (DocumentGeneration<>0) end;
function TRuneIntegratedScope.Matches(const Other:TRuneIntegratedScope):Boolean;
begin Result:=(Root=Other.Root) and (Lease=Other.Lease) and (OwnerIncarnation=Other.OwnerIncarnation) and
  (Attachment=Other.Attachment) and (DocumentGeneration=Other.DocumentGeneration) end;
function TRuneIntegratedScope.ToJson:string;
begin
 if not Valid then Bad('native scope');
 Result:='{"instance":'+RootJson(Root)+',"lease":'+U(Lease)+',"owner_incarnation":'+U(OwnerIncarnation)+
   ',"attachment":'+U(Attachment)+',"document_generation":'+U(DocumentGeneration)+'}'
end;
function SortJson(const Terms:TRuneHeaderSortTerms):string;
var J:TRuneJsonBuilder;I:Integer;
begin
 if Length(Terms)>RuneHeaderMaxColumns then Bad('sort bound');J:=TRuneJsonBuilder.Create;
 try J.Append('[');for I:=0 to High(Terms) do begin if I>0 then J.Append(',');if not Terms[I].Column.Valid then Bad('sort key');
 J.Append('{"key":'+Q(Terms[I].Column.Wire)+',"descending":'+B(Terms[I].Descending)+'}') end;J.Append(']');Result:=J.Value finally J.Free end
end;
function RuneIntegratedActionJson(const Action:TRuneHeaderAction):string;
begin
 if (Action.Criterion.OperatorKind=rhoFacetSet) or not Action.Criterion.Facet.EmptyPayload then Bad('facet payload is not a chooser action');
 case Action.Kind of
 rhaSetColumnVisible:begin if not Action.Column.Valid then Bad('column key');Result:='{"kind":"set_column_visible","column":'+Q(Action.Column.Wire)+',"visible":'+B(Action.Flag)+'}' end;
 rhaSetEligibleVisibility:Result:='{"kind":"set_eligible_visibility","visible":'+B(Action.Flag)+'}';
 rhaApplyPreset:begin if not Action.Key.Valid then Bad('preset key');Result:='{"kind":"apply_preset","preset":'+Q(Action.Key.Wire)+'}' end;
 rhaSetSort:Result:='{"kind":"set_sort","sort":'+SortJson(Action.Sort)+'}';
 else Bad('operation not admitted in standalone chooser');Result:='';end
end;
procedure ValidateRuneIntegratedAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot);
var I,N:Integer;C:TRuneHeaderColumn;Changed:Boolean;
begin
  if not (Action.Kind in [rhaSetColumnVisible,rhaSetEligibleVisibility,rhaApplyPreset,rhaSetSort]) then Bad('chooser action');
  Action.ValidateFor(State,Default(TRuneHeaderOptionPage));
  case Action.Kind of
  rhaSetColumnVisible:begin I:=State.ColumnIndex(Action.Column);if I<0 then Bad('unknown column');C:=State.Columns[I];
    if not C.Eligible or C.Mandatory or not (rhcVisibility in C.Capabilities) or (C.Visible=Action.Flag) then Bad('no mutable transition') end;
  rhaSetEligibleVisibility:begin Changed:=False;N:=0;
    for C in State.Columns do if C.Eligible and not C.Mandatory and (rhcVisibility in C.Capabilities) then begin
      Changed:=Changed or (C.Visible<>Action.Flag);if Action.Flag then Inc(N)
    end else if C.Visible then Inc(N);
    if not Changed or (N>RuneHeaderMaxVisible) or ((N=0) and not State.AllowZeroVisible) then Bad('no permitted bulk transition') end;
  rhaSetSort:if SortJson(Action.Sort)=SortJson(State.Sort) then Bad('unchanged sort offer');
  end
end;
function FacetFingerprintValid(const Value:string):Boolean;
var I:Integer;C:WideChar;
begin
 Result:=False;if Length(Value)<>64 then Exit;
 for I:=1 to Length(Value) do begin C:=Value[I];if not (((C>='0') and (C<='9')) or ((C>='a') and (C<='f'))) then Exit end;
 Result:=True
end;
function FacetBound(const S:string;Limit:Integer):string;
begin if Length(WireEncode(S))>Limit then Bad('facet encoded bound');Result:=Bound(S) end;
function FacetKeyCompare(const A,B:TRuneTableKey):Integer;
var X,Y:UTF8String;I,N:Integer;
begin
 X:=WireEncode(A.Wire);Y:=WireEncode(B.Wire);N:=Length(X);if Length(Y)<N then N:=Length(Y);
 for I:=1 to N do begin if Ord(X[I])<Ord(Y[I]) then Exit(-1);if Ord(X[I])>Ord(Y[I]) then Exit(1) end;
 if Length(X)<Length(Y) then Exit(-1);if Length(X)>Length(Y) then Exit(1);Result:=0
end;
function TRuneIntegratedFacetToken.Valid:Boolean;
begin Result:=Scope.Valid and Pair.Valid and (Scope.OwnerIncarnation=Pair.Body.SourceEpoch) and Column.Valid and GroupingId.Valid and
 (CatalogRevision<>0) and (Nonce<>0) and FacetFingerprintValid(CatalogFingerprint) end;
function TRuneIntegratedFacetToken.EmptyPayload:Boolean;
begin Result:=(Scope.Root='') and (Scope.Lease=0) and (Scope.OwnerIncarnation=0) and (Scope.Attachment=0) and (Scope.DocumentGeneration=0) and
 (Pair.Header.Source=0) and (Pair.Header.Columns=0) and (Pair.Header.Filters=0) and (Pair.Header.Order=0) and (Pair.Header.Choices=0) and
 (Pair.Body.Version.Generation=0) and (Pair.Body.Version.Revision=0) and (Pair.Body.DataEpoch=0) and (Pair.Body.SourceEpoch=0) and
 not Column.Valid and not GroupingId.Valid and (CatalogRevision=0) and (Nonce=0) and (CatalogFingerprint='') end;
function TRuneIntegratedFacetToken.Matches(const Other:TRuneIntegratedFacetToken):Boolean;
begin Result:=Valid and Other.Valid and Scope.Matches(Other.Scope) and Pair.Matches(Other.Pair) and Column.Matches(Other.Column) and GroupingId.Matches(Other.GroupingId) and
 (CatalogRevision=Other.CatalogRevision) and (Nonce=Other.Nonce) and (CatalogFingerprint=Other.CatalogFingerprint) end;
function TRuneIntegratedFacetToken.ToJson:string;
begin if not Valid then Bad('facet token');Result:=FacetBound('{"scope":'+Scope.ToJson+',"pair":'+Pair.ToJson+',"column":'+Q(Column.Wire)+
 ',"grouping_id":'+Q(GroupingId.Wire)+',"catalog_revision":'+U(CatalogRevision)+',"catalog_fingerprint":'+Q(CatalogFingerprint)+',"nonce":'+U(Nonce)+'}',65536) end;
function TRuneIntegratedFacetPublicationId.Valid:Boolean;
begin Result:=(Serial<>0) and Token.Valid end;
function TRuneIntegratedFacetPublicationId.Matches(const Other:TRuneIntegratedFacetPublicationId):Boolean;
begin Result:=Valid and Other.Valid and (Serial=Other.Serial) and Token.Matches(Other.Token) end;
function TRuneIntegratedFacetPublicationId.ToJson:string;
begin if not Valid then Bad('facet publication');Result:=FacetBound('{"token":'+Token.ToJson+',"serial":'+U(Serial)+'}',65536) end;
function TRuneIntegratedFacetTerminal.Valid:Boolean;
begin
 Result:=False;if not Token.Valid then Exit;
 case Kind of
 riftermResolved,riftermDiscarded:Result:=HasPublication and Publication.Valid and Publication.Token.Matches(Token);
 riftermCancelled,riftermRejected:Result:=not HasPublication and (Publication.Serial=0) and Publication.Token.EmptyPayload
 end
end;
function TRuneIntegratedFacetTerminal.Matches(const Other:TRuneIntegratedFacetTerminal):Boolean;
begin Result:=Valid and Other.Valid and Token.Matches(Other.Token) and (Kind=Other.Kind) and (HasPublication=Other.HasPublication) and
 ((not HasPublication) or Publication.Matches(Other.Publication)) end;
function TRuneIntegratedFacetTerminal.ToJson:string;
var K,P:string;
begin
 if not Valid then Bad('facet terminal');case Kind of riftermResolved:K:='resolved';riftermCancelled:K:='cancelled';riftermRejected:K:='rejected';riftermDiscarded:K:='discarded';else Bad('facet terminal kind');K:='' end;
 if HasPublication then P:=Publication.ToJson else P:='null';Result:=FacetBound('{"token":'+Token.ToJson+',"kind":'+Q(K)+',"publication":'+P+'}',65536)
end;
function TRuneIntegratedFacetRegistryRead.MatchesPending(const Token:TRuneIntegratedFacetToken):Boolean;
begin Result:=(PendingPhase<>rifppNone) and Pending.Matches(Token) and Scope.Matches(Token.Scope) and Pair.Matches(Token.Pair) end;
function TRuneIntegratedFacetRegistryRead.MatchesReadyPage(const Id:TRuneIntegratedFacetPublicationId):Boolean;
begin Result:=(PendingPhase=rifppNone) and (PublicationPhase=rifpubAdopted) and not HasTerminal and HasLastAck and
 (LastAck.Kind=riftermResolved) and LastAck.HasPublication and LastAck.Publication.Matches(Id) and Publication.Matches(Id) and
 Scope.Matches(Id.Token.Scope) and Pair.Matches(Id.Token.Pair) end;
function TRuneIntegratedFacetWitness.EmptyPayload:Boolean;
begin Result:=not Present and (DraftRevision=0) and (Intent=rifiNone) and (Length(TouchedKeys)=0) and (Publication.Serial=0) and Publication.Token.EmptyPayload end;
function TRuneIntegratedFacetWitness.Valid:Boolean;
var I:Integer;
begin
 Result:=False;if not Present or not Publication.Valid or (DraftRevision=0) or not (Intent in [rifiSelection,rifiMatchNone,rifiClear]) or
 (Length(TouchedKeys)>RuneHeaderMaxFacetRules) or ((Intent<>rifiSelection) and (Length(TouchedKeys)<>0)) then Exit;
 for I:=0 to High(TouchedKeys) do begin if not TouchedKeys[I].Valid then Exit;if (I>0) and (FacetKeyCompare(TouchedKeys[I-1],TouchedKeys[I])>=0) then Exit end;Result:=True
end;
function TRuneIntegratedFacetWitness.Matches(const Other:TRuneIntegratedFacetWitness):Boolean;
var I:Integer;
begin
 if not Present or not Other.Present then Exit(EmptyPayload and Other.EmptyPayload);
 Result:=Valid and Other.Valid and Publication.Matches(Other.Publication) and (DraftRevision=Other.DraftRevision) and (Intent=Other.Intent) and (Length(TouchedKeys)=Length(Other.TouchedKeys));
 if Result then for I:=0 to High(TouchedKeys) do if not TouchedKeys[I].Matches(Other.TouchedKeys[I]) then Exit(False)
end;
function TRuneIntegratedFacetWitness.ToJson:string;
var K:string;J:TRuneJsonBuilder;I:Integer;
begin
 if not Valid then Bad('facet witness');case Intent of rifiSelection:K:='selection';rifiMatchNone:K:='match_none';rifiClear:K:='clear';else Bad('facet intent');K:='' end;
 J:=TRuneJsonBuilder.Create;try J.Append('{"publication":'+Publication.ToJson+',"draft_revision":'+U(DraftRevision)+',"intent":'+Q(K)+',"touched_keys":[');
  for I:=0 to High(TouchedKeys) do begin if I>0 then J.Append(',');J.Append(Q(TouchedKeys[I].Wire)) end;J.Append(']}');Result:=FacetBound(J.Value,4194304)
 finally J.Free end
end;
function TRuneIntegratedReceipt.Valid:Boolean;
begin
 Result:=False;if (Serial=0) or not Scope.Valid or not Expected.Valid or (Scope.OwnerIncarnation<>Expected.Body.SourceEpoch) then Exit;
 if not FacetWitness.Present then Exit(FacetWitness.EmptyPayload and (Action.Criterion.OperatorKind<>rhoFacetSet) and Action.Criterion.Facet.EmptyPayload);
 if not FacetWitness.Valid or not FacetWitness.Publication.Token.Scope.Matches(Scope) or not FacetWitness.Publication.Token.Pair.Matches(Expected) or
  not FacetWitness.Publication.Token.Column.Matches(Action.Column) then Exit;
 case Action.Kind of
  rhaApplyFilter:Result:=(Action.Criterion.OperatorKind=rhoFacetSet) and Action.Criterion.Facet.Present and
   Action.Criterion.Facet.GroupingId.Matches(FacetWitness.Publication.Token.GroupingId) and
   (((FacetWitness.Intent=rifiMatchNone) and (Action.Criterion.Facet.Mode=rhfmMatchNone)) or ((FacetWitness.Intent=rifiSelection) and (Action.Criterion.Facet.Mode in [rhfmInclude,rhfmExclude])));
  rhaClearFilter:Result:=(FacetWitness.Intent=rifiClear) and Action.Criterion.Facet.EmptyPayload
 end
end;
function TRuneIntegratedReceipt.Matches(const Other:TRuneIntegratedReceipt):Boolean;
begin Result:=Valid and Other.Valid and (Serial=Other.Serial) and Scope.Matches(Other.Scope) and Expected.Matches(Other.Expected) and
  (RuneIntegratedB1ActionJson(Action)=RuneIntegratedB1ActionJson(Other.Action)) and FacetWitness.Matches(Other.FacetWitness) end;
function TRuneIntegratedReceipt.ToJson:string;
begin if not Valid then Bad('receipt');Result:='{"serial":'+U(Serial)+',"scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+
  ',"action":'+RuneIntegratedB1ActionJson(Action);if FacetWitness.Present then Result:=FacetBound(Result+',"facet_witness":'+FacetWitness.ToJson+'}',4194304) else Result:=Result+'}' end;
function TRuneIntegratedTransaction.MatchesReceipt(const Value:TRuneIntegratedReceipt):Boolean;
begin Result:=(Phase<>ritNone) and Receipt.Matches(Value) end;
function TRuneIntegratedPublicationId.Valid:Boolean;
begin Result:=(Serial<>0) and Scope.Valid and PriorBody.Valid and Actual.Valid and
  (Actual.Body.SourceEpoch=Scope.OwnerIncarnation) and Actual.Body.SuccessorOf(PriorBody) and
  (((Kind=ripInstall) and not PriorHasHeader) or ((Kind=ripRefresh) and PriorHasHeader and PriorHeader.Valid and
    (Actual.Header.Source=PriorHeader.Source) and (Actual.Header.Columns>=PriorHeader.Columns) and
    (Actual.Header.Filters>=PriorHeader.Filters) and (Actual.Header.Order>=PriorHeader.Order) and (Actual.Header.Choices>=PriorHeader.Choices))) end;
function TRuneIntegratedPublicationId.Matches(const Other:TRuneIntegratedPublicationId):Boolean;
begin Result:=Valid and Other.Valid and (Serial=Other.Serial) and (Kind=Other.Kind) and Scope.Matches(Other.Scope) and
  (PriorHasHeader=Other.PriorHasHeader) and ((not PriorHasHeader) or PriorHeader.Matches(Other.PriorHeader)) and PriorBody.Matches(Other.PriorBody) and Actual.Matches(Other.Actual) end;
function TRuneIntegratedPublicationId.ToJson:string;
var K,H:string;
begin if not Valid then Bad('publication identity');if Kind=ripInstall then begin K:='install';H:='null' end else begin K:='refresh';H:=HeaderStampJson(PriorHeader) end;
 Result:='{"serial":'+U(Serial)+',"kind":'+Q(K)+',"scope":'+Scope.ToJson+',"prior":{"body":'+PriorBody.ToJson+',"header":'+H+'},"actual":'+Actual.ToJson+'}' end;
function TRuneIntegratedBodyValue.Clone:TRuneIntegratedBodyValue;
begin Result:=Self;Result.Data:=Data.Clone end;
procedure TRuneIntegratedBodyValue.ValidateFor(const Header:TRuneHeaderSnapshot);
var I,K:Integer;C:TRuneTableColumn;D:TRuneTableCellDecoration;SortExpected:Boolean;Dummy:string;
begin
 Header.Validate;if Header.SourceTotal>4096 then Bad('source result bound');
 if (Data.Selection.Kind<>rtsClear) or Data.Selection.Key.Valid then Bad('body selection unavailable');
 if Length(Data.Columns)<>Length(Header.VisibleOrder) then Bad('visible body schema');
 if Length(Data.Columns)=0 then begin if Length(Data.Rows)<>0 then Bad('hidden body must be 0x0') end
 else if UInt64(Length(Data.Rows))<>Header.SourceTotal then Bad('body/source row count');
 for I:=0 to High(Data.Columns) do begin C:=Data.Columns[I];K:=Header.ColumnIndex(Header.VisibleOrder[I]);
  if (K<0) or not C.Key.Matches(Header.VisibleOrder[I]) or C.Editable or (C.Caption<>Header.Columns[K].Caption) or
    (C.Width<>Header.Columns[K].EffectiveWidth) then Bad('body/header column mismatch') end;
 SortExpected:=(Length(Header.Sort)>0) and (Data.ColumnIndex(Header.Sort[0].Column)>=0);
 if Data.Sort.Present<>SortExpected then Bad('legacy sort indicator');
 if SortExpected and (not Data.Sort.Key.Matches(Header.Sort[0].Column) or (Data.Sort.Descending<>Header.Sort[0].Descending)) then Bad('legacy sort term');
 if not SortExpected and (Data.Sort.Key.Valid or Data.Sort.Descending) then Bad('empty legacy sort');
 if Length(Presentation.HeaderFilters)<>0 then Bad('old header companion presentation unavailable');
 for D in Presentation.Cells do if D.IconAction or D.BandAction then Bad('body actions unavailable');
 Presentation.ValidateFor(Data,False);Dummy:=RuneTableCellDataJson(Data,Default(TRuneTableKey),Default(TRuneTableKey),False);
 if Dummy='' then Bad('invalid body')
end;
// Native retains artwork in key order and row/cell decorations in body order.
// Authored Pascal arrays may arrive in a different order. Match exact keys and
// re-encode the same typed content in the readback order, not raw JSON spelling
// or a lossy picture/hash. Dictionaries avoid a quadratic per-cell scan.
function SamePresentation(const A,B:TRuneTableCellPresentation):Boolean;
var AA,BA,RA:TRuneTableCellAssets;AH,BH,RH:TRuneTableCellRowHeights;
 AC,BC,RC:TRuneTableCellDecorations;Map:TDictionary<string,Integer>;I,J:Integer;K:string;Reordered:TRuneTableCellPresentation;
 function CellKey(const C:TRuneTableCellDecoration):string;
 begin Result:=C.RowKey.Wire+#0+C.ColumnKey.Wire end;
begin
 Result:=False;if A.Present<>B.Present then Exit;
 if not A.Present then Exit(True);
 if (Length(A.HeaderFilters)<>0) or (Length(B.HeaderFilters)<>0) then Exit;
 AA:=A.Assets;BA:=B.Assets;AH:=A.RowHeights;BH:=B.RowHeights;AC:=A.Cells;BC:=B.Cells;
 if (Length(AA)<>Length(BA)) or (Length(AH)<>Length(BH)) or (Length(AC)<>Length(BC)) then Exit;
 SetLength(RA,Length(AA));SetLength(RH,Length(AH));SetLength(RC,Length(AC));Map:=TDictionary<string,Integer>.Create;
 try
  for I:=0 to High(AA) do begin K:=AA[I].Key.Wire;if Map.ContainsKey(K) then Exit;Map.Add(K,I) end;
  for I:=0 to High(BA) do begin K:=BA[I].Key.Wire;if not Map.TryGetValue(K,J) then Exit;RA[I]:=AA[J];Map.Remove(K) end;
  if Map.Count<>0 then Exit;
  for I:=0 to High(AH) do begin K:=AH[I].RowKey.Wire;if Map.ContainsKey(K) then Exit;Map.Add(K,I) end;
  for I:=0 to High(BH) do begin K:=BH[I].RowKey.Wire;if not Map.TryGetValue(K,J) then Exit;RH[I]:=AH[J];Map.Remove(K) end;
  if Map.Count<>0 then Exit;
  for I:=0 to High(AC) do begin K:=CellKey(AC[I]);if Map.ContainsKey(K) then Exit;Map.Add(K,I) end;
  for I:=0 to High(BC) do begin K:=CellKey(BC[I]);if not Map.TryGetValue(K,J) then Exit;RC[I]:=AC[J];Map.Remove(K) end;
  if Map.Count<>0 then Exit;
  Reordered:=TRuneTableCellPresentation.Make(RA,RH,RC);Result:=Reordered.ToJson=B.ToJson
 finally Map.Free end
end;
function TRuneIntegratedBodyValue.SameContent(const Other:TRuneIntegratedBodyValue):Boolean;
begin
 Result:=(Data.Selection.Kind=rtsClear) and not Data.Selection.Key.Valid and (Other.Data.Selection.Kind=rtsClear) and not Other.Data.Selection.Key.Valid and
 (RuneTableCellDataJson(Data,Default(TRuneTableKey),Default(TRuneTableKey),False)=
  RuneTableCellDataJson(Other.Data,Default(TRuneTableKey),Default(TRuneTableKey),False)) and SamePresentation(Presentation,Other.Presentation)
end;
function TRuneIntegratedBodyValue.ReplaceJson(const Old:TRuneIntegratedBodyStamp):string;
begin if not Old.Valid then Bad('old body stamp');Result:=RuneTableCellReplacePresentedCapabilitiesJson(Old.Version,Old.SourceEpoch,Data,
 TRuneTableActiveCell.None,Presentation,Default(TRuneTableCellCapabilities)) end;
function B1ColumnJson(const Col:TRuneIntegratedFilterColumnProjection;const Key:TRuneTableKey;Active:Boolean;const Summary:string):string;forward;
procedure ValidateExactFacetCount(const Projection:TRuneIntegratedFilterColumnProjection;LogicalCount:UInt64);
begin
 if (Projection.Kind=rifckExact) and (Projection.Criterion.OperatorKind=rhoFacetSet) and
  (Projection.Criterion.Facet.Mode=rhfmMatchNone) and (LogicalCount<>0) then Bad('facet match-none logical result')
end;
procedure ValidateB1ProjectionText(const State:TRuneHeaderSnapshot;const InlineColumns:TRuneIntegratedFilterColumns);
var I:Integer;Units:Int64;Operands:Integer;
begin
 if Length(InlineColumns)<>Length(State.Columns) then Bad('B1 projection count');
 Units:=Length(State.OpaqueOwnerSummary);Operands:=0;
 for I:=0 to High(State.Presets) do Inc(Units,Length(State.Presets[I].Caption));
 for I:=0 to High(InlineColumns) do begin
  ValidateExactFacetCount(InlineColumns[I],State.SourceTotal);
  Inc(Units,Length(State.Columns[I].Caption));Inc(Units,Length(State.Columns[I].FilterSummary));
  Inc(Units,Length(InlineColumns[I].Profile.DatePicker.LocaleTag));Inc(Units,Length(InlineColumns[I].Profile.DatePicker.MinISO));
  Inc(Units,Length(InlineColumns[I].Profile.DatePicker.MaxISO));Inc(Units,Length(InlineColumns[I].Profile.DatePicker.TodayISO));
   Inc(Units,Length(InlineColumns[I].Profile.DistinctValues.GroupingId.Wire));Inc(Units,Length(InlineColumns[I].Profile.DistinctValues.CatalogFingerprint));
   if InlineColumns[I].Criterion.OperandCount>RuneHeaderMaxSelection-Operands then Bad('facet/header aggregate operand bound');
   Inc(Operands,InlineColumns[I].Criterion.OperandCount);Inc(Units,InlineColumns[I].Criterion.OperandTextUnits)
 end;
 if Units>RuneHeaderMaxTextUnits then Bad('B1 aggregate text bound')
end;
function BuildIntegratedHeaderJson(const State:TRuneHeaderSnapshot;const InlineColumns:TRuneIntegratedFilterColumns;InlineB1:Boolean):string;
var J:TRuneJsonBuilder;I:Integer;C:TRuneHeaderColumn;P:TRuneHeaderPreset;
begin
 State.Validate;if State.SourceTotal>4096 then Bad('source result bound');
 if InlineB1 then ValidateB1ProjectionText(State,InlineColumns);
 J:=TRuneJsonBuilder.Create;
 try
 J.Append('{"stamp":'+HeaderStampJson(State.Stamp)+',"columns":[');
 for I:=0 to High(State.Columns) do begin if I>0 then J.Append(',');C:=State.Columns[I];
 J.Append('{"key":'+Q(C.Key.Wire)+',"caption":'+Q(C.Caption)+',"visible":'+B(C.Visible)+',"mandatory":'+B(C.Mandatory)+
  ',"eligible":'+B(C.Eligible)+',"visibility":'+B(rhcVisibility in C.Capabilities)+',"move":false,"sort":'+B(rhcSort in C.Capabilities)+
  ',"filter_active":'+B(C.FilterActive)+',"filter_summary":'+Q(C.FilterSummary)+',"width_dip":'+W(C.EffectiveWidth));
 if InlineB1 then J.Append(',"inline_filter":'+B1ColumnJson(InlineColumns[I],C.Key,C.FilterActive,C.FilterSummary));J.Append('}') end;
 J.Append('],"visible_order":[');for I:=0 to High(State.VisibleOrder) do begin if I>0 then J.Append(',');J.Append(Q(State.VisibleOrder[I].Wire)) end;
 J.Append('],"sort":'+SortJson(State.Sort)+',"presets":[');
 for I:=0 to High(State.Presets) do begin if I>0 then J.Append(',');P:=State.Presets[I];J.Append('{"key":'+Q(P.Key.Wire)+',"caption":'+Q(P.Caption)+',"enabled":'+B(P.Enabled)+'}') end;
 J.Append('],"source_total":'+U(State.SourceTotal)+',"allow_zero_visible":'+B(State.AllowZeroVisible)+',"allow_multi_sort":'+B(State.AllowMultiSort)+
  ',"owner_summary":'+Q(State.OpaqueOwnerSummary));if InlineB1 then J.Append(',"inline_filter_profile":"b1"');
  J.Append('}');Result:=Bound(J.Value)
 finally J.Free end
end;
function RuneIntegratedHeaderJson(const State:TRuneHeaderSnapshot):string;
begin Result:=BuildIntegratedHeaderJson(State,nil,False) end;
function TRuneIntegratedReadState.MatchesPair(const ExpectedScope:TRuneIntegratedScope;
  const Header:TRuneHeaderSnapshot;const ExpectedBody:TRuneIntegratedBodyValue):Boolean;
begin
 ExpectedBody.ValidateFor(Header);
 Result:=HasPair and not SourceUncertain and not Retired and Scope.Matches(ExpectedScope) and Actual.Header.Matches(Header.Stamp) and
 Actual.Body.Matches(BodyStamp) and (ProjectedHeader=RuneIntegratedHeaderJson(Header)) and Body.SameContent(ExpectedBody)
end;
function RuneIntegratedMayAcceptRegistrationAbsence(HavePair,PublicationIssued,InstallAttempted,AbortAfterExactEmptyRead:Boolean):Boolean;
begin Result:=not HavePair and not PublicationIssued and (not InstallAttempted or AbortAfterExactEmptyRead) end;
function RuneIntegratedRecordStatusAttempt(TransportCurrent,NativeCallbackActive:Boolean;Operation:TRuneIntegratedStatusAttempt;
 var InstallAttempted,AbortAttempted:Boolean):Boolean;
begin
 Result:=TransportCurrent and not NativeCallbackActive;if not Result then Exit;
 case Operation of risaInstall:InstallAttempted:=True;risaAbort:AbortAttempted:=True end
end;
function RuneIntegratedMayLearnInstallPublication(InstallAttempted:Boolean;const Scope:TRuneIntegratedScope;
 const Prior:TRuneIntegratedBodyStamp;const Actual:TRuneIntegratedPairStamp;const Identity:TRuneIntegratedPublicationId):Boolean;
begin Result:=InstallAttempted and Identity.Valid and (Identity.Kind=ripInstall) and Identity.Scope.Matches(Scope) and
 Identity.PriorBody.Matches(Prior) and Identity.Actual.Matches(Actual) end;
function RuneIntegratedGetJson(const Root:string):string;
begin Result:='{"op":"get","instance":'+RootJson(Root)+'}' end;
function RuneIntegratedRegisterJson(const Root:string;const Expected:TRuneIntegratedBodyStamp):string;
begin Result:='{"op":"register_at","instance":'+RootJson(Root)+',"expected_body":'+Expected.ToJson+'}' end;
function RuneIntegratedAbortRegistrationJson(const Scope:TRuneIntegratedScope):string;
begin Result:='{"op":"abort_registration","scope":'+Scope.ToJson+'}' end;
function RuneIntegratedInstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
  const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
begin Body.ValidateFor(Header);if Scope.OwnerIncarnation<>Expected.SourceEpoch then Bad('body source incarnation');
 Result:=Bound('{"op":"install_at","scope":'+Scope.ToJson+',"expected_body":'+Expected.ToJson+',"header":'+RuneIntegratedHeaderJson(Header)+',"body":'+Body.ReplaceJson(Expected)+'}') end;
function RuneIntegratedReceiptJson(Op:TRuneIntegratedReceiptOp;const Receipt:TRuneIntegratedReceipt):string;
const Names:array[TRuneIntegratedReceiptOp] of string=('get_transaction','claim','begin','decline','retire_transaction');
begin Result:=Bound('{"op":'+Q(Names[Op])+',"receipt":'+Receipt.ToJson+'}') end;
function RuneIntegratedPublicationJson(Op:TRuneIntegratedPublicationOp;const Id:TRuneIntegratedPublicationId):string;
const Names:array[TRuneIntegratedPublicationOp] of string=('get_publication','adopt_at','retire_publication');
begin Result:='{"op":'+Q(Names[Op])+',"publication":'+Id.ToJson+'}' end;
function EffectName(Value:TRuneHeaderEffect):string;
const Names:array[TRuneHeaderEffect]of string=('indeterminate','rejected','unchanged','committed');
begin Result:=Names[Value] end;
function ViewName(Value:TRuneHeaderViewResult):string;
const Names:array[TRuneHeaderViewResult]of string=('current','published','retired','cleanup_pending');
begin Result:=Names[Value] end;
function RuneIntegratedMarkEffectJson(const Receipt:TRuneIntegratedReceipt;Effect:TRuneHeaderEffect):string;
begin Result:='{"op":"mark_effect","receipt":'+Receipt.ToJson+',"effect":'+Q(EffectName(Effect))+'}' end;
function RuneIntegratedPublishJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
begin Body.ValidateFor(Header);Result:=Bound('{"op":"publish_pair","receipt":'+Receipt.ToJson+',"header":'+RuneIntegratedHeaderJson(Header)+
 ',"body":'+Body.ReplaceJson(Receipt.Expected.Body)+'}') end;
function RuneIntegratedAdoptedJson(const Receipt:TRuneIntegratedReceipt;const Actual:TRuneIntegratedPairStamp):string;
begin if not Actual.Body.SuccessorOf(Receipt.Expected.Body) then Bad('actual pair successor');
 Result:='{"op":"adopted","receipt":'+Receipt.ToJson+',"actual":'+Actual.ToJson+'}' end;
function RuneIntegratedFinishJson(const Receipt:TRuneIntegratedReceipt;Effect:TRuneHeaderEffect;View:TRuneHeaderViewResult):string;
begin Result:='{"op":"finish","receipt":'+Receipt.ToJson+',"effect":'+Q(EffectName(Effect))+',"view":'+Q(ViewName(View))+'}' end;
function RuneIntegratedRetireAtJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp):string;
begin Result:='{"op":"retire_at","scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+'}' end;
procedure Shape(N:TRuneJsonValue;Kind:TRuneJsonKind;Count:Integer=-1);
begin if (N=nil) or (N.Kind<>Kind) or ((Count>=0)and(N.Count<>Count)) then Bad('unexpected JSON shape') end;
function Field(N:TRuneJsonValue;const Name:string):TRuneJsonValue;
begin if N=nil then Bad('missing object');Result:=N.Field(Name);if Result=nil then Bad('missing field '+Name) end;
function Text(N:TRuneJsonValue;const Name:string):string;
var V:TRuneJsonValue;
begin V:=Field(N,Name);Shape(V,jkString);Result:=V.Text end;
function Flag(N:TRuneJsonValue;const Name:string):Boolean;
var V:TRuneJsonValue;
begin V:=Field(N,Name);Shape(V,jkBoolean);Result:=V.Text='true' end;
function ReadUInt(N:TRuneJsonValue;const Name:string;Nonzero:Boolean=True):UInt64;
var V:TRuneJsonValue;
begin V:=Field(N,Name);Shape(V,jkNumber);Result:=RuneBindingUInt(V);if Nonzero and (Result=0) then Bad('zero identity') end;
function Key(N:TRuneJsonValue;const Name:string):TRuneTableKey;
begin Result:=TRuneTableKey.FromWire(Text(N,Name)) end;
function Width(N:TRuneJsonValue;const Name:string):Single;
var V:TRuneJsonValue;D:Double;F:TFormatSettings;
begin V:=Field(N,Name);Shape(V,jkNumber);
{$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF}
 F.DecimalSeparator:='.';F.ThousandSeparator:=#0;
 if not TryStrToFloat({$IFDEF FPC}UTF8Encode(V.Text){$ELSE}V.Text{$ENDIF},D,F) or IsNan(D) or IsInfinite(D) or (D<28) or (D>4096) then Bad('invalid width');Result:=D
end;
function ReadHeaderStamp(N:TRuneJsonValue):TRuneHeaderStamp;
begin Shape(N,jkObject,5);Result.Source:=ReadUInt(N,'source');Result.Columns:=ReadUInt(N,'columns');Result.Filters:=ReadUInt(N,'filters');
 Result.Order:=ReadUInt(N,'order');Result.Choices:=ReadUInt(N,'choices') end;
function ReadBodyStamp(N:TRuneJsonValue):TRuneIntegratedBodyStamp;
var V:TRuneJsonValue;
begin Shape(N,jkObject,3);V:=Field(N,'version');Shape(V,jkObject,2);Result.Version.Generation:=ReadUInt(V,'generation');Result.Version.Revision:=ReadUInt(V,'revision');
 Result.DataEpoch:=ReadUInt(N,'data_epoch');Result.SourceEpoch:=ReadUInt(N,'source_epoch') end;
function ReadPair(N:TRuneJsonValue):TRuneIntegratedPairStamp;
begin Shape(N,jkObject,2);Result.Header:=ReadHeaderStamp(Field(N,'header'));Result.Body:=ReadBodyStamp(Field(N,'body')) end;
function ReadScope(N:TRuneJsonValue):TRuneIntegratedScope;
var V:TRuneJsonValue;
begin Shape(N,jkObject,5);V:=Field(N,'instance');Shape(V,jkObject,2);Shape(Field(V,'path'),jkArray,0);Result.Root:=Text(V,'root');
 if (Result.Root='')or(Length(Result.Root)>256)or(Length(WireEncode(Result.Root))>256) then Bad('standalone root');
 Result.Lease:=ReadUInt(N,'lease');Result.OwnerIncarnation:=ReadUInt(N,'owner_incarnation');Result.Attachment:=ReadUInt(N,'attachment');Result.DocumentGeneration:=ReadUInt(N,'document_generation') end;
function ReadKeys(N:TRuneJsonValue;MaxCount:Integer):TRuneHeaderKeys;
var I:Integer;V:TRuneJsonValue;
begin Result:=nil;Shape(N,jkArray);if N.Count>MaxCount then Bad('keys bound');SetLength(Result,N.Count);
 for I:=0 to N.Count-1 do begin V:=N.Child(I);Shape(V,jkString);Result[I]:=TRuneTableKey.FromWire(V.Text) end end;
function ReadSort(N:TRuneJsonValue):TRuneHeaderSortTerms;
var I:Integer;V:TRuneJsonValue;
begin Result:=nil;Shape(N,jkArray);if N.Count>RuneHeaderMaxColumns then Bad('sort bound');SetLength(Result,N.Count);
 for I:=0 to N.Count-1 do begin V:=N.Child(I);Shape(V,jkObject,2);Result[I]:=TRuneHeaderSortTerm.Make(Key(V,'key'),Flag(V,'descending')) end end;
function ReadB1ActionValue(N:TRuneJsonValue):TRuneHeaderAction;forward;
function ReadAction(N:TRuneJsonValue;InlineB1:Boolean=False):TRuneHeaderAction;
var K:string;
begin Result:=Default(TRuneHeaderAction);Shape(N,jkObject);K:=Text(N,'kind');
 if InlineB1 and ((K='apply_filter') or (K='clear_filter')) then Exit(ReadB1ActionValue(N));
 if K='set_column_visible' then begin Shape(N,jkObject,3);Result.Kind:=rhaSetColumnVisible;Result.Column:=Key(N,'column');Result.Flag:=Flag(N,'visible') end
 else if K='set_eligible_visibility' then begin Shape(N,jkObject,2);Result.Kind:=rhaSetEligibleVisibility;Result.Flag:=Flag(N,'visible') end
 else if K='apply_preset' then begin Shape(N,jkObject,2);Result.Kind:=rhaApplyPreset;Result.Key:=Key(N,'preset') end
 else if K='set_sort' then begin Shape(N,jkObject,2);Result.Kind:=rhaSetSort;Result.Sort:=ReadSort(Field(N,'sort')) end
 else Bad('unsupported chooser offer')
end;
function ReadRuneIntegratedFacetTokenValue(N:TRuneJsonValue):TRuneIntegratedFacetToken;
begin
 Result:=Default(TRuneIntegratedFacetToken);Shape(N,jkObject,7);Result.Scope:=ReadScope(Field(N,'scope'));Result.Pair:=ReadPair(Field(N,'pair'));
 Result.Column:=Key(N,'column');Result.GroupingId:=Key(N,'grouping_id');Result.CatalogRevision:=ReadUInt(N,'catalog_revision');Result.CatalogFingerprint:=Text(N,'catalog_fingerprint');Result.Nonce:=ReadUInt(N,'nonce');if not Result.Valid then Bad('facet token')
end;
function ReadRuneIntegratedFacetToken(const Json:string):TRuneIntegratedFacetToken;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(FacetBound(Json,65536));try Result:=ReadRuneIntegratedFacetTokenValue(D.Root) finally D.Free end end;
function ReadRuneIntegratedFacetPublicationValue(N:TRuneJsonValue):TRuneIntegratedFacetPublicationId;
begin Result:=Default(TRuneIntegratedFacetPublicationId);Shape(N,jkObject,2);Result.Token:=ReadRuneIntegratedFacetTokenValue(Field(N,'token'));Result.Serial:=ReadUInt(N,'serial');if not Result.Valid then Bad('facet publication') end;
function ReadRuneIntegratedFacetTerminalValue(N:TRuneJsonValue):TRuneIntegratedFacetTerminal;
var K:string;P:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedFacetTerminal);Shape(N,jkObject,3);Result.Token:=ReadRuneIntegratedFacetTokenValue(Field(N,'token'));K:=Text(N,'kind');
 if K='resolved' then Result.Kind:=riftermResolved else if K='cancelled' then Result.Kind:=riftermCancelled else if K='rejected' then Result.Kind:=riftermRejected else if K='discarded' then Result.Kind:=riftermDiscarded else Bad('facet terminal kind');
 P:=Field(N,'publication');Result.HasPublication:=P.Kind<>jkNull;if Result.HasPublication then Result.Publication:=ReadRuneIntegratedFacetPublicationValue(P);if not Result.Valid then Bad('facet terminal')
end;
function ReadRuneIntegratedFacetTerminal(const Json:string):TRuneIntegratedFacetTerminal;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(FacetBound(Json,65536));try Result:=ReadRuneIntegratedFacetTerminalValue(D.Root) finally D.Free end end;
function ReadRuneIntegratedFacetWitnessValue(N:TRuneJsonValue):TRuneIntegratedFacetWitness;
var A,V:TRuneJsonValue;K:string;I:Integer;
begin
 Result:=Default(TRuneIntegratedFacetWitness);Shape(N,jkObject,4);Result.Present:=True;Result.Publication:=ReadRuneIntegratedFacetPublicationValue(Field(N,'publication'));Result.DraftRevision:=ReadUInt(N,'draft_revision');K:=Text(N,'intent');
 if K='selection' then Result.Intent:=rifiSelection else if K='match_none' then Result.Intent:=rifiMatchNone else if K='clear' then Result.Intent:=rifiClear else Bad('facet intent');
 A:=Field(N,'touched_keys');Shape(A,jkArray);if A.Count>RuneHeaderMaxFacetRules then Bad('facet touched bound');SetLength(Result.TouchedKeys,A.Count);
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkString);Result.TouchedKeys[I]:=TRuneTableKey.FromWire(V.Text) end;if not Result.Valid then Bad('facet witness')
end;
function ReadReceipt(N:TRuneJsonValue;InlineB1:Boolean=False):TRuneIntegratedReceipt;
var W:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedReceipt);Shape(N,jkObject);W:=N.Field('facet_witness');if W<>nil then begin if not InlineB1 then Bad('facet receipt opt-in');Shape(N,jkObject,5);Result.FacetWitness:=ReadRuneIntegratedFacetWitnessValue(W) end else Shape(N,jkObject,4);
 Result.Serial:=ReadUInt(N,'serial');Result.Scope:=ReadScope(Field(N,'scope'));Result.Expected:=ReadPair(Field(N,'expected'));
 Result.Action:=ReadAction(Field(N,'action'),InlineB1);if not Result.Valid then Bad('receipt scope/facet') end;
function ReadRuneIntegratedFacetState(const Json:string):TRuneIntegratedFacetRegistryRead;
var D:TRuneBindingJson;N,P,V:TRuneJsonValue;K:string;
begin
 Result:=Default(TRuneIntegratedFacetRegistryRead);D:=TRuneBindingJson.Create(FacetBound(Json,65536));
 try
  N:=D.Root;Shape(N,jkObject,6);Result.Scope:=ReadScope(Field(N,'scope'));Result.Pair:=ReadPair(Field(N,'pair'));
  if not Result.Scope.Valid or not Result.Pair.Valid or (Result.Scope.OwnerIncarnation<>Result.Pair.Body.SourceEpoch) then Bad('facet state scope/pair');
  P:=Field(N,'pending');if P.Kind<>jkNull then begin Shape(P,jkObject,2);Result.Pending:=ReadRuneIntegratedFacetTokenValue(Field(P,'token'));K:=Text(P,'phase');
   if K='offered' then Result.PendingPhase:=rifppOffered else if K='executing' then Result.PendingPhase:=rifppExecuting else Bad('facet pending phase');
   if not Result.Pending.Scope.Matches(Result.Scope) or not Result.Pending.Pair.Matches(Result.Pair) then Bad('facet pending scope/pair') end;
  P:=Field(N,'publication');if P.Kind<>jkNull then begin Shape(P,jkObject,2);Result.Publication:=ReadRuneIntegratedFacetPublicationValue(Field(P,'identity'));K:=Text(P,'phase');
   if K='pending_adoption' then Result.PublicationPhase:=rifpubPendingAdoption else if K='adopted' then Result.PublicationPhase:=rifpubAdopted else Bad('facet publication phase');
   if not Result.Publication.Token.Scope.Matches(Result.Scope) then Bad('facet publication scope') end;
  V:=Field(N,'terminal');Result.HasTerminal:=V.Kind<>jkNull;if Result.HasTerminal then begin Result.Terminal:=ReadRuneIntegratedFacetTerminalValue(V);if not Result.Terminal.Token.Scope.Matches(Result.Scope) then Bad('facet terminal scope') end;
  V:=Field(N,'last_ack');Result.HasLastAck:=V.Kind<>jkNull;if Result.HasLastAck then begin Result.LastAck:=ReadRuneIntegratedFacetTerminalValue(V);if not Result.LastAck.Token.Scope.Matches(Result.Scope) then Bad('facet ack scope') end;
  if (Result.PendingPhase<>rifppNone) and ((Result.PublicationPhase<>rifpubNone) or Result.HasTerminal or ((Result.PendingPhase=rifppExecuting) and Result.HasLastAck)) then Bad('facet pending conflict');
  if Result.HasLastAck then begin
   // Only an offered token or its cancellation before Begin may retain an older ack.
   if (Result.PendingPhase=rifppOffered) and Result.Pending.Matches(Result.LastAck.Token) then Bad('facet duplicate pending/ack');
   if (Result.PublicationPhase=rifpubPendingAdoption) or (Result.HasTerminal and (Result.Terminal.Kind<>riftermCancelled)) then Bad('facet impossible prior ack')
  end;
  if Result.HasTerminal then begin
   if Result.HasLastAck and Result.Terminal.Token.Matches(Result.LastAck.Token) then Bad('facet duplicate terminal/ack');
   if Result.Terminal.HasPublication then begin if (Result.PublicationPhase=rifpubNone) or not Result.Publication.Matches(Result.Terminal.Publication) then Bad('facet terminal publication mismatch');
    if ((Result.Terminal.Kind=riftermResolved) and (Result.PublicationPhase<>rifpubAdopted)) or ((Result.Terminal.Kind=riftermDiscarded) and (Result.PublicationPhase<>rifpubPendingAdoption)) then Bad('facet terminal publication phase') end
   else if Result.PublicationPhase<>rifpubNone then Bad('facet terminal unexpected publication')
  end;
  if (Result.PublicationPhase=rifpubPendingAdoption) and not Result.HasTerminal and not Result.Publication.Token.Pair.Matches(Result.Pair) then Bad('facet pending publication pair');
  if (Result.PublicationPhase=rifpubAdopted) and not Result.HasTerminal then begin
   if not Result.HasLastAck or (Result.LastAck.Kind<>riftermResolved) or not Result.LastAck.HasPublication or not Result.LastAck.Publication.Matches(Result.Publication) then Bad('facet adopted without exact ack') end
 finally D.Free end
end;
function RuneIntegratedFacetStateJson(const Scope:TRuneIntegratedScope):string;
begin Result:=FacetBound('{"op":"facet","facet":{"kind":"state","scope":'+Scope.ToJson+'}}',65536) end;
function RuneIntegratedFacetTokenJson(Op:TRuneIntegratedFacetTokenOp;const Token:TRuneIntegratedFacetToken):string;
const Names:array[TRuneIntegratedFacetTokenOp]of string=('begin','cancel','reject');
begin Result:=FacetBound('{"op":"facet","facet":{"kind":'+Q(Names[Op])+',"token":'+Token.ToJson+'}}',65536) end;
function RuneIntegratedFacetPublicationJson(Op:TRuneIntegratedFacetPublicationOp;const Id:TRuneIntegratedFacetPublicationId):string;
const Names:array[TRuneIntegratedFacetPublicationOp]of string=('page','adopt');
begin Result:=FacetBound('{"op":"facet","facet":{"kind":'+Q(Names[Op])+',"publication":'+Id.ToJson+'}}',65536) end;
function RuneIntegratedFacetAckJson(const Terminal:TRuneIntegratedFacetTerminal):string;
begin Result:=FacetBound('{"op":"facet","facet":{"kind":"ack","terminal":'+Terminal.ToJson+'}}',65536) end;
function ReadEffect(N:TRuneJsonValue):TRuneHeaderEffect;
var I:TRuneHeaderEffect;
begin Shape(N,jkString);for I:=Low(I) to High(I) do if N.Text=EffectName(I) then Exit(I);Bad('effect');Result:=rheIndeterminate end;
function ReadView(N:TRuneJsonValue):TRuneHeaderViewResult;
var I:TRuneHeaderViewResult;
begin Shape(N,jkString);for I:=Low(I) to High(I) do if N.Text=ViewName(I) then Exit(I);Bad('view');Result:=rhvCleanupPending end;
function ReadTransaction(N:TRuneJsonValue;InlineB1:Boolean=False):TRuneIntegratedTransaction;
var K:string;V:TRuneJsonValue;
begin Result:=Default(TRuneIntegratedTransaction);if N.Kind=jkNull then Exit;Shape(N,jkObject,5);Result.Receipt:=ReadReceipt(Field(N,'receipt'),InlineB1);K:=Text(N,'phase');
 if K='offered' then Result.Phase:=ritOffered else if K='claimed' then Result.Phase:=ritClaimed
 else if K='executing' then Result.Phase:=ritExecuting else if K='published' then Result.Phase:=ritPublished
 else if K='adopted' then Result.Phase:=ritAdopted else if K='terminal' then Result.Phase:=ritTerminal
 else if K='cleanup_pending' then Result.Phase:=ritCleanupPending else Bad('transaction phase');
 V:=Field(N,'effect');Result.HasEffect:=V.Kind<>jkNull;if Result.HasEffect then Result.Effect:=ReadEffect(V);
 V:=Field(N,'view');Result.HasView:=V.Kind<>jkNull;if Result.HasView then Result.View:=ReadView(V);
 V:=Field(N,'actual');Result.HasActual:=V.Kind<>jkNull;if Result.HasActual then begin Result.Actual:=ReadPair(V);
  if not Result.Actual.Body.SuccessorOf(Result.Receipt.Expected.Body) then Bad('actual transaction pair') end;
 case Result.Phase of
 ritOffered,ritClaimed:if Result.HasEffect or Result.HasView or Result.HasActual then Bad('premature outcome');
 ritExecuting:if Result.HasView or Result.HasActual then Bad('premature view');
 ritPublished,ritAdopted:if not Result.HasEffect or (Result.Effect=rheIndeterminate) or Result.HasView or not Result.HasActual then Bad('published transaction shape');
 ritTerminal:if not Result.HasEffect or not Result.HasView or (Result.View=rhvCleanupPending) then Bad('terminal transaction shape');
 ritCleanupPending:if not Result.HasEffect or not Result.HasView or (Result.View<>rhvCleanupPending) then Bad('cleanup transaction shape');
 end
end;
function ReadPublicationId(N:TRuneJsonValue):TRuneIntegratedPublicationId;
var K:string;V,H:TRuneJsonValue;
begin Result:=Default(TRuneIntegratedPublicationId);Shape(N,jkObject,5);Result.Serial:=ReadUInt(N,'serial');K:=Text(N,'kind');
 if K='install' then Result.Kind:=ripInstall else if K='refresh' then Result.Kind:=ripRefresh else Bad('publication kind');
 Result.Scope:=ReadScope(Field(N,'scope'));Result.Actual:=ReadPair(Field(N,'actual'));V:=Field(N,'prior');Shape(V,jkObject,2);
 Result.PriorBody:=ReadBodyStamp(Field(V,'body'));H:=Field(V,'header');Result.PriorHasHeader:=H.Kind<>jkNull;
 if Result.PriorHasHeader then Result.PriorHeader:=ReadHeaderStamp(H);if not Result.Valid then Bad('publication identity') end;
function ReadPublication(N:TRuneJsonValue):TRuneIntegratedPublication;
var K:string;
begin Result:=Default(TRuneIntegratedPublication);if N.Kind=jkNull then Exit;Shape(N,jkObject,2);Result.Identity:=ReadPublicationId(Field(N,'identity'));K:=Text(N,'phase');
 if K='pending_adoption' then Result.Phase:=rippPendingAdoption else if K='adopted' then Result.Phase:=rippAdopted
 else if K='retired' then Result.Phase:=rippRetired else Bad('publication phase') end;
function ReadProjectedHeader(N:TRuneJsonValue;InlineB1:Boolean=False):TRuneHeaderSnapshot;
var A,V:TRuneJsonValue;I:Integer;C:TRuneHeaderColumn;P:TRuneHeaderPreset;
begin
 Result:=Default(TRuneHeaderSnapshot);if InlineB1 then Shape(N,jkObject,10) else Shape(N,jkObject,9);Result.Stamp:=ReadHeaderStamp(Field(N,'stamp'));
 Result.SourceTotal:=ReadUInt(N,'source_total',False);Result.AllowZeroVisible:=Flag(N,'allow_zero_visible');Result.AllowMultiSort:=Flag(N,'allow_multi_sort');
 Result.OpaqueOwnerSummary:=Text(N,'owner_summary');Result.VisibleOrder:=ReadKeys(Field(N,'visible_order'),RuneHeaderMaxVisible);Result.Sort:=ReadSort(Field(N,'sort'));
 A:=Field(N,'columns');Shape(A,jkArray);if A.Count>RuneHeaderMaxColumns then Bad('column bound');SetLength(Result.Columns,A.Count);
 for I:=0 to A.Count-1 do begin V:=A.Child(I);if InlineB1 then Shape(V,jkObject,12) else Shape(V,jkObject,11);
 C:=Default(TRuneHeaderColumn);C.Key:=Key(V,'key');C.Caption:=Text(V,'caption');
 C.Visible:=Flag(V,'visible');C.Mandatory:=Flag(V,'mandatory');C.Eligible:=Flag(V,'eligible');
 if Flag(V,'visibility') then Include(C.Capabilities,rhcVisibility);if Flag(V,'sort') then Include(C.Capabilities,rhcSort);
 if Flag(V,'move') then Bad('unexpected move authority');C.FilterActive:=Flag(V,'filter_active');C.FilterSummary:=Text(V,'filter_summary');
 C.MinWidth:=28;C.MaxWidth:=4096;C.EffectiveWidth:=Width(V,'width_dip');Result.Columns[I]:=C end;
 A:=Field(N,'presets');Shape(A,jkArray);if A.Count>RuneHeaderMaxPresets then Bad('preset bound');SetLength(Result.Presets,A.Count);
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkObject,3);P.Key:=Key(V,'key');P.Caption:=Text(V,'caption');P.Enabled:=Flag(V,'enabled');Result.Presets[I]:=P end;
 Result.Validate;if Result.SourceTotal>4096 then Bad('source result bound')
end;
function ReadBody(N:TRuneJsonValue):TRuneIntegratedBodyValue;
var A,V,C:TRuneJsonValue;
begin Result:=Default(TRuneIntegratedBodyValue);Shape(N,jkObject,2);C:=Field(N,'capabilities');Shape(C,jkObject,4);
 if Flag(C,'press') or Flag(C,'double') or Flag(C,'enter') or Flag(C,'copy') then Bad('ordinary body authority');
 A:=Field(N,'snapshot');Shape(A,jkObject);V:=A.Field('presentation');
 if V=nil then Shape(A,jkObject,4) else begin Shape(A,jkObject,5);Result.Presentation:=ReadRuneTableCellPresentation(V) end;
 Shape(Field(A,'active'),jkNull);Result.Data:=ReadRuneTableData(A,TRuneTableSelection.Clear)
end;
function ReadRuneIntegratedReceipt(const Json:string;InlineB1:Boolean):TRuneIntegratedReceipt;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadReceipt(D.Root,InlineB1) finally D.Free end end;
function ReadRuneIntegratedTransaction(const Json:string;InlineB1:Boolean):TRuneIntegratedTransaction;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Shape(D.Root,jkObject,1);Result:=ReadTransaction(Field(D.Root,'transaction'),InlineB1) finally D.Free end end;
function ReadRuneIntegratedPublication(const Json:string):TRuneIntegratedPublication;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Shape(D.Root,jkObject,1);Result:=ReadPublication(Field(D.Root,'publication')) finally D.Free end end;
function ReadB1HeaderValue(N:TRuneJsonValue):TRuneIntegratedFilterHeaderProjection;forward;
function ReadRuneIntegratedState(const Json:string;InlineB1:Boolean):TRuneIntegratedReadState;
var D:TRuneBindingJson;N,V,H,A:TRuneJsonValue;Projected:TRuneHeaderSnapshot;B1:TRuneIntegratedFilterHeaderProjection;
begin Result:=Default(TRuneIntegratedReadState);D:=TRuneBindingJson.Create(Bound(Json));try N:=D.Root;Shape(N,jkObject,11);
 Result.Scope:=ReadScope(Field(N,'scope'));Result.BodyStamp:=ReadBodyStamp(Field(N,'body'));
 if Result.BodyStamp.SourceEpoch<>Result.Scope.OwnerIncarnation then Bad('body scope');
 Result.SourceUncertain:=Flag(N,'source_uncertain');Result.Retired:=Flag(N,'retired');Result.Presented:=Flag(N,'presented');Result.Enabled:=Flag(N,'enabled');
 V:=Field(N,'actual');H:=Field(N,'header');A:=Field(N,'body_value');Result.HasPair:=V.Kind<>jkNull;
 if Result.HasPair then begin Result.Actual:=ReadPair(V);
  if InlineB1 then begin B1:=ReadB1HeaderValue(H);Projected:=B1.Base;Result.ProjectedHeader:=BuildIntegratedHeaderJson(B1.Base,B1.Columns,True) end
  else begin Projected:=ReadProjectedHeader(H);Result.ProjectedHeader:=RuneIntegratedHeaderJson(Projected) end;
  Result.Body:=ReadBody(A);Result.Body.ValidateFor(Projected);if not Result.Actual.Header.Matches(Projected.Stamp) or not Result.Actual.Body.Matches(Result.BodyStamp) then Bad('paired readback mismatch') end
 else begin Shape(H,jkNull);Shape(A,jkNull) end;
 Result.Transaction:=ReadTransaction(Field(N,'transaction'),InlineB1);Result.Publication:=ReadPublication(Field(N,'publication'));
 if (Result.Transaction.Phase<>ritNone) and not Result.Transaction.Receipt.Scope.Matches(Result.Scope) then Bad('transaction scope');
 if (Result.Publication.Phase<>rippNone) and not Result.Publication.Identity.Scope.Matches(Result.Scope) then Bad('publication scope');
 if Result.Enabled and (not Result.Presented or not Result.HasPair or Result.SourceUncertain or Result.Retired) then Bad('invalid input readiness')
 finally D.Free end
end;

const
 B1Operators:TRuneHeaderOperators=[rhoEqual,rhoNotEqual,rhoLess,rhoLessEqual,rhoGreater,rhoGreaterEqual,
   rhoStarts,rhoContains,rhoLike,rhoBlanks,rhoNonBlanks,rhoOwnerRaw];
 B1Kinds:TRuneHeaderScalarKinds=[rhsNull,rhsText,rhsBoolean,rhsSigned,rhsUnsigned,rhsDecimal,rhsDate];
 B1OperatorNames:array[TRuneHeaderOperator] of string=('equal','not_equal','less','less_equal','greater','greater_equal',
   'between','starts','contains','like','in','blanks','non_blanks','owner_raw','owner_token','facet_set');
 B1KindNames:array[TRuneHeaderScalarKind] of string=('null','text','boolean','signed','unsigned','decimal','binary64','date','owner_token');
 B1EditorNames:array[TRuneIntegratedFilterEditor] of string=('','text','owner_raw','boolean','signed','unsigned','decimal','date','facet');
 B1EntryNames:array[TRuneHeaderEntryMode] of string=('explicit','owner_delayed','immediate');
 B1EmptyNames:array[TRuneIntegratedFilterEmptyPolicy] of string=('reject','literal','clear');
 B1CommittedNames:array[TRuneIntegratedFilterCommittedKind] of string=('absent','exact','opaque');
function B1EditorKind(Editor:TRuneIntegratedFilterEditor):TRuneHeaderScalarKind;
begin
 case Editor of
 rifeText,rifeOwnerRaw:Result:=rhsText;rifeBoolean:Result:=rhsBoolean;rifeSigned:Result:=rhsSigned;
 rifeUnsigned:Result:=rhsUnsigned;rifeDecimal:Result:=rhsDecimal;rifeDate:Result:=rhsDate;
 else Bad('B1 editor');Result:=rhsNull end
end;
function B1AllowedOperators(Editor:TRuneIntegratedFilterEditor):TRuneHeaderOperators;
begin
 case Editor of
 rifeOwnerRaw:Result:=[rhoOwnerRaw];
 rifeText:Result:=[rhoEqual,rhoNotEqual,rhoLess,rhoLessEqual,rhoGreater,rhoGreaterEqual,rhoStarts,rhoContains,rhoLike,rhoBlanks,rhoNonBlanks];
 rifeBoolean:Result:=[rhoEqual,rhoNotEqual,rhoBlanks,rhoNonBlanks];
 rifeSigned,rifeUnsigned,rifeDecimal,rifeDate:Result:=[rhoEqual,rhoNotEqual,rhoLess,rhoLessEqual,rhoGreater,rhoGreaterEqual,rhoBlanks,rhoNonBlanks];
 else Result:=[] end
end;
procedure B1CriterionShape(const C:TRuneHeaderCriterion);
var K:TRuneHeaderScalarKind;
begin
 if C.OperatorKind=rhoFacetSet then begin C.ValidateStoredFacet;Exit end;
  if not C.Column.Valid or not (C.OperatorKind in B1Operators) or not C.Facet.EmptyPayload then Bad('B1 criterion identity/operator');
 if C.OperatorKind in [rhoBlanks,rhoNonBlanks] then begin if Length(C.Values)<>0 then Bad('B1 blank arity');Exit end;
 if Length(C.Values)<>1 then Bad('B1 criterion arity');
 C.Values[0].Validate;K:=C.Values[0].Kind;if not (K in B1Kinds) then Bad('B1 scalar kind');
 case K of
 rhsNull,rhsBoolean:if not (C.OperatorKind in [rhoEqual,rhoNotEqual]) then Bad('B1 null/Boolean operator');
 rhsText:; // raw/text operators allowed, policy narrows to one editor
 else if C.OperatorKind in [rhoStarts,rhoContains,rhoLike,rhoOwnerRaw] then Bad('B1 text operator') end;
end;
function TRuneIntegratedFilterPolicy.Matches(const Other:TRuneIntegratedFilterPolicy):Boolean;
begin Result:=(Editor=Other.Editor) and (Operators=Other.Operators) and (ValueKinds=Other.ValueKinds) and
 (EntryMode=Other.EntryMode) and (DelayMs=Other.DelayMs) and (EmptyPolicy=Other.EmptyPolicy) end;
procedure TRuneIntegratedFilterPolicy.Validate;
var K:TRuneHeaderScalarKind;N:Integer;
begin
  if Editor=rifeFacet then begin
   if (Operators<>[rhoFacetSet]) or (ValueKinds-RuneHeaderFacetKinds<>[]) or
    (EntryMode<>rheExplicit) or (DelayMs<>0) or (EmptyPolicy<>rifepReject) then Bad('facet policy shape');
   N:=0;for K:=Low(K) to High(K) do if (K<>rhsNull) and (K in ValueKinds) then Inc(N);
   if N<>1 then Bad('facet policy scalar kind');Exit
  end;
  if not (Editor in [rifeText,rifeOwnerRaw,rifeBoolean,rifeSigned,rifeUnsigned,rifeDecimal,rifeDate]) then Bad('B1 editor');
 if not (EmptyPolicy in [rifepReject,rifepLiteral,rifepClear]) then Bad('B1 empty policy');
 K:=B1EditorKind(Editor);
 if (Operators=[]) or (Operators-B1AllowedOperators(Editor)<>[]) then Bad('B1 editor operators');
 if not (K in ValueKinds) or (ValueKinds-[K,rhsNull]<>[]) or
  ((rhsNull in ValueKinds) and ((Editor=rifeOwnerRaw) or (Operators*[rhoEqual,rhoNotEqual]=[]))) then Bad('B1 unambiguous value kind');
 if (EmptyPolicy=rifepLiteral) and not (Editor in [rifeText,rifeOwnerRaw]) then Bad('B1 empty literal kind');
 case EntryMode of
 rheExplicit,rheImmediate:if DelayMs<>0 then Bad('B1 unexpected delay');
 rheOwnerDelayed:if (DelayMs=0) or (DelayMs>10000) then Bad('B1 delay bound');
 else Bad('B1 entry mode') end
end;
procedure TRuneIntegratedFilterPolicy.ValidateFor(const Col:TRuneHeaderColumn);
begin
 Validate;Col.Validate;
 if not (rhcFilter in Col.Capabilities) or (Operators-Col.Operators<>[]) or
  (ValueKinds-Col.ValueKinds<>[]) or (EntryMode<>Col.EntryMode) or (DelayMs<>Col.DelayMs) then Bad('B1 owner policy mismatch');
  if (Editor=rifeFacet) and (not (rhcReadChoices in Col.Capabilities) or Col.ChoiceImmediate) then Bad('facet owner choice permission')
end;
function TRuneIntegratedFilterPolicy.Supports(const Criterion:TRuneHeaderCriterion):Boolean;
begin
 Result:=False;
 try
  Validate;B1CriterionShape(Criterion);
  if not (Criterion.OperatorKind in Operators) then Exit;
   if Criterion.OperatorKind=rhoFacetSet then begin Criterion.Facet.Validate(ValueKinds,RuneHeaderMaxFacetRules);Exit(True) end;
   if (Length(Criterion.Values)=1) and not (Criterion.Values[0].Kind in ValueKinds) then Exit;
  Result:=True
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function DateOperandOperator(O:TRuneHeaderOperator):Boolean;
begin Result:=O in [rhoEqual,rhoNotEqual,rhoLess,rhoLessEqual,rhoGreater,rhoGreaterEqual] end;
function PickerLocaleOK(const Tag:string):Boolean;
var I,N:Integer;FirstSegment:Boolean;C:Char;Letter,Digit:Boolean;
begin
 Result:=False;if (Length(Tag)<2) or (Length(Tag)>64) then Exit;
 FirstSegment:=True;N:=0;
 for I:=1 to Length(Tag) do begin
  C:=Tag[I];Letter:=((C>='A') and (C<='Z')) or ((C>='a') and (C<='z'));Digit:=(C>='0') and (C<='9');
  if C='-' then begin
   if (N=0) or (FirstSegment and (N<2)) then Exit;FirstSegment:=False;N:=0
  end else begin
   if FirstSegment then begin if not Letter then Exit end else if not (Letter or Digit) then Exit;
   Inc(N);if N>8 then Exit
  end
 end;
 Result:=(N>0) and (not FirstSegment or (N>=2))
end;
procedure TRuneIntegratedDatePickerPresentation.Validate;
  procedure DateIfPresent(const S:string);
  var V:TRuneHeaderScalar;
  begin if S<>'' then begin V:=TRuneHeaderScalar.Date(S);if V.Kind<>rhsDate then Bad('date picker ISO') end end;
begin
 if not Present then begin
  if ShowToday or (LocaleTag<>'') or (MinISO<>'') or (MaxISO<>'') or (TodayISO<>'') then Bad('absent date picker payload');Exit
 end;
 if (LocaleTag<>'') and not PickerLocaleOK(LocaleTag) then Bad('date picker locale');
 DateIfPresent(MinISO);DateIfPresent(MaxISO);DateIfPresent(TodayISO);
 if (MinISO<>'') and (MaxISO<>'') and (MinISO>MaxISO) then Bad('date picker bounds')
 // Out-of-bounds owner Today remains a display value, never selectable.
end;
procedure TRuneIntegratedDatePickerPresentation.ValidateForPolicy(HasPolicy:Boolean;const Policy:TRuneIntegratedFilterPolicy);
begin
 Validate;if not Present then Exit;
 if HasPolicy then Policy.Validate;
 if not HasPolicy or (Policy.Editor<>rifeDate) or not (rhsDate in Policy.ValueKinds) or
  (Policy.Operators*[rhoEqual,rhoNotEqual,rhoLess,rhoLessEqual,rhoGreater,rhoGreaterEqual]=[]) then Bad('date picker requires typed date comparison policy')
end;
function TRuneIntegratedDatePickerPresentation.Matches(const Other:TRuneIntegratedDatePickerPresentation):Boolean;
begin Result:=(Present=Other.Present) and (ShowToday=Other.ShowToday) and (LocaleTag=Other.LocaleTag) and
 (MinISO=Other.MinISO) and (MaxISO=Other.MaxISO) and (TodayISO=Other.TodayISO) end;
function TRuneIntegratedDatePickerPresentation.CanSelect(const ISODate:string):Boolean;
var V:TRuneHeaderScalar;
begin
 Result:=False;
 try
  Validate;if not Present or (ISODate='') then Exit;
  V:=TRuneHeaderScalar.Date(ISODate);if V.Kind<>rhsDate then Exit;
  Result:=((MinISO='') or (ISODate>=MinISO)) and ((MaxISO='') or (ISODate<=MaxISO))
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedDatePickerPresentation.TodaySelectable:Boolean;
begin Result:=Present and ShowToday and (TodayISO<>'') and CanSelect(TodayISO) end;
procedure TRuneIntegratedDistinctValues.Validate;
var I:Integer;C:WideChar;
begin
 if not Present then begin
  if AllowInclude or AllowExclude or AllowMatchNone or GroupingId.Valid or (CatalogRevision<>0) or
   (CatalogFingerprint<>'') or (MaxRules<>0) then Bad('absent distinct metadata payload');Exit
 end;
 if not GroupingId.Valid or (CatalogRevision=0) or (Length(CatalogFingerprint)<>64) or
  (MaxRules=0) or (MaxRules>RuneHeaderMaxFacetRules) or not (AllowInclude or AllowExclude or AllowMatchNone) then Bad('distinct metadata identity/cap');
 for I:=1 to Length(CatalogFingerprint) do begin C:=CatalogFingerprint[I];
  if not (((C>='0') and (C<='9')) or ((C>='a') and (C<='f'))) then Bad('distinct fingerprint lexical') end
end;
procedure TRuneIntegratedDistinctValues.ValidateForPolicy(HasPolicy:Boolean;const Policy:TRuneIntegratedFilterPolicy);
begin
 Validate;if Present<>(HasPolicy and (Policy.Editor=rifeFacet)) then Bad('facet policy/metadata opt-in mismatch');
 if Present then Policy.Validate
end;
function TRuneIntegratedDistinctValues.Supports(const Selection:TRuneHeaderFacetSelection;const Policy:TRuneIntegratedFilterPolicy):Boolean;
begin
 Result:=False;
 try
  ValidateForPolicy(True,Policy);if not Present or not Selection.GroupingId.Matches(GroupingId) then Exit;
  Selection.Validate(Policy.ValueKinds,MaxRules);
  case Selection.Mode of
   rhfmInclude:Result:=AllowInclude;
   rhfmExclude:Result:=AllowExclude;
   rhfmMatchNone:Result:=AllowMatchNone
  end
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedDistinctValues.MatchesPolicy(const Other:TRuneIntegratedDistinctValues):Boolean;
begin Result:=(Present=Other.Present) and (GroupingId.Wire=Other.GroupingId.Wire) and (MaxRules=Other.MaxRules) and
 (AllowInclude=Other.AllowInclude) and (AllowExclude=Other.AllowExclude) and (AllowMatchNone=Other.AllowMatchNone) end;
function TRuneIntegratedDistinctValues.MatchesChoices(const Other:TRuneIntegratedDistinctValues):Boolean;
begin Result:=(Present=Other.Present) and (GroupingId.Wire=Other.GroupingId.Wire) and
 (CatalogRevision=Other.CatalogRevision) and (CatalogFingerprint=Other.CatalogFingerprint) end;
procedure TRuneIntegratedDistinctValues.ValidateChoiceSuccessor(const Other:TRuneIntegratedDistinctValues);
begin
 Validate;Other.Validate;
 if Present and Other.Present and GroupingId.Matches(Other.GroupingId) then begin
  if Other.CatalogRevision<CatalogRevision then Bad('stale distinct catalogue revision');
  if (Other.CatalogRevision=CatalogRevision) and (Other.CatalogFingerprint<>CatalogFingerprint) then Bad('same revision changed distinct fingerprint')
 end
end;
function TRuneIntegratedFilterColumnProfile.Supports(const Criterion:TRuneHeaderCriterion):Boolean;
begin
 Result:=HasPolicy and Policy.Supports(Criterion);
 if Result and (Criterion.OperatorKind=rhoFacetSet) then Result:=DistinctValues.Supports(Criterion.Facet,Policy)
end;
function TRuneIntegratedFilterColumnProfile.MatchesColumns(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
begin Result:=Column.Matches(Other.Column) and (ClearAllowed=Other.ClearAllowed) and (HasPolicy=Other.HasPolicy) and
 Policy.Matches(Other.Policy) and DatePicker.Matches(Other.DatePicker) and DistinctValues.MatchesPolicy(Other.DistinctValues) end;
function TRuneIntegratedFilterColumnProfile.MatchesChoices(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
begin Result:=Column.Matches(Other.Column) and DistinctValues.MatchesChoices(Other.DistinctValues) end;
function TRuneIntegratedFilterColumnProfile.Matches(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
begin Result:=MatchesColumns(Other) and MatchesChoices(Other) end;
procedure TRuneIntegratedFilterColumnProfile.ValidateFor(const Col:TRuneHeaderColumn);
begin
 if not Column.Matches(Col.Key) then Bad('B1 profile key');
 if ClearAllowed and not (rhcFilter in Col.Capabilities) then Bad('B1 clear owner denied');
 if HasPolicy then begin Policy.ValidateFor(Col);if (Policy.EmptyPolicy=rifepClear) and not ClearAllowed then Bad('B1 empty clear denied') end
 else if not Policy.Matches(Default(TRuneIntegratedFilterPolicy)) then Bad('B1 absent policy payload');
 DatePicker.ValidateForPolicy(HasPolicy,Policy);DistinctValues.ValidateForPolicy(HasPolicy,Policy);
  if DatePicker.Present and DistinctValues.Present then Bad('date picker/facet exclusive')
end;
procedure TRuneIntegratedFilterProfile.ValidateFor(const State:TRuneHeaderSnapshot);
var I,J,K:Integer;
begin
 State.Validate;
 if not Enabled then begin if Length(Columns)<>0 then Bad('B1 disabled profile payload');Exit end;
 if State.SourceTotal>4096 then Bad('B1 finite source result bound');
 if Length(Columns)>RuneHeaderMaxColumns then Bad('B1 profile bound');
 for I:=0 to High(Columns) do begin
  K:=State.ColumnIndex(Columns[I].Column);if K<0 then Bad('B1 unknown profile column');
  Columns[I].ValidateFor(State.Columns[K]);
  if not (Columns[I].HasPolicy or Columns[I].ClearAllowed) then Bad('B1 redundant empty profile');
  for J:=0 to I-1 do if Columns[I].Column.Matches(Columns[J].Column) then Bad('B1 duplicate profile')
 end
end;
function TRuneIntegratedFilterProfile.Clone:TRuneIntegratedFilterProfile;
begin Result:=Self;Result.Columns:=Copy(Columns) end;
function TRuneIntegratedFilterProfile.ForColumn(const Key:TRuneTableKey):TRuneIntegratedFilterColumnProfile;
var I:Integer;
begin
 Result:=Default(TRuneIntegratedFilterColumnProfile);Result.Column:=Key;
 if Enabled then for I:=0 to High(Columns) do if Columns[I].Column.Matches(Key) then Exit(Columns[I])
end;
function B1EmptyCriterion(const C:TRuneHeaderCriterion):Boolean;
begin Result:=not C.Column.Valid and (C.OperatorKind=rhoEqual) and (Length(C.Values)=0) and C.Facet.EmptyPayload end;
procedure TRuneIntegratedFilterColumnProjection.Validate(const Key:TRuneTableKey;Active:Boolean;const ActualSummary:string);
begin
 if not Profile.Column.Matches(Key) or (Summary<>ActualSummary) then Bad('B1 projection key/summary');
 if Length(Summary)>RuneHeaderMaxText then Bad('B1 summary bound');RuneBindingQuotedBytes(Summary);
 if Profile.HasPolicy then begin Profile.Policy.Validate;if (Profile.Policy.EmptyPolicy=rifepClear) and not Profile.ClearAllowed then Bad('B1 empty clear denied') end
 else if not Profile.Policy.Matches(Default(TRuneIntegratedFilterPolicy)) then Bad('B1 absent policy payload');
 Profile.DatePicker.ValidateForPolicy(Profile.HasPolicy,Profile.Policy);Profile.DistinctValues.ValidateForPolicy(Profile.HasPolicy,Profile.Policy);
  if Profile.DatePicker.Present and Profile.DistinctValues.Present then Bad('date picker/facet exclusive');
  case Kind of
 rifckAbsent:if Active or (Summary<>'') or not B1EmptyCriterion(Criterion) then Bad('B1 absent state');
 rifckOpaque:if not Active or (Summary='') or not B1EmptyCriterion(Criterion) then Bad('B1 opaque state');
 rifckExact:if not Active or not Profile.HasPolicy or not Criterion.Column.Matches(Key) or not Profile.Supports(Criterion) then Bad('B1 exact state');
 else Bad('B1 committed state') end
end;
function TRuneIntegratedFilterColumnProjection.Matches(const Other:TRuneIntegratedFilterColumnProjection):Boolean;
begin Result:=Profile.Matches(Other.Profile) and (Kind=Other.Kind) and (Summary=Other.Summary) and
 ((Kind<>rifckExact) or Criterion.Matches(Other.Criterion)) end;
function TRuneIntegratedFilterColumnProjection.DatePickerAvailable:Boolean;
begin
 Result:=False;
 try
  Profile.DatePicker.ValidateForPolicy(Profile.HasPolicy,Profile.Policy);if not Profile.DatePicker.Present then Exit;
  case Kind of
  rifckAbsent:Result:=True;
  rifckExact:Result:=Profile.Policy.Supports(Criterion) and (Length(Criterion.Values)=1) and
   DateOperandOperator(Criterion.OperatorKind) and (Criterion.Values[0].Kind=rhsDate)
  end
  // No new bounds test on the old committed date: old authoritative data may predate new bounds.
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedFilterColumnProjection.FacetAvailable:Boolean;
begin
 Result:=False;
 try
  Profile.DistinctValues.ValidateForPolicy(Profile.HasPolicy,Profile.Policy);if not Profile.DistinctValues.Present then Exit;
  Result:=(Kind=rifckAbsent) or ((Kind=rifckExact) and (Criterion.OperatorKind=rhoFacetSet) and Profile.Supports(Criterion))
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function B1CriterionIndex(const State:TRuneHeaderSnapshot;const Column:TRuneTableKey):Integer;
var I:Integer;
begin for I:=0 to High(State.Criteria) do if State.Criteria[I].Column.Matches(Column) then Exit(I);Result:=-1 end;
function ProjectFilterUnchecked(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Column:TRuneTableKey):TRuneIntegratedFilterColumnProjection;
var K,I:Integer;C:TRuneHeaderColumn;
begin
 Result:=Default(TRuneIntegratedFilterColumnProjection);
 K:=State.ColumnIndex(Column);if K<0 then Bad('B1 unknown column');C:=State.Columns[K];
 Result.Profile:=Profile.ForColumn(Column);Result.Summary:=C.FilterSummary;
 if C.FilterActive then begin
  I:=B1CriterionIndex(State,Column);
  if (I>=0) and Result.Profile.Supports(State.Criteria[I]) then begin
   Result.Kind:=rifckExact;Result.Criterion:=State.Criteria[I].Clone
  end else Result.Kind:=rifckOpaque
 end;
 Result.Validate(Column,C.FilterActive,C.FilterSummary);ValidateExactFacetCount(Result,State.SourceTotal)
end;
function RuneIntegratedProjectFilter(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Column:TRuneTableKey):TRuneIntegratedFilterColumnProjection;
begin Profile.ValidateFor(State);if not Profile.Enabled then Bad('B1 profile disabled');Result:=ProjectFilterUnchecked(State,Profile,Column) end;
procedure B1ActionShape(const A:TRuneHeaderAction);forward;
procedure ValidateRuneIntegratedFilterAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile);
var P:TRuneIntegratedFilterColumnProjection;K:Integer;V:TRuneHeaderScalar;
begin
 if not (Action.Kind in [rhaApplyFilter,rhaClearFilter]) then Bad('B1 filter action');
 B1ActionShape(Action);
 P:=RuneIntegratedProjectFilter(State,Profile,Action.Column);K:=State.ColumnIndex(Action.Column);
 if not State.Columns[K].Visible then Bad('B1 hidden filter target');
 Action.ValidateFor(State,Default(TRuneHeaderOptionPage));
 if Action.Kind=rhaClearFilter then begin
  if not P.Profile.ClearAllowed or (P.Kind=rifckAbsent) then Bad('B1 clear denied')
 end else begin
  if not P.Profile.HasPolicy or (P.Kind=rifckOpaque) or not P.Profile.Supports(Action.Criterion) or
   not Action.Column.Matches(Action.Criterion.Column) then Bad('B1 apply denied');
  if Action.Criterion.OperatorKind=rhoFacetSet then begin
    if not P.FacetAvailable then Bad('facet apply denied');
    if Action.Criterion.Facet.Mode<>rhfmMatchNone then begin
     if P.Kind=rifckAbsent then begin if Action.Criterion.Facet.Mode<>rhfmExclude then Bad('facet absent mode') end
     else if P.Criterion.Facet.Mode=rhfmMatchNone then begin if Action.Criterion.Facet.Mode<>rhfmInclude then Bad('facet none mode') end
     else if Action.Criterion.Facet.Mode<>P.Criterion.Facet.Mode then Bad('facet selection mode inversion')
    end
   end;
   if P.Profile.DatePicker.Present and (not P.DatePickerAvailable or (Length(Action.Criterion.Values)<>1) or
   not DateOperandOperator(Action.Criterion.OperatorKind) or (Action.Criterion.Values[0].Kind<>rhsDate) or
   not P.Profile.DatePicker.CanSelect(Action.Criterion.Values[0].TextValue)) then Bad('date picker apply denied');
  if Length(Action.Criterion.Values)=1 then begin
   V:=Action.Criterion.Values[0];
   if (V.Kind=rhsText) and (V.TextValue='') and (P.Profile.Policy.EmptyPolicy<>rifepLiteral) then Bad('B1 empty text policy')
  end
 end
end;
// Same exact lexical magnitude algorithm as the existing owner companion. No locale or floating conversions.
function B1Magnitude(const S:string;AllowMinus:Boolean;out Negative:Boolean;out N:UInt64):Boolean;
var I,First:Integer;Digit:Cardinal;
begin
 Result:=False;N:=0;Negative:=False;First:=1;
 if (Length(S)=0) or (Length(S)>21) then Exit;
 if S[1]='-' then begin if not AllowMinus then Exit;Negative:=True;First:=2 end;
 if First>Length(S) then Exit;
 if (S[First]='0') and (First<Length(S)) then Exit;
 for I:=First to Length(S) do begin
  if (S[I]<'0') or (S[I]>'9') then Exit;Digit:=Ord(S[I])-Ord('0');
  if N>(High(UInt64)-Digit) div 10 then Exit;N:=N*10+Digit
 end;
 if Negative and (N=0) then Exit;Result:=True
end;
function B1Signed(const S:string;out Value:Int64):Boolean;
var Negative:Boolean;N:UInt64;
begin
 Value:=0;Result:=False;if not B1Magnitude(S,True,Negative,N) then Exit;
 if Negative then begin
  if N=UInt64(High(Int64))+1 then Value:=Low(Int64)
  else begin if N>UInt64(High(Int64)) then Exit;Value:=-Int64(N) end
 end else begin if N>UInt64(High(Int64)) then Exit;Value:=Int64(N) end;
 Result:=True
end;
function TryRuneIntegratedFilterText(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Column:TRuneTableKey;OperatorKind:TRuneHeaderOperator;const Value:string;out Action:TRuneHeaderAction):Boolean;
var P:TRuneIntegratedFilterColumnProjection;A:TRuneHeaderAction;N:UInt64;SignedValue:Int64;Negative:Boolean;
begin
 Action:=Default(TRuneHeaderAction);Result:=False;A:=Default(TRuneHeaderAction);
 try
  P:=RuneIntegratedProjectFilter(State,Profile,Column);
  if not P.Profile.HasPolicy or (P.Kind=rifckOpaque) or (P.Profile.Policy.Editor=rifeFacet) or not (OperatorKind in P.Profile.Policy.Operators) then Exit;
  A.Column:=Column;
  if (Value='') and not (OperatorKind in [rhoBlanks,rhoNonBlanks]) and (P.Profile.Policy.EmptyPolicy=rifepClear) then A.Kind:=rhaClearFilter
  else begin
   A.Kind:=rhaApplyFilter;A.Criterion.Column:=Column;A.Criterion.OperatorKind:=OperatorKind;
   if OperatorKind in [rhoBlanks,rhoNonBlanks] then begin if Value<>'' then Exit end
   else begin
    if (Value='') and (P.Profile.Policy.EmptyPolicy<>rifepLiteral) then Exit;
    SetLength(A.Criterion.Values,1);
    case P.Profile.Policy.Editor of
     rifeText,rifeOwnerRaw:A.Criterion.Values[0]:=TRuneHeaderScalar.Text(Value);
     rifeBoolean:begin if (Value<>'true') and (Value<>'false') then Exit;A.Criterion.Values[0]:=TRuneHeaderScalar.BooleanValue(Value='true') end;
     rifeSigned:begin if not B1Signed(Value,SignedValue) then Exit;A.Criterion.Values[0]:=TRuneHeaderScalar.Signed(SignedValue) end;
     rifeUnsigned:begin if not B1Magnitude(Value,False,Negative,N) then Exit;A.Criterion.Values[0]:=TRuneHeaderScalar.Unsigned(N) end;
     rifeDecimal:A.Criterion.Values[0]:=TRuneHeaderScalar.Decimal(Value);
     rifeDate:A.Criterion.Values[0]:=TRuneHeaderScalar.Date(Value);
     else Exit end
   end
  end;
  ValidateRuneIntegratedFilterAction(A,State,Profile);Action:=A;Result:=True
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function B1ScalarJson(const V:TRuneHeaderScalar):string;
begin
 V.Validate;if not (V.Kind in B1Kinds) then Bad('B1 scalar kind');Result:='{"kind":'+Q(B1KindNames[V.Kind]);
 case V.Kind of
 rhsNull:;
 rhsBoolean:Result:=Result+',"value":'+B(V.BoolValue);
 rhsSigned:Result:=Result+',"value":'+Q(string(IntToStr(V.SignedValue)));
 rhsUnsigned:Result:=Result+',"value":'+Q(U(V.UnsignedValue));
 else Result:=Result+',"value":'+Q(V.TextValue) end;
 Result:=Result+'}'
end;
function TRuneIntegratedFacetPage.Clone:TRuneIntegratedFacetPage;
begin Result:=Self;Result.Nodes:=Copy(Nodes) end;
function TRuneIntegratedFacetPage.TextUnits:Int64;
var I:Integer;
begin
 Result:=Length(CatalogFingerprint);
 for I:=0 to High(Nodes) do begin Inc(Result,Length(Nodes[I].Key.Wire));Inc(Result,Length(Nodes[I].Caption));Inc(Result,RuneHeaderFacetScalarTextUnits(Nodes[I].Value)) end
end;
procedure TRuneIntegratedFacetPage.Validate;
var I,J:Integer;
begin
 if not Complete or not FacetFingerprintValid(CatalogFingerprint) or (Total>RuneHeaderMaxFacetRules) or (Integer(Total)<>Length(Nodes)) then Bad('facet complete page bound');
 for I:=0 to High(Nodes) do begin
  if not Nodes[I].Key.Valid or (Nodes[I].Caption='') or (Length(Nodes[I].Caption)>RuneHeaderMaxText) or
   (not Nodes[I].HasRowCount and (Nodes[I].RowCount<>0)) then Bad('facet node shape');
  RuneBindingQuotedBytes(Nodes[I].Caption);Nodes[I].Value.Validate;
  if not (Nodes[I].Value.Kind in RuneHeaderFacetKinds) then Bad('facet node scalar');
  for J:=0 to I-1 do if Nodes[I].Key.Matches(Nodes[J].Key) or Nodes[I].Value.Matches(Nodes[J].Value) then Bad('duplicate facet node key/selector')
 end;
 if TextUnits>RuneHeaderMaxFacetTextUnits then Bad('facet page text bound')
end;
procedure TRuneIntegratedFacetPage.ValidateFor(const Token:TRuneIntegratedFacetToken;const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile);
var P:TRuneIntegratedFilterColumnProjection;I,K:Integer;
begin
 Validate;if not Token.Valid or not Token.Pair.Header.Matches(State.Stamp) or (CatalogFingerprint<>Token.CatalogFingerprint) then Bad('facet page token');
 P:=RuneIntegratedProjectFilter(State,Profile,Token.Column);K:=State.ColumnIndex(Token.Column);
 if not State.Columns[K].Visible or not P.FacetAvailable or not P.Profile.DistinctValues.GroupingId.Matches(Token.GroupingId) or
  (P.Profile.DistinctValues.CatalogRevision<>Token.CatalogRevision) or (P.Profile.DistinctValues.CatalogFingerprint<>Token.CatalogFingerprint) then Bad('facet page owner scope/revision');
 for I:=0 to High(Nodes) do if not (Nodes[I].Value.Kind in P.Profile.Policy.ValueKinds) then Bad('facet node owner kind')
end;
function TRuneIntegratedFacetPage.Matches(const Other:TRuneIntegratedFacetPage):Boolean;
var I:Integer;
begin
 Result:=(Complete=Other.Complete) and (CatalogFingerprint=Other.CatalogFingerprint) and (Total=Other.Total) and (Length(Nodes)=Length(Other.Nodes));
 if Result then for I:=0 to High(Nodes) do if not Nodes[I].Key.Matches(Other.Nodes[I].Key) or not Nodes[I].Value.Matches(Other.Nodes[I].Value) or
  (Nodes[I].Caption<>Other.Nodes[I].Caption) or (Nodes[I].Enabled<>Other.Nodes[I].Enabled) or
  (Nodes[I].HasRowCount<>Other.Nodes[I].HasRowCount) or (Nodes[I].RowCount<>Other.Nodes[I].RowCount) then Exit(False)
end;
function TRuneIntegratedFacetPage.ToJson:string;
var J:TRuneJsonBuilder;I:Integer;
begin
 Validate;J:=TRuneJsonBuilder.Create;try J.Append('{"complete":true,"catalog_fingerprint":'+Q(CatalogFingerprint)+',"total":'+U(Total)+',"nodes":[');
  for I:=0 to High(Nodes) do begin if I>0 then J.Append(',');
   J.Append('{"key":'+Q(Nodes[I].Key.Wire)+',"selector":{"kind":"value","value":'+B1ScalarJson(Nodes[I].Value)+'},"caption":'+Q(Nodes[I].Caption)+',"enabled":'+B(Nodes[I].Enabled));
   if Nodes[I].HasRowCount then J.Append(',"row_count":'+U(Nodes[I].RowCount));J.Append('}') end;
  J.Append(']}');Result:=FacetBound(J.Value,4194304)
 finally J.Free end
end;
function RuneIntegratedFacetResolveJson(const Token:TRuneIntegratedFacetToken;const Page:TRuneIntegratedFacetPage):string;
begin
 if Page.CatalogFingerprint<>Token.CatalogFingerprint then Bad('facet page token fingerprint');
 Result:=FacetBound('{"op":"facet","facet":{"kind":"resolve","token":'+Token.ToJson+',"page":'+Page.ToJson+'}}',4194304)
end;
function FacetNodeMember(const Selection:TRuneHeaderFacetSelection;const Value:TRuneHeaderScalar):Boolean;
var I:Integer;
begin
 Result:=not Selection.Present or (Selection.Mode=rhfmExclude);if not Selection.Present then Exit;
 for I:=0 to High(Selection.Rules) do if Selection.Rules[I].Value.Matches(Value) then Exit(Selection.Rules[I].Include)
end;
function FacetRulePresent(const Selection:TRuneHeaderFacetSelection;const Rule:TRuneHeaderFacetRule):Boolean;
var I:Integer;
begin Result:=False;for I:=0 to High(Selection.Rules) do if Selection.Rules[I].Value.Matches(Rule.Value) and (Selection.Rules[I].Include=Rule.Include) then Exit(True) end;
procedure RuneIntegratedFacetReserveSize(const Receipt:TRuneIntegratedReceipt;const Page:TRuneIntegratedFacetPage;
 out TextUnits,JsonBytes:Int64);
var T:TRuneIntegratedFacetToken;Resolved:TRuneIntegratedFacetTerminal;I:Integer;Id,PageReply,Draft,State:string;
begin
 if not Receipt.Valid or not Receipt.FacetWitness.Present then Bad('facet reserve receipt absent');
 T:=Receipt.FacetWitness.Publication.Token;Id:=Receipt.FacetWitness.Publication.ToJson;
 Resolved:=Default(TRuneIntegratedFacetTerminal);Resolved.Token:=T;Resolved.Kind:=riftermResolved;
 Resolved.HasPublication:=True;Resolved.Publication:=Receipt.FacetWitness.Publication;
 PageReply:=FacetBound('{"publication":'+Id+',"page":'+Page.ToJson+'}',4194304);
 Draft:=FacetBound(RuneIntegratedB1ActionJson(Receipt.Action),4194304);
 // A ready adopted page has exactly this token/publication and resolved acknowledgement.
 // The controller still has to read and match ACTUAL native state, page and executing receipt.
 State:=FacetBound('{"scope":'+Receipt.Scope.ToJson+',"pair":'+Receipt.Expected.ToJson+
  ',"pending":null,"publication":{"identity":'+Id+',"phase":"adopted"},"terminal":null,"last_ack":'+Resolved.ToJson+'}',65536);
 JsonBytes:=Int64(Length(WireEncode(Receipt.ToJson)))+Length(WireEncode(PageReply))+Length(WireEncode(Draft))+Length(WireEncode(State));
 TextUnits:=Page.TextUnits+5*Int64(Length(T.Scope.Root)+Length(T.Column.Wire)+Length(T.GroupingId.Wire)+Length(T.CatalogFingerprint))+
  Length(Receipt.Scope.Root);
 for I:=0 to High(Receipt.FacetWitness.TouchedKeys) do Inc(TextUnits,Length(Receipt.FacetWitness.TouchedKeys[I].Wire));
 if Receipt.Action.Kind=rhaApplyFilter then Inc(TextUnits,2*Int64(Length(Receipt.Action.Column.Wire)+Length(Receipt.Action.Criterion.Column.Wire)+Receipt.Action.Criterion.Facet.TextUnits))
 else Inc(TextUnits,2*Int64(Length(Receipt.Action.Column.Wire)));
 if (TextUnits>RuneHeaderMaxTextUnits) or (JsonBytes>8388608) then Bad('facet combined witness bound')
end;
procedure ValidateRuneIntegratedFacetWitness(const Receipt:TRuneIntegratedReceipt;const Page:TRuneIntegratedFacetPage;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile);
var P:TRuneIntegratedFilterColumnProjection;Old,Next:TRuneHeaderFacetSelection;I,J:Integer;Found:Boolean;Units,Bytes:Int64;
 function Touched(const Key:TRuneTableKey):Boolean;
 var I:Integer;
 begin Result:=False;for I:=0 to High(Receipt.FacetWitness.TouchedKeys) do if Receipt.FacetWitness.TouchedKeys[I].Matches(Key) then Exit(True) end;
 function RuleWitness(const R:TRuneHeaderFacetRule):Boolean;
 var I:Integer;
 begin Result:=False;for I:=0 to High(Page.Nodes) do if Page.Nodes[I].Enabled and Touched(Page.Nodes[I].Key) and Page.Nodes[I].Value.Matches(R.Value) then Exit(True) end;
begin
 if not Receipt.Valid or not Receipt.FacetWitness.Present then Bad('facet witness absent');
 Page.ValidateFor(Receipt.FacetWitness.Publication.Token,Header,Profile);ValidateRuneIntegratedFilterAction(Receipt.Action,Header,Profile);
 P:=RuneIntegratedProjectFilter(Header,Profile,Receipt.Action.Column);if not P.FacetAvailable then Bad('facet prior unavailable');
 Old:=Default(TRuneHeaderFacetSelection);Next:=Default(TRuneHeaderFacetSelection);if P.Kind=rifckExact then Old:=P.Criterion.Facet;
 if Receipt.Action.Kind=rhaApplyFilter then Next:=Receipt.Action.Criterion.Facet;
 for I:=0 to High(Receipt.FacetWitness.TouchedKeys) do begin Found:=False;
  for J:=0 to High(Page.Nodes) do if Page.Nodes[J].Enabled and Page.Nodes[J].Key.Matches(Receipt.FacetWitness.TouchedKeys[I]) then begin Found:=True;Break end;
  if not Found then Bad('facet touched marker denied') end;
 for I:=0 to High(Page.Nodes) do if FacetNodeMember(Old,Page.Nodes[I].Value)<>FacetNodeMember(Next,Page.Nodes[I].Value) then
  if not Page.Nodes[I].Enabled or ((Receipt.FacetWitness.Intent=rifiSelection) and not Touched(Page.Nodes[I].Key)) then Bad('facet membership witness denied');
 if Receipt.FacetWitness.Intent=rifiSelection then begin
  if not Next.Present then Bad('facet selection intent');
  for I:=0 to High(Next.Rules) do if not FacetRulePresent(Old,Next.Rules[I]) and not RuleWitness(Next.Rules[I]) then Bad('facet added rule witness denied');
  for I:=0 to High(Old.Rules) do if not FacetRulePresent(Next,Old.Rules[I]) and not RuleWitness(Old.Rules[I]) then Bad('facet removed rule witness denied')
 end;
 RuneIntegratedFacetReserveSize(Receipt,Page,Units,Bytes)
end;
function FacetSelectionJson(const F:TRuneHeaderFacetSelection):string;
var J:TRuneJsonBuilder;I:Integer;M:string;
begin
 F.Validate(RuneHeaderFacetKinds,RuneHeaderMaxFacetRules);
 case F.Mode of rhfmInclude:M:='include';rhfmExclude:M:='exclude';rhfmMatchNone:M:='match_none';else Bad('facet mode');M:='' end;
 J:=TRuneJsonBuilder.Create;
 try
  J.Append('{"mode":'+Q(M)+',"grouping_id":'+Q(F.GroupingId.Wire)+',"rules":[');
  for I:=0 to High(F.Rules) do begin if I>0 then J.Append(',');
   J.Append('{"selector":{"kind":"value","value":'+B1ScalarJson(F.Rules[I].Value)+'},"include":'+B(F.Rules[I].Include)+'}') end;
  J.Append(']}');Result:=J.Value
 finally J.Free end
end;
function B1CriterionJson(const C:TRuneHeaderCriterion):string;
begin
 B1CriterionShape(C);Result:='{"column":'+Q(C.Column.Wire)+',"operator":'+Q(B1OperatorNames[C.OperatorKind])+',"values":[';
  if Length(C.Values)=1 then Result:=Result+B1ScalarJson(C.Values[0]);Result:=Result+']';
  if C.OperatorKind=rhoFacetSet then Result:=Result+',"selection":'+FacetSelectionJson(C.Facet);Result:=Result+'}'
end;
function B1Operator(const S:string):TRuneHeaderOperator;
var O:TRuneHeaderOperator;
begin for O:=Low(O) to High(O) do if (O in (B1Operators+[rhoFacetSet])) and (S=B1OperatorNames[O]) then Exit(O);Bad('B1 operator');Result:=rhoEqual end;
function B1Kind(const S:string):TRuneHeaderScalarKind;
var K:TRuneHeaderScalarKind;
begin for K:=Low(K) to High(K) do if (K in B1Kinds) and (S=B1KindNames[K]) then Exit(K);Bad('B1 scalar kind');Result:=rhsNull end;
function ReadB1Scalar(N:TRuneJsonValue):TRuneHeaderScalar;
var K:TRuneHeaderScalarKind;S:string;Neg:Boolean;U64:UInt64;I64:Int64;
begin
 Shape(N,jkObject);K:=B1Kind(Text(N,'kind'));
 if K=rhsNull then begin Shape(N,jkObject,1);Exit(TRuneHeaderScalar.Null) end;
 Shape(N,jkObject,2);
 if K=rhsBoolean then Exit(TRuneHeaderScalar.BooleanValue(Flag(N,'value')));
 S:=Text(N,'value');
 case K of
 rhsText:Result:=TRuneHeaderScalar.Text(S);
 rhsSigned:begin if not B1Signed(S,I64) then Bad('B1 signed lexical');Result:=TRuneHeaderScalar.Signed(I64) end;
 rhsUnsigned:begin if not B1Magnitude(S,False,Neg,U64) then Bad('B1 unsigned lexical');Result:=TRuneHeaderScalar.Unsigned(U64) end;
 rhsDecimal:Result:=TRuneHeaderScalar.Decimal(S);
 rhsDate:Result:=TRuneHeaderScalar.Date(S);
 else Bad('B1 scalar');Result:=TRuneHeaderScalar.Null end
end;
function ReadFacetPageValue(N:TRuneJsonValue):TRuneIntegratedFacetPage;
var A,V,S,R:TRuneJsonValue;I:Integer;M:UInt64;
begin
 Result:=Default(TRuneIntegratedFacetPage);Shape(N,jkObject,4);Result.Complete:=Flag(N,'complete');Result.CatalogFingerprint:=Text(N,'catalog_fingerprint');
 M:=ReadUInt(N,'total',False);if M>RuneHeaderMaxFacetRules then Bad('facet page total');Result.Total:=Cardinal(M);A:=Field(N,'nodes');Shape(A,jkArray);
 if A.Count>RuneHeaderMaxFacetRules then Bad('facet nodes bound');SetLength(Result.Nodes,A.Count);
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkObject);R:=V.Field('row_count');Result.Nodes[I].HasRowCount:=R<>nil;
  if R<>nil then begin Shape(V,jkObject,5);Result.Nodes[I].RowCount:=ReadUInt(V,'row_count',False) end else Shape(V,jkObject,4);
  Result.Nodes[I].Key:=Key(V,'key');S:=Field(V,'selector');Shape(S,jkObject,2);if Text(S,'kind')<>'value' then Bad('facet node selector');
  Result.Nodes[I].Value:=ReadB1Scalar(Field(S,'value'));Result.Nodes[I].Caption:=Text(V,'caption');Result.Nodes[I].Enabled:=Flag(V,'enabled') end;
 Result.Validate
end;
function ReadRuneIntegratedFacetPage(const Json:string):TRuneIntegratedFacetPageReply;
var D:TRuneBindingJson;N:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedFacetPageReply);D:=TRuneBindingJson.Create(FacetBound(Json,4194304));try
  N:=D.Root;Shape(N,jkObject,2);Result.Publication:=ReadRuneIntegratedFacetPublicationValue(Field(N,'publication'));Result.Page:=ReadFacetPageValue(Field(N,'page'));
  if Result.Page.CatalogFingerprint<>Result.Publication.Token.CatalogFingerprint then Bad('facet page reply fingerprint')
 finally D.Free end
end;
function ReadFacetSelection(N:TRuneJsonValue):TRuneHeaderFacetSelection;
var A,R,V:TRuneJsonValue;I:Integer;M:string;
begin
 Result:=Default(TRuneHeaderFacetSelection);Shape(N,jkObject,3);Result.Present:=True;M:=Text(N,'mode');
 if M='include' then Result.Mode:=rhfmInclude else if M='exclude' then Result.Mode:=rhfmExclude
 else if M='match_none' then Result.Mode:=rhfmMatchNone else Bad('facet mode');
 Result.GroupingId:=Key(N,'grouping_id');A:=Field(N,'rules');Shape(A,jkArray);
 if A.Count>RuneHeaderMaxFacetRules then Bad('facet rule bound');SetLength(Result.Rules,A.Count);
 for I:=0 to A.Count-1 do begin R:=A.Child(I);Shape(R,jkObject,2);V:=Field(R,'selector');Shape(V,jkObject,2);
  if Text(V,'kind')<>'value' then Bad('facet selector kind');Result.Rules[I].Value:=ReadB1Scalar(Field(V,'value'));Result.Rules[I].Include:=Flag(R,'include') end;
 Result.Validate(RuneHeaderFacetKinds,RuneHeaderMaxFacetRules)
end;
function ReadB1Criterion(N:TRuneJsonValue):TRuneHeaderCriterion;
var A:TRuneJsonValue;
begin
 Result:=Default(TRuneHeaderCriterion);Shape(N,jkObject);Result.Column:=Key(N,'column');
  Result.OperatorKind:=B1Operator(Text(N,'operator'));A:=Field(N,'values');Shape(A,jkArray);
  if Result.OperatorKind=rhoFacetSet then begin Shape(N,jkObject,4);if A.Count<>0 then Bad('facet values arity');Result.Facet:=ReadFacetSelection(Field(N,'selection')) end
  else begin Shape(N,jkObject,3);if A.Count>1 then Bad('B1 arity');SetLength(Result.Values,A.Count);if A.Count=1 then Result.Values[0]:=ReadB1Scalar(A.Child(0)) end;B1CriterionShape(Result)
end;
procedure B1ActionShape(const A:TRuneHeaderAction);
begin
 if not A.Column.Valid or A.Key.Valid or A.Flag or (A.ChoicePageToken<>0) or (A.Width<>0) or
  (Length(A.Order)<>0) or (Length(A.Sort)<>0) then Bad('B1 action payload');
 case A.Kind of
 rhaApplyFilter:begin if not A.Column.Matches(A.Criterion.Column) then Bad('B1 action key mismatch');B1CriterionShape(A.Criterion) end;
 rhaClearFilter:if not B1EmptyCriterion(A.Criterion) then Bad('B1 unexpected clear criterion');
 else Bad('B1 action') end
end;
function RuneIntegratedB1ActionJson(const Action:TRuneHeaderAction):string;
begin
 if not (Action.Kind in [rhaApplyFilter,rhaClearFilter]) then Exit(RuneIntegratedActionJson(Action));
 B1ActionShape(Action);
 if Action.Kind=rhaApplyFilter then Result:='{"kind":"apply_filter","column":'+Q(Action.Column.Wire)+',"criterion":'+B1CriterionJson(Action.Criterion)+'}'
 else Result:='{"kind":"clear_filter","column":'+Q(Action.Column.Wire)+'}';
 Result:=Bound(Result)
end;
function ReadB1ActionValue(N:TRuneJsonValue):TRuneHeaderAction;
var K:string;
begin
 Result:=Default(TRuneHeaderAction);Shape(N,jkObject);K:=Text(N,'kind');
 if K='apply_filter' then begin Shape(N,jkObject,3);Result.Kind:=rhaApplyFilter;Result.Column:=Key(N,'column');Result.Criterion:=ReadB1Criterion(Field(N,'criterion')) end
 else if K='clear_filter' then begin Shape(N,jkObject,2);Result.Kind:=rhaClearFilter;Result.Column:=Key(N,'column') end
 else Bad('B1 filter action');
 B1ActionShape(Result)
end;
function ReadRuneIntegratedB1Action(const Json:string):TRuneHeaderAction;
var D:TRuneBindingJson;
begin
 D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadAction(D.Root,True) finally D.Free end
end;
function B1PolicyJson(const P:TRuneIntegratedFilterPolicy):string;
var O:TRuneHeaderOperator;K:TRuneHeaderScalarKind;First:Boolean;
begin
 P.Validate;Result:='{"editor":'+Q(B1EditorNames[P.Editor])+',"operators":[';First:=True;
 for O:=Low(O) to High(O) do if O in P.Operators then begin if not First then Result:=Result+',';First:=False;Result:=Result+Q(B1OperatorNames[O]) end;
 Result:=Result+'],"value_kinds":[';First:=True;
 for K:=Low(K) to High(K) do if K in P.ValueKinds then begin if not First then Result:=Result+',';First:=False;Result:=Result+Q(B1KindNames[K]) end;
 Result:=Result+'],"entry_mode":'+Q(B1EntryNames[P.EntryMode])+',"delay_ms":'+U(P.DelayMs)+',"empty_policy":'+Q(B1EmptyNames[P.EmptyPolicy])+'}'
end;
function DatePickerJson(const P:TRuneIntegratedDatePickerPresentation):string;
begin
 P.Validate;if not P.Present then Bad('absent date picker serialization');Result:='{"show_today":'+B(P.ShowToday);
 if P.LocaleTag<>'' then Result:=Result+',"locale":'+Q(P.LocaleTag);
 if P.MinISO<>'' then Result:=Result+',"min":'+Q(P.MinISO);
 if P.MaxISO<>'' then Result:=Result+',"max":'+Q(P.MaxISO);
 if P.TodayISO<>'' then Result:=Result+',"today":'+Q(P.TodayISO);
 Result:=Result+'}'
end;
function DistinctValuesJson(const D:TRuneIntegratedDistinctValues):string;
begin
 D.Validate;if not D.Present then Bad('absent distinct serialization');
 Result:='{"grouping_id":'+Q(D.GroupingId.Wire)+',"catalog_revision":'+U(D.CatalogRevision)+',"catalog_fingerprint":'+Q(D.CatalogFingerprint)+
  ',"grouping":"flat","allow_include":'+B(D.AllowInclude)+',"allow_exclude":'+B(D.AllowExclude)+',"allow_match_none":'+B(D.AllowMatchNone)+',"max_rules":'+U(D.MaxRules)+'}'
end;
function B1ColumnJson(const Col:TRuneIntegratedFilterColumnProjection;const Key:TRuneTableKey;Active:Boolean;const Summary:string):string;
begin
 Col.Validate(Key,Active,Summary);Result:='{"clear_allowed":'+B(Col.Profile.ClearAllowed)+',"committed":{"kind":'+Q(B1CommittedNames[Col.Kind]);
 if Col.Kind=rifckExact then Result:=Result+',"criterion":'+B1CriterionJson(Col.Criterion);
 Result:=Result+'}';if Col.Profile.HasPolicy then Result:=Result+',"policy":'+B1PolicyJson(Col.Profile.Policy);
 if Col.Profile.DatePicker.Present then Result:=Result+',"date_picker":'+DatePickerJson(Col.Profile.DatePicker);
  if Col.Profile.DistinctValues.Present then Result:=Result+',"distinct_values":'+DistinctValuesJson(Col.Profile.DistinctValues);Result:=Result+'}'
end;
function ReadB1Policy(N:TRuneJsonValue):TRuneIntegratedFilterPolicy;
var E:TRuneIntegratedFilterEditor;M:TRuneHeaderEntryMode;P:TRuneIntegratedFilterEmptyPolicy;
 O:TRuneHeaderOperator;K:TRuneHeaderScalarKind;D:UInt64;A,V:TRuneJsonValue;S:string;I,J:Integer;Found:Boolean;
begin
 Result:=Default(TRuneIntegratedFilterPolicy);Shape(N,jkObject,6);
 S:=Text(N,'editor');Found:=False;for E:=rifeText to High(E) do if S=B1EditorNames[E] then begin Result.Editor:=E;Found:=True;Break end;
 if not Found then Bad('B1 editor');
 A:=Field(N,'operators');Shape(A,jkArray);if A.Count>Ord(High(O))+1 then Bad('B1 operator count');J:=-1;
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkString);O:=B1Operator(V.Text);if Ord(O)<=J then Bad('B1 operator order');J:=Ord(O);Include(Result.Operators,O) end;
 A:=Field(N,'value_kinds');Shape(A,jkArray);if A.Count>Ord(High(K))+1 then Bad('B1 kind count');J:=-1;
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkString);K:=B1Kind(V.Text);if Ord(K)<=J then Bad('B1 kind order');J:=Ord(K);Include(Result.ValueKinds,K) end;
 S:=Text(N,'entry_mode');Found:=False;for M:=Low(M) to High(M) do if S=B1EntryNames[M] then begin Result.EntryMode:=M;Found:=True;Break end;
 if not Found then Bad('B1 entry mode');D:=ReadUInt(N,'delay_ms',False);if D>10000 then Bad('B1 delay bound');Result.DelayMs:=Cardinal(D);
 S:=Text(N,'empty_policy');Found:=False;for P:=Low(P) to High(P) do if S=B1EmptyNames[P] then begin Result.EmptyPolicy:=P;Found:=True;Break end;
 if not Found then Bad('B1 empty policy');Result.Validate
end;
function ReadDatePicker(N:TRuneJsonValue):TRuneIntegratedDatePickerPresentation;
var Count:Integer;
 function OptionalText(const Name:string):string;
 var X:TRuneJsonValue;
 begin
  X:=N.Field(Name);Result:='';if X=nil then Exit;Inc(Count);Shape(X,jkString);Result:=X.Text;if Result='' then Bad('empty date picker optional field')
 end;
begin
 Result:=Default(TRuneIntegratedDatePickerPresentation);Shape(N,jkObject);Result.Present:=True;Count:=1;Result.ShowToday:=Flag(N,'show_today');
 Result.LocaleTag:=OptionalText('locale');Result.MinISO:=OptionalText('min');Result.MaxISO:=OptionalText('max');Result.TodayISO:=OptionalText('today');
 Shape(N,jkObject,Count);Result.Validate
end;
function ReadDistinctValues(N:TRuneJsonValue):TRuneIntegratedDistinctValues;
var M:UInt64;
begin
 Result:=Default(TRuneIntegratedDistinctValues);Shape(N,jkObject,8);Result.Present:=True;
 if Text(N,'grouping')<>'flat' then Bad('distinct grouping');Result.GroupingId:=Key(N,'grouping_id');Result.CatalogRevision:=ReadUInt(N,'catalog_revision');Result.CatalogFingerprint:=Text(N,'catalog_fingerprint');
 Result.AllowInclude:=Flag(N,'allow_include');Result.AllowExclude:=Flag(N,'allow_exclude');Result.AllowMatchNone:=Flag(N,'allow_match_none');
 M:=ReadUInt(N,'max_rules');if M>RuneHeaderMaxFacetRules then Bad('facet max rules');Result.MaxRules:=Cardinal(M);Result.Validate
end;
function ReadB1Column(N:TRuneJsonValue;const C:TRuneHeaderColumn):TRuneIntegratedFilterColumnProjection;
var P,V,D,F:TRuneJsonValue;K:string;Count:Integer;
begin
 Result:=Default(TRuneIntegratedFilterColumnProjection);Shape(N,jkObject);P:=N.Field('policy');D:=N.Field('date_picker');F:=N.Field('distinct_values');Result.Profile.HasPolicy:=P<>nil;Count:=2;
 if Result.Profile.HasPolicy then begin Inc(Count);Result.Profile.Policy:=ReadB1Policy(P) end;
 if D<>nil then begin Inc(Count);Result.Profile.DatePicker:=ReadDatePicker(D) end;
  if F<>nil then begin Inc(Count);Result.Profile.DistinctValues:=ReadDistinctValues(F) end;
  Shape(N,jkObject,Count);
 Result.Profile.Column:=C.Key;Result.Profile.ClearAllowed:=Flag(N,'clear_allowed');Result.Summary:=C.FilterSummary;
 V:=Field(N,'committed');Shape(V,jkObject);K:=Text(V,'kind');
 if K='absent' then begin Shape(V,jkObject,1);Result.Kind:=rifckAbsent end
 else if K='opaque' then begin Shape(V,jkObject,1);Result.Kind:=rifckOpaque end
 else if K='exact' then begin Shape(V,jkObject,2);Result.Kind:=rifckExact;Result.Criterion:=ReadB1Criterion(Field(V,'criterion')) end
 else Bad('B1 committed kind');
 Result.Validate(C.Key,C.FilterActive,C.FilterSummary)
end;
function RuneIntegratedB1HeaderJson(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile):string;
var A:TRuneIntegratedFilterColumns;I:Integer;
begin
 Profile.ValidateFor(State);if not Profile.Enabled then Exit(RuneIntegratedHeaderJson(State));
 SetLength(A,Length(State.Columns));for I:=0 to High(A) do A[I]:=ProjectFilterUnchecked(State,Profile,State.Columns[I].Key);
 Result:=BuildIntegratedHeaderJson(State,A,True)
end;
function ReadB1HeaderValue(N:TRuneJsonValue):TRuneIntegratedFilterHeaderProjection;
var A:TRuneJsonValue;I:Integer;
begin
 Result:=Default(TRuneIntegratedFilterHeaderProjection);Shape(N,jkObject,10);if Text(N,'inline_filter_profile')<>'b1' then Bad('B1 profile');
  Result.Base:=ReadProjectedHeader(N,True);A:=Field(N,'columns');SetLength(Result.Columns,A.Count);
  for I:=0 to High(Result.Columns) do Result.Columns[I]:=ReadB1Column(Field(A.Child(I),'inline_filter'),Result.Base.Columns[I]);
  ValidateB1ProjectionText(Result.Base,Result.Columns)
end;
function ReadRuneIntegratedB1Header(const Json:string):TRuneIntegratedFilterHeaderProjection;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadB1HeaderValue(D.Root) finally D.Free end
end;
function RuneIntegratedB1HeaderReadbackMatches(const ActualJson:string;const State:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile):Boolean;
var P:TRuneIntegratedFilterHeaderProjection;
begin
 Profile.ValidateFor(State);if not Profile.Enabled then Bad('B1 profile disabled');
 P:=ReadRuneIntegratedB1Header(ActualJson);
 Result:=BuildIntegratedHeaderJson(P.Base,P.Columns,True)=RuneIntegratedB1HeaderJson(State,Profile)
end;
function RuneIntegratedB1InstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):string;
begin
 if not Profile.Enabled then Bad('B1 profile disabled');Body.ValidateFor(Header);
 if Scope.OwnerIncarnation<>Expected.SourceEpoch then Bad('body source incarnation');
 Result:=Bound('{"op":"install_at","scope":'+Scope.ToJson+',"expected_body":'+Expected.ToJson+
  ',"header":'+RuneIntegratedB1HeaderJson(Header,Profile)+',"body":'+Body.ReplaceJson(Expected)+'}')
end;
function RuneIntegratedB1PublishJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):string;
begin
 if not Profile.Enabled then Bad('B1 profile disabled');Body.ValidateFor(Header);
 Result:=Bound('{"op":"publish_pair","receipt":'+Receipt.ToJson+',"header":'+RuneIntegratedB1HeaderJson(Header,Profile)+
  ',"body":'+Body.ReplaceJson(Receipt.Expected.Body)+'}')
end;
function RuneIntegratedB1MatchesPair(const Readback:TRuneIntegratedReadState;const Scope:TRuneIntegratedScope;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Body:TRuneIntegratedBodyValue):Boolean;
begin
 if not Profile.Enabled then Bad('B1 profile disabled');Body.ValidateFor(Header);
 Result:=Readback.HasPair and not Readback.SourceUncertain and not Readback.Retired and Readback.Scope.Matches(Scope) and
  Readback.Actual.Valid and Readback.Actual.Header.Matches(Header.Stamp) and Readback.Actual.Body.Matches(Readback.BodyStamp) and
  (Readback.ProjectedHeader=RuneIntegratedB1HeaderJson(Header,Profile)) and Readback.Body.SameContent(Body)
end;
function RuneIntegratedB1OwnerContentCurrent(const Retained,Fresh:TRuneHeaderSnapshot;
 const RetainedProfile,FreshProfile:TRuneIntegratedFilterProfile;
 const RetainedBody,FreshBody:TRuneIntegratedBodyValue):Boolean;
begin
 RetainedProfile.ValidateFor(Retained);FreshProfile.ValidateFor(Fresh);
 if not RetainedProfile.Enabled or not FreshProfile.Enabled then Exit(False);
 RetainedBody.ValidateFor(Retained);FreshBody.ValidateFor(Fresh);
 Result:=Retained.SameState(Fresh) and
  (RuneIntegratedB1HeaderJson(Retained,RetainedProfile)=RuneIntegratedB1HeaderJson(Fresh,FreshProfile)) and
  RetainedBody.SameContent(FreshBody)
end;
function RuneIntegratedB1ExecutionMatches(const Readback:TRuneIntegratedReadState;
 const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Receipt:TRuneIntegratedReceipt;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):Boolean;
begin
 Result:=Receipt.Valid and (Receipt.Action.Kind in [rhaApplyFilter,rhaClearFilter]) and Receipt.Scope.Matches(Scope) and
  Receipt.Expected.Matches(Pair) and Readback.Actual.Matches(Pair) and not Readback.Enabled and
  (Readback.Transaction.Phase=ritExecuting) and not Readback.Transaction.HasEffect and not Readback.Transaction.HasView and
  not Readback.Transaction.HasActual and Readback.Transaction.MatchesReceipt(Receipt) and
  RuneIntegratedB1MatchesPair(Readback,Scope,Header,Profile,Body)
end;
function B1SameKeys(const A,B:TRuneHeaderKeys):Boolean;
var I:Integer;
begin Result:=Length(A)=Length(B);if Result then for I:=0 to High(A) do if not A[I].Matches(B[I]) then Exit(False) end;
function B1SameSort(const A,B:TRuneHeaderSortTerms):Boolean;
var I:Integer;
begin Result:=Length(A)=Length(B);if Result then for I:=0 to High(A) do if not A[I].Column.Matches(B[I].Column) or (A[I].Descending<>B[I].Descending) then Exit(False) end;
function B1SameColumnFacet(const A,B:TRuneHeaderColumn):Boolean;
begin
 Result:=A.Key.Matches(B.Key) and (A.Caption=B.Caption) and (A.Visible=B.Visible) and (A.Mandatory=B.Mandatory) and
 (A.Eligible=B.Eligible) and (A.Capabilities=B.Capabilities) and (A.HasAssignedWidth=B.HasAssignedWidth) and
 (A.AssignedWidth=B.AssignedWidth) and (A.EffectiveWidth=B.EffectiveWidth) and (A.MinWidth=B.MinWidth) and (A.MaxWidth=B.MaxWidth) and
 (A.Operators=B.Operators) and (A.ValueKinds=B.ValueKinds) and (A.EntryMode=B.EntryMode) and (A.DelayMs=B.DelayMs) and
 (A.ChoiceImmediate=B.ChoiceImmediate)
end;
procedure B1Facets(const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 out ColumnsChanged,FiltersChanged,OrderChanged,ChoicesChanged:Boolean);
var I,J,K,L:Integer;OldP,NewP:TRuneIntegratedFilterColumnProjection;
begin
 BeforeProfile.ValidateFor(Before);AfterProfile.ValidateFor(After);
 if not BeforeProfile.Enabled or not AfterProfile.Enabled then Bad('B1 cannot switch live profile');
 ColumnsChanged:=(Length(Before.Columns)<>Length(After.Columns)) or (Before.AllowZeroVisible<>After.AllowZeroVisible) or
  (Before.AllowMultiSort<>After.AllowMultiSort) or (Length(Before.Presets)<>Length(After.Presets)) or not B1SameKeys(Before.VisibleOrder,After.VisibleOrder);
 if Length(Before.Presets)=Length(After.Presets) then for I:=0 to High(Before.Presets) do
  if not Before.Presets[I].Key.Matches(After.Presets[I].Key) or (Before.Presets[I].Caption<>After.Presets[I].Caption) or
   (Before.Presets[I].Enabled<>After.Presets[I].Enabled) then ColumnsChanged:=True;
 OrderChanged:=not B1SameSort(Before.Sort,After.Sort);ChoicesChanged:=False;
 FiltersChanged:=Before.OpaqueOwnerSummary<>After.OpaqueOwnerSummary; // never count alone
 for I:=0 to High(Before.Columns) do begin
  OldP:=ProjectFilterUnchecked(Before,BeforeProfile,Before.Columns[I].Key);J:=After.ColumnIndex(Before.Columns[I].Key);
  if J<0 then begin ColumnsChanged:=True;FiltersChanged:=FiltersChanged or (OldP.Kind<>rifckAbsent);ChoicesChanged:=ChoicesChanged or OldP.Profile.DistinctValues.Present;Continue end;
  NewP:=ProjectFilterUnchecked(After,AfterProfile,After.Columns[J].Key);
  ColumnsChanged:=ColumnsChanged or (I<>J) or not B1SameColumnFacet(Before.Columns[I],After.Columns[J]) or not OldP.Profile.MatchesColumns(NewP.Profile);
   OldP.Profile.DistinctValues.ValidateChoiceSuccessor(NewP.Profile.DistinctValues);
   ChoicesChanged:=ChoicesChanged or not OldP.Profile.MatchesChoices(NewP.Profile);
  FiltersChanged:=FiltersChanged or (OldP.Kind<>NewP.Kind) or (OldP.Summary<>NewP.Summary) or
   ((OldP.Kind=rifckExact) and not OldP.Criterion.Matches(NewP.Criterion));
  K:=B1CriterionIndex(Before,Before.Columns[I].Key);L:=B1CriterionIndex(After,After.Columns[J].Key);
  if (K<0)<>(L<0) then FiltersChanged:=True
  else if (K>=0) and not Before.Criteria[K].Matches(After.Criteria[L]) then FiltersChanged:=True
 end;
 for I:=0 to High(After.Columns) do if Before.ColumnIndex(After.Columns[I].Key)<0 then begin
  ColumnsChanged:=True;NewP:=ProjectFilterUnchecked(After,AfterProfile,After.Columns[I].Key);FiltersChanged:=FiltersChanged or (NewP.Kind<>rifckAbsent);ChoicesChanged:=ChoicesChanged or NewP.Profile.DistinctValues.Present
 end
end;
procedure ValidateRuneIntegratedB1HeaderTransition(const Before,After:TRuneHeaderSnapshot;
 const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile);
var C,F,O,QChanged:Boolean;
begin
 B1Facets(Before,After,BeforeProfile,AfterProfile,C,F,O,QChanged);
 if (After.Stamp.Source<>Before.Stamp.Source) or (After.Stamp.Columns<Before.Stamp.Columns) or
  (After.Stamp.Filters<Before.Stamp.Filters) or (After.Stamp.Order<Before.Stamp.Order) or (After.Stamp.Choices<Before.Stamp.Choices) or
  (C and (After.Stamp.Columns=Before.Stamp.Columns)) or (F and (After.Stamp.Filters=Before.Stamp.Filters)) or
  (O and (After.Stamp.Order=Before.Stamp.Order)) or (QChanged and (After.Stamp.Choices=Before.Stamp.Choices)) then Bad('B1 unversioned/stale header facet')
end;
procedure ValidateRuneIntegratedFilterCommitContent(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const ActualValue:TRuneIntegratedBodyValue);
var I,K,L:Integer;OldP,NewP:TRuneIntegratedFilterColumnProjection;C,F,O,QChanged:Boolean;
begin
 ValidateRuneIntegratedFilterAction(Action,Before,BeforeProfile);
 ValidateRuneIntegratedB1HeaderTransition(Before,After,BeforeProfile,AfterProfile);
 B1Facets(Before,After,BeforeProfile,AfterProfile,C,F,O,QChanged);
 if C or O or not F or (After.Stamp.Filters<=Before.Stamp.Filters) or (After.Stamp.Columns<>Before.Stamp.Columns) or
  (After.Stamp.Order<>Before.Stamp.Order) or (QChanged and (After.Stamp.Choices<=Before.Stamp.Choices)) then Bad('B1 unrelated committed facet');
 for I:=0 to High(Before.Columns) do begin
  OldP:=ProjectFilterUnchecked(Before,BeforeProfile,Before.Columns[I].Key);NewP:=ProjectFilterUnchecked(After,AfterProfile,Before.Columns[I].Key);
  if Before.Columns[I].Key.Matches(Action.Column) then begin
   if Action.Kind=rhaApplyFilter then begin
    if (NewP.Kind<>rifckExact) or not NewP.Criterion.Matches(Action.Criterion) or
     ((OldP.Kind=rifckExact) and OldP.Criterion.Matches(Action.Criterion)) then Bad('B1 committed criterion mismatch/no-op')
   end else if NewP.Kind<>rifckAbsent then Bad('B1 committed clear mismatch')
  end else begin
   if (OldP.Kind<>NewP.Kind) or (OldP.Summary<>NewP.Summary) or
    ((OldP.Kind=rifckExact) and not OldP.Criterion.Matches(NewP.Criterion)) then Bad('B1 unrelated projected criterion');
   K:=B1CriterionIndex(Before,Before.Columns[I].Key);L:=B1CriterionIndex(After,Before.Columns[I].Key);
   if (K<0)<>(L<0) then Bad('B1 unrelated owner criterion presence');
   if (K>=0) and not Before.Criteria[K].Matches(After.Criteria[L]) then Bad('B1 unrelated owner criterion')
  end
 end;
 ActualValue.ValidateFor(After);
 if (Action.Kind=rhaApplyFilter) and (Action.Criterion.OperatorKind=rhoFacetSet) and
  (Action.Criterion.Facet.Mode=rhfmMatchNone) and (After.SourceTotal<>0) then Bad('facet match-none logical result')
end;
procedure ValidateRuneIntegratedFilterCommit(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const PriorBody,ActualBody:TRuneIntegratedBodyStamp;const ActualValue:TRuneIntegratedBodyValue);
begin
 ValidateRuneIntegratedFilterCommitContent(Action,Before,After,BeforeProfile,AfterProfile,ActualValue);
 if not ActualBody.SuccessorOf(PriorBody) then Bad('B1 actual body successor')
end;
procedure ValidateRuneIntegratedFilterUnchangedContent(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const PriorValue,ActualValue:TRuneIntegratedBodyValue);
var P:TRuneIntegratedFilterColumnProjection;
begin
 ValidateRuneIntegratedFilterAction(Action,Before,BeforeProfile);
 if Action.Kind<>rhaApplyFilter then Bad('B1 unchanged cannot prove clear');
 P:=ProjectFilterUnchecked(Before,BeforeProfile,Action.Column);
 if (P.Kind<>rifckExact) or not P.Criterion.Matches(Action.Criterion) then Bad('B1 unchanged request differs from exact committed criterion');
 AfterProfile.ValidateFor(After);
 if not AfterProfile.Enabled or not Before.SameState(After) or
  (RuneIntegratedB1HeaderJson(Before,BeforeProfile)<>RuneIntegratedB1HeaderJson(After,AfterProfile)) then Bad('B1 unchanged header/profile mismatch');
 PriorValue.ValidateFor(Before);ActualValue.ValidateFor(After);
 if not PriorValue.SameContent(ActualValue) then Bad('B1 unchanged body content mismatch')
end;
procedure ValidateRuneIntegratedFilterUnchanged(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const PriorBody,ActualBody:TRuneIntegratedBodyStamp;const PriorValue,ActualValue:TRuneIntegratedBodyValue);
begin
 ValidateRuneIntegratedFilterUnchangedContent(Action,Before,After,BeforeProfile,AfterProfile,PriorValue,ActualValue);
 if not ActualBody.SuccessorOf(PriorBody) then Bad('B1 unchanged actual body successor')
end;

// C1 typed detail transport is deliberately separate from all depth-zero
// root Scope/Receipt/Publication parsers above. No child is an owner writer.
function DetailKeyValid(const Value:string):Boolean;
var C:WideChar;N:Integer;NonSpace:Boolean;
begin
 Result:=False;if (Value='') or (Length(Value)>256) then Exit;NonSpace:=False;
 for C in Value do begin
  N:=Ord(C);if (N<32) or ((N>=127) and (N<=159)) then Exit;
  if not ((N=32) or (N=$A0) or (N=$1680) or ((N>=$2000) and (N<=$200A)) or
    (N=$2028) or (N=$2029) or (N=$202F) or (N=$205F) or (N=$3000)) then NonSpace:=True
 end;
 if not NonSpace then Exit;
 try Result:=Length(WireEncode(Value))<=256 except on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedDetailRelation.Valid:Boolean;
begin Result:=DetailKeyValid(Occurrence) and DetailKeyValid(Slot) and (Revision<>0) end;
function TRuneIntegratedDetailRelation.Matches(const Other:TRuneIntegratedDetailRelation):Boolean;
begin Result:=Valid and Other.Valid and (Occurrence=Other.Occurrence) and (Slot=Other.Slot) and (Revision=Other.Revision) end;
function TRuneIntegratedDetailInstance.Valid:Boolean;
begin Result:=DetailKeyValid(Root) and DetailKeyValid(MasterOccurrence) and DetailKeyValid(Relation) end;
function TRuneIntegratedDetailInstance.Matches(const Other:TRuneIntegratedDetailInstance):Boolean;
begin Result:=Valid and Other.Valid and (Root=Other.Root) and (MasterOccurrence=Other.MasterOccurrence) and (Relation=Other.Relation) end;
function TRuneIntegratedDetailInstance.ToJson:string;
begin if not Valid then Bad('detail depth-one instance');Result:='{"root":'+Q(Root)+',"path":[{"master_occurrence":'+Q(MasterOccurrence)+',"relation":'+Q(Relation)+'}]}' end;
function TRuneIntegratedDetailLoadToken.Valid:Boolean;
begin
 Result:=Parent.Valid and ParentPair.Valid and Instance.Valid and (Parent.Root=Instance.Root) and
  (ParentPair.Body.SourceEpoch=Parent.OwnerIncarnation) and (RelationRevision<>0) and (RegistryIncarnation<>0) and (Nonce<>0)
end;
function TRuneIntegratedDetailLoadToken.Matches(const Other:TRuneIntegratedDetailLoadToken):Boolean;
begin
 Result:=Valid and Other.Valid and Parent.Matches(Other.Parent) and ParentPair.Matches(Other.ParentPair) and
  Instance.Matches(Other.Instance) and (RelationRevision=Other.RelationRevision) and
  (RegistryIncarnation=Other.RegistryIncarnation) and (Nonce=Other.Nonce)
end;
function TRuneIntegratedDetailLoadToken.MatchesBinding(const RootScope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;
 Incarnation:UInt64;const Relations:TRuneIntegratedDetailRelations):Boolean;
var R:TRuneIntegratedDetailRelation;
begin
 Result:=False;if not Valid or not Parent.Matches(RootScope) or not ParentPair.Matches(Pair) or (RegistryIncarnation<>Incarnation) then Exit;
 for R in Relations do if R.Valid and (R.Occurrence=Instance.MasterOccurrence) and (R.Slot=Instance.Relation) and
  (R.Revision=RelationRevision) then Exit(True)
end;
function TRuneIntegratedDetailLoadToken.ToJson:string;
begin
 if not Valid then Bad('detail load token');Result:='{"parent":'+Parent.ToJson+',"parent_pair":'+ParentPair.ToJson+
  ',"instance":'+Instance.ToJson+',"relation_revision":'+U(RelationRevision)+',"registry_incarnation":'+U(RegistryIncarnation)+',"nonce":'+U(Nonce)+'}'
end;
function TRuneIntegratedDetailScope.Valid:Boolean;
begin Result:=Instance.Valid and (Lease<>0) and (OwnerIncarnation<>0) and (Attachment<>0) and (DocumentGeneration<>0) end;
function TRuneIntegratedDetailScope.Matches(const Other:TRuneIntegratedDetailScope):Boolean;
begin
 Result:=Valid and Other.Valid and Instance.Matches(Other.Instance) and (Lease=Other.Lease) and (OwnerIncarnation=Other.OwnerIncarnation) and
  (Attachment=Other.Attachment) and (DocumentGeneration=Other.DocumentGeneration)
end;
function TRuneIntegratedDetailScope.MatchesToken(const Token:TRuneIntegratedDetailLoadToken):Boolean;
begin
 Result:=Valid and Token.Valid and Instance.Matches(Token.Instance) and (Attachment=Token.Parent.Attachment) and
  (DocumentGeneration=Token.Parent.DocumentGeneration)
end;
function TRuneIntegratedDetailScope.ToJson:string;
begin
 if not Valid then Bad('detail child scope');Result:='{"instance":'+Instance.ToJson+',"lease":'+U(Lease)+',"owner_incarnation":'+U(OwnerIncarnation)+
  ',"attachment":'+U(Attachment)+',"document_generation":'+U(DocumentGeneration)+'}'
end;
function TRuneIntegratedDetailPublicationId.Valid:Boolean;
begin Result:=(Serial<>0) and Scope.Valid and PriorBody.Valid and Actual.Valid and (Actual.Body.SourceEpoch=Scope.OwnerIncarnation) and Actual.Body.SuccessorOf(PriorBody) end;
function TRuneIntegratedDetailPublicationId.Matches(const Other:TRuneIntegratedDetailPublicationId):Boolean;
begin Result:=Valid and Other.Valid and (Serial=Other.Serial) and Scope.Matches(Other.Scope) and PriorBody.Matches(Other.PriorBody) and Actual.Matches(Other.Actual) end;
function TRuneIntegratedDetailPublicationId.MatchesToken(const Token:TRuneIntegratedDetailLoadToken):Boolean;
begin Result:=Valid and Scope.MatchesToken(Token) end;
function TRuneIntegratedDetailPublicationId.ToJson:string;
begin
 if not Valid then Bad('detail install publication');Result:='{"serial":'+U(Serial)+',"kind":"install","scope":'+Scope.ToJson+
  ',"prior":{"header":null,"body":'+PriorBody.ToJson+'},"actual":'+Actual.ToJson+'}'
end;
function TRuneIntegratedDetailTerminal.Valid:Boolean;
begin
 Result:=Token.Valid and (Ord(Kind)>=Ord(Low(TRuneIntegratedDetailTerminalKind))) and (Ord(Kind)<=Ord(High(TRuneIntegratedDetailTerminalKind))) and
  (HasPublication=(Kind in [ridtDiscarded,ridtCollapsed])) and (not HasPublication or Publication.MatchesToken(Token))
end;
function TRuneIntegratedDetailTerminal.Matches(const Other:TRuneIntegratedDetailTerminal):Boolean;
begin Result:=Valid and Other.Valid and Token.Matches(Other.Token) and (Kind=Other.Kind) and (HasPublication=Other.HasPublication) and
 (not HasPublication or Publication.Matches(Other.Publication)) end;
function TRuneIntegratedDetailTerminal.ToJson:string;
const Names:array[TRuneIntegratedDetailTerminalKind]of string=('cancelled','rejected','discarded','collapsed');
var P:string;
begin
 if not Valid then Bad('detail terminal identity');P:='null';if HasPublication then P:=Publication.ToJson;
 Result:='{"token":'+Token.ToJson+',"kind":'+Q(Names[Kind])+',"publication":'+P+'}'
end;
function TRuneIntegratedDetailRegistryRead.MatchesBinding(const RootScope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
begin Result:=Enabled and Scope.Matches(RootScope) and ParentPair.Valid and ParentPair.Matches(Pair) and (RegistryIncarnation<>0) end;
function TRuneIntegratedDetailRegistryRead.MatchesPending(const Token:TRuneIntegratedDetailLoadToken):Boolean;
begin Result:=MatchesBinding(Token.Parent,Token.ParentPair) and (RegistryIncarnation=Token.RegistryIncarnation) and HasPending and Pending.Matches(Token) end;
function TRuneIntegratedDetailRegistryRead.MatchesMounted(const Token:TRuneIntegratedDetailLoadToken):Boolean;
begin Result:=MatchesBinding(Token.Parent,Token.ParentPair) and (RegistryIncarnation=Token.RegistryIncarnation) and HasMounted and Mounted.Matches(Token) end;
function TRuneIntegratedDetailRegistryRead.MatchesTerminal(const Token:TRuneIntegratedDetailLoadToken):Boolean;
begin Result:=Enabled and Scope.Matches(Token.Parent) and HasTerminal and Terminal.Valid and Terminal.Token.Matches(Token) end;
function TRuneIntegratedDetailChildRead.MatchesResolved(const Token:TRuneIntegratedDetailLoadToken;
 const Header:TRuneHeaderSnapshot;const ExpectedBody:TRuneIntegratedBodyValue):Boolean;
begin
 ValidateRuneIntegratedDetailBody(Header,ExpectedBody);
 Result:=HasPair and not SourceUncertain and not Retired and Scope.MatchesToken(Token) and
  (PublicationPhase in [rippPendingAdoption,rippAdopted]) and Publication.MatchesToken(Token) and
  Publication.Scope.Matches(Scope) and Publication.Actual.Matches(Actual) and Actual.Body.Matches(BodyStamp) and
  Actual.Header.Matches(Header.Stamp) and (ProjectedHeader=RuneIntegratedHeaderJson(Header)) and Body.SameContent(ExpectedBody)
end;

procedure ValidateRuneIntegratedDetailRelations(const Relations:TRuneIntegratedDetailRelations;const ParentBody:TRuneIntegratedBodyValue);
var Rows,Seen:TDictionary<string,Boolean>;I:Integer;R:TRuneIntegratedDetailRelation;K:string;
begin
 if (Length(Relations)>4096) or (Length(ParentBody.Data.Rows)>4096) then Bad('detail relation bound');
 Rows:=TDictionary<string,Boolean>.Create;try Seen:=TDictionary<string,Boolean>.Create;try
  for I:=0 to High(ParentBody.Data.Rows) do begin K:=ParentBody.Data.Rows[I].Key.Wire;
   if not DetailKeyValid(K) or Rows.ContainsKey(K) then Bad('parent occurrence identity');Rows.Add(K,True) end;
  for R in Relations do begin
   if not R.Valid or not Rows.ContainsKey(R.Occurrence) or Seen.ContainsKey(R.Occurrence) then Bad('detail relation must identify one actual displayed occurrence');
   Seen.Add(R.Occurrence,True)
  end
 finally Seen.Free end finally Rows.Free end
end;
procedure ValidateRuneIntegratedDetailBody(const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue);
var C:TRuneHeaderColumn;
begin
 Body.ValidateFor(Header);
 if (Length(Header.Criteria)<>0) or (Length(Header.Presets)<>0) or (Header.AllowMultiSort<>(Length(Header.Sort)>1)) then Bad('read-only detail criteria, presets or sort projection');
 for C in Header.Columns do if C.Eligible or (C.Capabilities<>[]) then Bad('read-only detail mutable header capability')
end;
function DetailRequest(const S:string):string;
begin Result:=Bound('{"op":"detail","detail":'+S+'}') end;
function RuneIntegratedDetailCatalogueJson(Op:TRuneIntegratedDetailCatalogueOp;const Scope:TRuneIntegratedScope;
 const Pair:TRuneIntegratedPairStamp;const Relations:TRuneIntegratedDetailRelations;const ParentBody:TRuneIntegratedBodyValue):string;
const Names:array[TRuneIntegratedDetailCatalogueOp]of string=('enable','rebind');
var J:TRuneJsonBuilder;I:Integer;R:TRuneIntegratedDetailRelation;
begin
 ValidateRuneIntegratedDetailRelations(Relations,ParentBody);
 if not Scope.Valid or not DetailKeyValid(Scope.Root) or not Pair.Valid or (Pair.Body.SourceEpoch<>Scope.OwnerIncarnation) then Bad('detail catalogue parent scope');
 J:=TRuneJsonBuilder.Create;try J.Append('{"kind":'+Q(Names[Op])+',"scope":'+Scope.ToJson+',"expected":'+Pair.ToJson+',"relations":[');
 for I:=0 to High(Relations) do begin if I>0 then J.Append(',');R:=Relations[I];
  J.Append('{"occurrence":'+Q(R.Occurrence)+',"slot":'+Q(R.Slot)+',"revision":'+U(R.Revision)+'}') end;
 J.Append(']}');Result:=DetailRequest(J.Value) finally J.Free end
end;
function RuneIntegratedDetailStateJson(const Scope:TRuneIntegratedScope):string;
begin Result:=DetailRequest('{"kind":"state","scope":'+Scope.ToJson+'}') end;
function RuneIntegratedDetailTokenJson(Op:TRuneIntegratedDetailTokenOp;const Token:TRuneIntegratedDetailLoadToken):string;
const Names:array[TRuneIntegratedDetailTokenOp]of string=('child','cancel');
begin Result:=DetailRequest('{"kind":'+Q(Names[Op])+',"token":'+Token.ToJson+'}') end;
function RuneIntegratedDetailResolveJson(const Token:TRuneIntegratedDetailLoadToken;const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
var S:string;
begin
 ValidateRuneIntegratedDetailBody(Header,Body);S:=RuneTableCellDataJson(Body.Data,Default(TRuneTableKey),Default(TRuneTableKey),False);
 if Body.Presentation.Present then S:=Bound(Copy(S,1,Length(S)-1)+',"presentation":'+Body.Presentation.ToJson+'}');
 Result:=DetailRequest('{"kind":"resolve","token":'+Token.ToJson+',"header":'+RuneIntegratedHeaderJson(Header)+',"snapshot":'+S+'}')
end;
function RuneIntegratedDetailPublicationJson(Op:TRuneIntegratedDetailPublicationOp;const Token:TRuneIntegratedDetailLoadToken;
 const Publication:TRuneIntegratedDetailPublicationId):string;
const Names:array[TRuneIntegratedDetailPublicationOp]of string=('adopt','discard');
begin
 if not Publication.MatchesToken(Token) then Bad('foreign detail publication');
 Result:=DetailRequest('{"kind":'+Q(Names[Op])+',"token":'+Token.ToJson+',"publication":'+Publication.ToJson+'}')
end;
function RuneIntegratedDetailCollapseJson(const Token:TRuneIntegratedDetailLoadToken;const Scope:TRuneIntegratedDetailScope;const Actual:TRuneIntegratedPairStamp):string;
begin
 if not Scope.MatchesToken(Token) or not Actual.Valid or (Actual.Body.SourceEpoch<>Scope.OwnerIncarnation) then Bad('foreign detail collapse');
 Result:=DetailRequest('{"kind":"collapse","token":'+Token.ToJson+',"scope":'+Scope.ToJson+',"expected":'+Actual.ToJson+'}')
end;
function RuneIntegratedDetailAckJson(const Terminal:TRuneIntegratedDetailTerminal):string;
begin Result:=DetailRequest('{"kind":"ack","terminal":'+Terminal.ToJson+'}') end;
function RuneIntegratedDetailDisableJson(const Scope:TRuneIntegratedScope):string;
begin Result:=DetailRequest('{"kind":"disable","scope":'+Scope.ToJson+'}') end;

function ReadDetailInstance(N:TRuneJsonValue):TRuneIntegratedDetailInstance;
var P,V:TRuneJsonValue;
begin
 Shape(N,jkObject,2);Result.Root:=Text(N,'root');P:=Field(N,'path');Shape(P,jkArray,1);V:=P.Child(0);Shape(V,jkObject,2);
 Result.MasterOccurrence:=Text(V,'master_occurrence');Result.Relation:=Text(V,'relation');if not Result.Valid then Bad('detail instance')
end;
function ReadDetailToken(N:TRuneJsonValue):TRuneIntegratedDetailLoadToken;
begin
 Shape(N,jkObject,6);Result.Parent:=ReadScope(Field(N,'parent'));Result.ParentPair:=ReadPair(Field(N,'parent_pair'));
 Result.Instance:=ReadDetailInstance(Field(N,'instance'));Result.RelationRevision:=ReadUInt(N,'relation_revision');
 Result.RegistryIncarnation:=ReadUInt(N,'registry_incarnation');Result.Nonce:=ReadUInt(N,'nonce');if not Result.Valid then Bad('detail token')
end;
function ReadDetailScope(N:TRuneJsonValue):TRuneIntegratedDetailScope;
begin
 Shape(N,jkObject,5);Result.Instance:=ReadDetailInstance(Field(N,'instance'));Result.Lease:=ReadUInt(N,'lease');Result.OwnerIncarnation:=ReadUInt(N,'owner_incarnation');
 Result.Attachment:=ReadUInt(N,'attachment');Result.DocumentGeneration:=ReadUInt(N,'document_generation');if not Result.Valid then Bad('detail scope')
end;
function ReadDetailPublication(N:TRuneJsonValue):TRuneIntegratedDetailPublicationId;
var V:TRuneJsonValue;
begin
 Shape(N,jkObject,5);Result.Serial:=ReadUInt(N,'serial');if Text(N,'kind')<>'install' then Bad('detail install-only publication');
 Result.Scope:=ReadDetailScope(Field(N,'scope'));V:=Field(N,'prior');Shape(V,jkObject,2);Shape(Field(V,'header'),jkNull);
 Result.PriorBody:=ReadBodyStamp(Field(V,'body'));Result.Actual:=ReadPair(Field(N,'actual'));if not Result.Valid then Bad('detail publication')
end;
function ReadDetailTerminal(N:TRuneJsonValue):TRuneIntegratedDetailTerminal;
var K:string;V:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedDetailTerminal);Shape(N,jkObject,3);Result.Token:=ReadDetailToken(Field(N,'token'));K:=Text(N,'kind');
 if K='cancelled' then Result.Kind:=ridtCancelled else if K='rejected' then Result.Kind:=ridtRejected
 else if K='discarded' then Result.Kind:=ridtDiscarded else if K='collapsed' then Result.Kind:=ridtCollapsed else Bad('detail terminal kind');
 V:=Field(N,'publication');Result.HasPublication:=V.Kind<>jkNull;if Result.HasPublication then Result.Publication:=ReadDetailPublication(V);
 if not Result.Valid then Bad('detail terminal identity')
end;
function ReadRuneIntegratedDetailToken(const Json:string):TRuneIntegratedDetailLoadToken;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadDetailToken(D.Root) finally D.Free end end;
function ReadRuneIntegratedDetailTokenValue(N:TRuneJsonValue):TRuneIntegratedDetailLoadToken;
begin Result:=ReadDetailToken(N) end;
function ReadRuneIntegratedDetailTerminal(const Json:string):TRuneIntegratedDetailTerminal;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadDetailTerminal(D.Root) finally D.Free end end;
function ReadRuneIntegratedDetailTerminalValue(N:TRuneJsonValue):TRuneIntegratedDetailTerminal;
begin Result:=ReadDetailTerminal(N) end;
function ReadRuneIntegratedRootScopeValue(N:TRuneJsonValue):TRuneIntegratedScope;
begin Result:=ReadScope(N);if not Result.Valid then Bad('root scope') end;
function ReadRuneIntegratedDetailRegistry(const Json:string):TRuneIntegratedDetailRegistryRead;
var D:TRuneBindingJson;N,P,I,Pending,Mounted,Terminal:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedDetailRegistryRead);D:=TRuneBindingJson.Create(Bound(Json));try
 N:=D.Root;Shape(N,jkObject,7);Result.Scope:=ReadScope(Field(N,'scope'));if not Result.Scope.Valid or not DetailKeyValid(Result.Scope.Root) then Bad('detail registry root');
 Result.Enabled:=Flag(N,'enabled');P:=Field(N,'parent_pair');I:=Field(N,'registry_incarnation');Pending:=Field(N,'pending');Mounted:=Field(N,'mounted');Terminal:=Field(N,'terminal');
 if not Result.Enabled then begin Shape(P,jkNull);Shape(I,jkNull);Shape(Pending,jkNull);Shape(Mounted,jkNull);Shape(Terminal,jkNull);Exit end;
 Result.ParentPair:=ReadPair(P);Result.RegistryIncarnation:=ReadUInt(N,'registry_incarnation');
 if (Result.RegistryIncarnation=0) or not Result.ParentPair.Valid or (Result.ParentPair.Body.SourceEpoch<>Result.Scope.OwnerIncarnation) then Bad('detail registry parent pair or incarnation');
 Result.HasPending:=Pending.Kind<>jkNull;Result.HasMounted:=Mounted.Kind<>jkNull;Result.HasTerminal:=Terminal.Kind<>jkNull;
 if Result.HasPending and Result.HasMounted then Bad('two active detail tokens');
 if Result.HasPending then begin Result.Pending:=ReadDetailToken(Pending);if not Result.MatchesPending(Result.Pending) then Bad('foreign detail pending') end;
 if Result.HasMounted then begin Result.Mounted:=ReadDetailToken(Mounted);if not Result.MatchesMounted(Result.Mounted) then Bad('foreign detail mounted') end;
 if Result.HasTerminal then begin
  Shape(Terminal,jkObject,2);Result.Terminal:=ReadDetailTerminal(Field(Terminal,'identity'));Result.TerminalAcknowledged:=Flag(Terminal,'acknowledged');
  if not Result.Terminal.Token.Parent.Matches(Result.Scope) or (Result.Terminal.Token.RegistryIncarnation<>Result.RegistryIncarnation) then Bad('foreign detail terminal');
  if not Result.TerminalAcknowledged then begin
   if Result.HasPending or Result.HasMounted or not Result.Terminal.Token.ParentPair.Matches(Result.ParentPair) then Bad('unresolved detail terminal overlap')
  end else begin
   if (Result.HasPending and Result.Pending.Matches(Result.Terminal.Token)) or (Result.HasMounted and Result.Mounted.Matches(Result.Terminal.Token)) then Bad('reused terminal load token')
  end
 end
 finally D.Free end
end;
function ReadRuneIntegratedDetailChild(const Json:string):TRuneIntegratedDetailChildRead;
var D:TRuneBindingJson;N,V,H,A,P:TRuneJsonValue;Projected:TRuneHeaderSnapshot;K:string;
begin
 Result:=Default(TRuneIntegratedDetailChildRead);D:=TRuneBindingJson.Create(Bound(Json));try N:=D.Root;Shape(N,jkObject,11);
 Result.Scope:=ReadDetailScope(Field(N,'scope'));Result.BodyStamp:=ReadBodyStamp(Field(N,'body'));
 if not Result.BodyStamp.Valid or (Result.BodyStamp.SourceEpoch<>Result.Scope.OwnerIncarnation) then Bad('detail child body scope');
 Result.SourceUncertain:=Flag(N,'source_uncertain');Result.Retired:=Flag(N,'retired');
 if Flag(N,'presented') or Flag(N,'enabled') then Bad('detail child input authority');Shape(Field(N,'transaction'),jkNull);
 V:=Field(N,'actual');H:=Field(N,'header');A:=Field(N,'body_value');P:=Field(N,'publication');Result.HasPair:=V.Kind<>jkNull;
 if Result.HasPair then begin
  Result.Actual:=ReadPair(V);Projected:=ReadProjectedHeader(H);Result.Body:=ReadBody(A);ValidateRuneIntegratedDetailBody(Projected,Result.Body);
  Result.ProjectedHeader:=RuneIntegratedHeaderJson(Projected);
  if not Result.Actual.Valid or not Result.Actual.Header.Matches(Projected.Stamp) or not Result.Actual.Body.Matches(Result.BodyStamp) then Bad('detail child exact pair');
  Shape(P,jkObject,2);Result.Publication:=ReadDetailPublication(Field(P,'identity'));K:=Text(P,'phase');
  if K='pending_adoption' then Result.PublicationPhase:=rippPendingAdoption else if K='adopted' then Result.PublicationPhase:=rippAdopted
  else if K='retired' then Result.PublicationPhase:=rippRetired else Bad('detail child publication phase');
  if not Result.Publication.Scope.Matches(Result.Scope) or not Result.Publication.Actual.Matches(Result.Actual) then Bad('detail child publication pair');
  if Result.Retired and (Result.PublicationPhase<>rippRetired) then Bad('detail child retirement mismatch')
 end else begin Shape(H,jkNull);Shape(A,jkNull);Shape(P,jkNull) end
 finally D.Free end
end;
function RuneIntegratedDetailMayReadProvider(const Token:TRuneIntegratedDetailLoadToken;
 const State:TRuneIntegratedDetailRegistryRead;const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;
 Registry:UInt64;const Relations:TRuneIntegratedDetailRelations;AlreadyRead,CloseRequested:Boolean):Boolean;
begin Result:=not AlreadyRead and not CloseRequested and Token.MatchesBinding(Scope,Pair,Registry,Relations) and State.MatchesPending(Token) end;
function RuneIntegratedDetailMayAcceptTerminal(const Terminal:TRuneIntegratedDetailTerminal;
 const Token:TRuneIntegratedDetailLoadToken;const KnownPublication:TRuneIntegratedDetailPublicationId;
 ResolveAttempted,AdoptAttempted,CollapseAttempted:Boolean):Boolean;
begin
 Result:=Terminal.Valid and Terminal.Token.Matches(Token);if not Result then Exit;
 if Terminal.HasPublication then Result:=ResolveAttempted and (not KnownPublication.Valid or KnownPublication.Matches(Terminal.Publication)) and
  ((Terminal.Kind<>ridtCollapsed) or AdoptAttempted or CollapseAttempted)
 else Result:=not KnownPublication.Valid
end;
function RuneIntegratedDetailTerminalAcknowledged(const State:TRuneIntegratedDetailRegistryRead;
 const Terminal:TRuneIntegratedDetailTerminal;AckAttempted:Boolean):Boolean;
begin Result:=AckAttempted and Terminal.Valid and State.MatchesTerminal(Terminal.Token) and State.Terminal.Matches(Terminal) and State.TerminalAcknowledged end;
function RuneIntegratedDetailReadWithinAge(Observed,NowTick,TicksPerSecond:UInt64):Boolean;
begin Result:=(Observed<>0) and (NowTick>=Observed) and (TicksPerSecond<>0) and ((NowTick-Observed) div TicksPerSecond<30) end;
function RuneIntegratedDetailParentContentCurrent(const Retained,Fresh:TRuneHeaderSnapshot;
 const RetainedBody,FreshBody:TRuneIntegratedBodyValue;InlineB1:Boolean;
 const RetainedProfile,FreshProfile:TRuneIntegratedFilterProfile):Boolean;
begin
 if InlineB1 then Exit(RuneIntegratedB1OwnerContentCurrent(Retained,Fresh,RetainedProfile,FreshProfile,RetainedBody,FreshBody));
 RetainedBody.ValidateFor(Retained);FreshBody.ValidateFor(Fresh);
 Result:=Retained.SameState(Fresh) and RetainedBody.SameContent(FreshBody)
end;
end.
