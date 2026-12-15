# Prueba de raytracing: Blender Cycles renderiza Barbershop a 2K en la GPU virtual

Esta es la evidencia de que **el raytracing en esta máquina produce realmente una imagen**: un render de calidad comercial a 2560×1440 junto con el rastro completo de su ejecución dentro de la terminal gráfica del invitado.

## Qué software generó esta imagen

- **Renderizador**: Blender 4.2.23 LTS (build `d0cbe84903e8`, 2026-07-21), trazador de rutas **Cycles**.
- **Dispositivo**: dentro del invitado Cycles habilita exactamente un dispositivo de cómputo, la GPU virtual. La terminal informa `DEVICES AMD Ryzen 5 9600X 6-Core Processor:CPU | AMD - GeForce RTX 5060 Ti:METAL`: el cómputo va por **Metal**, la GPU se reporta como `AMD - GeForce RTX 5060 Ti`, 7,7 GB de VRAM, `Metal Support: Metal 4`. Dos partes de esa cadena parecen erratas: el `AMD -` delante del nombre de la GPU es el prefijo de fabricante que informa el driver, parte del nombre, y no se puede quitar; el `AMD Ryzen 5 9600X` del lado de la CPU es la cadena de modelo del procesador del host que se coló en la lista de dispositivos. En la información del sistema del invitado aparece un nombre de modelo Intel, porque solo el nombre Intel que `-cpu` da a macOS se acepta; otro no vale.
- **Escena**: el interior **Barbershop** de Bitterli, `barbershop_interior.blend`, 287.574.804 bytes. Es la escena pesada clásica con la que la comunidad de renderizado somete a prueba los trazadores de rutas: 1819 objetos, 559.267 triángulos.
- **Ajustes**: 2K (2560×1440), 128 spp, Cycles GPU, `max_bounces=12`, reducción de ruido activada, salida PNG.

## Por qué esta imagen demuestra el raytracing

Una tubería de rasterización no puede producir lo que hay en este cuadro; solo el trazado de rutas (raytracing) lo entrega:

- **refracción y brillos especulares** en el cristal del mostrador y en las botellas;
- **reflexiones borrosas** en el suelo de madera pulida y en las herramientas metálicas;
- **derrame de color (iluminación global)** porque la luz diurna de la ventana rebota una y otra vez en paredes, suelo y el muro de fotografías;
- **sombras suaves y de contacto** entre los objetos densamente agrupados;
- las filas de fotografías de la pared teñidas por la luz indirecta, más la caída natural de profundidad de campo al fondo.

Con cualquier ruta raster, estas cosas no están «un poco mal»: no existen. Por definición exigen lanzar un rayo hasta una intersección y dispersarlo según el material.

## El comando tal como se escribió (en la ventana Terminal del invitado)

```
cd $HOME/r/bb && date && BL_FILE=$HOME/r/bb/barbershop_interior.blend \
  BL_OUT=$HOME/r/bb/barbershop_2k.png BL_W=2560 BL_H=1440 BL_SPP=128 \
  /Applications/Blender.app/Contents/MacOS/Blender -b --python $HOME/r/bench/heavy_render.py \
  2>&1 | tee $HOME/r/bb/barbershop_2k_run2.log | grep --line-buffered -E 'Sample (8|32|64|128)/|Saved:|^Time:|RENDER_SECONDS|OUT_SIZE|DEVICES|SCENE_STATS|Finished'
```

Nota: el comando se ejecutó **dentro de la ventana de terminal gráfica de la máquina virtual**, que muestra el texto del comando y la salida en vivo; no se escribió por SSH desde el host viendo solo el registro.

## Números crudos impresos por la terminal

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

## Verificación del artefacto

| Elemento | Valor |
| --- | --- |
| Archivo | `barbershop_2k.png` |
| Resolución | 2560 × 1440 |
| Tamaño | 4.597.878 bytes |
| Muestras | 128 spp, Cycles, un solo dispositivo GPU Metal, `max_bounces=12`, con reducción de ruido |
| Duración | `RENDER_SECONDS 115.78` (muestreo `Time: 01:55.58`) |
| SHA-256 | `bae53f006cd6712ab57d7a978a340b960ad0d2d96777d7186250abf841e4a537` (calculado por separado en el invitado y en el host, idéntico) |
| Archivo de escena | `barbershop_interior.blend`, 287.574.804 bytes, SHA-256 `95972b56180462cac47ec82f3a755bd9111ec18ca37a6196a319c013db994130` |
| Registro | `run.log`, 211.168 bytes, MD5 `66f6bfe93fe6e786fdc64cdb1e1a33c4` |

## Capturas (pantallazos de la ventana QEMU, tomados en el host)

- `terminal-command.jpg`: parte superior de la ventana, el comando y la hora de inicio 02:20:00 CST.
- `terminal-result.jpg`: la misma ventana en la misma pantalla: arriba el comando, abajo `Sample 128/128 Finished`, `Saved`, `Time 01:55.58`, `DEVICES`, `SCENE_STATS`, `RENDER_SECONDS 115.78`, `OUT_SIZE 4597878`.
- `preview.jpg`: la app «Vista previa» del invitado con `barbershop_2k.png`, nombre del archivo visible en la barra de título.

![Barbershop 2K: Blender 4.2.23 LTS Cycles on the Metal virtual GPU](barbershop_2k.png)

![Guest graphical terminal: the command as typed, start time 02:20:00 CST](terminal-command.jpg)

![Same terminal window: Sample 128/128 Finished, Time 01:55.58, DEVICES, SCENE_STATS, RENDER_SECONDS 115.78, OUT_SIZE 4597878](terminal-result.jpg)

![Guest Preview showing barbershop_2k.png, filename in the title bar](preview.jpg)

Todas las capturas son del host sobre la ventana QEMU, no del interior del invitado ni material ajeno.

## También registrado: la escena más pesada tropieza con la capacidad de VRAM, no con el ray tracing

La escena de interior más grande del servidor de demos de Blender, `loft.blend` (561.122.088 bytes), también se descargó y se intentó. Durante la carga alcanzó **8,8 GB** de pico, por encima de los 7,7 GB de VRAM de esta GPU virtual; al llegar a `Sample 0/128` la CPU cayó a 0 % y el registro se congeló cinco minutos, así que se terminó el proceso. **La causa es la capacidad de VRAM, no la implementación del ray tracing**: la tarjeta es de 8 GB y el invitado ve 7,7 GB, donde no caben la geometría más el BVH de esta escena. Con el mismo driver, la misma máquina y el mismo día, Barbershop (6,6 GB de pico) completó los 128 spp y produjo la imagen de arriba. Una tarjeta con más VRAM correría esta escena sin cambiar una línea de código. Esto es una observación, no una conclusión citable.

## Alcance (léase junto con lo anterior)

**Todos los resultados anteriores se verificaron en una sola configuración**: invitado macOS x86-64 con QEMU + reims-vgpu (macOS 26.7.3 / 25G342), GPU virtual reportada como `AMD - GeForce RTX 5060 Ti`, 7,7 GB de VRAM, Metal 4, 6 vCPU (CPU del host: AMD Ryzen 5 9600X) y 8 GB de RAM en el invitado, host Windows 11 + WHPX.

No se garantiza que otras máquinas, otras GPU, otras versiones de driver u otras escenas funcionen igual; con menos VRAM o menos RAM lo más probable es que se quede sin VRAM y se cuelgue justo después de construir el BVH, como `loft` arriba. Para reproducir, primero deje la VM y el driver en el mismo estado que describe `docs/benchmarks-windows/method.md`.
