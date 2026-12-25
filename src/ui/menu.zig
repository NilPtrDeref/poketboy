const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("widgets.zig");
const audio = @import("audio.zig");
const space = @import("space.zig");
const CardViews = @import("card_view.zig").CardViews;
const Scene = @import("scene.zig").Scene;

const left = 56;
const span = 452;
const middle = left + span / 2;

/// A game that never moves, so that there is always someone sitting at the table behind the menu.
const backdrop: pb.view.View = backdrop: {
    var held: [6][5]pb.view.CardView = undefined;
    for (&held, 0..) |*cards, seat| for (cards, 0..) |*card, i| {
        card.* = .{ .id = seat * 5 + i + 1, .face = null, .revealed = false, .playable = false };
    };
    const dealt = held;
    var players: [6]pb.view.PlayerView = undefined;
    for (&players, 0..) |*player, seat| player.* = .{
        .name = "",
        .avatar = (seat + 5) % 6,
        .npc = true,
        .chips = 420 + seat * 90,
        .bet = 40,
        .won = 0,
        .folded = false,
        .out = false,
        .ready = false,
        .item_count = 0,
        .potatoes = 0,
        .status = .{},
        .cards = if (seat == 0) &.{} else &dealt[seat],
        .result = null,
    };
    const seated = players;
    break :backdrop .{
        .seat = 0,
        .phase = .bet_one,
        .round = 1,
        .pot = 640,
        .ante = 10,
        .current_bet = 40,
        .min_raise = 10,
        .turn = null,
        .dealer = 2,
        .deck_count = 40,
        .contested = false,
        .banana = false,
        .wild = null,
        .last_effect = null,
        .last_item = null,
        .must_respond = false,
        .others_responding = false,
        .my_turn = false,
        .players = &seated,
        .items = &.{},
        .bonus = &.{},
        .offers = &.{},
        .stack = &.{},
        .log = &.{},
    };
};

