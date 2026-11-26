# Ejecución paso a paso de UPSGlam

Esta guía usa **PowerShell en Windows**. Ejecuta los comandos desde la carpeta `upsglam`, salvo cuando se indique `mobile`. No ejecutes comandos del proyecto desde `C:\Windows\System32`. Los dos contenedores se ejecutan en el equipo con NVIDIA; el teléfono solo instala la APK.

## 1. Preparar el servidor del laboratorio

Instalar o verificar Docker Desktop con contenedores Linux y WSL2. Conservar el controlador NVIDIA de Windows compatible con CUDA 12.6. No es necesario instalar PyCUDA en Windows ni configurar MSVC para este proyecto: PyCUDA y `nvcc` están dentro del contenedor.

```powershell
Set-Location "C:\ruta\upsglam"
nvidia-smi
docker version
docker compose version
docker run --rm --gpus all nvidia/cuda:12.6.3-devel-ubuntu22.04 nvidia-smi
```

En Linux nativo se necesita el controlador NVIDIA y NVIDIA Container Toolkit configurado para Docker. El controlador lo proporciona el anfitrión; la imagen contiene CUDA Toolkit. Si falla el último comando, resolver el acceso GPU antes de continuar.

## 2. Crear Supabase y reproducir la base de datos

1. Crear un proyecto propio en Supabase y esperar que termine su preparación.
2. Abrir **SQL Editor** en ese proyecto.
3. Abrir `supabase/001_schema.sql`, copiar TODO y ejecutarlo una sola vez en un proyecto nuevo. Crea perfiles, filtros, solicitudes, métricas, publicaciones, likes, comentarios, permisos, bucket privado y publicación Realtime.
4. Ejecutar `supabase/002_filters.sql`; registra los seis efectos.
5. Revisar que exista el bucket privado `upsglam`. No convertirlo en público.
6. En autenticación, habilitar registro e inicio de sesión por correo y contraseña. Si la confirmación de correo está habilitada, el usuario debe confirmar su cuenta antes de ingresar. La app muestra ese aviso. Las cuentas sintéticas del paso 9 se crean confirmadas mediante el API administrativo.
7. Revisar en Realtime que `posts`, `likes` y `comments` estén habilitadas; el SQL ya intenta agregarlas a `supabase_realtime`.

Si la migración falla, no continuar como si se hubiese ejecutado. El bloque es transaccional: revisar el error y ejecutar de nuevo tras resolverlo. Para una base donde ya se aplicó, no repetir `001_schema.sql`.

## 3. Colocar las claves

```powershell
Copy-Item .env.example .env
python -c "import secrets; print(secrets.token_urlsafe(32))"
notepad .env
```

Completar `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` y `SUPABASE_SECRET_KEY` con los valores de su proyecto. Como clave pública también se admite `anon` de las claves heredadas. Para el backend, usar clave secreta o `service_role` heredada. Pegar el secreto aleatorio generado como `GPU_INTERNAL_KEY`.

**El valor secreto y service_role solo van en `.env` del servidor. Nunca se pegan en Flutter, en la APK ni en GitHub.** No hace falta la contraseña de PostgreSQL ni el JWT secret: el backend consume las APIs HTTP y valida sesiones contra Auth. [Mapa completo](CONFIGURACION_Y_MAPA.md).

## 4. Construir y arrancar

```powershell
docker compose build
docker compose up -d
docker compose ps
docker compose logs --tail 80 gpu
docker compose logs --tail 80 backend
Invoke-RestMethod http://localhost:8080/health
```

La compilación de PyCUDA puede tardar al iniciar; Compose espera la salud de GPU antes de arrancar Java. Al principio `/health` puede devolver 503 mientras verifica el historial en Supabase; esperar unos segundos. Su estado correcto confirma que WebFlux está en ejecución y completó esa recuperación inicial; la prueba protegida desde la app comprueba también Auth y la base de datos.

Comprobar NVIDIA y el contexto real:

```powershell
docker compose exec gpu nvidia-smi
docker compose exec gpu python -c "import requests,json; print(json.dumps(requests.get('http://localhost:5000/health').json(),indent=2))"
```

Esperar `backend: pycuda_real`. Sin GPU la salud devuelve 503; no se sustituye el cálculo por CPU.

## 5. Preparar la aplicación Android

En la computadora que compila la APK, instalar **Flutter 3.29.3**, Android Studio/SDK y un JDK compatible con el proyecto Android. No necesita NVIDIA. Android Studio debe tener SDK 35 y NDK 27.0.12077973 (SDK Manager → SDK Tools → NDK, mostrar detalles). Gradle puede descargarlos tras aceptar sus licencias.

