/*
 * RgfxMetalDevice (Queries): see the header. Our own ObjC++.
 */

#import "RgfxMetalDevice+Queries.h"

#import "RgfxUnsupported.h"

#include <mach/mach_time.h>

#import "RgfxHeap.h"

#include "RgfxCaps.hpp"
#include "RgfxHeapSizes.hpp"

// A curve geometry descriptor's segment count, declared by protocol: the SDK this bundle builds
// against predates Metal 3.1, while the class is in the runtime's framework (macOS 14)
// (RAYTRACING-HOST-EXPERIMENT).
@protocol RgfxCurveSegmentCount <NSObject>
@property (readonly) NSUInteger segmentCount;
@end

@implementation RgfxMetalDevice (Queries)

// --- heap placement ------------------------------------------------------------------

- (MTLSizeAndAlign)heapBufferSizeAndAlignWithLength:(NSUInteger)length
                                            options:(MTLResourceOptions)options
{
	const RgfxCaps *caps = [self caps];
	const uint64_t hostAlign = caps != nullptr ? caps->heapBufferPageAlign() : 0;
	if (hostAlign == 0) {
		RGFX_UNSUPPORTED("the host's heap buffer alignment (none in the device info): "
		                 "Metal's 256 is answered");
	}
	RgfxHeapSizeAlign sa = rgfxHeapBufferSizeAndAlign(length, hostAlign);
	return {static_cast<NSUInteger>(sa.size), static_cast<NSUInteger>(sa.align)};
}

- (MTLSizeAndAlign)heapTextureSizeAndAlignWithDescriptor:(MTLTextureDescriptor *)desc
{
	return rgfxHeapTextureSizeAndAlign([self serializer], desc, [self class], _cmd);
}


// --- ray tracing: the structures' sizes (RAYTRACING-HOST-EXPERIMENT) ----------------------
//
// The host makes each structure over its own Vulkan buffer and the Vulkan sizes are the host's
// alone to ask for, so these are Metal's shapes at a bound: the structure's own bytes, the build's
// scratch and the refit's. A descriptor names its triangles (a primitive one) or its instances
// (an instance one); the bound grows with them.

static NSUInteger rgfxASTriangles(MTLAccelerationStructureDescriptor *descriptor)
{
	if ([descriptor isKindOfClass:[MTLPrimitiveAccelerationStructureDescriptor class]]) {
		NSUInteger triangles = 0;
		for (MTLAccelerationStructureGeometryDescriptor *geometry in
		         ((MTLPrimitiveAccelerationStructureDescriptor *)descriptor).geometryDescriptors) {
			if ([geometry isKindOfClass:[MTLAccelerationStructureTriangleGeometryDescriptor class]])
				triangles += (NSUInteger)((MTLAccelerationStructureTriangleGeometryDescriptor *)geometry)
				                 .triangleCount;
			else if ([geometry respondsToSelector:@selector(segmentCount)])
				// A curve geometry (Metal 3.1): the host builds Vulkan's triangles over the tube
				// each segment is cut into, so each segment is counted as the bound's triangles
				// (RAYTRACING-HOST-EXPERIMENT).
				triangles += (NSUInteger)((id<RgfxCurveSegmentCount>)geometry).segmentCount * 256;
			else
				return 65536; // a geometry of no triangle count: the bound under it
		}
		return triangles;
	}
	if ([descriptor isKindOfClass:[MTLInstanceAccelerationStructureDescriptor class]])
		return (NSUInteger)((MTLInstanceAccelerationStructureDescriptor *)descriptor).instanceCount * 8;
	return 1;
}

- (MTLSizeAndAlign)heapAccelerationStructureSizeAndAlignWithSize:(NSUInteger)size
{
	return {size != 0 ? size : 8192, 16};
}

- (MTLSizeAndAlign)heapAccelerationStructureSizeAndAlignWithDescriptor:
    (MTLAccelerationStructureDescriptor *)descriptor
{
	return [self heapAccelerationStructureSizeAndAlignWithSize:(4096 + rgfxASTriangles(descriptor) * 64)];
}

- (MTLAccelerationStructureSizes)accelerationStructureSizesWithDescriptor:
    (MTLAccelerationStructureDescriptor *)descriptor
{
	const NSUInteger triangles = rgfxASTriangles(descriptor);
	return {(NSUInteger)(4096 + triangles * 64), (NSUInteger)(4096 + triangles * 128),
	        (NSUInteger)(4096 + triangles * 32)};
}

- (MTLSizeAndAlign)tensorSizeAndAlignWithDescriptor:(MTLTensorDescriptor *)descriptor
{
	RGFX_UNSUPPORTED("tensors");
	return {0, 0};
}

- (NSUInteger)sizeOfCounterHeapEntry:(MTL4CounterHeapType)type
{
	// A timestamp heap's entry is one uint64; a heap of no type holds nothing.
	return type == MTL4CounterHeapTypeTimestamp ? sizeof(uint64_t) : 0;
}

// --- timestamps ----------------------------------------------------------------------

- (void)sampleTimestamps:(MTLTimestamp *)cpuTimestamp gpuTimestamp:(MTLTimestamp *)gpuTimestamp
{
	const uint64_t now = mach_absolute_time();
	if (cpuTimestamp != nullptr)
		*cpuTimestamp = now;
	if (gpuTimestamp != nullptr)
		*gpuTimestamp = now;
}

// The GPU timestamps' ticks a second: mach_absolute_time()'s.
- (uint64_t)queryTimestampFrequency
{
	mach_timebase_info_data_t tb = {};
	if (mach_timebase_info(&tb) != KERN_SUCCESS || tb.numer == 0)
		return 1000000000ull;
	return 1000000000ull * tb.denom / tb.numer;
}

@end
