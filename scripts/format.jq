def span:
  if . == 300 then "5h"
  elif . == 10080 then "7d"
  elif type != "number" then ""
  elif . % 1440 == 0 then "\(. / 1440)d"
  elif . % 60 == 0 then "\(. / 60)h"
  else "\(.)m"
  end;

def epoch: try (sub("\\.[0-9]+"; "") | fromdateiso8601) catch null;

def window($named):
  select(type == "object" and (.usedPercent | type) == "number")
  | { label: ($named // (.windowMinutes | span)),
      minutes: .windowMinutes,
      resets: (.resetsAt // "" | epoch),
      left: ([([(100 - .usedPercent + 0.5 | floor), 0] | max), 100] | min) };

def meter($title; windows):
  [windows]
  | select(length > 0)
  | { title: $title, windows: . };

def escaped: gsub("[\\r\\n]+"; " ") | gsub("#"; "##");

def amount:
  (. * 100 | round) as $cents
  | ($cents % 100) as $rest
  | "\($cents / 100 | floor).\(if $rest < 10 then "0\($rest)" else "\($rest)" end)";

def short_amount: if . == floor then "\(floor)" else amount end;

def money($code; digits):
  (if . < 0 then "-" else "" end) as $sign
  | (fabs | digits) as $number
  | {"USD": "$", "CNY": "¥", "EUR": "€", "GBP": "£"}[$code // "USD"] as $symbol
  | if $code == "Credits" then "\($sign)\($number) cr"
    elif $symbol then "\($sign)\($symbol)\($number)"
    else "\($sign)\($number) \($code | escaped)"
    end;

def balance($value): {kind: "balance", value: $value, left: (if $value | test("^[^0-9]*-|^[^1-9]*$") then 0 else null end)};

def only_amount:
  capture("^\\s*(?<amount>-?(?:CN)?[$¥€£]?-?[0-9][0-9,.]*[KMB]?(?: (?:points|credits|DIEM|USD|CNY|EUR|GBP))?)(?=$|[\\s·(])").amount;

def balance_window_provider: $id == "deepseek" or $id == "deepinfra" or $id == "venice";

def window_balance:
  select(balance_window_provider)
  | .primary
  | select(type == "object" and .windowMinutes == null)
  | .resetDescription // ""
  | capture("(?<amount>-?[$¥€]-?[0-9][0-9,.]*[KMB]?)(?=$|[\\s·(])").amount;

def cost_balance:
  (.balance | type) == "number"
  or (((.limit // 0) <= 0) and ((.period // "") | test("balance|prepaid"; "i")));

def from_cost($windowed):
  .providerCost
  | select(type == "object")
  | .currencyCode as $code
  | (.used // 0) as $used
  | (.limit // 0) as $limit
  | (if (.balance | type) == "number" then .balance elif cost_balance then $used else null end) as $balance
  | (if $balance != null and ($code != "Credits" or $balance != 0 or ($windowed | not)) then balance($balance | money($code; amount)) else empty end),
    (if $limit > 0 and ($used > 0 or ($windowed | not)) then
       { kind: "budget", value: "\($used | money($code; short_amount))/\($limit | money($code; short_amount))",
         left: ([(($limit - $used) * 100 / $limit), 0] | max) }
     elif $limit <= 0 and $used > 0 and $balance == null then
       { kind: "spend", value: "\($used | money($code; amount)) spent", left: null }
     else empty end);

def from_details:
  [ .details[]? as $section
    | $section.rows[]?
    | select((.label // "") | test("balance|available|remaining"; "i"))
    | select((.label // "") | test("pending|reserved"; "i") | not)
    | select("\($section.title) \(.label)" | test("balance|credit"; "i"))
    | .value // ""
    | only_amount ]
  | .[0] // empty
  | balance(if test("^-?[0-9][0-9,.]*[KMB]?$") then "\(.) cr" else . end);

def from_login:
  .identity.loginMethod // .loginMethod // ""
  | capture("^Balance:(?<rest>.*)").rest
  | only_amount
  | balance(.);

def balances($credits; $windowed):
  [from_cost($windowed)] as $cost
  | [window_balance | balance(.)] as $window
  | if any($cost[]; .kind == "balance") then $cost
    else
      $cost
      + (if $window != [] then $window
         elif ($credits | type) == "number" and ($credits != 0 or ($windowed | not)) then [balance($credits | money("Credits"; short_amount))]
         else [from_details] as $details | if $details != [] then $details else [from_login] end
         end)
    end;

def meters:
  (.extraRateWindows // []) as $extras
  | ([window_balance] != []) as $balance_only
  | [ $extras[]
      | . as $extra
      | (.title // "")
      | capture("^(?<group>.*?)\\s+(?<span>5-hour|weekly)$")
      | { group, span: {"5-hour": "5h", "weekly": "7d"}[.span], window: $extra.window }
    ] as $grouped
  | if $id == "antigravity" and ($extras | length) > 0 and ($grouped | length) == ($extras | length) then
      (reduce $grouped[].group as $group ([]; if index([$group]) then . else . + [$group] end))[] as $group
      | meter($group; $grouped[] | select(.group == $group) | .span as $span | .window | window($span))
    else
      meter(""; (if $balance_only then empty else .primary end, .secondary, .tertiary) | window(null)),
      ($extras[] | . as $extra | meter(.title // "" | sub("\\s+only$"; ""); $extra.window | window(null)))
    end;

def named_tone: if . < 15 then "red" elif . < 40 then "yellow" else "green" end;
def tone: if . < 15 then "colour196" elif . < 40 then "colour220" else "colour40" end;
def shade: if . < 15 then "colour124" elif . < 40 then "colour136" else "colour28" end;

def percent($colour): "#[fg=\($colour)]\(.)%#[fg=default]";

def countdown: if .left < 40 and .resets != null then " ↻{r:\(.resets)}" else "" end;

def text:
  (if .title == "" then "" else "\(.title | escaped) " end)
  + ([.windows[] | (if .label == "" then "" else "\(.label) " end) + (.left | percent(named_tone)) + countdown] | join(" "));

def coloured(tint):
  if .left == null or .left >= 40 then .value
  else "#[fg=\(.left | tint)]\(.value)#[fg=default]"
  end;

def money_text($windowed):
  if .kind == "reset" then "\(.count) reset\(if .count == 1 then "" else "s" end)\(.expires)" else
  (if .kind == "budget" and $windowed then "Extra " else "" end)
  + coloured(named_tone)
  + (if .kind == "balance" then " left" else "" end)
  end;

def money_graph: if .kind == "reset" then "+\(.count)\(.expires)" else coloured(tone) end;

def steps($cells): . * $cells / 100 | ceil;
def pairs: . as $all | range(0; length; 2) | $all[.:. + 2] | [.[0].left, (.[1].left // .[0].left), length == 1];
def drawn: . + "#[fg=default]#[bg=default]";

def ticks:
  [.[] | .left | "#[fg=\(tone),bg=colour238]" + (" ▁▂▃▄▅▆▇█" / "")[steps(8)]]
  | add | drawn;

def split:
  [ pairs as [$top, $bottom, $single]
    | ([range(6) as $i
        | (if $i < ($top | steps(6)) then $top | tone else "colour238" end) as $upper
        | (if $i >= ($bottom | steps(6)) then "colour238" elif $single then $bottom | tone else $bottom | shade end) as $lower
        | "#[fg=\($upper),bg=\($lower)]▀"] | add)
  ] | map(drawn) | join(" ");

def braille:
  [ pairs as [$top, $bottom, $single]
    | ([range(5) as $i
        | [ range(2) as $side
            | ($i * 2 + $side) as $dot
            | (if $dot < ($top | steps(10)) then [3, 24][$side] else 0 end),
              (if $dot < ($bottom | steps(10)) then [68, 160][$side] else 0 end) ]
        | [10240 + add] | implode] | add) as $dots
    | "#[fg=\([$top, $bottom] | min | tone),bg=colour238]\($dots)"
  ] | map(drawn) | join(" ");

def initials: .[0:1] | ascii_upcase;

def short:
  {"claude": "Cl", "codex": "Cx", "antigravity": "Ag"}[$id] // (($id | initials) + $id[1:2]);

def graph($style; $numbers):
  (.windows | sort_by(.minutes // {"5h": 300, "7d": 10080}[.label] // infinite))
  | (if $style == "ticks" then ticks elif $style == "split" then split else braille end)
  + (min_by(.left) as $worst
     | if $numbers and $worst.left < 40 then " " + ($worst.left | percent(tone)) + ($worst | countdown) else "" end);

def graphs($money; $style; $numbers):
  if . == [] and $money == [] then "\(short) -"
  else
    (if . == [] then []
     elif $id == "antigravity" and .[0].title != "" then
       [[.[] | "\({"Gemini": "Gm", "Claude": "3p"}[.title] // (.title[0:2] | escaped)) \(graph($style; $numbers))"] | join("  ")]
     else
       [[.[] | (.title | .[0:1] | escaped) + graph($style; $numbers)] | join(" ")]
     end) as $bars
    | (if $id == "antigravity" and (.[0].title // "") != "" then "" else "\(short) " end)
      + ($bars + [$money[] | money_graph] | join(" "))
  end;

def banked:
  .resetCredits
  | select(type == "object" and (.available | type) == "number" and .available > 0)
  | { kind: "reset",
      count: .available,
      expires: (.nextExpiresAt // "" | epoch | if . == null then "" else " ({e:\(.)})" end) };

def spent:
  if type == "object" and (.sessionCostUSD | type) == "number" and (.sessionCostUSD * 100 | round) > 0
  then "\($name | escaped) \(.sessionCostUSD | money("USD"; amount))"
  else "#hide"
  end;

(.[0] | if type == "array" then .[0] else . end) as $row
| if $source == "cost" then
    ($row | spent) as $line
    | (if $line == "#hide" then $line else "\($line) today" end), (range(6) | $line)
  else
    (if ($row | type) != "object" or $row.error then [[], []]
     else
       $row.usage // {}
       | [meters] as $meters
       | [$meters, balances($row.credits.remaining; $meters != []) + [$row | banked]]
     end) as [$meters, $money]
    | "\($name | escaped) " + (
        if $meters == [] and $money == [] then "-"
        else [($meters[] | text), ($money[] | money_text($meters != []))] | join(" · ")
        end),
      ((true, false) as $numbers | ("ticks", "split", "braille") as $style | $meters | graphs($money; $style; $numbers))
  end
