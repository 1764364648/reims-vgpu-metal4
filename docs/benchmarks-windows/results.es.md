Languages: [中文](results.md) · [English](results.en.md) · [日本語](results.ja.md) · [한국어](results.ko.md) · [Deutsch](results.de.md) · **Español** · [Français](results.fr.md)

# Detalle de las mediciones

Las cifras públicas usan solo **Geekbench 7** (el motivo está al final del archivo, «Por qué las cifras públicas usan solo Geekbench 7»).
Los apartados de Geekbench 6 que siguen se conservan como registro de aquel día y nunca se mezclan con GB7.

## Dos mediciones en esta máquina

| Ronda | Fecha | Condiciones | Puntuación Metal |
| --- | --- | --- | --- |
| 1 | 2026-12-10 | host con carga normal de uso diario | 109.598 |
| 2 | 2026-12-10 | host recién reiniciado, solo la VM | 133.342 |

Aumento: `(133342 - 109598) / 109598 ≈ 21.7%`

## Información del sistema en tiempo de ejecución (2.ª pasada)

| Campo | Valor |
| --- | --- |
| Tipo de puntuación | Geekbench 6.5.0 for macOS AVX2 · Metal Score |
| Operating System | macOS 26.7.3 (Build 25G342) |
| Model | iMac (27-inch Retina Mid 2020) |
| Model ID | iMac20,1 |
| Motherboard | Acidanthera Mac-CFF7D910A743CAAF iMac20,1 |
| Subido | December 10 2026 02:20 PM |

## Lado Apple para comparar (Geekbench 6 Metal)

| Chip | Núcleos GPU | Puntuación | Fuente |
| --- | --- | --- | --- |
| M5 | 10 | 78.872 / 78.113; media de Notebookcheck 75.932 (rango 74.568–77.007) | páginas de resultados de Geekbench / Notebookcheck |
| M6 | 12 | 94.273 (MacNerd, GB6.7.1); 96.729 (biblioteca de Geekbench, GB6.5.0) | macnerd.xyz / browser.geekbench.com |
| M5 Pro | 20 | 135.924 (media oficial); 137.187 (Notebookcheck) | Geekbench / Notebookcheck |
| M5 Max | 32 | 193.938–195.085 | páginas de resultados de Geekbench |
| M5 Max | 40 | 222.275 / 219.787 | páginas de resultados de Geekbench |

## Datos que no deben mezclarse

- **Geekbench 7**: M6 GPU Metal 80.624 / 89.613; M5 Pro 137.117; M6 OpenCL 57.560. Otra versión, no puede ir en la misma tabla que GB6.
- **OpenCL frente a Metal**: en Windows nativo la 5060 Ti obtiene en GB6 OpenCL 146.658 / 165.722 / 162.519 (media de 16 GB unos 148.626, de 8 GB unos 141.028). Misma tarjeta, otra API: solo referencia de orden de magnitud.
- El Vulkan 140.147 / OpenCL 146.234 de la nota de prensa del día de lanzamiento tampoco es comparable directamente.

## Huecos conocidos

- Los subapartados completos de hardware/GPU de la 2.ª pasada aún no se han transcrito uno por uno.
- No se ejecutó un apartado solo de CPU (Geekbench CPU y Metal son dos tuberías independientes).

## Geekbench 7 Metal (2026-12-11)

Mismo invitado (host Windows + WHPX, macOS 26.7.3 25G342 / iMac20,1, 8 GB, 6 vCPU, 2560×1440), mismo build, `-M q35,sata=off,pic=off`:

| Condiciones | Puntuación Metal |
| --- | --- |
| línea base (parámetros de arranque originales) | 109.846 |
| línea base + `REIMS_MAC_SINGLE_ROUND=1` | 111.130 / 110.372 / 110.107 |
| línea base + lo mismo, repetido | 108.852 |
| `pic=off` | 110.309 / 111.043 / 111.029 / 111.201 / 111.420 / 111.486 (media 111.081) |
| `pic=off` + 8 vCPU | 111.504 / 109.912 |

Todas las muestras del mismo código caen entre 108.852 y 111.504, una banda de ruido de unos ±1,1 %.

Lado Apple para comparar (Geekbench 7 Metal): M5 Pro 20 núcleos 141.336; MBP16 (18 núcleos) 138.052; MBP14 (15 núcleos) 125.833; M6 80.624; M4 10 núcleos 54.630; M5 Max 235.302. En GB7, 100.000 equivale aproximadamente a una RTX 4060 nativa.

Datos de ejecución dentro de la ventana de la prueba (para localizar el cuello de botella): la GPU solo está ocupada 10–11 %, `presents` 3,7–7,1/s, ni un solo `waits ≥ 5 ms`, vCPU del invitado 39–64 %, nuestro propio código solo 4–14 %. Es decir, la puntuación está limitada por la pila Metal de macOS dentro del invitado (compilación de PSO/shaders y codificación de comandos), no por los caminos de exit, interrupción o present del host.

## Las cuatro cifras del cierre de ese día

Mismo build, mismos parámetros, de la mañana a la noche:

| Condiciones | Puntuación Metal | Nota |
| --- | --- | --- |
| línea base (`-M q35,sata=off,pic=off`, 6 vCPU, `REIMS_MAC_SINGLE_ROUND=1`) | 113.939 | la línea base de trabajo de ese día |
| estado final de la configuración (igual) | 114.914 | valor máximo al dejar de ajustar |
| mismo build, sin fijar núcleos | **117.956** | máximo histórico de esta máquina |
| todo el proceso fijado a 0x555 | 101.215 | 14,2 % por debajo de sin fijar; máscara restaurada a 4095 |

La última fila es contraevidencia, no una optimización: fijar todo QEMU a 0x555 baja la puntuación un 14,2 %,
lo que dice que fijar núcleos es una pérdida neta en esta máquina. 117.956 se midió **sin fijar**;
la fijación queda en la tabla solo como experimento de control.

## Por qué las cifras públicas usan solo Geekbench 7

El día anterior se corrió Geekbench 6.5.0 dos veces: 109.598 con el host bajo carga diaria,
133.342 tras reiniciar con solo la VM. Entre ambas **no hubo ningún cambio de código**;
todo el 21,7 % de diferencia vino del estado del host en ese momento. Eso un lector no puede reproducirlo,
así que usarlo como resultado de publicación haría que la conclusión dependiera de la suerte de mi máquina ese día.

Geekbench 7 es otra cosa: con el mismo build y los mismos parámetros, las muestras del
mismo código caen entre 108.852 y 111.504, una banda de ruido de unos ±1,1 %, reproducible; las muestras
de cierre de ese día 113.939 / 114.914 / 117.956 también se midieron con ese build. Por eso aquí solo se informa GB7,
y las dos cifras de GB6 quedan en el texto con la nota explícita de que no pueden compartir tabla con GB7.
