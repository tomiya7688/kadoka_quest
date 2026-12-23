# {
#   責務: [test_kadoka_maru_views: かどかくん・まるちゃんの横向きと後ろ姿の画像が、目・頬・口の描き分けの条件を満たすことを検証する]
#   フィールド: [
#     SPECIES_IDS: 検証対象のモンスターID（tuple[str, ...]）
#     FRONT_CHEEK_BOXES: 正面の頬の判定範囲。x1・y1・x2・y2の包含範囲（dict[str, tuple[tuple[int, int, int, int], ...]]）
#     EYE_BAND: 目の高さのy範囲（range）
#     FOLD_MIN_DIFF: 後ろ姿と白塗り正面の差の最小画素数（int）
#   ]
# }
from __future__ import annotations

import json
from pathlib import Path
import unittest

import pygame


PROJECT_ROOT = Path(__file__).resolve().parents[1]
SPECIES_IDS = ("kadoka", "maru")
# 正面の頬は、体の縁の影と区別できる範囲だけに絞ります。影は灰色のため、範囲外に置いて誤判定を防ぎます。
FRONT_CHEEK_BOXES = {
    "kadoka": ((23, 33, 26, 34), (42, 33, 46, 34)),
    "maru": ((15, 32, 16, 34), (40, 32, 42, 34)),
}
EYE_BAND = range(26, 32)
# 後ろ姿と白塗り正面の差は実測で92〜99画素ある。誤差で同一扱いにならないよう、低めの下限を置きます。
FOLD_MIN_DIFF = 20


# {
#   責務: [load_surface: 画像ファイルを読み、pygameのSurfaceとして返す]
#   処理: [1: 画像ファイルを読み込む]
#   引数: [path: 画像ファイルのパス（Path）]
#   戻り値: [surface: 読み込んだ画像（pygame.Surface）]
# }
def load_surface(path: Path) -> pygame.Surface:
    return pygame.image.load(str(path))


# {
#   責務: [is_dark: 画素が不透明な黒（RGB合計180未満）かを判定する]
#   処理: [1: 透明度が128以上か確かめる 2: RGB合計が180未満か確かめる]
#   引数: [color: 画素の色（pygame.Color）]
#   戻り値: [result: 黒い不透明画素ならTrue（bool）]
# }
def is_dark(color: pygame.Color) -> bool:
    return color.a >= 128 and color.r + color.g + color.b < 180


# {
#   責務: [is_cheek_gray: 画素が頬の灰色（RGB合計380〜600の不透明画素）かを判定する]
#   処理: [1: 透明度が128以上か確かめる 2: RGB合計が380〜600か確かめる]
#   引数: [color: 画素の色（pygame.Color）]
#   戻り値: [result: 頬の灰色の不透明画素ならTrue（bool）]
# }
def is_cheek_gray(color: pygame.Color) -> bool:
    return color.a >= 128 and 380 <= color.r + color.g + color.b <= 600


# {
#   責務: [dark_pixels: 画像全体の黒い不透明画素の座標を列挙する]
#   処理: [1: 全画素を走査する 2: 黒い画素の座標を集める]
#   引数: [surface: 対象の画像（pygame.Surface）]
#   戻り値: [points: 黒い画素の(x, y)の一覧（list[tuple[int, int]]）]
# }
def dark_pixels(surface: pygame.Surface) -> list[tuple[int, int]]:
    width, height = surface.get_size()
    return [(x, y) for y in range(height) for x in range(width) if is_dark(surface.get_at((x, y)))]


# {
#   責務: [eye_clusters: 目の高さの黒い画素を、横に離れたかたまりごとの平均x座標に分ける]
#   処理: [1: 目の高さの黒い画素のx座標を集める 2: 1px以上の空きで区切ってかたまりにする 3: 各かたまりのx平均を返す]
#   引数: [surface: 対象の画像（pygame.Surface）]
#   戻り値: [centers: かたまりごとのx平均の一覧（list[float]）。左から順]
# }
def eye_clusters(surface: pygame.Surface) -> list[float]:
    xs = sorted({x for x, y in dark_pixels(surface) if y in EYE_BAND})
    groups: list[list[int]] = []
    for x in xs:
        # 1px以上の空きがあれば別のかたまりとして扱い、両目を分けるため。
        if groups and x - groups[-1][-1] <= 1:
            groups[-1].append(x)
        else:
            groups.append([x])
    return [sum(group) / len(group) for group in groups]


