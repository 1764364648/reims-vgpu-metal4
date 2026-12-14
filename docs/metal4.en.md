Languages: [中文](metal4.md) · **English** · [日本語](metal4.ja.md) · [한국어](metal4.ko.md) · [Deutsch](metal4.de.md) · [Español](metal4.es.md) · [Français](metal4.fr.md)

# Metal 4 on this device

The guest now reports `Metal Support: Metal 4`, and Geekbench 6's Metal compute test runs. The upstream device answers "unsupported" for `MTLGPUFamilyMetal4` (5002) and for the whole `MTL4` API set, so Metal's own support line only ever reads Metal 3. Turning it on took three edits, each with a comment in the source saying how to revert it.

## 1. The host's family table

`lane()` in `crates/reims-vgpu/src/graphics/device_info.rs`:

```rust
// METAL4-HOST-EXPERIMENT (revert: restore Some(false)): the host answers YES for Metal 4,
// so the guest's bundle reports "Metal Support: Metal 4" without any guest-side patch.
identity.families[at(MTL_GPU_FAMILY_METAL4)] = Some(true);
```

`MTL_GPU_FAMILY_METAL4` is 5002; the constant is defined three lines above `lane()`. This is the device-info blob the guest reads when it creates the device: the guest asks the host which families this device claims, and what is changed here is the host's answer.

## 2. The guest's `supportsFamily:`

`-supportsFamily:` in `guest/bundle/src/RgfxMetalDevice.mm`:

```objc
// METAL4-EXPERIMENT (revert: delete this block): report MTLGPUFamilyMetal4 (5002) as
// supported so the guest's "Metal Support" line reads Metal 4. ...
if (static_cast<int64_t>(gpuFamily) == 5002) {
    return YES;
}
```

Every other family passes through the host's answer.

## 3. The Metal 4 objects themselves

`guest/bundle/src/RgfxMetalDevice+Unsupported.mm` implements the `MTL4` classes on top of the wire protocol this device already had, so that clients which "ask for Metal 4 first and then actually use it" get working objects instead of nil:

| Metal 4 class | What it is built on |
| --- | --- |
| `RgfxMTL4Allocator` | a command allocator, sitting on the memory of a classic command buffer |
| `RgfxMTL4CommandBuffer` | records into a classic `MTLCommandBuffer` (`-rgfxClassicBuffer`), which then submits (`-rgfxSubmit`) |
| `RgfxMTL4Queue` | the queue that drives those buffers |
| `RgfxMTL4ArgumentTable` | stores Metal 4 bindings "by name" — a GPU address, a resource ID — and the encoders resolve the name back to the object actually bound on the wire |
| `RgfxMTL4ComputeEncoder` | drives the classic compute encoder (the op stream of `RgfxEncoder`) |
| `RgfxMTL4RenderEncoder` | builds a pass from the attachments of the Metal 4 pass descriptor and hands it to the classic render encoder |

The parts the bundle still refuses go through `metal4Refusal()` — `MTLDeviceErrorDomain`, code 1 (`MTLDeviceErrorNotSupported`), message "Device does not support Metal 4.":

- the ray-tracing build encoder (`accelerationStructureCommandEncoder`; the creation entry points and the `MTLAccelerationStructure` object class are implemented)
- function pointers
- argument buffers in the layout-object form (`kArgumentLayouts`)

**When reading comments, note this.** The comment block in `RgfxMetalDevice.mm` still says the Metal 4 members "are still stubs in the bundle (nil or an NSError, logged once)"; but the file right next to it already implements a real adaptation layer on top of the classic encoders. **Trust the code; that comment was written earlier.** If Metal 4 misbehaves, what to inspect is those adaptation layers, not some stub that returns nil.

Which classes are real implementations, which entry points return nil directly, which accept but do nothing, and why each of them cannot be done (no command on the wire, no backend on the host, or semantics only Apple's private objects have) — see [metal4-unimplemented.md](metal4-unimplemented.md).

## How to confirm it took effect

Inside the guest:

```sh
system_profiler SPDisplaysDataType | grep -i "metal"
```

`Metal Support: Metal 4` means the switch is live. Once the guest's Metal comes up, Geekbench 6's GPU page lists `Metal` among the GPU APIs. The scores this machine produced under Metal 4 are in [benchmarks-windows/results.md](benchmarks-windows/results.md).

## How to revert

Undo the two edits above — change `Some(true)` back to `Some(false)`, delete the block that tests `5002` — and the device returns to the upstream answer: Metal 3, and the Metal 4 classes go back to their original refusals. For clients that never asked for Metal 4, the adaptation layer in `RgfxMetalDevice+Unsupported.mm` is simply idle.

## What this is not

This is not patching Apple's driver and not a licence bypass: the device is virtual, the host owns the capability queries, and the guest's Metal framework believes it. The changes live in the device's own code, and the guest's `MTL4` classes are this project's own ObjC++.
