-- ============================================================
-- 29b-compras-inventario.sql — Puente entre Compras y Existencias: llaves
-- de la recepción hacia la bodega y la entrada, y guarda que impide
-- desactivar Existencias con recepciones que lo movieron
-- Puente (BL-01b, PP-DEC-02): lo declara Compras en Modulo.puentes del
-- registro y lo aplica tools/instalar/modulos.mjs solo cuando Compras y
-- Existencias están activos, en cualquier orden de activación, en una
-- transacción. IDEMPOTENTE. Un archivo aplicado no se edita: una
-- corrección del puente va en 29c-… y se suma a la lista de puentes.
--
-- Origen: código nuevo del producto (diseño en docs/modulos/compras.md,
-- 1.4.7, 7.4 y 9.2).
--
-- No crea funciones de la API ni políticas: la interfaz es de Existencias
-- (24b) y la lógica de Compras (29). Toma su propio bloqueo asesor de
-- transacción (bl.instalador.puente), otra clave que la de modulos.mjs, que
-- sostiene la suya en otra conexión mientras este archivo se aplica. Las
-- llaves se crean si faltan, se dejan si son las esperadas y, si existen
-- con otra definición, el archivo aborta: nunca se quitan.
--
-- Requisitos: 29-compras.sql, 24-inventario.sql y 24b-inventario-externa.sql
-- aplicados; ejecutarlo como postgres. El bloque 0 aborta sin cambiar nada
-- si falta algo.
--
-- Efectos:
--   | Objeto                                  | Qué                                              |
--   |-----------------------------------------|--------------------------------------------------|
--   | compras_recepciones_bodega_id_fkey      | bodega de la recepción, restrict                 |
--   | compras_recepciones_entrada_id_fkey     | entrada de Existencias de la recepción, restrict |
--   | compras_inventario_desactivar_guardia() | trigger sobre modulos_instalacion: Existencias   |
--   |                                         | no se desactiva con recepciones que lo movieron  |
-- ============================================================

-- ============ 0) Requisitos y bloqueo: se detiene antes de cambiar nada ============
do $$
declare
  v_n int;
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '29b-compras-inventario detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  perform pg_advisory_xact_lock(hashtext('bl.instalador.puente'));
  if to_regclass('public.compras_recepciones') is null then
    raise exception '29b-compras-inventario detenido: falta 29-compras.sql (modulos.mjs --activar compras)';
  end if;
  if to_regclass('public.inventario_bodegas') is null or to_regclass('public.inventario_documentos') is null then
    raise exception '29b-compras-inventario detenido: falta 24-inventario.sql (modulos.mjs --activar inventario)';
  end if;
  if to_regprocedure('public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)') is null
     or to_regprocedure('public.inventario_anular_externa(text,uuid,text)') is null then
    raise exception '29b-compras-inventario detenido: falta 24b-inventario-externa.sql (modulos.mjs --activar inventario)';
  end if;
  select count(*) into v_n
    from public.compras_recepciones r
   where (r.bodega_id is not null and not exists (select 1 from public.inventario_bodegas b where b.id = r.bodega_id))
      or (r.entrada_id is not null and not exists (select 1 from public.inventario_documentos d where d.id = r.entrada_id));
  if v_n > 0 then
    raise exception '29b-compras-inventario detenido: % recepción(es) con bodega o entrada que no existen en Existencias', v_n;
  end if;
end $$;

-- ============ 1) Llaves ============
-- Se leen en pg_constraint con el bloqueo tomado: si existe la esperada y
-- validada no se toca, si existe otra o una NOT VALID el archivo aborta, si
-- falta se crea
do $$
declare
  c record;
  v_oid oid;
  v_bien boolean;
begin
  for c in
    select x.llave, x.columna, x.destino::regclass as destino
      from (values ('compras_recepciones_bodega_id_fkey', 'bodega_id', 'public.inventario_bodegas'),
                   ('compras_recepciones_entrada_id_fkey', 'entrada_id', 'public.inventario_documentos')) x(llave, columna, destino)
  loop
    select k.oid,
           k.contype = 'f' and k.convalidated and k.confrelid = c.destino and k.confdeltype = 'r'
           and k.conkey = array[(select a.attnum from pg_catalog.pg_attribute a
                                  where a.attrelid = 'public.compras_recepciones'::regclass and a.attname = c.columna)]
           and k.confkey = array[(select a.attnum from pg_catalog.pg_attribute a where a.attrelid = c.destino and a.attname = 'id')]
      into v_oid, v_bien
      from pg_catalog.pg_constraint k
     where k.conrelid = 'public.compras_recepciones'::regclass and k.conname = c.llave;
    if v_oid is null then
      execute format('alter table public.compras_recepciones add constraint %I foreign key (%I) references %s (id) on delete restrict',
                     c.llave, c.columna, c.destino);
    elsif not v_bien then
      raise exception '29b-compras-inventario: % ya existe con otra definición o sin validar (NOT VALID); revísala a mano', c.llave;
    end if;
  end loop;
