Languages: [中文](README.md) · [English](README.en.md) · **日本語** · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu：Windows 上で Metal を動かす、そして我々がどのファイルを変えたか

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) は仮想 GPU だ。ホスト GPU の Vulkan ドライバと自前の macOS ドライバを使い、QEMU の中の x86-64 macOS にハードウェア加速のグラフィックスを与える。

本リポジトリは**上流プロジェクトの完全なソースを含まない**。置いてあるのは五種類のもので、どれも自分で確かめられる：我々が**変更したファイル**、それらが 1 台の Windows ホスト上で出した**実測スコア**、この仮想マシンを動かすための**ホスト側スクリプト**（当時 SSH が無く、これらが唯一の操作手段だった）、ソースからビルドした**成果物**（Release で配り、git には入れない。下の「ビルド成果物」を参照）、そして**レイトレースの完成した証拠**（Blender Cycles が描いた 2K の一枚を、コマンド・端末出力・画面実写・ハッシュと一緒に出す。→ [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)）。

**すべての文書は七言語で同じ内容を揃えている**（中 / 英 / 日 / 韓 / 独 / 西 / 仏）。下のどの行からでも入れる：

| 文書 | 七言語 |
| --- | --- |
| ビルドと配布（インストール、コンパイル） | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| インストール、起動、テスト（ベンチの走らせ方） | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| ベンチマークの内訳 | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| このデバイス上の Metal 4 | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| コンパイルキャッシュ | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Metal 4 未実装リスト | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| レイトレースの証拠（Blender の出画） | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| 困ったときの聞き方（ログを取る三手） | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

読む前にこの三つを決めておく。以降の本文で繰り返さないし、あとから追い質問の余地も残さない：

1. **ここにある数字はすべて同一のマシンで実際に走らせて出したもの**で、見積もりでも他人の結果の引用でもない。数字を出す箇所には必ず出し方（コマンド原文 / プローブのソース / ログ）を並べ、ハッシュやログも添えて、項目ごとに検算できるようにしてある。
2. **できないものはできないと書く。** どの `MTL4` クラスが空実装か、どの入口がそのまま拒否するか、どれがプロトコルのどの層で止まるかを、[docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) に逐条で並べている。走らない場面（たとえば 561 MB の `loft.blend` は 8.8 GB の VRAM を要し、このマシンは 7.7 GB しかないので VRAM 不足で止まる——グラフィックスカードの容量の問題であって、レイトレースができていないわけではない）も文書に書く。隠さない。
3. **すべての結論はこの一套の構成にしか成立しない**：QEMU + reims-vgpu の x86-64 macOS ゲスト（macOS 26.7.3 / 25G342）、仮想 GPU は `AMD - GeForce RTX 5060 Ti`、7.7 GB VRAM、Metal 4、6 vCPU、8 GB メモリ、ホストは Windows 11 + WHPX。ハードもドライバの版も場面も変えれば一切保証しない。再現する前に [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) に従って環境を同じ状態に揃えること（インストール、起動、ファイルの取り出しはすべてその文書にある）。

