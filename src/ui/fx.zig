//! Short-lived decoration drawn over everything else: particles, flying chips, big words, flashes and shaking.
const std = @import("std");
const rl = @import("raylib");
const ui = @import("widgets.zig");
const audio = @import("audio.zig");

const Particle = struct {
    position: rl.Vector2 = .init(0, 0),
    velocity: rl.Vector2 = .init(0, 0),
    gravity: f32 = 0,
    life: f32 = 0,
    span: f32 = 1,
    size: f32 = 0,
    spin: f32 = 0,
    color: rl.Color = .white,
};

/// Something thrown from one place to another. `wait` counts down to take-off and then keeps going.
const Flight = struct {
    from: rl.Vector2 = .init(0, 0),
    to: rl.Vector2 = .init(0, 0),
    wait: f32 = 0,
    seconds: f32 = 0,
    bend: f32 = 0,
    pitch: f32 = 1,
    /// Sparks have a colour. Chips don't.
    color: ?rl.Color = null,
};

const Words = struct { buffer: [48]u8 = undefined, len: usize = 0, at: f64 = -100, color: rl.Color = .white, x: f32 = 0, y: f32 = 0 };

var particles: [600]Particle = @splat(.{});
var next_particle: usize = 0;
var flights: [128]Flight = @splat(.{});
var next_flight: usize = 0;
var numbers: [16]Words = @splat(.{});
var next_number: usize = 0;
var slammed: Words = .{};
var announced: Words = .{};
var flash_color: rl.Color = .blank;
var flash_strength: f32 = 0;
var trauma: f32 = 0;
var prng: std.Random.DefaultPrng = .init(5);

pub fn clear() void {
    for (&particles) |*p| p.life = 0;
    for (&flights) |*f| f.seconds = 0;
    for (&numbers) |*n| n.at = -100;
    slammed.at = -100;
    announced.at = -100;
    flash_strength = 0;
    trauma = 0;
}

pub fn shake(amount: f32) void {
    trauma = @min(1, trauma + amount);
}

/// Where the shaking has pushed the picture right now.
pub fn sway() rl.Vector2 {
    const time: f32 = @floatCast(rl.getTime());
    return .init(@sin(time * 71) * trauma * trauma * 14, @sin(time * 57 + 2) * trauma * trauma * 11);
}

pub fn flash(color: rl.Color, strength: f32) void {
    flash_color = color;
    flash_strength = @min(strength, 0.32);
}

pub fn burst(origin: rl.Vector2, color: rl.Color, count: usize, force: f32) void {
    const random = prng.random();
    for (0..count) |_| {
        const angle = random.float(f32) * std.math.tau;
        const speed = force * (0.25 + 0.75 * random.float(f32));
        particles[next_particle] = .{
            .position = origin,
            .velocity = .init(@cos(angle) * speed, @sin(angle) * speed - force * 0.25),
            .gravity = force * 1.1,
            .life = 0.35 + random.float(f32) * 0.55,
            .size = 4 + @floor(random.float(f32) * 3) * 2,
            .spin = (random.float(f32) - 0.5) * 700,
            .color = if (random.uintLessThan(u8, 4) == 0) ui.cream else color.brightness((random.float(f32) - 0.5) * 0.4),
        };
        particles[next_particle].span = particles[next_particle].life;
        next_particle = (next_particle + 1) % particles.len;
    }
}

/// Glowing specks that drift upwards from somewhere inside a circle.
pub fn embers(origin: rl.Vector2, radius: f32, color: rl.Color) void {
    const random = prng.random();
    const life = 0.7 + random.float(f32) * 0.8;
    particles[next_particle] = .{
        .position = .init(origin.x + (random.float(f32) - 0.5) * radius * 2, origin.y + (random.float(f32) - 0.5) * radius * 0.7),
        .velocity = .init((random.float(f32) - 0.5) * 30, -40 - random.float(f32) * 50),
        .life = life,
        .span = life,
        .size = 4,
        .color = color,
    };
    next_particle = (next_particle + 1) % particles.len;
}

pub fn toss(from: rl.Vector2, to: rl.Vector2, count: usize, wait: f32, color: ?rl.Color) void {
    const random = prng.random();
    for (0..count) |i| {
        const n: f32 = @floatFromInt(i);
        flights[next_flight] = .{
            .from = .init(from.x + (random.float(f32) - 0.5) * 26, from.y + (random.float(f32) - 0.5) * 14),
            .to = .init(to.x + (random.float(f32) - 0.5) * 30, to.y + (random.float(f32) - 0.5) * 16),
            .wait = wait + n * (if (color == null) @as(f32, 0.045) else 0.015),
            .seconds = (if (color == null) @as(f32, 0.42) else 0.3) + random.float(f32) * 0.08,
            .bend = 40 + random.float(f32) * 60,
            .pitch = 0.9 + @min(n, 14) * 0.035,
            .color = color,
        };
        next_flight = (next_flight + 1) % flights.len;
    }
}

/// One big word across the middle of the table.
pub fn slam(color: rl.Color, comptime fmt: []const u8, args: anytype) void {
    if (announced.at < rl.getTime()) announced.at = -100;
    slammed = .{ .at = rl.getTime(), .color = color };
    slammed.len = (std.fmt.bufPrint(&slammed.buffer, fmt, args) catch return).len;
}

