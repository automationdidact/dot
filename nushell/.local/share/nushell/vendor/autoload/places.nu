# places.nu — move between my repos and folders, and see every repo at once
# (Stow: nushell vendor/autoload)
#
#   g                   pick a place from a fuzzy list (type to filter, Enter to go)
#   g dot               go straight there (Tab completes names; a unique start works: g tr)
#   repos               every repo: a plain-English verdict, branch, changes, behind/ahead
#   repos -f            the same, after fetching from GitHub first
#   repos check [name]  fetch, then a dry run: would a pull or a push be safe? Touches nothing.
#   repos show <name>   which files are uncommitted, to push and to pull (--diff for the lines)
#   repos pull [name]   pull (fast-forward only, never a merge)
#   repos push [name]   push only where check says it is safe (notes repos are committed first, by autosync)
#
# Places are data, not code: every git repo directly under ~/repos is a place,
# named after its folder, and ~/.config/nushell/places.nuon adds the others.
# Only places that exist on this machine are offered: same system, different data.
# Like the speed-dial on a phone: names for the numbers I ring every day.

# Every place on this machine: name, path, what it is.
def places []: nothing -> table {
    let file = $nu.default-config-dir | path join 'places.nuon'
    let declared = if ($file | path exists) { open $file } else { [] }
        | each {|p| {name: $p.name, path: ($p.path | path expand), what: ($p.what? | default '')} }
    let repos_dir = $env.HOME | path join 'repos'
    let repos = if ($repos_dir | path exists) {
        ls $repos_dir
        | where type == dir
        | where {|d| $d.name | path join '.git' | path exists }
        | each {|d| {name: ($d.name | path basename), path: ($d.name | path expand), what: 'git repo'} }
    } else { [] }
    $repos
    | where {|r| $r.path not-in ($declared | get --optional path) }
    | append $declared
    | where {|p| $p.path | path exists }
}

def "nu-complete places" [] {
    places | each {|p| {value: $p.name, description: $p.what} }
}

# The places that are git repos; with a name, just that one (or a clear error).
def repo-places [name?: string]: nothing -> table {
    let all = places | where {|p| $p.path | path join '.git' | path exists }
    if $name == null { return $all }
    let hit = $all | where name == $name
    if ($hit | is-empty) {
        error make {msg: $"No repo called '($name)'", help: $"Repos here: ($all | get name | str join ', ')"}
    }
    $hit
}

def "nu-complete repos" [] {
    repo-places | each {|p| {value: $p.name, description: $p.what} }
}

# First non-empty line of some output, for one-line error messages.
def first-line [text: string]: nothing -> string {
    $text | lines | where $it != '' | get 0? | default 'failed'
}

# Go to one of my places. With no name: a fuzzy list to pick from.
@example "Pick from a list" {g}
@example "Go to my dot repo" {g dot}
@example "Go to my scripts" {g tasks}
def --env g [
    place?: string@"nu-complete places"   # A place name, or the start of one
]: nothing -> nothing {
    let all = places
    let chosen = if $place == null {
        $all | select name what path | input list --fuzzy 'Go to (type to filter, Esc to stay):'
    } else {
        let exact = $all | where name == $place
        let starts = $all | where {|p| $p.name | str starts-with $place }
        if ($exact | is-not-empty) {
            $exact | first
        } else if ($starts | length) == 1 {
            $starts | first
        } else if ($starts | is-not-empty) {
            $starts | select name what path | input list --fuzzy $"'($place)' could be several:"
        } else {
            # Not a place: an ordinary folder here, at home or in ~/repos still works.
            let folder = [$env.PWD $env.HOME ($env.HOME | path join 'repos')]
                | each {|base| $base | path join $place }
                | where {|p| $p | path exists }
                | get 0?
            if $folder == null {
                error make {msg: $"No place called '($place)'", help: $"Places here: ($all | get name | str join ', '). Add one in ($nu.default-config-dir | path join 'places.nuon')"}
            }
            {path: $folder}
        }
    }
    if $chosen == null { return }
    cd $chosen.path
}

# One sentence for a repo's state, so the numbers need no reinterpreting.
def verdict [changes: int, behind: any, ahead: any]: nothing -> string {
    let local = if $changes > 0 { $"($changes) uncommitted" }
    let remote = if $behind == null {
        'no upstream'
    } else if $behind > 0 and $ahead > 0 {
        $"diverged: ($behind) to pull, ($ahead) to push"
    } else if $behind > 0 {
        $"($behind) to pull"
    } else if $ahead > 0 {
        $"($ahead) to push"
    }
    let parts = [$local $remote] | compact
    if ($parts | is-empty) { 'up to date' } else { $parts | str join '; ' }
}

