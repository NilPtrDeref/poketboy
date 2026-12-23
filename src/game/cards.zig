pub const Suit = enum { clubs, diamonds, hearts, spades };

pub const Rank = enum(u4) {
    two = 2,
    three,
    four,
    five,
    six,
    seven,
    eight,
    nine,
    ten,
    jack,
    queen,
    king,
    ace,
};

pub const Trick = enum {
    counterspell,
    no_u,
    yoink,
    copycat,
    butterfingers,
    objection,
    fine_print,
    second_opinion,
    sleight_of_hand,
    peekaboo,
    silence,
    finders_keepers,
    delayed_reaction,
    collateral_damage,
    out_of_turn,
    chaos_theory,
};

pub const Item = enum {
    lucky_penny,
    loaded_dice,
    sticky_fingers,
    pocket_ace,
    suspicious_sunglasses,
    hot_potato,
    communism,
    the_ol_switcheroo,
    marked_card,
    participation_trophy,
    tax_collector,
    banana_peel,
    emergency_exit,
    mirror_mirror,
    amnesia_pills,
    counterfeit_cash,
    rubber_duck,
    double_or_nothing,
    divine_intervention,
};

pub const Playing = struct { rank: Rank, suit: Suit };

pub const Face = union(enum) {
    playing: Playing,
    trick: Trick,
};

pub const Card = struct {
    id: u16 = 0,
    face: Face,
    revealed: bool = false,
    seen_by: u8 = 0,
    bonus: bool = false,
};
