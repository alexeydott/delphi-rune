// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
use super::{
    checked, json, label, take, text, Arc, Code, Deserialize, Input, Map, Serialize, Value, STALE,
};
use serde::de::Error;
#[path = "rich_mp4.rs"]
mod mp4;
const MAX_BYTES: usize = 6 * 1024 * 1024;
// GStreamer timestamps are represented in nanoseconds.
const MAX_MS: u64 = (i64::MAX as u64) / 1_000_000;
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Transport {
    #[default]
    Stopped,
    Playing,
    Paused,
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum MediaStatus {
    #[default]
    Unloaded,
    Loading,
    Ready,
    Playing,
    Paused,
    Ended,
    Error,
}
#[derive(Clone, PartialEq, Eq, Serialize)]
pub(crate) struct MediaSource {
    pub mime: Arc<str>,
    pub data_base64: Arc<str>,
    #[serde(skip)]
    pub bytes: Arc<[u8]>,
}
impl std::fmt::Debug for MediaSource {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("MediaSource")
            .field("mime", &self.mime)
            .field("byte_count", &self.bytes.len())
            .finish()
    }
}
fn six(c: u8) -> Option<u8> {
    Some(match c {
        b'A'..=b'Z' => c - b'A',
        b'a'..=b'z' => c - b'a' + 26,
        b'0'..=b'9' => c - b'0' + 52,
        b'+' => 62,
        b'/' => 63,
        _ => return None,
    })
}
fn decode(s: &str) -> Result<Vec<u8>, Code> {
    use crate::{INVALID_SCHEMA as BAD, OUT_OF_RANGE};
    if s.len() > 4 * MAX_BYTES.div_ceil(3) {
        return Err(OUT_OF_RANGE);
    }
    if s.is_empty() || s.len() % 4 != 0 {
        return Err(BAD);
    }
    let mut out = Vec::with_capacity(s.len() / 4 * 3);
    for (i, p) in s.as_bytes().chunks_exact(4).enumerate() {
        let last = (i + 1) * 4 == s.len();
        let a = six(p[0]).ok_or(BAD)?;
        let b = six(p[1]).ok_or(BAD)?;
        out.push((a << 2) | (b >> 4));
        if p[2] == b'=' {
            if !last || p[3] != b'=' || b & 15 != 0 {
                return Err(BAD);
            }
            continue;
        }
        let c = six(p[2]).ok_or(BAD)?;
        out.push((b << 4) | (c >> 2));
        if p[3] == b'=' {
            if !last || c & 3 != 0 {
                return Err(BAD);
            }
            continue;
        }
        out.push((c << 6) | six(p[3]).ok_or(BAD)?)
    }
    Ok(out)
}
impl<'de> Deserialize<'de> for MediaSource {
    fn deserialize<D: serde::Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct Wire {
            mime: Arc<str>,
            data_base64: Arc<str>,
        }
        let s = Wire::deserialize(d)?;
        if &*s.mime != "video/mp4" {
            return Err(D::Error::custom(
                "only a self-contained video/mp4 is supported",
            ));
        }
        let mut bytes = decode(&s.data_base64)
            .map_err(|_| D::Error::custom("invalid or oversized canonical MP4 base64"))?;
        mp4::local_video(&mut bytes)
            .map_err(|_| D::Error::custom("not a supported self-contained AVC MP4"))?;
        Ok(Self {
            mime: s.mime,
            data_base64: s.data_base64,
            bytes: Arc::from(bytes),
        })
    }
}
#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct MediaSpec {
    pub label: String,
    #[serde(default)]
    pub source: Option<Arc<MediaSource>>,
    #[serde(default)]
    pub transport: Transport,
    #[serde(default)]
    pub position_ms: u64,
    #[serde(default)]
    pub status: MediaStatus,
    #[serde(default)]
    pub duration_ms: Option<u64>,
    #[serde(default)]
    pub error: Option<String>,
}
impl MediaSpec {
    pub(super) fn authored(&self) -> Result<(), Code> {
        checked(
            self.transport == Transport::Stopped
                && self.status == MediaStatus::Unloaded
                && self.duration_ms.is_none()
                && self.error.is_none()
                && self.position_ms == 0,
        )
    }
    pub(super) fn validate(&self) -> Result<(), Code> {
        label(&self.label)?;
        checked(
            self.position_ms <= MAX_MS
                && self
                    .duration_ms
                    .is_none_or(|d| d <= MAX_MS && self.position_ms <= d),
        )?;
        if self.source.is_none() {
            self.authored()?
        }
        if let Some(e) = &self.error {
            text(e, 4096, true, true)?
        }
        checked((self.status == MediaStatus::Error) == self.error.is_some())
    }
    pub(crate) fn quiet_pause(&mut self) -> bool {
        if self.transport != Transport::Playing {
            return false;
        }
        self.transport = Transport::Paused;
        // The player is discarded on withdrawal; do not pretend its last frames still play.
        if matches!(self.status, MediaStatus::Playing | MediaStatus::Loading) {
            self.status = MediaStatus::Paused
        }
        true
    }
    pub(super) fn patch(&mut self, s: &mut Map<String, Value>) -> Result<(), Code> {
        take(s, "label", &mut self.label)?;
        let mut src = self.source.clone();
        let explicit = take(s, "source", &mut src)?;
        let changed = explicit && src != self.source;
        if changed {
            self.source = src;
            self.transport = Transport::Stopped;
            self.position_ms = 0;
            self.status = MediaStatus::Unloaded;
            self.duration_ms = None;
            self.error = None;
        }
        let tr = take(s, "transport", &mut self.transport)?;
        let pos = take(s, "position_ms", &mut self.position_ms)?;
        if changed {
            checked(self.transport == Transport::Stopped && self.position_ms == 0)?
        }
        if tr && self.transport == Transport::Stopped {
            if pos {
                checked(self.position_ms == 0)?
            }
            self.position_ms = 0
        }
        Ok(())
    }
    pub(super) fn gesture(&mut self, v: Input) -> Result<(&'static str, Value), Code> {
        if self.source.is_none() {
            return Err(STALE);
        }
        let result = match v {
            Input::MediaTransport {
                transport,
                position_ms,
            } => {
                self.transport = transport;
                self.position_ms = if transport == Transport::Stopped {
                    0
                } else {
                    position_ms
                };
                let act = match transport {
                    Transport::Stopped => "stop",
                    Transport::Playing => "play",
                    Transport::Paused => "pause",
                };
                (
                    "control_change",
                    json!({"action":act,"transport":transport,"position_ms":self.position_ms}),
                )
            }
            Input::MediaSeek { position_ms } => {
                self.position_ms = position_ms;
                (
                    "control_change",
                    json!({"action":"seek","transport":self.transport,"position_ms":position_ms}),
                )
            }
            Input::MediaObserved {
                status,
                duration_ms,
                position_ms,
                error,
            } => {
                if status == MediaStatus::Playing && self.transport != Transport::Playing {
                    return Err(STALE);
                }
                // Repeated Play may fail with exactly the same decoder diagnostic.
                // Compare transport, not just status, before suppressing periodic observations.
                let settles_request = (matches!(status, MediaStatus::Ended | MediaStatus::Error)
                    && self.transport != Transport::Stopped)
                    || (status == MediaStatus::Paused && self.transport == Transport::Playing);
                if settles_request
                    || self.status != status
                    || self.duration_ms != duration_ms
                    || self.error != error
                {
                    self.status = status;
                    self.duration_ms = duration_ms;
                    self.error = error;
                    self.position_ms = position_ms;
                    match status {
                        MediaStatus::Ended | MediaStatus::Error => {
                            self.transport = Transport::Stopped
                        }
                        MediaStatus::Paused if self.transport == Transport::Playing => {
                            self.transport = Transport::Paused
                        }
                        _ => (),
                    }
                }
                (
                    "control_status",
                    json!({"action":"status","status":self.status,"duration_ms":self.duration_ms,"position_ms":self.position_ms,"error":self.error}),
                )
            }
            _ => return Err(crate::UNKNOWN_CONTROL),
        };
        self.validate().map_err(|_| STALE)?;
        Ok(result)
    }
}
