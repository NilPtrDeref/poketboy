#!/usr/bin/env python3
"""Regenerates every PNG in src/assets. Usage: python3 tools/generate_textures.py

Pictures are written in a small drawing language, one command per line or ';':
  R c x0 y0 x1 y1 [r]    rectangle, optional corner radius
  E c x0 y0 x1 y1        ellipse inside the box
  P c x y x y ...        filled polygon
  L c w x y x y ...      line of thickness w
  A c w x0 y0 x1 y1 a b  arc of the ellipse in the box, degrees clockwise from 3 o'clock
  S c cx cy r1 r2 n      n-pointed star with outer radius r1 and inner radius r2
  T c x y s text         5x7 text at scale s
  G c x y name           bitmap from GLYPHS
  D dx dy                move the origin for later commands
  M s                    mirror the layer, x -> s - x
  O [c]                  outline the layer and commit it
  N                      commit the layer without an outline
A lowercase command only paints over pixels already in the layer.
"""
import math
import random
import struct
import zlib
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "src" / "assets"

PALETTE = {
    "ink": "1a1626", "night": "2e2747", "plum": "4b3a78", "purple": "7a55b8", "lilac": "b391e6",
    "maroon": "7a1f3a", "red": "d13b45", "coral": "f0776a", "pink": "f7b2b5",
    "umber": "52301f", "brown": "6b3f2c", "oak": "7d4a31", "tan": "a9683f", "sand": "dba36a", "skin": "f2c79a", "cream": "f8ecd0", "white": "fffaf0",
    "orange": "e8832f", "gold": "f4b73a", "yellow": "fde06a",
    "forest": "1f4d3a", "felt": "235743", "green": "3f9a52", "lime": "8fd162",
    "navy": "24406e", "blue": "3b78c9", "sky": "7cc1ee", "ice": "cfeefa",
    "slate": "4d5468", "gray": "868ea3", "silver": "c3c9d6",
    "void": "120e1c", "tint1": "ffffff", "tint2": "dfdde4", "tint3": "9c97a8",
}

FONT = {
    "A": "7E1111117E", "B": "7F49494936", "C": "3E41414122", "D": "7F4141221C", "E": "7F49494941",
    "F": "7F09090901", "G": "3E4149497A", "H": "7F0808087F", "I": "00417F4100", "J": "2040413F01",
    "K": "7F08142241", "L": "7F40404040", "M": "7F020C027F", "N": "7F0408107F", "O": "3E4141413E",
    "P": "7F09090906", "Q": "3E4151215E", "R": "7F09192946", "S": "4649494931", "T": "01017F0101",
    "U": "3F4040403F", "V": "1F2040201F", "W": "3F4038403F", "X": "6314081463", "Y": "0708700807",
    "Z": "6151494543", "0": "3E4141413E", "1": "00427F4000", "2": "4261514946", "8": "3649494936",
    "!": "00005F0000", "?": "0201510906", "$": "242A7F2A12", "+": "08083E0808", "-": "0808080808",
}

GLYPHS = {
    "hearts": "..##...##.. .####.####. ########### ########### ########### .#########. ..#######.. ...#####... ....###.... .....#.....",
    "diamonds": ".....#..... ....###.... ...#####... ..#######.. .#########. ########### .#########. ..#######.. ...#####... ....###.... .....#.....",
    "spades": ".....#..... ....###.... ...#####... ..#######.. .#########. ########### ########### ########### .###.#.###. .....#..... ....###....",
    "clubs": "....###.... ...#####... ...#####... ...#####... .###.#.###. ########### ########### ########### .###.#.###. .....#..... ....###....",
    "hearts_small": ".##.##. ####### ####### ####### .#####. ..###.. ...#...",
    "diamonds_small": "...#... ..###.. .#####. ####### .#####. ..###.. ...#...",
    "spades_small": "...#... ..###.. .#####. ####### ##.#.## ...#... ..###..",
    "clubs_small": "..###.. ..###.. ###.### ####### ###.### ...#... ..###..",
    "two": ".#####. ##...## .....## ....##. ...##.. ..##... .##.... ##..... #######",
    "three": "####### ....##. ...##.. ..####. .....## .....## .....## ##...## .#####.",
    "four": "....##. ...###. ..####. .##.##. ##..##. ####### ....##. ....##. ....##.",
    "five": "####### ##..... ##..... ######. .....## .....## .....## ##...## .#####.",
    "six": "..####. .##.... ##..... ######. ##...## ##...## ##...## ##...## .#####.",
    "seven": "####### .....## ....##. ....##. ...##.. ...##.. ..##... ..##... ..##...",
    "eight": ".#####. ##...## ##...## .#####. ##...## ##...## ##...## ##...## .#####.",
    "nine": ".#####. ##...## ##...## ##...## ##...## .###### .....## ....##. .####..",
    "ten": ".##..####. ###.##..## .##.##..## .##.##..## .##.##..## .##.##..## .##.##..## .##.##..## .##..####.",
    "jack": "..##### ....##. ....##. ....##. ....##. ....##. ##..##. ##..##. .####..",
    "queen": ".#####. ##...## ##...## ##...## ##...## ##.#.## ##.#### ##..##. .###.##",
    "king": "##...## ##..##. ##.##.. ####... ###.... ####... ##.##.. ##..##. ##...##",
    "ace": "..###.. .##.##. ##...## ##...## ##...## ####### ##...## ##...## ##...##",
}

RANKS = "two three four five six seven eight nine ten jack queen king ace".split()
SUITS = {"clubs": ("forest", "ink", "green"), "diamonds": ("red", "maroon", "coral"),
         "hearts": ("red", "maroon", "coral"), "spades": ("night", "ink", "plum")}

PIP_LAYOUT = {
    "two": [(1, 18), (1, 82)],
    "three": [(1, 18), (1, 50), (1, 82)],
    "four": [(0, 18), (2, 18), (0, 82), (2, 82)],
    "five": [(0, 18), (2, 18), (1, 50), (0, 82), (2, 82)],
    "six": [(0, 18), (2, 18), (0, 50), (2, 50), (0, 82), (2, 82)],
    "seven": [(0, 18), (2, 18), (1, 34), (0, 50), (2, 50), (0, 82), (2, 82)],
    "eight": [(0, 18), (2, 18), (1, 34), (0, 50), (2, 50), (1, 66), (0, 82), (2, 82)],
    "nine": [(0, 18), (2, 18), (0, 39), (2, 39), (1, 50), (0, 61), (2, 61), (0, 82), (2, 82)],
    "ten": [(0, 18), (2, 18), (1, 28), (0, 39), (2, 39), (0, 61), (2, 61), (1, 72), (0, 82), (2, 82)],
}

COURT = {
    "hearts": dict(a="red", b="maroon", c="coral", h="gold", H="orange", s="skin", S="sand"),
    "diamonds": dict(a="orange", b="tan", c="gold", h="brown", H="ink", s="sand", S="tan"),
    "clubs": dict(a="green", b="forest", c="lime", h="orange", H="tan", s="lime", S="green"),
    "spades": dict(a="blue", b="navy", c="sky", h="silver", H="gray", s="lilac", S="purple"),
}

FACES = {
    "jack": """
        P {h} 11 16 28 16 31 27 26 30 13 30 8 27; p {H} 8 27 11 16 13 16 13 30; O
        P {a} 2 37 5 30 14 27 25 27 34 30 37 37; p {b} 26 27 34 30 37 37 28 37; O
        P gold 12 27 27 27 24 33 19 36 15 33; l tan 1 19 30 19 35; O
        E {s} 12 11 27 29; e {S} 12 24 27 32; e {s} 12 12 27 27; O
        P {a} 9 14 10 7 18 4 27 5 31 12 29 14; p {c} 10 7 18 4 22 5 12 10; r {b} 9 12 31 14; O
        P white 27 9 30 2 36 1 37 5 32 9; p silver 30 8 36 3 37 5 32 9; O
        R white 14 18 17 20; R white 22 18 25 20; R ink 16 18 17 20; R ink 24 18 25 20
        L {S} 1 20 21 20 23; L ink 1 17 26 19 26 22 25; N
    """,
    "queen": """
        P {h} 12 9 27 9 32 20 33 32 6 32 7 20; p {H} 6 32 7 20 10 14 12 32; p {H} 33 32 32 20 30 15 28 32; O
        P {a} 3 37 7 31 15 28 24 28 32 31 36 37; p {c} 14 29 25 29 22 37 17 37; O
        P {s} 15 25 24 25 25 30 19 34 14 30; O
        E {s} 12 9 27 28; O
        P {h} 12 16 13 9 26 9 27 16 21 12; O
        P gold 11 10 10 2 15 6 19 1 20 1 24 6 29 2 28 10; p yellow 11 10 10 2 14 6 14 10; r red 19 6 20 8; O
        R white 14 18 17 20; R white 22 18 25 20; R ink 15 18 16 20; R ink 23 18 24 20
        L ink 1 13 17 17 17; L ink 1 22 17 26 17; L {S} 1 19 21 20 22
        R red 18 25 21 25; R red 19 26 20 26; R white 16 31 16 31; R white 18 33 18 33; R white 21 33 21 33; R white 23 31 23 31; N
    """,
    "king": """
        P {a} 1 37 4 29 14 26 25 26 35 29 38 37; p {b} 26 27 35 29 38 37 29 37; O
        P white 8 29 31 29 27 37 12 37; r ink 12 32 12 33; r ink 17 34 17 35; r ink 22 34 22 35; r ink 27 32 27 33; O
        E {s} 11 9 28 29; O
        P {h} 10 17 13 22 19 22 20 22 26 22 29 17 30 28 25 34 19 37 14 34 9 28; p {H} 26 22 29 17 30 28 25 34 19 37 24 28; O
        P gold 10 13 10 3 15 7 19 1 20 1 24 7 29 3 29 13; p yellow 10 13 10 3 13 6 13 13; r tan 10 12 29 13; r red 19 7 20 9; r {c} 13 9 14 10; r {c} 25 9 26 10; O
        R white 14 17 17 19; R white 22 17 25 19; R ink 16 17 17 19; R ink 22 17 23 19
        L {H} 1 13 15 17 16; L {H} 1 22 16 26 15; L {S} 1 19 20 20 21; L {H} 1 15 24 19 23 20 23 24 24; L ink 1 18 26 21 26; N
    """,
}

