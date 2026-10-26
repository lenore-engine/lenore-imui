const std = @import("std");
const res = @import("lenore-resources");
const widgets = @import("widgets.zig");
const input = @import("input.zig");
const Canvas = @import("canvas.zig").Canvas;

pub const Error = widgets.Error || error{InvalidChoice};
pub const TabsStyle = struct {
    inactive: widgets.ButtonStyle,
    active: widgets.ButtonStyle,
    text: widgets.LabelStyle,
};

// A row is one focus stop. Arrows wrap and home/end reach the extremes; the
// application owns the selected panel and decides which content to register.
pub fn updateTabs(active: *usize, count: usize, rect: res.Rect, interaction: input.Interaction, edits: []const input.Edit, enabled: bool) Error!bool {
    if (!rect.isValid()) return error.InvalidGeometry;
    if (count > std.math.maxInt(u32)) return error.InvalidChoice;
    if (count == 0) return false;
    if (active.* >= count) return error.InvalidChoice;
    if (!enabled) return false;
    const previous = active.*;
    if (interaction.pressed and interaction.capture_ended == .primary) {
        if (interaction.pointer) |point| {
            if (point.isInside(rect)) {
                // Counts fit u32; f64 represents both endpoint integers exactly.
                active.* = @intFromFloat(@min(@floor((@as(f64, point.x) - rect.x) / rect.width * @as(f64, @floatFromInt(count))), @as(f64, @floatFromInt(count - 1))));
            }
        }
    }
    for (edits) |edit| switch (edit) {
        .insert => {},
        .key => |stroke| switch (stroke.key) {
            .right, .down => active.* = if (active.* + 1 == count) 0 else active.* + 1,
            .left, .up => active.* = if (active.* == 0) count - 1 else active.* - 1,
            .home => active.* = 0,
            .end => active.* = count - 1,
            else => {},
        },
    };
    return active.* != previous;
}

pub fn drawTabs(canvas: *Canvas, rect: res.Rect, style: TabsStyle, labels: []const widgets.Label, active: usize, interaction: input.Interaction, enabled: bool, image: res.ImageHandle) Error!void {
    if (!rect.isValid()) return error.InvalidGeometry;
    if (labels.len > std.math.maxInt(u32)) return error.InvalidChoice;
    if (labels.len == 0) return;
    if (active >= labels.len) return error.InvalidChoice;
    const mark = canvas.checkpoint();
    errdefer canvas.restore(mark);
    const width = rect.width / @as(f32, @floatFromInt(labels.len));
    for (labels, 0..) |label, index| {
        const row: res.Rect = .{ .x = rect.x + @as(f32, @floatFromInt(index)) * width, .y = rect.y, .width = width, .height = rect.height };
        var part: input.Interaction = .{ .focused = interaction.focused and index == active };
        if (interaction.pointer) |point| {
            part.hovered = interaction.hovered and point.isInside(row);
            if (part.hovered) part.capture = interaction.capture;
        }
        try widgets.drawButton(canvas, row, if (index == active) style.active else style.inactive, part, enabled, image);
        try canvas.pushClip(row);
        {
            defer canvas.popClip();
            try widgets.drawLabel(canvas, row, style.text, label, enabled);
        }
    }
}
