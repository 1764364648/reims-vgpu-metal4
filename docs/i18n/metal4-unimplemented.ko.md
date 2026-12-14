# Metal 4 스텁: 우리가 실제로 만든 클래스, 아직 빈 것, 그리고 그 이유

<!-- ko edition · 1:1 with the Chinese primary edition · sections, tables and measured output preserved verbatim -->

이 문서는 세 가지를 답한다: 게스트 번들 안에서 어느 `MTL4` 클래스가 진짜 구현인지, 어느 진입점이 직접 거절인지, 어느 것이 "받되 일을 하지 않는지", 그리고 각각이 어디에서 막히는지. 모든 결론은 코드와 대응한다: `overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`(행 번호는 이 overlay 기준).

> **적용 범위(중요)**: 이 문서의 모든 내용 — 구현 상태 판단, 프로브 출력, 성능 수치, 재현 명령, 결론 — 은 **저자가 직접 구성한 단 한 대의 환경에서만 실측한 것**이다: Windows 호스트 + x86_64 macOS 게스트(QEMU + reims-vgpu), 게스트 측 GPU는 실측 보고 기준 `AMD - GeForce RTX 5060 Ti`, 드라이버와 번들은 본문 각 항목 날짜 시점의 버전. **다른 기기, 다른 GPU, 다른 드라이버 버전, 다른 호스트/게스트 플랫폼에서는 동작과 동일한 결과를 모두 보장하지 않는다.** 이 문서는 타인의 환경을 보증하지 않는다. 자기 환경의 실측을 기준으로 삼아야 한다.

## 一、진짜 구현된 MTL4 클래스: 고전 여섯 + 컴파일러 둘(2026-12-15 재확인)

Metal 4의 `MTL4` 객체 중 우리가 구현한 것은 여섯 개이며, 모두 동일한 고전 회선 프로토콜 위에서 동작한다:

| 클래스 | 구현한 프로토콜 | 실제로 하는 일 | 알려진 한계 |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | 그저 토큰: 할당은 메모리를 차지하지 않고 `allocatedSize`는 0, `reset`은 아무것도 하지 않음 | 회선상 per-allocator 메모리 회수 경로가 없고, 메모리는 실제로 고전 command buffer에서 온다 |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | `beginCommandBuffer…` 때마다 디바이스의 유일한 고전 큐에서 `MTLCommandBuffer` 하나를 받아온다; `renderCommandEncoderWithDescriptor:`와 `computeCommandEncoder`는 진짜 인코더를 만든다; `endCommandBuffer`는 회계; 제출 시 `rgfxSubmit`이 고전 buffer를 `commit`; debug group 투과 | Metal 4의 GPU 측 의존성 해석이 없고, 레코딩 순서가 곧 제출 순서 |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:`는 하나씩 `rgfxSubmit`; `signalEvent:value:` / `waitForEvent:value:`는 그 op 하나만 담은 고전 buffer로 구현해 인코딩 순서와 일치 | drawable 없음, sparse 매핑 없음 |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | 슬롯별로 네 가지 이름을 기록: buffer의 GPU 주소, buffer의 resource ID, 텍스처 ID, 샘플러 ID | `setAddress:attributeStride:atIndex:`의 stride도 기록한다(`_bufferStrides`, 렌더 인코더가 실제로 `setVertexBuffer:offset:attributeStride:atIndex:`를 보낸다); 표 자체는 바인딩을 만들지 않고 바인딩은 `setArgumentTable:`에서 일어난다 |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | 파이프라인 설정, `setArgumentTable:` 슬롯별 해석·바인딩, 스레드그룹 메모리, `dispatchThreadgroups:…`, `dispatchThreads:…`(스레드를 그룹으로 올림 변환), GPU 주소 기준 간접 dispatch(먼저 buffer+offset으로 해석), `endEncoding` | `setImageblockWidth:height:`는 빈 op; `dispatchThreadsWithIndirectBuffer:…`는 인코딩하지 않음 |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | `MTL4RenderPassDescriptor`를 통째로 고전 pass로 복사(어태치먼트, 클리어 값, load/store, 크기, `visibilityResultBuffer` 모두 포함), `setArgumentTable:atStages:`를 vertex/fragment/tile 세 단계로 나눠 고전 슬롯별 호출로 변환, `endEncoding` 마무리 | 나머지 셀렉터는 `forwardingTargetForSelector:`로 고전 인코더에 전달되고, 전달되지 않는 것은 독립 구현이 없다 |

자주 오해되는 지점 하나: 파일 앞부분 주석(약 471–485행)에 "Metal 4 인코더는 아직 여기 없고 `renderCommandEncoderWithDescriptor:`와 `computeCommandEncoder`는 여전히 nil을 돌려준다"고 적혀 있는데, **그 주석은 더 이른 시기의 것이고 이미 낡았다**. 두 진입점은 지금 모두 진짜 인코더를 돌려준다.

두 개의 사설 셀렉터도 연결했다: `newCommandQueue4`는 일반 `MTL4CommandQueue`를, `newDevicePoolAliasedCommandAllocator`는 일반 할당자를 돌려준다(이 할당자는 원래 메모리를 차지하지 않으므로 별칭이 별칭 아님이 된다).

## 二、직접 거절하는 진입점: nil 반환, 오류 또는 unsupported 로그 한 줄

> **2026-12-14 재검토(게스트 `~/r/guest/bundle/src`, 223 파일, 최신 12-14 기준)**: 이 절의 8개 항목은 이미 "거절"이 아니다. 회선 패키지에 구현 클래스와 구현체가 있고, 아래 표에서 항목별로 「**12-14 구현됨**」으로 표시하고 파일 행 번호를 준다. 저장소의 `overlay/guest/bundle/src`는 12-08의 18 파일 스냅샷이라 여전히 거절 버전에 머문다 — 이 절이 전에 틀렸던 근본 원인이지 구현이 퇴행한 것이 아니다. 카운터 클래스의 구현은 "객체와 storage가 실제로 존재하고, 샘플 값은 `MTLCounterErrorValue`(0xFF…) 또는 0으로 채운다"는 뜻이다: 진입점은 nil이 아니지만 값은 여전히 진짜 GPU 카운트가 아니므로 둘을 나눠 말해야 한다.

### 컴파일러와 파이프라인 데이터

| 진입점 | 반환 | 오류 도메인 / 코드 | 이유 |
| --- | --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **12-14 구현됨**: `RgfxMTL4Compiler`(비-nil) | 없음(오류 없음) | 예전에 "구현 클래스가 없고 회선에 컴파일 명령도 없다"고 쓴 것은 12-08 스냅샷을 따른 것. 회선 `Unsupported.mm:262`는 `[[RgfxMTL4Compiler alloc] initWithDevice:label:]`를 돌려주고, `RgfxMTL4Compiler.mm`(`@implementation` 1589행)은 `MTL4LibraryDescriptor`를 디바이스의 고전 `newLibraryWithSource:options:error:`로 넘긴다. `RgfxMTL4CompilerTask`(1904행)가 completionHandler 형식을 맡는다. `pipelineDataSetSerializer`는 여전히 nil(회선에 데이터셋 직렬화가 없다), 컴파일러의 `newDynamicLibrary:` 두 변형은 "Dynamic libraries have no creator on this device"를 명시적으로 보고한다 |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1(`MTLDeviceErrorNotSupported`), "Device does not support Metal 4." | 아카이브/역아카이브 경로가 없어 어떤 URL(nil 포함)도 거절 |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | 로그 | 파이프라인 집합 직렬화에 대응하는 회선 명령이 없음 |
| `newPipelineLibraryWithFilePath:error:` | nil | 로그 | 파이프라인 라이브러리 파일 형식은 Apple 사설 |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0이면 `MTLBinaryArchiveDomain` 2 "At least one option must be set."; options≠0이면 unsupported | Metal 4의 binary library 진입점은 여전히 거절. **그러나 고전 `MTLBinaryArchive` 사슬은 살아 있다**: `newBinaryArchiveWithDescriptor:`가 진짜로 만들고(`RgfxMetalDevice+Pipelines.mm:1218`), `RgfxBinaryArchive`에 완전한 add(compute / render / tile / mesh 네 종류 pipeline functions, function, library)와 `serializeToURL:error:`가 있다(부모 디렉터리 검증, `rgfxWriteArchiveFile` 조립, `RgfxWriteFileWhole` 원자 쓰기, `RgfxBinaryArchive.mm:666`부터 + `RgfxBinaryArchiveFile.cpp`). 예전의 "바이너리 라이브러리는 컴파일 산출물 직렬화가 필요하고 회선에 없다"는 Metal 4에만 성립한다 |

### 카운터와 타임스탬프

| 진입점 | 반환 | 이유 |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **12-14 구현됨**: `RgfxCounterHeap`, 비-nil(descriptor nil 또는 `count==0`일 때만 nil) | 회선 패키지에 `RgfxCounterHeap.mm`이 있다: driver-owned `count * 8B` 공유 buffer, 항목 초기값 0("아무도 쓰지 않았다는 것은 무효화된 resolve 값 0과 같다"), `resolveCounterRange:` / `invalidateCounterRange:` 모두 진짜로 한다. 예전의 "회선에 Metal 4 counter heap 명령이 없다"는 GPU 측 항목 쓰기 명령이 없다는 뜻이고 진입점 자체는 거절하지 않는다 |
| `newCounterSampleBufferWithDescriptor:error:` | **12-14 구현됨**: `RgfxCounterSampleBuffer`, 비-nil | `RgfxMetalDevice+Resources.mm:640`이 진짜 객체를 만들고, `RgfxCounterSampleBuffer.mm`이 `counterSet.counters`(빈 집합도 1로 계산)로 stride를 잡고 Shared `MTLBuffer`를 만든 뒤 `memset(0xFF)`한다 — 모든 샘플이 `MTLCounterErrorValue`로 읽힌다(진짜 카운트 아님). descriptor가 nil이거나 `sampleCount==0`일 때만 `MTLCounterErrorDomain`/`Invalid` |
| `resolveCounters:withRange:` | **진짜 resolve**: `resolveCounterRange:`로 전달(Shared만 값을 주고, Private 또는 범위 초과는 nil) | 예전의 "nil"은 소스와 불일치: `Resources.mm:663`이 그대로 `return [buffer resolveCounterRange:range]` |
| `writeTimestampIntoHeap:atIndex:` | **조용히 쓰지 않고**, **로그도 남기지 않는다** | `Unsupported.mm:674`는 본문이 비어 있고, 주석에 "이 lane은 타임스탬프 질의를 나르지 않으며 항목은 0으로 남는다"고 적혀 있다 |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **진짜 구현**: `MTL4BufferRange`의 GPU 주소를 `RgfxAddressIndex`로 buffer로 해석하고 고전 buffer로 copy를 보낸다 | 예전의 "unsupported 기록"은 소스와 불일치: `Unsupported.mm:682`가 진짜 구현 |

### 광선 추적: 생성, 바인딩, 빌드, 인스턴스, 힙, 압축 크기, 같은 버퍼 blit→build 모두 통과

이 부분은 나눠 말해야 한다: 호스트 측은 오래전에 완료되었고, 게스트 측 객체 클래스, 생성 진입점, 빌드 인코더가 모두 구현되어 실제 macOS 게스트에서 히트를 냈다(`HIT_DISTANCE: 1.000`). **이 문서 앞부분의 "빌드 인코더가 여전히 nil을 돌려준다"는 낡은 서술이며, 이 절과 문서 말미의 "구현 실황"이 기준이다.** 2026-12-12 두 번째 실측은上一판이 나열한 나머지 네 항목(인스턴스 빌드, 힙 위 생성, 자체 buffer 생성, 압축 크기 되쓰기)도 뒤집었다: 회선에 실제 설치된 드라이버 패키지로 다시 돌려 네 항목 전부 통과, 근거는 아래 "두 번째 실측". 같은 날 "같은 커맨드 버퍼에서 blit로 정점을 먼저 쓰고 이어서 빌드하면 읽지 못한다"는 의미론적 구멍도 고쳤다: `mtas_stream` / `stream2` / `stream3`가 모두 `-1.000`에서 `1.000`이 되었고 `mtas_query` / `mtas_inst`는 퇴행하지 않았다. 「남은 구멍은 교차 함수 표 하나」라는 이 문장은 **2026-12-15 재확인으로 폐기**: 표는 파이프라인 상태 쪽에서 이미 통과했고(엔트리, 렌더 5단계와 compute 인코더 바인딩, 렌더가 가시 표 슬롯을 읽는 것까지 실기 PASS), 아직 안 되는 것은 8.16(한 번의 dispatch에 여러 표가 각자 다른 intersector 인자)과 device급 `newIntersectionFunctionTableWithDescriptor:`가 nil을 반환하는 것뿐이다. 자세한 것은 9절.

**이미 구현된 부분(모두 우리가 더한 것이고 업스트림에는 없다):**

| 계층 | 실제로 한 일 | 검증 방법 |
| --- | --- | --- |
| 호스트 Vulkan 백엔드 | `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` 신설(105,071 바이트, 2,041행): `make`, `build_triangles`, `build_instances`, `copy_to`(compact 형식 포함), `sizes_for_triangles`, `gpu_address`, `destroy`, 최종적으로 `VkAccelerationStructureKHR`에 도달 | 업스트림 `rt_platform/`에는 파일이 7개뿐이고 acceleration.rs가 **없다** |
| 플랫폼 객체 | `core/platform/device.rs`의 `new_acceleration_structure`, build, copy 세 구멍; `rt_platform.rs`의 `type AccelerationStructure = acceleration::Acceleration`, `pub mod acceleration` | 업스트림에는 이 두 파일의 이런 멤버가 없다 |
| 회선 프로토콜 | **여섯 개 명령**: `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`(0x21f), `_BUILD`(0x220), `_COPY`(0x221), `_BUILD_INSTANCES`(0x222), `_BUILD_BOXES`(0x223), `_BUILD_CURVES`(0x224). 정의는 `overlay/crates/reims-vgpu-graphics/src/wire.rs:1687-1707`(이전 판은 앞 네 개만 적었다) | 업스트림 `wire.rs`에서 `ACCELERATION_STRUCTURE`는 총 1회만 등장하고 명령은 0개다 |
| 호스트 디코드 | `crates/reims-vgpu/src/graphics/decode/mod.rs` **여섯 분기**(행 번호는 2026-12-15에 overlay 스냅샷으로 재확인): CREATE(5494행), BUILD(5513), COPY(5635), BUILD_INSTANCES(5653), BUILD_BOXES(5725), BUILD_CURVES(5787). 옛 번호는 box와 curve를 더하기 전의 값, 객체 ID로 생명주기 관리(`ObjHandle::AccelerationStructure`) | 업스트림 디코더에는 이 명령들의 분기가 하나도 없다 |
| 게스트 바인딩 | compute의 `setAccelerationStructure:atBufferIndex:`(op 8224)와 render의 vertex/fragment/tile/object/mesh 다섯 단계(op 4191)를 **빈 구현에서 진짜 인코딩으로 변경**(`computeSetAccelerationStructure` / `renderSetAccelerationStructure`) | 업스트림에서는 `if (as != nil) RGFX_UNSUPPORTED("ray tracing")`이라 한 바이트도 보내지 않는다 |
| C 헤더 | `include/reims_graphics_wire.h`가 이 네 op와 바인딩 op를 동기화 | 업스트림에 없음 |

**2026-12-12에 추가하고 실제 게스트에서 컴파일까지 통과한 부분:**

| 계층 | 한 일 | 파일 |
| --- | --- | --- |
| 게스트 `MTLAccelerationStructure` 객체 클래스 | `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>` 신설; 팩토리 `+accelerationStructureWithSize:type:device:serializer:`; `size`는 생성 시 크기, `gpuAddress`는 0(저장은 호스트가 배치하고 회선 create에는 주소가 없다), `allocatedSize` = size, `storageMode` / `resourceOptions`는 Private, `hazardTrackingMode`는 Tracked, `cpuCacheMode`는 DefaultCache; `dealloc`은 `rgfxRetireThen:nullptr`로 다른 리소스와 같은 회수 경로 | `RgfxAccelerationStructure.h` / `.mm`(신설) |
| 디바이스 생성 진입점 | 진짜 생성 4개: `newAccelerationStructureWithSize:`, `…WithSize:resourceIndex:`, `…WithDescriptor:`, `…WithSize:withDescriptor:`; 뒤 세 개의 bottom/top level 타입은 descriptor의 `type`에서 가져온다(없으면 bottom level=1). 저장소 스냅샷의 `…WithBuffer:offset:` 두 개는 nil(당시 이유: create에 buffer 필드가 없으므로 "App 자체 buffer 위에 얹힌 객체"를 돌려주는 것은 거짓말). **회선 패키지는 이 두 개를 구현했고 실측 `OVER_BUFFER_BUILD_STATUS: 4` / `OVER_BUFFER_HIT: 1.000`** | `RgfxMetalDevice+AccelerationStructure.mm`(신설) |
| 회선 명령 | `RgfxSerializer::createAccelerationStructure(size, ty)`: `obj_id` 할당, `RgfxOpAccelerationStructureCreate{as_obj_id,size,ty}` 채움, `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`(0x21f) Post; `size==0`이면 빈 값 반환 | `RgfxSerializer.hpp` / `.cpp` |
| 크기 질의 | `accelerationStructureSizesWithDescriptor:`는 삼각형 수로 추정: 구조 160 B/삼각형 + 4096 B 시작 페이지, scratch 224 B/삼각형, 모두 4 KiB 올림; `heapAccelerationStructureSizeAndAlignWithSize:` / `…WithDescriptor:`도 같은 방식, 정렬 4096. **넉넉한 추정**이라 호스트가 이 크기로 할당한 `VK_BUFFER`가 반드시 충분하다 | `RgfxMetalDevice+Queries.mm` |
| 거절 표 | `RgfxMetalDevice+Unsupported.mm`에서 생성 셀렉터 6개와 `accelerationStructureSizesWithDescriptor:`의 거절을 지우고 `newIntersectionFunctionTableWithDescriptor:`만 남김 | `RgfxMetalDevice+Unsupported.mm` |

**컴파일 검증(Windows에서 파일만 고친 것이 아니라 게스트 안에서 컴파일):**

- 환경: `hhh@hhhdeiMac`, Darwin 25.6.0 / macOS 26.7.3, `xcrun clang++`가 `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk` 사용.
- `cd /tmp/R5/guest/bundle && make bundle` → 종료 코드 0, `grep -c "error:"` = 0, 산출물 `build/reims-graphics.bundle` 2,350,536 바이트.
- 새 목적 파일이 실제로 들어갔다: `build/obj/x86_64/shell/RgfxAccelerationStructure.o`(20,584 B), `RgfxMetalDevice+AccelerationStructure.o`(5,616 B).
- 산출물 심볼: `nm -gU`에 `_OBJC_CLASS_$_RgfxAccelerationStructure`, `_OBJC_METACLASS_$_RgfxAccelerationStructure`, `__ZN14RgfxSerializer27createAccelerationStructureEyj`; `strings`에 클래스 이름과 다섯 개의 `newAccelerationStructureWithSize…` 셀렉터.
- 첫 라운드의 유일한 오류는 `RgfxAccelerationStructure.mm`이 `rgfxLogFirst`를 쓰면서 `RgfxLogOnce.hpp`를 include하지 않은 것; include를 보태 0 오류.

**런타임 검증(실기, 새 드라이버를 시스템 로드 경로에 설치한 뒤 실행):**

테스트 프로그램 `mtas_create.m`(`MTLCreateSystemDefaultDevice()` → 구조 생성 → 크기 질의 → 인코더 질의), 두 번째 산출물(2,355,288 바이트, 00:48)을
`/System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics`
(`/Library/GPUBundles/reims-graphics.bundle`가 이곳을 가리킨다)에 설치하고 실행한 결과:

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
退出码=0
```

