# サンプルデータの生成器

`generate_sample_data.py` は、足りないサンプルデータを作る道具です。実装は `_generate_sample_data_impl.py` にあります。

正しいデータは、リポジトリの `data/` です。ゲームの地図や種族は `data/` で直接直しているため、生成器の中の値は古いことがあります。このため、既にあるファイルは書き換えません。

| コマンド | 動き |
|---|---|
| `python tools/sample-data/script/generate_sample_data.py` | 無いファイルだけを作ります。既にあるファイルは変えません |
| `python tools/sample-data/script/generate_sample_data.py --check` | 何も書かず、生成器と中身が違うファイルを一覧にします。改行や整形だけの差は数えません |
| `python tools/sample-data/script/generate_sample_data.py --overwrite skills/skills.json` | 指定したファイルだけを生成器の内容で書き直します。`data/` からの相対パスを1つ以上書きます |

`--check` の終了コードは、違いがあれば1、無ければ0です。

`--overwrite` は、`data/` で直した内容を失います。使う前に `--check` と `git diff` で確かめてください。全部をまとめて書き直す指定はありません。

種族や特技を足す時は、`data/` と生成器の `SPECIES`・`SKILLS` の両方に書きます。
