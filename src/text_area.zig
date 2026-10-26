const std = @import("std");
const input = @import("input.zig");
const widgets = @import("widgets.zig");
const res = @import("lenore-resources");
const canvas_mod = @import("canvas.zig");
const text = @import("text.zig");

pub const Error = widgets.Error || error{ BufferCapacityExceeded, InvalidUtf8, LineCapacityExceeded, HistoryCapacityExceeded, ScratchCapacityExceeded };

pub const Position = struct {
    caret: usize,
    anchor: usize,
    desired_column: ?usize,
};

// Each slot borrows its byte budget. Eviction rotates slots, keeping their
// storage attached; a large edit is refused before changing text or history.
pub const UndoEntry = struct {
    bytes: []u8,
    start: usize = 0,
    removed: usize = 0,
    added: usize = 0,
    before: Position = undefined,
    after: Position = undefined,
};

pub const TextAreaState = struct {
    len: usize,
    caret: usize = 0,
    anchor: usize = 0,
    scroll_x: f32 = 0,
    scroll_y: f32 = 0,
    desired_column: ?usize = null,
    line_starts: []usize,
    line_count: usize,
    scratch: []u8,
    history: []UndoEntry,
    history_count: usize = 0,
    history_cursor: usize = 0,
    coalescing: bool = false,

    // Storage slices are disjoint and outlive state, including every slot's
    // bytes. Inserted bytes must not alias the document or history storage.
    // Initialise once after loading text. Subsequent writes go through edits;
    // directly changing the buffer invalidates its index and history.
    pub fn init(bytes: []const u8, starts: []usize, scratch: []u8, history: []UndoEntry) Error!TextAreaState {
        if (!std.unicode.utf8ValidateSlice(bytes)) return error.InvalidUtf8;
        const count = 1 + std.mem.count(u8, bytes, "\n");
        if (count > starts.len) return error.LineCapacityExceeded;
        starts[0] = 0;
        var n: usize = 1;
        for (bytes, 0..) |b, i| if (b == '\n') {
            starts[n] = i + 1;
            n += 1;
        };
        return .{ .len = bytes.len, .line_starts = starts, .line_count = count, .scratch = scratch, .history = history };
    }

    pub fn selection(self: TextAreaState) struct { usize, usize } {
        return .{ @min(self.caret, self.anchor), @max(self.caret, self.anchor) };
    }

    pub fn lineAt(self: TextAreaState, offset: usize) usize {
        var lo: usize = 0;
        var hi = self.line_count;
        while (lo + 1 < hi) {
            const mid = lo + (hi - lo) / 2;
            if (self.line_starts[mid] <= offset) lo = mid else hi = mid;
        }
        return lo;
    }

    pub fn lineEnd(self: TextAreaState, line: usize) usize {
        return if (line + 1 < self.line_count) self.line_starts[line + 1] - 1 else self.len;
    }

    fn position(self: TextAreaState) Position {
        return .{ .caret = self.caret, .anchor = self.anchor, .desired_column = self.desired_column };
    }

    fn restorePosition(self: *TextAreaState, p: Position) void {
        self.caret = p.caret;
        self.anchor = p.anchor;
        self.desired_column = p.desired_column;
    }

    pub fn breakUndoGroup(self: *TextAreaState) void {
        self.coalescing = false;
    }

    pub fn selectAll(self: *TextAreaState) void {
        self.anchor = 0;
        self.caret = self.len;
        self.desired_column = null;
        self.breakUndoGroup();
    }

    pub fn undo(self: *TextAreaState, buffer: []u8) Error!bool {
        try validate(buffer, self.*);
        self.breakUndoGroup();
        if (self.history_cursor == 0) return false;
        const entry = self.history[self.history_cursor - 1];
        try self.checkReplace(buffer, entry.start, entry.start + entry.added, entry.bytes[0..entry.removed]);
        self.replaceRaw(buffer, entry.start, entry.start + entry.added, entry.bytes[0..entry.removed]);
        self.restorePosition(entry.before);
        self.history_cursor -= 1;
        return true;
    }

    pub fn redo(self: *TextAreaState, buffer: []u8) Error!bool {
        try validate(buffer, self.*);
        self.breakUndoGroup();
        if (self.history_cursor == self.history_count) return false;
        const entry = self.history[self.history_cursor];
        const added = entry.bytes[entry.removed..][0..entry.added];
        try self.checkReplace(buffer, entry.start, entry.start + entry.removed, added);
        self.replaceRaw(buffer, entry.start, entry.start + entry.removed, added);
        self.restorePosition(entry.after);
        self.history_cursor += 1;
        return true;
    }

    fn checkReplace(self: TextAreaState, buffer: []u8, start: usize, end: usize, bytes: []const u8) Error!void {
        if (bytes.len > buffer.len - (self.len - (end - start))) return error.BufferCapacityExceeded;
        const removed_lines = self.lineAt(end) - self.lineAt(start);
        const added_lines = std.mem.count(u8, bytes, "\n");
        if (self.line_count - removed_lines + added_lines > self.line_starts.len) return error.LineCapacityExceeded;
    }

    // Only the inserted bytes are scanned. Existing starts after the replaced
    // interval are shifted in place; the unchanged prefix is never visited.
    fn replaceRaw(self: *TextAreaState, buffer: []u8, start: usize, end: usize, bytes: []const u8) void {
        const first = self.lineAt(start) + 1;
        const last = self.lineAt(end) + 1;
        const added = std.mem.count(u8, bytes, "\n");
        const tail = self.line_count - last;
        @memmove(self.line_starts[first + added ..][0..tail], self.line_starts[last..][0..tail]);
        for (self.line_starts[first + added ..][0..tail]) |*offset| offset.* = offset.* - (end - start) + bytes.len;
        var n = first;
        for (bytes, 0..) |b, i| if (b == '\n') {
            self.line_starts[n] = start + i + 1;
            n += 1;
        };
        self.line_count = self.line_count - (last - first) + added;
        @memmove(buffer[start + bytes.len ..][0 .. self.len - end], buffer[end..self.len]);
        @memcpy(buffer[start..][0..bytes.len], bytes);
        self.len = self.len - (end - start) + bytes.len;
    }

    fn replace(self: *TextAreaState, buffer: []u8, start: usize, end: usize, bytes: []const u8, typing: bool) Error!bool {
        if (!std.unicode.utf8ValidateSlice(bytes)) return error.InvalidUtf8;
        if (bytes.len > buffer.len - (self.len - (end - start))) return false;
        if (start == end and bytes.len == 0) return false;
        try self.checkReplace(buffer, start, end, bytes);
        var merge = typing and self.coalescing and self.history_cursor > 0 and self.history_cursor == self.history_count and start == end and blk: {
            const prev = self.history[self.history_cursor - 1];
            break :blk prev.removed == 0 and prev.start + prev.added == start and prev.after.caret == self.caret and prev.after.anchor == self.anchor;
        };
        if (merge and bytes.len > self.history[self.history_cursor - 1].bytes.len - self.history[self.history_cursor - 1].added) merge = false;
        if (self.history.len == 0) return error.HistoryCapacityExceeded;
        const slot = if (merge) self.history_cursor - 1 else @min(self.history_cursor, self.history.len - 1);
        const required = if (merge) self.history[slot].added + bytes.len else end - start + bytes.len;
        // On eviction the first slot becomes the last, including its budget.
        const budget = if (!merge and self.history_cursor == self.history.len) self.history[0].bytes.len else self.history[slot].bytes.len;
        if (required > budget) return error.HistoryCapacityExceeded;
        if (!merge and self.history_cursor == self.history.len) {
            const oldest = self.history[0];
            @memmove(self.history[0 .. self.history.len - 1], self.history[1..]);
            self.history[self.history.len - 1] = oldest;
            self.history_cursor -= 1;
        }
        const index = if (merge) self.history_cursor - 1 else self.history_cursor;
        const entry = &self.history[index];
        if (merge) {
            @memcpy(entry.bytes[entry.added..][0..bytes.len], bytes);
            entry.added += bytes.len;
        } else {
            entry.start = start;
            entry.removed = end - start;
            entry.added = bytes.len;
            entry.before = self.position();
            @memcpy(entry.bytes[0..entry.removed], buffer[start..end]);
            @memcpy(entry.bytes[entry.removed..][0..bytes.len], bytes);
        }
        self.replaceRaw(buffer, start, end, bytes);
        self.caret = start + bytes.len;
        self.anchor = self.caret;
        self.desired_column = null;
        entry.after = self.position();
        if (!merge) self.history_cursor += 1;
        self.history_count = self.history_cursor;
        self.coalescing = typing;
        return true;
    }
};

