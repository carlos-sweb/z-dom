//! Layer 4 — WHATWG `EventTarget` (Capture -> At-Target -> Bubble, stopPropagation, preventDefault).

const std = @import("std");
const zdom = @import("zdom");

const LogCtx = struct {
    buf: [16]u8 = undefined,
    len: usize = 0,
    stop_on: u8 = 0,
    prevent_on: u8 = 0,

    fn push(self: *LogCtx, tag: u8) void {
        if (self.len < self.buf.len) {
            self.buf[self.len] = tag;
            self.len += 1;
        }
    }

    fn slice(self: *const LogCtx) []const u8 {
        return self.buf[0..self.len];
    }
};

fn makeCb(comptime tag: u8) zdom.EventCallback {
    return struct {
        fn cb(ev: *zdom.Event, raw_ctx: ?*anyopaque) callconv(.c) void {
            const ctx: *LogCtx = @ptrCast(@alignCast(raw_ctx.?));
            ctx.push(tag);
            if (ctx.stop_on == tag) ev.stopPropagation();
            if (ctx.prevent_on == tag) ev.preventDefault();
        }
    }.cb;
}

test "EventTarget capture -> target -> bubble order, stopPropagation and preventDefault" {
    const gpa = std.testing.allocator;

    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><html><body><div id=\"p\"><button id=\"b\">Click</button></div></body></html>");
    defer doc.deinit();

    const body = doc.body().?;
    const parent = doc.getElementById("p").?;
    const btn = doc.getElementById("b").?;

    var log = LogCtx{};

    try doc.addEventListener(body, "click", makeCb('1'), &log, true); // body capture
    try doc.addEventListener(parent, "click", makeCb('2'), &log, true); // parent capture
    try doc.addEventListener(btn, "click", makeCb('3'), &log, false); // target
    try doc.addEventListener(parent, "click", makeCb('4'), &log, false); // parent bubble
    try doc.addEventListener(body, "click", makeCb('5'), &log, false); // body bubble

    // Full propagation: 1 -> 2 -> 3 -> 4 -> 5
    var ev1 = zdom.Event{ .type_ptr = "click", .type_len = 5, .bubbles = true, .cancelable = true };
    const not_canceled1 = try doc.dispatchEvent(btn, &ev1);
    try std.testing.expect(not_canceled1);
    try std.testing.expectEqualStrings("12345", log.slice());

    // stopPropagation on target ('3') stops bubble ('4', '5')
    log = .{ .stop_on = '3', .prevent_on = '3' };
    var ev2 = zdom.Event{ .type_ptr = "click", .type_len = 5, .bubbles = true, .cancelable = true };
    const not_canceled2 = try doc.dispatchEvent(btn, &ev2);
    try std.testing.expect(!not_canceled2);
    try std.testing.expectEqualStrings("123", log.slice());

    // Non-bubbling event runs capture + target only ('1', '2', '3')
    log = .{};
    var ev3 = zdom.Event{ .type_ptr = "click", .type_len = 5, .bubbles = false, .cancelable = true };
    _ = try doc.dispatchEvent(btn, &ev3);
    try std.testing.expectEqualStrings("123", log.slice());
}
