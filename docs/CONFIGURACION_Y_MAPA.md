# Claves de Supabase y mapa del proyecto

Este documento explica **qué editar y dónde**. Los ejemplos contienen marcadores; no son credenciales reales.

## 1. Configuración del servidor: `.env` en la raíz

Copiar `.env.example` a `.env`. Docker Compose lee este archivo al ejecutar `docker compose` desde la raíz.

| Variable | Qué pegar | Dónde obtenerlo / uso |
|---|---|---|
| `SUPABASE_URL` | `https://identificador.supabase.co` | URL del proyecto, sección Connect / API del panel. Backend y móvil deben usar el mismo proyecto. |
| `SUPABASE_PUBLISHABLE_KEY` | Clave publicable; también admite `anon` heredada | API Keys. Se usa en Auth y en solicitudes con JWT de usuario. Puede estar en la APK. |
| `SUPABASE_SECRET_KEY` | Clave secreta de servidor o `service_role` heredada | API Keys, revelar solo en su servidor. Permite a WebFlux guardar historial, métricas y archivos. **Nunca en APK.** |
| `GPU_INTERNAL_KEY` | Secreto aleatorio propio, al menos 24 caracteres | Generar con `secrets.token_urlsafe(32)`. Compose lo entrega a Java y Python. No es una clave de Supabase. |
| `API_PORT` | `8080` por defecto | Puerto del servidor visible al teléfono/túnel. |
| `GPU_CAPACITY` | `2` por defecto | Una tarea activa y otra en espera dentro del servicio GPU. |
| `MAX_IMAGE_BYTES` | `20971520` por defecto | Máximo 20 MiB por entrada. |
| `MAX_PIXELS` | `16000000` por defecto | Máximo de píxeles RGB, no cantidad de canales. |

No se necesita la contraseña de la base de datos, cadena JDBC ni el JWT secret. Se usa HTTP con `WebClient`; para validar una sesión se consulta `/auth/v1/user` con el token del usuario.

Para cambiar variables del contenedor:

```powershell
docker compose up -d --force-recreate
```

Si cambian código o dependencias:

```powershell
docker compose up -d --build
```

## 2. Configuración pública de la APK

Hay dos formas, usar una:

**A. Primera apertura:** compilar sin claves. La app solicita URL Supabase, clave publicable/anon y URL del backend. Guarda solo esos datos públicos en las preferencias locales. Rechaza claves `sb_secret_` y JWT con rol `service_role`.

**B. Constantes de compilación:** copiar `mobile/config/app.example.json` a `mobile/config/app.json`:

```json
{
  "SUPABASE_URL": "https://TU_PROYECTO.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "TU_PUBLICABLE_O_ANON",
  "API_URL": "https://TU_TUNEL_O_SERVIDOR"
}
```

Después, dentro de `mobile`:

```powershell
flutter build apk --release --dart-define-from-file=config/app.json
```

Los valores guardados durante una primera apertura prevalecen sobre los de compilación. Para cambiar de proyecto Supabase, borrar datos de la app. Para cambiar solo el backend, pulsar el icono de configuración, disponible también antes de iniciar sesión.

La APK conserva su sesión usando el cliente oficial Supabase Flutter. Las contraseñas se envían a Supabase Auth, no al servicio GPU. No agregar secretos a `main.dart`, al manifiesto Android ni a Gradle.

## 3. Qué se configura en Supabase

| Recurso | Archivo que lo reproduce |
|---|---|
| Perfiles relacionados con `auth.users` | `supabase/001_schema.sql` |
| Catálogo de filtros y parámetros | `supabase/002_filters.sql` |
| Solicitudes, historial y métricas | `supabase/001_schema.sql` |
| Publicaciones, likes y comentarios | `supabase/001_schema.sql` |
| Propiedad y permisos RLS | Final de `supabase/001_schema.sql` |
| Bucket privado `upsglam` | `supabase/001_schema.sql` |
| Tablas de Realtime | Bloque final del mismo SQL |
| Registro/confirmación por correo | Panel Authentication del proyecto |

