Languages: [中文](metal4.md) · [English](metal4.en.md) · [日本語](metal4.ja.md) · [한국어](metal4.ko.md) · **Deutsch** · [Español](metal4.es.md) · [Français](metal4.fr.md)

# Metal 4 auf diesem Gerät

Der Gast meldet jetzt `Metal Support: Metal 4`, und der Metal-Compute-Test von Geekbench 6 läuft. Das Upstream-Gerät antwortet auf `MTLGPUFamilyMetal4` (5002) und den ganzen `MTL4`-API-Satz mit „nicht unterstützt", deshalb zeigt Metals eigene Support-Zeile immer nur Metal 3. Das einzuschalten kostete drei Änderungen, jede mit einem Kommentar im Quellcode, wie man sie zurücknimmt.

## 1. Die Familientabelle des Hosts

`lane()` in `crates/reims-vgpu/src/graphics/device_info.rs`:

```rust
// METAL4-HOST-EXPERIMENT (revert: restore Some(false)): the host answers YES for Metal 4,
// so the guest's bundle reports "Metal Support: Metal 4" without any guest-side patch.
identity.families[at(MTL_GPU_FAMILY_METAL4)] = Some(true);
```

`MTL_GPU_FAMILY_METAL4` ist 5002; die Konstante steht drei Zeilen über `lane()`. Das ist der device-info-Blob, den der Gast beim Erzeugen des Geräts liest: Der Gast fragt den Host, welche Familien dieses Gerät beansprucht, und geändert wird hier die Antwort des Hosts.

## 2. `supportsFamily:` im Gast

`-supportsFamily:` in `guest/bundle/src/RgfxMetalDevice.mm`:

```objc
// METAL4-EXPERIMENT (revert: delete this block): report MTLGPUFamilyMetal4 (5002) as
// supported so the guest's "Metal Support" line reads Metal 4. ...
if (static_cast<int64_t>(gpuFamily) == 5002) {
    return YES;
}
```

Alle anderen Familien reichen die Antwort des Hosts durch.

## 3. Die Metal-4-Objekte selbst

`guest/bundle/src/RgfxMetalDevice+Unsupported.mm` implementiert die `MTL4`-Klassen auf dem Wire-Protokoll, das dieses Gerät ohnehin schon hatte, damit Clients, die „erst Metal 4 anfordern und es dann wirklich benutzen", funktionierende Objekte statt nil bekommen:

| Metal-4-Klasse | Worauf sie aufsetzt |
| --- | --- |
| `RgfxMTL4Allocator` | ein Command-Allocator auf dem Speicher eines klassischen Command-Buffers |
| `RgfxMTL4CommandBuffer` | zeichnet in einen klassischen `MTLCommandBuffer` (`-rgfxClassicBuffer`) auf, der dann submittet (`-rgfxSubmit`) |
| `RgfxMTL4Queue` | die Queue, die diese Buffer antreibt |
| `RgfxMTL4ArgumentTable` | speichert Metal-4-Bindungen „nach Namen" — eine GPU-Adresse, eine Ressourcen-ID — und die Encoder lösen den Namen wieder auf das Objekt auf, das auf dem Wire tatsächlich gebunden ist |
| `RgfxMTL4ComputeEncoder` | treibt den klassischen Compute-Encoder (den Op-Stream von `RgfxEncoder`) |
| `RgfxMTL4RenderEncoder` | baut aus den Attachments des Metal-4-Pass-Descriptors einen Pass und übergibt ihn dem klassischen Render-Encoder |

Was das Bundle weiterhin ablehnt, geht durch `metal4Refusal()` — `MTLDeviceErrorDomain`, Code 1 (`MTLDeviceErrorNotSupported`), Text „Device does not support Metal 4.":

- der Raytracing-Build-Encoder (`accelerationStructureCommandEncoder`; die Erzeugungs-Einstiegspunkte und die Objektklasse `MTLAccelerationStructure` sind implementiert)
- Funktionszeiger
- Argument-Buffer in Layout-Objektform (`kArgumentLayouts`)

**Beim Lesen der Kommentare beachten.** Der Kommentarblock in `RgfxMetalDevice.mm` sagt noch, die Metal-4-Member „seien weiterhin Stubs im Bundle (nil oder ein NSError, einmal geloggt)"; die Datei direkt daneben implementiert aber bereits eine echte Anpassungsschicht auf den klassischen Encodern. **Der Code gilt; jener Kommentar wurde früher geschrieben.** Wenn Metal 4 Ärger macht, ist das zu prüfen, was oben steht, nicht ein Stub, der nil zurückgibt.

Welche Klassen echte Implementierungen sind, welche Einstiegspunkte direkt nil zurückgeben, welche akzeptieren aber nichts tun, und warum jede nicht geht (kein Kommando auf dem Wire, kein Backend im Host oder Semantik, die nur Apples private Objekte haben) — siehe [metal4-unimplemented.md](metal4-unimplemented.md).

## So prüft man, ob es greift

Im Gast:

```sh
system_profiler SPDisplaysDataType | grep -i "metal"
```

`Metal Support: Metal 4` heißt, der Schalter ist aktiv. Sobald das Metal des Gasts hochkommt, listet die GPU-Seite von Geekbench 6 `Metal` unter den GPU-APIs. Die Punktzahlen, die diese Maschine unter Metal 4 erzielt hat, stehen in [benchmarks-windows/results.md](benchmarks-windows/results.md).

## So nimmt man es zurück

Die beiden Änderungen oben rückgängig machen — `Some(true)` wieder auf `Some(false)`, den Block, der `5002` prüft, löschen — und das Gerät antwortet wieder wie im Upstream: Metal 3, und die Metal-4-Klassen fallen auf ihre ursprünglichen Ablehnungen zurück. Für Clients, die Metal 4 nie angefordert haben, liegt die Anpassungsschicht in `RgfxMetalDevice+Unsupported.mm` einfach brach.

## Was das nicht ist

Das ist kein Patch an Apples Treiber und keine Lizenzumgehung: Das Gerät ist virtuell, der Host besitzt die Capability-Abfragen, und das Metal-Framework des Gasts glaubt ihm. Die Änderungen liegen im Code des Geräts selbst, und die `MTL4`-Klassen im Gast sind ObjC++ dieses Projekts.
