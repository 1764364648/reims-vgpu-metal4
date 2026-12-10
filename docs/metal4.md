# Metal 4 on this device

The guest reports `Metal Support: Metal 4` and runs Geekbench 6's Metal compute
suite. Upstream's device answers no to `MTLGPUFamilyMetal4` (5002) and its
`MTL4` API, so Metal's own support line reads Metal 3. Turning it on took three
places, each marked in the source with a comment that says how to undo it.

## 1. The host's family table

`crates/reims-vgpu/src/graphics/device_info.rs`, in `lane()`:

```rust
// METAL4-HOST-EXPERIMENT (revert: restore Some(false)): the host answers YES for Metal 4,
// so the guest's bundle reports "Metal Support: Metal 4" without any guest-side patch.
identity.families[at(MTL_GPU_FAMILY_METAL4)] = Some(true);
```

`MTL_GPU_FAMILY_METAL4` is 5002, the constant three lines above `lane()`. This is
the device-info blob the guest reads at device creation; the guest asks the host
which families the device claims, and this is the host's answer.

## 2. The guest's `supportsFamily:`

`guest/bundle/src/RgfxMetalDevice.mm`, in `-supportsFamily:`:

```objc
// METAL4-EXPERIMENT (revert: delete this block): report MTLGPUFamilyMetal4 (5002) as
// supported so the guest's "Metal Support" line reads Metal 4. ...
if (static_cast<int64_t>(gpuFamily) == 5002) {
    return YES;
}
```

Every other family keeps the host's answer.

## 3. The Metal 4 objects themselves

`guest/bundle/src/RgfxMetalDevice+Unsupported.mm` implements the `MTL4` classes
on top of the wire the device already carries, so that a client which asks for
Metal 4 and then uses it gets working objects rather than nil:

| Metal 4 class | what backs it |
| --- | --- |
| `RgfxMTL4Allocator` | the command allocator, over the classic command buffer's memory |
| `RgfxMTL4CommandBuffer` | records into a classic `MTLCommandBuffer` (`-rgfxClassicBuffer`), which it submits (`-rgfxSubmit`) |
| `RgfxMTL4Queue` | the queue that drives those buffers |
| `RgfxMTL4ArgumentTable` | keeps Metal 4's bindings as names — a GPU address, a resource ID — and the encoder resolves each name back to the object the wire binds |
| `RgfxMTL4ComputeEncoder` | drives the classic compute encoder (`RgfxEncoder`'s op stream) |
| `RgfxMTL4RenderEncoder` | drives the classic render encoder over a pass built from the Metal 4 pass descriptor's attachments |

What the bundle still refuses, with `metal4Refusal()` — `MTLDeviceErrorDomain`, code 1
(`MTLDeviceErrorNotSupported`), "Device does not support Metal 4.":

- ray tracing
- function pointers
- argument buffers of a layout object (`kArgumentLayouts`)

**Careful reading the comments.** `RgfxMetalDevice.mm`'s block still says the Metal 4
members "stay the bundle's stubs (nil or an NSError, logged once)"; the file next to
it implements real adapters over the classic encoders. The code is the current state
and the comment is the earlier one. If Metal 4 misbehaves, the adapters above are
where to look, not a nil return.

## Checking it took

In the guest:

```sh
system_profiler SPDisplaysDataType | grep -i "metal"
```

`Metal Support: Metal 4` is the switch working. Geekbench 6's GPU page lists
`Metal` among its GPU APIs when the guest's Metal is up at all. The scores this
host produced with Metal 4 are in
[benchmarks-windows/results.md](benchmarks-windows/results.md).

## Reverting

Undo the two edits above — `Some(true)` back to `Some(false)`, and the `5002`
block deleted — and the device answers as upstream did: Metal 3, with the Metal 4
classes refusing what they refused before. The adapters in
`RgfxMetalDevice+Unsupported.mm` are inert for a client that never asks for Metal 4.

## What this is not

It is not a patch to Apple's drivers or a way around a licence: the device is
virtual, the host answers the capability query, and the guest's Metal framework
believes it. The work is in the device's own code, and the guest's `MTL4`
classes are this project's ObjC++.
