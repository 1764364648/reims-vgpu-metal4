//! The Metal 4 ops (`tag >> 12 == `[`RGFX_OP_GROUP_MTL4`](super::RGFX_OP_GROUP_MTL4)): the one
//! group whose ops say what a Metal 4 call means, rather than what a Metal 3 selector does. A
//! guest that took [`RGFX_FEATURE_MTL4`](crate::wire::RGFX_FEATURE_MTL4) writes them; a host that
//! offered it decodes them here and answers with the Metal 4 semantics itself (docs,
//! "Metal 4: the ops the classics cannot carry").
//!
//! **Why a group of its own.** Three things a Metal 4 command stream carries have no field in the
//! Metal 3 vocabulary the other groups speak, so forwarding them as classics cannot express them
//! at all: an allocator's lifetime is the guest's to name rather than the command buffer's to
//! imply, an argument table is one device address the GPU reads rather than a run of slot
//! bindings the host resolves, and a timeline signal names a value rather than an event the host
//! counts. The facade in `guest/bundle/src/RgfxMTL4.mm` translates an app's Metal 4 calls into
//! the classic selectors today; a host that offers this group lets the facade send these instead,
//! and the host can give the call the meaning Metal 4 gives it:
//!
//! | op | Metal 4 call | what the host does that the classic forwarding cannot |
//! |---|---|---|
//! | [`RGFX_OP_MTL4_ALLOCATOR_RESET`] | `-[MTL4CommandAllocator reset]` | resets the `VkCommandPool` behind the allocator and reuses its command buffers, instead of letting each command buffer make and drop its own |
//! | [`RGFX_OP_MTL4_SET_ARGUMENT_TABLE`] | `setArgumentTable:` | makes the table's slots the encoder's bindings in one act, each slot naming the resource the host numbered (the table's device address is the guest's own and never ours) |
//! | [`RGFX_OP_MTL4_TIMELINE_WAIT`] / [`RGFX_OP_MTL4_TIMELINE_SIGNAL`] | a `MTL4CommitOptions` timeline signal or wait | submits with a `VkSemaphore` of `VK_SEMAPHORE_TYPE_TIMELINE` at `value`, so two queues advance each other by value instead of by an event the host polls |
//!
//! **Ordering.** A timeline wait stands where the submit's wait must stand (a host submits the
//! buffer once every named wait has been reached, as it does for
//! [`RGFX_OP_WAIT_EVENT`](super::RGFX_OP_WAIT_EVENT)); a signal stands where the submit's signal
//! does, and the value is posted to the guest as
//! [`RgfxEventSignalled`](crate::wire::RgfxEventSignalled) does for a shared event. An allocator
//! reset stands between command buffers, never inside one: the host carries it out once the
//! command buffers the allocator's earlier generations named have completed.
//!
//! The three op bodies are all-integer and hold `u64`s only, so they follow [`crate::wire`]'s
//! layout rules (a `u64` at a multiple of 8, `size_of` a multiple of 8) and cbindgen writes them
//! into `include/reims_graphics_wire.h` with the rest.

use zerocopy::{FromBytes, Immutable, IntoBytes, KnownLayout};

// The op tags, in the Metal 4 group's `0x5xxx` range.

/// Op `ALLOCATOR_RESET` ([`RgfxOpMtl4AllocatorReset`]): `-[MTL4CommandAllocator reset]`, between
/// command buffers. The host resets the command pool behind `allocator_obj_id` once every command
/// buffer that allocated from its earlier generations has completed, and the allocator's next
/// generation starts at `generation`.
pub const RGFX_OP_MTL4_ALLOCATOR_RESET: u16 = 0x5001;
/// Op `SET_ARGUMENT_TABLE` ([`RgfxOpMtl4SetArgumentTable`]): `setArgumentTable:` (compute or
/// render, as `stage` names), one op per slot the table holds, each naming the resource the host
/// numbered — the table's own device address is the guest's and means nothing to the host.
pub const RGFX_OP_MTL4_SET_ARGUMENT_TABLE: u16 = 0x5002;
/// Op `TIMELINE_WAIT` ([`RgfxOpMtl4Timeline`]): the submit waits until the timeline semaphore
/// reaches `value`, before any of this command buffer's work runs.
pub const RGFX_OP_MTL4_TIMELINE_WAIT: u16 = 0x5003;
/// Op `TIMELINE_SIGNAL` ([`RgfxOpMtl4Timeline`]): the submit signals the timeline semaphore at
/// `value` once this command buffer's work has completed.
pub const RGFX_OP_MTL4_TIMELINE_SIGNAL: u16 = 0x5004;
/// Op `COMMAND_BUFFER_BEGIN` ([`RgfxOpMtl4CommandBuffer`]): `-[MTL4CommandBuffer
/// beginCommandBufferWithAllocator:]` — the buffer's commands allocate from the allocator at
/// `generation`, so the host may refuse a buffer whose generation an allocator's later reset
/// killed, rather than running its commands as if it still stood.
pub const RGFX_OP_MTL4_COMMAND_BUFFER_BEGIN: u16 = 0x5005;
/// Op `COMMAND_BUFFER_END` ([`RgfxOpMtl4CommandBuffer`]): `-[MTL4CommandBuffer endCommandBuffer]` —
/// the buffer's commands are all written, under the allocator generation it began with.
pub const RGFX_OP_MTL4_COMMAND_BUFFER_END: u16 = 0x5006;

