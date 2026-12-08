#!/usr/bin/env python3
"""Rex のエージェント状態に合わせて、ペインの背景色を変える常駐プロセス（launchd から起動）。

herdr/agent-tint.py の Rex 版。作業中は緑、止まった（完了・許可待ち・エラー）のにまだ見ていないペインは赤。
状態は Rex が各ペインに持つ program_status（Claude Code などが OSC 7501 で報告する）を読む。
「見たか」は Rex アプリ自身の既読記録（defaults の Workspace.programActivitySeen.receipts）で判定するので、
Rex の未読表示と同じタイミングで赤が消える。色はペインの tty に OSC 11 を書いて変える。
毎秒 `rex do` で全セッションのペインを読み、Rex が止まっていれば例外で終了して launchd（KeepAlive）が起動し直す。
"""

import datetime as dt
import functools
import json
import os
import plistlib
import signal
import subprocess
import sys
import time

# Dragon の背景 #181616 から一目で分かり、文字も読める濃さ（herdr 版と同じ）。
COLORS = {"working": "#2A5232", "stopped": "#5A2328"}
STOPPED = ("done", "blocked", "error")  # idle は何も起きていないので色を付けない
POLL = 1.0  # 状態を読む間隔（秒）
HOLD = 1.5  # working から外れても、状態の一瞬の揺れで点滅しないようにこの秒数だけ待つ
UNKNOWN = "?"  # 起動直後のペイン。前のプロセスが付けた色が残っているかもしれないので必ず書き直す
REX = os.path.expanduser(
    "~/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
)
# 全セッションのターミナルペインについて、状態の記録と前面プロセスの pid を返す。
# 他セッションのペインは attach しないと読めない（stream is not attached to session）。
COLLECT = """
local out = {}
for _, s in ipairs(rex.call("session.list").sessions) do
  rex.call("session.attach", { session_id = s.session_id })
  local list = rex.call("session.list_blocks", { session_id = s.session_id })
  for _, b in ipairs(list and list.blocks or {}) do
    if b.creator_name == "com.superlogical.terminal" then
      local args = { session_id = s.session_id, block_id = b.block_id }
      local st = rex.block.call("com.superlogical.terminal", "program_status", args)
      local pr = rex.block.call("com.superlogical.terminal", "process", args)
      out[#out + 1] = { block = b.block_id, records = st and st.records or {},
                        pid = pr and pr.foreground and pr.foreground.pid or nil }
    end
  end
end
return out
"""


def snapshot() -> list:
    # --autostart=false: Rex を使っていないときに毎秒のポーリングでサーバーを起動しない。
    r = subprocess.run([REX, "--autostart=false", "do", "-", "--json"], input=COLLECT,
                       capture_output=True, text=True, timeout=10, check=True)
    return json.loads(r.stdout) or []  # ペインが1つもないと Lua の空テーブルが {} で返る


def utc(stamp: str) -> dt.datetime:
    """RFC 3339 を、既読記録と同じ「秒で切った UTC の naive datetime」にする。"""
    return dt.datetime.fromisoformat(stamp).astimezone(dt.timezone.utc).replace(tzinfo=None, microsecond=0)


def receipts() -> dict:
    """{(block_id, record_id): 最後に見た状態の時刻}。Rex アプリの既読記録を読む。"""
    # ponytail: Rex の非公開の保存形式に依存。形が変わると全部「未読」になり赤が消えなくなるので、そのときは見直す。
    raw = subprocess.run(["defaults", "export", "com.superlogical.rex", "-"], capture_output=True, check=True).stdout
    out: dict = {}
    for r in plistlib.loads(raw).get("Workspace.programActivitySeen", {}).get("receipts", []):
        k = (r.get("block"), r.get("record", ""))
        out[k] = max(out.get(k, r["date"]), r["date"])
    return out


def want(block: dict, seen) -> str | None:
    """ペインに付けたい色のキー。None は元の色。seen は receipts() を返す関数（必要な周回だけ呼ぶ）。"""
    records = block.get("records") or []
    if not records:
        return None
    if any(r.get("state") == "working" for r in records):
        return "working"
    last = max(records, key=lambda r: utc(r["updated_at"]))
    if last.get("state") not in STOPPED:
        return None
    got = seen().get((block["block"], last.get("id", "")))
    return None if got and got >= utc(last["updated_at"]) else "stopped"


