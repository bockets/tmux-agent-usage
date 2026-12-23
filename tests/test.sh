#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
unset TMUX AGENT_USAGE_PROVIDERS AGENT_USAGE_INTERVAL AGENT_USAGE_FG AGENT_USAGE_TIMEOUT AGENT_USAGE_BG AGENT_USAGE_STYLE AGENT_USAGE_NUMBERS
export AGENT_USAGE_NOW=4000000000
export XDG_CACHE_HOME=$tmp/cache FIXTURES=$PWD/tests/fixtures CALLS=$tmp/calls PATH=$tmp/bin:$PATH
cache=$XDG_CACHE_HOME/tmux-agent-usage
failures=0

mkdir "$tmp/bin"
cat >"$tmp/bin/codexbar" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = cost ]; then
  echo "cost $3" >>"$CALLS"
  cat "$FIXTURES/$3-cost.json" 2>/dev/null
  exit
fi
echo "$3 $5" >>"$CALLS"
sleep "${DELAY:-0}"
cat "$FIXTURES/$3.json" 2>/dev/null || echo 'not json'
STUB
chmod +x "$tmp/bin/codexbar"

check() {
  if [ "$2" = "$3" ]; then
    echo "ok - $1"
  else
    printf 'not ok - %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"
    failures=$((failures + 1))
  fi
}

run() {
  scripts/agent-usage.sh
}

settle() {
  sleep 0.5
  perl -MFcntl=:flock -e 'alarm 20; open my $lock, ">>", shift or die; flock $lock, LOCK_EX or die' "$cache/lock" || {
    echo "not ok - the refresh did not finish"
    exit 1
  }
}

calls() {
  sort "$CALLS" | tr '\n' ,
}

g() { printf '#[fg=green]%s%%#[fg=default]' "$1"; }
y() { printf '#[fg=yellow]%s%%#[fg=default]' "$1"; }
r() { printf '#[fg=red]%s%%#[fg=default]' "$1"; }

export DELAY=2
start=$SECONDS
check "shows placeholders before the first read" "Claude ... | Codex ... | Agy ..." "$(run)"
check "returns without waiting for codexbar" yes "$([ $((SECONDS - start)) -lt 2 ] && echo yes || echo no)"
run >/dev/null
run >/dev/null
settle
check "reads each provider once while a read is running" "antigravity cli,claude cli,codex oauth,cost pi," "$(calls)"
export DELAY=0

claude="Claude 5h $(g 88) 7d $(r 3) · Fable 7d $(y 21)"
codex="Codex 5h $(g 91) 7d $(y 30)"
agy="Agy Gemini 5h $(g 88) 7d $(g 74) · Claude 5h $(g 100) 7d $(g 100)"
check "formats every provider" "$claude | $codex | $agy" "$(run)"

: >"$CALLS"
run >/dev/null
settle
check "serves a fresh cache without reading" "" "$(calls)"

printf '1\nCodex old\n' >"$cache/codex-oauth.line"
check "serves a stale cache while it refreshes" "Codex old" "$(AGENT_USAGE_PROVIDERS=codex run)"
settle
check "refreshes a stale cache" "$codex" "$(AGENT_USAGE_PROVIDERS=codex run)"

export AGENT_USAGE_PROVIDERS="error edges missing:web ../bad codex:../bad all both"
run >/dev/null
settle
edges="edges 1d $(g 40) 2h $(y 39) · Low 45m $(y 15) · Out ##1 7d $(r 0) · Red $(r 14)"
check "handles errors, thresholds, labels and unreadable output" "error - | $edges | missing -" "$(run)"
check "passes a provider's source through" yes "$(grep -q '^missing web$' "$CALLS" && echo yes || echo no)"

check "returns to the chosen text colour after each percentage" \
  "#[fg=white]Codex 5h #[fg=green]91%#[fg=white] 7d #[fg=yellow]30%#[fg=white]#[fg=default]" \
  "$(AGENT_USAGE_PROVIDERS=codex AGENT_USAGE_FG=white run)"
