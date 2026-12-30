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
 RuneTableHeaderController,RuneTableCellModel,RuneTableCellPresentation,RuneRibbon;

type
  /// <summary>Detached version of the read-only body paired with the owner header.</summary>
  TRuneIntegratedBodyStamp=record
    Version:TRuneTableVersion;
    DataEpoch,SourceEpoch:UInt64;
    /// <summary>Convert the authoritative cell stamp into its integrated body stamp representation.</summary>
    class function FromCell(const Stamp:TRuneTableCellStamp):TRuneIntegratedBodyStamp;static;
    /// <summary>Check structural validity of this body stamp; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this body stamp with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodyStamp):Boolean;
    /// <summary>Validate actual native advancement; never assigns or predicts a version.</summary>
    function SuccessorOf(const Previous:TRuneIntegratedBodyStamp):Boolean;
    /// <summary>Encode this body stamp in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Complete owner header and actual body version, independent of frame geometry.</summary>
  TRuneIntegratedPairStamp=record
    Header:TRuneHeaderStamp;Body:TRuneIntegratedBodyStamp;
    /// <summary>Check structural validity of this pair stamp; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this pair stamp with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Encode this pair stamp in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Native-issued live standalone grid scope. The root identifier is persistent; the lease is not.</summary>
  TRuneIntegratedScope=record
    Root:string;
    Lease,OwnerIncarnation,Attachment,DocumentGeneration:UInt64;
    /// <summary>Check structural validity of this scope; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this scope with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedScope):Boolean;
    /// <summary>Encode this scope in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Exact issued facet read token bound to one root pair and column, not mutation authority.</summary>
  TRuneIntegratedFacetToken=record
    Scope:TRuneIntegratedScope;Pair:TRuneIntegratedPairStamp;Column,GroupingId:TRuneTableKey;
    CatalogRevision,Nonce:UInt64;CatalogFingerprint:string;
    /// <summary>Check structural validity of this facet token; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this facet token with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedFacetToken):Boolean;
    /// <summary>Check that this facet token carries no payload.</summary>
    function EmptyPayload:Boolean;
    /// <summary>Encode this facet token in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Identity of one resolved facet page publication and its source token.</summary>
  TRuneIntegratedFacetPublicationId=record
    Token:TRuneIntegratedFacetToken;Serial:UInt64;
    /// <summary>Check structural validity of this facet publication id; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this facet publication id with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedFacetPublicationId):Boolean;
    /// <summary>Encode this facet publication id in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Named facet pending phase alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedFacetPendingPhase=(rifppNone,rifppOffered,rifppExecuting);
  /// <summary>Named facet publication phase alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedFacetPublicationPhase=(rifpubNone,rifpubPendingAdoption,rifpubAdopted);
  /// <summary>Named facet terminal kind alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedFacetTerminalKind=(riftermNone,riftermResolved,riftermCancelled,riftermRejected,riftermDiscarded);
  /// <summary>Exact terminal identity for a facet read; only matching ACK settles it.</summary>
  TRuneIntegratedFacetTerminal=record
    Token:TRuneIntegratedFacetToken;Kind:TRuneIntegratedFacetTerminalKind;
    HasPublication:Boolean;Publication:TRuneIntegratedFacetPublicationId;
    /// <summary>Check structural validity of this facet terminal; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this facet terminal with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedFacetTerminal):Boolean;
    /// <summary>Encode this facet terminal in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Current facet registry readback, including pending query and adopted publication.</summary>
  TRuneIntegratedFacetRegistryRead=record
    Scope:TRuneIntegratedScope;Pair:TRuneIntegratedPairStamp;
    PendingPhase:TRuneIntegratedFacetPendingPhase;Pending:TRuneIntegratedFacetToken;
    PublicationPhase:TRuneIntegratedFacetPublicationPhase;Publication:TRuneIntegratedFacetPublicationId;
    HasTerminal,HasLastAck:Boolean;Terminal,LastAck:TRuneIntegratedFacetTerminal;
    /// <summary>Check whether this facet registry read identifies the supplied pending token.</summary>
    function MatchesPending(const Token:TRuneIntegratedFacetToken):Boolean;
    /// <summary>Check whether the exact page publication is the acknowledged ready page.</summary>
    function MatchesReadyPage(const Id:TRuneIntegratedFacetPublicationId):Boolean;
  end;
  /// <summary>Named facet intent alternatives; AllCurrent is valid only for the finite civil paged witness, not the flat witness.</summary>
  TRuneIntegratedFacetIntent=(rifiNone,rifiSelection,rifiMatchNone,rifiClear,rifiAllCurrent);
  /// <summary>Detached facet action witness bound to exact originating page and selection intent.</summary>
  TRuneIntegratedFacetWitness=record
    Present:Boolean;Publication:TRuneIntegratedFacetPublicationId;DraftRevision:UInt64;
    Intent:TRuneIntegratedFacetIntent;TouchedKeys:TRuneHeaderKeys;
    /// <summary>Check that this facet witness carries no payload.</summary>
    function EmptyPayload:Boolean;
    /// <summary>Check structural validity of this facet witness; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this facet witness with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedFacetWitness):Boolean;
    /// <summary>Encode this facet witness in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Named publication kind alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedPublicationKind=(ripInstall,ripRefresh);
  /// <summary>Named publication phase alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedPublicationPhase=(rippNone,rippPendingAdoption,rippAdopted,rippRetired);
  /// <summary>Native-issued publication identity, distinct from a user action receipt.</summary>
  TRuneIntegratedPublicationId=record
    Serial:UInt64;Kind:TRuneIntegratedPublicationKind;Scope:TRuneIntegratedScope;
    PriorHasHeader:Boolean;PriorHeader:TRuneHeaderStamp;PriorBody:TRuneIntegratedBodyStamp;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Check structural validity of this publication id; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this publication id with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPublicationId):Boolean;
    /// <summary>Encode this publication id in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Detached publication value in the integrated model; a value alone does not confer live owner authority.</summary>
  TRuneIntegratedPublication=record
    Phase:TRuneIntegratedPublicationPhase;Identity:TRuneIntegratedPublicationId;
  end;
  /// <summary>Detached finite read-only body. Selection, activation, copy and icon/band commands are disabled.</summary>
  TRuneIntegratedBodyValue=record
    Data:TRuneTableSnapshot;Presentation:TRuneTableCellPresentation;
    /// <summary>Return a detached copy of this body value, preserving its typed content.</summary>
    function Clone:TRuneIntegratedBodyValue;
    /// <summary>Validate this body value against the supplied authoritative snapshot or token.</summary>
    procedure ValidateFor(const Header:TRuneHeaderSnapshot);
    /// <summary>Compare detached body content rather than merely its stamp.</summary>
    function SameContent(const Other:TRuneIntegratedBodyValue):Boolean;
    /// <summary>Serialize a body replacement bound to the supplied prior body stamp.</summary>
    function ReplaceJson(const Old:TRuneIntegratedBodyStamp):string;
  end;
  /// <summary>Named receipt op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedReceiptOp=(riroGet,riroClaim,riroBegin,riroDecline,riroRetire);
  /// <summary>Named publication op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedPublicationOp=(ripoGet,ripoAdopt,ripoRetire);
  /// <summary>Named status attempt alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedStatusAttempt=(risaOrdinary,risaInstall,risaAbort);

  /// <summary>B1 is opt-in; detached values confer no native input authority.</summary>
  TRuneIntegratedFilterEditor=(rifeNone,rifeText,rifeOwnerRaw,rifeBoolean,rifeSigned,
    rifeUnsigned,rifeDecimal,rifeDate,rifeFacet);
  /// <summary>Named filter empty policy alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedFilterEmptyPolicy=(rifepReject,rifepLiteral,rifepClear);
  /// <summary>Named filter committed kind alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedFilterCommittedKind=(rifckAbsent,rifckExact,rifckOpaque);
  /// <summary>Owner-advertised scalar editor and value kinds, operators, entry mode and empty-input policy.</summary>
  TRuneIntegratedFilterPolicy=record
    Editor:TRuneIntegratedFilterEditor;
    Operators:TRuneHeaderOperators;
    ValueKinds:TRuneHeaderScalarKinds;
    EntryMode:TRuneHeaderEntryMode;
    DelayMs:Cardinal;
    EmptyPolicy:TRuneIntegratedFilterEmptyPolicy;
    /// <summary>Validate this filter policy against its declared structural contract; reject invalid values.</summary>
    procedure Validate;
    /// <summary>Validate this filter policy against the supplied authoritative snapshot or token.</summary>
    procedure ValidateFor(const Col:TRuneHeaderColumn);
    /// <summary>Check whether this filter policy admits the supplied typed value or criterion.</summary>
    function Supports(const Criterion:TRuneHeaderCriterion):Boolean;
    /// <summary>Compare this filter policy with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedFilterPolicy):Boolean;
  end;
  /// <summary>Explicit owner date calendar presentation on a typed date field. Absent is the old B1 behavior.</summary>
  TRuneIntegratedDatePickerPresentation=record
    Present,ShowToday:Boolean;
    LocaleTag,MinISO,MaxISO,TodayISO:string;
    /// <summary>Validate this date picker presentation against its declared structural contract; reject invalid values.</summary>
    procedure Validate;
    /// <summary>Validate this date picker presentation against the supplied filter policy.</summary>
    procedure ValidateForPolicy(HasPolicy:Boolean;const Policy:TRuneIntegratedFilterPolicy);
    /// <summary>Compare this date picker presentation with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDatePickerPresentation):Boolean;
    /// <summary>Check whether the supplied ISO date is selectable under this presentation policy.</summary>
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
    /// <summary>Validate this distinct values against its declared structural contract; reject invalid values.</summary>
    procedure Validate;
    /// <summary>Validate this distinct values against the supplied filter policy.</summary>
    procedure ValidateForPolicy(HasPolicy:Boolean;const Policy:TRuneIntegratedFilterPolicy);
    /// <summary>Check whether this distinct values admits the supplied typed value or criterion.</summary>
    function Supports(const Selection:TRuneHeaderFacetSelection;const Policy:TRuneIntegratedFilterPolicy):Boolean;
    /// <summary>Compare the policy identity of this distinct values, separately from current choices.</summary>
    function MatchesPolicy(const Other:TRuneIntegratedDistinctValues):Boolean;
    /// <summary>Compare the exact choice payload and revision represented by this distinct values.</summary>
    function MatchesChoices(const Other:TRuneIntegratedDistinctValues):Boolean;
    /// <summary>Check the allowed choice revision and payload transition, rejecting unexplained changes.</summary>
    procedure ValidateChoiceSuccessor(const Other:TRuneIntegratedDistinctValues);
  end;
  /// <summary>Explicit paged/grouped domain; policy and catalogue versions are independent.</summary>
  TRuneIntegratedPagedValues=record
    Present,AllowInclude,AllowExclude,AllowMatchNone:Boolean;
    Grouping:TRuneHeaderPagedFacetGrouping;
    GroupingId:TRuneTableKey;
    CatalogRevision:UInt64;
    CatalogFingerprint:string;
    MaxRules:Cardinal;
    ValueKinds:TRuneHeaderScalarKinds;
    /// <summary>True only for the required finite grouping universe field; distinguishes presence from a known empty array.</summary>
    HasFiniteUniverse:Boolean;
    /// <summary>Canonical complete typed owner leaf domain; detach before retaining this mutable array.</summary>
    FiniteUniverse:TRuneHeaderPagedFacetSelectors;
    /// <summary>Detach the complete finite typed leaf array before retaining or returning this profile.</summary>
    function Clone:TRuneIntegratedPagedValues;
    /// <summary>Compare the exact complete universe, including the presence flag.</summary>
    function MatchesUniverse(const Other:TRuneIntegratedPagedValues):Boolean;
    /// <summary>True only for the exact current finite leaf; never accepts an ancestor as a durable member.</summary>
    function FiniteContains(const Selector:TRuneHeaderPagedFacetSelector):Boolean;
    /// <summary>Return a detached canonical immediate-child array derived from the complete finite universe.</summary>
    function FiniteChildren(HasParent:Boolean;const Parent:TRuneHeaderPagedFacetSelector):TRuneHeaderPagedFacetSelectors;
    /// <summary>Count this actual finite universe array allocation; numeric day and null leaves have no additional text payload.</summary>
    function FiniteAllocatedBytes:Int64;
    /// <summary>Count the exact encoded finite universe array, without treating its numeric fields as free.</summary>
    function FiniteEncodedBytes:Int64;
    /// <summary>Validate this paged values against its declared structural contract; reject invalid values.</summary>
    procedure Validate;
    /// <summary>Validate this paged values against the supplied filter policy.</summary>
    procedure ValidateForPolicy(HasPolicy:Boolean;const Policy:TRuneIntegratedFilterPolicy);
    /// <summary>Check whether the durable selection is representable for owner readback.</summary>
    function SupportsReadback(const Selection:TRuneHeaderPagedFacetSelection):Boolean;
    /// <summary>Check whether the typed selection is eligible for a new owner apply.</summary>
    function SupportsApply(const Selection:TRuneHeaderPagedFacetSelection):Boolean;
    /// <summary>Compare the policy identity of this paged values, separately from current choices.</summary>
    function MatchesPolicy(const Other:TRuneIntegratedPagedValues):Boolean;
    /// <summary>Compare the exact choice payload and revision represented by this paged values.</summary>
    function MatchesChoices(const Other:TRuneIntegratedPagedValues):Boolean;
    /// <summary>Check the allowed choice revision and payload transition, rejecting unexplained changes.</summary>
    procedure ValidateChoiceSuccessor(const Other:TRuneIntegratedPagedValues);
  end;
  /// <summary>Native-issued popup session; owner catalogue revision is independent of pair.</summary>
  TRuneIntegratedPagedCatalogue=record
    Scope:TRuneIntegratedScope;
    Pair:TRuneIntegratedPairStamp;
    Column,GroupingId:TRuneTableKey;
    Grouping:TRuneHeaderPagedFacetGrouping;
    ChoicesRevision,CatalogRevision,Session:UInt64;
    CatalogFingerprint:string;
    /// <summary>Check structural validity of this paged catalogue; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this paged catalogue with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPagedCatalogue):Boolean;
    /// <summary>Check the catalogue against the current advertised paged-values profile.</summary>
    function MatchesProfile(const Policy:TRuneIntegratedPagedValues):Boolean;
    /// <summary>Encode this paged catalogue in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Detached paged facet query with grouping and continuation bound to the catalogue.</summary>
  TRuneIntegratedPagedQuery=record
    HasParent:Boolean;
    Parent:TRuneHeaderPagedFacetSelector;
    Search:string;
    /// <summary>Validate this paged query against its declared structural contract; reject invalid values.</summary>
    procedure Validate(Grouping:TRuneHeaderPagedFacetGrouping);
    /// <summary>Compare this paged query with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPagedQuery):Boolean;
    /// <summary>Encode this paged query in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson(Grouping:TRuneHeaderPagedFacetGrouping):string;
  end;
  /// <summary>One actor-issued posted page request. Cursor is opaque, not a row index.</summary>
  TRuneIntegratedPagedToken=record
    Catalogue:TRuneIntegratedPagedCatalogue;
    Nonce:UInt64;
    Query:TRuneIntegratedPagedQuery;
    HasCursor:Boolean;
    Cursor:string;
    Limit:Word;
    /// <summary>Check structural validity of this paged token; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this paged token with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPagedToken):Boolean;
    /// <summary>Encode this paged token in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>One typed result node in a paged facet response, including identity and count metadata.</summary>
  TRuneIntegratedPagedNode=record
    Key:TRuneTableKey;
    Selector:TRuneHeaderPagedFacetSelector;
    Caption:string;
    Enabled,WholeSubtree,HasRowCount:Boolean;
    RowCount:UInt64;
    /// <summary>Validate this paged node against the supplied authoritative snapshot or token.</summary>
    procedure ValidateFor(const Token:TRuneIntegratedPagedToken;AllowedKinds:TRuneHeaderScalarKinds);
    /// <summary>Compare this paged node with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPagedNode):Boolean;
    /// <summary>Encode this paged node in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson(const Token:TRuneIntegratedPagedToken;AllowedKinds:TRuneHeaderScalarKinds):string;
  end;
  /// <summary>Ordered paged node values in the detached paged nodes model.</summary>
  TRuneIntegratedPagedNodes=array of TRuneIntegratedPagedNode;
  /// <summary>Detached provider page. Complete means exact query/parent chain, not whole domain.</summary>
  TRuneIntegratedPagedPage=record
    Nodes:TRuneIntegratedPagedNodes;
    HasTotal,HasNext,Complete:Boolean;
    Total:UInt64;
    NextCursor:string;
    /// <summary>Return a detached copy of this paged page, preserving its typed content.</summary>
    function Clone:TRuneIntegratedPagedPage;
    /// <summary>Compare this paged page with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPagedPage):Boolean;
    /// <summary>Validate this paged page against the supplied authoritative snapshot or token.</summary>
    procedure ValidateFor(const Token:TRuneIntegratedPagedToken;AllowedKinds:TRuneHeaderScalarKinds);
    /// <summary>Validate continuation counts and total against preceding page state.</summary>
    procedure ValidateContinuation(const Token:TRuneIntegratedPagedToken;PriorLoaded:UInt64;PriorHasTotal:Boolean;PriorTotal:UInt64);
    /// <summary>Encode this paged page in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson(const Token:TRuneIntegratedPagedToken;AllowedKinds:TRuneHeaderScalarKinds):string;
  end;
  /// <summary>Detached paged publication value in the integrated model; a value alone does not confer live owner authority.</summary>
  TRuneIntegratedPagedPublication=record
    Token:TRuneIntegratedPagedToken;
    Serial:UInt64;
    /// <summary>Check structural validity of this paged publication; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this paged publication with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPagedPublication):Boolean;
    /// <summary>Encode this paged publication in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Named paged pending phase alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedPagedPendingPhase=(rippgNone,rippgIssued,rippgBegun,rippgRetiring);
  /// <summary>Named paged publication phase alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedPagedPublicationPhase=(rippgpNone,rippgpPendingAdoption,rippgpAdopted);
  /// <summary>Named paged terminal kind alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedPagedTerminalKind=(rippgtNone,rippgtResolved,rippgtRejected,rippgtCancelled);
  /// <summary>Exact terminal identity for one page read and matching publication when present.</summary>
  TRuneIntegratedPagedTerminal=record
    Token:TRuneIntegratedPagedToken;
    Kind:TRuneIntegratedPagedTerminalKind;
    HasPublication:Boolean;
    Publication:TRuneIntegratedPagedPublication;
    /// <summary>Check structural validity of this paged terminal; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this paged terminal with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPagedTerminal):Boolean;
    /// <summary>Encode this paged terminal in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Current paged read registry and its pending, publication and terminal identities.</summary>
  TRuneIntegratedPagedState=record
    Scope:TRuneIntegratedScope;
    HasCatalogue,Retired:Boolean;
    Catalogue:TRuneIntegratedPagedCatalogue;
    PendingPhase:TRuneIntegratedPagedPendingPhase;
    Pending:TRuneIntegratedPagedToken;
    PublicationPhase:TRuneIntegratedPagedPublicationPhase;
    Publication:TRuneIntegratedPagedPublication;
    HasTerminal,HasLastAck:Boolean;
    Terminal,LastAck:TRuneIntegratedPagedTerminal;
    /// <summary>Check whether this paged state identifies the supplied pending token.</summary>
    function MatchesPending(const Token:TRuneIntegratedPagedToken):Boolean;
    /// <summary>Check the retained ACK against the supplied exact terminal identity.</summary>
    function Acknowledged(const Value:TRuneIntegratedPagedTerminal):Boolean;
    /// <summary>Check structural validity of this paged state; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
  end;
  /// <summary>Detached provider result for a paged read; not a native ACK.</summary>
  TRuneIntegratedPagedPageReply=record
    Publication:TRuneIntegratedPagedPublication;
    Page:TRuneIntegratedPagedPage;
  end;
  /// <summary>Named paged token op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedPagedTokenOp=(ripgBegin,ripgReject,ripgCancel);
  /// <summary>Named paged publication op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedPagedPublicationOp=(ripgPage,ripgAdopt);
  /// <summary>Typed gesture carrying a selector and catalogue-bound intent.</summary>
  TRuneIntegratedPagedGesture=record
    Publication:TRuneIntegratedPagedPublication;
    Key:TRuneTableKey;
    Selector:TRuneHeaderPagedFacetSelector;
    Desired:Boolean;
    Revision:UInt64;
    /// <summary>Check structural compatibility of this paged gesture with the supplied value.</summary>
    function ValidFor(const Catalogue:TRuneIntegratedPagedCatalogue):Boolean;
    /// <summary>Encode this paged gesture in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Ordered paged gesture values in the detached paged gestures model.</summary>
  TRuneIntegratedPagedGestures=array of TRuneIntegratedPagedGesture;
  /// <summary>Detached actor witness. Parser validity is not proof of native issue, ACK or Drawn.</summary>
  TRuneIntegratedPagedWitness=record
    Catalogue:TRuneIntegratedPagedCatalogue;
    DraftRevision:UInt64;
    Intent:TRuneIntegratedFacetIntent;
    Gestures:TRuneIntegratedPagedGestures;
    /// <summary>Check that this paged witness carries no payload.</summary>
    function EmptyPayload:Boolean;
    /// <summary>Check structural validity of this paged witness; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this paged witness with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedPagedWitness):Boolean;
    /// <summary>Encode this paged witness in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>One exact native offer. The numbers alone do not authorize native ingress.</summary>
  /// <summary>Only an exact owner-turn programmatic width reservation has an explicit wire origin.</summary>
  TRuneIntegratedHeaderReceiptOrigin=(rihroNative,rihroProgrammaticWidth);
  /// <summary>Exact root action receipt, expected pair and typed action/witness for one owner turn.</summary>
  TRuneIntegratedReceipt=record
    Serial:UInt64;Scope:TRuneIntegratedScope;Expected:TRuneIntegratedPairStamp;
    Origin:TRuneIntegratedHeaderReceiptOrigin;
    Action:TRuneHeaderAction;FacetWitness:TRuneIntegratedFacetWitness;
    HasPagedWitness:Boolean;PagedWitness:TRuneIntegratedPagedWitness;
    /// <summary>Check structural validity of this receipt; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this receipt with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedReceipt):Boolean;
    /// <summary>Encode this receipt in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Named transaction phase alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedTransactionPhase=(ritNone,ritOffered,ritClaimed,ritExecuting,
    ritPublished,ritAdopted,ritTerminal,ritCleanupPending);
  /// <summary>Current root action transaction with receipt, effect and view disposition.</summary>
  TRuneIntegratedTransaction=record
    Phase:TRuneIntegratedTransactionPhase;
    Receipt:TRuneIntegratedReceipt;
    HasEffect,HasView,HasActual:Boolean;
    Effect:TRuneHeaderEffect;View:TRuneHeaderViewResult;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Check transaction identity against the exact originating receipt.</summary>
    function MatchesReceipt(const Value:TRuneIntegratedReceipt):Boolean;
  end;

  /// <summary>Optional custodial paged owner admission; unknown is never a no-hold denial.</summary>
  TRunePagedOwnerAdmission=(rpoDeniedNoHold,rpoRetained,rpoUnknown);
  /// <summary>Detached local custody only. Actual controller/native receipt and ACK are independently required.</summary>
  TRuneIntegratedPagedOwnerCustody=record
  private
    FReceipt:TRuneIntegratedReceipt;
    FAck:TRuneIntegratedTransaction;
    FActive,FAdmissionReturned,FDispatchReturned,FDispatchUncertain,FApplyStarted,FApplyReturned,
      FAckKnown,FCompleteAttempted,FCompleteReported,FCompleteConfirmed:Boolean;
    FAdmission:TRunePagedOwnerAdmission;
  public
    /// <summary>Retain one exact detached receipt before invoking the admission hook.</summary>
    function BeginAttempt(const Receipt:TRuneIntegratedReceipt):Boolean;
    /// <summary>Record actual local admission return once; unknown is held.</summary>
    function AdmissionReturned(Value:TRunePagedOwnerAdmission):Boolean;
    /// <summary>True only for the positively retained binding before source invocation.</summary>
    function CanApply:Boolean;
    /// <summary>Consume the sole source Apply entry permit.</summary>
    function BeginApply:Boolean;
    /// <summary>Record that the one owner Apply returned normally.</summary>
    function ApplyReturned:Boolean;
    /// <summary>Record that the outer posted dispatcher has unwound; does not prove an effect.</summary>
    procedure DispatchReturned;
    /// <summary>Latch exceptional posted dispatch unwind independently of a returned Apply.</summary>
    procedure DispatchUncertain;
    /// <summary>Only an exact retained binding can read its owner before receipt settlement.</summary>
    function OwnerProofAllowed(CustodialReceiptPending,TransportOpened,NativeAckOrAttempt,LocalHold:Boolean):Boolean;
    /// <summary>Record the exact local observation of a separately positively acknowledged native terminal.</summary>
    function ObserveAck(const Terminal:TRuneIntegratedTransaction):Boolean;
    /// <summary>Consume the sole completion-hook permit; no effect or native ACK is authorized.</summary>
    function BeginComplete(out Terminal:TRuneIntegratedTransaction):Boolean;
    /// <summary>Record the sole completion-hook result; false remains held.</summary>
    function CompleteReturned(Confirmed:Boolean):Boolean;
    /// <summary>True only after exact negative no-hold ACK or confirmed local completion.</summary>
    function CanRelease:Boolean;
    /// <summary>Release the detached local custody after positive proof.</summary>
    function Release:Boolean;
    /// <summary>True while one exact local receipt custody is retained.</summary>
    function Active:Boolean;
    /// <summary>True while admission is unknown or has not returned.</summary>
    function AdmissionUnknown:Boolean;
    /// <summary>True after the exact acknowledged terminal is observed locally.</summary>
    function AckKnown:Boolean;
    /// <summary>Unknown admission or known ACK blocks all native replay and further source effects.</summary>
    function LocalOnly:Boolean;
    /// <summary>Compare the complete retained receipt, including its paged witness.</summary>
    function MatchesReceipt(const Receipt:TRuneIntegratedReceipt):Boolean;
  end;
  /// <summary>Preallocated one-receipt host ACK latch; Prepare is structural, positive native status is separate.</summary>
  TRuneIntegratedPagedOwnerAckLatch=record
  private
    FReceipt:TRuneIntegratedReceipt;
    FTerminal:TRuneIntegratedTransaction;
    FArmed,FPrepared,FPositive:Boolean;
  public
    /// <summary>Retain one exact detached receipt before the provider admission hook.</summary>
    function Arm(const Receipt:TRuneIntegratedReceipt):Boolean;
    /// <summary>Preallocate exact terminal identity; no positive native status is implied.</summary>
    function Prepare(const Terminal:TRuneIntegratedTransaction):Boolean;
    /// <summary>Latch known positive native status without allocating or invoking external code.</summary>
    function RecordPositive:Boolean;
    /// <summary>Return a detached terminal only after known positive native ACK.</summary>
    function Observe(out Terminal:TRuneIntegratedTransaction):Boolean;
    /// <summary>Release only the exact acknowledged terminal after local custody completion.</summary>
    function Release(const Terminal:TRuneIntegratedTransaction):Boolean;
    /// <summary>Retain one exact detached receipt before the provider admission hook.</summary>
    function Armed:Boolean;
    /// <summary>True only after the actual positive native status was latched.</summary>
    function Positive:Boolean;
    /// <summary>Compare the complete retained receipt, including its paged witness.</summary>
    function MatchesReceipt(const Receipt:TRuneIntegratedReceipt):Boolean;
  end;

  /// <summary>Named body target kind alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyTargetKind=(ribtNone,ribtRow,ribtCell);
  /// <summary>Stable existing typed row/cell identity, never a caption or ordinal.</summary>
  TRuneIntegratedBodyTarget=record
    Kind:TRuneIntegratedBodyTargetKind;
    Row,Column:TRuneTableKey;
    /// <summary>Check structural validity of this body target; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this body target with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodyTarget):Boolean;
    /// <summary>Order typed body targets using stable row and column identities.</summary>
    function Compare(const Other:TRuneIntegratedBodyTarget):Integer;
    /// <summary>Encode this body target in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
    /// <summary>Check whether the exact target is present in the supplied displayed body.</summary>
    function Displayed(const Body:TRuneIntegratedBodyValue):Boolean;
  end;
  /// <summary>Named body selection mode alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodySelectionMode=(ribsmNone,ribsmRow,ribsmCell);
  /// <summary>Detached authoritative body selection mode and target.</summary>
  TRuneIntegratedBodySelection=record
    Present:Boolean;Target:TRuneIntegratedBodyTarget;Presented:Boolean;
    /// <summary>Compare this body selection with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodySelection):Boolean;
    /// <summary>Compare selection target independently of other state.</summary>
    function SameTarget(const Other:TRuneIntegratedBodySelection):Boolean;
  end;
  /// <summary>Actual last pressed owner cell, independently tracked from focused/selected navigation.</summary>
  TRuneIntegratedCopySource=record
    Present:Boolean;Target:TRuneIntegratedBodyTarget;Epoch:UInt64;
    /// <summary>Compare this copy source with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedCopySource):Boolean;
  end;
  /// <summary>Named body gesture alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyGesture=(ribgNone,ribgPrimary,ribgDouble,ribgCopyChord);
  /// <summary>Named body anchor alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyAnchor=(ribaNone,ribaRow,ribaCell,ribaIcon,ribaFocusedCell);
  /// <summary>Named body command kind alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyCommandKind=(ribckNone,ribckCopy,ribckActivate,ribckOwnerCommand);
  /// <summary>Named body selection effect alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodySelectionEffect=(ribsePreserve,ribseTargetRow,ribseTargetCell);
  /// <summary>Owner-advertised command identity, policy and selection-effect contract.</summary>
  TRuneIntegratedBodyCommand=record
    Key:TRuneTableKey;Kind:TRuneIntegratedBodyCommandKind;Gesture:TRuneIntegratedBodyGesture;
    SelectionEffect:TRuneIntegratedBodySelectionEffect;
    /// <summary>Check structural validity of this body command; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this body command with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodyCommand):Boolean;
  end;
  /// <summary>Binds a typed body gesture/anchor and target to a declared command.</summary>
  TRuneIntegratedBodyBinding=record
    Command:TRuneTableKey;Target:TRuneIntegratedBodyTarget;Anchor:TRuneIntegratedBodyAnchor;
    /// <summary>Compare this body binding with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodyBinding):Boolean;
  end;
  /// <summary>Ordered body command values in the detached body commands model.</summary>
  TRuneIntegratedBodyCommands=array of TRuneIntegratedBodyCommand;
  /// <summary>Ordered body binding values in the detached body bindings model.</summary>
  TRuneIntegratedBodyBindings=array of TRuneIntegratedBodyBinding;
  /// <summary>Named body action kind alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyActionKind=(ribakNone,ribakSelect,ribakInvoke,ribakPress,ribakNavigate);
  /// <summary>Named body direction alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyDirection=(ribdNone,ribdUp,ribdDown,ribdLeft,ribdRight);
  /// <summary>Typed body action bound to a declared target or command.</summary>
  TRuneIntegratedBodyAction=record
    Kind:TRuneIntegratedBodyActionKind;Target:TRuneIntegratedBodyTarget;
    Command:TRuneTableKey;Gesture:TRuneIntegratedBodyGesture;Anchor:TRuneIntegratedBodyAnchor;
    HasPressedCell:Boolean;PressedCell,FromTarget:TRuneIntegratedBodyTarget;Direction:TRuneIntegratedBodyDirection;
    /// <summary>Check structural validity of this body action; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this body action with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodyAction):Boolean;
    /// <summary>Encode this body action in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Explicitly opted-in D1 body action policy independent of passive raw cell capabilities.</summary>
  TRuneIntegratedBodyActionProfile=record
    Present:Boolean;PolicyEpoch,SelectionEpoch:UInt64;SelectionMode:TRuneIntegratedBodySelectionMode;
    Selection:TRuneIntegratedBodySelection;CopySource:TRuneIntegratedCopySource;Commands:TRuneIntegratedBodyCommands;Bindings:TRuneIntegratedBodyBindings;
    /// <summary>Check whether the body profile declares the typed copy command.</summary>
    function HasCopyCommand:Boolean;
    /// <summary>Return a detached copy of this body action profile, preserving its typed content.</summary>
    function Clone:TRuneIntegratedBodyActionProfile;
    /// <summary>Compare policy fields of this body action profile separately from mutable state.</summary>
    function SamePolicy(const Other:TRuneIntegratedBodyActionProfile):Boolean;
    /// <summary>Compare this body action profile with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodyActionProfile):Boolean;
    /// <summary>Find the declared command by its exact table key.</summary>
    function CommandIndex(const Key:TRuneTableKey):Integer;
    /// <summary>Find the gesture binding by key and exact typed target.</summary>
    function BindingIndex(const Key:TRuneTableKey;const Target:TRuneIntegratedBodyTarget):Integer;
    /// <summary>Validate the complete detached action profile shape and cross-references.</summary>
    procedure ValidateShape;
    /// <summary>Validate this body action profile against the supplied authoritative snapshot or token.</summary>
    procedure ValidateFor(const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue);
    /// <summary>Validate the allowed authoritative profile successor and reject unexplained policy drift.</summary>
    procedure ValidateTransition(const Previous:TRuneIntegratedBodyActionProfile);
    /// <summary>Validate the typed action against the declared body or header policy.</summary>
    procedure ValidateAction(const Action:TRuneIntegratedBodyAction;const Body:TRuneIntegratedBodyValue);
    /// <summary>Derive the expected selection outcome under declared action policy.</summary>
    function SelectionAfter(const Action:TRuneIntegratedBodyAction):TRuneIntegratedBodySelection;
    /// <summary>Verify exact allowed selection successor against the action and prior state.</summary>
    procedure ValidateSelectionCommit(const Action:TRuneIntegratedBodyAction;const Next:TRuneIntegratedBodyActionProfile;
      const Body:TRuneIntegratedBodyValue);
    /// <summary>Validate the completed-current observation preserves expected state.</summary>
    procedure ValidateCurrent(const Action:TRuneIntegratedBodyAction;Effect:TRuneHeaderEffect;const Body:TRuneIntegratedBodyValue);
    /// <summary>Encode this body action profile in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Exact body discriminator carried by the same reserved root receipt event; no facet witness.</summary>
  TRuneIntegratedBodyReceipt=record
    Serial:UInt64;Scope:TRuneIntegratedScope;Expected:TRuneIntegratedPairStamp;Action:TRuneIntegratedBodyAction;
    /// <summary>Check structural validity of this body receipt; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this body receipt with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodyReceipt):Boolean;
    /// <summary>Encode this body receipt in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Named body view result alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyViewResult=(ribvCurrent,ribvCompletedCurrent,ribvPublished,ribvRetired,ribvCleanupPending);
  /// <summary>Receipt-specific body transaction and actual effect or completion view.</summary>
  TRuneIntegratedBodyTransaction=record
    Phase:TRuneIntegratedTransactionPhase;Receipt:TRuneIntegratedBodyReceipt;
    HasEffect,HasView,HasActual:Boolean;Effect:TRuneHeaderEffect;View:TRuneIntegratedBodyViewResult;Actual:TRuneIntegratedPairStamp;
    /// <summary>Check whether this transaction reports a definite disposition.</summary>
    function Definite:Boolean;
    /// <summary>Compare this body transaction with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedBodyTransaction):Boolean;
    /// <summary>Encode exact terminal identity for the acknowledgement operation.</summary>
    function ToTerminalJson:string;
  end;
  /// <summary>Named body receipt op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyReceiptOp=(ribroGet,ribroClaim,ribroBegin,ribroDecline,ribroFinish,ribroHoldCleanup,ribroRetire);
  /// <summary>Named body completion alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedBodyCompletion=(ribcUnknown,ribcCurrent,ribcPublish);
  /// <summary>Owner reports the known effect once. Wrapper independently re-reads all detached state and validates native result.</summary>
  TRuneIntegratedBodyReply=record Effect:TRuneHeaderEffect;Completion:TRuneIntegratedBodyCompletion end;
  /// <summary>Exact same-version native readback. ProjectedHeader is a canonical projection, not the full owner criteria/model.</summary>
  TRuneIntegratedReadState=record
    Scope:TRuneIntegratedScope;BodyStamp:TRuneIntegratedBodyStamp;
    HasPair:Boolean;Actual:TRuneIntegratedPairStamp;
    ProjectedHeader:string;Body:TRuneIntegratedBodyValue;
    Transaction:TRuneIntegratedTransaction;Publication:TRuneIntegratedPublication;
    BodyActionProfile:TRuneIntegratedBodyActionProfile;BodyTransaction:TRuneIntegratedBodyTransaction;
    SourceUncertain,Retired,Presented,Enabled:Boolean;
    /// <summary>Check the observation against the supplied current header/body pair.</summary>
    function MatchesPair(const ExpectedScope:TRuneIntegratedScope;
      const Header:TRuneHeaderSnapshot;const ExpectedBody:TRuneIntegratedBodyValue):Boolean;
  end;
  /// <summary>Owner-side local borrowed-call debt. No transport, provider or native authority in this record.</summary>
  TRuneIntegratedPagedReadLease=record
  private
    FHasToken,FBeginAttempted,FReadAttempted,FInFlight,FReturned,FResolveAttempted,FAdoptAttempted:Boolean;
    FToken:TRuneIntegratedPagedToken;
    FPublication:TRuneIntegratedPagedPublication;
  public
    /// <summary>Record exact offered read token in the local lease, without an owner read.</summary>
    function Capture(const Value:TRuneIntegratedPagedToken):Boolean;
    /// <summary>Check or record local pre-begin admission for the exact captured token.</summary>
    function BeforeBegin(const State:TRuneIntegratedPagedState):Boolean;
    /// <summary>Check whether the captured, begun read is eligible for one provider invocation.</summary>
    function CanRead(const State:TRuneIntegratedPagedState):Boolean;
    /// <summary>Record the local read-attempt boundary before the provider is called.</summary>
    function BeforeRead(const State:TRuneIntegratedPagedState):Boolean;
    /// <summary>Record natural provider read return before later publication or cleanup.</summary>
    procedure AfterRead;
    /// <summary>Check exact returned read and local permission to attempt resolution.</summary>
    function BeforeResolve(const State:TRuneIntegratedPagedState):Boolean;
    /// <summary>Observe and retain the exact native page publication identity.</summary>
    function LearnPublication(const State:TRuneIntegratedPagedState):Boolean;
    /// <summary>Check exact resolved publication before an adoption attempt.</summary>
    function BeforeAdopt(const State:TRuneIntegratedPagedState):Boolean;
    /// <summary>Check terminal identity against the locally retained paged read.</summary>
    function CanAcceptTerminal(const Terminal:TRuneIntegratedPagedTerminal):Boolean;
    /// <summary>Release matching local read lease only after matching terminal ACK is observed.</summary>
    function EndAfterAck(const State:TRuneIntegratedPagedState;const Terminal:TRuneIntegratedPagedTerminal):Boolean;
    /// <summary>Return whether an exact local read token is retained.</summary>
    property HasToken:Boolean read FHasToken;
    /// <summary>Return whether a local provider read remains in flight.</summary>
    property InFlight:Boolean read FInFlight;
    /// <summary>Return whether the one allowed provider read was attempted.</summary>
    property ReadAttempted:Boolean read FReadAttempted;
    /// <summary>Return whether natural provider read completion was recorded.</summary>
    property Returned:Boolean read FReturned;
    /// <summary>Return the retained exact read token.</summary>
    property Token:TRuneIntegratedPagedToken read FToken;
  end;
  /// <summary>Bounded owner-side verification mirror. Only positively ACKed pages advance history.
  /// It is not the native issued/Drawn marker ledger or source mutation authority.</summary>
  TRuneIntegratedPagedCursors=array of string;
  /// <summary>One locally retained acknowledged page identity and its detached contents.</summary>
  TRuneIntegratedPagedAckPage=record
    Publication:TRuneIntegratedPagedPublication;Nodes:TRuneIntegratedPagedNodes;
  end;
  /// <summary>Ordered paged ACK page values in the detached paged ACK pages model.</summary>
  TRuneIntegratedPagedAckPages=array of TRuneIntegratedPagedAckPage;
  /// <summary>Local acknowledged page-chain custody for exact readback and grouped action proof.</summary>
  TRuneIntegratedPagedChain=class
  private
    FHasCatalogue,FStarted,FHasTotal,FHasNext,FComplete,FHasLastAck:Boolean;
    FCatalogue:TRuneIntegratedPagedCatalogue;
    FPolicy:TRuneIntegratedPagedValues;
    FQuery:TRuneIntegratedPagedQuery;
    FLoaded,FTotal:UInt64;
    FNext:string;
    FSeen:TRuneIntegratedPagedNodes;
    FSeenBytes:Int64;
    // Immutable ACKed publication occurrence ledger independent of the renderer page cache.
    FObservationBytes:Int64;FObservationCount:Integer;FObservations:TRuneIntegratedPagedAckPages;
    FKeys:TRuneHeaderKeys;
    FCursors:TRuneIntegratedPagedCursors;
    FLastAck:TRuneIntegratedPagedTerminal;
    FLastPage:TRuneIntegratedPagedPage;
    function SeenIndex(const Node:TRuneIntegratedPagedNode):Integer;
  public
    /// <summary>Validate the exact session, acknowledged parent and cursor before an owner read.</summary>
    procedure ValidateRequest(const Token:TRuneIntegratedPagedToken;const Policy:TRuneIntegratedPagedValues;AdditionalFiniteOwnedBytes:Int64=0);
    /// <summary>Validate a new detached page against the exact current retained chain before acceptance.</summary>
    procedure ValidatePage(const Token:TRuneIntegratedPagedToken;const Page:TRuneIntegratedPagedPage;const Policy:TRuneIntegratedPagedValues;AdditionalFiniteOwnedBytes:Int64=0);
    /// <summary>Retain a page in the local chain only after the matching terminal acknowledgement.</summary>
    function AcceptAfterAck(const State:TRuneIntegratedPagedState;const Terminal:TRuneIntegratedPagedTerminal;const Page:TRuneIntegratedPagedPage;const Policy:TRuneIntegratedPagedValues;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
    /// <summary>Record the exact negative read disposition after matching acknowledgement without adopting a page.</summary>
    function AcceptNegativeAfterAck(const State:TRuneIntegratedPagedState;const Terminal:TRuneIntegratedPagedTerminal;const Policy:TRuneIntegratedPagedValues;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
    /// <summary>Return the number of distinct retained node identities in the local chain.</summary>
    function SeenCount:Integer;
    /// <summary>Return the number of retained page observations.</summary>
    function ObservationCount:Integer;
    /// <summary>Return the locally accounted bytes of retained observations.</summary>
    function ObservationBytes:Int64;
    /// <summary>Return actual allocated bytes of the detached finite policy held by this chain.</summary>
    function FinitePolicyAllocatedBytes:Int64;
    /// <summary>Check acknowledgement identity against the retained page-chain proof.</summary>
    function AcknowledgedMatches(const State:TRuneIntegratedPagedState):Boolean;
    /// <summary>Return the exact acknowledged marker when present in the retained chain.</summary>
    function TryAcknowledgedMarker(const Gesture:TRuneIntegratedPagedGesture;out Node:TRuneIntegratedPagedNode):Boolean;
    /// <summary>Return the currently loaded item count from retained page observations.</summary>
    property Loaded:UInt64 read FLoaded;
    /// <summary>Return whether the acknowledged page chain observes complete catalogue coverage.</summary>
    property Complete:Boolean read FComplete;
  end;
  /// <summary>Owner-advertised per-column filter policy, choices and current committed criterion.</summary>
  TRuneIntegratedFilterColumnProfile=record
    Column:TRuneTableKey;
    ClearAllowed,HasPolicy:Boolean;
    Policy:TRuneIntegratedFilterPolicy;
    DatePicker:TRuneIntegratedDatePickerPresentation;
    DistinctValues:TRuneIntegratedDistinctValues;
    PagedValues:TRuneIntegratedPagedValues;
    /// <summary>Detach the mutable finite universe in this column profile.</summary>
    function Clone:TRuneIntegratedFilterColumnProfile;
    /// <summary>Check whether this filter column profile admits the supplied typed value or criterion.</summary>
    function Supports(const Criterion:TRuneHeaderCriterion):Boolean;
    /// <summary>Check supplied columns match the declared filter projection.</summary>
    function MatchesColumns(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
    /// <summary>Compare the exact choice payload and revision represented by this filter column profile.</summary>
    function MatchesChoices(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
    /// <summary>Validate this filter column profile against the supplied authoritative snapshot or token.</summary>
    procedure ValidateFor(const Col:TRuneHeaderColumn);
    /// <summary>Compare this filter column profile with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
  end;
  /// <summary>Ordered filter column profile values in the detached filter column profiles model.</summary>
  TRuneIntegratedFilterColumnProfiles=array of TRuneIntegratedFilterColumnProfile;
  /// <summary>Owner-supplied subset of the existing typed column permissions; disabled by default.</summary>
  TRuneIntegratedFilterProfile=record
    Enabled:Boolean;
    Columns:TRuneIntegratedFilterColumnProfiles;
    /// <summary>Return a detached copy of this filter profile, preserving its typed content.</summary>
    function Clone:TRuneIntegratedFilterProfile;
    /// <summary>Count actual finite universe array allocations across this profile.</summary>
    function FiniteAllocatedBytes:Int64;
    /// <summary>Validate this filter profile against the supplied authoritative snapshot or token.</summary>
    procedure ValidateFor(const State:TRuneHeaderSnapshot);
    /// <summary>Return detached filter profile for the exact column key.</summary>
    function ForColumn(const Key:TRuneTableKey):TRuneIntegratedFilterColumnProfile;
  end;
  /// <summary>Exact readback for one stable column. Opaque never exposes a surrogate typed criterion.</summary>
  TRuneIntegratedFilterColumnProjection=record
    Profile:TRuneIntegratedFilterColumnProfile;
    Kind:TRuneIntegratedFilterCommittedKind;
    Criterion:TRuneHeaderCriterion;
    Summary:string;
    /// <summary>Validate this filter column projection against its declared structural contract; reject invalid values.</summary>
    procedure Validate(const Key:TRuneTableKey;Active:Boolean;const ActualSummary:string);
    /// <summary>Compare this filter column projection with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedFilterColumnProjection):Boolean;
    /// <summary>Presentation only; null/blank/opaque committed state is clear-only for this popup.</summary>
    function DatePickerAvailable:Boolean;
    /// <summary>Check whether the column declares bounded facet capability.</summary>
    function FacetAvailable:Boolean; // presentation only; no native authority until witness phase
    /// <summary>Check whether the column declares paged facet capability.</summary>
    function PagedFacetAvailable:Boolean; // read access, not source edit authority
  end;
  /// <summary>Ordered filter column projection values in the detached filter columns model.</summary>
  TRuneIntegratedFilterColumns=array of TRuneIntegratedFilterColumnProjection;
  /// <summary>Detached filter header projection value in the integrated model; a value alone does not confer live owner authority.</summary>
  TRuneIntegratedFilterHeaderProjection=record
    Base:TRuneHeaderSnapshot; // projected catalog only, NOT the full source authority model
    Columns:TRuneIntegratedFilterColumns;
  end;

  /// <summary>Detached facet node value in the integrated model; a value alone does not confer live owner authority.</summary>
  TRuneIntegratedFacetNode=record
    Key:TRuneTableKey;Value:TRuneHeaderScalar;Caption:string;Enabled,HasRowCount:Boolean;RowCount:UInt64;
  end;
  /// <summary>Ordered facet node values in the detached facet nodes model.</summary>
  TRuneIntegratedFacetNodes=array of TRuneIntegratedFacetNode;
  /// <summary>Detached facet page value in the integrated model; a value alone does not confer live owner authority.</summary>
  TRuneIntegratedFacetPage=record
    Complete:Boolean;CatalogFingerprint:string;Total:Cardinal;Nodes:TRuneIntegratedFacetNodes;
    /// <summary>Return a detached copy of this facet page, preserving its typed content.</summary>
    function Clone:TRuneIntegratedFacetPage;
    /// <summary>Validate this facet page against its declared structural contract; reject invalid values.</summary>
    procedure Validate;
    /// <summary>Validate this facet page against the supplied authoritative snapshot or token.</summary>
    procedure ValidateFor(const Token:TRuneIntegratedFacetToken;const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile);
    /// <summary>Compare this facet page with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedFacetPage):Boolean;
    /// <summary>Count encoded text units in the detached payload.</summary>
    function TextUnits:Int64;
    /// <summary>Encode this facet page in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Detached facet page reply value in the integrated model; a value alone does not confer live owner authority.</summary>
  TRuneIntegratedFacetPageReply=record
    Publication:TRuneIntegratedFacetPublicationId;Page:TRuneIntegratedFacetPage;
  end;
  /// <summary>Named facet token op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedFacetTokenOp=(riftoBegin,riftoCancel,riftoReject);
  /// <summary>Named facet publication op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedFacetPublicationOp=(rifpoPage,rifpoAdopt);
  /// <summary>C1 first slice: one immutable relation on an exact displayed master occurrence.</summary>
  TRuneIntegratedDetailRelation=record
    Occurrence,Slot:string;
    Revision:UInt64;
    /// <summary>Check structural validity of this detail relation; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail relation with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailRelation):Boolean;
  end;
  /// <summary>Ordered detail relation values in the detached detail relations model.</summary>
  TRuneIntegratedDetailRelations=array of TRuneIntegratedDetailRelation;
  /// <summary>Exactly one child path component; ordinary root Scope remains depth zero.</summary>
  TRuneIntegratedDetailInstance=record
    Root,MasterOccurrence,Relation:string;
    /// <summary>Check structural validity of this detail instance; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail instance with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailInstance):Boolean;
    /// <summary>Encode this detail instance in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Issued read-only child load identity tied to exact parent and relation.</summary>
  TRuneIntegratedDetailLoadToken=record
    Parent:TRuneIntegratedScope;
    ParentPair:TRuneIntegratedPairStamp;
    Instance:TRuneIntegratedDetailInstance;
    RelationRevision,RegistryIncarnation,Nonce:UInt64;
    /// <summary>Check structural validity of this detail load token; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail load token with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Check this detail load token against the supplied exact binding identity.</summary>
    function MatchesBinding(const RootScope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;
      Incarnation:UInt64;const Relations:TRuneIntegratedDetailRelations):Boolean;
    /// <summary>Encode this detail load token in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Native-issued child scope. It can share the parent's attachment, never its identity.</summary>
  TRuneIntegratedDetailScope=record
    Instance:TRuneIntegratedDetailInstance;
    Lease,OwnerIncarnation,Attachment,DocumentGeneration:UInt64;
    /// <summary>Check structural validity of this detail scope; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail scope with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailScope):Boolean;
    /// <summary>Compare the supplied token with the token identity in this detail scope.</summary>
    function MatchesToken(const Token:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Encode this detail scope in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Install-only child publication; no ordinary root publication parser or Refresh authority.</summary>
  TRuneIntegratedDetailPublicationId=record
    Serial:UInt64;
    Scope:TRuneIntegratedDetailScope;
    PriorBody:TRuneIntegratedBodyStamp;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Check structural validity of this detail publication id; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail publication id with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailPublicationId):Boolean;
    /// <summary>Compare the supplied token with the token identity in this detail publication id.</summary>
    function MatchesToken(const Token:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Encode this detail publication id in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Named detail terminal kind alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedDetailTerminalKind=(ridtCancelled,ridtRejected,ridtDiscarded,ridtCollapsed);
  /// <summary>Exact delivered terminal identity, retained until native acknowledges this same identity.</summary>
  TRuneIntegratedDetailTerminal=record
    Token:TRuneIntegratedDetailLoadToken;
    Kind:TRuneIntegratedDetailTerminalKind;
    HasPublication:Boolean;
    Publication:TRuneIntegratedDetailPublicationId;
    /// <summary>Check structural validity of this detail terminal; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail terminal with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTerminal):Boolean;
    /// <summary>Encode this detail terminal in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Current depth-one child registry readback with pending and terminal state.</summary>
  TRuneIntegratedDetailRegistryRead=record
    Scope:TRuneIntegratedScope;
    Enabled,HasPending,HasMounted,HasTerminal,TerminalAcknowledged:Boolean;
    ParentPair:TRuneIntegratedPairStamp;
    RegistryIncarnation:UInt64;
    Pending,Mounted:TRuneIntegratedDetailLoadToken;
    Terminal:TRuneIntegratedDetailTerminal;
    /// <summary>Check this detail registry read against the supplied exact binding identity.</summary>
    function MatchesBinding(const RootScope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Check whether this detail registry read identifies the supplied pending token.</summary>
    function MatchesPending(const Token:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Check the exact observed mounted child against supplied expected identity.</summary>
    function MatchesMounted(const Token:TRuneIntegratedDetailLoadToken):Boolean;
    /// <summary>Check terminal identity and disposition against supplied expected terminal.</summary>
    function MatchesTerminal(const Token:TRuneIntegratedDetailLoadToken):Boolean;
  end;
  /// <summary>Detached child header/body readback tied to exact parent publication.</summary>
  TRuneIntegratedDetailChildRead=record
    Scope:TRuneIntegratedDetailScope;
    BodyStamp:TRuneIntegratedBodyStamp;
    HasPair,SourceUncertain,Retired:Boolean;
    Actual:TRuneIntegratedPairStamp;
    ProjectedHeader:string;
    Body:TRuneIntegratedBodyValue;
    PublicationPhase:TRuneIntegratedPublicationPhase;
    Publication:TRuneIntegratedDetailPublicationId;
    /// <summary>Check resolved identity and payload against the supplied expected values.</summary>
    function MatchesResolved(const Token:TRuneIntegratedDetailLoadToken;
      const Header:TRuneHeaderSnapshot;const ExpectedBody:TRuneIntegratedBodyValue):Boolean;
  end;
  /// <summary>Named detail catalogue op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedDetailCatalogueOp=(ridcoEnable,ridcoRebind);
  /// <summary>Named detail token op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedDetailTokenOp=(ridtoChild,ridtoCancel);
  /// <summary>Named detail publication op alternatives; interpret them within the corresponding typed owner or wire contract.</summary>
  TRuneIntegratedDetailPublicationOp=(ridpoAdopt,ridpoDiscard);

  /// <summary>C2 passive tree path: exact opaque occurrence and relation, never a raw root name.</summary>
  TRuneIntegratedDetailTreeOccurrence=record
    MasterOccurrence,Relation:string;
    /// <summary>Check structural validity of this detail tree occurrence; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree occurrence with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTreeOccurrence):Boolean;
  end;
  /// <summary>Bounded ordered opaque occurrence and relation path, at most two levels.</summary>
  TRuneIntegratedDetailTreePath=record
    Count:Integer;
    Parts:array[0..1]of TRuneIntegratedDetailTreeOccurrence;
    /// <summary>Check structural validity of this detail tree path; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree path with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTreePath):Boolean;
    /// <summary>Check whether this exact occurrence path extends supplied parent path.</summary>
    function Extends(const Parent:TRuneIntegratedDetailTreePath):Boolean;
    /// <summary>Encode this detail tree path in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Native-issued external branch identity, not a public root scope.</summary>
  TRuneIntegratedDetailTreeBranchScope=record
    Root:TRuneIntegratedScope;
    Registry,Lease,SourceIncarnation:UInt64;
    Path:TRuneIntegratedDetailTreePath;
    /// <summary>Check structural validity of this detail tree branch scope; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree branch scope with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTreeBranchScope):Boolean;
    /// <summary>Check whether this branch is a descendant of supplied branch identity.</summary>
    function Under(const Parent:TRuneIntegratedDetailTreeBranchScope):Boolean;
    /// <summary>Encode this detail tree branch scope in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Distinguishes invalid, root-parent and mounted-branch-parent identities.</summary>
  TRuneIntegratedDetailTreeParentKind=(ridtpkNone,ridtpkRoot,ridtpkBranch);
  /// <summary>Discriminated root or branch parent identity for one nested read.</summary>
  TRuneIntegratedDetailTreeParent=record
    Kind:TRuneIntegratedDetailTreeParentKind;
    Root:TRuneIntegratedScope;
    Branch:TRuneIntegratedDetailTreeBranchScope;
    /// <summary>Check structural validity of this detail tree parent; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree parent with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTreeParent):Boolean;
    /// <summary>Encode this detail tree parent in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Issued nested read token carrying root, registry, parent pair, occurrence path and relation revision.</summary>
  TRuneIntegratedDetailTreeToken=record
    Root:TRuneIntegratedScope;
    Registry,Nonce:UInt64;
    Parent:TRuneIntegratedDetailTreeParent;
    ParentPair:TRuneIntegratedPairStamp;
    Path:TRuneIntegratedDetailTreePath;
    RelationRevision:UInt64;
    /// <summary>Check structural validity of this detail tree token; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree token with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTreeToken):Boolean;
    /// <summary>Check token against declared parent relation and revision.</summary>
    function MatchesRelation(const Relations:TRuneIntegratedDetailRelations):Boolean;
    /// <summary>Encode this detail tree token in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Exact nested mount identity binding load token, branch scope and published pair.</summary>
  TRuneIntegratedDetailTreePublication=record
    Serial:UInt64;
    Token:TRuneIntegratedDetailTreeToken;
    Scope:TRuneIntegratedDetailTreeBranchScope;
    Pair:TRuneIntegratedPairStamp;
    /// <summary>Check structural validity of this detail tree publication; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree publication with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTreePublication):Boolean;
    /// <summary>Encode this detail tree publication in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Definite nested read or collapse outcomes, not a source effect.</summary>
  TRuneIntegratedDetailTreeTerminalKind=(ridttkNone,ridttkCancelled,ridttkRejected,ridttkDiscarded,ridttkMounted,ridttkCollapsed);
  /// <summary>Full terminal identity; a later collapse uses the old load token and a NEW terminal serial.</summary>
  TRuneIntegratedDetailTreeTerminal=record
    Serial:UInt64;
    Token:TRuneIntegratedDetailTreeToken;
    Kind:TRuneIntegratedDetailTreeTerminalKind;
    HasPublication,HasActual:Boolean;
    Publication:TRuneIntegratedDetailTreePublication;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Check structural validity of this detail tree terminal; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Return the serial floor represented by this detail tree terminal.</summary>
    function Floor:UInt64;
    /// <summary>Compare this detail tree terminal with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTreeTerminal):Boolean;
    /// <summary>Encode this detail tree terminal in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Issued through staged read lifecycle; positive custody and natural return are separate.</summary>
  TRuneIntegratedDetailTreeReadPhase=(ridtrpNone,ridtrpIssued,ridtrpDelivered,ridtrpBorrowed,ridtrpReturned,ridtrpStaged);
  /// <summary>Outstanding passive nested read with phase, cancellation and staged publication identity.</summary>
  TRuneIntegratedDetailTreePending=record
    Token:TRuneIntegratedDetailTreeToken;
    Phase:TRuneIntegratedDetailTreeReadPhase;
    Cancel,HasPublication:Boolean;
    Publication:TRuneIntegratedDetailTreePublication;
    /// <summary>Check structural validity of this detail tree pending; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
  end;
  /// <summary>Mounted nested publication and current actual pair.</summary>
  TRuneIntegratedDetailTreeMount=record
    Publication:TRuneIntegratedDetailTreePublication;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Check structural validity of this detail tree mount; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree mount with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneIntegratedDetailTreeMount):Boolean;
  end;
  /// <summary>Ordered mounted nested publications and their current paired stamps.</summary>
  TRuneIntegratedDetailTreeMounts=array of TRuneIntegratedDetailTreeMount;
  /// <summary>Exact native readback. Structural validity alone never grants owner or renderer authority.</summary>
  TRuneIntegratedDetailTreeState=record
    Scope:TRuneIntegratedScope;
    Actual:TRuneIntegratedPairStamp;
    Enabled:Boolean;
    Registry:UInt64; // zero is explicit wire null
    HasPending:Boolean;
    Pending:TRuneIntegratedDetailTreePending;
    Mounted:TRuneIntegratedDetailTreeMounts;
    HasTerminal,HasLastAck:Boolean;
    Terminal,LastAck:TRuneIntegratedDetailTreeTerminal;
    /// <summary>Check the supplied token against the observed current pending identity in this detail tree state.</summary>
    function TokenCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
    /// <summary>Find the matching mounted branch index within this detail tree state.</summary>
    function MountIndex(const Branch:TRuneIntegratedDetailTreeBranchScope):Integer;
    /// <summary>Check structural validity of this detail tree state; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Check this detail tree state against the supplied exact binding identity.</summary>
    function MatchesBinding(const Root:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Check the retained ACK against the supplied exact terminal identity.</summary>
    function Acknowledged(const Identity:TRuneIntegratedDetailTreeTerminal):Boolean;
  end;
  /// <summary>Detached passive child readback; Adopted is a readback flag only.</summary>
  TRuneIntegratedDetailTreeChild=record
    Publication:TRuneIntegratedDetailTreePublication;
    Actual:TRuneIntegratedPairStamp;
    Adopted:Boolean;
    Header:TRuneHeaderSnapshot;
    Body:TRuneIntegratedBodyValue;
    Relations:TRuneIntegratedDetailRelations;
    /// <summary>Check resolved identity and payload against the supplied expected values.</summary>
    function MatchesResolved(const Token:TRuneIntegratedDetailTreeToken;const ExpectedHeader:TRuneHeaderSnapshot;
      const ExpectedBody:TRuneIntegratedBodyValue;const ExpectedRelations:TRuneIntegratedDetailRelations):Boolean;
  end;
  /// <summary>Named passive V1 lifecycle operations; no arbitrary child mutation.</summary>
  TRuneIntegratedDetailTreeRequestKind=(ridtrokNone,ridtrokEnable,ridtrokRebind,ridtrokState,ridtrokChild,
    ridtrokBeginRead,ridtrokReturned,ridtrokResolve,ridtrokReject,ridtrokCancel,ridtrokAdopt,ridtrokDiscard,
    ridtrokCollapse,ridtrokDisable,ridtrokAck);
  /// <summary>Version-1 named lifecycle packet. No raw/public Load operation and no child mutation.</summary>
  TRuneIntegratedDetailTreeRequest=record
    Kind:TRuneIntegratedDetailTreeRequestKind;
    Scope:TRuneIntegratedScope;
    Expected,Actual:TRuneIntegratedPairStamp;
    Registry:UInt64;
    Relations:TRuneIntegratedDetailRelations;
    Token:TRuneIntegratedDetailTreeToken;
    Header:TRuneHeaderSnapshot;
    Body:TRuneIntegratedBodyValue;
    Publication:TRuneIntegratedDetailTreePublication;
    Branch:TRuneIntegratedDetailTreeBranchScope;
    Terminal:TRuneIntegratedDetailTreeTerminal;
    /// <summary>Validate this detail tree request against its declared structural contract; reject invalid values.</summary>
    procedure Validate;
    /// <summary>Identify read-only operations in this detail tree request; does not confer receiver authority.</summary>
    function ReadOnly:Boolean;
    /// <summary>Return the root scope encoded by this detail tree request.</summary>
    function RootScope:TRuneIntegratedScope;
    /// <summary>Encode this detail tree request in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;

  /// <summary>Actual provider-issued observation. Never derive these from a native Pair.</summary>
  TRuneDetailTreeV2Witness=record
    InstanceId,Lifetime,Revision:UInt64;
    /// <summary>Check structural validity of this detail tree V2 witness; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare actual provider instance and lifetime without requiring equal revision.</summary>
    function SameLifetime(const Other:TRuneDetailTreeV2Witness):Boolean;
    /// <summary>Compare this detail tree V2 witness with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneDetailTreeV2Witness):Boolean;
    /// <summary>Check exact one-step successor of the same provider lifetime.</summary>
    function Advances(const Other:TRuneDetailTreeV2Witness):Boolean;
    /// <summary>Encode this detail tree V2 witness in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Selection-only C2 view; no stock body commands, filters or arbitrary edit.</summary>
  TRuneDetailTreeV2View=record
    Interactive,ClearAllowed,HasTarget:Boolean;
    Mode:TRuneIntegratedBodySelectionMode;
    SelectionEpoch:UInt64;
    Target:TRuneIntegratedBodyTarget;
    /// <summary>Check structural compatibility of this detail tree V2 view with the supplied value.</summary>
    function ValidFor(const Body:TRuneIntegratedBodyValue):Boolean;
    /// <summary>Compare policy fields of this detail tree V2 view separately from mutable state.</summary>
    function SamePolicy(const Other:TRuneDetailTreeV2View):Boolean;
    /// <summary>Compare this detail tree V2 view with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneDetailTreeV2View):Boolean;
    /// <summary>Encode this detail tree V2 view in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Select or clear typed child selection; none is not an executable action.</summary>
  TRuneDetailTreeV2ActionKind=(rdv2akNone,rdv2akSelect,rdv2akClearSelection);
  /// <summary>One typed child selection proposal; arbitrary filter, sort and stock body commands are not supported.</summary>
  TRuneDetailTreeV2Action=record
    Kind:TRuneDetailTreeV2ActionKind;
    Target:TRuneIntegratedBodyTarget;
    /// <summary>Check structural validity of this detail tree V2 action; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree V2 action with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneDetailTreeV2Action):Boolean;
    /// <summary>Encode this detail tree V2 action in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Native-issued leaf receipt binding branch, immutable mount, expected current pair and exact proposed action.</summary>
  TRuneDetailTreeV2Receipt=record
    Serial,Registry:UInt64;
    Root:TRuneIntegratedScope;
    Branch:TRuneIntegratedDetailTreeBranchScope;
    Mount:TRuneIntegratedDetailTreePublication;
    Expected:TRuneIntegratedPairStamp;
    Action:TRuneDetailTreeV2Action;
    /// <summary>Check structural validity of this detail tree V2 receipt; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Check proposed committed pair against receipt successor constraints.</summary>
    function CommittedPair(const Actual:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Compare this detail tree V2 receipt with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneDetailTreeV2Receipt):Boolean;
    /// <summary>Encode this detail tree V2 receipt in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Detached complete passive Header/Body plus distinct typed selection and observed provider witness.</summary>
  TRuneDetailTreeV2Snapshot=record
    Header:TRuneHeaderSnapshot;
    Body:TRuneIntegratedBodyValue;
    Relations:TRuneIntegratedDetailRelations;
    View:TRuneDetailTreeV2View;
    Witness:TRuneDetailTreeV2Witness;
    /// <summary>Return a detached copy of this detail tree V2 snapshot, preserving its typed content.</summary>
    function Clone:TRuneDetailTreeV2Snapshot;
    /// <summary>Validate this detail tree V2 snapshot against its declared structural contract; reject invalid values.</summary>
    procedure Validate(const Token:TRuneIntegratedDetailTreeToken);
    /// <summary>Compare detached payload content separately from other witness or identity state.</summary>
    function SamePayload(const Other:TRuneDetailTreeV2Snapshot):Boolean;
    /// <summary>Compare this detail tree V2 snapshot with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneDetailTreeV2Snapshot):Boolean;
    /// <summary>Check whether detached snapshot admits exact proposed leaf selection.</summary>
    function Accepts(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
    /// <summary>Check post-snapshot is the exact allowed selection successor and preserves unrelated payload.</summary>
    function ExactCommit(const Receipt:TRuneDetailTreeV2Receipt;const After:TRuneDetailTreeV2Snapshot):Boolean;
    /// <summary>Encode detached snapshot fields for the supplied exact load token.</summary>
    function ToFieldsJson(const Token:TRuneIntegratedDetailTreeToken):string;
  end;
  /// <summary>Actual owner effect observation, independent of natural source return and terminal ACK.</summary>
  TRuneDetailTreeV2Effect=(rdv2eUnknown,rdv2eNotApplied,rdv2eRejected,rdv2eCommitted);
  /// <summary>Definite leaf terminal disposition; cancellation and rejection differ from commit.</summary>
  TRuneDetailTreeV2Outcome=(rdv2oNone,rdv2oCommitted,rdv2oRejected,rdv2oCancelled);
  /// <summary>Exact leaf terminal identity and actual pair to acknowledge once.</summary>
  TRuneDetailTreeV2Terminal=record
    Receipt:TRuneDetailTreeV2Receipt;
    Outcome:TRuneDetailTreeV2Outcome;
    Actual:TRuneIntegratedPairStamp;
    /// <summary>Check structural validity of this detail tree V2 terminal; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree V2 terminal with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneDetailTreeV2Terminal):Boolean;
    /// <summary>Encode this detail tree V2 terminal in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Leaf receipt custody phases including uncertain effect or return that must stay held.</summary>
  TRuneDetailTreeV2Phase=(rdv2pNone,rdv2pIssued,rdv2pDelivered,rdv2pBorrowed,rdv2pReturned,rdv2pStaged,rdv2pUncertain);
  /// <summary>Live receipt-specific worker observation. Echoes custody only, not source authority.</summary>
  TRuneDetailTreeV2LeafState=record
    Receipt:TRuneDetailTreeV2Receipt;
    Phase:TRuneDetailTreeV2Phase;
    HasEffect,Returned,HasTerminal,HasLastAck:Boolean;
    Effect:TRuneDetailTreeV2Effect;
    Terminal,LastAck:TRuneDetailTreeV2Terminal;
    Witness:TRuneDetailTreeV2Witness;
    BorrowId:UInt64; // exact required wire null maps to zero
    /// <summary>Check structural validity of this detail tree V2 leaf state; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare receipt, phase, effect, natural return, witness and borrow ID against expected debt.</summary>
    function DebtMatches(const R:TRuneDetailTreeV2Receipt;APhase:TRuneDetailTreeV2Phase;
      AHasEffect:Boolean;AEffect:TRuneDetailTreeV2Effect;AReturned:Boolean;
      const AWitness:TRuneDetailTreeV2Witness;ABorrowId:UInt64):Boolean;
    /// <summary>Compare exact terminal or last ACK with expected witness and retained borrow.</summary>
    function TerminalMatches(const T:TRuneDetailTreeV2Terminal;Acknowledged:Boolean;
      const AWitness:TRuneDetailTreeV2Witness;ABorrowId:UInt64):Boolean;
  end;
  /// <summary>Distinguishes stable, staged, previous passive and adopted-awaiting-ACK payload roles.</summary>
  TRuneDetailTreeV2ChildRole=(rdv2crNone,rdv2crLoadStaged,rdv2crStable,rdv2crPreviousPassive,rdv2crStaged,rdv2crAdoptedAwaitAck);
  /// <summary>Receipt-specific child payload and role; bind its independent owner witness through leaf state.</summary>
  TRuneDetailTreeV2LeafChild=record
    Receipt:TRuneDetailTreeV2Receipt;
    Role:TRuneDetailTreeV2ChildRole;
    Pair:TRuneIntegratedPairStamp;
    Payload:TRuneDetailTreeV2Snapshot; // no witness on leaf_child wire; bind exact separate LeafState
    /// <summary>Compare this detail tree V2 leaf child with the supplied value using its exact matching contract.</summary>
    function Matches(const R:TRuneDetailTreeV2Receipt;ARole:TRuneDetailTreeV2ChildRole;
      const APair:TRuneIntegratedPairStamp;const ExpectedPayload:TRuneDetailTreeV2Snapshot):Boolean;
  end;
  /// <summary>Named leaf lifecycle operations; no fabricated selection or untyped action.</summary>
  TRuneDetailTreeV2LeafOp=(rdv2loNone,rdv2loState,rdv2loChild,rdv2loBegin,rdv2loDecline,
    rdv2loEffect,rdv2loReturned,rdv2loResolve,rdv2loAdopt,rdv2loAck);
  /// <summary>Live V2 leaf request only; disjoint envelope from passive V1.</summary>
  TRuneDetailTreeV2LeafRequest=record
    Kind:TRuneDetailTreeV2LeafOp;
    Receipt:TRuneDetailTreeV2Receipt;
    Detached:TRuneDetailTreeV2Snapshot;
    Witness:TRuneDetailTreeV2Witness;
    BorrowId:UInt64;
    Effect:TRuneDetailTreeV2Effect;
    Actual:TRuneIntegratedPairStamp;
    Terminal:TRuneDetailTreeV2Terminal;
    /// <summary>Validate this detail tree V2 leaf request against its declared structural contract; reject invalid values.</summary>
    procedure Validate;
    /// <summary>Return the root scope encoded by this detail tree V2 leaf request.</summary>
    function RootScope:TRuneIntegratedScope;
    /// <summary>Identify read-only operations in this detail tree V2 leaf request; does not confer receiver authority.</summary>
    function ReadOnly:Boolean;
    /// <summary>Encode this detail tree V2 leaf request in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;

  /// <summary>Live stable-only family readback. Any debt/terminal or nonstable mount is deliberately refused.</summary>
  TRuneDetailTreeV2StableMount=record
    Publication:TRuneIntegratedDetailTreePublication;
    Pair:TRuneIntegratedPairStamp;
    Witness:TRuneDetailTreeV2Witness;
  end;
  /// <summary>Stable-only family readback including exact mounts and last acknowledged terminal.</summary>
  TRuneDetailTreeV2StableFamily=record
    Scope:TRuneIntegratedScope;
    Actual:TRuneIntegratedPairStamp;
    Enabled:Boolean;
    Registry:UInt64;
    Mounted:array of TRuneDetailTreeV2StableMount;
    HasLastAck,LastLeaf:Boolean;
    LastAckLeaf:TRuneDetailTreeV2Terminal;
    LastAckRead:TRuneIntegratedDetailTreeTerminal;
    /// <summary>Check observed stable mount publication, current pair and provider witness.</summary>
    function MatchesMount(const P:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp;
      const Witness:TRuneDetailTreeV2Witness):Boolean;
  end;
  /// <summary>Detached mounted child payload associated with publication, current pair and declared role.</summary>
  TRuneDetailTreeV2MountedChild=record
    Mount:TRuneIntegratedDetailTreePublication;
    Role:TRuneDetailTreeV2ChildRole;
    Pair:TRuneIntegratedPairStamp;
    Payload:TRuneDetailTreeV2Snapshot;
    /// <summary>Compare this detail tree V2 mounted child with the supplied value using its exact matching contract.</summary>
    function Matches(const P:TRuneIntegratedDetailTreePublication;const Actual:TRuneIntegratedPairStamp;
      const Expected:TRuneDetailTreeV2Snapshot):Boolean;
  end;

  /// <summary>Discriminator for empty, passive-read and leaf-action family state arms.</summary>
  TRuneDetailTreeV2FamilyUnion=(rdv2fuNone,rdv2fuRead,rdv2fuLeaf);
  /// <summary>Disjoint read or leaf terminal identity; one matching ACK settles the matching arm.</summary>
  TRuneDetailTreeV2FamilyTerminal=record
    Kind:TRuneDetailTreeV2FamilyUnion;
    Read:TRuneIntegratedDetailTreeTerminal;
    Leaf:TRuneDetailTreeV2Terminal;
    /// <summary>Check structural validity of this detail tree V2 family terminal; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Compare this detail tree V2 family terminal with the supplied value using its exact matching contract.</summary>
    function Matches(const Other:TRuneDetailTreeV2FamilyTerminal):Boolean;
    /// <summary>Return root from selected family terminal arm.</summary>
    function Root:TRuneIntegratedScope;
    /// <summary>Return registry identity from selected family terminal arm.</summary>
    function Registry:UInt64;
    /// <summary>Return the serial floor represented by this detail tree V2 family terminal.</summary>
    function Floor:UInt64;
    /// <summary>Return terminal serial from selected family terminal arm.</summary>
    function Serial:UInt64;
    /// <summary>Encode this detail tree V2 family terminal in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;
  /// <summary>Unsettled read or leaf-action custody with explicit phase and effect/return fields.</summary>
  TRuneDetailTreeV2FamilyDebt=record
    Kind:TRuneDetailTreeV2FamilyUnion;
    Read:TRuneIntegratedDetailTreePending;
    LeafReceipt:TRuneDetailTreeV2Receipt;
    LeafPhase:TRuneDetailTreeV2Phase;
    HasEffect,Returned:Boolean;
    Effect:TRuneDetailTreeV2Effect;
    /// <summary>Check structural validity of this detail tree V2 family debt; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
  end;
  /// <summary>Observed mount role, actual/previous/candidate pairs and captured witness for the display role; independent source observation remains required.</summary>
  TRuneDetailTreeV2FamilyMount=record
    Publication:TRuneIntegratedDetailTreePublication;
    Role:TRuneDetailTreeV2ChildRole;
    Actual,Previous,Candidate:TRuneIntegratedPairStamp;
    Witness:TRuneDetailTreeV2Witness;
    /// <summary>Check structural validity of this detail tree V2 family mount; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Return pair associated with observed mount role for presentation.</summary>
    function DisplayPair:TRuneIntegratedPairStamp;
    /// <summary>Check whether mount has stable role and compatible pair state.</summary>
    function Stable:Boolean;
  end;
  /// <summary>Full live V2 family observation, every role and witness retained; no source authority.</summary>
  TRuneDetailTreeV2FamilyState=record
    Scope:TRuneIntegratedScope;
    Actual:TRuneIntegratedPairStamp;
    Enabled:Boolean;
    Registry:UInt64;
    Debt:TRuneDetailTreeV2FamilyDebt;
    Mounted:array of TRuneDetailTreeV2FamilyMount;
    Terminal,LastAck:TRuneDetailTreeV2FamilyTerminal;
    /// <summary>Check structural validity of this detail tree V2 family state; owner currentness is a separate proof.</summary>
    function Valid:Boolean;
    /// <summary>Check whether family observes no outstanding read or leaf-action debt.</summary>
    function Idle:Boolean;
    /// <summary>Check this detail tree V2 family state against the supplied exact binding identity.</summary>
    function MatchesBinding(const Root:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
    /// <summary>Find the matching mounted branch index within this detail tree V2 family state.</summary>
    function MountIndex(const Scope:TRuneIntegratedDetailTreeBranchScope):Integer;
    /// <summary>Check the supplied token against the observed current pending identity in this detail tree V2 family state.</summary>
    function TokenCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
    /// <summary>Check the retained ACK against the supplied exact terminal identity.</summary>
    function Acknowledged(const Identity:TRuneDetailTreeV2FamilyTerminal):Boolean;
  end;
  /// <summary>Named V2 family read, publication, cancellation, collapse, disable and ACK operations.</summary>
  TRuneDetailTreeV2ReadOp=(rdv2roNone,rdv2roEnable,rdv2roRebind,rdv2roState,rdv2roChild,rdv2roChildCurrent,
    rdv2roBegin,rdv2roReturned,rdv2roResolve,rdv2roReject,rdv2roCancel,rdv2roAdopt,rdv2roDiscard,rdv2roCollapse,rdv2roDisable,rdv2roAck);
  /// <summary>Typed V2 family read/lifecycle packet, separate from the leaf mutation envelope.</summary>
  TRuneDetailTreeV2ReadRequest=record
    Kind:TRuneDetailTreeV2ReadOp;
    Scope:TRuneIntegratedScope;
    Expected,Actual:TRuneIntegratedPairStamp;
    Registry:UInt64;
    Relations:TRuneIntegratedDetailRelations;
    Token:TRuneIntegratedDetailTreeToken;
    Detached:TRuneDetailTreeV2Snapshot;
    Publication:TRuneIntegratedDetailTreePublication;
    Witness:TRuneDetailTreeV2Witness;
    Branch:TRuneIntegratedDetailTreeBranchScope;
    Terminal:TRuneDetailTreeV2FamilyTerminal;
    /// <summary>Validate this detail tree V2 read request against its declared structural contract; reject invalid values.</summary>
    procedure Validate;
    /// <summary>Return the root scope encoded by this detail tree V2 read request.</summary>
    function RootScope:TRuneIntegratedScope;
    /// <summary>Identify read-only operations in this detail tree V2 read request; does not confer receiver authority.</summary>
    function ReadOnly:Boolean;
    /// <summary>Encode this detail tree V2 read request in its declared JSON wire shape; serialization does not dispatch it.</summary>
    function ToJson:string;
  end;

/// <summary>Project only the reviewed chooser capabilities; keep full typed filters in the owner model.</summary>
function RuneIntegratedHeaderJson(const State:TRuneHeaderSnapshot):string;
/// <summary>Validate the exact chooser-only subset and complete mutable visibility set.</summary>
procedure ValidateRuneIntegratedAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot);
/// <summary>Normalize an explicit owner width request before reserving one receipt.</summary>
/// <remarks>Detached only: check raw per-column DIP bounds and permissions separately. PixelPPI is the owner storage scale; the request carries the canonical DIP.</remarks>
function RuneIntegratedNormalizeColumnWidth(const Column:TRuneHeaderColumn;RawWidthDIP:Single):Single;
/// <summary>Return the exact integer physical pixels of one canonical opted-in width.</summary>
function RuneIntegratedColumnWidthPixels(const Column:TRuneHeaderColumn;WidthDIP:Single):Integer;
/// <summary>Validate a canonical width against the exact retained projected root before any reservation.</summary>
procedure ValidateRuneIntegratedProgrammaticWidthFor(const Action:TRuneHeaderAction;const State:TRuneIntegratedReadState);
/// <summary>Build the typed action JSON packet bound to its supplied identity; does not dispatch it.</summary>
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
/// <summary>Build the typed get JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedGetJson(const Root:string):string;
/// <summary>Build the typed register JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedRegisterJson(const Root:string;const Expected:TRuneIntegratedBodyStamp):string;
/// <summary>Build the typed abort registration JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedAbortRegistrationJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Build the typed install JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedInstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
  const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Publish an already-authoritative owner snapshot against the exact previous paired state; no Apply or input proof.</summary>
function RuneIntegratedRefreshJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp;
  const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Request one exact owner-origin width receipt. Status does not imply a source effect.</summary>
function RuneIntegratedProgrammaticWidthJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp;
  const Action:TRuneHeaderAction):string;
/// <summary>Parse and validate the typed programmatic width request wire reply or request.</summary>
function ReadRuneIntegratedProgrammaticWidthRequest(const Json:string;out Scope:TRuneIntegratedScope;
  out Expected:TRuneIntegratedPairStamp;out Action:TRuneHeaderAction):Boolean;
/// <summary>Build the typed receipt JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedReceiptJson(Op:TRuneIntegratedReceiptOp;const Receipt:TRuneIntegratedReceipt):string;
/// <summary>Build the typed publication JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedPublicationJson(Op:TRuneIntegratedPublicationOp;const Id:TRuneIntegratedPublicationId):string;
/// <summary>Build the typed mark effect JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedMarkEffectJson(const Receipt:TRuneIntegratedReceipt;Effect:TRuneHeaderEffect):string;
/// <summary>Build the typed publish JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedPublishJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;
  const Body:TRuneIntegratedBodyValue):string;
/// <summary>Build the typed adopted JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedAdoptedJson(const Receipt:TRuneIntegratedReceipt;const Actual:TRuneIntegratedPairStamp):string;
/// <summary>Build the typed finish JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedFinishJson(const Receipt:TRuneIntegratedReceipt;Effect:TRuneHeaderEffect;View:TRuneHeaderViewResult):string;
/// <summary>Build the typed retire at JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedRetireAtJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp):string;
/// <summary>Decode and validate the typed receipt from a JSON value.</summary>
function ReadRuneIntegratedReceiptValue(N:TRuneJsonValue;InlineB1:Boolean):TRuneIntegratedReceipt;
/// <summary>Parse and validate the typed receipt wire reply or request.</summary>
function ReadRuneIntegratedReceipt(const Json:string;InlineB1:Boolean=False):TRuneIntegratedReceipt;
/// <summary>Parse and validate the typed transaction wire reply or request.</summary>
function ReadRuneIntegratedTransaction(const Json:string;InlineB1:Boolean=False):TRuneIntegratedTransaction;
/// <summary>Structural exact paged receipt identity; not native admission.</summary>
function RuneIntegratedPagedOwnerReceiptValid(const Receipt:TRuneIntegratedReceipt):Boolean;
/// <summary>Exact known terminal shape and receipt identity; not native acknowledgement.</summary>
function RuneIntegratedPagedOwnerTerminalValid(const Terminal:TRuneIntegratedTransaction;const Receipt:TRuneIntegratedReceipt):Boolean;
/// <summary>Compare two exact known terminal values including explicit actual-pair presence.</summary>
function RuneIntegratedPagedOwnerTerminalMatches(const A,B:TRuneIntegratedTransaction):Boolean;
/// <summary>Distinguish the initial adopted-to-terminal Finish from terminal acknowledgement.</summary>
function RuneIntegratedPagedOwnerInitialFinishAllowed(const Tx:TRuneIntegratedTransaction;const Receipt:TRuneIntegratedReceipt;const Request:string):Boolean;
/// <summary>Exact unspent receipt or definite rejected-current terminal; no owner effect or publication.</summary>
function RuneIntegratedPagedOwnerNoCallTransactionValid(const Tx:TRuneIntegratedTransaction;const Receipt:TRuneIntegratedReceipt):Boolean;
/// <summary>Only canonical own-root get or exact retained-receipt get in known no-hold admission.</summary>
function RuneIntegratedPagedOwnerNoHoldReadAllowed(const Receipt:TRuneIntegratedReceipt;const Request:string):Boolean;
/// <summary>Only canonical exact unspent decline in known no-hold admission.</summary>
function RuneIntegratedPagedOwnerNoHoldDeclineAllowed(const Tx:TRuneIntegratedTransaction;const Receipt:TRuneIntegratedReceipt;const Request:string):Boolean;
/// <summary>Parse and validate the typed publication wire reply or request.</summary>
function ReadRuneIntegratedPublication(const Json:string):TRuneIntegratedPublication;
/// <summary>Parse and validate the typed state wire reply or request.</summary>
function ReadRuneIntegratedState(const Json:string;InlineB1:Boolean=False):TRuneIntegratedReadState;
/// <summary>Parse and validate the typed body action profile wire reply or request.</summary>
function ReadRuneIntegratedBodyActionProfile(const Json:string):TRuneIntegratedBodyActionProfile;
/// <summary>Decode and validate the typed body receipt from a JSON value.</summary>
function ReadRuneIntegratedBodyReceiptValue(N:TRuneJsonValue):TRuneIntegratedBodyReceipt;
/// <summary>Recognize the typed body receipt shape without accepting another receipt family.</summary>
function IsRuneIntegratedBodyReceiptValue(N:TRuneJsonValue):Boolean;
/// <summary>Parse and validate the typed body receipt wire reply or request.</summary>
function ReadRuneIntegratedBodyReceipt(const Json:string):TRuneIntegratedBodyReceipt;
/// <summary>Parse and validate the typed body transaction wire reply or request.</summary>
function ReadRuneIntegratedBodyTransaction(const Json:string):TRuneIntegratedBodyTransaction;
/// <summary>Build the typed body receipt JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedBodyReceiptJson(Op:TRuneIntegratedBodyReceiptOp;const Receipt:TRuneIntegratedBodyReceipt):string;
/// <summary>Build the typed body mark JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedBodyMarkJson(const Receipt:TRuneIntegratedBodyReceipt;Effect:TRuneHeaderEffect):string;
/// <summary>Build the typed body adopt JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedBodyAdoptJson(const Receipt:TRuneIntegratedBodyReceipt;const Actual:TRuneIntegratedPairStamp):string;
/// <summary>Build the typed body ACK JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedBodyAckJson(const Terminal:TRuneIntegratedBodyTransaction):string;
/// <summary>Build the typed D1 install JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedD1InstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
 const Header:TRuneHeaderSnapshot;const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;
 const Body:TRuneIntegratedBodyValue):string;
/// <summary>Build the typed D1 refresh JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedD1RefreshJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp;
 const Header:TRuneHeaderSnapshot;const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;
 const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64=0):string;
/// <summary>Build the typed D1 publish header JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedD1PublishHeaderJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;
 const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64=0):string;
/// <summary>Build the typed D1 publish body JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedD1PublishBodyJson(const Receipt:TRuneIntegratedBodyReceipt;const Header:TRuneHeaderSnapshot;
 const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Build the typed D1 complete current JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedD1CompleteCurrentJson(const Receipt:TRuneIntegratedBodyReceipt;Effect:TRuneHeaderEffect;
 const Header:TRuneHeaderSnapshot;const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;
 const Body:TRuneIntegratedBodyValue):string;


/// <summary>Read-only child relation catalogue is bound to actual complete retained parent body.</summary>
procedure ValidateRuneIntegratedDetailRelations(const Relations:TRuneIntegratedDetailRelations;
  const ParentBody:TRuneIntegratedBodyValue);
/// <summary>No child input/Apply, B1 profile or mutable header permissions in the first C1 slice.</summary>
procedure ValidateRuneIntegratedDetailBody(const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue);
/// <summary>Build the typed detail catalogue JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedDetailCatalogueJson(Op:TRuneIntegratedDetailCatalogueOp;const Scope:TRuneIntegratedScope;
  const Pair:TRuneIntegratedPairStamp;const Relations:TRuneIntegratedDetailRelations;
  const ParentBody:TRuneIntegratedBodyValue):string;
/// <summary>Build the typed detail state JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedDetailStateJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Build the typed detail token JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedDetailTokenJson(Op:TRuneIntegratedDetailTokenOp;const Token:TRuneIntegratedDetailLoadToken):string;
/// <summary>Build the typed detail resolve JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedDetailResolveJson(const Token:TRuneIntegratedDetailLoadToken;
  const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Build the typed detail publication JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedDetailPublicationJson(Op:TRuneIntegratedDetailPublicationOp;
  const Token:TRuneIntegratedDetailLoadToken;const Publication:TRuneIntegratedDetailPublicationId):string;
/// <summary>Build the typed detail collapse JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedDetailCollapseJson(const Token:TRuneIntegratedDetailLoadToken;
  const Scope:TRuneIntegratedDetailScope;const Actual:TRuneIntegratedPairStamp):string;
/// <summary>Build the typed detail ACK JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedDetailAckJson(const Terminal:TRuneIntegratedDetailTerminal):string;
/// <summary>Build the typed detail disable JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedDetailDisableJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Parse and validate the typed detail token wire reply or request.</summary>
function ReadRuneIntegratedDetailToken(const Json:string):TRuneIntegratedDetailLoadToken;
/// <summary>Decode and validate the typed detail token from a JSON value.</summary>
function ReadRuneIntegratedDetailTokenValue(N:TRuneJsonValue):TRuneIntegratedDetailLoadToken;
/// <summary>Parse and validate the typed detail terminal wire reply or request.</summary>
function ReadRuneIntegratedDetailTerminal(const Json:string):TRuneIntegratedDetailTerminal;
/// <summary>Decode and validate the typed detail terminal from a JSON value.</summary>
function ReadRuneIntegratedDetailTerminalValue(N:TRuneJsonValue):TRuneIntegratedDetailTerminal;
/// <summary>Decode and validate the typed root scope from a JSON value.</summary>
function ReadRuneIntegratedRootScopeValue(N:TRuneJsonValue):TRuneIntegratedScope;
/// <summary>Decode and validate the typed facet token from a JSON value.</summary>
function ReadRuneIntegratedFacetTokenValue(N:TRuneJsonValue):TRuneIntegratedFacetToken;
/// <summary>Parse and validate the typed facet token wire reply or request.</summary>
function ReadRuneIntegratedFacetToken(const Json:string):TRuneIntegratedFacetToken;
/// <summary>Decode and validate the typed facet publication from a JSON value.</summary>
function ReadRuneIntegratedFacetPublicationValue(N:TRuneJsonValue):TRuneIntegratedFacetPublicationId;
/// <summary>Decode and validate the typed facet terminal from a JSON value.</summary>
function ReadRuneIntegratedFacetTerminalValue(N:TRuneJsonValue):TRuneIntegratedFacetTerminal;
/// <summary>Parse and validate the typed facet terminal wire reply or request.</summary>
function ReadRuneIntegratedFacetTerminal(const Json:string):TRuneIntegratedFacetTerminal;
/// <summary>Decode and validate the typed facet witness from a JSON value.</summary>
function ReadRuneIntegratedFacetWitnessValue(N:TRuneJsonValue):TRuneIntegratedFacetWitness;
/// <summary>Parse and validate the typed facet state wire reply or request.</summary>
function ReadRuneIntegratedFacetState(const Json:string):TRuneIntegratedFacetRegistryRead;
/// <summary>Parse and validate the typed facet page wire reply or request.</summary>
function ReadRuneIntegratedFacetPage(const Json:string):TRuneIntegratedFacetPageReply;
// Held paged wire: detached typed packets only; no public/native activation.
/// <summary>Decode and validate the typed paged catalogue from a JSON value.</summary>
function ReadRuneIntegratedPagedCatalogueValue(N:TRuneJsonValue):TRuneIntegratedPagedCatalogue;
/// <summary>Decode and validate the typed paged publication from a JSON value.</summary>
function ReadRuneIntegratedPagedPublicationValue(N:TRuneJsonValue):TRuneIntegratedPagedPublication;
/// <summary>Decode and validate the typed paged token from a JSON value.</summary>
function ReadRuneIntegratedPagedTokenValue(N:TRuneJsonValue):TRuneIntegratedPagedToken;
/// <summary>Parse and validate the typed paged token wire reply or request.</summary>
function ReadRuneIntegratedPagedToken(const Json:string):TRuneIntegratedPagedToken;
/// <summary>Decode and validate the typed paged terminal from a JSON value.</summary>
function ReadRuneIntegratedPagedTerminalValue(N:TRuneJsonValue):TRuneIntegratedPagedTerminal;
/// <summary>Parse and validate the typed paged terminal wire reply or request.</summary>
function ReadRuneIntegratedPagedTerminal(const Json:string):TRuneIntegratedPagedTerminal;
/// <summary>Parse and validate the typed paged state wire reply or request.</summary>
function ReadRuneIntegratedPagedState(const Json:string):TRuneIntegratedPagedState;
/// <summary>Parse and validate the typed paged page wire reply or request.</summary>
function ReadRuneIntegratedPagedPage(const Json:string):TRuneIntegratedPagedPageReply;
/// <summary>Decode and validate the typed paged witness from a JSON value.</summary>
function ReadRuneIntegratedPagedWitnessValue(N:TRuneJsonValue):TRuneIntegratedPagedWitness;
/// <summary>Parse and validate the typed paged witness wire reply or request.</summary>
function ReadRuneIntegratedPagedWitness(const Json:string):TRuneIntegratedPagedWitness;
/// <summary>Build the typed paged state JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedPagedStateJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Build the typed paged token JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedPagedTokenJson(Op:TRuneIntegratedPagedTokenOp;const Token:TRuneIntegratedPagedToken):string;
/// <summary>Build the typed paged publication JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedPagedPublicationJson(Op:TRuneIntegratedPagedPublicationOp;const Publication:TRuneIntegratedPagedPublication):string;
/// <summary>Build the typed paged resolve JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedPagedResolveJson(const Token:TRuneIntegratedPagedToken;const Page:TRuneIntegratedPagedPage;const Policy:TRuneIntegratedPagedValues):string;
/// <summary>Candidate for exact old ACK recovery; a positive native ACK is still required.</summary>
function RuneIntegratedPagedReplacementAckCandidate(const State:TRuneIntegratedPagedState;const Terminal:TRuneIntegratedPagedTerminal):Boolean;
/// <summary>Build the typed paged ACK JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedPagedAckJson(const Terminal:TRuneIntegratedPagedTerminal):string;
/// <summary>Build the typed facet state JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedFacetStateJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Build the typed facet token JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedFacetTokenJson(Op:TRuneIntegratedFacetTokenOp;const Token:TRuneIntegratedFacetToken):string;
/// <summary>Build the typed facet publication JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedFacetPublicationJson(Op:TRuneIntegratedFacetPublicationOp;const Id:TRuneIntegratedFacetPublicationId):string;
/// <summary>Build the typed facet resolve JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedFacetResolveJson(const Token:TRuneIntegratedFacetToken;const Page:TRuneIntegratedFacetPage):string;
/// <summary>Build the typed facet ACK JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedFacetAckJson(const Terminal:TRuneIntegratedFacetTerminal):string;
/// <summary>Pure size of the same four serialized reservations and duplicated text charged by the native facet actor. No current-page authority.</summary>
procedure RuneIntegratedFacetReserveSize(const Receipt:TRuneIntegratedReceipt;const Page:TRuneIntegratedFacetPage;
 out TextUnits,JsonBytes:Int64);
/// <summary>Validate facet witness against supplied expected typed owner state; reject inconsistent values.</summary>
procedure ValidateRuneIntegratedFacetWitness(const Receipt:TRuneIntegratedReceipt;const Page:TRuneIntegratedFacetPage;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile);
/// <summary>Validate detached passive C2 child including exact visible occurrence relations (depth two has none).</summary>
procedure ValidateRuneIntegratedDetailTreeDetached(const Token:TRuneIntegratedDetailTreeToken;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations);
/// <summary>Decode and validate the typed detail tree token from a JSON value.</summary>
function ReadRuneIntegratedDetailTreeTokenValue(N:TRuneJsonValue):TRuneIntegratedDetailTreeToken;
/// <summary>Parse and validate the typed detail tree token wire reply or request.</summary>
function ReadRuneIntegratedDetailTreeToken(const Json:string):TRuneIntegratedDetailTreeToken;
/// <summary>Decode and validate the typed detail tree terminal from a JSON value.</summary>
function ReadRuneIntegratedDetailTreeTerminalValue(N:TRuneJsonValue):TRuneIntegratedDetailTreeTerminal;
/// <summary>Parse and validate the typed detail tree terminal wire reply or request.</summary>
function ReadRuneIntegratedDetailTreeTerminal(const Json:string):TRuneIntegratedDetailTreeTerminal;
/// <summary>Parse and validate the typed detail tree state wire reply or request.</summary>
function ReadRuneIntegratedDetailTreeState(const Json:string):TRuneIntegratedDetailTreeState;
/// <summary>Parse and validate the typed detail tree child wire reply or request.</summary>
function ReadRuneIntegratedDetailTreeChild(const Json:string):TRuneIntegratedDetailTreeChild;
/// <summary>Build the typed detail tree V2 state JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneDetailTreeV2StateJson(const Scope:TRuneIntegratedScope):string;
/// <summary>Build the typed detail tree V2 child current JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneDetailTreeV2ChildCurrentJson(const P:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp):string;
/// <summary>Parse and validate the typed detail tree V2 stable family wire reply or request.</summary>
function ReadRuneDetailTreeV2StableFamily(const Json:string):TRuneDetailTreeV2StableFamily;
/// <summary>Parse and validate the typed detail tree V2 mounted child wire reply or request.</summary>
function ReadRuneDetailTreeV2MountedChild(const Json:string):TRuneDetailTreeV2MountedChild;

/// <summary>Parse and validate the typed detail tree V2 family state wire reply or request.</summary>
function ReadRuneDetailTreeV2FamilyState(const Json:string):TRuneDetailTreeV2FamilyState;
/// <summary>Parse and validate the typed detail tree V2 read request wire reply or request.</summary>
function ReadRuneDetailTreeV2ReadRequest(const Json:string):TRuneDetailTreeV2ReadRequest;

/// <summary>Parse and validate the typed detail tree V2 load event wire reply or request.</summary>
function ReadRuneDetailTreeV2LoadEvent(const Json:string):TRuneIntegratedDetailTreeToken;
/// <summary>Parse and validate the typed detail tree V2 leaf event wire reply or request.</summary>
function ReadRuneDetailTreeV2LeafEvent(const Json:string):TRuneDetailTreeV2Receipt;
/// <summary>Parse and validate the typed detail tree V2 leaf state wire reply or request.</summary>
function ReadRuneDetailTreeV2LeafState(const Json:string):TRuneDetailTreeV2LeafState;
/// <summary>Parse and validate the typed detail tree V2 leaf child wire reply or request.</summary>
function ReadRuneDetailTreeV2LeafChild(const Json:string):TRuneDetailTreeV2LeafChild;
/// <summary>Parse and validate the typed detail tree V2 leaf request wire reply or request.</summary>
function ReadRuneDetailTreeV2LeafRequest(const Json:string):TRuneDetailTreeV2LeafRequest;

/// <summary>Parse and validate the typed detail tree request wire reply or request.</summary>
function ReadRuneIntegratedDetailTreeRequest(const Json:string):TRuneIntegratedDetailTreeRequest;
/// <summary>Parse and validate the typed detail registry wire reply or request.</summary>
function ReadRuneIntegratedDetailRegistry(const Json:string):TRuneIntegratedDetailRegistryRead;
/// <summary>Parse and validate the typed detail child wire reply or request.</summary>
function ReadRuneIntegratedDetailChild(const Json:string):TRuneIntegratedDetailChildRead;
/// <summary>Local one-shot provider gate. The actual current owner and native parent pair still require fresh readback.</summary>
function RuneIntegratedDetailMayReadProvider(const Token:TRuneIntegratedDetailLoadToken;
 const State:TRuneIntegratedDetailRegistryRead;const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;
 Registry:UInt64;const Relations:TRuneIntegratedDetailRelations;AlreadyRead,CloseRequested:Boolean):Boolean;
/// <summary>Cleanup only; an exact delivered terminal may never create/adopt a child or imply a business effect.</summary>
function RuneIntegratedDetailMayAcceptTerminal(const Terminal:TRuneIntegratedDetailTerminal;
 const Token:TRuneIntegratedDetailLoadToken;const KnownPublication:TRuneIntegratedDetailPublicationId;
 ResolveAttempted,AdoptAttempted,CollapseAttempted:Boolean):Boolean;
/// <summary>Check exact depth-one detail terminal identity against observed acknowledgement.</summary>
function RuneIntegratedDetailTerminalAcknowledged(const State:TRuneIntegratedDetailRegistryRead;
 const Terminal:TRuneIntegratedDetailTerminal;AckAttempted:Boolean):Boolean;
/// <summary>Conservative callback-local monotonic age; the worker remains authoritative for its original mint deadline.</summary>
function RuneIntegratedDetailReadWithinAge(Observed,NowTick,TicksPerSecond:UInt64):Boolean;
/// <summary>Compare fresh complete owner content (not just a header stamp) after a read-only relation callback.</summary>
function RuneIntegratedDetailParentContentCurrent(const Retained,Fresh:TRuneHeaderSnapshot;
 const RetainedBody,FreshBody:TRuneIntegratedBodyValue;InlineB1:Boolean;
 const RetainedProfile,FreshProfile:TRuneIntegratedFilterProfile;AdditionalFiniteOwnedBytes:Int64=0):Boolean;

/// <summary>Derive exact/absent/opaque from actual owner state; do not infer from captions.</summary>
function RuneIntegratedProjectFilter(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Column:TRuneTableKey):TRuneIntegratedFilterColumnProjection;
/// <summary>Validate only a proposed B1 action; the existing header controller still owns source admission and Apply.</summary>
procedure ValidateRuneIntegratedFilterAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile);
/// <summary>Count the allocated finite-mode receipt descriptor, rule and gesture arrays and managed text payload; no source authority.</summary>
function RuneIntegratedFiniteReceiptBytes(const Receipt:TRuneIntegratedReceipt):Int64;
/// <summary>Reserve additional exact finite receipt controller/host decode and retained-copy phases, beyond one primary receipt and separately from the profile graph.</summary>
function RuneIntegratedFiniteCustodyReserve(const Receipt:TRuneIntegratedReceipt;Custodial:Boolean=True):Int64;
/// <summary>Count finite profile arrays and finite durable criteria in one detached header/profile pair.</summary>
function RuneIntegratedFiniteHeaderBytes(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile):Int64;
/// <summary>Count only finite durable rule arrays in a detached header; no policy copies or other snapshots.</summary>
function RuneIntegratedFiniteHeaderRuleBytes(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile):Int64;
/// <summary>Count retained canonical finite header text and separately decoded finite receipt in native readback, not live owner authority.</summary>
function RuneIntegratedFiniteReadbackBytes(const State:TRuneIntegratedReadState):Int64;
/// <summary>Exact local ACKed marker ledger and deterministic typed predicate replay; no native mint/Apply authority.</summary>
procedure ValidateRuneIntegratedPagedActionWitness(const Witness:TRuneIntegratedPagedWitness;const Action:TRuneHeaderAction;
 const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;Chain:TRuneIntegratedPagedChain;AdditionalFiniteOwnedBytes:Int64=0);
/// <summary>Pure typed candidate; never creates a receipt or dispatches a source action.</summary>
function TryRuneIntegratedFilterText(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Column:TRuneTableKey;OperatorKind:TRuneHeaderOperator;const Value:string;out Action:TRuneHeaderAction):Boolean;
/// <summary>Strict detached action wire for B1; separate from the existing chooser-only active transport.</summary>
function RuneIntegratedB1ActionJson(const Action:TRuneHeaderAction):string;
/// <summary>Parse and validate the typed B1 action wire reply or request.</summary>
function ReadRuneIntegratedB1Action(const Json:string):TRuneHeaderAction;
/// <summary>Explicit B1 projection or exact original chooser JSON when the profile is disabled.</summary>
function RuneIntegratedB1HeaderJson(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;AdditionalFiniteOwnedBytes:Int64=0):string;
/// <summary>Compare two projected headers without discounting their coexisting finite owner arrays and serialized comparison values.</summary>
function RuneIntegratedB1HeaderMatches(const Left,Right:TRuneHeaderSnapshot;const LeftProfile,RightProfile:TRuneIntegratedFilterProfile;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
/// <summary>Parse and validate the typed B1 header wire reply or request.</summary>
function ReadRuneIntegratedB1Header(const Json:string):TRuneIntegratedFilterHeaderProjection;
/// <summary>Check exact projected B1 header readback against expected owner state and profile.</summary>
function RuneIntegratedB1HeaderReadbackMatches(const ActualJson:string;const State:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile):Boolean;
/// <summary>Explicit B1 wire publication; the passive chooser entry points remain unchanged.</summary>
function RuneIntegratedB1InstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):string;
/// <summary>Same owner-origin authoritative refresh, preserving the explicit B1 profile.</summary>
function RuneIntegratedB1RefreshJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64=0):string;
/// <summary>Verify a committed width changes only the intended owner column and its paired visible body width.</summary>
/// <remarks>Columns advances strictly; source, filters, order, choices, other owner metadata and body content are retained. The owner must expose the exact requested effective width.</remarks>
procedure ValidateRuneIntegratedWidthCommitContent(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const BeforeBody,AfterBody:TRuneIntegratedBodyValue);
/// <summary>Build the typed B1 publish JSON packet bound to its supplied identity; does not dispatch it.</summary>
function RuneIntegratedB1PublishJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64=0):string;
/// <summary>Actual versioned detached B1 readback, not a prediction of Drawn or permission.</summary>
function RuneIntegratedB1MatchesPair(const Readback:TRuneIntegratedReadState;const Scope:TRuneIntegratedScope;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
/// <summary>Fresh complete owner values must still equal the retained pair, independent of the header stamp alone.</summary>
function RuneIntegratedB1OwnerContentCurrent(const Retained,Fresh:TRuneHeaderSnapshot;
 const RetainedProfile,FreshProfile:TRuneIntegratedFilterProfile;
 const RetainedBody,FreshBody:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
/// <summary>Exact pre-effect native transaction and complete current adopted pair, outside a callback.</summary>
function RuneIntegratedB1ExecutionMatches(const Readback:TRuneIntegratedReadState;
 const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Receipt:TRuneIntegratedReceipt;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64=0):Boolean;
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
/// <summary>Validate filter unchanged content against supplied expected typed owner state; reject inconsistent values.</summary>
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
 if (Action.Criterion.OperatorKind=rhoFacetSet) or not Action.Criterion.Facet.EmptyPayload or not Action.Criterion.PagedFacet.EmptyPayload then Bad('facet payload is not a chooser action');
 case Action.Kind of
 rhaSetColumnVisible:begin if not Action.Column.Valid then Bad('column key');Result:='{"kind":"set_column_visible","column":'+Q(Action.Column.Wire)+',"visible":'+B(Action.Flag)+'}' end;
 rhaSetEligibleVisibility:Result:='{"kind":"set_eligible_visibility","visible":'+B(Action.Flag)+'}';
 rhaApplyPreset:begin if not Action.Key.Valid then Bad('preset key');Result:='{"kind":"apply_preset","preset":'+Q(Action.Key.Wire)+'}' end;
 rhaSetSort:Result:='{"kind":"set_sort","sort":'+SortJson(Action.Sort)+'}';
 rhaSetWidth:begin
  if not Action.Column.Valid or Action.Key.Valid or Action.Flag or (Action.ChoicePageToken<>0) or
    (Length(Action.Order)<>0) or (Length(Action.Sort)<>0) or Action.Criterion.Column.Valid or
    (Length(Action.Criterion.Values)<>0) or (Action.Criterion.OperatorKind<>rhoEqual) or
    not Action.Criterion.Facet.EmptyPayload or not Action.Criterion.PagedFacet.EmptyPayload then Bad('width action payload');
  Result:='{"kind":"set_column_width","column":'+Q(Action.Column.Wire)+',"width_dip":'+W(Action.Width)+'}'
 end;
 else Bad('operation not admitted in standalone chooser');Result:='';end
end;
procedure ValidateRuneIntegratedAction(const Action:TRuneHeaderAction;const State:TRuneHeaderSnapshot);
var I,N:Integer;C:TRuneHeaderColumn;Changed:Boolean;
begin
  if not (Action.Kind in [rhaSetColumnVisible,rhaSetEligibleVisibility,rhaApplyPreset,rhaSetSort,rhaSetWidth]) then Bad('chooser action');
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
  rhaSetWidth:begin
    if RuneIntegratedActionJson(Action)='' then Bad('width action payload');
    I:=State.ColumnIndex(Action.Column);if I<0 then Bad('unknown width column');
    C:=State.Columns[I];if Action.Width=C.EffectiveWidth then Bad('unchanged width offer') end;
  end
end;
function RuneIntegratedNormalizeColumnWidth(const Column:TRuneHeaderColumn;RawWidthDIP:Single):Single;
begin Result:=RuneHeaderNormalizeColumnWidth(Column,RawWidthDIP) end;

function RuneIntegratedColumnWidthPixels(const Column:TRuneHeaderColumn;WidthDIP:Single):Integer;
begin Result:=RuneHeaderColumnWidthPixels(Column,WidthDIP) end;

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
 if not (Origin in [rihroNative,rihroProgrammaticWidth]) then Exit;
 if Origin=rihroProgrammaticWidth then begin
  if (Action.Kind<>rhaSetWidth) or HasPagedWitness or not PagedWitness.EmptyPayload or not FacetWitness.EmptyPayload then Exit;
 end;
 if Action.Kind=rhaSetWidth then begin
  if not Action.Column.Valid or IsNan(Action.Width) or IsInfinite(Action.Width) or (Action.Width<28) or (Action.Width>4096) or
   Action.Key.Valid or Action.Flag or (Action.ChoicePageToken<>0) or (Length(Action.Order)<>0) or (Length(Action.Sort)<>0) or
   Action.Criterion.Column.Valid or (Length(Action.Criterion.Values)<>0) or (Action.Criterion.OperatorKind<>rhoEqual) or
   not Action.Criterion.Facet.EmptyPayload or not Action.Criterion.PagedFacet.EmptyPayload or HasPagedWitness or
   not PagedWitness.EmptyPayload or not FacetWitness.EmptyPayload then Exit;
 end;
 if HasPagedWitness then begin
  if not FacetWitness.EmptyPayload or not PagedWitness.Valid or
   not PagedWitness.Catalogue.Scope.Matches(Scope)or not PagedWitness.Catalogue.Pair.Matches(Expected)or
   not PagedWitness.Catalogue.Column.Matches(Action.Column)then Exit;
  case Action.Kind of
   rhaApplyFilter:Result:=(Action.Criterion.OperatorKind=rhoFacetSet)and Action.Criterion.Column.Matches(Action.Column)and
    Action.Criterion.PagedFacet.Present and Action.Criterion.Facet.EmptyPayload and(Length(Action.Criterion.Values)=0)and
    Action.Criterion.PagedFacet.GroupingId.Matches(PagedWitness.Catalogue.GroupingId)and
    (((PagedWitness.Intent=rifiSelection)and(Action.Criterion.PagedFacet.Mode in [rhfmInclude,rhfmExclude]))or
     ((PagedWitness.Intent=rifiAllCurrent)and(Action.Criterion.PagedFacet.Mode=rhfmInclude))or
     ((PagedWitness.Intent=rifiMatchNone)and(Action.Criterion.PagedFacet.Mode=rhfmMatchNone)));
   rhaClearFilter:Result:=(PagedWitness.Intent=rifiClear)and Action.Criterion.PagedFacet.EmptyPayload and Action.Criterion.Facet.EmptyPayload;
  end;
  if Result and (Action.Kind=rhaApplyFilter)and(PagedWitness.Catalogue.Grouping=rhpgCivilDateYmdFinite)then try
   Action.Criterion.PagedFacet.Validate(rhpgCivilDateYmdFinite,RuneHeaderFacetKinds,RuneHeaderMaxFiniteFacetLeaves)
  except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end;
  Exit
 end;
 if not PagedWitness.EmptyPayload or not Action.Criterion.PagedFacet.EmptyPayload then Exit(False);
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
  (Origin=Other.Origin) and (RuneIntegratedB1ActionJson(Action)=RuneIntegratedB1ActionJson(Other.Action)) and FacetWitness.Matches(Other.FacetWitness) and
  (HasPagedWitness=Other.HasPagedWitness)and(not HasPagedWitness or PagedWitness.Matches(Other.PagedWitness)) end;
function TRuneIntegratedReceipt.ToJson:string;
begin if not Valid then Bad('receipt');Result:='{"serial":'+U(Serial)+',"scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+
  ',"action":'+RuneIntegratedB1ActionJson(Action);
 if Origin=rihroProgrammaticWidth then Result:=Result+',"origin":"programmatic_width"}'
 else if HasPagedWitness then Result:=FacetBound(Result+',"paged_facet_witness":'+PagedWitness.ToJson+'}',4194304)
 else if FacetWitness.Present then Result:=FacetBound(Result+',"facet_witness":'+FacetWitness.ToJson+'}',4194304) else Result:=Result+'}' end;
function TRuneIntegratedTransaction.MatchesReceipt(const Value:TRuneIntegratedReceipt):Boolean;
begin Result:=(Phase<>ritNone) and Receipt.Matches(Value) end;
function RuneIntegratedPagedOwnerReceiptValid(const Receipt:TRuneIntegratedReceipt):Boolean;
begin Result:=Receipt.Valid and Receipt.HasPagedWitness and(Receipt.Origin=rihroNative)end;
function RuneIntegratedPagedOwnerTerminalValid(const Terminal:TRuneIntegratedTransaction;const Receipt:TRuneIntegratedReceipt):Boolean;
begin
 Result:=False;
 if not RuneIntegratedPagedOwnerReceiptValid(Receipt)or not Terminal.MatchesReceipt(Receipt)or
  (Terminal.Phase<>ritTerminal)or not Terminal.HasEffect or not Terminal.HasView or
  not(Terminal.Effect in [rheCommitted,rheUnchanged,rheRejected])or
  (Terminal.HasActual and(not Terminal.Actual.Valid or not Terminal.Actual.Body.SuccessorOf(Receipt.Expected.Body)))then Exit;
 case Terminal.View of
  rhvCurrent:Result:=(Terminal.Effect=rheRejected)and not Terminal.HasActual;
  rhvPublished:Result:=Terminal.HasActual;
  rhvRetired:Result:=True
 end
end;
function RuneIntegratedPagedOwnerTerminalMatches(const A,B:TRuneIntegratedTransaction):Boolean;
begin Result:=RuneIntegratedPagedOwnerTerminalValid(A,A.Receipt)and RuneIntegratedPagedOwnerTerminalValid(B,A.Receipt)and
 (A.Effect=B.Effect)and(A.View=B.View)and(A.HasActual=B.HasActual)and(not A.HasActual or A.Actual.Matches(B.Actual))end;
function RuneIntegratedPagedOwnerInitialFinishAllowed(const Tx:TRuneIntegratedTransaction;const Receipt:TRuneIntegratedReceipt;const Request:string):Boolean;
begin
 Result:=RuneIntegratedPagedOwnerReceiptValid(Receipt)and Tx.MatchesReceipt(Receipt)and(Tx.Phase=ritAdopted)and
  Tx.HasEffect and(Tx.Effect in [rheCommitted,rheUnchanged,rheRejected])and not Tx.HasView and Tx.HasActual and
  Tx.Actual.Valid and Tx.Actual.Body.SuccessorOf(Receipt.Expected.Body)and
  (Request=RuneIntegratedFinishJson(Receipt,Tx.Effect,rhvPublished))
end;
function RuneIntegratedPagedOwnerNoCallTransactionValid(const Tx:TRuneIntegratedTransaction;const Receipt:TRuneIntegratedReceipt):Boolean;
begin
 Result:=False;
 if not RuneIntegratedPagedOwnerReceiptValid(Receipt)or not Tx.MatchesReceipt(Receipt)then Exit;
 case Tx.Phase of
  ritOffered,ritClaimed:Result:=not Tx.HasEffect and not Tx.HasView and not Tx.HasActual;
  ritTerminal:Result:=RuneIntegratedPagedOwnerTerminalValid(Tx,Receipt)and(Tx.Effect=rheRejected)and
   (Tx.View=rhvCurrent)and not Tx.HasActual
 end
end;
function RuneIntegratedPagedOwnerNoHoldReadAllowed(const Receipt:TRuneIntegratedReceipt;const Request:string):Boolean;
begin
 Result:=RuneIntegratedPagedOwnerReceiptValid(Receipt)and
  ((Request=RuneIntegratedGetJson(Receipt.Scope.Root))or(Request=RuneIntegratedReceiptJson(riroGet,Receipt)))
end;
function RuneIntegratedPagedOwnerNoHoldDeclineAllowed(const Tx:TRuneIntegratedTransaction;const Receipt:TRuneIntegratedReceipt;const Request:string):Boolean;
begin
 Result:=RuneIntegratedPagedOwnerNoCallTransactionValid(Tx,Receipt)and(Tx.Phase in [ritOffered,ritClaimed])and
  (Request=RuneIntegratedReceiptJson(riroDecline,Receipt))
end;
function ClonePagedOwnerReceipt(const Receipt:TRuneIntegratedReceipt):TRuneIntegratedReceipt;
begin
 Result:=ReadRuneIntegratedReceipt(Receipt.ToJson,True);
 if not Result.Matches(Receipt)then Bad('paged owner receipt clone mismatch')
end;
function ClonePagedOwnerTerminal(const Terminal:TRuneIntegratedTransaction):TRuneIntegratedTransaction;
begin Result:=Terminal;Result.Receipt:=ClonePagedOwnerReceipt(Terminal.Receipt)end;
function TRuneIntegratedPagedOwnerCustody.BeginAttempt(const Receipt:TRuneIntegratedReceipt):Boolean;
var R:TRuneIntegratedReceipt;
begin
 Result:=False;if FActive or not RuneIntegratedPagedOwnerReceiptValid(Receipt)then Exit;
 R:=ClonePagedOwnerReceipt(Receipt);
 Self:=Default(TRuneIntegratedPagedOwnerCustody);FReceipt:=R;FAdmission:=rpoUnknown;FActive:=True;Result:=True
end;
function TRuneIntegratedPagedOwnerCustody.AdmissionReturned(Value:TRunePagedOwnerAdmission):Boolean;
begin
 Result:=FActive and not FAdmissionReturned and not FDispatchReturned and not FDispatchUncertain and(Value in [rpoDeniedNoHold,rpoRetained,rpoUnknown]);
 if Result then begin FAdmission:=Value;FAdmissionReturned:=True end
end;
function TRuneIntegratedPagedOwnerCustody.CanApply:Boolean;
begin Result:=FActive and FAdmissionReturned and(FAdmission=rpoRetained)and not FDispatchReturned and not FDispatchUncertain and not FApplyStarted and not FAckKnown end;
function TRuneIntegratedPagedOwnerCustody.BeginApply:Boolean;
begin Result:=CanApply;if Result then FApplyStarted:=True end;
function TRuneIntegratedPagedOwnerCustody.ApplyReturned:Boolean;
begin Result:=FActive and FApplyStarted and not FApplyReturned and not FDispatchReturned and not FDispatchUncertain;if Result then FApplyReturned:=True end;
procedure TRuneIntegratedPagedOwnerCustody.DispatchReturned;
begin if FActive and FAdmissionReturned and(FAdmission<>rpoUnknown)and not FDispatchUncertain then FDispatchReturned:=True end;
procedure TRuneIntegratedPagedOwnerCustody.DispatchUncertain;
begin if FActive then FDispatchUncertain:=True end;
function TRuneIntegratedPagedOwnerCustody.OwnerProofAllowed(CustodialReceiptPending,TransportOpened,NativeAckOrAttempt,LocalHold:Boolean):Boolean;
begin
 Result:=not LocalHold and not NativeAckOrAttempt and
  (((not CustodialReceiptPending)and not FActive)or
   (CustodialReceiptPending and TransportOpened and FActive and FAdmissionReturned and(FAdmission=rpoRetained)and not FDispatchUncertain and not FAckKnown))
end;
function TRuneIntegratedPagedOwnerCustody.ObserveAck(const Terminal:TRuneIntegratedTransaction):Boolean;
var T:TRuneIntegratedTransaction;
begin
 Result:=False;
 if not FActive or AdmissionUnknown or FDispatchUncertain or not FDispatchReturned or
  not RuneIntegratedPagedOwnerTerminalValid(Terminal,FReceipt)then Exit;
 if (FAdmission=rpoDeniedNoHold)and(Terminal.View<>rhvCurrent)then Exit;
 if not FApplyStarted and((Terminal.Effect<>rheRejected)or(Terminal.View=rhvPublished)or Terminal.HasActual)then Exit;
 if FAckKnown then Exit(RuneIntegratedPagedOwnerTerminalMatches(FAck,Terminal));
 T:=ClonePagedOwnerTerminal(Terminal);FAck:=T;FAckKnown:=True;Result:=True
end;
function TRuneIntegratedPagedOwnerCustody.BeginComplete(out Terminal:TRuneIntegratedTransaction):Boolean;
begin
 Terminal:=Default(TRuneIntegratedTransaction);Result:=False;
 if not FActive or not FAckKnown or FDispatchUncertain or not FDispatchReturned or not FAdmissionReturned or(FAdmission<>rpoRetained)or
  FCompleteAttempted or(FApplyStarted and not FApplyReturned)then Exit;
 Terminal:=ClonePagedOwnerTerminal(FAck);FCompleteAttempted:=True;Result:=True
end;
function TRuneIntegratedPagedOwnerCustody.CompleteReturned(Confirmed:Boolean):Boolean;
begin
 Result:=False;if not FActive or FDispatchUncertain or not FCompleteAttempted or FCompleteReported then Exit;
 FCompleteReported:=True;FCompleteConfirmed:=Confirmed;Result:=Confirmed
end;
function TRuneIntegratedPagedOwnerCustody.CanRelease:Boolean;
begin Result:=FActive and FAckKnown and FAdmissionReturned and FDispatchReturned and not FDispatchUncertain and
 (((FAdmission=rpoDeniedNoHold)and not FApplyStarted)or((FAdmission=rpoRetained)and FCompleteConfirmed))end;
function TRuneIntegratedPagedOwnerCustody.Release:Boolean;
begin Result:=CanRelease;if Result then Self:=Default(TRuneIntegratedPagedOwnerCustody)end;
function TRuneIntegratedPagedOwnerCustody.Active:Boolean;
begin Result:=FActive end;
function TRuneIntegratedPagedOwnerCustody.AdmissionUnknown:Boolean;
begin Result:=FActive and(not FAdmissionReturned or(FAdmission=rpoUnknown))end;
function TRuneIntegratedPagedOwnerCustody.AckKnown:Boolean;
begin Result:=FActive and FAckKnown end;
function TRuneIntegratedPagedOwnerCustody.LocalOnly:Boolean;
begin Result:=AdmissionUnknown or AckKnown or(FActive and FDispatchUncertain)end;
function TRuneIntegratedPagedOwnerCustody.MatchesReceipt(const Receipt:TRuneIntegratedReceipt):Boolean;
begin Result:=FActive and FReceipt.Matches(Receipt)end;
function TRuneIntegratedPagedOwnerAckLatch.Arm(const Receipt:TRuneIntegratedReceipt):Boolean;
var R:TRuneIntegratedReceipt;
begin
 Result:=False;if FArmed or not RuneIntegratedPagedOwnerReceiptValid(Receipt)then Exit;
 R:=ClonePagedOwnerReceipt(Receipt);Self:=Default(TRuneIntegratedPagedOwnerAckLatch);FReceipt:=R;FArmed:=True;Result:=True
end;
function TRuneIntegratedPagedOwnerAckLatch.Prepare(const Terminal:TRuneIntegratedTransaction):Boolean;
var T:TRuneIntegratedTransaction;
begin
 Result:=False;if not FArmed or FPositive or not RuneIntegratedPagedOwnerTerminalValid(Terminal,FReceipt)then Exit;
 if FPrepared then Exit(RuneIntegratedPagedOwnerTerminalMatches(FTerminal,Terminal));
 T:=ClonePagedOwnerTerminal(Terminal);FTerminal:=T;FPrepared:=True;Result:=True
end;
function TRuneIntegratedPagedOwnerAckLatch.RecordPositive:Boolean;
begin Result:=FArmed and FPrepared and not FPositive;if Result then FPositive:=True end;
function TRuneIntegratedPagedOwnerAckLatch.Observe(out Terminal:TRuneIntegratedTransaction):Boolean;
begin
 Terminal:=Default(TRuneIntegratedTransaction);Result:=FArmed and FPositive;
 if Result then Terminal:=ClonePagedOwnerTerminal(FTerminal)
end;
function TRuneIntegratedPagedOwnerAckLatch.Release(const Terminal:TRuneIntegratedTransaction):Boolean;
begin
 Result:=FArmed and FPositive and RuneIntegratedPagedOwnerTerminalMatches(FTerminal,Terminal);
 if Result then Self:=Default(TRuneIntegratedPagedOwnerAckLatch)
end;
function TRuneIntegratedPagedOwnerAckLatch.Armed:Boolean;
begin Result:=FArmed end;
function TRuneIntegratedPagedOwnerAckLatch.Positive:Boolean;
begin Result:=FArmed and FPositive end;
function TRuneIntegratedPagedOwnerAckLatch.MatchesReceipt(const Receipt:TRuneIntegratedReceipt):Boolean;
begin Result:=FArmed and FReceipt.Matches(Receipt)end;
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
  ((Projection.Criterion.Facet.Mode=rhfmMatchNone) or (Projection.Criterion.PagedFacet.Mode=rhfmMatchNone)) and (LogicalCount<>0) then Bad('facet match-none logical result')
end;
procedure ValidateB1ProjectionText(const State:TRuneHeaderSnapshot;const InlineColumns:TRuneIntegratedFilterColumns);
var I:Integer;Units,FiniteBytes:Int64;Operands:Integer;
begin
 if Length(InlineColumns)<>Length(State.Columns) then Bad('B1 projection count');
 Units:=Length(State.OpaqueOwnerSummary);Operands:=0;FiniteBytes:=0;
 for I:=0 to High(State.Presets) do Inc(Units,Length(State.Presets[I].Caption));
 for I:=0 to High(InlineColumns) do begin
  ValidateExactFacetCount(InlineColumns[I],State.SourceTotal);
  Inc(Units,Length(State.Columns[I].Caption));Inc(Units,Length(State.Columns[I].FilterSummary));
  Inc(Units,Length(InlineColumns[I].Profile.DatePicker.LocaleTag));Inc(Units,Length(InlineColumns[I].Profile.DatePicker.MinISO));
  Inc(Units,Length(InlineColumns[I].Profile.DatePicker.MaxISO));Inc(Units,Length(InlineColumns[I].Profile.DatePicker.TodayISO));
   Inc(Units,Length(InlineColumns[I].Profile.DistinctValues.GroupingId.Wire));Inc(Units,Length(InlineColumns[I].Profile.DistinctValues.CatalogFingerprint));
    Inc(Units,Length(InlineColumns[I].Profile.PagedValues.GroupingId.Wire));Inc(Units,Length(InlineColumns[I].Profile.PagedValues.CatalogFingerprint));
     Inc(FiniteBytes,InlineColumns[I].Profile.PagedValues.FiniteAllocatedBytes+InlineColumns[I].Profile.PagedValues.FiniteEncodedBytes);
     if FiniteBytes>MaxWire then Bad('finite civil projection allocation/encoded bound');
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
 if rhcResize in C.Capabilities then begin
   J.Append(',"resize":{"min_width_dip":'+W(C.MinWidth)+',"max_width_dip":'+W(C.MaxWidth));
   if C.PixelPPI<>0 then J.Append(',"pixel_ppi":'+U(C.PixelPPI));J.Append('}')
 end;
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
function RuneIntegratedRefreshJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp;
 const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
begin
 Body.ValidateFor(Header);if not Scope.Valid or not Expected.Valid or (Scope.OwnerIncarnation<>Expected.Body.SourceEpoch) then Bad('refresh scope/pair');
 Result:=Bound('{"op":"refresh_at","scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+',"header":'+RuneIntegratedHeaderJson(Header)+',"body":'+Body.ReplaceJson(Expected.Body)+'}')
end;
function RuneIntegratedProgrammaticWidthJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp;
 const Action:TRuneHeaderAction):string;
begin
 if not Scope.Valid or not Expected.Valid or (Scope.OwnerIncarnation<>Expected.Body.SourceEpoch) or (Action.Kind<>rhaSetWidth) then Bad('programmatic width scope/pair/action');
 Result:=Bound('{"op":"programmatic_width_at","scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+',"action":'+RuneIntegratedActionJson(Action)+'}')
end;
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
 else if K='set_column_width' then begin Shape(N,jkObject,3);Result.Kind:=rhaSetWidth;Result.Column:=Key(N,'column');Result.Width:=Width(N,'width_dip') end
 else Bad('unsupported chooser offer')
end;
function ReadRuneIntegratedProgrammaticWidthRequest(const Json:string;out Scope:TRuneIntegratedScope;
 out Expected:TRuneIntegratedPairStamp;out Action:TRuneHeaderAction):Boolean;
var D:TRuneBindingJson;N:TRuneJsonValue;
begin
 Result:=False;Scope:=Default(TRuneIntegratedScope);Expected:=Default(TRuneIntegratedPairStamp);Action:=Default(TRuneHeaderAction);
 D:=TRuneBindingJson.Create(Bound(Json));try N:=D.Root;Shape(N,jkObject,4);
  if Text(N,'op')<>'programmatic_width_at' then Exit;
  Scope:=ReadScope(Field(N,'scope'));Expected:=ReadPair(Field(N,'expected'));Action:=ReadAction(Field(N,'action'));
  Result:=Scope.Valid and Expected.Valid and (Scope.OwnerIncarnation=Expected.Body.SourceEpoch) and (Action.Kind=rhaSetWidth)
 finally D.Free end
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
var W,PW,O:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedReceipt);Shape(N,jkObject);W:=N.Field('facet_witness');PW:=N.Field('paged_facet_witness');O:=N.Field('origin');
 if ((W<>nil)and(PW<>nil)) or ((O<>nil)and((W<>nil)or(PW<>nil))) then Bad('exclusive receipt authority');
 if O<>nil then begin Shape(N,jkObject,5);Shape(O,jkString);if O.Text<>'programmatic_width' then Bad('receipt origin');
  Result.Origin:=rihroProgrammaticWidth end
 else if PW<>nil then begin if not InlineB1 then Bad('paged receipt opt-in');Shape(N,jkObject,5);
  Result.PagedWitness:=ReadRuneIntegratedPagedWitnessValue(PW);Result.HasPagedWitness:=True end
 else if W<>nil then begin if not InlineB1 then Bad('facet receipt opt-in');Shape(N,jkObject,5);Result.FacetWitness:=ReadRuneIntegratedFacetWitnessValue(W) end else Shape(N,jkObject,4);
 Result.Serial:=ReadUInt(N,'serial');Result.Scope:=ReadScope(Field(N,'scope'));Result.Expected:=ReadPair(Field(N,'expected'));
 Result.Action:=ReadAction(Field(N,'action'),InlineB1);if not Result.Valid then Bad('receipt scope/facet');
 if Result.HasPagedWitness then FacetBound(Result.ToJson,4194304) end;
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
var A,V,R,PP:TRuneJsonValue;I,Fields:Integer;PPI:UInt64;C:TRuneHeaderColumn;P:TRuneHeaderPreset;
begin
 Result:=Default(TRuneHeaderSnapshot);if InlineB1 then Shape(N,jkObject,10) else Shape(N,jkObject,9);Result.Stamp:=ReadHeaderStamp(Field(N,'stamp'));
 Result.SourceTotal:=ReadUInt(N,'source_total',False);Result.AllowZeroVisible:=Flag(N,'allow_zero_visible');Result.AllowMultiSort:=Flag(N,'allow_multi_sort');
 Result.OpaqueOwnerSummary:=Text(N,'owner_summary');Result.VisibleOrder:=ReadKeys(Field(N,'visible_order'),RuneHeaderMaxVisible);Result.Sort:=ReadSort(Field(N,'sort'));
 A:=Field(N,'columns');Shape(A,jkArray);if A.Count>RuneHeaderMaxColumns then Bad('column bound');SetLength(Result.Columns,A.Count);
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkObject);R:=V.Field('resize');Fields:=11;
  if InlineB1 then Inc(Fields);if R<>nil then Inc(Fields);Shape(V,jkObject,Fields);
 C:=Default(TRuneHeaderColumn);C.Key:=Key(V,'key');C.Caption:=Text(V,'caption');
 C.Visible:=Flag(V,'visible');C.Mandatory:=Flag(V,'mandatory');C.Eligible:=Flag(V,'eligible');
 if Flag(V,'visibility') then Include(C.Capabilities,rhcVisibility);if Flag(V,'sort') then Include(C.Capabilities,rhcSort);
 if Flag(V,'move') then Bad('unexpected move authority');C.FilterActive:=Flag(V,'filter_active');C.FilterSummary:=Text(V,'filter_summary');
 C.MinWidth:=28;C.MaxWidth:=4096;C.EffectiveWidth:=Width(V,'width_dip');
  if R<>nil then begin
   Shape(R,jkObject);PP:=R.Field('pixel_ppi');if PP=nil then Shape(R,jkObject,2) else Shape(R,jkObject,3);
   Include(C.Capabilities,rhcResize);C.MinWidth:=Width(R,'min_width_dip');C.MaxWidth:=Width(R,'max_width_dip');
   if PP<>nil then begin PPI:=ReadUInt(R,'pixel_ppi');if (PPI<48) or (PPI>768) then Bad('pixel ppi bound');C.PixelPPI:=Cardinal(PPI) end
  end;
  Result.Columns[I]:=C end;
 A:=Field(N,'presets');Shape(A,jkArray);if A.Count>RuneHeaderMaxPresets then Bad('preset bound');SetLength(Result.Presets,A.Count);
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkObject,3);P.Key:=Key(V,'key');P.Caption:=Text(V,'caption');P.Enabled:=Flag(V,'enabled');Result.Presets[I]:=P end;
 Result.Validate;if Result.SourceTotal>4096 then Bad('source result bound')
end;
procedure ValidateRuneIntegratedProgrammaticWidthFor(const Action:TRuneHeaderAction;const State:TRuneIntegratedReadState);
var D:TRuneBindingJson;H:TRuneHeaderSnapshot;
begin
 if (Action.Kind<>rhaSetWidth) or not State.HasPair or State.Retired or State.SourceUncertain then Bad('programmatic width current pair');
 D:=TRuneBindingJson.Create(State.ProjectedHeader);try
   H:=ReadProjectedHeader(D.Root,D.Root.Field('inline_filter_profile')<>nil);
   ValidateRuneIntegratedAction(Action,H)
 finally D.Free end
end;

// C1 and C2 share the exact same passive snapshot shape and decoder.
function ReadPassiveIntegratedSnapshot(A:TRuneJsonValue):TRuneIntegratedBodyValue;
var V:TRuneJsonValue;
begin Result:=Default(TRuneIntegratedBodyValue);Shape(A,jkObject);V:=A.Field('presentation');
 if V=nil then Shape(A,jkObject,4) else begin Shape(A,jkObject,5);Result.Presentation:=ReadRuneTableCellPresentation(V) end;
 Shape(Field(A,'active'),jkNull);Result.Data:=ReadRuneTableData(A,TRuneTableSelection.Clear)
end;
function ReadBody(N:TRuneJsonValue):TRuneIntegratedBodyValue;
var C:TRuneJsonValue;
begin Shape(N,jkObject,2);C:=Field(N,'capabilities');Shape(C,jkObject,4);
 if Flag(C,'press') or Flag(C,'double') or Flag(C,'enter') or Flag(C,'copy') then Bad('ordinary body authority');
 Result:=ReadPassiveIntegratedSnapshot(Field(N,'snapshot'))
end;
function ReadRuneIntegratedReceiptValue(N:TRuneJsonValue;InlineB1:Boolean):TRuneIntegratedReceipt;
begin Result:=ReadReceipt(N,InlineB1)end;
function ReadRuneIntegratedReceipt(const Json:string;InlineB1:Boolean):TRuneIntegratedReceipt;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadReceipt(D.Root,InlineB1);
 if Result.HasPagedWitness and(Result.PagedWitness.Catalogue.Grouping=rhpgCivilDateYmdFinite)and
  (D.OwnedDocumentBytes+RuneIntegratedFiniteReceiptBytes(Result)>4194304)then Bad('finite civil detached receipt decoder bound')
 finally D.Free end end;
function ReadRuneIntegratedTransaction(const Json:string;InlineB1:Boolean):TRuneIntegratedTransaction;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Shape(D.Root,jkObject,1);Result:=ReadTransaction(Field(D.Root,'transaction'),InlineB1) finally D.Free end end;
function ReadRuneIntegratedPublication(const Json:string):TRuneIntegratedPublication;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Shape(D.Root,jkObject,1);Result:=ReadPublication(Field(D.Root,'publication')) finally D.Free end end;
function ReadB1HeaderValue(N:TRuneJsonValue;DecoderBytes:Int64):TRuneIntegratedFilterHeaderProjection;forward;
function BodyModeName(V:TRuneIntegratedBodySelectionMode):string;
const Names:array[TRuneIntegratedBodySelectionMode]of string=('none','row','cell');
begin Result:=Names[V]end;
function BodyGestureName(V:TRuneIntegratedBodyGesture):string;
const Names:array[TRuneIntegratedBodyGesture]of string=('','primary','double','copy_chord');
begin Result:=Names[V]end;
function BodyAnchorName(V:TRuneIntegratedBodyAnchor):string;
const Names:array[TRuneIntegratedBodyAnchor]of string=('','row','cell','icon','focused_cell');
begin Result:=Names[V]end;
function BodyCommandName(V:TRuneIntegratedBodyCommandKind):string;
const Names:array[TRuneIntegratedBodyCommandKind]of string=('','copy','activate','owner_command');
begin Result:=Names[V]end;
function BodySelectionEffectName(V:TRuneIntegratedBodySelectionEffect):string;
const Names:array[TRuneIntegratedBodySelectionEffect]of string=('preserve','target_row','target_cell');
begin Result:=Names[V]end;
function BodyViewName(V:TRuneIntegratedBodyViewResult):string;
const Names:array[TRuneIntegratedBodyViewResult]of string=('current','completed_current','published','retired','cleanup_pending');
begin Result:=Names[V]end;
function TRuneIntegratedBodyTarget.Valid:Boolean;
begin Result:=Row.Valid and(((Kind=ribtRow)and not Column.Valid)or((Kind=ribtCell)and Column.Valid))end;
function TRuneIntegratedBodyTarget.Matches(const Other:TRuneIntegratedBodyTarget):Boolean;
begin Result:=(Kind=Other.Kind)and Row.Matches(Other.Row)and Column.Matches(Other.Column)end;
function TRuneIntegratedBodyTarget.Compare(const Other:TRuneIntegratedBodyTarget):Integer;
begin Result:=Ord(Kind)-Ord(Other.Kind);if Result<>0 then Exit;
 Result:=FacetKeyCompare(Row,Other.Row);if(Result=0)and(Kind=ribtCell)then Result:=FacetKeyCompare(Column,Other.Column)end;
function TRuneIntegratedBodyTarget.ToJson:string;
begin
 if not Valid then Bad('D1 body target');
 if Kind=ribtRow then Result:='{"kind":"row","row":'+Q(Row.Wire)+'}'
 else Result:='{"kind":"cell","row":'+Q(Row.Wire)+',"column":'+Q(Column.Wire)+'}'
end;
function TRuneIntegratedBodyTarget.Displayed(const Body:TRuneIntegratedBodyValue):Boolean;
begin Result:=Valid and(Body.Data.RowIndex(Row)>=0)and((Kind=ribtRow)or(Body.Data.ColumnIndex(Column)>=0))end;
function TRuneIntegratedBodySelection.Matches(const Other:TRuneIntegratedBodySelection):Boolean;
begin Result:=SameTarget(Other)and(Presented=Other.Presented)end;
function TRuneIntegratedBodySelection.SameTarget(const Other:TRuneIntegratedBodySelection):Boolean;
begin Result:=(Present=Other.Present)and Target.Matches(Other.Target)end;
function TRuneIntegratedCopySource.Matches(const Other:TRuneIntegratedCopySource):Boolean;
begin Result:=(Present=Other.Present)and Target.Matches(Other.Target)and(Epoch=Other.Epoch)end;
function TRuneIntegratedBodyCommand.Valid:Boolean;
begin
 Result:=False;if not Key.Valid or not(SelectionEffect in [ribsePreserve,ribseTargetRow,ribseTargetCell])then Exit;
 case Kind of
 ribckCopy:Result:=(Gesture=ribgCopyChord)and(SelectionEffect=ribsePreserve);
 ribckActivate:Result:=Gesture=ribgDouble;
 ribckOwnerCommand:Result:=Gesture in [ribgPrimary,ribgDouble]
 end
end;
function TRuneIntegratedBodyCommand.Matches(const Other:TRuneIntegratedBodyCommand):Boolean;
begin Result:=Key.Matches(Other.Key)and(Kind=Other.Kind)and(Gesture=Other.Gesture)and(SelectionEffect=Other.SelectionEffect)end;
function TRuneIntegratedBodyBinding.Matches(const Other:TRuneIntegratedBodyBinding):Boolean;
begin Result:=Command.Matches(Other.Command)and Target.Matches(Other.Target)and(Anchor=Other.Anchor)end;
function TRuneIntegratedBodyAction.Valid:Boolean;
var PressOK,NoFrom,NoCommand:Boolean;
begin
 Result:=False;if not Target.Valid then Exit;
 NoFrom:=FromTarget.Matches(Default(TRuneIntegratedBodyTarget))and(Direction=ribdNone);
 NoCommand:=not Command.Valid and(Gesture=ribgNone)and(Anchor=ribaNone);
 PressOK:=(not HasPressedCell and PressedCell.Matches(Default(TRuneIntegratedBodyTarget)))or
  (HasPressedCell and PressedCell.Valid and(PressedCell.Kind=ribtCell)and PressedCell.Row.Matches(Target.Row)and
   ((Target.Kind=ribtRow)or PressedCell.Matches(Target)));
 if not PressOK then Exit;
 case Kind of
 ribakSelect:Result:=NoCommand and NoFrom and not HasPressedCell;
 ribakPress:Result:=NoCommand and NoFrom and HasPressedCell;
 ribakNavigate:Result:=NoCommand and not HasPressedCell and(FromTarget.Kind=ribtCell)and FromTarget.Valid and
   (Target.Kind=ribtCell)and(Direction in [ribdUp,ribdDown,ribdLeft,ribdRight]);
 ribakInvoke:begin
  if not NoFrom or not Command.Valid or not(Gesture in [ribgPrimary,ribgDouble,ribgCopyChord])then Exit;
  if Gesture=ribgCopyChord then Result:=(Target.Kind=ribtCell)and(Anchor=ribaFocusedCell)and not HasPressedCell
  else Result:=((Target.Kind=ribtRow)and(Anchor=ribaRow))or((Target.Kind=ribtCell)and(Anchor in [ribaCell,ribaIcon]))
 end
 end
end;
function TRuneIntegratedBodyAction.Matches(const Other:TRuneIntegratedBodyAction):Boolean;
begin Result:=(Kind=Other.Kind)and Target.Matches(Other.Target)and Command.Matches(Other.Command)and(Gesture=Other.Gesture)and(Anchor=Other.Anchor)and
 (HasPressedCell=Other.HasPressedCell)and PressedCell.Matches(Other.PressedCell)and FromTarget.Matches(Other.FromTarget)and(Direction=Other.Direction)end;
function BodyDirectionName(V:TRuneIntegratedBodyDirection):string;
const Names:array[TRuneIntegratedBodyDirection]of string=('','up','down','left','right');
begin Result:=Names[V]end;
function TRuneIntegratedBodyAction.ToJson:string;
begin
 if not Valid then Bad('D1 body action');
 case Kind of
 ribakSelect:Result:='{"kind":"body_select","target":'+Target.ToJson+'}';
 ribakPress:Result:='{"kind":"body_press","target":'+Target.ToJson+',"cell":'+PressedCell.ToJson+'}';
 ribakNavigate:Result:='{"kind":"body_navigate","from":'+FromTarget.ToJson+',"target":'+Target.ToJson+',"direction":'+Q(BodyDirectionName(Direction))+'}';
 ribakInvoke:begin
  Result:='{"kind":"body_invoke","command":'+Q(Command.Wire)+',"target":'+Target.ToJson+
   ',"gesture":'+Q(BodyGestureName(Gesture))+',"anchor":'+Q(BodyAnchorName(Anchor));
  if HasPressedCell then Result:=Result+',"pressed_cell":'+PressedCell.ToJson;Result:=Result+'}'
 end
 end
end;
function BodyModePermits(Mode:TRuneIntegratedBodySelectionMode;const Target:TRuneIntegratedBodyTarget):Boolean;
begin Result:=((Mode=ribsmRow)and(Target.Kind=ribtRow))or((Mode=ribsmCell)and(Target.Kind=ribtCell))end;
function BodyCommandSelectionPermits(Mode:TRuneIntegratedBodySelectionMode;const C:TRuneIntegratedBodyCommand;const T:TRuneIntegratedBodyTarget):Boolean;
begin
 case C.SelectionEffect of
 ribsePreserve:Result:=True;
 ribseTargetRow:Result:=Mode=ribsmRow;
 ribseTargetCell:Result:=(Mode=ribsmCell)and(T.Kind=ribtCell)
 else Result:=False end
end;
function BodyAnchorPermits(const Bind:TRuneIntegratedBodyBinding;const C:TRuneIntegratedBodyCommand):Boolean;
begin
 if C.Kind=ribckCopy then Result:=(Bind.Target.Kind=ribtCell)and(Bind.Anchor=ribaFocusedCell)
 else Result:=((Bind.Target.Kind=ribtRow)and(Bind.Anchor=ribaRow))or((Bind.Target.Kind=ribtCell)and(Bind.Anchor in [ribaCell,ribaIcon]))
end;
function TRuneIntegratedBodyActionProfile.Clone:TRuneIntegratedBodyActionProfile;
begin Result:=Self;Result.Commands:=Copy(Commands);Result.Bindings:=Copy(Bindings)end;
function TRuneIntegratedBodyActionProfile.SamePolicy(const Other:TRuneIntegratedBodyActionProfile):Boolean;
var I:Integer;
begin
 Result:=(Present=Other.Present)and(SelectionMode=Other.SelectionMode)and
  (Length(Commands)=Length(Other.Commands))and(Length(Bindings)=Length(Other.Bindings));
 if Result then begin
  for I:=0 to High(Commands)do if not Commands[I].Matches(Other.Commands[I])then Exit(False);
  for I:=0 to High(Bindings)do if not Bindings[I].Matches(Other.Bindings[I])then Exit(False)
 end
end;
function TRuneIntegratedBodyActionProfile.Matches(const Other:TRuneIntegratedBodyActionProfile):Boolean;
begin Result:=SamePolicy(Other)and(PolicyEpoch=Other.PolicyEpoch)and(SelectionEpoch=Other.SelectionEpoch)and Selection.Matches(Other.Selection)and CopySource.Matches(Other.CopySource)end;
function TRuneIntegratedBodyActionProfile.HasCopyCommand:Boolean;
var I:Integer;
begin for I:=0 to High(Commands)do if Commands[I].Kind=ribckCopy then Exit(True);Result:=False end;
function TRuneIntegratedBodyActionProfile.CommandIndex(const Key:TRuneTableKey):Integer;
var I:Integer;
begin for I:=0 to High(Commands)do if Commands[I].Key.Matches(Key)then Exit(I);Result:=-1 end;
function TRuneIntegratedBodyActionProfile.BindingIndex(const Key:TRuneTableKey;const Target:TRuneIntegratedBodyTarget):Integer;
var I:Integer;
begin for I:=0 to High(Bindings)do if Bindings[I].Command.Matches(Key)and Bindings[I].Target.Matches(Target)then Exit(I);Result:=-1 end;
procedure TRuneIntegratedBodyActionProfile.ValidateShape;
var I,K,Cmp:Integer;C:TRuneIntegratedBodyCommand;Bind:TRuneIntegratedBodyBinding;
 RowRoute,CellRoute:string;Rows,CellRows,Cells:TDictionary<string,Byte>;
begin
 if not Present then begin
  if not Matches(Default(TRuneIntegratedBodyActionProfile))then Bad('absent D1 profile payload');Exit
 end;
 if(PolicyEpoch=0)or(SelectionEpoch=0)or not(SelectionMode in [ribsmNone,ribsmRow,ribsmCell])or(Length(Commands)>64)or(Length(Bindings)>8192)then Bad('D1 profile bound');
 if Selection.Present then begin if not Selection.Target.Valid or not BodyModePermits(SelectionMode,Selection.Target)then Bad('D1 selection mode')end
 else if Selection.Presented or not Selection.Target.Matches(Default(TRuneIntegratedBodyTarget))then Bad('absent D1 selection payload');
 if CopySource.Present then begin if not HasCopyCommand or(CopySource.Epoch=0)or not CopySource.Target.Valid or(CopySource.Target.Kind<>ribtCell)then Bad('D1 copy source identity')end
 else if not CopySource.Matches(Default(TRuneIntegratedCopySource))then Bad('absent D1 copy source payload');
 for I:=0 to High(Commands)do begin if not Commands[I].Valid then Bad('D1 command');
  if(I>0)and(FacetKeyCompare(Commands[I-1].Key,Commands[I].Key)>=0)then Bad('D1 command ordering')end;
 Rows:=TDictionary<string,Byte>.Create;CellRows:=nil;Cells:=nil;
 try
  CellRows:=TDictionary<string,Byte>.Create;Cells:=TDictionary<string,Byte>.Create;
  for I:=0 to High(Bindings)do begin
   Bind:=Bindings[I];K:=CommandIndex(Bind.Command);if(K<0)or not Bind.Target.Valid then Bad('D1 exact binding');C:=Commands[K];
   if not BodyAnchorPermits(Bind,C)or not BodyCommandSelectionPermits(SelectionMode,C,Bind.Target)or
    ((C.Kind=ribckCopy)and(SelectionMode=ribsmNone))then Bad('D1 binding policy');
   if I>0 then begin Cmp:=FacetKeyCompare(Bindings[I-1].Command,Bind.Command);
    if Cmp=0 then Cmp:=Bindings[I-1].Target.Compare(Bind.Target);if Cmp>=0 then Bad('D1 binding order')end;
   RowRoute:=Q(Bind.Target.Row.Wire)+':'+IntToStr(Ord(C.Gesture));
   if Bind.Target.Kind=ribtRow then begin
    if CellRows.ContainsKey(RowRoute)or Rows.ContainsKey(RowRoute)then Bad('D1 intersecting row gesture');Rows.Add(RowRoute,0)
   end else begin
    CellRoute:=RowRoute+':'+Q(Bind.Target.Column.Wire);
    if Rows.ContainsKey(RowRoute)or Cells.ContainsKey(CellRoute)then Bad('D1 intersecting cell gesture');
    Cells.Add(CellRoute,0);if not CellRows.ContainsKey(RowRoute)then CellRows.Add(RowRoute,0)
   end
  end
 finally Cells.Free;CellRows.Free;Rows.Free end
end;
procedure TRuneIntegratedBodyActionProfile.ValidateFor(const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue);
var Bind:TRuneIntegratedBodyBinding;D:TRuneTableCellDecoration;A:TRuneTableCellAsset;Exists,ArtFound:Boolean;S:string;
 Cells:TRuneTableCellDecorations;Assets:TRuneTableCellAssets;
begin
 Body.ValidateFor(Header);ValidateShape;if not Present then Exit;
 if Selection.Present then begin
  Exists:=Body.Data.RowIndex(Selection.Target.Row)>=0;
  if ((Selection.Target.Kind=ribtCell)and(Header.ColumnIndex(Selection.Target.Column)<0))or
   (not Exists and not((Length(Body.Data.Columns)=0)and(Header.SourceTotal>0)))or
   (Selection.Presented<>Selection.Target.Displayed(Body))then Bad('D1 selection exact presentation')
 end;
 if CopySource.Present and not CopySource.Target.Displayed(Body)then Bad('D1 retained pressed cell not displayed');
 Cells:=Body.Presentation.Cells;Assets:=Body.Presentation.Assets;
 for Bind in Bindings do begin
  if not Bind.Target.Displayed(Body)then Bad('D1 binding not displayed');
  if Bind.Anchor=ribaIcon then begin
   ArtFound:=False;
   for D in Cells do if D.RowKey.Matches(Bind.Target.Row)and D.ColumnKey.Matches(Bind.Target.Column)then begin
    if D.IconAction or D.BandAction or not D.AssetKey.Valid then Bad('D1 passive icon anchor');
    for A in Assets do if A.Key.Matches(D.AssetKey)then begin ArtFound:=A.Icon.Kind in [rikPng,rikSvg];Break end;Break
   end;
   if not ArtFound then Bad('D1 passive PNG/SVG artwork required')
  end
 end;
 S:=ToJson;if S=''then Bad('D1 profile serialization')
end;
procedure TRuneIntegratedBodyActionProfile.ValidateTransition(const Previous:TRuneIntegratedBodyActionProfile);
begin
 if not Present or not Previous.Present or(SelectionMode<>Previous.SelectionMode)then Bad('D1 profile/mode switch requires retirement');
 if SamePolicy(Previous)then begin if PolicyEpoch<>Previous.PolicyEpoch then Bad('D1 unchanged policy epoch')end
 else if PolicyEpoch<=Previous.PolicyEpoch then Bad('D1 changed policy epoch');
 if Selection.SameTarget(Previous.Selection)then begin if SelectionEpoch<>Previous.SelectionEpoch then Bad('D1 unchanged target epoch')end
 else if SelectionEpoch<=Previous.SelectionEpoch then Bad('D1 changed target epoch');
 if CopySource.Present and Previous.CopySource.Present and not CopySource.Matches(Previous.CopySource)and
  (CopySource.Epoch<=Previous.CopySource.Epoch)then Bad('D1 pressed source epoch')
end;
procedure TRuneIntegratedBodyActionProfile.ValidateAction(const Action:TRuneIntegratedBodyAction;const Body:TRuneIntegratedBodyValue);
var K,J,DR,DC:Integer;C:TRuneIntegratedBodyCommand;Adjacent:Boolean;
begin
 if not Present or not Action.Valid or not Action.Target.Displayed(Body)then Bad('D1 target not current');
 case Action.Kind of
 ribakSelect:begin
  if HasCopyCommand or not BodyModePermits(SelectionMode,Action.Target)or
   (Selection.Present and Selection.Presented and Selection.Target.Matches(Action.Target))then Bad('D1 no-op/selection mode or press required')
 end;
 ribakPress:if not HasCopyCommand or not BodyModePermits(SelectionMode,Action.Target)or not Action.PressedCell.Displayed(Body)then Bad('D1 actual pressed cell required');
 ribakNavigate:begin
  if (SelectionMode<>ribsmCell)or not Selection.Present or not Selection.Presented or not Selection.Target.Matches(Action.FromTarget)or
   not Action.FromTarget.Displayed(Body)then Bad('D1 navigation current selection');
  DR:=Body.Data.RowIndex(Action.Target.Row)-Body.Data.RowIndex(Action.FromTarget.Row);
  DC:=Body.Data.ColumnIndex(Action.Target.Column)-Body.Data.ColumnIndex(Action.FromTarget.Column);
  Adjacent:=False;case Action.Direction of ribdUp:Adjacent:=(DR=-1)and(DC=0);ribdDown:Adjacent:=(DR=1)and(DC=0);
   ribdLeft:Adjacent:=(DR=0)and(DC=-1);ribdRight:Adjacent:=(DR=0)and(DC=1)end;
  if not Adjacent then Bad('D1 navigation exact adjacent cell')
 end;
 ribakInvoke:begin
  K:=CommandIndex(Action.Command);J:=BindingIndex(Action.Command,Action.Target);if(K<0)or(J<0)then Bad('D1 unbound command');
  C:=Commands[K];if not C.Valid or(C.Gesture<>Action.Gesture)or(Bindings[J].Anchor<>Action.Anchor)or
   not BodyAnchorPermits(Bindings[J],C)or not BodyCommandSelectionPermits(SelectionMode,C,Action.Target)then Bad('D1 exact action binding');
  if C.Kind=ribckCopy then begin
   if not CopySource.Present or not CopySource.Target.Displayed(Body)or not Selection.Present or not Selection.Presented or
    not Selection.Target.Row.Matches(Action.Target.Row)or((Selection.Target.Kind=ribtCell)and not Selection.Target.Matches(Action.Target))then Bad('D1 copy needs exact trigger and retained pressed cell')
  end else if (Action.HasPressedCell<>HasCopyCommand)or(Action.HasPressedCell and not Action.PressedCell.Displayed(Body))then Bad('D1 pointer command pressed source proof')
 end
 end
end;
function TRuneIntegratedBodyActionProfile.SelectionAfter(const Action:TRuneIntegratedBodyAction):TRuneIntegratedBodySelection;
var K:Integer;
begin
 Result:=Selection;if Action.Kind in [ribakSelect,ribakPress,ribakNavigate]then begin Result.Present:=True;Result.Presented:=True;Result.Target:=Action.Target;Exit end;
 K:=CommandIndex(Action.Command);if K<0 then Bad('D1 unbound command');
 case Commands[K].SelectionEffect of
 ribseTargetRow:begin Result.Present:=True;Result.Presented:=True;Result.Target:=Action.Target;Result.Target.Kind:=ribtRow;Result.Target.Column:=Default(TRuneTableKey)end;
 ribseTargetCell:begin Result.Present:=True;Result.Presented:=True;Result.Target:=Action.Target end
 end
end;
procedure TRuneIntegratedBodyActionProfile.ValidateSelectionCommit(const Action:TRuneIntegratedBodyAction;const Next:TRuneIntegratedBodyActionProfile;const Body:TRuneIntegratedBodyValue);
var Expected:TRuneIntegratedBodySelection;
begin
 ValidateAction(Action,Body);Next.ValidateTransition(Self);if not Next.SamePolicy(Self)or(Next.PolicyEpoch<>PolicyEpoch)then Bad('D1 selection-only policy');
 Expected:=SelectionAfter(Action);if not Next.Selection.Matches(Expected)then Bad('D1 actual declared selection successor');
 if Action.HasPressedCell then begin
  if not Next.CopySource.Present or not Next.CopySource.Target.Matches(Action.PressedCell)or
   (CopySource.Present and(Next.CopySource.Epoch<=CopySource.Epoch))then Bad('D1 actual pressed source successor')
 end else if not Next.CopySource.Matches(CopySource)or Expected.Matches(Selection)then Bad('D1 selection-only successor preserves pressed source')
end;
procedure TRuneIntegratedBodyActionProfile.ValidateCurrent(const Action:TRuneIntegratedBodyAction;Effect:TRuneHeaderEffect;const Body:TRuneIntegratedBodyValue);
var AfterSelection:TRuneIntegratedBodySelection;
begin
 ValidateAction(Action,Body);AfterSelection:=SelectionAfter(Action);
 if not(Effect in [rheCommitted,rheRejected])or((Effect=rheCommitted)and
  ((Action.Kind<>ribakInvoke)or Action.HasPressedCell or not AfterSelection.Matches(Selection)))then Bad('D1 known-current effect requires preserved selection/pressed source')
end;
function TRuneIntegratedBodyActionProfile.ToJson:string;
var J:TRuneJsonBuilder;I:Integer;S:string;C:TRuneIntegratedBodyCommand;Bind:TRuneIntegratedBodyBinding;
begin
 ValidateShape;if not Present then Bad('D1 profile absent');
 if Selection.Present then S:='{"target":'+Selection.Target.ToJson+',"presented":'+B(Selection.Presented)+'}' else S:='null';
 J:=TRuneJsonBuilder.Create;
 try
  J.Append('{"profile":"d1","policy_epoch":'+U(PolicyEpoch)+',"selection_epoch":'+U(SelectionEpoch)+
   ',"selection_mode":'+Q(BodyModeName(SelectionMode))+',"selection":'+S+',"commands":[');
  for I:=0 to High(Commands)do begin if I>0 then J.Append(',');C:=Commands[I];
   J.Append('{"key":'+Q(C.Key.Wire)+',"kind":'+Q(BodyCommandName(C.Kind))+',"gesture":'+Q(BodyGestureName(C.Gesture))+
    ',"selection_effect":'+Q(BodySelectionEffectName(C.SelectionEffect))+'}')
  end;
  J.Append('],"bindings":[');
  for I:=0 to High(Bindings)do begin if I>0 then J.Append(',');Bind:=Bindings[I];
   J.Append('{"command":'+Q(Bind.Command.Wire)+',"target":'+Bind.Target.ToJson+',"anchor":'+Q(BodyAnchorName(Bind.Anchor))+'}')
  end;
  J.Append(']');if CopySource.Present then J.Append(',"copy_source":{"target":'+CopySource.Target.ToJson+',"epoch":'+U(CopySource.Epoch)+'}');
  J.Append('}');Result:=FacetBound(J.Value,4194304)
 finally J.Free end
end;
function TRuneIntegratedBodyReceipt.Valid:Boolean;
begin Result:=(Serial<>0)and Scope.Valid and Expected.Valid and(Scope.OwnerIncarnation=Expected.Body.SourceEpoch)and Action.Valid end;
function TRuneIntegratedBodyReceipt.Matches(const Other:TRuneIntegratedBodyReceipt):Boolean;
begin Result:=Valid and Other.Valid and(Serial=Other.Serial)and Scope.Matches(Other.Scope)and Expected.Matches(Other.Expected)and Action.Matches(Other.Action)end;
function TRuneIntegratedBodyReceipt.ToJson:string;
begin
 if not Valid then Bad('D1 body receipt');
 Result:='{"serial":'+U(Serial)+',"scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+',"action":'+Action.ToJson+'}'
end;
function TRuneIntegratedBodyTransaction.Definite:Boolean;
begin
 Result:=False;if(Phase<>ritTerminal)or not Receipt.Valid or not HasEffect or not HasView then Exit;
 case View of
 ribvCurrent:Result:=(Effect=rheRejected)and not HasActual;
 ribvCompletedCurrent:Result:=(Effect in [rheCommitted,rheRejected])and HasActual and Actual.Matches(Receipt.Expected)and
  ((Effect<>rheCommitted)or((Receipt.Action.Kind=ribakInvoke)and not Receipt.Action.HasPressedCell));
 ribvPublished:Result:=(Effect=rheCommitted)and HasActual and Actual.Valid and Actual.Body.SuccessorOf(Receipt.Expected.Body);
 ribvRetired:Result:=(Effect in [rheCommitted,rheRejected])and HasActual and Actual.Valid
 end
end;
function TRuneIntegratedBodyTransaction.Matches(const Other:TRuneIntegratedBodyTransaction):Boolean;
begin
 Result:=(Phase=Other.Phase)and Receipt.Matches(Other.Receipt)and(HasEffect=Other.HasEffect)and
  ((not HasEffect)or(Effect=Other.Effect))and(HasView=Other.HasView)and((not HasView)or(View=Other.View))and
  (HasActual=Other.HasActual)and((not HasActual)or Actual.Matches(Other.Actual))
end;
function TRuneIntegratedBodyTransaction.ToTerminalJson:string;
var A:string;
begin
 if not Definite then Bad('D1 definite terminal identity');if HasActual then A:=Actual.ToJson else A:='null';
 Result:='{"receipt":'+Receipt.ToJson+',"phase":"terminal","effect":'+Q(EffectName(Effect))+',"view":'+Q(BodyViewName(View))+',"actual":'+A+'}'
end;
function ReadBodyTarget(N:TRuneJsonValue):TRuneIntegratedBodyTarget;
var S:string;
begin
 Result:=Default(TRuneIntegratedBodyTarget);Shape(N,jkObject);S:=Text(N,'kind');Result.Row:=Key(N,'row');
 if S='row'then begin Shape(N,jkObject,2);Result.Kind:=ribtRow end
 else if S='cell'then begin Shape(N,jkObject,3);Result.Kind:=ribtCell;Result.Column:=Key(N,'column')end else Bad('D1 target kind');
 if not Result.Valid then Bad('D1 exact body target')
end;
function ReadBodyGesture(const S:string):TRuneIntegratedBodyGesture;
var V:TRuneIntegratedBodyGesture;
begin for V:=ribgPrimary to ribgCopyChord do if BodyGestureName(V)=S then Exit(V);Bad('D1 gesture');Result:=ribgNone end;
function ReadBodyAnchor(const S:string):TRuneIntegratedBodyAnchor;
var V:TRuneIntegratedBodyAnchor;
begin for V:=ribaRow to ribaFocusedCell do if BodyAnchorName(V)=S then Exit(V);Bad('D1 anchor');Result:=ribaNone end;
function ReadBodyAction(N:TRuneJsonValue):TRuneIntegratedBodyAction;
var S:string;V:TRuneJsonValue;D:TRuneIntegratedBodyDirection;Found:Boolean;
begin
 Result:=Default(TRuneIntegratedBodyAction);Shape(N,jkObject);S:=Text(N,'kind');Result.Target:=ReadBodyTarget(Field(N,'target'));
 if S='body_select'then begin Shape(N,jkObject,2);Result.Kind:=ribakSelect end
 else if S='body_press'then begin Shape(N,jkObject,3);Result.Kind:=ribakPress;Result.HasPressedCell:=True;Result.PressedCell:=ReadBodyTarget(Field(N,'cell'))end
 else if S='body_navigate'then begin Shape(N,jkObject,4);Result.Kind:=ribakNavigate;Result.FromTarget:=ReadBodyTarget(Field(N,'from'));S:=Text(N,'direction');Found:=False;
  for D:=ribdUp to ribdRight do if BodyDirectionName(D)=S then begin Result.Direction:=D;Found:=True;Break end;if not Found then Bad('D1 direction')
 end else if S='body_invoke'then begin
  V:=N.Field('pressed_cell');if V<>nil then begin Shape(N,jkObject,6);Result.HasPressedCell:=True;Result.PressedCell:=ReadBodyTarget(V)end else Shape(N,jkObject,5);
  Result.Kind:=ribakInvoke;Result.Command:=Key(N,'command');Result.Gesture:=ReadBodyGesture(Text(N,'gesture'));Result.Anchor:=ReadBodyAnchor(Text(N,'anchor'))
 end else Bad('D1 body action kind');
 if not Result.Valid then Bad('D1 body action shape')
end;
function ReadBodyActionProfileValue(N:TRuneJsonValue):TRuneIntegratedBodyActionProfile;
var S:string;A,V:TRuneJsonValue;I:Integer;K:TRuneIntegratedBodySelectionMode;C:TRuneIntegratedBodyCommandKind;E:TRuneIntegratedBodySelectionEffect;Found:Boolean;
begin
 Result:=Default(TRuneIntegratedBodyActionProfile);Shape(N,jkObject);V:=N.Field('copy_source');
 if V<>nil then begin Shape(N,jkObject,8);Shape(V,jkObject,2);Result.CopySource.Present:=True;Result.CopySource.Target:=ReadBodyTarget(Field(V,'target'));Result.CopySource.Epoch:=ReadUInt(V,'epoch')end
 else Shape(N,jkObject,7);if Text(N,'profile')<>'d1' then Bad('D1 profile tag');
 Result.Present:=True;Result.PolicyEpoch:=ReadUInt(N,'policy_epoch');Result.SelectionEpoch:=ReadUInt(N,'selection_epoch');S:=Text(N,'selection_mode');Found:=False;
 for K:=Low(K)to High(K)do if BodyModeName(K)=S then begin Result.SelectionMode:=K;Found:=True;Break end;
 if not Found then Bad('D1 selection mode');
 V:=Field(N,'selection');if V.Kind<>jkNull then begin Shape(V,jkObject,2);Result.Selection.Present:=True;
  Result.Selection.Target:=ReadBodyTarget(Field(V,'target'));Result.Selection.Presented:=Flag(V,'presented')end;
 A:=Field(N,'commands');Shape(A,jkArray);if A.Count>64 then Bad('D1 commands bound');SetLength(Result.Commands,A.Count);
 for I:=0 to High(Result.Commands)do begin V:=A.Child(I);Shape(V,jkObject,4);Result.Commands[I].Key:=Key(V,'key');S:=Text(V,'kind');Found:=False;
  for C:=ribckCopy to ribckOwnerCommand do if BodyCommandName(C)=S then begin Result.Commands[I].Kind:=C;Found:=True;Break end;
  if not Found then Bad('D1 command kind');Result.Commands[I].Gesture:=ReadBodyGesture(Text(V,'gesture'));
  S:=Text(V,'selection_effect');Found:=False;for E:=Low(E)to High(E)do if BodySelectionEffectName(E)=S then begin Result.Commands[I].SelectionEffect:=E;Found:=True;Break end;
  if not Found then Bad('D1 selection effect')
 end;
 A:=Field(N,'bindings');Shape(A,jkArray);if A.Count>8192 then Bad('D1 bindings bound');SetLength(Result.Bindings,A.Count);
 for I:=0 to High(Result.Bindings)do begin V:=A.Child(I);Shape(V,jkObject,3);Result.Bindings[I].Command:=Key(V,'command');
  Result.Bindings[I].Target:=ReadBodyTarget(Field(V,'target'));Result.Bindings[I].Anchor:=ReadBodyAnchor(Text(V,'anchor'))end;
 Result.ValidateShape
end;
function ReadRuneIntegratedBodyActionProfile(const Json:string):TRuneIntegratedBodyActionProfile;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(FacetBound(Json,4194304));try Result:=ReadBodyActionProfileValue(D.Root)finally D.Free end end;
function IsRuneIntegratedBodyReceiptValue(N:TRuneJsonValue):Boolean;
var A,K:TRuneJsonValue;
begin
 Result:=False;if(N=nil)or(N.Kind<>jkObject)then Exit;A:=N.Field('action');
 if(A=nil)or(A.Kind<>jkObject)then Exit;K:=A.Field('kind');
 Result:=(K<>nil)and(K.Kind=jkString)and((K.Text='body_select')or(K.Text='body_invoke')or(K.Text='body_press')or(K.Text='body_navigate'))
end;
function ReadRuneIntegratedBodyReceiptValue(N:TRuneJsonValue):TRuneIntegratedBodyReceipt;
begin Shape(N,jkObject,4);Result:=Default(TRuneIntegratedBodyReceipt);Result.Serial:=ReadUInt(N,'serial');
 Result.Scope:=ReadScope(Field(N,'scope'));Result.Expected:=ReadPair(Field(N,'expected'));Result.Action:=ReadBodyAction(Field(N,'action'));
 if not Result.Valid then Bad('D1 receipt identity')end;
function ReadRuneIntegratedBodyReceipt(const Json:string):TRuneIntegratedBodyReceipt;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadRuneIntegratedBodyReceiptValue(D.Root)finally D.Free end end;
function ReadBodyTransactionValue(N:TRuneJsonValue):TRuneIntegratedBodyTransaction;
var K:string;V:TRuneJsonValue;View:TRuneIntegratedBodyViewResult;Found:Boolean;
begin
 Result:=Default(TRuneIntegratedBodyTransaction);if N.Kind=jkNull then Exit;
 Shape(N,jkObject,5);Result.Receipt:=ReadRuneIntegratedBodyReceiptValue(Field(N,'receipt'));K:=Text(N,'phase');
 if K='offered'then Result.Phase:=ritOffered else if K='claimed'then Result.Phase:=ritClaimed
 else if K='executing'then Result.Phase:=ritExecuting else if K='published'then Result.Phase:=ritPublished
 else if K='adopted'then Result.Phase:=ritAdopted else if K='terminal'then Result.Phase:=ritTerminal
 else if K='cleanup_pending'then Result.Phase:=ritCleanupPending else Bad('D1 phase');
 V:=Field(N,'effect');Result.HasEffect:=V.Kind<>jkNull;if Result.HasEffect then begin Result.Effect:=ReadEffect(V);if Result.Effect=rheUnchanged then Bad('D1 unchanged effect')end;
 V:=Field(N,'view');Result.HasView:=V.Kind<>jkNull;if Result.HasView then begin Shape(V,jkString);Found:=False;
  for View:=Low(View)to High(View)do if BodyViewName(View)=V.Text then begin Result.View:=View;Found:=True;Break end;
  if not Found then Bad('D1 view')end;
 V:=Field(N,'actual');Result.HasActual:=V.Kind<>jkNull;if Result.HasActual then begin Result.Actual:=ReadPair(V);
  if not Result.Actual.Valid or(Result.Actual.Body.SourceEpoch<>Result.Receipt.Scope.OwnerIncarnation)then Bad('D1 actual scope')end;
 case Result.Phase of
 ritOffered,ritClaimed:if Result.HasEffect or Result.HasView or Result.HasActual then Bad('D1 premature outcome');
 ritExecuting:if Result.HasView or Result.HasActual then Bad('D1 executing outcome');
 ritPublished,ritAdopted:if not Result.HasEffect or(Result.Effect<>rheCommitted)or Result.HasView or not Result.HasActual or
  not Result.Actual.Body.SuccessorOf(Result.Receipt.Expected.Body)then Bad('D1 published successor');
 ritTerminal:if not Result.Definite and not(Result.HasEffect and (Result.Effect=rheIndeterminate)and Result.HasView and
  (Result.View=ribvRetired)and Result.HasActual)then Bad('D1 invalid terminal');
 ritCleanupPending:if not Result.HasEffect or not Result.HasView or(Result.View<>ribvCleanupPending)then Bad('D1 cleanup shape')
 end
end;
function ReadRuneIntegratedBodyTransaction(const Json:string):TRuneIntegratedBodyTransaction;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Shape(D.Root,jkObject,1);Result:=ReadBodyTransactionValue(Field(D.Root,'transaction'))finally D.Free end end;
function D1Op(const S:string):string;
begin Result:=Bound('{"op":"d1","d1":{'+S+'}}')end;
function RuneIntegratedBodyReceiptJson(Op:TRuneIntegratedBodyReceiptOp;const Receipt:TRuneIntegratedBodyReceipt):string;
const Names:array[TRuneIntegratedBodyReceiptOp]of string=('get_body_transaction','claim_body','begin_body','decline_body','finish_body','hold_body_cleanup','retire_body_transaction');
begin Result:=D1Op('"op":'+Q(Names[Op])+',"receipt":'+Receipt.ToJson)end;
function RuneIntegratedBodyMarkJson(const Receipt:TRuneIntegratedBodyReceipt;Effect:TRuneHeaderEffect):string;
begin if Effect=rheUnchanged then Bad('D1 unchanged effect');Result:=D1Op('"op":"mark_body_effect","receipt":'+Receipt.ToJson+',"effect":'+Q(EffectName(Effect)))end;
function RuneIntegratedBodyAdoptJson(const Receipt:TRuneIntegratedBodyReceipt;const Actual:TRuneIntegratedPairStamp):string;
begin if not Actual.Valid or not Actual.Body.SuccessorOf(Receipt.Expected.Body)then Bad('D1 adopt actual successor');Result:=D1Op('"op":"adopted_body","receipt":'+Receipt.ToJson+',"actual":'+Actual.ToJson)end;
function RuneIntegratedBodyAckJson(const Terminal:TRuneIntegratedBodyTransaction):string;
begin Result:=D1Op('"op":"ack_body_transaction","terminal":'+Terminal.ToTerminalJson)end;
function D1PairContent(const Header:TRuneHeaderSnapshot;const InlineProfile:TRuneIntegratedFilterProfile;
 const BodyProfile:TRuneIntegratedBodyActionProfile;const Body:TRuneIntegratedBodyValue;const Expected:TRuneIntegratedBodyStamp;AdditionalFiniteOwnedBytes:Int64=0):string;
var S:string;
begin
 if not BodyProfile.Present then Bad('D1 profile required');BodyProfile.ValidateFor(Header,Body);
 if InlineProfile.Enabled then S:=RuneIntegratedB1HeaderJson(Header,InlineProfile,AdditionalFiniteOwnedBytes)else S:=RuneIntegratedHeaderJson(Header);
 Result:=',"header":'+S+',"body_action_profile":'+BodyProfile.ToJson+',"body":'+Body.ReplaceJson(Expected)
end;
function RuneIntegratedD1InstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
 const Header:TRuneHeaderSnapshot;const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;
 const Body:TRuneIntegratedBodyValue):string;
begin if not Scope.Valid or not Expected.Valid or(Expected.SourceEpoch<>Scope.OwnerIncarnation)then Bad('D1 install scope');
 Result:=D1Op('"op":"install_at","scope":'+Scope.ToJson+',"expected_body":'+Expected.ToJson+D1PairContent(Header,InlineProfile,BodyProfile,Body,Expected))end;
function RuneIntegratedD1RefreshJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp;
 const Header:TRuneHeaderSnapshot;const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;
 const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64):string;
begin if not Scope.Valid or not Expected.Valid or(Expected.Body.SourceEpoch<>Scope.OwnerIncarnation)then Bad('D1 refresh scope');
 Result:=D1Op('"op":"refresh_at","scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+D1PairContent(Header,InlineProfile,BodyProfile,Body,Expected.Body,AdditionalFiniteOwnedBytes))end;
function RuneIntegratedD1PublishHeaderJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;
 const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64):string;
begin Result:=D1Op('"op":"publish_header_pair","receipt":'+Receipt.ToJson+D1PairContent(Header,InlineProfile,BodyProfile,Body,Receipt.Expected.Body,AdditionalFiniteOwnedBytes))end;
function RuneIntegratedD1PublishBodyJson(const Receipt:TRuneIntegratedBodyReceipt;const Header:TRuneHeaderSnapshot;
 const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;const Body:TRuneIntegratedBodyValue):string;
begin if not Header.Stamp.Matches(Receipt.Expected.Header)then Bad('D1 selection-only header');
 Result:=D1Op('"op":"publish_body_pair","receipt":'+Receipt.ToJson+D1PairContent(Header,InlineProfile,BodyProfile,Body,Receipt.Expected.Body))end;
function RuneIntegratedD1CompleteCurrentJson(const Receipt:TRuneIntegratedBodyReceipt;Effect:TRuneHeaderEffect;
 const Header:TRuneHeaderSnapshot;const InlineProfile:TRuneIntegratedFilterProfile;const BodyProfile:TRuneIntegratedBodyActionProfile;
 const Body:TRuneIntegratedBodyValue):string;
begin
 if not Header.Stamp.Matches(Receipt.Expected.Header)then Bad('D1 same current header');BodyProfile.ValidateCurrent(Receipt.Action,Effect,Body);
 Result:=D1Op('"op":"complete_body_current","receipt":'+Receipt.ToJson+',"effect":'+Q(EffectName(Effect))+D1PairContent(Header,InlineProfile,BodyProfile,Body,Receipt.Expected.Body))
end;

function FiniteProjectionOwnedBytes(const P:TRuneIntegratedFilterColumns):Int64;
var I:Integer;
begin
 Result:=0;
 for I:=0 to High(P)do if P[I].Profile.PagedValues.Grouping=rhpgCivilDateYmdFinite then begin
  Inc(Result,P[I].Profile.PagedValues.FiniteAllocatedBytes+P[I].Profile.PagedValues.FiniteEncodedBytes);
  Inc(Result,Int64(Length(P[I].Criterion.PagedFacet.Rules))*SizeOf(TRuneHeaderPagedFacetRule))
 end
end;
function ReadRuneIntegratedState(const Json:string;InlineB1:Boolean):TRuneIntegratedReadState;
var D:TRuneBindingJson;N,V,H,A,DP,Tx:TRuneJsonValue;Projected:TRuneHeaderSnapshot;B1:TRuneIntegratedFilterHeaderProjection;FiniteBytes:Int64;
begin
 Result:=Default(TRuneIntegratedReadState);B1:=Default(TRuneIntegratedFilterHeaderProjection);
 if InlineB1 then D:=TRuneBindingJson.Create(Bound(Json),'finite_universe',RuneHeaderMaxFiniteFacetLeaves)
 else D:=TRuneBindingJson.Create(Bound(Json));
 try N:=D.Root;Shape(N,jkObject);DP:=N.Field('body_action_profile');
 if DP=nil then Shape(N,jkObject,11)else Shape(N,jkObject,12);
 Result.Scope:=ReadScope(Field(N,'scope'));Result.BodyStamp:=ReadBodyStamp(Field(N,'body'));
 if Result.BodyStamp.SourceEpoch<>Result.Scope.OwnerIncarnation then Bad('body scope');
 Result.SourceUncertain:=Flag(N,'source_uncertain');Result.Retired:=Flag(N,'retired');Result.Presented:=Flag(N,'presented');Result.Enabled:=Flag(N,'enabled');
 V:=Field(N,'actual');H:=Field(N,'header');A:=Field(N,'body_value');Result.HasPair:=V.Kind<>jkNull;
 if Result.HasPair then begin Result.Actual:=ReadPair(V);
  if InlineB1 then begin B1:=ReadB1HeaderValue(H,D.BoundedDocumentBytes);Projected:=B1.Base;Result.ProjectedHeader:=BuildIntegratedHeaderJson(B1.Base,B1.Columns,True) end
  else begin Projected:=ReadProjectedHeader(H);Result.ProjectedHeader:=RuneIntegratedHeaderJson(Projected) end;
  Result.Body:=ReadBody(A);Result.Body.ValidateFor(Projected);if not Result.Actual.Header.Matches(Projected.Stamp) or not Result.Actual.Body.Matches(Result.BodyStamp) then Bad('paired readback mismatch') end
 else begin Shape(H,jkNull);Shape(A,jkNull) end;
 if DP<>nil then begin if not Result.HasPair then Bad('D1 profile without pair');
  Result.BodyActionProfile:=ReadBodyActionProfileValue(DP);Result.BodyActionProfile.ValidateFor(Projected,Result.Body)end;
 Tx:=Field(N,'transaction');if(Tx.Kind<>jkNull)and IsRuneIntegratedBodyReceiptValue(Field(Tx,'receipt'))then begin
  if not Result.BodyActionProfile.Present then Bad('D1 receipt without profile');Result.BodyTransaction:=ReadBodyTransactionValue(Tx);
  if not Result.BodyTransaction.Receipt.Scope.Matches(Result.Scope)then Bad('D1 transaction scope')
 end else Result.Transaction:=ReadTransaction(Tx,InlineB1);Result.Publication:=ReadPublication(Field(N,'publication'));
 if (Result.Transaction.Phase<>ritNone) and not Result.Transaction.Receipt.Scope.Matches(Result.Scope) then Bad('transaction scope');
 if (Result.Publication.Phase<>rippNone) and not Result.Publication.Identity.Scope.Matches(Result.Scope) then Bad('publication scope');
 if Result.Enabled and (not Result.Presented or not Result.HasPair or Result.SourceUncertain or Result.Retired) then Bad('invalid input readiness');
 FiniteBytes:=FiniteProjectionOwnedBytes(B1.Columns)+RuneIntegratedFiniteReadbackBytes(Result);
 if FiniteBytes>0 then
  if D.OwnedDocumentBytes+FiniteBytes>MaxWire then Bad('finite civil paired read decoder/projection/receipt bound')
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
  if not C.Column.Valid or not (C.OperatorKind in B1Operators) or not C.Facet.EmptyPayload or not C.PagedFacet.EmptyPayload then Bad('B1 criterion identity/operator');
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
   if Criterion.OperatorKind=rhoFacetSet then begin if Criterion.PagedFacet.Present then Criterion.PagedFacet.Validate(rhpgNone,ValueKinds,RuneHeaderMaxFacetRules) else Criterion.Facet.Validate(ValueKinds,RuneHeaderMaxFacetRules);Exit(True) end;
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
function PagedSelectorJson(const S:TRuneHeaderPagedFacetSelector):string;forward;
function TRuneIntegratedPagedValues.FiniteAllocatedBytes:Int64;
begin
 if Length(FiniteUniverse)>RuneHeaderMaxFiniteFacetLeaves then Bad('finite civil allocation bound');
 Result:=Int64(Length(FiniteUniverse))*SizeOf(TRuneHeaderPagedFacetSelector);
 if HasFiniteUniverse then Inc(Result,SizeOf(TRuneHeaderPagedFacetSelectors)+SizeOf(Boolean))
end;
function TRuneIntegratedPagedValues.FiniteEncodedBytes:Int64;
var I:Integer;
begin
 Validate;Result:=0;if not HasFiniteUniverse then Exit;
 Result:=2;for I:=0 to High(FiniteUniverse)do begin
  if I>0 then Inc(Result);Inc(Result,Length(WireEncode(PagedSelectorJson(FiniteUniverse[I]))))
 end
end;
function TRuneIntegratedPagedValues.Clone:TRuneIntegratedPagedValues;
var Bytes:Int64;
begin
 Bytes:=FiniteAllocatedBytes;
 // Source and detached destination are both live; do not discount either.
 if Bytes+Bytes>4194304 then Bad('finite civil clone allocation bound');
 Result:=Self;Result.FiniteUniverse:=Copy(FiniteUniverse)
end;
function TRuneIntegratedPagedValues.MatchesUniverse(const Other:TRuneIntegratedPagedValues):Boolean;
var I:Integer;
begin
 Result:=(HasFiniteUniverse=Other.HasFiniteUniverse)and(Length(FiniteUniverse)=Length(Other.FiniteUniverse));
 if Result then for I:=0 to High(FiniteUniverse)do if not FiniteUniverse[I].Matches(Other.FiniteUniverse[I])then Exit(False)
end;
function TRuneIntegratedPagedValues.FiniteContains(const Selector:TRuneHeaderPagedFacetSelector):Boolean;
var I:Integer;
begin
 Result:=False;if Grouping<>rhpgCivilDateYmdFinite then Exit;
 Validate;Selector.Validate(Grouping);if Selector.Branch then Exit;
 for I:=0 to High(FiniteUniverse)do if FiniteUniverse[I].Matches(Selector)then Exit(True)
end;
function TRuneIntegratedPagedValues.FiniteChildren(HasParent:Boolean;const Parent:TRuneHeaderPagedFacetSelector):TRuneHeaderPagedFacetSelectors;
var I,N,Pass:Integer;S,L,Previous:TRuneHeaderPagedFacetSelector;
begin
 Validate;if Grouping<>rhpgCivilDateYmdFinite then Bad('finite civil children profile');
 if HasParent then begin Parent.Validate(Grouping);if not Parent.Branch then Bad('finite civil parent')end
 else if not Parent.Matches(Default(TRuneHeaderPagedFacetSelector))then Bad('finite civil absent parent');
 // One bounded derived vector can coexist with its immutable source universe.
 if FiniteAllocatedBytes+Int64(Length(FiniteUniverse))*SizeOf(TRuneHeaderPagedFacetSelector)>4194304 then Bad('finite civil children allocation bound');
 Result:=nil;N:=0;
 for Pass:=0 to 1 do begin
  if Pass=1 then begin SetLength(Result,N);N:=0 end;
  Previous:=Default(TRuneHeaderPagedFacetSelector);
  for I:=0 to High(FiniteUniverse)do begin
   L:=FiniteUniverse[I];
   if not HasParent then begin if L.Kind=rhpsValue then S:=L else S:=TRuneHeaderPagedFacetSelector.FromYear(L.Year)end
   else begin
    if not L.Under(Parent)then Continue;
    if Parent.Kind=rhpsYear then S:=TRuneHeaderPagedFacetSelector.FromMonth(L.Year,L.Month)else S:=L
   end;
   if (N=0)or not Previous.Matches(S)then begin if Pass=1 then Result[N]:=S;Previous:=S;Inc(N)end
  end
 end
end;
procedure TRuneIntegratedPagedValues.Validate;
var I:Integer;
begin
 if not Present then begin
  if AllowInclude or AllowExclude or AllowMatchNone or (Grouping<>rhpgNone) or GroupingId.Valid or
   (CatalogRevision<>0) or (CatalogFingerprint<>'') or (MaxRules<>0) or (ValueKinds<>[]) or HasFiniteUniverse or (Length(FiniteUniverse)<>0) then Bad('absent paged metadata payload');Exit
 end;
 if not (Grouping in [rhpgPagedFlat,rhpgCivilDateYmd,rhpgCivilDateYmdFinite]) or not GroupingId.Valid or (CatalogRevision=0) or
  not FacetFingerprintValid(CatalogFingerprint) or (MaxRules=0) or (MaxRules>RuneHeaderMaxFacetRules) or
  not (AllowInclude or AllowExclude or AllowMatchNone) or (ValueKinds=[]) or (ValueKinds-RuneHeaderFacetKinds<>[]) then Bad('paged metadata identity/cap');
 if (Grouping in [rhpgCivilDateYmd,rhpgCivilDateYmdFinite]) and (not (rhsDate in ValueKinds) or (ValueKinds-[rhsDate,rhsNull]<>[])) then Bad('civil facet value kinds');
 if Grouping=rhpgCivilDateYmdFinite then begin
  if not HasFiniteUniverse or not AllowInclude or AllowExclude or (MaxRules>RuneHeaderMaxFiniteFacetLeaves) or
   (Length(FiniteUniverse)>Integer(MaxRules))then Bad('finite civil metadata mode/universe bound');
  for I:=0 to High(FiniteUniverse)do begin
   FiniteUniverse[I].Validate(Grouping);
   if FiniteUniverse[I].Branch or not(FiniteUniverse[I].ValueKind in ValueKinds)or
    ((I>0)and(FiniteUniverse[I-1].Compare(FiniteUniverse[I])>=0))then Bad('finite civil universe canonical typed leaf set')
  end;
  if FiniteAllocatedBytes>4194304 then Bad('finite civil allocation bound')
 end else if HasFiniteUniverse or (Length(FiniteUniverse)<>0)then Bad('unexpected finite universe')
end;
procedure TRuneIntegratedPagedValues.ValidateForPolicy(HasPolicy:Boolean;const Policy:TRuneIntegratedFilterPolicy);
begin
 Validate;if not Present then Exit;
 if not HasPolicy or (Policy.Editor<>rifeFacet) or (Policy.ValueKinds<>ValueKinds) then Bad('paged facet policy mismatch');
 Policy.Validate
end;
function TRuneIntegratedPagedValues.SupportsReadback(const Selection:TRuneHeaderPagedFacetSelection):Boolean;
begin
 Result:=False;
 try
  Validate;if not Present or not Selection.GroupingId.Matches(GroupingId) then Exit;
  Selection.Validate(Grouping,RuneHeaderFacetKinds,RuneHeaderMaxFacetRules);Result:=True
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedPagedValues.SupportsApply(const Selection:TRuneHeaderPagedFacetSelection):Boolean;
var I:Integer;
begin
 Result:=False;
 try
  if not SupportsReadback(Selection) then Exit;
  Selection.Validate(Grouping,ValueKinds,MaxRules);
  if Grouping=rhpgCivilDateYmdFinite then begin
   if Length(FiniteUniverse)=0 then Exit;
   for I:=0 to High(Selection.Rules)do if not FiniteContains(Selection.Rules[I].Selector)then Exit
  end;
  case Selection.Mode of rhfmInclude:Result:=AllowInclude;rhfmExclude:Result:=AllowExclude;rhfmMatchNone:Result:=AllowMatchNone end
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedPagedValues.MatchesPolicy(const Other:TRuneIntegratedPagedValues):Boolean;
begin Result:=(Present=Other.Present) and (Grouping=Other.Grouping) and (GroupingId.Wire=Other.GroupingId.Wire) and
 (AllowInclude=Other.AllowInclude) and (AllowExclude=Other.AllowExclude) and (AllowMatchNone=Other.AllowMatchNone) and
 (MaxRules=Other.MaxRules) and (ValueKinds=Other.ValueKinds) end;
function TRuneIntegratedPagedValues.MatchesChoices(const Other:TRuneIntegratedPagedValues):Boolean;
begin Result:=(Present=Other.Present) and (Grouping=Other.Grouping) and (GroupingId.Wire=Other.GroupingId.Wire) and
 (CatalogRevision=Other.CatalogRevision) and (CatalogFingerprint=Other.CatalogFingerprint) and MatchesUniverse(Other) end;
procedure TRuneIntegratedPagedValues.ValidateChoiceSuccessor(const Other:TRuneIntegratedPagedValues);
begin
 Validate;Other.Validate;
 if Present and Other.Present and GroupingId.Matches(Other.GroupingId) then begin
  if Other.CatalogRevision<CatalogRevision then Bad('stale paged catalogue revision');
  if (Grouping=rhpgCivilDateYmdFinite)or(Other.Grouping=rhpgCivilDateYmdFinite)then begin
   if Grouping<>Other.Grouping then Bad('finite civil grouping identity cannot change');
   if not MatchesUniverse(Other)and(Other.CatalogFingerprint=CatalogFingerprint)then Bad('changed finite universe requires new fingerprint')
  end;
  if (Other.CatalogRevision=CatalogRevision) and ((Other.CatalogFingerprint<>CatalogFingerprint) or (Grouping<>Other.Grouping)or not MatchesUniverse(Other)) then Bad('same revision changed paged catalogue')
 end
end;
procedure ValidateFacetProfile(const P:TRuneIntegratedFilterColumnProfile);
begin
 P.PagedValues.ValidateForPolicy(P.HasPolicy,P.Policy);
 if P.PagedValues.Present then begin
  P.DistinctValues.Validate;if P.DistinctValues.Present then Bad('flat and paged facets exclusive')
 end else P.DistinctValues.ValidateForPolicy(P.HasPolicy,P.Policy);
 if P.DatePicker.Present and (P.DistinctValues.Present or P.PagedValues.Present) then Bad('date picker/facet exclusive')
end;
function TRuneIntegratedFilterColumnProfile.Clone:TRuneIntegratedFilterColumnProfile;
begin Result:=Self;Result.PagedValues:=PagedValues.Clone end;
function TRuneIntegratedFilterColumnProfile.Supports(const Criterion:TRuneHeaderCriterion):Boolean;
begin
 // Same-group persisted predicate stays exact readable even under reduced current policy.
 if Criterion.PagedFacet.Present then Exit(HasPolicy and (Policy.Editor=rifeFacet) and
  Criterion.Column.Valid and (Criterion.OperatorKind=rhoFacetSet) and (Length(Criterion.Values)=0) and
  Criterion.Facet.EmptyPayload and PagedValues.SupportsReadback(Criterion.PagedFacet));
 Result:=HasPolicy and Policy.Supports(Criterion);
 if Result and (Criterion.OperatorKind=rhoFacetSet) then Result:=DistinctValues.Supports(Criterion.Facet,Policy)
end;
function TRuneIntegratedFilterColumnProfile.MatchesColumns(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
begin Result:=Column.Matches(Other.Column) and (ClearAllowed=Other.ClearAllowed) and (HasPolicy=Other.HasPolicy) and
 Policy.Matches(Other.Policy) and DatePicker.Matches(Other.DatePicker) and DistinctValues.MatchesPolicy(Other.DistinctValues) and PagedValues.MatchesPolicy(Other.PagedValues) end;
function TRuneIntegratedFilterColumnProfile.MatchesChoices(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
begin Result:=Column.Matches(Other.Column) and DistinctValues.MatchesChoices(Other.DistinctValues) and PagedValues.MatchesChoices(Other.PagedValues) end;
function TRuneIntegratedFilterColumnProfile.Matches(const Other:TRuneIntegratedFilterColumnProfile):Boolean;
begin Result:=MatchesColumns(Other) and MatchesChoices(Other) end;
procedure TRuneIntegratedFilterColumnProfile.ValidateFor(const Col:TRuneHeaderColumn);
begin
 if not Column.Matches(Col.Key) then Bad('B1 profile key');
 if ClearAllowed and not (rhcFilter in Col.Capabilities) then Bad('B1 clear owner denied');
 if HasPolicy then begin Policy.ValidateFor(Col);if (Policy.EmptyPolicy=rifepClear) and not ClearAllowed then Bad('B1 empty clear denied') end
 else if not Policy.Matches(Default(TRuneIntegratedFilterPolicy)) then Bad('B1 absent policy payload');
 DatePicker.ValidateForPolicy(HasPolicy,Policy);ValidateFacetProfile(Self)
end;
procedure TRuneIntegratedFilterProfile.ValidateFor(const State:TRuneHeaderSnapshot);
var I,J,K:Integer;FiniteBytes:Int64;
begin
 State.Validate;
 if not Enabled then begin if Length(Columns)<>0 then Bad('B1 disabled profile payload');Exit end;
 if State.SourceTotal>4096 then Bad('B1 finite source result bound');
 if Length(Columns)>RuneHeaderMaxColumns then Bad('B1 profile bound');
 FiniteBytes:=0;
 for I:=0 to High(Columns) do begin
  K:=State.ColumnIndex(Columns[I].Column);if K<0 then Bad('B1 unknown profile column');
  Columns[I].ValidateFor(State.Columns[K]);
  Inc(FiniteBytes,Columns[I].PagedValues.FiniteAllocatedBytes+Columns[I].PagedValues.FiniteEncodedBytes);
  if FiniteBytes>MaxWire then Bad('finite civil aggregate profile bound');
  if not (Columns[I].HasPolicy or Columns[I].ClearAllowed) then Bad('B1 redundant empty profile');
  for J:=0 to I-1 do if Columns[I].Column.Matches(Columns[J].Column) then Bad('B1 duplicate profile')
 end
end;
function TRuneIntegratedFilterProfile.FiniteAllocatedBytes:Int64;
var I:Integer;
begin
 if Length(Columns)>RuneHeaderMaxColumns then Bad('finite civil profile column bound');
 Result:=0;for I:=0 to High(Columns)do Inc(Result,Columns[I].PagedValues.FiniteAllocatedBytes)
end;
function TRuneIntegratedFilterProfile.Clone:TRuneIntegratedFilterProfile;
var I:Integer;Bytes:Int64;
begin
 Bytes:=FiniteAllocatedBytes;if Bytes+Bytes>MaxWire then Bad('finite civil profile clone bound');
 Result:=Self;Result.Columns:=Copy(Columns);
 for I:=0 to High(Columns)do Result.Columns[I].PagedValues:=Columns[I].PagedValues.Clone
end;
function TRuneIntegratedFilterProfile.ForColumn(const Key:TRuneTableKey):TRuneIntegratedFilterColumnProfile;
var I:Integer;
begin
 Result:=Default(TRuneIntegratedFilterColumnProfile);Result.Column:=Key;
 if Enabled then for I:=0 to High(Columns) do if Columns[I].Column.Matches(Key) then Exit(Columns[I].Clone)
end;
function B1EmptyCriterion(const C:TRuneHeaderCriterion):Boolean;
begin Result:=not C.Column.Valid and (C.OperatorKind=rhoEqual) and (Length(C.Values)=0) and C.Facet.EmptyPayload and C.PagedFacet.EmptyPayload end;
procedure TRuneIntegratedFilterColumnProjection.Validate(const Key:TRuneTableKey;Active:Boolean;const ActualSummary:string);
begin
 if not Profile.Column.Matches(Key) or (Summary<>ActualSummary) then Bad('B1 projection key/summary');
 if Length(Summary)>RuneHeaderMaxText then Bad('B1 summary bound');RuneBindingQuotedBytes(Summary);
 if Profile.HasPolicy then begin Profile.Policy.Validate;if (Profile.Policy.EmptyPolicy=rifepClear) and not Profile.ClearAllowed then Bad('B1 empty clear denied') end
 else if not Profile.Policy.Matches(Default(TRuneIntegratedFilterPolicy)) then Bad('B1 absent policy payload');
 Profile.DatePicker.ValidateForPolicy(Profile.HasPolicy,Profile.Policy);ValidateFacetProfile(Profile);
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
function TRuneIntegratedFilterColumnProjection.PagedFacetAvailable:Boolean;
begin
 Result:=False;
 try ValidateFacetProfile(Profile);if not Profile.PagedValues.Present then Exit;
  Result:=(Kind=rifckAbsent) or ((Kind=rifckExact) and Profile.PagedValues.SupportsReadback(Criterion.PagedFacet))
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
    if Action.Criterion.PagedFacet.Present then begin
     if not P.PagedFacetAvailable or not P.Profile.PagedValues.SupportsApply(Action.Criterion.PagedFacet) or
      ((P.Kind=rifckExact) and not P.Profile.PagedValues.SupportsApply(P.Criterion.PagedFacet)) then Bad('paged facet apply denied');
     if Action.Criterion.PagedFacet.Mode<>rhfmMatchNone then begin
      if P.Kind=rifckAbsent then begin
        if P.Profile.PagedValues.Grouping=rhpgCivilDateYmdFinite then begin if Action.Criterion.PagedFacet.Mode<>rhfmInclude then Bad('finite civil absent mode')end
        else if Action.Criterion.PagedFacet.Mode<>rhfmExclude then Bad('paged absent mode') end
      else if P.Criterion.PagedFacet.Mode=rhfmMatchNone then begin if Action.Criterion.PagedFacet.Mode<>rhfmInclude then Bad('paged none mode') end
      else if Action.Criterion.PagedFacet.Mode<>P.Criterion.PagedFacet.Mode then Bad('paged selection mode inversion')
     end
    end else begin
    if not P.FacetAvailable then Bad('facet apply denied');
    if Action.Criterion.Facet.Mode<>rhfmMatchNone then begin
     if P.Kind=rifckAbsent then begin if Action.Criterion.Facet.Mode<>rhfmExclude then Bad('facet absent mode') end
     else if P.Criterion.Facet.Mode=rhfmMatchNone then begin if Action.Criterion.Facet.Mode<>rhfmInclude then Bad('facet none mode') end
     else if Action.Criterion.Facet.Mode<>P.Criterion.Facet.Mode then Bad('facet selection mode inversion')
    end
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
function FiniteTextBytes(const S:string):Int64;
begin Result:=0;if S<>''then Result:=Int64(Length(S)+1)*SizeOf(Char)end;
function FiniteCatalogueTextBytes(const C:TRuneIntegratedPagedCatalogue):Int64;
begin
 Result:=FiniteTextBytes(C.Scope.Root)+FiniteTextBytes(C.Column.Wire)+FiniteTextBytes(C.GroupingId.Wire)+FiniteTextBytes(C.CatalogFingerprint)
end;
function FiniteWitnessDynamicBytes(const W:TRuneIntegratedPagedWitness):Int64;
var I:Integer;G:TRuneIntegratedPagedGesture;
begin
 if W.Catalogue.Grouping<>rhpgCivilDateYmdFinite then Exit(0);
 if not W.Valid then Bad('finite civil witness allocation shape');
 Result:=Int64(Length(W.Gestures))*SizeOf(TRuneIntegratedPagedGesture)+FiniteCatalogueTextBytes(W.Catalogue);
 for I:=0 to High(W.Gestures)do begin
  G:=W.Gestures[I];
  Inc(Result,FiniteCatalogueTextBytes(G.Publication.Token.Catalogue)+FiniteTextBytes(G.Publication.Token.Query.Search)+
   FiniteTextBytes(G.Publication.Token.Cursor)+FiniteTextBytes(G.Key.Wire))
 end
end;
function FiniteActionDynamicBytes(const A:TRuneHeaderAction):Int64;
begin
 Result:=FiniteTextBytes(A.Column.Wire)+FiniteTextBytes(A.Criterion.Column.Wire)+FiniteTextBytes(A.Criterion.PagedFacet.GroupingId.Wire)+
  Int64(Length(A.Criterion.PagedFacet.Rules))*SizeOf(TRuneHeaderPagedFacetRule)
end;
function RuneIntegratedFiniteReceiptBytes(const Receipt:TRuneIntegratedReceipt):Int64;
begin
 Result:=0;if not Receipt.HasPagedWitness or(Receipt.PagedWitness.Catalogue.Grouping<>rhpgCivilDateYmdFinite)then Exit;
 if not Receipt.Valid then Bad('finite civil receipt allocation shape');
 Result:=SizeOf(TRuneIntegratedReceipt)+FiniteTextBytes(Receipt.Scope.Root)+FiniteActionDynamicBytes(Receipt.Action)+
  FiniteWitnessDynamicBytes(Receipt.PagedWitness)
end;
function RuneIntegratedFiniteCustodyReserve(const Receipt:TRuneIntegratedReceipt;Custodial:Boolean):Int64;
var Owned,Raw,ControllerRetained,OrdinaryPhase,AdmissionPhase,HostAckPhase,CompletionPhase,ActionCopy:Int64;J:string;D:TRuneBindingJson;
begin
 Owned:=RuneIntegratedFiniteReceiptBytes(Receipt);if Owned=0 then Exit(0);
 J:=Receipt.ToJson;Raw:=Length(WireEncode(J));D:=TRuneBindingJson.Create(J);
 try
  // One decoder tree plus independent native callback raw payload can coexist
  // while an exact separately allocated typed clone is being retained.
  ControllerRetained:=Raw+D.OwnedDocumentBytes+FiniteTextBytes(J)
 finally D.Free end;
 // Controller retained receipt. Host retained raw receipt and each distinct decoded
 // receipt are separate allocations; the raw UTF-8 encode/UTF-16 decode during
 // one transport/clone is an existing transient, not one per retained alias.
 // The primary receipt is explicitly accounted by the caller, not repeated here.
 // Generic header Dispatch owns its detached A and a separate argument clone for
 // CanApply/Settle/Apply; this is independent of the receipt's action.
 ActionCopy:=SizeOf(TRuneHeaderAction)+FiniteActionDynamicBytes(Receipt.Action);
 OrdinaryPhase:=ControllerRetained+Owned{outer Pump Tx}+Owned{CurrentB1Receipt R}+Owned{nested CurrentPagedWitness R}+ActionCopy{dispatch A}+ActionCopy{provider argument};
 if not Custodial then Exit(OrdinaryPhase);
 // BeginCustodialPagedReceipt: local Receipt, Tx, R.Transaction; model custody FReceipt;
 // Host Arm's Current and AckLatch.FReceipt. The outer Pump Tx can coexist.
 AdmissionPhase:=ControllerRetained+Owned{local Receipt}+Owned{Tx}+Owned{R.Transaction}+Owned{custody}+Owned{Host Current}+Owned{Host latch}+Owned{outer Tx};
 // Release path: controller receipt, outer/EndReceiptFromRead terminal read, model
 // FReceipt, Host FReceipt, Host Ack local Tx/R.Transaction and prepared FTerminal.
 // FPagedCustodyExpectedAck aliases the incoming terminal and is not another deep clone.
 HostAckPhase:=ControllerRetained+Owned{outer Tx}+Owned{terminal}+Owned{custody}+Owned{Host latch}+Owned{Host Tx}+Owned{Host R.Transaction}+Owned{Host prepared terminal};
 // After Host Ack: actual independently decoded Host Observe, model FAck and
 // ForProvider completion copy coexist with retained model/Host receipt and terminal.
 CompletionPhase:=ControllerRetained+Owned{outer Tx}+Owned{terminal}+Owned{custody}+Owned{Host latch}+Owned{Host terminal}+Owned{Actual}+Owned{model FAck}+Owned{ForProvider};
 Inc(OrdinaryPhase,Owned{model retained receipt}+Owned{host retained receipt});
 Result:=AdmissionPhase;if HostAckPhase>Result then Result:=HostAckPhase;if CompletionPhase>Result then Result:=CompletionPhase;
 if OrdinaryPhase>Result then Result:=OrdinaryPhase
end;
function RuneIntegratedFiniteHeaderBytes(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile):Int64;
begin Result:=Profile.FiniteAllocatedBytes+RuneIntegratedFiniteHeaderRuleBytes(State,Profile)end;
function RuneIntegratedFiniteHeaderRuleBytes(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile):Int64;
var I,J:Integer;
begin
 Result:=0;
 for I:=0 to High(Profile.Columns)do if Profile.Columns[I].PagedValues.Grouping=rhpgCivilDateYmdFinite then
  for J:=0 to High(State.Criteria)do if State.Criteria[J].Column.Matches(Profile.Columns[I].Column)and State.Criteria[J].PagedFacet.Present then begin
   Inc(Result,Int64(Length(State.Criteria[J].PagedFacet.Rules))*SizeOf(TRuneHeaderPagedFacetRule));Break
  end
end;
function FiniteColumnOwnedBytes(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Key:TRuneTableKey):Int64;
var I,J:Integer;
begin
 Result:=0;
 for I:=0 to High(Profile.Columns)do if Profile.Columns[I].Column.Matches(Key)then begin
  if Profile.Columns[I].PagedValues.Grouping=rhpgCivilDateYmdFinite then begin
   Result:=Profile.Columns[I].PagedValues.FiniteAllocatedBytes;
   for J:=0 to High(State.Criteria)do if State.Criteria[J].Column.Matches(Key)and State.Criteria[J].PagedFacet.Present then begin
    Inc(Result,Int64(Length(State.Criteria[J].PagedFacet.Rules))*SizeOf(TRuneHeaderPagedFacetRule));Break
   end
  end;Exit
 end
end;
function RuneIntegratedFiniteReadbackBytes(const State:TRuneIntegratedReadState):Int64;
begin
 Result:=RuneIntegratedFiniteReceiptBytes(State.Transaction.Receipt);
 // ProjectedHeader is the actual canonical typed reader's value, not raw input.
 // The string is owned by State while the typed parser's temporary arrays have exited.
 if (Result>0)or(Pos(',"finite_universe":[',State.ProjectedHeader)>0)then Inc(Result,FiniteTextBytes(State.ProjectedHeader))
end;
function PagedRulesMatch(const A,B:TRuneHeaderPagedFacetRules):Boolean;
var I:Integer;
begin Result:=Length(A)=Length(B);if Result then for I:=0 to High(A)do if not A[I].Selector.Matches(B[I].Selector)or(A[I].Include<>B[I].Include)then Exit(False)end;
procedure ValidateRuneIntegratedPagedActionWitness(const Witness:TRuneIntegratedPagedWitness;const Action:TRuneHeaderAction;
 const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;Chain:TRuneIntegratedPagedChain;AdditionalFiniteOwnedBytes:Int64);
var C:TRuneIntegratedFilterColumnProjection;P:TRuneIntegratedPagedValues;Prior,Working,Next:TRuneHeaderPagedFacetSelection;
 I,J,K,N,M:Integer;Node:TRuneIntegratedPagedNode;G:TRuneIntegratedPagedGesture;Rule:TRuneHeaderPagedFacetRule;
 ProofBytes,FiniteBytes:Int64;SelectLeaf,InBranch,Found:Boolean;
 procedure FiniteReplayBudget(NewCount:Integer);
 var Bytes:Int64;
 begin
  if (NewCount<0)or(NewCount>Integer(P.MaxRules))then Bad('finite civil replay rule count');
  // Distinct live arrays: profile, projected column, acknowledged chain; old,
  // candidate action, working and replacement rule vectors. P aliases C only.
  Bytes:=ProofBytes+FiniteBytes+Int64(Length(C.Criterion.PagedFacet.Rules)+Length(Action.Criterion.PagedFacet.Rules)+Length(Working.Rules)+NewCount)*SizeOf(TRuneHeaderPagedFacetRule);
  if Bytes>4194304 then Bad('finite civil combined replay allocation bound')
 end;
 procedure BuildFiniteAll;
 var L:Integer;
 begin
  Working:=Default(TRuneHeaderPagedFacetSelection);Working.Present:=True;Working.Mode:=rhfmInclude;Working.GroupingId:=P.GroupingId;
  FiniteReplayBudget(Length(P.FiniteUniverse));SetLength(Working.Rules,Length(P.FiniteUniverse));
  for L:=0 to High(P.FiniteUniverse)do begin Working.Rules[L].Selector:=P.FiniteUniverse[L];Working.Rules[L].Include:=True end
 end;
begin
 if (Chain=nil)or not Witness.Valid or not Chain.FHasCatalogue or not Chain.FHasLastAck or
  not Chain.FCatalogue.Matches(Witness.Catalogue)or not Witness.Catalogue.Pair.Header.Matches(State.Stamp)or
  not Witness.Catalogue.Column.Matches(Action.Column)then Bad('paged exact acknowledged catalogue required');
 if (Witness.Catalogue.Grouping=rhpgCivilDateYmdFinite)and
  ((AdditionalFiniteOwnedBytes<0)or(AdditionalFiniteOwnedBytes>4194304)or
   (AdditionalFiniteOwnedBytes+Profile.FiniteAllocatedBytes+Chain.FPolicy.FiniteAllocatedBytes>4194304))then Bad('finite civil retained preflight bound');
 ValidateRuneIntegratedFilterAction(Action,State,Profile);C:=RuneIntegratedProjectFilter(State,Profile,Action.Column);P:=C.Profile.PagedValues;
 if not P.Present or not Witness.Catalogue.MatchesProfile(P)or not Chain.FPolicy.MatchesPolicy(P)or
  not Chain.FPolicy.MatchesChoices(P)or(C.Kind=rifckOpaque)then Bad('paged current projected policy');
 ProofBytes:=Int64(Length(WireEncode(Witness.ToJson)))+Length(WireEncode(RuneIntegratedB1ActionJson(Action)));
 if ProofBytes>4194304 then Bad('paged combined proof bound');
 FiniteBytes:=0;
 if P.Grouping=rhpgCivilDateYmdFinite then begin
  if (AdditionalFiniteOwnedBytes<0)or(AdditionalFiniteOwnedBytes>4194304)then Bad('finite civil caller allocation bound');
  FiniteBytes:=AdditionalFiniteOwnedBytes+RuneIntegratedFiniteHeaderBytes(State,Profile)+P.FiniteAllocatedBytes+Chain.FPolicy.FiniteAllocatedBytes+P.FiniteEncodedBytes+
   SizeOf(TRuneIntegratedPagedWitness)+FiniteWitnessDynamicBytes(Witness)+SizeOf(TRuneHeaderAction)+
   FiniteTextBytes(Action.Column.Wire)+FiniteTextBytes(Action.Criterion.Column.Wire)+FiniteTextBytes(Action.Criterion.PagedFacet.GroupingId.Wire);
  if ProofBytes+FiniteBytes>4194304 then Bad('finite civil proof allocation bound');
  if (Chain.FLastAck.Kind<>rippgtResolved)or((Witness.Intent<>rifiClear)and(Length(P.FiniteUniverse)=0))then Bad('finite civil positive current acknowledgement / nonempty apply')
 end;
 Prior:=Default(TRuneHeaderPagedFacetSelection);
 if C.Kind=rifckExact then begin Prior:=C.Criterion.PagedFacet;if not P.SupportsReadback(Prior)then Bad('paged old exact predicate')end;
 if P.Grouping=rhpgCivilDateYmdFinite then FiniteReplayBudget(0);
 case Witness.Intent of
  rifiClear:begin
   if (Action.Kind<>rhaClearFilter)or not C.Profile.ClearAllowed or not Prior.Present then Bad('paged clear exact prior');Exit
  end;
  rifiMatchNone:begin
   if (Action.Kind<>rhaApplyFilter)or(Action.Criterion.PagedFacet.Mode<>rhfmMatchNone)or not P.AllowMatchNone or
    (Prior.Present and((Prior.Mode=rhfmMatchNone)or not P.SupportsApply(Prior)))then Bad('paged exact match-none');Exit
  end;
  rifiAllCurrent:begin
   if (P.Grouping<>rhpgCivilDateYmdFinite)or(Action.Kind<>rhaApplyFilter)or not P.SupportsApply(Action.Criterion.PagedFacet)or
    (Action.Criterion.PagedFacet.Mode<>rhfmInclude)or(Prior.Present and not P.SupportsApply(Prior))then Bad('finite civil all-current action');
   BuildFiniteAll;
   if (Prior.Present and Prior.Matches(Working))or not Working.Matches(Action.Criterion.PagedFacet)then Bad('finite civil all-current exact universe/no-op');Exit
  end;
  rifiSelection:begin
   if(Action.Kind<>rhaApplyFilter)or not Action.Criterion.PagedFacet.Present or
    not(Action.Criterion.PagedFacet.Mode in [rhfmInclude,rhfmExclude])or not P.SupportsApply(Action.Criterion.PagedFacet)then Bad('paged selection action');
  end;
  else Bad('paged witness intent')
 end;
 Working:=Default(TRuneHeaderPagedFacetSelection);Working.Present:=True;Working.GroupingId:=P.GroupingId;
 if not Prior.Present then begin if P.Grouping=rhpgCivilDateYmdFinite then BuildFiniteAll else Working.Mode:=rhfmExclude end
 else begin
  if not P.SupportsApply(Prior)then Bad('paged historical clear-only');
  if Prior.Mode=rhfmMatchNone then Working.Mode:=rhfmInclude else begin
   if P.Grouping=rhpgCivilDateYmdFinite then FiniteReplayBudget(Length(Prior.Rules));
   Working:=Prior.Clone
  end
 end;
 if ((Working.Mode=rhfmInclude)and not P.AllowInclude)or((Working.Mode=rhfmExclude)and not P.AllowExclude)then Bad('paged mode not authorized');
 for I:=0 to High(Witness.Gestures)do begin
  G:=Witness.Gestures[I];
  if not Chain.TryAcknowledgedMarker(G,Node)or not Node.Enabled or(Node.Selector.Branch and not Node.WholeSubtree)then Bad('paged exact enabled acknowledged marker');
  if P.Grouping=rhpgCivilDateYmdFinite then begin
   Next:=Default(TRuneHeaderPagedFacetSelection);Next.Present:=True;Next.Mode:=rhfmInclude;Next.GroupingId:=P.GroupingId;
   N:=0;Found:=False;
   // Two passes count then fill the exact prospective rule vector; no published draft mutation on denial.
   for M:=0 to 1 do begin
    if M=1 then begin FiniteReplayBudget(N);SetLength(Next.Rules,N);N:=0 end;
    for J:=0 to High(P.FiniteUniverse)do begin
     InBranch:=P.FiniteUniverse[J].Matches(Node.Selector)or(Node.Selector.Branch and P.FiniteUniverse[J].Under(Node.Selector));
     SelectLeaf:=Working.Selected(P.FiniteUniverse[J]);
     if InBranch then begin Found:=True;SelectLeaf:=G.Desired end;
     if SelectLeaf then begin
      if M=1 then begin Next.Rules[N].Selector:=P.FiniteUniverse[J];Next.Rules[N].Include:=True end;Inc(N)
     end
    end
   end;
   if not Found or PagedRulesMatch(Working.Rules,Next.Rules)then Bad('finite civil empty/stale gesture');
   Working:=Next;Continue
  end;
  Next:=Working.Clone;Next.Rules:=nil;
  for J:=0 to High(Working.Rules)do
   if not Working.Rules[J].Selector.Matches(Node.Selector)and
    (not Node.Selector.Branch or not Working.Rules[J].Selector.Under(Node.Selector))then begin N:=Length(Next.Rules);SetLength(Next.Rules,N+1);Next.Rules[N]:=Working.Rules[J]end;
  if G.Desired<>Next.Selected(Node.Selector)then begin
   N:=Length(Next.Rules);SetLength(Next.Rules,N+1);K:=N;
   while(K>0)and(Next.Rules[K-1].Selector.Compare(Node.Selector)>0)do begin Next.Rules[K]:=Next.Rules[K-1];Dec(K)end;
   Rule.Selector:=Node.Selector;Rule.Include:=G.Desired;Next.Rules[K]:=Rule
  end;
  if (Length(Next.Rules)>Integer(P.MaxRules))or PagedRulesMatch(Working.Rules,Next.Rules)then Bad('paged stale/oversize gesture');
  Working:=Next
 end;
 if (Length(Working.Rules)=0)or not P.SupportsApply(Working)or(Prior.Present and Prior.Matches(Working))or
  not Working.Matches(Action.Criterion.PagedFacet)then Bad('paged exact final predicate')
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
function PagedGroupingName(G:TRuneHeaderPagedFacetGrouping):string;
begin case G of rhpgPagedFlat:Result:='paged_flat';rhpgCivilDateYmd:Result:='civil_date_ymd';rhpgCivilDateYmdFinite:Result:='civil_date_ymd_finite';else Bad('paged grouping');Result:='' end end;
function PagedSelectorJson(const S:TRuneHeaderPagedFacetSelector):string;
begin
 S.Validate(rhpgNone);
 case S.Kind of
 rhpsValue:Result:='{"kind":"value","value":'+B1ScalarJson(S.Value)+'}';
 rhpsYear:Result:='{"kind":"year","year":'+U(S.Year)+'}';
 rhpsMonth:Result:='{"kind":"month","year":'+U(S.Year)+',"month":'+U(S.Month)+'}';
 rhpsDay:Result:='{"kind":"day","year":'+U(S.Year)+',"month":'+U(S.Month)+',"day":'+U(S.Day)+'}';
 else Bad('paged selector kind');Result:='' end
end;
function PagedSelectionJson(const F:TRuneHeaderPagedFacetSelection):string;
var J:TRuneJsonBuilder;I:Integer;M:string;
begin
 F.Validate(rhpgNone,RuneHeaderFacetKinds,RuneHeaderMaxFacetRules);
 case F.Mode of rhfmInclude:M:='include';rhfmExclude:M:='exclude';rhfmMatchNone:M:='match_none';else Bad('paged mode');M:='' end;
 J:=TRuneJsonBuilder.Create;try
  J.Append('{"grouping_id":'+Q(F.GroupingId.Wire)+',"mode":'+Q(M)+',"rules":[');
  for I:=0 to High(F.Rules) do begin if I>0 then J.Append(',');J.Append('{"selector":'+PagedSelectorJson(F.Rules[I].Selector)+',"include":'+B(F.Rules[I].Include)+'}') end;
  J.Append(']}');Result:=FacetBound(J.Value,4194304)
 finally J.Free end
end;
function B1CriterionJson(const C:TRuneHeaderCriterion):string;
begin
 B1CriterionShape(C);Result:='{"column":'+Q(C.Column.Wire)+',"operator":'+Q(B1OperatorNames[C.OperatorKind])+',"values":[';
  if Length(C.Values)=1 then Result:=Result+B1ScalarJson(C.Values[0]);Result:=Result+']';
  if C.OperatorKind=rhoFacetSet then begin if C.PagedFacet.Present then Result:=Result+',"paged_selection":'+PagedSelectionJson(C.PagedFacet) else Result:=Result+',"selection":'+FacetSelectionJson(C.Facet) end;Result:=Result+'}'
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
function ReadPagedGrouping(const V:string):TRuneHeaderPagedFacetGrouping;
begin if V='paged_flat' then Exit(rhpgPagedFlat);if V='civil_date_ymd' then Exit(rhpgCivilDateYmd);if V='civil_date_ymd_finite' then Exit(rhpgCivilDateYmdFinite);Bad('paged grouping');Result:=rhpgNone end;
function ReadPagedPeriod(N:TRuneJsonValue;const Name:string;Max:Word):Word;
var V:UInt64;
begin V:=ReadUInt(N,Name);if V>Max then Bad('paged period range');Result:=Word(V) end;
function ReadPagedSelector(N:TRuneJsonValue):TRuneHeaderPagedFacetSelector;
var K:string;Y,M,D:Word;
begin
 Shape(N,jkObject);K:=Text(N,'kind');
 if K='value' then begin Shape(N,jkObject,2);Exit(TRuneHeaderPagedFacetSelector.FromValue(ReadB1Scalar(Field(N,'value')))) end;
 Y:=ReadPagedPeriod(N,'year',9999);
 if K='year' then begin Shape(N,jkObject,2);Exit(TRuneHeaderPagedFacetSelector.FromYear(Y)) end;
 M:=ReadPagedPeriod(N,'month',12);
 if K='month' then begin Shape(N,jkObject,3);Exit(TRuneHeaderPagedFacetSelector.FromMonth(Y,M)) end;
 if K='day' then begin Shape(N,jkObject,4);D:=ReadPagedPeriod(N,'day',31);Exit(TRuneHeaderPagedFacetSelector.FromDay(Y,M,D)) end;
 Bad('paged selector kind');Result:=Default(TRuneHeaderPagedFacetSelector)
end;
function ReadPagedSelection(N:TRuneJsonValue):TRuneHeaderPagedFacetSelection;
var A,R:TRuneJsonValue;I:Integer;M:string;
begin
 Result:=Default(TRuneHeaderPagedFacetSelection);Shape(N,jkObject,3);Result.Present:=True;M:=Text(N,'mode');
 if M='include' then Result.Mode:=rhfmInclude else if M='exclude' then Result.Mode:=rhfmExclude
 else if M='match_none' then Result.Mode:=rhfmMatchNone else Bad('paged mode');
 Result.GroupingId:=Key(N,'grouping_id');A:=Field(N,'rules');Shape(A,jkArray);
 if A.Count>RuneHeaderMaxFacetRules then Bad('paged rule bound');SetLength(Result.Rules,A.Count);
 for I:=0 to A.Count-1 do begin R:=A.Child(I);Shape(R,jkObject,2);Result.Rules[I].Selector:=ReadPagedSelector(Field(R,'selector'));Result.Rules[I].Include:=Flag(R,'include') end;
 Result.Validate(rhpgNone,RuneHeaderFacetKinds,RuneHeaderMaxFacetRules)
end;
function ReadB1Criterion(N:TRuneJsonValue):TRuneHeaderCriterion;
var A:TRuneJsonValue;
begin
 Result:=Default(TRuneHeaderCriterion);Shape(N,jkObject);Result.Column:=Key(N,'column');
  Result.OperatorKind:=B1Operator(Text(N,'operator'));A:=Field(N,'values');Shape(A,jkArray);
  if Result.OperatorKind=rhoFacetSet then begin
   Shape(N,jkObject,4);if A.Count<>0 then Bad('facet values arity');
   if N.Field('paged_selection')<>nil then Result.PagedFacet:=ReadPagedSelection(Field(N,'paged_selection'))
   else Result.Facet:=ReadFacetSelection(Field(N,'selection'))
  end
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
function PagedValuesJson(const V:TRuneIntegratedPagedValues):string;
var K:TRuneHeaderScalarKind;First:Boolean;I:Integer;
begin
 V.Validate;if not V.Present then Bad('absent paged serialization');
 Result:='{"grouping":'+Q(PagedGroupingName(V.Grouping))+',"grouping_id":'+Q(V.GroupingId.Wire)+',"catalog_revision":'+U(V.CatalogRevision)+
  ',"catalog_fingerprint":'+Q(V.CatalogFingerprint)+',"allow_include":'+B(V.AllowInclude)+',"allow_exclude":'+B(V.AllowExclude)+
  ',"allow_match_none":'+B(V.AllowMatchNone)+',"max_rules":'+U(V.MaxRules)+',"value_kinds":[';
 First:=True;for K:=Low(K) to High(K) do if K in V.ValueKinds then begin if not First then Result:=Result+',';First:=False;Result:=Result+Q(B1KindNames[K]) end;
 Result:=Result+']';
 if V.HasFiniteUniverse then begin
  Result:=Result+',"finite_universe":[';
  for I:=0 to High(V.FiniteUniverse)do begin if I>0 then Result:=Result+',';Result:=Result+PagedSelectorJson(V.FiniteUniverse[I])end;
  Result:=Result+']'
 end;
 Result:=Result+'}'
end;
function B1ColumnJson(const Col:TRuneIntegratedFilterColumnProjection;const Key:TRuneTableKey;Active:Boolean;const Summary:string):string;
begin
 Col.Validate(Key,Active,Summary);Result:='{"clear_allowed":'+B(Col.Profile.ClearAllowed)+',"committed":{"kind":'+Q(B1CommittedNames[Col.Kind]);
 if Col.Kind=rifckExact then Result:=Result+',"criterion":'+B1CriterionJson(Col.Criterion);
 Result:=Result+'}';if Col.Profile.HasPolicy then Result:=Result+',"policy":'+B1PolicyJson(Col.Profile.Policy);
 if Col.Profile.DatePicker.Present then Result:=Result+',"date_picker":'+DatePickerJson(Col.Profile.DatePicker);
  if Col.Profile.DistinctValues.Present then Result:=Result+',"distinct_values":'+DistinctValuesJson(Col.Profile.DistinctValues);
  if Col.Profile.PagedValues.Present then Result:=Result+',"paged_values":'+PagedValuesJson(Col.Profile.PagedValues);Result:=Result+'}'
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
function ReadPagedValues(N:TRuneJsonValue;RemainingFiniteBytes:Int64):TRuneIntegratedPagedValues;
var M:UInt64;A,V:TRuneJsonValue;K:TRuneHeaderScalarKind;I,J:Integer;
 S,Previous:TRuneHeaderPagedFacetSelector;Bytes:Int64;
begin
 Result:=Default(TRuneIntegratedPagedValues);Shape(N,jkObject);Result.Present:=True;
 Result.Grouping:=ReadPagedGrouping(Text(N,'grouping'));
 if Result.Grouping=rhpgCivilDateYmdFinite then Shape(N,jkObject,10)else Shape(N,jkObject,9);
 Result.GroupingId:=Key(N,'grouping_id');Result.CatalogRevision:=ReadUInt(N,'catalog_revision');
 Result.CatalogFingerprint:=Text(N,'catalog_fingerprint');Result.AllowInclude:=Flag(N,'allow_include');Result.AllowExclude:=Flag(N,'allow_exclude');Result.AllowMatchNone:=Flag(N,'allow_match_none');
 M:=ReadUInt(N,'max_rules');if M>RuneHeaderMaxFacetRules then Bad('paged max rules');Result.MaxRules:=Cardinal(M);
 A:=Field(N,'value_kinds');Shape(A,jkArray);if A.Count>7 then Bad('paged value kind count');J:=-1;
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkString);K:=B1Kind(V.Text);if Ord(K)<=J then Bad('paged value kind order');J:=Ord(K);Include(Result.ValueKinds,K) end;
 if Result.Grouping=rhpgCivilDateYmdFinite then begin
  A:=Field(N,'finite_universe');Shape(A,jkArray);Result.HasFiniteUniverse:=True;
  if (A.Count>RuneHeaderMaxFiniteFacetLeaves)or(A.Count>Integer(Result.MaxRules))then Bad('finite civil universe array bound');
  // The JSON reader already owns the bounded input tree. Prove actual typed array and canonical
  // encoding cost before allocating the detached finite array, using one local typed selector.
  Bytes:=Int64(A.Count)*SizeOf(TRuneHeaderPagedFacetSelector)+2;Previous:=Default(TRuneHeaderPagedFacetSelector);
  if Bytes>RemainingFiniteBytes then Bad('finite civil decoded allocation bound');
  for I:=0 to A.Count-1 do begin
   S:=ReadPagedSelector(A.Child(I));S.Validate(Result.Grouping);
   if S.Branch or not(S.ValueKind in Result.ValueKinds)or((I>0)and(Previous.Compare(S)>=0))then Bad('finite civil decoded canonical universe');
   if I>0 then Inc(Bytes);Inc(Bytes,Length(WireEncode(PagedSelectorJson(S))));
   if Bytes>RemainingFiniteBytes then Bad('finite civil decoded aggregate bound');Previous:=S
  end;
  SetLength(Result.FiniteUniverse,A.Count);
  for I:=0 to A.Count-1 do Result.FiniteUniverse[I]:=ReadPagedSelector(A.Child(I))
 end else if N.Field('finite_universe')<>nil then Bad('unexpected finite universe field');
 Result.Validate
end;
function TRuneIntegratedPagedCatalogue.Valid:Boolean;
begin
 Result:=Scope.Valid and Pair.Valid and (Pair.Body.SourceEpoch=Scope.OwnerIncarnation) and Column.Valid and GroupingId.Valid and
  (Grouping in [rhpgPagedFlat,rhpgCivilDateYmd,rhpgCivilDateYmdFinite]) and (ChoicesRevision<>0) and (ChoicesRevision=Pair.Header.Choices) and
  (CatalogRevision<>0) and (Session<>0) and FacetFingerprintValid(CatalogFingerprint)
end;
function TRuneIntegratedPagedCatalogue.Matches(const Other:TRuneIntegratedPagedCatalogue):Boolean;
begin Result:=Scope.Matches(Other.Scope) and Pair.Matches(Other.Pair) and Column.Matches(Other.Column) and GroupingId.Matches(Other.GroupingId) and
 (Grouping=Other.Grouping) and (ChoicesRevision=Other.ChoicesRevision) and (CatalogRevision=Other.CatalogRevision) and
 (CatalogFingerprint=Other.CatalogFingerprint) and (Session=Other.Session) end;
function TRuneIntegratedPagedCatalogue.MatchesProfile(const Policy:TRuneIntegratedPagedValues):Boolean;
begin
 Policy.Validate;Result:=Valid and Policy.Present and GroupingId.Matches(Policy.GroupingId) and
 (Grouping=Policy.Grouping) and (CatalogRevision=Policy.CatalogRevision) and (CatalogFingerprint=Policy.CatalogFingerprint)
end;
function TRuneIntegratedPagedCatalogue.ToJson:string;
begin
 if not Valid then Bad('paged catalogue');
 Result:=FacetBound('{"scope":'+Scope.ToJson+',"pair":'+Pair.ToJson+',"column":'+Q(Column.Wire)+',"grouping_id":'+Q(GroupingId.Wire)+
  ',"grouping":'+Q(PagedGroupingName(Grouping))+',"choices_revision":'+U(ChoicesRevision)+',"catalog_revision":'+U(CatalogRevision)+
  ',"catalog_fingerprint":'+Q(CatalogFingerprint)+',"session":'+U(Session)+'}',65536)
end;
procedure CheckPagedText(const S:string;MaxUnits,MaxBytes,MaxScalars:Integer);
var I,N:Integer;C:Word;
begin
 if (Length(S)>MaxUnits) or (Pos(#0,S)>0) or (Length(WireEncode(S))>MaxBytes) then Bad('paged text bound/NUL');
 I:=1;N:=0;
 while I<=Length(S) do begin
  C:=Ord(S[I]);Inc(I);
  if (C>=$D800) and (C<=$DBFF) then begin
   if (I>Length(S)) or (Ord(S[I])<$DC00) or (Ord(S[I])>$DFFF) then Bad('paged unpaired surrogate');Inc(I)
  end else if (C>=$DC00) and (C<=$DFFF) then Bad('paged unpaired surrogate');
  Inc(N);if N>MaxScalars then Bad('paged Unicode scalar bound')
 end
end;
procedure CheckPagedCursor(Present:Boolean;const Cursor:string);
begin
 if Present then begin if Cursor='' then Bad('empty paged cursor');CheckPagedText(Cursor,512,512,512) end
 else if Cursor<>'' then Bad('absent paged cursor payload')
end;
procedure TRuneIntegratedPagedQuery.Validate(Grouping:TRuneHeaderPagedFacetGrouping);
begin
 CheckPagedText(Search,512,1024,256);
 if HasParent then begin Parent.Validate(Grouping);if not Parent.Branch then Bad('paged parent must be branch') end
 else if not Parent.Matches(Default(TRuneHeaderPagedFacetSelector)) then Bad('absent paged parent payload')
end;
function TRuneIntegratedPagedQuery.Matches(const Other:TRuneIntegratedPagedQuery):Boolean;
begin Result:=(HasParent=Other.HasParent) and Parent.Matches(Other.Parent) and (Search=Other.Search) end;
function TRuneIntegratedPagedQuery.ToJson(Grouping:TRuneHeaderPagedFacetGrouping):string;
var P:string;
begin Validate(Grouping);if HasParent then P:=PagedSelectorJson(Parent) else P:='null';Result:='{"parent":'+P+',"search":'+Q(Search)+'}' end;
function TRuneIntegratedPagedToken.Valid:Boolean;
begin
 Result:=False;try
  if not Catalogue.Valid or (Nonce=0) or (Limit<>128) then Exit;
  Query.Validate(Catalogue.Grouping);CheckPagedCursor(HasCursor,Cursor);Result:=True
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedPagedToken.Matches(const Other:TRuneIntegratedPagedToken):Boolean;
begin Result:=Catalogue.Matches(Other.Catalogue) and (Nonce=Other.Nonce) and Query.Matches(Other.Query) and
 (HasCursor=Other.HasCursor) and (Cursor=Other.Cursor) and (Limit=Other.Limit) end;
function TRuneIntegratedPagedToken.ToJson:string;
var C:string;
begin
 if not Valid then Bad('paged token');if HasCursor then C:=Q(Cursor) else C:='null';
 Result:=FacetBound('{"catalogue":'+Catalogue.ToJson+',"nonce":'+U(Nonce)+',"query":'+Query.ToJson(Catalogue.Grouping)+',"cursor":'+C+',"limit":'+U(Limit)+'}',65536)
end;
procedure TRuneIntegratedPagedNode.ValidateFor(const Token:TRuneIntegratedPagedToken;AllowedKinds:TRuneHeaderScalarKinds);
var P:TRuneHeaderPagedFacetSelector;
begin
 if not Token.Valid or not Key.Valid then Bad('paged node identity');
 Selector.Validate(Token.Catalogue.Grouping);P:=Selector.Parent;
 if not (Selector.ValueKind in AllowedKinds) or (Token.Query.HasParent<>(P.Kind<>rhpsNone)) or
  not P.Matches(Token.Query.Parent) then Bad('paged node grouping/parent/policy');
 if WholeSubtree and (not Enabled or not Selector.Branch) then Bad('paged subtree permission');
 if (Token.Catalogue.Grouping=rhpgCivilDateYmdFinite)and not Selector.Branch and not Enabled then Bad('finite civil leaf disabled');
 if not HasRowCount and (RowCount<>0) then Bad('absent paged row count payload');
 CheckPagedText(Caption,512,2048,512)
end;
function TRuneIntegratedPagedNode.Matches(const Other:TRuneIntegratedPagedNode):Boolean;
begin Result:=Key.Matches(Other.Key) and Selector.Matches(Other.Selector) and (Caption=Other.Caption) and
 (Enabled=Other.Enabled) and (WholeSubtree=Other.WholeSubtree) and (HasRowCount=Other.HasRowCount) and (RowCount=Other.RowCount) end;
function TRuneIntegratedPagedNode.ToJson(const Token:TRuneIntegratedPagedToken;AllowedKinds:TRuneHeaderScalarKinds):string;
var C:string;
begin
 ValidateFor(Token,AllowedKinds);if HasRowCount then C:=U(RowCount) else C:='null';
 Result:='{"key":'+Q(Key.Wire)+',"selector":'+PagedSelectorJson(Selector)+',"caption":'+Q(Caption)+
  ',"enabled":'+B(Enabled)+',"whole_subtree":'+B(WholeSubtree)+',"row_count":'+C+'}'
end;
function TRuneIntegratedPagedPage.Clone:TRuneIntegratedPagedPage;
begin Result:=Self;Result.Nodes:=Copy(Nodes) end;
function TRuneIntegratedPagedPage.Matches(const Other:TRuneIntegratedPagedPage):Boolean;
var I:Integer;
begin
 Result:=(HasTotal=Other.HasTotal) and (Total=Other.Total) and (HasNext=Other.HasNext) and (NextCursor=Other.NextCursor) and
  (Complete=Other.Complete) and (Length(Nodes)=Length(Other.Nodes));
 if Result then for I:=0 to High(Nodes) do if not Nodes[I].Matches(Other.Nodes[I]) then Exit(False)
end;
procedure TRuneIntegratedPagedPage.ValidateFor(const Token:TRuneIntegratedPagedToken;AllowedKinds:TRuneHeaderScalarKinds);
var I,J:Integer;Bytes:Int64;
begin
 if not Token.Valid or (Length(Nodes)>Token.Limit) or (Complete=HasNext) or (not HasTotal and (Total<>0)) then Bad('paged page shape');
 CheckPagedCursor(HasNext,NextCursor);
 if HasNext and ((Length(Nodes)=0) or (Token.HasCursor and (NextCursor=Token.Cursor))) then Bad('paged cursor no progress');
 if HasTotal and (UInt64(Length(Nodes))>Total) then Bad('paged total below page');
 if not Token.HasCursor then ValidateContinuation(Token,0,False,0);
 Bytes:=128;for I:=0 to High(Nodes) do begin
  Nodes[I].ValidateFor(Token,AllowedKinds);
  for J:=0 to I-1 do if Nodes[I].Key.Matches(Nodes[J].Key) or Nodes[I].Selector.Matches(Nodes[J].Selector) then Bad('paged duplicate node/selector');
  Inc(Bytes,Length(WireEncode(Nodes[I].ToJson(Token,AllowedKinds)))+1);
  if Bytes>4194304 then Bad('paged page encoded bound')
 end
end;
procedure TRuneIntegratedPagedPage.ValidateContinuation(const Token:TRuneIntegratedPagedToken;PriorLoaded:UInt64;PriorHasTotal:Boolean;PriorTotal:UInt64);
var N:UInt64;
begin
 if not Token.Valid or (Length(Nodes)>Token.Limit) or (not Token.HasCursor and ((PriorLoaded<>0) or PriorHasTotal or (PriorTotal<>0))) or
  (Token.HasCursor and ((PriorLoaded=0) or (PriorHasTotal<>HasTotal) or (PriorHasTotal and (PriorTotal<>Total)) or (not PriorHasTotal and (PriorTotal<>0)))) then Bad('paged chain count identity');
 if UInt64(Length(Nodes))>High(UInt64)-PriorLoaded then Bad('paged loaded overflow');N:=PriorLoaded+UInt64(Length(Nodes));
 if (N>4096) or (HasTotal and ((N>Total) or (Complete<>(N=Total)))) then Bad('paged chain count/completion')
end;
function TRuneIntegratedPagedPage.ToJson(const Token:TRuneIntegratedPagedToken;AllowedKinds:TRuneHeaderScalarKinds):string;
var J:TRuneJsonBuilder;I:Integer;T,C:string;
begin
 ValidateFor(Token,AllowedKinds);if HasTotal then T:=U(Total) else T:='null';if HasNext then C:=Q(NextCursor) else C:='null';
 J:=TRuneJsonBuilder.Create;try
  J.Append('{"nodes":[');for I:=0 to High(Nodes) do begin if I>0 then J.Append(',');J.Append(Nodes[I].ToJson(Token,AllowedKinds)) end;
  J.Append('],"total":'+T+',"next_cursor":'+C+',"complete":'+B(Complete)+'}');Result:=FacetBound(J.Value,4194304)
 finally J.Free end
end;
function TRuneIntegratedPagedPublication.Valid:Boolean;
begin Result:=Token.Valid and (Serial<>0) end;
function TRuneIntegratedPagedPublication.Matches(const Other:TRuneIntegratedPagedPublication):Boolean;
begin Result:=(Serial=Other.Serial) and Token.Matches(Other.Token) end;
function TRuneIntegratedPagedPublication.ToJson:string;
begin if not Valid then Bad('paged publication');Result:=FacetBound('{"token":'+Token.ToJson+',"serial":'+U(Serial)+'}',65536) end;
function TRuneIntegratedPagedTerminal.Valid:Boolean;
begin
 Result:=Token.Valid and (Kind in [rippgtResolved,rippgtRejected,rippgtCancelled]) and
  (HasPublication=(Kind=rippgtResolved));
 if Result then if HasPublication then Result:=Publication.Valid and Publication.Token.Matches(Token)
 else Result:=(Publication.Serial=0) and Publication.Token.Matches(Default(TRuneIntegratedPagedToken))
end;
function TRuneIntegratedPagedTerminal.Matches(const Other:TRuneIntegratedPagedTerminal):Boolean;
begin Result:=Token.Matches(Other.Token) and (Kind=Other.Kind) and (HasPublication=Other.HasPublication) and Publication.Matches(Other.Publication) end;
function TRuneIntegratedPagedTerminal.ToJson:string;
var K,P:string;
begin
 if not Valid then Bad('paged terminal');
 case Kind of rippgtResolved:K:='resolved';rippgtRejected:K:='rejected';rippgtCancelled:K:='cancelled';else Bad('paged terminal kind');K:='' end;
 if HasPublication then P:=Publication.ToJson else P:='null';Result:=FacetBound('{"token":'+Token.ToJson+',"kind":'+Q(K)+',"publication":'+P+'}',65536)
end;
function TRuneIntegratedPagedState.MatchesPending(const Token:TRuneIntegratedPagedToken):Boolean;
begin Result:=Valid and (PendingPhase<>rippgNone) and Pending.Matches(Token) end;
function TRuneIntegratedPagedState.Acknowledged(const Value:TRuneIntegratedPagedTerminal):Boolean;
begin Result:=Valid and Value.Valid and HasLastAck and LastAck.Matches(Value) end;
function TRuneIntegratedPagedState.Valid:Boolean;
var CurrentNonce:UInt64;
begin
 Result:=False;if not Scope.Valid then Exit;
 if not HasCatalogue then begin
  Result:=not Retired and Catalogue.Matches(Default(TRuneIntegratedPagedCatalogue)) and (PendingPhase=rippgNone) and
   Pending.Matches(Default(TRuneIntegratedPagedToken)) and (PublicationPhase=rippgpNone) and
   Publication.Matches(Default(TRuneIntegratedPagedPublication)) and not HasTerminal and Terminal.Matches(Default(TRuneIntegratedPagedTerminal)) and
   not HasLastAck and LastAck.Matches(Default(TRuneIntegratedPagedTerminal));Exit
 end;
 if not Catalogue.Valid or not Scope.Matches(Catalogue.Scope) then Exit;
 CurrentNonce:=0;
 if PendingPhase<>rippgNone then begin
  if not (PendingPhase in [rippgIssued,rippgBegun,rippgRetiring]) or (Retired<>(PendingPhase=rippgRetiring)) or
   not Pending.Valid or not Pending.Catalogue.Matches(Catalogue) or (PublicationPhase<>rippgpNone) or HasTerminal then Exit;
  CurrentNonce:=Pending.Nonce
 end else if not Pending.Matches(Default(TRuneIntegratedPagedToken)) then Exit;
 if PublicationPhase<>rippgpNone then begin
  if Retired or not Publication.Valid or not Publication.Token.Catalogue.Matches(Catalogue) or
   not (PublicationPhase in [rippgpPendingAdoption,rippgpAdopted]) or (HasTerminal<>(PublicationPhase=rippgpAdopted)) then Exit;
  CurrentNonce:=Publication.Token.Nonce
 end else if not Publication.Matches(Default(TRuneIntegratedPagedPublication)) then Exit;
 if HasTerminal then begin
  if not Terminal.Valid or not Terminal.Token.Catalogue.Matches(Catalogue) then Exit;
  if Terminal.Kind=rippgtResolved then begin
   if Retired or (PublicationPhase<>rippgpAdopted) or not Terminal.Publication.Matches(Publication) then Exit
  end else if PublicationPhase<>rippgpNone then Exit;
  CurrentNonce:=Terminal.Token.Nonce
 end else if not Terminal.Matches(Default(TRuneIntegratedPagedTerminal)) then Exit;
 if HasLastAck then begin
  if not LastAck.Valid or not LastAck.Token.Catalogue.Matches(Catalogue) or ((CurrentNonce<>0) and (LastAck.Token.Nonce>=CurrentNonce)) then Exit
 end else if not LastAck.Matches(Default(TRuneIntegratedPagedTerminal)) then Exit;
 Result:=True
end;
function TRuneIntegratedPagedGesture.ValidFor(const Catalogue:TRuneIntegratedPagedCatalogue):Boolean;
begin
 Result:=False;try
  if not Publication.Valid or not Publication.Token.Catalogue.Matches(Catalogue) or not Key.Valid or (Revision=0) then Exit;
  Selector.Validate(Catalogue.Grouping);
  Result:=Selector.Parent.Matches(Publication.Token.Query.Parent)
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedPagedGesture.ToJson:string;
begin
 if not ValidFor(Publication.Token.Catalogue) then Bad('paged gesture');
 Result:='{"publication":'+Publication.ToJson+',"key":'+Q(Key.Wire)+',"selector":'+PagedSelectorJson(Selector)+',"desired":'+B(Desired)+',"revision":'+U(Revision)+'}'
end;
function TRuneIntegratedPagedWitness.EmptyPayload:Boolean;
begin Result:=Catalogue.Matches(Default(TRuneIntegratedPagedCatalogue))and(DraftRevision=0)and(Intent=rifiNone)and(Length(Gestures)=0)end;
function TRuneIntegratedPagedWitness.Valid:Boolean;
var I:Integer;
begin
 Result:=False;if not Catalogue.Valid or not (Intent in [rifiSelection,rifiMatchNone,rifiClear,rifiAllCurrent]) or (DraftRevision>512)or(Length(Gestures)>512) then Exit;
  if (Intent=rifiAllCurrent)and(Catalogue.Grouping<>rhpgCivilDateYmdFinite)then Exit;
 if Intent=rifiSelection then begin
  if (Length(Gestures)=0) or (DraftRevision<>UInt64(Length(Gestures))) then Exit;
  for I:=0 to High(Gestures) do if (Gestures[I].Revision<>UInt64(I)+1) or not Gestures[I].ValidFor(Catalogue) then Exit
 end else if Length(Gestures)<>0 then Exit;
 Result:=True
end;
function TRuneIntegratedPagedWitness.Matches(const Other:TRuneIntegratedPagedWitness):Boolean;
var I:Integer;
begin
 Result:=Valid and Other.Valid and Catalogue.Matches(Other.Catalogue) and (DraftRevision=Other.DraftRevision) and
  (Intent=Other.Intent) and (Length(Gestures)=Length(Other.Gestures));
 if Result then for I:=0 to High(Gestures) do
  if not Gestures[I].Publication.Matches(Other.Gestures[I].Publication) or not Gestures[I].Key.Matches(Other.Gestures[I].Key) or
   not Gestures[I].Selector.Matches(Other.Gestures[I].Selector) or (Gestures[I].Desired<>Other.Gestures[I].Desired) or
   (Gestures[I].Revision<>Other.Gestures[I].Revision) then Exit(False)
end;
function TRuneIntegratedPagedWitness.ToJson:string;
var J:TRuneJsonBuilder;I:Integer;K:string;
begin
 if not Valid then Bad('paged witness');case Intent of rifiSelection:K:='selection';rifiMatchNone:K:='match_none';rifiClear:K:='clear';rifiAllCurrent:K:='all_current';else Bad('paged witness intent');K:='' end;
 J:=TRuneJsonBuilder.Create;try
  J.Append('{"catalogue":'+Catalogue.ToJson+',"draft_revision":'+U(DraftRevision)+',"intent":'+Q(K)+',"gestures":[');
  for I:=0 to High(Gestures) do begin if I>0 then J.Append(',');J.Append(Gestures[I].ToJson) end;
  J.Append(']}');Result:=FacetBound(J.Value,4194304)
 finally J.Free end
end;
function TRuneIntegratedPagedReadLease.Capture(const Value:TRuneIntegratedPagedToken):Boolean;
begin Result:=not FHasToken and Value.Valid;if Result then begin Self:=Default(TRuneIntegratedPagedReadLease);FHasToken:=True;FToken:=Value end end;
function TRuneIntegratedPagedReadLease.BeforeBegin(const State:TRuneIntegratedPagedState):Boolean;
begin
 Result:=FHasToken and not FBeginAttempted and not State.Retired and (State.PendingPhase=rippgIssued) and State.MatchesPending(FToken);
 if Result then FBeginAttempted:=True
end;
function TRuneIntegratedPagedReadLease.CanRead(const State:TRuneIntegratedPagedState):Boolean;
begin
 Result:=FHasToken and FBeginAttempted and not FReadAttempted and not FInFlight and not State.Retired and
  (State.PendingPhase=rippgBegun) and State.MatchesPending(FToken)
end;
function TRuneIntegratedPagedReadLease.BeforeRead(const State:TRuneIntegratedPagedState):Boolean;
begin
 // Caller separately reattests actual owner pair/header/body/profile and native state on a posted turn.
 Result:=CanRead(State);if Result then begin FReadAttempted:=True;FInFlight:=True end
end;
procedure TRuneIntegratedPagedReadLease.AfterRead;
begin if not FInFlight or not FReadAttempted then Bad('paged provider lifetime');FInFlight:=False;FReturned:=True end;
function TRuneIntegratedPagedReadLease.BeforeResolve(const State:TRuneIntegratedPagedState):Boolean;
begin
 Result:=FHasToken and FReturned and not FInFlight and not FResolveAttempted and not State.Retired and
  (State.PendingPhase=rippgBegun) and State.MatchesPending(FToken);
 if Result then FResolveAttempted:=True
end;
function TRuneIntegratedPagedReadLease.LearnPublication(const State:TRuneIntegratedPagedState):Boolean;
begin
 Result:=FHasToken and FResolveAttempted and FReturned and not FInFlight and State.Valid and not State.Retired and
  (State.PublicationPhase=rippgpPendingAdoption) and State.Publication.Token.Matches(FToken);
 if Result then begin if FPublication.Valid then Exit(FPublication.Matches(State.Publication));FPublication:=State.Publication end
end;
function TRuneIntegratedPagedReadLease.BeforeAdopt(const State:TRuneIntegratedPagedState):Boolean;
begin
 // Caller independently reads exact published page and compares detached data before this call.
 Result:=FHasToken and FReturned and not FInFlight and not FAdoptAttempted and FPublication.Valid and
  State.Valid and not State.Retired and (State.PublicationPhase=rippgpPendingAdoption) and State.Publication.Matches(FPublication);
 if Result then FAdoptAttempted:=True
end;
function TRuneIntegratedPagedReadLease.CanAcceptTerminal(const Terminal:TRuneIntegratedPagedTerminal):Boolean;
begin
 Result:=FHasToken and not FInFlight and (not FReadAttempted or FReturned) and Terminal.Valid and Terminal.Token.Matches(FToken);
 if Result and (Terminal.Kind=rippgtResolved) then Result:=FReturned and FResolveAttempted and FAdoptAttempted and FPublication.Valid and Terminal.Publication.Matches(FPublication)
end;
function TRuneIntegratedPagedReadLease.EndAfterAck(const State:TRuneIntegratedPagedState;const Terminal:TRuneIntegratedPagedTerminal):Boolean;
begin
 Result:=CanAcceptTerminal(Terminal) and State.Acknowledged(Terminal);
 if Result then Self:=Default(TRuneIntegratedPagedReadLease)
end;
function TRuneIntegratedPagedChain.SeenIndex(const Node:TRuneIntegratedPagedNode):Integer;
var I:Integer;
begin for I:=0 to High(FSeen) do if FSeen[I].Key.Matches(Node.Key) or FSeen[I].Selector.Matches(Node.Selector) then Exit(I);Result:=-1 end;
procedure TRuneIntegratedPagedChain.ValidateRequest(const Token:TRuneIntegratedPagedToken;const Policy:TRuneIntegratedPagedValues;AdditionalFiniteOwnedBytes:Int64);
var I:Integer;Known:Boolean;
begin
 if not Token.Valid or not Token.Catalogue.MatchesProfile(Policy) then Bad('paged chain catalogue');
 if Policy.Grouping=rhpgCivilDateYmdFinite then begin
  if (AdditionalFiniteOwnedBytes<0)or(AdditionalFiniteOwnedBytes>4194304)then Bad('finite civil caller page allocation bound');
  // Reserve a prospective detached policy at the ACK boundary and the possible derived child slice.
  if AdditionalFiniteOwnedBytes+FPolicy.FiniteAllocatedBytes+Policy.FiniteAllocatedBytes+Policy.FiniteEncodedBytes+
   Policy.FiniteAllocatedBytes+Int64(Length(Policy.FiniteUniverse))*SizeOf(TRuneHeaderPagedFacetSelector)>4194304 then Bad('finite civil read allocation bound')
 end;
 if FHasCatalogue then begin
  if not FCatalogue.Matches(Token.Catalogue) or not FPolicy.MatchesPolicy(Policy) or not FPolicy.MatchesChoices(Policy) then Bad('paged chain session/policy changed');
  if FHasLastAck and (Token.Nonce<=FLastAck.Token.Nonce) then Bad('paged stale token');
 end else if Token.HasCursor or Token.Query.HasParent then Bad('paged initial root request');
 if Token.HasCursor then begin
  if not FStarted or FComplete or not FHasNext or (Token.Cursor<>FNext) or not FQuery.Matches(Token.Query) then Bad('paged cursor continuation mismatch')
 end else if Token.Query.HasParent then begin
  Known:=False;for I:=0 to High(FSeen) do if FSeen[I].Selector.Matches(Token.Query.Parent) then begin Known:=True;Break end;
  if not Known then Bad('paged parent was not ACKed')
 end
end;
function PagedNodeCost(const Node:TRuneIntegratedPagedNode):Int64;
var SelectorBytes:Int64;
begin
 if Node.Selector.Kind=rhpsValue then SelectorBytes:=Length(WireEncode(PagedSelectorJson(Node.Selector)))+64 else SelectorBytes:=64;
 Result:=Length(WireEncode(Q(Node.Key.Wire)))+Length(WireEncode(Q(Node.Caption)))+SelectorBytes+192
end;
function PagedObservationCost(const Token:TRuneIntegratedPagedToken;const Page:TRuneIntegratedPagedPage):Int64;
var I:Integer;Units:Int64;
begin
 Result:=0;if Length(Page.Nodes)=0 then Exit;
 Units:=Length(Token.Catalogue.Scope.Root)+Length(Token.Catalogue.Column.Wire)+Length(Token.Catalogue.GroupingId.Wire)+
  Length(Token.Catalogue.CatalogFingerprint)+Length(Token.Query.Search);
 if Token.HasCursor then Inc(Units,Length(Token.Cursor));if Token.Query.HasParent then Inc(Units,Token.Query.Parent.TextUnits);
 Result:=2048+6*Units; // one token per nonempty acknowledged publication
 for I:=0 to High(Page.Nodes)do begin
  Units:=Length(Page.Nodes[I].Key.Wire)+Length(Page.Nodes[I].Caption)+Page.Nodes[I].Selector.TextUnits;
  Inc(Result,512+6*Units)
 end
end;
procedure TRuneIntegratedPagedChain.ValidatePage(const Token:TRuneIntegratedPagedToken;const Page:TRuneIntegratedPagedPage;const Policy:TRuneIntegratedPagedValues;AdditionalFiniteOwnedBytes:Int64);
var I,J,N,NewCount,Offset:Integer;Bytes:Int64;Expected:TRuneHeaderPagedFacetSelectors;Found:Boolean;
begin
 ValidateRequest(Token,Policy,AdditionalFiniteOwnedBytes);Page.ValidateFor(Token,Policy.ValueKinds);
 if Policy.Grouping=rhpgCivilDateYmdFinite then begin
  // The captured policy, supplied current policy and bounded derived slice can coexist.
  if AdditionalFiniteOwnedBytes+FPolicy.FiniteAllocatedBytes+Policy.FiniteAllocatedBytes+Policy.FiniteEncodedBytes+Int64(Length(Policy.FiniteUniverse))*SizeOf(TRuneHeaderPagedFacetSelector)>4194304 then Bad('finite civil page allocation bound');
  Expected:=Policy.FiniteChildren(Token.Query.HasParent,Token.Query.Parent);Offset:=0;
  if Token.HasCursor then begin if FLoaded>UInt64(Length(Expected))then Bad('finite civil loaded offset');Offset:=Integer(FLoaded)end;
  if not Page.HasTotal or (Page.Total>UInt64(Length(Expected)))then Bad('finite civil explicit total');
  if Token.Query.Search='' then begin
   if (Page.Total<>UInt64(Length(Expected)))or(Offset+Length(Page.Nodes)>Length(Expected))then Bad('finite civil exact page slice bound');
   for I:=0 to High(Page.Nodes)do if not Page.Nodes[I].Selector.Matches(Expected[Offset+I])then Bad('finite civil exact canonical page slice')
  end else begin
   for I:=0 to High(Page.Nodes)do begin
    Found:=False;for J:=0 to High(Expected)do if Expected[J].Matches(Page.Nodes[I].Selector)then begin Found:=True;Break end;
    if not Found then Bad('finite civil searched child outside universe');
    if (I>0)and(Page.Nodes[I-1].Selector.Compare(Page.Nodes[I].Selector)>=0)then Bad('finite civil searched canonical order')
   end;
   if Token.HasCursor and(Length(Page.Nodes)>0)and(Length(FLastPage.Nodes)>0)and
    (FLastPage.Nodes[High(FLastPage.Nodes)].Selector.Compare(Page.Nodes[0].Selector)>=0)then Bad('finite civil searched continuation order')
  end
 end;
 if (FObservationCount+Length(Page.Nodes)>4096)or
  (FObservationBytes+PagedObservationCost(Token,Page)>4194304)then Bad('paged acknowledgement observation bound');
 if Token.HasCursor then begin
  Page.ValidateContinuation(Token,FLoaded,FHasTotal,FTotal);
  if Page.HasNext then begin
   if Length(FCursors)>=256 then Bad('paged cursor chain bound');
   for I:=0 to High(FCursors) do if FCursors[I]=Page.NextCursor then Bad('paged cursor cycle')
  end;
  if Length(FKeys)+Length(Page.Nodes)>4096 then Bad('paged chain key bound')
 end;
 NewCount:=0;Bytes:=FSeenBytes;
 for I:=0 to High(Page.Nodes) do begin
  if Token.HasCursor then for J:=0 to High(FKeys) do if Page.Nodes[I].Key.Matches(FKeys[J]) then Bad('paged repeated query-chain key');
  N:=SeenIndex(Page.Nodes[I]);
  if N>=0 then begin if not FSeen[N].Matches(Page.Nodes[I]) then Bad('paged key-selector/metadata alias') end
  else begin Inc(NewCount);Inc(Bytes,PagedNodeCost(Page.Nodes[I])) end
 end;
 if (Length(FSeen)+NewCount>4096) or (Bytes>4194304) then Bad('paged seen catalogue bound')
end;
function TRuneIntegratedPagedChain.AcceptAfterAck(const State:TRuneIntegratedPagedState;const Terminal:TRuneIntegratedPagedTerminal;const Page:TRuneIntegratedPagedPage;const Policy:TRuneIntegratedPagedValues;AdditionalFiniteOwnedBytes:Int64):Boolean;
var T:TRuneIntegratedPagedToken;I,N:Integer;Bytes:Int64;
 NewSeen:TRuneIntegratedPagedNodes;NewKeys:TRuneHeaderKeys;NewCursors:TRuneIntegratedPagedCursors;NewPage:TRuneIntegratedPagedPage;Loaded:UInt64;
 NewObservations:TRuneIntegratedPagedAckPages;NewObservationBytes:Int64;NewObservationCount:Integer;NewPolicy:TRuneIntegratedPagedValues;
begin
 Result:=False;try
  if not State.Acknowledged(Terminal) or (Terminal.Kind<>rippgtResolved) or State.Retired then Exit;
  T:=Terminal.Token;
  if FHasLastAck and FLastAck.Matches(Terminal) then Exit(T.Catalogue.MatchesProfile(Policy) and FLastPage.Matches(Page) and FPolicy.MatchesPolicy(Policy) and FPolicy.MatchesChoices(Policy));
  ValidatePage(T,Page,Policy,AdditionalFiniteOwnedBytes);
  if (Policy.Grouping=rhpgCivilDateYmdFinite)and(AdditionalFiniteOwnedBytes+FPolicy.FiniteAllocatedBytes+Policy.FiniteAllocatedBytes+Policy.FiniteEncodedBytes+Policy.FiniteAllocatedBytes>4194304) then Bad('finite civil ACK allocation bound');
  NewPolicy:=Policy.Clone;
  // Allocate detached new state before publishing the ACK mirror: no partial
  // advancement if a validation or allocation raises.
  NewSeen:=Copy(FSeen);Bytes:=FSeenBytes;
  if T.HasCursor then begin NewKeys:=Copy(FKeys);NewCursors:=Copy(FCursors);Loaded:=FLoaded end
  else begin NewKeys:=nil;NewCursors:=nil;Loaded:=0 end;
  for I:=0 to High(Page.Nodes) do begin
   if SeenIndex(Page.Nodes[I])<0 then begin N:=Length(NewSeen);SetLength(NewSeen,N+1);NewSeen[N]:=Page.Nodes[I];Inc(Bytes,PagedNodeCost(Page.Nodes[I])) end;
   N:=Length(NewKeys);SetLength(NewKeys,N+1);NewKeys[N]:=Page.Nodes[I].Key
  end;
  if Page.HasNext then begin N:=Length(NewCursors);SetLength(NewCursors,N+1);NewCursors[N]:=Page.NextCursor end;
  NewPage:=Page.Clone;NewObservations:=Copy(FObservations);NewObservationBytes:=FObservationBytes;NewObservationCount:=FObservationCount;
  if Length(Page.Nodes)>0 then begin
   N:=Length(NewObservations);SetLength(NewObservations,N+1);NewObservations[N].Publication:=Terminal.Publication;
   NewObservations[N].Nodes:=Copy(Page.Nodes);Inc(NewObservationCount,Length(Page.Nodes));Inc(NewObservationBytes,PagedObservationCost(T,Page))
  end;
  FCatalogue:=T.Catalogue;FPolicy:=NewPolicy;FHasCatalogue:=True;FQuery:=T.Query;FStarted:=True;FLoaded:=Loaded+UInt64(Length(Page.Nodes));
  FHasTotal:=Page.HasTotal;FTotal:=Page.Total;FHasNext:=Page.HasNext;FNext:=Page.NextCursor;FComplete:=Page.Complete;
  FSeen:=NewSeen;FSeenBytes:=Bytes;FKeys:=NewKeys;FCursors:=NewCursors;FLastPage:=NewPage;FLastAck:=Terminal;FHasLastAck:=True;
  FObservations:=NewObservations;FObservationBytes:=NewObservationBytes;FObservationCount:=NewObservationCount;Result:=True
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedPagedChain.AcceptNegativeAfterAck(const State:TRuneIntegratedPagedState;const Terminal:TRuneIntegratedPagedTerminal;const Policy:TRuneIntegratedPagedValues;AdditionalFiniteOwnedBytes:Int64):Boolean;
var NewPolicy:TRuneIntegratedPagedValues;
begin
 Result:=False;try
  if not State.Acknowledged(Terminal) or not (Terminal.Kind in [rippgtRejected,rippgtCancelled]) then Exit;
  if FHasLastAck and FLastAck.Matches(Terminal) then Exit(FPolicy.MatchesPolicy(Policy) and FPolicy.MatchesChoices(Policy));
  ValidateRequest(Terminal.Token,Policy,AdditionalFiniteOwnedBytes);
  if (Policy.Grouping=rhpgCivilDateYmdFinite)and(AdditionalFiniteOwnedBytes+FPolicy.FiniteAllocatedBytes+Policy.FiniteAllocatedBytes+Policy.FiniteEncodedBytes+Policy.FiniteAllocatedBytes>4194304) then Bad('finite civil negative ACK allocation bound');
  NewPolicy:=Policy.Clone;
  FCatalogue:=Terminal.Token.Catalogue;FPolicy:=NewPolicy;FHasCatalogue:=True;
  FLastPage:=Default(TRuneIntegratedPagedPage);FLastAck:=Terminal;FHasLastAck:=True;Result:=True
 except on ERuneHeaderError do Result:=False;on ERuneProtocolError do Result:=False end
end;
function TRuneIntegratedPagedChain.SeenCount:Integer;
begin Result:=Length(FSeen) end;
function TRuneIntegratedPagedChain.ObservationCount:Integer;
begin Result:=FObservationCount end;
function TRuneIntegratedPagedChain.ObservationBytes:Int64;
begin Result:=FObservationBytes end;
function TRuneIntegratedPagedChain.FinitePolicyAllocatedBytes:Int64;
begin Result:=FPolicy.FiniteAllocatedBytes end;
function TRuneIntegratedPagedChain.AcknowledgedMatches(const State:TRuneIntegratedPagedState):Boolean;
begin Result:=FHasCatalogue and FHasLastAck and not State.Retired and State.HasCatalogue and
 FCatalogue.Matches(State.Catalogue)and(State.PendingPhase=rippgNone)and(State.PublicationPhase=rippgpNone)and
 not State.HasTerminal and State.Acknowledged(FLastAck)end;
function TRuneIntegratedPagedChain.TryAcknowledgedMarker(const Gesture:TRuneIntegratedPagedGesture;out Node:TRuneIntegratedPagedNode):Boolean;
var I,J:Integer;
begin
 Node:=Default(TRuneIntegratedPagedNode);Result:=False;if not FHasCatalogue or not Gesture.ValidFor(FCatalogue)then Exit;
 for I:=0 to High(FObservations)do if FObservations[I].Publication.Matches(Gesture.Publication)then begin
  for J:=0 to High(FObservations[I].Nodes)do if FObservations[I].Nodes[J].Key.Matches(Gesture.Key)and
   FObservations[I].Nodes[J].Selector.Matches(Gesture.Selector)then begin Node:=FObservations[I].Nodes[J];Exit(True)end;Exit
 end
end;
function ReadRuneIntegratedPagedCatalogueValue(N:TRuneJsonValue):TRuneIntegratedPagedCatalogue;
begin
 Shape(N,jkObject,9);Result:=Default(TRuneIntegratedPagedCatalogue);Result.Scope:=ReadScope(Field(N,'scope'));Result.Pair:=ReadPair(Field(N,'pair'));
 Result.Column:=Key(N,'column');Result.GroupingId:=Key(N,'grouping_id');Result.Grouping:=ReadPagedGrouping(Text(N,'grouping'));
 Result.ChoicesRevision:=ReadUInt(N,'choices_revision');Result.CatalogRevision:=ReadUInt(N,'catalog_revision');
 Result.CatalogFingerprint:=Text(N,'catalog_fingerprint');Result.Session:=ReadUInt(N,'session');
 if not Result.Valid then Bad('paged catalogue')
end;
function ReadRuneIntegratedPagedTokenValue(N:TRuneJsonValue):TRuneIntegratedPagedToken;
var V,P,C:TRuneJsonValue;L:UInt64;
begin
 Shape(N,jkObject,5);Result:=Default(TRuneIntegratedPagedToken);Result.Catalogue:=ReadRuneIntegratedPagedCatalogueValue(Field(N,'catalogue'));Result.Nonce:=ReadUInt(N,'nonce');
 V:=Field(N,'query');Shape(V,jkObject,2);P:=Field(V,'parent');Result.Query.HasParent:=P.Kind<>jkNull;
 if Result.Query.HasParent then Result.Query.Parent:=ReadPagedSelector(P);
 Result.Query.Search:=Text(V,'search');C:=Field(N,'cursor');Result.HasCursor:=C.Kind<>jkNull;
 if Result.HasCursor then begin Shape(C,jkString);Result.Cursor:=C.Text end;
 L:=ReadUInt(N,'limit');if L<>128 then Bad('paged limit');Result.Limit:=Word(L);if not Result.Valid then Bad('paged token')
end;
function ReadRuneIntegratedPagedToken(const Json:string):TRuneIntegratedPagedToken;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(FacetBound(Json,65536));try Result:=ReadRuneIntegratedPagedTokenValue(D.Root) finally D.Free end end;
function ReadRuneIntegratedPagedPublicationValue(N:TRuneJsonValue):TRuneIntegratedPagedPublication;
begin Shape(N,jkObject,2);Result.Token:=ReadRuneIntegratedPagedTokenValue(Field(N,'token'));Result.Serial:=ReadUInt(N,'serial');if not Result.Valid then Bad('paged publication') end;
function ReadRuneIntegratedPagedTerminalValue(N:TRuneJsonValue):TRuneIntegratedPagedTerminal;
var K:string;V:TRuneJsonValue;
begin
 Shape(N,jkObject,3);Result:=Default(TRuneIntegratedPagedTerminal);Result.Token:=ReadRuneIntegratedPagedTokenValue(Field(N,'token'));K:=Text(N,'kind');
 if K='resolved' then Result.Kind:=rippgtResolved else if K='rejected' then Result.Kind:=rippgtRejected else if K='cancelled' then Result.Kind:=rippgtCancelled else Bad('paged terminal kind');
 V:=Field(N,'publication');Result.HasPublication:=V.Kind<>jkNull;if Result.HasPublication then Result.Publication:=ReadRuneIntegratedPagedPublicationValue(V);
 if not Result.Valid then Bad('paged terminal')
end;
function ReadRuneIntegratedPagedTerminal(const Json:string):TRuneIntegratedPagedTerminal;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(FacetBound(Json,65536));try Result:=ReadRuneIntegratedPagedTerminalValue(D.Root) finally D.Free end end;
function ReadRuneIntegratedPagedState(const Json:string):TRuneIntegratedPagedState;
var D:TRuneBindingJson;N,V:TRuneJsonValue;K:string;
begin
 D:=TRuneBindingJson.Create(FacetBound(Json,4194304));try
  N:=D.Root;Shape(N,jkObject,7);Result:=Default(TRuneIntegratedPagedState);Result.Scope:=ReadScope(Field(N,'scope'));Result.Retired:=Flag(N,'retired');
  V:=Field(N,'catalogue');Result.HasCatalogue:=V.Kind<>jkNull;if Result.HasCatalogue then Result.Catalogue:=ReadRuneIntegratedPagedCatalogueValue(V);
  V:=Field(N,'pending');if V.Kind<>jkNull then begin Shape(V,jkObject,2);Result.Pending:=ReadRuneIntegratedPagedTokenValue(Field(V,'token'));K:=Text(V,'phase');
   if K='issued' then Result.PendingPhase:=rippgIssued else if K='begun' then Result.PendingPhase:=rippgBegun else if K='retiring' then Result.PendingPhase:=rippgRetiring else Bad('paged pending phase')
  end;
  V:=Field(N,'publication');if V.Kind<>jkNull then begin Shape(V,jkObject,2);Result.Publication:=ReadRuneIntegratedPagedPublicationValue(Field(V,'identity'));K:=Text(V,'phase');
   if K='pending_adoption' then Result.PublicationPhase:=rippgpPendingAdoption else if K='adopted' then Result.PublicationPhase:=rippgpAdopted else Bad('paged publication phase')
  end;
  V:=Field(N,'terminal');Result.HasTerminal:=V.Kind<>jkNull;if Result.HasTerminal then Result.Terminal:=ReadRuneIntegratedPagedTerminalValue(V);
  V:=Field(N,'last_ack');Result.HasLastAck:=V.Kind<>jkNull;if Result.HasLastAck then Result.LastAck:=ReadRuneIntegratedPagedTerminalValue(V);
  if not Result.Valid then Bad('paged state consistency')
 finally D.Free end
end;
function ReadRuneIntegratedPagedPage(const Json:string):TRuneIntegratedPagedPageReply;
var D:TRuneBindingJson;N,V,A,R,C:TRuneJsonValue;I:Integer;
begin
 D:=TRuneBindingJson.Create(FacetBound(Json,4194304));try
  N:=D.Root;Shape(N,jkObject,2);Result:=Default(TRuneIntegratedPagedPageReply);Result.Publication:=ReadRuneIntegratedPagedPublicationValue(Field(N,'publication'));V:=Field(N,'page');Shape(V,jkObject,4);
  A:=Field(V,'nodes');Shape(A,jkArray);if A.Count>128 then Bad('paged node count');SetLength(Result.Page.Nodes,A.Count);
  for I:=0 to A.Count-1 do begin
   R:=A.Child(I);Shape(R,jkObject,6);Result.Page.Nodes[I].Key:=Key(R,'key');Result.Page.Nodes[I].Selector:=ReadPagedSelector(Field(R,'selector'));
   Result.Page.Nodes[I].Caption:=Text(R,'caption');Result.Page.Nodes[I].Enabled:=Flag(R,'enabled');Result.Page.Nodes[I].WholeSubtree:=Flag(R,'whole_subtree');
   C:=Field(R,'row_count');Result.Page.Nodes[I].HasRowCount:=C.Kind<>jkNull;
   if Result.Page.Nodes[I].HasRowCount then begin Shape(C,jkNumber);Result.Page.Nodes[I].RowCount:=RuneBindingUInt(C) end
  end;
  C:=Field(V,'total');Result.Page.HasTotal:=C.Kind<>jkNull;if Result.Page.HasTotal then begin Shape(C,jkNumber);Result.Page.Total:=RuneBindingUInt(C) end;
  C:=Field(V,'next_cursor');Result.Page.HasNext:=C.Kind<>jkNull;if Result.Page.HasNext then begin Shape(C,jkString);Result.Page.NextCursor:=C.Text end;
  Result.Page.Complete:=Flag(V,'complete');Result.Page.ValidateFor(Result.Publication.Token,RuneHeaderFacetKinds)
 finally D.Free end
end;
function ReadRuneIntegratedPagedWitnessValue(N:TRuneJsonValue):TRuneIntegratedPagedWitness;
var A,V:TRuneJsonValue;K,S:string;I:Integer;
begin
 Shape(N,jkObject,4);Result:=Default(TRuneIntegratedPagedWitness);Result.Catalogue:=ReadRuneIntegratedPagedCatalogueValue(Field(N,'catalogue'));Result.DraftRevision:=ReadUInt(N,'draft_revision',False);K:=Text(N,'intent');
 if K='selection' then Result.Intent:=rifiSelection else if K='match_none' then Result.Intent:=rifiMatchNone else if K='clear' then Result.Intent:=rifiClear else if K='all_current' then Result.Intent:=rifiAllCurrent else Bad('paged witness intent');
 A:=Field(N,'gestures');Shape(A,jkArray);if A.Count>512 then Bad('paged gesture count');SetLength(Result.Gestures,A.Count);
 for I:=0 to A.Count-1 do begin
  V:=A.Child(I);Shape(V,jkObject,5);Result.Gestures[I].Publication:=ReadRuneIntegratedPagedPublicationValue(Field(V,'publication'));Result.Gestures[I].Key:=Key(V,'key');
  Result.Gestures[I].Selector:=ReadPagedSelector(Field(V,'selector'));Result.Gestures[I].Desired:=Flag(V,'desired');Result.Gestures[I].Revision:=ReadUInt(V,'revision')
 end;
 S:=Result.ToJson;if S='' then Bad('paged witness empty')
end;
function ReadRuneIntegratedPagedWitness(const Json:string):TRuneIntegratedPagedWitness;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(FacetBound(Json,4194304));try Result:=ReadRuneIntegratedPagedWitnessValue(D.Root) finally D.Free end end;
function PagedOp(const Payload:string):string;
begin Result:=FacetBound('{"op":"paged_facet","paged_facet":{'+Payload+'}}',4194304) end;
function RuneIntegratedPagedStateJson(const Scope:TRuneIntegratedScope):string;
begin if not Scope.Valid then Bad('paged state scope');Result:=PagedOp('"kind":"state","scope":'+Scope.ToJson) end;
function RuneIntegratedPagedTokenJson(Op:TRuneIntegratedPagedTokenOp;const Token:TRuneIntegratedPagedToken):string;
var K:string;
begin case Op of ripgBegin:K:='begin';ripgReject:K:='reject';ripgCancel:K:='cancel';else Bad('paged token op');K:='' end;Result:=PagedOp('"kind":'+Q(K)+',"token":'+Token.ToJson) end;
function RuneIntegratedPagedPublicationJson(Op:TRuneIntegratedPagedPublicationOp;const Publication:TRuneIntegratedPagedPublication):string;
var K:string;
begin case Op of ripgPage:K:='page';ripgAdopt:K:='adopt';else Bad('paged pub op');K:='' end;Result:=PagedOp('"kind":'+Q(K)+',"publication":'+Publication.ToJson) end;
function RuneIntegratedPagedResolveJson(const Token:TRuneIntegratedPagedToken;const Page:TRuneIntegratedPagedPage;const Policy:TRuneIntegratedPagedValues):string;
begin if not Token.Catalogue.MatchesProfile(Policy) then Bad('paged resolve policy revision');Result:=PagedOp('"kind":"resolve","token":'+Token.ToJson+',"page":'+Page.ToJson(Token,Policy.ValueKinds)) end;
function RuneIntegratedPagedReplacementAckCandidate(const State:TRuneIntegratedPagedState;const Terminal:TRuneIntegratedPagedTerminal):Boolean;
begin Result:=State.Valid and Terminal.Valid and State.Scope.Matches(Terminal.Token.Catalogue.Scope)and
 State.HasCatalogue and not State.Catalogue.Matches(Terminal.Token.Catalogue)and not State.Acknowledged(Terminal)end;
function RuneIntegratedPagedAckJson(const Terminal:TRuneIntegratedPagedTerminal):string;
begin Result:=PagedOp('"kind":"ack","terminal":'+Terminal.ToJson) end;
function ReadB1Column(N:TRuneJsonValue;const C:TRuneHeaderColumn;RemainingFiniteBytes:Int64):TRuneIntegratedFilterColumnProjection;
var P,V,D,F,G:TRuneJsonValue;K:string;Count:Integer;
begin
 Result:=Default(TRuneIntegratedFilterColumnProjection);Shape(N,jkObject);P:=N.Field('policy');D:=N.Field('date_picker');F:=N.Field('distinct_values');G:=N.Field('paged_values');Result.Profile.HasPolicy:=P<>nil;Count:=2;
 if Result.Profile.HasPolicy then begin Inc(Count);Result.Profile.Policy:=ReadB1Policy(P) end;
 if D<>nil then begin Inc(Count);Result.Profile.DatePicker:=ReadDatePicker(D) end;
  if F<>nil then begin Inc(Count);Result.Profile.DistinctValues:=ReadDistinctValues(F) end;
  if G<>nil then begin Inc(Count);Result.Profile.PagedValues:=ReadPagedValues(G,RemainingFiniteBytes) end;
  Shape(N,jkObject,Count);
 Result.Profile.Column:=C.Key;Result.Profile.ClearAllowed:=Flag(N,'clear_allowed');Result.Summary:=C.FilterSummary;
 V:=Field(N,'committed');Shape(V,jkObject);K:=Text(V,'kind');
 if K='absent' then begin Shape(V,jkObject,1);Result.Kind:=rifckAbsent end
 else if K='opaque' then begin Shape(V,jkObject,1);Result.Kind:=rifckOpaque end
 else if K='exact' then begin Shape(V,jkObject,2);Result.Kind:=rifckExact;Result.Criterion:=ReadB1Criterion(Field(V,'criterion')) end
 else Bad('B1 committed kind');
 Result.Validate(C.Key,C.FilterActive,C.FilterSummary)
end;
function RuneIntegratedB1HeaderJson(const State:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;AdditionalFiniteOwnedBytes:Int64):string;
var A:TRuneIntegratedFilterColumns;I:Integer;FiniteBytes,HeaderOwned:Int64;
begin
 Profile.ValidateFor(State);if not Profile.Enabled then Exit(RuneIntegratedHeaderJson(State));
 HeaderOwned:=RuneIntegratedFiniteHeaderBytes(State,Profile);FiniteBytes:=0;
 if (HeaderOwned>0)or(AdditionalFiniteOwnedBytes<>0)then begin
  if (AdditionalFiniteOwnedBytes<0)or(AdditionalFiniteOwnedBytes>MaxWire)then Bad('finite civil caller header allocation bound');
  // Source and full detached projection each own the corresponding finite U/rules.
  FiniteBytes:=AdditionalFiniteOwnedBytes+HeaderOwned+HeaderOwned;
  for I:=0 to High(Profile.Columns)do Inc(FiniteBytes,Profile.Columns[I].PagedValues.FiniteEncodedBytes);
  if FiniteBytes>MaxWire then Bad('finite civil source/projection encoding bound')
 end;
 SetLength(A,Length(State.Columns));for I:=0 to High(A) do A[I]:=ProjectFilterUnchecked(State,Profile,State.Columns[I].Key);
 Result:=BuildIntegratedHeaderJson(State,A,True);
 if (FiniteBytes>0)and(FiniteBytes+FiniteTextBytes(Result)>MaxWire)then Bad('finite civil source/projection UTF16 encoding bound')
end;
function RuneIntegratedB1HeaderMatches(const Left,Right:TRuneHeaderSnapshot;const LeftProfile,RightProfile:TRuneIntegratedFilterProfile;AdditionalFiniteOwnedBytes:Int64):Boolean;
var L,R:string;LeftBytes,RightBytes:Int64;
begin
 LeftBytes:=RuneIntegratedFiniteHeaderBytes(Left,LeftProfile);RightBytes:=RuneIntegratedFiniteHeaderBytes(Right,RightProfile);
 if (LeftBytes=0)and(RightBytes=0)then Exit(RuneIntegratedB1HeaderJson(Left,LeftProfile)=RuneIntegratedB1HeaderJson(Right,RightProfile));
 L:=RuneIntegratedB1HeaderJson(Left,LeftProfile,AdditionalFiniteOwnedBytes+RightBytes);
 R:=RuneIntegratedB1HeaderJson(Right,RightProfile,AdditionalFiniteOwnedBytes+LeftBytes+FiniteTextBytes(L));
 Result:=L=R
end;
function ReadB1HeaderValue(N:TRuneJsonValue;DecoderBytes:Int64):TRuneIntegratedFilterHeaderProjection;
var A:TRuneJsonValue;I:Integer;FiniteBytes:Int64;
begin
 Result:=Default(TRuneIntegratedFilterHeaderProjection);Shape(N,jkObject,10);if Text(N,'inline_filter_profile')<>'b1' then Bad('B1 profile');
  Result.Base:=ReadProjectedHeader(N,True);A:=Field(N,'columns');SetLength(Result.Columns,A.Count);
 if (DecoderBytes<0)or(DecoderBytes>MaxWire)then Bad('finite civil JSON decoder allocation bound');
 FiniteBytes:=DecoderBytes;
 for I:=0 to High(Result.Columns) do begin
  Result.Columns[I]:=ReadB1Column(Field(A.Child(I),'inline_filter'),Result.Base.Columns[I],MaxWire-FiniteBytes);
  Inc(FiniteBytes,Result.Columns[I].Profile.PagedValues.FiniteAllocatedBytes+Result.Columns[I].Profile.PagedValues.FiniteEncodedBytes);
  if Result.Columns[I].Profile.PagedValues.Grouping=rhpgCivilDateYmdFinite then
   Inc(FiniteBytes,Int64(Length(Result.Columns[I].Criterion.PagedFacet.Rules))*SizeOf(TRuneHeaderPagedFacetRule));
  if FiniteBytes>MaxWire then Bad('finite civil received projection bound')
 end;
 ValidateB1ProjectionText(Result.Base,Result.Columns)
end;
function ReadRuneIntegratedB1Header(const Json:string):TRuneIntegratedFilterHeaderProjection;
var D:TRuneBindingJson;
begin
 D:=TRuneBindingJson.Create(Bound(Json),'finite_universe',RuneHeaderMaxFiniteFacetLeaves);
 try Result:=ReadB1HeaderValue(D.Root,D.BoundedDocumentBytes) finally D.Free end
end;
function RuneIntegratedB1HeaderReadbackMatches(const ActualJson:string;const State:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile):Boolean;
var P:TRuneIntegratedFilterHeaderProjection;L:string;FiniteBytes:Int64;
begin
 Profile.ValidateFor(State);if not Profile.Enabled then Bad('B1 profile disabled');
 P:=ReadRuneIntegratedB1Header(ActualJson);FiniteBytes:=FiniteProjectionOwnedBytes(P.Columns);
 if FiniteBytes>0 then begin
  L:=BuildIntegratedHeaderJson(P.Base,P.Columns,True);
  Result:=L=RuneIntegratedB1HeaderJson(State,Profile,FiniteBytes+FiniteTextBytes(ActualJson)+FiniteTextBytes(L))
 end else Result:=BuildIntegratedHeaderJson(P.Base,P.Columns,True)=RuneIntegratedB1HeaderJson(State,Profile)
end;
function RuneIntegratedB1InstallJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedBodyStamp;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue):string;
begin
 if not Profile.Enabled then Bad('B1 profile disabled');Body.ValidateFor(Header);
 if Scope.OwnerIncarnation<>Expected.SourceEpoch then Bad('body source incarnation');
 Result:=Bound('{"op":"install_at","scope":'+Scope.ToJson+',"expected_body":'+Expected.ToJson+
  ',"header":'+RuneIntegratedB1HeaderJson(Header,Profile)+',"body":'+Body.ReplaceJson(Expected)+'}')
end;
function RuneIntegratedB1RefreshJson(const Scope:TRuneIntegratedScope;const Expected:TRuneIntegratedPairStamp;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64):string;
begin
 if not Profile.Enabled then Bad('B1 profile disabled');Body.ValidateFor(Header);
 if not Scope.Valid or not Expected.Valid or (Scope.OwnerIncarnation<>Expected.Body.SourceEpoch) then Bad('B1 refresh scope/pair');
 Result:=Bound('{"op":"refresh_at","scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+',"header":'+RuneIntegratedB1HeaderJson(Header,Profile,AdditionalFiniteOwnedBytes)+',"body":'+Body.ReplaceJson(Expected.Body)+'}')
end;
procedure ValidateRuneIntegratedWidthCommitContent(const Action:TRuneHeaderAction;
 const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 const BeforeBody,AfterBody:TRuneIntegratedBodyValue);
var ExpectedHeader:TRuneHeaderSnapshot;ExpectedBody:TRuneIntegratedBodyValue;K,I:Integer;
begin
 if Action.Kind<>rhaSetWidth then Bad('width commit action');ValidateRuneIntegratedAction(Action,Before);
 Before.Validate;After.Validate;BeforeBody.ValidateFor(Before);AfterBody.ValidateFor(After);
 if (After.Stamp.Source<>Before.Stamp.Source) or (After.Stamp.Columns<=Before.Stamp.Columns) or
  (After.Stamp.Filters<>Before.Stamp.Filters) or (After.Stamp.Order<>Before.Stamp.Order) or (After.Stamp.Choices<>Before.Stamp.Choices) then Bad('width commit columns epoch');
 ExpectedHeader:=Before.Clone;ExpectedHeader.Stamp.Columns:=After.Stamp.Columns;
 K:=ExpectedHeader.ColumnIndex(Action.Column);I:=After.ColumnIndex(Action.Column);
 if (K<0) or (I<>K) or (After.Columns[I].EffectiveWidth<>Action.Width) then Bad('width commit target');
 // AssignedWidth is owner-persisted metadata, not renderer policy or a second source.
 // The target may retain no assigned value; any actual assigned width must
 // be the exact requested DIP. All other owner metadata must stay identical.
 if After.Columns[I].HasAssignedWidth and (After.Columns[I].AssignedWidth<>Action.Width) then Bad('width assigned readback');
 ExpectedHeader.Columns[K].HasAssignedWidth:=After.Columns[I].HasAssignedWidth;
 ExpectedHeader.Columns[K].AssignedWidth:=After.Columns[I].AssignedWidth;
 ExpectedHeader.Columns[K].EffectiveWidth:=Action.Width;
 if not ExpectedHeader.SameState(After) then Bad('width unrelated owner header');
 BeforeProfile.ValidateFor(Before);AfterProfile.ValidateFor(After);
 if BeforeProfile.Enabled<>AfterProfile.Enabled then Bad('width changed filter profile');
 if BeforeProfile.Enabled and not RuneIntegratedB1HeaderMatches(ExpectedHeader,After,BeforeProfile,AfterProfile) then Bad('width changed filter/choices facet');
 ExpectedBody:=BeforeBody.Clone;K:=ExpectedBody.Data.ColumnIndex(Action.Column);
 if K>=0 then ExpectedBody.Data.Columns[K].Width:=Action.Width;
 if not ExpectedBody.SameContent(AfterBody) then Bad('width unrelated paired body');
end;
function RuneIntegratedB1PublishJson(const Receipt:TRuneIntegratedReceipt;const Header:TRuneHeaderSnapshot;
 const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64):string;
begin
 if not Profile.Enabled then Bad('B1 profile disabled');Body.ValidateFor(Header);
 Result:=Bound('{"op":"publish_pair","receipt":'+Receipt.ToJson+',"header":'+RuneIntegratedB1HeaderJson(Header,Profile,AdditionalFiniteOwnedBytes)+
  ',"body":'+Body.ReplaceJson(Receipt.Expected.Body)+'}')
end;
function RuneIntegratedB1MatchesPair(const Readback:TRuneIntegratedReadState;const Scope:TRuneIntegratedScope;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;
 const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64):Boolean;
begin
 if not Profile.Enabled then Bad('B1 profile disabled');Body.ValidateFor(Header);
 Result:=Readback.HasPair and not Readback.SourceUncertain and not Readback.Retired and Readback.Scope.Matches(Scope) and
  Readback.Actual.Valid and Readback.Actual.Header.Matches(Header.Stamp) and Readback.Actual.Body.Matches(Readback.BodyStamp) and
  (Readback.ProjectedHeader=RuneIntegratedB1HeaderJson(Header,Profile,AdditionalFiniteOwnedBytes+RuneIntegratedFiniteReadbackBytes(Readback))) and Readback.Body.SameContent(Body)
end;
function RuneIntegratedB1OwnerContentCurrent(const Retained,Fresh:TRuneHeaderSnapshot;
 const RetainedProfile,FreshProfile:TRuneIntegratedFilterProfile;
 const RetainedBody,FreshBody:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64):Boolean;
begin
 RetainedProfile.ValidateFor(Retained);FreshProfile.ValidateFor(Fresh);
 if not RetainedProfile.Enabled or not FreshProfile.Enabled then Exit(False);
 RetainedBody.ValidateFor(Retained);FreshBody.ValidateFor(Fresh);
 Result:=Retained.SameState(Fresh) and
  RuneIntegratedB1HeaderMatches(Retained,Fresh,RetainedProfile,FreshProfile,AdditionalFiniteOwnedBytes) and
  RetainedBody.SameContent(FreshBody)
end;
function RuneIntegratedB1ExecutionMatches(const Readback:TRuneIntegratedReadState;
 const Scope:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp;const Receipt:TRuneIntegratedReceipt;
 const Header:TRuneHeaderSnapshot;const Profile:TRuneIntegratedFilterProfile;const Body:TRuneIntegratedBodyValue;AdditionalFiniteOwnedBytes:Int64):Boolean;
begin
 Result:=Receipt.Valid and (Receipt.Action.Kind in [rhaApplyFilter,rhaClearFilter]) and Receipt.Scope.Matches(Scope) and
  Receipt.Expected.Matches(Pair) and Readback.Actual.Matches(Pair) and not Readback.Enabled and
  (Readback.Transaction.Phase=ritExecuting) and not Readback.Transaction.HasEffect and not Readback.Transaction.HasView and
  not Readback.Transaction.HasActual and Readback.Transaction.MatchesReceipt(Receipt) and
  RuneIntegratedB1MatchesPair(Readback,Scope,Header,Profile,Body,AdditionalFiniteOwnedBytes)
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
 (A.AssignedWidth=B.AssignedWidth) and (A.EffectiveWidth=B.EffectiveWidth) and (A.MinWidth=B.MinWidth) and (A.MaxWidth=B.MaxWidth) and (A.PixelPPI=B.PixelPPI) and
 (A.Operators=B.Operators) and (A.ValueKinds=B.ValueKinds) and (A.EntryMode=B.EntryMode) and (A.DelayMs=B.DelayMs) and
 (A.ChoiceImmediate=B.ChoiceImmediate)
end;
procedure B1Facets(const Before,After:TRuneHeaderSnapshot;const BeforeProfile,AfterProfile:TRuneIntegratedFilterProfile;
 out ColumnsChanged,FiltersChanged,OrderChanged,ChoicesChanged:Boolean);
var I,J,K,L:Integer;OldP,NewP:TRuneIntegratedFilterColumnProjection;FiniteBytes:Int64;
begin
 BeforeProfile.ValidateFor(Before);AfterProfile.ValidateFor(After);
 FiniteBytes:=RuneIntegratedFiniteHeaderBytes(Before,BeforeProfile)+RuneIntegratedFiniteHeaderBytes(After,AfterProfile);
 for I:=0 to High(BeforeProfile.Columns)do Inc(FiniteBytes,BeforeProfile.Columns[I].PagedValues.FiniteEncodedBytes);
 for I:=0 to High(AfterProfile.Columns)do Inc(FiniteBytes,AfterProfile.Columns[I].PagedValues.FiniteEncodedBytes);
 if FiniteBytes>MaxWire then Bad('finite civil old/new header allocation bound');
 if not BeforeProfile.Enabled or not AfterProfile.Enabled then Bad('B1 cannot switch live profile');
 ColumnsChanged:=(Length(Before.Columns)<>Length(After.Columns)) or (Before.AllowZeroVisible<>After.AllowZeroVisible) or
  (Before.AllowMultiSort<>After.AllowMultiSort) or (Length(Before.Presets)<>Length(After.Presets)) or not B1SameKeys(Before.VisibleOrder,After.VisibleOrder);
 if Length(Before.Presets)=Length(After.Presets) then for I:=0 to High(Before.Presets) do
  if not Before.Presets[I].Key.Matches(After.Presets[I].Key) or (Before.Presets[I].Caption<>After.Presets[I].Caption) or
   (Before.Presets[I].Enabled<>After.Presets[I].Enabled) then ColumnsChanged:=True;
 OrderChanged:=not B1SameSort(Before.Sort,After.Sort);ChoicesChanged:=False;
 FiltersChanged:=Before.OpaqueOwnerSummary<>After.OpaqueOwnerSummary; // never count alone
 for I:=0 to High(Before.Columns) do begin
  OldP:=Default(TRuneIntegratedFilterColumnProjection);NewP:=Default(TRuneIntegratedFilterColumnProjection);
  J:=After.ColumnIndex(Before.Columns[I].Key);
  if (FiniteBytes>0)and(FiniteBytes+FiniteColumnOwnedBytes(Before,BeforeProfile,Before.Columns[I].Key)+
   FiniteColumnOwnedBytes(After,AfterProfile,Before.Columns[I].Key)>MaxWire)then Bad('finite civil prospective projected pair bound');
  OldP:=ProjectFilterUnchecked(Before,BeforeProfile,Before.Columns[I].Key);
  if J<0 then begin ColumnsChanged:=True;FiltersChanged:=FiltersChanged or (OldP.Kind<>rifckAbsent);ChoicesChanged:=ChoicesChanged or OldP.Profile.DistinctValues.Present or OldP.Profile.PagedValues.Present;Continue end;
  NewP:=ProjectFilterUnchecked(After,AfterProfile,After.Columns[J].Key);
  if (FiniteBytes>0)and(FiniteBytes+OldP.Profile.PagedValues.FiniteAllocatedBytes+NewP.Profile.PagedValues.FiniteAllocatedBytes+
   Int64(Length(OldP.Criterion.PagedFacet.Rules)+Length(NewP.Criterion.PagedFacet.Rules))*SizeOf(TRuneHeaderPagedFacetRule)>MaxWire) then Bad('finite civil old/new projected pair bound');
  ColumnsChanged:=ColumnsChanged or (I<>J) or not B1SameColumnFacet(Before.Columns[I],After.Columns[J]) or not OldP.Profile.MatchesColumns(NewP.Profile);
   OldP.Profile.DistinctValues.ValidateChoiceSuccessor(NewP.Profile.DistinctValues);
   OldP.Profile.PagedValues.ValidateChoiceSuccessor(NewP.Profile.PagedValues);
   ChoicesChanged:=ChoicesChanged or not OldP.Profile.MatchesChoices(NewP.Profile);
  FiltersChanged:=FiltersChanged or (OldP.Kind<>NewP.Kind) or (OldP.Summary<>NewP.Summary) or
   ((OldP.Kind=rifckExact) and not OldP.Criterion.Matches(NewP.Criterion));
  K:=B1CriterionIndex(Before,Before.Columns[I].Key);L:=B1CriterionIndex(After,After.Columns[J].Key);
  if (K<0)<>(L<0) then FiltersChanged:=True
  else if (K>=0) and not Before.Criteria[K].Matches(After.Criteria[L]) then FiltersChanged:=True
 end;
 for I:=0 to High(After.Columns) do if Before.ColumnIndex(After.Columns[I].Key)<0 then begin
  ColumnsChanged:=True;OldP:=Default(TRuneIntegratedFilterColumnProjection);NewP:=Default(TRuneIntegratedFilterColumnProjection);
  if (FiniteBytes>0)and(FiniteBytes+FiniteColumnOwnedBytes(After,AfterProfile,After.Columns[I].Key)>MaxWire)then Bad('finite civil prospective added column bound');
  NewP:=ProjectFilterUnchecked(After,AfterProfile,After.Columns[I].Key);FiltersChanged:=FiltersChanged or (NewP.Kind<>rifckAbsent);ChoicesChanged:=ChoicesChanged or NewP.Profile.DistinctValues.Present or NewP.Profile.PagedValues.Present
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
var I,K,L:Integer;OldP,NewP:TRuneIntegratedFilterColumnProjection;C,F,O,QChanged:Boolean;FiniteBytes:Int64;
begin
 FiniteBytes:=RuneIntegratedFiniteHeaderBytes(Before,BeforeProfile)+RuneIntegratedFiniteHeaderBytes(After,AfterProfile);
 if FiniteColumnOwnedBytes(Before,BeforeProfile,Action.Column)>0 then
  Inc(FiniteBytes,SizeOf(TRuneHeaderAction)+FiniteActionDynamicBytes(Action));
 if FiniteBytes>MaxWire then Bad('finite civil commit old/new/action bound');
 ValidateRuneIntegratedFilterAction(Action,Before,BeforeProfile);
 ValidateRuneIntegratedB1HeaderTransition(Before,After,BeforeProfile,AfterProfile);
 B1Facets(Before,After,BeforeProfile,AfterProfile,C,F,O,QChanged);
 if C or O or not F or (After.Stamp.Filters<=Before.Stamp.Filters) or (After.Stamp.Columns<>Before.Stamp.Columns) or
  (After.Stamp.Order<>Before.Stamp.Order) or (QChanged and (After.Stamp.Choices<=Before.Stamp.Choices)) then Bad('B1 unrelated committed facet');
 for I:=0 to High(Before.Columns) do begin
  OldP:=Default(TRuneIntegratedFilterColumnProjection);NewP:=Default(TRuneIntegratedFilterColumnProjection);
  if (FiniteBytes>0)and(FiniteBytes+FiniteColumnOwnedBytes(Before,BeforeProfile,Before.Columns[I].Key)+
   FiniteColumnOwnedBytes(After,AfterProfile,Before.Columns[I].Key)>MaxWire)then Bad('finite civil commit projected pair bound');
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
  ((Action.Criterion.Facet.Mode=rhfmMatchNone) or (Action.Criterion.PagedFacet.Mode=rhfmMatchNone)) and (After.SourceTotal<>0) then Bad('facet match-none logical result')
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
  not RuneIntegratedB1HeaderMatches(Before,After,BeforeProfile,AfterProfile) then Bad('B1 unchanged header/profile mismatch');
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
function PassiveIntegratedSnapshotJson(const Body:TRuneIntegratedBodyValue):string;
begin
 Result:=RuneTableCellDataJson(Body.Data,Default(TRuneTableKey),Default(TRuneTableKey),False);
 if Body.Presentation.Present then Result:=Bound(Copy(Result,1,Length(Result)-1)+',"presentation":'+Body.Presentation.ToJson+'}')
end;
function RuneIntegratedDetailResolveJson(const Token:TRuneIntegratedDetailLoadToken;
 const Header:TRuneHeaderSnapshot;const Body:TRuneIntegratedBodyValue):string;
begin
 ValidateRuneIntegratedDetailBody(Header,Body);
 Result:=DetailRequest('{"kind":"resolve","token":'+Token.ToJson+',"header":'+RuneIntegratedHeaderJson(Header)+',"snapshot":'+PassiveIntegratedSnapshotJson(Body)+'}')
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
 const RetainedProfile,FreshProfile:TRuneIntegratedFilterProfile;AdditionalFiniteOwnedBytes:Int64):Boolean;
begin
 if InlineB1 then Exit(RuneIntegratedB1OwnerContentCurrent(Retained,Fresh,RetainedProfile,FreshProfile,RetainedBody,FreshBody,AdditionalFiniteOwnedBytes));
 RetainedBody.ValidateFor(Retained);FreshBody.ValidateFor(Fresh);
 Result:=Retained.SameState(Fresh) and RetainedBody.SameContent(FreshBody)
end;

// C2 v1 is a detached passive lifecycle transport. Nothing in this unit
// mints a token, changes a native branch, calls a provider or grants input.
function C2ScopeValid(const S:TRuneIntegratedScope):Boolean;
begin Result:=S.Valid and DetailKeyValid(S.Root) end;
function C2ScopeEmpty(const S:TRuneIntegratedScope):Boolean;
begin Result:=(S.Root='')and(S.Lease=0)and(S.OwnerIncarnation=0)and(S.Attachment=0)and(S.DocumentGeneration=0)end;
function C2PairSource(const P:TRuneIntegratedPairStamp;Source:UInt64):Boolean;
begin Result:=P.Valid and(P.Body.SourceEpoch=Source) end;
function C2PairEmpty(const P:TRuneIntegratedPairStamp):Boolean;
begin Result:=(P.Header.Source=0)and(P.Header.Columns=0)and(P.Header.Filters=0)and(P.Header.Order=0)and(P.Header.Choices=0)and
 (P.Body.Version.Generation=0)and(P.Body.Version.Revision=0)and(P.Body.DataEpoch=0)and(P.Body.SourceEpoch=0)end;
function C2PathEmpty(const P:TRuneIntegratedDetailTreePath):Boolean;
begin Result:=(P.Count=0)and(P.Parts[0].MasterOccurrence='')and(P.Parts[0].Relation='')and(P.Parts[1].MasterOccurrence='')and(P.Parts[1].Relation='')end;
function C2BranchEmpty(const S:TRuneIntegratedDetailTreeBranchScope):Boolean;
begin Result:=C2ScopeEmpty(S.Root)and(S.Registry=0)and(S.Lease=0)and(S.SourceIncarnation=0)and C2PathEmpty(S.Path)end;
function C2TokenEmpty(const T:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=C2ScopeEmpty(T.Root)and(T.Registry=0)and(T.Nonce=0)and(T.Parent.Kind=ridtpkNone)and
 C2ScopeEmpty(T.Parent.Root)and C2BranchEmpty(T.Parent.Branch)and C2PairEmpty(T.ParentPair)and C2PathEmpty(T.Path)and(T.RelationRevision=0)end;
function C2PublicationEmpty(const P:TRuneIntegratedDetailTreePublication):Boolean;
begin Result:=(P.Serial=0)and C2TokenEmpty(P.Token)and C2BranchEmpty(P.Scope)and C2PairEmpty(P.Pair)end;
function C2TerminalEmpty(const T:TRuneIntegratedDetailTreeTerminal):Boolean;
begin Result:=(T.Serial=0)and(T.Kind=ridttkNone)and C2TokenEmpty(T.Token)and not T.HasPublication and not T.HasActual and
 C2PublicationEmpty(T.Publication)and C2PairEmpty(T.Actual)end;
function C2PendingEmpty(const P:TRuneIntegratedDetailTreePending):Boolean;
begin Result:=C2TokenEmpty(P.Token)and(P.Phase=ridtrpNone)and not P.Cancel and not P.HasPublication and C2PublicationEmpty(P.Publication)end;
function TRuneIntegratedDetailTreeOccurrence.Valid:Boolean;
begin Result:=DetailKeyValid(MasterOccurrence)and DetailKeyValid(Relation)end;
function TRuneIntegratedDetailTreeOccurrence.Matches(const Other:TRuneIntegratedDetailTreeOccurrence):Boolean;
begin Result:=Valid and Other.Valid and(MasterOccurrence=Other.MasterOccurrence)and(Relation=Other.Relation)end;
function TRuneIntegratedDetailTreePath.Valid:Boolean;
var I:Integer;
begin
 Result:=False;if (Count<1)or(Count>2)then Exit;
 for I:=0 to Count-1 do if not Parts[I].Valid then Exit;
 for I:=Count to 1 do if (Parts[I].MasterOccurrence<>'')or(Parts[I].Relation<>'')then Exit;
 Result:=True
end;
function TRuneIntegratedDetailTreePath.Matches(const Other:TRuneIntegratedDetailTreePath):Boolean;
var I:Integer;
begin Result:=False;if not Valid or not Other.Valid or(Count<>Other.Count)then Exit;
 for I:=0 to Count-1 do if not Parts[I].Matches(Other.Parts[I])then Exit;Result:=True end;
function TRuneIntegratedDetailTreePath.Extends(const Parent:TRuneIntegratedDetailTreePath):Boolean;
var I:Integer;
begin Result:=False;if not Valid or not Parent.Valid or(Count<=Parent.Count)then Exit;
 for I:=0 to Parent.Count-1 do if not Parts[I].Matches(Parent.Parts[I])then Exit;Result:=True end;
function TRuneIntegratedDetailTreePath.ToJson:string;
var I:Integer;
begin
 if not Valid then Bad('detail tree path');Result:='[';
 for I:=0 to Count-1 do begin if I<>0 then Result:=Result+',';
  Result:=Result+'{"master_occurrence":'+Q(Parts[I].MasterOccurrence)+',"relation":'+Q(Parts[I].Relation)+'}' end;
 Result:=Result+']'
end;
function TRuneIntegratedDetailTreeBranchScope.Valid:Boolean;
begin Result:=C2ScopeValid(Root)and(Registry>Root.Lease)and(Lease>Registry)and(SourceIncarnation>Root.OwnerIncarnation)and Path.Valid end;
function TRuneIntegratedDetailTreeBranchScope.Matches(const Other:TRuneIntegratedDetailTreeBranchScope):Boolean;
begin Result:=Valid and Other.Valid and Root.Matches(Other.Root)and(Registry=Other.Registry)and(Lease=Other.Lease)and
 (SourceIncarnation=Other.SourceIncarnation)and Path.Matches(Other.Path)end;
function TRuneIntegratedDetailTreeBranchScope.Under(const Parent:TRuneIntegratedDetailTreeBranchScope):Boolean;
begin Result:=Valid and Parent.Valid and Root.Matches(Parent.Root)and(Registry=Parent.Registry)and Path.Extends(Parent.Path)end;
function TRuneIntegratedDetailTreeBranchScope.ToJson:string;
begin if not Valid then Bad('detail tree branch scope');Result:='{"root":'+Root.ToJson+',"registry":'+U(Registry)+',"path":'+Path.ToJson+
 ',"lease":'+U(Lease)+',"source_incarnation":'+U(SourceIncarnation)+'}'end;
function TRuneIntegratedDetailTreeParent.Valid:Boolean;
begin
 case Kind of
 ridtpkRoot:Result:=C2ScopeValid(Root)and C2BranchEmpty(Branch);
 ridtpkBranch:Result:=Branch.Valid and C2ScopeEmpty(Root);
 else Result:=False end
end;
function TRuneIntegratedDetailTreeParent.Matches(const Other:TRuneIntegratedDetailTreeParent):Boolean;
begin Result:=Valid and Other.Valid and(Kind=Other.Kind)and
 (((Kind=ridtpkRoot)and Root.Matches(Other.Root))or((Kind=ridtpkBranch)and Branch.Matches(Other.Branch)))end;
function TRuneIntegratedDetailTreeParent.ToJson:string;
begin if not Valid then Bad('detail tree parent');if Kind=ridtpkRoot then Result:='{"kind":"root","scope":'+Root.ToJson+'}'
 else Result:='{"kind":"branch","scope":'+Branch.ToJson+'}'end;
function TRuneIntegratedDetailTreeToken.Valid:Boolean;
begin
 Result:=False;if not C2ScopeValid(Root)or(Registry<=Root.Lease)or(Nonce<=Registry)or(RelationRevision=0)or not Path.Valid or not Parent.Valid then Exit;
 case Parent.Kind of
 ridtpkRoot:Result:=(Path.Count=1)and Parent.Root.Matches(Root)and C2PairSource(ParentPair,Root.OwnerIncarnation);
 ridtpkBranch:Result:=(Path.Count=Parent.Branch.Path.Count+1)and Path.Extends(Parent.Branch.Path)and
  Parent.Branch.Root.Matches(Root)and(Parent.Branch.Registry=Registry)and(Parent.Branch.Lease<Nonce)and C2PairSource(ParentPair,Parent.Branch.SourceIncarnation)
 end
end;
function TRuneIntegratedDetailTreeToken.Matches(const Other:TRuneIntegratedDetailTreeToken):Boolean;
begin Result:=Valid and Other.Valid and Root.Matches(Other.Root)and(Registry=Other.Registry)and(Nonce=Other.Nonce)and Parent.Matches(Other.Parent)and
 ParentPair.Matches(Other.ParentPair)and Path.Matches(Other.Path)and(RelationRevision=Other.RelationRevision)end;
function TRuneIntegratedDetailTreeToken.MatchesRelation(const Relations:TRuneIntegratedDetailRelations):Boolean;
var R:TRuneIntegratedDetailRelation;Seen,Touched:Boolean;Keys:TDictionary<string,Boolean>;
begin
 Result:=False;if not Valid or(Length(Relations)>4096)then Exit;Seen:=False;Keys:=TDictionary<string,Boolean>.Create;
 try for R in Relations do begin if not R.Valid or Keys.ContainsKey(R.Occurrence)then Exit;Keys.Add(R.Occurrence,True);
  Touched:=R.Occurrence=Path.Parts[Path.Count-1].MasterOccurrence;
  if Touched then begin if(R.Slot<>Path.Parts[Path.Count-1].Relation)or(R.Revision<>RelationRevision)then Exit;Seen:=True end
 end;Result:=Seen finally Keys.Free end
end;
function TRuneIntegratedDetailTreeToken.ToJson:string;
begin if not Valid then Bad('detail tree token');Result:='{"root":'+Root.ToJson+',"registry":'+U(Registry)+',"nonce":'+U(Nonce)+
 ',"parent":'+Parent.ToJson+',"parent_pair":'+ParentPair.ToJson+',"path":'+Path.ToJson+',"relation_revision":'+U(RelationRevision)+'}'end;
function TRuneIntegratedDetailTreePublication.Valid:Boolean;
begin Result:=Token.Valid and Scope.Valid and(Serial=Scope.Lease)and(Serial>Token.Nonce)and Scope.Root.Matches(Token.Root)and
 (Scope.Registry=Token.Registry)and Scope.Path.Matches(Token.Path)and C2PairSource(Pair,Scope.SourceIncarnation)and
 ((Token.Parent.Kind=ridtpkRoot)or(Scope.SourceIncarnation>Token.Parent.Branch.SourceIncarnation))end;
function TRuneIntegratedDetailTreePublication.Matches(const Other:TRuneIntegratedDetailTreePublication):Boolean;
begin Result:=Valid and Other.Valid and(Serial=Other.Serial)and Token.Matches(Other.Token)and Scope.Matches(Other.Scope)and Pair.Matches(Other.Pair)end;
function TRuneIntegratedDetailTreePublication.ToJson:string;
begin if not Valid then Bad('detail tree publication');Result:='{"serial":'+U(Serial)+',"token":'+Token.ToJson+',"scope":'+Scope.ToJson+',"pair":'+Pair.ToJson+'}'end;
function TRuneIntegratedDetailTreeTerminal.Valid:Boolean;
var ExactPub:Boolean;
begin
 Result:=False;if not Token.Valid then Exit;
 if not HasPublication and not C2PublicationEmpty(Publication)then Exit;
 if not HasActual and not C2PairEmpty(Actual)then Exit;
 ExactPub:=HasPublication and Publication.Valid and Publication.Token.Matches(Token);
 case Kind of
 ridttkCancelled,ridttkRejected:Result:=(Serial=Token.Nonce)and not HasPublication and not HasActual;
 ridttkDiscarded:Result:=(Serial=Token.Nonce)and ExactPub and not HasActual;
 ridttkMounted:Result:=(Serial=Token.Nonce)and ExactPub and HasActual and Actual.Matches(Publication.Pair);
 ridttkCollapsed:Result:=ExactPub and(Serial>Publication.Serial)and HasActual and Actual.Matches(Publication.Pair)
 end
end;
function TRuneIntegratedDetailTreeTerminal.Floor:UInt64;
begin if not Valid then Bad('detail tree terminal floor');Result:=Serial;if HasPublication and(Publication.Serial>Result)then Result:=Publication.Serial end;
function TRuneIntegratedDetailTreeTerminal.Matches(const Other:TRuneIntegratedDetailTreeTerminal):Boolean;
begin Result:=Valid and Other.Valid and(Serial=Other.Serial)and Token.Matches(Other.Token)and(Kind=Other.Kind)and
 (HasPublication=Other.HasPublication)and(HasActual=Other.HasActual)and(not HasPublication or Publication.Matches(Other.Publication))and
 (not HasActual or Actual.Matches(Other.Actual))end;
function TRuneIntegratedDetailTreeTerminal.ToJson:string;
const Names:array[TRuneIntegratedDetailTreeTerminalKind]of string=('','cancelled','rejected','discarded','mounted','collapsed');
var P,A:string;
begin if not Valid then Bad('detail tree terminal');P:='null';A:='null';if HasPublication then P:=Publication.ToJson;if HasActual then A:=Actual.ToJson;
 Result:='{"serial":'+U(Serial)+',"token":'+Token.ToJson+',"kind":'+Q(Names[Kind])+',"publication":'+P+',"actual":'+A+'}'end;
function TRuneIntegratedDetailTreePending.Valid:Boolean;
begin
 Result:=False;if not Token.Valid then Exit;
 if not HasPublication and not C2PublicationEmpty(Publication)then Exit;
 case Phase of
 ridtrpIssued,ridtrpBorrowed:Result:=not HasPublication;
 ridtrpDelivered,ridtrpReturned:Result:=not Cancel and not HasPublication;
 ridtrpStaged:Result:=not Cancel and HasPublication and Publication.Valid and Publication.Token.Matches(Token)
 end
end;
function TRuneIntegratedDetailTreeMount.Valid:Boolean;
begin Result:=Publication.Valid and Actual.Matches(Publication.Pair)end;
function TRuneIntegratedDetailTreeMount.Matches(const Other:TRuneIntegratedDetailTreeMount):Boolean;
begin Result:=Valid and Other.Valid and Publication.Matches(Other.Publication)and Actual.Matches(Other.Actual)end;
function TRuneIntegratedDetailTreeState.MountIndex(const Branch:TRuneIntegratedDetailTreeBranchScope):Integer;
var I:Integer;
begin Result:=-1;if not Branch.Valid or(Length(Mounted)>4)then Exit;
 for I:=0 to High(Mounted)do if Mounted[I].Publication.Scope.Matches(Branch)then Exit(I)end;
function TRuneIntegratedDetailTreeState.TokenCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
var I:Integer;
begin
 Result:=False;if not Token.Valid or not Enabled or(Token.Registry<>Registry)or not Token.Root.Matches(Scope)then Exit;
 if Token.Parent.Kind=ridtpkRoot then Exit(Token.Parent.Root.Matches(Scope)and Token.ParentPair.Matches(Actual));
 I:=MountIndex(Token.Parent.Branch);Result:=(I>=0)and Mounted[I].Valid and Mounted[I].Actual.Matches(Token.ParentPair)
end;
function TRuneIntegratedDetailTreeState.Valid:Boolean;
var I,J:Integer;P,A:TRuneIntegratedDetailTreePublication;Found:Boolean;T:TRuneIntegratedDetailTreeTerminal;
begin
 Result:=False;if not C2ScopeValid(Scope)or not C2PairSource(Actual,Scope.OwnerIncarnation)or(Enabled<>(Registry<>0))or(Length(Mounted)>4)then Exit;
 if not HasPending and not C2PendingEmpty(Pending)then Exit;
 if not HasTerminal and not C2TerminalEmpty(Terminal)then Exit;
 if not HasLastAck and not C2TerminalEmpty(LastAck)then Exit;
 if HasLastAck then begin if not LastAck.Valid or not LastAck.Token.Root.Matches(Scope)then Exit;
  if Enabled and((LastAck.Token.Registry>Registry)or((LastAck.Token.Registry<Registry)and(LastAck.Floor>=Registry)))then Exit end;
 if not Enabled then Exit(not HasPending and(Length(Mounted)=0)and not HasTerminal);
 if (Registry<=Scope.Lease)or(HasPending and HasTerminal)then Exit;
 for I:=0 to High(Mounted)do begin
  P:=Mounted[I].Publication;if not Mounted[I].Valid or not TokenCurrent(P.Token)then Exit;
  for J:=0 to I-1 do begin A:=Mounted[J].Publication;
   if (A.Scope.Lease=P.Scope.Lease)or(A.Scope.SourceIncarnation=P.Scope.SourceIncarnation)or A.Scope.Path.Matches(P.Scope.Path)then Exit end;
  if I>0 then begin A:=Mounted[I-1].Publication;if(A.Serial>=P.Token.Nonce)or(A.Scope.SourceIncarnation>=P.Scope.SourceIncarnation)then Exit end
 end;
 if HasPending then begin
  if not Pending.Valid or not TokenCurrent(Pending.Token)or(Length(Mounted)>=4)or(HasLastAck and(LastAck.Floor>=Pending.Token.Nonce))then Exit;
  for I:=0 to High(Mounted)do begin A:=Mounted[I].Publication;
   if A.Scope.Path.Matches(Pending.Token.Path)or(A.Serial>=Pending.Token.Nonce)then Exit;
   if Pending.HasPublication then begin P:=Pending.Publication;
    if(A.Scope.Lease=P.Scope.Lease)or(A.Scope.SourceIncarnation>=P.Scope.SourceIncarnation)then Exit end
  end
 end;
 if HasTerminal then begin
  T:=Terminal;if not T.Valid or not TokenCurrent(T.Token)or(HasLastAck and(LastAck.Floor>=T.Serial))then Exit;
  Found:=False;
  for I:=0 to High(Mounted)do begin A:=Mounted[I].Publication;
   if T.Kind=ridttkMounted then begin
    if A.Matches(T.Publication)and Mounted[I].Actual.Matches(T.Actual)then Found:=True
    else if(A.Serial>=T.Serial)or(A.Scope.SourceIncarnation>=T.Publication.Scope.SourceIncarnation)then Exit
   end else begin
    if A.Scope.Path.Matches(T.Token.Path)or(A.Serial>=T.Serial)then Exit;
    if(T.Kind=ridttkDiscarded)and(A.Scope.SourceIncarnation>=T.Publication.Scope.SourceIncarnation)then Exit
   end
  end;
  if(T.Kind=ridttkMounted)and not Found then Exit
 end;
 Result:=True
end;
function TRuneIntegratedDetailTreeState.MatchesBinding(const Root:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
begin Result:=Valid and Scope.Matches(Root)and Actual.Matches(Pair)end;
function TRuneIntegratedDetailTreeState.Acknowledged(const Identity:TRuneIntegratedDetailTreeTerminal):Boolean;
begin Result:=Valid and Identity.Valid and HasLastAck and LastAck.Matches(Identity)end;
function C2SameRelations(const A,B:TRuneIntegratedDetailRelations):Boolean;
var I:Integer;
begin Result:=False;if Length(A)<>Length(B)then Exit;for I:=0 to High(A)do if not A[I].Matches(B[I])then Exit;Result:=True end;
procedure C2ValidateRelations(const Relations:TRuneIntegratedDetailRelations);
var R:TRuneIntegratedDetailRelation;Seen:TDictionary<string,Boolean>;
begin
 if Length(Relations)>4096 then Bad('detail tree relation cap');Seen:=TDictionary<string,Boolean>.Create;
 try for R in Relations do begin if not R.Valid or Seen.ContainsKey(R.Occurrence)then Bad('detail tree relation identity');Seen.Add(R.Occurrence,True)end
 finally Seen.Free end
end;
procedure ValidateRuneIntegratedDetailTreeDetached(const Token:TRuneIntegratedDetailTreeToken;const Header:TRuneHeaderSnapshot;
 const Body:TRuneIntegratedBodyValue;const Relations:TRuneIntegratedDetailRelations);
begin
 if not Token.Valid or((Token.Path.Count=2)and(Length(Relations)<>0))then Bad('detail tree detached path');
 ValidateRuneIntegratedDetailBody(Header,Body);ValidateRuneIntegratedDetailRelations(Relations,Body)
end;
function TRuneIntegratedDetailTreeChild.MatchesResolved(const Token:TRuneIntegratedDetailTreeToken;const ExpectedHeader:TRuneHeaderSnapshot;
 const ExpectedBody:TRuneIntegratedBodyValue;const ExpectedRelations:TRuneIntegratedDetailRelations):Boolean;
begin
 ValidateRuneIntegratedDetailTreeDetached(Token,ExpectedHeader,ExpectedBody,ExpectedRelations);
 ValidateRuneIntegratedDetailTreeDetached(Publication.Token,Header,Body,Relations);
 Result:=Publication.Valid and Publication.Token.Matches(Token)and Actual.Matches(Publication.Pair)and Actual.Header.Matches(Header.Stamp)and
 Actual.Header.Matches(ExpectedHeader.Stamp)and(RuneIntegratedHeaderJson(Header)=RuneIntegratedHeaderJson(ExpectedHeader))and
 Body.SameContent(ExpectedBody)and C2SameRelations(Relations,ExpectedRelations)
end;
function C2ReadPath(N:TRuneJsonValue):TRuneIntegratedDetailTreePath;
var I:Integer;V:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedDetailTreePath);Shape(N,jkArray);if (N.Count<1)or(N.Count>2)then Bad('detail tree path bound');Result.Count:=N.Count;
 for I:=0 to N.Count-1 do begin V:=N.Child(I);Shape(V,jkObject,2);Result.Parts[I].MasterOccurrence:=Text(V,'master_occurrence');Result.Parts[I].Relation:=Text(V,'relation')end;
 if not Result.Valid then Bad('detail tree path identity')
end;
function C2ReadBranch(N:TRuneJsonValue):TRuneIntegratedDetailTreeBranchScope;
begin
 Result:=Default(TRuneIntegratedDetailTreeBranchScope);Shape(N,jkObject,5);Result.Root:=ReadScope(Field(N,'root'));
 Result.Registry:=ReadUInt(N,'registry');Result.Path:=C2ReadPath(Field(N,'path'));Result.Lease:=ReadUInt(N,'lease');Result.SourceIncarnation:=ReadUInt(N,'source_incarnation');
 if not Result.Valid then Bad('detail tree branch identity')
end;
function C2ReadParent(N:TRuneJsonValue):TRuneIntegratedDetailTreeParent;
var K:string;
begin
 Result:=Default(TRuneIntegratedDetailTreeParent);Shape(N,jkObject,2);K:=Text(N,'kind');
 if K='root' then begin Result.Kind:=ridtpkRoot;Result.Root:=ReadScope(Field(N,'scope'))end
 else if K='branch' then begin Result.Kind:=ridtpkBranch;Result.Branch:=C2ReadBranch(Field(N,'scope'))end
 else Bad('detail tree parent kind');if not Result.Valid then Bad('detail tree parent identity')
end;
function ReadRuneIntegratedDetailTreeTokenValue(N:TRuneJsonValue):TRuneIntegratedDetailTreeToken;
begin
 Result:=Default(TRuneIntegratedDetailTreeToken);Shape(N,jkObject,7);Result.Root:=ReadScope(Field(N,'root'));Result.Registry:=ReadUInt(N,'registry');
 Result.Nonce:=ReadUInt(N,'nonce');Result.Parent:=C2ReadParent(Field(N,'parent'));Result.ParentPair:=ReadPair(Field(N,'parent_pair'));
 Result.Path:=C2ReadPath(Field(N,'path'));Result.RelationRevision:=ReadUInt(N,'relation_revision');if not Result.Valid then Bad('detail tree token identity')
end;
function ReadRuneIntegratedDetailTreeToken(const Json:string):TRuneIntegratedDetailTreeToken;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadRuneIntegratedDetailTreeTokenValue(D.Root)finally D.Free end end;
function C2ReadPublication(N:TRuneJsonValue):TRuneIntegratedDetailTreePublication;
begin Result:=Default(TRuneIntegratedDetailTreePublication);Shape(N,jkObject,4);Result.Serial:=ReadUInt(N,'serial');Result.Token:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'));
 Result.Scope:=C2ReadBranch(Field(N,'scope'));Result.Pair:=ReadPair(Field(N,'pair'));if not Result.Valid then Bad('detail tree publication identity')end;
function ReadRuneIntegratedDetailTreeTerminalValue(N:TRuneJsonValue):TRuneIntegratedDetailTreeTerminal;
var K:string;V:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedDetailTreeTerminal);Shape(N,jkObject,5);Result.Serial:=ReadUInt(N,'serial');Result.Token:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'));K:=Text(N,'kind');
 if K='cancelled'then Result.Kind:=ridttkCancelled else if K='rejected'then Result.Kind:=ridttkRejected else if K='discarded'then Result.Kind:=ridttkDiscarded
 else if K='mounted'then Result.Kind:=ridttkMounted else if K='collapsed'then Result.Kind:=ridttkCollapsed else Bad('detail tree terminal kind');
 V:=Field(N,'publication');Result.HasPublication:=V.Kind<>jkNull;if Result.HasPublication then Result.Publication:=C2ReadPublication(V);
 V:=Field(N,'actual');Result.HasActual:=V.Kind<>jkNull;if Result.HasActual then Result.Actual:=ReadPair(V);
 if not Result.Valid then Bad('detail tree terminal identity')
end;
function ReadRuneIntegratedDetailTreeTerminal(const Json:string):TRuneIntegratedDetailTreeTerminal;
var D:TRuneBindingJson;
begin D:=TRuneBindingJson.Create(Bound(Json));try Result:=ReadRuneIntegratedDetailTreeTerminalValue(D.Root)finally D.Free end end;
function C2ReadPending(N:TRuneJsonValue):TRuneIntegratedDetailTreePending;
var K:string;V:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedDetailTreePending);Shape(N,jkObject,4);Result.Token:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'));K:=Text(N,'phase');
 if K='issued'then Result.Phase:=ridtrpIssued else if K='delivered'then Result.Phase:=ridtrpDelivered else if K='borrowed'then Result.Phase:=ridtrpBorrowed
 else if K='returned'then Result.Phase:=ridtrpReturned else if K='staged'then Result.Phase:=ridtrpStaged else Bad('detail tree pending phase');
 Result.Cancel:=Flag(N,'cancel');V:=Field(N,'publication');Result.HasPublication:=V.Kind<>jkNull;if Result.HasPublication then Result.Publication:=C2ReadPublication(V);
 if not Result.Valid then Bad('detail tree pending identity')
end;
function ReadRuneIntegratedDetailTreeState(const Json:string):TRuneIntegratedDetailTreeState;
var D:TRuneBindingJson;N,V,A:TRuneJsonValue;I:Integer;
begin
 Result:=Default(TRuneIntegratedDetailTreeState);D:=TRuneBindingJson.Create(Bound(Json));try
 N:=D.Root;Shape(N,jkObject,9);if ReadUInt(N,'version')<>1 then Bad('detail tree version');
 Result.Scope:=ReadScope(Field(N,'scope'));Result.Actual:=ReadPair(Field(N,'actual'));Result.Enabled:=Flag(N,'enabled');
 V:=Field(N,'registry');if V.Kind<>jkNull then Result.Registry:=ReadUInt(N,'registry');
 V:=Field(N,'pending');Result.HasPending:=V.Kind<>jkNull;if Result.HasPending then Result.Pending:=C2ReadPending(V);
 A:=Field(N,'mounted');Shape(A,jkArray);if A.Count>4 then Bad('detail tree mount cap');SetLength(Result.Mounted,A.Count);
 for I:=0 to A.Count-1 do begin V:=A.Child(I);Shape(V,jkObject,2);Result.Mounted[I].Publication:=C2ReadPublication(Field(V,'publication'));Result.Mounted[I].Actual:=ReadPair(Field(V,'actual'))end;
 V:=Field(N,'terminal');Result.HasTerminal:=V.Kind<>jkNull;if Result.HasTerminal then Result.Terminal:=ReadRuneIntegratedDetailTreeTerminalValue(V);
 V:=Field(N,'last_ack');Result.HasLastAck:=V.Kind<>jkNull;if Result.HasLastAck then Result.LastAck:=ReadRuneIntegratedDetailTreeTerminalValue(V);
 if not Result.Valid then Bad('detail tree state identity')
 finally D.Free end
end;
function C2ReadRelations(N:TRuneJsonValue):TRuneIntegratedDetailRelations;
var I:Integer;V:TRuneJsonValue;
begin
 Result:=nil;Shape(N,jkArray);if N.Count>4096 then Bad('detail tree relation cap');SetLength(Result,N.Count);
 for I:=0 to N.Count-1 do begin V:=N.Child(I);Shape(V,jkObject,3);Result[I].Occurrence:=Text(V,'occurrence');Result[I].Slot:=Text(V,'slot');Result[I].Revision:=ReadUInt(V,'revision')end;
 C2ValidateRelations(Result)
end;
function C2RelationsJson(const Relations:TRuneIntegratedDetailRelations):string;
var J:TRuneJsonBuilder;I:Integer;R:TRuneIntegratedDetailRelation;
begin
 C2ValidateRelations(Relations);J:=TRuneJsonBuilder.Create;try J.Append('[');for I:=0 to High(Relations)do begin if I>0 then J.Append(',');R:=Relations[I];
  J.Append('{"occurrence":'+Q(R.Occurrence)+',"slot":'+Q(R.Slot)+',"revision":'+U(R.Revision)+'}')end;
 J.Append(']');Result:=J.Value finally J.Free end
end;
function ReadRuneIntegratedDetailTreeChild(const Json:string):TRuneIntegratedDetailTreeChild;
var D:TRuneBindingJson;N:TRuneJsonValue;
begin
 Result:=Default(TRuneIntegratedDetailTreeChild);D:=TRuneBindingJson.Create(Bound(Json));try
 N:=D.Root;Shape(N,jkObject,7);if ReadUInt(N,'version')<>1 then Bad('detail tree version');
 Result.Publication:=C2ReadPublication(Field(N,'publication'));Result.Actual:=ReadPair(Field(N,'actual'));Result.Adopted:=Flag(N,'adopted');
 Result.Header:=ReadProjectedHeader(Field(N,'header'));Result.Body:=ReadPassiveIntegratedSnapshot(Field(N,'snapshot'));Result.Relations:=C2ReadRelations(Field(N,'relations'));
 if not Result.Actual.Matches(Result.Publication.Pair)or not Result.Actual.Header.Matches(Result.Header.Stamp)then Bad('detail tree child pair');
 ValidateRuneIntegratedDetailTreeDetached(Result.Publication.Token,Result.Header,Result.Body,Result.Relations)
 finally D.Free end
end;
function C2PairSuccessor(const Before,After:TRuneIntegratedPairStamp):Boolean;
begin Result:=Before.Valid and After.Valid and After.Body.SuccessorOf(Before.Body)and(After.Header.Source=Before.Header.Source)and
 (After.Header.Columns>=Before.Header.Columns)and(After.Header.Filters>=Before.Header.Filters)and(After.Header.Order>=Before.Header.Order)and(After.Header.Choices>=Before.Header.Choices)end;
procedure TRuneIntegratedDetailTreeRequest.Validate;
begin
 case Kind of
 ridtrokEnable:begin if not C2ScopeValid(Scope)or not C2PairSource(Expected,Scope.OwnerIncarnation)then Bad('detail tree enable pair');C2ValidateRelations(Relations)end;
 ridtrokRebind:begin if not C2ScopeValid(Scope)or(Registry<=Scope.Lease)or not C2PairSource(Expected,Scope.OwnerIncarnation)or not C2PairSuccessor(Expected,Actual)then Bad('detail tree rebind pair');C2ValidateRelations(Relations)end;
 ridtrokState:if not C2ScopeValid(Scope)then Bad('detail tree state scope');
 ridtrokChild,ridtrokBeginRead,ridtrokReturned,ridtrokReject,ridtrokCancel:if not Token.Valid then Bad('detail tree request token');
 ridtrokResolve:ValidateRuneIntegratedDetailTreeDetached(Token,Header,Body,Relations);
 ridtrokAdopt,ridtrokDiscard:if not Publication.Valid then Bad('detail tree request publication');
 ridtrokCollapse:if not Publication.Valid or not Branch.Matches(Publication.Scope)or not Expected.Matches(Publication.Pair)then Bad('detail tree collapse pair');
 ridtrokDisable:if not C2ScopeValid(Scope)or(Registry<=Scope.Lease)then Bad('detail tree disable registry');
 ridtrokAck:if not Terminal.Valid then Bad('detail tree ACK identity');
 else Bad('detail tree request kind')end
end;
function TRuneIntegratedDetailTreeRequest.ReadOnly:Boolean;
begin Result:=Kind in[ridtrokState,ridtrokChild]end;
function TRuneIntegratedDetailTreeRequest.RootScope:TRuneIntegratedScope;
begin
 Validate;case Kind of
 ridtrokEnable,ridtrokRebind,ridtrokState,ridtrokDisable:Result:=Scope;
 ridtrokChild,ridtrokBeginRead,ridtrokReturned,ridtrokResolve,ridtrokReject,ridtrokCancel:Result:=Token.Root;
 ridtrokAdopt,ridtrokDiscard,ridtrokCollapse:Result:=Publication.Token.Root;
 ridtrokAck:Result:=Terminal.Token.Root;
 else Result:=Default(TRuneIntegratedScope)end
end;
function TRuneIntegratedDetailTreeRequest.ToJson:string;
const Names:array[TRuneIntegratedDetailTreeRequestKind]of string=('','enable','rebind','state','child','begin_read','returned','resolve','reject','cancel','adopt','discard','collapse','disable','ack');
var S:string;
begin
 Validate;S:='{"op":"detail_tree","detail_tree":{"version":1,"kind":'+Q(Names[Kind]);
 case Kind of
 ridtrokEnable:S:=S+',"scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+',"relations":'+C2RelationsJson(Relations);
 ridtrokRebind:S:=S+',"scope":'+Scope.ToJson+',"registry":'+U(Registry)+',"expected":'+Expected.ToJson+',"actual":'+Actual.ToJson+',"relations":'+C2RelationsJson(Relations);
 ridtrokState:S:=S+',"scope":'+Scope.ToJson;
 ridtrokChild,ridtrokBeginRead,ridtrokReturned,ridtrokReject,ridtrokCancel:S:=S+',"token":'+Token.ToJson;
 ridtrokResolve:S:=S+',"token":'+Token.ToJson+',"header":'+RuneIntegratedHeaderJson(Header)+',"snapshot":'+PassiveIntegratedSnapshotJson(Body)+',"relations":'+C2RelationsJson(Relations);
 ridtrokAdopt,ridtrokDiscard:S:=S+',"publication":'+Publication.ToJson;
 ridtrokCollapse:S:=S+',"branch":'+Branch.ToJson+',"expected":'+Expected.ToJson+',"publication":'+Publication.ToJson;
 ridtrokDisable:S:=S+',"scope":'+Scope.ToJson+',"registry":'+U(Registry);
 ridtrokAck:S:=S+',"terminal":'+Terminal.ToJson;
 end;Result:=Bound(S+'}}')
end;
function ReadRuneIntegratedDetailTreeRequest(const Json:string):TRuneIntegratedDetailTreeRequest;
var D:TRuneBindingJson;N,R:TRuneJsonValue;K:string;
begin
 Result:=Default(TRuneIntegratedDetailTreeRequest);D:=TRuneBindingJson.Create(Bound(Json));try
 R:=D.Root;Shape(R,jkObject,2);if Text(R,'op')<>'detail_tree'then Bad('detail tree envelope');N:=Field(R,'detail_tree');Shape(N,jkObject);
 if ReadUInt(N,'version')<>1 then Bad('detail tree version');K:=Text(N,'kind');
 if K='enable'then begin Shape(N,jkObject,5);Result.Kind:=ridtrokEnable;Result.Scope:=ReadScope(Field(N,'scope'));Result.Expected:=ReadPair(Field(N,'expected'));Result.Relations:=C2ReadRelations(Field(N,'relations'))end
 else if K='rebind'then begin Shape(N,jkObject,7);Result.Kind:=ridtrokRebind;Result.Scope:=ReadScope(Field(N,'scope'));Result.Registry:=ReadUInt(N,'registry');Result.Expected:=ReadPair(Field(N,'expected'));Result.Actual:=ReadPair(Field(N,'actual'));Result.Relations:=C2ReadRelations(Field(N,'relations'))end
 else if K='state'then begin Shape(N,jkObject,3);Result.Kind:=ridtrokState;Result.Scope:=ReadScope(Field(N,'scope'))end
 else if(K='child')or(K='begin_read')or(K='returned')or(K='reject')or(K='cancel')then begin Shape(N,jkObject,3);
  if K='child'then Result.Kind:=ridtrokChild else if K='begin_read'then Result.Kind:=ridtrokBeginRead else if K='returned'then Result.Kind:=ridtrokReturned else if K='reject'then Result.Kind:=ridtrokReject else Result.Kind:=ridtrokCancel;
  Result.Token:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'))end
 else if K='resolve'then begin Shape(N,jkObject,6);Result.Kind:=ridtrokResolve;Result.Token:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'));
  Result.Header:=ReadProjectedHeader(Field(N,'header'));Result.Body:=ReadPassiveIntegratedSnapshot(Field(N,'snapshot'));Result.Relations:=C2ReadRelations(Field(N,'relations'))end
 else if(K='adopt')or(K='discard')then begin Shape(N,jkObject,3);if K='adopt'then Result.Kind:=ridtrokAdopt else Result.Kind:=ridtrokDiscard;Result.Publication:=C2ReadPublication(Field(N,'publication'))end
 else if K='collapse'then begin Shape(N,jkObject,5);Result.Kind:=ridtrokCollapse;Result.Branch:=C2ReadBranch(Field(N,'branch'));Result.Expected:=ReadPair(Field(N,'expected'));Result.Publication:=C2ReadPublication(Field(N,'publication'))end
 else if K='disable'then begin Shape(N,jkObject,4);Result.Kind:=ridtrokDisable;Result.Scope:=ReadScope(Field(N,'scope'));Result.Registry:=ReadUInt(N,'registry')end
 else if K='ack'then begin Shape(N,jkObject,3);Result.Kind:=ridtrokAck;Result.Terminal:=ReadRuneIntegratedDetailTreeTerminalValue(Field(N,'terminal'))end
 else Bad('detail tree request kind');Result.Validate
 finally D.Free end
end;
function TRuneDetailTreeV2Witness.Valid:Boolean;
begin Result:=(InstanceId<>0)and(Lifetime<>0)and(Revision<>0)end;
function TRuneDetailTreeV2Witness.SameLifetime(const Other:TRuneDetailTreeV2Witness):Boolean;
begin Result:=Valid and Other.Valid and(InstanceId=Other.InstanceId)and(Lifetime=Other.Lifetime)end;
function TRuneDetailTreeV2Witness.Matches(const Other:TRuneDetailTreeV2Witness):Boolean;
begin Result:=SameLifetime(Other)and(Revision=Other.Revision)end;
function TRuneDetailTreeV2Witness.Advances(const Other:TRuneDetailTreeV2Witness):Boolean;
begin
 Result:=SameLifetime(Other)and(Other.Revision<High(UInt64));
 if Result then Result:=Revision=Other.Revision+1
end;
function TRuneDetailTreeV2Witness.ToJson:string;
begin if not Valid then Bad('C2 V2 provider witness');Result:='{"instance":'+U(InstanceId)+',"lifetime":'+U(Lifetime)+',"revision":'+U(Revision)+'}'end;
function V2TargetEmpty(const T:TRuneIntegratedBodyTarget):Boolean;
begin Result:=(T.Kind=ribtNone)and not T.Row.Valid and not T.Column.Valid end;
function TRuneDetailTreeV2View.ValidFor(const Body:TRuneIntegratedBodyValue):Boolean;
begin
 Result:=False;
 if not Interactive then Exit((Mode=ribsmNone)and not ClearAllowed and not HasTarget and(SelectionEpoch=0)and V2TargetEmpty(Target));
 if(SelectionEpoch=0)or((Mode=ribsmNone)and ClearAllowed)then Exit;
 if not HasTarget then Exit(V2TargetEmpty(Target));
 Result:=Target.Displayed(Body)and(((Mode=ribsmRow)and(Target.Kind=ribtRow))or((Mode=ribsmCell)and(Target.Kind=ribtCell)))
end;
function TRuneDetailTreeV2View.SamePolicy(const Other:TRuneDetailTreeV2View):Boolean;
begin Result:=(Interactive=Other.Interactive)and(Mode=Other.Mode)and(ClearAllowed=Other.ClearAllowed)end;
function TRuneDetailTreeV2View.Matches(const Other:TRuneDetailTreeV2View):Boolean;
begin Result:=SamePolicy(Other)and(SelectionEpoch=Other.SelectionEpoch)and(HasTarget=Other.HasTarget)and
 ((HasTarget and Target.Matches(Other.Target))or(not HasTarget and V2TargetEmpty(Target)and V2TargetEmpty(Other.Target)))end;
function TRuneDetailTreeV2View.ToJson:string;
const Modes:array[TRuneIntegratedBodySelectionMode]of string=('none','row','cell');
var S:string;
begin
 if not Interactive then begin if (Mode<>ribsmNone)or ClearAllowed or HasTarget or(SelectionEpoch<>0)or not V2TargetEmpty(Target)then Bad('C2 V2 passive view');Exit('{"kind":"passive"}')end;
 if(SelectionEpoch=0)or((Mode=ribsmNone)and ClearAllowed)then Bad('C2 V2 selection policy');
 S:='null';if HasTarget then begin if not(((Mode=ribsmRow)and(Target.Kind=ribtRow))or((Mode=ribsmCell)and(Target.Kind=ribtCell)))then Bad('C2 V2 selection mode');S:=Target.ToJson end
 else if not V2TargetEmpty(Target)then Bad('C2 V2 absent target');
 Result:='{"kind":"interactive","selection_mode":'+Q(Modes[Mode])+',"clear_selection":'+B(ClearAllowed)+',"selection":{"epoch":'+U(SelectionEpoch)+',"target":'+S+'}}'
end;
function TRuneDetailTreeV2Action.Valid:Boolean;
begin
 case Kind of
 rdv2akSelect:Result:=Target.Valid;
 rdv2akClearSelection:Result:=V2TargetEmpty(Target);
 else Result:=False end
end;
function TRuneDetailTreeV2Action.Matches(const Other:TRuneDetailTreeV2Action):Boolean;
begin Result:=Valid and Other.Valid and(Kind=Other.Kind)and((Kind=rdv2akClearSelection)or Target.Matches(Other.Target))end;
function TRuneDetailTreeV2Action.ToJson:string;
begin
 if not Valid then Bad('C2 V2 selection action');
 if Kind=rdv2akSelect then Result:='{"kind":"select","target":'+Target.ToJson+'}'else Result:='{"kind":"clear_selection"}'
end;
function V2PairProgress(const Before,After:TRuneIntegratedPairStamp):Boolean;
begin
 Result:=Before.Valid and After.Valid and After.Header.Matches(Before.Header)and
 (After.Body.Version.Generation=Before.Body.Version.Generation)and(After.Body.SourceEpoch=Before.Body.SourceEpoch)and
 (After.Body.Version.Revision>=Before.Body.Version.Revision)and(After.Body.DataEpoch>=Before.Body.DataEpoch);
 if Result then Result:=(After.Body.Version.Revision-Before.Body.Version.Revision)=(After.Body.DataEpoch-Before.Body.DataEpoch)
end;
function TRuneDetailTreeV2Receipt.Valid:Boolean;
begin Result:=Mount.Valid and Branch.Valid and Root.Matches(Branch.Root)and Branch.Matches(Mount.Scope)and
 (Registry=Branch.Registry)and(Serial>Mount.Serial)and(Serial>Registry)and C2PairSource(Expected,Branch.SourceIncarnation)and
 V2PairProgress(Mount.Pair,Expected)and Action.Valid end;
function TRuneDetailTreeV2Receipt.CommittedPair(const Actual:TRuneIntegratedPairStamp):Boolean;
begin Result:=Valid and C2PairSource(Actual,Branch.SourceIncarnation)and V2PairProgress(Mount.Pair,Actual)and
 Actual.Header.Matches(Expected.Header)and Actual.Body.SuccessorOf(Expected.Body)end;
function TRuneDetailTreeV2Receipt.Matches(const Other:TRuneDetailTreeV2Receipt):Boolean;
begin Result:=Valid and Other.Valid and(Serial=Other.Serial)and(Registry=Other.Registry)and Root.Matches(Other.Root)and
 Branch.Matches(Other.Branch)and Mount.Matches(Other.Mount)and Expected.Matches(Other.Expected)and Action.Matches(Other.Action)end;
function TRuneDetailTreeV2Receipt.ToJson:string;
begin if not Valid then Bad('C2 V2 leaf receipt');Result:=Bound('{"serial":'+U(Serial)+',"root":'+Root.ToJson+',"registry":'+U(Registry)+
 ',"branch":'+Branch.ToJson+',"mount":'+Mount.ToJson+',"expected":'+Expected.ToJson+',"action":'+Action.ToJson+'}')end;
function TRuneDetailTreeV2Snapshot.Clone:TRuneDetailTreeV2Snapshot;
begin Result:=Self;Result.Header:=Header.Clone;Result.Body:=Body.Clone;Result.Relations:=Copy(Relations)end;
procedure TRuneDetailTreeV2Snapshot.Validate(const Token:TRuneIntegratedDetailTreeToken);
begin
 ValidateRuneIntegratedDetailTreeDetached(Token,Header,Body,Relations);
 if not Witness.Valid or not View.ValidFor(Body)then Bad('C2 V2 detached provider/view')
end;
function TRuneDetailTreeV2Snapshot.SamePayload(const Other:TRuneDetailTreeV2Snapshot):Boolean;
begin Result:=Header.SameState(Other.Header)and Body.SameContent(Other.Body)and C2SameRelations(Relations,Other.Relations)and View.Matches(Other.View)end;
function TRuneDetailTreeV2Snapshot.Matches(const Other:TRuneDetailTreeV2Snapshot):Boolean;
begin Result:=Witness.Matches(Other.Witness)and SamePayload(Other)end;
function TRuneDetailTreeV2Snapshot.Accepts(const Receipt:TRuneDetailTreeV2Receipt):Boolean;
begin
 Result:=False;if not Receipt.Valid then Exit;
 Validate(Receipt.Mount.Token);
 if not View.Interactive or not Header.Stamp.Matches(Receipt.Expected.Header)or(Witness.Revision=High(UInt64))or
  (View.SelectionEpoch=High(UInt64))or(Receipt.Expected.Body.Version.Revision=High(UInt64))or(Receipt.Expected.Body.DataEpoch=High(UInt64))then Exit;
 if Receipt.Action.Kind=rdv2akClearSelection then Exit(View.ClearAllowed and View.HasTarget);
 Result:=Receipt.Action.Target.Displayed(Body)and
 (((View.Mode=ribsmRow)and(Receipt.Action.Target.Kind=ribtRow))or((View.Mode=ribsmCell)and(Receipt.Action.Target.Kind=ribtCell)))and
 (not View.HasTarget or not Receipt.Action.Target.Matches(View.Target))
end;
function TRuneDetailTreeV2Snapshot.ExactCommit(const Receipt:TRuneDetailTreeV2Receipt;const After:TRuneDetailTreeV2Snapshot):Boolean;
begin
 Result:=False;if not Accepts(Receipt)then Exit;After.Validate(Receipt.Mount.Token);
 if not After.Witness.Advances(Witness)or not Header.SameState(After.Header)or not Body.SameContent(After.Body)or
 not C2SameRelations(Relations,After.Relations)or not View.SamePolicy(After.View)or(View.SelectionEpoch=High(UInt64))then Exit;
 if After.View.SelectionEpoch<>View.SelectionEpoch+1 then Exit;
 if Receipt.Action.Kind=rdv2akClearSelection then Result:=not After.View.HasTarget
 else Result:=After.View.HasTarget and After.View.Target.Matches(Receipt.Action.Target)
end;
function TRuneDetailTreeV2Snapshot.ToFieldsJson(const Token:TRuneIntegratedDetailTreeToken):string;
begin
 Validate(Token);Result:='"header":'+RuneIntegratedHeaderJson(Header)+',"snapshot":'+PassiveIntegratedSnapshotJson(Body)+
 ',"relations":'+C2RelationsJson(Relations)+',"leaf_view":'+View.ToJson
end;
function TRuneDetailTreeV2Terminal.Valid:Boolean;
begin Result:=Receipt.Valid and(((Outcome=rdv2oCommitted)and Receipt.CommittedPair(Actual))or
 ((Outcome in[rdv2oRejected,rdv2oCancelled])and Actual.Matches(Receipt.Expected)))end;
function TRuneDetailTreeV2Terminal.Matches(const Other:TRuneDetailTreeV2Terminal):Boolean;
begin Result:=Valid and Other.Valid and Receipt.Matches(Other.Receipt)and(Outcome=Other.Outcome)and Actual.Matches(Other.Actual)end;
function TRuneDetailTreeV2Terminal.ToJson:string;
const Names:array[TRuneDetailTreeV2Outcome]of string=('','committed','rejected','cancelled');
begin if not Valid then Bad('C2 V2 terminal');Result:='{"receipt":'+Receipt.ToJson+',"outcome":'+Q(Names[Outcome])+',"actual":'+Actual.ToJson+'}'end;
function TRuneDetailTreeV2LeafState.Valid:Boolean;
var Outcome:TRuneDetailTreeV2Outcome;
begin
 Result:=False;if not Receipt.Valid or not Witness.Valid then Exit;
 if Phase<>rdv2pNone then begin
  if HasTerminal or HasLastAck then Exit;
  case Phase of
   rdv2pIssued,rdv2pDelivered:Result:=(BorrowId=0)and not HasEffect and not Returned;
   rdv2pBorrowed:Result:=(BorrowId<>0)and not Returned and(not HasEffect or(Effect<>rdv2eUnknown));
   rdv2pReturned:Result:=(BorrowId<>0)and Returned and HasEffect and(Effect<>rdv2eUnknown);
   rdv2pStaged:Result:=(BorrowId<>0)and Returned and HasEffect and(Effect=rdv2eCommitted);
   rdv2pUncertain:Result:=(BorrowId<>0)or(not Returned and not HasEffect) // typed observation, never positive disposition
  end;Exit
 end;
 if HasTerminal=HasLastAck then Exit;
 if HasEffect or Returned then Exit;
 if HasTerminal then begin if not Terminal.Valid or not Terminal.Receipt.Matches(Receipt)then Exit;Outcome:=Terminal.Outcome end
 else begin if not LastAck.Valid or not LastAck.Receipt.Matches(Receipt)then Exit;Outcome:=LastAck.Outcome end;
 Result:=(Outcome=rdv2oCancelled)=(BorrowId=0)
end;
function TRuneDetailTreeV2LeafState.DebtMatches(const R:TRuneDetailTreeV2Receipt;APhase:TRuneDetailTreeV2Phase;
 AHasEffect:Boolean;AEffect:TRuneDetailTreeV2Effect;AReturned:Boolean;const AWitness:TRuneDetailTreeV2Witness;ABorrowId:UInt64):Boolean;
begin Result:=Valid and(Phase<>rdv2pUncertain)and(Phase=APhase)and Receipt.Matches(R)and(HasEffect=AHasEffect)and
 (not HasEffect or(Effect=AEffect))and(Returned=AReturned)and Witness.Matches(AWitness)and(BorrowId=ABorrowId)end;
function TRuneDetailTreeV2LeafState.TerminalMatches(const T:TRuneDetailTreeV2Terminal;Acknowledged:Boolean;
 const AWitness:TRuneDetailTreeV2Witness;ABorrowId:UInt64):Boolean;
begin Result:=Valid and(Phase=rdv2pNone)and Witness.Matches(AWitness)and(BorrowId=ABorrowId)and
 (((not Acknowledged)and HasTerminal and Terminal.Matches(T))or(Acknowledged and HasLastAck and LastAck.Matches(T)))end;
function TRuneDetailTreeV2LeafChild.Matches(const R:TRuneDetailTreeV2Receipt;ARole:TRuneDetailTreeV2ChildRole;
 const APair:TRuneIntegratedPairStamp;const ExpectedPayload:TRuneDetailTreeV2Snapshot):Boolean;
begin
 Result:=Receipt.Matches(R)and(Role=ARole)and Pair.Matches(APair)and Pair.Header.Matches(Payload.Header.Stamp)and
 (RuneIntegratedHeaderJson(Payload.Header)=RuneIntegratedHeaderJson(ExpectedPayload.Header))and
 Payload.Body.SameContent(ExpectedPayload.Body)and C2SameRelations(Payload.Relations,ExpectedPayload.Relations)and Payload.View.Matches(ExpectedPayload.View)
end;
procedure TRuneDetailTreeV2LeafRequest.Validate;
begin
 if not Receipt.Valid then Bad('C2 V2 request receipt');
 case Kind of
 rdv2loState,rdv2loChild:if(BorrowId<>0)or Witness.Valid then Bad('C2 V2 read extras');
 rdv2loBegin,rdv2loDecline,rdv2loResolve:begin
  Detached.Validate(Receipt.Mount.Token);if not Witness.Matches(Detached.Witness)or not Detached.View.Interactive or not Detached.Header.Stamp.Matches(Receipt.Expected.Header)then Bad('C2 V2 detached request');
  if Kind=rdv2loBegin then begin if(BorrowId=0)or not Detached.Accepts(Receipt)then Bad('C2 V2 begin proof')end
  else if Kind=rdv2loDecline then begin if BorrowId<>0 then Bad('C2 V2 decline borrow')end
  else begin if(BorrowId=0)or(Effect=rdv2eUnknown)then Bad('C2 V2 resolve effect');
   if Effect=rdv2eCommitted then begin
    if Receipt.Action.Kind=rdv2akClearSelection then begin if Detached.View.HasTarget then Bad('C2 V2 clear result')end
    else if not Detached.View.HasTarget or not Detached.View.Target.Matches(Receipt.Action.Target)then Bad('C2 V2 select result')
   end
  end
 end;
 rdv2loEffect:if(BorrowId=0)or Witness.Valid then Bad('C2 V2 effect borrow');
 rdv2loReturned:if(BorrowId=0)or not Witness.Valid then Bad('C2 V2 returned custody');
 rdv2loAdopt:if(BorrowId=0)or not Witness.Valid or not Receipt.CommittedPair(Actual)then Bad('C2 V2 adopt custody');
 rdv2loAck:if not Terminal.Valid or not Terminal.Receipt.Matches(Receipt)or not Witness.Valid or
  ((Terminal.Outcome=rdv2oCancelled)<>(BorrowId=0))then Bad('C2 V2 ACK custody');
 else Bad('C2 V2 leaf operation')end
end;
function TRuneDetailTreeV2LeafRequest.RootScope:TRuneIntegratedScope;
begin Validate;Result:=Receipt.Root end;
function TRuneDetailTreeV2LeafRequest.ReadOnly:Boolean;
begin Result:=Kind in[rdv2loState,rdv2loChild]end;
function TRuneDetailTreeV2LeafRequest.ToJson:string;
const Names:array[TRuneDetailTreeV2LeafOp]of string=('','leaf_state','leaf_child','leaf_begin','leaf_pre_effect_decline','leaf_effect','leaf_returned','leaf_resolve','leaf_adopt','ack');
 Effects:array[TRuneDetailTreeV2Effect]of string=('unknown','not_applied','rejected','committed');
var S:string;
begin
 Validate;S:='{"op":"detail_tree_v2","detail_tree_v2":{"version":2,"kind":'+Q(Names[Kind]);
 if Kind=rdv2loAck then S:=S+',"terminal":{"kind":"leaf","leaf":'+Terminal.ToJson+'}'else S:=S+',"receipt":'+Receipt.ToJson;
 if Kind in[rdv2loBegin,rdv2loDecline,rdv2loResolve]then S:=S+','+Detached.ToFieldsJson(Receipt.Mount.Token);
 if Kind in[rdv2loEffect,rdv2loResolve]then S:=S+',"effect":'+Q(Effects[Effect]);
 if Kind=rdv2loAdopt then S:=S+',"actual":'+Actual.ToJson;
 if Kind in[rdv2loBegin,rdv2loDecline,rdv2loReturned,rdv2loResolve,rdv2loAdopt,rdv2loAck]then S:=S+',"witness":'+Witness.ToJson;
 if BorrowId<>0 then S:=S+',"borrow":'+U(BorrowId);
 Result:=Bound(S+'}}')
end;

function V2ReadWitness(N:TRuneJsonValue):TRuneDetailTreeV2Witness;
begin
 Shape(N,jkObject,3);Result.InstanceId:=ReadUInt(N,'instance');Result.Lifetime:=ReadUInt(N,'lifetime');Result.Revision:=ReadUInt(N,'revision');
 if not Result.Valid then Bad('C2 V2 witness identity')
end;
function V2ReadView(N:TRuneJsonValue;const Body:TRuneIntegratedBodyValue):TRuneDetailTreeV2View;
var K:string;V,T:TRuneJsonValue;
begin
 Result:=Default(TRuneDetailTreeV2View);Shape(N,jkObject);K:=Text(N,'kind');
 if K='passive'then Shape(N,jkObject,1)
 else if K='interactive'then begin
  Shape(N,jkObject,4);Result.Interactive:=True;K:=Text(N,'selection_mode');
  if K='none'then Result.Mode:=ribsmNone else if K='row'then Result.Mode:=ribsmRow else if K='cell'then Result.Mode:=ribsmCell else Bad('C2 V2 mode');
  Result.ClearAllowed:=Flag(N,'clear_selection');V:=Field(N,'selection');Shape(V,jkObject,2);Result.SelectionEpoch:=ReadUInt(V,'epoch');
  T:=Field(V,'target');Result.HasTarget:=T.Kind<>jkNull;if Result.HasTarget then Result.Target:=ReadBodyTarget(T)
 end else Bad('C2 V2 view kind');
 if not Result.ValidFor(Body)then Bad('C2 V2 exact selection')
end;
function V2ReadAction(N:TRuneJsonValue):TRuneDetailTreeV2Action;
var K:string;
begin
 Result:=Default(TRuneDetailTreeV2Action);Shape(N,jkObject);K:=Text(N,'kind');
 if K='select'then begin Shape(N,jkObject,2);Result.Kind:=rdv2akSelect;Result.Target:=ReadBodyTarget(Field(N,'target'))end
 else if K='clear_selection'then begin Shape(N,jkObject,1);Result.Kind:=rdv2akClearSelection end
 else Bad('C2 V2 selection-only action');
 if not Result.Valid then Bad('C2 V2 action identity')
end;
function V2ReadReceipt(N:TRuneJsonValue):TRuneDetailTreeV2Receipt;
begin
 Result:=Default(TRuneDetailTreeV2Receipt);Shape(N,jkObject,7);Result.Serial:=ReadUInt(N,'serial');Result.Registry:=ReadUInt(N,'registry');
 Result.Root:=ReadScope(Field(N,'root'));Result.Branch:=C2ReadBranch(Field(N,'branch'));Result.Mount:=C2ReadPublication(Field(N,'mount'));
 Result.Expected:=ReadPair(Field(N,'expected'));Result.Action:=V2ReadAction(Field(N,'action'));
 if not Result.Valid then Bad('C2 V2 receipt identity')
end;
function V2ReadSnapshot(N:TRuneJsonValue;const Token:TRuneIntegratedDetailTreeToken;HasWitness:Boolean):TRuneDetailTreeV2Snapshot;
begin
 Result:=Default(TRuneDetailTreeV2Snapshot);Result.Header:=ReadProjectedHeader(Field(N,'header'));Result.Body:=ReadPassiveIntegratedSnapshot(Field(N,'snapshot'));
 Result.Relations:=C2ReadRelations(Field(N,'relations'));Result.View:=V2ReadView(Field(N,'leaf_view'),Result.Body);
 if HasWitness then begin Result.Witness:=V2ReadWitness(Field(N,'witness'));Result.Validate(Token)end
 else ValidateRuneIntegratedDetailTreeDetached(Token,Result.Header,Result.Body,Result.Relations)
end;
function V2ReadEffect(N:TRuneJsonValue):TRuneDetailTreeV2Effect;
begin
 Shape(N,jkString);if N.Text='unknown'then Result:=rdv2eUnknown else if N.Text='not_applied'then Result:=rdv2eNotApplied
 else if N.Text='rejected'then Result:=rdv2eRejected else if N.Text='committed'then Result:=rdv2eCommitted
 else begin Result:=rdv2eUnknown;Bad('C2 V2 effect')end
end;
function V2ReadTerminal(N:TRuneJsonValue):TRuneDetailTreeV2Terminal;
var K:string;
begin
 Result:=Default(TRuneDetailTreeV2Terminal);Shape(N,jkObject,3);Result.Receipt:=V2ReadReceipt(Field(N,'receipt'));Result.Actual:=ReadPair(Field(N,'actual'));
 K:=Text(N,'outcome');if K='committed'then Result.Outcome:=rdv2oCommitted else if K='rejected'then Result.Outcome:=rdv2oRejected
 else if K='cancelled'then Result.Outcome:=rdv2oCancelled else Bad('C2 V2 outcome');
 if not Result.Valid then Bad('C2 V2 terminal identity')
end;
function ReadRuneDetailTreeV2LoadEvent(const Json:string):TRuneIntegratedDetailTreeToken;
var D:TRuneBindingJson;
begin
 D:=TRuneBindingJson.Create(FacetBound(Json,16384));try
 Shape(D.Root,jkObject,2);if ReadUInt(D.Root,'version')<>2 then Bad('C2 V2 load event version');Result:=ReadRuneIntegratedDetailTreeTokenValue(Field(D.Root,'token'))
 finally D.Free end
end;
function ReadRuneDetailTreeV2LeafEvent(const Json:string):TRuneDetailTreeV2Receipt;
var D:TRuneBindingJson;
begin
 D:=TRuneBindingJson.Create(FacetBound(Json,16384));try
 Shape(D.Root,jkObject,2);if ReadUInt(D.Root,'version')<>2 then Bad('C2 V2 leaf event version');Result:=V2ReadReceipt(Field(D.Root,'receipt'))
 finally D.Free end
end;
function ReadRuneDetailTreeV2LeafState(const Json:string):TRuneDetailTreeV2LeafState;
var D:TRuneBindingJson;N,V,T:TRuneJsonValue;K:string;R:TRuneDetailTreeV2Receipt;
begin
 Result:=Default(TRuneDetailTreeV2LeafState);D:=TRuneBindingJson.Create(Bound(Json));try
 N:=D.Root;Shape(N,jkObject,7);if ReadUInt(N,'version')<>2 then Bad('C2 V2 leaf state version');
 Result.Receipt:=V2ReadReceipt(Field(N,'receipt'));Result.Witness:=V2ReadWitness(Field(N,'witness'));
 V:=Field(N,'borrow');if V.Kind<>jkNull then begin Result.BorrowId:=ReadUInt(N,'borrow');if Result.BorrowId=0 then Bad('C2 V2 zero borrow')end;
 V:=Field(N,'debt');if V.Kind<>jkNull then begin
  Shape(V,jkObject,4);R:=V2ReadReceipt(Field(V,'receipt'));if not R.Matches(Result.Receipt)then Bad('C2 V2 foreign debt');
  K:=Text(V,'phase');if K='issued'then Result.Phase:=rdv2pIssued else if K='delivered'then Result.Phase:=rdv2pDelivered
  else if K='borrowed'then Result.Phase:=rdv2pBorrowed else if K='returned'then Result.Phase:=rdv2pReturned
  else if K='staged'then Result.Phase:=rdv2pStaged else if K='uncertain'then Result.Phase:=rdv2pUncertain else Bad('C2 V2 debt phase');
  Result.Returned:=Flag(V,'returned');T:=Field(V,'effect');Result.HasEffect:=T.Kind<>jkNull;if Result.HasEffect then Result.Effect:=V2ReadEffect(T)
 end;
 V:=Field(N,'terminal');Result.HasTerminal:=V.Kind<>jkNull;if Result.HasTerminal then Result.Terminal:=V2ReadTerminal(V);
 V:=Field(N,'last_ack');Result.HasLastAck:=V.Kind<>jkNull;if Result.HasLastAck then Result.LastAck:=V2ReadTerminal(V);
 if not Result.Valid then Bad('C2 V2 leaf custody')
 finally D.Free end
end;
function ReadRuneDetailTreeV2LeafChild(const Json:string):TRuneDetailTreeV2LeafChild;
var D:TRuneBindingJson;N:TRuneJsonValue;K:string;
begin
 Result:=Default(TRuneDetailTreeV2LeafChild);D:=TRuneBindingJson.Create(Bound(Json));try
 N:=D.Root;Shape(N,jkObject,8);if ReadUInt(N,'version')<>2 then Bad('C2 V2 leaf child version');
 Result.Receipt:=V2ReadReceipt(Field(N,'receipt'));Result.Pair:=ReadPair(Field(N,'pair'));
 K:=Text(N,'role');if K='previous_passive'then Result.Role:=rdv2crPreviousPassive else if K='staged'then Result.Role:=rdv2crStaged
 else if K='adopted_await_ack'then Result.Role:=rdv2crAdoptedAwaitAck else Bad('C2 V2 leaf child role');
 Result.Payload:=V2ReadSnapshot(N,Result.Receipt.Mount.Token,False);
 if not Result.Payload.View.Interactive or not Result.Pair.Header.Matches(Result.Payload.Header.Stamp)then Bad('C2 V2 detached leaf child');
 if Result.Role=rdv2crPreviousPassive then begin if not Result.Pair.Matches(Result.Receipt.Expected)then Bad('C2 V2 previous leaf pair')end
 else begin
  if not Result.Receipt.CommittedPair(Result.Pair)then Bad('C2 V2 candidate pair');
  if Result.Receipt.Action.Kind=rdv2akClearSelection then begin if Result.Payload.View.HasTarget then Bad('C2 V2 cleared target')end
  else if not Result.Payload.View.HasTarget or not Result.Payload.View.Target.Matches(Result.Receipt.Action.Target)then Bad('C2 V2 selected target')
 end
 finally D.Free end
end;
function ReadRuneDetailTreeV2LeafRequest(const Json:string):TRuneDetailTreeV2LeafRequest;
var D:TRuneBindingJson;N,T:TRuneJsonValue;K:string;
begin
 Result:=Default(TRuneDetailTreeV2LeafRequest);D:=TRuneBindingJson.Create(Bound(Json));try
 Shape(D.Root,jkObject,2);if Text(D.Root,'op')<>'detail_tree_v2'then Bad('C2 V2 envelope');N:=Field(D.Root,'detail_tree_v2');Shape(N,jkObject);
 if ReadUInt(N,'version')<>2 then Bad('C2 V2 version');K:=Text(N,'kind');
 if K='ack'then begin
  Result.Kind:=rdv2loAck;T:=Field(N,'terminal');Shape(T,jkObject,2);if Text(T,'kind')<>'leaf'then Bad('C2 V2 leaf terminal union');
  Result.Terminal:=V2ReadTerminal(Field(T,'leaf'));Result.Receipt:=Result.Terminal.Receipt;Result.Witness:=V2ReadWitness(Field(N,'witness'));
  if Result.Terminal.Outcome=rdv2oCancelled then Shape(N,jkObject,4)
  else begin Shape(N,jkObject,5);Result.BorrowId:=ReadUInt(N,'borrow')end
 end else begin
  Result.Receipt:=V2ReadReceipt(Field(N,'receipt'));
  if K='leaf_state'then begin Shape(N,jkObject,3);Result.Kind:=rdv2loState end
  else if K='leaf_child'then begin Shape(N,jkObject,3);Result.Kind:=rdv2loChild end
  else if(K='leaf_begin')or(K='leaf_pre_effect_decline')or(K='leaf_resolve')then begin
   if K='leaf_begin'then begin Shape(N,jkObject,9);Result.Kind:=rdv2loBegin end
   else if K='leaf_pre_effect_decline'then begin Shape(N,jkObject,8);Result.Kind:=rdv2loDecline end
   else begin Shape(N,jkObject,10);Result.Kind:=rdv2loResolve;Result.Effect:=V2ReadEffect(Field(N,'effect'))end;
   Result.Detached:=V2ReadSnapshot(N,Result.Receipt.Mount.Token,True);Result.Witness:=Result.Detached.Witness;
   if Result.Kind<>rdv2loDecline then Result.BorrowId:=ReadUInt(N,'borrow')
  end else if K='leaf_effect'then begin Shape(N,jkObject,5);Result.Kind:=rdv2loEffect;Result.Effect:=V2ReadEffect(Field(N,'effect'));Result.BorrowId:=ReadUInt(N,'borrow')end
  else if K='leaf_returned'then begin Shape(N,jkObject,5);Result.Kind:=rdv2loReturned;Result.Witness:=V2ReadWitness(Field(N,'witness'));Result.BorrowId:=ReadUInt(N,'borrow')end
  else if K='leaf_adopt'then begin Shape(N,jkObject,6);Result.Kind:=rdv2loAdopt;Result.Actual:=ReadPair(Field(N,'actual'));Result.Witness:=V2ReadWitness(Field(N,'witness'));Result.BorrowId:=ReadUInt(N,'borrow')end
  else Bad('C2 V2 leaf request kind')
 end;
 Result.Validate
 finally D.Free end
end;

function TRuneDetailTreeV2StableFamily.MatchesMount(const P:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp;
 const Witness:TRuneDetailTreeV2Witness):Boolean;
var I:Integer;
begin
 Result:=False;if not Enabled or not P.Valid or not P.Scope.Root.Matches(Scope)or(P.Scope.Registry<>Registry)or not Witness.Valid then Exit;
 for I:=0 to High(Mounted)do if Mounted[I].Publication.Matches(P)then Exit(Mounted[I].Pair.Matches(Pair)and Mounted[I].Witness.Matches(Witness))
end;
function TRuneDetailTreeV2MountedChild.Matches(const P:TRuneIntegratedDetailTreePublication;const Actual:TRuneIntegratedPairStamp;
 const Expected:TRuneDetailTreeV2Snapshot):Boolean;
begin
 Result:=Mount.Matches(P)and(Role=rdv2crStable)and Pair.Matches(Actual)and Payload.Witness.Matches(Expected.Witness)and
 (RuneIntegratedHeaderJson(Payload.Header)=RuneIntegratedHeaderJson(Expected.Header))and Payload.Body.SameContent(Expected.Body)and
 C2SameRelations(Payload.Relations,Expected.Relations)and Payload.View.Matches(Expected.View)
end;
function RuneDetailTreeV2StateJson(const Scope:TRuneIntegratedScope):string;
begin
 if not C2ScopeValid(Scope)then Bad('C2 V2 family scope');
 Result:='{"op":"detail_tree_v2","detail_tree_v2":{"version":2,"kind":"state","scope":'+Scope.ToJson+'}}'
end;
function RuneDetailTreeV2ChildCurrentJson(const P:TRuneIntegratedDetailTreePublication;const Pair:TRuneIntegratedPairStamp):string;
begin
 if not P.Valid or not V2PairProgress(P.Pair,Pair)then Bad('C2 V2 stable child identity');
 Result:=Bound('{"op":"detail_tree_v2","detail_tree_v2":{"version":2,"kind":"child_current","branch":'+P.Scope.ToJson+',"publication":'+P.ToJson+',"expected":'+Pair.ToJson+'}}')
end;
function V2ReadStableReadAck(N:TRuneJsonValue):TRuneIntegratedDetailTreeTerminal;
var V:TRuneJsonValue;Original:TRuneIntegratedDetailTreeTerminal;
begin
 Shape(N,jkObject,5);if Text(N,'kind')<>'collapsed'then Exit(ReadRuneIntegratedDetailTreeTerminalValue(N));
 Result:=Default(TRuneIntegratedDetailTreeTerminal);Result.Serial:=ReadUInt(N,'serial');Result.Token:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'));
 Result.Kind:=ridttkCollapsed;V:=Field(N,'publication');Result.HasPublication:=V.Kind<>jkNull;
 if not Result.HasPublication then Bad('C2 V2 collapsed ACK publication');Result.Publication:=C2ReadPublication(V);
 V:=Field(N,'actual');Result.HasActual:=V.Kind<>jkNull;if not Result.HasActual then Bad('C2 V2 collapsed ACK pair');Result.Actual:=ReadPair(V);
 Original:=Result;Original.Actual:=Original.Publication.Pair;
 if not Original.Valid or not V2PairProgress(Original.Publication.Pair,Result.Actual)then Bad('C2 V2 collapsed ACK identity')
end;
function ReadRuneDetailTreeV2StableFamily(const Json:string):TRuneDetailTreeV2StableFamily;
var D:TRuneBindingJson;N,V,A,T:TRuneJsonValue;I,J:Integer;P,Z:TRuneIntegratedDetailTreePublication;
 K:string;AckScope:TRuneIntegratedScope;AckReg,AckFloor:UInt64;ParentFound:Boolean;
begin
 Result:=Default(TRuneDetailTreeV2StableFamily);D:=TRuneBindingJson.Create(Bound(Json));try
 N:=D.Root;Shape(N,jkObject,9);if ReadUInt(N,'version')<>2 then Bad('C2 V2 family version');Result.Scope:=ReadScope(Field(N,'scope'));
 Result.Actual:=ReadPair(Field(N,'actual'));if not C2ScopeValid(Result.Scope)or not C2PairSource(Result.Actual,Result.Scope.OwnerIncarnation)then Bad('C2 V2 family pair');
 Result.Enabled:=Flag(N,'enabled');V:=Field(N,'registry');if V.Kind<>jkNull then begin Result.Registry:=ReadUInt(N,'registry');if Result.Registry=0 then Bad('C2 V2 family registry')end;
 if Result.Enabled<>(Result.Registry<>0)then Bad('C2 V2 registry state');
 if Result.Enabled and(Result.Registry<=Result.Scope.Lease)then Bad('C2 V2 registry floor');
 if(Field(N,'debt').Kind<>jkNull)or(Field(N,'terminal').Kind<>jkNull)then Bad('C2 V2 family not settled');
 A:=Field(N,'mounted');Shape(A,jkArray);if A.Count>4 then Bad('C2 V2 mount cap');if not Result.Enabled and(A.Count<>0)then Bad('C2 V2 disabled mount');
 SetLength(Result.Mounted,A.Count);
 for I:=0 to A.Count-1 do begin
  V:=A.Child(I);Shape(V,jkObject,3);P:=C2ReadPublication(Field(V,'publication'));Result.Mounted[I].Publication:=P;
  Result.Mounted[I].Witness:=V2ReadWitness(Field(V,'witness'));T:=Field(V,'view');Shape(T,jkObject,2);if Text(T,'role')<>'stable'then Bad('C2 V2 nonstable mount');
  Result.Mounted[I].Pair:=ReadPair(Field(T,'actual'));
  if not P.Scope.Root.Matches(Result.Scope)or(P.Scope.Registry<>Result.Registry)or not V2PairProgress(P.Pair,Result.Mounted[I].Pair)then Bad('C2 V2 family mounted source');
  ParentFound:=False;
  if P.Token.Parent.Kind=ridtpkRoot then ParentFound:=P.Token.Parent.Root.Matches(Result.Scope)and P.Token.ParentPair.Matches(Result.Actual);
  for J:=0 to I-1 do begin
   Z:=Result.Mounted[J].Publication;
   if Z.Scope.Path.Matches(P.Scope.Path)or(Z.Scope.Lease=P.Scope.Lease)or(Z.Scope.SourceIncarnation=P.Scope.SourceIncarnation)or
    (Z.Serial>=P.Token.Nonce)or(Z.Scope.SourceIncarnation>=P.Scope.SourceIncarnation)then Bad('C2 V2 mounted roster chronology');
   if(P.Token.Parent.Kind=ridtpkBranch)and P.Token.Parent.Branch.Matches(Z.Scope)and P.Token.ParentPair.Matches(Result.Mounted[J].Pair)then ParentFound:=True
  end;
  if not ParentFound then Bad('C2 V2 mounted current parent')
 end;
 V:=Field(N,'last_ack');Result.HasLastAck:=V.Kind<>jkNull;AckReg:=0;AckFloor:=0;
 if Result.HasLastAck then begin
  Shape(V,jkObject,2);K:=Text(V,'kind');Result.LastLeaf:=K='leaf';
  if Result.LastLeaf then begin Result.LastAckLeaf:=V2ReadTerminal(Field(V,'leaf'));AckScope:=Result.LastAckLeaf.Receipt.Root;AckReg:=Result.LastAckLeaf.Receipt.Registry;AckFloor:=Result.LastAckLeaf.Receipt.Serial end
  else if K='read'then begin Result.LastAckRead:=V2ReadStableReadAck(Field(V,'read'));AckScope:=Result.LastAckRead.Token.Root;AckReg:=Result.LastAckRead.Token.Registry;
   AckFloor:=Result.LastAckRead.Serial;if Result.LastAckRead.HasPublication and(Result.LastAckRead.Publication.Serial>AckFloor)then AckFloor:=Result.LastAckRead.Publication.Serial
  end else Bad('C2 V2 ACK union');
  if not AckScope.Matches(Result.Scope)or(Result.Enabled and((AckReg>Result.Registry)or((AckReg<Result.Registry)and(AckFloor>=Result.Registry))))then Bad('C2 V2 ACK history')
 end;
 for I:=0 to High(Result.Mounted)do begin
  P:=Result.Mounted[I].Publication;if not Result.HasLastAck or(AckReg<>Result.Registry)or(AckFloor<P.Serial)then Bad('C2 V2 mount ACK floor');
  if Result.LastLeaf and Result.LastAckLeaf.Receipt.Mount.Matches(P)and
    not V2PairProgress(Result.LastAckLeaf.Actual,Result.Mounted[I].Pair)then Bad('C2 V2 mount ACK pair regression')
 end
 finally D.Free end
end;
function ReadRuneDetailTreeV2MountedChild(const Json:string):TRuneDetailTreeV2MountedChild;
var D:TRuneBindingJson;N:TRuneJsonValue;K:string;T:TRuneIntegratedDetailTreeToken;
begin
 Result:=Default(TRuneDetailTreeV2MountedChild);D:=TRuneBindingJson.Create(Bound(Json));try
 N:=D.Root;Shape(N,jkObject,10);if ReadUInt(N,'version')<>2 then Bad('C2 V2 child version');
 T:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'));Result.Mount:=C2ReadPublication(Field(N,'publication'));Result.Pair:=ReadPair(Field(N,'pair'));
 if not T.Matches(Result.Mount.Token)or not V2PairProgress(Result.Mount.Pair,Result.Pair)then Bad('C2 V2 child publication');
 K:=Text(N,'role');if K='stable'then Result.Role:=rdv2crStable else if K='load_staged'then Result.Role:=rdv2crLoadStaged else Bad('C2 V2 initial/stable child role');
 Result.Payload:=V2ReadSnapshot(N,Result.Mount.Token,True);
 if not Result.Pair.Header.Matches(Result.Payload.Header.Stamp)or((Result.Role=rdv2crLoadStaged)and not Result.Pair.Matches(Result.Mount.Pair))or
 (not Result.Payload.View.Interactive and not Result.Pair.Matches(Result.Mount.Pair))then Bad('C2 V2 child pair')
 finally D.Free end
end;

function V2ReadTerminalValid(const T:TRuneIntegratedDetailTreeTerminal):Boolean;
var X:TRuneIntegratedDetailTreeTerminal;
begin
 if T.Kind<>ridttkCollapsed then Exit(T.Valid);
 X:=T;X.Actual:=T.Publication.Pair;Result:=X.Valid and V2PairProgress(T.Publication.Pair,T.Actual)
end;
function V2ReadTerminalMatches(const T,U:TRuneIntegratedDetailTreeTerminal):Boolean;
begin Result:=V2ReadTerminalValid(T)and V2ReadTerminalValid(U)and(T.Serial=U.Serial)and T.Token.Matches(U.Token)and(T.Kind=U.Kind)and
 (T.HasPublication=U.HasPublication)and(T.HasActual=U.HasActual)and(not T.HasPublication or T.Publication.Matches(U.Publication))and
 (not T.HasActual or T.Actual.Matches(U.Actual))end;
function V2ReadTerminalJson(const T:TRuneIntegratedDetailTreeTerminal):string;
begin
 if not V2ReadTerminalValid(T)then Bad('C2 V2 read terminal');
 if T.Kind<>ridttkCollapsed then Exit(T.ToJson);
 Result:='{"serial":'+U(T.Serial)+',"token":'+T.Token.ToJson+',"kind":"collapsed","publication":'+T.Publication.ToJson+',"actual":'+T.Actual.ToJson+'}'
end;
function TRuneDetailTreeV2FamilyTerminal.Valid:Boolean;
begin
 case Kind of
 rdv2fuRead:Result:=V2ReadTerminalValid(Read)and not Leaf.Valid;
 rdv2fuLeaf:Result:=Leaf.Valid and not V2ReadTerminalValid(Read);
 else Result:=False end
end;
function TRuneDetailTreeV2FamilyTerminal.Matches(const Other:TRuneDetailTreeV2FamilyTerminal):Boolean;
begin Result:=Valid and Other.Valid and(Kind=Other.Kind)and(((Kind=rdv2fuRead)and V2ReadTerminalMatches(Read,Other.Read))or
 ((Kind=rdv2fuLeaf)and Leaf.Matches(Other.Leaf)))end;
function TRuneDetailTreeV2FamilyTerminal.Root:TRuneIntegratedScope;
begin
 if not Valid then Bad('C2 V2 terminal root');if Kind=rdv2fuRead then Result:=Read.Token.Root else Result:=Leaf.Receipt.Root
end;
function TRuneDetailTreeV2FamilyTerminal.Registry:UInt64;
begin if not Valid then Bad('C2 V2 terminal registry');if Kind=rdv2fuRead then Result:=Read.Token.Registry else Result:=Leaf.Receipt.Registry end;
function TRuneDetailTreeV2FamilyTerminal.Serial:UInt64;
begin if not Valid then Bad('C2 V2 terminal serial');if Kind=rdv2fuRead then Result:=Read.Serial else Result:=Leaf.Receipt.Serial end;
function TRuneDetailTreeV2FamilyTerminal.Floor:UInt64;
begin Result:=Serial;if(Kind=rdv2fuRead)and Read.HasPublication and(Read.Publication.Serial>Result)then Result:=Read.Publication.Serial end;
function TRuneDetailTreeV2FamilyTerminal.ToJson:string;
begin if not Valid then Bad('C2 V2 terminal union');if Kind=rdv2fuRead then Result:='{"kind":"read","read":'+V2ReadTerminalJson(Read)+'}'
 else Result:='{"kind":"leaf","leaf":'+Leaf.ToJson+'}'end;
function TRuneDetailTreeV2FamilyDebt.Valid:Boolean;
begin
 Result:=False;
 case Kind of
 rdv2fuRead:Result:=Read.Valid and not LeafReceipt.Valid and(LeafPhase=rdv2pNone)and not HasEffect and not Returned;
 rdv2fuLeaf:begin if Read.Valid or not LeafReceipt.Valid then Exit;
  case LeafPhase of
   rdv2pIssued,rdv2pDelivered:Result:=not HasEffect and not Returned;
   rdv2pBorrowed:Result:=not Returned and(not HasEffect or(Effect<>rdv2eUnknown));
   rdv2pReturned:Result:=Returned and HasEffect and(Effect<>rdv2eUnknown);
   rdv2pStaged:Result:=Returned and HasEffect and(Effect=rdv2eCommitted);
   rdv2pUncertain:Result:=True
  end
 end
 end
end;
function TRuneDetailTreeV2FamilyMount.Valid:Boolean;
begin
 Result:=False;if not Publication.Valid or not Witness.Valid then Exit;
 case Role of
 rdv2crStable:Result:=V2PairProgress(Publication.Pair,Actual)and C2PairEmpty(Previous)and C2PairEmpty(Candidate);
 rdv2crPreviousPassive:Result:=V2PairProgress(Publication.Pair,Previous)and C2PairEmpty(Actual)and C2PairEmpty(Candidate);
 rdv2crStaged:Result:=V2PairProgress(Publication.Pair,Previous)and V2PairProgress(Publication.Pair,Candidate)and
  Candidate.Header.Matches(Previous.Header)and Candidate.Body.SuccessorOf(Previous.Body)and C2PairEmpty(Actual);
 rdv2crAdoptedAwaitAck:Result:=V2PairProgress(Publication.Pair,Actual)and not Actual.Body.Matches(Publication.Pair.Body)and C2PairEmpty(Previous)and C2PairEmpty(Candidate)
 end
end;
function TRuneDetailTreeV2FamilyMount.DisplayPair:TRuneIntegratedPairStamp;
begin if not Valid then Bad('C2 V2 family mounted role');if Role in[rdv2crPreviousPassive,rdv2crStaged]then Result:=Previous else Result:=Actual end;
function TRuneDetailTreeV2FamilyMount.Stable:Boolean;
begin Result:=Valid and(Role=rdv2crStable)end;
function TRuneDetailTreeV2FamilyState.MountIndex(const Scope:TRuneIntegratedDetailTreeBranchScope):Integer;
var I:Integer;
begin Result:=-1;for I:=0 to High(Mounted)do if Mounted[I].Publication.Scope.Matches(Scope)then Exit(I)end;
function TRuneDetailTreeV2FamilyState.TokenCurrent(const Token:TRuneIntegratedDetailTreeToken):Boolean;
var I:Integer;
begin
 Result:=False;if not Enabled or not Token.Valid or not Token.Root.Matches(Scope)or(Token.Registry<>Registry)then Exit;
 if Token.Parent.Kind=ridtpkRoot then Exit(Token.Parent.Root.Matches(Scope)and Token.ParentPair.Matches(Actual));
 I:=MountIndex(Token.Parent.Branch);Result:=(I>=0)and Mounted[I].Stable and Mounted[I].Actual.Matches(Token.ParentPair)
end;
function TRuneDetailTreeV2FamilyState.Idle:Boolean;
begin Result:=(Debt.Kind=rdv2fuNone)and(Terminal.Kind=rdv2fuNone)end;
function TRuneDetailTreeV2FamilyState.MatchesBinding(const Root:TRuneIntegratedScope;const Pair:TRuneIntegratedPairStamp):Boolean;
begin Result:=Valid and Scope.Matches(Root)and Actual.Matches(Pair)end;
function TRuneDetailTreeV2FamilyState.Acknowledged(const Identity:TRuneDetailTreeV2FamilyTerminal):Boolean;
begin Result:=Valid and LastAck.Matches(Identity)end;
function TRuneDetailTreeV2FamilyState.Valid:Boolean;
var I,J,LeafIndex:Integer;P,A:TRuneIntegratedDetailTreePublication;T:TRuneIntegratedDetailTreeTerminal;
 R:TRuneDetailTreeV2Receipt;L:TRuneDetailTreeV2Terminal;ParentFound,PathMounted:Boolean;FloorNeed:UInt64;
begin
 Result:=False;if not C2ScopeValid(Scope)or not C2PairSource(Actual,Scope.OwnerIncarnation)or(Enabled<>(Registry<>0))or
  ((Debt.Kind<>rdv2fuNone)and not Debt.Valid)or((Terminal.Kind<>rdv2fuNone)and not Terminal.Valid)or
  ((LastAck.Kind<>rdv2fuNone)and not LastAck.Valid)or((Debt.Kind<>rdv2fuNone)and(Terminal.Kind<>rdv2fuNone))or(Length(Mounted)>4)then Exit;
 if LastAck.Valid then begin if not LastAck.Root.Matches(Scope)or(Enabled and((LastAck.Registry>Registry)or
  ((LastAck.Registry<Registry)and(LastAck.Floor>=Registry))))then Exit end;
 if not Enabled then Exit(Idle and(Length(Mounted)=0));
 if Registry<=Scope.Lease then Exit;
 FloorNeed:=0;
 for I:=0 to High(Mounted)do begin
  if not Mounted[I].Valid then Exit;P:=Mounted[I].Publication;if not P.Scope.Root.Matches(Scope)or(P.Scope.Registry<>Registry)then Exit;
  ParentFound:=False;if P.Token.Parent.Kind=ridtpkRoot then ParentFound:=P.Token.Parent.Root.Matches(Scope)and P.Token.ParentPair.Matches(Actual);
  for J:=0 to I-1 do begin A:=Mounted[J].Publication;
   if A.Scope.Path.Matches(P.Scope.Path)or(A.Scope.Lease=P.Scope.Lease)or(A.Scope.SourceIncarnation=P.Scope.SourceIncarnation)or
    (A.Serial>=P.Token.Nonce)or(A.Scope.SourceIncarnation>=P.Scope.SourceIncarnation)then Exit;
   if(P.Token.Parent.Kind=ridtpkBranch)and P.Token.Parent.Branch.Matches(A.Scope)and Mounted[J].Stable and P.Token.ParentPair.Matches(Mounted[J].Actual)then ParentFound:=True
  end;
  if not ParentFound then Exit;
  if not ((Terminal.Kind=rdv2fuRead)and(Terminal.Read.Kind=ridttkMounted)and Terminal.Read.Publication.Matches(P))then
   if P.Serial>FloorNeed then FloorNeed:=P.Serial;
  if LastAck.Valid and(LastAck.Registry=Registry)and
   ((LastAck.Serial=P.Token.Nonce)or(LastAck.Floor=P.Token.Nonce)or(LastAck.Serial=P.Serial)or(LastAck.Floor=P.Serial))and
   not((LastAck.Kind=rdv2fuRead)and(LastAck.Read.Kind=ridttkMounted)and LastAck.Read.Publication.Matches(P))then Exit;
  if(LastAck.Kind=rdv2fuLeaf)and LastAck.Leaf.Receipt.Mount.Matches(P)and not V2PairProgress(LastAck.Leaf.Actual,Mounted[I].DisplayPair)then Exit
 end;
 if(Terminal.Kind=rdv2fuRead)and(Terminal.Read.Kind=ridttkCollapsed)and(Terminal.Read.Publication.Serial>FloorNeed)then FloorNeed:=Terminal.Read.Publication.Serial;
 if(FloorNeed<>0)and(not LastAck.Valid or(LastAck.Registry<>Registry)or(LastAck.Floor<FloorNeed))then Exit;
 if Debt.Kind=rdv2fuRead then begin
  for I:=0 to High(Mounted)do if not Mounted[I].Stable or Mounted[I].Publication.Scope.Path.Matches(Debt.Read.Token.Path)or
   (Mounted[I].Publication.Serial>=Debt.Read.Token.Nonce)then Exit;
  if not TokenCurrent(Debt.Read.Token)or(Length(Mounted)>=4)or(LastAck.Valid and(LastAck.Floor>=Debt.Read.Token.Nonce))then Exit;
  if Debt.Read.HasPublication then for I:=0 to High(Mounted)do if(Mounted[I].Publication.Scope.Lease=Debt.Read.Publication.Scope.Lease)or
   (Mounted[I].Publication.Scope.SourceIncarnation>=Debt.Read.Publication.Scope.SourceIncarnation)then Exit;
  Exit(True)
 end;
 if(Debt.Kind=rdv2fuLeaf)or(Terminal.Kind=rdv2fuLeaf)then begin
  if Debt.Kind=rdv2fuLeaf then R:=Debt.LeafReceipt else R:=Terminal.Leaf.Receipt;
  if not R.Root.Matches(Scope)or(R.Registry<>Registry)or(LastAck.Valid and(LastAck.Floor>=R.Serial))then Exit;
  LeafIndex:=MountIndex(R.Branch);if LeafIndex<0 then Exit;
  if not Mounted[LeafIndex].Publication.Matches(R.Mount)then Exit;
  for I:=0 to High(Mounted)do if(Mounted[I].Publication.Serial>=R.Serial)or Mounted[I].Publication.Scope.Under(R.Branch)or((I<>LeafIndex)and not Mounted[I].Stable)then Exit;
  if Debt.Kind=rdv2fuLeaf then begin
   case Debt.LeafPhase of
    rdv2pIssued,rdv2pDelivered,rdv2pBorrowed,rdv2pReturned:Result:=(Mounted[LeafIndex].Role=rdv2crPreviousPassive)and Mounted[LeafIndex].Previous.Matches(R.Expected);
    rdv2pStaged:Result:=(Mounted[LeafIndex].Role=rdv2crStaged)and Mounted[LeafIndex].Previous.Matches(R.Expected)and R.CommittedPair(Mounted[LeafIndex].Candidate);
    // Uncertain can only be observed by exact receipt-specific LeafState, never positive family proof.
    else Result:=False
   end;Exit
  end;
  L:=Terminal.Leaf;if L.Outcome=rdv2oCommitted then Result:=(Mounted[LeafIndex].Role=rdv2crAdoptedAwaitAck)and Mounted[LeafIndex].Actual.Matches(L.Actual)
  else Result:=Mounted[LeafIndex].Stable and Mounted[LeafIndex].Actual.Matches(R.Expected);
  Exit
 end;
 for I:=0 to High(Mounted)do if not Mounted[I].Stable then Exit;
 if Terminal.Kind=rdv2fuRead then begin
  T:=Terminal.Read;if not TokenCurrent(T.Token)or(LastAck.Valid and(LastAck.Floor>=T.Serial))then Exit;
  PathMounted:=False;
  for I:=0 to High(Mounted)do begin
   P:=Mounted[I].Publication;
   if(T.Kind=ridttkMounted)and P.Matches(T.Publication)and Mounted[I].Actual.Matches(T.Actual)then PathMounted:=True
   else begin
    if P.Scope.Path.Matches(T.Token.Path)or(P.Serial>=T.Serial)then Exit;
    if(T.Kind in[ridttkMounted,ridttkDiscarded])and(P.Scope.SourceIncarnation>=T.Publication.Scope.SourceIncarnation)then Exit
   end
  end;
  if(T.Kind=ridttkCollapsed)and(LastAck.Kind=rdv2fuLeaf)and LastAck.Leaf.Receipt.Mount.Matches(T.Publication)and
   not V2PairProgress(LastAck.Leaf.Actual,T.Actual)then Exit;
  if(T.Kind=ridttkMounted)and not PathMounted then Exit;
 end;
 Result:=True
end;
function V2ReadFamilyTerminal(N:TRuneJsonValue):TRuneDetailTreeV2FamilyTerminal;
var K:string;
begin
 Result:=Default(TRuneDetailTreeV2FamilyTerminal);Shape(N,jkObject,2);K:=Text(N,'kind');
 if K='read'then begin Result.Kind:=rdv2fuRead;Result.Read:=V2ReadStableReadAck(Field(N,'read'))end
 else if K='leaf'then begin Result.Kind:=rdv2fuLeaf;Result.Leaf:=V2ReadTerminal(Field(N,'leaf'))end else Bad('C2 V2 family terminal union');
 if not Result.Valid then Bad('C2 V2 family terminal identity')
end;
function V2ReadFamilyDebt(N:TRuneJsonValue):TRuneDetailTreeV2FamilyDebt;
var K:string;V,T:TRuneJsonValue;
begin
 Result:=Default(TRuneDetailTreeV2FamilyDebt);Shape(N,jkObject,2);K:=Text(N,'kind');
 if K='read'then begin Result.Kind:=rdv2fuRead;Result.Read:=C2ReadPending(Field(N,'read'))end
 else if K='leaf'then begin
  Result.Kind:=rdv2fuLeaf;V:=Field(N,'leaf');Shape(V,jkObject,4);Result.LeafReceipt:=V2ReadReceipt(Field(V,'receipt'));K:=Text(V,'phase');
  if K='issued'then Result.LeafPhase:=rdv2pIssued else if K='delivered'then Result.LeafPhase:=rdv2pDelivered else if K='borrowed'then Result.LeafPhase:=rdv2pBorrowed
  else if K='returned'then Result.LeafPhase:=rdv2pReturned else if K='staged'then Result.LeafPhase:=rdv2pStaged else if K='uncertain'then Result.LeafPhase:=rdv2pUncertain else Bad('C2 V2 family leaf phase');
  T:=Field(V,'effect');Result.HasEffect:=T.Kind<>jkNull;if Result.HasEffect then Result.Effect:=V2ReadEffect(T);
  Result.Returned:=Flag(V,'returned')
 end else Bad('C2 V2 family debt union');
 if not Result.Valid then Bad('C2 V2 family debt identity')
end;
function V2ReadFamilyMount(N:TRuneJsonValue):TRuneDetailTreeV2FamilyMount;
var V:TRuneJsonValue;K:string;
begin
 Result:=Default(TRuneDetailTreeV2FamilyMount);Shape(N,jkObject,3);Result.Publication:=C2ReadPublication(Field(N,'publication'));Result.Witness:=V2ReadWitness(Field(N,'witness'));
 V:=Field(N,'view');Shape(V,jkObject);K:=Text(V,'role');
 if(K='stable')or(K='adopted_await_ack')then begin Shape(V,jkObject,2);if K='stable'then Result.Role:=rdv2crStable else Result.Role:=rdv2crAdoptedAwaitAck;Result.Actual:=ReadPair(Field(V,'actual'))end
 else if(K='previous_passive')or(K='staged')then begin
  if K='previous_passive'then begin Shape(V,jkObject,2);Result.Role:=rdv2crPreviousPassive end
  else begin Shape(V,jkObject,3);Result.Role:=rdv2crStaged;Result.Candidate:=ReadPair(Field(V,'candidate'))end;Result.Previous:=ReadPair(Field(V,'previous'))
 end else Bad('C2 V2 family role');
 if not Result.Valid then Bad('C2 V2 family mounted identity')
end;
function ReadRuneDetailTreeV2FamilyState(const Json:string):TRuneDetailTreeV2FamilyState;
var D:TRuneBindingJson;N,V,A:TRuneJsonValue;I:Integer;
begin
 Result:=Default(TRuneDetailTreeV2FamilyState);D:=TRuneBindingJson.Create(Bound(Json));try
 N:=D.Root;Shape(N,jkObject,9);if ReadUInt(N,'version')<>2 then Bad('C2 V2 family version');Result.Scope:=ReadScope(Field(N,'scope'));Result.Actual:=ReadPair(Field(N,'actual'));Result.Enabled:=Flag(N,'enabled');
 V:=Field(N,'registry');if V.Kind<>jkNull then begin Result.Registry:=ReadUInt(N,'registry');if Result.Registry=0 then Bad('C2 V2 zero registry')end;
 V:=Field(N,'debt');if V.Kind<>jkNull then Result.Debt:=V2ReadFamilyDebt(V);
 A:=Field(N,'mounted');Shape(A,jkArray);if A.Count>4 then Bad('C2 V2 mount cap');SetLength(Result.Mounted,A.Count);
 for I:=0 to A.Count-1 do Result.Mounted[I]:=V2ReadFamilyMount(A.Child(I));
 V:=Field(N,'terminal');if V.Kind<>jkNull then Result.Terminal:=V2ReadFamilyTerminal(V);
 V:=Field(N,'last_ack');if V.Kind<>jkNull then Result.LastAck:=V2ReadFamilyTerminal(V);
 if not Result.Valid then Bad('C2 V2 exact family state')
 finally D.Free end
end;

procedure TRuneDetailTreeV2ReadRequest.Validate;
begin
 case Kind of
 rdv2roEnable:begin if not C2ScopeValid(Scope)or not C2PairSource(Expected,Scope.OwnerIncarnation)then Bad('C2 V2 enable pair');C2ValidateRelations(Relations)end;
 rdv2roRebind:begin if not C2ScopeValid(Scope)or(Registry<=Scope.Lease)or not C2PairSource(Expected,Scope.OwnerIncarnation)or not C2PairSuccessor(Expected,Actual)then Bad('C2 V2 rebind pair');C2ValidateRelations(Relations)end;
 rdv2roState:if not C2ScopeValid(Scope)then Bad('C2 V2 state scope');
 rdv2roChild,rdv2roBegin,rdv2roReturned,rdv2roReject,rdv2roCancel:if not Token.Valid then Bad('C2 V2 read token');
 rdv2roResolve:begin Detached.Validate(Token);if not Witness.Matches(Detached.Witness)then Bad('C2 V2 initial witness')end;
 rdv2roAdopt:if not Publication.Valid or not Witness.Valid then Bad('C2 V2 initial adopt witness');
 rdv2roDiscard:if not Publication.Valid then Bad('C2 V2 discard publication');
 rdv2roChildCurrent,rdv2roCollapse:if not Publication.Valid or not Branch.Matches(Publication.Scope)or not V2PairProgress(Publication.Pair,Expected)then Bad('C2 V2 actual branch pair');
 rdv2roDisable:if not C2ScopeValid(Scope)or(Registry<=Scope.Lease)then Bad('C2 V2 disable registry');
 rdv2roAck:begin if not Terminal.Valid or(Terminal.Kind<>rdv2fuRead)or((Terminal.Read.Kind=ridttkMounted)<>Witness.Valid)then Bad('C2 V2 read ACK witness')end;
 else Bad('C2 V2 family request kind')
 end
end;
function TRuneDetailTreeV2ReadRequest.RootScope:TRuneIntegratedScope;
begin
 Validate;case Kind of
 rdv2roEnable,rdv2roRebind,rdv2roState,rdv2roDisable:Result:=Scope;
 rdv2roChild,rdv2roBegin,rdv2roReturned,rdv2roResolve,rdv2roReject,rdv2roCancel:Result:=Token.Root;
 rdv2roAdopt,rdv2roDiscard,rdv2roChildCurrent,rdv2roCollapse:Result:=Publication.Scope.Root;
 rdv2roAck:Result:=Terminal.Root;
 else Result:=Default(TRuneIntegratedScope)end
end;
function TRuneDetailTreeV2ReadRequest.ReadOnly:Boolean;
begin Result:=Kind in[rdv2roState,rdv2roChild,rdv2roChildCurrent]end;
function TRuneDetailTreeV2ReadRequest.ToJson:string;
const Names:array[TRuneDetailTreeV2ReadOp]of string=('','enable','rebind','state','child','child_current','begin_read','returned','resolve','reject','cancel','adopt','discard','collapse','disable','ack');
var S:string;
begin
 Validate;S:='{"op":"detail_tree_v2","detail_tree_v2":{"version":2,"kind":'+Q(Names[Kind]);
 case Kind of
 rdv2roEnable:S:=S+',"scope":'+Scope.ToJson+',"expected":'+Expected.ToJson+',"relations":'+C2RelationsJson(Relations);
 rdv2roRebind:S:=S+',"scope":'+Scope.ToJson+',"registry":'+U(Registry)+',"expected":'+Expected.ToJson+',"actual":'+Actual.ToJson+',"relations":'+C2RelationsJson(Relations);
 rdv2roState:S:=S+',"scope":'+Scope.ToJson;
 rdv2roChild,rdv2roBegin,rdv2roReturned,rdv2roReject,rdv2roCancel:S:=S+',"token":'+Token.ToJson;
 rdv2roResolve:S:=S+',"token":'+Token.ToJson+','+Detached.ToFieldsJson(Token)+',"witness":'+Witness.ToJson;
 rdv2roAdopt:S:=S+',"publication":'+Publication.ToJson+',"witness":'+Witness.ToJson;
 rdv2roDiscard:S:=S+',"publication":'+Publication.ToJson;
 rdv2roChildCurrent,rdv2roCollapse:S:=S+',"branch":'+Branch.ToJson+',"publication":'+Publication.ToJson+',"expected":'+Expected.ToJson;
 rdv2roDisable:S:=S+',"scope":'+Scope.ToJson+',"registry":'+U(Registry);
 rdv2roAck:begin S:=S+',"terminal":'+Terminal.ToJson;if Terminal.Read.Kind=ridttkMounted then S:=S+',"witness":'+Witness.ToJson end
 end;Result:=Bound(S+'}}')
end;
function ReadRuneDetailTreeV2ReadRequest(const Json:string):TRuneDetailTreeV2ReadRequest;
var D:TRuneBindingJson;N:TRuneJsonValue;K:string;
begin
 Result:=Default(TRuneDetailTreeV2ReadRequest);D:=TRuneBindingJson.Create(Bound(Json));try
 Shape(D.Root,jkObject,2);if Text(D.Root,'op')<>'detail_tree_v2'then Bad('C2 V2 family envelope');N:=Field(D.Root,'detail_tree_v2');Shape(N,jkObject);
 if ReadUInt(N,'version')<>2 then Bad('C2 V2 family request version');K:=Text(N,'kind');
 if K='enable'then begin Shape(N,jkObject,5);Result.Kind:=rdv2roEnable;Result.Scope:=ReadScope(Field(N,'scope'));Result.Expected:=ReadPair(Field(N,'expected'));Result.Relations:=C2ReadRelations(Field(N,'relations'))end
 else if K='rebind'then begin Shape(N,jkObject,7);Result.Kind:=rdv2roRebind;Result.Scope:=ReadScope(Field(N,'scope'));Result.Registry:=ReadUInt(N,'registry');Result.Expected:=ReadPair(Field(N,'expected'));Result.Actual:=ReadPair(Field(N,'actual'));Result.Relations:=C2ReadRelations(Field(N,'relations'))end
 else if K='state'then begin Shape(N,jkObject,3);Result.Kind:=rdv2roState;Result.Scope:=ReadScope(Field(N,'scope'))end
 else if(K='child')or(K='begin_read')or(K='returned')or(K='reject')or(K='cancel')then begin
  Shape(N,jkObject,3);if K='child'then Result.Kind:=rdv2roChild else if K='begin_read'then Result.Kind:=rdv2roBegin else if K='returned'then Result.Kind:=rdv2roReturned
  else if K='reject'then Result.Kind:=rdv2roReject else Result.Kind:=rdv2roCancel;Result.Token:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'))
 end else if K='resolve'then begin Shape(N,jkObject,8);Result.Kind:=rdv2roResolve;Result.Token:=ReadRuneIntegratedDetailTreeTokenValue(Field(N,'token'));
  Result.Detached:=V2ReadSnapshot(N,Result.Token,True);Result.Witness:=Result.Detached.Witness
 end else if(K='adopt')or(K='discard')then begin
  if K='adopt'then begin Shape(N,jkObject,4);Result.Kind:=rdv2roAdopt;Result.Witness:=V2ReadWitness(Field(N,'witness'))end
  else begin Shape(N,jkObject,3);Result.Kind:=rdv2roDiscard end;Result.Publication:=C2ReadPublication(Field(N,'publication'))
 end else if(K='child_current')or(K='collapse')then begin
  Shape(N,jkObject,5);if K='child_current'then Result.Kind:=rdv2roChildCurrent else Result.Kind:=rdv2roCollapse;Result.Branch:=C2ReadBranch(Field(N,'branch'));Result.Publication:=C2ReadPublication(Field(N,'publication'));Result.Expected:=ReadPair(Field(N,'expected'))
 end else if K='disable'then begin Shape(N,jkObject,4);Result.Kind:=rdv2roDisable;Result.Scope:=ReadScope(Field(N,'scope'));Result.Registry:=ReadUInt(N,'registry')end
 else if K='ack'then begin Result.Kind:=rdv2roAck;Result.Terminal:=V2ReadFamilyTerminal(Field(N,'terminal'));if Result.Terminal.Kind<>rdv2fuRead then Bad('C2 V2 not read ACK');
  if Result.Terminal.Read.Kind=ridttkMounted then begin Shape(N,jkObject,4);Result.Witness:=V2ReadWitness(Field(N,'witness'))end else Shape(N,jkObject,3)
 end else Bad('C2 V2 family request kind');
 Result.Validate
 finally D.Free end
end;

end.
