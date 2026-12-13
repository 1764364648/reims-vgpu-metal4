//! RAYTRACING-HOST-EXPERIMENT: Metal 3.1's curve primitives, as the triangles a tube around each
//! segment is cut into.
//!
//! Vulkan has no curve geometry: its build inputs are triangles, bounding boxes and instances. A
//! `MTLAccelerationStructureCurveGeometryDescriptor` therefore reaches the device as its
//! tessellation — each segment, a curve of two to four control points and their radii, is sampled
//! [`SAMPLES`] times along its parameter and [`SIDES`] times around a tube of the interpolated
//! radius, and the quads between neighbouring samples are the triangles the structure is built
//! over. This is an approximation and says so: a traversal's distance to a curve is its distance
//! to the tube, exact to the tessellation's resolution and not to the analytic curve, and the
//! parameter an intersector is handed is read off the same grid, as [`segment_parameter`] does.
//!
//! The grid is also what a probe can predict: [`triangles_per_segment`] triangles per segment,
//! each quad (sample `j`, side `k`) cut into the two triangles
//! `((j, k), (j, k + 1), (j + 1, k))` and `((j, k + 1), (j + 1, k + 1), (j + 1, k))`, in that
//! order, so a candidate's primitive index names its segment `j` and side `k` and its
//! barycentrics name the fraction of the quad along the curve.

use crate::core::platform::device::CurveBuild;

/// The samples along each segment: one more than the tube's rings of quads.
pub(crate) const SAMPLES: u32 = 9;
/// The samples around each segment's tube.
pub(crate) const SIDES: u32 = 6;

/// The triangles each segment is cut into: `(SAMPLES - 1)` rings of `SIDES` quads of two.
pub(crate) const fn triangles_per_segment() -> u32 {
    2 * SIDES * (SAMPLES - 1)
}

/// The segment a tessellated curve primitive belongs to, and the fraction of its segment's
/// parameter the candidate's `(x, y)` barycentrics name — the same grid [`tessellate`] cuts: a
/// candidate's primitive is `segment * triangles_per_segment() + remainder`, a quad's two
/// triangles counted in the order above, and `f` the blend from the quad's first sample to its
/// second, which the first triangle's third vertex and the second's second and third carry.
pub(crate) fn segment_parameter(primitive: u32, bary: [f32; 2]) -> (u32, f32) {
    let per_segment = triangles_per_segment();
    let segment = primitive / per_segment;
    let remainder = primitive % per_segment;
    let quad = remainder / 2;
    let half = remainder % 2;
    let ring = quad / SIDES;
    let f = if half == 0 {
        bary[1]
    } else {
        bary[0] + bary[1]
    };
    let samples = SAMPLES - 1;
    let t = (ring as f32 + f.clamp(0.0, 1.0)) / samples as f32;
    (segment, t.clamp(0.0, 1.0))
}

/// A control point's three floats, `stride` bytes apart, `components` floats each.
fn point(bytes: &[u8], index: u32, stride: u32, components: u32) -> Option<[f32; 3]> {
    if components < 3 {
        return None;
    }
    let base = u64::from(index) * u64::from(stride);
    let end = base.checked_add(12)?;
    let slice = bytes.get(base as usize..end as usize)?;
    let mut floats = [0.0f32; 3];
    for (i, float) in floats.iter_mut().enumerate() {
        let at = i * 4;
        *float = f32::from_le_bytes(slice.get(at..at + 4)?.try_into().ok()?);
    }
    Some(floats)
}

/// A control point's radius, `stride` bytes apart.
fn radius(bytes: &[u8], index: u32, stride: u32) -> Option<f32> {
    let base = u64::from(index) * u64::from(stride);
    let end = base.checked_add(4)?;
    let slice = bytes.get(base as usize..end as usize)?;
    Some(f32::from_le_bytes(slice.try_into().ok()?))
}

/// A segment's first control point index, `width` bytes wide.
fn index(bytes: &[u8], index: u32, width: u32) -> Option<u32> {
    let base = u64::from(index) * u64::from(width);
    let end = base.checked_add(u64::from(width))?;
    let slice = bytes.get(base as usize..end as usize)?;
    match width {
        2 => Some(u32::from(u16::from_le_bytes(slice.try_into().ok()?))),
        4 => Some(u32::from_le_bytes(slice.try_into().ok()?)),
        _ => None,
    }
}