end $$;

create index if not exists compras_recepciones_bodega_idx on public.compras_recepciones (bodega_id);
create index if not exists compras_recepciones_entrada_idx on public.compras_recepciones (entrada_id);

-- ============ 2) Guarda de desactivación ============
-- Con Existencias inactivo, las recepciones que lo movieron no se podrían
-- anular y Compras seguiría publicando sin entrada sobre un inventario con
-- historia. La desactivación la hace quien instala con su conexión
-- (PP-DEC-04): invoker basta. Concurrencia: el update o el delete bloquea
-- la fila antes de disparar este trigger, y ese bloqueo choca con el for
-- share que compras_recepcion_cambiar toma sobre la misma fila al publicar;
-- la consulta de abajo corre después, con una instantánea nueva (la función
-- es volatile), y ve la recepción que esa publicación dejó. Comprobación 59
create or replace function public.compras_inventario_desactivar_guardia()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if old.slug = 'inventario' and old.activo and (tg_op = 'DELETE' or not new.activo)
     and exists (select 1 from public.compras_recepciones r where r.estado = 'publicada' and r.mueve_existencias) then
    raise exception 'compras: hay recepciones de Compras que movieron existencias; anúlalas antes de desactivar Existencias'
      using errcode = '23514', hint = 'compras_existencias_vinculadas';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

revoke execute on function public.compras_inventario_desactivar_guardia() from public, anon, authenticated, service_role;

drop trigger if exists compras_inventario_desactivar_guardia on public.modulos_instalacion;
create trigger compras_inventario_desactivar_guardia before update or delete on public.modulos_instalacion
  for each row execute function public.compras_inventario_desactivar_guardia();

notify pgrst, 'reload schema';

-- ============ Verificación: aborta el archivo si algo no quedó ============
-- La comprobación 58 de verificar.sql
do $$
declare
  v text;
begin
  select string_agg(f, ', ') into v
    from unnest(array['public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)',
                      'public.inventario_anular_externa(text,uuid,text)', 'public.inventario_externa_guardia()',
                      'public.compras_inventario_desactivar_guardia()']) f
   where to_regprocedure(f) is null
      or has_function_privilege('authenticated', f, 'execute')
      or has_function_privilege('service_role', f, 'execute')
      or not exists (select 1 from pg_catalog.pg_proc p
                      where p.oid = to_regprocedure(f) and not p.prosecdef
                        and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%'));
  if v is not null then
    raise exception '29b-compras-inventario: funciones que faltan, son security definer, sin search_path o ejecutables por la API: %', v;
  end if;
  if (select count(*) from pg_catalog.pg_constraint k
       where k.conrelid = 'public.compras_recepciones'::regclass and k.contype = 'f' and k.convalidated and k.confdeltype = 'r'
         and ((k.conname = 'compras_recepciones_bodega_id_fkey' and k.confrelid = 'public.inventario_bodegas'::regclass)
              or (k.conname = 'compras_recepciones_entrada_id_fkey' and k.confrelid = 'public.inventario_documentos'::regclass))) <> 2 then
    raise exception '29b-compras-inventario: faltan las llaves de la recepción hacia Existencias o no están validadas';
  end if;
  if not exists (select 1 from pg_catalog.pg_trigger g
                  where g.tgrelid = 'public.inventario_documentos'::regclass and g.tgname = 'inventario_externa_guardia'
                    and not g.tgisinternal and g.tgenabled <> 'D')
     or not exists (select 1 from pg_catalog.pg_trigger g
                     where g.tgrelid = 'public.modulos_instalacion'::regclass and g.tgname = 'compras_inventario_desactivar_guardia'
                       and not g.tgisinternal and g.tgenabled <> 'D') then
    raise exception '29b-compras-inventario: falta la guarda de la entrada externa o la de desactivación de Existencias';
  end if;
  select string_agg(coalesce(r.numero, r.id::text), ', ') into v
    from public.compras_recepciones r
    left join public.inventario_documentos d on d.id = r.entrada_id
   where r.mueve_existencias
     and (d.id is null or d.origen <> 'compras' or d.origen_id <> r.id
          or (r.estado = 'publicada') <> (d.estado = 'publicado') or (r.estado = 'anulada') <> (d.estado = 'anulado'));
  if v is not null then
    raise exception '29b-compras-inventario: recepciones que movieron existencias sin su entrada o con una entrada que no corresponde: %', v;
  end if;
end $$;
