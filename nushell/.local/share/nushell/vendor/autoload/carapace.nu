# carapace.nu — external completer, a fixed, stowed file (principle 17)
# ---------------------------------------------------------------
# Started from `carapace _carapace nushell` (carapace-bin 1.8.0), with one change:
# the completer declares `place`, not the positional `spans` that Nushell 0.116
# deprecates. Nushell hands it one record; `$place.command` is the token list of
# the command being completed (the old `$spans`), even after a pipe or a `;`.
# Check it by hand: commandline complete --input
# After a carapace upgrade, compare: carapace _carapace nushell

$env.PATH = ($env.PATH | split row (char esep) | where { $in != ($env.HOME | path join ".config/carapace/bin") } | prepend ($env.HOME | path join ".config/carapace/bin"))

def --env get-env [name] { $env | get $name }
def --env set-env [name, value] { load-env { $name: $value } }
def --env unset-env [name] { hide-env $name }

let carapace_completer = {|place|
  let words = $place.command

  # if the current command is an alias, put the first word of its expansion first
  let expanded_alias = (scope aliases | where name == $words.0 | $in.0?.expansion?)
  let words = (if $expanded_alias != null {
    $words | skip 1 | prepend ($expanded_alias | split row " " | take 1)
  } else {
    $words
  })

  if ($words | length) == 1 {
    null
  } else {
    with-env {
      CARAPACE_SHELL: 'nushell'
      CARAPACE_SHELL_ALIASES: (scope aliases | get name | uniq | str join "\n")
      CARAPACE_SHELL_BUILTINS: (help commands | where category != "" | get name | each { split row " " | first } | uniq | str join "\n")
      CARAPACE_SHELL_FUNCTIONS: (help commands | where category == "" | get name | each { split row " " | first } | uniq | str join "\n")
      CARAPACE_SHELL_VARIABLES: (scope variables | get name | uniq | str join "\n")
    } {
      carapace $words.0 nushell ...$words | from json
    }
  }
}

$env.config.completions.external.enable = true
$env.config.completions.external.completer = $carapace_completer
