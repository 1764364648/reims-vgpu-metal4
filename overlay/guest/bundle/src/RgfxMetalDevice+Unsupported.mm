/*
 * RgfxMetalDevice (Unsupported): see the header. Our own ObjC++.
 */

#import "RgfxMetalDevice+Unsupported.h"

#import <objc/runtime.h>

#import "RgfxBlockCall.h"
#import "RgfxUnsupported.h"
#import "RgfxCommandObjects.h"

// The Metal 4 core objects: the allocator, the queue and the command buffer. See the
// implementations at the end of this file for what each one is backed by on the wire.
@interface RgfxMTL4Allocator : NSObject <MTL4CommandAllocator>
- (instancetype)initWithDevice:(id<MTLDevice>)device label:(nullable NSString *)label;
@end

@interface RgfxMTL4CommandBuffer : NSObject <MTL4CommandBuffer>
- (instancetype)initWithDevice:(id<MTLDevice>)device;
// The classic command buffer the Metal 4 one records into, and its submission.
- (nullable id<MTLCommandBuffer>)rgfxClassicBuffer;
- (void)rgfxSubmit;
@end

@interface RgfxMTL4Queue : NSObject <MTL4CommandQueue>
- (instancetype)initWithDevice:(id<MTLDevice>)device label:(nullable NSString *)label;
@end

// The Metal 4 argument table: Metal 4's bindings are names (a GPU address, a resource ID),
// applied to an encoder as one table instead of one call per slot. The table records the
// names here; the encoder applying it resolves each back to the object the wire binds.
@interface RgfxMTL4ArgumentTable : NSObject <MTL4ArgumentTable>
- (instancetype)initWithDevice:(id<MTLDevice>)device label:(nullable NSString *)label;
@property (readonly) NSDictionary<NSNumber *, NSNumber *> *rgfxBufferAddresses;
@property (readonly) NSDictionary<NSNumber *, NSNumber *> *rgfxBufferIds;
@property (readonly) NSDictionary<NSNumber *, NSNumber *> *rgfxTextureIds;
@property (readonly) NSDictionary<NSNumber *, NSNumber *> *rgfxSamplerIds;
@end

// The Metal 4 compute encoder: it drives the classic compute encoder the wire already carries
// (the same RgfxEncoder op stream), and it applies an argument table by resolving its names
// to the objects the classic encoder binds.
@interface RgfxMTL4ComputeEncoder : NSObject <MTL4ComputeCommandEncoder>
- (instancetype)initWithClassicEncoder:(id<MTLComputeCommandEncoder>)encoder;
@end

// The Metal 4 render encoder: it drives the classic render encoder over a render pass the
// classic descriptor describes (the Metal 4 pass descriptor holds the same attachment
// classes), and applies an argument table per render stage.
@interface RgfxMTL4RenderEncoder : NSObject <MTL4RenderCommandEncoder>
- (instancetype)initWithClassicEncoder:(id<MTLRenderCommandEncoder>)encoder;
@end

void RgfxMTL4RegisterResource(id resource);
NSArray *RgfxMTL4Resources(void);
uint64_t RgfxMTL4ResourceAddress(id resource);
BOOL RgfxMTL4ResourceHasId(id resource, MTLResourceID resourceId);
id RgfxMTL4BufferAtAddress(uint64_t address, NSUInteger *offset);

namespace {
constexpr const char *kRayTracing = "ray tracing";
constexpr const char *kFunctionPointers = "function pointers";
constexpr const char *kMetal4 = "the Metal 4 API";
constexpr const char *kArgumentLayouts = "argument buffers of a layout object";

// Metal's refusal of a Metal 4 member on a device that answers NO to supportsFamily: of
// MTLGPUFamilyMetal4, as this one does: MTLDeviceErrorDomain's MTLDeviceErrorNotSupported (measured:
// newArchiveWithURL:error: at every URL, nil among them, macOS 26.7.1, the AMD Radeon Pro 5300M and
// the Intel UHD 630, tools/oracle/oracle_urls.m). The domain is named by its string: its symbol is
// macOS 26.4's, and the bundle loads from macOS 11 on.
NSError *metal4Refusal()
{
	return [NSError errorWithDomain:@"MTLDeviceErrorDomain"
	                           code:1 // MTLDeviceErrorNotSupported
	                       userInfo:@{NSLocalizedDescriptionKey : @"Device does not support Metal 4."}];
}
} // namespace

// The classic render pass a Metal 4 pass describes. Metal 4's pass descriptor holds the same
// attachment classes as the classic one (MTLRenderPassColorAttachmentDescriptorArray,
// MTLRenderPassDepthAttachmentDescriptor, MTLRenderPassStencilAttachmentDescriptor), so each
// attachment copies across as it stands and the pass tells the wire the same thing it always
// did: which textures, which load and store actions, which clear values.
static MTLRenderPassDescriptor *RgfxClassicPass(MTL4RenderPassDescriptor *descriptor)
{
	MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
	if (!descriptor)
		return pass;

	for (NSUInteger i = 0; i < 8; i++) {
		MTLRenderPassColorAttachmentDescriptor *source = descriptor.colorAttachments[i];
		if (source)
			pass.colorAttachments[i] = source;
	}
	if (descriptor.depthAttachment)
		pass.depthAttachment = descriptor.depthAttachment;
	if (descriptor.stencilAttachment)
		pass.stencilAttachment = descriptor.stencilAttachment;

	pass.renderTargetArrayLength = descriptor.renderTargetArrayLength;
	pass.imageblockSampleLength = descriptor.imageblockSampleLength;
	pass.threadgroupMemoryLength = descriptor.threadgroupMemoryLength;
	pass.tileWidth = descriptor.tileWidth;
	pass.tileHeight = descriptor.tileHeight;
	pass.defaultRasterSampleCount = descriptor.defaultRasterSampleCount;
	pass.renderTargetWidth = descriptor.renderTargetWidth;
	pass.renderTargetHeight = descriptor.renderTargetHeight;
	if (descriptor.rasterizationRateMap)
		pass.rasterizationRateMap = descriptor.rasterizationRateMap;
	if (descriptor.visibilityResultBuffer)
		pass.visibilityResultBuffer = descriptor.visibilityResultBuffer;
	pass.visibilityResultType = descriptor.visibilityResultType;
	return pass;
}