# When this repo last heard from GitHub (show the age of the data).
def last-fetch [path: string]: nothing -> string {
    let f = ^git -C $path rev-parse --path-format=absolute --git-path FETCH_HEAD | str trim
    if ($f | path exists) { ls $f | get 0.modified | date humanize } else { 'never' }
}

# One repo's state, without going there.
def repo-state [p: record, fetch: bool]: nothing -> record {
    if $fetch { ^git -C $p.path fetch --quiet | complete | ignore }
    let branch = ^git -C $p.path branch --show-current | str trim
    let changes = ^git -C $p.path status --porcelain | lines | length
    let counts = ^git -C $p.path rev-list --left-right --count '@{upstream}...HEAD' | complete
    let ab = if $counts.exit_code == 0 { $counts.stdout | str trim | split row "\t" | into int } else { [null null] }
    let behind = $ab | get 0
    let ahead = $ab | get 1
    {
        repo: $p.name
        verdict: (verdict $changes $behind $ahead)
        branch: $branch
        changes: $changes
        behind: $behind
        ahead: $ahead
        fetched: (last-fetch $p.path)
        path: ($p.path | str replace $env.HOME '~')
    }
}

# Every repo at a glance: a verdict, branch, uncommitted changes, behind/ahead of GitHub.
# Behind and ahead are as of the last fetch (the fetched column says when); -f fetches first.
@example "Every repo" {repos}
@example "Fetch first, then show" {repos --fetch}
def repos [
    --fetch (-f)   # Fetch from GitHub first, so "behind" is up to date
]: nothing -> table {
    repo-places | par-each {|p| repo-state $p $fetch } | sort-by repo
}

# Files with uncommitted changes, by path.
def dirty-files [path: string]: nothing -> list<string> {
    ^git -C $path status --porcelain
    | lines
    | each {|l| $l | str substring 3.. | split row ' -> ' | last }
}

# Fetch, then work out whether pulling and pushing are safe, without touching any file.
# The merge is rehearsed in memory with git merge-tree --write-tree (Git 2.38+).
def repo-check [p: record]: nothing -> record {
    let fetch = ^git -C $p.path fetch --quiet | complete
    let s = repo-state $p false
    let dirty = dirty-files $p.path
    let pull = if $fetch.exit_code != 0 {
        $"fetch failed: (first-line $fetch.stderr)"
    } else if $s.behind == null {
        'no upstream'
    } else if $s.behind == 0 {
        'nothing to pull'
    } else if $s.ahead == 0 {
        let incoming = ^git -C $p.path diff --name-only HEAD '@{upstream}' | lines
        let clash = $dirty | where {|f| $f in $incoming }
        if ($clash | is-empty) {
            'safe (fast-forward)'
        } else {
            $"blocked: uncommitted changes to ($clash | str join ', ')"
        }
    } else {
        let m = ^git -C $p.path merge-tree --write-tree --name-only HEAD '@{upstream}' | complete
        if $m.exit_code == 0 {
            'diverged: would merge cleanly (needs a rebase or merge, not a fast-forward)'
        } else if $m.exit_code == 1 {
            let files = $m.stdout | lines | skip 1 | take while {|l| $l != '' }
            $"diverged: would conflict in ($files | str join ', ')"
        } else {
            $"check failed: (first-line $m.stderr)"
        }
    }
    let push = if $s.ahead == null {
        'no upstream'
    } else if $s.ahead == 0 {
        'nothing to push'
    } else if $s.behind > 0 {
        'pull first'
    } else {
        'safe'
    }
    {repo: $p.name, pull: $pull, push: $push, uncommitted: ($dirty | str join ', ')}
}

# Would pulling or pushing be safe? Fetches, then rehearses: no file is touched.
@example "Check every repo" {repos check}
@example "Check one repo" {repos check gtd-professional}
def "repos check" [
    name?: string@"nu-complete repos"   # One repo; leave out for all
]: nothing -> table {
    repo-places $name | par-each {|p| repo-check $p } | sort-by repo
}

