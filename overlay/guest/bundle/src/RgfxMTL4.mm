/*
 * RgfxMTL4.mm: the Metal 4 facade over Metal 3. See RgfxMTL4.h.
 */

#import "RgfxMTL4.h"

#include "RgfxLog.hpp"
#include "RgfxResource.h"
#include "reims_graphics_wire.h"

#include <atomic>

// Metal 4 对象（分配器、argument table）的 wire id：它们不在宿主的对象表里（没有 MTLResource
// 的身份），所以 id 走自己的区段，前缀 "MTL4"，不会撞上序列化器分配的 objId。
static uint64_t RgfxMtl4ObjectId(void)
{
	static std::atomic<uint64_t> next{1};
	return (0x4D544C34ull << 32) | next.fetch_add(1, std::memory_order_relaxed);
}

static uint64_t RgfxMtl4AllocatorId(void)
{
	return RgfxMtl4ObjectId();
}

// Metal 4 的一个 op 落在哪个命令缓冲上：设备共享队列上的一个（RgfxMTL4CommandBuffer），由调用者
// commit。设备没有队列时为 nil。
static id<RgfxMtl4Sink> RgfxMtl4OpBuffer(id<MTLDevice> device)
{
	id<MTLCommandQueue> queue = [RgfxMTL4CommandBuffer rgfxSharedQueueForDevice:device];
	if (queue == nil)
		return nil;
	id<MTLCommandBuffer> cb = [queue commandBuffer];
	if (![cb respondsToSelector:@selector(rgfxMtl4AllocatorReset:generation:)])
		return nil;
	return (id<RgfxMtl4Sink>)cb;
}

