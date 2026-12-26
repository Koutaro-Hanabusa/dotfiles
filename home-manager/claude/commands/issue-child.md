---
description: 親 Issue を指定して GitHub の子 Issue を作成する
argument-hint: '"タイトル" 親Issue番号 ["内容"]'
---

`$ARGUMENTS` からタイトル、親 Issue 番号、内容を読み取り、`gh` で子 Issue を作成する。タイトルか親 Issue 番号がなければ、作成せずユーザーに確認する。内容がなければ「親Issue: #<番号> の子Issue」を本文にする。

```bash
gh issue create --title "<タイトル>" --body "<内容>" --parent <親Issue番号>
```

`--parent` が親子関係を登録するので、親子のリンクをコメントで残す必要はない。作成後、親 Issue と子 Issue の URL を伝える。
