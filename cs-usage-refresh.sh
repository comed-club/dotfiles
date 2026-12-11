#!/usr/bin/env bash
# Codespaces使用量をAPIから取得し、statusline用キャッシュに書き出す。
# 出力形式: epoch<TAB>core_hours<TAB>gb_month<TAB>net<TAB>status<TAB>今日のcore_hours<TAB>今日のgb_month
# 「今日」は日本時間の今日。月間の値はGitHubの請求月（UTC）
set -uo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/cs-usage-lib.sh"

LOCK="${CS_CACHE}.lock"
mkdir -p "$(dirname "$CS_CACHE")"

# 多重起動の抑止（2分以上前のロックは残骸とみなす）
if [ -d "$LOCK" ]; then
  age=$(( $(date +%s) - $(stat -c %Y "$LOCK" 2>/dev/null || echo 0) ))
  [ "$age" -lt 120 ] && exit 0
  rmdir "$LOCK" 2>/dev/null
fi
mkdir "$LOCK" 2>/dev/null || exit 0
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

if ! cs_token >/dev/null; then
  printf '%s\t\t\t\tnotoken\n' "$(date +%s)" > "$CS_CACHE"
  exit 0
fi

BODY="$(cs_fetch $(cs_bill_ym))" || BODY=""
VALS="$(printf '%s' "$BODY" | jq -r "$CS_JQ" 2>/dev/null)"

# 日本時間の今日の分。UTCの1日0〜15時は、今日の始まりが前の請求月にかかるので前月分も読む
DAY_BODY="$BODY"
if [ "$(TZ=UTC date +%-d)" = 1 ] && [ "$(TZ=UTC date +%-H)" -lt 15 ]; then
  PREV="$(cs_fetch $(cs_bill_ym -d '-1 day'))" || PREV=""
  DAY_BODY="$(printf '%s\n%s' "$BODY" "$PREV" | jq -s '{usageItems: (map(.usageItems // []) | add)}' 2>/dev/null)"
fi
TODAY="$(date +%Y-%m-%d)"
DAY_VALS="$(printf '%s' "$DAY_BODY" | jq -r "$CS_DAILY_JQ" 2>/dev/null | awk -F'\t' -v t="$TODAY" -v OFS='\t' '$1==t{print $2,$3; f=1} END{if(!f) print 0,0}')"

if [ -n "$VALS" ]; then
  printf '%s\t%s\tok\t%s\n' "$(date +%s)" "$VALS" "$DAY_VALS" > "$CS_CACHE"
elif [ -f "$CS_CACHE" ]; then
  # 取得失敗。前回値は残しつつ status だけ err に落とす
  awk -F'\t' -v OFS='\t' '{$5="err"; print}' "$CS_CACHE" > "$CS_CACHE.tmp" && mv "$CS_CACHE.tmp" "$CS_CACHE"
else
  printf '%s\t\t\t\terr\n' "$(date +%s)" > "$CS_CACHE"
fi
