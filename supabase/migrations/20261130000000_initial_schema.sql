-- FacturApp / PostgreSQL Supabase - esquema v0.3 revisado (UN TECNICO).
-- REVISION ESTATICA: no se ha ejecutado aun contra una BD de Supabase.
-- Instalacion INICIAL EXCLUSIVAMENTE en proyecto VACIO (no es una migracion).
-- Documento: ORDEN DE SERVICIO. No es factura electrónica DIAN.
-- REVISAR y probar en proyecto Supabase de DESARROLLO antes de producción.
-- NO ejecutar sobre base con tablas v0.1 o v0.2: es instalación nueva, no migración.
-- Supone proyecto Supabase Auth disponible y ejecución como administrador de la BD.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE SCHEMA IF NOT EXISTS private;

-- INSTALACIÓN: crear SOLO el usuario del técnico en Supabase Auth.
-- El administrador debe insertar una fila en technician_profile y technician_settings
 -- usando el UUID real del usuario, en el editor SQL con permisos de administrador.
-- No se concede INSERT a los clientes API para estas dos tablas.
-- No habilitar registro público de nuevas cuentas en Supabase Auth.
-- RLS permite operar únicamente al usuario que figura en technician_profile.
-- Advertencia: este SQL crea el esquema desde cero, NO migra v0.2.

-- 1. Técnico y preferencias
CREATE TABLE public.technician_profile (
 user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
 full_name text NOT NULL CHECK (btrim(full_name) <> ''),
 business_name text, phone text, whatsapp_phone text,
 contact_email text, business_address text, logo_path text,
 updated_at timestamptz NOT NULL DEFAULT now()
);
-- Exclusividad de una cuenta: un segundo técnico no puede insertarse ni desde SQL.
CREATE UNIQUE INDEX technician_single_account ON public.technician_profile ((true));
CREATE TABLE public.technician_settings (
 user_id uuid PRIMARY KEY REFERENCES public.technician_profile(user_id) ON DELETE CASCADE,
 order_prefix text NOT NULL DEFAULT 'OS' CHECK (order_prefix ~ '^[A-Z0-9-]{1,12}$'),
 next_order_number bigint NOT NULL DEFAULT 1 CHECK (next_order_number > 0),
 currency char(3) NOT NULL DEFAULT 'COP' CHECK (currency = 'COP'),
 warranty_text text, pdf_footer text,
 updated_at timestamptz NOT NULL DEFAULT now()
);

