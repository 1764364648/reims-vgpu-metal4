Languages: [中文](results.md) · [English](results.en.md) · [日本語](results.ja.md) · [한국어](results.ko.md) · [Deutsch](results.de.md) · [Español](results.es.md) · **Français**

# Détail des mesures

Les chiffres publics n'utilisent que **Geekbench 7** (la raison est en fin de fichier, « Pourquoi les chiffres publics n'utilisent que Geekbench 7 »).
Les sections Geekbench 6 ci-dessous restent comme relevé de ce jour-là et ne sont jamais mélangées avec GB7.

## Deux mesures sur cette machine

| Passe | Date | Conditions | Score Metal |
| --- | --- | --- | --- |
| 1 | 2026-12-10 | hôte sous charge quotidienne normale | 109 598 |
| 2 | 2026-12-10 | hôte fraîchement redémarré, VM seule | 133 342 |

Hausse : `(133342 - 109598) / 109598 ≈ 21.7%`

## Informations système à l'exécution (2ᵉ passe)

| Champ | Valeur |
| --- | --- |
| Type de score | Geekbench 6.5.0 for macOS AVX2 · Metal Score |
| Operating System | macOS 26.7.3 (Build 25G342) |
| Model | iMac (27-inch Retina Mid 2020) |
| Model ID | iMac20,1 |
| Motherboard | Acidanthera Mac-CFF7D910A743CAAF iMac20,1 |
| Envoi | December 10 2026 02:20 PM |

## Côté Apple pour comparaison (Geekbench 6 Metal)

| Puce | Cœurs GPU | Score | Source |
| --- | --- | --- | --- |
| M5 | 10 | 78 872 / 78 113 ; moyenne Notebookcheck 75 932 (plage 74 568–77 007) | pages de résultats Geekbench / Notebookcheck |
| M6 | 12 | 94 273 (MacNerd, GB6.7.1) ; 96 729 (bibliothèque Geekbench, GB6.5.0) | macnerd.xyz / browser.geekbench.com |
| M5 Pro | 20 | 135 924 (moyenne officielle) ; 137 187 (Notebookcheck) | Geekbench / Notebookcheck |
| M5 Max | 32 | 193 938–195 085 | pages de résultats Geekbench |
| M5 Max | 40 | 222 275 / 219 787 | pages de résultats Geekbench |

## Données à ne pas mélanger

- **Geekbench 7** : M6 GPU Metal 80 624 / 89 613 ; M5 Pro 137 117 ; M6 OpenCL 57 560. Version différente, impossible de la mettre dans le même tableau que GB6.
- **OpenCL vs Metal** : sous Windows natif, la 5060 Ti obtient en GB6 OpenCL 146 658 / 165 722 / 162 519 (moyenne 16 Go environ 148 626, 8 Go environ 141 028). Même carte, autre API : simple repère d'ordre de grandeur.
- Les valeurs Vulkan 140 147 / OpenCL 146 234 de l'article de presse du jour du lancement ne sont pas davantage comparables directement.

## Manques connus

- Les sous-scores complets matériel/GPU de la 2ᵉ passe n'ont pas encore été recopiés un par un.
- Aucune passe CPU seule n'a été faite (Geekbench CPU et Metal sont deux pipelines indépendants).

## Geekbench 7 Metal (2026-12-11)

Même invité (hôte Windows + WHPX, macOS 26.7.3 25G342 / iMac20,1, 8 Go, 6 vCPU, 2560×1440), même build, `-M q35,sata=off,pic=off` :

| Conditions | Score Metal |
| --- | --- |
| référence (paramètres de démarrage d'origine) | 109 846 |
| référence + `REIMS_MAC_SINGLE_ROUND=1` | 111 130 / 110 372 / 110 107 |
| référence + idem, répété | 108 852 |
| `pic=off` | 110 309 / 111 043 / 111 029 / 111 201 / 111 420 / 111 486 (moyenne 111 081) |
| `pic=off` + 8 vCPU | 111 504 / 109 912 |

Tous les échantillons du même code tombent entre 108 852 et 111 504, une bande de bruit d'environ ±1,1 %.

Côté Apple pour comparaison (Geekbench 7 Metal) : M5 Pro 20 cœurs 141 336 ; MBP16 (18 cœurs) 138 052 ; MBP14 (15 cœurs) 125 833 ; M6 80 624 ; M4 10 cœurs 54 630 ; M5 Max 235 302. En GB7, 100 000 vaut à peu près une RTX 4060 native.

Données d'exécution dans la fenêtre de la mesure (pour situer le goulot) : le GPU n'est occupé qu'à 10–11 %, `presents` 3,7–7,1/s, pas un seul `waits ≥ 5 ms`, vCPU invité 39–64 %, notre propre code seulement 4–14 %. Le score est donc limité par la pile Metal de macOS dans l'invité (compilation PSO/shaders et encodage des commandes), pas par les chemins exit, interruption ou present de l'hôte.

## Les quatre chiffres de la clôture du jour

Même build, mêmes paramètres, du matin au soir :

| Conditions | Score Metal | Remarque |
| --- | --- | --- |
| référence (`-M q35,sata=off,pic=off`, 6 vCPU, `REIMS_MAC_SINGLE_ROUND=1`) | 113 939 | la référence de travail de ce jour |
| état final de la configuration (idem) | 114 914 | valeur maximale au moment d'arrêter le réglage |
| même build, sans épinglage de cœurs | **117 956** | record de cette machine |
| tout le processus épinglé sur 0x555 | 101 215 | 14,2 % de moins que sans épinglage ; masque restauré à 4095 |

La dernière ligne est une contre-épreuve, pas une optimisation : épingler tout QEMU sur 0x555 fait chuter le score de 14,2 %,
ce qui veut dire que l'épinglage est une perte nette sur cette machine. 117 956 a été mesuré **sans épinglage** ;
l'épinglage ne reste dans le tableau que comme expérience de contrôle.

## Pourquoi les chiffres publics n'utilisent que Geekbench 7

La veille, Geekbench 6.5.0 a été lancé deux fois : 109 598 avec l'hôte sous charge quotidienne,
133 342 après redémarrage avec la seule VM. Entre les deux, **aucune modification de code** ;
les 21,7 % d'écart venaient entièrement de l'état de l'hôte à ce moment-là. Un lecteur ne peut pas reproduire cela,
donc le citer comme résultat de publication ferait dépendre la conclusion de la chance de ma machine ce jour-là.

Geekbench 7 est d'une autre nature : à build et paramètres identiques, les échantillons du
même code tombent entre 108 852 et 111 504, une bande de bruit d'environ ±1,1 %, reproductible ; les échantillons
de clôture du jour 113 939 / 114 914 / 117 956 ont aussi été mesurés sur ce build. C'est pourquoi seuls les GB7 sont rapportés ici,
les deux chiffres GB6 restant dans le texte avec la mention explicite qu'ils ne peuvent pas partager un tableau avec GB7.
