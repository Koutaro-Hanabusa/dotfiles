---
name: verify
description: この dotfiles の変更を適用・コミットする前に、隔離ビルドで現在の環境との差とリンク切れを確認する。`.nix`、`flake.lock`、Home Manager がリンクするファイルの追加・削除・移動をしたときに使う。リンク先ファイルの本文だけの編集には使わない。
---

# Verify

コミットする内容だけをビルドし、現在の環境との差が依頼した変更だけであることを確かめる。作業ツリーには `flake.lock` の更新など未適用の変更が残っていることがあり、そのままビルドや switch をすると一緒に適用されるため、ステージした内容を別の場所へ書き出して使う。

1. 依頼された変更だけをステージし、`git diff --cached` で確認する。
2. 書き出してビルドする。macOS の `/var` はシンボリックリンクで `path:` が受け付けないため、実パスに直す。Bash の `timeout` を超えそうならバックグラウンドで実行する。

   ```sh
   dir=$(readlink -f "$(mktemp -d)") && git checkout-index -a --prefix="$dir/" && cd "$dir" \
     && home-manager build --flake "path:$dir"
   ```

3. ビルドが成功したら、同じディレクトリで現在の環境と比べる。

   ```sh
   cur=$(readlink -f ~/.local/state/nix/profiles/home-manager)
   nix store diff-closures "$cur" ./result                # パッケージの増減と版の変化
   diff "$cur/activate" result/activate                   # activation の変化
   diff <(cd "$cur/home-files/" && find . -type l | sort) \
        <(cd result/home-files/ && find . -type l | sort)  # リンクの増減
   find result/home-files/ -type l ! -exec test -e {} \; -print  # リンク切れ
   ```

   リンクの多くは `~/dotfiles` の作業ツリーを指すので、リンク切れの検査は作業ツリーの現状に対する結果になる。

4. 依頼と関係ない差やリンク切れがあれば、適用せずユーザーに伝える。なければ `home-manager switch --flake "path:$dir"` で適用する。
5. 適用後、変えたリンクの実体を `readlink -f` で確かめる。ビルドの成否、環境との差、確認できなかったことを報告する。
