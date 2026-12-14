Languages: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · **Français**

# reims-vgpu : faire tourner Metal sous Windows, et quels fichiers nous avons modifiés

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) est un GPU virtuel : grâce au pilote Vulkan du GPU hôte et à un pilote macOS maison, il offre à macOS x86-64 dans QEMU un affichage accéléré par le matériel.

Ce dépôt **ne contient pas le code source complet du projet amont**. Il contient cinq sortes de choses, chacune vérifiable par vous-même : les **fichiers que nous avons modifiés**, les **scores mesurés** que ces modifications ont produits sur un hôte Windows, les **scripts côté hôte** qui servaient à piloter cette machine virtuelle (il n'y avait alors pas de SSH, c'était le seul moyen d'entrer), les **artefacts de compilation** produits à partir du code (diffusés via les Releases, jamais dans git — voir « Artefacts de compilation » plus bas) et la **preuve aboutie du ray tracing** (une image 2K rendue par Blender Cycles, livrée avec la commande, la sortie du terminal, des captures d'écran et le hachage — voir [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md)).

**Chaque document ici existe en sept langues** (chinois / anglais / japonais / coréen / allemand / espagnol / français) ; n'importe quelle ligne ci-dessous vous y mène :

| Document | Sept langues |
| --- | --- |
| Compiler et publier (installation, compilation) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| Installer, démarrer et tester (comment lancer le benchmark) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| Détail du benchmark | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| Metal 4 sur cet appareil | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| Cache de compilation | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Liste des éléments Metal 4 non implémentés | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| Preuve du ray tracing (un rendu Blender) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| Quand quelque chose casse : comment demander (récupérer le journal en trois étapes) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

Fixez ces trois règles avant de lire la suite ; le reste du texte ne les répète pas et ne laisse rien à aller demander :

1. **Chaque chiffre ici a été mesuré en exécutant réellement sur une machine**, ni estimation ni citation du résultat d'un autre ; partout où un chiffre apparaît, la façon de l'obtenir apparaît avec lui (la commande exacte / le code de la sonde / le journal), avec hachage ou journal joint, de sorte qu'on peut revérifier point par point.
2. **Ce qui ne fonctionne pas est écrit comme ne fonctionnant pas.** Quelles classes `MTL4` sont des implémentations vides, quels points d'entrée refusent tout net, à quelle couche du protocole chacun se bloque : tout est listé ligne par ligne dans [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md) ; les scènes qui ne tournent pas (par exemple le `loft.blend` de 561 Mo demande 8,8 Go de VRAM alors que cette machine en a 7,7 Go, il se fige donc par manque de VRAM — un problème de capacité de la carte graphique, pas un échec du ray tracing) sont elles aussi écrites dans les documents, rien n'est caché.
3. **Toutes les conclusions ne valent que pour cette unique configuration** : un invité macOS x86-64 (macOS 26.7.3 / 25G342) sous QEMU + reims-vgpu, le GPU virtuel se présentant comme `AMD - GeForce RTX 5060 Ti`, 7,7 Go de VRAM, Metal 4, 6 vCPU, 8 Go de RAM, hôte Windows 11 + WHPX. Autre matériel, autre version de pilote, autre scène : aucune garantie. Avant de reproduire, mettez l'environnement dans le même état en suivant [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) (installation, démarrage et récupération des fichiers sont tous dans ce document).

**Ce projet est un ensemble de modifications bâties sur l'amont [reims-vgpu](https://github.com/steelbrain/reims-vgpu)** : l'amont est maintenu par steelbrain, et merci d'abord à l'auteur amont d'avoir transformé un GPU virtuel en projet open source utilisable et de l'avoir partagé publiquement — sans cela, ni les modifications, ni les mesures, ni la preuve aboutie ci-dessous n'existeraient. Notre travail consiste à avancer depuis cette base : faire passer Metal 4, amener la chaîne de ray tracing jusqu'à produire une image, et laisser chaque modification et chaque chiffre mesuré dans ce dépôt. L'installation et l'usage du projet amont lui-même suivent sa propre documentation.

## Comment l'installer et l'utiliser (suivez cet ordre)

Cette section donne le chemin le plus court : **qui veut seulement que ça tourne n'a rien à compiler**, et qui veut reproduire depuis le code compile en trois étapes. Les détails sont dans [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md) (installer et exécuter) et [docs/build.md](docs/build.md) (compiler et publier).

