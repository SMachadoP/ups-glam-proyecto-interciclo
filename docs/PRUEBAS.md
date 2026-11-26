# Validación y experimentos

## 1. Separar los alcances

| Comprobación | Qué demuestra | Qué no demuestra |
|---|---|---|
| Tests locales Python con `TestEngine` | Contrato HTTP, RGB, errores y aislamiento de archivos | GPU física ni equivalencia numérica |
| Tests Java con dobles de dependencias | Sesiones, identidad, contrato multipart y validaciones | Supabase real ni NVIDIA |
| `flutter analyze` y `flutter test` | Análisis del código Dart y contrato del cliente | Instalación Android, Realtime o guardado nativo |
| `test_real_gpu.py` | Kernels NVIDIA reales y valores RGB antes del recorte | Flujo completo de Supabase/APK |
| `check_platform.py` | Flujo real WebFlux–PyCUDA–Supabase, seis efectos, propietarios y resultado | Realtime entre teléfonos y recorrido visual de APK |
| Plan k6 | Carga, estrés, recuperación, imagen final e integridad por usuario | Una aceleración garantizada o un número mínimo exigido de usuarios |

No registrar tests omitidos como aprobados. No presentar una tarea aceptada como una imagen completada.

## 2. Matrices conocidas y GPU real

Dentro del contenedor GPU ya arrancado:

```powershell
docker compose exec -e GPU_TEST_URL=http://localhost:5000 gpu python -m pytest tests/test_real_gpu.py -q -s
```

Hay 72 combinaciones: entradas 1×1, 3×3 y 17×19, tres configuraciones de hilos y ocho configuraciones de efecto (media3/9/21 y los otros cinco). Los canales tienen valores diferentes; así se detecta una conversión a gris o una mezcla de canales. La referencia escalar solo se utiliza con matrices pequeñas y no participa en producción.

La tolerancia absoluta es `1e-3` y relativa cero en unidades de canal, antes de redondeo/recorte. Se imprimen UUID, error máximo/medio y métricas. Se comprueban bordes, cobertura no múltiplo de bloque y suma de hilos lanzados. La composición UPS verifica región y regla, además de sus convoluciones.

Conservar la salida y comprobar el código de retorno. Una ejecución sin `GPU_TEST_URL` omite estos casos deliberadamente.

## 3. Integración funcional real y evidencia APK

Ejecutar `tests/integration/check_platform.py` como indica la guía. Usa cuentas existentes de pruebas, no una clave administrativa. Comprueba:

- Autenticación y dos identidades distintas.
- Seis filtros RGB y resultado visual frente a referencia pequeña; tolerancia visual máxima una unidad por redondeo.
- Hash del PNG descargado, UUID, usuario, dimensiones, métricas y backend real.
- Dos imágenes distintas enviadas simultáneamente desde dos usuarios; no intercambio de resultados.
- Lectura ajena rechazada por WebFlux y por RLS de la Data API.
- Solicitud inválida con métricas no disponibles y posterior solicitud válida.
- Publicación propia, rechazo de edición ajena, like, comentario, edición y eliminación.
- Escenario base media9 RGB1024: validación de píxeles interiores/bordes y hash de referencia para k6.

Completar manualmente esta tabla, guardando capturas o video **de su ejecución real**:

| Prueba APK | Entrada/pasos | Esperado | Evidencia que guardar |
|---|---|---|---|
| Sesión | Registrar, confirmar si aplica, entrar y salir | Sesión y perfil correctos | Pantallas y cuenta de prueba, sin contraseña |
| Seis filtros | Foto color con canales distinguibles | Original y salida RGB; UPS reconocible | Una salida por efecto y parámetros |
| Guardado | Pulsar Guardar PNG y elegir carpeta | PNG abre fuera de la app | Selector Android y archivo abierto |
| Historial | Procesar y volver a consultar | Imágenes, filtro, estado y métricas propios | UUID y fila de historial |
| Publicación | Publicar, editar y eliminar propia | Feed coherente y propiedad respetada | Dos sesiones |
| Realtime | Like/comentario desde sesión B con A abierta | A cambia sin refrescar manualmente | Video o capturas de ambas sesiones |
| Inválidos | Archivo no imagen, exceso de tamaño/dimensiones, filtro y parámetros prohibidos | Rechazo claro y continuidad | HTTP/estado final y recuperación |
| Fallo de servicio | Indisponibilidad GPU o petición fallida controlada y nueva válida | Fallo registrado y recuperación tras restablecer | Logs correlacionados por UUID |

Un teléfono físico diferente del servidor demuestra acceso remoto. Las cuentas de carga no requieren un teléfono por usuario virtual.

## 4. Plan k6: escenario principal

