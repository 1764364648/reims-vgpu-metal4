# Cómo preguntar cuando algo falla: primero consiga los registros (tres pasos más rápidos)

**No describa el síntoma primero: entregue los registros.** Con registros puedo señalar de inmediato en qué capa falla (backend Vulkan del host / protocolo de línea / driver del invitado / la propia app); sin ellos es adivinar. Los tres pasos están ordenados por rapidez; aporte todos los que pueda.

## Paso 1: registro del host (Windows, un solo comando)

El script de arranque ya redirige stdout/stderr de QEMU a `D:\ReimsGo\qemu-launch.log`, así que el registro siempre existe. Para un registro de driver más detallado, exporte la variable antes de arrancar:

```powershell
$env:REIMS_VGPU_LOG = 'error,reims_vgpu::graphics=info'   # 'trace' es el más detallado y el más grande
.\scripts\launch-qemu.cmd
Get-Content D:\ReimsGo\qemu-launch.log -Tail 200 | Set-Content host-tail.log
```

Adjunte `host-tail.log`; si entre reproducir y fallar pasa poco tiempo, envíe el `qemu-launch.log` completo.

## Paso 2: registro del invitado (macOS, elija una de dos)

Lo más simple, un único archivo para enviar (requiere contraseña de administrador):

```bash
sudo log collect --last 10m --output ~/Desktop/rgfx.logarchive
```

Solo texto, sin paquete:

```bash
sudo log show --last 10m --style compact | grep -Ei 'Rgfx|Metal|GPU|WindowServer' | tail -300 > ~/rgfx-client.log
```

`rgfx.logarchive` es un solo archivo: adjúntelo directamente; `rgfx-client.log` es texto plano, fácil de pegar en el mensaje.

## Paso 3: el comando que realmente se ejecutó

A cualquier comando de render, sonda o repro de app, añada `2>&1 | tee run.log` para que el comando y su salida queden en un solo archivo. Como la prueba de raytracing de este repositorio, un comando muestra a la vez «qué se ejecutó» y «qué salió»:

```bash
cd ~/r/bb && BL_FILE=... Blender -b --python ... 2>&1 | tee run.log
```

## Envíe estas cuatro cosas y normalmente no queda nada que preguntar

1. Configuración: salida de `system_profiler SPDisplaysDataType` dentro del invitado (nombre de GPU, versión de Metal, VRAM), más CPU / RAM / versión de Windows del host;
2. `host-tail.log` o el `qemu-launch.log` completo;
3. `rgfx.logarchive` o `rgfx-client.log`;
4. Pasos de reproducción: cada comando desde el arranque hasta el fallo, reducido a la escena más pequeña posible (cuanto más pequeña, más rápida la diagnosis).

Con estas cuatro, la mayoría de los problemas se localiza en una sola pasada; sin registros solo queda probar a ciegas, que es el camino más lento para todos.
