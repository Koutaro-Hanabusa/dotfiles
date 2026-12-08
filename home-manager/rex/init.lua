-- Rex のキー設定。herdr（home-manager/herdr/config.toml）と同じ prefix+キーで操作する。
-- herdr のワークスペースは Rex のセッションに対応させている。
-- 編集後は `rex config reload`（または Rex の Reload Config）で反映する。

-- --- 基本操作 ---
rex.bind("ctrl+b>shift+/", "client.palette.toggle") -- prefix+?（herdr のヘルプ。Rex はコマンドパレットでショートカットも引ける）
rex.bind("ctrl+b>s", "client.settings")
rex.bind("ctrl+b>shift+r", "client.config.reload")
rex.bind("ctrl+b>g", "pane.go_to") -- Go to Anything
rex.bind("ctrl+b>b", "client.sidebar.toggle")
rex.bind("cmd+b", "client.sidebar.toggle") -- herdr の cmd+b（ghostty 経由の prefix+b）と同じ
-- サイドバーを Activity 表示（目のアイコン。分割ペインも出るがエージェントのないタブは出ない）と
-- 通常のタブ一覧で切り替える。e は eye の e。
rex.bind("cmd+e", "client.sidebar.activity.toggle")

-- --- セッション（herdr のワークスペース） ---
rex.bind("ctrl+b>w", "session.switch")
rex.bind("ctrl+b>shift+n", "session.new")
rex.bind("ctrl+b>shift+w", "session.rename")
rex.bind("ctrl+b>shift+d", "session.close")

-- --- タブ ---
rex.bind("ctrl+b>c", "client.tab.new")
rex.bind("ctrl+b>shift+t", "client.tab.rename")
rex.bind("ctrl+b>p", "client.tab.previous")
rex.bind("ctrl+b>n", "client.tab.next")
rex.bind("ctrl+b>shift+x", "client.tab.close")
for i = 1, 9 do
  rex.bind("ctrl+b>" .. i, "client.tab.goto", { index = i }) -- タブ番号は 1 始まり
end

-- --- ペイン ---
rex.bind("ctrl+b>v", "pane.split.right")
rex.bind("ctrl+b>-", "pane.split.down")
rex.bind("ctrl+b>h", "pane.focus.left")
rex.bind("ctrl+b>j", "pane.focus.down")
rex.bind("ctrl+b>k", "pane.focus.up")
rex.bind("ctrl+b>l", "pane.focus.right")
rex.bind("ctrl+b>tab", "pane.focus_next")
rex.bind("ctrl+b>shift+tab", "pane.focus_previous")
rex.bind("ctrl+b>shift+p", "pane.rename")
rex.bind("ctrl+b>x", "pane.close")
rex.bind("ctrl+b>z", "pane.zoom")
rex.bind("cmd+z", "pane.zoom") -- herdr の cmd+z（ghostty 経由の prefix+z）と同じく一発でズーム

-- prefix+r でリサイズモード。h/j/k/l で境界を動かし、Escape で抜ける。
rex.mode("resize", { exclusive = true })
rex.bind("ctrl+b>r", "client.mode.enter", { name = "resize" })
rex.bind("resize/h", "pane.resize", { direction = "left" })
rex.bind("resize/j", "pane.resize", { direction = "down" })
rex.bind("resize/k", "pane.resize", { direction = "up" })
rex.bind("resize/l", "pane.resize", { direction = "right" })
rex.bind("resize/enter", "client.mode.exit")

-- --- 入力 ---
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" }) -- ctrl+b 自体も端末に送れるように
rex.bind("shift+enter", "pane.send_key", { key = "ctrl+j" }) -- 改行（ghostty の shift+enter=text:\n と同じ。Claude Code は ctrl+j を改行として扱う）

-- --- カスタムコマンド ---
-- フォーカス中のペインの作業ディレクトリで `gh pr view --web` を実行し、現在ブランチの PR を開く。
-- Rex 1.0.1 には rex.exec.session がないので、前面プロセスの cwd を取って rex.exec に渡す
-- （zsh は pwd を Rex に通知しないので、terminal.pwd ではなく terminal.process を使う）。
rex.action{
  name = "pr_web",
  title = "Open PR in Browser",
  run = function(ctx)
    local proc = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id }) or {}
    local cwd = proc.foreground and proc.foreground.cwd
    if not cwd then error("ペインの作業ディレクトリが分かりません", 0) end
    local r, err = rex.exec({ os.getenv("HOME") .. "/.nix-profile/bin/gh", "pr", "view", "--web" }, { cwd = cwd }) -- サーバーの PATH に gh がないのでフルパス
    if r == nil then error(err, 0) end
    if not r.ok then error(r.stderr, 0) end
  end,
}
rex.bind("ctrl+b>shift+o", "pr_web")
rex.bind("cmd+o", "pr_web") -- herdr の cmd+o（ghostty 経由の prefix+shift+o）と同じ
