# Telly

**An IPTV player for [Haiku](https://www.haiku-os.org).**

Telly brings some 2,000 free channels from more than 80 countries to your
desktop. Pick a country and watch, with nothing to sign up for. The Guide shows
what is on tonight, where a channel's schedule is known.

[![ci](https://img.shields.io/github/actions/workflow/status/sente-os/telly/ci.yml?branch=main&label=ci)](https://github.com/sente-os/telly/actions/workflows/ci.yml)
[![release](https://img.shields.io/github/v/release/sente-os/telly?label=release)](https://github.com/sente-os/telly/releases)
[![licence](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)
![For Haiku](https://img.shields.io/badge/for-Haiku-f2cb5c)

<p align="center"><img src="https://raw.githubusercontent.com/sente-os/packages/main/registry/telly/screenshot-1.png" width="820" alt="Telly playing a channel, beside the UK's channels"></p>

## Features

- **The evening at a glance**: the Guide lays the channels out hour by hour, and you can look ahead to the days to come.
- **Your own channels too**: add an M3U playlist, from an address or a file, and it joins the rest.

The channels are broadcast by others, not by Sente. Some can be watched only in
their own country, and any of them may come and go.

<p align="center"><img src="https://raw.githubusercontent.com/sente-os/packages/main/registry/telly/screenshot-2.png" width="820" alt="Telly's Guide: what is on each of the UK's channels, hour by hour"></p>

## Install

On Haiku, 64-bit Intel or AMD:

```sh
pkgman add-repo https://pkg.getsente.io/haiku/x86_64
pkgman install telly
```

On [air/OS](https://airos.works), 64-bit ARM:

```sh
pkgman add-repo https://pkg.getsente.io/airos/arm64
pkgman install telly
```

## Contributing

See [AGENTS.md](AGENTS.md).

## Licence

MIT, copyright Sente. See [LICENSE](LICENSE).
