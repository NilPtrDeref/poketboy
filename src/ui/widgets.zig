const std = @import("std");
const rl = @import("raylib");
const pb = @import("poketboy");
const audio = @import("audio.zig");
const Assets = @import("assets.zig").Assets;

pub const width = 1280;
pub const height = 720;

pub const ink: rl.Color = .init(26, 22, 38, 255);
pub const night: rl.Color = .init(46, 39, 71, 255);
pub const cream: rl.Color = .init(255, 250, 240, 255);
pub const muted: rl.Color = .init(186, 176, 208, 255);
pub const gold: rl.Color = .init(253, 206, 84, 255);
pub const orange: rl.Color = .init(240, 150, 60, 255);
pub const red: rl.Color = .init(226, 74, 78, 255);
pub const green: rl.Color = .init(84, 186, 104, 255);
pub const blue: rl.Color = .init(84, 150, 226, 255);
pub const purple: rl.Color = .init(146, 104, 214, 255);
pub const stone: rl.Color = .init(150, 144, 172, 255);

pub const rarity = std.EnumArray(pb.effects.Rarity, struct { rl.Color, []const u8 }).init(.{
    .common = .{ stone, "COMMON" },
    .uncommon = .{ green, "UNCOMMON" },
    .rare = .{ blue, "RARE" },
    .legendary = .{ orange, "LEGENDARY" },
});

/// Set once at startup, before anything is drawn.
pub var assets: *const Assets = undefined;

/// Where the current click began, so that releasing a drag over a button does not press it.
pub var press_origin: rl.Vector2 = .init(-1, -1);

/// The button under the mouse, and since when. Buttons have no identity beyond where they are.
var hot: rl.Vector2 = .init(-1, -1);
var hot_since: f64 = 0;

pub const Align = enum { left, center, right };

pub fn measure(size: f32, comptime fmt: []const u8, args: anytype) f32 {
    var buffer: [256]u8 = undefined;
    const string = std.fmt.bufPrintSentinel(&buffer, fmt, args, 0) catch return 0;
    return rl.measureTextEx(assets.font, string, size, 0).x;
}

/// Light text gets a drop shadow. Dark text is assumed to sit on something pale and gets none.
pub fn text(x: f32, y: f32, size: f32, alignment: Align, color: rl.Color, comptime fmt: []const u8, args: anytype) void {
    var buffer: [256]u8 = undefined;
    const string = std.fmt.bufPrintSentinel(&buffer, fmt, args, 0) catch return;
    const measured = rl.measureTextEx(assets.font, string, size, 0).x;
    const left = @round(x - switch (alignment) {
        .left => 0,
        .center => measured / 2,
        .right => measured,
    });
    const alpha = @as(f32, @floatFromInt(color.a)) / 255;
    if (color.g > 60) rl.drawTextEx(assets.font, string, .init(left, @round(y) + @max(1, @round(size / 14))), size, 0, ink.fade(alpha * 0.85));
    rl.drawTextEx(assets.font, string, .init(left, @round(y)), size, 0, color);
}

/// Big lettering with a full outline, readable over anything.
pub fn title(x: f32, y: f32, size: f32, alignment: Align, color: rl.Color, comptime fmt: []const u8, args: anytype) void {
    const edge = @max(2, @round(size / 16));
    for ([_][2]f32{ .{ -1, -1 }, .{ 0, -1 }, .{ 1, -1 }, .{ -1, 0 }, .{ 1, 0 }, .{ -1, 1 }, .{ 0, 1 }, .{ 1, 1 }, .{ 0, 2 }, .{ -1, 2 }, .{ 1, 2 } }) |shift|
        text(x + shift[0] * edge, y + shift[1] * edge, size, alignment, .init(ink.r, ink.g, ink.b, color.a), fmt, args);
    text(x, y, size, alignment, color, fmt, args);
}

