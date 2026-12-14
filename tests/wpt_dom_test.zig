//! Gate 2 — WPT `dom/nodes/`, `dom/events/`, and `css/cssom/` Conformance Suite for `z-dom`.

const std = @import("std");
const zdom = @import("zdom");

// ============================================================================
// WPT dom/nodes/
// ============================================================================

test "WPT dom/nodes: appendChild moves existing node without duplicating" {
    const gpa = std.testing.allocator;
    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><div id=\"a\"><span id=\"x\">X</span></div><div id=\"b\"></div>");
    defer doc.deinit();

    const a = doc.getElementById("a").?;
    const b = doc.getElementById("b").?;
    const x = doc.getElementById("x").?;

    doc.appendChild(b, x);

    const a_html = try zdom.Document.innerHtml(gpa, a);
    defer gpa.free(a_html);
    try std.testing.expectEqualStrings("", a_html);

    const b_html = try zdom.Document.innerHtml(gpa, b);
    defer gpa.free(b_html);
    try std.testing.expectEqualStrings("<span id=\"x\">X</span>", b_html);
}

test "WPT dom/nodes: insertBefore (first, middle, null=append, move existing)" {
    const gpa = std.testing.allocator;
    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><ul id=\"u\"><li id=\"b\">B</li><li id=\"d\">D</li></ul>");
    defer doc.deinit();

    const u = doc.getElementById("u").?;
    const b = doc.getElementById("b").?;
    const d = doc.getElementById("d").?;

    const a = try doc.createElement("li");
    try doc.setTextContent(a, "A");
    doc.insertBefore(u, a, b);

    const c = try doc.createElement("li");
    try doc.setTextContent(c, "C");
    doc.insertBefore(u, c, d);

    const e = try doc.createElement("li");
    try doc.setTextContent(e, "E");
    doc.insertBefore(u, e, null);

    // Move 'e' before 'a'
    doc.insertBefore(u, e, a);

    const txt = try zdom.Document.textContent(gpa, u);
    defer gpa.free(txt);
    try std.testing.expectEqualStrings("EABCD", txt);
}

test "WPT dom/nodes: removeChild updates sibling links cleanly" {
    const gpa = std.testing.allocator;
    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><div id=\"p\"><i id=\"1\">1</i><i id=\"2\">2</i><i id=\"3\">3</i></div>");
    defer doc.deinit();

    const p = doc.getElementById("p").?;
    const n2 = doc.getElementById("2").?;
    doc.removeChild(p, n2);

    const txt = try zdom.Document.textContent(gpa, p);
    defer gpa.free(txt);
    try std.testing.expectEqualStrings("13", txt);
}

test "WPT dom/nodes: cloneNode shallow vs deep independence" {
    const gpa = std.testing.allocator;
    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><div id=\"orig\" data-k=\"1\"><b>hi</b></div>");
    defer doc.deinit();

    const orig = doc.getElementById("orig").?;
    const shallow = try doc.cloneNode(orig, false);
    const deep = try doc.cloneNode(orig, true);

    try std.testing.expectEqualStrings("1", zdom.Document.getAttribute(shallow, "data-k"));
    const sh_in = try zdom.Document.innerHtml(gpa, shallow);
    defer gpa.free(sh_in);
    try std.testing.expectEqualStrings("", sh_in);

    const dp_in = try zdom.Document.innerHtml(gpa, deep);
    defer gpa.free(dp_in);
    try std.testing.expectEqualStrings("<b>hi</b>", dp_in);

    // Mutating clone must not mutate original
    try doc.setAttribute(deep, "data-k", "99");
    try std.testing.expectEqualStrings("1", zdom.Document.getAttribute(orig, "data-k"));
    try std.testing.expectEqualStrings("99", zdom.Document.getAttribute(deep, "data-k"));
}

test "WPT dom/nodes: Element.classList add/remove/toggle/contains edge cases" {
    const gpa = std.testing.allocator;
    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><div id=\"e\" class=\"  foo\tbar\nbaz  \"></div>");
    defer doc.deinit();

    const e = doc.getElementById("e").?;
    try std.testing.expect(zdom.Document.classListContains(e, "foo"));
    try std.testing.expect(zdom.Document.classListContains(e, "bar"));
    try std.testing.expect(zdom.Document.classListContains(e, "baz"));
    try std.testing.expect(!zdom.Document.classListContains(e, "ba"));

    try doc.classListRemove(e, "bar");
    try std.testing.expectEqualStrings("foo baz", zdom.Document.getAttribute(e, "class"));

    try std.testing.expect(!try doc.classListToggle(e, "foo"));
    try std.testing.expectEqualStrings("baz", zdom.Document.getAttribute(e, "class"));

    try std.testing.expect(try doc.classListToggle(e, "qux"));
    try std.testing.expectEqualStrings("baz qux", zdom.Document.getAttribute(e, "class"));
}

test "WPT dom/nodes: querySelector/All scoped subtree, attribute matchers, :not/:is/:has" {
    const gpa = std.testing.allocator;
    const html =
        "<!DOCTYPE html><main>" ++
        "<section id=\"s1\"><a href=\"https://a.example/x\" lang=\"en-US\">A</a><p class=\"lead\">P1</p></section>" ++
        "<section id=\"s2\"><a href=\"http://b.example/y.pdf\" data-tags=\"one two three\">B</a></section>" ++
        "</main>";
    var doc = try zdom.Document.parse(gpa, html);
    defer doc.deinit();

    const s1 = doc.getElementById("s1").?;
    const s2 = doc.getElementById("s2").?;

    // Scoped querySelector only searches descendants of s2
    const pdf = (try zdom.Document.querySelectorFrom(s2, "a[href$=\".pdf\"][data-tags~=\"two\"]")).?;
    const pdf_txt = try zdom.Document.textContent(gpa, pdf);
    defer gpa.free(pdf_txt);
    try std.testing.expectEqualStrings("B", pdf_txt);
    try std.testing.expect((try zdom.Document.querySelectorFrom(s1, "a[href$=\".pdf\"]")) == null);

    // |= lang matcher + :has()
    const has_p = (try doc.querySelector("section:has(> p.lead)")).?;
    try std.testing.expectEqual(s1, has_p);

    const en_link = (try doc.querySelector("a[lang|=\"en\"][href^=\"https://\"]")).?;
    try std.testing.expect(try zdom.Document.matches(en_link, ":is(a, area):not([href$=\".pdf\"])"));
}

