# 문제가 생겼을 때 묻는 방법: 먼저 로그를 확보하세요 (가장 빠른 세 단계)

**증상을 설명하기 전에 로그를 먼저 주세요.** 로그가 있으면 어느 계층에서 막히는지(호스트 Vulkan 백엔드 / 와이어 프로토콜 / 게스트 드라이버 / 앱 자체) 바로 짚을 수 있습니다. 없으면 추측일 뿐입니다. 아래 세 단계는 빠른 순서이며, 가능한 만큼 모두 주세요.

## 1단계: 호스트 로그 (Windows, 명령 하나)

시작 스크립트가 이미 QEMU의 stdout/stderr를 `D:\ReimsGo\qemu-launch.log`로 리다이렉트하므로 로그는 항상 남습니다. 더 자세한 드라이버 로그가 필요하면 실행 전에 환경 변수를 지정합니다:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # 'trace'가 가장 상세하고 가장 큽니다
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

`host-tail.log`를 첨부하면 됩니다. 재현에서 실패까지 시간이 짧다면 `qemu-launch.log` 전체를 보내는 편이 좋습니다.

## 2단계: 게스트 로그 (macOS, 둘 중 하나)

가장 간단하고 파일 하나로 보낼 수 있는 방법(관리자 암호 필요):

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

텍스트만 보고 싶고 묶고 싶지 않다면:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive`는 단일 파일이라 그대로 첨부하면 되고, `rgfx-client.log`는 순수 텍스트라 본문에 붙이기 쉽습니다.

## 3단계: 실제로 실행한 명령

렌더링·프로브·앱 재현 명령 끝에는 `2>&1 | tee run.log`를 붙이세요. 명령 원문과 출력이 한 파일에 남습니다. 이 저장소의 레이 트레이싱 증명처럼 명령 하나로 "무엇을 실행했는지"와 "무엇이 나왔는지"를 동시에 보여줍니다:

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

## 이 네 가지를 보내면 대개 더 물을 것이 없습니다

1. 구성: 게스트에서 `system_profiler SPDisplaysDataType` 출력(GPU 이름, Metal 버전, VRAM), 호스트 CPU / 메모리 / Windows 버전;
2. `host-tail.log` 또는 `qemu-launch.log` 전체;
3. `rgfx.logarchive` 또는 `rgfx-client.log`;
4. 재현 절차: 부팅부터 실패까지의 모든 명령, 가능한 한 가장 작은 장면으로 축소(장면이 작을수록 진단이 빠름).

이 네 가지가 있으면 대부분 한 번에 찾습니다. 로그가 없으면 시행착오뿐이고, 그것이 모두에게 가장 느린 길입니다.
