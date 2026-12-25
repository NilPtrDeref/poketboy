//! Compares what just happened with what the table looked like before, and makes a fuss about the difference.
const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("widgets.zig");
const fx = @import("fx.zig");
const audio = @import("audio.zig");
const space = @import("space.zig");
const Table = @import("table.zig").Table;

const View = pb.view.View;

/// The parts of the last view that are worth comparing. Views themselves don't outlive the next message.
pub const Seen = struct {
    phase: pb.game.Phase,
    pot: u32,
    my_turn: bool,
    must_respond: bool,
    result: ?pb.hand.Category,
    depth: usize,
    top: ?pb.game.Play,
    players: [pb.game.max_players]struct { chips: u32 = 0, bet: u32 = 0, out: bool = false, potatoes: u8 = 0, speech: u32 = 0 } = @splat(.{}),

    pub fn of(view: View) Seen {
        var seen: Seen = .{
            .phase = view.phase,
            .pot = view.pot,
            .my_turn = view.my_turn,
            .must_respond = view.must_respond,
            .result = view.players[view.seat].result,
            .depth = view.stack.len,
            .top = if (view.stack.len > 0) view.stack[view.stack.len - 1] else null,
        };
        for (view.players, 0..) |p, i| seen.players[i] = .{ .chips = p.chips, .bet = p.bet, .out = p.out, .potatoes = p.potatoes, .speech = p.speech.count };
        return seen;
    }
};

const ouch = [_][]const u8{ "Hey!", "Rude.", "Oh, come ON.", "I felt that.", "Seriously?", "Not cool." };
const gloat = [_][]const u8{ "Pay up!", "Too easy.", "Come to papa.", "Read 'em and weep.", "I do love this game." };
const sulk = [_][]const u8{ "Rigged.", "Unbelievable.", "I had plans for that.", "Next time...", "Who dealt this?" };

/// The middle of the table, where played cards and items hover.
pub fn stagePoint() rl.Vector2 {
    return space.project(.init(0, 1.1, 0.35));
}

/// Where a player is on screen, from 0 at the middle of the table to 1.2 at their face.
pub fn spot(view: View, seat: usize, reach: f32) rl.Vector2 {
    const step = (seat + view.players.len - view.seat) % view.players.len;
    if (step == 0) return if (reach > 0.6) .init(ui.width / 2 - 140, 476) else space.project(.init(-1.3, 0, 0.5));
    return space.project(space.seat(step, view.players.len, reach, if (reach > 1) 1.2 else 0.1));
}