@implementation RgfxMTL4CommandAllocator {
	id<MTLDevice> _device;
	NSString *_label;
	uint64_t _size;
	uint64_t _objId;
	uint64_t _generation;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
                         label:(nullable NSString *)label
                          size:(uint64_t)size
{
	self = [super init];
	if (self != nil) {
		_device = device;
		_label = [label copy];
		_size = size;
		_objId = RgfxMtl4AllocatorId();
		_generation = 0;
	}
	return self;
}

- (uint64_t)rgfxObjId
{
	return _objId;
}

- (uint64_t)rgfxGeneration
{
	return _generation;
}

- (id<MTLDevice>)device
{
	return _device;
}

- (nullable NSString *)label
{
	return _label;
}

- (uint64_t)allocatedSize
{
	return _size;
}

// reset：它这一代分配的缓冲都作废。宿主按 allocator_obj_id 回收它背后的命令池，代际跟着加一
// （RGFX_OP_MTL4_ALLOCATOR_RESET）。
- (void)reset
{
	_generation += 1;
	id<RgfxMtl4Sink> cb = RgfxMtl4OpBuffer(_device);
	if (cb == nil) {
		rgfxLogLine(@"RGFX: MT4 allocator reset: 设备没有可用的命令队列，宿主未收到复位");
		return;
	}
	[cb rgfxMtl4AllocatorReset:_objId generation:_generation];
	[(id<MTLCommandBuffer>)cb commit];
}

@end

@implementation RgfxMTL4ArgumentTable {
	id<MTLDevice> _device;
	NSString *_label;
	uint64_t _objId;
	// 各绑定点上记下的值：buffer 槽的 resource 是宿主编号的资源 id（setResource:）或 GPU 地址
	// （setAddress:），另带 offset/length；texture 与 sampler 槽只有资源 id。表按槽位送到宿主，
	// 宿主按 id/地址在自己的对象里解回去——表的设备地址在宿主那边没有对应内存。
	NSMutableDictionary<NSNumber *, NSDictionary *> *_buffers;
	NSMutableDictionary<NSNumber *, NSDictionary *> *_textures;
	NSMutableDictionary<NSNumber *, NSDictionary *> *_samplers;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
                         label:(nullable NSString *)label
{
	self = [super init];
	if (self != nil) {
		_device = device;
		_label = [label copy];
		_objId = RgfxMtl4ObjectId();
		_buffers = [NSMutableDictionary dictionary];
		_textures = [NSMutableDictionary dictionary];
		_samplers = [NSMutableDictionary dictionary];
	}
	return self;
}

- (uint64_t)rgfxObjId
{
	return _objId;
}

- (id<MTLDevice>)device
{
	return _device;
}

- (nullable NSString *)label
{
	return _label;
}

- (void)setAddress:(MTLGPUAddress)gpuAddress atIndex:(NSUInteger)index
{
	_buffers[@(index)] = @{@"res": @(gpuAddress), @"off": @0, @"len": @0};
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
	_buffers[@(bindingIndex)] = @{@"res": @(resourceID._impl), @"off": @0, @"len": @0};
}

- (void)setTexture:(MTLResourceID)resourceID atIndex:(NSUInteger)bindingIndex
{
	_textures[@(bindingIndex)] = @{@"res": @(resourceID._impl), @"off": @0, @"len": @0};
}

- (void)setSamplerState:(MTLResourceID)resourceID atIndex:(NSUInteger)bindingIndex
{
	_samplers[@(bindingIndex)] = @{@"res": @(resourceID._impl), @"off": @0, @"len": @0};
}

- (void)rgfxEmitSlotsTo:(id<RgfxMtl4Sink>)sink
                  stage:(uint64_t)stage
                 stages:(uint64_t)stages
{
	NSArray<NSMutableDictionary *> *kinds = @[ _buffers, _textures, _samplers ];
	const uint64_t wireKinds[3] = {RGFX_MTL4_BIND_BUFFER, RGFX_MTL4_BIND_TEXTURE,
	                               RGFX_MTL4_BIND_SAMPLER};
	for (NSUInteger k = 0; k < kinds.count; k++) {
		NSMutableDictionary *slots = kinds[k];
		for (NSNumber *index in slots) {
			NSDictionary *slot = slots[index];
			[sink rgfxMtl4SetArgumentTable:_objId
			                         stage:stage
			                          kind:wireKinds[k]
			                         index:index.unsignedLongLongValue
			                      resource:[slot[@"res"] unsignedLongLongValue]
			                        offset:[slot[@"off"] unsignedLongLongValue]
			                        length:stages];
		}
	}
}

@end

@implementation RgfxMTL4CommandQueue {
	id<MTLCommandQueue> _queue;
	NSString *_label;
	NSMutableArray<id<MTLResidencySet>> *_residencySets;
}

- (instancetype)initWithQueue:(id<MTLCommandQueue>)queue
{
	self = [super init];
	if (self != nil) {
		_queue = queue;
		_label = [queue.label copy];
		_residencySets = [NSMutableArray array];
	}
	return self;
}

- (id<MTLCommandQueue>)rgfxBaseQueue
{
	return _queue;
}

- (id<MTLDevice>)device
{
	return _queue.device;
}

- (nullable NSString *)label
{
	return _label;
}

// 把这一批 MTL4 命令缓冲挨个提交到它架着的那条 Metal 3 队列上。
- (void)commit:(const id<MTL4CommandBuffer> _Nonnull[_Nonnull])commandBuffers count:(NSUInteger)count
{
	for (NSUInteger i = 0; i < count; i++) {
		id<MTL4CommandBuffer> buffer = commandBuffers[i];
		if ([buffer isKindOfClass:[RgfxMTL4CommandBuffer class]])
			[(RgfxMTL4CommandBuffer *)buffer rgfxCommit];
		else
			rgfxLogLine(@"RGFX: MT4 commit: 不是我们的命令缓冲，跳过");
	}
}

- (void)commit:(const id<MTL4CommandBuffer> _Nonnull[_Nonnull])commandBuffers
         count:(NSUInteger)count
       options:(MTL4CommitOptions *)options
{
	(void)options;
	[self commit:commandBuffers count:count];
}

// signal/wait：Metal 4 的时间线在这一层是真的——它作为 group 5 的 op 上 wire
// （RGFX_OP_MTL4_TIMELINE_SIGNAL / _WAIT），由宿主按时间线语义挂在它自己的队列上，而不是
// 靠一条空的三代命令缓冲去 encodeSignalEvent。
- (void)signalEvent:(id<MTLEvent>)event value:(uint64_t)value
{
	uint64_t semaphore = RgfxResourceId(event);
	if (semaphore == 0) {
		rgfxLogLine(@"RGFX: MT4 signalEvent: 事件不是本栈的对象，未上 wire");
		return;
	}
	id<RgfxMtl4Sink> sink = RgfxMtl4OpBuffer(_queue.device);
	if (sink == nil) {
		rgfxLogLine(@"RGFX: MT4 signalEvent: 设备没有可用的命令队列");
		return;
	}
	[sink rgfxMtl4TimelineSignal:semaphore value:value];
	[(id<MTLCommandBuffer>)sink commit];
}

- (void)waitForEvent:(id<MTLEvent>)event value:(uint64_t)value
{
	uint64_t semaphore = RgfxResourceId(event);
	if (semaphore == 0) {
		rgfxLogLine(@"RGFX: MT4 waitForEvent: 事件不是本栈的对象，未上 wire");
		return;
	}
	id<RgfxMtl4Sink> sink = RgfxMtl4OpBuffer(_queue.device);
	if (sink == nil) {
		rgfxLogLine(@"RGFX: MT4 waitForEvent: 设备没有可用的命令队列");
		return;
	}
	[sink rgfxMtl4TimelineWait:semaphore value:value];
	[(id<MTLCommandBuffer>)sink commit];
}

// drawable 的信号/等待在这套栈里没有呈现通路（没有 CAMetalLayer 的 drawable 后端），如实跳过。
- (void)signalDrawable:(id<MTLDrawable>)drawable
{
	(void)drawable;
	rgfxLogLine(@"RGFX: MT4 signalDrawable: 本栈没有 drawable 呈现通路，跳过");
}

- (void)waitForDrawable:(id<MTLDrawable>)drawable
{
	(void)drawable;
}

- (void)addResidencySet:(id<MTLResidencySet>)residencySet
{
	[_residencySets addObject:residencySet];
}

- (void)addResidencySets:(const id<MTLResidencySet> _Nonnull[_Nonnull])residencySets
                   count:(NSUInteger)count
{
	for (NSUInteger i = 0; i < count; i++)
		[_residencySets addObject:residencySets[i]];
}

- (void)removeResidencySet:(id<MTLResidencySet>)residencySet
{
	[_residencySets removeObject:residencySet];
}

- (void)removeResidencySets:(const id<MTLResidencySet> _Nonnull[_Nonnull])residencySets
                      count:(NSUInteger)count
{
	for (NSUInteger i = 0; i < count; i++)
		[_residencySets removeObject:residencySets[i]];
}

// 页映射的更新是稀疏纹理/堆才有的动作，这套栈没有页表后端。
- (void)updateTextureMappings:(id<MTLTexture>)texture
{
	(void)texture;
}

- (void)copyTextureMappingsFromTexture:(id<MTLTexture>)sourceTexture
{
	(void)sourceTexture;
}

- (void)updateBufferMappings:(id<MTLBuffer>)buffer
{
	(void)buffer;
}

- (void)copyBufferMappingsFromBuffer:(id<MTLBuffer>)sourceBuffer
{
	(void)sourceBuffer;
}

@end

@implementation RgfxMTL4CommandBuffer {
	id<MTLDevice> _device;
	NSString *_label;
	id<MTLCommandBuffer> _base;
	BOOL _committed;
	// 这条缓冲归哪个分配器的哪一代：begin 时记下，end 时送出去，宿主按代际判定它是不是死缓冲。
	uint64_t _allocatorObjId;
	uint64_t _allocatorGeneration;
	BOOL _ended;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
{
	self = [super init];
	if (self != nil) {
		_device = device;
		_committed = NO;
	}
	return self;
}

- (id<MTLDevice>)device
{
	return _device;
}

- (nullable NSString *)label
{
	return _label;
}

- (void)setLabel:(nullable NSString *)label
{
	_label = [label copy];
}

- (nullable id<MTLCommandBuffer>)rgfxBaseBuffer
{
	return _base;
}

- (BOOL)rgfxCommit
{
	if (_base == nil || _committed)
		return NO;
	[_base commit];
	_committed = YES;
	return YES;
}

// begin：真正的 Metal 3 命令缓冲从"这条 MTL4 队列架着的那条队列"上出，保证 commit 的队列一致。
// 同时把这条缓冲归到 allocator 的那一代（RGFX_OP_MTL4_COMMAND_BUFFER_BEGIN）：宿主据此判定
// 死活——代际已被之后的 reset 越过的缓冲在宿主那边直接拒收，不会照样跑它的命令。
- (void)beginCommandBufferWithAllocator:(id<MTL4CommandAllocator>)allocator
{
	id<MTLCommandQueue> queue = [RgfxMTL4CommandBuffer rgfxSharedQueueForDevice:_device];
	if (queue == nil) {
		rgfxLogLine(@"RGFX: MT4 beginCommandBuffer: 设备没有可用的 Metal 3 队列");
		return;
	}
	_base = [queue commandBuffer];
	_committed = NO;
	_ended = NO;
	_allocatorObjId = 0;
	_allocatorGeneration = 0;
	if (_label != nil)
		_base.label = _label;
	if ([allocator isKindOfClass:[RgfxMTL4CommandAllocator class]]) {
		RgfxMTL4CommandAllocator *owner = (RgfxMTL4CommandAllocator *)allocator;
		_allocatorObjId = owner.rgfxObjId;
		_allocatorGeneration = owner.rgfxGeneration;
	}
	if (_allocatorObjId != 0 &&
	    [_base respondsToSelector:@selector(rgfxMtl4CommandBufferBegin:generation:)])
		[(id<RgfxMtl4Sink>)_base rgfxMtl4CommandBufferBegin:_allocatorObjId
		                                          generation:_allocatorGeneration];
}

- (void)beginCommandBufferWithAllocator:(id<MTL4CommandAllocator>)allocator
                                options:(MTL4CommandBufferOptions *)options
{
	(void)options;
	[self beginCommandBufferWithAllocator:allocator];
}

// end：命令写完了（RGFX_OP_MTL4_COMMAND_BUFFER_END），带着它开始时的分配器代际。宿主用它
// 核对这条缓冲属于哪一代，也用它把"begin 与 end 不配对"当坏流报出来。
- (void)endCommandBuffer
{
	if (_ended)
		return;
	_ended = YES;
	if (_allocatorObjId != 0 && _base != nil &&
	    [_base respondsToSelector:@selector(rgfxMtl4CommandBufferEnd:generation:)])
		[(id<RgfxMtl4Sink>)_base rgfxMtl4CommandBufferEnd:_allocatorObjId
		                                        generation:_allocatorGeneration];
}

// MTL4 的 pass 描述符就是经典的那些附件（`MTL4RenderPassDescriptor.colorAttachments` 的类型
// 就是 `MTLRenderPassColorAttachmentDescriptorArray`），所以从它拼出一条经典描述符只是逐字段
// 搬运。属性名按经典描述符有的一律搬，没有的（respondsToSelector 为假）跳过。
static void RgfxCopyBinding(id from, id to, NSArray<NSString *> *names)
{
	for (NSString *name in names) {
		if (![from respondsToSelector:NSSelectorFromString(name)])
			continue;
		if (![to respondsToSelector:NSSelectorFromString(name)])
			continue;
		@try {
			id value = [from valueForKey:name];
			[to setValue:value forKey:name];
		} @catch (NSException *exception) {
			(void)exception;
		}
	}
}

static MTLRenderPassDescriptor *RgfxClassicPassFrom(MTL4RenderPassDescriptor *descriptor)
{
	if (descriptor == nil)
		return nil;
	MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
	if (pass == nil)
		return nil;

	static NSArray<NSString *> *colorNames;
	static NSArray<NSString *> *depthNames;
	static NSArray<NSString *> *stencilNames;
	static NSArray<NSString *> *passNames;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		colorNames = @[
			@"texture", @"level", @"slice", @"depthPlane", @"resolveTexture", @"resolveLevel",
			@"resolveSlice", @"resolveDepthPlane", @"loadAction", @"storeAction",
			@"storeActionOptions", @"clearColor"
		];
		depthNames = @[
			@"texture", @"level", @"slice", @"depthPlane", @"resolveTexture", @"resolveLevel",
			@"resolveSlice", @"resolveDepthPlane", @"loadAction", @"storeAction",
			@"storeActionOptions", @"clearDepth", @"depthResolveFilter"
		];
		stencilNames = @[
			@"texture", @"level", @"slice", @"depthPlane", @"resolveTexture", @"resolveLevel",
			@"resolveSlice", @"resolveDepthPlane", @"loadAction", @"storeAction",
			@"storeActionOptions", @"clearStencil", @"stencilResolveFilter"
		];
		passNames = @[
			@"renderTargetWidth", @"renderTargetHeight", @"renderTargetArrayLength",
			@"defaultRasterSampleCount", @"visibilityResultBuffer", @"rasterizationRateMap"
		];
	});

	MTLRenderPassColorAttachmentDescriptorArray *fromColors = descriptor.colorAttachments;
	MTLRenderPassColorAttachmentDescriptorArray *toColors = pass.colorAttachments;
	// 经典的颜色附件数组固定 8 槽（`MTLRenderPassDescriptor` 的上限），按槽逐字段搬。
	for (NSUInteger i = 0; i < 8; i++)
		RgfxCopyBinding(fromColors[i], toColors[i], colorNames);
	RgfxCopyBinding(descriptor.depthAttachment, pass.depthAttachment, depthNames);
	RgfxCopyBinding(descriptor.stencilAttachment, pass.stencilAttachment, stencilNames);
	RgfxCopyBinding(descriptor, pass, passNames);
	return pass;
}

// Metal 4 的渲染编码器：经典 pass 描述符拼出来之后由本命令缓冲开一条经典渲染编码器，外面包一层
// 答 Metal 4 的选择子。描述符一个附件都没有时如实回答 nil（经典那边也会拒绝）。
- (nullable id<MTL4RenderCommandEncoder>)rgfxRenderCommandEncoderWith:
    (MTL4RenderPassDescriptor *)descriptor
{
	if (_base == nil)
		return nil;
	MTLRenderPassDescriptor *pass = RgfxClassicPassFrom(descriptor);
	if (pass == nil)
		return nil;
	id<MTLRenderCommandEncoder> inner = [_base renderCommandEncoderWithDescriptor:pass];
	if (inner == nil)
		return nil;
	return [[RgfxMTL4RenderEncoder alloc] initWithCommandBuffer:_base encoder:inner];
}

- (nullable id<MTL4RenderCommandEncoder>)renderCommandEncoderWithDescriptor:
    (MTL4RenderPassDescriptor *)descriptor
{
	return [self rgfxRenderCommandEncoderWith:descriptor];
}

- (nullable id<MTL4RenderCommandEncoder>)renderCommandEncoderWithDescriptor:
                                        (MTL4RenderPassDescriptor *)descriptor
                                                                 options:(MTL4RenderEncoderOptions)options
{
	(void)options;
	return [self rgfxRenderCommandEncoderWith:descriptor];
}

- (nullable id<MTL4ComputeCommandEncoder>)computeCommandEncoder
{
	// 经典计算编码器由这条命令缓冲自己的命令缓冲开出来：pass 的开销、屏障槽位、上传都与它一致。
	id<MTLComputeCommandEncoder> inner = [_base computeCommandEncoder];
	if (inner == nil)
		return nil;
	return [[RgfxMTL4ComputeEncoder alloc] initWithCommandBuffer:_base encoder:inner];
}

- (nullable id<MTL4MachineLearningCommandEncoder>)machineLearningCommandEncoder
{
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
	[_base pushDebugGroup:string];
}

- (void)popDebugGroup
{
	[_base popDebugGroup];
}

- (void)writeTimestampIntoHeap:(id<MTL4CounterHeap>)counterHeap atIndex:(NSUInteger)index
{
	(void)counterHeap;
	(void)index;
}

// 每个设备一条共享的 Metal 3 队列，供 MTL4 命令缓冲使用：MTL4 的缓冲必须和 commit 它的
// 队列是同一条队列，所以 newMTL4CommandQueue 也返回架在这条队列上的门面。
+ (nullable id<MTLCommandQueue>)rgfxSharedQueueForDevice:(id<MTLDevice>)device
{
	static NSMapTable<id, id<MTLCommandQueue>> *queues = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		queues = [NSMapTable weakToStrongObjectsMapTable];
	});
	id<MTLCommandQueue> queue = [queues objectForKey:device];
	if (queue == nil) {
		queue = [device newCommandQueue];
		if (queue != nil)
			[queues setObject:queue forKey:device];
	}
	return queue;
}

