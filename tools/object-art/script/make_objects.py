"""地図の置物の絵（透過PNG）を、ドットの文字絵と色から作ります。

使い方: python tools/object-art/script/make_objects.py
"""

# {
#   責務: [make_objects: 16ドット単位の文字絵を4倍に拡大し、assets/appearance/objects の透過PNGを作ります]
#   フィールド: [
#     SCALE: 拡大率（int）
#     PALETTE: 1文字と色の対応。「.」は透明（dict）
#     ART: 置物IDと文字絵の行の対応（dict）
#   ]
# }
from __future__ import annotations

from pathlib import Path
import struct
import zlib

ROOT = Path(__file__).resolve().parents[3]
OUTPUT = ROOT / "assets" / "appearance" / "objects"
SCALE = 4

# 目印（data/markers/markers.json）の色に、明るい木・瓦の影・明るい葉を足したものです。
PALETTE = {
    "k": "#1b1b22",
    "w": "#f4eeee",
    "g": "#a8a8b0",
    "d": "#6b6b76",
    "b": "#7a4a25",
    "l": "#b57a3e",
    "t": "#d9a066",
    "y": "#f2c14e",
    "o": "#ee8a2a",
    "r": "#c8453c",
    "e": "#8e2f2b",
    "n": "#2f6b3a",
    "v": "#4f9a4a",
    "h": "#8fd06a",
    "c": "#5fb4e0",
}

