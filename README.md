# UPSGlam

Plataforma Android de imágenes **a color (RGB)** para el proyecto de interciclo de Computación Paralela. Integra Flutter, Java/Spring WebFlux, Flask/PyCUDA y Supabase. Los siete efectos se calculan con kernels propios; ninguna ruta de producción reemplaza la GPU por CPU.

## Comenzar

1. Sigue [la ejecución paso a paso](docs/EJECUCION_PASO_A_PASO.md).
2. Consulta [las claves y el mapa del proyecto](docs/CONFIGURACION_Y_MAPA.md).
3. Ejecuta [las pruebas funcionales y de rendimiento](docs/PRUEBAS.md).

Necesitas una GPU NVIDIA accesible desde Docker y un proyecto Supabase propio. El repositorio no contiene credenciales ni resultados de experimentos inventados. Consulta [qué se verificó en la preparación](docs/VALIDACION_LOCAL.md).

## Arquitectura

```mermaid
flowchart TD
    A[APK Flutter] -->|REST y token de usuario| B[Spring WebFlux]
    B -->|Red interna y clave interna| C[Flask y trabajador PyCUDA]
    C --> D[GPU NVIDIA]
    B --> E[Supabase Auth y PostgreSQL]
    B --> F[Supabase Storage privado]
    A -->|Autenticación y Realtime| E
    A -->|URLs firmadas de imágenes| F
```

La aplicación inicia sesión con Supabase Auth. WebFlux valida el token consultando Auth y obtiene el identificador de usuario; no confía en un `user_id` enviado por el móvil. Coordina los procesos, guarda las imágenes en Storage y persiste historial y métricas. El servicio GPU solo se publica dentro de la red de Compose y recibe una clave interna.

Las tareas pasan por `queued`, `running`, `completed`, `failed` o `rejected`. Una respuesta HTTP 202 solo confirma la recepción: el móvil consulta el estado hasta que el resultado está almacenado y puede descargarse. Cada solicitud tiene UUID, usuario y archivos propios. Solo se pueden publicar resultados propios completados.

La navegación incluye Feed, Foros, Buscar, Procesar y Perfil. Los tres foros públicos permiten publicar tablones sobre logros, lluvia en la universidad y vacaciones; no son chats. Al publicar el tercer post se registra el logro, se comparte automáticamente en Logros y se desbloquea el filtro Goku. Las fotos que se publiquen con Goku también se comparten en Logros. Likes, comentarios, logros y respuestas en foros generan notificaciones en la bandeja del Feed. La foto de perfil también se procesa con UPS ilustrado y se guarda como solicitud del historial, sin crear ni contar como publicación. Cada filtro seleccionado en el carrusel crea una solicitud persistente, incluso si el usuario no publica el resultado. Desde Procesar se puede guardar el PNG en el dispositivo o publicar ese mismo procesamiento. En Perfil, el menú de tres líneas abre Editar perfil y el Historial técnico, organizado en publicaciones y todas las solicitudes.

## Siete efectos RGB

| ID estable | Operación |
|---|---|
| `media` | Convolución media de 3×3, 9×9 o 21×21 por canal. |
| `nitidez` | Realce 3×3 por canal. |
| `laplaciano` | Laplaciano 3×3 por canal; absoluto al visualizar. |
| `relieve` | Convolución direccional 3×3; desplazamiento de 128 al visualizar. |
| `radial_zoom_blur` | Desenfoque Zoom Radial; 9 muestras bilineales por canal hacia el centro, convolución espacialmente variable, intensidad fija 0.2. |
| `ups_ilustrado` | Gauss y Sobel RGB, cuantización/tinte por canal y banda azul/amarilla con letras UPS. |
| `goku_overlay` | Composición alpha de la imagen Goku en el costado inferior derecho; se desbloquea al publicar tres posts. |

**No se convierte la entrada a escala de grises.** Las imágenes se decodifican como RGB. Media, nitidez y laplaciano reutilizan los kernels anteriores sin modificar sus operaciones: se ejecutan separadamente sobre R, G y B. Los nuevos kernels usan RGB intercalado y un hilo por píxel con tres canales. La composición UPS se calcula enteramente en GPU; su tipografía bitmap es propia y no pretende reproducir el logotipo oficial. [Matemática, parámetros y bordes](docs/FILTROS_Y_METRICAS.md).

## Componentes

