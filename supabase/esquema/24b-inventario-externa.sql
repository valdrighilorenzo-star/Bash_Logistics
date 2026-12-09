-- ============================================================
-- 24b-inventario-externa.sql — Existencias: interfaz para documentos de
-- otros módulos (entrada y anulación externas) y guarda que impide anular
-- desde Existencias un documento que nació en otro módulo
-- Corrección de 24-inventario.sql (PP-DEC-02): lo aplica
-- tools/instalar/modulos.mjs --activar inventario, o --activar compras
-- antes del puente 29b si Existencias ya estaba activo, en una
-- transacción. IDEMPOTENTE. Un archivo aplicado no se edita.
--
-- Origen: código nuevo del producto (diseño en docs/modulos/compras.md,
-- 1.4.6, 1.4.9 y 4.6, que implementa el contrato de 4.8 de
-- docs/modulos/inventario.md). Criterio de la pila de llamadas de
-- 02b-auditoria-freno.sql.
--
-- Genérica por origen: la usan Compras (29b) y, cuando llegue, Ventas, sin
-- depender una de otra. Cambio respecto de 4.8 de inventario.md: las dos
-- funciones son invoker y solo del dueño, no definer (la comprobación 30
-- exige que las únicas definer inventario_% sigan siendo tres); quien las
-- llama, la definer del otro módulo, ya corre como el dueño y comprobó su
-- permiso. La transición del documento sigue pidiendo publicar_inventario
-- a la sesión (has_perm lee auth.uid()).
--
-- Requisitos: 24-inventario.sql aplicado; ejecutarlo como postgres. El
-- bloque 0 aborta sin cambiar nada si falta algo.
--
-- Efectos:
--   | Objeto                          | Qué                                                    |
--   |---------------------------------|--------------------------------------------------------|
--   | inventario_entrada_externa(…)   | crea y publica una entrada de otro módulo; idempotente |
--   |                                 | por (origen, origen_id); solo el dueño                 |
--   | inventario_anular_externa(…)    | anula la entrada de (origen, origen_id); solo el dueño |
--   | inventario_externa_guardia()    | trigger: un documento con origen distinto de manual   |
--   |                                 | solo pasa a anulado desde inventario_anular_externa    |
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '24b-inventario-externa detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if to_regprocedure('public.inventario_aplicar(uuid,boolean,text)') is null
     or to_regclass('public.inventario_documentos') is null
     or to_regclass('public.inventario_documentos_origen_unico') is null
     or (select count(*) from pg_catalog.pg_attribute a
          where a.attrelid = 'public.inventario_documentos'::regclass and a.attname in ('origen', 'origen_id') and not a.attisdropped) <> 2 then
    raise exception '24b-inventario-externa detenido: falta 24-inventario.sql (modulos.mjs --activar inventario)';
  end if;
end $$;

-- ============ 1) Entrada y anulación externas ============
-- Entrada de otro módulo: idempotente por (origen, origen_id) con el índice
-- único de 24 (un documento publicado se devuelve sin hacer nada; en otro
-- estado, error). Crea el documento entrada con creado_via 'regla', sus
-- líneas (los triggers de 24 validan bodega, producto, lote, serie y
-- decimales) y su costo por unidad de la línea, y lo publica con
-- inventario_aplicar: misma fecha de bloqueo, mismos bloqueos, misma serie
-- y la transición con el permiso de la sesión. Cada elemento de p_lineas:
-- producto_id, unidad, cantidad, lote, vencimiento y costo_unitario
create or replace function public.inventario_entrada_externa(p_origen text, p_origen_id uuid, p_bodega uuid, p_fecha date,
                                                             p_lineas jsonb, p_referencia text default null)
returns uuid language plpgsql security invoker set search_path = public, pg_temp set lock_timeout = '3s' as $$
declare
  v_id uuid;
  v_estado text;
  v_linea uuid;
  x record;
