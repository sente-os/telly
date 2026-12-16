# Telly

Live television for [Haiku](https://www.haiku-os.org) and [air/OS](https://airos.works).
Channels from all over the world: see what is on, and watch it.

[![ci](https://img.shields.io/github/actions/workflow/status/sente-os/telly/ci.yml?branch=main&label=ci)](https://github.com/sente-os/telly/actions/workflows/ci.yml)
[![release](https://img.shields.io/github/v/release/sente-os/telly?label=release)](https://github.com/sente-os/telly/releases)
[![licence](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)
![Haiku and air/OS](https://img.shields.io/badge/for-Haiku%20%C2%B7%20air%2FOS-f2cb5c)

<p align="center"><img src="https://raw.githubusercontent.com/sente-os/packages/main/registry/telly/screenshot-1.png" width="820" alt="Telly playing a channel, beside the channels of its country"></p>

## Features

- **Channels by country**: live, over the internet, with their logos.
- **The Guide**: what is on each channel, hour by hour, where its schedule is known.
- **Playlists**: channels come from M3U playlists on the internet.

<p align="center"><img src="https://raw.githubusercontent.com/sente-os/packages/main/registry/telly/screenshot-2.png" width="820" alt="Telly's Guide: what is on each of Germany's channels, hour by hour"></p>

## Install

On Haiku, 64-bit Intel or AMD:

```sh
pkgman add-repo https://pkg.getsente.io/haiku/x86_64
pkgman install telly
```

On air/OS, 64-bit ARM:

```sh
pkgman add-repo https://pkg.getsente.io/airos/arm64
pkgman install telly
```

## Contributing

See [AGENTS.md](AGENTS.md).

## Licence

MIT, copyright Sente. See [LICENSE](LICENSE).
