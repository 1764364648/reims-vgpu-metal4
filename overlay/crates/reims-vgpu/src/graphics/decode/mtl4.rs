//! The Metal 4 group's decoder (`tag >> 12 == `[`RGFX_OP_GROUP_MTL4`]): the three calls a Metal 3
//! op stream cannot carry — an allocator's reset, an argument table's device address, and a
//! timeline's value — read off the wire and answered with Metal 4's meaning rather than a classic
//! selector's forwarding.
//!
//! This module reads the bodies and nothing else: [`decode_op`] hands the walk one [`Mtl4Op`] per
//! op, and the walk carries it out where it stands in the stream (an allocator's reset between
//! command buffers, a timeline's wait and signal at the submit, an argument table at the open
//! encoder's stage). A body that is not exactly its struct's length is malformed, as any op's is.
//!
//! [`RGFX_OP_GROUP_MTL4`]: reims_vgpu_graphics::ops::RGFX_OP_GROUP_MTL4

use reims_vgpu_graphics::ops::mtl4::{
    RGFX_MTL4_BIND_BUFFER, RGFX_MTL4_BIND_SAMPLER, RGFX_MTL4_BIND_TEXTURE, RGFX_MTL4_STAGE_COMPUTE,
    RGFX_MTL4_STAGE_RENDER, RGFX_OP_MTL4_ALLOCATOR_RESET, RGFX_OP_MTL4_COMMAND_BUFFER_BEGIN,
    RGFX_OP_MTL4_COMMAND_BUFFER_END, RGFX_OP_MTL4_SET_ARGUMENT_TABLE, RGFX_OP_MTL4_TIMELINE_SIGNAL,
    RGFX_OP_MTL4_TIMELINE_WAIT, RgfxOpMtl4AllocatorReset, RgfxOpMtl4CommandBuffer,
    RgfxOpMtl4SetArgumentTable, RgfxOpMtl4Timeline,
};

/// One Metal 4 op, decoded: the guest's call with its object references left as the ids the
/// stream carries (0 is nil, as everywhere else on the wire).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Mtl4Op {
    /// `-[MTL4CommandAllocator reset]`: the allocator's earlier generations are dead, and its
    /// next one is `generation`.
    AllocatorReset { allocator: u64, generation: u64 },
    /// `setArgumentTable:` at `stage` ([`RGFX_MTL4_STAGE_COMPUTE`] or [`RGFX_MTL4_STAGE_RENDER`]):
    /// a slot of the table, `kind` naming what it binds ([`RGFX_MTL4_BIND_BUFFER`],
    /// [`RGFX_MTL4_BIND_TEXTURE`], [`RGFX_MTL4_BIND_SAMPLER`]) at `index`, `resource` the id the
    /// host numbered it with, and `offset`/`length` a buffer's range — except on a render
    /// encoder's table, where the slot names no range and `length` is its `MTLRenderStages` mask.
    SetArgumentTable {
        table: u64,
        stage: Mtl4Stage,
        kind: Mtl4Bind,
        index: u64,
        resource: u64,
        offset: u64,
        length: u64,
    },
    /// The submit waits until the timeline reaches `value`.
    TimelineWait { semaphore: u64, value: u64 },
    /// The submit signals the timeline at `value`.
    TimelineSignal { semaphore: u64, value: u64 },
    /// `beginCommandBufferWithAllocator:`: the buffer's commands allocate from `allocator` at
    /// `generation`. A generation an allocator's later reset passed is dead, and the host refuses
    /// the buffer where it begins ([`Mtl4Op::CommandBufferEnd`] closes it).
    CommandBufferBegin { allocator: u64, generation: u64 },
    /// `endCommandBuffer`: the buffer's commands are all written, under the allocator generation
    /// it began with.
    CommandBufferEnd { allocator: u64, generation: u64 },
}

/// Which encoder an argument table binds to.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Mtl4Stage {
    Compute,
    Render,
}

/// What an argument table's slot binds.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Mtl4Bind {
    Buffer,
    Texture,
    Sampler,
}

