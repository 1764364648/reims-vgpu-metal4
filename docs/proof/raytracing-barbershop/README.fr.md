# Preuve de tracé de rayons : Blender Cycles rend Barbershop en 2K sur le GPU virtuel

C'est la preuve que **le tracé de rayons sur cette machine produit réellement une image**: un rendu de qualité professionnelle en 2560×1440, avec la trace complète de son exécution dans le terminal graphique de l'invité.

## Quel logiciel a généré cette image

- **Moteur de rendu** : Blender 4.2.23 LTS (build `d0cbe84903e8`, 2026-07-21), moteur de tracé de chemins **Cycles**.
- **Périphérique** : dans l'invité, Cycles active exactement un périphérique de calcul, le GPU virtuel. Le terminal rapporte `DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL` : le calcul passe par **Metal**, le GPU est déclaré `AMD - GeForce RTX 5060 Ti`, 7,7 Go de VRAM, `Metal Support: Metal 4`. Deux morceaux de cette chaîne passent pour des fautes : le `AMD -` devant le nom du GPU est le préfixe de constructeur rapporté par le pilote, partie du nom, et il ne peut pas être retiré ; le `AMD Ryzen 5 9600X` côté CPU est la chaîne de modèle du processeur de l'hôte qui s'est glissée dans la liste des périphériques. Dans les informations système de l'invité s'affiche un nom de modèle Intel, car seul le nom Intel que `-cpu` donne à macOS est accepté ; aucun autre ne convient.
- **Scène** : l'intérieur **Barbershop** de Bitterli, `barbershop_interior.blend`, 287 574 804 octets. C'est la scène lourde classique dont la communauté du rendu se sert pour mettre à l'épreuve les moteurs de tracé de chemins : 1819 objets, 559 267 triangles.
- **Réglages** : 2K (2560×1440), 128 spp, Cycles GPU, `max_bounces=12`, débruitage activé, sortie PNG.

## Pourquoi cette image prouve le tracé de rayons

Un pipeline de rastérisation ne peut pas produire ce que contient cette image ; seul le tracé de chemins (tracé de rayons) le donne :

- **réfraction et reflets spéculaires** dans le verre du comptoir et les flacons ;
- **réflexions floues** sur le parquet ciré et les instruments métalliques ;
- **diffusion de couleur (éclairage global)** parce que la lumière du jour entrant par la fenêtre rebondit sans cesse sur les murs, le sol et le mur de photos ;
- **ombres douces et ombres de contact** entre des objets très rapprochés ;
- les rangées de photos teintées par la lumière indirecte, et la baisse naturelle de profondeur de champ au fond.

Avec n'importe quel chemin raster, ces phénomènes ne sont pas « un peu faux » : ils sont absents. Par définition, ils exigent de lancer un rayon jusqu'à une intersection puis de le diffuser selon le matériau.

## La commande telle qu'elle a été saisie (dans la fenêtre Terminal de l'invité)

```
cd $HOME/r/bb && date && BL_FILE=$HOME/r/bb/barbershop_interior.blend \
  BL_OUT=$HOME/r/bb/barbershop_2k.png BL_W=2560 BL_H=1440 BL_SPP=128 \
  /Applications/Blender.app/Contents/MacOS/Blender -b --python $HOME/r/bench/heavy_render.py \
  2>&1 | tee $HOME/r/bb/barbershop_2k_run2.log | grep --line-buffered -E 'Sample (8|32|64|128)/|Saved:|^Time:|RENDER_SECONDS|OUT_SIZE|DEVICES|SCENE_STATS|Finished'
```

À noter : la commande a été exécutée **dans la fenêtre de terminal graphique de la machine virtuelle**, qui affiche le texte de la commande et la sortie en direct, pas tapée en SSH depuis l'hôte en ne lisant que le journal.

## Valeurs brutes imprimées par le terminal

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

## Vérification du livrable

