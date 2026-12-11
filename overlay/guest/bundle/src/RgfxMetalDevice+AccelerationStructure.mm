/*
 * RgfxMetalDevice (AccelerationStructure): the device's `newAccelerationStructure…` (RAYTRACING-HOST-EXPERIMENT).
 *
 * A structure is the host's: the create names the app's `size` and its `MTLAccelerationStructureType`,
 * and the host makes a Vulkan acceleration structure over a storage buffer of that size
 * (RGFX_CMD_ACCELERATION_STRUCTURE_CREATE). Our own ObjC++.
 */

#import "RgfxMetalDevice.h"

#import "RgfxAccelerationStructure.h"

#include "RgfxSerializer.hpp"
#include "RgfxLog.hpp"
#include "RgfxLogOnce.hpp"

// `MTLAccelerationStructureType` of `descriptor`, as the create carries it: 1 bottom level, 2 top
// level. A descriptor that answers no type describes a triangle geometry, one a bottom level
// structure is built over: Metal's default for it. `type` answers an `MTLAccelerationStructureType`
// (an NSUInteger), so it is taken through its own signature rather than performSelector's id.
static uint32_t RgfxAccelerationStructureTypeOf(id descriptor)
{
	if (descriptor != nil && [descriptor respondsToSelector:@selector(type)]) {
		typedef NSUInteger (*TypeFn)(id, SEL);
		TypeFn fn = reinterpret_cast<TypeFn>([descriptor methodForSelector:@selector(type)]);
		return static_cast<uint32_t>(fn(descriptor, @selector(type)));
	}
	return 1u; // MTLAccelerationStructureTypeBottomLevel
}

@implementation RgfxMetalDevice (AccelerationStructure)

- (id<MTLAccelerationStructure>)newAccelerationStructureWithSize:(NSUInteger)size
{
	return [RgfxAccelerationStructure accelerationStructureWithSize:size
	                                                            type:1u // bottom level
	                                                          device:self
	                                                      serializer:[self serializer]];
}

- (id<MTLAccelerationStructure>)newAccelerationStructureWithSize:(NSUInteger)size
                                                   resourceIndex:(NSUInteger)resourceIndex
{
	// The resource index is the argument buffer's: the host numbers its structures itself.
	return [self newAccelerationStructureWithSize:size];
}

- (id<MTLAccelerationStructure>)newAccelerationStructureWithDescriptor:
    (MTLAccelerationStructureDescriptor *)descriptor
{
	const MTLAccelerationStructureSizes sizes = [self accelerationStructureSizesWithDescriptor:descriptor];
	if (sizes.accelerationStructureSize == 0)
		return nil;
	return [RgfxAccelerationStructure accelerationStructureWithSize:sizes.accelerationStructureSize
	                                                            type:RgfxAccelerationStructureTypeOf(descriptor)
	                                                          device:self
	                                                      serializer:[self serializer]];
}

- (id<MTLAccelerationStructure>)newAccelerationStructureWithSize:(NSUInteger)size
                                                  withDescriptor:(id)descriptor
{
	return [RgfxAccelerationStructure accelerationStructureWithSize:size
	                                                            type:RgfxAccelerationStructureTypeOf(descriptor)
	                                                          device:self
	                                                      serializer:[self serializer]];
}

// A structure over the app's own buffer (`newAccelerationStructureWithBuffer:offset:…`): the host
// places every structure's storage itself and the create names no buffer, so these answer nil rather
// than a structure that would not lie over the bytes the app handed it. RAYTRACING-HOST-EXPERIMENT:
// the wire has no form for a structure over a guest buffer yet.
- (id<MTLAccelerationStructure>)newAccelerationStructureWithBuffer:(id<MTLBuffer>)buffer
                                                            offset:(NSUInteger)offset
{
	return nil;
}

- (id<MTLAccelerationStructure>)newAccelerationStructureWithBuffer:(id<MTLBuffer>)buffer
                                                            offset:(NSUInteger)offset
                                                     resourceIndex:(NSUInteger)resourceIndex
{
	return nil;
}

// --- the build encoders -------------------------------------------------------------
//
// A build encodes from buffers the app fills on the same command buffer, and the host runs BUILD
// the moment it arrives (a control-ring message, not a command op). An encoder here would build before
// the app's vertex blits ran, so it answers nil — as Metal answers an encoder the device cannot make.
// The fix is to put BUILD on the command stream (docs/metal4-unimplemented.md, 光线追踪一节).

- (id<MTLAccelerationStructureCommandEncoder>)accelerationStructureCommandEncoder
{
	static char site;
	if (rgfxLogFirst(&site))
		rgfxLogLine(@"RGFX: accelerationStructureCommandEncoder: none (BUILD is not a command op yet)");
	return nil;
}

- (id<MTLAccelerationStructureCommandEncoder>)accelerationStructureCommandEncoderWithDescriptor:
    (MTLAccelerationStructurePassDescriptor *)descriptor
{
	static char site;
	if (rgfxLogFirst(&site))
		rgfxLogLine(@"RGFX: accelerationStructureCommandEncoderWithDescriptor: none (BUILD is not "
		            @"a command op yet)");
	return nil;
}

@end
