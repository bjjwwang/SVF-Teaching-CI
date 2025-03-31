#!/bin/bash

PACKAGE="${1:-pysvf}"
INDEX_URL="https://test.pypi.org/pypi/$PACKAGE/json"
THRESHOLD_MB=5000

echo "📦 Package: $PACKAGE"
echo "🔍 Querying $INDEX_URL ..."
echo ""

# 先收集所有版本数据（版本 + 时间 + 大小）
JSON=$(curl -s "$INDEX_URL")

# 生成版本表（按上传时间升序）
VERSIONS=$(echo "$JSON" | jq -r '
  .releases
  | to_entries
  | map({
      version: .key,
      upload_time: (.value[0]?.upload_time_iso_8601 // "1970-01-01T00:00:00Z"),
      size_mb: (([.value[].size] | add // 0) / 1024 / 1024)
    })
  | sort_by(.upload_time)
')

# 打印表头
printf "%-15s %-10s\n" "Version" "Size (MB)"
printf "--------------- ----------\n"

TOTAL=0
TO_DELETE=()

# 用 jq 循环处理所有版本
while IFS=$'\t' read -r version size; do
  printf "%-15s %10.2f\n" "$version" "$size"
  TOTAL=$(echo "$TOTAL + $size" | bc)
done < <(echo "$VERSIONS" | jq -r '.[] | [.version, .size_mb] | @tsv')

printf "--------------- ----------\n"
printf "%-15s %10.2f\n" "TOTAL" "$TOTAL"

# 如果超出阈值，建议删除版本
if (( $(echo "$TOTAL > $THRESHOLD_MB" | bc -l) )); then
  echo ""
  echo "⚠️  Total exceeds ${THRESHOLD_MB}MB limit!"

  # 重头累加直到达到削减目标
  REDUCE=0
  for row in $(echo "$VERSIONS" | jq -c '.[]'); do
    version=$(echo "$row" | jq -r '.version')
    size=$(echo "$row" | jq -r '.size_mb')

    REDUCE=$(echo "$REDUCE + $size" | bc)
    TO_DELETE+=("$version")

    if (( $(echo "$TOTAL - $REDUCE <= $THRESHOLD_MB" | bc -l) )); then
      break
    fi
  done

  echo "🗑️  Suggested versions to delete to stay under ${THRESHOLD_MB}MB:"
  for v in "${TO_DELETE[@]}"; do
    echo "   - $v"
  done
else
  echo ""
  echo "✅ Total usage within safe limit (${THRESHOLD_MB}MB)."
fi

