const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("widgets.zig");
const fx = @import("fx.zig");
const audio = @import("audio.zig");
const space = @import("space.zig");
const Table = @import("table.zig").Table;

const effects = pb.effects;
const View = pb.view.View;

const bubble_seconds = 2.6;
const tray: rl.Rectangle = .init(12, 498, 292, 212);
const console: rl.Rectangle = .init(980, 494, 290, 216);

pub fn opponents(t: *Table, view: View, live: bool) void {
    const skin = ui.assets.skin;
    const count = view.players.len;
    for (1..count) |step| {
        const seat: u8 = @intCast((view.seat + step) % count);
        const player = view.players[seat];
        const head = space.project(space.seat(step, count, 1.2, 2.15));
        const plate: rl.Rectangle = .init(@round(std.math.clamp(head.x - 92, 8, ui.width - 192)), @round(@max(48, head.y - 52)), 184, 58);
        const middle = plate.x + plate.width / 2;

        var targetable = !player.out and !player.folded;
        if (view.stack.len > 0) {
            const top = view.stack[view.stack.len - 1];
            if (top.user == seat or top.target == seat) targetable = false;
        }
        if (t.pending) |*pending| if (pending.needs.opponent and pending.target == null and targetable) {
            const knees = space.project(space.seat(step, count, 0.92, 0));
            const body: rl.Rectangle = .init(plate.x - 6, plate.y - 6, plate.width + 12, knees.y - plate.y + 12);
            const over = live and ui.hovered(body);
            const pulse: f32 = @floatCast(0.12 + @abs(@sin(rl.getTime() * 4)) * 0.12);
            rl.drawRectangleRounded(body, 0.1, 6, ui.red.fade(if (over) 0.4 else pulse));
            rl.drawRectangleRoundedLinesEx(body, 0.1, 6, 4, if (over) ui.gold else ui.red);
            if (over and rl.isMouseButtonPressed(.left)) pending.target = seat;
        };

        const quiet = player.out or player.folded;
        ui.frame(if (view.turn == seat) skin.plate_lit else skin.plate, plate, if (quiet) .init(165, 160, 180, 255) else .white);
        ui.text(plate.x + 14, plate.y + 6, 24, .left, if (quiet) ui.muted else ui.cream, "{s}", .{player.name});
        rl.drawTextureEx(ui.assets.chip, .init(plate.x + 14, plate.y + 33), 0, 1, .white);
        ui.text(plate.x + 35, plate.y + 29, 24, .left, if (quiet) ui.stone else ui.gold, "{d}", .{t.purse(seat)});
        rl.drawTextureEx(skin.icon_bag, .init(plate.x + 132, plate.y + 32), 0, 0.5, if (player.item_count > 0) .white else .init(150, 145, 165, 255));
        ui.text(plate.x + 153, plate.y + 29, 24, .left, if (player.item_count > 0) ui.cream else ui.stone, "{d}", .{player.item_count});
        if (view.turn == seat) {
            const bob: f32 = @floatCast(@abs(@sin(rl.getTime() * 4)) * 5);
            rl.drawTextureEx(skin.arrow, .init(middle - 16, plate.y - 25 + bob - 4), 0, 1, .white);
        }

        var y = plate.y + plate.height - 3;
        if (view.phase == .shop) {} else if (player.out) {
            _ = ui.tag(middle - 24, y, ui.stone, "OUT", .{});
            y += 20;
        } else if (player.folded) {
            _ = ui.tag(middle - 32, y, ui.stone, "FOLDED", .{});
            y += 20;
        }
        badges(player.status, middle, y);

        const showdown = view.phase == .showdown;
        if (showdown and !quiet and player.result != null and !t.cards.hidden[seat]) {
            const spot = space.project(space.seat(step, count, 0.8, 0.05));
            const name = pb.hand.names.get(player.result.?);
            const grown = ui.pop(rl.getTime() - t.reveal_at[seat] - 0.15, 0.4);
            if (grown > 0.05) ui.ribbon(spot.x, spot.y - 6, (ui.measure(24, "{s}", .{name}) + 84) * grown, if (player.won > 0) ui.orange else ui.purple, "{s}", .{name});
        } else if (player.bet > 0 and !showdown and view.phase != .shop) {
            const spot = space.project(space.seat(step, count, 0.52, 0));
            if (view.stack.len == 0 or @abs(spot.x - ui.width / 2) > 90) ui.title(spot.x + 28, spot.y - 14, 24, .left, ui.cream, "{d}", .{player.bet});
        }
    }
}

