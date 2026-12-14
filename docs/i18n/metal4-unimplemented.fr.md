# Stubs Metal 4 : ce que nous avons réellement construit, ce qui reste vide et pourquoi

<!-- édition fr · 1:1 avec l'édition chinoise de référence · sections, tableaux et sorties mesurées conservés à l'identique -->

Ce document répond à trois questions : quelles classes `MTL4` du bundle invité sont de vraies implémentations, quels points d'entrée sont refusés directement, lesquels sont acceptés sans faire le travail, et où chacun bloque. Il se termine par une section dédiée à l'état des stubs de ray tracing, parce que c'est précisément là que beaucoup de choses ont bougé ces derniers jours.

Toutes les affirmations sont adossées au code : `overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`, numéros de ligne d'après cet overlay.

> **Périmètre d'application (important)** : tout ce qui suit — jugements sur l'état d'implémentation, sorties de sonde, chiffres de performance, commandes de reproduction et conclusions — n'a été **mesuré que sur l'unique configuration auto-construite de l'auteur** : hôte Windows plus invité x86_64 macOS (QEMU + reims-vgpu), GPU côté invité mesuré comme `AMD - GeForce RTX 5060 Ti`, avec les versions de pilote et de bundle en vigueur aux dates indiquées. **Sur une autre machine, un autre GPU, une autre version de pilote, un autre hôte ou une autre plateforme invitée, ni le fonctionnement ni l'identité des résultats ne sont garantis.** Rien ici ne se porte garant d'un environnement tiers ; ce sont vos propres mesures qui font foi.

## 一、Les classes MTL4 réellement implémentées : six classiques plus les deux du compilateur (revue 2026-12-15)

Parmi les objets `MTL4` exigés par Metal 4, six sont implémentés chez nous. Tous passent par le même protocole filaire classique : il n'existe pas de transport Metal 4 propre.

| Classe | Protocole implémenté | Ce qu'elle fait réellement | Limite connue |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | simple jeton : l'allocation n'occupe aucune mémoire, `allocatedSize` vaut 0, `reset` ne fait rien | aucun chemin de récupération par allocateur côté fil ; la mémoire vient réellement du command buffer classique |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | récupère un `MTLCommandBuffer` sur l'unique file classique du device à chaque `beginCommandBuffer…` ; `renderCommandEncoderWithDescriptor:` et `computeCommandEncoder` créent de vrais encodeurs ; `endCommandBuffer` ne fait que comptabiliser ; au submit, `rgfxSubmit` valide le buffer classique ; les groupes de debug passent au travers | Metal 4 n'a pas de résolution de dépendances côté GPU ; l'ordre d'enregistrement vaut ordre de soumission |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` appelle `rgfxSubmit` un par un ; `signalEvent:value:` et `waitForEvent:value:` passent par un buffer classique ne portant que cette opération, ce qui les maintient dans l'ordre de codage | pas de drawable, pas de mapping sparse |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | mémorise quatre noms par slot : adresse GPU du tampon, ID de ressource du tampon, ID de texture, ID de sampler | `setAddress:attributeStride:atIndex:` range aussi le stride (`_bufferStrides`, et l'encodeur de rendu envoie réellement `setVertexBuffer:offset:attributeStride:atIndex:`) ; la table elle-même ne lie rien, la liaison se fait dans `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | pose du pipeline, `setArgumentTable:` avec résolution et liaison par slot, mémoire de groupe, `dispatchThreadgroups:…`, `dispatchThreads:…` (conversion threads → groupes), dispatch indirect par adresse GPU (résolution en tampon + offset d'abord), `endEncoding` | `setImageblockWidth:height:` est un appel vide ; `dispatchThreadsWithIndirectBuffer:…` ne code rien |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | copie intégralement un `MTL4RenderPassDescriptor` vers un pass classique (attachments, valeurs de clear, load/store, taille, `visibilityResultBuffer`), découpe `setArgumentTable:atStages:` en étages vertex, fragment et tile, puis appelle les setters classiques slot par slot ; `endEncoding` referme | tous les autres sélecteurs passent par `forwardingTargetForSelector:` vers l'encodeur classique ; ce qui n'est pas relayé n'a pas d'implémentation propre |

Un point souvent mal lu : le commentaire d'en-tête (vers les lignes 471–485) affirme encore que les encodeurs Metal 4 « ne sont pas encore ici » et que `renderCommandEncoderWithDescriptor:` et `computeCommandEncoder` renvoient toujours nil. **Ce commentaire est plus ancien et aujourd'hui périmé.** Les deux points d'entrée renvoient de vrais encodeurs.

Deux sélecteurs privés sont également câblés : `newCommandQueue4` renvoie une `MTL4CommandQueue` ordinaire et `newDevicePoolAliasedCommandAllocator` un allocateur ordinaire. Ce dernier n'occupant de toute façon aucune mémoire, « aliasing » n'est plus un aliasing.

## 二、Points d'entrée qui refusent directement : nil, erreur ou une ligne de journal unsupported

> **Vérification du 2026-12-14 (invité `~/r/guest/bundle/src`, 223 fichiers, état 12-14)** : les huit points de cette section ne sont plus des refus. Le paquet filaire contient les classes et les corps ; chaque ligne porte « **implémenté en 12-14** » avec fichier et ligne. Le `overlay/guest/bundle/src` du dépôt est l'instantané de 18 fichiers du 12-08 et reste sur la version de refus. C'était exactement la cause de l'erreur de cette section, et ce n'est pas une régression de l'implémentation. « Implémenté », pour les classes de compteurs, signifie : l'objet et le stockage existent réellement, mais les valeurs d'échantillon sont remplies avec `MTLCounterErrorValue` (0xFF…) ou 0. Le point d'entrée ne renvoie donc pas nil, mais les valeurs ne sont pas de vrais compteurs GPU. Ces deux choses doivent être dites séparément.

### Compilateur et données de pipeline

| Point d'entrée | Retour | Domaine/code d'erreur | Raison |
| --- | --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **implémenté en 12-14** : `RgfxMTL4Compiler` (non nil) | aucun (pas d'erreur) | La phrase précédente « pas de classe d'implémentation ni de commande de compilation dans le fil » suivait l'instantané 12-08. Le fil `Unsupported.mm:262` renvoie `[[RgfxMTL4Compiler alloc] initWithDevice:label:]`, `RgfxMTL4Compiler.mm` (`@implementation` ligne 1589) transmet le `MTL4LibraryDescriptor` au `newLibraryWithSource:options:error:` classique du device, `RgfxMTL4CompilerTask` (ligne 1904) prend en charge la forme completionHandler. `pipelineDataSetSerializer` reste nil, faute de sérialisation d'ensemble dans le fil ; les deux variantes `newDynamicLibrary:` du compilateur signalent explicitement « Dynamic libraries have no creator on this device » |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1 (`MTLDeviceErrorNotSupported`), « Device does not support Metal 4. » | aucun chemin archive/inverse-archive, donc toute URL (y compris nil) est refusée |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | journal | aucune commande filaire correspondant à la sérialisation d'ensemble de pipelines |
| `newPipelineLibraryWithFilePath:error:` | nil | journal | le format de fichier de bibliothèque de pipelines est privé Apple |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 → `MTLBinaryArchiveDomain` 2 « At least one option must be set. » ; options≠0 → unsupported | le point d'entrée binary library de Metal 4 refuse toujours. **Mais la chaîne classique `MTLBinaryArchive` est vivante** : `newBinaryArchiveWithDescriptor:` crée réellement un objet (`RgfxMetalDevice+Pipelines.mm:1218`), `RgfxBinaryArchive` possède un add complet ( fonctions de pipeline compute, render, tile et mesh, function, library) et `serializeToURL:error:` (vérification du répertoire parent, assemblage via `rgfxWriteArchiveFile`, écriture atomique via `RgfxWriteFileWhole`, `RgfxBinaryArchive.mm` à partir de la ligne 666 plus `RgfxBinaryArchiveFile.cpp`). L'ancienne phrase « une binary library exige la sérialisation de la sortie de compilation, absente du fil » ne vaut plus que pour Metal 4 |

### Compteurs et horodatages

| Point d'entrée | Retour | Raison |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **implémenté en 12-14** : `RgfxCounterHeap`, non nil (nil seulement si descriptor nil ou `count==0`) | le paquet filaire contient `RgfxCounterHeap.mm` : tampon partagé `count * 8B` possédé par le pilote, valeur initiale 0 (« personne n'a écrit » équivaut à la valeur de resolve invalide 0), `resolveCounterRange:` et `invalidateCounterRange:` font réellement le travail. L'ancienne phrase « aucune commande Metal 4 counter heap dans le fil » visait l'absence d'une commande d'écriture d'entrée côté GPU ; le point d'entrée lui-même ne refuse pas |
| `newCounterSampleBufferWithDescriptor:error:` | **implémenté en 12-14** : `RgfxCounterSampleBuffer`, non nil | `RgfxMetalDevice+Resources.mm:640` crée un vrai objet, `RgfxCounterSampleBuffer.mm` déduit le stride de `counterSet.counters` (ensemble vide compté comme 1), crée un `MTLBuffer` partagé et le remplit par `memset(0xFF)` ; tous les échantillons se lisent comme `MTLCounterErrorValue`, donc pas de vrais compteurs. Seulement si descriptor est nil ou `sampleCount==0` on obtient `MTLCounterErrorDomain`/`Invalid` |
| `resolveCounters:withRange:` | **vrai resolve** : délègue à `resolveCounterRange:` (le partagé donne des valeurs, le privé ou un dépassement de plage donne nil) | l'ancien « nil » contredit la source : `Resources.mm:663` renvoie `return [buffer resolveCounterRange:range]` |
| `writeTimestampIntoHeap:atIndex:` | **écrit silencieusement et ne journalise pas** | `Unsupported.mm:674` a un corps vide, le commentaire précise : cette voie ne porte pas de requête d'horodatage, l'entrée reste 0 |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **réellement implémenté** : résout l'adresse GPU de la `MTL4BufferRange` via `RgfxAddressIndex` vers un tampon, puis envoie une copie classique | l'ancien « unsupported » contredit la source : `Unsupported.mm:682` est une vraie implémentation |

### Ray tracing : créer, lier, construire, instances, tas, taille compacte et blit→build dans le même tampon passent tous

Il faut séparer : le côté hôte était prêt depuis longtemps, la classe d'objet invitée, les points d'entrée de création et l'encodeur de construction sont implémentés et ont touché sur un vrai invité macOS (`HIT_DISTANCE: 1.000`). **La phrase plus haut dans ce document, « l'encodeur de construction renvoie encore nil », est périmée** ; font foi cette section et la section « état d'implémentation » en fin de document. La deuxième mesure du 2026-12-12 a par ailleurs réfuté les quatre points restants de la version précédente (construction d'instances, création sur le tas, création sur tampon propre, réécriture de la taille compacte) : avec le paquet pilote réellement installé, les quatre passent, les preuves sont dans « Deuxième mesure » plus bas. Le même jour, la faille sémantique « dans le même command buffer, écrire les sommets par blit puis construire » a été fermée : `mtas_stream`, `stream2` et `stream3` passent tous de `-1.000` à `1.000`, `mtas_query` et `mtas_inst` ne régressent pas. Il reste exactement une vraie faille : la table de fonctions d'intersection, faute de table de fonctions appelable et de SBT côté hôte.

**La partie déjà implémentée (tout ajouté par nous, absent de l'amont) :**

| Couche | Ce qui a été réellement fait | Comment c'est vérifié |
| --- | --- | --- |
| Backend Vulkan de l'hôte | `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` créé (67 447 octets, 1 342 lignes) : `make`, `build_triangles`, `build_instances`, `copy_to` (format compact inclus), `sizes_for_triangles`, `gpu_address`, `destroy`, jusqu'à `VkAccelerationStructureKHR` | l'amont `rt_platform/` n'a que 7 fichiers, `acceleration.rs` **manque** |
| Objet plateforme | trois trous dans `core/platform/device.rs` (`new_acceleration_structure`, build, copy) ; `rt_platform.rs` : `type AccelerationStructure = acceleration::Acceleration`, `pub mod acceleration` | ces membres des deux fichiers sont absents en amont |
| Protocole filaire | **six commandes** : `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f), `_BUILD` (0x220), `_COPY` (0x221), `_BUILD_INSTANCES` (0x222), `_BUILD_BOXES` (0x223), `_BUILD_CURVES` (0x224) — `overlay/crates/reims-vgpu-graphics/src/wire.rs:1687-1707` (l'édition précédente n'en listait que les quatre premières) | dans `wire.rs` amont, `ACCELERATION_STRUCTURE` apparaît une fois et zéro commande |
| Décodeur hôte | **six branches** dans `crates/reims-vgpu/src/graphics/decode/mod.rs` (numéros de ligne revérifiés le 2026-12-15 sur l'instantané overlay) : CREATE (5494), BUILD (5513), COPY (5635), BUILD_INSTANCES (5653), BUILD_BOXES (5725), BUILD_CURVES (5787) ; les anciens numéros datent d'avant box et curve, cycle de vie par ID d'objet (`ObjHandle::AccelerationStructure`) | aucune branche de ces commandes dans le décodeur amont |
| Liaison invitée | `setAccelerationStructure:atBufferIndex:` côté compute (op 8224) et les cinq étages de rendu vertex/fragment/tile/object/mesh (op 4191), passés de **l'implémentation vide à un vrai codage** (`computeSetAccelerationStructure` / `renderSetAccelerationStructure`) | en amont la ligne est `if (as != nil) RGFX_UNSUPPORTED("ray tracing")`, pas un octet ne sort |
| En-tête C | `include/reims_graphics_wire.h` synchronisé avec ces six opérations (0x21f-0x224) et les opérations de liaison | absent en amont |

**Ajouté le 2026-12-12 et compilé dans le vrai invité :**

| Couche | Ce qui a été fait | Fichier |
| --- | --- | --- |
| Classe d'objet invitée `MTLAccelerationStructure` | `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>` créée ; fabrique `+accelerationStructureWithSize:type:device:serializer:` ; `size` est la taille de création, `gpuAddress` vaut 0 (le placement est fait par l'hôte, le create filaire ne porte pas d'adresse), `allocatedSize` = size, `storageMode` et `resourceOptions` sont Private, `hazardTrackingMode` Tracked, `cpuCacheMode` DefaultCache ; `dealloc` passe par `rgfxRetireThen:nullptr`, le même chemin de récupération que les autres ressources | `RgfxAccelerationStructure.h` / `.mm` (nouveaux) |
| Points d'entrée de création du device | quatre créations réelles : `newAccelerationStructureWithSize:`, `…WithSize:resourceIndex:`, `…WithDescriptor:`, `…WithSize:withDescriptor:` ; les trois derniers prennent le niveau bottom/top dans le `type` du descripteur (absent, bottom level = 1). Les deux variantes `…WithBuffer:offset:` de l'instantané du dépôt renvoient nil (raison d'alors : le create n'a pas de champ tampon, renvoyer un objet « posé sur le tampon propre de l'app » aurait été un mensonge). **La version paquet filaire a implémenté les deux, mesuré `OVER_BUFFER_BUILD_STATUS: 4` / `OVER_BUFFER_HIT: 1.000`** | `RgfxMetalDevice+AccelerationStructure.mm` (nouveau) |
| Commande filaire | `RgfxSerializer::createAccelerationStructure(size, ty)` : réserve `obj_id`, remplit `RgfxOpAccelerationStructureCreate{as_obj_id,size,ty}` et poste `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f) ; si `size==0`, renvoie une valeur vide | `RgfxSerializer.hpp` / `.cpp` |
| Interrogation de taille | `accelerationStructureSizesWithDescriptor:` estime à partir du nombre de triangles : structure 160 o par triangle plus 4096 o de page initiale, scratch 224 o par triangle, tout arrondi à 4 Kio ; `heapAccelerationStructureSizeAndAlignWithSize:` / `…WithDescriptor:` calculent pareil, alignement 4096. **Estimation généreuse**, pour que le `VK_BUFFER` alloué par l'hôte à cette taille suffise à coup sûr | `RgfxMetalDevice+Queries.mm` |
| Table de refus | dans `RgfxMetalDevice+Unsupported.mm`, les six sélecteurs de création et `accelerationStructureSizesWithDescriptor:` sortent du refus, seul `newIntersectionFunctionTableWithDescriptor:` reste (revérifié le 2026-12-15 dans le paquet vif : cette entrée dit toujours `RGFX_UNSUPPORTED(kRayTracing); return nil;` à la ligne 314, les tables doivent donc être créées sur un pipeline state) | `RgfxMetalDevice+Unsupported.mm` |

