# sync.nu — one command to bring every repo, and this machine's config, up to date
# (Stow: nushell vendor/autoload; uses places.nu and autodot.nu)
#
#   sync             check every repo, pull what is safe, push what is safe,
#                    then relink dot if a pull changed this machine's packages
#   sync dot         just one repo
#   sync --restart   ...and restart this shell at the end if Nushell config changed
#
# Never commits, never merges: anything unsafe is left alone and the table says why.
# Like a courier's round: collect, deliver, then tell me what needs my hand.

# What to tell me when a pull changes a package. Rules as data: add a row, not code.
const SYNC_NOTES = [
    {package: 'nushell', note: 'Nushell config changed: run exec nu in each open shell (or sync --restart)'}
    {package: 'emacs', note: 'Emacs config changed: restart Emacs to load it'}
    {package: 'systemd', note: 'autosync timer changed: run autosync.nu install'}
]

# One repo's round: check, pull if safe, push if safe; remember what the pull changed.
def sync-one [p: record]: nothing -> record {
    let c = repo-check $p
    let before = ^git -C $p.path rev-parse HEAD | str trim
    let pulled = if ($c.pull | str starts-with 'safe') {
        let r = ^git -C $p.path pull --ff-only --quiet | complete
        if $r.exit_code == 0 { 'pulled' } else { ('failed: ' + (first-line $r.stderr)) }
    } else {
        $c.pull
    }
    let after = ^git -C $p.path rev-parse HEAD | str trim
    let changed = if $before != $after {
        ^git -C $p.path diff --name-only $before $after | lines
    } else { [] }
    let s = repo-state $p false
    let pushed = if $s.ahead == null {
        'no upstream'
    } else if $s.ahead == 0 {
        'nothing to push'
    } else if $s.behind > 0 {
        'pull first'
    } else {
        let r = ^git -C $p.path push --quiet | complete
        if $r.exit_code == 0 { 'pushed' } else { ('failed: ' + (first-line $r.stderr)) }
    }
    repo-state $p false
    | insert pull $pulled
    | insert push $pushed
    | insert changed $changed
    | insert is_dot (($p.path | path expand) == (dot-dir | path expand))
    | move pull push --after repo
}

# Bring every repo (or one) up to date, then relink dot and say what needs a restart.
@example "Everything" {sync}
@example "Just dot" {sync dot}
@example "Everything, restarting this shell if Nushell config changed" {sync --restart}
def sync [
    name?: string@"nu-complete repos"   # One repo; leave out for all
    --restart                           # If Nushell config changed, restart this shell at the end
]: nothing -> table {
    let results = repo-places $name | par-each {|p| sync-one $p } | sort-by repo
    let dot_changes = $results | where is_dot | get changed | flatten
    let notes = if ($dot_changes | is-empty) {
        []
    } else {
        let r = dot-role
        if not $r.ok {
            [$"autodot: ($r.problem). Run: autodot init, then autodot stow \(the pulled changes are not linked yet\)"]
        } else {
            let touched = $dot_changes
                | each {|f| $f | split row '/' | first }
                | uniq
                | where {|pk| $pk in $r.packages }
            if ($touched | is-empty) {
                []
            } else {
                autodot stow
                $SYNC_NOTES | where {|n| $n.package in $touched } | get note
            }
        }
    }
    let table = $results | reject changed is_dot
    $notes | each {|n| print $"(ansi yellow)($n)(ansi reset)" } | ignore
    let nushell_changed = $notes | any {|n| $n | str starts-with 'Nushell' }
    if $restart and $nushell_changed {
        print $table
        print 'sync: restarting this shell with the new config'
        exec $nu.current-exe
    }
    $table
}
