-- ============================================================
-- 09d-bloqueo.sql — Núcleo: fecha de bloqueo (BL-69a, ámbito global)
-- Esquema consolidado del producto (PP-DEC-02). Lo aplica
-- tools/instalar/aplicar.mjs en una transacción. IDEMPOTENTE. Un archivo
-- aplicado no se edita: un cambio va en un archivo nuevo (09e-…). Lleva
-- letra para no renumerar: va después de 09c en una instalación nueva y en
-- una hecha (necesita has_perm, is_admin, aplicar_exigir_mfa y
-- zona_instalacion).
--
-- Origen: código nuevo del producto (diseño en docs/modulos/inventario.md,
-- 2.1, 3.3 y 4.7).
--
-- La fecha de bloqueo es el último día cerrado: nada se publica ni se anula
-- con fecha igual o anterior, tampoco un administrador (D-9 opción b; sin
-- rol exento, decisión 10.8). Es un historial de solo inserción: la vigente
-- es la fila de mayor id de su ámbito; moverla (cerrar o reabrir) es
-- insertar otra fila con motivo, y queda quién, cuándo y por qué. Sin filas
-- no hay bloqueo. Solo el ámbito global: el de impuestos lo añade
-- Facturación (0.9) en un 09e que amplía el check y bloqueo_exigir.
--
-- Cerrar y publicar no se cruzan: bloqueo_exigir toma un bloqueo asesor
-- compartido hasta el fin de la transacción y bloqueos_sellar el exclusivo
-- de la misma llave. Un cierre espera a las publicaciones y anulaciones en
-- curso; una que llega después espera al cierre y lo ve (bloqueo_exigir es
-- volatile: lee con una instantánea tomada tras obtener el bloqueo).
--
-- Requisitos: 00 a 09c aplicados; ejecutarlo como postgres. El bloque 0
-- aborta sin cambiar nada si falta algo.
--
-- Efectos:
--   | Objeto                       | Qué                                                  |
--   |------------------------------|------------------------------------------------------|
--   | bloqueos                     | historial de la fecha de bloqueo; lo lee todo        |
--   |                              | miembro, lo inserta un administrador, nadie lo cambia |
--   | bloqueos_sellar()            | trigger: bloqueo exclusivo, autor, hora y sin futuro |
--   | bloqueo_fecha(ambito)        | la fecha vigente del ámbito (null sin bloqueo)       |
--   | bloqueo_exigir(fecha, ambito)| falla si la fecha está cerrada; bloqueo compartido   |
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '09d-bloqueo detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if to_regprocedure('public.has_perm(text)') is null or to_regprocedure('public.is_admin(uuid)') is null then
    raise exception '09d-bloqueo detenido: falta 00-base.sql';
  end if;
  if to_regprocedure('public.aplicar_exigir_mfa()') is null then
    raise exception '09d-bloqueo detenido: falta 03-mfa.sql';
  end if;
  if to_regprocedure('public.zona_instalacion()') is null then
    raise exception '09d-bloqueo detenido: falta 07-widgets-uso.sql';
  end if;
end $$;

-- ============ 1) Historial de la fecha de bloqueo ============
create table if not exists public.bloqueos (
  id bigint generated always as identity primary key,
  ambito text not null default 'global' constraint bloqueos_ambito_check check (ambito in ('global')),
  fecha date not null,
  motivo text not null constraint bloqueos_motivo_check check (char_length(btrim(motivo)) between 3 and 300),
  autor_id uuid,
  created_at timestamptz not null default now()
);

create index if not exists bloqueos_ambito_idx on public.bloqueos (ambito, id desc);

-- ============ 2) Sello ============
-- Sin security definer: lee is_admin y zona_instalacion, que la API ejecuta.
-- Quien no es administrador falla antes de tomar el bloqueo exclusivo (la
-- política de insert lo rechazaría igual, pero después de esperar). El
-- bloqueo va antes de sellar: created_at es la hora en que lo obtuvo
-- (clock_timestamp, no la del inicio de su transacción), así que ningún
-- movimiento cubierto por el cierre puede tener un created_at posterior
-- (comprobación 39 de verificar.sql).
create or replace function public.bloqueos_sellar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'bloqueo: solo un administrador mueve la fecha de bloqueo' using errcode = '42501', hint = 'bloqueo_admin';
  end if;
  perform pg_advisory_xact_lock(hashtext('public.bloqueos'));
  new.autor_id := auth.uid();
  new.created_at := clock_timestamp();
  if new.fecha > (now() at time zone public.zona_instalacion())::date then
    raise exception 'bloqueo: la fecha de bloqueo no puede ser futura' using errcode = '23514', hint = 'bloqueo_futuro';
  end if;
  return new;
