def span:
  if . == 300 then "5h"
  elif . == 10080 then "7d"
  elif type != "number" then ""
  elif . % 1440 == 0 then "\(. / 1440)d"
  elif . % 60 == 0 then "\(. / 60)h"
  else "\(.)m"
  end;

def window($named):
  select(type == "object" and (.usedPercent | type) == "number")
  | { label: ($named // (.windowMinutes | span)),
      minutes: .windowMinutes,
      left: ([([(100 - .usedPercent + 0.5 | floor), 0] | max), 100] | min) };

def meter($title; windows):
  [windows]
  | select(length > 0)
  | { title: $title, windows: . };

def meters:
  (.extraRateWindows // []) as $extras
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
      meter(""; (.primary, .secondary, .tertiary) | window(null)),
      ($extras[] | . as $extra | meter(.title // "" | sub("\\s+only$"; ""); $extra.window | window(null)))
    end;

def escaped: gsub("[\\r\\n]+"; " ") | gsub("#"; "##");

def named_tone: if . < 15 then "red" elif . < 40 then "yellow" else "green" end;
def tone: if . < 15 then "colour196" elif . < 40 then "colour220" else "colour40" end;
def shade: if . < 15 then "colour124" elif . < 40 then "colour136" else "colour28" end;

def percent($colour): "#[fg=\($colour)]\(.)%#[fg=default]";

def text:
  (if .title == "" then "" else "\(.title | escaped) " end)
  + ([.windows[] | (if .label == "" then "" else "\(.label) " end) + (.left | percent(named_tone))] | join(" "));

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
  + (([.[].left] | min) as $worst
     | if $numbers and $worst < 40 then " " + ($worst | percent(tone)) else "" end);

def graphs($style; $numbers):
  if . == [] then "\(short) -"
  elif $id == "antigravity" and .[0].title != "" then
    [.[] | "\({"Gemini": "Gm", "Claude": "3p"}[.title] // (.title[0:2] | escaped)) \(graph($style; $numbers))"] | join("  ")
  else
    "\(short) " + ([.[] | (.title | .[0:1] | escaped) + graph($style; $numbers)] | join(" "))
  end;

(.[0] | if type == "array" then .[0] else . end) as $row
| (if ($row | type) != "object" or $row.error then [] else [$row.usage // {} | meters] end) as $meters
| "\($name | escaped) " + (if $meters == [] then "-" else [$meters[] | text] | join(" · ") end),
  ((true, false) as $numbers | ("ticks", "split", "braille") as $style | $meters | graphs($style; $numbers))