**本プロジェクトは上流 [reims-vgpu](https://github.com/steelbrain/reims-vgpu) の上に加えた変更である**：上流は steelbrain が保守しており、まず上流の作者に感謝する——仮想 GPU を使えるオープンソースプロジェクトに仕立てて公開してくれたからこそ、下の変更も実測も完成した証拠も存在する。こちらの仕事はその土台から先へ進めること：Metal 4 を通し、レイトレースの経路を出画まで持っていき、変更の一つ一つと実測値の一つ一つをこのリポジトリに残すことだ。上流プロジェクト自体のインストールと使い方は上流の文書に従う。

## インストールと使い方（この順にやる）

この節は最短経路を示す：**動かしたいだけならビルドは不要**、ソースから再現したい人は三手でビルドする。細部は [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)（導入と実行）と [docs/build.md](docs/build.md)（ビルドと配布）にある。

**前提**：WHPX を有効にした Windows 11 ホスト 1 台；macOS が起動できる QEMU ゲスト（OVMF + OpenCore + qcow2 ディスク。この三つは本リポジトリは提供しないので自分のものを使う）；自分でビルドするなら Rust `nightly-2026-11-03` と、PATH に `C:\msys64\clang64\bin`（`clang`、`lld`、`ninja`、`meson` を提供）。

**経路 A：ビルドせず Release のものをそのまま使う（最短）**

1. Release から `qemu-system-x86_64.exe`（257,691,648 バイト）と `reims-graphics.bundle.zip`（880,081 バイト）を落とす；
2. bundle をゲストに入れる（下の「ゲストにドライバを入れる」を参照）；
3. `scripts/launch-qemu.cmd` を雛形にして、中のパスを自分のものに書き換えて起動する。

**経路 B：自分でビルドする、三手**

1. ホスト側ライブラリ：`pwsh -File scripts\build-lib.ps1 -SrcDir <あなたの reims-vgpu ソースディレクトリ>`、成果物は `target\dist-vulkan\`（`lib\libreims_vgpu.a`、`lib\libreims_vgpu.dll`、`include\reims_vgpu.h`、`lib\pkgconfig\reims-vgpu.pc`）；
2. QEMU：`/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh`、ソースはゼロ変更で上のライブラリをリンクするだけ；`--disable-werror` は必須で、付けないと `util/rcu.c` の警告一つでビルドが死ぬ；
3. ゲストにドライバを入れる：

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

覚えておくべき三点：ライブラリと QEMU は**同一の** `reims_vgpu.h` で組んだものを対で入れ替える（`struct_size` が版の見張りをしており、サイズが食い違えばデバイス作成時に拒否される）；このシステムパスでは `codesign` が `Operation not permitted` を出すが unsigned でも読み込まれるので無視してよい；ゲストを再起動してデスクトップが出て、`システム情報` の GPU が `AMD - GeForce RTX 5060 Ti`、`Metal Support: Metal 4` になっていれば三つの部品がつながっている。

**起動と操作**

起動パラメータは `scripts/launch-qemu.cmd` に固定されている。写すときに変えるのは三つのパスだけ：QEMU 本体と `-L` の share ディレクトリ、`D:\ReimsVMs\mac` 下の OVMF / OpenCore / ディスク、グラフィックスデバイスの option ROM。要点は `-accel whpx`、`-smp 6`（物理コア数に合わせて変え、変えたら測り直す）、`-m 8192M`、`-device reims-graphics-pci,…,resolution=2560x1440`、`-display none`。`-display none` ではクリックできるウィンドウが無いので、キーボードとマウスは `scripts/vmclick.ps1` / `vmtype.ps1` でゲストへ送り、画面は QMP の `screendump` で撮る——使い方は下の「ホスト側スクリプト」にある。ゲストとホストに共有ディレクトリは無いので、ファイルの取り出しはゲストの ssh / scp で行う。

**使う：一度スコアを測る**

ゲストに Geekbench を入れる（`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`、公式ダウンロード頁は一部の回線で 403 を返す）。まず `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` で最初の二つのダイアログを回避し、`--compute Metal` で一度走らせる。約 60 秒。スコアの読み方と、一度測るごとに記録すべき四項目は [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) にある。

**入らないとき**

現象の説明から始めない。まずログを渡す：ホストの `qemu-launch.log`（起動前に `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` を足すとより細かい行が出る）、ゲストの `sudo log collect --last 10m`。三手の全手順は [docs/troubleshooting/README.md](docs/troubleshooting/README.md)。

## このマシンは何点出したか

環境：x86-64 macOS 26.7.3（25G342）、機種 `iMac20,1`、6 vCPU、8GB メモリ、ゲスト内の GPU は `AMD - GeForce RTX 5060 Ti`、`Metal Support: Metal 4`、ホストは Windows 11 + WHPX。項目は Geekbench 7 の **Metal** 計算：

| 回 | スコア |
| --- | --- |
| ベースライン、このビルド | 113,939 |
| 設定層の終態 | 114,914 |
| 同じビルド、同じ日、コア固定なし | **117,956——本機の実測最高** |
| 全プロセスを 0x555 に固定 | 101,215（14.2% 低い、戻し済み） |

スコアは「同じビルド + 同じ起動パラメータ」にしか依存しない。CPU の型名は起動パラメータが macOS に見せるもので、このマシンの物理 CPU ではない。`-smp` を変えればスコアも変わるので、ここには vCPU 数だけを書く。

**外向けには Geekbench 7 だけを報告する。** Geekbench 6.5.0 は前日に走らせたもので、ホストが日常負荷のとき 109,598、再起動後 133,342——間にコードの変更は一切無く、差は 21.7%。それはその時点のホストの状態であって他人が再現できる成績ではない。だからこの二つの数字は `results.md` に記録として残すだけで、本リポジトリが「信じてくれ」と差し出す数字にはしない。

項目ごとのスコア、プラットフォーム各項目の原値、Apple 陣営との比較、どのデータが Geekbench の版を跨いで比較できないかは [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md) にある。**どう入れるか、どう起動するか、入れたあとどう使うか**（ホスト側ライブラリと QEMU のビルド方法、ゲスト側ドライバをどこに入れるか、Geekbench をどう用意するか、スコアをどう取り出すか）は [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) にある。

## Metal 4 のスイッチはどこにあるか

ゲストが Metal 3 ではなく `Metal Support: Metal 4` を読むのは、三か所の変更による。どの変更もソースに撤回方法をコメントで残してある。コードと理由は [docs/metal4.md](docs/metal4.md)：

1. `crates/reims-vgpu/src/graphics/device_info.rs` の `lane()`：`METAL4-HOST-EXPERIMENT` の印——ホストのファミリ表が 5002 に「対応」と答える。
2. `guest/bundle/src/RgfxMetalDevice.mm` の `-supportsFamily:`：`METAL4-EXPERIMENT` の印——表を引く前に 5002 ならそのまま `return YES`。
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`——`MTL4` のクラス群（`MTL4CommandAllocator`、`MTL4CommandBuffer`、`MTL4CommandQueue`、`MTL4ArgumentTable`、`MTL4ComputeCommandEncoder`、`MTL4RenderCommandEncoder`）をクラシックエンコーダと wire プロトコルの上に実装する。関数ポインタと引数レイアウトは引き続き拒否。レイトレースの生成入口はすでに接続済み（後述）。

Metal 3 のままにしたい場合は、overlay を複製するときにこの三ファイルを飛ばせばよい。

どの `MTL4` クラスが**真の実装**か（六つ：アロケータ、コマンドバッファ、キュー、引数テーブル、計算エンコーダ、描画エンコーダ）、どの入口が**そのまま拒否**するか（コンパイラ、アーカイブ、カウンタ、引数レイアウト、tensor など。動的ライブラリは例外——`newDynamicLibrary:error:` と `newDynamicLibraryWithURL:error:` は真の実装で、ホストが `RGFX_FEATURE_DYNAMIC_LIBRARIES` を報告したときだけ通る）、どれが**受け取るが何もしない**空実装か、そして各々が wire プロトコル・ホストバックエンド・Apple の私有オブジェクトの意味論のどこで止まるか：**すべて [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) に逐条で書いてある**。

レイトレースは別に述べる（2026-12-12 更新）：この項目は「生成だけ」から**実際に当たる**ところまで進み、経路全体がつながった。

- ホストの Vulkan バックエンド `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`：三角形の構築がホスト側の CPU 頂点バイトを受け取るようになった。解決したのは「クライアントの三角形は shared メモリにあり対応する Vulkan バッファが無いので `bytes copied 0` になり、構築された構造が空になる」という根因。
- 四本の wire コマンド 0x21f–0x222（CREATE / BUILD / COPY / BUILD_INSTANCES）とそのホスト側デコード。
- ゲストの `MTLAccelerationStructure` オブジェクトクラスと 4 つの生成入口（size、size+resourceIndex、descriptor、size+descriptor）。
- ゲストの `RgfxAccelerationStructureCommandEncoder` は**本物のエンコーダ**で、プレースホルダではない：`MTLPrimitiveAccelerationStructureDescriptor` の最初の三角形ジオメトリを解析し、頂点／インデックスバッファのオブジェクト id、オフセット、`vertexStride`、`triangleCount`、`indexType` を取り、インデックスが読めれば走査して真の `max_vertex` を求め、`copy` と `copyAndCompact` を COPY に、`refit` を全体構築として扱う。

実測（macOS 26.7.3 ゲスト、`make bundle` エラー 0、成果物 2,363,336 バイト）：`BUILD_STATUS: 4`、`TRACE_STATUS: 4`、`HIT_DISTANCE: 1.000`、`HIT_PRIMITIVE: 0`。光線の原点 `(0.2, 0.2, 1.0)`、方向 `(0, 0, -1)`、三角形 `(0,0,0)-(1,0,0)-(0,1,0)`、幾何距離はちょうど 1.0——当たり数は本物で、返された定数ではない。

2026-12-12 の二度目の実機実測（走らせたのは線上で実際に導入済みのドライバパッケージで、再ビルド品ではない）：インスタンスのトップレベル構築 `TOP_SIZE: 4608` / `TOP_STATUS: 4` / `HIT_DISTANCE: 1.000`（TLAS を通してインスタンス内の三角形に当たる）、自前バッファ上での生成 `NON_NIL` かつ構築後 `HIT 1.000`、圧縮サイズの書き戻し `COMPACTED_SIZE: 65536`、ヒープ上での生成 `NON_NIL` かつ `HEAP_BUILD_STATUS: 4`。**前版の README はこの後ろ四つを「未実施」と書いていたが、それは 12-08 のソーススナップショットに基づく結論で、実測により無効。**

同じ日に、能力ビットの偽の欠けも直した：`MTLDevice.supportsRaytracing` はずっと NO を返していた（`rt_platform/answers.rs` が `Some(false)` を直書きし、`graphics/device_info.rs` の `lane()` がまた false に潰していた）が、構造は実はずっと前から構築も命中もできていた。いまこのビットは `VK_KHR_acceleration_structure` が実際に有効かどうかに従い、ゲストのプローブは `SUPPORTS_RAYTRACING: 0 → 1` を読む。`supportsRaytracingFromRender` は false のまま（フラグメントからの発射はまだ実測していない）。アプリはたいていこのビットを最初に尋ね、NO ならそのままラスタ経路へ行く——だからこれはスタブを埋めるより効く。2026-12-12 には交差関数テーブルも揃えた：パイプライン状態上の生成入口（計算 1 本 + 描画 5 ステージ全部）、`RgfxIntersectionFunctionTable` クラス、opaque triangle の入口、五つの描画ステージと計算エンコーダのバインドをすべて実装し、実機プローブは `RESULT: PASS`（詳細と実測出力は `docs/metal4-unimplemented.md` 第八節）。同時に描画パイプライン五ステージの `xxxFunctionHandleWithFunction:` 空実装と、五つの `newVisibleFunctionTableFromXxxStageWithDescriptor:` が誤って device へ転送するスタブも埋めた。まだできない二つは翻訳層にある：box/curve のカスタム intersector と、レンダリングシェーダが可視テーブルを読むスロット（`DrawInput { cause: Slot }`）。

## レイトレースが出画する：完成した証拠一枚（2026-12-15）

上の話はプローブと状態ビットだ。**下の一枚は実際の出画**：ゲストのグラフィカル端末で Blender 4.2.23 LTS の Cycles を走らせ、仮想 GPU（`AMD - GeForce RTX 5060 Ti`、Metal）だけを有効にして、Bitterli の Barbershop 室内シーンを 2560×1440、128 spp、`max_bounces=12` で描画、`RENDER_SECONDS 115.78`、成果物の SHA-256 は両端で一致。

画面の鏡面反射、ガラスの屈折、多重バウンスの色移り、ソフトシャドウはラスタライズ経路では出せない——これは「レイトレース経路が本当に出画まで通っている」完成品級の証拠で、プローブではない。コマンド原文、端末出力、ホスト側の画面実写、ハッシュと適用範囲は [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) にある（[English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)）。

![Barbershop 2K の描画結果：2560×1440、128 spp、Blender 4.2.23 LTS Cycles、Metal 仮想 GPU](docs/proof/raytracing-barbershop/barbershop_2k.png)

![ゲストのグラフィカル端末：コマンド原文と起跑時刻 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![同じ端末ウィンドウ：Sample 128/128 Finished、Saved、Time 01:55.58、DEVICES、SCENE_STATS、RENDER_SECONDS 115.78、OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![ゲストの「プレビュー」が barbershop_2k.png を開き、タイトルバーにファイル名が見える](docs/proof/raytracing-barbershop/preview.jpg)

| 項目 | 値 |
| --- | --- |
| レンダラ | Blender 4.2.23 LTS（`d0cbe84903e8`）、Cycles パストレース |
| デバイス | 仮想 GPU、`AMD - GeForce RTX 5060 Ti`、7.7 GB VRAM、Metal 4 |
| シーン | Bitterli Barbershop、1819 オブジェクト / 559,267 三角形 |
| 出力 | 2560×1440、128 spp、`max_bounces=12`、デノイズ |
| 所要 | `RENDER_SECONDS 115.78`（サンプリング区間 `Time: 01:55.58`） |
| ファイル | `barbershop_2k.png`、4,597,878 バイト、SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

適用範囲は上と同じ：この一套の QEMU + reims-vgpu 構成でのみ検証済み。より重い公式シーン `loft.blend`（561 MB）はこのマシンでピーク 8.8 GB に達し、7.7 GB の VRAM を超えて `Sample 0/128` で止まる——**これは VRAM 容量の不足であって、レイトレース実装の問題ではない**（同じドライバで Barbershop は正常に出画する）。証明文書に記録してある。

## 「同一バッファで先に blit で頂点を書き、そのあと構築する」——2026-12-12 に修正済み

これは以前、真の欠けとして記録していた。実測で根因は二つが重なっていた：**実行位置が早すぎる**（構築は制御環の即時メッセージで、受け取ると自前のコマンドバッファを建てて送出し fence を待つが、blit は客の `commit` を待って初めて送出される）**＋頂点を読む場所が違う**（客バッファの CPU マッピングは GPU から書き戻されず、常に初期の全ゼロ。デバイス側の複製は構築が十分遅いときだけ正しい）。

直し方：ホストは構築をまず保留し（`PendingBuild`）、その次に来るコマンドバッファの `finish_command_buffer` の**後**にまとめて実行する。頂点はデバイス側の `vkCmdCopyBuffer` の複製を優先して取り、客のマッピングに本当に非ゼロのデータ（CPU が自分で書いたもの）があるときだけ CPU バイト直書きを使う。複製後のバリアに `SHADER_READ` を足し、CPU 直書きの経路には `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD` を足す。

修正後の実機実測：`mtas_stream`（同一バッファ blit→build）`-1.000 → 1.000`、`mtas_stream2 -1.000 → 1.000`、`mtas_stream3 -1.000 → 1.000`、`mtas_stream4` / `mtas_stream5` / `mtas_query` / `mtas_inst`（`INSTANCE_PROVEN`）はすべて後退なし。ホストログも裏づける：修正前 `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`、修正後は同じプローブが `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`。

交差関数テーブルは 2026-12-12 に揃えた（49 行目の段落と文書第八節を参照）。翻訳層に残る境界は二つだが、二つ目はもう半分進んでいる：`air.intersection` はいまデコードでき、交差関数はライブラリ関数の項目として登録できる（`box_isect` の実測 `kind=BoundingBox params=5`）。ただ実行時のディスパッチがまだ書かれておらず、命中の挙動は以前と同じ。BUILD をゲストのコマンド列（`RGFX_OP_*ACCEL*` 一族）に組み込むのは、いまは性能最適化の項目であって、意味の欠けではない。

もう一つはっきり書いておく：`overlay/guest` のゲスト側ソースは 12-08 のスナップショットで、線上で配っているパッケージより古い。これで `make bundle` して再ビルドすると三角形に当たらない（`HIT_DISTANCE: -1.000`）。元のパッケージを入れ戻すと即座に `1.000` に戻る。よって線上で保証する能力は**バイナリパッケージ**が基準で、overlay のインスタンス分岐は未検証の実験コードだ。逐条の証拠と再現コマンドは [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) の「レイトレース」節にある。

## この overlay の使い方

`overlay/` のディレクトリ構造は上流ツリーと一対一で、93 ファイル・8.02 MB を収めている。すべて我々が変更したもの、あるいは 2026-12-12 に上流から取り入れたもの（`docs/build.md` 第七節を参照）。上流のチェックアウトに上書きして、上流 README のとおりにビルドする。

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # QEMU のビルド、194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# Windows での等価な方法
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

これらのファイルは**ファイル全体の置換**で、patch ではない。変更がどのファイルに落ちたか、そのファイルは上流と異なるので、丸ごと複製すればその変更が適用される。

### ファイル一覧

| 領域 | ファイル |
| --- | --- |
| ゲスト側 Metal ドライバ | `guest/bundle/src/`：`RgfxMetalDevice.mm`、`RgfxMetalDevice+Unsupported.mm`、`RgfxRenderPipelineState.mm`、`RgfxResource.mm`、`RgfxResidencySet.h`、`RgfxEncoder.cpp`、`RgfxEncoder.hpp`、`RgfxCommandObjects.mm` |
| Vulkan バックエンド | `crates/reims-vgpu-vulkan/src/rt_platform/`：`buffer.rs`、`device.rs`、`render.rs`、`compute.rs`、`acceleration.rs`、`render_pipeline.rs`、`pipeline.rs`、そして `rt_platform.rs` |
| プラットフォーム核心 | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`、`core/platform.rs`、`core/testkit/impls/{compute,encoders,render,resource}.rs` |
| デバイスの wire プロトコル | `crates/reims-vgpu-graphics/src/wire.rs`、`include/reims_graphics_wire.h`、`src/ops/{render,compute}.rs`、`tests/header.rs` |
| ゲスト側のコマンドデコード | `crates/reims-vgpu/src/graphics/decode/`：`mod.rs`、`render.rs`、`compute.rs`、`fuzz.rs`、`function_table.rs`、そして `graphics/device_info.rs` |
| ワークスペース | `Cargo.toml`、`Cargo.lock` |

### この一覧がどうやってできたか

このツリーは 2026-12-08 の未明 02:xx に展開した（その時刻を持つファイルが 1,973 個あった）。それより後に更新されたものが、その後触られたもの：当時 40 個で、うち `dist3.log` は散らばったビルドログなので入れていない。その後レイトレースの回でさらに数ファイルが動き、2026-12-12 に上流のウィンドウ比率とアイコンモジュールを取り入れたときに 44 ファイルの複製が加わり、overlay はいま 93 個（8.02 MB）。**更新時刻はファイルが書かれたことを証明するだけで、上流と内容が違うことを証明しない。** overlay を丸ごと上書きするのは安全だ——変えていないファイルは複製しても同一になる。ただし hunk 単位で diff を取るには同じ commit の上流ツリーが要り、それはやっていない。

## ビルド成果物（Release 添付）

`overlay/` はソースで、ビルドしたものは git に入れず、本リポジトリの Releases に置く。**これらの成果物は上流が配布したものではなく、`overlay/` を上流ソースに上書きして我々が自分でビルドしたものだ**。上流はソースにだけ責任を持ち、このファイル群には責任を持たない。

| 添付 | サイズ | 何か |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | 本リポジトリでビルドした `libreims_vgpu.a` で再リンクした QEMU（`--target-list=x86_64-softmmu`、`--disable-werror`）。このマシンで走らせているのはこれで、レイトレース命中の結果もこれが出した。2026-12-13 18:35 に再リンク（レイトレース第二項：交差関数の自前バッファ経路、第三項：三角形 intersector の実機呼び出し、第四項：描画パイプライン内での発射、`supportsRaytracingFromRender` はプローブ証拠に伴い true へ、さらに自前バッファの無い box intersector 呼び出し点で引数を一つ多く渡して起きたコンパイル退行を修正）、四項のプローブはすべて PASS。 |
| `reims-graphics.bundle.zip` | 880,081 B（展開 2,491,536 B） | ゲスト側 Metal ドライバパッケージ。未署名で、`CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle` に入れる。 |
| `libreims_vgpu.a`（未添付） | 295,269,924 B | 静的ライブラリ。QEMU の再リンクに必要で、`lib/pkgconfig/reims-vgpu.pc` と `include/reims_vgpu.h`（76,896 B）も要る。`docs/build.md` に従って自分でビルドすればよい。必要なら追加で上げる。 |
| `libreims_vgpu.dll`（未添付） | 179,615,744 B | 同じコードの DLL 形態。ホストのプロセス内で直に繋ぐときに使う。同上、自分でビルドするか追加で上げる。 |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B（展開 56 MB） | 上の成果物をビルドしたソースツリー全体のスナップショット、2,017 ファイル、ビルドディレクトリ抜き。GPL のソース義務はこれで果たす。 |

**対応するソースはどこか（この記述は変えた。調べた結果、以前の言い方が成り立たなかった）**：最初は成果物 = 上流のある master コミット + `overlay/` と考えていた。2026-12-12 に上流リポジトリを取得してファイルごとに比べ、その言い方は崩れた：

- 上流 HEAD は当時 `e9ac43bc`（12-11）。それを基線にすると、こちらのツリーはソース範囲で **201 ファイルの内容が違い、24 ファイルは上流にありこちらに無い**。
- 一方 `overlay/` は **93 ファイル**を収める：48 はレイトレースの回のもの（うち 47 は上流と違い、1 は上流と同一）、残り 45 は 2026-12-12 に上流から二批で取り入れたもの（`de3b20bd` のウィンドウ比率実装と付随するアイコンモジュール 41 個、`a6db15eb` の Shared プールをゲスト RAM で上限する一批、`pool.rs`、`pool/takes.rs`、`pool/tests.rs` を含む）。残る約 150 の差異ファイルは我々の変更ではなく、そのツリー自体が現在の上流と別版なだけ。
- さらに 12-06 から 12-09 の間の 323 の上流コミットを一つずつ比べ、差異が最も少ない回でも 225 条（202 改 + 23 削）。**どの上流コミットもこのツリーを復元できない。**

したがってこのバイナリに対応するのは **2026-12-08 02:xx に展開したソースツリー + 現在の `overlay/`（93 ファイル）**で、上流のどのコミットとも等しくない。だから「上流 X コミット + overlay」といった聞こえのよい言い方はしない。対応ソースは Release 添付 `reims-vgpu-source-snapshot-20261208.zip` を基準とする：2,017 ファイル、56 MB、`vendor/`、`target/`、`build/` といったビルドディレクトリを除いてそのまま固めたもの。これを展開し、`overlay/` を丸ごと上書きしてビルドしたものがこのバイナリだ。ビルド方法は [docs/build.md](docs/build.md)。

QEMU 側はこれに影響されず、ピン留めできる：基線 `c143c2f437a0c6388bc90091aab8518624ec1b9f`、そして本リポジトリは**QEMU のソースを一字も変えていない**（`git status --porcelain` は `?? build-reims/` だけ、`git diff HEAD --stat` は空）。QEMU は上流ソースをそのまま使えばよい。

**ライセンス**：上流コードは GPL-2.0-or-later または LGPL-3.0-or-later（受け取る側が選ぶ）で再配布し、著作権は上流の作者にある。QEMU 側は GPL-2.0-or-later。GPL はバイナリを配るときに対応ソースを示せることを求めるが、`reims-vgpu-source-snapshot-20261208.zip` がそのソースだ——よってこの組み合わせは適合しており、上流ソースを git リポジトリに詰め込むことでもない。

## ホスト側スクリプト

この環境には SSH が無く、`-display none` で起動した QEMU には `hostfwd` も共有ディレクトリも無かった。下のスクリプトが当時唯一の操作手段だった。

| スクリプト | 役割 |
| --- | --- |
| `scripts/launch-qemu.cmd` | 本機が実際に走らせる QEMU コマンド：WHPX、6 SMP、8GB、q35、`reims-graphics-pci` 2560x1440、user ネットワーク。中のパス（`D:\ReimsVMs`、QEMU のビルド位置）はこのマシンのものなので忘れず変える。 |
| `scripts/qmp.ps1` | unix socket 経由で QMP コマンドを一本送る（`-Socket`）。例は `screendump` |
| `scripts/qmpseq.ps1` | 一回ぶんの QMP セッション：スクリーンショット、qcode で 120ms ごとに一鍵ずつ送る、またはテキスト全体を入力する |
| `scripts/vmclick.ps1` | QEMU ウィンドウに `WM_MOUSEMOVE`/`WM_LBUTTONDOWN`/`WM_LBUTTONUP` を投げてゲストをクリックする。座標はゲストのフレームバッファの座標 |
| `scripts/vmtype.ps1` | ゲストへ一鍵ずつ文字を入力する。大文字と記号は shift の組み合わせ |
| `scripts/vmdrag.ps1` | ゲスト内でウィンドウをドラッグする |

`vmclick.ps1` を書いた理由は**QMP 標準のマウス注入がこのマシンで効かない**から：`btn` や `rel`/`abs` を伴う `input-send-event` はすべて `{"return": {}}` を返すのに、ゲストは動きも見えもしない。キーボードは QMP 経由で効くが、条件は一本ずつ送ること——一度に 30 以上詰めると鍵が落ちる。ウィンドウのクライアント領域をゲストのフレームバッファに 1:1 で合わせ（この仮想マシンは 2336x1316、ウィンドウ原点は画面 112,24）、投げた座標がそのままゲスト座標になる。

## 困ったときの聞き方：まずログを取る（最速の三手）

この節には独立した多言語版があり、下の文と段落ごとに対応する：[English](docs/troubleshooting/README.en.md) / [日本語](docs/troubleshooting/README.ja.md) / [Deutsch](docs/troubleshooting/README.de.md) / [Español](docs/troubleshooting/README.es.md) / [Français](docs/troubleshooting/README.fr.md) / [한국어](docs/troubleshooting/README.ko.md)。

**現象の説明から始めない。まずログを渡す。** ログがあればどの層か（ホストの Vulkan バックエンド / wire プロトコル / ゲストドライバ / アプリ自体）を一目で示せる。ログが無いと推測しかできない。下の三手は「最速」の順で、出せるなら全部出す。

**第一手：ホスト側ログ（Windows、コマンド一本）**

起動スクリプトはもともと QEMU の stdout/stderr を `D:\ReimsGo\qemu-launch.log` にリダイレクトしているので、ログは常に残っている。より細かいドライバログが要るなら、起動前に環境変数を一つ足して走らせる：

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace が最も細かいが巨大
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

`host-tail.log` を添付すればよい。再現から問題までが短時間なら、`qemu-launch.log` 全体のほうが良い。

**第二手：ゲスト側ログ（macOS、二つのうち一つ）**

最も手軽で、ファイル一つで送れる（管理者パスワードが要る）：

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

文字だけ見たい、固めたくない：

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` は単一ファイルでそのまま添付にできる。`rgfx-client.log` はプレーンテキストで本文に貼りやすい。

**第三手：走らせたコマンドそのもの**

描画・プローブ・アプリの再現コマンドはどれも末尾に `2>&1 | tee run.log` を足し、ログとコマンド原文を一緒に残す。本リポジトリのレイトレース証明のように、一本のコマンドで「コマンドは何だったか」と「結果は何だったか」を同時に差し出せる：

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

**送る前にこの四つを一緒に。ほぼ追い質問は要らなくなる**

1. 構成：ゲスト内の `system_profiler SPDisplaysDataType` の出力（GPU 名、Metal の版、VRAM）、ホストの CPU / メモリ / Windows の版；
2. `host-tail.log` か `qemu-launch.log` 全体；
3. `rgfx.logarchive` か `rgfx-client.log`；
4. 再現手順：起動から問題までの各コマンド。最小の場面まで縮められれば縮める（場面が小さいほど早く示せる）。

この四つがあれば、ほとんどの問題は一度で示せる。ログが無いと試行錯誤しかなく、それは双方にとって最も遅い道だ。

## 境界

- `vendor/qemu` は本リポジトリには無い。上流の submodule だ。
- バイナリはコミットしない：macOS のディスクイメージ、QEMU のビルド成果物、ツールチェーンはどれも入れず、ビルドで出る幾個かの大きいファイルは Release 添付にだけ置く。
- ホスト 1 台、GPU 1 枚、macOS ビルド 1 つ。ここにある数字はすべてこのマシンで測ったもの。文中のばらつきは同一機での複数回の間のもので、機を跨いだものではない。
- Geekbench 6 と Geekbench 7 のスコアは比較できない。詳細はベンチ内訳の頁に。

## ライセンス

`overlay/` 下のファイルは上流の成果で、プロジェクト自身の条項で再配布する：GPL-2.0-or-later または LGPL-3.0-or-later、受け取る側が選ぶ。著作権はその作者にある。上流の `LICENSE` と `LICENSES/` を参照。本リポジトリが書いた文書とスクリプトも同じ条項で提供する。Metal と macOS は Apple Inc. の商標であり、本リポジトリは Apple Inc. とも reims-vgpu の作者とも関係がなく、推奨も受けていない。
