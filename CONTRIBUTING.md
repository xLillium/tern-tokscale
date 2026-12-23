# Contributing

Bug reports, ideas and pull requests are welcome. For anything bigger than a fix, open an issue first so we can agree on the shape.

## Set up

```sh
git clone https://github.com/xLillium/tern-tokscale && cd tern-tokscale
tern plugin link .        # runs from this folder and reloads when you save
tern plugin types .       # writes tern.d.luau for your editor (not committed)
```

To work on made-up numbers, put `demo/bin` first on the `PATH` Tern starts with. It needs [Node.js](https://nodejs.org).

## Where things are

| | |
| --- | --- |
| `host.luau` | The block: its state, keys, and what surrounds the pages |
| `window.luau` | The palette command that opens tokscale's TUI |
| `views/` | One module per page, plus the limits and the race chart they share |
| `lib/store.luau` | Runs tokscale, parses, keeps and refreshes. The only module that does |
| `lib/insight.luau` | Forecasts, comparisons, names and formats. Pure, so it is what we test |
| `lib/ledger.luau` | Rows by project, model, agent and session |
| `lib/el.luau` | Small building blocks for the views |
| `tokscale.css` | Every style. Classes start with `k-` |
| `demo/` | The stand-in CLI |
| `film/` | The launch film and its score |

## Before you open a pull request

```sh
stylua --check .
luau tests/insight.luau
PATH="$PWD/demo/bin:$PATH" tern plugin test .
```

CI runs the same, and type-checks with luau-lsp. Commits follow [Conventional Commits](https://www.conventionalcommits.org).

A few things this block holds to:

- **Numbers are honest.** Partial days are compared with partial days, a missing price is not a failure, and a forecast we can't make is not shown as good news.
- **Color means something.** Ink is data, the accent is now or picked, amber will run out, red has. There are words beside every color.
- **Everything has a finger-sized way in,** and nothing is only on hover.
- **Size by container, not device**: `@container app`, since one block can be on a desktop and a phone at once.

## Images

Screenshots and the film live on the [`media`](https://github.com/xLillium/tern-tokscale/tree/media) branch: `tern plugin install` copies the whole default branch, so it stays small. Take new ones on demo data only.
