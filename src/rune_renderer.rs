// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//! Render an FMX layout snapshot through Rune's real layout/text/CPU paint stack.
//! No window, GPU or installed FMX style is required.
#[path = "input_preview.rs"]
mod input_preview;
use crate::{theme::{palette,Palette},UiNode};
use rune::render::cpu_boot::{attach_text, CpuPainter, Scene, Target};
use rune::{el, text, Color, Cx, El, Env, Runtime, TextStyle};
use std::io::{self, Write};
use std::path::Path;


/// Parse snapshot colors to packed 0xRRGGBBAA without opacity/rounding loss.
/// A six-digit RGB assignment and its eight-digit opaque spelling are equivalent.
pub(crate) fn packed_rgba(s:&str)->Option<u32> {
    let s=s.strip_prefix('#')?;
    if !matches!(s.len(),6|8) || !s.bytes().all(|c|c.is_ascii_hexdigit()) {return None;}
    let v=u32::from_str_radix(s,16).ok()?;
    Some(if s.len()==6{(v<<8)|255}else{v})
}

/// Shared snapshot conversion. Older authoring data treats malformed optional
/// values as unspecified, while explicit fill mutation rejects malformed inputs.
pub(crate) fn color_or(s:Option<&str>, fallback:Color)->Color{
    s.and_then(packed_rgba).map(Color::srgba).unwrap_or(fallback)
}

pub(crate) fn check_mark(checked: bool, h: f32,t:&Palette) -> El {
    let s = 18.0_f32.min(h);
    let frame = el()
        .absolute(1.0, (h - s) * 0.5)
        .size(s, s)
        .radius(3.0)
        .border(1.0, Color::srgb(t.edge))
        .fill(Color::srgb(t.field));
    if checked {
        frame.child(
            el().absolute(s * 0.23, s * 0.23)
                .size(s * 0.54, s * 0.54)
                .radius(2.0)
                .fill(Color::srgb(t.check)),
        )
    } else {
        frame
    }
}
pub(crate) fn progress(frame: El, w: f32, h: f32, value: f32,t:&Palette) -> El {
    frame
        .role("progressbar")
        .fill(Color::srgb(t.track))
        .clip_rounded(h * 0.5)
        .child(
            el().absolute(0.0, 0.0)
                .size(w * value, h)
                .fill(Color::srgb(t.check)),
        )
}
fn caption(s: &str, x: f32, y: f32, w: f32, size: f32, color: Color) -> El {
    text(s.to_owned())
        .absolute(x, y)
        .w(w.max(0.0))
        .font(TextStyle::new(size, 400.0))
        .color(color)
        .truncate()
}

fn list_content(mut view: El, node: &UiNode, w: f32, h: f32,t:&Palette) -> El {
    let horizontal = node.axis.as_deref() == Some("x");
    let step = node
        .item_height
        .filter(|v| v.is_finite() && *v > 0.0)
        .unwrap_or(if horizontal { 100.0 } else { 32.0 })
        .max(1.0);
    let extent = if horizontal { w } else { h };
    let scroll = if horizontal {
        node.scroll_x
    } else {
        node.scroll_y
    };
    // A snapshot's scroll position can outlive a replacing list patch. Fit it
    // to the current content before slicing rows, just as a live viewport does.
    let max_offset = ((node.items.len() as f32) * step - extent).max(0.0);
    let offset = scroll.clamp(0.0, max_offset);
    let first = ((offset / step).floor().max(0.0) as usize).min(node.items.len());
    let last = (((offset + extent) / step).ceil().max(0.0) as usize).min(node.items.len());
    if first >= last {
        return view;
    }
    for i in first..last {
        let item = &node.items[i];
        let along = i as f32 * step;
        let (x, y, rw, rh) = if horizontal {
            (along - offset, -node.scroll_y, step, h)
        } else {
            (-node.scroll_x, along - offset, w, step)
        };
        let selected =
            item.selected || node.selected_index.and_then(|s| usize::try_from(s).ok()) == Some(i);
        let bg = if selected {
            t.selected_row
        } else if i % 2 == 0 {
            t.row
        } else {
            t.row_alt
        };
        let mut row = el()
            .absolute(x, y)
            .size(rw, rh)
            .clip_rounded(0.0)
            .fill(Color::srgb(bg))
            .opacity(if item.enabled { 1.0 } else { 0.55 });
        let two = !item.detail.is_empty() && rh >= 28.0;
        row = row.child(caption(
            &item.text,
            6.0,
            if two {
                1.0
            } else {
                ((rh - 17.0) / 2.0).max(0.0)
            },
            rw - 12.0,
            if two { 13.0 } else { 14.0 },
            t.authored(node.text_color.as_deref(),Color::srgb(if selected{t.selected_ink}else{t.ink})),
        ));
        if two {
            row = row.child(caption(&item.detail, 6.0, rh * 0.5, rw - 12.0, 11.0, Color::srgb(if selected && item.enabled { t.selected_detail } else { t.muted })));
        }
        view = view.child(row);
    }
    view
}

