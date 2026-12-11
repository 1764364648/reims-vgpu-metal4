/*
 * RgfxAccelerationStructure: see RgfxAccelerationStructure.h. Our own ObjC++; no Apple private SPI.
 */

#import "RgfxAccelerationStructure.h"

#include "RgfxSerializer.hpp"
#include "RgfxLog.hpp"
#include "RgfxLogOnce.hpp"

@implementation RgfxAccelerationStructure {
	// The size the create named, `MTLAccelerationStructure`'s `size`.
	NSUInteger _size;
}

// The host drops the structure as the app lets it go, after any command buffer that names it (each
// keeps it while it runs).
- (void)dealloc
{
	[self rgfxRetireThen:nullptr];
}

- (instancetype)initWithObjId:(uint64_t)objId
                        size:(NSUInteger)size
                       device:(nullable id<MTLDevice>)device
                   serializer:(nullable RgfxSerializer *)serializer
{
	self = [super initWithObjId:objId device:device serializer:serializer];
	if (self != nil)
		_size = size;
	return self;
}

+ (nullable instancetype)accelerationStructureWithSize:(NSUInteger)size
                                                  type:(uint32_t)type
                                                device:(nullable id<MTLDevice>)device
                                            serializer:(nullable RgfxSerializer *)serializer
{
	if (serializer == nullptr || size == 0)
		return nil; // a structure must have a route and a size
	RgfxCreated created = serializer->createAccelerationStructure(size, type);
	// A create the host never took, or refused (its device has no Vulkan ray tracing set), made no
	// structure: nil, as Metal answers one the device has no memory for.
	if (serializer->refused(created) || created.status != RGFX_STATUS_OK) {
		static char site;
		if (rgfxLogFirst(&site, created.status))
			rgfxLogLine(@"RGFX: newAccelerationStructure: no structure (status 0x%x)",
			            created.status);
		return nil;
	}
	return [[RgfxAccelerationStructure alloc] initWithObjId:created.obj_id
	                                                    size:size
	                                                  device:device
	                                              serializer:serializer];
}

// --- MTLAccelerationStructure --------------------------------------------------

- (NSUInteger)size
{
	return _size;
}

// The structure's GPU address: the create carries none (the host places its storage itself), so this
// answers 0, as Metal answers an object it cannot place. RAYTRACING-HOST-EXPERIMENT.
- (uint64_t)gpuAddress
{
	return 0;
}

// --- the MTLResource members a structure answers ------------------------------

- (NSUInteger)allocatedSize
{
	return _size;
}

- (MTLStorageMode)storageMode
{
	// A structure's storage is the GPU's alone, as a Private buffer's.
	return MTLStorageModePrivate;
}

- (MTLCPUCacheMode)cpuCacheMode
{
	return MTLCPUCacheModeDefaultCache;
}

- (MTLHazardTrackingMode)hazardTrackingMode
{
	return MTLHazardTrackingModeTracked;
}

- (MTLResourceOptions)resourceOptions
{
	return MTLResourceStorageModePrivate;
}

// Metal's base resource answers these for a structure of ours; the SPI it is measured by is in
// RgfxResource.h.
RGFX_RESOURCE_SPI

@end
