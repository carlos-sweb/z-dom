//! WPT `dom/events/` conformance tests — Phase 2 of `z-dom v1.0.0`.
//! Covers `once`, `passive`, `AbortSignal`, `window` as `EventTarget`,
//! `composedPath`, and Document lifecycle (`readyState` -> `DOMContentLoaded` -> `load`).

const std = @import("std");
const zdom = @import("zdom");

const Counter = struct {
    hits: usize = 0,
    prevented_ok: bool = false,
};

fn cbCount(_: *zdom.Event, ctx: ?*anyopaque) callconv(.c) void {
    const c: *Counter = @ptrCast(@alignCast(ctx.?));
    c.hits += 1;
}

fn cbPrevent(ev: *zdom.Event, ctx: ?*anyopaque) callconv(.c) void {
    const c: *Counter = @ptrCast(@alignCast(ctx.?));
    c.hits += 1;
    ev.preventDefault();
    c.prevented_ok = ev.default_prevented;
}

test "WPT dom/events: once listener fires exactly once" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<button id='btn'>Go</button>");
    defer doc.deinit();

    const btn = doc.getElementById("btn").?;
    var c = Counter{};
    try doc.addEventListenerEx(btn, "click", cbCount, &c, .{ .once = true });

    var ev1 = zdom.Event{ .type_ptr = "click", .type_len = 5 };
    _ = try doc.dispatchEvent(btn, &ev1);
    var ev2 = zdom.Event{ .type_ptr = "click", .type_len = 5 };
    _ = try doc.dispatchEvent(btn, &ev2);

    try std.testing.expectEqual(@as(usize, 1), c.hits);
}

test "WPT dom/events: passive listener ignores preventDefault()" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='d'></div>");
    defer doc.deinit();

    const d = doc.getElementById("d").?;
    var c = Counter{};
    try doc.addEventListenerEx(d, "wheel", cbPrevent, &c, .{ .passive = true });

    var ev = zdom.Event{ .type_ptr = "wheel", .type_len = 5, .cancelable = true };
    const not_canceled = try doc.dispatchEvent(d, &ev);
    try std.testing.expectEqual(@as(usize, 1), c.hits);
    try std.testing.expect(!c.prevented_ok);
    try std.testing.expect(not_canceled);
}

test "WPT dom/events: AbortSignal detaches listener and blocks pre-aborted registration" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='d'></div>");
    defer doc.deinit();

    const d = doc.getElementById("d").?;
    var sig = zdom.AbortSignal{};
    var c = Counter{};
    try doc.addEventListenerEx(d, "ping", cbCount, &c, .{ .signal = &sig });

    var ev1 = zdom.Event{ .type_ptr = "ping", .type_len = 4 };
    _ = try doc.dispatchEvent(d, &ev1);
    try std.testing.expectEqual(@as(usize, 1), c.hits);

    sig.abort();
    var ev2 = zdom.Event{ .type_ptr = "ping", .type_len = 4 };
    _ = try doc.dispatchEvent(d, &ev2);
    try std.testing.expectEqual(@as(usize, 1), c.hits);

    // Pre-aborted signal must not register
    var c2 = Counter{};
    try doc.addEventListenerEx(d, "ping", cbCount, &c2, .{ .signal = &sig });
    var ev3 = zdom.Event{ .type_ptr = "ping", .type_len = 4 };
    _ = try doc.dispatchEvent(d, &ev3);
    try std.testing.expectEqual(@as(usize, 0), c2.hits);
}

test "WPT dom/events: window EventTarget, composedPath & readyState lifecycle" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='d'></div>");
    defer doc.deinit();

    const d = doc.getElementById("d").?;
    const win = doc.windowTarget();

    // composedPath includes [d, body, html, doc.root, window]
    const path = try doc.composedPath(alloc, d);
    defer alloc.free(path);
    try std.testing.expect(path.len >= 4);
    try std.testing.expectEqual(d, path[0]);
    try std.testing.expectEqual(win, path[path.len - 1]);

    // Bubble from #d all the way to window
    var win_clicks = Counter{};
    try doc.addEventListener(win, "click", cbCount, &win_clicks, false);
    var click_ev = zdom.Event{ .type_ptr = "click", .type_len = 5, .bubbles = true };
    _ = try doc.dispatchEvent(d, &click_ev);
    try std.testing.expectEqual(@as(usize, 1), win_clicks.hits);

    // Lifecycle: loading -> interactive (DOMContentLoaded) -> complete (window load)
    var rsc = Counter{};
    var dcl = Counter{};
    var ld = Counter{};
    try doc.addEventListener(doc.root(), "readystatechange", cbCount, &rsc, false);
    try doc.addEventListener(win, "DOMContentLoaded", cbCount, &dcl, false);
    try doc.addEventListener(win, "load", cbCount, &ld, false);

    try doc.setReadyState(.loading);
    try std.testing.expectEqual(zdom.ReadyState.loading, doc.getReadyState());
    try std.testing.expectEqual(@as(usize, 1), rsc.hits);
    try std.testing.expectEqual(@as(usize, 0), dcl.hits);
    try std.testing.expectEqual(@as(usize, 0), ld.hits);

    try doc.setReadyState(.interactive);
    try std.testing.expectEqual(@as(usize, 2), rsc.hits);
    try std.testing.expectEqual(@as(usize, 1), dcl.hits);
    try std.testing.expectEqual(@as(usize, 0), ld.hits);

    try doc.setReadyState(.complete);
    try std.testing.expectEqual(@as(usize, 3), rsc.hits);
    try std.testing.expectEqual(@as(usize, 1), dcl.hits);
    try std.testing.expectEqual(@as(usize, 1), ld.hits);
}
