Languages: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · **한국어** · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu: Windows에서 Metal을 돌리기, 그리고 우리가 바꾼 파일들

[reims-vgpu](https://github.com/steelbrain/reims-vgpu)는 가상 GPU다. 호스트 GPU의 Vulkan 드라이버와 자체 macOS 드라이버를 이용해, QEMU 안의 x86-64 macOS에 하드웨어 가속 그래픽을 제공한다.

이 저장소는 **업스트림 프로젝트의 전체 소스를 담고 있지 않다**. 여기 있는 것은 다섯 종류의 물건이고, 어느 것이든 직접 확인할 수 있다: 우리가 **바꾼 파일**, 그 변경이 Windows 호스트 한 대에서 낸 **실측 점수**, 이 가상 머신을 조작하던 **호스트 측 스크립트**(당시 SSH가 없었고 이것이 유일한 수단이었다), 소스에서 빌드한 **산출물**(Release로 배포하며 git에는 넣지 않는다. 아래 "빌드 산출물" 참조), 그리고 **레이트레이싱의 완성된 증거**(Blender Cycles가 그린 2K 한 장을 명령·터미널 출력·화면 실사·해시와 함께 제공. → [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)).

**모든 문서는 일곱 언어로 같은 내용을 갖추고 있다**(중/영/일/한/독/서/불). 아래 어느 행에서든 들어갈 수 있다:

| 문서 | 일곱 언어 |
| --- | --- |
| 빌드와 배포(설치, 컴파일) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| 설치, 기동, 테스트(벤치마크 돌리는 법) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| 벤치마크 상세 | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| 이 장치의 Metal 4 | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| 컴파일 캐시 | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Metal 4 미구현 목록 | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| 레이트레이싱 증거(Blender 출력) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| 문제가 생겼을 때 묻는 법(로그 잡는 세 단계) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

읽기 전에 이 세 가지를 정해 두자. 뒤의 본문에서 다시 설명하지 않고, 나중에 되물을 여지도 남기지 않는다:

1. **여기 있는 모든 숫자는 같은 기계에서 실제로 돌려 나온 것**이며, 추정도 아니고 남의 결과를 인용한 것도 아니다. 숫자가 나오는 자리에는 늘 얻는 방법(명령 원문 / 프로브 소스 / 로그)을 함께 놓고, 해시나 로그도 붙여 항목별로 검산할 수 있게 했다.
2. **안 되는 것은 안 된다고 쓴다.** 어떤 `MTL4` 클래스가 빈 구현인지, 어떤 진입점이 그대로 거부하는지, 어느 것이 프로토콜의 어느 층에서 막히는지를 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)에 하나하나 적었다. 돌지 않는 장면(예를 들어 561 MB의 `loft.blend`는 8.8 GB VRAM이 필요한데 이 기계는 7.7 GB뿐이라 VRAM 부족으로 멈춘다 — 그래픽카드 용량 문제이지 레이트레이싱을 못 한 것이 아니다)도 문서에 쓴다. 숨기지 않는다.
3. **모든 결론은 이 한 조합에서만 성립한다**: QEMU + reims-vgpu의 x86-64 macOS 게스트(macOS 26.7.3 / 25G342), 가상 GPU는 `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4, 6 vCPU, 8 GB 메모리, 호스트는 Windows 11 + WHPX. 하드웨어·드라이버 판·장면을 바꾸면 전혀 보장하지 않는다. 재현 전에 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)를 따라 환경을 같은 상태로 맞추라(설치, 기동, 파일 꺼내기가 모두 그 문서에 있다).

**이 프로젝트는 업스트림 [reims-vgpu](https://github.com/steelbrain/reims-vgpu) 위에 얹은 변경이다**: 업스트림은 steelbrain이 유지하며, 먼저 업스트림 저자에게 감사를 표한다 — 가상 GPU를 쓸 만한 오픈소스 프로젝트로 만들어 공개해 주었기에 아래의 변경과 실측과 완성된 증거가 존재한다. 우리의 일은 그 토대에서 더 나아가는 것이다: Metal 4를 통과시키고, 레이트레이싱 경로를 출력까지 끌어올리고, 모든 변경과 모든 실측값을 이 저장소에 남기는 것. 업스트림 프로젝트 자체의 설치와 사용법은 업스트림 문서를 따른다.

## 설치와 사용법(이 순서대로)

이 절은 가장 짧은 길을 준다: **그냥 돌려 보고 싶은 사람은 빌드할 필요가 없다**, 소스에서 재현하려는 사람은 세 단계로 빌드한다. 세부는 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)(설치와 실행)와 [docs/build.md](docs/build.md)(빌드와 배포)에 있다.

**먼저 갖춰야 할 것**: WHPX를 켠 Windows 11 호스트 한 대; macOS를 띄울 수 있는 QEMU 게스트(OVMF + OpenCore + qcow2 디스크 — 이 세 가지는 이 저장소가 제공하지 않으니 자신의 것을 쓴다); 직접 빌드하려면 Rust `nightly-2026-11-03`와 PATH에 `C:\msys64\clang64\bin`(`clang`, `lld`, `ninja`, `meson` 제공).

**경로 A: 빌드 없이 Release에 있는 것을 그대로 쓴다(최단)**

1. Release에서 `qemu-system-x86_64.exe`(257,691,648 바이트)와 `reims-graphics.bundle.zip`(880,081 바이트)을 받는다;
2. bundle을 게스트에 설치한다(아래 "게스트에 드라이버 설치" 참조);
3. `scripts/launch-qemu.cmd`를 본보기로 삼아 안의 경로를 자기 것으로 고치고 기동한다.

**경로 B: 직접 빌드, 세 단계**

1. 호스트 라이브러리: `pwsh -File scripts\build-lib.ps1 -SrcDir <당신의 reims-vgpu 소스 디렉터리>`, 산출물은 `target\dist-vulkan\`(`lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`);
2. QEMU: `/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh`, 소스 변경은 0이고 위 라이브러리를 링크할 뿐이다; `--disable-werror`는 반드시 붙여야 한다, 아니면 `util/rcu.c`의 경고 하나로 빌드가 죽는다;
3. 게스트에 드라이버 설치:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

기억할 세 가지: 라이브러리와 QEMU는 **같은** `reims_vgpu.h`로 빌드한 것을 짝으로 교체해야 한다(`struct_size`가 판을 지키므로 크기가 어긋나면 장치 생성 시 거부된다); 이 시스템 경로에서 `codesign`은 `Operation not permitted`를 내지만 unsigned도 로드되니 무시하면 된다; 게스트를 재부팅해 바탕화면이 나오고 `시스템 정보`의 GPU가 `AMD - GeForce RTX 5060 Ti`, `Metal Support: Metal 4`로 나와야 세 부품이 연결된 것이다.

**기동과 조작**

기동 인자는 `scripts/launch-qemu.cmd`에 고정되어 있다. 베낄 때 바꾸는 것은 세 경로뿐: QEMU 본체와 `-L`의 share 디렉터리, `D:\ReimsVMs\mac` 아래의 OVMF / OpenCore / 디스크, 그래픽 장치의 option ROM. 요점은 `-accel whpx`, `-smp 6`(물리 코어 수에 맞춰 바꾸고, 바꿨으면 다시 측정), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440`, `-display none`. `-display none`에는 클릭할 창이 없으므로 키보드·마우스는 `scripts/vmclick.ps1` / `vmtype.ps1`로 게스트에 보내고 화면은 QMP `screendump`로 찍는다 — 사용법은 아래 "호스트 측 스크립트"에 있다. 게스트와 호스트 사이에 공유 디렉터리가 없으니 파일은 게스트의 ssh / scp로 꺼낸다.

