const std = @import("std");
const Io = std.Io;
const Connection = @import("connection.zig").Connection;
const Server = @import("server.zig").Server;
const protocol = @import("protocol.zig");

/// The local player's seat at a table, plus the server itself when this machine is hosting.
pub const Session = struct {
    gpa: std.mem.Allocator,
    io: Io,
    server: ?*Server = null,
    connection: ?*Connection = null,
    dialing: Io.Group = .init,
    dialed: ?Io.net.Stream = null,
    dial_state: std.atomic.Value(enum(u8) { idle, dialing, connected, failed }) = .init(.idle),
    hello: protocol.ClientMessage = undefined,
    name: [protocol.max_name]u8 = undefined,
    latest: ?std.json.Parsed(protocol.ServerMessage) = null,
    revision: u32 = 0,
    problem: ?[]const u8 = null,

    pub fn host(session: *Session, name: []const u8, avatar: u8, public: bool, npc_count: u8) !void {
        session.close();
        const server = try Server.create(session.gpa, session.io, public, npc_count);
        session.server = server;
        try session.dial(.{ .ip4 = .loopback(server.port) }, name, avatar);
    }

    pub fn join(session: *Session, name: []const u8, avatar: u8, text: []const u8) !void {
        session.close();
        var address = Io.net.IpAddress.parseLiteral(text) catch try Io.net.IpAddress.parse(text, 0);
        if (address.getPort() == 0) address.setPort(protocol.default_port);
        try session.dial(address, name, avatar);
    }

    fn dial(session: *Session, address: Io.net.IpAddress, name: []const u8, avatar: u8) !void {
        const length = @min(name.len, session.name.len);
        @memcpy(session.name[0..length], name[0..length]);
        session.hello = .{ .hello = .{
            .version = protocol.version,
            .name = session.name[0..length],
            .avatar = avatar,
            .host_key = if (session.server) |server| server.host_key else 0,
        } };
        session.dial_state.store(.dialing, .release);
        try session.dialing.concurrent(session.io, dialTask, .{ session, address });
    }

    fn dialTask(session: *Session, address: Io.net.IpAddress) Io.Cancelable!void {
        session.dialed = address.connect(session.io, .{ .mode = .stream }) catch |err| {
            session.dial_state.store(.failed, .release);
            return if (err == error.Canceled) error.Canceled;
        };
        session.dial_state.store(.connected, .release);
    }

    pub fn send(session: *Session, message: protocol.ClientMessage) void {
        if (session.connection) |connection| connection.send(message);
    }

    pub fn update(session: *Session) !void {
        if (session.server) |server| try server.update();
        switch (session.dial_state.load(.acquire)) {
            .connected => {
                const stream = session.dialed.?;
                session.dialed = null;
                session.dial_state.store(.idle, .release);
                session.connection = Connection.create(session.gpa, session.io, stream) catch {
                    session.problem = "Couldn't open the connection.";
                    return;
                };
                session.send(session.hello);
            },
            .failed => {
                session.dial_state.store(.idle, .release);
                session.problem = "Couldn't reach that host.";
            },
            .idle, .dialing => {},
        }

        const connection = session.connection orelse return;
        while (connection.receive()) |line| {
            defer session.gpa.free(line);
            const parsed = std.json.parseFromSlice(protocol.ServerMessage, session.gpa, line, .{ .allocate = .alloc_always }) catch {
                session.problem = "The host sent something unreadable.";
                return;
            };
            if (session.latest) |old| old.deinit();
            session.latest = parsed;
            session.revision +%= 1;
            if (parsed.value == .rejected) session.problem = switch (parsed.value.rejected) {
                .wrong_version => "The host is running a different version.",
                .already_started => "That game has already started.",
                .table_full => "That table is full.",
                .host_not_ready => "The host isn't ready yet.",
            };
        }
        if (!connection.alive.load(.acquire) and session.problem == null) session.problem = "Lost connection to the host.";
    }

    pub fn close(session: *Session) void {
        session.dialing.cancel(session.io);
        if (session.dialed) |stream| stream.close(session.io);
        if (session.connection) |connection| connection.destroy();
        if (session.server) |server| server.destroy();
        if (session.latest) |latest| latest.deinit();
        session.* = .{ .gpa = session.gpa, .io = session.io };
    }
};