# 光は左上からです。輪郭は暗い色（k）で囲みます。
# fmt: off
ART = {
    "wood_crate": [
        "................",
        "................",
        ".kkkkkkkkkkkkkk.",
        ".kttttttttttttk.",
        ".ktkkkkkkkkkktk.",
        ".ktkttllllllkbk.",
        ".ktktbllllbbkbk.",
        ".ktkllbllbblkbk.",
        ".ktklllbbbllkbk.",
        ".ktklllbbbllkbk.",
        ".ktkllbbllblkbk.",
        ".ktklbbllllbkbk.",
        ".ktkkkkkkkkkkbk.",
        ".kbbbbbbbbbbbbk.",
        ".kkkkkkkkkkkkkk.",
        "................",
    ],
    "fruit_basket": [
        "................",
        "......kkkk......",
        "....kkbbbbkk....",
        "...kbk....kbk...",
        "...kb......bk...",
        "..kbk..kk..kbk..",
        "..kbkkkvvkkkbk..",
        ".kkrrkkrrkookk..",
        ".krwrrkrwrowook.",
        ".krrrrkrrrooook.",
        "kkkkkkkkkkkkkkkk",
        "kttttttttttttttk",
        ".klblblblblblbk.",
        ".kblblblblblbbk.",
        "..kbbbbbbbbbbk..",
        "...kkkkkkkkkk...",
    ],
    "water_bucket": [
        "................",
        "................",
        ".....kkkkkk.....",
        "....k......k....",
        "...kkkkkkkkkk...",
        ".kktttttttttbkk.",
        ".ktcccwwccccctk.",
        ".ktcwcccccwwcbk.",
        ".kkkccccccccckk.",
        ".ktlkkkkkkkklbk.",
        ".kddgddddddddgk.",
        "..ktlblllblllk..",
        "..ktlblllblbbk..",
        "..kddgdddddddk..",
        "...kkkkkkkkkk...",
        "................",
    ],
    "well": [
        "................",
        "................",
        "................",
        ".......kk.......",
        ".....kkrrkk.....",
        "...kkrrrrrekk...",
        "..krrrrrrrrrek..",
        ".krrrrerrrerrek.",
        "krrerrrrrrrrreek",
        "kkkkkkkkkkkkkkkk",
        ".kbbbbbbbbbbbbk.",
        "..kktkkkkkktkk..",
        "..ktbk.kk.ktbk..",
        "..ktbk.db.ktbk..",
        "..ktbk.kk.ktbk..",
        "..ktbk.k..ktbk..",
        "..ktbk.k..ktbk..",
        "..ktbkkkkkktbk..",
        "..ktbkttttktbk..",
        "..ktbkttbbktbk..",
        "..ktbkbbbbktbk..",
        ".kkkkkkkkkkkkkk.",
        "kwwggggggggggggk",
        "kwkkkkkkkkkkkkdk",
        "kgkccccccccccckk",
        "kggkkkkkkkkkkkdk",
        "kwggdggggdgggddk",
        "kgggkggggkgggkdk",
        "kddddddddddddddk",
        "kgdggggdggggdgdk",
        ".kdddkddddkdddk.",
        "..kkkkkkkkkkkk..",
    ],
    "work_shed": [
        "................................................",
        ".............kkkkkkkkkkkkkkkkkkkkkk.............",
        "............kooooooooooooooooooooook............",
        "...........korerrrrrrerrrrrrerrrrrrek...........",
        "..........koeeeeeeeeeeeeeeeeeeeeeeeeek..........",
        ".........koeooooooeooooorerrrrrrerrrrek.........",
        "........korerrrrrrerrkkkkkkrrrrrerrrrrek........",
        ".......korrerrrrrrerrkobookrrrrrerrrrrrek.......",
        "......koeeeeeeeeeeeeekobookeeeeeeeeeeeeeek......",
        ".....kooeooooooeoooookobookrrerrrrrrerrrrek.....",
        "....korrerrrrrrerrrrrkobookrrerrrrrrerrrrrek....",
        "...korrrerrrrrrerrrrrkkkkkkrrerrrrrrerrrrrrek...",
        "..koeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeek..",
        ".koooeooooooeooooooeoooorrerrrrrrerrrrrrerrrrek.",
        ".korrerrrrrrerrrrrrerrrrrrerrrrrrerrrrrrerrrrek.",
        "kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk",
        ".bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.",
        ".kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk.",
        "...kbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbk...",
        "...ktllbtlllbtlllbkkkkkkkkkkkkllbtlllbtlllbbk...",
        "...ktllkkkkkkkkllbkbbbkbbkbbbkllbkkkkkkkklbbk...",
        "...ktllkwwckcckllbkbbbkbbkbbbkllbkwwckccklbbk...",
        "...ktllkwcckcckllbkddddddddddkllbkwcckccklbbk...",
        "...ktllkkkkkkkkllbkbbbkbbkbbbkllbkkkkkkkklbbk...",
        "...ktllkccckcckllbkbbbkbbkoobkllbkccckccklbbk...",
        "...ktllkccckcckllbkbbbkbbkoobkllbkccckccklbbk...",
        "...ktllkkkkkkkkllbkbbbkbbkbbbkllbkkkkkkkklbbk...",
        "...ktllttttttttllbkddddddddddkllbttttttttlbbk...",
        "...ktllbbbbbbbbllbkbbbkbbkbbbkllbbbbbbbbblbbk...",
        "...ktllbtlllbtlllbkbbbkbbkbbbkllbtlllbtlllbbk...",
        "..ddddkdddddkdddddkdddddkdddddkdddddkdddddkddd..",
        "..kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk..",
    ],
    "flowers_white": [
        "................",
        "................",
        ".........kk.....",
        "....kk..kwwk....",
        "...kwwk.kwywk...",
        "..kwwywkkwwwk...",
        "..kwwwwk.kwkk...",
        "...kwwk..knk....",
        "....kk.kkknk.kk.",
        "....nkkwwknkkwwk",
        "...vnkwywwkkwywk",
        "..vhnkwwwk.kwwgk",
        "...vvnkkk..nkkk.",
        "....vvnv..nvnv..",
        "..nnnvnnnnnvnnn.",
        "................",
    ],
    "flowers_yellow": [
        "................",
        "................",
        "....kk..........",
        "...kyyk....kk...",
        "..kyyoyk..kyyk..",
        "..kyyyyk.kyyoyk.",
        "...kyyk..kyyyyk.",
        "....kk....kyyk..",
        ".....nk.kk.kk...",
        "..kk.nkkyyknk...",
        ".kyykvnyyoyn....",
        "kyyoyknkyykn....",
        ".kyyk.vnkknv....",
        "..kk.vhvn.vhv...",
        "..nnnnvnnnnvnnn.",
        "................",
    ],
    "wind_vane": [
        "................",
        "................",
        ".......kk.......",
        "......kyyk......",
        ".......kk.......",
        "..kk...kk...kkk.",
        ".korkkkyykkkkyk.",
        "korrrrryyyyyyyyk",
        ".korkkkyykkkkyk.",
        "..kk...kk...kkk.",
        ".......kgk......",
        ".......kgk......",
        "....kkkkgkkkk...",
        "...kwgggwggggk..",
        "....kkkkgkkkk...",
        ".......kgk......",
        ".......kgk......",
        ".......kwk......",
        ".......kgk......",
        ".......kgk......",
        ".......kgk......",
        ".......kgk......",
        ".......kgk......",
        ".......kgk......",
        ".......kgk......",
        "......kkgkk.....",
        "......kwggk.....",
        ".....kkkkkkk....",
        "....kwwggggdk...",
        "....kwggggddk...",
        "...kkkkkkkkkkk..",
        "................",
    ],
    "grass_tuft": [
        "................",
        "................",
        "................",
        "................",
        "................",
        ".......k........",
        "..k...khk....k..",
        ".khk..khk...khk.",
        ".khnk.khnk..hnk.",
        "..hnk.khnkkhnk..",
        "..khnkkhnkkhnk..",
        ".k.khnkhnkhnk.k.",
        "khkkhnnhnnhnkkhk",
        ".khnhnvhnvhnnhk.",
        "..knnnnnnnnnnk..",
        "...kkkkkkkkkk...",
    ],
    "lone_shoe": [
        "................",
        "................",
        "................",
        "................",
        "................",
        ".....kkkk.......",
        ".....kttk.......",
        ".....kttk.......",
        ".....kttkkkkk...",
        ".....kttttttkk..",
        ".....kttttttttk.",
        ".....kkkkkkkkkk.",
        ".....kbbbbbbbbk.",
        ".....kkkkkkkkkk.",
        "................",
        "................",
    ],
    "broken_sign": [
        "................",
        "..kkkkkkkkkkk...",
        "..ktttttttttk...",
        "..ktddddddttk...",
        "..kttttddttk....",
        "..ktddddddtk....",
        "..kttttttt.k....",
        "..kkkkkkkkkk....",
        "......kbbk......",
        "......kbbk......",
        "......kbbk......",
        "......kbbk......",
        "......kbbk......",
        "....kkkkkkkk....",
        "................",
        "................",
    ],
    "rusty_kettle": [
        "................",
        "................",
        "......kkkk......",
        ".....kgggggk....",
        "....kkkkkkkkk...",
        "...kgggggggggk..",
        "..kgeegggggggk..",
        "..kgggeeggggegk.",
        "..kgggggggeeggk.",
        "..kgeggggggggk..",
        "...kggggggggk...",
        "....kkkkkkkk....",
        "...kk......kk...",
        "................",
        "................",
        "................",
    ],
    "old_box": [
        "................",
        "................",
        "................",
        "...kkkkkkkkkkk..",
        "..kttttttttttk..",
        "..kyyyyyyyyyyk..",
        "..kttttttttttk..",
        "..kllllllllllk..",
        "..kllllllllllk..",
        "..kbbbbbbbbbbk..",
        "..kkkkkkkkkkkk..",
        "................",
        "................",
        "................",
        "................",
        "................",
    ],
    "lost_bag": [
        "................",
        "......kkkk......",
        ".....kyyyyk.....",
        "....kkkkkkkk....",
        "...krrrrrrrrk...",
        "..krrrrrrrrrrk..",
        "..krrerrrrrrrk..",
        "..krrrrrrrerrk..",
        "..krrrrrrrrrrk..",
        "..krrrrrrrrrrk..",
        "...kerrrrrrrk...",
        "....kkkkkkkk....",
        "................",
        "................",
        "................",
        "................",
    ],
    "rope_coil": [
        "................",
        "................",
        "................",
        "................",
        "....kkkkkkkk....",
        "..kkttttttttkk..",
        ".ktt........ttk.",
        ".kt..kkkkkk..tk.",
        ".kt.kttttttk.tk.",
        ".kt.kt....tk.tk.",
        ".kt.kt....tk.tk.",
        ".kt.kttttttk.tk.",
        ".ktt.kkkkkk..tk.",
        "..kttttttttttk..",
        "....kkkkkkkk....",
        "................",
    ],
}
# fmt: on


