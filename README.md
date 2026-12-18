# x6837_kernel_manifest-6.12

Manifest & script build reproduksibel untuk **Linux 6.12 GKI + MT6789 modules** pada
**Infinix HOT 40 Pro (`X6837`) — LineageOS 24.0 (Android 17)**.

## Alasan Dipisahkan dari Build ROM (`lineage-24.0`)
- `vlxlxlv/android-kernel-common-6.12` mem-pin `CLANG_VERSION=r536225` dan `RUSTC_VERSION=1.82.0.p2`,
  sedangkan LineageOS 24.0 (`build_soong`) memakai `clang-r584948` dan `rustc 1.93.1`.
- `vendor/lineage/build/tasks/kernel.mk` menjalankan `dtbs`/`dtbo` di dalam `$(KERNEL_SRC)` dan tidak
  melakukan multi-stage `Module.symvers` chaining (`devices_modules` -> `wmt_drv` -> `wlan`/`bt`/`fm`/`gps`/`gpu`).

## Cara Pakai di Build Server Linux x86_64
```bash
mkdir -p ~/x6837-k612 && cd ~/x6837-k612
repo init -u https://github.com/drtechn27/x6837_kernel_manifest-6.12.git -b lineage-24.0 -m default.xml --git-lfs
repo sync -c --no-clone-bundle --no-tags -j$(nproc)
git clone -b lineage-24.0 https://github.com/drtechn27/x6837_kernel_manifest-6.12.git .build-scripts
./.build-scripts/build_kernel.sh
```
*(Ganti `lineage-24.0` menjadi `staging` untuk track eksperimen.)*

Hasil build (`Image.gz`, `dtb/mt6789-x6837_h897.dtb`, `dtbo.img`, `kernel-headers/`, `ramdisk/*.ko`, `vendor_dlkm/*.ko`)
akan otomatis di-stage ke `device_infinix_X6837-kernel-6.12/`.
Lihat dokumentasi lengkap di [docs/KERNEL_6_12_BUILD.md](docs/KERNEL_6_12_BUILD.md).