```powershell
flutter --version
flutter doctor
flutter doctor --android-licenses
Set-Location mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Si recibiste `UPSGlam_Android.apk` junto al ZIP, ya es una compilación release sin claves: puedes instalarla y usar la pantalla inicial. Los pasos siguientes permiten reproducirla desde código.

La APK debug queda en:

```text
mobile/build/app/outputs/flutter-apk/app-debug.apk
```

Esta compilación puede hacerse sin claves. Al abrir la APK por primera vez muestra una pantalla para ingresar la URL Supabase, la clave **pública** y la URL de WebFlux. Los guarda localmente; no solicita la clave secreta.

Para incorporar los datos públicos durante la compilación, como alternativa:

```powershell
Copy-Item config/app.example.json config/app.json
notepad config/app.json
flutter build apk --debug --dart-define-from-file=config/app.json
```

`config/app.json` solo admite `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` y `API_URL`. Si ya hay una configuración guardada por la app, prevalece sobre las constantes de compilación. Para cambiar de proyecto Supabase, borrar los datos de la aplicación o reinstalarla; para cambiar la URL del backend, usar el botón de configuración de la app.

Para una APK de entrega compilada en modo release:

```powershell
flutter build apk --release --dart-define-from-file=config/app.json
```

Ruta: `mobile/build/app/outputs/flutter-apk/app-release.apk`. La configuración incluida usa firma de demostración; no es una firma de publicación en Play Store. Subir a AVAC una APK que ustedes hayan instalado y probado contra su entorno real. Si Android rechaza una actualización por firma diferente, desinstalar la versión de demostración antes de instalar la que compilen ustedes; el historial en Supabase no se borra, pero deben configurar de nuevo los datos locales.

## 6. Conectar un teléfono distinto del servidor

### Misma red

En el servidor:

```powershell
ipconfig
```

Identificar su IPv4 alcanzable desde el teléfono. Configurar, por ejemplo, `http://192.168.1.100:8080` en la aplicación. `localhost` en el teléfono apunta al propio teléfono; no al laboratorio. Permitir el puerto TCP 8080 en el firewall del servidor si la red lo requiere. La APK permite HTTP para la demostración LAN; en acceso público usar HTTPS.

### Redes diferentes: túnel temporal opcional

En otra terminal del servidor:

```powershell
docker run --rm -it --name upsglam-tunel cloudflare/cloudflared:2025.2.1 tunnel --url http://host.docker.internal:8080
```

Copiar la URL HTTPS que imprima cloudflared y colocarla como URL de API en la app. No reutilizar la URL histórica de la práctica 3. Mantener abiertos servidor, Docker y túnel durante la demostración. El procesamiento sigue en la GPU del laboratorio. Si esa etiqueta de cloudflared no está disponible, instalar el cliente oficial y ejecutar `cloudflared tunnel --url http://localhost:8080`, registrando la versión usada.

En emulador Android del mismo equipo se puede usar `http://10.0.2.2:8080`. La demostración final también debe realizarse desde un dispositivo diferente al servidor.

## 7. Recorrido funcional

1. Crear dos cuentas o usar las cuentas sintéticas de pruebas.
2. Iniciar sesión con la primera; completar nombre y biografía.
3. Seleccionar una fotografía a color y procesarla con media. Esperar `completed`.
4. Revisar original RGB, resultado, métricas y UUID. Probar **Guardar PNG** y elegir la ubicación en el selector de documentos Android.
5. Revisar el historial. Probar los otros cinco efectos, incluido UPS ilustrado.
6. Publicar un resultado y verlo en el feed. Editar el texto y comprobar que se puede eliminar una publicación propia.
7. En otra sesión, dar like y comentar. Comprobar la actualización sin pulsar actualizar.
8. Intentar acceder a una tarea del otro usuario y comprobar el rechazo. Ejecutar solicitudes simultáneas con entradas distintas.
9. Probar un archivo inválido o parámetros prohibidos; después enviar una imagen válida y comprobar recuperación.

## 8. Pruebas locales y numéricas GPU

En la raíz del servidor:

```powershell
Set-Location "C:\ruta\upsglam"  # Volver a la raíz en el servidor.
docker compose exec gpu python -m pytest tests/test_contract.py -q
docker compose exec -e GPU_TEST_URL=http://localhost:5000 gpu python -m pytest tests/test_real_gpu.py -q -s
```

El segundo comando necesita NVIDIA real y realiza 72 casos RGB. No confundir los tests con backend simulado con la validación numérica de GPU. Para conservar la salida:

```powershell
New-Item -ItemType Directory -Force results/validation
 docker compose exec -e GPU_TEST_URL=http://localhost:5000 gpu python -m pytest tests/test_real_gpu.py -q -s *> results/validation/gpu.txt
```

Pruebas de Java se ejecutan al construir su imagen. Para ejecutarlas fuera de Docker, con JDK 21 y Maven 3.9.9:

```powershell
mvn -f backend/pom.xml verify
```

## 9. Preparar el cliente de pruebas, sin instalar PyCUDA en Windows

Se recomienda Python 3.12 para el cliente:

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r gpu/requirements-test.txt
.\.venv\Scripts\python.exe tools/prepare_samples.py
```

Crear 16 cuentas sintéticas en **su proyecto de pruebas**. El script usa la clave secreta de `.env`, genera contraseñas aleatorias y no envía correos:

```powershell
.\.venv\Scripts\python.exe tools/create_test_users.py --count 16 --api-url http://localhost:8080
```

Las credenciales quedan en `tests/users.json`, excluido de Git. El script se detiene si ese archivo ya existe para no reemplazar sus cuentas. También pueden copiar `tests/users.example.json` a `tests/users.json` y completar cuentas existentes; el plan de carga predeterminado necesita 16 cuentas distintas.

Ejecutar integración funcional real:

```powershell
.\.venv\Scripts\python.exe tests/integration/check_platform.py --config tests/users.json --out results/functional
```

Esto genera `tests/load/reference.json` tras validar el escenario base. Si falla, resolver el error antes de ejecutar k6. Las cuentas y el historial de prueba se conservan; las publicaciones creadas por la prueba social se eliminan al finalizar correctamente.

## 10. Carga, estrés y recuperación

Desde la raíz, con Docker Desktop:

```powershell
New-Item -ItemType Directory -Force results/load_run1
 docker run --rm --mount "type=bind,source=$($PWD.Path),target=/work" -w /work/tests/load -e API_URL=http://host.docker.internal:8080 grafana/k6:0.57.0 run --out csv=/work/results/load_run1/raw.csv --summary-export /work/results/load_run1/k6_summary.json --console-output /work/results/load_run1/requests.jsonl scenario.js
.\.venv\Scripts\python.exe tools/summarize_load.py results/load_run1/raw.csv --out results/load_run1/report
```

Repetir el comando cambiando todas las rutas `load_run1` por `load_run2`. Se necesita el CSV, no solo el resumen de consola. El plan dura aproximadamente diez minutos con los valores predeterminados; el drenaje puede prolongarse por solicitudes en curso. Ver las fases y condiciones en [PRUEBAS.md](PRUEBAS.md).

Si se utiliza k6 instalado directamente en Windows, omitir `docker run` y la variable `API_URL` de Docker: la URL del archivo `tests/users.json` será utilizada. En Linux con contenedores se puede añadir `--add-host host.docker.internal:host-gateway` o usar la IP alcanzable del anfitrión.

## 11. Conservar evidencia y detener

```powershell
New-Item -ItemType Directory -Force results/environment
.\.venv\Scripts\python.exe tools/environment.py
git rev-parse HEAD > results/environment/commit.txt
docker compose images > results/environment/images.txt
docker compose logs --no-color > results/environment/services.log
docker compose stop
```

`docker compose down` elimina contenedores y red; no borra Supabase. Los temporales GPU pertenecen al contenedor y se pueden perder al recrearlo. Los originales/resultados terminados viven en Storage. No entregar `tests/users.json`, `.env` ni secretos en capturas.

## Problemas frecuentes

| Mensaje o síntoma | Acción |
|---|---|
| Docker Desktop Linux Engine no existe | Abrir Docker Desktop y esperar a que inicie el motor Linux. |
| GPU no disponible / 503 | Verificar `nvidia-smi`, acceso NVIDIA desde Docker y logs de `gpu`. |
| Backend 401 | Iniciar sesión con usuario confirmado del mismo proyecto Supabase. |
| Supabase HTTP 502 desde backend | Revisar URL, claves, migraciones, permisos y conectividad a Supabase. |
| Cola llena / `rejected` | El sistema lo registra; esperar y reintentar una nueva solicitud conscientemente. |
| APK no conecta | Revisar IP/túnel, puerto 8080, firewall y URL configurada; no usar localhost en teléfono. |
| No hay actualización en tiempo real | Revisar las tres tablas en `supabase_realtime`, sesión y permisos RLS. |
| URL de imagen caducada | Actualizar historial/feed para obtener una nueva URL firmada. |
| Consulta termina antes que el procesamiento | Revisar historial; no enviar automáticamente otra copia de la imagen. |