/// The basis functions of `basis` at `t`, for a segment of `count` control points: Metal's
/// `MTLCurveBasis` — 0 B-spline, 1 Catmull-Rom, 2 linear, 3 Bézier — with the B-spline's uniform
/// form of the control point count's degree.
fn weights(basis: u32, count: u32, t: f32) -> Option<[f32; 4]> {
    let t = t.clamp(0.0, 1.0);
    let s = 1.0 - t;
    let w = match (basis, count) {
        // A segment of two control points is its endpoints' blend, whatever the basis.
        (_, 2) => [s, t, 0.0, 0.0],
        (2, 3 | 4) => [s, t, 0.0, 0.0],
        // Bézier: quadratic over three control points, cubic over four.
        (3, 3) => [s * s, 2.0 * s * t, t * t, 0.0],
        (3, 4) => [s * s * s, 3.0 * s * s * t, 3.0 * s * t * t, t * t * t],
        // Catmull-Rom over the two inner control points.
        (1, 4) => [
            0.5 * (-t * t * t + 2.0 * t * t - t),
            0.5 * (3.0 * t * t * t - 5.0 * t * t + 2.0),
            0.5 * (-3.0 * t * t * t + 4.0 * t * t + t),
            0.5 * (t * t * t - t * t),
        ],
        // Uniform B-spline: quadratic over three control points, cubic over four.
        (0, 3) => [
            0.5 * s * s,
            0.5 * (-2.0 * t * t + 2.0 * t + 1.0),
            0.5 * t * t,
            0.0,
        ],
        (0, 4) => [
            s * s * s / 6.0,
            (3.0 * t * t * t - 6.0 * t * t + 4.0) / 6.0,
            (-3.0 * t * t * t + 3.0 * t * t + 3.0 * t + 1.0) / 6.0,
            t * t * t / 6.0,
        ],
        _ => return None,
    };
    Some(w)
}

/// The position a segment's control points `p` place at `t`.
fn position(p: &[[f32; 3]], w: [f32; 4]) -> [f32; 3] {
    let mut out = [0.0f32; 3];
    for (point, weight) in p.iter().zip(w.iter()) {
        for (axis, value) in out.iter_mut().zip(point.iter()) {
            *axis += weight * value;
        }
    }
    out
}

/// The radius a segment's radii `r` place at `t`.
fn radius_at(r: &[f32], w: [f32; 4]) -> f32 {
    r.iter().zip(w.iter()).map(|(r, w)| r * w).sum()
}

/// The triangles the build reads: the vertices' `float3` bytes and how many triangles there are,
/// or `None` where the descriptor names a shape this path cannot read.
pub(crate) fn tessellate(curves: &CurveBuild<'_>) -> Option<(Vec<u8>, u32)> {
    let control_points = curves.control_point_count;
    let segments = curves.segment_count;
    let count = curves.segment_control_point_count;
    if control_points == 0 || segments == 0 || !(2..=4).contains(&count) {
        return None;
    }
    if curves.control_point_stride < 12 || curves.radius_stride < 4 {
        return None;
    }
    let width = match curves.index_type {
        0 => 2,
        1 => 4,
        _ => return None,
    };
    let per_segment = triangles_per_segment();
    let vertices_per_segment = SAMPLES * SIDES;
    let mut positions: Vec<f32> = Vec::with_capacity(
        (segments as usize) * (per_segment as usize) * 3 * 3,
    );
    for s in 0..segments {
        let first = index(curves.indices, s, width)?;
        let mut p = Vec::with_capacity(count as usize);
        let mut r = Vec::with_capacity(count as usize);
        for k in 0..count {
            let at = first.checked_add(k)?;
            if at >= control_points {
                return None;
            }
            p.push(point(
                curves.control_points,
                at,
                curves.control_point_stride,
                curves.control_point_components,
            )?);
            r.push(f64::from(radius(curves.radii, at, curves.radius_stride)?) as f32);
        }
        // The segment's samples: position and radius on the basis's own parameter.
        let mut centers = Vec::with_capacity(SAMPLES as usize);
        for j in 0..SAMPLES {
            let t = j as f32 / (SAMPLES - 1) as f32;
            let w = weights(curves.basis, count, t)?;
            centers.push((position(&p, w), radius_at(&r, w).abs()));
        }
        // The ring of each sample, the tube's surface there.
        let mut rings: Vec<[f32; 3]> = Vec::with_capacity(vertices_per_segment as usize);
        for j in 0..SAMPLES {
            let (center, radius) = centers[j as usize];
            // The tube's frame at this sample: the tangent by a finite difference, and two axes
            // square to it, one taken from an up vector the tangent does not lie along.
            let before = centers[j.saturating_sub(1) as usize].0;
            let after = centers[(j + 1).min(SAMPLES - 1) as usize].0;
            let tangent = [
                after[0] - before[0],
                after[1] - before[1],
                after[2] - before[2],
            ];
            let tangent = normalize(tangent).unwrap_or([0.0, 0.0, 1.0]);
            let up = if tangent[2].abs() > 0.9 {
                [0.0, 1.0, 0.0]
            } else {
                [0.0, 0.0, 1.0]
            };
            let normal = normalize(cross(tangent, up)).unwrap_or([1.0, 0.0, 0.0]);
            let binormal = cross(tangent, normal);
            for k in 0..SIDES {
                let angle = std::f32::consts::TAU * k as f32 / SIDES as f32;
                let (sin, cos) = angle.sin_cos();
                rings.push([
                    center[0] + radius * (cos * normal[0] + sin * binormal[0]),
                    center[1] + radius * (cos * normal[1] + sin * binormal[1]),
                    center[2] + radius * (cos * normal[2] + sin * binormal[2]),
                ]);
            }
        }
        // The quads' two triangles as their own vertices, in the order the primitive index and
        // barycentrics name: the first `((j, k), (j, k + 1), (j + 1, k))`, the second
        // `((j, k + 1), (j + 1, k + 1), (j + 1, k))`.
        for j in 0..SAMPLES - 1 {
            for k in 0..SIDES {
                let k1 = (k + 1) % SIDES;
                let a = rings[(j * SIDES + k) as usize];
                let b = rings[(j * SIDES + k1) as usize];
                let c = rings[((j + 1) * SIDES + k) as usize];
                let d = rings[((j + 1) * SIDES + k1) as usize];
                for vertex in [a, b, c, b, d, c] {
                    positions.extend_from_slice(&vertex);
                }
            }
        }
    }
    if positions.iter().any(|value| !value.is_finite()) {
        return None;
    }
    if SIDES % 2 == 1 {
        return None;
    }
    let triangles = segments.checked_mul(per_segment)?;
    // SAFETY: the floats are plain `f32`s, contiguous, and the bytes borrow only for this call.
    let bytes = unsafe {
        std::slice::from_raw_parts(
            positions.as_ptr().cast::<u8>(),
            std::mem::size_of_val(positions.as_slice()),
        )
    }
    .to_vec();
    Some((bytes, triangles))
}