Imagen RGB1024 determinista, media9, 256 hilos. Mantener iguales GPU, datos, filtro y parámetros. Se elige una configuración común para medir carga sin mezclar factores; los seis efectos se cubren en validación funcional. `reference.json` se genera por la integración real; no editar un hash para esconder una discrepancia.

Fases predeterminadas:

| Fase | Usuarios / duración |
|---|---|
| Calentamiento | Rampa de 5 s y 10 s a un usuario; métricas propias separadas de las estables |
| Carga 1 | 1 usuario durante 45 s |
| Carga 2 | Rampa de 2 s y 2 usuarios durante 45 s |
| Carga 3 | Rampa de 2 s y 4 usuarios durante 45 s |
| Estrés | Rampa de 5 s a 8 y sostener 45 s; rampa de 5 s al máximo 16 y sostener 45 s |
| Drenaje | Reducir a cero y esperar 300 s; no enviar tareas nuevas |
| Recuperación | Rampa de 2 s a 1 y sostener 45 s; finalizar |

Cada VU corresponde a una cuenta autenticada distinta. El máximo 16 es el límite de seguridad del plan entregado: sobrepasa la capacidad de coordinación de ocho y la capacidad GPU de dos, permitiendo observar esperas/rechazos sin exigir una caída. No afirma que 16 sea la capacidad máxima del hardware. Si se modifica `MAX_VUS`, registrar el cambio y proporcionar ese número de cuentas. No superar límites o cuotas del servicio externo sin controlar la prueba.

El escenario termina al completar la progresión o al interrumpirlo por un problema que deben documentar. No continuar indefinidamente ni presentar intentos interrumpidos como completos. El umbral de 300 s es una condición del cliente/plan, no una exigencia de rendimiento de la asignatura. Si aparece indisponibilidad sostenida, detener el incremento, conservar datos y realizar recuperación con carga reducida.

`HOLD_SECONDS`, `DRAIN_SECONDS`, `MAX_VUS`, `API_URL` y `USERS_FILE` son variables opcionales de k6. Cambiarlas altera el protocolo y debe constar en el informe.

## 5. Qué mide y verifica

La medición propia `processing_ms` comienza antes de enviar el multipart a WebFlux y termina tras descargar un PNG válido desde Storage. Incluye consultas de estado, colas, PyCUDA y persistencia; no usa solo el HTTP 202. Comprueba usuario, UUID, filtro, dimensiones, backend, hash del resultado y métricas vinculadas.

Las métricas HTTP nativas de k6 cuentan también consultas; **no son imágenes por segundo**. Usar `completed_images` para imágenes exitosas, `started_images` como intentos y `failed_images`, `rejected_images`, `incomplete_images` como categorías diferentes. Los fallos no entran en la distribución de latencia de éxitos. Un intento sin evento terminal registrado, por ejemplo por interrupción de un VU, se contabiliza como incompleto al consolidar. Se conserva su cantidad en el denominador de errores/rechazos.

La función de resumen calcula mediana y percentil 95 por fase, una ventana observada desde el primer intento hasta el último evento de esa fase y `éxitos/ventana`. Esa ventana puede incluir la finalización de tareas que comenzaron durante una meseta y terminaron después; documentar su alcance. El drenaje permite distinguir recuperación de trabajo acumulado. No sumar mediana de kernel a mediana de cola para reconstruir la mediana completa.

Repetir la campaña principal al menos una vez, guardar cada corrida en carpeta distinta y comentar diferencias. Registrar:

- Equipo servidor y GPU, software, commit e IDs de imágenes Docker.
- Equipo generador, URL usada y condiciones de red (loopback/LAN/túnel).
- Número de cuentas/VU, progresión, duración y configuraciones.
- Mediana, p95, imágenes exitosas/s, total de intentos y errores/rechazos/incompletos.
- Métricas GPU correlacionadas por UUID y recuperación respecto de la carga inicial.

La línea de comandos completa está en [EJECUCION_PASO_A_PASO.md](EJECUCION_PASO_A_PASO.md). Los logs JSON por tarea no contienen contraseñas ni tokens. Revisar cualquier exportación de cabeceras antes de compartir.

## 6. Resultados para el informe

Guardar en `results/`: validación numérica, `functional/functional.json`, dos corridas k6 con CSV, resumen y logs de solicitudes, diagnóstico de entorno, logs de servicios y evidencias APK. Las mediciones de la práctica 3 no se reutilizan como si fueran las de esta plataforma RGB.

Responder con evidencia: cómo cambian mediana/p95/éxitos y errores; dónde aparece la degradación; cuánto corresponde a kernel, cola y resto del sistema; si se recupera; límites de Supabase/red/generador y una mejora concreta. No se exige una comparación CPU–GPU completa ni alcanzar una latencia o cantidad mínima de usuarios.