# {
#   責務: [eye_center: 両目の中心のx座標を返す]
#   処理: [1: 目のかたまりを数える 2: 2つのかたまりの平均を中心にする]
#   引数: [surface: 対象の画像（pygame.Surface）]
#   戻り値: [center: 両目の中心のx座標（float）。かたまりが2つでなければNone]
# }
def eye_center(surface: pygame.Surface) -> float | None:
    clusters = eye_clusters(surface)
    if len(clusters) != 2:
        return None
    return (clusters[0] + clusters[1]) / 2


# {
#   責務: [cheek_gray_count: 正面の頬の判定範囲にある灰色画素の数を数える]
#   処理: [1: 頬の各判定範囲を走査する 2: 灰色の不透明画素を数える]
#   引数: [
#     surface: 対象の画像（pygame.Surface）
#     boxes: 判定範囲の一覧（tuple[tuple[int, int, int, int], ...]）
#   ]
#   戻り値: [count: 灰色画素の合計数（int）]
# }
def cheek_gray_count(surface: pygame.Surface, boxes: tuple[tuple[int, int, int, int], ...]) -> int:
    count = 0
    for x1, y1, x2, y2 in boxes:
        for y in range(y1, y2 + 1):
            for x in range(x1, x2 + 1):
                if is_cheek_gray(surface.get_at((x, y))):
                    count += 1
    return count


# {
#   責務: [whitened_copy: 目と口の黒い画素を白く塗った複製を作る]
#   処理: [1: 画像を複製する 2: 黒い不透明画素を白に置き換える]
#   引数: [surface: 元の画像（pygame.Surface）]
#   戻り値: [copied: 白塗り後の複製（pygame.Surface）]
# }
def whitened_copy(surface: pygame.Surface) -> pygame.Surface:
    copied = surface.copy()
    for x, y in dark_pixels(surface):
        alpha = surface.get_at((x, y)).a
        copied.set_at((x, y), (255, 255, 255, alpha))
    return copied


# {
#   責務: [differing_pixel_count: 同じ大きさの2画像で、RGBAが違う画素数を数える]
#   処理: [1: 全画素を比べる 2: 違う画素を数える]
#   引数: [
#     first: 比較元の画像（pygame.Surface）
#     second: 比較先の画像（pygame.Surface）
#   ]
#   戻り値: [count: 違う画素の数（int）]
# }
def differing_pixel_count(first: pygame.Surface, second: pygame.Surface) -> int:
    return sum(
        1
        for y in range(first.get_height())
        for x in range(first.get_width())
        if tuple(first.get_at((x, y))) != tuple(second.get_at((x, y)))
    )


