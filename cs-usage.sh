#!/usr/bin/env bash
# GitHub Codespaces の使用量を表示する。  使い方: cs-usage.sh [年] [月]
# 年月はGitHubの請求月（UTC）。日別の内訳は日本時間の日付で区切る
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/cs-usage-lib.sh"

if ! cs_token >/dev/null; then
  echo "エラー: トークンがありません（GH_BILLING_TOKEN / ~/.gh_billing_token）" >&2
  exit 1
fi

read -r NOW_Y NOW_M <<<"$(cs_bill_ym)"
YEAR="${1:-$NOW_Y}"
MONTH="${2:-$NOW_M}"
BODY="$(cs_fetch "$YEAR" "$MONTH")"

if ! printf '%s' "$BODY" | jq -e '.usageItems' >/dev/null 2>&1; then
  echo "APIエラー:" >&2; printf '%s\n' "$BODY" >&2; exit 1
fi

echo "=== ${YEAR}年${MONTH}月 Codespaces 内訳（SKU別） ==="
printf '%s' "$BODY" | jq -r '
  [.usageItems[] | select(.product | ascii_downcase | test("codespace"))]
  | group_by(.sku)
  | map({sku: .[0].sku, unit: .[0].unitType,
         qty: (map(.quantity)|add), gross: (map(.grossAmount)|add), net: (map(.netAmount)|add)})
  | (["SKU","UNIT","QTY","GROSS($)","NET($)"],
     (.[] | [.sku, .unit, (.qty|tostring), (.gross|tostring), (.net|tostring)]))
  | @tsv' | column -t -s $'\t'

# 当月なら今日まで、過去月なら満了として按分する（請求月に合わせてUTCで数える）
DIM=$(date -d "${YEAR}-${MONTH}-01 +1 month -1 day" +%-d)
if [ "$YEAR" = "$NOW_Y" ] && [ "$MONTH" = "$NOW_M" ]; then ELAPSED=$(TZ=UTC date +%-d); else ELAPSED=$DIM; fi

echo
echo "=== 日別（日本時間）  1日の目安: compute $(awk "BEGIN{printf \"%.1f\", 120/$DIM}") core-hours / storage $(awk "BEGIN{printf \"%.2f\", 15/$DIM}") GB-month ==="
printf '%s' "$BODY" | jq -r "$CS_DAILY_JQ" | awk -F'\t' -v dim="$DIM" '
  BEGIN{printf "%-10s  %8s  %6s  %9s  %6s\n", "日付", "core-h", "目安比", "GB-month", "目安比"}
  {c=$2/(120/dim)*100; s=$3/(15/dim)*100;
   printf "%-10s  %8.2f  %5.0f%%  %9.3f  %5.0f%%%s\n", $1, $2, c, $3, s, (c>100||s>100) ? "  ⚠" : ""}'

RESET=$(date -d "${YEAR}-${MONTH}-01 00:00 UTC +1 month" "+%Y/%-m/%-d %H:%M")

echo
echo "=== 無料枠（Free: compute 120 core-hours / storage 15 GB-month） ==="
printf '%s' "$BODY" | jq -r "$CS_JQ" | awk -F'\t' -v dim="$DIM" -v el="$ELAPSED" -v reset="$RESET" '{
    core=$1; stor=$2; net=$3; frac=el/dim;
    printf "compute : %.2f / 120 core-hours   残り %.2f\n", core, 120-core;
    printf "storage : %.2f / 15 GB-month      残り %.2f\n", stor, 15-stor;
    printf "課金額  : $%s   ※0なら無料枠内\n", net;
    printf "リセット: %s（毎月1日 09:00 日本時間）\n\n", reset;
    printf "月末予測（%d/%d日経過ペース）: compute %.1f core-hours   storage %.1f GB-month\n",
           el, dim, core/frac, stor/frac;
  }'
