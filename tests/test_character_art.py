# {
#   責務: [test_character_art: 6体のキャラクター画像（主人公・おばけ・スライム・メタルスライム・ボールスライム・ダイススライム）が docs/キャラクターの絵の設計.md の「絵の決まり」を満たすかを検査します]
#   フィールド: [
#     CHARACTER_IDS: 検査対象のキャラクターID（tuple[str, ...]）
#     REPOSITORY_ROOT: リポジトリのルートフォルダ（Path）
#     EXPECTED_SIZE: 画像の大きさ（幅と高さ、ドット）（tuple[int, int]）
#     MAX_OPAQUE_COLORS: 透明を除いた色数の上限（int）
#   ]
# }
from __future__ import annotations

import os

# 画面は開かず画像だけ読むため、ディスプレイなしの映像ドライバーを既定にします。
os.environ.setdefault("SDL_VIDEODRIVER", "dummy")

from pathlib import Path  # noqa: E402
import json  # noqa: E402
import unittest  # noqa: E402

import pygame  # noqa: E402


REPOSITORY_ROOT = Path(__file__).resolve().parents[1]
ASSET_ROOT = REPOSITORY_ROOT / "assets"
SPECIES_ROOT = REPOSITORY_ROOT / "data" / "species"
CHARACTER_IDS = (
    "hero",
    "ghost",
    "slime",
    "metal_slime",
    "ball_slime",
    "dice_slime",
    "kokedama",
    "hane_nezumi",
    "hidaneko",
    "kusakaburi",
    "tsunomame",
)
EXPECTED_SIZE = (64, 64)
MAX_OPAQUE_COLORS = 16


# {
#   責務: [image_pixels: 画像の全画素を、左上から行ごとのRGBAの値として並べます]
#   処理: [1: 画素ごとにget_atで色を読みます / 2: 行優先の順にリストへ入れます]
#   引数: [image: 読み取る画像（pygame.Surface）]
#   戻り値: [result: 画素のRGBAの組のリスト（list[tuple[int, int, int, int]]）]
# }
def image_pixels(image: pygame.Surface) -> list[tuple[int, int, int, int]]:
    width, height = image.get_size()
    # 行優先で読むと、比較結果の位置を (x, y) に直しやすくなります。
    return [tuple(image.get_at((x, y))) for y in range(height) for x in range(width)]


# {
#   責務: [image_problems: 1枚の画像が「絵の決まり」（大きさ・透明・色数・余白）を満たさない点を、日本語の文の一覧で返します]
#   処理: [1: 大きさが64×64かを見ます / 2: 透明度が0か255だけかを見ます / 3: 不透明の色数が16色以下かを見ます / 4: 外側の1ドットの枠がすべて透明かを見ます]
#   引数: [
#     image: 検査する画像（pygame.Surface）
#     label: 失敗文に入れる画像の名前（str）
#   ]
#   戻り値: [result: 問題の文の一覧。問題がなければ空の一覧（list[str]）]
# }
def image_problems(image: pygame.Surface, label: str) -> list[str]:
    problems: list[str] = []
    width, height = image.get_size()
    if (width, height) != EXPECTED_SIZE:
        problems.append(f"{label}: 大きさが{EXPECTED_SIZE[0]}×{EXPECTED_SIZE[1]}ではなく{width}×{height}です")
        return problems

    opaque_colors: set[tuple[int, int, int]] = set()
    partial_count = 0
    for y in range(height):
        for x in range(width):
            red, green, blue, alpha = tuple(image.get_at((x, y)))
            # 半透明は縁がにじむため、完全な透明と完全な不透明だけを認めます。
            if alpha not in (0, 255):
                partial_count += 1
            if alpha == 255:
                opaque_colors.add((red, green, blue))
    if partial_count:
        problems.append(f"{label}: 半透明の画素が{partial_count}個あります（透明度は0か255だけです）")
    if len(opaque_colors) > MAX_OPAQUE_COLORS:
        problems.append(f"{label}: 不透明の色が{len(opaque_colors)}色あります（16色以下です）")

    # 余白は、画像の一番外側の1ドットの枠がすべて透明であることで確かめます。
    border_opaque = 0
    for y in range(height):
        for x in range(width):
            on_border = x in (0, width - 1) or y in (0, height - 1)
            if on_border and tuple(image.get_at((x, y)))[3] != 0:
                border_opaque += 1
    if border_opaque:
        problems.append(f"{label}: 周りに1ドット以上の余白がなく、外側の枠に不透明な画素が{border_opaque}個あります")
    return problems


