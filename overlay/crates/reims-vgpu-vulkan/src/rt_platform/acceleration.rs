//! No Metal counterpart: the acceleration structures the guest's `MTLAccelerationStructure` will stand
//! for, made over the device's Vulkan ray tracing extension.
//!
//! `VK_KHR_acceleration_structure` is asked for where the device lists it ([`super::device::shared_options`]),
//! and this module makes one over a buffer of the device's own: `vkCreateAccelerationStructureKHR`
//! over storage the runtime does not hand out, so the handle carries its own allocation and is
//! destroyed by [`AccelerationStructure::destroy`] before the device is torn down.
//!
//! RAYTRACING-HOST-EXPERIMENT (revert: delete this file, its `mod` line and the extension requests).

#![allow(dead_code)] // Until the guest's wire names it (`RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`).

use ash::vk;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use super::rt;

/// The ids the platform hands the acceleration structures it makes, one per structure: a handle's
/// identity, as every platform object of the lane has one.
static NEXT_ACCELERATION_ID: AtomicU64 = AtomicU64::new(1_000_000);

/// No Metal counterpart: the platform's handle of an acceleration structure, counted as every
/// platform object is ([`crate::core::platform::Handle`]).
pub struct Acceleration {
    id: u64,
    inner: Arc<Mutex<Option<AccelerationStructure>>>,
}

impl Acceleration {
    /// A handle of `structure`, the only one until a `clone_ref`.
    pub(crate) fn new(structure: AccelerationStructure) -> Acceleration {
        Acceleration {
            id: NEXT_ACCELERATION_ID.fetch_add(1, Ordering::Relaxed),
            inner: Arc::new(Mutex::new(Some(structure))),
        }
    }

    /// Runs `f` with the structure, where it has not been destroyed.
    pub(crate) fn with<R>(&self, f: impl FnOnce(&AccelerationStructure) -> R) -> Option<R> {
        let held = self.inner.lock().ok()?;
        (held.as_ref()).map(f)
    }
}

impl crate::core::platform::Handle for Acceleration {
    fn clone_ref(&self) -> Self {
        Acceleration {
            id: self.id,
            inner: Arc::clone(&self.inner),
        }
    }

    fn id(&self) -> crate::core::platform::ObjId {
        crate::core::platform::ObjId(self.id)
    }
}

// RAYTRACING-HOST-EXPERIMENT: `ComputeCmd` derives `Debug`, which asks every handle's.
impl std::fmt::Debug for Acceleration {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Acceleration").field("id", &self.id).finish()
    }
}

/// The memory properties' bit a buffer the device's shaders read by GPU address must be bound
/// with: `VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT`.
const ADDRESS_BIT: vk::MemoryAllocateFlags = vk::MemoryAllocateFlags::DEVICE_ADDRESS;

/// No Metal counterpart: an acceleration structure, its storage, and the GPU address of that storage.
pub(crate) struct AccelerationStructure {
    device: vk::Device,
    handle: vk::AccelerationStructureKHR,
    buffer: vk::Buffer,
    memory: vk::DeviceMemory,
    size: u64,
    address: u64,
    ty: vk::AccelerationStructureTypeKHR,
    /// RAYTRACING-HOST-EXPERIMENT: a top level structure over this bottom level one, one instance
    /// of it at the identity transform. Vulkan only traverses a top level structure
    /// (VUID-RuntimeSpirv-OpRayQueryInitializeKHR-06352), while Metal's primitive
    /// structure is traversed directly, so a binding of the bottom level one is answered by this.
    wrapper: Mutex<Option<Box<AccelerationStructure>>>,
}

impl AccelerationStructure {
    /// The bytes the structure's storage takes, as the descriptor asked for them.
    pub(crate) fn size(&self) -> u64 {
        self.size
    }

    /// The GPU address of the structure's storage, which a shader's own reads name.
    pub(crate) fn gpu_address(&self) -> u64 {
        self.address
    }

    /// The handle, for a build or a copy that names it.
    pub(crate) fn raw(&self) -> vk::AccelerationStructureKHR {
        self.handle
    }

    /// Destroys the structure, its storage, and the memory the storage is bound to. The caller
    /// makes it before the device is torn down, once nothing a command buffer does names it.
    pub(crate) fn destroy(self, device: &rt::Device) {
        // RAYTRACING-HOST-EXPERIMENT: the wrapper over a bottom level structure is a structure of
        // its own, with storage of its own, and goes before the one it wraps.
        if let Ok(held) = self.wrapper.into_inner() {
            if let Some(wrapper) = held {
                wrapper.destroy(device);
            }
        }
        let raw = device.raw();
        let acceleration =
            ash::khr::acceleration_structure::Device::new(raw.instance, raw.device);
        // SAFETY: the handle is this device's, made by `make`, and no command buffer names it.
        unsafe {
            acceleration.destroy_acceleration_structure(self.handle, None);
            raw.device.destroy_buffer(self.buffer, None);
            raw.device.free_memory(self.memory, None);
        }
    }
}

/// Makes an acceleration structure of `size` bytes of `ty` over `device`, where the device enabled
/// `VK_KHR_acceleration_structure`; nil where it did not, or where a Vulkan call refused.
pub(crate) fn make(
    device: &rt::Device,
    size: u64,
    ty: vk::AccelerationStructureTypeKHR,
) -> Option<AccelerationStructure> {
    if size == 0 {
        return None;
    }
    let raw = device.raw();
    let vk_device = raw.device;
    let buffer_info = vk::BufferCreateInfo::default()
        .size(size)
        .usage(
            vk::BufferUsageFlags::ACCELERATION_STRUCTURE_STORAGE_KHR
                | vk::BufferUsageFlags::SHADER_DEVICE_ADDRESS,
        )
        .sharing_mode(vk::SharingMode::EXCLUSIVE);
    // SAFETY: the device is the runtime's and alive for the call.
    let buffer = unsafe { vk_device.create_buffer(&buffer_info, None) }.ok()?;
    // SAFETY: as above; the buffer is this call's.
    let requirements = unsafe { vk_device.get_buffer_memory_requirements(buffer) };
    // SAFETY: the instance and physical device are the runtime's and alive.
    let memory_properties =
        unsafe { raw.instance.get_physical_device_memory_properties(raw.physical_device) };
    // RAYTRACING-HOST-EXPERIMENT: a storage the CPU can map tells a build that wrote from one
    // the driver dropped, without a serialization in between. Where the device has no such
    // memory type this falls back to the device's own.
    let index = (0..memory_properties.memory_type_count)
        .find(|&k| {
            let ty = memory_properties.memory_types[k as usize];
            (ty.property_flags
                & (vk::MemoryPropertyFlags::DEVICE_LOCAL | vk::MemoryPropertyFlags::HOST_VISIBLE))
                == (vk::MemoryPropertyFlags::DEVICE_LOCAL | vk::MemoryPropertyFlags::HOST_VISIBLE)
                && requirements.memory_type_bits & (1 << k) != 0
        })
        .or_else(|| {
            (0..memory_properties.memory_type_count).find(|&k| {
                let ty = memory_properties.memory_types[k as usize];
                (ty.property_flags & vk::MemoryPropertyFlags::DEVICE_LOCAL)
                    != vk::MemoryPropertyFlags::empty()
                    && requirements.memory_type_bits & (1 << k) != 0
            })
        })
        .or_else(|| {
            (0..memory_properties.memory_type_count)
                .find(|&k| requirements.memory_type_bits & (1 << k) != 0)
        })?;
    let host_visible = (memory_properties.memory_types[index as usize].property_flags
        & vk::MemoryPropertyFlags::HOST_VISIBLE)
        != vk::MemoryPropertyFlags::empty();
    let mut flags = vk::MemoryAllocateFlagsInfo::default().flags(ADDRESS_BIT);
    let allocate_info = vk::MemoryAllocateInfo::default()
        .allocation_size(requirements.size)
        .memory_type_index(index)
        .push_next(&mut flags);
    // SAFETY: as above.
    let memory = unsafe { vk_device.allocate_memory(&allocate_info, None) }.ok()?;
    // SAFETY: as above; the memory was made for this buffer's requirements.
    if unsafe { vk_device.bind_buffer_memory(buffer, memory, 0) }.is_err() {
        // SAFETY: the memory is this call's and bound to nothing.
        unsafe { vk_device.free_memory(memory, None) };
        // SAFETY: the buffer is this call's.
        unsafe { vk_device.destroy_buffer(buffer, None) };
        return None;
    }
    let address_info = vk::BufferDeviceAddressInfo::default().buffer(buffer);
    // SAFETY: as above.
    let address = unsafe { vk_device.get_buffer_device_address(&address_info) };
    let acceleration = ash::khr::acceleration_structure::Device::new(raw.instance, vk_device);
    let create_info = vk::AccelerationStructureCreateInfoKHR::default()
        .buffer(buffer)
        .offset(0)
        .size(size)
        .ty(ty);
    // SAFETY: as above; the buffer holds storage of the size the info names.
    let handle = match unsafe { acceleration.create_acceleration_structure(&create_info, None) } {
        Ok(handle) => handle,
        Err(_) => {
            // SAFETY: the buffer and memory are this call's.
            unsafe {
                vk_device.destroy_buffer(buffer, None);
                vk_device.free_memory(memory, None);
            }
            return None;
        }
    };
    // The address a top level structure's instance names is the structure's own
    // (`vkGetAccelerationStructureDeviceAddressKHR`), not its storage buffer's: a shader's
    // traversal reads the structure's header through it, and the storage address would make
    // every instance name bytes that are not one.
    let device_address_info = vk::AccelerationStructureDeviceAddressInfoKHR::default()
        .acceleration_structure(handle);
    // SAFETY: the handle is this call's and alive; the device is the runtime's.
    let device_address =
        unsafe { acceleration.get_acceleration_structure_device_address(&device_address_info) };
    Some(AccelerationStructure {
        device: vk_device.handle(),
        handle,
        buffer,
        memory,
        size,
        address: device_address,
        ty,
        wrapper: Mutex::new(None),
    })
}

/// The Vulkan handle of the device `structure` was made over, for a caller that checks the structure
/// belongs to the device it destroys it on.
pub(crate) fn device_of(structure: &AccelerationStructure) -> vk::Device {
    structure.device
}

/// No Metal counterpart: the bytes a bottom-level structure of `triangle_count` triangles over
/// `vertices` takes, as `vkGetAccelerationStructureBuildSizesInfoKHR` answers them.
pub(crate) fn sizes_for_triangles(
    device: &rt::Device,
    vertices: vk::DeviceAddress,
    stride: u64,
    max_vertex: u32,
    triangle_count: u32,
    indices: Option<(u64, u32)>,
) -> Option<u64> {
    let raw = device.raw();
    let acceleration = ash::khr::acceleration_structure::Device::new(raw.instance, raw.device);
    let geometry = triangles(
        vertices,
        stride,
        max_vertex,
        indices.map(|(address, ty)| (address, index_type(ty))),
    );
    let mut info = vk::AccelerationStructureBuildGeometryInfoKHR::default()
        .ty(vk::AccelerationStructureTypeKHR::BOTTOM_LEVEL)
        .flags(vk::BuildAccelerationStructureFlagsKHR::PREFER_FAST_TRACE)
        .mode(vk::BuildAccelerationStructureModeKHR::BUILD);
    info.geometry_count = 1;
    info.p_geometries = &geometry as *const _;
    let mut sizes = vk::AccelerationStructureBuildSizesInfoKHR::default();
    // SAFETY: the device is the runtime's and alive for the call; `info` names one geometry.
    unsafe {
        acceleration.get_acceleration_structure_build_sizes(
            vk::AccelerationStructureBuildTypeKHR::DEVICE,
            &info,
            &[triangle_count],
            &mut sizes,
        );
    }
    Some(sizes.acceleration_structure_size)
}

