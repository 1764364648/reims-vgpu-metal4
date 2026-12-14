Languages: [中文](build.md) · [English](build.en.md) · [日本語](build.ja.md) · **한국어** · [Deutsch](build.de.md) · [Español](build.es.md) · [Français](build.fr.md)

# 빌드와 배포 방법

이 저장소에는 소스 패치와 문서만 둔다. 바이너리는 git에 넣지 않는다. 산출물 하나가 179 MB에서 295 MB라서 git이 감당할 물건이 아니다.

## 툴체인 (이 컴퓨터에서 검증함)

- Rust `nightly-2026-11-03`, Windows 출하 타깃 `x86_64-pc-windows-gnullvm` (`rust-toolchain.toml` 참조)
- `C:\msys64\clang64\bin`이 `PATH`에 있어야 한다. `clang`, `lld`, `ninja`, `meson`을 여기서 제공한다
- 기본 msvc 툴체인으로는 안 된다. `linker link.exe not found`로 죽는다

## 1. 호스트 라이브러리 빌드

```powershell
$env:PATH='C:\msys64\clang64\bin;C:\Users\Admin\.cargo\bin;'+$env:PATH
cd D:\ReimsGo\rv-src\reims-vgpu-master
cargo +nightly-2026-11-03-x86_64-pc-windows-gnullvm xtask dist
```

산출물은 `target\dist-vulkan\`에 나온다: `lib\libreims_vgpu.a`(295,011,564 B), `lib\libreims_vgpu.dll`(179,436,544 B), `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

## 2. QEMU 빌드 (소스 무변경)

QEMU 쪽은 코드를 고칠 필요가 없다. `hw/display/reims-graphics-pci.c`는 pkg-config가 가리키는 `reims_vgpu.h`를 그대로 쓴다. 라이브러리 헤더에 창 비율과 scanout 콜백 면이 실려 있으면 그대로 컴파일된다.

```bash
export PATH=/clang64/bin:/usr/bin:$PATH
export PKG_CONFIG_PATH=/d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan/lib/pkgconfig
cd /d/ReimsGo/_upstream/qemu-src
../configure --target-list=x86_64-softmmu -Dreims_vgpu=enabled --disable-docs --disable-guest-agent --disable-werror
cd build-reims && ninja qemu-system-x86_64.exe
```

함정 두 가지:

- `-Werror`는 `util/rcu.c`의 `atfork_depth set but not used`에서 죽는다. `--disable-werror`는 필수다
- 전체 `ninja`는 `tests/qtest/pflash-cfi01-test.c`의 Windows `pread` 미선언에서 멈춘다. 본체와 무관하니 exe 타깃만 빌드하면 된다

## 3. ABI 주의 (중요)

`RvgGraphicsCallbacks`와 `RvgWindowConfig`는 둘 다 `struct_size`를 버전 가드로 쓴다. 이번 버전에서 세 가지 면이 늘었다:

- `RVG_WINDOW_RATIO_STEP_MAX`(256)
- `RvgWindowConfig.ratio_width` / `ratio_height`
- `RvgGraphicsCallbacks.scanout_written` (`RvgGraphicsScanoutWrittenFn`)

그래서 라이브러리와 QEMU는 같은 `reims_vgpu.h`로 빌드한 짝으로 함께 교체해야 한다. 크기가 어긋나면 생성 시점에 거부된다.

## 4. 바이너리 배포

GitHub Release 첨부로 배포하고 git에는 넣지 않는다: `libreims_vgpu.a`(QEMU를 정적 링크할 때 사용), `libreims_vgpu.dll`, `qemu-system-x86_64.exe`(255,746,048 B).

## 5. 게스트 드라이버 설치

