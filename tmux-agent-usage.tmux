#!/usr/bin/env bash
dir=$(cd "$(dirname "$0")" && pwd)
placeholder='#{agent_usage}'
quote="'\\''"
segment="#('${dir//\'/$quote}/scripts/agent-usage.sh')"

for option in status-left status-right; do
  value=$(tmux show-option -gqv "$option")
  case $value in
    *"$placeholder"*) tmux set-option -gq "$option" "${value//"$placeholder"/$segment}" ;;
  esac
done