@end

@implementation RgfxMTL4ComputeEncoder {
	id<MTLCommandBuffer> _buffer;
	id<MTLComputeCommandEncoder> _inner;
}

- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)buffer
                              encoder:(id<MTLComputeCommandEncoder>)encoder
{
	self = [super init];
	if (self != nil) {
		_buffer = buffer;
		_inner = encoder;
	}
	return self;
}

// Metal 4 计算编码器的经典选择子（管线、缓冲区/纹理/采样器绑定、dispatch、拷贝、填充、mipmap、
// 栅栏、调试组、endEncoding）由内层经典编码器答：它们本来就各自有一条 wire op，没有第二层。
- (id)forwardingTargetForSelector:(SEL)selector
{
	if ([_inner respondsToSelector:selector])
		return _inner;
	return [super forwardingTargetForSelector:selector];
}

- (BOOL)respondsToSelector:(SEL)selector
{
	return [super respondsToSelector:selector] || [_inner respondsToSelector:selector];
}

// Metal 4 自己的那一条：表按槽位送到宿主，由宿主在自己的对象里解回去再绑给编码器。
- (void)setArgumentTable:(nullable id<MTL4ArgumentTable>)argumentTable
{
	if (argumentTable == nil)
		return;
	if (![argumentTable isKindOfClass:[RgfxMTL4ArgumentTable class]])
		return;
	// The sink is this command buffer's classic object (`RgfxCmdBuffer`), which carries the method
	// whether or not an argument table ever binds; the table hands it its slots.
	[(RgfxMTL4ArgumentTable *)argumentTable rgfxEmitSlotsTo:(id<RgfxMtl4Sink>)_buffer
	                                                   stage:RGFX_MTL4_STAGE_COMPUTE
	                                                  stages:0];
}

