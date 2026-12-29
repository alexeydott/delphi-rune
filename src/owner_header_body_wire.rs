// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Win64 strict D1 branch of the single integrated header exchange.
//! Exclusive named nested operation; requires the matched semantic contract.
use super::*;
use crate::host::{BodyWorkerRequest as Q,BodyWorkerReply as R};
use crate::owner_header::body::{BodyProjection,BodyReceipt,CompleteBodyCurrent as CompleteBodyCurrentRequest,BodyCurrentOp,BodyCurrentEffect};
use crate::owner_header::body_actor::{BodyTerminalIdentity,BodyTransaction};
use crate::owner_header_worker::D1PairRequest;

#[derive(Deserialize)]
#[serde(tag="op",rename_all="snake_case",deny_unknown_fields)]
pub(super) enum D1Wire{
    InstallAt{#[serde(deserialize_with="h::named")]scope:Scope,#[serde(deserialize_with="h::named")]expected_body:BodyStamp,
        #[serde(deserialize_with="h::named")]header:Header,#[serde(deserialize_with="h::named")]body_action_profile:BodyProjection,#[serde(deserialize_with="decode_nested_patch")]body:Patch},
    RefreshAt{#[serde(deserialize_with="h::named")]scope:Scope,#[serde(deserialize_with="h::named")]expected:PairStamp,
        #[serde(deserialize_with="h::named")]header:Header,#[serde(deserialize_with="h::named")]body_action_profile:BodyProjection,#[serde(deserialize_with="decode_nested_patch")]body:Patch},
    PublishHeaderPair{#[serde(deserialize_with="h::named")]receipt:Receipt,
        #[serde(deserialize_with="h::named")]header:Header,#[serde(deserialize_with="h::named")]body_action_profile:BodyProjection,#[serde(deserialize_with="decode_nested_patch")]body:Patch},
    PublishBodyPair{#[serde(deserialize_with="h::named")]receipt:BodyReceipt,
        #[serde(deserialize_with="h::named")]header:Header,#[serde(deserialize_with="h::named")]body_action_profile:BodyProjection,#[serde(deserialize_with="decode_nested_patch")]body:Patch},
    GetBodyTransaction{#[serde(deserialize_with="h::named")]receipt:BodyReceipt},
    ClaimBody{#[serde(deserialize_with="h::named")]receipt:BodyReceipt},
    BeginBody{#[serde(deserialize_with="h::named")]receipt:BodyReceipt},
    DeclineBody{#[serde(deserialize_with="h::named")]receipt:BodyReceipt},
    MarkBodyEffect{#[serde(deserialize_with="h::named")]receipt:BodyReceipt,effect:Effect},
    AdoptedBody{#[serde(deserialize_with="h::named")]receipt:BodyReceipt,#[serde(deserialize_with="h::named")]actual:PairStamp},
    FinishBody{#[serde(deserialize_with="h::named")]receipt:BodyReceipt},
    HoldBodyCleanup{#[serde(deserialize_with="h::named")]receipt:BodyReceipt},
    RetireBodyTransaction{#[serde(deserialize_with="h::named")]receipt:BodyReceipt},
    AckBodyTransaction{#[serde(deserialize_with="h::named")]terminal:BodyTerminalIdentity},
    CompleteBodyCurrent{#[serde(deserialize_with="h::named")]receipt:BodyReceipt,effect:BodyCurrentEffect,
        #[serde(deserialize_with="h::named")]header:Header,#[serde(deserialize_with="h::named")]body_action_profile:BodyProjection,#[serde(deserialize_with="decode_nested_patch")]body:Patch},
}

pub(super) fn parse(w:D1Wire)->Result<Q,Code>{
    use D1Wire::*;
    match w{
        InstallAt{scope,expected_body,header,body_action_profile,body} if scope.valid()&&expected_body.valid()&&expected_body.source_epoch==scope.owner_incarnation&&valid_body(&body,expected_body)=>{
            header.validate()?;Ok(Q::Pair(D1PairRequest::Install{scope,expected:expected_body,header,profile:body_action_profile,body}))
        },
        RefreshAt{scope,expected,header,body_action_profile,body} if scope.valid()&&expected.valid()&&expected.body.source_epoch==scope.owner_incarnation&&valid_body(&body,expected.body)=>{
            header.validate()?;Ok(Q::Pair(D1PairRequest::Refresh{scope,expected,header,profile:body_action_profile,body}))
        },
        PublishHeaderPair{receipt,header,body_action_profile,body} if receipt.valid()&&valid_body(&body,receipt.expected.body)=>{
            header.validate()?;Ok(Q::Pair(D1PairRequest::PublishHeader{receipt,header,profile:body_action_profile,body}))
        },
        PublishBodyPair{receipt,header,body_action_profile,body} if receipt.valid()&&valid_body(&body,receipt.expected.body)=>{
            header.validate()?;Ok(Q::Pair(D1PairRequest::PublishBody{receipt,header,profile:body_action_profile,body}))
        },
        GetBodyTransaction{receipt} if receipt.valid()=>Ok(Q::Get(receipt)),
        ClaimBody{receipt} if receipt.valid()=>Ok(Q::Claim(receipt)),
        BeginBody{receipt} if receipt.valid()=>Ok(Q::Begin(receipt)),
        DeclineBody{receipt} if receipt.valid()=>Ok(Q::Decline(receipt)),
        MarkBodyEffect{receipt,effect} if receipt.valid()&&effect!=Effect::Unchanged=>Ok(Q::Mark(receipt,effect)),
        AdoptedBody{receipt,actual} if receipt.valid()&&actual.valid()=>Ok(Q::Adopt(receipt,actual)),
        FinishBody{receipt} if receipt.valid()=>Ok(Q::Finish(receipt)),
        HoldBodyCleanup{receipt} if receipt.valid()=>Ok(Q::HoldCleanup(receipt)),
        RetireBodyTransaction{receipt} if receipt.valid()=>Ok(Q::Retire(receipt)),
        AckBodyTransaction{terminal} if terminal.definite()=>Ok(Q::AckIdentity(terminal)),
        CompleteBodyCurrent{receipt,effect,header,body_action_profile,body}=>{
            let r=CompleteBodyCurrentRequest{op:BodyCurrentOp::CompleteBodyCurrent,receipt,effect,header,body_action_profile,body};
            r.validate_shape()?;Ok(Q::Complete(r))
        },
        _=>Err(INVALID_SCHEMA),
    }
}
#[derive(Serialize)]struct BodyRead{transaction:Option<BodyTransaction>}
pub(crate) fn wire_reply(reply:R,read:bool)->Result<ResultWire,Code>{
    match(reply,read){
        (R::Transaction(transaction),true)=>encode(&BodyRead{transaction}),
        (R::Status,false)=>Ok(ResultWire::Status),
        (R::Current(done),false) if done.valid_shape()=>Ok(ResultWire::Status),
        _=>Err(crate::HOST_ERROR),
    }
}