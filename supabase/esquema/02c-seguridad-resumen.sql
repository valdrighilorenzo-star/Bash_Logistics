-- ============================================================
-- 02c-seguridad-resumen.sql — Núcleo: seguridad_resumen() v3, con el
-- inventario de lo que queda abierto a anon
-- Esquema consolidado del producto (PP-DEC-02). Lo aplica
-- tools/instalar/aplicar.mjs en una transacción. IDEMPOTENTE. Un archivo
-- aplicado no se edita: un cambio va en un archivo nuevo. Reemplaza la v2 de
-- 02-auditoria.sql: re-ejecutar 02 a mano vuelve a la v2 y exige re-ejecutar
-- este.
--
-- Origen (team-portal, solo lectura): migración 97. Conserva las claves de
-- la v2 del producto, con su exigencia de que exigir_mfa sea RESTRICTIVE, y
-- añade:
--   | Clave                    | Qué lista                                           |
--   |--------------------------|-----------------------------------------------------|
--   | grants_anon              | privilegios de public para anon o PUBLIC, de tabla, |
--   |                          | de columna y de secuencia                           |
--   | politicas_true           | políticas de public y storage que no son de lectura |
--   |                          | y llevan using o with check a secas en true         |
--   | buckets_publicos         | buckets que se sirven sin la RLS                    |
--   | storage_select_anon      | políticas de lectura de storage.objects para anon o |
--   |                          | public                                              |
--   | invoker_ejecutables_anon | funciones de public sin security definer que anon   |
--   |                          | ejecuta, fuera de las de extensiones                |
-- No viajan leads_24h (módulo sitio-web) ni svc_atributos (el producto no
-- tiene roles de base propios para cuentas de servicio).
--
-- La función solo hace el inventario. Qué está aceptado lo decide
-- netlify/functions/revision-seguridad.mts (ACEPTADOS) y lo comprueba además
-- verificar.sql. La salida trae nombres de políticas, funciones y tablas: es
-- solo de la service role.
--
-- Requisitos: 02-auditoria.sql aplicado y el esquema storage de Supabase;
-- ejecutarlo como postgres. El bloque 0 aborta sin cambiar nada si falta
-- algo.
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '02c-seguridad-resumen detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if to_regprocedure('public.seguridad_resumen()') is null or to_regclass('public.audit_log') is null then
    raise exception '02c-seguridad-resumen detenido: falta 02-auditoria.sql';
  end if;
  if to_regclass('storage.buckets') is null or to_regclass('storage.objects') is null then
    raise exception '02c-seguridad-resumen detenido: falta el esquema storage de Supabase (buckets, objects)';
  end if;
end $$;

