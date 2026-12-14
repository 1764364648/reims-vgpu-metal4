# Metal 4 のスタブ：実際に実装したクラス、まだ空のもの、その理由

本書は三つの問いに答える。ゲストバンドル内の `MTL4` クラスのうち、どれが真の実装か、どの入口が即座に拒否するか、どれが「受け入れるが何もしない」か、そしてそれぞれが何で止まっているか。すべての結論はコードに対応する：`overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`（行番号はこの overlay のもの）。日本語版は中国語版（主版）と章・節・表・結論の単位で一対一に対応する。コードブロック、識別子、パス、行番号、実測出力は原文のまま保持する。

> **適用範囲（重要）**：本書のすべて——実装状態の判断、探針出力、性能数値、再現コマンド、結論——は、**著者自身が組み立てた一台の構成でのみ実測したもの**である：Windows ホスト＋x86_64 macOS ゲスト（QEMU + reims-vgpu）、ゲスト側 GPU は実測報告で `AMD - GeForce RTX 5060 Ti`、ドライバとバンドルは本文各項目の日付時点の版。**他のマシン、他の GPU、他のドライバ版、他のホスト／ゲスト基盤では、動作と同一結果のいずれも保証しない。** 本書は他者の環境を保証するものではない。自分の環境での実測を基準にしてください。

## 一、実際に実装した MTL4 クラス：古典六つ＋コンパイラ二つ（2026-12-15 再確認）

Metal 4 の `MTL4` オブジェクトのうち、まずこの六つの古典オブジェクトを実装した。12-14 の実機パッケージでコンパイラ二つを追加した結果、`~/r/guest/bundle/src` で `grep -c '@implementation RgfxMTL4'` は **8**、リポジトリの 12-08 `overlay/` では今も **6**。いずれも同じ古典的な線プロトコルの上で動作する：

| クラス | 実装するプロトコル | 実際に行うこと | 既知の制限 |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | 単なるトークン。確保はメモリを要さず、`allocatedSize` は 0、`reset` は何もしない | 線にアロケータ単位で回収できるメモリはない。メモリは実際には古典のコマンドバッファ由来 |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | `beginCommandBuffer…` のたびに、デバイス唯一の古典キューから `MTLCommandBuffer` を一つ取る。`renderCommandEncoderWithDescriptor:` と `computeCommandEncoder` は実際にエンコーダを作る。`endCommandBuffer` は記録のみ。送信時に `rgfxSubmit` が古典バッファを `commit`。デバッググループは素通し | Metal 4 の GPU 側依存解決はない。記録順が送信順 |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` は逐一 `rgfxSubmit` を呼ぶ。`signalEvent:value:` / `waitForEvent:value:` はこの op だけを載せた古典バッファで実装し、符号化順と一致させる | drawable なし、疎マッピングなし |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | スロットごとに四種の名前を記録：バッファの GPU アドレス、バッファの resource ID、テクスチャ ID、サンプラ ID | `setAddress:attributeStride:atIndex:` の stride は**記録する**（`_bufferStrides`。レンダーエンコーダは実際に `setVertexBuffer:offset:attributeStride:atIndex:` を送る）。表自体は束縛を生まない。束縛は `setArgumentTable:` で起きる |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | パイプライン設定、`setArgumentTable:` のスロット解決と束縛、スレッドグループメモリ、`dispatchThreadgroups:…`、`dispatchThreads:…`（スレッドをグループに切り上げ換算）、GPU アドレスによる間接 dispatch（バッファ＋オフセットに解決してから）、`endEncoding` | `setImageblockWidth:height:` は空操作。`dispatchThreadsWithIndirectBuffer:…` は符号化しない |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | `MTL4RenderPassDescriptor` 全体を古典パスに複製（アタッチメント、クリア値、load/store、サイズ、`visibilityResultBuffer` を含む）。`setArgumentTable:atStages:` は vertex/fragment/tile の三段に分解して古典のスロット毎呼び出しにする。`endEncoding` で終了 | 他のセレクタは `forwardingTargetForSelector:` で古典エンコーダに転送。転送できないものに独立実装はない |

誤読しやすい点：ファイル冒頭付近（471〜485 行あたり）のコメントは「Metal 4 のエンコーダはまだここにない、`renderCommandEncoderWithDescriptor:` と `computeCommandEncoder` は nil を返す」と書いているが、**これは以前の記述で古い**。現在は両入口とも実エンコーダを返す。

さらに二つの私有セレクタも接続済み：`newCommandQueue4` は通常の `MTL4CommandQueue` を返し、`newDevicePoolAliasedCommandAllocator` は通常のアロケータを返す（このアロケータは元々メモリを要さないので、別名化は別名化しないのと同じ）。

## 二、直接拒否する入口：nil を返し、エラーか unsupported ログを伴う

> **2026-12-14 再確認（ゲストの実機ソース `~/r/guest/bundle/src`、223 ファイル、最新 12-14 に基づく）**：本節のうち 8 行はもはや「拒否」ではない。実機パッケージに実装クラスと実装本体があり、以下の各行に「**12-14 実装済み**」とファイル・行を記す。リポジトリの `overlay/guest/bundle/src` は 12-08 時点の 18 ファイルのスナップショットで、拒否版のまま——これが本節の誤りの根因であり、実装が後退したのではない。カウンタ系は「オブジェクトとストレージは実在し、サンプル値は `MTLCounterErrorValue`（0xFF…）/ 0 で埋める」：入口は nil を返さないが、数値は依然として実際の GPU カウンタではない。この二点は分けて述べる。

### コンパイラとパイプラインデータ

| 入口 | 返すもの | エラー領域／コード | 理由 |
| --- | --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **12-14 実装済み**：`RgfxMTL4Compiler`（非 nil） | なし（もはやエラーではない） | 旧記述「実装クラスも線上のコンパイルコマンドもない」は 12-08 スナップショットに基づく。実機 `Unsupported.mm:262` は `[[RgfxMTL4Compiler alloc] initWithDevice:label:]` を返す。同ファイルの `@implementation`（1589 行）は `MTL4LibraryDescriptor` をデバイスの古典 `newLibraryWithSource:options:error:` に転送し、`RgfxMTL4CompilerTask`（1904 行）が完了ハンドラ形式を担う。`pipelineDataSetSerializer` は依然 nil（線上にデータセット直列化は確かにない）。`newDynamicLibrary:` はコンパイラ上で「Dynamic libraries have no creator on this device」と明示的に答える |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1（`MTLDeviceErrorNotSupported`）、"Device does not support Metal 4." | アーカイブ／展開の経路がない。nil を含むどの URL も拒否 |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | ログ | パイプライン集合の直列化に線上のコマンドはない |
| `newPipelineLibraryWithFilePath:error:` | nil | ログ | パイプラインライブラリのファイル形式は Apple 私有 |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 で `MTLBinaryArchiveDomain` 2 "At least one option must be set."、それ以外は unsupported | Metal 4 のバイナリライブラリ入口は依然拒否。**ただし古典の `MTLBinaryArchive` 経路は生きている**：`newBinaryArchiveWithDescriptor:` は実際に構築（`RgfxMetalDevice+Pipelines.mm:1218`）、`RgfxBinaryArchive` は完全な add（compute/render/tile/mesh の各 pipeline functions、function、library）と `serializeToURL:error:`（親ディレクトリ検証、`rgfxWriteArchiveFile` で梱包、`RgfxWriteFileWhole` で原子的に書き込み。`RgfxBinaryArchive.mm:666` 以降と `RgfxBinaryArchiveFile.cpp`）を持つ。旧記述「バイナリライブラリにはコンパイル成果の直列化が必要で線上にない」は Metal 4 についてのみ成立 |

### カウンタとタイムスタンプ

| 入口 | 返すもの | 理由 |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **12-14 実装済み**：`RgfxCounterHeap`、非 nil（descriptor が nil または `count==0` のときだけ nil） | 実機パッケージに `RgfxCounterHeap.mm` がある：driver 所有の `count * 8B` 共有バッファ、エントリ初期値 0（「誰も書いていないエントリは invalidate 済みの resolve 値 0 に等しい」）、`resolveCounterRange:` と `invalidateCounterRange:` は実際に動作。旧記述「Metal 4 counter heap コマンドが線上にない」は GPU 側でエントリを書くコマンドがないことを指し、入口自体は拒否しない |
| `newCounterSampleBufferWithDescriptor:error:` | **12-14 実装済み**：`RgfxCounterSampleBuffer`、非 nil | `RgfxMetalDevice+Resources.mm:640` が実際に構築。`RgfxCounterSampleBuffer.mm` は `counterSet.counters`（空集合も 1 と数える）から stride を求め、Shared `MTLBuffer` を作り、`memset(0xFF)` する——どのサンプルも `MTLCounterErrorValue` として読める（実カウントではない）。descriptor が nil か `sampleCount==0` のときだけ `MTLCounterErrorDomain`/`Invalid` |
| `resolveCounters:withRange:` | **実際に resolve**：`resolveCounterRange:` に転送（Shared のみ数値、Private や範囲外は nil） | 旧記述「nil」はソースと矛盾：`Resources.mm:663` は `[buffer resolveCounterRange:range]` を返す |
| `writeTimestampIntoHeap:atIndex:` | **黙って何も書かない**、しかも**ログも出さない** | `Unsupported.mm:674` は空本体。コメントに「このレーンはタイムスタンプ照会を運ばないのでエントリは 0 のまま」とある |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **実際に実装**：`MTL4BufferRange` の GPU アドレスを `RgfxAddressIndex` でバッファに戻し、古典バッファでコピーを発行 | 旧記述「unsupported を記録」はソースと矛盾：`Unsupported.mm:682` は真の実装 |

### レイトレーシング：生成、束縛、構築、インスタンス、ヒープ、圧縮サイズ、同一バッファの blit→build まで通った

この領域は分けて語る必要がある。ホスト側は以前から完成している。ゲスト側のオブジェクトクラス、生成入口、構築エンコーダはすべて実装済みで、実機の macOS ゲスト内でヒットを出している（`HIT_DISTANCE: 1.000`）。**本書前半の「構築エンコーダがまだ nil を返す」は古い。本節と巻末の「実装の実況」を優先する。** 2026-12-12 の二回目の実機実測は前版が挙げた別の四項目（インスタンス構築、ヒープ上生成、アプリ自身のバッファ上の AS、圧縮サイズの書き戻し）も覆した：実機に実際にインストールされたドライバパッケージで再実行すると四つとも通る（証拠は後述「二回目の実機実測」）。同日、「同一コマンドバッファ内で blit が先に頂点を書き、その後の build が読めない」という意味論の欠落も修復した：`mtas_stream` / `stream2` / `stream3` はすべて `-1.000` から `1.000` になり、`mtas_query` と `mtas_inst` は後退しない。「残る欠落は相交関数表だけ」というこの一文は **2026-12-15 の再確認で作廃**：表はパイプライン状態側で通し（エントリ、レンダー五段と compute エンコーダの束縛、レンダーが可視表スロットを読むところまで実機 PASS）、今も通らないのは 8.16（一度の dispatch で複数表それぞれ別の intersector 引数）と、device 級 `newIntersectionFunctionTableWithDescriptor:` が nil を返すことだけ。詳細は第九節。

**実装済みの部分（すべて我々が追加したもので、上流にはない）：**

| 層 | 何をするか | 検証方法 |
| --- | --- | --- |
| ホスト Vulkan バックエンド | 新規 `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`（105,071 バイト、2,041 行）：`make`、`build_triangles`、`build_instances`、`copy_to`（compact 形式を含む）、`sizes_for_triangles`、`gpu_address`、`destroy`、最終的に `VkAccelerationStructureKHR` | 上流 `rt_platform/` は 7 ファイルのみで、**acceleration.rs はない** |
| プラットフォームオブジェクト | `core/platform/device.rs` の `new_acceleration_structure`、build、copy の三口；`rt_platform.rs` に `type AccelerationStructure = acceleration::Acceleration`、`pub mod acceleration` | 上流には両ファイルにこれらのメンバーがない |
| 線プロトコル | **六コマンド**：`RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`（0x21f）、`_BUILD`（0x220）、`_COPY`（0x221）、`_BUILD_INSTANCES`（0x222）、`_BUILD_BOXES`（0x223）、`_BUILD_CURVES`（0x224）。定義は `overlay/crates/reims-vgpu-graphics/src/wire.rs:1687-1707`（前版は最初の四つだけ書いていた） | 上流 `wire.rs` では `ACCELERATION_STRUCTURE` は 1 回だけ登場し、コマンド数は 0 |
| ホスト復号 | `crates/reims-vgpu/src/graphics/decode/mod.rs` の**六分支**（行番号は 2026-12-15 に overlay スナップショットで再確認）：CREATE（5494）、BUILD（5513）、COPY（5635）、BUILD_INSTANCES（5653）、BUILD_BOXES（5725）、BUILD_CURVES（5787）、オブジェクト ID でライフサイクル管理（`ObjHandle::AccelerationStructure`） | 上流デコーダにはこれらコマンドの**分支が一つもない** |
| ゲスト束縛 | compute の `setAccelerationStructure:atBufferIndex:`（op 8224）と render の vertex/fragment/tile/object/mesh 五段（op 4191）を**「空実装」から真の符号化に変更**（`computeSetAccelerationStructure` / `renderSetAccelerationStructure`） | 上流では `if (as != nil) RGFX_UNSUPPORTED("ray tracing")` で 1 バイトも送らない |
| C ヘッダ | `include/reims_graphics_wire.h` にこの六 op（0x21f-0x224）と束縛 op を反映 | 上流にはない |

**2026-12-12 に追加し、実機ゲスト内でコンパイルまで通した部分：**

| 層 | 何をしたか | ファイル |
| --- | --- | --- |
| ゲスト `MTLAccelerationStructure` オブジェクトクラス | 新規 `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>`；ファクトリ `+accelerationStructureWithSize:type:device:serializer:`；`size` は生成時サイズ、`gpuAddress` は 0（ストレージはホストが置き、線の create はアドレスを運ばない）、`allocatedSize` = size、`storageMode` / `resourceOptions` は Private、`hazardTrackingMode` は Tracked、`cpuCacheMode` は DefaultCache；`dealloc` は `rgfxRetireThen:nullptr` を通り、他リソースと同じ退役経路 | `RgfxAccelerationStructure.h` / `.mm`（新規） |
| デバイス生成入口 | 四つの真の生成：`newAccelerationStructureWithSize:`、`…WithSize:resourceIndex:`、`…WithDescriptor:`、`…WithSize:withDescriptor:`；後三者は bottom/top level を descriptor の `type` から取る（取れなければ bottom level=1）。リポジトリのスナップショットでは `…WithBuffer:offset:` の二つが nil（当時の理由：create に buffer フィールドがなく、「アプリ自身のバッファの上に載る」オブジェクトを返すのは嘘になる）；**実機パッケージは両方を実装済みで、実測 `OVER_BUFFER_BUILD_STATUS: 4` / `OVER_BUFFER_HIT: 1.000`**（後述「二回目の実機実測」） | `RgfxMetalDevice+AccelerationStructure.mm`（新規） |
| 線コマンド | `RgfxSerializer::createAccelerationStructure(size, ty)`：`obj_id` を確保し、`RgfxOpAccelerationStructureCreate{as_obj_id,size,ty}` を詰め、`RGFX_CMD_ACCELERATION_STRUCTURE_CREATE`（0x21f）を Post；`size==0` は空を返す | `RgfxSerializer.hpp` / `.cpp` |
| サイズ照会 | `accelerationStructureSizesWithDescriptor:` は三角形数で見積もる：構造 160 B/三角形＋開始ページ 4096 B、scratch 224 B/三角形、いずれも 4 KiB 丸め；`heapAccelerationStructureSizeAndAlignWithSize:` / `…WithDescriptor:` も同法、整列 4096。**これは過大見積り**で、ホストがこのサイズで確保する `VK_BUFFER` が必ず足りるようにするため | `RgfxMetalDevice+Queries.mm` |
| 拒否表 | `RgfxMetalDevice+Unsupported.mm` から六つの生成セレクタと `accelerationStructureSizesWithDescriptor:` の拒否を削除し、`newIntersectionFunctionTableWithDescriptor:` だけを残す（2026-12-15 に実機パッケージで再確認：この行は今も 314 行目で `RGFX_UNSUPPORTED(kRayTracing); return nil;`。表はパイプライン状態の上で作る必要がある） | `RgfxMetalDevice+Unsupported.mm` |

**コンパイル検証（ゲスト内でコンパイルし、Windows 上でのファイル編集だけではない）：**

- 環境：`hhh@hhhdeiMac`、Darwin 25.6.0 / macOS 26.7.3、`xcrun clang++` は `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk` を使う。
- `cd /tmp/R5/guest/bundle && make bundle` → 終了コード 0、`grep -c "error:"` = 0、生成物 `build/reims-graphics.bundle` 2,350,536 バイト。
- 新しいオブジェクトファイルが実際に入っている：`build/obj/x86_64/shell/RgfxAccelerationStructure.o`（20,584 B）、`RgfxMetalDevice+AccelerationStructure.o`（5,616 B）。
- 生成物シンボル：`nm -gU` に `_OBJC_CLASS_$_RgfxAccelerationStructure`、`_OBJC_METACLASS_$_RgfxAccelerationStructure`、`__ZN14RgfxSerializer27createAccelerationStructureEyj`；`strings` にクラス名と五つの `newAccelerationStructureWithSize…` セレクタ。
- 初回唯一のエラーは `RgfxAccelerationStructure.mm` が `rgfxLogFirst` を使い `RgfxLogOnce.hpp` を include していなかったこと。include 追加後 0 エラー。

**実行時検証（実機、新ドライバをシステムのロードパスに設置してから実行）：**

テスト `mtas_create.m`（`MTLCreateSystemDefaultDevice()` → 構造生成 → サイズ照会 → エンコーダ照会）、第二回生成物（2,355,288 バイト、00:48）を
`/System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics`
（`/Library/GPUBundles/reims-graphics.bundle` がここを指す）に置いて実行した結果：

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
終了コード=0
```

