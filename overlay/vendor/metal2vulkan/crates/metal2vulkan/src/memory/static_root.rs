//! The walking skeleton's entry into the memory model, kept as the stable path the skeleton's
//! callers import.
//!
//! Its analysis was replaced by the provenance lattice ([`super::plan::analyze_memory`],
//! re-exported here with [`MemoryPlan`]) and its word view and leaf store by the descriptor views
//! ([`super::views`]), leaf accesses ([`super::leaf`]), and containment encodings
//! ([`super::contain`]). What remains is the stage of an entry.

#[cfg(test)]
pub use super::plan::analyze_memory;
pub use super::plan::MemoryPlan;

use crate::air::Entry;
use crate::error::Error;
use crate::pipeline::sym::Stage;

/// The pipeline stage of an AIR entry point. An intersection function has none as an entry point
/// (it is no entry), but its plan is a unit of its own, so [`Stage::Intersection`] names it rather
/// than another stage's memory model.
pub fn stage_of(e: &Entry) -> Result<Stage, Error> {
    Ok(match e.ep.stage {
        crate::air::abi::Stage::Kernel { .. } => Stage::Kernel,
        crate::air::abi::Stage::Vertex { .. } => Stage::Vertex,
        crate::air::abi::Stage::Fragment { .. } => Stage::Fragment,
        crate::air::abi::Stage::Object { .. } => Stage::Object,
        crate::air::abi::Stage::Mesh { .. } => Stage::Mesh,
        // A function an intersection table holds: planned as its own unit, emitted into the module
        // of the shader whose query calls it.
        crate::air::abi::Stage::Intersection => Stage::Intersection,
    })
}
