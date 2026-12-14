Languages: [中文](metal4.md) · [English](metal4.en.md) · [日本語](metal4.ja.md) · **한국어** · [Deutsch](metal4.de.md) · [Español](metal4.es.md) · [Français](metal4.fr.md)

# 이 장치에서의 Metal 4

게스트는 이제 `Metal Support: Metal 4`를 보고하고, Geekbench 6의 Metal 계산 항목도 돈다. 상류 장치는 `MTLGPUFamilyMetal4`(5002)와 그 `MTL4` API 전체에 "미지원"으로 답하기 때문에 Metal 자체의 지원 행은 Metal 3만 표시된다. 이걸 켜는 데는 세 군데 수정이 들었고, 각각 소스에 되돌리는 방법이 주석으로 적혀 있다.

## 1. 호스트의 패밀리 표

`crates/reims-vgpu/src/graphics/device_info.rs`의 `lane()`:

```rust
// METAL4-HOST-EXPERIMENT (revert: restore Some(false)): the host answers YES for Metal 4,
// so the guest's bundle reports "Metal Support: Metal 4" without any guest-side patch.
identity.families[at(MTL_GPU_FAMILY_METAL4)] = Some(true);
```

`MTL_GPU_FAMILY_METAL4`는 5002이고 상수는 `lane()` 세 줄 위에 정의되어 있다. 이는 게스트가 장치를 만들 때 읽는 device-info blob이다. 게스트가 "이 장치가 어떤 패밀리를 지원한다고 주장하는지"를 호스트에 묻고, 여기서 바꾸는 것은 호스트의 대답이다.

## 2. 게스트의 `supportsFamily:`

`guest/bundle/src/RgfxMetalDevice.mm`의 `-supportsFamily:`:

```objc
// METAL4-EXPERIMENT (revert: delete this block): report MTLGPUFamilyMetal4 (5002) as
// supported so the guest's "Metal Support" line reads Metal 4. ...
if (static_cast<int64_t>(gpuFamily) == 5002) {
    return YES;
}
```

다른 패밀리는 모두 호스트의 대답을 그대로 통과시킨다.

## 3. Metal 4 객체 자체

`guest/bundle/src/RgfxMetalDevice+Unsupported.mm`은 이 장치가 이미 가진 wire 프로토콜 위에 `MTL4` 클래스를 구현한다. 목적은 "먼저 Metal 4를 요청하고 그다음 실제로 쓰는" 클라이언트가 nil 대신 동작하는 객체를 받게 하는 것이다:

| Metal 4 클래스 | 무엇 위에 올라가는가 |
| --- | --- |
| `RgfxMTL4Allocator` | 커맨드 할당자. 클래식 command buffer의 메모리 위에 올라간다 |
| `RgfxMTL4CommandBuffer` | 클래식 `MTLCommandBuffer`(`-rgfxClassicBuffer`)에 기록하고, 그것이 제출한다(`-rgfxSubmit`) |
| `RgfxMTL4Queue` | 그 buffer들을 구동하는 큐 |
| `RgfxMTL4ArgumentTable` | Metal 4 바인딩을 "이름"으로 보관한다 — GPU 주소 하나, 리소스 ID 하나 — 인코더가 이름을 wire에서 실제로 바인딩된 객체로 되돌린다 |
| `RgfxMTL4ComputeEncoder` | 클래식 compute 인코더(`RgfxEncoder`의 op 스트림)를 구동한다 |
| `RgfxMTL4RenderEncoder` | Metal 4 pass 서술자의 어태치먼트로 pass를 만들고 클래식 render 인코더에 넘겨 실행한다 |

번들이 여전히 거부하는 부분은 `metal4Refusal()`을 거친다 — `MTLDeviceErrorDomain`, 코드 1(`MTLDeviceErrorNotSupported`), 문구 "Device does not support Metal 4.":

- 레이트레이싱 구축 인코더(`accelerationStructureCommandEncoder`; 생성 진입점과 `MTLAccelerationStructure` 객체 클래스는 구현됨)
- 함수 포인터
- 레이아웃 객체 형태의 인자 버퍼(`kArgumentLayouts`)

**주석을 읽을 때 주의.** `RgfxMetalDevice.mm`의 그 주석은 Metal 4 멤버가 "아직 번들 안의 스텁(nil 또는 NSError, 로그는 한 번만)"이라고 적고 있다. 그러나 바로 옆 다른 파일이 이미 클래식 인코더 위에 진짜 적응층을 구현했다. **코드를 기준으로 보라. 그 주석은 더 이전에 쓰인 것이다.** Metal 4에 문제가 생기면 볼 곳은 위의 적응층이지, nil을 돌려주는 스텁이 아니다.

어느 클래스가 진짜 구현이고, 어느 진입점이 직접 nil을 돌려주며, 어느 것이 받기만 하고 아무것도 하지 않는지, 그리고 각각 왜 안 되는지(선상에 커맨드가 없는지, 호스트에 백엔드가 없는지, Apple의 사설 객체만 가진 의미론인지)는 [metal4-unimplemented.md](metal4-unimplemented.md)에 있다.

## 적용된 것을 확인하는 법

게스트 안에서 실행:

```sh
system_profiler SPDisplaysDataType | grep -i "metal"
```

`Metal Support: Metal 4`이면 스위치가 살아 있다. 게스트의 Metal이 뜨면 Geekbench 6의 GPU 페이지 GPU API 목록에 `Metal`이 나온다. 이 컴퓨터가 Metal 4에서 낸 점수는 [benchmarks-windows/results.md](benchmarks-windows/results.md)에 있다.

## 되돌리는 법

위 두 군데 수정을 되돌리면 된다 — `Some(true)`를 `Some(false)`로, `5002`를 판정하는 블록을 삭제 — 그러면 장치는 상류의 대답으로 돌아간다: Metal 3, Metal 4 클래스도 원래의 거부로 복귀. Metal 4를 한 번도 요청하지 않는 클라이언트에게 `RgfxMetalDevice+Unsupported.mm`의 적응층은 그냥 유휴 상태다.

## 이것이 아닌 것

Apple의 드라이버를 패치하는 일도, 라이선스를 우회하는 일도 아니다. 장치는 가상이고 능력 질의는 호스트가 쥐고 있으며 게스트의 Metal 프레임워크는 그것을 믿는다. 변경은 장치 자신의 코드에 있고, 게스트 쪽 `MTL4` 클래스는 이 프로젝트 자신의 ObjC++다.
