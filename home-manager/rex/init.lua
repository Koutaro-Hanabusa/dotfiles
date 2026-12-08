-- Rex のキー設定。herdr（home-manager/herdr/config.toml）と同じ prefix+キーでペインを操作する。
-- 編集後は `rex config reload`（または Rex の Reload Config）で反映する。
rex.bind("ctrl+b>v", "pane.split.right")
rex.bind("ctrl+b>-", "pane.split.down")
rex.bind("ctrl+b>h", "pane.focus.left")
rex.bind("ctrl+b>j", "pane.focus.down")
rex.bind("ctrl+b>k", "pane.focus.up")
rex.bind("ctrl+b>l", "pane.focus.right")
rex.bind("ctrl+b>x", "pane.close")
rex.bind("ctrl+b>z", "pane.zoom")
rex.bind("cmd+b", "client.sidebar.toggle") -- herdr の cmd+b（toggle_sidebar）と同じ
rex.bind("cmd+z", "pane.zoom") -- herdr の cmd+z（ghostty 経由の prefix+z）と同じく一発でズーム
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" }) -- ctrl+b 自体も端末に送れるように
rex.bind("shift+enter", "pane.send_key", { key = "ctrl+j" }) -- 改行（ghostty の shift+enter=text:\n と同じ。Claude Code は ctrl+j を改行として扱う）
