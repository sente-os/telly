# AGENTS.md

Telly is in OCaml: live television over the internet, for Haiku,
on guitype.

## Commands

```sh
make setup    # once
make test
make lint
```

They run on any system: where there is no Haiku, its Media Kit is stubs that
refuse a call (`stream/elsewhere_stubs.c`).

## Layout

```
channels/  what is read, without the network: M3U playlists, HLS lists, their
           cipher, XMLTV schedules, and the names two lists call one channel
stream/    a broadcast fetched and followed, over guitype-web's client, and
           decoded, in C++ over the Media Kit
screens/   its windows: the channels and what is watched, the Guide, the
           playlists, and what it keeps; given the player, the web, the clocks
           and the folders
bin/       the program: the windows, on this computer
test/      tests: test_screens.mlx uses the windows with no display, and
           test_tuner.ml follows a broadcast with no network or player
package/   its package's recipe, for air/OS and Haiku
```

## Rules

- Pictures and sound are decoded by the Media Kit alone, and kept in time by
  the sound.
- A playlist, its logos and its schedules are anyone's: none may stop the
  program. Haiku's PNG reader ends a program that gives it a damaged picture,
  so a logo is checked first (`channels/png.ml`).
- A server that refuses a channel is taken at its word.
- A schedule is read on another domain, and fetched only for the countries
  whose channels are looked at.

## Releasing

A release is made by hand, *Release Telly* in its Actions, at the version
`package/build.sh` names: semantic, `0.2.0`, and new, the About's too.
`CHANGES.md` has an entry for it, which is its notes: a sentence saying what
the release is, then `### New`, `### Fixed` or `### Upgrading`. A change a
user meets adds its line there in the same commit, under `## Unreleased`
until the version is set.
