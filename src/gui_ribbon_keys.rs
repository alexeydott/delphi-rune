// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Scoped Ribbon keyboard routing and deterministic visible mnemonics.
use super::*;
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Route {
    Tab,
    Chrome,
    Command,
    Focus,
    Menu,
}
#[derive(Clone, PartialEq, Eq)]
pub(super) struct Hint {
    pub(super) id: String,
    pub(super) tip: String,
    pub(super) route: Route,
}
pub(super) fn hint(c: &Control, route: Route) -> Hint {
    Hint {
        id: c.id.clone(),
        tip: c.keytip.to_uppercase(),
        route,
    }
}
// Several controls may author the same mnemonic. Resolve exact conflicts in
// document order; keep the printed badge and input path identical. A short
// complete prefix of a longer code can explicitly commit with Enter.
pub(super) fn disambiguate(h: &mut [Hint]) {
    use std::collections::{HashMap, HashSet};
    let mut counts = HashMap::<String, usize>::new();
    let mut used = HashSet::new();
    for x in h.iter().filter(|x| !x.tip.is_empty()) {
        *counts.entry(x.tip.clone()).or_default() += 1;
        used.insert(x.tip.clone());
    }
    let mut next = HashMap::<String, usize>::new();
    for x in h
        .iter_mut()
        .filter(|x| counts.get(&x.tip).copied().unwrap_or(0) > 1)
    {
        let n = next.entry(x.tip.clone()).or_insert(1);
        loop {
            let candidate = format!("{}{}", x.tip, n);
            *n += 1;
            if used.insert(candidate.clone()) {
                x.tip = candidate;
                break;
            }
        }
    }
}
// The same disambiguated declaration supplies painted badges and input.
// A pending multi-key sequence owns its exact recognized code -> stable ID
// and route mapping in this scope, not the next responsive view's suffixes.
// Canonical ordering ignores irrelevant iteration order and empty codes.
#[derive(Clone)]
pub(super) struct PrefixMap {
    scope: Scope,
    hints: Vec<Hint>,
}
impl PrefixMap {
    fn ordered(h: &[Hint]) -> Vec<&Hint> {
        let mut hints: Vec<_> = h.iter().filter(|x| !x.tip.is_empty()).collect();
        hints.sort_by(|a,b| a.tip.cmp(&b.tip).then(a.id.cmp(&b.id))
            .then((a.route as u8).cmp(&(b.route as u8))));
        hints
    }
    pub(super) fn new(scope: Scope, h: &[Hint]) -> Self {
        Self { scope, hints: Self::ordered(h).into_iter().cloned().collect() }
    }
    pub(super) fn matches(&self, scope: Scope, h: &[Hint]) -> bool {
        self.scope == scope && self.hints.iter().eq(Self::ordered(h))
    }
}
pub(super) enum Hit {
    No,
    Prefix(String),
    Found(usize),
}
pub(super) fn resolve(h: &[Hint], prefix: &str, ev: &KeyEvent) -> Hit {
    let next = match &ev.key {
        Key::Enter if !prefix.is_empty() => {
            return h
                .iter()
                .position(|x| x.tip == prefix)
                .map_or(Hit::No, Hit::Found)
        }
        Key::Text(s)
            if (s.chars().count() == 1 && s.chars().all(char::is_alphanumeric))
                && !ev.mods.cmd
                && !ev.mods.ctrl
                && !ev.mods.logo =>
        {
            format!("{}{}", prefix, s.to_uppercase())
        }
        _ => return Hit::No,
    };
    let mut matches = h
        .iter()
        .enumerate()
        .filter(|(_, x)| !x.tip.is_empty() && x.tip.starts_with(&next));
    match matches.next() {
        Some((i, x)) if x.tip == next && matches.next().is_none() => Hit::Found(i),
        Some(_) => Hit::Prefix(next),
        None => Hit::No,
    }
}
fn exit_tips(s: &mut WindowState, tx: &mut Tx) {
    if let Some(t) = s.ribbon_ui.tips.take() {
        if let Some(was) = t.return_to {
            tx.focus(was, true)
        } else {
            tx.blur();
        }
    }
}
pub(super) fn focus_tab(tx: &mut Tx, o: &Owner, id: &str) {
    let k = o.key("tab", id);
    tx.focus(k.clone(), true);
    tx.scroll_into_view(k);
}
fn follow(s: &mut WindowState, o: &Owner, h: &Hint, tx: &mut Tx, body_present: bool) {
    match h.route {
        Route::Tab => {
            if activate(s, o, &h.id, None) {
                if let Some(t) = s.ribbon_ui.tips.as_mut() {
                    t.scope = if body_present {
                        Scope::Commands
                    } else {
                        Scope::Tabs
                    };
                    t.clear_prefix();
                }
                focus_tab(tx, o, &h.id);
            }
        }
        Route::Chrome => {
            exit_tips(s, tx);
            chrome::tip_action(s, o, &h.id, tx);
        }
        Route::Focus => {
            exit_tips(s, tx);
            let key=if o.doc(s).and_then(|m|m.controls.get(&h.id)).is_some_and(|c|c.kind==Kind::DateField){
                let Some(key)=super::dates::focus_key(s,o,&h.id,None)else{return};key
            }else if o.doc(s).and_then(|m|m.controls.get(&h.id)).is_some_and(|c|c.kind==Kind::SearchBox){
                let Some(key)=super::searches::focus_key(s,o,&h.id,None)else{return};key
            }else{o.key("command",&h.id)};
            tx.focus(key.clone(), true);
            tx.scroll_into_view(key);
        }
        Route::Command => {
            exit_tips(s, tx);
            activate(s, o, &h.id, None);
        }
        Route::Menu => {
            toggle_menu(s, o, &h.id);
            super::owner_menu::keytip_requested(s, o, &h.id);
            if let Some(p) = s
                .ribbon_ui
                .popup
                .as_mut()
                .filter(|p| p.owner.same(o) && p.id == h.id)
            {
                // A mnemonic may refer to a real control outside the horizontal viewport.
                // Reveal its anchor instead of opening a detached popup at the viewport edge.
                tx.scroll_into_view(o.key("command", &h.id));
                p.keytips = true;
            }
        }
    }
}
fn try_tip(
    s: &mut WindowState,
    o: &Owner,
    hint_scope: Scope,
    h: &[Hint],
    ev: &KeyEvent,
    tx: &mut Tx,
    body_present: bool,
) -> bool {
    let Some(t) = s.ribbon_ui.tips.as_mut().filter(|t| t.owner.same(o)) else {
        return false;
    };
    if ev.mods.ctrl || ev.mods.cmd || ev.mods.logo {
        return false;
    }
    if ev.key == Key::Tab {
        s.ribbon_ui.tips = None;
        return false;
    }
    if ev.key == Key::Escape {
        if !t.prefix.is_empty() {
            t.clear_prefix();
        } else if t.scope == Scope::Commands {
            t.scope = Scope::Tabs;
        } else {
            exit_tips(s, tx)
        }
        return true;
    }
    // A current owner and focus may survive a responsive collapse or owner
    // patch while disambiguation changes. Consume the next continuation on
    // that stale mapping exactly once; it must not be tried as a fresh code
    // or passed through to ordinary Enter/text handling. Unrelated modifier,
    // Tab/Escape and navigation routes retain their existing priority.
    if !t.prefix.is_empty()
        && matches!(ev.key, Key::Text(_) | Key::Enter | Key::Backspace)
        && (hint_scope != t.scope || !t.prefix_map.as_ref()
            .is_some_and(|plan| plan.matches(hint_scope,h)))
    {
        t.clear_prefix();
        return true;
    }
    if ev.key == Key::Backspace && !t.prefix.is_empty() {
        t.prefix.pop();
        if t.prefix.is_empty() {t.clear_prefix();}
        return true;
    }
    match resolve(h, &t.prefix, ev) {
        Hit::Found(i) => {
            follow(s, o, &h[i], tx, body_present);
            true
        }
        Hit::Prefix(p) => {
            // The Alt text menubar route historically resolves tab codes.
            // Do not start a partial tab code while command badges are shown;
            // existing complete tab navigation still follows its old route.
            if hint_scope != t.scope {
                t.clear_prefix();
            } else {
                if t.prefix.is_empty() {
                    t.prefix_map = Some(PrefixMap::new(hint_scope,h));
                }
                t.prefix = p;
            }
            true
        }
        Hit::No => {
            if let Key::Text(_) = ev.key {
                t.clear_prefix();
                return true;
            }
            false
        }
    }
}
#[cfg(test)]
pub(super) fn group_hints(p: &mut Vec<Hint>, m: &Model, c: &Control, t: Tier) {
    group_hints_for(p, m, c, t, None)
}
pub(super) fn group_hints_for(
    p: &mut Vec<Hint>,
    m: &Model,
    c: &Control,
    t: Tier,
    state: Option<&WindowState>,
) {
    let has_entries = |c: &Control| {
        state.map_or_else(
            || menu::has_entries(m, c),
            |s| super::owner_menu::has_entries(s, m, c),
        )
    };
    if !m.effectively_enabled(&c.id) || !has_entries(c) {
        return;
    }
    if t == Tier::Collapsed {
        p.push(hint(c, Route::Menu));
        return;
    }
    for cmd in visible(m, &c.children).filter(|child| child.enabled) {
        match cmd.kind {
            Kind::Button | Kind::ToggleButton | Kind::Hyperlink => {
                p.push(hint(cmd, Route::Command))
            }
            Kind::Slider => p.push(hint(cmd, Route::Focus)),
            k if collections::is_kind(k) && collections::presentable(m, cmd) => {
                p.push(hint(cmd, Route::Menu))
            }
            Kind::SearchBox => p.push(hint(cmd, Route::Focus)),
            k if k.is_editor() && edit_widgets::focusable(cmd) => p.push(hint(cmd, Route::Focus)),
            Kind::Menu | Kind::DropDown if has_entries(cmd) => p.push(hint(cmd, Route::Menu)),
            Kind::SplitButton => {
                for part in visible(m, &cmd.children).filter(|n| n.enabled) {
                    let route = if part.kind == Kind::Menu {
                        Route::Menu
                    } else {
                        Route::Command
                    };
                    if route == Route::Menu && !has_entries(part) {
                        continue;
                    }
                    let mut h = hint(part, route);
                    if route == Route::Menu && part.inferred_keytip && !cmd.inferred_keytip {
                        h.tip = cmd.keytip.to_uppercase();
                    }
                    p.push(h)
                }
            }
            _ => {}
        }
    }
}
pub(super) fn bind_keys(
    frame: El,
    o: Owner,
    tabs: Vec<Hint>,
    commands: Vec<Hint>,
    active: Option<String>,
    body_present: bool,
) -> El {
    // Build tab keys once for this view. In particular ordinary editor input must
    // not allocate one encoded widget key per tab before discovering it is irrelevant.
    let actual_tabs: Vec<_> = tabs
        .iter()
        .filter(|h| h.route == Route::Tab)
        .map(|h| h.id.clone())
        .collect();
    let tab_position: std::collections::HashMap<String, usize> = actual_tabs
        .iter()
        .enumerate()
        .map(|(i, id)| (o.key("tab", id), i))
        .collect();
    let tabs = std::rc::Rc::new(tabs);
    let tabs2 = tabs.clone();
    let owner = o.clone();
    let selected = active;
    let blur_owner = o.clone();
    frame
        .on_focus_within_change(move |s: &mut WindowState, within, tx: &mut Tx| {
            if !within
                && s.ribbon_ui
                    .tips
                    .as_ref()
                    .is_some_and(|t| t.owner.same(&blur_owner))
            {
                s.ribbon_ui.tips = None;
            } else {
                tx.live_only();
            }
        })
        .on_menu_bar_key(move |s: &mut WindowState, ev: &KeyEvent, tx: &mut Tx| {
            if tabs.is_empty()
                || s.ribbon_ui.utilities.modal()
                || edit_widgets::has_composition(s)
                || owner.doc(s).is_none()
                || blocked_by_app_overlay(&s.snapshot)
            {
                return false;
            }
            let already = s
                .ribbon_ui
                .tips
                .as_ref()
                .is_some_and(|t| t.owner.same(&owner));
            if already && !matches!(ev.key, Key::Text(_)) {
                exit_tips(s, tx);
                return true;
            }
            if !already
                && matches!(ev.key, Key::Text(_))
                && matches!(resolve(&tabs, "", ev), Hit::No)
            {
                return false;
            }
            if !already {
                s.ribbon_ui.tips = Some(Tips {
                    owner: owner.clone(),
                    scope: Scope::Tabs,
                    prefix: String::new(),
                    prefix_map: None,
                    return_to: tx.focused().map(str::to_owned),
                });
            }
            let tgt = selected
                .as_ref()
                .and_then(|sel| tabs.iter().find(|t| &t.id == sel))
                .unwrap_or(&tabs[0]);
            if tgt.route == Route::Tab {
                focus_tab(tx, &owner, &tgt.id);
            } else {
                let part = if owner
                    .doc(s)
                    .and_then(|m| m.backstage.as_ref())
                    .is_some_and(|b| b.id == tgt.id)
                {
                    "open"
                } else {
                    "command"
                };
                let key = utilities::initial_key(s, &owner, &tgt.id)
                    .unwrap_or_else(|| owner.key(part, &tgt.id));
                tx.focus(key.clone(), true);
                tx.scroll_into_view(key);
            }
            if matches!(ev.key, Key::Text(_)) {
                let _ = try_tip(s, &owner, Scope::Tabs, &tabs, ev, tx, body_present);
            }
            true
        })
        .on_key_preview(move |s: &mut WindowState, ev: &KeyEvent, tx: &mut Tx| {
            if let Some(t) = s.ribbon_ui.tips.as_ref().filter(|t| t.owner.same(&o)) {
                let scope = t.scope;
                let h = if scope == Scope::Tabs {
                    &tabs2[..]
                } else {
                    &commands[..]
                };
                if try_tip(s, &o, scope, h, ev, tx, body_present) {
                    return true;
                }
            }
            if ev.mods != Default::default()
                || !matches!(ev.key, Key::Left | Key::Right | Key::Home | Key::End)
            {
                return false;
            }
            let Some(&i) = tx.focused().and_then(|key| tab_position.get(key)) else {
                return false;
            };
            let j = match ev.key {
                Key::Left => (i + actual_tabs.len() - 1) % actual_tabs.len(),
                Key::Right => (i + 1) % actual_tabs.len(),
                Key::Home => 0,
                Key::End => actual_tabs.len() - 1,
                _ => return false,
            };
            if activate(s, &o, &actual_tabs[j], None) {
                focus_tab(tx, &o, &actual_tabs[j])
            }
            true
        })
}
