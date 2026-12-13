/*
 * RgfxAccelerationStructureEncoder: see RgfxAccelerationStructureEncoder.h. Our own ObjC++; no
 * Apple private SPI. RAYTRACING-HOST-EXPERIMENT.
 */

#import "RgfxAccelerationStructureEncoder.h"

#import "RgfxAccelerationStructure.h"
#import "RgfxMetalDevice.h"
#import "RgfxMetalError.h"
#import "RgfxMetalPrivate.h"
#import "RgfxResource.h"
#import "RgfxSerializer.hpp"

#include <stdint.h>
#include <string.h>
#include <vector>
#include <dispatch/dispatch.h>

// RAYTRACING-HOST-EXPERIMENT: the buffers holding expanded instance descriptors stay for the
// process's life. The host reads one at the commit that follows, after the encoder that made it
// is gone, so the encoder cannot keep it (its `endEncoding` lets it go); an experiment's few
// descriptors held longer than their command buffer is the cheap way to keep them reachable.
static NSMutableArray<id<MTLBuffer>> *rgfxExpandedInstances(void)
{
	static NSMutableArray<id<MTLBuffer>> *buffers = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		buffers = [NSMutableArray array];
	});
	return buffers;
}

static void rgfxKeepExpanded(id<MTLBuffer> buffer)
{
	[rgfxExpandedInstances() addObject:buffer];
}

static uint32_t rgfxWord(const uint8_t *bytes)
{
	uint32_t value = 0;
	memcpy(&value, bytes, sizeof(value));
	return value;
}

static uint64_t rgfxWord64(const uint8_t *bytes)
{
	uint64_t value = 0;
	memcpy(&value, bytes, sizeof(value));
	return value;
}

static void rgfxPutWord(uint8_t *bytes, uint32_t value)
{
	memcpy(bytes, &value, sizeof(value));
}

// The curve geometry descriptor's properties, declared by protocol: the SDK this bundle builds
// against predates Metal 3.1, while the class is in the runtime's framework (macOS 14), so the
// shape is stated here and read through `respondsToSelector`
// (RAYTRACING-HOST-EXPERIMENT).
@protocol RgfxCurveGeometryDescriptor <NSObject>
@property (readonly) id<MTLBuffer> controlPointBuffer;
@property (readonly) NSUInteger controlPointBufferOffset;
@property (readonly) NSUInteger controlPointCount;
@property (readonly) NSUInteger controlPointStride;
@property (readonly) NSInteger controlPointFormat;
@property (readonly) id<MTLBuffer> radiusBuffer;
@property (readonly) NSUInteger radiusBufferOffset;
@property (readonly) NSUInteger radiusStride;
@property (readonly) NSInteger radiusFormat;
@property (readonly) id<MTLBuffer> indexBuffer;
@property (readonly) NSUInteger indexBufferOffset;
@property (readonly) NSInteger indexType;
@property (readonly) NSUInteger segmentCount;
@property (readonly) NSUInteger segmentControlPointCount;
@property (readonly) NSInteger curveBasis;
@property (readonly) NSInteger curveType;
@property (readonly) NSInteger curveEndCaps;
@property (readonly) BOOL opaque;
@property (readonly) NSUInteger intersectionFunctionTableOffset;
@end

/// The index in `sources` of the bottom level structure resource id `rid` names. The ids the
/// guest's structures carry are their object ids (`RgfxAccelerationStructure`'s `gpuResourceID`
/// answers the object id), which is what `sources` holds: an indirect descriptor names its
/// structure by that id rather than by its place among `instancedAccelerationStructures`.
static NSUInteger rgfxIndexOfResource(const std::vector<uint64_t> &sources, uint64_t rid)
{
	for (NSUInteger i = 0; i < sources.size(); i++)
		if (sources[i] == rid)
			return i;
	return NSUIntegerMax;
}