end;
$$;

revoke execute on function public.bloqueos_sellar() from public, anon, authenticated, service_role;

drop trigger if exists bloqueos_sellar on public.bloqueos;
create trigger bloqueos_sellar before insert on public.bloqueos
  for each row execute function public.bloqueos_sellar();

-- ============ 3) Consulta y exigencia ============
-- Fecha vigente del ámbito: la de la fila de mayor id
create or replace function public.bloqueo_fecha(p_ambito text default 'global')
returns date language sql stable security invoker set search_path = public, pg_temp as $$
  select b.fecha from public.bloqueos b where b.ambito = p_ambito order by b.id desc limit 1;
$$;

revoke execute on function public.bloqueo_fecha(text) from public, anon;
grant execute on function public.bloqueo_fecha(text) to authenticated, service_role;

-- La llaman las funciones que publican o anulan, en su transacción, antes
-- de escribir. volatile: la lectura de bloqueos toma una instantánea nueva
-- después de obtener el bloqueo compartido (una stable usaría la de la
-- consulta que la llamó y no vería un cierre recién confirmado). Una fecha
-- nula falla (fallar cerrado); un ámbito distinto de global también.
create or replace function public.bloqueo_exigir(p_fecha date, p_ambito text default 'global')
returns void language plpgsql volatile security invoker set search_path = public, pg_temp as $$
declare
  v_fecha date;
begin
  if p_ambito is distinct from 'global' then
    raise exception 'bloqueo: ámbito desconocido: %', coalesce(p_ambito, 'null') using errcode = '22023', hint = 'bloqueo_ambito';
  end if;
  perform pg_advisory_xact_lock_shared(hashtext('public.bloqueos'));
  select b.fecha into v_fecha from public.bloqueos b where b.ambito = p_ambito order by b.id desc limit 1;
  if p_fecha is null then
    raise exception 'bloqueo: el documento no tiene fecha' using errcode = '23514', hint = 'bloqueo_periodo';
  end if;
  if v_fecha is not null and p_fecha <= v_fecha then
    raise exception 'bloqueo: el periodo está cerrado hasta el %', to_char(v_fecha, 'YYYY-MM-DD')
      using errcode = '23514', hint = 'bloqueo_periodo';
  end if;
end;
$$;

revoke execute on function public.bloqueo_exigir(date, text) from public, anon;
grant execute on function public.bloqueo_exigir(date, text) to authenticated, service_role;

-- ============ 4) RLS, grants y políticas ============
-- Lee todo miembro (las pantallas muestran hasta qué fecha está cerrado);
-- inserta un administrador (autor_id y created_at los pone el trigger y lo
-- que mande el cliente se ignora); nadie de la API cambia ni borra,
-- tampoco la service role
alter table public.bloqueos enable row level security;

revoke all on table public.bloqueos from anon, authenticated, service_role;
grant select on table public.bloqueos to authenticated, service_role;
grant insert (ambito, fecha, motivo, autor_id, created_at) on table public.bloqueos to authenticated;

drop policy if exists bloqueos_select on public.bloqueos;
create policy bloqueos_select on public.bloqueos
  for select to authenticated
  using (true);

drop policy if exists bloqueos_insert on public.bloqueos;
create policy bloqueos_insert on public.bloqueos
  for insert to authenticated
  with check ((select public.is_admin()));

select public.aplicar_exigir_mfa();

notify pgrst, 'reload schema';

-- ============ Verificación: aborta el archivo si algo no quedó ============
-- La comprobación 29 de verificar.sql repite lo mismo en cada --verificar
do $$
declare
  t text;
  v_src text;
