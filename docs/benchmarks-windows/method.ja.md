Languages: [中文](method.md) · [English](method.en.md) · **日本語** · [한국어](method.ko.md) · [Deutsch](method.de.md) · [Español](method.es.md) · [Français](method.fr.md)

# インストール、起動、テストの方法

この文書は「このリポジトリを手に入れて、自分で一台入れて一度動かしてみたい」人向けに書いている。インストールの部分は最短の道だけを書き、細部は `docs/build.md` にある。テストの部分は Geekbench を例に、再現できるコマンドを示す。

## 0. これは三つの部品でできている

1. **ホスト側ライブラリ** `libreims_vgpu.dll` / `libreims_vgpu.a` とヘッダ `reims_vgpu.h`：グラフィックスデバイスと Vulkan バックエンドはここにある。
2. **QEMU**：ソースは無変更で、上のライブラリをリンクし、`reims-graphics-pci` というデバイスを認識するだけ。
3. **ゲスト側ドライバ bundle** `reims-graphics.bundle`：macOS ゲストのシステムパスに入れて、Apple のグラフィックスドライバを置き換える。

三つは組で揃わなければならない。ライブラリと QEMU は同じ `reims_vgpu.h` でビルドし、bundle は同じ wire プロトコルで話す。どれか一つの版が変われば、他の二つも追随する必要がある（`docs/build.md` の第三節にある `struct_size` のバージョンガードがそれ）。

## 1. インストール：三ステップ

### 1.1 ホスト側ライブラリと QEMU をビルドする（ホストで行う）

```powershell
# ホスト側ライブラリ：成果物は target\dist-vulkan\
pwsh -File scripts\build-lib.ps1 -SrcDir <あなたの reims-vgpu ソースディレクトリ>
```

```bash
# QEMU：いまビルドしたライブラリをリンクし、exe だけをビルド
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

両スクリプトは自分で `PATH` を設定し、ABI の面を確認し、成果物のサイズを検証する。手書きのコマンドと踏んだ罠（`--disable-werror` は必須）は `docs/build.md` の第一、二節にある。

### 1.2 ゲスト側ドライバを入れる（ゲスト内で行う）

```bash
cd <リポジトリ>/guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
sudo cmp -s build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics && echo SAME
```

`cmp -s` は必ず `SAME` を返すこと。このパスでは `codesign` が `Operation not permitted` を返すが、unsigned でも読み込まれるので気にしない。

### 1.3 入ったことを確認する

ゲストを再起動した後、ホストのウィンドウにデスクトップが出て、`システム情報` の GPU が Apple の型番でなくなっていれば、三つの部品がつながっている。出てこない場合はまずホストのログ（`qemu-launch.log`、パスは起動スクリプトのリダイレクト先）を見て、次に `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` で情報付きのログを一度取る。

## 2. 仮想マシンの起動

起動パラメータは `scripts/launch-qemu.cmd` に固定されている。要点は次のとおり：

```
-machine q35,sata=off,memory-backend=ram,max-ram-below-4g=1G
-accel whpx,nested-virt=off
-cpu "Skylake-Client-noTSX-IBRS,kvm=on,vendor=GenuineIntel,+invtsc,sha-ni=on,vaes=on,+ssse3,+sse4.2,+popcnt,+avx,+aes,+xsave,check"
-smp 6,sockets=1,cores=6,threads=1
-m 8192M
-device reims-graphics-pci,displays=4,connected=1,resolution=2560x1440
-netdev user,id=net0,ipv6=off -device virtio-net-pci,netdev=net0,mac=52:54:00:23:fc:59
```

**CPU について（重要）：**

- `-cpu` の型名は Intel のものでなければならない（ここでは `Skylake-Client-noTSX-IBRS` に特性ビットの列）。そうでないと macOS がこのマシンを認めない。**ただしこれはシステムに見せる型名で、あなたの物理 CPU とは無関係**。自分の型名をここに書かないこと。
- **`model-id=…` を足さないこと。** 足すとゲストの「この Mac について」とベンチマークの結果ページにその文字列がそのまま表示され、「この仮想マシンの CPU は XX」に見えて読み手を誤らせる。元の起動スクリプトには付いていたが、いまは削除済み。書くなら自分のマシンの実名を書き、他人のものを写さない。
- `-smp 6` は「ゲストに与える vCPU 数」。物理コア数に合わせて変える。この値はスコアに影響するので、変えたら再測定し、条件を混ぜて比べない。

残りのパラメータ（OVMF、OpenCore、ディスク、SMBIOS）は macOS が起動するための最小構成で、自分のパスに置き換えればよい。現在のパラメータに**共有ディレクトリは無い**（virtiofs / 9p なし）。ゲストとホストのファイル交換はネットワーク経由だけ。

## 3. ゲストに Geekbench を入れる

```bash
mkdir -p ~/gb6
curl -L -o ~/gb6/gb.zip https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip
# 期待する Content-Length = 310,927,815
unzip -q ~/gb6/gb.zip -d ~/gb6
```

公式サイト `geekbench.com/download/mac/` は一部のネットワーク環境で 403 を返すので、上の CDN 直リンクのほうが安定する。Geekbench 7 も同じ手順で、リンク内の版番号を変えるだけ。

## 4. 初回起動の二つのダイアログを迂回する

```bash
defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true
defaults read com.primatelabs.Geekbench6      # AgreedToEULA = 1 が見えるはず
```

まだようこそ／ライセンスのウィンドウが出る場合は **Later** を押して無料版を使えばよい。スコアには影響しない。

## 5. 使い方：一度ベンチマークを走らせる

GUI の場合：

1. GPU ページに入り、`GPU API` を `OpenCL` から `Metal` に切り替える。
2. `Run GPU Benchmark` を押す。

コマンドラインでの等価な方法：

```bash
~/gb6/Geekbench\ 6.app/Contents/MacOS/Geekbench\ 6 --compute Metal
```

一回およそ 60 秒。終了時のログはこうなる：

```
Finished benchmark run
Run completed with document
Results upload finished with view URL: https://browser.geekbench.com/v6/compute/<id>
```

## 6. 結果の読み方と持ち出し方

- **同じマシン、同じビルド、同じ起動パラメータでの数字だけを信じる**。vCPU 数、macOS の版、ドライバの版を変えたら条件が変わったということ。一枚の表に混ぜて比べない。
- **アップロードされた結果ページはハードウェアの証拠にならない**：ページ上の機種名と CPU 名は提出時にゲストが自分で申告した情報で、ホストの実ハードとは関係がない。公開で引用するときはスコアと条件で足りる。
- ゲストに共有ディレクトリは無いので、画像やログはネットワーク経由で持ち出す（ゲスト内で ssh か scp を開く）。ホストのウィンドウをそのまま撮るのも手。
- 一回走らせたら少なくとも四つを記録する：スコア、`-smp` の値、ドライバ／QEMU の版、macOS の版。
