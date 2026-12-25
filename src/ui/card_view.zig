const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("widgets.zig");
const space = @import("space.zig");
const audio = @import("audio.zig");
const Assets = @import("assets.zig").Assets;

const card_width = 72;
const card_height = 100;
const hand_y = 612;
const play_line = 470;
const on_deck: space.Pose = .{ .center = space.deck, .lean = 0 };
const on_discard: space.Pose = .{ .center = space.discard, .lean = 0, .roll = 0.4 };

const Sprite = struct {
    seat: u8,
    face: ?pb.cards.Face,
    /// The face currently painted, which lags behind `face` until a flip is halfway done.
    shown: ?pb.cards.Face = null,
    revealed: bool = false,
    playable: bool = false,
    selected: bool = false,
    dimmed: bool = false,
    leaving: bool = false,
    flip: f32 = 1,
    /// Seconds left on top of the deck before being dealt.
    wait: f32 = 0,

    // Cards in the viewer's own hand are drawn flat, in front of the scene.
    position: rl.Vector2 = .init(0, 0),
    rotation: f32 = 0,
    scale: f32 = 0.8,
    target: rl.Vector2 = .init(0, 0),
    target_rotation: f32 = 0,

    // Everyone else's are standing on the table.
    pose: space.Pose = on_deck,
    target_pose: space.Pose = on_deck,
    size: f32 = 1,
    target_size: f32 = 1,
};

const in_my_hand: space.Pose = .{ .center = .init(0, 0.9, 2.6), .lean = 0.6 };
/// Marks a sprite that has left its owner and only needs to reach the discard pile.
const gone = 255;

const Drag = struct { id: u16, grab: rl.Vector2, start: rl.Vector2, moved: bool = false };

pub const Event = union(enum) { clicked: u16, played: u16 };

