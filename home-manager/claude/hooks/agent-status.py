#!/usr/bin/env python3
"""Claude Code / Codex の hooks から呼ばれ、エージェントの状態を Rex に伝える。

Rex の Program Status Protocol（OSC 7501）をエージェントの端末へ書く。Rex はこれを
タブの作業中スピナー・許可待ち表示・セッション一覧の印・macOS 通知に使う。
メインは root レコード、サブエージェントは id=sub/<agent_id> の子レコードに出す。
hooks は制御端末を持たないので、親プロセスを辿ってエージェントの tty に直接書く。
使い方: agent-status.py [claude|codex]  （標準入力に hook の JSON）
"""

import base64
import json
import os
import re
import subprocess
import sys

KEYS = ("description", "file_path", "path", "pattern", "query", "url", "command", "cmd", "prompt", "skill")
SOUND = os.path.expanduser("~/.config/herdr/sounds/notification.mp3")


def summarize(tool: str, args: object) -> str:
    """ツール名と、何をしているか一番伝わる引数1つ。Bash は command より description を優先。"""
    if not isinstance(args, dict):
        return tool
    for key in KEYS:
        v = args.get(key)
        if isinstance(v, list):
            v = " ".join(map(str, v))
        if isinstance(v, str) and v.strip():
            v = " ".join(v.split())
            if "/" in v and " " not in v:
                v = v.rstrip("/").rsplit("/", 1)[-1]  # パスはファイル名だけ
            return f"{tool} {v}"[:80]
    return tool


def osc(state: str, app: str, msg: str = "", rid: str = "", title: str = "", kind: str = "") -> str:
    b64 = lambda s: base64.b64encode(s.encode()).decode()
    pairs = [f"state={state}", f"app={app}"]
    if rid:
        pairs.append(f"id={rid}")
    if kind:
        pairs.append(f"kind={kind}")
    if title:
        pairs.append(f"title={b64(title[:60])}")
    if msg:
        pairs.append(f"msg={b64(msg[:200])}")
    return f"\033]7501;{':'.join(pairs)}\033\\"


def reports(e: dict, app: str) -> tuple[list[str], bool]:
    """フック1回分を OSC 7501 の列と「音を鳴らすか」にする。"""
    event = e.get("hook_event_name")
    agent = e.get("agent_id")
    # Codex の agent_id は ":" などを含みうるので、id に使える文字だけ残す
    rid = "sub/" + re.sub(r"[^A-Za-z0-9_.+-]", "_", agent)[:32] if agent else ""
    if event in ("PreToolUse", "PostToolUse"):
        doing = summarize(str(e.get("tool_name") or "?"), e.get("tool_input"))
        return [osc("working", app, doing, rid, str(e.get("agent_type") or "") if rid else "")], False
    if event == "UserPromptSubmit":
        return [osc("working", app)], False
    if event == "SubagentStop":
        return ([osc("clear", app, rid=rid)] if rid else []), False
    if event == "Notification" and e.get("notification_type") == "permission_prompt":
        return [osc("blocked", app, str(e.get("message") or "許可が必要です"), kind="permission")], True
    if event == "Stop" and not rid:
        if e.get("stop_hook_active"):
            return [], False
        # 残ったサブエージェントの行ごと消してから完了を出す
        return [osc("clear", app), osc("done", app, "作業が完了しました")], True
    return [], False


def agent_tty() -> str | None:
    pid = os.getppid()
    while pid > 1:
        out = subprocess.run(["ps", "-o", "ppid=,tty=", "-p", str(pid)], capture_output=True, text=True).stdout.split()
        if len(out) < 2:
            return None
        if out[1] not in ("??", "-"):
            return "/dev/" + out[1]
        pid = int(out[0])
    return None


def main() -> None:
    if not os.environ.get("REX_BLOCK"):
        return  # Rex の外で動いているエージェントには何もしない
    app = "codex" if sys.argv[1:2] == ["codex"] else "claude-code"
    seqs, sound = reports(json.load(sys.stdin), app)
    if not seqs:
        return
    tty = agent_tty()
    if tty:
        with open(tty, "w") as f:
            f.write("".join(seqs))
    if sound and os.path.exists(SOUND):
        subprocess.Popen(["afplay", SOUND], start_new_session=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        s, _ = reports({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": "x", "description": "Show status"}}, "claude-code")
        assert s == [osc("working", "claude-code", "Bash Show status")], s
        s, _ = reports({"hook_event_name": "PreToolUse", "agent_id": "a:1", "agent_type": "Explore", "tool_name": "Read", "tool_input": {"file_path": "/x/z.ts"}}, "codex")
        assert "id=sub/a_1" in s[0] and "state=working" in s[0], s
        s, snd = reports({"hook_event_name": "Notification", "notification_type": "permission_prompt", "message": "m"}, "claude-code")
        assert "state=blocked" in s[0] and "kind=permission" in s[0] and snd
        assert reports({"hook_event_name": "Notification", "notification_type": "idle_prompt"}, "claude-code") == ([], False)
        assert reports({"hook_event_name": "Stop", "stop_hook_active": True}, "claude-code") == ([], False)
        s, snd = reports({"hook_event_name": "Stop"}, "claude-code")
        assert s[0].startswith("\033]7501;state=clear") and "state=done" in s[1] and snd
        print("ok")
        sys.exit(0)
    try:
        main()
    except Exception:
        pass  # 表示用なのでエージェント本体の動作は止めない