/// `MTLIndexType` as Vulkan's: 0 `UInt16`, 1 `UInt32`; any other as `UInt16`.
fn index_type(ty: u32) -> vk::IndexType {
    if ty == 1 {
        vk::IndexType::UINT32
    } else {
        vk::IndexType::UINT16
    }
}

/// A buffer of `size` bytes the build's scratch lives in, with its device address: the Vulkan build
/// writes there, so it must be device-addressable storage. `None` where the device refuses one.
fn scratch_buffer(
    device: &rt::Device,
    size: u64,
) -> Option<(vk::Buffer, vk::DeviceMemory, vk::DeviceAddress)> {
    let raw = device.raw();
    let vk_device = raw.device;
    // RAYTRACING-HOST-EXPERIMENT: the build reads these bytes through their device address,
    // which Vulkan only allows for a buffer created with this usage.
    let buffer_info = vk::BufferCreateInfo::default()
        .size(size + 256)
        .usage(
            vk::BufferUsageFlags::STORAGE_BUFFER
                | vk::BufferUsageFlags::SHADER_DEVICE_ADDRESS
                | vk::BufferUsageFlags::ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_KHR
                // A build input staged from the host is copied into this buffer, and a copy is
                // only legal into a buffer created for it.
                | vk::BufferUsageFlags::TRANSFER_DST,
        )
        .sharing_mode(vk::SharingMode::EXCLUSIVE);
    // SAFETY: the device is the runtime's and alive for the call.
    let buffer = unsafe { vk_device.create_buffer(&buffer_info, None) }.ok()?;
    // SAFETY: as above; the buffer is this call's.
    let requirements = unsafe { vk_device.get_buffer_memory_requirements(buffer) };
    // SAFETY: the instance and physical device are the runtime's and alive.
    let memory_properties =
        unsafe { raw.instance.get_physical_device_memory_properties(raw.physical_device) };
    let index = (0..memory_properties.memory_type_count)
        .find(|&k| {
            let ty = memory_properties.memory_types[k as usize];
            (ty.property_flags & vk::MemoryPropertyFlags::DEVICE_LOCAL)
                != vk::MemoryPropertyFlags::empty()
                && requirements.memory_type_bits & (1 << k) != 0
        })
        .or_else(|| {
            (0..memory_properties.memory_type_count)
                .find(|&k| requirements.memory_type_bits & (1 << k) != 0)
        });
    let Some(index) = index else {
        // SAFETY: the buffer is this call's and bound to nothing.
        unsafe { vk_device.destroy_buffer(buffer, None) };
        return None;
    };
    let mut flags = vk::MemoryAllocateFlagsInfo::default().flags(ADDRESS_BIT);
    let allocate_info = vk::MemoryAllocateInfo::default()
        .allocation_size(requirements.size)
        .memory_type_index(index)
        .push_next(&mut flags);
    // SAFETY: as above.
    let memory = match unsafe { vk_device.allocate_memory(&allocate_info, None) } {
        Ok(memory) => memory,
        Err(_) => {
            // SAFETY: the buffer is this call's.
            unsafe { vk_device.destroy_buffer(buffer, None) };
            return None;
        }
    };
    // SAFETY: as above; the memory was made for this buffer's requirements.
    if unsafe { vk_device.bind_buffer_memory(buffer, memory, 0) }.is_err() {
        // SAFETY: the memory and the buffer are this call's.
        unsafe {
            vk_device.free_memory(memory, None);
            vk_device.destroy_buffer(buffer, None);
        }
        return None;
    }
    let address_info = vk::BufferDeviceAddressInfo::default().buffer(buffer);
    // SAFETY: as above.
    let address = unsafe { vk_device.get_buffer_device_address(&address_info) };
    // RAYTRACING-HOST-EXPERIMENT: a build's scratch must start on its alignment, which the
    // buffer's own address does not promise; the slack above holds the rounding.
    let aligned = (address + 255) & !255;
    Some((buffer, memory, aligned))
}

/// A buffer of `size` bytes in memory the CPU can write, with its device address: the instance
/// descriptors of a top level build land there, the GPU reads them through the address. `None`
/// where the device refuses one.
fn host_buffer(
    device: &rt::Device,
    size: u64,
) -> Option<(vk::Buffer, vk::DeviceMemory, vk::DeviceAddress, *mut u8)> {
    let raw = device.raw();
    let vk_device = raw.device;
    // RAYTRACING-HOST-EXPERIMENT: the build reads these bytes through their device address,
    // which Vulkan only allows for a buffer created with this usage.
    let buffer_info = vk::BufferCreateInfo::default()
        .size(size)
        .usage(
            vk::BufferUsageFlags::STORAGE_BUFFER
                | vk::BufferUsageFlags::SHADER_DEVICE_ADDRESS
                // RAYTRACING-HOST-EXPERIMENT: the vertices arrive in this buffer by a copy, and
                // Vulkan refuses a copy's destination without this usage; the box bytes leave
                // this buffer by a copy too, which wants the source bit.
                | vk::BufferUsageFlags::TRANSFER_DST
                | vk::BufferUsageFlags::TRANSFER_SRC
                | vk::BufferUsageFlags::ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_KHR

        )
        .sharing_mode(vk::SharingMode::EXCLUSIVE);
    // SAFETY: the device is the runtime's and alive for the call.
    let buffer = unsafe { vk_device.create_buffer(&buffer_info, None) }.ok()?;
    // SAFETY: as above; the buffer is this call's.
    let requirements = unsafe { vk_device.get_buffer_memory_requirements(buffer) };
    // SAFETY: the instance and physical device are the runtime's and alive.
    let memory_properties =
        unsafe { raw.instance.get_physical_device_memory_properties(raw.physical_device) };
    let host_visible = vk::MemoryPropertyFlags::HOST_VISIBLE | vk::MemoryPropertyFlags::HOST_COHERENT;
    let index = (0..memory_properties.memory_type_count).find(|&k| {
        let ty = memory_properties.memory_types[k as usize];
        requirements.memory_type_bits & (1 << k) != 0 && ty.property_flags.contains(host_visible)
    });
    let Some(index) = index else {
        // SAFETY: the buffer is this call's and bound to nothing.
        unsafe { vk_device.destroy_buffer(buffer, None) };
        return None;
    };
    let mut flags = vk::MemoryAllocateFlagsInfo::default().flags(ADDRESS_BIT);
    let allocate_info = vk::MemoryAllocateInfo::default()
        .allocation_size(requirements.size)
        .memory_type_index(index)
        .push_next(&mut flags);
    // SAFETY: as above.
    let memory = match unsafe { vk_device.allocate_memory(&allocate_info, None) } {
        Ok(memory) => memory,
        Err(_) => {
            // SAFETY: the buffer is this call's.
            unsafe { vk_device.destroy_buffer(buffer, None) };
            return None;
        }
    };
    // SAFETY: as above; the memory was made for this buffer's requirements.
    if unsafe { vk_device.bind_buffer_memory(buffer, memory, 0) }.is_err() {
        // SAFETY: the memory and the buffer are this call's.
        unsafe {
            vk_device.free_memory(memory, None);
            vk_device.destroy_buffer(buffer, None);
        }
        return None;
    }
    // SAFETY: the memory is host visible and this buffer's.
    let mapped = match unsafe { vk_device.map_memory(memory, 0, vk::WHOLE_SIZE, vk::MemoryMapFlags::empty()) } {
        Ok(mapped) => mapped as *mut u8,
        Err(_) => {
            // SAFETY: the memory and the buffer are this call's.
            unsafe {
                vk_device.free_memory(memory, None);
                vk_device.destroy_buffer(buffer, None);
            }
            return None;
        }
    };
    let address_info = vk::BufferDeviceAddressInfo::default().buffer(buffer);
    // SAFETY: as above.
    let address = unsafe { vk_device.get_buffer_device_address(&address_info) };
    Some((buffer, memory, address, mapped))
}

/// DUMP-EXPERIMENT: copies `handle`'s serialized bytes out with a `CLONE` copy and prints the first
/// sixteen words with the copy's own result: a structure a build wrote in is not all zeros, so a
/// zero head says the build wrote nothing, while a copy error says the dump itself failed.
fn dump_structure(device: &rt::Device, handle: vk::AccelerationStructureKHR, label: &str) {
    let raw = device.raw();
    let vk_device = raw.device;
    let acceleration = ash::khr::acceleration_structure::Device::new(raw.instance, vk_device);
    let Some((buffer, memory, address, mapped)) = host_buffer(device, 4096) else {
        return;
    };
    let copy_info = vk::CopyAccelerationStructureToMemoryInfoKHR::default()
        .src(handle)
        .dst(vk::DeviceOrHostAddressKHR {
            device_address: address,
        })
        .mode(vk::CopyAccelerationStructureModeKHR::CLONE);
    let pool_info = vk::CommandPoolCreateInfo::default()
        .queue_family_index(raw.queue_family_index)
        .flags(vk::CommandPoolCreateFlags::TRANSIENT);
    let mut copied: Option<Result<(), vk::Result>> = None;
    let mut empty = vec![0u32; 16];
    if let Ok(pool) = unsafe { vk_device.create_command_pool(&pool_info, None) } {
        let allocate_info = vk::CommandBufferAllocateInfo::default()
            .command_pool(pool)
            .level(vk::CommandBufferLevel::PRIMARY)
            .command_buffer_count(1);
        if let Ok(mut commands) = unsafe { vk_device.allocate_command_buffers(&allocate_info) } {
            if commands.len() == 1 {
                let cmd = commands.remove(0);
                let begin = vk::CommandBufferBeginInfo::default()
                    .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
                // SAFETY: the pool and the command buffer are this call's; the structures are
                // alive and nothing else records to them now.
                let recorded = unsafe {
                    vk_device.begin_command_buffer(cmd, &begin).is_ok() && {
                        // The command buffer's own copy: the device-level one acts at once and
                        // writes nothing here.
                        // SAFETY: the command buffer is this call's and is recording.
                        unsafe {
                            acceleration
                                .cmd_copy_acceleration_structure_to_memory(cmd, &copy_info);
                        }
                        copied = Some(Ok(()));
                        vk_device.end_command_buffer(cmd).is_ok()
                    }
                };
                if recorded {
                    if let Ok(fence) = unsafe {
                        vk_device.create_fence(&vk::FenceCreateInfo::default(), None)
                    } {
                        let submits =
                            [vk::SubmitInfo::default().command_buffers(std::slice::from_ref(&cmd))];
                        // SAFETY: the queue is the runtime's and the command buffer is this
                        // call's; the wait below settles its writes before the map is read.
                        let queued = device
                            .with_present_queue(|queue| unsafe {
                                vk_device.queue_submit(queue, &submits, fence)
                            })
                            .is_ok();
                        if queued {
                            // SAFETY: the fence is this call's.
                            unsafe {
                                let _ = vk_device.wait_for_fences(&[fence], true, u64::MAX);
                                let _ = vk_device.device_wait_idle();
                                vk_device.destroy_fence(fence, None);
                            }
                            // SAFETY: the copy ran and the mapping is this buffer's, its memory
                            // host coherent.
                            empty = unsafe {
                                std::slice::from_raw_parts(mapped as *const u32, 16).to_vec()
                            };
                        } else {
                            unsafe { vk_device.destroy_fence(fence, None) };
                        }
                    }
                }
            }
        }
        // SAFETY: nothing records to the pool now.
        unsafe { vk_device.destroy_command_pool(pool, None) };
    }
    eprintln!("RT as dump {label}: {empty:?} copy={copied:?}");
    // SAFETY: the copy ran and nothing reads the dump now.
    unsafe {
        vk_device.unmap_memory(memory);
        vk_device.destroy_buffer(buffer, None);
        vk_device.free_memory(memory, None);
    }
}