fn cross(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

fn normalize(v: [f32; 3]) -> Option<[f32; 3]> {
    let length = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
    if !length.is_finite() || length <= f32::EPSILON {
        return None;
    }
    Some([v[0] / length, v[1] / length, v[2] / length])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_linear_segment_tessellates_its_endpoints() {
        // Two control points on the x axis, radius 0.5 at both, one segment: the tube's first
        // ring sits at the first control point and its last at the second, and the ring's
        // vertices are 0.5 from the axis.
        let points: Vec<f32> = vec![0.0, 0.0, 0.0, 1.0, 0.0, 0.0];
        let radii: Vec<f32> = vec![0.5, 0.5];
        let indices: Vec<u8> = vec![0, 0];
        let point_bytes: Vec<u8> = points.iter().flat_map(|f| f.to_le_bytes()).collect();
        let radius_bytes: Vec<u8> = radii.iter().flat_map(|f| f.to_le_bytes()).collect();
        let curves = CurveBuild {
            control_points: &point_bytes,
            radii: &radius_bytes,
            indices: &indices,
            control_point_count: 2,
            control_point_stride: 12,
            control_point_components: 3,
            radius_stride: 4,
            segment_count: 1,
            segment_control_point_count: 2,
            index_type: 0,
            basis: 2,
            curve_type: 0,
            end_caps: 0,
        };
        let (bytes, triangles) = tessellate(&curves).expect("a linear segment tessellates");
        assert_eq!(triangles, triangles_per_segment());
        assert_eq!(bytes.len(), (triangles * 3 * 12) as usize);
        // Every vertex is the radius away from the axis point its sample sits at.
        let floats: Vec<f32> = bytes
            .chunks_exact(4)
            .map(|c| f32::from_le_bytes(c.try_into().unwrap()))
            .collect();
        let mut lowest = f32::INFINITY;
        let mut lowest_x = 0.0f32;
        for vertex in floats.chunks_exact(3) {
            let (x, y, z) = (vertex[0], vertex[1], vertex[2]);
            assert!((-1e-5..=1.0 + 1e-5).contains(&x), "x={x}");
            let radial = (y * y + z * z).sqrt();
            assert!((radial - 0.5).abs() < 1e-4, "radial={radial}");
            if y < lowest {
                lowest = y;
                lowest_x = x;
            }
        }
        // The ring at the first control point holds a vertex straight below the axis, so a ray
        // along `+y` there would meet the tube at its radius, not its inradius.
        assert!((lowest + 0.5).abs() < 1e-4);
        assert!(lowest_x.abs() < 1e-4);
    }

    #[test]
    fn the_parameter_a_candidate_names_is_its_quad_and_fraction() {
        // The middle quad of a one-segment curve: the first triangle's `y` barycentric and the
        // second's `x + y` both run along it.
        let (segment, t) = segment_parameter(SIDES * 2 * 3, [0.0, 0.5]);
        assert_eq!(segment, 0);
        assert!((t - (3.0 + 0.5) / (SAMPLES - 1) as f32).abs() < 1e-6);
        let (segment, t) = segment_parameter(SIDES * 2 * 3 + 1, [0.25, 0.25]);
        assert_eq!(segment, 0);
        assert!((t - (3.0 + 0.5) / (SAMPLES - 1) as f32).abs() < 1e-6);
        // A segment after the first names itself.
        let (segment, _) = segment_parameter(2 * triangles_per_segment(), [0.0, 0.0]);
        assert_eq!(segment, 2);
    }
}
