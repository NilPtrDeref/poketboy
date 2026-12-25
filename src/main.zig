const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const ui = @import("ui/widgets.zig");
const fx = @import("ui/fx.zig");
const icon = @import("ui/icon.zig");
const audio = @import("ui/audio.zig");
const Assets = @import("ui/assets.zig").Assets;
const Menu = @import("ui/menu.zig").Menu;
const Scene = @import("ui/scene.zig").Scene;
const Table = @import("ui/table.zig").Table;

pub fn main(init: std.process.Init) anyerror!void {
    rl.setConfigFlags(.{ .window_resizable = true, .window_always_run = true, .vsync_hint = true, .window_highdpi = true });
    rl.initWindow(ui.width, ui.height, "Poketboy");
    defer rl.closeWindow();
    rl.setWindowMinSize(ui.width / 2, ui.height / 2);
    try icon.apply();
    rl.setExitKey(.null);
    rl.setTargetFPS(60);

    const assets = try Assets.load();
    ui.assets = &assets;
    try audio.load();
    defer audio.unload();
    var scene: Scene = .{ .assets = &assets };
    defer scene.deinit();
    var session: pb.Session = .{ .gpa = init.gpa, .io = init.io };
    defer session.close();
    var menu: Menu = .{ .session = &session, .scene = &scene, .props = .{ .gpa = init.gpa } };
    defer menu.props.clear();
    var table: Table = .{ .cards = .{ .gpa = init.gpa }, .scene = &scene, .session = &session };
    defer table.cards.clear();
    var playing = false;
    var curtain: f32 = 1;

    while (!rl.windowShouldClose() and !menu.quit and !table.quit) {
        audio.update();
        try session.update();
        if (session.problem) |problem| {
            menu.problem = problem;
            session.close();
            table.reset();
        }

        const screen_width: f32 = @floatFromInt(rl.getScreenWidth());
        const screen_height: f32 = @floatFromInt(rl.getScreenHeight());
        const zoom = @min(screen_width / ui.width, screen_height / ui.height);
        const offset: rl.Vector2 = .init((screen_width - ui.width * zoom) / 2, (screen_height - ui.height * zoom) / 2);
        rl.setMouseOffset(@intFromFloat(-offset.x), @intFromFloat(-offset.y));
        rl.setMouseScale(1 / zoom, 1 / zoom);
        const density = @as(f32, @floatFromInt(rl.getRenderWidth())) / screen_width;
        if (rl.isMouseButtonPressed(.left)) ui.press_origin = rl.getMousePosition();

        const view: ?pb.view.View = if (session.latest) |latest| (if (latest.value == .view) latest.value.view else null) else null;
        if (playing != (view != null)) {
            curtain = 1;
            fx.clear();
        }
        playing = view != null;
        if (view) |shown| try table.update(shown, zoom * density) else try menu.update(zoom * density);
        curtain = @max(0, curtain - rl.getFrameTime() * 2.2);

        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(ui.ink);
        rl.beginMode2D(.{ .offset = offset.add(fx.sway().scale(zoom)).scale(density), .target = .init(0, 0), .rotation = 0, .zoom = zoom * density });
        defer rl.endMode2D();

        if (view != null) table.draw() else menu.draw();
        fx.draw();
        if (curtain > 0) rl.drawRectangle(-ui.width, -ui.height, ui.width * 3, ui.height * 3, ui.ink.fade(curtain));
        if (table.leave) {
            session.close();
            table.reset();
        }
    }
}
