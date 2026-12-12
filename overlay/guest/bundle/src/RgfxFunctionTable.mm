/*
 * RgfxFunctionTable: see RgfxFunctionTable.h. Our own ObjC++.
 */

#import "RgfxFunctionTable.h"

#include <mutex>
#include <vector>

#import "RgfxFunction.h"
#import "RgfxTexture.h" // rgfxAppleGPU
#include "RgfxLogOnce.hpp"
#include "RgfxSerializer.hpp"
#include "RgfxLog.hpp"

namespace {

void noteNoAnswer(const char *what, uint32_t status)
{
	static char site;
	if (rgfxLogFirst(&site, rgfxLogKindOf(what) ^ status))
		rgfxLogLine(@"RGFX: %s: the host made none (status 0x%x)", what, status);
}

} // namespace

@implementation RgfxFunctionHandle {
	NSString *_name;
	MTLFunctionType _functionType;
}

// The host drops the handle as the app lets it go; a table it was set in keeps it while the
// table holds it.
- (void)dealloc
{
	[self rgfxRetireThen:nullptr];
}

+ (instancetype)handleOfFunction:(id<MTLFunction>)function
                        pipeline:(uint64_t)pipeline
                           stage:(uint32_t)stage
                          device:(id<MTLDevice>)device
                      serializer:(RgfxSerializer *)serializer
{
	if (serializer == nullptr || ![(id)function isKindOfClass:[RgfxFunction class]])
		return nil;
	RgfxFunction *rf = (RgfxFunction *)function;
	RgfxFunctionPointerState state = {};
	RgfxCreated created = serializer->createFunctionHandle(
	    pipeline, stage, RgfxLinkedFunctionRefOf(rf, RGFX_LINKED_FUNCTIONS, nullptr), &state);
	// Not found is Metal's nil, a function the pipeline does not link, and no fault.
	if (created.status != RGFX_STATUS_OK) {
		if (created.status != RGFX_STATUS_NOT_FOUND)
			noteNoAnswer("functionHandleWithFunction:", created.status);
		return nil;
	}
	RgfxFunctionHandle *handle = [[RgfxFunctionHandle alloc] initWithObjId:created.obj_id
	                                                                 device:device
	                                                             serializer:serializer];
	if (handle) {
		handle->_name = [rf.name copy];
		handle->_functionType = rf.functionType;
	}
	return handle;
}

- (NSString *)name
{
	return _name;
}

- (MTLFunctionType)functionType
{
	return _functionType;
}

// The AMD Radeon Pro 5300M's and the Intel UHD Graphics 630's handles raise an unrecognized
// selector here (measured: macOS 26.7.1, oracle_fnptr), and so does this: a handle reaches a
// shader through a table. On an Apple GPU (rgfxAppleGPU) it answers 0, as the M3 Max's handles do,
// of a compute pipeline's linked functions and a render pipeline's fragment ones alike (measured:
// macOS 27.0.1, oracle_fnptr Apple).
- (MTLResourceID)gpuResourceID
{
	if (!rgfxAppleGPU(self.device))
		[self doesNotRecognizeSelector:_cmd];
	return MTLResourceID{};
}

@end

@implementation RgfxVisibleFunctionTable {
	NSUInteger _count;
	uint64_t _resourceId;
	uint64_t _allocatedSize;
	MTLResourceOptions _options;
	// The handles set in it, by entry, under _lock: the table keeps each while it holds it.
	std::mutex _lock;
	std::vector<id<MTLFunctionHandle>> _entries;
}

// The host drops the table as the app lets it go, after any command buffer that names it.
- (void)dealloc
{
	[self rgfxRetireThen:nullptr];
}

+ (instancetype)tableOfPipeline:(uint64_t)pipeline
                          stage:(uint32_t)stage
                          count:(NSUInteger)count
                         device:(id<MTLDevice>)device
                     serializer:(RgfxSerializer *)serializer
{
	if (serializer == nullptr)
		return nil;
	RgfxFunctionPointerState state = {};
	RgfxCreated created = serializer->createFunctionTable(pipeline, stage, count, &state);
	if (created.status != RGFX_STATUS_OK) {
		noteNoAnswer("newVisibleFunctionTableWithDescriptor:", created.status);
		return nil;
	}
	RgfxVisibleFunctionTable *table = [[RgfxVisibleFunctionTable alloc] initWithObjId:created.obj_id
	                                                                           device:device
	                                                                       serializer:serializer];
	if (table) {
		table->_count = count;
		table->_resourceId = state.gpu_resource_id;
		table->_allocatedSize = state.allocated_size;
		table->_options = static_cast<MTLResourceOptions>(state.resource_options);
		table->_entries.resize(count);
	}
	return table;
}