```bash
cd /tmp/R5/guest/bundle && make bundle
printf '%s\n' a252775517 | sudo -S cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

설치 후 `cmp -s`로 검증한다. unsigned여도 로드된다(그 시스템 경로에서는 `codesign`이 `Operation not permitted`를 낸다).

## 6. 원샷 스크립트

위 두 절을 스크립트로 굳혔다. 둘 다 이 컴퓨터에서 실제로 돌려 검증했다:

- `scripts/build-lib.ps1` — `PATH` 설정, `xtask dist`, 산출물 네 개 검증, 헤더에 늘어난 API 면 세 개 확인
- `scripts/build-qemu.sh` — ABI 확인, configure 실행(`--disable-werror` 포함), exe 타깃만 빌드

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir D:\ReimsGo\rv-src\reims-vgpu-master
```

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

기대 출력: 라이브러리는 `OK lib\libreims_vgpu.a 295011564 B`를 포함한 네 줄. QEMU는 `ABI 检查通过`, `ninja: no work to do`, 그리고 `255746048 B` exe.

## 7. 2026-12-12 상류에서 가져온 창 비율 구현

상류에는 선언만 베끼고 구현은 갖고 있지 않던 것이 두 개 있다. 이번에 진짜 구현을 들여왔다:

- 창을 정수 스텝 비율로 유지: 상류 `de3b20bd`(32개 파일, +2,879행). 가져온 것은 그 커밋 시점의 트리로 총 38개 파일이다. `crates/reims-vgpu-window`의 지오메트리, 네이티브 백엔드 전부, `shape_checks`가 모두 교체됐다.
- 시작 scanout을 더티 쓰기 기준으로 다시 그리기: 상류 `ddf1b04f`의 구현은 `de3b20bd` 트리에 **없다**(두 브랜치이고 후자가 전자에 병합되지 않았다). 그래서 이번에는 `scanout_written` 선언만 남겼다(`reims_vgpu.h` 397행, `graphics.rs` 333행). QEMU 컴파일과 콜백 등록에 필요할 뿐이고, 호스트 쪽 다시 그리기 로직은 여전히 비어 있다.

가져오면서 걸린 두 곳:

1. `reims-vgpu-window/src/lib.rs`의 `mod icon;`에 해당 파일이 없었다. 아이콘 모듈은 상류가 12-08 밤에야 추가한 것이라 `src/icon.rs`와 `icon/*.png`를 함께 가져왔다.
2. `crates/reims-vgpu/src/graphics.rs`를 `de3b20bd` 판으로 그대로 가져오면 우리 트리에 아직 없는 `refused::Cause`, `limit_host_memory`, `Pool::new(guest_ram)`를 참조한다(12-08 22:31 이후의 메모리 변경분). 그래서 컴파일되지 않는다. 최종적으로 가져온 것은 `8b6ad7bb`(12-07 17:13) 판이다: `copy_counts`는 이미 있고 메모리 변경은 아직 오지 않아 컴파일된다. `graphics/tests.rs`도 같은 판.

검증(실행 디렉터리의 exe를 바꾼 뒤, 같은 macOS 게스트에서 다시 빌드해 실행):

```
BUILD_STATUS: 4
TRACE_STATUS: 4
HIT_DISTANCE: 1.000
HIT_PRIMITIVE: 0
BUILD_PROVEN: hit the triangle at distance ~1
```

라이브러리 산출물: `libreims_vgpu.a` 295,267,008 B, `libreims_vgpu.dll` 179,622,400 B, `reims_vgpu.h` 76,896 B. QEMU 재링크 255,936,512 B.

## 8. 2026-12-12 이어서 가져온 "Shared 풀을 게스트 RAM으로 상한 설정"

