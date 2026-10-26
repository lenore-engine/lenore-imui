const std = @import("std");
const imui = @import("lenore-imui");
const f = @import("widget_fixture.zig");
const equal = std.testing.expectEqual;
const style: imui.TabsStyle = .{ .inactive = f.box, .active = f.box, .text = f.text_style };

fn frame(fixture: *f.Fixture, ui: *imui.WidgetContext, active: *usize, events: []const imui.Event) !void {
    try ui.beginFrame(f.window);
    try ui.register(f.key, f.button, .{ .focusable = true, .navigation = true });
    try fixture.route(ui, events);
    _ = try ui.tabs(f.key, f.button, active, &.{ f.label, f.label, f.label }, style, true);
}

test "tabs pointer selection and keyboard wrap, home and end" {
    var fixture: f.Fixture = .{};
    var ui = try fixture.init();
    var active: usize = 0;
    try frame(&fixture, &ui, &active, &.{ f.press(85, 20), f.release(85, 20) });
    try equal(2, active);
    try frame(&fixture, &ui, &active, &.{f.stroke(.right)});
    try equal(0, active);
    try frame(&fixture, &ui, &active, &.{f.stroke(.left)});
    try equal(2, active);
    try frame(&fixture, &ui, &active, &.{ f.stroke(.home), f.stroke(.right), f.stroke(.right), f.stroke(.left) });
    try equal(1, active);
    try frame(&fixture, &ui, &active, &.{f.stroke(.end)});
    try equal(2, active);
    try equal(f.window, fixture.canvas.currentClip());
}

test "empty rows and disabled tabs do not select; invalid index is explicit" {
    var active: usize = 0;
    try std.testing.expect(!try imui.updateTabs(&active, 0, f.button, .{}, &.{}, true));
    try std.testing.expect(!try imui.updateTabs(&active, 3, f.button, .{ .pressed = true }, &.{.{ .key = .{ .key = .right } }}, false));
    active = 3;
    try std.testing.expectError(error.InvalidChoice, imui.updateTabs(&active, 3, f.button, .{}, &.{}, true));
}