test "WPT dom/nodes: innerHTML setter parses table fragments cleanly" {
    const gpa = std.testing.allocator;
    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><table><tbody id=\"tb\"></tbody></table>");
    defer doc.deinit();

    const tb = doc.getElementById("tb").?;
    try doc.setInnerHtml(tb, "<tr><td>1</td><td>2</td></tr><tr><td>3</td><td>4</td></tr>");

    const cells = try zdom.Document.querySelectorAllFrom(gpa, tb, "td");
    defer gpa.free(cells);
    try std.testing.expectEqual(@as(usize, 4), cells.len);
}

// ============================================================================
// WPT dom/events/
// ============================================================================

const EvTrace = struct {
    buf: [32]u8 = undefined,
    len: usize = 0,
    stop_imm_on: u8 = 0,
    prevent_on: u8 = 0,

    fn push(self: *EvTrace, c: u8) void {
        if (self.len < self.buf.len) {
            self.buf[self.len] = c;
            self.len += 1;
        }
    }
    fn slice(self: *const EvTrace) []const u8 {
        return self.buf[0..self.len];
    }
};

fn traceCb(comptime tag: u8) zdom.EventCallback {
    return struct {
        fn cb(ev: *zdom.Event, raw: ?*anyopaque) callconv(.c) void {
            const t: *EvTrace = @ptrCast(@alignCast(raw.?));
            t.push(tag);
            if (t.stop_imm_on == tag) ev.stopImmediatePropagation();
            if (t.prevent_on == tag) ev.preventDefault();
        }
    }.cb;
}

test "WPT dom/events: deduplication, stopImmediatePropagation, non-cancelable preventDefault" {
    const gpa = std.testing.allocator;
    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><div id=\"p\"><span id=\"c\"></span></div>");
    defer doc.deinit();

    const p = doc.getElementById("p").?;
    const c = doc.getElementById("c").?;

    var trace = EvTrace{};
    const cbA = traceCb('A');
    const cbB = traceCb('B');
    const cbP = traceCb('P');

    // Duplicate registration of (c, "x", cbA, false) must only invoke once
    try doc.addEventListener(c, "x", cbA, &trace, false);
    try doc.addEventListener(c, "x", cbA, &trace, false);
    try doc.addEventListener(c, "x", cbB, &trace, false);
    try doc.addEventListener(p, "x", cbP, &trace, false);

    // Normal: A, B, P
    var ev1 = zdom.Event{ .type_ptr = "x", .type_len = 1, .bubbles = true, .cancelable = false };
    trace.prevent_on = 'A';
    const res1 = try doc.dispatchEvent(c, &ev1);
    // cancelable=false -> preventDefault() MUST have no effect!
    try std.testing.expect(res1);
    try std.testing.expect(!ev1.default_prevented);
    try std.testing.expectEqualStrings("ABP", trace.slice());

    // stopImmediatePropagation on A prevents BOTH B (same target) AND P (parent)
    trace = .{ .stop_imm_on = 'A' };
    var ev2 = zdom.Event{ .type_ptr = "x", .type_len = 1, .bubbles = true, .cancelable = true };
    _ = try doc.dispatchEvent(c, &ev2);
    try std.testing.expectEqualStrings("A", trace.slice());

    // removeEventListener removes cbA cleanly
    try std.testing.expect(doc.removeEventListener(c, "x", cbA, false));
    trace = .{};
    var ev3 = zdom.Event{ .type_ptr = "x", .type_len = 1, .bubbles = true, .cancelable = true };
    _ = try doc.dispatchEvent(c, &ev3);
    try std.testing.expectEqualStrings("BP", trace.slice());
}

// ============================================================================
// WPT css/cssom/
// ============================================================================

test "WPT css/cssom: @layer priority, !important, inheritance and non-inherited properties" {
    const gpa = std.testing.allocator;
    const html =
        "<!DOCTYPE html><html><head><style>" ++
        "@layer base, theme;" ++
        "@layer theme { #box { width: 200px; } }" ++
        "@layer base { #box { width: 100px !important; } }" ++
        "#parent { color: #008000; width: 500px; }" ++
        "</style></head><body>" ++
        "<div id=\"parent\"><div id=\"box\">Hi</div></div>" ++
        "</body></html>";

    var doc = try zdom.Document.parse(gpa, html);
    defer doc.deinit();

    const box = doc.getElementById("box").?;
    var cs = try doc.getComputedStyle(box, .{});
    defer cs.deinit();

    // Cascade 5: !important in earlier layer (base) beats normal in later layer (theme)!
    try std.testing.expectApproxEqAbs(@as(f64, 100.0), cs.getLengthPx("width").?, 0.01);

    // color is inherited from #parent (#008000 -> g ~ 128/255)
    const col = cs.getColor("color").?;
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), col.r, 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 128.0 / 255.0), col.g, 0.02);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), col.b, 0.01);
}