/// Draws word-wrapped text and returns the height it took up. A transparent colour only measures.
pub fn wrapped(x: f32, y: f32, limit: f32, size: f32, color: rl.Color, string: []const u8) f32 {
    var top = y;
    var start: usize = 0;
    while (start < string.len) {
        var end = start;
        while (end < string.len) {
            const next = std.mem.indexOfScalarPos(u8, string, end + 1, ' ') orelse string.len;
            if (end > start and measure(size, "{s}", .{string[start..next]}) > limit) break;
            end = next;
        }
        if (color.a > 0) text(x, top, size, .left, color, "{s}", .{string[start..end]});
        top += @round(size * 1.05);
        start = @min(end + 1, string.len);
    }
    return top - y;
}

pub fn hovered(rect: rl.Rectangle) bool {
    return rl.checkCollisionPointRec(rl.getMousePosition(), rect);
}

/// Grows from 0 to 1 with a little overshoot.
pub fn pop(elapsed: f64, duration: f64) f32 {
    const t: f32 = @floatCast(std.math.clamp(elapsed / duration, 0, 1) - 1);
    return 1 + 2.4 * t * t * t + 1.4 * t * t;
}

/// Stretches a skin texture over a rectangle without distorting its corners.
pub fn frame(texture: rl.Texture2D, rect: rl.Rectangle, tint: rl.Color) void {
    const corner = @divTrunc(texture.width * 5, 16);
    rl.drawTextureNPatch(texture, .{
        .source = .init(0, 0, @floatFromInt(texture.width), @floatFromInt(texture.height)),
        .left = corner,
        .top = corner,
        .right = corner,
        .bottom = corner,
        .layout = .nine_patch,
    }, rect, .init(0, 0), 0, tint);
}

pub fn ribbon(center: f32, y: f32, span: f32, tint: rl.Color, comptime fmt: []const u8, args: anytype) void {
    const texture = assets.skin.ribbon;
    rl.drawTextureNPatch(texture, .{
        .source = .init(0, 0, @floatFromInt(texture.width), @floatFromInt(texture.height)),
        .left = 32,
        .top = 0,
        .right = 32,
        .bottom = 0,
        .layout = .three_patch_horizontal,
    }, .init(@round(center - span / 2), @round(y), span, 48), .init(0, 0), 0, tint);
    title(center, y + 7, 24, .center, cream, fmt, args);
}

/// A small coloured label. Returns its width so that several can be laid out in a row.
pub fn tag(x: f32, y: f32, color: rl.Color, comptime fmt: []const u8, args: anytype) f32 {
    const span = @round(measure(16, fmt, args)) + 14;
    rl.drawRectangleRec(.init(x, y + 2, span, 18), ink);
    rl.drawRectangleRec(.init(x + 2, y, span - 4, 22), ink);
    rl.drawRectangleRec(.init(x + 2, y + 2, span - 4, 18), color.brightness(-0.25));
    rl.drawRectangleRec(.init(x + 2, y + 2, span - 4, 3), color);
    text(x + span / 2, y + 3, 16, .center, cream, fmt, args);
    return span;
}

pub const Look = struct {
    color: rl.Color = gold,
    icon: ?rl.Texture2D = null,
    enabled: bool = true,
    size: f32 = 24,
};

pub fn button(place: rl.Rectangle, look: Look, comptime fmt: []const u8, args: anytype) bool {
    const over = look.enabled and hovered(place);
    const began_here = rl.checkCollisionPointRec(press_origin, place);
    const same = hot.x == place.x and hot.y == place.y;
    if (over and !same) {
        hot = .init(place.x, place.y);
        hot_since = rl.getTime();
        audio.play(.hover, 1);
    } else if (!over and same) hot = .init(-1, -1);
    const swell: f32 = if (over) 4 * pop(rl.getTime() - hot_since, 0.22) else 0;
    const rect: rl.Rectangle = .init(place.x - swell, place.y - swell / 2, place.width + swell * 2, place.height + swell);
    const pressed = over and began_here and rl.isMouseButtonDown(.left);
    const color = if (!look.enabled) rl.Color.init(92, 86, 112, 255) else if (over) look.color.brightness(0.18) else look.color;
    if (over) frame(assets.skin.button, .init(rect.x - 3, rect.y - 3, rect.width + 6, rect.height + 6), cream);
    frame(if (pressed) assets.skin.button_down else assets.skin.button, rect, color);

    const drop: f32 = if (pressed) 5 else 0;
    const middle = rect.y + (rect.height - 8) / 2 + drop;
    const words = measure(look.size, fmt, args);
    const icon_size: f32 = if (look.icon == null) 0 else @min(32, rect.height - 14);
    const gap: f32 = if (look.icon != null and words > 0) 8 else 0;
    const left = rect.x + (rect.width - words - gap - icon_size) / 2;
    const ink_tint: rl.Color = if (look.enabled) .white else .init(150, 145, 165, 255);
    if (look.icon) |icon| rl.drawTexturePro(icon, .init(0, 0, @floatFromInt(icon.width), @floatFromInt(icon.height)), .init(@round(left), @round(middle - icon_size / 2 + 1), icon_size, icon_size), .init(0, 0), 0, ink_tint);
    title(left + icon_size + gap, middle - look.size * 0.46, look.size, .left, if (look.enabled) cream else .init(170, 164, 186, 255), fmt, args);
    const clicked = over and began_here and rl.isMouseButtonReleased(.left);
    if (clicked) audio.play(.click, 1);
    return clicked;
}

