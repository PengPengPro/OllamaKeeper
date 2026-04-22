#!/bin/bash
# 设置 Ollama 模型常驻内存（不自动卸载）
# 用法: ./ollama_keep.sh [模型名] [服务器地址]

MODEL="${1:-qwen2.5}"
HOST="${2:-http://localhost:11434}"

echo "正在设置 ${MODEL} 常驻内存..."

RESPONSE=$(curl -s "${HOST}/api/generate" -d "{
  \"model\": \"${MODEL}\",
  \"keep_alive\": -1,
  \"prompt\": \"\",
  \"stream\": false
}")

if echo "$RESPONSE" | grep -q '"done":true'; then
    echo "✅ ${MODEL} 已设置为常驻内存，不会自动卸载"
else
    echo "❌ 设置失败，请检查 Ollama 是否运行中"
    echo "$RESPONSE"
fi
