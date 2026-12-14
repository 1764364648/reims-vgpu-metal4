Languages: [中文](compile-cache.md) · [English](compile-cache.en.md) · [日本語](compile-cache.ja.md) · **한국어** · [Deutsch](compile-cache.de.md) · [Español](compile-cache.es.md) · [Français](compile-cache.fr.md)

# 컴파일 캐시: 재부팅할 때마다 콜드 컴파일을 하지 않게

## 문제

Sponza 2K / 256 spp를 가상 머신에서 한 번 다 돌리는 데 약 80초가 걸리는데, 재부팅 후 첫 실행은 240초가 넘는다. 늘어난 시간은 전부 셰이더 컴파일이다. 렌더링 자체가 병목이 아니다.

## 세 가지 원인

**1. 기동 스크립트가 스스로 캐시를 옮겨 버렸다.** `restart.ps1`은 시작 전마다 `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt` 전체를 `rt-old-75`로 이름을 바꿨고, `stages/`(컴파일러 산출물)와 `pipelines-<UUID>`(드라이버 pipeline cache)가 함께 버려져 매번 처음부터 컴파일했다.

**2. 상류 Windows 브랜치의 할당량 공식에 결함이 있었다.** `os/compile_helper/windows.rs`에서:

```rust
let charged = status.ullTotalPageFile.saturating_sub(status.ullAvailPageFile);
(status.ullAvailPhys).min(status.ullTotalPhys.saturating_sub(charged))
```

`charged`는 커밋된 전하(pagefile 포함, 실측 43.2 − 6.5 = 36.7 GB)로 물리 메모리 31.2 GB보다 크고, `ullTotalPhys.saturating_sub(charged)`가 그대로 0으로 포화한다. 결과적으로 helper의 room = 0 MiB, cap = 0 MiB가 되어 시작하자마자 `OverRoom { bytes: 1208320, cap: 0 }`로 죽고, 전부 메인 프로세스 직접 컴파일로 돌아가 콜드 실행 325초가 됐다.

감수(減數)를 커밋 한도(pagefile 총량)로 바꾼다:

```rust
(status.ullAvailPhys).min(status.ullTotalPageFile.saturating_sub(charged))
```

room이 4832 MiB, cap이 3072 MiB가 되어 helper 10개가 모두 정상 종료했다(피크 1560 MiB).

**3. 좌석 할당량이 helper 하나에만 맞았다.** `seat_cap`을 `(0, Some(room)) => ceiling.min(room)`에서 `Some(room) => ceiling.min(room / 2)`로 바꿔 두 helper가 나란히 앉을 수 있게 했다. 실측에서 `takes a seat beside` 카운트는 여전히 0이었다(게스트는 `newComputePipelineState` 반환을 동기로 기다리고, 호스트가 동시에 쥐는 SPIR-V는 하나뿐이다). 그래서 병렬화는 효과가 없었지만, 이 변경 자체는 해롭지 않아 남긴다.

## 데이터

| 상황 | 소요 시간 |
| --- | --- |
| 직접 컴파일, 할당량 결함 미수정(cap 0) | 325 s |
| helper 체인, 할당량 수정 후 첫 콜드 채움 | 324.81 s |
| 같은 exe 두 번째(캐시 웜) | 83.66 s |
| stamp 변경 후 재부팅 첫 실행 | 84.58 s |
| 한 번 더 검증 | 98.80 s |
| 최근 콜드 채움 | 101.84 s(Sample0 6.57 s) |

stage별 분해(stages 삭제, 드라이버 캐시 유지): 10회 채움 합계 4.84 s. 그중 device(NVIDIA ISA 컴파일) 0.56 s, compile(metal2vulkan이 SPIR-V 구성) 1.58 s, 나머지(helper 기동/파이프/기록) 약 2.7 s. 단일 샘플 weight 514780 합계 613 ms, weight 190132 합계 362 ms.

결론: 첫 채움은 약 100초(helper 기동 포함), 이후 같은 버전에서 재부팅 첫 실행은 85–100초로 안정되고 순수 렌더링은 약 80초. 남은 차이는 주로 드라이버 쪽 첫 ISA 컴파일이라 손댈 수 없다.

## 스크립트 변경

`scripts/restart-cache.ps1`:

- `opencore.qcow2`의 수정 시각을 stamp로 쓴다. 버전이 그대로면 `rt` 디렉터리를 유지한다(`rt-old-75`를 더 만들지 않는다).
- 유지하면서 `stages/`와 `pipelines-*`를 `rt-cache-backup`으로 새로 고친다.
- `rt` 디렉터리가 지워졌거나 없으면 백업에서 복원한 뒤 기동한다.
- exe만 바꾸면 stage 캐시는 지우지 않고, opencore가 바뀌어야 새 버전으로 판정한다.

## 캐시 패키지

`stages/` 10개 파일 32 MB + `pipelines-<UUID>` 4 MB, 압축 후 35 MB:

https://aka.doubaocdn.com/s/h7DMGa7x3i

압축을 풀어 `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt\`에 두면 첫 콜드 컴파일을 건너뛴다. `pipelines-*`는 GPU UUID와 드라이버 버전에 묶여 있어 카드를 바꾸거나 드라이버를 올리면 자동으로 무효가 된다(크래시가 아니라 한 번 다시 컴파일). `stages/`는 내용 주소 기반이라 다른 컴퓨터에서도 쓸 수 있다.

## 패치

`patches/compile-cache.patch` 두 군데, `crates/reims-vgpu-vulkan` 대상:

```
git apply -p1 patches/compile-cache.patch
```

적용 후 `cargo xtask dist`로 다시 빌드하고 exe와 `reims-vgpu-compile.exe`를 교체한다.