COURT_EXTRAS = {
    "hearts": "R coral 13 22 14 23; R coral 25 22 26 23; N",
    "diamonds": "A yellow 1 20 15 27 22 0 360; L yellow 1 27 21 29 28; N",
    "clubs": "P lime 11 17 5 13 6 18 11 22; O; P lime 28 17 34 13 33 18 28 22; O",
    "spades": "R ink 13 17 18 21 1; L ink 1 12 16 27 14; N",
}

ACES = {
    "hearts": "P {m} 16 46 56 46 36 73; E {m} 16 31 37 53; E {m} 35 31 56 53",
    "diamonds": "P {m} 36 25 57 50 36 75 15 50",
    "spades": "P {m} 16 48 36 26 56 48; E {m} 16 40 37 61; E {m} 35 40 56 61; P {m} 36 54 43 73 29 73",
    "clubs": "E {m} 26 27 46 47; E {m} 15 42 35 62; E {m} 37 42 57 62; E {m} 30 42 42 56; P {m} 36 54 43 73 29 73",
}

ITEMS = {
    "lucky_penny": """
        E brown 4 8 41 45; E tan 4 4 41 41; e sand 7 7 38 38; e tan 9 9 38 38; O
        L green 3 23 23 27 35; E green 13 12 23 22; E green 23 12 33 22; E green 13 22 23 32; E green 23 22 33 32
        e lime 15 14 19 18; e lime 25 14 29 18; e lime 15 24 19 28; e lime 25 24 29 28; O
        S white 39 9 7 2 4; O
    """,
    "loaded_dice": """
        P red 3 12 22 21 22 43 3 34; P maroon 22 21 41 12 41 34 22 43; P coral 3 12 22 3 41 12 22 21
        r white 21 7 23 8; r white 26 9 28 10; r white 31 12 33 13; r white 13 11 15 12; r white 18 13 20 14; r white 23 16 25 17
        r white 7 17 8 19; r white 7 23 8 25; r white 7 29 8 31; r white 15 21 16 23; r white 15 27 16 29; r white 15 34 16 36
        r white 27 22 28 24; r white 27 28 28 30; r white 35 18 36 20; r white 35 24 36 26; O
        A gray 3 32 24 41 33 160 380; O
        P slate 31 31 42 31 46 46 27 46; p gray 31 31 34 31 31 46 27 46; t white 32 37 1 KG; O
    """,
    "sticky_fingers": """
        L skin 6 15 31 11 10; L skin 6 21 28 20 6; L skin 6 29 28 30 7; L skin 6 34 31 39 13; L skin 6 14 39 5 28
        E skin 10 25 37 45; R skin 15 38 32 47; e sand 22 34 38 46; e skin 12 27 33 43; l sand 1 16 36 24 38 30 35
        l tan 1 17 22 18 29; l tan 1 25 21 25 29; l tan 1 33 23 32 30; O
        E lime 7 5 15 13; E lime 16 1 24 9; E lime 26 2 34 10; E lime 35 8 43 16; E lime 1 23 9 31
        L lime 2 14 10 18 15 22 14 23 7; L lime 2 32 9 34 15 38 14
        L lime 3 30 8 30 20; E lime 27 19 32 25; L lime 3 4 30 4 37; E lime 2 36 6 42; L lime 2 42 13 42 24; E lime 40 23 44 29; L lime 2 11 10 11 19
        r white 9 7 10 9; r white 18 3 19 5; r white 28 4 29 6; r white 37 10 38 12; r white 2 25 3 27; r green 31 21 31 23; r green 43 25 43 27; r green 5 38 5 40; O
    """,
    "pocket_ace": """
        P white 13 1 36 5 33 32 9 28; p silver 33 5 36 5 33 32 30 32; t red 15 5 1 A; g red 19 9 hearts; O
        P blue 4 19 43 19 43 36 24 46 4 36; p navy 36 19 43 19 43 36 24 46 24 42 36 36; r sky 4 19 43 22
        l gold 1 8 25 8 28; l gold 1 8 31 8 34; l gold 1 11 36 14 38; l gold 1 17 39 20 41; l gold 1 39 25 39 28; l gold 1 39 31 39 34; l gold 1 36 36 33 38; l gold 1 30 39 27 41
        O
        E gold 3 17 7 21; O; E gold 40 17 44 21; O
    """,
    "suspicious_sunglasses": """
        E sand 4 1 43 46; e tan 4 6 43 52; e sand 4 0 43 44; O
        E white 10 9 21 21; E white 26 9 37 21; e ink 16 12 20 18; e ink 32 12 36 18; O
        L brown 3 9 4 20 8; L brown 3 27 5 38 3; N
        P night 1 19 22 19 21 31 16 35 8 35 3 31; P night 25 19 46 19 44 31 39 35 31 35 26 31; R night 20 19 27 22
        l slate 1 3 20 21 20; l slate 1 26 20 44 20; l gray 2 7 30 14 23; l gray 1 12 32 18 25; l gray 2 31 30 38 23; l gray 1 36 32 42 25; O
        L ink 1 17 41 26 41 30 38; N
    """,
    "hot_potato": """
        P red 6 30 2 15 9 18 11 5 18 12 24 1 30 11 37 4 38 16 45 12 42 30; p orange 9 30 7 20 13 21 15 11 20 17 24 7 29 17 34 10 35 20 41 18 38 30
        p yellow 12 30 16 21 20 23 24 14 28 23 32 20 36 30; O
        P tan 8 28 16 20 30 19 40 24 43 34 38 43 24 46 10 44 4 36; p sand 9 29 16 22 29 21 36 24 38 31 32 38 18 40 8 37
        r tan 11 34 12 34; r tan 34 27 35 27; r brown 37 35 39 36; r brown 13 41 15 42; r tan 26 23 27 23; O
        E white 13 24 21 33; e ink 16 28 18 31; O; E white 26 24 34 33; e ink 29 28 31 31; O
        E maroon 20 35 27 42; e coral 22 39 25 42; O
        P sky 42 20 45 26 43 28 40 26; O
    """,
    "communism": """
        L tan 3 7 4 7 40; O; E gold 5 1 9 5; O
        P red 10 5 18 3 28 7 36 7 45 4 45 23 36 26 28 26 18 22 10 24; p maroon 26 6 30 7 30 26 26 25; p coral 13 4 17 4 17 8 13 9
        s gold 28 15 11 5 5; r maroon 26 13 30 14; r maroon 26 16 30 17; O
        R gold 2 36 14 44; E gold 2 42 14 46; E yellow 2 33 14 38; l tan 1 2 40 14 40; l tan 1 2 43 14 43; O
        R gold 18 36 30 44; E gold 18 42 30 46; E yellow 18 33 30 38; l tan 1 18 40 30 40; l tan 1 18 43 30 43; O
        R gold 34 36 46 44; E gold 34 42 46 46; E yellow 34 33 46 38; l tan 1 34 40 46 40; l tan 1 34 43 46 43; O
    """,
    "the_ol_switcheroo": """
        R white 1 1 17 23 2; r red 3 3 15 21 1; l coral 1 3 12 9 3; l coral 1 3 21 15 3; l coral 1 9 21 15 12; l coral 1 3 12 9 21; l coral 1 3 3 15 21; l coral 1 9 3 15 12; O
        R white 30 24 46 46 2; r blue 32 26 44 44 1; s sky 38 35 6 3 5; O
        L gold 4 22 7 39 7 39 14; P gold 31 14 46 14 39 21; l yellow 1 21 6 37 6; O
        L gold 4 25 41 9 41 9 34; P gold 1 33 16 33 9 26; l yellow 1 11 40 25 40; O
    """,
    "marked_card": """
        P white 7 6 30 2 36 40 13 45; p silver 27 2 30 2 36 40 13 45 13 42 32 39; g red 14 16 hearts; t red 10 8 1 8; O
        L purple 2 12 21 25 17 15 25 28 21 19 30 28 27; N
        L plum 9 42 6 34 17; l purple 3 40 5 32 16; O
        P silver 28 16 36 22 30 26 27 24; O; P purple 28 23 30 25 25 28; O
        R lilac 38 5 39 5; N
    """,
    "participation_trophy": """
        A gold 3 4 7 18 20 80 280; O; A gold 3 29 7 43 20 260 460; O
        P gold 12 5 35 5 33 20 27 27 20 27 14 20; p yellow 13 5 18 5 19 24 15 20; p orange 31 5 35 5 33 20 27 27 24 27 30 19; O
        R yellow 10 2 37 5 1; r gold 28 3 37 5; O
        R gold 21 27 26 34; r orange 24 27 26 34; O
        R brown 10 34 37 46 1; r tan 10 34 37 35; t cream 15 37 1 8TH; O
        R ink 18 11 19 14; R ink 28 11 29 14; L ink 1 19 19 28 19; N
    """,
    "tax_collector": """
        P slate 1 47 3 38 14 33 27 33 38 38 40 47; p gray 1 47 3 38 8 36 8 47; p white 15 33 26 33 20 44; p red 19 35 22 35 23 42 20 46 18 42; O
        E skin 9 11 32 36; e sand 9 20 32 42; e skin 9 9 31 33; O
        P brown 20 26 26 25 34 28 32 32 26 30 20 29 15 30 9 32 7 28 14 25; O
        E night 9 1 32 20; r maroon 9 11 32 14; l plum 2 13 7 17 4; O
        R night 4 14 37 17 1; l plum 1 6 14 34 14; O
        R white 13 20 16 22; R ink 15 20 16 22; L ink 1 11 19 17 20; R white 23 20 27 24; R ink 24 21 25 23; A gold 1 21 18 29 26 0 360; N
        P sand 32 30 42 30 40 33 46 40 45 45 41 47 32 47 28 45 27 40 33 33; p tan 42 34 46 40 45 45 41 47 36 47 42 42; t forest 34 37 1 $; r red 33 32 41 33; O
    """,
    "banana_peel": """
        P gold 25 10 34 13 42 23 46 36 45 45 38 39 32 30 24 25; p cream 28 17 34 20 39 28 42 38 37 34 30 27; O
        P yellow 22 10 13 13 5 23 1 36 2 45 9 39 15 30 23 25; p cream 19 17 13 20 8 28 5 38 10 34 17 27; O
        P yellow 20 7 27 7 32 20 34 34 29 41 23 46 17 40 14 34 16 20; p gold 26 7 27 7 32 20 34 34 29 41 24 46 27 34
        l tan 1 21 22 21 28; l tan 1 18 27 18 31; r tan 24 33 25 35; r tan 21 38 21 39; O
        P brown 20 2 26 1 27 8 20 8; p tan 20 2 22 2 23 8 20 8; O
    """,
    "emergency_exit": """
        R green 1 3 46 44 3; r lime 3 4 44 4; r forest 2 43 45 44; O
        R white 31 6 43 26; r forest 34 9 43 26; r lime 36 11 43 26; N
        E white 18 5 23 10; L white 4 19 13 16 19; L white 2 19 13 25 14 28 11; L white 2 17 13 12 14 9 18; L white 3 16 20 22 21 22 26; L white 3 15 20 12 24 5 24; N
        T white 3 29 2 EXIT; N
    """,
    "mirror_mirror": """
        L gold 6 23 32 23 41; l yellow 1 21 32 21 42; l orange 1 25 32 25 42; O; E red 19 40 27 46; O
        E gold 7 3 39 34; e orange 9 6 39 35; e gold 9 5 37 32; O
        E sky 12 8 34 30; e ice 12 6 31 27; p white 15 19 24 9 27 10 16 23; O
        R navy 18 14 20 18; R navy 26 14 28 18; L navy 2 17 22 20 25 26 25 29 21; R coral 15 21 16 22; R coral 30 21 31 22; N
        P red 23 1 28 5 23 9 18 5; r pink 22 3 23 4; O; E red 5 17 9 21; O; E red 37 17 41 21; O
    """,
    "amnesia_pills": """
        R orange 9 13 34 46 3; r gold 11 14 13 45; r tan 32 14 34 45; O
        R cream 9 20 34 39; r silver 32 20 34 39; t purple 17 23 2 ?; O
        R white 7 2 36 12 2; r silver 7 9 36 12; r gray 11 4 11 11; r gray 16 4 16 11; r gray 21 4 21 11; r gray 26 4 26 11; r gray 31 4 31 11; O
        L coral 7 33 43 42 36; p white 38 43 32 36 47 26 48 40; l pink 1 32 40 35 38; O
        E sky 36 24 45 31; e blue 36 28 45 33; l white 1 38 27 43 27; O
    """,
    "counterfeit_cash": """
        P forest 6 6 46 9 44 32 4 29; O
        P lime 1 12 45 12 45 37 1 37; L green 1 3 14 43 14 43 35 3 35 3 14; O
        L green 3 7 37 7 42; E green 5 40 9 46; O; L green 3 38 37 38 40; E green 36 38 40 43; O
        E cream 13 10 34 39; O
        E skin 16 13 31 36; O
        P night 17 25 30 25 33 30 24 29 15 30; N
        P coral 22 18 25 18 28 25 20 25; O
        A ink 2 14 15 22 23 0 360; A ink 2 25 15 33 23 0 360; R ink 22 18 25 18; R white 17 18 19 20; R white 28 18 30 20; R ink 19 18 19 19; R ink 28 18 28 19; N
        L ink 2 15 12 21 14; L ink 2 26 14 32 12; N
        T forest 5 16 1 $; T forest 38 27 1 $; N
    """,
    "rubber_duck": """
        P yellow 2 23 10 27 24 26 40 25 44 32 41 40 33 45 14 45 6 40 2 32; p gold 4 34 20 41 44 32 41 40 33 45 14 45 6 40; O
        E yellow 17 2 39 26; e gold 17 10 39 30; e yellow 17 0 38 24; O
        P orange 37 11 46 13 46 16 40 19 36 17; p red 38 16 46 15 46 16 40 19; O
        P gold 11 29 27 29 29 34 23 39 15 38; l orange 1 14 34 22 34; l yellow 1 12 30 25 30; O
        E white 28 7 34 14; e ink 31 9 33 12; O
        L white 2 21 8 24 5; N
    """,
    "double_or_nothing": """
        E gold 1 1 46 46; e yellow 3 3 40 40; e gold 5 5 46 46; p night 27 0 48 0 48 48 19 48 26 26 20 24; p slate 29 4 36 5 42 10 43 14 38 10 29 7
        O
        L white 1 27 1 20 24 26 26 19 46; N
        T ink 3 20 1 X; T ink 10 16 2 2; T silver 30 16 2 0; N
        L red 2 29 33 42 13; N
    """,
    "divine_intervention": """
        P gold 11 18 36 18 46 47 1 47; P yellow 14 18 33 18 40 47 7 47; P cream 18 18 29 18 32 47 15 47; N
        R white 15 24 32 46 2; r silver 31 25 32 46; s purple 23 35 8 3 5; s gold 23 35 4 2 5; r red 17 26 18 27; r blue 29 43 30 44; O
        E white 3 10 18 22; E white 11 7 29 21; E white 24 8 38 21; E white 31 12 45 22; R white 9 16 39 22; e ice 3 17 20 24; e ice 17 17 34 25; e ice 32 17 45 24; O
        A gold 2 13 2 33 7 0 360; O
    """,
}

