# 不具合が出たときの聞き方：まずログを取る（最短 3 ステップ）

**現象の説明より先に、ログを出してください。** ログがあればどの層で起きているか（ホストの Vulkan バックエンド / ワイヤプロトコル / ゲストのドライバ / アプリ自体）をすぐ特定できます。無ければ推測になります。以下は速い順で、できるだけ全部添えてください。

## ステップ 1：ホスト側ログ（Windows、コマンド 1 本）

起動スクリプトは QEMU の stdout/stderr を `D:\ReimsGo\qemu-launch.log` にリダイレクトしているので、ログは常に残っています。より詳細なドライバログが欲しい場合は、起動前に環境変数を設定します：

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace が最も詳細（ただし巨大）
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

`host-tail.log` を添付してください。再現から失敗までが短時間なら、`qemu-launch.log` 全体の方が有用です。

## ステップ 2：ゲスト側ログ（macOS、2 つのうちどちらか）

最も手軽で、1 ファイルで送れる方法（管理者パスワードが必要）：

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

文字だけ見たい、まとめたくない場合：

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` は単一ファイルなのでそのまま添付できます。`rgfx-client.log` はプレーンテキストで本文に貼りやすいです。

## ステップ 3：実行したコマンドそのもの

レンダリング、プローブ、アプリの再現コマンドには末尾に `2>&1 | tee run.log` を付けてください。コマンド原文と出力が 1 ファイルに残ります。本リポジトリのレイトレーシング証明のように、1 コマンドで「何を実行したか」と「何が出たか」を同時に示せます：

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

## この 4 点を添えれば、追加の質問はほぼ不要

1. 構成：ゲストで `system_profiler SPDisplaysDataType` の出力（GPU 名、Metal バージョン、VRAM）、ホストの CPU / メモリ / Windows バージョン；
2. `host-tail.log` または `qemu-launch.log` 全体；
3. `rgfx.logarchive` または `rgfx-client.log`；
4. 再現手順：起動から失敗までの各コマンド。可能な限り最小のシーンに縮小してください（シーンが小さいほど特定が速い）。

この 4 点があれば、ほとんどの問題は 1 回で特定できます。ログが無いと試行錯誤になり、それが双方にとって一番遅い道です。
