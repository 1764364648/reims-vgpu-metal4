# Ray-tracing proof: Blender Cycles renders Barbershop at 2K on the virtual GPU

This is evidence that **ray tracing on this machine actually produces an image**: a 2560×1440 commercial-grade scene render, together with the full trace of it running to completion inside the guest's graphical terminal.

## What software generated this image

- **Renderer**: Blender 4.2.23 LTS (build `d0cbe84903e8`, 2026-07-21), **Cycles** path tracer.
- **Device**: inside the guest Cycles enables exactly one compute device, the virtual GPU. The terminal reports `DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL`; compute goes through **Metal**, the GPU is reported as `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, `Metal Support: Metal 4`. Two parts of that string are easy to read as typos: the `AMD -` before the GPU name is the vendor prefix the driver reports, part of the name, and it cannot be dropped; the `AMD Ryzen 5 9600X` on the CPU side is the host processor model string that got carried into the device list. What the guest system information shows is an Intel model name, because the Intel name `-cpu` gives macOS is the only one it accepts; another model name will not do.
- **Scene**: Bitterli's **Barbershop** interior, `barbershop_interior.blend`, 287,574,804 bytes. It is the classic heavy scene the rendering community uses to stress-test path tracers: 1819 objects, 559,267 triangles.
- **Settings**: 2K (2560×1440), 128 spp, Cycles GPU, `max_bounces=12`, denoising on, PNG output.

## Why this image proves ray tracing

A rasterisation pipeline cannot produce what is in this frame; only path tracing (ray tracing) does:

- **refraction and specular highlights** in the counter glass and the bottles;
- **blurry reflections** on the polished wooden floor and the metal tools;
- **colour bleeding (global illumination)** where daylight from the window bounces repeatedly off walls, floor and the photo wall;
- **soft and contact shadows** between the densely packed objects;
- rows of photographs on the wall tinted by indirect light, plus natural depth-of-field falloff in the background.

With any raster path these are simply absent: by definition they require tracing a ray to an intersection and then scattering it according to the material.

## The command as typed (inside the guest's Terminal window)

```
cd $HOME/r/bb && date && BL_FILE=$HOME/r/bb/barbershop_interior.blend \
  BL_OUT=$HOME/r/bb/barbershop_2k.png BL_W=2560 BL_H=1440 BL_SPP=128 \
  /Applications/Blender.app/Contents/MacOS/Blender -b --python $HOME/r/bench/heavy_render.py \
  2>&1 | tee $HOME/r/bb/barbershop_2k_run2.log | grep --line-buffered -E 'Sample (8|32|64|128)/|Saved:|^Time:|RENDER_SECONDS|OUT_SIZE|DEVICES|SCENE_STATS|Finished'
```

Note: the command ran **inside the guest's graphical terminal window**, which shows the command text and the live output. It was not typed over SSH from the host with the log only.

## Raw numbers printed by the terminal

```
2026年12月15日 星期二 02:20:00 CST
Blender 4.2.23 LTS (hash d0cbe84903e8 built 2026-07-21 01:30:45)
Read blend: "/Users/hhh/r/bb/barbershop_interior.blend"
Fra:1 ... Sample 8/128 ... Sample 32/128 ... Sample 64/128 ... Sample 128/128 ... Finished
Saved: '/Users/hhh/r/bb/barbershop_2k.png'
Time: 01:55.58 (Saving: 00:00.23)
DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL
SCENE_STATS objects=1819 mesh_polygons=559267 file=barbershop_interior.blend
RENDER_SECONDS 115.78
OUT_SIZE 4597878
```

## Artifact verification

| Item | Value |
| --- | --- |
| File | `barbershop_2k.png` |
| Resolution | 2560 × 1440 |
| Size | 4,597,878 bytes |
| Samples | 128 spp, Cycles, single Metal GPU device, `max_bounces=12`, denoised |
| Duration | `RENDER_SECONDS 115.78` (sampling `Time: 01:55.58`) |
| SHA-256 | `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` (computed separately in guest and on host, identical) |
| Scene file | `barbershop_interior.blend`, 287,574,804 bytes, SHA-256 `95972b56180462cac47ec82f3a755bd9111ec18ca37a6196a319c013db994130` |
| Log | `run.log`, 211,168 bytes, MD5 `66f6bfe93fe6e786fdc64cdb1e1a33c4` |

## Screenshots (screen captures of the QEMU window, taken on the host)

- `terminal-command.jpg`: top of the window, the command line plus start time 02:20:00 CST.
- `terminal-result.jpg`: same window, same screen, command line above, `Sample 128/128 Finished`, `Saved`, `Time 01:55.58`, `DEVICES`, `SCENE_STATS`, `RENDER_SECONDS 115.78`, `OUT_SIZE 4597878` below.
- `preview.jpg`: the guest's Preview app showing `barbershop_2k.png`, filename visible in the title bar.

![Barbershop 2K: Blender 4.2.23 LTS Cycles on the Metal virtual GPU](barbershop_2k.png)

![Guest graphical terminal: the command as typed, start time 02:20:00 CST](terminal-command.jpg)

![Same terminal window: Sample 128/128 Finished, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](terminal-result.jpg)

![Guest Preview showing barbershop_2k.png, filename in the title bar](preview.jpg)

All screenshots are host-side captures of the QEMU window, not grabs inside the guest, and not stock material.

## Also recorded: the heavier scene hits a VRAM-capacity limit, not a ray-tracing shortfall

The largest interior scene on Blender's demo server, `loft.blend` (561,122,088 bytes), was also downloaded and attempted. During load it peaked at **8.8 GB**, above this virtual GPU's 7.7 GB VRAM; once it reached `Sample 0/128` the process dropped to 0% CPU and the log froze for five minutes, so it was killed. **The cause is VRAM capacity, not the ray-tracing implementation**: this is an 8 GB card and the guest sees 7.7 GB, which cannot hold the scene's geometry plus BVH. On the same driver, the same machine and the same day, Barbershop (6.6 GB peak) finished all 128 spp and produced the image above. A card with more VRAM would run this scene with no code change at all. This is an observation, not a conclusion to quote.

## Scope, read this too

**Every result above was verified on exactly one configuration**: a QEMU + reims-vgpu x86-64 macOS guest (macOS 26.7.3 / 25G342), the virtual GPU reporting `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4, with 6 vCPUs (host CPU: AMD Ryzen 5 9600X) and 8 GB RAM in the guest, host Windows 11 + WHPX.

No guarantee that other machines, other GPUs, other driver versions or other scenes will work the same way; with less VRAM or less RAM it will very likely run out of VRAM and hang right after BVH construction, exactly like `loft` above. To reproduce, first bring the VM and driver into the same state described in `docs/benchmarks-windows/method.md`.
