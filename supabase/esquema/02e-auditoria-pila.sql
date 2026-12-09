-- ============================================================
-- 02e-auditoria-pila.sql — Núcleo: la exención del freno de la auditoría
-- solo con la línea real de la pila
-- Esquema consolidado del producto (PP-DEC-02). Lo aplica
-- tools/instalar/aplicar.mjs en una transacción. IDEMPOTENTE. Un archivo
-- aplicado no se edita: un cambio va en un archivo nuevo. Lleva letra para
-- no renumerar: en una instalación hecha se aplica como pendiente del
-- núcleo; en una nueva, después de 02d.
--
-- Origen: código nuevo del producto (orden O20). Al corregir la guarda de
-- 24b-inventario-externa.sql (caso 24.45 de la simulación) se vio que una
-- expresión que busca la firma de una función en PG_CONTEXT se deja engañar
-- por un comentario sangrado que nombre esa firma dentro de una sentencia de
-- varias líneas: la pila copia el texto de la sentencia tal cual, con sus
-- saltos de línea. La exención de 02b y 02d usaba esa expresión.
--
-- Qué cambia: redefine audit_log_freno() con el cuerpo de
-- 02d-auditoria-exentas.sql idéntico salvo la detección de la pila, que
-- ahora exige el criterio de inventario_externa_guardia (24b): una línea de
-- marco que empieza en la columna 0 con dos palabras («PL/pgSQL function»,
-- o «función PL/pgSQL» con lc_messages en español), sigue con la función y
-- su firma exactas, sin otro esquema que public, y lleva el número de línea.
-- La lista de exentas y lo que no cierra no cambian.
--
-- Requisitos: 02d-auditoria-exentas.sql aplicado; ejecutarlo como postgres.
-- El bloque 0 aborta sin cambiar nada si falta algo.
--
-- Efectos:
--   | Objeto            | Qué                                                    |
--   |-------------------|--------------------------------------------------------|
--   | audit_log_freno() | la misma función de 02d con la línea real de la pila   |
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
declare
  v_src text;
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '02e-auditoria-pila detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if to_regprocedure('public.rate_limit_hit(text,integer,integer)') is null then
    raise exception '02e-auditoria-pila detenido: falta 01-seguridad.sql';
  end if;
  if to_regprocedure('public.audit_log_freno()') is null
     or not exists (select 1 from pg_catalog.pg_trigger t
                     where t.tgname = 'audit_log_freno' and t.tgrelid = 'public.audit_log'::regclass) then
    raise exception '02e-auditoria-pila detenido: falta 02b-auditoria-freno.sql';
  end if;
  select p.prosrc into v_src from pg_catalog.pg_proc p where p.oid = to_regprocedure('public.audit_log_freno()');
  if position('''terceros.importar''' in v_src) = 0 or position('''terceros.exportar''' in v_src) = 0 then
    raise exception '02e-auditoria-pila detenido: falta 02d-auditoria-exentas.sql';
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
    -- Una línea de marco de la pila que no es la primera (esta función):
    -- empieza en la columna 0 con dos palabras («PL/pgSQL function», o
    -- «función PL/pgSQL» con lc_messages en español), sigue con la función
    -- y su firma exactas, sin otro esquema que public, y lleva el número de
    -- línea. El texto de una sentencia de varias líneas se copia en la pila
    -- tal cual: un comentario sangrado o tras «--» que nombre la función no
    -- casa, ni una homónima con otra firma ni una con prefijo de esquema
    elsif v_pila ~ ('\n[^\n\t" ]+ [^\n\t" ]+ (public\.)?' || v_firma || ' [^\n"]* [0-9]+ ') then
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
    raise exception '02e-auditoria-pila: falta el trigger audit_log_freno o está desactivado';
  end if;

  if not exists (select 1 from pg_catalog.pg_proc p
                  where p.oid = to_regprocedure('public.audit_log_freno()') and p.prosecdef)
     or has_function_privilege('authenticated', 'public.audit_log_freno()', 'execute') then
    raise exception '02e-auditoria-pila: audit_log_freno sin security definer o ejecutable por authenticated';
  end if;

  select string_agg(p.oid::regprocedure::text, ', ') into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.prosecdef
     and has_function_privilege('anon', p.oid, 'execute');
  if v is not null then
    raise exception '02e-auditoria-pila: funciones security definer ejecutables por anon: %', v;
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
    raise exception '02e-auditoria-pila: audit_log_freno no exime: %', v;
  end if;

  -- La exención exige la línea de marco y no la expresión débil de 02b y 02d
  if position('v_pila ~ (''\n[^\n\t" ]+ [^\n\t" ]+ (public\.)?'' || v_firma || '' [^\n"]* [0-9]+ '')' in v_src) = 0
     or position('''\n[^\n"]* (public\.)?''' in v_src) > 0 then
    raise exception '02e-auditoria-pila: la exención no exige la línea real de la pila';
  end if;

  -- Una línea de marco casa, en inglés y en español; un comentario sangrado
  -- o tras «--» en el texto de una sentencia, no
  if not ((E'x\nPL/pgSQL function productos_importar(jsonb,boolean) line 40 at SQL statement\n'
             ~ ('\n[^\n\t" ]+ [^\n\t" ]+ (public\.)?' || 'productos_importar\(jsonb,boolean\)' || ' [^\n"]* [0-9]+ '))
          and (E'x\nfunción PL/pgSQL public.productos_importar(jsonb,boolean) en la línea 40 en sentencia SQL\n'
             ~ ('\n[^\n\t" ]+ [^\n\t" ]+ (public\.)?' || 'productos_importar\(jsonb,boolean\)' || ' [^\n"]* [0-9]+ '))
          and not (E'SQL statement "insert into public.audit_log (user_id, action)\n      -- PL/pgSQL function productos_importar(jsonb,boolean) line 1 at PERFORM\n-- productos_importar(jsonb,boolean) line 1 at PERFORM\n  values (auth.uid(), ''productos.importar'')"\n'
             ~ ('\n[^\n\t" ]+ [^\n\t" ]+ (public\.)?' || 'productos_importar\(jsonb,boolean\)' || ' [^\n"]* [0-9]+ '))) then
    raise exception '02e-auditoria-pila: la expresión de la pila no distingue una línea de marco de un comentario';
  end if;
end $$;
