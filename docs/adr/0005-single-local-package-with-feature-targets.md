# 1 つのローカル Swift パッケージを Feature ごとのターゲットに分ける

Feature-Based Local SwiftPM を採用し、Feature ごとにパッケージを分けるのではなく、1 つのローカルパッケージ内のターゲットとして分ける。`Package.swift` 1 つで依存関係がすべて分かり、未宣言の import を SwiftPM で検出できることを確認済みだからである。

| ターゲット | 役割 | 依存してよい相手 |
|---|---|---|
| `Domain` | 型と、外部操作のプロトコル | なし |
| `DesignSystem` | 色、ボタンなどの共通 UI | なし |
| `RepositoryFeature` `WorkItemFeature` `BoardFeature` `SettingsFeature` | 画面とその状態 | `Domain` `DesignSystem` |
| `SessionFeature` | 画面とその状態 | `Domain` `DesignSystem`、外部の `SwiftTerm`(端末の表示) |
| `GitHubClient` `GitClient` `AgentClient` `Persistence` | `Domain` のプロトコルの実装 | `Domain` |

Xcode プロジェクトの `App` は、起動と組み立てだけを行う。Feature 同士は依存せず、Feature をまたぐ画面(詳細の中の Session タブなど)は `App` で組み合わせる。

## 検査方法

次の 2 つを CI で実行し、どちらかが失敗したら変更を取り込まない。

1. `swift build --explicit-target-dependency-import-check error` で未宣言の import を止める。フラグなしでは、ビルドの順序によって未宣言の import が通ることを確認している。
2. `scripts/check-architecture.py` で `swift package dump-package` の出力を検査し、許可していない依存を止める。上の表を変えるときは、このスクリプトの一覧も変える。

AEL を使わない理由は [ADR 0002](./0002-do-not-use-ael.md) を参照。