| Élément | Valeur |
| --- | --- |
| Fichier | `barbershop_2k.png` |
| Résolution | 2560 × 1440 |
| Taille | 4 597 878 octets |
| Échantillons | 128 spp, Cycles, un seul périphérique GPU Metal, `max_bounces=12`, débruité |
| Durée | `RENDER_SECONDS 115.78` (échantillonnage `Time: 01:55.58`) |
| SHA-256 | `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` (calculé séparément dans l'invité et sur l'hôte, identique) |
| Fichier de scène | `barbershop_interior.blend`, 287 574 804 octets, SHA-256 `95972b56180462cac47ec82f3a755bd9111ec18ca37a6196a319c013db994130` |
| Journal | `run.log`, 211 168 octets, MD5 `66f6bfe93fe6e786fdc64cdb1e1a33c4` |

## Captures (photos d'écran de la fenêtre QEMU, prises sur l'hôte)

- `terminal-command.jpg` : haut de la fenêtre, la commande et l'heure de départ 02:20:00 CST.
- `terminal-result.jpg` : la même fenêtre au même écran, la commande en haut, `Sample 128/128 Finished`, `Saved`, `Time 01:55.58`, `DEVICES`, `SCENE_STATS`, `RENDER_SECONDS 115.78`, `OUT_SIZE 4597878` en bas.
- `preview.jpg` : l'app « Aperçu » de l'invité montrant `barbershop_2k.png`, nom de fichier visible dans la barre de titre.

![Barbershop 2K: Blender 4.2.23 LTS Cycles on the Metal virtual GPU](barbershop_2k.png)

![Guest graphical terminal: the command as typed, start time 02:20:00 CST](terminal-command.jpg)

![Same terminal window: Sample 128/128 Finished, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](terminal-result.jpg)

![Guest Preview showing barbershop_2k.png, filename in the title bar](preview.jpg)

Toutes les captures viennent de l'hôte sur la fenêtre QEMU, pas de l'intérieur de l'invité, et ne sont pas des visuels d'emprunt.

## Également consigné : la scène plus lourde bute sur la capacité de VRAM, pas sur le ray tracing

La plus grande scène d'intérieur du serveur de démos de Blender, `loft.blend` (561 122 088 octets), a été téléchargée et essayée. Au chargement, elle a culminé à **8,8 Go**, au-delà des 7,7 Go de VRAM de ce GPU virtuel ; arrivée à `Sample 0/128`, l'usage CPU est tombé à 0 % et le journal s'est figé cinq minutes, d'où l'arrêt du processus. **La cause est la capacité de VRAM, pas l'implémentation du ray tracing** : la carte fait 8 Go et l'invité en voit 7,7 Go, insuffisants pour la géométrie plus le BVH de cette scène. Avec le même pilote, la même machine et le même jour, Barbershop (6,6 Go en pointe) a terminé les 128 spp et produit l'image ci-dessus. Une carte avec plus de VRAM ferait tourner cette scène sans changer une ligne de code. C'est une observation, pas une conclusion à citer.

## Portée (à lire en même temps)

**Tous les résultats ci-dessus ont été vérifiés sur une seule configuration** : invité macOS x86-64 sous QEMU + reims-vgpu (macOS 26.7.3 / 25G342), GPU virtuel déclaré `AMD - GeForce RTX 5060 Ti`, 7,7 Go de VRAM, Metal 4, 6 vCPU (CPU de l'hôte : AMD Ryzen 5 9600X) et 8 Go de RAM dans l'invité, hôte Windows 11 + WHPX.

Aucune garantie que d'autres machines, d'autres GPU, d'autres versions de pilote ou d'autres scènes fonctionnent pareil ; avec moins de VRAM ou de RAM, la mémoire vidéo manquera très probablement et cela se figera juste après la construction du BVH, comme `loft` ci-dessus. Pour reproduire, amenez d'abord la VM et le pilote dans le même état que décrit dans `docs/benchmarks-windows/method.md`.
