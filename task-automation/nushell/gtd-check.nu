#!/usr/bin/env nu
# gtd-check.nu — Aaron's binder rules, read against a GTD space, for autosync.
# Same rules as ../elisp/gtd-check.el. Never changes a file.
#
# Usage: nu gtd-check.nu json <space-dir>
# Prints JSON: {"says": [rule messages...]}

# Parse a projects.org body into {title code done} records: each '* ' heading
# plus its :CODE: property.
def parse-projects [text: string] {
    mut out = []
    mut cur: record = {title: '', code: '', done: false}
    for l in ($text | lines) {
        if ($l =~ '^\* ') {
            if $cur.title != '' { $out = ($out | append $cur) }
            let title = ($l | str replace -r '^\*+' '' | str trim)
            $cur = {title: $title, code: '', done: ($title =~ '^DONE\b')}
        } else if ($l =~ '^:CODE: ') and $cur.title != '' {
            $cur.code = ($l | str replace ':CODE: ' '' | str trim)
        }
    }
    if $cur.title != '' { $out = ($out | append $cur) }
    $out
}

# Parse a tasks.org body into NEXT records {code proj}.
def parse-nexts [text: string] {
    mut out = []
    mut cur: record = {code: '', proj: ''}
    for l in ($text | lines) {
        if ($l =~ '^\* NEXT\b') {
            if ($cur.code != '') or ($cur.proj != '') { $out = ($out | append $cur) }
            $cur = {code: '', proj: ''}
        } else if ($l =~ '^:PROJECT_CODE: ') and $cur != null {
            $cur.code = ($l | str replace ':PROJECT_CODE: ' '' | str trim)
        } else if ($l =~ '^:PROJECT: ') and $cur != null {
            $cur.proj = ($l | str replace ':PROJECT: ' '' | str trim)
        }
    }
    if ($cur.code != '') or ($cur.proj != '') { $out = ($out | append $cur) }
    $out
}

def main [dir: path, format: string = 'json'] {
    let ctx = ['@calls' '@computer' '@email' '@messages' '@errands' '@office' '@home' '@agendas' '@read' '@anywhere']
    mut says = []
    let orgs = ls $dir | where name =~ '\.org$' and type == file | get name

    for f in $orgs {
        let text = (open --raw $f)
        if ($text | str contains '<<<<<<<') or ($text | str contains '>>>>>>>') {
            $says = ($says | append 'A file holds git conflict markers')
        }
        let base = ($f | path basename)
        if $base == 'projects.org' {
            let hits = ($text | lines | where {|l| $l =~ '^\*+ (TODO|NEXT|WAITING)\b'} | length)
            if $hits > 0 { $says = ($says | append 'projects.org holds a TODO/NEXT/WAITING keyword (actions live in tasks.org)') }
            let cookies = ($text | lines | where {|l| $l =~ '\[[0-9]*[%/][0-9]*\]'} | length)
            if $cookies > 0 { $says = ($says | append 'projects.org holds a progress cookie (flat projects have none)') }
            # Project Support is the only legal child heading.
            let badkids = ($text | lines | where {|l| $l =~ '^\*\* ' and not ($l =~ '^\*\* Project Support\s*$')} | length)
            if $badkids > 0 { $says = ($says | append "A project's only child heading must be Project Support (flat projects, 2026-12-21)") }
            # Every active project carries a :CODE:.
            let nocode = (parse-projects $text | where {|c| $c.code == '' } | length)
            if $nocode > 0 { $says = ($says | append 'A project has no :CODE: property (P-YYMM-NN)') }
        }
        if $base == 'someday-maybe.org' {
            let hits = ($text | lines | where {|l| $l =~ '^\*+ (TODO|NEXT|WAITING)\b'} | length)
            if $hits > 0 { $says = ($says | append 'someday-maybe.org holds a TODO item (someday items carry no keyword)') }
        } else if $base !~ '^(inbox|inbox-mobile|calendar)\.org$' {
            # TODO is a staging state of the in-baskets only; :routine: repeats wait for their date, not clarify.
            let hits = ($text | lines | where {|l| $l =~ '^\*+ TODO\b' and not ($l =~ ':routine:') } | length)
            if $hits > 0 { $says = ($says | append 'A TODO exists outside the in-baskets - clarify it') }
        }
        if $base == 'tasks.org' {
            let bad = ($text | lines | where {|l| $l =~ '^\* NEXT' } | where {|l|
                let tags = ($l | str replace -r '^.*?' '')
                not ($ctx | any {|c| $l | str contains $c })
            } | length)
            if $bad > 0 { $says = ($says | append 'A NEXT action carries no context tag') }
            let illegal = ($text | lines | where {|l| $l =~ ':(@[a-z]+):'} | where {|l|
                let m = ($l | parse -r ':(?<tag>@\w+):' | get -o tag | default [])
                not ($m | all {|t| $t in $ctx })
            } | length)
            if $illegal > 0 { $says = ($says | append 'A context tag outside the Allen list is in use') }
        }
    }

    # project-without-next / project-multi-next: joined by :PROJECT_CODE:
    # matching the project's :CODE: (fallback: the old :PROJECT: name match).
    let proj = ($dir | path join 'projects.org')
    let tasks = ($dir | path join 'tasks.org')
    if ($proj | path exists) and ($tasks | path exists) {
        let tt = (open --raw $tasks)
        # Parse projects: each '* ' heading with its CODE property.
        let projs = (parse-projects (open --raw $proj))
        # Parse tasks: NEXT headings with their PROJECT_CODE/PROJECT properties.
        let nexts = (parse-nexts $tt)
        for p in $projs {
            if $p.done { continue }
            let m = ($nexts | where {|n|
                (($n.code != '') and ($n.code == $p.code)) or (($n.proj != '') and ($n.proj == $p.title))
            })
            if ($m | length) == 0 {
                $says = ($says | append 'An active project has no NEXT action in tasks.org')
            } else if ($m | length) > 1 {
                $says = ($says | append 'A project has more than one NEXT action in tasks.org (exactly one per project)')
            }
        }
    }

    if $format == 'json' {
        {says: ($says | uniq)} | to json -r
    } else {
        $says | uniq | each {|s| print $s }
    }
}
