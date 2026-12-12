//! Which intersection function a table entry reaches: the choice a dispatch would make.
//!
//! Metal's `intersect()` is an intrinsic: the AIR body holds the call to it, not a call to any
//! function, so [`super::devirt`] has nothing to rewrite. A pipeline that binds a custom intersector
//! therefore needs the dispatch synthesized: read the table entry's word, pick the function the
//! word names, call it with the query's ray, and keep its answer.
//!
//! This module holds the part of that which is plain data: which exported intersection function a
//! linked table can reach, and the word that reaches it. The refusal and the emission are separate
//! steps, so the choice is decided and tested here before any instruction is built.
//!
//! The policy is deliberately narrow, and each limit is a Metal shape this translator does not
//! translate yet:
//!
//! * the function must accept bounding-box candidates ([`IntersectionKind::BoundingBox`]): a curve
//!   intersector needs the curve's control points, which an opaque AABB candidate does not carry;
//! * it must take exactly the five intersection parameters (`origin`, `direction`, `min_distance`,
//!   `max_distance`, `primitive_id`) and no buffer of its own: the table's `setBuffer:offset:atIndex:`
//!   bindings are not on the wire yet, so a function that reads one would read nothing;
//! * it must be the module's only such function: two would need the entry's word to be matched
//!   per call site, which the plan cannot know before the table is filled at run time.

use crate::abi::{IntersectionFunction, IntersectionKind};
use crate::ir::FuncId;

/// The five parameters of an intersection function's type before its own arguments.
const INTERSECTION_PARAMS: u32 = 5;

/// One function a visible-function table can hold: the word a table entry holds for it and the
/// function that word calls. The caller takes these from the entry's linked functions
/// (`LinkedName::handle`, `LinkedName::resolves_references`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Link {
    /// The function's Metal name.
    pub name: Box<[u8]>,
    /// The word of a table entry that holds it (the translator's `FunctionHandle`).
    pub word: u32,
    /// The function a call through that word calls, in the entry's module.
    pub def: FuncId,
}

/// The function a dispatch would call, and the word that selects it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Target {
    /// The word a table entry holds to select `def`.
    pub word: u32,
    /// The intersection function a dispatch calls.
    pub def: FuncId,
    /// The function's metadata: the shape its parameters have, which the call's signature and its
    /// answer's layout come from (`EntryPoint::intersection`).
    pub function: IntersectionFunction,
}

/// The one intersection function a table can reach, or `None` when a dispatch cannot be built: none
/// of the ABI's intersection functions (`AirAbi::intersection_functions`) is a bounding-box intersector
/// of the plain five-parameter shape, or more than one is.
///
/// `functions` are the intersection functions the entry's modules export ([`AirAbi::intersection_functions`]
/// of each), each carrying the name a table holds it under; `links` is the entry's linked functions
/// that a table can hold.
pub fn plan(functions: &[IntersectionFunction], links: &[Link]) -> Option<Target> {
    let mut chosen: Option<Target> = None;
    for function in functions {
        if function.kind != IntersectionKind::BoundingBox {
            continue;
        }
        if function.params != INTERSECTION_PARAMS {
            continue;
        }
        let Some(link) = links.iter().find(|l| l.name == function.name) else {
            continue;
        };
        if chosen.is_some() {
            // Two reachable bounding-box intersectors: the word decides which one is called, and
            // the plan cannot know the word before the table is filled.
            return None;
        }
        chosen = Some(Target {
            word: link.word,
            def: link.def,
            function: function.clone(),
        });
    }
    chosen
}

#[cfg(test)]
mod tests {
    use super::*;

    fn function(name: &str, func: u32, kind: IntersectionKind, params: u32) -> IntersectionFunction {
        IntersectionFunction {
            func: FuncId::new(func),
            name: name.as_bytes().into(),
            kind,
            params,
            params_roles: Vec::new(),
            result: crate::abi::IntersectionResult {
                accept: true,
                distance: true,
            },
        }
    }

    fn link(name: &str, word: u32, def: u32) -> Link {
        Link {
            name: name.as_bytes().into(),
            word,
            def: FuncId::new(def),
        }
    }

    /// One bounding-box intersector of the plain shape is chosen, with its table word.
    #[test]
    fn chooses_the_bounding_box_intersector() {
        let decl = function("box_isect", 3, IntersectionKind::BoundingBox, 5);
        let functions = [decl.clone()];
        let links = [link("box_isect", 0x8000_0001, 9)];
        assert_eq!(
            plan(&functions, &links),
            Some(Target {
                word: 0x8000_0001,
                def: FuncId::new(9),
                function: decl,
            })
        );
    }

    /// A curve intersector is not chosen: an opaque AABB candidate carries no control points.
    #[test]
    fn skips_a_curve_intersector() {
        let functions = [function("curve_isect", 3, IntersectionKind::Curve, 5)];
        let links = [link("curve_isect", 7, 9)];
        assert_eq!(plan(&functions, &links), None);
    }

    /// An intersector that takes a buffer of its own is not chosen: the table's bindings are not on
    /// the wire, so it would read nothing.
    #[test]
    fn skips_an_intersector_with_its_own_arguments() {
        let functions = [function("box_isect", 3, IntersectionKind::BoundingBox, 6)];
        let links = [link("box_isect", 7, 9)];
        assert_eq!(plan(&functions, &links), None);
    }

    /// A function the entry does not link under that name cannot be called: nothing to select.
    #[test]
    fn skips_an_unlinked_intersector() {
        let functions = [function("box_isect", 3, IntersectionKind::BoundingBox, 5)];
        let links = [link("other", 7, 9)];
        assert_eq!(plan(&functions, &links), None);
    }

    /// Two reachable bounding-box intersectors leave the choice to a word the plan does not know.
    #[test]
    fn refuses_two_reachable_intersectors() {
        let functions = [
            function("box_a", 3, IntersectionKind::BoundingBox, 5),
            function("box_b", 4, IntersectionKind::BoundingBox, 5),
        ];
        let links = [link("box_a", 7, 9), link("box_b", 8, 10)];
        assert_eq!(plan(&functions, &links), None);
    }
}