/// The triangle geometry `sizes_for_triangles` and [`AccelerationStructure::build_triangles`] build:
/// `triangle_count` opaque triangles over `vertices`, each vertex `stride` bytes, `max_vertex` the
/// largest index they name.
fn triangles(
    vertices: vk::DeviceAddress,
    stride: u64,
    max_vertex: u32,
    indices: Option<(vk::DeviceAddress, vk::IndexType)>,
) -> vk::AccelerationStructureGeometryKHR<'static> {
    let vertex_data = vk::DeviceOrHostAddressConstKHR {
        device_address: vertices,
    };
    let (index_type, index_data) = match indices {
        Some((address, ty)) => (
            ty,
            vk::DeviceOrHostAddressConstKHR {
                device_address: address,
            },
        ),
        None => (
            vk::IndexType::NONE_KHR,
            vk::DeviceOrHostAddressConstKHR { device_address: 0 },
        ),
    };
    let data = vk::AccelerationStructureGeometryTrianglesDataKHR::default()
        .vertex_format(vk::Format::R32G32B32_SFLOAT)
        .vertex_data(vertex_data)
        .vertex_stride(stride)
        .max_vertex(max_vertex)
        .index_type(index_type)
        .index_data(index_data);
    vk::AccelerationStructureGeometryKHR::default()
        .geometry_type(vk::GeometryTypeKHR::TRIANGLES)
        .flags(vk::GeometryFlagsKHR::OPAQUE)
        .geometry(vk::AccelerationStructureGeometryDataKHR { triangles: data })
}

impl AccelerationStructure {
    /// Builds the structure over `triangle_count` opaque triangles of `vertices`, each vertex
    /// `stride` bytes, on its own command pool and queue, and waits for the GPU to end the build:
    /// the runtime encodes none of it in a command buffer of the guest's own, so the build runs as
    /// one submission ahead of the guest's next command buffer on the queue, which Vulkan orders.
    ///
    /// False where the device makes no pool or fence, or where a Vulkan call failed.
    pub(crate) fn build_triangles(
        &self,
        device: &rt::Device,
        vertices: vk::DeviceAddress,
        source: u64,
        source_offset: u64,
        stride: u64,
        max_vertex: u32,
        triangle_count: u32,
        indices: Option<(u64, u32)>,
        // RAYTRACING-HOST-EXPERIMENT: the vertices' bytes where the guest keeps them in memory this
        // device cannot read by address; `None` where the buffer's device copy carries them.
        vertex_bytes: Option<&[u8]>,
    ) -> bool {
        let raw = device.raw();
        let vk_device = raw.device;
        let acceleration =
            ash::khr::acceleration_structure::Device::new(raw.instance, vk_device);
        let pool_info = vk::CommandPoolCreateInfo::default()
            .queue_family_index(raw.queue_family_index)
            .flags(vk::CommandPoolCreateFlags::TRANSIENT);
        // SAFETY: the device is the runtime's and alive; the pool is this call's.
        let pool = match unsafe { vk_device.create_command_pool(&pool_info, None) } {
            Ok(pool) => pool,
            Err(_) => return false,
        };
        let allocate_info = vk::CommandBufferAllocateInfo::default()
            .command_pool(pool)
            .level(vk::CommandBufferLevel::PRIMARY)
            .command_buffer_count(1);
        // SAFETY: the pool is this call's.
        let command = match unsafe { vk_device.allocate_command_buffers(&allocate_info) } {
            Ok(mut commands) if commands.len() == 1 => commands.remove(0),
            _ => {
                // SAFETY: the pool is this call's and holds nothing else.
                unsafe { vk_device.destroy_command_pool(pool, None) };
                return false;
            }
        };
        // RAYTRACING-HOST-EXPERIMENT: a build reads its vertices through the device address a
        // buffer made with the build input usage carries, and the consumer's buffer is not one:
        // a shared block's memory is system memory across the bus, which this device faults on
        // there. Its bytes are copied on the device into a buffer the build may read, and the
        // build reads that one.
        let vertex_len = (u64::from(max_vertex) + 1) * stride;
        // RAYTRACING-HOST-EXPERIMENT: the bytes passed here are the guest's mapping as it stands
        // when the build runs (its caller takes them then), so they hold what the guest's own
        // command buffer wrote, a blit's included; the device copy below serves a caller that
        // passes none.
        // RAYTRACING-HOST-EXPERIMENT: vertices the guest wrote in memory this device cannot read by
        // address (a shared block's) arrive as their CPU bytes and are written into the host buffer
        // here. Vertices in a buffer the device holds keep the copy the command buffer makes below.
        let mut written = false;
        // RAYTRACING-HOST-EXPERIMENT: a pass the guest's buffer ran (its blit) writes the device's
        // memory, and this guest's mapping of it is never written back by that pass: the mapping
        // holds the zeros the block started as while the buffer holds the triangles. Bytes that
        // hold something are the CPU's own fill and are taken as such; all-zero bytes mean the
        // mapping has nothing to say, and the device's copy of the buffer is what is read.
        let cpu_holds_bytes = vertex_bytes.is_some_and(|bytes| bytes.iter().any(|b| *b != 0));
        let copy = match vertex_bytes {
            Some(bytes) if cpu_holds_bytes => {
                let taken = host_buffer(device, vertex_len);
                if let Some((_, _, _, mapped)) = &taken {
                    // SAFETY: the buffer's mapping is this call's and at least `vertex_len` bytes.
                    unsafe {
                        std::ptr::copy_nonoverlapping(
                            bytes.as_ptr(),
                            *mapped,
                            bytes.len().min(vertex_len as usize),
                        );
                    }
                    written = true;
                }
                taken
            }
            _ if source == 0 => None,
            _ => host_buffer(device, vertex_len),
        };
        if !written && source != 0 && copy.is_none() {
            // SAFETY: the pool is this call's and holds the one command buffer made above.
            unsafe { vk_device.destroy_command_pool(pool, None) };
            return false;
        }
        let vertices = match &copy {
            Some((_, _, address, _)) => *address,
            None => vertices,
        };
        let geometry = triangles(
            vertices,
            stride,
            max_vertex,
            indices.map(|(address, ty)| (address, index_type(ty))),
        );
        let mut info = vk::AccelerationStructureBuildGeometryInfoKHR::default()
            .ty(vk::AccelerationStructureTypeKHR::BOTTOM_LEVEL)
            .flags(vk::BuildAccelerationStructureFlagsKHR::PREFER_FAST_TRACE)
            .mode(vk::BuildAccelerationStructureModeKHR::BUILD)
            .dst_acceleration_structure(self.handle);
        info.geometry_count = 1;
        info.p_geometries = &geometry as *const _;
        let range = vk::AccelerationStructureBuildRangeInfoKHR::default()
            .primitive_count(triangle_count);
        // The build's scratch, which the GPU writes into: a Vulkan build given none writes to zero.
        let mut sizes = vk::AccelerationStructureBuildSizesInfoKHR::default();
        // SAFETY: `info` names one geometry and the device is alive for the query.
        unsafe {
            acceleration.get_acceleration_structure_build_sizes(
                vk::AccelerationStructureBuildTypeKHR::DEVICE,
                &info,
                &[triangle_count],
                &mut sizes,
            );
        }
        // A structure the guest made smaller than the build needs would write past its storage, and
        // the device would be lost: refuse instead, as Metal refuses a build its bytes cannot hold.
        if sizes.acceleration_structure_size > self.size {
            // SAFETY: the pool is this call's and holds the one command buffer made above.
            unsafe { vk_device.destroy_command_pool(pool, None) };
            return false;
        }
        let Some((scratch, scratch_memory, scratch_address)) =
            scratch_buffer(device, sizes.build_scratch_size.max(1))
        else {
            // SAFETY: the pool is this call's and holds the one command buffer made above.
            unsafe { vk_device.destroy_command_pool(pool, None) };
            return false;
        };
        info.scratch_data = vk::DeviceOrHostAddressKHR {
            device_address: scratch_address,
        };
        let ranges: [&[vk::AccelerationStructureBuildRangeInfoKHR]; 1] = [std::slice::from_ref(&range)];
        // RAYTRACING-HOST-EXPERIMENT: the structure's bytes read back below, where a probe
        // buffer could be taken.
        let mut probe: Option<(vk::Buffer, vk::DeviceMemory, *mut u8)> = None;
        let begin = vk::CommandBufferBeginInfo::default()
            .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
        // RAYTRACING-HOST-EXPERIMENT: a build run after the guest's command buffer committed
        // reads the vertices its blit wrote only once the device has finished that buffer, so
        // it waits for the device to idle first: correct but serial, behind its own switch until
        // the build is recorded in the guest's command buffer itself.
        if std::env::var_os("REIMS_BUILD_WAIT_IDLE").is_some() {
            // SAFETY: the device is the runtime's and alive for the wait.
            unsafe {
                let _ = vk_device.device_wait_idle();
            }
        }
        let fence_info = vk::FenceCreateInfo::default();
        // SAFETY: the command buffer and the fence are this call's; every handle the build names is
        // alive for the submit and the wait.
        let built = unsafe {
            match vk_device.begin_command_buffer(command, &begin) {
                Ok(()) => {
                    // RAYTRACING-HOST-EXPERIMENT: the vertices the build reads arrive first,
                    // in this command buffer, and the build waits on that copy. Bytes this call
                    // wrote into the buffer itself need no copy.
                    let device_copy = if written { None } else { copy.as_ref() };
                    // RAYTRACING-HOST-EXPERIMENT: bytes this call wrote into the host buffer
                    // through its mapping are this device's input all the same, and the spec
                    // makes an input buffer's access depend on the host write being available
                    // to the build's stage first (HOST -> ACCELERATION_STRUCTURE_BUILD).
                    if written {
                        let host_barrier = vk::MemoryBarrier::default()
                            .src_access_mask(vk::AccessFlags::HOST_WRITE)
                            .dst_access_mask(
                                vk::AccessFlags::ACCELERATION_STRUCTURE_READ_KHR
                                    | vk::AccessFlags::SHADER_READ,
                            );
                        vk_device.cmd_pipeline_barrier(
                            command,
                            vk::PipelineStageFlags::HOST,
                            vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                            vk::DependencyFlags::empty(),
                            &[host_barrier],
                            &[],
                            &[],
                        );
                    }
                    if let Some((vertex_copy_handle, _, _, _)) = device_copy {
                        let region = vk::BufferCopy::default()
                            .src_offset(source_offset)
                            .size(vertex_len);
                        vk_device.cmd_copy_buffer(
                            command,
                            <vk::Buffer as ash::vk::Handle>::from_raw(source),
                            *vertex_copy_handle,
                            &[region],
                        );
                        let copy_barrier = vk::MemoryBarrier::default()
                            .src_access_mask(vk::AccessFlags::TRANSFER_WRITE)
                            // The build reads its vertices as an input buffer, which the spec
                            // synchronizes with `SHADER_READ`, not with the structure bits alone
                            // (Vulkan spec, acceleration structures: "accesses to other input
                            // buffers ... must be synchronized ... with VK_ACCESS_SHADER_READ_BIT").
                            .dst_access_mask(
                                vk::AccessFlags::ACCELERATION_STRUCTURE_READ_KHR
                                    | vk::AccessFlags::SHADER_READ,
                            );
                        vk_device.cmd_pipeline_barrier(
                            command,
                            vk::PipelineStageFlags::TRANSFER,
                            vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                            vk::DependencyFlags::empty(),
                            &[copy_barrier],
                            &[],
                            &[],
                        );
                    }
                    acceleration.cmd_build_acceleration_structures(command, &[info], &ranges);
                    // A top level structure's build reads the bottom level structures it names
                    // (`ACCELERATION_STRUCTURE_READ_KHR`) and the storage their builds wrote:
                    // without this dependency the traversal reads bytes their builds have not
                    // made visible, and every ray misses.
                    let barrier = vk::MemoryBarrier::default()
                        .src_access_mask(vk::AccessFlags::ACCELERATION_STRUCTURE_WRITE_KHR)
                        .dst_access_mask(
                            vk::AccessFlags::ACCELERATION_STRUCTURE_READ_KHR
                                | vk::AccessFlags::SHADER_READ,
                        );
                    // SAFETY: the barrier is this command buffer's, between the builds.
                    unsafe {
                        vk_device.cmd_pipeline_barrier(
                            command,
                            vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                            vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR
                                | vk::PipelineStageFlags::COMPUTE_SHADER,
                            vk::DependencyFlags::empty(),
                            &[barrier],
                            &[],
                            &[],
                        );
                    // RAYTRACING-HOST-EXPERIMENT: the structure's own bytes, serialized by the
                    // device into memory the CPU reads, tell a build that wrote from one the driver
                    // dropped. Nothing is traversed here, so no ray ever reaches a bad node.
                    if let Some((probe_buffer, probe_memory, probe_address, probe_map)) =
                        host_buffer(device, sizes.acceleration_structure_size + 256)
                    {
                        // SAFETY: the instance is the runtime's and alive; the name is a literal.
                        let pfn = unsafe {
                            raw.instance.get_device_proc_addr(
                                vk_device.handle(),
                                std::ffi::CStr::from_bytes_with_nul_unchecked(
                                    b"vkCmdCopyAccelerationStructureToMemoryKHR\0",
                                )
                                .as_ptr(),
                            )
                        };
                        // SAFETY: the pointer is the device's own entry point for that name.
                        let copy: vk::PFN_vkCmdCopyAccelerationStructureToMemoryKHR =
                            unsafe { std::mem::transmute(pfn) };
                        let to_memory = vk::CopyAccelerationStructureToMemoryInfoKHR::default()
                            .src(self.handle)
                            .mode(vk::CopyAccelerationStructureModeKHR::CLONE)
                            .dst(vk::DeviceOrHostAddressKHR {
                                device_address: probe_address,
                            });
                        // SAFETY: both structures are alive and this buffer is this call's.
                        unsafe { copy(command, &to_memory) };
                        probe = Some((probe_buffer, probe_memory, probe_map));
                    }
                    }
                    vk_device.end_command_buffer(command).is_ok()
                }
                Err(_) => false,
            }
        };
        let mut done = false;
        if built {
            // SAFETY: the fence is this call's; the queue is the runtime's, and its submission here
            // runs in order with the runtime's on it.
            unsafe {
                if let Ok(fence) = vk_device.create_fence(&fence_info, None) {
                    let submits = [vk::SubmitInfo::default()
                        .command_buffers(std::slice::from_ref(&command))];
                    let queued = device.with_present_queue(|queue| {
                        vk_device.queue_submit(queue, &submits, fence)
                    });
                    if queued.is_ok() {
                        let fences = [fence];
                        done = vk_device
                            .wait_for_fences(&fences, true, u64::MAX)
                            .is_ok();
                    }
                    // RAYTRACING-HOST-EXPERIMENT: a structure built by one submission is traversed
                    // by a later one. Waiting the device out, not only the fence, settles every
                    // write of the build before the dispatch reads it.
                    let _ = vk_device.device_wait_idle();
        if let Some((probe_buffer, probe_memory, probe_map)) = probe.take() {
            // SAFETY: the fence and the wait above ended every use of these.
            unsafe {
                vk_device.destroy_buffer(probe_buffer, None);
                vk_device.free_memory(probe_memory, None);
            }
        }
                    vk_device.destroy_fence(fence, None);
                }
            }
            // RAYTRACING-HOST-EXPERIMENT: what the build read, as the device's copy leaves it.
            if std::env::var_os("REIMS_BUILD_LOG_VERTICES").is_some() {
                let seen = match &copy {
                    Some((_, _, _, mapped)) => {
                        // SAFETY: the build's fence and idle ended the copy's use, and the slice
                        // stays inside the mapping's `vertex_len` bytes.
                        let words = unsafe {
                            std::slice::from_raw_parts(
                                *mapped as *const f32,
                                (vertex_len as usize / 4).min(12),
                            )
                        };
                        format!("{words:?}")
                    }
                    None => "no-host-buffer".to_string(),
                };
                log::error!(
                    "REIMS_VERTS source={source} offset={source_offset} vertices={vertices:?} written={written} len={vertex_len} stride={stride} max_vertex={max_vertex} triangles={triangle_count} indices={} {seen}",
                    if indices.is_some() { "yes" } else { "no" }
                );
            }
        }
        // SAFETY: the fence waited the build's end, so nothing writes the scratch from here on.
        unsafe {
            vk_device.destroy_buffer(scratch, None);
            vk_device.free_memory(scratch_memory, None);
                    // RAYTRACING-HOST-EXPERIMENT: the build has ended, so the copy is idle.
                    if let Some((vertex_copy, vertex_memory, _, _)) = &copy {
                        vk_device.destroy_buffer(*vertex_copy, None);
                        vk_device.free_memory(*vertex_memory, None);
                    }

        }
        // SAFETY: the pool is this call's, and the fence waited the command buffer's end.
        unsafe { vk_device.destroy_command_pool(pool, None) };
        // RAYTRACING-HOST-EXPERIMENT: the wrapper a primitive structure is traversed through is
        // built over it now, while the device is idle and the structure's bytes are its build's.
        if done {
            self.install_wrapper(device);
        }
        done
    }