| Carpeta | Contenido |
|---|---|
| `mobile/` | App Flutter, pantallas por módulo y proyecto Android instalable. |
| `backend/` | Integrador Java 21 / Spring Boot 3.5.7 y WebFlux. |
| `gpu/` | Servicio Flask, trabajador CUDA único, siete módulos de filtros y pruebas. |
| `supabase/` | SQL reproducible: tablas, relaciones, RLS, Storage y Realtime. |
| `tests/` | Datos RGB, integración real con dos sesiones y escenario k6. |
| `tools/` | Preparación de datos, cuentas sintéticas, entorno y resumen de carga. |
| `docs/` | Guías de ejecución, configuración, API, filtros y validación. |

No se incluyen C/C++ secuencial, CUDA C ejecutable, Python secuencial de las prácticas, CMake, campañas antiguas, entornos virtuales ni cachés. `gpu/tests/reference.py` contiene únicamente referencias pequeñas de validación; no es un motor de procesamiento ni un fallback.

## Arranque resumido (PowerShell, raíz del proyecto)

```powershell
Copy-Item .env.example .env
# Completar .env y ejecutar los SQL 001–006 en orden.
docker compose build
docker compose up -d
docker compose ps
Invoke-RestMethod http://localhost:8080/health
```

En un proyecto Supabase existente con las migraciones 001–005 aplicadas, ejecutar únicamente `supabase/006_profile_avatar.sql`. En una instalación nueva ejecutar 001–006 en ese orden.

La guía detallada incluye la comprobación NVIDIA, las claves, la compilación de APK, conexión desde teléfono, túnel opcional y resolución de errores. Compose comunica el backend con `http://gpu:5000`, no con `localhost`.

## Modelo relacional

```mermaid
erDiagram
    profiles ||--o{ processing_jobs : solicita
    filters ||--o{ processing_jobs : aplica
    processing_jobs ||--o| gpu_metrics : registra
    processing_jobs ||--o| posts : publica
    profiles ||--o{ posts : posee
    posts ||--o{ comments : recibe
    posts ||--o{ likes : recibe
    profiles ||--o{ comments : escribe
    profiles ||--o{ likes : registra
    profiles ||--o{ forum_posts : publica
    forums ||--o{ forum_posts : contiene
    profiles ||--o{ user_achievements : desbloquea
```

`profiles.id` referencia `auth.users`. El historial y las métricas solo se escriben desde el backend con la clave secreta. La lectura del historial se limita al propietario mediante RLS. Publicaciones, likes y comentarios son visibles a usuarios autenticados; las modificaciones respetan su propietario. Las contraseñas pertenecen exclusivamente a Supabase Auth.

Los foros y sus publicaciones son visibles a usuarios autenticados; el logro Goku se conserva aunque luego se eliminen posts. Los originales son privados. Los resultados publicados se distribuyen a usuarios autenticados mediante URLs firmadas de diez minutos. Eliminar una publicación conserva el historial privado; una URL ya emitida puede seguir siendo válida hasta caducar.

## Reproducibilidad

- GPU: `nvidia/cuda:12.6.3-devel-ubuntu22.04`, Python 3.10, PyCUDA 2024.1, Flask 3.1.0; requisitos fijados en `gpu/requirements.txt`.
- Backend: Java 21, Spring Boot 3.5.7, Maven 3.9.9 en Docker.
- Móvil: Flutter 3.29.3 / Dart 3.7; dependencias directas fijadas y `pubspec.lock` entregado.
- Supabase: servicio externo; ejecutar las migraciones SQL y registrar la versión PostgreSQL real del proyecto.
- Pruebas: k6 0.57.0, datos RGB deterministas con SHA-256. El plan usa tres niveles de carga, estrés limitado, drenaje y recuperación; repetir la campaña principal.

Guardar el commit entregado, la configuración pública del entorno y los resultados reales en `results/`. No publicar `.env`, `tests/users.json` ni claves secretas. La APK académica utiliza firma de demostración; una distribución en tienda requiere una firma propia.

## Fuentes de integración

- [Spring WebClient](https://docs.spring.io/spring-framework/reference/web/webflux-webclient.html)
- [Supabase con Flutter](https://supabase.com/docs/guides/getting-started/tutorials/with-flutter)
- [RLS de Supabase](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [Realtime Postgres Changes](https://supabase.com/docs/guides/realtime/postgres-changes)
- [Compilar Android con Flutter](https://docs.flutter.dev/deployment/android)
