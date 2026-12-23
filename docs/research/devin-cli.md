# Devin CLI の挙動の検証

[#1](https://github.com/ynxnty/Ferv/issues/1) の結果。2026-12-23 に、`Devin.app` に同梱された Devin CLI 3000.17.27 を macOS 26.4 で動かして確かめた。

## 結論

- 埋め込み端末で動かす方針([ADR 0004](../adr/0004-embed-a-real-terminal.md))は成り立つ。
- 状態検知は hooks ではなく、CLI が端末に出力する状態信号(OSC 7501)を使う。
- 起動時は必ず `--process-model in-process` を付ける。

## 方法

使い捨ての Git リポジトリで、疑似端末(110 桁 × 40 行)から CLI を起動し、端末への出力、hooks のイベント、プロセスの有無を記録した。設定とデータは `XDG_CONFIG_HOME` と `XDG_DATA_HOME` で通常の環境から分離した。特に書いていないものは、それぞれ 1 回の実行で確かめた結果である。

## 状態の検知

CLI は状態が変わるたびに、次の形式の信号を端末に出力する。

```text
ESC ] 7501 ; state=blocked:kind=permission:app=devin:msg=<Base64> BEL または ESC \
```

| 状況 | 信号 | hooks |
|---|---|---|
| 起動直後、入力待ち | `idle` | `SessionStart` |
| 処理中 | `working` | `UserPromptSubmit` |
| 承認待ち | `blocked:kind=permission` | `PermissionRequest` |
| 利用者への質問 | `blocked:kind=question` | `PreToolUse`(`ask_user_question`) |
| 応答の完了 | `done` | `Stop` |
| 承認待ちで拒否または取り消し | `idle` | **なし** |
| `/exit` で終了 | `clear` | `SessionEnd` |

信号を選ぶ理由:

- **hooks だけでは、拒否や取り消しの後も「承認待ち」のまま残る。** 信号は `idle` に戻る。
- **信号なら設定を追加する必要がない。** hooks を `--config` で渡すと、利用者の設定にある hooks は実行されなかった。worktree 内に hooks のファイルを置く方法は試していない。

注意点:

- 信号の存在は公式の changelog(v3000.11.92)に書かれているが、形式は公開されていない。CLI の更新で変わる可能性がある。
- changelog には失敗を示す状態もあるが、今回は確認できなかった。
- 設定に `"disable_osc": true` があると、信号は出ない。
- `--prompt-file` を指定して起動しても、`working` の前に一度 `idle` が出る。
- フォルダの信頼確認が表示されている間は、信号が出ない。

## 承認と拒否

- 承認の選択肢は `Allow`、`Bypass mode`、`Deny` の順に並ぶ。ファイル編集では `Accept edits mode` も加わる。初期選択は `Allow`。
- `Return` は選択中の項目を実行し、`Esc` は取り消す。`y` と `n` は無反応だった。
- `Deny` を選んでも `Esc` を押しても、コマンドは実行されず、エージェントの処理もそこで止まった。
- 利用者が矢印キーで選択を動かした後に `Return` を送ると、`Bypass mode` を選ぶおそれがある。
- 質問待ちで `Return` を送ると、先頭の回答を選ぶ。
- コマンドの `Allow` の初期範囲は `Once`。ファイル編集では `Write(<作業フォルダ>)` と表示され、許可がいつまで続くかは確認していない。

## 再開

- `devin list --format json` を作業フォルダで実行すると、`id` と `last_activity_at` を取得できる。強制的に切断した Session も含まれる。
- `devin --resume <id>` で、完了した会話の内容を引き継げた。
- 承認待ちのまま切断した Session も再開できたが、エージェントは承認待ちだったコマンドを覚えていなかった。
- **存在しない ID を渡してもエラーにならず、新しい会話が始まる。** 再開の前に、一覧に ID があるかを確かめる必要がある。

## 終了

| 方式 | 端末を切断した後 |
|---|---|
| `--process-model in-process` | プロセスは残らない |
| 設定で `"process_model": "daemon"` | daemon のプロセスが残る |

利用者の設定が daemon でも影響を受けないように、起動時に明示する。`--process-model daemon` を引数で渡すと、別のコマンドと解釈されてエラーになった。

## 認証

- `devin auth status` は、未ログインでもログイン済みでも exit 0 を返す。出力の 1 行目が `Logged in` で始まるかどうかで判定する。JSON で出力する方法は見つからなかった。
- `devin auth login --force-manual-token-flow` は、表示された URL でサインインし、発行されたコードを端末に貼り付ける対話式の画面だった。トークンを引数で渡す方法は見つからなかった。

## 起動

- `Devin.app` に同梱された CLI は PATH に入らない。場所は `/Applications/Devin.app/Contents/Resources/app/extensions/windsurf/devin/bin/devin`。
- 初めてのフォルダでは信頼確認が表示される。`--respect-workspace-trust false` を付けると表示されない。worktree は毎回新しいフォルダになる。
- `autonomous` は `--sandbox` がないとエラーになる。`--sandbox` を付けた動作は確認していない。
- 存在しないモデルを指定すると、使えるモデルの一覧を表示して exit 1 で終了する。
- 初回の対話起動時に、`~/.local/bin` を PATH に加えるブロックが `~/.zshrc` に追記された。止める方法は公式ドキュメントに見つからなかった。
