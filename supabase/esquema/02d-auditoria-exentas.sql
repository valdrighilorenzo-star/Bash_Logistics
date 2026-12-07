-- ============================================================
-- 02d-auditoria-exentas.sql — Núcleo: la importación y la exportación de
-- Terceros quedan exentas del freno de la auditoría
-- Esquema consolidado del producto (PP-DEC-02). Lo aplica
-- tools/instalar/aplicar.mjs en una transacción. IDEMPOTENTE. Un archivo
-- aplicado no se edita: un cambio va en un archivo nuevo. Lleva letra para
-- no renumerar: en una instalación hecha se aplica como pendiente del
-- núcleo, antes de activar Terceros (el bloque 0 de 25-terceros.sql lo
-- exige); en una nueva, después de 02b y 02c.
--
-- Origen: código nuevo del producto (docs/modulos/terceros.md, 4.3 y
-- decisión técnica 1.4.12).
--
-- Qué cambia: redefine audit_log_freno() con el cuerpo de
-- 02b-auditoria-freno.sql idéntico salvo el case de la lista de exentas, que
-- suma terceros_importar y terceros_exportar (25-terceros.sql). Las dos
-- escriben su fila de audit_log con la sesión de quien llama, como
-- productos_importar y crm_exportar: sin exención contarían en el tope de
-- 300 por hora y miembro, y una importación de 10 000 terceros en lotes de
-- 100 se lo comería. La exención solo mira la pila al insertar: no necesita
-- que las funciones existan todavía. Lo que no cierra, igual que en 02b:
-- sus filas no tienen tope; cada una exige su permiso.
--
-- Requisitos: 02b-auditoria-freno.sql aplicado; ejecutarlo como postgres.
-- El bloque 0 aborta sin cambiar nada si falta algo.
--
-- Efectos:
--   | Objeto            | Qué                                                    |
--   |-------------------|--------------------------------------------------------|
--   | audit_log_freno() | la misma función de 02b con cinco acciones exentas     |
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '02d-auditoria-exentas detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if to_regprocedure('public.rate_limit_hit(text,integer,integer)') is null then
    raise exception '02d-auditoria-exentas detenido: falta 01-seguridad.sql';
  end if;
  if to_regprocedure('public.audit_log_freno()') is null
     or not exists (select 1 from pg_catalog.pg_trigger t
                     where t.tgname = 'audit_log_freno' and t.tgrelid = 'public.audit_log'::regclass) then
    raise exception '02d-auditoria-exentas detenido: falta 02b-auditoria-freno.sql';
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
    when 'terceros.importar' then 'terceros_importar\(jsonb,boolean\)'
    when 'terceros.exportar' then 'terceros_exportar\(text,text,text,boolean\)'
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
declare
  v text;
  v_src text;
begin
  if not exists (select 1 from pg_catalog.pg_trigger t
                  where t.tgname = 'audit_log_freno' and t.tgrelid = 'public.audit_log'::regclass
                    and t.tgenabled <> 'D') then
    raise exception '02d-auditoria-exentas: falta el trigger audit_log_freno o está desactivado';
  end if;

  if not exists (select 1 from pg_catalog.pg_proc p
                  where p.oid = to_regprocedure('public.audit_log_freno()') and p.prosecdef)
     or has_function_privilege('authenticated', 'public.audit_log_freno()', 'execute') then
    raise exception '02d-auditoria-exentas: audit_log_freno sin security definer o ejecutable por authenticated';
  end if;

  select string_agg(p.oid::regprocedure::text, ', ') into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.prosecdef
     and has_function_privilege('anon', p.oid, 'execute');
  if v is not null then
    raise exception '02d-auditoria-exentas: funciones security definer ejecutables por anon: %', v;
  end if;

  -- Las cinco acciones exentas, cada una con la firma de su función
  select p.prosrc into v_src from pg_catalog.pg_proc p where p.oid = to_regprocedure('public.audit_log_freno()');
  select string_agg(x.accion, ', ') into v
    from (values ('estados.transicion', 'aplicar_transicion\(text,uuid,text,text\)'),
                 ('crm.exportar', 'crm_exportar\(text,text,text,text,uuid,text,boolean\)'),
                 ('productos.importar', 'productos_importar\(jsonb,boolean\)'),
                 ('terceros.importar', 'terceros_importar\(jsonb,boolean\)'),
                 ('terceros.exportar', 'terceros_exportar\(text,text,text,boolean\)')) as x(accion, firma)
   where position('when ''' || x.accion || ''' then ''' || x.firma || '''' in v_src) = 0;
  if v is not null then
    raise exception '02d-auditoria-exentas: audit_log_freno no exime: %', v;
  end if;
end $$;
