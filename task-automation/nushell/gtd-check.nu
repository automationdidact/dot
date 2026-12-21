#!/usr/bin/env nu
# gtd-check.nu — Aaron's binder rules, read against a GTD space, for autosync.
# Same rules as ../elisp/gtd-check.el. Never changes a file.
#
# Usage: nu gtd-check.nu json <space-dir>
# Prints JSON: {"says": [rule messages...]}

def main [dir: path, format: string = 'json'] {
    let ctx = ['@calls' '@computer' '@errands' '@office' '@home' '@agendas' '@read' '@anywhere']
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

    # project-without-next
    let proj = ($dir | path join 'projects.org')
    let tasks = ($dir | path join 'tasks.org')
    if ($proj | path exists) and ($tasks | path exists) {
        let pt = (open --raw $proj)
        let tt = (open --raw $tasks)
        let active = ($pt | lines | where {|l| $l =~ '^\* ' and not ($l =~ '\* (DONE)\b' ) }
            | each {|l| $l | str replace -r '^\*+' '' | str trim }
            | where {|h| not ($h =~ '^DONE\b') })
        let with_next = ($tt | lines | where {|l| $l =~ '^\* NEXT' }
            | each {|l| $l | parse -r ':PROJECT: (?<p>.+)' | get -o p | default '' })
        # :PROJECT: lines follow the NEXT heading line in properties
        let proj_props = ($tt | lines | where {|l| $l =~ '^:PROJECT: ' } | each {|l| $l | str replace ':PROJECT: ' '' })
        for p in $active {
            if $p not-in $proj_props {
                $says = ($says | append 'An active project has no NEXT action in tasks.org')
            }
        }
    }

    if $format == 'json' {
        {says: ($says | uniq)} | to json -r
    } else {
        $says | uniq | each {|s| print $s }
    }
}
