#!/bin/bash
NAME=telly VERSION=0.2.4 REVISION=1
SUMMARY="An IPTV player"
DESCRIPTION="Watch live television from around the world. Browse channels by \
country, see what is on in the guide, and add M3U playlists of your own."
LICENSE="MIT" COPYRIGHT="2026 Sente"
HOMEPAGE="https://github.com/sente-os/telly https://getsente.io"
. "$(dirname "$0")/../lib.sh"

# Run from sente-os/packages, which has lib.sh: this folder is its
# packages/telly, and this repository its src/telly.
ocaml_program bin/telly.exe apps/Telly Telly.rdef Icon.rdef

deskbar_menu Telly
create_package
