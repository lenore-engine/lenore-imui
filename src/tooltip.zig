const std = @import("std");
const res = @import("lenore-resources");
const widgets = @import("widgets.zig");
const input = @import("input.zig");
const types = @import("types.zig");
const Canvas = @import("canvas.zig").Canvas;

// Half a second is the conventional hover dwell: incidental pointer travel
// stays quiet while a deliberate pause reveals help without an animation loop.
pub const tooltip_delay_ns: u64 = 500 * std.time.ns_per_ms;

// One state per tooltip region. Feed even unhovered frames so re-entry starts
// a fresh dwell; replacing the region or its identity requires resetting state.
pub const TooltipState = struct {
    since_ns: ?u64 = null,
};

pub const TooltipTiming = struct {
    visible: bool,
    // Absolute, in the caller's timestamp domain. Null needs no timed redraw.
    next_redraw_ns: ?u64,
};

pub const TooltipStyle = struct {
    background: res.PremultipliedColor,
    text: widgets.LabelStyle,
    padding: f32 = 6,
    gap: f32 = 12,
};

pub fn updateTooltip(state: *TooltipState, interaction: input.Interaction, now_ns: u64) TooltipTiming {
    if (!interaction.hovered or interaction.capture != null or interaction.capture_began != null) {
        state.since_ns = null;
        return .{ .visible = false, .next_redraw_ns = null };
    }
    if (state.since_ns == null or now_ns < state.since_ns.?) state.since_ns = now_ns;
    const due = state.since_ns.? +| tooltip_delay_ns;
    const visible = now_ns >= due;
    return .{ .visible = visible, .next_redraw_ns = if (visible) null else due };
}

pub fn tooltipRect(anchor: types.Point, size: types.LogicalSize, window: res.Rect, gap: f32) widgets.Error!res.Rect {
    if (!window.isValid() or !size.isValid() or !std.math.isFinite(anchor.x) or !std.math.isFinite(anchor.y) or !std.math.isFinite(gap) or gap < 0)
        return error.InvalidGeometry;
    const width = @min(size.width, window.width);
    const height = @min(size.height, window.height);
    const below = anchor.y + gap;
    const y = if (below + height <= window.y + window.height) below else anchor.y - gap - height;
    return .{
        .x = std.math.clamp(anchor.x + gap, window.x, window.x + window.width - width),
        .y = std.math.clamp(y, window.y, window.y + window.height - height),
        .width = width,
        .height = height,
    };
}

// Append in the overlay tail, under the window clip; oversized labels clip to
// the clamped box rather than escaping the window or allocating a wrapped run.
pub fn drawTooltip(canvas: *Canvas, rect: res.Rect, style: TooltipStyle, label: widgets.Label, image: res.ImageHandle) widgets.Error!void {
    if (!rect.isValid() or !std.math.isFinite(style.padding) or style.padding < 0) return error.InvalidGeometry;
    const mark = canvas.checkpoint();
    errdefer canvas.restore(mark);
    try canvas.addQuad(rect, .{}, style.background, image);
    const pad = @min(style.padding, @min(rect.width, rect.height) * 0.5);
    const inner: res.Rect = .{ .x = rect.x + pad, .y = rect.y + pad, .width = rect.width - pad * 2, .height = rect.height - pad * 2 };
    try canvas.pushClip(inner);
    defer canvas.popClip();
    try widgets.drawLabel(canvas, inner, style.text, label, true);
}