    /// Copies this structure's bytes into `destination`, as `copyAccelerationStructure:toAccelerationStructure:`
    /// does (`CLONE`; its compacting form's space claim is the caller's, not the bytes').
    pub(crate) fn copy_to(
        &self,
        device: &rt::Device,
        destination: vk::AccelerationStructureKHR,
    ) -> bool {
        let raw = device.raw();
        let vk_device = raw.device;
        let acceleration =
            ash::khr::acceleration_structure::Device::new(raw.instance, vk_device);
        let pool_info = vk::CommandPoolCreateInfo::default()
            .queue_family_index(raw.queue_family_index)
            .flags(vk::CommandPoolCreateFlags::TRANSIENT);
        // SAFETY: the device is the runtime's and alive; the pool is this call's.
        let pool = match unsafe { vk_device.create_command_pool(&pool_info, None) } {
            Ok(pool) => pool,
            Err(_) => return false,
        };
        let allocate_info = vk::CommandBufferAllocateInfo::default()
            .command_pool(pool)
            .level(vk::CommandBufferLevel::PRIMARY)
            .command_buffer_count(1);
        // SAFETY: the pool is this call's.
        let command = match unsafe { vk_device.allocate_command_buffers(&allocate_info) } {
            Ok(mut commands) if commands.len() == 1 => commands.remove(0),
            _ => {
                // SAFETY: the pool is this call's and holds nothing else.
                unsafe { vk_device.destroy_command_pool(pool, None) };
                return false;
            }
        };
        let info = vk::CopyAccelerationStructureInfoKHR::default()
            .src(self.handle)
            .dst(destination)
            .mode(vk::CopyAccelerationStructureModeKHR::CLONE);
        let begin = vk::CommandBufferBeginInfo::default()
            .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
        let fence_info = vk::FenceCreateInfo::default();
        // SAFETY: the command buffer and the fence are this call's; both structures are alive for
        // the submit and the wait.
        let recorded = unsafe {
            match vk_device.begin_command_buffer(command, &begin) {
                Ok(()) => {
                    acceleration.cmd_copy_acceleration_structure(command, &info);
                    vk_device.end_command_buffer(command).is_ok()
                }
                Err(_) => false,
            }
        };
        let mut done = false;
        if recorded {
            // SAFETY: the fence is this call's; the queue is the runtime's, and its submission here
            // runs in order with the runtime's on it.
            unsafe {
                if let Ok(fence) = vk_device.create_fence(&fence_info, None) {
                    let submits = [vk::SubmitInfo::default()
                        .command_buffers(std::slice::from_ref(&command))];
                    let queued = device.with_present_queue(|queue| {
                        vk_device.queue_submit(queue, &submits, fence)
                    });
                    if queued.is_ok() {
                        let fences = [fence];
                        done = vk_device.wait_for_fences(&fences, true, u64::MAX).is_ok();
                    }
                    // RAYTRACING-HOST-EXPERIMENT: a structure built by one submission is traversed
                    // by a later one. Waiting the device out, not only the fence, settles every
                    // write of the build before the dispatch reads it.
                    let _ = vk_device.device_wait_idle();
                    vk_device.destroy_fence(fence, None);
                }
            }
        }
        // SAFETY: the pool is this call's, and the fence waited the command buffer's end.
        unsafe { vk_device.destroy_command_pool(pool, None) };
        done
    }

