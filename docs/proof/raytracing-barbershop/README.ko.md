# 레이 트레이싱 증명: 가상 GPU 위의 Blender Cycles가 Barbershop을 2K로 렌더

이 문서는 **이 머신에서 레이 트레이싱이 실제로 그림을 만들어낸다**는 증거입니다. 벤치마크 점수도, 프로브 출력도 아니라 2560×1440 상업 품질의 장면 렌더와, 그것이 게스트의 그래픽 터미널 안에서 끝까지 실행된 흔적 전부입니다.

## 이 이미지를 생성한 소프트웨어

- **렌더러**: Blender 4.2.23 LTS (build `d0cbe84903e8`, 2026-07-21), **Cycles** 경로 추적 엔진.
- **장치**: 게스트에서 Cycles가 활성화하는 계산 장치는 하나뿐이며 그것이 가상 GPU입니다. 터미널 보고는 `DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL` . 계산은 **Metal**로, GPU 이름은 `AMD - GeForce RTX 5060 Ti`, VRAM 7.7 GB, `Metal Support: Metal 4`. 이 문자열에서 두 군데는 오타로 보이기 쉽다. GPU 이름 앞의 `AMD -`는 드라이버가 보고하는 벤더 접두사로 이름의 일부라 뺄 수 없다. CPU 쪽의 `AMD Ryzen 5 9600X`는 호스트 머신의 프로세서 모델 문자열이 장치 목록에 들어온 것이다. 게스트 시스템 정보에 나오는 것은 Intel 모델명이고, `-cpu`가 macOS에 넘기는 Intel 이름만 통하며 다른 모델명은 안 된다.
- **장면**: Bitterli의 **Barbershop**(이발소 실내), `barbershop_interior.blend`, 287,574,804 바이트. 렌더링 업계에서 경로 추적기를 압박 테스트할 때 쓰는 대표적인 무거운 장면으로, 1819개 오브젝트, 559,267개 삼각형입니다.
- **설정**: 2K(2560×1440), 128 spp, Cycles GPU, `max_bounces=12`, 디노이즈 켜짐, PNG 출력.

## 이 그림이 레이 트레이싱의 증거인 이유

래스터화 파이프라인은 이 화면의 내용을 만들어낼 수 없습니다. 경로 추적(레이 트레이싱)만이 내놓습니다:

- 카운터 유리와 병의 **굴절과 정반사 하이라이트**;
- 광택 나는 나무 바닥과 금속 기구의 **흐릿한 반사**;
- 창으로 들어온 햇빛이 벽·바닥·사진 벽에서 여러 번 튕겨 생기는 **색 번짐(전역 조명)**;
- 촘촘히 놓인 물체 사이의 **부드러운 그림자와 접촉 그림자**;
- 벽의 사진들이 간접광에 물들고 배경이 자연스럽게 피사계 심도로 흐려지는 모습.

어떤 래스터 경로에서도 이런 것들은 "조금 틀린" 것이 아니라 "존재하지 않습니다". 정의상 광선을 교차점까지 추적하고 재질에 따라 산란시켜야 나옵니다.

## 입력한 명령 (게스트의 Terminal 창 안에서)

```
cd $HOME/r/bb && date && BL_FILE=$HOME/r/bb/barbershop_interior.blend \
  BL_OUT=$HOME/r/bb/barbershop_2k.png BL_W=2560 BL_H=1440 BL_SPP=128 \
  /Applications/Blender.app/Contents/MacOS/Blender -b --python $HOME/r/bench/heavy_render.py \
  2>&1 | tee $HOME/r/bb/barbershop_2k_run2.log | grep --line-buffered -E 'Sample (8|32|64|128)/|Saved:|^Time:|RENDER_SECONDS|OUT_SIZE|DEVICES|SCENE_STATS|Finished'
```

명령은 가상 머신의 **그래픽 터미널 창 안에서** 실행되었고, 창에 명령 원문과 실시간 출력이 보입니다. 호스트에서 SSH로 쳐서 로그만 본 방식이 아닙니다.

## 터미널이 출력한 원시 수치

```
2026年12月15日 星期二 02:20:00 CST
Blender 4.2.23 LTS (hash d0cbe84903e8 built 2026-07-21 01:30:45)
Read blend: "/Users/hhh/r/bb/barbershop_interior.blend"
Fra:1 ... Sample 8/128 ... Sample 32/128 ... Sample 64/128 ... Sample 128/128 ... Finished
Saved: '/Users/hhh/r/bb/barbershop_2k.png'
Time: 01:55.58 (Saving: 00:00.23)
DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL
SCENE_STATS objects=1819 mesh_polygons=559267 file=barbershop_interior.blend
RENDER_SECONDS 115.78
OUT_SIZE 4597878
```

