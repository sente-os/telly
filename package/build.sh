#!/bin/bash
NAME=telly VERSION=0.2.5 REVISION=1
SUMMARY="An IPTV player"
DESCRIPTION="Telly has some 2,000 free channels from more than 80 countries. \
Pick a country and start watching, with nothing to sign up for, or add \
playlists of your own."
LICENSE="MIT" COPYRIGHT="2026 Sente"
HOMEPAGE="https://github.com/sente-os/telly https://getsente.io"
. "$(dirname "$0")/../lib.sh"

# Run from sente-os/packages, which has lib.sh: this folder is its
# packages/telly, and this repository its src/telly.
ocaml_program bin/telly.exe apps/Telly Telly.rdef Icon.rdef

deskbar_menu Telly
create_package