// Only initialized Kit controls may replace their own element, never a sibling's
// snapshot layout, styling, list virtualization or authored scroll position.
pub(crate) type WidgetPreview<'a> = dyn Fn(&UiNode, [f32; 4], bool) -> Option<El> + 'a;

pub(crate) fn snapshot_control(
    node: &UiNode,
    bounds: [f32; 4],
    inherited: bool,
    kit: &rune_kit_core::Kit,
    widget: &WidgetPreview<'_>,
) -> Option<El> {
    let t=palette(kit.dark);
    let [x, y, w, h] = bounds;
    if !node.visible || w <= 0.0 || h <= 0.0 {
        return None;
    }
    if let Some(view) = widget(node, bounds, inherited) {
        return Some(view);
    }
    let kind = node.kind.as_str();
    let opacity =
        node.opacity.unwrap_or(1.0).clamp(0.0, 1.0) * if inherited && !node.enabled { 0.55 } else { 1.0 };
    let radius = node
        .radius
        .unwrap_or(if matches!(kind, "button" | "edit") {
            4.0
        } else {
            0.0
        })
        .clamp(0.0, w.min(h) / 2.0);
    let [x, y] = crate::event_graphics::destination(node, x, y);
    let mut node_el = el()
        .absolute(x, y)
        .size(w, h)
        .radius(radius)
        .fill(t.frame_fill(kind, node.fill.as_deref()))
        .opacity(
            opacity
                * crate::animation::opacity_factor(node, crate::animation::visual_position(node)),
        );
    if matches!(
        kind,
        "form" | "scroll" | "list" | "edit" | "button" | "label"
    ) {
        node_el = node_el.clip_rounded(radius);
    }
    if kind == "input" {
        node_el = node_el.child(input_preview::element(node, w, h, kit));
    }
    if kind == "edit" && node.multiline {
        node_el = node_el.child(
            text(node.display_text().to_owned())
                .absolute(6., 4.)
                .w((w - 12.).max(0.))
                .font(TextStyle::new(14., 400.))
                .color(t.authored(node.text_color.as_deref(),Color::srgb(t.ink))),
        );
    } else if matches!(kind, "label" | "button" | "edit") {
        let s = node.display_text();
        let placeholder = s.is_empty() && kind == "edit";
        let s = if placeholder {
            node.placeholder.as_deref().unwrap_or("")
        } else {
            s
        };
        let inset = if kind == "label" { 0.0 } else { 6.0 };
        if let Some(face) = &node.button_face {
            let ink = t.authored(node.text_color.as_deref(), Color::srgb(if node.fill.is_none() { t.button_ink } else { t.ink }));
            node_el = crate::button_face::paint(node_el, node, face, s, w, h,
                node.font_size.unwrap_or(15.), ink, inherited && node.enabled);
        } else {
            node_el = node_el.child(caption(
            s,
            inset,
            ((h - node.font_size.map_or(18.,|s|s.min(h)*1.25)) / 2.0).max(0.0),
            w - 2.0 * inset,
            node.font_size.unwrap_or(14.),
            if placeholder { Color::srgb(t.muted) } else { t.authored(node.text_color.as_deref(), Color::srgb(if kind=="button" && node.fill.is_none(){ t.button_ink }else{ t.ink })) },
        ).font(crate::fonts::style(node,node.font_size.unwrap_or(14.))));
        }
        if kind == "edit" && node.edit_state().is_some_and(|s| s.error.is_some()) {
            node_el = node_el.border(1.0, Color::srgb(t.error));
        }
    }
    node_el = crate::event_graphics::paint(node, node_el, w, h);
    if kind == "progress" {
        node_el = progress(node_el, w, h, node.value,t);
    }
    if kind == "checkbox" {
        node_el = node_el
            .child(check_mark(node.value == 1.0, h,t))
            .child(caption(
                node.display_text(),
                29.0,
                ((h - 18.0) * 0.5).max(0.0),
                w - 29.0,
                14.0,
                t.authored(node.text_color.as_deref(), Color::srgb(t.ink)),
            ));
    }
    if kind == "image" {
        node_el = crate::image::paint(
            node_el,
            node.raster.as_ref(),
            node.image_mode.as_deref(),
            w,
            h,
        );
    }
    if kind == "list" {
        node_el = list_content(node_el, node, w, h,t);
    }
    let (sx, sy) = if kind == "scroll" {
        (node.scroll_x, node.scroll_y)
    } else {
        (0.0, 0.0)
    };
    for child in &node.children {
        // FMX already resolved Align, anchoring and parent-local layout at serialization time.
        if let Some(view) = snapshot_control(
            child,
            [child.x - sx, child.y - sy, child.w, child.h],
            inherited && node.enabled,
            kit,
            widget,
        ) {
            node_el = node_el.child(view);
        }
    }
    Some(node_el)
}