-- 2. Clientes, equipos
CREATE TABLE public.clients (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 client_type text NOT NULL CHECK (client_type IN ('natural','company')),
 display_name text NOT NULL CHECK (btrim(display_name) <> ''),
 document_type text, document_number text, phone text, email text, address text,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.equipment (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 client_id uuid NOT NULL,
 equipment_type text NOT NULL DEFAULT 'Impresora',
 brand text, model text, serial_number text, observations text,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(client_id) REFERENCES public.clients(id),
 UNIQUE(client_id, id)
);
-- Un serial conocido no se duplica dentro de los equipos del técnico.
CREATE UNIQUE INDEX equipment_serial_unique
 ON public.equipment(lower(btrim(serial_number)))
 WHERE nullif(btrim(serial_number),'') IS NOT NULL;

-- 3. Orden: numero solo al finalizar. No confundir lifecycle con pago.
CREATE TABLE public.service_orders (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 client_id uuid NOT NULL, equipment_id uuid,
 order_number text,
 lifecycle_status text NOT NULL DEFAULT 'draft'
  CHECK(lifecycle_status IN ('draft','finalized','cancelled')),
 opened_at timestamptz NOT NULL DEFAULT now(), finalized_at timestamptz,
 cancelled_at timestamptz, cancellation_reason text,
 diagnosis text, notes text,
 client_snapshot jsonb, equipment_snapshot jsonb, technician_snapshot jsonb,
 subtotal numeric(14,2) NOT NULL DEFAULT 0 CHECK(subtotal >= 0),
 total numeric(14,2) NOT NULL DEFAULT 0 CHECK(total >= 0),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(client_id) REFERENCES public.clients(id),
 FOREIGN KEY(client_id,equipment_id) REFERENCES public.equipment(client_id,id),
 UNIQUE(order_number),
 CONSTRAINT order_lifecycle_consistency CHECK (
  (lifecycle_status = 'draft' AND order_number IS NULL AND finalized_at IS NULL AND cancelled_at IS NULL)
  OR (lifecycle_status = 'finalized' AND order_number IS NOT NULL AND finalized_at IS NOT NULL AND cancelled_at IS NULL)
  OR (lifecycle_status = 'cancelled' AND order_number IS NOT NULL AND finalized_at IS NOT NULL
      AND cancelled_at IS NOT NULL AND nullif(btrim(cancellation_reason),'') IS NOT NULL)
 )
);
CREATE TABLE public.service_order_items (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 order_id uuid NOT NULL REFERENCES public.service_orders(id) ON DELETE RESTRICT,
 item_type text NOT NULL CHECK(item_type IN ('service','part')),
 description text NOT NULL CHECK(btrim(description)<>''),
 quantity numeric(12,2) NOT NULL CHECK(quantity > 0),
 unit_price numeric(14,2) NOT NULL CHECK(unit_price >= 0),
 sort_order integer NOT NULL DEFAULT 0 CHECK(sort_order >= 0)
);
CREATE TABLE public.payments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 order_id uuid NOT NULL REFERENCES public.service_orders(id) ON DELETE RESTRICT,
 amount numeric(14,2) NOT NULL CHECK(amount > 0),
 payment_method text NOT NULL CHECK(payment_method IN ('cash','transfer','other')),
 paid_at timestamptz NOT NULL DEFAULT now(), reference text, notes text,
 created_at timestamptz NOT NULL DEFAULT now()
);

-- 4. Índices para consultas más probables
CREATE INDEX clients_owner_name_idx ON public.clients(display_name);
CREATE INDEX equipment_owner_client_idx ON public.equipment(client_id);
CREATE INDEX orders_owner_client_date_idx ON public.service_orders(client_id,opened_at DESC);
CREATE INDEX orders_owner_date_idx ON public.service_orders(opened_at DESC);
CREATE INDEX items_order_idx ON public.service_order_items(order_id,sort_order);
CREATE INDEX payments_order_idx ON public.payments(order_id,paid_at DESC);

