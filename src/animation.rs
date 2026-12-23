// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Per-control linear transport. Time advances on the monotonic host clock, not producer ticks.
use crate::{Code, UiNode, BAD_ARGUMENT, OUT_OF_RANGE, UNKNOWN_CONTROL};
use std::time::{Duration, Instant};

pub(crate) const QUERY: u32 = 0;
pub(crate) const PLAY: u32 = 1;
pub(crate) const PAUSE: u32 = 2;
pub(crate) const RESUME: u32 = 3;
pub(crate) const SEEK: u32 = 4;
pub(crate) const STOP: u32 = 5;
pub(crate) const DORMANT: u32 = 0;
pub(crate) const PLAYING: u32 = 1;
pub(crate) const PAUSED: u32 = 2;
pub(crate) const AT_TARGET: u32 = 3;
pub(crate) const STOPPED: u32 = 4;

/// Animation v1 ABI record: four fixed 32-bit fields, no pointers or compiler-specific enum layout.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default)]
pub struct AnimationInfo {
    pub phase: u32,
    pub position: f32,
    pub target: f32,
    pub remaining_ms: u32,
}

#[derive(Clone, Copy, Debug)]
pub(crate) struct Track {
    phase: u32,
    from: f32,
    target: f32,
    span: Duration,
    anchor: Instant,
}
impl Track {
    pub(crate) fn at(p: f32, now: Instant) -> Self {
        Self {
            phase: DORMANT,
            from: p,
            target: p,
            span: Duration::ZERO,
            anchor: now,
        }
    }
    fn remaining(&self, now: Instant) -> Duration {
        if self.phase == PLAYING {
            self.span
                .saturating_sub(now.saturating_duration_since(self.anchor))
        } else {
            self.span
        }
    }
    pub(crate) fn info(&self, now: Instant) -> AnimationInfo {
        let left = self.remaining(now);
        let done = self.phase == PLAYING && left.is_zero();
        let position = if done {
            self.target
        } else if self.phase == PLAYING {
            let t = 1. - left.as_secs_f64() / self.span.as_secs_f64();
            (self.from as f64 + (self.target as f64 - self.from as f64) * t) as f32
        } else {
            self.from
        };
        AnimationInfo {
            phase: if done { AT_TARGET } else { self.phase },
            position,
            target: self.target,
            remaining_ms: left.as_nanos().div_ceil(1_000_000) as u32,
        }
    }
    pub(crate) fn command(
        &mut self,
        now: Instant,
        op: u32,
        value: f32,
        ms: u32,
    ) -> Result<bool, Code> {
        if !matches!(op, PLAY | PAUSE | RESUME | SEEK | STOP) {
            return Err(BAD_ARGUMENT);
        }
        if !value.is_finite() || !(0.0..=1.0).contains(&value) {
            return Err(OUT_OF_RANGE);
        }
        if (op != PLAY && ms != 0) || (!matches!(op, PLAY | SEEK) && value != 0.) {
            return Err(BAD_ARGUMENT);
        }
        let previous = self.info(now);
        match op {
            PLAY => {
                if previous.phase == AT_TARGET && previous.position == value {
                    return Ok(false);
                }
                self.from = previous.position;
                self.target = value;
                self.span = Duration::from_millis(ms.into());
                self.anchor = now;
                if self.from == self.target || ms == 0 {
                    self.from = value;
                    self.span = Duration::ZERO;
                    self.phase = AT_TARGET;
                } else {
                    self.phase = PLAYING;
                }
            }
            PAUSE => {
                if previous.phase != PLAYING {
                    return Ok(false);
                }
                self.span = self.remaining(now);
                self.from = previous.position;
                self.phase = PAUSED;
            }
            RESUME => {
                if self.phase != PAUSED || self.span.is_zero() {
                    return Ok(false);
                }
                self.anchor = now;
                self.phase = PLAYING;
            }
            SEEK if matches!(previous.phase, PLAYING | PAUSED)
                && !self.span.is_zero()
                && self.from != self.target =>
            {
                let d = (self.target as f64 - self.from as f64).abs();
                let left = (self.target as f64 - value as f64).abs();
                self.span = Duration::from_secs_f64(
                    (self.span.as_secs_f64() * left / d).min(u32::MAX as f64 / 1000.),
                );
                self.anchor = now;
                self.from = value;
                self.phase = if self.span.is_zero() {
                    AT_TARGET
                } else {
                    previous.phase
                };
            }
            SEEK | STOP => {
                let v = if op == STOP { 0. } else { value };
                let phase = if op == STOP { STOPPED } else { PAUSED };
                if previous.phase == phase
                    && self.from == v
                    && self.target == v
                    && self.span.is_zero()
                {
                    return Ok(false);
                }
                *self = Self {
                    phase,
                    ..Self::at(v, now)
                };
            }
            _ => unreachable!(),
        }
        Ok(true)
    }
}
pub(crate) fn configured(n: &UiNode) -> bool {
    n.event_graphics
        .as_ref()
        .is_some_and(|o| o.motion.is_some() || o.opacity_motion.is_some())
}
pub(crate) fn baseline(n: &UiNode) -> f32 {
    n.value.clamp(0., 1.)
}
pub(crate) fn sample(n: &UiNode, now: Instant) -> Result<AnimationInfo, Code> {
    if !configured(n) {
        return Err(UNKNOWN_CONTROL);
    }
    let saved = n.event_graphics.as_ref().and_then(|o| o.transport);
    Ok(saved
        .unwrap_or_else(|| Track::at(baseline(n), now))
        .info(now))
}
pub(crate) fn apply(n: &mut UiNode, now: Instant, op: u32, v: f32, ms: u32) -> Result<bool, Code> {
    if !configured(n) {
        return Err(UNKNOWN_CONTROL);
    }
    let baseline = baseline(n);
    let graphics = n.event_graphics.as_mut().unwrap();
    let mut t = graphics
        .transport
        .unwrap_or_else(|| Track::at(baseline, now));
    let changed = t.command(now, op, v, ms)?;
    if changed {
        graphics.transport = Some(t)
    }
    Ok(changed)
}
pub(crate) fn visual_position(n: &UiNode) -> f32 {
    n.event_graphics
        .as_ref()
        .and_then(|e| e.transport)
        .map_or_else(|| baseline(n), |t| t.info(Instant::now()).position)
}
pub(crate) fn freeze(n: &mut UiNode, now: Instant) {
    if let Some(t) = n.event_graphics.as_mut().and_then(|o| o.transport.as_mut()) {
        *t = Track::at(t.info(now).position, now);
    }
    for c in &mut n.children {
        freeze(c, now)
    }
}
pub(crate) fn opacity_factor(n: &UiNode, p: f32) -> f32 {
    n.event_graphics
        .as_ref()
        .and_then(|e| e.opacity_motion)
        .map_or(1., |[lo, hi]| (hi - lo).mul_add(p, lo))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn transport_is_time_based_and_direction_reversible() {
        let a = Instant::now();
        let t = |m| a + Duration::from_millis(m);
        let mut x = Track::at(0., a);
        assert!(x.command(t(0), PLAY, 1., 1000).unwrap());
        assert_eq!(x.info(t(250)).position, 0.25);
        assert!(x.command(t(250), PAUSE, 0., 0).unwrap());
        assert_eq!(x.info(t(9000)).position, 0.25);
        assert_eq!(x.info(t(9000)).remaining_ms, 750);
        assert!(!x.command(t(9000), PAUSE, 0., 0).unwrap());
        assert!(x.command(t(9000), RESUME, 0., 0).unwrap());
        assert_eq!(x.info(t(9250)).position, 0.5);
        assert!(x.command(t(9250), PLAY, 0., 500).unwrap());
        assert_eq!(x.info(t(9500)).position, 0.25);
        assert_eq!(x.info(t(10000)).phase, AT_TARGET);
        assert!(x.command(t(10000), SEEK, 0.625, 0).unwrap());
        assert_eq!(x.info(t(20000)).position, 0.625);
        assert!(!x.command(t(20000), RESUME, 0., 0).unwrap());
        assert!(x.command(t(20000), STOP, 0., 0).unwrap());
        assert_eq!(x.info(t(20000)).position, 0.);
        assert_eq!(x.info(t(20000)).phase, STOPPED);
    }
    #[test]
    fn seek_preserves_transport_and_rate() {
        let a = Instant::now();
        let mut x = Track::at(0., a);
        let b = a + Duration::from_millis(100);
        x.command(a, PLAY, 1., 1000).unwrap();
        x.command(b, SEEK, 0.5, 0).unwrap();
        assert_eq!(x.info(b).remaining_ms, 500);
        x.command(b, PAUSE, 0., 0).unwrap();
        x.command(b, SEEK, 0.75, 0).unwrap();
        assert_eq!(x.info(b).phase, PAUSED);
        assert_eq!(x.info(b).remaining_ms, 250);
        x.command(b, RESUME, 0., 0).unwrap();
        assert_eq!(x.info(b + Duration::from_millis(125)).position, 0.875);
    }
    #[test]
    fn invalid_and_redundant_commands_are_atomic() {
        let a = Instant::now();
        let mut x = Track::at(0.5, a);
        for (op, v, ms) in [
            (PLAY, f32::NAN, 1),
            (PLAY, 1.1, 2),
            (PAUSE, 1., 0),
            (SEEK, 1., 1),
            (81, 0., 0),
        ] {
            assert!(x.command(a, op, v, ms).is_err());
            assert_eq!(x.info(a).phase, DORMANT);
            assert_eq!(x.info(a).position, 0.5);
        }
        assert!(x.command(a, PLAY, 0., 0).unwrap());
        assert_eq!(x.info(a).phase, AT_TARGET);
        assert_eq!(x.info(a).position, 0.);
        x.command(a, PLAY, 1., u32::MAX).unwrap();
        assert_eq!(x.info(a).remaining_ms, u32::MAX);
    }
}
