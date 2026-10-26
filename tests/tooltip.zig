const std = @import("std");
const imui = @import("lenore-imui");
const f = @import("widget_fixture.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "tooltip reports one absolute wakeup then no timed redraw while visible" {
    var state: imui.TooltipState = .{};
    const first = imui.updateTooltip(&state, .{ .hovered = true }, 100);
    const due = 100 + imui.tooltip_delay_ns;
    try expect(!first.visible);
    try equal(@as(?u64, due), first.next_redraw_ns);
    try equal(first, imui.updateTooltip(&state, .{ .hovered = true }, due - 1));
    const shown = imui.updateTooltip(&state, .{ .hovered = true }, due);
    try expect(shown.visible);
    try equal(@as(?u64, null), shown.next_redraw_ns);
    try expect(imui.updateTooltip(&state, .{ .hovered = true }, due + 100).visible);
    const left = imui.updateTooltip(&state, .{}, due + 200);
    try expect(!left.visible);
    try equal(@as(?u64, null), left.next_redraw_ns);
    try equal(@as(?u64, due + 300 + imui.tooltip_delay_ns), imui.updateTooltip(&state, .{ .hovered = true }, due + 300).next_redraw_ns);
    try expect(!imui.updateTooltip(&state, .{ .hovered = true, .capture_began = .primary }, due + 400).visible);
}

test "tooltip clamps all edges, nonzero window origin, and oversized labels" {
    const window: @import("lenore-resources").Rect = .{ .x = 20, .y = 30, .width = 100, .height = 80 };
    for ([_]imui.Point{ .{ .x = 20, .y = 30 }, .{ .x = 120, .y = 30 }, .{ .x = 20, .y = 110 }, .{ .x = 120, .y = 110 }, .{ .x = -100, .y = -100 } }) |anchor| {
        const rect = try imui.tooltipRect(anchor, .{ .width = 70, .height = 25 }, window, 12);
        try expect(rect.x >= window.x and rect.y >= window.y);
        try expect(rect.x + rect.width <= 120 and rect.y + rect.height <= 110);
    }
    try equal(window, try imui.tooltipRect(.{ .x = 120, .y = 110 }, .{ .width = 500, .height = 500 }, window, 12));
    const above = try imui.tooltipRect(.{ .x = 60, .y = 100 }, .{ .width = 50, .height = 25 }, window, 12);
    try equal(@as(f32, 63), above.y);
}

test "routed hover is exclusive and tooltip drawing restores clip on failure" {
    var fixture: f.Fixture = .{};
    var ui = try fixture.init();
    try ui.beginFrame(f.window);
    try ui.register(f.key, f.button, .{});
    try ui.register(.{ .string = "top" }, f.button, .{});
    try fixture.route(&ui, &.{.{ .pointer_move = .{ .x = 20, .y = 20 } }});
    var behind: imui.TooltipState = .{};
    var top: imui.TooltipState = .{};
    try equal(@as(?u64, null), (try ui.tooltip(f.key, &behind, 0)).next_redraw_ns);
    try equal(@as(?u64, imui.tooltip_delay_ns), (try ui.tooltip(.{ .string = "top" }, &top, 0)).next_redraw_ns);
    const style: imui.TooltipStyle = .{ .background = f.colour, .text = f.text_style };
    try ui.tooltipLabel(f.button, style, f.label);
    try equal(f.window, fixture.canvas.currentClip());
    const mark = fixture.canvas.checkpoint();
    fixture.canvas.storage.vertices = fixture.vertices[0 .. fixture.canvas.vertexCount() + 4];
    var bad_label = f.label;
    bad_label.run.placements = &.{std.mem.zeroes(@import("lenore-resources").GlyphPlacement)};
    try std.testing.expectError(error.InvalidGeometry, ui.tooltipLabel(f.button, style, bad_label));
    try equal(mark, fixture.canvas.checkpoint());
    try equal(f.window, fixture.canvas.currentClip());
}
