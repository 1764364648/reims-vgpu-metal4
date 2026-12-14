Languages: [中文](build.md) · [English](build.en.md) · [日本語](build.ja.md) · [한국어](build.ko.md) · [Deutsch](build.de.md) · [Español](build.es.md) · **Français**

# Compiler et publier

Ce dépôt ne contient que des patches de code source et de la documentation. Les binaires ne vont pas dans git : un seul artefact pèse de 179 Mo à 295 Mo, ce n'est pas la vocation de git.

## Chaîne d'outils (vérifiée sur cette machine)

- Rust `nightly-2026-11-03`, cible de livraison Windows `x86_64-pc-windows-gnullvm` (voir `rust-toolchain.toml`)
- `C:\msys64\clang64\bin` doit être dans le `PATH` ; c'est là que se trouvent `clang`, `lld`, `ninja`, `meson`
- La chaîne msvc par défaut ne convient pas : elle échoue avec `linker link.exe not found`

## 1. Compiler la bibliothèque hôte

```powershell
$env:PATH='C:\msys64\clang64\bin;C:\Users\Admin\.cargo\bin;'+$env:PATH
cd D:\ReimsGo\rv-src\reims-vgpu-master
cargo +nightly-2026-11-03-x86_64-pc-windows-gnullvm xtask dist
```

Les artefacts atterrissent dans `target\dist-vulkan\` : `lib\libreims_vgpu.a` (295 011 564 o), `lib\libreims_vgpu.dll` (179 436 544 o), `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

## 2. Compiler QEMU (sans toucher au code source)

Côté QEMU, rien à modifier : `hw/display/reims-graphics-pci.c` utilise telle quelle la `reims_vgpu.h` pointée par pkg-config. Il suffit que l'en-tête de la bibliothèque porte les surfaces de ratio de fenêtre et de callback scanout pour que ça compile.

```bash
export PATH=/clang64/bin:/usr/bin:$PATH
export PKG_CONFIG_PATH=/d/ReimsGo/rv-src/reims-vgpu-master/target/dist-vulkan/lib/pkgconfig
cd /d/ReimsGo/_upstream/qemu-src
../configure --target-list=x86_64-softmmu -Dreims_vgpu=enabled --disable-docs --disable-guest-agent --disable-werror
cd build-reims && ninja qemu-system-x86_64.exe
```

Deux pièges :

- `-Werror` meurt sur `atfork_depth set but not used` dans `util/rcu.c`, donc `--disable-werror` est obligatoire
- Un `ninja` complet s'arrête sur un `pread` Windows non déclaré dans `tests/qtest/pflash-cfi01-test.c`, sans rapport avec le programme principal ; ne compilez que la cible exe

## 3. Note sur l'ABI (important)

`RvgGraphicsCallbacks` et `RvgWindowConfig` utilisent tous deux `struct_size` comme garde de version. Cette version ajoute trois surfaces :

- `RVG_WINDOW_RATIO_STEP_MAX` (256)
- `RvgWindowConfig.ratio_width` / `ratio_height`
- `RvgGraphicsCallbacks.scanout_written` (`RvgGraphicsScanoutWrittenFn`)

La bibliothèque et QEMU doivent donc être remplacés par paire, compilés contre la même `reims_vgpu.h` ; sinon les tailles divergent et la création est refusée.

## 4. Publication des binaires

Distribués en pièces jointes GitHub Release, jamais dans git : `libreims_vgpu.a` (pour lier QEMU statiquement), `libreims_vgpu.dll`, `qemu-system-x86_64.exe` (255 746 048 o).

## 5. Installation du pilote côté invité

```bash
cd /tmp/R5/guest/bundle && make bundle
printf '%s\n' a252775517 | sudo -S cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Vérifiez ensuite avec `cmp -s`. Non signé, il se charge quand même (`codesign` renvoie `Operation not permitted` sur ce chemin système).

## 6. Scripts en une passe

Les deux sections ci-dessus sont figées en scripts, tous deux réellement exécutés et vérifiés sur cette machine :

- `scripts/build-lib.ps1` — fixe le `PATH`, lance `xtask dist`, vérifie les quatre artefacts, contrôle les trois nouvelles surfaces d'API dans l'en-tête
- `scripts/build-qemu.sh` — vérifie l'ABI, lance configure (avec `--disable-werror`), ne compile que la cible exe

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir D:\ReimsGo\rv-src\reims-vgpu-master
```

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Sortie attendue : quatre lignes pour la bibliothèque, dont `OK lib\libreims_vgpu.a 295011564 B` ; pour QEMU `ABI 检查通过` (contrôle ABI passé), `ninja: no work to do`, et un exe de `255746048 B`.

## 7. L'implémentation du ratio de fenêtre reprise de l'amont le 2026-12-12

L'amont avait deux choses dont nous n'avions copié que la déclaration, sans l'implémentation. Cette fois la vraie implémentation a été reprise :

