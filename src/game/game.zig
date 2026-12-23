const std = @import("std");
const cards = @import("cards.zig");
const effects = @import("effects.zig");
const hand = @import("hand.zig");
const views = @import("view.zig");

const Allocator = std.mem.Allocator;
const Card = cards.Card;
const Item = cards.Item;
const Trick = cards.Trick;
const Effect = effects.Effect;

pub const max_players = 6;
pub const max_items = 6;
pub const max_bonus = 2;
pub const hand_size = 5;
pub const offer_count = 3;
/// Once the deck holds this many tricks, each new one pushes the oldest out.
pub const max_deck_tricks = 3;
pub const starting_chips = 500;
const log_size = 40;

pub const Phase = enum { bet_one, draw, bet_two, showdown, shop, game_over };

pub const Source = union(enum) {
    item: Item,
    trick: u16,
};

pub const Action = union(enum) {
    fold,
    call,
    raise: u32,
    draw: u16,
    play: struct {
        source: Source,
        target: ?u8 = null,
        card: ?u16 = null,
        suit: ?cards.Suit = null,
    },
    pass,
    buy: u8,
    ready,
};

pub const Play = struct {
    effect: Effect,
    user: u8,
    owner: u8,
    target: ?u8 = null,
    extra: ?u8 = null,
    card: ?u16 = null,
    suit: ?cards.Suit = null,
    inverted: bool = false,
    refill: bool = false,
    /// True once the effect no longer matches the physical item or card that was spent.
    copied: bool = false,
    /// The coin (1 = heads), die or potato (1 = boom) result once it has been rolled.
    outcome: ?u8 = null,
};

pub const Status = struct {
    silenced: bool = false,
    trophy: bool = false,
    double_or_nothing: bool = false,
    finders_keepers: bool = false,
    counterfeit: ?bool = null,
    dice: u8 = 1,
};

/// What a player last said out loud, for speech bubbles. `count` changes every time they speak.
pub const Speech = struct {
    line: union(enum) { nothing, fold, check, call: u32, raise: u32, all_in: u32, swap: u8, stay } = .nothing,
    count: u32 = 0,
};

pub const Offer = union(enum) { item: Item, trick: Trick, sold };

pub const Player = struct {
    name: []const u8,
    avatar: u8,
    npc: bool,
    chips: u32 = starting_chips,
    out: bool = false,
    folded: bool = false,
    acted: bool = false,
    ready: bool = false,
    bet: u32 = 0,
    contributed: u32 = 0,
    paid: u32 = 0,
    won: u32 = 0,
    status: Status = .{},
    speech: Speech = .{},
    hand: std.ArrayList(Card) = .empty,
    items: std.ArrayList(Item) = .empty,
    bonus: std.ArrayList(Trick) = .empty,
    offers: [offer_count]Offer = @splat(.sold),
};

const Potato = struct { holder: u8, inverted: bool };

