#!/usr/bin/env nu
# autosync.nu — keep every repo on this machine in step with GitHub, in the background.
#
# GitHub (origin) is the single source of truth; each machine just keeps up with it.
# A systemd timer runs this every 5 minutes, and Emacs runs it a few seconds after
# I capture or save a note. It touches only the repos I opt in, by name, in
# autosync.nuon; any other repo under ~/repos is never touched. Each round, for each one:
#
#   1. seal   `commit` repos only (my notes): commit what changed, named after the files
#   2. fetch  ask GitHub what is new
#   3. pull   bring it in, but only if nothing can be lost (fast-forward, or my
#             note commits replayed on top); if two machines changed the same
#             lines it stops, undoes its own attempt, and tells me
#   4. push   send what is sealed, once nothing is waiting to be pulled
#
# Like a postman's round: seal the letters on my desk, collect the post, deliver
# mine. He never opens anyone's letters, and he leaves a note when he can't deliver.
#
#   autosync.nu run [repo]         one round now (what the timer and Emacs run)
#   autosync.nu run --dry-run      say what a round would do; change nothing
#   autosync.nu run --pull-only    only bring changes in (Emacs runs this at start)
#   autosync.nu status             each repo's last result, and how old it is
#   autosync.nu log [--last 20]    what the worker has done, newest last
#   autosync.nu test-alert         send a test pop-up and say how it went
#   autosync.nu install            start the 5-minute timer (systemd), then prove it is enabled and active; --dry-run to preview
#   autosync.nu uninstall          stop the timer
#
# `sync` repos (dot) are never committed: half-written code is not a record, and
# committing stays with me, sunset and agents. They are only pulled and pushed when
# that is safe. Unlisted repos (team repos such as terraform-aws) are never touched
# at all: a shared history is mine to write by hand.
# Problems pop up on the desktop once, when they start and when they end: notify-send on
# Linux, a Windows toast from WSL2. Emacs shows them in the mode line until they are fixed
# (from needs-you.txt). `autosync.nu test-alert` checks the pop-up.
# After each round it also reads my GTD spaces against the binder's rules (gtd-check.nu)
# and pops up once when a rule starts breaking, once when all is clear.
# Its record lives in ~/.local/state/autosync/ (events.jsonl, last-run, last-online, needs-you.txt, gtd-checks.json).

const this_dir = path self | path dirname
const rules_file = $this_dir | path join 'autosync.nuon'

# ── Where things live ───────────────────────────────────────────────────

def state-dir []: nothing -> string {
    $env.XDG_STATE_HOME? | default ($env.HOME | path join '.local' 'state') | path join 'autosync'
}

def events-file []: nothing -> string { state-dir | path join 'events.jsonl' }

# Every git repo directly under ~/repos ($env.AUTOSYNC_REPOS to override, e.g. for tests).
def repos-dir []: nothing -> string {
    $env.AUTOSYNC_REPOS? | default ($env.HOME | path join 'repos')
}

# The modes a repo can be opted in with; anything else is a typo, and says so.
const modes = [commit sync]

def rules []: nothing -> record {
    # Opt-in: an unreadable rules file must stop the round loudly, never sync nothing in silence.
    let r = try { open $rules_file } catch {
        error make {msg: $"Can't read ($rules_file)", help: 'autosync syncs only the repos listed there; fix the file, then run again'}
    }
    let listed = $r.repos? | default {}
    let bad = $listed | transpose repo mode | where mode not-in $modes
    if ($bad | is-not-empty) {
        error make {msg: $"Unknown mode in ($rules_file): ($bad | each {|b| $'($b.repo): ($b.mode)' } | str join ', ')", help: $"Each repo is one of: ($modes | str join ', ')"}
    }
    {
        repos: $listed
        alert_offline_hours: ($r.alert_offline_hours? | default 2)
    }
}

