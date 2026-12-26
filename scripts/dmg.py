"""Finder layout for the public disk image. Run from the repository root."""
files = [defines["app"]]
symlinks = {"Applications": "/Applications"}
window_rect = ((180, 180), (540, 270))
icon_locations = {"Whichbit.app": (135, 125), "Applications": (405, 125)}
icon_size = 102
text_size = 14
format = "UDZO"
filesystem = "APFS"
