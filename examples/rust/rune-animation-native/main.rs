// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
#![cfg_attr(all(windows, not(test)), windows_subsystem = "windows")]
//! Native Rune animation workload. Delphi, JSON, the C bridge and Atlas are not involved.
mod observer;
use observer::{Clock, Meter, Record};
use rune::{el, text, Align, AppSpec, Color, CpuFirst, Cursor, Curve, Cx, El, Live, TextStyle, Tx};
use std::{
    cell::OnceCell,
    ffi::OsString,
    fs::File,
    io,
    path::PathBuf,
    rc::Rc,
    time::{Duration, Instant},
};

const TITLE: &str = "Rune Animation - Rune";
const MIN_GRID: usize = 20;
const MAX_GRID: usize = 160;
const LEG: Duration = Duration::from_secs(1);
const BACK: u32 = 0x151A22;
const FILL: u32 = 0x58B6C7;
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Mode {
    Cpu,
    Gpu,
    Auto,
}
impl Mode {
    fn name(self) -> &'static str {
        match self {
            Self::Cpu => "cpu",
            Self::Gpu => "gpu",
            Self::Auto => "auto",
        }
    }
    fn policy(self) -> CpuFirst {
        match self {
            Self::Cpu => CpuFirst::Only,
            Self::Gpu => CpuFirst::Off,
            Self::Auto => CpuFirst::Auto,
        }
    }
}
#[derive(Clone, Copy, Debug)]
struct Grid {
    side: usize,
    scale: f32,
}
impl Grid {
    fn new(side: usize) -> Result<Self, String> {
        if !(MIN_GRID..=MAX_GRID).contains(&side) {
            return Err(format!("--grid must be {MIN_GRID}..{MAX_GRID}"));
        }
        Ok(Self {
            side,
            scale: 20.0 / side as f32,
        })
    }
    fn total(self) -> usize {
        self.side * self.side
    }
    fn position(self, i: usize) -> (f32, f32) {
        (
            30. + 44. * self.scale * (i % self.side) as f32,
            90. + 24. * self.scale * (i / self.side) as f32,
        )
    }
    fn size(self) -> (f32, f32) {
        (18. * self.scale, 12. * self.scale)
    }
    fn displacement(self) -> f32 {
        20. * self.scale
    }
}
fn unsigned_arg(name: &str, value: Option<OsString>) -> Result<usize, String> {
    let v = value.ok_or_else(|| format!("{name}: missing integer"))?;
    v.to_str()
        .filter(|s| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit()))
        .and_then(|s| s.parse().ok())
        .ok_or_else(|| format!("{name}: expected an unsigned decimal integer"))
}
struct Args {
    mode: Mode,
    grid: Grid,
    count: usize,
    load: bool,
    path: Option<PathBuf>,
}
impl Args {
    fn parse(args: impl IntoIterator<Item = OsString>) -> Result<Self, String> {
        let mut a = args.into_iter();
        let (mut mode, mut grid, mut count, mut load, mut path) = (None, None, None, false, None);
        while let Some(k) = a.next() {
            match k.to_str() {
                Some("--cpu" | "--gpu" | "--auto") if mode.is_none() => {
                    mode = Some(match k.to_str() {
                        Some("--cpu") => Mode::Cpu,
                        Some("--gpu") => Mode::Gpu,
                        _ => Mode::Auto,
                    })
                }
                Some("--grid") if grid.is_none() => {
                    grid = Some(unsigned_arg("--grid", a.next())?);
                }
                Some("--count") if count.is_none() => {
                    count = Some(unsigned_arg("--count", a.next())?);
                }
                Some("--load") if !load => load = true,
                Some("--trace") if path.is_none() => {
                    let p = PathBuf::from(a.next().ok_or("missing --trace path")?);
                    if !p.is_absolute() || p.file_name().is_none() {
                        return Err(
                            "--trace requires an absolute new filename; its directory must exist"
                                .into(),
                        );
                    }
                    path = Some(p);
                }
                _ => return Err(format!("invalid or repeated argument {k:?}")),
            }
        }
        let grid = Grid::new(grid.unwrap_or(MIN_GRID))?;
        let count = count.unwrap_or_else(|| grid.total());
        if !(1..=grid.total()).contains(&count) {
            return Err(format!(
                "--count must be 1..{} for --grid {}",
                grid.total(),
                grid.side
            ));
        }
        Ok(Self {
            mode: mode.unwrap_or(Mode::Auto),
            grid,
            count,
            load,
            path,
        })
    }
}
struct Track {
    offset: Live<[f32; 2]>,
    alpha: Live<f32>,
}
impl Track {
    fn new() -> Self {
        Self {
            offset: Live::new([0., 0.]),
            alpha: Live::new(1.),
        }
    }
    fn to(&self, forward: bool, dx: f32) {
        self.offset.set([if forward { dx } else { 0. }, 0.]);
        self.alpha.set(if forward { 0.35 } else { 1. });
    }
    fn reset(&self) {
        self.offset.snap([0., 0.]);
        self.alpha.snap(1.);
    }
    fn bind(&self, node: El) -> El {
        node.live_offset(self.offset.smooth_with(Curve::linear(LEG.as_secs_f32())))
            .live_opacity(self.alpha.smooth_with(Curve::linear(LEG.as_secs_f32())))
    }
}
#[derive(Clone, Copy)]
enum Change {
    Smaller,
    Larger,
    Percent(usize),
}
#[derive(Clone, Copy)]
struct Settings {
    grid: Grid,
    count: usize,
    share: (usize, usize),
}
impl Settings {
    fn new(grid: Grid, count: usize) -> Self {
        Self {
            grid,
            count,
            share: (count, grid.total()),
        }
    }
    /// Preserve the user's exact chosen fraction across small grids; do not feed a rounded
    /// small-grid count back into the next change (1/25,600 would otherwise become 64/25,600).
    fn change(&mut self, action: Change, locked: bool) -> bool {
        if locked {
            return false;
        }
        let levels = [20, 40, 80, 160];
        let side = match action {
            Change::Smaller => levels
                .into_iter()
                .rev()
                .find(|&n| n < self.grid.side)
                .unwrap_or(MIN_GRID),
            Change::Larger => levels
                .into_iter()
                .find(|&n| n > self.grid.side)
                .unwrap_or(MAX_GRID),
            Change::Percent(p) => {
                self.share = (p, 100);
                self.grid.side
            }
        };
        let grid = Grid::new(side).expect("preset already bounded by Grid");
        let (num, den) = self.share;
        let count = ((grid.total() * num + den / 2) / den).clamp(1, grid.total());
        let changed = side != self.grid.side || count != self.count;
        self.grid = grid;
        self.count = count;
        changed
    }
}
#[derive(Clone, Copy, PartialEq, Eq)]
enum Origin {
    Button,
    Auto,
    Close,
}
impl Origin {
    fn label(self) -> &'static str {
        match self {
            Self::Button => "button",
            Self::Auto => "auto",
            Self::Close => "close",
        }
    }
}
struct Scene {
    settings: Settings,
    fixed: bool,
    // Distinguish newly allocated live sources even across a rapid A -> B -> A.
    configuration: u64,
    tracks: OnceCell<Vec<Track>>,
    meter: Rc<Meter>,
    run_no: u64,
    leg_no: u64,
    due: Option<Instant>,
    pending_start: Option<Origin>,
}
impl Scene {
    fn locked(&self) -> bool {
        self.fixed || self.due.is_some() || self.pending_start.is_some()
    }
    fn visibility(&mut self, shown: bool, tx: &mut Tx) {
        // Rune notifies after evaluating all cover bits and iconic/zero-size state.
        // This records transitions even if both edges occur between external polls.
        self.meter.set_visible(shown);
        tx.live_only();
    }
    fn tracks(&self) -> &[Track] {
        self.tracks
            .get_or_init(|| (0..self.settings.count).map(|_| Track::new()).collect())
    }
    fn start(&mut self, tx: &mut Tx, trigger: Origin) {
        if self.due.is_some() {
            return;
        }
        // A very fast Start following a grid change cannot animate bindings from the old tree.
        let origin = if trigger == Origin::Button {
            Origin::Button
        } else {
            self.pending_start.unwrap_or(trigger)
        };
        if !tx.window_visible() || !self.meter.has_frame.get() || self.tracks.get().is_none() {
            self.pending_start = Some(origin);
            return;
        }
        self.pending_start = None;
        self.run_no += 1;
        self.leg_no = 0;
        self.meter.note(Record::Event(
            Clock::now(),
            "start",
            self.run_no,
            origin.label(),
        ));
        self.meter.run.set(self.run_no);
        self.submit(tx);
        self.meter.mark_title_dirty();
        self.meter
            .update_title(TITLE, self.settings.grid, self.settings.count, tx);
    }
    fn submit(&mut self, tx: &mut Tx) {
        let begin = Clock::now();
        let forward = self.leg_no % 2 == 0;
        let dx = self.settings.grid.displacement();
        for t in self.tracks() {
            t.to(forward, dx);
        }
        let end = Clock::now();
        // Do not reverse early when dispatch itself is expensive: the last submitted
        // target gets a full leg, matching the Delphi bridge's scheduling contract.
        let due = Instant::now() + LEG;
        self.meter.note(Record::Leg(
            self.run_no,
            self.leg_no,
            forward,
            begin,
            end,
            self.tracks().len(),
        ));
        // At most one boundary command per poll. A suspended window is not backfilled
        // with fabricated legs. The timer schedules the next command, NOT animation frames.
        self.due = Some(due);
        self.leg_no += 1;
        tx.wake_after(due.saturating_duration_since(Instant::now()));
    }
    fn stop(&mut self, origin: Origin, tx: &mut Tx) {
        self.pending_start = None;
        if self.due.take().is_none() {
            return;
        }
        self.meter.note(Record::Event(
            Clock::now(),
            "stop",
            self.run_no,
            origin.label(),
        ));
        let begin = Clock::now();
        for t in self.tracks() {
            t.reset();
        }
        self.meter.note(Record::Reset(
            self.run_no,
            begin,
            Clock::now(),
            self.tracks().len(),
        ));
        self.meter.run.set(0);
        self.meter.mark_title_dirty();
        // Confirm the idle state only after the actual reset, not after a posted input.
        if origin != Origin::Close && tx.window_visible() {
            self.meter
                .update_title(TITLE, self.settings.grid, self.settings.count, tx);
        }
    }
    fn configure(&mut self, action: Change, tx: &mut Tx) {
        let locked = self.locked();
        if self.settings.change(action, locked) {
            self.configuration = self.configuration.wrapping_add(1);
            self.tracks.take();
            self.meter.has_frame.set(false);
            self.meter.mark_title_dirty();
            // The input transaction normally commits a view. Only a genuinely changed
            // configuration replaces the cells and live tracks; no timer rebuilds them.
        } else {
            tx.live_only();
        }
    }
    fn poll(&mut self, tx: &mut Tx) {
        // Initial idle drawable must have installed the Live bindings before the first
        // published target; otherwise --load could attach at the destination (no motion).
        let shown = tx.window_visible();
        self.meter.set_visible(shown);
        if !shown {
            // No new leg, FPS sampling timer, or catch-up animation while unseen.
            return;
        }
        if let Some(origin) = self.pending_start {
            if self.meter.has_frame.get() {
                self.start(tx, origin);
            }
        }
        if let Some(due) = self.due {
            if Instant::now() >= due {
                self.submit(tx);
            } else {
                tx.wake_after(due.saturating_duration_since(Instant::now()));
            }
        }
        self.meter
            .update_title(TITLE, self.settings.grid, self.settings.count, tx);
    }
}
#[derive(Clone, Copy)]
enum Toolbar {
    Start,
    Stop,
    Configure(Change),
}
fn button(
    key: &'static str,
    caption: &'static str,
    name: &'static str,
    x: f32,
    y: f32,
    w: f32,
    action: Toolbar,
) -> El {
    el().key(key)
        .absolute(x, y)
        .size(w, 40.)
        .radius(6.)
        .fill(Color::srgb(0x315eab))
        .center()
        .role("button")
        .label(name)
        .focusable(true)
        .press_on_return()
        .cursor(Cursor::Pointer)
        .on_press(move |s: &mut Scene, tx: &mut Tx| match action {
            Toolbar::Start => {
                let locked = s.locked();
                s.start(tx, Origin::Button);
                if locked == s.locked() {
                    tx.live_only();
                }
            }
            Toolbar::Stop => {
                let locked = s.locked();
                s.stop(Origin::Button, tx);
                if locked == s.locked() {
                    tx.live_only();
                }
            }
            Toolbar::Configure(c) => s.configure(c, tx),
        })
        .child(
            text(caption)
                .font(TextStyle::new(13., 400.))
                .color(Color::srgb(0xe9eff8))
                .align(Align::Center),
        )
}
fn controls(s: &Scene) -> El {
    let n = s.settings.grid.side;
    let locked = s.locked();
    // Disabling an endpoint is both visual and semantic. The parent does this once
    // for the whole configuration while playing or tracing.
    let at_limit = |button: El, limit: bool| {
        if limit && !locked {
            button.inert().disabled(true).focusable(false).opacity(0.55)
        } else {
            button
        }
    };
    let group = el()
        .key("Configuration")
        .absolute(280., 16.)
        .size(422., 40.)
        .child(at_limit(
            button(
                "GridMinus",
                "−",
                "Decrease grid",
                0.,
                0.,
                40.,
                Toolbar::Configure(Change::Smaller),
            ),
            n == MIN_GRID,
        ))
        .child(
            el().key("GridLabel")
                .absolute(46., 0.)
                .size(108., 40.)
                .center()
                .child(
                    text(format!("{n}×{n}"))
                        .font(TextStyle::new(13., 400.))
                        .color(Color::srgb(0xe9eff8)),
                ),
        )
        .child(at_limit(
            button(
                "GridPlus",
                "+",
                "Increase grid",
                160.,
                0.,
                40.,
                Toolbar::Configure(Change::Larger),
            ),
            n == MAX_GRID,
        ))
        .child(button(
            "Load1",
            "1%",
            "Animate one percent",
            220.,
            0.,
            60.,
            Toolbar::Configure(Change::Percent(1)),
        ))
        .child(button(
            "Load10",
            "10%",
            "Animate ten percent",
            286.,
            0.,
            60.,
            Toolbar::Configure(Change::Percent(10)),
        ))
        .child(button(
            "Load100",
            "100%",
            "Animate all",
            352.,
            0.,
            70.,
            Toolbar::Configure(Change::Percent(100)),
        ));
    if locked {
        group.inert().disabled(true).opacity(0.55)
    } else {
        group
    }
}
fn view(s: &Scene, _cx: &mut Cx<Scene>) -> El {
    let first = s.tracks.get().is_none();
    let begin = Clock::now();
    s.meter.note(Record::View(begin, s.meter.run.get()));
    let tracks = s.tracks();
    let grid = s.settings.grid;
    let (w, h) = grid.size();
    let tree = el()
        .key("AnimationScene")
        .w_full()
        .h_full()
        .fill(Color::srgb(BACK))
        .clip_rounded(0.)
        .child(button(
            "Start",
            "Start",
            "Start",
            20.,
            16.,
            112.,
            Toolbar::Start,
        ))
        .child(button(
            "Stop",
            "Stop",
            "Stop",
            148.,
            16.,
            112.,
            Toolbar::Stop,
        ))
        .child(controls(s));
    // A real semantic toolbar update on Start/Stop must not reconstruct or rebind
    // the grid. A fixed trace has no interaction-driven toolbar revisions.
    let tree = tree.child(rune::memo("AnimationCells", s.configuration, || {
        let mut cells = el().absolute(0., 0.).w_full().h_full();
        for i in 0..grid.total() {
            let (x, y) = grid.position(i);
            let el = el()
                .key(format!("Cell{i}"))
                .absolute(x, y)
                .size(w, h)
                .fill(Color::srgb(FILL));
            cells = cells.child(match tracks.get(i) {
                Some(t) => t.bind(el),
                None => el,
            });
        }
        cells
    }));
    // First application tree + its Live sources, not OS startup, render commit or GPU paint.
    if first {
        s.meter
            .note(Record::Build(begin, Clock::now(), grid.total()));
    }
    tree
}
fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args = Args::parse(std::env::args_os().skip(1))?;
    let file = args.path.as_ref().map(File::create_new).transpose()?;
    // The pinned host consults this environment override before AppSpec's policy.
    std::env::set_var(
        "RUNE_CPU_FIRST",
        match args.mode {
            Mode::Cpu => "only",
            Mode::Gpu => "off",
            Mode::Auto => "auto",
        },
    );
    let meter = Meter::new(file.is_some())?;
    let scene = Scene {
        settings: Settings::new(args.grid, args.count),
        fixed: file.is_some(),
        configuration: 0,
        tracks: OnceCell::new(),
        meter: meter.clone(),
        run_no: 0,
        leg_no: 0,
        due: None,
        pending_start: args.load.then_some(Origin::Auto),
    };
    let mut spec = AppSpec::without_init(TITLE, (960., 600.), view);
    spec.poll = Some(|scene, _, tx| {
        scene.poll(tx);
        false
    });
    // Fixed benchmark scene and chrome: set the native policy on App, not AppSpec.
    let app = spec
        .with_state(scene)
        .color_scheme(rune::ColorScheme::Dark)
        .args([])
        .on_visibility(Scene::visibility)
        .on_close_request(|s, tx| {
            s.stop(Origin::Close, tx);
            tx.live_only();
            rune::CloseResponse::Close
        })
        .cpu_first(args.mode.policy())
        .tab_visits_controls(true);
    rune::orderly_exit();
    let result = meter
        .observe(app)
        .try_run()
        .map_err(|e| io::Error::other(format!("Rune window: {e}")));
    meter.finish(file, args.mode.name(), args.grid, args.count, &result)?;
    result?;
    Ok(())
}
fn main() {
    if let Err(e) = run() {
        eprintln!("RuneAnimationNative: {e}");
        std::process::exit(1);
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    fn args(s: &[&str]) -> Result<Args, String> {
        Args::parse(s.iter().map(OsString::from))
    }
    #[test]
    fn correct_defaults_and_mutually_exclusive_options() {
        let a = args(&[]).unwrap();
        assert_eq!(
            (a.mode, a.count, a.grid.side, a.grid.total(), a.load),
            (Mode::Auto, 400, 20, 400, false)
        );
        assert_eq!(
            args(&["--gpu", "--count", "40", "--load"]).unwrap().count,
            40
        );
        let a = args(&["--grid", "160"]).unwrap();
        assert_eq!((a.grid.total(), a.count), (25_600, 25_600));
        for switches in [
            &["--count", "25600", "--grid", "160", "--gpu"][..],
            &["--grid", "160", "--gpu", "--count", "25600"],
        ] {
            let a = args(switches).unwrap();
            assert_eq!((a.grid.side, a.count, a.mode), (160, 25_600, Mode::Gpu));
        }
        assert_eq!(args(&["--grid", "33", "--count", "1"]).unwrap().count, 1);
        for p in [
            &["--gpu", "--cpu"][..],
            &["--count", "40", "--count", "4"],
            &["--grid", "20", "--grid", "20"],
            &["--count", "0"],
            &["--count", "401"],
            &["--count", "1601", "--grid", "40"],
            &["--grid", "19"],
            &["--grid", "161"],
            &["--grid"],
            &["--count"],
            &["--count", "-1"],
            &["--grid", "20.0"],
            &["--grid", "+20"],
            &["--count", "888888888888888888888888888888"],
            &["--grid", "--load"],
            &["--trace", "missing.csv"],
            &["--load", "--load"],
        ] {
            assert!(args(p).is_err(), "{p:?}");
        }
    }
    #[test]
    fn baseline_coordinates_are_unchanged() {
        let g = Grid::new(20).unwrap();
        assert_eq!(g.size(), (18., 12.));
        assert_eq!(g.displacement(), 20.);
        for i in 0..400 {
            assert_eq!(
                g.position(i),
                (30. + 44. * (i % 20) as f32, 90. + 24. * (i / 20) as f32)
            );
        }
    }
    #[test]
    fn scaled_grid_remains_visible_distinct_and_row_major_even_at_max_displacement() {
        for side in [20, 21, 31, 40, 80, 127, 159, 160] {
            let g = Grid::new(side).unwrap();
            let (w, h) = g.size();
            let dx = g.displacement();
            assert_eq!(g.total(), side * side);
            assert_eq!(g.position(0), (30., 90.));
            assert_eq!(g.position(side).0, 30.);
            assert!(w >= 2.25 && h >= 1.5);
            for i in 0..g.total() {
                let (x, y) = g.position(i);
                assert!(x >= 30. && y >= 90. && x + dx + w <= 910. && y + h <= 570.);
                if i % side + 1 < side {
                    let next = g.position(i + 1);
                    assert!(x + dx + w < next.0);
                    assert_eq!(y, next.1);
                }
                if i + side < g.total() {
                    let next = g.position(i + side);
                    assert_eq!(x, next.0);
                    assert!(y + h < next.1);
                }
            }
        }
    }
    #[test]
    fn idle_presets_preserve_fraction_and_round_only_at_the_final_grid() {
        let mut s = Settings::new(Grid::new(160).unwrap(), 1);
        for n in [80, 40, 20] {
            assert!(s.change(Change::Smaller, false));
            assert_eq!((s.grid.side, s.count), (n, 1));
        }
        assert!(!s.change(Change::Smaller, false));
        for n in [40, 80, 160] {
            assert!(s.change(Change::Larger, false));
            assert_eq!((s.grid.side, s.count), (n, 1));
        }
        assert!(s.change(Change::Percent(10), false));
        assert_eq!(s.count, 2560);
        assert!(s.change(Change::Smaller, false));
        assert_eq!(s.count, 640);
        assert!(!s.change(Change::Percent(100), true));
        assert_eq!(s.count, 640);
        assert!(!s.change(Change::Larger, true));
        assert_eq!(s.grid.side, 80);
        let mut s = Settings::new(Grid::new(31).unwrap(), 479);
        assert!(s.change(Change::Percent(1), false));
        assert_eq!(s.count, 10);
        assert!(s.change(Change::Larger, false));
        assert_eq!((s.grid.side, s.count), (40, 16));
        let mut s = Settings::new(Grid::new(31).unwrap(), 961);
        assert!(s.change(Change::Smaller, false));
        assert_eq!((s.grid.side, s.count), (20, 400));
    }
    #[test]
    fn actual_toolbar_reconfigures_only_idle_untraced_scene() {
        for fixed in [false, true] {
            let meter = Meter::new(false).unwrap();
            let state = Scene {
                settings: Settings::new(Grid::new(20).unwrap(), 400),
                fixed,
                configuration: 0,
                tracks: OnceCell::new(),
                meter: meter.clone(),
                run_no: 0,
                leg_no: 0,
                due: None,
                pending_start: None,
            };
            let spec = AppSpec::without_init(TITLE, (960., 600.), view);
            let mut rt = spec
                .with_state(state)
                .tab_visits_controls(true)
                .headless_runtime((960., 600.), rune::Env::new(true, 1.));
            rt.frame(0.);
            let disabled = |rt: &rune::Runtime<Scene>, key: &str| {
                let v = rt
                    .elements()
                    .into_iter()
                    .find(|e| e.key.as_deref() == Some(key))
                    .expect("toolbar control");
                v.disabled && v.inert
            };
            assert!(disabled(&rt, "GridMinus"));
            assert_eq!(disabled(&rt, "GridPlus"), fixed);
            let click = |rt: &mut rune::Runtime<Scene>, x| {
                rt.pointer_move(x, 35.);
                rt.pointer_down(x, 35.);
                rt.pointer_up(x, 35.);
                rt.frame(0.016);
                rt.frame(0.016);
            };
            // This headless fixture drives native input and view construction, not GPU completions.
            // Supply the first-frame barrier explicitly; the separate live trace test proves the hook.
            meter.has_frame.set(true);
            assert!(rt.find("Cell399").is_some() && rt.find("Cell400").is_none());
            click(&mut rt, 460.);
            if fixed {
                assert_eq!(
                    (rt.state.settings.grid.side, rt.state.settings.count),
                    (20, 400)
                );
                assert!(rt
                    .elements()
                    .iter()
                    .any(|e| e.key.as_deref() == Some("GridPlus") && e.inert && e.disabled));
                continue;
            }
            assert_eq!(rt.state.settings.grid.side, 40);
            assert!(rt.find("Cell1599").is_some() && rt.find("Cell1600").is_none());
            click(&mut rt, 530.);
            assert_eq!(rt.state.settings.count, 16);
            assert_eq!(rt.state.tracks().len(), 16);
            meter.has_frame.set(true);
            click(&mut rt, 65.);
            assert!(rt.state.due.is_some());
            for id in ["GridMinus", "GridPlus", "Load1", "Load10", "Load100"] {
                assert!(
                    disabled(&rt, id),
                    "playing toolbar exposes {id} as interactive"
                );
            }
            // Tab/Enter uses Rune's actual focus route, not a direct state callback.
            let mut saw_stop = false;
            for _ in 0..8 {
                rt.key(rune::KeyEvent {
                    key: rune::Key::Tab,
                    mods: Default::default(),
                });
                rt.frame(0.016);
                let focused = rt.core().focused_key();
                assert!(!matches!(
                    focused.as_deref(),
                    Some("GridMinus" | "GridPlus" | "Load1" | "Load10" | "Load100")
                ));
                if focused.as_deref() == Some("Stop") {
                    saw_stop = true;
                    break;
                }
            }
            assert!(saw_stop, "keyboard cannot reach Stop");
            rt.key(rune::KeyEvent {
                key: rune::Key::Enter,
                mods: Default::default(),
            });
            rt.frame(0.016);
            assert!(
                rt.state.due.is_none(),
                "Enter did not stop the actual workload"
            );
            assert!(!disabled(&rt, "Load100"));
            click(&mut rt, 65.);
            click(&mut rt, 300.);
            click(&mut rt, 668.);
            assert_eq!(
                (rt.state.settings.grid.side, rt.state.settings.count),
                (40, 16)
            );
            click(&mut rt, 198.);
            assert!(rt.state.due.is_none());
            click(&mut rt, 300.);
            assert_eq!(
                (rt.state.settings.grid.side, rt.state.settings.count),
                (20, 4)
            );
            assert!(rt.find("Cell399").is_some() && rt.find("Cell400").is_none());
        }
    }
    #[test]
    fn maximum_grid_disables_only_the_upper_endpoint() {
        let grid = Grid::new(MAX_GRID).unwrap();
        let meter = Meter::new(false).unwrap();
        let state = Scene {
            settings: Settings::new(grid, 1),
            fixed: false,
            configuration: 0,
            tracks: OnceCell::new(),
            meter,
            run_no: 0,
            leg_no: 0,
            due: None,
            pending_start: None,
        };
        // Isolate the same production toolbar so a semantics test does not allocate 25,600 cells.
        let spec = AppSpec::without_init(TITLE, (960., 600.), |s: &Scene, _: &mut Cx<Scene>| {
            controls(s)
        });
        let mut rt = spec
            .with_state(state)
            .tab_visits_controls(true)
            .headless_runtime((960., 600.), rune::Env::new(true, 1.));
        rt.frame(0.);
        for (key, disabled) in [("GridMinus", false), ("GridPlus", true), ("Load1", false)] {
            let item = rt
                .elements()
                .into_iter()
                .find(|e| e.key.as_deref() == Some(key))
                .unwrap();
            assert_eq!(item.disabled, disabled, "{key}");
            assert_eq!(item.inert, disabled, "{key}");
        }
    }

    #[test]
    fn targets_and_reset_are_independent() {
        let a = Track::new();
        let b = Track::new();
        let dx = Grid::new(160).unwrap().displacement();
        a.to(true, dx);
        assert_eq!(a.offset.get(), [2.5, 0.]);
        assert_eq!(a.alpha.get(), 0.35);
        assert_eq!(b.offset.get(), [0., 0.]);
        assert_eq!(b.alpha.get(), 1.);
        a.reset();
        assert_eq!(a.offset.get(), [0., 0.]);
        assert_eq!(a.alpha.get(), 1.);
    }
}
