//! Layer 1 — Document parsing, DOM mutation, classList, innerHTML and serialization.

const std = @import("std");
const zdom = @import("zdom");

test "Document parse, createElement, appendChild, setAttribute, classList, setInnerHtml" {
    const gpa = std.testing.allocator;

    var doc = try zdom.Document.parse(gpa, "<!DOCTYPE html><html><body><div id=\"app\" class=\"box\"></div></body></html>");
    defer doc.deinit();

    const app = doc.getElementById("app").?;
    try std.testing.expect(zdom.Document.classListContains(app, "box"));

    try doc.classListAdd(app, "active");
    try doc.classListAdd(app, "active"); // idempotent
    try std.testing.expect(zdom.Document.classListContains(app, "active"));
    try std.testing.expectEqualStrings("box active", zdom.Document.getAttribute(app, "class"));

    try doc.classListRemove(app, "box");
    try std.testing.expect(!zdom.Document.classListContains(app, "box"));
    try std.testing.expectEqualStrings("active", zdom.Document.getAttribute(app, "class"));

    const toggled = try doc.classListToggle(app, "ready");
    try std.testing.expect(toggled);
    try std.testing.expect(zdom.Document.classListContains(app, "ready"));

    // Append new element + text
    const p = try doc.createElement("p");
    try doc.setAttribute(p, "data-k", "v");
    const txt = try doc.createTextNode("Hola z-dom");
    doc.appendChild(p, txt);
    doc.appendChild(app, p);

    const inner = try zdom.Document.innerHtml(gpa, app);
    defer gpa.free(inner);
    try std.testing.expectEqualStrings("<p data-k=\"v\">Hola z-dom</p>", inner);

    // Replace via setInnerHtml (HTML5 fragment parsing)
    try doc.setInnerHtml(app, "<span class=\"a\">One</span><span class=\"b\">Two</span>");
    const inner2 = try zdom.Document.innerHtml(gpa, app);
    defer gpa.free(inner2);
    try std.testing.expectEqualStrings("<span class=\"a\">One</span><span class=\"b\">Two</span>", inner2);

    // Clone node deep
    const cloned = try doc.cloneNode(app, true);
    const cloned_txt = try zdom.Document.textContent(gpa, cloned);
    defer gpa.free(cloned_txt);
    try std.testing.expectEqualStrings("OneTwo", cloned_txt);
}