**Prérequis** : un hôte Windows 11 avec WHPX activé ; un invité QEMU capable de démarrer macOS (OVMF + OpenCore + un disque qcow2 — ce dépôt ne les fournit pas, prenez les vôtres) ; pour compiler vous-même, il faut en plus Rust `nightly-2026-11-03` et `C:\msys64\clang64\bin` dans le PATH (qui apporte `clang`, `lld`, `ninja`, `meson`).

**Voie A : sans compiler, utiliser directement ce qui est dans les Releases (la plus rapide)**

1. Téléchargez dans les Releases `qemu-system-x86_64.exe` (257 691 648 octets) et `reims-graphics.bundle.zip` (880 081 octets) ;
2. Installez le bundle dans l'invité (voir « installer le pilote invité » plus bas) ;
3. Prenez `scripts/launch-qemu.cmd` comme modèle, remplacez les chemins par les vôtres, démarrez.

**Voie B : compiler soi-même, trois étapes**

1. Bibliothèque hôte : `pwsh -File scripts\build-lib.ps1 -SrcDir <votre répertoire source reims-vgpu>`, les produits arrivent dans `target\dist-vulkan\` (`lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`) ;
2. QEMU : `/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh` — zéro modification du code, il ne fait que lier la bibliothèque ci-dessus ; `--disable-werror` est obligatoire, sinon un avertissement dans `util/rcu.c` tue la compilation ;
3. Installer le pilote invité :

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Trois choses à retenir : la bibliothèque et QEMU doivent être remplacés en paire compilée depuis le **même** `reims_vgpu.h` (`struct_size` sert de garde de version, un écart de taille est refusé à la création du périphérique) ; sur ce chemin système `codesign` signale `Operation not permitted` et une version unsigned se charge quand même, ignorez-le ; après redémarrage de l'invité, ce n'est que lorsque le bureau s'affiche et que l'Informations système montre le GPU comme `AMD - GeForce RTX 5060 Ti` avec `Metal Support: Metal 4` que les trois pièces sont raccordées.

**Démarrage et pilotage**

Les paramètres de démarrage sont figés dans `scripts/launch-qemu.cmd` ; en le recopiant, ne changez que trois chemins : le binaire QEMU et son répertoire share de `-L`, OVMF / OpenCore / disque sous `D:\ReimsVMs\mac`, et l'option ROM du périphérique graphique. Les paramètres clés sont `-accel whpx`, `-smp 6` (mettez votre nombre de cœurs physiques, et remesurez si vous le changez), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440`, `-display none`. Avec `-display none` il n'y a pas de fenêtre où cliquer : le clavier et la souris entrent dans l'invité via `scripts/vmclick.ps1` / `vmtype.ps1`, et les captures via QMP `screendump` — voir « Scripts côté hôte » plus bas. Il n'y a pas de répertoire partagé entre invité et hôte : les fichiers sortent par ssh / scp de l'invité.

**S'en servir : lancer un benchmark**

Installez Geekbench dans l'invité (`https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip` ; la page officielle renvoie 403 sur certains réseaux), lancez `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` pour sauter les deux premières boîtes de dialogue, puis lancez une fois avec `--compute Metal` — environ 60 secondes. Comment lire le score et les quatre choses à noter à chaque passage sont dans [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

**Si ça ne s'installe pas**

