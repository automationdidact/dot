# git-routines.nu — Sunrise & Sunset
# =========================================================
# Daily git sync commands. Lives in the nushell Stow package
# (vendor/autoload), so `sunrise` and `sunset` exist in every
# shell once the package is stowed. Nothing to source by hand.
#
# Optional copy without history, for a repo that wants one (none does today):
#   a repo may hold a `.sunset.nuon` at its root:
#     {mirror: "/mnt/c/Users/<me>/OneDrive - <company>/gtd-professional"}
#   After committing and pushing, `sunset` copies the working files
#   there with rsync, leaving out .git. GitHub stays the source of
#   truth; the mirror is a plain copy that follows it.
#   Leave more out with an `exclude` list (rsync patterns):
#     {mirror: "…", exclude: [".claude" "prompts"]}
#
# Checking before trusting:
#   sunset-files [repo]      every file the mirror will hold, and whether git has it
#   sunset --dry-run [repo]  what would be committed, pulled and copied; changes nothing
# =========================================================

# ─────────────────────────────────────────────────────────
# MIRROR — copy a repo's files (never .git) to the folder in
# its .sunset.nuon. Safe by design:
#   - skipped (with a note) when the repo has no .sunset.nuon,
#     or the mirror's parent folder isn't on this machine
#   - refuses a non-empty folder it didn't create, because the
#     copy deletes files that were removed from the repo
#   - leaves a .sunset-mirror marker so it knows the folder is its own
# ─────────────────────────────────────────────────────────
# Always left out of the mirror, plus the repo's own `exclude` list.
const mirror_always_excluded = ['.git' '.sunset.nuon' '.sunset-mirror']

def sunset-mirror-excludes [target: path]: nothing -> list<string> {
    let config_file = ($target | path join '.sunset.nuon')
    let extra = if ($config_file | path exists) { open $config_file | get exclude? | default [] } else { [] }
    $mirror_always_excluded | append $extra | each {|p| $"--exclude=($p)" }
}

# Every file the mirror will hold (rsync's own list, so it matches exactly),
# and whether git tracks it: files with in_git = false go to OneDrive but never to GitHub.
def sunset-files [repo?: path]: nothing -> table {
    let target = if ($repo == null) { pwd } else { $repo | path expand }
    let tracked = (^git -C $target ls-files | lines)
    ^rsync -r --list-only ...(sunset-mirror-excludes $target) $"($target)/"
    | lines
    | parse --regex '^(?<perms>\S+)\s+(?<size>[\d,.]+)\s+(?<date>\S+)\s+(?<time>\S+)\s+(?<name>.+)$'
    | where {|r| $r.perms starts-with '-' }
    | each {|r| {file: $r.name, size: ($r.size | str replace --all ',' '' | into int | into filesize), in_git: ($r.name in $tracked)} }
}

def sunset-mirror [target: path, --dry-run] {
    let config_file = ($target | path join '.sunset.nuon')
    if not ($config_file | path exists) { return }
    print -n $"(ansi yellow)→(ansi reset)  mirror              "
    let mirror = (open $config_file | get mirror? | default '' | path expand)
    if $mirror == '' {
        print $"(ansi red)✗(ansi reset)  .sunset.nuon has no `mirror` path"
        return
    }
    if not ($mirror | path dirname | path exists) {
        print $"(ansi dark_gray)–  ($mirror | path dirname) isn't on this machine; skipped(ansi reset)"
        return
    }
    if (which rsync | is-empty) {
        print $"(ansi red)✗(ansi reset)  rsync is missing: sudo apt install rsync"
        return
    }
    let marker = ($mirror | path join '.sunset-mirror')
    let is_empty = (not ($mirror | path exists)) or ((ls --all $mirror | length) == 0)
    if (not $is_empty) and (not ($marker | path exists)) {
        print $"(ansi red)✗  refused(ansi reset)"
        print $"   ($mirror) has files but no .sunset-mirror marker, so it isn't a folder sunset made."
        print $"   Point .sunset.nuon at a new, empty folder."
        return
    }
    let org_files = (glob ($target | path join '**' '*.org') | length)
    if $org_files == 0 {
        print $"(ansi red)✗  refused(ansi reset)  ($target) has no .org files; not copying an empty repo over the mirror"
        return
    }
    let excludes = (sunset-mirror-excludes $target)
    if $dry_run {
        # -n: change nothing; -i: one line per file that would change
        let preview = (^rsync -rtn -i --delete ...$excludes $"($target)/" $"($mirror)/" | complete)
        let changes = ($preview.stdout | lines | where $it != '' | each {|l|
            let name = ($l | str substring 12..)
            if ($l starts-with '*deleting') { {action: 'delete', file: ($l | str replace --regex '^\*deleting\s+' '')} } else if ($l | str substring 0..1) == '>f' { {action: (if ($l | str contains '+++++++') { 'new' } else { 'update' }), file: $name} } else { null }
        } | compact)
        print $"(ansi cyan)dry run(ansi reset)  ($changes | length) change\(s\) → ($mirror)"
        if ($changes | is-not-empty) { print ($changes | table) }
        return
    }
    mkdir $mirror
    # -r recurse, -t keep times (no owners or permissions: OneDrive/NTFS ignores them)
    let copy = (^rsync -rt --delete ...$excludes $"($target)/" $"($mirror)/" | complete)
    if $copy.exit_code != 0 {
        print $"(ansi red)✗  failed(ansi reset)"
        print $"   ($copy.stderr | str trim)"
        return
    }
    $"mirror of ($target), written by sunset. Safe to delete only together with this folder.\n" | save --force $marker
    print $"(ansi green)✓  ($mirror)(ansi reset)"
}

