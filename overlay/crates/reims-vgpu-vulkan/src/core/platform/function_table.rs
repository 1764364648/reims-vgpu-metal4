//! Platform trait `VisibleFunctionTable`: the `MTLVisibleFunctionTable` selectors core sends.
//! A compute pipeline state gives the handles of the functions it links and makes the tables
//! (`ComputePipeline::function_handle`, `ComputePipeline::new_visible_function_table`), and a
//! compute encoder binds a table at a buffer index (`ComputeCmd::SetVisibleFunctionTable`).
//! `id<MTLFunctionHandle>` has no selector core sends, so `Platform::FunctionHandle` is bounded by
//! `Handle` alone.

use super::types::NsRange;
use super::{Handle, Platform};
use crate::core::raise::RaiseResult;

/// `id<MTLVisibleFunctionTable>`.
pub trait VisibleFunctionTable<P: Platform>: Handle {
    /// sel: gpuResourceID
    /// `MTLResourceID._impl`: what an argument buffer holds of the table.
    fn gpu_resource_id(&self) -> u64;
    /// sel: allocatedSize
    fn allocated_size(&self) -> u64;
    /// sel: resourceOptions
    fn resource_options(&self) -> u64;
    /// sel: setFunctions:withRange:
    /// Entry `range.location + i` calls `functions[i]`, or is null (`None`); `functions`' length is
    /// `range.length`. A range past the table's size, or a handle of another pipeline state where
    /// the platform has no answer of Metal's, is the platform's refusal (a raise, or a refusal it
    /// counts), and sets none of them.
    fn set_functions(
        &self,
        functions: &[Option<&P::FunctionHandle>],
        range: NsRange,
    ) -> RaiseResult<()>;
    /// sel: setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:
    /// sel: setOpaqueTriangleIntersectionFunctionWithSignature:withRange:
    /// Entry `range.location + i` is Metal's opaque triangle intersection function: the traversal
    /// finds a triangle's hit itself, and the entry accepts the candidate as it stands (the
    /// reserved word no handle has). An intersection function table holds entries as a visible
    /// table does, so a range past the table's size is the platform's refusal (a raise, or a
    /// refusal it counts), and sets none of them.
    fn set_opaque_triangles(&self, range: NsRange) -> RaiseResult<()>;
    /// sel: setBuffer:offset:atIndex:
    /// The intersection functions of every entry read their own argument buffer `index` at byte
    /// `offset` of `buffer` (`None` for nil, which unbinds the index). Metal's intersection
    /// function table carries these bindings beside its entries, so the binding is the table's,
    /// not an entry's: the function an entry calls reads it as its `[[buffer(index)]]` argument.
    /// The platform keeps it for the dispatch that binds the table, where the functions read the
    /// buffer's device address.
    fn set_argument_buffer(
        &self,
        index: u64,
        buffer: Option<&P::Buffer>,
        offset: u64,
    ) -> RaiseResult<()>;
    /// The binding `set_argument_buffer` made at `index`: the buffer's device address, the byte
    /// offset and the buffer's length; `None` where the index is unbound.
    fn argument_buffer(&self, index: u64) -> Option<(u64, u64, u64)>;
}