fn validate(buffer: []const u8, state: TextAreaState) Error!void {
    try widgets.validateState(buffer, .{ .len = state.len, .caret = state.caret, .anchor = state.anchor, .scroll = state.scroll_x });
    if (state.line_count == 0 or state.line_count > state.line_starts.len or !std.math.isFinite(state.scroll_y)) return error.InvalidTextState;
}

fn column(bytes: []const u8, start: usize, end: usize) usize {
    var p = start;
    var n: usize = 0;
    while (p < end) : (n += 1) p = widgets.charRight(bytes, p);
    return n;
}

fn atColumn(bytes: []const u8, start: usize, end: usize, col: usize) usize {
    var p = start;
    var n: usize = 0;
    while (p < end and n < col) : (n += 1) p = widgets.charRight(bytes, p);
    return p;
}

pub fn applyAreaEdits(buffer: []u8, state: *TextAreaState, edits: []const input.Edit, enabled: bool) Error!bool {
    try validate(buffer, state.*);
    if (!enabled) return false;
    var changed = false;
    for (edits) |edit| {
        const start, const end = state.selection();
        switch (edit) {
            .insert => |bytes| changed = try state.replace(buffer, start, end, bytes, start == end and std.mem.indexOfScalar(u8, bytes, '\n') == null) or changed,
            .key => |key| {
                state.breakUndoGroup();
                const line = state.lineAt(state.caret);
                switch (key.key) {
                    .enter => {
                        const from = state.line_starts[state.lineAt(start)];
                        // Whitespace after the caret stays on the new line, so
                        // only the part before it is copied.
                        var indent = from;
                        while (indent < start and (buffer[indent] == ' ' or buffer[indent] == '\t')) indent += 1;
                        const n = indent - from;
                        if (n + 1 > state.scratch.len) return error.ScratchCapacityExceeded;
                        state.scratch[0] = '\n';
                        @memcpy(state.scratch[1..][0..n], buffer[from..indent]);
                        changed = try state.replace(buffer, start, end, state.scratch[0 .. n + 1], false) or changed;
                    },
                    .tab => {
                        if (!key.shift and start == end) {
                            changed = try state.replace(buffer, start, end, "  ", false) or changed;
                        } else {
                            const first = state.lineAt(start);
                            const last = state.lineAt(if (end > start and buffer[end - 1] == '\n') end - 1 else end);
                            const a = state.line_starts[first];
                            const b = state.lineEnd(last);
                            const extra = if (key.shift) 0 else (last - first + 1) * 2;
                            if (b - a + extra > state.scratch.len) return error.ScratchCapacityExceeded;
                            var n: usize = 0;
                            var removed: usize = 0;
                            for (first..last + 1) |l| {
                                const left = state.line_starts[l];
                                const right = state.lineEnd(l);
                                var skip: usize = 0;
                                if (key.shift) {
                                    while (skip < 2 and left + skip < right and buffer[left + skip] == ' ') skip += 1;
                                    removed += skip;
                                } else {
                                    @memcpy(state.scratch[n..][0..2], "  ");
                                    n += 2;
                                }
                                @memcpy(state.scratch[n..][0 .. right - left - skip], buffer[left + skip .. right]);
                                n += right - left - skip;
                                if (l != last) {
                                    state.scratch[n] = '\n';
                                    n += 1;
                                }
                            }
                            if (!key.shift or removed != 0) {
                                const before = state.position();
                                if (try state.replace(buffer, a, b, state.scratch[0..n], false)) {
                                    // Keep the affected lines selected so another tab or
                                    // shift-tab acts on the same block.
                                    if (start != end) {
                                        state.anchor = if (before.anchor <= before.caret) a else a + n;
                                        state.caret = if (before.anchor <= before.caret) a + n else a;
                                    } else {
                                        state.caret = before.caret - @min(before.caret - a, removed);
                                        state.anchor = state.caret;
                                    }
                                    state.history[state.history_cursor - 1].after = state.position();
                                    changed = true;
                                }
                            }
                        }
                    },
                    .up, .down => {
                        const desired = state.desired_column orelse column(buffer[0..state.len], state.line_starts[line], state.caret);
                        const target = if (key.key == .up) line -| 1 else @min(line + 1, state.line_count - 1);
                        state.caret = atColumn(buffer[0..state.len], state.line_starts[target], state.lineEnd(target), desired);
                        if (!key.shift) state.anchor = state.caret;
                        state.desired_column = desired;
                    },
                    .home, .end => {
                        state.caret = if (key.key == .home) (if (key.control) 0 else state.line_starts[line]) else (if (key.control) state.len else state.lineEnd(line));
                        if (!key.shift) state.anchor = state.caret;
                        state.desired_column = null;
                    },
                    .left, .right, .backspace, .delete => {
                        var field: widgets.TextFieldState = .{ .len = state.len, .caret = state.caret, .anchor = state.anchor };
                        if (key.key == .backspace or key.key == .delete) {
                            // Navigation through the single-line arithmetic chooses the
                            // same UTF-8 and word boundaries for both widgets.
                            if (start == end) {
                                var motion = key;
                                motion.key = if (key.key == .backspace) .left else .right;
                                motion.shift = true;
                                _ = try widgets.applyEdits(buffer, &field, &.{.{ .key = motion }}, true);
                            }
                            const a, const b = field.selection();
                            changed = try state.replace(buffer, a, b, "", false) or changed;
                        } else {
                            _ = try widgets.applyEdits(buffer, &field, &.{edit}, true);
                            state.caret = field.caret;
                            state.anchor = field.anchor;
                            state.desired_column = null;
                        }
                    },
                    .space, .escape => {},
                }
            },
        }
    }
    return changed;
}