**쓰기: 한 번 점수 재기**

게스트에 Geekbench를 설치한다(`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`, 공식 다운로드 페이지는 일부 회선에서 403을 돌려준다). 먼저 `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true`로 첫 두 대화 상자를 건너뛰고, `--compute Metal`로 한 번 돌린다. 약 60초. 점수를 읽는 법과 한 번 측정마다 기록해야 할 네 가지는 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)에 있다.

**설치가 안 될 때**

현상 설명부터 하지 말고 로그부터 준다: 호스트 `qemu-launch.log`(기동 전에 `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'`를 더하면 더 자세한 줄이 나온다), 게스트 `sudo log collect --last 10m`. 세 단계 전체는 [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## 이 기계가 낸 점수

환경: x86-64 macOS 26.7.3(25G342), 기종 `iMac20,1`, 6 vCPU, 8GB 메모리, 게스트의 GPU는 `AMD - GeForce RTX 5060 Ti`, `Metal Support: Metal 4`, 호스트는 Windows 11 + WHPX. 항목은 Geekbench 7의 **Metal** 연산:

| 회차 | 점수 |
| --- | --- |
| 기준선, 이 빌드 | 113,939 |
| 설정 층 종료 상태 | 114,914 |
| 같은 빌드, 같은 날, 코어 고정 없음 | **117,956 — 이 기계 실측 최고** |
| 전 프로세스를 0x555에 고정 | 101,215(14.2% 낮음, 되돌림) |

점수는 "같은 빌드 + 같은 기동 인자"에만 달려 있다. CPU 모델명은 기동 인자가 macOS에게 보여 주는 것이지 이 기계의 물리 CPU가 아니고, `-smp`를 바꾸면 점수도 바뀌므로 여기에는 vCPU 수만 적는다.

**외부에는 Geekbench 7만 보고한다.** Geekbench 6.5.0은 전날 돌린 것으로, 호스트에 일상 부하가 있을 때 109,598, 재부팅 후 133,342 — 그 사이 코드 변경은 전혀 없었고 차이는 21.7%였다. 그것은 그 시점 호스트의 상태이지 남이 재현할 성적이 아니므로, 이 두 숫자는 `results.md`에 증거로만 남기고 이 저장소가 "믿어 달라"고 내미는 숫자로 쓰지 않는다.

항목별 점수, 플랫폼 각 필드 원값, 애플 진영 비교, 어떤 데이터가 Geekbench 판을 넘어 비교될 수 없는지는 [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md)에 있다. **어떻게 설치하고, 어떻게 기동하고, 설치 후 어떻게 쓰는지**(호스트 라이브러리와 QEMU 빌드법, 게스트 드라이버를 어디에 넣는지, Geekbench를 어떻게 준비하는지, 점수를 어떻게 꺼내는지)는 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)에 있다.

