#!/usr/bin/env bash
set -euo pipefail

JOB_URL="${KOINOS_JENKINS_JOB_URL:-https://jenkins.tatsukai.com/job/Koinos-Release}"
BUILD_REF="lastSuccessfulBuild"
WORK_DIR="${KOINOS_QEMU_DIR:-$HOME/koinos-test}"
MEMORY="${KOINOS_QEMU_MEMORY:-2G}"
CPUS="${KOINOS_QEMU_CPUS:-2}"

usage() {
    cat <<'USAGE'
Usage: scripts/run-qemu.sh [--build BUILD_NUMBER] [--dir DIRECTORY]
                            [--memory SIZE] [--cpus COUNT]

Downloads the successful Jenkins build's disk image and kernel, decompresses
the image, and boots it interactively in QEMU. Defaults to the latest
successful build and ~/koinos-test.

Options:
  --build BUILD_NUMBER  Jenkins build number (default: latest successful)
  --dir DIRECTORY       Download and extraction directory
  --memory SIZE         Guest RAM (default: 2G)
  --cpus COUNT          Guest CPUs (default: 2)
  -h, --help            Show this help
USAGE
}

while (($#)); do
    case "$1" in
        --build)
            [[ $# -ge 2 ]] || { echo "Missing value for --build" >&2; exit 2; }
            BUILD_REF="$2"
            shift 2
            ;;
        --dir)
            [[ $# -ge 2 ]] || { echo "Missing value for --dir" >&2; exit 2; }
            WORK_DIR="$2"
            shift 2
            ;;
        --memory)
            [[ $# -ge 2 ]] || { echo "Missing value for --memory" >&2; exit 2; }
            MEMORY="$2"
            shift 2
            ;;
        --cpus)
            [[ $# -ge 2 ]] || { echo "Missing value for --cpus" >&2; exit 2; }
            CPUS="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [[ "$BUILD_REF" != "lastSuccessfulBuild" && ! "$BUILD_REF" =~ ^[0-9]+$ ]]; then
    echo "Build must be a Jenkins build number or lastSuccessfulBuild" >&2
    exit 2
fi

for tool in curl python3 xz qemu-system-riscv64; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Required command not found: $tool" >&2
        echo "Install QEMU and xz (for example: brew install qemu xz, or apt install qemu-system-riscv xz-utils)." >&2
        exit 1
    fi
done

BUILD_JSON_URL="${JOB_URL}/${BUILD_REF}/api/json?tree=number,result,artifacts%5BrelativePath%5D"
BUILD_JSON="$(curl -fsSL "$BUILD_JSON_URL")"
ARTIFACTS="$(python3 -c '
import json
import re
import sys

build = json.load(sys.stdin)
if build.get("result") != "SUCCESS":
    raise SystemExit("Jenkins build {} is not successful".format(build.get("number", "?")))

paths = [item["relativePath"] for item in build.get("artifacts", [])]
images = [
    path for path in paths
    if re.fullmatch(r"build/output/koinos-trixie-riscv64-.+\.img\.xz", path)
]
kernel = "build/kernel/Image"
if len(images) != 1 or kernel not in paths:
    raise SystemExit("Build is missing its compressed disk image or kernel artifact")

print("\t".join((str(build["number"]), images[0], kernel)))
' <<<"$BUILD_JSON")"
IFS=$'\t' read -r BUILD_NUMBER IMAGE_PATH KERNEL_PATH <<<"$ARTIFACTS"

mkdir -p "$WORK_DIR"
WORK_DIR="$(cd "$WORK_DIR" && pwd)"
IMAGE_XZ="$WORK_DIR/koinos.img.xz"
IMAGE="$WORK_DIR/koinos.img"
KERNEL="$WORK_DIR/Image"

echo "Downloading successful Jenkins build #$BUILD_NUMBER into $WORK_DIR"
curl -fL --retry 3 "${JOB_URL}/${BUILD_REF}/artifact/${IMAGE_PATH}" -o "$IMAGE_XZ"
curl -fL --retry 3 "${JOB_URL}/${BUILD_REF}/artifact/${KERNEL_PATH}" -o "$KERNEL"

# Replace any previous extraction so the selected build is always used.
xz --decompress --keep --force "$IMAGE_XZ"

echo "Starting QEMU. Log in as root; the initial password is koinos."
echo "The VM has no network interface attached."
exec qemu-system-riscv64 \
    -machine virt \
    -cpu rv64 \
    -m "$MEMORY" \
    -smp "$CPUS" \
    -drive "file=$IMAGE,format=raw,if=none,id=rootdisk" \
    -device virtio-blk-device,drive=rootdisk \
    -kernel "$KERNEL" \
    -append "console=ttyS0,115200 earlycon root=/dev/vda2 rw rootwait" \
    -device virtio-rng-device \
    -display none \
    -monitor none \
    -serial stdio \
    -no-reboot