`SUPABASE_SECRET_KEY` permite saltar RLS; por eso **solo el backend la utiliza** y verifica primero al usuario autenticado. Al firmar una imagen, el backend comprueba que pertenece al historial del usuario o que es el resultado de una publicación visible. El móvil jamás elige una ruta arbitraria para que el servidor la firme.

Los usuarios no tienen permisos de escritura directa sobre `processing_jobs` y `gpu_metrics`. Tampoco pueden subir o borrar objetos directamente en el bucket con su clave pública. Sus publicaciones, likes y comentarios sí están protegidos por propietario mediante RLS, además de las comprobaciones del backend.

## 4. Dónde está cada parte principal

### Flutter / Android

| Archivo | Responsabilidad |
|---|---|
| `mobile/lib/main.dart` | Inicialización, tema, API, utilidades de imagen y guardado. |
| `mobile/lib/api.dart` | Cliente REST autenticado y envío multipart. |
| `mobile/lib/screens/setup.dart` | Configuración pública inicial. |
| `mobile/lib/screens/auth.dart` | Registro, ingreso, confirmación y puerta de sesión. |
| `mobile/lib/screens/home.dart` | Navegación principal y cierre de sesión. |
| `mobile/lib/screens/editor.dart` | Carga RGB, catálogo, parámetros, envío y consulta del estado. |
| `mobile/lib/screens/job_card.dart` | Resultado, métricas, guardado y publicación. |
| `mobile/lib/screens/history.dart` | Historial propio y paginación. |
| `mobile/lib/screens/feed.dart` | Feed, likes, edición/eliminación y suscripciones Realtime. |
| `mobile/lib/screens/comments.dart` | Comentarios en tiempo real y eliminación propia. |
| `mobile/lib/screens/profile.dart` | Perfil y biografía. |
| `mobile/android/app/src/main/kotlin/ec/edu/ups/upsglam/MainActivity.kt` | Selector Android para guardar PNG mediante Storage Access Framework; no necesita permiso global de almacenamiento. |
| `mobile/android/app/src/main/AndroidManifest.xml` | Internet y HTTP permitido para demostración LAN. |
| `mobile/pubspec.yaml` y `pubspec.lock` | Dependencias fijadas y resolución exacta. |

### Java / WebFlux

Ruta base: `backend/src/main/java/ec/edu/ups/upsglam/`.

| Archivo | Responsabilidad |
|---|---|
| `Application.java` | Entrada de Spring Boot. |
| `AuthFilter.java` | Valida sesión contra Auth; obtiene `uid` y JWT de usuario. |
| `Api.java` | Endpoints de perfil, filtros, tareas, feed, publicaciones, likes y comentarios. |
| `Jobs.java` | Estado de tareas, llamada GPU, correlación, métricas, archivos en Storage y recuperación de fallos. |
| `Supabase.java` | HTTP reactivo a Auth, PostgREST y Storage, con separación de claves públicas/secretas. |
| `Errors.java` / `ApiError.java` | Respuestas controladas y mensajes de error. |
| `backend/src/main/resources/application.yml` | Vincula variables de entorno, límites HTTP y puerto. |
| `backend/pom.xml` | Java 21, Spring Boot y pruebas. |

No se utiliza `.block()` en controladores o en la integración. Las llamadas de red usan `WebClient`; el hash binario se deriva a `boundedElastic`. El trabajo CUDA ocurre en el otro servicio. La cola GPU no convierte automáticamente dos solicitudes HTTP en dos kernels simultáneos.

### Python / GPU

