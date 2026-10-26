const std = @import("std");
const res = @import("lenore-resources");
const widgets = @import("widgets.zig");
const input = @import("input.zig");
const types = @import("types.zig");
const Canvas = @import("canvas.zig").Canvas;

pub const ScrollAreaStyle = struct {
    background: res.PremultipliedColor,
    track: res.PremultipliedColor,
    thumb: widgets.ButtonStyle,
    bar_width: f32 = 12,
    min_thumb: f32 = 18,
    horizontal: bool = false,
};

// The content offset is separate caller-owned data. This state holds only the
// grab distance so pressing the end of a thumb does not jump its centre there.
pub const ScrollAreaState = struct {
    grab_x: f32 = 0,
    grab_y: f32 = 0,
};

pub const ScrollAreaGeometry = struct {
    viewport: res.Rect,
    vertical_track: res.Rect,
    horizontal_track: res.Rect,
    vertical_thumb: res.Rect,
    horizontal_thumb: res.Rect,
};

pub const ScrollAreaInput = struct {
    view: input.Interaction = .{},
    vertical: input.Interaction = .{},
    horizontal: input.Interaction = .{},
};

pub fn scrollThumbLength(track: f32, viewport: f32, content: f32, minimum: f32) widgets.Error!f32 {
    if (!nonNegative(track) or !nonNegative(viewport) or !nonNegative(content) or !nonNegative(minimum)) return error.InvalidRange;
    if (content <= viewport or content == 0) return track;
    return @min(track, @max(minimum, track * (viewport / content)));
}

pub fn scrollDragOffset(pointer: f32, track_start: f32, track_length: f32, thumb_length: f32, grab: f32, content: f32, viewport: f32) widgets.Error!f32 {
    if (!std.math.isFinite(pointer) or !std.math.isFinite(track_start) or !nonNegative(track_length) or !nonNegative(thumb_length) or !nonNegative(grab) or !nonNegative(content) or !nonNegative(viewport)) return error.InvalidRange;
    const travel = @max(track_length - thumb_length, 0);
    if (travel == 0) return 0;
    return std.math.clamp((pointer - track_start - grab) / travel, 0, 1) * @max(content - viewport, 0);
}

fn nonNegative(value: f32) bool {
    return std.math.isFinite(value) and value >= 0;
}

pub fn scrollAreaGeometry(rect: res.Rect, content: types.LogicalSize, offset: types.Point, style: ScrollAreaStyle) widgets.Error!ScrollAreaGeometry {
    if (!rect.isValid() or !content.isValid() or !nonNegative(style.bar_width) or !nonNegative(style.min_thumb)) return error.InvalidGeometry;
    // Removing one bar may make the other necessary. Starting with the full
    // view and repeating twice reaches the fixed point for two monotone flags.
    var vertical = content.height > rect.height;
    var horizontal = style.horizontal and content.width > rect.width;
    for (0..2) |_| {
        vertical = vertical or content.height > rect.height - (if (horizontal) @min(style.bar_width, rect.height) else @as(f32, 0));
        horizontal = horizontal or (style.horizontal and content.width > rect.width - (if (vertical) @min(style.bar_width, rect.width) else @as(f32, 0)));
    }
    const bar_x = if (vertical) @min(style.bar_width, rect.width) else 0;
    const bar_y = if (horizontal) @min(style.bar_width, rect.height) else 0;
    const view: res.Rect = .{ .x = rect.x, .y = rect.y, .width = rect.width - bar_x, .height = rect.height - bar_y };
    const x = try widgets.scrollOffset(offset.x, 0, content.width, view.width);
    const y = try widgets.scrollOffset(offset.y, 0, content.height, view.height);
    const thumb_y = try scrollThumbLength(view.height, view.height, content.height, style.min_thumb);
    const thumb_x = try scrollThumbLength(view.width, view.width, content.width, style.min_thumb);
    return .{
        .viewport = view,
        .vertical_track = .{ .x = view.x + view.width, .y = view.y, .width = bar_x, .height = view.height },
        .horizontal_track = .{ .x = view.x, .y = view.y + view.height, .width = view.width, .height = bar_y },
        .vertical_thumb = .{ .x = view.x + view.width, .y = view.y + (view.height - thumb_y) * (if (content.height > view.height) y / (content.height - view.height) else 0), .width = bar_x, .height = thumb_y },
        .horizontal_thumb = .{ .x = view.x + (view.width - thumb_x) * (if (content.width > view.width) x / (content.width - view.width) else 0), .y = view.y + view.height, .width = thumb_x, .height = bar_y },
    };
}

pub fn updateScrollArea(state: *ScrollAreaState, offset: *types.Point, rect: res.Rect, content: types.LogicalSize, style: ScrollAreaStyle, interaction: ScrollAreaInput, enabled: bool) widgets.Error!bool {
    const geometry = try scrollAreaGeometry(rect, content, offset.*, style);
    if (!nonNegative(state.grab_x) or !nonNegative(state.grab_y)) return error.InvalidRange;
    var next: types.Point = .{
        .x = if (style.horizontal) try widgets.scrollOffset(offset.x, if (enabled) interaction.view.scroll.x else 0, content.width, geometry.viewport.width) else 0,
        .y = try widgets.scrollOffset(offset.y, if (enabled) interaction.view.scroll.y else 0, content.height, geometry.viewport.height),
    };
    if (enabled) {
        const v = interaction.vertical;
        const h = interaction.horizontal;
        if (v.capture_began == .primary) {
            if (v.capture_origin) |origin| state.grab_y = std.math.clamp(origin.y - geometry.vertical_thumb.y, 0, geometry.vertical_thumb.height);
        }
        if (h.capture_began == .primary) {
            if (h.capture_origin) |origin| state.grab_x = std.math.clamp(origin.x - geometry.horizontal_thumb.x, 0, geometry.horizontal_thumb.width);
        }
        if (!geometry.vertical_thumb.isEmpty() and (v.capture == .primary or v.capture_ended == .primary)) {
            if (v.pointer) |point| next.y = try scrollDragOffset(point.y, geometry.vertical_track.y, geometry.vertical_track.height, geometry.vertical_thumb.height, state.grab_y, content.height, geometry.viewport.height);
        }
        if (!geometry.horizontal_thumb.isEmpty() and (h.capture == .primary or h.capture_ended == .primary)) {
            if (h.pointer) |point| next.x = try scrollDragOffset(point.x, geometry.horizontal_track.x, geometry.horizontal_track.width, geometry.horizontal_thumb.width, state.grab_x, content.width, geometry.viewport.width);
        }
    }
    const changed = next.x != offset.x or next.y != offset.y;
    offset.* = next;
    return changed;
}

pub fn drawScrollArea(canvas: *Canvas, rect: res.Rect, geometry: ScrollAreaGeometry, style: ScrollAreaStyle, interaction: ScrollAreaInput, enabled: bool, image: res.ImageHandle) widgets.Error!void {
    const mark = canvas.checkpoint();
    errdefer canvas.restore(mark);
    try canvas.addQuad(rect, .{}, style.background, image);
    try canvas.addQuad(geometry.vertical_track, .{}, style.track, image);
    try canvas.addQuad(geometry.horizontal_track, .{}, style.track, image);
    try widgets.drawButton(canvas, geometry.vertical_thumb, style.thumb, interaction.vertical, enabled, image);
    try widgets.drawButton(canvas, geometry.horizontal_thumb, style.thumb, interaction.horizontal, enabled, image);
}