## Metal 4 스위치는 어디에 있는가

게스트가 Metal 3이 아니라 `Metal Support: Metal 4`를 읽는 것은 세 곳의 변경 덕이다. 각 변경은 소스에 되돌리는 방법을 주석으로 남겼다. 코드와 이유는 [docs/metal4.md](docs/metal4.md):

1. `crates/reims-vgpu/src/graphics/device_info.rs`의 `lane()`: `METAL4-HOST-EXPERIMENT` 표시 — 호스트의 패밀리 표가 5002에 "지원"이라고 답한다.
2. `guest/bundle/src/RgfxMetalDevice.mm`의 `-supportsFamily:`: `METAL4-EXPERIMENT` 표시 — 표를 찾기 전에 5002면 그대로 `return YES`.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm` — `MTL4` 클래스들(`MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder`, `MTL4RenderCommandEncoder`)을 클래식 인코더와 wire 프로토콜 위에 구현한다. 함수 포인터와 인자 배치는 여전히 거부. 레이트레이싱 생성 진입점은 이미 연결되어 있다(아래 참조).

Metal 3을 유지하려면 overlay를 복사할 때 이 세 파일만 건너뛰면 된다.

어떤 `MTL4` 클래스가 **진짜 구현**인지(여섯: 할당기, 커맨드 버퍼, 큐, 인자 테이블, 컴퓨트 인코더, 렌더 인코더), 어떤 진입점이 **그대로 거부**하는지(컴파일러, 아카이브, 카운터, 인자 배치, tensor 등. 동적 라이브러리는 예외 — `newDynamicLibrary:error:`와 `newDynamicLibraryWithURL:error:`는 진짜 구현이며 호스트가 `RGFX_FEATURE_DYNAMIC_LIBRARIES`를 보고해야 통한다), 어떤 것이 **받기만 하고 아무것도 하지 않는** 빈 구현인지, 그리고 각각이 wire 프로토콜·호스트 백엔드·애플 사설 객체 의미론 중 어디서 막히는지: **모두 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)에 하나하나 적혀 있다**.

레이트레이싱은 따로 말한다(2026-12-12 갱신): 이 항목은 "생성만"에서 **실제로 맞히는** 단계까지 나아갔고, 경로 전체가 이어졌다.

- 호스트 Vulkan 백엔드 `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`: 삼각형 구성이 이제 호스트 측 CPU 정점 바이트를 받는다. 해결한 것은 "클라이언트 삼각형이 shared 메모리에 있고 대응하는 Vulkan 버퍼가 없어 `bytes copied 0`이 되고, 구성된 구조가 비는" 근본 원인.
- 네 개의 wire 명령 0x21f–0x222(CREATE / BUILD / COPY / BUILD_INSTANCES)와 그 호스트 측 디코딩.
- 게스트의 `MTLAccelerationStructure` 객체 클래스와 4개 생성 진입점(size, size+resourceIndex, descriptor, size+descriptor).
- 게스트의 `RgfxAccelerationStructureCommandEncoder`는 **진짜 인코더**이고 자리표시자가 아니다: `MTLPrimitiveAccelerationStructureDescriptor`의 첫 삼각형 지오메트리를 해석해 정점/인덱스 버퍼 객체 id, 오프셋, `vertexStride`, `triangleCount`, `indexType`을 얻고, 인덱스가 읽히면 훑어 진짜 `max_vertex`를 구하며, `copy`와 `copyAndCompact`를 COPY로, `refit`을 전체 구성으로 다룬다.

실측(macOS 26.7.3 게스트, `make bundle` 오류 0, 산출물 2,363,336 바이트): `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. 광선 원점 `(0.2, 0.2, 1.0)`, 방향 `(0, 0, -1)`, 삼각형 `(0,0,0)-(1,0,0)-(0,1,0)`, 기하 거리는 정확히 1.0 — 맞힌 수는 진짜이며 돌려준 상수가 아니다.

