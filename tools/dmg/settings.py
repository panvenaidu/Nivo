# dmgbuild settings, evaluated from the root of the project.
format = "UDZO"
compression_level = 9
files = [".build/Nivo.app"]
symlinks = {"Applications": "/Applications"}
icon = ".build/Nivo.app/Contents/Resources/AppIcon.icns"
background = ".build/dmg/background.png"
# Keep room for the title and path bars when Finder shows them.
window_rect = ((180, 140), (600, 396))
icon_size = 120
text_size = 14
icon_locations = {"Nivo.app": (150, 192), "Applications": (450, 192)}