-- 5. Protecciones de integridad del ciclo de vida.
-- No se confia en current_user ni en una variable de sesion manipulable.
-- Los clientes authenticated SOLO pueden editar columnas de borradores (GRANT y RLS).
-- Las transiciones a finalized/cancelled son realizadas exclusivamente por RPC
-- SECURITY DEFINER; este trigger valida invariantes independientemente del rol SQL.
CREATE FUNCTION private.guard_order_changes() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_total numeric(14,2);
  v_services bigint;
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'No se permite eliminar órdenes; use flujo de anulación';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.lifecycle_status <> 'draft' OR NEW.order_number IS NOT NULL
       OR NEW.finalized_at IS NOT NULL OR NEW.cancelled_at IS NOT NULL
       OR NEW.cancellation_reason IS NOT NULL
       OR NEW.subtotal <> 0 OR NEW.total <> 0
       OR NEW.client_snapshot IS NOT NULL OR NEW.equipment_snapshot IS NOT NULL
       OR NEW.technician_snapshot IS NOT NULL THEN
      RAISE EXCEPTION 'Las órdenes nuevas deben ser borradores sin consecutivo';
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.lifecycle_status = 'draft' AND NEW.lifecycle_status = 'draft' THEN
    IF NEW.order_number IS DISTINCT FROM OLD.order_number
       OR NEW.finalized_at IS DISTINCT FROM OLD.finalized_at
       OR NEW.cancelled_at IS DISTINCT FROM OLD.cancelled_at
       OR NEW.cancellation_reason IS DISTINCT FROM OLD.cancellation_reason
       OR NEW.subtotal IS DISTINCT FROM OLD.subtotal
       OR NEW.total IS DISTINCT FROM OLD.total
       OR NEW.client_snapshot IS DISTINCT FROM OLD.client_snapshot
       OR NEW.equipment_snapshot IS DISTINCT FROM OLD.equipment_snapshot
       OR NEW.technician_snapshot IS DISTINCT FROM OLD.technician_snapshot THEN
      RAISE EXCEPTION 'No se permite modificar campos protegidos del borrador';
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.lifecycle_status = 'draft' AND NEW.lifecycle_status = 'finalized' THEN
    IF NEW.client_id IS DISTINCT FROM OLD.client_id
       OR NEW.equipment_id IS DISTINCT FROM OLD.equipment_id
       OR NEW.diagnosis IS DISTINCT FROM OLD.diagnosis
       OR NEW.notes IS DISTINCT FROM OLD.notes
       OR NEW.opened_at IS DISTINCT FROM OLD.opened_at
       OR NEW.order_number IS NULL OR NEW.finalized_at IS NULL
       OR NEW.equipment_id IS NULL OR NEW.cancelled_at IS NOT NULL
       OR NEW.cancellation_reason IS NOT NULL
       OR NEW.client_snapshot IS NULL OR NEW.equipment_snapshot IS NULL
       OR NEW.technician_snapshot IS NULL THEN
      RAISE EXCEPTION 'Finalización inconsistente';
    END IF;

    SELECT coalesce(sum(round(quantity * unit_price, 2)), 0)::numeric(14,2),
           count(*) FILTER (WHERE item_type = 'service')
      INTO v_total, v_services
      FROM public.service_order_items WHERE order_id = OLD.id;
    IF v_services < 1 OR NEW.total IS DISTINCT FROM v_total
       OR NEW.subtotal IS DISTINCT FROM v_total THEN
      RAISE EXCEPTION 'Importes o servicios de la orden inconsistentes';
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.lifecycle_status = 'finalized' AND NEW.lifecycle_status = 'cancelled' THEN
    -- Permitir SOLO los cuatro campos administrativos de la anulación.
    IF (to_jsonb(NEW) - 'lifecycle_status' - 'cancelled_at'
            - 'cancellation_reason' - 'updated_at')
       IS DISTINCT FROM
       (to_jsonb(OLD) - 'lifecycle_status' - 'cancelled_at'
            - 'cancellation_reason' - 'updated_at')
       OR NEW.cancelled_at IS NULL
       OR nullif(btrim(NEW.cancellation_reason), '') IS NULL
       OR EXISTS (SELECT 1 FROM public.payments WHERE order_id = OLD.id) THEN
      RAISE EXCEPTION 'Anulación inconsistente o con pagos';
    END IF;
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'Transición o modificación de orden no permitida';
END $$;
CREATE TRIGGER guard_orders BEFORE INSERT OR UPDATE OR DELETE ON public.service_orders
FOR EACH ROW EXECUTE FUNCTION private.guard_order_changes();

CREATE FUNCTION private.guard_order_items() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE order_state text;
BEGIN
 IF TG_OP = 'DELETE' THEN
   SELECT lifecycle_status INTO order_state FROM public.service_orders WHERE id=OLD.order_id FOR UPDATE;
 ELSE
   SELECT lifecycle_status INTO order_state FROM public.service_orders WHERE id=NEW.order_id FOR UPDATE;
 END IF;
 IF order_state IS DISTINCT FROM 'draft' THEN RAISE EXCEPTION 'Solo se editan conceptos de borradores'; END IF;
 IF TG_OP = 'UPDATE' AND NEW.order_id IS DISTINCT FROM OLD.order_id THEN
   RAISE EXCEPTION 'No se pueden mover conceptos entre órdenes';
 END IF;
 RETURN CASE WHEN TG_OP='DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER guard_items BEFORE INSERT OR UPDATE OR DELETE ON public.service_order_items
FOR EACH ROW EXECUTE FUNCTION private.guard_order_items();