CAT = """
    P {a} 1 16 2 1 13 9 21 9 32 1 33 16 32 26 24 32 10 32 2 26; p {b} 28 6 32 1 33 16 32 26 24 32 20 32 29 22; p pink 4 5 5 13 10 10; p pink 30 5 29 13 24 10
    l {b} 1 17 9 17 14; l {b} 1 13 9 13 12; l {b} 1 21 9 21 12; O
    E white 7 14 14 23; e ink 10 16 12 21; O; E white 20 14 27 23; e ink 23 16 25 21; O
    P pink 15 23 19 23 17 25; L ink 1 13 27 15 28 17 26 19 28 21 27; L ink 1 0 21 5 22; L ink 1 0 26 5 25; L ink 1 29 22 34 21; L ink 1 29 25 34 26; N
"""
PAWN = "E {a} 3 0 11 8; P {a} 5 8 9 8 14 20 0 20; p {b} 8 9 9 8 14 20 9 20; e {b} 7 3 11 8; e {a} 3 0 9 7; O;"

TRICKS = {
    "counterspell": ("COUNTER", "SPELL", "burst", "navy", "night", """
        P red 0 8 16 18 22 27 20 38 12 42 4 38 1 28; p orange 3 16 15 22 19 29 17 36 11 39 6 35 4 28; E yellow 8 25 17 35; O
        P blue 22 13 39 7 56 13 56 32 50 43 39 54 28 43 22 32; p sky 25 16 39 11 39 50 30 41 25 31; p navy 52 14 56 13 56 32 50 43 39 54 39 50 47 41 52 31; O
        S gold 39 29 13 5 6; e white 36 26 42 32; O
        P yellow 21 20 14 16 19 23; O; P yellow 21 40 13 46 18 37; O; P white 21 28 11 30 21 33; O
    """),
    "no_u": ("NO U", "", "stripes", "sky", "ice", """
        L red 9 49 56 49 24 46 15 39 9 30 7 21 9 14 15 11 24 11 38; P red 0 37 22 37 11 53; l coral 2 47 54 47 24 44 16 38 11 30 9; O
        E yellow 18 20 42 45; e gold 18 26 42 49; e yellow 18 18 42 43; O
        E white 21 27 28 34; r gold 20 26 29 29; e ink 22 30 25 34; O; E white 32 27 39 34; r gold 31 26 40 29; e ink 33 30 36 34; O
        L ink 2 24 38 30 40 37 36; L ink 1 38 34 39 36; L brown 2 21 24 28 25; L brown 2 32 23 39 21; N
    """),
    "yoink": ("YOINK!", "", "burst", "coral", "red", """
        P blue 10 40 17 32 43 32 50 40 30 61; p sky 10 40 17 32 25 32 20 40; p ice 20 40 25 32 35 32 40 40; p sky 20 40 40 40 30 61; O
        L white 7 41 24 48 38; O
        R plum 20 -2 40 12; r purple 20 -2 27 12; O; R gold 18 11 42 17 1; r orange 34 11 42 17; O
        P white 19 17 41 17 45 27 41 33 18 33 15 26; p silver 38 17 41 17 45 27 41 33 36 33; O
        L white 6 18 27 14 40; O; L white 6 26 29 25 41; O; L white 6 34 29 35 41; O
        L cream 2 6 34 6 18; L cream 2 11 28 11 8; L cream 2 53 34 53 18; L cream 2 48 20 48 6; L cream 2 4 50 4 44; L cream 2 55 50 55 44; N
    """),
    "copycat": ("COPYCAT", "", "dots", "lilac", "purple",
                "D 24 26;" + CAT.format(a="sky", b="blue") + "D -21 -20;" + CAT.format(a="orange", b="tan")
                + "D -3 -6; L white 3 40 8 48 8 48 15; P white 43 14 53 14 48 20; O; L white 3 11 45 11 52 17 52; P white 16 47 16 57 22 52; O"),
    "butterfingers": ("BUTTER", "FINGERS", "stripes", "pink", "cream", """
        P skin 12 41 48 41 47 53 41 62 20 62 13 54; p sand 42 41 48 41 47 53 41 62 34 62 42 52; L skin 8 47 50 54 39; O
        R yellow 9 24 17 46 1; r gold 15 24 17 46; r white 10 25 11 29; O; R yellow 19 19 27 46 1; r gold 25 19 27 46; r white 20 20 21 24; O
        R yellow 29 20 37 46 1; r gold 35 20 37 46; r white 30 21 31 25; O; R yellow 39 25 47 46 1; r gold 45 25 47 46; r white 40 26 41 30; O
        R yellow 9 43 47 47 2; L yellow 3 13 45 13 53; L yellow 3 24 45 24 50; L yellow 4 34 45 34 56; L yellow 3 44 45 44 51; O
        P purple 32 11 41 6 47 14 45 19 38 22 33 19; p lilac 34 12 38 10 37 18 35 17; O; P ice 34 5 38 3 41 7 36 10; O; P tan 32 3 36 1 37 3 34 5; O
        L red 2 24 12 20 8; L red 2 27 7 25 2; L red 2 51 12 56 9; L red 2 51 19 56 21; N
    """),
    "objection": ("OBJECTION!", "", "burst", "sky", "blue", """
        S red 29 22 23 16 11; O; S white 29 22 19 13 11; O; P red 26 9 32 9 31 23 27 23; R red 27 27 31 31 1; N
        P navy 62 34 62 60 45 56 45 38; p blue 62 34 62 40 45 43 45 38; O; R white 40 37 45 57; r silver 40 53 45 57; O
        P skin 23 39 34 36 40 39 40 55 30 57 23 54; p sand 23 51 40 52 40 55 30 57 23 54; O
        L skin 6 28 41 5 41; r sand 3 43 22 44; O; L skin 5 34 38 26 35; O
        L ink 1 23 47 30 47; L ink 1 23 51 30 51; N
    """),
    "fine_print": ("FINE", "PRINT", "dots", "green", "lime", """
        R cream 6 3 43 58 1; r sand 41 4 43 58; O
        R maroon 11 7 34 9; L gray 1 11 14 37 14; L gray 1 11 17 34 17; L gray 1 11 20 37 20; L gray 1 11 23 30 23
        L silver 1 11 28 37 28; L silver 1 11 30 37 30; L silver 1 11 32 37 32; L silver 1 11 34 37 34; L silver 1 11 36 37 36; L silver 1 11 38 37 38; L silver 1 11 40 37 40; L silver 1 11 42 37 42; L silver 1 11 44 37 44; N
        L blue 2 11 53 14 49 16 54 20 50 23 53; N
        L brown 6 47 47 56 57; l tan 2 46 47 54 56; O
        E gold 21 22 51 52; e orange 24 25 51 52; e gold 23 24 49 50; O
        E ice 24 25 48 49; p white 27 36 36 27 39 28 28 40; O
        T green 27 30 1 +; T red 27 40 1 -; T green 40 40 1 +; T red 40 30 1 -; L ink 1 33 44 40 29; N
    """),
    "second_opinion": ("SECOND", "OPINION", "stripes", "ice", "white", """
        P white 0 64 2 52 12 46 28 46 40 52 42 64; p silver 34 49 40 52 42 64 36 64; p sky 14 46 26 46 20 56; O
        E skin 6 16 34 47; e sand 6 28 34 52; e skin 6 14 32 44; O
        P gray 5 30 6 18 14 12 26 12 34 18 35 30 31 22 9 22; p silver 6 24 8 17 14 13 22 13 10 20; O
        L night 2 6 21 34 21; E silver 14 12 26 23; e white 15 13 22 20; e slate 18 16 21 19; O
        A night 2 9 26 18 35 0 360; A night 2 22 26 31 35 0 360; R night 18 29 22 30; R ink 13 30 14 32; R ink 26 30 27 32; N
        P gray 11 38 20 36 29 38 26 41 20 39 14 41; O; L ink 1 18 43 23 43; N
        A slate 2 8 44 32 60 10 170; E gold 17 57 23 63; O
        R white 33 3 57 27 4; P white 36 24 34 34 44 26; O
        R red 37 7 53 23 3; r coral 38 8 52 9; e white 39 10 42 13; e white 48 10 51 13; e white 39 17 42 20; e white 48 17 51 20; e white 43 13 47 17; O
    """),
    "sleight_of_hand": ("SLEIGHT", "OF HAND", "dots", "maroon", "red", """
        P white 2 23 13 16 20 28 9 35; p blue 4 24 12 19 17 28 9 33; O
        P night -2 33 15 30 18 54 -2 60; p plum -2 33 15 30 15 35 -2 38; O; P white 14 28 21 27 24 54 17 56; p silver 17 50 23 49 24 54 17 56; O; E gold 17 39 21 43; O
        P white 27 3 50 9 42 40 19 34; p silver 47 8 50 9 42 40 39 39; t red 28 7 1 A; g red 29 15 hearts; O
        P skin 22 31 35 29 42 35 42 48 34 54 24 52; p sand 24 48 42 44 42 48 34 54 24 52; O
        L skin 6 38 34 50 28; O; L skin 6 39 40 53 36; O; L skin 6 38 46 51 45; O; L skin 6 27 32 32 22; O
        S yellow 53 14 6 2 4; O; S yellow 8 9 7 2 4; O; S yellow 49 55 5 2 4; O
    """),
    "peekaboo": ("PEEKABOO", "", "burst", "gold", "orange", """
        P purple 14 10 9 -1 20 5; O; P purple 46 10 51 -1 40 5; O
        E purple 6 3 54 50; e plum 40 6 60 50; e purple 6 3 49 50; O
        E white 13 10 29 29; e ink 18 18 26 28; e white 19 19 21 22; O; E white 32 10 48 29; e ink 35 18 43 28; e white 36 19 38 22; O
        L plum 2 14 8 22 6; L plum 2 39 6 47 8; N
        R white 8 31 52 66 3; r red 11 34 49 66 2; l coral 2 11 54 30 34; l coral 2 14 64 44 34; l coral 2 30 64 49 44; l coral 2 30 64 11 44; l coral 2 46 64 16 34; l coral 2 49 54 30 34; O
        E lilac 5 26 11 38; O; E lilac 12 26 18 39; O; E lilac 19 26 25 38; O; E lilac 35 26 41 38; O; E lilac 42 26 48 39; O; E lilac 49 26 55 38; O
    """),
    "silence": ("SILENCE!", "", "dots", "plum", "night", """
        E yellow 5 5 54 56; e gold 5 14 54 64; e yellow 5 3 52 52; O
        E white 14 15 26 30; e ink 18 20 23 27; r white 19 21 20 22; O; E white 33 15 45 30; e ink 36 20 41 27; r white 37 21 38 22; O
        L brown 2 13 13 23 10; L brown 2 36 10 46 13; N
        R slate 11 36 46 43 2; r ink 12 39 45 40; r silver 13 37 14 38; r silver 17 37 18 38; r silver 21 37 22 38; r silver 25 37 26 38; r silver 29 37 30 38; r silver 33 37 34 38; r silver 37 37 38 38; r silver 41 37 42 38
        r silver 15 41 16 42; r silver 19 41 20 42; r silver 23 41 24 42; r silver 27 41 28 42; r silver 31 41 32 42; r silver 35 41 36 42; r silver 39 41 40 42; O
        R silver 42 35 49 44 2; r white 43 36 44 42; O; R silver 44 45 48 55 2; r slate 46 51 46 53; O
        P sky 50 20 54 27 51 30 48 27; O
    """),
    "finders_keepers": ("FINDERS", "KEEPERS", "burst", "lime", "green", """
        E gray 10 34 49 68; e silver 18 42 41 68; O
        E gray 6 2 19 16; e pink 9 5 16 13; O; E gray 40 2 53 16; e pink 43 5 50 13; O
        P gray 12 8 22 4 37 4 47 8 53 24 44 34 30 40 15 34 6 24; p white 6 24 14 14 25 14 30 22 34 14 45 14 53 24 44 34 30 40 15 34
        p night 8 23 15 16 24 16 27 24 20 30 12 29; p night 51 23 44 16 35 16 32 24 39 30 47 29; O
        E white 15 18 22 26; e ink 18 21 21 25; O; E white 37 18 44 26; e ink 38 21 41 25; O
        E ink 26 28 33 33; L ink 1 30 33 30 35; L ink 1 24 35 27 37 30 35 33 37 36 35; N
        P sky 16 46 22 40 38 40 44 46 30 61; p ice 16 46 22 40 27 40 24 46; p white 24 46 27 40 33 40 36 46; p blue 36 46 44 46 30 61; O
        E slate 9 43 21 54; l ink 1 17 47 20 47; l ink 1 17 50 20 50; O; E slate 39 43 51 54; l ink 1 40 47 43 47; l ink 1 40 50 43 50; O
        S white 47 38 5 1 4; O
    """),
    "delayed_reaction": ("DELAYED", "REACTION", "stripes", "skin", "cream", """
        P lime 3 38 6 29 13 28 17 36 22 46 50 46 59 55 8 55 4 48; p green 4 48 20 51 50 50 59 55 8 55; O
        L lime 3 6 30 4 18; O; L lime 3 13 29 15 17; O; E white 0 11 8 19; e ink 2 14 4 17; O; E white 12 10 20 18; e ink 14 13 16 16; O
        L ink 1 6 41 9 42 13 40; N
        E tan 18 8 57 47; e brown 22 12 57 47; e tan 20 10 54 44; O
        E cream 23 13 52 42; e white 23 13 49 39; O
        R ink 37 15 38 18; R ink 37 37 38 40; R ink 25 27 28 28; R ink 47 27 50 28; R gray 29 19 30 20; R gray 45 19 46 20; R gray 29 35 30 36; R gray 45 35 46 36
        L ink 2 37 27 37 20; L red 2 37 27 44 31; E ink 36 26 39 29; N
        L sky 2 30 58 50 58; L sky 2 18 60 34 60; N
    """),
    "collateral_damage": ("COLLATERAL", "DAMAGE", "dots", "night", "plum", """
        S red 30 31 31 18 12; O; S orange 30 31 25 15 12; N; S yellow 30 31 19 11 12; N
        E night 19 24 39 44; e plum 21 26 31 36; e white 24 28 27 31; O; R slate 27 20 33 25; O; L sand 2 30 20 33 15 38 14; O; S white 40 13 5 2 5; O red
        D 2 2; """ + PAWN.format(a="coral", b="red") + """
        D 41 36; """ + PAWN.format(a="sky", b="blue") + """
        D -43 -38; L white 2 19 22 16 18; L white 2 42 42 45 46; N
        P slate 48 8 54 6 55 12 50 13; O; P slate 5 44 11 42 12 49 7 51; O; P gray 18 53 22 51 23 56; O; P gray 53 22 57 20 57 25; O
    """),
    "out_of_turn": ("OUT OF", "TURN", "stripes", "sand", "skin", """
        R tan 0 54 59 63; r brown 0 60 59 63; O
        D 1 35; """ + PAWN.format(a="silver", b="gray") + "D 14 0;" + PAWN.format(a="silver", b="gray") + "D 14 0;" + PAWN.format(a="silver", b="gray") + """
        D -29 -35; L white 2 8 30 9 25; L white 2 11 20 14 16; L white 2 18 12 22 9; O
        D 29 3; """ + PAWN.format(a="coral", b="red") + """
        D -29 -3; L red 4 47 16 52 22 52 40; P red 45 38 59 38 52 48; O
        R ink 34 7 34 8; R ink 38 7 38 8; R ink 5 39 5 40; R ink 9 39 9 40; R ink 19 39 19 40; R ink 23 39 23 40; R ink 33 39 33 40; R ink 37 39 37 40; N
        R ink 7 42 8 42; R ink 21 42 22 42; R ink 35 42 36 42; N
    """),
    "chaos_theory": ("CHAOS", "THEORY", "burst", "plum", "purple", """
        E silver 26 33 58 42; O; E gray 30 39 56 46; O; E silver 33 43 53 50; O; E gray 36 48 50 54; O; E silver 39 52 47 57; O; P gray 41 56 45 56 42 62; O
        L white 1 31 37 44 39 53 36; L white 1 36 46 46 47; N
        P coral 24 20 14 5 4 3 1 12 6 22 22 25; p yellow 20 18 12 8 6 7 5 12 9 18; e red 6 7 12 14; O
        P sky 28 20 38 5 48 3 51 12 46 22 30 25; p lime 32 18 40 8 46 7 47 12 43 18; e blue 40 7 46 14; O
        P gold 23 24 8 25 6 34 13 41 21 36 25 28; p orange 19 27 11 29 11 34 14 37 19 33; O
        P lilac 29 24 44 25 46 34 39 41 31 36 27 28; p pink 33 27 41 29 41 34 38 37 33 33; O
        L night 4 26 15 26 34; l plum 1 25 16 25 33; O; L ink 1 25 14 21 8; L ink 1 27 14 31 8; R ink 20 7 21 8; R ink 31 7 32 8; N
        R red 6 48 18 59 2; r white 8 50 9 51; r white 15 50 16 51; r white 11 53 13 55; r white 8 56 9 57; r white 15 56 16 57; O
        S yellow 53 26 4 1 4; O
    """),
}

