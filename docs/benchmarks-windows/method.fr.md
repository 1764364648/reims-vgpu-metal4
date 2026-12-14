Languages: [中文](method.md) · [English](method.en.md) · [日本語](method.ja.md) · [한국어](method.ko.md) · [Deutsch](method.de.md) · [Español](method.es.md) · **Français**

# Installer, démarrer et tester

Ce document s'adresse à qui possède ce dépôt et veut installer sa propre machine et la faire tourner une fois. La partie installation ne donne que le chemin le plus court ; les détails sont dans `docs/build.md`. La partie test prend Geekbench comme exemple et fournit des commandes reproductibles.

## 0. L'ensemble se compose de trois pièces

1. **Bibliothèque hôte** `libreims_vgpu.dll` / `libreims_vgpu.a` et l'en-tête `reims_vgpu.h` : le périphérique graphique et le backend Vulkan sont ici.
2. **QEMU** : sans modification du code source, il ne fait que lier cette bibliothèque et reconnaître le périphérique `reims-graphics-pci`.
3. **Bundle du pilote invité** `reims-graphics.bundle` : installé dans un chemin système de l'invité macOS, il remplace le pilote graphique d'Apple.

Les trois doivent aller ensemble : bibliothèque et QEMU sont compilés contre la même `reims_vgpu.h`, le bundle parle le même protocole wire, et si l'un d'eux change de version, les deux autres doivent suivre (c'est exactement le garde de version `struct_size` décrit à la section 3 de `docs/build.md`).

## 1. Installation : trois étapes

### 1.1 Compiler la bibliothèque hôte et QEMU (sur l'hôte)

```powershell
# Bibliothèque hôte : les artefacts arrivent dans target\dist-vulkan\
pwsh -File scripts\build-lib.ps1 -SrcDir <votre répertoire source reims-vgpu>
```

```bash
# QEMU : lie la bibliothèque tout juste compilée, compile seulement l'exe
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Les deux scripts fixent leur propre `PATH`, vérifient les surfaces d'ABI et contrôlent la taille des artefacts. Les commandes écrites à la main et les pièges rencontrés (`--disable-werror` est obligatoire) sont aux sections 1 et 2 de `docs/build.md`.

### 1.2 Installer le pilote invité (dans l'invité)

```bash
cd <dépôt>/guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
sudo cmp -s build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics && echo SAME
```

`cmp -s` doit renvoyer `SAME`. Sur ce chemin, `codesign` signale `Operation not permitted` ; non signé il se charge quand même, ignorez-le.

### 1.3 Vérifier que c'est installé

Après redémarrage de l'invité, si un bureau apparaît dans la fenêtre de l'hôte et que la GPU n'est plus un modèle Apple dans les `Informations système`, les trois pièces sont reliées. Si rien n'apparaît, regardez d'abord le log hôte (`qemu-launch.log`, chemin donné par la redirection du script de démarrage), puis faites un démarrage avec `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'`.

## 2. Démarrer la machine virtuelle

Les paramètres de démarrage sont figés dans `scripts/launch-qemu.cmd`, les principaux :

```
-machine q35,sata=off,memory-backend=ram,max-ram-below-4g=1G
-accel whpx,nested-virt=off
-cpu "Skylake-Client-noTSX-IBRS,kvm=on,vendor=GenuineIntel,+invtsc,sha-ni=on,vaes=on,+ssse3,+sse4.2,+popcnt,+avx,+aes,+xsave,check"
-smp 6,sockets=1,cores=6,threads=1
-m 8192M
-device reims-graphics-pci,displays=4,connected=1,resolution=2560x1440
-netdev user,id=net0,ipv6=off -device virtio-net-pci,netdev=net0,mac=52:54:00:23:fc:59
```

**À propos du CPU (important) :**

- Le nom de modèle dans `-cpu` doit être un nom Intel (ici `Skylake-Client-noTSX-IBRS` plus une série de bits de fonctionnalités) pour que macOS accepte cette machine. **Mais ce n'est que le modèle montré au système, sans rapport avec votre CPU physique** — n'y mettez pas le modèle de votre propre machine.
- **N'ajoutez pas `model-id=…`.** Avec lui, « À propos de ce Mac » côté invité et la page de résultats du benchmark affichent cette chaîne telle quelle, ce qui se lit comme « le CPU de cette machine virtuelle est XX » et induit en erreur ; le script de démarrage d'origine l'avait, il a depuis été retiré. Si vous écrivez quelque chose, mettez le vrai nom de votre machine, ne copiez pas celui d'un autre.
- `-smp 6` est « combien de vCPU l'invité reçoit », à ajuster selon vos cœurs physiques. Cela influence le score : remesurez après modification et ne mélangez jamais des conditions dans un même tableau.

Les autres paramètres (OVMF, OpenCore, disques, SMBIOS) constituent le minimum pour que macOS démarre ; remplacez les chemins par les vôtres. Les paramètres actuels n'ont **pas de répertoire partagé** (ni virtiofs ni 9p), invité et hôte ne peuvent donc échanger des fichiers que par le réseau.

## 3. Installer Geekbench dans l'invité

```bash
mkdir -p ~/gb6
curl -L -o ~/gb6/gb.zip https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip
# Content-Length attendu = 310,927,815
unzip -q ~/gb6/gb.zip -d ~/gb6
```

Le site officiel `geekbench.com/download/mac/` renvoie 403 sur certains réseaux, le lien direct CDN ci-dessus est donc plus fiable. Geekbench 7 s'installe de la même façon, seul le numéro de version du lien change.

## 4. Contourner les deux boîtes de dialogue du premier lancement

```bash
defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true
defaults read com.primatelabs.Geekbench6      # on doit voir AgreedToEULA = 1
```

Si une fenêtre de bienvenue/licence apparaît encore, cliquez sur **Later** pour utiliser la version gratuite ; cela n'affecte pas le score.

## 5. Utilisation : lancer une mesure

Par l'interface :

1. Ouvrir la page GPU, basculer `GPU API` de `OpenCL` à `Metal`.
2. Cliquer sur `Run GPU Benchmark`.

Équivalent en ligne de commande :

```bash
~/gb6/Geekbench\ 6.app/Contents/MacOS/Geekbench\ 6 --compute Metal
```

Un passage dure environ 60 secondes et se termine par un log de cette forme :

```
Finished benchmark run
Run completed with document
Results upload finished with view URL: https://browser.geekbench.com/v6/compute/<id>
```

## 6. Comment lire le résultat et le récupérer

- **Seuls comptent les chiffres d'une même machine, d'un même build et des mêmes paramètres de démarrage.** Changer le nombre de vCPU, la version de macOS ou celle du pilote revient à changer de conditions : impossible de les comparer dans un même tableau.
- **Une page de résultats téléversée n'est pas une preuve matérielle** : le modèle et le nom de CPU affichés sont ce que l'invité a déclaré au moment de l'envoi, sans lien avec le matériel réel de l'hôte ; pour une citation publique, le score et les conditions suffisent.
- L'invité n'a pas de répertoire partagé : sortez les images ou les logs par le réseau (ouvrez ssh ou scp dans l'invité), ou capturez simplement la fenêtre de l'hôte.
- Après un passage, notez au moins quatre choses : le score, la valeur de `-smp`, la version du pilote/QEMU et la version de macOS.
