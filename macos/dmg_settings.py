# dmgbuild settings for the ODX DMG (see configure_macos.sh dist)
# Usage: dmgbuild -s dmg_settings.py -D app=/path/to/ODX.app -D background=/path/to/bg.tiff "ODX" out.dmg
# Positions must match make_assets.py

import os

application = defines['app']
appname = os.path.basename(application)

format = 'ULFO'
# Finder may ignore the layout (background, icon positions) of APFS images
filesystem = 'HFS+'
files = [application]
symlinks = {'Applications': '/Applications'}

background = defines['background']
window_rect = ((200, 200), (660, 400))
default_view = 'icon-view'
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 160
text_size = 13
icon_locations = {
    'Applications': (170, 185),
    appname: (490, 185),
}
