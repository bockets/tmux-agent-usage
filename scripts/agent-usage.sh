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
  at=0 segment=
  [ -r "$cache/$key.line" ] && { read -r at; IFS= read -r segment; } <"$cache/$key.line"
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
  local raw=$cache/$key.raw
  { exec 3>"$raw" 4<"$raw" && rm -f "$raw"; } &&
    (cd "$cache" && unset TMUX TMUX_PANE && limited "${AGENT_USAGE_TIMEOUT:-60}" \
      "$codexbar" usage --provider "$id" --source "$source" --json) </dev/null >&3 2>/dev/null
  segment=$(jq -rs --arg id "$id" --arg name "$name" -f "$dir/format.jq" <&4 2>/dev/null)
  printf '%s\n%s\n' "$(date +%s)" "${segment:-$name -}" >"$cache/$key.tmp"
  mv "$cache/$key.tmp" "$cache/$key.line"
}

refresh() {
  local interval=$1 spec seen=' '
  codexbar=$2
  shift 2
  umask 077
  for spec; do
    parse "$spec" || continue
    case $seen in *" $key "*) continue ;; esac
    seen="$seen$key "
    load
    older "$(date +%s)" "$interval" && fetch &
  done
  wait
}

show() {
  local providers= interval= codexbar= fg= spec line= stale= now reset='#[fg=default]' restore
  if [ -n "$TMUX" ]; then
    IFS='|' read -r providers interval codexbar fg <<<"$(tmux display-message -p \
      '#{@agent_usage_providers}|#{@agent_usage_interval}|#{@agent_usage_codexbar}|#{@agent_usage_fg}' 2>/dev/null)"
  fi
  providers=${providers:-${AGENT_USAGE_PROVIDERS:-claude codex antigravity}}
  interval=${interval:-${AGENT_USAGE_INTERVAL:-300}}
  case $interval in *[!0-9]*) interval=300 ;; esac
  [ "$interval" -ge 60 ] || interval=60
  codexbar=${codexbar:-$(command -v codexbar)}
  fg=${fg:-${AGENT_USAGE_FG:-default}}
  case $fg in *[!a-zA-Z0-9#]*) fg=default ;; esac

  mkdir -p -m 700 "$cache"
  now=$(date +%s)
  for spec in $providers; do
    parse "$spec" || continue
    load
    line="$line${line:+ | }${segment:-$name ...}"
    older "$now" "$interval" && stale=1
  done
  if [ -n "$stale" ]; then
    nohup perl -MFcntl=:flock -e 'open my $lock, ">>", shift or exit; flock $lock, LOCK_EX | LOCK_NB or exit; system @ARGV' \
      "$cache/lock" "$BASH" "$dir/agent-usage.sh" refresh "$interval" "$codexbar" $providers \
      </dev/null >/dev/null 2>&1 &
  fi
  if [ "$fg" != default ]; then
    restore="#[fg=$fg]"
    line=$restore${line//"$reset"/$restore}$reset
  fi
  printf '%s\n' "$line"
}

PATH=$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin

if [ "$1" = refresh ]; then
  shift
  refresh "$@"
else
  show
fi
