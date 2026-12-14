Languages: [中文](README.md) · [English](README.en.md) · **日本語** · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md)

# reims-vgpu：Windows 上で Metal を動かす、そして我々がどのファイルを変えたか

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) は仮想 GPU だ。ホスト側グラフィックスの Vulkan ドライバに、自前の macOS ドライバを組み合わせて、QEMU の中の x86-64 macOS にハードウェア加速の描画を与える。

このリポジトリは上流のソース一式を抱えていない。置いてあるのは五つで、どれも自分で確かめられる：我々が変えたファイル、それをこの Windows マシンで走らせて出たスコア、この仮想マシンを動かすためのホスト側スクリプト（当時 SSH が無く、これしか手段がなかった）、ビルドしたバイナリ（Release で配り、git には入れない）、それに光追の出画一枚（Blender Cycles の 2K。コマンド、端末出力、画面実拍、ハッシュ付き）。絵は [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md) にある。

文書はどれも七言語そろっている。中・英・日・韓・独・西・仏。下のどの行からでも入れる。

| 文書 | 七言語 |
| --- | --- |
| ビルドと配布（導入、コンパイル） | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| 導入、起動、テスト（ベンチの走らせ方） | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| ベンチの内訳 | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| このデバイス上の Metal 4 | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| コンパイルキャッシュ | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Metal 4 の未実装リスト | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| 光追の証拠（Blender の出画） | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| 壊れたときの聞き方（ログを取る三手） | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

読む前に三つだけ覚えておいてほしい。以下では繰り返さない。

1. 数字はこのマシンで実際に走らせたものだ。見積もりでも他人の結果の引用でもない。どの数字にも出し方が添えてある。コマンド原文、プローブのソース、ログのどれか一つ以上、それにハッシュやログそのものも置いてあるので、項目ごとに確かめられる。
2. できていない所はできていないと書く。どの `MTL4` クラスが空実装か、どの入口がそのまま拒否するか、プロトコルのどこで止まるか、[docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) に一本ずつ並べてある。走らない場面も書く。561 MB の `loft.blend` は 8.8 GB の VRAM を要るが、このマシンは 7.7 GB しか積んでいない。だから `Sample 0/128` で止まる。カードに載らないという話で、光追の出来不出来とは関係がない。
3. 結論はこの一套の構成にしか当てはまらない。QEMU + reims-vgpu 上の x86-64 macOS ゲスト（macOS 26.7.3 / 25G342）、仮想 GPU は `AMD - GeForce RTX 5060 Ti`、7.7 GB VRAM、Metal 4、6 vCPU、8 GB メモリ、ホストは Windows 11 + WHPX。ハード、ドライバの版、場面のどれかを変えたら一切保証しない。再現するなら、まず [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) に従って環境を同じ状態にする。導入も起動もファイルの取り出しも、全部その文書にある。

