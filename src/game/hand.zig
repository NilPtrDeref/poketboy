const std = @import("std");
const cards = @import("cards.zig");

pub const Category = enum(u4) {
    nothing,
    high_card,
    pair,
    two_pair,
    three_of_a_kind,
    straight,
    flush,
    full_house,
    four_of_a_kind,
    straight_flush,
    five_of_a_kind,
};

pub const names = std.EnumArray(Category, [:0]const u8).init(.{
    .nothing = "Nothing",
    .high_card = "High Card",
    .pair = "Pair",
    .two_pair = "Two Pair",
    .three_of_a_kind = "Three of a Kind",
    .straight = "Straight",
    .flush = "Flush",
    .full_house = "Full House",
    .four_of_a_kind = "Four of a Kind",
    .straight_flush = "Straight Flush",
    .five_of_a_kind = "Five of a Kind",
});

pub const Score = struct {
    value: u32 = 0,

    pub fn category(score: Score) Category {
        return @fromBackingInt(@intCast(score.value >> 20));
    }
};

/// Tricks count as blanks. Finds the best five-card hand among whatever playing cards are held.
pub fn evaluate(held: []const cards.Card, wild: ?cards.Rank) Score {
    var playing: [16]cards.Playing = undefined;
    var count: usize = 0;
    for (held) |card| switch (card.face) {
        .playing => |p| if (count < playing.len) {
            playing[count] = p;
            count += 1;
        },
        .trick => {},
    };

    var best: Score = .{};
    const size = @min(count, 5);
    for (0..@as(usize, 1) << @intCast(count)) |mask| {
        if (@popCount(mask) != size) continue;
        var five: [5]cards.Playing = undefined;
        var n: usize = 0;
        for (playing[0..count], 0..) |p, i| if (mask >> @intCast(i) & 1 == 1) {
            five[n] = p;
            n += 1;
        };
        const score = scoreFive(five[0..n], wild);
        if (score.value > best.value) best = score;
    }
    return best;
}

fn scoreFive(five: []const cards.Playing, wild: ?cards.Rank) Score {
    if (five.len == 0) return .{};
    var counts: [15]u8 = @splat(0);
    var wilds: u8 = 0;
    var suit: ?cards.Suit = null;
    var same_suit = five.len == 5;
    for (five) |p| {
        if (p.rank == wild) {
            wilds += 1;
            continue;
        }
        counts[@backingInt(p.rank)] += 1;
        if (suit) |s| {
            if (s != p.suit) same_suit = false;
        } else suit = p.suit;
    }

    var straight_top: u8 = 0;
    if (five.len == 5) {
        var top: u8 = 14;
        while (top >= 5) : (top -= 1) {
            var covered: u8 = 0;
            for (0..5) |offset| {
                const rank = top - offset;
                if (counts[if (rank == 1) 14 else rank] == 1) covered += 1;
            }
            if (covered + wilds == 5) {
                straight_top = top;
                break;
            }
        }
    }

    // Ranks ordered by how many are held, then by rank, with wilds joining the largest group.
    var order: [5]u8 = @splat(0);
    var groups: [2]u8 = .{ 0, 0 };
    var distinct: usize = 0;
    var need: u8 = 5;
    while (need > 0) : (need -= 1) {
        var rank: u8 = 14;
        while (rank >= 2) : (rank -= 1) if (counts[rank] == need) {
            order[distinct] = rank;
            if (distinct < 2) groups[distinct] = need;
            distinct += 1;
        };
    }
    if (distinct == 0) order[0] = 14;
    groups[0] += wilds;

    const flush = same_suit;
    const category: Category = if (groups[0] >= 5)
        .five_of_a_kind
    else if (flush and straight_top > 0)
        .straight_flush
    else if (groups[0] == 4)
        .four_of_a_kind
    else if (groups[0] == 3 and groups[1] >= 2)
        .full_house
    else if (flush)
        .flush
    else if (straight_top > 0)
        .straight
    else if (groups[0] == 3)
        .three_of_a_kind
    else if (groups[0] == 2 and groups[1] == 2)
        .two_pair
    else if (groups[0] == 2)
        .pair
    else
        .high_card;

    if (category == .straight or category == .straight_flush) order = .{ straight_top, 0, 0, 0, 0 };
    if (category == .flush and wilds > 0) {
        std.mem.copyBackwards(u8, order[wilds..], order[0 .. 5 - wilds]);
        @memset(order[0..wilds], 14);
    }

    var value: u32 = @backingInt(category);
    for (order) |rank| value = value << 4 | rank;
    return .{ .value = value };
}
