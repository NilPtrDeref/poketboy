const std = @import("std");
const rl = @import("raylib");

pub const Sound = enum { hover, click, card, chips, knock, fold, raise, all_in, whoosh, magic, zap, coin, dice, tick, boom, win, lose, register, turn, alert, drum, reveal, quack };

const voices = 4;
var sounds: std.EnumArray(Sound, [voices]rl.Sound) = undefined;
var next: std.EnumArray(Sound, usize) = .initFill(0);
var music: ?rl.Music = null;
var ready = false;

pub var sound_on = true;
pub var music_on = true;
/// Turned up as the pot grows, which nudges the band into playing a little faster.
pub var tension: f32 = 0;
/// Quietens the music while something more important is being heard.
pub var hush = false;

var loudness: f32 = 0;
var tempo: f32 = 1;

pub fn load() !void {
    rl.initAudioDevice();
    ready = rl.isAudioDeviceReady();
    if (!ready) return;
    inline for (comptime std.enums.values(Sound)) |sound| {
        const wave = try rl.loadWaveFromMemory(".wav", @embedFile("../assets/sounds/" ++ @tagName(sound) ++ ".wav"));
        defer rl.unloadWave(wave);
        const all = sounds.getPtr(sound);
        all[0] = rl.loadSoundFromWave(wave);
        for (all[1..]) |*alias| alias.* = rl.loadSoundAlias(all[0]);
    }
    music = try rl.loadMusicStreamFromMemory(".wav", @embedFile("../assets/sounds/music.wav"));
    rl.setMusicVolume(music.?, 0);
    rl.playMusicStream(music.?);
}

pub fn unload() void {
    if (music) |song| rl.unloadMusicStream(song);
    music = null;
    ready = false;
    rl.closeAudioDevice();
}

pub fn update() void {
    const song = music orelse return;
    const ease = 1 - @exp(-3 * rl.getFrameTime());
    loudness += (@as(f32, if (!music_on) 0 else if (hush) 0.12 else 0.42) - loudness) * ease;
    tempo += (1 + tension * 0.09 - tempo) * ease;
    rl.setMusicVolume(song, loudness);
    rl.setMusicPitch(song, tempo);
    rl.updateMusicStream(song);
}

pub fn play(sound: Sound, pitch: f32) void {
    if (!ready or !sound_on) return;
    const voice = next.getPtr(sound);
    const chosen = sounds.get(sound)[voice.*];
    voice.* = (voice.* + 1) % voices;
    rl.setSoundPitch(chosen, pitch * (1 + @as(f32, @floatFromInt(rl.getRandomValue(-3, 3))) / 100));
    rl.playSound(chosen);
}