三つの結論：生成は実際に成立した（ゲスト側はホストが拒否するか状態が OK でなければ nil を返すので、ここで `NON_NIL` は CREATE が線を渡り終えホストが OK を返したことを意味する）；1000 三角形で 167,936 / 229,376 バイトと見積られ、160 B・224 B の見積りと 4 KiB ページ整列に整合；当時エンコーダセレクタは存在し nil を返した（下の第 2 項で後の真のオブジェクト化を述べる）。

この実機実行が暴露し修復した問題（すべて実装の一部）：

1. サイズ見積りが当初 descriptor 自身の `triangleCount` だけを読み、`MTLPrimitiveAccelerationStructureDescriptor`（ジオメトリが `geometryDescriptors` 配列）では 0 になり、1000 三角形でも 4096 バイトしか報告しなかった——過小確保になる。現在は `geometryDescriptors` を合計し、インスタンス descriptor は `instanceCount` で数える（各インスタンスを 1 単位、過大見積り）。
2. `accelerationStructureCommandEncoder` / `…WithDescriptor:` は当時ドライバに実装がなく、アプリが呼ぶと `unrecognized selector` でクラッシュした。まず両セレクタを追加（nil を返す）、**その後真のエンコーダに実装**：`RgfxAccelerationStructureCommandEncoder`（`RgfxCommandObjects.mm` 1869–2118 行、250 行）が `buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:`、`copyAccelerationStructure:toAccelerationStructure:`、二つの `refitAccelerationStructure:` 重載（全体構築として）、`copyAndCompactAccelerationStructure:toAccelerationStructure:`（copy として）、`endEncoding` を実装；実機で `ASC_ENCODER: NON_NIL`、`BUILD_STATUS: 4`、`HIT_DISTANCE: 1.000`。**両セレクタはもう nil を返さない。旧記述「依然 RGFX_UNSUPPORTED」は古い。**

**まだ未完了の部分：**

| 欠落 | 現状 | どこで止まるか |
| --- | --- | --- |
| BUILD / COPY をコマンドストリームに移す | ゲストは依然として制御リングの即時メッセージを使う（`RgfxSerializer.cpp` 1110 行 `m_control.tryPost(RGFX_CMD_ACCELERATION_STRUCTURE_BUILD …)`、`wire.rs` に `RGFX_OP_*ACCEL*` なし）。**2026-12-12 にホスト側の遅延フラッシュで意味論を補った**：フラッシュ点を当該バッファの `finish_command_buffer` の後に移し、頂点はデバイス側コピーを読む。同一バッファ blit→build は `-1.000` から `1.000` に | 意味論は等価、送信が一回増えるだけ。Metal の符号化順に完全整合させるにはプロトコル層の op 族が要り、最適化項目 |
| 相交関数表 | **2026-12-12 追加**：パイプライン状態の生成入口（compute 1 + render 5 stage 全部）、`RgfxIntersectionFunctionTable` クラス、opaque triangle 入口、五レンダー段と compute エンコーダの束縛をすべて実装、実機プローブ `RESULT: PASS`（「八」参照） | この二件（カスタム intersector の box/curve と、レンダーシェーダが可視表スロットを読む件）はその後 8.9 / 8.13 / 8.15 で收口し、実機プローブ済み。今も開いているのは 8.16（一度の dispatch で複数表それぞれ別の intersector 引数）だけ |
| ヒープ上 AS 生成 | スナップショットでは `RgfxHeap.mm` に 5 箇所の拒否（679/685/692/699/707 行）；**実機パッケージは実装済み**：`HEAP_SIZE: 4160`、`HEAP_AS_DESCRIPTOR: NON_NIL`、`HEAP_BUILD_STATUS: 4` | スナップショットが実機パッケージに追いついていない。実機パッケージ対応ソースを復元するか、スナップショットに CREATE のヒープ id＋オフセットを足す |
| インスタンス構築のゲスト側 | スナップショットの本体は `geometryDescriptors.firstObject` のみを取り `vertexBuffer` を要求し、instance descriptor は即 `return`；**実機パッケージは実装済み**：`TOP_SIZE: 4608`、`TOP_STATUS: 4`、`HIT_DISTANCE: 1.000` | 同「スナップショットがバイナリに遅れる」。overlay に新規追加した instance 分支は実機実装と異なり、未検証の実験コード |
| アプリ自身のバッファ上の AS | スナップショットでは二変体が nil（`RgfxMetalDevice+AccelerationStructure.mm` 73/79 行）；**実機パッケージは実装済み**：セレクタあり、`NON_NIL`、構築後 `HIT 1.000` | 同上 |
| 圧縮サイズ書き戻し | スナップショットでは二重載が `RGFX_UNSUPPORTED`；**実機パッケージは実装済み**：`COMPACTED_STATUS: 4`、`COMPACTED_SIZE: 65536` | 同上 |

**なぜ現在のエンコーダは使えるが意味論は厳密でないか：**

ホストは CREATE / BUILD / COPY / BUILD_INSTANCES を**制御リング上の即時メッセージ**として扱う（`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` = 0x220、`decode/mod.rs` 5513 行で受信時に実行）。一方、古典コマンドバッファ内の blit / compute は GPU 順の op。このずれは 2026-12-12 にホスト側で補った：構築は受信時に一旦保留（`PendingBuild` / `deferred_builds`）し、その後続のコマンドバッファが `finish_command_buffer` に達した後にフラッシュ実行する。頂点はデバイス側コピーを優先（ゲストのマッピングは GPU 書き込み後に書き戻されない。CPU が自分で埋めたものだけが非ゼロ）。これで同一バッファ blit→build の `STREAM_HIT_DISTANCE` が `-1.000` から `1.000`、`stream2` / `stream3` も正になり、`query` / `inst` は後退しない。Metal の符号化順に厳密整合させるには BUILD をコマンドストリーム op にする必要がある（ゲスト `RgfxEncoder` append → ホスト `decode` op 分支）が、それは最適化項目であって欠落ではない。

一言で：**生成、束縛、三角形構築、レイ照会、インスタンス構築、ヒープ上生成、自身バッファ上生成、圧縮サイズ書き戻し、同一バッファ blit→build は実機ドライバパッケージで通っており、実機 `HIT_DISTANCE: 1.000`（TLAS 経由のインスタンスヒットを含む）。**

### 関数ポインタとバイナリ関数

- `functionHandleWithBinaryFunction:` → nil。線上の古典 function handle コマンド（0x236）はある。欠けているのは `MTL4BinaryFunction` オブジェクト自体で、コンパイルも直列化もなく、ハンドルが指す先がない。

### 動的ライブラリ：二つは真の実装、四つは拒否

本節は当初「すべて nil、線上にこの層はない」と書かれていたがソースと矛盾し、2026-12-12 の照合で次のように改めた：

| 入口 | 実際 | 根拠 |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **真の実装**：`MTLLibrary.type == MTLLibraryTypeDynamic` を要求し、`RgfxDynamicLibrary` + `createDynamicLibrary` を通り、ホストが OK を返して初めてオブジェクトを返す。非 dynamic は `MTLBinaryArchiveDomain` 5（x86 Mac で測った同じ文言） | `RgfxMetalDevice+Pipelines.mm:680`；`RgfxSerializer.cpp:1530`；`wire.rs:1478` の `RGFX_CMD_DYNAMIC_LIBRARY_CREATE = 0x239` |
| `newDynamicLibraryWithURL:error:` | **真の実装**：ファイル内の `.metallib` を読み、x86 Mac の答え方でエラーを返す（nil URL、読めないファイル、AIR スライス欠落、型が dynamic でない） | 同ファイル 725 行以降 |
| `newDynamicLibrary:computeDescriptor:error:`、`newDynamicLibraryWithDescriptor:error:`、`newDynamicLibraryFromURL:error:`、`newDynamicLibraryWithURL:options:error:` | 依然 nil、`MTLDynamicLibraryDomain` / `MTLDynamicLibraryErrorUnsupported` | `RgfxMetalDevice+Unsupported.mm:303–334` |

使えるかどうかはホスト次第でもある：能力ビット `RGFX_FEATURE_DYNAMIC_LIBRARIES` が立っていなければ `setCarriesDynamicLibraries(false)` により前者二つも unsupported を返す（`RgfxMetalDevice.mm:1356`）。正確には「プロトコルとゲスト側は両方ある。ホストがこの能力を報告すれば通る」。

### 引数レイアウトオブジェクト

`newArgumentEncoderWithLayout:`、`newIndirectArgumentEncoderWithLayout:`、`newIndirectArgumentBufferLayoutWithStructType:` → nil。本プロジェクトの引数はホストが記述子レイアウトから構築し（`RgfxArgumentEncoder`）、Apple のレイアウトオブジェクトモデルを一切使わない。ゲスト側にレイアウトオブジェクトを作っても、線上に落ちる意味論がない。

### リソース、疎、その他

| 入口 | 返すもの | 理由 |
| --- | --- | --- |
| `newTensorWithDescriptor:error:`（二重載） | nil + `MTLTensorDomain` / `InternalError` | 線に tensor コマンドがなく、ホストにもバックエンドがない |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | デバイスは疎ヒープを作らず、placement sparse の落ち先がない |
| `newSharedTextureWithHandle:withResourceIndex:` | **12-14 実装済み**：`newSharedTextureWithHandle:` に転送し、真の共有テクスチャを返す | 旧記述「nil、リソース ID はデバイスが決める」はソースと矛盾：`RgfxMetalDevice+Resources.mm:354/378`。コメントに「共有ハンドルは製造プロセスが与えた id で命名され、開いた側はその id を保ち、呼び出し元の resourceIndex を強制しない」とある |
| `newTextureViewPoolWithDescriptor:error:` | **12-14 実装済み**：`RgfxTextureViewPool`（非 nil） | 旧記述「ビュープールは線上にない」はソースと矛盾：入口 `Unsupported.mm:299`、`@implementation` 1440 行。中身は `resourceViewCount` 個のスロット配列で、`setTextureView:atIndex:` は実際にビューを作り（`newTextureViewWithPixelFormat:` など）、`rgfxStore:atIndex:` はビューを引数表の名前表に登録し `gpuResourceID` を返す |
| `newLateEvalEvent` / `newPerformanceStateAssertion:error:` / `newProfileWithExecutionSize:` | nil | 線上に対応概念がない |
| `newRenderPipelineStateWithTileDescriptor:…`（同期・非同期） | エラーコールバック付き | 線に tile パイプライン生成がない。tile レンダリングは render pass 上で部分的にのみ可能 |
| `newLogStateWithDescriptor:error:` | エラー `MTLLogStateErrorDomain` / `Invalid` | シェーダログ状態は線上にもホスト実行環境にもない |
| `MTL4CommandBuffer.machineLearningCommandEncoder` | nil | Metal 4 の ML エンコーダ：線上の `MACHINE_LEARNING` コマンドは 0 |
| `MTL4Queue` の `signalDrawable:` / `waitForDrawable:` | unsupported を記録 | 呈示は依然として古典 drawable。Metal 4 キューに呈示意味論はない |
| `MTL4Queue` の `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` | unsupported を記録 | 疎ページマッピングの線コマンドがない |

