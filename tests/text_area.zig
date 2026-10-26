const std = @import("std");
const ui = @import("lenore-imui");
const t = std.testing;

const Fixture = struct {
    buffer: [4096]u8 = undefined,
    starts: [4097]usize = undefined,
    scratch: [8192]u8 = undefined,
    history_bytes: [8][8192]u8 = undefined,
    history: [8]ui.UndoEntry = undefined,
    state: ui.TextAreaState = undefined,

    fn init(self: *Fixture, bytes: []const u8) !void {
        @memcpy(self.buffer[0..bytes.len], bytes);
        for (&self.history, &self.history_bytes) |*entry, *storage| entry.* = .{ .bytes = storage };
        self.state = try .init(bytes, &self.starts, &self.scratch, &self.history);
    }
    fn insert(self: *Fixture, bytes: []const u8) !bool {
        return ui.applyAreaEdits(&self.buffer, &self.state, &.{.{ .insert = bytes }}, true);
    }
    fn key(self: *Fixture, key_: ui.Key, shift: bool, control: bool) !void {
        _ = try ui.applyAreaEdits(&self.buffer, &self.state, &.{.{ .key = .{ .key = key_, .shift = shift, .control = control } }}, true);
    }
    fn expect(self: *Fixture, bytes: []const u8) !void {
        try t.expectEqualStrings(bytes, self.buffer[0..self.state.len]);
        var n: usize = 1;
        try t.expectEqual(@as(usize, 0), self.starts[0]);
        for (self.buffer[0..self.state.len], 0..) |b, i| if (b == '\n') {
            try t.expectEqual(i + 1, self.starts[n]);
            n += 1;
        };
        try t.expectEqual(n, self.state.line_count);
    }
};

test "insert delete across lines and selection replacement" {
    var f: Fixture = .{};
    try f.init("ab\ncd\nef");
    f.state.caret = 1;
    f.state.anchor = 7;
    try t.expect(try f.insert("X\nY"));
    try f.expect("aX\nYf");
    try f.key(.backspace, false, false);
    try f.key(.backspace, false, false);
    try f.expect("aXf");
    try f.key(.delete, false, false);
    try f.expect("aX");
}

test "newline carries leading spaces and tabs" {
    var f: Fixture = .{};
    try f.init("  \tfoo");
    f.state.caret = f.state.len;
    f.state.anchor = f.state.caret;
    try f.key(.enter, false, false);
    try f.expect("  \tfoo\n  \t");
}

test "newline inside the indentation copies only the part before the caret" {
    var f: Fixture = .{};
    try f.init("    foo");
    f.state.caret = 1;
    f.state.anchor = 1;
    try f.key(.enter, false, false);
    try f.expect(" \n    foo");
}

test "desired character column survives short UTF-8 lines and home end" {
    var f: Fixture = .{};
    try f.init("aébc\nx\nαβγδε");
    f.state.caret = 5;
    f.state.anchor = 5;
    try f.key(.down, false, false);
    try t.expectEqual(@as(usize, 7), f.state.caret);
    try f.key(.down, false, false);
    try t.expectEqual(@as(usize, 16), f.state.caret);
    try f.key(.up, false, false);
    try f.key(.up, false, false);
    try t.expectEqual(@as(usize, 5), f.state.caret);
    try f.key(.home, false, false);
    try t.expectEqual(@as(usize, 0), f.state.caret);
    try f.key(.end, false, false);
    try t.expectEqual(@as(usize, 5), f.state.caret);
    try f.key(.end, true, true);
    try t.expectEqual(f.state.len, f.state.caret);
    try t.expectEqual(@as(usize, 5), f.state.anchor);
    try f.key(.home, false, true);
    try t.expectEqual(@as(usize, 0), f.state.caret);
}

test "tab and shift tab on selected lines are single undo steps" {
    var f: Fixture = .{};
    try f.init("aa\nbb\ncc");
    f.state.anchor = 0;
    f.state.caret = 6;
    try f.key(.tab, false, false);
    try f.expect("  aa\n  bb\ncc");
    try t.expect(try f.state.undo(&f.buffer));
    try f.expect("aa\nbb\ncc");
    try t.expectEqual(@as(usize, 6), f.state.caret);
    try t.expect(try f.state.redo(&f.buffer));
    f.state.selectAll();
    try f.key(.tab, true, false);
    try f.expect("aa\nbb\ncc");
    try t.expect(try f.state.undo(&f.buffer));
    try f.expect("  aa\n  bb\ncc");
}

test "UTF-8 boundaries and shared word movement" {
    var f: Fixture = .{};
    try f.init("é🙂 word");
    try f.key(.right, false, false);
    try t.expectEqual(@as(usize, 2), f.state.caret);
    try f.key(.delete, false, false);
    try f.expect("é word");
    try f.key(.backspace, false, false);
    try f.expect(" word");
    try f.key(.right, false, true);
    try t.expectEqual(@as(usize, 1), f.state.caret);
    try f.key(.right, false, true);
    try t.expectEqual(f.state.len, f.state.caret);
    try t.expectError(error.InvalidUtf8, f.insert("\xff"));
}