check "accepts a hex text colour in capitals" yes \
  "$([[ $(AGENT_USAGE_PROVIDERS=codex AGENT_USAGE_FG='#AABBCC' run) == '#[fg=#AABBCC]'* ]] && echo yes || echo no)"

rm -rf "$cache"
: >"$CALLS"
AGENT_USAGE_PROVIDERS="codex codex:oauth" run >/dev/null
settle
check "reads a repeated provider once" "codex oauth," "$(calls)"

cell() { printf '#[fg=colour%s,bg=colour%s]%s' "$1" "$2" "$3"; }
end='#[fg=default]#[bg=default]'
low() { printf ' #[fg=colour%s]%s%%#[fg=default]' "$1" "$2"; }
styled() {
  AGENT_USAGE_PROVIDERS=${2:-codex} AGENT_USAGE_STYLE=$1 run
}

rm -rf "$cache"
AGENT_USAGE_PROVIDERS="claude codex antigravity" run >/dev/null
settle
check "draws a column per window" \
  "Cx $(cell 40 238 █)$(cell 220 238 ▃)$end$(low 220 30)" "$(styled ticks)"
check "draws one window above the other" \
  "Cx $(for i in 1 2 3 4 5 6; do cell 40 "$([ $i -le 2 ] && echo 136 || echo 238)" ▀; done)$end$(low 220 30)" "$(styled split)"
check "draws both windows in braille" \
  "Cx $(cell 220 238 ⣿⡟⠛⠛⠛)$end$(low 220 30)" "$(styled braille)"
check "leaves out low numbers on request" \
  "Cx $(cell 40 238 █)$(cell 220 238 ▃)$end" "$(AGENT_USAGE_NUMBERS=never styled ticks)"
check "shortens the names of every meter" \
  "Cl $(cell 40 238 █)$(cell 196 238 ▁)$end$(low 196 3) F$(cell 220 238 ▂)$end$(low 220 21)  Gm $(cell 40 238 █)$(cell 40 238 ▆)$end  3p $(cell 40 238 █)$(cell 40 238 █)$end" \
  "$(styled ticks "claude antigravity")"
check "restores the chosen background after each bar" yes \
  "$([[ $(AGENT_USAGE_BG=black styled ticks) == '#[bg=black]Cx '*'#[fg=default]#[bg=black]'*'#[bg=default]' ]] && echo yes || echo no)"
styled split error >/dev/null
settle
check "shows a dash in a bar style" "Er -" "$(styled split error)"

cat >"$tmp/swapped.json" <<'JSON'
[{"usage": {"primary": {"usedPercent": 100, "windowMinutes": 10080}, "secondary": {"usedPercent": 0, "windowMinutes": 300},
  "extraRateWindows": [{"title": "Two\nlines", "window": {"usedPercent": 0, "windowMinutes": 10080}}]}}]
JSON
FIXTURES=$tmp styled ticks swapped >/dev/null
settle
check "draws the shorter window first and keeps a broken title on one line" \
  "Sw $(cell 40 238 █)$(cell 196 238 ' ')$end$(low 196 0) T$(cell 40 238 █)$end" "$(styled ticks swapped)"

mkdir "$tmp/untimed"
cat >"$tmp/untimed/antigravity.json" <<'JSON'
[{"usage": {"extraRateWindows": [{"title": "Gemini weekly", "window": {"usedPercent": 0}},
  {"title": "Gemini 5-hour", "window": {"usedPercent": 100}}]}}]
JSON
rm -f "$cache/antigravity-cli.line"
FIXTURES=$tmp/untimed styled ticks antigravity >/dev/null
settle
check "orders windows by their names when no length is given" \
  "Gm $(cell 196 238 ' ')$(cell 40 238 █)$end$(low 196 0)" "$(styled ticks antigravity)"