    /// Builds this (top level) structure over `count` instances at `instances`, each `stride`
    /// bytes of Metal's default descriptor (`transform` of twelve floats, then options, mask,
    /// intersection function table offset and the bottom level index, 64 bytes in all), the
    /// structures those indices name in `sources`, by their device address. The descriptors are
    /// rewritten into Vulkan's layout on the CPU, into a buffer the GPU reads by address, and the
    /// build runs on its own pool and fence as [`build_triangles`](Self::build_triangles)'s.
    ///
    /// False where the descriptors are of any other layout (`descriptor_type` but 0), name no
    /// source, or the device refuses the build.
    pub(crate) fn build_instances(
        &self,
        device: &rt::Device,
        instances: &[u8],
        count: u32,
        stride: u32,
        descriptor_type: u32,
        sources: &[u64],
    ) -> bool {
        // Metal's default instance descriptor, 64 bytes; its user id form puts the same fields
        // where the default one does, with an application-chosen id after them, at 68. The
        // layouts past those (motion, indirect) keep their transform in another buffer and name
        // structures by resource id, which this side cannot read: the guest expands them into
        // the user id layout before the record is sent (`RgfxAccelerationStructureEncoder`'s
        // `rgfxExpand`), so the two layouts here are all this side sees.
        const DESCRIPTOR: u32 = 64;
        const DESCRIPTOR_USER_ID: u32 = 68;
        if descriptor_type > 1 || count == 0 || stride < DESCRIPTOR {
            return false;
        }
        // A user id descriptor must be a whole 68 bytes under the caller's stride.
        if descriptor_type == 1 && stride < DESCRIPTOR_USER_ID {
            return false;
        }
        let mut translated: Vec<vk::AccelerationStructureInstanceKHR> = Vec::with_capacity(count as usize);
        for i in 0..count as usize {
            let start = i * stride as usize;
            // The whole descriptor under the caller's stride: 64 bytes of fields for the default
            // layout, 68 for the user id one.
            let Some(descriptor) = instances.get(start..start + stride as usize) else {
                return false;
            };
            // Metal's descriptor carries the transform as four columns of three floats, the
            // last one the translation: `col0.x, col0.y, col0.z, col1.x, ...`. Vulkan's
            // `VkTransformMatrixKHR` is three rows of four, also translation last:
            // `row0.x, row0.y, row0.z, row0.w, ...`. Copying the twelve numbers across as they
            // stand transposes the rotation, which turns a plane through the ray's axis and
            // makes every traversal miss, so transpose them here.
            let mut metal = [0f32; 12];
            for (j, slot) in metal.iter_mut().enumerate() {
                let Some(word) = descriptor.get(j * 4..j * 4 + 4) else {
                    return false;
                };
                *slot = f32::from_ne_bytes([word[0], word[1], word[2], word[3]]);
            }
            let matrix = [
                metal[0], metal[3], metal[6], metal[9],
                metal[1], metal[4], metal[7], metal[10],
                metal[2], metal[5], metal[8], metal[11],
            ];
            let options = u32::from_ne_bytes([descriptor[48], descriptor[49], descriptor[50], descriptor[51]]);
            let mask = u32::from_ne_bytes([descriptor[52], descriptor[53], descriptor[54], descriptor[55]]);
            let index =
                u32::from_ne_bytes([descriptor[60], descriptor[61], descriptor[62], descriptor[63]]) as usize;
            // A user id descriptor's id is Metal's answer to the shader's instance id, which
            // Vulkan's `instance_custom_index` is; the default one leaves the index there.
            let custom = if descriptor_type == 1 {
                let Some(word) = descriptor.get(64..68) else {
                    return false;
                };
                u32::from_ne_bytes([word[0], word[1], word[2], word[3]])
            } else {
                index as u32
            };
            let Some(reference) = sources.get(index).copied().filter(|address| *address != 0) else {
                return false;
            };
            let instance = vk::AccelerationStructureInstanceKHR {
                transform: vk::TransformMatrixKHR { matrix },
                // `instance_custom_index` carries the descriptor's index, which the shader's
                // instance id reads; the mask is the one Metal's descriptor gives.
                instance_custom_index_and_mask: vk::Packed24_8::new(
                    custom & 0x00ff_ffff,
                    (mask & 0xff) as u8,
                ),
                // Metal's options say which culling and opacity the Vulkan instance's flags do.
                // Metal culls no triangle unless asked to, while Vulkan culls back faces unless
                // told not to: always disabling the facing cull is the mapping, and Metal's bit
                // 1 (front facing winding counterclockwise) becomes Vulkan's matching flag.
                instance_shader_binding_table_record_offset_and_flags: vk::Packed24_8::new(
                    0,
                    vk::GeometryInstanceFlagsKHR::TRIANGLE_FACING_CULL_DISABLE.as_raw() as u8
                        | if options & 2 != 0 {
                            vk::GeometryInstanceFlagsKHR::TRIANGLE_FRONT_COUNTERCLOCKWISE.as_raw()
                                as u8
                        } else {
                            0
                        },
                ),
                acceleration_structure_reference: vk::AccelerationStructureReferenceKHR {
                    device_handle: reference,
                },
            };
            translated.push(instance);
        }
        let length = u64::from(count) * DESCRIPTOR as u64;
        let Some((buffer, memory, address, mapped)) = host_buffer(device, length) else {
            return false;
        };
        // SAFETY: the mapping is this buffer's and `length` bytes long; the array is `count`
        // instances of the layout Vulkan reads, 64 bytes each.
        unsafe {
            std::ptr::copy_nonoverlapping(
                translated.as_ptr() as *const u8,
                mapped,
                length as usize,
            );
        }
        let raw = device.raw();
        let vk_device = raw.device;
        let acceleration = ash::khr::acceleration_structure::Device::new(raw.instance, vk_device);
        let data = vk::AccelerationStructureGeometryInstancesDataKHR::default().data(
            vk::DeviceOrHostAddressConstKHR {
                device_address: address,
            },
        );
        let geometry = vk::AccelerationStructureGeometryKHR::default()
            .geometry_type(vk::GeometryTypeKHR::INSTANCES)
            .flags(vk::GeometryFlagsKHR::OPAQUE)
            .geometry(vk::AccelerationStructureGeometryDataKHR { instances: data });
        let mut info = vk::AccelerationStructureBuildGeometryInfoKHR::default()
            .ty(vk::AccelerationStructureTypeKHR::TOP_LEVEL)
            .flags(vk::BuildAccelerationStructureFlagsKHR::PREFER_FAST_TRACE)
            .mode(vk::BuildAccelerationStructureModeKHR::BUILD)
            .dst_acceleration_structure(self.handle);
        info.geometry_count = 1;
        info.p_geometries = &geometry as *const _;
        let range = vk::AccelerationStructureBuildRangeInfoKHR::default().primitive_count(count);
        let mut sizes = vk::AccelerationStructureBuildSizesInfoKHR::default();
        // SAFETY: the device is the runtime's and alive; the geometry above outlives the call.
        unsafe {
            acceleration.get_acceleration_structure_build_sizes(
                vk::AccelerationStructureBuildTypeKHR::DEVICE,
                &info,
                &[count],
                &mut sizes,
            );
        }
        // The structure's own storage was sized to the guest's answer; a build that needs more
        // would write past it, so it is refused (and the host's still alive).
        let pool_info = vk::CommandPoolCreateInfo::default()
            .queue_family_index(raw.queue_family_index)
            .flags(vk::CommandPoolCreateFlags::TRANSIENT);
        // SAFETY: the device is the runtime's and alive; the pool is this call's.
        let pool = match unsafe { vk_device.create_command_pool(&pool_info, None) } {
            Ok(pool) => pool,
            Err(_) => {
                // SAFETY: the mapping and the memory are this call's.
                unsafe {
                    vk_device.unmap_memory(memory);
                    vk_device.destroy_buffer(buffer, None);
                    vk_device.free_memory(memory, None);
                }
                return false;
            }
        };
        let allocate_info = vk::CommandBufferAllocateInfo::default()
            .command_pool(pool)
            .level(vk::CommandBufferLevel::PRIMARY)
            .command_buffer_count(1);
        // SAFETY: the pool is this call's.
        let command = match unsafe { vk_device.allocate_command_buffers(&allocate_info) } {
            Ok(mut commands) if commands.len() == 1 => commands.remove(0),
            _ => {
                // SAFETY: the pool and the mapping are this call's.
                unsafe {
                    vk_device.destroy_command_pool(pool, None);
                    vk_device.unmap_memory(memory);
                    vk_device.destroy_buffer(buffer, None);
                    vk_device.free_memory(memory, None);
                }
                return false;
            }
        };
        let mut done = false;
        let over_size = sizes.acceleration_structure_size > self.size;
        if !over_size {
            if let Some((scratch, scratch_memory, scratch_address)) =
                scratch_buffer(device, sizes.build_scratch_size.max(1))
            {
                info.scratch_data = vk::DeviceOrHostAddressKHR {
                    device_address: scratch_address,
                };
                let ranges: [&[vk::AccelerationStructureBuildRangeInfoKHR]; 1] =
                    [std::slice::from_ref(&range)];
                let begin = vk::CommandBufferBeginInfo::default()
                    .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
                let fence_info = vk::FenceCreateInfo::default();
                // SAFETY: the command buffer and the fence are this call's; every handle the
                // build names is alive for the submit and the wait.
                let built = unsafe {
                    match vk_device.begin_command_buffer(command, &begin) {
                        Ok(()) => {
                            // The bottom level structures this build names were built by an
                            // earlier submission: the queue runs this one after it, and this
                            // barrier makes their writes visible to the build's reads.
                            let barrier = vk::MemoryBarrier::default()
                                .src_access_mask(vk::AccessFlags::ACCELERATION_STRUCTURE_WRITE_KHR)
                                .dst_access_mask(vk::AccessFlags::ACCELERATION_STRUCTURE_READ_KHR);
                            // SAFETY: the barrier is this command buffer's, before the build.
                            unsafe {
                                vk_device.cmd_pipeline_barrier(
                                    command,
                                    vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                                    vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                                    vk::DependencyFlags::empty(),
                                    &[barrier],
                                    &[],
                                    &[],
                                );
                            }
                            acceleration
                                .cmd_build_acceleration_structures(command, &[info], &ranges);
                            vk_device.end_command_buffer(command).is_ok()
                        }
                        Err(_) => false,
                    }
                };
                if built {
                    // SAFETY: the fence is this call's; the queue is the runtime's, and its
                    // submission here runs in order with the runtime's on it.
                    unsafe {
                        if let Ok(fence) = vk_device.create_fence(&fence_info, None) {
                            let submits = [vk::SubmitInfo::default()
                                .command_buffers(std::slice::from_ref(&command))];
                            let queued = device.with_present_queue(|queue| {
                                vk_device.queue_submit(queue, &submits, fence)
                            });
                            if queued.is_ok() {
                                let fences = [fence];
                                done = vk_device
                                    .wait_for_fences(&fences, true, u64::MAX)
                                    .is_ok();
                            }
                            // RAYTRACING-HOST-EXPERIMENT: a structure built by one submission is traversed
                    // by a later one. Waiting the device out, not only the fence, settles every
                    // write of the build before the dispatch reads it.
                    let _ = vk_device.device_wait_idle();
                    vk_device.destroy_fence(fence, None);
                        }
                    }
                }
                // SAFETY: the fence waited the build's end, so nothing reads the scratch.
                unsafe {
                    vk_device.destroy_buffer(scratch, None);
                    vk_device.free_memory(scratch_memory, None);
                    }
            }
        }
        // RAYTRACING-HOST-EXPERIMENT: the top level structure's own bytes, the read that tells a
        // build that wrote from one the driver dropped.
        // SAFETY: the pool is this call's; the fence waited the command buffer's end. The
        // instances' buffer is let go only after it, so nothing reads it early.
        unsafe {
            vk_device.destroy_command_pool(pool, None);
            vk_device.unmap_memory(memory);
            vk_device.destroy_buffer(buffer, None);
            vk_device.free_memory(memory, None);
        }
        done
    }

    /// RAYTRACING-HOST-EXPERIMENT: the wrapper's own handle, for a caller that reads the wrapper's
    /// bytes; `None` where this structure holds no wrapper.
    pub(crate) fn wrapper_handle(&self) -> Option<vk::AccelerationStructureKHR> {
        self.wrapper
            .lock()
            .ok()
            .and_then(|held| held.as_ref().map(|wrapper| wrapper.handle))
    }

    /// RAYTRACING-HOST-EXPERIMENT: the structure a binding of this one names, which is this
    /// structure's own handle where it is top level, and the wrapper over it where it is bottom
    /// level: Vulkan traverses only a top level structure, and Metal traverses a primitive one
    /// directly, so the binding answers with one built over it.
    pub(crate) fn wrap_handle(&self) -> Option<vk::AccelerationStructureKHR> {
        match self.ty {
            vk::AccelerationStructureTypeKHR::BOTTOM_LEVEL => {
                (self.wrapper.lock().ok()?)
                    .as_ref()
                    .map(|wrapper| wrapper.handle)
            }
            _ => None,
        }
    }

    /// Builds the wrapper over this bottom level structure, where it has none: one instance of it,
    /// identity transform, mask 0xFF (the cull mask `lower/raytracing/emit.rs` initializes a
    /// primitive structure's query with), and the facing cull disabled so both sides of a triangle
    /// are hit as Metal hits them.
    pub(crate) fn install_wrapper(&self, device: &rt::Device) -> bool {
        if self.ty != vk::AccelerationStructureTypeKHR::BOTTOM_LEVEL {
            return true;
        }
        if let Ok(held) = self.wrapper.lock() {
            if held.is_some() {
                eprintln!("RT wrapper: already held");
                return true;
            }
        }
        let Some(size) = sizes_for_instances(device, 1) else {
            eprintln!("RT wrapper: no sizes");
            return false;
        };
        let Some(wrapper) = make(device, size, vk::AccelerationStructureTypeKHR::TOP_LEVEL) else {
            eprintln!("RT wrapper: make failed");
            return false;
        };
        let flags = vk::GeometryInstanceFlagsKHR::TRIANGLE_FACING_CULL_DISABLE.as_raw() as u8;
        let instance = vk::AccelerationStructureInstanceKHR {
            transform: vk::TransformMatrixKHR {
                matrix: [
                    1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0,
                ],
            },
            instance_custom_index_and_mask: vk::Packed24_8::new(0, 0xff),
            instance_shader_binding_table_record_offset_and_flags: vk::Packed24_8::new(0, flags),
            acceleration_structure_reference: vk::AccelerationStructureReferenceKHR {
                device_handle: self.address,
            },
        };
        if !build_single_instance(device, &wrapper, instance) {
            eprintln!("RT wrapper: build failed");
            wrapper.destroy(device);
            return false;
        }
        let mut held = match self.wrapper.lock() {
            Ok(held) => held,
            Err(_) => {
                wrapper.destroy(device);
                return false;
            }
        };
        let old = held.replace(Box::new(wrapper));
        match held.as_ref() {
            Some(wrapper) => eprintln!(
                "RT wrapper: installed over blas={} tlas={} instance={}",
                self.address,
                wrapper.address,
                wrapper.address
            ),
            None => eprintln!("RT wrapper: installed"),
        }
        drop(held);
        if let Some(old) = old {
            old.destroy(device);
        }
        true
    }