2026-12-12 두 번째 실기 실측(돌린 것은 실제로 설치된 드라이버 패키지이고 재빌드 산물이 아니다): 인스턴스 톱레벨 구성 `TOP_SIZE: 4608` / `TOP_STATUS: 4` / `HIT_DISTANCE: 1.000`(TLAS를 지나 인스턴스 내부 삼각형을 맞힘), 자체 버퍼에서 생성 `NON_NIL`이고 구성 후 `HIT 1.000`, 압축 크기 되쓰기 `COMPACTED_SIZE: 65536`, 힙에서 생성 `NON_NIL`이고 `HEAP_BUILD_STATUS: 4`. **이전 README가 뒤의 네 가지를 "안 했다"고 적은 것은 12-08 소스 스냅숏으로 내린 결론이며 실측으로 무효가 되었다.**

같은 날 능력 비트의 거짓 결손도 고쳤다: `MTLDevice.supportsRaytracing`은 늘 NO를 답했는데(`rt_platform/answers.rs`가 `Some(false)`를 박아 넣고 `graphics/device_info.rs`의 `lane()`이 다시 false로 눌렀다), 구조는 실은 오래전부터 만들어지고 맞힐 수 있었다. 이제 이 비트는 `VK_KHR_acceleration_structure`가 실제로 켜졌는지를 따르고, 게스트 프로브는 `SUPPORTS_RAYTRACING: 0 → 1`을 읽는다. `supportsRaytracingFromRender`는 여전히 false다(프래그먼트 발사는 아직 실측하지 않았다). 앱은 대개 이 비트를 먼저 묻고 NO면 곧바로 래스터 경로로 가므로, 이것이 스텁을 채우는 것보다 중요했다. 2026-12-12에 교차 함수 테이블도 채웠다: 파이프라인 상태의 생성 진입점(컴퓨트 1개 + 렌더 5 스테이지 전부), `RgfxIntersectionFunctionTable` 클래스, opaque triangle 진입점, 다섯 렌더 스테이지와 컴퓨트 인코더의 바인딩을 모두 구현했고 실기 프로브는 `RESULT: PASS`(세부와 실측 출력은 `docs/metal4-unimplemented.md` 제8절). 동시에 렌더 파이프라인 다섯 스테이지의 `xxxFunctionHandleWithFunction:` 빈 구현과, 다섯 개의 `newVisibleFunctionTableFromXxxStageWithDescriptor:`가 잘못 device로 넘기던 스텁도 고쳤다. 아직 안 되는 두 가지는 번역 층에 있다: box/curve의 사용자 정의 intersector, 그리고 렌더 셰이더가 가시 테이블을 읽는 슬롯(`DrawInput { cause: Slot }`).

## 레이트레이싱이 그림을 낸다: 완성된 증거 한 장(2026-12-15)

위의 것들은 프로브와 상태 비트다. **아래 한 장은 실제 출력**: 게스트의 그래픽 터미널에서 Blender 4.2.23 LTS의 Cycles를 돌리며, 가상 GPU(`AMD - GeForce RTX 5060 Ti`, Metal)만 켜고 Bitterli의 Barbershop 실내 장면을 2560×1440, 128 spp, `max_bounces=12`로 렌더, `RENDER_SECONDS 115.78`, 산출물의 SHA-256은 양쪽이 일치.