pub fn react(t: *Table, view: View) void {
    const was = t.seen orelse return fx.announce(ui.purple, "Round {d}", .{view.round});
    const now = rl.getTime();
    const pot = space.project(space.pot);
    const dealt = view.phase == .bet_one and was.phase != .bet_one;

    if (view.phase != was.phase) {
        t.scene.cheer = 0;
        switch (view.phase) {
            .bet_one => fx.announce(ui.purple, "Round {d}", .{view.round}),
            .draw => fx.announce(ui.blue, "Time to Draw", .{}),
            .bet_two => fx.announce(ui.orange, "Final Bets", .{}),
            .showdown => if (view.contested) {
                fx.announce(ui.red, "Showdown!", .{});
                audio.play(.drum, 1);
            },
            .shop => {
                fx.clear();
                audio.play(.register, 0.8);
            },
            .game_over => {
                fx.clear();
                audio.play(if (view.players[view.seat].out) .lose else .win, 1);
                if (!view.players[view.seat].out) fx.flash(ui.gold, 0.5);
            },
        }
        if (view.phase == .draw or view.phase == .bet_two or view.phase == .bet_one) audio.play(.whoosh, 0.8);
    }

    for (view.players, 0..) |player, seat| {
        const old = was.players[seat];
        const mine = seat == view.seat;
        const spoke = player.speech.count != old.speech;
        const bank = spot(view, seat, 0.75);
        const face = spot(view, seat, 1.2);
        const above: rl.Vector2 = if (mine) .init(face.x + 60, face.y - 56) else face;

        if (spoke) {
            t.spoke_at[seat] = now;
            t.quips[seat] = null;
            t.scene.hop_at[seat] = now;
            switch (player.speech.line) {
                .nothing => {},
                .check, .stay => audio.play(.knock, 1),
                .fold => audio.play(.fold, 1),
                .call => {},
                .swap => audio.play(.card, 0.8),
                .raise => audio.play(.raise, 1),
                .all_in => {
                    audio.play(.all_in, 1);
                    fx.slam(ui.red, "All in!", .{});
                    fx.flash(ui.red, 0.3);
                    fx.shake(0.6);
                },
            }
        }
        if (dealt and !player.out) fx.toss(bank, pot, 2, @as(f32, @floatFromInt(seat)) * 0.05, null);
        if (player.bet > old.bet) fx.toss(bank, spot(view, seat, 0.52), @min(10, 1 + (player.bet - old.bet) / 20), 0, null);
        if (player.bet == 0 and old.bet > 0 and !dealt) fx.toss(spot(view, seat, 0.52), pot, @min(8, 1 + old.bet / 20), 0.1, null);

        if (player.chips > old.chips and !dealt) {
            const gain = player.chips - old.chips;
            fx.toss(pot, bank, std.math.clamp(gain / 15, 3, 26), 0.1, null);
            fx.number(above, ui.gold, "+{d}", .{gain});
        } else if (player.chips < old.chips and !dealt and !spoke) {
            const loss = old.chips - player.chips;
            if (view.phase == .shop) {
                if (mine) {
                    audio.play(.register, 1);
                    fx.number(.init(1070, 232), ui.red, "-{d}", .{loss});
                }
            } else {
                fx.number(above, ui.red, "-{d}", .{loss});
                t.scene.hurt_at[seat] = now;
            }
        }
        if (player.potatoes > old.potatoes) {
            audio.play(.tick, 0.8);
            t.scene.hurt_at[seat] = now;
        }
        if (player.out and !old.out) {
            fx.burst(face, ui.stone, 40, 380);
            fx.slam(ui.red, "{s} is broke!", .{player.name});
            audio.play(.boom, 1.5);
            fx.shake(0.4);
        }
        if (player.won > 0 and t.scene.cheer & @as(u8, 1) << @intCast(seat) == 0) {
            t.scene.cheer |= @as(u8, 1) << @intCast(seat);
            fx.burst(face, ui.gold, 60, 460);
            if (mine) {
                audio.play(.win, 1);
                fx.flash(ui.gold, 0.4);
                fx.shake(0.35);
            }
            if (player.npc) t.quip(seat, &gloat, 0.4);
        } else if (view.phase == .showdown and view.contested and player.npc and !player.folded and !player.out and player.won == 0 and view.pot == 0 and was.pot > 0) t.quip(seat, &sulk, 0.9);
    }

    if (view.phase == .bet_one or view.phase == .draw or view.phase == .bet_two) {
        const top: ?pb.game.Play = if (view.stack.len > 0) view.stack[view.stack.len - 1] else null;
        const replaced = view.stack.len == was.depth and top != null and !std.meta.eql(top.?.effect, was.top.?.effect);
        if (was.top) |old| if (view.stack.len < was.depth or replaced) resolve(t, view, was, old);
        if (top) |play| {
            const fresh = view.stack.len > was.depth or replaced;
            if (fresh) {
                t.scene.thrown_by = play.user;
                t.scene.stacked_at = now;
                t.scene.hop_at[play.user] = now;
                if (play.effect != .raise) {
                    audio.play(.whoosh, 1.15);
                    fx.shake(0.12);
                }
            }
            if (play.outcome != null and (fresh or (view.stack.len == was.depth and !std.meta.eql(play.outcome, was.top.?.outcome)))) switch (play.effect.item) {
                .loaded_dice => audio.play(.dice, 1),
                .hot_potato => audio.play(.tick, 0.7),
                else => audio.play(.coin, 1),
            };
        }
    }

    if (view.must_respond and !was.must_respond) audio.play(.alert, 1);
    if (view.my_turn and !was.my_turn) audio.play(.turn, 1);
    if (view.phase == .bet_two and was.phase != .showdown) if (view.players[view.seat].result) |result| {
        const strength: u32 = @backingInt(result);
        if (!view.players[view.seat].folded and strength > @backingInt(was.result orelse .nothing) and strength >= 3) {
            audio.play(.magic, 0.8 + @as(f32, @floatFromInt(strength)) * 0.05);
            fx.burst(.init(ui.width / 2, 520), ui.gold, @min(90, strength * 14), 420);
            t.improved_at = now;
        }
    };
}

