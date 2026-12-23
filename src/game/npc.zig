const std = @import("std");
const cards = @import("cards.zig");
const effects = @import("effects.zig");
const hand = @import("hand.zig");
const game = @import("game.zig");
const View = @import("view.zig").View;

/// NPCs see exactly what a human in the same seat would see.
pub fn decide(view: View, random: std.Random) ?game.Action {
    const me = view.players[view.seat];
    if (me.out) return if (view.phase == .showdown and !me.ready) .ready else null;

    switch (view.phase) {
        .showdown => return if (me.ready) null else .ready,
        .shop => {
            if (me.ready) return null;
            for (view.offers, 0..) |offer, i| {
                const price = switch (offer) {
                    .sold => continue,
                    .item => |item| if (view.items.len < game.max_items) effects.items.get(item).price else continue,
                    .trick => |trick| if (view.bonus.len < game.max_bonus) effects.tricks.get(trick).price else continue,
                };
                if (price * 2 < me.chips and random.uintLessThan(u8, 100) < 30) return .{ .buy = @intCast(i) };
            }
            return .ready;
        },
        .game_over => return null,
        else => {},
    }

    const category = me.result orelse .nothing;
    const strength: u32 = @backingInt(category);
    if (view.must_respond or view.my_turn) {
        var options: [game.max_items + game.hand_size + game.max_bonus + 4]struct { source: game.Source, effect: effects.Effect } = undefined;
        var count: usize = 0;
        for (view.items) |held| if (held.playable) {
            options[count] = .{ .source = .{ .item = held.item }, .effect = .{ .item = held.item } };
            count += 1;
        };
        for (me.cards) |card| if (card.playable) {
            options[count] = .{ .source = .{ .trick = card.id }, .effect = .{ .trick = card.face.?.trick } };
            count += 1;
        };

        if (count > 0) {
            const option = options[random.uintLessThan(usize, count)];
            var threatened = false;
            if (view.stack.len > 0) {
                const top = view.stack[view.stack.len - 1];
                threatened = top.target == view.seat or top.extra == view.seat;
            }
            var eagerness: u8 = if (view.must_respond) (if (threatened) 80 else 25) else 35;
            if (option.effect == .item) switch (option.effect.item) {
                .emergency_exit => eagerness = if (strength <= 2 and view.current_bet > me.bet + me.chips / 5) 80 else 0,
                .double_or_nothing => eagerness = if (strength >= 4) 80 else 0,
                .communism => eagerness = if (strength <= 2) 40 else 5,
                .the_ol_switcheroo, .amnesia_pills => eagerness = if (strength <= 2) 45 else 0,
                .participation_trophy => eagerness = if (view.phase == .bet_two and strength <= 3) 70 else 5,
                .pocket_ace => eagerness = if (strength <= 4) 60 else 0,
                .counterfeit_cash => eagerness = if (view.current_bet > me.bet) 50 else 5,
                else => {},
            };

            if (random.uintLessThan(u8, 100) < eagerness) {
                const copied: effects.Effect = switch (option.effect) {
                    .item => |item| if (item == .mirror_mirror) .{ .item = view.last_item.? } else option.effect,
                    .trick => |trick| if (trick == .copycat) view.last_effect.? else option.effect,
                    .raise => option.effect,
                };
                const needs = effects.info(copied).needs;

                var target: ?u8 = null;
                var seen: u32 = 0;
                for (view.players, 0..) |other, i| {
                    if (i == view.seat or other.out or other.folded) continue;
                    if (view.stack.len > 0) {
                        const top = view.stack[view.stack.len - 1];
                        if (top.user == i or top.target == @as(u8, @intCast(i))) continue;
                    }
                    seen += 1;
                    if (random.uintLessThan(u32, seen) == 0) target = @intCast(i);
                }

                var card: ?u16 = null;
                var lowest: u8 = 255;
                for (me.cards) |held| {
                    if (held.face.? != .playing) continue;
                    const rank = held.face.?.playing.rank;
                    var value: u8 = @backingInt(rank);
                    for (me.cards) |other| {
                        if (other.id != held.id and other.face.? == .playing and other.face.?.playing.rank == rank) value += 20;
                    }
                    if (value < lowest) {
                        lowest = value;
                        card = held.id;
                    }
                }

                if ((!needs.opponent or target != null) and (!needs.card or card != null)) return .{ .play = .{
                    .source = option.source,
                    .target = if (needs.opponent) target else null,
                    .card = if (needs.card) card else null,
                    .suit = if (needs.suit) random.enumValue(cards.Suit) else null,
                } };
            }
        }
        if (view.must_respond) return .pass;
    }
    if (!view.my_turn) {
        for (me.cards) |card| if (card.playable and strength >= 4 and random.uintLessThan(u8, 100) < 15) {
            return .{ .play = .{ .source = .{ .trick = card.id } } };
        };
        return null;
    }

    if (view.phase == .draw) {
        var mask: u16 = 0;
        var suits: [4]u8 = @splat(0);
        for (me.cards) |card| if (card.face.? == .playing) {
            suits[@backingInt(card.face.?.playing.suit)] += 1;
        };
        for (me.cards, 0..) |card, i| {
            const keep = switch (card.face.?) {
                .trick => |trick| strength < 5 and effects.tricks.get(trick).timing == .response and random.boolean(),
                .playing => |p| keep: {
                    if (strength >= @backingInt(hand.Category.straight) and category != .four_of_a_kind) break :keep true;
                    if (p.rank == view.wild or suits[@backingInt(p.suit)] >= 4) break :keep true;
                    for (me.cards) |other| {
                        if (other.id != card.id and other.face.? == .playing and other.face.?.playing.rank == p.rank) break :keep true;
                    }
                    break :keep strength <= 1 and p.rank == .ace;
                },
            };
            if (!keep) mask |= @as(u16, 1) << @intCast(i);
        }
        return .{ .draw = mask };
    }

    const owed = @min(view.current_bet - me.bet, me.chips);
    const spare = me.chips - owed;
    const mood = random.uintLessThan(u32, 100);
    const comfort: u32 = me.chips * @as(u32, switch (strength) {
        0, 1 => 5,
        2 => 15,
        3 => 35,
        4 => 60,
        else => 100,
    }) / 100;
    const bluffing = mood < 6;
    if (spare >= view.min_raise and view.current_bet < view.ante * 12 and (bluffing or mood < strength * 14)) {
        const size = view.min_raise * (1 + random.uintLessThan(u32, @max(1, strength)));
        if (bluffing or size + owed <= comfort) return .{ .raise = @min(size, spare) };
    }
    if (owed == 0 or owed <= @max(comfort, view.ante) or bluffing) return .call;
    return .fold;
}