/// Drawn after everything else on the table so that chatter is never hidden behind a neighbour.
pub fn bubbles(t: *const Table, view: View) void {
    const count = view.players.len;
    for (1..count) |step| {
        const seat = (view.seat + step) % count;
        const elapsed = rl.getTime() - t.spoke_at[seat];
        if (elapsed > bubble_seconds) continue;
        var buffer: [32]u8 = undefined;
        const speaker = view.players[seat];
        // NPCs vary their patter. People only say what they mean.
        const mood = if (speaker.npc) (speaker.speech.count + seat) % 3 else 0;
        const words = t.quips[seat] orelse switch (speaker.speech.line) {
            .nothing => continue,
            .fold => ([_][]const u8{ "I'm out.", "Nope.", "Too rich for me." })[mood],
            .check => ([_][]const u8{ "Check.", "I'll wait.", "Mm-hm. Check." })[mood],
            .stay => ([_][]const u8{ "I'll stay.", "Perfect already.", "Happy with these." })[mood],
            .call => |amount| switch (mood) {
                0 => std.fmt.bufPrint(&buffer, "Call {d}.", .{amount}) catch continue,
                1 => "You're bluffing.",
                else => "I'll see that.",
            },
            .raise => |amount| switch (mood) {
                0 => std.fmt.bufPrint(&buffer, "Raise to {d}!", .{amount}) catch continue,
                1 => std.fmt.bufPrint(&buffer, "{d}. Scared?", .{amount}) catch continue,
                else => std.fmt.bufPrint(&buffer, "Make it {d}.", .{amount}) catch continue,
            },
            .all_in => ([_][]const u8{ "ALL IN!", "EVERYTHING!", "NO REGRETS!" })[mood],
            .swap => |cards| std.fmt.bufPrint(&buffer, "I'll take {d}.", .{cards}) catch continue,
        };
        const grown = ui.pop(elapsed, 0.25) * @as(f32, @floatCast(@min(1, (bubble_seconds - elapsed) * 6)));
        const head = space.project(space.seat(step, count, 1.2, 1.35));
        const right = head.x < ui.width / 2 + 10;
        const span = ui.measure(24, "{s}", .{words}) + 36;
        const anchor: rl.Vector2 = .init(head.x + (if (right) @as(f32, 62) else -62), head.y - 6);
        rl.gl.rlPushMatrix();
        rl.gl.rlTranslatef(anchor.x, anchor.y, 0);
        rl.gl.rlScalef(grown, grown, 1);
        const box: rl.Rectangle = .init(if (right) -14 else 14 - span, -58, span, 46);
        ui.frame(ui.assets.skin.bubble, box, .white);
        const tail = ui.assets.skin.bubble_tail;
        rl.drawTextureRec(tail, .init(0, 0, if (right) 24 else -24, 20), .init(if (right) 2 else -26, -16), .white);
        ui.text(box.x + span / 2, -48, 24, .center, ui.ink, "{s}", .{words});
        rl.gl.rlPopMatrix();
    }
}

fn badges(status: pb.game.Status, middle: f32, y: f32) void {
    const Badge = struct { shown: bool, color: rl.Color, words: []const u8 };
    var buffer: [16]u8 = undefined;
    const all = [_]Badge{
        .{ .shown = status.silenced, .color = ui.red, .words = "SILENCED" },
        .{ .shown = status.trophy, .color = ui.orange, .words = "TROPHY" },
        .{ .shown = status.double_or_nothing, .color = ui.purple, .words = "X2 OR 0" },
        .{ .shown = status.finders_keepers, .color = ui.green, .words = "KEEPER" },
        .{ .shown = status.counterfeit != null, .color = ui.green, .words = "FAKE CASH" },
        .{ .shown = status.dice > 1, .color = ui.blue, .words = std.fmt.bufPrint(&buffer, "RAISE X{d}", .{status.dice}) catch "" },
    };
    var total: f32 = 0;
    for (all) |badge| if (badge.shown) {
        total += ui.measure(16, "{s}", .{badge.words}) + 17;
    };
    var x = std.math.clamp(middle - total / 2, 6, ui.width - 6 - @min(total, ui.width - 12));
    for (all) |badge| if (badge.shown) {
        x += ui.tag(x, y, badge.color, "{s}", .{badge.words}) + 3;
    };
}