/// The moment an item or trick takes effect.
fn resolve(t: *Table, view: View, was: Seen, play: pb.game.Play) void {
    if (play.effect == .raise) return;
    const info = pb.effects.info(play.effect);
    const color = ui.rarity.get(info.rarity)[0];
    const center = stagePoint();
    const weight: f32 = @floatFromInt(@backingInt(info.rarity));
    fx.burst(center, color, 24 + @as(usize, @intFromFloat(weight)) * 22, 340 + weight * 90);
    fx.shake(0.15 + weight * 0.12);
    fx.flash(color, 0.1 + weight * 0.07);
    for ([_]?u8{ play.target, play.extra }) |maybe| if (maybe) |target| {
        if (target == play.user) continue;
        fx.toss(center, spot(view, target, 1.2), 12, 0, color);
        t.scene.hurt_at[target] = rl.getTime() + 0.3;
        if (view.players[target].npc) t.quip(target, &ouch, 0.35);
    };

    var word: []const u8 = "";
    var sound: audio.Sound = .magic;
    switch (play.effect) {
        .raise => {},
        .item => |item| switch (item) {
            .lucky_penny => {
                if (play.outcome == null) return;
                const doubled = view.pot > was.pot;
                word = if (doubled) "Doubled!" else "Halved!";
                sound = if (doubled) .win else .lose;
                if (doubled) fx.burst(space.project(space.pot), ui.gold, 70, 520);
            },
            .loaded_dice => if (play.outcome) |_| return fx.slam(ui.orange, "Raise x{d}!", .{view.players[play.user].status.dice}) else return,
            .hot_potato => if (play.outcome) |outcome| {
                if ((outcome == 1) == play.inverted) {
                    word = "Pfft.";
                    sound = .fold;
                } else {
                    word = "BOOM!";
                    sound = .boom;
                    fx.flash(ui.orange, 0.6);
                    fx.shake(1);
                    fx.burst(spot(view, play.user, 1.2), ui.orange, 130, 720);
                    fx.burst(spot(view, play.user, 1.2), ui.red, 60, 460);
                }
            } else {
                word = "Catch!";
            },
            .sticky_fingers => word = "Yoink!",
            .pocket_ace => word = "Pocket Ace!",
            .suspicious_sunglasses => word = "I see you...",
            .communism => word = "Our pot!",
            .the_ol_switcheroo => word = "Switcheroo!",
            .marked_card => word = "Marked!",
            .participation_trophy => word = "Everyone's a winner!",
            .tax_collector => {
                word = "Tax time!";
                sound = .register;
            },
            .banana_peel => word = "Watch your step!",
            .emergency_exit => {
                word = "Bye!";
                sound = .whoosh;
            },
            .mirror_mirror => return,
            .amnesia_pills => word = "Who am I?",
            .counterfeit_cash => if (play.outcome) |outcome| {
                const caught = (outcome == 0) != play.inverted;
                word = if (caught) "Busted!" else "Smooth.";
                sound = if (caught) .lose else .register;
            } else {
                word = "Fresh ink!";
            },
            .rubber_duck => {
                word = "Quack!";
                sound = .quack;
            },
            .double_or_nothing => word = "Double or nothing!",
            .divine_intervention => {
                fx.flash(ui.cream, 0.6);
                audio.play(.magic, 0.7);
                audio.play(.reveal, 0.8);
                const rank = @tagName(view.wild orelse return);
                return fx.slam(ui.gold, "Wild {c}{s}!", .{ std.ascii.toUpper(rank[0]), rank[1..] });
            },
        },
        .trick => |trick| switch (trick) {
            .counterspell => {
                word = "Denied!";
                sound = .zap;
            },
            .no_u => {
                word = "No U!";
                sound = .zap;
            },
            .yoink => word = "Yoink!",
            .copycat => return,
            .butterfingers => {
                word = "Oops!";
                sound = .fold;
            },
            .objection => {
                word = "Objection!";
                sound = .all_in;
                fx.shake(0.5);
            },
            .fine_print => word = "Read the fine print!",
            .second_opinion => word = "Roll it again!",
            .sleight_of_hand => word = "Presto!",
            .peekaboo => word = "Peekaboo!",
            .silence => {
                word = "Shhh!";
                sound = .zap;
            },
            .finders_keepers => word = "Dibs!",
            .delayed_reaction => word = "Later...",
            .collateral_damage => {
                word = "You too!";
                sound = .boom;
            },
            .out_of_turn => word = "My turn!",
            .chaos_theory => {
                word = "CHAOS!";
                sound = .boom;
                for ([_]rl.Color{ ui.red, ui.green, ui.blue, ui.purple, ui.gold }) |extra| fx.burst(center, extra, 24, 600);
            },
        },
    }
    audio.play(sound, 1);
    fx.slam(if (info.rarity == .common) ui.cream else color.brightness(0.2), "{s}", .{word});
}