- Maintenir la fenêtre à des ratios en pas entiers : amont `de3b20bd` (32 fichiers, +2 879 lignes). Ce qui est repris, c'est l'arbre à ce commit, 38 fichiers au total ; la géométrie de `crates/reims-vgpu-window`, tous les backends natifs et `shape_checks` ont été remplacés.
- Redessiner le scanout au démarrage sur écriture sale : l'implémentation de l'amont `ddf1b04f` **n'existe pas** dans l'arbre de `de3b20bd` (deux branches, la seconde n'a jamais été fusionnée dans la première). Seule la déclaration `scanout_written` a donc été conservée (`reims_vgpu.h` ligne 397, `graphics.rs` ligne 333), pour que QEMU compile et enregistre le callback ; la logique de redessin côté hôte reste vide.

Deux points qui ont fait mal lors de la reprise :

1. `reims-vgpu-window/src/lib.rs` avait `mod icon;` sans fichier derrière — le module d'icônes n'a été ajouté en amont que le soir du 12-08, donc `src/icon.rs` et `icon/*.png` ont été repris avec.
2. Reprendre `crates/reims-vgpu/src/graphics.rs` directement dans la version `de3b20bd` référencerait `refused::Cause`, `limit_host_memory` et `Pool::new(guest_ram)`, que notre arbre n'avait pas encore (ce sont les changements mémoire d'après le 12-08 22:31), et ne compilerait pas. La version finalement reprise est `8b6ad7bb` (12-07 17:13) : `copy_counts` y existe déjà, les changements mémoire ne sont pas encore arrivés, ça compile. `graphics/tests.rs` vient de la même version.

Vérification (après remplacement de l'exe du répertoire d'exécution, recompilé et lancé sur le même invité macOS) :

```
BUILD_STATUS: 4
TRACE_STATUS: 4
HIT_DISTANCE: 1.000
HIT_PRIMITIVE: 0
BUILD_PROVEN: hit the triangle at distance ~1
```

Artefacts de la bibliothèque : `libreims_vgpu.a` 295 267 008 o, `libreims_vgpu.dll` 179 622 400 o, `reims_vgpu.h` 76 896 o ; QEMU réédité à 255 936 512 o.

## 8. Le 2026-12-12, reprendre en plus « borner le pool Shared par la RAM de l'invité »

L'amont `a6db15eb` (12-08 22:31, `:bug: Bound the guest''s Shared pool by the guest''s RAM`, 16 fichiers / +312 −97) résout un problème très concret : l'étendue du pool était auparavant « tous les heaps mémoire du GPU additionnés », soit **23 843 MiB** sur cette machine ; le pilote ne refusait pas, donc un invité de 8 GiB pouvait manger la mémoire de l'hôte (l'amont a mesuré sur une RTX 2080 qu'un invité de 8 GiB obtenait 23,7 GiB de host-visible et que le OOM killer finissait par tuer la VM). Après le changement, l'étendue est `min(somme des heaps, RAM de l'invité)`, les demandes au-delà sont refusées comme « pas de place dans l'étendue », et le bundle de l'invité retombe à nil.

Mode de reprise : six fichiers — `pool.rs`, `pool/takes.rs`, `pool/tests.rs`, `graphics/tests.rs`, `decode/managed.rs`, `decode/fuzz.rs` — repris en entier de l'amont ; `graphics.rs` ne peut pas être écrasé en entier (notre version est `8b6ad7bb`, 12-07 17:13), quatre endroits ont donc été fusionnés à la main :

1. `pool_range` gagne un paramètre `guest_ram: Option<u64>`, `room.sized(heaps, guest_ram)`, et le texte d'avertissement devient « the pool may take » ;
2. le calcul de `guest_ram` passe d'avant `device_info` à après `memory_heaps` (parce que le pool en a besoin) ;
3. le log de démarrage du pool imprime en plus `at most the guest's N MiB of RAM` ;
4. `Pool::new(range, guest_ram, host, now, source)` gagne un paramètre.

L'en-tête n'a pas bougé (cette fois l'amont n'a changé que des commentaires, pas un octet d'ABI), donc rien à modifier côté QEMU.

La vérification s'est faite avec un démarrage ponctuel en `REIMS_VGPU_LOG=error,reims_vgpu::graphics=info` (le script quotidien tourne au niveau error et ne montre pas les lignes info) ; la ligne du pool donne :

```
pool: 8192 MiB of guest addresses at 0xac0000000, of 742400 MiB the host can give,
      for the GPU's 23843 MiB of memory heaps, at most the guest's 8192 MiB of RAM;
      its blocks are the GPU's own memory
```

Le pool est passé de 23 843 MiB à 8 192 MiB. `mtas_query` recompilé et relancé sur le même invité : `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`, `BUILD_PROVEN: hit the triangle at distance ~1` — le ray tracing n'a pas régressé. Bibliothèque `libreims_vgpu.a` 295 269 924 o, `.dll` 179 615 744 o ; QEMU réédité à 255 929 856 o.

Les commits amont du même lot qui n'ont **pas** été repris figurent ici avec leur raison, pour ne pas refaire le débat plus tard :

- `128cd597` (borner le débordement Private par la RAM de l'invité) : demande de toucher `rt_platform/device.rs` et `DeviceOptions::host_memory_limit`, précisément sur le chemin du patch ray tracing ; voir d'abord le niveau réel après le bornage Shared, puis décider.
- `0e85c35c` (transmettre à l'invité la raison du refus de l'hôte) : demande de changer le texte d'en-tête wire `PAGES_BUFFER_ADDRESS`, et QEMU comme l'enregistrement option ROM devraient suivre ; en usage personnel mono-machine, il ne manque que le code d'erreur.
- `be188d7e` (fuite autorelease), `48634183` (ne pas répondre le mauvais pixel quand le pool est plein) : tous deux sont des questions « le comportement est-il correct quand le pool est plein », qui supposent d'abord la borne du pool ; à traiter quand elle sera réellement atteinte.
- `d2794e05` (crosstalk de pin entre contextes) : ne se déclenche que si deux processus invités pinent dans les blocs Private l'un de l'autre ; la vérification et l'usage quotidien sont mono-processus, mono-contexte.
