// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
#[cfg(any(windows, target_os = "linux"))]
#[test]
fn typed_inputs_reject_stale_hidden_and_invalid_gestures_without_echo() {
    let _window_test = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let mut ctx = CallbackContext {
        host: Cell::new(null_mut()),
        events: Default::default(),
        reply_code: Cell::new(None),
    };
    let h = Host(rune_host_create(
        Some(callback),
        (&mut ctx as *mut CallbackContext).cast(),
    ));
    ctx.host.set(h.0);
    let form = json!({"name":"F","kind":"form","children":[{"name":"Range","kind":"input","input":{"type":"range","min":0,"max":100,"step":1,"low":12,"high":40}},{"name":"Readonly","kind":"edit","multiline":true,"read_only":true,"text":"original"}]});
    assert_eq!(h.load(&form.to_string()), OK);
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let gui = scope.client();
    let stamp = gui.snapshot(None).unwrap().unwrap().stamp;
    let patch = |v: Value| unsafe {
        rune_bridge_patch_input(h.0, c("Range").as_ptr(), c(&v.to_string()).as_ptr())
    };
    assert_eq!(patch(json!({"low":50,"high":40})), OUT_OF_RANGE);
    assert_eq!(patch(json!({"low":11,"high":55})), OK);
    assert_eq!(
        gui.input_change(stamp, "Range", 0, json!({"low":2,"high":3})),
        Err(STALE)
    );
    assert!(ctx.events.borrow().is_empty());
    assert_eq!(
        gui.input_change(stamp, "Range", 1, json!({"low":3,"high":4})),
        Ok(())
    );
    let changed_stamp = gui.snapshot(None).unwrap().unwrap().stamp;
    // The final release sample, identical after normalization, is not a new edit.
    assert_eq!(
        gui.input_change(stamp, "Range", 1, json!({"low":3.0,"high":4.0})),
        Ok(())
    );
    assert!(gui.snapshot(Some(changed_stamp)).unwrap().is_none());
    assert_eq!(ctx.events.borrow().len(), 1);
    assert_eq!(
        unsafe { rune_bridge_set_enabled(h.0, c("Range").as_ptr(), 0) },
        OK
    );
    assert_eq!(
        gui.input_change(stamp, "Range", 1, json!({"low":2,"high":3})),
        Err(UNKNOWN_CONTROL)
    );
    assert_eq!(
        gui.edit_input(stamp, "Readonly", 0, "modified".into(), 2),
        Err(UNKNOWN_CONTROL)
    );
    assert_eq!(ctx.events.borrow().len(), 1);
    assert_eq!(h.load(&form.to_string()), OK);
    assert_eq!(
        gui.input_change(stamp, "Range", 0, json!({"low":2,"high":3})),
        Err(STALE)
    );
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn password_tree_is_not_renderable_and_readonly_dates_numbers_do_not_emit_edits() {
    let _lock = crate::host::WINDOW_TEST_LOCK
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let mut ctx = CallbackContext {
        host: Cell::new(null_mut()),
        events: Default::default(),
        reply_code: Cell::new(None),
    };
    let h = Host(rune_host_create(
        Some(callback),
        (&mut ctx as *mut CallbackContext).cast(),
    ));
    ctx.host.set(h.0);
    let form = json!({"name":"F","kind":"form","children":[
        {"name":"Num","kind":"input","read_only":true,"input":{"type":"number","value":2,"min":0,"max":100,"step":1}},
        {"name":"Date","kind":"input","read_only":true,"input":{"type":"date","value":null}},
        {"name":"Ordinary","kind":"edit","text":"old","password":false}
    ]});
    assert_eq!(h.load(&form.to_string()), OK);
    let mut rejected = form;
    rejected["children"][2]["password"] = json!(true);
    rejected["children"][2]["text"] = json!("synthetic-probe");
    assert_eq!(h.load(&rejected.to_string()), INVALID_SCHEMA);
    assert_eq!(h.read("Ordinary")["text"], "old");
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let gui = scope.client();
    let initial = gui.snapshot(None).unwrap().unwrap().stamp;
    for (name, value) in [
        ("Num", json!({"value":3.0})),
        ("Date", json!({"value":"2024-02-29"})),
    ] {
        assert_eq!(
            gui.input_change(initial, name, 0, value.clone()),
            Err(UNKNOWN_CONTROL)
        );
    }
    assert!(ctx.events.borrow().is_empty());
    assert!(gui.snapshot(Some(initial)).unwrap().is_none());
    for (name, value) in [
        ("Num", json!({"value":3.0})),
        ("Date", json!({"value":"2024-02-29"})),
    ] {
        assert_eq!(
            unsafe {
                rune_bridge_patch_input(h.0, c(name).as_ptr(), c(&value.to_string()).as_ptr())
            },
            OK
        );
        let snap = gui.snapshot(None).unwrap().unwrap();
        let node = snap
            .tree
            .children
            .iter()
            .find(|child| child.name == name)
            .unwrap();
        assert_eq!(node.input.as_ref().unwrap().value(), value);
    }
    assert!(ctx.events.borrow().is_empty());
}

#[test]
fn explicit_integer_and_legacy_decimal_numbers_obey_distinct_atomic_contracts() {
    let h = Host(rune_host_create(None, std::ptr::null_mut()));
    let form = json!({"name":"F","kind":"form","children":[
        {"name":"Whole","kind":"input","input":{"type":"number","value":2,"min":0.2,"max":100.5,"step":1,"integer":true}},
        {"name":"Decimal","kind":"input","input":{"type":"number","value":1.5,"min":0,"max":100,"step":1}}
    ]});
    assert_eq!(h.load(&form.to_string()), OK);
    let patch = |name: &str, v: f64| unsafe {
        rune_bridge_patch_input(
            h.0,
            c(name).as_ptr(),
            c(&json!({"value":v}).to_string()).as_ptr(),
        )
    };
    assert_eq!(patch("Whole", 7.5), OUT_OF_RANGE);
    assert_eq!(patch("Whole", 100.5), OUT_OF_RANGE);
    assert_eq!(patch("Whole", 1.0), OK);
    assert_eq!(patch("Decimal", 6.25), OK);
    for (field, val) in [("value", 1.5), ("step", 0.5)] {
        let mut bad = form.clone();
        bad["children"][0]["input"][field] = json!(val);
        assert_eq!(h.load(&bad.to_string()), INVALID_SCHEMA);
    }
    let value = |name: &'static str| unsafe {
        host_ref(h.0)
            .unwrap()
            .run(move |state| Ok(state.node(name, false)?.input.as_ref().unwrap().value()))
            .unwrap()
    };
    assert_eq!(value("Whole")["value"].as_f64(), Some(1.0));
    assert_eq!(value("Decimal")["value"].as_f64(), Some(6.25));
}