# Git repos under ~/repos that autosync is not asked to touch (shown by status).
def unlisted []: nothing -> list<string> {
    let dir = repos-dir
    if not ($dir | path exists) { return [] }
    let listed = rules | get repos | columns
    ls $dir | where type == dir | get name
        | where {|p| $p | path join '.git' | path exists }
        | each {|p| $p | path basename }
        | where {|n| $n not-in $listed }
        | sort
}

def host []: nothing -> string {
    try { sys host | get hostname } catch { 'this machine' }
}

def stamp []: nothing -> string { date now | format date '%Y-%m-%dT%H:%M:%S%:z' }

def repos [name?: string]: nothing -> table {
    let r = rules
    let dir = repos-dir
    if not ($dir | path exists) { return [] }
    let all = ls $dir
        | where type == dir
        | get name
        | where {|p| $p | path join '.git' | path exists }
        | each {|p| {repo: ($p | path basename), path: $p} }
        | where {|x| $x.repo in ($r.repos | columns) }
        | each {|x| $x | insert commit (($r.repos | get $x.repo) == 'commit') }
        | sort-by repo
    if $name == null { return $all }
    if $name not-in ($r.repos | columns) {
        error make {msg: $"autosync leaves '($name)' alone", help: $"Only repos listed under repos in ($rules_file) are synced; add `($name): sync` there to opt it in"}
    }
    let hit = $all | where repo == $name
    if ($hit | is-empty) {
        error make {msg: $"No repo called '($name)' under ($dir)", help: $"Synced repos here: ($all | get repo | str join ', ')"}
    }
    $hit
}

# ── Git, never waiting for a password or a slow network ─────────────────

def --wrapped run-git [dir: string, ...args: string]: nothing -> record {
    ^git -C $dir ...$args | complete
}

# The network steps, with a stall limit so a dead Wi-Fi can't hang the round.
def --wrapped run-git-net [dir: string, ...args: string]: nothing -> record {
    ^git -C $dir -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=30 ...$args | complete
}

def first-line [text: string]: nothing -> string {
    $text | lines | where {|l| $l | str trim | is-not-empty } | first 1 | str join '' | str trim
}

# Why a network step failed, as one word (every failure has a reason).
def why-failed [stderr: string]: nothing -> string {
    let s = $stderr | str lowercase
    if ($s =~ 'permission denied|authentication failed|could not read username|terminal prompts disabled|returned error: 403|invalid username or password|host key verification failed') {
        'auth'
    } else if ($s =~ 'could not resolve|timed out|unreachable|connection refused|failed to connect|early eof|could not read from remote|operation too slow|connection reset|no route to host|unable to access|connect tunnel failed') {
        'offline'
    } else {
        'error'
    }
}

def ahead-behind [dir: string]: nothing -> record {
    let r = run-git $dir rev-list --left-right --count 'HEAD...@{upstream}'
    if $r.exit_code != 0 { return {ahead: 0, behind: 0} }
    let n = $r.stdout | str trim | split row -r '\s+' | each { into int }
    {ahead: $n.0, behind: $n.1}
}

# Files changed on both sides since they parted: where a conflict would be.
def both-changed [dir: string]: nothing -> list<string> {
    let base = run-git $dir merge-base HEAD '@{upstream}' | get stdout | str trim
    if ($base | is-empty) { return [] }
    let mine = run-git $dir diff --name-only $base HEAD | get stdout | lines
    let theirs = run-git $dir diff --name-only $base '@{upstream}' | get stdout | lines
    $mine | where {|f| $f in $theirs }
}

def dirty-files [dir: string]: nothing -> list<string> {
    run-git $dir status --porcelain | get stdout | lines | each {|l| $l | str substring 3.. }
}

# The message names the files, never the machine: a commit travels to GitHub,
# and a work laptop's hostname must not travel with it. The local event log
# (events.jsonl) still records the host, because it never leaves this machine.
def commit-message [files: list<string>]: nothing -> string {
    let names = $files | each { path basename } | uniq
    let shown = $names | first 3 | str join ', '
    let more = if ($names | length) > 3 { $" and (($names | length) - 3) more" } else { '' }
    $"autosync: ($shown)($more)"
}

