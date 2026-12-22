# Changes

## 0.2.4 (2026-12-22)

Its package links to its source.

### Changed

- The package names its repository on GitHub as its homepage first, which
  HaikuDepot links to, and getsente.io second.

## 0.2.3 (2026-12-21)

A playlist opened while Telly runs brings it to the front.

### Fixed

- Telly comes to the front when a playlist is opened in it while it runs: it
  stayed behind the program it was opened from.
- About shows the version that is installed: it showed the one before.

## 0.2.2 (2026-12-21)

Text sits where it should, and a system with no folder for settings is told of.

### Fixed

- Text stands in the middle of its buttons and fields, whatever its font.
- Telly says so and stops when the system names no folder for its settings, and
  no longer goes on without one.

## 0.2.1 (2026-12-19)

A recording stops at its end, and a broadcast goes on after a cut.

### Fixed

- A recording that has ended stops there: it was played again, five times,
  and then said to be cut off. A broadcast goes on after each cut in it, such
  as an advert's, from where it was.
- Where a channel's sound is sent apart from its picture and one of them
  stops, Telly says so.
- A playlist with no channels says so, and not that they are being fetched.
- The Guide has the programs of every playlist that names the same schedule,
  not of the first alone.

## 0.2.0 (2026-12-16)

Quitting while a channel plays is safe, and the set has a new icon.

### New

- A new icon, a set with its picture on, drawn to Haiku's guidelines.
- Telly needs no libcurl or OpenSSL of its own.

### Fixed

- Quitting while a channel plays no longer crashes.
- The main window has no resize corner, as Kino's has none: it is resized by
  its borders.
- The Guide says a program's channel and time beside its title, clear of the
  window's corner.

## 0.1.0 (2026-12-13)

First public release.

### New

- Live channels from playlists on the internet, with their logos.
- The Guide: what is on each channel, from its schedule.