test "typing coalesces undo redo restores both selection endpoints" {
    var f: Fixture = .{};
    try f.init("");
    _ = try f.insert("a");
    _ = try f.insert("é");
    _ = try f.insert("bc");
    try t.expectEqual(@as(usize, 1), f.state.history_count);
    try t.expect(try f.state.undo(&f.buffer));
    try f.expect("");
    try t.expect(!try f.state.undo(&f.buffer));
    try t.expect(try f.state.redo(&f.buffer));
    try f.expect("aébc");
    try t.expectEqual(@as(usize, 5), f.state.caret);
    f.state.caret = 1;
    f.state.anchor = 5;
    _ = try f.insert("X");
    try t.expect(try f.state.undo(&f.buffer));
    try f.expect("aébc");
    try t.expectEqual(@as(usize, 1), f.state.caret);
    try t.expectEqual(@as(usize, 5), f.state.anchor);
    f.state.breakUndoGroup();
    _ = try f.insert("Q");
    try t.expect(!try f.state.redo(&f.buffer));
}

test "capacity refusal preserves buffer index and history" {
    var f: Fixture = .{};
    try f.init("abc");
    f.state.caret = 3;
    f.state.anchor = 3;
    try t.expect(!try ui.applyAreaEdits(f.buffer[0..3], &f.state, &.{.{ .insert = "é" }}, true));
    try f.expect("abc");
    try t.expectEqual(@as(usize, 0), f.state.history_count);
    f.state.line_starts = f.starts[0..1];
    try t.expectError(error.LineCapacityExceeded, f.insert("\n"));
    try f.expect("abc");
    f.state.history[0].bytes = f.history_bytes[0][0..0];
    try t.expectError(error.HistoryCapacityExceeded, f.insert("x"));
    try f.expect("abc");
}

test "seeded edits maintain incremental index and undo exact bytes" {
    var f: Fixture = .{};
    try f.init("é\nhello\n");
    var seed: u64 = 0x9b12d8;
    for (0..4000) |_| {
        seed = seed *% 6364136223846793005 +% 1442695040888963407;
        var p: usize = @intCast(seed % (f.state.len + 1));
        while (p < f.state.len and f.buffer[p] & 0xc0 == 0x80) p -= 1;
        f.state.caret = p;
        f.state.anchor = p;
        f.state.breakUndoGroup();
        var before: [4096]u8 = undefined;
        const n = f.state.len;
        @memcpy(before[0..n], f.buffer[0..n]);
        switch ((seed >> 32) % 5) {
            0 => {
                _ = try f.insert("é\n");
            },
            1 => {
                _ = try f.insert("x");
            },
            2 => try f.key(.delete, false, false),
            3 => try f.key(.backspace, false, true),
            else => try f.key(.enter, false, false),
        }
        var after: [4096]u8 = undefined;
        const m = f.state.len;
        @memcpy(after[0..m], f.buffer[0..m]);
        try f.expect(after[0..m]);
        if (!std.mem.eql(u8, before[0..n], after[0..m])) {
            try t.expect(try f.state.undo(&f.buffer));
            try f.expect(before[0..n]);
            try t.expectEqual(p, f.state.caret);
            try t.expectEqual(p, f.state.anchor);
            try t.expect(try f.state.redo(&f.buffer));
            try f.expect(after[0..m]);
        }
        try t.expect(std.unicode.utf8ValidateSlice(f.buffer[0..f.state.len]));
    }
}

test "history budgets split typing groups evict oldest and refuse atomically" {
    var f: Fixture = .{};
    try f.init("");
    f.state.history = f.history[0..2];
    for (f.state.history) |*entry| entry.bytes = entry.bytes[0..2];
    _ = try f.insert("a");
    _ = try f.insert("b");
    _ = try f.insert("c");
    _ = try f.insert("d");
    _ = try f.insert("e");
    try f.expect("abcde");
    try t.expectEqual(@as(usize, 2), f.state.history_count);
    try t.expect(try f.state.undo(&f.buffer));
    try f.expect("abcd");
    try t.expect(try f.state.undo(&f.buffer));
    try f.expect("ab");
    try t.expect(!try f.state.undo(&f.buffer));
    try t.expect(try f.state.redo(&f.buffer));
    try t.expect(try f.state.redo(&f.buffer));
    f.state.selectAll();
    try t.expectError(error.HistoryCapacityExceeded, f.insert("X"));
    try f.expect("abcde");
    try t.expectEqual(@as(usize, 0), f.state.anchor);
    try t.expectEqual(@as(usize, 5), f.state.caret);
}

test "unindent at a caret preserves its column and undo restores desired column" {
    var f: Fixture = .{};
    try f.init("  abc\n  def");
    f.state.caret = 4;
    f.state.anchor = 4;
    f.state.desired_column = 8;
    try f.key(.tab, true, false);
    try f.expect("abc\n  def");
    try t.expectEqual(@as(usize, 2), f.state.caret);
    try t.expect(try f.state.undo(&f.buffer));
    try f.expect("  abc\n  def");
    try t.expectEqual(@as(?usize, 8), f.state.desired_column);
}
