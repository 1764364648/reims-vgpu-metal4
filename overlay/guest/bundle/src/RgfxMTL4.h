/*
 * RgfxMTL4: the Metal 4 facade. Route A / MTL4-over-Metal-3.
 *
 * 苹果 Metal 4 的命令队列、命令缓冲、allocator、argument table 和编译器，在这套栈里
 * 并不存在真实的宿主后端（wire 上没有对应的报文），所以这里照 NullMoth 的
 * nvidia-macos-driver 做法：把 MTL4 的那些对象全部架在**我们已有的 Metal 3 对象**之上，
 * 让设备能够"报"出 Metal 4 家族并真的返回非 nil 的 MTL4 对象。
 *
 * 这一层的目的是让 MetalFX 的 Metal 4 超分/插帧器至少能把对象建出来；真正出帧还要宿主侧
 * 的插帧后端（DLSS-G 或自研光流），那是下一步。
 */

#import <Metal/Metal.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// What a Metal 4 object posts its ops on: the bundle's command buffer for its device's queue
/// (RgfxCmdBuffer, RgfxCommandObjects.h). Declared here rather than included so this shell does
/// not depend on the whole Metal shell's headers.
@protocol RgfxMtl4Sink
- (void)rgfxMtl4AllocatorReset:(uint64_t)allocator generation:(uint64_t)generation;
- (void)rgfxMtl4TimelineWait:(uint64_t)semaphore value:(uint64_t)value;
- (void)rgfxMtl4TimelineSignal:(uint64_t)semaphore value:(uint64_t)value;
- (void)rgfxMtl4SetArgumentTable:(uint64_t)table
                           stage:(uint64_t)stage
                            kind:(uint64_t)kind
                           index:(uint64_t)index
                        resource:(uint64_t)resource
                          offset:(uint64_t)offset
                          length:(uint64_t)length;
/// `-[MTL4CommandBuffer beginCommandBufferWithAllocator:]`：这条缓冲的命令从 `allocator` 的
/// `generation` 代分配（RGFX_OP_MTL4_COMMAND_BUFFER_BEGIN）。宿主按代际判定：代际已被之后
/// 的 reset 越过的缓冲是死缓冲，宿主在它开始处就拒收，不会照样跑它的命令。
- (void)rgfxMtl4CommandBufferBegin:(uint64_t)allocator generation:(uint64_t)generation;
/// `-[MTL4CommandBuffer endCommandBuffer]`：这条缓冲的命令写完了
/// （RGFX_OP_MTL4_COMMAND_BUFFER_END）。
- (void)rgfxMtl4CommandBufferEnd:(uint64_t)allocator generation:(uint64_t)generation;
@end

/// Metal 4 的命令分配器：它的代际是真实的——`reset` 把它交给下一代的编号送到宿主，
/// 宿主据此回收它背后的命令池（RGFX_OP_MTL4_ALLOCATOR_RESET），而不是像门面那样什么都不做。
@interface RgfxMTL4CommandAllocator : NSObject <MTL4CommandAllocator>
/// 它在 wire 上的 id：宿主表的键。
@property (nonatomic, readonly) uint64_t rgfxObjId;
/// 它当前的代际：每次 `reset` 加一。
@property (nonatomic, readonly) uint64_t rgfxGeneration;
- (instancetype)initWithDevice:(id<MTLDevice>)device
                         label:(nullable NSString *)label
                          size:(uint64_t)size;
@end

/// Metal 4 的 argument table：各绑定点上记下的资源 id / GPU 地址，按槽位送到宿主
/// （RGFX_OP_MTL4_SET_ARGUMENT_TABLE），由宿主在自己的对象里解回去。
@interface RgfxMTL4ArgumentTable : NSObject <MTL4ArgumentTable>
/// 它在 wire 上的 id：宿主按这个 id 认表。
@property (nonatomic, readonly) uint64_t rgfxObjId;
- (instancetype)initWithDevice:(id<MTLDevice>)device
                         label:(nullable NSString *)label;
/// 把表里每个槽位作为一条 `SET_ARGUMENT_TABLE` 送到 `sink`：`stage` 是 RGFX_MTL4_STAGE_*，
/// `stages` 是绑定这个表的 `MTLRenderStages` 位掩码（计算编码器传 0：它只有一个阶段）。
- (void)rgfxEmitSlotsTo:(id<RgfxMtl4Sink>)sink
                  stage:(uint64_t)stage
                 stages:(uint64_t)stages;
@end

/// Metal 4 的命令队列：架在一条真实的 Metal 3 命令队列上。
@interface RgfxMTL4CommandQueue : NSObject <MTL4CommandQueue>
/// 它架着的那条 Metal 3 队列（同一条，命令缓冲也从它出）。
@property (nonatomic, readonly) id<MTLCommandQueue> rgfxBaseQueue;
- (instancetype)initWithQueue:(id<MTLCommandQueue>)queue;
@end

/// Metal 4 的命令缓冲：架在一个真实的 Metal 3 命令缓冲上。
@interface RgfxMTL4CommandBuffer : NSObject <MTL4CommandBuffer>
/// 它架着的 Metal 3 命令缓冲（begin 之前为 nil）。
@property (nonatomic, readonly, nullable) id<MTLCommandBuffer> rgfxBaseBuffer;
/// 由队列 commit 时调用：提交它架着的那条 Metal 3 命令缓冲。返回是否真的提交了。
- (BOOL)rgfxCommit;
- (instancetype)initWithDevice:(id<MTLDevice>)device;

/// 每个设备一条共享的 Metal 3 队列：MTL4 的命令缓冲和 commit 它的队列必须是同一条，
/// 所以设备上的 newMTL4CommandQueue 也架在这条队列上。设备上没有队列时回答 nil。
+ (nullable id<MTLCommandQueue>)rgfxSharedQueueForDevice:(id<MTLDevice>)device;
@end

/// Metal 4 的编译器：门面在，编译请求暂时如实回答"做不了"（没有宿主后端）。
@interface RgfxMTL4Compiler : NSObject <MTL4Compiler>
- (instancetype)initWithDevice:(id<MTLDevice>)device;
@end

/// Metal 4 的计算编码器：架在命令缓冲的经典计算编码器上，供经典的那些选择子；Metal 4 自己
/// 的 `setArgumentTable:` 走宿主侧的槽位 op（RGFX_OP_MTL4_SET_ARGUMENT_TABLE）。协议里别的
/// 选择子由内层编码器答（forwardingTargetForSelector:）。
@interface RgfxMTL4ComputeEncoder : NSObject <MTL4ComputeCommandEncoder>
- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)buffer
                              encoder:(id<MTLComputeCommandEncoder>)encoder;
@end

/// Metal 4 的渲染编码器：和计算编码器同一个做法——架在命令缓冲的经典渲染编码器上，经典选择子
/// （管线、绑定、draw、endEncoding）由它答，Metal 4 自己的
/// `setArgumentTable:atStages:` 走宿主侧的槽位 op（RGFX_OP_MTL4_SET_ARGUMENT_TABLE，stage=render）。
@interface RgfxMTL4RenderEncoder : NSObject <MTL4RenderCommandEncoder>
- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)buffer
                              encoder:(id<MTLRenderCommandEncoder>)encoder;
@end

NS_ASSUME_NONNULL_END
