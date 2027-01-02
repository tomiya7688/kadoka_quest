# CIのPythonツールとCAバンドル

Windows配布CIは、ビルド依存を導入する前に、pipとcertifiを公式wheelのSHA-256で固定して導入します。Windows配布CIは、導入直後とビルド依存導入後に、パッケージの版と、単独certifiおよびpip同梱certifiの実際のCAバンドルを照合します。不一致があれば、Windows配布CIはビルドへ進む前に失敗します。

LinuxのPython quality CIは、テスト（Python 3.10・3.14）、Godot、プロジェクト整合性、Pythonパッケージの各ジョブで、Windows配布CIと同じ固定ファイルからpipとcertifiを導入します。LinuxのPython quality CIは、依存を導入した後に固定版とCAバンドルを再照合します。Pythonパッケージ検証ジョブは、ビルド用Pythonとwheel導入用の独立した仮想環境をそれぞれ照合します。

PyPI公開ワークフローのビルドジョブは、品質CIと同じ固定ファイルからpipとcertifiを導入し、buildとTwineの導入前後で版とCAバンドルを照合します。照合に失敗した場合、ビルドジョブはwheelとソース配布物を生成する前に失敗します。

開発者は、ローカルCIを実行する専用venvで、リポジトリ直下から次のコマンドを実行してください。ローカルCIのプロジェクト整合性検査は、準備済みのPythonで版とCAバンドルを照合します。ローカルCIのパッケージ検査は、wheel導入用の一時venvに固定版pipとcertifiを導入してから、ゲームのwheelの導入前後で照合します。

```powershell
python -I -m pip --isolated install --force-reinstall --require-hashes --only-binary=:all: -r tools/python-trust/requirements.lock
python -I tools/python-trust/script/check_toolchain.py
```

固定版を更新する開発者は、[pipの公式wheel](https://pypi.org/project/pip/26.3.1/#files)と[certifiの公式wheel](https://pypi.org/project/certifi/2026.11.20/#files)の公開ハッシュに取得ファイルが一致することを確かめ、各wheel内のCAバンドルのハッシュを個別に更新してください。Windowsの古いpipでも固定ファイルを読めるよう、requirements.lockのコメントを含む全行はASCIIで記述してください。pip同梱certifiと単独certifiは版もCAバンドルも異なる場合があります。

CA照合スクリプトは、コマンドを実行したPython環境のpip・certifiの版と、実際に参照されるCAファイルのバイト列を確認します。CIのCA照合で確認するのはパッケージ版とCAファイルです。Issue #254には、利用者の既存環境、OSの信頼ストア、対象証明書チェーン、PyPI公開ジョブの実行環境、配布物に同梱される環境の確認が残ります。
