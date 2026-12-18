#!/bin/bash
set -euo pipefail

repo_dir=$(cd "$(dirname "$0")" && pwd -P)
backup_dir="$repo_dir/skills"
cc_dir="$HOME/.cc-switch"
agents_dir="$HOME/.agents"

# 先读齐本机数据，再更新仓库中的快照。
snapshot=$(mktemp -d)
trap 'rm -rf "$snapshot"' EXIT
mkdir "$snapshot/cc-switch" "$snapshot/agents"
rsync -a --exclude=.git --exclude=.DS_Store "$cc_dir/skills/" "$snapshot/cc-switch/"
rsync -a --exclude=.git --exclude=.DS_Store "$agents_dir/skills/" "$snapshot/agents/"
cp "$agents_dir/.skill-lock.json" "$snapshot/agents-lock.json"
sqlite3 -readonly -json "$cc_dir/cc-switch.db" \
  'SELECT directory, repo_owner, repo_name, repo_branch FROM skills ORDER BY directory' \
  > "$snapshot/sources.json"
if [[ ! -s "$snapshot/sources.json" ]]; then
  echo '[]' > "$snapshot/sources.json"
fi

# 覆盖前按顶层 skill 计数，避免把工具重置误当作批量卸载。
python3 - "$snapshot" "$backup_dir" <<'PY'
import json
import sys
from pathlib import Path

snapshot = Path(sys.argv[1])
backup = Path(sys.argv[2])
for skill in json.loads((snapshot / "sources.json").read_text()):
    directory = skill["directory"]
    if not (snapshot / "cc-switch" / directory / "SKILL.md").is_file():
        sys.exit(f"CC Switch 已登记 {directory}，安装目录缺少 SKILL.md。已保留原备份。")

for group in ("cc-switch", "agents"):
    old = {p.parent.name for p in (backup / group).glob("*/SKILL.md")}
    new = {p.parent.name for p in (snapshot / group).glob("*/SKILL.md")}
    if old and not new:
        sys.exit(f"{group} 安装目录已空，已停止备份。请先检查安装位置或恢复 skills。")
    removed = old - new
    if removed and (len(removed) >= 5 or len(removed) * 2 >= len(old)):
        print(f"{group} 将删除 {len(removed)} 个 skill：{', '.join(sorted(removed))}", file=sys.stderr)
        (snapshot / "bulk-delete").touch()
PY

# dotpull 和其他维护命令只更新仓库，不能代表本机已安装该版本。
git_dir=$(git -C "$repo_dir" rev-parse --absolute-git-dir)
marker="$git_dir/dotfiles-skills-tree"
tree=$(git -C "$repo_dir" rev-parse --verify -q HEAD:skills || true)
sources=("$snapshot/cc-switch" "$snapshot/agents" "$snapshot/agents-lock.json" "$snapshot/sources.json")
if [[ -n "$tree" && ( ! -f "$marker" || "$(cat "$marker")" != "$tree" ) ]]; then
  # Git 检出和 SQLite 导出都会改变时间戳，只忽略纯时间变化。
  changes=$(rsync -rcnipl --delete "${sources[@]}" "$backup_dir/" |
    awk '$1 !~ /^[.][fdL][.][.][tT][.]+$/')
  if [[ -n "$changes" ]]; then
    echo "首次核对或仓库中的技能备份已更新。以下是本机覆盖仓库时的变化：" >&2
    echo "$changes" >&2
    touch "$snapshot/review"
  fi
fi
if [[ -f "$snapshot/review" || -f "$snapshot/bulk-delete" ]]; then
  read -r -p "确认以本机安装目录为准更新备份？[y/N] " answer && [[ "$answer" == [yY] ]] || {
    echo "已取消。请核对仓库和本机的版本后重试。" >&2
    exit 1
  }
fi

# 下载目录清理后仍保留已归档的版本。归档和安装目录分别同步。
shopt -s nullglob
archives=("$HOME"/Downloads/wechatide-skill-*.zip)
mkdir -p "$backup_dir/archives"
if (( ${#archives[@]} )); then
  rsync -ac "${archives[@]}" "$backup_dir/archives/"
fi

rsync -ac --delete "${sources[@]}" "$backup_dir/"
if [[ -n "$tree" ]]; then
  echo "$tree" > "$marker"
fi
echo "Skills 本地备份已更新至 $backup_dir"