pub fn header(t: *Table, view: View) void {
    ui.ribbon(92, 8, 168, ui.purple, "Round {d}", .{view.round});
    const stages = [_][]const u8{ "First Bets", "Draw", "Final Bets", "Showdown" };
    const current: usize = @min(@backingInt(view.phase), 3);
    var x: f32 = 196;
    for (stages, 0..) |stage, i| {
        const done = i < current;
        if (i > 0) {
            rl.drawRectangleRec(.init(x + 2, 24, 16, 6), ui.ink);
            rl.drawRectangleRec(.init(x + 4, 26, 12, 2), if (i <= current) ui.gold else ui.stone);
            x += 20;
        }
        x += ui.tag(x, 16, if (i == current) ui.orange else if (done) ui.purple else .init(88, 80, 112, 255), "{s}", .{stage});
    }
    if (view.wild) |rank| ui.ribbon(1126, 8, 190, ui.purple, "Wild: {c}{s}", .{ std.ascii.toUpper(@tagName(rank)[0]), @tagName(rank)[1..] });
    if (ui.button(.init(1230, 10, 42, 44), .{ .color = ui.stone, .icon = ui.assets.skin.icon_pause }, "", .{})) t.paused = true;
}

pub fn feed(t: *const Table, view: View) void {
    const region: rl.Rectangle = .init(12, 372, 300, 120);
    const quiet = rl.getTime() - t.received_at - 5;
    const strength: f32 = if (ui.hovered(region)) 1 else @floatCast(std.math.clamp(1 - quiet, 0.35, 1));
    var bottom: f32 = region.y + region.height;
    rl.drawRectangleGradientH(0, @intFromFloat(region.y - 4), 330, @intFromFloat(region.height + 6), ui.ink.fade(0.72 * strength), ui.ink.fade(0));
    for (0..view.log.len) |age| {
        const line = view.log[view.log.len - 1 - age];
        const tall = ui.wrapped(0, 0, 290, 20, .blank, line);
        if (bottom - tall < region.y) break;
        bottom -= tall;
        const color = if (age == 0) ui.cream else ui.muted;
        _ = ui.wrapped(16, bottom, 290, 20, color.fade(strength * (1 - @as(f32, @floatFromInt(age)) * 0.13)), line);
    }
}

