#!/bin/bash
set +e  # 错误不中断

# ✅ 使用 Cloudflare Auth-Key 模式
AUTH_EMAIL="a0970919345@gmail.com"  # cloudfare 帳號 email
AUTH_KEY="my cloudfare api key"  # cloudfare 帳號的api key
API_BASE="https://api.cloudflare.com/client/v4/"

CSV_FILE="proxy.csv"

# 初始化记录文件
echo "zone_name,type,name,content,ttl,proxied" > success.csv
echo "zone_name,type,name,content,ttl,proxied,error" > fail.csv

success_count=0
fail_count=0

# 读取 CSV 并处理每一笔数据
{
  read  # 读掉标题行
  while IFS=',' read -r zone_name type name content ttl proxied; do
    [[ -z "$zone_name" || -z "$type" ]] && continue

    # 如果 name 是 @，将其替换为实际的域名
    if [[ "$name" == "@" ]]; then
      name="$zone_name"  # 使用实际的 zone_name 作为查询记录的名称
    fi

    echo ""
    echo "🔍 处理：$zone_name → $name → $content"

    # 转换 proxied 为 true 或 false
    if [[ "$proxied" == "true" ]]; then
      proxied=true
    else
      proxied=false
    fi

    # 查询 Zone ID（自动获取）
    zone_id=$(curl -s -X GET "$API_BASE/zones?name=$zone_name" \
      -H "X-Auth-Email: $AUTH_EMAIL" \
      -H "X-Auth-Key: $AUTH_KEY" \
      -H "Content-Type: application/json" | jq -r '.result[0].id')

    if [[ -z "$zone_id" || "$zone_id" == "null" ]]; then
      echo "❌ 无法找到 Zone ID：$zone_name"
      echo "$zone_name,$type,$name,$content,$ttl,$proxied,zone_id_not_found" >> fail.csv
      ((fail_count++))
      continue
    fi

    # 查找现有记录 ID
    record_id=$(curl -s -X GET "$API_BASE/zones/$zone_id/dns_records?name=$name" \
      -H "X-Auth-Email: $AUTH_EMAIL" \
      -H "X-Auth-Key: $AUTH_KEY" \
      -H "Content-Type: application/json" | jq -r '.result[0].id')

    if [[ -z "$record_id" || "$record_id" == "null" ]]; then
      echo "❌ 无法找到记录 ID：$name"
      echo "$zone_name,$type,$name,$content,$ttl,$proxied,record_id_not_found" >> fail.csv
      ((fail_count++))
      continue
    fi

    # 查找現有 proxied 属性
    current_proxied=$(curl -s -X GET "$API_BASE/zones/$zone_id/dns_records/$record_id" \
      -H "X-Auth-Email: $AUTH_EMAIL" \
      -H "X-Auth-Key: $AUTH_KEY" \
      -H "Content-Type: application/json" | jq -r '.result.proxied')

    # 如果 proxied 已經是 true，跳過
    if [[ "$current_proxied" == "true" ]]; then
      echo "✅ 记录 $name 已经是启用代理状态，跳过更新。"
      echo "$zone_name,$type,$name,$content,$ttl,true" >> success.csv
      ((success_count++))
      continue
    fi

    # 更新记录的 proxied 属性为 true
    response=$(curl -s -X PATCH "$API_BASE/zones/$zone_id/dns_records/$record_id" \
      -H "X-Auth-Email: $AUTH_EMAIL" \
      -H "X-Auth-Key: $AUTH_KEY" \
      -H "Content-Type: application/json" \
      --data '{"proxied":true}')

    # 打印 response 用来调试
    echo "Response: $response"

    if echo "$response" | grep -q '"success":true'; then
      echo "✅ 成功开启橘云：$name"
      echo "$zone_name,$type,$name,$content,$ttl,true" >> success.csv
      ((success_count++))
    else
      echo "❌ 开启橘云失败：$name"
      echo "$zone_name,$type,$name,$content,$ttl,$proxied,update_failed" >> fail.csv
      ((fail_count++))
    fi

  done  # 结束 while 循环
} < "$CSV_FILE"  # 关闭 CSV 文件读取

# 打印最终的结果
echo "完成：成功 $success_count 条，失败 $fail_count 条。"
# 保持窗口打开，等待用户输入
echo "按任意键退出..."
read -n 1
