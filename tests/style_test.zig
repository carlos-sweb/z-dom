//! Layer 3 — CSSOM `getComputedStyle` (`<style>`, `addStylesheet`, inline `style`, var(), calc(), @media).

const std = @import("std");
const zdom = @import("zdom");

test "getComputedStyle resolves <style>, var() inheritance, calc(), inline style and classList mutation" {
    const gpa = std.testing.allocator;

    const html =
        "<!DOCTYPE html><html><head><style>" ++
        ":root { --brand: #ff6347; }" ++
        ".card { color: var(--brand); width: calc(100px + 24px); }" ++
        ".card.wide { width: 320px; }" ++
        "@media (max-width: 600px) { .card { width: 50px; } }" ++
        "</style></head><body>" ++
        "<div id=\"c\" class=\"card\">Hello</div>" ++
        "<div id=\"inl\" class=\"card\" style=\"width: 99px\">Inline</div>" ++
        "</body></html>";

    var doc = try zdom.Document.parse(gpa, html);
    defer doc.deinit();

    const c = doc.getElementById("c").?;

    // Desktop viewport (1280px)
    {
        var cs = try doc.getComputedStyle(c, .{ .width_px = 1280 });
        defer cs.deinit();

        const col = cs.getColor("color").?;
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), col.r, 0.01);
        try std.testing.expectApproxEqAbs(@as(f32, 99.0 / 255.0), col.g, 0.01);
        try std.testing.expectApproxEqAbs(@as(f32, 71.0 / 255.0), col.b, 0.01);

        try std.testing.expectApproxEqAbs(@as(f64, 124.0), cs.getLengthPx("width").?, 0.01);
    }

    // Mutate classList -> .card.wide overrides width to 320px
    try doc.classListAdd(c, "wide");
    {
        var cs = try doc.getComputedStyle(c, .{ .width_px = 1280 });
        defer cs.deinit();
        try std.testing.expectApproxEqAbs(@as(f64, 320.0), cs.getLengthPx("width").?, 0.01);
    }

    // Inline style="..." beats stylesheet rule
    const inl = doc.getElementById("inl").?;
    {
        var cs = try doc.getComputedStyle(inl, .{ .width_px = 1280 });
        defer cs.deinit();
        try std.testing.expectApproxEqAbs(@as(f64, 99.0), cs.getLengthPx("width").?, 0.01);
    }

    // Mobile viewport (400px) triggers @media (max-width: 600px)
    try doc.classListRemove(c, "wide");
    {
        var cs = try doc.getComputedStyle(c, .{ .width_px = 400 });
        defer cs.deinit();
        try std.testing.expectApproxEqAbs(@as(f64, 50.0), cs.getLengthPx("width").?, 0.01);
    }

    // External addStylesheet overrides
    try doc.addStylesheet("#c { width: 444px; }");
    {
        var cs = try doc.getComputedStyle(c, .{ .width_px = 1280 });
        defer cs.deinit();
        try std.testing.expectApproxEqAbs(@as(f64, 444.0), cs.getLengthPx("width").?, 0.01);
    }
}
