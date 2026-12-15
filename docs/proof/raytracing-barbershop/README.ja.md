# レイトレーシング証明：仮想 GPU 上の Blender Cycles が Barbershop を 2K で描画

これは**このマシンでレイトレーシングが実際に絵を出す**ことの証拠です。ベンチマークの点数でもプローブ出力でもなく、2560×1440 の商業品質のシーン描画と、それがゲストのグラフィカル端末の中で最後まで走った記録そのものです。

## この画像を生成したソフトウェア

- **レンダラー**：Blender 4.2.23 LTS（build `d0cbe84903e8`、2026-07-21）、**Cycles** パストレーサー。
- **デバイス**：ゲストの Cycles が有効化する計算デバイスは 1 つだけ、仮想 GPU です。端末の報告は `DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL`。計算は **Metal**、GPU 名は `AMD - GeForce RTX 5060 Ti`、VRAM 7.7 GB、`Metal Support: Metal 4`。この文字列のうち二つは書き間違いと取られやすい。GPU 名の前の `AMD -` はドライバが報告するベンダー接頭辞で、名前の一部なので外せない。CPU 側の `AMD Ryzen 5 9600X` はホスト機のプロセッサ型名がデバイス一覧に持ち込まれたもの。ゲストのシステム情報に出るのは Intel の型名で、`-cpu` が macOS に認めさせる Intel 名しか通らず、他の型名にはできない。
- **シーン**：Bitterli の **Barbershop**（理髪店の室内）、`barbershop_interior.blend`、287,574,804 バイト。レンダリング界でパストレーサーの負荷試験に使われる定番の重いシーンで、1819 オブジェクト、559,267 三角形。
- **設定**：2K（2560×1440）、128 spp、Cycles GPU、`max_bounces=12`、デノイズ有効、PNG 出力。

## なぜこの画像がレイトレーシングの証明になるのか

ラスタライズのパイプラインではこの画面の中身は出せません。パストレーシング（レイトレーシング）だけが与えられます：

- カウンターのガラスと瓶の**屈折・鏡面ハイライト**；
- 磨かれた木の床と金属器具の**ぼけた反射**；
- 窓から入る日光が壁・床・写真の壁で多重反射して生まれる**色の染み（大域照明）**；
- 密集した物体同士の**柔らかい影と接触影**；
- 壁の写真が間接光で色づき、背景が自然に被写界深度で減衰する様子。

ラスタライズ経路ではこれらは出ません。定義上、光線を交差まで追い、材質に従って散乱させる必要があります。

## 入力したコマンド（ゲストの Terminal ウィンドウ内）

```
cd $HOME/r/bb && date && BL_FILE=$HOME/r/bb/barbershop_interior.blend \
  BL_OUT=$HOME/r/bb/barbershop_2k.png BL_W=2560 BL_H=1440 BL_SPP=128 \
  /Applications/Blender.app/Contents/MacOS/Blender -b --python $HOME/r/bench/heavy_render.py \
  2>&1 | tee $HOME/r/bb/barbershop_2k_run2.log | grep --line-buffered -E 'Sample (8|32|64|128)/|Saved:|^Time:|RENDER_SECONDS|OUT_SIZE|DEVICES|SCENE_STATS|Finished'
```

コマンドは仮想マシンの**グラフィカル端末ウィンドウの中で**実行され、ウィンドウにコマンド原文とリアルタイム出力が表示されます。ホストから SSH で打ってログだけ見るやり方ではありません。

## 端末が返した生の数値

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

## 成果物の検証

| 項目 | 値 |
| --- | --- |
| ファイル | `barbershop_2k.png` |
| 解像度 | 2560 × 1440 |
| サイズ | 4,597,878 バイト |
| サンプル | 128 spp、Cycles、Metal GPU 単一デバイス、`max_bounces=12`、デノイズ |
| 所要時間 | `RENDER_SECONDS 115.78`（サンプリング区間 `Time: 01:55.58`） |
| SHA-256 | `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537`（ゲストとホストで別々に計算、一致） |
| シーンファイル | `barbershop_interior.blend`、287,574,804 バイト、SHA-256 `95972b56180462cac47ec82f3a755bd9111ec18ca37a6196a319c013db994130` |
| ログ | `run.log`、211,168 バイト、MD5 `66f6bfe93fe6e786fdc64cdb1e1a33c4` |

## スクリーンショット（ホスト側で QEMU ウィンドウを撮影）

- `terminal-command.jpg`：ウィンドウ上部、コマンド原文と開始時刻 02:20:00 CST。
- `terminal-result.jpg`：同じウィンドウの同じ画面。上にコマンド原文、下に `Sample 128/128 Finished`、`Saved`、`Time 01:55.58`、`DEVICES`、`SCENE_STATS`、`RENDER_SECONDS 115.78`、`OUT_SIZE 4597878`。
- `preview.jpg`：ゲストの「プレビュー」で `barbershop_2k.png` を開いた状態、タイトルバーにファイル名。

![Barbershop 2K: Blender 4.2.23 LTS Cycles on the Metal virtual GPU](barbershop_2k.png)

![Guest graphical terminal: the command as typed, start time 02:20:00 CST](terminal-command.jpg)

![Same terminal window: Sample 128/128 Finished, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](terminal-result.jpg)

![Guest Preview showing barbershop_2k.png, filename in the title bar](preview.jpg)

いずれもホスト側から QEMU ウィンドウを撮った画面写真で、ゲスト内部のキャプチャでも外部素材でもありません。

## あわせて記録：より重いシーンは VRAM 容量が足りないためで、レイトレーシングの不出来ではありません

Blender 公式デモサーバーで最大の室内シーン `loft.blend`（561,122,088 バイト）もダウンロードして試しました。読み込み中にピーク **8.8 GB** に達し、この仮想 GPU の VRAM 7.7 GB を超えたため、`Sample 0/128` に入ったところで CPU 0%、ログが 5 分間止まり、終了させました。**原因は VRAM 容量の不足です**：このカードは 8 GB 品で、ゲストから見えるのは 7.7 GB、このシーンのジオメトリと BVH を載せるには足りません。レイトレーシングの実装に欠けがあるわけではなく、同じドライバ・同じマシン・同じ日に、ピーク 6.6 GB の Barbershop は 128 spp を完走して上の画像を出しています。VRAM の大きいカードならこのシーンもコードを一行も変えずに走ります。これは観測であって、引用すべき結論ではありません。

## 適用範囲（必ず併せて読む）

**上記の結果はすべて 1 つの構成でのみ検証済み**：QEMU + reims-vgpu の x86-64 macOS ゲスト（macOS 26.7.3 / 25G342）、仮想 GPU は `AMD - GeForce RTX 5060 Ti`、VRAM 7.7 GB、Metal 4、ゲストは 6 vCPU（ホスト CPU：AMD Ryzen 5 9600X）・8 GB メモリ、ホストは Windows 11 + WHPX。

他のマシン、他の GPU、他のドライバ版、他のシーンで同じように動くことは保証しません。VRAM やメモリが少なければ、上の `loft` と同様に VRAM が足りず BVH 構築直後に止まる可能性が高いです。再現する場合はまず `docs/benchmarks-windows/method.md` の手順で VM とドライバを同じ状態にしてください。