- (NSUInteger)rgfxFunctionCount
{
	return _count;
}

// --- MTLVisibleFunctionTable -----------------------------------------------------------

// The id the host's device numbered the table by, which an argument buffer holds.
- (MTLResourceID)gpuResourceID
{
	MTLResourceID rid;
	rid._impl = _resourceId;
	return rid;
}

// NonVolatile whatever it is told, and the state stays so: the host makes the table no purgeable
// allocation of its own. The M3 Max's tables answer so, and the Intel UHD Graphics 630's
// (Volatile, then KeepCurrent: NonVolatile both times; measured: macOS 27.0.1 and 26.7.1,
// oracle_fnptr), where the AMD Radeon Pro 5300M's keep the state told; the bundle answers the
// first two on every guest.
- (MTLPurgeableState)setPurgeableState:(MTLPurgeableState)state
{
	(void)state;
	return MTLPurgeableStateNonVolatile;
}

- (void)setFunction:(id<MTLFunctionHandle>)function atIndex:(NSUInteger)index
{
	__unsafe_unretained id<MTLFunctionHandle> one[1] = {function};
	[self setFunctions:one withRange:NSMakeRange(index, 1)];
}

// The entries of `range` set to the handles, a nil handle a nil entry. A range past the table
// sets none, logged: the host's table takes none past its entries. A handle another device made
// names nothing on the host, and sets its entry nil.
- (void)setFunctions:(const id<MTLFunctionHandle> __nullable[__nonnull])functions
           withRange:(NSRange)range
{
	if (range.length == 0)
		return;
	if (range.location > _count || range.length > _count - range.location) {
		static char site;
		if (rgfxLogFirst(&site))
			rgfxLogLine(@"RGFX: -[MTLVisibleFunctionTable setFunctions:withRange:] range {%lu, %lu} "
			            @"past the table's %lu entries: none set",
			            (unsigned long)range.location, (unsigned long)range.length,
			            (unsigned long)_count);
		return;
	}
	std::vector<RgfxObjId> ids(range.length, 0);
	std::lock_guard<std::mutex> hold(_lock);
	for (NSUInteger i = 0; i < range.length; i++) {
		id<MTLFunctionHandle> h = functions[i];
		if (h != nil && ![(id)h isKindOfClass:[RgfxFunctionHandle class]]) {
			static char site;
			if (rgfxLogFirst(&site))
				rgfxLogLine(@"RGFX: -[MTLVisibleFunctionTable setFunctions:withRange:] a handle of "
				            @"another device (%@): its entry set nil",
				            NSStringFromClass([(id)h class]));
			h = nil;
		}
		ids[i] = h != nil ? ((RgfxFunctionHandle *)h).rgfxObjId : 0;
		_entries[range.location + i] = h;
	}
	if (_serializer != nullptr &&
	    !_serializer->setFunctionTable(_objId, range.location, ids.data(), ids.size())) {
		static char site;
		if (rgfxLogFirst(&site))
			rgfxLogLine(@"RGFX: -[MTLVisibleFunctionTable setFunctions:withRange:] did not reach the "
			            @"host");
	}
}

// --- MTLResource -----------------------------------------------------------------------

// The host table's options and size, as its create answered them.
- (MTLResourceOptions)resourceOptions
{
	return _options;
}

- (MTLStorageMode)storageMode
{
	return static_cast<MTLStorageMode>((_options & MTLResourceStorageModeMask) >>
	                                   MTLResourceStorageModeShift);
}

- (MTLCPUCacheMode)cpuCacheMode
{
	return static_cast<MTLCPUCacheMode>((_options & MTLResourceCPUCacheModeMask) >>
	                                    MTLResourceCPUCacheModeShift);
}

- (MTLHazardTrackingMode)hazardTrackingMode
{
	return static_cast<MTLHazardTrackingMode>((_options & MTLResourceHazardTrackingModeMask) >>
	                                          MTLResourceHazardTrackingModeShift);
}

- (NSUInteger)allocatedSize
{
	return static_cast<NSUInteger>(_allocatedSize);
}

// The resource SPI a buffer and an indirect command buffer answer (RgfxResource.h).
RGFX_RESOURCE_SPI

@end

namespace {

// Metal's opaque triangle entry, which the host's table keeps as the reserved word (see
// RgfxSerializer::setFunctionTableEntriesOpaque).
const uint64_t kRgfxOpaqueEntry = ~static_cast<uint64_t>(0);

} // namespace