printf '%s\nCodex old\n' "$(date +%s)" >"$cache/codex-oauth.line"
styled ticks >/dev/null
settle
check "rereads a cache that lacks the chosen style" yes \
  "$([[ $(styled ticks) == 'Cx #['* ]] && echo yes || echo no)"

check "keeps a reading per source" "codex ..." \
  "$(out=$(AGENT_USAGE_PROVIDERS=codex:web run); echo "${out/Codex/codex}")"
settle

printf '%s\nCodex future\n' "$(($(date +%s) + 9999))" >"$cache/codex-oauth.line"
AGENT_USAGE_PROVIDERS=codex run >/dev/null
settle
check "refreshes a reading stamped in the future" "$codex" "$(AGENT_USAGE_PROVIDERS=codex run)"

cat >"$tmp/hung" <<'STUB'
#!/usr/bin/env bash
sleep 30 &
echo $! >"$CHILD"
wait
STUB
chmod +x "$tmp/hung"
rm -rf "$cache"
mkdir "$tmp/hung-bin"
mv "$tmp/hung" "$tmp/hung-bin/codexbar"
CHILD=$tmp/child PATH=$tmp/hung-bin:$PATH AGENT_USAGE_TIMEOUT=1 AGENT_USAGE_PROVIDERS=codex run >/dev/null
settle
check "shows a dash for a read that hangs" "Codex -" "$(AGENT_USAGE_PROVIDERS=codex run)"
check "stops the hung read's child processes" no "$(kill -0 "$(cat "$tmp/child")" 2>/dev/null && echo yes || echo no)"

export AGENT_USAGE_PROVIDERS=grouped
cat >"$tmp/grouped.json" <<'JSON'
[{"usage": {"primary": {"usedPercent": 1, "windowMinutes": 300}, "tertiary": {"usedPercent": 2, "windowMinutes": 10080},
  "extraRateWindows": [{"title": "Fable weekly", "window": {"usedPercent": 3, "windowMinutes": 10080}}]}}]
JSON
FIXTURES=$tmp run >/dev/null
settle
check "keeps the main and tertiary windows outside Antigravity" \
  "grouped 5h $(g 99) 7d $(g 98) · Fable weekly 7d $(g 97)" "$(run)"

mkdir "$tmp/money"
export FIXTURES=$tmp/money
money() {
  printf '%s\n' "$2" >"$FIXTURES/$1.json"
}
money pi-cost '[{"sessionCostUSD": 4.2}]'
money openrouter '[{"usage": {"primary": {"usedPercent": 20}, "providerCost": {"used": 3, "limit": 0, "currencyCode": "USD", "balance": 12.3}}}]'
money deepseek '[{"usage": {"primary": {"usedPercent": 0, "resetDescription": "$8.50 (Paid: $8.50 / Granted: $0.00)"}}}]'
money moonshot '[{"usage": {"identity": {"loginMethod": "Balance: $7.00 · $1.00 in deficit"}}}]'
money linkup '[{"usage": {"details": [{"title": "Account balance", "rows": [{"label": "Pending debit balance", "value": "$1.00"}, {"label": "Credit balance", "value": "$0.00"}]}]}}]'
money meshy '[{"usage": {"details": [{"title": "Credits", "rows": [{"label": "Balance", "value": "1,200"}]}]}}]'
money factory '[{"usage": {"providerCost": {"used": 6.5, "limit": 0, "currencyCode": "USD", "period": "Extra usage balance"}}}]'
money capped '[{"usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}, "providerCost": {"used": 45, "limit": 50, "currencyCode": "USD"}}}]'
check "drops a banked reset once it expires" "Codex 5h $(g 90)|yes" \
  "$(AGENT_USAGE_PROVIDERS=codex AGENT_USAGE_NOW=1893456000 run)|$([[ $(AGENT_USAGE_STYLE=ticks AGENT_USAGE_PROVIDERS=codex run) == *+1* ]] && echo no || echo yes)"