UI = {
    "chip": (16, 16, """
        E red 1 1 14 14; e maroon 1 4 14 17; e red 1 0 14 13; r white 7 1 8 3; r white 7 12 8 14; r white 1 7 3 8; r white 12 7 14 8; O
        E white 4 4 11 11; e red 6 6 9 9; N
    """),
    "avatar_0": (32, 32, """
        L gray 2 15 8 15 4; O; E red 13 0 18 5; r pink 14 1 15 2; O
        P slate 2 32 5 27 26 27 29 32; O; R gray 1 13 4 20; O; R gray 27 13 30 20; O
        R silver 4 7 27 27 3; r gray 25 9 27 26; r gray 5 25 27 27; O
        E sky 7 10 14 17; e white 8 11 10 13; O; E sky 17 10 24 17; e white 18 11 20 13; O
        R night 8 20 23 24; r lime 9 21 11 23; r lime 13 21 15 23; r lime 17 21 19 23; r lime 21 21 22 23; O
    """),
    "avatar_1": (32, 32, """
        P plum 2 32 5 25 26 25 29 32; O; P white 11 25 20 25 15 31; O
        E lime 4 4 27 27; P lime 9 22 22 22 17 29 14 29; e green 20 8 31 27; e lime 4 4 25 26; O
        L lime 2 8 6 4 2; L lime 2 23 6 27 2; O; E pink 2 0 6 4; O; E pink 25 0 29 4; O
        P ink 6 12 13 15 13 20 9 20 6 16; P ink 25 12 18 15 18 20 22 20 25 16; R white 8 14 9 15; R white 21 14 22 15; E white 13 7 18 12; e ink 15 9 16 10; L ink 1 13 24 16 25 18 24; N
    """),
    "avatar_2": (32, 32, """
        R green 11 9 21 32 4; O; L green 5 5 17 5 23 11 24; O; L green 5 27 14 27 20 21 21; O
        R green 10 8 21 33 5; r lime 12 10 13 31; r forest 19 11 20 31; O
        E white 11 13 15 18; e ink 13 15 14 17; O; E white 16 13 20 18; e ink 18 15 19 17; O
        L ink 1 13 22 18 22; L brown 2 11 20 20 20; N
        R tan 9 1 22 9 3; r red 9 6 22 7; O; P tan 1 7 8 9 23 9 30 7 27 11 4 11; O
        R yellow 7 27 8 28; R yellow 23 24 24 25; N
    """),
    "avatar_3": (32, 32, """
        P blue 1 32 5 26 26 26 30 32; O
        E green 3 6 14 17; E green 17 6 28 17; P green 3 14 28 14 30 22 25 28 6 28 1 22; e lime 6 21 25 34; O
        E white 5 8 12 15; e ink 8 10 10 14; O; E white 19 8 26 15; e ink 21 10 23 14; O
        L ink 1 5 20 10 23 21 23 26 20; R forest 13 17 13 18; R forest 18 17 18 18; N
        P gold 10 7 9 0 13 3 15 0 16 0 18 3 22 0 21 7; r red 15 4 16 5; O
    """),
    "avatar_4": (32, 32, """
        P white 4 31 4 13 8 5 15 1 22 5 27 13 27 31 23 27 19 31 15 27 12 31 8 27; p silver 23 7 27 13 27 31 23 27 23 14; O
        P night 4 11 15 11 14 17 11 18 7 18 5 16; P night 16 11 27 11 26 16 24 18 20 18 17 17; r night 14 11 17 12; l gray 1 7 16 10 13; l gray 1 19 16 22 13; O
        E ink 12 20 19 26; E coral 13 23 18 26; N
        R pink 6 19 8 20; R pink 23 19 25 20; N
    """),
    "avatar_5": (32, 32, """
        P purple 1 32 5 25 26 25 30 32; O
        E skin 6 10 25 26; O
        P silver 6 19 11 21 15 19 16 19 20 21 25 19 24 27 16 32 15 32 7 27; p white 9 21 14 21 15 30 9 26; O
        E coral 13 16 18 21; O
        E white 8 13 12 18; e ink 10 15 11 17; O; E white 19 13 23 18; e ink 20 15 21 17; O
        P plum 7 11 13 2 22 0 19 4 24 11; p purple 9 11 14 3 16 4 14 11; s yellow 18 7 3 1 5; O; P plum 1 12 8 9 23 9 30 12 23 13 8 13; O
    """),
    "coin_heads": (32, 32, """
        E orange 1 1 30 30; E gold 1 1 30 29; e yellow 3 3 28 28; e gold 5 4 28 28; O
        E yellow 9 10 22 25; O tan; P yellow 9 12 8 4 13 8 15 4 16 4 18 8 23 4 22 12; r red 15 9 16 10; O tan
        R ink 12 15 13 17; R ink 18 15 19 17; L ink 1 12 20 14 22 17 22 19 20; N
    """),
    "coin_tails": (32, 32, """
        E gray 1 1 30 30; E silver 1 1 30 29; e white 3 3 28 28; e silver 5 4 28 28; O
        P orange 10 27 7 21 7 13 12 7 19 4 25 6 21 9 23 14 21 20 16 23 15 27; p tan 15 27 16 23 21 20 23 14 22 12 18 18 13 21 12 27; p white 19 4 25 6 21 9 22 12 18 10 16 6; O
    """),
}

