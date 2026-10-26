const std = @import("std");
const imui = @import("lenore-imui");
const res = @import("lenore-resources");
const f = @import("widget_fixture.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const rect: res.Rect = .{ .x = 10, .y = 10, .width = 110, .height = 100 };
const content: imui.LogicalSize = .{ .width = 100, .height = 500 };
const style: imui.ScrollAreaStyle = .{ .background = f.colour, .track = f.colour, .thumb = f.box, .bar_width = 10, .min_thumb = 15 };

fn frame(fixture: *f.Fixture, ui: *imui.WidgetContext, offset: *imui.Point, state: *imui.ScrollAreaState, events: []const imui.Event) !imui.ScrollAreaGeometry {
    try ui.beginFrame(f.window);
    _ = try ui.registerScrollArea(f.key, rect, content, offset.*, style, true);
    try fixture.route(ui, events);
    return ui.scrollArea(f.key, rect, content, offset, state, style, true);
}

test "scroll area wheel steps accumulate, clamp at both ends, and draw under viewport clip" {
    var fixture: f.Fixture = .{};
    var ui = try fixture.init();
    var offset: imui.Point = .{ .x = 0, .y = 0 };
    var state: imui.ScrollAreaState = .{};
    const geometry = try frame(&fixture, &ui, &offset, &state, &.{ .{ .pointer_move = .{ .x = 20, .y = 20 } }, .{ .scroll = .{ .x = 0, .y = 24 } }, .{ .scroll = .{ .x = 0, .y = 24 } } });
    try equal(@as(f32, 48), offset.y);
    try equal(@as(f32, 100), geometry.viewport.width);
    try ui.pushClip(geometry.viewport);
    try fixture.canvas.addQuad(f.window, .{}, f.colour, f.image);
    ui.popClip();
    const commands = fixture.canvas.commands();
    try equal(geometry.viewport, commands[commands.len - 1].clip);
    _ = try frame(&fixture, &ui, &offset, &state, &.{.{ .scroll = .{ .x = 0, .y = 1000 } }});
    try equal(@as(f32, 400), offset.y);
    _ = try frame(&fixture, &ui, &offset, &state, &.{.{ .scroll = .{ .x = 0, .y = -1000 } }});
    try equal(@as(f32, 0), offset.y);
}

test "thumb size and drag map endpoints without jumping at grab, including single-frame motion" {
    try equal(@as(f32, 20), try imui.scrollThumbLength(100, 100, 500, 15));
    try equal(@as(f32, 15), try imui.scrollThumbLength(100, 100, 5000, 15));
    try equal(@as(f32, 5), try imui.scrollThumbLength(5, 100, 5000, 15));
    try equal(@as(f32, 100), try imui.scrollThumbLength(100, 100, 50, 15));
    try equal(@as(f32, 0), try imui.scrollDragOffset(15, 10, 100, 20, 5, 500, 100));
    try equal(@as(f32, 400), try imui.scrollDragOffset(95, 10, 100, 20, 5, 500, 100));
    try equal(@as(f32, 0), try imui.scrollDragOffset(95, 10, 20, 20, 5, 500, 100));
    var fixture: f.Fixture = .{};
    var ui = try fixture.init();
    var offset: imui.Point = .{ .x = 0, .y = 0 };
    var state: imui.ScrollAreaState = .{};
    _ = try frame(&fixture, &ui, &offset, &state, &.{f.press(115, 15)});
    try equal(@as(f32, 0), offset.y);
    _ = try frame(&fixture, &ui, &offset, &state, &.{.{ .pointer_move = .{ .x = 115, .y = 55 } }});
    try equal(@as(f32, 200), offset.y);
    _ = try frame(&fixture, &ui, &offset, &state, &.{f.release(115, 95)});
    try equal(@as(f32, 400), offset.y);
    offset.y = 0;
    _ = try frame(&fixture, &ui, &offset, &state, &.{ f.press(115, 15), f.release(115, 55) });
    try equal(@as(f32, 200), offset.y);
}

test "horizontal scrolling and mutual scrollbar layout; shrinking content clamps offsets" {
    var horizontal = style;
    horizontal.horizontal = true;
    var offset: imui.Point = .{ .x = 0, .y = 0 };
    var state: imui.ScrollAreaState = .{};
    const square: imui.LogicalSize = .{ .width = 110, .height = 101 };
    const geometry = try imui.scrollAreaGeometry(rect, square, offset, horizontal);
    try equal(@as(f32, 100), geometry.viewport.width);
    try equal(@as(f32, 90), geometry.viewport.height);
    try expect(!geometry.horizontal_thumb.isEmpty());
    _ = try imui.updateScrollArea(&state, &offset, rect, .{ .width = 500, .height = 500 }, horizontal, .{ .view = .{ .scroll = .{ .x = 30, .y = 40 } } }, true);
    try equal(@as(f32, 30), offset.x);
    try equal(@as(f32, 40), offset.y);
    _ = try imui.updateScrollArea(&state, &offset, rect, .{ .width = 20, .height = 20 }, horizontal, .{}, true);
    try equal(@as(f32, 0), offset.x);
    try equal(@as(f32, 0), offset.y);
    const empty = try imui.scrollAreaGeometry(.{ .x = 0, .y = 0, .width = 0, .height = 0 }, content, offset, horizontal);
    try expect(empty.viewport.isEmpty());
    try std.testing.expectError(error.InvalidRange, imui.scrollThumbLength(-1, 100, 100, 1));
}

test "horizontal thumb retains its grab across frames and wheel over a child reaches the area" {
    var fixture: f.Fixture = .{};
    var ui = try fixture.init();
    var horizontal = style;
    horizontal.horizontal = true;
    const wide: imui.LogicalSize = .{ .width = 500, .height = 80 };
    var offset: imui.Point = .{ .x = 0, .y = 0 };
    var state: imui.ScrollAreaState = .{};
    try ui.beginFrame(f.window);
    const geometry = try ui.registerScrollArea(f.key, rect, wide, offset, horizontal, true);
    const grab: f32 = 4;
    const x = geometry.horizontal_thumb.x + grab;
    const y = geometry.horizontal_thumb.y + 2;
    try fixture.route(&ui, &.{f.press(x, y)});
    _ = try ui.scrollArea(f.key, rect, wide, &offset, &state, horizontal, true);
    try equal(@as(f32, 0), offset.x);
    try ui.beginFrame(f.window);
    _ = try ui.registerScrollArea(f.key, rect, wide, offset, horizontal, true);
    const end = geometry.horizontal_track.x + geometry.horizontal_track.width - geometry.horizontal_thumb.width + grab;
    try fixture.route(&ui, &.{f.release(end, y)});
    _ = try ui.scrollArea(f.key, rect, wide, &offset, &state, horizontal, true);
    try std.testing.expectApproxEqAbs(@as(f32, 390), offset.x, 0.001);
    try ui.beginFrame(f.window);
    _ = try ui.registerScrollArea(f.key, rect, content, offset, style, true);
    try ui.pushClip(geometry.viewport);
    try ui.register(.{ .string = "child" }, f.window, .{});
    ui.popClip();
    try fixture.route(&ui, &.{ .{ .pointer_move = .{ .x = 20, .y = 20 } }, .{ .scroll = .{ .x = 0, .y = 30 } } });
    try expect((try ui.interaction(.{ .string = "child" })).hovered);
    _ = try ui.scrollArea(f.key, rect, content, &offset, &state, style, true);
    try equal(@as(f32, 30), offset.y);
}
