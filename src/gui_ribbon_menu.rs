// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Root-level Rune Kit portals: actual clipping, placement, mouse aim, menu
//! navigation and focus return are handled by the same pinned widgets as the
//! bridge context menu. No XML reparsing, absolute screen offsets, or busy timer.
use super::*;
use rune_kit_core::{Menu, MenuEntry, MenuItem};

use std::rc::Rc;
#[path = "gui_ribbon_menu_geometry.rs"]
mod geometry;
pub(in crate::gui) use geometry::{MenuPlan, SurfaceRole, configure_geometry, dismiss_geometry, dismiss_geometry_observed, inspect_plan};
pub(super) use geometry::next_overlay_mark;

#[cfg(test)]
#[path = "gui_ribbon_edit_menu_tests.rs"]
mod edit_menu_tests;
#[cfg(test)]
#[path = "gui_ribbon_menu_guard_tests.rs"]
mod guard_tests;

/// A menu can open to explanatory disabled rows, but never to separators or an
/// empty list. A selection-only list becomes interactive after the owner sets items.
pub(super) fn has_entries(m: &Model, c: &Control) -> bool {
    if collections::is_kind(c.kind) { return collections::presentable(m,c); }
    if c.kind == Kind::DropDown {
        c.items.iter().any(|i| i.visible)
    } else {
        visible(m, &c.children).any(|n| !separator(n))
    }
}
fn is_menu(c: &Control) -> bool {
    collections::is_kind(c.kind) || matches!(
        c.kind,
        Kind::Menu | Kind::DropDown | Kind::Group | Kind::SplitButton
    )
}

