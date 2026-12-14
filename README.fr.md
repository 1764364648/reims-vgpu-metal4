Languages: [中文](README.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · **Français**

# reims-vgpu: faire tourner Metal sous Windows, et quels fichiers nous avons modifiés

[reims-vgpu](https://github.com/steelbrain/reims-vgpu) est un GPU virtuel. Il prend le pilote Vulkan de la carte hôte et un pilote macOS écrit maison, et donne à macOS x86-64 dans QEMU un affichage accéléré par le matériel.

Ce dépôt ne contient pas tout le code source de l'amont. Il contient cinq choses, et chacune se vérifie soi-même: les fichiers que nous avons modifiés; les points que ces modifications ont donnés sur cette machine Windows; les scripts hôte qui pilotent cette machine virtuelle (il n'y avait pas de SSH à l'époque, c'était le seul accès); les binaires, livrés par les Releases et jamais commités dans git; et une image de lancer de rayons terminée, 2K de Blender Cycles, avec la commande, la sortie du terminal, les captures d'écran et le hachage, dans [docs/proof/raytracing-barbershop](docs/proof/raytracing-barbershop/README.md).

Chaque document existe en sept langues, chinois, anglais, japonais, coréen, allemand, espagnol et français. N'importe quelle ligne ci-dessous y mène.

| Document | Sept langues |
| --- | --- |
| Compiler et publier (installation, compilation) | [中文](docs/build.md) · [EN](docs/build.en.md) · [日](docs/build.ja.md) · [한](docs/build.ko.md) · [德](docs/build.de.md) · [西](docs/build.es.md) · [法](docs/build.fr.md) |
| Installer, démarrer et tester (comment lancer le benchmark) | [中文](docs/benchmarks-windows/method.md) · [EN](docs/benchmarks-windows/method.en.md) · [日](docs/benchmarks-windows/method.ja.md) · [한](docs/benchmarks-windows/method.ko.md) · [德](docs/benchmarks-windows/method.de.md) · [西](docs/benchmarks-windows/method.es.md) · [法](docs/benchmarks-windows/method.fr.md) |
| Détail des points | [中文](docs/benchmarks-windows/results.md) · [EN](docs/benchmarks-windows/results.en.md) · [日](docs/benchmarks-windows/results.ja.md) · [한](docs/benchmarks-windows/results.ko.md) · [德](docs/benchmarks-windows/results.de.md) · [西](docs/benchmarks-windows/results.es.md) · [法](docs/benchmarks-windows/results.fr.md) |
| Metal 4 sur cet appareil | [中文](docs/metal4.md) · [EN](docs/metal4.en.md) · [日](docs/metal4.ja.md) · [한](docs/metal4.ko.md) · [德](docs/metal4.de.md) · [西](docs/metal4.es.md) · [法](docs/metal4.fr.md) |
| Cache de compilation | [中文](docs/compile-cache.md) · [EN](docs/compile-cache.en.md) · [日](docs/compile-cache.ja.md) · [한](docs/compile-cache.ko.md) · [德](docs/compile-cache.de.md) · [西](docs/compile-cache.es.md) · [法](docs/compile-cache.fr.md) |
| Liste des Metal 4 non implémentés | [中文](docs/metal4-unimplemented.md) · [EN](docs/i18n/metal4-unimplemented.en.md) · [日](docs/i18n/metal4-unimplemented.ja.md) · [한](docs/i18n/metal4-unimplemented.ko.md) · [德](docs/i18n/metal4-unimplemented.de.md) · [西](docs/i18n/metal4-unimplemented.es.md) · [法](docs/i18n/metal4-unimplemented.fr.md) |
| Preuve de lancer de rayons (un rendu Blender) | [中文](docs/proof/raytracing-barbershop/README.md) · [EN](docs/proof/raytracing-barbershop/README.en.md) · [日](docs/proof/raytracing-barbershop/README.ja.md) · [한](docs/proof/raytracing-barbershop/README.ko.md) · [德](docs/proof/raytracing-barbershop/README.de.md) · [西](docs/proof/raytracing-barbershop/README.es.md) · [法](docs/proof/raytracing-barbershop/README.fr.md) |
| Quand ça casse: comment demander (récupérer le journal en trois étapes) | [中文](docs/troubleshooting/README.md) · [EN](docs/troubleshooting/README.en.md) · [日](docs/troubleshooting/README.ja.md) · [한](docs/troubleshooting/README.ko.md) · [德](docs/troubleshooting/README.de.md) · [西](docs/troubleshooting/README.es.md) · [法](docs/troubleshooting/README.fr.md) |

Trois choses avant de continuer, elles ne sont pas répétées plus bas.

1. Les chiffres sont de vraies exécutions sur cette machine. Rien n'est estimé, rien n'est recopié de quelqu'un d'autre. À côté de chaque chiffre il y a un moyen de l'obtenir, au moins l'un de la commande exacte, du code de la sonde ou du journal, et les hachages et les journaux sont joints, donc on peut vérifier point par point.
2. Ce qui ne marche pas est écrit comme ne marchant pas. Quelles classes `MTL4` sont des implémentations vides, quels points d'entrée refusent net, à quelle couche du protocole chacun se bloque, tout un par un dans [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md). Les scènes qui ne tournent pas y sont aussi: le `loft.blend` de 561 Mo demande 8.8 Go de VRAM et cette machine en a 7.7 Go, donc il reste à `Sample 0/128`. La carte ne peut pas tenir la scène, et cela ne dit rien sur le fait que le lancer de rayons fonctionne.
3. Les conclusions valent pour cette seule configuration: un invité macOS x86-64 (macOS 26.7.3 / 25G342) sous QEMU + reims-vgpu, GPU virtuel annoncé comme `AMD - GeForce RTX 5060 Ti` avec 7.7 Go de VRAM et Metal 4, 6 vCPU, 8 Go de RAM, hôte Windows 11 + WHPX. Changez la carte, la version du pilote ou la scène et rien n'est garanti. Pour reproduire, mettez d'abord l'environnement dans le même état en suivant [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md); installation, démarrage et récupération des fichiers y sont tous.

Ce projet est un ensemble de modifications sur l'amont [reims-vgpu](https://github.com/steelbrain/reims-vgpu). L'amont est maintenu par steelbrain, et merci à lui d'abord d'avoir fait d'un GPU virtuel un projet libre utilisable et de l'avoir partagé. Sans cela, ni les modifications, ni les mesures, ni l'image plus bas n'existeraient. Ce que nous avons fait, c'est pousser à partir de là: faire passer Metal 4, mener le lancer de rayons jusqu'à rendre une image, et laisser dans ce dépôt chaque modification et chaque chiffre mesuré. Pour installer et utiliser l'amont lui-même, lisez sa propre documentation.

## Comment on l'installe et comment on s'en sert (dans cet ordre)

D'abord ce qu'il faut. Un hôte Windows 11 avec WHPX activé. Un invité QEMU capable de démarrer macOS; OVMF, OpenCore et un disque qcow2 ne sont pas dans ce dépôt, prenez les vôtres. Si vous comptez compiler, aussi Rust `nightly-2026-11-03` et `C:\msys64\clang64\bin` dans le PATH, qui fournit `clang`, `lld`, `ninja` et `meson`.

Si vous voulez juste le voir tourner, ne compilez pas. Téléchargez dans les Releases `qemu-system-x86_64.exe` (257 691 648 octets) et `reims-graphics.bundle.zip` (880 081 octets), installez le bundle dans l'invité, changez les chemins de `scripts/launch-qemu.cmd` pour les vôtres et démarrez.

Si vous voulez le reproduire depuis les sources, trois étapes.

1. Compiler la bibliothèque hôte:

```powershell
pwsh -File scripts\build-lib.ps1 -SrcDir <votre dossier source reims-vgpu>
```

Les produits arrivent dans `target\dist-vulkan\`: `lib\libreims_vgpu.a`, `lib\libreims_vgpu.dll`, `include\reims_vgpu.h`, `lib\pkgconfig\reims-vgpu.pc`.

2. Compiler QEMU:

```bash
/c/msys64/usr/bin/bash.exe scripts/build-qemu.sh
```

Le code de QEMU est intact, le script ne fait que lier la bibliothèque qu'on vient de compiler. `--disable-werror` est obligatoire, sinon une variable inutilisée dans `util/rcu.c` tue la compilation.

3. Installer le pilote dans l'invité:

```bash
cd guest/bundle && make bundle
sudo cp build/reims-graphics.bundle/Contents/MacOS/reims-graphics \
  /System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics
```

Trois pièges ici. La bibliothèque et QEMU doivent être compilés avec le même `reims_vgpu.h` et remplacés par paire; `struct_size` garde la version et une taille qui ne correspond pas est refusée à la création du périphérique. Sur ce chemin système `codesign` signale `Operation not permitted`; ignorez, un binaire non signé se charge quand même. Après redémarrage, l'invité doit atteindre le bureau et les informations système doivent afficher le GPU comme `AMD - GeForce RTX 5060 Ti` avec `Metal Support: Metal 4`; alors les trois pièces sont reliées.

Les paramètres de démarrage sont dans `scripts/launch-qemu.cmd`. Si vous le copiez, changez trois chemins: le binaire QEMU et le dossier share visé par son `-L`, les fichiers OVMF, OpenCore et disque sous `D:\ReimsVMs\mac`, et l'option ROM du périphérique graphique. Ce qui compte, c'est `-accel whpx`, `-smp 6` (mettez votre nombre de cœurs physiques, et remesurez si vous le changez), `-m 8192M`, `-device reims-graphics-pci,…,resolution=2560x1440`, et `-display none`. Avec `-display none` il n'y a pas de fenêtre où cliquer, donc envoyez clavier et souris avec `scripts/vmclick.ps1` et `vmtype.ps1` et faites les captures avec QMP `screendump`; l'usage est plus bas dans « Scripts côté hôte ». Invité et hôte n'ont pas de dossier partagé, sortez les fichiers par le ssh ou scp de l'invité.

Lancez un benchmark pour le voir marcher. Installez Geekbench dans l'invité depuis `https://cdn.geekbench.com/Geekbench-6.5.0-Mac.zip`; la page officielle de téléchargement renvoie 403 sur certains réseaux, ce lien CDN est plus stable. Lancez `defaults write com.primatelabs.Geekbench6 AgreedToEULA -bool true` pour sauter les deux premières boîtes, puis une passe avec `--compute Metal`, environ une minute. Comment lire le score et quelles quatre choses noter à chaque passe sont dans [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

Si ça ne s'installe pas, ne commencez pas par décrire le symptôme, prenez les journaux d'abord. L'hôte a `qemu-launch.log`; mettez `REIMS_VGPU_LOG='error,reims_vgpu::graphics=info'` avant de démarrer et il y aura plus de lignes. Dans l'invité, `sudo log collect --last 10m`. La routine complète en trois étapes est dans [docs/troubleshooting/README.md](docs/troubleshooting/README.md).

## Combien de points cette machine a fait

L'environnement est x86-64 macOS 26.7.3 (25G342), modèle `iMac20,1`, 6 vCPU, 8 Go de RAM, le GPU de l'invité annonce `AMD - GeForce RTX 5060 Ti` et `Metal Support: Metal 4`, hôte Windows 11 + WHPX. Le test est Geekbench 7 Metal compute:

| Passe | Points |
| --- | --- |
| référence, cette compilation | 113 939 |
| état final de la configuration | 114 914 |
| même compilation, même jour, sans épinglage de cœurs | **117 956, le plus haut mesuré ici** |
| tout le processus épinglé sur 0x555 | 101 215 (14,2 % de moins, annulé) |

Les points ne dépendent que de la même compilation avec les mêmes paramètres de démarrage. Le nom de modèle dans `-cpu` est ce qu'on montre à macOS, pas le CPU physique de cette machine, et changer `-smp` change le score, donc seul le nombre de vCPU est écrit ici.

En public, seul Geekbench 7 est annoncé. Geekbench 6.5.0 a tourné la veille: 109 598 avec l'hôte sous charge quotidienne, 133 342 après un redémarrage, sans une ligne de code changée, un écart de 21,7 %. C'était l'état de l'hôte à ce moment-là et personne d'autre ne peut le reproduire, donc ces deux chiffres restent dans `results.md` comme trace et ne sont pas proposés comme quelque chose à croire.

Les points par sous-test, les champs de plateforme tels qu'enregistrés, la comparaison avec le côté Apple et quelles données ne se comparent pas entre versions de Geekbench sont dans [docs/benchmarks-windows/results.md](docs/benchmarks-windows/results.md). Comment installer, comment démarrer et comment s'en servir ensuite, y compris compiler la bibliothèque hôte et QEMU, où va le pilote de l'invité, préparer Geekbench et extraire le score, est dans [docs/benchmarks-windows/method.md](docs/benchmarks-windows/method.md).

## Où se trouve l'interrupteur Metal 4

L'invité lit `Metal Support: Metal 4` au lieu de Metal 3 grâce à trois modifications. Chacune a un commentaire dans le code disant comment la retirer. Code et raisons dans [docs/metal4.md](docs/metal4.md).

1. `lane()` dans `crates/reims-vgpu/src/graphics/device_info.rs`, marqué `METAL4-HOST-EXPERIMENT`: la table des familles de l'hôte répond « pris en charge » pour 5002.
2. `-supportsFamily:` dans `guest/bundle/src/RgfxMetalDevice.mm`, marqué `METAL4-EXPERIMENT`: avant de consulter la table, 5002 renvoie `YES` directement.
3. `guest/bundle/src/RgfxMetalDevice+Unsupported.mm`, qui implémente `MTL4CommandAllocator`, `MTL4CommandBuffer`, `MTL4CommandQueue`, `MTL4ArgumentTable`, `MTL4ComputeCommandEncoder` et `MTL4RenderCommandEncoder` par-dessus les encodeurs classiques et le protocole filaire. Les pointeurs de fonction et les dispositions d'arguments sont toujours refusés. Les points d'entrée de création du lancer de rayons sont branchés, voir plus bas.

Pour rester sur Metal 3, sautez ces trois fichiers en copiant l'overlay.

Quelles classes `MTL4` sont de vraies implémentations: six, allocator, command buffer, queue, argument table, compute encoder, render encoder. Quels points d'entrée refusent net: compiler, archive, counters, argument layouts, tensor et autres. Les bibliothèques dynamiques sont l'exception; `newDynamicLibrary:error:` et `newDynamicLibraryWithURL:error:` sont de vraies implémentations et ne marchent que si l'hôte annonce `RGFX_FEATURE_DYNAMIC_LIBRARIES`. Lesquelles acceptent sans rien faire, et à quelle couche chacune se bloque, protocole filaire, backend de l'hôte ou objets privés d'Apple, est écrit un par un dans [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

Le lancer de rayons a son propre paragraphe. Mise à jour du 2026-12-12: cette ligne est passée de « créer seulement » à toucher vraiment, et la chaîne va jusqu'au bout.

- Le backend Vulkan de l'hôte `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs`. Les constructions de triangles prennent maintenant les octets de sommets de la CPU côté hôte. Avant, les triangles du client restaient en mémoire partagée sans tampon Vulkan correspondant, ce qui donnait `bytes copied 0` et une structure vide; cette cause racine a disparu.
- Quatre commandes filaires 0x21f à 0x222, CREATE, BUILD, COPY et BUILD_INSTANCES, décodées aussi côté hôte.
- La classe d'objet `MTLAccelerationStructure` de l'invité, plus 4 points d'entrée de création: size, size+resourceIndex, descriptor, size+descriptor.
- Le `RgfxAccelerationStructureCommandEncoder` de l'invité est un vrai encodeur, pas un bouche-trou. Il lit la première géométrie de triangle dans `MTLPrimitiveAccelerationStructureDescriptor`, prend les ids d'objet des tampons de sommets et d'indices, les offsets, `vertexStride`, `triangleCount` et `indexType`, parcourt les indices pour le vrai `max_vertex` quand ils sont lisibles, convertit `copy` et `copyAndCompact` en COPY et traite `refit` comme une construction complète.

Mesuré sur un invité macOS 26.7.3, `make bundle` avec 0 erreur, artefact de 2 363 336 octets: `BUILD_STATUS: 4`, `TRACE_STATUS: 4`, `HIT_DISTANCE: 1.000`, `HIT_PRIMITIVE: 0`. Origine du rayon `(0.2, 0.2, 1.0)`, direction `(0, 0, -1)`, triangle `(0,0,0)-(1,0,0)-(0,1,0)`, distance géométrique exactement 1.0. Ce chiffre de touche est calculé, pas une constante renvoyée.

Une autre passe sur la machine le 2026-12-12, contre le paquet de pilotes réellement installé, pas une recompilation. Construction du niveau supérieur d'instance `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, touchant un triangle dans une instance à travers le TLAS. Création sur tampon possédé donne `NON_NIL`, et `HIT 1.000` après la construction. Taille compactée réécrite `COMPACTED_SIZE: 65536`. Création sur tas `NON_NIL`, `HEAP_BUILD_STATUS: 4`. Le README précédent listait ces quatre comme non faits; cela venait de l'instantané des sources du 12-08 et la mesure l'annule.

Le même jour, un faux manque a été corrigé sur un bit de capacité. `MTLDevice.supportsRaytracing` répondait toujours NO, `rt_platform/answers.rs` avait `Some(false)` en dur et `lane()` dans `graphics/device_info.rs` le forçait de nouveau à false, alors que les structures se construisaient et se touchaient depuis longtemps. Le bit suit maintenant si `VK_KHR_acceleration_structure` est réellement activé, et la sonde de l'invité lit `SUPPORTS_RAYTRACING: 0 → 1`. `supportsRaytracingFromRender` reste false; les rayons émis depuis les fragments ne sont pas mesurés. Les apps interrogent souvent ce bit d'abord et prennent le chemin raster sur un NO, donc cela comptait plus que remplir des stubs. Le 2026-12-12, la table de fonctions d'intersection a aussi été complétée: les points d'entrée de création sur pipeline state, 1 compute plus les 5 étages de rendu; la classe `RgfxIntersectionFunctionTable`; l'entrée de triangle opaque; les liaisons des cinq étages de rendu et de l'encodeur de compute. Tout implémenté, et la sonde sur la machine lit `RESULT: PASS`; détails et sortie dans la section 8 de `docs/metal4-unimplemented.md`. Ont aussi été corrigés les stubs vides `xxxFunctionHandleWithFunction:` des cinq étages de rendu et les cinq stubs `newVisibleFunctionTableFromXxxStageWithDescriptor:` qui renvoyaient au device par erreur. Deux choses ne marchent toujours pas, toutes deux dans la couche de traduction: des intersectors propres pour box et curve, et l'emplacement où un shader de rendu lit une table visible, `DrawInput { cause: Slot }`.

## Le lancer de rayons rend une image: une preuve aboutie (2026-12-15)

Ce qui précède, ce sont des sondes et des bits d'état. Ce qui suit est une image. Dans le terminal graphique de l'invité, Blender 4.2.23 LTS Cycles tourne avec seulement le GPU virtuel activé (`AMD - GeForce RTX 5060 Ti`, Metal), rendant l'intérieur Barbershop de Bitterli en 2560×1440, 128 spp, `max_bounces=12`, `RENDER_SECONDS 115.78`, et le SHA-256 de l'artefact correspond aux deux bouts.

Les reflets des miroirs, la réfraction du verre, le débordement de couleur des rebonds répétés et les ombres douces de cette image sont des choses qu'un rasteriseur ne peut pas produire. Une image suffit à montrer que la chaîne de lancer de rayons va jusqu'au rendu, sans s'appuyer sur une sonde. La commande exacte, la sortie du terminal, les captures côté hôte, les hachages et la portée sont dans [docs/proof/raytracing-barbershop/README.md](docs/proof/raytracing-barbershop/README.md) ([English](docs/proof/raytracing-barbershop/README.en.md) / [日本語](docs/proof/raytracing-barbershop/README.ja.md) / [Deutsch](docs/proof/raytracing-barbershop/README.de.md) / [Español](docs/proof/raytracing-barbershop/README.es.md) / [Français](docs/proof/raytracing-barbershop/README.fr.md) / [한국어](docs/proof/raytracing-barbershop/README.ko.md)).

![Rendu Barbershop 2K: 2560×1440, 128 spp, Blender 4.2.23 LTS Cycles, GPU virtuel Metal](docs/proof/raytracing-barbershop/barbershop_2k.png)

![Terminal graphique de l'invité: la commande exacte et l'heure de départ 02:20:00 CST](docs/proof/raytracing-barbershop/terminal-command.jpg)

![La même fenêtre de terminal: Sample 128/128 Finished, Saved, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](docs/proof/raytracing-barbershop/terminal-result.jpg)

![L'Aperçu de l'invité ouvrant barbershop_2k.png, nom de fichier visible dans la barre de titre](docs/proof/raytracing-barbershop/preview.jpg)

| Élément | Valeur |
| --- | --- |
| Rendu | Blender 4.2.23 LTS (`d0cbe84903e8`), Cycles path tracing |
| Périphérique | GPU virtuel, `AMD - GeForce RTX 5060 Ti`, 7.7 Go de VRAM, Metal 4 |
| Scène | Bitterli Barbershop, 1819 objets / 559 267 triangles |
| Sortie | 2560×1440, 128 spp, `max_bounces=12`, débruité |
| Durée | `RENDER_SECONDS 115.78` (phase d'échantillonnage `Time: 01:55.58`) |
| Fichier | `barbershop_2k.png`, 4 597 878 octets, SHA-256 `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` |

La portée reste cette seule configuration QEMU + reims-vgpu. La scène officielle plus lourde `loft.blend`, 561 Mo, atteint sur cette machine un pic de 8.8 Go, au-delà des 7.7 Go de VRAM, et reste à `Sample 0/128`. La carte ne tient pas la scène, et cela n'a rien à voir avec la façon dont le lancer de rayons est implémenté: le même pilote rend Barbershop normalement. C'est consigné dans le document de preuve.

## Même tampon, d'abord blit des sommets puis construction: corrigé le 2026-12-12

C'était noté comme un vrai manque. La mesure a montré deux causes empilées. Une, cela tournait trop tôt: une construction est un message immédiat de l'anneau de contrôle, donc à la réception il fabriquait son propre tampon de commandes, le soumettait et attendait une clôture, alors que le blit ne se soumet qu'au `commit` du client. Deux, les sommets étaient lus au mauvais endroit: la projection CPU du tampon client n'est jamais réécrite par le GPU et reste toute en zéros, et la copie côté périphérique n'est correcte que si la construction arrive assez tard.

Le correctif suspend la construction (`PendingBuild`) et la vide après le `finish_command_buffer` du tampon de commandes qui suit. Les sommets viennent de préférence de la copie côté périphérique par `vkCmdCopyBuffer`; les octets CPU ne sont utilisés en direct que si la projection du client contient vraiment des données non nulles, écrites par la CPU elle-même. La barrière après la copie ajoute `SHADER_READ`, et le chemin direct CPU ajoute `HOST_WRITE → ACCELERATION_STRUCTURE_BUILD`.

Mesuré après le correctif: `mtas_stream` (même tampon blit→build) est passé de `-1.000` à `1.000`, et `mtas_stream2` et `mtas_stream3` pareil. `mtas_stream4`, `mtas_stream5`, `mtas_query` et `mtas_inst` (`INSTANCE_PROVEN`) ne régressent pas. Le journal de l'hôte concorde: avant `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]`, après la même sonde lit `[0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]`.

La table de fonctions d'intersection a été complétée le 2026-12-12, voir le paragraphe ci-dessus et la section 8 du document. Deux limites restent dans la couche de traduction, la seconde est à moitié faite: `air.intersection` se décode maintenant et une fonction d'intersection peut être enregistrée comme entrée de fonction de bibliothèque (`box_isect` mesure `kind=BoundingBox params=5`), mais la distribution à l'exécution n'est pas écrite, donc le comportement de touche reste le même. Mettre BUILD dans le flux de commandes de l'invité, la famille `RGFX_OP_*ACCEL*`, est désormais un travail de performance et non un manque de sémantique.

Une chose doit être dite clairement. Le code de l'invité dans `overlay/guest` est un instantané du 12-08, plus vieux que le paquet livré. Recompiler avec via `make bundle` n'a touché aucun triangle (`HIT_DISTANCE: -1.000`), et remettre le paquet d'origine a rétabli `1.000` aussitôt. Donc la capacité livrée est définie par le paquet binaire, et la branche d'instance dans l'overlay est du code expérimental non vérifié. Les preuves point par point et les commandes de reproduction sont dans la section « Lancer de rayons » de [docs/metal4-unimplemented.md](docs/metal4-unimplemented.md).

## Comment se sert cet overlay

`overlay/` reproduit l'arbre de l'amont un à un: 93 fichiers, 8,02 Mo, soit modifiés par nous soit repris de l'amont le 2026-12-12, voir la section 7 de `docs/build.md`. Copiez-le sur un checkout de l'amont et compilez comme le dit le README de l'amont.

```sh
git clone https://github.com/steelbrain/reims-vgpu
cd reims-vgpu
git submodule update --init vendor/qemu     # la compilation de QEMU, 194MB
cp -R /path/to/this/repo/overlay/. .
```

```powershell
# la même chose sous Windows
git clone https://github.com/steelbrain/reims-vgpu
Set-Location reims-vgpu
git submodule update --init vendor/qemu
robocopy D:\path\to\this\repo\overlay . /E
```

Ce sont des remplacements de fichier entier, pas des patches. Là où une modification a atterri dans un fichier, ce fichier diffère de l'amont, donc copier le fichier entier applique la modification.

### Liste des fichiers

| Zone | Fichiers |
| --- | --- |
| Pilote Metal de l'invité | `guest/bundle/src/`: `RgfxMetalDevice.mm`, `RgfxMetalDevice+Unsupported.mm`, `RgfxRenderPipelineState.mm`, `RgfxResource.mm`, `RgfxResidencySet.h`, `RgfxEncoder.cpp`, `RgfxEncoder.hpp`, `RgfxCommandObjects.mm` |
| Backend Vulkan | `crates/reims-vgpu-vulkan/src/rt_platform/`: `buffer.rs`, `device.rs`, `render.rs`, `compute.rs`, `acceleration.rs`, `render_pipeline.rs`, `pipeline.rs`, plus `rt_platform.rs` |
| Cœur de plateforme | `crates/reims-vgpu-vulkan/src/core/platform/{device,render,resource,compute}.rs`, `core/platform.rs`, `core/testkit/impls/{compute,encoders,render,resource}.rs` |
| Protocole filaire du périphérique | `crates/reims-vgpu-graphics/src/wire.rs`, `include/reims_graphics_wire.h`, `src/ops/{render,compute}.rs`, `tests/header.rs` |
| Décodage des commandes de l'invité | `crates/reims-vgpu/src/graphics/decode/`: `mod.rs`, `render.rs`, `compute.rs`, `fuzz.rs`, `function_table.rs`, plus `graphics/device_info.rs` |
| Workspace | `Cargo.toml`, `Cargo.lock` |

### D'où vient cette liste

L'arbre a été décompressé le 2026-12-08 à 02:xx, 1 973 fichiers portent cette date. Les fichiers modifiés plus tard ont été touchés ensuite: 40 à l'époque, et `dist3.log`, un journal de compilation égaré, a été écarté. La passe de lancer de rayons en a touché quelques autres, et la reprise du 2026-12-12 des modules de ratio de fenêtre et d'icônes de l'amont a ajouté des copies de 44 fichiers, donc l'overlay compte 93 fichiers maintenant, 8,02 Mo. Une date de modification dit seulement qu'un fichier a été écrit, pas que le contenu diffère de l'amont. Copier l'overlay en entier est sûr, les fichiers inchangés reviennent identiques. Pour un diff par hunks il faudrait l'arbre de l'amont au même commit, et nous ne l'avons pas fait.

## Artefacts de compilation (pièces jointes des Releases)

`overlay/` est du code. Les produits de compilation ne vont pas dans git, ils sont dans les Releases de ce dépôt. Ces fichiers ne sont pas la livraison de l'amont; nous les avons compilés en copiant `overlay/` sur le code de l'amont. L'amont répond du code et pas de ces fichiers.

| Pièce jointe | Taille | Ce que c'est |
| --- | --- | --- |
| `qemu-system-x86_64.exe` | 257 691 648 o | QEMU relié de nouveau contre la `libreims_vgpu.a` compilée depuis ce dépôt (`--target-list=x86_64-softmmu`, `--disable-werror`). Cette machine tourne avec, et les touches du lancer de rayons en viennent. Relié le 2026-12-13 18:35: point deux du lancer de rayons, le canal de tampon propre des fonctions d'intersection; point trois, l'intersector de triangles appelé sur la machine; point quatre, émettre des rayons dans le pipeline de rendu, avec `supportsRaytracingFromRender` passé à true sur preuve de sonde; plus une régression de compilation corrigée, causée par un argument de trop au site d'appel de l'intersector de box quand il n'y a pas de tampon possédé. Les quatre sondes PASS. |
| `reims-graphics.bundle.zip` | 880 081 o (2 491 536 o décompressé) | Le bundle de pilote Metal côté invité, non signé, va dans `CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle`. |
| `libreims_vgpu.a` (non joint) | 295 269 924 o | Bibliothèque statique, nécessaire pour relier QEMU de nouveau, avec `lib/pkgconfig/reims-vgpu.pc` et `include/reims_vgpu.h` (76 896 o). Compilez-la selon `docs/build.md`; demandez et elle est déposée. |
| `libreims_vgpu.dll` (non joint) | 179 615 744 o | Le même code en DLL, pour l'usage direct dans le processus hôte. Pareil: compilez ou demandez. |
| `reims-vgpu-source-snapshot-20261208.zip` | 20 549 351 o (56 Mo décompressé) | Instantané de tout l'arbre de sources qui a produit les fichiers ci-dessus, 2 017 fichiers, dossiers de compilation retirés. Il acquitte l'obligation de sources de la GPL. |

Où se trouve le code correspondant a changé. Au début nous supposions que les artefacts étaient un commit master de l'amont plus `overlay/`. Le 2026-12-12 nous avons récupéré l'amont et comparé fichier par fichier, et la supposition ne tenait pas.

- Le HEAD de l'amont était `e9ac43bc` (12-11) alors. Contre cette base, notre arbre diffère dans le périmètre du code sur 201 fichiers au contenu différent, plus 24 fichiers que l'amont a et que nous n'avons pas.
- `overlay/` contient 93 fichiers. 48 viennent de la passe de lancer de rayons, 47 différents de l'amont et 1 identique. Les 45 autres ont été repris de l'amont le 2026-12-12 en deux lots: l'implémentation du ratio de fenêtre de `de3b20bd` et son module d'icônes, 41 fichiers, et le plafonnement du pool Shared par la RAM de l'invité de `a6db15eb`, dont `pool.rs`, `pool/takes.rs` et `pool/tests.rs`. Les quelque 150 fichiers différents restants ne sont pas nos modifications; cet arbre lui-même est une autre version que l'amont d'aujourd'hui.
- Nous avons aussi comparé un par un les 323 commits de l'amont entre 12-06 et 12-09. La différence la plus petite restait 225 entrées, 202 modifiées et 23 supprimées. Aucun commit de l'amont ne reconstitue cet arbre.

Donc ces binaires correspondent à un arbre de sources décompressé le 2026-12-08 à 02:xx plus l'`overlay/` actuel (93 fichiers). Il n'égale aucun commit de l'amont, donc nous n'écrivons pas un joli « commit X de l'amont plus overlay ». Le code correspondant est la pièce jointe `reims-vgpu-source-snapshot-20261208.zip`: 2 017 fichiers, 56 Mo, avec `vendor/`, `target/` et `build/` retirés et tout le reste tel quel. Décompressez-le, copiez `overlay/` en entier par-dessus, et ce que vous compilez, ce sont ces binaires. Comment compiler est dans [docs/build.md](docs/build.md).

Le côté QEMU n'est pas touché et peut être figé. Base `c143c2f437a0c6388bc90091aab8518624ec1b9f`, et ce dépôt n'a pas changé un caractère du code de QEMU: `git status --porcelain` ne montre que `?? build-reims/`, et `git diff HEAD --stat` est vide. Prenez donc le code de QEMU de l'amont tel quel.

Licence. Le code de l'amont est redistribué sous GPL-2.0-or-later ou LGPL-3.0-or-later, le destinataire choisit, le copyright restant aux auteurs de l'amont. Le côté QEMU est GPL-2.0-or-later. La GPL exige que le code correspondant soit disponible lors de la distribution de binaires, et `reims-vgpu-source-snapshot-20261208.zip` est ce code, donc la combinaison est conforme et le code de l'amont n'a pas à entrer dans le dépôt git.

## Scripts côté hôte

Il n'y avait pas de SSH sur cette installation, et le QEMU lancé avec `-display none` n'avait ni `hostfwd` ni dossier partagé. Ces scripts étaient le seul moyen de le piloter.

| Script | Rôle |
| --- | --- |
| `scripts/launch-qemu.cmd` | la commande QEMU que cette machine exécute vraiment: WHPX, 6 SMP, 8GB, q35, `reims-graphics-pci` 2560x1440, réseau user. Les chemins dedans, `D:\ReimsVMs` et l'emplacement de QEMU, sont ceux de cette machine; changez-les. |
| `scripts/qmp.ps1` | envoie une commande QMP par la socket unix (`-Socket`), par exemple `screendump` |
| `scripts/qmpseq.ps1` | une session QMP complète: capture, puis touches une à une par qcode toutes les 120ms, ou saisie d'un bloc de texte |
| `scripts/vmclick.ps1` | poste `WM_MOUSEMOVE`, `WM_LBUTTONDOWN` et `WM_LBUTTONUP` à la fenêtre QEMU pour cliquer dans l'invité, coordonnées issues du framebuffer de l'invité |
| `scripts/vmtype.ps1` | tape du texte dans l'invité touche par touche, majuscules et symboles par combinaisons de shift |
| `scripts/vmdrag.ps1` | fait glisser une fenêtre dans l'invité |

`vmclick.ps1` existe parce que l'injection de souris intégrée de QMP ne marche pas ici. Chaque `input-send-event` avec `btn` ou `rel`/`abs` renvoie `{"return": {}}`, et l'invité ni ne bouge ni ne voit le clic. Le clavier par QMP marche, à condition d'envoyer les événements un par un; 30 ou plus d'un coup et des touches se perdent. Alignez la zone cliente de la fenêtre sur le framebuffer de l'invité un à un (cette VM fait 2336x1316, origine de fenêtre à l'écran 112,24) et les coordonnées envoyées valent les coordonnées de l'invité.

## Quand ça casse: prenez le journal d'abord

Ne décrivez pas le symptôme d'abord, donnez le journal d'abord. Avec un journal on peut pointer la couche, backend Vulkan de l'hôte, protocole filaire, pilote de l'invité ou l'app elle-même; sans, il ne reste que deviner. Les trois étapes ci-dessous vont du plus rapide au plus complet, donnez-les toutes si vous pouvez.

Étape un, le journal de l'hôte. Une commande sous Windows suffit. Le script de démarrage redirige déjà stdout et stderr de QEMU vers `D:\ReimsGo\qemu-launch.log`, donc le journal est toujours là. Pour des lignes de pilote plus fines, mettez une variable d'environnement avant de démarrer:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # trace est le plus complet, mais énorme
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Joignez `host-tail.log`. Si le temps entre reproduire et échouer est court, le `qemu-launch.log` entier est mieux.

Étape deux, le journal de l'invité, choisissez l'un des deux. Le moins d'effort, un fichier à envoyer, demande le mot de passe admin:

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Texte seul, sans paquet:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` est un fichier unique, envoyez-le en pièce jointe. `rgfx-client.log` est du texte brut, facile à coller dans le message.

Étape trois, la commande que vous avez lancée. Pour toute commande de rendu, de sonde ou de reproduction d'app, ajoutez `2>&1 | tee run.log` pour que le journal et la commande exacte restent ensemble. Comme la preuve de lancer de rayons de ce dépôt, une commande donne à la fois quelle était la commande et quel était le résultat:

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

Apportez ces quatre et les questions de suivi s'arrêtent presque:

1. configuration, la sortie de `system_profiler SPDisplaysDataType` dans l'invité (nom du GPU, version de Metal, VRAM), plus CPU, RAM et version de Windows de l'hôte;
2. `host-tail.log` ou le `qemu-launch.log` entier;
3. `rgfx.logarchive` ou `rgfx-client.log`;
4. étapes de reproduction, chaque commande du démarrage à l'échec, réduite à la plus petite scène possible, car une scène plus petite se localise plus vite.

Avec les quatre, la plupart des problèmes se localisent en une passe. Sans journaux il ne reste que l'essai-erreur, la route la plus lente pour les deux côtés.

## Limites

- `vendor/qemu` n'est pas ici; c'est le sous-module de l'amont.
- Aucun binaire commité: l'image disque macOS, les produits de compilation de QEMU et les chaînes d'outils restent dehors, et les quelques gros fichiers compilés vivent seulement dans les pièces jointes des Releases.
- Un hôte, une carte, une compilation macOS. Les chiffres ont été mesurés sur cette machine, et la variation citée dans le texte est entre passes répétées dessus, pas entre machines.
- Les scores Geekbench 6 et Geekbench 7 ne sont pas comparables; détails sur la page de détail du benchmark.

## Licence

Les fichiers sous `overlay/` sont du travail de l'amont, redistribué selon les conditions du projet: GPL-2.0-or-later ou LGPL-3.0-or-later, le destinataire choisit, copyright aux auteurs. Voir `LICENSE` et `LICENSES/` de l'amont. Les documents et scripts écrits ici sont fournis aux mêmes conditions. Metal et macOS sont des marques d'Apple Inc.; ce dépôt n'a aucun lien avec Apple Inc. ni avec les auteurs de reims-vgpu, et n'est pas cautionné par eux.