# What exactly is waiting in one repo, from any folder: uncommitted, to push, to pull.
# Fetches first. With --diff, shows the changed lines as well.
@example "What is waiting in gtd-professional" {repos show gtd-professional}
@example "The same, with the line-by-line differences" {repos show gtd-professional --diff}
def "repos show" [
    name: string@"nu-complete repos"   # The repo to look into
    --diff (-d)                        # Also print the changed lines
]: nothing -> any {
    let p = repo-places $name | first
    ^git -C $p.path fetch --quiet | complete | ignore
    let has_upstream = (^git -C $p.path rev-parse --abbrev-ref '@{upstream}' | complete).exit_code == 0
    let words = {M: modified, A: added, D: deleted, R: renamed, C: copied, T: 'type changed', U: unmerged, '?': new}
    let uncommitted = ^git -C $p.path status --porcelain | lines | each {|l|
        let code = $l | str substring 0..1 | str replace --all ' ' '' | str substring 0..0
        {change: ($words | get --optional $code | default $code), file: ($l | str substring 3..)}
    }
    let named = {|range|
        if not $has_upstream { return [] }
        ^git -C $p.path diff --name-status $range | lines | each {|l|
            let cols = $l | split row "\t"
            {change: ($words | get --optional ($cols.0 | str substring 0..0) | default $cols.0), file: ($cols | last)}
        }
    }
    let commits = {|range|
        if not $has_upstream { return [] }
        ^git -C $p.path log --format='%h %s' $range | lines
    }
    if $diff {
        print $"(ansi cyan_bold)── uncommitted ──(ansi reset)"
        print (^git -C $p.path --no-pager diff --color=always HEAD | complete | get stdout)
        if $has_upstream {
            print $"(ansi cyan_bold)── to push ──(ansi reset)"
            print (^git -C $p.path --no-pager diff --color=always '@{upstream}...HEAD' | complete | get stdout)
            print $"(ansi cyan_bold)── to pull ──(ansi reset)"
            print (^git -C $p.path --no-pager diff --color=always 'HEAD...@{upstream}' | complete | get stdout)
        }
        return
    }
    {
        repo: $p.name
        verdict: (repo-state $p false | get verdict)
        uncommitted: $uncommitted
        'to push': {commits: (do $commits '@{upstream}..HEAD'), files: (do $named '@{upstream}...HEAD')}
        'to pull': {commits: (do $commits 'HEAD..@{upstream}'), files: (do $named 'HEAD...@{upstream}')}
    }
}

# Pull every repo (fast-forward only, never a merge), then show where each stands.
@example "Pull everything" {repos pull}
@example "Pull one repo" {repos pull dot}
def "repos pull" [
    name?: string@"nu-complete repos"   # One repo; leave out for all
]: nothing -> table {
    repo-places $name
    | par-each {|p|
        let r = ^git -C $p.path pull --ff-only --quiet | complete
        let state = repo-state $p false
        $state | insert pull (if $r.exit_code == 0 { 'ok' } else { first-line $r.stderr })
    }
    | sort-by repo
    | move pull --after repo
}

# My notes repos (mode `commit` in autosync.nuon): the ones whose uncommitted
# changes are a record waiting to leave, not half-written code.
def notes-repos []: nothing -> list<string> {
    let dot = $env.DOT_DIR? | default ($env.HOME | path join 'repos' 'dot')
    let file = $dot | path join 'task-automation' 'nushell' 'autosync.nuon'
    if not ($file | path exists) { return [] }
    open $file | get repos | transpose repo mode | where mode == 'commit' | get repo
}

# Push only where check says it is safe; everything else says why not.
# Notes repos with uncommitted changes get an autosync round first (it owns
# committing), so "push" never leaves a note on the laptop while the phone pulls.
@example "Push everything that is safe" {repos push}
@example "Push one repo" {repos push gtd-professional}
def "repos push" [
    name?: string@"nu-complete repos"   # One repo; leave out for all
]: nothing -> table {
    let notes = notes-repos
    let autosync = $env.DOT_DIR? | default ($env.HOME | path join 'repos' 'dot') | path join 'task-automation' 'nushell' 'autosync.nu'
    for p in (repo-places $name | where name in $notes) {
        if (^git -C $p.path status --porcelain | str trim | is-not-empty) {
            print $"repos push: ($p.name) has unsaved notes; sealing them with autosync first"
            ^$autosync run $p.name | ignore
        }
    }
    repo-places $name
    | par-each {|p|
        let c = repo-check $p
        let result = if $c.push == 'safe' {
            let r = ^git -C $p.path push --quiet | complete
            if $r.exit_code == 0 { 'pushed' } else { $"failed: (first-line $r.stderr)" }
        } else {
            $c.push
        }
        repo-state $p false | insert push $result
    }
    | sort-by repo
    | move push --after repo
}
