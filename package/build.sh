#!/bin/bash
NAME=telly VERSION=0.1.0 REVISION=1
SUMMARY="Telly, live television over the internet"
DESCRIPTION="Thousands of public channels from all over the world, or those \
of any M3U playlist, with a guide to what is on them."
CATEGORIES="video"
LICENSE="MIT" COPYRIGHT="2026 Sente"
HOMEPAGE="https://getsente.io"
. "$(dirname "$0")/../lib.sh"

# Run on Haiku from sente-os/packages, which has lib.sh: this folder is its
# packages/telly, and this repository its src/telly.
ocaml_libraries
opam exec -- dune build --profile release bin/telly.exe > "$WORK/build.log" 2>&1
APP=$STAGE$PREFIX/apps/Telly
mkdir -p "$(dirname "$APP")"
cp _build/default/bin/telly.exe "$APP"
chmod 755 "$APP"
rc -o "$WORK/Telly.rsrc" "$REPO/packages/telly/Telly.rdef" \
	"$REPO/packages/telly/Icon.rdef"
xres -o "$APP" "$WORK/Telly.rsrc"
mimeset -f "$APP"

MENU=$STAGE$PREFIX/data/deskbar/menu/Applications
mkdir -p "$MENU"
ln -s ../../../../apps/Telly "$MENU/Telly"
create_package lib:libcurl lib:libcrypto
