# Changelog

Newest first. Branch: `platform-operations-management-emacs`.

## 2026-12-10-00-05 — Agents registry, safe org append, mindsweep prompts, Establish Myself reconciled

### Done
- **What:** `ai.org` has an agents registry: one line per agent (`name target mode where`). Modes: `link`, `import`, `copy`. `where`: `all`, `home`, `work`. The link script reads it, is dry-run by default, backs up real files and is idempotent. **Why:** adding Lumo CLI is now one line. **Like:** a guest list at the door: add a name, and the doorman does the rest.
- **What:** `nushell.org` gained `org-append FILE` and `inbox "text"`. A heading always starts on its own line, even if the file's last line had no newline. **Why:** a bare `*` landed on the end of a sentence before. **Verified:** files ending with and without a newline, a missing file, and a refused non-heading.
- **What:** `prompts/mindsweep-copilot.md` and `prompts/mindsweep-rovo.md`: ten-pass, read-only, evidence-quoting sweeps with one record schema, a coverage report per pass and manual-search fallbacks. **Why:** one total sweep, so it never needs repeating.
- **What:** in `gtd-professional` (branch `platform-operations-management-gtd`): the "Establish Myself" project body was split. Success criteria went to Info, candidate actions to Notes, four waiting-fors to Tasks (owner `(owner to confirm)` except Andi), the reading list to a new `reference.org`, seven ideas to `someday-maybe.org`. A line-by-line check found nothing missing; the reconciled block was then removed from `justincase.org` in its own commit. Three commits, each revertible. Not pushed.

### Next actions
- [ ] Re-tangle `ai.org` and `nushell.org` (`C-c C-v t`), then dry-run `sh ~/.config/ai/link-agents.sh`.
- [ ] Run the two mindsweep prompts and paste the replies to Kiro.
- [ ] Confirm the owners of the three `(owner to confirm)` waiting-fors.

### Waiting for
- Copilot and Rovo replies.

### Learned
- Candidate principle: when moving text between files, prove by line that nothing was lost before deleting the source.
- Candidate principle: one registry line per thing beats one block of code per thing.

### Sources
- None new.

## 2026-12-09-23-30 — Copilot recovery protocol joins the shared instructions

### Done
- **What:** `ai.org` now carries the Copilot GTD recovery protocol: five stages, five sorting groups, "ownership unknown is an open loop", Jira versus org, and "the org files are live". **Why:** every agent should sweep and reconcile the same way. **Like:** one checklist taped inside every toolbox.
- **Noticed:** `gtd-professional` branch `platform-operations-management-gtd` already has an `origin` copy that I did not push, and `inbox.org`, `projects.org` and `tasks.org` changed after my snapshot commit. I changed none of them.

### Next actions
- [ ] Re-tangle `ai.org` (`C-c C-v t`) so the linked agents see the new rules.

### Waiting for
- None.

### Learned
- Candidate principle: when the data is live, agents read and propose; the owner types.

### Sources
- None.

## 2026-12-09-22-55 — Roles with two initials, one AI instruction file, a fresh Nushell setup

### Done
- **What:** `redacting` roles now use title plus first and last name initials (`DevOpsEngineer_AE`). A clash gives the later person more first-name letters (`DevOpsEngineer_AmE`). The map gained a full-name column. **Why:** two people with the same title and first initial must not share a role. **Like:** a staff badge with both initials, so two Alices differ by surname.
- **What:** `kiro.org` became `ai.org`. It holds the instruction layer once, assembles one `~/.config/ai/AGENTS.md`, and a script symlinks Kiro, Rovo Dev and Claude to it. Gemini (home only) gets a tiny file that imports the shared file and a local context file. **Why:** one set of instructions, not four copies. **Like:** one noticeboard with a signpost to it in every corridor.
- **What:** context (who I am, what shapes my thinking) is separated from instruction (how an agent must behave). Context stays in `~/.config/ai/context.local.md`, never in the repo. **Why:** context is personal and must not travel to work tools. **Like:** a recipe (instruction) kept apart from the cook's life story (context).
- **What:** `nushell.org` writes a small `env.nu` and `config.nu` (macOS and Linux paths). **Why:** the archived config assumed Linux and a past employer; its `PATH` omitted Homebrew. **Like:** moving house with only the essentials, then unpacking the rest box by box.
- **What:** `redacting/README.org` now explains `install` step by step, with a safe order and an undo. **Why:** vibe-coded tools need their behaviour written down.
- **Verified:** 17 `redacting` tests pass. `ai.org` tangled, linked, backed up an existing file and re-ran idempotently in a throwaway home folder. `nushell.org` tangled and loaded in Nushell 0.117 with the expected `PATH`, editor and aliases. Nothing was tangled into the real home folder, and nothing was pushed.

### Next actions
- [ ] Tangle and link when ready: open `ai.org`, `C-c C-v t`, then `sh ~/.config/ai/link-agents.sh`, then add `--apply`.
- [ ] Open `nushell.org`, `C-c C-v t`, then type `nu` and try it for a week.
- [ ] Run `python3 redacting/redacting.py init`, then fill in `~/.config/redacting/names.tsv` (name, full name, aliases, team, title).
- [ ] Run `redacting candidates ~/repos/gtd-professional`, then `install --dry-run`.

### Waiting for
- None.

### Learned
- Candidate principle: instruction and context are different things; keep them in different layers, and let only the instruction layer travel.
- Candidate principle: a link script defaults to a dry run, and backs up before replacing.

### Sources
- Kiro reads an `AGENTS.md` in `~/.kiro/steering/`: https://kiro.dev/changelog/ide/0-5/
- Rovo Dev CLI user memory is `~/.rovodev/AGENTS.md`: https://support.atlassian.com/rovo/docs/use-memory-in-rovo-dev-cli/
- Gemini CLI: `GEMINI.md`, `@file` imports, `context.fileName`: https://geminicli.com/docs/cli/gemini-md/
- Claude's `~/.claude/CLAUDE.md`: unconfirmed here (from earlier setup).

## 2026-12-09-18-30 — Emacs moves into dot, dashboard shows project health, redacting begins

### Done
- **What:** `emacs.org` wraps the old flat `.emacs` verbatim (tangle check: identical) and tangles to `~/.emacs.d/init.el`. `~/.emacs` was retired (backup `~/.emacs.retired-20261209.bak`). **Why:** one source of truth in dot.
- **What:** the dashboard's Projects block shows READY, WAITING, STALLED or PAUSED per project, counts, a NO NEXT flag and a header tally. It reads only. Pause with `:PROJECT_PAUSED: t` or the tag `paused`. 13 ERT tests. **Why:** see at a glance which projects have an executable next action.
- **What:** `redacting` (git filter, hooks, tests) keeps colleagues' names out of git.

### Next actions
- [ ] Restart Emacs and press `C-c a g`.

### Waiting for
- None.

### Learned
- Autosync is dead on this machine (`autosync.nu` and `gtd-check.el` live only in dot-archive). Leaving it off is deliberate.

### Sources
- None.