/// [`RgfxOpMtl4SetArgumentTable::stage`]: a compute encoder's argument table.
pub const RGFX_MTL4_STAGE_COMPUTE: u64 = 0;
/// [`RgfxOpMtl4SetArgumentTable::stage`]: a render encoder's argument table.
pub const RGFX_MTL4_STAGE_RENDER: u64 = 1;

/// [`RgfxOpMtl4SetArgumentTable::kind`]: the slot names a buffer, at `offset`, `length` bytes.
pub const RGFX_MTL4_BIND_BUFFER: u64 = 0;
/// [`RgfxOpMtl4SetArgumentTable::kind`]: the slot names a texture.
pub const RGFX_MTL4_BIND_TEXTURE: u64 = 1;
/// [`RgfxOpMtl4SetArgumentTable::kind`]: the slot names a sampler state.
pub const RGFX_MTL4_BIND_SAMPLER: u64 = 2;

/// `-[MTL4CommandAllocator reset]`: the objects allocated from the allocator's earlier
/// generations are dead as the host reads this, and the pool behind it may be reused.
#[repr(C)]
#[derive(
    Clone, Copy, Debug, Default, PartialEq, Eq, FromBytes, IntoBytes, Immutable, KnownLayout,
)]
pub struct RgfxOpMtl4AllocatorReset {
    /// The allocator (`id<MTL4CommandAllocator>`).
    pub allocator_obj_id: u64,
    /// The generation the allocator's next allocations belong to. The host keeps it to tell an
    /// allocator's buffers apart from those of the generation it replaces.
    pub generation: u64,
}

/// `setArgumentTable:` — one slot of a table, as a binding the host resolves: the table's device
/// address has no meaning on our side of the wire (no GPU address of ours ever backed the guest's
/// table), so a table's contents travel as the slots that filled it, each naming the resource the
/// host numbered (`resource_id`, as an argument buffer's words name them).
#[repr(C)]
#[derive(
    Clone, Copy, Debug, Default, PartialEq, Eq, FromBytes, IntoBytes, Immutable, KnownLayout,
)]
pub struct RgfxOpMtl4SetArgumentTable {
    /// The argument table (`id<MTL4ArgumentTable>`).
    pub table_obj_id: u64,
    /// [`RGFX_MTL4_STAGE_COMPUTE`] or [`RGFX_MTL4_STAGE_RENDER`]: which encoder the table binds to.
    pub stage: u64,
    /// [`RGFX_MTL4_BIND_BUFFER`], [`RGFX_MTL4_BIND_TEXTURE`] or [`RGFX_MTL4_BIND_SAMPLER`].
    pub kind: u64,
    /// The slot's index in the table.
    pub index: u64,
    /// The resource the slot names, by the id the host numbered it with (0 is nil); a buffer's
    /// binding also carries `offset` and `length`.
    pub resource_id: u64,
    /// A buffer binding's first byte.
    pub offset: u64,
    /// A buffer binding's length in bytes; 0 for a texture's or a sampler's slot.
    pub length: u64,
}

/// A timeline semaphore's value, for a submit's wait or its signal.
#[repr(C)]
#[derive(
    Clone, Copy, Debug, Default, PartialEq, Eq, FromBytes, IntoBytes, Immutable, KnownLayout,
)]
pub struct RgfxOpMtl4Timeline {
    /// The timeline semaphore (`id<MTLSharedEvent>`).
    pub semaphore_obj_id: u64,
    /// The value the submit waits for, or signals.
    pub value: u64,
}

/// `-[MTL4CommandBuffer beginCommandBufferWithAllocator:]` and `endCommandBuffer`: the allocator
/// the buffer's commands allocate from, at the generation that allocator is at. The buffer's own
/// identity is the stream header's `cb_obj_id`, as a classic command buffer's is.
#[repr(C)]
#[derive(
    Clone, Copy, Debug, Default, PartialEq, Eq, FromBytes, IntoBytes, Immutable, KnownLayout,
)]
pub struct RgfxOpMtl4CommandBuffer {
    /// The allocator (`id<MTL4CommandAllocator>`) the buffer allocates from.
    pub allocator_obj_id: u64,
    /// The generation the allocator was at when the buffer began: a buffer whose generation an
    /// allocator's later reset passed is dead, and the host faults it where it begins.
    pub generation: u64,
    /// Reserved for the begin's options (`MTL4CommandBufferOptions`); 0 today.
    pub flags: u64,
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every op tag lands in the Metal 4 group, and every body keeps the wire's 8-byte layout.
    #[test]
    fn tags_and_layouts() {
        for tag in [
            RGFX_OP_MTL4_ALLOCATOR_RESET,
            RGFX_OP_MTL4_SET_ARGUMENT_TABLE,
            RGFX_OP_MTL4_TIMELINE_WAIT,
            RGFX_OP_MTL4_TIMELINE_SIGNAL,
            RGFX_OP_MTL4_COMMAND_BUFFER_BEGIN,
            RGFX_OP_MTL4_COMMAND_BUFFER_END,
        ] {
            assert!(super::super::op_group(tag) == super::super::RGFX_OP_GROUP_MTL4);
        }
        assert_eq!(core::mem::size_of::<RgfxOpMtl4AllocatorReset>() % 8, 0);
        assert_eq!(core::mem::size_of::<RgfxOpMtl4SetArgumentTable>() % 8, 0);
        assert_eq!(core::mem::size_of::<RgfxOpMtl4Timeline>() % 8, 0);
        assert_eq!(core::mem::size_of::<RgfxOpMtl4CommandBuffer>() % 8, 0);
    }
}