# Drawn at double size so that nine-patch corners match the scale of the other art.
# The "tint" greys are multiplied by a colour in the game, which lets one shape serve every colour.
SKIN = {
    "panel": (32, 32, """R ink 0 0 31 31 4; R orange 1 1 30 30 3; r gold 1 1 30 27; r yellow 2 1 29 1; R ink 3 3 28 28 2; R night 4 4 27 27 1; r plum 5 4 26 4; N
        P yellow 5 2 8 5 5 8 2 5; O; P yellow 26 2 29 5 26 8 23 5; O; P gold 5 23 8 26 5 29 2 26; O; P gold 26 23 29 26 26 29 23 26; O"""),
    "plate": (24, 24, "R ink 0 0 23 23 4; R orange 1 1 22 22 3; R night 2 2 21 21 2; r plum 3 2 20 2; N"),
    "plate_lit": (24, 24, "R ink 0 0 23 23 4; R yellow 1 1 22 22 3; r gold 1 14 22 22; R ink 3 3 20 20 1; R plum 4 4 19 19; r purple 4 4 19 4; N"),
    "slot": (24, 24, "R ink 0 0 23 23 3; R void 1 1 22 22 2; r plum 3 22 20 22; r night 2 20 21 21; N"),
    "slot_lit": (24, 24, "R ink 0 0 23 23 3; R yellow 1 1 22 22 2; R orange 2 2 21 21 1; R plum 3 3 20 20; r purple 3 17 20 20; N"),
    "button": (24, 28, "R ink 0 0 23 27 4; R tint3 1 1 22 26 3; R tint2 1 1 22 22 3; r tint1 3 2 20 3; r tint1 2 3 2 12; N"),
    "button_down": (24, 28, "R ink 0 3 23 27 4; R tint3 1 4 22 26 3; R tint2 1 6 22 26 3; N"),
    "ribbon": (56, 24, """P tint3 1 6 13 6 13 21 1 21 5 13; O; P tint3 54 6 42 6 42 21 54 21 50 13; O; P ink 9 18 14 18 14 21; P ink 46 18 41 18 41 21; N
        R tint2 9 1 46 17 1; r tint1 9 2 46 2; r tint3 9 16 46 17; O"""),
    "bubble": (24, 24, "R ink 0 0 23 23 6; R white 1 1 22 22 5; r cream 1 20 22 22; N"),
    "bubble_tail": (12, 10, "P white 2 0 9 0 3 8; O; r white 2 0 9 1; N"),
    "awning": (32, 28, """R red 0 0 15 20; E red 0 13 15 26; r coral 0 0 15 2; r maroon 0 17 15 27; O; R cream 16 0 31 20; E cream 16 13 31 26; r white 16 0 31 2; r sand 16 17 31 27; O"""),
    "icon_fold": (16, 16, "P silver 2 6 8 3 12 11 6 14; r white 2 3 8 9; O; L red 2 8 2 13 7; L red 2 13 2 8 7; O"),
    "icon_check": (16, 16, "L white 3 3 8 6 11 12 4; O"),
    "icon_call": (16, 16, "E red 1 1 14 14; r white 7 1 8 3; r white 7 12 8 14; r white 1 7 3 8; r white 12 7 14 8; O; E white 4 4 11 11; e red 6 6 9 9; N"),
    "icon_raise": (16, 16, "P yellow 8 1 14 8 1 8; R yellow 5 8 10 14; r orange 9 8 10 14; r gold 5 12 10 14; O"),
    "icon_trade": (16, 16, "L sky 2 2 5 10 5; P sky 10 1 14 5 10 9; O; L gold 2 5 11 13 11; P gold 5 7 1 11 5 15; O"),
    "icon_pass": (16, 16, "L white 3 3 3 7 7 3 12; O; L white 3 9 3 13 7 9 12; O"),
    "icon_bag": (16, 16, "E tan 1 5 14 14; r sand 3 7 5 10; R tan 5 2 10 6; O; L brown 2 4 5 11 5; E gold 6 8 9 11; O"),
    "icon_pause": (16, 16, "R white 3 2 6 13; R white 9 2 12 13; O"),
    "icon_play": (16, 16, "P white 3 2 13 8 3 13; O"),
    "icon_person": (16, 16, "E white 5 1 10 6; O; R white 2 8 13 14 3; r silver 2 12 13 14; O"),
    "icon_door": (16, 16, "R tan 3 1 12 14; r brown 5 3 10 6; r brown 5 9 10 12; O; E yellow 10 7 11 8; N"),
    "icon_crown": (16, 16, "P yellow 1 4 4 7 8 2 11 7 14 4 13 12 2 12; r gold 1 9 14 12; O; E red 7 8 8 9; N"),
    "icon_back": (16, 16, "P white 1 8 7 2 7 13; R white 7 6 14 9; O"),
    "icon_world": (16, 16, "E sky 1 1 14 14; e green 2 3 7 8; e green 8 7 13 13; e lime 3 3 5 5; O"),
    "icon_star": (16, 16, "S yellow 8 8 7 3 5; r gold 1 9 14 15; O"),
    "icon_clock": (16, 16, "E white 1 1 14 14; O; L ink 1 8 4 8 8 11 9; N"),
    "icon_sound": (16, 16, "P white 1 6 4 6 9 2 9 13 4 10 1 10; O; A white 2 6 4 13 11 300 60; O; r silver 1 9 8 13; N"),
    "icon_music": (16, 16, "R white 5 2 13 5; R white 5 2 6 12; R white 12 2 13 10; E white 2 10 6 14; E white 9 8 13 12; O"),
    "arrow": (16, 12, "P yellow 1 1 14 1 8 9; r gold 7 1 14 9; O"),
}

