# Filtros RGB, paralelización y métricas

## Condición de color

Entrada y salida visual son RGB. Pillow solo lee, orienta EXIF, compone transparencia sobre blanco, convierte formatos a RGB y escribe PNG. **No se usa `convert('L')`, luminancia ni conversión a gris.** Todos los cálculos de filtro se realizan sobre R, G y B. Los originales ya grises se expanden a tres canales iguales sin quitar información a imágenes de color.

La precisión de cálculo es float32. Se conserva la salida anterior al recorte para validación pequeña. Al visualizar se usa `floor(clip(valor,0,255)+0.5)`. Laplaciano aplica valor absoluto por canal; Relieve y Gabor desplazan +128 antes del recorte. Ese desplazamiento pertenece a la representación, no al valor float32 validado.

## Operaciones y parámetros

| ID | Coeficientes / definición | Parámetros |
|---|---|---|
| media | Todos `1/(k*k)`, sobre cada canal | `mask` 3,9,21; predeterminado 9 |
| nitidez | `[0,-1,0;-1,5,-1;0,-1,0]` | Ninguno |
| laplaciano | `[0,1,0;1,-4,1;0,1,0]` | Ninguno |
| relieve | `[-2,-1,0;-1,1,1;0,1,2]` | Ninguno |
| gabor | Máscara 9×9 real descrita abajo | `angle`: 0,45,90,135; `wavelength`: 2–8 |
| ups_ilustrado | Gauss, Sobel RGB y composición propia | `edge_strength`: 0.2–4, predeterminado 1.5 |

Gabor: `u=x*cos(theta)+y*sin(theta)`, `v=-x*sin(theta)+y*cos(theta)`. La máscara es `exp(-(u²+0.25*v²)/8)*cos(2*pi*u/wavelength)`, con sigma 2, gamma 0.5 y fase cero. Se resta su media y normaliza por la suma de valores absolutos. Calcular coeficientes en Python no sustituye el filtro: el recorrido de la imagen y la convolución se ejecutan en CUDA.

Las convoluciones nuevas usan `I(y-dy,x-dx,c)*K(dy,dx)`, extensión con ceros y mismo tamaño de salida. Los kernels heredados recorren `I(y+dy,x+dx,c)`; sus máscaras son simétricas, por lo que el resultado coincide con convolución. Se preservan sus operaciones de suma y coeficientes; se invocan por canal, que es la adaptación a color indicada por el profesor.

## Composición UPS en GPU

1. Gauss por canal: `[1,2,1;2,4,2;1,2,1]/16`.
2. Sobel por canal: `Gx=[-1,0,1;-2,0,2;-1,0,1]`, `Gy=[-1,-2,-1;0,0,0;1,2,1]`; magnitud `sqrt(Gx²+Gy²)`.
3. Cuantizar cada canal suavizado a pasos de 1/4 de su rango. Aplicar tinte por canal y oscurecer con su propia magnitud de borde. No existe intensidad gris intermedia.
4. Dibujar una banda azul con letras bitmap **UPS** y borde amarillo. La región tiene altura `max(1,alto/8)`; se adapta a la imagen. Las letras y colores se asignan en el kernel, no con un filtro de Pillow.

Colores de la composición académica: azul RGB `(12,48,100)` y amarillo `(243,198,37)`. No se presentan como reproducción certificada del manual de marca ni del logotipo oficial. La transformación afecta la imagen resultante y la banda identifica UPS; no es solo un logo de la interfaz. En matrices diminutas se valida la regla y la región, y en imágenes representativas se verifica su legibilidad.

## Bloques, hilos y memoria

- Distribución unidimensional X, bloques de 128,256 o512 hilos.
- `bloques=ceil(ancho*alto/hilos)`; guardia `i>=ancho*alto` antes de acceder.
- Un hilo por píxel por lanzamiento. En nuevos kernels, ese hilo procesa los tres canales; en heredados hay un lanzamiento por canal.
- Media, nitidez y laplaciano: tres lanzamientos. Relieve/Gabor: uno. UPS: tres (Gauss, Sobel, composición).
- Se registra la dimensión completa `(x,y,z)` del bloque y grid. `total_threads` suma, para **todos** los lanzamientos, `prod(block)*prod(grid)`. Incluye hilos de borde que salen por la guardia; no es simplemente el número de píxeles o de operaciones aritméticas.
- `block/grid` superiores describen la geometría del primer lanzamiento, común en esta versión; `launches` es la fuente para la lista completa.
- Memoria global; entrada y salida separadas. Host NumPy paginable y copias síncronas. No se declara uso de memoria fijada ni compartida.
- El hilo propietario crea contexto persistente y compila/carga los módulos una vez. Registra inicialización aparte. Libera buffers en `finally`; al cerrar libera contexto.
- Se comprueba memoria libre con margen conservador antes de reservar. Límites predeterminados: 20 MiB, 16 MP, lado máximo 6000. Aumentarlos requiere revisar VRAM, RAM, tiempo y límite del bucket.

## Alcance de tiempos

| Campo | Alcance |
|---|---|
| `kernel_ms` | Suma de tiempos de cada lanzamiento medida con eventos CUDA y sincronización. |
| `launches[].kernel_ms` | Tiempo de ese kernel/canal. |
| `h2d_ms`, `d2h_ms` | Transferencias sincronizadas, reloj monotónico `perf_counter`; sumadas entre canales cuando aplica. |
| `allocation_ms` | Reservas del dispositivo medidas en host. |
| `decode_prepare_ms` | Verificación/decodificación RGB y preparación. |
| `encode_ms` | Preparación del PNG y de la salida float32 cuando se pide validación. |
| `queue_ms` | Espera antes de que el hilo GPU atienda la tarea. |
| `server_processing_ms` | Desde que el trabajador GPU comienza hasta terminar archivos temporales; no incluye espera en cola, WebFlux ni Supabase. |
| `processing_ms` de k6 | Envío a WebFlux, consultas, esperas, persistencia y descarga completa del PNG. Solo tareas completas válidas. |

No sumar campos anidados para reconstruir una latencia. No restar relojes de equipos distintos. RGB aumenta operaciones y transferencias; su impacto real debe medirse, no suponerse despreciable por utilizar GPU.

El hilo GPU atiende de forma serial con capacidad total dos. HTTP puede ser simultáneo sin kernels simultáneos. Java limita a ocho solicitudes en coordinación para acotar memoria; las adicionales reciben 429. Un rechazo GPU después de un 202 queda como `rejected` en el historial. La indisponibilidad NVIDIA produce diagnóstico y no activa procesamiento CPU.
