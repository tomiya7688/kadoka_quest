# Windows配布CIのPythonツールとCAバンドル

Windows配布CIは、ビルド依存を導入する前に、pipとcertifiを公式wheelのSHA-256で固定して導入します。Windows配布CIは、導入直後とビルド依存導入後に、パッケージの版と、単独certifiおよびpip同梱certifiの実際のCAバンドルを照合します。不一致があれば、Windows配布CIはビルドへ進む前に失敗します。

検証専用venvで次のコマンドをリポジトリ直下から実行すると、取り込んだwheelとCAバンドルを確認できます。

```powershell
python -I -m pip --isolated install --force-reinstall --require-hashes --only-binary=:all: -r tools/python-trust/requirements.lock
python -I tools/python-trust/script/check_toolchain.py
```

固定版を更新する開発者は、[pipの公式wheel](https://pypi.org/project/pip/26.3.1/#files)と[certifiの公式wheel](https://pypi.org/project/certifi/2026.11.20/#files)の公開ハッシュに取得ファイルが一致することを確かめ、各wheel内のCAバンドルのハッシュを個別に更新してください。Windowsの古いpipでも固定ファイルを読めるよう、requirements.lockのコメントを含む全行はASCIIで記述してください。pip同梱certifiと単独certifiは版もCAバンドルも異なる場合があります。

この検査で確認できる範囲はCIのビルド用Pythonのパッケージ版と実CAファイルのバイト列です。pipとcertifiを導入したCIランナーを前提とし、インストール済みPythonモジュールのコード全体の完全性は検証対象外です。Issue #254には、利用者の既存環境、OSの信頼ストア、証明書チェーン、配布物に同梱される環境の検証が残ります。
