//! Layer 2 — Selectors API (`querySelector`, `querySelectorAll`, `matches`, `closest`).

const std = @import("std");
const zdom = @import("zdom");

test "querySelector, querySelectorAll, matches and closest over HTML5 DOM" {
    const gpa = std.testing.allocator;

    const html =
        "<!DOCTYPE html><html><body>" ++
        "<section id=\"main\" class=\"wrap\">" ++
        "  <ul class=\"list\">" ++
        "    <li class=\"item\" data-idx=\"1\"><a id=\"a1\" href=\"#1\">One</a></li>" ++
        "    <li class=\"item active\" data-idx=\"2\"><a id=\"a2\" href=\"#2\">Two</a></li>" ++
        "    <li class=\"item\" data-idx=\"3\"><a id=\"a3\" href=\"#3\">Three</a></li>" ++
        "  </ul>" ++
        "</section>" ++
        "</body></html>";

    var doc = try zdom.Document.parse(gpa, html);
    defer doc.deinit();

    const active = (try doc.querySelector("section.wrap > ul.list > li.item.active")).?;
    try std.testing.expectEqualStrings("2", zdom.Document.getAttribute(active, "data-idx"));

    const all_items = try doc.querySelectorAll(gpa, "li.item");
    defer gpa.free(all_items);
    try std.testing.expectEqual(@as(usize, 3), all_items.len);

    // :nth-child(2n+1)
    const odd_items = try doc.querySelectorAll(gpa, "li.item:nth-child(2n+1)");
    defer gpa.free(odd_items);
    try std.testing.expectEqual(@as(usize, 2), odd_items.len);
    try std.testing.expectEqualStrings("1", zdom.Document.getAttribute(odd_items[0], "data-idx"));
    try std.testing.expectEqualStrings("3", zdom.Document.getAttribute(odd_items[1], "data-idx"));

    // matches & closest
    const a2 = doc.getElementById("a2").?;
    try std.testing.expect(try zdom.Document.matches(a2, "a[href=\"#2\"]:link"));
    const closest_sec = (try zdom.Document.closest(a2, "section.wrap")).?;
    try std.testing.expectEqual(doc.getElementById("main").?, closest_sec);

    // Invalid selector returns InvalidSelector
    try std.testing.expectError(error.InvalidSelector, doc.querySelector(":::invalid[[["));
}