## 三、受け入れるが降格するもの、および以前 no-op と誤記された二つの実装

これらはエラーを出さないが、実際には一部しか行わない。呼び出し元は全効果があったと誤解しやすい：

| 入口 | 実際 |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **12-14 以降 stride を捨てない**：アドレスと stride の両方を `_bufferStrides` に記録し、レンダーエンコーダはスロット消費時に実際に `setVertexBuffer:offset:attributeStride:atIndex:` を送る（`RgfxMetalDevice+Unsupported.mm:987–995` 記録、`:1364` 使用）。旧記述「stride を捨てる」は 12-08 スナップショットの挙動 |
| `renderCommandEncoderWithDescriptor:options:` | エンコーダは実際に作られ（options なし版へ転送）、options は捨てる。Metal 4 の並列／中断分割は古典線上に存在しない（`Unsupported.mm:550`） |
| `MTL4CommandBuffer.useResidencySet:` / `useResidencySets:count:`、`MTL4Queue` の add/remove residency | ゲスト側は**実際に追跡**：`RgfxResidencySet` 実装（`RgfxResidencySet.mm:57`）、`RGFX_RESIDENCY_SETS_ON_X86 = 1`（`RgfxResidencySet.h:62`）、NSCountedSet で使用回数、送信順で allocations、送信時に IOSurface を命名。線上に residency コマンドを送らないのは、ホストがこれらの割り当てを生成から解放まで常駐させており、意味論が既に成立しているため |

**以前の草稿が誤っていた二つの実装（no-op ではない）：**

- `setImageblockWidth:height:` は三クラスで挙動が異なる（12-14 再確認後に書き直し。以前の段落は三つを混同していた）：**古典 `RgfxComputeCommandEncoder` は実際に符号化**（`RgfxCommandObjects.mm:6144` → `_enc->computeSetImageblockWidth(width, height)` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → ホスト `ComputeCmd::SetImageblockWidth` → Vulkan `e.set_imageblock_size(width, height)`、`rt_platform/compute.rs:363`）；**ICB の `RgfxIndirectComputeCommand` も実際に符号化**（`RgfxIndirectCommandBuffer.mm:1120`）；**`RgfxMTL4ComputeEncoder` は依然空実装**（`RgfxMetalDevice+Unsupported.mm:1152` は `(void)width; (void)height;`）。したがって第一節の「MTL4 エンコーダは空操作」は正しく、これを誤りと判断したのは以前の草稿の側。
- `MTL4CommandBuffer` の `pushDebugGroup:` / `popDebugGroup`：古典バッファへ素通しで、元々実際に有効（以前の草稿もそう書いており、維持）。

Metal 4 下でアプリの挙動が妙なら、まずこの表を見る。この「受け入れるが降格」の経路を通っている可能性がある。

## 四、なぜできないか：五つの根因

1. **線上に対応パッケージがない。** カウンタ、ML、drawable、tensor、パイプライン集合、ビュープール——`wire.rs` でコマンド名を検索しても一つも出ない（ビュープールのオブジェクト自体は実装済みで、線コマンドだけがない）。op を一つ足すのは一行ではなく、ゲストエンコーダ、ホスト復号、Vulkan バックエンド、C ヘッダを同時に変える必要がある。
2. **ホスト側に対応バックエンドがない。** パッケージを組んでも実行するものがない：tile パイプライン、疎ヒープ、ML 推論はいずれも既存実装がない。
3. **Metal 4 の一部意味論は Apple の私有オブジェクトの上にある。** `MTL4Compiler`、`MTL4Archive`、`MTL4BinaryFunction`、レイアウトオブジェクト——挙動は Apple のドライバ内で定義され、バンドルは等価物しか作れない。等価物は新しい線コマンドを要するか、Apple のバイナリ形式を知り得ない。
4. **古典線プロトコルとの構造的衝突。** Metal 4 は「表で束縛、スレッドでスケジュール、キューで送信」、古典線は「スロット毎束縛、グループ毎スケジュール、単一キュー」。対応できるものは対応済み（表→スロット毎、スレッド→グループ、commit→古典 commit）。対応できないもの（間接 threads-per-grid、並列レンダーエンコーダ options）は符号化しないだけで、偽装はしない。
5. **あと一環だけのものもある。** レイトレーシングがそれで、2026-12-12 に二環進めた：ホスト Vulkan バックエンド（`rt_platform/acceleration.rs`、105,071 バイト）、六つの線コマンド、ホスト復号、ゲスト束縛、ゲスト `MTLAccelerationStructure` オブジェクトクラスと四つの生成入口、**そして構築エンコーダ（`RgfxAccelerationStructureCommandEncoder`、実際に BUILD/COPY を送り、実機 `HIT_DISTANCE: 1.000`）**まで完了。インスタンス構築、ヒープ上生成、圧縮サイズ書き戻しも実機パッケージで通る（後述「二回目の実機実測」）。残る環はもう相交関数表ではない（パイプライン状態側で通し、実機 `RESULT: PASS`）。今も開いているのは 8.16 だけ。加えて BUILD を制御リング即時メッセージからコマンドストリーム op へ移す最適化項目が残る。

## 五、続けるには何が足りないか

| 足したい能力 | 触る場所 | 難点 |
| --- | --- | --- |
| Metal 4 レイトレーシング | 構築エンコーダは既に使え、インスタンス構築、ヒープ上生成、自身バッファ上生成、圧縮サイズ書き戻しも実機パッケージで通る。残るは二つ：① BUILD / COPY を制御リング即時メッセージからコマンドストリーム op へ（ゲスト `RgfxEncoder` append、ホスト `decode` の op 分支）；② 相交関数表（ホスト側に呼び出し可能な表と SBT マッピングが必要） | 順序：同一バッファで頂点を埋める blit は build より先に実行される必要があるため、最終的には受信即実行ではなくコマンドストリーム op でなければならない（現在はホストの遅延フラッシュで等価にしている）。相交表は binary function / function handle の連鎖が先に必要 |
| Metal 4 コンパイラ／パイプライン集合 | 新 op：パイプライン記述子 → バイナリ、および集合の直列化 | ホスト側にもう一本コンパイル経路を開くことに等しく、既存の古典パイプラインコンパイルと統合するか並置するかになる |
| カウンタ／タイムスタンプ（`MTL4CounterHeap`） | GPU タイムスタンプ照会 op の追加＋ホスト `vkCmdWriteTimestamp` 経路 | 時間領域の換算、resolve のバッファレイアウト |
| ML エンコーダ | 新しい op 族とバックエンド一式 | 現在完全に空白で、再利用できる基盤がない |
| 疎／placement sparse | ホスト疎ヒープ＋ページマッピングコマンド | QEMU デバイスのメモリモデルが「未マップページ」を表現できる必要がある |
| Metal 4 キューの drawable | present 意味論の op | 古典 drawable の呈示経路と統一する必要がある。さもないと二系統のタイミングになる |

## 六、自分で再確認する方法

```sh
# これらのクラスは実際にファイルにある
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# これらの入口は拒否
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# 線上にその種のコマンドがあるか
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs

# レイトレーシング：ゲストのオブジェクトクラスと生成入口があるか（あれば実装済み）
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp

# レイトレーシング：構築エンコーダは真のオブジェクトか（拒否ではない）
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm

# レイトレーシング：まだ真に拒否している点（これが欠落）
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

検索で出なければ、その能力は線上に確かに存在しない。出るのに拒否されていれば「未完成」であり、第五節の表がどの層で欠けているかを示す。

## レイトレーススタブの実装実況（2026-12-12 更新）

以下の結論はすべて本機の macOS ゲストでの実機実行に由来し、コンパイル成功からの推測ではない。

### 実装済みで実行証拠がある

| 項目 | 状態 | 証拠 |
|---|---|---|
| `newAccelerationStructureWithSize:` など四つの生成入口 | 真のオブジェクト | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | 真のエンコーダオブジェクト（以前は nil） | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` を実際に送る | `BUILD_STATUS: 4`（Completed） |
| ホスト `build_triangles` の頂点來源 | ゲストの Shared バッファに対応 Vulkan バッファがないため、CPU バイト直書きに変更 | `HIT_DISTANCE: 1.000` |
| compute カーネルが `acceleration_structure<>` でレイ照会 | 真のヒット | `TRACE_STATUS: 4`、`HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:toAccelerationStructure:` | COPY メッセージを実際に送る（wire `0x221`） | 通る |
| `refit` / `copyAndCompact` | 全体構築として／copy として | 意味論は等価、最適ではない |

ヒット判定：レイ origin=(0.2,0.2,1.0)、方向 (0,0,-1)、三角形 (0,0,0)-(1,0,0)-(0,1,0)、幾何距離ちょうど 1.0、実測 `1.000`。

### 未実装とその理由

| 項目 | 理由 |
|---|---|
| ~~`newIntersectionFunctionTableWithDescriptor:`~~ | **2026-12-12 追加**：可視表の語彙を借り（`FUNCTION_TABLE_CREATE` の `_pad` を 1 にして kind とする）、opaque triangle 項目は予約語を書き、束縛は `FUNCTION_TABLE_SET` を再利用。device 級入口は依然 nil（パイプライン状態がなくハンドルを埋められない）、パイプライン級の六つはすべて通る |
| ~~同一コマンドバッファで「先に blit で頂点、後に構築」~~ | **2026-12-12 修復**：構築を当該バッファ送信後まで遅延し、頂点はデバイス側コピーを読む。`mtas_stream` / `stream2` / `stream3` すべて `1.000`。次節参照 |

### 2026-12-12 二回目の実機実測：四つの「欠落」は実は実装済み

前版はヒープ上生成、自身バッファ上生成、インスタンス構築、圧縮サイズ書き戻しをすべて欠落として挙げたが、それはソーススナップショットに基づく結論だった。実機に実際にインストールされたドライバパッケージ（2,477,744 B、`Contents/MacOS/reims-graphics`）でゲスト内再実行すると四つとも通る：

| 項目 | 実測出力 | 結論 |
|---|---|---|
| インスタンス（トップ）構築と走査 | `TOP_SIZE: 4608`、`TOP_STATUS: 4`、`HIT_DISTANCE: 1.000`、`INSTANCE_PROVEN` | 真の実装：TLAS が構築でき、`intersector<triangle_data, instancing>` 経由のレイがインスタンス内三角形に距離ちょうど 1.0 でヒット |
| アプリ自身のバッファ上生成（`newAccelerationStructureWithBuffer:offset:`） | セレクタあり、`NON_NIL`、構築 `OVER_BUFFER_BUILD_STATUS: 4`、`OVER_BUFFER_HIT: 1.000` | 真の実装：構造は実際にアプリのバッファ上にあり、構築もヒットもできる |
| 圧縮サイズ書き戻し（`writeCompactedAccelerationStructureSize:toBuffer:offset:`） | `COMPACTED_STATUS: 4`、`COMPACTED_SIZE: 65536` | 真の実装：構築後にサイズを対象バッファへ書き、値は構造が占めるページサイズ |
| ヒープ上生成（`MTLHeap newAccelerationStructureWithDescriptor:`） | `HEAP_SIZE_SELECTOR: YES`、`HEAP_SIZE: 4160`、`HEAP_AS_DESCRIPTOR: NON_NIL`、`HEAP_BUILD_STATUS: 4` | 真の実装：ヒープがサイズを報告し、構造を渡し、構築できる |

再現コマンド（ゲスト内、テストソースは各行の括弧）：

```sh
# インスタンス：mtas_inst.m（BLAS 三角形 + 1 インスタンスの TLAS + インスタンス走査）
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_inst mtas_inst.m && ./mtas_inst

# 自身バッファ／圧縮サイズ：mtas_gaps.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps mtas_gaps.m && ./mtas_gaps

# 自身バッファ構築後のヒット：mtas_gaps2.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps2 mtas_gaps2.m && ./mtas_gaps2

# ヒープ：mtas_heap.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_heap mtas_heap.m && ./mtas_heap
```

### 元の欠落：同一バッファで先に blit、後に構築（2026-12-12 修復）

元の判断は「構築は制御リング即時メッセージなので、同一コマンドバッファ内で blit→構築の順序は信用できない」だった。実測で順序が根因であることを確認し、**頂点バイトの來源の問題ではない**：ホスト側 A/B（`REIMS_BUILD_NO_CPU_BYTES`、構築がゲスト CPU マッピングに一切触れない）でも結論は変わらず、三角形回帰も壊れなかった。

真の連鎖は二つ同時に誤っていた：

- **実行位置が早すぎる**：BUILD は制御リングメッセージで、ホストは受信すると即座に使い捨てコマンドバッファを submit して fence を待つ。頂点を書く blit はまだゲストのコマンドバッファ内にあり、`commit` まで送信されない。構築は常に blit より先に走り、構造には何も入らない。
- **頂点を誤った場所から読む**：ゲストのバッファの CPU マッピングは**GPU 側から書き戻されない**ため、構築がどれだけ遅く走ってもマッピングは初期の全ゼロ。デバイス側コピーは構築が十分遅ければ正しい。

修正（`graphics.rs` + `decode/mod.rs` + `rt_platform/acceleration.rs`）：

1. 遅延構築のフラッシュ点を「次のコマンドバッファが**始まる前**」から「当該バッファの `finish_command_buffer` の**後**」へ移す。つまりバッファがキューに送信された後。構築のコピーが先行バッファの blit バイトを読める。
2. 構築入力はデバイス側コピーを優先。ゲストマッピングに実際にデータがある（CPU が埋めた、全ゼロでない）ときだけ CPU バイトを直接使う。これで「CPU が頂点を埋める」経路と「GPU が blit で埋める」経路の両方が正しくなり、インスタンス経路も後退しない。
3. コピー後バリアの `dst_access_mask` に `SHADER_READ` を追加（仕様は構築入力バッファと `ACCELERATION_STRUCTURE_BUILD` + `SHADER_READ` の同期を要求）。CPU 直書き経路には `HOST → ACCELERATION_STRUCTURE_BUILD` の `HOST_WRITE` バリアを追加。

