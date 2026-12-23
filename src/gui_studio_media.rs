// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Display a real, local, silent MP4 using Rune's native Player and an
//! aspect-aware Kit viewport. No URL/path source, system audio, virtual transport
//! clock, playback-on-mount or continuously published seek position.
use super::{Origin, VideoMode, WindowState};
use crate::rich_controls::{Input, MediaSource, MediaSpec, MediaStatus, Transport};
use rune::{el, text, El, MediaStream, Player, PlayerState, SurfaceFit, Tx};
use rune_kit_core::{
    media_viewer::{AspectRatio, MediaViewer, MediaViewerState},
    Button, Slider,
};
use std::rc::Rc;
use std::sync::Arc;
use std::time::{Duration, Instant};

const CPU_ERROR: &str = "Video playback requires a GPU renderer. Start the window with Auto or GPU; CPU rendering remains available for other controls.";
const HANDOVER_ERROR: &str =
    "No GPU video surface became available. The rest of the window remains on the CPU renderer.";
// Allow the normal Rune handover one hard frame; while it opens/fails the other
// controls must render and respond on CPU. Never change the owner's renderer policy.
const PROBE_WINDOW: Duration = Duration::from_millis(80);
const HANDOVER_LIMIT: Duration = Duration::from_secs(5);
const RESUME_LIMIT: Duration = Duration::from_secs(12);

