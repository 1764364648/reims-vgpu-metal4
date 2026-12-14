Languages: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · **한국어** · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu: Windows에서 Metal을 돌리는 일, 그리고 우리가 고친 파일들

[reims-vgpu](https://github.com/steelbrain/reims-vgpu)는 가상 GPU다. 호스트 그래픽카드의 Vulkan 드라이버에 자체 제작한 macOS 드라이버를 얹어, QEMU 안의 x86-64 macOS에 하드웨어 가속 그래픽을 준다.

이 저장소에는 업스트림 소스 전체가 들어 있지 않다. 다섯 가지가 들어 있고, 어느 것도 스스로 확인할 수 있다: 우리가 고친 파일, 그 수정을 이 Windows 머신에서 돌려 나온 점수, 이 가상 머신을 몰기 위한 호스트 쪽 스크립트(그때 SSH가 없어 이게 전부였다), 빌드한 바이너리(Release로 배포하고 git에는 넣지 않는다), 그리고 광선추적 결과물 한 장(Blender Cycles의 2K. 명령, 터미널 출력, 화면 실사, 해시 포함). 그림은 [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)에 있다.

문서는 모두 일곱 언어로 있다. 중·영·일·한·독·서·불. 아래 어느 줄에서든 들어갈 수 있다.

| 문서 | 일곱 언어 |
| --- | --- |
| 빌드와 배포(설치, 컴파일) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| 설치, 기동, 테스트(벤치 돌리는 법) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| 벤치 상세 | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| 이 장치에서의 Metal 4 | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| 컴파일 캐시 | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Metal 4 미구현 목록 | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| 광선추적 증거(Blender 결과물) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| 고장 났을 때 묻는 법(로그를 잡는 세 단계) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

읽기 전에 세 가지만 기억해 두자. 아래에서는 다시 말하지 않는다.

1. 숫자는 이 머신에서 실제로 돌린 값이다. 추정도 아니고 남의 결과를 옮겨온 것도 아니다. 숫자마다 얻는 방법을 붙여 두었다. 명령 원문, 프로브 소스, 로그 중 최소 하나, 여기에 해시와 로그도 함께 두었으니 항목별로 대조할 수 있다.
2. 안 된 것은 안 됐다고 쓴다. 어느 `MTL4` 클래스가 빈 구현인지, 어느 진입점이 그대로 거절하는지, 프로토콜 어느 층에서 멈추는지, [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)에 하나씩 적어 두었다. 안 돌아가는 장면도 쓴다. 561 MB의 `loft.blend`는 8.8 GB VRAM을 요구하는데 이 머신에는 7.7 GB밖에 없다. 그래서 `Sample 0/128`에서 멈춘다. 카드에 안 들어간다는 이야기이고, 광선추적을 잘했는지와는 관계가 없다.
3. 결론은 이 한 세트 구성에서만 성립한다. QEMU + reims-vgpu를 돌리는 x86-64 macOS 게스트(macOS 26.7.3 / 25G342), 가상 GPU는 `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4, 6 vCPU, 8 GB 메모리, 호스트는 Windows 11 + WHPX. 하드웨어나 드라이버 버전, 장면 중 하나라도 바꾸면 보장하지 않는다. 재현하려면 먼저 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)를 따라 환경을 같은 상태로 맞춘다. 설치도 기동도 파일 빼내는 일도 전부 그 문서에 있다.

이 프로젝트는 업스트림 [reims-vgpu](https://github.com/steelbrain/reims-vgpu) 위에 얹은 수정이다. 업스트림은 steelbrain이 관리하고, 먼저 고맙다고 말해 둔다. 가상 GPU를 쓸 만한 오픈소스로 만들어 공개해 준 덕에 아래의 수정도 실측도 결과물도 존재한다. 우리가 한 일은 그 위에서 더 밀어붙이는 것이다. Metal 4를 뚫고, 광선추적을 결과물까지 끌고 가고, 수정 하나와 실측 숫자 하나도 빠짐없이 이 저장소에 남긴다. 업스트림 자체의 설치와 사용법은 업스트림 문서를 보면 된다.

## 설치와 사용법(이 순서대로)

먼저 필요한 것. WHPX를 켠 Windows 11 호스트. macOS를 부팅할 수 있는 QEMU 게스트. OVMF, OpenCore, qcow2 디스크 이 셋은 이 저장소에 없으니 자기 것을 쓴다. 직접 빌드하려면 Rust `nightly-2026-11-03`, 그리고 PATH에 `C:\msys64\clang64\bin`(`clang`, `lld`, `ninja`, `meson`을 준다).

그냥 돌려 보고 싶으면 빌드하지 않는다. Release에서 `qemu-system-x86_64.exe`(257,691,648 바이트)와 `reims-graphics.bundle.zip`(880,081 바이트)을 받아, 번들을 게스트에 넣고, `scripts/launch-qemu.cmd` 안의 경로를 자기 것로 고쳐서 기동한다.

소스에서 재현하려면 세 단계.

1. 호스트 라이브러리 빌드:

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir <당신의 reims-vgpu 소스 디렉터리>
```

산출물은 `target\dist-vulkan\`에 떨어진다. 필요한 건 `lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

2. QEMU 빌드:

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

QEMU 소스는 한 글자도 안 고쳤다. 스크립트는 방금 빌드한 라이브러리를 링크할 뿐이다. `--disable-werror`는 반드시 붙인다. 안 붙이면 `util/rcu.c`의 안 쓰는 변수 하나로 컴파일이 죽는다.

3. 게스트에 드라이버 설치:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

여기서 걸리는 게 셋. 라이브러리와 QEMU는 같은 `reims_vgpu.h`로 빌드한 것을 한 쌍으로 바꾼다. `struct_size`가 버전을 지키는 장치라 크기가 어긋나면 장치를 만들 때 거절된다. 그 시스템 경로에서는 `codesign`이 `Operation not permitted`를 뱉지만, unsigned도 읽히니 두고 간다. 게스트를 재부팅해 바탕 화면이 나오고 `시스템 정보`의 GPU가 `AMD - GeForce RTX 5060 Ti`, `Metal Support: Metal 4`로 나오면 세 부품이 연결된 것이다.

기동 인자는 `scripts/launch-qemu.cmd`에 다 적혀 있다. 베껴 쓸 때 경로 세 곳을 고친다. QEMU 본체와 `-L`이 가리키는 share 디렉터리, `D:\ReimsVMs\mac` 아래의 OVMF, OpenCore, 디스크, 그리고 그래픽 장치의 option ROM. 실제로 중요한 건 `-accel whpx`, `-smp 6`(물리 코어 수에 맞춘다. 바꾸면 다시 측정한다), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440`, `-display none`이다. `-display none`이면 누를 창이 없으니 키보드와 마우스는 `scripts/vmclick.ps1`과 `vmtype.ps1`로 게스트에 보내고 화면은 QMP `screendump`로 뜬다. 쓰는 법은 아래 "호스트 쪽 스크립트"에 있다. 게스트와 호스트 사이에 공유 디렉터리가 없으니 파일은 게스트의 ssh나 scp로 빼낸다.

점수를 한 번 재 본다. 게스트에 Geekbench를 설치한다. `https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`을 쓴다. 공식 다운로드 페이지는 망에 따라 403을 주기도 하는데 이 CDN 직링크가 안정적이다. 먼저 `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true`로 앞의 두 대화 상자를 건너뛰고 `--compute Metal`로 한 번 돌린다. 1분쯤 걸린다. 점수 읽는 법과 한 번 돌릴 때 기록할 네 가지는 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)에 있다.

설치가 안 되면 증상을 설명하기 전에 로그부터 낸다. 호스트에는 `qemu-launch.log`가 있다. 기동 전에 `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'`를 더하면 줄이 더 나온다. 게스트에서는 `sudo log collect --last 10m`. 세 단계 전체 흐름은 [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## 이 머신은 몇 점 나왔나

환경은 x86-64 macOS 26.7.3(25G342), 모델 `iMac20,1`, 6 vCPU, 8GB 메모리, 게스트 GPU는 `AMD - GeForce RTX 5060 Ti`, `Metal Support: Metal 4`, 호스트는 Windows 11 + WHPX. 측정은 Geekbench 7 Metal 연산.

| 회차 | 점수 |
| --- | --- |
| 기준, 이 빌드 | 113,939 |
| 설정 종단 상태 | 114,914 |
| 같은 빌드, 같은 날, 코어 고정 없음 | **117,956, 이 머신 실측 최고** |
| 전체 프로세스를 0x555에 고정 | 101,215(14.2% 낮음, 이미 되돌림) |

점수는 같은 빌드에 같은 기동 인자를 쓸 때만 의미가 있다. `-cpu`의 모델명은 macOS에 보여 주는 것이지 이 머신의 물리 CPU가 아니다. `-smp`를 바꾸면 점수도 바뀌므로 여기에는 vCPU 수만 적는다.

밖에 내놓는 건 Geekbench 7 하나. Geekbench 6.5.0은 전날 돌렸는데, 호스트가 일상 부하를 지고 있을 때 109,598, 재부팅 뒤 133,342. 그 사이 코드 변경은 한 줄도 없었고 차이가 21.7%다. 그건 그때 호스트 상태였고 남이 재현할 수 없다. 그래서 그 두 숫자는 `results.md`에 기록으로만 남기고, 믿으라는 식으로 내밀지 않는다.

항목별 점수, 플랫폼 각 필드의 원값, 애플 쪽과의 대조, 어떤 데이터를 Geekbench 버전을 넘어 비교하면 안 되는지는 [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). 설치하고 기동하고 쓴 뒤 쓰는 법, 즉 호스트 라이브러리와 QEMU 빌드, 게스트 드라이버 설치 위치, Geekbench 준비, 점수 뽑기는 [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Metal 4 스위치는 어디에 있나

게스트가 Metal 3가 아니라 `Metal Support: Metal 4`를 읽는 건 세 곳을 고친 덕이다. 셋 다 소스에 되돌리는 방법을 주석으로 남겼다. 코드와 이유는 [docs/metal4.md](docs/metal4.md).

1. `crates/reims-vgpu/src/graphics/device_info.rs`의 `lane()`. `METAL4-HOST-EXPERIMENT` 표시가 붙어 있고, 호스트의 패밀리 표가 5002에 "지원"이라 답한다.
2. `guest/bundle/src/RgfxMetalDevice.mm`의 `-supportsFamily:`. `METAL4-EXPERIMENT` 표시. 표를 보기 전에 5002면 그냥 `return YES`.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`. `MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder`, `MTL4RenderCommandEncoder`를 고전 인코더와 wire 프로토콜 위에 구현했다. 함수 포인터와 인자 배치는 여전히 거절한다. 광선추적 생성 진입점은 이미 연결했다. 아래에서 다룬다.

Metal 3에 머물고 싶으면 overlay를 복사할 때 이 세 파일을 건너뛰면 된다.

어느 `MTL4` 클래스가 진짜 구현인가. 여섯이다. 할당기, 커맨드 버퍼, 큐, 인자 테이블, 연산 인코더, 렌더 인코더. 어느 진입점이 그대로 거절하나. 컴파일러, 아카이브, 카운터, 인자 배치, tensor 같은 것. 동적 라이브러리는 예외로, `newDynamicLibrary:error:`와 `newDynamicLibraryWithURL:error:`는 진짜 구현이고 호스트가 `RGFX_FEATURE_DYNAMIC_LIBRARIES`를 보고할 때만 통한다. 어느 것이 받기만 하고 아무것도 안 하는 빈 구현인지, 각각이 wire 프로토콜, 호스트 백엔드, 애플 사설 객체 중 어디서 멈추는지, 전부 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)에 하나씩 적었다.

광선추적은 따로 쓴다. 2026-12-12 업데이트로 이 줄은 "만들기만"에서 정말 맞히는 데까지 갔다. 길이 끝까지 이어졌다.

- 호스트 Vulkan 백엔드 `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`. 삼각형 구축이 이제 호스트 쪽 CPU 정점 바이트를 받는다. 예전에는 클라이언트 삼각형이 shared 메모리에 있고 대응하는 Vulkan 버퍼가 없어 `bytes copied 0`으로 빈 구조가 나왔다. 그 근본 원인이 사라졌다.
- wire 커맨드 네 개, 0x21f부터 0x222. CREATE, BUILD, COPY, BUILD_INSTANCES. 호스트 쪽 디코드도 들어갔다.
- 게스트의 `MTLAccelerationStructure` 객체 클래스와 생성 진입점 4개. size, size+resourceIndex, descriptor, size+descriptor.
- 게스트의 `RgfxAccelerationStructureCommandEncoder`는 진짜 인코더이고 자리 채우기가 아니다. `MTLPrimitiveAccelerationStructureDescriptor`의 첫 삼각형 지오메트리를 읽어 정점과 인덱스 버퍼의 객체 id, 오프셋, `vertexStride`, `triangleCount`, `indexType`을 뽑고, 인덱스가 읽히면 한 번 훑어 진짜 `max_vertex`를 낸다. `copy`와 `copyAndCompact`는 COPY로, `refit`은 전체 구축으로 처리한다.

실측은 macOS 26.7.3 게스트에서 했고, `make bundle` 오류 0, 산출물 2,363,336 바이트: `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. 광선 원점 `(0.2, 0.2, 1.0)`, 방향 `(0, 0, -1)`, 삼각형 `(0,0,0)-(1,0,0)-(0,1,0)`, 기하학적 거리는 정확히 1.0. 이 맞은 값은 계산으로 나온 것이고 돌려준 상수가 아니다.

2026-12-12에 다시 실기에서 쟀다. 돌린 것은 실제로 설치된 드라이버 패키지이고 재빌드 산출물이 아니다. 인스턴스 상위 구축 `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, TLAS를 지나 인스턴스 안의 삼각형을 맞혔다. 자체 버퍼에서 생성하면 `NON_NIL`, 구축 뒤 `HIT 1.000`. 압축 크기 되쓰기 `COMPACTED_SIZE: 65536`. 힙에서 생성 `NON_NIL`, `HEAP_BUILD_STATUS: 4`. 이전 README는 이 네 가지를 "안 했다"고 썼는데 그건 12-08 소스 스냅샷에서 내린 결론이고 실측으로 무효가 됐다.

같은 날 기능 비트의 거짓 구멍도 고쳤다. `MTLDevice.supportsRaytracing`은 계속 NO라고 답했다. `rt_platform/answers.rs`가 `Some(false)`를 박아 두고, `graphics/device_info.rs`의 `lane()`이 또 false로 짓눌렀다. 그런데 구조는 진작부터 만들 수 있었고 맞힐 수도 있었다. 이제 이 비트는 `VK_KHR_acceleration_structure`가 정말 켜졌는지를 따른다. 게스트 프로브는 `SUPPORTS_RAYTRACING: 0 → 1`을 읽는다. `supportsRaytracingFromRender`는 여전히 false. 프래그먼트에서 광선을 쏘는 건 아직 안 쟀다. 앱은 보통 이 비트를 먼저 묻고 NO면 그냥 래스터 경로로 간다. 그래서 스텁을 채우는 것보다 이게 더 중요했다. 2026-12-12에는 교차 함수 테이블도 채웠다. 파이프라인 상태의 생성 진입점, 연산 1개와 렌더 5 스테이지 전부. `RgfxIntersectionFunctionTable` 클래스. opaque triangle 진입점. 다섯 렌더 스테이지와 연산 인코더의 바인딩. 전부 구현했고 실기 프로브는 `RESULT: PASS`. 세부와 출력은 `docs/metal4-unimplemented.md` 여덟 번째 절. 동시에 렌더 파이프라인 다섯 스테이지의 `xxxFunctionHandleWithFunction:` 빈 구현과, 다섯 `newVisibleFunctionTableFromXxxStageWithDescriptor:`가 실수로 device로 넘기던 스텁도 고쳤다. 아직 안 되는 건 둘이고 둘 다 번역 계층에 있다. box와 curve용 자체 intersector, 그리고 렌더 셰이더가 가시 테이블을 읽는 슬롯, `DrawInput { cause: Slot }`.

## 광선추적이 결과물을 낸다: 완성된 증거 한 장(2026-12-15)

위는 프로브와 상태 비트 이야기다. 아래는 그림이다. 게스트의 그래픽 터미널에서 Blender 4.2.23 LTS Cycles를 돌리고, 가상 GPU(`AMD - GeForce RTX 5060 Ti`, Metal)만 켜서 Bitterli Barbershop 실내를 2560×1440, 128 spp, `max_bounces=12`로 그렸다. `RENDER_SECONDS 115.78`. 산출물의 SHA-256은 양 끝에서 일치했다.

그림 속 거울 반사, 유리 굴절, 여러 번 튄 빛의 색 번짐, 부드러운 그림자는 래스터라이저로 못 만든다. 프로브에 기대지 않고도 이 한 장으로 광선추적 길이 렌더까지 닿았다는 걸 알 수 있다. 명령 원문, 터미널 출력, 호스트 쪽 화면 실사, 해시, 적용 범위는 [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md)에 있다([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Barbershop 2K 렌더 결과: 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, Metal 가상 GPU](docs/proof/raytracing-barbershop/barbershop_2k.png)

![게스트 그래픽 터미널: 명령 원문과 시작 시각 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![같은 터미널 창: Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![게스트 "미리보기"가 barbershop_2k.png를 연 화면, 제목 표시줄에 파일명이 보인다](docs/proof/raytracing-barbershop/preview.jpg)

| 항목 | 값 |
| --- | --- |
| 렌더러 | Blender 4.2.23 LTS(`d0cbe84903e8`), Cycles 경로 추적 |
| 장치 | 가상 GPU, `AMD - GeForce RTX 5060 Ti`, 7.7 GB VRAM, Metal 4 |
| 장면 | Bitterli Barbershop, 1819 오브젝트 / 559,267 삼각형 |
| 출력 | 2560×1440, 128 spp, `max_bounces=12`, 노이즈 제거 |
| 소요 | `RENDER_SECONDS 115.78`(샘플 구간 `Time: 01:55.58`) |
| 파일 | `barbershop_2k.png`, 4,597,878 바이트, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

적용 범위는 여전히 이 한 세트의 QEMU + reims-vgpu 구성이다. 더 무거운 공식 장면 `loft.blend`, 561 MB는 이 머신에서 최대 8.8 GB까지 올라가 7.7 GB VRAM을 넘고 `Sample 0/128`에서 멈춘다. 카드에 안 들어간다는 이야기이고 광선추적 구현과는 관계가 없다. 같은 드라이버로 Barbershop은 정상적으로 결과물을 낸다. 이 기록도 증명 문서에 있다.

## 같은 버퍼에서 먼저 blit으로 정점을 쓰고 그다음 구축: 2026-12-12에 고침

이건 원래 진짜 구멍으로 적어 둔 것이었다. 재 보니 원인이 두 가지가 겹쳐 있었다. 하나는 실행이 너무 이르다는 것. 구축은 제어 고리의 즉시 메시지라, 받으면 스스로 커맨드 버퍼를 만들어 제출하고 fence를 기다린다. 그런데 blit은 손님이 `commit`해야 제출된다. 둘은 정점을 잘못된 곳에서 읽는 것. 손님 버퍼의 CPU 매핑은 GPU가 되쓰지 않아 계속 전부 0이고, 장치 쪽 복사본은 구축이 충분히 늦을 때만 맞는다.

고치는 법은 구축을 먼저 매단다. `PendingBuild`. 뒤따르는 커맨드 버퍼의 `finish_command_buffer` 뒤에 몰아서 실행한다. 정점은 장치 쪽 `vkCmdCopyBuffer` 복사본을 우선 쓰고, 손님 매핑에 정말 0이 아닌 데이터(CPU가 직접 채운 것)가 있을 때만 CPU 바이트 직입으로 간다. 복사 뒤 배리어에 `SHADER_READ`를 더하고, CPU 직입 경로에는 `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`를 더했다.

고친 뒤 실기 실측. `mtas_stream`(같은 버퍼 blit→build)가 `-1.000`에서 `1.000`으로. `mtas_stream2`, `mtas_stream3`도 같다. `mtas_stream4`, `mtas_stream5`, `mtas_query`, `mtas_inst`(`INSTANCE_PROVEN`)는 어느 것도 후퇴하지 않았다. 호스트 로그도 맞는다. 고치기 전 `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, 고친 뒤 같은 프로브가 `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

교차 함수 테이블은 2026-12-12에 채웠다. 위 문단과 문서 여덟 번째 절을 보라. 번역 계층에 경계가 둘 남았고 둘째는 절반 진행됐다. `air.intersection`은 이제 디코드되고 교차 함수를 라이브러리 함수 항목으로 등록할 수 있다(`box_isect` 실측 `kind=BoundingBox params=5`). 다만 실행 시 분배가 아직 없어 맞는 동작은 예전과 같다. BUILD를 손님 커맨드 흐름(`RGFX_OP_*ACCEL*` 계열)에 넣는 건 이제 성능 일이고 의미상 구멍은 아니다.

한 가지는 분명히 적어 둔다. `overlay/guest`의 손님 소스는 12-08 스냅샷이라 배포 중인 패키지보다 낡았다. 이걸로 `make bundle`해서 재빌드하면 삼각형을 하나도 못 맞힌다(`HIT_DISTANCE: -1.000`). 원래 패키지를 돌려놓으면 바로 `1.000`으로 돌아온다. 그래서 배포 능력은 바이너리 패키지가 기준이고, overlay 안의 인스턴스 분기는 검증되지 않은 실험 코드다. 항목별 증거와 재현 명령은 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)의 "광선추적" 절에 있다.

## 이 overlay 쓰는 법

`overlay/`의 디렉터리 구조는 업스트림 트리와 하나씩 대응한다. 93 파일, 8.02 MB. 우리가 고친 것과 2026-12-12에 업스트림에서 들여온 것. `docs/build.md` 일곱 번째 절을 보라. 업스트림 체크아웃 위에 덮어쓰고 업스트림 README대로 빌드한다.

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

이 파일들은 통째로 교체하는 것이고 patch가 아니다. 수정이 어느 파일에 떨어졌든 그 파일은 업스트림과 다르다. 통째로 복사하면 수정이 적용된다.

### 파일 목록

| 영역 | 파일 |
| --- | --- |
| 게스트 Metal 드라이버 | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Vulkan 백엔드 | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, 그리고 `rt_platform.rs` |
| 플랫폼 핵심 | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| 장치의 wire 프로토콜 | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| 손님 쪽 커맨드 디코드 | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, 그리고 `graphics/device_info.rs` |
| 워크스페이스 | `Cargo.toml`, `Cargo.lock` |

### 이 목록은 어디서 왔나

트리는 2026-12-08 새벽 02:xx에 풀었다. 1,973 파일이 그 시각을 갖고 있다. 그보다 나중에 고친 파일이 이후에 손댄 것이다. 그때 40개였고 그중 `dist3.log`는 흩어진 빌드 로그라 넣지 않았다. 뒤에 광선추적 회차에서 몇 개가 더 움직였고, 2026-12-12에 업스트림의 창 비율과 아이콘 모듈을 들여오면서 44 파일 복사본이 늘어 overlay는 지금 93개, 8.02 MB. 수정 시각은 파일이 쓰였다는 것만 말한다. 내용이 업스트림과 다르다는 것은 말하지 않는다. 통째로 덮어쓰는 건 안전하고, 안 고친 파일은 복사해도 똑같다. 다만 hunk 단위로 diff를 뜨려면 같은 commit의 업스트림 트리가 필요하고 그건 안 했다.

## 빌드 산출물(Release 첨부)

`overlay/`는 소스다. 빌드한 것은 git에 넣지 않고 이 저장소 Releases에 둔다. 이 파일들은 업스트림 배포물이 아니다. `overlay/`를 업스트림 소스에 덮어 우리가 직접 빌드한 것이다. 업스트림은 소스에 책임이 있고 이 파일들에는 없다.

| 첨부 | 크기 | 무엇인가 |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | 이 저장소에서 빌드한 `libreims_vgpu.a`로 다시 링크한 QEMU(`--target-list=x86_64-softmmu`, `--disable-werror`). 이 머신은 이걸로 돌고 광선추적이 맞힌 결과도 이게 냈다. 2026-12-13 18:35에 한 번 다시 링크했다. 광선추적 두 번째 항목은 교차 함수의 자체 버퍼 경로, 세 번째는 삼각형 intersector 실기 호출, 네 번째는 렌더 파이프라인 안에서 광선 쏘기, `supportsRaytracingFromRender`는 프로브 증거에 맞춰 true로 바꿨다. 함께, 자체 버퍼가 없을 때 box intersector 호출 지점에서 인자를 하나 더 넘기던 컴파일 회귀를 고쳤다. 네 프로브 모두 PASS. |
| `reims-graphics.bundle.zip` | 880,081 B(풀면 2,491,536 B) | 게스트 쪽 Metal 드라이버 번들. 서명 없음. `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`에 넣는다. |
| `libreims_vgpu.a`(미첨부) | 295,269,924 B | 정적 라이브러리. QEMU 다시 링크에 필요하고 `lib/pkgconfig/reims-vgpu.pc`와 `include/reims_vgpu.h`(76,896 B)도 필요하다. `docs/build.md`대로 직접 빌드하면 된다. 필요하면 더 올린다. |
| `libreims_vgpu.dll`(미첨부) | 179,615,744 B | 같은 코드의 DLL. 호스트 프로세스 안에서 바로 붙일 때 쓴다. 같은 방식으로 직접 빌드하거나 말하면 올린다. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B(풀면 56 MB) | 위 산출물을 빌드한 소스 트리 전체 스냅샷. 2,017 파일, 빌드 디렉터리 제외. GPL 소스 의무를 이걸로 진다. |

대응 소스가 어디인지는 이 설명이 뒤에 바뀌었다. 처음에는 산출물이 업스트림의 어느 master commit에 `overlay/`를 더한 것이라고 여겼다. 2026-12-12에 업스트림을 받아 파일별로 비교하니 그 말은 성립하지 않았다.

- 그때 업스트림 HEAD는 `e9ac43bc`(12-11)였다. 그걸 기준으로 하면 우리 트리는 소스 범위에서 201 파일 내용이 다르고, 업스트림에 있고 우리에게 없는 것이 24 파일이다.
- `overlay/`는 93 파일. 48이 광선추적 회차 것이고 그중 47이 업스트림과 다르며 1이 완전히 같다. 나머지 45는 2026-12-12에 두 차례로 업스트림에서 가져왔다. `de3b20bd`의 창 비율 구현과 그에 붙은 아이콘 모듈이 41 파일, `a6db15eb`의 Shared 풀을 손님 RAM으로 상한하는 회차, `pool.rs`, `pool/takes.rs`, `pool/tests.rs` 포함. 나머지 약 150개 차이 파일은 우리 수정이 아니다. 그 트리 자체가 지금 업스트림과 다른 판일 뿐이다.
- 또 12-06에서 12-09 사이의 업스트림 commit 323개를 하나씩 비교했다. 차이가 가장 적은 회차도 225건, 202 수정 23 삭제. 어떤 업스트림 commit으로도 이 트리는 복원되지 않는다.

그래서 이 바이너리가 대응하는 것은 2026-12-08 02:xx에 푼 소스 트리에 지금의 `overlay/`(93 파일)를 더한 것이다. 업스트림 어느 commit과도 같지 않으니 "업스트림 어느 commit + overlay" 같은 듣기 좋은 말은 쓰지 않는다. 대응 소스는 Release의 `reims-vgpu-source-snapshot-20261208.zip`을 기준으로 한다. 2,017 파일, 56 MB, `vendor/`, `target/`, `build/` 같은 빌드 디렉터리를 빼고 나머지는 그대로 묶었다. 이걸 풀고 `overlay/`를 통째로 덮어 빌드하면 이 바이너리가 된다. 빌드법은 [docs/build.md](docs/build.md).

QEMU 쪽은 여기 영향이 없고 못 박을 수 있다. 기준은 `c143c2f437a0c6388bc90091aab8518624ec1b9f`. 이 저장소는 QEMU 소스를 한 글자도 안 고쳤다. `git status --porcelain`은 `?? build-reims/` 하나만 늘었고 `git diff HEAD --stat`는 비어 있다. 그래서 QEMU는 업스트림 소스를 그대로 쓰면 된다.

라이선스. 업스트림 코드는 GPL-2.0-or-later나 LGPL-3.0-or-later로 재배포한다. 받는 쪽이 고른다. 저작권은 업스트림 저자에게 있다. QEMU 쪽은 GPL-2.0-or-later. GPL은 바이너리를 배포할 때 대응 소스를 제시할 수 있어야 한다. `reims-vgpu-source-snapshot-20261208.zip`이 그 소스이므로 이 조합은 적합하고, 업스트림 소스를 git 저장소에 밀어 넣을 필요도 없다.

## 호스트 쪽 스크립트

이 환경에는 SSH가 없었다. `-display none`으로 띄운 QEMU에는 `hostfwd`도 공유 디렉터리도 없다. 그때는 아래 스크립트 말고는 조작할 방법이 없었다.

| 스크립트 | 역할 |
| --- | --- |
| `scripts/launch-qemu.cmd` | 이 머신이 실제로 돌리는 QEMU 명령. WHPX, 6 SMP, 8GB, q35, `reims-graphics-pci` 2560x1440, user 네트워크. 안의 경로, `D:\ReimsVMs`와 QEMU 위치는 이 머신 것이라 잊지 말고 고친다. |
| `scripts/qmp.ps1` | unix socket으로 QMP 명령 하나를 보낸다(`-Socket`). 이를테면 `screendump` |
| `scripts/qmpseq.ps1` | QMP 세션 한 번. 스크린샷, qcode로 120ms마다 키 하나씩 보내기, 또는 텍스트 한 덩어리 입력 |
| `scripts/vmclick.ps1` | QEMU 창에 `WM_MOUSEMOVE`, `WM_LBUTTONDOWN`, `WM_LBUTTONUP`을 던져 게스트를 클릭한다. 좌표는 게스트 프레임버퍼 것 |
| `scripts/vmtype.ps1` | 게스트에 키 하나씩 문자를 보낸다. 대문자와 기호는 shift 조합 |
| `scripts/vmdrag.ps1` | 게스트 안에서 창을 끈다 |

`vmclick.ps1`을 쓴 이유는 QMP 기본 마우스 주입이 이 머신에서 안 먹기 때문이다. `btn`이나 `rel`/`abs`가 붙은 `input-send-event`는 모두 `{"return": {}}`를 돌려주는데 게스트는 안 움직이고 클릭도 안 보인다. 키보드는 QMP로 된다. 조건은 하나씩 보내는 것. 한 번에 30개 이상 밀어 넣으면 키가 빠진다. 창의 클라이언트 영역을 게스트 프레임버퍼에 1:1로 맞추면(이 가상 머신은 2336x1316, 창 원점은 화면 112,24) 던진 좌표가 그대로 게스트 좌표가 된다.

## 고장 났을 때 묻는 법: 로그부터 잡는다

증상 설명은 뒤로. 로그를 먼저 낸다. 로그가 있으면 어느 층인지 금방 짚는다. 호스트 Vulkan 백엔드인지, wire 프로토콜인지, 게스트 드라이버인지, 앱 자체인지. 로그가 없으면 짐작밖에 못 한다. 아래 세 단계는 빠른 순서다. 다 줄 수 있으면 다 준다.

첫째, 호스트 쪽 로그. Windows에서는 명령 하나면 된다. 기동 스크립트가 QEMU의 stdout과 stderr를 `D:\ReimsGo\qemu-launch.log`로 넘겨 두므로 로그는 항상 있다. 더 세밀한 드라이버 로그를 원하면 기동 전에 환경 변수를 더한다.

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace가 제일 자세하지만 큼
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

`host-tail.log`를 첨부하면 된다. 재현에서 고장까지가 짧다면 `qemu-launch.log` 전체가 낫다.

둘째, 게스트 쪽 로그. 둘 중 하나를 고른다. 제일 손이 적고 파일 하나로 보낼 수 있는 것. 관리자 비밀번호가 필요하다.

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

글만 보고 묶고 싶지 않으면 이걸.

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive`는 단일 파일이라 그대로 첨부로 보낸다. `rgfx-client.log`는 맨 텍스트라 본문에 붙이기 쉽다.

셋째, 돌린 명령 그 자체. 렌더든 프로브든 앱 재현이든 끝에 `2>&1 | tee run.log`를 붙인다. 로그와 명령 원문이 같이 남는다. 이 저장소의 광선추적 증명처럼 명령 하나로 "무엇을 돌렸는지"와 "결과가 무엇이었는지"를 동시에 낸다.

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

보내기 전에 이 네 가지를 같이. 그러면 되묻는 일이 거의 없다.

1. 구성. 게스트의 `system_profiler SPDisplaysDataType` 출력(GPU 이름, Metal 버전, VRAM), 그리고 호스트의 CPU, 메모리, Windows 버전.
2. `host-tail.log` 또는 `qemu-launch.log` 전체.
3. `rgfx.logarchive` 또는 `rgfx-client.log`.
4. 재현 절차. 부팅부터 고장까지 각 명령. 최소 장면까지 줄일 수 있으면 줄인다. 장면이 작을수록 빨리 짚는다.

넷이 다 차면 대부분 문제는 한 번에 짚인다. 로그가 없으면 시행착오밖에 없다. 그건 양쪽 모두에게 제일 느린 길이다.

## 경계

- `vendor/qemu`는 여기 없다. 업스트림 submodule이다.
- 바이너리는 커밋하지 않는다. macOS 디스크 이미지, QEMU 빌드 산출물, 툴체인은 다 넣지 않는다. 빌드에서 나오는 큰 파일은 Release 첨부에만 둔다.
- 호스트 한 대, GPU 한 장, macOS 빌드 하나. 숫자는 이 머신에서 잰 것이고 본문에 말한 변동은 같은 기계의 여러 회차 사이 것이지 기계를 넘은 것이 아니다.
- Geekbench 6과 Geekbench 7 점수는 비교할 수 없다. 자세한 건 벤치 상세 페이지에.

## 라이선스

`overlay/` 아래 파일은 업스트림 성과이고 프로젝트 자체 조건으로 재배포한다. GPL-2.0-or-later나 LGPL-3.0-or-later, 받는 쪽이 고른다. 저작권은 저자에게 있다. 업스트림의 `LICENSE`와 `LICENSES/`를 보라. 이 저장소가 쓴 문서와 스크립트도 같은 조건으로 제공한다. Metal과 macOS는 Apple Inc.의 상표다. 이 저장소는 Apple Inc.와도 reims-vgpu 저자와도 관계가 없고 그들의 보증도 받지 않았다.
