const std = @import("std");
const Io = std.Io;

pub const max_line = 64 * 1024;

/// A TCP stream carrying one JSON message per line. Reading and writing happen in
/// background tasks so that neither `send` nor `receive` ever blocks the frame loop.
pub const Connection = struct {
    gpa: std.mem.Allocator,
    io: Io,
    stream: Io.net.Stream,
    inbox: Io.Queue([]u8),
    outbox: Io.Queue([]u8),
    inbox_buffer: [64][]u8 = undefined,
    outbox_buffer: [64][]u8 = undefined,
    tasks: Io.Group = .init,
    alive: std.atomic.Value(bool) = .init(true),

    pub fn create(gpa: std.mem.Allocator, io: Io, stream: Io.net.Stream) !*Connection {
        const c = try gpa.create(Connection);
        c.* = .{ .gpa = gpa, .io = io, .stream = stream, .inbox = undefined, .outbox = undefined };
        c.inbox = .init(&c.inbox_buffer);
        c.outbox = .init(&c.outbox_buffer);
        errdefer c.destroy();
        try c.tasks.concurrent(io, readLoop, .{c});
        try c.tasks.concurrent(io, writeLoop, .{c});
        return c;
    }

    pub fn destroy(c: *Connection) void {
        c.stream.shutdown(c.io, .both) catch {};
        c.tasks.cancel(c.io);
        c.stream.close(c.io);
        for ([_]*Io.Queue([]u8){ &c.inbox, &c.outbox }) |queue| {
            var line: [1][]u8 = undefined;
            while ((queue.getUncancelable(c.io, &line, 0) catch 0) == 1) c.gpa.free(line[0]);
        }
        c.gpa.destroy(c);
    }

    pub fn send(c: *Connection, message: anytype) void {
        const json = std.json.Stringify.valueAlloc(c.gpa, message, .{}) catch return;
        const sent = c.outbox.putUncancelable(c.io, &.{json}, 0) catch 0;
        if (sent == 0) {
            c.gpa.free(json);
            c.alive.store(false, .release);
        }
    }

    /// The caller owns the returned line.
    pub fn receive(c: *Connection) ?[]u8 {
        var line: [1][]u8 = undefined;
        const count = c.inbox.getUncancelable(c.io, &line, 0) catch return null;
        return if (count == 1) line[0] else null;
    }

    fn readLoop(c: *Connection) Io.Cancelable!void {
        defer c.alive.store(false, .release);
        const buffer = c.gpa.alloc(u8, max_line) catch return;
        defer c.gpa.free(buffer);
        var reader = c.stream.reader(c.io, buffer);
        while (true) {
            const line = (reader.interface.takeDelimiter('\n') catch return) orelse return;
            const copy = c.gpa.dupe(u8, line) catch return;
            c.inbox.putOne(c.io, copy) catch {
                c.gpa.free(copy);
                return;
            };
        }
    }

    fn writeLoop(c: *Connection) Io.Cancelable!void {
        defer c.alive.store(false, .release);
        var buffer: [4096]u8 = undefined;
        var writer = c.stream.writer(c.io, &buffer);
        while (true) {
            const line = c.outbox.getOne(c.io) catch return;
            defer c.gpa.free(line);
            writer.interface.writeAll(line) catch return;
            writer.interface.writeByte('\n') catch return;
            writer.interface.flush() catch return;
        }
    }
};