세 가지 결론: 생성이 실제로 정착했다(게스트 쪽 로직은 호스트가 거절하거나 상태가 OK가 아니면 nil을 돌려주는데 여기서는 `NON_NIL`이므로 CREATE가 회선을 끝까지 가고 호스트가 OK를 돌려줬다는 뜻); 1000 삼각형으로 167,936 / 229,376 바이트를 추정해 160 B, 224 B 추정 + 4 KiB 페이지 정렬과 일치; 테스트 당시 인코더 셀렉터는 존재했으나 nil을 돌려줬다(아래 두 번째 항목이 이후 진짜 객체가 된 과정).

이 라운드에서 드러나 고친 문제(모두 구현의 일부):

1. 크기 추정이 원래 descriptor 자체의 `triangleCount`만 읽어서, `MTLPrimitiveAccelerationStructureDescriptor`(기하가 `geometryDescriptors` 배열에 있다)를 읽을 때 0을 얻고 1000 삼각형에 4096 바이트만 보고했다 — 과소 할당. 지금은 `geometryDescriptors`를 합산하고, 인스턴스 descriptor는 `instanceCount`로 센다(인스턴스마다 한 단위로 추정, 넉넉함).
2. `accelerationStructureCommandEncoder` / `…WithDescriptor:`가 당시 드라이버에 구현이 없어 App이 호출하면 `unrecognized selector`로 죽었다. 먼저 두 셀렉터를 채우고(nil 반환), **이어서 진짜 인코더로 구현**: `RgfxAccelerationStructureCommandEncoder`(`RgfxCommandObjects.mm` 1869–2118행, 250행), `buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:` / `copyAccelerationStructure:toAccelerationStructure:` / 두 개의 `refitAccelerationStructure:` 오버로드(전체 재빌드로 구현) / `copyAndCompactAccelerationStructure:toAccelerationStructure:`(copy로 구현) / `endEncoding`; 실기에서 `ASC_ENCODER: NON_NIL`, `BUILD_STATUS: 4`, `HIT_DISTANCE: 1.000`. **이 두 셀렉터는 이제 nil이 아니며, 예전의 "여전히 RGFX_UNSUPPORTED"는 낡은 서술이다.**

**아직 하지 않은 부분:**

| 구멍 | 현황 | 막히는 곳 |
| --- | --- | --- |
| BUILD / COPY를 명령 흐름으로 옮기기 | 게스트는 여전히 제어 링 즉시 메시지(`RgfxSerializer.cpp` 1110행 `m_control.tryPost(RGFX_CMD_ACCELERATION_STRUCTURE_BUILD …)`, `wire.rs`에 `RGFX_OP_*ACCEL*` 없음). **2026-12-12에 호스트 측 지연 플러시로 의미를 맞췄다**: 플러시 지점을 그 버퍼의 `finish_command_buffer` 이후로 옮기고 정점은 디바이스 측 사본을 읽어, 같은 버퍼 blit→build가 `-1.000`에서 `1.000`이 됨 | 의미는 동등하고 제출이 한 번 더 있을 뿐; Metal의 인코딩 순서와 완전히 맞추려면 프로토콜 계층 op 가족이 필요하고 이는 최적화 항목 |
| 교차 함수 표 | **2026-12-12에 보충**: 파이프라인 상태의 생성 진입점(compute 1개 + render 5개 전 단계), `RgfxIntersectionFunctionTable` 클래스, opaque triangle 진입점, 다섯 렌더 단계와 compute 인코더 바인딩 모두 구현, 실기 프로브 `RESULT: PASS`("八" 참조) | 사용자 정의 intersector(box/curve)와 렌더 셰이더의 가시 표 슬롯 읽기 두 가지만 남고 모두 번역 계층에 있다, "八"의 실측 참조 |
| 힙 위 AS 생성 | 스냅샷의 `RgfxHeap.mm` 5곳 거절(679/685/692/699/707행); **회선 패키지는 구현**: `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | 스냅샷이 회선 패키지를 못 따라감; 회선 패키지 대응 소스를 찾아오거나 스냅샷에 CREATE의 힙 id + 오프셋을 보태야 함 |
| 인스턴스 빌드의 게스트 측 | 스냅샷은 메서드 본문이 `geometryDescriptors.firstObject`만 읽고 `vertexBuffer`를 요구하며 instance descriptor는 곧바로 `return`; **회선 패키지는 구현**: `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000` | "스냅샷이 바이너리보다 뒤짐"과 같음; overlay에 새로 더한 인스턴스 분기는 회선 구현과 다르고 미검증 실험 코드 |
| App 자체 buffer 위 AS | 스냅샷의 두 변형이 nil(`RgfxMetalDevice+AccelerationStructure.mm` 73/79행); **회선 패키지는 구현**: 셀렉터 존재, `NON_NIL`, 빌드 후 `HIT 1.000` | 위와 같음 |
| 압축 크기 되쓰기 | 스냅샷의 두 오버로드가 `RGFX_UNSUPPORTED`; **회선 패키지는 구현**: `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | 위와 같음 |

**지금 인코더가 동작하지만 의미가 아직 엄격하지 않은 이유:**

호스트의 CREATE / BUILD / COPY / BUILD_INSTANCES 처리는 **제어 링 위의 즉시 메시지**(`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` = 0x220, `decode/mod.rs` 5513행에서 받는 즉시 실행)이고, 고전 커맨드 버퍼 안의 blit / compute는 GPU 순서대로 실행되는 op다. 이 어긋남은 2026-12-12에 호스트 측에서 보완되었다: 빌드는 받을 때 먼저 보류되고(`PendingBuild` / `deferred_builds`), 뒤따르는 커맨드 버퍼의 `finish_command_buffer` 이후에 플러시되어 실행되며, 정점은 디바이스 측 사본을 우선 읽는다(게스트 매핑은 GPU가 쓰면 되쓰지 않고 CPU가 직접 채운 것만 비영 값이 있다). 그 결과 같은 버퍼 blit→build의 `STREAM_HIT_DISTANCE`가 `-1.000`에서 `1.000`이 되고 `stream2` / `stream3`도 함께 정상화되며 `query` / `inst`는 퇴행하지 않는다. Metal의 인코딩 순서와 엄격히 맞추려면 BUILD를 명령 흐름 op로 만들어야 하지만(게스트 `RgfxEncoder` append → 호스트 `decode` op 분기) 그건 최적화 항목이지 구멍은 아니다.

한 줄 현황: **생성, 바인딩, 삼각형 빌드, 광선 질의, 인스턴스 빌드, 힙 위 생성, 자체 buffer 생성, 압축 크기 되쓰기, 같은 버퍼 blit→build가 회선 드라이버 패키지에서 모두 통과했고 실기 `HIT_DISTANCE: 1.000`(TLAS를 거친 인스턴스 히트 포함); 이 문장은 **2026-12-15 재확인으로 폐기**: 표는 파이프라인 상태 쪽에서 이미 뚫렸고(엔트리, 렌더 5단계와 compute 인코더 바인딩, 렌더가 가시 표 슬롯을 읽는 것까지 실기 PASS), 아직 안 되는 것은 8.16(한 번의 dispatch에 여러 표가 각자 다른 intersector 인자)과 device급 `newIntersectionFunctionTableWithDescriptor:`가 nil을 반환하는 것뿐이다. 자세한 것은 9절.**

### 함수 포인터와 바이너리 함수

- `functionHandleWithBinaryFunction:` → nil. 회선에 고전 function handle 명령(0x236)은 있지만, 없는 것은 `MTL4BinaryFunction` 객체 자체다: 컴파일도 직렬화도 없으니 handle은 논의할 수 없다.

### 동적 라이브러리: 진짜 구현 둘, 거절 넷

이 초고는 "전부 nil, 회선에 이 계층이 없다"고 썼는데 소스와 불일치하여 2026-12-12 검토 후 고쳤다:

| 진입점 | 실제 | 근거 |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **진짜 구현**: `MTLLibrary.type == MTLLibraryTypeDynamic`을 요구하고 `RgfxDynamicLibrary` + `createDynamicLibrary`로 가서 호스트가 OK를 돌려줘야 객체 반환; 비-dynamic은 `MTLBinaryArchiveDomain` 5(x86 Mac에서 측정된 같은 문장) | `RgfxMetalDevice+Pipelines.mm:680`; `RgfxSerializer.cpp:1530`; `wire.rs:1478`의 `RGFX_CMD_DYNAMIC_LIBRARY_CREATE = 0x239` |
| `newDynamicLibraryWithURL:error:` | **진짜 구현**: 파일의 `.metallib`을 읽고 x86 Mac의 답대로 오류 보고(nil URL, 파일 읽기 실패, AIR slice 누락, 타입이 dynamic 아님) | 같은 파일 725행부터 |
| `newDynamicLibrary:computeDescriptor:error:`, `newDynamicLibraryWithDescriptor:error:`, `newDynamicLibraryFromURL:error:`, `newDynamicLibraryWithURL:options:error:` | 여전히 nil, `MTLDynamicLibraryDomain` / `MTLDynamicLibraryErrorUnsupported` | `RgfxMetalDevice+Unsupported.mm:303–334` |

쓸 수 있는지는 호스트에도 달렸다: 능력 비트 `RGFX_FEATURE_DYNAMIC_LIBRARIES`가 서지 않으면 `setCarriesDynamicLibraries(false)`이고 앞 두 개도 unsupported를 돌려준다(`RgfxMetalDevice.mm:1356`). 그래서 정확한 표현은 "프로토콜과 게스트 측 모두 있고, 호스트가 이 능력을 보고해야 통과"다.

### 인자 레이아웃 객체

`newArgumentEncoderWithLayout:`, `newIndirectArgumentEncoderWithLayout:`, `newIndirectArgumentBufferLayoutWithStructType:` → nil. 이 프로젝트의 인자는 호스트가 descriptor 레이아웃대로 처리하며(`RgfxArgumentEncoder`), Apple의 layout 객체 모델을 한 번도 쓰지 않으므로 게스트 측에서 layout 객체를 만들어도 회선에 얹을 의미가 없다.

### 리소스, sparse 및 기타

| 진입점 | 반환 | 이유 |
| --- | --- | --- |
| `newTensorWithDescriptor:error:`(두 오버로드) | nil + `MTLTensorDomain` / `InternalError` | 회선에 tensor 명령이 없고 호스트에도 백엔드가 없다 |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | 디바이스가 sparse 힙을 만들지 않아 placement sparse가 얹힐 곳이 없다 |
| `newSharedTextureWithHandle:withResourceIndex:` | **12-14 구현됨**: `newSharedTextureWithHandle:`로 전달, 진짜 공유 텍스처 반환 | 예전의 "nil, 호출자가 ID를 지정할 수 없다"는 소스와 불일치: `RgfxMetalDevice+Resources.mm:354/378`, 주석에 "공유 handle은 만든 프로세스가 준 id로 이름붙고, 여는 쪽이 그 id를 유지하며 호출자가 원하는 resourceIndex를 강요하지 않는다" |
| `newTextureViewPoolWithDescriptor:error:` | **12-14 구현됨**: `RgfxTextureViewPool`(비-nil) | 예전의 "뷰 풀이 회선에 없다"는 소스와 불일치: 진입점 `Unsupported.mm:299`, 클래스 `@implementation` 1440행; 내부는 `resourceViewCount` 슬롯 배열이고 `setTextureView:atIndex:`가 진짜 뷰를 만들며(`newTextureViewWithPixelFormat:` 등), `rgfxStore:atIndex:`가 뷰를 인자 표 해석용 이름 표에 등록하고 `gpuResourceID`를 돌려준다 |
| `newLateEvalEvent` / `newPerformanceStateAssertion:error:` / `newProfileWithExecutionSize:` | nil | 회선에 대응 개념이 없다 |
| `newRenderPipelineStateWithTileDescriptor:…`(동기·비동기 두 개) | 오류 콜백 | 회선에 tile 파이프라인 생성이 없고 tile 렌더는 render pass에서 일부만 가능 |
| `newLogStateWithDescriptor:error:` | 오류 `MTLLogStateErrorDomain` / `Invalid` | 셰이더 로그 상태가 회선에도 호스트 런타임에도 없다 |
| `MTL4CommandBuffer.machineLearningCommandEncoder` | nil | Metal 4의 ML 인코더: 회선에 `MACHINE_LEARNING` 관련 명령은 0개 |
| `MTL4Queue`의 `signalDrawable:` / `waitForDrawable:` | unsupported 기록 | 표시는 여전히 고전 drawable을 쓰고 Metal 4 큐에는 표시 의미가 없다 |
| `MTL4Queue`의 `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` | unsupported 기록 | sparse 페이지 매핑에 회선 명령이 없다 |

## 三、받되 저하되는 것, 그리고 원래 no-op으로 잘못 표시했던 두 구현