@implementation RgfxMetalDevice (Unsupported)

// --- ray tracing ---------------------------------------------------------------------

- (id<MTLAccelerationStructure>)newAccelerationStructureWithSize:(NSUInteger)size
{
	RGFX_UNSUPPORTED(kRayTracing);
	return nil;
}

- (id<MTLAccelerationStructure>)newAccelerationStructureWithDescriptor:
    (MTLAccelerationStructureDescriptor *)descriptor
{
	RGFX_UNSUPPORTED(kRayTracing);
	return nil;
}

// --- function pointers and dynamic libraries ------------------------------------------

- (id<MTLFunctionHandle>)functionHandleWithBinaryFunction:(id<MTL4BinaryFunction>)function
{
	RGFX_UNSUPPORTED(kFunctionPointers);
	return nil;
}

// --- pipelines the wire does not create -----------------------------------------------

- (id<MTLRenderPipelineState>)
    newRenderPipelineStateWithTileDescriptor:(MTLTileRenderPipelineDescriptor *)descriptor
                                     options:(MTLPipelineOption)options
                                  reflection:(MTLAutoreleasedRenderPipelineReflection *)reflection
                                       error:(NSError **)error
{
	if (reflection)
		*reflection = nil;
	RGFX_UNSUPPORTED_ERROR(error, "tile pipelines (no tile pipeline create on the wire)");
	return nil;
}

- (void)newRenderPipelineStateWithTileDescriptor:(MTLTileRenderPipelineDescriptor *)descriptor
                                         options:(MTLPipelineOption)options
                               completionHandler:
                                   (MTLNewRenderPipelineStateWithReflectionCompletionHandler)
                                       completionHandler
{
	NSError *error = nil;
	RGFX_UNSUPPORTED_ERROR(&error, "tile pipelines (no tile pipeline create on the wire)");
	completionHandler = [completionHandler copy];
	RgfxRunCreation(^{
		if (completionHandler)
			completionHandler(nil, nil, error);
	});
}

// --- resources the device does not make -----------------------------------------------

- (id<MTLBuffer>)newBufferWithLength:(NSUInteger)length
                             options:(MTLResourceOptions)options
             placementSparsePageSize:(MTLSparsePageSize)placementSparsePageSize
{
	RGFX_UNSUPPORTED("placement sparse buffers");
	return nil;
}

- (id<MTLTensor>)newTensorWithDescriptor:(MTLTensorDescriptor *)descriptor
                                   error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR_IN(error, "tensors", MTLTensorDomain, MTLTensorErrorInternalError);
	return nil;
}

- (id<MTLTensor>)newTensorWithDescriptor:(MTLTensorDescriptor *)descriptor
                             attachments:(MTLTensorBufferAttachments *)attachments
                                   error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR_IN(error, "tensors", MTLTensorDomain, MTLTensorErrorInternalError);
	return nil;
}

// --- counters and shader logging ------------------------------------------------------

- (id<MTLCounterSampleBuffer>)newCounterSampleBufferWithDescriptor:
                                  (MTLCounterSampleBufferDescriptor *)descriptor
                                                             error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR_IN(error, "counter sampling", MTLCounterErrorDomain,
	                          MTLCounterSampleBufferErrorInvalid);
	return nil;
}

- (id<MTLLogState>)newLogStateWithDescriptor:(MTLLogStateDescriptor *)descriptor
                                       error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR_IN(error, "shader log states (none on the wire or in the host's runtime)",
	                          MTLLogStateErrorDomain, MTLLogStateErrorInvalid);
	return nil;
}

// --- the Metal 4 API ---------------------------------------------------------------------

- (id<MTL4CommandQueue>)newMTL4CommandQueue
{
	return [[RgfxMTL4Queue alloc] initWithDevice:self label:nil];
}

- (id<MTL4CommandQueue>)newMTL4CommandQueueWithDescriptor:(MTL4CommandQueueDescriptor *)descriptor
                                                    error:(NSError **)error
{
	(void)error;
	return [[RgfxMTL4Queue alloc] initWithDevice:self label:descriptor.label];
}

- (id<MTL4CommandBuffer>)newCommandBuffer
{
	return [[RgfxMTL4CommandBuffer alloc] initWithDevice:self];
}

- (id<MTL4CommandAllocator>)newCommandAllocator
{
	return [[RgfxMTL4Allocator alloc] initWithDevice:self label:nil];
}

- (id<MTL4CommandAllocator>)newCommandAllocatorWithDescriptor:
                                (MTL4CommandAllocatorDescriptor *)descriptor
                                                        error:(NSError **)error
{
	(void)error;
	return [[RgfxMTL4Allocator alloc] initWithDevice:self label:descriptor.label];
}

- (id<MTL4Compiler>)newCompilerWithDescriptor:(MTL4CompilerDescriptor *)descriptor
                                        error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR(error, kMetal4);
	return nil;
}

- (id<MTL4ArgumentTable>)newArgumentTableWithDescriptor:(MTL4ArgumentTableDescriptor *)descriptor
                                                  error:(NSError **)error
{
	(void)error;
	return [[RgfxMTL4ArgumentTable alloc] initWithDevice:self label:descriptor.label];
}

// Metal's refusal of a device without Metal 4, at every URL (metal4Refusal).
- (id<MTL4Archive>)newArchiveWithURL:(NSURL *)url error:(NSError **)error
{
	(void)url;
	RGFX_UNSUPPORTED(kMetal4);
	if (error)
		*error = metal4Refusal();
	return nil;
}