このプロジェクトは上流 [reims-vgpu](https://github.com/steelbrain/reims-vgpu) に手を入れたものだ。上流は steelbrain が面倒を見ていて、まずは感謝を。仮想 GPU を使えるオープンソースに仕立てて公開してくれたから、下の変更も実測も出画も存在する。こちらがやったのはその上から押し進めること。Metal 4 を通し、光追を出画まで持っていき、変更も実測値も残らずこのリポジトリに置く。上流そのものの導入と使い方は上流の文書を見てほしい。

## 導入と使い方（この順に）

まず要るもの。WHPX を有効にした Windows 11 ホスト。macOS が起動できる QEMU ゲスト。OVMF、OpenCore、qcow2 ディスクの三つはこのリポジトリには無いので、自分のものを用意する。自分でビルドするなら Rust `nightly-2026-11-03` と、PATH に `C:\msys64\clang64\bin`（`clang`、`lld`、`ninja`、`meson` が入っている）。

動かしたいだけならビルドは要らない。Release から `qemu-system-x86_64.exe`（257,691,648 バイト）と `reims-graphics.bundle.zip`（880,081 バイト）を落として、bundle をゲストに入れ、`scripts/launch-qemu.cmd` の中のパスを自分用に書き換えて起動する。

ソースから再現したいなら三手。

1. ホスト側ライブラリをビルドする。

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir <あなたの reims-vgpu ソースディレクトリ>
```

成果物は `target\dist-vulkan\` に出る。要るのは `lib\libreims_vgpu.a`、`lib\libreims_vgpu.dll`、`include\reims_vgpu.h`、`lib\pkgconfig\reims-vgpu.pc`。

2. QEMU をビルドする。

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

QEMU のソースは一字も変えていない。スクリプトは今ビルドしたライブラリをリンクするだけ。`--disable-werror` は必ず付ける。付けないと `util/rcu.c` の使っていない変数ひとつでコンパイルが死ぬ。

3. ゲストにドライバを入れる。

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

ここで引っかかる所が三つ。ライブラリと QEMU は同じ `reims_vgpu.h` でビルドしたものを対で入れ替える。`struct_size` が版の見張りをしていて、サイズが食い違うとデバイス作成時に拒否される。そのシステムパスでは `codesign` が `Operation not permitted` を出すが、unsigned でも読み込まれるので放っておく。ゲストを再起動してデスクトップが出て、`システム情報` の GPU が `AMD - GeForce RTX 5060 Ti`、`Metal Support: Metal 4` になっていれば、三つの部品はつながっている。

起動パラメータは `scripts/launch-qemu.cmd` に全部書いてある。写して使うときは三つのパスを変える。QEMU 本体と `-L` が指す share ディレクトリ、`D:\ReimsVMs\mac` の下の OVMF、OpenCore、ディスク、それからグラフィックスデバイスの option ROM。効いてくるのは `-accel whpx`、`-smp 6`（物理コア数に合わせる。変えたら測り直す）、`-m 8192M`、`-device reims-graphics-pci,…,resolution=2560x1440`、`-display none`。`-display none` だとクリックできる窓が無いので、キーボードとマウスは `scripts/vmclick.ps1` と `vmtype.ps1` でゲストに送り、画面は QMP の `screendump` で撮る。使い方は下の「ホスト側スクリプト」にある。ゲストとホストに共有ディレクトリは無いので、ファイルはゲストの ssh か scp で出す。

スコアを一度測ってみる。ゲストに Geekbench を入れる。`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip` を使う。公式のダウンロード頁は回線によっては 403 を返すが、この CDN の直リンクは安定している。まず `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` で最初の二つのダイアログを飛ばし、`--compute Metal` で一度走らせる。一分ほど。スコアの読み方と、一度ごとに記録する四項目は [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) に書いた。

入らないときは、現象を説明する前にログを出す。ホスト側は `qemu-launch.log`。起動前に `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` を足すともっと細かい行が出る。ゲスト側は `sudo log collect --last 10m`。三手の流れは [docs/troubleshooting/README.md](docs/troubleshooting/README.md)。

## このマシンは何点出したか

環境は x86-64 macOS 26.7.3（25G342）、機種 `iMac20,1`、6 vCPU、8GB メモリ。ゲストの GPU は `AMD - GeForce RTX 5060 Ti`、`Metal Support: Metal 4`。ホストは Windows 11 + WHPX。測ったのは Geekbench 7 の Metal 計算。

| 回 | スコア |
| --- | --- |
| ベースライン、このビルド | 113,939 |
| 設定の終態 | 114,914 |
| 同じビルド、同じ日、コア固定なし | **117,956、このマシンの実測最高** |
| 全プロセスを 0x555 に固定 | 101,215（14.2% 低い、もう戻した） |

スコアは同じビルドと同じ起動パラメータにしか左右されない。`-cpu` の型名は macOS に見せるもので、このマシンの物理 CPU ではない。`-smp` を変えればスコアも変わるので、ここには vCPU の数だけ書く。

外に出すのは Geekbench 7 だけ。Geekbench 6.5.0 は前日に走らせた。ホストが日常の負荷を抱えているとき 109,598、再起動後 133,342。間にコードの変更は一行も無く、21.7% の差。あれはその時のホストの状態で、他人には再現できない。だからその二つの数字は `results.md` に記録として残すだけで、信じてくれと差し出す数字にはしない。

項目ごとのスコア、プラットフォーム各項目の原値、Apple 側との比較、どのデータが Geekbench の版をまたいで比べられないかは [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md)。入れ方、起動の仕方、入れたあとの使い方、つまりホスト側ライブラリと QEMU のビルド、ゲストドライバの置き場所、Geekbench の準備、スコアの取り出しは [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md)。

## Metal 4 のスイッチはどこにある

ゲストが Metal 3 ではなく `Metal Support: Metal 4` を読むのは、三か所の変更のおかげ。どれもソースに戻し方のコメントが残してある。コードと理由は [docs/metal4.md](docs/metal4.md)。

1. `crates/reims-vgpu/src/graphics/device_info.rs` の `lane()`。`METAL4-HOST-EXPERIMENT` の印が付いていて、ホストのファミリ表が 5002 に「対応」と答える。
2. `guest/bundle/src/RgfxMetalDevice.mm` の `-supportsFamily:`。`METAL4-EXPERIMENT` の印。表を引く前に、5002 ならそのまま `return YES`。
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`。`MTL4CommandAllocator`、`MTL4CommandBuffer`、`MTL4CommandQueue`、`MTL4ArgumentTable`、`MTL4ComputeCommandEncoder`、`MTL4RenderCommandEncoder` を、クラシックなエンコーダと wire プロトコルの上に実装した。関数ポインタと引数レイアウトは今も拒否。レイトレースの生成入口はもうつないである。下で触れる。

Metal 3 のままにしたければ、overlay を複製するときにこの三ファイルを飛ばせばいい。

どの `MTL4` クラスが本物の実装か。六つある。アロケータ、コマンドバッファ、キュー、引数テーブル、計算エンコーダ、描画エンコーダ。どの入口がそのまま拒否するか。コンパイラ、アーカイブ、カウンタ、引数レイアウト、tensor など。動的ライブラリは例外で、`newDynamicLibrary:error:` と `newDynamicLibraryWithURL:error:` は本物の実装で、ホストが `RGFX_FEATURE_DYNAMIC_LIBRARIES` を報告したときだけ通る。どれが受け取るだけで何もしない空実装か。それぞれが wire プロトコル、ホストバックエンド、Apple の私有オブジェクトのどこで止まるか。全部 [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) に一本ずつ書いてある。

光追は別に書く。2026-12-12 更新で、この線は「作るだけ」から本当に当たるところまで進んだ。道は最後までつながっている。

- ホストの Vulkan バックエンド `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`。三角形の構築が、ホスト側の CPU 頂点バイトを受け取るようになった。前はクライアントの三角形が shared メモリに居て対応する Vulkan バッファが無く、`bytes copied 0` で空の構造ができていた。その根っこが消えた。
- 線のコマンド四本、0x21f から 0x222。CREATE、BUILD、COPY、BUILD_INSTANCES。ホスト側のデコードも入った。
- ゲストの `MTLAccelerationStructure` オブジェクトクラスと、生成入口 4 つ。size、size+resourceIndex、descriptor、size+descriptor。
- ゲストの `RgfxAccelerationStructureCommandEncoder` は本物のエンコーダで、置き物ではない。`MTLPrimitiveAccelerationStructureDescriptor` の最初の三角形ジオメトリを読み、頂点とインデックスのバッファのオブジェクト id、オフセット、`vertexStride`、`triangleCount`、`indexType` を取り、インデックスが読めるなら走査して本当の `max_vertex` を出す。`copy` と `copyAndCompact` は COPY に、`refit` は全体の構築として扱う。

実測は macOS 26.7.3 のゲストで、`make bundle` のエラー 0、成果物 2,363,336 バイト。`BUILD_STATUS: 4`、`TRACE_STATUS: 4`、`HIT_DISTANCE: 1.000`、`HIT_PRIMITIVE: 0`。光線の原点 `(0.2, 0.2, 1.0)`、方向 `(0, 0, -1)`、三角形 `(0,0,0)-(1,0,0)-(0,1,0)`、幾何距離はちょうど 1.0。この当たり数は計算で出たもので、返ってきた定数ではない。

2026-12-12 にもう一度実機で測った。走らせたのは実際に導入済みのドライバパッケージで、再ビルド品ではない。インスタンスのトップレベル構築が `TOP_SIZE: 4608`、`TOP_STATUS: 4`、`HIT_DISTANCE: 1.000`。TLAS を抜けてインスタンス内の三角形に当たっている。自前バッファ上での生成は `NON_NIL`、構築後に `HIT 1.000`。圧縮サイズの書き戻しは `COMPACTED_SIZE: 65536`。ヒープ上での生成は `NON_NIL`、`HEAP_BUILD_STATUS: 4`。前の README はこの四つを「やっていない」と書いていたが、それは 12-08 のソーススナップショットから出した結論で、実測で無効になった。

同じ日に、能力ビットの偽の欠けも直した。`MTLDevice.supportsRaytracing` はずっと NO と答えていた。`rt_platform/answers.rs` が `Some(false)` を直書きし、`graphics/device_info.rs` の `lane()` がまた false に潰していた。だが構造はずっと前から作れて当たってもいた。今はこのビットが `VK_KHR_acceleration_structure` の有効・無効に従う。ゲストのプローブは `SUPPORTS_RAYTRACING: 0 → 1` を読む。`supportsRaytracingFromRender` は false のまま。フラグメントからの発射はまだ測っていない。アプリはたいていこのビットを先に聞き、NO ならそのままラスタ経路へ行く。だからスタブを埋めるより、こちらの方が効いた。2026-12-12 には交差関数テーブルも埋めた。パイプライン状態上の生成入口、計算 1 本と描画 5 ステージ全部。`RgfxIntersectionFunctionTable` クラス。opaque triangle の入口。五つの描画ステージと計算エンコーダのバインド。全部実装して、実機プローブは `RESULT: PASS`。細部と出力は `docs/metal4-unimplemented.md` の第八節。同時に、描画パイプライン五ステージの `xxxFunctionHandleWithFunction:` の空実装と、五つの `newVisibleFunctionTableFromXxxStageWithDescriptor:` が間違って device へ転送していたスタブも直した。まだできないのは二つで、どちらも翻訳層にある。box と curve の自前 intersector、それから描画シェーダが可視テーブルを読むスロット、`DrawInput { cause: Slot }`。

## 光追が出画する：完成した証拠一枚（2026-12-15）

上はプローブと状態ビットの話。下は絵だ。ゲストのグラフィカル端末で Blender 4.2.23 LTS の Cycles を走らせ、仮想 GPU（`AMD - GeForce RTX 5060 Ti`、Metal）だけを使って、Bitterli の Barbershop 室内を 2560×1440、128 spp、`max_bounces=12` で描いた。`RENDER_SECONDS 115.78`。成果物の SHA-256 は両端で一致した。

絵の中の鏡面反射、ガラスの屈折、何度も跳ねた光のにじみ、柔らかい影は、ラスタライズの経路では出せない。プローブに頼らずとも、この一枚で光追の道が描画まで届いていることが分かる。コマンド原文、端末出力、ホスト側の画面実拍、ハッシュ、適用範囲は [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) にある（[English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)）。

![Barbershop 2K の描画結果：2560×1440、128 spp、Blender 4.2.23 LTS Cycles、Metal 仮想 GPU](docs/proof/raytracing-barbershop/barbershop_2k.png)

![ゲストのグラフィカル端末：コマンド原文と起跑時刻 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![同じ端末ウィンドウ：Sample 128/128 Finished、Saved、Time 01:55.58、DEVICES、SCENE_STATS、RENDER_SECONDS 115.78、OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![ゲストの「プレビュー」が barbershop_2k.png を開いたところ、タイトルバーにファイル名が見える](docs/proof/raytracing-barbershop/preview.jpg)

| 項目 | 値 |
| --- | --- |
| レンダラ | Blender 4.2.23 LTS（`d0cbe84903e8`）、Cycles パストレース |
| デバイス | 仮想 GPU、`AMD - GeForce RTX 5060 Ti`、7.7 GB VRAM、Metal 4 |
| シーン | Bitterli Barbershop、1819 オブジェクト / 559,267 三角形 |
| 出力 | 2560×1440、128 spp、`max_bounces=12`、デノイズ |
| 所要 | `RENDER_SECONDS 115.78`（サンプリング区間 `Time: 01:55.58`） |
| ファイル | `barbershop_2k.png`、4,597,878 バイト、SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

適用範囲はやはりこの一套の QEMU + reims-vgpu 構成。もっと重い公式シーン `loft.blend`、561 MB、はこのマシンでピーク 8.8 GB まで行き、7.7 GB の VRAM を超えて `Sample 0/128` で止まる。カードに載らないという話で、光追の実装とは関係がない。同じドライバで Barbershop は普通に出画する。この記録も証明文書にある。

## 同じバッファで先に blit して頂点を書き、それから構築する：2026-12-12 に直した

これは元々、本物の欠けとして記録していた。測ってみると原因は二つ重なっていた。一つは実行が早すぎること。構築は制御環の即時メッセージで、受け取ると自分でコマンドバッファを作って提出し fence を待つ。ところが blit は客人が `commit` するまで提出されない。もう一つは頂点を読む場所が違うこと。客人バッファの CPU マッピングは GPU から書き戻されず、いつまでも全部ゼロのままだ。デバイス側の複製は、構築が十分遅いときだけ正しい。

直し方は、構築をまず保留する。`PendingBuild`。その後ろに来るコマンドバッファの `finish_command_buffer` の後にまとめて流す。頂点はデバイス側の `vkCmdCopyBuffer` の複製を優先して取り、客人マッピングに本当にゼロでないデータ（CPU が自分で書いたもの）があるときだけ CPU バイト直書きにする。複製後のバリアに `SHADER_READ` を足し、CPU 直書きの道には `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD` を足した。

直したあとの実機実測。`mtas_stream`（同じバッファ blit→build）が `-1.000` から `1.000` へ。`mtas_stream2` も `mtas_stream3` も同じ。`mtas_stream4`、`mtas_stream5`、`mtas_query`、`mtas_inst`（`INSTANCE_PROVEN`）はどれも後退していない。ホストのログも合っている。直す前は `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`、直したあと同じプローブが `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`。

交差関数テーブルは 2026-12-12 に埋めた。上の段落と文書の第八節を見てほしい。翻訳層には境界が二つ残っていて、二つ目は半分進んだ。`air.intersection` は今デコードでき、交差関数をライブラリ関数の項目として登録できる（`box_isect` の実測 `kind=BoundingBox params=5`）。ただ実行時のディスパッチがまだ無く、当たりの挙動は前と同じ。BUILD を客人のコマンド列（`RGFX_OP_*ACCEL*` の一族）に組み込むのは、今は性能の話で、意味の欠けではない。

もう一つ、はっきり書いておく。`overlay/guest` の客人ソースは 12-08 のスナップショットで、配布中のパッケージより古い。これで `make bundle` して再ビルドすると、三角形に一つも当たらない（`HIT_DISTANCE: -1.000`）。元のパッケージを戻せばすぐ `1.000` に戻る。だから配布している能力はバイナリパッケージが基準で、overlay の中のインスタンス分岐は検証していない実験コードだ。一件ずつの証拠と再現コマンドは [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) の「レイトレース」節にある。

## この overlay の使い方

`overlay/` のディレクトリ構成は上流のツリーと一対一。93 ファイル、8.02 MB。我々が変えたものと、2026-12-12 に上流から取り入れたもの。`docs/build.md` の第七節を見てほしい。上流のチェックアウトに上書きして、上流の README の通りにビルドする。

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # QEMU のビルド、194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# Windows で同じことをする
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

これらのファイルは丸ごと差し替えるもので、patch ではない。変更がどのファイルに落ちたとしても、そのファイルは上流と違う。丸ごと複製すれば変更が効く。

### ファイル一覧

| 領域 | ファイル |
| --- | --- |
| ゲスト側 Metal ドライバ | `guest/bundle/src/`：`RgfxMetalDevice.mm`、`RgfxMetalDevice+Unsupported.mm`、`RgfxRenderPipelineState.mm`、`RgfxResource.mm`、`RgfxResidencySet.h`、`RgfxEncoder.cpp`、`RgfxEncoder.hpp`、`RgfxCommandObjects.mm` |
| Vulkan バックエンド | `crates/reims-vgpu-vulkan/src/rt_platform/`：`buffer.rs`、`device.rs`、`render.rs`、`compute.rs`、`acceleration.rs`、`render_pipeline.rs`、`pipeline.rs`、それに `rt_platform.rs` |
| プラットフォーム中核 | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`、`core/platform.rs`、`core/testkit/impls/{compute,encoders,render,resource}.rs` |
| デバイスの wire プロトコル | `crates/reims-vgpu-graphics/src/wire.rs`、`include/reims_graphics_wire.h`、`src/ops/{render,compute}.rs`、`tests/header.rs` |
| 客人側のコマンドデコード | `crates/reims-vgpu/src/graphics/decode/`：`mod.rs`、`render.rs`、`compute.rs`、`fuzz.rs`、`function_table.rs`、それに `graphics/device_info.rs` |
| ワークスペース | `Cargo.toml`、`Cargo.lock` |

### この一覧がどこから来たか

ツリーは 2026-12-08 の未明 02:xx に展開した。1,973 ファイルがその時刻を持っている。それより後に更新されたファイルが、その後で触ったもの。当時 40 個あって、うち `dist3.log` は散らばったビルドログなので入れていない。その後、光追の回でいくつか動き、2026-12-12 に上流のウィンドウ比率とアイコンモジュールを取り入れたときに 44 ファイルの複製が増えて、overlay はいま 93 個、8.02 MB。更新時刻はファイルが書かれたことしか示さない。中身が上流と違うことは示さない。丸ごと上書きするのは安全で、変えていないファイルは複製しても同じになる。ただし hunk 単位で diff を取るには同じ commit の上流ツリーが要る。それはやっていない。

## ビルド成果物（Release 添付）

`overlay/` はソース。ビルドしたものは git に入れず、このリポジトリの Releases に置く。このファイル群は上流の配布物ではない。`overlay/` を上流ソースに上書きして、我々が自分でビルドしたものだ。上流はソースに責任があって、このファイル群には無い。

| 添付 | サイズ | 何か |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257,691,648 B | このリポジトリでビルドした `libreims_vgpu.a` で再リンクした QEMU（`--target-list=x86_64-softmmu`、`--disable-werror`）。このマシンはこれで走っていて、光追の当たりの結果もこれが出した。2026-12-13 18:35 に再リンク。光追の第二項は交差関数の自前バッファ経路、第三項は三角形 intersector の実機呼び出し、第四項は描画パイプラインの中で光線を放つこと、`supportsRaytracingFromRender` はプローブの証拠に合わせて true にした。あわせて、自前バッファが無いときに box intersector の呼び出し点で引数を一つ多く渡していたコンパイル回帰を直した。四つのプローブは全部 PASS。 |
| `reims-graphics.bundle.zip` | 880,081 B（展開 2,491,536 B） | ゲスト側の Metal ドライバパッケージ。署名なし。`CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle` に入れる。 |
| `libreims_vgpu.a`（未添付） | 295,269,924 B | 静的ライブラリ。QEMU の再リンクに要る。`lib/pkgconfig/reims-vgpu.pc` と `include/reims_vgpu.h`（76,896 B）も要る。`docs/build.md` の通り自分でビルドすればいい。必要なら追加で上げる。 |
| `libreims_vgpu.dll`（未添付） | 179,615,744 B | 同じコードの DLL。ホストのプロセス内で直に繋ぐときに使う。同じく、自分でビルドするか言ってくれれば上げる。 |
| `reims-vgpu-source-snapshot-20261208.zip` | 20,549,351 B（展開 56 MB） | 上のものをビルドしたソースツリー全体のスナップショット。2,017 ファイル、ビルドディレクトリ抜き。GPL のソース義務はこれで果たす。 |

対応するソースがどこか、この記述は後から変えた。最初は成果物が上流のある master コミットに `overlay/` を足したものだと思っていた。2026-12-12 に上流を取ってきてファイルごとに比べたら、その言い方は成り立たなかった。

- 当時の上流 HEAD は `e9ac43bc`（12-11）。それを基線にすると、こちらのツリーはソース範囲で 201 ファイルの中身が違い、上流にあってこちらに無いものが 24 ファイルある。
- `overlay/` は 93 ファイル。48 が光追の回のもので、うち 47 が上流と違い、1 がまったく同じ。残り 45 は 2026-12-12 に二回に分けて上流から取った。`de3b20bd` のウィンドウ比率実装と付随するアイコンモジュールが 41 ファイル、`a6db15eb` の Shared プールを客人 RAM で上限する回、`pool.rs`、`pool/takes.rs`、`pool/tests.rs` を含む。残り約 150 の差異ファイルは我々の変更ではない。そのツリー自体が今の上流と別版なだけ。
- さらに 12-06 から 12-09 の間の上流コミット 323 個を一つずつ比べた。差が一番少ない回でも 225 条、202 改と 23 削。どの上流コミットでもこのツリーは復元できない。

だからこのバイナリが対応するのは、2026-12-08 02:xx に展開したソースツリーと、今の `overlay/`（93 ファイル）。上流のどのコミットとも等しくないので、「上流の某コミット + overlay」みたいな聞こえのいい書き方はしない。対応ソースは Release の `reims-vgpu-source-snapshot-20261208.zip` を基準にする。2,017 ファイル、56 MB、`vendor/`、`target/`、`build/` といったビルドディレクトリを抜いて、残りはそのまま固めた。これを展開して `overlay/` を丸ごと上書きし、ビルドすればこのバイナリになる。ビルドの仕方は [docs/build.md](docs/build.md)。

QEMU 側はこれに影響されず、釘で打てる。基線は `c143c2f437a0c6388bc90091aab8518624ec1b9f`。このリポジトリは QEMU のソースを一字も変えていない。`git status --porcelain` は `?? build-reims/` が一つ増えただけで、`git diff HEAD --stat` は空。だから QEMU は上流ソースをそのまま使えばいい。

ライセンス。上流コードは GPL-2.0-or-later か LGPL-3.0-or-later で再配布する。受け取る側が選ぶ。著作権は上流の作者にある。QEMU 側は GPL-2.0-or-later。GPL はバイナリを配るときに対応ソースを示せることを求める。`reims-vgpu-source-snapshot-20261208.zip` がそのソースなので、この組み合わせは適合している。上流ソースを git のリポジトリに詰め込む必要もない。

## ホスト側スクリプト

この環境に SSH は無かった。`-display none` で起動した QEMU には `hostfwd` も共有ディレクトリも無い。当時は下のスクリプトしか操作手段がなかった。

| スクリプト | 役割 |
| --- | --- |
| `scripts/launch-qemu.cmd` | このマシンが実際に走らせる QEMU コマンド。WHPX、6 SMP、8GB、q35、`reims-graphics-pci` 2560x1440、user ネットワーク。中のパス、`D:\ReimsVMs` と QEMU の場所はこのマシンのものなので、忘れず変える。 |
| `scripts/qmp.ps1` | unix socket で QMP コマンドを一本送る（`-Socket`）。たとえば `screendump` |
| `scripts/qmpseq.ps1` | 一回分の QMP セッション。スクリーンショット、qcode で 120ms ごとに一鍵ずつ送る、あるいはテキストをまとめて入力する |
| `scripts/vmclick.ps1` | QEMU のウィンドウに `WM_MOUSEMOVE`、`WM_LBUTTONDOWN`、`WM_LBUTTONUP` を投げてゲストをクリックする。座標はゲストのフレームバッファのもの |
| `scripts/vmtype.ps1` | ゲストに一鍵ずつ文字を送る。大文字と記号は shift の組み合わせ |
| `scripts/vmdrag.ps1` | ゲストの中でウィンドウをドラッグする |

`vmclick.ps1` を書いたのは、QMP 標準のマウス注入がこのマシンで効かないから。`btn` や `rel`、`abs` を伴う `input-send-event` はどれも `{"return": {}}` を返すのに、ゲストは動かないしクリックも見えない。キーボードは QMP で効く。ただし一本ずつ送ること。一度に 30 以上詰めると鍵が落ちる。ウィンドウのクライアント領域をゲストのフレームバッファに 1:1 で合わせれば（この仮想マシンは 2336x1316、ウィンドウの原点は画面の 112,24）、投げた座標がそのままゲストの座標になる。

## 壊れたときの聞き方：まずログを取る

現象の説明は後回し。ログを先に出す。ログがあれば、どの層かはすぐ分かる。ホストの Vulkan バックエンドか、wire プロトコルか、ゲストドライバか、アプリ自体か。ログが無いと勘しかできない。下の三手は速い順。出せるなら全部出す。

一手目、ホスト側のログ。Windows ならコマンド一本で足りる。起動スクリプトが QEMU の stdout と stderr を `D:\ReimsGo\qemu-launch.log` にリダイレクトしているので、ログはいつもある。もっと細かいドライバログが要るなら、起動前に環境変数を足す。

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace が一番詳しいが巨大
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

`host-tail.log` を添付すればいい。再現から不具合までが短時間なら、`qemu-launch.log` 全体の方がいい。

二手目、ゲスト側のログ。二つのうち一つ選ぶ。一番楽なのはファイル一つで送れるこれ。管理者パスワードが要る。

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

文字だけ見たい、固めたくないならこれ。

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` は単一ファイルなのでそのまま添付で送れる。`rgfx-client.log` は素のテキストで、本文に貼りやすい。

三手目、走らせたコマンドそのもの。描画でもプローブでもアプリの再現でも、末尾に `2>&1 | tee run.log` を付ける。ログとコマンド原文が一緒に残る。このリポジトリの光追の証明みたいに、一本のコマンドで「何を走らせたか」と「結果が何だったか」を同時に出せる。

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

送る前にこの四つを一緒に。そうすれば追い質問はほとんど要らなくなる。

1. 構成。ゲストの `system_profiler SPDisplaysDataType` の出力（GPU 名、Metal の版、VRAM）、それにホストの CPU、メモリ、Windows の版。
2. `host-tail.log` か `qemu-launch.log` 全体。
3. `rgfx.logarchive` か `rgfx-client.log`。
4. 再現手順。起動から不具合までの各コマンド。最小の場面まで縮められれば縮める。場面が小さいほど早く分かる。

四つそろえば、ほとんどの問題は一度で分かる。ログが無いと試行錯誤しかない。それは双方にとって一番遅い道だ。

## 境界

- `vendor/qemu` はここに無い。上流の submodule だ。
- バイナリはコミットしない。macOS のディスクイメージ、QEMU のビルド成果物、ツールチェーンはどれも入れない。ビルドで出る大きいファイルは Release の添付にだけ置く。
- ホスト 1 台、GPU 1 枚、macOS ビルド 1 つ。数字はこのマシンで測ったもの。文中のばらつきは同じ機での複数回の間のもので、機をまたいだものではない。
- Geekbench 6 と Geekbench 7 のスコアは比べられない。詳しくはベンチ内訳の頁に。

## ライセンス

`overlay/` の下のファイルは上流の成果で、プロジェクト自身の条件で再配布する。GPL-2.0-or-later か LGPL-3.0-or-later、受け取る側が選ぶ。著作権は作者にある。上流の `LICENSE` と `LICENSES/` を見てほしい。このリポジトリが書いた文書とスクリプトも同じ条件で提供する。Metal と macOS は Apple Inc. の商標。このリポジトリは Apple Inc. とも reims-vgpu の作者とも関係がなく、推奨も受けていない。
