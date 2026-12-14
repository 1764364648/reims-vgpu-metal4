Languages: [中文](build.md) · [English](build.en.md) · **日本語** · [한국어](build.ko.md) · [Deutsch](build.de.md) · [Español](build.es.md) · [Français](build.fr.md)

# ビルドと配布の方法

このリポジトリにはソースのパッチとドキュメントだけを置く。バイナリは git に入れない。単体で 179 MB〜295 MB あり、git に載せるものではない。

## ツールチェーン（本機で検証済み）

- Rust `nightly-2026-11-03`、Windows の出荷ターゲットは `x86_64-pc-windows-gnullvm`（`rust-toolchain.toml` 参照）
- `C:\msys64\clang64\bin` が `PATH` にあること。`clang`、`lld`、`ninja`、`meson` はここから来る
- 既定の msvc ツールチェーンでは通らない。`linker link.exe not found` で落ちる

## 一、ホスト側ライブラリをビルドする

```powershell
$env:PATH='C:\msys64\clang64\bin;C:\Users\Admin\.cargo\bin;'+$env:PATH
cd D:\ReimsGo\rv-src\reims-vgpu-master
cargo +nightly-2026-11-03-x86_64-pc-windows-gnullvm xtask dist
```

成果物は `target\dist-vulkan\` に出る：`lib\libreims_vgpu.a`（295,011,564 B）、`lib\libreims_vgpu.dll`（179,436,544 B）、`include\reims_vgpu.h`、`lib\pkgconfig\reims-vgpu.pc`。

## 二、QEMU をビルドする（ソースは一切変更しない）

QEMU 側にコード変更は要らない。`hw/display/reims-graphics-pci.c` は pkg-config が指す `reims_vgpu.h` をそのまま使う。ライブラリのヘッダにウィンドウ比率と scanout コールバックの面が載っていれば、そのままコンパイルできる。

```bash
export PATH=/clang64/bin:/usr/bin:$PATH
export PKG_CONFIG_PATH=/d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan/lib/pkgconfig
cd /d/ReimsGo/_upstream/qemu-src
../configure --target-list=x86_64-softmmu -Dreims_vgpu=enabled --disable-docs --disable-guest-agent --disable-werror
cd build-reims && ninja qemu-system-x86_64.exe
```

落とし穴が二つ：

- `-Werror` は `util/rcu.c` の `atfork_depth set but not used` で死ぬ。`--disable-werror` は必須
- 全量の `ninja` は `tests/qtest/pflash-cfi01-test.c` の Windows 向け `pread` 未宣言で止まる。本体とは無関係なので、exe ターゲットだけをビルドすればよい

## 三、ABI の注意（重要）

`RvgGraphicsCallbacks` と `RvgWindowConfig` はどちらも `struct_size` をバージョンガードにしている。今回の版で三つの面が増えた：

- `RVG_WINDOW_RATIO_STEP_MAX`（256）
- `RvgWindowConfig.ratio_width` / `ratio_height`
- `RvgGraphicsCallbacks.scanout_written`（`RvgGraphicsScanoutWrittenFn`）

したがってライブラリと QEMU は、同じ `reims_vgpu.h` でビルドした組で置き換えなければならない。サイズが食い違うと生成時に拒否される。

## 四、バイナリの配布

GitHub Release の添付ファイルで配る。git には入れない：`libreims_vgpu.a`（QEMU を静的リンクするときに使う）、`libreims_vgpu.dll`、`qemu-system-x86_64.exe`（255,746,048 B）。

## 五、ゲスト側ドライバのインストール

```bash
cd /tmp/R5/guest/bundle && make bundle
printf '%s\n' a252775517 | sudo -S cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

インストール後に `cmp -s` で照合する。unsigned でも読み込まれる（このシステムパスでは `codesign` が `Operation not permitted` を返す）。

## 六、ワンショットスクリプト

上の二節をスクリプトに固めた。どちらも本機で実際に走らせて検証済み：