/// A new decoder has no memory of the previous native surface. Keep it paused
/// until its *presented* timestamp, not its optimistic transport clock, reaches
/// the last confirmed cursor. This belongs to this Entry/session only.
struct Resume {
    at: u64,
    since: Instant,
    retried_after_metadata: bool,
}
fn ms(seconds: f64) -> u64 {
    if !seconds.is_finite() || seconds <= 0. {
        0
    } else {
        (seconds * 1000.).round() as u64
    }
}
fn same_source(a: &Option<Arc<MediaSource>>, b: &Option<Arc<MediaSource>>) -> bool {
    match (a, b) {
        (Some(a), Some(b)) => Arc::ptr_eq(a, b),
        (None, None) => true,
        _ => false,
    }
}
#[derive(Clone, PartialEq, Eq)]
struct Pending {
    status: MediaStatus,
    duration: Option<u64>,
    position: u64,
    error: Option<String>,
    intent: (Transport, u64),
}
type Report = (String, u64, MediaStatus, Option<u64>, u64, Option<String>);
#[derive(Default)]
pub(super) struct Entry {
    pending: Option<Pending>,
    viewer: MediaViewerState,
    source: Option<Arc<MediaSource>>,
    pub(super) player: Option<Player>,
    lifetime: Rc<()>,
    scope: u64,
    rev: u64,
    requested: Transport,
    requested_ms: u64,
    observed_receipt: Option<u64>,
    noted: Option<(MediaStatus, Option<u64>, Option<String>)>,
    shown_ms: u64,
    scrub: Option<u64>,
    next_check: Option<Instant>,
    surface_since: Option<Instant>,
    probe_surface: bool,
    issue: Option<&'static str>,
    seek_started: Option<Instant>,
    resume: Option<Resume>,
}
impl Drop for Entry {
    fn drop(&mut self) {
        self.park();
    }
}
impl Entry {
    fn park(&mut self) {
        if let Some(p) = self.player.take() {
            p.pause();
        }
        self.scrub = None;
        self.surface_since = None;
        self.probe_surface = false;
        self.issue = None;
        self.pending = None;
        self.next_check = None;
        self.seek_started = None;
        self.resume = None;
    }
    pub(super) fn sync(
        &mut self,
        m: &MediaSpec,
        scope: u64,
        rev: u64,
        available: bool,
        mode: VideoMode,
    ) {
        let switched = !same_source(&self.source, &m.source);
        let scope_changed = self.scope != scope;
        if switched || scope_changed {
            self.park();
            self.lifetime = Rc::new(());
            self.noted = None;
            self.observed_receipt = None;
            self.viewer = Default::default();
            self.shown_ms = m.position_ms;
        }
        let prior = (self.requested, self.requested_ms);
        let old_rev = self.rev;
        self.source = m.source.clone();
        self.scope = scope;
        self.rev = rev;
        self.requested = m.transport;
        self.requested_ms = m.position_ms;
        let observed = self.observed_receipt.take() == Some(rev);
        if !available || self.source.is_none() {
            self.park();
            return;
        }
        // Installing/replacing an authored clip is not a seek on the new clip.
        if (switched || scope_changed) && m.transport == Transport::Stopped && m.position_ms == 0 {
            return;
        }
        if observed || (old_rev == rev && !switched && !scope_changed) {
            return;
        }
        let seek = m.position_ms != prior.1;
        let command = m.transport != prior.0 || seek;
        if !command {
            return;
        }
        // A new explicit seek/transport supersedes an unacknowledged sample of the old one.
        self.pending = None;
        if mode == VideoMode::Cpu && (m.transport == Transport::Playing || seek) {
            self.park();
            self.issue = Some(CPU_ERROR);
            return;
        }
        // Authoring, focusing, showing or merely inspecting this widget cannot start a
        // decoder. A source change is stopped by schema; restoring a window never
        // resumes playback on its own.
        let reopening = self.player.is_none()
            || self
                .player
                .as_ref()
                .is_some_and(|p| matches!(p.state(), PlayerState::Failed(_)));
        let was_restoring = self.resume.take().is_some();
        if reopening {
            if m.transport == Transport::Stopped && !seek {
                return;
            }
            let src = self.source.as_ref().unwrap();
            let stream = MediaStream::from_bytes(src.bytes.clone(), "video/mp4", "mp4");
            self.player = Some(Player::video_only(stream));
            if mode == VideoMode::Negotiate {
                self.surface_since = Some(Instant::now());
                self.probe_surface = true;
            }
            self.noted = None;
            self.shown_ms = m.position_ms;
        }
        let p = self.player.as_ref().unwrap();
        match m.transport {
            Transport::Stopped => {
                p.pause();
                p.seek(m.position_ms as f64 / 1000.);
                self.seek_started = Some(Instant::now());
            }
            Transport::Paused => {
                p.pause();
                if seek || (reopening && m.position_ms != 0) {
                    p.seek(m.position_ms as f64 / 1000.);
                    self.seek_started = Some(Instant::now());
                }
            }
            Transport::Playing if (reopening || was_restoring) && m.position_ms != 0 => {
                p.pause();
                p.seek(m.position_ms as f64 / 1000.);
                self.resume = Some(Resume {
                    at: m.position_ms,
                    since: Instant::now(),
                    retried_after_metadata: false,
                });
            }
            Transport::Playing => {
                if seek {
                    p.seek(m.position_ms as f64 / 1000.);
                    self.seek_started = Some(Instant::now());
                }
                if reopening
                    || was_restoring
                    || prior.0 != Transport::Playing
                    || switched
                    || old_rev == 0
                {
                    p.play();
                }
            }
        }
        self.scrub = None;
        self.next_check = Some(Instant::now());
    }
    fn position(&self) -> u64 {
        if let Some(resume) = &self.resume {
            // Metadata can arrive between sync, a visibility change and the next tick.
            return self
                .player
                .as_ref()
                .and_then(Player::duration)
                .map(ms)
                .map_or(resume.at, |duration| duration.min(resume.at));
        }
        self.player
            .as_ref()
            .map(|p| {
                let v = ms(p.time());
                p.duration().map(ms).map_or(v, |d| v.min(d))
            })
            .unwrap_or(self.shown_ms)
    }
}
fn position(s: &WindowState, name: &str) -> u64 {
    s.studio.media.get(name).map_or(0, Entry::position)
}
fn status_text(m: &MediaSpec) -> String {
    if let Some(error) = &m.error {
        return format!("Playback error: {error}");
    }
    if m.source.is_none() {
        return "No video loaded".into();
    }
    match m.status {
        MediaStatus::Unloaded => "Stopped",
        MediaStatus::Loading => "Opening video\u{2026}",
        MediaStatus::Ready => "Ready",
        MediaStatus::Playing => "Playing",
        MediaStatus::Paused => "Paused",
        MediaStatus::Ended => "Ended",
        MediaStatus::Error => "Playback error",
    }
    .into()
}
fn clock(ms: u64) -> String {
    format!("{}:{:02}.{:01}", ms / 60000, ms / 1000 % 60, ms / 100 % 10)
}
pub(super) fn control(
    s: &WindowState,
    m: &MediaSpec,
    t: Origin,
    frame: El,
    sz: (f32, f32),
    en: bool,
) -> El {
    let Some(e) = s.studio.media.get(&t.name) else {
        return frame;
    };
    let (w, h) = (sz.0.max(1.), sz.1.max(1.));
    let k = s.theme.kit();
    let wide = w >= 440.;
    let footer = if wide { 66. } else { 90. };
    let stage_h = (h - footer).max(1.);
    let key = t.key();
    let lifetime = e.lifetime.clone();
    let name = t.name.clone();
    let mode = s.studio.video_mode();
    let surface = mode == VideoMode::Gpu || (mode == VideoMode::Negotiate && e.probe_surface);
    let primary = if let Some(p) = e.player.as_ref().filter(|_| surface) {
        el().w_full()
            .h_full()
            .video(p, SurfaceFit::Fit)
            .key(format!("{key}-video"))
    } else {
        el().w_full().h_full().fill(k.c.bg_base)
    };
    // Mount the real native surface so its paused preroll/seek can make progress.
    // Mask its initial poster until the decoder displays the requested frame.
    let primary = if e.resume.is_some() {
        el().w_full()
            .h_full()
            .child(primary.absolute(0., 0.))
            .child(el().absolute(0., 0.).w_full().h_full().fill(k.c.bg_base))
    } else {
        primary
    };
    let viewer = MediaViewer::new(
        move |s: &mut WindowState| {
            if let Some(e) = s
                .studio
                .media
                .get_mut(&name)
                .filter(|e| Rc::ptr_eq(&lifetime, &e.lifetime))
            {
                &mut e.viewer
            } else {
                &mut s.studio.media_scratch
            }
        },
        primary,
    )
    .key(format!("{key}-viewer"))
    .label(&m.label)
    .show_badges(false)
    .read_only(true)
    .build(&e.viewer, [w, stage_h], k);
    // This SDK surface is a transport for one movie, not the Kit's two-take
    // annotation desk. Keyboard commands belong to the transport below, not
    // to the Kit's independent virtual frame counter or empty B pane.
    let mut body = rune::col().size(w, h).clip_soft(0.).child(viewer.inert());
    let transport = rune::row().gap(4.);
    let active = en && m.source.is_some();
    let mut buttons = transport;
    for (name, cmd, disabled) in [
        (
            "Play",
            Transport::Playing,
            m.transport == Transport::Playing,
        ),
        (
            "Pause",
            Transport::Paused,
            m.transport != Transport::Playing,
        ),
        (
            "Stop",
            Transport::Stopped,
            m.transport == Transport::Stopped && m.position_ms == 0,
        ),
    ] {
        let mut b = Button::new(name).disabled(!active || disabled);
        if active && !disabled {
            let at = Origin {
                name: t.name.clone(),
                stamp: t.stamp,
                revision: t.revision,
            };
            let replay = matches!(m.status, MediaStatus::Ended | MediaStatus::Error);
            b = b.on_press(move |s: &mut WindowState, _tx: &mut Tx| {
                let now = if cmd == Transport::Stopped || (cmd == Transport::Playing && replay) {
                    0
                } else {
                    position(s, &at.name)
                };
                at.dispatch(
                    s,
                    Input::MediaTransport {
                        transport: cmd,
                        position_ms: now,
                    },
                    true,
                );
                s.refresh();
            });
        }
        buttons = buttons.child(b.build(k).key(format!("{key}-{name}")).press_on_return());
    }
    let dur = m.duration_ms.unwrap_or(0);
    let at = e.scrub.unwrap_or(e.shown_ms);
    let mut slider = Slider::new(format!("{key}-seek"), at.min(dur) as f32)
        .range(0.0..=dur.max(1) as f32)
        .keyboard_step(1000.)
        .label("Seek video")
        .hide_label()
        .width(if wide {
            (w - 238.).max(40.)
        } else {
            (w - 8.).max(40.)
        })
        .disabled(!active || dur == 0);
    if active && dur > 0 {
        let c = Origin {
            name: t.name.clone(),
            stamp: t.stamp,
            revision: t.revision,
        };
        slider = slider
            .on_change_tx(move |s: &mut WindowState, v, done, _tx| {
                if !c.valid(s) {
                    return;
                }
                let pos = (v.round() as u64).min(dur);
                if let Some(e) = s.studio.media.get_mut(&c.name) {
                    e.scrub = (!done).then_some(pos);
                }
                if done {
                    c.dispatch(s, Input::MediaSeek { position_ms: pos }, true);
                    s.refresh();
                }
            })
            .on_cancel_tx({
                let name = t.name.clone();
                move |s: &mut WindowState, _| {
                    if let Some(e) = s.studio.media.get_mut(&name) {
                        e.scrub = None;
                    }
                }
            });
    }
    if wide {
        body = body.child(buttons.child(slider.build(k)));
    } else {
        body = body.child(buttons).child(slider.build(k));
    }
    let total = m.duration_ms.map(clock).unwrap_or_else(|| "?:??".into());
    let display = format!("{} \u{00b7} {} / {}", status_text(m), clock(at), total);
    let caption = text(display.clone())
        .key(format!("{key}-status"))
        .role("status")
        .label(display)
        .color(k.c.text_base)
        .font(rune::TextStyle::new(13., 400.));
    frame.child(body.child(caption))
}
// Save observations on their actual session before calling any owner. A callback for A
// may synchronously patch B's caption (new revision) or replace/disable B (retired
// session). Only the former may still receive B's original observation.
fn deliver(s: &mut WindowState, reports: Vec<Report>, mut tx: Option<&mut Tx>) -> bool {
    for (name, rev, status, duration, position, error) in reports {
        if let Some(e) = s.studio.media.get_mut(&name).filter(|e| e.rev == rev) {
            e.pending = Some(Pending {
                status,
                duration,
                position,
                error,
                intent: (e.requested, e.requested_ms),
            });
        }
    }
    let todo: Vec<_> = s
        .studio
        .media
        .iter()
        .filter(|(_, e)| e.pending.is_some())
        .map(|(n, e)| (n.clone(), e.lifetime.clone()))
        .collect();
    let mut dirty = false;
    for (name, session) in todo {
        // Refresh exact revision after earlier callbacks. Retry a genuinely raced
        // CAS on this same decoder, never an old source/scope/transport.
        for _ in 0..2 {
            let Some(e) = s
                .studio
                .media
                .get(&name)
                .filter(|e| Rc::ptr_eq(&e.lifetime, &session))
            else {
                break;
            };
            let Some(note) = e.pending.clone() else { break };
            if (e.requested, e.requested_ms) != note.intent {
                s.studio.media.get_mut(&name).unwrap().pending = None;
                break;
            }
            let rev = e.rev;
            let at = Origin::new(s, &name, rev);
            let receipt = at.dispatch(
                s,
                Input::MediaObserved {
                    status: note.status,
                    duration_ms: note.duration,
                    position_ms: note.position,
                    error: note.error.clone(),
                },
                false,
            );
            if let Some(accepted) = receipt {
                if let Some(e) = s
                    .studio
                    .media
                    .get_mut(&name)
                    .filter(|e| Rc::ptr_eq(&e.lifetime, &session))
                {
                    e.observed_receipt = Some(accepted);
                    e.noted = Some((note.status, note.duration, note.error));
                    e.pending = None;
                }
            }
            dirty |= s.refresh();
            if receipt.is_some() {
                break;
            }
            // A stable rejection is an inadmissible/stale native observation, not a
            // reason to spin. A newer revision retries only if sync kept this session.
            if let Some(e) = s
                .studio
                .media
                .get_mut(&name)
                .filter(|e| Rc::ptr_eq(&e.lifetime, &session))
            {
                if e.rev == rev {
                    e.pending = None;
                    break;
                }
            }
        }
    }
    if s.studio.media.values().any(|e| e.pending.is_some()) {
        if let Some(tx) = tx.as_mut() {
            tx.wake_after(Duration::from_millis(32));
        }
    }
    dirty
}
pub(super) fn suspend(s: &mut WindowState) {
    let mut commits = Vec::new();
    for (name, e) in &mut s.studio.media {
        if let Some(p) = e.player.as_ref() {
            let pos = e.position();
            if e.requested == Transport::Playing {
                commits.push((
                    name.clone(),
                    e.rev,
                    MediaStatus::Paused,
                    p.duration().map(ms),
                    pos,
                    None,
                ));
            }
            e.shown_ms = pos;
        }
        e.park();
    }
    deliver(s, commits, None);
}
pub(super) fn tick(s: &mut WindowState, tx: &mut Tx) -> bool {
    let now = Instant::now();
    let mut actions = vec![];
    let mut redraw = false;
    let mode = s.studio.video_mode();
    for (name, e) in &mut s.studio.media {
        if e.pending.is_some() {
            continue;
        }
        if let Some(err) = e.issue.take() {
            actions.push((
                name.clone(),
                e.rev,
                MediaStatus::Error,
                None,
                e.shown_ms,
                Some(err.into()),
            ));
            continue;
        }
        if e.player.is_none() {
            continue;
        }
        if mode != VideoMode::Gpu {
            let since = *e.surface_since.get_or_insert(now);
            let elapsed = now.saturating_duration_since(since);
            if mode == VideoMode::Cpu || elapsed >= HANDOVER_LIMIT {
                let at = e.position();
                let duration = e.player.as_ref().and_then(Player::duration).map(ms);
                e.park();
                actions.push((
                    name.clone(),
                    e.rev,
                    MediaStatus::Error,
                    duration,
                    at,
                    Some(
                        if mode == VideoMode::Cpu {
                            CPU_ERROR
                        } else {
                            HANDOVER_ERROR
                        }
                        .into(),
                    ),
                ));
                redraw = true;
            } else {
                let probe = elapsed < PROBE_WINDOW;
                redraw |= e.probe_surface != probe;
                e.probe_surface = probe;
                let observation = (MediaStatus::Loading, None, None);
                if e.noted.as_ref() != Some(&observation) {
                    actions.push((
                        name.clone(),
                        e.rev,
                        MediaStatus::Loading,
                        None,
                        e.shown_ms,
                        None,
                    ));
                }
                tx.wake_after(if probe {
                    PROBE_WINDOW.saturating_sub(elapsed)
                } else {
                    Duration::from_millis(100)
                });
            }
            continue;
        }
        redraw |= e.surface_since.take().is_some();
        e.probe_surface = false;
        let p = e.player.as_ref().unwrap();
        if let Some(deadline) = e.next_check {
            if deadline > now {
                tx.wake_after(deadline - now);
                continue;
            }
        } else {
            continue;
        }
        if let Some(resume) = &mut e.resume {
            let native = p.state();
            let duration = p.duration().map(ms);
            let failure = if duration.is_some_and(|d| resume.at > d) {
                Some("The saved video position is past the end of this clip.")
            } else if resume.since.elapsed() >= RESUME_LIMIT {
                Some(
                    "The decoder did not reach the saved video position; playback was not resumed.",
                )
            } else {
                None
            };
            if matches!(native, PlayerState::Failed(_) | PlayerState::Ended) {
                // Preserve the genuine backend reason/endpoint; do not start a failed clip.
                e.resume = None;
                redraw = true;
            } else if let Some(reason) = failure {
                // Source duration was unknown when the owner requested this position.
                // Keep the rejection observable: canonical checkpoints never exceed duration.
                let at = duration.map_or(resume.at, |d| d.min(resume.at));
                e.park();
                actions.push((
                    name.clone(),
                    e.rev,
                    MediaStatus::Error,
                    duration,
                    at,
                    Some(reason.into()),
                ));
                redraw = true;
                continue;
            } else {
                let tolerance = p
                    .frame_duration()
                    .map(ms)
                    .filter(|step| *step > 0)
                    .unwrap_or(40)
                    .max(2);
                // A genuine low-rate frame may itself span several seconds.
                let tolerance = duration.map_or(tolerance, |length| tolerance.min(length));
                let landed = duration.is_some()
                    && !p.is_seeking()
                    && p.presented_time()
                        .map(ms)
                        .is_some_and(|pts| pts.abs_diff(resume.at) <= tolerance);
                if landed {
                    e.resume = None;
                    p.play();
                    redraw = true;
                } else if duration.is_some() && !resume.retried_after_metadata {
                    // A codec may discard commands issued before its metadata is known.
                    // Retry once while paused; polling never generates repeated seeks.
                    resume.retried_after_metadata = true;
                    p.seek(resume.at as f64 / 1000.);
                }
            }
        }
        let (status, error) = if e.resume.is_some() {
            (MediaStatus::Loading, None)
        } else {
            match p.state() {
                PlayerState::Loading => (MediaStatus::Loading, None),
                PlayerState::Ready if e.requested == Transport::Paused => {
                    (MediaStatus::Paused, None)
                }
                PlayerState::Ready => (MediaStatus::Ready, None),
                PlayerState::Playing => (MediaStatus::Playing, None),
                PlayerState::Ended => (MediaStatus::Ended, None),
                PlayerState::Failed(err) => {
                    let mut msg = String::new();
                    for c in err
                        .chars()
                        .filter(|c| !c.is_control() || *c == '\n' || *c == '\t')
                    {
                        if msg.len() + c.len_utf8() > 4095 {
                            break;
                        }
                        msg.push(c);
                    }
                    if msg.trim().is_empty() {
                        msg = "Native decoder rejected the clip".into();
                    }
                    (MediaStatus::Error, Some(msg))
                }
                _ => (
                    MediaStatus::Error,
                    Some("Unrecognized native player state".into()),
                ),
            }
        };
        let duration = p.duration().map(ms);
        let at = e.position();
        if e.shown_ms / 100 != at / 100 {
            e.shown_ms = at;
            redraw = true;
        }
        if let Some((w, h)) = p.natural_size() {
            let ar = AspectRatio::from_dimensions(w, h);
            if e.viewer.aspect() != ar {
                e.viewer.set_aspect(ar);
                redraw = true;
            }
        }
        let observation = (status, duration, error.clone());
        if e.noted.as_ref() != Some(&observation) {
            actions.push((name.clone(), e.rev, status, duration, at, error));
        }
        // A paused seek can finish asynchronously; bound the sample window even on
        // a platform that does not expose a seek-complete signal. Never spin in idle.
        if e.seek_started
            .is_some_and(|start| start.elapsed() >= Duration::from_secs(2) || !p.is_seeking())
        {
            e.seek_started = None;
        }
        let active = matches!(status, MediaStatus::Loading | MediaStatus::Playing)
            || (status == MediaStatus::Ready && e.requested == Transport::Playing)
            || e.seek_started.is_some();
        e.next_check = active.then(|| now + Duration::from_millis(100));
        if let Some(at) = e.next_check {
            tx.wake_after(at.saturating_duration_since(now));
        }
    }
    deliver(s, actions, Some(tx)) || redraw
}