- (id<MTL4CounterHeap>)newCounterHeapWithDescriptor:(MTL4CounterHeapDescriptor *)descriptor
                                              error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR(error, kMetal4);
	return nil;
}

- (id<MTL4PipelineDataSetSerializer>)newPipelineDataSetSerializerWithDescriptor:
    (MTL4PipelineDataSetSerializerDescriptor *)descriptor
{
	RGFX_UNSUPPORTED(kMetal4);
	return nil;
}

- (id<MTLTextureViewPool>)newTextureViewPoolWithDescriptor:(MTLResourceViewPoolDescriptor *)descriptor
                                                     error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR(error, kMetal4);
	return nil;
}

// --- the base classes' creators no header declares --------------------------------------
//
// Creators IOGPUMetalDevice and _MTLDevice implement, measured with their type encodings by
// enumerating both classes on macOS 27's x86-64 slice and on the guest's macOS 26 (each of the
// guest's is on macOS 27's list). Inherited, they build on the base device's compiler, IOGPU
// objects or OpenGL state, none of which the device has, and answer nil without an error; so
// each answers as the bundle's other unsupported members do. tests/inherited_tests.mm keeps every
// base-class creator either answered by the device or in its list of those left to the base.

// Ray tracing: acceleration structures over a buffer (`@32@0:8@16Q24`, `@40@0:8@16Q24Q32`), of a
// size at a resource index (`@32@0:8Q16Q24`) or with a descriptor (`@32@0:8Q16@24`), and
// intersection function tables (`@24@0:8@16`).
- (id<MTLAccelerationStructure>)newAccelerationStructureWithBuffer:(id<MTLBuffer>)buffer
                                                            offset:(NSUInteger)offset
{
	RGFX_UNSUPPORTED(kRayTracing);
	return nil;
}

- (id<MTLAccelerationStructure>)newAccelerationStructureWithBuffer:(id<MTLBuffer>)buffer
                                                            offset:(NSUInteger)offset
                                                     resourceIndex:(NSUInteger)resourceIndex
{
	RGFX_UNSUPPORTED(kRayTracing);
	return nil;
}

- (id<MTLAccelerationStructure>)newAccelerationStructureWithSize:(NSUInteger)size
                                                   resourceIndex:(NSUInteger)resourceIndex
{
	RGFX_UNSUPPORTED(kRayTracing);
	return nil;
}

- (id<MTLAccelerationStructure>)newAccelerationStructureWithSize:(NSUInteger)size
                                                  withDescriptor:(id)descriptor
{
	RGFX_UNSUPPORTED(kRayTracing);
	return nil;
}

- (id<MTLIntersectionFunctionTable>)newIntersectionFunctionTableWithDescriptor:(id)descriptor
{
	RGFX_UNSUPPORTED(kRayTracing);
	return nil;
}

// Dynamic libraries (`@40@0:8@16@24^@32`, `@32@0:8@16^@24` twice, `@40@0:8@16Q24^@32`) and binary
// libraries (`@40@0:8Q16@24^@32`).
- (id<MTLDynamicLibrary>)newDynamicLibrary:(id<MTLLibrary>)library
                         computeDescriptor:(id)descriptor
                                     error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR_IN(error, "dynamic libraries", MTLDynamicLibraryDomain,
	                          MTLDynamicLibraryErrorUnsupported);
	return nil;
}

- (id<MTLDynamicLibrary>)newDynamicLibraryWithDescriptor:(id)descriptor error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR_IN(error, "dynamic libraries", MTLDynamicLibraryDomain,
	                          MTLDynamicLibraryErrorUnsupported);
	return nil;
}

- (id<MTLDynamicLibrary>)newDynamicLibraryFromURL:(NSURL *)url error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR_IN(error, "dynamic libraries", MTLDynamicLibraryDomain,
	                          MTLDynamicLibraryErrorUnsupported);
	return nil;
}

- (id<MTLDynamicLibrary>)newDynamicLibraryWithURL:(NSURL *)url
                                          options:(NSUInteger)options
                                            error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR_IN(error, "dynamic libraries", MTLDynamicLibraryDomain,
	                          MTLDynamicLibraryErrorUnsupported);
	return nil;
}

// No options is refused before the URL is looked at, at every URL, nil among them, with "At least
// one option must be set." (MTLBinaryArchiveDomain 2, measured: macOS 26.7.1, the AMD Radeon Pro
// 5300M and the Intel UHD 630, and macOS 27.0.1, the M3 Max, alike, tools/oracle/oracle_urls.m).
- (id)newBinaryLibraryWithOptions:(NSUInteger)options url:(NSURL *)url error:(NSError **)error
{
	(void)url;
	if (options != 0) {
		RGFX_UNSUPPORTED_ERROR(error, "binary libraries");
		return nil;
	}
	RgfxLogUnsupported([self class], _cmd, "binary libraries");
	if (error)
		*error = [NSError errorWithDomain:MTLBinaryArchiveDomain
		                             code:MTLBinaryArchiveErrorUnexpectedElement
		                         userInfo:@{NSLocalizedDescriptionKey : @"At least one option must be set."}];
	return nil;
}

// Argument buffers of a layout (`@24@0:8@16` each): the host lays arguments out
// (RgfxArgumentEncoder.h), from their descriptors, never from a layout object of the base's.
- (id<MTLArgumentEncoder>)newArgumentEncoderWithLayout:(id)layout
{
	RGFX_UNSUPPORTED(kArgumentLayouts);
	return nil;
}

- (id<MTLArgumentEncoder>)newIndirectArgumentEncoderWithLayout:(id)layout
{
	RGFX_UNSUPPORTED(kArgumentLayouts);
	return nil;
}

- (id)newIndirectArgumentBufferLayoutWithStructType:(id)structType
{
	RGFX_UNSUPPORTED(kArgumentLayouts);
	return nil;
}