@end

@implementation RgfxMTL4RenderEncoder {
	id<MTLCommandBuffer> _buffer;
	id<MTLRenderCommandEncoder> _inner;
}

- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)buffer
                              encoder:(id<MTLRenderCommandEncoder>)encoder
{
	self = [super init];
	if (self != nil) {
		_buffer = buffer;
		_inner = encoder;
	}
	return self;
}

// 经典渲染选择子（管线、顶点/片元绑定、draw、视口、endEncoding）由内层经典编码器答：它们各自
// 本来就有自己的 wire op，没有第二层转发。
- (id)forwardingTargetForSelector:(SEL)selector
{
	if ([_inner respondsToSelector:selector])
		return _inner;
	return [super forwardingTargetForSelector:selector];
}

- (BOOL)respondsToSelector:(SEL)selector
{
	return [super respondsToSelector:selector] || [_inner respondsToSelector:selector];
}

// Metal 4 自己的那一条：表按槽位送到宿主，宿主解回对象后按 `stages` 落在顶点/片元的对应槽上
// （RGFX_OP_MTL4_SET_ARGUMENT_TABLE，stage=render，stages 位掩码随槽位走）。
- (void)setArgumentTable:(nullable id<MTL4ArgumentTable>)argumentTable
                atStages:(MTLRenderStages)stages
{
	if (argumentTable == nil)
		return;
	if (![argumentTable isKindOfClass:[RgfxMTL4ArgumentTable class]])
		return;
	if (stages == 0)
		return;
	[(RgfxMTL4ArgumentTable *)argumentTable rgfxEmitSlotsTo:(id<RgfxMtl4Sink>)_buffer
	                                                   stage:RGFX_MTL4_STAGE_RENDER
	                                                  stages:(uint64_t)stages];
}

