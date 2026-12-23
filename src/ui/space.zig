const std = @import("std");
const rl = @import("raylib");
const ui = @import("widgets.zig");

const Vector3 = rl.Vector3;

pub const table_a = 4.7;
pub const table_b = 2.9;
pub const rail = 0.42;
pub const deck: Vector3 = .init(2.75, 0.2, 0.1);
pub const discard: Vector3 = .init(3.6, 0.05, 0.1);
pub const pot: Vector3 = .init(0, 0, -0.3);

/// The viewer's own eyes, looking across the table from the near seat.
pub const chair: rl.Camera3D = .{
    .position = .init(0, 4.5, 7.3),
    .target = .init(0, 0.08, -0.8),
    .up = .init(0, 1, 0),
    .fovy = 44,
    .projection = .perspective,
};

/// Where the room is being watched from right now.
pub var camera = chair;

/// Seat 0 is the viewer. Everyone else is spread around the far side, clockwise from the left.
/// `reach` scales the distance from the middle, where 1 is the edge of the felt.
pub fn seat(step: usize, count: usize, reach: f32, y: f32) Vector3 {
    const turn = if (step == 0) 0.5 else 1 + (@as(f32, @floatFromInt(step)) - 0.5) / @as(f32, @floatFromInt(count - 1)) * 0.94 + 0.03;
    const angle = turn * std.math.pi;
    return .init(@cos(angle) * table_a * reach, y, @sin(angle) * table_b * reach);
}

/// The direction something at `from` should turn so that both the table and the viewer can see it.
pub fn yawToward(from: Vector3) f32 {
    return std.math.atan2(-from.x, 3.2 - from.z);
}

pub fn project(point: Vector3) rl.Vector2 {
    return rl.getWorldToScreenEx(point, camera, ui.width, ui.height);
}

/// An upright picture. `lean` tips it from lying flat (0) to standing (1), and `roll` spins it in its own plane.
pub const Pose = struct {
    center: Vector3,
    yaw: f32 = 0,
    lean: f32 = 1,
    roll: f32 = 0,

    pub fn mix(from: Pose, to: Pose, amount: f32) Pose {
        return .{
            .center = from.center.add(to.center.subtract(from.center).scale(amount)),
            .yaw = from.yaw + (to.yaw - from.yaw) * amount,
            .lean = from.lean + (to.lean - from.lean) * amount,
            .roll = from.roll + (to.roll - from.roll) * amount,
        };
    }

    /// Draws the texture several layers deep, which gives pixel art a solid, cut-out look.
    pub fn draw(pose: Pose, texture: rl.Texture2D, width: f32, height: f32, layers: u8, tint: rl.Color) void {
        const tip = pose.lean * std.math.pi / 2;
        const front: Vector3 = .init(@sin(pose.yaw), 0, @cos(pose.yaw));
        const flat_right: Vector3 = .init(@cos(pose.yaw), 0, -@sin(pose.yaw));
        const flat_up: Vector3 = .init(-front.x * @cos(tip), @sin(tip), -front.z * @cos(tip));
        const normal: Vector3 = .init(front.x * @sin(tip), @cos(tip), front.z * @sin(tip));
        const right = flat_right.scale(@cos(pose.roll)).subtract(flat_up.scale(@sin(pose.roll))).scale(width / 2);
        const up = flat_up.scale(@cos(pose.roll)).add(flat_right.scale(@sin(pose.roll))).scale(height / 2);
        for (0..layers) |layer| {
            const behind: f32 = @floatFromInt(layers - 1 - layer);
            const center = pose.center.subtract(normal.scale(behind * 0.025));
            quad(texture, .{
                center.subtract(right).add(up),
                center.subtract(right).subtract(up),
                center.add(right).subtract(up),
                center.add(right).add(up),
            }, .init(0, 0, 1, 1), if (behind == 0) tint else tint.brightness(-0.45));
        }
    }
};

/// Corners run counterclockwise from the top left.
pub fn quad(texture: rl.Texture2D, corners: [4]Vector3, uv: rl.Rectangle, tint: rl.Color) void {
    rl.gl.rlSetTexture(texture.id);
    rl.gl.rlBegin(rl.gl.rl_quads);
    rl.gl.rlColor4ub(tint.r, tint.g, tint.b, tint.a);
    for (corners, 0..) |corner, i| {
        rl.gl.rlTexCoord2f(if (i < 2) uv.x else uv.x + uv.width, if (i == 0 or i == 3) uv.y else uv.y + uv.height);
        rl.gl.rlVertex3f(corner.x, corner.y, corner.z);
    }
    rl.gl.rlEnd();
    rl.gl.rlSetTexture(0);
}
