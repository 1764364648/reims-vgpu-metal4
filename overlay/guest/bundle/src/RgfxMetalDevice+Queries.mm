/*
 * RgfxMetalDevice (Queries): see the header. Our own ObjC++.
 */

#import "RgfxMetalDevice+Queries.h"

#import "RgfxUnsupported.h"

#include <mach/mach_time.h>

#import "RgfxHeap.h"

#include "RgfxCaps.hpp"
#include "RgfxHeapSizes.hpp"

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

// --- acceleration structures (RAYTRACING-HOST-EXPERIMENT) ----------------------------
//
// The bytes a structure and the scratch a build over it take are the host driver's, and the host
// answers them only as it builds; the device answers ahead from the geometry's triangle count, over
// what the drivers measured (160 bytes a triangle for the structure, 224 for the scratch), rounded up
// to 4 KiB pages. A structure made with these bytes is at least as large as the build needs, so a
// build over it fits; the host makes its storage of exactly this size.

static const NSUInteger kRgfxAccelerationStructurePage = 4096;

static NSUInteger RgfxAccelerationStructurePages(NSUInteger bytes)
{
	return (bytes + kRgfxAccelerationStructurePage - 1) & ~(kRgfxAccelerationStructurePage - 1);
}

// The triangles `descriptor` describes: a triangle geometry descriptor's `triangleCount`, the sum
// over a descriptor's `geometryDescriptors`, and an instance descriptor's `instanceCount` (each
// instance sized as one unit, an over-estimate the host's buffers can afford), 0 for one that
// answers no count. Counts are NSUInteger, so each is taken through its own signature rather than
// performSelector's id.
static NSUInteger RgfxAccelerationStructureTriangles(id descriptor)
{
	if (descriptor == nil)
		return 0;
	if ([descriptor respondsToSelector:@selector(triangleCount)]) {
		typedef NSUInteger (*CountFn)(id, SEL);
		CountFn fn = reinterpret_cast<CountFn>([descriptor methodForSelector:@selector(triangleCount)]);
		const NSUInteger count = fn(descriptor, @selector(triangleCount));
		if (count != 0)
			return count;
	}
	if ([descriptor respondsToSelector:@selector(geometryDescriptors)]) {
		typedef id (*ArrayFn)(id, SEL);
		ArrayFn fn =
		    reinterpret_cast<ArrayFn>([descriptor methodForSelector:@selector(geometryDescriptors)]);
		id geometries = fn(descriptor, @selector(geometryDescriptors));
		if ([geometries isKindOfClass:[NSArray class]]) {
			NSUInteger total = 0;
			for (id geometry in (NSArray *)geometries)
				total += RgfxAccelerationStructureTriangles(geometry);
			return total;
		}
	}
	if ([descriptor respondsToSelector:@selector(instanceCount)]) {
		typedef NSUInteger (*CountFn)(id, SEL);
		CountFn fn = reinterpret_cast<CountFn>([descriptor methodForSelector:@selector(instanceCount)]);
		return fn(descriptor, @selector(instanceCount));
	}
	return 0;
}

- (MTLSizeAndAlign)heapAccelerationStructureSizeAndAlignWithSize:(NSUInteger)size
{
	const NSUInteger bytes = RgfxAccelerationStructurePages(size);
	return {bytes, kRgfxAccelerationStructurePage};
}

- (MTLSizeAndAlign)heapAccelerationStructureSizeAndAlignWithDescriptor:
    (MTLAccelerationStructureDescriptor *)descriptor
{
	const MTLAccelerationStructureSizes sizes = [self accelerationStructureSizesWithDescriptor:descriptor];
	return {sizes.accelerationStructureSize, kRgfxAccelerationStructurePage};
}

- (MTLAccelerationStructureSizes)accelerationStructureSizesWithDescriptor:
    (MTLAccelerationStructureDescriptor *)descriptor
{
	const NSUInteger triangles = RgfxAccelerationStructureTriangles(descriptor);
	MTLAccelerationStructureSizes sizes;
	sizes.accelerationStructureSize =
	    RgfxAccelerationStructurePages(kRgfxAccelerationStructurePage + 160 * triangles);
	sizes.buildScratchBufferSize =
	    RgfxAccelerationStructurePages(kRgfxAccelerationStructurePage + 224 * triangles);
	sizes.refitScratchBufferSize = sizes.buildScratchBufferSize;
	return sizes;
}

- (MTLSizeAndAlign)tensorSizeAndAlignWithDescriptor:(MTLTensorDescriptor *)descriptor
{
	RGFX_UNSUPPORTED("tensors");
	return {0, 0};
}

- (NSUInteger)sizeOfCounterHeapEntry:(MTL4CounterHeapType)type
{
	RGFX_UNSUPPORTED("Metal 4 counter heaps");
	return 0;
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