**Preuve de compilation (pas seulement des fichiers modifiés, mais compilés dans l'invité) :**

- Environnement : `hhh@hhhdeiMac`, Darwin 25.6.0 / macOS 26.7.3, `xcrun clang++` utilise `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`.
- `cd /tmp/R5/guest/bundle && make bundle` → code de sortie 0, `grep -c "error:"` = 0, sortie `build/reims-graphics.bundle` 2 350 536 octets.
- Les nouveaux objets sont bien présents : `build/obj/x86_64/shell/RgfxAccelerationStructure.o` (20 584 o), `RgfxMetalDevice+AccelerationStructure.o` (5 616 o).
- Symboles de la sortie : `nm -gU` montre `_OBJC_CLASS_$_RgfxAccelerationStructure`, `_OBJC_METACLASS_$_RgfxAccelerationStructure`, `__ZN14RgfxSerializer27createAccelerationStructureEyj` ; `strings` montre le nom de classe et les cinq sélecteurs `newAccelerationStructureWithSize…`.
- La seule erreur de la première passe fut que `RgfxAccelerationStructure.mm` utilisait `rgfxLogFirst` sans inclure `RgfxLogOnce.hpp` ; après ajout de l'include : 0 erreur.

**Preuve d'exécution (vraie machine, nouveau pilote installé dans le chemin de chargement système) :**

Le programme de test `mtas_create.m` (`MTLCreateSystemDefaultDevice()` → créer la structure → interroger les tailles → interroger l'encodeur), deuxième artefact (2 355 288 octets, 00:48), installé dans
`/System/Volumes/Data/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/ai.aneesiqbal.reims-graphics/reims-graphics.bundle/Contents/MacOS/reims-graphics`
(`/Library/GPUBundles/reims-graphics.bundle` pointe là-dessus) et exécuté sur place :

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
コード de sortie = 0
```

Trois conclusions : la création aboutit réellement (la logique invitée ne renvoie nil que si l'hôte refuse ou si l'état n'est pas OK ; ici c'est `NON_NIL`, donc CREATE a traversé le fil jusqu'à l'hôte et l'hôte a répondu OK). Pour 1000 triangles, 167 936 / 229 376 octets ont été estimés, ce qui correspond à 160 o et 224 o plus l'alignement de page 4 Kio. Au moment du test, le sélecteur d'encodeur existait mais renvoyait nil (le deuxième point ci-dessous décrit comment il est devenu un vrai objet).

Défauts trouvés et corrigés dans cette passe (tous font partie de l'implémentation) :

1. L'estimation de taille ne lisait que le `triangleCount` du descripteur lui-même et obtenait 0 pour un `MTLPrimitiveAccelerationStructureDescriptor` (géométries dans le tableau `geometryDescriptors`), donc ne signalait que 4096 octets pour 1000 triangles — sous-allocation. Désormais `geometryDescriptors` est sommé et les descripteurs d'instances comptés par `instanceCount` (une unité par instance, généreux).
2. `accelerationStructureCommandEncoder` / `…WithDescriptor:` n'avaient alors aucune implémentation dans le pilote, et un appel de l'app mourait sur `unrecognized selector`. Les deux sélecteurs ont d'abord été remplis (retour nil), **puis transformés en vrai encodeur** : `RgfxAccelerationStructureCommandEncoder` (`RgfxCommandObjects.mm` lignes 1869–2118, 250 lignes), avec `buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:`, `copyAccelerationStructure:toAccelerationStructure:`, deux surcharges `refitAccelerationStructure:` (implémentées par reconstruction complète) et `copyAndCompactAccelerationStructure:toAccelerationStructure:` (par copie), plus `endEncoding` ; sur la vraie machine `ASC_ENCODER: NON_NIL`, `BUILD_STATUS: 4`, `HIT_DISTANCE: 1.000`. **Ces deux sélecteurs ne renvoient plus nil, et l'ancien « toujours RGFX_UNSUPPORTED » est périmé.**

**Ce qui n'est pas encore fait :**

| Faille | État | Blocage |
| --- | --- | --- |
| BUILD / COPY en flux de commandes | l'invité utilise toujours un message immédiat sur l'anneau de contrôle (`RgfxSerializer.cpp` ligne 1110 `m_control.tryPost(RGFX_CMD_ACCELERATION_STRUCTURE_BUILD …)`, `wire.rs` n'a pas de `RGFX_OP_*ACCEL*`). **Le 2026-12-12, un flush différé a été ajouté côté hôte** : le point de flush est après `finish_command_buffer` de ce tampon, et les sommets sont lus depuis la copie côté GPU ; le même tampon passe ainsi de `-1.000` à `1.000` du blit au build | sémantiquement équivalent, juste une soumission de plus ; pour l'ordre de codage Metal exact il faut une famille d'opérations dans le protocole, c'est un point d'optimisation |
| Table de fonctions d'intersection | **ajoutée le 2026-12-12** : points d'entrée de création au niveau pipeline (1 compute et 5 rendu, tous les étages), classe `RgfxIntersectionFunctionTable`, entrées triangle opaque, liaison dans les cinq étages de rendu et l'encodeur compute, sonde sur la vraie machine `RESULT: PASS` (voir « 八 ») | restent seulement les intersecteurs personnalisés (box/curve) et la lecture de la table dans un shader de rendu ; les deux sont dans la couche de traduction, détails dans « 八 » |
| AS sur le tas | dans l'instantané, `RgfxHeap.mm` refuse à 5 endroits (lignes 679/685/692/699/707) ; **le paquet filaire l'a implémenté** : `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | l'instantané retarde sur le paquet ; il faut récupérer les sources correspondantes du paquet, ou ajouter au instantané l'ID de tas plus l'offset du CREATE |
| Construction d'instances côté invité | dans l'instantané, le corps de la méthode ne lit que `geometryDescriptors.firstObject`, exige un `vertexBuffer` et sort immédiatement sur un descripteur d'instance ; **le paquet filaire l'a implémenté** : `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000` | même « instantané derrière le binaire » ; la branche instance ajoutée dans l'overlay diverge de l'implémentation du paquet et c'est du code d'essai non vérifié |
| AS sur le tampon propre de l'app | les deux variantes de l'instantané renvoient nil (`RgfxMetalDevice+AccelerationStructure.mm` lignes 73/79) ; **le paquet filaire l'a implémenté** : sélecteur présent, `NON_NIL`, après build `HIT 1.000` | comme ci-dessus |
| Réécriture de la taille compacte | les deux surcharges de l'instantané signalent `RGFX_UNSUPPORTED` ; **le paquet filaire l'a implémenté** : `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | comme ci-dessus |

**Pourquoi l'encodeur tourne maintenant alors que la sémantique n'est pas encore stricte :**

CREATE, BUILD, COPY et BUILD_INSTANCES sont traités sur l'hôte comme **message immédiat sur l'anneau de contrôle** (`RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` = 0x220, exécuté immédiatement à `decode/mod.rs` ligne 5513), tandis que les blits et compute d'un command buffer classique sont des opérations ordonnées par le GPU. Ce décalage a été fermé côté hôte le 2026-12-12 : le build est d'abord mis en attente à la réception (`PendingBuild` / `deferred_builds`) et n'est exécuté qu'après `finish_command_buffer` du command buffer suivant, les sommets étant lus de préférence dans la copie côté GPU (le mapping invité n'est jamais réécrit par le GPU ; seules les parties écrites par le CPU y sont non nulles). Résultat : `STREAM_HIT_DISTANCE` passe de `-1.000` à `1.000`, `stream2` et `stream3` redeviennent normaux, `query` et `inst` ne régressent pas. Pour l'ordre de codage Metal exact, BUILD devrait devenir une vraie opération du flux de commandes (l'invité `RgfxEncoder` ajoute, l'hôte `decode` reçoit une branche d'opération), mais c'est un point d'optimisation et non une faille.

En une phrase : **création, liaison, construction de triangles, requête de rayon, construction d'instances, création sur le tas, création sur tampon propre, réécriture de la taille compacte et blit→build dans le même tampon passent tous avec le paquet pilote filaire ; sur la vraie machine `HIT_DISTANCE: 1.000`, y compris à travers une TLAS. La phrase « la seule vraie faille restante est la table de fonctions d'intersection » est **annulée par la revue du 2026-12-15** : la table passe désormais côté pipeline state (entrées, cinq étages de rendu plus l'encodeur compute, lecture du slot de table visible dans le shader de rendu, tout PASS sur machine réelle). Restent seulement 8.16 (un dispatch, plusieurs tables avec leurs propres paramètres d'intersector) et l'entrée device `newIntersectionFunctionTableWithDescriptor:` qui renvoie encore nil. Voir la section 9.**

### Pointeurs de fonction et fonctions binaires

- `functionHandleWithBinaryFunction:` → nil. Le fil possède bien la commande classique function handle (0x236), mais l'objet `MTL4BinaryFunction` lui-même manque : sans compilation ni sérialisation, on ne peut pas parler de handle.

### Bibliothèques dynamiques : deux réellement implémentées, quatre refusées

Le brouillon précédent disait « tout nil, cette couche n'existe pas dans le fil ». Cela contredit la source et a été corrigé après la vérification du 2026-12-12 :

| Point d'entrée | Réalité | Preuve |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **réellement implémenté** : exige `MTLLibrary.type == MTLLibraryTypeDynamic`, passe par `RgfxDynamicLibrary` plus `createDynamicLibrary`, et l'hôte doit renvoyer OK, sinon pas d'objet ; pour un non-dynamic, `MTLBinaryArchiveDomain` 5 (même texte que mesuré sur un Mac x86) | `RgfxMetalDevice+Pipelines.mm:680` ; `RgfxSerializer.cpp:1530` ; `RGFX_CMD_DYNAMIC_LIBRARY_CREATE = 0x239` dans `wire.rs:1478` |
| `newDynamicLibraryWithURL:error:` | **réellement implémenté** : lit le `.metallib` et rapporte les erreurs comme le Mac x86 (URL nil, échec de lecture, tranche AIR manquante, type non dynamic) | même fichier à partir de la ligne 725 |
| `newDynamicLibrary:computeDescriptor:error:`, `newDynamicLibraryWithDescriptor:error:`, `newDynamicLibraryFromURL:error:`, `newDynamicLibraryWithURL:options:error:` | toujours nil, `MTLDynamicLibraryDomain` / `MTLDynamicLibraryErrorUnsupported` | `RgfxMetalDevice+Unsupported.mm:303–334` |

La possibilité de s'en servir dépend aussi de l'hôte : sans le trait `RGFX_FEATURE_DYNAMIC_LIBRARIES`, on obtient `setCarriesDynamicLibraries(false)` et les deux premiers signalent aussi unsupported (`RgfxMetalDevice.mm:1356`). La formulation correcte est donc « protocole et côté invité présents, l'hôte doit annoncer ce trait pour que cela passe ».

### Objets de disposition d'arguments

`newArgumentEncoderWithLayout:`, `newIndirectArgumentEncoderWithLayout:`, `newIndirectArgumentBufferLayoutWithStructType:` → nil. Les arguments de ce projet sont traités côté hôte selon la disposition du descripteur (`RgfxArgumentEncoder`) ; le modèle d'objet de disposition d'Apple n'est jamais utilisé, un objet de disposition invité n'aurait aucun sens sur le fil.

### Ressources, sparse et divers

| Point d'entrée | Retour | Raison |
| --- | --- | --- |
| `newTensorWithDescriptor:error:` (deux surcharges) | nil + `MTLTensorDomain` / `InternalError` | aucune commande tensor dans le fil, aucun backend côté hôte |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | le device ne crée pas de tas sparse, le placement sparse n'a pas où se poser |
| `newSharedTextureWithHandle:withResourceIndex:` | **implémenté en 12-14** : délègue à `newSharedTextureWithHandle:` et renvoie une vraie texture partagée | l'ancien « nil, l'appelant ne peut pas fournir d'ID » contredit la source : `RgfxMetalDevice+Resources.mm:354/378`, commentaire : « un handle partagé porte le nom donné par le processus créateur, le côté ouvrant le conserve, et l'appelant n'impose pas de resourceIndex » |
| `newTextureViewPoolWithDescriptor:error:` | **implémenté en 12-14** : `RgfxTextureViewPool` (non nil) | l'ancien « pas de pool de vues dans le fil » contredit la source : entrée `Unsupported.mm:299`, `@implementation` ligne 1440 ; à l'intérieur un tableau de slots `resourceViewCount`, `setTextureView:atIndex:` crée de vraies vues (`newTextureViewWithPixelFormat:` et ainsi de suite), `rgfxStore:atIndex:` enregistre la vue dans le répertoire de noms utilisé pour la résolution des tables d'arguments et renvoie `gpuResourceID` |
| `newLateEvalEvent` / `newPerformanceStateAssertion:error:` / `newProfileWithExecutionSize:` | nil | aucun concept correspondant dans le fil |
| `newRenderPipelineStateWithTileDescriptor:…` (sync et async) | erreur en callback | pas de création de pipeline tile dans le fil ; le rendu tile n'est que partiellement possible dans le render pass |
| `newLogStateWithDescriptor:error:` | erreur `MTLLogStateErrorDomain` / `Invalid` | il n'existe pas d'état de journal de shader, ni dans le fil ni dans la runtime hôte |
| `MTL4CommandBuffer.machineLearningCommandEncoder` | nil | encodeur ML de Metal 4 : zéro commande `MACHINE_LEARNING` dans le fil |
| `signalDrawable:` / `waitForDrawable:` de `MTL4Queue` | journal unsupported | l'affichage utilise toujours les drawables classiques, la file Metal 4 n'a pas de sémantique de présentation |
| `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` de `MTL4Queue` | journal unsupported | aucune commande filaire pour le mapping de pages sparse |

## 三、Acceptés mais dégradés — et deux implémentations initialement prises à tort pour des no-op

Ces trois points ne signalent aucune erreur mais font réellement moins, ce qui laisse croire que tout a été pris en compte :

| Point d'entrée | Réalité |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **depuis 12-14 le stride n'est plus perdu** : il est rangé avec l'adresse dans `_bufferStrides`, et l'encodeur de rendu envoie réellement `setVertexBuffer:offset:attributeStride:atIndex:` en consommant le slot (`RgfxMetalDevice+Unsupported.mm:987–995` écrit, `:1364` utilise). L'ancien « le stride est jeté » décrit le comportement 12-08 |
| `renderCommandEncoderWithDescriptor:options:` | l'encodeur est réellement créé et relayé à la variante sans `options`, les `options` sont jetées : le découpage parallèle/interruptible de Metal 4 n'existe pas dans le fil classique (`Unsupported.mm:550`) |
| `MTL4CommandBuffer.useResidencySet:` / `useResidencySets:count:`, add/remove residency de `MTL4Queue` | le côté invité **suit réellement** : la classe `RgfxResidencySet` est implémentée (`RgfxResidencySet.mm:57`), `RGFX_RESIDENCY_SETS_ON_X86 = 1` (`RgfxResidencySet.h:62`), un NSCountedSet compte les utilisations, les allocations sont retenues dans l'ordre de soumission et les IOSurface sont nommées au submit ; s'il n'y a pas de commande residency sur le fil, c'est que l'hôte garde de toute façon cette allocation résidente de la création à la libération, donc la sémantique est déjà satisfaite |

**Implémentations que le brouillon jugeait mal et que nous avons corrigées (pas des no-op) :**

- `setImageblockWidth:height:` se comporte différemment dans les trois classes (réécrit après la vérification du 12-14, alors que les trois étaient mises dans le même sac) : **`RgfxComputeCommandEncoder` code réellement** (`RgfxCommandObjects.mm:6144` → `_enc->computeSetImageblockWidth(width, height)` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → hôte `ComputeCmd::SetImageblockWidth` → Vulkan `e.set_imageblock_size(width, height)`, `rt_platform/compute.rs:363`) ; **`RgfxIndirectComputeCommand` de l'ICB code aussi réellement** (`RgfxIndirectCommandBuffer.mm:1120`) ; **`RgfxMTL4ComputeEncoder` reste vide** (`RgfxMetalDevice+Unsupported.mm:1152` est `(void)width; (void)height;`). Le tableau du chapitre 1 dit donc « l'encodeur MTL4 est un appel vide » — c'est juste, et le brouillon qui tenait cela pour faux était lui-même l'erreur.
- `pushDebugGroup:` / `popDebugGroup:` de `MTL4CommandBuffer` : relayés au buffer classique, ils fonctionnent réellement depuis le début (le brouillon l'avait déjà ainsi, on conserve).

Si un jour une app se comporte bizarrement sous Metal 4, ce tableau mérite d'être consulté en premier : elle a peut-être suivi un chemin « accepté mais dégradé ».

## 四、Pourquoi ça ne passe pas : cinq racines

1. **Le paquet correspondant manque dans le fil.** Compteurs, ML, drawable, tensor, ensembles de pipelines, pools de vues — on cherche le nom des commandes dans `wire.rs`, on n'en trouve aucune. Ajouter une opération n'est pas une ligne de code, mais un travail simultané sur l'encodeur invité, le décodeur hôte, le backend Vulkan et cet en-tête C.
2. **Le backend manque côté hôte.** Même avec le paquet, l'hôte doit avoir quelque chose à exécuter : pipelines tile, tas sparse et inférence ML n'ont aucune implémentation existante.
3. **Une partie de la sémantique Metal 4 pousse sur des objets privés Apple.** `MTL4Compiler`, `MTL4Archive`, `MTL4BinaryFunction`, objets de disposition — leur comportement est défini dans le pilote Apple ; le bundle ne peut que construire un équivalent, et un équivalent exige soit de nouvelles commandes filaires, soit la connaissance du format binaire Apple.
4. **Conflit structurel avec le protocole filaire classique.** Metal 4 dit « la table lie, les threads planifient, la file soumet », le fil classique dit « le slot lie, les groupes planifient, une file ». Ce qui peut être aligné l'est (table→slot, threads→groupe, commit→commit classique) ; ce qui ne peut pas (threads-per-grid indirect, options d'encodeur de rendu parallèle) n'est pas codé et n'est pas présenté comme implémenté.
5. **Parfois il ne manquait que le dernier chaînon.** Le ray tracing en fait partie, et le 2026-12-12 deux chaînons ont été levés l'un après l'autre : backend Vulkan hôte (`rt_platform/acceleration.rs`, 67 447 octets), quatre commandes filaires, décodeur hôte, liaison invitée, classe invité `MTLAccelerationStructure` avec quatre points d'entrée de création **et l'encodeur de construction (`RgfxAccelerationStructureCommandEncoder`, vraie émission BUILD/COPY, sur la vraie machine `HIT_DISTANCE: 1.000`)** ; construction d'instances, création sur le tas et réécriture de la taille compacte passent aussi avec le paquet filaire. La table de fonctions d'intersection n'est plus un chaînon manquant : elle passe côté pipeline state et ses sondes donnent PASS (voir la section 8) ; il ne reste que 8.16 (un dispatch, plusieurs tables avec leurs propres paramètres) et la création au niveau device qui renvoie nil. Subsiste en outre le point d'optimisation consistant à faire passer BUILD du message immédiat sur l'anneau de contrôle à une opération du flux de commandes.

## 五、Ce qui manque pour avancer

| Capacité à ajouter | Où intervenir | Difficulté |
| --- | --- | --- |
| Ray tracing Metal 4 | l'encodeur de build est désormais utilisable, et avec le paquet filaire passent la construction d'instances, la création sur le tas, la création sur tampon propre et la réécriture de la taille compacte. Il reste deux choses : ① faire passer BUILD/COPY du message immédiat sur l'anneau de contrôle à des opérations du flux de commandes (l'invité `RgfxEncoder` ajoute, l'hôte `decode` reçoit une branche d'opération) ; ② la table de fonctions d'intersection (il faut d'abord, côté hôte, une table appelable et un mapping SBT) | le moment : un blit qui remplit des sommets dans le même tampon doit passer avant le build, donc il faut à terme le flux de commandes (aujourd'hui équivalent via le flush différé côté hôte). La table d'intersection suppose la chaîne binary function / function handle |
| Compilateur Metal 4 / ensembles de pipelines | nouvelles opérations : descripteur de pipeline → binaire, et sérialisation de l'ensemble | côté hôte une seconde chaîne de compilation, à fusionner avec la compilation de pipeline classique ou à mener en parallèle |
| Compteurs / horodatages (`MTL4CounterHeap`) | une opération d'interrogation d'horodatage GPU plus `vkCmdWriteTimestamp` côté hôte | conversion de domaine temporel, disposition du tampon de resolve |
| Encodeur ML | une famille de nouvelles opérations et un backend | actuellement totalement vide, aucune base réutilisable |
| sparse / placement sparse | tas sparse côté hôte plus commandes de mapping de pages | le modèle de mémoire vidéo du device QEMU doit pouvoir exprimer des « pages non mappées » |
| Drawable de la file Metal 4 | une opération de sémantique de présentation | à unifier avec le chemin drawable classique, sinon il y a deux jeux de temporisation |

## 六、Comment le vérifier soi-même

```sh
# ces classes sont-elles réellement dans le fichier
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# ces points d'entrée refusent-ils
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm

# quelles sortes de commandes existent dans le fil
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs

# ray tracing : la classe d'objet invitée et les points d'entrée de création existent-ils (s'ils existent, c'est implémenté)
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp

# ray tracing : l'encodeur de construction est-il un vrai objet (et non un refus)
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm

# ray tracing : où le refus est encore réel (ce sont les failles)
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

Si l'on ne trouve rien, la capacité manque réellement dans le fil ; si l'on trouve une correspondance mais que le refus persiste, elle est « pas encore câblée », et le tableau du chapitre 5 indique quelle couche manque.

## État d'implémentation des stubs de ray tracing (état 2026-12-12)

Toutes les conclusions ci-dessous viennent de vrais lancements dans un invité macOS sur cette machine, pas d'une déduction à partir d'une compilation réussie.

### Éléments implémentés avec preuve d'exécution

| Élément | État | Preuve |
|---|---|---|
| quatre points d'entrée de création comme `newAccelerationStructureWithSize:` | vrais objets | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | vrai encodeur (avant nil) | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | envoie réellement `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` | `BUILD_STATUS: 4` (Completed) |
| origine des sommets dans l'hôte `build_triangles` | passée à l'écriture directe des octets CPU, le tampon partagé invité n'ayant pas de contrepartie Vulkan | `HIT_DISTANCE: 1.000` |
| interrogation de rayon `acceleration_structure<>` dans le kernel compute | vrai touché | `TRACE_STATUS: 4`, `HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:toAccelerationStructure:` | envoie un vrai message COPY (fil `0x221`) | passe |
| `refit` / `copyAndCompact` | passés en reconstruction complète / copie | sémantiquement équivalent, pas optimal |

Test de touche : origine (0.2,0.2,1.0), direction (0,0,-1), triangle (0,0,0)-(1,0,0)-(0,1,0), donc la distance géométrique vaut exactement 1.0, mesuré `1.000`.

### Éléments non implémentés et leurs raisons

| Élément | Raison |
|---|---|
| ~~`newIntersectionFunctionTableWithDescriptor:`~~ | **ajouté le 2026-12-12** : utilise le vocabulaire des tables visibles (`_pad` de `FUNCTION_TABLE_CREATE` vaut 1 comme type), les entrées triangle opaque utilisent un mot réservé, la liaison réutilise `FUNCTION_TABLE_SET`. Le point d'entrée au niveau device reste nil (sans état de pipeline on ne peut pas remplir les handles), les six points d'entrée au niveau pipeline passent tous |
| ~~blit dans le même command buffer puis build~~ | **corrigé le 2026-12-12** : le build est différé jusqu'après le submit du tampon, les sommets viennent de la copie côté GPU, `mtas_stream` / `stream2` / `stream3` renvoient tous `1.000`. Voir la section ci-dessous |

### Deuxième mesure du 2026-12-12 : quatre « failles » sont en fait implémentées

La version précédente listait la création sur le tas, la création sur tampon propre, la construction d'instances et la réécriture de la taille compacte comme failles — conclusion tirée du seul instantané de sources. Avec le paquet pilote réellement installé dans le fil (2 477 744 o, `Contents/MacOS/reims-graphics`) réexécuté dans l'invité, les quatre passent :

| Élément | Sortie mesurée | Conclusion |
|---|---|---|
| construction d'instances (top-level) et parcours | `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, `INSTANCE_PROVEN` | réellement implémenté : la TLAS est créée, et un rayon touche avec `intersector<triangle_data, instancing>` le triangle à l'intérieur de l'instance, distance exactement 1.0 |
| création sur le tampon propre de l'app (`newAccelerationStructureWithBuffer:offset:`) | sélecteur présent ; `NON_NIL` renvoyé ; build `OVER_BUFFER_BUILD_STATUS: 4` ; `OVER_BUFFER_HIT: 1.000` | réellement implémenté : la structure se pose vraiment sur le tampon de l'app, build et touche fonctionnent |
| réécriture de la taille compacte (`writeCompactedAccelerationStructureSize:toBuffer:offset:`) | `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | réellement implémenté : après création, la taille est écrite dans le tampon cible, la valeur est le nombre de pages occupées par la structure |
| création sur le tas (`MTLHeap newAccelerationStructureWithDescriptor:`) | `HEAP_SIZE_SELECTOR: YES`, `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | réellement implémenté : le tas annonce la taille, on obtient la structure depuis le tas, et le build passe |

Commandes de reproduction (dans l'invité, sources de test entre parenthèses) :

```sh
# instances : mtas_inst.m (triangle BLAS + TLAS d'une instance + parcours d'instance)
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_inst mtas_inst.m && ./mtas_inst

# tampon propre / taille compacte : mtas_gaps.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps mtas_gaps.m && ./mtas_gaps

# tampon propre, build et touche : mtas_gaps2.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_gaps2 mtas_gaps2.m && ./mtas_gaps2

# tas : mtas_heap.m
xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal -o mtas_heap mtas_heap.m && ./mtas_heap
```

### La faille initiale : blit puis build dans le même tampon (corrigée le 2026-12-12)

Le jugement initial était que le build étant un message immédiat sur l'anneau de contrôle, l'ordre d'un blit suivi d'un build dans le même command buffer n'était pas fiable. Les mesures ont confirmé que l'ordre était la cause racine, et **non** l'origine des octets de sommets : l'A/B côté hôte (`REIMS_BUILD_NO_CPU_BYTES`, où le build ne touche pas du tout le mapping CPU invité) donne la même conclusion, et la régression triangle ne casse pas non plus.

La vraie chaîne avait deux choses fausses à la fois :

- **Le point d'exécution est trop tôt** : BUILD est un message d'anneau de contrôle, l'hôte soumet immédiatement un command buffer jetable et attend la fence, alors que le blit qui écrit les sommets est encore dans le command buffer invité et n'est soumis qu'au `commit`. Le build tourne donc toujours avant le blit et la structure ne contient rien.
- **Les sommets sont lus au mauvais endroit** : le mapping CPU du tampon invité **n'est jamais réécrit par le GPU**, donc quel que soit le retard du build, le mapping contient les octets nuls initiaux du tampon ; seule la copie côté GPU est correcte quand elle est suffisamment tardive.

La correction (`graphics.rs` plus `decode/mod.rs` plus `rt_platform/acceleration.rs`) :

1. Le point de flush du build différé passe de « avant le début du command buffer suivant » à « après `finish_command_buffer` de ce tampon » (donc après que le tampon a été soumis à la file). Ainsi la copie du build lit les octets écrits par le blit du buffer précédent.
2. L'entrée du build utilise de préférence la copie côté GPU et n'écrit des octets CPU directs que si le mapping invité contient réellement des données (remplies directement par le CPU, pas toutes nulles). Les deux chemins — « le CPU remplit les sommets » et « le GPU remplit par blit » — sont donc corrects, et le chemin des instances ne régresse pas.
3. La `dst_access_mask` de la barrière après la copie reçoit `SHADER_READ` (la spec exige que le tampon d'entrée du build soit synchronisé avec `ACCELERATION_STRUCTURE_BUILD` plus `SHADER_READ`), et le chemin d'écriture directe CPU reçoit une barrière `HOST → ACCELERATION_STRUCTURE_BUILD` avec `HOST_WRITE`.

Mesure sur la vraie machine après correction (même exe, 2026-12-12) :

| Sonde | avant correction | après correction |
| --- | --- | --- |
| `mtas_stream` (blit→build dans le même tampon) | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2` (blit soumis séparément, puis build) | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3` (un tampon vide supplémentaire) | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4` (sommets CPU plus build différé) | `1.000` | `1.000` |
| `mtas_stream5` (sommets CPU plus blit d'un tampon sans rapport) | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | aucune régression |

Le journal hôte correspond : avant correction `REIMS_VERTS … written=false [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]` (tout nul), après correction `written=false [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0]` (exactement ce triangle).

La faille pertinente restante est uniquement la table de fonctions d'intersection. Le build reste implémenté par flush différé et n'est pas une opération du flux de commandes invité ; sémantiquement c'est équivalent, mais cela coûte une soumission supplémentaire, et si BUILD passe un jour dans le flux de commandes, cette logique de report pourra être supprimée à deux endroits.

### Attention : l'instantané de sources retarde sur le paquet binaire

Les sources invitées sous `overlay/guest` du dépôt sont l'instantané 12-08 ; la branche instance, le tas, le tampon propre et la taille compacte y manquent réellement (c'est précisément pourquoi la version précédente les notait comme failles). Reconstruire le paquet pilote depuis cet instantané (`make -j6 bundle`) fait même régresser les mesures : `HIT_DISTANCE: -1.000`, les triangles ne sont plus touchés non plus ; réinstaller le paquet d'origine ramène immédiatement `1.000`. D'où :

- les capacités se mesurent sur le **paquet binaire**, et le document écrit les mesures telles quelles ;
- la branche instance ajoutée dans l'instantané (`RgfxSerializer::buildAccelerationStructureInstances` plus branche d'encodeur) est du **code d'essai non vérifié** qui diverge de l'implémentation du paquet, elle ne compte pas comme capacité vérifiée ;
- pour supprimer cette incohérence, il faut retrouver les sources invitées correspondantes du paquet et les intégrer à l'overlay, et non continuer à patcher sur l'ancien instantané.

## 七、Audit des stubs (2026-12-12) : confronter chaque stub à « passe-t-il vraiment ? »

Méthode : extraire tous les `RGFX_UNSUPPORTED` / `return nil;` de `overlay/guest/bundle/src/*.mm` (environ 270 emplacements), les regrouper par message de refus en 48 classes, et confronter chaque classe aux commandes de `wire.rs`, aux branches de `decode/`, à l'implémentation backend de `reims-vgpu-vulkan` et aux sondes réelles. Il n'y a pas deux issues mais quatre :

| Classe | Exemple | Verdict |
| --- | --- | --- |
| ① vraiment absent | tensor, tas de compteurs Metal 4, encodeur ML, sparse/placement sparse, loop/conditional côté GPU, pipeline tile, ensembles de pipelines, quatre variantes de bibliothèque dynamique, depth bounds et color attachment mapping (pas même une opération dans le fil) | zéro commande dans le fil, aucun backend côté hôte. Le stub est correct |
| ② déjà fonctionnel, seuls certains points d'entrée invités refusent encore | tables de fonctions visibles : l'hôte pose `RGFX_FEATURE_FUNCTION_POINTERS` (sur la vraie machine `SUPPORTS_FNPTR: 1`), les trois commandes `FUNCTION_HANDLE_CREATE` (0x236) / `FUNCTION_TABLE_CREATE` (0x237) / `FUNCTION_TABLE_SET` (0x238) ainsi que `decode::function_table` côté hôte et `RtFunctionTable` côté Vulkan existent ; le `+tableOfPipeline:` de la pipeline compute invitée (`RgfxFunctionTable.mm`) crée aussi des tables | ce n'est pas « manque côté hôte ». **Les setters des étages de rendu ne refusent plus non plus** : `RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308` relaient tous les cinq à `newVisibleFunctionTableWithDescriptor:stage:` (ligne 1559) et créent la vraie table pour cette pipeline et cet étage (fixé en 8.1). La ligne « les setters des étages de rendu refusent encore » est un état 12-08 |
| ③ instantané derrière le paquet filaire | construction d'instances, création sur le tas, création sur tampon propre, réécriture de la taille compacte, table d'intersection à part les autres points d'entrée AS | les mesures avec le paquet filaire passent toutes (« Deuxième mesure ») ; l'instantané du dépôt a encore des stubs |
| ④ stub conditionnel, pas une faille | les 10 emplacements residency sous `#if RgfxMakesResidencySets`, les 27 emplacements `kNoMeshes` comme garde « cet encodeur n'a pas de pipeline mesh », `function pointers, where the host makes none` décidé par `supportsFunctionPointers` | branche de plateforme ou pré-contrôle, à ne pas signaler comme implémentation manquante ni à reconstruire |

Fausse faille trouvée pendant l'audit et déjà corrigée : le `supportsRaytracing` invité répondait toujours NO — l'hôte `rt_platform/answers.rs` verrouillait `Some(false)` alors que les structures d'accélération passaient depuis longtemps. Mesure sur la vraie machine (avant correction) :

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_FNPTR: 1
SUPPORTS_RAYTRACING: 0        <- fausse faille : les structures se construisent et touchent, mais le bit de capacité dit non
DEVICE_INTERSECTION: NIL      <- point d'entrée device encore nil (Metal crée les tables dans l'état de pipeline), le niveau pipeline passe
```

Le point d'entrée device `newIntersectionFunctionTableWithDescriptor:` reste nil : sans état de pipeline on ne peut pas remplir les handles de cet étage, pour la même raison que les tables visibles au niveau device. Les vrais points d'entrée de création de table sont ceux de l'état de pipeline et ils passaient tous le 2026-12-12, voir « 八 » en fin de document.

La correction touche deux endroits, et un seul ne suffit pas :

1. `rt_platform/answers.rs` : ajouter `raytracing` dans `Facts`, déterminer la valeur selon que `VK_KHR_acceleration_structure` est réellement actif après création du device RT (vrai seulement s'il figure dans `device.extensions()`), et remplacer le `Some(false)` verrouillé de `supports_raytracing` dans `identity` par cette valeur, avec un test unitaire.
2. `lane()` de `graphics/device_info.rs` : là, `supports_raytracing` (et `supportsRaytracingFromRender`, `primitiveMotionBlur`, etc.) était **de nouveau forcé à `Some(false)`**, compromis conservateur de la phase d'essai initiale. C'est précisément pourquoi le premier endroit seul ne produit rien — avant correction, le journal hôte montre deux lignes, vrai et faux :

```
REIMS_RT: acceleration_structure_enabled true        <- la plateforme calcule juste
REIMS_IDENTITY: flags […, 0, 0, 0, 1, 0, 0, 0, 0]     <- le 13e bit (supportsRaytracing) est remis à 0 par lane()
```

Après retrait de `supports_raytracing` de la liste forcée :

```
REIMS_IDENTITY: flags […, 0, 1, 1, 0, 0, 0, 0]        <- 13e bit 1, 14e bit (pointeurs de fonction) 1
Sonde invitée : SUPPORTS_RAYTRACING: 1
```

`supportsRaytracingFromRender` était alors resté à false : on n'avait pas mesuré qu'un shader fragment lance des rayons, et une sonde permettrait de le retourner (**retourné depuis : après la sonde fragment `fragrt.m` PASS le 2026-12-13, passé à `true`, voir 8.12**). Régression : `mtas_stream`, `mtas_query` et `mtas_inst` renvoient après correction `1.000` / `HIT_PRIMITIVE: 0` / `INSTANCE_PROVEN`, aucune régression. Ce point est plus important que de remplir un stub : les apps demandent d'abord `supportsRaytracing` et, sur NO, vont directement au chemin raster, si bien que l'implémentation de ray tracing derrière n'arrive même pas à passer.

Il faut aussi être clair sur les pointeurs de fonction : que `newVisibleFunctionTableWithDescriptor:` renvoie nil sur le **device** suit Metal lui-même (ce point d'entrée y est déprécié, les tables sont créées par la pipeline) et n'est pas une faille côté hôte ; ce qui crée réellement des tables, ce sont les points d'entrée de `MTLComputePipelineState`, et ils sont implémentés.

Sur la vraie machine, la table de fonctions d'intersection a aussi été ajoutée (2026-12-12, voir « 八 » en fin de document) : points d'entrée de création au niveau état de pipeline, vocabulaire, entrées triangle opaque et liaison dans les cinq étages de rendu plus l'encodeur compute existent, et la sonde sur la vraie machine annonce `RESULT: PASS`. Ce qui ne passe pas encore, ce sont les intersecteurs personnalisés box et curve (`setFunction` ne peut remplir que le vocabulaire accepté par les triangles, la couche de traduction traitant toujours l'intersection box/curve comme `not_implemented`) et la **lecture** d'un slot de table de fonctions visibles dans un shader de rendu (la couche de traduction voit `DrawInput { cause: Slot }`). Les deux limites sont documentées avec preuves dans « 八 ».

## 八、Table d'intersection et table visible dans le rendu : mesures après complément (2026-12-12)

Les chapitres précédents décrivaient la « table d'intersection » comme la dernière vraie faille. Cette section donne l'état après complément. Le résultat d'abord : **l'objet, le vocabulaire, les entrées de triangles opaques et la liaison dans les cinq étages de rendu plus l'encodeur compute passent tous, et la sonde sur la vraie machine annonce PASS.** La table de fonctions visibles côté rendu peut aussi être créée, remplie de handles, liée et soumise. Ce qui ne passe toujours pas se réduit à deux choses, toutes deux dans la couche de traduction vendored et non dans un stub invité : les intersecteurs personnalisés (box/curve) et la lecture par un shader de rendu d'un slot de table visible.

### 8.1 Ce qui a été modifié

Côté invité (sources du paquet réellement installé sur la vraie machine, `~/r/guest/bundle/src`) :

| Fichier | Modification |
| --- | --- |
| `RgfxFunctionTable.h/.mm` | nouvelle classe `RgfxIntersectionFunctionTable` (`MTLIntersectionFunctionTable`) : `+tableOfPipeline:stage:count:device:serializer:`, `setFunction:atIndex:`, `setFunctions:withRange:`, `setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` et sa forme de plage ; `gpuResourceID` / `allocatedSize` / `resourceOptions` remplis à partir de la réponse de création. `setBuffer:offset:atIndex:` et `setBuffers:` n'écrivent qu'une ligne de journal et n'envoient rien (l'hôte n'a pas de chemin pour les arguments d'intersection) |
| `RgfxSerializer.hpp/.cpp` | `createIntersectionFunctionTable` (même `FUNCTION_TABLE_CREATE`, `_pad` vaut 1 comme type), `setFunctionTableEntriesOpaque` (mot d'entrée `0xFFFF…FFFF`, c'est-à-dire « ID sans handle ») |
| `RgfxComputePipelineState.mm` | `newIntersectionFunctionTableWithDescriptor:` passe de `RGFX_UNSUPPORTED("ray tracing")` à une vraie création de table (étage 0) |
| `RgfxRenderPipelineState.mm` | les cinq `newXxxIntersectionFunctionTableWithDescriptor:` et `newIntersectionFunctionTableWithDescriptor:stage:` passent du relais au device ou de nil à la création pour cette pipeline et cet étage ; les cinq `xxxFunctionHandleWithFunction:` passent de vide à un relais vers `functionHandleWithFunction:stage:` ; les cinq `newVisibleFunctionTableFromXxxStageWithDescriptor:` passent du relais au device (qui renvoie toujours nil) au relais vers la variante d'étage de cette pipeline |
| `RgfxCommandObjects.mm` | 2 emplacements de l'encodeur compute et 2 par étage de rendu (unitaire et en plage) pour `setIntersectionFunctionTable(s)` passent de vide à un vrai envoi de `computeSetVisibleFunctionTable(s)` / `renderSetVisibleFunctionTable(s)` : le vocabulaire et la sémantique de liaison de la table d'intersection et de la table visible sont totalement identiques |

Côté hôte :

| Fichier | Modification |
| --- | --- |
| `crates/reims-vgpu-graphics/src/wire.rs` | nouveau `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX`, avec le commentaire qu'une entrée triangle opaque n'est pas un handle |
| `crates/reims-vgpu/src/graphics/decode/function_table.rs` | `function_table_set` passe de « un message, un `set_functions` » à une découpe en suites de même type : les suites de handles vont à `set_functions`, les suites opaques à `set_opaque_triangles`, les plages continuent morceau par morceau |
| `crates/reims-vgpu-vulkan/src/core/platform/function_table.rs` | `set_opaque_triangles(range)` ajouté au trait, avec la note « mot réservé, les candidats triangles sont repris tels quels » |
| `crates/reims-vgpu-vulkan/src/rt_platform/function_table.rs` | implémentation : si `range.location` dépasse 32 bits il est rapporté comme `u32::MAX`, et ce qui sort de la plage est compté par le refus de rt (`RtRefusal`) |
| `crates/reims-vgpu-vulkan/src/core/testkit/impls/function_table.rs` | fausse implémentation : les entrées passent de `set` à l'ensemble `opaque`, rien n'est posé hors plage |
| `vendor/metal2vulkan/crates/metal2vulkan-runtime/src/function_table.rs` | `set_opaque_triangle(index)` et `set_opaque_triangles(first, count)` ajoutés à `VisibleFunctionTable`, avec `FunctionHandle::RESERVED_WORD` (conforme à la disposition du vocabulaire dans `bind/table.rs`) |

### 8.2 Sonde sur la vraie machine (paquet, exe 256 009 216 octets)

Table d'intersection (`mtas_itable`, une pipeline compute plus un étage fragment de rendu, 4 entrées chacun, opaques et nil mêlés, liés au tampon 0, dessin d'un triangle) :

```
DEVICE: AMD - GeForce RTX 5060 Ti
SUPPORTS_RAYTRACING: 1
COMPUTE_PIPELINE: OK
COMPUTE_INTERSECTION_TABLE: OK
COMPUTE_TABLE_RID: 170983424
COMPUTE_TABLE_SIZE: 4096
COMPUTE_TABLE_OPTIONS: 512
COMPUTE_TABLE_ENTRIES: OK
COMPUTE_TABLE_BUFFERS: OK
RENDER_PIPELINE: OK
RENDER_INTERSECTION_TABLE: OK
RENDER_TABLE_RID: 171048960
RENDER_COMMIT: COMPLETED
PIXEL: ff407fbf
RESULT: PASS (0 failures)
```

Table visible dans le rendu (`mtas_vftbind` : handle via `functionHandleWithFunction:stage:` → création de la table visible du fragment → `setFunction:atIndex:` → liaison au tampon 0 → dessin d'un triangle) :

```
RENDER_PIPELINE: OK
FRAGMENT_HANDLE: OK
FRAGMENT_VISIBLE_TABLE: OK
TABLE_RID: 170983424
COMMIT: COMPLETED
RESULT: PASS (0 failures)
```

### 8.3 Les deux points bloqués d'alors et leurs preuves (le second a été corrigé en 8.15)

1. **Intersecteurs personnalisés (box/curve).** Le vocabulaire de la table est utilisable et la liaison passe, mais la couche de traduction considère toujours l'intersection box/curve comme `Unsupported::not_implemented(Feature::IntersectionFunctionTable)` (`intersection_candidates` et `select_table` de `vendor/metal2vulkan/.../lower/raytracing/mod.rs`) : seule la forme « chaque lecture, dans un seul appel intersect, ne lit que cette table » est acceptée. La moitié Metal « les candidats triangles sont repris tels quels » est donc exprimable ; les intersecteurs box/curve personnalisés attendent le backend.
2. **Un shader de rendu lit un slot de table visible.** Création, handles, liaison et soumission passent toutes (PASS dans la section précédente), mais un shader fragment qui lit réellement la table comme entrée est refusé par la couche de traduction :

```
RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }
newRenderPipelineStateWithDescriptor:error:: metal2vulkan-runtime refused it
  (a render pipeline state with DrawInput { cause: Slot } is not built)
```

Dans le même lancement, `RENDER_PIPELINE: OK`, `COMMIT: COMPLETED` si le shader omet l'argument de table et ne garde que la liaison. La limite est claire : **objet table et liaison dans le rendu sont implémentés, la lecture de la table échoue sur le slot d'entrée de rendu de la couche de traduction.**

*（Ajout du 2026-12-14 : ce point est **déjà corrigé**, voir 8.15 — la runtime ne limite plus les entrées de rendu aux tampons ordinaires avec `kind == BufferKind::Buffer`. Le paragraphe ci-dessus et le texte d'erreur restent comme historique ; ne pas en conclure que « le rendu ne peut pas lire la table ».)*

Les arguments d'intersection (`setBuffer:offset:atIndex:`) ne produisent côté invité qu'une ligne de journal et n'envoient rien : l'hôte n'a pas de chemin pour les arguments d'intersection et envoyer serait refusé. Mieux vaut l'écrire que le masquer.

### 8.4 Front-end AIR pour les intersecteurs personnalisés (soir du 2026-12-12, commit `71a19d3`)

Avant, un MSL avec une fonction d'intersection ne passait même pas l'AIR : le décodeur de `metal2vulkan-air` échouait à la première étape d'analyse de métadonnées, `air.intersection` ne figurant pas dans la liste des clés connues de `abi/module.rs`.

```
DECODE ERR: InvalidInput(InputError { kind: Abi(UnknownKey),
  at: Metadata { entry: Some("air.intersection"), arg: None, key: None }, saw: None })
```

Maintenant cela passe : `air.intersection` est reconnu comme `Named::Intersection`, on lit par entrée la fonction, le type de candidat (déterminé par les tags `air.bounding_box` / `air.triangle` / `air.curve`) et le nombre d'arguments, rangés dans `AirAbi::intersection_functions` et enregistrés via le nom de symbole dans l'entrée de fonction de bibliothèque (`EntrySource::Intersection` passe par `FunctionSource::Visible`). Vérifié sur un vrai AIR :

```
box_isect.air  -> DECODE OK: entries=0 structs=0 visible=0 isect=1
                  isect func=Some("box_isect") kind=BoundingBox params=5
k_noop.air     -> DECODE OK: entries=1
```

`params=5` correspond exactement à `origin / direction / min_distance / max_distance / primitive_id`, le dépliage WWDC20, sans tampon de liaison supplémentaire. Les fonctions d'intersection portent aussi un nom (récupéré du symbole au décodage). Dans `Entry`, `intersector: vocabulaire d'entrée de table → fonction` est apparu, et l'implémentation de dispatch l'utilise directement. Aucune table propre n'est nécessaire au lowering.

**C'est l'état « décodé et enregistré », pas « touche ».** Le dispatch d'exécution n'a encore pas une ligne d'écrite, le comportement est exactement celui de 8.3. La position du document ne bouge pas. Pour le faire vraiment tourner, il faut trois choses :

1. Dans `lower/raytracing/emit.rs`, `traverse()` saute encore les candidats AABB (type 1). Il faut à la place récupérer la boîte du candidat, appeler l'intersecteur et, s'il accepte, émettre `OpRayQueryGenerateIntersectionKHR(t)`.
2. L'appel de l'intersecteur doit être synthétisé dans la couche canon — `intersect()` est une intrinsèque, l'AIR n'a pas d'appel indirect d'entrée de table, et le chemin « réécrire l'appel indirect » de `devirt` est vide. `link.rs` a préparé la correspondance « vocabulaire d'entrée de table → fonction importée » avec `Candidate { word, def }` et `LinkedName.handle` ; ce qui manque, c'est la génération du bloc, de l'appel et du choix du retour.
3. Les fonctions d'intersection qui lisent des tampons supplémentaires (`setBuffer:offset:atIndex:`) ne sont pas envoyées par l'invité, et l'hôte n'a pas de chemin.

C'est la forme exacte de la faille actuelle : **non pas « le front-end AIR ne prend pas du tout les fonctions d'intersection », mais « le front-end est là, le dispatch manque »**. L'origine de l'AIR mérite aussi d'être notée : l'invité n'a pas de compilateur `metal` en ligne de commande, et la sérialisation par `MTLBinaryArchive` ne donne qu'un fichier vide de 102 o. Utilisable : le SPI privé du même étage, `-bitcodeData` (sonde de deux lignes : déclaration du protocole, puis `[(id<SPIProbe>)fn bitcodeData]`).

### 8.5 Signature de l'intersecteur décodée, périmètre restant du dispatch réduit (fin du 2026-12-12, commit `6ebc59b`)

Pour que le dispatch puisse appeler un intersecteur, il doit d'abord connaître sa signature. La signature bounding box d'Apple a cinq arguments fixes dans un ordre fixe, le résultat est une structure avec `accept_intersection` et `distance`. Ces données ne sont plus une note « c'est écrit dans la doc » mais des données du code : `abi::IntersectionFunction::layout()` renvoie depuis le type et le nombre d'arguments un `Vec<IntersectionParam>` (`Origin / Direction / MinDistance / MaxDistance / PrimitiveId`) et un `IntersectionResult { accept, distance }` ; pour triangle, curve et tout ce qui est sous cinq arguments, il renvoie `None` à l'unanimité (toujours refusés, on n'appelle pas avec de faux arguments). Vérifié sur la vraie machine : `box_isect.air` donne `params=5`, `layout=Some(...Origin, Direction, MinDistance, MaxDistance, PrimitiveId...)`, trois tests unitaires verts.

Au passage, une phrase de la version précédente est corrigée : **le chemin « compiler une seconde fonction » existe réellement côté SPIR-V**, il ne manque pas. `kept_routine(ret)` dans `spirv/builder/module.rs:984` est destiné aux fonctions que le lowering définit une fois et appelle à plusieurs endroits (aujourd'hui les émulations texel/sampling l'utilisent), `param(ty)` dans `function.rs:339` ajoute des arguments, `call(func, args)` dans `ops/memory.rs:191` sait émettre `OpFunctionCall`. « Créer dans le même module une fonction à cinq arguments renvoyant `{accept, distance}` et l'appeler dans `traverse` » passe donc au niveau du builder.

Ce qui reste vraiment est un seul point, et son périmètre est plus petit qu'avant : **compiler le corps AIR de l'intersecteur lui-même dans cette routine**. Aujourd'hui `emit_module` dans `lower/emit.rs:1645` ne prend que `e.module.func(e.func)` (le corps du point d'entrée), `EmitCx::for_new_function` (`emit.rs:288`) est « fonction enveloppante du même corps, même entrée, même plan » et ne peut pas passer à un autre corps de fonction AIR. `Entry` (`canon/mod.rs:234`) construit tout l'appareil de canonisation (`ep`, `cfg`, `dom`, `structs`…) pour une seule fonction d'entrée, pour une seconde il n'existe pas. Le découpage minimal pour le dispatch est donc : **canon doit pouvoir livrer une unité lowerable aussi pour des fonctions non-point d'entrée**, le lowering les compile via `kept_routine`, et enfin la branche AABB de `traverse` et `GenerateIntersection` sont reliées. Cela reste une modification de la couche noyau, ce n'est pas quelques lignes, mais la limite est claire et ce n'est plus « on ne sait pas si c'est possible ».

### 8.6 Lire vraiment la signature depuis l'AIR et laisser passer `Stage::Intersection` (2026-12-12)

8.5 disait « `layout()` renvoie depuis le type et le nombre d'arguments les cinq arguments », et c'était une **supposition** : le nombre est juste, le type est juste, l'ordre venait de la doc Apple. Maintenant c'est vraiment lu : les cinq identifiants d'arguments et les champs de résultat figurent dans la liste d'enfants du nœud `!air.intersection` (la liste de résultat d'abord : `air.accept_intersection`, `air.distance` ; puis la liste d'arguments : `air.origin`, `air.direction`, `air.min_distance`, `air.max_distance`, `air.primitive_id`, chacun avec `air.arg_type_name`, `air.arg_name`, `air.arg_unused`). Ces données ne sont **pas** dans les attributs d'argument de fonction — les lire d'abord donne `attrs=[]` en mesure, et la supposition de la version précédente n'avait aucun fondement.

La correction : `intersection_signature()` dans `abi/module.rs` suit ce nœud et écrit `params_roles` et `result` dans `IntersectionFunction` ; `layout()` ne renvoie `Some` que si les cinq premiers identifiants sont exactement ceux d'Apple et dans l'ordre ; un réordonnancement, un identifiant manquant, un tag manquant donnent `None` (toujours refuser, pour ne pas appeler avec de faux arguments). Mesure : `box_isect.air` donne `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`, trois nouveaux tests unitaires (ordre inversé refusé, tag manquant refusé, quatre arguments refusés) couvrent chaque point.

En même temps `Stage::Intersection` entre vraiment dans l'ABI : côté `metal2vulkan-air` deux endroits `stage_bit` (ne correspond à aucun bit d'étage, renvoie 0) et `max_total_threads` (`None`) ; côté `metal2vulkan` cinq endroits (réflexion refusée, slot `Payload` refusé, `library::FunctionStage::Intersection`, la variante existait déjà avec TYPE 6, `memory::static_root::stage_of` renvoie un `Result` et les appelants refusent, `stage_io::plan` avec un bloc de base d'étage vide). Compilation `EXIT=0`, 617 passed / 1 failed au total (le seul échec est l'ancien cas du répertoire de fixtures `metal2vulkan-validation/.../engine` manquant, indépendant de ce changement).

**Cette étape ne change pas le comportement à l'exécution** : les fonctions d'intersection refusent toujours à l'unanimité dans `lower/raytracing/mod.rs:1265` (`Feature::IntersectionFunctionTable`), aucune ligne n'est maquillée. Seule la question « d'où viennent les arguments, quel est le résultat, est-ce une unité compilable » est passée de la supposition à la mesure.

### 8.7 Base du dispatch : l'intersecteur devient « seconde fonction compilable du même module » (2026-12-12)

La phrase que 8.5/8.6 laissaient était « `emit_module` ne compile qu'un corps de point d'entrée ». Résolu en trois gestes :

1. **côté canon** : `Entry::function_entry(func, ep)` (près de `canon/mod.rs:337`) renvoie une vue sur le même ensemble de modules, avec les mêmes structs/samplers/facts, mais `func`/`dom` recalculés pour le corps `func`, comme unité lowerable autonome. L'ancienne invariant « un module a exactement une fonction de définition » n'est **pas** touché — il vaut pour la construction de `Entry`, pas pour les vues.
2. **côté select** : `Plan` reçoit `intersector: Option<Intersector>` (`intersector = def` plus `EntryPoint` d'intersection plus `Plan` propre). `select()` fait tourner récursivement `select` sur la fonction que `e.intersector` désigne, et range le second `Plan` dans une `Box`. La récursion ne boucle pas : `function_entry` met `intersector` de la vue à `None`.
3. **côté emit** : `emit_module` émet, après `declare()` et avant la fonction d'entrée, le second corps comme fonction SPIR-V via `emit_intersection_function()`, appelle `finish()` et range la `FuncId` dans `EmitCx::intersector`. Le `traverse` de la fonction d'entrée récupère là la fonction à appeler. Le callee est compilé avant l'appelant, pour ne pas heurter la restriction `UnfinishedFunction` du builder ; `declare()` sont des déclarations de module (types, globals, routines partagées), les deux fonctions les partagent et ne les redéclarent pas.

État : `mtv-check.sh` EXIT=0, tous les tests air 617 passed / 1 failed (le seul échec est l'ancien cas des fixtures validation manquantes). **Le comportement à l'exécution n'est toujours pas changé d'une ligne** : `lower/raytracing/mod.rs:1265` refuse toujours à l'unanimité, et la branche AABB de `traverse` ne commet toujours pas, de sorte qu'après assemblage il n'apparaît pas un faux « on dirait que c'est pris en charge ».

Trois choses restent, et les limites sont concrètes :

1. **Émettre la signature de l'intersecteur.** Les `OpFunctionParameter` du point d'entrée ne sont aujourd'hui que des liaisons (buffer/texture/AS). Les cinq arguments de l'intersecteur sont des **arguments de valeur** (`vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`) et le retour est `{ bool accept, float distance }`. `ParamRole::IntersectionArgument(_)` n'est lié dans le lowering qu'à `LowerFamily::RayTracing`, « émettre comme argument de fonction » n'est pas implémenté et doit être ajouté.
2. **L'appel depuis le candidat.** La branche AABB de `traverse()` récupère `OpRayQueryGetIntersectionPrimitiveIndexKHR(query, Candidate)` comme `primitive_id`, appelle `EmitCx::intersector` avec `origin/direction/tmin/tmax` de la query et, si `accept` est vrai, émet `OpRayQueryGenerateIntersectionKHR(distance)` puis passe à `Proceed`.
3. **Ouvrir le refus.** Dans `lower/raytracing/mod.rs:1265`, transformer `refuse(Feature::IntersectionFunctionTable)` en « laisser passer s'il existe `plan.intersector` ».

Une vérification mérite d'être posée d'avance pour éviter un détour : **l'identifiant de primitive d'un candidat AABB est disponible.** La règle de `OpRayQueryGetIntersectionPrimitiveIndexKHR` dans `SPV_KHR_ray_query` est explicite — indéfini seulement si `ProceedKHR` n'a pas renvoyé true —, et comme `GetIntersectionBarycentricsKHR` / `FrontFaceKHR` elle n'exige pas en plus que le type de candidat soit triangle. « Récupérer `primitive_id` d'un intersecteur bounding box depuis `Candidate` » est donc licite côté Vulkan, ce chemin est possible. Pas besoin de basculer sur « intégrer la traversée à la main ».

### 8.8 Les trois points restants sont tous réglés : signature, appel depuis le candidat, refus retiré (2026-12-12)

Les trois points de 8.7 ont été tous consignés le jour même. Un par un :

1. **Émission de la signature** (`emit_intersection_function` dans `lower/emit.rs`). L'intersecteur n'est plus émis via `mb.function(void)` mais avec une vraie signature : cinq `OpFunctionParameter` pour `vec3 origin`, `vec3 direction`, `float min_distance`, `float max_distance`, `uint primitive_id`, retour `OpTypeStruct` pour `{ bool accept, float distance }`. Les arguments sont tenus dans `EmitCx` dans l'ordre AIR `Value::Arg(0..4)`, et le corps de fonction lit ces cinq valeurs. Un pour un avec les cinq opérandes de la site d'appel.
2. **Appel depuis le candidat** (`traverse` dans `lower/raytracing/emit.rs`). Dans la boucle, une étape s'ajoute après le commit de triangle : si le type de candidat est une bounding box (`OpRayQueryGetIntersectionTypeKHR` == 1), on prend `OpRayQueryGetIntersectionPrimitiveIndexKHR(Candidate)` comme `primitive_id`, on appelle l'intersecteur avec `origin/direction/tmin/tmax` de la query, on extrait `accept` et `distance` par `composite_extract`, et si `accept` est vrai on émet `OpRayQueryGenerateIntersectionKHR(distance)`, puis comme avant `Proceed` pour le tour suivant.
3. **Refus retiré** (`lower/raytracing/mod.rs`). Le garde des arguments de table passe de « s'il y a des candidats d'intersection, refuser à l'unanimité » à « laisser passer si le plan a une fonction d'intersection à appeler (`cx.entry.intersector.is_some()`), ou s'il n'y a pas de table de candidats », et ne refuse que si la table reste sans fonction appelable.

S'y ajoute une **porte d'appel**, pour éviter « la table a lié une autre fonction, mais on appelle notre propre intersecteur » : `Intersector` reçoit `word` (le vocabulaire `FunctionHandle` par lequel l'entrée de table le sélectionne), `EmitCx::intersector_word` le porte à l'émission. La branche bounding box lit d'abord, via l'`InstanceShaderBindingTableRecordOffset` du candidat, le vocabulaire d'entrée de table et n'appelle **qu'en cas d'égalité avec ce `word`**. Table vide, table non liée, entrée vide, mot réservé de triangle opaque (1) et vocabulaire d'une autre fonction n'appellent pas, et le candidat suit les règles de triangle. Le contenu de la table décide ainsi à l'exécution « si l'on appelle ou non », rien n'est maquillé à la compilation.

Nouvelle surface SPIR-V : `RayQueryInst::Generate { query, t }` (`OpRayQueryGenerateIntersectionKHR` = 4475), `builder::ops::ray::ray_query_generate`, liste de valeurs de sérialisation et branche `Write::Pointer` ; dans `spv.rs`, le `#[cfg(test)]` à 4475 disparaît (et l'arm `Debug for Op` associé doit partir aussi, sinon le match est non exhaustif hors test).

**Vérification sur cette machine** (les validation profiles y manquent, l'étage « compile réellement un point d'entrée » n'est donc pas atteint, on reste au niveau structuré) :

- `mtv-check.sh` EXIT=0 (`cargo check -p metal2vulkan -p metal2vulkan-air` propre).
- tous les tests air, 619 au total : 617 passed / 1 failed / 1 ignored. Le seul échec est l'ancien cas `container::tests::committed_air_fixtures_parse_and_link` dû aux `metal2vulkan-validation/fixtures` manquantes, indépendant de ce changement.
- les trois `engine_intersector` de `metal2vulkan` passent tous, mais sans profiles ils sont **explicitement sautés** et ne servent pas de preuve.

**Ce qui manque encore pour « ça sera vraiment appelé »** : émission et porte d'entrée de table sont en place. Pour qu'à l'exécution il y ait un vocabulaire à lire, il faut que « ce `word` soit réellement dans la table » — le `MTLIntersectionFunctionTable setFunction:atIndex:` invité passe par `FUNCTION_TABLE_CREATE` de la table visible plus `function_table_set`, et ce qui est écrit est le vocabulaire du `FunctionHandle`. Le `RtFunctionTable` hôte enveloppe `rt::VisibleFunctionTable`, et les deux chaînes s'entendent sur la disposition du vocabulaire (`pipeline::table::FunctionHandle`). L'étape suivante est donc une sonde sur la vraie machine : compiler dans l'invité un kernel avec `[[intersection(bounding_box)]]`, prendre le handle de cette fonction d'intersection via `functionHandleWithFunction:`, le lier à l'index 0 de la table d'intersection par `setFunction:atIndex:0` et envoyer un rayon sur une structure de bounding box pure avec `intersect()`, puis vérifier si le journal hôte et la valeur relue atteignent réellement `OpRayQueryGenerateIntersectionKHR`. Tant que cette sonde n'est pas passée, ce point ne sera pas écrit comme « validé ».

### 8.9 Premier point fermé : l'intersecteur box touche une vraie primitive AABB (2026-12-13)

Cette section traite une chose : **un intersecteur personnalisé (bounding box) touche la primitive AABB elle-même, et la sonde bidirectionnelle en est la preuve. Ce n'est pas un remplacement par coque de triangles.**

**1) L'ancienne affirmation « les AABB ne peuvent pas entrer dans la BVH » est retirée.** Validation activée (`VK_LAYER_KHRONOS_validation`), le vrai problème est sorti : `VK_KHR_acceleration_structure` était actif mais l'extension requise `VK_KHR_deferred_host_operations` manquait (VUID `01387`). Après ajout, les structures AABB se créent et se traversent. La sonde `OUT_CANDIDATE_TYPE=1.0` (énumération des candidats SPIR-V AABB=1) veut dire : **le candidat box est réellement dans la BVH et visible du shader.** Le point bloquant n'était pas la construction, mais le traitement des candidats dans le shader.

**2) La cause racine : deux endroits, tous deux dans le chemin du candidat.** Pour un candidat AABB, `OpRayQueryConfirmIntersectionKHR` était appelé (licite uniquement pour un candidat triangle ; un candidat AABB exige `OpRayQueryGenerateIntersectionKHR(distance)`). `traverse()` se branche désormais sur le type de candidat : box → la `distance` de l'intersecteur crée le contact, triangle (la coque de `REIMS_BOX_AS_HULLS`) → confirm comme avant. Par ailleurs le slot de géométrie était `OPAQUE`, si bien qu'un contact de box opaque terminait la traversée lui-même et que le shader ne voyait jamais le candidat. Maintenant la valeur par défaut est non opaque et les contacts de box passent à l'intersecteur ; `SkipAABBs` ne suit plus « fixé à 0 » mais `geometry_cull` et émet réellement.

**3) Un box et un triangle ne peuvent pas aller dans la même BLAS.** `VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792` exige que les `geometryType` de toutes les sous-géométries soient identiques, le mélange est interdit (la requête de taille de ce lancement était une valeur illicite et ne sert pas de preuve). Sur la route AABB, les box sont la seule géométrie.

**4) La route standard, sonde bidirectionnelle (exe 256 324 608 octets, bundle invité 2 491 488 octets, sans interrupteur `REIMS_AABB_*`).** Dans le même MSL, seul le constante `accept` de l'intersecteur a été changée en `true`/`false` :

- `-DSIDED=1` : `OUT_DISTANCE: 1.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_CANDIDATE_TYPE: 2.0`, `INTERSECTOR_RAN: OK`, `HIT_IS_BOUNDING_BOX: OK`, `RESULT: PASS`.
- `-DSIDED=0` : `OUT_DISTANCE: 0.000000`, `OUT_CANDIDATE_TYPE: 0.0`, `INTERSECTOR_REFUSAL_HONOURED: OK`, `RESULT: PASS`.
- Régression triangle (`tri.m`) : `D=2.0000 prim=0.0 kind=1.0 geom=0.0`, `TRIANGLE_HIT: OK`.

**5) Pourquoi ces deux lancements sont une preuve de soi et pas une preuve.** La distance touchée `1.000000` est la constante `distance = 1.0` écrite dans l'intersecteur et non la distance géométrique de la surface de la boîte (la boîte a z∈[0,1], le rayon part de z=-2, la surface devrait annoncer 2.0 ou 3.0). La distance ne peut venir que du retour de l'intersecteur, ce qui signifie : il a bien été appelé depuis le candidat et sa réponse a été enregistrée comme contact. `OUT_CANDIDATE_TYPE=2.0` est `intersection_type::bounding_box` de Metal, le contact enregistré est donc une box et non un triangle. Côté refus, même arbre, même rayon, même table, constante changée, contact 0 — le résultat est décidé par le `accept` de l'intersecteur.

**6) Ce qui manque encore (sans maquillage).** Modélisation de la signature pour les intersecteurs triangle/curve (`abi::IntersectionFunction::layout()` renvoie toujours `None` pour triangle/curve), chemin tampon de la fonction d'intersection elle-même (le `setBuffer:offset:atIndex:` invité ne fait que journaliser), `supportsRaytracingFromRender` toujours `false`, sémantique objet de la table — quatre points ouverts. La route par coques reste un repli explicite (`REIMS_BOX_AS_HULLS`) ; sur cette route la `primitive_id` est le repliement « numéro de triangle de coque → numéro de box » par `/12`.

### 8.10 Deuxième point fermé : chemin tampon propre de la fonction d'intersection (2026-12-13)

Une chose : **un tampon qu'`MTLIntersectionFunctionTable setBuffer:offset:atIndex:` lie à la table côté invité se lit réellement dans `[[buffer(0)]]` de l'intersecteur, pas seulement journalisé.**

**1) La chaîne.** `RgfxFunctionTable.mm::setBuffer:offset:atIndex:` invité → commande `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER` (n° 578 ; le n° original 772 est rejeté par la porte d'entrée du kext, il doit tomber dans 513..751) → kext `rgfxSubmitAdmitted` → hôte `decode/function_table.rs::function_table_set_buffer` → l'objet table mémorise tampon/offset sous l'index → le traducteur attribue au propre argument tampon de l'intersecteur le slot synthétique 30 (`INTERSECTOR_ARGUMENT_SLOT_BASE`, depuis 30 vers le bas, doit être `< BUFFER_SLOTS=31`) → au dispatch le tampon d'arguments de la table est lié au slot 30 → le shader lit `scale[0]`.

**2) Les trois endroits qui bloquaient vraiment.** Le placement dans le merge de push (le plan mémoire de l'intersecteur passe par `Stage::Intersection`, et `push::window` renvoie `(0,0)` pour cet étage, donc tous les champs débordent dans le bloc d'arguments : « lire l'adresse du bloc d'arguments » lit alors d'abord l'adresse du bloc d'arguments, c'est-à-dire récursivement soi-même. Corrigé en fusionnant les champs intersecteur et kernel en un seul placement et en filtrant `ArgumentTableAddress`). La runtime refuse le placement de `Stage::Intersection` (`metal2vulkan-runtime/src/pipeline.rs`, la résolution de KernelInput ne connaît que le kernel ; maintenant le placement `Stage::Intersection` et `SlotRef{stage:Intersection}` sont acceptés, `push_len`/`block_len` venant toujours du kernel). L'objet table ne garde pas le tampon d'arguments (`argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>` plus fonction d'accès ajoutée dans `rt_platform/function_table.rs`, liaison dans les deux arms `SetVisibleFunctionTable` / `SetVisibleFunctionTables` de `rt_platform/compute.rs` au slot synthétique 30).

**3) Preuve sur la vraie machine (`boxbuf.m`, exe 257 727 488 octets).**

```
OUT_DISTANCE: 3.000000      <- distance lue par l'intersecteur dans le tampon de table, 3.0
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 2.0               <- bounding_box de Metal
OUT_ENCODER_SCALE: 7.0      <- propre tampon utilisateur de l'encodeur, pas de collision de slot
INTERSECTOR_BUFFER_READ: OK
RESULT: PASS (0 failures)
```

`OUT_DISTANCE` est la constante 3.0 lue par l'intersecteur dans le tampon lié à la table (la distance géométrique de la surface de la boîte serait 1.0/2.0), et `OUT_ENCODER_SCALE` vaut en même temps 7.0, ce qui montre : « slot de liaison de table » et « slot de liaison directe de l'encodeur » sont deux chemins indépendants.

**4) Limites connues.** Le slot synthétique n'est aujourd'hui que l'index 0 (la boucle `checked_sub` saute tout >0), et si l'utilisateur écrit `[[buffer(30)]]` il y a collision sans détection. Les deux sont notées ici et non passées sous silence.

### 8.11 Troisième point fermé : modélisation de la signature et appel réel de l'intersecteur triangle (2026-12-13)

Une chose : **une fonction d'intersection `[[intersection(triangle, triangle_data)]]` passe sur la vraie machine par toute la chaîne : modélisation de la signature, sélection de pipeline, émission et appel réel depuis chaque candidat triangle.**

**1) D'abord établir la position officielle (la demande de l'utilisateur était « chercher d'abord, écrire ensuite »).** La signature de l'intersecteur triangle est `bool f(uint primitive_id [[primitive_id]], uint geometry_id [[geometry_id]], float2 barycentric [[barycentric_coord]], device X *bufs [[buffer(0)]])`, retour `bool` (acceptation/refus), **sans sortie de distance** — la distance est portée par la query elle-même. Seule la box a `BoundingBoxResult { bool accept [[accept_intersection]]; float distance [[distance]] }`. `[[geometry_id]]` peut être omis (métadonnées AIR mesurées `params=3, roles=[PrimitiveId, Barycentric]`). À retenir : avec `opaque=YES`, **Metal saute l'intersecteur** et traite le contact directement (texte officiel de la doc sur `MTLAccelerationStructureGeometryDescriptor.opaque`). Sources : WWDC20 10012, WWDC21 10149, doc Apple sur `opaque` et `MTLAccelerationStructureGeometryDescriptor`.

**2) Modélisation ABI (`metal2vulkan-air/src/abi`).** `IntersectionParam` reçoit `GeometryId` et `Barycentric` ; `layout()` de `IntersectionFunction` se branche par type : bounding box garde la logique précédente ; triangle exige que les rôles annoncés soient une **sous-suite strictement croissante** de `[PrimitiveId, GeometryId, Barycentric]` (sauter `geometry_id` est permis), `params >= stated.len()`, et le résultat `accept=true` avec `distance=false`, sinon `None`. `abi/module.rs::intersection_signature` lit en plus `air.geometry_id` et `air.barycentric_coord`. Au passage, une vraie erreur a été commise : la première version exigeait « préfixe strict » et échouait sur la vraie machine avec `layout=false` ; le plan ne choisissait pas l'intersecteur, les candidats triangle étaient confirmés directement par `table_accepts` — la forme de repli (`INTERSECTOR_RAN: FAIL` / `OUT_ISECT_COUNT: 0`, mais `TRIANGLE_HIT: OK`). Le diagnostic `RT isect plan:` montrait les vrais rôles `[PrimitiveId, Barycentric]`, et avec le modèle de sous-suite on obtient `layout=true`, `chosen=true`.

**3) Émission et appel.** `lower/emit.rs::emit_intersection_function` abandonne la forme fixe « 5 arguments plus un fat-pointer » et passe par `i.ep.params` : `IntersectionArgument` détermine le type depuis le rôle (Origin/Direction → `vec3<f32>`, Min/MaxDistance → `f32`, PrimitiveId/GeometryId → `u32`, Barycentric → `vec2<f32>`), `IntersectorArgument` compte les propres arguments (chacun un fat-pointer `vec2<u32>`), le type de retour est `{bool,f32}` ou `bool` selon `i.result.distance`. `lower/raytracing/emit.rs::traverse` se branche par type : un intersecteur triangle ne vient que d'un candidat triangle, récupère successivement `RayQueryGetIntersectionPrimitiveIndexKHR`, `GeometryIndex` et `Barycentrics` (`vec2<f32>`), construit les arguments dans l'ordre `ids`, ajoute le fat-pointer et appelle ; le `bool` renvoyé décide du `confirm`. `Intersector` dans `lower/select.rs` porte `kind` / `result`, `EmitCx` les transmet à l'émission et à l'appel.

**4) Deux dernières murailles sur la vraie machine.** `Internal(InternalError { kind: Invariant, detail: "an acceleration structure without its role" })` : `select_param` dans `lower/raytracing/mod.rs` ne traitait pas `ParamRole::IntersectionArgument` (dans la sonde box ces arguments n'étaient jamais lus, donc cela ne se voyait pas). Avec « les valeurs de query viennent de la site d'appel, le plan n'a pas besoin de liaison » la compilation passe. Après compilation, `OUT_ISECT_COUNT: 0.0` : la géométrie triangle Vulkan avait `OPAQUE` fixe, et les candidats opaques terminaient la traversée eux-mêmes au lieu d'aller au shader. `rt_platform/acceleration.rs::triangles()` passé à non opaque (comme AABB), et la sonde aussi sur `opaque = NO`.

**5) Preuves sur la vraie machine (`triisect.m`, exe 257 674 240 octets, bundle invité 2 491 536 octets).** Une BLAS triangle d'une primitive, `opaque=NO` ; l'intersecteur a deux arguments `bool tri_isect(uint prim [[primitive_id]], float2 bary [[barycentric_coord]], device float *ctl [[buffer(0)]])`, incrémente `ctl[2]++` dans le corps, pose `ctl[1]=prim` et renvoie `bary.x >= ctl[0]` ; le kernel pose `ctl[0]=2.0` et lance une fois, puis encore une fois.

```
OUT_DISTANCE: 2.000000
OUT_PRIMITIVE_ID: 0.0
OUT_TYPE: 1.0               <- triangle de Metal
OUT_BARY_X: 0.250000 BARY_Y: 0.250000
OUT_ISECT_PRIM: 0.0
OUT_ISECT_COUNT: 2.0        <- l'intersecteur a bien été appelé deux fois (deux lancers)
OUT_REJECT_DISTANCE: 0.000000 REJECT_TYPE: 0.0   <- bary.x >= 2.0 est faux, le refus agit
TRIANGLE_HIT / TRIANGLE_DISTANCE / TRIANGLE_PRIMITIVE_ID / BARYCENTRICS_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_PRIMITIVE / INTERSECTOR_REFUSAL_HONOURED tous OK
RESULT: PASS (0 failures)
```

Le journal hôte correspond à toute la chaîne : `RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `RT plan … chosen=true` → `RT isect: merged=Some(f4)` → `RT isect: emitted` → `RT traverse: call=true table=true`. Le 2 et le refus 0 ne peuvent venir que de l'exécution de l'intersecteur lui-même.

**6) Ce qui manque encore.** `IntersectionKind::Curve` n'est pas modélisé (`layout()` renvoie `None`, il faut une géométrie curve et `geometry_type`, et l'invité n'a même pas de descripteur de géométrie curve) ; `supportsRaytracingFromRender` toujours `false` ; la sémantique objet de la table ouverte. Les trois figurent dans la liste ci-dessous.

### 8.12 Quatrième point fermé : rayons dans une pipeline de rendu (`supportsRaytracingFromRender` devient vraiment true) (2026-12-13)

Ce point signifie : **un shader fragment lance des rayons dans le render pass lui-même et lit le contact**, et `supportsRaytracingFromRender` passe de 0 à 1 — non pas en ouvrant le drapeau et en maquillant, mais en changeant la réponse seulement après preuve par sonde.

**1) Prouver la capacité d'abord, changer le drapeau ensuite.** La sonde fragment `fragrt.m` : un triangle plein écran dessine un pixel 1×1, la fonction fragment `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` lance avec `intersector<triangle_data>` un rayon de `(0.25,0.25,-2)` en `+z` sur une BLAS triangle, écrit la distance de contact dans le color attachment et la relit par blit. **Même avec l'ancien exe, quand le drapeau valait encore 0**, elle passait déjà :

```
PIXEL: R=1 G=255 B=0 A=255      <- G=255 est le contact triangle, R=1 est l'arrondi 8 bits de la distance 2/400
FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED tous OK
RESULT: PASS (0 failures)
```

La chaîne — `setFragmentAccelerationStructure:atBufferIndex:` invité (`RgfxCommandObjects.mm:5796`) → structure dans `[[buffer(0)]]` du shader fragment → interrogation → relecture du contact — passait donc depuis le début ; seule la réponse était bloquée.

**2) Changer la réponse touche deux endroits, et les deux disent « la plateforme répond comme elle calcule ».** `crates/reims-vgpu-vulkan/src/rt_platform/answers.rs` : `supports_raytracing_from_render` passe de `Some(false)` à `Some(facts.raytracing)`, avec un test unitaire qui affirme la même réponse que `supports_raytracing`. `crates/reims-vgpu/src/graphics/device_info.rs::lane()` : `supports_raytracing_from_render` sort de la liste des off forcés (le commentaire original disait qu'on pourrait l'ouvrir quand les rayons en fragment seraient détectés, c'est fait). Les quatre autres points (`primitive_motion_blur`, `function_pointers_from_render`, `render_dynamic_libraries`, `placement_sparse`) restent `false` forcés et intacts.

**3) Preuve sur la vraie machine (`fragrt.m`, exe 257 691 648 octets, bundle invité 2 491 536 octets).**

```
SUPPORTS_RAYTRACING: 1
SUPPORTS_RAYTRACING_FROM_RENDER: 1     <- de 0 à 1
RENDER_PIPELINE: OK / RENDER_TEXTURE: OK / RENDER_TRACE: COMPLETED
PIXEL: R=1 G=255 B=0 A=255
FRAG_RAY_HIT: OK / FRAG_RAY_DISTANCE: OK / RENDER_PASS_COMPLETED: OK
RESULT: PASS (0 failures)
```

**4) Une vraie régression corrigée au passage.** Après le changement du drapeau, dans le première entrée de régression l'intersecteur box à cinq arguments (`[[intersection(bounding_box)]]` ne reçoit que origin/direction/min/max/primitive_id et **ne déclare pas de tampon propre**) ne compilait plus, `newComputePipelineState…` signalait `Internal(Build)`. Cause : la site d'appel de `lower/raytracing/emit.rs::traverse` ajoutait **inconditionnellement** le fat-pointer du slot d'arguments de table en sixième argument (cette signature en a cinq). Correction : `CandidateCall` / `EmitCx` reçoivent `intersector_own` (le nombre de `ParamRole::IntersectorArgument` du plan), la site d'appel ajoute exactement autant de fat-pointers et aucun pour 0 ; la branche triangle ajoute aussi selon le nombre.

Après correction, la régression complète sur quatre sondes (même exe) :

```
boxone  -DSIDED=1  OUT_DISTANCE 1.000000 OUT_CANDIDATE_TYPE 2.0 INTERSECTOR_RAN OK   RESULT PASS
boxone  -DSIDED=0  OUT_DISTANCE 0.000000 OUT_CANDIDATE_TYPE 0.0                      RESULT PASS
boxbuf             OUT_DISTANCE 3.000000 OUT_ENCODER_SCALE 7.0 INTERSECTOR_BUFFER_READ OK  RESULT PASS
triisect           OUT_ISECT_COUNT 2.0 OUT_BARY 0.25/0.25 sept assertions OK          RESULT PASS
fragrt             SUPPORTS_RAYTRACING_FROM_RENDER 1  PIXEL R=1 G=255                RESULT PASS
```

**5) Ce qui manque encore.** La sémantique objet de la table, et `function_pointers_from_render` plus les trois autres restent fermés ; côté rendu seule « un fragment lance des rayons plus une structure triangle » est reconnue, la table d'intersection en fragment (interface invitée présente, non exécutée) n'est pas couverte. `IntersectionKind::Curve` a été ajouté en 8.13.

### 8.13 Cinquième point fermé : primitive curve et intersecteur curve (2026-12-13)

Les curves Metal 3.1 ont deux failles indépendantes : **la géométrie** (un `MTLAccelerationStructureCurveGeometryDescriptor` comme BLAS) et **l'intersecteur** (`[[intersection(curve, curve_data)]]`). Les deux doivent être terminés pour que cela passe vraiment. La géométrie seule signifie : une curve ne peut être touchée qu'avec l'intersecteur triangle standard.

**1) Lire précisément la position officielle.** Champs du descripteur : `controlPointBuffer(+Offset)`, `controlPointCount`, `controlPointFormat` (Float3=30, Float=28, Float4=31), `controlPointStride` (0 = compact), `radiusBuffer(+Offset)`, `radiusFormat`, `radiusStride` (0 = 4), `indexBuffer(+Offset)`, `indexType`, `segmentCount`, `segmentControlPointCount` (2/3/4), `curveType` (Round=0/Flat=1), `curveBasis` (BSpline=0/CatmullRom=1/Linear=2/Bezier=3), `curveEndCaps` (None=0/Disk=1/Sphere=2). La signature de l'intersecteur curve n'a que `accept_intersection` (**pas de distance**), en entrée s'ajoute `curve_parameter` (float, calculé par Metal et transmis), et `intersection_type::curve` vaut **3** (none 0 / triangle 1 / box 2).

**2) Côté invité : le SDK est trop ancien, la classe vient par le nom.** Dans les en-têtes invités, `MTLCurveBasis` et `MTLCurveGeometryDescriptor` ne donnent aucun résultat. Le descripteur est donc rempli via `NSClassFromString(@"MTLAccelerationStructureCurveGeometryDescriptor")` plus KVC, et l'encodeur reconnaît la géométrie curve via `respondsToSelector:@selector(controlPointBuffer)`. Nouveau `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` (7×u64 + 11×u32 + `reserved` explicite, 112 octets au total. Sans cela le remplissage d'alignement 8 octets des 44 derniers octets provoque un E0277 dans `IntoBytes`). Dans `RgfxMetalDevice+Queries.mm::rgfxASTriangles`, `segmentCount * 256` s'ajoute — sinon un descripteur curve obtient 0 triangle et une seule page de 4096 octets, le tessellé de l'hôte n'entre pas (visible avec la valeur de repli `CURVE sizes=4198400`).

**3) Côté hôte : la curve est tessellée en un maillage de triangles tubulaire.** `rt_platform/curve.rs` nouveau : `SAMPLES=9`, `SIDES=6`, 96 triangles par segment, poids pour Linear/Bezier (3,4)/CatmullRom (4)/uniform BSpline (3,4), le rayon interpolé avec la même fonction de base, la tangente différenciée numériquement et un repère orthogonal construit dessus, la sortie en **éventail de triangles** (triangle soup, nombre de sommets = 3×nombre de triangles). Une vraie erreur ici : la première version émettait 54 sommets par anneau mais déclarait 288 sommets (96×3), et une géométrie triangle Vulkan sans index ne couvre que les 54 premiers, le reste est 0 — le rayon passait à côté (`OUT_HIT=0`). Avec triangle soup : `OUT_DIST=1.7500`.

**4) Intersecteur curve : modélisation ABI, appel depuis le candidat et ouverture de trois refus en amont.** `abi/mod.rs` : `IntersectionParam::CurveParameter` ; `layout()` avec `CURVE = [PrimitiveId, GeometryId, CurveParameter]`, règles comme pour le triangle (sous-suite strictement croissante, résultat `accept && !distance`) ; `abi/module.rs::intersection_signature` reconnaît `air.curve_parameter`. `lower/emit.rs::emit_intersection_function` : `CurveParameter => f32t`. `lower/raytracing/emit.rs` : `curve_candidate()` convertit l'index de triangle du candidat en `(segment, t)` — `seg = prim/96`, `rem = prim%96`, `quad = rem>>1`, `ring = quad/6`, `half = rem&1`, `f = half==0 ? bary.y : bary.x+bary.y`, `t = (ring+f)/8` ; la branche curve du `traverse` (appelle uniquement depuis un candidat triangle, passe seg/geom/t dans l'ordre de la signature, complète le fat-pointer via `intersector_own`, et en cas d'acceptation `ray_query_confirm`). Dans l'amont deux endroits disent explicitement « curves non pris en charge » — les deux doivent devenir des contre-implémentations, sinon rien ne compile : le refus uniforme `if t.curve_data { return Err(...) }` dans `lower/raytracing/mod.rs` et le filtre `matches!(kind, BoundingBox | Triangle)` dans `canon/intersector.rs::plan` (c'est pourquoi l'intersecteur curve n'était pas choisi, `chosen=false`). Sans modification, les erreurs sont `curve tags refused` et `Internal(Invariant)`.

**5) Deux vraies erreurs (trouvables seulement par la sonde).** `committed()` écrivait pour curve le type toujours en constante 3, annonçant donc aussi `type=3` **sans contact**, ce qui donne l'impression que le chemin de refus ne mord pas — corrigé en « seulement sur un commit réel (différent de 0) le type 3, sinon 0 ». La `PrimitiveId` de `committed()` renvoyait le numéro de triangle Vulkan (47) tel quel, alors qu'un contact curve Metal veut la **numéro de segment** (0) — pour curve, diviser par 96. Plus caché encore : la site d'appel lisait le candidat avec `ray_query_get(..., true)` (sens commit), donc 0 en phase de candidat, d'où `curve_parameter` de l'intersecteur toujours 0. La branche triangle utilise `false`, et qui l'imite a corrigé ; après correction l'intersecteur reçoit 0.5 comme argument de segment.

**6) Preuves sur la vraie machine (exe 257 728 512 octets, bundle invité 2 495 872 octets).** `curvebuild.m` (géométrie) : `CURVE sizes=20480`, `RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`, `OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0`, `CURVE_BUILD PASS`. Journal hôte `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`. `curveisect.m` (intersecteur) : une curve linear (points de contrôle `(0,0,0)-(1,0,0)`, rayon 0.25, indices uint16), `intersector<curve_data>` depuis `(0.5,-2,0)` en `+y` ; l'intersecteur `[[intersection(curve, curve_data)]]` reçoit `primitive_id`/`curve_parameter` plus propre `[[buffer(0)]]` et accepte si `tparam >= ctl[0]` :

```
OUT_DISTANCE 1.750000   OUT_PRIMITIVE_ID 0.0   OUT_TYPE 3.0   OUT_CURVE_PARAM 0.500000
OUT_REJECT_DISTANCE 0.0 OUT_REJECT_TYPE 0.0   (second lancement avec seuil 2.0, refus correct)
OUT_ISECT_SEGMENT 0.0   OUT_ISECT_COUNT 3.0   OUT_ISECT_PARAM 0.500000
CURVE_HIT / CURVE_DISTANCE / CURVE_SEGMENT_ID / CURVE_PARAMETER_DELIVERED /
INTERSECTOR_RAN / INTERSECTOR_SAW_SEGMENT / INTERSECTOR_SAW_PARAMETER /
INTERSECTOR_REFUSAL_HONOURED tous OK        RESULT: PASS (0 failures)
```

Régression complète avec le même exe : `boxone -DSIDED=1` (1.0/2.0), `boxone -DSIDED=0` (0.0/0.0), `boxbuf` (3.0/7.0), `triisect` (D=2.0, prim=0, type=1, bary 0.25/0.25, count 2.0), `fragrt` (`FROM_RENDER 1`, PIXEL R=1 G=255), `curvebuild` (1.75/47) tous `RESULT: PASS`.

**7) Dire la position clairement, ne pas la présenter comme une solution.** Distances et argument de segment sont la **précision de tessellation** (9 samples × 6 côtés, tubes linéaires) et non la valeur analytiquement exacte d'une curve. Qui veut réduire l'erreur augmente les samples et paie en triangles. L'hypothèse « `type` vaut toujours 3 » tient au fait que l'invité ne monte aujourd'hui qu'une géométrie curve par BLAS ; mélanger triangle et curve dans une même BLAS n'est pas pris en charge. Non implémenté : `curveType=Flat` (uniquement des tubes ronds), `curveEndCaps != None`, la sémantique au niveau objet des primitives curve au-delà de `[[primitive_id]]` (avec plusieurs géométries, l'attribution de type et de numéro de segment devrait se brancher par `geometry_id`).

### 8.14 Sixième point fermé : sémantique au niveau objet de la table (les deux moitiés de l'index de table, les entrées vides n'appellent pas) (2026-12-13)

La faille du sixième point n'est pas « peut-on appeler l'intersecteur » mais **avec quelle entrée on l'appelle**. Les deux positions officielles doivent être lues ensemble : **Metal** (doc Apple `intersectionFunctionTableOffset`) dit que l'index de table est l'offset de l'instance plus l'offset de la géométrie, texte original « Metal adds this offset to the instance offset … The sum of these offsets provides an index » ; **Vulkan** (GLSL `gl_RayQueryCandidateIntersection` / `InstanceShaderBindingTableRecordOffset` de la ray query SPIR-V) ne donne à la ray query que la moitié instance et dit en original « for ray queries this member has no functional effect, but is provided for completeness ». **La moitié géométrie doit être additionnée par la couche de traduction elle-même.**

**1) Côté hôte : additionner les deux moitiés et les écrire comme offset d'enregistrement d'instance.** `rt_platform/acceleration.rs` : `AccelerationStructure` reçoit `table_offset: AtomicU32` avec `table_offset()` / `set_table_offset()` ; `build_triangles` / `build_aabbs` prennent l'offset de géométrie comme dernier argument et le mémorisent ; `build_instances` reçoit `tables: &[u32]`, calcule par instance `table = instance_offset + geometry_table`, refuse au-delà de `0x00ff_ffff` (ne tient pas sur 24 bits) et écrit `instance_shader_binding_table_record_offset_and_flags = Packed24_8::new(table, flags)`. Trois couches de passage dans `rt_platform/device.rs` (`CurveBuild` avec `table_offset`, les trois méthodes de trait de build avec `_table_offset`, les instances avec `_tables`). Fil : le `_pad` de l'enregistrement triangle devient `intersection_table_offset` (toujours 80 octets), l'enregistrement box passe de 40 à 48 octets, l'enregistrement curve de 13 à 14 u32 ; `decode/mod.rs` transmet à trois endroits, `PendingBuild.table_offset` et un `geometry_tables: Mutex<HashMap<u64,u32>>` commun (mémorise l'offset de géométrie sous l'ID d'objet AS invité et le récupère au build d'instances — cela évite « build différé pas encore terminé, donc 0 lu »). Invité : les trois fonctions d'encodage de `RgfxSerializer.cpp/.hpp` prennent le paramètre et l'écrivent ; les trois emplacements de `RgfxAccelerationStructureEncoder.mm` transmettent `intersectionFunctionTableOffset` (pour curve protégé par `respondsToSelector`, le vieux SDK n'ayant pas l'attribut), et le protocole de `RgfxCurveGeometryDescriptor` reçoit le propriétaire de l'attribut (sans lui `-Werror` ne passe pas).

**2) Sémantique objet : l'entrée de table décide de l'appel.** Faille : la branche intersecteur triangle de `lower/raytracing/emit.rs::traverse()` appelait **inconditionnellement** `fb.call` sur un candidat triangle. La fonction de vérification `intersector_bound()` (lignes 476–505), prévue pour savoir « cet entry a-t-il vraiment cet intersecteur », **était écrite et sans aucune site d'appel dans tout le fichier**. Conséquence : même si l'entrée 0 de la table n'avait rien, on appelait — ce que Metal interdit (une entrée non posée ignore cette intersection et n'enregistre aucun candidat). Correction : `reached = triangle && intersector_bound(fb, query, table, c.word)` ; sans table (`table.is_none()`) l'ancien comportement reste « chaque candidat triangle atteint l'intersecteur » (sans table il n'y a pas d'« entrée » à vérifier). `intersector_bound` lit `InstanceShaderBindingTableRecordOffset` comme index, prend via `SIZE_WORD`/`FIRST_ENTRY_WORD` l'entrée de la plage, 0 hors plage, et compare enfin avec le vocabulaire `FunctionHandle` de l'intersecteur lui-même (`NULL_WORD`/`RESERVED_WORD` ne correspondent évidemment pas).

**3) Preuves sur la vraie machine.** La sonde `insttable.m` a été refaite en **un dispatch par structure** (`k_b` trois fois de suite, A/B/C une fois chacune), chaque lancer dispatché séparément pour éviter l'interférence entre sites multiples :

```
RT inst record: instance=1 geometry=0 entry=1
RT inst record: instance=0 geometry=1 entry=1
RT inst record: instance=0 geometry=0 entry=0
A_INSTANCE_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      A_INSTANCE_OFFSET: OK
B_GEOMETRY_OFFSET: distance 2.000000 calls 1.0 (COMPLETED)      B_GEOMETRY_OFFSET: OK
C_NO_OFFSET:       distance -1.000000 calls 0.0 (COMPLETED)     C_NO_OFFSET: OK
RESULT: PASS (0 failures)
```

A montre que la moitié instance agit (entry=1 est appelée), B que l'addition côté hôte de la moitié géométrie agit aussi (entry=1 est appelée), et C qu'une entrée vide (entry=0, sans `setFunction`) **n'appelle plus l'intersecteur** et n'enregistre plus de candidat (distance -1, calls 0). C'est le cas où, avant la liaison de `intersector_bound`, on mesurait réellement `distance 2.0 / calls 1.0`, il y a donc une comparaison avant/après.

Régression complète avec le même exe (aucune régression) : `boxone -DSIDED=1` (`INTERSECTOR_RAN` et `HIT_IS_BOUNDING_BOX`), `-DSIDED=0` (`INTERSECTOR_REFUSAL_HONOURED`), `boxbuf` (3.0/7.0 plus `INTERSECTOR_BUFFER_READ`), `triisect` (prim/bary/refus cinq), `fragrt` (`PIXEL R=1 G=255`), `curveisect` (arguments/segment/refus cinq), `curvebuild` (`OUT_HIT=1.0 OUT_DIST=1.7500`) tous `RESULT: PASS`.

**4) Une autre limite trouvée dans la même passe (un jugement antérieur est retiré et noté ouvertement, sans esquive).** Il était écrit ici que « dans une invocation, seule la première site intersect appelle réellement l'intersecteur » — **c'est faux et retiré.** Mesuré à nouveau avec la sonde « chaque site a sa propre table, son propre compteur » (`k_two` / `k_miss_hit` dans `insttable.m`) : devant chaque site se trouve une `OpRayQueryInitializeKHR` à huit arguments distincts (les trois `OpFunctionCall` de SPIR-V pointent sur l'intersecteur). Les données réelles :

```
MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0     (miss puis hit : la site plus tardive appelle aussi)
TWO_SITES_SAME_TABLE: after_first 0.0 after_second 2.0   (même table sur deux slots : deux appels)
TWO_SITES: first 2.00/0.0 second 2.00/2.0        (deux tables : deux appels, dans le compteur de la seconde)
TWO_SITES_SWAPPED: suit l'ordre de liaison et arrive dans la nouvelle table finale
```

Conclusion : **les sites plus tardives ne sont pas supprimées**, les appels multi-sites existent. Le vrai problème est le slot de tampon d'arguments — par dispatch il n'y a qu'un seul slot d'arguments d'intersecteur synthétique (`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`, et `< BUFFER_SLOTS = 31`), et plusieurs tables d'intersection liées en même temps s'écrasent, si bien que l'intersecteur reçoit les `[[buffer(n)]]` de la dernière table. C'est une **limite de conception du slot synthétique unique** et pas « n'est pas appelé ». Pour que plusieurs tables aient chacune leurs arguments dans un dispatch, il faudrait faire croître le slot synthétique de « seulement 30 » à « 30 + k », brancher par ID de table, agrandir `BUFFER_SLOTS` et mettre l'ID de table dans le `setBuffer:offset:atIndex:` invité — cela touche le fil et le budget de slots, c'est un point à part, qui n'a pas été changé à la légère dans cette passe.

### 8.15 Deuxième point fermé : lire des tables de fonctions visibles dans le rendu (2026-12-13)

Le deuxième point de 8.3, « un shader de rendu lit un slot de table visible », est corrigé. La cause était que la runtime, au moment de construire les entrées de rendu, divisait les slots en trois types et n'acceptait que les tampons ordinaires :

```rust
(SlotClass::Buffer, SlotInterface::Buffer(buffer))
    if buffer.kind == BufferKind::Buffer =>
```

Les tables de fonctions visibles et les tables d'intersection sont toutes deux, dans `pipeline::table`, « un tampon readonly de vocabulaire u32 », et cette condition les excluait, si bien que toute la pipeline de rendu était refusée avec `DrawInput { cause: Slot }`. La correction supprime ce `if` et met les trois `BufferKind` comme tampons readonly dans le descripteur (`metal2vulkan-runtime/src/render.rs`, une condition à un endroit).

La sonde sur la vraie machine, `fragtable` (un `visible_function_table<int(int)> ft [[buffer(0)]]` déclaré dans le fragment, lu par `is_null_visible_function_table(ft)`, une table vide de 8 entrées liée, un triangle plein écran dessiné en 4×4 RGBA8) :

```
RENDER_PIPELINE: OK
TABLE: OK
COMMIT: COMPLETED
PIXEL R=255 G=0 B=0 A=255
TABLE_READ: OK
```

Le point clé : `is_null_visible_function_table` renvoie false sur une table réellement liée, et le code fragment prend la branche « non vide » et écrit rouge — c'est-à-dire « la table a été lue ». Avant la modification, la même sonde était refusée à `RENDER_PIPELINE`.

Dans le même lancement, `insttable` a ensuite été exécuté pour vérifier que la régression des six points n'est pas affectée : `A_INSTANCE_OFFSET` 2.0/1 OK, `B_GEOMETRY_OFFSET` 2.0/1 OK, `C_NO_OFFSET` -1/0 OK. Reste ouvert le point « arguments de deux tables » (huitième point, à part).

Il manque encore un point : plusieurs tables avec chacune leur propre collection d'arguments d'intersecteur dans un dispatch (fin de 8.14). C'est une limite d'architecture, voir 8.16.

### 8.16 Huitième point : plusieurs tables avec leurs propres arguments d'intersecteur dans un dispatch (limite d'architecture, 2026-12-13)

La sémantique Metal dit : les arguments se lient à l'objet de la table d'intersection, et le moment de l'appel décide quelles données sont lues (voir `setIntersectionFunctionTables(_:bufferRange:)` et le `get_buffer` de WWDC22). Cette couche ne peut pas cette moitié. La chaîne de preuves en cinq tentatives :

**Tentative 1｜tirer le slot de table des deux côtés** (`emit` et hôte ensemble `30 - table_slot`) : compile ; sur la vraie machine A/B/C `calls 0` (distance toujours 2.0), ne meurt pas, `COMPLETED`.

**Tentative 2｜seul l'hôte lie à 29** : réel `ERROR_DEVICE_LOST at vkQueueSubmit2`, `BLAS_BUILD_* FAILED … victim of GPU error/recovery`.

**Tentative 3｜instrumentation** : l'hôte écrit `RT isectroot: table_slot=Some(3) slot=27`, mais `RT table bind` n'apparaît jamais — preuve que « le numéro de slot doit réellement exister dans le layout/plan ».

**Tentative 4｜différenciation par offset** : en changeant l'offset du pointeur de la site d'appel de 0 à 16 octets, `calls` passe de 1 à 0 pour A/B, C est déjà 0 — preuve que l'intersecteur utilise le base+offset fourni par la site d'appel (les offsets sont permis), et non le numéro racine fixe.

**Tentative 5｜tampon de packing** : le numéro racine reste 30, `slot de table × 4096` comme offset, l'hôte copie les arguments de chaque table dans un scratch buffer hôte et le lie globalement à 30. Compile, réel A/B/C tous `calls 0`. Cause : le tampon d'arguments est de la mémoire invité, mais l'intersecteur écrit dans le packing buffer hôte et ne voit pas la réécriture du `ctl` invité — une erreur de direction.

**Tentative 6｜huit slots d'arguments synthétiques** : sept `ParamBinding` pour les arguments d'intersecteur dans l'ABI (faux numéros d'arguments AIR), la racine de la site d'appel `slot_root(slot_root(30 - table_slot))`, l'hôte lie à `30 - (s+index)`. La pipeline tient (`COMPUTE_PIPELINE: OK`, `FUNCTION_HANDLE: OK`, `INTERSECTION_TABLE: OK`), mais `BLAS_BUILD_0/1` tous `FAILED`, hôte `device … was lost at vkWaitSemaphores`. Cause : `memory/plan.rs` n'alloue de slots que pour les arguments **réellement référencés** (`if !u.referenced { continue; }`). Les faux numéros d'arguments ne sont pas référencés et ne correspondent pas à la signature de fonction, donc le slot n'existe pas.

**Tentative 7｜modéliser l'argument comme table de huit éléments** (`selectable` dans `provenance::BufferTable`, lecture de toute la plage, la couche de planification pose le slot via la tête de table, la site d'appel prend l'élément par le slot de table, l'hôte lie par le slot de table) : compile, pipelines rendu et compute refusées directement, et le journal hôte montre l'endroit exact :

```
cause: ArgumentTable
location: Function { func: "tri_isect", block: 0, inst: 0 }
```

Donc la première instruction de la fonction d'intersection. La cause est le conflit des deux mêmes moitiés : la couche de planification exige « argument = racine de huit éléments », la couche de lowering (`lower/access/buffer_table.rs::table_operand`) n'autorise que « l'accès à un élément de table doit porter l'index d'élément », et une fonction d'intersection est habituellement une résolution de référence de pointeur sans index.

**Conclusion** : le modèle de cette couche de traduction pour `[[buffer(n)]]` est « un argument ↔ un slot, slots seulement pour les arguments référencés », et `count != 1` est refusé directement par `AccessCause::BufferArray`. Pour vraiment laisser passer, il faut une nouvelle représentation de pointeur où « un argument se projette sur plusieurs descripteurs et choisit par numéro à l'exécution », et les deux couches — planification et lowering — doivent être modifiées : une nouvelle capacité, pas une réparation. C'est noté ici pour ne pas refaire les sept tentatives. Deux directions long terme connues comme justes : ① `VK_KHR_buffer_device_address` (`PhysicalStorageBuffer` résout la référence directement, mais exige de basculer toutes les représentations de pointeur de device de « slot plus offset » à « adresse hôte 64 bits », avec effet sur les visites, atomics, copies, replay ICB et les six points validés) ; ② une zone de merge côté hôte plus synchronisation copy-in/copy-out (il faut pour cela un tampon de merge visible de l'invité et ré-identifier les ensembles lus/écrits des arguments).

## 9. Revue document contre code, 2026-12-15 : erreurs corrigées

| Édition précédente | Ce que dit le code | Comment revérifier |
| --- | --- | --- |
| « six classes réellement implémentées » | six classiques plus les deux du compilateur de 12-14 ; 8 `@implementation RgfxMTL4` dans le paquet vif, 6 dans l'overlay 12-08 | `grep -c '@implementation RgfxMTL4' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` |
| « quatre commandes filaires 0x21f-0x222 » | **six**, plus `_BUILD_BOXES` = 0x223 et `_BUILD_CURVES` = 0x224 | `grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs` (lignes 1687-1707) |
| « quatre branches de décodage 5445/5462/5521/5539 » | **six** 5494 / 5513 / 5635 / 5653 / 5725 / 5787 | `grep -n 'RGFX_CMD_ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu/src/graphics/decode/mod.rs` |
| `acceleration.rs` « 67,447 octets / 1,342 lignes » | **105,071 octets / 2,041 lignes** dans l'overlay (arbre de travail 105,710 / 2,054) | `wc -c overlay/crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` |
| « la seule vraie faille restante est la table de fonctions d'intersection » | la table passe côté pipeline state ; restent 8.16 et la création device qui renvoie nil | `grep -n 'newIntersectionFunctionTableWithDescriptor' ~/r/guest/bundle/src/RgfxMetalDevice+Unsupported.mm` (ligne 314) |
| intro de la section 8 : « il ne reste que deux choses : intersector box/curve et le slot de table visible » | les deux sont closes en 8.9 / 8.13 / 8.15 et sondées sur machine réelle ; l'intro est annulée | sorties de sonde en 8.9, 8.13, 8.15 |
| le grep de la section 6 vise `overlay/.../RgfxHeap.mm` | l'overlay a 18 fichiers et **pas** de `RgfxHeap.mm` ; cette commande ne fait rien là-bas | `ls overlay/guest/bundle/src | wc -l` (18) ; `ls ~/r/guest/bundle/src | wc -l` (221) |
