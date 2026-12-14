//! WPT `dom/nodes/` conformance tests — Phase 1 of `z-dom v1.0.0`.
//! Covers DocumentFragment atomic insertion, cycle & hierarchy invariants,
//! replaceChild, insertAdjacentHTML (4 positions), normalize, contains,
//! isConnected, compareDocumentPosition, getElementsByTagName/ClassName,
//! createComment, and createElementNS.

const std = @import("std");
const zdom = @import("zdom");

test "WPT dom/nodes: DocumentFragment atomic insertion empties fragment" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='box'><span id='end'>E</span></div>");
    defer doc.deinit();

    const box = doc.getElementById("box").?;
    const end = doc.getElementById("end").?;

    const frag = try doc.createDocumentFragment();
    try std.testing.expect(doc.isDocumentFragment(frag));
    try std.testing.expect(!doc.isConnected(frag));

    const a = try doc.createElement("b");
    try doc.setTextContent(a, "A");
    const b = try doc.createElement("i");
    try doc.setTextContent(b, "B");
    try doc.appendChildChecked(frag, a);
    try doc.appendChildChecked(frag, b);

    // Insert fragment before #end
    try doc.insertBeforeChecked(box, frag, end);

    // Fragment must now be empty
    try std.testing.expect(zdom.ffi.zhtml_node_first_child(frag) == null);
    try std.testing.expect(doc.isConnected(a));
    try std.testing.expect(doc.isConnected(b));

    const inner = try zdom.Document.innerHtml(alloc, box);
    defer alloc.free(inner);
    try std.testing.expectEqualStrings("<b>A</b><i>B</i><span id=\"end\">E</span>", inner);
}

test "WPT dom/nodes: HierarchyRequestError & NotFoundError invariants" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='a'><div id='b'><div id='c'></div></div></div><div id='d'></div>");
    defer doc.deinit();

    const a = doc.getElementById("a").?;
    const b = doc.getElementById("b").?;
    const c = doc.getElementById("c").?;
    const d = doc.getElementById("d").?;

    // Self-insertion & ancestor cycle must fail with HierarchyRequestError
    try std.testing.expectError(error.HierarchyRequestError, doc.appendChildChecked(a, a));
    try std.testing.expectError(error.HierarchyRequestError, doc.appendChildChecked(c, a));
    try std.testing.expectError(error.HierarchyRequestError, doc.insertBeforeChecked(c, a, null));

    // ref not child of parent -> NotFoundError
    try std.testing.expectError(error.NotFoundError, doc.insertBeforeChecked(a, d, c));
    try std.testing.expectError(error.NotFoundError, doc.removeChildChecked(a, c));
    try std.testing.expectError(error.NotFoundError, doc.replaceChild(a, d, c));

    // Valid replaceChild
    const repl = try doc.createElement("section");
    const removed = try doc.replaceChild(a, repl, b);
    try std.testing.expectEqual(b, removed);
    try std.testing.expect(!doc.isConnected(b));
    try std.testing.expect(doc.isConnected(repl));
}

test "WPT dom/nodes: insertAdjacentHTML all 4 positions" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='wrap'><p id='mid'>M</p></div>");
    defer doc.deinit();

    const wrap = doc.getElementById("wrap").?;
    const mid = doc.getElementById("mid").?;

    try doc.insertAdjacentHTML(mid, .beforebegin, "<span>BB</span>");
    try doc.insertAdjacentHTML(mid, .afterbegin, "<b>AB</b>");
    try doc.insertAdjacentHTML(mid, .beforeend, "<i>BE</i>");
    try doc.insertAdjacentHTML(mid, .afterend, "<em>AE</em>");

    const html = try zdom.Document.innerHtml(alloc, wrap);
    defer alloc.free(html);
    try std.testing.expectEqualStrings("<span>BB</span><p id=\"mid\"><b>AB</b>M<i>BE</i></p><em>AE</em>", html);
}

test "WPT dom/nodes: normalize merges adjacent text nodes and drops empty ones" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='t'></div>");
    defer doc.deinit();

    const t = doc.getElementById("t").?;
    try doc.appendChildChecked(t, try doc.createTextNode("Hello"));
    try doc.appendChildChecked(t, try doc.createTextNode(""));
    try doc.appendChildChecked(t, try doc.createTextNode(" "));
    try doc.appendChildChecked(t, try doc.createTextNode("World"));

    try doc.normalize(t);

    const first = zdom.ffi.zhtml_node_first_child(t).?;
    try std.testing.expect(zdom.ffi.zhtml_node_next_sibling(first) == null);
    try std.testing.expectEqualStrings("Hello World", zdom.ffi.zhtml_node_data(first).toSlice());
}

test "WPT dom/nodes: contains, isConnected, compareDocumentPosition, getElementsBy*" {
    const alloc = std.testing.allocator;
    var doc = try zdom.Document.parse(alloc, "<div id='r'><p class='a b' id='p1'></p><p class='a' id='p2'></p></div>");
    defer doc.deinit();

    const r = doc.getElementById("r").?;
    const p1 = doc.getElementById("p1").?;
    const p2 = doc.getElementById("p2").?;
    const detached = try doc.createElementNS("svg", .svg);
    const comment = try doc.createComment("note");
    try doc.appendChildChecked(r, comment);

    try std.testing.expect(zdom.Document.contains(r, p1));
    try std.testing.expect(zdom.Document.contains(p1, p1));
    try std.testing.expect(!zdom.Document.contains(p1, r));
    try std.testing.expect(doc.isConnected(p1));
    try std.testing.expect(!doc.isConnected(detached));

    // compareDocumentPosition
    try std.testing.expectEqual(@as(u16, 0), doc.compareDocumentPosition(p1, p1));
    try std.testing.expectEqual(
        zdom.DocumentPosition.CONTAINED_BY | zdom.DocumentPosition.FOLLOWING,
        doc.compareDocumentPosition(r, p1),
    );
    try std.testing.expectEqual(
        zdom.DocumentPosition.CONTAINS | zdom.DocumentPosition.PRECEDING,
        doc.compareDocumentPosition(p1, r),
    );
    try std.testing.expectEqual(zdom.DocumentPosition.FOLLOWING, doc.compareDocumentPosition(p1, p2));
    try std.testing.expectEqual(zdom.DocumentPosition.PRECEDING, doc.compareDocumentPosition(p2, p1));
    try std.testing.expect((doc.compareDocumentPosition(p1, detached) & zdom.DocumentPosition.DISCONNECTED) != 0);

    // getElementsByTagName & getElementsByClassName
    const ps = try zdom.Document.getElementsByTagName(r, alloc, "P");
    defer alloc.free(ps);
    try std.testing.expectEqual(@as(usize, 2), ps.len);

    const ab = try zdom.Document.getElementsByClassName(r, alloc, "b a");
    defer alloc.free(ab);
    try std.testing.expectEqual(@as(usize, 1), ab.len);
    try std.testing.expectEqual(p1, ab[0]);
}