/// One open gesture, one token, even when the same model/anchor is closed and
/// reopened without a document revision. Level callbacks also require their full
/// parent path to remain open; a sibling menu at the same depth is not equivalent.
#[derive(Clone)]
pub(super) struct Gate {
    session: Rc<()>,
    root: Rc<str>,
    parents: Rc<[String]>,
    managed:Option<crate::ribbon::owner_menu::actor::Branch>,
}
impl Gate {
    pub(super) fn root_id(&self) -> &str { &self.root }
    pub(super) fn level_panel_key(&self,o:&Owner)->String{
        self.parents.last().map_or_else(||format!("{}-menu",o.key("popup",&self.root)),
            |id|format!("{}-sub-menu",o.key("entry",id)))
    }
    pub(super) fn new(pop: &Popup) -> Self {
        Self {
            session: pop.session.clone(),
            root: pop.id.as_str().into(),
            parents: Rc::from([]),
            managed:pop.managed.clone(),
        }
    }
    pub(super) fn current(&self, local: &Local) -> bool {
        local.popup.as_ref().is_some_and(|p| self.at(p))
    }
    /// Two callbacks own the exact same mounted editor only on the same
    /// gesture and the same logical level (not merely the same level depth).
    pub(super) fn same_scope(&self, other: &Self) -> bool {
        Rc::ptr_eq(&self.session, &other.session)
            && self.root == other.root
            && self.parents == other.parents && self.managed==other.managed
    }
    pub(super) fn child(&self, id: &str) -> Self {
        let mut path = self.parents.to_vec();
        path.push(id.to_owned());
        Self {
            session: self.session.clone(),
            root: self.root.clone(),
            parents: path.into(),
            managed:self.managed.clone(),
        }
    }
    fn at(&self, pop: &Popup) -> bool {
        Rc::ptr_eq(&self.session, &pop.session)
            && pop.id == self.root.as_ref()
            && pop.path.starts_with(&self.parents) && self.managed==pop.managed
    }
    fn change_path(&self, pop: &mut Popup, id: &str, open: bool) -> bool {
        if !self.at(pop) {
            return false;
        }
        let depth = self.parents.len();
        if (pop.path.get(depth).map(String::as_str) == Some(id)) == open {
            return false;
        }
        pop.level_session = Rc::new(());
        pop.renew_overlay_mark();
        pop.path.truncate(depth);
        if open {
            pop.path.push(id.to_owned());
        }
        pop.prefix.clear();
        true
    }
    pub(super) fn disarm_keytips(&self, local: &mut Local) -> bool {
        let Some(pop) = local.popup.as_mut().filter(|p| self.at(p) && p.keytips) else {
            return false;
        };
        pop.keytips = false;
        pop.prefix.clear();
        true
    }
    pub(super) fn dismiss(&self, local: &mut Local) -> bool {
        if !local.popup.as_ref().is_some_and(|p| self.at(p)) {
            return false;
        }
        local.popup = None;
        true
    }
    fn eligible(&self, m: &Model, id: &str, item: Option<usize>) -> bool {
        let parent = self
            .parents
            .last()
            .map(String::as_str)
            .unwrap_or(&self.root);
        m.can_activate(id)
            && m.controls.get(id).is_some_and(|c| match item {
                Some(i) => {
                    c.id == parent
                        && c.kind == Kind::DropDown
                        && c.items.get(i).is_some_and(|v| v.visible && v.enabled)
                }
                None => {
                    c.parent.as_deref() == Some(parent)
                        && matches!(
                            c.kind,
                            Kind::Button | Kind::ToggleButton | Kind::Hyperlink | Kind::Tab
                        )
                }
            })
    }
    fn select(&self, s: &mut WindowState, o: &Owner, id: &str, item: Option<usize>) -> bool {
        if let Some(b)=&self.managed{return item.is_none()&&self.current(&s.ribbon_ui)&&super::owner_menu::select(s,b,o,id).unwrap_or(false);}
        // A stale row may not even flush a new editor. Check session, structural
        // parent and item eligibility before doing any work with the active draft.
        if blocked_by_app_overlay(&s.snapshot)
            || !self.current(&s.ribbon_ui)
            || !o.doc(s).is_some_and(|m| self.eligible(m, id, item))
        {
            return false;
        }
        collections::cancel_level(s,self);
        s.flush_edits();
        if s.shutdown.get().is_some() || !self.current(&s.ribbon_ui) {
            return false;
        }
        // Finish a dirty sibling *while its own gate still exists*. The callback
        // may reopen the group, reimport the Ribbon, or disable this command.
        let Some(revision) = edit_widgets::action_revision(s, o, id) else {
            return false;
        };
        if !o
            .doc(s)
            .is_some_and(|m| m.revision == revision && self.eligible(m, id, item))
            || blocked_by_app_overlay(&s.snapshot)
            || !self.dismiss(&mut s.ribbon_ui)
        {
            return false;
        }
        activate_at(s, o, id, item, revision)
    }
}
fn same_session(before: Option<&Rc<()>>, now: Option<&Popup>) -> bool {
    match (before, now) {
        (None, None) => true,
        (Some(a), Some(b)) => Rc::ptr_eq(a, &b.session),
        _ => false,
    }
}
// Rune protects a focused native TextEdit from bubbling access keys, but a
// composite can place focus on a non-text spin/combo button. Ribbon's own
// capture-phase KeyTips also see native fields. In mixed levels use one
// focus-aware route; pure command menus retain their standard behavior.
fn contains_editor(m: &Model, c: &Control) -> bool {
    visible(m, &c.children).any(|n| n.kind.is_editor()||n.kind==Kind::SearchBox)
}
fn item(
    p: &Paint<'_>,
    c: &Control,
    gate: &Gate,
    code: &str,
    native_mnemonics: bool,
    input_layers: &mut Vec<El>,
) -> MenuEntry {
    let owner = &p.o;
    let key = owner.key("entry", &c.id);
    let doc = p.m;
    let waiting=gate.managed.as_ref().is_some_and(|b|
        c.kind==Kind::ToggleButton && c.parent.as_ref()==b.path.last() &&
        p.s.snapshot.owner_menu.as_ref().is_some_and(|v|
            v.branch.as_ref()==Some(b)&&v.checked_pending));
    let en = !waiting && doc.effectively_enabled(&c.id) && (!is_menu(c) || super::owner_menu::has_entries(p.s,doc,c));
    let mut entry = MenuItem::new(title(c)).key(key).aria_disabled(!en);
    if waiting{entry=entry.a11y_description("Waiting for source selection");}
    if c.kind == Kind::DropDown {
        if let Some(item) = c.selected_index.and_then(|i| c.items.get(i)) {
            entry = entry
                .description(&item.label)
                .help(format!("{}: {}", title(c), item.label))
                .a11y_description(&item.label);
        }
    }
    if let Some(tip) = c.tooltip.as_deref() {
        entry = entry.help(tip);
    }
    let icon_source = super::symbol_source(doc, c);
    if icon_source.icon.is_some() {
        if let Some(lead) = super::command_symbol(icon_source, 16., Color::srgb(p.palette.icon)) {
            entry = entry.lead(lead);
        }
    } else if let Some(i) = glyph(icon_source) {
        entry = entry.icon(i);
    }
    if !code.is_empty() {
        if p.s
            .ribbon_ui
            .popup
            .as_ref()
            .is_some_and(|v| v.keytips && v.owner.same(owner))
        {
            entry = entry.badge(code);
        }
        let mut chars = code.chars();
        if let Some(ch) = chars
            .next()
            .filter(|_| native_mnemonics && chars.next().is_none())
        {
            entry = entry.access_key(ch);
        }
    }
    if c.kind == Kind::ToggleButton {
        entry = entry.checked(c.pressed);
    }
    match c.kind {
        Kind::Backstage | Kind::Page | Kind::ContextGroup => MenuEntry::Label(title(c).into()),
        Kind::Label | Kind::Slider | Kind::Progress => {
            // Let the whole +/- and track fit even when the group collapsed on
            // an unusually small mount; the portal supplies its own margins.
            let w = (p.surface_width - 20.).clamp(36., 200.);
            let mut row = widgets::element(p, c, w, 26., Some(gate.clone()));
            if c.kind == Kind::Slider
                && !code.is_empty()
                && p.s
                    .ribbon_ui
                    .popup
                    .as_ref()
                    .is_some_and(|pop| gate.at(pop) && pop.keytips)
            {
                row = row.child(tip_badge(code, w, p.palette));
            }
            MenuEntry::Custom(row)
        }
        Kind::SearchBox => {
            let spec=c.search_box.as_ref().expect("validated search metadata");
            let w=(f32::from(spec.width)+super::searches::glyph_width(spec)).min((p.window_width-20.).max(1.));
            let mut field=super::searches::element(p,c,w,26.,Some(gate.clone()));
            if !code.is_empty()&&p.s.ribbon_ui.popup.as_ref().is_some_and(|v|gate.at(v)&&v.keytips){field=field.child(tip_badge(code,w,p.palette).inert().a11y_hidden());}
            MenuEntry::Custom(field)
        }
        Kind::DateField => {
            let sizes=layout::date_widths(c);
            // The standard menu's rows are inside actual padding, border and
            // scroll-bar chrome; the anchored portal retains 8pt on each side.
            let available=(p.window_width-16.-date_menu_chrome(p)).max(0.);
            let available_h=(p.window_height-16.-date_menu_chrome(p)).max(0.);
            let (mut field,w,active)=if sizes.total()<=available&&26.<=available_h{
                (super::dates::element(p,c,sizes.total(),26.,Some(gate.clone()),input_layers),sizes.total(),true)
            }else if sizes.caption>0.&&sizes.field.max(sizes.caption)<=available&&
                26.+super::dates::STACKED_CAPTION_HEIGHT<=available_h{
                let w=sizes.field.max(sizes.caption);
                (super::dates::element_stacked(p,c,w,26.,gate.clone(),input_layers),w,true)
            }else{
                let w=sizes.total().min(available);
                (super::dates::unavailable(p,c,w,26.),w,false)
            };
            if active&&!code.is_empty()&&p.s.ribbon_ui.popup.as_ref().is_some_and(|v|gate.at(v)&&v.keytips){
                field=field.child(tip_badge(code,w,p.palette).inert().a11y_hidden());
            }
            MenuEntry::Custom(field)
        }
        Kind::EditBox | Kind::ComboBox | Kind::SpinBox | Kind::FontComboBox => {
            // The body is a real Rune field, not a clickable title. Its own
            // listbox (if opened) is painted *above* the enclosing menu.
            let w = f32::from(c.width.unwrap_or(120))
                .min(286.)
                .min((p.window_width - 20.).max(1.));
            let mut field = edit_widgets::element(p, c, w, 26., Some(gate.clone()), input_layers);
            if !code.is_empty()
                && p.s
                    .ribbon_ui
                    .popup
                    .as_ref()
                    .is_some_and(|v| gate.at(v) && v.keytips)
            {
                field = field.child(tip_badge(code, w, p.palette).inert().a11y_hidden());
            }
            MenuEntry::Custom(field)
        }
        Kind::Separator | Kind::MenuSeparator => MenuEntry::Separator,
        Kind::ColorPalette | Kind::Gallery | Kind::UndoList | Kind::Menu | Kind::DropDown | Kind::Group | Kind::SplitButton => {
            let id = c.id.clone();
            let depth = gate.parents.len();
            let open =
                p.s.ribbon_ui
                    .popup
                    .as_ref()
                    .is_some_and(|pop| gate.at(pop) && pop.path.get(depth) == Some(&id));
            // Build rows on the open path, not through every sibling subtree.
            let kids = if open {
                entries(p, c, &gate.child(&id), input_layers)
            } else {
                Vec::new()
            };
            let owner = owner.clone();
            let guard = gate.clone();
            MenuEntry::item(entry.submenu(kids, open).on_submenu(
                move |s: &mut WindowState, visible| {
                    let parent = guard
                        .parents
                        .last()
                        .map(String::as_str)
                        .unwrap_or(&guard.root);
                    if !owner.doc(s).is_some_and(|doc| {
                        doc.revision == owner.revision
                            && doc.can_activate(&id)
                            && doc.controls.get(&id).is_some_and(|c| {
                                c.parent.as_deref() == Some(parent) && super::owner_menu::has_entries(s,doc,c)
                            })
                    }) {
                        return;
                    }
                    let changes = s.ribbon_ui.popup.as_ref().is_some_and(|pop|guard.at(pop) && (pop.path.get(guard.parents.len()).map(String::as_str)==Some(&id)) != visible);
                    if changes {collections::cancel_level(s,&guard);}
                    if !owner.doc(s).is_some_and(|m|m.revision==owner.revision && m.can_activate(&id)){return;}
                    if let Some(b)=&guard.managed {
                        let mut path=vec![guard.root.to_string()];path.extend(guard.parents.iter().cloned());
                        super::owner_menu::navigate(s,b,&path,&id,visible);return;
                    }
                    if let Some(pop) = &mut s.ribbon_ui.popup {
                        guard.change_path(pop, &id, visible);
                    }
                },
            ))
        }
        Kind::Button | Kind::ToggleButton | Kind::Tab | Kind::Hyperlink => {
            let owner = owner.clone();
            let id = c.id.clone();
            let guard = gate.clone();
            // The Kit otherwise dismisses the root *before* on_select. Validate
            // the originating session/level first, then dismiss exactly once.
            MenuEntry::item(entry.close_on_select(false).on_select_tx(
                move |s: &mut WindowState, tx| {
                    if guard.select(s, &owner, &id, None) {
                        tx.set_keyboard_cues(false);
                    }
                },
            ))
        }
    }
}
fn entries(p: &Paint<'_>, c: &Control, gate: &Gate, input_layers: &mut Vec<El>) -> Vec<MenuEntry> {
    let hints = level_hints(p.m, c,Some(p.s));
    if c.kind != Kind::DropDown {
        let native_mnemonics = !contains_editor(p.m, c);
        let codes: std::collections::BTreeMap<_, _> = hints
            .iter()
            .map(|h| (h.id.as_str(), h.tip.as_str()))
            .collect();
        let mut rows = Vec::new();
        if collections::is_kind(c.kind) {
            rows.push(MenuEntry::Custom(collections::panel(p,c,gate)));
            if visible(p.m,&c.children).next().is_some(){rows.push(MenuEntry::Separator);}
        }
        for child in visible(p.m,&c.children){
            if child.collection.as_ref().is_some_and(|v|v.default_command) {
                rows.push(collections::group_apply(p,child,gate));
            }
            rows.push(item(
                    p,
                    child,
                    gate,
                    codes.get(child.id.as_str()).copied().unwrap_or(""),
                    native_mnemonics,
                    input_layers,
                ));
        }
        return rows;
    }
    c.items
        .iter()
        .enumerate()
        .filter(|(_, i)| i.visible)
        .map(|(index, it)| {
            let id = c.id.clone();
            let owner = p.o.clone();
            let guard = gate.clone();
            let key = owner.key("choice", &format!("{}:{id}{}", id.len(), it.id));
            let mut choice = MenuItem::new(&it.label).key(key);
            if p.s
                .ribbon_ui
                .popup
                .as_ref()
                .is_some_and(|v| v.keytips && v.owner.same(&owner))
            {
                choice = choice.badge((index + 1).to_string());
            }
            MenuEntry::item(
                choice
                    .aria_disabled(!it.enabled)
                    .radio(c.selected_index == Some(index))
                    .close_on_select(false)
                    .on_select_tx(move |s: &mut WindowState, tx| {
                        if guard.select(s, &owner, &id, Some(index)) {
                            tx.set_keyboard_cues(false);
                        }
                    }),
            )
        })
        .collect()
}
// Pinned standard Menu uses these actual Kit metrics for surface border
// and inner row list padding. Reserve the current style's vertical strip even
// if it is overlay-only or presently unnecessary; it may become visible.
fn date_menu_chrome(p:&Paint<'_>)->f32{
    let k=p.s.theme.kit();
    let mm=k.metrics.menu.unwrap_or_else(||rune_kit_core::MenuMetrics::kit(k));
    2.*(mm.standard_padding.max(0.)+mm.standard_inner_border.max(0.))+
        rune_kit_core::ScrollBarStyle::from_kit(k).strip()
}
fn menu_max_width(p:&Paint<'_>,c:&Control,resizable:bool)->f32{
    let date=visible(p.m,&c.children).filter(|c|c.kind==Kind::DateField)
        .map(|c|layout::date_widths(c).total()).reduce(f32::max);
    if let Some(w)=date{
        let cap=(p.window_width-16.).max(1.);
        return if resizable{cap}else{(w+date_menu_chrome(p)).max(310.).min(cap)};
    }
    let cap=(p.window_width-12.).max(1.);
    if resizable{cap}else{310.0_f32.min(cap)}
}
pub(super) fn trigger(
    p: &Paint<'_>,
    c: &Control,
    button: El,
    w: f32,
    h: f32,
    enabled: bool,
    layers: &mut Vec<El>,
) -> El {
    if !enabled {
        return button;
    }
    if !super::owner_menu::has_entries(p.s,p.m,c) {
        return button.disabled(true).focusable(false).inert().opacity(0.52);
    }
    let button=super::owner_menu::mark_root(p,c,button);
    let id = c.id.clone();
    let owner = p.o.clone();
    let before = p.s.ribbon_ui.popup.as_ref();
    let was = before.map(|pop| pop.session.clone());
    let gate = before
        .filter(|pop| pop.owner.same(&owner) && pop.id == id)
        .map(Gate::new);
    let menu_key = owner.key("popup", &id);
    let on_toggle = owner.clone();
    let on_close = gate.clone();
    let resizable=before.and_then(|pop|p.m.controls.get(pop.path.last().unwrap_or(&pop.id)))
        .and_then(|c|c.collection.as_ref()).is_some_and(|v|v.menu_resize=="both");
    let max_width=menu_max_width(p,c,resizable);
    let mut menu = Menu::new(&menu_key)
        .trigger(button)
        .open(gate.is_some())
        .standard()
        .focus_return(owner.key("command", &id))
        .min_width(125.0_f32.min(max_width))
        .max_width(max_width)
        .on_toggle(move |s: &mut WindowState| {
            if same_session(was.as_ref(), s.ribbon_ui.popup.as_ref()) {
                toggle_menu(s, &on_toggle, &id);
            }
        })
        .on_close(move |s: &mut WindowState| {
            if let Some(g) = &on_close {
                collections::cancel_level(s,g);
                if let Some(b)=&g.managed {super::owner_menu::dismiss(s,b);}
                else{g.dismiss(&mut s.ribbon_ui);}
                super::dates::sync(s);
                super::searches::sync(s);
            }
        });
    let mut input_layers = Vec::new();
    if let Some(g) = &gate {
        for entry in entries(p, c, g, &mut input_layers) {
            menu = match entry {
                MenuEntry::Item(row) => menu.item(*row),
                MenuEntry::Separator => menu.separator(),
                MenuEntry::Label(t) => menu.group_label(t),
                MenuEntry::Custom(el) => menu.custom(el),
            };
        }
    }
    let at = layers.len();
    let trigger = if gate.is_some() && p.s.ribbon_ui.popup_geometry
        && matches!(inspect_plan(p.s), MenuPlan::Open {..}) {
        // The Win32 rectangular region cannot represent blurred or rounded
        // transparent corners. Use an opaque square Kit only for these opt-in
        // popup surfaces, leaving the ordinary native Rune menu untouched.
        let mut kit=p.s.theme.kit().clone();
        kit.radius=rune_kit_core::Radius::square();
        kit.elevation.md.clear();
        kit.elevation.floating.clear();
        menu=menu.backdrop_blur(0.).surface_fill(kit.c.surface_raised.alpha(1.0));
        let t=menu.build(&kit,layers).size(w,h);
        geometry::mark_surfaces(p.s,&mut layers[at..]);
        t
    } else {
        menu.build(p.s.theme.kit(), layers).size(w,h)
    };
    if let Some(g) = gate.as_ref().filter(|_| {
        before.is_some_and(|pop| {
            pop.keytips
                || p.m
                    .controls
                    .get(pop.path.last().unwrap_or(&pop.id))
                    .is_some_and(|c| contains_editor(p.m, c) || collections::is_kind(c.kind))
        })
    }) {
        for surface in &mut layers[at..] {
            let o = owner.clone();
            let g = g.clone();
            *surface = std::mem::replace(surface, el()).chain_on_key_preview(
                move |s: &mut WindowState, ev: &KeyEvent, tx: &mut Tx| menu_tip(s, &o, &g, ev, tx),
            );
        }
    }
    // The Kit will auto-focus its first row even for a keyboard-opened group.
    // A real pointer gesture, in contrast, explicitly hands control to the
    // target. A passive observer inside this modal sees the original down
    // without replacing the Kit's own outside-press handling, hit area or focus.
    if let Some(g) = gate.as_ref().filter(|_| {
        before.is_some_and(|pop| {
            pop.keytips
                && p.m
                    .controls
                    .get(pop.path.last().unwrap_or(&pop.id))
                    .is_some_and(|c| contains_editor(p.m, c))
        })
    }) {
        if let Some(surface) = layers[at..].last_mut() {
            let g = g.clone();
            let observer = el()
                .absolute(0., 0.)
                .size(0., 0.)
                .a11y_hidden()
                .on_any_press(move |s: &mut WindowState, _, _, tx: &mut Tx| {
                    if g.disarm_keytips(&mut s.ribbon_ui) {
                        tx.set_keyboard_cues(false);
                    }
                });
            *surface = std::mem::replace(surface, el()).child(observer);
        }
    }
    // Build the parent menu before appending editable Combo/Font layers. They
    // are sibling portals in Rune: reversing the order lets the outer modal
    // shield eat clicks intended for the inner list.
    super::owner_menu::mark_portals(p.s,&mut layers[at..]);
    layers.append(&mut input_layers);
    trigger.on_unmount(move |s: &mut WindowState, tx: &mut Tx| {
        if let Some(g)=&gate { collections::cancel_level(s,g);if let Some(b)=&g.managed{super::owner_menu::retire(s,b);return;} }
        if gate.as_ref().is_some_and(|g| g.dismiss(&mut s.ribbon_ui)) {
            if let Some(tab) = owner.doc(s).and_then(|m| m.active_tab.clone()) {
                focus_tab(tx, &owner, &tab);
            }
        }
    })
}

