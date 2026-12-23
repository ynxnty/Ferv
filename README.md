# Ferv

GitHub の Issue / Pull Request を起点に、ローカルのコーディングエージェントを worktree 上で動かす macOS アプリです。

現在は要件定義を終え、実装を始める段階です。動くのはモックデータによる画面のデモ([Prototype](./Prototype))だけです。

## ドキュメント

- [機能要件](./docs/requirements.md)
- [用語集](./GLOSSARY.md)
- [設計判断の記録(ADR)](./docs/adr)

## デモの起動

macOS 26 の SDK を含む Swift ツールチェーンが必要です。

```bash
swift run --package-path Prototype
```

## 開発の進め方

要件ごとに Issue を切って進めます。Issue には機能要件、実装内容、完了条件を書きます。

## ライセンス

[MIT](./LICENSE)
