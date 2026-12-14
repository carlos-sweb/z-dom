//! WPT `css/cssom/` & interactive pseudo-class state tests — Phase 4 of `z-dom v1.0.0`.
//! Covers NodeStateFlags (:hover, :focus, :focus-within, :checked, :disabled, :link)
//! wired into `zcss_dom_vtable`, writable `CSSStyleDeclaration` (`el.style`), and forms.

const std = @import("std");
const zdom = @import("zdom");

test "WPT cssom/state: :hover, :focus, :focus-within, :checked affect querySelector & getComputedStyle" {
    const alloc = std.testing.allocator;
    const html =
        \\<!DOCTYPE html>
        \\<html><head><style>
        \\  #btn { color: rgb(0, 0, 0); }
        \\  #btn:hover { color: rgb(255, 0, 0); }
        \\  #wrap:focus-within { width: 320px; }
        \\  #chk:checked { height: 24px; }
        \\</style></head>
        \\<body>
        \\  <form id="wrap">
        \\    <button id="btn">Click</button>
        \\    <input id="chk" type="checkbox">
        \\    <input id="txt" type="text" value="default-val">
        \\    <a id="lnk" href="https://example.com">Link</a>
        \\  </form>
        \\</body></html>
    ;
    var doc = try zdom.Document.parse(alloc, html);
    defer doc.deinit();

    const wrap = doc.getElementById("wrap").?;
    const btn = doc.getElementById("btn").?;
    const chk = doc.getElementById("chk").?;
    const lnk = doc.getElementById("lnk").?;

    // Before :hover -> black
    {
        var cs = try doc.getComputedStyle(btn, .{});
        defer cs.deinit();
        const c = cs.getColor("color").?;
        try std.testing.expectApproxEqAbs(@as(f32, 0.0), c.r, 0.01);
    }

    // Enable :hover -> red & matches(":hover")
    try doc.setState(btn, zdom.StateFlag.HOVER, true);
    try std.testing.expectEqual(btn, (try doc.querySelector("button:hover")).?);
    {
        var cs = try doc.getComputedStyle(btn, .{});
        defer cs.deinit();
        const c = cs.getColor("color").?;
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), c.r, 0.01);
    }

    // setFocus updates :focus + ancestor :focus-within
    try doc.setFocus(btn);
    try std.testing.expectEqual(btn, doc.activeElement().?);
    try std.testing.expectEqual(btn, (try doc.querySelector(":focus")).?);
    try std.testing.expectEqual(wrap, (try doc.querySelector("#wrap:focus-within")).?);
    {
        var cs = try doc.getComputedStyle(wrap, .{});
        defer cs.deinit();
        try std.testing.expectApproxEqAbs(@as(f64, 320.0), cs.getLengthPx("width").?, 0.1);
    }

    // :checked & :link
    try doc.setState(chk, zdom.StateFlag.CHECKED, true);
    try std.testing.expectEqual(chk, (try doc.querySelector("input:checked")).?);
    try std.testing.expectEqual(lnk, (try doc.querySelector("a:link")).?);
}

test "WPT cssom: writable CSSStyleDeclaration (setProperty / removeProperty / !important)" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<style>#box { color: rgb(0, 0, 255); }</style><div id='box'></div>");
    defer doc.deinit();

    const box = doc.getElementById("box").?;
    const obs = try doc.observers.createObserver(null, null);
    try doc.observers.observe(obs, box, .{ .attributes = true, .attribute_filter = &.{"style"} });

    try doc.styleSetProperty(box, "color", "rgb(0, 255, 0)", true);
    try doc.styleSetProperty(box, "width", "200px", false);

    const prio = try zdom.Document.styleGetPropertyPriority(alloc, box, "color");
    try std.testing.expectEqualStrings("important", prio);

    const w_val = try zdom.Document.styleGetPropertyValue(alloc, box, "width");
    defer alloc.free(w_val);
    try std.testing.expectEqualStrings("200px", w_val);

    // Reflected in getComputedStyle
    {
        var cs = try doc.getComputedStyle(box, .{});
        defer cs.deinit();
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), cs.getColor("color").?.g, 0.01);
        try std.testing.expectApproxEqAbs(@as(f64, 200.0), cs.getLengthPx("width").?, 0.1);
    }

    // MutationObserver saw style changes
    try std.testing.expectEqual(@as(usize, 2), doc.observers.pendingCount(obs));

    // removeProperty falls back to stylesheet blue
    try std.testing.expect(try doc.styleRemoveProperty(box, "color"));
    {
        var cs = try doc.getComputedStyle(box, .{});
        defer cs.deinit();
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), cs.getColor("color").?.b, 0.01);
    }
}

test "WPT html/forms: dirty value override and form.reset()" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<form id='f'><input id='i' value='init'><input id='c' type='checkbox'></form>");
    defer doc.deinit();

    const f = doc.getElementById("f").?;
    const i = doc.getElementById("i").?;
    const c = doc.getElementById("c").?;

    try std.testing.expectEqualStrings("init", doc.getFormValue(i));
    try doc.setFormValue(i, "edited");
    try doc.setState(c, zdom.StateFlag.CHECKED, true);
    try std.testing.expectEqualStrings("edited", doc.getFormValue(i));
    try std.testing.expect(doc.states.isChecked(c));

    doc.resetForm(f);
    try std.testing.expectEqualStrings("init", doc.getFormValue(i));
    try std.testing.expect(!doc.states.isChecked(c));
}
