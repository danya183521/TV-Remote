# dmgbuild settings for the TV Remote installer image (see scripts/make-dmg.sh).
# dmgbuild writes the window's layout itself, so no Finder scripting is involved.
app = defines["app"]  # noqa: F821 – dmgbuild provides `defines`

format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
# No hide_extensions: it writes Finder info onto the app, which breaks its code signature.

background = defines["background"]  # noqa: F821
window_rect = ((240, 180), (640, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 112
text_size = 13
arrange_by = None
icon_locations = {
    "TV Remote.app": (180, 190),
    "Applications": (460, 190),
}