/// Switches for the sound effects and the music.
pub fn volume(x: f32, y: f32) void {
    if (button(.init(x, y, 156, 60), .{ .color = if (audio.sound_on) blue else night, .icon = assets.skin.icon_sound }, "{s}", .{if (audio.sound_on) "On" else "Off"})) audio.sound_on = !audio.sound_on;
    if (button(.init(x + 164, y, 156, 60), .{ .color = if (audio.music_on) purple else night, .icon = assets.skin.icon_music }, "{s}", .{if (audio.music_on) "On" else "Off"})) audio.music_on = !audio.music_on;
}

pub const Field = struct {
    buffer: [32]u8 = undefined,
    len: usize = 0,

    pub fn draw(field: *Field, rect: rl.Rectangle, focused: bool, limit: usize, hint: []const u8) void {
        if (focused) {
            while (true) {
                const char = rl.getCharPressed();
                if (char == 0) break;
                if (char < 32 or char > 126 or field.len >= limit) continue;
                field.buffer[field.len] = @intCast(char);
                field.len += 1;
            }
            if (field.len > 0 and (rl.isKeyPressed(.backspace) or rl.isKeyPressedRepeat(.backspace))) field.len -= 1;
        }
        frame(if (focused) assets.skin.slot_lit else assets.skin.slot, rect, .white);
        const y = rect.y + rect.height / 2 - 12;
        const blink = focused and @mod(rl.getTime(), 1) < 0.5;
        if (field.len == 0) text(rect.x + 16, y, 24, .left, muted.fade(0.6), "{s}", .{hint});
        text(rect.x + 16, y, 24, .left, cream, "{s}", .{field.buffer[0..field.len]});
        if (blink) rl.drawRectangleRec(.init(rect.x + 17 + measure(24, "{s}", .{field.buffer[0..field.len]}), y + 1, 3, 20), gold);
    }
};

/// Draws a square texture, such as an avatar or item, inside a framed slot.
pub fn portrait(texture: rl.Texture2D, rect: rl.Rectangle, lit: bool, tint: rl.Color) void {
    frame(if (lit) assets.skin.slot_lit else assets.skin.slot, rect, .white);
    const inset = 7;
    rl.drawTexturePro(texture, .init(0, 0, @floatFromInt(texture.width), @floatFromInt(texture.height)), .init(rect.x + inset, rect.y + inset, rect.width - inset * 2, rect.height - inset * 2), .init(0, 0), 0, tint);
}

pub fn confetti(elapsed: f64) void {
    if (elapsed > 5) return;
    const time: f32 = @floatCast(elapsed);
    for (0..90) |i| {
        const n: f32 = @floatFromInt(i);
        const fall = time * (170 + @mod(n * 37, 130)) - @mod(n * 53, 260) - 20;
        if (fall > height) continue;
        const x = @mod(n * 137.5, width) + @sin(time * 3 + n) * 18;
        const colors = [_]rl.Color{ gold, red, green, blue, purple, cream };
        rl.drawRectanglePro(.init(x, fall, 8, 5 + @mod(n, 3) * 3), .init(4, 4), time * 220 + n * 40, colors[i % colors.len]);
    }
}
