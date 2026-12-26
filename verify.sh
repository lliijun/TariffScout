#!/bin/sh
set -eu
cd "$(dirname "$0")"
snap=${1:-./Snapshots}
app="./资费哨.app/Contents/MacOS/Tariff"
"$app" --self-test
if [ ! -d "$snap" ]; then
    echo "提示：未找到快照目录 $snap，已执行自测；跳过离线回放与单城缺城恢复。可用 ./verify.sh 快照目录 指定快照。"
    exit 0
fi
dir=$(mktemp -d "$PWD/.accept.XXXXXX")
echo "隔离目录 $dir"
"$app" --replay "$snap" --data-dir "$dir/state"
"$app" --replay "$snap" --data-dir "$dir/state" > "$dir/repeat.txt"
cat "$dir/repeat.txt"
test "$(grep -c '增量 变化 0 提醒 0' "$dir/repeat.txt")" = 2
mkdir "$dir/partial"
cp "$snap/hz.json" "$dir/partial/"
if "$app" --replay "$dir/partial" --data-dir "$dir/state"; then
    echo '缺失快照未报错'
    exit 1
fi
"$app" --replay "$snap" --data-dir "$dir/state" > "$dir/recovery.txt"
cat "$dir/recovery.txt"
test "$(grep -c '增量 变化 0 提醒 0' "$dir/recovery.txt")" = 2
echo "PASS 双城快照、重复执行、单城缺失与恢复"