이 세 항목은 오류를 보고하지 않지만 실제로 일부를 덜 하므로 호출자가 전부 반영됐다고 오해하기 쉽다:

| 진입점 | 실제 |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **12-14부터 stride를 잃지 않는다**: 주소와 함께 stride도 `_bufferStrides` 사전에 기록하고, 렌더 인코더가 슬롯을 소비할 때 진짜로 `setVertexBuffer:offset:attributeStride:atIndex:`를 보낸다(`RgfxMetalDevice+Unsupported.mm:987–995` 기록, `:1364` 사용). 예전의 "stride 폐기"는 12-08 스냅샷 동작 |
| `renderCommandEncoderWithDescriptor:options:` | 인코더는 진짜로 만들고(options 없는 쪽으로 전달), options는 폐기: Metal 4의 병렬/일시중단 분할이 고전 회선에 없다(`Unsupported.mm:550`) |
| `MTL4CommandBuffer.useResidencySet:` / `useResidencySets:count:`, `MTL4Queue`의 add/remove residency | 게스트 측은 **진짜로 추적한다**: `RgfxResidencySet` 클래스가 구현되어 있고(`RgfxResidencySet.mm:57`), `RGFX_RESIDENCY_SETS_ON_X86 = 1`(`RgfxResidencySet.h:62`), NSCountedSet으로 사용 횟수를, 제출 순서로 allocations를 기록하고 제출 시 IOSurface를 명명한다; 회선에 상주 명령을 보내지 않는 것은 호스트가 이 할당을 생성부터 해제까지 계속 상주시키므로 의미가 이미 성립하기 때문 |

**초고가 틀렸다가 바로잡은 구현(no-op 아님):**

- `setImageblockWidth:height:`는 세 클래스에서 동작이 다르다(12-14 재검토 후 재작성, 그 전에는 셋을 하나로 뭉갔다): **고전 `RgfxComputeCommandEncoder`는 진짜 인코딩**(`RgfxCommandObjects.mm:6144` → `_enc->computeSetImageblockWidth(width, height)` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → 호스트 `ComputeCmd::SetImageblockWidth` → Vulkan `e.set_imageblock_size(width, height)`, `rt_platform/compute.rs:363`); **ICB의 `RgfxIndirectComputeCommand`도 진짜 인코딩**(`RgfxIndirectCommandBuffer.mm:1120`); **`RgfxMTL4ComputeEncoder`는 여전히 빈 구현**(`RgfxMetalDevice+Unsupported.mm:1152`가 `(void)width; (void)height;`). 그래서 1장 표의 "MTL4 인코더는 빈 op"이 맞고, 초고가 그것을 틀렸다고 본 것이 초고 자신의 판단 오류였다.
- `MTL4CommandBuffer`의 `pushDebugGroup:` / `popDebugGroup`: 고전 buffer로 투과하며 원래 진짜로 동작한다(초고도 그렇게 썼고 유지).

어느 날 어떤 App이 Metal 4에서 이상하게 동작한다면 먼저 이 표를 보라: "받되 저하" 경로를 탔을 수 있다.

## 四、왜 안 되는가: 다섯 가지 근본 원인

1. **회선에 대응 패킷이 없다.** 카운터, ML, drawable, tensor, 파이프라인 집합, 뷰 풀 — `wire.rs`에서 명령 이름을 찾아도 하나도 나오지 않는다. op 하나를 더하는 것은 한 줄 코드가 아니라 게스트 인코더, 호스트 디코드, Vulkan 백엔드, 그리고 그 C 헤더를 동시에 고치는 일이다.
2. **호스트 측에 대응 백엔드가 없다.** 패킷을 만들어도 호스트가 실행할 것이 있어야 한다: tile 파이프라인, sparse 힙, ML 추론에 모두 기성 구현이 없다.
3. **Metal 4의 일부 의미는 Apple 사설 객체 위에 자란다.** `MTL4Compiler`, `MTL4Archive`, `MTL4BinaryFunction`, layout 객체 — 이 객체들의 동작은 Apple 드라이버 안에 정의되어 있고 bundle은 등가물을 만들 수밖에 없는데, 등가물은 새 회선 명령을 요구하거나 Apple의 바이너리 형식을 모른다.
4. **고전 회선 프로토콜과 구조적으로 충돌한다.** Metal 4는 "표로 바인딩, 스레드로 스케줄, 큐로 제출"이고 고전 회선은 "슬롯별 바인딩, 그룹으로 스케줄, 단일 큐"다. 맞출 수 있는 것은 다 맞췄고(표→슬롯, 스레드→그룹, commit→고전 commit), 맞출 수 없는 것(간접 threads-per-grid, 병렬 render 인코더 옵션)은 인코딩하지 않을 뿐 구현한 척하지 않는다.
5. **마지막 한 고리만 남은 것도 있다.** 광선 추적이 여기 속하고 2026-12-12에 두 고리를 연달아 밀었다: 호스트 Vulkan 백엔드(`rt_platform/acceleration.rs`, 105,071 바이트), 네 회선 명령, 호스트 디코드, 게스트 바인딩, 게스트 `MTLAccelerationStructure` 객체 클래스와 생성 진입점 4개, **그리고 빌드 인코더(`RgfxAccelerationStructureCommandEncoder`, 진짜 BUILD/COPY 발행, 실기 `HIT_DISTANCE: 1.000`)까지 완료**; 인스턴스 빌드, 힙 위 생성, 압축 크기 되쓰기도 회선 패키지에서 통과했다. 남은 고리는 하나 — 교차 함수 표 — 과 BUILD를 제어 링 즉시 메시지에서 명령 흐름 op로 바꾸는 최적화 항목이다.

## 五、계속하려면 각각 무엇이 빠진가

| 보충하려는 능력 | 손대야 할 곳 | 어려움 |
| --- | --- | --- |
| Metal 4 광선 추적 | 빌드 인코더는 이제 쓸 수 있고, 회선 패키지에서 인스턴스 빌드, 힙 위 생성, 자체 buffer 생성, 압축 크기 되쓰기도 통과했다. 둘만 남았다: ① BUILD / COPY를 제어 링 즉시 메시지에서 명령 흐름 op로(게스트 `RgfxEncoder` append, 호스트 `decode`의 op 분기); ② 교차 함수 표(호스트 측에 호출 가능한 표와 SBT 매핑이 먼저 있어야 한다) | 시점: 같은 버퍼에서 정점을 채우는 blit이 build보다 먼저 실행되어야 하므로 결국 명령 흐름이어야 한다(지금은 호스트 지연 플러시로 등가 구현). 교차 표는 binary function / function handle 사슬이 먼저 완성되어야 한다 |
| Metal 4 컴파일러 / 파이프라인 집합 | 새 op: 파이프라인 descriptor → 바이너리, 그리고 집합 직렬화 | 호스트 측에 컴파일 사슬을 하나 더 여는 일이라 기존 고전 파이프라인 컴파일과 합치거나 나란히 두어야 한다 |
| 카운터 / 타임스탬프(`MTL4CounterHeap`) | GPU 타임스탬프 질의 op + 호스트 `vkCmdWriteTimestamp` 경로 | 시간 영역 변환, resolve의 buffer 레이아웃 |
| ML 인코더 | 한 가족의 새 op와 백엔드 | 지금 완전히 공백이라 재사용할 기반이 없다 |
| sparse / placement sparse | 호스트 sparse 힙 + 페이지 매핑 명령 | QEMU 디바이스의 비디오 메모리 모델이 "미매핑 페이지"를 표현할 수 있어야 한다 |
| Metal 4 큐의 drawable | present 의미의 op | 고전 drawable 표시 경로와 통일해야 하며 아니면 시점이 두 벌이 된다 |

## 六、스스로 확인하는 방법

```sh
# 이 클래스들이 파일에 진짜 있는지
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# 이 진입점들이 거절인지
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# 회선에 어떤 종류의 명령이 있는지
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs

# 광선 추적: 게스트 객체 클래스와 생성 진입점이 있는지(있으면 구현됨)
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp

# 광선 추적: 빌드 인코더가 진짜 객체인지(거절이 아닌지)
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm

# 광선 추적: 아직 진짜로 거절하는 지점(이것이 구멍)
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

찾지 못하면 그 능력이 회선에 정말 없다는 뜻이고, 찾았는데도 거절되면 "아직 안 썼다"는 뜻이며 5장의 표가 어느 계층이 빠졌는지 알려준다.

## 광선 추적 스텁의 구현 실황(2026-12-12 갱신)

아래 결론은 모두 이 맥의 macOS 게스트 실기 실행에서 온 것이고, 컴파일 통과로 추론한 것이 아니다.

### 구현되어 실행 근거가 있는 항목

| 항목 | 상태 | 근거 |
|---|---|---|
| `newAccelerationStructureWithSize:` 등 생성 진입점 4개 | 진짜 객체 | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | 진짜 인코더 객체(이전에는 nil) | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | 진짜로 `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` 발행 | `BUILD_STATUS: 4`(Completed) |
| 호스트 `build_triangles` 정점 출처 | 게스트 Shared 버퍼에 대응 Vulkan 버퍼가 없어 CPU 바이트 직쓰기로 변경 | `HIT_DISTANCE: 1.000` |
| compute 커널의 `acceleration_structure<>` 광선 질의 | 진짜 히트 | `TRACE_STATUS: 4`, `HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:toAccelerationStructure:` | 진짜 COPY 메시지 발행(wire `0x221`) | 통과 |
| `refit` / `copyAndCompact` | 전체 재빌드 / copy로 전환 | 의미는 등가, 최적은 아님 |

히트 판정: 광선 origin=(0.2,0.2,1.0), 방향 (0,0,-1), 삼각형 (0,0,0)-(1,0,0)-(0,1,0)이라 기하 거리가 정확히 1.0이고 실측 `1.000`.

### 구현되지 않은 항목과 이유

| 항목 | 이유 |
|---|---|
| ~~`newIntersectionFunctionTableWithDescriptor:`~~ | **2026-12-12 보충**: 가시 표의 어휘 체계를 쓰고(`FUNCTION_TABLE_CREATE`의 `_pad`를 1로 해 kind), opaque triangle 항목은 예약어를 쓰며, 바인딩은 `FUNCTION_TABLE_SET`을 재사용. device 수준 진입점은 여전히 nil(파이프라인 상태가 없어 핸들을 채울 수 없다), 파이프라인 수준 6개는 모두 통과 |
| ~~같은 커맨드 버퍼에서 "blit로 정점 먼저 쓰고 이어서 빌드"~~ | **2026-12-12 수정**: 빌드를 그 버퍼 제출 이후로 늦추고 정점은 디바이스 측 사본을 읽어 `mtas_stream` / `stream2` / `stream3`가 모두 `1.000`. 아래 절 참조 |

### 2026-12-12 두 번째 실측: 네 "구멍"이 실은 구현됨

上一판은 힙 위 생성, 자체 buffer 생성, 인스턴스 빌드, 압축 크기 되쓰기를 모두 구멍으로 적었는데 소스 스냅샷만 보고 내린 결론이었다. 회선에 실제 설치된 드라이버 패키지(2,477,744 B, `Contents/MacOS/reims-graphics`)로 게스트에서 다시 돌리니 네 항목 모두 통과:

| 항목 | 실측 출력 | 결론 |
|---|---|---|
| 인스턴스(상위) 빌드와 순회 | `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, `INSTANCE_PROVEN` | 진짜 구현: TLAS가 만들어지고, 광선이 `intersector<triangle_data, instancing>`으로 인스턴스 내부 삼각형을 맞히며 거리가 정확히 1.0 |
| App 자체 buffer 위 생성(`newAccelerationStructureWithBuffer:offset:`) | 셀렉터 존재; `NON_NIL` 반환; 빌드 `OVER_BUFFER_BUILD_STATUS: 4`; `OVER_BUFFER_HIT: 1.000` | 진짜 구현: 구조가 App buffer 위에 실제로 얹히고 빌드와 히트가 된다 |
| 압축 크기 되쓰기(`writeCompactedAccelerationStructureSize:toBuffer:offset:`) | `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | 진짜 구현: 구조 생성 후 크기를 대상 buffer에 쓰고, 쓰는 값은 구조가 차지한 페이지 크기 |
| 힙 위 생성(`MTLHeap newAccelerationStructureWithDescriptor:`) | `HEAP_SIZE_SELECTOR: YES`, `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | 진짜 구현: 힙이 크기를 보고하고, 힙에서 구조를 얻고, 빌드가 된다 |

재현 명령(게스트, 테스트 소스는 각 항목 괄호):

```sh
# 인스턴스: mtas_inst.m (BLAS 삼각형 + 인스턴스 1개의 TLAS + 인스턴스 순회)
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_inst mtas_inst.m && ./mtas_inst

# 자체 buffer / 압축 크기: mtas_gaps.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps mtas_gaps.m && ./mtas_gaps

# 자체 buffer 빌드 후 히트: mtas_gaps2.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps2 mtas_gaps2.m && ./mtas_gaps2

# 힙: mtas_heap.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_heap mtas_heap.m && ./mtas_heap
```

### 원래의 구멍: 같은 버퍼에서 blit 후 빌드(2026-12-12 수정)

원래 판단은 "빌드가 제어 링 즉시 메시지라 같은 커맨드 버퍼에서 blit 후 빌드의 순서를 믿을 수 없다"였다. 실측으로 순서가 근본 원인임을 확인했고 **정점 바이트 출처 문제가 아니다**: 호스트 측 A/B(`REIMS_BUILD_NO_CPU_BYTES`, 빌드가 게스트 CPU 매핑을 전혀 건드리지 않음) 결론이 같고 삼각형 회귀도 깨지지 않았다.

진짜 사슬은 두 가지가 함께 틀린 것:

- **실행 위치가 너무 이르다**: BUILD는 제어 링 메시지라 호스트가 받는 즉시 일회용 커맨드 버퍼를 submit하고 fence를 기다리는데, 정점을 쓰는 blit은 아직 게스트 커맨드 버퍼 안에 있어 `commit`되어야 제출된다. 빌드는 항상 blit보다 먼저 돌아 구조에 아무것도 없다.
- **정점을 잘못된 곳에서 읽는다**: 게스트 버퍼의 CPU 매핑은 **GPU 측이 절대 되쓰지 않으므로**, 빌드가 아무리 늦게 돌아도 매핑에는 버퍼 초기 전부 0이 들어 있고, 디바이스 측 사본만 충분히 늦을 때 올바르다.

수정 방법(`graphics.rs` + `decode/mod.rs` + `rt_platform/acceleration.rs`):

1. 지연 빌드의 플러시 지점을 "다음 커맨드 버퍼 **시작 전**"에서 "그 버퍼의 `finish_command_buffer` **이후**"(버퍼가 큐에 제출된 뒤)로 옮긴다. 그래서 빌드의 copy가 앞선 버퍼의 blit이 쓴 바이트를 읽는다.
2. 빌드 입력은 디바이스 측 사본을 우선 쓰고, 게스트 매핑에 실제 데이터가 있을 때(CPU가 직접 채운, 전부 0이 아닌)만 CPU 바이트 직쓰기를 쓴다. 이렇게 "CPU가 정점을 채운다"와 "GPU가 blit로 채운다" 두 경로가 모두 맞고 인스턴스 경로도 퇴행하지 않는다.
3. copy 뒤 배리어의 `dst_access_mask`에 `SHADER_READ`를 보태고(스펙은 빌드 입력 버퍼를 `ACCELERATION_STRUCTURE_BUILD` + `SHADER_READ`로 동기화하라고 요구), CPU 직쓰기 경로에는 `HOST → ACCELERATION_STRUCTURE_BUILD`의 `HOST_WRITE` 배리어를 보탠다.

수정 후 실기 실측(같은 exe, 2026-12-12):

