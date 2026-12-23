const cards = @import("cards.zig");
const effects = @import("effects.zig");
const hand = @import("hand.zig");
const game = @import("game.zig");

pub const CardView = struct {
    id: u16,
    face: ?cards.Face,
    revealed: bool,
    playable: bool,
};

pub const ItemView = struct { item: cards.Item, playable: bool };

pub const PlayerView = struct {
    name: []const u8,
    avatar: u8,
    npc: bool,
    chips: u32,
    bet: u32,
    won: u32,
    folded: bool,
    out: bool,
    ready: bool,
    item_count: u8,
    potatoes: u8,
    status: game.Status,
    speech: game.Speech = .{},
    cards: []const CardView,
    result: ?hand.Category,
};

/// Everything one seat is allowed to know.
pub const View = struct {
    seat: u8,
    phase: game.Phase,
    round: u32,
    pot: u32,
    ante: u32,
    current_bet: u32,
    min_raise: u32,
    turn: ?u8,
    dealer: u8,
    deck_count: u8,
    contested: bool,
    banana: bool,
    wild: ?cards.Rank,
    last_effect: ?effects.Effect,
    last_item: ?cards.Item,
    must_respond: bool,
    others_responding: bool,
    my_turn: bool,
    players: []const PlayerView,
    items: []const ItemView,
    bonus: []const cards.Trick,
    offers: []const game.Offer,
    stack: []const game.Play,
    log: []const []const u8,
    timeout_ms: ?u32 = null,
};