pub fn felt(t: *Table, view: View) void {
    if (view.pot > 0) {
        const pot = space.project(space.pot);
        const amount = t.purse(pb.game.max_players);
        const heat = audio.tension;
        const flicker: f32 = @floatCast(@sin(rl.getTime() * 9) * 0.06 + @sin(rl.getTime() * 5.3) * 0.05);
        rl.beginBlendMode(.additive);
        rl.drawCircleGradient(.init(pot.x, pot.y - 6), 60 + 110 * heat, ui.orange.fade(@max(0, 0.12 + heat * 0.45 + flicker * heat)), ui.orange.fade(0));
        rl.endBlendMode();
        if (rl.getRandomValue(0, 1000) < @as(i32, @intFromFloat(heat * 420 - 60))) fx.embers(.init(pot.x, pot.y - 12), 42, if (heat > 0.6) ui.red else ui.gold);
        const x = pot.x - @as(f32, if (view.stack.len > 0) 112 else 54);
        ui.title(x, pot.y - 40 - t.bump(view.pot, pb.game.max_players), 32 + t.bump(view.pot, pb.game.max_players), .right, ui.gold, "{d}", .{amount});
        ui.title(x, pot.y - 9, 16, .right, ui.cream, "POT", .{});
    }
    const deck = space.project(space.deck);
    ui.title(deck.x + 4, deck.y + 42, 20, .center, ui.cream, "{d} left", .{view.deck_count});
    if (view.stack.len == 0) return;

    const skin = ui.assets.skin;
    const top = view.stack[view.stack.len - 1];
    const name = if (top.effect == .raise) "Raise" else effects.info(top.effect).name;
    const span = @max(230, ui.measure(24, "{s}", .{name}) + 48);
    const slide = 1 - ui.pop(rl.getTime() - t.scene.stacked_at, 0.3);
    const box: rl.Rectangle = .init(736 + slide * 60, 262, span, 98);
    ui.frame(skin.panel, box, .white);
    ui.text(box.x + 22, box.y + 14, 20, .left, ui.muted, "{s} {s}", .{ view.players[top.user].name, if (top.effect == .raise) "wants to" else "plays" });
    if (top.effect == .raise)
        ui.text(box.x + 22, box.y + 34, 24, .left, ui.gold, "raise by {d}", .{top.effect.raise})
    else
        ui.text(box.x + 22, box.y + 34, 24, .left, ui.gold, "{s}", .{name});
    const y = box.y + 62;
    if (top.inverted) {
        ui.text(box.x + 22, y, 20, .left, ui.purple.brightness(0.3), "Outcome reversed!", .{});
    } else if (top.effect == .item and top.effect.item == .hot_potato and top.outcome != null) {
        ui.text(box.x + 22, y, 20, .left, ui.red.brightness(0.2), "{s}", .{if (top.outcome == 1) "Tick... tick..." else "...pfft?"});
    } else if (top.target) |target| {
        if (top.extra) |extra|
            ui.text(box.x + 22, y, 20, .left, ui.red.brightness(0.2), "on {s} + {s}", .{ view.players[target].name, view.players[extra].name })
        else
            ui.text(box.x + 22, y, 20, .left, ui.red.brightness(0.2), "on {s}", .{view.players[target].name});
    } else if (view.must_respond or view.others_responding) ui.text(box.x + 22, y, 20, .left, ui.muted, "any response?", .{});
}

pub fn wallet(t: *Table, view: View) void {
    const me = view.players[view.seat];
    const showdown = view.phase == .showdown;
    const box: rl.Rectangle = .init(ui.width / 2 - 214, 452, 428, 48);
    ui.frame(if (view.turn == view.seat) ui.assets.skin.plate_lit else ui.assets.skin.plate, box, .white);
    ui.portrait(ui.assets.avatars[me.avatar], .init(box.x - 10, box.y - 8, 62, 62), view.turn == view.seat, if (me.folded or me.out) .init(140, 140, 155, 255) else .white);
    rl.drawTextureEx(ui.assets.chip, .init(box.x + 62, box.y + 8), 0, 2, .white);
    const bump = t.bump(me.chips, view.seat);
    ui.text(box.x + 100, box.y + 7 - bump / 2, 32 + bump, .left, if (bump > 2) ui.cream else ui.gold, "{d}", .{t.purse(view.seat)});
    if (me.bet > 0 and !showdown) ui.text(box.x + 190, box.y + 14, 20, .left, ui.muted, "in for {d}", .{me.bet});
    const state = if (me.out) "Out" else if (me.folded) "Folded" else if (me.result) |result| pb.hand.names.get(result) else "";
    const glow: f32 = @floatCast(@max(0, 1 - (rl.getTime() - t.improved_at) / 1.6));
    ui.text(box.x + box.width - 18, box.y + 12 - glow * 5, 24 + glow * 12, .right, if (me.folded or me.out) ui.stone else if (glow > 0) ui.gold else ui.cream, "{s}", .{state});
    badges(me.status, ui.width / 2, box.y + box.height - 5);
}

