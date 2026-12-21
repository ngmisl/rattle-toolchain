# rattle-toolchain

A Podman or Docker image of [Rattle](https://github.com/anthropics/rattle), Anthropic's research-preview
language for verified programs, with the compiler bootstrapped from source.

Rattle publishes no compiler binaries. Building one takes four to six hours and 32 GiB of memory, and
upstream asks for x86-64 Linux with AVX2. This repository does that build once, in a container, and leaves
you an image that you can reuse on any machine with 16 GiB, in CI, or share through a registry.

This is unofficial and not affiliated with Anthropic. Upstream describes Rattle as a research preview that
is not maintained, not security audited, and not for deployment. Nothing here changes that.

## What you need

- x86-64 Linux with AVX2. Not macOS, and not ARM.
- Podman (rootless works) or Docker. The scripts take Podman when both are installed, or the one that
  `ENGINE` names.
- To bootstrap: 32 GiB of memory, and about 60 GB of disk. The disk figure is our estimate, since upstream
  gives none for the bootstrap.
- To use the image: 16 GiB of memory and about 15 GB of disk.

`scripts/preflight` checks all of this and warns about what falls short.

## Quick start

```sh
git clone https://github.com/ngmisl/rattle-toolchain && cd rattle-toolchain
scripts/preflight
tmux new -s rattle scripts/bootstrap   # four to six hours, and it can be silent for an hour
scripts/image
scripts/rattle selftest                # proves Rattle's own cat example, then runs it
```

To call `rattle` from anywhere, link it onto your `PATH`:

```sh
ln -s "$PWD/scripts/rattle" ~/.local/bin/rattle
```

To skip the bootstrap, use the compiler from this repository's releases instead. It needs 16 GiB, not 32:

```sh
scripts/fetch                          # downloads it into dist/ and checks it against its provenance
scripts/image
scripts/rattle selftest
```

## A project of your own

```sh
rattle new hello && cd hello
rattle bazel run //:hello
```

`template/` follows upstream's `tests/outside` example: a Bazel module that depends on Rattle at
`/opt/rattle/rattle` inside the image. The first build checks Rattle's logic and standard library, which
upstream times at about 5 minutes on 12 cores. It takes longer on fewer cores, and it is kept in the volume
`rattle-cache` for later builds.

`rattle` with no command opens a shell in the image, in the current folder. Any other command runs as it
is, so `rattle bazel test //...` works. To copy a built program out:

```sh
rattle bash -c 'bazel build //:hello && cp -L $(bazel cquery --output=files //:hello) .'
```

If Bazel can't resolve a Rust toolchain in your own project, compare your `.bazelrc` with
`/opt/rattle/rattle/.bazelrc` in the image, which sets `--@rules_rust//rust/toolchain/channel=nightly`.

## Updating to a newer Rattle

```sh
scripts/bump        # puts upstream's newest commit into versions.env
scripts/bootstrap   # a full bootstrap again
scripts/image
git commit -am "Rattle $(grep ^RATTLE_COMMIT= versions.env | cut -c15-26)"
git push && scripts/release
```

`scripts/bootstrap --from dist/rattle-<old commit>` rebuilds with the compiler you already have, in about
45 minutes. Upstream warns that the result then rests on that compiler, and that no stage has a theorem.
Use it for local work. `scripts/publish` refuses to push such a build.

## Sharing the image

```sh
podman login ghcr.io
scripts/publish ghcr.io/ngmisl/rattle-toolchain
```

This pushes `:<commit>` and `:latest`. Put `dist/provenance-<commit>.txt` in the release notes. Others can
then skip the bootstrap:

```sh
podman pull ghcr.io/ngmisl/rattle-toolchain:latest
RATTLE_IMAGE=ghcr.io/ngmisl/rattle-toolchain:latest scripts/rattle selftest
```

## Releasing the compiler

```sh
git push
scripts/release     # with GITHUB_TOKEN set, or gh logged in
```

This makes the GitHub release `rattle-<commit>` at the current commit, with `dist/rattle-<commit>` and
`dist/provenance-<commit>.txt` attached. It needs `curl` and `jq`, and like `scripts/publish` it refuses a
compiler rebuilt with `--from`. Others can then skip the bootstrap without a registry: check out the tag,
run `scripts/fetch` and `scripts/image`.

## What to trust

- An image is only as trustworthy as the machine that built it. Even upstream's own `rattle` executable is
  not verified, because it links AnTT and musl. Upstream offers a way to
  [recheck the backend's proofs](https://github.com/anthropics/rattle/blob/main/rattle/bootstrap/recheck/README.md)
  with AnTT alone.
- Each bootstrap writes `dist/provenance-<commit>.txt`, with the Rattle commit, the compiler's SHA-256 and
  how it was built. Anyone with 32 GiB can rebuild the same commit and compare. The build always runs at the
  same paths in the same image, which should help it match. Upstream itself checks only that its last two
  stages agree byte for byte, on one machine.
- Pinned: the Rattle commit, Bazelisk's version and SHA-256, and the base image's tag. Rattle's
  `MODULE.bazel` pins the checksums of what Bazel downloads.
- Not pinned: Ubuntu's packages, and the rustup installer from `sh.rustup.rs`. Rustup checks the checksums
  of the toolchain it then downloads.

## Troubleshooting

- **Under 32 GiB.** A machine sold as 32 GB reports about 31 GiB. Add swap before bootstrapping:
  `sudo fallocate -l 16G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile`.
  On Btrfs, which Fedora uses by default, make it with `sudo btrfs filesystem mkswapfile --size 16g /swapfile`
  instead, then `sudo swapon /swapfile`.
- **No output for an hour.** Upstream says a healthy run can be silent that long.
- **Network errors while building.** `Could not resolve host`, or a download that stalls, means the network
  dropped. A rerun starts from the layers already built. Behind a VPN that drops out, run the scripts
  outside it, as in `mullvad-exclude scripts/bootstrap`.
- **A failed bootstrap.** Upstream's `bootstrap.sh` deletes its stages when it starts, so a new run starts
  over. The log is in `out/<commit>/bootstrap.log`.
- **Files owned by root.** With Docker, what the container writes in your project belongs to root. Rootless
  Podman writes it as you.
- **SELinux.** The scripts mount folders with `:Z` and `:z`, so Fedora's labels allow them.

## Layout

| Path | What it is |
|---|---|
| `Containerfile` | The `bootstrapper` and `toolchain` stages, on a shared `source` stage |
| `versions.env` | The pinned versions |
| `scripts/preflight` | Checks the machine |
| `scripts/bootstrap` | Builds the compiler into `dist/`, keeping the build in `out/` |
| `scripts/fetch` | Downloads a released compiler into `dist/`, in place of a bootstrap |
| `scripts/image` | Builds the toolchain image |
| `scripts/rattle` | Runs commands in the image, and makes projects |
| `scripts/bump` | Moves to upstream's newest commit |
| `scripts/publish` | Pushes the image to a registry |
| `scripts/release` | Makes a GitHub release with the compiler and its provenance |
| `template/` | A starter project |

## What has been tested

A full run, in December 2026, on Linux Mint 21.3 (Ubuntu 22.04) with 12 cores, 62.7 GiB and rootless
Podman 3.4.4:

- `scripts/bootstrap` took 3 hours 9 minutes, most of it in stages 1 and 2. Stages 4 and 5 were equal byte
  for byte, and the stages took 7.4 GB in `out/`. The compiler is in the release
  [`rattle-3237c1496bb7`](https://github.com/ngmisl/rattle-toolchain/releases/tag/rattle-3237c1496bb7).
- `scripts/image` built a 1.55 GB image.
- `scripts/rattle selftest` checked the standard library's theorem and ran the cat example, in 4 minutes.
- `rattle new hello` and `rattle bazel run //:hello` printed `hello from Rattle`, in 4 minutes, and the
  copy-out command above gave a static executable that runs outside the image.

Before that, these files were written in a sandbox with 2 cores and 8 GB, where the scripts passed
ShellCheck and their flow ran against stub images. Docker, Fedora and SELinux have not been tried yet.
Reports are welcome as issues.

## License

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](https://github.com/the-shop/mitnc/blob/main/LICENSE)

This repository's own material (scripts, Containerfile, template and docs) is licensed under the
[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) (`LicenseRef-MITNC-1.0`): MIT-style terms for
everyone except Anthropic, PBC and its affiliates, personnel acting on its behalf, and its
crawlers, training/evaluation pipelines, products and internal research models. All
text-and-data-mining rights are reserved, including under EU DSM Directive Art. 4(3).

Note: this is source-available, not OSI Open Source or FSF Free Software. The Open Source
Definition (section 5) forbids discrimination against persons or groups, so a license excluding
a named company cannot be OSI-approved. GitHub displays it as Other.

Rattle itself is separate: Apache-2.0, Copyright 2026 Anthropic PBC, and the image contains its
source. This license covers only this repository's own material, not Rattle or other linked
projects, which keep their own licenses.

Written with Claude, a model made by Anthropic, which also makes Rattle.
