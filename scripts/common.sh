# Sourced by the other scripts: the pinned versions, the container engine and the image names.
# shellcheck shell=bash disable=SC2034

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=versions.env
source "$here/versions.env"

# Podman first, then Docker. ENGINE=docker scripts/... picks one.
engine=${ENGINE:-$(command -v podman || command -v docker || true)}
if [ -z "$engine" ]; then
  echo "error: install Podman or Docker, or name one with ENGINE" >&2
  exit 1
fi

image=${IMAGE:-rattle-toolchain}
short=${RATTLE_COMMIT:0:12}

build_args=(
  --build-arg "BASE_IMAGE=$BASE_IMAGE"
  --build-arg "RATTLE_REPOSITORY=$RATTLE_REPOSITORY"
  --build-arg "RATTLE_COMMIT=$RATTLE_COMMIT"
  --build-arg "BAZELISK_VERSION=$BAZELISK_VERSION"
  --build-arg "BAZELISK_SHA256=$BAZELISK_SHA256"
)

error() {
  echo "error: $*" >&2
  exit 1
}