/// The op `tag` with the body `body`, or `None` where the body is not that op's struct — a length
/// that is not its `size_of`, or a `stage` no tag names.
pub(super) fn decode_op(tag: u16, body: &[u8]) -> Option<Mtl4Op> {
    match tag {
        RGFX_OP_MTL4_ALLOCATOR_RESET => {
            let op = read::<RgfxOpMtl4AllocatorReset>(body)?;
            Some(Mtl4Op::AllocatorReset {
                allocator: op.allocator_obj_id,
                generation: op.generation,
            })
        }
        RGFX_OP_MTL4_SET_ARGUMENT_TABLE => {
            let op = read::<RgfxOpMtl4SetArgumentTable>(body)?;
            let stage = match op.stage {
                RGFX_MTL4_STAGE_COMPUTE => Mtl4Stage::Compute,
                RGFX_MTL4_STAGE_RENDER => Mtl4Stage::Render,
                _ => return None,
            };
            let kind = match op.kind {
                RGFX_MTL4_BIND_BUFFER => Mtl4Bind::Buffer,
                RGFX_MTL4_BIND_TEXTURE => Mtl4Bind::Texture,
                RGFX_MTL4_BIND_SAMPLER => Mtl4Bind::Sampler,
                _ => return None,
            };
            Some(Mtl4Op::SetArgumentTable {
                table: op.table_obj_id,
                stage,
                kind,
                index: op.index,
                resource: op.resource_id,
                offset: op.offset,
                length: op.length,
            })
        }
        RGFX_OP_MTL4_TIMELINE_WAIT => {
            let op = read::<RgfxOpMtl4Timeline>(body)?;
            Some(Mtl4Op::TimelineWait {
                semaphore: op.semaphore_obj_id,
                value: op.value,
            })
        }
        RGFX_OP_MTL4_TIMELINE_SIGNAL => {
            let op = read::<RgfxOpMtl4Timeline>(body)?;
            Some(Mtl4Op::TimelineSignal {
                semaphore: op.semaphore_obj_id,
                value: op.value,
            })
        }
        RGFX_OP_MTL4_COMMAND_BUFFER_BEGIN => {
            let op = read::<RgfxOpMtl4CommandBuffer>(body)?;
            Some(Mtl4Op::CommandBufferBegin {
                allocator: op.allocator_obj_id,
                generation: op.generation,
            })
        }
        RGFX_OP_MTL4_COMMAND_BUFFER_END => {
            let op = read::<RgfxOpMtl4CommandBuffer>(body)?;
            Some(Mtl4Op::CommandBufferEnd {
                allocator: op.allocator_obj_id,
                generation: op.generation,
            })
        }
        _ => None,
    }
}

/// The tag the walk reads `tag` as. A Metal 4 timeline op is a shared event's signal or wait with a
/// value — the same body, the same two `u64`s — so it walks as that event op
/// ([`RGFX_OP_SIGNAL_EVENT`] or [`RGFX_OP_WAIT_EVENT`]), and every reader of the stream (the walk,
/// `take`'s facts, `Glance`, the event scan) sees one op shape for the two. The other Metal 4 ops
/// have no classic twin and keep their own tags.
///
/// [`RGFX_OP_SIGNAL_EVENT`]: reims_vgpu_graphics::ops::RGFX_OP_SIGNAL_EVENT
/// [`RGFX_OP_WAIT_EVENT`]: reims_vgpu_graphics::ops::RGFX_OP_WAIT_EVENT
pub(super) fn canonical(tag: u16) -> u16 {
    match tag {
        RGFX_OP_MTL4_TIMELINE_WAIT => reims_vgpu_graphics::ops::RGFX_OP_WAIT_EVENT,
        RGFX_OP_MTL4_TIMELINE_SIGNAL => reims_vgpu_graphics::ops::RGFX_OP_SIGNAL_EVENT,
        _ => tag,
    }
}

