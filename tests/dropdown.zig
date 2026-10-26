const std = @import("std");
const imui = @import("lenore-imui");
const f = @import("widget_fixture.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const style: imui.DropdownStyle = .{ .button = f.box, .item = f.box, .text = f.text_style };

fn frame(fixture: *f.Fixture, ui: *imui.WidgetContext, state: *imui.DropdownState, selected: ?*usize, events: []const imui.Event) !?usize {
    try ui.beginFrame(f.window);
    try ui.register(.{ .string = "behind" }, f.window, .{ .focusable = true });
    try ui.registerDropdown(f.key, f.button, f.window, state.*, true);
    try fixture.route(ui, events);
    return ui.dropdown(f.key, f.button, try imui.dropdownListRect(f.button, f.window, 3, 28), state, selected, 3, true);
}

test "dropdown keys preserve navigation and commit order, escape and focus loss close" {
    var fixture: f.Fixture = .{};
    var ui = try fixture.init();
    var state: imui.DropdownState = .{};
    var selected: usize = 1;
    _ = try frame(&fixture, &ui, &state, &selected, &.{ f.stroke(.tab), f.stroke(.tab), f.stroke(.enter) });
    try expect(state.open);
    try equal(1, state.highlighted);
    try equal(@as(?usize, 2), try frame(&fixture, &ui, &state, &selected, &.{ f.stroke(.down), f.stroke(.enter) }));
    try equal(2, selected);
    try expect(!state.open);
    _ = try frame(&fixture, &ui, &state, &selected, &.{ f.stroke(.enter), f.stroke(.up), f.stroke(.escape) });
    try expect(!state.open);
    try equal(2, selected);
    _ = try frame(&fixture, &ui, &state, &selected, &.{f.stroke(.enter)});
    _ = try frame(&fixture, &ui, &state, &selected, &.{f.stroke(.tab)});
    try expect(!state.open);
}

test "dropdown pointer selection, outside press shields controls, same choice is an action" {
    var fixture: f.Fixture = .{};
    var ui = try fixture.init();
    var state: imui.DropdownState = .{};
    var selected: usize = 0;
    _ = try frame(&fixture, &ui, &state, &selected, &.{ f.press(20, 20), f.release(20, 20) });
    try expect(state.open);
    try equal(@as(?usize, 1), try frame(&fixture, &ui, &state, &selected, &.{ f.press(20, 75), f.release(20, 75) }));
    try equal(1, selected);
    _ = try frame(&fixture, &ui, &state, &selected, &.{f.stroke(.enter)});
    _ = try frame(&fixture, &ui, &state, &selected, &.{ f.press(250, 175), f.release(250, 175) });
    try expect(!state.open);
    try expect(!(try ui.interaction(.{ .string = "behind" })).pressed);
    _ = try frame(&fixture, &ui, &state, null, &.{f.stroke(.enter)});
    try equal(@as(?usize, 0), try frame(&fixture, &ui, &state, null, &.{f.stroke(.enter)}));
}

test "stationary pointer does not undo keyboard highlighting; popup appends over later content" {
    var fixture: f.Fixture = .{};
    var ui = try fixture.init();
    var state: imui.DropdownState = .{};
    var selected: usize = 0;
    _ = try frame(&fixture, &ui, &state, &selected, &.{ f.press(20, 20), f.release(20, 20) });
    _ = try frame(&fixture, &ui, &state, &selected, &.{.{ .pointer_move = .{ .x = 20, .y = 40 } }});
    _ = try frame(&fixture, &ui, &state, &selected, &.{f.stroke(.down)});
    _ = try frame(&fixture, &ui, &state, &selected, &.{});
    try equal(1, state.highlighted);
    try ui.dropdownButton(f.key, f.button, style, f.label, true);
    try fixture.canvas.addQuad(f.window, .{}, f.colour, f.image);
    const before = fixture.canvas.indexCount();
    const list = try imui.dropdownListRect(f.button, f.window, 3, 28);
    try ui.dropdownList(list, style, state, &.{ f.label, f.label, f.label });
    try expect(fixture.canvas.indexCount() > before);
    const last = fixture.canvas.commands()[fixture.canvas.commands().len - 1];
    try expect(last.first_index >= before);
    try expect(last.clip.y >= list.y);
    try equal(f.window, fixture.canvas.currentClip());
}

test "empty and disabled dropdowns close; invalid choices fail; tall lists stay in window" {
    var state: imui.DropdownState = .{ .open = true };
    var selected: usize = 9;
    try std.testing.expectError(error.InvalidChoice, imui.updateDropdown(&state, &selected, 3, f.button, f.button, .{}, &.{}, true));
    _ = try imui.updateDropdown(&state, null, 0, f.button, f.button, .{}, &.{}, true);
    try expect(!state.open);
    state.open = true;
    _ = try imui.updateDropdown(&state, null, 3, f.button, f.button, .{}, &.{}, false);
    try expect(!state.open);
    const list = try imui.dropdownListRect(f.button, f.window, 100, 28);
    try equal(f.window.height, list.height);
    try expect(list.y >= 0 and list.y + list.height <= f.window.height);
}

test "a popup clamped over its button receives the topmost pointer selection" {
    var state: imui.DropdownState = .{ .open = true };
    var selected: usize = 0;
    const list = try imui.dropdownListRect(f.button, f.window, 100, 28);
    const action = try imui.updateDropdown(&state, &selected, 100, f.button, list, .{ .focused = true, .pressed = true, .capture_ended = .primary, .pointer = .{ .x = 20, .y = 21 } }, &.{}, true);
    try equal(@as(?usize, 10), action);
    try equal(10, selected);
    try expect(!state.open);
}