struct Snapshot {
    kit: rune_kit_core::Kit,
    preview_combo: rune_kit_core::ComboboxState,
    root: UiNode,
    w: f32,
    h: f32,
}
fn view(s: &Snapshot, _: &mut Cx<Snapshot>) -> El {
    snapshot_body(&s.root, s.w, s.h, &s.kit, &|_, _, _| None)
}

pub(crate) fn snapshot_body(
    root: &UiNode,
    width: f32,
    height: f32,
    kit: &rune_kit_core::Kit,
    widget: &WidgetPreview<'_>,
) -> El {
    let (w, h) = (
        if root.w > 0.0 { root.w } else { width },
        if root.h > 0.0 { root.h } else { height },
    );
    let shell = el()
        .size(width, height)
        .fill(Color::srgb(palette(kit.dark).window))
        .clip_rounded(0.0);
    match snapshot_control(root, [root.x, root.y, w, h], true, kit, widget) {
        Some(content) => shell.child(content),
        None => shell,
    }
}

#[cfg(any(windows, target_os = "linux"))]
fn preview_input_tree(node: &UiNode) -> bool {
    node.visible
        && (node.widget.is_some() || node.input.is_some() || node.multiline || node.kind == "ribbon" || node.children.iter().any(preview_input_tree))
}

fn pixels(tree: &UiNode, w: u32, h: u32,dark:bool) -> io::Result<Vec<u8>> {
    if !crate::valid_size(w, h) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "unsupported image dimensions",
        ));
    }
    #[cfg(any(windows, target_os = "linux"))]
    if crate::data_nav::uses_widgets(tree) || preview_input_tree(tree) {
        return crate::gui::preview_widgets_themed(tree, w, h,dark);
    }
    let size = (w as f32, h as f32);
    let rt = Runtime::new(
        Snapshot {
            root: tree.clone(),
            kit: rune_kit_core::Kit::neutral(dark),
            preview_combo: Default::default(),
            w: size.0,
            h: size.1,
        },
        view,
        size,
        Env::new(dark, 1.0),
    );
    paint_runtime(rt, w, h)
}