# ─────────────────────────────────────────────────────────
# OPT-IN — git-routines.nuon names the repos sunrise and sunset may touch.
# This file is a symlink made by Stow, so the list is found beside
# the real file in dot (path expand follows the link).
# ─────────────────────────────────────────────────────────
const routines_self = path self

def routine-rules-file []: nothing -> path {
    $routines_self | path expand | path dirname | path join 'git-routines.nuon'
}

# An empty list when git-routines.nuon is missing: nothing is allowed, so nothing is touched.
def routine-allowed-repos []: nothing -> list<string> {
    let file = (routine-rules-file)
    if ($file | path exists) { open $file | get repos? | default [] } else { [] }
}

# True when the repo holding $target is opted in; otherwise prints why not.
# Called before any fetch, pull or stage, so a refused repo is never touched.
def routine-allowed [routine: string, target: path]: nothing -> bool {
    let repo_name = (^git -C $target rev-parse --show-toplevel | str trim | path basename)
    let allowed = (routine-allowed-repos)
    if ($repo_name in $allowed) { return true }
    print $"(ansi red)✗  refused(ansi reset)  ($repo_name) is not a ($routine) repo"
    print $"   ($routine) only touches: ($allowed | str join ', ')"
    print $"   Use git by hand here, or add it to (routine-rules-file)"
    print ""
    false
}