pub fn inventory(t: *Table, view: View, live: bool) void {
    ui.frame(ui.assets.skin.panel, tray, .white);
    for (0..pb.game.max_items) |slot| {
        const box: rl.Rectangle = .init(tray.x + 18 + @as(f32, @floatFromInt(slot % 3)) * 87, tray.y + 18 + @as(f32, @floatFromInt(slot / 3)) * 90, 82, 86);
        const held = if (slot < view.items.len) view.items[slot] else {
            ui.frame(ui.assets.skin.slot, box, .white);
            continue;
        };
        const over = live and ui.hovered(box);
        const lift: f32 = if (held.playable and over) -4 else 0;
        ui.frame(if (held.playable) ui.assets.skin.slot_lit else ui.assets.skin.slot, .init(box.x, box.y + lift, box.width, box.height), .white);
        rl.drawTextureEx(ui.assets.items.get(held.item), .init(box.x + 5, box.y + 7 + lift), 0, 1.5, if (held.playable) .white else .init(158, 152, 176, 255));
        if (over) t.tooltip = .{ .item = held.item };
        if (over and held.playable and rl.isMouseButtonPressed(.left)) t.begin(view, .{ .item = held.item }, .{ .item = held.item });
    }
    if (view.items.len == 0) {
        ui.title(tray.x + tray.width / 2, tray.y + 84, 24, .center, ui.muted, "No items yet", .{});
        ui.title(tray.x + tray.width / 2, tray.y + 110, 16, .center, ui.stone, "The shop opens after each round", .{});
    }
}

fn prompt(comptime fmt: []const u8, args: anytype) void {
    ui.ribbon(ui.width / 2, 402, ui.measure(24, fmt, args) + 110, ui.red, fmt, args);
}

