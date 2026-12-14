Languages: [中文](metal4.md) · [English](metal4.en.md) · [日本語](metal4.ja.md) · [한국어](metal4.ko.md) · [Deutsch](metal4.de.md) · [Español](metal4.es.md) · **Français**

# Metal 4 sur cet appareil

L'invité rapporte désormais `Metal Support: Metal 4`, et le test de calcul Metal de Geekbench 6 tourne aussi. L'appareil de l'amont répond « non pris en charge » à `MTLGPUFamilyMetal4` (5002) comme à tout l'ensemble d'API `MTL4`, donc la ligne de support de Metal n'affiche jamais que Metal 3. L'activer a coûté trois modifications, chacune avec un commentaire dans le code indiquant comment la retirer.

## 1. La table de familles de l'hôte

`lane()` dans `crates/reims-vgpu/src/graphics/device_info.rs` :

```rust
// METAL4-HOST-EXPERIMENT (revert: restore Some(false)): the host answers YES for Metal 4,
// so the guest's bundle reports "Metal Support: Metal 4" without any guest-side patch.
identity.families[at(MTL_GPU_FAMILY_METAL4)] = Some(true);
```

`MTL_GPU_FAMILY_METAL4` vaut 5002 ; la constante est définie trois lignes au-dessus de `lane()`. C'est le blob device-info que l'invité lit à la création du périphérique : l'invité demande à l'hôte quelles familles cet appareil revendique, et ce qui est modifié ici est la réponse de l'hôte.

## 2. Le `supportsFamily:` de l'invité

`-supportsFamily:` dans `guest/bundle/src/RgfxMetalDevice.mm` :

```objc
// METAL4-EXPERIMENT (revert: delete this block): report MTLGPUFamilyMetal4 (5002) as
// supported so the guest's "Metal Support" line reads Metal 4. ...
if (static_cast<int64_t>(gpuFamily) == 5002) {
    return YES;
}
```

Toutes les autres familles laissent passer la réponse de l'hôte.

## 3. Les objets Metal 4 eux-mêmes

`guest/bundle/src/RgfxMetalDevice+Unsupported.mm` implémente les classes `MTL4` par-dessus le protocole wire que cet appareil possédait déjà, pour que les clients qui « demandent d'abord Metal 4 puis l'utilisent vraiment » reçoivent des objets fonctionnels plutôt que nil :

| Classe Metal 4 | Sur quoi elle s'appuie |
| --- | --- |
| `RgfxMTL4Allocator` | un allocateur de commandes, posé sur la mémoire d'un command buffer classique |
| `RgfxMTL4CommandBuffer` | enregistre dans un `MTLCommandBuffer` classique (`-rgfxClassicBuffer`), qui soumet ensuite (`-rgfxSubmit`) |
| `RgfxMTL4Queue` | la queue qui pilote ces buffers |
| `RgfxMTL4ArgumentTable` | conserve les bindings Metal 4 « par nom » — une adresse GPU, un ID de ressource — et les encodeurs résolvent le nom vers l'objet réellement lié sur le wire |
| `RgfxMTL4ComputeEncoder` | pilote l'encodeur compute classique (le flux d'ops de `RgfxEncoder`) |
| `RgfxMTL4RenderEncoder` | construit un pass à partir des attachments du descripteur de pass Metal 4 et le confie à l'encodeur render classique |

Ce que le bundle refuse encore passe par `metal4Refusal()` — `MTLDeviceErrorDomain`, code 1 (`MTLDeviceErrorNotSupported`), texte « Device does not support Metal 4. » :

- l'encodeur de construction du ray tracing (`accelerationStructureCommandEncoder` ; les points d'entrée de création et la classe `MTLAccelerationStructure` sont implémentés)
- les pointeurs de fonction
- les argument buffers sous forme d'objet de layout (`kArgumentLayouts`)

**Attention en lisant les commentaires.** Le bloc de commentaire dans `RgfxMetalDevice.mm` dit encore que les membres Metal 4 « restent des stubs du bundle (nil ou un NSError, journalisé une seule fois) » ; or le fichier juste à côté implémente déjà une vraie couche d'adaptation sur les encodeurs classiques. **Le code fait foi ; ce commentaire a été écrit avant.** Si Metal 4 pose problème, ce qu'il faut inspecter, ce sont ces couches d'adaptation, pas un stub qui renvoie nil.

Quelles classes sont de vraies implémentations, quels points d'entrée renvoient nil directement, lesquels acceptent sans rien faire, et pourquoi chacun ne peut pas être fait (pas de commande sur le wire, pas de backend côté hôte, ou sémantique que seuls les objets privés d'Apple possèdent) — voir [metal4-unimplemented.md](metal4-unimplemented.md).

## Comment vérifier que c'est actif

Dans l'invité :

```sh
system_profiler SPDisplaysDataType | grep -i "metal"
```

`Metal Support: Metal 4` signifie que l'interrupteur est actif. Dès que le Metal de l'invité démarre, la page GPU de Geekbench 6 liste `Metal` parmi les GPU API. Les scores obtenus par cette machine sous Metal 4 sont dans [benchmarks-windows/results.md](benchmarks-windows/results.md).

## Comment revenir en arrière

Annuler les deux modifications ci-dessus — remettre `Some(true)` en `Some(false)`, supprimer le bloc qui teste `5002` — et l'appareil retrouve la réponse de l'amont : Metal 3, et les classes Metal 4 retrouvent leurs refus d'origine. Pour un client qui n'a jamais demandé Metal 4, la couche d'adaptation de `RgfxMetalDevice+Unsupported.mm` reste simplement inutilisée.

## Ce que ce n'est pas

Ce n'est pas patcher le pilote d'Apple ni contourner une licence : l'appareil est virtuel, l'hôte possède les interrogations de capacités, et le framework Metal de l'invité le croit. Les modifications vivent dans le code de l'appareil lui-même, et les classes `MTL4` côté invité sont l'ObjC++ de ce projet.
