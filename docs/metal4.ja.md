Languages: [中文](metal4.md) · [English](metal4.en.md) · **日本語** · [한국어](metal4.ko.md) · [Deutsch](metal4.de.md) · [Español](metal4.es.md) · [Français](metal4.fr.md)

# このデバイス上の Metal 4

ゲストはいま `Metal Support: Metal 4` を報告し、Geekbench 6 の Metal 計算項目も走る。上流のデバイスは `MTLGPUFamilyMetal4`（5002）とその `MTL4` API 群に対して「非対応」と答えるので、Metal 自身の対応行は Metal 3 しか表示しない。これを有効にしたのは三か所の変更で、それぞれソースに撤回方法をコメントで書いてある。

## 1. ホスト側のファミリ表

`crates/reims-vgpu/src/graphics/device_info.rs` の `lane()`：

```rust
// METAL4-HOST-EXPERIMENT (revert: restore Some(false)): the host answers YES for Metal 4,
// so the guest's bundle reports "Metal Support: Metal 4" without any guest-side patch.
identity.families[at(MTL_GPU_FAMILY_METAL4)] = Some(true);
```

`MTL_GPU_FAMILY_METAL4` は 5002 で、定数は `lane()` の三行上で定義されている。これはゲストがデバイス生成時に読む device-info blob だ。ゲストが「このデバイスはどのファミリを名乗るか」をホストに問い、ここで変えているのはホストの答え。

## 2. ゲスト側の `supportsFamily:`

`guest/bundle/src/RgfxMetalDevice.mm` の `-supportsFamily:`：

```objc
// METAL4-EXPERIMENT (revert: delete this block): report MTLGPUFamilyMetal4 (5002) as
// supported so the guest's "Metal Support" line reads Metal 4. ...
if (static_cast<int64_t>(gpuFamily) == 5002) {
    return YES;
}
```

他のファミリはすべてホストの答えをそのまま通す。

## 3. Metal 4 のオブジェクト自体

`guest/bundle/src/RgfxMetalDevice+Unsupported.mm` は、このデバイスが既に持っていた wire プロトコルの上に `MTL4` のクラスを実装している。狙いは「まず Metal 4 を要求し、そのあと実際に使う」クライアントに、nil ではなく動くオブジェクトを渡すこと：

| Metal 4 クラス | 何の上に載っているか |
| --- | --- |
| `RgfxMTL4Allocator` | コマンドアロケータ。クラシック command buffer のメモリの上に載る |
| `RgfxMTL4CommandBuffer` | クラシック `MTLCommandBuffer`（`-rgfxClassicBuffer`）に記録し、それが送信する（`-rgfxSubmit`） |
| `RgfxMTL4Queue` | それらの buffer を駆動するキュー |
| `RgfxMTL4ArgumentTable` | Metal 4 のバインディングを「名前」で保存する——GPU アドレス一つ、リソース ID 一つ——エンコーダが名前を wire 上で実際にバインドされたオブジェクトへ戻す |
| `RgfxMTL4ComputeEncoder` | クラシック compute エンコーダ（`RgfxEncoder` の op ストリーム）を駆動する |
| `RgfxMTL4RenderEncoder` | Metal 4 の pass 記述子のアタッチメントから pass を組み、クラシック render エンコーダに渡して実行する |

バンドルがなお拒否する部分は `metal4Refusal()` を通す——`MTLDeviceErrorDomain`、コード 1（`MTLDeviceErrorNotSupported`）、文言は "Device does not support Metal 4."：

- レイトレースの構築エンコーダ（`accelerationStructureCommandEncoder`。生成の入口と `MTLAccelerationStructure` オブジェクトクラスは実装済み）
- 関数ポインタ
- レイアウトオブジェクト形式の引数バッファ（`kArgumentLayouts`）

**コメントを読むときの注意。** `RgfxMetalDevice.mm` のそのコメントは、Metal 4 のメンバが「まだバンドル内のスタブ（nil か NSError、ログは一度だけ）」だと書いている。だがすぐ隣の別ファイルが、クラシックエンコーダの上に本物の適応層をすでに実装している。**コードを正とする。あのコメントはより早く書かれたものだ。** Metal 4 に問題が出たとき見るべきは上の適応層であって、nil を返すスタブではない。

どのクラスが「真の実装」か、どの入口が直接 nil を返すか、どれが受け取るだけで何もしないか、そして各々なぜできないのか（線上にコマンドが無いのか、ホストにバックエンドが無いのか、Apple の私有オブジェクトだけが持つ意味論なのか）は [metal4-unimplemented.md](metal4-unimplemented.md) にある。

## 有効になったことの確認

ゲスト内で実行：

```sh
system_profiler SPDisplaysDataType | grep -i "metal"
```

`Metal Support: Metal 4` ならスイッチは効いている。ゲストの Metal が立ち上がれば、Geekbench 6 の GPU ページの GPU API 一覧に `Metal` が出る。このマシンが Metal 4 で出したスコアは [benchmarks-windows/results.md](benchmarks-windows/results.md) にある。

## 撤回のしかた

上の二か所の編集を戻す——`Some(true)` を `Some(false)` に、`5002` を判定する箇所を削除する——と、デバイスは上流の答えに戻る：Metal 3、Metal 4 のクラスも元の拒否に戻る。Metal 4 を一度も要求しないクライアントにとっては、`RgfxMetalDevice+Unsupported.mm` の適応層は遊んでいるだけになる。

## これは何ではないか

Apple のドライバにパッチを当てる話でも、ライセンスを回避する話でもない。デバイスは仮想で、能力の問い合わせはホストが握っており、ゲストの Metal フレームワークはそれを信じる。変更はデバイス自身のコードに落ちており、ゲスト側の `MTL4` クラスはこのプロジェクト自身の ObjC++ だ。
