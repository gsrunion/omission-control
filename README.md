# Omission Control

Omarchy + Mission Control = Omission Control. The name was too good to pass up.

A Mac-style Mission Control overlay for [Omarchy](https://omarchy.org) / Hyprland,
built as an Omarchy shell plugin.

Every workspace on your screen at once, arranged into **groups** — and a group is
not a tag, it is a *mode of operation*. "Day job", "Comms", "Shop" each get a row;
the spaces in that row are the rooms you work in while you are in that mode.
Click a window and you are there. Drag a window onto another space and it moves.
Drag a space's header strip onto another row and it joins that mode.

```
Omission Control  eDP-1      3 groups · 10 spaces · 6 windows              +
┌────────────┐ ┌─1 pi ─────┐ ┌─2 ──────────┐
│ Day job    │ │ ▒▒▒▒▒▒▒▒▒ │ │ ▒▒▒▒▒▒▒▒▒  │        live previews, no screenshots
│ 2 spaces   │ └───────────┘ └─────────────┘
├────────────┤ ┌─3 ─────┐ ┌─4 ─────┐ ┌─5 ────┐
│ Comms      │ │ ▒▒▒▒▒▒ │ │ ▒▒▒▒▒▒ │ │ empty │
│ 1 space    │ └────────┘ └────────┘ └───────┘
├────────────┤ ┌─6 ─────┐ ┌─7 ─────┐
│ Default    │ │        │ │        │
│ 5 spaces   │ └────────┘ └────────┘
```

## Why another overview plugin

Hyprland already has workspace indicators, and Omarchy ships an overview. What
this adds is the **group row as the primary unit**. Workspaces are numbered, which
is great for a machine and poor for a brain: `7` does not tell you what you are
supposed to be doing on it. A row named *Comms* does. The group is derived from
where you are standing — walk onto space 3 and you are in Comms — so there is no
separate "mode" switch to forget to flip.

Design rules this plugin holds to:

- **Membership follows the space you are on.** No mode toggle, no state to drift.
- **Nothing is hidden.** A space with no windows still shows, so the grid is
  stable and space 7 is always in the same place.
- **The keyboard is the fast path.** `Enter` to go, arrows to move, `1`–`0` to
  jump. The mouse is for dragging, which is the only thing that is fiddly to
  describe in keys.
- **Your layout is data, not compositor state.** Groups live in one JSON file you
  can back up, sync, or edit in a text editor.
- **Nothing is destroyed quietly.** Deleting a space or a group that still has
  windows open asks first, and says how many windows it is about to close.

## Install

Requirements: Omarchy (the `omarchy` shell, Quickshell 0.3+), Hyprland.

There is no plugin registry to submit to; Omarchy installs plugins straight from
git, so the repository *is* the distribution channel:

```sh
omarchy plugin add https://github.com/gsrunion/omission-control.git --enable
omarchy restart shell
```

That clones the repo, reads the id out of `manifest.json`, drops it in
`~/.config/omarchy/plugins/gsrunion.omission-control`, and asks where on the bar
to put the widget. Because it is a git checkout, `omarchy plugin update` pulls
newer commits later. A manual clone works too, and is what to use if you want to
hack on it:

```sh
git clone https://github.com/gsrunion/omission-control \
  ~/.config/omarchy/plugins/gsrunion.omission-control
omarchy plugin enable gsrunion.omission-control
omarchy restart shell
```

Then bind it to a key. In `~/.config/hypr/hyprland.lua`:

```lua
omarchy.bind({ "SUPER", "UP", "Omission Control",
  function() omarchy.shell.toggle("gsrunion.omission-control") end })
```

Or add the **Omission Control** bar widget to the bar (Omarchy → Bar → edit) and
click it.

Or put it in the Omarchy menu. Add to
`~/.config/omarchy/extensions/omarchy-menu.jsonc`:

```jsonc
"omission-control": {"icon":"","label":"Omission Control",
  "description":"Every workspace, grouped into modes of operation",
  "aliases":["mission","groups","modes","overview"],
  "action":"omarchy-shell shell toggle gsrunion.omission-control"},
```

It then appears in the Super menu, and `omarchy menu summon omission-control`
opens it from a script.

## Using it

| Key | |
| --- | --- |
| `Enter` | go to the selected space (or focus the selected window) |
| `← ↑ → ↓` | move between spaces and rows |
| `Tab` / `Shift+Tab` | next / previous space, across rows |
| `1`–`9`, `0` | jump to space 1–10 in the selected row's group |
| `n` | new group |
| `r` | rename the selected group |
| `m` | move the selected space to another group (arrows, then `Enter`) |
| `p` | which apps live in this space — pin and unpin (arrows, `Enter` toggles, `p`/`Esc` closes) |
| `Delete` | delete the selected space — asks first if it has windows |
| `x` | delete the selected group and every space in it — asks first |
| `/` | filter windows by title |
| `Esc` | close (once more to leave filter mode, or to back out of a menu) |

With the mouse:

- **Click a window** — focus it and close the overlay.
- **Drag a window** onto a space card — move the window there.
- **`📌` on a window** (top right, on hover) — pin its app to the space it is in,
  so every future window of that class lands there. Click it again to let go.
- **Drag a space's header strip** onto another row — move that space to the group.
- **`⤢` on a space** — the same thing as a menu, if dragging is not your thing.
- **`✕` on a space** — delete it. If windows are open on it you are asked first,
  because closing them cannot be undone.
- **`🖉` `📌` `⤢` `✕` on a space** — name it ("pi", "mail", "the CAD one"), say
  which apps live there, move it to another group, or delete it. Double-clicking
  the strip names it too.
- **`🖉` `+` `🗑` on a group** — rename it, give it another space, or delete the
  group and every space in it (asked first, same rule). `+` looks for a space
  with nothing in it, so a new space is an empty room and not somebody else's
  workspace with its windows still in it. Spaces leave a group one at a time,
  with `⤢` or a drag onto another row; a group that loses its last space ends
  with it, because a mode with no room in it is not a mode.
- **`↺` on the Default row** — bring back the spaces you deleted on this monitor.
- **`+` on the Default row** — an empty space that belongs to no group.
- **Typing a name** — the old name arrives selected, so typing replaces it.
  `Enter` keeps it, `Esc` or a click anywhere else throws it away, so a
  half-typed name never lands in the config.
- **`+` in the header** — new group.

A space you delete is not unbound from Hyprland, it is hidden: the slot stops
being drawn until you bring it back with `↺`. If a window lands on a hidden space
it reappears by itself — a space with windows on it is never hidden.

### Which spaces exist

Hyprland makes a workspace whenever something asks for one and forgets it when it
empties, which is a poor basis for a room you meant to keep. The view is driven
by this file instead: a space is drawn because a group lists it, because the
`defaultSlots` list lists it, or because a window is actually on it. Nothing else
appears. A reload does not repopulate ten empty spaces, and an empty space you
made on purpose does not vanish when you look away.

`minSpaces` is the one concession to Hyprland's habit: set above zero, the view
keeps handing out empty slots until the monitor shows that many.

Groups can be pinned to one monitor (a group that belongs to your ultrawide will
not clutter the laptop). A group pinned to another monitor draws no row here, and
neither does one whose every space has been deleted on this one — the space is
still on the other screen, and `↺` on this one brings it back.

### Which block of ten

Hyprland numbers workspaces from one across the whole desktop, so a two-monitor
setup needs each monitor to own a block of ten: `1–10` here, `11–20` there.
Omarchy hands those blocks out itself and records the hand-out in
`~/.local/state/omarchy/monitor-workspaces`, which is what its own bar reads.
Omission Control reads the same file. Hyprland's *workspace rules* say nothing
about any of this, and on an Omarchy box there are none, so a plugin that asks
them comes back with nothing and puts every monitor in block 1 — which is how a
whole ultrawide can be missing from the view while the bar shows it perfectly.
If the file has not been written yet, the block a monitor's own focused workspace
sits in is used instead.

### Which apps live where

A space can claim an app: *Blender lives in CAD, space 7*. When a window opens,
its class is asked who claims it and the window is sent to that space — so the
claim is what puts a layout back together after a reboot, since whatever
autostarts arrives through the same door. Claims are enforced as windows appear,
by this plugin, at runtime: nothing is written to Hyprland's config and no
`windowrule` is involved.

A claim belongs to the space, so it walks with the space: dragged into another
group it goes there, released to Default it waits in Default, and only deleting
the space lets go of it. A claim whose space has been hidden on the monitor the
window arrived on is skipped rather than guessed at — a window sent to a hidden
space is a window that has vanished.

Windows that were already open when the shell started are left where they are: a
claim says where an app belongs, not that it should be chased. `applyRules` is
the manual sweep for a window that arrived before the shell did.

Open the list with `p` on a space, or `📌` on a window. The list is what the space
claims plus what is standing in it, so the same menu pins what is already there
and lets go of what was claimed before; it stays open after a choice, because a
space usually claims more than one app. A claim may end in `*` or `?`
(`org.kde.*`), and up to eight fit on a space.

## Configuration

Settings and groups are stored in `~/.config/omarchy/omission-control.json`:

```json
{
  "version": 1,
  "settings": {
    "previews": "live",
    "titles": true,
    "wallpaper": true,
    "empty": true,
    "special": true,
    "dim": "medium",
    "density": "comfortable",
    "minSpaces": 0
  },
  "groups": [
    {
      "name": "group1",
      "label": "Day job",
      "color": "#7aa2f7",
      "monitor": "",
      "slots": [1, 2, 3],
      "names": { "1": "pi" },
      "apps": { "2": ["firefox", "org.signal.Signal"] }
    }
  ],
  "spaces": { "7": "the CAD one" },
  "apps": { "7": ["blender"] },
  "defaultSlots": [7],
  "hidden": { "eDP-1": [5] }
}
```

| Setting | Values | |
| --- | --- | --- |
| `previews` | `live`, `icon`, `off` | live screen copies, app icon, or nothing |
| `titles` | bool | show each window's title under its preview |
| `wallpaper` | bool | keep the desktop wallpaper behind the dim |
| `empty` | bool | show spaces that have no windows |
| `special` | bool | show Hyprland scratchpads |
| `dim` | `subtle`, `medium`, `strong` | how far the desktop is dimmed |
| `density` | `compact`, `comfortable`, `large` | target card width |
| `minSpaces` | 0–10 | empty spaces to keep spare per monitor; 0 means the lists are the whole set |

Writes go through `bin/mc-config`, which writes to a temporary file and renames
it into place, refuses any path that is not inside `~/.config`, and holds an
advisory lock while it does, so two things editing the file at once cannot both
report success while one of their edits vanishes. The copy being replaced is kept
as `omission-control.json.bak`, and the two before that as `.bak.1` and `.bak.2`.

Nothing is written until the file has been read once, and a file that is not a
JSON object is not written over at all: a config that cannot be parsed is reported
and left alone, because an empty table written over a good one is how groups
disappear. A write that fails is retried on the next change rather than believed.

Editing the file by hand is fine — changes are picked up as they happen.

`name` is the stable id (what scripts address); `label` is what you see. Rename
freely, the id does not move. `spaces` holds the names of spaces that are in no
group, `apps` the apps they claim, and `hidden` the slots deleted on each
monitor. A group's own `names` and `apps` are keyed the same way, by slot.

## Scripting

Everything the UI can do is also an IPC call, so a Lua keybind, a script, or an
agent can drive it. Arguments are passed one per word, bare:

```sh
omarchy-shell gsrunion.omission-control open
omarchy-shell gsrunion.omission-control toggle
omarchy-shell gsrunion.omission-control focusGroup group1
omarchy-shell gsrunion.omission-control focusSpace group1 2
omarchy-shell gsrunion.omission-control newGroup Comms
omarchy-shell gsrunion.omission-control renameGroup group1 "Day job"
omarchy-shell gsrunion.omission-control recolorGroup group1 "#9ece6a"
omarchy-shell gsrunion.omission-control addSpace group1 eDP-1
omarchy-shell gsrunion.omission-control nameSpace group1 2 mail
omarchy-shell gsrunion.omission-control moveSpace 7 group2
omarchy-shell gsrunion.omission-control deleteSpace 7 eDP-1
omarchy-shell gsrunion.omission-control deleteGroup group2
omarchy-shell gsrunion.omission-control showAllHidden eDP-1
omarchy-shell gsrunion.omission-control pin group1 2 firefox
omarchy-shell gsrunion.omission-control unpin group1 2 firefox
omarchy-shell gsrunion.omission-control pinned group1 2
omarchy-shell gsrunion.omission-control applyRules
omarchy-shell gsrunion.omission-control set previews icon
omarchy-shell gsrunion.omission-control config
```

`focusGroup` is the interesting one for a keybind: it jumps to the first space of
a mode, which is a one-key switch between ways of working. `addSpace` takes a
monitor because "empty" is per monitor: it claims a space with no windows on it
and, if that space had been deleted, brings it back.

`pin` and `unpin` claim an app for a space and let it go; the group `""` is the
Default row. `pinned` answers with the space's claims as JSON, and `applyRules`
places the windows that were already open when the shell started and answers with
how many it moved.

`deleteSpace` and `deleteGroup` are the ones that ask before closing windows. A
script that has already decided can answer for the overlay:

```sh
omarchy-shell gsrunion.omission-control deleteSpace 7 eDP-1
omarchy-shell gsrunion.omission-control answerConfirm true
```

## How it is put together

```
MissionControl.qml   the model: groups, settings, drag state, all actions
Surface.qml          one fullscreen panel per monitor; keyboard, layout, drag ghost
GroupRow.qml         one row: the group's label box and its spaces
SpaceCard.qml        one space: header strip + window previews
WindowTile.qml       one window: live copy or icon, draggable
Confirm.qml          the dialog in front of anything that closes windows
Header.qml Footer.qml IconButton.qml BarWidget.qml
Groups.js            the group model — pure JS, no Qt, fully unit-tested
Model.js             live Hyprland state -> rows; geometry; dispatch strings
bin/mc-config        atomic, path-checked config writer
tests/               node --test, no Qt needed
```

The two `.js` files are `.pragma library` scripts with no Qt dependency, which is
why the interesting logic is testable:

```sh
node --test tests/
```

`tests/harness.cjs` loads them into a bare `vm` context so the same code the
shell runs is what the tests run.

### Vendored code

Geometry and Hyprland-reading helpers in `Model.js` (`monitorFrame`,
`windowRect`, `toplevelEntry`, `stackOrder`, `windowsOf`, `boundWorkspaceIds`,
`bestGrid`, …) are adapted from [`moorgrove.overview`](https://github.com/moorgrove)
by moorgrove, MIT-licensed, and are marked as vendored where they appear. The
row/group model, the drag architecture, the config format, and all QML are
original to this plugin.

## Status

Version 0.1.0 — working, used daily on a laptop + ultrawide, but young. Known
rough edges:

- Settings are edited by hand or over IPC; there is no settings panel in the UI.
- Hot reload of the plugin inside a running shell is unreliable — restart the
  shell after editing (`omarchy restart shell`).
- Live previews cost GPU. `set previews icon` if your laptop gets warm.
- A group's colour is chosen for you; there is no colour picker yet beyond
  `recolorGroup`.

## Licence

MIT — see [LICENSE](LICENSE).