pub const Menu = struct {
    session: *pb.Session,
    scene: *Scene,
    props: CardViews,
    screen: enum { main, new_game, multiplayer } = .main,
    name: ui.Field = .{},
    address: ui.Field = .{},
    typing_address: bool = false,
    npc_count: u8 = 3,
    avatar: u8 = 0,
    /// Set for single-player games, which skip the lobby.
    start_when_seated: bool = false,
    problem: ?[]const u8 = null,
    quit: bool = false,

    pub fn update(m: *Menu, zoom: f32) !void {
        if (m.props.sprites.count() == 0) try m.props.sync(backdrop);
        _ = m.props.update(backdrop, false);
        const drift: f32 = @floatCast(@sin(rl.getTime() * 0.25));
        space.camera.position = .init(-2.6 + drift * 1.1, 3.5, 7.9);
        space.camera.target = .init(-2.5 + drift * 0.25, 0.5, -0.4);
        space.camera.fovy = space.chair.fovy;
        audio.tension = 0;
        audio.hush = false;
        try m.scene.render(backdrop, &m.props, zoom);
    }

    pub fn draw(m: *Menu) void {
        const skin = ui.assets.skin;
        m.scene.present();
        rl.drawRectangleGradientH(0, 0, 760, ui.height, ui.ink.fade(0.9), ui.ink.fade(0));
        const bob: f32 = @floatCast(@sin(rl.getTime() * 1.6) * 4);

        if (m.session.latest) |latest| switch (latest.value) {
            .lobby => |lobby| if (m.start_when_seated) {
                m.start_when_seated = false;
                m.session.send(.start);
                return;
            } else return m.drawLobby(lobby),
            else => {},
        };
        rl.drawTextureEx(ui.assets.logo, .init(left - 14, 28 + bob), 0, 2, .white);

        if (m.session.connection != null or m.session.dial_state.load(.acquire) != .idle) {
            const dots: usize = @intFromFloat(@mod(rl.getTime() * 2.5, 4));
            ui.title(left, 330, 32, .left, ui.cream, "Pulling up a chair{s}", .{"..."[0..dots]});
            if (ui.button(.init(left, 390, 220, 64), .{ .color = ui.stone, .icon = skin.icon_back }, "Cancel", .{})) m.session.close();
            return;
        }

        if (rl.isKeyPressed(.escape)) m.screen = .main;
        if (rl.isKeyPressed(.tab)) m.typing_address = !m.typing_address;
        switch (m.screen) {
            .main => {
                ui.title(left, 172, 24, .left, ui.cream, "Five cards. No honour. Several ducks.", .{});
                if (ui.button(.init(left, 240, 370, 88), .{ .color = ui.orange, .icon = skin.icon_play, .size = 32 }, "New Game", .{})) m.screen = .new_game;
                if (ui.button(.init(left, 344, 370, 88), .{ .color = ui.green, .icon = skin.icon_world, .size = 32 }, "Multiplayer", .{})) m.screen = .multiplayer;
                if (ui.button(.init(left, 448, 370, 88), .{ .color = ui.red, .icon = skin.icon_door, .size = 32 }, "Quit", .{})) m.quit = true;
                ui.volume(left, 560);
            },
            .new_game => {
                m.typing_address = false;
                ui.frame(skin.panel, .init(left, 190, span, 510), .white);
                ui.ribbon(middle, 172, 260, ui.purple, "New Game", .{});
                m.drawIdentity(224);
                ui.text(left + 24, 474, 20, .left, ui.muted, "Opponents", .{});
                for (0..pb.game.max_players - 1) |i| {
                    const box: rl.Rectangle = .init(left + 22 + @as(f32, @floatFromInt(i)) * 82, 498, 78, 58);
                    const joined = i < m.npc_count;
                    if (ui.button(box, .{ .color = if (joined) ui.purple else .init(92, 86, 112, 255), .icon = skin.icon_person }, "", .{})) m.npc_count = @intCast(i + 1);
                }
                if (ui.button(.init(left + 22, 610, 120, 68), .{ .color = ui.stone, .icon = skin.icon_back }, "", .{})) m.screen = .main;
                ui.text(middle, 566, 20, .center, ui.cream, "{d} {s}", .{ m.npc_count, if (m.npc_count == 1) "NPC wants your chips" else "NPCs want your chips" });
                if (ui.button(.init(left + 150, 610, span - 172, 68), .{ .color = ui.green, .icon = skin.icon_play }, "Deal Me In", .{})) {
                    m.problem = null;
                    m.start_when_seated = true;
                    m.session.host(m.name.buffer[0..m.name.len], m.avatar, false, m.npc_count) catch {
                        m.problem = "Couldn't start a game.";
                    };
                }
            },
            .multiplayer => {
                ui.frame(skin.panel, .init(left, 190, span, 510), .white);
                ui.ribbon(middle, 172, 260, ui.purple, "Multiplayer", .{});
                const address_box: rl.Rectangle = .init(left + 22, 566, 252, 50);
                if (rl.isMouseButtonPressed(.left)) m.typing_address = ui.hovered(address_box);
                m.drawIdentity(224);
                if (ui.button(.init(left + 22, 468, span - 44, 62), .{ .color = ui.orange, .icon = skin.icon_crown }, "Host a Table", .{})) {
                    m.problem = null;
                    m.start_when_seated = false;
                    m.session.host(m.name.buffer[0..m.name.len], m.avatar, true, 2) catch {
                        m.problem = "Couldn't host. Is port 7777 in use?";
                    };
                }
                ui.text(left + 24, 540, 20, .left, ui.muted, "Or join a friend by IP address", .{});
                m.address.draw(address_box, m.typing_address, 21, "192.168.1.20");
                if (ui.button(.init(left + 282, 564, 148, 54), .{ .color = ui.green, .icon = skin.icon_world, .enabled = m.address.len > 0 }, "Join", .{})) {
                    m.problem = null;
                    m.start_when_seated = false;
                    m.session.join(m.name.buffer[0..m.name.len], m.avatar, m.address.buffer[0..m.address.len]) catch {
                        m.problem = "That isn't an IP address.";
                    };
                }
                if (ui.button(.init(left + 22, 628, 120, 56), .{ .color = ui.stone, .icon = skin.icon_back }, "", .{})) m.screen = .main;
            },
        }
        if (m.problem) |problem| ui.ribbon(890, 650, ui.measure(24, "{s}", .{problem}) + 110, ui.red, "{s}", .{problem});
    }

    /// The name field and avatar picker shared by both ways of starting a game.
    fn drawIdentity(m: *Menu, y: f32) void {
        ui.portrait(ui.assets.avatars[m.avatar], .init(left + 22, y, 124, 124), true, .white);
        ui.text(left + 162, y + 10, 20, .left, ui.muted, "Your name", .{});
        m.name.draw(.init(left + 158, y + 34, span - 180, 52), !m.typing_address, pb.protocol.max_name, "Player");
        ui.text(left + 162, y + 102, 20, .left, ui.muted, "Your face", .{});
        for (ui.assets.avatars, 0..) |avatar, i| {
            const box: rl.Rectangle = .init(left + 22 + @as(f32, @floatFromInt(i)) * 69, y + 134, 65, 65);
            const over = ui.hovered(box);
            const lift: f32 = if (over) -4 else 0;
            ui.portrait(avatar, .init(box.x, box.y + lift, box.width, box.height), m.avatar == i, if (m.avatar == i or over) .white else .init(165, 158, 182, 255));
            if (over and rl.isMouseButtonPressed(.left)) m.avatar = @intCast(i);
        }
    }

    fn drawLobby(m: *Menu, lobby: pb.protocol.Lobby) void {
        const skin = ui.assets.skin;
        ui.frame(skin.panel, .init(left, 54, 560, 640), .white);
        ui.ribbon(left + 280, 36, 280, ui.purple, "Take a Seat", .{});
        var npcs: u8 = 0;
        for (lobby.seats) |seat| npcs += @intFromBool(seat.npc);
        for (0..pb.game.max_players) |i| {
            const x = left + 24 + @as(f32, @floatFromInt(i % 2)) * 260;
            const y = 96 + @as(f32, @floatFromInt(i / 2)) * 118;
            const box: rl.Rectangle = .init(x, y, 252, 108);
            if (i >= lobby.seats.len) {
                ui.frame(skin.slot, box, .white);
                ui.text(x + 126, y + 42, 24, .center, ui.stone.fade(0.7), "Empty seat", .{});
                continue;
            }
            const seat = lobby.seats[i];
            ui.frame(if (i == lobby.seat) skin.plate_lit else skin.plate, box, .white);
            ui.portrait(ui.assets.avatars[seat.avatar], .init(x + 12, y + 12, 84, 84), false, .white);
            ui.text(x + 104, y + 24, 24, .left, ui.cream, "{s}", .{seat.name});
            _ = ui.tag(x + 104, y + 58, if (seat.npc) ui.stone else if (i == 0) ui.orange else ui.green, "{s}", .{if (seat.npc) "NPC" else if (i == 0) "HOST" else "PLAYER"});
        }
        if (lobby.host) {
            ui.text(left + 280, 460, 20, .center, ui.muted, "Friends can join at your IP address, port {d}", .{lobby.port});
            if (ui.button(.init(left + 24, 496, 80, 60), .{ .color = ui.purple, .enabled = npcs > 0, .size = 32 }, "-", .{})) m.session.send(.{ .npcs = npcs - 1 });
            ui.title(left + 280, 510, 32, .center, ui.cream, "{d} NPC{s}", .{ npcs, if (npcs == 1) "" else "s" });
            if (ui.button(.init(left + 456, 496, 80, 60), .{ .color = ui.purple, .enabled = lobby.seats.len < pb.game.max_players, .size = 32 }, "+", .{})) m.session.send(.{ .npcs = npcs + 1 });
            if (ui.button(.init(left + 24, 598, 170, 72), .{ .color = ui.red, .icon = skin.icon_door }, "Close", .{})) return m.session.close();
            if (ui.button(.init(left + 204, 598, 332, 72), .{ .color = ui.green, .icon = skin.icon_play, .enabled = lobby.seats.len >= 2 }, "Start the Game", .{})) m.session.send(.start);
        } else {
            const dots: usize = @intFromFloat(@mod(rl.getTime() * 2.5, 4));
            ui.title(left + 280, 510, 24, .center, ui.cream, "Waiting for the host{s}", .{"..."[0..dots]});
            if (ui.button(.init(left + 180, 598, 200, 72), .{ .color = ui.red, .icon = skin.icon_door }, "Leave", .{})) m.session.close();
        }
    }
};