# {
#   責務: [KadokaMaruViewTests: かどかくん・まるちゃんの4方向の画像が描き分けの条件を満たすかを検証する]
#   フィールド: []
# }
class KadokaMaruViewTests(unittest.TestCase):
    # {
    #   責務: [setUpClass: 両モンスターの4方向の画像を読み込み、テスト間で共有する]
    #   処理: [1: species.jsonからfield_spritesを読む 2: 4方向の画像を読み込む]
    #   引数: [cls: 対象クラス]
    #   戻り値: [result: なし（None）。cls.viewsに状態を保存する]
    # }
    @classmethod
    def setUpClass(cls) -> None:
        cls.views: dict[str, dict[str, pygame.Surface]] = {}
        for species_id in SPECIES_IDS:
            definition_path = PROJECT_ROOT / "data" / "species" / species_id / "species.json"
            definition = json.loads(definition_path.read_text(encoding="utf-8"))
            cls.views[species_id] = {
                direction: load_surface(PROJECT_ROOT / "assets" / relative_path)
                for direction, relative_path in definition["field_sprites"].items()
            }

    # {
    #   責務: [test_all_views_are_64_by_64: 4方向の画像が全て64x64であることを検証する]
    #   処理: [1: 各モンスターの4方向の大きさを確かめる]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はassertで報告する]
    # }
    def test_all_views_are_64_by_64(self) -> None:
        for species_id in SPECIES_IDS:
            for direction, surface in self.views[species_id].items():
                with self.subTest(species=species_id, direction=direction):
                    self.assertEqual(surface.get_size(), (64, 64))

    # {
    #   責務: [test_left_and_back_keep_front_silhouette: 左向きと後ろ姿の透明部分の外形が正面と同じであることを検証する]
    #   処理: [1: 正面と左向き・後ろ姿の透明度（alpha）を画素ごとに比べる]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はassertで報告する]
    # }
    def test_left_and_back_keep_front_silhouette(self) -> None:
        for species_id in SPECIES_IDS:
            front = self.views[species_id]["front"]
            for direction in ("left", "back"):
                with self.subTest(species=species_id, direction=direction):
                    surface = self.views[species_id][direction]
                    alpha_front = [front.get_at((x, y)).a for y in range(64) for x in range(64)]
                    alpha_view = [surface.get_at((x, y)).a for y in range(64) for x in range(64)]
                    self.assertEqual(alpha_view, alpha_front)

    # {
    #   責務: [test_right_is_mirror_of_left: 右向きが左向きの左右反転と画素単位で一致することを検証する]
    #   処理: [1: 左向きを左右反転する 2: 右向きとRGBAのバイト列を比べる]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はassertで報告する]
    # }
    def test_right_is_mirror_of_left(self) -> None:
        for species_id in SPECIES_IDS:
            with self.subTest(species=species_id):
                left = self.views[species_id]["left"]
                right = self.views[species_id]["right"]
                mirrored = pygame.transform.flip(left, True, False)
                self.assertEqual(pygame.image.tobytes(right, "RGBA"), pygame.image.tobytes(mirrored, "RGBA"))

    # {
    #   責務: [test_side_views_show_two_eyes_on_their_facing_side: 左向きと右向きの両目が、向きの側に離れて2つあることを検証する]
    #   処理: [1: 目の高さの黒い画素が2つのかたまりであることを確かめる 2: 左の中心が正面より左で画像中心より左にあることを確かめる 3: 右の中心が画像中心より右にあることを確かめる]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はassertで報告する]
    # }
    def test_side_views_show_two_eyes_on_their_facing_side(self) -> None:
        for species_id in SPECIES_IDS:
            front_center = eye_center(self.views[species_id]["front"])
            self.assertIsNotNone(front_center, species_id)
            left_center = eye_center(self.views[species_id]["left"])
            right_center = eye_center(self.views[species_id]["right"])
            with self.subTest(species=species_id, direction="left"):
                self.assertIsNotNone(left_center, "左向きの目が2つのかたまりではありません")
                self.assertLess(left_center, front_center)
                self.assertLess(left_center, 63 / 2)
            with self.subTest(species=species_id, direction="right"):
                self.assertIsNotNone(right_center, "右向きの目が2つのかたまりではありません")
                self.assertGreater(right_center, 63 / 2)

    # {
    #   責務: [test_back_has_no_dark_pixels: 後ろ姿に黒い画素（目・口）が無いことを検証する]
    #   処理: [1: 後ろ姿の全画素を走査する 2: 黒い不透明画素の数が0であることを確かめる]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はassertで報告する]
    # }
    def test_back_has_no_dark_pixels(self) -> None:
        for species_id in SPECIES_IDS:
            with self.subTest(species=species_id):
                self.assertEqual(dark_pixels(self.views[species_id]["back"]), [])

    # {
    #   責務: [test_back_has_no_cheeks_where_front_has_them: 後ろ姿で正面の頬の位置に頬の色が残っていないことを検証する]
    #   処理: [1: 正面の頬の範囲に灰色画素があることを確かめる 2: 後ろ姿の同じ範囲に灰色画素が無いことを確かめる]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はassertで報告する]
    # }
    def test_back_has_no_cheeks_where_front_has_them(self) -> None:
        for species_id in SPECIES_IDS:
            boxes = FRONT_CHEEK_BOXES[species_id]
            with self.subTest(species=species_id):
                # 正面に頬が実際にあることを先に確かめ、範囲のずれで空振りしないようにするため。
                self.assertGreater(cheek_gray_count(self.views[species_id]["front"], boxes), 0)
                self.assertEqual(cheek_gray_count(self.views[species_id]["back"], boxes), 0)

    # {
    #   責務: [test_back_is_not_whitened_front: 後ろ姿が、正面の目と口を白く塗っただけの絵ではなく、ひだを持つことを検証する]
    #   処理: [1: 正面の黒い画素を白く塗った複製を作る 2: 後ろ姿との違う画素数がFOLD_MIN_DIFF以上あることを確かめる]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はassertで報告する]
    # }
    def test_back_is_not_whitened_front(self) -> None:
        for species_id in SPECIES_IDS:
            with self.subTest(species=species_id):
                whitened = whitened_copy(self.views[species_id]["front"])
                diff = differing_pixel_count(whitened, self.views[species_id]["back"])
                self.assertGreaterEqual(diff, FOLD_MIN_DIFF)


if __name__ == "__main__":
    unittest.main()
