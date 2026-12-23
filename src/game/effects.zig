const std = @import("std");
const cards = @import("cards.zig");
const Item = cards.Item;
const Trick = cards.Trick;

pub const Effect = union(enum) {
    item: Item,
    trick: Trick,
    raise: u32,
};

pub const Needs = struct {
    opponent: bool = false,
    card: bool = false,
    suit: bool = false,
};

pub const Timing = enum { turn, response, off_turn };

/// The bigger the impact of an effect, the less often the shop stocks it.
pub const Rarity = enum { common, uncommon, rare, legendary };

/// How likely a single effect of each rarity is to be stocked, relative to the others.
pub const weights = std.EnumArray(Rarity, u8).init(.{ .common = 12, .uncommon = 7, .rare = 3, .legendary = 1 });

pub const Info = struct {
    name: [:0]const u8,
    text: [:0]const u8,
    rarity: Rarity = .common,
    price: u32,
    timing: Timing = .turn,
    needs: Needs = .{},
    chance: bool = false,
};

pub const items = std.EnumArray(Item, Info).init(.{
    .lucky_penny = .{ .name = "Lucky Penny", .rarity = .uncommon, .price = 125, .chance = true, .text = "Flip a coin. Heads doubles the pot, tails halves it." },
    .loaded_dice = .{ .name = "Loaded Dice", .rarity = .legendary, .price = 300, .chance = true, .text = "Roll a die. Your next raise is multiplied by the result and the house covers the difference." },
    .sticky_fingers = .{ .name = "Sticky Fingers", .rarity = .uncommon, .price = 115, .needs = .{ .opponent = true }, .text = "Steal a random item from another player." },
    .pocket_ace = .{ .name = "Pocket Ace", .rarity = .rare, .price = 210, .needs = .{ .card = true }, .text = "Replace one of your cards with an Ace of a random suit." },
    .suspicious_sunglasses = .{ .name = "Suspicious Sunglasses", .rarity = .common, .price = 65, .text = "Secretly peek at one random card in each opponent's hand." },
    .hot_potato = .{ .name = "Hot Potato", .rarity = .legendary, .price = 310, .chance = true, .needs = .{ .opponent = true }, .text = "Hand this to another player. After every turn it has a 25% chance to explode and cost its holder half their chips. Otherwise it gets passed along." },
    .communism = .{ .name = "Communism", .rarity = .rare, .price = 180, .text = "Redistribute the pot equally among all remaining players." },
    .the_ol_switcheroo = .{ .name = "The Ol' Switcheroo", .rarity = .legendary, .price = 325, .needs = .{ .opponent = true }, .text = "Swap your entire hand with another player's hand." },
    .marked_card = .{ .name = "Marked Card", .rarity = .common, .price = 65, .needs = .{ .card = true, .suit = true }, .text = "Change the suit of one card in your hand." },
    .participation_trophy = .{ .name = "Participation Trophy", .rarity = .common, .price = 80, .text = "If you lose the showdown, receive 25% of the pot as a consolation prize." },
    .tax_collector = .{ .name = "Tax Collector", .rarity = .rare, .price = 195, .text = "Every opponent must contribute 10% of their remaining chips to the pot." },
    .banana_peel = .{ .name = "Banana Peel", .rarity = .common, .price = 60, .text = "The next player to raise accidentally doubles their raise." },
    .emergency_exit = .{ .name = "Emergency Exit", .rarity = .rare, .price = 180, .text = "Fold and recover all the chips you've contributed this round." },
    .mirror_mirror = .{ .name = "Mirror Mirror", .rarity = .uncommon, .price = 115, .text = "Copy the effect of the last item played." },
    .amnesia_pills = .{ .name = "Amnesia Pills", .rarity = .rare, .price = 170, .text = "Everyone discards their hand and draws a new one. All bets remain." },
    .counterfeit_cash = .{ .name = "Counterfeit Cash", .rarity = .uncommon, .price = 105, .chance = true, .text = "Your next call is free. A coin flip decides if you get caught, and then you pay double instead." },
    .rubber_duck = .{ .name = "Rubber Duck", .rarity = .uncommon, .price = 105, .timing = .response, .text = "Negate an item targeting you and redirect it toward a random opponent." },
    .double_or_nothing = .{ .name = "Double or Nothing", .rarity = .legendary, .price = 285, .text = "Win this round and double your winnings. Lose and pay an additional amount equal to your total bet." },
    .divine_intervention = .{ .name = "Divine Intervention", .rarity = .legendary, .price = 340, .text = "All cards of a randomly selected rank become wild for the remainder of the round." },
});

