# dot.nu — say what this machine is, and keep its config linked
# (Stow: nushell vendor/autoload)
#
#   dot init           say what this machine is (writes ~/.config/dot/role)
#   dot status         this machine's role, its packages, and whether each is linked
#   dot stow           relink this role's packages, from any folder
#   dot stow --dry-run show what would be linked, change nothing
#
# Like terraform init: nothing is linked until the machine has said what it is,
# and every new shell says so until it has.
# Profiles are data, in dot/stow-profiles.nuon; the role is one word on this machine.
# Like a uniform: the wardrobe (profiles) lives in dot, the machine only says which one it wears.

# Where dot lives (override with $env.DOT_DIR).
def dot-dir []: nothing -> string {
    $env.DOT_DIR? | default ($env.HOME | path join 'repos' 'dot')
}

# The one-word role file on this machine.
def dot-role-file []: nothing -> string {
    $env.HOME | path join '.config' 'dot' 'role'
}

# Every profile: role name -> list of stow packages.
def dot-profiles []: nothing -> record {
    let file = dot-dir | path join 'stow-profiles.nuon'
    if ($file | path exists) { open $file } else { {} }
}

# This machine's role, checked: {ok, role, packages, problem}.
def dot-role []: nothing -> record {
    let profiles = dot-profiles
    let file = dot-role-file
    if ($profiles | is-empty) {
        return {ok: false, role: null, packages: [], problem: $"no profiles in (dot-dir | path join 'stow-profiles.nuon')"}
    }
    if not ($file | path exists) {
        return {ok: false, role: null, packages: [], problem: 'this machine is not initialised'}
    }
    let role = open --raw $file | str trim
    if $role not-in ($profiles | columns) {
        return {ok: false, role: $role, packages: [], problem: $"role '($role)' is not one of: ($profiles | columns | str join ', ')"}
    }
    {ok: true, role: $role, packages: ($profiles | get $role), problem: null}
}

def "nu-complete dot roles" [] {
    dot-profiles | columns
}

# The parent command: without it, nushell never registers the 'dot' name,
# so 'dot init' / 'dot status' / 'dot stow' are unreachable.
def dot []: nothing -> nothing {
    print 'usage: dot init | dot status | dot stow [--dry-run]'
}

# Say what this machine is. Safe to re-run: it shows the current role and asks before changing it.
@example "Choose from a list" {dot init}
@example "Say it directly" {dot init work}
def "dot init" [
    role?: string@"nu-complete dot roles"   # A role from stow-profiles.nuon
]: nothing -> nothing {
    let profiles = dot-profiles
    if ($profiles | is-empty) {
        error make {msg: 'dot: no profiles to choose from', help: $"Create (dot-dir | path join 'stow-profiles.nuon'), e.g. {work: [bash emacs nushell]}"}
    }
    let current = dot-role
    let choice = if $role != null {
        $role
    } else {
        let prompt = if $current.ok {
            $"This machine is '($current.role)'. Pick a role \(Esc keeps it\):"
        } else {
            'What is this machine? (Esc to cancel)'
        }
        $profiles | columns | input list $prompt
    }
    if $choice == null { return }
    if $choice not-in ($profiles | columns) {
        error make {msg: $"dot: '($choice)' is not a role", help: $"Roles: ($profiles | columns | str join ', ')"}
    }
    if $current.ok and $current.role == $choice {
        print $"dot: this machine is already '($choice)'. Nothing changed."
        return
    }
    if $current.ok and $role != null {
        let answer = input $"dot: change this machine from '($current.role)' to '($choice)'? [y/N] "
        if ($answer | str trim) not-in [y Y yes Yes] {
            print 'dot: nothing changed.'
            return
        }
    }
    let file = dot-role-file
    mkdir ($file | path dirname)
    $choice | save --force $file
    print $"dot: this machine is now '($choice)' \(($file)\). Next: dot stow"
}

# One package's link state, by asking stow for a dry run.
def dot-link-state [package: string]: nothing -> string {
    let r = ^stow --dir (dot-dir) --target $env.HOME --no --verbose=1 $package | complete
    if $r.exit_code != 0 {
        'conflict (see dot stow --dry-run)'
    } else if ($r.stderr | str contains 'LINK:') {
        'not linked'
    } else {
        'linked'
    }
}

# This machine's role, its packages and whether each is linked; plus packages no profile uses.
@example "How is this machine set up?" {dot status}
def "dot status" []: nothing -> record {
    let r = dot-role
    let dot = dot-dir
    let profiles = dot-profiles
    # A stow package is a folder holding at least one dotfile (bash/.bashrc,
    # emacs/.emacs.d); projects/ and task-automation/ hold none, so they aren't.
    let in_repo = ls $dot
        | where type == dir
        | get name
        | where {|d| not (($d | path basename) | str starts-with '.') }
        | where {|d| ls --all $d | get name | any {|f| $f | path basename | str starts-with '.' } }
        | each {|d| $d | path basename }
    let used = $profiles | values | flatten | uniq
    {
        role: (if $r.ok { $r.role } else { $"none: ($r.problem). Run: dot init" })
        packages: ($r.packages | each {|pk| {package: $pk, state: (dot-link-state $pk)} })
        'in no profile': ($in_repo | where {|n| $n not-in $used })
    }
}

# Relink this role's packages from any folder. Stow checks everything first,
# so a conflict stops it before anything changes.
@example "Relink this machine's packages" {dot stow}
@example "See what would change" {dot stow --dry-run}
def "dot stow" [
    --dry-run (-n)   # Show what would be linked; change nothing
]: nothing -> nothing {
    let r = dot-role
    if not $r.ok {
        error make {msg: $"dot: ($r.problem)", help: 'Run: dot init'}
    }
    let mode = if $dry_run { [--no --verbose=1] } else { [] }
    let result = ^stow --dir (dot-dir) --target $env.HOME --restow ...$mode ...$r.packages | complete
    if $result.exit_code != 0 {
        error make {msg: 'dot: stow found a problem, so nothing was changed', help: ($result.stderr | str trim)}
    }
    if $dry_run {
        print ($result.stderr | str trim)
    } else {
        print $"dot: relinked ($r.packages | str join ', ') for '($r.role)'"
    }
}

# The failsafe: every new shell checks the role, like terraform reminding me to init.
do {
    let r = dot-role
    if not $r.ok {
        print $"(ansi yellow)dot: ($r.problem). Run: dot init(ansi reset)"
    }
}
