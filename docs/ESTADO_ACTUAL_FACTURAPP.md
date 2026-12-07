# FacturApp — Estado actual y punto de reanudación

**Actualizado:** 2026-12-07  
**Estado registrado según:** conversación del proyecto, capturas de Supabase, resultados comunicados de Copilot y revisión de PRs #4–#8 por conector GitHub.

## Resumen de 30 segundos

**Frontend funcional de demostración:** PRs #4, #5, #6 y #7 fusionados a `main`. React + Vite, órdenes de servicio, Playwright (8 pruebas E2E), responsive, accesibilidad y lazy loading de PDF. **Todavía no está conectado realmente a Supabase**; la cuenta del frontend es acceso demo.

**Supabase:** proyecto FacturAPP creado y operativo, Supabase CLI vinculada. Se aplicó de manera real la migración `20261130000000_initial_schema.sql` al proyecto remoto, que está marcado `main — PRODUCTION`. El reporte de verificación de Copilot indicó **7 tablas con RLS habilitado, 7 funciones, 3 triggers y 12 políticas RLS**. La migración aparece en el historial remoto.

**Autenticación:** registro público deshabilitado, acceso anónimo deshabilitado. Una cuenta del técnico creada manualmente en Supabase Auth y asociada a las tablas `technician_profile` y `technician_settings`. La consulta de comprobación devolvió un perfil, prefijo `OS`, consecutivo siguiente `1` y moneda `COP`. No guardar aquí el UID ni correo reales.

**RLS:** el usuario confirmó que las dos primeras pruebas **pasaron**: (a) identidad del técnico, lectura de perfil y configuración → `1, 1`; (b) identidad ficticia no autorizada → `0, 0`. Estas pruebas simularon JWT y rol `authenticated` en SQL Editor; **no prueban por sí solas toda la seguridad de API/Auth**.

**Próxima tarea exacta:** probar creación ficticia de cliente y equipo como `authenticated` usando una transacción `BEGIN` / `ROLLBACK`, y comprobar posteriormente que no quedaron datos. El SQL de prueba se compartió en la conversación anterior, **pero no hay confirmación del resultado todavía**. Después seguir con validaciones de borradores, seriales duplicados, órdenes, finalización, consecutivos concurrentes, pagos y permisos.

## Git y cambios locales por comprobar

- `main` contiene frontend validado y no depende de las nuevas migraciones para ejecutar su modo demo.
- PR #8 de la migración inicial: https://github.com/Juandarl1/Projecto-en-java/pull/8 — **fusionado el 2026-12-07 a las 20:34 UTC**. La migración ya se ejecutó remotamente; **PR y aplicación remota son hechos distintos**.
- Rama usada para preparar Supabase: `feature/supabase-initial-schema`.
- Copilot informó que `supabase/config.jsonc` y `supabase/.gitignore` quedaron como archivos locales no rastreados después del enlace y la instalación. **Verificar el estado Git actual antes de crear commits**; estos datos no se han corroborado en el disco del usuario desde entonces.
- `supabase/.temp` debe permanecer excluido; no subir tokens ni contraseñas.
- El project ref y credenciales deben consultarse en el panel local de Supabase, no incrustarse en este documento.

## Lo que ya está validado / lo que NO está validado

| Área | Verificado | Pendiente |
| --- | --- | --- |
| Esquema inicial | Reporte de migración aplicada; objetos creados | Comportamiento de cada regla en pruebas funcionales |
| Usuario técnico | Existe perfil/settings y muestra `OS`, `1`, `COP` | Inicio de sesión real desde React con Supabase Auth |
| RLS | Lectura de perfil/settings permitida para técnico y rechazada para UID ficticio | Escrituras, API real, acceso a otras tablas y casos de denegación |
| Clientes/equipos | Diseño y claves foráneas en SQL | Prueba `INSERT` con `ROLLBACK`, serial duplicado/reutilización |
| Órdenes | Modelo, funciones y triggers instalados | Borrador, finalización, consecutivos simultáneos, snapshots, inmutabilidad |
| Pagos | Modelo y reglas instalados | Parciales, límites, anulación, concurrencia |
| Frontend | Build/E2E reportados exitosos en etapas previas | Conexión a BD real y ajuste de pruebas E2E para datos persistentes |

## Prueba inmediata propuesta (segura para datos, no destructiva)

En Supabase SQL Editor, ejecutar una transacción con `BEGIN`, identidad de técnico, `SET LOCAL ROLE authenticated`, insert de cliente y equipo **ficticios** y `ROLLBACK`. Confirmar que la inserción no falla y luego consultar que ambos conteos de datos de prueba son cero. Si surge error, conservar el mensaje íntegro y revisarlo antes de modificar SQL.

Ejemplo equivalente al último paso propuesto (verificar en el editor que el contexto de rol siga siendo el esperado):

```sql
BEGIN;
SELECT set_config(
  'request.jwt.claim.sub',
  (SELECT user_id::text FROM public.technician_profile LIMIT 1),
  true
);
SET LOCAL ROLE authenticated;
WITH cliente AS (
  INSERT INTO public.clients (client_type, display_name, phone)
  VALUES ('natural', 'Cliente Prueba FacturApp', '3000000000')
  RETURNING id, display_name
), equipo AS (
  INSERT INTO public.equipment (client_id, equipment_type, brand, model, serial_number)
  SELECT id, 'Impresora', 'Epson', 'L3110', 'TEST-FA-001' FROM cliente
  RETURNING id, client_id, model
)
SELECT c.display_name AS cliente, e.model AS equipo
FROM cliente c JOIN equipo e ON e.client_id = c.id;
ROLLBACK;
```

Y, si la transacción terminó sin errores, verificar como administrador:

```sql
SELECT
  (SELECT count(*) FROM public.clients WHERE display_name = 'Cliente Prueba FacturApp') AS clientes_prueba,
  (SELECT count(*) FROM public.equipment WHERE serial_number = 'TEST-FA-001') AS equipos_prueba;
```

Resultado esperado: `0` y `0`. Si la tabla mostrara registros de prueba persistentes, detener la secuencia y revisar antes de limpiarlos.

## Reglas para el siguiente paso

- No ejecutar `db reset`, `DROP`, `TRUNCATE`, borrados masivos ni rollback de migración sobre el remoto `production`.
- No modificar SQL ni backend a ciegas ante un fallo: explicar primero qué restricción o política causó el problema.
- No incorporar múltiples usuarios ni tablas adicionales sin autorización.
- No confundir cuenta demo de React con la autenticación real pendiente.
- Si la conversación se reinicia, comenzar leyendo este archivo y `CONTEXTO_FACTURAPP.md` y, si hace falta, el PR #8/SQL original.

## Cómo mantener vigente este archivo

Después de cada sesión con cambios reales, actualizar **solo**: fecha, último commit/PR y si fue mergeado, resultado de pruebas, decisiones nuevas y **próxima acción exacta**. No reescribir la historia completa del proyecto.

### Mensaje corto para reanudar en ChatGPT Free

> Continuemos FacturApp usando los archivos `CONTEXTO_FACTURAPP.md` y `ESTADO_ACTUAL_FACTURAPP.md` adjuntos. No rediseñes ni repitas tareas cerradas. Confirma primero el último estado y ayúdame a seguir exactamente desde la próxima prueba pendiente, sin tocar el entorno remoto de Supabase sin mi autorización. Para cambios del repositorio seguimos usando GitHub Copilot CLI.
