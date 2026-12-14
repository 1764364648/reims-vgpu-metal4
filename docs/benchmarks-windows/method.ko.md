Languages: [中文](method.md) · [English](method.en.md) · [日本語](method.ja.md) · **한국어** · [Deutsch](method.de.md) · [Español](method.es.md) · [Français](method.fr.md)

# 설치, 기동, 테스트 방법

이 문서는 "이 저장소를 받아서 직접 한 대 설치해 한 번 돌려 보고 싶은" 사람을 위해 썼다. 설치 부분은 가장 짧은 길만 적고 세부는 `docs/build.md`에 있다. 테스트 부분은 Geekbench를 예로 들어 재현 가능한 명령을 준다.

## 0. 이것은 세 부품으로 되어 있다

1. **호스트 라이브러리** `libreims_vgpu.dll` / `libreims_vgpu.a`와 헤더 `reims_vgpu.h`: 그래픽 장치와 Vulkan 백엔드가 여기 있다.
2. **QEMU**: 소스 무변경, 위 라이브러리를 링크하고 `reims-graphics-pci` 장치를 인식할 뿐이다.
3. **게스트 드라이버 bundle** `reims-graphics.bundle`: macOS 게스트의 시스템 경로에 넣어 Apple의 그래픽 드라이버를 교체한다.

셋은 짝을 이뤄야 한다. 라이브러리와 QEMU는 같은 `reims_vgpu.h`로 빌드하고, bundle은 같은 wire 프로토콜로 말한다. 어느 하나라도 버전이 바뀌면 나머지 둘도 따라 바뀌어야 한다(`docs/build.md` 제3절의 `struct_size` 버전 가드가 그것이다).

## 1. 설치: 세 단계

### 1.1 호스트 라이브러리와 QEMU 빌드 (호스트에서)

```powershell
# 호스트 라이브러리: 산출물은 target\dist-vulkan\
pwsh -File scripts\build-lib.ps1 -SrcDir <당신의 reims-vgpu 소스 디렉터리>
```

```bash
# QEMU: 방금 빌드한 라이브러리를 링크하고 exe만 빌드
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

두 스크립트는 스스로 `PATH`를 설정하고 ABI 면을 확인하며 산출물 크기를 검증한다. 직접 쓴 명령과 겪은 함정(`--disable-werror`는 필수)은 `docs/build.md` 제1·2절에 있다.

### 1.2 게스트 드라이버 설치 (게스트 안에서)

```bash
cd <저장소>/guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
sudo cmp -s build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics && echo SAME
```

`cmp -s`는 반드시 `SAME`을 출력해야 한다. 이 경로에서 `codesign`은 `Operation not permitted`를 내지만 unsigned여도 로드되니 무시한다.

### 1.3 설치 확인

게스트를 재부팅한 뒤 호스트 창에 데스크톱이 뜨고 `시스템 정보`의 GPU가 더 이상 Apple 모델이 아니면 세 부품이 연결된 것이다. 안 뜨면 먼저 호스트 로그(`qemu-launch.log`, 경로는 기동 스크립트의 리다이렉트)를 보고, 다음에 `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'`로 정보 포함 로그를 한 번 뜬다.

## 2. 가상 머신 기동

기동 파라미터는 `scripts/launch-qemu.cmd`에 고정되어 있다. 핵심은 다음과 같다:

```
-machine q35,sata=off,memory-backend=ram,max-ram-below-4g=1G
-accel whpx,nested-virt=off
-cpu "Skylake-Client-noTSX-IBRS,kvm=on,vendor=GenuineIntel,+invtsc,sha-ni=on,vaes=on,+ssse3,+sse4.2,+popcnt,+avx,+aes,+xsave,check"
-smp 6,sockets=1,cores=6,threads=1
-m 8192M
-device reims-graphics-pci,displays=4,connected=1,resolution=2560x1440
-netdev user,id=net0,ipv6=off -device virtio-net-pci,netdev=net0,mac=52:54:00:23:fc:59
```