money codex '[{"credits": {"remaining": 250}, "usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}}}]'
money spender '[{"usage": {"providerCost": {"used": 2.5, "limit": 0, "currencyCode": "EUR"}}}]'

reading() {
  rm -rf "$cache"
  AGENT_USAGE_PROVIDERS=$1 run >/dev/null
  settle
  AGENT_USAGE_PROVIDERS=$1 run
}

check "shows today's spend" "Pi \$4.20 today" "$(reading pi)"
check "shows a balance beside a limit" "openrouter $(g 80) · \$12.30 left" "$(reading openrouter)"
check "reads a balance in place of a placeholder window" "deepseek \$8.50 left" "$(reading deepseek)"
check "reads a balance from the plan line" "moonshot \$7.00 left" "$(reading moonshot)"
check "reads a balance from detail rows and marks an empty one" "linkup #[fg=red]\$0.00#[fg=default] left" "$(reading linkup)"
check "names bare balances as credits" "meshy 1,200 cr left" "$(reading meshy)"
check "reads a balance reported as the amount used" "factory \$6.50 left" "$(reading factory)"
check "shows spend against a budget" "capped 5h $(g 90) · Extra #[fg=red]\$45/\$50#[fg=default]" "$(reading capped)"
check "shows Codex credits" "Codex 5h $(g 90) · 250 cr left" "$(reading codex)"
check "shows spend without a budget" "spender €2.50 spent" "$(reading spender)"
check "shows money in a bar style" "De \$8.50" "$(AGENT_USAGE_STYLE=ticks reading deepseek)"

money deepseek '[{"usage": {"primary": {"usedPercent": 100, "resetDescription": "-$8.50 (Paid: $0.00)"}}}]'
check "shows a debt as a depleted balance" "deepseek #[fg=red]-\$8.50#[fg=default] left" "$(reading deepseek)"
money moonshot '[{"usage": {"identity": {"loginMethod": "Balance: $7.00 someone@example.com"}}}]'
check "keeps only the amount from the plan line" "moonshot \$7.00 left" "$(reading moonshot)"
money linkup '[{"usage": {"details": [{"title": "Account balance", "rows": [{"label": "Balance", "value": "$3.00 for someone@example.com"}]}]}}]'
check "keeps only the amount from a detail row" "linkup \$3.00 left" "$(reading linkup)"

money pi-cost '[{"sessionCostUSD": 4.2}]'
reading pi >/dev/null
printf '%s 2000-01-01\nPi $9.99 today\n' "$(date +%s)" >"$cache/pi-cost.line"
check "drops an earlier day's spend however long the interval" "" \
  "$(AGENT_USAGE_PROVIDERS=pi AGENT_USAGE_INTERVAL=999999 run)"
settle
check "reads today's spend again" "Pi \$4.20 today" "$(AGENT_USAGE_PROVIDERS=pi run)"

money pi-cost '[{"sessionCostUSD": 0.001}]'
check "hides spend under a cent" "" "$(reading pi)"
money deepseek '[{"usage": {"primary": {"usedPercent": 100, "resetDescription": "$-8.50"}}}]'
check "marks a minus after the symbol as depleted" "deepseek #[fg=red]\$-8.50#[fg=default] left" "$(reading deepseek)"

money codex '[{"credits": {"remaining": 0}, "usage": {}}]'
check "shows an empty credit balance when there is nothing else" "Codex #[fg=red]0 cr#[fg=default] left" "$(reading codex)"
money codex '[{"credits": {"remaining": 0}, "usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}}}]'
check "leaves out an empty credit balance beside limits" "Codex 5h $(g 90)" "$(reading codex)"
money moonshot '[{"usage": {"identity": {"loginMethod": "Balance: $-8.50"}}}]'
check "reads a debt from the plan line" "moonshot #[fg=red]\$-8.50#[fg=default] left" "$(reading moonshot)"
money codex '[{"credits": {"remaining": 250}, "usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}}}]'
reading codex >/dev/null

