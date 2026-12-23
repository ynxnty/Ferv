# Ferv

GitHub の Issue / Pull Request を起点に、ローカルのコーディングエージェントを動かす macOS アプリ。

## Language

**Session**:
1 つの Issue または Pull Request に対して、エージェントを動かす作業のまとまり。下書きの段階も含み、1 件につき稼働するものは 1 つに限る。
_Avoid_: Run, Job, Task

**Stage**:
オープン中の Issue または Pull Request の進み具合を示すボード上の区分。Pull Request ではレビュー状態から決まり、Issue では利用者が選ぶ。
_Avoid_: Status, Column

**Assign**:
Issue または Pull Request に Session を用意すること。GitHub 上の担当者を設定する操作ではない。
_Avoid_: Start Session, Launch

**Assignee**:
Issue または Pull Request の担当として表示される相手。GitHub 上の担当者(人)と、Assign されたエージェントの両方を指す。
_Avoid_: Owner

**CLI Profile**:
Session で使うエージェント CLI と、そのモデル・権限モードなどの組み合わせ。
_Avoid_: Provider, Agent