pub const TextAreaStyle = struct {
    field: widgets.TextFieldStyle,
    line_height: f32,
    cell_width: f32,
    gutter_width: f32 = 48,
    gutter_text: res.PremultipliedColor,
};

pub const ColourSpan = struct {
    start: usize,
    end: usize,
    colour: res.PremultipliedColor,
};

// Runs use clusters relative to their own line. The number is shaped by the
// caller as well; imui never acquires a dependency on a font library.
pub const AreaLine = struct {
    index: usize,
    label: widgets.Label,
    number: widgets.Label,
};

pub const LineRange = struct { start: usize, end: usize };

pub fn areaContentRect(rect: res.Rect, style: TextAreaStyle) res.Rect {
    const pad = @min(style.field.padding, @min(rect.width, rect.height) * 0.5);
    const gutter = @min(style.gutter_width, rect.width - 2 * pad);
    return .{ .x = rect.x + pad + gutter, .y = rect.y + pad, .width = @max(0, rect.width - 2 * pad - gutter), .height = @max(0, rect.height - 2 * pad) };
}

fn validateStyle(rect: res.Rect, style: TextAreaStyle) Error!void {
    if (!rect.isValid() or !std.math.isFinite(style.line_height) or style.line_height <= 0 or
        !std.math.isFinite(style.cell_width) or style.cell_width <= 0 or
        !std.math.isFinite(style.gutter_width) or style.gutter_width < 0 or
        !std.math.isFinite(style.field.padding) or style.field.padding < 0 or
        !std.math.isFinite(style.field.caret_width) or style.field.caret_width < 0) return error.InvalidGeometry;
}