    /// RAYTRACING-HOST-EXPERIMENT: drops the wrapper a structure is traversed through, so the
    /// next `install_wrapper` builds one anew. A top level build takes an instance's bounds from
    /// the bottom level's bytes as they stand at its build, so a wrapper built before the
    /// structure's own build would cull every ray against an empty structure's bounds.
    pub(crate) fn drop_wrapper(&self, device: &rt::Device) {
        if let Ok(mut held) = self.wrapper.lock() {
            if let Some(old) = held.take() {
                old.destroy(device);
            }
        }
    }
}

/// RAYTRACING-HOST-EXPERIMENT: the bytes a top level structure over `count` instances takes.
fn sizes_for_instances(device: &rt::Device, count: u32) -> Option<u64> {
    let raw = device.raw();
    let acceleration = ash::khr::acceleration_structure::Device::new(raw.instance, raw.device);
    let data = vk::AccelerationStructureGeometryInstancesDataKHR::default();
    let geometry = vk::AccelerationStructureGeometryKHR::default()
        .geometry_type(vk::GeometryTypeKHR::INSTANCES)
        // Not opaque: an intersector asks a query for each intersection of the structure's own
        // geometry, while an opaque promise answers hits itself instead of handing them over.
        .flags(vk::GeometryFlagsKHR::empty())
        .geometry(vk::AccelerationStructureGeometryDataKHR { instances: data });
    let mut info = vk::AccelerationStructureBuildGeometryInfoKHR::default()
        .ty(vk::AccelerationStructureTypeKHR::TOP_LEVEL)
        .flags(vk::BuildAccelerationStructureFlagsKHR::PREFER_FAST_TRACE)
        .mode(vk::BuildAccelerationStructureModeKHR::BUILD);
    info.geometry_count = 1;
    info.p_geometries = &geometry as *const _;
    let mut sizes = vk::AccelerationStructureBuildSizesInfoKHR::default();
    // SAFETY: the device is the runtime's and alive; the geometry above outlives the call.
    unsafe {
        acceleration.get_acceleration_structure_build_sizes(
            vk::AccelerationStructureBuildTypeKHR::DEVICE,
            &info,
            &[count],
            &mut sizes,
        );
    }
    Some(sizes.acceleration_structure_size)
}

/// RAYTRACING-HOST-EXPERIMENT: builds `instance` into `target`, on its own pool and fence, and
/// waits for the GPU to end it, as [`AccelerationStructure::build_instances`] builds its own.
fn build_single_instance(
    device: &rt::Device,
    target: &AccelerationStructure,
    instance: vk::AccelerationStructureInstanceKHR,
) -> bool {
    let raw = device.raw();
    let vk_device = raw.device;
    let acceleration = ash::khr::acceleration_structure::Device::new(raw.instance, vk_device);
    let length = std::mem::size_of::<vk::AccelerationStructureInstanceKHR>() as u64;
    let Some((buffer, memory, address, mapped)) = host_buffer(device, length) else {
        return false;
    };
    // SAFETY: the mapping is this buffer's and `length` bytes long, one instance.
    unsafe {
        std::ptr::copy_nonoverlapping(&instance as *const _ as *const u8, mapped, length as usize);
    }
    let data = vk::AccelerationStructureGeometryInstancesDataKHR::default().data(
        vk::DeviceOrHostAddressConstKHR {
            device_address: address,
        },
    );
    let geometry = vk::AccelerationStructureGeometryKHR::default()
        .geometry_type(vk::GeometryTypeKHR::INSTANCES)
        // Not opaque: an intersector asks a query for each intersection of the structure's own
        // geometry, while an opaque promise answers hits itself instead of handing them over.
        .flags(vk::GeometryFlagsKHR::empty())
        .geometry(vk::AccelerationStructureGeometryDataKHR { instances: data });
    let mut info = vk::AccelerationStructureBuildGeometryInfoKHR::default()
        .ty(vk::AccelerationStructureTypeKHR::TOP_LEVEL)
        .flags(vk::BuildAccelerationStructureFlagsKHR::PREFER_FAST_TRACE)
        .mode(vk::BuildAccelerationStructureModeKHR::BUILD)
        .dst_acceleration_structure(target.handle);
    info.geometry_count = 1;
    info.p_geometries = &geometry as *const _;
    let range = vk::AccelerationStructureBuildRangeInfoKHR::default().primitive_count(1);
    let mut sizes = vk::AccelerationStructureBuildSizesInfoKHR::default();
    // SAFETY: the device is the runtime's and alive; the geometry above outlives the call.
    unsafe {
        acceleration.get_acceleration_structure_build_sizes(
            vk::AccelerationStructureBuildTypeKHR::DEVICE,
            &info,
            &[1u32],
            &mut sizes,
        );
    }
    let mut done = false;
    if sizes.acceleration_structure_size <= target.size {
        if let Some((scratch, scratch_memory, scratch_address)) =
            scratch_buffer(device, sizes.build_scratch_size.max(1))
        {
            info.scratch_data = vk::DeviceOrHostAddressKHR {
                device_address: scratch_address,
            };
            let pool_info = vk::CommandPoolCreateInfo::default()
                .queue_family_index(raw.queue_family_index)
                .flags(vk::CommandPoolCreateFlags::TRANSIENT);
            // SAFETY: the device is the runtime's and alive; the pool is this call's.
            let pool = unsafe { vk_device.create_command_pool(&pool_info, None) };
            if let Ok(pool) = pool {
                let allocate_info = vk::CommandBufferAllocateInfo::default()
                    .command_pool(pool)
                    .level(vk::CommandBufferLevel::PRIMARY)
                    .command_buffer_count(1);
                // SAFETY: the pool is this call's.
                let command = unsafe { vk_device.allocate_command_buffers(&allocate_info) };
                if let Ok(mut commands) = command {
                    if commands.len() == 1 {
                        let cmd = commands.remove(0);
                        let begin = vk::CommandBufferBeginInfo::default()
                            .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
                        let fence_info = vk::FenceCreateInfo::default();
                        // SAFETY: the command buffer and the fence are this call's; every handle
                        // the build names is alive for the submit and the wait.
                        let built = unsafe {
                            match vk_device.begin_command_buffer(cmd, &begin) {
                                Ok(()) => {
                                    let barrier = vk::MemoryBarrier::default()
                                        .src_access_mask(
                                            vk::AccessFlags::ACCELERATION_STRUCTURE_WRITE_KHR,
                                        )
                                        .dst_access_mask(
                                            vk::AccessFlags::ACCELERATION_STRUCTURE_READ_KHR,
                                        );
                                    vk_device.cmd_pipeline_barrier(
                                        cmd,
                                        vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                                        vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                                        vk::DependencyFlags::empty(),
                                        &[barrier],
                                        &[],
                                        &[],
                                    );
                                    acceleration.cmd_build_acceleration_structures(
                                        cmd,
                                        &[info],
                                        &[std::slice::from_ref(&range)],
                                    );
                                    vk_device.end_command_buffer(cmd).is_ok()
                                }
                                Err(_) => false,
                            }
                        };
                        if built {
                            if let Ok(fence) = unsafe { vk_device.create_fence(&fence_info, None) } {
                                let submits = [vk::SubmitInfo::default()
                                    .command_buffers(std::slice::from_ref(&cmd))];
                                let queued = device.with_present_queue(|queue| {
                                    // SAFETY: the queue is the runtime's, and its submission here
                                    // runs in order with the runtime's on it.
                                    unsafe { vk_device.queue_submit(queue, &submits, fence) }
                                });
                                if queued.is_ok() {
                                    done = unsafe {
                                        vk_device
                                            .wait_for_fences(&[fence], true, u64::MAX)
                                            .is_ok()
                                    };
                                }
                                // The wrapper is traversed by a later submission: waiting the
                                // device out settles every write of the build before it reads.
                                unsafe {
                                    let _ = vk_device.device_wait_idle();
                                    vk_device.destroy_fence(fence, None);
                                }
                            }
                        }
                    }
                }
                // SAFETY: the fence waited the command buffer's end.
                unsafe { vk_device.destroy_command_pool(pool, None) };
            }
            // SAFETY: the fence waited the build's end, so nothing reads the scratch.
            unsafe {
                vk_device.destroy_buffer(scratch, None);
                vk_device.free_memory(scratch_memory, None);
            }
        }
    }
    // SAFETY: the fence waited the build's end, so nothing reads the instances.
    unsafe {
        vk_device.unmap_memory(memory);
        vk_device.destroy_buffer(buffer, None);
        vk_device.free_memory(memory, None);
    }
    done
}