# {
#   責務: [mirror_problems: 右向きの画像が左向きの画像を左右反転したものと画素単位で一致するかを検査します]
#   処理: [1: 右向きの各画素を、左向きの同じ行の反対側の画素と比べます / 2: 最初に違った位置を文に入れます]
#   引数: [
#     right: 右向きの画像（pygame.Surface）
#     left: 左向きの画像（pygame.Surface）
#     label: 失敗文に入れるキャラクターの名前（str）
#   ]
#   戻り値: [result: 問題の文の一覧。一致していれば空の一覧（list[str]）]
# }
def mirror_problems(right: pygame.Surface, left: pygame.Surface, label: str) -> list[str]:
    if right.get_size() != left.get_size():
        return [f"{label}: 右向きと左向きの大きさが違います"]
    width, height = right.get_size()
    for y in range(height):
        for x in range(width):
            # 左向きの同じ行の、左右反対側の画素と一致する必要があります。
            if tuple(right.get_at((x, y))) != tuple(left.get_at((width - 1 - x, y))):
                return [f"{label}: 右向きが左向きの左右反転と一致しません（最初の差は右向きの({x}, {y})）"]
    return []


# {
#   責務: [CharacterArtTests: キャラクター画像の大きさ・透明・色数・余白・左右反転・向きの違いを、6体の実ファイルと失敗例で検査します]
#   フィールド: []
# }
class CharacterArtTests(unittest.TestCase):
    # {
    #   責務: [load_species_images: 1体の species.json を読み、参照されている画像の相対パスを種類ごとに返します]
    #   処理: [1: species.json を読みます / 2: portrait_path と field_sprite_path と field_sprites の値を集めます / 3: 同じ画像は1回だけにします]
    #   引数: [
    #     self: 処理対象インスタンス
    #     character_id: キャラクターID（str）
    #   ]
    #   戻り値: [result: 種類名と相対パスの組の辞書（dict[str, str]）。種類名は portrait・field・front・right・left・back のいずれか]
    # }
    def load_species_images(self, character_id: str) -> dict[str, str]:
        data = json.loads((SPECIES_ROOT / character_id / "species.json").read_text(encoding="utf-8"))
        images = {"portrait": data["portrait_path"], "field": data["field_sprite_path"]}
        for direction, relative in data["field_sprites"].items():
            images[direction] = relative
        return images

    # {
    #   責務: [load_image: assets 配下の画像を、画面を開かずに読みます]
    #   処理: [1: assets の下の相対パスを絶対パスにします / 2: pygame で画像を読みます]
    #   引数: [
    #     self: 処理対象インスタンス
    #     relative: assets からの相対パス（str）
    #   ]
    #   戻り値: [result: 読み込んだ画像（pygame.Surface）]
    # }
    def load_image(self, relative: str) -> pygame.Surface:
        return pygame.image.load(str(ASSET_ROOT / relative))

    # {
    #   責務: [test_every_character_image_exists_and_follows_the_art_rules: 6体の全画像が存在し、大きさ・透明・色数・余白の決まりを満たすことを確かめます]
    #   処理: [1: 6体の画像パスを集めます / 2: 存在を確かめます / 3: 画像ごとに決まりの検査をし、失敗時はキャラIDと向きを文に入れます]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はテストを失敗させます]
    # }
    def test_every_character_image_exists_and_follows_the_art_rules(self) -> None:
        for character_id in CHARACTER_IDS:
            for direction, relative in self.load_species_images(character_id).items():
                with self.subTest(character=character_id, direction=direction, path=relative):
                    path = ASSET_ROOT / relative
                    self.assertTrue(path.is_file(), f"{character_id}の{direction}画像がありません: {relative}")
                    problems = image_problems(self.load_image(relative), f"{character_id}の{direction}画像")
                    self.assertEqual([], problems)

    # {
    #   責務: [test_right_images_are_exact_mirrors_of_left_images: 6体すべての右向きが左向きの左右反転と画素単位で一致することを確かめます]
    #   処理: [1: 6体の right と left の画像を読みます / 2: 反転の一致を検査します]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はテストを失敗させます]
    # }
    def test_right_images_are_exact_mirrors_of_left_images(self) -> None:
        for character_id in CHARACTER_IDS:
            with self.subTest(character=character_id):
                images = self.load_species_images(character_id)
                right = self.load_image(images["right"])
                left = self.load_image(images["left"])
                self.assertEqual([], mirror_problems(right, left, f"{character_id}の右向き"))

    # {
    #   責務: [test_front_back_and_left_images_differ: 6体の正面・背面・左向きが互いに違う絵であることを確かめます]
    #   処理: [1: 6体の front・back・left の画素を読みます / 2: 組ごとに画素列を比べます]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。失敗時はテストを失敗させます]
    # }
    def test_front_back_and_left_images_differ(self) -> None:
        for character_id in CHARACTER_IDS:
            with self.subTest(character=character_id):
                images = self.load_species_images(character_id)
                pixels = {
                    direction: image_pixels(self.load_image(images[direction])) for direction in ("front", "back", "left")
                }
                for first, second in (("front", "back"), ("front", "left"), ("back", "left")):
                    self.assertNotEqual(
                        pixels[first],
                        pixels[second],
                        f"{character_id}の{first}画像と{second}画像が同じ絵です",
                    )

    # {
    #   責務: [make_sample: 検査が失敗できることを確かめるための、テスト内で作る小さな画像を組み立てます]
    #   処理: [1: 64×64の不透明な画像に、17色の模様を全面に描きます / 2: 中央の1画素を半透明にします]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: 半透明・17色・余白なしの画像（pygame.Surface）]
    # }
    def make_sample(self) -> pygame.Surface:
        sample = pygame.Surface(EXPECTED_SIZE, pygame.SRCALPHA, 32)
        width, height = EXPECTED_SIZE
        for y in range(height):
            for x in range(width):
                # 17色にするため、色の番号を0から16まで順に割り当てます。
                index = (x + y) % 17
                sample.set_at((x, y), (index * 15, 255 - index * 15, index * 7, 255))
        # 中央の1画素だけを半透明にし、透明度の検査が働くことを確かめます。
        sample.set_at((width // 2, height // 2), (10, 20, 30, 128))
        return sample

    # {
    #   責務: [test_checks_fail_on_bad_samples: 半透明・色数超過・余白なし・大きさ違い・左右反転の不一致を、検査が実際に失敗として報告することを確かめます]
    #   処理: [1: テスト用の不良画像を作ります / 2: 各検査が期待する文を返すかを見ます / 3: 正しい左右反転は通ることも確かめます]
    #   引数: [self: 処理対象インスタンス]
    #   戻り値: [result: なし（None）。検査が失敗を報告しなければテストを失敗させます]
    # }
    def test_checks_fail_on_bad_samples(self) -> None:
        sample = self.make_sample()
        problems = image_problems(sample, "テスト画像")
        self.assertTrue(any("半透明" in problem for problem in problems), problems)
        self.assertTrue(any("16色以下" in problem for problem in problems), problems)
        self.assertTrue(any("余白" in problem for problem in problems), problems)

        wrong_size = pygame.Surface((8, 8), pygame.SRCALPHA, 32)
        self.assertTrue(any("大きさ" in problem for problem in image_problems(wrong_size, "テスト画像")))

        # 左向きの1画素を右に寄せた画像は、左右反転と一致しないと報告される必要があります。
        left = pygame.Surface(EXPECTED_SIZE, pygame.SRCALPHA, 32)
        left.set_at((10, 10), (200, 0, 0, 255))
        mirrored = pygame.Surface(EXPECTED_SIZE, pygame.SRCALPHA, 32)
        mirrored.set_at((63 - 10, 10), (200, 0, 0, 255))
        unmirrored = pygame.Surface(EXPECTED_SIZE, pygame.SRCALPHA, 32)
        unmirrored.set_at((10, 10), (200, 0, 0, 255))
        self.assertEqual([], mirror_problems(mirrored, left, "テスト"))
        self.assertTrue(mirror_problems(unmirrored, left, "テスト"))