# ── One repo's round ────────────────────────────────────────────────────

def round [r: record, dry_run: bool, pull_only: bool]: nothing -> record {
    let dir = $r.path
    mut did = []
    let gitdir = run-git $dir rev-parse --absolute-git-dir | get stdout | str trim
    let busy = ['rebase-merge' 'rebase-apply' 'MERGE_HEAD' 'CHERRY_PICK_HEAD']
        | where {|f| $gitdir | path join $f | path exists }
    if ($busy | is-not-empty) {
        return {repo: $r.repo, result: 'needs you', reason: 'half-finished', detail: 'a rebase or merge is half done: finish it or abort it (git status says how)', did: []}
    }
    let branch = run-git $dir branch --show-current | get stdout | str trim
    if ($branch | is-empty) {
        return {repo: $r.repo, result: 'needs you', reason: 'detached', detail: 'not on a branch: git switch main', did: []}
    }
    if (run-git $dir rev-parse --abbrev-ref '@{upstream}' | get exit_code) != 0 {
        return {repo: $r.repo, result: 'skipped', reason: 'no-upstream', detail: $"($branch) has no branch on GitHub to follow", did: []}
    }

    # 1. seal
    if $r.commit and not $pull_only {
        let files = dirty-files $dir
        if ($files | is-not-empty) {
            if $dry_run {
                $did = $did | append $"would commit ($files | length) file\(s\)"
            } else {
                run-git $dir add --all | ignore
                let c = run-git $dir commit --quiet -m (commit-message $files)
                if $c.exit_code != 0 {
                    return {repo: $r.repo, result: 'needs you', reason: 'commit-failed', detail: (first-line ($c.stderr + $c.stdout)), did: $did}
                }
                $did = $did | append $"committed ($files | length)"
            }
        }
    }

    # 2. fetch
    let f = run-git-net $dir fetch --quiet
    if $f.exit_code != 0 {
        let why = why-failed $f.stderr
        let result = if $why == 'offline' { 'offline' } else { 'needs you' }
        return {repo: $r.repo, result: $result, reason: $why, detail: (first-line $f.stderr), did: $did}
    }
    mkdir (state-dir)
    stamp | save --force (state-dir | path join 'last-online')

    # 3. pull
    let ab = ahead-behind $dir
    if $ab.behind > 0 {
        if $dry_run {
            $did = $did | append $"would pull ($ab.behind)"
        } else if $ab.ahead == 0 {
            # Nothing of mine in the way: just move forward. Git refuses (safely)
            # if an uncommitted change would be overwritten.
            let m = run-git $dir merge --ff-only --quiet '@{upstream}'
            if $m.exit_code != 0 {
                return {repo: $r.repo, result: 'needs you', reason: 'blocked', detail: $"can't pull: (first-line $m.stderr)", did: $did}
            }
            $did = $did | append $"pulled ($ab.behind)"
        } else if $r.commit {
            # Notes: replay my sealed commits on top of GitHub's. If the same lines
            # changed on both machines, undo the attempt and leave everything as it was.
            let b = run-git $dir -c rebase.autoStash=true rebase --quiet '@{upstream}'
            if $b.exit_code != 0 {
                run-git $dir rebase --abort | ignore
                let where = both-changed $dir | str join ', '
                return {repo: $r.repo, result: 'needs you', reason: 'conflict', detail: $"two machines changed the same lines in ($where); nothing is lost. Merge in Magit or git pull --rebase", did: $did}
            }
            $did = $did | append $"pulled ($ab.behind)"
        } else {
            return {repo: $r.repo, result: 'needs you', reason: 'diverged', detail: $"($ab.ahead) commit\(s\) here and ($ab.behind) on GitHub: pull --rebase when ready", did: $did}
        }
    }

    # 4. push
    if not $pull_only {
        let ab2 = if $dry_run { $ab } else { ahead-behind $dir }
        if $ab2.ahead > 0 {
            if $dry_run {
                $did = $did | append $"would push ($ab2.ahead)"
            } else {
                let p = run-git-net $dir push --quiet
                if $p.exit_code != 0 {
                    let why = why-failed $p.stderr
                    let result = if $why == 'offline' { 'offline' } else { 'needs you' }
                    return {repo: $r.repo, result: $result, reason: $why, detail: (first-line $p.stderr), did: $did}
                }
                $did = $did | append $"pushed ($ab2.ahead)"
            }
        }
    }
    {repo: $r.repo, result: 'ok', reason: '', detail: '', did: $did}
}

