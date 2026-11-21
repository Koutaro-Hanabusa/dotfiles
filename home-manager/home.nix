{
  config,
  pkgs,
  lib,
  username,
  hunkPkg,
  herdrPkg,
  dbmlLspPkg,
  dbmlRendererPkg,
  kbPkg,
  ...
}:

let
  dotfilesDir = "${config.home.homeDirectory}/dotfiles/home-manager";
  codex-acp = pkgs.callPackage ./codex-acp.nix { };
  # ~/dotfiles/home-manager/<rel> への out-of-store symlink を作る（編集が即時反映される）
  mkLink = rel: config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/${rel}";
in
{
  imports = [
    ./zsh.nix
    ./git.nix
    ./cli-tools.nix
    ./ghostty.nix
    ./direnv.nix
    ./karabiner.nix
    ./macskk.nix
  ];

  home.username = username;
  home.homeDirectory = "/Users/${username}";

  home.stateVersion = "25.11";

  # nixpkgs の mermaid-cli は puppeteer で Chrome を起動するが、Chromium を
  # 同梱していないため実行時に「Could not find Chrome」で落ちる。
  # macOS 側にインストール済みの Google Chrome を puppeteer に教える。
  home.sessionVariables = {
    PUPPETEER_EXECUTABLE_PATH = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
  };

  # CLIツール群（programs.<package> で管理しないもののみ）
  home.packages = with pkgs; [
    # Editor / IDE
    neovim
    neovim-remote
    stylua

    # Modern CLI Tools
    fd
    ghq
    glow
    hunkPkg

    # Development Languages / Runtimes
    go
    go-task
    buf

    # Network / Utilities
    curl
    jq # Claude/Codex の hook・statusLine、grafana-cloud skill 等が依存
    chafa # show-image skill がエージェントの隣の herdr ペインへ画像を描画する

    # AI CLI
    # Anthropic 公式の pre-built バイナリ（overlay は flake.nix で適用）。
    # 実行本体は zsh.nix の claude() ラッパー経由で --mcp-config を注入する。
    claude-code
    # OpenAI Codex CLI（./codex-cli.nix の inline overlay）。
    # vp shim (~/.vite-plus/bin/codex) が PATH で先勝ちするため、
    # zsh.nix の codex() ラッパーで Nix ストア実体を直接叩く。
    codex-cli
    codex-acp
    # 日本語文書の推敲診断（./suiko.nix の inline overlay）
    suiko
    # Herdr（Agent multiplexer）。config は home-manager/herdr/config.toml で管理済み。
    # zsh.nix の _open_herdr_editor_split が `command -v herdr` で存在チェックしてから使う。
    herdrPkg

    # DBML Language Server（自作 fork。バイナリは graphviz を PATH 注入済み wrap）。
    # nvim では ftplugin/dbml.lua で LSP 起動。
    dbmlLspPkg

    # DBML Renderer (自作 fork。viz.js ベースで自作 render より見栄えの良い
    # SVG を生成。日本語 ident 対応済み)。ftplugin/dbml.lua の :Er で使用。
    dbmlRendererPkg

    # kb（自作のナレッジ CLI）。~/.kb/{home,work} の Markdown を検索・作成する。
    # `kb open` は fzf と glow を PATH から使う（どちらも下で入れている）。
    kbPkg

    # Mermaid CLI (mmdc)。nvim の ftplugin/markdown.lua の :Er が markdown 内の
    # mermaid ブロックを PNG 化するために PATH に必要。
    mermaid-cli

    # tree-sitter CLI。nvim-treesitter main ブランチが parser を install/compile
    # する際に必須。:Er も markdown parser で mermaid ブロックを検出する。
    tree-sitter
  ];

  # 設定ファイルのシンボリックリンク（programs.<package> で管理できないもの）
  home.file = {
    # kb（自作のナレッジ CLI）の設定。CLAUDECODE 時はエディタを
    # 開かないようにしている（kb は .kbrc を source するので条件分岐が効く）。
    ".kbrc".source = mkLink "kbrc";

    # Prettier
    ".prettierrc".source = mkLink "prettierrc";

    # Neovim
    ".config/nvim".source = mkLink "nvim";

    # Karabiner: karabiner.json は ./karabiner.nix で Nix から生成

    # Keymap (Vial)
    ".config/keymap.vil".source = mkLink "keymap.vil";

    # Claude Code
    ".claude".source = mkLink "claude";

    # Agent Skills（Codex など Agent Skills 標準対応クライアントで共有）。
    # ~/.agents/skills にはユーザーが別途インストールしたスキルも入るため、
    # ディレクトリ全体ではなく dotfiles 管理分だけを個別にリンクする。
    ".agents/skills/changeset".source = mkLink "agents/skills/changeset";
    ".agents/skills/codex-self-improvement".source = mkLink "agents/skills/codex-self-improvement";
    ".agents/skills/development-principles".source = mkLink "agents/skills/development-principles";
    ".agents/skills/empirical-prompt-tuning".source = mkLink "agents/skills/empirical-prompt-tuning";
    ".agents/skills/frontend-design".source = mkLink "agents/skills/frontend-design";
    ".agents/skills/grafana-cloud".source = mkLink "agents/skills/grafana-cloud";
    ".agents/skills/home-memo".source = mkLink "agents/skills/home-memo";
    ".agents/skills/hunk-review".source = mkLink "agents/skills/hunk-review";
    ".agents/skills/job-hunter".source = mkLink "agents/skills/job-hunter";
    ".agents/skills/knowledges".source = mkLink "agents/skills/knowledges";
    ".agents/skills/nix-dotfiles".source = mkLink "agents/skills/nix-dotfiles";
    ".agents/skills/show-image".source = mkLink "agents/skills/show-image";

    # Claude Code MCP のサーバー定義（source of truth）。
    # 注意: ~/.mcp.json は **project スコープ**で、CWD がホームのときだけ拾われる。
    # 全プロジェクトで効く user スコープは ~/.claude.json の top-level mcpServers
    # （Nix 管理外の可変ファイル）に登録する必要がある。新マシンや mcp.json 更新時は
    # 下記を再実行して user スコープへ反映する:
    #   cd ~ && for name in $(jq -r '.mcpServers | keys[]' ~/dotfiles/home-manager/mcp.json); do
    #     claude mcp add-json -s user "$name" "$(jq -c ".mcpServers[\"$name\"]" ~/dotfiles/home-manager/mcp.json)"
    #   done
    ".mcp.json".source = mkLink "mcp.json";

    # Codex（共有設定は /etc/codex/config.toml、ここは自動更新されるローカル状態のみ）
    ".codex/config.toml".source = mkLink "codex/state.toml";
    ".codex/agents".source = mkLink "codex/agents";
    ".codex/hooks.json".source = mkLink "codex/hooks.json";
    ".codex/AGENTS.md".source = mkLink "codex/AGENTS.md";

    # Herdr（設定と音源のみ管理。~/.config/herdr/ にはログ・ソケット等のランタイムファイルがあるため丸ごと symlink しない）
    ".config/herdr/config.toml".source = mkLink "herdr/config.toml";
    ".config/herdr/sounds".source = mkLink "herdr/sounds";
    # Claude Code / Codex の hooks から呼び、各エージェントの作業をサイドバーに出す
    ".config/herdr/agent-doing.py".source = mkLink "herdr/agent-doing.py";
    # エージェントの状態でペインの背景色を変える常駐スクリプト（下の launchd.agents で起動）
    ".config/herdr/agent-tint.py".source = mkLink "herdr/agent-tint.py";
    # Rex（キー設定のみ管理。~/.config/rex/ 丸ごとではなく init.lua だけをリンクする）
    ".config/rex/init.lua".source = mkLink "rex/init.lua";
    # エージェントの状態で Rex のペインの背景色を変える常駐スクリプト（下の launchd.agents で起動）
    ".config/rex/agent-tint.py".source = mkLink "rex/agent-tint.py";
  };

  programs.home-manager.enable = true;

  # herdr のエージェント状態（作業中=緑 / 停止=赤）をペインの背景色に出す常駐プロセス。
  # herdr が止まると終了し、KeepAlive で起動し直す。スクリプトを編集したら
  # `launchctl kickstart -k gui/$(id -u)/org.nix-community.home.herdr-agent-tint` で反映する。
  launchd.agents.herdr-agent-tint = {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.python3}/bin/python3"
        "${config.home.homeDirectory}/.config/herdr/agent-tint.py"
      ];
      KeepAlive = true;
      RunAtLoad = true;
    };
  };

  # 上の Rex 版。Rex のサーバーが止まると終了し、KeepAlive で起動し直す。スクリプトを編集したら
  # `launchctl kickstart -k gui/$(id -u)/org.nix-community.home.rex-agent-tint` で反映する。
  launchd.agents.rex-agent-tint = {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.python3}/bin/python3"
        "${config.home.homeDirectory}/.config/rex/agent-tint.py"
      ];
      KeepAlive = true;
      RunAtLoad = true;
    };
  };

  # dotfiles 同梱の git hook（共有設定へのローカル状態混入を止める）を有効にする。
  home.activation.dotfilesGitHooks = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -d "$HOME/dotfiles/.git" ]; then
      run ${pkgs.git}/bin/git -C "$HOME/dotfiles" config core.hooksPath .githooks
    fi
  '';

  # Hunk の SKILL.md を Claude Code / Agent Skills 対応クライアントから参照可能にする。
  # out-of-store symlink の参照先である dotfiles ツリー側へ、activation で Nix ストア内の
  # skill を指すシンボリックリンクを貼り直し、hunk のバージョンアップに追従する。
  # 生成される symlink は gitignore 済み。
  home.activation.linkHunkSkill = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "$HOME/dotfiles/home-manager/claude/skills"
    run mkdir -p "$HOME/dotfiles/home-manager/agents/skills"
    run ln -sfn "${hunkPkg}/skills/hunk-review" \
      "$HOME/dotfiles/home-manager/claude/skills/hunk-review"
    run ln -sfn "${hunkPkg}/skills/hunk-review" \
      "$HOME/dotfiles/home-manager/agents/skills/hunk-review"
  '';
}
