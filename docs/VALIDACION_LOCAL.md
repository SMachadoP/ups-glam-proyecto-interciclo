# Verificación de esta entrega

Preparación: 26 de noviembre de 2026. Este documento distingue código preparado, comprobaciones ejecutadas y pruebas que requieren su infraestructura. No sustituye los resultados que deben obtener para el informe.

## Comprobado durante la preparación

| Comprobación | Resultado |
|---|---|
| Contrato Python, formato RGB, parámetros, autenticación interna, aislamiento y recuperación de cola | 15 pruebas aprobadas usando un backend de prueba explícito. |
| Validación numérica NVIDIA | 72 casos incluidos, omitidos aquí por no disponer de GPU NVIDIA. No se presentan como aprobados. |
| Java / WebFlux | Compilación y empaquetado Maven con Java 21; 6 pruebas aprobadas, sin fallos. |
| APK Android | Release compilada, universal ARM/ARM64/x86_64, sin claves incorporadas; firma de demostración verificada. No se instaló en un teléfono durante esta preparación. |
| Cliente Flutter | `flutter analyze` sin incidencias y 3 pruebas del cliente aprobadas. |
| SQL | Los dos scripts pasan análisis sintáctico PostgreSQL: 50 sentencias en esquema y 1 en catálogo. No se ejecutaron contra su Supabase. |
| Docker Compose | YAML analizado y URL interna `http://gpu:5000` comprobada en configuración. No se arrancó Docker en este entorno. |
| k6 | Sintaxis JavaScript revisada. No se ejecutó carga contra un servidor ni se generaron resultados ficticios. |

## Requiere su equipo/configuración

1. Ejecutar el SQL en su proyecto Supabase, completar claves y construir los contenedores.
2. Ejecutar las 72 combinaciones sobre NVIDIA real y revisar sus errores máximos/medios antes del recorte.
3. Ejecutar la integración de seis filtros, historial, permisos, Storage y dos usuarios reales de prueba.
4. Instalar la APK compilada desde este código; comprobar guardado Android, Realtime y demostración desde dispositivo distinto.
5. Ejecutar y repetir carga, estrés y recuperación con las cuentas sintéticas; exportar datos y analizarlos.
6. Conservar commit, versiones, IDs Docker, logs y capturas reales para informe y defensa.

La preparación no contiene claves de su proyecto, por lo que no puede certificar por anticipado Auth, políticas, Storage o Realtime de su cuenta. El servicio GPU no tiene modo de simulación seleccionable por entorno; los dobles de GPU existen únicamente en los tests.

## APK entregada

`UPSGlam_Android.apk`, versión 1.0.0 (código 1), paquete `ec.edu.ups.upsglam`. Android mínimo API 21; destino API 35. ABI: ARMv7, ARM64 y x86_64. Primera apertura con configuración pública, sin claves incorporadas.

SHA-256: `da1bb474e9a2f43f1f43f0ca7422c31b9e0c2c7f7f345bb86a97b756c9cf6532`.