/// The body's struct, where the body is exactly its length.
fn read<T: zerocopy::FromBytes + zerocopy::IntoBytes + zerocopy::Immutable>(body: &[u8]) -> Option<T> {
    if body.len() != size_of::<T>() {
        return None;
    }
    T::read_from_bytes(body).ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use zerocopy::IntoBytes;

    /// An allocator's reset decodes to its allocator and generation.
    #[test]
    fn allocator_reset_round_trips() {
        let op = RgfxOpMtl4AllocatorReset {
            allocator_obj_id: 0x1234,
            generation: 7,
        };
        assert_eq!(
            decode_op(RGFX_OP_MTL4_ALLOCATOR_RESET, op.as_bytes()),
            Some(Mtl4Op::AllocatorReset {
                allocator: 0x1234,
                generation: 7
            })
        );
    }

    /// An argument table's slot decodes its stage, kind, index and resource, and a stage or a
    /// kind no tag names is malformed.
    #[test]
    fn argument_table_slots() {
        let mut op = RgfxOpMtl4SetArgumentTable {
            table_obj_id: 9,
            stage: RGFX_MTL4_STAGE_RENDER,
            kind: RGFX_MTL4_BIND_BUFFER,
            index: 3,
            resource_id: 0x1234,
            offset: 512,
            length: 4096,
        };
        assert_eq!(
            decode_op(RGFX_OP_MTL4_SET_ARGUMENT_TABLE, op.as_bytes()),
            Some(Mtl4Op::SetArgumentTable {
                table: 9,
                stage: Mtl4Stage::Render,
                kind: Mtl4Bind::Buffer,
                index: 3,
                resource: 0x1234,
                offset: 512,
                length: 4096
            })
        );
        op.kind = RGFX_MTL4_BIND_TEXTURE;
        assert!(matches!(
            decode_op(RGFX_OP_MTL4_SET_ARGUMENT_TABLE, op.as_bytes()),
            Some(Mtl4Op::SetArgumentTable {
                kind: Mtl4Bind::Texture,
                ..
            })
        ));
        op.kind = 9;
        assert_eq!(decode_op(RGFX_OP_MTL4_SET_ARGUMENT_TABLE, op.as_bytes()), None);
        op.kind = RGFX_MTL4_BIND_SAMPLER;
        op.stage = 2;
        assert_eq!(decode_op(RGFX_OP_MTL4_SET_ARGUMENT_TABLE, op.as_bytes()), None);
    }

    /// A timeline wait and a signal decode apart, and a body of the wrong length is malformed.
    #[test]
    fn timeline_values_and_lengths() {
        let op = RgfxOpMtl4Timeline {
            semaphore_obj_id: 3,
            value: 42,
        };
        assert_eq!(
            decode_op(RGFX_OP_MTL4_TIMELINE_WAIT, op.as_bytes()),
            Some(Mtl4Op::TimelineWait {
                semaphore: 3,
                value: 42
            })
        );
        assert_eq!(
            decode_op(RGFX_OP_MTL4_TIMELINE_SIGNAL, op.as_bytes()),
            Some(Mtl4Op::TimelineSignal {
                semaphore: 3,
                value: 42
            })
        );
        assert_eq!(decode_op(RGFX_OP_MTL4_TIMELINE_SIGNAL, &op.as_bytes()[..8]), None);
    }

    /// An op of another group is not this module's.
    #[test]
    fn other_groups_are_not_mtl4() {
        assert_eq!(decode_op(0x2000, &[]), None);
    }

    /// A timeline op reads as its event, and the group's other ops keep their own tags.
    #[test]
    fn timeline_ops_read_as_their_event() {
        assert_eq!(
            canonical(RGFX_OP_MTL4_TIMELINE_WAIT),
            reims_vgpu_graphics::ops::RGFX_OP_WAIT_EVENT
        );
        assert_eq!(
            canonical(RGFX_OP_MTL4_TIMELINE_SIGNAL),
            reims_vgpu_graphics::ops::RGFX_OP_SIGNAL_EVENT
        );
        assert_eq!(
            canonical(RGFX_OP_MTL4_ALLOCATOR_RESET),
            RGFX_OP_MTL4_ALLOCATOR_RESET
        );
        assert_eq!(
            canonical(RGFX_OP_MTL4_SET_ARGUMENT_TABLE),
            RGFX_OP_MTL4_SET_ARGUMENT_TABLE
        );
        assert_eq!(canonical(0x2000), 0x2000);
    }
}
