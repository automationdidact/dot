# emacs.nu — open files in my Emacs daemon (Stow: nushell vendor/autoload)
#
# Why a daemon: on my work laptop, WSLg windows can vanish when the lid
# closes. The daemon holds the buffers, so I just open a new window with
# `em` and carry on. Starts the daemon first if it isn't running.
#
# Use the Lucid build (sudo apt install emacs-lucid): Emacs's own PROBLEMS
# file says a GTK build must exit when its display disappears; Lucid recovers.

# Open files (or just a window) in the running Emacs; start it if needed.
def em [...files: path] {
    ^emacsclient --create-frame --no-wait --alternate-editor='' ...$files
}
