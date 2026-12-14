# GitHub Pulse

An Omarchy shell bar plugin for GitHub. The bar pill shows today's contribution count, or the number of items that need you. Click it to open a card with:

- today, this week (Sunday to Saturday) and this month as three tiles, with the current streak and the best streak
- items that need you: review requests, failing CI, requested changes, mentions. Mark one or all of them read to clear them; GitHub notifications are marked read on GitHub too, and an item comes back if it changes again
- your last 5 repos, with their status and actions to open them on GitHub or in T3 Code

It uses your existing `gh` CLI login. Authenticate first:

```sh
gh auth login
```

## Install

```sh
omarchy plugin add https://github.com/devsouhardo/omarchy-gh-plugin.git --enable
```

## Toggle with a hotkey

```sh
omarchy-shell shell toggle souhardo.github-pulse
```

Bind that command to a key in your Hyprland config to open or close the card.

## Editing

The shell loads the plugin from `~/.config/omarchy/plugins/souhardo.github-pulse/`. Restart the shell after editing any plugin file.

## Tests

```sh
python3 -I test_gh_pulse.py
```

## License

MIT