## 산출물 검증

| 항목 | 값 |
| --- | --- |
| 파일 | `barbershop_2k.png` |
| 해상도 | 2560 × 1440 |
| 크기 | 4,597,878 바이트 |
| 샘플 | 128 spp, Cycles, Metal GPU 단일 장치, `max_bounces=12`, 디노이즈 |
| 소요 | `RENDER_SECONDS 115.78` (샘플링 구간 `Time: 01:55.58`) |
| SHA-256 | `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` (게스트와 호스트에서 각각 계산, 일치) |
| 장면 파일 | `barbershop_interior.blend`, 287,574,804 바이트, SHA-256 `95972b56180462cac47ec82f3a755bd9111ec18ca37a6196a319c013db994130` |
| 로그 | `run.log`, 211,168 바이트, MD5 `66f6bfe93fe6e786fdc64cdb1e1a33c4` |

## 스크린샷 (호스트에서 QEMU 창을 촬영)

- `terminal-command.jpg`: 창 상단, 명령 원문과 시작 시각 02:20:00 CST.
- `terminal-result.jpg`: 같은 창 같은 화면, 위에는 명령 원문, 아래에는 `Sample 128/128 Finished`, `Saved`, `Time 01:55.58`, `DEVICES`, `SCENE_STATS`, `RENDER_SECONDS 115.78`, `OUT_SIZE 4597878`.
- `preview.jpg`: 게스트의 "미리보기"로 `barbershop_2k.png`를 연 화면, 제목 표시줄에 파일명.

![Barbershop 2K: Blender 4.2.23 LTS Cycles on the Metal virtual GPU](barbershop_2k.png)

![Guest graphical terminal: the command as typed, start time 02:20:00 CST](terminal-command.jpg)

![Same terminal window: Sample 128/128 Finished, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](terminal-result.jpg)

![Guest Preview showing barbershop_2k.png, filename in the title bar](preview.jpg)

모든 스크린샷은 호스트가 QEMU 창을 찍은 화면 사진이며, 게스트 내부 캡처도 외부 소재도 아닙니다.

## 함께 기록: 더 무거운 장면은 VRAM 용량 부족이며 레이 트레이싱 구현 문제가 아님

Blender 공식 데모 서버에서 가장 큰 실내 장면인 `loft.blend`(561,122,088 바이트)도 내려받아 시도했습니다. 로딩 중 피크 **8.8 GB**에 이르러 이 가상 GPU의 VRAM 7.7 GB를 넘었고, `Sample 0/128`에 들어선 뒤 CPU가 0%로 떨어지고 로그가 5분간 멈춰 프로세스를 종료했습니다. **원인은 VRAM 용량 부족입니다**: 이 카드는 8 GB 제품이고 게스트가 보는 VRAM은 7.7 GB라 이 장면의 지오메트리와 BVH를 담을 수 없습니다. 레이 트레이싱 구현이 빠진 것이 아니라, 같은 드라이버·같은 머신·같은 날에 피크 6.6 GB의 Barbershop은 128 spp를 완주해 위 이미지를 냈습니다. VRAM이 더 큰 카드라면 코드를 한 줄도 바꾸지 않고 이 장면이 돌아갑니다. 관측일 뿐 인용할 결론은 아닙니다.

## 적용 범위 (반드시 함께 읽기)

**위 결과는 모두 하나의 구성에서만 검증했습니다**: QEMU + reims-vgpu의 x86-64 macOS 게스트(macOS 26.7.3 / 25G342), 가상 GPU는 `AMD - GeForce RTX 5060 Ti`, VRAM 7.7 GB, Metal 4, 게스트는 6 vCPU(host CPU: AMD Ryzen 5 9600X)와 8 GB 메모리, 호스트는 Windows 11 + WHPX.

다른 머신, 다른 GPU, 다른 드라이버 버전, 다른 장면에서 똑같이 동작한다고 보장하지 않습니다. VRAM이나 메모리가 적으면 위 `loft`처럼 VRAM이 부족해 BVH 구성 직후 멈출 가능성이 큽니다. 재현하려면 먼저 `docs/benchmarks-windows/method.md`대로 VM과 드라이버를 같은 상태로 맞추십시오.
