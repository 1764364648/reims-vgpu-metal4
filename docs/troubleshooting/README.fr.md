# Comment demander quand ça casse : d'abord récupérer les journaux (trois étapes les plus rapides)

**Ne décrivez pas d'abord le symptôme — donnez les journaux.** Avec des journaux, je désigne immédiatement la couche en cause (backend Vulkan hôte / protocole de fil / pilote invité / l'application elle-même) ; sans eux, c'est de la devinette. Les trois étapes sont classées par rapidité ; donnez-en le plus possible.

## Étape 1 : journal côté hôte (Windows, une seule commande)

Le script de démarrage redirige déjà stdout/stderr de QEMU vers `D:\ReimsGo\qemu-launch.log`, le journal est donc toujours là. Pour un journal de pilote plus détaillé, définissez la variable avant de lancer :

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # 'trace' est le plus détaillé, et le plus volumineux
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Joignez `host-tail.log` ; si l'écart entre la reproduction et la panne est court, envoyez plutôt le `qemu-launch.log` complet.

## Étape 2 : journal côté invité (macOS, l'une des deux options)

Le plus simple, un seul fichier à envoyer (mot de passe administrateur requis) :

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Texte seul, sans archive groupée :

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` est un fichier unique : joignez-le directement ; `rgfx-client.log` est du texte brut, facile à coller dans le message.

## Étape 3 : la commande réellement exécutée

Ajoutez `2>&1 | tee run.log` à toute commande de rendu, de sonde ou de repro d'application : la commande et sa sortie tiennent alors dans un seul fichier. Comme la preuve de tracé de rayons de ce dépôt, une commande montre à la fois « ce qui a été lancé » et « ce qui en est sorti » :

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

## Envoyez ces quatre éléments, il ne reste généralement plus rien à demander

1. Configuration : sortie de `system_profiler SPDisplaysDataType` dans l'invité (nom du GPU, version de Metal, VRAM), plus CPU / RAM / version de Windows de l'hôte ;
2. `host-tail.log` ou le `qemu-launch.log` complet ;
3. `rgfx.logarchive` ou `rgfx-client.log` ;
4. Étapes de reproduction : chaque commande du démarrage à la panne, réduite à la plus petite scène possible (plus la scène est petite, plus le diagnostic est rapide).

Avec ces quatre éléments, la plupart des problèmes sont localisés en une passe ; sans journaux, il ne reste que des essais à l'aveugle — le chemin le plus lent pour tout le monde.
