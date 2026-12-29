#!/bin/sh
# knowledges の保存手順は一度同期を見送ると後続も止まり続けるので、溜まった時点で利用者に見せる。
msg=""
for nb in home work; do
  d="$HOME/.kb/$nb"
  [ -e "$d/.git" ] || continue
  dirty=$(git -C "$d" status --porcelain --untracked-files=all -- '*.md' 2>/dev/null | wc -l | tr -d ' ')
  ahead=$(git -C "$d" rev-list --count '@{u}..HEAD' 2>/dev/null || echo 0)
  [ "$dirty" -gt 0 ] || [ "$ahead" -gt 0 ] || continue
  msg="$msg$nb は未コミット $dirty 件、未プッシュ $ahead コミット。"
done
[ -n "$msg" ] || exit 0
jq -n --arg m "kb に GitHub へ送っていないノートがあります。$msg" '{systemMessage: $m}'