// Call after edits and before shaping. Only the returned half-open range is
// needed by drawing, including partially visible first and last lines.
pub fn areaVisibleLines(state: TextAreaState, rect: res.Rect, style: TextAreaStyle) Error!LineRange {
    try validateStyle(rect, style);
    if (!std.math.isFinite(state.scroll_y) or state.scroll_y < 0 or state.line_count == 0) return error.InvalidTextState;
    const inner = areaContentRect(rect, style);
    const first: usize = @intFromFloat(@min(@floor(state.scroll_y / style.line_height), @as(f32, @floatFromInt(state.line_count - 1))));
    const partial = state.scroll_y - @as(f32, @floatFromInt(first)) * style.line_height;
    const count: usize = if (inner.height == 0) 0 else @intFromFloat(@min(@ceil((inner.height + partial) / style.line_height), @as(f32, @floatFromInt(state.line_count))));
    return .{ .start = first, .end = @min(state.line_count, first + count) };
}

// Fixed cell placement is a caller contract: use a monospace face and supply
// its advance. Tabs already present in loaded text count as one cell; typing
// tab writes spaces. Wheel scrolling does not snap back to an idle caret.
pub fn updateAreaView(buffer: []const u8, state: *TextAreaState, rect: res.Rect, style: TextAreaStyle, interaction: input.Interaction, reveal_caret: bool) Error!void {
    try validate(buffer, state.*);
    try validateStyle(rect, style);
    const inner = areaContentRect(rect, style);
    const content_height = @as(f32, @floatFromInt(state.line_count)) * style.line_height;
    state.scroll_y = try widgets.scrollOffset(state.scroll_y, interaction.scroll.y, content_height, inner.height);
    state.scroll_x = @max(0, state.scroll_x + interaction.scroll.x);
    if (interaction.capture == .primary or interaction.capture_began == .primary) {
        if (interaction.pointer) |pointer| {
            const row: usize = @intFromFloat(@min(@max(0, @floor((pointer.y - inner.y + state.scroll_y) / style.line_height)), @as(f32, @floatFromInt(state.line_count - 1))));
            const col: usize = @intFromFloat(@min(@max(0, @floor((pointer.x - inner.x + state.scroll_x) / style.cell_width + 0.5)), @as(f32, @floatFromInt(state.len))));
            state.caret = atColumn(buffer[0..state.len], state.line_starts[row], state.lineEnd(row), col);
            if (interaction.capture_began == .primary and !interaction.shift) state.anchor = state.caret;
            state.desired_column = null;
            state.breakUndoGroup();
        }
    }
    if (reveal_caret or interaction.capture == .primary or interaction.capture_began == .primary) {
        const row = state.lineAt(state.caret);
        const y = @as(f32, @floatFromInt(row)) * style.line_height;
        state.scroll_y = @max(0, @min(state.scroll_y, y));
        if (y + style.line_height > state.scroll_y + inner.height) state.scroll_y = @max(0, y + style.line_height - inner.height);
        const x = @as(f32, @floatFromInt(column(buffer[0..state.len], state.line_starts[row], state.caret))) * style.cell_width;
        state.scroll_x = @max(0, @min(state.scroll_x, x));
        if (x + style.field.caret_width > state.scroll_x + inner.width) state.scroll_x = @max(0, x + style.field.caret_width - inner.width);
    }
}