-- ============ 1) Resumen de seguridad v3 ============
create or replace function public.seguridad_resumen()
returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'generado_at', now(),
    'admins', (
      select coalesce(jsonb_agg(u.email order by u.email), '[]'::jsonb)
        from auth.users u
       where exists (select 1 from public.user_roles ur where ur.user_id = u.id and ur.role = 'admin')),
    'definer_ejecutables_anon', (
      select coalesce(jsonb_agg(x.firma order by x.firma), '[]'::jsonb)
        from (select p.oid::regprocedure::text as firma
                from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public'
                 and p.prosecdef
                 and p.prorettype <> 'pg_catalog.trigger'::pg_catalog.regtype
                 and has_function_privilege('anon', p.oid, 'execute')) x),
    'tablas_sin_rls', (
      select coalesce(jsonb_agg(c.relname order by c.relname), '[]'::jsonb)
        from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid = c.relnamespace
       where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity),
    'tablas_sin_exigir_mfa', (
      select coalesce(jsonb_agg(c.relname order by c.relname), '[]'::jsonb)
        from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid = c.relnamespace
       where n.nspname = 'public' and c.relkind in ('r', 'p') and c.relrowsecurity
         and not exists (select 1 from pg_catalog.pg_policies pp
                          where pp.schemaname = 'public' and pp.tablename = c.relname
                            and pp.policyname = 'exigir_mfa' and pp.permissive = 'RESTRICTIVE')),
    'storage_exigir_mfa', exists (
      select 1 from pg_catalog.pg_policies pp
       where pp.schemaname = 'storage' and pp.tablename = 'objects' and pp.policyname = 'exigir_mfa'
         and pp.permissive = 'RESTRICTIVE'),
    'cambios_24h', (
      select coalesce(jsonb_object_agg(x.action, x.n), '{}'::jsonb)
        from (select a.action, count(*) as n
                from public.audit_log a
               where a.origen = 'base'
                 and a.created_at > now() - interval '24 hours'
                 and a.entity in ('roles', 'user_roles', 'security_settings', 'connectors')
               group by a.action) x),
    'grants_anon', (
      select coalesce(jsonb_agg(g.table_name || ':' || g.privilege_type
                                order by g.table_name, g.privilege_type), '[]'::jsonb)
        from information_schema.role_table_grants g
       where g.table_schema = 'public' and g.grantee in ('anon', 'PUBLIC')) ||
      (select coalesce(jsonb_agg(c.relname || '.' || a.attname || ':' || x.privilege_type
                                 order by c.relname, a.attname, x.privilege_type), '[]'::jsonb)
         from pg_catalog.pg_attribute a
         join pg_catalog.pg_class c on c.oid = a.attrelid
         join pg_catalog.pg_namespace n on n.oid = c.relnamespace
         cross join lateral pg_catalog.aclexplode(a.attacl) x
        where n.nspname = 'public' and a.attacl is not null
          and x.grantee in (0, 'anon'::regrole::oid)) ||
      (select coalesce(jsonb_agg(c.relname || ':' || x.privilege_type
                                 order by c.relname, x.privilege_type), '[]'::jsonb)
         from pg_catalog.pg_class c
         join pg_catalog.pg_namespace n on n.oid = c.relnamespace
         cross join lateral pg_catalog.aclexplode(c.relacl) x
        where n.nspname = 'public' and c.relkind = 'S' and c.relacl is not null
          and x.grantee in (0, 'anon'::regrole::oid)),
    'politicas_true', (
      select coalesce(jsonb_agg(p.schemaname || '.' || p.tablename || '.' || p.policyname
                                order by p.schemaname, p.tablename, p.policyname), '[]'::jsonb)
        from pg_catalog.pg_policies p
       where p.schemaname in ('public', 'storage') and p.cmd <> 'SELECT'
         and (p.qual = 'true' or p.with_check = 'true')),
    'buckets_publicos', (
      select coalesce(jsonb_agg(b.id order by b.id), '[]'::jsonb)
        from storage.buckets b where b.public),
    'storage_select_anon', (
      select coalesce(jsonb_agg(p.policyname order by p.policyname), '[]'::jsonb)
        from pg_catalog.pg_policies p
       where p.schemaname = 'storage' and p.tablename = 'objects'
         and p.cmd in ('SELECT', 'ALL') and p.roles && array['anon', 'public']::name[]),
    'invoker_ejecutables_anon', (
      select coalesce(jsonb_agg(x.firma order by x.firma), '[]'::jsonb)
        from (select p.oid::regprocedure::text as firma
                from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and not p.prosecdef
                 and p.prokind = 'f'
                 and p.prorettype <> 'pg_catalog.trigger'::pg_catalog.regtype
                 and has_function_privilege('anon', p.oid, 'execute')
                 and not exists (select 1 from pg_catalog.pg_depend d
                                  where d.classid = 'pg_catalog.pg_proc'::pg_catalog.regclass
                                    and d.objid = p.oid and d.deptype = 'e')) x)
  );
$$;

revoke execute on function public.seguridad_resumen() from public, anon, authenticated;
grant execute on function public.seguridad_resumen() to service_role;

notify pgrst, 'reload schema';

-- ============ Verificación: aborta el archivo si algo no quedó ============
-- Ejecuta la función: un error en sus consultas también aborta
do $$
declare v text;
begin
  select string_agg(k.clave, ', ') into v
    from unnest(array['generado_at', 'admins', 'definer_ejecutables_anon', 'tablas_sin_rls', 'tablas_sin_exigir_mfa',
                      'storage_exigir_mfa', 'cambios_24h', 'grants_anon', 'politicas_true', 'buckets_publicos',
                      'storage_select_anon', 'invoker_ejecutables_anon']) as k(clave)
   where not (public.seguridad_resumen() ? k.clave);
  if v is not null then
    raise exception '02c-seguridad-resumen: seguridad_resumen() sin las claves: %', v;
  end if;

  if has_function_privilege('authenticated', 'public.seguridad_resumen()', 'execute')
     or has_function_privilege('anon', 'public.seguridad_resumen()', 'execute')
     or not has_function_privilege('service_role', 'public.seguridad_resumen()', 'execute') then
    raise exception '02c-seguridad-resumen: seguridad_resumen() debe ser solo de la service role';
  end if;
end $$;