money linkup '[{"usage": {"details": [{"title": "Credits", "rows": [{"label": "Remaining", "value": "40%"}]}]}}]'
check "does not read a percentage as credits" "linkup -" "$(reading linkup)"
money moonshot '[{"usage": {"identity": {"loginMethod": "Balance: $7.00 AARON@example.com"}}}]'
check "keeps no part of an address after the amount" "moonshot \$7.00 left" "$(reading moonshot)"
money codex '[{"credits": {"remaining": -5}, "usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}}}]'
check "shows a credit debt beside limits" "Codex 5h $(g 90) · #[fg=red]-5 cr#[fg=default] left" "$(reading codex)"
money codex '[{"credits": {"remaining": 250}, "usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}}}]'
reading codex >/dev/null

money deepseek '[{"usage": {"primary": {"usedPercent": 0, "resetDescription": "$1.25K (Paid: $1.25K)"}}}]'
check "keeps a balance's magnitude" "deepseek \$1.25K left" "$(reading deepseek)"
money codex '[{"credits": {"remaining": 250}, "usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}}}]'
reading codex >/dev/null

money codex '[{"resetCredits": {"available": 1, "nextExpiresAt": "2030-01-01T00:00:00Z"}, "usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}}}]'
reading codex >/dev/null
check "shows a banked reset and the time to use it" "Codex 5h $(g 90) · 1 reset (2d)" \
  "$(AGENT_USAGE_PROVIDERS=codex AGENT_USAGE_NOW=$((1893456000 - 2 * 86400 - 60)) run)"
check "shows a banked reset in a bar style" yes \
  "$([[ $(AGENT_USAGE_STYLE=ticks AGENT_USAGE_PROVIDERS=codex AGENT_USAGE_NOW=$((1893456000 - 7200)) run) == *' +1 (2h)' ]] && echo yes || echo no)"
money codex '[{"credits": {"remaining": 250}, "usage": {"primary": {"usedPercent": 10, "windowMinutes": 300}}}]'
reading codex >/dev/null

money pi-cost '[{"sessionCostUSD": 0}]'
check "hides a provider that spent nothing" "Codex 5h $(g 90) · 250 cr left" "$(reading "pi codex")"

money low '[{"usage": {"primary": {"usedPercent": 90, "windowMinutes": 300, "resetsAt": "2030-01-01T00:00:00Z"}, "secondary": {"usedPercent": 10, "windowMinutes": 10080, "resetsAt": "2030-01-05T00:00:00.250Z"}}}]'
reading low >/dev/null
check "counts down to the reset of a low window only" "low 5h $(r 10) ↻2h 7d $(g 90)" \
  "$(AGENT_USAGE_PROVIDERS=low AGENT_USAGE_NOW=$((1893456000 - 7500)) run)"
check "counts down in minutes and days" "low 5h $(r 10) ↻5m 7d $(g 90)|low 5h $(r 10) ↻3d 7d $(g 90)" \
  "$(AGENT_USAGE_PROVIDERS=low AGENT_USAGE_NOW=$((1893456000 - 300)) run)|$(AGENT_USAGE_PROVIDERS=low AGENT_USAGE_NOW=$((1893456000 - 3 * 86400)) run)"
check "drops the countdown once the window has reset" "low 5h $(r 10) 7d $(g 90)" "$(AGENT_USAGE_PROVIDERS=low run)"
check "counts down in a bar style" yes \
  "$([[ $(AGENT_USAGE_STYLE=ticks AGENT_USAGE_PROVIDERS=low AGENT_USAGE_NOW=$((1893456000 - 7200)) run) == *'10%#[fg=default] ↻2h' ]] && echo yes || echo no)"

exit $((failures > 0))