begin
  if not public.has_modulo('inventario') then
    raise exception 'inventario: Existencias no está activo' using errcode = '42501', hint = 'inventario_externa_inactivo';
  end if;
  if p_origen is null or p_origen not in ('compras', 'ventas') or p_origen_id is null then
    raise exception 'inventario: origen externo no válido: %', coalesce(p_origen, 'null') using errcode = '22023', hint = 'inventario_externa_origen';
  end if;
  if p_lineas is null or jsonb_typeof(p_lineas) <> 'array' then
    raise exception 'inventario: las líneas van en una lista' using errcode = '22023', hint = 'inventario_externa_lineas';
  end if;

  select d.id, d.estado into v_id, v_estado
    from public.inventario_documentos d where d.origen = p_origen and d.origen_id = p_origen_id;
  if found then
    if v_estado = 'publicado' then
      return v_id;
    end if;
    raise exception 'inventario: el documento de ese origen ya existe en estado %', v_estado
      using errcode = '23514', hint = 'inventario_externa_estado';
  end if;

  insert into public.inventario_documentos (tipo, fecha, bodega_id, referencia, origen, origen_id, creado_via)
  values ('entrada', p_fecha, p_bodega, p_referencia, p_origen, p_origen_id, 'regla')
  returning id into v_id;
  for x in select e.value as f, e.n from jsonb_array_elements(p_lineas) with ordinality as e(value, n) order by e.n loop
    insert into public.inventario_lineas (documento_id, orden, producto_id, unidad, cantidad, lote_codigo, lote_vencimiento, creado_via)
    values (v_id, x.n, (x.f ->> 'producto_id')::uuid, x.f ->> 'unidad', (x.f ->> 'cantidad')::numeric, x.f ->> 'lote',
            (x.f ->> 'vencimiento')::date, 'regla')
    returning id into v_linea;
    if x.f ->> 'costo_unitario' is not null then
      insert into public.inventario_lineas_costos (linea_id, costo_unitario, creado_via)
      values (v_linea, (x.f ->> 'costo_unitario')::numeric, 'regla');
    end if;
  end loop;
  perform public.inventario_aplicar(v_id, false, null);
  return v_id;
end;
$$;

revoke execute on function public.inventario_entrada_externa(text, uuid, uuid, date, jsonb, text) from public, anon, authenticated, service_role;

-- Anulación externa: el documento publicado de (origen, origen_id), con el
-- reverso de inventario_aplicar. No fija ninguna marca: la guarda la
-- reconoce por la pila de llamadas
create or replace function public.inventario_anular_externa(p_origen text, p_origen_id uuid, p_motivo text)
returns void language plpgsql security invoker set search_path = public, pg_temp set lock_timeout = '3s' as $$
declare
  v_id uuid;
begin
  if not public.has_modulo('inventario') then
    raise exception 'inventario: Existencias no está activo' using errcode = '42501', hint = 'inventario_externa_inactivo';
  end if;
  select d.id into v_id
    from public.inventario_documentos d where d.origen = p_origen and d.origen_id = p_origen_id and d.estado = 'publicado';
  if v_id is null then
    raise exception 'inventario: no hay un documento publicado de ese origen' using errcode = '23514', hint = 'inventario_externa_no_existe';
  end if;
  perform public.inventario_aplicar(v_id, true, p_motivo);
end;
$$;

revoke execute on function public.inventario_anular_externa(text, uuid, text) from public, anon, authenticated, service_role;

