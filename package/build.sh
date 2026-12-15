#!/bin/bash
NAME=telly VERSION=0.1.0 REVISION=1
SUMMARY="Telly, live television over the internet"
DESCRIPTION="Thousands of public channels from all over the world, or those \
of any M3U playlist, with a guide to what is on them."
CATEGORIES="video"
LICENSE="MIT" COPYRIGHT="2026 Sente"
HOMEPAGE="https://getsente.io"
. "$(dirname "$0")/../lib.sh"

# Run from sente-os/packages, which has lib.sh: this folder is its
# packages/telly, and this repository its src/telly.
ocaml_program bin/telly.exe apps/Telly Telly.rdef Icon.rdef

deskbar_menu Telly
create_package lib:libgmp
