---
name: show-image
description: スクリーンショット、生成した画像、図などをユーザーに見せたいとき、フロントエンドの UI 変更をユーザーと同じ画面で確認したいときに使う。エージェントの TUI は画像を描画できないため、隣の Rex ペインに表示する。
---

# Show Image

エージェントのコマンド出力は画面に直接届かないので、`rex` で自分のペインの右に新しいペインを開き、そこで `chafa` に Kitty graphics で描画させる。

```sh
block=$(rex split -b "$REX_BLOCK" --ratio 40 --focus=false --keep-open --json \
  -- chafa -f kitty '/abs/path/to/image.png' | jq -r '.block_ids[0]')
```

- ブラウザの画面は Playwright や chrome-devtools の MCP でスクリーンショットをファイルに保存してから表示する。
- 続けて見せるときは `rex block close "$block"` してから開き直し、ペインを増やさない。
- 見せ終わったら `rex block close "$block"` で閉じる。
- `REX_BLOCK` が空（Rex の外で動いている）ときは、`open <file>` で macOS のプレビューを開く。