ICON = """
    R orange 6 6 57 57 11; r gold 6 6 57 48; r yellow 6 6 57 8; O
    R plum 9 9 54 54 8; s purple 32 34 60 13 12; N
    P white 11 19 28 12 36 34 19 41; O; P white 52 19 35 12 27 34 44 41; O; P white 23 11 40 11 40 34 23 34; O
    G ink 26 13 spades; E red 14 19 17 22; E red 17 18 20 21; P red 14 21 20 20 19 25; E red 43 18 46 21; E red 46 19 49 22; P red 43 20 49 21 44 25; N
    E red 14 24 49 54
    r cream 29 24 34 30; r cream 14 38 20 43; r cream 43 38 49 43; p cream 18 31 22 27 26 31 22 35; p cream 45 31 41 27 37 31 41 35; O
    E white 20 30 43 52; O; E ink 26 34 28 38; E ink 35 34 37 38; r white 27 35 27 35; r white 36 35 36 35
    E pink 22 39 25 40; E pink 38 39 41 40; N; L ink 2 28 40 30 42 34 42 36 40; N
    R blue 9 46 54 54 8; R blue 9 46 54 49; r sky 9 46 54 47; r navy 9 53 54 54; O
"""

DIE_PIPS = {1: [(1, 1)], 2: [(0, 0), (2, 2)], 3: [(0, 0), (1, 1), (2, 2)], 4: [(0, 0), (2, 0), (0, 2), (2, 2)],
            5: [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2)], 6: [(0, 0), (2, 0), (0, 1), (2, 1), (0, 2), (2, 2)]}