#[test]
fn edit_max_length_utf16_checks_exact_owner_writes_and_direct_user_calls_atomically() {
    let h = Host::new();
    let scene = |field: Value| json!({"name":"F","kind":"form","children":[field]}).to_string();
    let limited = json!({"name":"E","kind":"edit","text":"\u{1f600}","max_length":2});
    assert_eq!(h.load(&scene(limited.clone())),OK);
    let before=h.read("E");
    assert_eq!(before["caret"],1); // a caret is a scalar offset, not the UTF-16 wire budget
    let edit=|text:&str|unsafe{rune_bridge_edit_input(h.0,c("E").as_ptr(),c(text).as_ptr(),2)};
    let push=|text:&str|unsafe{rune_bridge_push_text(h.0,c("E").as_ptr(),c(text).as_ptr())};
    for call in [edit("\u{1f600}a"),push("\u{1f600}a"),h.patch("E",&json!({"rev":0,"text":"\u{1f600}a","force":true}))] {
        assert_eq!(call,OUT_OF_RANGE);
    }
    assert_eq!(h.read("E"),before);
    assert_eq!(push("xy"),OK);
    assert_eq!(h.patch("E",&json!({"rev":0,"text":"over"})),STALE);
    let accepted=h.read("E");
    let mut too_long=limited.clone();
    too_long["text"]=json!("xyz");
    assert_eq!(h.load(&scene(too_long)),OUT_OF_RANGE);
    for f in [json!({"name":"Bad","kind":"edit","max_length":-1}),json!({"name":"Bad","kind":"edit","max_length":2147483648u64}),json!({"name":"Bad","kind":"edit","multiline":true,"max_length":2}),json!({"name":"Bad","kind":"button","max_length":2})] {
        assert_eq!(h.load(&scene(f)),INVALID_SCHEMA);
    }
    assert_eq!(h.read("E"),accepted);
    for e in [json!({"name":"E","kind":"edit"}),json!({"name":"E","kind":"edit","max_length":0})] {
        assert_eq!(h.load(&scene(e)),OK);
        assert_eq!(push("long \u{1f600} text"),OK);
    }
}

