Languages: [中文](compile-cache.md) · [English](compile-cache.en.md) · [日本語](compile-cache.ja.md) · [한국어](compile-cache.ko.md) · [Deutsch](compile-cache.de.md) · **Español** · [Français](compile-cache.fr.md)

# Caché de compilación: no volver a compilar en frío en cada reinicio

## El problema

Sponza 2K / 256 spp tarda unos 80 segundos en la máquina virtual, pero el primer lanzamiento tras cada reinicio pasa de 240 segundos. El tiempo extra se va entero en compilar shaders. El render en sí no es el cuello de botella.

## Tres causas

**1. El propio script de arranque movía la caché.** `restart.ps1` renombraba antes de cada arranque `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt` entero a `rt-old-75`, de modo que `stages/` (artefactos del compilador) y `pipelines-<UUID>` (caché de pipelines del driver) se tiraban juntos y cada vez se compilaba desde cero.

**2. La fórmula de cuota de la rama Windows del upstream tenía un defecto.** En `os/compile_helper/windows.rs`:

```rust
let charged = status.ullTotalPageFile.saturating_sub(status.ullAvailPageFile);
(status.ullAvailPhys).min(status.ullTotalPhys.saturating_sub(charged))
```

`charged` es la carga comprometida (incluye pagefile, medido 43,2 − 6,5 = 36,7 GB), mayor que los 31,2 GB de memoria física, así que `ullTotalPhys.saturating_sub(charged)` satura a 0. Resultado: el helper queda con room = 0 MiB y cap = 0 MiB y muere al arrancar con `OverRoom { bytes: 1208320, cap: 0 }`; todo cae de vuelta a compilar en el proceso principal, 325 segundos en frío.

Se cambia el sustraendo al límite de commit (total del pagefile):

```rust
(status.ullAvailPhys).min(status.ullTotalPageFile.saturating_sub(charged))
```

room pasa a 4832 MiB y cap a 3072 MiB, y los diez helpers terminan normalmente (pico 1560 MiB).

**3. La cuota de asientos solo alcanzaba para un helper.** Se cambió `seat_cap` de `(0, Some(room)) => ceiling.min(room)` a `Some(room) => ceiling.min(room / 2)` para que dos helpers pudieran sentarse en paralelo. En la medición el contador `takes a seat beside` siguió en 0 (el invitado espera de forma síncrona el retorno de `newComputePipelineState` y el host solo sostiene un SPIR-V a la vez), así que el paralelismo no surtió efecto; el cambio en sí es inocuo y se queda.

## Datos

| Situación | Duración |
| --- | --- |
| compilación directa, defecto de cuota sin corregir (cap 0) | 325 s |
| cadena de helpers, primera carga en frío tras corregir la cuota | 324,81 s |
| mismo exe, segunda vez (caché caliente) | 83,66 s |
| primer lanzamiento tras reinicio con stamp cambiado | 84,58 s |
| otra verificación | 98,80 s |
| carga en frío más reciente | 101,84 s (Sample0 6,57 s) |

Desglose por stage (stages borrados, caché del driver conservada): diez cargas suman 4,84 s; de ellas device (compilación ISA de NVIDIA) 0,56 s, compile (metal2vulkan construye SPIR-V) 1,58 s, el resto (arranque de helpers/tuberías/escritura) unos 2,7 s; una muestra con weight 514780 suma 613 ms, con weight 190132 suma 362 ms.

Conclusión: la primera carga cuesta unos 100 segundos (incluye levantar los helpers), luego el primer lanzamiento tras reiniciar la misma versión se estabiliza en 85–100 segundos y el render puro en unos 80. La diferencia restante es sobre todo la primera compilación ISA del lado del driver, y ahí no se puede tocar nada.

## Cambios en los scripts

`scripts/restart-cache.ps1`:

- usa la hora de modificación de `opencore.qcow2` como stamp; si la versión no cambió, conserva el directorio `rt` (ya no hace `rt-old-75`).
- al conservarlo, refresca `stages/` y `pipelines-*` hacia `rt-cache-backup`.
- si el directorio `rt` fue borrado o no existe, restaura desde la copia y arranca.
- cambiar solo el exe no borra la caché de stages; solo un opencore distinto cuenta como versión nueva.

## Paquete de caché

`stages/` 10 archivos 32 MB + `pipelines-<UUID>` 4 MB, 35 MB comprimido:

https://aka.doubaocdn.com/s/h7DMGa7x3i

Basta descomprimirlo en `%LOCALAPPDATA%\reims-vgpu\reims-vgpu-rt\` para saltarse la primera compilación en frío. `pipelines-*` está atado al UUID de la GPU y a la versión del driver, así que al cambiar de tarjeta o actualizar el driver se invalida solo (no falla, solo recompila una vez); `stages/` es direccionado por contenido y sirve entre máquinas.

## Parche

`patches/compile-cache.patch` en dos puntos, sobre `crates/reims-vgpu-vulkan`:

```
git apply -p1 patches/compile-cache.patch
```

Después recompilar con `cargo xtask dist` y reemplazar el exe y `reims-vgpu-compile.exe`.