@end

@implementation RgfxMTL4Compiler {
	id<MTLDevice> _device;
	NSString *_label;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
{
	self = [super init];
	if (self != nil) {
		_device = device;
	}
	return self;
}

- (id<MTLDevice>)device
{
	return _device;
}

- (nullable NSString *)label
{
	return _label;
}

- (nullable id<MTL4PipelineDataSetSerializer>)pipelineDataSetSerializer
{
	return nil;
}

// 编译链没有宿主后端：每个 new* 如实回答 nil（协议里都是 nullable）。
- (nullable id<MTLLibrary>)newLibraryWithDescriptor:(MTL4LibraryDescriptor *)descriptor
                                             error:(NSError **)error
{
	(void)descriptor;
	(void)error;
	return nil;
}

- (nullable id<MTLDynamicLibrary>)newDynamicLibrary:(id<MTLLibrary>)library error:(NSError **)error
{
	(void)library;
	(void)error;
	return nil;
}

- (nullable id<MTLDynamicLibrary>)newDynamicLibraryWithURL:(NSURL *)url error:(NSError **)error
{
	(void)url;
	(void)error;
	return nil;
}

- (nullable id<MTLComputePipelineState>)newComputePipelineStateWithDescriptor:
                                              (MTL4ComputePipelineDescriptor *)descriptor
                                                                    error:(NSError **)error
{
	(void)descriptor;
	(void)error;
	return nil;
}

- (nullable id<MTLComputePipelineState>)newComputePipelineStateWithDescriptor:
                                              (MTL4ComputePipelineDescriptor *)descriptor
                                                                options:(MTL4CompilerTaskOptions *)options
                                                                    error:(NSError **)error
{
	(void)descriptor;
	(void)options;
	(void)error;
	return nil;
}

- (nullable id<MTLRenderPipelineState>)newRenderPipelineStateWithDescriptor:
                                            (MTL4PipelineDescriptor *)descriptor
                                                                  error:(NSError **)error
{
	(void)descriptor;
	(void)error;
	return nil;
}

- (nullable id<MTL4BinaryFunction>)newBinaryFunctionWithDescriptor:
                                        (MTL4BinaryFunctionDescriptor *)descriptor
                                                             error:(NSError **)error
{
	(void)descriptor;
	(void)error;
	return nil;
}

@end
