Languages: [中文](metal4.md) · [English](metal4.en.md) · [日本語](metal4.ja.md) · [한국어](metal4.ko.md) · [Deutsch](metal4.de.md) · **Español** · [Français](metal4.fr.md)

# Metal 4 en este dispositivo

El invitado ahora informa `Metal Support: Metal 4`, y la prueba de cálculo Metal de Geekbench 6 también corre. El dispositivo del upstream responde «no soportado» tanto a `MTLGPUFamilyMetal4` (5002) como a todo el conjunto de API `MTL4`, así que la línea de soporte del propio Metal siempre muestra Metal 3. Activarlo costó tres cambios, cada uno con un comentario en el código que dice cómo revertirlo.

## 1. La tabla de familias del host

`lane()` en `crates/reims-vgpu/src/graphics/device_info.rs`:

```rust
// METAL4-HOST-EXPERIMENT (revert: restore Some(false)): the host answers YES for Metal 4,
// so the guest's bundle reports "Metal Support: Metal 4" without any guest-side patch.
identity.families[at(MTL_GPU_FAMILY_METAL4)] = Some(true);
```

`MTL_GPU_FAMILY_METAL4` es 5002; la constante está definida tres líneas por encima de `lane()`. Este es el blob device-info que el invitado lee al crear el dispositivo: el invitado pregunta al host qué familias declara este dispositivo, y lo que se cambia aquí es la respuesta del host.

## 2. El `supportsFamily:` del invitado

`-supportsFamily:` en `guest/bundle/src/RgfxMetalDevice.mm`:

```objc
// METAL4-EXPERIMENT (revert: delete this block): report MTLGPUFamilyMetal4 (5002) as
// supported so the guest's "Metal Support" line reads Metal 4. ...
if (static_cast<int64_t>(gpuFamily) == 5002) {
    return YES;
}
```

Todas las demás familias dejan pasar la respuesta del host.

## 3. Los objetos de Metal 4 en sí

`guest/bundle/src/RgfxMetalDevice+Unsupported.mm` implementa las clases `MTL4` sobre el protocolo wire que este dispositivo ya tenía, para que los clientes que «piden Metal 4 primero y luego lo usan de verdad» reciban objetos que funcionan en vez de nil:

| Clase Metal 4 | Sobre qué se apoya |
| --- | --- |
| `RgfxMTL4Allocator` | un asignador de comandos, montado sobre la memoria de un command buffer clásico |
| `RgfxMTL4CommandBuffer` | graba en un `MTLCommandBuffer` clásico (`-rgfxClassicBuffer`), que luego envía (`-rgfxSubmit`) |
| `RgfxMTL4Queue` | la cola que impulsa esos buffers |
| `RgfxMTL4ArgumentTable` | guarda los bindings de Metal 4 «por nombre» — una dirección GPU, un ID de recurso — y los encoders resuelven el nombre de vuelta al objeto realmente enlazado en el wire |
| `RgfxMTL4ComputeEncoder` | impulsa el encoder de compute clásico (el flujo de ops de `RgfxEncoder`) |
| `RgfxMTL4RenderEncoder` | monta un pass a partir de los attachments del descriptor de pass de Metal 4 y lo entrega al encoder de render clásico |

Lo que el bundle todavía rechaza pasa por `metal4Refusal()` — `MTLDeviceErrorDomain`, código 1 (`MTLDeviceErrorNotSupported`), texto «Device does not support Metal 4.»:

- el encoder de construcción de ray tracing (`accelerationStructureCommandEncoder`; los puntos de entrada de creación y la clase `MTLAccelerationStructure` sí están implementados)
- punteros a función
- argument buffers en forma de objeto de layout (`kArgumentLayouts`)

**Ojo al leer los comentarios.** El bloque de comentario en `RgfxMetalDevice.mm` aún dice que los miembros de Metal 4 «siguen siendo stubs del bundle (nil o un NSError, con log una sola vez)»; pero el archivo justo al lado ya implementa una capa de adaptación real sobre los encoders clásicos. **Manda el código; ese comentario se escribió antes.** Si Metal 4 falla, lo que hay que mirar son esas capas de adaptación, no un stub que devuelve nil.

Qué clases son implementaciones reales, qué puntos de entrada devuelven nil directamente, cuáles aceptan pero no hacen nada, y por qué cada uno no puede hacerse (no hay comando en el wire, no hay backend en el host, o semántica que solo tienen los objetos privados de Apple) — está en [metal4-unimplemented.md](metal4-unimplemented.md).

## Cómo confirmar que surtió efecto

Dentro del invitado:

```sh
system_profiler SPDisplaysDataType | grep -i "metal"
```

`Metal Support: Metal 4` significa que el interruptor está activo. En cuanto el Metal del invitado arranca, la página GPU de Geekbench 6 lista `Metal` entre las GPU API. Las puntuaciones de esta máquina con Metal 4 están en [benchmarks-windows/results.md](benchmarks-windows/results.md).

## Cómo revertirlo

Deshacer los dos cambios de arriba — volver `Some(true)` a `Some(false)`, borrar el bloque que comprueba `5002` — y el dispositivo vuelve a la respuesta del upstream: Metal 3, y las clases de Metal 4 vuelven a sus rechazos originales. Para clientes que nunca pidieron Metal 4, la capa de adaptación de `RgfxMetalDevice+Unsupported.mm` queda simplemente inactiva.

## Lo que esto no es

No es parchear el driver de Apple ni saltarse una licencia: el dispositivo es virtual, el host controla las consultas de capacidad y el framework Metal del invitado le cree. Los cambios están en el código del propio dispositivo, y las clases `MTL4` del invitado son ObjC++ de este proyecto.