// Queues, allocators, events and assertions the wire has nothing for (`@16@0:8` each but the
// assertion's `@32@0:8q16^@24`).
- (id)newCommandQueue4
{
	// The Metal 4 queue above: the same MTL4CommandQueue the public factory makes, since
	// nothing of it differs on the wire.
	return [[RgfxMTL4Queue alloc] initWithDevice:self label:nil];
}

- (id)newDevicePoolAliasedCommandAllocator
{
	// An allocator aliased into the device's pool: the allocator here owns no memory (its
	// `allocatedSize` is 0 and its `reset` is empty), so aliasing it is the plain one.
	return [[RgfxMTL4Allocator alloc] initWithDevice:self label:nil];
}

- (id)newLateEvalEvent
{
	RGFX_UNSUPPORTED("late-evaluated events (none on the wire)");
	return nil;
}

- (id)newPerformanceStateAssertion:(NSInteger)state error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR(error, "performance state assertions (none on the wire)");
	return nil;
}

// Pipeline libraries of a file (`@32@0:8@16^@24`) and profiles (`@24@0:8Q16`).
- (id)newPipelineLibraryWithFilePath:(NSString *)filePath error:(NSError **)error
{
	RGFX_UNSUPPORTED_ERROR(error, "pipeline libraries");
	return nil;
}

- (id)newProfileWithExecutionSize:(NSUInteger)executionSize
{
	RGFX_UNSUPPORTED("profiles");
	return nil;
}

// Counters' resolve (`@40@0:8@16{_NSRange=QQ}24`), as its public form above, and a texture
// opened from a shared handle at a resource index the caller picks (`@32@0:8@16Q24`): the device
// picks each texture's resource id itself, the opened one's too (newSharedTextureWithHandle:,
// RgfxMetalDevice+Resources.mm).
- (NSData *)resolveCounters:(id<MTLCounterSampleBuffer>)buffer withRange:(NSRange)range
{
	RGFX_UNSUPPORTED("counter sampling");
	return nil;
}

- (id<MTLTexture>)newSharedTextureWithHandle:(MTLSharedTextureHandle *)sharedHandle
                           withResourceIndex:(NSUInteger)resourceIndex
{
	RGFX_UNSUPPORTED("shared textures at a resource index the caller picks");
	return nil;
}

@end

// --- the Metal 4 core objects ----------------------------------------------------------
//
// Metal 4 splits a command buffer's life in two: memory comes from an allocator, and the
// buffer is recorded without a queue, then submitted by a queue's `commit:`.
// The wire has no Metal 4 packets: it carries the classic command buffer's op stream (one
// RgfxCmdBuffer, one RgfxEncoder, submitted on its queue's ring). So each Metal 4 buffer
// here OWNS one classic buffer, taken from a classic queue of its own, and its submission
// is that buffer's `commit`. An allocator is then a token that serialises the buffers it
// serves, as Metal's allocators serialize theirs: the wire holds no per-allocator memory
// to reset, so `reset` releases what the buffers hold and nothing else.
//
// What is NOT here yet: the Metal 4 encoders. Their selectors bind through argument tables
// (`setArgumentTable:`), a binding model the classic wire does not have, so
// `renderCommandEncoderWithDescriptor:` and `computeCommandEncoder` still answer nil and
// count in the unsupported log; `commit` of a buffer with none of them runs nothing.

