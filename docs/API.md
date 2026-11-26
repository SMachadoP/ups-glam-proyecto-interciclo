# Contrato HTTP

La API que consume la APK y k6 es **WebFlux, puerto 8080**. Todas las rutas `/api/*` requieren `Authorization: Bearer <access_token_de_usuario>`. Las credenciales del usuario se obtienen con Supabase Auth; no existe un login paralelo en Java.

| Método y ruta | Campos / resultado |
|---|---|
| `GET /health` | Público. Estado del proceso WebFlux; no asegura el flujo completo. |
| `GET /api/filters` | Catálogo con ID, versión, descripción y esquema de parámetros. |
| `GET /api/me` | Perfil autenticado. |
| `PATCH /api/me` | JSON `display_name` (1–60), `bio` (máximo 300). |
| `POST /api/process` | Multipart: `image`, `filter`, `parameters` (objeto JSON serializado), `threads` (128/256/512). Devuelve 202 y `request_id`, `user_id`, `status`. |
| `GET /api/jobs/{uuid}` | Solo propietario. Estado, error, métricas y URLs firmadas cuando existen. |
| `GET /api/history?offset=0` | Hasta 20 solicitudes propias, de más reciente a más antigua. |
| `GET /api/posts?offset=0` | Feed cronológico, 20 elementos, imagen, nombre visible, likes y comentarios. |
| `POST /api/posts` | JSON `job_id`, `caption` (1–1000). Solo tarea propia completada. |
| `PATCH /api/posts/{uuid}` | JSON `caption`, solo propietario. |
| `DELETE /api/posts/{uuid}` | Solo propietario; conserva historial e imagen privada. |
| `PUT /api/posts/{uuid}/like` | Like propio; clave compuesta evita duplicados. |
| `DELETE /api/posts/{uuid}/like` | Retira like propio. |
| `GET /api/posts/{uuid}/comments` | Comentarios con autor, máximo 100 por consulta. |
| `POST /api/posts/{uuid}/comments` | JSON `body` (1–1000). |
| `DELETE /api/comments/{uuid}` | Borra comentario propio. |

Errores incluyen `status: error` y `error` legible. Casos principales: 400 parámetros, 401 sesión, 404 recurso inexistente/no autorizado, 409 estado incompatible, 413 tamaño, 429 capacidad del backend y 502/503 integración no disponible. Si la tarea ya fue aceptada, consultar `GET /api/jobs/{uuid}`: el fallo GPU o Storage queda como `failed` o `rejected`; no se convierte en éxito HTTP de procesamiento.

Ejemplo (CMD, token temporal guardado por ustedes en `%TOKEN%`):

```bat
curl.exe -H "Authorization: Bearer %TOKEN%" -F "image=@tests/data/rgb_256.png" -F "filter=media" -F "parameters={\"mask\":9}" -F "threads=256" http://localhost:8080/api/process
curl.exe -H "Authorization: Bearer %TOKEN%" http://localhost:8080/api/jobs/UUID_DEVUELTO
```

No pegar tokens reales en README público. PowerShell utiliza otra sintaxis para variables; los scripts incluidos evitan necesitar copiar el token manualmente.

Una tarea final contiene, entre otros:

```json
{
  "request_id": "uuid",
  "user_id": "uuid",
  "status": "completed",
  "filter_id": "media",
  "parameters": {"mask":9},
  "original_url": "https://...URL_firmada...",
  "result_url": "https://...URL_firmada...",
  "sha256_result": "hash_del_png",
  "metrics": {
    "request_id": "uuid",
    "user_id": "uuid",
    "width":1024,
    "height":1024,
    "block":[256,1,1],
    "grid":[4096,1,1],
    "total_threads":3145728,
    "kernel_ms": "numero_real_medido",
    "details": {"launches":[],"backend":"pycuda_real","unit":"ms"}
  }
}
```

El ejemplo no es una medición; en respuestas reales `kernel_ms` es numérico. La lista real `launches` contiene cada lanzamiento, canal cuando aplica, dimensiones y tiempo. Antes de lanzar kernels no se crean valores GPU ficticios: la tarea fallida tiene `metrics: null`.

## Servicio privado Flask

No se expone al teléfono. WebFlux usa `http://gpu:5000` en Compose y envía `X-Internal-Key`.

- `GET /health`: diagnóstico NVIDIA e inicialización, público solo dentro de la red interna.
- `GET /filters`: catálogo.
- `POST /process`: multipart `request_id`, `user_id`, `image`, `filter`, `parameters`, `threads`; devuelve métricas cuando terminó el cálculo y la escritura temporal.
- `GET /files/{uuid}/original|result`: PNG para que Java lo persista.
- `GET /files/{uuid}/raw`: float32 NPY solo si se solicitó `validation=true` con imagen pequeña.

El servicio no decide identidad de usuarios externos: confía únicamente en WebFlux autenticado con la clave interna. No publicar su puerto 5000 ni incluir esa clave en la APK.
