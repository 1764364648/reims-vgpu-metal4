Languages: [中文](compile-cache.md) · [English](compile-cache.en.md) · **日本語** · [한국어](compile-cache.ko.md) · [Deutsch](compile-cache.de.md) · [Español](compile-cache.es.md) · [Français](compile-cache.fr.md)

# コンパイルキャッシュ：再起動のたびにコールドコンパイルしない

## 問題

Sponza 2K / 256 spp は仮想マシン内で約 80 秒で終わるが、再起動後の初回実行は 240 秒以上かかり、増えた時間はすべてシェーダのコンパイルに費やされている。レンダリング自体はボトルネックではない。

## 三つの根本原因

**1. 起動スクリプト自体がキャッシュを退避させていた。** `restart.ps1` は起動のたびに `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt` を丸ごと `rt-old-75` に改名し、`stages/`（コンパイラ生成物）と `pipelines-<UUID>`（ドライバのパイプラインキャッシュ）を一緒に捨てていた。そのため毎回ゼロからコンパイルしていた。

**2. 上流の Windows ブランチのクォータ計算式に欠陥がある。** `os/compile_helper/windows.rs` にて：

```rust
let charged = status.ullTotalPageFile.saturating_sub(status.ullAvailPageFile);
(status.ullAvailPhys).min(status.ullTotalPhys.saturating_sub(charged))
```

`charged` はコミットチャージ（ページファイルを含む。実測 43.2 − 6.5 = 36.7 GB）で、物理メモリ 31.2 GB より大きいため、`ullTotalPhys.saturating_sub(charged)` は飽和して 0 になる。結果として helper の room = 0 MiB、cap = 0 MiB となり、起動直後に `OverRoom { bytes: 1208320, cap: 0 }` で落とされ、すべてメインプロセス内の直接コンパイルに戻り、コールド実行が 325 秒になる。

減数をコミット上限（ページファイル総量）に変える：

```rust
(status.ullAvailPhys).min(status.ullTotalPageFile.saturating_sub(charged))
```

room は 4832 MiB、cap は 3072 MiB になり、10 個の helper すべてが正常終了する（ピーク 1560 MiB）。

**3. 座席クォータが helper 一つ分しかなかった。** `seat_cap` を `(0, Some(room)) => ceiling.min(room)` から `Some(room) => ceiling.min(room / 2)` に変え、二つの helper が並行できるようにした。実測では `takes a seat beside` のカウントは依然 0（ゲストは `newComputePipelineState` の戻りを同期的に待つため、ホストが同時に持つ SPIR-V は一つだけ）で、並列化は効いていないが、この変更自体は無害なので残す。

## データ

| シナリオ | 所要時間 |
| --- | --- |
| 直接コンパイル、クォータ欠陥未修正（cap 0） | 325 s |
| helper チェーン、クォータ修正後の初回コールド充填 | 324.81 s |
| 同じ exe の二回目（キャッシュ温） | 83.66 s |
| stamp 変更後の再起動初回 | 84.58 s |
| 再検証 | 98.80 s |
| 直近のコールド充填 | 101.84 s（Sample0 6.57 s） |

stage 別の内訳（stages を消し、ドライバキャッシュは残す）：10 回の充填で合計 4.84 s、うち device（NVIDIA が ISA をコンパイル）0.56 s、compile（metal2vulkan が SPIR-V を構築）1.58 s、残り（helper 起動／パイプライン／書き出し）約 2.7 s。単一サンプル weight 514780 は合計 613 ms、weight 190132 は合計 362 ms。

結論：初回充填は約 100 秒（helper の起動を含む）。その後、同バージョンで再起動した場合の初回は 85〜100 秒で安定し、純粋なレンダリングは約 80 秒。残る差は主にドライバ側の初回 ISA コンパイルで、ここは変えられない。

## スクリプトの変更

`scripts/restart-cache.ps1`：

- `opencore.qcow2` の更新時刻を stamp に使い、バージョンが変わらなければ `rt` ディレクトリを保持する（`rt-old-75` はもう作らない）。
- 保持と同時に `stages/` と `pipelines-*` を `rt-cache-backup` に更新する。
- `rt` ディレクトリが消えている、または存在しない場合は、バックアップから復元してから起動する。
- exe だけを変えても stage キャッシュは消さない。opencore が変わったときだけ新バージョンと判定する。

## キャッシュパッケージ

`stages/` 10 ファイル 32 MB + `pipelines-<UUID>` 4 MB、圧縮後 35 MB：

https://aka.doubaocdn.com/s/h7DMGa7x3i

`%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt\` に展開して戻せば初回のコールドコンパイルを飛ばせる。`pipelines-*` は GPU の UUID とドライバのバージョンに紐づくため、カード交換やドライバ更新で自動的に無効になる（落ちるのではなく、一度だけ再コンパイルする）。`stages/` は内容アドレス式で、マシンをまたいでも使える。

## パッチ

`patches/compile-cache.patch` は二箇所、`crates/reims-vgpu-vulkan` に対して：

```
git apply -p1 patches/compile-cache.patch
```

適用後に `cargo xtask dist` で作り直し、exe と `reims-vgpu-compile.exe` を差し替える。
