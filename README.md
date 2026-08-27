# Agent Usage Dashboard

One bar icon and one panel for every supported coding subscription on the machine.
The panel is strictly a display: it watches the usage records that
`omarchy-agent-usage-update` writes to `~/.local/state/omarchy/agents/usage/`
and draws whatever appears there. `Panel.qml` owns the bar button and the
popup; `Main.qml` discovers and watches the records (and handles the optional
cross-device aggregation); `Agent.qml` is the per-record file watcher.

## Install

```bash
omarchy plugin add https://github.com/YehudaGurovich/omarchy-agent-usage-dashboard-plugin.git --enable --yes
```

The plugin needs Omarchy Quattro with the stock agent-usage collectors and
Python 3. Each provider also needs its own installed and authenticated command
or account credentials before it can report usage.

To disable or remove it:

```bash
omarchy plugin disable yehuda.agents
omarchy plugin remove yehuda.agents --yes
```

## Panel

- **All usage overview** — today's tokens, all recorded tokens, the last
  30-day total, and daily token averages for the last 7 and 30 calendar days.
  Week and Month views chart daily totals; Year charts the current month and
  prior 11 calendar months. The overview also shows company shares and a
  complete cross-company model ranking. Models with the same stable id merge
  only inside the same company. Expanded company rows use capitalized machine
  names for Claude and Codex accounts.
- **View switch** — machine-first account buttons, with **All** first for the
  overview. Every provider button shows its logo. Claude and Codex buttons add
  the capitalized machine name on one line, such as `Omarchy` or `Lumon`; the
  tooltip adds the provider name. An account turns yellow at 75% used and red
  at 95% used. The status color stays visible when its view is selected; only
  the button fill identifies the selection. Use `h`/`l`, Tab/Shift+Tab, or a
  button to change views.
- **Reconnect** — the button in the top-right corner reruns every enabled
  local collector and every known remote account pull. It spins until all
  refreshes finish.
- **Hero** — the overview scope, or the selected tool with its capitalized
  machine name and plan, such as `Claude (Lumon)` or `Codex (Omarchy)`. Auth
  and endpoint problems replace the account's plan line and repeat in a card.
- **Limits** — the percentage of each allowance used, a matching meter, and
  the time until the session or weekly window resets. Limits appear only in
  an account view; they are never aggregated. Codex also shows the number of
  available rate-limit resets and the soonest expiry date reported by its app
  server. Its **Use** action confirms before it consumes the available reset
  with the earliest future expiry, then refreshes the account limits.
- **Balance** — prepaid agents report a credit ledger instead of limits:
  remaining credit, a fuel-gauge meter that drains toward empty, and
  funded-versus-spent detail. Balances also stay account-only.
- **Usage chart** — Week and Month show one row per day; Year groups the last
  12 months into monthly rows. Each row shows its period, relative bar, and
  token total. The current day or month is bolded. Hover today for its prompt
  and session count.
- **Tokens by model** — tokens per model with the bar behind each row scaled
  to the heaviest model, the same way the weekly chart scales to its busiest
  day. Account views show the four heaviest models. The overview shows the
  full ranking with company and percentage of all recorded tokens. Hover for
  the input / output / cache split.

A subscription appears only when it is enabled in settings and has actually
recorded usage — on this machine or on a synced one. The view row contains
**All** plus one button per such account. With none, the module leaves the bar
entirely rather than sitting there with nothing to say. A CLI installed
mid-session shows up at the next refresh, so nothing polls the disk waiting
for it.

That self-hiding is why the widget can stay in the bar layout: a machine
that has never run a supported coding tool draws nothing, and the icon arrives on
its own the first time a scan finds usage. Drop it with
`omarchy plugin disable yehuda.agents`.

## Data

Each agent is one JSON record in `~/.local/state/omarchy/agents/usage/`,
written by `omarchy-agent-usage-update`. That command runs one
`omarchy-agent-usage-<agent>` collector per agent; the widget invokes it
on its refresh timer and whenever you ask for a refresh, and picks up any
record that lands in the directory regardless of who wrote it.

The plugin keeps up to 366 days of each record's daily totals under
`~/.local/state/omarchy/agents/usage/history/`. A new install seeds this
history from the dates already supplied by each collector, then fills the
Month and Year views as daily refreshes run. Until a period is complete, the
chart states how many days are available and the monthly summary uses only
those dates. The history is local usage state, not configuration, and is not
included in the dotfiles backup.

Adding an agent therefore never touches this plugin: ship a collector that
prints the stock Omarchy record contract, and the panel gains an account
view. An `assets/<id>.svg` mark is optional —
with an `assets/<id>-light.svg` twin if the mark needs a dark variant for
light surfaces — and the bar glyph stands in when there is none.

Records can declare `companyId`, `companyName`, `accountId`, and
`accountName`. The overview uses those stable ids to group accounts and to
merge equal model ids inside one company. Existing records remain valid:
Claude, Codex, and Fireworks ids have built-in company fallbacks, and the
record id is the account fallback.

### Remote accounts

Remote-account pulling is optional and is not installed by the marketplace
package. It requires OpenSSH, a user-managed `agent-usage-pull` command, and
matching `agent-usage-pull@.service` and `.timer` systemd user units. The local
dashboard and sync-folder aggregation do not need this setup.

A Claude account on another machine gets its own account view by pulling its record
over SSH: `agent-usage-pull <host>` (in `~/.local/bin`) pipes the stock
claude collector into the remote host's python3 — nothing installed there —
rewrites the record's id/name to `claude-<host>` / `Claude (<Host>)`, and
drops it in the usage directory. Its view button shows the provider logo and
host on one line; the tooltip shows `<Host> (Claude)`. The
`agent-usage-pull@<host>.timer` systemd user unit runs it every 10 minutes.
Limits come from the remote account's own credentials. On SSH failure the
last record stays and the account view reports "No sync since <time>".