/// Animates every card in play. Cards keep their sprite as they move between hands.
pub const CardViews = struct {
    gpa: std.mem.Allocator,
    sprites: std.AutoArrayHashMapUnmanaged(u16, Sprite) = .empty,
    order: std.ArrayList(u16) = .empty,
    hovered: ?u16 = null,
    drag: ?Drag = null,
    /// Seats that haven't turned their cards over yet.
    hidden: [pb.game.max_players]bool = @splat(false),

    pub fn clear(c: *CardViews) void {
        c.sprites.clearAndFree(c.gpa);
        c.order.clearAndFree(c.gpa);
        c.hovered = null;
        c.drag = null;
        c.hidden = @splat(false);
    }

    pub fn sync(c: *CardViews, view: pb.view.View) !void {
        for (c.sprites.values()) |*sprite| sprite.leaving = true;
        for (view.players, 0..) |player, seat| for (player.cards, 0..) |card, slot| {
            const entry = try c.sprites.getOrPut(c.gpa, card.id);
            if (!entry.found_existing) entry.value_ptr.* = .{ .seat = @intCast(seat), .face = card.face, .position = space.project(space.deck), .wait = 0.05 + @as(f32, @floatFromInt(slot * view.players.len + (seat + view.players.len - view.seat) % view.players.len)) * 0.055 };
            const sprite = entry.value_ptr;
            if (sprite.seat != seat) {
                sprite.selected = false;
                if (seat == view.seat) {
                    sprite.position = space.project(sprite.pose.center);
                    sprite.scale = 0.9;
                } else if (sprite.seat == view.seat) sprite.pose = in_my_hand;
            }
            sprite.seat = @intCast(seat);
            sprite.leaving = false;
            sprite.revealed = card.revealed;
            sprite.playable = card.playable;
            sprite.dimmed = player.folded;
            if (!std.meta.eql(sprite.face, card.face)) sprite.face = card.face;
            if (view.phase != .draw) sprite.selected = false;
        };

        for (c.sprites.values()) |*sprite| if (sprite.leaving) {
            if (sprite.seat == view.seat) {
                sprite.pose = in_my_hand;
                sprite.seat = gone;
            }
            sprite.target_pose = on_discard;
            sprite.target_size = 1;
            sprite.dimmed = false;
        };

        const mine = view.players[view.seat].cards;
        var i: usize = 0;
        while (i < c.order.items.len) {
            const kept = for (mine) |card| {
                if (card.id == c.order.items[i]) break true;
            } else false;
            if (kept) i += 1 else _ = c.order.orderedRemove(i);
        }
        for (mine) |card| if (std.mem.indexOfScalar(u16, c.order.items, card.id) == null) try c.order.append(c.gpa, card.id);
        if (c.drag) |drag| if (std.mem.indexOfScalar(u16, c.order.items, drag.id) == null) {
            c.drag = null;
        };
    }

    pub fn update(c: *CardViews, view: pb.view.View, interactive: bool) ?Event {
        const dt = rl.getFrameTime();
        const mouse = rl.getMousePosition();
        var event: ?Event = null;

        const count: f32 = @floatFromInt(c.order.items.len);
        const spacing = @min(112, 560 / @max(1, count));
        for (c.order.items, 0..) |id, i| {
            const sprite = c.sprites.getPtr(id) orelse continue;
            const offset = @as(f32, @floatFromInt(i)) - (count - 1) / 2;
            sprite.target = .init(ui.width / 2 + offset * spacing, hand_y + offset * offset * 2);
            sprite.target_rotation = offset * 3;
            if (sprite.selected) sprite.target.y -= 36;
        }

        for (1..view.players.len) |step| {
            const seat = (view.seat + step) % view.players.len;
            const held = view.players[seat].cards;
            const showing = view.phase == .showdown and view.contested and !view.players[seat].folded and !c.hidden[seat];
            const spot = space.seat(step, view.players.len, if (showing) 0.8 else 0.92, if (showing) 0.72 else 0.62);
            const yaw = if (showing) std.math.atan2(space.camera.position.x - spot.x, space.camera.position.z - spot.z) else space.yawToward(spot);
            const gap = @min(if (showing) @as(f32, 0.4) else 0.27, 1.75 / @max(1, @as(f32, @floatFromInt(held.len -| 1))));
            for (held, 0..) |card, i| {
                const sprite = c.sprites.getPtr(card.id) orelse continue;
                const offset = @as(f32, @floatFromInt(i)) - @as(f32, @floatFromInt(held.len - 1)) / 2;
                const forward = @as(f32, @floatFromInt(i)) * 0.012;
                sprite.target_pose = .{
                    .center = spot.add(.init(
                        @cos(yaw) * offset * gap + @sin(yaw) * forward,
                        if (showing) 0 else -offset * offset * 0.02,
                        -@sin(yaw) * offset * gap + @cos(yaw) * forward,
                    )),
                    .yaw = yaw,
                    .lean = if (showing) 0.8 else 0.92,
                    .roll = if (showing) 0 else offset * 0.11,
                };
                sprite.target_size = if (showing) 1.1 else 0.95;
            }
        }

        const before = c.hovered;
        c.hovered = null;
        if (interactive and c.drag == null) {
            var i = c.order.items.len;
            while (i > 0) {
                i -= 1;
                const sprite = c.sprites.get(c.order.items[i]) orelse continue;
                if (@abs(mouse.x - sprite.target.x) < card_width and mouse.y > sprite.target.y - card_height and mouse.y < ui.height) {
                    c.hovered = c.order.items[i];
                    break;
                }
            }
        }
        if (c.hovered) |id| {
            const sprite = c.sprites.getPtr(id).?;
            if (before != id) audio.play(.hover, 1.3);
            if (rl.isMouseButtonPressed(.left)) {
                c.drag = .{ .id = id, .grab = .init(sprite.position.x - mouse.x, sprite.position.y - mouse.y), .start = mouse };
            } else {
                sprite.target.y -= 24;
                sprite.target_rotation = 0;
            }
        }
        if (c.drag) |*drag| {
            const sprite = c.sprites.getPtr(drag.id).?;
            if (@abs(mouse.x - drag.start.x) + @abs(mouse.y - drag.start.y) > 10) drag.moved = true;
            if (drag.moved) {
                sprite.target = .init(mouse.x + drag.grab.x, mouse.y + drag.grab.y);
                sprite.target_rotation = 0;
                sprite.position = sprite.target;
                const from = std.mem.indexOfScalar(u16, c.order.items, drag.id).?;
                const slot = @round((sprite.position.x - ui.width / 2) / spacing + (count - 1) / 2);
                const to: usize = @intFromFloat(std.math.clamp(slot, 0, count - 1));
                if (to != from and sprite.position.y > play_line) {
                    _ = c.order.orderedRemove(from);
                    c.order.insertAssumeCapacity(to, drag.id);
                }
            }
            if (!rl.isMouseButtonDown(.left)) {
                if (!drag.moved) {
                    event = .{ .clicked = drag.id };
                } else if (sprite.position.y < play_line) event = .{ .played = drag.id };
                audio.play(.card, 1.2);
                c.drag = null;
            }
        }

        const ease = 1 - @exp(-12 * dt);
        var index: usize = 0;
        while (index < c.sprites.count()) {
            const sprite = &c.sprites.values()[index];
            if (sprite.leaving and sprite.pose.center.subtract(on_discard.center).length() < 0.06) {
                c.sprites.swapRemoveAt(index);
                continue;
            }
            if (sprite.wait > 0) {
                index += 1;
                sprite.wait -= dt;
                if (sprite.wait <= 0) audio.play(.card, 1);
                continue;
            }
            sprite.pose = sprite.pose.mix(sprite.target_pose, ease * 0.8);
            sprite.size += (sprite.target_size - sprite.size) * ease;
            sprite.position.x += (sprite.target.x - sprite.position.x) * ease;
            sprite.position.y += (sprite.target.y - sprite.position.y) * ease;
            sprite.rotation += (sprite.target_rotation - sprite.rotation) * ease;
            sprite.scale += (2 - sprite.scale) * ease;
            if ((sprite.seat == gone or !c.hidden[sprite.seat]) and !std.meta.eql(sprite.shown, sprite.face)) {
                sprite.flip -= dt * 7;
                if (sprite.flip <= 0) {
                    sprite.flip = 0;
                    sprite.shown = sprite.face;
                }
            } else sprite.flip = @min(1, sprite.flip + dt * 7);
            index += 1;
        }
        return event;
    }

    /// The viewer's own hand.
    pub fn draw(c: *const CardViews, assets: *const Assets, view: pb.view.View, choosing: bool) void {
        const lifted: ?u16 = if (c.drag) |drag| drag.id else c.hovered;
        for (c.order.items) |id| if (id != lifted) {
            if (c.sprites.get(id)) |sprite| if (sprite.wait <= 0) drawSprite(assets, view, sprite, choosing);
        };
        if (lifted) |id| if (c.sprites.get(id)) |sprite| drawSprite(assets, view, sprite, choosing);
    }

    pub fn drawSeat(c: *const CardViews, assets: *const Assets, view: pb.view.View, seat: usize) void {
        for (view.players[seat].cards) |card| {
            const sprite = c.sprites.get(card.id) orelse continue;
            const width = 0.72 * sprite.size * @max(0.02, sprite.flip);
            const wild = if (sprite.shown) |face| face == .playing and face.playing.rank == view.wild else false;
            const tint: rl.Color = if (sprite.dimmed) .init(120, 120, 130, 255) else if (sprite.revealed) .init(255, 214, 190, 255) else if (wild) .init(226, 196, 255, 255) else .white;
            sprite.pose.draw(assets.face(sprite.shown), width, sprite.size, 1, tint);
        }
    }

    pub fn drawLoose(c: *const CardViews, assets: *const Assets) void {
        for (c.sprites.values()) |sprite| if (sprite.leaving) sprite.pose.draw(assets.back, 0.72, 1, 1, .white);
    }

    fn drawSprite(assets: *const Assets, view: pb.view.View, sprite: Sprite, choosing: bool) void {
        const texture = assets.face(sprite.shown);
        const w = card_width * sprite.scale * @max(0.02, sprite.flip);
        const h = card_height * sprite.scale;
        const shadow = 3 * sprite.scale;
        rl.drawRectanglePro(.init(sprite.position.x + shadow, sprite.position.y + shadow, w, h), .init(w / 2, h / 2), sprite.rotation, ui.ink.fade(0.35));

        const wild = if (sprite.shown) |face| face == .playing and face.playing.rank == view.wild else false;
        const glow: ?rl.Color = if (choosing) ui.cream else if (sprite.selected) ui.red else if (sprite.playable) ui.gold else if (wild) .init(190, 120, 255, 255) else null;
        if (glow) |color| {
            const pulse: f32 = @floatCast(@sin(rl.getTime() * 5) * 1.5);
            for ([_][2]f32{ .{ 13, 0.12 }, .{ 10, 0.16 }, .{ 7, 0.22 }, .{ 4, 1 } }) |halo| {
                const edge = halo[0] + pulse;
                rl.drawRectanglePro(.init(sprite.position.x, sprite.position.y, w + edge * 2, h + edge * 2), .init(w / 2 + edge, h / 2 + edge), sprite.rotation, color.fade(halo[1]));
            }
        }
        rl.drawTexturePro(texture, .init(0, 0, card_width, card_height), .init(sprite.position.x, sprite.position.y, w, h), .init(w / 2, h / 2), sprite.rotation, if (sprite.dimmed) .init(120, 120, 130, 255) else .white);
        if (sprite.revealed) {
            rl.drawCircleV(.init(sprite.position.x, sprite.position.y - h / 2 + 4), 5 * sprite.scale, ui.ink);
            rl.drawCircleV(.init(sprite.position.x, sprite.position.y - h / 2 + 4), 3 * sprite.scale, ui.red);
        }
    }
};