pub const Game = struct {
    arena: std.heap.ArenaAllocator,
    prng: std.Random.DefaultCsprng,
    players: []Player,
    deck: std.ArrayList(Card) = .empty,
    discard: std.ArrayList(Card) = .empty,
    stack: std.ArrayList(Play) = .empty,
    delayed: std.ArrayList(Play) = .empty,
    potatoes: std.ArrayList(Potato) = .empty,
    /// The tricks shuffled into the deck, oldest first. It starts with none and gains each one after it has been dealt to its buyer.
    bought_tricks: std.ArrayList(Trick) = .empty,
    log: std.ArrayList([]u8) = .empty,
    waiting: u8 = 0,
    phase: Phase = .shop,
    round: u32 = 0,
    pot: u32 = 0,
    ante: u32 = 10,
    current_bet: u32 = 0,
    min_raise: u32 = 10,
    turn: ?u8 = null,
    anchor: u8 = 0,
    dealer: u8 = 0,
    return_to: ?u8 = null,
    advance_pending: bool = false,
    contested: bool = false,
    banana: bool = false,
    wild: ?cards.Rank = null,
    last_effect: ?Effect = null,
    last_item: ?Item = null,
    next_id: u16 = 1,

    pub const Seat = struct { name: []const u8, avatar: u8, npc: bool };

    pub fn create(gpa: Allocator, seed: [32]u8, seats: []const Seat) !*Game {
        const game = try gpa.create(Game);
        errdefer gpa.destroy(game);
        game.* = .{ .arena = .init(gpa), .prng = .init(seed), .players = &.{} };
        errdefer game.arena.deinit();
        const a = game.arena.allocator();
        game.players = try a.alloc(Player, seats.len);
        for (game.players, seats) |*player, seat| player.* = .{
            .name = try a.dupe(u8, seat.name),
            .avatar = seat.avatar,
            .npc = seat.npc,
        };
        game.dealer = @intCast(seats.len - 1);
        try game.startRound();
        return game;
    }

    pub fn destroy(game: *Game, gpa: Allocator) void {
        game.arena.deinit();
        gpa.destroy(game);
    }

    pub fn say(game: *Game, comptime fmt: []const u8, args: anytype) !void {
        const a = game.arena.allocator();
        if (game.log.items.len >= log_size) a.free(game.log.orderedRemove(0));
        try game.log.append(a, try std.fmt.allocPrint(a, fmt, args));
    }

    pub fn activeCount(game: *const Game) u8 {
        var count: u8 = 0;
        for (game.players) |p| count += @intFromBool(!p.out and !p.folded);
        return count;
    }

    fn nextActive(game: *const Game, from: u8) u8 {
        var seat = from;
        for (game.players) |_| {
            seat = @intCast((seat + 1) % game.players.len);
            if (!game.players[seat].out and !game.players[seat].folded) return seat;
        }
        return from;
    }

    fn randomOpponent(game: *Game, seat: u8, avoid: ?u8) ?u8 {
        var options: [max_players]u8 = undefined;
        var count: usize = 0;
        for (game.players, 0..) |p, i| {
            const candidate: u8 = @intCast(i);
            if (p.out or p.folded or candidate == seat or candidate == avoid) continue;
            options[count] = candidate;
            count += 1;
        }
        if (count == 0) return if (avoid != null) game.randomOpponent(seat, null) else null;
        return options[game.prng.random().uintLessThan(usize, count)];
    }

    fn roll(game: *Game, effect: Effect) u8 {
        const random = game.prng.random();
        return switch (effect.item) {
            .loaded_dice => random.intRangeAtMost(u8, 1, 6),
            .hot_potato => @intFromBool(random.uintLessThan(u8, 4) == 0),
            else => random.int(u1),
        };
    }

    fn drawCard(game: *Game, seat: u8, bonus: bool) !void {
        const a = game.arena.allocator();
        if (game.deck.items.len == 0) {
            std.mem.swap(std.ArrayList(Card), &game.deck, &game.discard);
            game.prng.random().shuffle(Card, game.deck.items);
        }
        const drawn = game.deck.pop() orelse return;
        try game.players[seat].hand.append(a, .{ .id = game.next_id, .face = drawn.face, .bonus = bonus });
        game.next_id +%= 1;
    }

    fn refillHand(game: *Game, seat: u8, limit: usize) !void {
        var held: usize = 0;
        for (game.players[seat].hand.items) |card| held += @intFromBool(!card.bonus);
        for (0..@min(limit, hand_size -| held)) |_| try game.drawCard(seat, false);
    }

    fn startRound(game: *Game) !void {
        const a = game.arena.allocator();
        game.round += 1;
        game.ante = 10 * (1 + (game.round - 1) / 4);
        game.min_raise = game.ante;
        game.pot = 0;
        game.current_bet = 0;
        game.banana = false;
        game.wild = null;
        game.contested = false;
        game.return_to = null;
        game.phase = .bet_one;

        game.deck.clearRetainingCapacity();
        game.discard.clearRetainingCapacity();
        for (std.enums.values(cards.Suit)) |suit| for (std.enums.values(cards.Rank)) |rank|
            try game.deck.append(a, .{ .face = .{ .playing = .{ .rank = rank, .suit = suit } } });
        for (game.bought_tricks.items) |trick| try game.deck.append(a, .{ .face = .{ .trick = trick } });
        game.prng.random().shuffle(Card, game.deck.items);

        for (game.players, 0..) |*p, i| {
            const seat: u8 = @intCast(i);
            p.folded = false;
            p.acted = false;
            p.ready = p.out;
            p.status = .{};
            p.won = 0;
            p.speech.line = .nothing;
            p.hand.clearRetainingCapacity();
            const ante = if (p.out) 0 else @min(p.chips, game.ante);
            p.chips -= ante;
            p.bet = 0;
            p.contributed = ante;
            p.paid = ante;
            game.pot += ante;
            if (p.out) continue;
            for (0..hand_size) |_| try game.drawCard(seat, false);
            for (p.bonus.items) |trick| {
                try p.hand.append(a, .{ .id = game.next_id, .face = .{ .trick = trick }, .bonus = true });
                game.next_id +%= 1;
            }
            try game.bought_tricks.appendSlice(a, p.bonus.items);
            p.bonus.clearRetainingCapacity();
        }
        while (game.bought_tricks.items.len > max_deck_tricks) _ = game.bought_tricks.orderedRemove(0);
        game.dealer = game.nextActive(game.dealer);
        game.anchor = game.dealer;
        try game.say("Round {d}. Ante is {d}.", .{ game.round, game.ante });
        try game.advanceTurn();
    }

    fn needsToAct(game: *const Game, seat: u8) bool {
        const p = game.players[seat];
        if (p.out or p.folded) return false;
        if (game.phase == .draw) return !p.acted;
        if (p.chips == 0) return false;
        if (p.bet < game.current_bet) return true;
        if (p.acted) return false;
        for (game.players, 0..) |other, i| {
            if (i != seat and !other.out and !other.folded and other.chips > 0) return true;
        }
        return false;
    }

    fn advanceTurn(game: *Game) !void {
        game.turn = null;
        while (true) {
            if (game.activeCount() <= 1) return game.settle(false);
            var next: ?u8 = null;
            if (game.return_to) |seat| {
                game.return_to = null;
                if (game.needsToAct(seat)) next = seat;
            }
            if (next == null) for (1..game.players.len + 1) |offset| {
                const seat: u8 = @intCast((game.anchor + offset) % game.players.len);
                if (game.needsToAct(seat)) {
                    next = seat;
                    break;
                }
            };
            if (next) |seat| return game.beginTurn(seat);

            game.anchor = game.dealer;
            for (game.players) |*p| p.acted = false;
            switch (game.phase) {
                .bet_one => {
                    game.phase = .draw;
                    try game.say("Time to draw.", .{});
                },
                .draw => {
                    game.phase = .bet_two;
                    for (game.players) |*p| p.bet = 0;
                    game.current_bet = 0;
                    game.min_raise = game.ante;
                    try game.say("Final bets.", .{});
                },
                else => return game.settle(true),
            }
        }
    }

    fn beginTurn(game: *Game, seat: u8) !void {
        game.turn = seat;
        game.anchor = seat;
        var i: usize = 0;
        while (i < game.delayed.items.len) {
            if (game.delayed.items[i].user != seat) {
                i += 1;
                continue;
            }
            const play = game.delayed.orderedRemove(i);
            try game.say("The delayed {s} kicks in!", .{effects.info(play.effect).name});
            try game.push(play);
        }
    }

    fn endTurn(game: *Game) !void {
        game.advance_pending = true;
        var i: usize = 0;
        while (i < game.potatoes.items.len) {
            const potato = &game.potatoes.items[i];
            if (game.players[potato.holder].out) potato.holder = game.nextActive(potato.holder);
            const boom: Effect = .{ .item = .hot_potato };
            const outcome = game.roll(boom);
            if ((outcome == 1) != potato.inverted) {
                const gone = game.potatoes.orderedRemove(i);
                try game.say("{s}'s Hot Potato is about to blow!", .{game.players[gone.holder].name});
                try game.push(.{ .effect = boom, .user = gone.holder, .owner = gone.holder, .target = gone.holder, .inverted = gone.inverted, .outcome = outcome });
            } else {
                potato.holder = game.nextActive(potato.holder);
                i += 1;
            }
        }
    }

    fn push(game: *Game, play: Play) !void {
        try game.stack.append(game.arena.allocator(), play);
        game.refreshWaiting();
    }

    fn refreshWaiting(game: *Game) void {
        game.waiting = 0;
        if (game.stack.items.len == 0) return;
        for (game.players, 0..) |p, i| {
            const bit = @as(u8, 1) << @intCast(i);
            for (p.items.items) |item| if (game.playable(@intCast(i), .{ .item = item })) {
                game.waiting |= bit;
            };
            for (p.hand.items) |card| if (card.face == .trick and game.playable(@intCast(i), .{ .trick = card.face.trick })) {
                game.waiting |= bit;
            };
        }
    }

    pub fn playable(game: *const Game, seat: u8, effect: Effect) bool {
        const p = game.players[seat];
        if (p.out or p.folded or p.status.silenced) return false;
        switch (game.phase) {
            .bet_one, .draw, .bet_two => {},
            else => return false,
        }

        const top = game.stack.last() orelse {
            if (game.advance_pending or game.turn == null) return false;
            const mine = game.turn == seat;
            return switch (effects.info(effect).timing) {
                .response => false,
                .off_turn => !mine and game.return_to == null and (game.phase == .draw or p.chips > 0),
                .turn => mine and switch (effect) {
                    .item => |item| item != .mirror_mirror or game.last_item != null,
                    .trick => |trick| trick != .copycat or game.last_effect != null,
                    .raise => false,
                },
            };
        };

        const mine = top.user == seat;
        const declared = top.outcome == null and top.effect != .raise;
        const targeted = switch (top.effect) {
            .item => |item| effects.items.get(item).needs.opponent or (item == .mirror_mirror and top.target != null),
            .trick => |trick| trick != .collateral_damage and (effects.tricks.get(trick).needs.opponent or (trick == .copycat and top.target != null)),
            .raise => false,
        };
        return switch (effect) {
            .raise => false,
            .item => |item| item == .rubber_duck and declared and !mine and targeted and top.effect == .item and top.target == seat,
            .trick => |trick| switch (trick) {
                .counterspell, .delayed_reaction, .chaos_theory => declared and !mine,
                .no_u => declared and !mine and targeted and top.target == seat,
                .yoink => declared and !mine and !top.copied and top.effect == .item and p.items.items.len < max_items,
                .objection => !mine and top.effect == .raise and top.effect.raise > 0,
                .fine_print => top.effect == .item and effects.items.get(top.effect.item).chance,
                .second_opinion => top.outcome != null,
                .collateral_damage => declared and targeted and top.extra == null and for (game.players, 0..) |other, i| {
                    if (!other.out and !other.folded and i != seat and i != top.user and @as(u8, @intCast(i)) != top.target) break true;
                } else false,
                .finders_keepers => declared and !mine and top.effect == .trick and top.effect.trick == .butterfingers and top.target != seat,
                else => false,
            },
        };
    }

    pub fn apply(game: *Game, seat: u8, action: Action) !void {
        if (seat >= game.players.len) return error.Illegal;
        const a = game.arena.allocator();
        const p = &game.players[seat];
        const my_turn = game.turn == seat and game.stack.items.len == 0 and !game.advance_pending;
        const betting = game.phase == .bet_one or game.phase == .bet_two;
        switch (action) {
            .fold => {
                if (!my_turn or !betting) return error.Illegal;
                p.folded = true;
                p.speech = .{ .line = .fold, .count = p.speech.count + 1 };
                try game.say("{s} folds.", .{p.name});
                try game.endTurn();
            },
            .call => {
                if (!my_turn or !betting) return error.Illegal;
                if (p.status.counterfeit != null and game.current_bet > p.bet) {
                    const flip: Effect = .{ .item = .counterfeit_cash };
                    try game.say("{s} slides some funny money into the pot...", .{p.name});
                    try game.push(.{ .effect = flip, .user = seat, .owner = seat, .inverted = p.status.counterfeit.?, .outcome = game.roll(flip) });
                } else try game.bet(seat, 0);
            },
            .raise => |amount| {
                if (!my_turn or !betting or amount == 0) return error.Illegal;
                const owed = game.current_bet - p.bet;
                if (p.chips <= owed or amount > p.chips - owed) return error.Illegal;
                if (amount < game.min_raise and amount != p.chips - owed) return error.Illegal;
                try game.say("{s} wants to raise by {d}.", .{ p.name, amount });
                try game.push(.{ .effect = .{ .raise = amount }, .user = seat, .owner = seat });
            },
            .draw => |mask| {
                if (!my_turn or game.phase != .draw) return error.Illegal;
                var i = p.hand.items.len;
                var count: u32 = 0;
                while (i > 0) {
                    i -= 1;
                    if (mask >> @intCast(i) & 1 == 0) continue;
                    try game.discard.append(a, p.hand.orderedRemove(i));
                    count += 1;
                }
                try game.refillHand(seat, hand_size);
                p.acted = true;
                p.speech = .{ .line = if (count == 0) .stay else .{ .swap = @intCast(count) }, .count = p.speech.count + 1 };
                if (count == 0) try game.say("{s} stands pat.", .{p.name}) else try game.say("{s} trades in {d}.", .{ p.name, count });
                try game.endTurn();
            },
            .play => |play| {
                const trick_index: ?usize = if (play.source == .trick) for (p.hand.items, 0..) |card, i| {
                    if (card.id == play.source.trick and card.face == .trick) break i;
                } else return error.Illegal else null;
                const item_index: ?usize = if (play.source == .item) std.mem.indexOfScalar(Item, p.items.items, play.source.item) orelse return error.Illegal else null;
                const effect: Effect = if (trick_index) |i| .{ .trick = p.hand.items[i].face.trick } else .{ .item = play.source.item };
                if (!game.playable(seat, effect)) return error.Illegal;
                const responding = game.stack.items.len > 0;
                if (responding and game.waiting >> @intCast(seat) & 1 == 0) return error.Illegal;

                const copied: Effect = if (effect == .trick and effect.trick == .copycat)
                    game.last_effect.?
                else if (effect == .item and effect.item == .mirror_mirror)
                    .{ .item = game.last_item.? }
                else
                    effect;
                const needs = effects.info(copied).needs;
                if (needs.opponent) {
                    const target = play.target orelse return error.Illegal;
                    if (target >= game.players.len or target == seat) return error.Illegal;
                    if (game.players[target].out or game.players[target].folded) return error.Illegal;
                    if (effect == .trick and effect.trick == .collateral_damage) {
                        const top = game.stack.last().?;
                        if (top.target == target or top.user == target) return error.Illegal;
                    }
                }
                if (needs.card) {
                    const id = play.card orelse return error.Illegal;
                    if (play.source == .trick and play.source.trick == id) return error.Illegal;
                    const chosen = for (p.hand.items) |card| {
                        if (card.id == id) break card;
                    } else return error.Illegal;
                    if (needs.suit and chosen.face != .playing) return error.Illegal;
                }
                if (needs.suit and play.suit == null) return error.Illegal;

                var refill = false;
                if (trick_index) |i| {
                    const card = p.hand.orderedRemove(i);
                    refill = !card.bonus;
                    try game.discard.append(a, card);
                } else _ = p.items.orderedRemove(item_index.?);
                const name = effects.info(effect).name;
                if (needs.opponent)
                    try game.say("{s} plays {s} on {s}.", .{ p.name, name, game.players[play.target.?].name })
                else
                    try game.say("{s} plays {s}.", .{ p.name, name });
                try game.push(.{
                    .effect = effect,
                    .user = seat,
                    .owner = seat,
                    .target = if (needs.opponent) play.target else null,
                    .card = if (needs.card) play.card else null,
                    .suit = if (needs.suit) play.suit else null,
                    .refill = refill,
                });
            },
            .pass => {
                const bit = @as(u8, 1) << @intCast(seat);
                if (game.waiting & bit == 0) return error.Illegal;
                game.waiting &= ~bit;
            },
            .buy => |index| {
                if (game.phase != .shop or p.out or p.ready or index >= offer_count) return error.Illegal;
                switch (p.offers[index]) {
                    .sold => return error.Illegal,
                    .item => |item| {
                        const price = effects.items.get(item).price;
                        if (p.chips <= price or p.items.items.len >= max_items) return error.Illegal;
                        p.chips -= price;
                        try p.items.append(a, item);
                    },
                    .trick => |trick| {
                        const price = effects.tricks.get(trick).price;
                        if (p.chips <= price or p.bonus.items.len >= max_bonus) return error.Illegal;
                        p.chips -= price;
                        try p.bonus.append(a, trick);
                    },
                }
                p.offers[index] = .sold;
            },
            .ready => {
                if (p.ready or (game.phase != .showdown and game.phase != .shop)) return error.Illegal;
                p.ready = true;
            },
        }
    }

    pub fn canStep(game: *const Game) bool {
        if (game.stack.items.len > 0) return game.waiting == 0;
        if (game.advance_pending) return true;
        if (game.phase != .showdown and game.phase != .shop) return false;
        for (game.players) |p| if (!p.ready) return false;
        return true;
    }

    pub fn step(game: *Game) !void {
        if (game.stack.pop()) |play| {
            try game.resolve(play);
            game.refreshWaiting();
            if (game.stack.items.len == 0) if (game.turn) |turn| {
                if (game.players[turn].folded or game.activeCount() <= 1) game.advance_pending = true;
            };
        } else if (game.advance_pending) {
            game.advance_pending = false;
            try game.advanceTurn();
        } else if (game.phase == .showdown) {
            var alive: usize = 0;
            var people: usize = 0;
            for (game.players) |p| if (!p.out) {
                alive += 1;
                people += @intFromBool(!p.npc);
            };
            if (alive <= 1 or people == 0) {
                game.phase = .game_over;
                return;
            }
            game.phase = .shop;
            const random = game.prng.random();
            for (game.players) |*p| {
                p.ready = p.out;
                p.hand.clearRetainingCapacity();
                for (&p.offers, 0..) |*offer, i| offer.* = while (true) {
                    const candidate: Offer = if (random.uintLessThan(u8, 3) > 0) .{ .item = random.enumValue(Item) } else .{ .trick = random.enumValue(Trick) };
                    const rarity = switch (candidate) {
                        .item => |item| effects.items.get(item).rarity,
                        .trick => |trick| effects.tricks.get(trick).rarity,
                        .sold => unreachable,
                    };
                    if (random.uintLessThan(u8, effects.weights.get(.common)) >= effects.weights.get(rarity)) continue;
                    const unavailable = for (p.offers[0..i]) |other| {
                        if (std.meta.eql(other, candidate)) break true;
                    } else candidate == .trick and std.mem.indexOfScalar(Trick, game.bought_tricks.items, candidate.trick) != null;
                    if (!unavailable) break candidate;
                };
            }
        } else if (game.phase == .shop) try game.startRound();
    }

    fn bet(game: *Game, seat: u8, raise: u32) !void {
        const p = &game.players[seat];
        const owed = game.current_bet - p.bet;
        const slipped = raise > 0 and game.banana;
        const cost = @min(p.chips, owed +| if (slipped) raise *| 2 else raise);
        const raised = cost -| owed;
        const put = cost +| raised *| (p.status.dice - 1);
        if (slipped) {
            game.banana = false;
            try game.say("{s} slips on the Banana Peel and doubles the raise!", .{p.name});
        }
        if (raised > 0) p.status.dice = 1;
        p.chips -= cost;
        p.paid +|= cost;
        p.bet +|= put;
        p.contributed +|= put;
        game.pot +|= put;
        p.speech = .{ .count = p.speech.count + 1, .line = if (cost > 0 and p.chips == 0) .{ .all_in = p.bet } else if (p.bet > game.current_bet) .{ .raise = p.bet } else if (cost > 0) .{ .call = cost } else .check };
        if (p.bet > game.current_bet) {
            game.min_raise = @max(game.ante, p.bet - game.current_bet);
            game.current_bet = p.bet;
            for (game.players) |*other| other.acted = false;
            try game.say("{s} raises to {d}{s}.", .{ p.name, p.bet, if (p.chips == 0) " (all in)" else "" });
        } else if (cost > 0) {
            try game.say("{s} calls {d}{s}.", .{ p.name, cost, if (p.chips == 0) " (all in)" else "" });
        } else try game.say("{s} checks.", .{p.name});
        p.acted = true;
        try game.endTurn();
    }

    fn itemDiscarded(game: *Game, from: u8, item: Item) !void {
        const name = effects.items.get(item).name;
        for (game.players, 0..) |*p, i| {
            if (i == from or !p.status.finders_keepers or p.items.items.len >= max_items) continue;
            p.status.finders_keepers = false;
            try p.items.append(game.arena.allocator(), item);
            return game.say("Finders keepers! {s} claims the {s}.", .{ p.name, name });
        }
        try game.say("The {s} is gone.", .{name});
    }

    fn resolve(game: *Game, initial: Play) !void {
        const a = game.arena.allocator();
        const random = game.prng.random();
        var play = initial;
        const p = &game.players[play.user];

        switch (play.effect) {
            .raise => |amount| return game.bet(play.user, amount),
            .item => |item| {
                if (play.outcome == null and (item == .lucky_penny or item == .loaded_dice)) {
                    play.outcome = game.roll(play.effect);
                    return game.stack.append(a, play);
                }
                if (item == .mirror_mirror) play.effect = .{ .item = game.last_item orelse return };
            },
            .trick => |trick| if (trick == .copycat) {
                play.effect = game.last_effect orelse return;
            },
        }
        if (!std.meta.eql(play.effect, initial.effect)) {
            play.copied = true;
            try game.say("It copies {s}!", .{effects.info(play.effect).name});
            return game.stack.append(a, play);
        }

        const answered: ?*Play = if (game.stack.items.len > 0) &game.stack.items[game.stack.items.len - 1] else null;
        if (effects.info(play.effect).timing == .turn) {
            game.last_effect = play.effect;
            if (play.effect == .item) game.last_item = play.effect.item;
        }

        var targets: [2]u8 = undefined;
        var target_count: usize = 0;
        for ([_]?u8{ play.target, play.extra }) |maybe| if (maybe) |target| {
            if (game.players[target].out or game.players[target].folded or target == play.user) continue;
            targets[target_count] = target;
            target_count += 1;
        };

        var chosen: ?usize = null;
        const wants_playing = play.effect == .item and play.effect.item == .marked_card;
        var candidates: usize = 0;
        for (p.hand.items, 0..) |card, i| {
            if (wants_playing and card.face != .playing) continue;
            if (card.id == play.card) {
                chosen = i;
                break;
            }
            candidates += 1;
            if (random.uintLessThan(usize, candidates) == 0) chosen = i;
        }

        switch (play.effect) {
            .raise => {},
            .item => |item| switch (item) {
                .lucky_penny => {
                    const heads = play.outcome.? == 1;
                    if (heads != play.inverted) game.pot *|= 2 else game.pot /= 2;
                    try game.say("{s}! The pot is now {d}.", .{ if (heads) "Heads" else "Tails", game.pot });
                },
                .loaded_dice => {
                    p.status.dice = if (play.inverted) 7 - play.outcome.? else play.outcome.?;
                    try game.say("{s}'s next raise is multiplied by {d}.", .{ p.name, p.status.dice });
                },
                .sticky_fingers => for (targets[0..target_count]) |t| {
                    const victim = &game.players[t];
                    if (victim.items.items.len == 0 or p.items.items.len >= max_items) {
                        try game.say("{s} finds nothing to steal from {s}.", .{ p.name, victim.name });
                        continue;
                    }
                    try p.items.append(a, victim.items.orderedRemove(random.uintLessThan(usize, victim.items.items.len)));
                    try game.say("{s} steals an item from {s}.", .{ p.name, victim.name });
                },
                .pocket_ace => if (chosen) |i| {
                    const old = p.hand.items[i];
                    try game.discard.append(a, old);
                    p.hand.items[i] = .{ .id = game.next_id, .bonus = old.bonus, .face = .{ .playing = .{ .rank = .ace, .suit = random.enumValue(cards.Suit) } } };
                    game.next_id +%= 1;
                },
                .suspicious_sunglasses => for (game.players, 0..) |*victim, i| {
                    if (i == play.user or victim.out or victim.folded or victim.hand.items.len == 0) continue;
                    victim.hand.items[random.uintLessThan(usize, victim.hand.items.len)].seen_by |= @as(u8, 1) << @intCast(play.user);
                },
                .hot_potato => if (play.outcome) |outcome| {
                    if ((outcome == 1) != play.inverted) {
                        const loss = p.chips / 2;
                        p.chips -= loss;
                        try game.say("BOOM! {s} loses {d} chips.", .{ p.name, loss });
                    } else {
                        try game.potatoes.append(a, .{ .holder = game.nextActive(play.user), .inverted = play.inverted });
                        try game.say("The Hot Potato fizzles and moves along.", .{});
                    }
                } else for (targets[0..target_count]) |t| {
                    try game.potatoes.append(a, .{ .holder = t, .inverted = play.inverted });
                },
                .communism => {
                    const share = game.pot / game.activeCount();
                    for (game.players) |*other| if (!other.out and !other.folded) {
                        other.chips +|= share;
                        game.pot -= share;
                    };
                    try game.say("Our pot, comrades. {d} chips each.", .{share});
                },
                .the_ol_switcheroo => for (targets[0..target_count]) |t| {
                    const other = &game.players[t];
                    for (p.hand.items) |*card| card.seen_by |= @as(u8, 1) << @intCast(play.user);
                    for (other.hand.items) |*card| card.seen_by |= @as(u8, 1) << @intCast(t);
                    std.mem.swap(std.ArrayList(Card), &p.hand, &other.hand);
                },
                .marked_card => if (chosen) |i| {
                    p.hand.items[i].face.playing.suit = play.suit orelse random.enumValue(cards.Suit);
                },
                .participation_trophy => p.status.trophy = true,
                .tax_collector => for (game.players, 0..) |*other, i| {
                    if (i == play.user or other.out) continue;
                    const tax = other.chips / 10;
                    other.chips -= tax;
                    game.pot +|= tax;
                },
                .banana_peel => game.banana = true,
                .emergency_exit => if (game.activeCount() > 1 and !p.folded) {
                    const refund = @min(p.paid, game.pot);
                    p.chips +|= refund;
                    game.pot -= refund;
                    p.contributed = 0;
                    p.paid = 0;
                    p.folded = true;
                    try game.say("{s} escapes with {d} chips.", .{ p.name, refund });
                },
                .mirror_mirror => {},
                .amnesia_pills => for (game.players, 0..) |*other, i| {
                    if (other.out or other.folded) continue;
                    try game.discard.appendSlice(a, other.hand.items);
                    other.hand.clearRetainingCapacity();
                    try game.refillHand(@intCast(i), hand_size);
                },
                .counterfeit_cash => if (play.outcome) |outcome| {
                    p.status.counterfeit = null;
                    const owed = game.current_bet - p.bet;
                    const caught = (outcome == 0) != play.inverted;
                    const cost = if (caught) @min(p.chips, owed *| 2) else 0;
                    p.chips -= cost;
                    p.paid +|= cost;
                    p.bet = game.current_bet;
                    p.contributed +|= owed;
                    game.pot +|= @max(owed, cost);
                    p.acted = true;
                    if (caught) try game.say("Busted! {s} pays {d}.", .{ p.name, cost }) else try game.say("{s} gets away with it and calls for free.", .{p.name});
                    try game.endTurn();
                } else {
                    p.status.counterfeit = play.inverted;
                },
                .rubber_duck => if (answered) |top| {
                    const target = game.randomOpponent(play.user, top.user) orelse return;
                    if (target == top.user) top.user = play.user;
                    top.target = target;
                    try game.say("Quack! It bounces to {s}.", .{game.players[target].name});
                },
                .double_or_nothing => p.status.double_or_nothing = true,
                .divine_intervention => {
                    game.wild = random.enumValue(cards.Rank);
                    try game.say("A heavenly voice declares every {s} wild.", .{@tagName(game.wild.?)});
                },
            },
            .trick => |trick| switch (trick) {
                .counterspell, .yoink => if (answered != null) {
                    const blocked = game.stack.pop().?;
                    if (blocked.effect == .item and !blocked.copied) {
                        if (trick == .yoink and p.items.items.len < max_items) {
                            try p.items.append(a, blocked.effect.item);
                            try game.say("{s} snatches the {s}!", .{ p.name, effects.info(blocked.effect).name });
                        } else try game.itemDiscarded(blocked.owner, blocked.effect.item);
                    } else try game.say("{s} is blocked.", .{effects.info(blocked.effect).name});
                },
                .no_u => if (answered) |top| {
                    top.target = top.user;
                    top.user = play.user;
                    if (top.extra == play.user) top.extra = null;
                    try game.say("No U! It turns on {s}.", .{game.players[top.target.?].name});
                },
                .copycat => {},
                .butterfingers => for (targets[0..target_count]) |t| {
                    const victim = &game.players[t];
                    if (victim.items.items.len == 0) {
                        try game.say("{s} has nothing to drop.", .{victim.name});
                        continue;
                    }
                    const dropped = victim.items.orderedRemove(random.uintLessThan(usize, victim.items.items.len));
                    try game.say("{s} drops the {s}!", .{ victim.name, effects.items.get(dropped).name });
                    try game.itemDiscarded(t, dropped);
                },
                .objection => if (answered) |top| {
                    if (top.effect == .raise) top.effect = .{ .raise = 0 };
                    try game.say("Objection sustained! The raise is off.", .{});
                },
                .fine_print => if (answered) |top| {
                    top.inverted = !top.inverted;
                },
                .second_opinion => if (answered) |top| {
                    if (top.outcome != null) top.outcome = game.roll(top.effect);
                },
                .sleight_of_hand => for (targets[0..target_count]) |t| {
                    const i = chosen orelse break;
                    const theirs = game.players[t].hand.items;
                    if (theirs.len == 0) continue;
                    const j = random.uintLessThan(usize, theirs.len);
                    p.hand.items[i].seen_by |= @as(u8, 1) << @intCast(play.user);
                    theirs[j].seen_by |= @as(u8, 1) << @intCast(t);
                    std.mem.swap(Card, &p.hand.items[i], &theirs[j]);
                    std.mem.swap(bool, &p.hand.items[i].bonus, &theirs[j].bonus);
                },
                .peekaboo => for (targets[0..target_count]) |t| {
                    var pick: ?*Card = null;
                    var hidden: usize = 0;
                    for (game.players[t].hand.items) |*card| if (!card.revealed) {
                        hidden += 1;
                        if (random.uintLessThan(usize, hidden) == 0) pick = card;
                    };
                    if (pick) |card| card.revealed = true;
                },
                .silence => for (targets[0..target_count]) |t| {
                    game.players[t].status.silenced = true;
                },
                .finders_keepers => p.status.finders_keepers = true,
                .delayed_reaction => if (answered != null) {
                    const late = game.stack.pop().?;
                    try game.delayed.append(a, late);
                    try game.say("{s} will happen later.", .{effects.info(late.effect).name});
                },
                .collateral_damage => if (answered) |top| {
                    top.extra = play.target;
                },
                .out_of_turn => if (answered == null and !p.folded) {
                    game.return_to = game.turn;
                    p.acted = false;
                    try game.beginTurn(play.user);
                },
                .chaos_theory => if (answered) |top| {
                    top.effect = effects.random_pool[random.uintLessThan(usize, effects.random_pool.len)];
                    top.outcome = null;
                    top.copied = true;
                    top.card = null;
                    top.suit = null;
                    if (effects.info(top.effect).needs.opponent) {
                        if (top.target == null or top.target == top.user) top.target = game.randomOpponent(top.user, null);
                    } else {
                        top.target = null;
                        top.extra = null;
                    }
                    try game.say("Chaos! It becomes {s}.", .{effects.info(top.effect).name});
                },
            },
        }
        if (play.refill and !game.players[play.owner].folded) try game.refillHand(play.owner, 1);
    }

    fn settle(game: *Game, contested: bool) !void {
        game.phase = .showdown;
        game.contested = contested;
        game.turn = null;
        game.return_to = null;
        game.stack.clearRetainingCapacity();
        game.waiting = 0;

        var biggest: u8 = 0;
        var second: u32 = 0;
        for (game.players, 0..) |p, i| if (p.contributed > game.players[biggest].contributed) {
            biggest = @intCast(i);
        };
        for (game.players, 0..) |p, i| if (i != biggest) {
            second = @max(second, p.contributed);
        };
        const big = &game.players[biggest];
        const uncalled = @min(big.contributed - second, big.contributed -| big.paid, game.pot);
        if (uncalled > 0) {
            big.contributed -= uncalled;
            game.pot -= uncalled;
            try game.say("The house takes back {d} uncalled chips.", .{uncalled});
        }

        var scores: [max_players]u32 = @splat(0);
        var best: u32 = 0;
        var total: u64 = 0;
        for (game.players, 0..) |p, i| {
            total += p.contributed;
            if (p.out or p.folded) continue;
            scores[i] = if (contested) hand.evaluate(p.hand.items, game.wild).value + 1 else 1;
            best = @max(best, scores[i]);
        }

        const trophy = game.pot / 4;
        for (game.players, 0..) |*p, i| {
            if (!contested or !p.status.trophy or p.folded or p.out or scores[i] == best) continue;
            const prize = @min(trophy, game.pot);
            p.chips +|= prize;
            game.pot -= prize;
            try game.say("{s} takes home a {d} chip Participation Trophy.", .{ p.name, prize });
        }

        // Each all-in level is its own side pot, scaled to whatever the items left in the real pot.
        const prize_pot: u64 = game.pot;
        var floor: u32 = 0;
        while (game.pot > 0) {
            var level: u32 = std.math.maxInt(u32);
            var top_level: u32 = 0;
            for (game.players, 0..) |p, i| {
                if (scores[i] == 0) continue;
                top_level = @max(top_level, p.contributed);
                if (p.contributed > floor) level = @min(level, p.contributed);
            }
            const final = total == 0 or level >= top_level;
            if (final) level = top_level;
            var layer: u64 = 0;
            var layer_best: u32 = 0;
            var winners: u32 = 0;
            for (game.players, 0..) |p, i| {
                layer += @min(p.contributed, level) - @min(p.contributed, floor);
                if (scores[i] == 0 or p.contributed < level) continue;
                if (scores[i] > layer_best) {
                    layer_best = scores[i];
                    winners = 0;
                }
                if (scores[i] == layer_best) winners += 1;
            }
            const amount: u32 = if (final) game.pot else @intCast(@min(prize_pot * layer / total, game.pot));
            var odd_chips = amount % winners;
            for (game.players, 0..) |*p, i| {
                if (scores[i] != layer_best or p.contributed < level) continue;
                p.won +|= amount / winners + @intFromBool(odd_chips > 0);
                odd_chips -|= 1;
            }
            game.pot -= amount;
            floor = level;
            if (final) break;
        }

        for (game.players, 0..) |*p, seat| {
            if (p.out) continue;
            const victorious = scores[seat] == best or p.won > p.paid;
            p.chips +|= p.won;
            if (p.won > 0) try game.say("{s} wins {d}.", .{ p.name, p.won });
            if (p.status.double_or_nothing) {
                if (victorious) {
                    const extra = p.won -| p.paid;
                    p.chips +|= extra;
                    p.won +|= extra;
                    try game.say("Double! {s} gets {d} more.", .{ p.name, extra });
                } else {
                    const loss = @min(p.chips, p.paid);
                    p.chips -= loss;
                    try game.say("Nothing! {s} loses {d} more.", .{ p.name, loss });
                }
            }
        }
        for (game.players) |*p| {
            p.ready = p.out;
            if (!p.out and p.chips == 0) {
                p.out = true;
                p.items.clearRetainingCapacity();
                try game.say("{s} is out of chips!", .{p.name});
            }
        }
        var i: usize = 0;
        while (i < game.delayed.items.len) {
            if (game.players[game.delayed.items[i].user].out) _ = game.delayed.orderedRemove(i) else i += 1;
        }
    }

    pub fn view(game: *const Game, arena: Allocator, seat: u8) !views.View {
        const me = &game.players[seat];
        const bit = @as(u8, 1) << @intCast(seat);

        const players = try arena.alloc(views.PlayerView, game.players.len);
        for (game.players, players, 0..) |p, *out, i| {
            const show_all = i == seat or (game.phase == .showdown and game.contested and !p.folded);
            const held = try arena.alloc(views.CardView, p.hand.items.len);
            for (p.hand.items, held) |card, *shown| {
                const known = show_all or card.revealed or card.seen_by & bit != 0;
                shown.* = .{
                    .id = card.id,
                    .face = if (known) card.face else null,
                    .revealed = card.revealed,
                    .playable = i == seat and card.face == .trick and game.playable(seat, .{ .trick = card.face.trick }),
                };
            }
            var potatoes: u8 = 0;
            for (game.potatoes.items) |potato| potatoes += @intFromBool(potato.holder == i);
            out.* = .{
                .name = p.name,
                .avatar = p.avatar,
                .npc = p.npc,
                .chips = p.chips,
                .bet = p.bet,
                .won = p.won,
                .folded = p.folded,
                .out = p.out,
                .ready = p.ready,
                .item_count = @intCast(p.items.items.len),
                .potatoes = potatoes,
                .status = p.status,
                .speech = p.speech,
                .cards = held,
                .result = if (show_all and !p.out) hand.evaluate(p.hand.items, game.wild).category() else null,
            };
        }

        const items = try arena.alloc(views.ItemView, me.items.items.len);
        for (me.items.items, items) |item, *out| out.* = .{ .item = item, .playable = game.playable(seat, .{ .item = item }) };
        const stack = try arena.dupe(Play, game.stack.items);
        for (stack) |*play| if (play.user != seat) {
            play.card = null;
            play.suit = null;
        };

        return .{
            .seat = seat,
            .phase = game.phase,
            .round = game.round,
            .pot = game.pot,
            .ante = game.ante,
            .current_bet = game.current_bet,
            .min_raise = game.min_raise,
            .turn = game.turn,
            .dealer = game.dealer,
            .deck_count = @intCast(game.deck.items.len),
            .contested = game.contested,
            .banana = game.banana,
            .wild = game.wild,
            .last_effect = game.last_effect,
            .last_item = game.last_item,
            .must_respond = game.waiting & bit != 0,
            .others_responding = game.waiting & ~bit != 0,
            .my_turn = game.turn == seat and game.stack.items.len == 0 and !game.advance_pending,
            .players = players,
            .items = items,
            .bonus = me.bonus.items,
            .offers = &me.offers,
            .stack = stack,
            .log = game.log.items[game.log.items.len -| 9..],
        };
    }
};