The reconnect button starts the same `agent-usage-pull@<host>.service` for
each remote record already in the usage directory. This keeps manual and
timer-driven pulls on one systemd service path.

| Collector | Limits | Local stats |
|---|---|---|
| `claude` | Anthropic's OAuth usage endpoint (5-hour session + 7-day weekly) | `~/.claude/projects` transcripts, opencode sessions on an Anthropic provider, plus `stats-cache.json` and `history.jsonl` as fallback |
| `codex` | The Codex app-server RPC | native Codex CLI session files (plus pi and opencode sessions) |
| `fireworks` | Estimated prepaid balance: configured funding minus rated account costs | Fireworks billing API, grouped by day and model for the last 30 days |

Claude limits need a signed-in CLI; without credentials the panel says so and
falls back to local stats only. A non-default Claude directory is honored via
`CLAUDE_CONFIG_DIR`, Codex via `CODEX_HOME`. Fireworks reads
`FIREWORKS_API_KEY` and `FIREWORKS_ACCOUNT_ID` first, then
`~/.fireworks/auth.ini` (which `firectl set-api-key` creates), then the key
opencode stores in `~/.local/share/opencode/auth.json` when Fireworks is
signed in there.

The local refresh wrapper also provides a narrow Codex compatibility shim.
It maps the removed app-server approval value `untrusted` to `never` before
it runs the installed Codex binary; all other arguments pass through.

### Fireworks balance

The collector first asks the account's `:getBalance` endpoint for the real
prepaid ledger. That endpoint exists but is permission-gated, and as of
August 2026 no console-issued API key passes it — Fireworks appears to
reserve it for the dashboard session. The probe stays because it is cheap
and the live figure lights up automatically if Fireworks ever opens it to
keys. Until then the collector falls back to estimating the balance from
configuration in `~/.config/omarchy/agents/fireworks.json`:

```json
{
  "accountId": "",
  "fundedAmount": 20,
  "fundedAt": "2026-07-01"
}
```

Set `fundedAmount` to the credits purchased and optionally `fundedAt` to the
purchase date; with no date, the collector uses the account creation time. It
subtracts rated account costs and the panel labels the result as estimated.
For a later top-up, increase `fundedAmount` by the new credit while keeping
the original `fundedAt`, so both the funding and spend still cover the same
period. `accountId` only matters when one API key can access several
accounts. Without a configured `fundedAmount` the account view still shows token
usage, just no balance. With a live ledger, `fundedAmount` is optional and
only adds the meter and the spent-of-funded line under the real figure.

## Interactions

- Bar icon: left = panel, right = launch agent, middle = next view. It turns
  yellow when any account is at least 75% used and red when any account is at
  least 95% used. Yellow and red account counts sit over the icon without
  widening its bar slot; the open-panel line spans the full icon canvas.
- Panel: Tab/Shift+Tab or `h`/`l` switch view, `j`/`k` scroll, the top-right
  button, `r`, or Enter refresh every enabled collector; Esc closes.
- IPC: `omarchy-shell omarchy.agents <open|close|toggle|refresh|next>`.
  `next` opens the panel when it is closed and cycles views when it
  is open, always on the open (or focused) monitor's copy — bound to
  Super+Alt+CapsLock in `~/.config/hypr/bindings.lua`.

## Settings

Settings live in the widget's entry in `~/.config/omarchy/shell.json`. The
top-level keys can be set with
`omarchy bar set yehuda.agents <key> <value>`:

| Key | Default | What it does |
|---|---|---|
| `refreshIntervalSec` | `900` | How often the usage records regenerate |
| `syncMode` | `"Off"` | `"On"` writes this machine's snapshot and merges the others |
| `syncDir` | `""` | A folder synced by Syncthing, Dropbox, rsync, … |
| `syncFileName` | `<hostname>.json` | This machine's snapshot file |
| `syncDeviceId` | hostname | Stable device name inside the snapshot |

Numbers need `--json`, or they land in `shell.json` as strings:

```bash
omarchy bar set yehuda.agents refreshIntervalSec 300 --json
omarchy bar set yehuda.agents syncDir '~/Sync/agent-usage'
```

Per-agent enablement is nested, and `set` writes its key literally rather
than walking a dotted path — so pass the whole `providers` object as JSON (or
edit `shell.json` directly):

```bash
omarchy bar set yehuda.agents providers '{
  "claude": { "enabled": true },
  "codex": { "enabled": false },
  "fireworks": { "enabled": true }
}' --json
```

`enabled` defaults to `true` for every discovered agent; set it to `false` to
hide a subscription that is installed. Disabled agents are also skipped when
the records regenerate.

With `syncMode` on, every `*.json` snapshot in `syncDir` is merged, so today,
the last 7 days, and the all-recorded totals cover every machine you code on —
active days are unioned by date rather than summed. Rate limits stay
per-account and are never merged. A record may declare `"scope": "account"`
when its stats are account-global rather than machine-local (Fireworks'
billing API); those merge by taking the widest value instead of summing, so
the same account synced from two machines is not counted twice.

"All recorded" is not a lifetime claim. The Codex collector only reads native
session files touched in the last 30 days, and Fireworks requests the last 30
days from its billing API. Claude covers every transcript still on disk.
Percentages are shares of recorded input, output, and cache tokens, not shares
of cost or compute.

## License

MIT. This plugin is based on Omarchy's agents panel. The provider names and
logos remain the property of their respective owners.
