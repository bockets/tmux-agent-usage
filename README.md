# tmux-agent-usage

What is left of your coding agents' subscription limits, in the tmux status
bar: Claude Code, Codex and Antigravity.

    Claude 5h 88% 7d 3% · Fable 7d 21% | Codex 5h 86% 7d 29% | Agy Gemini 5h 88% 7d 74% · Claude 5h 100% 7d 100%

Each percentage is what is left of that window: green, yellow under 40% and red
under 15%. A model with a limit of its own follows its agent, such as `Fable`
above, and Antigravity shows each of its model groups.

| Shows | Meaning |
| --- | --- |
| `Claude ...` | The first read hasn't finished |
| `Claude -` | The limits could not be read |

## Money and resets

![Spend, a balance and reset times in the text and ticks styles](docs/money.png)

A provider's balance or spend follows its limits, when CodexBar reports one:

| Looks like | Meaning |
| --- | --- |
| `$12.30 left` | A prepaid balance, red at zero |
| `Extra $12/$50` | Spend against a budget |
| `€2.50 spent` | Spend with no budget |
| `Pi $4.20 today` | Today's spend, priced from local logs |

`pi` shows today's spend and is hidden while that is zero. Name any provider
as `claude:cost` for its spend from local logs, which for a subscription is
what the same tokens would cost on the API, not a bill.

Codex's banked limit resets show as `1 reset (2d)`, `+1 (2d)` in a bar style,\nwith the time left to use the next one.\n\nA limit under 40% left also shows the time until it resets, as `↻2h`.

## Styles

![The text, ticks, split and braille styles in a tmux status bar](docs/styles.png)

The picture is drawn from tmux's output for sample readings.

    set -g @agent_usage_style 'ticks'

| Style | Looks like | Reads as |
| --- | --- | --- |
| `text` | `Codex 5h 79% 7d 28%` | Percent left of each window |
| `ticks` | `Cx ▇▃ 28%` | A column per window, 5h then 7d: taller is more left |
| `split` | `Cx ▀▀▀▀▀▀ 28%` | One bar, the 5h window on top and the 7d window below it |
| `braille` | `Cx ⣿⡟⠛⠛⠀ 28%` | The same pair in finer steps, coloured by the lower window |

The bar styles need 256 colours, and shorten names: `Cl` is Claude, `Cx` Codex,
`Gm` Gemini, `3p` the Claude models in Antigravity, and `F` Claude's Fable
limit. A limit with one window fills both halves of its bar. A change of style
shows at tmux's next redraw.

## Needs

- tmux 3.0 or later, `bash`, `jq` and `perl`
- The [CodexBar](https://github.com/steipete/CodexBar) CLI:

      brew install steipete/tap/codexbar

- Each agent's own CLI, signed in: `claude`, `codex` and `agy`

## Install

Put `#{agent_usage}` where you want the line in `status-left` or
`status-right`, and give that side room: tmux cuts `status-left` at 10
characters and `status-right` at 40 unless you say otherwise.

    set -g status-right '#{agent_usage}'
    set -g status-right-length 200

Then load the plugin, after those lines.

With [TPM](https://github.com/tmux-plugins/tpm), and `prefix` + `I` to fetch it:

    set -g @plugin 'git@github.com:bockets/tmux-agent-usage'

Or clone it and run it yourself:

    run-shell ~/code/tmux-agent-usage/tmux-agent-usage.tmux

You can also skip the plugin file and call the script directly:

    set -g status-right '#(~/code/tmux-agent-usage/scripts/agent-usage.sh)'

## Options

| Option | What it does | Default |
| --- | --- | --- |
| `@agent_usage_providers` | The agents to show, in order | `claude codex antigravity pi` |
| `@agent_usage_interval` | Seconds before a reading is read again, at least 60 | `300` |
| `@agent_usage_codexbar` | The path of the CodexBar CLI | `codexbar` |
| `@agent_usage_fg` | The colour of the text around each percentage or bar | `default` |
| `@agent_usage_bg` | The background behind the line | `default` |
| `@agent_usage_style` | `text`, `ticks`, `split` or `braille` | `text` |
| `@agent_usage_numbers` | In a bar style, `low` shows a percentage under 40% and `never` hides it and the reset time | `low` |

    set -g @agent_usage_providers 'codex claude'
    set -g @agent_usage_interval '600'

Name each provider by itself: CodexBar's `all` and `both` are ignored. A
provider can name the source CodexBar reads it from, as `claude:oauth`. The
defaults are `claude:cli`, `codex:oauth` and `antigravity:cli`, and any other
provider CodexBar knows is read with `auto`. `pi` defaults to `cost`.

## Colours on a coloured bar

Green and yellow are hard to read on tmux's default green bar. Give the line a
dark background of its own, and name both colours so the line returns to them:

    set -g @agent_usage_fg 'white'
    set -g @agent_usage_bg 'black'
    set -g status-right '#[bg=black] #{agent_usage} #[default]'

Without `@agent_usage_fg`, the text takes the foreground of `status-style`.

## How it reads

The script prints the last reading from
`${XDG_CACHE_HOME:-~/.cache}/tmux-agent-usage` and returns at once. When a
reading is older than the interval, it starts one background refresh, which
runs for each old provider:

    codexbar usage --provider ID --source SOURCE --json

A read that takes over 60 seconds is stopped. Claude's takes about 12. tmux asks
for the line every `status-interval`, so a new reading appears within that long
of arriving.

Only the percentages and window names are kept. CodexBar's output also holds
account emails; it passes through a file that is already deleted when CodexBar writes
to it, so an interrupted read leaves nothing behind.

To see why a provider shows `-`, run its command above yourself.

## Tests

    tests/test.sh