-- 6. Control de pagos: no permitir exceder el total; registro inmutable V1.
CREATE FUNCTION private.guard_payments() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE ord public.service_orders%ROWTYPE;
DECLARE already_paid numeric(14,2);
BEGIN
 IF TG_OP <> 'INSERT' THEN
  RAISE EXCEPTION 'Pagos registrados son inmutables; definir devolución/corrección explícita';
 END IF;
 SELECT * INTO ord FROM public.service_orders WHERE id=NEW.order_id FOR UPDATE;
 IF NOT FOUND OR ord.lifecycle_status <> 'finalized' OR NOT EXISTS (SELECT 1 FROM public.technician_profile WHERE user_id=auth.uid()) THEN
   RAISE EXCEPTION 'Orden no autorizada o no finalizada';
 END IF;
 SELECT coalesce(sum(amount),0) INTO already_paid FROM public.payments WHERE order_id=NEW.order_id;
 IF already_paid + NEW.amount > ord.total THEN RAISE EXCEPTION 'El pago supera el saldo de la orden'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard_payments BEFORE INSERT OR UPDATE OR DELETE ON public.payments
FOR EACH ROW EXECUTE FUNCTION private.guard_payments();

-- 7. Función transaccional que asigna consecutivo, congela importes y snapshots.
-- Función privilegiada NO expuesta como RPC: schema private.
CREATE FUNCTION private.finalize_order_internal(p_order_id uuid) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user uuid := auth.uid();
DECLARE v_order public.service_orders%ROWTYPE;
DECLARE v_settings public.technician_settings%ROWTYPE;
DECLARE v_total numeric(14,2);
DECLARE v_n_services integer;
DECLARE v_order_number text;
BEGIN
 IF v_user IS NULL OR NOT EXISTS (SELECT 1 FROM public.technician_profile WHERE user_id=v_user) THEN
  RAISE EXCEPTION 'Técnico no autorizado'; END IF;
 SELECT * INTO v_order FROM public.service_orders
  WHERE id=p_order_id FOR UPDATE;
 IF NOT FOUND OR v_order.lifecycle_status <> 'draft' THEN
  RAISE EXCEPTION 'Orden inexistente o no editable'; END IF;
 IF v_order.equipment_id IS NULL THEN RAISE EXCEPTION 'Seleccione o registre un equipo'; END IF;
 SELECT * INTO v_settings FROM public.technician_settings
  WHERE user_id=v_user FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Configure primero el perfil de órdenes'; END IF;

 SELECT coalesce(sum(round(quantity*unit_price,2)),0),
        count(*) FILTER(WHERE item_type='service')
 INTO v_total,v_n_services FROM public.service_order_items WHERE order_id=p_order_id;
 IF v_n_services < 1 THEN RAISE EXCEPTION 'La orden requiere al menos un servicio'; END IF;
 v_order_number := v_settings.order_prefix || '-' || lpad(v_settings.next_order_number::text,4,'0');
 UPDATE public.technician_settings SET next_order_number=next_order_number+1,updated_at=now()
  WHERE user_id=v_user;
 UPDATE public.service_orders o SET
  lifecycle_status='finalized', order_number=v_order_number,finalized_at=now(),
  subtotal=v_total,total=v_total,updated_at=now(),
  client_snapshot=(SELECT to_jsonb(c) - 'created_at' - 'updated_at'
                    FROM public.clients c WHERE c.id=o.client_id),
  equipment_snapshot=(SELECT to_jsonb(e) - 'client_id' - 'created_at' - 'updated_at'
                      FROM public.equipment e WHERE e.id=o.equipment_id),
  technician_snapshot=(SELECT to_jsonb(t) - 'logo_path' - 'updated_at'
                       FROM public.technician_profile t WHERE t.user_id=v_user)
  WHERE o.id=p_order_id;
 RETURN v_order_number;
END $$;

CREATE FUNCTION public.finalize_service_order(p_order_id uuid) RETURNS text
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
 SELECT private.finalize_order_internal(p_order_id)
$$;