begin
  if to_regclass('public.bloqueos') is null
     or not (select c.relrowsecurity from pg_catalog.pg_class c where c.oid = 'public.bloqueos'::regclass)
     or not exists (select 1 from pg_catalog.pg_policies p
                     where p.schemaname = 'public' and p.tablename = 'bloqueos'
                       and p.policyname = 'exigir_mfa' and p.permissive = 'RESTRICTIVE') then
    raise exception '09d-bloqueo: bloqueos sin crear, sin RLS o sin exigir_mfa';
  end if;
  foreach t in array array['update', 'delete', 'truncate'] loop
    if has_table_privilege('authenticated', 'public.bloqueos', t)
       or has_table_privilege('anon', 'public.bloqueos', t)
       or has_table_privilege('service_role', 'public.bloqueos', t) then
      raise exception '09d-bloqueo: la API puede hacer % sobre bloqueos', t;
    end if;
  end loop;
  if has_any_column_privilege('authenticated', 'public.bloqueos', 'update')
     or has_column_privilege('authenticated', 'public.bloqueos', 'id', 'insert')
     or has_table_privilege('anon', 'public.bloqueos', 'select')
     or has_any_column_privilege('service_role', 'public.bloqueos', 'insert') then
    raise exception '09d-bloqueo: grants de bloqueos distintos de lo previsto';
  end if;
  if exists (select 1 from pg_catalog.pg_policies p
              where p.schemaname = 'public' and p.tablename = 'bloqueos' and p.permissive = 'PERMISSIVE'
                and p.cmd in ('UPDATE', 'DELETE', 'ALL')) then
    raise exception '09d-bloqueo: bloqueos tiene políticas de update o delete';
  end if;

  if not exists (select 1 from pg_catalog.pg_trigger g
                  where g.tgrelid = 'public.bloqueos'::regclass and g.tgname = 'bloqueos_sellar'
                    and not g.tgisinternal and g.tgenabled <> 'D') then
    raise exception '09d-bloqueo: falta el trigger bloqueos_sellar o está desactivado';
  end if;

  if (select count(*) from pg_catalog.pg_proc p
       where p.oid in (to_regprocedure('public.bloqueo_fecha(text)'), to_regprocedure('public.bloqueo_exigir(date,text)'),
                       to_regprocedure('public.bloqueos_sellar()'))
         and not p.prosecdef
         and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')) <> 3 then
    raise exception '09d-bloqueo: bloqueo_fecha, bloqueo_exigir o bloqueos_sellar falta, es security definer o no tiene search_path';
  end if;
  if (select p.provolatile from pg_catalog.pg_proc p where p.oid = 'public.bloqueo_exigir(date,text)'::regprocedure) <> 'v' then
    raise exception '09d-bloqueo: bloqueo_exigir no es volatile';
  end if;
  select p.prosrc into v_src from pg_catalog.pg_proc p where p.oid = 'public.bloqueo_exigir(date,text)'::regprocedure;
  if position('pg_advisory_xact_lock_shared(hashtext(''public.bloqueos''))' in v_src) = 0 then
    raise exception '09d-bloqueo: bloqueo_exigir no toma el bloqueo asesor compartido';
  end if;
  select p.prosrc into v_src from pg_catalog.pg_proc p where p.oid = 'public.bloqueos_sellar()'::regprocedure;
  if position('pg_advisory_xact_lock(hashtext(''public.bloqueos''))' in v_src) = 0 or position('clock_timestamp()' in v_src) = 0 then
    raise exception '09d-bloqueo: bloqueos_sellar no toma el bloqueo asesor exclusivo o no sella con clock_timestamp()';
  end if;

  if has_function_privilege('anon', 'public.bloqueo_fecha(text)', 'execute')
     or has_function_privilege('anon', 'public.bloqueo_exigir(date,text)', 'execute')
     or not has_function_privilege('authenticated', 'public.bloqueo_exigir(date,text)', 'execute')
     or has_function_privilege('authenticated', 'public.bloqueos_sellar()', 'execute')
     or has_function_privilege('service_role', 'public.bloqueos_sellar()', 'execute') then
    raise exception '09d-bloqueo: grants de las funciones de bloqueo distintos de lo previsto';
  end if;
end $$;