-- ============ 2) Guarda de la anulación ============
-- Un documento con origen distinto de manual solo pasa a anulado si la pila
-- de llamadas (PG_CONTEXT) muestra que lo pide inventario_anular_externa de
-- public, con su firma, en una línea de marco: la sesión no puede fabricar
-- una línea de la pila, una sentencia o un comentario que cite el nombre no
-- casa, y con una homónima fuera de public no hay paso. No lee variables de sesión ni
-- tablas temporales. Solo el dueño ejecuta inventario_anular_externa, así
-- que en la pila solo aparece bajo la definer del otro módulo. Se llama
-- inventario_externa_guardia para ir antes de zy_estados_guardia y
-- zz_contrato_sellar
create or replace function public.inventario_externa_guardia()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_pila text;
begin
  if old.origen <> 'manual' and new.estado = 'anulado' and old.estado <> 'anulado' then
    if exists (select 1 from pg_catalog.pg_proc p
                where p.proname = 'inventario_anular_externa' and p.pronamespace <> 'public'::pg_catalog.regnamespace) then
      raise exception 'inventario: el documento nació en otro módulo y se anula desde él (sin paso: hay una función inventario_anular_externa fuera de public)'
        using errcode = '42501', hint = 'inventario_origen_externo';
    end if;
    get diagnostics v_pila = pg_context;
    -- Una línea de marco de la pila que no es la primera (esta función):
    -- empieza en la columna 0 con dos palabras («PL/pgSQL function», o
    -- «función PL/pgSQL» con lc_messages en español), sigue con la función
    -- y su firma exactas, sin otro esquema que public, y lleva el número de
    -- línea. El texto de una sentencia de varias líneas se copia en la pila
    -- tal cual: un comentario sangrado o tras «--» que nombre la función no
    -- casa, ni una homónima con otra firma ni una con prefijo de esquema
    if v_pila ~ '\n[^\n\t" ]+ [^\n\t" ]+ (public\.)?inventario_anular_externa\(text,uuid,text\) [^\n"]* [0-9]+ ' then
      return new;
    end if;
    raise exception 'inventario: el documento nació en otro módulo; se anula desde el documento que lo creó'
      using errcode = '42501', hint = 'inventario_origen_externo';
  end if;
  return new;
end;
$$;

revoke execute on function public.inventario_externa_guardia() from public, anon, authenticated, service_role;

drop trigger if exists inventario_externa_guardia on public.inventario_documentos;
create trigger inventario_externa_guardia before update on public.inventario_documentos
  for each row execute function public.inventario_externa_guardia();

notify pgrst, 'reload schema';

-- ============ Verificación: aborta el archivo si algo no quedó ============
-- La parte de la comprobación 58 de verificar.sql que es de Existencias y
-- la 30 con las tres firmas nuevas
do $$
declare
  v text;
begin
  select string_agg(f, ', ') into v
    from unnest(array['public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)',
                      'public.inventario_anular_externa(text,uuid,text)', 'public.inventario_externa_guardia()']) f
   where not exists (select 1 from pg_catalog.pg_proc p
                      where p.oid = to_regprocedure(f) and not p.prosecdef
                        and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%'))
      or has_function_privilege('anon', f, 'execute')
      or has_function_privilege('authenticated', f, 'execute')
      or has_function_privilege('service_role', f, 'execute')
      or exists (select 1 from pg_catalog.pg_proc p, pg_catalog.aclexplode(coalesce(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
                  where p.oid = to_regprocedure(f) and a.grantee = 0 and a.privilege_type = 'EXECUTE');
  if v is not null then
    raise exception '24b-inventario-externa: funciones que faltan, son security definer, no tienen search_path o las ejecuta la API: %', v;
  end if;
  select string_agg(p.proname, ', ' order by p.proname) into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'inventario\_%' and p.prosecdef;
  if v is distinct from 'inventario_anular, inventario_producto_validar, inventario_publicar' then
    raise exception '24b-inventario-externa: funciones security definer de inventario distintas de las tres previstas: %', coalesce(v, 'ninguna');
  end if;
  if not exists (select 1 from pg_catalog.pg_trigger g
                  where g.tgrelid = 'public.inventario_documentos'::regclass and g.tgname = 'inventario_externa_guardia'
                    and not g.tgisinternal and g.tgenabled <> 'D') then
    raise exception '24b-inventario-externa: falta la guarda inventario_externa_guardia o está desactivada';
  end if;
  select p.prosrc into v from pg_catalog.pg_proc p where p.oid = 'public.inventario_externa_guardia()'::regprocedure;
  if position('pg_context' in v) = 0 or position('current_setting' in v) > 0 or position('set_config' in v) > 0 then
    raise exception '24b-inventario-externa: la guarda no lee la pila de llamadas o lee una variable de sesión';
  end if;
  if position('inventario_aplicar(' in (select p.prosrc from pg_catalog.pg_proc p
                                          where p.oid = 'public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)'::regprocedure)) = 0
     or position('inventario_aplicar(' in (select p.prosrc from pg_catalog.pg_proc p
                                             where p.oid = 'public.inventario_anular_externa(text,uuid,text)'::regprocedure)) = 0 then
    raise exception '24b-inventario-externa: la entrada o la anulación externas no pasan por inventario_aplicar';
  end if;
end $$;
