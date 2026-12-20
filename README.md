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
| `scripts/image` | Builds the toolchain image |
| `scripts/rattle` | Runs commands in the image, and makes projects |
| `scripts/bump` | Moves to upstream's newest commit |
| `scripts/publish` | Pushes the image to a registry |
| `template/` | A starter project |

## What has been tested

These files were written and tested in a sandbox with 2 cores and 8 GB, which could not reach Docker Hub,
`sh.rustup.rs` or `releases.bazel.build`. There:

- the `base` and `source` stages built, on an Ubuntu 24.04 base made locally, and fetched Rattle at the
  pinned commit;
- the `toolchain` stage built, with a placeholder compiler and without its Bazel download, and Bazelisk
  passed its checksum;
- the scripts pass ShellCheck, and their whole flow ran against stub images.

A real bootstrap, the image with a real compiler, and the template project have not been run yet. Reports
of how a first run goes are welcome as issues.

## License

MIT, in [LICENSE](LICENSE). Rattle is Apache-2.0, Copyright 2026 Anthropic PBC, and the image contains its
source.

Written with Claude, a model made by Anthropic, which also makes Rattle.
