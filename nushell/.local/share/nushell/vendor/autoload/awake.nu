# awake.nu — keep the computer awake (screen on, no sleep) while something runs
# (Stow: nushell vendor/autoload)
#
#   awake                                        until Ctrl-C (a work-from-home day)
#   awake transcripts-raw.nu fetch re-dossett    only while the overnight download runs
#
# Nothing is changed in Settings: the hold ends by itself when the command
# finishes or I press Ctrl-C, so I can't forget to switch it back.
# Like a "do not disturb" sign on the door, taken down when I leave the room.
# GNOME's own tool (gnome-session-inhibit) keeps the screen on; elsewhere,
# systemd-inhibit stops the computer going to sleep.
# It can't stop a closed lid: leave the lid open.

# Keep the screen on and the computer awake while COMMAND runs (or until Ctrl-C).
@example "All day, until Ctrl-C" {awake}
@example "Only while the download runs" {awake transcripts-raw.nu fetch re-dossett}
def awake [
    ...command: string                  # What to run while awake (nothing: hold until Ctrl-C)
    --why: string = 'awake (Nushell)'   # The reason GNOME shows for the hold
]: nothing -> any {
    let doing = if ($command | is-empty) { 'until Ctrl-C' } else { $"while ($command | str join ' ') runs" }
    if (which gnome-session-inhibit | is-not-empty) {
        print $"(ansi green)awake(ansi reset): screen on and no sleep ($doing)"
        if ($command | is-empty) {
            ^gnome-session-inhibit --app-id awake --reason $why --inhibit idle:suspend --inhibit-only
        } else {
            ^gnome-session-inhibit --app-id awake --reason $why --inhibit idle:suspend ...$command
        }
    } else if (which systemd-inhibit | is-not-empty) {
        print $"(ansi green)awake(ansi reset): no sleep ($doing) \(screen may still dim: not a GNOME session\)"
        let run = if ($command | is-empty) { [sleep infinity] } else { $command }
        ^systemd-inhibit --what=idle:sleep --who=awake --why=$why ...$run
    } else {
        error make {msg: 'Neither gnome-session-inhibit nor systemd-inhibit is installed'}
    }
}
