Languages: [中文](compile-cache.md) · [English](compile-cache.en.md) · [日本語](compile-cache.ja.md) · [한국어](compile-cache.ko.md) · [Deutsch](compile-cache.de.md) · [Español](compile-cache.es.md) · **Français**

# Cache de compilation : ne plus recompiler à froid à chaque redémarrage

## Le problème

Sponza 2K / 256 spp demande environ 80 secondes dans la machine virtuelle, mais le premier lancement après chaque redémarrage dépasse 240 secondes. Le temps supplémentaire part entièrement dans la compilation des shaders. Le rendu lui-même n'est pas le goulot.

## Trois causes

**1. Le script de démarrage déplaçait lui-même le cache.** `restart.ps1` renommait avant chaque démarrage `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt` en entier en `rt-old-75`, jetant du même coup `stages/` (artefacts du compilateur) et `pipelines-<UUID>` (cache de pipelines du pilote) : on repartait donc de zéro chaque fois.

**2. La formule de quota de la branche Windows de l'amont était défectueuse.** Dans `os/compile_helper/windows.rs` :

```rust
let charged = status.ullTotalPageFile.saturating_sub(status.ullAvailPageFile);
(status.ullAvailPhys).min(status.ullTotalPhys.saturating_sub(charged))
```

`charged` est la charge validée (pagefile inclus, mesuré 43,2 − 6,5 = 36,7 Go), supérieure aux 31,2 Go de mémoire physique, donc `ullTotalPhys.saturating_sub(charged)` sature à 0. Résultat : room = 0 MiB et cap = 0 MiB pour le helper, tué au démarrage par `OverRoom { bytes: 1208320, cap: 0 }` ; tout retombait sur la compilation directe dans le processus principal, 325 secondes à froid.

On prend désormais la limite de validation (total du pagefile) comme soustrahend :

```rust
(status.ullAvailPhys).min(status.ullTotalPageFile.saturating_sub(charged))
```

room passe à 4832 MiB, cap à 3072 MiB, et les dix helpers se terminent normalement (pic 1560 MiB).

**3. Le quota de sièges ne suffisait que pour un helper.** `seat_cap` est passé de `(0, Some(room)) => ceiling.min(room)` à `Some(room) => ceiling.min(room / 2)` pour que deux helpers puissent s'asseoir côte à côte. En mesure, le compteur `takes a seat beside` est resté à 0 (l'invité attend de façon synchrone le retour de `newComputePipelineState`, l'hôte ne tient qu'un SPIR-V à la fois), la parallélisation n'a donc pas pris ; le changement lui-même est inoffensif et reste.

## Données

| Situation | Durée |
| --- | --- |
| compilation directe, défaut de quota non corrigé (cap 0) | 325 s |
| chaîne de helpers, premier remplissage à froid après correction du quota | 324,81 s |
| même exe, deuxième fois (cache chaud) | 83,66 s |
| premier lancement après redémarrage avec stamp modifié | 84,58 s |
| nouvelle vérification | 98,80 s |
| remplissage à froid le plus récent | 101,84 s (Sample0 6,57 s) |

Décomposition par stage (stages effacés, cache du pilote conservé) : dix remplissages totalisent 4,84 s, dont device (compilation ISA NVIDIA) 0,56 s, compile (metal2vulkan construit le SPIR-V) 1,58 s, le reste (démarrage des helpers/tuyaux/écriture) environ 2,7 s ; un échantillon de weight 514780 totalise 613 ms, de weight 190132 totalise 362 ms.

Conclusion : le premier remplissage coûte une centaine de secondes (démarrage des helpers compris), ensuite le premier lancement après redémarrage de la même version se stabilise entre 85 et 100 secondes, le rendu pur autour de 80. L'écart restant vient surtout de la première compilation ISA côté pilote, on n'y peut rien.

## Modifications de script

`scripts/restart-cache.ps1` :

- utilise la date de modification d'`opencore.qcow2` comme stamp ; si la version n'a pas changé, le répertoire `rt` est conservé (plus de `rt-old-75`).
- en le conservant, `stages/` et `pipelines-*` sont rafraîchis vers `rt-cache-backup`.
- si le répertoire `rt` a été effacé ou n'existe pas, restauration depuis la sauvegarde puis démarrage.
- changer seulement l'exe n'efface pas le cache des stages ; seul un opencore différent compte comme nouvelle version.

## Paquet de cache

`stages/` 10 fichiers 32 Mo + `pipelines-<UUID>` 4 Mo, 35 Mo compressé :

https://aka.doubaocdn.com/s/h7DMGa7x3i

Il suffit de le décompresser dans `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt\` pour sauter la première compilation à froid. `pipelines-*` est lié à l'UUID du GPU et à la version du pilote, donc il s'invalide seul après changement de carte ou mise à jour du pilote (pas de plantage, juste une recompilation) ; `stages/` est adressé par contenu et utilisable d'une machine à l'autre.

## Patch

`patches/compile-cache.patch` en deux endroits, sur `crates/reims-vgpu-vulkan` :

```
git apply -p1 patches/compile-cache.patch
```

Ensuite recompiler avec `cargo xtask dist` et remplacer l'exe et `reims-vgpu-compile.exe`.