| Archivo | Responsabilidad |
|---|---|
| `gpu/app/api.py` | API interna, autenticación compartida, validación y temporales. |
| `gpu/app/worker.py` | Único hilo propietario del contexto CUDA y cola limitada. |
| `gpu/app/core.py` | Lectura a RGB, límites, conversión PNG y métricas generales; no usa filtros de bibliotecas. |
| `gpu/app/engine.py` | Contexto, compilación, memoria, eventos y lanzamientos. |
| `gpu/app/filters/__init__.py` | Registro de los seis filtros y validación de parámetros. |
| `gpu/app/filters/<id>.py` | Definición y secuencia de cada efecto. |
| `gpu/app/kernels.cu` | Motor común de convolución RGB. No es un ejecutable CUDA C aparte. |
| `gpu/app/filters/ups_ilustrado.py` | Parámetros y kernels específicos de Sobel y composición UPS en un mismo módulo. |
| `gpu/app/legacy/` | Tres kernels anteriores y sus adaptadores; ahora se invocan por canal RGB. |
| `gpu/gunicorn.conf.py` | Un proceso HTTP, ocho hilos y sin recarga; el contexto no se comparte entre procesos. |

Para cambiar un filtro, empezar en su módulo. Para cambiar cómo se distribuye trabajo o se mide, revisar `engine.py` y los kernels. Si cambia la matemática o el significado de parámetros, incrementar su versión en catálogo, métricas y SQL, conservar los datos anteriores y volver a validar.

## 5. Dónde quedan los datos

| Dato | Ubicación |
|---|---|
| Cuentas y contraseñas | Supabase Auth. No en tablas propias. |
| Perfil | PostgreSQL `profiles`. |
| Solicitudes y estados | PostgreSQL `processing_jobs`. |
| Métricas GPU por solicitud | PostgreSQL `gpu_metrics`, vinculada a solicitud y usuario. |
| Publicaciones | PostgreSQL `posts`. |
| Interacciones | PostgreSQL `likes` y `comments`. |
| Imágenes terminadas | Bucket privado `upsglam`: `<user_uuid>/<request_uuid>/original.png` y `result.png`. |
| Temporales GPU | `/app/runtime/<request_uuid>/` dentro del contenedor. No son el almacenamiento definitivo. |
| Salida float32 de pruebas pequeñas | `raw.npy` temporal, solo accesible con clave interna y validación ≤4096 píxeles. |
| Resultados experimentales | `results/` en su computadora; no se suministran como si ya se hubieran medido. |
| Cuentas sintéticas de pruebas | `tests/users.json`, privado y excluido de Git. |
| Referencia validada de carga | `tests/load/reference.json`, generado tras integración real. |

La limpieza temporal se ejecuta al recibir peticiones internas: TTL de una hora y máximo 24 resultados no activos. Los datos temporales también desaparecen al recrear el contenedor. Un fallo durante persistencia intenta eliminar los dos objetos de Storage; si falla esa limpieza por indisponibilidad externa, puede quedar un objeto huérfano bajo el UUID, revisable desde Storage. No se elimina una imagen terminada al borrar su publicación porque continúa perteneciendo al historial privado.

Tras reiniciar WebFlux, las tareas que quedaron `queued/running` se marcan fallidas. No hay reintento automático que duplique procesamiento; el usuario revisa historial antes de volver a enviar. Esta implementación utiliza un único backend y un único trabajador GPU.

## 6. Archivos que sí se suben a GitHub

Código, Dockerfiles, `docker-compose.yml`, SQL, pruebas, datos RGB deterministas, `pubspec.lock`, ejemplos sin claves y documentación. Al subir archivos arrastrando en GitHub, no seleccionar los privados: `.gitignore` no reemplaza esa revisión manual. No subir `.env`, `mobile/config/app.json`, `tests/users.json`, entornos, cachés, binarios de SDK ni contraseñas. Los CSV/JSON reales deben compartirse mediante una carpeta revisada y sanitizada o un enlace de evidencias accesible, junto con el commit exacto.

Los nombres e integrantes del informe no se configuran en un JSON obligatorio: colóquenlos en su informe y en la sección de contribuciones que preparen para la entrega.