/// Everything the viewer can press. The console slides out of the way when there is nothing to decide.
pub fn actions(t: *Table, view: View) void {
    const skin = ui.assets.skin;
    const me = view.players[view.seat];
    const deciding = t.pending != null or view.must_respond or view.my_turn or view.phase == .showdown;
    t.console += ((if (deciding) @as(f32, 1) else 0) - t.console) * (1 - @exp(-14 * rl.getFrameTime()));

    if (!deciding) {
        if (view.turn) |turn| if (turn != view.seat or view.stack.len > 0) {
            const player = view.players[turn];
            const box: rl.Rectangle = .init(1020, 654, 250, 54);
            ui.frame(skin.plate, box, .white);
            ui.portrait(ui.assets.avatars[player.avatar], .init(box.x - 6, box.y - 6, 60, 60), false, .white);
            const dots: usize = @intFromFloat(@mod(rl.getTime() * 2.5, 4));
            ui.text(box.x + 64, box.y + 14, 24, .left, ui.cream, "{s}{s}", .{ if (view.stack.len > 0) "Resolving" else "Thinking", "..."[0..dots] });
        };
        if (t.console < 0.02) return;
    }
    if (view.my_turn or view.must_respond) {
        const pulse: f32 = @floatCast(0.22 + @sin(rl.getTime() * 4) * 0.1);
        const edge = (if (view.must_respond) ui.blue else ui.gold).fade(pulse);
        rl.drawRectangleGradientV(0, 0, ui.width, 26, edge, edge.fade(0));
        rl.drawRectangleGradientV(0, ui.height - 26, ui.width, 26, edge.fade(0), edge);
        rl.drawRectangleGradientH(0, 0, 26, ui.height, edge, edge.fade(0));
        rl.drawRectangleGradientH(ui.width - 26, 0, 26, ui.height, edge.fade(0), edge);
    }
    const shift = (1 - t.console) * 250;
    const x = console.x + 18;
    const y = console.y + shift;
    const wide = console.width - 36;
    ui.frame(skin.panel, .init(console.x, y, console.width, console.height), .white);

    if (view.timeout_ms) |timeout| {
        const left = @as(f64, @floatFromInt(timeout)) - (rl.getTime() - t.received_at) * 1000;
        if (deciding and left < 6_000 and left > 0 and @mod(left, 1000) < rl.getFrameTime() * 1000) audio.play(.tick, 1);
        if (deciding and left < 20_000) {
            const box: rl.Rectangle = .init(console.x + console.width - 96, y - 34, 90, 38);
            ui.frame(skin.plate, box, .white);
            rl.drawTextureEx(skin.icon_clock, .init(box.x + 10, box.y + 7), 0, 0.75, .white);
            ui.text(box.x + 42, box.y + 7, 24, .left, if (left < 6_000) ui.red else ui.cream, "{d:.0}", .{@ceil(@max(0, left) / 1000)});
        }
    }

    if (t.pending) |*pending| {
        const name = effects.info(pending.effect).name;
        const wants_target = pending.needs.opponent and pending.target == null;
        const wants_card = !wants_target and pending.needs.card and pending.card == null;
        prompt("{s}", .{if (wants_target) "Choose a player" else if (wants_card) "Choose one of your cards" else "Choose a suit"});
        ui.text(console.x + console.width / 2, y + 20, 24, .center, ui.gold, "{s}", .{name});
        if (wants_target or wants_card) {
            const picture: ?rl.Texture2D = switch (pending.effect) {
                .item => |item| ui.assets.items.get(item),
                .trick => |trick| ui.assets.tricks.get(trick),
                .raise => null,
            };
            if (picture) |texture| rl.drawTextureEx(texture, .init(@round(console.x + (console.width - @as(f32, @floatFromInt(texture.width))) / 2), y + 46), 0, 1, .white);
        } else {
            const icons = [_]rl.Texture2D{ skin.suit_clubs, skin.suit_diamonds, skin.suit_hearts, skin.suit_spades };
            for (std.enums.values(pb.cards.Suit), icons, 0..) |suit, icon, i| {
                if (ui.button(.init(x + @as(f32, @floatFromInt(i)) * 64, y + 62, 60, 66), .{ .color = ui.cream, .icon = icon }, "", .{})) pending.suit = suit;
            }
        }
        if (ui.button(.init(x, y + 146, wide, 52), .{ .color = ui.stone, .icon = skin.icon_back }, "Cancel", .{})) t.pending = null;
        return;
    }

    if (view.must_respond) {
        prompt("Respond, or let it happen?", .{});
        _ = ui.wrapped(x + 4, y + 22, wide - 8, 20, ui.cream, "Play a glowing card or item now to interfere.");
        if (ui.button(.init(x, y + 128, wide, 66), .{ .color = ui.blue, .icon = skin.icon_pass }, "Let It Happen", .{})) t.session.send(.{ .action = .pass });
        return;
    }

    if (view.phase == .showdown) {
        const suspense = rl.getTime() < t.finale_at;
        const words = if (suspense) "Wait for it..." else if (me.ready) "Waiting for others..." else if (view.contested) "The cards are down!" else "Nobody else stayed in.";
        ui.text(console.x + console.width / 2, y + 40, 24, .center, ui.cream, "{s}", .{words});
        if (ui.button(.init(x, y + 128, wide, 66), .{ .color = ui.green, .icon = skin.icon_play, .enabled = !me.ready and !suspense }, "Continue", .{})) t.session.send(.{ .action = .ready });
        return;
    }
    if (!view.my_turn) return;

    if (view.phase == .draw) {
        var mask: u16 = 0;
        for (me.cards, 0..) |card, i| {
            const sprite = t.cards.sprites.get(card.id) orelse continue;
            if (sprite.selected) mask |= @as(u16, 1) << @intCast(i);
        }
        const count = @popCount(mask);
        prompt("Pick cards to trade in", .{});
        _ = ui.wrapped(x + 4, y + 22, wide - 8, 20, ui.cream, "Click the cards you don't want. Drag a trick upwards to play it.");
        const pressed = if (count == 0)
            ui.button(.init(x, y + 128, wide, 66), .{ .color = ui.green, .icon = skin.icon_check }, "Keep Them All", .{})
        else
            ui.button(.init(x, y + 128, wide, 66), .{ .color = ui.orange, .icon = skin.icon_trade }, "Trade In {d}", .{count});
        if (pressed) t.session.send(.{ .action = .{ .draw = mask } });
        return;
    }

    prompt("Your turn!", .{});
    const owed = view.current_bet - me.bet;
    const most = me.chips -| owed;
    const least = @min(view.min_raise, most);
    t.raise = std.math.clamp(t.raise, least, most);
    const can_raise = most > 0;
    const presets = [_]struct { label: []const u8, amount: u32 }{
        .{ .label = "Min", .amount = least },
        .{ .label = "1/2 Pot", .amount = view.pot / 2 },
        .{ .label = "Pot", .amount = view.pot },
        .{ .label = "Max", .amount = most },
    };
    var left = x;
    for (presets, [_]f32{ 52, 82, 56, 58 }) |preset, span| {
        const amount = std.math.clamp(preset.amount, least, most);
        if (ui.button(.init(left, y + 16, span, 34), .{ .color = if (t.raise == amount) ui.orange else ui.purple, .enabled = can_raise, .size = 16 }, "{s}", .{preset.label})) t.raise = amount;
        left += span + 2;
    }

    const track: rl.Rectangle = .init(x, y + 57, wide, 20);
    if (most > least and rl.isMouseButtonDown(.left) and rl.checkCollisionPointRec(ui.press_origin, .init(track.x - 10, track.y - 5, track.width + 20, track.height + 10))) {
        const ratio = std.math.clamp((rl.getMousePosition().x - track.x - 12) / (track.width - 24), 0, 1);
        const picked: u32 = least + @as(u32, @intFromFloat(ratio * @as(f32, @floatFromInt(most - least))));
        t.raise = if (ratio > 0.98) most else @max(least, picked - picked % 5);
    }
    const filled = if (most > least) @as(f32, @floatFromInt(t.raise - least)) / @as(f32, @floatFromInt(most - least)) else 1;
    rl.drawRectangleRounded(track, 1, 6, ui.ink);
    rl.drawRectangleRounded(.init(track.x + 3, track.y + 3, 18 + (track.width - 24) * filled, track.height - 6), 1, 6, if (can_raise) ui.orange else ui.stone);
    rl.drawTextureEx(ui.assets.chip, .init(track.x + (track.width - 32) * filled, track.y - 6), 0, 2, if (can_raise) .white else .gray);

    if (ui.button(.init(x, y + 86, wide, 56), .{ .color = ui.orange, .icon = skin.icon_raise, .enabled = can_raise }, "{s}{d}", .{ if (can_raise and t.raise == most) "All In " else "Raise +", t.raise })) t.session.send(.{ .action = .{ .raise = t.raise } });
    const half = wide / 2 - 2;
    const called = if (owed == 0)
        ui.button(.init(x, y + 146, half + 14, 54), .{ .color = ui.green, .icon = skin.icon_check }, "Check", .{})
    else
        ui.button(.init(x, y + 146, half + 14, 54), .{ .color = ui.green, .icon = skin.icon_call }, "Call {d}", .{@min(owed, me.chips)});
    if (called) t.session.send(.{ .action = .call });
    if (ui.button(.init(x + half + 18, y + 146, half - 14, 54), .{ .color = ui.red, .icon = skin.icon_fold }, "Fold", .{})) t.session.send(.{ .action = .fold });
}

pub fn celebration(t: *const Table, view: View) void {
    const elapsed = rl.getTime() - t.finale_at;
    var winners: usize = 0;
    var best: usize = 0;
    for (view.players, 0..) |player, i| {
        if (player.won > view.players[best].won) best = i;
    }
    const winner = view.players[best];
    if (winner.won == 0) return;
    for (view.players) |player| winners += @intFromBool(player.won == winner.won);

    const mine = view.players[view.seat].won == winner.won;
    const grown = ui.pop(elapsed - 0.25, 0.45);
    if (grown <= 0.02) return;
    rl.gl.rlPushMatrix();
    rl.gl.rlTranslatef(ui.width / 2, 378, 0);
    rl.gl.rlScalef(grown, grown, 1);
    if (winners > 1)
        ui.title(0, -26, 48, .center, ui.gold, "Split pot!", .{})
    else if (mine)
        ui.title(0, -26, 48, .center, ui.gold, "You win {d}!", .{winner.won})
    else
        ui.title(0, -26, 48, .center, ui.cream, "{s} wins {d}", .{ winner.name, winner.won });
    rl.gl.rlPopMatrix();
    if (mine) ui.confetti(elapsed - 0.2);
}