# ─────────────────────────────────────────────────────────
# SUNSET — End-of-day git sync
#
# Workflow: opt-in guard → fetch → conflict guard → stage → commit → push
# Safety:   Refuses any repo not named in git-routines.nuon.
#           Aborts if remote has diverged from local work.
#           Pulls cleanly if remote is simply ahead (no local changes).
#
# Usage:
#   sunset                        # current directory
#   sunset ~/Projects/my-dotfiles # explicit repo path
#   sunset -m "wip: feature x"    # custom commit message
#   sunset --dry-run              # preview: nothing is committed, pushed or copied
# ─────────────────────────────────────────────────────────
def sunset [
    repo?: path              # Repo to sync (default: current directory)
    --message(-m): string    # Override the auto-generated commit message
    --dry-run(-d)            # Show what would be pulled, committed and copied; change nothing
] {
    let target = if ($repo == null) { pwd } else { $repo | path expand }
    let start_time = (date now)
    let timestamp = ($start_time | format date "%Y-%m-%d %H:%M")

    # ── Header ──────────────────────────────────────────
    print ""
    print $"(ansi cyan)☀  SUNSET(ansi reset)  ─────────────────────────────────────"
    print $"   repo  (ansi white)($target)(ansi reset)"
    print $"   time  ($timestamp)"
    print $"─────────────────────────────────────────────────"

    # ── Guard: is this actually a git repo? ─────────────
    let git_check = (^git -C $target rev-parse --is-inside-work-tree | complete)
    if $git_check.exit_code != 0 {
        print $"(ansi red)✗  abort(ansi reset)   not a git repository"
        print ""
        return
    }

    # ── Guard: is this repo opted in? ───────────────────
    if not (routine-allowed 'sunset' $target) { return }

    # ── [1/5] Fetch ──────────────────────────────────────
    print -n $"(ansi yellow)→(ansi reset)  [1/5] fetch         "
    let fetch = (^git -C $target fetch origin | complete)
    if $fetch.exit_code != 0 {
        print $"(ansi red)✗  failed(ansi reset)"
        print $"   ($fetch.stderr | str trim)"
        # Offline: nothing is committed, but the local copy still helps.
        sunset-mirror $target
        print ""
        return
    }
    print $"(ansi green)✓(ansi reset)"

    # ── [2/5] Conflict guard ─────────────────────────────
    # Parse branch ahead/behind from git status --porcelain=v2
    # Format: "# branch.ab +<ahead> -<behind>"
    # ahead  = local commits not on remote (fine to push)
    # behind = remote commits not local    (need to pull first)
    print -n $"(ansi yellow)→(ansi reset)  [2/5] conflict check"

    let status_lines = (^git -C $target status --porcelain=v2 --branch | lines)
    let ab_lines = ($status_lines | where {|l| $l | str starts-with "# branch.ab"})
    let has_upstream = (($ab_lines | length) > 0)

    let dirty_lines = ($status_lines | where {|l| not ($l | str starts-with "#")})
    let is_dirty = (($dirty_lines | length) > 0)

    if $has_upstream {
        let ab_line = ($ab_lines | first)
        let parts = ($ab_line | split row " ")
        let ahead  = ($parts | get 2 | str replace "+" "" | into int)
        let behind = ($parts | get 3 | str replace "-" "" | into int)

        if ($behind > 0) and $is_dirty {
            # Diverged: remote has commits AND we have local changes = conflict risk
            print $"(ansi red)✗  diverged(ansi reset)"
            print ""
            print $"(ansi red)  ✗ abort: merge conflict likely(ansi reset)"
            print $"    Remote is ($behind) commit\(s\) ahead of you."
            print $"    You also have uncommitted local changes."
            print $"    These two things would conflict on push."
            print ""
            print $"    Resolve manually:"
            print $"      git stash          ← park your changes"
            print $"      git pull           ← bring remote in"
            print $"      git stash pop      ← restore your work"
            print $"      sunset             ← then run this again"
            print ""
            return
        }

        if ($behind > 0) and (not $is_dirty) and $dry_run {
            print $"(ansi cyan)–  would pull ($behind) commit\(s\) first(ansi reset)"
        } else if ($behind > 0) and (not $is_dirty) {
            # Remote is ahead, we have nothing local — safe fast-forward pull
            print $"(ansi yellow)→  pulling ($behind) commit\(s\) first(ansi reset)"
            let pull = (^git -C $target pull --ff-only origin | complete)
            if $pull.exit_code != 0 {
                print $"(ansi red)✗  pull failed(ansi reset)"
                print $"   ($pull.stderr | str trim)"
                print $"   Note: --ff-only refused. Run (ansi yellow)git pull(ansi reset) manually."
                print ""
                return
            }
            print $"   (ansi green)✓  fast-forward pull ok(ansi reset)"
        } else {
            print $"   (ansi green)✓  clean(ansi reset)"
        }
    } else {
        print $"   (ansi dark_gray)–  no upstream tracked(ansi reset)"
    }

    # ── Dry run: list what would happen, then stop ───────
    if $dry_run {
        let pending = (^git -C $target status --porcelain | lines | where $it != '')
        print $"(ansi cyan)dry run(ansi reset)  ($pending | length) file\(s\) would be committed and pushed"
        if ($pending | is-not-empty) {
            print ($pending | each {|l| {change: ($l | str substring 0..1 | str trim), file: ($l | str substring 3..)} } | table)
        }
        sunset-mirror $target --dry-run
        print $"─────────────────────────────────────────────────"
        print $"(ansi cyan)dry run complete(ansi reset)  nothing was changed"
        print ""
        return
    }

    # ── [3/5] Stage ──────────────────────────────────────
    print -n $"(ansi yellow)→(ansi reset)  [3/5] stage         "
    let add = (^git -C $target add --all | complete)
    if $add.exit_code != 0 {
        print $"(ansi red)✗  failed(ansi reset)"
        print $"   ($add.stderr | str trim)"
        print ""
        return
    }

    let staged_files = (^git -C $target diff --cached --name-only | lines | where {|l| not ($l | is-empty)})
    let file_count = ($staged_files | length)

    if $file_count == 0 {
        print $"(ansi dark_gray)–  nothing to commit(ansi reset)"
        sunset-mirror $target
        print $"─────────────────────────────────────────────────"
        print $"(ansi green)✓  sunset complete(ansi reset)  \(working tree already clean\)"
        print ""
        return
    }
    print $"(ansi green)✓  ($file_count) file\(s\)(ansi reset)"

    # ── [4/5] Commit ─────────────────────────────────────
    let commit_msg = if ($message == null) {
        $"sunset: ($timestamp)"
    } else {
        $message
    }

    print -n $"(ansi yellow)→(ansi reset)  [4/5] commit        "
    let commit = (^git -C $target commit -m $commit_msg | complete)
    if $commit.exit_code != 0 {
        print $"(ansi red)✗  failed(ansi reset)"
        print $"   ($commit.stderr | str trim)"
        print ""
        return
    }
    print $"(ansi green)✓  \"($commit_msg)\"(ansi reset)"

    # ── [5/5] Push ────────────────────────────────────────
    print -n $"(ansi yellow)→(ansi reset)  [5/5] push          "
    let push = (^git -C $target push origin | complete)
    if $push.exit_code != 0 {
        print $"(ansi red)✗  failed(ansi reset)"
        print $"   ($push.stderr | str trim)"
        # Still copy: today's notes are safer in two places than one.
        sunset-mirror $target
        print ""
        return
    }
    print $"(ansi green)✓(ansi reset)"
    sunset-mirror $target

    # ── Footer ───────────────────────────────────────────
    print $"─────────────────────────────────────────────────"
    print $"(ansi green)✓  sunset complete(ansi reset)"
    print ""
}

