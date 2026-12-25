const std = @import("std");
const rl = @import("raylib");
const cards = @import("poketboy").cards;

/// Interface pieces. Every field is loaded from the texture of the same name in `assets/skin`.
pub const Skin = struct {
    panel: rl.Texture2D,
    plate: rl.Texture2D,
    plate_lit: rl.Texture2D,
    slot: rl.Texture2D,
    slot_lit: rl.Texture2D,
    button: rl.Texture2D,
    button_down: rl.Texture2D,
    ribbon: rl.Texture2D,
    bubble: rl.Texture2D,
    bubble_tail: rl.Texture2D,
    awning: rl.Texture2D,
    arrow: rl.Texture2D,
    icon_fold: rl.Texture2D,
    icon_check: rl.Texture2D,
    icon_call: rl.Texture2D,
    icon_raise: rl.Texture2D,
    icon_trade: rl.Texture2D,
    icon_pass: rl.Texture2D,
    icon_bag: rl.Texture2D,
    icon_pause: rl.Texture2D,
    icon_play: rl.Texture2D,
    icon_person: rl.Texture2D,
    icon_door: rl.Texture2D,
    icon_crown: rl.Texture2D,
    icon_back: rl.Texture2D,
    icon_world: rl.Texture2D,
    icon_star: rl.Texture2D,
    icon_clock: rl.Texture2D,
    icon_sound: rl.Texture2D,
    icon_music: rl.Texture2D,
    suit_clubs: rl.Texture2D,
    suit_diamonds: rl.Texture2D,
    suit_hearts: rl.Texture2D,
    suit_spades: rl.Texture2D,
};

pub const Assets = struct {
    skin: Skin,
    font: rl.Font,
    vignette: rl.Texture2D,
    playing: std.EnumArray(cards.Suit, std.EnumArray(cards.Rank, rl.Texture2D)),
    tricks: std.EnumArray(cards.Trick, rl.Texture2D),
    items: std.EnumArray(cards.Item, rl.Texture2D),
    avatars: [6]rl.Texture2D,
    dice: [6]rl.Texture2D,
    coin: [2]rl.Texture2D,
    back: rl.Texture2D,
    felt: rl.Texture2D,
    wood: rl.Texture2D,
    wall: rl.Texture2D,
    chip: rl.Texture2D,
    logo: rl.Texture2D,

    pub fn load() !Assets {
        @setEvalBranchQuota(20_000);
        var a: Assets = undefined;
        inline for (comptime std.enums.values(cards.Suit)) |suit| inline for (comptime std.enums.values(cards.Rank)) |rank|
            a.playing.getPtr(suit).set(rank, try texture("cards/" ++ @tagName(rank) ++ "_" ++ @tagName(suit)));
        inline for (comptime std.enums.values(cards.Trick)) |trick| a.tricks.set(trick, try texture("tricks/" ++ @tagName(trick)));
        inline for (comptime std.enums.values(cards.Item)) |item| a.items.set(item, try texture("items/" ++ @tagName(item)));
        inline for (&a.avatars, 0..) |*avatar, i| avatar.* = try texture(std.fmt.comptimePrint("ui/avatar_{d}", .{i}));
        inline for (&a.dice, 1..) |*die, i| die.* = try texture(std.fmt.comptimePrint("ui/die_{d}", .{i}));
        a.coin = .{ try texture("ui/coin_tails"), try texture("ui/coin_heads") };
        inline for (comptime std.meta.fieldNames(Skin)) |name| @field(a.skin, name) = try texture("skin/" ++ name);
        a.font = try rl.loadFontFromMemory(".ttf", @embedFile("../assets/fonts/GMSN.ttf"), 64, null);
        rl.genTextureMipmaps(&a.font.texture);
        rl.setTextureFilter(a.font.texture, .trilinear);
        const shade = rl.genImageGradientRadial(256, 256, 0.6, .init(16, 10, 28, 0), .init(16, 10, 28, 140));
        defer rl.unloadImage(shade);
        a.vignette = try rl.loadTextureFromImage(shade);
        rl.setTextureFilter(a.vignette, .bilinear);
        a.back = try texture("ui/back");
        a.felt = try texture("ui/felt");
        a.chip = try texture("ui/chip");
        a.logo = try texture("ui/logo");
        a.wood = try texture("ui/wood");
        a.wall = try texture("ui/wall");
        for ([_]rl.Texture2D{ a.felt, a.wood, a.wall }) |tile| rl.setTextureWrap(tile, .repeat);
        return a;
    }

    fn texture(comptime path: []const u8) !rl.Texture2D {
        const image = try rl.loadImageFromMemory(".png", @embedFile("../assets/" ++ path ++ ".png"));
        defer rl.unloadImage(image);
        return rl.loadTextureFromImage(image);
    }

    pub fn face(a: *const Assets, shown: ?cards.Face) rl.Texture2D {
        return switch (shown orelse return a.back) {
            .playing => |p| a.playing.getPtrConst(p.suit).get(p.rank),
            .trick => |trick| a.tricks.get(trick),
        };
    }
};