/// A structure of the boxes as their twelve-face hulls, in geometry slot one.
///
/// Boxes of their own (`VK_GEOMETRY_TYPE_AABBS_KHR`) never reach this device's tree: the build
/// reports a structure of the right size and no ray ever meets the box inside it, opaque or not,
/// from inside or out, against host memory or device memory. The hull stands in for the box
/// instead, in a slot of its own so the shader can tell a box candidate from a triangle one: slot
/// one is a box, slot zero the inactive triangle that occupies it.
fn build_hull_boxes(
    device: &rt::Device,
    target: &AccelerationStructure,
    boxes: &[u8],
    stride: u64,
    count: u32,
) -> bool {
    let raw = device.raw();
    let vk_device = raw.device;
    let acceleration = ash::khr::acceleration_structure::Device::new(raw.instance, vk_device);
    let size_of_box = std::mem::size_of::<vk::AabbPositionsKHR>() as usize;
    if count == 0 || boxes.len() < (u64::from(count - 1) * stride + size_of_box as u64) as usize {
        return false;
    }
    // The twelve faces of a box, as its eight corners' indices.
    let faces = [
        (4usize, 5usize, 6usize),
        (4, 6, 7),
        (0, 3, 2),
        (0, 2, 1),
        (0, 4, 7),
        (0, 7, 3),
        (1, 2, 6),
        (1, 6, 5),
        (0, 1, 5),
        (0, 5, 4),
        (3, 7, 6),
        (3, 6, 2),
    ];
    let mut vertices: Vec<f32> = Vec::with_capacity(36 * count as usize * 3);
    // SAFETY: `boxes` holds at least `count` entries `stride` bytes apart.
    unsafe {
        for i in 0..count {
            let at = boxes.as_ptr().add((u64::from(i) * stride) as usize) as *const f32;
            // Metal pads each `float3` to 16 bytes, Vulkan packs the six: the min's three and the
            // max's three, read where each layout puts them.
            let lo = [*at, *at.add(1), *at.add(2)];
            let hi = if stride >= 28 {
                [*at.add(4), *at.add(5), *at.add(6)]
            } else {
                [*at.add(3), *at.add(4), *at.add(5)]
            };
            let corners = [
                [lo[0], lo[1], lo[2]],
                [hi[0], lo[1], lo[2]],
                [hi[0], hi[1], lo[2]],
                [lo[0], hi[1], lo[2]],
                [lo[0], lo[1], hi[2]],
                [hi[0], lo[1], hi[2]],
                [hi[0], hi[1], hi[2]],
                [lo[0], hi[1], hi[2]],
            ];
            for (a, b, c) in faces {
                for corner in [a, b, c] {
                    vertices.extend_from_slice(&corners[corner]);
                }
            }
        }
    }
    let hull_len = (vertices.len() * 4) as u64;
    // SAFETY: the buffer is this call's; the device is alive for it.
    let Some((hull, hull_memory, hull_address, hull_map)) = host_buffer(device, hull_len) else {
        return false;
    };
    // SAFETY: the mapping is this buffer's and `hull_len` bytes long.
    unsafe {
        std::ptr::copy_nonoverlapping(vertices.as_ptr() as *const u8, hull_map, hull_len as usize);
    }
    let triangles_of = |address: vk::DeviceAddress, max_vertex: u32, opaque: bool| {
        let data = vk::AccelerationStructureGeometryTrianglesDataKHR::default()
            .vertex_format(vk::Format::R32G32B32_SFLOAT)
            .vertex_data(vk::DeviceOrHostAddressConstKHR {
                device_address: address,
            })
            .vertex_stride(12)
            .max_vertex(max_vertex)
            .index_type(vk::IndexType::NONE_KHR)
            .index_data(vk::DeviceOrHostAddressConstKHR { device_address: 0 });
        vk::AccelerationStructureGeometryKHR::default()
            .geometry_type(vk::GeometryTypeKHR::TRIANGLES)
            .flags(if opaque {
                vk::GeometryFlagsKHR::OPAQUE
            } else {
                vk::GeometryFlagsKHR::empty()
            })
            .geometry(vk::AccelerationStructureGeometryDataKHR { triangles: data })
    };
    // HULL-EXPERIMENT: `REIMS_HULL_OPAQUE` marks the hull opaque, so the traversal settles it and
    // no intersector runs: that tells a tree's answer from a call's.
    let opaque = std::env::var_os("REIMS_HULL_OPAQUE").is_some();
    let mut geometries: Vec<vk::AccelerationStructureGeometryKHR> = Vec::new();
    let mut ranges: Vec<vk::AccelerationStructureBuildRangeInfoKHR> = Vec::new();
    let mut counts: Vec<u32> = Vec::new();
    // The hull stands alone in slot zero: a candidate's geometry index stays zero, which is the
    // slot Metal's own single box geometry answers with.
    // Not opaque, unless the experiment asks it: the box's hit is the intersector's to decide,
    // never the traversal's.
    geometries.push(triangles_of(hull_address, 36 * count - 1, opaque));
    ranges.push(vk::AccelerationStructureBuildRangeInfoKHR::default().primitive_count(12 * count));
    counts.push(12 * count);
    let mut info = vk::AccelerationStructureBuildGeometryInfoKHR::default()
        .ty(vk::AccelerationStructureTypeKHR::BOTTOM_LEVEL)
        .flags(vk::BuildAccelerationStructureFlagsKHR::PREFER_FAST_TRACE)
        .mode(vk::BuildAccelerationStructureModeKHR::BUILD)
        .dst_acceleration_structure(target.handle);
    info.geometry_count = geometries.len() as u32;
    info.p_geometries = geometries.as_ptr();
    // SAFETY: the hull's mapping is this buffer's and `hull_len` bytes long.
    let seen = unsafe {
        let words = std::slice::from_raw_parts(hull_map as *const f32, 12);
        format!("{words:?}")
    };
    eprintln!(
        "RT hull: count={count} opaque={opaque} hull_len={hull_len} address={hull_address} first={seen}"
    );
    let mut sizes = vk::AccelerationStructureBuildSizesInfoKHR::default();
    // SAFETY: the device is the runtime's and alive; the geometries outlive the query.
    unsafe {
        acceleration.get_acceleration_structure_build_sizes(
            vk::AccelerationStructureBuildTypeKHR::DEVICE,
            &info,
            &counts,
            &mut sizes,
        );
    }
    eprintln!(
        "RT hull: count={count} as_size={} scratch={} target_size={}",
        sizes.acceleration_structure_size, sizes.build_scratch_size, target.size
    );
    let mut done = false;
    if sizes.acceleration_structure_size <= target.size {
        if let Some((scratch, scratch_memory, scratch_address)) =
            scratch_buffer(device, sizes.build_scratch_size.max(1))
        {
            info.scratch_data = vk::DeviceOrHostAddressKHR {
                device_address: scratch_address,
            };
            let pool_info = vk::CommandPoolCreateInfo::default()
                .queue_family_index(raw.queue_family_index)
                .flags(vk::CommandPoolCreateFlags::TRANSIENT);
            // SAFETY: the device is the runtime's and alive; the pool is this call's.
            if let Ok(pool) = unsafe { vk_device.create_command_pool(&pool_info, None) } {
                let allocate_info = vk::CommandBufferAllocateInfo::default()
                    .command_pool(pool)
                    .level(vk::CommandBufferLevel::PRIMARY)
                    .command_buffer_count(1);
                // SAFETY: the pool is this call's.
                if let Ok(mut commands) =
                    unsafe { vk_device.allocate_command_buffers(&allocate_info) }
                {
                    if commands.len() == 1 {
                        let cmd = commands.remove(0);
                        let begin = vk::CommandBufferBeginInfo::default()
                            .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
                        let fence_info = vk::FenceCreateInfo::default();
                        // SAFETY: the command buffer and the fence are this call's; every handle
                        // the build names is alive for the submit and the wait.
                        let built = unsafe {
                            if vk_device.begin_command_buffer(cmd, &begin).is_ok() {
                                acceleration.cmd_build_acceleration_structures(
                                    cmd,
                                    &[info],
                                    &[&ranges[..]],
                                );
                                let barrier = vk::MemoryBarrier::default()
                                    .src_access_mask(
                                        vk::AccessFlags::ACCELERATION_STRUCTURE_WRITE_KHR,
                                    )
                                    .dst_access_mask(
                                        vk::AccessFlags::ACCELERATION_STRUCTURE_READ_KHR
                                            | vk::AccessFlags::SHADER_READ,
                                    );
                                vk_device.cmd_pipeline_barrier(
                                    cmd,
                                    vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                                    vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR
                                        | vk::PipelineStageFlags::COMPUTE_SHADER,
                                    vk::DependencyFlags::empty(),
                                    &[barrier],
                                    &[],
                                    &[],
                                );
                                vk_device.end_command_buffer(cmd).is_ok()
                            } else {
                                false
                            }
                        };
                        if built {
                            if let Ok(fence) = unsafe { vk_device.create_fence(&fence_info, None) }
                            {
                                let submits = [vk::SubmitInfo::default()
                                    .command_buffers(std::slice::from_ref(&cmd))];
                                let queued = device.with_present_queue(|queue| {
                                    // SAFETY: the queue is the runtime's; this submission and
                                    // fence are this call's.
                                    unsafe { vk_device.queue_submit(queue, &submits, fence).is_ok() }
                                });
                                if queued
                                    && unsafe {
                                        vk_device.wait_for_fences(
                                            std::slice::from_ref(&fence),
                                            true,
                                            60_000_000_000,
                                        )
                                    }
                                    .is_ok()
                                {
                                    done = true;
                                }
                                // SAFETY: the fence is this call's.
                                unsafe { vk_device.destroy_fence(fence, None) };
                            }
                        }
                        // SAFETY: the command buffer is this call's.
                        unsafe { vk_device.free_command_buffers(pool, &[cmd]) };
                    }
                }
                // SAFETY: the pool is this call's and holds nothing else now.
                unsafe { vk_device.destroy_command_pool(pool, None) };
            }
            // SAFETY: the scratch is this call's.
            unsafe {
                vk_device.destroy_buffer(scratch, None);
                vk_device.free_memory(scratch_memory, None);
            }
        }
    }
    // SAFETY: the input buffer is this call's and no build reads it now.
    unsafe {
        vk_device.unmap_memory(hull_memory);
        vk_device.destroy_buffer(hull, None);
        vk_device.free_memory(hull_memory, None);
    }
    // A primitive structure is traversed through a wrapper, as the triangle path's build makes
    // one: without it the binding names a bottom level structure a ray query cannot start from.
    if done {
        target.install_wrapper(device);
    }
    done
}

