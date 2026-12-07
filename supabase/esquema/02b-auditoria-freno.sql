-- ============================================================
-- 02b-auditoria-freno.sql — Núcleo: freno de la auditoría que escribe la
-- sesión de un usuario
-- Esquema consolidado del producto (PP-DEC-02). Lo aplica
-- tools/instalar/aplicar.mjs en una transacción. IDEMPOTENTE. Un archivo
-- aplicado no se edita: un cambio va en un archivo nuevo. Lleva letra para
-- no renumerar: en una instalación hecha se aplica después de lo ya
-- aplicado; en una nueva, entre 02 y 03 (solo necesita 01 y 02).
--
-- Origen (team-portal, solo lectura): migración 94, la parte de audit_log
-- (audit_log_guard_cliente). No viajan el freno de las visitas del sitio
-- (módulo sitio-web) ni la purga: aquí audit_log es inmutable.
--
-- Antes de este archivo un miembro podía llenar audit_log por la API sin
-- tope y antedatar sus filas. Desde aquí, una fila origen 'cliente' escrita
-- con sesión:
--   · lleva el created_at del servidor
--   · cuenta en 'audit:<uid>' (rate_limit_hit): 300 por hora de reloj; la
--     301 se rechaza con 42501 y la pista auditoria_limite
-- No se limitan la service role ni el SQL Editor (sin auth.uid()) ni las
-- filas 'base' y 'servidor'.
--
-- Exención. Tres funciones security invoker escriben su fila con la sesión
-- de quien llama (la política de audit_log no admite otro origen) y no
-- pueden fallar por el freno: aplicar_transicion (09c), crm_exportar (21c)
-- y productos_importar (22). Una fila queda fuera del tope solo si su acción
-- es la de una de ellas Y la pila de llamadas (PG_CONTEXT) muestra que la
-- está insertando esa función de public, con su firma, y no existe ninguna
-- función con ese nombre fuera de public.
--   · La pila nombra la función sin esquema si está en el search_path: una
--     homónima de otro esquema se vería igual. Con una en pg_proc no hay
--     exención y el error del tope lo dice.
--   · No basta la acción: el cliente puede mandar 'estados.transicion' en un
--     insert directo. La pila no la puede fabricar.
--   · No se usa una marca de transacción puesta por las funciones: habría que
--     redefinirlas, y en una instalación nueva 09c, 21c y 22 se aplican
--     después de este archivo y borrarían la marca.
--   · Falla cerrado: si cambia la firma de una de las tres, o una función
--     nueva escribe 'cliente', sus filas cuentan para el tope hasta que otro
--     archivo actualice esta lista. Lo vigilan
--     src/lib/__tests__/esquema.test.ts y la sección 20 de rls-simulacion.
--   · Lo que no cierra: las filas de esas tres funciones no tienen tope.
--     Cada una exige su permiso; repetir una exportación o una importación
--     vacía deja una fila por llamada.
--
-- Requisitos: 01-seguridad.sql y 02-auditoria.sql aplicados; ejecutarlo
-- como postgres. El bloque 0 aborta sin cambiar nada si falta algo.
--
-- Efectos:
--   | Objeto            | Qué                                                    |
--   |-------------------|--------------------------------------------------------|
--   | audit_log_freno() | sella created_at y aplica el tope (trigger BEFORE      |
--   |                   | INSERT de audit_log; security definer por              |
--   |                   | rate_limit_hit, que la sesión no puede ejecutar)       |
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '02b-auditoria-freno detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if to_regprocedure('public.rate_limit_hit(text,integer,integer)') is null then
    raise exception '02b-auditoria-freno detenido: falta 01-seguridad.sql';
  end if;
  if to_regclass('public.audit_log') is null then
    raise exception '02b-auditoria-freno detenido: falta 02-auditoria.sql';
  end if;
end $$;

-- ============ 1) Freno ============
-- El golpe viaja en la misma transacción que el insert: si el insert se
-- rechaza, se deshace; solo cuentan las filas que entran.
create or replace function public.audit_log_freno()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_firma text;
  v_pila text;
  v_nombre text;
  v_motivo text := '';
begin
  if new.origen <> 'cliente' or auth.uid() is null then
    return new;
  end if;
  new.created_at := now();

  v_firma := case new.action
    when 'estados.transicion' then 'aplicar_transicion\(text,uuid,text,text\)'
    when 'crm.exportar' then 'crm_exportar\(text,text,text,text,uuid,text,boolean\)'
    when 'productos.importar' then 'productos_importar\(jsonb,boolean\)'
  end;
  if v_firma is not null then
    get diagnostics v_pila = pg_context;
    v_nombre := substring(v_firma from '^[a-z_]+');
    if exists (select 1 from pg_catalog.pg_proc p
                where p.proname = v_nombre and p.pronamespace <> 'public'::pg_catalog.regnamespace) then
      v_motivo := ' (sin exención: hay una función ' || v_nombre || ' fuera de public)';
    -- Una línea de la pila que no es la primera (esta función) y que nombra
    -- la función sin ser el texto citado de una sentencia
    elsif v_pila ~ ('\n[^\n"]* (public\.)?' || v_firma || ' ') then
      return new;
    end if;
  end if;

  if public.rate_limit_hit('audit:' || auth.uid()::text, 3600, 300) then
    raise exception 'Demasiados registros de auditoría: espera a la hora siguiente%', v_motivo
      using errcode = '42501', hint = 'auditoria_limite';
  end if;
  return new;
end;
$$;

revoke execute on function public.audit_log_freno() from public, anon, authenticated;

drop trigger if exists audit_log_freno on public.audit_log;
create trigger audit_log_freno
  before insert on public.audit_log
  for each row execute function public.audit_log_freno();

notify pgrst, 'reload schema';

-- ============ Verificación: aborta el archivo si algo no quedó ============
do $$
declare v text;
begin
  if not exists (select 1 from pg_catalog.pg_trigger t
                  where t.tgname = 'audit_log_freno' and t.tgrelid = 'public.audit_log'::regclass
                    and t.tgenabled <> 'D') then
    raise exception '02b-auditoria-freno: falta el trigger audit_log_freno o está desactivado';
  end if;

  if not exists (select 1 from pg_catalog.pg_proc p
                  where p.oid = to_regprocedure('public.audit_log_freno()') and p.prosecdef)
     or has_function_privilege('authenticated', 'public.audit_log_freno()', 'execute') then
    raise exception '02b-auditoria-freno: audit_log_freno sin security definer o ejecutable por authenticated';
  end if;

  select string_agg(p.oid::regprocedure::text, ', ') into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.prosecdef
     and has_function_privilege('anon', p.oid, 'execute');
  if v is not null then
    raise exception '02b-auditoria-freno: funciones security definer ejecutables por anon: %', v;
  end if;
end $$;
