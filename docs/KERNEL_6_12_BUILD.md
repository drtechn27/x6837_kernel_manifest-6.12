# Panduan Build Kernel 6.12 (X6837 / MT6789)

## 1. Repository dalam Workspace
- `common` -> `drtechn27/android_kernel_common-6.12` (`android16-6.12` + `x6837_gki_612.fragment`)
- `kernel_device_modules-6.12` -> `drtechn27/android_kernel_devices_modules-6.12`
- `vendor_mediatek_kernel_modules-6.12` -> `drtechn27/android_vendor_mediatek_kernel_modules-6.12`
- `device_infinix_X6837-kernel-6.12` -> `drtechn27/device_infinix_X6837-kernel-6.12`
- Toolchain AOSP `main-kernel-2025` (`clang-r536225`, `rustc 1.82.0.p2`, `build-tools`, `kernel-build-tools`, `mkbootimg`, `dtc`, `libufdt`).

## 2. Hal yang Perlu Diverifikasi Saat Kompilasi Pertama di x86_64
1. **DTBO overlay (`mt6789-x6837_h897-overlay.dts`)**: file upstream adalah hasil dekompilasi (tanpa `/plugin/;`, phandle `0x00` di `fragment@9`, `__fixups__`/`__local_fixups__` mentah). `build_kernel.sh` akan menulis log ke `out-k612/dtbo_dtc.log` jika `dtc` menolak kompilasi mentah.
2. **Error/symbol API 6.12.119 pada modul baru di `Kbuild`**: `aw87xxx_main`, `ocp81375`, `nfc_i2c` (`pn560`), `mtk_conn_pwr`, `archcounter_timesync`, `camera_mem`, `camera_eeprom`, `cam_qos`, `camera_isp`, `main2af`/`main3af`/`subaf`/`sub2af`, `mtk-vow`, `mtk-scp-vow`, `widevine_driver`, dan `gps_pwr`.
3. **Modul WIP yang belum di-wire**: `camera_dip_isp6s` (unguarded `<ion.h>`), `camera_fdvt_isp51` (`proc_ops` + `cmdq_sec_*`), `camera_rsc_isp60` (`proc_ops` + `m4u`), `fpsgo_v3`, `device-apc-*`, `isee`, `mtk_disp_sec`, `cmdq-sec-drv`.
4. **Runtime Mali `r54p1-12eac0`** vs userspace blob di `vendor_infinix_X6837`.
