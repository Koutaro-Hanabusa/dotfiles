# pstack を Claude Code で動かすときの読み替え

pstack のスキルが Cursor にしかない手段を指示したら、Claude Code アダプタに従って飛ばす前に、この表の手段で実行する。

| pstack の指示 | Claude Code での手段 |
| --- | --- |
| 手順書の手順を todo に写す（アダプタの言う `TodoWrite`） | `TaskCreate` で写し、進むたびに `TaskUpdate` で更新する。`TodoWrite` はない |
| コミット前の `/deslop`（cursor-team-kit） | 差分に `/simplify` を走らせる |
| Bugbot の起動や待機 | `/code-review` を走らせ、その指摘を Bugbot の指摘と同じ手順で一件ずつ判断する |
| `control-ui`、`control-cli`（cursor-team-kit） | `run` スキルで起動する。ブラウザは chrome-devtools か playwright の MCP で操作し、スクリーンショットか録画を残す |
| Cursor Automations、定期実行 | `/schedule` か `/loop` |
| PR を何日も見張る | ユーザーに `/steward` を打ってもらう。Claude からは起動できない |
