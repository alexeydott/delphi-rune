// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Physical renderer description for opt-in native frame observers on desktop.
use rune::RenderTier;
use std::time::Instant;

#[derive(Default)]
pub(super) struct BackendTracker {
    tier: Option<Option<RenderTier>>,
    next_probe: Option<Instant>,
    adapter: Option<String>,
}
impl BackendTracker {
    // All callers are explicit benchmark observers. Stable CPU never reads a clock
    // or probes a GPU. A GPU tier transition probes its adapter immediately; both
    // missing and known descriptions are sampled at most once per second thereafter.
    pub(super) fn observe(
        &mut self,
        tier: Option<RenderTier>,
        adapter: impl FnOnce() -> Option<String>,
    ) -> Option<String> {
        self.observe_with(tier, Instant::now, adapter)
    }
    fn observe_with(
        &mut self,
        tier: Option<RenderTier>,
        now: impl FnOnce() -> Instant,
        adapter: impl FnOnce() -> Option<String>,
    ) -> Option<String> {
        let changed_tier = self.tier != Some(tier);
        let gpu = matches!(tier, Some(RenderTier::SoftwareGpu | RenderTier::HardwareGpu));
        let next = if gpu {
            let at = now();
            if !changed_tier && self.next_probe.is_some_and(|due| at < due) {
                return None;
            }
            self.next_probe = Some(at + std::time::Duration::from_secs(1));
            adapter().filter(|s| !s.trim().is_empty())
        } else {
            if !changed_tier { return None; }
            self.next_probe = None;
            None
        };
        let changed = changed_tier || self.adapter != next;
        self.tier = Some(tier);
        if !changed { return None; }
        self.adapter = next;
        let name = match tier {
            Some(RenderTier::HardwareGpu) => "HardwareGpu",
            Some(RenderTier::SoftwareGpu) => "SoftwareGpu",
            Some(RenderTier::SoftwareCpu) => "SoftwareCpu",
            _ => "Unknown",
        };
        Some(match &self.adapter {
            Some(a) => format!("{name} {a}"),
            None => name.to_owned(),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_adapter_is_throttled_and_identity_changes_inside_one_tier_are_reported() {
        let mut b = BackendTracker::default();
        let base = Instant::now();
        let time = |ms| move || base + std::time::Duration::from_millis(ms);
        let gpu = Some(RenderTier::HardwareGpu);
        let cpu = Some(RenderTier::SoftwareCpu);
        assert_eq!(b.observe_with(None, || panic!(), || panic!()).as_deref(), Some("Unknown"));
        assert_eq!(b.observe_with(gpu, time(0), || None).as_deref(), Some("HardwareGpu"));
        assert_eq!(b.observe_with(gpu, time(999), || panic!()), None);
        assert_eq!(b.observe_with(gpu, time(1000), || Some("Dx12 NVIDIA".into())).as_deref(), Some("HardwareGpu Dx12 NVIDIA"));
        assert_eq!(b.observe_with(gpu, time(1500), || panic!()), None);
        assert_eq!(b.observe_with(gpu, time(2000), || Some("Dx12 NVIDIA".into())), None);
        assert_eq!(b.observe_with(gpu, time(3000), || Some("Dx12 Intel".into())).as_deref(), Some("HardwareGpu Dx12 Intel"));
        assert_eq!(b.observe_with(gpu, time(4000), || Some(" ".into())).as_deref(), Some("HardwareGpu"));
        assert_eq!(b.observe_with(cpu, || panic!(), || panic!()).as_deref(), Some("SoftwareCpu"));
        assert_eq!(b.observe_with(cpu, || panic!(), || panic!()), None);
        assert_eq!(b.observe_with(gpu, time(4100), || Some("Dx12 AMD".into())).as_deref(), Some("HardwareGpu Dx12 AMD"));
    }
}
