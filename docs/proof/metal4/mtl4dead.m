// Metal 4 分配器的代际在宿主那边是不是真的：一条打开着的命令缓冲，被它分配器的 reset 越过之后，
// 宿主应当在 end/commit 处拒收（代际已死），而不是照样跑它的命令。
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static id<MTLDevice> gDev;

static long runCase(BOOL kill, const char *tag)
{
	id<MTL4CommandAllocator> alloc = [gDev newCommandAllocator];
	id<MTL4CommandQueue> q = [gDev newMTL4CommandQueue];
	id<MTL4CommandBuffer> cb = [gDev newCommandBuffer];
	[cb beginCommandBufferWithAllocator:alloc];
	id<MTL4ComputeCommandEncoder> enc = [cb computeCommandEncoder];
	[enc endEncoding];
	if (kill) {
		// 这条缓冲还开着，分配器换代：它这一代的命令内存已经被收回。
		[alloc reset];
	}
	[cb endCommandBuffer];
	id<MTL4CommandBuffer> batch[1] = {cb};
	[q commit:batch count:1];
	id base = nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
	base = [cb performSelector:NSSelectorFromString(@"rgfxBaseBuffer")];
#pragma clang diagnostic pop
	[(id<MTLCommandBuffer>)base waitUntilCompleted];
	long status = (long)[(id<MTLCommandBuffer>)base status];
	NSError *e = [(id<MTLCommandBuffer>)base error];
	printf("%s status=%ld error=%s\n", tag, status,
	       e ? [e.localizedDescription UTF8String] : "none");
	return status;
}

int main(void)
{
	@autoreleasepool {
		gDev = MTLCreateSystemDefaultDevice();
		long ok = runCase(NO, "A alive-generation");
		long dead = runCase(YES, "B killed-generation");
		printf("SUMMARY alive=%s killed=%s\n", ok == 4 ? "OK" : "FAIL",
		       dead == 4 ? "RAN(host did not refuse)" : "REFUSED");
	}
	return 0;
}