# ── The record, and telling me ──────────────────────────────────────────

def events []: nothing -> table {
    let file = events-file
    if not ($file | path exists) { return [] }
    # Strict when writing, forgiving when reading: skip a line that isn't JSON.
    open --raw $file | lines | each {|l| try { $l | from json } catch { null } } | compact
}

def last-by-repo []: nothing -> record {
    events | group-by repo | items {|repo, rows| {repo: $repo, last: ($rows | last)} } | reduce --fold {} {|it, acc| $acc | insert $it.repo $it.last }
}

# Where notify-send isn't installed but this is WSL2, Windows shows the pop-up.
def powershell-exe []: nothing -> string {
    let in_wsl = (try { open --raw /proc/version | str lowercase | str contains 'microsoft' } catch { false })
    if not $in_wsl { return '' }
    let found = which powershell.exe
    if ($found | is-not-empty) { return ($found | get 0.path) }
    let default = '/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
    if ($default | path exists) { $default } else { '' }
}

# A Windows toast, sent from WSL2. Title and body travel as environment
# variables (WSLENV), never pasted into the script, so no text can break it.
const TOAST_PS1 = r#'$ErrorActionPreference = "Stop"
[void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
[void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
$x = [Windows.Data.Xml.Dom.XmlDocument]::new()
$x.LoadXml("<toast><visual><binding template='ToastGeneric'><text/><text/></binding></visual></toast>")
$t = $x.GetElementsByTagName("text")
[void]$t.Item(0).AppendChild($x.CreateTextNode($env:AUTOSYNC_TITLE))
[void]$t.Item(1).AppendChild($x.CreateTextNode($env:AUTOSYNC_BODY))
$app = "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe"
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($app).Show([Windows.UI.Notifications.ToastNotification]::new($x))
'#

# Pop up on the desktop: notify-send on Linux, a Windows toast from WSL2.
# Returns how it was sent (or why not), so `test-alert` can say.
def notify [title: string, body: string, urgent: bool]: nothing -> string {
    if (which notify-send | is-not-empty) {
        let level = if $urgent { 'critical' } else { 'normal' }
        let r = ^notify-send --app-name=autosync --urgency $level $title $body | complete
        return (if $r.exit_code == 0 { 'notify-send' } else { $"notify-send failed: (first-line $r.stderr)" })
    }
    let ps = powershell-exe
    if ($ps | is-empty) { return 'no pop-up available here (install libnotify-bin)' }
    let r = with-env {
        AUTOSYNC_TITLE: $title
        AUTOSYNC_BODY: $body
        WSLENV: ([($env.WSLENV? | default '') 'AUTOSYNC_TITLE' 'AUTOSYNC_BODY'] | where {|x| $x | is-not-empty } | str join ':')
    } {
        $TOAST_PS1 | ^$ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command - | complete
    }
    if $r.exit_code == 0 and ($r.stderr | str trim | is-empty) { 'Windows toast' } else { $"Windows toast failed: (first-line ($r.stderr + $r.stdout))" }
}

# The problems right now, one line per repo, for Emacs's mode line.
# Rebuilt from the event log after every round (derived, never edited by hand);
# the file disappears when nothing needs me.
def problems-file []: nothing -> string { state-dir | path join 'needs-you.txt' }

def write-problems [] {
    let present = repos | get repo
    let last = last-by-repo
    let lines = $present | each {|repo|
        let e = $last | get -o $repo
        if $e != null and ($e.result == 'needs you' or $e.reason == 'offline-long') { $"($repo): ($e.detail)" }
    } | compact
    if ($lines | is-empty) { rm --force (problems-file) } else { $lines | str join "\n" | save --force (problems-file) }
}

# Offline for a while with changes not yet on GitHub? Then it's worth telling me.
def offline-too-long [r: record]: nothing -> bool {
    let file = state-dir | path join 'last-online'
    let since = if ($file | path exists) { open --raw $file | str trim | into datetime } else { return false }
    let hours = (rules).alert_offline_hours
    let waiting = (ahead-behind $r.path).ahead > 0 or ($r.commit and (dirty-files $r.path | is-not-empty))
    $waiting and ((date now) - $since) > ($hours * 1hr)
}

# Log what changed, and pop up only when a problem starts or ends (never every 5 minutes).
def record-and-tell [results: table, previous: record, repos_now: table] {
    mkdir (state-dir)
    for res in $results {
        let r = $repos_now | where repo == $res.repo | first
        let res = if $res.result == 'offline' and (offline-too-long $r) {
            $res | update reason 'offline-long' | update detail $"no connection to GitHub for over ((rules).alert_offline_hours) hours; changes here are not yet on GitHub"
        } else { $res }
        let before = $previous | get -o $res.repo
        let changed_state = $before == null or $before.result != $res.result or $before.reason != $res.reason
        if ($res.did | is-not-empty) or $changed_state {
            {time: (stamp), host: (host), repo: $res.repo, result: $res.result, reason: $res.reason, detail: $res.detail, did: $res.did}
            | to json --raw | $in + "\n" | save --append (events-file)
        }
        if $changed_state {
            if $res.result == 'needs you' or $res.reason == 'offline-long' {
                notify $"autosync: ($res.repo) needs you" $res.detail true | ignore
            } else if $res.result == 'ok' and $before != null and ($before.result == 'needs you' or $before.reason == 'offline-long') {
                let body = if ($res.did | is-empty) { 'up to date' } else { $res.did | str join ', ' }
                notify $"autosync: ($res.repo) back in sync" $body false | ignore
            }
        }
    }
}

# ── GTD checks: my binder's rules, told once ────────────────────────────
# After a round, each GTD space (a gtd-* commit repo) is read against the rules in
# ../elisp/gtd-check.el, through gtd-check.nu. Like a sync problem, it tells me once:
# a pop-up when a rule starts breaking (urgent for conflict markers), and one when
# every rule holds again. It never changes a file, and a failed check never stops a round.
def checks-file []: nothing -> string { state-dir | path join 'gtd-checks.json' }

def tell-checks [targets: table] {
    let script = $this_dir | path join 'gtd-check.nu'
    let before = try { open (checks-file) } catch { {} }
    mut now = $before
    for r in ($targets | where {|t| $t.commit and ($t.repo | str starts-with 'gtd-') }) {
        let run = ^nu $script json $r.path | complete
        if $run.exit_code != 0 { continue }
        let found = try { $run.stdout | from json } catch { [] }
        let rules_now = $found | get -o says | default [] | uniq
        let rules_before = $before | get -o $r.repo | default []
        let started = $rules_now | where {|s| $s not-in $rules_before }
        if ($started | is-not-empty) {
            let urgent = 'A file holds git conflict markers' in $started
            notify $"gtd checks: ($r.repo)" $"($started | str join '; ') \(M-x gtd-check lists each\)" $urgent | ignore
        } else if ($rules_now | is-empty) and ($rules_before | is-not-empty) {
            notify $"gtd checks: ($r.repo) all clear" 'Every binder rule holds' false | ignore
        }
        $now = $now | upsert $r.repo $rules_now
    }
    $now | to json | save --force (checks-file)
}

# ── One at a time ───────────────────────────────────────────────────────
# Emacs and the timer can both ask for a round. Only one runs; a request that
# arrives meanwhile leaves a note, and the running round goes once more.

def lock-dir []: nothing -> string { state-dir | path join 'lock' }
def again-file []: nothing -> string { state-dir | path join 'again' }

def take-lock []: nothing -> bool {
    mkdir (state-dir)
    let lock = lock-dir
    if ($lock | path exists) and ((date now) - (ls -D $lock | get 0.modified)) > 10min {
        rm --recursive --force $lock    # left behind by a round that died
    }
    (^mkdir $lock | complete | get exit_code) == 0
}

def brief [results: table]: nothing -> string {
    $results | each {|r|
        let what = if ($r.did | is-not-empty) { $r.did | str join ', ' } else if $r.result == 'ok' { 'up to date' } else { $r.result }
        let why = if $r.result in ['needs you' 'offline'] { $": ($r.detail)" } else { '' }
        $"($r.repo) ($what)($why)"
    } | str join ' · ' | $"autosync: ($in)"
}

# ── Commands ────────────────────────────────────────────────────────────

# ── Is the timer really on? ─────────────────────────────────────────────
# "On" means two facts: enabled (starts again after every login) and active
# (running now). Either alone is a timer that will quietly stop.
def timer-health []: nothing -> record {
    if (which systemctl | is-empty) or ((^systemctl --user is-system-running | complete).stdout | str trim) in ['offline' ''] {
        return {systemd: false, enabled: 'n/a', active: 'n/a', ok: true}
    }
    let enabled = ^systemctl --user is-enabled autosync.timer | complete | get stdout | str trim | default 'unknown'
    let active = ^systemctl --user is-active autosync.timer | complete | get stdout | str trim | default 'unknown'
    {systemd: true, enabled: $enabled, active: $active, ok: ($enabled == 'enabled' and $active == 'active')}
}

def timer-alert-file []: nothing -> string { state-dir | path join 'timer-alerted' }

# A timer that is off must say so out loud, from every round Emacs or I start,
# at most once an hour (a warning light, not a siren).
def alert-if-timer-off [] {
    let t = timer-health
    if $t.ok { rm --force (timer-alert-file); return }
    let file = timer-alert-file
    let recent = if ($file | path exists) { ((date now) - (open --raw $file | str trim | into datetime)) < 1hr } else { false }
    if $recent { return }
    notify 'autosync: the 5-minute timer is OFF' $"enabled: ($t.enabled), active: ($t.active). Notes are only synced when Emacs saves. Run: autosync.nu install" true | ignore
    mkdir (state-dir)
    stamp | save --force $file
}

# One round now: seal notes, pull what is safe, push what is sealed
def "main run" [
    repo?: string     # one repo; leave out for every repo under ~/repos
    --dry-run         # say what would happen; change nothing
    --pull-only       # only bring changes in (no commit, no push)
    --brief           # one line (for Emacs)
] {
    $env.GIT_TERMINAL_PROMPT = '0'
    if ($env.GIT_SSH_COMMAND? | is-empty) { $env.GIT_SSH_COMMAND = 'ssh -o BatchMode=yes -o ConnectTimeout=15' }
    let targets = repos $repo
    if $dry_run {
        let results = $targets | each {|r| round $r true $pull_only }
        return (if $brief { brief $results } else { $results | update did { str join ', ' } | select repo result did detail })
    }
    if not (take-lock) {
        touch (again-file)
        return (if $brief { 'autosync: a round is already running; it will include this' } else { [] })
    }
    mut results = []
    mut passes = 0
    loop {
        rm --force (again-file)
        let previous = last-by-repo
        $results = $targets | each {|r| round $r false $pull_only }
        record-and-tell $results $previous $targets
        $passes = $passes + 1
        if not ((again-file) | path exists) or $passes >= 3 { break }
    }
    write-problems
    try { tell-checks $targets }
    alert-if-timer-off
    stamp | save --force (state-dir | path join 'last-run')
    rm --recursive --force (lock-dir)
    if $brief { brief $results } else { $results | update did { str join ', ' } | select repo result did detail }
}

# Each repo's last result, and how old this machine's picture is
def "main status" [] {
    let last_run = state-dir | path join 'last-run'
    let ran = if ($last_run | path exists) { open --raw $last_run | str trim | into datetime | date humanize } else { 'never' }
    let t = timer-health
    let timer = if not $t.systemd { 'no systemd here (Emacs runs the rounds)' } else if $t.ok { 'on, every 5 minutes' } else {
        $"OFF \(enabled: ($t.enabled), active: ($t.active)\): run autosync.nu install"
    }
    print $"last round: ($ran)   timer: ($timer)"
    let left = unlisted
    if ($left | is-not-empty) { print $"left alone \(not in autosync.nuon\): ($left | str join ', ')" }
    let last = last-by-repo
    repos | each {|r|
        let e = $last | get -o $r.repo
        {
            repo: $r.repo
            mode: (if $r.commit { 'commit' } else { 'sync' })
            result: ($e.result? | default 'not yet')
            detail: ($e.detail? | default '')
            since: (if $e == null { '' } else { $e.time | into datetime | date humanize })
        }
    }
}

# What the worker has done, newest last
def "main log" [--last: int = 20] {
    events | last $last | update did { str join ', ' } | select time repo result did detail
}

# Start the 5-minute timer (the unit files come from dot's systemd package via dot stow)
def "main install" [--dry-run] {
    if (which systemctl | is-empty) or ((^systemctl --user is-system-running | complete).stdout | str trim) in ['offline' ''] {
        print 'No systemd user session here (e.g. WSL2 without systemd=true): Emacs runs a round every 5 minutes instead.'
        return
    }
    let unit = $env.HOME | path join '.config' 'systemd' 'user' 'autosync.timer'
    if not ($unit | path exists) {
        error make {msg: 'The timer is not linked yet', help: 'Add systemd to this role in stow-profiles.nuon if needed, then: dot stow'}
    }
    # A link left pointing at nothing (e.g. a timers.target.wants folder that once lived
    # in dot) makes `systemctl enable` fail with "does not exist". Remove only dangling
    # links at these two paths; a working link or a real folder is never touched.
    let wants = $env.HOME | path join '.config' 'systemd' 'user' 'timers.target.wants'
    for p in [$wants ($wants | path join 'autosync.timer')] {
        if ($p | path type) == 'symlink' and not ($p | path exists) {
            if $dry_run { print $"rm ($p)   # dangling link" } else {
                rm $p
                print $"autosync: removed a dangling link: ($p)"
            }
        }
    }
    let steps = [
        [systemctl --user daemon-reload]
        [systemctl --user enable --now autosync.timer]
    ]
    for s in $steps {
        if $dry_run { print ($s | str join ' ') } else { run-external ...$s }
    }
    if $dry_run { return }
    ^systemctl --user list-timers autosync.timer
    # Trust the result, not the command: enable can leave the timer only "linked",
    # which runs now but not after the next login, so check and say so.
    let t = timer-health
    if not $t.ok {
        error make {
            msg: $"autosync timer is not fully on \(enabled: ($t.enabled), active: ($t.active)\)"
            help: 'It needs enabled plus active. Look at: ls -la ~/.config/systemd/user/timers.target.wants/'
        }
    }
    rm --force (timer-alert-file)
    print 'autosync: timer enabled (survives a reboot) and active (running now)'
}

# Stop the timer
def "main uninstall" [] {
    ^systemctl --user disable --now autosync.timer
}

# Send a test pop-up, and say which way it went (notify-send, a Windows toast, or why not)
def "main test-alert" [] {
    notify 'autosync: test' 'If you can read this, autosync can reach you.' false
}

def main [] {
    print 'autosync.nu: run [repo] [--dry-run] [--pull-only] · status · log · test-alert · install · uninstall'
}
