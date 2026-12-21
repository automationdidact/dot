# USAGE — the commands and keys in dot

What each command is for, when I run it, and what to expect. Grouped by the job, not by the file.
Deeper detail lives with each project: `projects/<project>/CLAUDE.md` and `CHANGELOG.md`.

---

## 1. My workday rhythm (work laptop, WSL2)

| When       | Command                            | What it does                                                                                                                                                         |
|------------|------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Morning    | `sunrise ~/repos/gtd-professional` | Pulls my work org repo from GitHub and shows anything uncommitted.                                                                                                   |
| Morning    | `calendar-sync`                    | Reads my calendar from classic Outlook and writes `~/repos/gtd-professional/calendar.org` for the agenda.                                                            |
| Morning    | `em`                               | Opens Emacs (starts it in the background if it isn't running).                                                                                                       |
| Any time   | `sync`                             | Every repo: pulls what is safe, pushes what is safe, relinks dot if it changed, and says what needs a restart. `repos check` first if I want to look before leaping. |
| End of day | `sunset ~/repos/gtd-professional`  | Commits and pushes to GitHub. `sunset --dry-run` first shows what would be pulled and committed.                                                                     |

### `sunrise [repo]` and `sunset [repo]`
Live in `nushell/.local/share/nushell/vendor/autoload/git-routines.nu`, so they exist in every shell once the `nushell` package is stowed. Aliases: `snrs`, `snst`.

- **Opt-in:** `sunrise` and `sunset` only work in repos named in `git-routines.nuon` (beside `git-routines.nu`): today `gtd-personal`, `gtd-professional`. Anywhere else they refuse before they fetch or pull, so team repos such as `terraform-aws` are always pulled and pushed by hand. Opting a repo in is one new line in that file.
- `sunrise` steps: opt-in check → pull (`--ff-only`: forwards or stop, never a merge commit) → list uncommitted changes.
- `sunset` steps: opt-in check → fetch → stop if the remote has changed *and* I have local changes → stage → commit (`sunset: <date time>`) → push → mirror.
- `sunset -m "message"` uses my own commit message.
- `sunset --dry-run` (`-d`): fetches, then lists every file that would be committed and pushed, and what a mirror would copy; it commits, pushes and copies nothing.
- **Mirror (optional, off for gtd-professional):** a repo with a `.sunset.nuon` like `{mirror: "/mnt/c/…/folder", exclude: ["prompts"]}` also gets its working files (never `.git`) copied there with rsync after pushing. `sunset-files [repo]` lists every file a mirror would hold and whether git tracks it. My work repo has no `.sunset.nuon`: GitHub only.

### `calendar-sync [--back 7] [--ahead 28] [--to path]`
In `vendor/autoload/outlook-calendar.nu`. Needs **classic Outlook** installed on the Windows side (new Outlook has no programming interface). Windows starts classic Outlook in the background when asked; I don't need to use it.

- Nothing is published and nothing leaves the laptop: it reads the Outlook I'm signed in to.
- `calendar.org` is rebuilt every run. I never edit it, and it is in `.gitignore`, so it stays on this laptop and never reaches GitHub.
- "Classic Outlook is not available" → install or enable *Outlook (classic)* and open it once to set up the profile.

### `em [files…]`
In `vendor/autoload/emacs.nu`. `emacsclient --create-frame --no-wait --alternate-editor=''`.
- If the window vanishes (lid closed, WSLg restarted), type `em` again: the buffers are still there.
- `C-x C-c` closes only the window. Stop Emacs completely: `emacsclient -e '(kill-emacs)'`.
- Use the Lucid build in WSL: `sudo apt install emacs-lucid` (it replaces `emacs-gtk`; GTK builds must exit when their display disappears).

---

### Moving around: `g` and `repos`
In `vendor/autoload/places.nu`. Every git repo directly under `~/repos` is a place, named after its folder; `~/.config/nushell/places.nuon` (in dot: `nushell/.config/nushell/places.nuon`) adds the others (`repos`, `tasks`, `emacs`, `nuconf`, `transcripts`). Only places that exist on this machine are offered.

| Command | What |
|---|---|
| `g` | A fuzzy list of my places: type a few letters, Enter goes there, Esc stays put |
| `g dot` | Straight there. Tab completes names; a unique start is enough (`g tr` → transcripts). Not a place? An ordinary folder here, in `~` or in `~/repos` still works |
| `repos` | Every repo at a glance without going there: a plain-English verdict (`up to date`, `2 to push`, `diverged: 1 to pull, 1 to push`), branch, uncommitted changes, behind/ahead, and `fetched` (how old those numbers are) |
| `repos -f` | The same after fetching, so "behind" is current |
| `repos check [repo]` | Fetches, then a dry run: would a pull be `safe (fast-forward)`, `blocked: uncommitted changes to …`, `diverged: would merge cleanly` or `diverged: would conflict in …`? Would a push be `safe` or need `pull first`? Changes nothing (the merge is rehearsed in memory by `git merge-tree --write-tree`, Git 2.38+) |
| `repos show <repo>` | From any folder: what is uncommitted, and which commits and files are waiting to push and to pull. `--diff` (`-d`) prints the changed lines |
| `repos pull [repo]` | Pull every repo (or one), fast-forward only (never a merge), with the result for each |
| `repos push [repo]` | Push every repo (or one) where `repos check` says it is safe; the others say why not. A notes repo (`commit` in `autosync.nuon`) with uncommitted changes gets an autosync round first, so its notes are sealed before the push |
| `sync [repo]` | The round: check → pull what is safe → push what is safe → if dot changed this machine's packages, relink them (`autodot stow`) and say what needs a restart. Never commits, never merges. `sync --restart` also restarts this shell when Nushell config changed. Lives in `sync.nu`; what to say after a pull is the `SYNC_NOTES` table at its top |

A new place is a new line in `places.nuon`, not new code.

### `autosync.nu`: GitHub is the truth, every machine keeps up by itself
In `task-automation/nushell/autosync.nu`, with its rules in `autosync.nuon`. A background worker that does what I would otherwise forget: for each repo I opt in it **seals** (commits) my notes, **pulls** what is safe and **pushes** what is sealed. It runs every 5 minutes from a systemd timer, and Emacs asks for a round 5 s after I save a note or finish a capture. It is opt-in: `repos` in `autosync.nuon` names each repo with one mode. `commit` repos (`gtd-personal`, `gtd-professional`) are committed for me, then pulled and pushed. `sync` repos (`dot`) are only pulled and pushed, never committed. Any repo not listed (`terraform-aws`, any team repo I clone) is never touched: no pull, no push, no line in its log; I sync it by hand. To opt a repo in, add a line such as `auto-infra: sync`. `autosync.nu status` lists the repos it is leaving alone. If two machines changed the same lines, or I've been offline with unsent changes for over 2 hours, I'm told in two places: a pop-up once, and again when it's fixed (`notify-send` on Ubuntu, a Windows notification from WSL2), and a red `autosync: needs you (gtd-personal)` in the Emacs mode line, beside `gtd-mode: personal`, until it is fixed (hover for why, click or `C-c g l` for the log). Nothing is ever forced or lost.

Uncommitted ≠ to push: **uncommitted** is a letter on my desk, **to push** is a sealed envelope in my bag, **pushed** is in the postbox. `push` only carries sealed envelopes; autosync seals my notes for me.

| Command | What |
|---|---|
| `autosync.nu install` | Once per machine (after `autodot stow`, and again after pulling this change): start the 5-minute timer, then prove it is **enabled** (comes back after every login) and **active** (running now); it stops with an error if either is missing. `--dry-run` shows the two `systemctl` commands. Without systemd (WSL2), it says so and Emacs keeps the rounds instead |
| `autosync.nu status` | Each opted-in repo's mode (`commit`, `sync`), last result (`ok`, `offline`, `needs you`), why, how long ago; when the last round ran; whether the timer is on (on means enabled plus active; anything else prints `OFF` with both values); which repos under `~/repos` it leaves alone |
| `autosync.nu run [repo]` | One round now. `--dry-run` says what it would do; `--pull-only` only brings changes in |
| `autosync.nu log` | What it has done, newest last (`--last 50`). Its record is `~/.local/state/autosync/events.jsonl` |
| `autosync.nu test-alert` | Send a test pop-up and say which way it went (`notify-send`, `Windows toast`, or why not). Run once on each new machine |
| `autosync.nu uninstall` | Stop the timer |

`sync` is still my hands-on round (it also relinks dot and says what needs a restart); autosync is the one that runs while I'm not looking.

### My scripts run from anywhere
`env.nu` puts `~/repos/dot/task-automation/nushell` on my `PATH`, and the scripts with a `#!/usr/bin/env nu` first line are executable. So from any folder: `transcripts-ebook.nu --dry-run`, `backup.nu run`, `calibre-settings.nu`, `nu-lint.nu` (Tab completes the names). They find their own data files themselves (`path self`); the AWS snapshot scripts still read `volumes-to-snapshot.json` from the folder I'm in, as before.

### `awake [command…]`
In `vendor/autoload/awake.nu`. Keeps the screen on and the computer from sleeping, through GNOME's own `gnome-session-inhibit` (or `systemd-inhibit` outside GNOME). Nothing changes in Settings: the hold ends when the command ends or I press Ctrl-C. It can't stop a closed lid, so leave the lid open.

| Command | What |
|---|---|
| `awake transcripts-raw.nu fetch re-dossett` | Awake only while the overnight download runs |
| `awake` | Awake until Ctrl-C (a work-from-home day) |

### `nu-lint.nu [files…]`
Finds brackets inside `$"…"` strings that Nushell would run as commands, like `file(s)` or `(working tree clean)`. These fail only when that line is reached. Run it after editing any `.nu` file; escape real brackets as `\(` `\)`. A bracket naming a program not installed on this machine (e.g. `terraform`) can show up; that one is fine.

### Zellij (the terminal multiplexer)
Config: `config/.config/zellij/config.kdl`. Zellij runs inside Windows Terminal on the work laptop.

| Keys | What |
|---|---|
| `PageUp`, `PageDown` | Scroll back through the pane straight away (enters scroll mode for me) |
| `Esc` or `Enter` | Leave scroll mode and type again |
| `Ctrl s` | Scroll mode by hand: `j`/`k` a line, `u`/`d` half a page, `e` opens the scrollback in my editor, `s` searches |

Inside Zellij, programs such as `em -nw` or `less` no longer receive `PageUp`/`PageDown`: Zellij takes them.

### The prompt (Starship)
Config: `config/.config/starship/starship.toml`; `env.nu` points `STARSHIP_CONFIG` at it. Every prompt starts with the time it appeared (`12:38:19`), so scrolling back shows when each command ran; `took 4s` shows how long the previous one took. Check what Starship reads: `starship print-config`.

### Stowing (linking dot into my home folder): `autodot init`, `autodot status`, `autodot stow`
In `vendor/autoload/autodot.nu` — named autodot after automationdidact, and to leave plain `dot` free for graphviz. Each machine says once what it is, and the packages for each kind of machine are data in `stow-profiles.nuon` at the root of dot (`work`, `personal`). Like `terraform init`: until a machine has a role, every new shell says `autodot: this machine is not initialised. Run: autodot init`.

| Command | What |
|---|---|
| `autodot init` | Pick this machine's role from a list (or `autodot init work`). Writes one word to `~/.config/dot/role`. Safe to run again: it shows the current role and asks before changing it |
| `autodot status` | The role, each of its packages with `linked`, `not linked` or `conflict`, and any package in dot that no profile uses |
| `autodot stow` | Relink this role's packages from any folder (`stow --dir ~/repos/dot --target ~ --restow …`). Stow checks everything first, so a conflict stops it before anything changes. `autodot stow -n` is the dry run |

Git identity is stowed by role: package `git` (shared `~/.gitconfig`, plus `~/.gitconfig-personal` for my own repos on github.com/automationdidact), then `git-work` or `git-personal` for the default identity (`~/.gitconfig-identity`). Check any repo with `git config user.email`.

A new machine: clone dot, `stow nushell` once by hand from `~/repos/dot`, open a new shell, `autodot init`, `autodot stow`.

By hand, from `~/repos/dot`: `stow -R -t ~ bash emacs nushell` (any packages). If Stow reports a conflict or "Absolute/relative mismatch", look first: `ls -l ~/.bashrc ~/.bash_profile ~/.emacs.d/init.el | select name type target`. Remove only entries whose type is `symlink` (that deletes the link, not the file it points to), then stow again. A real file (type `file`) is mine to look at before deleting.

## 2. GTD in Emacs (org-mode)

`C-c h` opens this section from anywhere in Emacs (read-only: `q` closes it). It lists the keys I chose and the built-in ones I use most. The live truth is always Emacs itself: section 2.1 is how to look anything up without help.

### 2.1 Finding my way (when I've forgotten)

| Keys | What |
|---|---|
| Press a prefix and wait | **which-key**: after `C-c`, `C-x`, `C-c a`… a list of every next key appears at the bottom after half a second |
| `C-h k` then a key | What does this key do? (opens its documentation) |
| `C-h b` | Every key active here, searchable (`C-s`) |
| `C-h m` | Every key of the mode I'm in (try it in the agenda) |
| `M-x` then type | Run any command by name; type part of a name (`org-agenda-`) to see what exists |
| `C-h f` / `C-h v` | Describe a function / variable |
| `C-h i` then `m Org` | The Org manual, inside Emacs. `C-h r` is the Emacs manual |
| Menu bar: **Agenda**, **Org** | Every agenda or org command, with its key beside it |
| `C-c h` | This sheet |
| `C-c d` | Open my `init.el` (the copy in dot) to change my config |

### 2.2 One system, every machine

*gtd-mode* is my name for this layer: my GTD system (spaces, views, captures, Clarify, sync) built on top of org-mode. Plain org-mode still works everywhere around it.

Every machine runs the same keys, views and captures; only the *spaces* (org repos) present differ. A space is a folder declared in `my/org-spaces` in `init.el`:

| Machine | Spaces present | Home space (`C-c c i`, notes, meetings) |
|---|---|---|
| Personal (MacBook) | personal `~/repos/gtd-personal` + professional `~/repos/gtd-professional` | personal |
| Work laptop | professional `~/repos/gtd-professional` | professional |

The house holds the wardrobe; the wardrobe never holds the house. There is never a professional-only view at home: one brain, not two; professional comes home only alongside personal. `$ORG_ROOT` overrides the home space. Org buffers save themselves 5 s after I stop typing.

**The mode line, bottom left, always says which view I'm in:** `gtd-mode: personal`, `gtd-mode: personal + professional`, or `gtd-mode: professional` on the work laptop. Click it for a menu: pick a view directly, or Where am I, Sync now, Dashboard, Reference.

| Keys | What |
|---|---|
| `C-c w` | Switch view: `personal` ⇄ `personal + professional` (work laptop: `professional`, the only space). Open agendas rebuild at once |
| `C-c g v` | Choose a view by name |
| `C-c g ?` | Where am I? Spaces, home space, view, and how many files the agenda reads. First thing to run if an agenda looks empty |
| `C-c g s` | Sync every space now and wait for the answer: an autosync round (save → commit → pull, mine replayed on top → push). `C-u C-c g s` only pulls. Emacs also pulls at start and syncs at close |
| `C-c g a` | Start an autosync round in the background for every repo. Normally unnecessary: a round runs 5 s after any save in a space, after every capture, and every 5 minutes |
| `C-c g l` | The autosync log, and what needs me now (the same as clicking the red `autosync: needs you` in the mode line, which shows only while something does) |

### 2.3 Getting things in (capture: `C-c c`, then a letter)

| Keys | What |
|---|---|
| `C-c c i` | Inbox (home space). `C-c i` does the same with a link back to where I am |
| `C-c c m` | Meeting, written straight into `agenda.org` → Future in David Allen's layout (participants, agenda, notes, decisions, next actions) |
| `C-c c n` | Reference, written straight into `reference.org` (lands at the bottom; `C-c ^ a` at the top of the file sorts the headings A to Z) |
| `C-c c z` | Zet note: a new file `zet/YYYYMMDDHHMM.org` (the minute it was made), the title inside as `#+TITLE:`. One note per file; the phone adds to the same folder through beorg's Notes |
| `C-c c p` | Project in my project format, into the inbox to clarify |
| `C-c c w` | Professional inbox, on any machine with the professional space (`w` kept: `p` already means personal and Project) |
| `C-c c a` | Agenda item: `NEXT … :@agendas:<With>:` into `tasks.org`. *With* is one Capitalised tag for a person, team or meeting: TAB completes names already used, a new name is fine, and `line manager` is shaped into `LineManager`. Agendas hold topics to discuss; a call to make goes on `@calls` (Allen's Paper Organizers guide). Asks `[p] personal  [w] professional` only where both spaces exist (the keys are data: `my/org-space-keys`) |
| `C-c c l` | Log what I'm doing: one line into `work.org` (professional space) under today's date, with the time and a link to where I was. A second prompt asks *Because*; `RET` skips it. Two prompts, then straight back to work |
| `C-c c d` | Decision record into `work.org`, tagged `:decision:`: *Asked by*, *What I proposed*, *What was decided*, *Reason given*, *Consequence I expect*. Emacs then opens the entry to add more. Read every decision back with `C-c a m decision` |
| `C-c C-c` | Finish a capture. `C-c C-k` abandons it. `C-c C-w` files it somewhere else instead |

### 2.4 Seeing (agenda views: `C-c a`, then a letter)

The `C-c a` menu shows each view's name only (`org-agenda-menu-show-matcher` off). Hover over a line to see the search behind it.

| Keys | What |
|---|---|
| `C-c a g` | Dashboard, Allen's initial screen: the in-basket flag (`You have N items to process`), Projects with no next action defined, Previous calendar items not completed, Today, Tickler (open `TODO` items scheduled for today or missed, never shown as commitments), Next 7 days (tomorrow onwards, only days with something on them), Next actions, Waiting For, Deadlines, Projects completed in the last 14 days (`my/org-recent-days`, archives included). A block shows only when something is on it |
| `C-c a P` | Projects, Allen's Projects screen (p. 7): the list on the left, the chosen project on the right, the cursor staying in the list. `n`/`p` move through them and show each one, narrowed to itself. On a frame narrower than 140 columns (`my/org-agenda-browse-min-columns`) the list keeps a short strip at the top and the project fills the rest. `RET` opens it in its file; `F` turns the side view off and on |
| `C-c a i` | In-basket: every unprocessed item in `inbox.org` and `inbox-mobile.org`, for processing |
| `C-c a c` | Next actions by context (Allen's lists) + Waiting For + No context yet. An action scheduled for a later day stays off until that day (it is the calendar's). Quiet rows: only each item's own words (the header names the context, so no file name, keyword or tags) |
| `C-c a A` | Every Agendas list at a glance, one block per person, team or meeting (`» Agenda: Infrastructure Team`), quiet rows: topics only. Before a meeting: glance here, then `C-c a p` |
| `C-c a p` | One person, team or meeting (TAB completes the name), in two blocks: `» Line Manager: to raise`, then `» Line Manager: waiting for`. Quiet rows |
| `C-c a d` | Achievements: what I've finished, in the last week, month, year or all time. Projects finished, then actions done, newest first, each with its day (`26 Oct`), archives included. Topics raised from Agendas are left out: they are conversations, not outcomes |
| `C-c a a` | Org's own week view (built in) |

### 2.5 Inside an agenda (single letters; `C-h m` lists them all)

| Keys | What |
|---|---|
| `n` / `p` | Next / previous line |
| `RET` | Go to the item (this window). `TAB` goes there in the other window. `SPC` shows it without leaving |
| `C` | **Clarify** (mine), Allen's workflow diagram as questions. *Actionable?* means "am I committed to doing something about it?" No → trash / **incubate (Someday/Maybe**, `someday-maybe.org`; or a date to look again) / reference (filed in `reference.org` with no keyword and no date: only actions carry dates, so the dashboard's Overdue shows only open `TODO`, `NEXT` and `WAITING`). Yes → under 2 minutes? do it now (it is marked DONE and archived, so `C-c a d` keeps it); else next / waiting / scheduled / project. Every new NEXT action asks for its **context** (one key; `SPC` leaves it for later). A project gets my format and no keyword. If it already has candidate TODOs under `** Tasks` (a `gtd-capture` from Claude, or my own), Clarify lists them: pick one to become the first NEXT (it gets its context and `:ACTIVATED:`), or choose *(type a new action)*. The item stays in its own space: a work item clarified at home is filed in work's files |
| `t` | Change TODO state (TODO → NEXT → WAITING → DONE…) |
| `:` | Set tags (contexts, people) |
| `,` `+` `-` | Set / raise / lower priority |
| `e` | Set effort |
| `z` | Add a note to the item |
| `C-c C-s` / `C-c C-d` | Schedule / set deadline |
| `C-c C-w` | Refile into an active project's Tasks section in this space |
| `$` | Archive the item |
| `C-k` | Delete the item |
| `k` | Capture from here |
| `m` / `u` / `*` / `B` | Mark / unmark / mark all / act on all marked (bulk refile, schedule, tag…) |
| `/` | Filter by tag; `<` by category (file); `|` clears every filter |
| `W` | In a quiet view: show or hide how long each open item has waited (`9d`, grey, at the right; off by default; from its `/Captured/` line, else `:ACTIVATED:`). With both spaces on screen, a grey `personal` or `professional` label always shows there |
| `r` / `g` | Rebuild this agenda / all agendas (after editing files by hand) |
| `.` | Today. `f` / `b` forward / back. `j` jump to a date. `d` / `w` / `y` day / week / year |
| `v` | View options (e.g. `v l` log, `v a` archives) |
| `F` | Follow mode: the item opens beside as I move |
| `s` | Save every org file (rarely needed: every change made in an agenda, such as `t`, `:`, a date, a refile, `$`, saves at once, and a quiet view rebuilds so a finished item leaves the list) |
| `o` | Make this the only window |
| `q` | Quit the agenda (`x` quits and closes the files it opened) |

### 2.6 Inside an org file

| Keys | What |
|---|---|
| `TAB` / `S-TAB` | Fold this heading / the whole file |
| `M-RET` | New heading (or list item) below. `M-S-RET` new TODO heading |
| `M-←` `M-→` | Promote / demote a heading. `M-↑` `M-↓` move it up / down |
| `C-c C-t` | Change TODO state |
| `C-c C-q` | Set tags (contexts, people) |
| `C-c C-s` / `C-c C-d` | Schedule / set deadline |
| `C-c .` | Insert a date |
| `C-c ,` | Priority |
| `C-c C-w` | Refile into an active project's Tasks section in this space |
| `C-c $` | Archive this heading |
| `C-c C-c` | The "do the obvious thing" key: tick a checkbox, update a `[/]` count, set tags on a heading |
| `C-c #` | Recount the `[%]` / `[/]` cookie on this heading (`C-u C-c #`: every cookie in the file). A project's `[%]` counts every task beneath it, however deep |
| `C-c C-x p` | Set a property (e.g. `RESET_CHECK_BOXES`) |
| `C-c C-l` / `C-c C-o` | Insert / open a link |
| `C-c /` | Sparse tree: show only matching headings |
| `C-c C-x C-i` / `C-c C-x C-o` | Clock in / out |
| tag `:crypt:` (`C-c C-q`) | Keep this heading private: from the next save its body is encrypted on disk with my GPG key (`aaron@automationdidact.com`), so GitHub plus the phone see only ciphertext. `M-x org-decrypt-entry` opens it to read or edit; it stays open while I work, re-locking only on disk. One time per machine: the GPG key must be present (`gpg --list-secret-keys aaron@automationdidact.com`) |

### 2.7 Everything else I set

| Keys | What |
|---|---|
| `C-c n f` / `C-c n i` / `C-c n c` / `C-c n l` | org-roam: find a note / insert a link to one / capture one / show its backlinks |
| `C-x g` | Magit (git status of the repo I'm in) |
| `C-x C-r` | Recently opened files |
| `M-↑` `M-↓` | Move a line up / down (outside org) |
| `C-c C-r` | verb (HTTP requests) inside an org file |

### 2.8 The system itself

**States are David Allen's only:** `TODO`, `NEXT`, `WAITING`, `DONE`. No DOING: an action is done or not, and a half-done one gets a new next action. No CANCELLED: a commitment I drop is *renegotiated* (Allen's word) into Someday/Maybe, reference or the trash, which is Clarify's No branch. A project has no keyword while active: the list it sits on is its status (`projects.org` active, `someday-maybe.org` incubating); DONE when its outcome is achieved. Old CANCELLED items: `M-x my/gtd-archive-cancelled` files every one, with its notes, as reference in the `.org_archive` file beside it (safe to run again).

**Someday/Maybe vs. later:** "actionable" in GTD means *committed to act*, not "could be done one day". Not committed yet → incubate it (Someday/Maybe); I look at that list in every weekly review and promote what I'm ready for. Committed but not now → it is actionable: a project or next action, scheduled for when it can start (`C-c C-s`), or deferred to a date.

**Files every space needs** (the config is the same everywhere): `inbox.org`, `tasks.org`, `projects.org`, `agenda.org` (with a `Future` heading), `reference.org`, `someday-maybe.org`, plus the folder `zet/` (made by the first `C-c c z`). Finished items live in the `*.org_archive` beside each file, written by org, never by hand.

**Contexts** (David Allen's book list): `@calls`, `@computer`, `@office`, `@agendas`, `@read`, `@errands`, `@home`. Waiting For is the `WAITING` keyword. A person, team, recurring meeting or outside party is one Capitalised tag naming the **role**, never the person (`Line Manager` becomes `LineManager`, `Infrastructure Team`, `Cloud Vendor`): Allen's Agendas lists are for "people and meetings". Role names age better than names: the tag survives a change of person. I prune a context only after three unused weeks (the weekly review has a line for it).

**Weekly review (work):** a repeating heading in `agenda.org` → Recurrent, Friday 14:00, in the order of Allen's Weekly De-briefing. Marking it DONE moves it on a week and unticks every box (`:RESET_CHECK_BOXES: t`). One step of every review: `M-x my/gtd-archive-done` moves each finished top-level heading (an action, or a project with its whole plan) into the archive beside it. Once only: `M-x my/gtd-retire-done-file` moves `done.org`'s headings into `tasks.org_archive`, then offers to delete `done.org`.

---

## 3. Backups to Proton Drive

`task-automation/nushell/backup.nu`; what to back up is declared in `backup-sets.nuon`.

| Command | What |
|---|---|
| `nu backup.nu sets` | Each set and when it last ran (`--notes` adds why each set exists) |
| `nu backup.nu run [set…] --dry-run` | Sizes and the exact command; uploads nothing |
| `nu backup.nu run [set…]` | Back up (safe to repeat: unchanged files are skipped) |
| `nu backup.nu history [set]` | Every backup and restore so far |
| `nu backup.nu restore <set> <new-folder>` | Download into a new, empty folder (Proton puts the set's folder inside it) |
| `nu backup.nu restore <set> --into-place` | New machine: fill the empty local folder first, then `run` is allowed |

On a machine that has never backed up or restored a set, `run` refuses if Drive already has it (it would replace the long ledgers with short ones). `--accept-local` overrides.
| Set | Local | Proton Drive (`My files/03 - References/Backups/…`) |
|---|---|---|
| `transcripts` | `~/Downloads/transcripts` | `Transcripts` |
| `calibre-config` | `~/.config/calibre` (settings) | `Calibre Backups/Config` |
| `calibre-main` | `~/Calibre Library/Main` (books and metadata) | `Calibre Backups/Main` |
| `calibre-transcripts` | `~/Calibre Library/Transcripts` | `Calibre Backups/Transcripts` |
| `openaudible-books` | `~/OpenAudible/books` (audiobooks: M4B, MP3, PDF) | `OpenAudible Backups/books` |

The three Calibre sets refuse to run while Calibre is open (`close_first` in `backup-sets.nuon`): Calibre rewrites `metadata.db` while open, and a half-written copy is not a backup. Only what is in Calibre is backed up, so the library and its backup can't drift apart.

---

## 4. Transcripts to the Kindle

| Command | What |
|---|---|
| `nu transcripts-ebook.nu [channel…] --dry-run` | List the EPUBs that would be built |
| `nu transcripts-ebook.nu [channel…]` | Build EPUBs (title, speaker, date, series, tags, YouTube link) into `transcripts-epub/` |
| `… --media livestream` / `--limit 50` / `--with-notes` / `--force` | Only some kinds, newest N, add the cleaner's notes, rebuild all |
| `nu transcripts-ebook.nu calibre-series --dry-run` | Transcripts already in the Calibre Transcripts library with no series: the `<speaker> Videos` series and number each would get (Calibre closed) |
| `nu transcripts-ebook.nu calibre-series` | Fill them |
| `kindle-reshelve.nu --kindle /media/$USER/Kindle` | One-off repair by cable: shelves sent one level too deep (`Library/Books/Books/`, `Library/Books/Transcripts/`) move up, bare `Videos` folders become `<speaker> Videos`, KOReader's `.metadata.calibre` moves with them; plan only |
| `kindle-reshelve.nu apply` | Do it (KOReader not running); the record is backed up to `~/Downloads/kindle-reshelve/` first |

Then in Calibre (Transcripts library): add the EPUBs, connect KOReader wirelessly (KOReader → Calibre → Connect; its inbox folder is `/mnt/us/Library`), and Send to device → Main memory. Transcripts land in `Library/Transcripts/<speaker>/<series>/` (`<speaker> Livestreams`, `<speaker> Shorts`, `<speaker> Videos`), other books in `Library/Books/`. The one-time settings and the save template are in `projects/transcript-archive/CLAUDE.md`.

### Calibre settings (literate and permanent)
My chosen Calibre settings (the wireless and folder-device save templates, sub-folders on) are declared in `task-automation/nushell/calibre-settings.nuon`, with where each lives in the GUI and why.

| Command | What |
|---|---|
| `nu calibre-settings.nu` | Check: each setting is `ok`, `differs` or `missing` (changes nothing) |
| `nu calibre-settings.nu apply` | Write my settings into Calibre's files (close Calibre first; old files kept as `*.bak-<time>`) |
| `nu calibre-settings.nu show` | Calibre's current values, to copy into the `.nuon` after changing something in the GUI |
| `nu backup.nu run calibre-config` | Copy all of `~/.config/calibre` to Proton Drive (`Backups/Calibre Backups/Config`) as a safety net |
| `nu backup.nu run calibre-main` | Back up the Main library itself: books and metadata (close Calibre first) |

New machine: install Calibre, open and close it once, then `nu calibre-settings.nu apply`.

**Tidying titles and authors** (`calibre-tidy.nu`, Calibre closed; back up Main first):

| Command | What |
|---|---|
| `calibre-tidy.nu propose` | Read the library; write every proposed correction to `~/Downloads/calibre-tidy/proposals.nuon` (changes nothing) and the books it can't fix by rule to `leftovers.nuon` |
| `calibre-tidy.nu show` | The proposals: before → after, what to check, notes |
| `calibre-tidy.nu apply --sample 10` | Apply the first 10 ready rows; then look at them in Calibre |
| `calibre-tidy.nu apply` | Apply every ready row. A row with a `check` waits until I correct it in `proposals.nuon` and empty its check |
| `calibre-tidy.nu apply --dry-run` | Print the `calibredb` commands only |
| `calibre-tidy.nu undo <id>` | Put one book's title and authors back (from `applied.jsonl`) |

**My metadata standard (Main library):** the fields describe *the edition I hold*: its own cover, publisher and publication date. **Published** shows the year only (`gui_pubdate_display_format: yyyy` in `tweaks.json`, declared in `calibre-settings.nuon`), because Calibre stores a full date even when only the year is known. **First published** (a custom column, `#first_published`, whole number) holds the year the work first appeared. **Date** is only when I added the book to Calibre. Series only for a real series, always numbered. **Tags:** Fuller's nine areas only, one per book, the same list as Readwise (`readwise-tags.nuon`); Download metadata never adds tags (`ignore_fields: tags`, declared in `calibre-settings.nuon`).

**Auditing the Main library against that standard** (`calibre-audit.nu`, Calibre closed; reads only):

| Command | What |
|---|---|
| `calibre-audit.nu` | Every gap, in fixing order: how many books, the Calibre search that finds them, the fix; writes `~/Downloads/calibre-audit/gaps.nuon` |
| `calibre-audit.nu books cover` | The books with one gap, and an `id:` search to paste into Calibre's search bar |
| `calibre-audit.nu --from ~/Downloads/calibre-main.json` | Audit a saved `calibredb list --for-machine` file instead |

The gaps, in the order to fix them: `title`, `author`, `author-sort` (the Kindle's folder names come from it), `cover`, `publisher`, `published`, `first-published`, `stray-tag`, `area`, `two-areas`. Each step feeds the next: Download metadata finds the right book only once title and author are right.

The rest of the transcript pipeline (`transcripts-raw.nu`, `transcripts-cleanse.nu`, `transcripts-curate.nu`, `layers`, `export`/`import`) is explained in `projects/transcript-archive/CLAUDE.md`.

### `org-roam-video-note.nu` (org-roam notes from transcript metadata)
Reads `.meta.jsonl` files from the transcript archive and creates one org-roam v2 note per video in `~/notes/roam/reference/<channel>/<year>/`. Each note carries an `:ID:` property, `#+TITLE`, `#+FILETAGS: :redossett:`, and a YouTube link.

| Command                                                             | What                                                                       |
|---------------------------------------------------------------------|----------------------------------------------------------------------------|
| `nu org-roam-video-note.nu create re-dossett --video w7NmhMINt2s`   | Create a note for one video (searches all years)                           |
| `nu org-roam-video-note.nu create re-dossett --year 2024`           | Batch-create notes for all 2024 videos without notes yet                   |
| `nu org-roam-video-note.nu create re-dossett --latest`              | Create a note for the newest video without one                             |
| `nu org-roam-video-note.nu create re-dossett --year 2024 --dry-run` | Show what would be created                                                 |
| `nu org-roam-video-note.nu list re-dossett --year 2024`             | List every 2024 video and whether it has a note                            |
| `nu org-roam-video-note.nu rename <FILE_PATH>`                      | Rename a note's slug to match its `#+TITLE`, keeping the date prefix fixed |
| `nu org-roam-video-note.nu rename <FILE_PATH> --dry-run`            | Show what rename would do                                                  |

---

## 5. Learning APIs

### `openlibrary.nu` (Open Library: free, no key)
Every API call is an endpoint (the address), params (what I'm asking for) and a JSON reply. Change log: `projects/api-learning/CHANGELOG.md`.

| Command | What |
|---|---|
| `openlibrary.nu search "gerald weinberg"` | Search books; a table of title, author, year, editions, link |
| `openlibrary.nu search "gerald weinberg" --org` | The same as an org-mode table (add `\| save -f books.org` to keep it) |
| `openlibrary.nu search "gerald weinberg" --dry-run` | Print the URL it would call; calls nothing |
| `openlibrary.nu search "gerald weinberg" --raw \| save weinberg.json` | Keep the reply exactly as it came, to read in Emacs |
| `openlibrary.nu search --from weinberg.json --org` | Tidy a saved reply, no network |
| `openlibrary.nu work /works/OL2961744W` | One work: title, description, subjects (the key is the end of a search's link) |

---

## 6. Capturing websites into Readwise Reader

### `readwise-capture.nu` (sites with no feed, or a dead one)
Finds a site's articles, lets me accept them one at a time like `query-replace`, and saves the ones I accept to my Reader Inbox. Sites are rows in `readwise-sources.nuon`; what `probe` tries is rows in `readwise-capture-probes.nuon`. Data: `~/Downloads/readwise-capture/<source>/`. Change log: `projects/readwise-capture/CHANGELOG.md`.

| Command | What |
|---|---|
| `readwise-capture.nu probe <url>` | Ask a site what it offers: robots.txt rules, redirect, generator, announced feeds, known feeds, sitemaps, a site API, paging links, link shape. Saves what it saw in `_probe/<host>/` |
| `readwise-capture.nu probe <url> --no-save` | The same, keeping nothing |
| `readwise-capture.nu discover [source]` | Build each source's catalogue (title, address, last edit, opening lines); later runs only add what's new |
| `readwise-capture.nu review [source]` | One article at a time. `y`/SPC accept · `n`/DEL skip · `!` accept all remaining · `^` back · `q`/RET quit · `?` help |
| `readwise-capture.nu save [source] --dry-run` | Show what would go to the Reader Inbox; sends nothing |
| `readwise-capture.nu save [source]` | Send accepted articles to the Reader Inbox, one every 1.2 s; failed ones are tried again next time. More than 100 needs `--limit 100` |
| `readwise-capture.nu status` | Per source: found, waiting, accepted, skipped, saved, failed, and when it was last discovered |

Readers built: `mediawiki` (Powerbase) and `k2` (Joomla's K2 news extension: Spinwatch). If a site's `robots.txt` asks robots not to read it, `discover` stops; its row in `readwise-sources.nuon` can say `robots: ignore` with a `robots_reason`, printed on every run.

The Readwise token is read from the Proton Pass API Key item `Readwise API` in vault `Personal` (`pass://Personal/Readwise API/Password`: pass-cli's name for an API Key item's key; the `token_ref` line at the top of the script), or from `$env.READWISE_TOKEN` for a one-off run.

### `readwise-tags.nu` (check my tags against the tagging guide)
Reads every document in my Reader Library through the API and reports two breaks of the guide that Reader's filtered views can't fully see: more than one tag (rule 2), or a tag outside the nine areas (the American `labor`, a capital letter, an old tag). It changes nothing. Allowed tags: `readwise-tags.nuon`. Rules: `projects/readwise-reader/tagging-guide.org`. Change log: `projects/readwise-reader/CHANGELOG.md`.

| Command | What |
|---|---|
| `readwise-tags.nu check` | Every document: a table of each one with more than one tag, or a tag outside the nine. About 3 s per 100 documents (Reader allows 20 pages a minute) |
| `readwise-tags.nu check --since 1wk` | Only documents changed in that time; tagging a document changes it |

Same token as `readwise-capture.nu`: `pass://Personal/Readwise API/Password`, or `$env.READWISE_TOKEN` for a one-off run.

## 7. Coding in Emacs

`C-c e` opens the code menu: every command below, with what it does. `?` in that menu opens this section. The config is section 8 of `init.el`.

### 7.1 The code menu (`C-c e`, then a letter)

| Key | Column | What |
|---|---|---|
| `f` | Find | Open a file in this project (type any words of its name, in any order) |
| `b` | Find | Switch buffer; recent files are in the same list |
| `s` | Find | Search every file in the project (git grep), previewing each hit |
| `l` | Find | Search this file, previewing each line |
| `u` | Code | Usages of the thing under the cursor, in a peek window |
| `d` | Code | Go to its definition (`M-,` comes back) |
| `r` | Code | Rename it everywhere (see 7.3) |
| `o` | Code | Outline: jump to a block, resource or function in this file |
| `O` | Code | Outline as a side pane I can drill into |
| `=` | Code | Format the file (`terraform fmt` in Terraform) |
| `g` | Git | magit status |
| `h` | Git | History of this file |
| `B` | Git | Blame this file: who changed each line, in which commit |
| `t` | Git | Toggle the grey "who, when" note after the current line |
| `n` / `p` | Git | Next or previous changed block (the margin marks it) |
| `k` | Docs | Search the offline docs for this language, starting from the word under the cursor |
| `.` | Docs | The language server's doc for the thing under the cursor |
| `w` | Docs | Terraform only: open the registry page for this resource, data source or module (matching your provider/module version) in the browser |
| `?` | Docs | This section |

### 7.2 Everywhere else

| Keys | What |
|---|---|
| Typing in code | Suggestions pop up after two letters: `TAB` or `RET` accepts, `M-n` / `M-p` move, `C-g` dismisses. Org files stay quiet |
| Any list (`M-x`, `C-x C-f`, refile) | Shown as a vertical list. Type words in any order: `grants s3` finds `s3_access_grants` |
| `M-s g` / `M-s l` / `M-g i` / `M-y` | Search the project / search this file / jump to a block / paste from the kill ring, each with preview |
| `C-c l` | Every language-server command (which-key lists them) |

### 7.3 Rename: what to expect

Python and Go: the language server renames every usage at once. Terraform: terraform-ls can't rename, so `r` asks hit by hit across the module's `.tf` files, with query-replace's keys: `y` or `SPC` replace, `n` or `DEL` skip, `!` replace all the rest, `q` quit. Review with `terraform plan` afterwards: a renamed resource needs a `moved` block.

### 7.4 Once per machine

| Command | What |
|---|---|
| `M-x my/devdocs-install-all` | Download the offline doc sets named in `my/devdocs-by-mode` (Terraform, Python, Go, Bash, Nushell, Elisp, Git). Safe to run again: installed sets are skipped |
| `M-x treesit-auto-install-all` | Tree-sitter grammars for every language with one |

A new language's docs: a new row in `my/devdocs-by-mode` (slugs are listed at devdocs.io), then `my/devdocs-install-all`.
