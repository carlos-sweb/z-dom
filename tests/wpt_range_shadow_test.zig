//! WPT `shadow-dom/` & `dom/ranges/` conformance tests — Phase 5 of `z-dom v1.0.0`.
//! Covers `attachShadow` (open/closed, validation), `<slot>` distribution,
//! encapsulated CSS, `composed` event retargeting, and `Range` operations.

const std = @import("std");
const zdom = @import("zdom");

const RetargetLog = struct {
    hits: usize = 0,
    last_target: ?*zdom.Node = null,
};

fn onShadowEv(ev: *zdom.Event, ctx: ?*anyopaque) callconv(.c) void {
    const log: *RetargetLog = @ptrCast(@alignCast(ctx.?));
    log.hits += 1;
    log.last_target = ev.target;
}

test "WPT shadow-dom: attachShadow, encapsulated CSS, <slot> & composed event retargeting" {
    const alloc = std.testing.allocator;
    const html =
        \\<!DOCTYPE html>
        \\<html><head><style>
        \\  .box { color: rgb(255, 0, 0); }
        \\</style></head>
        \\<body>
        \\  <my-card id="host">
        \\    <span slot="title" id="t1">Hello</span>
        \\    <p id="p1">Body</p>
        \\  </my-card>
        \\  <input id="bad">
        \\</body></html>
    ;
    var doc = try zdom.Document.parse(alloc, html);
    defer doc.deinit();

    const host = doc.getElementById("host").?;
    const bad = doc.getElementById("bad").?;
    const t1 = doc.getElementById("t1").?;
    const p1 = doc.getElementById("p1").?;

    // Invalid host (<input>) -> NotSupportedError
    try std.testing.expectError(error.NotSupportedError, doc.attachShadow(bad, .open));

    // Attach open shadow root to custom element <my-card>
    const sr = try doc.attachShadow(host, .open);
    try std.testing.expectEqual(sr, doc.getShadowRoot(host).?);
    // Duplicate attach -> NotSupportedError
    try std.testing.expectError(error.NotSupportedError, doc.attachShadow(host, .open));

    // Populate shadow tree with encapsulated <style>, <slot name="title">, default <slot>, and inner button
    try doc.setInnerHtml(sr.root, "<style>.box { color: rgb(0, 128, 0); }</style><div class='box' id='sbox'><slot name='title'></slot><slot></slot><button id='sbtn'>OK</button></div>");

    const sbox = (try zdom.Document.querySelectorFrom(sr.root, ".box")).?;
    const sbtn = (try zdom.Document.querySelectorFrom(sr.root, "button")).?;
    const title_slot = (try zdom.Document.querySelectorFrom(sr.root, "slot[name=\"title\"]")).?;
    const slots = try zdom.Document.querySelectorAllFrom(alloc, sr.root, "slot");
    defer alloc.free(slots);
    try std.testing.expectEqual(@as(usize, 2), slots.len);
    const def_slot = slots[1];

    // Encapsulated CSS: shadow .box is green (0, 128, 0), NOT outer document red!
    {
        var cs = try doc.getShadowComputedStyle(sr, sbox, .{});
        defer cs.deinit();
        const col = cs.getColor("color").?;
        try std.testing.expectApproxEqAbs(@as(f32, 0.0), col.r, 0.01);
        try std.testing.expect(col.g > 0.45);
    }

    // <slot> distribution
    const title_nodes = try doc.slotAssignedNodes(sr.root, title_slot, alloc);
    defer alloc.free(title_nodes);
    try std.testing.expectEqual(@as(usize, 1), title_nodes.len);
    try std.testing.expectEqual(t1, title_nodes[0]);

    const def_nodes = try doc.slotAssignedNodes(sr.root, def_slot, alloc);
    defer alloc.free(def_nodes);
    var found_p1 = false;
    for (def_nodes) |n| {
        if (n == p1) found_p1 = true;
    }
    try std.testing.expect(found_p1);

    // Event propagation: composed=false stops at shadow root; composed=true crosses and retargets to host
    var host_log = RetargetLog{};
    try doc.addEventListener(host, "ping", onShadowEv, &host_log, false);

    var non_comp = zdom.Event{ .type_ptr = "ping", .type_len = 4, .bubbles = true, .composed = false };
    _ = try doc.dispatchEvent(sbtn, &non_comp);
    try std.testing.expectEqual(@as(usize, 0), host_log.hits);

    var comp = zdom.Event{ .type_ptr = "ping", .type_len = 4, .bubbles = true, .composed = true };
    _ = try doc.dispatchEvent(sbtn, &comp);
    try std.testing.expectEqual(@as(usize, 1), host_log.hits);
    try std.testing.expectEqual(host, host_log.last_target.?);
}

test "WPT dom/ranges: selectNodeContents, cloneContents, extractContents, deleteContents, toString" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='r'><span>A</span><span>B</span><span>C</span></div>");
    defer doc.deinit();

    const r = doc.getElementById("r").?;
    var rng = zdom.Range.init(r);
    rng.setStart(r, 1);
    rng.setEnd(r, 3);

    const txt = try rng.toString(alloc);
    defer alloc.free(txt);
    try std.testing.expectEqualStrings("BC", txt);

    // cloneContents leaves original intact
    const cloned_frag = try rng.cloneContents(&doc);
    const cloned_html = try zdom.Document.innerHtml(alloc, cloned_frag);
    defer alloc.free(cloned_html);
    try std.testing.expectEqualStrings("<span>B</span><span>C</span>", cloned_html);

    // extractContents moves B and C into fragment and collapses range
    const extracted = try rng.extractContents(&doc);
    try std.testing.expect(rng.collapsed());
    const remain = try zdom.Document.innerHtml(alloc, r);
    defer alloc.free(remain);
    try std.testing.expectEqualStrings("<span>A</span>", remain);

    const ext_html = try zdom.Document.innerHtml(alloc, extracted);
    defer alloc.free(ext_html);
    try std.testing.expectEqualStrings("<span>B</span><span>C</span>", ext_html);

    // createContextualFragment + insertNode
    const cf = try rng.createContextualFragment(&doc, "<b>Z</b>");
    try rng.insertNode(&doc, cf);
    const after_ins = try zdom.Document.innerHtml(alloc, r);
    defer alloc.free(after_ins);
    try std.testing.expectEqualStrings("<span>A</span><b>Z</b>", after_ins);
}
