const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("widgets.zig");
const fx = @import("fx.zig");
const Table = @import("table.zig").Table;

const effects = pb.effects;
const stall: rl.Rectangle = .init(108, 88, 1064, 622);

pub fn draw(t: *Table, view: pb.view.View, live: bool) void {
    const skin = ui.assets.skin;
    const me = view.players[view.seat];
    const elapsed = rl.getTime() - t.phase_since;
    const drop = (1 - ui.pop(elapsed, 0.5)) * -ui.height;
    rl.drawRectangle(0, 0, ui.width, ui.height, ui.ink.fade(0.6));

    // Wooden posts and counter, with a striped awning hanging over the front.
    const body: rl.Rectangle = .init(stall.x, stall.y + drop, stall.width, stall.height);
    rl.drawRectangleRec(.init(body.x - 4, body.y - 4, body.width + 8, body.height + 4), ui.ink);
    rl.drawTexturePro(ui.assets.wood, .init(0, 0, body.width / 3, body.height / 3), body, .init(0, 0), 0, .init(150, 120, 120, 255));
    for ([_]f32{ body.x, body.x + body.width - 26 }) |post| {
        rl.drawTexturePro(ui.assets.wood, .init(0, 0, body.height / 2, 13), .init(post + 26, body.y, body.height, 26), .init(0, 0), 90, .white);
        rl.drawRectangleLinesEx(.init(post, body.y, 26, body.height), 2, ui.ink);
    }
    var x: f32 = body.x - 28;
    while (x < body.x + body.width + 28) : (x += 64) {
        const span = @min(64, body.x + body.width + 28 - x);
        rl.drawTextureRec(skin.awning, .init(0, 0, span, 56), .init(x, body.y - 34), .white);
    }
    rl.drawRectangleRec(.init(body.x - 30, body.y - 38, body.width + 60, 5), ui.ink);
    ui.ribbon(ui.width / 2, body.y - 52, 300, ui.purple, "The Trick Shop", .{});

    const purse: rl.Rectangle = .init(body.x + body.width - 210, body.y + 26, 178, 46);
    ui.frame(skin.plate, purse, .white);
    rl.drawTextureEx(ui.assets.chip, .init(purse.x + 12, purse.y + 7), 0, 2, .white);
    ui.text(purse.x + purse.width - 16, purse.y + 6, 32, .right, ui.gold, "{d}", .{t.purse(view.seat)});
    ui.title(body.x + 44, body.y + 36, 24, .left, ui.cream, "Spend your winnings on something unfair.", .{});

    for (view.offers, 0..) |offer, i| {
        const n: f32 = @floatFromInt(i);
        const arrival = ui.pop(elapsed - 0.25 - @as(f64, @floatFromInt(i)) * 0.07, 0.35);
        const box: rl.Rectangle = .init(body.x + 58 + n * 324, body.y + 82, 300, 424);
        const effect: effects.Effect = switch (offer) {
            .sold => {
                ui.frame(skin.slot, box, .init(200, 200, 210, 255));
                ui.title(box.x + box.width / 2, box.y + 190, 32, .center, ui.stone, "Sold!", .{});
                continue;
            },
            .item => |item| .{ .item = item },
            .trick => |trick| .{ .trick = trick },
        };
        const info = effects.info(effect);
        const color, const rarity = ui.rarity.get(info.rarity);
        const over = live and !me.ready and ui.hovered(box);
        const top = box.y + (1 - arrival) * -500 - (if (over) @as(f32, 6) else 0);
        ui.frame(skin.panel, .init(box.x, top, box.width, box.height), .white);
        const middle = box.x + box.width / 2;
        if (info.rarity == .legendary) {
            for (0..10) |ray| {
                const turn: f32 = @floatCast(rl.getTime() * 20 + @as(f64, @floatFromInt(ray)) * 36);
                rl.drawCircleSector(.init(middle, top + 104), 92, turn, turn + 16, 3, color.fade(0.28));
            }
            if (rl.getRandomValue(0, 9) == 0) fx.embers(.init(middle, top + 120), 80, ui.gold);
        }
        var y = top + 226;
        switch (effect) {
            .item => |item| {
                const bob: f32 = @floatCast(@sin(rl.getTime() * 2 + n) * 3);
                rl.drawCircleGradient(.init(middle, top + 104), 100, color.fade(0.55), color.fade(0));
                rl.drawTextureEx(ui.assets.items.get(item), .init(middle - 72, top + 28 + bob), 0, 3, .white);
                y = top + 184;
                const tall = ui.wrapped(0, 0, box.width - 34, 24, .blank, info.name);
                _ = ui.wrapped(box.x + 18, y, box.width - 34, 24, ui.gold, info.name);
                y += tall + 4;
            },
            .trick => |trick| {
                rl.drawRectangleRec(.init(middle - 68, top + 24, 144, 200), ui.ink.fade(0.5));
                rl.drawTextureEx(ui.assets.tricks.get(trick), .init(middle - 72, top + 18), 0, 2, .white);
            },
            .raise => {},
        }
        const span = ui.tag(box.x + 18, y, color, "{s}", .{rarity});
        if (info.timing == .response) _ = ui.tag(box.x + 22 + span, y, ui.purple, "RESPONSE", .{});
        y += 28;
        _ = ui.wrapped(box.x + 18, y, box.width - 34, 20, ui.cream, info.text);

        const room = if (effect == .item) view.items.len < pb.game.max_items else view.bonus.len < pb.game.max_bonus;
        const affordable = me.chips > info.price and room and !me.ready and !me.out;
        const buy: rl.Rectangle = .init(box.x + 14, top + box.height - 66, box.width - 28, 52);
        if (room) {
            if (ui.button(buy, .{ .color = ui.green, .icon = skin.icon_call, .enabled = affordable and live }, "{d}", .{info.price})) {
                fx.burst(.init(middle, top + 120), color, 50, 420);
                t.session.send(.{ .action = .{ .buy = @intCast(i) } });
            }
        } else _ = ui.button(buy, .{ .enabled = false }, "{s}", .{if (effect == .item) "Bag Full" else "Sleeve Full"});
    }

    const shelf = body.y + 516;
    ui.title(body.x + 40, shelf + 4, 16, .left, ui.cream, "YOUR BAG", .{});
    for (0..pb.game.max_items) |slot| {
        const box: rl.Rectangle = .init(body.x + 38 + @as(f32, @floatFromInt(slot)) * 66, shelf + 24, 62, 62);
        if (slot < view.items.len) {
            ui.portrait(ui.assets.items.get(view.items[slot].item), box, false, .white);
            if (live and ui.hovered(box)) t.tooltip = .{ .item = view.items[slot].item };
        } else ui.frame(skin.slot, box, .white);
    }
    ui.title(body.x + 456, shelf + 4, 16, .left, ui.cream, "UP YOUR SLEEVE", .{});
    for (0..pb.game.max_bonus) |slot| {
        const box: rl.Rectangle = .init(body.x + 454 + @as(f32, @floatFromInt(slot)) * 56, shelf + 24, 48, 64);
        ui.frame(skin.slot, box, .white);
        if (slot >= view.bonus.len) continue;
        rl.drawTexturePro(ui.assets.tricks.get(view.bonus[slot]), .init(0, 0, 72, 100), .init(box.x + 3, box.y + 3, 42, 58), .init(0, 0), 0, .white);
        if (live and ui.hovered(box)) t.tooltip = .{ .trick = view.bonus[slot] };
    }

    x = body.x + 590;
    for (view.players, 0..) |player, seat| if (seat != view.seat and !player.out) {
        rl.drawTextureEx(ui.assets.avatars[player.avatar], .init(x, shelf + 40), 0, 1, if (player.ready) .white else .init(110, 105, 125, 255));
        if (player.ready) rl.drawTextureEx(skin.icon_check, .init(x + 12, shelf + 54), 0, 0.75, .init(150, 255, 160, 255));
        x += 38;
    };
    const next: rl.Rectangle = .init(body.x + body.width - 262, shelf + 22, 226, 66);
    if (ui.button(next, .{ .color = ui.orange, .icon = if (me.ready) null else skin.icon_play, .enabled = !me.ready and live }, "{s}", .{if (me.ready) "Waiting..." else "Next Round"})) t.session.send(.{ .action = .ready });
}