상류 `a6db15eb`(12-08 22:31, `:bug: Bound the guest''s Shared pool by the guest''s RAM`, 16개 파일 / +312 −97)가 푼 문제는 구체적이다. 풀의 범위가 원래 "GPU의 모든 메모리 힙 합계"였고 이 컴퓨터에서는 **23,843 MiB**였다. 드라이버가 거부하지 않으니 8 GiB 게스트가 호스트 메모리를 다 먹을 수 있었다(상류는 RTX 2080에서 8 GiB 게스트가 23.7 GiB host-visible을 받고 결국 OOM killer가 VM을 죽인 것을 측정했다). 변경 후 범위는 `min(힙 합계, 게스트 RAM)`이고, 넘는 요청은 "범위에 공간이 없다"로 거부되어 게스트 bundle이 nil로 떨어진다.

가져온 방법: `pool.rs`, `pool/takes.rs`, `pool/tests.rs`, `graphics/tests.rs`, `decode/managed.rs`, `decode/fuzz.rs` 여섯 파일은 상류판을 통째로 가져왔다. `graphics.rs`는 통째로 덮을 수 없어서(우리 판은 `8b6ad7bb`, 12-07 17:13) 네 군데만 손으로 병합했다:

1. `pool_range`에 `guest_ram: Option<u64>` 인자를 추가, `room.sized(heaps, guest_ram)`, 경고 문구를 "the pool may take"로 변경;
2. `guest_ram` 계산을 `device_info` 앞에서 `memory_heaps` 뒤로 이동(풀이 써야 하므로);
3. 풀 시작 로그에 `at most the guest's N MiB of RAM`를 한 줄 더 출력;
4. `Pool::new(range, guest_ram, host, now, source)`에 인자 하나 추가.

헤더는 건드리지 않았다(이번 상류는 주석만 바꿨고 ABI는 1바이트도 변하지 않았다). 그래서 QEMU 쪽 변경도 필요 없다.

검증은 `REIMS_VGPU_LOG=error,reims_vgpu::graphics=info`를 붙인 임시 실행으로 했다(일상 스크립트는 error 레벨이라 info 줄이 보이지 않는다). 풀 줄은 이렇게 나온다:

```
pool: 8192 MiB of guest addresses at 0xac0000000, of 742400 MiB the host can give,
      for the GPU's 23843 MiB of memory heaps, at most the guest's 8192 MiB of RAM;
      its blocks are the GPU's own memory
```

풀이 23,843 MiB에서 8,192 MiB로 줄었다. 같은 게스트에서 `mtas_query`를 다시 빌드해 재실행: `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`, `BUILD_PROVEN: hit the triangle at distance ~1`. 레이트레이싱은 후퇴하지 않았다. 라이브러리 `libreims_vgpu.a` 295,269,924 B, `.dll` 179,615,744 B. QEMU 재링크 255,929,856 B.

같은 배치의 상류 커밋 중 **가져오지 않은** 것은 이유를 여기 남긴다. 나중에 같은 논의를 반복하지 않기 위해서다:

- `128cd597`(Private 오버플로를 게스트 RAM으로 상한): `rt_platform/device.rs`와 `DeviceOptions::host_memory_limit`를 건드려야 하고, 하필 레이트레이싱 패치 경로 위에 있다. Shared 상한을 건 뒤 실제 수위를 보고 결정한다.
- `0e85c35c`(호스트의 거부 이유를 게스트로 전달): `PAGES_BUFFER_ADDRESS` wire 헤더 문구를 바꿔야 하고 QEMU 쪽과 option ROM 기록도 따라가야 한다. 단일 기기 자가용으로는 에러 코드가 없을 뿐이다.
- `be188d7e`(autorelease 누수), `48634183`(풀이 찼을 때 잘못된 픽셀을 답하지 않기): 둘 다 "풀이 찬 뒤 동작이 옳은가"라는 물음이라 전제가 풀 상한이다. 실제로 상한에 부딪힌 뒤에 다룬다.
- `d2794e05`(컨텍스트를 넘는 pin 혼선): 두 게스트 프로세스가 서로의 Private 블록에 pin해야 발화한다. 현재 검증과 일상 사용은 단일 프로세스·단일 컨텍스트다.