pub const tricks = std.EnumArray(Trick, Info).init(.{
    .counterspell = .{ .name = "Counterspell", .rarity = .rare, .price = 195, .timing = .response, .text = "Block an item or trick from being used." },
    .no_u = .{ .name = "No U", .rarity = .uncommon, .price = 125, .timing = .response, .text = "Redirect an item or trick targeting you back at its user." },
    .yoink = .{ .name = "Yoink!", .rarity = .rare, .price = 195, .timing = .response, .text = "Steal an item as another player attempts to use it." },
    .copycat = .{ .name = "Copycat", .rarity = .uncommon, .price = 115, .text = "Duplicate the effect of the last item or trick played." },
    .butterfingers = .{ .name = "Butterfingers", .rarity = .common, .price = 65, .needs = .{ .opponent = true }, .text = "Force another player to discard a random item." },
    .objection = .{ .name = "Objection!", .rarity = .uncommon, .price = 110, .timing = .response, .text = "Cancel the raise being made and return the additional chips." },
    .fine_print = .{ .name = "Fine Print", .rarity = .common, .price = 60, .timing = .response, .text = "Reverse the positive and negative outcomes of a chance-based item." },
    .second_opinion = .{ .name = "Second Opinion", .rarity = .common, .price = 60, .timing = .response, .text = "Force a coin flip or dice roll to be repeated." },
    .sleight_of_hand = .{ .name = "Sleight of Hand", .rarity = .uncommon, .price = 130, .needs = .{ .opponent = true, .card = true }, .text = "Swap one of your cards with a random card from another player's hand." },
    .peekaboo = .{ .name = "Peekaboo", .rarity = .common, .price = 50, .needs = .{ .opponent = true }, .text = "Force another player to reveal one random card to the table." },
    .silence = .{ .name = "Silence!", .rarity = .rare, .price = 170, .needs = .{ .opponent = true }, .text = "Prevent a player from using items or tricks until the round ends." },
    .finders_keepers = .{ .name = "Finders Keepers", .rarity = .common, .price = 50, .text = "Claim the next item discarded by another player. Also playable in response to an item being discarded." },
    .delayed_reaction = .{ .name = "Delayed Reaction", .rarity = .uncommon, .price = 110, .timing = .response, .text = "Delay the effect of an item or trick until its user's next turn." },
    .collateral_damage = .{ .name = "Collateral Damage", .rarity = .uncommon, .price = 115, .timing = .response, .needs = .{ .opponent = true }, .text = "Apply a single-target item or trick to an additional player of your choosing." },
    .out_of_turn = .{ .name = "Out of Turn", .rarity = .common, .price = 50, .timing = .off_turn, .text = "Play during someone else's turn: take your next turn immediately and skip your regularly scheduled one." },
    .chaos_theory = .{ .name = "Chaos Theory", .rarity = .legendary, .price = 275, .timing = .response, .text = "Replace the effect of an item or trick being played with a completely random effect." },
});

pub const random_pool = [_]Effect{
    .{ .item = .lucky_penny },          .{ .item = .loaded_dice },         .{ .item = .sticky_fingers },
    .{ .item = .pocket_ace },           .{ .item = .hot_potato },          .{ .item = .suspicious_sunglasses },
    .{ .item = .communism },            .{ .item = .the_ol_switcheroo },   .{ .item = .marked_card },
    .{ .item = .participation_trophy }, .{ .item = .tax_collector },       .{ .item = .banana_peel },
    .{ .item = .emergency_exit },       .{ .item = .amnesia_pills },       .{ .item = .counterfeit_cash },
    .{ .item = .double_or_nothing },    .{ .item = .divine_intervention }, .{ .trick = .butterfingers },
    .{ .trick = .sleight_of_hand },     .{ .trick = .peekaboo },           .{ .trick = .silence },
    .{ .trick = .finders_keepers },
};

pub fn info(effect: Effect) Info {
    return switch (effect) {
        .item => |item| items.get(item),
        .trick => |trick| tricks.get(trick),
        .raise => .{ .name = "Raise", .text = "Raise the bet.", .price = 0 },
    };
}
