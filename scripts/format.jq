def span:
  if . == 300 then "5h"
  elif . == 10080 then "7d"
  elif type != "number" then ""
  elif . % 1440 == 0 then "\(. / 1440)d"
  elif . % 60 == 0 then "\(. / 60)h"
  else "\(.)m"
  end;

def percent:
  (if . < 15 then "red" elif . < 40 then "yellow" else "green" end) as $colour
  | "#[fg=\($colour)]\(.)%#[fg=default]";

def window($named):
  select(type == "object" and (.usedPercent | type) == "number")
  | ($named // (.windowMinutes | span)) as $label
  | ([([(100 - .usedPercent + 0.5 | floor), 0] | max), 100] | min) as $left
  | (if $label == "" then "" else "\($label) " end) + ($left | percent);

def meter($title; windows):
  [windows]
  | select(length > 0)
  | (if $title == "" then "" else "\($title | gsub("#"; "##")) " end) + join(" ");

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

(.[0] | if type == "array" then .[0] else . end) as $row
| (if ($row | type) != "object" or $row.error then [] else [$row.usage // {} | meters] end) as $meters
| "\($name | gsub("#"; "##")) " + (if $meters == [] then "-" else $meters | join(" · ") end)