- `scripts/build-lib.ps1` —— `PATH` を設定し、`xtask dist` を実行し、四つの成果物を検証し、ヘッダに増えた三つの API 面を確認する
- `scripts/build-qemu.sh` —— ABI を確認し、configure（`--disable-werror` 付き）を回し、exe ターゲットだけをビルドする

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir D:\ReimsGo\rv-src\reims-vgpu-master
```

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

期待される出力：ライブラリは `OK lib\libreims_vgpu.a 295011564 B` を含む四行。QEMU は `ABI 检查通过`、`ninja: no work to do`、そして `255746048 B` の exe。

## 七、2026-12-12 に上流から取り込んだウィンドウ比率の実装

上流には、宣言だけ写して実装は持っていなかったものが二つある。今回は本物の実装を取り込んだ：

- ウィンドウを整数ステップの比率で保つ：上流 `de3b20bd`（32 ファイル、+2,879 行）。取り込んだのはそのコミット時点のツリーで、合計 38 ファイル。`crates/reims-vgpu-window` のジオメトリ、各ネイティブバックエンド、`shape_checks` がすべて入れ替わった。
- 起動時の scanout をダーティ書き込みで描き直す：上流 `ddf1b04f` の実装は `de3b20bd` のツリーには**存在しない**（二本のブランチで、後者は前者にマージされていない）。そのため今回は `scanout_written` の宣言だけを残した（`reims_vgpu.h` 397 行、`graphics.rs` 333 行）。QEMU のビルドとコールバック登録に必要なだけで、ホスト側の描き直しロジックは空のまま。

取り込み時にはまった二点：

1. `reims-vgpu-window/src/lib.rs` の `mod icon;` に対応するファイルが無かった。アイコンモジュールは上流が 12-08 の夜に足したもので、`src/icon.rs` と `icon/*.png` を一緒に取ってきた。
2. `crates/reims-vgpu/src/graphics.rs` を `de3b20bd` 版のまま取ると、こちらのツリーにまだ無い `refused::Cause`、`limit_host_memory`、`Pool::new(guest_ram)` を参照する（12-08 22:31 以降のメモリ関連の変更）ので通らない。最終的に取ったのは `8b6ad7bb`（12-07 17:13）版：`copy_counts` は既にあり、メモリの変更はまだ来ていないのでビルドできる。`graphics/tests.rs` も同じ版。

検証（実行ディレクトリの exe を差し替え、同じ macOS ゲストでビルドし直して実行）：

```
BUILD_STATUS: 4
TRACE_STATUS: 4
HIT_DISTANCE: 1.000
HIT_PRIMITIVE: 0
BUILD_PROVEN: hit the triangle at distance ~1
```

ライブラリ成果物：`libreims_vgpu.a` 295,267,008 B、`libreims_vgpu.dll` 179,622,400 B、`reims_vgpu.h` 76,896 B。QEMU の再リンクは 255,936,512 B。

## 八、2026-12-12 に続けて取り込んだ「Shared プールをゲストの RAM で上限を切る」

上流 `a6db15eb`（12-08 22:31、`:bug: Bound the guest''s Shared pool by the guest''s RAM`、16 ファイル / +312 −97）が解いた問題は具体的だ。プールの範囲はもともと「GPU の全メモリヒープの合計」で、このマシンでは **23,843 MiB**。ドライバは拒否しないので、8 GiB のゲストがホストのメモリを食い尽くせた（上流は RTX 2080 で、8 GiB のゲストが 23.7 GiB の host-visible を取得し、最後は OOM killer に VM を殺されたと計測している）。変更後の範囲は `min(ヒープ合計, ゲスト RAM)` で、超える要求は「範囲に空きが無い」として拒否され、ゲストの bundle は nil に落ちる。

取り込み方：`pool.rs`、`pool/takes.rs`、`pool/tests.rs`、`graphics/tests.rs`、`decode/managed.rs`、`decode/fuzz.rs` の六ファイルは上流版を丸ごと取る。`graphics.rs` は丸ごと上書きできない（こちらの版は `8b6ad7bb`、12-07 17:13）ので、四か所だけ手でマージした：

1. `pool_range` に `guest_ram: Option<u64>` を追加し、`room.sized(heaps, guest_ram)`、警告文を "the pool may take" に変更；
2. `guest_ram` の計算を `device_info` の前から `memory_heaps` の後ろへ移動（プールが使うため）；
3. プールの起動ログに `at most the guest's N MiB of RAM` を追加；
4. `Pool::new(range, guest_ram, host, now, source)` に引数を一つ追加。

ヘッダは触っていない（今回の上流はコメントだけの変更で、ABI は 1 バイトも変わっていない）。よって QEMU 側の変更も不要。

検証は `REIMS_VGPU_LOG=error,reims_vgpu::graphics=info` を付けた一時的な起動で行った（日常のスクリプトは error レベルなので info 行は見えない）。プールの行はこう出る：

```
pool: 8192 MiB of guest addresses at 0xac0000000, of 742400 MiB the host can give,
      for the GPU's 23843 MiB of memory heaps, at most the guest's 8192 MiB of RAM;
      its blocks are the GPU's own memory
```

プールは 23,843 MiB から 8,192 MiB に圧縮された。同じゲストで `mtas_query` をビルドし直して再実行：`HIT_DISTANCE: 1.000`、`HIT_PRIMITIVE: 0`、`BUILD_PROVEN: hit the triangle at distance ~1`。レイトレースは後退していない。ライブラリ `libreims_vgpu.a` 295,269,924 B、`.dll` 179,615,744 B。QEMU の再リンクは 255,929,856 B。

同じ批次の上流コミットで**取り込まなかった**ものは、理由をここに残す。後で同じ議論を繰り返さないため：

- `128cd597`（Private のオーバーフローをゲスト RAM で上限を切る）：`rt_platform/device.rs` と `DeviceOptions::host_memory_limit` を触る必要があり、ちょうどレイトレースのパッチの経路上に乗る。Shared の上限を切った後の実際の水位を見てから決める。
- `0e85c35c`（ホスト側の拒否理由をゲストへ渡す）：`PAGES_BUFFER_ADDRESS` の wire ヘッダ文言を変える必要があり、QEMU 側と option ROM の記録も追随しなければならない。単機の私用ではエラーコードが無いだけ。
- `be188d7e`（autorelease リーク）、`48634183`（プール満杯時に誤ったピクセルを返さない）：どちらも「プールが満杯になった後の挙動が正しいか」の話で、前提としてまずプールの上限が要る。実際に上限へ当たってから扱う。
- `d2794e05`（コンテキストを跨いだ pin の混線）：二つのゲストプロセスが互いの Private ブロックへ pin しないと発火しない。現在の検証も日常も単一プロセス・単一コンテキスト。
