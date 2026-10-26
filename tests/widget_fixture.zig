const imui = @import("lenore-imui");
const res = @import("lenore-resources");

pub const window: res.Rect = .{ .x = 0, .y = 0, .width = 300, .height = 200 };
pub const button: res.Rect = .{ .x = 10, .y = 10, .width = 90, .height = 25 };
pub const key: imui.IdKey = .{ .string = "widget" };
pub const image: res.ImageHandle = @fromBackingInt(1);
pub const colour: res.PremultipliedColor = .{ .rgba = .{ 1, 1, 1, 1 } };
pub const box: imui.ButtonStyle = .{ .normal_fill = colour, .hovered_fill = colour, .held_fill = colour, .disabled_fill = colour, .border = colour };
pub const text_style: imui.LabelStyle = .{ .normal_text = colour, .disabled_text = colour };
pub const label: imui.Label = .{ .run = .empty, .metrics = .{ .ascent = 10, .descent = -2, .line_gap = 0 }, .advance = 0, .atlas = image };

pub fn press(x: f32, y: f32) imui.Event {
    return .{ .pointer_button = .{ .position = .{ .x = x, .y = y }, .button = .primary, .action = .press } };
}
pub fn release(x: f32, y: f32) imui.Event {
    return .{ .pointer_button = .{ .position = .{ .x = x, .y = y }, .button = .primary, .action = .release } };
}
pub fn stroke(k: imui.Key) imui.Event {
    return .{ .key = .{ .key = k, .action = .press } };
}

pub const Fixture = struct {
    regions: [16]imui.Region = undefined,
    interactions: [16]imui.Interaction = undefined,
    lookup: [32]imui.LookupSlot = undefined,
    edits: [32]imui.Edit = undefined,
    bytes: [32]u8 = undefined,
    scopes: [8]imui.Id = undefined,
    vertices: [256]res.Vertex2D = undefined,
    indices: [512]res.DrawIndex = undefined,
    commands: [32]res.DrawCommand = undefined,
    clips: [8]res.Rect = undefined,
    input: imui.InputContext = undefined,
    canvas: imui.Canvas = undefined,

    pub fn init(self: *Fixture) !imui.WidgetContext {
        self.input = try .initBuffers(&self.regions, &self.interactions, &self.lookup, &self.edits, &self.bytes);
        self.canvas = try .init(.{ .vertices = &self.vertices, .indices = &self.indices, .commands = &self.commands, .clips = &self.clips });
        return .init(&self.input, &self.canvas, &self.scopes, 123, image);
    }

    pub fn route(_: *Fixture, ui: *imui.WidgetContext, events: []const imui.Event) !void {
        try ui.beginRouting();
        for (events) |event| _ = try ui.routeEvent(event);
        try ui.finishRouting();
    }
};
