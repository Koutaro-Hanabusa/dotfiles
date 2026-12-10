{ pkgs, ... }:

{
  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    shellAliases = {
      # モダンCLIツールのエイリアス
      cat = "bat";
      ls = "eza --icons --git";
      ll = "eza -la --icons --git";
      la = "eza -a --icons --git";
      tree = "eza --tree --icons";
      grep = "rg";

    };

    sessionVariables = {
      # Git prompt 表示設定
      GIT_PS1_SHOWDIRTYSTATE = "1";
      GIT_PS1_SHOWUNTRACKEDFILES = "1";
      GIT_PS1_SHOWSTASHSTATE = "1";

    };

    profileExtra = ''
      # Homebrew（旧 ~/.zprofile から移植。home-manager が .zprofile を生成するように
      # なった際に -b backup で退避されたため、ここで管理する）
      eval "$(/opt/homebrew/bin/brew shellenv)"
    '';

    envExtra = ''
      # zoxide doctor の誤検知警告を抑止
      # （home-manager は zoxide 初期化を zshrc 先頭に置くが、その後 direnv 等の
      #  chpwd フックが登録されるため「最後に初期化しろ」と毎回警告が出る。zoxide
      #  自体は正常動作しており機能影響はないため、公式の抑止フラグで黙らせる）
      export _ZO_DOCTOR=0

      # Claude Code は Nix (nix-claude-code overlay) 管理に移行済み。
      # 実バイナリは ~/.nix-profile/bin/claude、ラッパーは下の claude() 関数を参照。
      export PATH="$HOME/.local/bin:$PATH"
      # nix-claude-code の makeWrapper でも設定済みだが、shell 直起動の互換のため残す
      export DISABLE_AUTOUPDATER="1"
      # miseのshimsをPATHに追加（Claude Code等の非インタラクティブ環境用）
      export PATH="$HOME/.local/share/mise/shims:$PATH"
      # node_modules/.bin をPATHに追加（npxなしでローカルCLIを実行可能に）
      export PATH="./node_modules/.bin:$PATH"
      # ~/bin（waza 等の手動インストールバイナリ）
      export PATH="$HOME/bin:$PATH"
    '';

    initContent = ''
      # mise - ランタイムバージョン管理（node, python, go等）
      eval "$(mise activate zsh)"

      # Go バイナリへのパス
      export PATH="$HOME/go/bin:$PATH"

      # Vite+ (vp): PATH + vp関数ラッパー + zsh補完
      # Claude / Codex は Nix 管理に移行済みだが、vp 自体（Node ランタイム管理等）は残す。
      # 下記の関数ラッパーで ~/.vite-plus/bin/{claude,codex} shim をバイパスする。
      [ -f "$HOME/.vite-plus/env" ] && . "$HOME/.vite-plus/env"

      # `claude` は現在の Home Manager profile 経由で実行する（vp shim をバイパス、MCP 定義を明示読み込み）
      claude() {
        command "$HOME/.nix-profile/bin/claude" --mcp-config ~/.mcp.json "$@"
      }

      # `codex` も同様に現在の Home Manager profile 経由で実行する（vp shim をバイパス）
      codex() {
        command "$HOME/.nix-profile/bin/codex" "$@"
      }

      # `hunk diff`（ターゲットなし）は unstaged のみ表示で、git add した変更が
      # 差分から消えてしまう。HEAD 比較なら staged + unstaged の両方が見えるので、
      # ターゲット未指定かつ --staged/--cached でない場合だけ HEAD を自動挿入する。
      hunk() {
        if [[ "$1" == "diff" ]]; then
          shift
          local arg skip_value=0 has_target=0
          for arg in "$@"; do
            if (( skip_value )); then
              skip_value=0
              continue
            fi
            [[ "$arg" == "--" ]] && break
            [[ "$arg" == "--staged" || "$arg" == "--cached" ]] && has_target=1 && break
            # 値を取るオプションの値を比較対象と誤認しないようスキップ
            if [[ "$arg" == "--mode" || "$arg" == "--theme" || "$arg" == "--agent-context" ]]; then
              skip_value=1
              continue
            fi
            [[ "$arg" != -* ]] && has_target=1 && break
          done
          if (( has_target )); then
            command hunk diff "$@"
          else
            command hunk diff HEAD "$@"
          fi
        else
          command hunk "$@"
        fi
      }

      _open_rex_editor_split() {
        # 注意: interactive / -t チェックは入れない。
        # nvim() から `$()` 経由で呼ばれた subshell は非インタラクティブかつ stdout がパイプ
        # なので、それらを条件にすると split が絶対に生えない。
        # REX_BLOCK は Rex のペイン内でしか set されないので、これだけで判定に十分。
        [[ -n "''${REX_BLOCK:-}" ]] || return 0
        command -v rex >/dev/null 2>&1 || return 0
        command -v jq >/dev/null 2>&1 || return 0

        # 自分のペインの右に 30% 幅の shell を、フォーカスを奪わずに開く。
        local split_output
        split_output=$(command rex split -b "$REX_BLOCK" --ratio 30 --cwd "$PWD" --focus=false --json 2>/dev/null) || return 0
        printf '%s' "$split_output" | command jq -r '.block_ids[0] // empty' 2>/dev/null
      }

      nvim() {
        case " $* " in
          *" --headless "*|*" --version "*|*" --help "*|*" -v "*|*" -h "*)
            command nvim "$@"
            ;;
          *)
            local rex_editor_split_block_id
            rex_editor_split_block_id=$(_open_rex_editor_split)
            command nvim "$@"
            local nvim_status=$?
            if [[ -n "$rex_editor_split_block_id" ]]; then
              command rex block close "$rex_editor_split_block_id" >/dev/null 2>&1 || true
            fi
            return $nvim_status
            ;;
        esac
      }

      vim() {
        nvim "$@"
      }

      # プロンプト表示時に現在ブランチの PR 番号を Rex のペインのラベルへ非同期反映する。
      # rex-pr-label 側でペインごとに1分キャッシュするため、
      # 通常のプロンプト表示を GitHub API 待ちでブロックしない。
      _rex_refresh_pr_label() {
        [[ -n "''${REX_BLOCK:-}" ]] || return 0
        command -v rex-pr-label >/dev/null 2>&1 || return 0
        command rex-pr-label >/dev/null 2>&1 &!
      }
      autoload -Uz add-zsh-hook
      add-zsh-hook precmd _rex_refresh_pr_label

      # Git公式のgit-prompt.shを使用してブランチ名を表示（Nix管理のgitパッケージから読み込み）
      source ${pkgs.git}/share/git/contrib/completion/git-prompt.sh

      setopt PROMPT_SUBST
      PROMPT='%n@%m %F{blue}%~%f %F{208}$(__git_ps1 "(%s)")%f%# '

      # ローカル環境固有のシークレット（GRAFANA_CLOUD_API_KEY, GRAFANA_*_URL/USER等）
      [ -f ~/.zsh_secrets ] && source ~/.zsh_secrets

      # AWSログイン & SSHトンネリング（i, o エイリアス）
      [ -f ~/.zsh_tunneling ] && source ~/.zsh_tunneling

      # ghq + fzf: リポジトリ選択してcd（Ctrl+Gで起動）
      ghq-fzf() {
        local repo
        repo=$(ghq list -p | fzf --preview "eza --icons --git -la {}")
        if [[ -n "$repo" ]]; then
          cd "$repo"
          zle accept-line
        else
          zle reset-prompt
        fi
      }
      zle -N ghq-fzf
      bindkey '^G' ghq-fzf

      # fzf でブランチをファジー検索して切り替え
      gco() {
        local branch
        branch=$(command git branch --format='%(refname:short)' | fzf --query="$1" --select-1 --exit-0)
        if [[ -n "$branch" ]]; then
          git switch "$branch"
        fi
      }

      # ブランチ名規約チェック（checkout -b / switch -c 時に自動警告）
      git() {
        command git "$@"
        local exit_code=$?
        if [[ $exit_code -eq 0 && \
              (("$1" == "checkout" && " $* " == *" -b "*) || \
               ("$1" == "switch" && " $* " == *" -c "*)) ]]; then
          local branch
          branch=$(command git symbolic-ref --short HEAD 2>/dev/null)
          local pattern='^(feature|fix|hotfix|release|chore|refactor|docs|test|ci|perf|build)/[0-9]+-[a-z0-9-]+$'
          if [[ -n "$branch" && ! "$branch" =~ $pattern ]]; then
            print -P "\n%F{yellow}⚠️  ブランチ名が推奨パターンに沿っていません: %F{red}$branch%f"
            print -P "   %F{white}推奨: %F{green}<type>/<TICKET番号>-<short-summary>%f"
            print -P "   %F{white}例:   %F{green}feature/55-add-login-page%f"
          fi
        fi
        return $exit_code
      }

      # タイポ修正（遅延ロード: 初回呼び出し時にのみ読み込み）
      fuck() {
        unfunction fuck
        eval $(thefuck --alias)
        fuck "$@"
      }

      # Docker Desktop のバックエンドがハングしたときに 1 回で起こし直す。
      # 旧プロセスが残ったまま起動すると broken pipe で落ちるので、全滅を待ってから start する。
      # 原因調査用に、殺す前のスタックを ~/Library/Logs/docker-hang/ に残す。
      docker-revive() {
        local d=~/Library/Logs/docker-hang/$(date +%Y%m%d-%H%M%S) p i
        local -a pids
        mkdir -p $d
        for p in $(pgrep -f 'Docker.app/Contents/MacOS/com.docker.(backend|virtualization)'); do
          sample $p 3 -file $d/$p.txt >/dev/null 2>&1 &
          pids+=($!)
        done
        (( $#pids )) && wait $pids
        rmdir $d 2>/dev/null
        docker desktop stop --timeout 20 >/dev/null 2>&1
        pkill -9 -f /Applications/Docker.app/
        for i in {1..30}; do pgrep -qf /Applications/Docker.app/ || break; sleep 1; done
        if pgrep -qf /Applications/Docker.app/; then
          echo "docker-revive: 旧プロセスが終了しないため起動を中止した" >&2
          pgrep -lf /Applications/Docker.app/ >&2
          return 1
        fi
        docker desktop start --timeout 180 && docker info --format 'Docker {{.ServerVersion}} OK'
      }

      # ── ナレッジ（kb: 自作の Rust 製ナレッジ CLI） ──

      # ナレッジを fzf でブラウズして閲覧。`kb open` が fzf + glow を内包する。
      # 引数はノートブック名（nbo home / nbo work）またはフリーテキストの初期クエリ。
      nbo() {
        case "$1" in
          home|work) kb open --notebook "$1" ;;
          "")        kb open ;;
          *)         kb open "$1" ;;
        esac
      }

    '';
  };
}
