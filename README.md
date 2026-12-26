# Linux 6.12 for the Samsung Galaxy Lahaina family (SM7325)

[![License: GPL-2.0-only](https://img.shields.io/badge/License-GPL--2.0--only-blue.svg)](COPYING)

Linux `6.12` (`android16-6.12` GKI LTS) kernel source tree for the **Samsung Galaxy phones on Qualcomm Snapdragon 778G (SM7325 / `yupik`)**, the Lahaina-generation (`LA.UM.9.14`, `msm-5.4`) BSP family. The goal is to boot and run the phones' unmodified One UI vendor partitions, and custom ROMs built on them, on a modern LTS kernel.

The tree is based on Meddax's [taoyao-kernel-6.12](https://github.com/Meddax/taoyao-kernel-6.12), which brought the `yupik` SoC, the QTI techpacks and the `msm-5.4` vendor ABI shims to 6.12 for the Xiaomi 12 Lite. Samsung's board drivers and BSP are ported on top from Samsung's SM7325 kernel sources as LineageOS carries them ([android_kernel_samsung_sm7325](https://github.com/LineageOS/android_kernel_samsung_sm7325)) and from CodeLinaro.

## Devices

| Device | Codename | Model | Defconfig | Status |
|---|---|---|---|---|
| Galaxy A52s 5G | `a52sxq` | SM-A528B | `a52sxq_defconfig` | Boots to Android |
| Galaxy M52 5G | `m52xq` | SM-M526B | `m52xq_defconfig` | AOSP bring-up for EU open rev 05–32 |
| Galaxy A73 5G | `a73xq` | SM-A736B | - | Board target only, port in progress |
| Xiaomi 12 Lite | `taoyao` | 2203129G | `taoyao_defconfig` | Inherited from the base tree |

The Samsung build targets select the shared `MACH_SAMSUNG_SM7325` platform symbol. Each buildable board has its own base DTB (`yupik-<board>.dtb`) and board DTBO (`<board>-sm7325-overlay.dtbo`) in [`arch/arm64/boot/dts/vendor/qcom`](arch/arm64/boot/dts/vendor/qcom).

## Samsung Board Support

| Subsystem | Components | Notes |
|---|---|---|
| **Platform** | `sec_class`, `sec_mparam`, `qcom-reboot-reason` | `/sys/class/sec` device class, the `sec_mparam.*`, `ccic_info` and `androidboot.revision` bootloader parameters, Samsung restart reasons taken from the DT |
| **Display** | `msm_drm` + Samsung panel framework | Samsung `ss_dsi_panel` framework (mDNIe, COPR, self display, MAFPC, POC), S6E3FC3 AMS646YD01 panel, panel boot parameters from bootargs, optical fingerprint mask |
| **Touch & Input** | `sec_input`, `stm_ts`, `gpio-keys` | Samsung input layer (`sec_cmd`, TCLM, secure touch, notifier), STM FTS5 touch controller |
| **Fingerprint** | `et7xx` | Egis ET713 under-display optical sensor |
| **Power & Type-C** | `sm5714`, `sec-battery`, `pca9468`, `pdic`, `muic`, `usb_notify` | Silicon Mitus SM5714 interface PMIC (charger, fuel gauge, MUIC, USB PD, flash LED), NXP PCA9468 direct charger, Samsung battery stack, PDIC / Type-C manager and USB notify layer on the standard USB role switch |
| **Audio** | `tas256x`, `sec_audio_sysfs` | TI TAS256x smart amplifier with its Q6 AFE interface, Samsung primary front end on the Lahaina machine driver, WCD938x codec |
| **Camera** | `camera` + Samsung sensor extensions, `s2mpb03` | Samsung `cam_sensor_module` extensions (EEPROM/OTP calibration, `/sys/class/camera`, STM32G OIS MCU), S2MPB03 camera PMIC |
| **Sensors** | `sensors_core`, `adsp_factory` | Samsung sensors class and the ADSP sensor factory interface (LSM6DSO, AK09918, STK31610, flip cover detector) |
| **Connectivity** | `sec_nfc`, `drb`, `icnss2`, `qcacld-3.0` | Samsung S3NRN4V NFC, device to RIL bridge (`/dev/drb`), Samsung `/sys/wifi` and host driver additions for WCN6750 |
| **Haptics** | `sec_vibrator`, `dc_vibrator` | Samsung `timed_output` class with the coin DC motor |

## Building from Source

Toolchain revisions (`CLANG_VERSION`, `RUSTC_VERSION`) are pinned in [`build.config.constants`](build.config.constants). Host prerequisites: AOSP `clang`/`lld`, `rustc` (with `rust-src` library sources), `bindgen` (`0.69.5`), `pahole` (`>= 1.26`), `dtc`, `fdtoverlay`, `kmod`, and `python3`.

```bash
export ARCH=arm64 LLVM=1 LLVM_IAS=1

make O=out rustavailable
make O=out a52sxq_defconfig

make O=out -j"$(nproc)" headers
make O=out -j"$(nproc)" Image modules dtbs
```

Primary build outputs for the Galaxy A52s 5G:
- Kernel image (`boot`): `out/arch/arm64/boot/Image`
- Base SoC DTB (`vendor_boot`): `out/arch/arm64/boot/dts/vendor/qcom/yupik-a52sxq.dtb`
- Board DTBO (`dtbo`): `out/arch/arm64/boot/dts/vendor/qcom/a52sxq-sm7325-overlay.dtbo`
- First-stage `vendor_boot` module resolver: [`scripts/gen_vendor_boot_modules.py`](scripts/gen_vendor_boot_modules.py)
- Userspace UAPI headers (`make headers_install`): exports core and Qualcomm `techpack` UAPI headers (`LA.UM.9.14` / `lahaina` ABI) directly for inline AOSP/LineageOS builds without a separate `msm-5.4` header tree

The Samsung bootloader takes the base DTB only with its symbols (`-@`) and matches the board DTBO by `qcom,board-id = <0x22 N>`, where `N` may not be higher than the phone's hardware revision.

Flashable zips for every device, the Xiaomi 12 Lite included, are built with [perf_neon-builder](https://github.com/isaiahscape/perf_neon-builder).

### Galaxy M52 5G on AOSP

Use `make O=out m52xq_defconfig` in the build above. The equivalent
LineageOS device-tree setting is `TARGET_KERNEL_CONFIG := m52xq_defconfig`.
The kernel and module load lists must come from the same build. Generate
the first-stage lists with `scripts/gen_vendor_boot_modules.py --config
out/.config` using the installed modules and their `depmod` metadata.

| Build output | Android image |
|---|---|
| `out/arch/arm64/boot/Image` | `boot.img` kernel |
| `out/arch/arm64/boot/dts/vendor/qcom/yupik-m52xq.dtb` | `vendor_boot.img` base DTB |
| `out/arch/arm64/boot/dts/vendor/qcom/m52xq-sm7325-overlay.dtbo` | Entry in `dtbo.img` |

The overlay follows [LineageOS's EU open rev 05 board data](https://github.com/LineageOS/android_kernel_samsung_sm7325/blob/9f7591664c86d438f729cf3cad888a11745a8fcf/arch/arm64/boot/dts/samsung/m52/m52xq/m52xq_eur_open_w00_r05.dts)
with board ID `<0x22 5>` and revision range 5–32. The ROM must supply the
matching M52 vendor firmware, including the SDC and BOE S3908 firmware
and the `tfa98xx.cnt` speaker profile. Boot and peripheral operation
still need validation on hardware. Earlier board revisions and the
grip sensor and factory calibration drivers are outside this bring-up.


## Credits

- [Meddax](https://github.com/Meddax) for [taoyao-kernel-6.12](https://github.com/Meddax/taoyao-kernel-6.12), the 6.12 `yupik` base of this tree
- [LineageOS](https://github.com/LineageOS/android_kernel_samsung_sm7325) and Samsung Open Source for the SM7325 kernel sources
- [CodeLinaro](https://git.codelinaro.org/clo/la) for the Qualcomm kernel, techpack and devicetree sources

## License

Released under the GNU General Public License v2.0 only (`GPL-2.0-only`). See [`COPYING`](COPYING) and [`MAINTAINERS`](MAINTAINERS).

---

## Android Common Kernel README

### How do I submit patches to Android Common Kernels

1. BEST: Make all of your changes to upstream Linux. If appropriate, backport to the stable releases.
   These patches will be merged automatically in the corresponding common kernels. If the patch is already
   in upstream Linux, post a backport of the patch that conforms to the patch requirements below.
   - Do not send patches upstream that contain only symbol exports. To be considered for upstream Linux,
additions of `EXPORT_SYMBOL_GPL()` require an in-tree modular driver that uses the symbol -- so include
the new driver or changes to an existing driver in the same patchset as the export.
   - When sending patches upstream, the commit message must contain a clear case for why the patch
is needed and beneficial to the community. Enabling out-of-tree drivers or functionality is not
a persuasive case.

2. LESS GOOD: Develop your patches out-of-tree (from an upstream Linux point-of-view). Unless these are
   fixing an Android-specific bug, these are very unlikely to be accepted unless they have been
   coordinated with kernel-team@android.com. If you want to proceed, post a patch that conforms to the
   patch requirements below.

### Common Kernel patch requirements

- All patches must conform to the Linux kernel coding standards and pass `scripts/checkpatch.pl`
- Patches shall not break gki_defconfig or allmodconfig builds for arm, arm64, x86, x86_64 architectures
(see  https://source.android.com/setup/build/building-kernels)
- If the patch is not merged from an upstream branch, the subject must be tagged with the type of patch:
`UPSTREAM:`, `BACKPORT:`, `FROMGIT:`, `FROMLIST:`, or `ANDROID:`.
- All patches must have a `Change-Id:` tag (see https://gerrit-review.googlesource.com/Documentation/user-changeid.html)
- If an Android bug has been assigned, there must be a `Bug:` tag.
- All patches must have a `Signed-off-by:` tag by the author and the submitter

Additional requirements are listed below based on patch type

#### Requirements for backports from mainline Linux: `UPSTREAM:`, `BACKPORT:`

- If the patch is a cherry-pick from Linux mainline with no changes at all
    - tag the patch subject with `UPSTREAM:`.
    - add upstream commit information with a `(cherry picked from commit ...)` line
    - Example:
        - if the upstream commit message is
```
        important patch from upstream

        This is the detailed description of the important patch

        Signed-off-by: Fred Jones <fred.jones@foo.org>
```
>- then Joe Smith would upload the patch for the common kernel as
```
        UPSTREAM: important patch from upstream

        This is the detailed description of the important patch

        Signed-off-by: Fred Jones <fred.jones@foo.org>

        Bug: 135791357
        Change-Id: I4caaaa566ea080fa148c5e768bb1a0b6f7201c01
        (cherry picked from commit c31e73121f4c1ec41143423ac6ce3ce6dafdcec1)
        Signed-off-by: Joe Smith <joe.smith@foo.org>
```

- If the patch requires any changes from the upstream version, tag the patch with `BACKPORT:`
instead of `UPSTREAM:`.
    - use the same tags as `UPSTREAM:`
    - add comments about the changes under the `(cherry picked from commit ...)` line
    - Example:
```
        BACKPORT: important patch from upstream

        This is the detailed description of the important patch

        Signed-off-by: Fred Jones <fred.jones@foo.org>

        Bug: 135791357
        Change-Id: I4caaaa566ea080fa148c5e768bb1a0b6f7201c01
        (cherry picked from commit c31e73121f4c1ec41143423ac6ce3ce6dafdcec1)
        [joe: Resolved minor conflict in drivers/foo/bar.c ]
        Signed-off-by: Joe Smith <joe.smith@foo.org>
```

#### Requirements for other backports: `FROMGIT:`, `FROMLIST:`,

- If the patch has been merged into an upstream maintainer tree, but has not yet
been merged into Linux mainline
    - tag the patch subject with `FROMGIT:`
    - add info on where the patch came from as `(cherry picked from commit <sha1> <repo> <branch>)`. This
must be a stable maintainer branch (not rebased, so don't use `linux-next` for example).
    - if changes were required, use `BACKPORT: FROMGIT:`
    - Example:
        - if the commit message in the maintainer tree is
```
        important patch from upstream

        This is the detailed description of the important patch

        Signed-off-by: Fred Jones <fred.jones@foo.org>
```
>- then Joe Smith would upload the patch for the common kernel as
```
        FROMGIT: important patch from upstream

        This is the detailed description of the important patch

        Signed-off-by: Fred Jones <fred.jones@foo.org>

        Bug: 135791357
        (cherry picked from commit 878a2fd9de10b03d11d2f622250285c7e63deace
         https://git.kernel.org/pub/scm/linux/kernel/git/foo/bar.git test-branch)
        Change-Id: I4caaaa566ea080fa148c5e768bb1a0b6f7201c01
        Signed-off-by: Joe Smith <joe.smith@foo.org>
```


- If the patch has been submitted to LKML, but not accepted into any maintainer tree
    - tag the patch subject with `FROMLIST:`
    - add a `Link:` tag with a link to the submittal on lore.kernel.org
    - add a `Bug:` tag with the Android bug (required for patches not accepted into
a maintainer tree)
    - if changes were required, use `BACKPORT: FROMLIST:`
    - Example:
```
        FROMLIST: important patch from upstream

        This is the detailed description of the important patch

        Signed-off-by: Fred Jones <fred.jones@foo.org>

        Bug: 135791357
        Link: https://lore.kernel.org/lkml/20190619171517.GA17557@someone.com/
        Change-Id: I4caaaa566ea080fa148c5e768bb1a0b6f7201c01
        Signed-off-by: Joe Smith <joe.smith@foo.org>
```

- If a patch has been submitted to the community, but rejected, do NOT use the
  `FROMLIST:` tag to try to hide this fact.  Use the `ANDROID:` tag as
  described below as this must be considered as an Android-specific submission,
  not an upstream submission as the community will not accept these changes
  as-is.

#### Requirements for Android-specific patches: `ANDROID:`

- If the patch is fixing a bug to Android-specific code
    - tag the patch subject with `ANDROID:`
    - add a `Fixes:` tag that cites the patch with the bug
    - Example:
```
        ANDROID: fix android-specific bug in foobar.c

        This is the detailed description of the important fix

        Fixes: 1234abcd2468 ("foobar: add cool feature")
        Change-Id: I4caaaa566ea080fa148c5e768bb1a0b6f7201c01
        Signed-off-by: Joe Smith <joe.smith@foo.org>
```

- If the patch is a new feature
    - tag the patch subject with `ANDROID:`
    - add a `Bug:` tag with the Android bug (required for android-specific features)