@implementation RgfxMTL4Allocator {
	id<MTLDevice> _device;
	NSString *_label;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device label:(nullable NSString *)label
{
	if ((self = [super init])) {
		_device = device;
		_label = [label copy];
	}
	return self;
}

- (id<MTLDevice>)device { return _device; }
- (nullable NSString *)label { return _label; }

// The wire's command memory is the classic buffer's own: the allocator hands out no heap,
// so it reports what it has allocated (none) and its reset frees nothing.
- (uint64_t)allocatedSize { return 0; }
- (void)reset {}

@end

// One classic queue per device, shared by every Metal 4 command buffer and by the Metal 4
// queues' events: the wire's submissions are ordered on one ring per queue, so giving all Metal 4
// work one queue is what makes a queue's commit, its `signalEvent:value:` and its
// `waitForEvent:value:` come in the order the caller encoded them.
static id<MTLCommandQueue> RgfxMTL4ClassicQueue(id<MTLDevice> device)
{
	id<MTLCommandQueue> queue = objc_getAssociatedObject(device, @selector(rgfxMTL4ClassicQueue));
	if (queue == nil) {
		queue = [device newCommandQueue];
		objc_setAssociatedObject(device, @selector(rgfxMTL4ClassicQueue), queue,
		                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	}
	return queue;
}

@implementation RgfxMTL4CommandBuffer {
	id<MTLDevice> _device;
	NSString *_label;
	id<MTLCommandQueue> _queue;
	id<MTLCommandBuffer> _classic;
	BOOL _recording;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
{
	if ((self = [super init])) {
		_device = device;
	}
	return self;
}

- (id<MTLDevice>)device { return _device; }
- (nullable NSString *)label { return _label; }
- (void)setLabel:(nullable NSString *)label { _label = [label copy]; }

- (void)beginCommandBufferWithAllocator:(id<MTL4CommandAllocator>)allocator
{
	(void)allocator;
	// The device's one classic queue (RgfxMTL4ClassicQueue), made at the first recording. A
	// queue is what the wire's command buffers are submitted on; the Metal 4 queue's commit
	// ends up here.
	if (!_queue)
		_queue = RgfxMTL4ClassicQueue(_device);
	_classic = [_queue commandBuffer];
	_recording = YES;
}

- (void)beginCommandBufferWithAllocator:(id<MTL4CommandAllocator>)allocator
                                options:(MTL4CommandBufferOptions *)options
{
	(void)allocator;
	(void)options;
	// The device's one classic queue (RgfxMTL4ClassicQueue), made at the first recording. A
	// queue is what the wire's command buffers are submitted on; the Metal 4 queue's commit
	// ends up here.
	if (!_queue)
		_queue = RgfxMTL4ClassicQueue(_device);
	_classic = [_queue commandBuffer];
	_recording = YES;
}

- (void)endCommandBuffer
{
	_recording = NO;
}

- (nullable id<MTL4RenderCommandEncoder>)renderCommandEncoderWithDescriptor:(MTL4RenderPassDescriptor *)descriptor
{
	if (!_classic || !_recording)
		return nil;
	id<MTLRenderCommandEncoder> classic = [_classic renderCommandEncoderWithDescriptor:RgfxClassicPass(descriptor)];
	if (!classic)
		return nil;
	return [[RgfxMTL4RenderEncoder alloc] initWithClassicEncoder:classic];
}

- (nullable id<MTL4RenderCommandEncoder>)renderCommandEncoderWithDescriptor:(MTL4RenderPassDescriptor *)descriptor
                                                                    options:(MTL4RenderEncoderOptions)options
{
	// Suspending and resuming passes record on one encoder in the wire's model; the options
	// name a parallel split the classic command buffer does not carry, so each records its own.
	(void)options;
	return [self renderCommandEncoderWithDescriptor:descriptor];
}

- (nullable id<MTL4ComputeCommandEncoder>)computeCommandEncoder
{
	if (!_classic || !_recording)
		return nil;
	id<MTLComputeCommandEncoder> classic = [_classic computeCommandEncoder];
	if (!classic)
		return nil;
	return [[RgfxMTL4ComputeEncoder alloc] initWithClassicEncoder:classic];
}

- (nullable id<MTL4MachineLearningCommandEncoder>)machineLearningCommandEncoder
{
	RGFX_UNSUPPORTED("the Metal 4 machine learning encoders");
	return nil;
}

- (void)useResidencySet:(id<MTLResidencySet>)residencySet
{
	(void)residencySet;
}

- (void)useResidencySets:(const id<MTLResidencySet> _Nonnull[_Nonnull])residencySets
                   count:(NSUInteger)count
{
	(void)residencySets;
	(void)count;
}

- (void)pushDebugGroup:(NSString *)string
{
	[_classic pushDebugGroup:string];
}

- (void)popDebugGroup
{
	[_classic popDebugGroup];
}

- (void)writeTimestampIntoHeap:(id<MTL4CounterHeap>)counterHeap atIndex:(NSUInteger)index
{
	(void)counterHeap;
	(void)index;
	RGFX_UNSUPPORTED("Metal 4 counter heaps");
}

- (void)resolveCounterHeap:(id<MTL4CounterHeap>)counterHeap
                  withRange:(NSRange)range
                 intoBuffer:(MTL4BufferRange)bufferRange
                  waitFence:(nullable id<MTLFence>)fenceToWait
                updateFence:(nullable id<MTLFence>)fenceToUpdate
{
	(void)counterHeap;
	(void)range;
	(void)bufferRange;
	(void)fenceToWait;
	(void)fenceToUpdate;
	RGFX_UNSUPPORTED("Metal 4 counter heaps");
}

- (nullable id<MTLCommandBuffer>)rgfxClassicBuffer { return _classic; }

// The Metal 4 queue's submission of this buffer: end the recording, then commit the classic
// buffer the wire carries. Metal commits what `endCommandBuffer` left; so does this.
- (void)rgfxSubmit
{
	if (!_classic)
		return;
	_recording = NO;
	[_classic commit];
	_classic = nil;
}

@end

@implementation RgfxMTL4Queue {
	id<MTLDevice> _device;
	NSString *_label;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device label:(nullable NSString *)label
{
	if ((self = [super init])) {
		_device = device;
		_label = [label copy];
	}
	return self;
}

- (id<MTLDevice>)device { return _device; }
- (nullable NSString *)label { return _label; }

- (void)commit:(const id<MTL4CommandBuffer> _Nonnull[_Nonnull])commandBuffers
         count:(NSUInteger)count
{
	for (NSUInteger i = 0; i < count; i++) {
		id<MTL4CommandBuffer> buffer = commandBuffers[i];
		if ([buffer isKindOfClass:[RgfxMTL4CommandBuffer class]])
			[(RgfxMTL4CommandBuffer *)buffer rgfxSubmit];
	}
}

- (void)commit:(const id<MTL4CommandBuffer> _Nonnull[_Nonnull])commandBuffers
         count:(NSUInteger)count
       options:(MTL4CommitOptions *)options
{
	(void)options;
	for (NSUInteger i = 0; i < count; i++) {
		id<MTL4CommandBuffer> buffer = commandBuffers[i];
		if ([buffer isKindOfClass:[RgfxMTL4CommandBuffer class]])
			[(RgfxMTL4CommandBuffer *)buffer rgfxSubmit];
	}
}

- (void)signalEvent:(id<MTLEvent>)event value:(uint64_t)value
{
	// The queue signals on the GPU's timeline: an empty classic command buffer that carries the
	// one op is what the wire's event is (RgfxCommandObjects' encodeSignalEvent:value:).
	id<MTLCommandBuffer> buffer = [RgfxMTL4ClassicQueue(_device) commandBuffer];
	[buffer encodeSignalEvent:event value:value];
	[buffer commit];
}

- (void)waitForEvent:(id<MTLEvent>)event value:(uint64_t)value
{
	id<MTLCommandBuffer> buffer = [RgfxMTL4ClassicQueue(_device) commandBuffer];
	[buffer encodeWaitForEvent:event value:value];
	[buffer commit];
}

- (void)signalDrawable:(id<MTLDrawable>)drawable
{
	(void)drawable;
	RGFX_UNSUPPORTED("the Metal 4 queue's drawables");
}

- (void)waitForDrawable:(id<MTLDrawable>)drawable
{
	(void)drawable;
	RGFX_UNSUPPORTED("the Metal 4 queue's drawables");
}

- (void)addResidencySet:(id<MTLResidencySet>)residencySet { (void)residencySet; }
- (void)addResidencySets:(const id<MTLResidencySet> _Nonnull[_Nonnull])residencySets
                   count:(NSUInteger)count
{
	(void)residencySets;
	(void)count;
}
- (void)removeResidencySet:(id<MTLResidencySet>)residencySet { (void)residencySet; }
- (void)removeResidencySets:(const id<MTLResidencySet> _Nonnull[_Nonnull])residencySets
                       count:(NSUInteger)count
{
	(void)residencySets;
	(void)count;
}

- (void)updateTextureMappings:(id<MTLTexture>)texture
                         heap:(nullable id<MTLHeap>)heap
                   operations:(const MTL4UpdateSparseTextureMappingOperation [_Nonnull])operations
                        count:(NSUInteger)count
{
	(void)texture;
	(void)heap;
	(void)operations;
	(void)count;
	RGFX_UNSUPPORTED("Metal 4's texture mappings");
}

- (void)copyTextureMappingsFromTexture:(id<MTLTexture>)sourceTexture
                            toTexture:(id<MTLTexture>)destinationTexture
                           operations:(const MTL4CopySparseTextureMappingOperation [_Nonnull])operations
                                count:(NSUInteger)count
{
	(void)sourceTexture;
	(void)destinationTexture;
	(void)operations;
	(void)count;
	RGFX_UNSUPPORTED("Metal 4's texture mappings");
}

- (void)updateBufferMappings:(id<MTLBuffer>)buffer
                        heap:(nullable id<MTLHeap>)heap
                  operations:(const MTL4UpdateSparseBufferMappingOperation [_Nonnull])operations
                       count:(NSUInteger)count
{
	(void)buffer;
	(void)heap;
	(void)operations;
	(void)count;
	RGFX_UNSUPPORTED("Metal 4's buffer mappings");
}

- (void)copyBufferMappingsFromBuffer:(id<MTLBuffer>)sourceBuffer
                            toBuffer:(id<MTLBuffer>)destinationBuffer
                          operations:(const MTL4CopySparseBufferMappingOperation [_Nonnull])operations
                               count:(NSUInteger)count
{
	(void)sourceBuffer;
	(void)destinationBuffer;
	(void)operations;
	(void)count;
	RGFX_UNSUPPORTED("Metal 4's buffer mappings");
}

@end

// --- the Metal 4 argument table ----------------------------------------------------------
//
// A table records the names Metal 4 binds by: a GPU address for a buffer slot, a resource ID
// for a texture or sampler slot. Applying a table is the wire's per-slot calls, so the
// encoder resolving it (RgfxMTL4ComputeEncoder) looks each name up in the resources the
// bundle has made (RgfxMTL4Resources) and binds the object the wire carries.

// The object a GPU address names, and its offset inside that object.
static id<MTLBuffer> RgfxMTL4BufferForAddress(uint64_t address, NSUInteger *offset)
{
	if (offset)
		*offset = 0;
	if (address == 0)
		return nil;
	for (id resource in RgfxMTL4Resources()) {
		if (![resource conformsToProtocol:@protocol(MTLBuffer)])
			continue;
		uint64_t base = RgfxMTL4ResourceAddress(resource);
		if (base == 0 || address < base)
			continue;
		// A GPU address inside the buffer's range names it, at that offset.
		uint64_t length = [(id<MTLBuffer>)resource length];
		if (address - base < length) {
			if (offset)
				*offset = (NSUInteger)(address - base);
			return (id<MTLBuffer>)resource;
		}
	}
	return nil;
}

// The object a resource ID names.
static id RgfxMTL4ObjectForResourceId(MTLResourceID resourceId)
{
	if (resourceId._impl == 0)
		return nil;
	for (id resource in RgfxMTL4Resources()) {
		if (RgfxMTL4ResourceHasId(resource, resourceId))
			return resource;
	}
	return nil;
}

@implementation RgfxMTL4ArgumentTable {
	id<MTLDevice> _device;
	NSString *_label;
	NSMutableDictionary<NSNumber *, NSNumber *> *_bufferAddresses;
	NSMutableDictionary<NSNumber *, NSNumber *> *_bufferIds;
	NSMutableDictionary<NSNumber *, NSNumber *> *_textureIds;
	NSMutableDictionary<NSNumber *, NSNumber *> *_samplerIds;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device label:(nullable NSString *)label
{
	if ((self = [super init])) {
		_device = device;
		_label = [label copy];
		_bufferAddresses = [NSMutableDictionary dictionary];
		_bufferIds = [NSMutableDictionary dictionary];
		_textureIds = [NSMutableDictionary dictionary];
		_samplerIds = [NSMutableDictionary dictionary];
	}
	return self;
}

- (id<MTLDevice>)device { return _device; }
- (nullable NSString *)label { return _label; }

- (void)setAddress:(MTLGPUAddress)gpuAddress atIndex:(NSUInteger)bindingIndex
{
	_bufferAddresses[@(bindingIndex)] = @((uint64_t)gpuAddress);
	[_bufferIds removeObjectForKey:@(bindingIndex)];
}

- (void)setAddress:(MTLGPUAddress)gpuAddress
    attributeStride:(NSUInteger)stride
            atIndex:(NSUInteger)bindingIndex
{
	(void)stride;
	[self setAddress:gpuAddress atIndex:bindingIndex];
}

- (void)setResource:(MTLResourceID)resourceID atBufferIndex:(NSUInteger)bindingIndex
{
	_bufferIds[@(bindingIndex)] = @(resourceID._impl);
	[_bufferAddresses removeObjectForKey:@(bindingIndex)];
}

- (void)setTexture:(MTLResourceID)resourceID atIndex:(NSUInteger)bindingIndex
{
	_textureIds[@(bindingIndex)] = @(resourceID._impl);
}

- (void)setSamplerState:(MTLResourceID)resourceID atIndex:(NSUInteger)bindingIndex
{
	_samplerIds[@(bindingIndex)] = @(resourceID._impl);
}

- (NSDictionary<NSNumber *, NSNumber *> *)rgfxBufferAddresses { return _bufferAddresses; }
- (NSDictionary<NSNumber *, NSNumber *> *)rgfxBufferIds { return _bufferIds; }
- (NSDictionary<NSNumber *, NSNumber *> *)rgfxTextureIds { return _textureIds; }
- (NSDictionary<NSNumber *, NSNumber *> *)rgfxSamplerIds { return _samplerIds; }

@end

// --- the Metal 4 compute encoder --------------------------------------------------------
//
// It drives the classic compute encoder the wire already carries: the pipeline, the table's
// bindings and the dispatch all become the classic selectors' op stream, so a Metal 4 compute
// pass reaches the host through the same packets every other pass uses.
// Selectors with no classic twin are forwarded to the classic encoder's own (the copies and
// fills Metal 4 moved into the compute encoder), and those the classic one lacks are counted.

@implementation RgfxMTL4ComputeEncoder {
	id<MTLComputeCommandEncoder> _classic;
	id<MTLComputePipelineState> _pipeline;
}

- (instancetype)initWithClassicEncoder:(id<MTLComputeCommandEncoder>)encoder
{
	if ((self = [super init])) {
		_classic = encoder;
	}
	return self;
}

- (MTLStages)stages { return MTLStageDispatch; }

- (void)setComputePipelineState:(id<MTLComputePipelineState>)state
{
	_pipeline = state;
	[_classic setComputePipelineState:state];
}

- (void)setArgumentTable:(nullable id<MTL4ArgumentTable>)argumentTable
{
	if (![argumentTable isKindOfClass:[RgfxMTL4ArgumentTable class]]) {
		if (argumentTable)
			RGFX_UNSUPPORTED("argument tables of another device's object");
		return;
	}
	RgfxMTL4ArgumentTable *table = (RgfxMTL4ArgumentTable *)argumentTable;

	for (NSNumber *slot in table.rgfxBufferAddresses) {
		NSUInteger offset = 0;
		id<MTLBuffer> buffer = RgfxMTL4BufferForAddress(table.rgfxBufferAddresses[slot].unsignedLongLongValue, &offset);
		if (buffer)
			[_classic setBuffer:buffer offset:offset atIndex:slot.unsignedIntegerValue];
	}
	for (NSNumber *slot in table.rgfxBufferIds) {
		id object = RgfxMTL4ObjectForResourceId((MTLResourceID){ table.rgfxBufferIds[slot].unsignedLongLongValue });
		if ([object conformsToProtocol:@protocol(MTLBuffer)])
			[_classic setBuffer:(id<MTLBuffer>)object offset:0 atIndex:slot.unsignedIntegerValue];
	}
	for (NSNumber *slot in table.rgfxTextureIds) {
		id object = RgfxMTL4ObjectForResourceId((MTLResourceID){ table.rgfxTextureIds[slot].unsignedLongLongValue });
		if ([object conformsToProtocol:@protocol(MTLTexture)])
			[_classic setTexture:(id<MTLTexture>)object atIndex:slot.unsignedIntegerValue];
	}
	for (NSNumber *slot in table.rgfxSamplerIds) {
		id object = RgfxMTL4ObjectForResourceId((MTLResourceID){ table.rgfxSamplerIds[slot].unsignedLongLongValue });
		if ([object conformsToProtocol:@protocol(MTLSamplerState)])
			[_classic setSamplerState:(id<MTLSamplerState>)object atIndex:slot.unsignedIntegerValue];
	}
}

- (void)setThreadgroupMemoryLength:(NSUInteger)length atIndex:(NSUInteger)index
{
	[_classic setThreadgroupMemoryLength:length atIndex:index];
}

- (void)setImageblockWidth:(NSUInteger)width height:(NSUInteger)height
{
	(void)width;
	(void)height;
}

- (void)dispatchThreadgroups:(MTLSize)threadgroupsPerGrid
        threadsPerThreadgroup:(MTLSize)threadsPerThreadgroup
{
	[_classic dispatchThreadgroups:threadgroupsPerGrid threadsPerThreadgroup:threadsPerThreadgroup];
}

// Metal 4 dispatches by threads; the wire dispatches by threadgroups, so the groups are the
// threads divided over the threadgroup, rounded up as Metal's own dispatch does.
- (void)dispatchThreads:(MTLSize)threadsPerGrid
   threadsPerThreadgroup:(MTLSize)threadsPerThreadgroup
{
	MTLSize groups;
	groups.width = (threadsPerGrid.width + threadsPerThreadgroup.width - 1) / threadsPerThreadgroup.width;
	groups.height = (threadsPerGrid.height + threadsPerThreadgroup.height - 1) / threadsPerThreadgroup.height;
	groups.depth = (threadsPerGrid.depth + threadsPerThreadgroup.depth - 1) / threadsPerThreadgroup.depth;
	[_classic dispatchThreadgroups:groups threadsPerThreadgroup:threadsPerThreadgroup];
}

- (void)dispatchThreadgroupsWithIndirectBuffer:(MTLGPUAddress)indirectBuffer
                        threadsPerThreadgroup:(MTLSize)threadsPerThreadgroup
{
	// The address is resolved back to the buffer and offset the classic encoder takes
	// (RgfxMTL4BufferAtAddress): the wire's dispatch carries that pair, not an address.
	NSUInteger offset = 0;
	id<MTLBuffer> buffer = RgfxMTL4BufferAtAddress(indirectBuffer, &offset);
	if (buffer == nil)
		return;
	[_classic dispatchThreadgroupsWithIndirectBuffer:buffer
	                            indirectBufferOffset:offset
	                             threadsPerThreadgroup:threadsPerThreadgroup];
}

- (void)dispatchThreadsWithIndirectBuffer:(MTLGPUAddress)indirectBuffer
                   threadsPerThreadgroup:(MTLSize)threadsPerThreadgroup
{
	// Metal's threads-per-grid form, whose indirect arguments the GPU divides by the threadgroup
	// size; the classic encoder has only the threadgroups form, so nothing is encoded.
	(void)indirectBuffer;
	(void)threadsPerThreadgroup;
	RGFX_UNSUPPORTED("Metal 4's indirect dispatches by GPU address");
}

- (void)endEncoding
{
	[_classic endEncoding];
}

- (BOOL)respondsToSelector:(SEL)selector
{
	return [super respondsToSelector:selector] || [_classic respondsToSelector:selector];
}

- (id)forwardingTargetForSelector:(SEL)selector
{
	if ([_classic respondsToSelector:selector])
		return _classic;
	return nil;
}

@end

// --- the Metal 4 render encoder ---------------------------------------------------------
//
// A Metal 4 render pass becomes a classic one (RgfxClassicPass), so the draws and state calls
// it encodes are the classic render encoder's own op stream. What differs is the binding
// model: a table binds by name for the stages the app names, and the encoder turns each of
// those into the stage's per-slot classic call.

@implementation RgfxMTL4RenderEncoder {
	id<MTLRenderCommandEncoder> _classic;
}

- (instancetype)initWithClassicEncoder:(id<MTLRenderCommandEncoder>)encoder
{
	if ((self = [super init])) {
		_classic = encoder;
	}
	return self;
}

- (MTLStages)stages { return MTLStageVertex | MTLStageFragment; }

- (void)setArgumentTable:(nullable id<MTL4ArgumentTable>)argumentTable
                atStages:(MTLRenderStages)renderStages
{
	if (![argumentTable isKindOfClass:[RgfxMTL4ArgumentTable class]]) {
		if (argumentTable)
			RGFX_UNSUPPORTED("argument tables of another device's object");
		return;
	}
	RgfxMTL4ArgumentTable *table = (RgfxMTL4ArgumentTable *)argumentTable;

	for (NSNumber *slot in table.rgfxBufferAddresses) {
		NSUInteger offset = 0;
		id<MTLBuffer> buffer = RgfxMTL4BufferForAddress(table.rgfxBufferAddresses[slot].unsignedLongLongValue, &offset);
		if (!buffer)
			continue;
		if (renderStages & MTLRenderStageVertex)
			[_classic setVertexBuffer:buffer offset:offset atIndex:slot.unsignedIntegerValue];
		if (renderStages & MTLRenderStageFragment)
			[_classic setFragmentBuffer:buffer offset:offset atIndex:slot.unsignedIntegerValue];
		if (renderStages & MTLRenderStageTile)
			[_classic setTileBuffer:buffer offset:offset atIndex:slot.unsignedIntegerValue];
	}
	for (NSNumber *slot in table.rgfxBufferIds) {
		id object = RgfxMTL4ObjectForResourceId((MTLResourceID){ table.rgfxBufferIds[slot].unsignedLongLongValue });
		if (![object conformsToProtocol:@protocol(MTLBuffer)])
			continue;
		id<MTLBuffer> buffer = (id<MTLBuffer>)object;
		if (renderStages & MTLRenderStageVertex)
			[_classic setVertexBuffer:buffer offset:0 atIndex:slot.unsignedIntegerValue];
		if (renderStages & MTLRenderStageFragment)
			[_classic setFragmentBuffer:buffer offset:0 atIndex:slot.unsignedIntegerValue];
		if (renderStages & MTLRenderStageTile)
			[_classic setTileBuffer:buffer offset:0 atIndex:slot.unsignedIntegerValue];
	}
	for (NSNumber *slot in table.rgfxTextureIds) {
		id object = RgfxMTL4ObjectForResourceId((MTLResourceID){ table.rgfxTextureIds[slot].unsignedLongLongValue });
		if (![object conformsToProtocol:@protocol(MTLTexture)])
			continue;
		id<MTLTexture> texture = (id<MTLTexture>)object;
		if (renderStages & MTLRenderStageVertex)
			[_classic setVertexTexture:texture atIndex:slot.unsignedIntegerValue];
		if (renderStages & MTLRenderStageFragment)
			[_classic setFragmentTexture:texture atIndex:slot.unsignedIntegerValue];
		if (renderStages & MTLRenderStageTile)
			[_classic setTileTexture:texture atIndex:slot.unsignedIntegerValue];
	}
	for (NSNumber *slot in table.rgfxSamplerIds) {
		id object = RgfxMTL4ObjectForResourceId((MTLResourceID){ table.rgfxSamplerIds[slot].unsignedLongLongValue });
		if (![object conformsToProtocol:@protocol(MTLSamplerState)])
			continue;
		id<MTLSamplerState> sampler = (id<MTLSamplerState>)object;
		if (renderStages & MTLRenderStageVertex)
			[_classic setVertexSamplerState:sampler atIndex:slot.unsignedIntegerValue];
		if (renderStages & MTLRenderStageFragment)
			[_classic setFragmentSamplerState:sampler atIndex:slot.unsignedIntegerValue];
		if (renderStages & MTLRenderStageTile)
			[_classic setTileSamplerState:sampler atIndex:slot.unsignedIntegerValue];
	}
}

- (void)endEncoding
{
	[_classic endEncoding];
}

- (BOOL)respondsToSelector:(SEL)selector
{
	return [super respondsToSelector:selector] || [_classic respondsToSelector:selector];
}

- (id)forwardingTargetForSelector:(SEL)selector
{
	if ([_classic respondsToSelector:selector])
		return _classic;
	return nil;
}

@end
