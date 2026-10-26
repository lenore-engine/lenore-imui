const std = @import("std");
const res = @import("lenore-resources");
const widgets = @import("widgets.zig");
const input = @import("input.zig");
const types = @import("types.zig");
const Canvas = @import("canvas.zig").Canvas;

pub const Error = widgets.Error || error{InvalidChoice};

pub const DropdownState = struct {
    open: bool = false,
    highlighted: usize = 0,
    pointer: ?types.Point = null,
};

pub const DropdownStyle = struct {
    button: widgets.ButtonStyle,
    item: widgets.ButtonStyle,
    text: widgets.LabelStyle,
    row_height: f32 = 28,
};

// The row height contracts to fit every choice when the window is short. All
// choices remain reachable by pointer and keyboard; labels are clipped per row.
pub fn dropdownListRect(button: res.Rect, window: res.Rect, count: usize, row_height: f32) Error!res.Rect {
    if (!button.isValid() or !window.isValid() or !std.math.isFinite(row_height) or row_height <= 0)
        return error.InvalidGeometry;
    if (count > std.math.maxInt(u32)) return error.InvalidChoice;
    const wanted = row_height * @as(f32, @floatFromInt(count));
    const height = @min(wanted, window.height);
    const width = @min(button.width, window.width);
    const below = button.y + button.height;
    const y = if (below + height <= window.y + window.height) below else button.y - height;
    return .{
        .x = std.math.clamp(button.x, window.x, window.x + window.width - width),
        .y = std.math.clamp(y, window.y, window.y + window.height - height),
        .width = width,
        .height = height,
    };
}

fn rowRect(list: res.Rect, count: usize, index: usize) res.Rect {
    const height = list.height / @as(f32, @floatFromInt(count));
    return .{ .x = list.x, .y = list.y + @as(f32, @floatFromInt(index)) * height, .width = list.width, .height = height };
}

fn rowAt(list: res.Rect, count: usize, point: types.Point) ?usize {
    if (count == 0 or !point.isInside(list)) return null;
    // Counts fit u32, whose endpoints are exact in f64, including on 32-bit hosts.
    return @intFromFloat(@min(@floor((@as(f64, point.y) - list.y) / list.height * @as(f64, @floatFromInt(count))), @as(f64, @floatFromInt(count - 1))));
}

// Returns an action index even when it is the already selected choice. A null
// selection makes this a menu; the caller supplies its button caption separately.
pub fn updateDropdown(state: *DropdownState, selected: ?*usize, count: usize, button: res.Rect, list: res.Rect, interaction: input.Interaction, edits: []const input.Edit, enabled: bool) Error!?usize {
    if (!button.isValid() or !list.isValid()) return error.InvalidGeometry;
    if (count > std.math.maxInt(u32)) return error.InvalidChoice;
    if (selected) |value| {
        if (count != 0 and value.* >= count) return error.InvalidChoice;
    }
    if (!enabled or count == 0) {
        state.open = false;
        return null;
    }
    state.highlighted = @min(state.highlighted, count - 1);
    var result: ?usize = null;
    if (state.open and !interaction.focused) state.open = false;
    if (interaction.capture_began != null) {
        if (interaction.capture_origin) |point| {
            if (!point.isInside(button) and !point.isInside(list)) state.open = false;
        }
    }
    if (interaction.pressed and interaction.capture_ended == .primary) {
        if (interaction.pointer) |point| {
            const pointer_row = if (state.open) rowAt(list, count, point) else null;
            if (pointer_row) |index| {
                result = index;
                state.open = false;
            } else if (point.isInside(button)) {
                state.open = !state.open;
                if (state.open) state.highlighted = if (selected) |value| value.* else 0;
            }
        }
    }
    if (state.open and interaction.hovered and interaction.capture_began == null) {
        if (interaction.pointer) |point| {
            if (state.pointer == null or point.x != state.pointer.?.x or point.y != state.pointer.?.y) {
                if (rowAt(list, count, point)) |index| state.highlighted = index;
            }
        }
    }
    state.pointer = interaction.pointer;
    for (edits) |edit| switch (edit) {
        .insert => {},
        .key => |stroke| switch (stroke.key) {
            .escape => state.open = false,
            .enter, .space => {
                if (state.open) {
                    result = state.highlighted;
                    state.open = false;
                } else {
                    state.open = true;
                    state.highlighted = if (selected) |value| value.* else 0;
                }
            },
            .up, .down => {
                if (!state.open) {
                    state.open = true;
                    state.highlighted = if (selected) |value| value.* else 0;
                } else if (stroke.key == .down) {
                    state.highlighted = if (state.highlighted + 1 == count) 0 else state.highlighted + 1;
                } else {
                    state.highlighted = if (state.highlighted == 0) count - 1 else state.highlighted - 1;
                }
            },
            .home => if (state.open) {
                state.highlighted = 0;
            },
            .end => if (state.open) {
                state.highlighted = count - 1;
            },
            else => {},
        },
    };
    if (selected) |value| {
        if (result) |index| value.* = index;
    }
    return result;
}

pub fn drawDropdownButton(canvas: *Canvas, rect: res.Rect, style: DropdownStyle, caption: widgets.Label, interaction: input.Interaction, enabled: bool, image: res.ImageHandle) Error!void {
    const mark = canvas.checkpoint();
    errdefer canvas.restore(mark);
    try widgets.drawButton(canvas, rect, style.button, interaction, enabled, image);
    try canvas.pushClip(rect);
    defer canvas.popClip();
    try widgets.drawLabel(canvas, rect, style.text, caption, enabled);
}

// Append after ordinary widgets, with only the window clip in force. Canvas
// preserves painter order, including adjacent draws merged into one command.
pub fn drawDropdownList(canvas: *Canvas, list: res.Rect, style: DropdownStyle, state: DropdownState, labels: []const widgets.Label, image: res.ImageHandle) Error!void {
    if (!list.isValid()) return error.InvalidGeometry;
    if (labels.len > std.math.maxInt(u32)) return error.InvalidChoice;
    if (!state.open or labels.len == 0) return;
    const mark = canvas.checkpoint();
    errdefer canvas.restore(mark);
    for (labels, 0..) |label, index| {
        const row = rowRect(list, labels.len, index);
        try canvas.pushClip(row);
        {
            defer canvas.popClip();
            try widgets.drawButton(canvas, row, style.item, .{ .hovered = index == state.highlighted }, true, image);
            try widgets.drawLabel(canvas, row, style.text, label, true);
        }
    }
}
