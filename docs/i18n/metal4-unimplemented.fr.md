# Stubs Metal 4 : ce que nous avons réellement construit, ce qui reste vide et pourquoi

<!-- édition fr · 1:1 avec l'édition chinoise de référence · sections, tableaux et sorties mesurées conservés à l'identique -->

Ce document répond à trois questions : quelles classes `MTL4` du bundle invité sont de vraies implémentations, quels points d'entrée sont refusés, lesquels sont acceptés sans faire le travail, et où chacun bloque. Toutes les affirmations sont adossées au code : `overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm`.

## 1. Les six classes réellement implémentées

Toutes s'appuient sur le même protocole filaire classique :

| Classe | Protocole | Ce qu'elle fait | Limite connue |
| --- | --- | --- | --- |
| `RgfxMTL4Allocator` | `MTL4CommandAllocator` | simple jeton : `allocatedSize` = 0, `reset` ne fait rien | aucun chemin de récupération par allocateur côté fil |
| `RgfxMTL4CommandBuffer` | `MTL4CommandBuffer` | prend un `MTLCommandBuffer` de l'unique file classique à chaque `beginCommandBuffer…` ; `renderCommandEncoderWithDescriptor:` et `computeCommandEncoder` créent de vrais encodeurs ; `endCommandBuffer` comptabilise ; `rgfxSubmit` valide ; les groupes de debug passent | pas de résolution de dépendances GPU ; l'ordre d'enregistrement vaut ordre de soumission |
| `RgfxMTL4Queue` | `MTL4CommandQueue` | `commit:count:` appelle `rgfxSubmit` un par un ; `signalEvent:value:` / `waitForEvent:value:` via un tampon classique ne portant que cette opération | pas de drawable, pas de mapping sparse |
| `RgfxMTL4ArgumentTable` | `MTL4ArgumentTable` | enregistre quatre noms par slot : adresse GPU du tampon, ID de ressource, ID de texture, ID de sampler ; **depuis le 12-14 aussi `attributeStride`** (`_bufferStrides`, l'encodeur de rendu envoie réellement `setVertexBuffer:offset:attributeStride:atIndex:`) | la table ne lie rien elle-même ; la liaison se fait dans `setArgumentTable:` |
| `RgfxMTL4ComputeEncoder` | `MTL4ComputeCommandEncoder` | pipeline, `setArgumentTable:` (résolution et liaison par slot), mémoire de groupe, `dispatchThreadgroups:`/`dispatchThreads:` (threads→groupes), dispatch indirect par adresse GPU, `endEncoding` | `setImageblockWidth:height:` est vide ; `dispatchThreadsWithIndirectBuffer:` n'encode rien |
| `RgfxMTL4RenderEncoder` | `MTL4RenderCommandEncoder` | copie intégralement le `MTL4RenderPassDescriptor` vers un pass classique, découpe `setArgumentTable:atStages:` en vertex/fragment/tile, `endEncoding` | tous les autres sélecteurs passent par `forwardingTargetForSelector:` |

Malentendu fréquent : le commentaire d'en-tête (environ lignes 471–485) affirme encore que les encodeurs Metal 4 « ne sont pas encore là » et que les deux points d'entrée renvoient nil — **ce commentaire est périmé**. Les deux renvoient aujourd'hui de vrais encodeurs. Deux sélecteurs privés sont également câblés : `newCommandQueue4` et `newDevicePoolAliasedCommandAllocator`.

## 2. Points d'entrée qui refusent directement

> **Vérification du 2026-12-14 (invité `~/r/guest/bundle/src`, 223 fichiers, état 12-14)** : les huit points de cette section ne sont plus des refus. Le paquet filaire contient les classes et les corps ; chaque ligne porte « **implémenté en 12-14** » avec fichier et ligne. Le `overlay/guest/bundle/src` du dépôt est l'instantané de 18 fichiers du 12-08 et reste sur la version de refus — c'était la cause de l'erreur précédente, pas une régression. « Implémenté » signifie, pour les compteurs : l'objet et le stockage existent, les valeurs sont remplies avec `MTLCounterErrorValue` (0xFF…) ou 0 — pas nil, mais pas de vrais compteurs GPU.

### Compilateur et données de pipeline

| Point d'entrée | Retour | Raison |
| --- | --- | --- |
| `newCompilerWithDescriptor:error:` | **implémenté en 12-14** : `RgfxMTL4Compiler` (non nil) | `Unsupported.mm:262` renvoie `[[RgfxMTL4Compiler alloc] initWithDevice:label:]` ; `@implementation` ligne 1589, `RgfxMTL4CompilerTask` ligne 1904 ; `newLibraryWithDescriptor` transmet réellement à `newLibraryWithSource:`. `pipelineDataSetSerializer` reste nil ; `newDynamicLibrary:` sur le compilateur signale « Dynamic libraries have no creator on this device » |
| `newArchiveWithURL:error:` | nil | `MTLDeviceErrorDomain` 1, « Device does not support Metal 4. » |
| `newPipelineDataSetSerializerWithDescriptor:` | nil | aucune commande filaire correspondante |
| `newPipelineLibraryWithFilePath:error:` | nil | format de fichier privé Apple |
| `newBinaryLibraryWithOptions:url:error:` | nil | options=0 → `MTLBinaryArchiveDomain` 2 ; sinon unsupported. **La chaîne classique `MTLBinaryArchive` est vivante** : `Pipelines.mm:1218`, `RgfxBinaryArchive.mm:666` et suivants, add complet (compute/render/tile/mesh, function, library) et `serializeToURL:error:` avec écriture atomique |

### Compteurs et horodatages

| Point d'entrée | Retour | Raison |
| --- | --- | --- |
| `newCounterHeapWithDescriptor:error:` | **implémenté en 12-14** : `RgfxCounterHeap` (nil seulement si descripteur nil ou `count==0`) | `RgfxCounterHeap.mm` : tampon partagé `count * 8B`, valeur initiale 0, `resolveCounterRange:` / `invalidateCounterRange:` réels |
| `newCounterSampleBufferWithDescriptor:error:` | **implémenté** : `RgfxCounterSampleBuffer` | `Resources.mm:640`, stride d'après `counterSet` (ensemble vide = 1), `MTLBuffer` partagé, `memset(0xFF)` — tous les échantillons lisent `MTLCounterErrorValue` |
| `resolveCounters:withRange:` | **vrai resolve**, délègue à `resolveCounterRange:` (`Resources.mm:663`) | l'ancien « nil » était faux |
| `writeTimestampIntoHeap:atIndex:` | **écrit silencieusement, sans journal** | `Unsupported.mm:674`, corps vide, commentaire : la voie ne porte pas de requête d'horodatage, l'entrée reste 0 |
| `resolveCounterHeap:withRange:intoBuffer:waitFence:updateFence:` | **réellement implémenté** : résout l'adresse GPU via `RgfxAddressIndex` puis envoie une copie classique (`Unsupported.mm:682`) | l'ancien « unsupported » était faux |

### Ray tracing : créer, lier, construire, instances, tas, taille compacte, blit→build dans le même tampon — tout passe

Il faut séparer : le côté hôte était prêt depuis longtemps ; la classe d'objet invitée, les points d'entrée de création et l'encodeur de construction sont implémentés et ont touché sur un vrai invité macOS (`HIT_DISTANCE: 1.000`). **La phrase antérieure « l'encodeur de construction renvoie encore nil » est périmée** ; font foi cette section et la section « état d'implémentation » en fin de document.

Côté hôte (tout ajouté par nous, absent de l'amont) :

| Couche | Travail réalisé | Preuve |
| --- | --- | --- |
| Backend Vulkan | `crates/reims-vgpu-vulkan/src/rt_platform/acceleration.rs` créé : 67 447 octets, 1 342 lignes — `make`, `build_triangles`, `build_instances`, `copy_to` (format compact inclus), `sizes_for_triangles`, `gpu_address`, `destroy`, jusqu'à `VkAccelerationStructureKHR` | l'amont `rt_platform/` a 7 fichiers, acceleration.rs **absent** |
| Objet plateforme | `core/platform/device.rs` : trois trous (`new_acceleration_structure`, build, copy) ; `rt_platform.rs` : `pub mod acceleration` | absent de l'amont |
| Protocole filaire | quatre commandes : `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` (0x21f), `_BUILD` (0x220), `_COPY` (0x221), `_BUILD_INSTANCES` (0x222) | `wire.rs` amont : `ACCELERATION_STRUCTURE` apparaît une fois, zéro commande |
| Décodage hôte | quatre branches dans `graphics/decode/mod.rs` : CREATE (5445), BUILD (5462), COPY (5521), BUILD_INSTANCES (5539) | absent en amont |
| Liaison invitée | `setAccelerationStructure:atBufferIndex:` (compute, op 8224) et cinq étages de rendu (op 4191) passés de vide à réel | en amont : `if (as != nil) RGFX_UNSUPPORTED("ray tracing")` |
| En-tête C | `include/reims_graphics_wire.h` synchronisé | — |

**Ajouté le 2026-12-12 et compilé dans le vrai invité :**

| Couche | Travail | Fichier |
| --- | --- | --- |
| Classe d'objet invitée | `RgfxAccelerationStructure : RgfxResource <MTLAccelerationStructure>` ; `size` à la création, `gpuAddress` 0, `allocatedSize` = size, Private, Tracked, DefaultCache ; `dealloc` via `rgfxRetireThen:` | `RgfxAccelerationStructure.h/.mm` (nouveaux) |
| Création | quatre points réels (`WithSize:`, `WithSize:resourceIndex:`, `WithDescriptor:`, `WithSize:withDescriptor:`), niveau d'après `descriptor.type` (défaut bottom=1) ; deux variantes `…WithBuffer:offset:` nil dans l'instantané du dépôt, **le paquet filaire les a** : `OVER_BUFFER_BUILD_STATUS: 4`, `OVER_BUFFER_HIT: 1.000` | `RgfxMetalDevice+AccelerationStructure.mm` (nouveau) |
| Fil | `RgfxSerializer::createAccelerationStructure(size, ty)` avec `RGFX_CMD_ACCELERATION_STRUCTURE_CREATE` | `RgfxSerializer.hpp/.cpp` |
| Tailles | 160 o/triangle + page de départ 4096, scratch 224 o/triangle, arrondi 4 Kio ; tas même calcul, alignement 4096 — volontairement large | `RgfxMetalDevice+Queries.mm` |
| Table de refus | six sélecteurs de création et `accelerationStructureSizesWithDescriptor:` retirés du refus, seul `newIntersectionFunctionTableWithDescriptor:` reste | `RgfxMetalDevice+Unsupported.mm` |

**Preuve de compilation** : `make bundle` dans l'invité, code de sortie 0, `grep -c "error:"` = 0, sortie 2 350 536 octets ; `build/obj/x86_64/shell/RgfxAccelerationStructure.o` (20 584 o) et `RgfxMetalDevice+AccelerationStructure.o` (5 616 o) présents ; `nm -gU` montre la classe et `__ZN14RgfxSerializer27createAccelerationStructureEyj` ; la seule erreur du premier tour était un `#include` manquant de `RgfxLogOnce.hpp`.

**Preuve d'exécution** (vraie machine, nouveau pilote installé dans le chemin système) :

```
DEVICE: AMD - GeForce RTX 5060 Ti
CREATE_BY_SIZE: NON_NIL size=4096
SIZES(1000 tri): as=167936 build=229376 refit=229376
CREATE_BY_DESC: NON_NIL size=167936
HEAP_ALIGN: size=4096 align=4096
ASC_ENCODER_SELECTOR: PRESENT
ASC_ENCODER: NIL
```

Trois conclusions : la création aboutit réellement (l'invité ne renvoie nil que si l'hôte refuse ou si l'état n'est pas OK) ; 167 936 / 229 376 octets correspondent à 160 o et 224 o plus l'alignement de page ; le sélecteur d'encodeur existait mais renvoyait alors nil.

Défauts trouvés et corrigés ce tour : (1) la taille ne lisait que `triangleCount` du descripteur et ignorait `geometryDescriptors` → 1000 triangles obtenaient 4096 octets ; (2) `accelerationStructureCommandEncoder` manquait et provoquait `unrecognized selector` — d'abord nil, puis **vrai encodeur** `RgfxAccelerationStructureCommandEncoder` (`RgfxCommandObjects.mm` 1869–2118, 250 lignes) avec `buildAccelerationStructure:descriptor:scratchBuffer:` / `copyAccelerationStructure:toAccelerationStructure:` / deux `refit…` (reconstruction complète) / `copyAndCompact…` (copie) ; sur la machine : `ASC_ENCODER: NON_NIL`, `BUILD_STATUS: 4`, `HIT_DISTANCE: 1.000`.

**Encore ouvert :**

| Trou | État | Blocage |
| --- | --- | --- |
| BUILD/COPY en flux de commandes | l'invité utilise toujours un message immédiat sur l'anneau de contrôle (`RgfxSerializer.cpp:1110`, `wire.rs` sans `RGFX_OP_*ACCEL*`). **Le 12-12, l'hôte a égalisé la sémantique** par un flush différé (après `finish_command_buffer`, sommets depuis la copie côté GPU) : `-1.000` → `1.000` | sémantique équivalente, une soumission de plus ; l'ordre strict exige une famille d'ops |
| Table de fonctions d'intersection | **ajoutée le 12-12** : création au niveau pipeline (1 compute + 5 rendu, tous les étages), `RgfxIntersectionFunctionTable`, entrées triangle opaque, liaison dans cinq étages et l'encodeur compute, sonde `RESULT: PASS` | restent les intersecteurs personnalisés (box/curve) et la lecture de la table dans un shader de rendu (chapitre 8) |
| AS sur le tas | l'instantané refuse à 5 endroits (679/685/692/699/707) ; **le paquet implémente** : `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | l'instantané retarde sur le paquet |
| Construction d'instances | l'instantané ne lit que `geometryDescriptors.firstObject` et sort sur un descripteur d'instance ; **le paquet implémente** : `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000` | idem ; la branche instance ajoutée dans l'overlay est du code d'essai non vérifié |
| AS sur tampon propre à l'app | instantané nil (lignes 73/79) ; **le paquet implémente** : sélecteur présent, `NON_NIL`, `HIT 1.000` | idem |
| Réécriture de la taille compacte | instantané `RGFX_UNSUPPORTED` ; **le paquet implémente** : `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | idem |

**Pourquoi l'encodeur fonctionne mais la sémantique n'est pas stricte :** CREATE/BUILD/COPY/BUILD_INSTANCES sont des messages immédiats sur l'anneau de contrôle, tandis que les blits/compute classiques sont des ops ordonnées par le GPU. Ce décalage a été fermé côté hôte le 12-12 (build mis en attente dans `PendingBuild`, vidé après `finish_command_buffer`, sommets lus en priorité depuis la copie GPU). Résultat : `mtas_stream` / `stream2` / `stream3` passent de `-1.000` à `1.000`, `query` / `inst` sans régression.

En une phrase : **création, liaison, construction de triangles, requête de rayon, construction d'instances, création sur tas, création sur tampon propre, réécriture de taille compacte et blit→build dans le même tampon passent avec le paquet pilote filaire ; sur la machine `HIT_DISTANCE: 1.000` (y compris via une TLAS). Le seul vrai trou restant est la table de fonctions d'intersection.**

### Pointeurs de fonction

- `functionHandleWithBinaryFunction:` → nil. La commande filaire (0x236) existe, mais l'objet `MTL4BinaryFunction` manque : sans compilation ni sérialisation, pas de handle.

### Bibliothèques dynamiques : deux réelles, quatre refusées

| Point d'entrée | État | Preuve |
| --- | --- | --- |
| `newDynamicLibrary:error:` | **réel**, exige `MTLLibraryTypeDynamic`, passe par `RgfxDynamicLibrary` + `createDynamicLibrary` ; sinon `MTLBinaryArchiveDomain` 5 | `Pipelines.mm:680`, `RgfxSerializer.cpp:1530`, `wire.rs:1478` |
| `newDynamicLibraryWithURL:error:` | **réel**, lit le `.metallib` et rapporte les erreurs comme le Mac x86 | `Pipelines.mm:725` et suivants |
| `newDynamicLibrary:computeDescriptor:error:`, `newDynamicLibraryWithDescriptor:error:`, `newDynamicLibraryFromURL:error:`, `newDynamicLibraryWithURL:options:error:` | nil, `MTLDynamicLibraryErrorUnsupported` | `Unsupported.mm:303–334` |

Il faut en plus que l'hôte rapporte `RGFX_FEATURE_DYNAMIC_LIBRARIES`, sinon `setCarriesDynamicLibraries(false)` et les deux réels signalent unsupported (`RgfxMetalDevice.mm:1356`).

### Objets de disposition d'arguments

`newArgumentEncoderWithLayout:`, `newIndirectArgumentEncoderWithLayout:`, `newIndirectArgumentBufferLayoutWithStructType:` → nil. Les arguments passent par l'hôte selon la disposition du descripteur (`RgfxArgumentEncoder`) ; le modèle d'objet d'Apple n'est jamais utilisé, un objet de disposition invité n'aurait aucun sens sur le fil.

### Ressources, sparse et divers

| Point d'entrée | Retour | Raison |
| --- | --- | --- |
| `newTensorWithDescriptor:error:` (deux variantes) | nil + `MTLTensorDomain`/`InternalError` | aucune commande tensor, aucun backend |
| `newBufferWithLength:options:placementSparsePageSize:` | nil | pas de tas sparse |
| `newSharedTextureWithHandle:withResourceIndex:` | **implémenté en 12-14** : délègue à la variante sans index (`Resources.mm:354/378`) | l'ancien « nil » était faux |
| `newTextureViewPoolWithDescriptor:error:` | **implémenté** : `RgfxTextureViewPool` (entrée `Unsupported.mm:299`, `@implementation` 1440) : `resourceViewCount` slots, `setTextureView:atIndex:` crée de vraies vues, `rgfxStore:atIndex:` les enregistre pour la résolution et retourne `gpuResourceID` | l'ancien « absent du fil » était faux |
| `newLateEvalEvent`, `newPerformanceStateAssertion:error:`, `newProfileWithExecutionSize:` | nil | aucun concept filaire |
| `newRenderPipelineStateWithTileDescriptor:…` (sync/async) | erreur | pas de création de pipeline tile |
| `newLogStateWithDescriptor:error:` | `MTLLogStateErrorDomain`/`Invalid` | pas d'état de journal de shader |
| `machineLearningCommandEncoder` | nil | zéro commande `MACHINE_LEARNING` |
| `signalDrawable:` / `waitForDrawable:` | journal unsupported | l'affichage passe par les drawables classiques |
| `updateTextureMappings:` / `copyTextureMappings…` / `updateBufferMappings:` / `copyBufferMappings…` | journal unsupported | aucune commande de pagination sparse |

## 3. Accepté mais dégradé — et deux implémentations prises à tort pour des no-op

| Point d'entrée | Réalité |
| --- | --- |
| `setAddress:attributeStride:atIndex:` | **depuis le 12-14 le stride n'est plus perdu** : `_bufferStrides` (`Unsupported.mm:987–995`), envoyé en `:1364` |
| `renderCommandEncoderWithDescriptor:options:` | l'encodeur est réel, `options` jeté — pas d'encodage parallèle/interrompable (`Unsupported.mm:550`) |
| `useResidencySet:` / `useResidencySets:count:` / add-remove residency | **réellement suivi** : `RgfxResidencySet` (`RgfxResidencySet.mm:57`), `RGFX_RESIDENCY_SETS_ON_X86 = 1`, NSCountedSet, nommage des IOSurface à la soumission ; pas de commande filaire car l'hôte garde l'allocation résidente de la création à la libération |

**Correction d'une erreur d'appréciation :** `setImageblockWidth:height:` se comporte différemment dans trois classes : `RgfxComputeCommandEncoder` encode **réellement** (`RgfxCommandObjects.mm:6144` → `computeSetImageblockWidth` → `RGFX_OP_COMPUTE_SET_IMAGEBLOCK_WIDTH` → Vulkan `e.set_imageblock_size`, `rt_platform/compute.rs:363`) ; `RgfxIndirectComputeCommand` aussi (`RgfxIndirectCommandBuffer.mm:1120`) ; `RgfxMTL4ComputeEncoder` reste vide (`Unsupported.mm:1152`). Le tableau du chapitre 1 a donc raison ; c'est la phrase antérieure « en fait c'est implémenté » qui était l'erreur. `pushDebugGroup:`/`popDebugGroup:` passent réellement.

## 4. Cinq racines

1. **Aucun paquet filaire correspondant.** Compteurs, ML, drawable, tensor, ensembles de pipelines, pools de vues : aucun nom de commande dans `wire.rs`. Ajouter une op signifie toucher en même temps l'encodeur invité, le décodeur hôte, le backend Vulkan et l'en-tête C.
2. **Aucun backend côté hôte.** Pipelines tile, tas sparse, inférence ML n'ont aucune implémentation existante.
3. **Certaines sémantiques Metal 4 reposent sur des objets privés Apple.** `MTL4Compiler`, `MTL4Archive`, `MTL4BinaryFunction`, objets de disposition : leur comportement est défini dans le pilote Apple ; un équivalent exige de nouvelles commandes ou la connaissance du format binaire.
4. **Conflit structurel avec le protocole classique.** Metal 4 = « la table lie, les threads planifient, la file soumet » ; le classique = « le slot lie, les groupes planifient, une file ». Ce qui peut être aligné l'est (table→slot, threads→groupe, commit→classique) ; ce qui ne peut pas (threads-per-grid indirect, options de rendu parallèle) n'est pas encodé et n'est pas simulé.
5. **Parfois il ne manquait que le dernier chaînon.** Le ray tracing en faisait partie ; le 12-12 a levé deux chaînons, il en reste un (table de fonctions d'intersection) plus l'optimisation du BUILD en flux de commandes.

## 5. Ce qui manque pour avancer

| Capacité | Où intervenir | Difficulté |
| --- | --- | --- |
| Ray tracing Metal 4 | l'encodeur de build est utilisable ; le paquet gère instances, tas, tampon propre, taille compacte. Restent : ① BUILD/COPY en ops de flux ; ② table de fonctions d'intersection (l'hôte doit d'abord fournir une table appelable et le mapping SBT) | le moment : un blit avant build dans le même tampon impose à terme le flux de commandes (aujourd'hui équivalent par flush différé) ; la table exige d'abord binary function/function handle |
| Compilateur / ensembles de pipelines | nouvelles ops : descripteur → binaire, sérialisation d'ensemble | seconde chaîne de compilation à côté de la classique |
| Compteurs/horodatages (`MTL4CounterHeap`) | op d'horodatage GPU + `vkCmdWriteTimestamp` | conversion de domaine temporel, disposition du resolve |
| Encodeur ML | famille d'ops + backend | totalement vide, aucune base |
| Sparse/placement sparse | tas sparse + commandes de pagination | le modèle VRAM de QEMU doit exprimer les pages non mappées |
| Drawable dans la file Metal 4 | ops de présentation | à unifier avec le chemin classique, sinon deux jeux de timing |

## 6. Vérifier soi-même

```sh
grep -n '@implementation RgfxMTL4' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
grep -n 'COUNTER_HEAP\|MACHINE_LEARNING\|PIPELINE_DATASET\|TENSOR' overlay/crates/reims-vgpu-graphics/src/wire.rs
grep -n 'ACCELERATION_STRUCTURE' overlay/crates/reims-vgpu-graphics/src/wire.rs
ls overlay/guest/bundle/src | grep -i Acceleration
grep -n 'accelerationStructureWithSize' overlay/guest/bundle/src/RgfxMetalDevice+AccelerationStructure.mm
grep -n 'createAccelerationStructure' overlay/guest/bundle/src/RgfxSerializer.cpp
grep -n '@implementation RgfxAccelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'accelerationStructureCommandEncoder' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'RGFX_UNSUPPORTED' overlay/guest/bundle/src/RgfxHeap.mm
grep -n 'compacted acceleration structures' overlay/guest/bundle/src/RgfxCommandObjects.mm
grep -n 'newIntersectionFunctionTableWithDescriptor' overlay/guest/bundle/src/RgfxMetalDevice+Unsupported.mm
```

Sans résultat : la capacité est réellement absente du fil. Avec un résultat mais un refus : elle n'est « pas encore câblée » — le tableau 5 indique la couche manquante.

## État d'implémentation des stubs de ray tracing (état 2026-12-12)

Toutes les conclusions viennent de vrais lancements dans l'invité macOS, pas d'une déduction par compilation.

| Élément | État | Preuve |
| --- | --- | --- |
| quatre points de création | vrais objets | `CREATE: NON_NIL size=8192` |
| `accelerationStructureCommandEncoder` | vrai encodeur (avant nil) | `ENCODER: NON_NIL` |
| `buildAccelerationStructure:descriptor:scratchBuffer:` | envoie réellement `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD` | `BUILD_STATUS: 4` |
| source des sommets côté hôte | octets CPU directs, le tampon partagé n'ayant pas de contrepartie | `HIT_DISTANCE: 1.000` |
| `acceleration_structure<>` dans le kernel compute | vrai touché | `TRACE_STATUS: 4`, `HIT_PRIMITIVE: 0` |
| `copyAccelerationStructure:…` | vrai COPY (fil `0x221`) | passe |
| `refit` / `copyAndCompact` | reconstruction / copie | équivalent, pas optimal |

Sonde de touché : origine (0.2,0.2,1.0), direction (0,0,-1), triangle (0,0,0)-(1,0,0)-(0,1,0) → distance géométrique exactement 1.0, mesuré `1.000`.

**Non implémenté :** `newIntersectionFunctionTableWithDescriptor:` (ajouté le 12-12 : même vocabulaire que les tables visibles, `_pad` = 1 comme type, triangle opaque par mot réservé, liaison via `FUNCTION_TABLE_SET` ; niveau device reste nil, les six points niveau pipeline passent) ; blit→build dans le même tampon (corrigé le 12-12, voir plus bas).

### Deuxième mesure du 12-12 : quatre « trous » sont implémentés

Avec le paquet pilote installé (2 477 744 o) dans l'invité :

| Élément | Sortie | Conclusion |
| --- | --- | --- |
| construction d'instances | `TOP_SIZE: 4608`, `TOP_STATUS: 4`, `HIT_DISTANCE: 1.000`, `INSTANCE_PROVEN` | réel |
| AS sur tampon propre | `NON_NIL`, `OVER_BUFFER_BUILD_STATUS: 4`, `OVER_BUFFER_HIT: 1.000` | réel |
| taille compacte | `COMPACTED_STATUS: 4`, `COMPACTED_SIZE: 65536` | réel |
| AS sur tas | `HEAP_SIZE_SELECTOR: YES`, `HEAP_SIZE: 4160`, `HEAP_AS_DESCRIPTOR: NON_NIL`, `HEAP_BUILD_STATUS: 4` | réel |

Reproduction (invité) : `mtas_inst.m`, `mtas_gaps.m`, `mtas_gaps2.m`, `mtas_heap.m`, via `xcrun clang -fobjc-arc -O0 -framework Foundation -framework Metal`.

### Trou initial : blit puis build dans le même tampon (corrigé le 12-12)

L'ordre était la cause, **pas** l'origine des octets de sommets (test hôte A/B avec `REIMS_BUILD_NO_CPU_BYTES` : même résultat). Deux défauts simultanés : BUILD partait en message immédiat avant le blit ; et la page de mapping CPU n'est jamais réécrite par le GPU, donc pleine de zéros. Correction dans `graphics.rs` + `decode/mod.rs` + `rt_platform/acceleration.rs` : (1) flush après `finish_command_buffer` du tampon ; (2) sommets depuis la copie GPU, octets CPU seulement si le mapping contient de vraies données ; (3) `SHADER_READ` dans la barrière de copie et `HOST_WRITE` pour le chemin CPU.

| Sonde | avant | après |
| --- | --- | --- |
| `mtas_stream` | `-1.000` | `1.000` `STREAM_ORDERED` |
| `mtas_stream2` | `-1.000` | `1.000` `SPLIT_ORDERED` |
| `mtas_stream3` | `-1.000` | `1.000` `S3_ORDERED` |
| `mtas_stream4` / `stream5` | `1.000` | `1.000` |
| `mtas_query` / `mtas_inst` | `1.000` / `INSTANCE_PROVEN` | aucune régression |

Journal hôte : avant `written=false [0.0 × 9]`, après `written=false [0.0,0.0,0.0,1.0,0.0,0.0,0.0,1.0,0.0]`.

### Attention : l'instantané source retarde sur le paquet binaire

`overlay/guest` est l'état 12-08 ; une reconstruction (`make -j6 bundle`) fait régresser les mesures (`HIT_DISTANCE: -1.000`), la réinstallation du paquet ramène immédiatement `1.000`. Donc : mesurer les capacités sur le **paquet binaire**, la branche instance ajoutée dans l'overlay est du code d'essai non vérifié, et la solution propre est d'importer les sources invitées correspondantes du paquet dans l'overlay plutôt que de patcher un instantané périmé.

## 7. Audit des stubs (2026-12-12) : chaque stub confronté à « passe-t-il vraiment ? »

Méthode : tous les `RGFX_UNSUPPORTED` / `return nil;` de `overlay/guest/bundle/src/*.mm` (environ 270) regroupés par message en 48 classes, chaque classe confrontée aux commandes de `wire.rs`, aux branches de `decode/`, au backend Vulkan et aux sondes réelles. Quatre issues :

| Classe | Exemple | Verdict |
| --- | --- | --- |
| ① vraiment absent | tensor, tas de compteurs Metal 4, encodeur ML, sparse/placement sparse, boucle/conditionnel GPU, pipeline tile, ensembles de pipelines, quatre variantes de bibliothèque dynamique, depth bounds et color attachment mapping | zéro commande, aucun backend — stub correct |
| ② déjà opérationnel, seuls certains points invités refusent | tables de fonctions visibles : `SUPPORTS_FNPTR: 1`, `FUNCTION_HANDLE_CREATE` (0x236) / `FUNCTION_TABLE_CREATE` (0x237) / `FUNCTION_TABLE_SET` (0x238), hôte `decode::function_table`, Vulkan `RtFunctionTable` ; les cinq sélecteurs de rendu délèguent depuis 8.1 à `newVisibleFunctionTableWithDescriptor:stage:` (`RgfxRenderPipelineState.mm:1219/1242/1264/1286/1308`, 1559) | ce n'est pas « absent de l'hôte » |
| ③ instantané derrière le paquet | construction d'instances, tas, tampon propre, taille compacte | le paquet passe, l'instantané reste stub |
| ④ stub conditionnel, pas un trou | residency (10, sous `#if RgfxMakesResidencySets`), `kNoMeshes` (27), `function pointers, where the host makes none` | garde de plateforme / précontrôle |

Faux trou trouvé et corrigé pendant l'audit : `supportsRaytracing` répondait toujours NO, `rt_platform/answers.rs` verrouillant `Some(false)` et `device_info.rs::lane()` le forçant **à nouveau**. Corriger un seul endroit ne suffit pas — journal hôte avant : `REIMS_RT: acceleration_structure_enabled true` puis `REIMS_IDENTITY: flags […, 0, 0, 0, 1, …]` ; après retrait des deux verrous : `SUPPORTS_RAYTRACING: 1`, `REIMS_IDENTITY: flags […, 0, 1, 1, …]`. `supportsRaytracingFromRender` resta false et passa à `true` le 12-13 après la sonde de fragment (chapitre 8, 8.12).

## 8. Tables d'intersection et tables visibles de rendu : mesures après ajout (2026-12-12)

Résultat d'abord : **objet, vocabulaire, entrées triangle opaque et liaison dans cinq étages de rendu plus l'encodeur compute passent, sonde PASS.** Dans l'étage de rendu, création, remplissage des handles, liaison et soumission fonctionnent. Restent deux choses, toutes deux dans la couche de traduction vendored : intersecteurs personnalisés (box/curve) et « le shader de rendu lit un slot de table visible ».

### 8.1 Ce qui a changé

Invité (`~/r/guest/bundle/src`) : `RgfxFunctionTable.h/.mm` avec `RgfxIntersectionFunctionTable` (`MTLIntersectionFunctionTable`), `+tableOfPipeline:stage:count:device:serializer:`, `setFunction:atIndex:`, `setFunctions:withRange:`, `setOpaqueTriangleIntersectionFunctionWithSignature:atIndex:` (+ ranges), `gpuResourceID`/`allocatedSize`/`resourceOptions` depuis la réponse ; `setBuffer:offset:atIndex:` journalise seulement. `RgfxSerializer` : `createIntersectionFunctionTable` (`FUNCTION_TABLE_CREATE` avec `_pad` = 1), `setFunctionTableEntriesOpaque` (ID `0xFFFF…FFFF`). `RgfxComputePipelineState.mm` : point d'entrée passé de `RGFX_UNSUPPORTED` à une vraie table. `RgfxRenderPipelineState.mm` : cinq points de table, cinq de handle et cinq de table visible réels. `RgfxCommandObjects.mm` : compute 2 + cinq étages × 2 setters encodent réellement.

Hôte : `wire.rs` `RGFX_FUNCTION_TABLE_OPAQUE = u64::MAX` ; `decode/function_table.rs` découpe `function_table_set` en runs par type (handles → `set_functions`, opaque → `set_opaque_triangles`) ; `core/platform/function_table.rs` + `rt_platform/function_table.rs` + implémentation factice + `metal2vulkan-runtime/src/function_table.rs` (`set_opaque_triangle`, `RESERVED_WORD`).

### 8.2 Mesures (paquet, exe 256 009 216 o)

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

Table visible dans l'étage de rendu (`mtas_vftbind`) : `RENDER_PIPELINE: OK`, `FRAGMENT_HANDLE: OK`, `FRAGMENT_VISIBLE_TABLE: OK`, `TABLE_RID: 170983424`, `COMMIT: COMPLETED`, `RESULT: PASS`.

### 8.3 Les deux points alors ouverts

1. **Intersecteurs personnalisés (box/curve).** Le vocabulaire est utilisable et la liaison passe, mais la couche de traduction traite box/curve en `Unsupported::not_implemented(Feature::IntersectionFunctionTable)` ; seul est accepté « chaque lecteur lit cette table dans l'appel intersect ». La moitié Metal « les candidats triangle sont repris tels quels » est exprimable.
2. **Lecture d'un slot de table visible dans un shader de rendu.** Création, handle, liaison, soumission passent, mais un shader fragment qui lit réellement la table est refusé : `RT identity slot: SlotRef { stage: Fragment, class: Buffer, index: 0 }` / `metal2vulkan-runtime refused it (a render pipeline state with DrawInput { cause: Slot } is not built)`. Sans argument de table : `RENDER_PIPELINE: OK`.

*（Ajout 2026-12-14 : ce point est **corrigé**, voir 8.15 — la runtime n'accepte plus seulement `BufferKind::Buffer`. Le texte ci-dessus reste comme historique.）*

## 8.4–8.16 (suite)

**8.4 Frontend AIR des intersecteurs (12-12, `71a19d3`).** Avant, un MSL avec fonction d'intersection bloquait dès le décodeur AIR (`InvalidInput(InputError { kind: Abi(UnknownKey), at: Metadata { entry: Some("air.intersection") …`). Désormais `air.intersection` est reconnu comme `Named::Intersection`, chaque entrée donne fonction, type de candidat (via `air.bounding_box` / `air.triangle` / `air.curve`) et nombre d'arguments, enregistrés dans `AirAbi::intersection_functions`. Mesure : `box_isect.air → DECODE OK: … isect=1, func=Some("box_isect") kind=BoundingBox params=5` ; `params=5` correspond exactement à `origin / direction / min_distance / max_distance / primitive_id`. C'est « décodé et enregistré », **pas « touche »** : le dispatch d'exécution reste à écrire. À faire : traiter le candidat AABB dans `traverse()` et émettre `OpRayQueryGenerateIntersectionKHR(t)` ; synthétiser l'appel dans la couche canon (`link.rs` a préparé `Candidate { word, def }` et `LinkedName.handle`, il manque la génération bloc/appel/valeur de retour) ; chemin tampon de la fonction d'intersection.

**8.5 Décodage de signature (`6ebc59b`).** `abi::IntersectionFunction::layout()` déduit du type et du nombre d'arguments un `Vec<IntersectionParam>` et un `IntersectionResult { accept, distance }` ; Triangle/Curve et moins de cinq arguments → `None` (refus maintenu). Rectification : le builder SPIR-V **sait** compiler une seconde fonction (`kept_routine` `module.rs:984`, `param` `function.rs:339`, `call` `memory.rs:191`) ; le point ouvert est de compiler le corps de l'intersecteur lui-même — `emit_module` ne prend que le point d'entrée, `EmitCx::for_new_function` est un wrapper du même corps, et `Entry` canonise une seule fonction.

**8.6 Lire vraiment la signature dans l'AIR et laisser passer `Stage::Intersection` (12-12).** Les cinq IDs d'arguments et les champs de résultat sont dans les enfants du nœud `!air.intersection` (résultats d'abord, puis `air.origin`, `air.direction`, `air.min_distance`, `air.max_distance`, `air.primitive_id` avec `air.arg_type_name`, `air.arg_unused`), **pas** dans les attributs d'arguments de fonction (mesuré `attrs=[]`). `intersection_signature()` les lit ; `layout()` ne renvoie `Some` que si les cinq IDs sont exactement ceux d'Apple dans le bon ordre ; réordonnancement, ID manquant, tag manquant → `None`. Mesure `layout=Some(... Origin, Direction, MinDistance, MaxDistance, PrimitiveId ...)`, trois nouveaux tests unitaires. `Stage::Intersection` est désormais dans l'ABI à deux endroits (`stage_bit` → 0, `max_total_threads` → `None`) et laissé passer dans `metal2vulkan` à cinq endroits ; `EXIT=0`, 617 passed / 1 failed (fixtures de validation manquantes, ancien).

**8.7 Base du dispatch : la fonction d'intersection devient « seconde fonction compilable du même module ».** canon : `Entry::function_entry(func, ep)` fournit une vue sur le même ensemble de module avec ses propres `cfg`/`dom` (l'invariant « le module a exactement une fonction de définition » vaut pour la construction d'`Entry`, pas pour les vues). select : `Plan.intersector: Option<Intersector>` avec `select` récursif (la vue met `intersector = None`, donc pas de récursion infinie). emit : `emit_intersection_function()` déclare et compile le second corps avant la fonction d'entrée, le `FuncId` va dans `EmitCx::intersector`. `EXIT=0`, 617 passed / 1 failed ; comportement d'exécution inchangé (toujours `refuse(Feature::IntersectionFunctionTable)`). Restent : émettre la signature en arguments de valeur ; appeler dans la branche AABB (`PrimitiveIndexKHR(query, Candidate)` comme `primitive_id`, `origin/direction/tmin/tmax` de la requête, `GenerateIntersection(distance)` si `accept`) ; lever le refus `mod.rs:1265`. Clarifié : l'ID primitif d'un candidat AABB est légal (`OpRayQueryGetIntersectionPrimitiveIndexKHR` n'exige que `ProceedKHR` = vrai, pas un type triangle).

**8.8 Les trois points traités (12-12).** Signature réelle avec cinq `OpFunctionParameter` et `{ bool accept, float distance }` ; appel dans la branche AABB avec `composite_extract` ; refus retiré. Plus une **barrière d'appel** : `Intersector.word` et `EmitCx::intersector_word` ; la branche AABB lit `InstanceShaderBindingTableRecordOffset` du candidat et n'appelle qu'en cas d'égalité — table vide ou non liée, entrée vide, réservation triangle opaque (1) ou mot étranger n'appellent pas. Nouvelle face SPIR-V : `OpRayQueryGenerateIntersectionKHR` (4475), `builder::ops::ray::ray_query_generate`. Vérification : `mtv-check.sh` Exit 0 ; 617 passed / 1 failed (anciennes fixtures) ; les trois tests `engine_intersector` explicitement ignorés faute de profiles et **non utilisés comme preuve**. Il manque la sonde d'exécution réelle (l'invité compile `[[intersection(bounding_box)]]`, lie le handle en slot 0, tire un rayon sur une structure purement AABB). Tant que la sonde ne passe pas, le point n'est pas « acquis ».

**8.9 Premier point clos : l'intersecteur box touche de vrais primitifs AABB (12-13).** L'ancienne affirmation « les AABB ne rentrent pas dans la BVH » est retirée : avec la couche de validation active, il manquait `VK_KHR_deferred_host_operations` (VUID 01387) ; ensuite les structures AABB sont construites et parcourues (`OUT_CANDIDATE_TYPE=1.0`). Deux causes dans le chemin des candidats : `OpRayQueryConfirmIntersectionKHR` était utilisé pour un candidat AABB (légal seulement pour les triangles ; AABB exige `GenerateIntersection(distance)`), `traverse()` branche désormais sur le type de candidat ; et la géométrie était `OPAQUE`, donc les touchés de boîte n'atteignaient jamais le shader — désormais non opaque, les touchés vont à l'intersecteur, `SkipAABBs` suit `geometry_cull`. Mélanger boîte et triangle dans un même BLAS est interdit (`VUID-VkAccelerationStructureBuildGeometryInfoKHR-type-03792`).

Mesure (exe 256 324 608 o, bundle 2 491 488 o, sans `REIMS_AABB_*`) : `-DSIDED=1` → `OUT_DISTANCE: 1.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_CANDIDATE_TYPE: 2.0`, `INTERSECTOR_RAN: OK`, `HIT_IS_BOUNDING_BOX: OK`, `RESULT: PASS` ; `-DSIDED=0` → `OUT_DISTANCE: 0.000000`, `OUT_CANDIDATE_TYPE: 0.0`, `INTERSECTOR_REFUSAL_HONOURED: OK` ; régression `tri.m` → `D=2.0000 prim=0.0 kind=1.0 geom=0.0`. La distance `1.000000` est la constante écrite dans l'intersecteur (la face de la boîte serait à 2.0/3.0), donc elle ne peut venir que de sa valeur de retour ; `OUT_CANDIDATE_TYPE=2.0` est `bounding_box` de Metal. Restent : modèle de signature Triangle/Curve, chemin tampon, `supportsRaytracingFromRender`, niveau objet.

**8.10 Deuxième point clos : chemin tampon de l'intersecteur (12-13).** Chaîne : invité `setBuffer:offset:atIndex:` → `RGFX_CMD_FUNCTION_TABLE_SET_BUFFER` (n° 578 ; 772 est refusé par la porte du kext, il faut 513..751) → kext → hôte `function_table_set_buffer` → slot synthétique 30 (`INTERSECTOR_ARGUMENT_SLOT_BASE`, décroissant, doit être `< BUFFER_SLOTS = 31`) → liaison au dispatch → le shader lit `scale[0]`. Trois blocages réels : placement du push (le plan de l'intersecteur passe par `Stage::Intersection`, `push::window` renvoie `(0,0)` → récursion dans sa propre adresse de bloc d'arguments ; placement fusionné + filtre `ArgumentTableAddress`), la runtime refuse le placement `Stage::Intersection` (`pipeline.rs`, désormais accepté), l'objet table ne stocke pas l'argument buffer (`argument_objects: Mutex<BTreeMap<u64, RtObj<RtBuffer>>>`, liaison dans les deux bras `SetVisibleFunctionTable`).

Mesure (`boxbuf.m`, exe 257 727 488 o) : `OUT_DISTANCE: 3.000000` (constante de la table liée ; la face de la boîte serait 1.0/2.0), `OUT_PRIMITIVE_ID: 0.0`, `OUT_TYPE: 2.0`, `OUT_ENCODER_SCALE: 7.0`, `INTERSECTOR_BUFFER_READ: OK`, `RESULT: PASS`. Limite : index 0 seulement (`checked_sub` saute >0), et `[[buffer(30)]]` dans le shader entre en collision sans détection.

**8.11 Troisième point clos : intersecteur triangle (12-13).** Signature officielle : `bool f(uint primitive_id, uint geometry_id, float2 barycentric, device X *bufs)`, retour `bool`, **sans distance** (c'est la requête qui la porte) ; `geometry_id` optionnel (mesuré `params=3, roles=[PrimitiveId, Barycentric]`) ; `opaque=YES` saute l'intersecteur (doc Apple, WWDC20 10012, WWDC21 10149). ABI : `IntersectionParam::GeometryId` et `Barycentric` ; `layout()` Triangle exige une **sous-séquence** strictement croissante de `[PrimitiveId, GeometryId, Barycentric]`, `params >= len`, `accept=true && distance=false`, sinon `None`. Le premier essai « préfixe strict » a échoué sur la machine (`layout=false`, `INTERSECTOR_RAN: FAIL`, `OUT_ISECT_COUNT: 0`, mais `TRIANGLE_HIT: OK`) ; la trace `RT isect plan:` a montré les rôles réels et la sous-séquence a débloqué. Émission générique sur `i.ep.params` ; `traverse` branche par type et n'appelle que pour un candidat triangle avec `PrimitiveIndexKHR` / `GeometryIndex` / `Barycentrics`. Deux autres murs : `select_param` ignorait `ParamRole::IntersectionArgument` (`Invariant: an acceleration structure without its role`), et `triangles()` était `OPAQUE` (`OUT_ISECT_COUNT: 0.0`) — désormais non opaque.

Mesure (`triisect.m`, exe 257 674 240 o, bundle 2 491 536 o) : `OUT_DISTANCE: 2.000000`, `OUT_PRIMITIVE_ID: 0.0`, `OUT_TYPE: 1.0`, `OUT_BARY_X/Y: 0.250000`, `OUT_ISECT_COUNT: 2.0`, `OUT_REJECT_DISTANCE: 0.000000`, `REJECT_TYPE: 0.0` ; sept assertions OK, `RESULT: PASS`. Journal hôte : `RT isect plan … kind=Triangle params=3 roles=[PrimitiveId, Barycentric] accept=true distance=false layout=true` → `chosen=true` → `RT isect: merged=Some(f4)` → `emitted` → `RT traverse: call=true table=true`. Restent : `IntersectionKind::Curve`, `supportsRaytracingFromRender`, niveau objet.

**8.12 Quatrième point clos : rayons dans la pipeline de rendu (12-13).** Sonde `fragrt.m` (triangle plein écran, 1×1 pixel, `fragment float4 f_ray(primitive_acceleration_structure accel [[buffer(0)]])` tire un rayon et écrit la distance) : déjà passée avec l'**ancien exe drapeau 0** (`PIXEL: R=1 G=255 B=0 A=255`, `FRAG_RAY_HIT / FRAG_RAY_DISTANCE / RENDER_PASS_COMPLETED OK`) — la chaîne n'a jamais bloqué, seule la réponse. Puis la réponse a changé : `answers.rs` `supports_raytracing_from_render = Some(facts.raytracing)` avec test unitaire, `device_info.rs::lane()` le retire de la liste forcée. Mesure (exe 257 691 648 o) : `SUPPORTS_RAYTRACING_FROM_RENDER: 1`, `PIXEL R=1 G=255`, `RESULT: PASS`. Au passage, une vraie régression corrigée : le point d'appel dans `traverse` ajoutait **toujours** le fat pointer de slot d'arguments, empêchant l'intersecteur box à cinq arguments de compiler (`Internal(Build)`) ; désormais via `EmitCx::intersector_own`. Les quatre sondes (boxone deux variantes, boxbuf, triisect, fragrt) passent. Restent : niveau objet, quatre drapeaux fermés, pas de sonde d'intersecteur en fragment.

**8.13 Cinquième point clos : primitifs curve et intersecteur curve (12-13).** Deux trous indépendants : géométrie et intersecteur. Signature : `accept_intersection` sans distance, plus `curve_parameter` ; `intersection_type::curve` = **3**. Invité : SDK trop ancien — descripteur via `NSClassFromString` + KVC, l'encodeur reconnaît les curves via `respondsToSelector:@selector(controlPointBuffer)` ; nouvelle commande `RGFX_CMD_ACCELERATION_STRUCTURE_BUILD_CURVES 0x224` (7×u64 + 11×u32 + réservé, 112 octets, sinon E0277 à cause du padding) ; `rgfxASTriangles` ajoute `segmentCount * 256` (sinon 4096 o seulement, visible comme `CURVE sizes=4198400`). Hôte : `rt_platform/curve.rs` (`SAMPLES=9`, `SIDES=6`, 96 triangles par segment, Linear/Bezier(3,4)/CatmullRom(4)/B-Spline(3,4), rayon par la même fonction de base, tangente numérique, repère orthogonal, sortie en triangle soup). Vrai défaut : la première version émettait 54 sommets par anneau en déclarant 288 → seuls les 54 premiers servaient (`OUT_HIT=0`) ; triangle soup → `OUT_DIST=1.7500`. Intersecteur : `IntersectionParam::CurveParameter`, `CURVE = [PrimitiveId, GeometryId, CurveParameter]`, `air.curve_parameter` reconnu ; `curve_candidate()` calcule `seg = prim/96`, `rem = prim%96`, `quad = rem>>1`, `ring = quad/6`, `half = rem&1`, `f = half==0 ? bary.y : bary.x+bary.y`, `t = (ring+f)/8` ; deux endroits amont refusant explicitement les curves (`mod.rs` `if t.curve_data { return Err(...) }` et `canon/intersector.rs::plan` filtre `BoundingBox | Triangle`, sinon `chosen=false`). Deux vrais défauts : `committed()` renvoyait toujours le type 3 pour une curve, même sans touché (désormais seulement sur commit réel), et l'ID primitif était le numéro de triangle Vulkan (47) au lieu du segment (désormais division par 96) ; en plus le candidat était lu avec `true` (sens commit), donc `curve_parameter` valait toujours 0.

Mesure (exe 257 728 512 o, bundle 2 495 872 o). `curvebuild.m` : `CURVE sizes=20480`, `RGXCURVE posted=1 segments=1 points=2 components=3 basis=2`, `OUT_HIT=1.0 OUT_DIST=1.7500 OUT_PRIM=47.0` ; journal hôte `RT curves: segments=1 basis=2 points=2 tris=96 bytes=648`. `curveisect.m` : `OUT_DISTANCE 1.750000`, `OUT_PRIMITIVE_ID 0.0`, `OUT_TYPE 3.0`, `OUT_CURVE_PARAM 0.500000`, `OUT_REJECT_DISTANCE 0.0`, `OUT_REJECT_TYPE 0.0`, `OUT_ISECT_SEGMENT 0.0`, `OUT_ISECT_COUNT 3.0`, `OUT_ISECT_PARAM 0.500000`, huit assertions OK, `RESULT: PASS`. Régression complète avec le même exe : les six sondes PASS. Position : distances et segments relèvent de la **précision de tessellation** (9×6, tubes linéaires), pas de valeurs analytiques exactes ; `type` = 3 ne vaut que parce que l'invité pose une géométrie curve par BLAS ; `curveType=Flat`, embouts et mapping multi-géométries restent ouverts.

**8.14 Sixième point clos : sémantique de table au niveau objet (12-13).** Metal additionne offsets d'instance et de géométrie (Apple `intersectionFunctionTableOffset`) ; Vulkan ne renvoie que la moitié instance via `InstanceShaderBindingTableRecordOffset` (sans effet fonctionnel pour les ray queries) — **la moitié géométrie doit être ajoutée par la couche de traduction**. Hôte : `AccelerationStructure.table_offset` (`AtomicU32`), `build_triangles`/`build_aabbs` avec offset de géométrie, `build_instances` avec `tables: &[u32]` et `table = instance_offset + geometry_table`, limite `0x00ff_ffff` sinon refus, `Packed24_8::new(table, flags)` ; trois couches de trait et le fil transmis (tri 80 o, box 40→48 o, curve 13→14 u32), `PendingBuild.table_offset`, `geometry_tables: Mutex<HashMap<u64,u32>>`. Invité : `intersectionFunctionTableOffset` à trois endroits, curve protégé par `respondsToSelector`.

Sémantique objet : la branche triangle de `traverse()` appelait **toujours** `fb.call`, alors que `intersector_bound()` (lignes 476–505) existait et **n'était jamais appelée** — une table vide appelait donc quand même. Désormais `reached = triangle && intersector_bound(...)` ; sans table, l'ancien comportement demeure (aucune entrée à examiner).

Mesure (`insttable.m`, un dispatch par trace) : `RT inst record: instance=1 geometry=0 entry=1`, `instance=0 geometry=1 entry=1`, `instance=0 geometry=0 entry=0` ; `A_INSTANCE_OFFSET: distance 2.000000 calls 1.0`, `B_GEOMETRY_OFFSET: 2.000000 calls 1.0`, `C_NO_OFFSET: -1.000000 calls 0.0`, `RESULT: PASS`. C montre qu'une entrée vide n'appelle plus et ne produit aucun candidat. Régression complète PASS.

**Erreur d'appréciation retirée (sans échappatoire) :** l'ancienne phrase « seul le premier site intersect d'une invocation appelle l'intersecteur » est **fausse**. Mesuré avec `k_two` / `k_miss_hit` : `MISS_THEN_HIT: miss -1.00 hit 2.00 calls 1.0`, `TWO_SITES_SAME_TABLE: 0.0 / 2.0`, `TWO_SITES: first 2.00/0.0 second 2.00/2.0`, `TWO_SITES_SWAPPED` suit l'ordre de liaison. Les sites suivants ne sont pas supprimés. Le vrai problème est le slot d'argument buffer : un seul slot synthétique par dispatch (`INTERSECTOR_ARGUMENT_SLOT_BASE = 30`, `< BUFFER_SLOTS = 31`), plusieurs tables liées s'écrasent — **limite de conception du slot unique**, pas « pas appelé ». La résolution exigerait « 30 + k » avec branchement par ID de table, un `BUFFER_SLOTS` plus grand et l'ID dans le setter invité.

**8.15 Deuxième point clos : lecture des tables visibles dans l'étage de rendu (12-13).** Cause : `render.rs` n'acceptait que `buffer.kind == BufferKind::Buffer`, donc les tables visibles et d'intersection (« buffer readonly au vocabulaire u32 ») tombaient, et la pipeline était refusée avec `DrawInput { cause: Slot }`. Correctif : retirer le `if`, accepter les trois `BufferKind` comme buffers readonly dans le descripteur. Sonde `fragtable` (`visible_function_table<int(int)> ft [[buffer(0)]]`, `is_null_visible_function_table`) : `RENDER_PIPELINE: OK`, `TABLE: OK`, `COMMIT: COMPLETED`, `PIXEL R=255 G=0 B=0`, `TABLE_READ: OK`. `insttable` dans le même lancement : aucune régression (`A` 2.0/1, `B` 2.0/1, `C` -1/0).

**8.16 Huitième point : plusieurs tables avec leurs propres arguments d'intersecteur dans un dispatch (frontière d'architecture, 12-13).** Metal lie les arguments à l'objet table, donc le moment de l'appel décide des données lues. Cette couche ne peut pas faire cette moitié. Sept tentatives : (1) tirer le slot des deux côtés → `calls 0` ; (2) l'hôte lie 29 → `DEVICE_LOST at vkQueueSubmit2` ; (3) instrumentation → `table_slot=Some(3) slot=27` mais aucun `RT table bind` ; (4) offsets de 16 octets → A/B `calls` 1→0, C 0 ; (5) buffer de packing (scratch hôte, pas de 4096) → `calls 0`, l'intersecteur écrit dans le scratch et ne voit pas la réécriture de `ctl` invité ; (6) huit slots synthétiques → pipeline debout mais `BLAS_BUILD_0/1 FAILED`, `device … was lost at vkWaitSemaphores`, car `memory/plan.rs` ne place que les arguments **référencés** ; (7) table de huit éléments → refus à `cause: ArgumentTable`, `location: Function { func: "tri_isect", block: 0, inst: 0 }`, la planification exigeant « argument = racine de 8 éléments » et `lower/access/buffer_table.rs::table_operand` n'autorisant que l'accès par index.

Conclusion : le modèle « un argument ↔ un slot, arguments référencés seulement » avec `count != 1` → `AccessCause::BufferArray` est la frontière. Deux directions propres à long terme : ① `VK_KHR_buffer_device_address` (`PhysicalStorageBuffer`, mais bascule tous les pointeurs de « slot+offset » vers des adresses hôte 64 bits, avec effet sur visites, atomiques, copies, replay ICB et les six points acquis) ; ② zone de fusion côté hôte avec synchronisation copy-in/copy-out.
