const std = @import("std");
const Io = std.Io;
const Connection = @import("connection.zig").Connection;
const protocol = @import("protocol.zig");
const npc = @import("../game/npc.zig");
const game = @import("../game/game.zig");
const Game = game.Game;

/// Long enough to read a card or watch a roll. Steps with nothing to look at go by faster.
const step_delay_ms = 1100;
const roll_delay_ms = 1600;
const raise_delay_ms = 550;
const quick_delay_ms = 300;
const npc_delay_ms = 500;
/// NPCs wait for the new phase to be announced before they act.
const phase_delay_ms = 1300;
const npc_retry_ms = 4000;
const response_timeout_ms = 15_000;
const turn_timeout_ms = 90_000;

const npc_names = [_][]const u8{ "Bluffy", "Chip", "Foldilocks", "Ante Em", "Sir Raise", "Wildcard" };

const Seat = struct {
    connection: *Connection,
    name: [protocol.max_name]u8 = undefined,
    name_len: usize = 0,
    avatar: u8 = 0,
    joined: bool = false,
};

/// Owns the only full copy of the game. Every player, including the host, talks to it over TCP.
pub const Server = struct {
    gpa: std.mem.Allocator,
    io: Io,
    listener: Io.net.Server,
    port: u16,
    host_key: u64,
    incoming: Io.Queue(Io.net.Stream),
    incoming_buffer: [8]Io.net.Stream = undefined,
    tasks: Io.Group = .init,
    prng: std.Random.DefaultCsprng,
    seats: std.ArrayList(Seat) = .empty,
    /// Maps each player in the running game to a connection. NPC seats are null.
    controllers: [game.max_players]?*Connection = @splat(null),
    npc_count: u8,
    game: ?*Game = null,
    changed_at: i64 = 0,
    ask_npcs_at: i64 = 0,
    deadline: ?i64 = null,

    pub fn create(gpa: std.mem.Allocator, io: Io, public: bool, npc_count: u8) !*Server {
        const address: Io.net.IpAddress = .{ .ip4 = if (public) .unspecified(protocol.default_port) else .loopback(0) };
        const s = try gpa.create(Server);
        errdefer gpa.destroy(s);
        var seed: [32]u8 = undefined;
        try io.randomSecure(&seed);
        const listener = try address.listen(io, .{ .reuse_address = true });
        s.* = .{
            .gpa = gpa,
            .io = io,
            .listener = listener,
            .port = listener.socket.address.getPort(),
            .host_key = undefined,
            .incoming = undefined,
            .prng = .init(seed),
            .npc_count = npc_count,
        };
        s.host_key = s.prng.random().int(u64) | 1;
        s.incoming = .init(&s.incoming_buffer);
        errdefer s.listener.deinit(io);
        try s.tasks.concurrent(io, acceptLoop, .{s});
        return s;
    }

    pub fn destroy(s: *Server) void {
        s.tasks.cancel(s.io);
        s.listener.deinit(s.io);
        var stream: [1]Io.net.Stream = undefined;
        while ((s.incoming.getUncancelable(s.io, &stream, 0) catch 0) == 1) stream[0].close(s.io);
        for (s.seats.items) |seat| seat.connection.destroy();
        s.seats.deinit(s.gpa);
        if (s.game) |running| running.destroy(s.gpa);
        s.gpa.destroy(s);
    }

    fn acceptLoop(s: *Server) Io.Cancelable!void {
        while (true) {
            const stream = s.listener.accept(s.io) catch |err| switch (err) {
                error.Canceled => return error.Canceled,
                else => {
                    try s.io.sleep(.fromMilliseconds(200), .awake);
                    continue;
                },
            };
            s.incoming.putOne(s.io, stream) catch return stream.close(s.io);
        }
    }

    pub fn update(s: *Server) !void {
        const now = Io.Timestamp.now(s.io, .awake).toMilliseconds();
        var changed = false;

        var stream: [1]Io.net.Stream = undefined;
        while ((s.incoming.getUncancelable(s.io, &stream, 0) catch 0) == 1) {
            if (s.seats.items.len >= game.max_players * 2) {
                stream[0].close(s.io);
                continue;
            }
            const connection = Connection.create(s.gpa, s.io, stream[0]) catch continue;
            try s.seats.append(s.gpa, .{ .connection = connection });
        }

        var i: usize = 0;
        while (i < s.seats.items.len) {
            const seat = &s.seats.items[i];
            while (seat.connection.receive()) |line| {
                defer s.gpa.free(line);
                const parsed = std.json.parseFromSlice(protocol.ClientMessage, s.gpa, line, .{}) catch {
                    seat.connection.alive.store(false, .release);
                    break;
                };
                defer parsed.deinit();
                changed = try s.handle(i, parsed.value) or changed;
            }
            if (seat.connection.alive.load(.acquire)) {
                i += 1;
                continue;
            }
            for (&s.controllers, 0..) |*controller, p| if (controller.* == seat.connection) {
                controller.* = null;
                const running = s.game orelse continue;
                running.players[p].npc = true;
                try running.say("{s} disconnected. An NPC takes over.", .{running.players[p].name});
            };
            seat.connection.destroy();
            _ = s.seats.orderedRemove(i);
            changed = true;
        }

        if (s.game) |running| {
            const phase = running.phase;
            changed = try s.advance(running, now) or changed;
            if (changed) {
                s.changed_at = now;
                const thinking = s.prng.random().intRangeAtMost(i64, npc_delay_ms, npc_delay_ms * 2);
                s.ask_npcs_at = now + switch (running.phase) {
                    .shop, .showdown, .game_over => quick_delay_ms,
                    else => if (running.phase != phase) phase_delay_ms else thinking,
                };
                s.deadline = null;
                var humans: usize = 0;
                for (s.controllers) |controller| humans += @intFromBool(controller != null);
                if (humans > 1 and running.phase != .game_over and !running.canStep())
                    s.deadline = now + @as(i64, if (running.waiting != 0) response_timeout_ms else turn_timeout_ms);
            }
        }
        if (changed) try s.broadcast(now);
    }

    fn handle(s: *Server, index: usize, message: protocol.ClientMessage) !bool {
        const seat = &s.seats.items[index];
        switch (message) {
            .hello => |hello| {
                if (seat.joined) return false;
                var joined: usize = 0;
                for (s.seats.items) |other| joined += @intFromBool(other.joined);
                const is_host = hello.host_key == s.host_key;
                const problem: ?protocol.Rejection = if (hello.version != protocol.version)
                    .wrong_version
                else if (s.game != null)
                    .already_started
                else if (joined >= game.max_players)
                    .table_full
                else if (joined == 0 and !is_host)
                    .host_not_ready
                else
                    null;
                if (problem) |reason| {
                    seat.connection.send(protocol.ServerMessage{ .rejected = reason });
                    return false;
                }
                for (hello.name) |char| {
                    if (seat.name_len == protocol.max_name) break;
                    if (!std.ascii.isPrint(char)) continue;
                    seat.name[seat.name_len] = char;
                    seat.name_len += 1;
                }
                if (seat.name_len == 0) {
                    @memcpy(seat.name[0..6], "Player");
                    seat.name_len = 6;
                }
                seat.avatar = hello.avatar % protocol.avatar_count;
                seat.joined = true;
                if (is_host) std.mem.swap(Seat, &s.seats.items[0], seat);
                s.npc_count = @min(s.npc_count, game.max_players - (joined + 1));
                return true;
            },
            .npcs => |count| {
                if (index != 0 or !seat.joined or s.game != null) return false;
                var joined: usize = 0;
                for (s.seats.items) |other| joined += @intFromBool(other.joined);
                s.npc_count = @intCast(@min(count, game.max_players - joined));
                return true;
            },
            .start => {
                if (index != 0 or !seat.joined or s.game != null) return false;
                var buffer: [game.max_players]Game.Seat = undefined;
                const seats = s.roster(&buffer);
                if (seats.len < 2) return false;
                var count: usize = 0;
                for (s.seats.items) |other| if (other.joined) {
                    s.controllers[count] = other.connection;
                    count += 1;
                };
                var seed: [32]u8 = undefined;
                try s.io.randomSecure(&seed);
                s.game = try Game.create(s.gpa, seed, seats);
                return true;
            },
            .action => |action| {
                const running = s.game orelse return false;
                for (s.controllers, 0..) |controller, p| if (controller == seat.connection) {
                    running.apply(@intCast(p), action) catch |err| switch (err) {
                        error.Illegal => return false,
                        else => return err,
                    };
                    return true;
                };
                return false;
            },
        }
    }

    /// Resolves one automatic step, NPC decision or timeout at a time so players can follow along.
    fn advance(s: *Server, running: *Game, now: i64) !bool {
        if (running.canStep()) {
            const delay: i64 = if (running.stack.last()) |top|
                (if (top.effect == .raise) raise_delay_ms else if (top.outcome != null) roll_delay_ms else step_delay_ms)
            else
                quick_delay_ms;
            if (now - s.changed_at < delay) return false;
            try running.step();
            return true;
        }
        const timed_out = if (s.deadline) |deadline| now >= deadline else false;
        if (now < s.ask_npcs_at and !timed_out) return false;
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        defer arena.deinit();
        for (running.players, 0..) |player, p| {
            const seat: u8 = @intCast(p);
            if (!player.npc and !timed_out) continue;
            const view = try running.view(arena.allocator(), seat);
            const action: ?game.Action = if (player.npc)
                npc.decide(view, s.prng.random())
            else if (view.must_respond)
                .pass
            else if (view.my_turn)
                (if (running.phase == .draw) .{ .draw = 0 } else if (view.current_bet == player.bet) .call else .fold)
            else if (!player.ready and (running.phase == .showdown or running.phase == .shop))
                .ready
            else
                null;
            running.apply(seat, action orelse continue) catch |err| switch (err) {
                error.Illegal => continue,
                else => return err,
            };
            return true;
        }
        s.ask_npcs_at = now + npc_retry_ms;
        return false;
    }

    fn broadcast(s: *Server, now: i64) !void {
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        defer arena.deinit();
        if (s.game) |running| {
            for (s.controllers, 0..) |controller, p| {
                const connection = controller orelse continue;
                var view = try running.view(arena.allocator(), @intCast(p));
                if (s.deadline) |deadline| view.timeout_ms = @intCast(@max(0, deadline - now));
                connection.send(protocol.ServerMessage{ .view = view });
            }
            return;
        }
        var buffer: [game.max_players]Game.Seat = undefined;
        const seats = s.roster(&buffer);
        var n: u8 = 0;
        for (s.seats.items) |seat| if (seat.joined) {
            seat.connection.send(protocol.ServerMessage{ .lobby = .{ .seat = n, .host = n == 0, .port = s.port, .seats = seats } });
            n += 1;
        };
    }

    /// People keep the avatar they picked, even if it matches someone else's. NPCs use whatever is left.
    fn roster(s: *Server, buffer: *[game.max_players]Game.Seat) []const Game.Seat {
        var taken: [protocol.avatar_count]bool = @splat(false);
        var count: usize = 0;
        for (s.seats.items) |*seat| if (seat.joined) {
            buffer[count] = .{ .name = seat.name[0..seat.name_len], .avatar = seat.avatar, .npc = false };
            taken[seat.avatar] = true;
            count += 1;
        };
        for (npc_names[0..s.npc_count]) |name| {
            const avatar = std.mem.indexOfScalar(bool, &taken, false) orelse count % protocol.avatar_count;
            taken[avatar] = true;
            buffer[count] = .{ .name = name, .avatar = @intCast(avatar), .npc = true };
            count += 1;
        }
        return buffer[0..count];
    }
};