Ne décrivez pas d'abord le symptôme, donnez d'abord les journaux : hôte `qemu-launch.log` (ajoutez `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` avant le démarrage pour des lignes plus fines), invité `sudo log collect --last 10m`. La routine complète en trois étapes est dans [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## Combien de points cette machine a marqué

Environnement : macOS x86-64 26.7.3 (25G342), modèle `iMac20,1`, 6 vCPU, 8 Go de RAM, le GPU de l'invité se présentant comme `AMD - GeForce RTX 5060 Ti`, `Metal Support: Metal 4`, hôte Windows 11 + WHPX. L'épreuve est le calcul **Metal** de Geekbench 7 :

| Tour | Score |
| --- | --- |
| référence, cette compilation | 113,939 |
| état final de la configuration | 114,914 |
| même compilation, même jour, sans épinglage de cœurs | **117,956 — le plus haut mesuré sur cette machine** |
| tout le processus épinglé sur 0x555 | 101,215 (14,2 % de moins, annulé depuis) |

Le score ne dépend que de « la même compilation + les mêmes paramètres de démarrage » : le modèle de CPU est ce que les paramètres de démarrage montrent à macOS, pas le CPU physique de cette machine, et changer `-smp` change le score, donc seul le nombre de vCPU est écrit ici.

**Vers l'extérieur, seul Geekbench 7 est rapporté.** Geekbench 6.5.0 a tourné la veille : 109,598 avec l'hôte sous charge quotidienne, 133,342 après redémarrage — sans aucun changement de code entre-temps, un écart de 21,7 %. C'était l'état de l'hôte à ce moment-là, pas un score que d'autres peuvent reproduire ; ces deux chiffres restent donc dans `results.md` à titre de constat et ne sont pas proposés comme des chiffres que ce dépôt vous demande de croire.

Les scores détaillés, les champs de plateforme tels qu'enregistrés, la comparaison avec le camp Apple et quelles données ne se comparent pas d'une version de Geekbench à l'autre sont dans [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). **Comment installer, comment démarrer, comment s'en servir une fois installé** (compiler la bibliothèque hôte et QEMU, où va le pilote invité, comment préparer Geekbench, comment extraire le score) est dans [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Où se trouve l'interrupteur de Metal 4

L'invité lit `Metal Support: Metal 4` au lieu de Metal 3 grâce à trois modifications, chacune accompagnée dans le code d'un commentaire expliquant comment la retirer. Code et raisonnement dans [docs/metal4.md](docs/metal4.md) :

1. `lane()` dans `crates/reims-vgpu/src/graphics/device_info.rs` : marqué `METAL4-HOST-EXPERIMENT` — la table des familles de l'hôte répond « pris en charge » pour 5002.
2. `-supportsFamily:` dans `guest/bundle/src/RgfxMetalDevice.mm` : marqué `METAL4-EXPERIMENT` — avant de consulter la table, 5002 renvoie directement `YES`.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm` — implémente les classes `MTL4` (`MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder`, `MTL4RenderCommandEncoder`) au-dessus des encodeurs classiques et du protocole wire ; les pointeurs de fonction et les dispositions d'arguments sont toujours refusés ; les points d'entrée de création du ray tracing sont déjà raccordés (voir plus bas).

Pour rester en Metal 3, il suffit d'omettre ces trois fichiers lors de la copie de l'overlay.

Quelles classes `MTL4` sont de **vraies implémentations** (six : allocateur, command buffer, queue, argument table, encodeur de calcul, encodeur de rendu), quels points d'entrée **refusent tout net** (compilateur, archive, compteurs, dispositions d'arguments, tensor et ainsi de suite ; les bibliothèques dynamiques sont l'exception — `newDynamicLibrary:error:` et `newDynamicLibraryWithURL:error:` sont de vraies implémentations, et ne passent que si l'hôte signale `RGFX_FEATURE_DYNAMIC_LIBRARIES`), lesquelles sont des **implémentations vides qui acceptent sans rien faire**, et à quelle couche chacune se bloque — le protocole wire, le backend hôte ou une sémantique que seuls les objets privés d'Apple possèdent : **tout est écrit ligne par ligne dans [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md)**.

Le ray tracing mérite son propre paragraphe (mis à jour le 2026-12-12) : cette ligne est passée de « création seulement » à **des touches réelles**, toute la chaîne est raccordée.

- Backend Vulkan hôte `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` : la construction de triangles accepte désormais les octets de sommets CPU côté hôte, ce qui corrige la cause racine du « les triangles du client vivent en mémoire shared sans tampon Vulkan correspondant, donc `bytes copied 0` et la structure construite reste vide ».
- Quatre commandes wire 0x21f–0x222 (CREATE / BUILD / COPY / BUILD_INSTANCES) et leur décodage côté hôte.
- La classe d'objet `MTLAccelerationStructure` de l'invité et 4 points d'entrée de création (size, size+resourceIndex, descriptor, size+descriptor).
- Le `RgfxAccelerationStructureCommandEncoder` de l'invité est un **vrai encodeur**, pas un bouche-trou : il analyse la première géométrie triangulaire de `MTLPrimitiveAccelerationStructureDescriptor`, prend les ids d'objet, les décalages, `vertexStride`, `triangleCount`, `indexType` des tampons de sommets/indices, parcourt les indices pour trouver le vrai `max_vertex` quand ils sont lisibles, convertit `copy` et `copyAndCompact` en COPY et traite `refit` comme une construction complète.

Mesuré (invité macOS 26.7.3, `make bundle` avec 0 erreur, artefact 2 363 336 octets) : `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. Origine du rayon `(0.2, 0.2, 1.0)`, direction `(0, 0, -1)`, triangle `(0,0,0)-(1,0,0)-(0,1,0)`, distance géométrique exactement 1.0 — le nombre de touches est réel, pas une constante renvoyée.

Deuxième mesure sur la machine le 2026-12-12 (exécutée contre le paquet de pilotes réellement installé, pas contre une recompilation) : construction de niveau supérieur d'instance `TOP_SIZE: 4608` / `TOP_STATUS: 4` / `HIT_DISTANCE: 1.000` (touche un triangle à l'intérieur d'une instance à travers la TLAS) ; création sur tampon propre `NON_NIL` et `HIT 1.000` après construction ; réécriture de la taille compactée `COMPACTED_SIZE: 65536` ; création sur le tas `NON_NIL` avec `HEAP_BUILD_STATUS: 4`. **Le README précédent listait les quatre derniers comme « non faits » ; cette conclusion venait de l'instantané du code du 12-08 et est annulée par la mesure.**

Le même jour, un faux manque sur un bit de capacité a aussi été corrigé : `MTLDevice.supportsRaytracing` répondait toujours NO (`rt_platform/answers.rs` avait `Some(false)` en dur, et `lane()` dans `graphics/device_info.rs` le forçait de nouveau à false), alors que les structures pouvaient en réalité être construites et touchées depuis longtemps. Ce bit suit désormais le fait que `VK_KHR_acceleration_structure` est réellement activé, et la sonde invitée lit `SUPPORTS_RAYTRACING: 0 → 1` ; `supportsRaytracingFromRender` reste à false (les rayons émis depuis les fragments n'ont pas encore été mesurés). Les apps posent presque toujours ce bit en premier et prennent directement la voie raster sur un NO — d'où l'importance, plus grande que de combler des stubs. Le 2026-12-12, la table des fonctions d'intersection a aussi été complétée : les points d'entrée de création sur l'état de pipeline (1 de calcul + les 5 étapes de rendu complètes), la classe `RgfxIntersectionFunctionTable`, le point d'entrée de triangle opaque, et les bindings de cinq étapes de rendu et de l'encodeur de calcul sont tous implémentés, et la sonde sur la machine lit `RESULT: PASS` (détails et sortie mesurée dans la section 8 de `docs/metal4-unimplemented.md`). En même temps ont été corrigés les stubs vides `xxxFunctionHandleWithFunction:` des cinq étapes de rendu et les cinq `newVisibleFunctionTableFromXxxStageWithDescriptor:` qui renvoyaient à tort vers le device. Deux choses restent impossibles, toutes deux dans la couche de traduction : les intersectors personnalisés de box/curve, et l'emplacement où un shader de rendu lit une table visible (`DrawInput { cause: Slot }`).

## Le ray tracing produit des images : une preuve aboutie (2026-12-15)

Ce qui précède, ce sont des sondes et des bits d'état ; **ce qui suit est une image rendue** : dans le terminal graphique de l'invité tourne Blender 4.2.23 LTS Cycles avec seulement le GPU virtuel activé (`AMD - GeForce RTX 5060 Ti`, Metal), rendant l'intérieur Barbershop de Bitterli en 2560×1440, 128 spp, `max_bounces=12`, `RENDER_SECONDS 115.78`, le SHA-256 de l'artefact étant identique aux deux extrémités.

Les reflets spéculaires, la réfraction du verre, les débordements de couleur à rebonds multiples et les ombres douces de cette image ne peuvent pas être produits par une pipeline de rastérisation — c'est une preuve de niveau produit fini que « la chaîne de ray tracing atteint vraiment le stade de la production d'image », pas une sonde. La commande exacte, la sortie du terminal, les captures d'écran côté hôte, les hachages et le périmètre sont dans [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) ([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Rendu Barbershop 2K : 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, GPU virtuel Metal](docs/proof/raytracing-barbershop/barbershop_2k.png)

![Terminal graphique de l'invité : la commande exacte et l'heure de départ 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![La même fenêtre de terminal : Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![L'« Aperçu » de l'invité ouvrant barbershop_2k.png, nom de fichier visible dans la barre de titre](docs/proof/raytracing-barbershop/preview.jpg)

| Élément | Valeur |
| --- | --- |
| Rendu | Blender 4.2.23 LTS (`d0cbe84903e8`), Cycles path tracing |
| Appareil | GPU virtuel, `AMD - GeForce RTX 5060 Ti`, 7,7 Go de VRAM, Metal 4 |
| Scène | Bitterli Barbershop, 1819 objets / 559 267 triangles |
| Sortie | 2560×1440, 128 spp, `max_bounces=12`, débruitée |
| Durée | `RENDER_SECONDS 115.78` (phase d'échantillonnage `Time: 01:55.58`) |
| Fichier | `barbershop_2k.png`, 4 597 878 octets, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

Périmètre identique à ci-dessus : vérifié uniquement sur cette unique configuration QEMU + reims-vgpu ; la scène officielle plus lourde `loft.blend` (561 Mo) atteint 8,8 Go au pic sur cette machine, au-delà des 7,7 Go de VRAM, et se fige à `Sample 0/128` — **c'est un manque de capacité de VRAM, pas un problème de l'implémentation du ray tracing** (avec le même pilote Barbershop rend normalement), et c'est consigné dans le document de preuve.

## « Dans le même tampon, d'abord blit des sommets, puis construction » — corrigé le 2026-12-12

Cela était noté comme une vraie lacune ; la mesure a montré que la cause était deux choses superposées : **exécuter trop tôt** (une construction est un message immédiat de l'anneau de contrôle, donc à la réception elle crée son propre command buffer, le soumet et attend un fence, alors que le blit n'est soumis qu'au `commit` du client) **et lire les sommets au mauvais endroit** (le mapping CPU du tampon client n'est jamais réécrit par le GPU et reste tout à zéro ; la copie côté appareil n'est correcte que si la construction arrive assez tard).

La correction : l'hôte retient la construction (`PendingBuild`) et ne l'exécute qu'**après** le `finish_command_buffer` du command buffer qui la suit ; les sommets sont pris de préférence dans la copie `vkCmdCopyBuffer` côté appareil, et les octets CPU ne sont utilisés directement que si le mapping client contient réellement des données non nulles (écrites par le CPU lui-même) ; la barrière après copie ajoute `SHADER_READ`, et la voie d'écriture directe CPU ajoute `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`.

Mesure sur la machine après correction : `mtas_stream` (même tampon blit→build) `-1.000 → 1.000`, `mtas_stream2 -1.000 → 1.000`, `mtas_stream3 -1.000 → 1.000`, et `mtas_stream4` / `mtas_stream5` / `mtas_query` / `mtas_inst` (`INSTANCE_PROVEN`) tous sans régression. Le journal de l'hôte le confirme : avant `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, après la même sonde lit `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

La table des fonctions d'intersection a été complétée le 2026-12-12 (voir le paragraphe à la ligne 49 et la section 8 du document). Deux frontières restent dans la couche de traduction, mais la seconde est à moitié franchie : `air.intersection` se décode désormais et une fonction d'intersection peut être enregistrée comme entrée de bibliothèque (`box_isect` mesure `kind=BoundingBox params=5`), seule la distribution à l'exécution n'est pas encore écrite, donc le comportement de touche est le même qu'avant. Intégrer BUILD dans le flux de commandes de l'invité (la famille `RGFX_OP_*ACCEL*`) est désormais une optimisation de performance, plus une lacune sémantique.

Une chose encore doit être dite clairement : le code invité dans `overlay/guest` est un instantané du 12-08, plus ancien que le paquet livré ; recompiler avec lui via `make bundle` a donné des triangles qui ne touchent jamais (`HIT_DISTANCE: -1.000`), et réinstaller le paquet d'origine a immédiatement rétabli `1.000`. La capacité livrée est donc définie par **le paquet binaire**, et la branche d'instance dans l'overlay est du code expérimental non vérifié. Les preuves ligne par ligne et les commandes de reproduction sont dans la section « Ray tracing » de [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

## Comment utiliser cet overlay

`overlay/` reproduit l'arbre amont un à un et contient 93 fichiers et 8,02 Mo, tous soit modifiés par nous, soit repris de l'amont le 2026-12-12 (voir la section 7 de `docs/build.md`). Copiez-le sur un checkout amont et compilez comme le dit le README amont.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # la compilation de QEMU, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# l'équivalent sous Windows
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

Ces fichiers sont des **remplacements de fichier entier**, pas des patches : partout où une modification atterrit dans un fichier, ce fichier diffère de l'amont, donc le copier entièrement applique cette modification.

### Liste des fichiers

| Zone | Fichiers |
| --- | --- |
| Pilote Metal de l'invité | `guest/bundle/src/` : `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Backend Vulkan | `crates/reims-vgpu-vulkan/src/rt_platform/` : `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, plus `rt_platform.rs` |
| Cœur de plateforme | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| Protocole wire de l'appareil | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| Décodage des commandes de l'invité | `crates/reims-vgpu/src/graphics/decode/` : `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, plus `graphics/device_info.rs` |
| Workspace | `Cargo.toml`, `Cargo.lock` |

### D'où vient cette liste

Cet arbre a été déballé le 2026-12-08 à 02:xx (1 973 fichiers portent cet horodatage). Tout ce qui a été modifié après cet instant a été touché ensuite : 40 fichiers à l'époque, dont `dist3.log`, un journal de compilation égaré, n'a pas été retenu. La passe de ray tracing en a ensuite touché quelques-uns de plus, et la reprise amont du 2026-12-12 (proportions de fenêtre et modules d'icônes) a ajouté les copies de 44 fichiers, si bien que l'overlay en contient maintenant 93 (8,02 Mo). **Un horodatage de modification prouve seulement qu'un fichier a été écrit, pas que son contenu diffère de l'amont.** Copier l'overlay en bloc est sûr — les fichiers inchangés reviennent identiques ; mais pour différencier par hunks il faudrait l'arbre amont du même commit, et nous ne l'avons pas fait.

## Artefacts de compilation (pièces jointes des Releases)

`overlay/` est du code source ; ce qui est compilé ne va pas dans git mais dans les Releases de ce dépôt. **Ces artefacts ne sont pas publiés par l'amont : nous les avons compilés nous-mêmes après avoir copié `overlay/` sur le code amont** ; l'amont ne répond que du code, pas de ces fichiers.

| Pièce jointe | Taille | Ce que c'est |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257 691 648 o | QEMU ré-édité contre le `libreims_vgpu.a` compilé depuis ce dépôt (`--target-list=x86_64-softmmu`, `--disable-werror`). C'est avec lui que ça tourne sur cette machine, et les résultats de touche du ray tracing en viennent. Ré-édité le 2026-12-13 18:35 (ray tracing point deux : fonctions d'intersection sur un canal de tampon propre ; point trois : intersector de triangles appelé sur la machine ; point quatre : émettre des rayons dans la pipeline de rendu, `supportsRaytracingFromRender` passé à true sur preuve de sonde ; plus correction d'une régression de compilation due à un argument de trop au site d'appel de l'intersector de boîte quand il n'y a pas de tampon propre), les quatre sondes PASS. |
| `reims-graphics.bundle.zip` | 880 081 o (2 491 536 o décompressé) | Le paquet de pilotes Metal de l'invité, non signé, à installer dans `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`. |
| `libreims_vgpu.a` (non joint) | 295 269 924 o | Bibliothèque statique, nécessaire pour ré-éditer QEMU, avec `lib/pkgconfig/reims-vgpu.pc` et `include/reims_vgpu.h` (76 896 o). Compilez-la vous-même selon `docs/build.md` ; sur demande, on la téléverse. |
| `libreims_vgpu.dll` (non joint) | 179 615 744 o | Le même code sous forme de DLL, pour un usage direct dans le processus hôte. Idem : compilez-la ou demandez-la. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20 549 351 o (56 Mo décompressé) | Un instantané de tout l'arbre source qui a produit les artefacts ci-dessus, 2 017 fichiers, répertoires de compilation retirés. C'est lui qui remplit l'obligation de source de la GPL. |

**Où est le code correspondant (cette ligne a changé, parce que la vérification a montré que l'énoncé précédent ne tenait pas)** : au début nous supposions artefact = un commit master amont + `overlay/`. Le 2026-12-12 nous avons récupéré le dépôt amont et comparé fichier par fichier, et cet énoncé s'est effondré :

- Le HEAD amont était alors `e9ac43bc` (12-11). Sur cette référence, notre arbre diffère dans le périmètre du code : **201 fichiers au contenu différent, 24 que l'amont a et que nous n'avons pas**.
- Or `overlay/` contient **93 fichiers** : 48 de la passe de ray tracing (47 différents de l'amont, 1 identique), et les 45 autres repris de l'amont le 2026-12-12 en deux lots (les proportions de fenêtre de `de3b20bd` et son module d'icônes, 41 fichiers ; le plafonnement du pool Shared par la RAM de l'invité de `a6db15eb`, dont `pool.rs`, `pool/takes.rs`, `pool/tests.rs`). Les ~150 fichiers restants qui diffèrent ne sont pas nos modifications — cet arbre est lui-même une autre version que l'amont actuel.
- Nous avons ensuite comparé un à un les 323 commits amont entre 12-06 et 12-09 ; le moins divergent donnait encore 225 entrées (202 modifiées + 23 supprimées). **Aucun commit amont ne peut reproduire cet arbre.**

Ces binaires correspondent donc à **un arbre source déballé le 2026-12-08 à 02:xx + l'`overlay/` actuel (93 fichiers)** ; il n'égale aucun commit amont, donc aucune formule flatteuse du type « commit amont X + overlay » n'est écrite ici. Le code correspondant est défini par la pièce jointe `reims-vgpu-source-snapshot-20261208.zip` : 2 017 fichiers, 56 Mo, `vendor/`, `target/`, `build/` retirés et le reste empaqueté tel quel ; décompressez-le, copiez `overlay/` en bloc par-dessus, et ce que vous compilez, ce sont ces binaires. Comment compiler : [docs/build.md](docs/build.md).

Le côté QEMU n'est pas concerné et peut être épinglé exactement : référence `c143c2f437a0c6388bc90091aab8518624ec1b9f`, et ce dépôt **n'a pas changé une seule lettre du code de QEMU** (`git status --porcelain` n'affiche que `?? build-reims/`, `git diff HEAD --stat` est vide), donc prenez le code amont tel quel.

**Licence** : le code amont est redistribué sous GPL-2.0-or-later ou LGPL-3.0-or-later (le destinataire choisit), le copyright appartenant aux auteurs amont ; le côté QEMU est GPL-2.0-or-later. La GPL exige que le code correspondant soit disponible lors de la distribution de binaires, et `reims-vgpu-source-snapshot-20261208.zip` est ce code — la combinaison est donc conforme, et ce n'est pas non plus enfouir du code amont dans un dépôt git.

## Scripts côté hôte

Cet environnement n'avait pas de SSH, et le QEMU lancé avec `-display none` n'avait ni `hostfwd` ni répertoire partagé ; ces scripts étaient alors le seul moyen de le piloter.

| Script | Rôle |
| --- | --- |
| `scripts/launch-qemu.cmd` | la commande QEMU que cette machine exécute réellement : WHPX, 6 SMP, 8 Go, q35, `reims-graphics-pci` 2560x1440, réseau user. Les chemins qu'elle contient (`D:\ReimsVMs`, l'emplacement de compilation de QEMU) sont ceux de cette machine — pensez à les changer. |
| `scripts/qmp.ps1` | envoie une commande QMP par socket unix (`-Socket`), par exemple `screendump` |
| `scripts/qmpseq.ps1` | une session QMP complète : capture d'écran, puis touches une à une par qcode toutes les 120 ms, ou saisie d'un bloc de texte entier |
| `scripts/vmclick.ps1` | envoie `WM_MOUSEMOVE`/`WM_LBUTTONDOWN`/`WM_LBUTTONUP` à la fenêtre de QEMU pour cliquer dans l'invité, coordonnées prises dans le framebuffer de l'invité |
| `scripts/vmtype.ps1` | saisit du texte dans l'invité touche par touche, majuscules et symboles par combinaisons de shift |
| `scripts/vmdrag.ps1` | fait glisser une fenêtre à l'intérieur de l'invité |

`vmclick.ps1` existe parce que **l'injection de souris intégrée à QMP ne fonctionne pas sur cette machine** : tout `input-send-event` avec `btn` ou `rel`/`abs` renvoie `{"return": {}}` alors que l'invité ni ne bouge ni ne voit le clic. Le clavier via QMP fonctionne, à condition d'envoyer chaque événement séparément — en fourrer 30 ou plus d'un coup fait perdre des touches. En calant la zone cliente de la fenêtre 1:1 sur le framebuffer de l'invité (cette VM fait 2336x1316 avec l'origine de la fenêtre à l'écran 112,24), les coordonnées envoyées égalent directement celles de l'invité.

## Quand quelque chose casse : d'abord récupérer le journal (les trois étapes les plus rapides)

Cette section a sa propre version multilingue, correspondant paragraphe par paragraphe au texte ci-dessous : [English](docs/troubleshooting/README.en.md) / [日本語](docs/troubleshooting/README.ja.md) / [Deutsch](docs/troubleshooting/README.de.md) / [Español](docs/troubleshooting/README.es.md) / [Français](docs/troubleshooting/README.fr.md) / [한국어](docs/troubleshooting/README.ko.md).

**Ne décrivez pas d'abord le symptôme ; donnez d'abord le journal.** Avec un journal je pointe la couche tout de suite (backend Vulkan hôte / protocole wire / pilote invité / l'app elle-même) ; sans journal, il ne reste que deviner. Les trois étapes ci-dessous sont classées par « le plus rapide » ; donnez-les toutes si vous pouvez.

**Étape un : journal côté hôte (Windows, une commande)**

Le script de démarrage redirige déjà stdout/stderr de QEMU vers `D:\ReimsGo\qemu-launch.log`, le journal est donc toujours là. Pour un journal de pilote plus détaillé, ajoutez une variable d'environnement avant de lancer :

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace est le plus complet, mais énorme
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Joignez simplement `host-tail.log` ; si le délai entre la reproduction et la panne est court, le `qemu-launch.log` entier est préférable.

**Étape deux : journal côté invité (macOS, choisissez l'un des deux)**

Le plus simple, un seul fichier à envoyer (demande le mot de passe administrateur) :

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Si vous ne voulez que du texte, sans empaqueter :

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` est un fichier unique, envoyez-le en pièce jointe ; `rgfx-client.log` est du texte brut, facile à coller dans le message.

**Étape trois : la commande exécutée elle-même**

Pour toute commande de rendu, de sonde ou de reproduction d'app, ajoutez `2>&1 | tee run.log` à la fin : le journal et la commande exacte restent ensemble. Comme la preuve de ray tracing de ce dépôt, une seule commande donne alors à la fois « quelle était la commande » et « quel était le résultat » :

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

**Emportez ces quatre choses avant de poster ; les questions de suivi deviennent alors inutiles dans la plupart des cas**

1. Configuration : la sortie de `system_profiler SPDisplaysDataType` dans l'invité (nom du GPU, version de Metal, VRAM), plus CPU / RAM / version de Windows de l'hôte ;
2. `host-tail.log` ou le `qemu-launch.log` entier ;
3. `rgfx.logarchive` ou `rgfx-client.log` ;
4. Étapes de reproduction : chaque commande du démarrage jusqu'à la panne, réduite à la plus petite scène possible (plus la scène est petite, plus je localise vite).

Avec ces quatre, l'immense majorité des problèmes se localise en une passe ; sans journaux il n'y a que tâtonnement, et c'est la voie la plus lente pour les deux parties.

## Limites

- `vendor/qemu` n'est pas dans ce dépôt ; c'est le sous-module de l'amont.
- Aucun binaire n'est commité : l'image disque macOS, les produits de compilation de QEMU et les toolchains restent tous dehors ; les quelques gros fichiers compilés ne vivent que dans les pièces jointes des Releases.
- Un hôte, un GPU, une compilation macOS. Chaque chiffre ici a été mesuré sur cette machine ; la variation citée dans le texte est entre passages répétés sur la même machine, pas entre machines.
- Les scores Geekbench 6 et Geekbench 7 ne sont pas comparables ; détails sur la page de détail du benchmark.

## Licence

Les fichiers sous `overlay/` sont du travail amont, redistribué selon les termes du projet lui-même : GPL-2.0-or-later ou LGPL-3.0-or-later, au choix du destinataire ; copyright de leurs auteurs. Voir `LICENSE` et `LICENSES/` de l'amont. Les documents et scripts écrits dans ce dépôt sont fournis selon les mêmes termes. Metal et macOS sont des marques d'Apple Inc. ; ce dépôt n'est ni affilié à Apple Inc. ni aux auteurs de reims-vgpu, et n'est pas approuvé par eux.
