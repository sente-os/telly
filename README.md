# Telly

**An IPTV player for [Haiku](https://www.haiku-os.org).**

Telly plays live television over the internet, from all over the world. Browse
channels by country, see what is on in the programme guide where a channel's
schedule is known, and add M3U playlists of your own.

[![ci](https://img.shields.io/github/actions/workflow/status/sente-os/telly/ci.yml?branch=main&label=ci)](https://github.com/sente-os/telly/actions/workflows/ci.yml)
[![release](https://img.shields.io/github/v/release/sente-os/telly?label=release)](https://github.com/sente-os/telly/releases)
[![licence](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)
![For Haiku](https://img.shields.io/badge/for-Haiku-f2cb5c)

<p align="center"><img src="https://raw.githubusercontent.com/sente-os/packages/main/registry/telly/screenshot-1.png" width="820" alt="Telly playing a channel, beside the channels of its country"></p>

## Features

- **Channels by country**: live, over the internet, with their logos.
- **The Guide**: what is on each channel, hour by hour, where its schedule is known.
- **Playlists**: channels come from M3U playlists, and you can add your own, by address or as a file.

<p align="center"><img src="https://raw.githubusercontent.com/sente-os/packages/main/registry/telly/screenshot-2.png" width="820" alt="Telly's Guide: what is on each of Germany's channels, hour by hour"></p>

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