fn level_hints(m: &Model, c: &Control, state:Option<&WindowState>) -> Vec<Hint> {
    let mut hints: Vec<Hint> = if c.kind == Kind::DropDown {
        c.items
            .iter()
            .enumerate()
            .filter(|(_, i)| i.visible && i.enabled)
            .map(|(i, x)| Hint {
                id: x.id.clone(),
                tip: (i + 1).to_string(),
                route: Route::Command,
            })
            .collect()
    } else {
        visible(m, &c.children)
            .filter(|child| {
                !separator(child)
                    && !matches!(child.kind, Kind::Label | Kind::Progress)
                    && child.enabled
                    && (!child.kind.is_editor() || edit_widgets::focusable(child))
                    && (!is_menu(child) || state.map_or_else(||has_entries(m,child),|s|super::owner_menu::has_entries(s,m,child)))
            })
            .map(|child| {
                hint(
                    child,
                    if collections::is_kind(child.kind) || matches!(
                        child.kind,
                        Kind::Menu | Kind::DropDown | Kind::Group | Kind::SplitButton
                    ) {
                        Route::Menu
                    } else if child.kind == Kind::Slider || child.kind.is_editor() || child.kind==Kind::SearchBox {
                        Route::Focus
                    } else {
                        Route::Command
                    },
                )
            })
            .collect()
    };
    disambiguate(&mut hints);
    hints
}
// A Kit Menu is deliberately one roving Tab stop for ordinary commands. A
// collapsed Ribbon group additionally hosts independent native form fields.
// Walk its direct, actually interactive rows on a plain Tab only. Never route
// letters, composition, or a child Combobox popup's own search/list keys here.
fn mixed_tab(s: &mut WindowState, o: &Owner, gate: &Gate, ev: &KeyEvent, tx: &mut Tx) -> bool {
    if ev.key != Key::Tab
        || ev.mods.ctrl
        || ev.mods.alt
        || ev.mods.cmd
        || ev.mods.logo
        || tx.key_modifier_state().alt_graph()
        || tx.key_modifier_state().hyper()
        || tx.key_modifier_state().xkb_meta()
    {
        return false;
    }
    let Some(focused) = tx.focused().and_then(|k| k.rsplit('/').next()) else {
        return false;
    };
    let Some(pop) = s.ribbon_ui.popup.as_ref().filter(|p| gate.at(p)) else {
        return false;
    };
    let level = pop.path.last().unwrap_or(&pop.id);
    let Some(doc) = o.doc(s).filter(|m| m.revision == o.revision) else {
        return false;
    };
    let Some(parent) = doc.controls.get(level) else {
        return false;
    };
    if !contains_editor(doc, parent) {
        return false;
    }
    let mut keys = Vec::new();
    let mut at = None;
    for c in visible(doc, &parent.children).filter(|c| c.enabled) {
        let part = if c.kind==Kind::SearchBox {
            "command"
        } else if c.kind.is_editor() {
            if !edit_widgets::focusable(c) {
                continue;
            }
            "command"
        } else if c.kind == Kind::Slider {
            "command"
        } else if matches!(
            c.kind,
            Kind::Button | Kind::ToggleButton | Kind::Hyperlink | Kind::Tab
        ) || is_menu(c) && has_entries(doc, c)
        {
            "entry"
        } else {
            continue;
        };
        let key = if c.kind==Kind::DateField {
            let Some(key)=super::dates::focus_key(s,o,&c.id,Some(gate))else{continue};
            key
        }else if c.kind==Kind::SearchBox{
            let Some(key)=super::searches::focus_key(s,o,&c.id,Some(gate))else{continue};key
        }else{o.key(part,&c.id)};
        if key==focused||(c.kind==Kind::DateField&&super::dates::owns_field_focus(s,o,&c.id,Some(gate),focused))||
            (c.kind==Kind::SearchBox&&super::searches::owns_field_focus(s,o,&c.id,Some(gate),focused)) {
            at = Some(keys.len())
        }
        keys.push((c.id.clone(), key));
    }
    let Some(at) = at else { return false };
    if keys.len() < 2 {
        return false;
    }
    let next = if ev.mods.shift {
        (at + keys.len() - 1) % keys.len()
    } else {
        (at + 1) % keys.len()
    };
    let (to, key) = &keys[next];
    // Commit or cancel a field while its originating level still exists. Do
    // not focus a reused ID after an owner callback has changed the document.
    if let Some(rv) = edit_widgets::action_revision(s, o, to) {
        if gate.current(&s.ribbon_ui)
            && !blocked_by_app_overlay(&s.snapshot)
            && o.doc(s)
                .is_some_and(|m| m.revision == rv && m.can_activate(to))
        {
            // The target is already mounted. Do not retain a future focus request
            // if the owner hides or replaces the row before the next presentation.
            tx.focus(key.clone(), true);
            tx.scroll_into_view(key.clone());
        }
    }
    true
}
fn menu_tip(s: &mut WindowState, o: &Owner, gate: &Gate, ev: &KeyEvent, tx: &mut Tx) -> bool {
    if edit_widgets::has_composition(s) {
        if gate.disarm_keytips(&mut s.ribbon_ui) {
            tx.set_keyboard_cues(false);
        }
        return false;
    }
    if collections::navigation(s,gate,ev,tx){return true;}
    if ev.key == Key::Tab {
        if gate.disarm_keytips(&mut s.ribbon_ui) {
            tx.set_keyboard_cues(false);
        }
        if mixed_tab(s, o, gate, ev, tx) {
            return true;
        }
    }
    let Some(pop) = s.ribbon_ui.popup.as_ref().filter(|p| gate.at(p)) else {
        return false;
    };
    // Default Kit focus is not user adoption. Honor the explicitly armed
    // group KeyTip before a genuine field owns subsequent typing.
    if !pop.keytips && edit_widgets::is_editor_focus(s, tx) {
        return false;
    }
    let container = pop.path.last().unwrap_or(&pop.id);
    let Some(doc) = o.doc(s).filter(|m| m.revision == o.revision) else {
        return false;
    };
    let Some(c) = doc.controls.get(container) else {
        return false;
    };
    let explicit = pop.keytips;
    // In a mixed mouse-open menu preserve ordinary single-key activation while
    // navigation owns the keys. Do not start a half-entered multikey KeyTip or
    // consume modified text, auto-repeat, or a TextEdit's native input.
    if !explicit
        && (!contains_editor(doc, c)
            || ev.mods.ctrl
            || ev.mods.cmd
            || ev.mods.alt
            || ev.mods.logo
            || tx.key_modifier_state().alt_graph()
            || tx.key_modifier_state().hyper()
            || tx.key_modifier_state().xkb_meta()
            || tx.key_repeat()
            || !matches!(&ev.key, Key::Text(letter) if letter.chars().count() == 1))
    {
        return false;
    }
    let h = level_hints(doc,c,Some(s));
    if ev.key == Key::Backspace && !pop.prefix.is_empty() {
        s.ribbon_ui.popup.as_mut().unwrap().prefix.pop();
        return true;
    }
    // A Menu can lend focus to its first text row before the user adopts it.
    // Backspace edits a pending KeyTip prefix above; at the empty prefix it
    // must not erase the editor, and Delete must not reach it either.
    if explicit
        && matches!(ev.key, Key::Backspace | Key::Delete)
        && edit_widgets::is_editor_focus(s, tx)
    {
        return true;
    }
    let matched = if explicit {
        resolve(&h, &pop.prefix, ev)
    } else if let Key::Text(letter) = &ev.key {
        let ch = letter.to_uppercase();
        h.iter()
            .position(|v| v.tip == ch && v.tip.chars().count() == 1)
            .map_or(Hit::No, Hit::Found)
    } else {
        Hit::No
    };
    match matched {
        Hit::Found(i) => {
            let chosen = &h[i];
            let id = chosen.id.clone();
            if chosen.route == Route::Focus {
                if gate.disarm_keytips(&mut s.ribbon_ui) {
                    tx.set_keyboard_cues(false);
                }
                let key = if o.doc(s).and_then(|m|m.controls.get(&id)).is_some_and(|c|c.kind==Kind::DateField){
                    let Some(key)=super::dates::focus_key(s,o,&id,Some(gate))else{return true};key
                }else if o.doc(s).and_then(|m|m.controls.get(&id)).is_some_and(|c|c.kind==Kind::SearchBox){
                    let Some(key)=super::searches::focus_key(s,o,&id,Some(gate))else{return true};key
                }else{o.key("command",&id)};
                tx.focus(key.clone(), true);
                tx.scroll_into_view(key);
            } else if chosen.route == Route::Menu {
                if let Some(b)=&gate.managed{let mut path=vec![pop.id.clone()];path.extend(pop.path.iter().cloned());super::owner_menu::navigate(s,b,&path,&id,true);return true;}
                let into_grid = doc.controls.get(&id).is_some_and(|c| collections::is_kind(c.kind) && c.collection.as_ref().is_some_and(|v|v.entries.iter().any(|e|e.visible) || v.automatic_label.is_some() || v.none_label.is_some() || v.other_label.is_some()));
                if into_grid { tx.focus_when_shown(o.key("collection-view", &id), true); }
                if let Some(p) = s.ribbon_ui.popup.as_mut() {
                    p.prefix.clear();
                    p.level_session = Rc::new(());
                    p.renew_overlay_mark();
                    p.path.push(id);
                }
            } else {
                let target = if c.kind == Kind::DropDown {
                    (c.id.clone(), c.items.iter().position(|v| v.id == id))
                } else {
                    (id, None)
                };
                // The key listener is on the root portal; bind a leaf action to its actual level.
                let mut leaf = gate.clone();
                leaf.parents = pop.path.clone().into();
                leaf.select(s, o, &target.0, target.1);
            }
            true
        }
        Hit::Prefix(p) => {
            if let Some(pop) = s.ribbon_ui.popup.as_mut() {
                pop.prefix = p
            }
            true
        }
        Hit::No => {
            if matches!(ev.key, Key::Text(_)) && !ev.mods.ctrl && !ev.mods.cmd && !ev.mods.logo {
                if let Some(p) = s.ribbon_ui.popup.as_mut() {
                    p.prefix.clear();
                }
                // A mistyped mnemonic in an explicitly armed level must not
                // dirty its automatically focused first text field.
                return explicit
                    && edit_widgets::is_editor_focus(s, tx)
                    && !ev.mods.alt
                    && !tx.key_modifier_state().alt_graph()
                    && matches!(&ev.key, Key::Text(k) if k.chars().count() == 1 && k.chars().all(char::is_alphanumeric));
            }
            false
        }
    }
}
