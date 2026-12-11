/*
 * RgfxAccelerationStructure: the bundle's MTLAccelerationStructure wrapper (RAYTRACING-HOST-EXPERIMENT).
 *
 * An acceleration structure is made by `+accelerationStructureWithSize:type:device:serializer:`, which
 * posts an `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` through the serialiser (which picks the objId) and
 * wraps the result. Its bytes are the host's: the create names the `size` the app asked Metal for and
 * its `MTLAccelerationStructureType` (1 bottom level, 2 top level), and the host makes a Vulkan
 * acceleration structure over a storage buffer of that size, so `size` must be the app's own.
 *
 * Our own ObjC++: it conforms to the real `MTLAccelerationStructure` protocol but subclasses only
 * NSObject (via RgfxResource), so it instantiates and is unit-tested on the Mac.
 */

#ifndef RGFX_ACCELERATION_STRUCTURE_H_
#define RGFX_ACCELERATION_STRUCTURE_H_

#import <Metal/Metal.h>

#import "RgfxResource.h"

#ifdef __cplusplus
#include <memory>

class RgfxSerializer;
#endif

NS_ASSUME_NONNULL_BEGIN

@interface RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>

/// Makes an acceleration structure of `size` bytes of `type` (an `MTLAccelerationStructureType`),
/// posting an `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` through `serializer` (which picks the objId).
/// Returns nil where `serializer` is null (a create must have a route), where the host refused it
/// (its device has no Vulkan ray tracing set), or where `size` is 0.
+ (nullable instancetype)accelerationStructureWithSize:(NSUInteger)size
                                                  type:(uint32_t)type
                                                device:(nullable id<MTLDevice>)device
                                            serializer:(nullable RgfxSerializer *)serializer;

/// The bytes the app asked Metal for: `MTLAccelerationStructure`'s `size`.
@property(nonatomic, readonly) NSUInteger size;

@end

NS_ASSUME_NONNULL_END

#endif // RGFX_ACCELERATION_STRUCTURE_H_