# ─────────────────────────────────────────────────────────
# SUNRISE — Start-of-day routine (stub — grow this over time)
#
# Current: opt-in guard → pull latest (fast-forward only) → show status
# Safety:  Refuses any repo not named in git-routines.nuon.
# Future ideas (uncomment/add as you go):
#   - Open today's org-mode daily note
#   - Show today's calendar events (Google Calendar MCP)
#   - Print pending GTD tasks from org agenda
#   - Run a health check on key services
#   - Display git log of what changed overnight
#
# Usage:
#   sunrise                        # current directory
#   sunrise ~/Projects/my-dotfiles # explicit repo path
# ─────────────────────────────────────────────────────────
def sunrise [
    repo?: path    # Repo to sync (default: current directory)
] {
    let target = if ($repo == null) { pwd } else { $repo | path expand }
    let timestamp = (date now | format date "%Y-%m-%d %H:%M")

    print ""
    print $"(ansi yellow)☀  SUNRISE(ansi reset) ─────────────────────────────────────"
    print $"   repo  (ansi white)($target)(ansi reset)"
    print $"   time  ($timestamp)"
    print $"─────────────────────────────────────────────────"

    # Guard
    let git_check = (^git -C $target rev-parse --is-inside-work-tree | complete)
    if $git_check.exit_code != 0 {
        print $"(ansi red)✗  abort(ansi reset)   not a git repository"
        print ""
        return
    }

    # Guard: is this repo opted in?
    if not (routine-allowed 'sunrise' $target) { return }

    # Pull latest. --ff-only: move forwards or stop; never make a merge commit.
    print -n $"(ansi yellow)→(ansi reset)  [1/2] pull          "
    let pull = (^git -C $target pull --ff-only | complete)
    if $pull.exit_code != 0 {
        print $"(ansi red)✗  failed(ansi reset)"
        print $"   ($pull.stderr | str trim)"
        print $"   Note: --ff-only refused. Run (ansi yellow)git pull(ansi reset) manually."
        print ""
        return
    }
    let pull_summary = ($pull.stdout | lines | first)
    print $"(ansi green)✓  ($pull_summary)(ansi reset)"

    # Show working tree status
    print -n $"(ansi yellow)→(ansi reset)  [2/2] status        "
    let dirty = (^git -C $target status --porcelain | lines | where {|l| not ($l | is-empty)})
    if ($dirty | length) == 0 {
        print $"(ansi green)✓  clean(ansi reset)"
    } else {
        print $"(ansi yellow)–  ($dirty | length) uncommitted change\(s\)(ansi reset)"
        $dirty | each {|l| print $"      ($l)"}
    }

    print $"─────────────────────────────────────────────────"
    print $"(ansi yellow)☀  sunrise complete(ansi reset)  — have a good session"
    print ""

    # ── Future stub ideas (commented out) ─────────────────
    # print (^cat $"($env.HOME)/org/agenda.org" | head -20)   # GTD peek
    # open_todays_journal                                       # org daily note
    # calendar today                                           # GCal via MCP
}

# ─────────────────────────────────────────────────────────
# ALIASES
# ─────────────────────────────────────────────────────────
alias snst = sunset
alias snrs = sunrise
