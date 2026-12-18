#!/usr/bin/env bash
# 新 Mac 初始化脚本:克隆本仓库后,在 ~/dotfiles 里跑 bash bootstrap.sh
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"

echo "==> 1. 安装 Homebrew(如未安装)"
if ! command -v brew >/dev/null; then
  if [[ ! -x /opt/homebrew/bin/brew && ! -x /usr/local/bin/brew ]]; then
    installer=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)
    /bin/bash -c "$installer"
  fi
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  else
    echo "找不到 brew，请完成 Homebrew 安装后重试。" >&2
    exit 1
  fi
fi

brew_prefix=$(brew --prefix)
for dir in "$brew_prefix" "$brew_prefix/Cellar" "$brew_prefix/Library"; do
  if [[ -d "$dir" && ! -w "$dir" ]]; then
    echo "无法写入 ${dir}。请运行 brew doctor，核对该目录的权限后重试。" >&2
    exit 1
  fi
done

echo "==> 2. 信任 Brewfile 用到的第三方 tap"
# 第三方 tap 默认不受信任,会导致里面的软件(如 ghost-complete)被静默忽略
sed -nE 's/^tap "([^"]+)".*/\1/p' "$DIR/Brewfile" | while read -r t; do
  brew trust "$t" 2>/dev/null && echo "    trusted: $t" || true
done

echo "==> 3. 用 Brewfile 安装全部软件(保证不漏)"
bundle_ok=true
if ! brew bundle --file="$DIR/Brewfile"; then
  bundle_ok=false
  echo "    部分软件安装失败，将继续链接已有配置。" >&2
fi

echo "==> 4. 安装 oh-my-zsh(如未安装)"
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  if ! installer=$(curl -fsSL --connect-timeout 10 --max-time 30 https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh); then
    echo "    无法连接 GitHub 下载 oh-my-zsh。请先确认代理可用(可用 scutil --proxy 查看端口，再 export https_proxy=http://127.0.0.1:端口)后重试。" >&2
    exit 1
  fi
  KEEP_ZSHRC=yes sh -c "$installer" "" --unattended
fi

echo "==> 5. 克隆外部 zsh 插件"
ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
clone_plugin() {
  local name="$1" url="$2"
  [ -d "$ZSH_CUSTOM/plugins/$name" ] || git clone --depth=1 "$url" "$ZSH_CUSTOM/plugins/$name"
}
clone_plugin fast-syntax-highlighting    https://github.com/zdharma-continuum/fast-syntax-highlighting
clone_plugin zsh-autosuggestions         https://github.com/zsh-users/zsh-autosuggestions
clone_plugin zsh-history-substring-search https://github.com/zsh-users/zsh-history-substring-search

echo "==> 6. 确保默认 shell 是 zsh"
ZSH_PATH="$(command -v zsh)"
if [ "$(dscl . -read /Users/$(whoami) UserShell 2>/dev/null | awk '{print $2}')" != "$ZSH_PATH" ]; then
  echo "    切换默认 shell 为 zsh(可能需要输入密码)..."
  grep -q "$ZSH_PATH" /etc/shells || echo "$ZSH_PATH" | sudo tee -a /etc/shells >/dev/null
  chsh -s "$ZSH_PATH"
else
  echo "    已是 zsh,跳过"
fi

echo "==> 7. 清理冲突的默认文件,再用 stow 链接配置"
command -v stow >/dev/null || brew install stow
TS="$(date +%Y%m%d-%H%M%S)"
backup_if_real_file() {
  local f="$HOME/$1"
  # Stow 可能链接整个父目录，不能透过链接移动仓库原件。
  local parent="${f%/*}"
  while [[ "$parent" != "$HOME" ]]; do
    [[ ! -L "$parent" ]] || return 0
    parent="${parent%/*}"
  done
  if [[ -f "$f" && ! -L "$f" ]]; then
    echo "    备份挡路文件 $1 -> $1.bak-$TS"
    mv "$f" "$f.bak-$TS"
  fi
}
backup_if_real_file .zshrc
backup_if_real_file .zprofile
backup_if_real_file .aliases
backup_if_real_file .proxyrc
backup_if_real_file .dotfiles-helpers
backup_if_real_file .config/starship.toml
backup_if_real_file .config/snapzy/config.toml

cd "$DIR/mac"
stow -t ~ zsh starship snapzy

if [[ $bundle_ok == false ]]; then
  echo "配置已链接，软件安装不完整。请重试 brew bundle --file=\"$DIR/Brewfile\"" >&2
  exit 1
fi
echo "✅ 完成!重启终端(以及 Snapzy)即可生效。"
