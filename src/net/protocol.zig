const game = @import("../game/game.zig");
const View = @import("../game/view.zig").View;

pub const version = 4;
pub const avatar_count = 6;
pub const default_port = 7777;
pub const max_name = 12;

pub const ClientMessage = union(enum) {
    hello: struct { version: u32, name: []const u8, avatar: u8 = 0, host_key: u64 = 0 },
    npcs: u8,
    start,
    action: game.Action,
};

pub const Lobby = struct {
    seat: u8,
    host: bool,
    port: u16,
    seats: []const game.Game.Seat,
};

pub const Rejection = enum { wrong_version, already_started, table_full, host_not_ready };

pub const ServerMessage = union(enum) {
    lobby: Lobby,
    view: View,
    rejected: Rejection,
};
