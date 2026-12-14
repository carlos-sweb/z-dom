//! WPT `dom/observers/` conformance tests — Phase 3 of `z-dom v1.0.0`.
//! Covers `MutationObserver` (`childList`, `attributes`, `characterData`,
//! `subtree`, `attributeOldValue`, `attributeFilter`, `takeRecords`,
//! `disconnect`, and `flush` callback delivery) with 0 leaks.

const std = @import("std");
const zdom = @import("zdom");

test "WPT dom/observers: childList + subtree + DocumentFragment" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='root'><div id='inner'></div></div>");
    defer doc.deinit();

    const root = doc.getElementById("root").?;
    const inner = doc.getElementById("inner").?;

    const obs = try doc.observers.createObserver(null, null);
    try doc.observers.observe(obs, root, .{ .child_list = true, .subtree = true });

    const p = try doc.createElement("p");
    try doc.appendChildChecked(inner, p);

    const frag = try doc.createDocumentFragment();
    try doc.appendChildChecked(frag, try doc.createElement("span"));
    try doc.appendChildChecked(frag, try doc.createElement("em"));
    try doc.appendChildChecked(inner, frag);

    try doc.removeChildChecked(inner, p);

    const recs = try doc.observers.takeRecords(obs, alloc);
    defer zdom.observer.MutationRegistry.freeRecords(alloc, recs);

    try std.testing.expectEqual(@as(usize, 3), recs.len);
    try std.testing.expectEqual(zdom.MutationKind.child_list, recs[0].kind);
    try std.testing.expectEqual(inner, recs[0].target);
    try std.testing.expectEqual(@as(usize, 1), recs[0].added_nodes.len);
    try std.testing.expectEqual(@as(usize, 2), recs[1].added_nodes.len);
    try std.testing.expectEqual(@as(usize, 1), recs[2].removed_nodes.len);
    try std.testing.expectEqual(p, recs[2].removed_nodes[0]);
}

test "WPT dom/observers: attributes + attributeFilter + attributeOldValue" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='a' data-x='1' title='hi'></div>");
    defer doc.deinit();

    const a = doc.getElementById("a").?;
    const obs = try doc.observers.createObserver(null, null);
    try doc.observers.observe(obs, a, .{
        .attributes = true,
        .attribute_old_value = true,
        .attribute_filter = &.{"data-x"},
    });

    // Ignored by filter
    try doc.setAttribute(a, "title", "bye");
    // Captured by filter with old value
    try doc.setAttribute(a, "data-x", "2");

    const recs = try doc.observers.takeRecords(obs, alloc);
    defer zdom.observer.MutationRegistry.freeRecords(alloc, recs);

    try std.testing.expectEqual(@as(usize, 1), recs.len);
    try std.testing.expectEqual(zdom.MutationKind.attributes, recs[0].kind);
    try std.testing.expectEqualStrings("data-x", recs[0].attribute_name.?);
    try std.testing.expectEqualStrings("1", recs[0].old_value.?);
}

const FlushState = struct {
    calls: usize = 0,
    total_records: usize = 0,
};

fn onMutate(_: u32, count: usize, ctx: ?*anyopaque) callconv(.c) void {
    const st: *FlushState = @ptrCast(@alignCast(ctx.?));
    st.calls += 1;
    st.total_records += count;
}

test "WPT dom/observers: characterData, flush callback & disconnect" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<p id='p'>old</p>");
    defer doc.deinit();

    const p = doc.getElementById("p").?;
    var st = FlushState{};
    const obs = try doc.observers.createObserver(onMutate, &st);
    try doc.observers.observe(obs, p, .{ .character_data = true, .character_data_old_value = true });

    try doc.setTextContent(p, "new");
    try std.testing.expectEqual(@as(usize, 1), doc.observers.pendingCount(obs));

    doc.observers.flush();
    try std.testing.expectEqual(@as(usize, 1), st.calls);
    try std.testing.expectEqual(@as(usize, 1), st.total_records);
    try std.testing.expectEqual(@as(usize, 0), doc.observers.pendingCount(obs));

    // After disconnect, mutations are no longer recorded
    doc.observers.disconnect(obs);
    try std.testing.expect(!doc.observers.hasActive());
    try doc.setTextContent(p, "after");
    try std.testing.expectEqual(@as(usize, 0), doc.observers.pendingCount(obs));
}
