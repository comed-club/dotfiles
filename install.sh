#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Claude Code のインストール（公式推奨のネイティブインストーラ。自動更新される）
if ! command -v claude &>/dev/null && [ ! -x ~/.local/bin/claude ]; then
  echo "Installing Claude Code..."
  curl -fsSL https://claude.ai/install.sh | bash
fi

mkdir -p ~/.claude/bin

# ステータスラインスクリプトの配置
cp "$SCRIPT_DIR/statusline-command.sh" ~/.claude/statusline-command.sh
chmod +x ~/.claude/statusline-command.sh

# Codespaces使用量スクリプトの配置
for f in cs-usage-lib.sh cs-usage-refresh.sh cs-usage.sh; do
  cp "$SCRIPT_DIR/$f" ~/.claude/bin/"$f"
done
chmod +x ~/.claude/bin/cs-usage-refresh.sh ~/.claude/bin/cs-usage.sh

# cs-usage をPATHから叩けるようにする
if [ -d ~/.local/bin ] || mkdir -p ~/.local/bin 2>/dev/null; then
  ln -sf ~/.claude/bin/cs-usage.sh ~/.local/bin/cs-usage
fi

# グローバル settings.json を設定
SETTINGS=~/.claude/settings.json
if [ ! -f "$SETTINGS" ]; then
  echo '{}' > "$SETTINGS"
fi

tmp=$(mktemp)

# statusLine の設定（bash 経由で実行するよう修正）
if ! grep -q '"statusLine"' "$SETTINGS"; then
  jq '. + {"statusLine": {"type": "command", "command": "bash ~/.claude/statusline-command.sh"}}' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
fi

# デフォルトモデルを opus に設定
if ! grep -q '"model"' "$SETTINGS"; then
  jq '. + {"model": "opus"}' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
fi

# Codespaces使用量を初回取得（トークンがあれば。無ければ静かに何もしない）
if [ -n "${CODESPACES:-}" ]; then
  ~/.claude/bin/cs-usage-refresh.sh >/dev/null 2>&1 &
fi

echo "Claude Code 設定を適用しました。"