修正後の実機実測（同一 exe、2026-12-12）：

| プローブ | 修正前 | 修正後 |
| --- | --- | --- |
| `mtas_stream`（同一バッファ blit→build） | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2`（blit を別送信してから構築） | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3`（空バッファを一つ挟む） | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4`（CPU 頂点＋遅延構築） | `1.000` | `1.000` |
| `mtas_stream5`（CPU 頂点＋無関係な blit） | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | 後退なし |

ホストログも一致：修正前 `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`（全ゼロ）、修正後 `written=false [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`（まさにその三角形）。

関連する残る欠落は相交関数表のみ。構築は依然として遅延フラッシュで実装され、ゲストコマンドストリームの op ではない。意味論は等価で送信が一回増える。将来 BUILD をコマンドストリームに入れればこの二つの遅延ロジックは削除できる。

### 注意：ソーススナップショットはバイナリより遅れている

リポジトリ `overlay/guest` のゲストソースは 12-08 スナップショットで、インスタンス分支、ヒープ、自身バッファ、圧縮サイズは確かに含まれない（だから前版は欠落とした）。このスナップショットからドライバを再構築（`make -j6 bundle`）して実測すると逆に後退する：`HIT_DISTANCE: -1.000`、三角形に当たらない。元のパッケージに戻すと即 `1.000` に復帰。したがって：

- 実機能力は**バイナリパッケージ**を基準とし、本書は実測に基づいて書く；
- スナップショットに新規追加したインスタンス分支（`RgfxSerializer::buildAccelerationStructureInstances` + エンコーダ分支）は**未検証の実験コード**で、実機実装と異なり、検証済み能力として扱えない；
- この不一致を根本的に解消するには、実機パッケージ対応のゲストソースを復元して overlay に統合する必要がある。古いスナップショットにパッチを重ねるのではだめ。

## 七、スタブ監査（2026-12-12）：各スタブを「本当に通るか」で一つずつ照合

方法：`overlay/guest/bundle/src/*.mm` の `RGFX_UNSUPPORTED` / `return nil;` をすべて拾い（約 270 箇所）、拒否メッセージで 48 類にまとめ、各类をホスト `wire.rs` のコマンド、`decode/` の分支、`reims-vgpu-vulkan` のバックエンド実装、実機プローブと照合する。結論は四種類で、二種類ではない：

| 類別 | 例 | 判断 |
| --- | --- | --- |
| ① 本当にない | tensor、Metal 4 counter heap、ML エンコーダ、sparse/placement sparse、GPU 側 loop/conditional、tile パイプライン、パイプライン集合、動的ライブラリの四つ、depth bounds と color attachment mapping（線上に op すらない） | 線上に確かにゼロコマンド、ホストにもバックエンドなし。スタブは正しい |
| ② 既に通っており、ゲスト側のある入口だけが拒否 | 可視関数表：ホスト `RGFX_FEATURE_FUNCTION_POINTERS` が立ち（実機 `SUPPORTS_FNPTR: 1`）、`FUNCTION_HANDLE_CREATE`(0x236) / `FUNCTION_TABLE_CREATE`(0x237) / `FUNCTION_TABLE_SET`(0x238) の三コマンド＋ホスト `decode::function_table`＋Vulkan `RtFunctionTable` がすべてあり、ゲストの compute パイプラインの `+tableOfPipeline:`（`RgfxFunctionTable.mm`）も表を作れる | 「ホストにない」のではない。**レンダー段のセッタ群も今は拒否しない**：`RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308` の五つすべてが `newVisibleFunctionTableWithDescriptor:stage:`（1559 行）へ転送し、本パイプライン＋stage で実際に表を作る（8.1 で実装済み）。以前の「レンダー段のセッタはまだ拒否」は 12-08 の古い記述 |
| ③ スナップショットが実機パッケージに遅れる | インスタンス構築、ヒープ上生成、自身バッファ上生成、圧縮サイズ書き戻し、相交関数表以外の AS 入口 | 実機パッケージで全通（「二回目の実機実測」参照）。リポジトリのスナップショットではまだスタブ |
| ④ 条件付きスタブで欠落ではない | `residency sets` の 10 箇所すべてが `#if RgfxMakesResidencySets` 内、`kNoMeshes` の 27 箇所は「このエンコーダに mesh パイプラインがない」ガード、`function pointers, where the host makes none` は `supportsFunctionPointers` が決める | プラットフォーム分支／前置検査。未実装として補うべきではない |

監査中に見つけ修復した**偽の欠落**が一つ：ゲストの `supportsRaytracing` が常に NO を答えていた——ホスト `rt_platform/answers.rs` が `Some(false)` に固定していたのに、加速構造はずっと通っていた。実機実測（修正前）：

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_FNPTR: 1
SUPPORTS_RAYTRACING: 0        <- 偽の欠落：構造は構築できヒットもするのに、能力ビットが「ない」と言う
DEVICE_INTERSECTION: NIL      <- device 級入口は依然 nil（Metal の表はパイプライン状態から作る）。パイプライン級は通っている
```

device 級の `newIntersectionFunctionTableWithDescriptor:` は nil のまま：パイプライン状態がなく、その stage のハンドルを埋められない。device 級可視表入口と同じ理由。真の表作成入口はパイプライン状態上のもので、2026-12-12 にすべて通った（巻末「八、相交関数表とレンダー可視表」）。

修正は二箇所、どちらか一方だけでは効かない：

1. `rt_platform/answers.rs`：`Facts` に `raytracing` を追加し、値は RT のデバイス生成後に `VK_KHR_acceleration_structure` が実際に有効か（`device.extensions()` に含まれる場合のみ）、`identity` の `supports_raytracing` は固定 `Some(false)` からそれに従うようにし、単体テストを追加。
2. `graphics/device_info.rs` の `lane()`：そこは `supports_raytracing`（および `supportsRaytracingFromRender`、`primitiveMotionBlur` など）を**再び `Some(false)` に強制していた**——旧実験段階の保守的記述。第一の修正後も効かなかったのはここのため。修正前はホストログに真と偽の二行が出る：

```
REIMS_RT: acceleration_structure_enabled true        <- プラットフォームは正しく計算
REIMS_IDENTITY: flags […, 0, 0, 0, 1, 0, 0, 0, 0]     <- 第 13 位（supportsRaytracing）が lane() で 0 に戻る
```

強制 false リストから `supports_raytracing` を外すと：

```
REIMS_IDENTITY: flags […, 0, 1, 1, 0, 0, 0, 0]        <- 第 13 位 1、第 14 位（関数ポインタ）1
ゲストプローブ: SUPPORTS_RAYTRACING: 1
```

`supportsRaytracingFromRender` は false のまま：フラグメントからのレイはまだ実測していなかった（**その後反転：2026-12-13 のフラグメントプローブ `fragrt.m` PASS 後に `true`、8.12 参照**）。回帰：`mtas_stream` / `mtas_query` / `mtas_inst` は修正後も `1.000` / `HIT_PRIMITIVE: 0` / `INSTANCE_PROVEN` で後退なし。これはスタブ追加より重要：アプリは通常まず `supportsRaytracing` を問い、NO ならラスタ経路へ直行し、レイトレーシング実装の出番がなくなる。

関数ポインタの行も明示する：`newVisibleFunctionTableWithDescriptor:` が **device** 上で nil を返すのは Metal 自身の非推奨入口に従ったもので（表はパイプラインが作る）、ホストの欠落ではない。真に表を作れるのは `MTLComputePipelineState` 上のもので、それは実装済み。

実機で相交関数表は补齐済み（2026-12-12、巻末「八」）：パイプライン状態の生成入口、語彙、opaque triangle 入口、五レンダー段と compute エンコーダの束縛がすべてあり、実機プローブ `RESULT: PASS`。依然できないのは箱／曲線用のカスタム intersector（`setFunction` は三角形許容語しか埋められず、翻訳層は box/curve 相交を `not_implemented` のまま）と、レンダーシェーダが可視関数表を**読む**スロット（翻訳層は `DrawInput { cause: Slot }` を報告）。二つの境界は「八」に実測証拠付きで書いた。

## 八、相交関数表とレンダー可視表：补齐後の実測（2026-12-12）

これまでの節は「相交関数表」を残る真の欠落として記録した。本節は补齐後の実況。結論を先に：**相交関数表のオブジェクト、語彙、opaque triangle 入口、五レンダー段と compute エンコーダの束縛はすべて通じ、実機プローブ PASS**。レンダー段の可視表も作成、ハンドル充填、束縛、送信ができる。依然できないのは二つだけで、いずれも vendored 翻訳層にあり、ゲストスタブではない：カスタム intersector（box/curve）と「レンダーシェーダが可視表スロットを読む」件。

### 8.1 何を変えたか

ゲスト側（実機パッケージソース `~/r/guest/bundle/src`）：

| ファイル | 変更 |
| --- | --- |
| `RgfxFunctionTable.h/.mm` | 新規 `RgfxIntersectionFunctionTable`（`MTLIntersectionFunctionTable` を実装）：`+tableOfPipeline:stage:count:device:serializer:`、`setFunction:atIndex:`、`setFunctions:withRange:`、`setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` とその range 形式；`gpuResourceID` / `allocatedSize` / `resourceOptions` は create 応答から充填。`setBuffer:offset:atIndex:` と `setBuffers:` はログ一回だけで外へ送らない（ホストに相交関数引数の経路がない） |
| `RgfxSerializer.hpp/.cpp` | `createIntersectionFunctionTable`（同じ `FUNCTION_TABLE_CREATE` で `_pad` を 1 にして kind とする）、`setFunctionTableEntriesOpaque`（項目 id を `0xFFFF…FFFF`、すなわち「ハンドルのない id」） |
| `RgfxComputePipelineState.mm` | `newIntersectionFunctionTableWithDescriptor:` を `RGFX_UNSUPPORTED("ray tracing")` から真の表作成（stage 0）へ |
| `RgfxRenderPipelineState.mm` | 五つの `newXxxIntersectionFunctionTableWithDescriptor:` と `newIntersectionFunctionTableWithDescriptor:stage:` を、device への転送／nil 返却から本パイプライン＋対応 stage での表作成へ；五つの `xxxFunctionHandleWithFunction:` を空実装から `functionHandleWithFunction:stage:` への転送へ；五つの `newVisibleFunctionTableFromXxxStageWithDescriptor:` を device への転送（device は常に nil）から本パイプラインの stage 版への転送へ |
| `RgfxCommandObjects.mm` | compute エンコーダ 2 条＋各 5 レンダー段 2 条（単一と range）の `setIntersectionFunctionTable(s)` を空実装から実際に `computeSetVisibleFunctionTable(s)` / `renderSetVisibleFunctionTable(s)` を送るよう変更：相交表と可視表の語彙と束縛意味論は完全に同一 |

ホスト側：

| ファイル | 変更 |
| --- | --- |
| `crates/reims-vgpu-graphics/src/wire.rs` | `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX` を追加し、opaque triangle 項目でありハンドルではないとコメント |
| `crates/reims-vgpu/src/graphics/decode/function_table.rs` | `function_table_set` を「一メッセージ一 `set_functions`」から同 kind の run 分割へ：ハンドル run は `set_functions`、opaque run は `set_opaque_triangles`、range は逐段進める |
| `crates/reims-vgpu-vulkan/src/core/platform/function_table.rs` | trait に `set_opaque_triangles(range)` を追加、ドキュメントに「予約語、三角形候補はそのまま受け入れる」と明記 |
| `crates/reims-vgpu-vulkan/src/rt_platform/function_table.rs` | 実装：`range.location` が 32 ビットを超える場合は `u32::MAX` とみなし、範囲外は rt の拒否として計数（`RtRefusal`） |
| `crates/reims-vgpu-vulkan/src/core/testkit/impls/function_table.rs` | Fake 実装：項目を `set` から `opaque` 集合へ移し、範囲外は設定しない |
| `vendor/metal2vulkan/crates/metal2vulkan-runtime/src/function_table.rs` | `VisibleFunctionTable` に `set_opaque_triangle(index)` と `set_opaque_triangles(first, count)` を追加、`FunctionHandle::RESERVED_WORD` を書く（`bind/table.rs` の語レイアウトと一致） |

### 8.2 実機プローブ（実機パッケージ、exe 256,009,216 バイト）

相交関数表（`mtas_itable`、compute パイプライン 1 枚＋render fragment stage 1 枚、各 4 項目、opaque と nil を充填、buffer 0 に束縛して三角形を描画）：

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

レンダー段可視表（`mtas_vftbind`：`functionHandleWithFunction:stage:` でハンドル取得 → fragment 可視表作成 → `setFunction:atIndex:` → buffer 0 束縛 → 三角形描画）：

```
RENDER_PIPELINE: OK
FRAGMENT_HANDLE: OK
FRAGMENT_VISIBLE_TABLE: OK
TABLE_RID: 170983424
COMMIT: COMPLETED
RESULT: PASS (0 failures)
```

### 8.3 当時まだできなかった二つと証拠（第 2 項は 8.15 で修復済み）

1. **カスタム intersector（box/curve）**。表の語は書け束縛もできるが、翻訳層は box/curve 相交を依然 `Unsupported::not_implemented(Feature::IntersectionFunctionTable)`（`vendor/metal2vulkan/.../lower/raytracing/mod.rs` の `intersection_candidates` と `select_table`）：受け入れられるのは「各読者が intersect 呼び出しで、この表だけを読む」形状のみ。現在表現できるのは Metal 契約の「三角形候補はそのまま受け入れる」半分で、box/curve のカスタム intersector はバックエンドがその feature を作るまで待つ。
2. **レンダーシェーダが可視表スロットを読む件**。表作成、ハンドル、束縛、送信はすべて通る（前節 PASS）が、表を実際に入力として読むフラグメントシェーダは翻訳層にパイプラインを拒否される：

```
RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }
newRenderPipelineStateWithDescriptor:error:: metal2vulkan-runtime refused it
  (a render pipeline state with DrawInput { cause: Slot } is not built)
```

同じプローブでシェーダから表パラメータを外し束縛だけ残すと `RENDER_PIPELINE: OK`、`COMMIT: COMPLETED`。境界は明確：**レンダー段の表オブジェクトと束縛は実装済み、表を読む件は翻訳層のレンダー入力スロットで止まる**。

*（2026-12-14 再確認：この項は**既に修復済み**、8.15 参照——ランタイムがレンダー入力を建てるとき `kind == BufferKind::Buffer` の通常バッファだけを受け入れるのをやめ、三種の BufferKind すべてを読み取り専用バッファとして記述子に入れる。上の段落とエラー原文は履歴として残し、「レンダーで表を読めない」と判断しないこと。）*

相交関数引数（`setBuffer:offset:atIndex:`）はゲスト側でログ一回だけ、外へは送らない：ホストに相交関数引数の経路がなく、送っても拒否される。書いておく方が偽装より良い。

### 8.4 カスタム intersector の AIR フロントエンド（2026-12-12 夜、コミット `71a19d3`）

変更前、相交関数を含む MSL は AIR にすら入らなかった：`metal2vulkan-air` の復号がメタデータ最初の段で壁に当たり、`air.intersection` が `abi/module.rs` の既知キー表にない。

```
DECODE ERR: InvalidInput(InputError { kind: Abi(UnknownKey),
  at: Metadata { entry: Some("air.intersection"), arg: None, key: None }, saw: None })
```

現在は通る：`air.intersection` を `Named::Intersection` と認識し、項目ごとに関数、候補型（`air.bounding_box` / `air.triangle` / `air.curve` タグで判定）、引数個数を読み、`AirAbi::intersection_functions` に詰め、シンボル名でライブラリ関数項目として登録（`EntrySource::Intersection` は `FunctionSource::Visible` を通る）。実機 AIR で照合：

```
box_isect.air  -> DECODE OK: entries=0 structs=0 visible=0 isect=1
                  isect func=Some("box_isect") kind=BoundingBox params=5
k_noop.air     -> DECODE OK: entries=1
```

`params=5` はちょうど `origin / direction / min_distance / max_distance / primitive_id` で WWDC20 の展開式と一致し、追加の束縛バッファはない。相交関数は名前も持つ（復号時にシンボルから取る）。入口 `Entry` には `intersector: 表項目語 → 関数` が増え、ディスパッチ実装が直接使う。lowering で別表を作る必要はない。

**これは「復号できる、登録できる」までで、まだヒットしない。** ランタイムディスパッチは一行も書かれておらず、挙動は 8.3 と完全に同じ。ドキュメントの口径は不変。実際に走らせるには三つ必要：

1. `lower/raytracing/emit.rs` の `traverse()` で AABB 候補（型 1）は現在そのまま飛ばす。候補ボックスを取り、相交関数を呼び、受け入れたら `OpRayQueryGenerateIntersectionKHR(t)` を発行するよう変更する。
2. 相交関数の呼び出しは canon 層で合成する必要がある——`intersect()` は intrinsic で AIR に表項目への間接呼び出しはなく、`devirt` の「間接呼び出しを書き換える」路は空。`link.rs` の `Candidate { word, def }` と `LinkedName.handle` が「表項目語 → インポート済み関数」を用意済みで、欠けるのはブロック、呼び出し、戻り値選択の生成。
3. 相交関数が追加バッファを読む（`setBuffer:offset:atIndex:`）件はゲスト側がまだ外へ送らず、ホストにも経路がない。

これが現在の欠落の正確な形：**「AIR フロントエンドに相交関数が全くない」のではなく「フロントエンドはある、ディスパッチがない」**。AIR の來源も記す：ゲストに `metal` コマンドラインコンパイラはなく、`MTLBinaryArchive` の直列化は 102 B の空檔しか出さない。使えるのは同層の私有 SPI `-bitcodeData`（プローブ二行：protocol 宣言、次に `[(id<SPIProbe>)fn bitcodeData]`）。

### 8.5 相交関数シグネチャを復号、ディスパッチの残範囲が狭まる（2026-12-12 深夜、コミット `6ebc59b`）

ディスパッチが相交関数を呼ぶには、まずシグネチャを知る必要がある。Apple のバウンディングボックス署名は固定五項・固定順で、結果は `accept_intersection` と `distance` を持つ構造体。これはもう「文書にそう書いてある」ではなく、コードで取れるデータ：`abi::IntersectionFunction::layout()` が kind と引数個数から `Vec<IntersectionParam>`（`Origin / Direction / MinDistance / MaxDistance / PrimitiveId`）と `IntersectionResult { accept, distance }` を返し、三角形、曲線、引数が五つ未満のものは一律 `None`（これらは拒否を続ける。誤った引数で呼べない）。実機照合で `box_isect.air` は `params=5`、`layout=Some(...Origin, Direction, MinDistance, MaxDistance, PrimitiveId...)`、単体テスト 3 本通過。

ついでに前版の一文を訂正：**SPIR-V 側には「二つ目の関数を編む」経路が実際にあり**、ないのではない。`spirv/builder/module.rs:984` の `kept_routine(ret)` は「lowering が一度定義し複数箇所から呼ぶ」関数用（現在 texel／サンプリング emulation が使っている）、`function.rs:339` の `param(ty)` は引数を追加、`ops/memory.rs:191` の `call(func, args)` は `OpFunctionCall` を発行できる。したがって「同モジュールに五引数・`{accept, distance}` 返却の関数を置き、`traverse` から呼ぶ」は builder 層では通る。

真に残るのは一件だけで、範囲は前より狭い：**相交関数自身の AIR body をその routine に編む**。現在 `lower/emit.rs:1645` の `emit_module` は `e.module.func(e.func)`（入口の body）だけを取り、`EmitCx::for_new_function`（`emit.rs:288`）は「同じ body のラッパー関数、同 entry 同 plan」で別の AIR 関数体に差し替えられない。`Entry`（`canon/mod.rs:234`）も一つの入口関数のために整套の canonicalization（`ep`、`cfg`、`dom`、`structs`…）を産出し、二部目はない。そこでディスパッチ実装の最小切開は：**canon が非入口関数に対しても lower 可能な単位を産出できるようにし**、lowering が `kept_routine` で編み、最後に `traverse` の AABB 分支と `GenerateIntersection` を接ぐ。これは依然コア層の変更で数行では済まないが、境界は明確で「できるか分からない」状態ではない。

### 8.6 署名を AIR から真に読む、`Stage::Intersection` を通す（2026-12-12）

8.5 の「`layout()` が kind と引数個数から五項を返す」は**推論**だった：個数は正しい、kind も正しい、順序は Apple 文書からの仮定。現在は**真に読む**：五つの引数 id と結果フィールドは `!air.intersection` ノードの子リストにある（結果リストが先：`air.accept_intersection`、`air.distance`；引数リストが後：`air.origin`、`air.direction`、`air.min_distance`、`air.max_distance`、`air.primitive_id`、各項に `air.arg_type_name`、`air.arg_name`、`air.arg_unused`）。これらは関数引数属性には**ない**——先に属性で読むと実測 `attrs=[]` で、前版の仮定にデータの裏付けはなかった。

修正：`abi/module.rs` の `intersection_signature()` がこのノードを辿り、`params_roles` と `result` を `IntersectionFunction` に記録；`layout()` は「先頭五 id がちょうど Apple の五つで順序一致」のときだけ `Some` を返し、並べ替え、欠項、タグなしは一律 `None`（拒否を続け、誤引数で呼ばない）。実測 `box_isect.air` は `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`、新規単体テスト 3 本（並べ替え拒否、タグなし拒否、四引数拒否）が逐条カバー。

同時に `Stage::Intersection` を ABI に本当に入れた：`metal2vulkan-air` 側の `stage_bit`（どの stage ビットにも属さず 0 を返す）と `max_total_threads`（`None`）の二箇所、`metal2vulkan` 側 5 箇所（反射拒否、`Payload` スロット拒否、`library::FunctionStage::Intersection`（変体は元々あり TYPE 6）、`memory::static_root::stage_of` を `Result` 返却に変え呼び出し側が拒否、`stage_io::plan` の stage 既定ブロック空実装）。コンパイル `EXIT=0`、全量 617 passed / 1 failed（唯一の失敗は `metal2vulkan-validation/.../engine` fixtures ディレクトリ欠落の旧ケースで本変更と無関係）。

**この段階は実行時挙動を変えない**：相交関数は依然 `lower/raytracing/mod.rs:1265` で一括拒否（`Feature::IntersectionFunctionTable`）、一行も偽装していない。単に「引数がどこから来るか、結果は何か、編める単位か」を推測から実測データに変えただけ。

### 8.7 ディスパッチの土台：相交関数は「同モジュールの二つ目の編める関数」になった（2026-12-12）

8.5/8.6 の残した一文は「`emit_module` は入口の body 一つだけを編む」。これを三手で解体した：

1. **canon 側**：`Entry::function_entry(func, ep)`（`canon/mod.rs:337` 付近）が同じモジュール、同じ structs/samplers/facts を使い、`func` 自身の body のためだけに `cfg`/`dom` を再計算し、独立単位として lower 可能な `Entry` ビューを返す。「モジュールはちょうど一つ定義関数を持つ」旧不変式には**触らない**——それは `Entry` 構築への制約でビューへの制約ではない。
2. **select 側**：`Plan` に `intersector: Option<Intersector>`（`intersector = def + 相交 EntryPoint + 自身の Plan`）。`select()` は入口計画の後、`e.intersector` が指す関数に再帰的に `select` を走らせ、二部目の `Plan` を `Box` に入れる。再帰は自転しない：`function_entry` がビューの `intersector` を `None` にする。
3. **emit 側**：`emit_module` は `declare()` の後、入口関数の前に `emit_intersection_function()` で二部目 body を SPIR-V 関数に構造化して `finish()` し、得た `FuncId` を `EmitCx::intersector` に保存。入口の `traverse` は以後ここから被呼関数を取る。被呼者を先に編み呼び出し者を後に編むことで builder の `UnfinishedFunction` 制限を回避し、`declare()` はモジュール級宣言（型、グローバル、共有ルーチン）で二関数が共有し重複宣言しない。

現状：`mtv-check.sh` EXIT=0、全量 air テスト 617 passed / 1 failed（唯一の失敗は validation fixtures 欠落の旧ケース）。**実行時挙動は依然一行も変わらない**：`lower/raytracing/mod.rs:1265` は従来通り一括拒否、`traverse` の AABB 分支は従来通り commit しないので、統合しても「サポートしているように見える」偽像は出ない。

残る三件、境界は具体的：

1. **相交関数の署名発行**。入口の `OpFunctionParameter` は現在束縛（buffer/texture/AS）だけを発行する。相交関数の五項は**値引数**（`vec3 origin`、`vec3 direction`、`float min_distance`、`float max_distance`、`uint primitive_id`）で、`{ bool accept, float distance }` を返す。`ParamRole::IntersectionArgument(_)` は lowering で `LowerFamily::RayTracing` だけに繋がれ、「関数引数として発行する」実装がないので補う必要がある。
2. **候補での呼び出し**。`traverse()` の AABB 分支は `OpRayQueryGetIntersectionPrimitiveIndexKHR(query, Candidate)` を `primitive_id` として取り、クエリ自身の `origin/direction/tmin/tmax` で `EmitCx::intersector` を呼び、`accept` が真なら `OpRayQueryGenerateIntersectionKHR(distance)` を発行して `Proceed`。
3. **拒否を外す**。`lower/raytracing/mod.rs:1265` の `refuse(Feature::IntersectionFunctionTable)` を「`plan.intersector` があれば通す」に変える。

検証結論を一つ加える（回り道を避けるため）：**AABB 候補の primitive id は取れる**。`SPV_KHR_ray_query` の `OpRayQueryGetIntersectionPrimitiveIndexKHR` への規定は一つだけで——`ProceedKHR` が true を返していないとき未定義——`GetIntersectionBarycentricsKHR` / `FrontFaceKHR` のように候補型が Triangle であることを追加要求しない。したがって「バウンディングボックス intersector の `primitive_id` を `Candidate` から取る」は Vulkan 側で合法で、この路は可能。「自家走査に内联するしかない」に変える必要はない。

### 8.8 残る三件をすべて完了：署名、候補での呼び出し、拒否撤去（2026-12-12）

8.7 の三件は同じ日にすべて着地した。一つずつ照合する：

1. **署名発行**（`lower/emit.rs` の `emit_intersection_function`）。相交関数は `mb.function(void)` ではなく真の署名で発行：`vec3 origin`、`vec3 direction`、`float min_distance`、`float max_distance`、`uint primitive_id` の五つの `OpFunctionParameter`、`{ bool accept, float distance }` の `OpTypeStruct` を返す。引数は AIR の `Value::Arg(0..4)` 順で `EmitCx` に `hold` され、関数体はこの五値を読む。呼び出し点の五オペランドと一対一。
2. **候補での呼び出し**（`lower/raytracing/emit.rs` の `traverse`）。ループ内で三角形 commit の後に一段追加：候補型がバウンディングボックス（`OpRayQueryGetIntersectionTypeKHR` == 1）のとき、`OpRayQueryGetIntersectionPrimitiveIndexKHR(Candidate)` を `primitive_id` とし、クエリ自身の `origin/direction/tmin/tmax` で相交関数を呼び、`composite_extract` で `accept` と `distance` を取り、`accept` が真なら `OpRayQueryGenerateIntersectionKHR(distance)` を発行し、従来通り `Proceed` で次の周へ。
3. **拒否撤去**（`lower/raytracing/mod.rs`）。表引数のガードを「相交候補があれば一括拒否」から「計画に呼べる相交関数（`cx.entry.intersector.is_some()`）がある、または非候補の表があれば通す」に変え、表を保持しつつ呼べる関数がない場合だけ拒否。

さらに**呼び出しゲート**を追加し、「表に別の関数が束縛されているのに自家 intersector を呼ぶ」のを防ぐ：`Intersector` に `word`（表項目がそれを選ぶ `FunctionHandle` 語）を持たせ、`EmitCx::intersector_word` で発行側へ運ぶ。バウンディングボックス分支はまず候補の `InstanceShaderBindingTableRecordOffset` で表項目語を読み、**この `word` と等しいときだけ呼ぶ**。空表、未束縛表、空項目、opaque triangle の予約語（1）、他関数の語は一律呼ばず、候補は三角形ルールに従う。これで「呼ぶか否か」は実行時の表内容が決め、コンパイル時に偽装しない。

新しい SPIR-V 面：`RayQueryInst::Generate { query, t }`（`OpRayQueryGenerateIntersectionKHR` = 4475）、`builder::ops::ray::ray_query_generate`、直列化値リストと `Write::Pointer` 分支；`spv.rs` で 4475 の `#[cfg(test)]` を外す（`Debug for Op` の対応 arm も同期して外す。さもないと非 test ビルドの match が非網羅）。

**本機検証**（本機に validation profiles がなく「実際に入口を編む」層には到達できないため、構造層まで）：

- `mtv-check.sh` EXIT=0（`cargo check -p metal2vulkan -p metal2vulkan-air` クリーン）。
- 全量 air テスト 619 本：617 passed / 1 failed / 1 ignored。唯一の失敗は `metal2vulkan-validation/fixtures` 欠落の旧ケース `container::tests::committed_air_fixtures_parse_and_link` で本変更と無関係。
- `metal2vulkan` の `engine_intersector` 三本は全通過だが、本機に profiles がないため**明示的に skip**、証拠として扱わない。

**「実際に呼ばれる」に何が足りないか**：今回は発行側と表項目ゲートが通った。実行時に読む語があるためには「表にこの `word` が実際に書かれている」必要がある——ゲストの `MTLIntersectionFunctionTable setFunction:atIndex:` は可視表の `FUNCTION_TABLE_CREATE` + `function_table_set` を通り、書くのは `FunctionHandle` の語。ホストの `RtFunctionTable` は `rt::VisibleFunctionTable` を包み、両鎖の語表口径は一致（`pipeline::table::FunctionHandle`）。次の段階は実機プローブ：ゲストで `[[intersection(bounding_box)]]` 付きカーネルを編み、`functionHandleWithFunction:` でその相交関数の handle を取り、`setFunction:atIndex:0` で相交表に束縛し、バウンディングボックスのみの加速構造に `intersect()` を打ち、ホストログと読み戻しが本当に `OpRayQueryGenerateIntersectionKHR` に到達するか見る。プローブが通るまで、この項目を「通った」と書かない。

### 8.9 第一項を収口：ボックス intersector は真の AABB プリミティブを通る（2026-12-13）

本節は一点だけ：**カスタム intersector（バウンディングボックス）は AABB プリミティブ自体を通り、双方向プローブが証拠。三角殻の代用ではない。**

**1）旧結論「AABB は BVH に入れられない」は撤回。** 検証層（`VK_LAYER_KHRONOS_validation`）を有効にして真の問題を発見：`VK_KHR_acceleration_structure` を有効にしたが必須の `VK_KHR_deferred_host_operations` を有効にしていなかった（VUID `01387`）。補うと AABB 構造は構築でき走査できる。プローブで `OUT_CANDIDATE_TYPE=1.0`（SPIR-V 候補列挙 AABB=1）は**箱候補が実際に BVH に入りシェーダから見えた**ことを示す。阻害点は構築ではなくシェーダの候補処理。

**2）真因は二箇所、いずれも候補提出経路。** AABB 候補に `OpRayQueryConfirmIntersectionKHR` を呼んでいた（これは三角候補にのみ合法、AABB 候補は `OpRayQueryGenerateIntersectionKHR(distance)` 必須）。`traverse()` は候補型で分派するよう変更：箱→intersector の `distance` で生成、三角（`REIMS_BOX_AS_HULLS` の殻）→従来通り confirm。さらにジオメトリスロットが `OPAQUE` とされ、不透明箱のヒットは走査自身が結了しシェーダに候補が届かなかった。既定を非不透明にし、箱のヒットは一律 intersector に渡す。`SkipAABBs` も「0 固定」から `geometry_cull` に従い実際に発行するよう変更。

**3）箱と三角を同一 BLAS に入れられない理由。** `VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792` は下層の各 geometry の `geometryType` 一致を要求し、混在は不合法（当該ラウンドの sizes 照会は不合法値で証拠にならない）。AABB 路線では箱が唯一のジオメトリ。

**4）既定路線、双方向プローブ（exe 256,324,608 バイト、ゲストバンドル 2,491,488 バイト、`REIMS_AABB_*` スイッチなし）。** 同一 MSL で intersector の `accept` 定数だけ `true`/`false` を差し替え：

- `-DSIDED=1`：`OUT_DISTANCE: 1.000000`、`OUT_PRIMITIVE_ID: 0.0`、`OUT_CANDIDATE_TYPE: 2.0`、`INTERSECTOR_RAN: OK`、`HIT_IS_BOUNDING_BOX: OK`、`RESULT: PASS`。
- `-DSIDED=0`：`OUT_DISTANCE: 0.000000`、`OUT_CANDIDATE_TYPE: 0.0`、`INTERSECTOR_REFUSAL_HONOURED: OK`、`RESULT: PASS`。
- 三角回帰（`tri.m`）：`D=2.0000 prim=0.0 kind=1.0 geom=0.0`、`TRIANGLE_HIT: OK`。

**5）この二組が自己証明でなく証拠である理由。** ヒット距離 `1.000000` は intersector 内に書いた定数 `distance = 1.0` で、箱表面の幾何距離ではない（箱は z∈[0,1]、レイは z=-2 から出発、表面は 2.0 か 3.0 を報告すべき）。距離は intersector の戻り値からしか来られず、候補で実際に呼ばれその答えがヒットとして提出されたことを意味する。`OUT_CANDIDATE_TYPE=2.0` は Metal の `intersection_type::bounding_box`、すなわち提出された交点型は箱で三角ではない。拒否側は同一ツリー、同一レイ、同一表で定数だけ差し替え、ヒットがゼロになる——結果は intersector の `accept` が決める。

**6）まだ欠けるもの（偽通の口径なし）。** 三角／曲線 intersector の署名建模（`abi::IntersectionFunction::layout()` は Triangle/Curve で依然 `None`）、相交関数自身のバッファ経路（ゲスト `setBuffer:offset:atIndex:` は依然ログのみ）、`supportsRaytracingFromRender` は依然 `false`、オブジェクト級表意味論——四項未了。殻経路は明示的フォールバックとして残す（`REIMS_BOX_AS_HULLS`）。その経路で `primitive_id` は「殻三角番号 → 箱番号」の `/12` 折り返し。

### 8.10 第二項を収口：相交関数の自身バッファ経路（2026-12-13）

一点だけ：**ゲスト `MTLIntersectionFunctionTable setBuffer:offset:atIndex:` が表に束縛したバッファは、intersector の `[[buffer(0)]]` から実際に読める。ログだけではない。**

**1）連鎖。** ゲスト `RgfxFunctionTable.mm::setBuffer:offset:atIndex:` → コマンド `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER`（578。元番号 772 は kext の准入ゲートに拒否され、513..751 に置かねばならない）→ kext `rgfxSubmitAdmitted` → ホスト `decode/function_table.rs::function_table_set_buffer` → 表オブジェクトが index で buffer/offset を記憶 → 翻訳器が intersector の自身バッファ引数に合成スロット 30 を割当（`INTERSECTOR_ARGUMENT_SLOT_BASE`、30 から小へ、必ず `< BUFFER_SLOTS=31`）→ dispatch 時に表の argument buffer をスロット 30 に束縛 → シェーダが `scale[0]` を読む。

**2）実際に阻んだ三箇所。** push 配置の合併（intersector のメモリ計画は `Stage::Intersection` を通り、`push::window` はこの段に `(0,0)` を返すため全フィールドが引数ブロックへ溢れ、「引数ブロックアドレス」を読むのに引数ブロックアドレスを先に読む自己参照再帰。intersector フィールドと kernel フィールドを一份の placement に合併し `ArgumentTableAddress` を濾過）。runtime が `Stage::Intersection` の placement を拒否（`metal2vulkan-runtime/src/pipeline.rs` の KernelInput 解析が kernel のみ認識。`Stage::Intersection` の placement と `SlotRef{stage:Intersection}` を受け入れるよう変更、`push_len`/`block_len` は kernel から）。表オブジェクトが argument buffer を保存しない（`rt_platform/function_table.rs` に `argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>` とアクセサを追加、`rt_platform/compute.rs` の `SetVisibleFunctionTable` / `SetVisibleFunctionTables` 両 arm で合成スロット 30 を束縛）。

**3）実機証拠（`boxbuf.m`、exe 257,727,488 バイト）。**

```
OUT_DISTANCE: 3.000000      ← intersector が読んだ distance は表束縛バッファの 3.0
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 2.0               ← Metal の bounding_box
OUT_ENCODER_SCALE: 7.0      ← encoder 自身の user buffer、スロット混線なし
INTERSECTOR_BUFFER_READ: OK
RESULT: PASS (0 failures)
```

`OUT_DISTANCE` は intersector が表束縛バッファから読んだ定数 3.0（箱面の幾何距離は 1.0/2.0）、`OUT_ENCODER_SCALE` は同時に 7.0 で、「表束縛のスロット」と「encoder 直接束縛のスロット」が二本の独立経路であることを示す。

**4）既知の境界。** 合成スロットは現在 index 0 のみ（`checked_sub` は index>0 を飛ばす）、ユーザが `[[buffer(30)]]` を書くと衝突し検出もない。両方をここに記し、無かったことにしない。

### 8.11 第三項を収口：三角 intersector の署名建模と実機呼び出し（2026-12-13）

一点だけ：**`[[intersection(triangle, triangle_data)]]` の相交関数が、署名建模、パイプライン選択、発行、各三角候補での真の呼び出しまで、全連鎖が実機で通る。**

**1）公式口径を先に確認（ユーザ要求「先に調べてから書く」）。** 三角 intersector の署名は `bool f(uint primitive_id [[primitive_id]], uint geometry_id [[geometry_id]], float2 barycentric [[barycentric_coord]], device X *bufs [[buffer(0)]])` で `bool`（受入／拒否）を返し、**distance 出力はない**——距離はクエリ自身が持つ。箱だけが `BoundingBoxResult { bool accept [[accept_intersection]]; float distance [[distance]] }`。`[[geometry_id]]` は省略可能（実測 AIR メタデータは `params=3, roles=[PrimitiveId, Barycentric]`）。付記：`opaque=YES` のジオメトリは Metal が**相交関数を飛ばし**直接ヒット扱い（`MTLAccelerationStructureGeometryDescriptor.opaque` 公式文書原文）。出典：WWDC20 10012、WWDC21 10149、Apple 文書 `opaque`、`MTLAccelerationStructureGeometryDescriptor`。

**2）ABI 建模（`metal2vulkan-air/src/abi`）。** `IntersectionParam` に `GeometryId`、`Barycentric` を追加；`IntersectionFunction::layout()` は kind で分派：BoundingBox は旧論理を維持；Triangle は **stated roles が `[PrimitiveId, GeometryId, Barycentric]` の厳密増加部分列**（`geometry_id` の飛ばしは許容）、`params >= stated.len()`、結果は `accept=true && distance=false` を要求、そうでなければ `None`。`abi/module.rs::intersection_signature` は `air.geometry_id`、`air.barycentric_coord` も解析。途中で実際の誤りを踏んだ：初版は「厳密前置」を要求し、実機で `layout=false`、plan が intersector を選ばず三角候補は `table_accepts` で直接 confirm——兜底形態（`INTERSECTOR_RAN: FAIL` / `OUT_ISECT_COUNT: 0`、ただし `TRIANGLE_HIT: OK`）。`RT isect plan:` 診断を足して実際の roles が `[PrimitiveId, Barycentric]` と分かり、部分列モデルに変えて `layout=true`、`chosen=true`。

**3）発行と呼び出し。** `lower/emit.rs::emit_intersection_function` は「5 引数＋1 fat pointer」の固定をやめ `i.ep.params` を走査：`IntersectionArgument` は役割で型を取る（Origin/Direction→`vec3<f32>`、Min/MaxDistance→`f32`、PrimitiveId/GeometryId→`u32`、Barycentric→`vec2<f32>`）、`IntersectorArgument` は自身引数個数を数え（各 `vec2<u32>` fat pointer）、戻り型は `i.result.distance` で `{bool,f32}` か `bool`。`lower/raytracing/emit.rs::traverse` は kind で分岐：三角 intersector は三角候補でのみ入り、`RayQueryGetIntersectionPrimitiveIndexKHR` / `GeometryIndex` / `Barycentrics`（`vec2<f32>`）を順に取り、`ids` 順で引数を組み末尾に fat pointer、呼び出し後は戻りの `bool` で `confirm` を決める。`lower/select.rs` の `Intersector` は `kind` / `result` を持ち、`EmitCx` が発行側と呼び出し側へ運ぶ。

**4）実機最後の二つの壁。** `Internal(InternalError { kind: Invariant, detail: "an acceleration structure without its role" })`：`lower/raytracing/mod.rs::select_param` が `ParamRole::IntersectionArgument` を処理していなかった（箱プローブでは偶々これらの引数が読まれず露見しなかった）。「クエリ値は呼び出し点から渡され、計画は束縛不要」を足してコンパイル通過。コンパイル通過後の `OUT_ISECT_COUNT: 0.0`：Vulkan 側の三角ジオメトリが `OPAQUE` 固定で、不透明候補は走査自身が結了しシェーダに渡らない。`rt_platform/acceleration.rs::triangles()` を非 opaque に（AABB は既にこの口径）、プローブも `opaque = NO` に。

**5）実機証拠（`triisect.m`、exe 257,674,240 バイト、ゲストバンドル 2,491,536 バイト）。** 三角 BLAS 一プリミティブ、`opaque=NO`；intersector 二引数 `bool tri_isect(uint prim [[primitive_id]], float2 bary [[barycentric_coord]], device float *ctl [[buffer(0)]])`、体内 `ctl[2]++`、`ctl[1]=prim`、`return bary.x >= ctl[0];`；kernel は `ctl[0]=2.0` にして trace 一回、さらに trace 一回。

```
OUT_DISTANCE: 2.000000
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 1.0               ← Metal の triangle
OUT_BARY_X: 0.250000 BARY_Y: 0.250000
OUT_ISECT_PRIM: 0.0
OUT_ISECT_COUNT: 2.0        ← intersector が実際に二回呼ばれた（二回の trace）
OUT_REJECT_DISTANCE: 0.000000 REJECT_TYPE: 0.0   ← bary.x >= 2.0 が偽、拒否が有効
TRIANGLE_HIT / TRIANGLE_DISTANCE / TRIANGLE_PRIMITIVE_ID / BARYCENTRICS_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_PRIMITIVE / INTERSECTOR_REFUSAL_HONOURED 全 OK
RESULT: PASS (0 failures)
```

ホストログは全連鎖に対応：`RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `RT plan … chosen=true` → `RT isect: merged=Some(f4)` → `RT isect: emitted` → `RT traverse: call=true table=true`。計数 2／拒否ゼロは intersector 自身の実行からしか来られない。

**6）まだ欠けるもの。** `IntersectionKind::Curve` は仍未建模（`layout()` は `None`、曲線ジオメトリと `geometry_type` が必要で、ゲスト側には曲線ジオメトリ記述子すらない）；`supportsRaytracingFromRender` は依然 `false`；オブジェクト級表意味論は未了。三项とも下の一覧に残る。

### 8.12 第四項を収口：レンダーパイプライン内のレイ（`supportsRaytracingFromRender` が真に true）（2026-12-13）

本項は：**フラグメントシェーダが render pass 内で自らレイを放ちヒットを読む**こと、そして `supportsRaytracingFromRender` が 0 から 1 になること——「フラグを開けて偽装」ではなく、先にプローブ証拠があってから答を変えた。

**1）能力を先に証明し、後でフラグを変える。** フラグメントプローブ `fragrt.m`：全画面三角で 1×1 ピクセルを描き、フラグメント関数 `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` が `intersector<triangle_data>` で三角 BLAS に `(0.25,0.25,-2)` から `+z` 向きのレイを打ち、ヒット距離をカラーアタッチメントに書き、blit で読み戻す。**フラグがまだ 0 の旧 exe** でも既に通っていた：

```
PIXEL: R=1 G=255 B=0 A=255      ← G=255 は三角ヒット、R=1 は距離 2/400 の 8 ビット丸め
FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED 全 OK
RESULT: PASS (0 failures)
```

つまりフラグメント側 `setFragmentAccelerationStructure:atBufferIndex:`（ゲスト `RgfxCommandObjects.mm:5796`）→ フラグメントシェーダの `[[buffer(0)]]` 構造 → 照会 → ヒット読み戻しの連鎖は元から通っており、止まっていたのは答えだけ。

**2）答えを変えたのは二箇所、いずれも「プラットフォームが答える通りに答える」。** `crates/reims-vgpu-vulkan/src/rt_platform/answers.rs`：`supports_raytracing_from_render` を `Some(false)` から `Some(facts.raytracing)` へ、`supports_raytracing` と同値であることを単体テストで断言。`crates/reims-vgpu/src/graphics/device_info.rs::lane()`：`supports_raytracing_from_render` を強制 off リストから外す（元コメントが「フラグメントレイが探測されたら開ける」と書いており、今それが済んだ）。残り四项（`primitive_motion_blur`、`function_pointers_from_render`、`render_dynamic_libraries`、`placement_sparse`）は `false` 強制のまま、触っていない。

**3）実機証拠（`fragrt.m`、exe 257,691,648 バイト、ゲストバンドル 2,491,536 バイト）。**

```
SUPPORTS_RAYTRACING: 1
SUPPORTS_RAYTRACING_FROM_RENDER: 1     ← 0 から 1
RENDER_PIPELINE: OK / RENDER_TEXTURE: OK / RENDER_TRACE: COMPLETED
PIXEL: R=1 G=255 B=0 A=255
FRAG_RAY_HIT: OK / FRAG_RAY_DISTANCE: OK / RENDER_PASS_COMPLETED: OK
RESULT: PASS (0 failures)
```

**4）ついでに真の回帰を修復。** フラグ変更後の回帰第一項で、五引数の箱 intersector（`[[intersection(bounding_box)]]` は origin/direction/min/max/primitive_id のみを受け、**自身バッファを宣言しない**）が第三項の後でコンパイルできず `newComputePipelineState…` が `Internal(Build)`。原因は `lower/raytracing/emit.rs::traverse` の呼び出し点が**無条件に**表の argument-slot fat pointer を六番目の引数として挿入していたこと（当該署名は五引数）。修法は `CandidateCall` / `EmitCx` に `intersector_own`（計画内 `ParamRole::IntersectorArgument` の個数）を持たせ、呼び出し点がその数だけ fat pointer を補い、0 なら一つも補わない。三角分支も個数で補うよう変更。

修復後の四プローブ全量回帰（同一 exe）：

```
boxone  -DSIDED=1  OUT_DISTANCE 1.000000 OUT_CANDIDATE_TYPE 2.0 INTERSECTOR_RAN OK   RESULT PASS
boxone  -DSIDED=0  OUT_DISTANCE 0.000000 OUT_CANDIDATE_TYPE 0.0                      RESULT PASS
boxbuf             OUT_DISTANCE 3.000000 OUT_ENCODER_SCALE 7.0 INTERSECTOR_BUFFER_READ OK  RESULT PASS
triisect           OUT_ISECT_COUNT 2.0 OUT_BARY 0.25/0.25 七断言全 OK                RESULT PASS
fragrt             SUPPORTS_RAYTRACING_FROM_RENDER 1  PIXEL R=1 G=255                 RESULT PASS
```

**5）まだ欠けるもの。** オブジェクト級表意味論、`function_pointers_from_render` など四项は閉じたまま；レンダー側は「フラグメント発レイ＋三角構造」だけを探測し、フラグメント側の相交関数表（ゲスト接口は存在するが未実行）は未探測。`IntersectionKind::Curve` は 8.13 で補った。

### 8.13 第五項を収口：曲線プリミティブ＋曲線 intersector（2026-12-13）

Metal 3.1 の曲線には二つの独立した欠落がある：**ジオメトリ**（`MTLAccelerationStructureCurveGeometryDescriptor` を BLAS へ）と **intersector**（`[[intersection(curve, curve_data)]]`）。両方終わって初めて真に通る。ジオメトリだけでは曲線は既定の三角 intersector でしか打てない。

**1）公式口径を精確に読む。** 記述子フィールドは `controlPointBuffer(+Offset)`、`controlPointCount`、`controlPointFormat`（Float3=30、Float=28、Float4=31）、`controlPointStride`（0 はコンパクト）、`radiusBuffer(+Offset)`、`radiusFormat`、`radiusStride`（0 は 4）、`indexBuffer(+Offset)`、`indexType`、`segmentCount`、`segmentControlPointCount`（2/3/4）、`curveType`（Round=0/Flat=1）、`curveBasis`（BSpline=0/CatmullRom=1/Linear=2/Bezier=3）、`curveEndCaps`（None=0/Disk=1/Sphere=2）。曲線 intersector の署名は `accept_intersection` のみ（**distance なし**）、入力に `curve_parameter`（float、Metal が計算して渡す）が増え、`intersection_type::curve` の値は **3**（none 0 / triangle 1 / box 2）。

**2）ゲスト側：SDK が古く、名前でクラスを取る。** ゲストヘッダに `MTLCurveBasis`、`MTLCurveGeometryDescriptor` はゼロヒット。よって記述子は `NSClassFromString(@"MTLAccelerationStructureCurveGeometryDescriptor")` + KVC でフィールド充填。エンコーダは `respondsToSelector:@selector(controlPointBuffer)` で曲線ジオメトリを認識。`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` を追加（7 個 u64 + 11 個 u32 + 明示 `reserved`、計 112 バイト。さもないと末尾 44 バイトの 8 バイト整列パディングで `IntoBytes` が E0277）。`RgfxMetalDevice+Queries.mm::rgfxASTriangles` に `segmentCount * 256` の計上を追加——追加しないと曲線記述子は 0 三角形として 1 ページ 4096 バイトしか得られ、ホストの細分が収まらない（`CURVE sizes=4198400` の兜底値として現れる）。

**3）ホスト側：曲線を管状三角メッシュにテッセレーション。** 新規 `rt_platform/curve.rs`：`SAMPLES=9`、`SIDES=6`、每段 96 三角形、Linear/Bezier(3,4)/CatmullRom(4)/uniform BSpline(3,4) 重み、半径は同じ基底関数で補間、数値微分で接線を取り直交枠、出力は**三角形頂点展開**（triangle soup、頂点数 = 3×三角形数）。ここで実際のバグを踏んだ：初版は毎リング 54 頂点しか出さず 96×3=288 頂点と宣言、インデックスなし Vulkan 三角ジオメトリは先頭 54 のみを覆い残りはゼロで、レイが空振り（`OUT_HIT=0`）。triangle soup に変えて `OUT_DIST=1.7500`。

**4）曲線 intersector：ABI 建模＋候補での呼び出し＋上流の三箇所の拒否を開放。** `abi/mod.rs`：`IntersectionParam::CurveParameter`；`layout()` に `CURVE = [PrimitiveId, GeometryId, CurveParameter]`、ルールは三角と同じ（厳密増加部分列、結果 `accept && !distance`）；`abi/module.rs::intersection_signature` が `air.curve_parameter` を認識。`lower/emit.rs::emit_intersection_function`：`CurveParameter => f32t`。`lower/raytracing/emit.rs`：`curve_candidate()` が候補三角を `(segment, t)` に変換——`seg = prim/96`、`rem = prim%96`、`quad = rem>>1`、`ring = quad/6`、`half = rem&1`、`f = half==0 ? bary.y : bary.x+bary.y`、`t = (ring+f)/8`；`traverse` に curve 分支（三角候補でのみ呼び、署名順で seg/geom/t を渡し、`intersector_own` で fat pointer を補い、`bool` 受入なら `ray_query_confirm`）。上流に**明示的に「曲線非対応」と書かれた二箇所**があり、両方を対応に変えないとコンパイルできない：`lower/raytracing/mod.rs` の `if t.curve_data { return Err(...) }` の一括拒否、`canon/intersector.rs::plan` の `matches!(kind, BoundingBox | Triangle)` フィルタ（これで曲線 intersector は選ばれず `chosen=false`）。変えない場合のエラーはそれぞれ `curve tags refused` と `Internal(Invariant)`。

**5）実際の二バグ（いずれもプローブでしか捕れなかった）。** `committed()` の Type が curve で無条件に定数 3 を書き、**未ヒット**でも `type=3` を報告し拒否路が効いていないように見えた——「クエリが真に committed（非 0）のときだけ 3、否则 0」に変更。`committed()` の PrimitiveId が Vulkan の三角番号（47）を直接返し、Metal の曲線ヒットが求めるのは**段番号**（0）——curve では 96 で割るよう変更。さらに隠れたもの：呼び出し点が候補を `ray_query_get(..., true)`（committed 意味論）で読み、候補段階では 0 のため intersector の `curve_parameter` が常に 0。三角分支は `false` を使っており、それを写せば直る。修復後 intersector が受ける段引数は 0.5。

**6）実機証拠（exe 257,728,512 バイト、ゲストバンドル 2,495,872 バイト）。** `curvebuild.m`（ジオメトリ）：`CURVE sizes=20480`、`RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`、`OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`、`CURVE_BUILD PASS`。ホストログ `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`。`curveisect.m`（intersector）：一本の Linear 曲線（二制御点 `(0,0,0)-(1,0,0)`、半径 0.25、uint16 インデックス）、`intersector<curve_data>` が `(0.5,-2,0)` から `+y` へ；intersector 自身 `[[intersection(curve, curve_data)]]` が `primitive_id`/`curve_parameter` ＋自身 `[[buffer(0)]]` を受け、`tparam >= ctl[0]` で受け入れる：

```
OUT_DISTANCE 1.750000   OUT_PRIMITIVE_ID 0.0   OUT_TYPE 3.0   OUT_CURVE_PARAM 0.500000
OUT_REJECT_DISTANCE 0.0 OUT_REJECT_TYPE 0.0   （二回目に閾値を 2.0 に上げて正しく拒否）
OUT_ISECT_SEGMENT 0.0   OUT_ISECT_COUNT 3.0   OUT_ISECT_PARAM 0.500000
CURVE_HIT / CURVE_DISTANCE / CURVE_SEGMENT_ID / CURVE_PARAMETER_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_SEGMENT / INTERSECTOR_SAW_PARAMETER /
INTERSECTOR_REFUSAL_HONOURED 全 OK        RESULT: PASS (0 failures)
```

同 exe 全量回帰：`boxone -DSIDED=1`（1.0/2.0）、`boxone -DSIDED=0`（0.0/0.0）、`boxbuf`（3.0/7.0）、`triisect`（D=2.0、prim=0、type=1、bary 0.25/0.25、count 2.0）、`fragrt`（`FROM_RENDER 1`、PIXEL R=1 G=255）、`curvebuild`（1.75/47）すべて `RESULT: PASS`。

**7）口径を明確に、解析解として扱わない。** 距離と段引数は**テッセレーション精度**（9 サンプル × 6 辺、線形管面）で、曲線の解析的厳密値ではない。誤差を小さくするにはサンプルを増やすが、三角形数が増える。`type` が常に 3 となる前提は「現在ゲストは一度に一つの曲線ジオメトリを建てる」こと；三角＋曲線の同一 BLAS 混在は不支持。未実装：`curveType=Flat`（一律円管）、`curveEndCaps != None`、曲線プリミティブの `[[primitive_id]]` 以外のジオメトリ級意味論（複数ジオメトリ時の Type/段番号マッピングは geometry_id で分派が必要）。

### 8.14 第六項を収口：オブジェクト級表意味論（表索引の二半、空項目は呼ばない）（2026-12-13）

第六項の欠落は「intersector を呼べるか」ではなく**どの項目で呼ぶか**。両側の公式口径を同時に読む必要がある：**Metal**（Apple 文書 `intersectionFunctionTableOffset`）は表索引 = インスタンスの offset + ジオメトリの offset、原文 "Metal adds this offset to the instance offset … The sum of these offsets provides an index"；**Vulkan**（GLSL `gl_RayQueryCandidateIntersection` / SPIR-V ray query の `InstanceShaderBindingTableRecordOffset`）は ray query がインスタンスの半だけを返し、原文 "for ray queries this member has no functional effect, but is provided for completeness"。ジオメトリの半は**翻訳層が自分で足さねばならない**。

**1）ホスト側：二半を足してインスタンス記録偏移に書く。** `rt_platform/acceleration.rs`：`AccelerationStructure` に `table_offset: AtomicU32` と `table_offset()` / `set_table_offset()`；`build_triangles` / `build_aabbs` の末引数でジオメトリ offset を受け記録；`build_instances` に `tables: &[u32]`、各インスタンスに `table = instance_offset + geometry_table`、`0x00ff_ffff` 超は拒否（24 ビットに収まらない）、`instance_shader_binding_table_record_offset_and_flags = Packed24_8::new(table, flags)`。`rt_platform/device.rs` 三層透伝（`CurveBuild` に `table_offset`、三つの build trait メソッドに `_table_offset`、instances に `_tables`）。wire：三角記録の `_pad` を `intersection_table_offset` に改名（依然 80 バイト）、箱記録 40→48 バイト、曲線記録 13→14 u32；`decode/mod.rs` 三箇所の透伝＋`PendingBuild.table_offset`＋共有 `geometry_tables: Mutex<HashMap<u64,u32>>`（ゲスト AS オブジェクト id でジオメトリ offset を記録し、インスタンス構築時に取る。「遅延構築がまだ走り終えず 0 を読む」のを回避）。ゲスト：`RgfxSerializer.cpp/.hpp` の三つの符号化関数が引数を取り書き込む、`RgfxAccelerationStructureEncoder.mm` 三箇所が `intersectionFunctionTableOffset` を渡す（曲線は `respondsToSelector` 保護、旧 SDK に属性がない）、`RgfxCurveGeometryDescriptor` プロトコルに属性属主を補う（補わないと `-Werror` が通らない）。

**2）オブジェクト級意味論：表項目が呼ぶか否かを決める。** 欠落：`lower/raytracing/emit.rs::traverse()` の三角 intersector 分支（`else` 分支）は候補が三角なら**無条件に** `fb.call`。`intersector_bound()`（476–505 行）という「この entry が本当に本 intersector を持つか」判定関数は**書かれており全ファイルで呼び出し点ゼロ**。結果、表の entry 0 に何も設定していなくても呼ばれる——これは Metal では起きるべきでない（未設定 entry はこの相交を無視し候補を提出しない）。修法：`reached = triangle && intersector_bound(fb, query, table, c.word)`；表がないとき（`table.is_none()`）は「各三角候補が intersector に到達する」旧挙動を保持（表がなければ判定すべき「項目」がない）。`intersector_bound` は `InstanceShaderBindingTableRecordOffset` を index として読み、`SIZE_WORD`/`FIRST_ENTRY_WORD` で界内の entry を取り、越界は 0、最後に intersector 自身の `FunctionHandle` 語と比較（`NULL_WORD`/`RESERVED_WORD` は自明に不等）。

**3）実機証拠。** プローブ `insttable.m` を**各構造につき一回の単一サイト dispatch**へ再構成（`k_b` 三連発、A/B/C 各一例）、各 trace を単独 dispatch し多サイト干渉を避ける：

```
RT inst record: instance=1 geometry=0 entry=1
RT inst record: instance=0 geometry=1 entry=1
RT inst record: instance=0 geometry=0 entry=0
A_INSTANCE_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      A_INSTANCE_OFFSET: OK
B_GEOMETRY_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      B_GEOMETRY_OFFSET: OK
C_NO_OFFSET:       distance -1.000000 calls 0.0 (COMPLETED)     C_NO_OFFSET: OK
RESULT: PASS (0 failures)
```

A はインスタンスの半が有効（entry=1 が呼ばれる）、B はジオメトリの半がホスト補完後に同様に有効（entry=1 が呼ばれる）、C は空項目（entry=0、`setFunction` 未実行）が**もう intersector を呼ばず**候補も提出しない（distance -1、calls 0）ことを示す。これは `intersector_bound` 配線前に `distance 2.0 / calls 1.0` を実測した同一例で、変更後に対照がある。

同 exe 全量回帰（回帰なし）：`boxone -DSIDED=1`（`INTERSECTOR_RAN`＋`HIT_IS_BOUNDING_BOX`）、`-DSIDED=0`（`INTERSECTOR_REFUSAL_HONOURED`）、`boxbuf`（3.0/7.0＋`INTERSECTOR_BUFFER_READ`）、`triisect`（prim/bary/refusal 五条）、`fragrt`（`PIXEL R=1 G=255`）、`curveisect`（引数/段番号/refusal 五条）、`curvebuild`（`OUT_HIT=1.0 OUT_DIST=1.7500`）すべて `RESULT: PASS`。

**4）同ラウンドで見つけた別の制限（早前の誤判を更正し、如実に記録、兜底しない）。** 早前に「同一 invocation 内で最初の intersect サイトだけが実際に intersector を呼ぶ」と記録したが、**これは誤判で撤回**。「各サイトが各自の表、各自のカウンタ」プローブ（`insttable.m` の `k_two` / `k_miss_hit`）で再測：各サイト前に確かに 8 引数の `OpRayQueryInitializeKHR` がある（SPIR-V の三つの `OpFunctionCall` はすべて intersector を指す）。実機データ：

```
MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0     （先に miss、後に hit：後続サイトも呼ぶ）
TWO_SITES_SAME_TABLE: after_first 0.0 after_second 2.0   （同一表を二スロットに束縛：計 2 回呼び出し）
TWO_SITES: first 2.00/0.0 second 2.00/2.0        （二表：二回の呼び出しが二枚目のカウンタに記録）
TWO_SITES_SWAPPED: 計数が束縛順に従い新たな末尾表へ
```

結論：**後続サイトは抑制されない**、多サイト呼び出しは起きている。真の問題は argument buffer のスロット——一回の dispatch に合成 intersector argument slot は一つ（`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`、かつ `< BUFFER_SLOTS = 31`）しかなく、複数の相交関数表を同時に束縛すると後から束縛したものが前を上書きし、intersector は末尾表の `[[buffer(n)]]` を受ける。これは**単一合成スロットの設計制限**で、「呼ばれない」ではない。一回の dispatch で複数表が各自の引数を持つには、合成スロットを「単一 30」から「30 + k」に拡張し表 id で分派、`BUFFER_SLOTS` を上げ、ゲスト `setBuffer:offset:atIndex:` に表 id を持たせる必要がある——wire とスロット予算に触れる独立項目で、本ラウンドで勝手に変えていない。

### 8.15 第二項を収口：レンダー段で可視関数表を読む（2026-12-13）

8.3 の第二条「レンダーシェーダが可視表スロットを読む」は修復済み。原因はランタイムがレンダー入力を建てるときスロットを三類に分け、通常バッファだけを受け入れていたこと：

```rust
(SlotClass::Buffer, SlotInterface::Buffer(buffer))
    if buffer.kind == BufferKind::Buffer =>
```

可視関数表と相交関数表は `pipeline::table` では同じく「u32 語の並び」の読み取り専用バッファで、この条件が両方を締め出し、レンダーパイプライン全体が `DrawInput { cause: Slot }` で拒否された。修法はこの `if` を外し、三種の `BufferKind` をすべて読み取り専用バッファとして記述子に入れる（`metal2vulkan-runtime/src/render.rs`、一箇所の条件）。

実機プローブ `fragtable`（フラグメントで `visible_function_table<int(int)> ft [[buffer(0)]]` を宣言し `is_null_visible_function_table(ft)` で読み、8 項目の空表を束縛し、全画面三角を 4×4 RGBA8 に描く）：

```
RENDER_PIPELINE: OK
TABLE: OK
COMMIT: COMPLETED
PIXEL R=255 G=0 B=0 A=255
TABLE_READ: OK
```

要点：`is_null_visible_function_table` は実表が束縛されていると false を返し、フラグメントは「非空」分支で赤を出力——これが「表を読んだ」こと。変更前は同じプローブが `RENDER_PIPELINE` で拒否された。

同一起動内で続けて `insttable` を走らせ、六項回帰は影響なし：`A_INSTANCE_OFFSET` 2.0/1 OK、`B_GEOMETRY_OFFSET` 2.0/1 OK、`C_NO_OFFSET` -1/0 OK。残るは二表引数の二条（第八項、別述）。

依然欠ける一条：一回の dispatch で複数表が各一套の intersector 引数を持つ件（8.14 末）。これはアーキテクチャ境界で、8.16 参照。

### 8.16 第八項：一回の dispatch で複数表が各一套の intersector 引数（アーキテクチャ境界、2026-12-13）

Metal の意味論は「引数は相交関数表のオブジェクトに束縛される」：各 `MTLIntersectionFunctionTable` が各自 `setBuffer:offset:atIndex:` を呼び、呼び出しの瞬間に「どの表が起動したか」がどのデータを読むかを決める（`setIntersectionFunctionTables(_:bufferRange:)` と WWDC22 の `get_buffer` 参照）。本層はこの半ができない。五回の試法の証拠連鎖を以下に記す。

**試法一｜両側で表スロットを引く**（`emit` とホストが共に `30 - table_slot`）：コンパイル通過；実機 A/B/C は `calls 0`（距離は依然 2.0）、`COMPLETED` で落ちない。

**試法二｜ホストだけ 29 に束縛**：実機 `ERROR_DEVICE_LOST at vkQueueSubmit2`、`BLAS_BUILD_* FAILED … victim of GPU error/recovery`。

**試法三｜計装**：ホストが `RT isectroot: table_slot=Some(3) slot=27` を印字するが `RT table bind` は一度も印字されない——「スロット番号はレイアウト／計画に実際に存在しなければならない」ことを証明。

**試法四｜偏移判別**：呼び出し点のポインタ偏移を 0 から 16 バイトに変えると、A/B の `calls` が 1→0、C は元々 0——intersector は呼び出し点が渡した base+offset を使う（偏移が認められる）のであり、固定の根番号ではないことを証明。

**試法五｜パッキングバッファ**：根番号は 30 のまま、`表スロット × 4096` 偏移、ホストが各表の引数を一塊のホスト側 scratch バッファにコピーし 30 に一括束縛。コンパイル通過、実機 A/B/C 全 `calls 0`。原因は引数バッファがゲストメモリなのに、intersector がホスト側パッキングバッファへ書き、ゲスト自身の `ctl` が書き戻しを見られない——方向性の誤り。

**試法六｜8 個の合成引数スロット**：ABI で intersector 用に 7 個の `ParamBinding` を追加（偽の AIR 引数番号）、呼び出し点の根は `slot_root(slot_root(30 - table_slot))`、ホストは `30 - (s+index)` で束縛。パイプラインは建つ（`COMPUTE_PIPELINE: OK`、`FUNCTION_HANDLE: OK`、`INTERSECTION_TABLE: OK`）が `BLAS_BUILD_0/1` 全 `FAILED`、ホスト `device … was lost at vkWaitSemaphores`。原因：`memory/plan.rs` は「実際に参照される」引数にだけスロットを建てる（`if !u.referenced { continue; }`）。偽の引数番号は参照されず関数署名とも合わず、スロットが存在しない。

**試法七｜その引数を 8 要素表として建模**（`provenance::BufferTable` に `selectable`、全範囲読み、計画層が表頭でスロットを建て、呼び出し点が表スロットで要素を取る、ホストが表スロットで束縛）：コンパイル通過、レンダー／計算パイプラインは直接拒否、ホストログが正確な位置を示す：

```
cause: ArgumentTable
location: Function { func: "tri_isect", block: 0, inst: 0 }
```

すなわち相交関数の最初の命令。原因は同じく二半の矛盾：計画層は「引数 = 8 個の要素根」を要し、下降層（`lower/access/buffer_table.rs::table_operand`）は「表要素アクセスは必ず要素索引を伴う」しか許さず、相交関数は通常のポインタ参照解釈で索引がない。

**結論**：この翻訳層の `[[buffer(n)]]` 建模は「一引数 ↔ 一スロット、参照引数にだけスロット」で、`count != 1` は `AccessCause::BufferArray` で直接拒否。真に通すには「一引数が複数記述子を写像し、実行時番号で選ぶ」新しいポインタ表現が必要で、計画層と下降層の両方を変える——新機能であって修復ではない。文書に記し、以後上記七回を繰り返さない。既知の二つの正しい長期方向：① `VK_KHR_buffer_device_address`（`PhysicalStorageBuffer` 直接参照解釈、ただし全デバイスポインタの表現を「スロット＋偏移」から「ホスト 64 ビットアドレス」へ変える必要があり、訪存／原子／コピー／ICB 回放と通済み六項に波及）；② ホスト側合併区＋コピーイン／コピーアウト同期（ゲスト可視の合併バッファと引数読み書き集合の識別が新たに必要）。

## 九、2026-12-15 文書とソースの突き合わせ：直した誤り

| 旧文書 | ソースの実際 | 再確認の方法 |
| --- | --- | --- |
| 「実装した六つのクラス」 | 古典六つ＋12-14 で追加したコンパイラ二つ。実機パッケージで 8 個、12-08 の overlay では今も 6 個 | `grep -c '@implementation RgfxMTL4' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` |
| 「四コマンド 0x21f-0x222」 | **六コマンド**、`_BUILD_BOXES`=0x223 と `_BUILD_CURVES`=0x224 が加わる | `grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs`（1687-1707 行） |
| 「四分支 5445/5462/5521/5539」 | **六分支** 5494 / 5513 / 5635 / 5653 / 5725 / 5787 | `grep -n 'RGFX_CMD_ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu/src/graphics/decode/mod.rs` |
| `acceleration.rs`「67,447 バイト / 1,342 行」 | overlay で **105,071 バイト / 2,041 行**（作業ツリーは 105,710 / 2,054） | `wc -c overlay/crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` |
| 「残る欠落は相交関数表だけ」 | 表はパイプライン状態側で通る。開いているのは 8.16 と device 級生成が nil の二点 | `grep -n 'newIntersectionFunctionTableWithDescriptor' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`（314 行） |
| 第八節の導語「まだ二つ：box/curve intersector とレンダー可視表スロット」 | 両方とも 8.9 / 8.13 / 8.15 で收口し実機プローブ済み。導語は作廃 | 8.9、8.13、8.15 のプローブ出力 |
| 第六節の grep が `overlay/.../RgfxHeap.mm` を対象 | overlay は 18 ファイルで `RgfxHeap.mm` は**無い**、この行は空振り | `ls overlay/guest/bundle/src | wc -l`（18）、`ls ~/r/guest/bundle/src | wc -l`（221） |