@implementation RgfxIntersectionFunctionTable {
	NSUInteger _count;
	uint64_t _resourceId;
	uint64_t _allocatedSize;
	MTLResourceOptions _options;
	// The entry ids set in it, by entry, under _lock: a handle's id, 0 nil, or kRgfxOpaqueEntry
	// Metal's opaque triangle function. The handles themselves are not kept: an intersection
	// table's entries are the functions a traversal may call, and the host keeps them.
	std::mutex _lock;
	std::vector<uint64_t> _entries;
}

// The host drops the table as the app lets it go, after any command buffer that names it.
- (void)dealloc
{
	[self rgfxRetireThen:nullptr];
}

+ (instancetype)tableOfPipeline:(uint64_t)pipeline
                          stage:(uint32_t)stage
                          count:(NSUInteger)count
                         device:(id<MTLDevice>)device
                     serializer:(RgfxSerializer *)serializer
{
	if (serializer == nullptr)
		return nil;
	RgfxFunctionPointerState state = {};
	RgfxCreated created = serializer->createIntersectionFunctionTable(pipeline, stage, count, &state);
	if (created.status != RGFX_STATUS_OK) {
		noteNoAnswer("newIntersectionFunctionTableWithDescriptor:", created.status);
		return nil;
	}
	RgfxIntersectionFunctionTable *table =
	    [[RgfxIntersectionFunctionTable alloc] initWithObjId:created.obj_id
	                                                  device:device
	                                              serializer:serializer];
	if (table) {
		table->_count = count;
		table->_resourceId = state.gpu_resource_id;
		table->_allocatedSize = state.allocated_size;
		table->_options = static_cast<MTLResourceOptions>(state.resource_options);
		table->_entries.assign(count, 0);
	}
	return table;
}

// --- MTLIntersectionFunctionTable ------------------------------------------------------

// The id the host's device numbered the table by, which an argument buffer holds.
- (MTLResourceID)gpuResourceID
{
	MTLResourceID rid;
	rid._impl = _resourceId;
	return rid;
}

- (MTLPurgeableState)setPurgeableState:(MTLPurgeableState)state
{
	(void)state;
	return MTLPurgeableStateNonVolatile;
}

- (void)setFunction:(id<MTLFunctionHandle>)function atIndex:(NSUInteger)index
{
	__unsafe_unretained id<MTLFunctionHandle> one[1] = {function};
	[self setFunctions:one withRange:NSMakeRange(index, 1)];
}

// The entries of `range` set to the handles, a nil handle a nil entry; the same words a visible
// table's entries are.
- (void)setFunctions:(const id<MTLFunctionHandle> __nullable[__nonnull])functions
           withRange:(NSRange)range
{
	if (range.length == 0)
		return;
	if (range.location > _count || range.length > _count - range.location) {
		static char site;
		if (rgfxLogFirst(&site))
			rgfxLogLine(@"RGFX: -[MTLIntersectionFunctionTable setFunctions:withRange:] range "
			            @"{%lu, %lu} past the table's %lu entries: none set",
			            (unsigned long)range.location, (unsigned long)range.length,
			            (unsigned long)_count);
		return;
	}
	std::vector<RgfxObjId> ids(range.length, 0);
	std::lock_guard<std::mutex> hold(_lock);
	for (NSUInteger i = 0; i < range.length; i++) {
		id<MTLFunctionHandle> h = functions[i];
		if (h != nil && ![(id)h isKindOfClass:[RgfxFunctionHandle class]]) {
			static char site;
			if (rgfxLogFirst(&site))
				rgfxLogLine(@"RGFX: -[MTLIntersectionFunctionTable setFunctions:withRange:] a handle "
				            @"of another device (%@): its entry set nil",
				            NSStringFromClass([(id)h class]));
			h = nil;
		}
		ids[i] = h != nil ? ((RgfxFunctionHandle *)h).rgfxObjId : 0;
		_entries[range.location + i] = ids[i];
	}
	if (_serializer != nullptr &&
	    !_serializer->setFunctionTable(_objId, range.location, ids.data(), ids.size())) {
		static char site;
		if (rgfxLogFirst(&site))
			rgfxLogLine(@"RGFX: -[MTLIntersectionFunctionTable setFunctions:withRange:] did not reach "
			            @"the host");
	}
}

// Metal's opaque triangle function: the entry accepts the triangles a ray's traversal meets as
// they stand, found by the traversal itself, so it answers a triangle's candidate as it is (the
// host's reserved word, which its translator reads so).
- (void)setOpaqueTriangleIntersectionFunctionWithSignature:(MTLIntersectionFunctionSignature)signature
                                                   atIndex:(NSUInteger)index
{
	(void)signature;
	[self setOpaqueTriangleIntersectionFunctionWithSignature:signature
	                                                withRange:NSMakeRange(index, 1)];
}

