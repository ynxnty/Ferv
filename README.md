# Ferv

GitHub の Issue / Pull Request を起点に、ローカルのコーディングエージェントを worktree 上で動かす macOS アプリです。

現在は実装を始めた段階で、アプリ本体は空のウィンドウを表示するだけです。目指す画面は、モックデータによるデモ([Prototype](./Prototype))で確認できます。

## ドキュメント

- [機能要件](./docs/requirements.md)
- [用語集](./GLOSSARY.md)
- [設計判断の記録(ADR)](./docs/adr)

## デモの起動

macOS 26 の SDK を含む Swift ツールチェーンが必要です。

```bash
swift run --package-path Prototype
```

## 構成

```text
App/               # 起動と組み立て
Ferv.xcodeproj
Packages/FervKit/  # 機能ごとのターゲット(ADR 0005)
Prototype/         # 画面のデモ
scripts/           # 設計チェック
```

## 開発

`Ferv.xcodeproj` を Xcode で開いて実行します。PR では CI がビルド、テスト、設計チェックを行います。手元では次のコマンドで確かめられます。

```bash
scripts/check-architecture.py
```

```bash
swift build --package-path Packages/FervKit --explicit-target-dependency-import-check error
```

テストには Xcode が必要です。

```bash
swift test --package-path Packages/FervKit
```

## 開発の進め方

要件ごとに Issue を切って進めます。Issue には機能要件、実装内容、完了条件を書きます。

## ライセンス

[MIT](./LICENSE)
