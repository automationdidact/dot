# outlook-calendar.nu — my Outlook calendar as an org file (Stow: nushell vendor/autoload)
#
# `calendar-sync` asks classic Outlook, on this Windows laptop, for my
# calendar and writes ~/repos/gtd-professional/calendar.org, which org-agenda shows.
#
# Why this way:
#   - nothing is published (no public ICS link), no app is registered,
#     nothing leaves the laptop: it is the Outlook I'm already signed in to
#   - new Outlook has no programming interface on Windows; classic Outlook
#     does (COM). Classic only needs to be installed: Windows starts it in
#     the background when asked
#   - calendar.org is rebuilt every run (derived, principle 18), so it is
#     never edited by hand and is kept out of git (.gitignore in gtd-professional)
#
# The PowerShell is sent as -EncodedCommand (base64 of UTF-16LE), so no
# quoting can break between Linux and Windows and no script file is run
# (execution policy applies to script files, not to commands).

const outlook_script = r#'
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$inv = [Globalization.CultureInfo]::InvariantCulture
$daysBack = __BACK__
$daysAhead = __AHEAD__
try { $outlook = New-Object -ComObject Outlook.Application }
catch { [Console]::Error.WriteLine('NO_CLASSIC_OUTLOOK: ' + $_.Exception.Message); exit 3 }
$items = $outlook.GetNamespace('MAPI').GetDefaultFolder(9).Items
$items.Sort('[Start]')
$items.IncludeRecurrences = $true
$from = (Get-Date).Date.AddDays(-$daysBack)
$to = (Get-Date).Date.AddDays($daysAhead)
$filter = '[Start] >= ''' + $from.ToString('g') + ''' AND [Start] < ''' + $to.ToString('g') + ''''
$out = New-Object System.Collections.Generic.List[string]
foreach ($a in $items.Restrict($filter)) {
  if ($a.MeetingStatus -eq 5 -or $a.MeetingStatus -eq 7) { continue }
  $title = ([string]$a.Subject -replace '[\r\n]+', ' ').Trim()
  if (-not $title) { $title = '(no title)' }
  if ($a.AllDayEvent) {
    $last = $a.End.AddDays(-1)
    $when = '<' + $a.Start.ToString('yyyy-MM-dd ddd', $inv) + '>'
    if ($last.Date -gt $a.Start.Date) { $when = $when + '--<' + $last.ToString('yyyy-MM-dd ddd', $inv) + '>' }
  } else {
    $when = '<' + $a.Start.ToString('yyyy-MM-dd ddd HH:mm', $inv) + '-' + $a.End.ToString('HH:mm', $inv) + '>'
  }
  $out.Add('* ' + $title)
  $out.Add($when)
  if ($a.Location) { $out.Add('Location: ' + ([string]$a.Location -replace '[\r\n]+', ' ')) }
}
[Console]::Out.Write(($out -join [string][char]10))
'#

# Where Windows PowerShell is. WSL usually adds Windows folders to PATH, but
# not when appendWindowsPath is off (/etc/wsl.conf) or a shell sets its own
# PATH, so fall back to its fixed place on the C: drive.
def powershell-exe []: nothing -> any {
    let on_path = (which powershell.exe | get path.0?)
    if $on_path != null { return $on_path }
    let candidates = [
        ($env.POWERSHELL_EXE? | default '')
        '/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'
    ]
    $candidates | where {|p| $p != '' and ($p | path exists) } | get 0?
}

# PowerShell's -EncodedCommand wants base64 of UTF-16LE. For ASCII text that
# is each byte followed by a zero byte.
def outlook-encode [script: string]: nothing -> string {
    if ($script | str replace --all --regex '[\x00-\x7F]' '' | is-not-empty) {
        error make {msg: 'The Outlook script must be plain ASCII to encode it'}
    }
    $script | split chars | each {|c| $c | encode utf-8 | bytes add 0x[00] --end } | bytes collect | encode base64
}

# Write my Outlook calendar to calendar.org for org-agenda.
@example "The usual: last week to four weeks ahead" {calendar-sync}
@example "A longer look ahead" {calendar-sync --ahead 60}
def calendar-sync [
    --back: int = 7            # days into the past
    --ahead: int = 28          # days into the future
    --to: path                 # where to write (default ~/repos/gtd-professional/calendar.org)
] {
    let target = ($to | default '~/repos/gtd-professional/calendar.org' | path expand)
    if not ($target | path dirname | path exists) {
        error make {msg: $"($target | path dirname) doesn't exist", help: 'Clone my work org repo to ~/repos/gtd-professional, or pass --to'}
    }
    let powershell = (powershell-exe)
    if $powershell == null {
        error make {msg: 'powershell.exe not found', help: 'This only works in WSL on the Windows laptop. Checked: PATH, $env.POWERSHELL_EXE, /mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe'}
    }
    let script = ($outlook_script | str replace '__BACK__' ($back | into string) | str replace '__AHEAD__' ($ahead | into string))
    let result = (^$powershell -NoProfile -NonInteractive -EncodedCommand (outlook-encode $script) | complete)
    if $result.exit_code == 3 {
        error make {msg: 'Classic Outlook is not available on this laptop', help: $"Install or enable 'Outlook \(classic\)' and open it once to set up the profile. Details: ($result.stderr | str trim)"}
    }
    if $result.exit_code != 0 {
        error make {msg: 'Reading the Outlook calendar failed', help: ($result.stderr | str trim)}
    }
    let body = ($result.stdout | str replace --all "\r" '')
    let header = [
        '#+TITLE: Calendar (from Outlook)'
        '#+STARTUP: overview'
        $"# Rebuilt by calendar-sync at (date now | format date '%Y-%m-%d %H:%M'). Don't edit: changes are overwritten."
        ''
    ] | str join "\n"
    let tmp = $"($target).tmp"
    $header + $body + "\n" | save --force $tmp
    mv --force $tmp $target
    let count = ($body | lines | where {|l| $l starts-with '* ' } | length)
    print $"(ansi green)✓(ansi reset)  ($count) calendar entries → ($target)"
}
