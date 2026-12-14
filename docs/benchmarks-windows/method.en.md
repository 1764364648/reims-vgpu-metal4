Languages: [中文](method.md) · **English** · [日本語](method.ja.md) · [한국어](method.ko.md) · [Deutsch](method.de.md) · [Español](method.es.md) · [Français](method.fr.md)

# How to install, launch and test

This document is written for someone who has this repository and wants to install a machine of their own and run it once. The installation part gives only the shortest path; details are in `docs/build.md`. The testing part uses Geekbench as the example and gives reproducible commands.

## 0. This thing is made of three parts

1. **Host library** `libreims_vgpu.dll` / `libreims_vgpu.a` plus the header `reims_vgpu.h`: the graphics device and the Vulkan backend live here.
2. **QEMU**: zero source changes, it just links that library and recognises the `reims-graphics-pci` device.
3. **Guest driver bundle** `reims-graphics.bundle`: installed into a system path of the macOS guest, replacing Apple's graphics driver.

The three parts must agree: library and QEMU are built against the same `reims_vgpu.h`, the bundle speaks the same wire protocol, and if any one of them changes version the other two must follow (that is the `struct_size` version guard described in section 3 of `docs/build.md`).

## 1. Installation: three steps

### 1.1 Build the host library and QEMU (on the host)

```powershell
# Host library: artifacts land in target\dist-vulkan\
pwsh -File scripts\build-lib.ps1 -SrcDir <your reims-vgpu source directory>
```

```bash
# QEMU: link the library just built, build the exe only
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Both scripts set their own `PATH`, check the ABI surfaces and verify artifact sizes. The hand-written commands and the traps we hit (`--disable-werror` is mandatory) are in sections 1 and 2 of `docs/build.md`.

### 1.2 Install the guest driver (inside the guest)

```bash
cd <repo>/guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
sudo cmp -s build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics && echo SAME
```

`cmp -s` must print `SAME`. On this path `codesign` reports `Operation not permitted`; an unsigned build still loads, so ignore it.

### 1.3 Confirm it is installed

After rebooting the guest, a desktop appears in the host window and `System Information` no longer shows an Apple GPU model — that means all three parts are connected. If nothing appears, look at the host log first (`qemu-launch.log`, path given by the redirection in the launch script), then pull one logging run with `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'`.

## 2. Launching the virtual machine

The launch parameters are frozen in `scripts/launch-qemu.cmd`; the key ones:

```
-machine q35,sata=off,memory-backend=ram,max-ram-below-4g=1G
-accel whpx,nested-virt=off
-cpu "Skylake-Client-noTSX-IBRS,kvm=on,vendor=GenuineIntel,+invtsc,sha-ni=on,vaes=on,+ssse3,+sse4.2,+popcnt,+avx,+aes,+xsave,check"
-smp 6,sockets=1,cores=6,threads=1
-m 8192M
-device reims-graphics-pci,displays=4,connected=1,resolution=2560x1440
-netdev user,id=net0,ipv6=off -device virtio-net-pci,netdev=net0,mac=52:54:00:23:fc:59
```

**About the CPU (important):**

- The model name in `-cpu` must be an Intel one (here `Skylake-Client-noTSX-IBRS` plus a string of feature bits) for macOS to accept this machine. **But that is only the model shown to the system, not your physical CPU** — do not put your own model name there.
- **Do not add `model-id=…`.** With it, the guest's "About This Mac" and the benchmark result page display that string verbatim, which reads like "this virtual machine's CPU is XX" and misleads readers; the original launch script had it and it has since been removed. If you write anything, write your own machine's real name, don't copy someone else's.
- `-smp 6` is "how many vCPUs the guest gets"; change it according to your physical core count. It affects the score, so re-measure after changing it, never mix conditions in one table.

The remaining parameters (OVMF, OpenCore, disks, SMBIOS) are the minimal set that gets macOS up; substitute your own paths. The current parameters have **no shared directory** (no virtiofs / 9p), so guest and host can only exchange files over the network.

## 3. Installing Geekbench in the guest

```bash
mkdir -p ~/gb6
curl -L -o ~/gb6/gb.zip https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip
# expected Content-Length = 310,927,815
unzip -q ~/gb6/gb.zip -d ~/gb6
```

The official site `geekbench.com/download/mac/` returns 403 in some network environments, so the CDN direct link above is more reliable. Geekbench 7 installs the same way, just change the version number in the link.

## 4. Getting past the two first-launch dialogs

```bash
defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true
defaults read com.primatelabs.Geekbench6      # you should see AgreedToEULA = 1
```

If a welcome/licence window still shows up, click **Later** to use the free version; it does not affect scoring.

## 5. How to use it: run one benchmark

Through the UI:

1. Go to the GPU page, switch `GPU API` from `OpenCL` to `Metal`.
2. Click `Run GPU Benchmark`.

The command-line equivalent:

```bash
~/gb6/Geekbench\ 6.app/Contents/MacOS/Geekbench\ 6 --compute Metal
```

One run takes about 60 seconds and ends with a log like:

```
Finished benchmark run
Run completed with document
Results upload finished with view URL: https://browser.geekbench.com/v6/compute/<id>
```

## 6. How to read the result and get it out

- **Only trust numbers from the same build and the same launch parameters on the same machine.** Changing the vCPU count, the macOS version or the driver version means the conditions changed and the numbers cannot share one table.
- **An uploaded result page is not hardware evidence**: the model and CPU name on that page are whatever the guest reported at submission time and have nothing to do with the host's real hardware; for public citation the score plus the conditions are enough.
- The guest has no shared directory, so get images or logs out over the network (run ssh or scp inside the guest), or just screenshot the host window.
- One run must record at least four things: the score, the `-smp` value, the driver/QEMU version, and the macOS version.
