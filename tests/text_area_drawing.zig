const std = @import("std");
const ui = @import("lenore-imui");
const res = @import("lenore-resources");
const t = std.testing;
const image: res.ImageHandle = @fromBackingInt(1);
const white = ui.SrgbColor.fromHex("ffffff").premultiplied();
const red = ui.SrgbColor.fromHex("ff0000").premultiplied();
const style: ui.TextAreaStyle = .{
    .field = .{
        .box = .{ .normal_fill = white, .hovered_fill = white, .held_fill = white, .disabled_fill = white, .border = white },
        .normal_text = white,
        .disabled_text = white,
        .selection = red,
        .caret = red,
    },
    .line_height = 10,
    .cell_width = 5,
    .gutter_width = 10,
    .gutter_text = white,
};
const rect: res.Rect = .{ .x = 0, .y = 0, .width = 100, .height = 20 };
const glyphs = [_]res.ShapedGlyph{.{ .index = 1, .cluster = 0, .x_advance = 5, .y_advance = 0, .x_offset = 0, .y_offset = 0 }};
const placements = [_]res.GlyphPlacement{.{ .left = 0, .top = 8, .width = 4, .height = 8, .u_min = 0, .u_max = 1, .v_min = 0, .v_max = 1 }};
const label: ui.Label = .{ .run = .{ .glyphs = &glyphs, .placements = &placements, .buckets = .whole }, .metrics = .{ .ascent = 8, .descent = -2, .line_gap = 0 }, .advance = 5, .atlas = image };

test "area draws visible runs gutter range colours selection and caret with rollback" {
    var vertices: [128]res.Vertex2D = undefined;
    var indices: [192]res.DrawIndex = undefined;
    var commands: [32]res.DrawCommand = undefined;
    var clips: [4]res.Rect = undefined;
    var canvas = try ui.Canvas.init(.{ .vertices = &vertices, .indices = &indices, .commands = &commands, .clips = &clips });
    try canvas.begin(rect);
    var starts: [10]usize = undefined;
    var scratch: [20]u8 = undefined;
    var state = try ui.TextAreaState.init("a\nb\nc\nd", &starts, &scratch, &.{});
    state.anchor = 0;
    state.caret = 3;
    // Out-of-view lines are ignored before reading their runs.
    const lines = [_]ui.AreaLine{ .{ .index = 0, .label = label, .number = label }, .{ .index = 1, .label = label, .number = label }, .{ .index = 3, .label = undefined, .number = undefined } };
    try ui.drawTextArea(&canvas, rect, style, state, &lines, &.{.{ .start = 0, .end = 1, .colour = red }}, .{ .focused = true }, true, image);
    try t.expectEqual(@as(usize, 32), canvas.vertexCount());
    // Box, gutter, selection, first text glyph.
    try t.expectEqual(red, vertices[12].colour);
    const count = canvas.vertexCount();
    var bad = label;
    bad.run.placements = &.{};
    try t.expectError(error.InvalidGeometry, ui.drawTextArea(&canvas, rect, style, state, &.{.{ .index = 0, .label = bad, .number = label }}, &.{}, .{}, true, image));
    try t.expectEqual(count, canvas.vertexCount());
    try t.expectEqual(@as(usize, 1), canvas.clip_count);
}

test "pointer selection handles multibyte text and wheel leaves idle caret alone" {
    var buffer: [32]u8 = undefined;
    const bytes = "éabc\nx\ny\nz\nw";
    @memcpy(buffer[0..bytes.len], bytes);
    var starts: [20]usize = undefined;
    var scratch: [32]u8 = undefined;
    var state = try ui.TextAreaState.init(bytes, &starts, &scratch, &.{});
    try ui.updateAreaView(&buffer, &state, rect, style, .{ .capture_began = .primary, .pointer = .{ .x = 20, .y = 0 } }, false);
    try t.expectEqual(@as(usize, 3), state.caret);
    try t.expectEqual(state.caret, state.anchor);
    try ui.updateAreaView(&buffer, &state, rect, style, .{ .capture = .primary, .pointer = .{ .x = 15, .y = 11 } }, false);
    try t.expectEqual(@as(usize, 7), state.caret);
    try t.expectEqual(@as(usize, 3), state.anchor);
    try ui.updateAreaView(&buffer, &state, rect, style, .{ .scroll = .{ .x = 0, .y = 20 } }, false);
    try t.expectEqual(@as(f32, 20), state.scroll_y);
    const range = try ui.areaVisibleLines(state, rect, style);
    try t.expectEqual(@as(usize, 2), range.start);
    try t.expectEqual(@as(usize, 4), range.end);
    try ui.updateAreaView(&buffer, &state, rect, style, .{}, true);
    try t.expectEqual(@as(f32, 10), state.scroll_y);
    state.caret = 5;
    state.anchor = 5;
    const narrow: res.Rect = .{ .x = 0, .y = 0, .width = 20, .height = 20 };
    try ui.updateAreaView(&buffer, &state, narrow, style, .{}, true);
    try t.expect(state.scroll_x > 0);
}