pub(crate) fn paint_runtime<S: 'static>(mut rt: Runtime<S>, w: u32, h: u32) -> io::Result<Vec<u8>> {
    // CPU text paint consumes glyph masks. Installing this before frame is essential:
    // most glyphs never enter the mask atlas on the default outline/GPU path.
    attach_text(&mut rt.text.atlas);
    rt.frame(0.0);
    let mut buf = vec![0; w as usize * h as usize * 4];
    let mut painter = CpuPainter::new(1);
    painter.fill_masks(&mut rt.text.atlas);
    let scene = Scene::new(
        &rt.instances,
        &rt.text.atlas,
        &rt.images,
        (w, h),
        rt.clear_color(),
    )
    // Kit scrollers can carry ancestor clips and transforms in this per-frame table.
    // Without it Scene treats their spatial IDs as identity, painting outside the viewport.
    .spatial_nodes(rt.spatial_nodes());
    painter
        .paint(&scene, &mut Target::new(&mut buf, w, h))
        .map_err(|why| io::Error::other(format!("Rune CPU paint could not draw scene: {why:?}")))?;
    // Rune's CPU Target packs BGRA on every supported desktop; PNG expects RGBA.
    for p in buf.as_chunks_mut::<4>().0 {
        p.swap(0, 2);
    }
    Ok(buf)
}

