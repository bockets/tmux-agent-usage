#!/usr/bin/env bash
set -f
dir=$(cd "$(dirname "$0")" && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tmux-agent-usage

parse() {
  id=${1%%:*}
  source=${1#"$id"}
  source=${source#:}
  case $id in
    '' | all | both | *[!a-z0-9-]*) return 1 ;;
    claude) name=Claude source=${source:-cli} ;;
    codex) name=Codex source=${source:-oauth} ;;
    antigravity) name=Agy source=${source:-cli} ;;
    pi) name=Pi source=${source:-cost} ;;
    *) name=$id source=${source:-auto} ;;
  esac
  case $source in *[!a-z0-9-]*) return 1 ;; esac
  key=$id-$source
}

older() {
  local age=$(($1 - at))
  [ "$age" -ge "$2" ] || [ "$age" -lt 0 ]
}

load() {
  local i
  at=0 day= segment=
  [ -r "$cache/$key.line" ] && {
    read -r at day
    for ((i = 0; i <= row; i++)); do IFS= read -r segment; done
  } <"$cache/$key.line"
  [ -n "$segment" ] || at=0
  [ "$source" != cost ] || [ "$day" = "$today" ] || at=0 segment=
}

limited() {
  perl -e '
    my $seconds = shift;
    my $pid = fork // exit 1;
    if (!$pid) { setpgrp; exec @ARGV; exit 127 }
    $SIG{ALRM} = sub { kill "TERM", -$pid; sleep 2; kill "KILL", -$pid };
    alarm $seconds;
    waitpid $pid, 0;
  ' "$@"
}

fetch() {
  local raw=$cache/$key.raw command=(usage --provider "$id" --source "$source" --json) failed="$name -" started=$(date +%F)
  [ "$source" != cost ] || {
    command=(cost --provider "$id" --format json)
    failed='#hide'
  }
  { exec 3>"$raw" 4<"$raw" && rm -f "$raw"; } &&
    (cd "$cache" && unset TMUX TMUX_PANE && limited "${AGENT_USAGE_TIMEOUT:-60}" \
      "$codexbar" "${command[@]}") </dev/null >&3 2>/dev/null
  segment=$(jq -rs --arg id "$id" --arg name "$name" --arg source "$source" -f "$dir/format.jq" <&4 2>/dev/null)
  [ -n "$segment" ] || printf -v segment '%s\n' "$failed"{,,,,,,}
  printf '%s %s\n%s\n' "$(date +%s)" "$started" "$segment" >"$cache/$key.tmp"
  mv "$cache/$key.tmp" "$cache/$key.line"
}

refresh() {
  local interval=$1 spec seen=' ' row=6
  codexbar=$2
  shift 2
  umask 077
  today=$(date +%F)
  for spec; do
    parse "$spec" || continue
    case $seen in *" $key "*) continue ;; esac
    seen="$seen$key "
    load
    older "$(date +%s)" "$interval" && fetch &
  done
  wait
}

restore() {
  local from="#[$1=default]" to="#[$1=$2]"
  case $2 in default | *[!a-zA-Z0-9#]*) return ;; esac
  line=$to${line//"$from"/$to}$from
}

duration() {
  if [ "$1" -ge 86400 ]; then
    span=$(($1 / 86400))d
  elif [ "$1" -ge 3600 ]; then
    span=$(($1 / 3600))h
  else
    span=$((($1 + 59) / 60))m
  fi
}

countdowns() {
  local marker=' (↻|\()\{[re]:([0-9]+)\}\)?' clock=${AGENT_USAGE_NOW:-$(date +%s)} seconds span left
  local banked='( · | )?(\+[0-9]+|[0-9]+ resets?) \(\{e:([0-9]+)\}\)' rest=$line
  while [[ $rest =~ $banked ]]; do
    [ "${BASH_REMATCH[3]}" -gt "$clock" ] || line=${line/"${BASH_REMATCH[0]}"/}
    rest=${rest#*"${BASH_REMATCH[0]}"}
  done
  while [[ $line =~ $marker ]]; do
    seconds=$((BASH_REMATCH[2] - clock))
    left=
    if [ "$seconds" -gt 0 ]; then
      duration "$seconds"
      left=" ↻$span"
      [ "${BASH_REMATCH[1]}" = ↻ ] || left=" ($span)"
    fi
    line=${line/"${BASH_REMATCH[0]}"/$left}
  done
}

show() {
  local providers= interval= codexbar= fg= bg= style= numbers= row=0 separator=' | ' spec line= stale= now
  if [ -n "$TMUX" ]; then
    IFS='|' read -r providers interval codexbar fg bg style numbers <<<"$(tmux display-message -p \
      '#{@agent_usage_providers}|#{@agent_usage_interval}|#{@agent_usage_codexbar}|#{@agent_usage_fg}|#{@agent_usage_bg}|#{@agent_usage_style}|#{@agent_usage_numbers}' 2>/dev/null)"
  fi
  providers=${providers:-${AGENT_USAGE_PROVIDERS:-claude codex antigravity pi}}
  interval=${interval:-${AGENT_USAGE_INTERVAL:-300}}
  case $interval in *[!0-9]*) interval=300 ;; esac
  [ "$interval" -ge 60 ] || interval=60
  codexbar=${codexbar:-$(command -v codexbar)}
  fg=${fg:-${AGENT_USAGE_FG:-default}}
  bg=${bg:-${AGENT_USAGE_BG:-default}}
  case ${style:-$AGENT_USAGE_STYLE} in
    ticks) row=1 ;;
    split) row=2 ;;
    braille) row=3 ;;
  esac
  if [ "$row" != 0 ]; then
    separator='  '
    [ "${numbers:-$AGENT_USAGE_NUMBERS}" != never ] || row=$((row + 3))
  fi

  mkdir -p -m 700 "$cache"
  today=$(date +%F)
  now=$(date +%s)
  for spec in $providers; do
    parse "$spec" || continue
    load
    older "$now" "$interval" && stale=1
    [ -n "$segment" ] || [ "$source" = cost ] || segment="$name ..."
    case $segment in '' | '#hide') continue ;; esac
    line="$line${line:+$separator}$segment"
  done
  if [ -n "$stale" ]; then
    nohup perl -MFcntl=:flock -e 'open my $lock, ">>", shift or exit; flock $lock, LOCK_EX | LOCK_NB or exit; system @ARGV' \
      "$cache/lock" "$BASH" "$dir/agent-usage.sh" refresh "$interval" "$codexbar" $providers \
      </dev/null >/dev/null 2>&1 &
  fi
  countdowns
  restore fg "$fg"
  restore bg "$bg"
  printf '%s\n' "$line"
}

PATH=$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin

if [ "$1" = refresh ]; then
  shift
  refresh "$@"
else
  show
fi