**CPU에 대해(중요):**

- `-cpu`의 모델명은 Intel 것이어야 한다(여기서는 `Skylake-Client-noTSX-IBRS`에 특성 비트 열). 그래야 macOS가 이 머신을 인정한다. **다만 이것은 시스템에 보여 주는 모델명일 뿐이고 당신의 물리 CPU와 무관하다.** 자기 모델명을 여기에 넣지 말 것.
- **`model-id=…`를 넣지 말 것.** 넣으면 게스트의 "이 Mac에 관하여"와 벤치마크 결과 페이지에 그 문자열이 그대로 표시되어 "이 가상 머신의 CPU는 XX"처럼 읽혀 오해를 부른다. 원래 기동 스크립트에 있었지만 지금은 삭제했다. 쓰려면 자기 머신의 실제 이름을 쓰고 남의 것을 베끼지 말 것.
- `-smp 6`은 "게스트에 줄 vCPU 수"다. 물리 코어 수에 맞춰 바꾼다. 이 값은 점수에 영향을 주므로 바꾸면 다시 측정하고, 조건을 섞어 비교하지 않는다.

나머지 파라미터(OVMF, OpenCore, 디스크, SMBIOS)는 macOS가 뜨기 위한 최소 구성이니 자기 경로로 바꾸면 된다. 현재 파라미터에는 **공유 디렉터리가 없다**(virtiofs / 9p 없음). 게스트와 호스트는 네트워크로만 파일을 주고받는다.

## 3. 게스트에 Geekbench 설치

```bash
mkdir -p ~/gb6
curl -L -o ~/gb6/gb.zip https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip
# 기대 Content-Length = 310,927,815
unzip -q ~/gb6/gb.zip -d ~/gb6
```

공식 사이트 `geekbench.com/download/mac/`는 일부 네트워크 환경에서 403을 돌려주므로 위 CDN 직링크가 더 안정적이다. Geekbench 7도 같은 방식이고 링크 안의 버전 번호만 바꾸면 된다.

## 4. 첫 실행의 두 대화상자 우회

```bash
defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true
defaults read com.primatelabs.Geekbench6      # AgreedToEULA = 1 이 보여야 한다
```

아직 환영/라이선스 창이 뜨면 **Later**를 눌러 무료판을 쓰면 된다. 점수에는 영향이 없다.

## 5. 사용법: 한 번 측정

GUI 방식:

1. GPU 페이지로 들어가 `GPU API`를 `OpenCL`에서 `Metal`로 바꾼다.
2. `Run GPU Benchmark`를 누른다.

명령줄 등가 방식:

```bash
~/gb6/Geekbench\ 6.app/Contents/MacOS/Geekbench\ 6 --compute Metal
```

한 번에 약 60초, 종료 로그는 이렇게 나온다:

```
Finished benchmark run
Run completed with document
Results upload finished with view URL: https://browser.geekbench.com/v6/compute/<id>
```

## 6. 결과를 읽고 꺼내는 법

- **같은 머신, 같은 빌드, 같은 기동 파라미터의 숫자만 믿는다.** vCPU 수, macOS 버전, 드라이버 버전을 바꾸면 조건이 바뀐 것이므로 한 표에 섞어 비교할 수 없다.
- **업로드된 결과 페이지는 하드웨어 증거가 아니다**: 페이지의 기종과 CPU 이름은 제출 시점에 게스트가 스스로 보고한 정보이고 호스트의 실제 하드웨어와 무관하다. 공개 인용에는 점수와 조건이면 충분하다.
- 게스트에는 공유 디렉터리가 없으니 그림이나 로그는 네트워크로 꺼낸다(게스트에서 ssh나 scp를 연다). 아니면 호스트 창을 그대로 캡처한다.
- 한 번 돌리면 최소 네 가지를 기록한다: 점수, `-smp` 값, 드라이버/QEMU 버전, macOS 버전.
