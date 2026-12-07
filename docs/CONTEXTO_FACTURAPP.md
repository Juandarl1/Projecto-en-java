# FacturApp — Contexto y decisiones del proyecto

**Versión del documento:** 2026-12-07  
**Objetivo:** permitir que ChatGPT, GitHub Copilot u otro asistente continúe el proyecto sin reconstruir su historia.  
**Fuente de verdad del código:** https://github.com/Juandarl1/Projecto-en-java  
**Complemento obligatorio:** leer `ESTADO_ACTUAL_FACTURAPP.md`, que contiene el último avance y la próxima tarea.

> Este archivo es documentación, no una fuente de credenciales. Antes de publicarlo, no incorporar contraseñas, tokens, claves Supabase, cadenas de conexión, UUID reales de usuarios ni datos reales de clientes.

## 1. Propósito y alcance acordados

FacturApp es una aplicación de gestión de **órdenes de servicio técnico** para **un solo técnico independiente**. No es un sistema de facturación electrónica DIAN. No convertirlo en sistema multiusuario, multinivel, multiempresa o multitécnico sin aprobación expresa.

- Documento principal: **Orden de servicio** (no «Factura»). Numeración visible `OS-0001`, `OS-0002`, etc., asignada únicamente al **finalizar**, nunca al crear el borrador.
- Clientes: personas naturales o empresas; un cliente puede tener varias órdenes y varios equipos.
- Navegación y presentación: **cliente → órdenes**; el equipo se muestra como detalle secundario. No organizar el historial principal por equipo.
- Equipos: reutilizar el registro cuando se conoce el mismo número de serie, en vez de duplicarlo; nuevas órdenes referencian el mismo equipo sin alterar órdenes anteriores.
- Toda orden de servicio contiene al menos un concepto de tipo **servicio**; puede incluir **repuestos**, cantidades y precios.
- Ciclo de vida: `draft` → `finalized`, con opción de `cancelled` sujeta a restricciones; estados de pago separados (`pending`, `partial`, `paid`).
- Medios de pago previstos: efectivo y transferencia (el SQL admite también `other`). Los pagos se guardan por separado y no deben exceder el total.
- Orden emitida/finalizada: mantener importe, consecutivo y datos históricos/snapshots sin cambios arbitrarios. Numeración y finalización deben ser transaccionales.
- Ajustes del único técnico: información de contacto, prefijo, garantías y pie de PDF. Exportación PDF ya existe; Excel quedó como objetivo funcional a futuro, no implementar sin autorización.
- Auth: una sola cuenta de Supabase Auth autorizada y vinculada a `technician_profile`; registro público deshabilitado.

## 2. Tecnología y estructura

- Frontend: React + Vite, JavaScript, CSS propio. Arquitectura `src/domain`, `src/application`, `src/infrastructure`, `src/presentation`, `src/shared`.
- La versión Java original continúa bajo `Proyecto/`. No modificarla al trabajar en React salvo solicitud explícita.
- Pruebas: Playwright E2E, comando `npm run test:e2e`, 8 escenarios históricos validados localmente.
- PDF: jsPDF con importación dinámica; no se debe cargar durante la carga inicial de la aplicación.
- Backend/base de datos objetivo: Supabase (PostgreSQL + Auth + RLS + funciones RPC); el frontend aún usa datos de demostración/en memoria hasta que se autorice e implemente su integración.
- Entorno remoto de Supabase: proyecto FacturAPP, rama `main` marcada **PRODUCTION** por Supabase, aunque se ha usado para desarrollo/pruebas. **Tratarlo como base remota real y no ejecutar acciones destructivas sin aprobación.**

## 3. Modelo SQL acordado

Migración inicial: `supabase/migrations/20261130000000_initial_schema.sql`, diseñada para **instalación inicial**, no actualización automática de esquemas anteriores. El esquema utiliza las siete tablas de aplicación siguientes, más `auth.users` de Supabase:

1. `technician_profile`
2. `technician_settings`
3. `clients`
4. `equipment`
5. `service_orders`
6. `service_order_items`
7. `payments`

Funciones públicas: `finalize_service_order` y `cancel_service_order`. Hay funciones internas y triggers para controlar estados, conceptos, pagos y numeración. La vista `service_order_balances` deriva total pagado, saldo y estado de pago. RLS debe impedir acceso de identidades no autorizadas.

**Nota:** la instalación exitosa del SQL no equivale a demostrar que la totalidad de las reglas y políticas RLS se comporten correctamente; hacen falta pruebas funcionales y de autorización.

## 4. Decisiones de proceso y colaboración

- **GitHub Copilot CLI/app realiza los cambios del repositorio** en su sesión de trabajo. **ChatGPT** ayuda a definir tareas concisas, revisar resultados, detectar riesgos y preparar instrucciones; el usuario aprueba qué modificar o fusionar.
- No repetir largas explicaciones del proyecto al agente si sigue en la misma sesión y conserva el contexto. `AGENTS.md` ya recoge convenciones de repositorio.
- No añadir nuevas tablas, roles, dependencias, servicios, funcionalidades ni refactorizaciones ajenas al alcance **sin aprobación explícita**.
- Preferir cambios pequeños, ramas/PR independientes, build y E2E; no hacer merge automático salvo indicación del usuario.
- Evitar auditorías repetidas y prompts largos: aprovechar los límites de uso de Copilot con tareas concretas.
- Antes de ejecutar comandos Supabase CLI verificar el proyecto remoto: `db push --dry-run` no modifica la BD, `db push` sí; `main` está marcado PRODUCTION.
- No subir credenciales, `.env`, tokens CLI, datos reales de clientes, `service_role` ni contraseñas a GitHub. No colocar identificadores privados en estos documentos.

## 5. Historial de entregas verificadas en GitHub

- PR #4 — Órdenes de servicio y 8 pruebas Playwright E2E. **Merged**. https://github.com/Juandarl1/Projecto-en-java/pull/4
- PR #5 — Acceso demo sin credenciales falsas y eliminación de Google Fonts externas. **Merged**. https://github.com/Juandarl1/Projecto-en-java/pull/5
- PR #6 — Diseño responsive (375/768/1366 px), navegación móvil y acceso a cerrar sesión. **Merged**. https://github.com/Juandarl1/Projecto-en-java/pull/6
- PR #7 — Etiquetas accesibles, IDs de formulario, controles accesibles y carga diferida de jsPDF. **Merged**. https://github.com/Juandarl1/Projecto-en-java/pull/7
- PR #8 — Migración inicial de Supabase. **Fusionado el 2026-12-07 a las 20:34 UTC**. https://github.com/Juandarl1/Projecto-en-java/pull/8

## 6. Importante para asistentes futuros

- Leer el estado más reciente del repositorio antes de afirmar que algún PR sigue abierto o fusionado.
- Considerar **realizado** solo lo que tiene prueba o confirmación. Separar reportes de Copilot de comprobaciones directas.
- Consultar el documento `ESTADO_ACTUAL_FACTURAPP.md` para conocer la próxima tarea exacta, los riesgos y lo que sigue pendiente.
- Si se inicia una sesión nueva, no rediseñar desde cero: continuar a partir del estado guardado.