# {
#   責務: [_chunk: PNGの1チャンクを作ります]
#   処理: [1: 長さ、種類、中身、CRCの順に並べます]
#   引数: [
#     kind: チャンクの種類（bytes）
#     data: 中身（bytes）
#   ]
#   戻り値: [result: チャンクのバイト列（bytes）]
# }
def _chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


# {
#   責務: [_stored_zlib: 無圧縮のzlibストリームを作ります。zlibの実装が違っても同じバイトになります]
#   処理: [1: ヘッダーを書き、65535バイトごとの無圧縮ブロックを並べ、最後にAdler-32を書きます]
#   引数: [data: 元のバイト列（bytes）]
#   戻り値: [result: zlib形式のバイト列（bytes）]
# }
def _stored_zlib(data: bytes) -> bytes:
    parts = [b"\x78\x01"]
    for start in range(0, len(data), 0xFFFF):
        block = data[start : start + 0xFFFF]
        final = 1 if start + 0xFFFF >= len(data) else 0
        parts.append(struct.pack("<BHH", final, len(block), len(block) ^ 0xFFFF) + block)
    parts.append(struct.pack(">I", zlib.adler32(data)))
    return b"".join(parts)


# {
#   責務: [render: 文字絵を拡大した、色番号（パレット）形式の透過PNGを作ります]
#   処理: [
#     1: 行の長さがそろい、使う文字が「.」かPALETTEにあることを確かめます
#     2: 色番号0を透明にし、各ドットをSCALE倍にした行データを作ります
#     3: IHDR・PLTE・tRNS・IDAT・IENDを並べます。日時などは書きません
#   ]
#   引数: [rows: 文字絵の行（list[str]）]
#   戻り値: [result: PNGのバイト列（bytes）]
# }
def render(rows: list[str]) -> bytes:
    keys = list(PALETTE)
    if any(len(row) != len(rows[0]) for row in rows):
        raise ValueError("行の長さがそろっていません")
    lines = []
    for row in rows:
        indexes = bytes(0 if char == "." else keys.index(char) + 1 for char in row for _ in range(SCALE))
        lines.extend([b"\x00" + indexes] * SCALE)
    header = struct.pack(">IIBBBBB", len(rows[0]) * SCALE, len(rows) * SCALE, 8, 3, 0, 0, 0)
    colors = b"\x00\x00\x00" + b"".join(bytes.fromhex(PALETTE[key][1:]) for key in keys)
    return (
        b"\x89PNG\r\n\x1a\n"
        + _chunk(b"IHDR", header)
        + _chunk(b"PLTE", colors)
        + _chunk(b"tRNS", b"\x00")
        + _chunk(b"IDAT", _stored_zlib(b"".join(lines)))
        + _chunk(b"IEND", b"")
    )


# {
#   責務: [main: 全部の置物のPNGを書き出します]
#   処理: [1: 出力先を作り、ARTの絵を「ID.png」で保存します]
#   引数: []
#   戻り値: [result: なし（None）]
# }
def main() -> None:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for name, rows in ART.items():
        (OUTPUT / f"{name}.png").write_bytes(render(rows))


if __name__ == "__main__":
    main()