화면의 거울 반사, 유리 굴절, 다중 바운스의 색 번짐과 소프트 섀도는 래스터화 경로로는 나올 수 없다 — 이것은 "레이트레이싱 경로가 정말 출력까지 이어졌다"는 완성품급 증거이고 프로브가 아니다. 명령 원문, 터미널 출력, 호스트 측 화면 실사, 해시와 적용 범위는 [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md)에 있다([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Barbershop 2K 렌더 결과: 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, Metal 가상 GPU](docs/proof/raytracing-barbershop/barbershop_2k.png)

![게스트 그래픽 터미널: 명령 원문과 출발 시각 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![같은 터미널 창: Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![게스트의 "미리보기"가 barbershop_2k.png를 열었고 제목 표시줄에 파일명이 보인다](docs/proof/raytracing-barbershop/preview.jpg)

| 항목 | 값 |
| --- | --- |
| 렌더러 | Blender 4.2.23 LTS(`d0cbe84903e8`), Cycles 경로 추적 |
| 장치 | 가상 GPU, `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4 |
| 장면 | Bitterli Barbershop, 1819 오브젝트 / 559,267 삼각형 |
| 출력 | 2560×1440, 128 spp, `max_bounces=12`, 노이즈 제거 |
| 소요 | `RENDER_SECONDS 115.78`(샘플 구간 `Time: 01:55.58`) |
| 파일 | `barbershop_2k.png`, 4,597,878 바이트, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

적용 범위는 위와 같다: 이 한 조합의 QEMU + reims-vgpu 구성에서만 검증했다. 더 무거운 공식 장면 `loft.blend`(561 MB)는 이 기계에서 최고 8.8 GB에 이르러 7.7 GB VRAM을 넘어서 `Sample 0/128`에서 멈춘다 — **이것은 VRAM 용량이 부족한 것이지 레이트레이싱 구현의 문제가 아니다**(같은 드라이버로 Barbershop은 정상 출력된다). 증명 문서에 기록해 두었다.

## "같은 버퍼에서 먼저 blit으로 정점을 쓰고, 그다음 구성한다" — 2026-12-12 수정됨

이것은 원래 진짜 결손으로 기록했는데, 실측으로 근본 원인이 두 가지가 겹친 것임을 알았다: **실행 위치가 너무 이르다**(구성은 제어 링의 즉시 메시지라 받는 즉시 자체 커맨드 버퍼를 만들어 제출하고 fence를 기다리지만, blit은 손님의 `commit`을 기다려야 제출된다) **+ 정점을 잘못된 곳에서 읽는다**(손님 버퍼의 CPU 매핑은 GPU가 되쓰지 않아 늘 초기 전부 0이고, 장치 측 복사본은 구성이 충분히 늦을 때만 맞다).

고친 방식: 호스트는 구성을 먼저 보류하고(`PendingBuild`), 뒤따르는 커맨드 버퍼의 `finish_command_buffer` **이후**에 한꺼번에 내보낸다. 정점은 장치 측 `vkCmdCopyBuffer` 복사본을 우선 쓰고, 손님 매핑에 정말 0이 아닌 데이터(CPU가 직접 채운 것)가 있을 때만 CPU 바이트 직채우기를 쓴다. 복사 후 배리어에 `SHADER_READ`를 더하고, CPU 직채우기 경로에는 `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`를 더한다.

수정 후 실기 실측: `mtas_stream`(같은 버퍼 blit→build) `-1.000 → 1.000`, `mtas_stream2 -1.000 → 1.000`, `mtas_stream3 -1.000 → 1.000`, `mtas_stream4` / `mtas_stream5` / `mtas_query` / `mtas_inst`(`INSTANCE_PROVEN`) 모두 후퇴 없음. 호스트 로그도 뒷받침한다: 수정 전 `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, 수정 후 같은 프로브는 `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

교차 함수 테이블은 2026-12-12에 채웠다(49행 문단과 문서 제8절 참조). 번역 층에 경계가 두 개 남았지만 두 번째는 이미 절반 나아갔다: `air.intersection`은 이제 디코딩되고 교차 함수가 라이브러리 함수 항목으로 등록된다(`box_isect` 실측 `kind=BoundingBox params=5`). 다만 실행 시 디스패치가 아직 없어 맞힘 동작은 이전과 같다. BUILD를 게스트 커맨드 흐름(`RGFX_OP_*ACCEL*` 계열)에 넣는 것은 이제 성능 최적화 항목이고 의미 결손이 아니다.

한 가지는 분명히 적어 둔다: `overlay/guest`의 게스트 소스는 12-08 스냅숏이라 배포 패키지보다 오래됐다. 이것으로 `make bundle` 재빌드하면 삼각형을 하나도 못 맞힌다(`HIT_DISTANCE: -1.000`). 원래 패키지를 되돌려 넣으면 즉시 `1.000`으로 회복된다. 그래서 실제 보장되는 능력은 **바이너리 패키지**가 기준이고, overlay의 인스턴스 분기는 미검증 실험 코드다. 항목별 증거와 재현 명령은 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)의 "레이트레이싱" 절에 있다.

## 이 overlay를 쓰는 법

`overlay/`의 디렉터리 구조는 업스트림 트리와 일대일이고, 93개 파일 8.02 MB를 담았다. 모두 우리가 바꾼 것이거나 2026-12-12에 업스트림에서 가져온 것이다(`docs/build.md` 제7절 참조). 업스트림 체크아웃에 덮어쓰고 업스트림 README대로 빌드한다.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # QEMU 빌드, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# Windows에서 같은 일
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

이 파일들은 **파일 전체 교체**이고 patch가 아니다: 변경이 어느 파일에 떨어졌든 그 파일은 업스트림과 다르므로, 통째로 복사하면 그 변경이 적용된다.

### 파일 목록

| 영역 | 파일 |
| --- | --- |
| 게스트 Metal 드라이버 | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Vulkan 백엔드 | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, 그리고 `rt_platform.rs` |
| 플랫폼 코어 | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| 장치의 wire 프로토콜 | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| 게스트 커맨드 디코딩 | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, 그리고 `graphics/device_info.rs` |
| 워크스페이스 | `Cargo.toml`, `Cargo.lock` |

### 이 목록은 어떻게 나왔나

이 트리는 2026-12-08 새벽 02:xx에 풀었다(그 시각의 파일이 1,973개). 그 시각보다 늦게 수정된 것이 이후 손댄 것: 당시 40개였고 그중 `dist3.log`는 흩어진 빌드 로그라 넣지 않았다. 이후 레이트레이싱 회차에서 몇 파일이 더 움직였고, 2026-12-12에 업스트림의 윈도 비율과 아이콘 모듈을 가져오며 44개 파일 복사본이 더해져 overlay는 이제 93개(8.02 MB)다. **수정 시각은 파일이 쓰였다는 것만 증명하고, 업스트림과 내용이 다르다는 것은 증명하지 않는다.** overlay를 통째로 덮어쓰는 것은 안전하다 — 바꾸지 않은 파일은 복사해도 똑같다. 다만 hunk 단위로 diff를 보려면 같은 commit의 업스트림 트리가 필요한데, 그건 하지 않았다.

## 빌드 산출물(Release 첨부)

`overlay/`는 소스이고, 빌드한 것은 git에 넣지 않고 이 저장소의 Releases에 둔다. **이 산출물은 업스트림이 배포한 것이 아니라, `overlay/`를 업스트림 소스에 덮어쓴 뒤 우리가 직접 빌드한 것이다**. 업스트림은 소스에만 책임이 있고 이 파일들에는 책임이 없다.

| 첨부 | 크기 | 무엇인가 |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | 이 저장소에서 빌드한 `libreims_vgpu.a`로 다시 링크한 QEMU(`--target-list=x86_64-softmmu`, `--disable-werror`). 이 기계에서 돌린 것이 바로 이것이고, 레이트레이싱 적중 결과도 이것이 냈다. 2026-12-13 18:35 재링크(레이트레이싱 두 번째 항목: 교차 함수 자체 버퍼 경로, 세 번째: 삼각형 intersector 실기 호출, 네 번째: 렌더 파이프라인 내 발사, `supportsRaytracingFromRender`는 프로브 증거에 따라 true로, 그리고 자체 버퍼가 없는 box intersector 호출 지점에서 인자를 하나 더 넘겨 생긴 컴파일 회귀를 수정), 네 항목 프로브 전부 PASS. |
| `reims-graphics.bundle.zip` | 880,081 B(해제 2,491,536 B) | 게스트 측 Metal 드라이버 패키지. 서명 없음, `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`에 설치. |
| `libreims_vgpu.a`(미첨부) | 295,269,924 B | 정적 라이브러리. QEMU 재링크에 필요하며 `lib/pkgconfig/reims-vgpu.pc`와 `include/reims_vgpu.h`(76,896 B)도 필요하다. `docs/build.md`대로 직접 빌드하면 되고, 필요하면 추가로 올린다. |
| `libreims_vgpu.dll`(미첨부) | 179,615,744 B | 같은 코드의 DLL 형태. 호스트 프로세스 내 직접 연결에 쓴다. 위와 같다, 직접 빌드하거나 요청하면 올린다. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B(해제 56 MB) | 위 산출물을 빌드한 소스 트리 전체 스냅숏, 2,017개 파일, 빌드 디렉터리 제외. GPL 소스 의무는 이것으로 이행한다. |

**대응 소스가 어디인가(이 문장은 바꿨다. 조사해 보니 이전 설명이 성립하지 않았다)**: 처음에는 산출물 = 업스트림 모 master 커밋 + `overlay/`라고 여겼다. 2026-12-12에 업스트림 저장소를 받아 파일별로 비교하니 그 설명은 무너졌다:

- 당시 업스트림 HEAD는 `e9ac43bc`(12-11). 이를 기준선으로 하면 우리 트리는 소스 범위에서 **201개 파일 내용이 다르고, 24개는 업스트림에 있고 우리에게 없다**.
- 한편 `overlay/`는 **93개 파일**을 담았다: 48개는 레이트레이싱 회차 것(그중 47개는 업스트림과 다르고 1개는 같다), 나머지 45개는 2026-12-12에 업스트림에서 두 차례로 가져온 것(`de3b20bd`의 윈도 비율 구현과 딸린 아이콘 모듈 41개, `a6db15eb`의 Shared 풀을 게스트 RAM으로 상한하는 묶음, `pool.rs`, `pool/takes.rs`, `pool/tests.rs` 포함). 남은 약 150개 차이 파일은 우리가 바꾼 것이 아니라 그 트리 자체가 현재 업스트림과 다른 판이다.
- 다시 12-06부터 12-09 사이의 업스트림 커밋 323개를 하나씩 비교했고, 차이가 가장 적은 회차도 225건(202 변경 + 23 삭제)이었다. **어떤 업스트림 커밋도 이 트리를 복원하지 못한다.**

그래서 이 바이너리에 대응하는 것은 **2026-12-08 02:xx에 푼 소스 트리 + 현재 `overlay/`(93개 파일)**이며, 업스트림 어느 커밋과도 같지 않으므로 "업스트림 X 커밋 + overlay" 같은 듣기 좋은 말은 쓰지 않는다. 대응 소스는 Release 첨부 `reims-vgpu-source-snapshot-20261208.zip`을 기준으로 한다: 2,017개 파일, 56 MB, `vendor/`, `target/`, `build/` 같은 빌드 디렉터리를 빼고 나머지를 그대로 담았다. 이것을 풀고 `overlay/`를 통째로 덮어쓴 뒤 빌드한 것이 이 바이너리다. 빌드 방법은 [docs/build.md](docs/build.md).

QEMU 쪽은 이 일에 영향받지 않고 못 박을 수 있다: 기준선 `c143c2f437a0c6388bc90091aab8518624ec1b9f`, 그리고 이 저장소는 **QEMU 소스를 한 글자도 바꾸지 않았다**(`git status --porcelain`은 `?? build-reims/`뿐, `git diff HEAD --stat`는 비어 있음). QEMU는 업스트림 소스를 그대로 쓰면 된다.

**라이선스**: 업스트림 코드는 GPL-2.0-or-later 또는 LGPL-3.0-or-later(받는 쪽이 선택)로 재배포하며 저작권은 업스트림 저자에게 있다. QEMU 쪽은 GPL-2.0-or-later. GPL은 바이너리를 배포할 때 대응 소스를 제시할 수 있기를 요구하는데, `reims-vgpu-source-snapshot-20261208.zip`이 그 소스다 — 그래서 이 조합은 적합하며, 업스트림 소스를 git 저장소에 밀어 넣는 것도 아니다.

## 호스트 측 스크립트

이 환경에는 SSH가 없었고, `-display none`으로 띄운 QEMU에는 `hostfwd`도 공유 디렉터리도 없었다. 아래 스크립트가 당시 유일한 조작 수단이었다.

| 스크립트 | 역할 |
| --- | --- |
| `scripts/launch-qemu.cmd` | 이 기계가 실제로 돌리는 QEMU 명령: WHPX, 6 SMP, 8GB, q35, `reims-graphics-pci` 2560x1440, user 네트워크. 안의 경로(`D:\ReimsVMs`, QEMU 빌드 위치)는 이 기계 것이니 잊지 말고 바꿔야 한다. |
| `scripts/qmp.ps1` | unix socket으로 QMP 명령 한 개를 보낸다(`-Socket`). 예: `screendump` |
| `scripts/qmpseq.ps1` | 한 번의 완전한 QMP 세션: 스크린숏, qcode로 120ms마다 한 키씩 보내기, 또는 텍스트 전체 입력 |
| `scripts/vmclick.ps1` | QEMU 창에 `WM_MOUSEMOVE`/`WM_LBUTTONDOWN`/`WM_LBUTTONUP`을 보내 게스트를 클릭한다. 좌표는 게스트 프레임버퍼 좌표 |
| `scripts/vmtype.ps1` | 게스트에 한 키씩 텍스트를 입력한다. 대문자와 기호는 shift 조합 |
| `scripts/vmdrag.ps1` | 게스트 안에서 창을 끈다 |

`vmclick.ps1`을 쓴 이유는 **QMP 기본 마우스 주입이 이 기계에서 안 먹히기** 때문이다: `btn`이나 `rel`/`abs`가 붙은 `input-send-event`는 모두 `{"return": {}}`를 돌려주는데 게스트는 움직이지도 클릭이 보이지도 않는다. 키보드는 QMP로 유효하되 조건은 하나씩 보내는 것 — 한 번에 30개 이상 밀어 넣으면 키가 빠진다. 창 클라이언트 영역을 게스트 프레임버퍼에 1:1로 맞추면(이 가상 머신은 2336x1316, 창 원점은 화면 112,24) 보낸 좌표가 곧 게스트 좌표가 된다.

## 문제가 생겼을 때 묻는 법: 먼저 로그를 잡는다(가장 빠른 세 단계)

이 절에는 독립된 다국어 판이 있고 아래 문장과 문단별로 대응한다: [English](docs/troubleshooting/README.en.md) / [日本語](docs/troubleshooting/README.ja.md) / [Deutsch](docs/troubleshooting/README.de.md) / [Español](docs/troubleshooting/README.es.md) / [Français](docs/troubleshooting/README.fr.md) / [한국어](docs/troubleshooting/README.ko.md).

**현상 설명부터 하지 말고 로그부터 준다.** 로그가 있으면 어느 층인지(호스트 Vulkan 백엔드 / wire 프로토콜 / 게스트 드라이버 / 앱 자체) 한눈에 짚는다. 로그가 없으면 추측밖에 못 한다. 아래 세 단계는 "가장 빠른" 순이며, 다 줄 수 있으면 다 준다.

**첫 단계: 호스트 측 로그(Windows, 명령 한 줄)**

기동 스크립트가 원래 QEMU의 stdout/stderr를 `D:\ReimsGo\qemu-launch.log`로 리다이렉트하므로 로그는 늘 있다. 더 자세한 드라이버 로그가 필요하면 기동 전에 환경 변수 하나를 더하고 돌린다:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace가 가장 자세하지만 매우 큼
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

`host-tail.log`만 첨부하면 된다. 재현에서 문제까지 시간이 짧다면 `qemu-launch.log` 전체가 더 낫다.

**두 번째 단계: 게스트 측 로그(macOS, 둘 중 하나)**

가장 간편하고 파일 하나로 보낼 수 있는 것(관리자 암호 필요):

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

글자만 보고 묶고 싶지 않다면:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive`는 단일 파일이라 그대로 첨부로 보내고, `rgfx-client.log`는 순수 텍스트라 본문에 붙이기 쉽다.

**세 번째 단계: 돌린 명령 자체**

어떤 렌더·프로브·앱 재현 명령이든 끝에 `2>&1 | tee run.log`를 붙여 로그와 명령 원문을 함께 남긴다. 이 저장소의 레이트레이싱 증명처럼 명령 하나로 "명령이 무엇이었나"와 "결과가 무엇이었나"를 동시에 내놓을 수 있다:

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

**보내기 전에 이 네 가지를 함께 챙기면 되묻는 일이 거의 없다**

1. 구성: 게스트에서 `system_profiler SPDisplaysDataType`의 출력(GPU 이름, Metal 판, VRAM), 호스트의 CPU/메모리/Windows 판;
2. `host-tail.log` 또는 `qemu-launch.log` 전체;
3. `rgfx.logarchive` 또는 `rgfx-client.log`;
4. 재현 절차: 부팅부터 문제까지의 각 명령, 최소 장면으로 줄일 수 있으면 줄인다(장면이 작을수록 빨리 짚는다).

이 네 가지가 있으면 대부분의 문제는 한 번에 짚인다. 로그가 없으면 시행착오밖에 없고, 그것이 양쪽 모두에게 가장 느린 길이다.

## 경계

- `vendor/qemu`는 이 저장소에 없다. 업스트림 submodule이다.
- 바이너리는 커밋하지 않는다: macOS 디스크 이미지, QEMU 빌드 산출물, 툴체인은 모두 넣지 않고, 빌드로 나오는 몇 개의 큰 파일은 Release 첨부에만 둔다.
- 호스트 한 대, GPU 한 장, macOS 빌드 하나. 여기 모든 숫자는 이 기계에서 잰 것이고, 본문의 변동은 같은 기계 여러 번 사이의 것이지 기계를 넘은 것이 아니다.
- Geekbench 6과 Geekbench 7 점수는 비교할 수 없다. 자세한 것은 벤치 상세 페이지에.

## 라이선스

`overlay/` 아래 파일은 업스트림의 성과이며 프로젝트 자체 조항으로 재배포한다: GPL-2.0-or-later 또는 LGPL-3.0-or-later, 받는 쪽이 선택. 저작권은 그 저자에게 있다. 업스트림의 `LICENSE`와 `LICENSES/`를 참조. 이 저장소가 쓴 문서와 스크립트도 같은 조항으로 제공한다. Metal과 macOS는 Apple Inc.의 상표이며, 이 저장소는 Apple Inc. 및 reims-vgpu 저자와 무관하고 그들의 보증도 받지 않았다.
