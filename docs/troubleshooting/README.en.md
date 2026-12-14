# How to ask when something breaks: grab the logs first (three fastest steps)

**Don't describe the symptom first — hand over the logs.** With logs I can point at the exact layer (host Vulkan backend / wire protocol / guest driver / the app itself); without them it is guesswork. The three steps below are ordered by speed; give as many as you can.

## Step 1: host-side log (Windows, one command)

The launch script already redirects QEMU's stdout/stderr into `D:\ReimsGo\qemu-launch.log`, so the log is always there. For more detailed driver output, set an environment variable before launching:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # 'trace' is the most verbose, and the largest
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Attach `host-tail.log`; if the gap between reproducing and failing is short, send the whole `qemu-launch.log` instead.

## Step 2: guest-side log (macOS, pick one of two)

The least effort, one single file to send (admin password required):

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Text only, no bundle:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` is one file — attach it directly; `rgfx-client.log` is plain text, easy to paste into the message.

## Step 3: the command you actually ran

For any render, probe or app repro command, append `2>&1 | tee run.log` so the command and its output stay in one file. Like the ray-tracing proof in this repo, one command then tells both "what was run" and "what came out":

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

## Send these four and there is usually nothing left to ask

1. Configuration: output of `system_profiler SPDisplaysDataType` inside the guest (GPU name, Metal version, VRAM), plus host CPU / RAM / Windows version;
2. `host-tail.log` or the whole `qemu-launch.log`;
3. `rgfx.logarchive` or `rgfx-client.log`;
4. Reproduction steps: every command from boot to the failure, reduced to the smallest scene you can (smaller scene, faster diagnosis).

With these four, most problems are located in one pass; without logs it becomes trial and error, which is the slowest path for everyone.
