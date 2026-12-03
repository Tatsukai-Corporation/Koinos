# QEMU virt / sifive_u — Tatsukai Corporation Koinos RISC-V Development Target

## Machine Types
| Machine | Description | Use Case |
|---------|-------------|----------|
| `virt` | Generic RISC-V virt machine | Primary CI/testing target |
| `sifive_u` | SiFive U74-like machine | SiFive-compatible testing |
| `microchip-icicle` | Microchip Icicle Kit | PolarFire testing |
| `shakti-c` | SHAKTI C-class | Academic/testing |
| `tt_atlantis` | T-Head Atlantis | T-Head testing |

## Quick Start

### Download Latest Image
```bash
# From GitHub Releases
wget https://github.com/agile611/Tatsukai Corporation Koinos RISC-V/releases/download/26.11.20/koinos-trixie-riscv64-26.11.20.img.xz
xz -d koinos-trixie-riscv64-26.11.20.img.xz
```

### Run virt Machine
```bash
qemu-system-riscv64 \
    -machine virt \
    -cpu rv64 \
    -m 2G \
    -smp 2 \
    -kernel build/kernel/Image \
    -drive file=koinos-trixie-riscv64-26.11.20.img,format=raw,if=none,id=rootdisk \
    -device virtio-blk-device,drive=rootdisk \
    -append "console=ttyS0,115200 earlycon root=/dev/vda2 rw rootwait" \
    -display none -monitor none -serial stdio \
    -no-reboot \
```

### Run sifive_u Machine
```bash
qemu-system-riscv64 \
    -machine sifive_u \
    -cpu rv64 \
    -m 2G \
    -smp 2 \
    -drive file=koinos-trixie-riscv64-26.11.20.img,format=raw,if=virtio \
    -nographic \
    -no-reboot \
    -device virtio-rng-pci
```

## Console Login

On the first boot, the serial console prompts you to set a root password.
After setting it, log in at the console as `root` with the password you chose.
There is no default password, and the image does not include SSH access by default.

## Development Workflow
1. Make changes to Tatsukai Corporation Koinos RISC-V source
2. Run `./images/build-image.sh` (or CI pipeline)
3. Test in QEMU: `./tests/qemu-smoke.sh build/output/koinos-*.img.xz build/kernel/Image build/kernel/dtb`
4. Iterate

## CI Integration
The GitHub Actions workflow runs QEMU smoke tests on every push:
- `virt` machine test
- `sifive_u` machine test
- Both must pass for merge

## Debugging Tips
- Use `-s -S` for GDB debugging: `qemu-system-riscv64 ... -s -S`
- Connect GDB: `gdb-multiarch -ex "target remote localhost:1234" build/kernel/vmlinux`
- Use `-d in_asm,cpu` for instruction tracing
- Monitor serial output for boot messages

## Resources
- [QEMU RISC-V Documentation](https://www.qemu.org/docs/master/system/target/riscv.html)
- [Tatsukai Corporation Koinos RISC-V CI Workflow](https://github.com/agile611/Tatsukai Corporation Koinos RISC-V/blob/main/.github/workflows/build.yml)
