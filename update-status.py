#!/usr/bin/env python3
"""Muse 更新桌面宠物状态的小工具。

把状态写到 Mac 上的 ~/Library/Application Support/SamoyedPet/status.json，
宠物（Swift 版）每 2 秒重读一次，桌面上立刻能看到。

用法（在 Mac 上）：
  python3 update-status.py --task "整理项目资料" --status running --detail "正在检查文件"
  python3 update-status.py --task "（暂无任务）" --status idle
"""
import argparse
import json
import os
import sys
from datetime import datetime, timezone

STATUS_PATH = os.path.expanduser(
    "~/Library/Application Support/SamoyedPet/status.json"
)


def main() -> int:
    p = argparse.ArgumentParser(description="更新 SamoyedPet 状态文件")
    p.add_argument("--task", default=None, help="当前任务")
    p.add_argument("--status", default=None,
                   choices=["idle", "running", "waiting", "done"],
                   help="idle / running / waiting / done")
    p.add_argument("--detail", default=None, help="进展说明，例如正在跟 ChatGPT 对话")
    args = p.parse_args()

    status = {}
    if os.path.exists(STATUS_PATH):
        try:
            with open(STATUS_PATH, encoding="utf-8") as f:
                status = json.load(f)
        except (OSError, ValueError):
            status = {}

    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    status["last_activity"] = now
    if args.task is not None:
        status["current_task"] = args.task
    if args.status is not None:
        status["status"] = args.status
    if args.detail is not None:
        status["detail"] = args.detail
    # 额度不再写入：旧的 quota_* 字段如果存在，一并清理掉
    for key in ("quota_snapshot", "quota_checked_at", "quota_source"):
        status.pop(key, None)

    os.makedirs(os.path.dirname(STATUS_PATH), exist_ok=True)
    with open(STATUS_PATH, "w", encoding="utf-8") as f:
        json.dump(status, f, ensure_ascii=False, indent=2)
    print(f"已写入 {STATUS_PATH}")
    print(json.dumps(status, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
