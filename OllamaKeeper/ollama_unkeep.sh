#!/bin/bash
# 取消 Ollama 模型常驻内存（立即卸载）
# 用法: ./ollama_unkeep.sh [模型名] [服务器地址]

MODEL="${1:-qwen2.5}"
HOST="${2:-http://localhost:11434}"

echo "正在卸载 ${MODEL}..."

RESPONSE=$(curl -s "${HOST}/api/generate" -d "{
  \"model\": \"${MODEL}\",
  \"keep_alive\": 0,
  \"prompt\": \"\",
  \"stream\": false
}")

if echo "$RESPONSE" | grep -q '"done":true'; then
    echo "✅ ${MODEL} 已从内存中卸载，释放约 5GB 内存"
else
    echo "❌ 卸载失败，请检查 Ollama 是否运行中"
    echo "$RESPONSE"
fi
