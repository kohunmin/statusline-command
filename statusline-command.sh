#!/bin/sh
# Claude Code status line - robbyrussell theme style

input=$(cat)

cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // ""')
model=$(echo "$input" | jq -r '.model.display_name // ""')
model_id=$(echo "$input" | jq -r '.model.id // ""')
used_pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
five_hour=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
seven_day=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
total_input_tokens=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
total_output_tokens=$(echo "$input" | jq -r '.context_window.total_output_tokens // 0')
cache_creation=$(echo "$input" | jq -r '.context_window.current_usage.cache_creation_input_tokens // 0')
cache_read=$(echo "$input" | jq -r '.context_window.current_usage.cache_read_input_tokens // 0')
ctx_window_size=$(echo "$input" | jq -r '.context_window.context_window_size // 0')
last_input=$(echo "$input" | jq -r '.context_window.current_usage.input_tokens // 0')
last_output=$(echo "$input" | jq -r '.context_window.current_usage.output_tokens // 0')
session_id=$(echo "$input" | jq -r '.session_id // ""')

# Get basename of cwd (like %c in robbyrussell)
dir=$(basename "$cwd")

# Git branch info (skip optional locks)
git_branch=""
if git -C "$cwd" rev-parse --git-dir > /dev/null 2>&1; then
  branch=$(git -C "$cwd" -c gc.auto=0 symbolic-ref --short HEAD 2>/dev/null || git -C "$cwd" -c gc.auto=0 rev-parse --short HEAD 2>/dev/null)
  if [ -n "$branch" ]; then
    # Check for dirty state
    if git -C "$cwd" -c gc.auto=0 status --porcelain 2>/dev/null | grep -q .; then
      git_branch=" \033[1;34mgit:(\033[0;31m${branch}\033[1;34m) \033[0;33m✗\033[0m"
    else
      git_branch=" \033[1;34mgit:(\033[0;31m${branch}\033[1;34m)\033[0m"
    fi
  fi
fi

# Context usage indicator (tokens used / total, percentage)
ctx_info=""
if [ -n "$used_pct" ] && [ "$ctx_window_size" -gt 0 ] 2>/dev/null; then
  used_int=$(printf "%.0f" "$used_pct" 2>/dev/null || echo "$used_pct" | cut -d. -f1)
  used_k=$(echo "$total_input_tokens" | awk '{
    n=$1
    if (n >= 1000000) {
      printf "%.1fM", n/1000000
    } else if (n >= 1000) {
      printf "%.1fK", n/1000
    } else {
      printf "%d", n
    }
  }')
  total_k=$(echo "$ctx_window_size" | awk '{
    n=$1
    if (n >= 1000000) {
      printf "%.0fM", n/1000000
    } else if (n >= 1000) {
      printf "%.0fK", n/1000
    } else {
      printf "%d", n
    }
  }')
  ctx_info=" \033[0;35m[ctx: ${used_k}/${total_k} ${used_int}%]\033[0m"
elif [ -n "$used_pct" ]; then
  used_int=$(printf "%.0f" "$used_pct" 2>/dev/null || echo "$used_pct" | cut -d. -f1)
  ctx_info=" \033[0;35m[ctx: ${used_int}%]\033[0m"
fi

# Rate limit usage indicator
rate_info=""
rate_parts=""
if [ -n "$five_hour" ]; then
  five_int=$(printf "%.0f" "$five_hour" 2>/dev/null || echo "$five_hour" | cut -d. -f1)
  rate_parts="5h:${five_int}%"
fi
if [ -n "$seven_day" ]; then
  seven_int=$(printf "%.0f" "$seven_day" 2>/dev/null || echo "$seven_day" | cut -d. -f1)
  if [ -n "$rate_parts" ]; then
    rate_parts="${rate_parts} 7d:${seven_int}%"
  else
    rate_parts="7d:${seven_int}%"
  fi
fi
if [ -n "$rate_parts" ]; then
  rate_info=" \033[0;33m[${rate_parts}]\033[0m"
fi

# Last prompt token usage (input / output / cache write / cache read)
fmt_tok() {
  echo "$1" | awk '{
    n=$1
    if (n >= 1000000) { printf "%.1fM", n/1000000 }
    else if (n >= 1000) { printf "%.1fK", n/1000 }
    else { printf "%d", n }
  }'
}
last_usage_info=""
if [ "$last_input" -gt 0 ] 2>/dev/null || [ "$last_output" -gt 0 ] 2>/dev/null || [ "$cache_creation" -gt 0 ] 2>/dev/null || [ "$cache_read" -gt 0 ] 2>/dev/null; then
  li=$(fmt_tok "$last_input")
  lo=$(fmt_tok "$last_output")
  lcw=$(fmt_tok "$cache_creation")
  lcr=$(fmt_tok "$cache_read")
  # Cache hit ratio = cache_read / (cache_read + cache_creation), colors by hit rate
  usage_calc=$(echo "$cache_read $cache_creation" | awk '{
    cr=$1; cw=$2; denom=cr+cw
    if (denom == 0) { print "0;90 0"; exit }
    ratio = cr/denom
    if (ratio >= 0.66) { color="0;32" }        # green: high cache hit
    else if (ratio >= 0.33) { color="0;33" }   # yellow: medium cache hit
    else { color="0;31" }                       # red: low cache hit
    printf "%s %.0f", color, ratio*100
  }')
  usage_color=$(echo "$usage_calc" | awk '{print $1}')
  usage_pct=$(echo "$usage_calc" | awk '{print $2}')
  last_usage_info=" \033[${usage_color}m[${li}/${lo}/${lcw}/${lcr}/${usage_pct}%]\033[0m"
fi