def stroke(points, width):
    out = set()
    lo = -((width - 1) // 2)
    brush = [(dx, dy) for dx in range(lo, lo + width) for dy in range(lo, lo + width)
             if width < 3 or math.hypot(dx - lo - (width - 1) / 2, dy - lo - (width - 1) / 2) <= width / 2]
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        steps = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(int(steps) + 1):
            x, y = round(x0 + (x1 - x0) * i / steps), round(y0 + (y1 - y0) * i / steps)
            out.update((x + dx, y + dy) for dx, dy in brush)
    return out


def render(script, image=None):
    image = {} if image is None else image
    layer, ox, oy = {}, 0, 0
    for command in script.replace(";", "\n").split("\n"):
        parts = command.split()
        if not parts:
            continue
        op, args = parts[0], parts[1:]
        if op == "D":
            ox, oy = ox + int(args[0]), oy + int(args[1])
            continue
        if op == "M":
            layer.update({(int(args[0]) - x, y): c for (x, y), c in list(layer.items())})
            continue
        if op in "ON":
            if op == "O":
                for x, y in layer:
                    for spot in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                        if spot not in layer:
                            image[spot] = args[0] if args else "ink"
            image.update(layer)
            layer = {}
            continue
        color, kind, spots = args[0], op.upper(), set()
        n = [int(a) for a in args[1:] if a.lstrip("-").isdigit()]
        if kind == "R":
            x0, y0, x1, y1 = n[:4]
            r = n[4] if len(n) > 4 else 0
            for y in range(y0, y1 + 1):
                for x in range(x0, x1 + 1):
                    dx, dy = max(x0 + r - x, x - x1 + r, 0), max(y0 + r - y, y - y1 + r, 0)
                    if not (dx and dy) or math.hypot(dx, dy) <= r + 0.3:
                        spots.add((x, y))
        elif kind == "E":
            x0, y0, x1, y1 = n
            rx, ry = (x1 - x0 + 1) / 2, (y1 - y0 + 1) / 2
            spots = {(x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)
                     if ((x + 0.5 - x0 - rx) / rx) ** 2 + ((y + 0.5 - y0 - ry) / ry) ** 2 <= 1}
        elif kind in "PS":
            if kind == "S":
                cx, cy, r1, r2, count = n
                pts = [(cx + (r2 if i % 2 else r1) * math.sin(math.pi * i / count),
                        cy - (r2 if i % 2 else r1) * math.cos(math.pi * i / count)) for i in range(count * 2)]
            else:
                pts = list(zip(n[::2], n[1::2]))
            edges = list(zip(pts, pts[1:] + pts[:1]))
            for y in range(int(min(p[1] for p in pts)), int(max(p[1] for p in pts)) + 1):
                cuts = sorted(a[0] + (y - a[1]) * (b[0] - a[0]) / (b[1] - a[1]) for a, b in edges if (a[1] <= y) != (b[1] <= y))
                for left, right in zip(cuts[::2], cuts[1::2]):
                    spots.update((x, y) for x in range(math.ceil(left), math.floor(right) + 1))
            spots |= stroke(pts + pts[:1], 1)
        elif kind == "L":
            spots = stroke(list(zip(n[1::2], n[2::2])), n[0])
        elif kind == "A":
            w, x0, y0, x1, y1, a, b = n
            spots = stroke([((x0 + x1) / 2 + (x1 - x0) / 2 * math.cos(math.radians(t)),
                             (y0 + y1) / 2 + (y1 - y0) / 2 * math.sin(math.radians(t))) for t in range(a, b + 1, 5)], w)
        elif kind == "T":
            x, y, scale = int(args[1]), int(args[2]), int(args[3])
            for ch in " ".join(args[4:]):
                columns = [c for c in bytes.fromhex(FONT.get(ch, "0000")) if c or ch == " "]
                for col, bits in enumerate(columns):
                    spots.update((x + col * scale + i, y + row * scale + j) for row in range(7) if bits >> row & 1
                                 for i in range(scale) for j in range(scale))
                x += (len(columns) + 1) * scale
        elif kind == "G":
            spots = {(n[0] + col, n[1] + row) for row, line in enumerate(GLYPHS[args[3]].split())
                     for col, ch in enumerate(line) if ch == "#"}
        spots = {(x + ox, y + oy) for x, y in spots}
        layer.update({s: color for s in spots if op == kind or s in layer})
    return image


def save(name, width, height, image):
    rows = b""
    for y in range(height):
        rows += b"\0" + b"".join(bytes.fromhex(PALETTE[image[x, y]]) + b"\xff" if (x, y) in image else b"\0\0\0\0"
                                 for x in range(width))
    data = b"\x89PNG\r\n\x1a\n"
    for tag, body in ((b"IHDR", struct.pack(">2I5B", width, height, 8, 6, 0, 0, 0)), (b"IDAT", zlib.compress(rows, 9)), (b"IEND", b"")):
        data += struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))
    path = OUT / f"{name}.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def build():
    images = {f"items/{name}": (48, 48, render(script)) for name, script in ITEMS.items()}
    images.update({f"ui/{name}": (w, h, render(script)) for name, (w, h, script) in UI.items()})

    for name, (w, h, script) in SKIN.items():
        small = render(script)
        big = {(x * 2 + i, y * 2 + j): c for (x, y), c in small.items() for i in range(2) for j in range(2) if 0 <= x < w and 0 <= y < h}
        images[f"skin/{name}"] = (w * 2, h * 2, big)

    for suit, (main, dark, light) in SUITS.items():
        glyph = render(f"G {main if main != 'ink' else 'silver'} 1 1 {suit}; O")
        images[f"skin/suit_{suit}"] = (26, 26, {(x * 2 + i, y * 2 + j): c for (x, y), c in glyph.items() for i in range(2) for j in range(2)})
        for rank in RANKS:
            card = render("R white 1 1 70 98 4; r cream 1 96 70 98; r cream 69 1 70 98; O")
            corner = render(f"G {main} {3 if rank == 'ten' else 4} 5 {rank}; G {main} {5 if rank == 'ten' else 4} 16 {suit}_small; N")
            body = {}
            if rank in FACES:
                court = COURT[suit]
                half = render(FACES[rank].format(**court) + COURT_EXTRAS[suit])
                half = {(x + 16, y + 12): c for (x, y), c in half.items() if 0 <= x < 40 and 0 <= y < 38}
                body = render(f"R cream 16 12 55 87; O {main}; G {main} 17 14 {suit}_small; N")
                body.update({(71 - x, 99 - y): c for (x, y), c in body.items() if y < 50})
                body.update(half)
                body.update({(71 - x, 99 - y): c for (x, y), c in half.items()})
                render("R gold 16 49 55 50; N; S gold 36 50 5 2 4; O", body)
            elif rank == "ace":
                shape = ACES[suit].format(m=main)
                body = render(f"S gold 36 50 31 24 16; O tan; S yellow 36 50 26 21 16; N; {shape}; O white; {shape}; O ink")
                inner = {s for s, c in body.items() if c == main}
                for x, y in inner:
                    if not {(x + 2, y + 2), (x + 3, y), (x, y + 3)} <= inner:
                        body[x, y] = dark
                    if not {(x - 3, y), (x, y - 3)} <= inner and {(x - 1, y), (x, y - 1), (x + 3, y), (x, y + 3)} <= inner:
                        body[x, y] = light
                render("S gold 36 50 8 3 5; O; E white 35 49 37 51; N; S gold 36 13 4 2 4; O; S gold 36 87 4 2 4; O", body)
            else:
                for column, cy in PIP_LAYOUT[rank]:
                    pip = render(f"G {main} 0 0 {suit}; N")
                    tall = max(y for _, y in pip)
                    shaded = {(x, y): dark if (x, y + 1) not in pip or (x + 1, y) not in pip else c for (x, y), c in pip.items()}
                    shaded.update({s: light for s in [(3, 3), (4, 3), (3, 4)] if s in pip})
                    for (x, y), c in shaded.items():
                        px, py = (x, y) if cy <= 50 else (10 - x, tall - y)
                        body[17 + column * 14 + px, cy - 5 + py] = c
            card.update(body)
            card.update(corner)
            card.update({(71 - x, 99 - y): c for (x, y), c in corner.items()})
            images[f"cards/{rank}_{suit}"] = (72, 100, card)

    for name, (top, bottom, pattern, one, two, script) in TRICKS.items():
        art = {}
        for y in range(62):
            for x in range(60):
                turn = int((math.atan2(y - 30.5, x - 29.5) / math.pi + 1) * 8 + 0.5)
                art[x, y] = [one, two][{"burst": turn % 2 == 1, "stripes": (x + y) // 7 % 2 == 1,
                                        "dots": (x % 10 - 4.5) ** 2 + ((y + x // 10 % 2 * 5) % 10 - 4.5) ** 2 < 7}[pattern]]
        render(script, art)
        card = render("""R plum 1 1 70 98 4; r purple 3 2 68 3; r purple 2 3 3 96; r night 68 4 70 96; r night 4 97 68 98; O
            R gold 5 5 66 68; O; R night 4 73 67 94 2; r plum 5 73 66 73; O gold
            R gold 3 70 4 71; R gold 67 70 68 71; N""")
        card.update({(x + 6, y + 6): c for (x, y), c in art.items() if 0 <= x < 60 and 0 <= y < 62})
        for line, y in ((top, 76 if bottom else 80), (bottom, 85)):
            text = render(f"T yellow 0 {y} 1 {line}; N")
            shift = 36 - (max((x for x, _ in text), default=0) + 1) // 2
            card.update({(x + shift, y): c for (x, y), c in text.items()})
        images[f"tricks/{name}"] = (72, 100, card)

    back = render("R white 1 1 70 98 4; r silver 69 3 70 97; r silver 3 97 69 98; O; R plum 5 5 66 94 2; O")
    for y in range(6, 94):
        for x in range(6, 66):
            a, b = (x + y - 85) % 12, (x - y + 14) % 12
            back[x, y] = "lilac" if a == 0 or b == 0 else "gold" if (a, b) == (6, 6) else "purple" if a in (1, 11) or b in (1, 11) else "plum"
    images["ui/back"] = (72, 100, render("""
        E gold 15 29 56 70; e orange 17 31 56 70; e gold 17 31 54 68; O; E night 19 33 52 66; O
        P red 24 52 21 38 27 35 35 42 30 52; O; P sky 47 52 50 38 44 35 36 42 41 52; O; E yellow 19 35 24 40; O; E yellow 47 35 52 40; O
        E white 26 42 45 63; O; R ink 30 49 32 52; R ink 39 49 41 52; E red 34 52 37 55; L ink 1 30 56 33 59 38 59 41 56; N
        S yellow 36 17 7 3 5; O; S yellow 36 82 7 3 5; O""", back))

    rng = random.Random(7)
    felt = {(x, y): "felt" for x in range(64) for y in range(64)}
    for _ in range(420):
        x, y = rng.randrange(64), rng.randrange(64)
        felt[x, y] = felt[(x + 1) % 64, (y + 1) % 64] = "forest"
    images["ui/felt"] = (64, 64, felt)

    wood = {}
    for y in range(64):
        plank, row = y // 16, y % 16
        seam = [11, 43, 27, 59][plank]
        for x in range(64):
            grain = math.sin(x / 5 + plank * 9 + math.sin(row / 2 + plank) * 2) + math.sin((row + plank * 5) * 1.9)
            wood[x, y] = "umber" if row == 15 or x == seam else "tan" if row == 0 and rng.random() < 0.5 else "oak" if grain > 0.4 else "umber" if grain < -1.6 else "brown"
    images["ui/wood"] = (64, 64, wood)

    wall = {(x, y): "plum" if x // 16 % 2 else "night" for x in range(64) for y in range(64)}
    for i in range(4):
        for j in range(2):
            render(f"D {i * 16} {j * 32 + i % 2 * 16}; G {'purple' if i % 2 else 'plum'} 3 3 {['spades', 'hearts', 'clubs', 'diamonds'][(i + j) % 4]}; N", wall)
    images["ui/wall"] = (64, 64, wall)

    logo = {}
    x = 4
    for i, letter in enumerate("POKETBOY"):
        y = 13 + [3, -3, 2, -2, 3, -3, 2, -2][i]
        face, shade, shine = [("red", "maroon", "coral"), ("gold", "orange", "yellow"), ("blue", "navy", "sky"), ("green", "forest", "lime")][i % 4]
        if letter == "O":
            render(f"""D {x} {y}; E {shade} 0 5 29 37; E {face} 0 2 29 33; O; r white 12 2 17 8; r white 12 27 17 33; r white 0 15 5 20; r white 24 15 29 20
                E white 12 2 17 7; E white 12 28 17 33; E white 1 15 5 20; E white 24 15 28 20; O
                E cream 6 9 23 27; O; E ink 10 14 12 20; E ink 17 14 19 20; L ink 1 10 22 13 24 16 24 19 22; N""", logo)
            x += 33
            continue
        glyph = render(f"T {face} 0 0 5 {letter}; N")
        logo_layer = {(px + x, py + y + d): shade for px, py in glyph for d in range(5)}
        for px, py in glyph:
            edge = (px, py - 1) not in glyph or (px, py - 2) not in glyph
            logo_layer[px + x, py + y] = shine if edge else face
        for px, py in list(logo_layer):
            for dx in (-2, -1, 0, 1, 2):
                for dy in (-2, -1, 0, 1, 2):
                    if (px + dx, py + dy) not in logo_layer and abs(dx) + abs(dy) < 4:
                        logo[px + dx, py + dy] = "ink"
        logo.update(logo_layer)
        x += 28
    images["ui/logo"] = (240, 64, logo)

    icon = render(ICON)
    for x in range(12, 52, 5):
        for i in range(3):
            icon[x + i, 50] = "yellow"
    images["ui/icon"] = (64, 64, icon)

    for face, spots in DIE_PIPS.items():
        size = 3 if face == 1 else 2
        dots = "".join(f"E {'red' if face == 1 else 'night'} {15 + (c - 1) * 8 - size + 1} {14 + (r - 1) * 8 - size + 1} {15 + (c - 1) * 8 + size} {14 + (r - 1) * 8 + size};" for c, r in spots)
        images[f"ui/die_{face}"] = (32, 32, render(f"R silver 1 1 30 30 4; R white 1 1 30 27 4; O; {dots} N"))
    return images


if __name__ == "__main__":
    textures = build()
    for texture, (tw, th, pixels) in textures.items():
        save(texture, tw, th, pixels)

    # Desktop icons are containers of PNGs at several sizes, enlarged here without smoothing.
    _, _, icon = textures["ui/icon"]
    pngs = {}
    for size in (16, 32, 48, 64, 128, 256, 512):
        save("icon/poketboy", size, size, {(x, y): icon[at] for x in range(size) for y in range(size) if (at := (x * 64 // size, y * 64 // size)) in icon})
        pngs[size] = (OUT / "icon/poketboy.png").read_bytes()
    # macOS cuts app icons into its own rounded shape, so that one has no frame and fills its corners.
    chunks = b""
    for tag, size in ((b"ic11", 32), (b"ic12", 64), (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024)):
        save("icon/bleed", size, size, {(x, y): "blue" if y * 46 // size > 40 and icon[9 + x * 46 // size, 9 + y * 46 // size] in ("orange", "gold", "ink")
                                        else "plum" if icon[9 + x * 46 // size, 9 + y * 46 // size] in ("orange", "gold")
                                        else icon[9 + x * 46 // size, 9 + y * 46 // size] for x in range(size) for y in range(size)})
        data = (OUT / "icon/bleed.png").read_bytes()
        chunks += tag + struct.pack(">I", len(data) + 8) + data
    (OUT / "icon/bleed.png").unlink()
    (OUT / "icon/poketboy.icns").write_bytes(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)
    sizes = (16, 32, 48, 64, 128, 256)
    directory, body = struct.pack("<3H", 0, 1, len(sizes)), b""
    for size in sizes:
        directory += struct.pack("<4B2H2I", size % 256, size % 256, 0, 0, 1, 32, len(pngs[size]), 6 + 16 * len(sizes) + len(body))
        body += pngs[size]
    (OUT / "icon/poketboy.ico").write_bytes(directory + body)
    print(f"wrote {len(textures)} textures to {OUT}")
