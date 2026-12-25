const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("widgets.zig");
const space = @import("space.zig");
const Assets = @import("assets.zig").Assets;
const CardViews = @import("card_view.zig").CardViews;

const Vector3 = rl.Vector3;
const Pose = space.Pose;
const floor_y = -2.4;
const segments = 64;
const roll_seconds = 0.9;

/// Shirt colours that match the shoulders drawn on each avatar.
const shirts = [pb.protocol.avatar_count]rl.Color{
    .init(77, 84, 104, 255),
    .init(75, 58, 120, 255),
    .init(63, 154, 82, 255),
    .init(59, 120, 201, 255),
    .init(222, 222, 226, 255),
    .init(122, 85, 184, 255),
};

/// Everything in the room that isn't a flat overlay, drawn into a texture from the viewer's seat.
pub const Scene = struct {
    assets: *const Assets,
    target: ?rl.RenderTexture2D = null,
    stacked_at: f64 = 0,
    rolled: ?u8 = null,
    rolled_at: f64 = 0,
    /// Who played whatever is on top of the stack, so that it can fly in from their seat.
    thrown_by: u8 = 0,
    hop_at: [pb.game.max_players]f64 = @splat(-100),
    hurt_at: [pb.game.max_players]f64 = @splat(-100),
    /// One bit for each seat that is celebrating.
    cheer: u8 = 0,

    pub fn deinit(s: *Scene) void {
        if (s.target) |target| rl.unloadRenderTexture(target);
        s.target = null;
    }

    pub fn render(s: *Scene, view: pb.view.View, cards: *const CardViews, zoom: f32) !void {
        // Larger than the screen, so shrinking it smooths the edges.
        const detail = std.math.clamp(zoom * 1.5, 2, 4);
        const width: i32 = @intFromFloat(@max(320, ui.width * detail));
        const height: i32 = @intFromFloat(@max(180, ui.height * detail));
        if (s.target) |target| if (target.texture.width != width or target.texture.height != height) s.deinit();
        if (s.target == null) {
            s.target = try rl.loadRenderTexture(width, height);
            rl.setTextureFilter(s.target.?.texture, .bilinear);
        }

        rl.beginTextureMode(s.target.?);
        defer rl.endTextureMode();
        rl.clearBackground(ui.ink);
        rl.beginMode3D(space.camera);
        defer rl.endMode3D();
        rl.gl.rlDisableBackfaceCulling();
        defer {
            rl.gl.rlDrawRenderBatchActive();
            rl.gl.rlEnableBackfaceCulling();
        }

        s.drawRoom();

        // Transparent pixels still fill the depth buffer, so seats go from the farthest to the nearest.
        var order: [pb.game.max_players]usize = undefined;
        const count = view.players.len;
        for (0..count) |step| {
            var slot = step;
            while (slot > 0 and space.seat(order[slot - 1], count, 1, 0).z > space.seat(step, count, 1, 0).z) : (slot -= 1) order[slot] = order[slot - 1];
            order[slot] = step;
        }
        for (order[0..count]) |step| s.drawSeat(view, cards, step);
        cards.drawLoose(s.assets);
        s.drawMiddle(view);
    }

    /// Puts the finished picture on screen, darkened towards the edges.
    pub fn present(s: *const Scene) void {
        const room = (s.target orelse return).texture;
        const full: rl.Rectangle = .init(0, 0, ui.width, ui.height);
        // A slightly larger copy underneath hides the edges when the screen shakes.
        rl.drawTexturePro(room, .init(0, 0, @floatFromInt(room.width), @floatFromInt(-room.height)), .init(-20, -20, ui.width + 40, ui.height + 40), .init(0, 0), 0, .gray);
        rl.drawTexturePro(room, .init(0, 0, @floatFromInt(room.width), @floatFromInt(-room.height)), full, .init(0, 0), 0, .white);
        rl.drawTexturePro(s.assets.vignette, .init(0, 0, 256, 256), full, .init(0, 0), 0, .white);
    }

    fn drawRoom(s: *const Scene) void {
        const back = -9.5;
        space.quad(s.assets.wall, .{ .init(-14, 4.6, back), .init(-14, floor_y, back), .init(14, floor_y, back), .init(14, 4.6, back) }, .init(0, 0, 14, 3.5), .init(150, 140, 165, 255));
        space.quad(s.assets.wood, .{ .init(-14, floor_y + 1.5, back + 0.05), .init(-14, floor_y, back + 0.05), .init(14, floor_y, back + 0.05), .init(14, floor_y + 1.5, back + 0.05) }, .init(0, 0, 14, 0.75), .init(150, 130, 130, 255));
        space.quad(s.assets.wood, .{ .init(-14, floor_y, back), .init(-14, floor_y, 8), .init(14, floor_y, 8), .init(14, floor_y, back) }, .init(0, 0, 9, 6), .init(110, 92, 98, 255));
        rl.drawCylinder(.init(0, floor_y + 0.01, -0.4), 7.6, 7.6, 0.01, 40, .init(0, 0, 0, 90));
        rl.drawCylinder(.init(0, floor_y, 0), 1.1, 1.9, -floor_y - 0.4, 20, .init(58, 34, 26, 255));

        // The felt is lit from above: bright in the middle and fading towards the rail.
        const rings = [_]f32{ 0, 0.3, 0.55, 0.78, 1 };
        const lights = [_]f32{ 255, 245, 222, 192, 150 };
        for (0..segments) |i| {
            const from = @as(f32, @floatFromInt(i)) / segments * std.math.tau;
            const to = @as(f32, @floatFromInt(i + 1)) / segments * std.math.tau;
            rl.gl.rlSetTexture(s.assets.felt.id);
            rl.gl.rlBegin(rl.gl.rl_quads);
            for (0..rings.len - 1) |ring| {
                for ([_][3]f32{
                    .{ rings[ring], from, lights[ring] },
                    .{ rings[ring + 1], from, lights[ring + 1] },
                    .{ rings[ring + 1], to, lights[ring + 1] },
                    .{ rings[ring], to, lights[ring] },
                }) |corner| {
                    const x = @cos(corner[1]) * space.table_a * corner[0];
                    const z = @sin(corner[1]) * space.table_b * corner[0];
                    const light: u8 = @intFromFloat(corner[2]);
                    rl.gl.rlColor4ub(light, light, light, 255);
                    rl.gl.rlTexCoord2f(x * 0.4, z * 0.4);
                    rl.gl.rlVertex3f(x, 0, z);
                }
            }
            rl.gl.rlEnd();

            // Inner lip, top and outer skirt of the wooden rail, as distance past the felt and height.
            const profile = [_][3]f32{ .{ 0, 0, 120 }, .{ 0.06, 0.14, 235 }, .{ space.rail - 0.08, 0.14, 215 }, .{ space.rail, 0.04, 150 }, .{ space.rail, -0.5, 80 } };
            rl.gl.rlSetTexture(s.assets.wood.id);
            rl.gl.rlBegin(rl.gl.rl_quads);
            for (profile[0 .. profile.len - 1], profile[1..], 0..) |inner, outer, band| {
                for ([_]struct { edge: [3]f32, angle: f32, u: f32, v: f32 }{
                    .{ .edge = inner, .angle = from, .u = 0, .v = 0 },
                    .{ .edge = outer, .angle = from, .u = 0, .v = 1 },
                    .{ .edge = outer, .angle = to, .u = 1, .v = 1 },
                    .{ .edge = inner, .angle = to, .u = 1, .v = 0 },
                }) |corner| {
                    const light: u8 = @intFromFloat(corner.edge[2]);
                    rl.gl.rlColor4ub(light, light, light, 255);
                    rl.gl.rlTexCoord2f((@as(f32, @floatFromInt(i)) + corner.u) * 0.25, (@as(f32, @floatFromInt(band)) + corner.v) * 0.24);
                    rl.gl.rlVertex3f(@cos(corner.angle) * (space.table_a + corner.edge[0]), corner.edge[1], @sin(corner.angle) * (space.table_b + corner.edge[0]));
                }
            }
            rl.gl.rlEnd();
            rl.gl.rlSetTexture(0);
        }
    }

    fn drawSeat(s: *const Scene, view: pb.view.View, cards: *const CardViews, step: usize) void {
        const count = view.players.len;
        const index = (view.seat + step) % count;
        const player = view.players[index];
        if (step > 0) {
            const spot = space.seat(step, count, 1, 0);
            const length = @sqrt(spot.x * spot.x + spot.z * spot.z);
            const outward: Vector3 = .init(spot.x / length, 0, spot.z / length);
            const base = spot.add(outward.scale(1.15));
            const yaw = space.yawToward(base);

            rl.gl.rlPushMatrix();
            const chair = base.add(outward.scale(0.55));
            rl.gl.rlTranslatef(chair.x, 0, chair.z);
            rl.gl.rlRotatef(yaw * std.math.deg_per_rad, 0, 1, 0);
            rl.drawCubeV(.init(0, -0.3, 0), .init(1.75, 3.0, 0.2), .init(82, 48, 31, 255));
            rl.drawCubeV(.init(0, -0.3, 0.06), .init(1.5, 2.75, 0.2), .init(122, 31, 58, 255));
            rl.gl.rlPopMatrix();

            if (!player.out) {
                const active = view.turn == @as(u8, @intCast(index));
                const pace: f64 = if (active) 5 else 1.7;
                const hop: f32 = @floatCast(rl.getTime() - s.hop_at[index]);
                const hurt: f32 = @floatCast(rl.getTime() - s.hurt_at[index]);
                const cheering = s.cheer >> @intCast(index) & 1 == 1;
                const bounce: f32 = if (cheering) @abs(@sin(@as(f32, @floatCast(@mod(rl.getTime(), 100))) * 7)) * 0.34 else if (hop >= 0 and hop < 0.4) @sin(hop / 0.4 * std.math.pi) * 0.22 else 0;
                const wince: f32 = if (hurt >= 0 and hurt < 0.6) @sin(hurt * 55) * (0.6 - hurt) * 0.35 else 0;
                const squash = 1 + bounce * 0.35 - (if (hop >= 0.4 and hop < 0.55) @sin((hop - 0.4) / 0.15 * std.math.pi) * 0.12 else 0);
                const idle: f32 = @floatCast(@sin(rl.getTime() * pace + @as(f64, @floatFromInt(step)) * 1.9) * (if (active) @as(f64, 0.06) else 0.025));
                const bob = bounce + idle;
                const slump: f32 = if (player.folded) 0.14 else 0;
                const tint: rl.Color = if (player.folded) .init(135, 135, 150, 255) else if (wince != 0) .init(255, 150, 140, 255) else .white;
                const shirt = if (player.folded) shirts[player.avatar].brightness(-0.4) else shirts[player.avatar];
                rl.drawCylinder(.init(base.x, -1.4, base.z), 0.72 - slump, 0.62, 1.85 + bob - slump, 14, shirt);
                const head: Pose = .{ .center = .init(base.x + wince, 1.22 + bob - slump, base.z), .yaw = yaw, .roll = if (player.folded) 0.12 else wince * 0.6 + (if (cheering) @sin(@as(f32, @floatCast(@mod(rl.getTime(), 100))) * 7) * 0.12 else 0) };
                head.draw(s.assets.avatars[player.avatar], 1.62 * (2 - squash), 1.62 * squash, 11, tint);

                if (!player.folded and player.cards.len > 0) for ([_]f32{ -1, 1 }) |side| {
                    const hand = space.seat(step, count, 0.95, 0.2).add(.init(@cos(yaw) * side * 0.72, 0, -@sin(yaw) * side * 0.72));
                    rl.drawSphereEx(hand, 0.15, 6, 8, shirt.brightness(0.1));
                };
            }
        }

        const bank: Vector3 = if (step == 0) .init(-2.15, 0, 1.25) else space.seat(step, count, 0.72, 0).add(.init(-1.05, 0, 0.1));
        const bet: Vector3 = if (step == 0) .init(-1.3, 0, 0.5) else space.seat(step, count, 0.52, 0);
        if (player.chips > 0) s.drawChips(bank, player.chips / 60 + 1, 10);
        if (player.bet > 0) s.drawChips(bet, player.bet / 20 + 1, 8);
        if (view.dealer == index) {
            const button = space.seat(step, count, 0.66, 0).add(.init(0.62, 0, 0));
            rl.drawCylinder(button, 0.16, 0.16, 0.06, 16, ui.cream);
            rl.drawCylinder(button.add(.init(0, 0.061, 0)), 0.09, 0.09, 0.005, 12, ui.red);
        }
        if (step > 0) cards.drawSeat(s.assets, view, index);
        for (0..player.potatoes) |n| {
            const jitter: f32 = @floatCast(@sin(rl.getTime() * 17 + @as(f64, @floatFromInt(n))) * 0.03);
            const potato: Pose = .{ .center = space.seat(step, count, 0.6, 0.42).add(.init(-0.75 - @as(f32, @floatFromInt(n)) * 0.4 + jitter, 0, 0.1)) };
            potato.draw(s.assets.items.get(.hot_potato), 0.75, 0.75, 6, .white);
        }
    }

    fn drawChips(s: *const Scene, spot: Vector3, amount: u32, per_stack: u32) void {
        const colors = [_]rl.Color{ .init(209, 59, 69, 255), .init(248, 236, 208, 255), .init(59, 120, 201, 255) };
        const chips = @min(amount, per_stack * 5);
        const spots = [_]Vector3{ .init(0, 0, 0), .init(0.4, 0, 0.06), .init(-0.4, 0, 0.04), .init(0.2, 0, 0.36), .init(-0.2, 0, 0.36) };
        for (spots, 0..) |shift, stack| {
            const below: u32 = @as(u32, @intCast(stack)) * per_stack;
            if (chips <= below) break;
            const tall = @min(chips - below, per_stack);
            const base = spot.add(shift);
            rl.drawCylinder(base.add(.init(0.03, 0.004, 0.03)), 0.21, 0.21, 0.004, 14, .init(0, 0, 0, 80));
            for (0..tall) |n| {
                const wobble: f32 = @sin(@as(f32, @floatFromInt(n * 7 + stack * 3))) * 0.012;
                const y = @as(f32, @floatFromInt(n)) * 0.058 + 0.01;
                rl.drawCylinder(base.add(.init(wobble, y, 0)), 0.18, 0.18, 0.05, 14, colors[(n + stack) % colors.len].brightness(-0.12));
            }
            const top: Pose = .{ .center = base.add(.init(0, @as(f32, @floatFromInt(tall)) * 0.058 + 0.012, 0)), .lean = 0 };
            top.draw(s.assets.chip, 0.38, 0.38, 1, .white);
        }
    }

    fn drawMiddle(s: *Scene, view: pb.view.View) void {
        const thickness = @as(f32, @floatFromInt(view.deck_count)) * 0.005;
        if (view.deck_count > 0) rl.drawCubeV(.init(space.deck.x, thickness / 2 + 0.01, space.deck.z), .init(0.7, thickness, 0.97), ui.cream.brightness(-0.15));
        const lid: Pose = .{ .center = .init(space.deck.x, thickness + 0.025, space.deck.z), .lean = 0 };
        if (view.deck_count > 0) lid.draw(s.assets.back, 0.72, 1, 1, .white);
        if (view.pot > 0) s.drawChips(space.pot, view.pot / 15 + 1, 5);
        if (view.banana) {
            const peel: Pose = .{ .center = .init(1.5, 0.03, -0.1), .lean = 0.12, .roll = 0.3 };
            peel.draw(s.assets.items.get(.banana_peel), 0.8, 0.8, 4, .white);
        }

        const top = if (view.stack.len > 0) view.stack[view.stack.len - 1] else {
            s.rolled = null;
            return;
        };
        if (s.rolled != top.outcome) {
            s.rolled = top.outcome;
            s.rolled_at = rl.getTime();
        }
        for (view.stack, 0..) |play, depth| {
            const above: f32 = @floatFromInt(view.stack.len - 1 - depth);
            if (above > 2) continue;
            const hover: f32 = @floatCast(@sin(rl.getTime() * 2.5) * 0.04);
            const grown: f32 = if (above == 0) ui.pop(rl.getTime() - s.stacked_at, 0.35) else 1;
            const step = (s.thrown_by + view.players.len - view.seat) % view.players.len;
            const sender: Vector3 = if (step == 0) .init(0, 0.9, 3) else space.seat(step, view.players.len, 1, 0.9);
            const settled: Vector3 = .init(-above * 0.5, 1.1 + hover, 0.35 - above * 0.3);
            const pose: Pose = .{ .center = sender.add(settled.subtract(sender).scale(grown)), .lean = 0.86, .roll = -above * 0.1 + (1 - grown) * 6 };
            const tint: rl.Color = if (above > 0) .init(140, 140, 150, 255) else .white;
            switch (play.effect) {
                .item => |item| pose.draw(s.assets.items.get(item), 1.45 * grown, 1.45 * grown, 8, tint),
                .trick => |trick| pose.draw(s.assets.tricks.get(trick), 1.15 * grown, 1.6 * grown, 3, tint),
                .raise => pose.draw(s.assets.chip, grown, grown, 8, tint),
            }
        }

        const outcome = top.outcome orelse return;
        if (top.effect != .item) return;
        const elapsed: f32 = @floatCast(rl.getTime() - s.rolled_at);
        const left = 1 - std.math.clamp(elapsed / roll_seconds, 0, 1);
        const hop = @abs(@sin(left * std.math.pi * 2.5)) * left * 1.3;
        const spot: Vector3 = .init(-1.45, 0, 0.55);
        rl.drawCylinder(spot.add(.init(0, 0.02, 0)), 0.34, 0.34, 0.004, 16, .init(0, 0, 0, 90));
        switch (top.effect.item) {
            .hot_potato => {},
            .loaded_dice => {
                const half = 0.3;
                rl.gl.rlPushMatrix();
                rl.gl.rlTranslatef(spot.x, half + 0.03 + hop, spot.z);
                rl.gl.rlRotatef(left * left * 900 + 20, 0, 1, 0);
                rl.gl.rlRotatef(left * left * 1080, 1, 0, 0.4);
                const sides = [_]Pose{
                    .{ .center = .init(0, half, 0), .lean = 0 },
                    .{ .center = .init(0, 0, half) },
                    .{ .center = .init(half, 0, 0), .yaw = std.math.pi / 2.0 },
                    .{ .center = .init(-half, 0, 0), .yaw = -std.math.pi / 2.0 },
                    .{ .center = .init(0, 0, -half), .yaw = std.math.pi },
                    .{ .center = .init(0, -half, 0), .lean = 0 },
                };
                rl.drawCubeV(.init(0, 0, 0), .init(half * 1.94, half * 1.94, half * 1.94), .init(195, 201, 214, 255));
                for (sides, 0..) |side, i| side.draw(s.assets.dice[(outcome - 1 + i) % 6], half * 2, half * 2, 1, if (i == 0) .white else .init(205, 205, 218, 255));
                rl.gl.rlPopMatrix();
            },
            else => {
                const turn = left * left * std.math.pi * 8;
                const showing = if (@cos(turn) >= 0) outcome else 1 - outcome;
                const coin: Pose = .{ .center = .init(spot.x, 0.42 + hop * 1.2, spot.z), .lean = 0.72 + turn / (std.math.pi / 2.0) };
                coin.draw(s.assets.coin[showing], 0.8, 0.8, 4, .white);
            },
        }
    }
};