#[cfg(any(windows, target_os = "linux"))]
#[test]
fn dynamic_combo_owner_snapshot_is_atomic_quiet_and_invalidates_old_gestures() {
    let _window_test = crate::host::WINDOW_TEST_LOCK
        .lock().unwrap_or_else(|e| e.into_inner());
    let mut ctx = CallbackContext {
        host: Cell::new(null_mut()),
        events: Default::default(),
        reply_code: Cell::new(None),
    };
    let h = Host(rune_host_create(Some(callback), (&mut ctx as *mut CallbackContext).cast()));
    ctx.host.set(h.0);
    let a = json!({"key":"a","label":"Same","enabled":true});
    let b = json!({"key":"b","label":"Same","enabled":true});
    let off = json!({"key":"off","label":"Disabled","enabled":false});
    let original = json!({"name":"F","kind":"form","children":[
        {"name":"Combo","kind":"input","input":{"type":"combo","options":[a.clone(),b.clone(),off.clone()],"selected":"a"}},
        {"name":"Radio","kind":"input","input":{"type":"radio","options":[a.clone()],"selected":"a"}}
    ]});
    assert_eq!(h.load(&original.to_string()), OK);
    let scope = unsafe { &*h.0 }.open_gui().unwrap();
    let gui = scope.client();
    let initial = gui.snapshot(None).unwrap().unwrap().stamp;
    let patch = |name: &str, value: Value| unsafe {
        rune_bridge_patch_input(h.0, c(name).as_ptr(), c(&value.to_string()).as_ptr())
    };
    let same = json!({"options":[a.clone(),b.clone(),off.clone()],"selected":"a"});
    assert_eq!(patch("Combo",same.clone()), OK);
    assert!(gui.snapshot(Some(initial)).unwrap().is_none(), "identical full snapshot must not invalidate content");
    for invalid in [
        json!({"options":[a.clone(),a.clone()],"selected":"a"}),
        json!({"options":[a.clone()],"selected":"missing"}),
        json!({"options":[a.clone()]}),
        json!({"options":[{"key":"a","label":"Same","detail":"not a combo field"}],"selected":"a"}),
        json!({"options":[{"key":" ","label":"Same"}],"selected":null}),
        json!({"options":[{"key":"a","label":"x".repeat(4097)}],"selected":null}),
        json!({"options":[{"key":"x".repeat(513),"label":"Same"}],"selected":null}),
        json!({"options":[a.clone()],"selected":17}),
    ] {
        assert_eq!(patch("Combo", invalid), INVALID_SCHEMA);
        assert!(gui.snapshot(Some(initial)).unwrap().is_none());
    }
    // serde Value alone would collapse these conflicting actual JSON fields.
    for duplicate in [
        r#"{"options":[{"key":"a","label":"A"}],"selected":"a","selected":null}"#,
        r#"{"options":[],"options":[{"key":"a","label":"A"}],"selected":"a"}"#,
        r#"{"options":[{"key":"a","label":"A","label":"B"}],"selected":"a"}"#,
    ] {
        assert_eq!(unsafe {
            rune_bridge_patch_input(h.0, c("Combo").as_ptr(), c(duplicate).as_ptr())
        }, INVALID_SCHEMA);
        assert!(gui.snapshot(Some(initial)).unwrap().is_none());
    }
    assert_eq!(patch("Radio",same.clone()), INVALID_SCHEMA);
    assert_eq!(gui.input_change(initial,"Combo",0,same.clone()), Err(INVALID_SCHEMA));
    assert_eq!(gui.input_change(initial,"Combo",0,json!({"selected":"off"})),Err(UNKNOWN_CONTROL));
    assert!(ctx.events.borrow().is_empty());
    // Rename and reorder, with the same selected key. A still-visible old option closure is stale.
    let replacement=json!({"options":[{"key":"b","label":"Renamed","enabled":true},a.clone(),off.clone()],"selected":"a"});
    assert_eq!(patch("Combo",replacement.clone()),OK);
    let after=gui.snapshot(None).unwrap().unwrap();
    let node=after.tree.children.iter().find(|n| n.name=="Combo").unwrap();
    assert_eq!(node.input_token,1);
    assert!(matches!(node.input.as_ref(),Some(crate::extended_inputs::Input::Combo{options,selected}) if options[0].key=="b" && options[0].label=="Renamed" && selected.as_deref()==Some("a")));
    assert_eq!(gui.input_change(initial,"Combo",0,json!({"selected":"b"})),Err(STALE));
    assert_eq!(patch("Combo",replacement),OK);
    assert!(gui.snapshot(Some(after.stamp)).unwrap().is_none());
    assert_eq!(gui.input_change(after.stamp,"Combo",1,json!({"selected":"b"})),Ok(()));
    assert_eq!(ctx.events.borrow().len(),1);
    let changed=gui.snapshot(None).unwrap().unwrap().stamp;
    assert_eq!(gui.input_change(after.stamp,"Combo",1,json!({"selected":"b"})),Ok(()));
    assert!(gui.snapshot(Some(changed)).unwrap().is_none());
    // Disabled keys remain selectable by explicit owner assignment only.
    assert_eq!(patch("Combo",json!({"options":[off.clone()],"selected":"off"})),OK);
    assert_eq!(patch("Combo",json!({"options":[],"selected":null})),OK);
    let last=gui.snapshot(None).unwrap().unwrap();
    let node=last.tree.children.iter().find(|n| n.name=="Combo").unwrap();
    assert!(matches!(node.input.as_ref(),Some(crate::extended_inputs::Input::Combo{options,selected}) if options.is_empty() && selected.is_none()));
    assert_eq!(ctx.events.borrow().len(),1);
}