/// RAYTRACING-HOST-EXPERIMENT: builds `target` over the `count` bounding boxes `boxes` holds,
/// `stride` bytes apart, each `MTLAxisAlignedBoundingBox`'s six floats (min x, y, z then max x, y,
/// z) — the geometry a custom intersector is invoked over. Vulkan's `AABBS` geometry is that
/// descriptor's counterpart: `VkAabbPositionsKHR` is the same six floats, so the bytes pass
/// through into a buffer the build may read. The geometry is not opaque, so a ray query returns
/// its candidates to the shader rather than dropping them.
///
/// The build runs on its own pool and fence and waits for the GPU, as `build_single_instance`
/// does, and the structure's traversal wrapper is installed after it.
pub(crate) fn build_aabbs(    device: &rt::Device,
    target: &AccelerationStructure,
    boxes: &[u8],
    stride: u32,
    count: u32,
) -> bool {
    let raw = device.raw();
    let vk_device = raw.device;
    let acceleration = ash::khr::acceleration_structure::Device::new(raw.instance, vk_device);
    // BOX-AS-TRIANGLE-EXPERIMENT: the same box as twelve triangles, to tell a broken `AABBS`
    // build apart from a broken wrapper, address, binding or ray.
    if std::env::var_os("REIMS_BOX_AS_TRIANGLES").is_some() {
        let corners = [
            [0.0f32, 0.0, 0.0],
            [1.0, 0.0, 0.0],
            [1.0, 1.0, 0.0],
            [0.0, 1.0, 0.0],
            [0.0, 0.0, 1.0],
            [1.0, 0.0, 1.0],
            [1.0, 1.0, 1.0],
            [0.0, 1.0, 1.0],
        ];
        let faces = [
            (4, 5, 6),
            (4, 6, 7),
            (0, 3, 2),
            (0, 2, 1),
            (0, 4, 7),
            (0, 7, 3),
            (1, 2, 6),
            (1, 6, 5),
            (0, 1, 5),
            (0, 5, 4),
            (3, 7, 6),
            (3, 6, 2),
        ];
        let mut vertices = Vec::new();
        for (a, b, c) in faces {
            for corner in [a, b, c] {
                vertices.extend_from_slice(&corners[corner]);
            }
        }
        let bytes: Vec<u8> = vertices
            .iter()
            .flat_map(|value| (*value).to_ne_bytes())
            .collect();
        return target.build_triangles(device, 0, 0, 0, 12, 35, 12, None, Some(&bytes));
    }
    // HULL-ROUTE: this device's `AABBS` geometry does not reach its tree, so the boxes are built
    // as their hulls by default; `REIMS_AABB_NATIVE` keeps the raw path for a device whose tree
    // does take boxes.
    if std::env::var_os("REIMS_AABB_NATIVE").is_none() {
        return build_hull_boxes(device, target, boxes, u64::from(stride), count);
    }
    // `VkAabbPositionsKHR`'s own size: the bytes one box takes are fixed.
    let size_of_box = std::mem::size_of::<vk::AabbPositionsKHR>() as u64;
    // STRIDE-EXPERIMENT: the entries land on a 16-byte stride, the alignment a driver may want
    // for AABB input, rather than the six floats' own 24.
    let entry = 32u64;
    let stride = u64::from(stride.max(size_of_box as u32));
    let needed = if count == 0 {
        0
    } else {
        entry * u64::from(count - 1) + size_of_box
    };
    if needed == 0 || boxes.len() < (u64::from(count - 1) * stride + size_of_box) as usize {
        return false;
    }
    // DEVICE-LOCAL-EXPERIMENT: the CPU writes the box bytes into a staging buffer, and the build
    // reads them from a device-local one the staging is copied into.
    let Some((staging, staging_memory, _, mapped)) = host_buffer(device, needed) else {
        return false;
    };
    let Some((buffer, memory, address)) = scratch_buffer(device, needed) else {
        // SAFETY: the staging is this call's.
        unsafe {
            vk_device.unmap_memory(staging_memory);
            vk_device.destroy_buffer(staging, None);
            vk_device.free_memory(staging_memory, None);
        }
        return false;
    };
    // The boxes arrive `stride` bytes apart. Metal's `MTLAxisAlignedBoundingBox` is two `float3`,
    // each padded to 16 bytes (min at 0, max at 16), while Vulkan's `VkAabbPositionsKHR` is the
    // six floats contiguous: the min's three and the max's three are copied across as such.
    // SAFETY: the mapping is this buffer's and `needed` bytes long, and the boxes' bytes are the
    // caller's slice of at least that length.
    unsafe {
        for i in 0..count {
            let from = boxes.as_ptr().add((u64::from(i) * stride) as usize);
            let to = mapped.add((u64::from(i) * entry) as usize);
            if stride >= 28 {
                std::ptr::copy_nonoverlapping(from, to, 12);
                std::ptr::copy_nonoverlapping(from.add(16), to.add(12), 12);
            } else {
                std::ptr::copy_nonoverlapping(from, to, size_of_box as usize);
            }
        }
        let written = std::slice::from_raw_parts(mapped as *const f32, 6);
        eprintln!("RT aabbs mapped0: {written:?}");
    }
    eprintln!(
        "RT aabbs geometry: address={} entry={} count={} source_stride={}",
        address, entry, count, stride
    );
    let data = vk::AccelerationStructureGeometryAabbsDataKHR::default()
        .data(vk::DeviceOrHostAddressConstKHR {
            device_address: address,
        })
        .stride(entry);
    let geometry = vk::AccelerationStructureGeometryKHR::default()
        .geometry_type(vk::GeometryTypeKHR::AABBS)
        // A box is not opaque: an opaque one would have its hits settled by the traversal itself,
        // and the intersector would never be handed a candidate. `REIMS_AABB_OPAQUE` marks it
        // opaque instead, so a hit without any intersector says the box reached the tree.
        .flags(if std::env::var_os("REIMS_AABB_OPAQUE").is_some() {
            vk::GeometryFlagsKHR::OPAQUE
        } else {
            vk::GeometryFlagsKHR::empty()
        })
        .geometry(vk::AccelerationStructureGeometryDataKHR { aabbs: data });
    // MIXED-EXPERIMENT: a triangle at z = 5 in the same structure as the box, so a hit at 4.5
    // says the build carried the box's geometry and the shader's box branch is what misses, while
    // no hit at all says the structure built nothing once an `AABBS` geometry joined it.
    let mixed = std::env::var_os("REIMS_AABB_MIXED").is_some();
    let mut triangle_hold = None;
    let (geometries, ranges, counts) = if mixed {
        if let Some((tri, tri_memory, tri_address, tri_map)) = host_buffer(device, 36) {
            // SAFETY: the mapping is this buffer's and 36 bytes long.
            unsafe {
                let vertices = [0.2f32, 0.2, 5.0, 0.9, 0.2, 5.0, 0.2, 0.9, 5.0];
                std::ptr::copy_nonoverlapping(
                    vertices.as_ptr() as *const u8,
                    tri_map,
                    vertices.len() * 4,
                );
            }
            triangle_hold = Some((tri, tri_memory));
            let tri_data = vk::AccelerationStructureGeometryTrianglesDataKHR::default()
                .vertex_format(vk::Format::R32G32B32_SFLOAT)
                .vertex_data(vk::DeviceOrHostAddressConstKHR {
                    device_address: tri_address,
                })
                .vertex_stride(12)
                .max_vertex(2)
                .index_type(vk::IndexType::NONE_KHR)
                .index_data(vk::DeviceOrHostAddressConstKHR { device_address: 0 });
            let tri_geometry = vk::AccelerationStructureGeometryKHR::default()
                .geometry_type(vk::GeometryTypeKHR::TRIANGLES)
                .flags(vk::GeometryFlagsKHR::OPAQUE)
                .geometry(vk::AccelerationStructureGeometryDataKHR { triangles: tri_data });
            (
                vec![geometry, tri_geometry],
                vec![
                    vk::AccelerationStructureBuildRangeInfoKHR::default().primitive_count(count),
                    vk::AccelerationStructureBuildRangeInfoKHR::default().primitive_count(1),
                ],
                vec![count, 1u32],
            )
        } else {
            (
                vec![geometry],
                vec![vk::AccelerationStructureBuildRangeInfoKHR::default().primitive_count(count)],
                vec![count],
            )
        }
    } else {
        (
            vec![geometry],
            vec![vk::AccelerationStructureBuildRangeInfoKHR::default().primitive_count(count)],
            vec![count],
        )
    };
    let mut info = vk::AccelerationStructureBuildGeometryInfoKHR::default()
        .ty(vk::AccelerationStructureTypeKHR::BOTTOM_LEVEL)
        .flags(vk::BuildAccelerationStructureFlagsKHR::PREFER_FAST_TRACE)
        .mode(vk::BuildAccelerationStructureModeKHR::BUILD)
        .dst_acceleration_structure(target.handle);
    info.geometry_count = geometries.len() as u32;
    info.p_geometries = geometries.as_ptr();
    let mut sizes = vk::AccelerationStructureBuildSizesInfoKHR::default();
    // SAFETY: the device is the runtime's and alive; the geometry above outlives the call.
    unsafe {
        acceleration.get_acceleration_structure_build_sizes(
            vk::AccelerationStructureBuildTypeKHR::DEVICE,
            &info,
            &counts,
            &mut sizes,
        );
    }
    let mut done = false;
    if sizes.acceleration_structure_size <= target.size {
        if let Some((scratch, scratch_memory, scratch_address)) =
            scratch_buffer(device, sizes.build_scratch_size.max(1))
        {
            info.scratch_data = vk::DeviceOrHostAddressKHR {
                device_address: scratch_address,
            };
            let pool_info = vk::CommandPoolCreateInfo::default()
                .queue_family_index(raw.queue_family_index)
                .flags(vk::CommandPoolCreateFlags::TRANSIENT);
            // SAFETY: the device is the runtime's and alive; the pool is this call's.
            let pool = unsafe { vk_device.create_command_pool(&pool_info, None) };
            if let Ok(pool) = pool {
                let allocate_info = vk::CommandBufferAllocateInfo::default()
                    .command_pool(pool)
                    .level(vk::CommandBufferLevel::PRIMARY)
                    .command_buffer_count(1);
                // SAFETY: the pool is this call's.
                let command = unsafe { vk_device.allocate_command_buffers(&allocate_info) };
                if let Ok(mut commands) = command {
                    if commands.len() == 1 {
                        let cmd = commands.remove(0);
                        let begin = vk::CommandBufferBeginInfo::default()
                            .flags(vk::CommandBufferUsageFlags::ONE_TIME_SUBMIT);
                        let fence_info = vk::FenceCreateInfo::default();
                        // SAFETY: the command buffer and the fence are this call's; every handle
                        // the build names is alive for the submit and the wait.
                        let built = unsafe {
                            match vk_device.begin_command_buffer(cmd, &begin) {
                                Ok(()) => {
                                    // The address the build reads from is the buffer's own rounded
                                    // up for alignment, so the copy lands at that offset rather
                                    // than at zero.
                                    let base_info =
                                        vk::BufferDeviceAddressInfo::default().buffer(buffer);
                                    let base = unsafe {
                                        vk_device.get_buffer_device_address(&base_info)
                                    };
                                    let destination = address.saturating_sub(base);
                                    // The boxes were written by the host above into the staging
                                    // buffer: this copy lands them where the build reads them.
                                    vk_device.cmd_copy_buffer(
                                        cmd,
                                        staging,
                                        buffer,
                                        &[vk::BufferCopy::default()
                                            .src_offset(0)
                                            .dst_offset(destination)
                                            .size(needed)],
                                    );
                                    // The copy's write must be visible to the build's read.
                                    let host_barrier = vk::MemoryBarrier::default()
                                        .src_access_mask(vk::AccessFlags::TRANSFER_WRITE)
                                        .dst_access_mask(
                                            vk::AccessFlags::ACCELERATION_STRUCTURE_READ_KHR
                                                | vk::AccessFlags::SHADER_READ,
                                        );
                                    vk_device.cmd_pipeline_barrier(
                                        cmd,
                                        vk::PipelineStageFlags::TRANSFER,
                                        vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                                        vk::DependencyFlags::empty(),
                                        &[host_barrier],
                                        &[],
                                        &[],
                                    );
                                    acceleration.cmd_build_acceleration_structures(
                                        cmd,
                                        &[info],
                                        &[&ranges[..]],
                                    );
                                    let barrier = vk::MemoryBarrier::default()
                                        .src_access_mask(
                                            vk::AccessFlags::ACCELERATION_STRUCTURE_WRITE_KHR,
                                        )
                                        .dst_access_mask(
                                            vk::AccessFlags::ACCELERATION_STRUCTURE_READ_KHR
                                                | vk::AccessFlags::SHADER_READ,
                                        );
                                    vk_device.cmd_pipeline_barrier(
                                        cmd,
                                        vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR,
                                        vk::PipelineStageFlags::ACCELERATION_STRUCTURE_BUILD_KHR
                                            | vk::PipelineStageFlags::COMPUTE_SHADER,
                                        vk::DependencyFlags::empty(),
                                        &[barrier],
                                        &[],
                                        &[],
                                    );
                                    vk_device.end_command_buffer(cmd).is_ok()
                                }
                                Err(_) => false,
                            }
                        };
                        if built {
                            if let Ok(fence) = unsafe { vk_device.create_fence(&fence_info, None) } {
                                let submits = [vk::SubmitInfo::default()
                                    .command_buffers(std::slice::from_ref(&cmd))];
                                let queued = device.with_present_queue(|queue| {
                                    // SAFETY: the queue is the runtime's, and its submission here
                                    // runs in order with the runtime's on it.
                                    unsafe { vk_device.queue_submit(queue, &submits, fence) }
                                });
                                if queued.is_ok() {
                                    done = unsafe {
                                        vk_device
                                            .wait_for_fences(&[fence], true, u64::MAX)
                                            .is_ok()
                                    };
                                }
                                // The wrapper is traversed by a later submission: waiting the
                                // device out settles every write of the build before it reads.
                                unsafe {
                                    let _ = vk_device.device_wait_idle();
                                    vk_device.destroy_fence(fence, None);
                                }
                            }
                        }
                    }
                }
                // SAFETY: the fence waited the command buffer's end.
                unsafe { vk_device.destroy_command_pool(pool, None) };
            }
            // SAFETY: the fence waited the build's end, so nothing reads the scratch.
            unsafe {
                vk_device.destroy_buffer(scratch, None);
                vk_device.free_memory(scratch_memory, None);
            }
        }
    }
    // SAFETY: the fence waited the build's end, so nothing reads the boxes or the staging.
    unsafe {
        vk_device.destroy_buffer(buffer, None);
        vk_device.free_memory(memory, None);
        vk_device.unmap_memory(staging_memory);
        vk_device.destroy_buffer(staging, None);
        vk_device.free_memory(staging_memory, None);
        if let Some((tri, tri_memory)) = triangle_hold {
            vk_device.unmap_memory(tri_memory);
            vk_device.destroy_buffer(tri, None);
            vk_device.free_memory(tri_memory, None);
        }
    }
    // RAYTRACING-HOST-EXPERIMENT: the wrapper a primitive structure is traversed through is built
    // over it now, while the device is idle and the structure's bytes are its build's.
    if done {
        eprintln!(
            "RT as addr: blas={} size={} target={:?}",
            target.gpu_address(),
            target.size(),
            target.raw()
        );
        // DUMP-EXPERIMENT: the structure's own bytes, to see whether the build landed the boxes.
        dump_structure(device, target.raw(), "blas");
        // The wrapper's build took the structure's bounds as they stood before this one, so it
        // is rebuilt here over what the build wrote.
        target.drop_wrapper(device);
        target.install_wrapper(device);
        // The wrapper is the structure the shader traverses; it must hold an instance, so its
        // dump is the same dump's own control.
        if let Some(wrapper) = target.wrapper_handle() {
            dump_structure(device, wrapper, "tlas");
        }
    }
    {
        let offsets = [0usize, 4, 8, 16, 20, 24];
        let first: [f32; 6] = if boxes.len() >= 28 {
            let mut v = [0f32; 6];
            for (i, slot) in v.iter_mut().enumerate() {
                let o = offsets[i];
                *slot = f32::from_ne_bytes([
                    boxes[o],
                    boxes[o + 1],
                    boxes[o + 2],
                    boxes[o + 3],
                ]);
            }
            v
        } else {
            [0f32; 6]
        };
        eprintln!("RT aabbs box0: {first:?}");
    }
    eprintln!(
        "RT aabbs: count={} stride={} boxes_len={} target_size={} as_size={} scratch={} done={}",
        count,
        stride,
        boxes.len(),
        target.size,
        sizes.acceleration_structure_size,
        sizes.build_scratch_size,
        done
    );
    done
}