pub fn drawTextArea(canvas: *canvas_mod.Canvas, rect: res.Rect, style: TextAreaStyle, state: TextAreaState, lines: []const AreaLine, spans: []const ColourSpan, interaction: input.Interaction, enabled: bool, image: res.ImageHandle) Error!void {
    try validateStyle(rect, style);
    const mark = canvas.checkpoint();
    errdefer canvas.restore(mark);
    try widgets.drawButton(canvas, rect, style.field.box, interaction, enabled, image);
    try drawTextAreaLines(canvas, rect, style, state, lines, spans, interaction, enabled, image);
}

// For a caller reusing one line's shaping scratch: draw the empty area once,
// then append one visible line at a time inside the caller's checkpoint.
pub fn drawTextAreaLines(canvas: *canvas_mod.Canvas, rect: res.Rect, style: TextAreaStyle, state: TextAreaState, lines: []const AreaLine, spans: []const ColourSpan, interaction: input.Interaction, enabled: bool, image: res.ImageHandle) Error!void {
    const visible = try areaVisibleLines(state, rect, style);
    const mark = canvas.checkpoint();
    errdefer canvas.restore(mark);
    const inner = areaContentRect(rect, style);
    if (inner.isEmpty()) return;
    const start, const end = state.selection();
    try canvas.pushClip(rect);
    defer canvas.popClip();
    for (lines) |line| {
        if (line.index < visible.start or line.index >= visible.end) continue;
        const y = inner.y + @as(f32, @floatFromInt(line.index)) * style.line_height - state.scroll_y;
        try text.addGlyphs(canvas, line.number.run, .{ .x = inner.x - style.gutter_width, .y = y + line.number.metrics.ascent }, style.gutter_text, line.number.atlas);
        try canvas.pushClip(inner);
        {
            defer canvas.popClip();
            const left = state.line_starts[line.index];
            const right = state.lineEnd(line.index);
            const pen: @import("types.zig").Point = .{ .x = inner.x - state.scroll_x, .y = y + line.label.metrics.ascent };
            if (end > left and start <= right and start != end) {
                const x0 = widgets.advanceTo(line.label.run, @min(right, @max(start, left)) - left);
                const x1 = if (end > right) line.label.advance + style.cell_width else widgets.advanceTo(line.label.run, end - left);
                try canvas.addQuad(.{ .x = pen.x + x0, .y = y, .width = @max(0, x1 - x0), .height = style.line_height }, .{}, style.field.selection, image);
            }
            const run = line.label.run;
            if (!run.isValid()) return error.InvalidGeometry;
            if (spans.len == 0 or !enabled) {
                try text.addGlyphs(canvas, run, pen, if (enabled) style.field.normal_text else style.field.disabled_text, line.label.atlas);
            } else {
                var glyph_pen = pen;
                for (run.glyphs, 0..) |glyph, i| {
                    var colour = style.field.normal_text;
                    for (spans) |span| {
                        if (left + glyph.cluster >= span.start and left + glyph.cluster < span.end) colour = span.colour;
                    }
                    const buckets = run.buckets.count();
                    try text.addGlyphs(canvas, .{ .glyphs = run.glyphs[i..][0..1], .placements = run.placements[i * buckets ..][0..buckets], .buckets = run.buckets }, glyph_pen, colour, line.label.atlas);
                    glyph_pen.x += glyph.x_advance;
                    glyph_pen.y -= glyph.y_advance;
                }
            }
            if (enabled and interaction.focused and state.lineAt(state.caret) == line.index) {
                try canvas.addQuad(.{ .x = pen.x + widgets.advanceTo(run, state.caret - left), .y = y, .width = style.field.caret_width, .height = style.line_height }, .{}, style.field.caret, image);
            }
        }
    }
}
