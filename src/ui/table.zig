const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("widgets.zig");
const hud = @import("hud.zig");
const shop = @import("shop.zig");
const fx = @import("fx.zig");
const audio = @import("audio.zig");
const drama = @import("drama.zig");
const space = @import("space.zig");
const CardViews = @import("card_view.zig").CardViews;
const Scene = @import("scene.zig").Scene;

const effects = pb.effects;
const View = pb.view.View;

const Pending = struct {
    source: pb.game.Source,
    effect: effects.Effect,
    needs: effects.Needs,
    target: ?u8 = null,
    card: ?u16 = null,
    suit: ?pb.cards.Suit = null,
};

pub const Table = struct {
    cards: CardViews,
    scene: *Scene,
    session: *pb.Session,
    revision: u32 = 0,
    received_at: f64 = 0,
    /// What the players are shown, which trails behind the real view while a showdown plays out.
    shown: View = undefined,
    cast: [pb.game.max_players]pb.view.PlayerView = undefined,
    seen: ?drama.Seen = null,
    phase_since: f64 = 0,
    reveal_at: [pb.game.max_players]f64 = @splat(0),
    finale_at: f64 = 0,
    held: ?drama.Seen = null,
    settled: bool = true,
    improved_at: f64 = -100,
    quips: [pb.game.max_players]?[]const u8 = @splat(null),
    spoke_at: [pb.game.max_players]f64 = @splat(-100),
    /// Displayed chip counts, which roll towards the real ones. The last entry is the pot.
    purses: [pb.game.max_players + 1]f32 = @splat(0),
    console: f32 = 0,
    raise: u32 = 0,
    pending: ?Pending = null,
    paused: bool = false,
    leave: bool = false,
    quit: bool = false,
    tooltip: ?effects.Effect = null,

    pub fn reset(t: *Table) void {
        t.cards.clear();
        t.scene.cheer = 0;
        t.* = .{ .cards = t.cards, .scene = t.scene, .session = t.session };
    }

    pub fn purse(t: *const Table, index: usize) u32 {
        return @intFromFloat(@round(t.purses[index]));
    }

    /// How much bigger a number should look while it is still counting up or down.
    pub fn bump(t: *const Table, amount: u32, index: usize) f32 {
        return @min(8, @abs(@as(f32, @floatFromInt(amount)) - t.purses[index]) * 0.4);
    }

    pub fn quip(t: *Table, seat: usize, lines: []const []const u8, wait: f64) void {
        t.quips[seat] = lines[@intCast(rl.getRandomValue(0, @intCast(lines.len - 1)))];
        t.spoke_at[seat] = rl.getTime() + wait;
    }

    /// Handles input for the hand and paints the room. Must run before anything is drawn to the window.
    pub fn update(t: *Table, latest: View, zoom: f32) !void {
        const now = rl.getTime();
        var view = latest;
        var changed = t.revision != t.session.revision;
        if (changed and view.phase == .showdown and (t.seen == null or t.seen.?.phase != .showdown)) {
            // Hands are turned over one by one, from the weakest to the winner.
            t.finale_at = now + 0.35;
            var left: usize = 0;
            for (view.players, 0..) |player, seat| {
                t.cards.hidden[seat] = view.contested and seat != view.seat and !player.folded and player.result != null;
                left += @intFromBool(t.cards.hidden[seat]);
            }
            var queued = t.cards.hidden;
            t.finale_at += if (left > 0) 0.9 else 0;
            while (left > 0) : (left -= 1) {
                var next: usize = 0;
                var lowest: u64 = std.math.maxInt(u64);
                for (view.players, 0..) |player, seat| if (queued[seat]) {
                    const worth = @as(u64, player.won) * 16 + @backingInt(player.result.?);
                    if (worth < lowest) {
                        lowest = worth;
                        next = seat;
                    }
                };
                queued[next] = false;
                t.reveal_at[next] = t.finale_at;
                t.finale_at += if (left == 2) 1.2 else 0.85;
            }
            if (t.seen) |seen| t.held = seen;
        }
        if (view.phase == .showdown and now < t.finale_at) {
            for (view.players, 0..) |player, seat| {
                t.cast[seat] = player;
                t.cast[seat].won = 0;
                if (t.held) |held| {
                    t.cast[seat].chips = held.players[seat].chips;
                    t.cast[seat].out = held.players[seat].out;
                }
            }
            view.players = t.cast[0..view.players.len];
            view.log = &.{};
            if (t.held) |held| view.pot = held.pot;
            t.settled = false;
        } else if (!t.settled) {
            t.settled = true;
            changed = true;
        }
        t.shown = view;
        for (view.players, 0..) |player, seat| if (t.cards.hidden[seat] and (view.phase != .showdown or now >= t.reveal_at[seat])) {
            t.cards.hidden[seat] = false;
            if (view.phase != .showdown) continue;
            const strength: f32 = @floatFromInt(@backingInt(player.result orelse .nothing));
            audio.play(.reveal, 0.75 + strength * 0.07);
            fx.shake(0.1 + strength * 0.06);
            t.scene.hop_at[seat] = now;
            if (strength >= 5) {
                fx.slam(ui.gold, "{s}!", .{pb.hand.names.get(player.result.?)});
                fx.burst(drama.spot(view, seat, 0.8), ui.gold, 50, 420);
            }
        };

        const me = view.players[view.seat];
        if (changed) {
            if (t.revision != t.session.revision) t.received_at = now;
            t.revision = t.session.revision;
            try t.cards.sync(view);
            if (t.seen == null or t.seen.?.phase != view.phase) t.phase_since = now;
            if (t.seen == null) for (view.players, 0..) |player, seat| {
                t.purses[seat] = @floatFromInt(player.chips);
            };
            drama.react(t, view);
            t.seen = .of(view);
            if (t.pending) |pending| {
                const usable = switch (pending.source) {
                    .item => |item| for (view.items) |held| {
                        if (held.item == item) break held.playable;
                    } else false,
                    .trick => |id| for (me.cards) |card| {
                        if (card.id == id) break card.playable;
                    } else false,
                };
                if (!usable) t.pending = null;
            }
        }
        const ease = 1 - @exp(-7 * rl.getFrameTime());
        for (&t.purses, 0..) |*shown, i| {
            const amount: f32 = @floatFromInt(if (i == pb.game.max_players) view.pot else if (i < view.players.len) view.players[i].chips else 0);
            shown.* += (amount - shown.*) * ease;
            if (@abs(amount - shown.*) < 0.5) shown.* = amount;
        }
        const betting = view.phase == .bet_one or view.phase == .draw or view.phase == .bet_two or now < t.finale_at;
        const stakes = @as(f32, @floatFromInt(view.pot)) / @as(f32, @floatFromInt(view.ante * 70));
        audio.tension += ((if (betting) std.math.clamp(stakes, 0, 1) else 0) - audio.tension) * (1 - @exp(-2 * rl.getFrameTime()));
        audio.hush = view.phase == .showdown and now < t.finale_at or view.phase == .game_over;

        t.tooltip = null;
        if (rl.isKeyPressed(.escape)) {
            if (t.pending != null) t.pending = null else t.paused = !t.paused;
        }
        if (rl.isMouseButtonPressed(.right)) t.pending = null;
        if (rl.isKeyPressed(.m)) {
            audio.sound_on = !audio.sound_on;
            audio.music_on = audio.sound_on;
        }

        const overlay = t.paused or view.phase == .shop or view.phase == .game_over;
        const choosing_card = if (t.pending) |pending| pending.needs.card and pending.card == null else false;
        if (t.cards.update(view, !overlay)) |event| {
            const id = switch (event) {
                inline else => |id| id,
            };
            const card = for (me.cards) |card| {
                if (card.id == id) break card;
            } else unreachable;
            if (choosing_card) {
                const legal = !t.pending.?.needs.suit or card.face.? == .playing;
                const itself = t.pending.?.source == .trick and t.pending.?.source.trick == id;
                if (legal and !itself) t.pending.?.card = id;
            } else if (event == .clicked and view.phase == .draw and view.my_turn) {
                const sprite = t.cards.sprites.getPtr(id).?;
                sprite.selected = !sprite.selected;
            } else if (card.playable) t.begin(view, .{ .trick = id }, .{ .trick = card.face.?.trick });
        }

        // The viewer leans very slightly towards the mouse.
        const mouse = rl.getMousePosition();
        const lean = 1 - @exp(-4 * rl.getFrameTime());
        const across = std.math.clamp(mouse.x / ui.width - 0.5, -0.5, 0.5);
        const down = std.math.clamp(mouse.y / ui.height - 0.5, -0.5, 0.5);
        const seat = space.chair.position.add(.init(across * 0.7, -down * 0.3, 0));
        space.camera.position = space.camera.position.add(seat.subtract(space.camera.position).scale(lean));

        // It also pushes in on whatever matters most.
        var aim = space.chair.target;
        var zoomed: f32 = if (view.stack.len > 0 and view.stack[view.stack.len - 1].effect != .raise) 41.5 else 44;
        if (view.phase == .showdown and now < t.finale_at) {
            var soonest: f64 = std.math.floatMax(f64);
            for (1..view.players.len) |step| {
                const other = (view.seat + step) % view.players.len;
                if (t.reveal_at[other] + 0.45 < now or t.reveal_at[other] >= soonest or t.reveal_at[other] < t.phase_since) continue;
                soonest = t.reveal_at[other];
                aim = space.chair.target.lerp(space.seat(step, view.players.len, 0.9, 0.6), 0.4);
                zoomed = 37;
            }
        }
        space.camera.target = space.camera.target.add(aim.subtract(space.camera.target).scale(lean));
        space.camera.fovy += (zoomed - space.camera.fovy) * lean;
        try t.scene.render(view, &t.cards, zoom);
    }

    pub fn draw(t: *Table) void {
        const view = t.shown;
        const me = view.players[view.seat];
        const overlay = t.paused or view.phase == .shop or view.phase == .game_over;
        const choosing_card = if (t.pending) |pending| pending.needs.card and pending.card == null else false;
        t.scene.present();

        if (view.phase != .shop and view.phase != .game_over) {
            hud.header(t, view);
            hud.opponents(t, view, !overlay);
            hud.feed(t, view);
            hud.felt(t, view);
            t.cards.draw(ui.assets, view, choosing_card);
            hud.wallet(t, view);
            if (t.cards.hovered) |id| for (me.cards) |card| {
                if (card.id == id and card.face.? == .trick) t.tooltip = .{ .trick = card.face.?.trick };
            };
            hud.inventory(t, view, !overlay);
            hud.bubbles(t, view);
            if (view.phase == .showdown) hud.celebration(t, view);
            if (!overlay) hud.actions(t, view);
        } else if (view.phase == .shop) shop.draw(t, view, !t.paused);

        if (t.pending) |pending| {
            const ready = (!pending.needs.opponent or pending.target != null) and
                (!pending.needs.card or pending.card != null) and
                (!pending.needs.suit or pending.suit != null);
            if (ready) {
                t.session.send(.{ .action = .{ .play = .{ .source = pending.source, .target = pending.target, .card = pending.card, .suit = pending.suit } } });
                t.pending = null;
            }
        }
        if (t.tooltip) |effect| if (t.cards.drag == null) drawTooltip(effect);

        if (view.phase == .game_over) {
            rl.drawRectangle(0, 0, ui.width, ui.height, ui.ink.fade(0.55));
            const middle = ui.width / 2;
            const beaten = me.out and for (view.players) |player| {
                if (!player.out and !player.npc) break false;
            } else true;
            if (beaten) {
                rl.drawTextureEx(ui.assets.avatars[me.avatar], .init(middle - 112, 170), 0, 7, .init(130, 130, 150, 255));
                ui.ribbon(middle, 390, ui.measure(24, "{s}", .{me.name}) + 160, ui.stone, "{s}", .{me.name});
                ui.title(middle, 442, 64, .center, ui.red, "Busted!", .{});
                ui.title(middle, 516, 24, .center, ui.cream, "The game ended in round {d}.", .{view.round});
            } else {
                for (0..12) |ray| {
                    const turn: f32 = @floatCast(rl.getTime() * 14 + @as(f64, @floatFromInt(ray)) * 30);
                    rl.drawCircleSector(.init(middle, 290), 700, turn, turn + 15, 4, ui.gold.fade(0.13));
                }
                for (view.players) |player| if (!player.out) {
                    rl.drawTextureEx(ui.assets.avatars[player.avatar], .init(middle - 112, 190), 0, 7, .white);
                    rl.drawTextureEx(ui.assets.skin.icon_crown, .init(middle - 64, 78), 0, 4, .white);
                    ui.ribbon(middle, 410, ui.measure(24, "{s}", .{player.name}) + 160, ui.red, "{s}", .{player.name});
                    ui.title(middle, 466, 64, .center, ui.gold, "Wins it all!", .{});
                };
                ui.confetti(@mod(rl.getTime() - t.phase_since, 5));
            }
            if (ui.button(.init(middle - 150, 570, 300, 68), .{ .color = ui.green, .icon = ui.assets.skin.icon_door }, "Main Menu", .{})) t.leave = true;
        } else if (t.paused) {
            rl.drawRectangle(0, 0, ui.width, ui.height, ui.ink.fade(0.65));
            const middle = ui.width / 2;
            ui.frame(ui.assets.skin.panel, .init(middle - 200, 172, 400, 446), .white);
            ui.ribbon(middle, 154, 260, ui.purple, "Paused", .{});
            ui.text(middle, 218, 20, .center, ui.muted, "The table plays on without you.", .{});
            if (ui.button(.init(middle - 160, 258, 320, 72), .{ .color = ui.green, .icon = ui.assets.skin.icon_play }, "Resume", .{})) t.paused = false;
            if (ui.button(.init(middle - 160, 346, 320, 72), .{ .color = ui.orange, .icon = ui.assets.skin.icon_back }, "Main Menu", .{})) t.leave = true;
            if (ui.button(.init(middle - 160, 434, 320, 72), .{ .color = ui.red, .icon = ui.assets.skin.icon_door }, "Quit", .{})) t.quit = true;
            ui.volume(middle - 160, 524);
        }
    }

    pub fn begin(t: *Table, view: View, source: pb.game.Source, effect: effects.Effect) void {
        const copied: effects.Effect = switch (effect) {
            .item => |item| if (item == .mirror_mirror) .{ .item = view.last_item orelse return } else effect,
            .trick => |trick| if (trick == .copycat) view.last_effect orelse return else effect,
            .raise => return,
        };
        t.pending = .{ .source = source, .effect = effect, .needs = effects.info(copied).needs };
    }

    fn drawTooltip(effect: effects.Effect) void {
        const info = effects.info(effect);
        const mouse = rl.getMousePosition();
        const body = ui.wrapped(0, 0, 296, 20, .blank, info.text);
        const box: rl.Rectangle = .init(
            @round(std.math.clamp(mouse.x + 18, 8, ui.width - 348)),
            @round(std.math.clamp(mouse.y - body - 110, 8, ui.height - body - 104)),
            340,
            body + 92,
        );
        ui.frame(ui.assets.skin.panel, box, .white);
        ui.text(box.x + 22, box.y + 18, 24, .left, ui.gold, "{s}", .{info.name});
        const when: struct { rl.Color, []const u8 } = switch (info.timing) {
            .turn => .{ ui.green, "ON YOUR TURN" },
            .response => .{ ui.purple, "RESPONSE" },
            .off_turn => .{ ui.orange, "ON SOMEONE ELSE'S TURN" },
        };
        const color, const rarity = ui.rarity.get(info.rarity);
        const span = ui.tag(box.x + 21, box.y + 46, color, "{s}", .{rarity});
        _ = ui.tag(box.x + 25 + span, box.y + 46, when[0], "{s}", .{when[1]});
        _ = ui.wrapped(box.x + 22, box.y + 74, 296, 20, ui.cream, info.text);
    }
};
