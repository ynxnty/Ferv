# Issue / Pull Request の正本は GitHub だけにする

Issue / Pull Request は GitHub を唯一の正本とし、Ferv は表示用のキャッシュだけを持つ。アプリ内だけの Issue を認めると、双方向の同期と競合解決が必要になるためである。Ferv が独自に持つのは、Session、worktree、プロンプトテンプレート、設定、および Issue の Stage とする。

## Consequences

- オフラインではキャッシュの閲覧だけができ、GitHub への変更操作はできない。
- Pull Request の Stage は GitHub のレビュー状態から導出し、手動では変更できない。GitHub に対応する状態がない Issue の Stage だけを Ferv に保存するため、この値は GitHub や他の端末には反映されない。