- (void)setOpaqueTriangleIntersectionFunctionWithSignature:(MTLIntersectionFunctionSignature)signature
                                                 withRange:(NSRange)range
{
	(void)signature;
	if (range.length == 0)
		return;
	if (range.location > _count || range.length > _count - range.location) {
		static char site;
		if (rgfxLogFirst(&site))
			rgfxLogLine(@"RGFX: -[MTLIntersectionFunctionTable "
			            @"setOpaqueTriangleIntersectionFunctionWithSignature:withRange:] range "
			            @"{%lu, %lu} past the table's %lu entries: none set",
			            (unsigned long)range.location, (unsigned long)range.length,
			            (unsigned long)_count);
		return;
	}
	{
		std::lock_guard<std::mutex> hold(_lock);
		for (NSUInteger i = 0; i < range.length; i++)
			_entries[range.location + i] = kRgfxOpaqueEntry;
	}
	if (_serializer != nullptr &&
	    !_serializer->setFunctionTableEntriesOpaque(_objId, range.location, range.length)) {
		static char site;
		if (rgfxLogFirst(&site))
			rgfxLogLine(@"RGFX: -[MTLIntersectionFunctionTable "
			            @"setOpaqueTriangleIntersectionFunctionWithSignature:withRange:] did not reach "
			            @"the host");
	}
}

// Intersection function arguments: a buffer the intersection functions of `range` read through
// `index`. The host refuses them (its translator has no intersection function arguments, and
// refuses an intersection table's buffer tags), so this notes the first and keeps the binding
// here: a ray reads the table's entries, not its arguments.
- (void)setBuffer:(id<MTLBuffer>)buffer offset:(NSUInteger)offset atIndex:(NSUInteger)index
{
	(void)buffer;
	(void)offset;
	(void)index;
	static char site;
	if (rgfxLogFirst(&site))
		rgfxLogLine(@"RGFX: -[MTLIntersectionFunctionTable setBuffer:offset:atIndex:]: intersection "
		            @"function arguments are not carried to the host");
}

- (void)setBuffers:(const id<MTLBuffer> __nullable[__nonnull])buffers
           offsets:(const NSUInteger[__nonnull])offsets
         withRange:(NSRange)range
{
	(void)buffers;
	(void)offsets;
	(void)range;
	static char site;
	if (rgfxLogFirst(&site))
		rgfxLogLine(@"RGFX: -[MTLIntersectionFunctionTable setBuffers:offsets:withRange:]: "
		            @"intersection function arguments are not carried to the host");
}

// The visible function tables its intersection functions read: bound as a visible table is, at
// the buffer index the shader reads them through.
- (void)setVisibleFunctionTable:(id<MTLVisibleFunctionTable>)functionTable
                  atBufferIndex:(NSUInteger)bufferIndex
{
	[self setVisibleFunctionTables:&functionTable withBufferRange:NSMakeRange(bufferIndex, 1)];
}

- (void)setVisibleFunctionTables:(const id<MTLVisibleFunctionTable> __nullable[__nonnull])functionTables
                withBufferRange:(NSRange)range
{
	(void)functionTables;
	(void)range;
	static char site;
	if (rgfxLogFirst(&site))
		rgfxLogLine(@"RGFX: -[MTLIntersectionFunctionTable setVisibleFunctionTables:withBufferRange:]: "
		            @"an intersection table's visible tables are not carried to the host");
}

// --- MTLResource -----------------------------------------------------------------------

- (MTLResourceOptions)resourceOptions
{
	return _options;
}

- (MTLStorageMode)storageMode
{
	return static_cast<MTLStorageMode>((_options & MTLResourceStorageModeMask) >>
	                                   MTLResourceStorageModeShift);
}

- (MTLCPUCacheMode)cpuCacheMode
{
	return static_cast<MTLCPUCacheMode>((_options & MTLResourceCPUCacheModeMask) >>
	                                    MTLResourceCPUCacheModeShift);
}

- (MTLHazardTrackingMode)hazardTrackingMode
{
	return static_cast<MTLHazardTrackingMode>((_options & MTLResourceHazardTrackingModeMask) >>
	                                          MTLResourceHazardTrackingModeShift);
}

- (NSUInteger)allocatedSize
{
	return static_cast<NSUInteger>(_allocatedSize);
}

RGFX_RESOURCE_SPI

@end