pub fn render_tree_to_png_file(
    tree: Option<&UiNode>,
    width: u32,
    height: u32,
    path: &str,
) -> io::Result<()> {
    // The Rust convenience API has no host. Keep its historical, deterministic dark preview.
    render_tree_to_png_themed(tree,width,height,path,true)
}
pub(crate) fn render_tree_to_png_themed(tree:Option<&UiNode>,width:u32,height:u32,path:&str,dark:bool)->io::Result<()> {
    let tree = tree.ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "no tree loaded"))?;
    crate::fonts::seal();
    // Every control in a PNG samples the same instant, including the widget preview path.
    let mut frozen;
    let tree = if tree.controlled_animation_count != 0 {
        frozen = tree.clone();
        crate::animation::freeze(&mut frozen, std::time::Instant::now());
        &frozen
    } else {
        tree
    };
    let pixels = pixels(tree, width, height,dark)?;
    let dest = Path::new(path);
    let parent = dest
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    let mut pending = tempfile::NamedTempFile::new_in(parent)?;
    {
        let mut encoder = png::Encoder::new(pending.as_file_mut(), width, height);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        let mut writer = encoder.write_header()?;
        writer.write_image_data(&pixels)?;
        writer.finish()?;
    }
    pending.as_file_mut().flush()?;
    pending.persist(dest).map_err(|e| e.error)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[cfg(any(windows, target_os = "linux"))]
    #[test]
    fn legacy_snapshot_ignores_widgets_in_inactive_pages() {
        let baseline = json!({"name":"root","kind":"form","w":200,"h":110,"children":[
            {"name":"old","kind":"label","w":180,"h":26,"text":"Atlas document"}]});
        let mut extended = baseline.clone();
        let children = extended["children"].as_array_mut().unwrap();
        children.push(
            json!({"name":"features","kind":"layout","visible":false,"y":32,"w":190,"h":72,
            "children":[
                {"name":"tabs","kind":"tabs","w":180,"h":28,"data_nav":
                    {"active":"first","entries":[{"key":"first","label":"First"}]}},
                {"name":"memo","kind":"edit","multiline":true,"text":"sample","y":32,"w":180,"h":36}
            ]}),
        );
        let before = render(baseline, 200, 110);
        assert_eq!(before, render(extended.clone(), 200, 110));
        extended["children"][1]["visible"] = json!(true);
        assert_ne!(before, render(extended, 200, 110));
    }

    #[cfg(any(windows, target_os = "linux"))]
    #[test]
    fn authored_semantic_roles_track_the_host_without_rewriting_hex_or_scene_content() {
        let doc = json!({"name":"F","kind":"form","w":100,"h":60,"fill":"@field","children":[
            {"name":"card","kind":"rect","x":2,"y":2,"w":26,"h":24,"fill":"@selected_row"},
            {"name":"marker","kind":"rect","x":31,"y":2,"w":24,"h":24,"fill":"#fc007b"},
            {"name":"label","kind":"label","x":2,"y":26,"w":96,"h":31,"text":"THEME","text_color":"@error","font_size":21}]});
        let tree: UiNode = serde_json::from_value(doc).unwrap();
        let unpack=|v:u32|[(v>>16) as u8,(v>>8) as u8,v as u8,255];
        for dark in [false,true] {
            let t=crate::theme::palette(dark);
            let image=pixels(&tree,100,60,dark).unwrap();
            assert_eq!(pixel(&image,100,10,10),&unpack(t.selected_row));
            assert_eq!(pixel(&image,100,40,10),&[252,0,123,255]);
            assert_eq!(pixel(&image,100,85,10),&unpack(t.field));
            assert!(image.chunks_exact(4).any(|p| p==unpack(t.error)),
                "expected an opaque authored theme-colored label");
            assert!(t.role("@accidental").is_none());
        }
    }

    #[test]
    fn visible_kit_sibling_does_not_change_legacy_scroll_list_or_root_geometry() {
        let baseline = json!({"name":"F","kind":"form","w":180,"h":96,"fill":"#ffffff","children":[
          {"name":"S","kind":"scroll","x":4,"y":4,"w":34,"h":24,"axis":"xy","scroll_x":20,"scroll_y":40,
           "children":[{"name":"old","kind":"rect","w":64,"h":40,"fill":"#ff4521"},
                       {"name":"marker","kind":"rect","x":24,"y":41,"w":60,"h":35,"fill":"#11ff66"}]},
          {"name":"L","kind":"list","x":4,"y":44,"w":64,"h":40,"scroll_y":999,"item_height":32,
           "selected_index":2,"items":[{"key":"a","text":"First"},{"key":"b","text":"Second"},{"key":"c","text":"Last"}]}]});
        // The output surface is deliberately larger than the authored form.
        let (w, h) = (200u32, 110u32);
        let before = render(baseline.clone(), w, h);
        let (w_us, h_us) = (w as usize, h as usize);
        assert_eq!(pixel(&before, w_us, 12, 10), &[17, 255, 102, 255]);
        assert_eq!(pixel(&before, w_us, 63, 75), &[35, 98, 186, 255]); // selected final row
        for widget in [
            json!({"name":"on","kind":"input","x":76,"y":4,"w":72,"h":30,
                  "input":{"type":"switch","checked":true}}),
            json!({"name":"tabs","kind":"tabs","x":76,"y":4,"w":96,"h":32,
                  "data_nav":{"active":"one","entries":[{"key":"one","label":"A"}]}}),
        ] {
            let mut mixed = baseline.clone();
            mixed["children"].as_array_mut().unwrap().push(widget);
            let after = render(mixed, w, h);
            assert_ne!(before, after, "the extended widget must really paint");
            for y in 0..h_us {
                let at = y * w_us * 4;
                assert_eq!(
                    &before[at..at + 72 * 4],
                    &after[at..at + 72 * 4],
                    "mixed sibling changed row {y}"
                );
            }
            assert_eq!(pixel(&before, w_us, 190, 80), pixel(&after, w_us, 190, 80));
        }
    }

    #[cfg(any(windows, target_os = "linux"))]
    #[test]
    fn disclosure_projects_its_scrolled_child_through_snapshot_geometry() {
        let scroll = json!({"name":"S","kind":"scroll","w":80,"h":20,"scroll_y":40,
            "children":[{"name":"old","kind":"rect","w":80,"h":40,"fill":"#fc1002"},
                        {"name":"current","kind":"rect","w":80,"h":20,"y":40,"fill":"#11ff66"}]});
        let section = |open| {
            json!({"name":"details","kind":"disclosure","w":120,"h":75,
            "data_nav":{"open":open,"title":"Fold"},"children":[scroll.clone()]})
        };
        let count = |buf: &[u8], rgb: [u8; 3]| {
            buf.as_chunks::<4>()
                .0
                .iter()
                .filter(|p| p[..3] == rgb)
                .count()
        };
        let open = render(section(true), 120, 75);
        assert!(
            count(&open, [17, 255, 102]) >= 100,
            "open section lost the scrolled marker"
        );
        assert_eq!(
            count(&open, [252, 16, 2]),
            0,
            "open section reset its child scroll"
        );
        let closed = render(section(false), 120, 75);
        assert_eq!(
            count(&closed, [17, 255, 102]),
            0,
            "closed section painted its body"
        );
    }

    #[cfg(any(windows, target_os = "linux"))]
    #[test]
    fn tabstrip_inside_scroll_never_paints_outside_the_viewport() {
        // A Kit TabStrip uses spatial draw records. Their ancestor clip must be
        // honored even when the authored tab strip is wider than its viewport.
        let root = |visible| {
            json!({"name":"F","kind":"form","w":260,"h":120,"fill":"#263243","children":[
            {"name":"S","kind":"scroll","axis":"xy","x":18,"y":19,"w":137,"h":61,
             "scroll_x":35,"scroll_y":31,"fill":"#10292e","children":[
                {"name":"T","kind":"tabs","x":43,"y":38,"w":178,"h":38,"visible":visible,
                 "data_nav":{"active":"b","entries":[
                    {"key":"a","label":"Left"},{"key":"b","label":"Right"}]}}
             ]}]})
        };
        let (shown, hidden) = (render(root(true), 260, 120), render(root(false), 260, 120));
        let mut inside = false;
        for y in 0..120 {
            for x in 0..260 {
                let different = pixel(&shown, 260, x, y) != pixel(&hidden, 260, x, y);
                if (18..155).contains(&x) && (19..80).contains(&y) {
                    inside |= different;
                } else {
                    assert!(
                        !different,
                        "tab strip escaped its ancestor clip at ({x},{y})"
                    );
                }
            }
        }
        assert!(
            inside,
            "the visible tab strip must also paint inside the viewport"
        );
    }

    #[cfg(any(windows, target_os = "linux"))]
    #[test]
    fn tab_pages_select_one_color_and_clip_body_inside_scrolled_ancestor() {
        let page = |id, mark, fill| {
            json!({"name":id,"kind":"layout","x":0,"y":31,"w":165,"h":45,
            "children":[{"name":mark,"kind":"rect","x":-8,"y":-16,"w":199,"h":90,"fill":fill}]})
        };
        let tabs = |active| {
            let item = json!({"name":"tabs","kind":"tabs","x":27,"y":19,"w":165,"h":100,
               "data_nav":{"active":active,"tab_header":{"position":"top","height":30},
                "entries":[{"key":"a","label":"Alpha","page":"first"},{"key":"b","label":"Beta","page":"second"}]},
                "children":[page("first","r","#f44242"),page("second","g","#10ce65")]});
            json!({"name":"F","kind":"form","w":210,"h":134,"fill":"#253142","children":[
                {"name":"S","kind":"scroll","x":11,"y":12,"w":150,"h":103,"axis":"xy","scroll_x":20,"scroll_y":9,
                "children":[item]}]})
        };
        let a = render(tabs("a"), 210, 134);
        let b = render(tabs("b"), 210, 134);
        assert_eq!(pixel(&a, 210, 56, 70), &[244, 66, 66, 255]);
        assert_eq!(pixel(&b, 210, 56, 70), &[16, 206, 101, 255]);
        for (x, y) in [(56, 100), (163, 70), (5, 60), (56, 122)] {
            assert_eq!(
                pixel(&a, 210, x, y),
                pixel(&b, 210, x, y),
                "page leaked at ({x},{y})"
            );
        }
    }

    fn render(node: serde_json::Value, w: u32, h: u32) -> Vec<u8> {
        let root: UiNode = serde_json::from_value(node).unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("Юникод.png");
        render_tree_to_png_file(Some(&root), w, h, path.to_str().unwrap()).unwrap();
        let mut reader = png::Decoder::new(std::fs::File::open(&path).unwrap())
            .read_info()
            .unwrap();
        let mut buf = vec![0; reader.output_buffer_size()];
        let frame = reader.next_frame(&mut buf).unwrap();
        assert_eq!(
            (frame.width, frame.height, frame.color_type),
            (w, h, png::ColorType::Rgba)
        );
        buf.truncate(frame.buffer_size());
        buf
    }

    fn pixel(buf: &[u8], w: usize, x: usize, y: usize) -> &[u8] {
        let off = (y * w + x) * 4;
        &buf[off..off + 4]
    }

    #[test]
    fn png_is_rgba_and_scroll_uses_content_offsets_and_clips_at_viewport() {
        let buf = render(
            json!({"name":"F","kind":"form","w":80,"h":60,"fill":"#ffffffff","children":[
                {"name":"S","kind":"scroll","x":10,"y":12,"w":24,"h":14,"scroll_y":17,
                 "children":[{"name":"R","kind":"rect","x":3,"y":19,"w":45,"h":25,"fill":"#ed230aff"}]},
                {"name":"I","kind":"rect","x":0,"y":0,"w":9,"h":9,"visible":false,"fill":"#000000ff"}
            ]}),
            80,
            60,
        );
        let red = pixel(&buf, 80, 17, 19);
        assert!(
            red[0] > 215 && red[1] < 65 && red[2] < 45 && red[3] == 255,
            "{red:?}"
        );
        for (x, y) in [(2, 2), (38, 19), (17, 31)] {
            let outside = pixel(&buf, 80, x, y);
            assert!(
                outside[0] > 248 && outside[1] > 248 && outside[2] > 248,
                "({x},{y}) = {outside:?}"
            );
        }
    }

    #[test]
    fn glyphs_change_with_the_cyrillic_text_and_edit_placeholder() {
        fn frame(value: &str, placeholder: &str) -> Vec<u8> {
            render(
                json!({"name":"e","kind":"edit","w":220,"h":40,"text":value,"placeholder":placeholder}),
                220,
                40,
            )
        }
        let blank = frame("", "");
        let a = frame("МАМА", "");
        let b = frame("ПАПА", "");
        let hint = frame("", "подсказка");
        assert!(a != blank, "no text drawn");
        assert!(a != b, "all glyphs are identical boxes");
        assert!(blank != hint, "edit placeholder invisible");
    }

    #[test]
    fn list_selection_and_item_detail_reach_the_png() {
        fn frame(selected: i32, detail: &str) -> Vec<u8> {
            render(
                json!({"name":"l","kind":"list","w":180,"h":84,"item_height":38,"selected_index":selected,
                "items":[{"key":"1","text":"One","detail":detail},{"key":"2","text":"Two"}]}),
                180,
                84,
            )
        }
        let a = frame(0, "");
        let b = frame(1, "");
        assert_ne!(pixel(&a, 180, 160, 20), pixel(&b, 180, 160, 20));
        assert_ne!(pixel(&a, 180, 160, 56), pixel(&b, 180, 160, 56));
        assert!(a != frame(0, "Описание"), "detail text is absent");
    }

    #[test]
    fn malformed_color_and_zero_opacity_do_not_panic_or_paint() {
        let tree = json!({"name":"f","kind":"form","fill":"#ffffff","w":24,"h":20,
            "children":[{"name":"r","kind":"rect","w":22,"h":20,"fill":"#я12ян","opacity":0.0}]});
        let buf = render(tree, 24, 20);
        assert_eq!(pixel(&buf, 24, 10, 9), &[255, 255, 255, 255]);
    }

    #[test]
    fn rounded_rectangle_and_half_opacity_are_visible_in_final_pixels() {
        let buf = render(
            json!({"name":"F","kind":"form","w":40,"h":40,"fill":"#ffffff","children":[
                {"name":"round","kind":"rect","x":4,"y":4,"w":32,"h":32,"fill":"#ff0000ff","radius":14,"opacity":0.5}
            ]}),
            40,
            40,
        );
        let center = pixel(&buf, 40, 20, 20);
        assert!(
            center[0] > 245 && (100..=205).contains(&center[1]) && center[1] == center[2],
            "{center:?}"
        );
        let corner = pixel(&buf, 40, 4, 4);
        assert!(
            corner[0] > 245 && corner[1] > 245 && corner[2] > 245,
            "{corner:?}"
        );
    }

    #[test]
    fn malformed_color_uses_the_same_fallback_as_an_unspecified_color() {
        fn frame(fill: Option<&str>) -> Vec<u8> {
            render(
                json!({"name":"r","kind":"rect","w":24,"h":20,"fill":fill}),
                24,
                20,
            )
        }
        let fallback = frame(None);
        for bad in [
            "#+12345", " #ff9900", "#12é34", "#12 Z56", "#12345", "f0e2cc",
        ] {
            assert_eq!(frame(Some(bad)), fallback, "{bad:?}");
        }
        assert_ne!(frame(Some("#FF9900")), fallback);
    }
}