# Per-model USD/1M pricing, looked up by model_id substring
price_for_model() {
  echo "$1" | awk '{
    model=$1
    if (index(model, "fable") > 0) { print 10, 50, 12.50, 1.00 }
    else if (index(model, "opus") > 0) { print 15, 75, 18.75, 1.50 }
    else if (index(model, "haiku") > 0) { print 0.80, 4, 1, 0.08 }
    else if (index(model, "sonnet-5") > 0) { print 2, 10, 2.50, 0.20 }
    else { print 3, 15, 3.75, 0.30 }
  }'
}

# Session-cumulative token usage AND cost (input / output / cache write / cache read).
# Cost is accumulated in dollars per-turn (using that turn's own model price), not
# recomputed from token sums at the end — otherwise switching models mid-session would
# silently re-price every earlier turn's tokens at the new model's rate.
total_usage_info=""
sum_input=0; sum_output=0; sum_cw=0; sum_cr=0
if [ -n "$session_id" ]; then
  state_file="/tmp/claude-statusline-cumulative-${session_id}"
  prev_input=0; prev_output=0; prev_cw=0; prev_cr=0
  cum_cost=0
  if [ -f "$state_file" ]; then
    read -r prev_input prev_output prev_cw prev_cr sum_input sum_output sum_cw sum_cr cum_cost < "$state_file"
  fi
  if [ "$last_input" != "$prev_input" ] || [ "$last_output" != "$prev_output" ] || [ "$cache_creation" != "$prev_cw" ] || [ "$cache_read" != "$prev_cr" ]; then
    prices=$(price_for_model "$model_id")
    sums=$(echo "$sum_input $sum_output $sum_cw $sum_cr $last_input $last_output $cache_creation $cache_read $cum_cost $prices" | awk '{
      sum_input=$1+$5; sum_output=$2+$6; sum_cw=$3+$7; sum_cr=$4+$8
      turn_cost = ($5*$10 + $6*$11 + $7*$12 + $8*$13) / 1000000
      cum_cost = $9 + turn_cost
      printf "%d %d %d %d %.10f", sum_input, sum_output, sum_cw, sum_cr, cum_cost
    }')
    sum_input=$(echo "$sums" | awk '{print $1}')
    sum_output=$(echo "$sums" | awk '{print $2}')
    sum_cw=$(echo "$sums" | awk '{print $3}')
    sum_cr=$(echo "$sums" | awk '{print $4}')
    cum_cost=$(echo "$sums" | awk '{print $5}')
    echo "$last_input $last_output $cache_creation $cache_read $sum_input $sum_output $sum_cw $sum_cr $cum_cost" > "$state_file"
  fi
  ti=$(fmt_tok "$sum_input")
  to=$(fmt_tok "$sum_output")
  tcw=$(fmt_tok "$sum_cw")
  tcr=$(fmt_tok "$sum_cr")
  total_calc=$(echo "$sum_cr $sum_cw" | awk '{
    cr=$1; cw=$2; denom=cr+cw
    if (denom == 0) { print "0;90 0"; exit }
    ratio = cr/denom
    if (ratio >= 0.66) { color="0;32" }
    else if (ratio >= 0.33) { color="0;33" }
    else { color="0;31" }
    printf "%s %.0f", color, ratio*100
  }')
  total_color=$(echo "$total_calc" | awk '{print $1}')
  total_pct=$(echo "$total_calc" | awk '{print $2}')
  total_usage_info=" \033[${total_color}m[Σ${ti}/${to}/${tcw}/${tcr}/${total_pct}%]\033[0m"
fi

# Prompt cache TTL (env-var controlled; see Claude Code changelog)
ttl_info=""
if [ -n "$FORCE_PROMPT_CACHING_5M" ]; then
  ttl_info=" \033[0;90m[cache-ttl: 5m/forced]\033[0m"
elif [ -n "$ENABLE_PROMPT_CACHING_1H" ]; then
  ttl_info=" \033[0;90m[cache-ttl: 1h]\033[0m"
elif [ -n "$DISABLE_TELEMETRY" ]; then
  ttl_info=" \033[0;90m[cache-ttl: 5m/no-telemetry]\033[0m"
else
  ttl_info=" \033[0;90m[cache-ttl: 1h/default]\033[0m"
fi

# Model info
model_info=""
if [ -n "$model" ]; then
  model_info=" \033[0;36m${model}\033[0m"
fi

# Session cost estimate based on model pricing (USD per 1M tokens)
# Pricing as of 2025: claude-opus-4: input $15 / output $75 / cache_write $18.75 / cache_read $1.50
#                     claude-sonnet-4: input $3 / output $15 / cache_write $3.75 / cache_read $0.30
#                     claude-haiku: input $0.80 / output $4 / cache_write $1 / cache_read $0.08
#                     claude-sonnet-5: intro price (through 2026-08-31) input $2 / output $10 / cache_write $2.50 / cache_read $0.20
#                       -> after 2026-08-31 revert to standard $3 / $15 / $3.75 / $0.30 (same as sonnet-4)
#                     claude-fable-5: input $10 / output $50 / cache_write $12.50 / cache_read $1.00
#                       (1M context is default, no separate [1m] premium)
cost_info=""
if [ -n "$cum_cost" ]; then
  cost=$(echo "$cum_cost" | awk '{
    if ($1 < 0.01) { printf "<$0.01" } else { printf "$%.2f", $1 }
  }')
  if [ -n "$cost" ]; then
    cost_info=" \033[0;32m[cost: ${cost}]\033[0m"
  fi
fi

printf "\033[1;32m➜\033[0m  \033[0;36m%s\033[0m%b%b%b%b%b%b%b%b" "$dir" "$git_branch" "$ctx_info" "$last_usage_info" "$total_usage_info" "$ttl_info" "$rate_info" "$model_info" "$cost_info"