@implementation RgfxAccelerationStructureEncoder {
	__weak id<MTLDevice> _device;
	__weak id<MTLCommandBuffer> _commandBuffer;
	id<MTLCommandBuffer> _commandBufferHold;
	NSString *_label;
	id<MTLCounterSampleBuffer> _sampleBuffer;
	NSUInteger _startOfEncoderSampleIndex;
	NSUInteger _endOfEncoderSampleIndex;
	BOOL _ended;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
                 commandBuffer:(nullable id<MTLCommandBuffer>)commandBuffer
{
	self = [super init];
	if (self) {
		_device = device;
		_commandBuffer = commandBuffer;
		_commandBufferHold = commandBuffer;
	}
	return self;
}

- (void)dealloc
{
	// Metal ends the process at an encoder let go without endEncoding; the bundle follows
	// (RgfxMetalAssertionFailed is the bundle's own failure path).
	if (_commandBufferHold != nil && !_ended)
		RgfxMetalAssertionFailed("-[_MTLCommandEncoder dealloc]",
		                         @"Command encoder released without endEncoding");
}

// --- MTLCommandEncoder ---------------------------------------------------------------

- (NSString *)label
{
	return _label;
}

- (void)setLabel:(NSString *)label
{
	_label = [label copy];
}

- (void)endEncoding
{
	_ended = YES;
	_commandBuffer = nil;
	_commandBufferHold = nil;
}

- (void)insertDebugSignpost:(NSString *)string
{
	(void)string;
}

- (void)pushDebugGroup:(NSString *)string
{
	(void)string;
}

- (void)popDebugGroup
{
}

- (id<MTLCommandBuffer>)commandBuffer
{
	return _commandBuffer;
}

// --- build ---------------------------------------------------------------------------

// One build of `structure` over `descriptor`'s first triangle geometry: the host's build (and the
// wire record) carries a vertex buffer, its offset and stride, the largest vertex index and the
// triangle count, plus the index buffer where the geometry has one.
- (void)rgfxBuild:(id<MTLAccelerationStructure>)structure
       descriptor:(MTLAccelerationStructureDescriptor *)descriptor
{
	if (structure == nil || ![structure isKindOfClass:[RgfxAccelerationStructure class]])
		return;
	RgfxMetalDevice *device = (RgfxMetalDevice *)_device;
	RgfxSerializer *serializer = [device serializer];
	if (serializer == nullptr)
		return;
	const uint64_t objId = (uint64_t)[(RgfxResource *)structure rgfxObjId];

	// A top level structure: the instances of a buffer, in Metal's default descriptor layout
	// (64 bytes: a transform of twelve floats, then options, mask, the function table offset and
	// the bottom level structure's index), which the host rewrites into Vulkan's own.
	if ([descriptor isKindOfClass:[MTLInstanceAccelerationStructureDescriptor class]]) {
		MTLInstanceAccelerationStructureDescriptor *instances =
		    (MTLInstanceAccelerationStructureDescriptor *)descriptor;
		if (instances.instanceDescriptorBuffer == nil || instances.instanceCount == 0)
			return;
		NSArray<id<MTLAccelerationStructure>> *children = instances.instancedAccelerationStructures;
		std::vector<uint64_t> sources;
		sources.reserve(children.count);
		for (id<MTLAccelerationStructure> child in children)
			sources.push_back(child != nil ? (uint64_t)[(RgfxResource *)child rgfxObjId] : 0);
		NSUInteger stride = instances.instanceDescriptorStride;
		if (stride == 0)
			stride = 64; // Metal's default descriptor's own
		const NSUInteger count = instances.instanceCount;
		const uint32_t descriptorType = (uint32_t)instances.instanceDescriptorType;
		// Metal's motion and indirect layouts (2 `Motion`, 3 `Indirect`, 4 `IndirectMotion`)
		// carry the same fields as the default one, elsewhere: a motion instance's transform is a
		// frame of `motionTransformBuffer` (at `motionTransformsStartIndex`, the start time's
		// frame), and an indirect one names its bottom level structure by resource id rather than
		// by an index into `instancedAccelerationStructures`. The host translates the default and
		// user id layouts only, so these are expanded here into the user id one, 68 bytes: the
		// motion's start frame written where the default layout's transform goes, and the index
		// the resource id resolves to. A descriptor the CPU cannot read, whose frames are none,
		// or whose id names no child, is left unbuilt, as Metal's build over an unusable
		// descriptor builds nothing.
		if (descriptorType >= 2 && descriptorType <= 4) {
			const uint8_t *source = (const uint8_t *)instances.instanceDescriptorBuffer.contents;
			const NSUInteger sourceLength = instances.instanceDescriptorBuffer.length;
			const NSUInteger baseline = instances.instanceDescriptorBufferOffset;
			// 64 bytes: the operations that borrow it rather than the whole frame (clang's
			// printf format check is not needed; the array's length is what bounds the reads).
			const NSUInteger needed = descriptorType == 2 ? 44 : descriptorType == 3 ? 72 : 48;
			if (source == nullptr || stride < needed || baseline + count * stride > sourceLength)
				return;
			const uint8_t *motion = nullptr;
			NSUInteger motionBase = 0;
			NSUInteger motionStride = 48; // MTLPackedFloat4x3's twelve floats
			if (descriptorType == 2 || descriptorType == 4) {
				motion = (const uint8_t *)instances.motionTransformBuffer.contents;
				motionBase = instances.motionTransformBufferOffset;
				if (instances.motionTransformStride != 0)
					motionStride = instances.motionTransformStride;
				if (instances.motionTransformBuffer == nil || motion == nullptr ||
				    instances.motionTransformType != MTLTransformTypePackedFloat4x3)
					return;
			}
			const NSUInteger outStride = 68; // Metal's user id descriptor's own
			id<MTLBuffer> expanded = [(RgfxMetalDevice *)_device
			    newBufferWithLength:count * outStride
			               options:MTLResourceStorageModeShared];
			if (expanded == nil)
				return;
			uint8_t *out = (uint8_t *)expanded.contents;
			if (out == nullptr)
				return;
			bool expanded_all = true;
			for (NSUInteger i = 0; i < count && expanded_all; i++) {
				const uint8_t *in = source + baseline + i * stride;
				uint8_t *dst = out + i * outStride;
				uint32_t options = 0, mask = 0, functionOffset = 0, index = 0, custom = 0;
				const uint8_t *transform = nullptr;
				if (descriptorType == 2) {
					options = rgfxWord(in + 0);
					mask = rgfxWord(in + 4);
					functionOffset = rgfxWord(in + 8);
					index = rgfxWord(in + 12);
					custom = rgfxWord(in + 16);
					const uint32_t start = rgfxWord(in + 20);
					if (rgfxWord(in + 24) == 0)
						expanded_all = false;
					else
						transform = motion + motionBase + (NSUInteger)start * motionStride;
				} else if (descriptorType == 3) {
					transform = in; // twelve floats of MTLPackedFloat4x3, as the default layout's
					options = rgfxWord(in + 48);
					mask = rgfxWord(in + 52);
					functionOffset = rgfxWord(in + 56);
					custom = rgfxWord(in + 60);
					const NSUInteger found = rgfxIndexOfResource(sources, rgfxWord64(in + 64));
					if (found == NSUIntegerMax)
						expanded_all = false;
					else
						index = (uint32_t)found;
				} else {
					options = rgfxWord(in + 0);
					mask = rgfxWord(in + 4);
					functionOffset = rgfxWord(in + 8);
					custom = rgfxWord(in + 12);
					const NSUInteger found = rgfxIndexOfResource(sources, rgfxWord64(in + 16));
					const uint32_t start = rgfxWord(in + 24);
					if (found == NSUIntegerMax || rgfxWord(in + 28) == 0)
						expanded_all = false;
					else {
						index = (uint32_t)found;
						transform = motion + motionBase + (NSUInteger)start * motionStride;
					}
				}
				if (!expanded_all)
					break;
				memcpy(dst, transform, 48);
				rgfxPutWord(dst + 48, options);
				rgfxPutWord(dst + 52, mask);
				rgfxPutWord(dst + 56, functionOffset);
				rgfxPutWord(dst + 60, index);
				rgfxPutWord(dst + 64, custom);
			}
			if (!expanded_all)
				return;
			rgfxKeepExpanded(expanded);
			(void)serializer->buildAccelerationStructureInstances(
			    static_cast<RgfxObjId>(objId),
			    static_cast<RgfxObjId>((uint64_t)[(RgfxResource *)expanded rgfxObjId]), 0,
			    (uint32_t)count, (uint32_t)outStride, 1,
			    sources.empty() ? nullptr : sources.data(), (uint32_t)sources.size());
			return;
		}
		const uint64_t buffer = (uint64_t)[(RgfxResource *)instances.instanceDescriptorBuffer rgfxObjId];
		(void)serializer->buildAccelerationStructureInstances(
		    static_cast<RgfxObjId>(objId), static_cast<RgfxObjId>(buffer),
		    instances.instanceDescriptorBufferOffset, (uint32_t)instances.instanceCount,
		    (uint32_t)stride, (uint32_t)instances.instanceDescriptorType,
		    sources.empty() ? nullptr : sources.data(), (uint32_t)sources.size());
		return;
	}

	if (![descriptor isKindOfClass:[MTLPrimitiveAccelerationStructureDescriptor class]])
		return;
	NSArray<MTLAccelerationStructureGeometryDescriptor *> *geometries =
	    ((MTLPrimitiveAccelerationStructureDescriptor *)descriptor).geometryDescriptors;
	if (geometries.count == 0)
		return;
	// A curve geometry names control points, radii and segment indices instead of vertices: Metal
	// 3.1's curve primitives, each segment a primitive a curve intersector is called at, which the
	// host builds Vulkan's triangles over (RAYTRACING-HOST-EXPERIMENT). The control point format is
	// `MTLAttributeFormat`: 28 `Float` through 31 `Float4`; anything else is one this path cannot
	// read, so nothing is built.
	id<RgfxCurveGeometryDescriptor> curves = nil;
	for (MTLAccelerationStructureGeometryDescriptor *geometry in geometries) {
		if ([geometry respondsToSelector:@selector(controlPointBuffer)] &&
		    [geometry respondsToSelector:@selector(segmentCount)]) {
			curves = (id<RgfxCurveGeometryDescriptor>)geometry;
			break;
		}
	}
	if (curves != nil) {
		NSInteger format = curves.controlPointFormat;
		const uint32_t components = format >= 28 && format <= 31 ? (uint32_t)(format - 27) : 0u;
		if (components == 0 || curves.segmentCount == 0 || curves.controlPointBuffer == nil ||
		    curves.radiusBuffer == nil || curves.indexBuffer == nil)
			return;
		NSUInteger controlPointStride = curves.controlPointStride;
		if (controlPointStride == 0)
			controlPointStride = components * 4u;
		NSUInteger radiusStride = curves.radiusStride;
		if (radiusStride == 0)
			radiusStride = 4u;
		uint32_t opaque = 0;
		if ([curves respondsToSelector:@selector(opaque)])
			opaque = curves.opaque ? 1u : 0u;
		uint32_t tableOffset = 0;
		if ([curves respondsToSelector:@selector(intersectionFunctionTableOffset)])
			tableOffset = (uint32_t)curves.intersectionFunctionTableOffset;
		const bool posted = serializer->buildAccelerationStructureCurves(
		    static_cast<RgfxObjId>(objId),
		    static_cast<RgfxObjId>([(RgfxResource *)curves.controlPointBuffer rgfxObjId]),
		    static_cast<uint64_t>(curves.controlPointBufferOffset),
		    (uint32_t)curves.controlPointCount, (uint32_t)controlPointStride, components,
		    static_cast<RgfxObjId>([(RgfxResource *)curves.radiusBuffer rgfxObjId]),
		    static_cast<uint64_t>(curves.radiusBufferOffset), (uint32_t)radiusStride,
		    static_cast<RgfxObjId>([(RgfxResource *)curves.indexBuffer rgfxObjId]),
		    static_cast<uint64_t>(curves.indexBufferOffset), (uint32_t)curves.indexType,
		    (uint32_t)curves.segmentCount, (uint32_t)curves.segmentControlPointCount,
		    (uint32_t)curves.curveBasis, (uint32_t)curves.curveType, (uint32_t)curves.curveEndCaps,
		    opaque, tableOffset);
		fprintf(stderr, "RGXCURVE posted=%d segments=%u points=%u components=%u basis=%d\n",
		        (int)posted, (unsigned)curves.segmentCount, (unsigned)curves.controlPointCount,
		        (unsigned)components, (int)curves.curveBasis);
		return;
	}
	// A bounding box geometry names the boxes a custom intersector is invoked over: the host
	// builds Vulkan's AABBS geometry from them, and a ray query hands their candidates to the
	// shader that calls its intersector (RAYTRACING-HOST-EXPERIMENT).
	MTLAccelerationStructureBoundingBoxGeometryDescriptor *boxes = nil;
	for (MTLAccelerationStructureGeometryDescriptor *geometry in geometries) {
		if ([geometry isKindOfClass:[MTLAccelerationStructureBoundingBoxGeometryDescriptor class]]) {
			boxes = (MTLAccelerationStructureBoundingBoxGeometryDescriptor *)geometry;
			break;
		}
	}
	if (boxes != nil) {
		fprintf(stderr, "RGXBOX reach boxes count=%u\n", (unsigned)boxes.boundingBoxCount);
		if (boxes.boundingBoxBuffer == nil || boxes.boundingBoxCount == 0)
			return;
		const uint64_t boxBuffer = [(RgfxResource *)boxes.boundingBoxBuffer rgfxObjId];
		// `MTLAxisAlignedBoundingBox`'s own bytes: six floats, as Vulkan's `VkAabbPositionsKHR`.
		NSUInteger stride = boxes.boundingBoxStride;
		if (stride == 0)
			stride = 24;
		const bool posted = serializer->buildAccelerationStructureBoxes(
		    static_cast<RgfxObjId>(objId), static_cast<RgfxObjId>(boxBuffer),
		    static_cast<uint64_t>(boxes.boundingBoxBufferOffset), (uint32_t)boxes.boundingBoxCount,
		    (uint32_t)stride, (uint32_t)boxes.intersectionFunctionTableOffset);
		(void)posted;
		fprintf(stderr, "RGXBOX posted=%d stride=%u\n", (int)posted, (unsigned)stride);
		return;
	}
	MTLAccelerationStructureTriangleGeometryDescriptor *triangles = nil;
	for (MTLAccelerationStructureGeometryDescriptor *geometry in geometries) {
		if ([geometry isKindOfClass:[MTLAccelerationStructureTriangleGeometryDescriptor class]]) {
			triangles = (MTLAccelerationStructureTriangleGeometryDescriptor *)geometry;
			break;
		}
	}
	if (triangles == nil || triangles.vertexBuffer == nil || triangles.triangleCount == 0)
		return;

	const uint64_t vertexBuffer = [(RgfxResource *)triangles.vertexBuffer rgfxObjId];
	const uint64_t indexBuffer = triangles.indexBuffer != nil
	                                 ? [(RgfxResource *)triangles.indexBuffer rgfxObjId]
	                                 : 0;
	const uint32_t stride =
	    triangles.vertexStride != 0 ? (uint32_t)triangles.vertexStride : 12u; // R32G32B32_SFLOAT
	const uint32_t vertexCount = (uint32_t)(triangles.triangleCount * 3);
	// The largest vertex index the build may name: an unindexed geometry names three per triangle,
	// an indexed one names whatever its buffer holds, which is the bound to give the builder.
	const uint32_t bufferVertices =
	    triangles.vertexBuffer.length >= stride ? (uint32_t)(triangles.vertexBuffer.length / stride) : 0;
	const uint32_t maxVertex = (bufferVertices > vertexCount ? bufferVertices : vertexCount) - 1;
	const uint64_t offset = triangles.vertexBufferOffset;
	const uint64_t indexOffset = triangles.indexBufferOffset;
	const uint32_t indexType = (uint32_t)triangles.indexType; // 0 UInt16, 1 UInt32

	const bool posted = serializer->buildAccelerationStructure(
	    static_cast<RgfxObjId>(objId), static_cast<RgfxObjId>(vertexBuffer), offset,
	    static_cast<RgfxObjId>(indexBuffer), indexOffset, stride, maxVertex,
	    (uint32_t)triangles.triangleCount, indexType,
	    // Metal's own per-geometry table offset: added to each instance's at the top level build,
	    // the sum naming the entry the intersector is invoked from.
	    (uint32_t)triangles.intersectionFunctionTableOffset);
	(void)posted;
}

- (void)buildAccelerationStructure:(id<MTLAccelerationStructure>)accelerationStructure
                        descriptor:(MTLAccelerationStructureDescriptor *)descriptor
                     scratchBuffer:(id<MTLBuffer>)scratchBuffer
               scratchBufferOffset:(NSUInteger)scratchBufferOffset
{
	// The host allocates and waits on the build's own scratch (reims-vgpu-vulkan's
	// rt_platform/acceleration.rs), so the guest's is unused, as a device that ignores it.
	(void)scratchBuffer;
	(void)scratchBufferOffset;
	[self rgfxBuild:accelerationStructure descriptor:descriptor];
}

// A refit rebuilds over the descriptor's geometry: the host's structure has no refit, but a build
// over the same triangles into the destination writes exactly what a refit would (identical
// geometry, a fast rebuild), so this is a real refit by another route.
- (void)refitAccelerationStructure:(id<MTLAccelerationStructure>)sourceAccelerationStructure
                        descriptor:(MTLAccelerationStructureDescriptor *)descriptor
                       destination:(nullable id<MTLAccelerationStructure>)destination
                     scratchBuffer:(id<MTLBuffer>)scratchBuffer
               scratchBufferOffset:(NSUInteger)scratchBufferOffset
{
	(void)scratchBuffer;
	(void)scratchBufferOffset;
	[self rgfxBuild:(destination != nil ? destination : sourceAccelerationStructure)
	      descriptor:descriptor];
}

- (void)refitAccelerationStructure:(id<MTLAccelerationStructure>)sourceAccelerationStructure
                        descriptor:(MTLAccelerationStructureDescriptor *)descriptor
                       destination:(nullable id<MTLAccelerationStructure>)destination
                     scratchBuffer:(id<MTLBuffer>)scratchBuffer
               scratchBufferOffset:(NSUInteger)scratchBufferOffset
                           options:(MTLAccelerationStructureRefitOptions)options
{
	(void)options;
	[self refitAccelerationStructure:sourceAccelerationStructure
	                       descriptor:descriptor
	                      destination:destination
	                    scratchBuffer:scratchBuffer
	              scratchBufferOffset:scratchBufferOffset];
}

// The copy and its compacting form go out as one wire record the host runs as Vulkan's copy
// command (rt_platform/acceleration.rs, `CLONE`); compaction is a space claim the host's structure
// already made at creation, so both forms write the same bytes.
- (void)copyAccelerationStructure:(id<MTLAccelerationStructure>)sourceAccelerationStructure
            toAccelerationStructure:(id<MTLAccelerationStructure>)destinationAccelerationStructure
{
	RgfxMetalDevice *device = (RgfxMetalDevice *)_device;
	RgfxSerializer *serializer = [device serializer];
	if (serializer == nullptr)
		return;
	if (sourceAccelerationStructure == nil || destinationAccelerationStructure == nil)
		return;
	if (![sourceAccelerationStructure isKindOfClass:[RgfxAccelerationStructure class]] ||
	    ![destinationAccelerationStructure isKindOfClass:[RgfxAccelerationStructure class]])
		return;
	(void)serializer->copyAccelerationStructure(
	    static_cast<RgfxObjId>((uint64_t)[(RgfxResource *)sourceAccelerationStructure rgfxObjId]),
	    static_cast<RgfxObjId>(
	        (uint64_t)[(RgfxResource *)destinationAccelerationStructure rgfxObjId]));
}

- (void)writeCompactedAccelerationStructureSize:
            (id<MTLAccelerationStructure>)accelerationStructure
                                       toBuffer:(id<MTLBuffer>)buffer
                                         offset:(NSUInteger)offset
{
	[self writeCompactedAccelerationStructureSize:accelerationStructure
	                                     toBuffer:buffer
	                                       offset:offset
	                                 sizeDataType:MTLDataTypeULong];
}

// The compacted size of the host's structure is the size it was created with (the host makes its
// bytes once, at creation; a compaction changes none of them), so this writes that number, as
// Metal writes the size a compacted copy would take.
- (void)writeCompactedAccelerationStructureSize:
            (id<MTLAccelerationStructure>)accelerationStructure
                                       toBuffer:(id<MTLBuffer>)buffer
                                         offset:(NSUInteger)offset
                                   sizeDataType:(MTLDataType)sizeDataType
{
	if (accelerationStructure == nil || buffer == nil)
		return;
	if (![accelerationStructure isKindOfClass:[RgfxAccelerationStructure class]])
		return;
	if (sizeDataType != MTLDataTypeULong && sizeDataType != MTLDataTypeLong)
		return;
	const unsigned long long size = (unsigned long long)accelerationStructure.size;
	if (offset + sizeof(size) > buffer.length)
		return;
	void *contents = [buffer contents];
	if (contents == nullptr)
		return;
	memcpy((char *)contents + offset, &size, sizeof(size));
	[buffer didModifyRange:NSMakeRange(offset, sizeof(size))];
}

- (void)copyAndCompactAccelerationStructure:
            (id<MTLAccelerationStructure>)sourceAccelerationStructure
                      toAccelerationStructure:
                          (id<MTLAccelerationStructure>)destinationAccelerationStructure
{
	[self copyAccelerationStructure:sourceAccelerationStructure
	          toAccelerationStructure:destinationAccelerationStructure];
}

// --- barriers and residency ------------------------------------------------------------

- (void)updateFence:(id<MTLFence>)fence
{
}

- (void)waitForFence:(id<MTLFence>)fence
{
}

- (void)useResource:(id<MTLResource>)resource usage:(MTLResourceUsage)usage
{
}

- (void)useResources:(const id<MTLResource> __nonnull[__nonnull])resources
               count:(NSUInteger)count
               usage:(MTLResourceUsage)usage
{
}

- (void)useHeap:(id<MTLHeap>)heap
{
}

- (void)useHeaps:(const id<MTLHeap> __nonnull[__nonnull])heaps count:(NSUInteger)count
{
}

// --- counter sampling -------------------------------------------------------------------

- (nullable id<MTLCounterSampleBuffer>)sampleBuffer
{
	return _sampleBuffer;
}

- (void)setSampleBuffer:(nullable id<MTLCounterSampleBuffer>)sampleBuffer
{
	_sampleBuffer = sampleBuffer;
}

- (NSUInteger)startOfEncoderSampleIndex
{
	return _startOfEncoderSampleIndex;
}

- (void)setStartOfEncoderSampleIndex:(NSUInteger)index
{
	_startOfEncoderSampleIndex = index;
}

// The point a command buffer samples this encoder's counters at: no GPU counter query is
// carried, so a sample buffer's samples stay MTLCounterErrorValue (RgfxCommandObjects.mm).
- (void)sampleCountersInBuffer:(id<MTLCounterSampleBuffer>)sampleBuffer
                 atSampleIndex:(NSUInteger)sampleIndex
                   withBarrier:(BOOL)barrier
{
	(void)sampleBuffer;
	(void)sampleIndex;
	(void)barrier;
}

// A queue barrier the encoder waits with: the AS encoder's work is ordered by the buffer's
// own submission, so nothing is added beyond noting it here.
- (void)barrierAfterQueueStages:(MTLStages)afterQueueStages beforeStages:(MTLStages)beforeStages
{
	(void)afterQueueStages;
	(void)beforeStages;
}

- (NSUInteger)endOfEncoderSampleIndex
{
	return _endOfEncoderSampleIndex;
}

- (void)setEndOfEncoderSampleIndex:(NSUInteger)index
{
	_endOfEncoderSampleIndex = index;
}

- (MTLAccelerationStructurePassSampleBufferAttachmentDescriptor *)
    objectAtIndexedSubscript:(NSUInteger)attachmentIndex
{
	return nil;
}

- (void)setObject:
            (nullable MTLAccelerationStructurePassSampleBufferAttachmentDescriptor *)attachment
       atIndexedSubscript:(NSUInteger)attachmentIndex
{
}

- (MTLAccelerationStructurePassSampleBufferAttachmentDescriptorArray *)sampleBufferAttachments
{
	return nil;
}

@end