/// A band that sweeps across the screen when a new part of the round begins, once any big word has had its moment.
pub fn announce(color: rl.Color, comptime fmt: []const u8, args: anytype) void {
    announced = .{ .at = @max(rl.getTime(), slammed.at + 0.9), .color = color };
    announced.len = (std.fmt.bufPrint(&announced.buffer, fmt, args) catch return).len;
}

/// A small number that floats up from a point and fades.
pub fn number(at: rl.Vector2, color: rl.Color, comptime fmt: []const u8, args: anytype) void {
    const n = &numbers[next_number];
    next_number = (next_number + 1) % numbers.len;
    n.* = .{ .at = rl.getTime(), .color = color, .x = at.x, .y = at.y };
    n.len = (std.fmt.bufPrint(&n.buffer, fmt, args) catch return).len;
}

pub fn draw() void {
    const now = rl.getTime();
    const dt = @min(rl.getFrameTime(), 0.05);
    trauma = @max(0, trauma - dt * 1.7);

    for (&particles) |*p| {
        if (p.life <= 0) continue;
        p.life -= dt;
        p.velocity.y += p.gravity * dt;
        p.position = p.position.add(p.velocity.scale(dt));
        const left = std.math.clamp(p.life / p.span, 0, 1);
        const size = p.size * @min(1, left * 2);
        rl.drawRectanglePro(.init(p.position.x, p.position.y, size, size), .init(size / 2, size / 2), p.spin * left, p.color.fade(@min(1, left * 3)));
    }

    for (&flights) |*f| {
        if (f.seconds <= 0) continue;
        f.wait -= dt;
        if (f.wait > 0) continue;
        const late = -f.wait / f.seconds;
        if (late >= 1) {
            f.seconds = 0;
            if (f.color) |color| burst(f.to, color, 3, 120) else audio.play(.chips, f.pitch);
            continue;
        }
        const x = f.from.x + (f.to.x - f.from.x) * late;
        const y = f.from.y + (f.to.y - f.from.y) * late - @sin(late * std.math.pi) * f.bend;
        if (f.color) |color| {
            rl.drawCircleV(.init(x, y), 9, color.fade(0.3));
            rl.drawCircleV(.init(x, y), 5, color);
            rl.drawCircleV(.init(x, y), 2, ui.cream);
        } else {
            const squash = 0.35 + 0.65 * @abs(@cos(late * 9 + f.pitch * 20));
            rl.drawTexturePro(ui.assets.chip, .init(0, 0, 16, 16), .init(x, y, 32, 32 * squash), .init(16, 16 * squash), 0, .white);
        }
    }

    for (&numbers) |*n| {
        const age: f32 = @floatCast(now - n.at);
        if (age > 1.5) continue;
        const rise = 46 * (1 - @exp(-age * 3));
        ui.title(n.x, n.y - rise, 24 + 12 * ui.pop(age, 0.25), .center, n.color.fade(@min(1, (1.5 - age) * 3)), "{s}", .{n.buffer[0..n.len]});
    }

    const band: f32 = @floatCast(now - announced.at);
    if (band > 0 and band < 1.35) {
        const open = @min(1, band * 7) * @min(1, (1.35 - band) * 7);
        const drift = (band - 0.67) * 60 + std.math.pow(f32, (band - 0.67) * 1.5, 7) * 900;
        rl.drawRectangleRec(.init(-40, 308 - 42 * open, ui.width + 80, 84 * open), ui.ink.fade(0.82));
        for ([_]f32{ 308 - 42 * open, 304 + 42 * open }) |y| rl.drawRectangleRec(.init(-40, y, ui.width + 80, 4), announced.color);
        if (open > 0.4) ui.title(ui.width / 2 + drift, 280, 56, .center, announced.color.brightness(0.25), "{s}", .{announced.buffer[0..announced.len]});
    }

    const age: f32 = @floatCast(now - slammed.at);
    if (age < 1.25) {
        const alpha = @min(1, (1.25 - age) * 4);
        const scale = 1 + 1.6 * @exp(-age * 16);
        const tilt = 4 * @exp(-age * 7) * @sin(age * 40) - 3;
        rl.gl.rlPushMatrix();
        rl.gl.rlTranslatef(ui.width / 2, 236, 0);
        for (0..14) |i| {
            const turn: f32 = @as(f32, @floatFromInt(i)) * 25.7 + age * 20;
            rl.drawCircleSector(.init(0, 0), 330 * @min(1, age * 7), turn, turn + 9, 2, slammed.color.fade(0.2 * alpha));
        }
        rl.gl.rlRotatef(tilt, 0, 0, 1);
        rl.gl.rlScalef(scale, scale, 1);
        ui.title(0, -40, 80, .center, slammed.color.fade(alpha), "{s}", .{slammed.buffer[0..slammed.len]});
        rl.gl.rlPopMatrix();
    }

    if (flash_strength > 0.01) {
        rl.drawRectangle(-40, -40, ui.width + 80, ui.height + 80, flash_color.fade(flash_strength));
        flash_strength *= @exp(-6 * dt);
    }
}
