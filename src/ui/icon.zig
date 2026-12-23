const builtin = @import("builtin");
const rl = @import("raylib");

extern fn objc_getClass(name: [*:0]const u8) ?*anyopaque;
extern fn sel_registerName(name: [*:0]const u8) ?*anyopaque;
extern fn objc_msgSend() void;

/// Puts the game's icon on the window, or in the Dock on macOS, where windows don't have icons.
/// Poketboy.app already comes with one, so there it is left alone.
pub fn apply() !void {
    if (builtin.os.tag == .macos) {
        const bytes = @embedFile("../assets/icon/poketboy.png");
        const send: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque = @ptrCast(&objc_msgSend);
        const sendObject: *const fn (?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque = @ptrCast(&objc_msgSend);
        const sendBytes: *const fn (?*anyopaque, ?*anyopaque, [*]const u8, usize) callconv(.c) ?*anyopaque = @ptrCast(&objc_msgSend);
        if (send(send(objc_getClass("NSBundle"), sel_registerName("mainBundle")), sel_registerName("bundleIdentifier")) != null) return;
        const data = sendBytes(objc_getClass("NSData"), sel_registerName("dataWithBytes:length:"), bytes, bytes.len);
        const image = sendObject(send(objc_getClass("NSImage"), sel_registerName("alloc")), sel_registerName("initWithData:"), data) orelse return;
        defer _ = send(image, sel_registerName("release"));
        const app = send(objc_getClass("NSApplication"), sel_registerName("sharedApplication"));
        _ = sendObject(app, sel_registerName("setApplicationIconImage:"), image);
        return;
    }
    const image = try rl.loadImageFromMemory(".png", @embedFile("../assets/icon/poketboy.png"));
    defer rl.unloadImage(image);
    rl.setWindowIcon(image);
}