-- Anulación limitada: sin pagos. Para pagos/reembolsos habrá un flujo aparte.
CREATE FUNCTION private.cancel_order_internal(p_order_id uuid, p_reason text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user uuid:=auth.uid();
DECLARE v_order public.service_orders%ROWTYPE;
BEGIN
 IF v_user IS NULL OR NOT EXISTS (SELECT 1 FROM public.technician_profile WHERE user_id=v_user) THEN
  RAISE EXCEPTION 'Técnico no autorizado'; END IF;
 IF nullif(btrim(p_reason),'') IS NULL THEN RAISE EXCEPTION 'Motivo obligatorio'; END IF;
 SELECT * INTO v_order FROM public.service_orders WHERE id=p_order_id FOR UPDATE;
 IF NOT FOUND OR v_order.lifecycle_status <> 'finalized' THEN RAISE EXCEPTION 'Orden no anulable'; END IF;
 IF EXISTS(SELECT 1 FROM public.payments WHERE order_id=p_order_id) THEN
  RAISE EXCEPTION 'Hay pagos: se requiere proceso de devolución/corrección';
 END IF;
 UPDATE public.service_orders SET lifecycle_status='cancelled',cancelled_at=now(),
  cancellation_reason=btrim(p_reason),updated_at=now() WHERE id=p_order_id;
END $$;
CREATE FUNCTION public.cancel_service_order(p_order_id uuid,p_reason text) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
 SELECT private.cancel_order_internal(p_order_id,p_reason)
$$;

-- 8. Vista simple: importe pagado y saldo; estado derivado, no editable.
CREATE VIEW public.service_order_balances WITH (security_invoker=true) AS
 SELECT o.id,o.client_id,o.order_number,o.lifecycle_status,o.total,
        coalesce(sum(p.amount),0)::numeric(14,2) AS paid_amount,
        (o.total-coalesce(sum(p.amount),0))::numeric(14,2) AS balance_due,
        CASE WHEN o.lifecycle_status='cancelled' THEN 'cancelled'
             WHEN coalesce(sum(p.amount),0)=0 THEN 'pending'
             WHEN coalesce(sum(p.amount),0)<o.total THEN 'partial'
             ELSE 'paid' END AS payment_status
 FROM public.service_orders o
 LEFT JOIN public.payments p ON p.order_id=o.id
 GROUP BY o.id;

-- 9. RLS: UNA sola cuenta registrada manualmente en technician_profile.
-- No crear usuarios adicionales ni permitir auto-registro.
ALTER TABLE public.technician_profile ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.technician_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

CREATE POLICY technician_profile_select ON public.technician_profile FOR SELECT TO authenticated
 USING(user_id=(SELECT auth.uid()));
CREATE POLICY technician_profile_update ON public.technician_profile FOR UPDATE TO authenticated
 USING(user_id=(SELECT auth.uid())) WITH CHECK(user_id=(SELECT auth.uid()));
CREATE POLICY technician_settings_select ON public.technician_settings FOR SELECT TO authenticated
 USING(user_id=(SELECT auth.uid()));
CREATE POLICY technician_settings_update ON public.technician_settings FOR UPDATE TO authenticated
 USING(user_id=(SELECT auth.uid())) WITH CHECK(user_id=(SELECT auth.uid()));

CREATE POLICY clients_technician ON public.clients FOR ALL TO authenticated
 USING(EXISTS(SELECT 1 FROM public.technician_profile t WHERE t.user_id=(SELECT auth.uid())))
 WITH CHECK(EXISTS(SELECT 1 FROM public.technician_profile t WHERE t.user_id=(SELECT auth.uid())));
CREATE POLICY equipment_technician ON public.equipment FOR ALL TO authenticated
 USING(EXISTS(SELECT 1 FROM public.technician_profile t WHERE t.user_id=(SELECT auth.uid())))
 WITH CHECK(EXISTS(SELECT 1 FROM public.technician_profile t WHERE t.user_id=(SELECT auth.uid())));
CREATE POLICY orders_select ON public.service_orders FOR SELECT TO authenticated
 USING(EXISTS(SELECT 1 FROM public.technician_profile t WHERE t.user_id=(SELECT auth.uid())));
CREATE POLICY orders_insert ON public.service_orders FOR INSERT TO authenticated
 WITH CHECK(lifecycle_status='draft' AND EXISTS(SELECT 1 FROM public.technician_profile t WHERE t.user_id=(SELECT auth.uid())));
CREATE POLICY orders_update_drafts ON public.service_orders FOR UPDATE TO authenticated
 USING(lifecycle_status='draft' AND EXISTS(SELECT 1 FROM public.technician_profile t WHERE t.user_id=(SELECT auth.uid())))
 WITH CHECK(lifecycle_status='draft' AND EXISTS(SELECT 1 FROM public.technician_profile t WHERE t.user_id=(SELECT auth.uid())));
CREATE POLICY items_technician ON public.service_order_items FOR ALL TO authenticated
 USING(EXISTS(SELECT 1 FROM public.service_orders o WHERE o.id=order_id))
 WITH CHECK(EXISTS(SELECT 1 FROM public.service_orders o WHERE o.id=order_id));
CREATE POLICY payments_select ON public.payments FOR SELECT TO authenticated
 USING(EXISTS(SELECT 1 FROM public.service_orders o WHERE o.id=order_id));
CREATE POLICY payments_insert ON public.payments FOR INSERT TO authenticated
 WITH CHECK(EXISTS(SELECT 1 FROM public.service_orders o WHERE o.id=order_id));

-- Grants: RLS de la cuenta única + restricciones por columna.
REVOKE ALL ON public.technician_profile, public.technician_settings, public.clients,
 public.equipment, public.service_orders, public.service_order_items, public.payments
 FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.technician_profile,public.technician_settings TO authenticated;
GRANT UPDATE(full_name,business_name,phone,whatsapp_phone,contact_email,business_address,logo_path)
 ON public.technician_profile TO authenticated;
GRANT UPDATE(order_prefix,currency,warranty_text,pdf_footer)
 ON public.technician_settings TO authenticated;
GRANT SELECT,INSERT,UPDATE ON public.clients,public.equipment TO authenticated;
-- El frontend NO puede insertar estados, numeros, importes ni snapshots protegidos.
GRANT SELECT ON public.service_orders TO authenticated;
GRANT INSERT(client_id,equipment_id,opened_at,diagnosis,notes) ON public.service_orders TO authenticated;
GRANT UPDATE(client_id,equipment_id,diagnosis,notes) ON public.service_orders TO authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.service_order_items TO authenticated;
GRANT SELECT,INSERT ON public.payments TO authenticated;
REVOKE ALL ON public.service_order_balances FROM PUBLIC,anon;
GRANT SELECT ON public.service_order_balances TO authenticated;

-- Funciones internas solo accesibles desde los wrappers privilegiados.
REVOKE ALL ON SCHEMA private FROM PUBLIC,anon,authenticated,service_role;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA private FROM PUBLIC,anon,authenticated,service_role;
REVOKE EXECUTE ON FUNCTION public.finalize_service_order(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE EXECUTE ON FUNCTION public.cancel_service_order(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.finalize_service_order(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_service_order(uuid,text) TO authenticated;

COMMIT;

-- CONFIGURACIÓN MANUAL (NO ejecutar con UUID de ejemplo):
-- 1. Crear cuenta del único técnico en Supabase Auth (sin registro público).
-- 2. Como administrador, ejecutar después de reemplazar <UUID_REAL>:
-- INSERT INTO public.technician_profile(user_id,full_name)
-- VALUES ('<UUID_REAL>'::uuid,'Nombre del técnico');
-- INSERT INTO public.technician_settings(user_id)
-- VALUES ('<UUID_REAL>'::uuid);
-- 3. No dar acceso al frontend a ninguna service_role key.
-- 4. Verificar que una cuenta distinta no lea ni escriba datos.
-- 5. Probar concurrencia, pagos, anulaciones y lectura histórica en desarrollo.
-- NOTA: los RPC SECURITY DEFINER deben ser PROPIEDAD del rol administrador
-- esperado (normalmente postgres cuando se crean en el SQL Editor).
-- No incluir private en esquemas expuestos de la API.
-- Verificar permisos, transiciones, concurrencia y RLS en Supabase DESARROLLO.
-- No se ha ejecutado este archivo en una instancia real: pendiente de pruebas.