| 프로브 | 수정 전 | 수정 후 |
| --- | --- | --- |
| `mtas_stream`(같은 버퍼 blit→build) | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2`(blit 별도 제출 후 빌드) | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3`(빈 버퍼 하나 추가) | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4`(CPU 정점 + 지연 빌드) | `1.000` | `1.000` |
| `mtas_stream5`(CPU 정점 + 무관 버퍼 blit) | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | 퇴행 없음 |

호스트 로그도 일치한다: 수정 전 `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`(전부 0), 수정 후 `written=false [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`(바로 그 삼각형).

남은 관련 구멍은 교차 함수 표 하나다. 빌드는 여전히 지연 플러시로 구현되어 게스트 명령 흐름의 op가 아니다; 의미는 등가이고 성능상 제출이 한 번 더 있으며, 앞으로 BUILD를 명령 흐름에 넣으면 이 지연 로직 두 곳은 지울 수 있다.

### 주의: 소스 스냅샷이 바이너리보다 뒤진다

저장소 `overlay/guest`의 게스트 소스는 12-08 스냅샷이라 인스턴스 분기, 힙, 자체 buffer, 압축 크기가 스냅샷에 정말 없다(그래서 上一판이 그것들을 구멍으로 기록했다). 이 스냅샷으로 드라이버 패키지를 다시 빌드(`make -j6 bundle`)하면 실측이 오히려 퇴행한다: `HIT_DISTANCE: -1.000`, 삼각형도 맞히지 못한다; 원래 패키지를 다시 설치하면 즉시 `1.000`으로 복귀한다. 따라서:

- 회선 능력은 **바이너리 패키지**를 기준으로 하고 문서는 실측대로 쓴다;
- 스냅샷에 새로 더한 인스턴스 분기(`RgfxSerializer::buildAccelerationStructureInstances` + 인코더 분기)는 **미검증 실험 코드**이고 회선 패키지 구현과 달라 검증된 능력으로 볼 수 없다;
- 이 불일치를 없애려면 회선 패키지에 대응하는 게스트 소스를 찾아 overlay에 합쳐야 하고, 낡은 스냅샷 위에 패치를 얹는 방식이 아니다.

## 七、스텁 감사(2026-12-12): 스텁마다 "정말 통과했는지" 대조

방법: `overlay/guest/bundle/src/*.mm`의 모든 `RGFX_UNSUPPORTED` / `return nil;`(약 270곳)을 뽑아 거절 메시지별로 48류로 묶고, 류마다 호스트 `wire.rs`의 명령, `decode/`의 분기, `reims-vgpu-vulkan`의 백엔드 구현, 그리고 실기 프로브와 대조했다. 결론은 두 가지가 아니라 네 가지다:

| 류 | 예 | 판정 |
| --- | --- | --- |
| ① 진짜 없음 | tensor, Metal 4 counter heap, ML 인코더, sparse/placement sparse, GPU 측 loop/conditional, tile 파이프라인, 파이프라인 집합, 동적 라이브러리 네 개, depth bounds와 color attachment mapping(회선에 op조차 없음) | 회선에 정말 명령이 0이고 호스트에도 백엔드가 없다. 스텁이 맞다 |
| ② 이미 통과했고 게스트 측 일부 진입점만 아직 거절 | 가시 함수 표: 호스트 `RGFX_FEATURE_FUNCTION_POINTERS` 세팅(실기 `SUPPORTS_FNPTR: 1`), `FUNCTION_HANDLE_CREATE`(0x236) / `FUNCTION_TABLE_CREATE`(0x237) / `FUNCTION_TABLE_SET`(0x238) 세 명령 + 호스트 `decode::function_table` + Vulkan `RtFunctionTable` 모두 존재; 게스트 compute 파이프라인의 `+tableOfPipeline:`(`RgfxFunctionTable.mm`)도 표를 만든다 | "호스트에 없다"가 아니다. **렌더 단계의 setter 들도 이제 거절하지 않는다**: `RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308` 다섯 개가 모두 `newVisibleFunctionTableWithDescriptor:stage:`(1559행)로 전달해 본 파이프라인 + stage로 진짜 표를 만든다(8.1에서 정착). 이 행의 "렌더 단계 setter 들은 아직 거절"은 12-08의 낡은 서술 |
| ③ 스냅샷이 회선 패키지보다 뒤짐 | 인스턴스 빌드, 힙 위 생성, 자체 buffer 생성, 압축 크기 되쓰기, 교차 함수 표 이외의 AS 진입점 | 회선 패키지 실측은 모두 통과("두 번째 실측"); 저장소 스냅샷에는 아직 스텁 |
| ④ 조건부 스텁, 구멍 아님 | `residency sets` 10곳 모두 `#if RgfxMakesResidencySets` 안, `kNoMeshes` 27곳은 "이 인코더에 mesh 파이프라인이 없다"는 가드, `function pointers, where the host makes none`은 `supportsFunctionPointers`가 결정 | 플랫폼 분기/사전 검사라 미구현으로 보고 보충하지 말 것 |

감사 중 발견해 이미 고친 **거짓 구멍** 하나: 게스트 `supportsRaytracing`이 계속 NO를 답했다 — 호스트 `rt_platform/answers.rs`가 `Some(false)`로 못박았는데 가속 구조는 오래전에 통과했다. 실기 실측(수정 전):

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_FNPTR: 1
SUPPORTS_RAYTRACING: 0        <- 거짓 구멍: 구조는 만들고 맞히는데 능력 비트는 없다고 답한다
DEVICE_INTERSECTION: NIL      <- device 수준 진입점은 여전히 nil(Metal의 표는 파이프라인 상태가 만든다), 파이프라인 수준은 통과
```

device 수준 `newIntersectionFunctionTableWithDescriptor:`는 nil을 유지한다: 파이프라인 상태가 없으니 그 stage의 핸들을 채울 수 없고, device 수준 가시 표 진입점과 같은 이유다. 진짜 표 생성 진입점은 파이프라인 상태의那几个이고 2026-12-12에 전부 통과했다, 문서 말미 "八" 참조.

수정은 두 곳이고 하나만 고치면 효과가 없다:

1. `rt_platform/answers.rs`: `Facts`에 `raytracing`을 더하고, 값은 rt 디바이스 생성 후 `VK_KHR_acceleration_structure`가 실제 활성인지(`device.extensions()`에 있어야 참)로 정하며, `identity`의 `supports_raytracing`을 못박은 `Some(false)`에서 그것을 따르게 바꾸고 단위 테스트를 보탠다.
2. `graphics/device_info.rs`의 `lane()`: 여기서 `supports_raytracing`(과 `supportsRaytracingFromRender`, `primitiveMotionBlur` 등)을 **다시 `Some(false)`로 강제**하고 있었고 그건 이른 실험 단계의 보수적写法이었다. 첫 번째만 고치면 여전히 효과가 없는 이유가 이것이다 — 수정 전 호스트 로그에 참과 거짓 두 줄이 나온다:

```
REIMS_RT: acceleration_structure_enabled true        <- 플랫폼은 맞게 계산
REIMS_IDENTITY: flags […, 0, 0, 0, 1, 0, 0, 0, 0]     <- 13번째 비트(supportsRaytracing)가 lane()에 의해 다시 0
```

강제 false 목록에서 `supports_raytracing`을 빼낸 뒤:

```
REIMS_IDENTITY: flags […, 0, 1, 1, 0, 0, 0, 0]        <- 13번째 1, 14번째(함수 포인터) 1
게스트 프로브: SUPPORTS_RAYTRACING: 1
```

`supportsRaytracingFromRender`는 false로 남겼다: 프래그먼트에서 광선을 쏘는 것을 아직 실측하지 않았으니 프로브가 생기면 뒤집는다(**뒤집었다: 2026-12-13 프래그먼트 프로브 `fragrt.m` PASS 후 `true`로 변경, 8.12 참조**). 회귀: `mtas_stream` / `mtas_query` / `mtas_inst`는 수정 후에도 `1.000` / `HIT_PRIMITIVE: 0` / `INSTANCE_PROVEN`이고 퇴행이 없다. 이 항목은 스텁을 채우는 것보다 중요하다: App은 보통 `supportsRaytracing`을 먼저 묻고 NO라고 답하면 곧바로 래스터 경로로 가므로 뒤의 광선 추적 구현이 차례를 얻지 못한다.

함수 포인터 쪽도 분명히 해야 한다: `newVisibleFunctionTableWithDescriptor:`가 **device**에서 nil을 돌려주는 것은 Metal 자체의 폐기된 진입점을 따른 것이고(표는 파이프라인이 만든다) 호스트 구멍이 아니다; 진짜로 표를 만드는 것은 `MTLComputePipelineState`의 그 진입점이고 이미 구현되어 있다.

실기에서 교차 함수 표도 보충되었다(2026-12-12, 말미 "八"): 파이프라인 상태의 생성 진입점, 어휘 표, opaque triangle 진입점, 다섯 렌더 단계와 compute 인코더의 바인딩이 모두 있고 실기 프로브 `RESULT: PASS`. 아직 안 되는 것은 박스/커브용 사용자 정의 intersector(`setFunction`은 삼각형이 받는 어휘만 채울 수 있고 번역 계층은 box/curve 교차를 여전히 `not_implemented`로 처리)와 렌더 셰이더에서 가시 함수 표 슬롯을 **읽는** 것(번역 계층이 `DrawInput { cause: Slot }`을 보고)이다. 두 경계 모두 "八"에 실측 근거와 함께 적었다.

## 八、교차 함수 표와 렌더 가시 표: 보충 후의 실측(2026-12-12)

앞 절들에서 "교차 함수 표"를 남은 진짜 구멍으로 기록했다. 이 절은 보충 후의 실황이다. 결론을 먼저: **교차 함수 표의 객체, 어휘, opaque triangle 진입점, 다섯 렌더 단계와 compute 인코더의 바인딩이 모두 통과했고 실기 프로브 PASS**. 렌더 단계의 가시 표도 생성, 핸들 채움, 바인딩, 제출이 된다. 여전히 안 되는 것은 둘뿐이고 둘 둘 다 그 뒤 8.9 / 8.13 / 8.15에서 마감하고 실기 프로브를 돌렸다. 지금 열려 있는 것은 8.16(한 번의 dispatch에 여러 표가 각자 다른 intersector 인자)뿐이다. 이전 판의 이 서술은 폐기.

### 8.1 무엇을 바꿨나

게스트 측(실기 패키지 소스 `~/r/guest/bundle/src`):

| 파일 | 변경 |
| --- | --- |
| `RgfxFunctionTable.h/.mm` | `RgfxIntersectionFunctionTable` 신설(`MTLIntersectionFunctionTable` 구현): `+tableOfPipeline:stage:count:device:serializer:`, `setFunction:atIndex:`, `setFunctions:withRange:`, `setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` 및 그 range 형식; `gpuResourceID` / `allocatedSize` / `resourceOptions`는 create 응답에서 채운다. `setBuffer:offset:atIndex:`와 `setBuffers:`는 로그 한 번만 남기고 밖으로 보내지 않는다(호스트에 교차 함수 인자 경로가 없다) |
| `RgfxSerializer.hpp/.cpp` | `createIntersectionFunctionTable`(같은 `FUNCTION_TABLE_CREATE`에서 `_pad`를 1로 해 kind), `setFunctionTableEntriesOpaque`(항목 id를 `0xFFFF…FFFF`, 즉 "핸들 없는 id"로) |
| `RgfxComputePipelineState.mm` | `newIntersectionFunctionTableWithDescriptor:`를 `RGFX_UNSUPPORTED("ray tracing")`에서 진짜 표 생성(stage 0)으로 |
| `RgfxRenderPipelineState.mm` | 다섯 개의 `newXxxIntersectionFunctionTableWithDescriptor:`와 `newIntersectionFunctionTableWithDescriptor:stage:`를 디바이스 전달/nil 반환에서 본 파이프라인 + 해당 stage의 표 생성으로; 다섯 개의 `xxxFunctionHandleWithFunction:`을 빈 구현에서 `functionHandleWithFunction:stage:` 전달로; 다섯 개의 `newVisibleFunctionTableFromXxxStageWithDescriptor:`를 디바이스 전달(디바이스는 항상 nil)에서 본 파이프라인의 stage 판 전달로 |
| `RgfxCommandObjects.mm` | compute 인코더 2개 + 다섯 렌더 단계 각 2개(단일과 range)의 `setIntersectionFunctionTable(s)`를 빈 구현에서 실제로 `computeSetVisibleFunctionTable(s)` / `renderSetVisibleFunctionTable(s)`를 보내도록: 교차 표와 가시 표의 어휘와 바인딩 의미가 완전히 동일 |

호스트 측:

| 파일 | 변경 |
| --- | --- |
| `crates/reims-vgpu-graphics/src/wire.rs` | `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX` 추가, opaque triangle 항목이라 핸들이 아니라는 주석 |
| `crates/reims-vgpu/src/graphics/decode/function_table.rs` | `function_table_set`을 "한 메시지 한 `set_functions`"에서 같은 kind의 run 분할로: 핸들 run은 `set_functions`, opaque run은 `set_opaque_triangles`, range는 구간별로 진행 |
| `crates/reims-vgpu-vulkan/src/core/platform/function_table.rs` | trait에 `set_opaque_triangles(range)` 추가, 문서에 "예약어이며 삼각형 후보는 그대로 받는다" 명시 |
| `crates/reims-vgpu-vulkan/src/rt_platform/function_table.rs` | 구현: `range.location`이 32비트를 넘으면 `u32::MAX`로 보고 범위 밖은 rt의 거절로 계수(`RtRefusal`) |
| `crates/reims-vgpu-vulkan/src/core/testkit/impls/function_table.rs` | Fake 구현: 항목을 `set`에서 `opaque` 집합으로 옮기고 범위 밖은 설정하지 않음 |
| `vendor/metal2vulkan/crates/metal2vulkan-runtime/src/function_table.rs` | `VisibleFunctionTable`에 `set_opaque_triangle(index)`와 `set_opaque_triangles(first, count)` 추가, `FunctionHandle::RESERVED_WORD`를 쓴다(`bind/table.rs`의 어휘 레이아웃과 일치) |

### 8.2 실기 프로브(실기 패키지, exe 256,009,216 바이트)

교차 함수 표(`mtas_itable`, compute 파이프라인 1개 + render fragment stage 1개, 각 4개 항목, opaque와 nil을 채우고 buffer 0에 바인딩해 삼각형을 그림):

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_RAYTRACING: 1
COMPUTE_PIPELINE: OK
COMPUTE_INTERSECTION_TABLE: OK
COMPUTE_TABLE_RID: 170983424
COMPUTE_TABLE_SIZE: 4096
COMPUTE_TABLE_OPTIONS: 512
COMPUTE_TABLE_ENTRIES: OK
COMPUTE_TABLE_BUFFERS: OK
RENDER_PIPELINE: OK
RENDER_INTERSECTION_TABLE: OK
RENDER_TABLE_RID: 171048960
RENDER_COMMIT: COMPLETED
PIXEL: ff407fbf
RESULT: PASS (0 failures)
```

렌더 단계 가시 표(`mtas_vftbind`: `functionHandleWithFunction:stage:`로 핸들 획득 → fragment 가시 표 생성 → `setFunction:atIndex:` → buffer 0 바인딩 → 삼각형 그림):

```
RENDER_PIPELINE: OK
FRAGMENT_HANDLE: OK
FRAGMENT_VISIBLE_TABLE: OK
TABLE_RID: 170983424
COMMIT: COMPLETED
RESULT: PASS (0 failures)
```

### 8.3 그때 아직 안 되던 두 가지와 근거(두 번째 항목은 8.15에서 고침)

1. **사용자 정의 intersector(box/curve)**. 표의 어휘는 쓸 수 있고 바인딩도 되지만 번역 계층은 box/curve 교차를 여전히 `Unsupported::not_implemented(Feature::IntersectionFunctionTable)`로 처리한다(`vendor/metal2vulkan/.../lower/raytracing/mod.rs`의 `intersection_candidates`와 `select_table`): 받아들이는 것은 "각 리더가 intersect 호출에서 이 표만 읽는" 형태뿐이다. 지금 표현할 수 있는 것은 Metal 계약의 "삼각형 후보는 그대로 받는다" 절반이고 box/curve 사용자 정의 intersector는 백엔드가 그 기능을 만들 때까지 기다린다.
2. **렌더 셰이더가 가시 표 슬롯을 읽는 것**. 표 생성, 핸들, 바인딩, 제출이 모두 통과하지만(앞 절 PASS), 표를 실제 입력으로 읽는 프래그먼트 셰이더는 번역 계층이 파이프라인을 거절한다:

```
RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }
newRenderPipelineStateWithDescriptor:error:: metal2vulkan-runtime refused it
  (a render pipeline state with DrawInput { cause: Slot } is not built)
```

같은 프로브에서 셰이더가 표 인자를 빼고 바인딩만 남기면 `RENDER_PIPELINE: OK`, `COMMIT: COMPLETED`. 경계는 분명하다: **렌더 단계의 표 객체와 바인딩은 구현되었고, 표를 읽는 것은 번역 계층의 렌더 입력 슬롯에서 막힌다**.

*（2026-12-14 재확인: 이 항목은 **이미 고쳤다**, 8.15 참조 — 런타임이 렌더 입력을 세울 때 `kind == BufferKind::Buffer`인 일반 버퍼만 받던 것을 그만두고 세 가지 BufferKind를 모두 읽기 전용 버퍼로 descriptor에 넣는다. 위 단락과 오류 원문은 이력으로 남기며 "렌더에서 표를 못 읽는다"고 판단하지 말 것。）*

교차 함수 인자(`setBuffer:offset:atIndex:`)는 게스트 측에서 로그 한 번만 남기고 밖으로 보내지 않는다: 호스트에 교차 함수 인자 경로가 없어 보내면 거절된다. 적어 두는 편이 위장보다 낫다.

### 8.4 사용자 정의 intersector의 AIR 프런트엔드(2026-12-12 밤, 커밋 `71a19d3`)

변경 전에는 교차 함수를 포함한 MSL이 AIR에도 들어가지 못했다: `metal2vulkan-air`의 복호가 메타데이터 첫 단계에서 벽에 부딪혔고, `air.intersection`이 `abi/module.rs`의 알려진 키 표에 없었다.

```
DECODE ERR: InvalidInput(InputError { kind: Abi(UnknownKey),
  at: Metadata { entry: Some("air.intersection"), arg: None, key: None }, saw: None })
```

지금은 통과한다: `air.intersection`을 `Named::Intersection`으로 인식하고, 항목별로 함수, 후보 타입(`air.bounding_box` / `air.triangle` / `air.curve` 태그로 판정), 인자 개수를 읽어 `AirAbi::intersection_functions`에 담고, 심볼 이름으로 라이브러리 함수 항목에 등록한다(`EntrySource::Intersection`은 `FunctionSource::Visible`을 지난다). 실기 AIR로 대조:

```
box_isect.air  -> DECODE OK: entries=0 structs=0 visible=0 isect=1
                  isect func=Some("box_isect") kind=BoundingBox params=5
k_noop.air     -> DECODE OK: entries=1
```

`params=5`는 정확히 `origin / direction / min_distance / max_distance / primitive_id`이고 WWDC20의 전개식과 일치하며 추가 바인딩 버퍼가 없다. 교차 함수는 이름도 가진다(복호 시 심볼에서 가져온다). `Entry`에 `intersector: 표 항목 어휘 → 함수`가 늘었고 디스패치 구현이 바로 쓴다. lowering에서 별도 표를 만들 필요가 없다.

**이것은 "복호되고 등록된다"까지이고 아직 히트하지 않는다.** 런타임 디스패치는 한 줄도 쓰이지 않았고 동작은 8.3과 완전히 같다. 문서의 입장은 불변. 실제로 돌리려면 셋이 필요하다:

1. `lower/raytracing/emit.rs`의 `traverse()`에서 AABB 후보(타입 1)는 지금 그대로 건너뛴다. 후보 박스를 가져와 교차 함수를 호출하고 받아들이면 `OpRayQueryGenerateIntersectionKHR(t)`를 내도록 바꾼다.
2. 교차 함수 호출은 canon 계층에서 합성해야 한다 — `intersect()`는 intrinsic이라 AIR에 표 항목 간접 호출이 없고, `devirt`의 "간접 호출을 고쳐 쓰는" 길이 비어 있다. `link.rs`의 `Candidate { word, def }`와 `LinkedName.handle`이 "표 항목 어휘 → 임포트된 함수"를 준비했고, 빠진 것은 블록, 호출, 반환값 선택의 생성이다.
3. 교차 함수가 추가 버퍼를 읽는 것(`setBuffer:offset:atIndex:`)은 게스트 측이 아직 밖으로 보내지 않고 호스트에도 경로가 없다.

이것이 지금 구멍의 정확한 형태다: **"AIR 프런트엔드에 교차 함수가 전혀 없다"가 아니라 "프런트엔드는 있고 디스패치가 없다"**. AIR의 출처도 적어 둔다: 게스트에 `metal` 커맨드라인 컴파일러가 없고 `MTLBinaryArchive` 직렬화는 102 B의 빈 파일만 낸다. 쓸 수 있는 것은 같은 계층의 사설 SPI `-bitcodeData`다(프로브 두 줄: protocol 선언, 이어서 `[(id<SPIProbe>)fn bitcodeData]`).

### 8.5 교차 함수 서명을 복호해 디스패치의 남은 범위가 좁아짐(2026-12-12 심야, 커밋 `6ebc59b`)

디스패치가 교차 함수를 호출하려면 먼저 서명을 알아야 한다. Apple의 바운딩 박스 서명은 고정 다섯 항목·고정 순서이고 결과는 `accept_intersection`과 `distance`를 가진 구조체다. 이제 이것은 "문서에 그렇게 적혀 있다"가 아니라 코드로 얻는 데이터다: `abi::IntersectionFunction::layout()`이 kind와 인자 개수로 `Vec<IntersectionParam>`(`Origin / Direction / MinDistance / MaxDistance / PrimitiveId`)과 `IntersectionResult { accept, distance }`를 돌려주고, 삼각형, 커브, 인자가 다섯 미만인 것은 일괄 `None`(이것들은 계속 거절한다. 틀린 인자로 호출할 수 없다). 실기 대조에서 `box_isect.air`는 `params=5`, `layout=Some(...Origin, Direction, MinDistance, MaxDistance, PrimitiveId...)`, 단위 테스트 3개 통과.

덤으로 앞판의 한 문장을 바로잡는다: **SPIR-V 쪽에는 "두 번째 함수를 컴파일하는" 경로가 실제로 있고** 없는 것이 아니다. `spirv/builder/module.rs:984`의 `kept_routine(ret)`은 "lowering이 한 번 정의하고 여러 곳에서 호출하는" 함수용(지금 texel/샘플링 emulation이 쓴다), `function.rs:339`의 `param(ty)`는 인자를 더하고, `ops/memory.rs:191`의 `call(func, args)`는 `OpFunctionCall`을 낼 수 있다. 따라서 "같은 모듈에 다섯 인자·`{accept, distance}` 반환 함수를 두고 `traverse`에서 호출"은 builder 계층에서는 통과한다.

진짜로 남은 것은 한 항목뿐이고 범위는 앞보다 좁다: **교차 함수 자체의 AIR body를 그 routine에 컴파일하는 것**. 지금 `lower/emit.rs:1645`의 `emit_module`은 `e.module.func(e.func)`(진입점 body)만 취하고, `EmitCx::for_new_function`(`emit.rs:288`)은 "같은 body의 래퍼 함수, 동일 entry 동일 plan"이라 다른 AIR 함수체로 갈아끼울 수 없다. `Entry`(`canon/mod.rs:234`)도 한 진입점 함수를 위해整套의 canonicalization(`ep`, `cfg`, `dom`, `structs`…)을 만들고 두 번째 것은 없다. 그래서 디스패치 구현의 최소 절개는: **canon이 비-진입점 함수에 대해서도 lower 가능한 단위를 낼 수 있게 하고**, lowering이 `kept_routine`으로 컴파일하고, 마지막에 `traverse`의 AABB 분기와 `GenerateIntersection`을 잇는 것이다. 여전히 코어 계층의 변경이라 몇 줄로 끝나지 않지만 경계는 분명하고 "되는지 모른다" 상태가 아니다.

### 8.6 서명을 AIR에서 진짜로 읽고 `Stage::Intersection`을 통과시킴(2026-12-12)

8.5의 "`layout()`이 kind와 인자 개수로 다섯 항목을 돌려준다"는 **추론**이었다: 개수는 맞고 kind도 맞고 순서는 Apple 문서에서 온 가정이다. 지금은 **진짜로 읽는다**: 다섯 인자 id와 결과 필드는 `!air.intersection` 노드의 자식 목록에 있다(결과 목록이 먼저: `air.accept_intersection`, `air.distance`; 인자 목록이 뒤: `air.origin`, `air.direction`, `air.min_distance`, `air.max_distance`, `air.primitive_id`, 각 항목에 `air.arg_type_name`, `air.arg_name`, `air.arg_unused`). 이것들은 함수 인자 속성에 **없다** — 먼저 속성에서 읽으면 실측 `attrs=[]`이고 앞판의 가정에는 데이터 근거가 없었다.

수정: `abi/module.rs`의 `intersection_signature()`가 이 노드를 따라 `params_roles`와 `result`를 `IntersectionFunction`에 기록하고, `layout()`은 "앞 다섯 id가 정확히 Apple의 다섯이고 순서가 맞을" 때만 `Some`을 돌려주며, 재배열, 결항, 태그 없음은 일괄 `None`(계속 거절해 틀린 인자로 호출하지 않는다). 실측 `box_isect.air`는 `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`, 새 단위 테스트 3개(재배열 거절, 태그 없음 거절, 네 인자 거절)가 항목별로 커버.

동시에 `Stage::Intersection`을 ABI에 실제로 넣었다: `metal2vulkan-air` 쪽의 `stage_bit`(어느 stage 비트에도 속하지 않아 0을 돌려줌)와 `max_total_threads`(`None`) 두 곳, `metal2vulkan` 쪽 5곳(반사 거절, `Payload` 슬롯 거절, `library::FunctionStage::Intersection`(변종은 원래 있었고 TYPE 6), `memory::static_root::stage_of`를 `Result` 반환으로 바꾸고 호출자가 거절, `stage_io::plan`의 stage 기본 블록 빈 구현). 컴파일 `EXIT=0`, 전체 617 passed / 1 failed(유일한 실패는 `metal2vulkan-validation/.../engine` fixtures 디렉터리 누락의 오래된 케이스로 이번 변경과 무관).

**이 단계는 실행 시 동작을 바꾸지 않는다**: 교차 함수는 여전히 `lower/raytracing/mod.rs:1265`에서 일괄 거절(`Feature::IntersectionFunctionTable`)이고 한 줄도 위장하지 않았다. 단지 "인자가 어디서 오고 결과가 무엇이며 컴파일 가능한 단위인지"를 추측에서 실측 데이터로 바꾼 것이다.

### 8.7 디스패치의 토대: 교차 함수가 "같은 모듈의 두 번째 컴파일 가능 함수"가 됨(2026-12-12)

8.5/8.6이 남긴 한 문장은 "`emit_module`은 진입점 body 하나만 컴파일한다". 이것을 세 손으로 풀었다:

1. **canon 측**: `Entry::function_entry(func, ep)`(`canon/mod.rs:337` 근처)가 같은 모듈, 같은 structs/samplers/facts를 쓰고 `func` 자체 body만 위해 `cfg`/`dom`을 다시 계산해 독립 단위로 lower 가능한 `Entry` 뷰를 돌려준다. "모듈은 정확히 하나의 정의 함수를 가진다"는 옛 불변식에는 **손대지 않는다** — 그것은 `Entry` 구성에 대한 제약이고 뷰에 대한 제약이 아니다.
2. **select 측**: `Plan`에 `intersector: Option<Intersector>`(`intersector = def + 교차 EntryPoint + 자체 Plan`). `select()`는 진입점 계획 뒤에 `e.intersector`가 가리키는 함수로 재귀 `select`를 돌려 두 번째 `Plan`을 `Box`에 넣는다. 재귀는 자전하지 않는다: `function_entry`가 뷰의 `intersector`를 `None`으로 만든다.
3. **emit 측**: `emit_module`은 `declare()` 뒤, 진입점 함수 앞에 `emit_intersection_function()`으로 두 번째 body를 SPIR-V 함수로 구조화하고 `finish()`해 얻은 `FuncId`를 `EmitCx::intersector`에 저장. 진입점의 `traverse`는 이후 여기서 피호출 함수를 가져온다. 피호출자를 먼저 컴파일하고 호출자를 나중에 컴파일해 builder의 `UnfinishedFunction` 제한을 피하고, `declare()`는 모듈 수준 선언(타입, 글로벌, 공유 루틴)이라 두 함수가 공유하고 중복 선언하지 않는다.

현황: `mtv-check.sh` EXIT=0, 전체 air 테스트 617 passed / 1 failed(유일한 실패는 validation fixtures 누락의 오래된 케이스). **실행 시 동작은 여전히 한 줄도 바뀌지 않는다**: `lower/raytracing/mod.rs:1265`는 종전대로 일괄 거절이고 `traverse`의 AABB 분기는 종전대로 commit하지 않으므로, 통합해도 "지원하는 것처럼 보이는" 가짜 상이 나오지 않는다.

남은 셋, 경계는 구체적이다:

1. **교차 함수의 서명 발행**. 진입점의 `OpFunctionParameter`는 지금 바인딩(buffer/texture/AS)만 낸다. 교차 함수의 다섯 항목은 **값 인자**(`vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`)이고 `{ bool accept, float distance }`를 돌려준다. `ParamRole::IntersectionArgument(_)`는 lowering에서 `LowerFamily::RayTracing`에만 연결되어 있고 "함수 인자로 발행하는" 구현이 없어 보충해야 한다.
2. **후보에서의 호출**. `traverse()`의 AABB 분기는 `OpRayQueryGetIntersectionPrimitiveIndexKHR(query, Candidate)`를 `primitive_id`로 가져오고, 쿼리 자체의 `origin/direction/tmin/tmax`로 `EmitCx::intersector`를 호출하며, `accept`가 참이면 `OpRayQueryGenerateIntersectionKHR(distance)`를 내고 `Proceed`.
3. **거절 해제**. `lower/raytracing/mod.rs:1265`의 `refuse(Feature::IntersectionFunctionTable)`를 "`plan.intersector`가 있으면 통과"로 바꾼다.

검증 결론 하나를 더한다(우회를 피하려고): **AABB 후보의 primitive id는 얻을 수 있다**. `SPV_KHR_ray_query`의 `OpRayQueryGetIntersectionPrimitiveIndexKHR`에 대한 규정은 하나뿐이고 — `ProceedKHR`가 true를 돌려주지 않았을 때 미정의 — `GetIntersectionBarycentricsKHR` / `FrontFaceKHR`처럼 후보 타입이 Triangle일 것을 추가로 요구하지 않는다. 따라서 "바운딩 박스 intersector의 `primitive_id`를 `Candidate`에서 얻는" 것은 Vulkan 측에서 적법하고 이 길은 가능하다. "자체 순회에 인라인할 수밖에 없다"로 바꿀 필요가 없다.

### 8.8 남은 셋을 모두 완료: 서명, 후보에서의 호출, 거절 철거(2026-12-12)

8.7의 셋은 같은 날 모두 정착했다. 하나씩 대조한다:

1. **서명 발행**(`lower/emit.rs`의 `emit_intersection_function`). 교차 함수는 `mb.function(void)`가 아니라 진짜 서명으로 발행한다: `vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`의 다섯 `OpFunctionParameter`, `{ bool accept, float distance }`의 `OpTypeStruct` 반환. 인자는 AIR의 `Value::Arg(0..4)` 순서로 `EmitCx`에 `hold`되고 함수체가 이 다섯 값을 읽는다. 호출 지점의 다섯 오퍼랜드와 일대일.
2. **후보에서의 호출**(`lower/raytracing/emit.rs`의 `traverse`). 루프 안에서 삼각형 commit 뒤에 한 단계 추가: 후보 타입이 바운딩 박스(`OpRayQueryGetIntersectionTypeKHR` == 1)일 때 `OpRayQueryGetIntersectionPrimitiveIndexKHR(Candidate)`를 `primitive_id`로 하고, 쿼리 자체의 `origin/direction/tmin/tmax`로 교차 함수를 호출하며, `composite_extract`로 `accept`와 `distance`를 뽑고 `accept`가 참이면 `OpRayQueryGenerateIntersectionKHR(distance)`를 내고 종전대로 `Proceed`로 다음 바퀴.
3. **거절 철거**(`lower/raytracing/mod.rs`). 표 인자 가드를 "교차 후보가 있으면 일괄 거절"에서 "계획에 호출할 교차 함수(`cx.entry.intersector.is_some()`)가 있거나 비-후보 표가 있으면 통과"로 바꾸고, 표를 유지하면서 호출할 함수가 없을 때만 거절.

한 가지 **호출 게이트**를 더해 "표에 다른 함수가 바인딩되어 있는데 자체 intersector를 호출하는" 것을 막는다: `Intersector`에 `word`(표 항목이 그것을 고르는 `FunctionHandle` 어휘)를 두고 `EmitCx::intersector_word`로 발행 측에 나른다. 바운딩 박스 분기는 먼저 후보의 `InstanceShaderBindingTableRecordOffset`으로 표 항목 어휘를 읽고 **이 `word`와 같을 때만 호출**한다. 빈 표, 미바인딩 표, 빈 항목, opaque triangle 예약어(1), 다른 함수의 어휘는 일괄 호출하지 않고 후보는 삼각형 규칙을 따른다. 이렇게 "호출할지"는 실행 시의 표 내용이 결정하고 컴파일 시에 위장하지 않는다.

새 SPIR-V 면: `RayQueryInst::Generate { query, t }`(`OpRayQueryGenerateIntersectionKHR` = 4475), `builder::ops::ray::ray_query_generate`, 직렬화 값 목록과 `Write::Pointer` 분기; `spv.rs`에서 4475의 `#[cfg(test)]`를 떼고(`Debug for Op`의 대응 arm도 같이 떼지 않으면 비-test 빌드의 match가 비망라).

**본机 검증**(본机에 validation profiles가 없어 "실제로 진입점을 컴파일하는" 계층에는 도달하지 못하므로 구조 계층까지):

- `mtv-check.sh` EXIT=0(`cargo check -p metal2vulkan -p metal2vulkan-air` 깨끗).
- 전체 air 테스트 619개: 617 passed / 1 failed / 1 ignored. 유일한 실패는 `metal2vulkan-validation/fixtures` 누락의 오래된 케이스 `container::tests::committed_air_fixtures_parse_and_link`로 이번 변경과 무관.
- `metal2vulkan`의 `engine_intersector` 세 개는 모두 통과했지만 본机에 profiles가 없어 **명시적으로 skip**하고 근거로 쓰지 않는다.

**"실제로 호출된다"에 무엇이 빠졌나**: 이번에 발행 측과 표 항목 게이트는 통과했다. 실행 시 읽을 어휘가 있으려면 "표에 이 `word`가 실제로 쓰여 있어야" 한다 — 게스트 `MTLIntersectionFunctionTable setFunction:atIndex:`는 가시 표의 `FUNCTION_TABLE_CREATE` + `function_table_set`을 지나고 쓰는 것은 `FunctionHandle`의 어휘다. 호스트 `RtFunctionTable`은 `rt::VisibleFunctionTable`을 감싸고 두 사슬의 어휘 표 입장은 일치한다(`pipeline::table::FunctionHandle`). 다음 단계는 실기 프로브: 게스트에서 `[[intersection(bounding_box)]]`가 붙은 커널을 컴파일하고 `functionHandleWithFunction:`으로 그 교차 함수의 handle을 얻어 `setFunction:atIndex:0`으로 교차 표에 바인딩하고 바운딩 박스만 있는 가속 구조에 `intersect()`를 쏘아 호스트 로그와 읽기 되돌림이 정말로 `OpRayQueryGenerateIntersectionKHR`에 도달하는지 본다. 프로브가 통과할 때까지 이 항목을 "통과했다"고 쓰지 않는다.

### 8.9 첫 항목 마감: 박스 intersector가 진짜 AABB 프리미티브를 지난다(2026-12-13)

이 절은 한 가지다: **사용자 정의 intersector(바운딩 박스)가 AABB 프리미티브 자체를 지나고 양방향 프로브가 근거다. 삼각 껍데기 대용이 아니다.**

**1) 옛 결론 "AABB는 BVH에 넣을 수 없다"를 철회.** 검증 계층(`VK_LAYER_KHRONOS_validation`)을 켜서 진짜 문제를 찾았다: `VK_KHR_acceleration_structure`를 켰으면서 필수인 `VK_KHR_deferred_host_operations`를 켜지 않았다(VUID `01387`). 보태니 AABB 구조가 만들어지고 순회된다. 프로브 `OUT_CANDIDATE_TYPE=1.0`(SPIR-V 후보 열거 AABB=1)은 **박스 후보가 실제로 BVH에 들어가 셰이더에서 보였다**는 뜻이다. 막는 지점은 구축이 아니라 셰이더의 후보 처리였다.

**2) 근본 원인은 두 곳이고 모두 후보 제출 경로.** AABB 후보에 `OpRayQueryConfirmIntersectionKHR`를 호출하고 있었다(이것은 삼각 후보에만 적법하고 AABB 후보는 `OpRayQueryGenerateIntersectionKHR(distance)`가 필수). `traverse()`를 후보 타입으로 분기하도록 바꿨다: 박스→intersector의 `distance`로 생성, 삼각(`REIMS_BOX_AS_HULLS`의 껍데기)→종전대로 confirm. 추가로 기하 슬롯이 `OPAQUE`로 되어 불투명 박스 히트는 순회 스스로 마감해 셰이더에 후보가 닿지 않았다. 기본을 비-불투명으로 하고 박스 히트는 일괄 intersector에 넘긴다. `SkipAABBs`도 "0 고정"에서 `geometry_cull`에 따라 실제로 발행하도록 바꿨다.

**3) 박스와 삼각을 같은 BLAS에 넣을 수 없는 이유.** `VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792`는 하위 각 geometry의 `geometryType` 일치를 요구하고 혼합은 불법이다(해당 라운드의 sizes 조회는 불법 값이라 근거가 못 된다). AABB 노선에서는 박스가 유일한 지오메트리다.

**4) 기본 노선, 양방향 프로브(exe 256,324,608 바이트, 게스트 번들 2,491,488 바이트, `REIMS_AABB_*` 스위치 없음).** 같은 MSL에서 intersector의 `accept` 상수만 `true`/`false`로 바꿔 끼웠다:

- `-DSIDED=1`: `OUT_DISTANCE: 1.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_CANDIDATE_TYPE: 2.0`, `INTERSECTOR_RAN: OK`, `HIT_IS_BOUNDING_BOX: OK`, `RESULT: PASS`.
- `-DSIDED=0`: `OUT_DISTANCE: 0.000000`, `OUT_CANDIDATE_TYPE: 0.0`, `INTERSECTOR_REFUSAL_HONOURED: OK`, `RESULT: PASS`.
- 삼각 회귀(`tri.m`): `D=2.0000 prim=0.0 kind=1.0 geom=0.0`, `TRIANGLE_HIT: OK`.

**5) 왜 이 두 벌이 자기증명이 아니라 근거인가.** 히트 거리 `1.000000`은 intersector 안에 쓴 상수 `distance = 1.0`이고 박스 표면의 기하 거리가 아니다(박스는 z∈[0,1], 광선은 z=-2에서 출발, 표면은 2.0이나 3.0을 보고해야 한다). 거리는 intersector의 반환값에서만 올 수 있고, 후보에서 실제로 호출되어 그 답이 히트로 제출되었음을 뜻한다. `OUT_CANDIDATE_TYPE=2.0`은 Metal의 `intersection_type::bounding_box`, 즉 제출된 교점 타입이 박스이지 삼각이 아니다. 거절 쪽은 같은 트리, 같은 광선, 같은 표에서 상수만 바꿔 끼우면 히트가 0이 된다 — 결과는 intersector의 `accept`가 정한다.

**6) 아직 빠진 것(거짓 통과의 입장 없음).** 삼각/커브 intersector의 서명 모델링(`abi::IntersectionFunction::layout()`은 Triangle/Curve에서 여전히 `None`), 교차 함수 자체의 버퍼 경로(게스트 `setBuffer:offset:atIndex:`는 여전히 로그만), `supportsRaytracingFromRender`는 여전히 `false`, 객체 수준 표 의미 — 네 항목 미완. 껍데기 경로는 명시적 폴백으로 남긴다(`REIMS_BOX_AS_HULLS`). 그 경로에서 `primitive_id`는 "껍데기 삼각 번호 → 박스 번호"의 `/12` 되접기다.

### 8.10 둘째 항목 마감: 교차 함수의 자체 버퍼 경로(2026-12-13)

한 가지다: **게스트 `MTLIntersectionFunctionTable setBuffer:offset:atIndex:`가 표에 바인딩한 버퍼를 intersector의 `[[buffer(0)]]`에서 실제로 읽을 수 있다. 로그만이 아니다.**

**1) 사슬.** 게스트 `RgfxFunctionTable.mm::setBuffer:offset:atIndex:` → 명령 `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER`(578. 원래 번호 772는 kext의 진입 게이트에 거절되어 513..751에 두어야 한다) → kext `rgfxSubmitAdmitted` → 호스트 `decode/function_table.rs::function_table_set_buffer` → 표 객체가 index로 buffer/offset을 기억 → 번역기가 intersector의 자체 버퍼 인자에 합성 슬롯 30을 할당(`INTERSECTOR_ARGUMENT_SLOT_BASE`, 30에서 작은 쪽으로, 반드시 `< BUFFER_SLOTS=31`) → dispatch 시 표의 argument buffer를 슬롯 30에 바인딩 → 셰이더가 `scale[0]`을 읽는다.

**2) 실제로 막은 세 곳.** push 배치의 병합(intersector의 메모리 계획이 `Stage::Intersection`을 지나는데 `push::window`는 이 단계에 `(0,0)`을 돌려주므로 모든 필드가 인자 블록으로 넘쳐 "인자 블록 주소"를 읽는 데 인자 블록 주소를 먼저 읽는 자기참조 재귀. intersector 필드와 kernel 필드를 한 벌의 placement로 병합하고 `ArgumentTableAddress`를 걸러냄). runtime이 `Stage::Intersection`의 placement를 거절(`metal2vulkan-runtime/src/pipeline.rs`의 KernelInput 해석이 kernel만 인식. `Stage::Intersection`의 placement와 `SlotRef{stage:Intersection}`을 받도록 바꾸고 `push_len`/`block_len`은 kernel에서). 표 객체가 argument buffer를 저장하지 않음(`rt_platform/function_table.rs`에 `argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>`와 접근자를 추가, `rt_platform/compute.rs`의 `SetVisibleFunctionTable` / `SetVisibleFunctionTables` 두 arm에서 합성 슬롯 30을 바인딩).

**3) 실기 근거(`boxbuf.m`, exe 257,727,488 바이트).**

```
OUT_DISTANCE: 3.000000      ← intersector가 읽은 distance는 표 바인딩 버퍼의 3.0
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 2.0               ← Metal의 bounding_box
OUT_ENCODER_SCALE: 7.0      ← encoder 자체 user buffer, 슬롯 혼선 없음
INTERSECTOR_BUFFER_READ: OK
RESULT: PASS (0 failures)
```

`OUT_DISTANCE`는 intersector가 표 바인딩 버퍼에서 읽은 상수 3.0(박스 면의 기하 거리는 1.0/2.0)이고, `OUT_ENCODER_SCALE`은 동시에 7.0이라 "표 바인딩 슬롯"과 "encoder 직접 바인딩 슬롯"이 두 개의 독립 경로임을 보인다.

**4) 알려진 경계.** 합성 슬롯은 지금 index 0만(`checked_sub`는 index>0을 건너뛴다), 사용자가 `[[buffer(30)]]`을 쓰면 충돌하고 검출도 없다. 둘 다 여기 적고 없었던 일로 하지 않는다.

### 8.11 셋째 항목 마감: 삼각 intersector의 서명 모델링과 실기 호출(2026-12-13)

한 가지다: **`[[intersection(triangle, triangle_data)]]` 교차 함수가 서명 모델링, 파이프라인 선택, 발행, 각 삼각 후보에서의 진짜 호출까지 전 사슬이 실기에서 통과한다.**

**1) 공식 입장을 먼저 확인(사용자 요구 "먼저 조사한 뒤 쓰라").** 삼각 intersector의 서명은 `bool f(uint primitive_id [[primitive_id]], uint geometry_id [[geometry_id]], float2 barycentric [[barycentric_coord]], device X *bufs [[buffer(0)]])`이고 `bool`(수락/거절)을 돌려주며 **distance 출력이 없다** — 거리는 쿼리 자체가 가진다. 박스만 `BoundingBoxResult { bool accept [[accept_intersection]]; float distance [[distance]] }`다. `[[geometry_id]]`는 생략 가능(실측 AIR 메타데이터는 `params=3, roles=[PrimitiveId, Barycentric]`). 부기: `opaque=YES`인 지오메트리는 Metal이 **교차 함수를 건너뛰고** 직접 히트로 처리한다(`MTLAccelerationStructureGeometryDescriptor.opaque` 공식 문서 원문). 출처: WWDC20 10012, WWDC21 10149, Apple 문서 `opaque`, `MTLAccelerationStructureGeometryDescriptor`.

**2) ABI 모델링(`metal2vulkan-air/src/abi`).** `IntersectionParam`에 `GeometryId`, `Barycentric` 추가; `IntersectionFunction::layout()`은 kind로 분기: BoundingBox는 옛 논리를 유지; Triangle은 **stated roles가 `[PrimitiveId, GeometryId, Barycentric]`의 엄격 증가 부분수열**(`geometry_id` 건너뛰기 허용), `params >= stated.len()`, 결과는 `accept=true && distance=false`를 요구하고 아니면 `None`. `abi/module.rs::intersection_signature`는 `air.geometry_id`, `air.barycentric_coord`도 해석. 도중에 실제 오류를 밟았다: 초판은 "엄격 접두"를 요구해 실기에서 `layout=false`, plan이 intersector를 고르지 않아 삼각 후보는 `table_accepts`로 직접 confirm — 폴백 형태(`INTERSECTOR_RAN: FAIL` / `OUT_ISECT_COUNT: 0`, 단 `TRIANGLE_HIT: OK`). `RT isect plan:` 진단을 더해 실제 roles가 `[PrimitiveId, Barycentric]`임을 알고 부분수열 모델로 바꿔 `layout=true`, `chosen=true`.

**3) 발행과 호출.** `lower/emit.rs::emit_intersection_function`은 "5 인자 + fat pointer 하나" 고정을 그만두고 `i.ep.params`를 순회: `IntersectionArgument`는 역할로 타입을 정하고(Origin/Direction→`vec3<f32>`, Min/MaxDistance→`f32`, PrimitiveId/GeometryId→`u32`, Barycentric→`vec2<f32>`), `IntersectorArgument`는 자체 인자 개수를 세며(각 `vec2<u32>` fat pointer), 반환 타입은 `i.result.distance`로 `{bool,f32}` 또는 `bool`. `lower/raytracing/emit.rs::traverse`는 kind로 분기: 삼각 intersector는 삼각 후보에서만 들어가 `RayQueryGetIntersectionPrimitiveIndexKHR` / `GeometryIndex` / `Barycentrics`(`vec2<f32>`)를 차례로 뽑아 `ids` 순서로 인자를 구성하고 끝에 fat pointer를 붙인 뒤 호출하며, 반환 `bool`로 `confirm`을 정한다. `lower/select.rs`의 `Intersector`는 `kind` / `result`를 가지고 `EmitCx`가 발행 측과 호출 측으로 나른다.

**4) 실기 마지막 두 벽.** `Internal(InternalError { kind: Invariant, detail: "an acceleration structure without its role" })`: `lower/raytracing/mod.rs::select_param`이 `ParamRole::IntersectionArgument`를 처리하지 않았다(박스 프로브에서는 이 인자들이 읽히지 않아 드러나지 않았다). "쿼리 값은 호출 지점에서 넘어오고 계획은 바인딩이 필요 없다"를 더해 컴파일 통과. 컴파일 통과 뒤의 `OUT_ISECT_COUNT: 0.0`: Vulkan 측 삼각 지오메트리가 `OPAQUE` 고정이라 불투명 후보는 순회 스스로 마감해 셰이더에 전달되지 않는다. `rt_platform/acceleration.rs::triangles()`를 비-opaque로(AABB는 이미 이 입장), 프로브도 `opaque = NO`로.

**5) 실기 근거(`triisect.m`, exe 257,674,240 바이트, 게스트 번들 2,491,536 바이트).** 삼각 BLAS 한 프리미티브, `opaque=NO`; intersector 두 인자 `bool tri_isect(uint prim [[primitive_id]], float2 bary [[barycentric_coord]], device float *ctl [[buffer(0)]])`, 본문에서 `ctl[2]++`, `ctl[1]=prim`, `return bary.x >= ctl[0];`; 커널은 `ctl[0]=2.0`으로 두고 trace 한 번, 한 번 더.

```
OUT_DISTANCE: 2.000000
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 1.0               ← Metal의 triangle
OUT_BARY_X: 0.250000 BARY_Y: 0.250000
OUT_ISECT_PRIM: 0.0
OUT_ISECT_COUNT: 2.0        ← intersector가 실제로 두 번 호출됨(두 번의 trace)
OUT_REJECT_DISTANCE: 0.000000 REJECT_TYPE: 0.0   ← bary.x >= 2.0이 거짓, 거절이 유효
TRIANGLE_HIT / TRIANGLE_DISTANCE / TRIANGLE_PRIMITIVE_ID / BARYCENTRICS_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_PRIMITIVE / INTERSECTOR_REFUSAL_HONOURED 모두 OK
RESULT: PASS (0 failures)
```

호스트 로그가 전 사슬에 대응한다: `RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `RT plan … chosen=true` → `RT isect: merged=Some(f4)` → `RT isect: emitted` → `RT traverse: call=true table=true`. 계수 2/거절 0은 intersector 자체 실행에서만 올 수 있다.

**6) 아직 빠진 것.** `IntersectionKind::Curve`는 아직 모델링되지 않았고(`layout()`은 `None`, 커브 지오메트리와 `geometry_type`이 필요하며 게스트 측에는 커브 지오메트리 descriptor조차 없다); `supportsRaytracingFromRender`는 여전히 `false`; 객체 수준 표 의미는 미완. 세 항목 모두 아래 목록에 남는다.

### 8.12 넷째 항목 마감: 렌더 파이프라인 안의 광선(`supportsRaytracingFromRender`가 진짜 true)(2026-12-13)

이 항목은: **프래그먼트 셰이더가 render pass 안에서 스스로 광선을 쏘고 히트를 읽는 것**, 그리고 `supportsRaytracingFromRender`가 0에서 1이 되는 것 — "플래그를 열어 위장"이 아니라 먼저 프로브 근거가 있고 나서 답을 바꾼 것이다.

**1) 능력을 먼저 증명하고 나중에 플래그를 바꾼다.** 프래그먼트 프로브 `fragrt.m`: 전체 화면 삼각으로 1×1 픽셀을 그리고, 프래그먼트 함수 `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])`가 `intersector<triangle_data>`로 삼각 BLAS에 `(0.25,0.25,-2)`에서 `+z` 방향 광선을 쏘고 히트 거리를 컬러 어태치먼트에 쓰며 blit로 읽어 돌린다. **플래그가 아직 0이던 옛 exe**에서도 이미 통과했다:

```
PIXEL: R=1 G=255 B=0 A=255      ← G=255는 삼각 히트, R=1은 거리 2/400의 8비트 반올림
FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED 모두 OK
RESULT: PASS (0 failures)
```

즉 프래그먼트 측 `setFragmentAccelerationStructure:atBufferIndex:`(게스트 `RgfxCommandObjects.mm:5796`) → 프래그먼트 셰이더의 `[[buffer(0)]]` 구조 → 질의 → 히트 읽기 되돌림 사슬은 원래부터 통과했고, 막힌 것은 답뿐이었다.

**2) 답을 바꾼 것은 두 곳이고 모두 "플랫폼이 답하는 대로 답한다".** `crates/reims-vgpu-vulkan/src/rt_platform/answers.rs`: `supports_raytracing_from_render`를 `Some(false)`에서 `Some(facts.raytracing)`으로, `supports_raytracing`과 같은 값임을 단위 테스트로 단언. `crates/reims-vgpu/src/graphics/device_info.rs::lane()`: `supports_raytracing_from_render`를 강제 off 목록에서 뺀다(원래 주석에 "프래그먼트 광선이 탐지되면 열 수 있다"고 적혀 있고 지금 그것이 끝났다). 나머지 네 항목(`primitive_motion_blur`, `function_pointers_from_render`, `render_dynamic_libraries`, `placement_sparse`)은 `false` 강제 그대로, 손대지 않았다.

**3) 실기 근거(`fragrt.m`, exe 257,691,648 바이트, 게스트 번들 2,491,536 바이트).**

```
SUPPORTS_RAYTRACING: 1
SUPPORTS_RAYTRACING_FROM_RENDER: 1     ← 0에서 1
RENDER_PIPELINE: OK / RENDER_TEXTURE: OK / RENDER_TRACE: COMPLETED
PIXEL: R=1 G=255 B=0 A=255
FRAG_RAY_HIT: OK / FRAG_RAY_DISTANCE: OK / RENDER_PASS_COMPLETED: OK
RESULT: PASS (0 failures)
```

**4) 덤으로 진짜 회귀를 고쳤다.** 플래그 변경 뒤 회귀 첫 항목에서 다섯 인자 박스 intersector(`[[intersection(bounding_box)]]`는 origin/direction/min/max/primitive_id만 받고 **자체 버퍼를 선언하지 않는다**)가 셋째 항목 이후 컴파일되지 못해 `newComputePipelineState…`가 `Internal(Build)`. 원인은 `lower/raytracing/emit.rs::traverse`의 호출 지점이 **무조건** 표의 argument-slot fat pointer를 여섯 번째 인자로 넣은 것(해당 서명은 다섯 인자). 수정은 `CandidateCall` / `EmitCx`에 `intersector_own`(계획 안 `ParamRole::IntersectorArgument` 개수)을 두고 호출 지점이 그 수만큼 fat pointer를 보태며 0이면 하나도 보태지 않게. 삼각 분기도 개수로 보태도록 바꿨다.

수정 후 네 프로브 전체 회귀(같은 exe):

```
boxone  -DSIDED=1  OUT_DISTANCE 1.000000 OUT_CANDIDATE_TYPE 2.0 INTERSECTOR_RAN OK   RESULT PASS
boxone  -DSIDED=0  OUT_DISTANCE 0.000000 OUT_CANDIDATE_TYPE 0.0                      RESULT PASS
boxbuf             OUT_DISTANCE 3.000000 OUT_ENCODER_SCALE 7.0 INTERSECTOR_BUFFER_READ OK  RESULT PASS
triisect           OUT_ISECT_COUNT 2.0 OUT_BARY 0.25/0.25 일곱 단언 모두 OK           RESULT PASS
fragrt             SUPPORTS_RAYTRACING_FROM_RENDER 1  PIXEL R=1 G=255                 RESULT PASS
```

**5) 아직 빠진 것.** 객체 수준 표 의미, `function_pointers_from_render` 등 네 항목은 닫힌 채; 렌더 측은 "프래그먼트 발광선 + 삼각 구조"만 탐지했고 프래그먼트 측 교차 함수 표(게스트 인터페이스는 있으나 미실행)는 미탐지. `IntersectionKind::Curve`는 8.13에서 보충했다.

### 8.13 다섯째 항목 마감: 커브 프리미티브 + 커브 intersector(2026-12-13)

Metal 3.1의 커브에는 두 개의 독립된 구멍이 있다: **지오메트리**(`MTLAccelerationStructureCurveGeometryDescriptor`를 BLAS로)와 **intersector**(`[[intersection(curve, curve_data)]]`). 둘 다 끝나야 진짜로 통과한다. 지오메트리만으로는 커브를 기본 삼각 intersector로밖에 쏠 수 없다.

**1) 공식 입장을 정확히 읽는다.** descriptor 필드는 `controlPointBuffer(+Offset)`, `controlPointCount`, `controlPointFormat`(Float3=30, Float=28, Float4=31), `controlPointStride`(0은 컴팩트), `radiusBuffer(+Offset)`, `radiusFormat`, `radiusStride`(0은 4), `indexBuffer(+Offset)`, `indexType`, `segmentCount`, `segmentControlPointCount`(2/3/4), `curveType`(Round=0/Flat=1), `curveBasis`(BSpline=0/CatmullRom=1/Linear=2/Bezier=3), `curveEndCaps`(None=0/Disk=1/Sphere=2). 커브 intersector의 서명은 `accept_intersection`만(**distance 없음**), 입력에 `curve_parameter`(float, Metal이 계산해 넘긴다)가 늘고, `intersection_type::curve`의 값은 **3**(none 0 / triangle 1 / box 2).

**2) 게스트 측: SDK가 오래되어 이름으로 클래스를 얻는다.** 게스트 헤더에 `MTLCurveBasis`, `MTLCurveGeometryDescriptor`는 0 히트. 그래서 descriptor는 `NSClassFromString(@"MTLAccelerationStructureCurveGeometryDescriptor")` + KVC로 필드를 채운다. 인코더는 `respondsToSelector:@selector(controlPointBuffer)`로 커브 지오메트리를 인식. `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` 추가(7개 u64 + 11개 u32 + 명시 `reserved`, 총 112 바이트. 아니면 끝 44 바이트의 8바이트 정렬 패딩으로 `IntoBytes`가 E0277). `RgfxMetalDevice+Queries.mm::rgfxASTriangles`에 `segmentCount * 256` 계상을 더했다 — 더하지 않으면 커브 descriptor가 0 삼각으로 1 페이지 4096 바이트만 받아 호스트의 세분화가 들어가지 못한다(`CURVE sizes=4198400`의 폴백 값으로 나타난다).

**3) 호스트 측: 커브를 관형 삼각 메시로 테셀레이션.** `rt_platform/curve.rs` 신설: `SAMPLES=9`, `SIDES=6`, 세그먼트마다 96 삼각, Linear/Bezier(3,4)/CatmullRom(4)/uniform BSpline(3,4) 가중치, 반지름은 같은 기저 함수로 보간, 수치 미분으로 접선을 얻어 직교 프레임, 출력은 **삼각 정점 전개**(triangle soup, 정점 수 = 3×삼각 수). 여기서 실제 버그를 밟았다: 초판은 링마다 54 정점만 내고 96×3=288 정점을 선언했으며, 인덱스 없는 Vulkan 삼각 지오메트리는 앞 54만 덮고 나머지는 0이라 광선이 헛돌았다(`OUT_HIT=0`). triangle soup으로 바꿔 `OUT_DIST=1.7500`.

**4) 커브 intersector: ABI 모델링 + 후보에서의 호출 + 업스트림 세 곳의 거절 개방.** `abi/mod.rs`: `IntersectionParam::CurveParameter`; `layout()`에 `CURVE = [PrimitiveId, GeometryId, CurveParameter]`, 규칙은 삼각과 같다(엄격 증가 부분수열, 결과 `accept && !distance`); `abi/module.rs::intersection_signature`가 `air.curve_parameter`를 인식. `lower/emit.rs::emit_intersection_function`: `CurveParameter => f32t`. `lower/raytracing/emit.rs`: `curve_candidate()`가 후보 삼각을 `(segment, t)`로 변환 — `seg = prim/96`, `rem = prim%96`, `quad = rem>>1`, `ring = quad/6`, `half = rem&1`, `f = half==0 ? bary.y : bary.x+bary.y`, `t = (ring+f)/8`; `traverse`에 curve 분기(삼각 후보에서만 호출, 서명 순서로 seg/geom/t를 넘기고 `intersector_own`으로 fat pointer를 보태며 `bool` 수락이면 `ray_query_confirm`). 업스트림에 **명시적으로 "커브 미지원"이라 적힌 두 곳**이 있고 둘 다 대응으로 바꾸지 않으면 컴파일되지 않는다: `lower/raytracing/mod.rs`의 `if t.curve_data { return Err(...) }` 일괄 거절, `canon/intersector.rs::plan`의 `matches!(kind, BoundingBox | Triangle)` 필터(그래서 커브 intersector가 선택되지 않고 `chosen=false`). 안 바꾸면 오류는 각각 `curve tags refused`와 `Internal(Invariant)`.

**5) 실제 두 버그(모두 프로브로만 잡혔다).** `committed()`의 Type이 curve에서 무조건 상수 3을 써서 **미히트**여도 `type=3`을 보고해 거절 경로가 안 먹는 것처럼 보였다 — "쿼리가 진짜 committed(비 0)일 때만 3, 아니면 0"으로 변경. `committed()`의 PrimitiveId가 Vulkan의 삼각 번호(47)를 그대로 돌려줬는데 Metal의 커브 히트가 요구하는 것은 **세그먼트 번호**(0) — curve에서는 96으로 나누도록 변경. 더 숨은 것: 호출 지점이 후보를 `ray_query_get(..., true)`(committed 의미)로 읽어 후보 단계에서는 0이라 intersector의 `curve_parameter`가 항상 0. 삼각 분기가 `false`를 쓰고 있었으므로 그대로 베끼면 고쳐진다. 수정 후 intersector가 받는 세그먼트 인자는 0.5.

**6) 실기 근거(exe 257,728,512 바이트, 게스트 번들 2,495,872 바이트).** `curvebuild.m`(지오메트리): `CURVE sizes=20480`, `RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`, `OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`, `CURVE_BUILD PASS`. 호스트 로그 `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`. `curveisect.m`(intersector): Linear 커브 하나(제어점 `(0,0,0)-(1,0,0)`, 반지름 0.25, uint16 인덱스), `intersector<curve_data>`가 `(0.5,-2,0)`에서 `+y`로; intersector 자체 `[[intersection(curve, curve_data)]]`가 `primitive_id`/`curve_parameter` + 자체 `[[buffer(0)]]`를 받고 `tparam >= ctl[0]`으로 받아들인다:

```
OUT_DISTANCE 1.750000   OUT_PRIMITIVE_ID 0.0   OUT_TYPE 3.0   OUT_CURVE_PARAM 0.500000
OUT_REJECT_DISTANCE 0.0 OUT_REJECT_TYPE 0.0   (두 번째에 임계값을 2.0으로 올려 올바르게 거절)
OUT_ISECT_SEGMENT 0.0   OUT_ISECT_COUNT 3.0   OUT_ISECT_PARAM 0.500000
CURVE_HIT / CURVE_DISTANCE / CURVE_SEGMENT_ID / CURVE_PARAMETER_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_SEGMENT / INTERSECTOR_SAW_PARAMETER /
INTERSECTOR_REFUSAL_HONOURED 모두 OK        RESULT: PASS (0 failures)
```

같은 exe 전체 회귀: `boxone -DSIDED=1`(1.0/2.0), `boxone -DSIDED=0`(0.0/0.0), `boxbuf`(3.0/7.0), `triisect`(D=2.0, prim=0, type=1, bary 0.25/0.25, count 2.0), `fragrt`(`FROM_RENDER 1`, PIXEL R=1 G=255), `curvebuild`(1.75/47) 모두 `RESULT: PASS`.

**7) 입장을 분명히, 해석해로 취급하지 않는다.** 거리와 세그먼트 인자는 **테셀레이션 정밀도**(9 샘플 × 6 변, 선형 관면)이고 커브의 해석적 엄밀값이 아니다. 오차를 줄이려면 샘플을 늘리되 삼각 수가 는다. `type`이 항상 3이라는 전제는 "지금 게스트는 한 번에 하나의 커브 지오메트리를 세운다"에 근거한다; 삼각 + 커브를 같은 BLAS에 혼합하는 것은 미지원. 미구현: `curveType=Flat`(일괄 원관), `curveEndCaps != None`, 커브 프리미티브의 `[[primitive_id]]` 이외 지오메트리 수준 의미(복수 지오메트리일 때 Type/세그먼트 번호 매핑은 geometry_id로 분기해야 한다).

### 8.14 여섯째 항목 마감: 객체 수준 표 의미(표 색인의 두 절반, 빈 항목은 호출하지 않음)(2026-12-13)

여섯째 항목의 구멍은 "intersector를 호출할 수 있느냐"가 아니라 **어느 항목으로 호출하느냐**다. 양쪽의 공식 입장을 함께 읽어야 한다: **Metal**(Apple 문서 `intersectionFunctionTableOffset`)은 표 색인 = 인스턴스의 offset + 지오메트리의 offset, 원문 "Metal adds this offset to the instance offset … The sum of these offsets provides an index"; **Vulkan**(GLSL `gl_RayQueryCandidateIntersection` / SPIR-V ray query의 `InstanceShaderBindingTableRecordOffset`)은 ray query가 인스턴스의 절반만 돌려주고 원문 "for ray queries this member has no functional effect, but is provided for completeness". 지오메트리의 절반은 **번역 계층이 스스로 더해야 한다**.

**1) 호스트 측: 두 절반을 더해 인스턴스 레코드 오프셋에 쓴다.** `rt_platform/acceleration.rs`: `AccelerationStructure`에 `table_offset: AtomicU32`와 `table_offset()` / `set_table_offset()`; `build_triangles` / `build_aabbs`의 끝 인자로 지오메트리 offset을 받아 기록; `build_instances`에 `tables: &[u32]`, 인스턴스마다 `table = instance_offset + geometry_table`, `0x00ff_ffff` 초과는 거절(24비트에 안 들어감), `instance_shader_binding_table_record_offset_and_flags = Packed24_8::new(table, flags)`. `rt_platform/device.rs` 세 층 투과(`CurveBuild`에 `table_offset`, 세 build trait 메서드에 `_table_offset`, instances에 `_tables`). wire: 삼각 레코드의 `_pad`를 `intersection_table_offset`으로 개칭(여전히 80 바이트), 박스 레코드 40→48 바이트, 커브 레코드 13→14 u32; `decode/mod.rs` 세 곳 투과 + `PendingBuild.table_offset` + 공유 `geometry_tables: Mutex<HashMap<u64,u32>>`(게스트 AS 객체 id로 지오메트리 offset을 기록하고 인스턴스 구축 시 꺼낸다. "지연 구축이 아직 끝나지 않아 0을 읽는" 것을 피함). 게스트: `RgfxSerializer.cpp/.hpp`의 세 인코딩 함수가 인자를 받아 쓰고, `RgfxAccelerationStructureEncoder.mm` 세 곳이 `intersectionFunctionTableOffset`을 넘기며(커브는 `respondsToSelector` 보호, 옛 SDK에 속성이 없다), `RgfxCurveGeometryDescriptor` 프로토콜에 속성 소유자를 보탠다(안 보태면 `-Werror`가 통과하지 않는다).

**2) 객체 수준 의미: 표 항목이 호출 여부를 정한다.** 구멍: `lower/raytracing/emit.rs::traverse()`의 삼각 intersector 분기(`else` 분기)는 후보가 삼각이면 **무조건** `fb.call`. `intersector_bound()`(476–505행)라는 "이 entry가 정말 본 intersector를 갖는지" 판정 함수는 **작성되어 있고 전체 파일에서 호출 지점이 0**. 결과, 표의 entry 0에 아무것도 설정하지 않아도 호출된다 — Metal에서는 일어나면 안 되는 일이다(미설정 entry는 이 교차를 무시하고 후보를 제출하지 않는다). 수정: `reached = triangle && intersector_bound(fb, query, table, c.word)`; 표가 없을 때(`table.is_none()`)는 "각 삼각 후보가 intersector에 도달하는" 옛 동작을 유지(표가 없으면 판정할 "항목"이 없다). `intersector_bound`는 `InstanceShaderBindingTableRecordOffset`을 index로 읽고 `SIZE_WORD`/`FIRST_ENTRY_WORD`로 범위 안 entry를 얻으며, 범위 밖은 0, 마지막에 intersector 자체의 `FunctionHandle` 어휘와 비교(`NULL_WORD`/`RESERVED_WORD`는 자명하게 불일치).

**3) 실기 근거.** 프로브 `insttable.m`을 **구조마다 한 번의 단일 사이트 dispatch**로 재구성(`k_b` 세 연발, A/B/C 각 한 예), 각 trace를 단독 dispatch해 다중 사이트 간섭을 피함:

```
RT inst record: instance=1 geometry=0 entry=1
RT inst record: instance=0 geometry=1 entry=1
RT inst record: instance=0 geometry=0 entry=0
A_INSTANCE_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      A_INSTANCE_OFFSET: OK
B_GEOMETRY_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      B_GEOMETRY_OFFSET: OK
C_NO_OFFSET:       distance -1.000000 calls 0.0 (COMPLETED)     C_NO_OFFSET: OK
RESULT: PASS (0 failures)
```

A는 인스턴스의 절반이 유효(entry=1이 호출), B는 지오메트리의 절반이 호스트 보완 뒤 역시 유효(entry=1이 호출), C는 빈 항목(entry=0, `setFunction` 미실행)이 **더 이상 intersector를 호출하지 않고** 후보도 제출하지 않음(distance -1, calls 0)을 보인다. 이것은 `intersector_bound` 배선 전에 `distance 2.0 / calls 1.0`을 실측했던 같은 예이고 변경 뒤 대조가 있다.

같은 exe 전체 회귀(퇴행 없음): `boxone -DSIDED=1`(`INTERSECTOR_RAN`+`HIT_IS_BOUNDING_BOX`), `-DSIDED=0`(`INTERSECTOR_REFUSAL_HONOURED`), `boxbuf`(3.0/7.0+`INTERSECTOR_BUFFER_READ`), `triisect`(prim/bary/refusal 다섯), `fragrt`(`PIXEL R=1 G=255`), `curveisect`(인자/세그먼트/refusal 다섯), `curvebuild`(`OUT_HIT=1.0 OUT_DIST=1.7500`) 모두 `RESULT: PASS`.

**4) 같은 라운드에 찾은 다른 제약(이전의 오판을 바로잡아 그대로 기록, 폴백 없음).** 앞서 "같은 invocation 안에서 첫 intersect 사이트만 실제로 intersector를 호출한다"고 기록했는데 **이것은 오판이고 철회**."각 사이트가 각자의 표, 각자의 카운터" 프로브(`insttable.m`의 `k_two` / `k_miss_hit`)로 다시 측정: 각 사이트 앞에 확실히 8 인자 `OpRayQueryInitializeKHR`가 있다(SPIR-V의 세 `OpFunctionCall`이 모두 intersector를 가리킨다). 실기 데이터:

```
MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0     (먼저 miss, 뒤에 hit: 후속 사이트도 호출)
TWO_SITES_SAME_TABLE: after_first 0.0 after_second 2.0   (같은 표를 두 슬롯에 바인딩: 총 2회 호출)
TWO_SITES: first 2.00/0.0 second 2.00/2.0        (두 표: 두 번의 호출이 두 번째 표의 카운터에 기록)
TWO_SITES_SWAPPED: 계수가 바인딩 순서를 따르며 새 끝 표로
```

결론: **후속 사이트는 억제되지 않는다**, 다중 사이트 호출은 일어난다. 진짜 문제는 argument buffer 슬롯 — 한 dispatch에 합성 intersector argument slot은 하나(`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`, 그리고 `< BUFFER_SLOTS = 31`)뿐이고, 여러 교차 함수 표를 동시에 바인딩하면 나중 것이 앞을 덮어 intersector는 끝 표의 `[[buffer(n)]]`을 받는다. 이것은 **단일 합성 슬롯의 설계 제약**이지 "호출되지 않음"이 아니다. 한 dispatch에서 여러 표가 각자 인자를 가지려면 합성 슬롯을 "단일 30"에서 "30 + k"로 늘려 표 id로 분기하고, `BUFFER_SLOTS`를 올리고, 게스트 `setBuffer:offset:atIndex:`에 표 id를 실어야 한다 — wire와 슬롯 예산에 닿는 독립 항목이라 이번 라운드에 함부로 바꾸지 않았다.

### 8.15 둘째 항목 마감: 렌더 단계에서 가시 함수 표 읽기(2026-12-13)

8.3의 둘째 "렌더 셰이더가 가시 표 슬롯을 읽는다"는 고쳤다. 원인은 런타임이 렌더 입력을 세울 때 슬롯을 세 류로 나누고 일반 버퍼만 받아들이던 것:

```rust
(SlotClass::Buffer, SlotInterface::Buffer(buffer))
    if buffer.kind == BufferKind::Buffer =>
```

가시 함수 표와 교차 함수 표는 `pipeline::table`에서 똑같이 "u32 어휘의 나열"인 읽기 전용 버퍼이고, 이 조건이 둘 다를 밀어내 렌더 파이프라인 전체가 `DrawInput { cause: Slot }`로 거절되었다. 수정은 이 `if`를 떼고 세 가지 `BufferKind`를 모두 읽기 전용 버퍼로 descriptor에 넣는 것(`metal2vulkan-runtime/src/render.rs`, 한 곳의 조건).

실기 프로브 `fragtable`(프래그먼트에서 `visible_function_table<int(int)> ft [[buffer(0)]]`를 선언하고 `is_null_visible_function_table(ft)`로 읽으며, 8 항목 빈 표를 바인딩하고 전체 화면 삼각을 4×4 RGBA8에 그림):

```
RENDER_PIPELINE: OK
TABLE: OK
COMMIT: COMPLETED
PIXEL R=255 G=0 B=0 A=255
TABLE_READ: OK
```

요점: `is_null_visible_function_table`은 실표가 바인딩되어 있으면 false를 돌려주고 프래그먼트는 "비어 있지 않음" 분기로 빨강을 출력 — 이것이 "표를 읽었다"는 뜻이다. 변경 전에는 같은 프로브가 `RENDER_PIPELINE`에서 거절되었다.

같은 기동 안에서 이어서 `insttable`을 돌려 여섯 항목 회귀에 영향이 없음을 확인: `A_INSTANCE_OFFSET` 2.0/1 OK, `B_GEOMETRY_OFFSET` 2.0/1 OK, `C_NO_OFFSET` -1/0 OK. 남은 것은 두 표 인자 두 항목(여덟째 항목, 별도).

여전히 빠진 한 항목: 한 dispatch에서 여러 표가 각 한 벌의 intersector 인자를 갖는 것(8.14 말미). 이것은 아키텍처 경계이고 8.16 참조.

### 8.16 여덟째 항목: 한 dispatch에서 여러 표가 각 한 벌의 intersector 인자(아키텍처 경계, 2026-12-13)

Metal의 의미는 "인자가 교차 함수 표의 객체에 바인딩된다"이다: 각 `MTLIntersectionFunctionTable`이 각자 `setBuffer:offset:atIndex:`를 호출하고, 호출의 순간 "어느 표가 기동했는지"가 어느 데이터를 읽을지를 정한다(`setIntersectionFunctionTables(_:bufferRange:)`와 WWDC22의 `get_buffer` 참조). 이 계층은 그 절반을 하지 못한다. 다섯 번의 시도 근거 사슬을 적는다.

**시도 1｜양쪽에서 표 슬롯을 당기기**（`emit`과 호스트가 함께 `30 - table_slot`）: 컴파일 통과; 실기 A/B/C는 `calls 0`(거리는 여전히 2.0), `COMPLETED`로 죽지 않음.

**시도 2｜호스트만 29로 바인딩**: 실기 `ERROR_DEVICE_LOST at vkQueueSubmit2`, `BLAS_BUILD_* FAILED … victim of GPU error/recovery`.

**시도 3｜계측**: 호스트가 `RT isectroot: table_slot=Some(3) slot=27`을 찍지만 `RT table bind`는 한 번도 찍히지 않음 — "슬롯 번호는 레이아웃/계획에 실제로 존재해야 한다"를 증명.

**시도 4｜오프셋 판별**: 호출 지점의 포인터 오프셋을 0에서 16 바이트로 바꾸면 A/B의 `calls`가 1→0, C는 원래 0 — intersector는 호출 지점이 넘긴 base+offset을 쓴다(오프셋이 허용된다)는 것이지 고정 루트 번호가 아님을 증명.

**시도 5｜패킹 버퍼**: 루트 번호는 30 그대로, `표 슬롯 × 4096` 오프셋, 호스트가 각 표의 인자를 한 덩어리 호스트 측 scratch 버퍼에 복사해 30에 일괄 바인딩. 컴파일 통과, 실기 A/B/C 모두 `calls 0`. 원인은 인자 버퍼가 게스트 메모리인데 intersector가 호스트 측 패킹 버퍼에 쓰고 게스트 자신의 `ctl`이 되쓰기를 보지 못함 — 방향의 오류.

**시도 6｜합성 인자 슬롯 8개**: ABI에 intersector용 `ParamBinding` 7개 추가(가짜 AIR 인자 번호), 호출 지점의 루트는 `slot_root(slot_root(30 - table_slot))`, 호스트는 `30 - (s+index)`로 바인딩. 파이프라인은 서지만(`COMPUTE_PIPELINE: OK`, `FUNCTION_HANDLE: OK`, `INTERSECTION_TABLE: OK`) `BLAS_BUILD_0/1` 모두 `FAILED`, 호스트 `device … was lost at vkWaitSemaphores`. 원인: `memory/plan.rs`는 "실제로 참조되는" 인자에만 슬롯을 세운다(`if !u.referenced { continue; }`). 가짜 인자 번호는 참조되지 않고 함수 서명과도 맞지 않아 슬롯이 존재하지 않는다.

**시도 7｜그 인자를 8요소 표로 모델링**(`provenance::BufferTable`에 `selectable`, 전 범위 읽기, 계획 계층이 표 머리로 슬롯을 세우고, 호출 지점이 표 슬롯으로 요소를 취하며, 호스트가 표 슬롯으로 바인딩): 컴파일 통과, 렌더/계산 파이프라인이 직접 거절, 호스트 로그가 정확한 위치를 가리킨다:

```
cause: ArgumentTable
location: Function { func: "tri_isect", block: 0, inst: 0 }
```

즉 교차 함수의 첫 명령. 원인은 같은 두 절반의 모순: 계획 계층은 "인자 = 8개 요소 루트"를 요구하고, 하강 계층(`lower/access/buffer_table.rs::table_operand`)은 "표 요소 접근은 반드시 요소 색인을 동반한다"만 허용하며, 교차 함수는 보통 포인터 참조 해석이라 색인이 없다.

**결론**: 이 번역 계층의 `[[buffer(n)]]` 모델링은 "한 인자 ↔ 한 슬롯, 참조 인자에만 슬롯"이고 `count != 1`은 `AccessCause::BufferArray`로 직접 거절. 진짜로 통과시키려면 "한 인자가 여러 descriptor를 사상하고 실행 시 번호로 고르는" 새 포인터 표현이 필요하고 계획 계층과 하강 계층을 모두 바꿔야 한다 — 새 기능이지 수리가 아니다. 문서에 적어 두고 앞으로 위 일곱 번을 반복하지 않는다. 알려진 두 개의 올바른 장기 방향: ① `VK_KHR_buffer_device_address`(`PhysicalStorageBuffer` 직접 참조 해석, 다만 모든 디바이스 포인터 표현을 "슬롯+오프셋"에서 "호스트 64비트 주소"로 바꿔야 하고 방문/원자/복사/ICB 재생과 통과한 여섯 항목에 파급); ② 호스트 측 병합 구역 + copy-in/copy-out 동기(게스트 가시 병합 버퍼와 인자 읽기·쓰기 집합의 식별이 새로 필요).

## 九、2026-12-15 문서 대 소스 대조: 고친 오류

| 이전 문서 | 소스 실상 | 재확인 방법 |
| --- | --- | --- |
| "진짜 구현된 여섯 클래스" | 고전 여섯 + 12-14에 추가된 컴파일러 둘. 실기 패키지 8개, 12-08 overlay는 여전히 6개 | `grep -c '@implementation RgfxMTL4' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` |
| "네 개 회선 명령 0x21f-0x222" | **여섯 개**, `_BUILD_BOXES`=0x223, `_BUILD_CURVES`=0x224 추가 | `grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs`(1687-1707행) |
| "네 개 분기 5445/5462/5521/5539" | **여섯 개** 5494 / 5513 / 5635 / 5653 / 5725 / 5787 | `grep -n 'RGFX_CMD_ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu/src/graphics/decode/mod.rs` |
| `acceleration.rs` "67,447 바이트 / 1,342행" | overlay에서 **105,071 바이트 / 2,041행**(작업 트리는 105,710 / 2,054) | `wc -c overlay/crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` |
| "남은 구멍은 교차 함수 표 하나" | 표는 파이프라인 상태에서 통과. 열려 있는 것은 8.16과 device급 생성 nil 두 가지 | `grep -n 'newIntersectionFunctionTableWithDescriptor' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`(314행) |
| 8절 도입부 "아직 둘: box/curve intersector와 렌더 가시 표 슬롯" | 둘 다 8.9 / 8.13 / 8.15에서 마감하고 실기 프로브 완료. 도입부 폐기 | 8.9, 8.13, 8.15의 프로브 출력 |
| 6절 grep이 `overlay/.../RgfxHeap.mm` 대상 | overlay는 18개 파일이고 `RgfxHeap.mm`이 **없다**, 그 줄은 헛방 | `ls overlay/guest/bundle/src | wc -l`(18), `ls ~/r/guest/bundle/src | wc -l`(221) |
