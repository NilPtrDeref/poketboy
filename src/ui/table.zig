const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("widgets.zig");
const hud = @import("hud.zig");
const shop = @import("shop.zig");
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
    phase: ?pb.game.Phase = null,
    phase_since: f64 = 0,
    spoken: [pb.game.max_players]u32 = @splat(0),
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
        t.* = .{ .cards = t.cards, .scene = t.scene, .session = t.session };
    }

    pub fn purse(t: *const Table, index: usize) u32 {
        return @intFromFloat(@round(t.purses[index]));
    }

    /// Handles input for the hand and paints the room. Must run before anything is drawn to the window.
    pub fn update(t: *Table, view: View, zoom: f32) !void {
        const me = view.players[view.seat];
        const now = rl.getTime();
        if (t.revision != t.session.revision) {
            const first = t.phase == null;
            t.revision = t.session.revision;
            t.received_at = now;
            try t.cards.sync(view);
            if (t.phase != view.phase) {
                t.phase = view.phase;
                t.phase_since = now;
            }
            for (view.players, 0..) |player, seat| {
                if (player.speech.count != t.spoken[seat]) t.spoke_at[seat] = now;
                t.spoken[seat] = player.speech.count;
                if (first) t.purses[seat] = @floatFromInt(player.chips);
            }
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

        t.tooltip = null;
        if (rl.isKeyPressed(.escape)) {
            if (t.pending != null) t.pending = null else t.paused = !t.paused;
        }
        if (rl.isMouseButtonPressed(.right)) t.pending = null;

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
        space.camera.target = space.camera.target.add(space.chair.target.subtract(space.camera.target).scale(lean));
        try t.scene.render(view, &t.cards, zoom);
    }

    pub fn draw(t: *Table, view: View) void {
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
            ui.frame(ui.assets.skin.panel, .init(middle - 200, 172, 400, 372), .white);
            ui.ribbon(middle, 154, 260, ui.purple, "Paused", .{});
            ui.text(middle, 218, 20, .center, ui.muted, "The table plays on without you.", .{});
            if (ui.button(.init(middle - 160, 258, 320, 72), .{ .color = ui.green, .icon = ui.assets.skin.icon_play }, "Resume", .{})) t.paused = false;
            if (ui.button(.init(middle - 160, 346, 320, 72), .{ .color = ui.orange, .icon = ui.assets.skin.icon_back }, "Main Menu", .{})) t.leave = true;
            if (ui.button(.init(middle - 160, 434, 320, 72), .{ .color = ui.red, .icon = ui.assets.skin.icon_door }, "Quit", .{})) t.quit = true;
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