def due(shown: dict, target: dict, since: dict, now: float) -> dict:
    """今ペインに書くべき色を返す。一度も色を付けていないペインにはリセットを書かない。"""
    out = {}
    for p, t in target.items():
        if t == shown.get(p):
            continue
        if shown.get(p) == "working" and now - since[p] < HOLD:
            continue
        out[p] = t
    return out


def find_tty(pid: int | None) -> str | None:
    if not pid:
        return None
    tty = subprocess.run(["ps", "-o", "tty=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    if not tty or tty.startswith("?"):
        return None
    return tty if tty.startswith("/") else "/dev/" + tty


def paint(path: str, key: str | None) -> None:
    seq = f"\033]11;{COLORS[key]}\007" if key else "\033]111\007"
    # launchd 配下なので制御端末を奪わないよう O_NOCTTY、^S で止まったペインで固まらないよう O_NONBLOCK。
    fd = os.open(path, os.O_WRONLY | os.O_NOCTTY | os.O_NONBLOCK)
    try:
        os.write(fd, seq.encode())
    finally:
        os.close(fd)


def main() -> None:
    shown: dict = {}  # 実際に書けた色
    target: dict = {}
    since: dict = {}
    ttys: dict = {}
    pids: dict = {}
    first = True

    def tint(p: str, key: str | None) -> None:
        try:
            ttys[p] = ttys.get(p) or find_tty(pids.get(p))
            if not ttys[p]:
                raise OSError(f"{p} の tty が見つからない")
            paint(ttys[p], key)
        except OSError:
            ttys.pop(p, None)  # 次は tty を引き直す
            raise

    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))  # finally で色を戻してから終わる
    try:
        while True:
            blocks = snapshot()
            seen = functools.cache(receipts)  # 赤の候補がある周回だけ、1回だけ読む
            panes = {b["block"]: want(b, seen) for b in blocks}
            pids.update({b["block"]: b.get("pid") for b in blocks})
            now = time.monotonic()
            for p in list(target):
                if p not in panes:  # 閉じたペイン
                    for d in (shown, target, since, ttys, pids):
                        d.pop(p, None)
            for p, t in panes.items():
                if first:
                    shown[p] = UNKNOWN
                if target.get(p, UNKNOWN) != t:
                    target[p], since[p] = t, now
            first = False
            for p, key in due(shown, target, since, now).items():
                try:
                    tint(p, key)
                except OSError:
                    continue  # 書けるまで次の周回でやり直す（ペインが閉じれば止む）
                shown[p] = key
            time.sleep(POLL)
    finally:
        # launchctl での停止や設定から外したときに、付けた色を残さない。
        for p, key in shown.items():
            if key in COLORS:
                try:
                    tint(p, None)
                except OSError:
                    pass


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        t0 = "2026-12-08T10:00:00.5+09:00"
        receipt = {("b", ""): dt.datetime(2026, 12, 8, 1, 0, 0)}

        def b(*states: str, stamp: str = t0) -> dict:
            return {"block": "b", "records": [{"state": s, "updated_at": stamp} for s in states]}

        def seen() -> dict:
            return receipt

        def unseen() -> dict:
            return {}

        assert want({"block": "b", "records": []}, unseen) is None  # エージェントのいないペイン
        assert want(b("working"), unseen) == "working"
        assert want(b("done", "working"), unseen) == "working"  # 子の記録が1つでも作業中なら緑
        assert want(b("done"), unseen) == "stopped"
        assert want(b("blocked"), unseen) == "stopped"
        assert want(b("done"), seen) is None  # 見た（既読の時刻は秒で切られている）
        assert want(b("done", stamp="2026-12-08T10:00:05+09:00"), seen) == "stopped"  # 見た後の新しい停止はまた赤
        assert want(b("idle"), unseen) is None
        assert want(b("mystery"), unseen) is None  # 知らない状態は idle 扱い
        shown, since = {"a": "working"}, {"a": 10.0, "b": 10.0, "c": 10.0}
        target = {"a": "stopped", "b": None, "c": "working"}
        assert due(shown, target, since, 10.5) == {"c": "working"}  # 揺れの間は赤にしない、素のシェルには書かない
        assert due(shown, target, since, 12.0) == {"a": "stopped", "c": "working"}
        assert due({"a": "stopped"}, {"a": None}, {"a": 10.0}, 10.0) == {"a": None}  # エージェント終了で即リセット
        assert due({"a": UNKNOWN}, {"a": None}, {"a": 10.0}, 10.0) == {"a": None}  # 起動直後は残った色を消す
        assert isinstance(receipts(), dict)
        print("ok")
        sys.exit(0)
    main()
