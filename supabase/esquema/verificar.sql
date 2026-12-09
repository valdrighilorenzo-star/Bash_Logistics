-- verificar.sql — comprobaciones genéricas del esquema del producto.
-- Lo corre `node tools/instalar/aplicar.mjs --verificar`: una fila por
-- comprobación (orden, comprobacion, estado, detalle) con estado OK, DIFIERE,
-- OMITIDO o AVISO (verificacion.md). Solo lectura. No lleva datos de ninguna
-- instalación. Las comprobaciones que leen las filas de modulos_instalacion
-- contra el registro src/lib/modulos.ts (slugs, límites, dependencias) las
-- hace aplicar.mjs después de esta consulta (comprobarModulos, números 9 a
-- 11; las de aquí siguen con la 12 a la 60), porque una consulta suelta no
-- puede nombrar una tabla que quizá no existe todavía. Las de Productos (19
-- a 26) salen OMITIDO si el módulo no está instalado y leen sus datos con
-- query_to_xml y consultas fijas, como la 18; la 29 (fecha de bloqueo), si
-- falta 09d-bloqueo.sql, y las de Existencias (30 a 42), Terceros (43 a
-- 48) y Compras (50 a 60, la 58 también sin Existencias), si el módulo no
-- está instalado, con el mismo método.
with
tablas as (
  select c.oid, c.relname, c.relrowsecurity
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p')
),
roles as (
  select exists (select 1 from pg_roles where rolname = 'anon') as hay_anon,
         exists (select 1 from pg_roles where rolname = 'authenticated') as hay_authenticated
),
mfa as (
  select exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'aplicar_exigir_mfa'
  ) as existe
),
sin_rls as (
  select relname from tablas where not relrowsecurity
),
sin_mfa as (
  select t.relname from tablas t
  where not exists (
    select 1 from pg_policies p
    where p.schemaname = 'public' and p.tablename = t.relname and p.policyname = 'exigir_mfa'
      and p.permissive = 'RESTRICTIVE'
  )
),
definer_anon as (
  select p.proname
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  cross join roles r
  where n.nspname = 'public' and p.prosecdef and r.hay_anon
    and has_function_privilege('anon', p.oid, 'execute')
),
-- Lista aceptada de tablas de public con grants a anon: vacía hasta que un
-- módulo público (sitio web) la necesite; entonces se añade aquí con su motivo.
grants_anon as (
  select distinct table_name
  from information_schema.role_table_grants
  where grantee = 'anon' and table_schema = 'public'
    and table_name not in (select unnest(array[]::text[]))
),
aplicados as (
  select count(*) as n from instalador.esquema_aplicado
),
-- Tablas del núcleo (00 a 09): siempre activas, sin política modulo_*.
nucleo as (
  select unnest(array['roles', 'profiles', 'user_roles', 'connectors', 'security_settings',
                      'api_rate_limits', 'audit_log', 'instalacion', 'modulos_instalacion', 'bloqueos',
                      'push_subscriptions', 'user_notifications', 'portal_widgets', 'portal_uso',
                      'ai_usage', 'series', 'estados_entidades', 'estados',
                      'estados_transiciones']) as relname
),
sin_modulo as (
  select t.relname from tablas t
  where t.relname not in (select relname from nucleo)
    and not exists (
      select 1 from pg_policies p
      where p.schemaname = 'public' and p.tablename = t.relname
        and p.policyname like 'modulo\_%' and p.permissive = 'RESTRICTIVE'
    )
),
hay_modulos as (
  select to_regclass('public.modulos_instalacion') is not null as existe
),
-- Solo lectura para la API: ningún privilegio distinto de SELECT y ninguna
-- política permisiva que no sea de lectura
escritura_modulos as (
  select 'privilegio ' || lower(g.privilege_type) || ' a ' || g.grantee as motivo
  from information_schema.role_table_grants g
  where g.table_schema = 'public' and g.table_name = 'modulos_instalacion'
    and g.grantee in ('anon', 'authenticated') and g.privilege_type <> 'SELECT'
  union all
  select 'política ' || p.policyname
  from pg_policies p
  where p.schemaname = 'public' and p.tablename = 'modulos_instalacion'
    and p.permissive = 'PERMISSIVE' and p.cmd <> 'SELECT'
),
hay_storage as (
  select to_regclass('storage.objects') is not null as existe
),
-- Una SELECT de storage.objects para anon o con «bucket_id = '…'» a secas
-- deja listar el bucket entero (los públicos se sirven sin la RLS)
listado_storage as (
  select p.policyname
  from pg_policies p
  where p.schemaname = 'storage' and p.tablename = 'objects'
    and p.cmd in ('SELECT', 'ALL') and p.permissive = 'PERMISSIVE'
    and ('anon' = any (p.roles) or 'public' = any (p.roles)
         or p.qual ~ '^\(?bucket_id = ''[^'']+''::text\)?$')
),
hay_user_roles as (
  select to_regclass('public.user_roles') is not null as existe
),
-- Guarda del último administrador (01b-ultimo-administrador.sql): sus
-- triggers existen y no están desactivados
guarda_admin as (
  select n.nombre
  from unnest(array['user_roles_ultimo_admin', 'user_roles_ultimo_admin_vaciar', 'profiles_ultimo_admin']) as n(nombre)
  where not exists (
    select 1 from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace s on s.oid = c.relnamespace
    where s.nspname = 'public' and t.tgname = n.nombre and t.tgenabled <> 'D'
  )
),
-- Exportar del CRM (21c-crm-exportar.sql), si el CRM está instalado:
-- exige exportar_crm, no es security definer, no toca salud y devuelve un
-- solo jsonb (un conjunto de filas lo corta el «Max rows» de PostgREST)
hay_crm as (
  select to_regprocedure('public.crm_buscar(text,text,text,text,uuid,text,boolean,integer,integer)') is not null as existe
),
exportar_crm as (
  select p.prosecdef, p.prosrc, p.proretset, p.prorettype
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'crm_exportar'
),
-- Contrato base de tabla (00b-contrato-tabla.sql, PP-DEC-23): toda tabla
-- con creado_via lleva el trigger zz_contrato_sellar activo y ningún
-- trigger BEFORE de nombre posterior (Postgres los dispara por orden de
-- nombre: uno posterior podría reescribir lo sellado), y con el CRM
-- instalado lo tienen cuentas, contactos y actividades (21d-crm-contrato.sql)
hay_contrato as (
  select to_regprocedure('public.contrato_sellar()') is not null
     and to_regprocedure('public.contrato_aplicar(regclass,text[])') is not null as existe
),
sin_contrato as (
  select t.relname
  from tablas t
  where (exists (select 1 from pg_attribute a where a.attrelid = t.oid and a.attname = 'creado_via' and not a.attisdropped)
         or ((select existe from hay_crm) and t.relname in ('crm_cuentas', 'crm_contactos', 'crm_actividades')))
    and (not exists (
      select 1 from pg_trigger g
      where g.tgrelid = t.oid and g.tgname = 'zz_contrato_sellar' and not g.tgisinternal and g.tgenabled <> 'D'
        and g.tgfoid = to_regprocedure('public.contrato_sellar()')
    ) or exists (
      select 1 from pg_trigger o
      where o.tgrelid = t.oid and not o.tgisinternal and (o.tgtype::int & 2) <> 0
        and o.tgname > 'zz_contrato_sellar'::name
    ))
),
-- Moneda como par (PP-DEC-24): cada columna public.importe tiene al lado
-- <columna>_moneda de tipo public.codigo_moneda
importes_sin_moneda as (
  select t.relname || '.' || a.attname as columna
  from tablas t
  join pg_attribute a on a.attrelid = t.oid and not a.attisdropped
  where a.atttypid = to_regtype('public.importe')
    and not exists (
      select 1 from pg_attribute m
      where m.attrelid = t.oid and m.attname = a.attname || '_moneda' and not m.attisdropped
        and m.atttypid = to_regtype('public.codigo_moneda')
    )
),
-- Numeración (09b-numeracion.sql, PP-DEC-25): la API (tampoco la service
-- role) no escribe actual ni periodo ni ejecuta series_siguiente, que es
-- security definer con search_path y lock_timeout, y ninguna secuencia
-- serie_* tiene grants
numeracion as (
  select distinct 'series.' || g.column_name || ' escribible por ' || g.grantee as motivo
  from information_schema.column_privileges g
  where g.table_schema = 'public' and g.table_name = 'series' and g.column_name in ('actual', 'periodo')
    and g.grantee in ('anon', 'authenticated', 'service_role') and g.privilege_type not in ('SELECT', 'REFERENCES')
  union all
  select 'series_siguiente ejecutable por ' || r.rol
  from unnest(array['anon', 'authenticated']) as r(rol)
  where has_function_privilege(r.rol, to_regprocedure('public.series_siguiente(text,date)'), 'execute')
  union all
  select 'series_siguiente sin security definer, search_path o lock_timeout'
  from pg_proc p
  where p.oid = to_regprocedure('public.series_siguiente(text,date)')
    and (not p.prosecdef
         or not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')
         or not ('lock_timeout=2s' = any (coalesce(p.proconfig, '{}'))))
  union all
  select distinct 'secuencia ' || c.relname || ' con grants a la API'
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  cross join lateral aclexplode(c.relacl) x
  where n.nspname = 'public' and c.relkind = 'S' and c.relname like 'serie\_%'
    and (x.grantee = 0 or x.grantee in (select oid from pg_roles where rolname in ('anon', 'authenticated', 'service_role')))
),
-- Máquina de estados (09c-estados.sql, PP-DEC-26): catálogo de solo
-- lectura para la API, aplicar_transicion security invoker con
-- search_path, estados_registrar solo del dueño y cada tabla de
-- estados_entidades con su trigger zy_estados_guardia activo. La lista se
-- lee con query_to_xml y una consulta fija, solo si la tabla existe: una
-- consulta suelta no puede nombrar una tabla que quizá no existe
-- (PP-DEC-16); la consulta no lleva texto de fuera.
maquina_estados as (
  select distinct g.table_name || ' escribible por ' || g.grantee as motivo
  from information_schema.role_table_grants g
  where g.table_schema = 'public' and g.table_name in ('estados_entidades', 'estados', 'estados_transiciones')
    and g.grantee in ('anon', 'authenticated') and g.privilege_type <> 'SELECT'
  union all
  select 'aplicar_transicion es security definer o no tiene search_path'
  from pg_proc p
  where p.oid = to_regprocedure('public.aplicar_transicion(text,uuid,text,text)')
    and (p.prosecdef or not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%'))
  union all
  select 'estados_registrar ejecutable por ' || r.rol
  from unnest(array['anon', 'authenticated', 'service_role']) as r(rol)
  where has_function_privilege(r.rol, to_regprocedure('public.estados_registrar(text,regclass)'), 'execute')
  union all
  select 'zy_estados_guardia ausente o desactivada en ' || x.tabla::text
  from unnest(case when to_regclass('public.estados_entidades') is null then '{}'::xml[]
                   else xpath('/table/row/t/text()', query_to_xml(
                     'select e.tabla::text as t from public.estados_entidades e
                       where not exists (select 1 from pg_catalog.pg_trigger g
                                          where g.tgrelid = e.tabla and g.tgname = ''zy_estados_guardia''
                                            and not g.tgisinternal and g.tgenabled in (''O'', ''A''))',
                     false, false, '')) end) as x(tabla)
),
-- Productos (22-catalogo.sql): solo si está instalado
hay_productos as (
  select to_regclass('public.productos') is not null as existe
),
-- Una consulta fija sobre una tabla del módulo, leída con query_to_xml solo
-- si el módulo está instalado (una consulta suelta no puede nombrarla)
productos_datos as (
  select
    case when not (select existe from hay_productos) then '{}'::text[]
         else array(select x::text from unnest(xpath('/table/row/t/text()', query_to_xml(
           'select l.tabla::oid::text as t from public.productos_lineas l', false, false, ''))) as x) end as lineas,
    case when not (select existe from hay_productos) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.productos_impuestos i where i.predeterminado and i.archivado_en is null',
           false, false, '')))[1]::text::int end as predeterminadas,
    case when not (select existe from hay_productos) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.productos_unidades u where u.clave = ''und'' and u.sistema and u.archivado_en is null',
           false, false, '')))[1]::text::int end as und_sistema,
    case when to_regclass('public.series') is null then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.series s where s.clave = ''producto'' and s.modo = ''con_huecos'' and s.reinicio = ''nunca''',
           false, false, '')))[1]::text::int end as serie,
    case when not (select existe from hay_productos) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.productos p, public.instalacion i
             where i.id = 1 and p.precio_lista_moneda is not null and p.precio_lista_moneda <> i.moneda_base',
           false, false, '')))[1]::text::int end as otra_moneda
),
productos_funciones as (
  select x.firma, p.oid, p.prosecdef, p.proconfig, p.prosrc, l.lanname
  from unnest(array['public.productos_buscar(text,uuid,boolean,text,text,boolean,integer,integer)',
                    'public.productos_importar(jsonb,boolean)', 'public.productos_factor(uuid,text)',
                    'public.productos_puede_leer()', 'public.productos_impuesto_predeterminar(text)']) as x(firma)
  left join pg_proc p on p.oid = to_regprocedure(x.firma)
  left join pg_language l on l.oid = p.prolang
),
-- 19: funciones de la API sin security definer, con search_path y sin anon;
-- productos_aplicar_linea solo del dueño
productos_19 as (
  select f.firma || ' falta' as motivo from productos_funciones f where f.oid is null
  union all
  select f.firma || ' es security definer' from productos_funciones f where f.prosecdef
  union all
  select f.firma || ' sin search_path' from productos_funciones f
  where f.oid is not null and not exists (select 1 from unnest(f.proconfig) c where c like 'search_path=%')
  union all
  select 'productos_factor no es plpgsql' from productos_funciones f
  where f.firma like 'public.productos_factor(%' and f.oid is not null and f.lanname <> 'plpgsql'
  union all
  select 'productos_importar no exige has_perm(''edit_productos'')' from productos_funciones f
  where f.firma like 'public.productos_importar(%' and f.oid is not null and position('has_perm(''edit_productos'')' in f.prosrc) = 0
  union all
  select f.firma || ' ejecutable por anon' from productos_funciones f
  where f.oid is not null and (select hay_anon from roles) and has_function_privilege('anon', f.oid, 'execute')
  union all
  select 'productos_aplicar_linea ejecutable por ' || r.rol
  from unnest(array['anon', 'authenticated', 'service_role']) as r(rol)
  where has_function_privilege(r.rol, to_regprocedure('public.productos_aplicar_linea(regclass,text,boolean)'), 'execute')
),
-- 20: historial y registro de líneas cerrados a la API; triggers de
-- historial y auditoría; las dos definer sin EXECUTE para la API
productos_20 as (
  -- Privilegios de la tabla entera y por columna (column_privileges trae
  -- también los de la tabla), una línea por tabla, privilegio y rol
  select g.table_name || ': ' || lower(g.privilege_type) || ' para ' || g.grantee as motivo
  from (select t.table_name, t.privilege_type, t.grantee from information_schema.role_table_grants t
         where t.table_schema = 'public' and t.table_name in ('productos_cambios', 'productos_lineas')
        union
        select k.table_name, k.privilege_type, k.grantee from information_schema.column_privileges k
         where k.table_schema = 'public' and k.table_name in ('productos_cambios', 'productos_lineas')) g
  where g.grantee in ('anon', 'authenticated')
    and (g.table_name = 'productos_lineas' or g.privilege_type not in ('SELECT', 'REFERENCES', 'TRIGGER'))
  union all
  select 'falta productos_registrar_cambio en ' || t.tabla
  from unnest(array['productos', 'productos_conversiones', 'productos_unidades', 'productos_impuestos', 'productos_categorias']) as t(tabla)
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.' || t.tabla) and g.tgname = 'productos_registrar_cambio'
                      and not g.tgisinternal and g.tgenabled <> 'D')
  union all
  select 'falta auditar_cambio en productos'
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.productos') and g.tgname = 'auditar_cambio' and g.tgenabled <> 'D')
  union all
  select x.firma || ' no es security definer o la ejecuta authenticated'
  from unnest(array['public.productos_preparar()', 'public.productos_registrar_cambio()']) as x(firma)
  left join pg_proc p on p.oid = to_regprocedure(x.firma)
  where p.oid is null or not p.prosecdef or has_function_privilege('authenticated', p.oid, 'execute')
),
-- 21: catálogos con clave inmutable, una predeterminada activa y und del sistema
productos_21 as (
  select 'falta productos_clave_inmutable en ' || t.tabla as motivo
  from unnest(array['productos_unidades', 'productos_impuestos']) as t(tabla)
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.' || t.tabla) and g.tgname = 'productos_clave_inmutable'
                      and not g.tgisinternal and g.tgenabled <> 'D')
  union all
  select 'productos_impuestos_predeterminado falta o no es diferido'
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.productos_impuestos') and g.tgname = 'productos_impuestos_predeterminado'
                      and g.tgconstraint <> 0 and g.tgdeferrable and g.tginitdeferred and g.tgenabled <> 'D')
  union all
  select (select predeterminadas from productos_datos)::text || ' clases predeterminadas activas'
  where (select predeterminadas from productos_datos) is distinct from 1
  union all
  select 'falta und con sistema' where (select und_sistema from productos_datos) is distinct from 1
  union all
  -- column_privileges también trae lo que da un grant de toda la tabla
  select distinct 'productos_unidades.' || g.column_name || ': ' || lower(g.privilege_type) || ' para ' || g.grantee
  from information_schema.column_privileges g
  where g.table_schema = 'public' and g.table_name = 'productos_unidades' and g.column_name in ('sistema', 'codigo_dian')
    and g.grantee in ('anon', 'authenticated') and g.privilege_type not in ('SELECT', 'REFERENCES')
),
-- 22: llaves del catálogo y de las líneas registradas en on delete restrict
productos_22 as (
  select k.conrelid::regclass::text || '.' || k.conname as motivo
  from pg_constraint k
  where k.contype = 'f' and k.confdeltype <> 'r'
    and ((k.conrelid = to_regclass('public.productos')
          and k.confrelid in (to_regclass('public.productos_unidades'), to_regclass('public.productos_impuestos'),
                              to_regclass('public.productos_categorias')))
         or (k.conrelid = to_regclass('public.productos_conversiones') and k.confrelid = to_regclass('public.productos_unidades'))
         or (k.conrelid = to_regclass('public.productos_categorias') and k.confrelid = to_regclass('public.productos_categorias'))
         or (k.conrelid::text = any ((select lineas from productos_datos)::text[])
             and k.confrelid in (to_regclass('public.productos'), to_regclass('public.productos_unidades'),
                                 to_regclass('public.productos_impuestos'))))
),
-- NO_LINEAS (docs/modulos/inventario.md, 2.12): tablas con llave hacia
-- productos(id) que no son líneas. Guardan la cantidad en unidad base y
-- nacen de una línea registrada (inventario_lineas) o de la publicación;
-- no copian nombre ni rechazan un producto archivado (un reverso tiene que
-- poder escribirse). Lista cerrada: esquema.test.ts la compara con la suya.
-- El bloque final de 22-catalogo.sql no la tiene: no se reejecuta tras
-- 24-inventario.sql
no_lineas as (
  select x.tabla from (values ('inventario_lotes'), ('inventario_movimientos'), ('inventario_saldos'),
                              ('inventario_costos'), ('inventario_niveles')) as x(tabla)
),
-- 24: toda tabla con llave hacia productos(id), salvo las conversiones y
-- las de no_lineas, registrada, con productos_linea_preparar activo y con
-- índice sobre producto_id
productos_24 as (
  select r.tabla::regclass::text || case when not r.registrada then ' sin registrar en productos_lineas'
                                         when not r.con_trigger then ' sin productos_linea_preparar'
                                         else ' sin índice sobre producto_id' end as motivo
  from (
    select t.tabla,
           t.tabla::text = any ((select lineas from productos_datos)::text[]) as registrada,
           exists (select 1 from pg_trigger g where g.tgrelid = t.tabla and g.tgname = 'productos_linea_preparar'
                     and not g.tgisinternal and g.tgenabled <> 'D') as con_trigger,
           exists (select 1 from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = i.indkey[0]
                    where i.indrelid = t.tabla and a.attname = 'producto_id') as con_indice
    from (select k.conrelid as tabla from pg_constraint k
          where k.contype = 'f' and k.confrelid = to_regclass('public.productos')
            and k.conrelid is distinct from to_regclass('public.productos_conversiones')
            and not exists (select 1 from no_lineas nl where to_regclass('public.' || nl.tabla) = k.conrelid)
          union
          select l::oid from unnest((select lineas from productos_datos)) as l) t
  ) r
  where not (r.registrada and r.con_trigger and r.con_indice)
),
-- 25: guardas de concurrencia en el código de los triggers
productos_25 as (
  select x.funcion || ' sin ' || x.guarda as motivo
  from (values ('public.productos_categorias_validar()', 'pg_advisory_xact_lock('),
               ('public.productos_conversiones_validar()', 'for share'),
               ('public.productos_linea_preparar()', 'pg_advisory_xact_lock_shared('),
               ('public.productos_preparar()', 'pg_advisory_xact_lock(')) as x(funcion, guarda)
  left join pg_proc p on p.oid = to_regprocedure(x.funcion)
  where p.oid is null or position(x.guarda in p.prosrc) = 0
),
-- Resumen de seguridad (02c-seguridad-resumen.sql): v3, solo de la service
-- role, y su inventario dentro de lo aceptado (los mismos ACEPTADOS de
-- netlify/functions/revision-seguridad.mts). Se ejecuta con query_to_xml
-- solo si la función existe
resumen as (
  select p.oid, position('invoker_ejecutables_anon' in p.prosrc) > 0 as v3
  from pg_proc p
  where p.oid = to_regprocedure('public.seguridad_resumen()')
),
resumen_27 as (
  select 'seguridad_resumen ejecutable por ' || r.rol as motivo
  from unnest(array['anon', 'authenticated']) as r(rol)
  where has_function_privilege(r.rol, to_regprocedure('public.seguridad_resumen()'), 'execute')
  union all
  select x.t::text
  from unnest(case when not coalesce((select v3 from resumen), false) then '{}'::xml[]
                   else xpath('/table/row/t/text()', query_to_xml(
                     'select k.clave || '': '' || x.valor as t
                        from (select public.seguridad_resumen() as j) r
                       cross join unnest(array[''grants_anon'', ''politicas_true'', ''buckets_publicos'',
                                               ''storage_select_anon'', ''invoker_ejecutables_anon'']) as k(clave)
                       cross join lateral jsonb_array_elements_text(r.j -> k.clave) as x(valor)
                       where not (k.clave = ''buckets_publicos'' and x.valor in (''avatares'', ''marca''))',
                     false, false, '')) end) as x(t)
),
-- 28: una homónima fuera de public de una función exenta del freno de la
-- auditoría le quita la exención. La lista se saca del cuerpo vigente de
-- audit_log_freno() (02b-auditoria-freno.sql o la que la redefina; la
-- vigente es la de 02e-auditoria-pila.sql): cada «then '<función>\(». Y
-- el cuerpo vigente exime solo con la línea de marco de la pila (02e), no
-- con la expresión de 02b y 02d, que casa con un comentario sangrado
homonimas_28 as (
  select n.nspname || '.' || p.proname as motivo
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname <> 'public'
    and p.proname in (select m[1]
                        from pg_proc f, regexp_matches(f.prosrc, 'then ''([a-z_]+)\\\(', 'g') as m
                       where f.oid = to_regprocedure('public.audit_log_freno()'))
  union all
  select 'audit_log_freno exime sin la línea real de la pila (falta 02e-auditoria-pila.sql)'
  from pg_proc f
  where f.oid = to_regprocedure('public.audit_log_freno()')
    and (position('v_pila ~ (''\n[^\n\t" ]+ [^\n\t" ]+ (public\.)?'' || v_firma || '' [^\n"]* [0-9]+ '')' in f.prosrc) = 0
         or position('''\n[^\n"]* (public\.)?''' in f.prosrc) > 0)
),
-- 29: fecha de bloqueo (09d-bloqueo.sql): historial que la API solo lee e
-- inserta por columna (authenticated), con RLS y exigir_mfa, su sello y sus
-- dos funciones invoker; bloqueo_exigir volatile con el bloqueo asesor
-- compartido y el sello con el exclusivo y clock_timestamp(). Este archivo
-- es de solo lectura y no nombra los privilegios de escritura: se comparan
-- con los de lectura
hay_bloqueos as (
  select to_regclass('public.bloqueos') is not null as existe
),
bloqueo_29 as (
  select 'bloqueos: ' || lower(g.privilege_type) || ' para ' || g.grantee as motivo
  from information_schema.role_table_grants g
  where g.table_schema = 'public' and g.table_name = 'bloqueos'
    and g.grantee in ('anon', 'authenticated', 'service_role') and g.privilege_type not in ('SELECT', 'REFERENCES', 'TRIGGER')
  union all
  select distinct 'bloqueos.' || k.column_name || ': ' || lower(k.privilege_type) || ' para ' || k.grantee
  from information_schema.column_privileges k
  where k.table_schema = 'public' and k.table_name = 'bloqueos'
    and k.grantee in ('anon', 'service_role') and k.privilege_type not in ('SELECT', 'REFERENCES')
  union all
  -- authenticated escribe por columna una sola clase de privilegio (el alta)
  select 'bloqueos: authenticated escribe por columna con más de un privilegio'
  where (select count(distinct k.privilege_type) from information_schema.column_privileges k
          where k.table_schema = 'public' and k.table_name = 'bloqueos' and k.grantee = 'authenticated'
            and k.privilege_type not in ('SELECT', 'REFERENCES')) > 1
  union all
  select 'bloqueos sin RLS o sin exigir_mfa'
  where (select existe from hay_bloqueos)
    and (not coalesce((select c.relrowsecurity from pg_class c where c.oid = to_regclass('public.bloqueos')), false)
         or not exists (select 1 from pg_policies p
                         where p.schemaname = 'public' and p.tablename = 'bloqueos'
                           and p.policyname = 'exigir_mfa' and p.permissive = 'RESTRICTIVE'))
  union all
  select 'falta bloqueos_sellar o está desactivado'
  where (select existe from hay_bloqueos)
    and not exists (select 1 from pg_trigger g
                     where g.tgrelid = to_regclass('public.bloqueos') and g.tgname = 'bloqueos_sellar'
                       and not g.tgisinternal and g.tgenabled <> 'D')
  union all
  select x.firma || ' falta, es security definer o no tiene search_path'
  from unnest(array['public.bloqueo_fecha(text)', 'public.bloqueo_exigir(date,text)']) as x(firma)
  left join pg_proc p on p.oid = to_regprocedure(x.firma)
  where p.oid is null or p.prosecdef or not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')
  union all
  select 'bloqueo_exigir no es volatile o no toma pg_advisory_xact_lock_shared('
  from pg_proc p
  where p.oid = to_regprocedure('public.bloqueo_exigir(date,text)')
    and (p.provolatile <> 'v' or position('pg_advisory_xact_lock_shared(' in p.prosrc) = 0)
  union all
  select 'bloqueos_sellar no toma pg_advisory_xact_lock( o no sella con clock_timestamp()'
  from pg_proc p
  where p.oid = to_regprocedure('public.bloqueos_sellar()')
    and (position('pg_advisory_xact_lock(' in p.prosrc) = 0 or position('clock_timestamp()' in p.prosrc) = 0)
  union all
  select x.firma || ' ejecutable por anon'
  from unnest(array['public.bloqueo_fecha(text)', 'public.bloqueo_exigir(date,text)']) as x(firma)
  where (select hay_anon from roles) and has_function_privilege('anon', to_regprocedure(x.firma), 'execute')
),
-- Existencias (24-inventario.sql): solo si está instalado. Los datos se
-- leen con query_to_xml y consultas fijas, como los de Productos
hay_inventario as (
  select to_regclass('public.inventario_movimientos') is not null as existe
),
inventario_datos as (
  select
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/t/text()', query_to_xml(
           'select string_agg(s.clave || '':'' || s.categoria || '':'' || s.inicial::text, '','' order by s.clave) as t
              from public.estados s where s.entidad = ''inventario_documento''',
           false, false, '')))[1]::text end as estados,
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/t/text()', query_to_xml(
           'select string_agg(t.desde || ''/'' || t.hacia || '':'' || t.permiso, '','' order by t.desde) as t
              from public.estados_transiciones t where t.entidad = ''inventario_documento''',
           false, false, '')))[1]::text end as transiciones,
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.estados_entidades e
             where e.entidad = ''inventario_documento'' and e.tabla = ''public.inventario_documentos''::regclass',
           false, false, '')))[1]::text::int end as entidad,
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.series s
             where s.clave in (''inventario_entrada'', ''inventario_salida'', ''inventario_traslado'', ''inventario_conteo'')
               and s.modo = ''con_huecos'' and s.reinicio = ''nunca''',
           false, false, '')))[1]::text::int end as series,
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/t/text()', query_to_xml(
           'select string_agg(b.codigo || '':'' || b.tipo || case when b.archivado_en is not null then '':archivada'' else '''' end,
                              '','' order by b.codigo) as t
              from public.inventario_bodegas b where b.sistema or b.tipo <> ''interna''',
           false, false, '')))[1]::text end as virtuales,
    -- 36: saldos contra la suma del libro por clave de bodega interna; full
    -- outer join con coalesce: una clave con fila en un solo lado también
    -- cuenta (el lote nulo se iguala con un uuid fijo: un full join necesita
    -- una igualdad simple)
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n
              from public.inventario_saldos s
              full outer join (
                select x.producto_id, x.bodega_id, x.lote_id, sum(x.q) as q
                  from (select m.producto_id, m.hacia_id as bodega_id, m.lote_id, m.cantidad as q from public.inventario_movimientos m
                        union all
                        select m.producto_id, m.desde_id, m.lote_id, -m.cantidad from public.inventario_movimientos m) x
                  join public.inventario_bodegas b on b.id = x.bodega_id and b.tipo = ''interna''
                 group by x.producto_id, x.bodega_id, x.lote_id) l
                on l.producto_id = s.producto_id and l.bodega_id = s.bodega_id
               and coalesce(l.lote_id, ''00000000-0000-0000-0000-000000000000''::uuid)
                 = coalesce(s.lote_id, ''00000000-0000-0000-0000-000000000000''::uuid)
             where coalesce(s.cantidad, 0) <> coalesce(l.q, 0)',
           false, false, '')))[1]::text::int end as libro,
    -- 37: costos contra la suma de los saldos por producto; con Q = 0, V = 0
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n
              from public.inventario_costos c
              full outer join (select s.producto_id, sum(s.cantidad) as q from public.inventario_saldos s group by s.producto_id) s
                on s.producto_id = c.producto_id
             where coalesce(c.cantidad, 0) <> coalesce(s.q, 0) or (coalesce(c.cantidad, 0) = 0 and coalesce(c.valor, 0) <> 0)',
           false, false, '')))[1]::text::int end as costos,
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select (select count(*) from public.inventario_saldos s where s.cantidad < 0 and s.lote_id is not null)
                 + (select count(*) from (select s.lote_id from public.inventario_saldos s
                                            join public.inventario_lotes l on l.id = s.lote_id
                                            join public.productos p on p.id = l.producto_id and p.seguimiento = ''serie''
                                           group by s.lote_id having sum(s.cantidad) not in (0, 1)) x) as n',
           false, false, '')))[1]::text::int end as negativas_lote,
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.inventario_saldos s where s.cantidad < 0 and s.lote_id is null',
           false, false, '')))[1]::text::int end as negativas,
    -- 39: la fecha de bloqueo vigente en el created_at de cada movimiento
    case when not (select existe from hay_inventario) or not (select existe from hay_bloqueos) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.inventario_movimientos m
             where m.fecha <= (select b.fecha from public.bloqueos b
                                where b.ambito = ''global'' and b.created_at < m.created_at
                                order by b.created_at desc, b.id desc limit 1)',
           false, false, '')))[1]::text::int end as cerrados,
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.inventario_costos c, public.instalacion i
             where i.id = 1 and c.valor_moneda <> i.moneda_base',
           false, false, '')))[1]::text::int end as otra_moneda,
    case when not (select existe from hay_inventario) then null
         else (xpath('/table/row/t/text()', query_to_xml(
           'select string_agg(y.x, '', '' order by y.x) as t
              from (select distinct ''producto '' || p.codigo as x
                      from public.inventario_saldos s join public.productos p on p.id = s.producto_id
                     where s.cantidad <> 0 and p.archivado_en is not null
                    union
                    select distinct ''bodega '' || b.codigo
                      from public.inventario_saldos s join public.inventario_bodegas b on b.id = s.bodega_id
                     where s.cantidad <> 0 and b.archivado_en is not null) y',
           false, false, '')))[1]::text end as archivados
),
-- 30: las únicas definer inventario_% son las tres previstas, todas con
-- search_path y sin anon; inventario_aplicar y los triggers solo del
-- dueño; series_siguiente sin authenticated; publicar y anular comprueban
-- permiso, segundo factor y módulo; inventario_aplicar exige la fecha de
-- bloqueo
inventario_30 as (
  select 'security definer inventario_%: ' || coalesce(d.lista, 'ninguna') as motivo
  from (select string_agg(p.proname, ', ' order by p.proname) as lista
          from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname like 'inventario\_%' and p.prosecdef) d
  where d.lista is distinct from 'inventario_anular, inventario_producto_validar, inventario_publicar'
  union all
  select p.oid::regprocedure::text || ' sin search_path'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'inventario\_%'
    and not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')
  union all
  select p.oid::regprocedure::text || ' ejecutable por anon'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'inventario\_%'
    and (select hay_anon from roles) and has_function_privilege('anon', p.oid, 'execute')
  union all
  select x.firma || ' ejecutable por ' || r.rol
  from unnest(array['public.inventario_aplicar(uuid,boolean,text)', 'public.inventario_bodegas_validar()',
                    'public.inventario_documentos_validar()', 'public.inventario_linea_validar()',
                    'public.inventario_linea_costo_validar()', 'public.inventario_niveles_validar()',
                    'public.inventario_libro_inmutable()', 'public.inventario_producto_validar()',
                    'public.inventario_externa_guardia()', 'public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)',
                    'public.inventario_anular_externa(text,uuid,text)']) as x(firma)
  cross join unnest(array['authenticated', 'service_role']) as r(rol)
  where has_function_privilege(r.rol, to_regprocedure(x.firma), 'execute')
  union all
  select 'series_siguiente ejecutable por authenticated'
  where has_function_privilege('authenticated', to_regprocedure('public.series_siguiente(text,date)'), 'execute')
  union all
  select x.firma || ' no nombra ' || g.guarda
  from unnest(array['public.inventario_publicar(uuid)', 'public.inventario_anular(uuid,text)']) as x(firma)
  cross join unnest(array['has_perm(''publicar_inventario'')', 'mfa_ok()', 'has_modulo(''inventario'')']) as g(guarda)
  left join pg_proc p on p.oid = to_regprocedure(x.firma)
  where p.oid is null or position(g.guarda in p.prosrc) = 0
  union all
  select 'inventario_aplicar no nombra bloqueo_exigir('
  from pg_proc p
  where p.oid = to_regprocedure('public.inventario_aplicar(uuid,boolean,text)') and position('bloqueo_exigir(' in p.prosrc) = 0
),
-- 31: libro, valor, saldos y costos sin escritura para la API (tampoco la
-- service role); de los lotes solo se escribe el vencimiento; el estado, el
-- número, el origen y lo de publicar y anular no los escribe la API, y el
-- tipo solo al crear; libro inmutable. Como en la 29, los privilegios de
-- escritura se reconocen por no ser de lectura
inventario_31 as (
  select g.table_name || ': ' || lower(g.privilege_type) || ' para ' || g.grantee as motivo
  from (select t.table_name, t.privilege_type, t.grantee from information_schema.role_table_grants t
         where t.table_schema = 'public'
           and t.table_name in ('inventario_movimientos', 'inventario_movimientos_valor', 'inventario_saldos',
                                'inventario_costos', 'inventario_lotes')
        union
        select k.table_name, k.privilege_type, k.grantee from information_schema.column_privileges k
         where k.table_schema = 'public'
           and k.table_name in ('inventario_movimientos', 'inventario_movimientos_valor', 'inventario_saldos', 'inventario_costos')) g
  where g.grantee in ('anon', 'authenticated', 'service_role')
    and g.privilege_type not in ('SELECT', 'REFERENCES', 'TRIGGER')
  union all
  select distinct 'inventario_lotes.' || k.column_name || ': ' || lower(k.privilege_type) || ' para ' || k.grantee
  from information_schema.column_privileges k
  where k.table_schema = 'public' and k.table_name = 'inventario_lotes'
    and k.grantee in ('anon', 'authenticated', 'service_role') and k.privilege_type not in ('SELECT', 'REFERENCES')
    and not (k.grantee = 'authenticated' and k.column_name = 'vencimiento')
  union all
  select distinct 'inventario_documentos.' || k.column_name || ': ' || lower(k.privilege_type) || ' para ' || k.grantee
  from information_schema.column_privileges k
  where k.table_schema = 'public' and k.table_name = 'inventario_documentos'
    and k.grantee in ('anon', 'authenticated') and k.privilege_type not in ('SELECT', 'REFERENCES')
    and k.column_name in ('estado', 'numero', 'origen', 'origen_id', 'publicado_en', 'publicado_por',
                          'anulado_en', 'anulado_por', 'anulacion_motivo')
  union all
  -- tipo: authenticated lo escribe al crear y con nada más
  select 'inventario_documentos.tipo: authenticated lo escribe con más de un privilegio'
  where (select count(distinct k.privilege_type) from information_schema.column_privileges k
          where k.table_schema = 'public' and k.table_name = 'inventario_documentos' and k.column_name = 'tipo'
            and k.grantee = 'authenticated' and k.privilege_type not in ('SELECT', 'REFERENCES')) > 1
  union all
  select 'falta o está desactivado inventario_libro_inmutable en ' || t.tabla
  from unnest(array['inventario_movimientos', 'inventario_movimientos_valor']) as t(tabla)
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.' || t.tabla) and g.tgname = 'inventario_libro_inmutable'
                      and not g.tgisinternal and g.tgenabled <> 'D')
),
-- 32: el costo solo con ver_costos: una sola política permisiva de lectura
-- en cada tabla de costo, y nombra has_perm('ver_costos')
inventario_32 as (
  select t.tabla || ' sin la lectura limitada a ver_costos' as motivo
  from unnest(array['inventario_costos', 'inventario_movimientos_valor', 'inventario_lineas_costos']) as t(tabla)
  where (select count(*) from pg_policies p
          where p.schemaname = 'public' and p.tablename = t.tabla and p.permissive = 'PERMISSIVE' and p.cmd in ('SELECT', 'ALL')) <> 1
     or not exists (select 1 from pg_policies p
                     where p.schemaname = 'public' and p.tablename = t.tabla and p.permissive = 'PERMISSIVE' and p.cmd = 'SELECT'
                       and position('has_perm(''ver_costos''' in p.qual) > 0)
),
-- 33: llaves de Existencias en on delete restrict, salvo las dos cascadas
-- documentadas (líneas de un documento, costo de una línea)
inventario_33 as (
  select k.conrelid::regclass::text || '.' || k.conname as motivo
  from pg_constraint k
  join pg_class c on c.oid = k.conrelid
  join pg_namespace n on n.oid = c.relnamespace
  where k.contype = 'f' and n.nspname = 'public' and c.relname like 'inventario\_%'
    and k.confrelid in (to_regclass('public.productos'), to_regclass('public.inventario_bodegas'), to_regclass('public.inventario_lotes'),
                        to_regclass('public.inventario_documentos'), to_regclass('public.inventario_lineas'),
                        to_regclass('public.inventario_movimientos'))
    and k.confdeltype::text <> case when k.conname in ('inventario_lineas_documento_id_fkey', 'inventario_lineas_costos_linea_id_fkey')
                                    then 'c' else 'r' end
),
-- 34: la entidad, sus tres estados con categoría, sus dos transiciones con
-- publicar_inventario, su guarda y las cuatro series con huecos
inventario_34 as (
  select 'la entidad inventario_documento no apunta a inventario_documentos' as motivo
  where (select entidad from inventario_datos) is distinct from 1
  union all
  select 'estados: ' || coalesce((select estados from inventario_datos), 'ninguno')
  where (select estados from inventario_datos) is distinct from 'anulado:anulado:false,borrador:borrador:true,publicado:hecho:false'
  union all
  select 'transiciones: ' || coalesce((select transiciones from inventario_datos), 'ninguna')
  where (select transiciones from inventario_datos)
        is distinct from 'borrador/publicado:publicar_inventario,publicado/anulado:publicar_inventario'
  union all
  select 'falta zy_estados_guardia en inventario_documentos'
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.inventario_documentos') and g.tgname = 'zy_estados_guardia'
                      and not g.tgisinternal and g.tgenabled <> 'D')
  union all
  select (select series from inventario_datos)::text || ' de 4 series inventario_* con huecos y sin reinicio'
  where (select series from inventario_datos) is distinct from 4
),
-- 40: guardas de concurrencia en el código, porque una carrera no se
-- provoca en una sola sesión. Los textos con «for» y el bloqueo exclusivo
-- se arman por partes: este archivo de solo lectura no lleva las palabras
-- de escritura (aplicar.test.mjs)
inventario_40 as (
  select 'inventario_aplicar sin ' || x.guarda as motivo
  from unnest(array['order by c.producto_id for ' || 'up' || 'date', 'order by l.orden, l.id for ' || 'up' || 'date',
                    'lock_not_available or deadlock_detected']) as x(guarda)
  left join pg_proc p on p.oid = to_regprocedure('public.inventario_aplicar(uuid,boolean,text)')
  where p.oid is null or position(x.guarda in p.prosrc) = 0
  union all
  select 'inventario_aplicar sin for share sobre productos y bodegas'
  from pg_proc p
  where p.oid = to_regprocedure('public.inventario_aplicar(uuid,boolean,text)')
    and (char_length(p.prosrc) - char_length(replace(p.prosrc, 'for share', ''))) / char_length('for share') < 2
  union all
  select 'inventario_linea_validar no lee el documento for share'
  where not exists (select 1 from pg_proc p
                    where p.oid = to_regprocedure('public.inventario_linea_validar()') and position('for share' in p.prosrc) > 0)
),
-- Terceros (25-terceros.sql): solo si está instalado. Los datos se leen con
-- query_to_xml y consultas fijas, como los de Existencias; solo salen
-- números y oid, que query_to_xml no escapa
hay_terceros as (
  select to_regclass('public.terceros') is not null as existe
),
terceros_datos as (
  select
    case when not (select existe from hay_terceros) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n from public.terceros t
             where t.tipo_documento = ''nit'' and t.digito_verificacion is distinct from public.terceros_dv(t.numero_documento)',
           false, false, '')))[1]::text::int end as dv_malos,
    case when not (select existe from hay_terceros) then null
         else (xpath('/table/row/n/text()', query_to_xml(
           'select count(*) as n
              from (select t.numero_documento from public.terceros t
                     group by t.numero_documento having count(distinct t.tipo_documento) > 1) x',
           false, false, '')))[1]::text::int end as mismo_numero,
    case when to_regclass('public.estados_entidades') is null then '{}'::text[]
         else array(select x::text from unnest(xpath('/table/row/t/text()', query_to_xml(
           'select e.tabla::oid::text as t from public.estados_entidades e', false, false, ''))) as x) end as con_estados
),
-- 43: la única definer terceros_% es terceros_registrar_cambio; las de la
-- API existen, invoker con search_path; las dos de identificación
-- inmutables; ninguna con PUBLIC en su proacl ni ejecutable por anon; cada
-- una ejecutable exactamente por quien debe (docs/modulos/terceros.md, 4.1);
-- audit_log_freno exime a la importación y la exportación
terceros_api as (
  select x.firma from unnest(array['public.terceros_buscar(text,text,text,text,boolean,integer,integer)',
                                   'public.terceros_importar(jsonb,boolean)', 'public.terceros_exportar(text,text,text,boolean)',
                                   'public.terceros_puede_leer()', 'public.terceros_dv(text)',
                                   'public.terceros_normalizar_numero(text,text)']) as x(firma)
),
terceros_43 as (
  select 'security definer terceros_%: ' || coalesce(d.lista, 'ninguna') as motivo
  from (select string_agg(p.proname, ', ' order by p.proname) as lista
          from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname like 'terceros\_%' and p.prosecdef) d
  where d.lista is distinct from 'terceros_registrar_cambio'
  union all
  select a.firma || ' falta' from terceros_api a where to_regprocedure(a.firma) is null
  union all
  select p.oid::regprocedure::text || ' sin search_path'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'terceros\_%'
    and not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')
  union all
  select x.firma || ' no es immutable'
  from unnest(array['public.terceros_dv(text)', 'public.terceros_normalizar_numero(text,text)']) as x(firma)
  join pg_proc p on p.oid = to_regprocedure(x.firma)
  where p.provolatile <> 'i'
  union all
  select 'terceros_importar no nombra has_perm(''edit_terceros'')'
  from pg_proc p
  where p.oid = to_regprocedure('public.terceros_importar(jsonb,boolean)') and position('has_perm(''edit_terceros'')' in p.prosrc) = 0
  union all
  select p.oid::regprocedure::text || ' ejecutable por PUBLIC'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'terceros\_%'
    and exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                where x.grantee = 0 and x.privilege_type = 'EXECUTE')
  union all
  select p.oid::regprocedure::text || ' ejecutable por anon'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'terceros\_%'
    and (select hay_anon from roles) and has_function_privilege('anon', p.oid, 'execute')
  union all
  select a.firma || ' no la ejecuta authenticated'
  from terceros_api a
  where to_regprocedure(a.firma) is not null and not has_function_privilege('authenticated', to_regprocedure(a.firma), 'execute')
  union all
  select x.firma || ' no la ejecuta service_role'
  from unnest(array['public.terceros_dv(text)', 'public.terceros_normalizar_numero(text,text)']) as x(firma)
  where to_regprocedure(x.firma) is not null and not has_function_privilege('service_role', to_regprocedure(x.firma), 'execute')
  union all
  select x.firma || ' ejecutable por ' || r.rol
  from unnest(array['public.terceros_aplicar_referencia(regclass,text,boolean)', 'public.terceros_rol_asegurar(uuid,text)',
                    'public.terceros_puente_crm()', 'public.terceros_preparar()', 'public.terceros_contacto_preparar()',
                    'public.terceros_registrar_cambio()', 'public.terceros_referencia_preparar()',
                    'public.terceros_vinculo_validar()']) as x(firma)
  cross join unnest(array['authenticated', 'service_role']) as r(rol)
  where to_regprocedure(x.firma) is not null and has_function_privilege(r.rol, to_regprocedure(x.firma), 'execute')
  union all
  select 'audit_log_freno no exime ' || x.f
  from unnest(array['terceros_importar\(jsonb,boolean\)', 'terceros_exportar\(text,text,text,boolean\)']) as x(f)
  where position(x.f in coalesce((select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.audit_log_freno()')), '')) = 0
),
-- 44: historial que la API solo lee (los privilegios de escritura se
-- reconocen por no ser de lectura, como en la 29), su lectura de las filas
-- del vínculo exige ver el CRM, y sus triggers y el de la auditoría
terceros_44 as (
  select g.table_name || ': ' || lower(g.privilege_type) || ' para ' || g.grantee as motivo
  from (select t.table_name, t.privilege_type, t.grantee from information_schema.role_table_grants t
         where t.table_schema = 'public' and t.table_name = 'terceros_cambios'
        union
        select k.table_name, k.privilege_type, k.grantee from information_schema.column_privileges k
         where k.table_schema = 'public' and k.table_name = 'terceros_cambios') g
  where g.grantee in ('anon', 'authenticated') and g.privilege_type not in ('SELECT', 'REFERENCES', 'TRIGGER')
  union all
  select 'la lectura de terceros_cambios no exige puede_ver_app(''crm'') en las filas del vínculo'
  where not exists (select 1 from pg_policies p
                    where p.schemaname = 'public' and p.tablename = 'terceros_cambios' and p.permissive = 'PERMISSIVE'
                      and p.cmd = 'SELECT' and position('puede_ver_app(''crm''' in p.qual) > 0)
  union all
  select 'falta o está desactivado terceros_registrar_cambio en ' || t.tabla
  from unnest(array['terceros', 'terceros_roles', 'terceros_contactos', 'terceros_cuentas_crm']) as t(tabla)
  where (t.tabla <> 'terceros_cuentas_crm' or to_regclass('public.terceros_cuentas_crm') is not null)
    and not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.' || t.tabla) and g.tgname = 'terceros_registrar_cambio'
                      and not g.tgisinternal and g.tgenabled <> 'D')
  union all
  select 'falta auditar_cambio en terceros'
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.terceros') and g.tgname = 'auditar_cambio' and g.tgenabled <> 'D')
),
-- 45: documento único por tipo y número sin condición, los cuatro checks de
-- la identificación y ningún NIT con un DV que no cuadra
terceros_45 as (
  select 'falta el índice único terceros_documento_unico o tiene condición' as motivo
  where not exists (select 1 from pg_index i
                    where i.indexrelid = to_regclass('public.terceros_documento_unico') and i.indisunique
                      and i.indpred is null and i.indnkeyatts = 2)
  union all
  select 'falta ' || x.k
  from unnest(array['terceros_dv_check', 'terceros_numero_check', 'terceros_tipo_naturaleza_check', 'terceros_nombre_check']) as x(k)
  where not exists (select 1 from pg_constraint k
                    where k.conrelid = to_regclass('public.terceros') and k.conname = x.k and k.contype = 'c' and k.convalidated)
  union all
  select (select dv_malos from terceros_datos)::text || ' NIT con un DV que no es terceros_dv(numero_documento)'
  where coalesce((select dv_malos from terceros_datos), 0) > 0
),
-- 46: exportación con su permiso, la auditoría y el tope, invoker y un solo jsonb
terceros_46 as (
  select 'terceros_exportar falta, es security definer, no tiene search_path o no devuelve un solo jsonb' as motivo
  where not exists (select 1 from pg_proc p
                    where p.oid = to_regprocedure('public.terceros_exportar(text,text,text,boolean)')
                      and not p.prosecdef and not p.proretset and p.prorettype = 'jsonb'::regtype
                      and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%'))
  union all
  select 'terceros_exportar no nombra ' || g.guarda
  from unnest(array['has_perm(''exportar_terceros'')', 'audit_log', '10000']) as g(guarda)
  join pg_proc p on p.oid = to_regprocedure('public.terceros_exportar(text,text,text,boolean)')
  where position(g.guarda in p.prosrc) = 0
),
-- 47: toda tabla con llave hacia terceros(id), salvo roles, contactos y el
-- vínculo con el CRM, con terceros_referencia_preparar activo, índice sobre
-- tercero_id, la llave en restrict, las cuatro copias y, si el tercero es
-- opcional, el check de copias. Las que no están en estados_entidades van
-- en AVISO: su módulo cierra la copia fuera de borrador
terceros_referencias as (
  select k.conrelid as tabla, k.confdeltype,
         exists (select 1 from pg_trigger g where g.tgrelid = k.conrelid and g.tgname = 'terceros_referencia_preparar'
                   and not g.tgisinternal and g.tgenabled <> 'D') as con_trigger,
         exists (select 1 from pg_index i join pg_attribute a on a.attrelid = i.indrelid and a.attnum = i.indkey[0]
                  where i.indrelid = k.conrelid and a.attname = 'tercero_id') as con_indice,
         (select count(*) from pg_attribute a
           where a.attrelid = k.conrelid and not a.attisdropped
             and a.attname in ('tercero_nombre', 'tercero_tipo_documento', 'tercero_numero_documento', 'tercero_dv')) as copias,
         exists (select 1 from pg_attribute a
                  where a.attrelid = k.conrelid and a.attname = 'tercero_id' and not a.attisdropped and not a.attnotnull) as opcional,
         exists (select 1 from pg_constraint c join pg_class t on t.oid = c.conrelid
                  where c.conrelid = k.conrelid and c.contype = 'c' and c.conname = t.relname || '_tercero_copia_check') as con_check,
         k.conrelid::oid::text = any ((select con_estados from terceros_datos)::text[]) as con_estados
  from pg_constraint k
  where k.contype = 'f' and k.confrelid = to_regclass('public.terceros')
    and k.conrelid is distinct from to_regclass('public.terceros_roles')
    and k.conrelid is distinct from to_regclass('public.terceros_contactos')
    and k.conrelid is distinct from to_regclass('public.terceros_cuentas_crm')
),
terceros_47 as (
  select r.tabla::regclass::text || case when r.confdeltype <> 'r' then ' con la llave a terceros sin restrict'
                                         when not r.con_trigger then ' sin terceros_referencia_preparar'
                                         when not r.con_indice then ' sin índice sobre tercero_id'
                                         when r.copias <> 4 then ' sin las cuatro columnas de copia'
                                         else ' opcional sin su check de copias' end as motivo
  from terceros_referencias r
  where r.confdeltype <> 'r' or not r.con_trigger or not r.con_indice or r.copias <> 4 or (r.opcional and not r.con_check)
),
-- Compras (29-compras.sql): solo si está instalado; la 58 además con
-- Existencias (24-inventario.sql). Los datos se leen con query_to_xml y una
-- consulta fija por comprobación, con una columna por dato. query_to_xml
-- escapa < > y &: el texto que sale de ahí se desescapa antes de mostrarse
-- (el punto y coma de cada entidad va como chr(59): el archivo es una sola
-- sentencia)
hay_compras as (
  select to_regclass('public.compras_ordenes') is not null as existe,
         to_regclass('public.compras_ordenes') is not null and to_regclass('public.inventario_documentos') is not null
           and to_regclass('public.modulos_instalacion') is not null as con_inventario
),
compras_xml as (
  select
    case when (select existe from hay_compras) then query_to_xml(
      'select (select string_agg(s.clave || '':'' || s.categoria || '':'' || s.inicial::text, '','' order by s.clave)
                 from public.estados s where s.entidad = ''compras_orden'') as eo,
              (select string_agg(t.desde || ''/'' || t.hacia || '':'' || t.permiso, '','' order by t.desde, t.hacia)
                 from public.estados_transiciones t where t.entidad = ''compras_orden'') as tro,
              (select string_agg(s.clave || '':'' || s.categoria || '':'' || s.inicial::text, '','' order by s.clave)
                 from public.estados s where s.entidad = ''compras_recepcion'') as er,
              (select string_agg(t.desde || ''/'' || t.hacia || '':'' || t.permiso, '','' order by t.desde, t.hacia)
                 from public.estados_transiciones t where t.entidad = ''compras_recepcion'') as trr,
              (select count(*) from public.estados_entidades e
                where (e.entidad = ''compras_orden'' and e.tabla = ''public.compras_ordenes''::regclass)
                   or (e.entidad = ''compras_recepcion'' and e.tabla = ''public.compras_recepciones''::regclass)) as ent,
              (select count(*) from public.series s
                where s.clave in (''compras_orden'', ''compras_recepcion'') and s.modo = ''con_huecos'' and s.reinicio = ''nunca'') as ser',
      false, false, '') end as x52,
    -- 54: lo recibido de cada línea contra la suma de las recepciones
    -- publicadas; full outer join con coalesce
    case when (select existe from hay_compras) then query_to_xml(
      'select count(*) as n
         from public.compras_ordenes_lineas l
         full outer join (select rl.orden_linea_id, sum(rl.cantidad_base) as q
                            from public.compras_recepciones_lineas rl
                            join public.compras_recepciones r on r.id = rl.recepcion_id and r.estado = ''publicada''
                           group by rl.orden_linea_id) x on x.orden_linea_id = l.id
        where coalesce(l.cantidad_recibida_base, 0) <> coalesce(x.q, 0)',
      false, false, '') end as x54,
    case when (select existe from hay_compras) then query_to_xml(
      'select (select count(*) from public.compras_ordenes_lineas l where l.cantidad_recibida_base > l.cantidad_base) as a,
              (select count(*) from public.compras_ordenes o
                where o.estado in (''borrador'', ''por_aprobar'', ''aprobada'', ''anulada'')
                  and exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = o.id and l.cantidad_recibida_base > 0)) as b,
              (select count(*) from public.compras_ordenes o
                where o.estado = ''recibida''
                  and exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = o.id and l.cantidad_recibida_base < l.cantidad_base)) as c,
              (select count(*) from public.compras_ordenes o
                where o.estado = ''recibida_parcial''
                  and (not exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = o.id and l.cantidad_recibida_base > 0)
                       or not exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = o.id and l.cantidad_recibida_base < l.cantidad_base))) as d,
              (select count(*) from public.compras_recepciones r join public.compras_ordenes o on o.id = r.orden_id
                where r.estado = ''publicada'' and o.estado in (''borrador'', ''por_aprobar'')) as e',
      false, false, '') end as x55,
    case when (select existe from hay_compras) then query_to_xml(
      'select (select count(*) from public.compras_ordenes o
                where o.estado = ''borrador''
                  and (o.total is not null or exists (select 1 from public.compras_ordenes_impuestos k where k.orden_id = o.id))) as a,
              (select count(*) from public.compras_ordenes o where o.estado <> ''borrador'' and o.total is null) as b,
              (select string_agg(coalesce(o.numero, o.id::text), '', '' order by o.numero)
                 from public.compras_ordenes o
                where o.estado <> ''borrador''
                  and o.subtotal is distinct from (select coalesce(sum(l.subtotal), 0) from public.compras_ordenes_lineas l where l.orden_id = o.id)) as c,
              (select count(distinct coalesce(t.orden_id, d.orden_id))
                 from (select k.orden_id, k.impuesto, k.porcentaje, k.base, k.valor from public.compras_ordenes_impuestos k) t
                 full outer join (select o.id as orden_id, g.impuesto, g.porcentaje, g.base, g.valor
                                    from public.compras_ordenes o cross join lateral public.compras_orden_desglose(o.id) g
                                   where o.estado <> ''borrador'') d
                   on d.orden_id = t.orden_id and d.impuesto = t.impuesto and d.porcentaje = t.porcentaje
                where t.base is distinct from d.base or t.valor is distinct from d.valor) as d,
              (select string_agg(coalesce(o.numero, o.id::text), '', '' order by o.numero)
                 from public.compras_ordenes o
                where o.estado <> ''borrador''
                  and o.impuestos is distinct from (select coalesce(sum(k.valor), 0) from public.compras_ordenes_impuestos k where k.orden_id = o.id)) as e,
              (select string_agg(coalesce(o.numero, o.id::text), '', '' order by o.numero)
                 from public.compras_ordenes o
                where o.estado <> ''borrador'' and o.total is distinct from o.subtotal + o.impuestos) as f',
      false, false, '') end as x56,
    -- 57: una anulada sin aprobar (venía de por aprobar) no tiene aprobación
    case when (select existe from hay_compras) then query_to_xml(
      'select (select count(*) from public.compras_ordenes o
                where o.estado not in (''borrador'', ''por_aprobar'') and not (o.estado = ''anulada'' and o.aprobada_en is null)
                  and o.umbral_aprobacion is not null and o.total > o.umbral_aprobacion
                  and o.aprobacion is distinct from ''aprobador'' and o.aprobacion is distinct from ''autoaprobada'') as a,
              (select count(*) from public.compras_ordenes o
                where o.estado <> ''borrador''
                  and (o.autores is null
                       or (o.created_by is not null and not (o.created_by = any (o.autores)))
                       or (o.emitida_por is not null and not (o.emitida_por = any (o.autores))))) as b,
              (select count(*) from public.compras_ordenes o
                where o.aprobacion = ''aprobador'' and o.aprobada_por = any (coalesce(o.autores, ''{}''))) as c,
              (select count(*) from public.compras_ordenes o
                where o.aprobacion = ''autoaprobada'' and not (o.aprobada_por = any (coalesce(o.autores, ''{}'')))) as d,
              (select count(*) from public.compras_ordenes o where o.aprobacion = ''autoaprobada'') as e',
      false, false, '') end as x57,
    -- 58: activos, recepciones que movieron existencias y su entrada
    case when (select con_inventario from hay_compras) then query_to_xml(
      'select (select count(*) from public.modulos_instalacion m where m.slug in (''compras'', ''inventario'') and m.activo) as act,
              (select count(*) from public.compras_recepciones r where r.mueve_existencias) as mueve,
              (select count(*) from public.compras_recepciones r
                where r.estado = ''publicada'' and r.mueve_existencias
                  and not exists (select 1 from public.modulos_instalacion m where m.slug = ''inventario'' and m.activo)) as inactivo,
              (select count(*) from public.compras_recepciones r
                 left join public.inventario_documentos d on d.id = r.entrada_id
                where r.mueve_existencias
                  and (d.id is null or d.origen <> ''compras'' or d.origen_id is distinct from r.id
                       or (r.estado = ''publicada'') <> (d.estado = ''publicado'') or (r.estado = ''anulada'') <> (d.estado = ''anulado''))) as entrada,
              (select count(*)
                 from (select r.id, rl.producto_id, sum(rl.cantidad_base) as q
                         from public.compras_recepciones r
                         join public.compras_recepciones_lineas rl on rl.recepcion_id = r.id
                         join public.productos p on p.id = rl.producto_id and p.tipo = ''bien''
                        where r.mueve_existencias group by r.id, rl.producto_id) a
                 full outer join (select r.id, l.producto_id, sum(l.cantidad_base) as q
                                    from public.compras_recepciones r
                                    join public.inventario_lineas l on l.documento_id = r.entrada_id
                                   where r.mueve_existencias group by r.id, l.producto_id) b
                   on b.id = a.id and b.producto_id = a.producto_id
                where coalesce(a.q, 0) <> coalesce(b.q, 0)) as suma',
      false, false, '') end as x58,
    case when (select existe from hay_compras) then query_to_xml(
      'select (select count(*) from public.compras_ordenes o, public.instalacion i
                where i.id = 1 and (o.total_moneda <> i.moneda_base or o.umbral_aprobacion_moneda <> i.moneda_base))
            + (select count(*) from public.compras_ordenes_lineas l, public.instalacion i
                where i.id = 1 and (l.precio_unitario_moneda <> i.moneda_base or l.subtotal_moneda <> i.moneda_base))
            + (select count(*) from public.compras_ordenes_impuestos k, public.instalacion i
                where i.id = 1 and (k.base_moneda <> i.moneda_base or k.valor_moneda <> i.moneda_base)) as n',
      false, false, '') end as x60
),
compras_datos as (
  select
    (xpath('/table/row/eo/text()', x.x52))[1]::text as estados_orden,
    (xpath('/table/row/tro/text()', x.x52))[1]::text as transiciones_orden,
    (xpath('/table/row/er/text()', x.x52))[1]::text as estados_recepcion,
    (xpath('/table/row/trr/text()', x.x52))[1]::text as transiciones_recepcion,
    (xpath('/table/row/ent/text()', x.x52))[1]::text::int as entidades,
    (xpath('/table/row/ser/text()', x.x52))[1]::text::int as series,
    (xpath('/table/row/n/text()', x.x54))[1]::text::int as recibido,
    (xpath('/table/row/a/text()', x.x55))[1]::text::int as e55_sobre,
    (xpath('/table/row/b/text()', x.x55))[1]::text::int as e55_sin_recibir,
    (xpath('/table/row/c/text()', x.x55))[1]::text::int as e55_recibida,
    (xpath('/table/row/d/text()', x.x55))[1]::text::int as e55_parcial,
    (xpath('/table/row/e/text()', x.x55))[1]::text::int as e55_recepcion,
    (xpath('/table/row/a/text()', x.x56))[1]::text::int as t56_borrador,
    (xpath('/table/row/b/text()', x.x56))[1]::text::int as t56_sin_totales,
    replace(replace(replace((xpath('/table/row/c/text()', x.x56))[1]::text, '&lt' || chr(59), '<'), '&gt' || chr(59), '>'), '&amp' || chr(59), '&') as t56_subtotal,
    (xpath('/table/row/d/text()', x.x56))[1]::text::int as t56_desglose,
    replace(replace(replace((xpath('/table/row/e/text()', x.x56))[1]::text, '&lt' || chr(59), '<'), '&gt' || chr(59), '>'), '&amp' || chr(59), '&') as t56_impuestos,
    replace(replace(replace((xpath('/table/row/f/text()', x.x56))[1]::text, '&lt' || chr(59), '<'), '&gt' || chr(59), '>'), '&amp' || chr(59), '&') as t56_total,
    (xpath('/table/row/a/text()', x.x57))[1]::text::int as a57_sin_aprobacion,
    (xpath('/table/row/b/text()', x.x57))[1]::text::int as a57_autores,
    (xpath('/table/row/c/text()', x.x57))[1]::text::int as a57_aprobador,
    (xpath('/table/row/d/text()', x.x57))[1]::text::int as a57_autoaprobada,
    (xpath('/table/row/e/text()', x.x57))[1]::text::int as a57_autoaprobadas,
    (xpath('/table/row/act/text()', x.x58))[1]::text::int as p58_activos,
    (xpath('/table/row/mueve/text()', x.x58))[1]::text::int as p58_mueve,
    (xpath('/table/row/inactivo/text()', x.x58))[1]::text::int as p58_inactivo,
    (xpath('/table/row/entrada/text()', x.x58))[1]::text::int as p58_entrada,
    (xpath('/table/row/suma/text()', x.x58))[1]::text::int as p58_suma,
    (xpath('/table/row/n/text()', x.x60))[1]::text::int as otra_moneda
  from compras_xml x
),
-- 50: las únicas definer compras_% son las dos de la API, todas con
-- search_path y sin PUBLIC ni anon; compras_aprobadores, los triggers y la
-- guarda del puente solo del dueño; las dos definer con sus comprobaciones
compras_50 as (
  select 'security definer compras_%: ' || coalesce(d.lista, 'ninguna') as motivo
  from (select string_agg(p.proname, ', ' order by p.proname) as lista
          from pg_proc p join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname like 'compras\_%' and p.prosecdef) d
  where d.lista is distinct from 'compras_orden_cambiar, compras_recepcion_cambiar'
  union all
  select p.oid::regprocedure::text || ' sin search_path'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'compras\_%'
    and not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')
  union all
  select p.oid::regprocedure::text || ' ejecutable por PUBLIC'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'compras\_%'
    and exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                where x.grantee = 0 and x.privilege_type = 'EXECUTE')
  union all
  select p.oid::regprocedure::text || ' ejecutable por anon'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'compras\_%'
    and (select hay_anon from roles) and has_function_privilege('anon', p.oid, 'execute')
  union all
  select x.firma || ' ejecutable por ' || r.rol
  from unnest(array['public.compras_aprobadores(uuid[])', 'public.compras_orden_validar()', 'public.compras_orden_linea_validar()',
                    'public.compras_recepcion_validar()', 'public.compras_recepcion_linea_preparar()',
                    'public.compras_recepcion_linea_validar()', 'public.compras_inventario_desactivar_guardia()']) as x(firma)
  cross join unnest(array['authenticated', 'service_role']) as r(rol)
  where to_regprocedure(x.firma) is not null and has_function_privilege(r.rol, to_regprocedure(x.firma), 'execute')
  union all
  select x.firma || ' falta o no la ejecuta authenticated'
  from unnest(array['public.compras_orden_cambiar(uuid,text,text,text)', 'public.compras_recepcion_cambiar(uuid,text,text)',
                    'public.compras_orden_desglose(uuid)', 'public.compras_orden_huella(uuid)',
                    'public.compras_ordenes_buscar(text,text,uuid,date,date,boolean,integer,integer)',
                    'public.compras_pendiente(uuid)']) as x(firma)
  where to_regprocedure(x.firma) is null or not has_function_privilege('authenticated', to_regprocedure(x.firma), 'execute')
  union all
  select x.firma || ' no nombra ' || g.guarda
  from unnest(array['public.compras_orden_cambiar(uuid,text,text,text)', 'public.compras_recepcion_cambiar(uuid,text,text)']) as x(firma)
  cross join unnest(array['has_modulo(''compras'')', 'mfa_ok()', 'bloqueo_exigir(', 'aplicar_transicion(']) as g(guarda)
  join pg_proc p on p.oid = to_regprocedure(x.firma)
  where position(g.guarda in p.prosrc) = 0
  union all
  select 'compras_orden_cambiar no nombra ' || g.guarda
  from unnest(array['''edit_compras''', '''aprobar_compras''', 'compras_orden_huella(', 'compras_aprobadores(']) as g(guarda)
  join pg_proc p on p.oid = to_regprocedure('public.compras_orden_cambiar(uuid,text,text,text)')
  where position(g.guarda in p.prosrc) = 0
  union all
  select 'compras_recepcion_cambiar no nombra ' || g.guarda
  from unnest(array['has_perm(''recibir_compras'')', 'puede_ver_app(''inventario'')', 'has_perm(''publicar_inventario'')',
                    'compras_sobre_recepcion', 'compras_moneda']) as g(guarda)
  join pg_proc p on p.oid = to_regprocedure('public.compras_recepcion_cambiar(uuid,text,text)')
  where position(g.guarda in p.prosrc) = 0
),
-- 51: columnas cerradas a la API (también a la service role): las que no
-- escribe nadie y las que solo se escriben al crear (la orden de una
-- recepción o de una línea, la línea de la orden de una línea de
-- recepción); el desglose sin ninguna escritura. Los privilegios de
-- escritura se reconocen por no ser de lectura, como en la 31
compras_51 as (
  select distinct k.table_name || '.' || k.column_name || ': ' || lower(k.privilege_type) || ' para ' || k.grantee as motivo
  from information_schema.column_privileges k
  join (select 'compras_ordenes' as t,
               unnest(array['estado', 'numero', 'subtotal', 'subtotal_moneda', 'impuestos', 'impuestos_moneda', 'total', 'total_moneda',
                            'umbral_aprobacion', 'umbral_aprobacion_moneda', 'aprobacion', 'editores', 'autores', 'emitida_en',
                            'emitida_por', 'aprobada_en', 'aprobada_por', 'devuelta_en', 'devuelta_por', 'devolucion_motivo',
                            'cerrada_en', 'cerrada_por', 'cierre_motivo', 'anulada_en', 'anulada_por', 'anulacion_motivo']) as c,
               false as al_crear
        union all
        select 'compras_ordenes_lineas', unnest(array['subtotal', 'subtotal_moneda', 'precio_unitario_moneda', 'porcentaje_impuesto',
                                                     'cantidad_recibida_base']), false
        union all
        select 'compras_ordenes_lineas', 'orden_id', true
        union all
        select 'compras_recepciones', unnest(array['estado', 'numero', 'mueve_existencias', 'entrada_id', 'publicada_en', 'publicada_por',
                                                  'anulada_en', 'anulada_por', 'anulacion_motivo']), false
        union all
        select 'compras_recepciones', 'orden_id', true
        union all
        select 'compras_recepciones_lineas', 'producto_id', false
        union all
        select 'compras_recepciones_lineas', unnest(array['orden_linea_id', 'recepcion_id']), true) x
    on x.t = k.table_name and x.c = k.column_name
  where k.table_schema = 'public' and k.grantee in ('anon', 'authenticated', 'service_role')
    and k.privilege_type not in ('SELECT', 'REFERENCES')
    and (not x.al_crear or k.privilege_type = upper('up' || 'date'))
  union all
  select distinct g.table_name || ': ' || lower(g.privilege_type) || ' para ' || g.grantee
  from (select t.table_name, t.privilege_type, t.grantee from information_schema.role_table_grants t
         where t.table_schema = 'public' and t.table_name = 'compras_ordenes_impuestos'
        union
        select k.table_name, k.privilege_type, k.grantee from information_schema.column_privileges k
         where k.table_schema = 'public' and k.table_name = 'compras_ordenes_impuestos') g
  where g.grantee in ('anon', 'authenticated', 'service_role') and g.privilege_type not in ('SELECT', 'REFERENCES', 'TRIGGER')
  union all
  select distinct t.table_name || ': truncate para ' || t.grantee
  from information_schema.role_table_grants t
  where t.table_schema = 'public' and t.table_name like 'compras\_%' and t.privilege_type = 'TRUNCATE'
    and t.grantee in ('anon', 'authenticated', 'service_role')
),
-- 52: las dos entidades, sus estados con categoría, sus transiciones con su
-- permiso, su guarda y las dos series con huecos
compras_52 as (
  select 'las entidades compras_orden y compras_recepcion no apuntan a sus tablas' as motivo
  where (select entidades from compras_datos) is distinct from 2
  union all
  select 'estados de la orden: ' || coalesce((select estados_orden from compras_datos), 'ninguno')
  where (select estados_orden from compras_datos) is distinct from
        'anulada:anulado:false,aprobada:aprobado:false,borrador:borrador:true,cerrada:hecho:false,por_aprobar:en_curso:false,recibida:hecho:false,recibida_parcial:en_curso:false'
  union all
  select 'transiciones de la orden: ' || coalesce((select transiciones_orden from compras_datos), 'ninguna')
  where (select transiciones_orden from compras_datos) is distinct from
        'aprobada/anulada:edit_compras,aprobada/recibida:recibir_compras,aprobada/recibida_parcial:recibir_compras,'
        'borrador/aprobada:edit_compras,borrador/por_aprobar:edit_compras,'
        'por_aprobar/anulada:edit_compras,por_aprobar/aprobada:aprobar_compras,por_aprobar/borrador:aprobar_compras,'
        'recibida/aprobada:recibir_compras,recibida/cerrada:edit_compras,recibida/recibida_parcial:recibir_compras,'
        'recibida_parcial/aprobada:recibir_compras,recibida_parcial/cerrada:edit_compras,recibida_parcial/recibida:recibir_compras'
  union all
  select 'estados de la recepción: ' || coalesce((select estados_recepcion from compras_datos), 'ninguno')
  where (select estados_recepcion from compras_datos) is distinct from 'anulada:anulado:false,borrador:borrador:true,publicada:hecho:false'
  union all
  select 'transiciones de la recepción: ' || coalesce((select transiciones_recepcion from compras_datos), 'ninguna')
  where (select transiciones_recepcion from compras_datos)
        is distinct from 'borrador/publicada:recibir_compras,publicada/anulada:recibir_compras'
  union all
  select 'falta zy_estados_guardia en ' || t.tabla
  from unnest(array['compras_ordenes', 'compras_recepciones']) as t(tabla)
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass('public.' || t.tabla) and g.tgname = 'zy_estados_guardia'
                      and not g.tgisinternal and g.tgenabled <> 'D')
  union all
  select (select series from compras_datos)::text || ' de 2 series compras_* con huecos y sin reinicio'
  where (select series from compras_datos) is distinct from 2
),
-- 53: llaves de Compras en restrict, salvo las tres cascadas documentadas
-- (líneas y desglose de una orden, líneas de una recepción)
compras_53 as (
  select k.conrelid::regclass::text || '.' || k.conname as motivo
  from pg_constraint k
  join pg_class c on c.oid = k.conrelid
  join pg_namespace n on n.oid = c.relnamespace
  where k.contype = 'f' and n.nspname = 'public' and c.relname like 'compras\_%'
    and k.confdeltype::text <> case when k.conname in ('compras_ordenes_lineas_orden_id_fkey', 'compras_ordenes_impuestos_orden_id_fkey',
                                                       'compras_recepciones_lineas_recepcion_id_fkey')
                                    then 'c' else 'r' end
),
-- 58: con los dos módulos activos o con recepciones que movieron
-- existencias, la interfaz de 24b, las dos guardas y las llaves del 29b;
-- Existencias activo mientras haya recepciones publicadas que lo movieron;
-- cada recepción con su entrada en el estado que le corresponde, con su
-- origen y con la misma cantidad por producto
compras_58 as (
  select 'falta ' || x.f as motivo
  from unnest(array['public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)', 'public.inventario_anular_externa(text,uuid,text)']) as x(f)
  where to_regprocedure(x.f) is null
  union all
  select 'falta el trigger ' || x.g
  from (values ('inventario_externa_guardia', 'public.inventario_documentos'),
               ('compras_inventario_desactivar_guardia', 'public.modulos_instalacion')) as x(g, t)
  where not exists (select 1 from pg_trigger g
                    where g.tgrelid = to_regclass(x.t) and g.tgname = x.g and not g.tgisinternal and g.tgenabled <> 'D')
  union all
  select 'falta la llave o no está validada: ' || x.k
  from unnest(array['compras_recepciones_bodega_id_fkey', 'compras_recepciones_entrada_id_fkey']) as x(k)
  where not exists (select 1 from pg_constraint k
                    where k.conrelid = to_regclass('public.compras_recepciones') and k.conname = x.k and k.contype = 'f'
                      and k.convalidated and k.confdeltype = 'r')
),
compras_58_datos as (
  select (select p58_inactivo from compras_datos)::text || ' recepción(es) publicadas que movieron existencias con Existencias inactivo' as motivo
  where coalesce((select p58_inactivo from compras_datos), 0) > 0
  union all
  select (select p58_entrada from compras_datos)::text || ' recepción(es) que movieron existencias sin su entrada o con una entrada que no corresponde'
  where coalesce((select p58_entrada from compras_datos), 0) > 0
  union all
  select (select p58_suma from compras_datos)::text || ' producto(s) de recepciones con una cantidad distinta de la de su entrada'
  where coalesce((select p58_suma from compras_datos), 0) > 0
),
-- 59: guardas de concurrencia en el código, porque una carrera no se
-- provoca en una sola sesión. Como en la 40, los textos con «for» y el
-- bloqueo exclusivo se arman por partes
compras_59 as (
  select 'compras_orden_cambiar sin ' || x.guarda as motivo
  from unnest(array['where k.id = p_id for ' || 'up' || 'date', 'order by l.orden, l.id for ' || 'up' || 'date',
                    'order by k.id for share', 'lock_not_available or deadlock_detected']) as x(guarda)
  left join pg_proc p on p.oid = to_regprocedure('public.compras_orden_cambiar(uuid,text,text,text)')
  where p.oid is null or position(x.guarda in p.prosrc) = 0
  union all
  select 'compras_recepcion_cambiar sin ' || x.guarda
  from unnest(array['from public.compras_recepciones k where k.id = p_id for ' || 'up' || 'date',
                    'from public.compras_ordenes k where k.id = rc.orden_id for ' || 'up' || 'date',
                    'where l.orden_id = o.id order by l.id for ' || 'up' || 'date',
                    'order by k.id for share', 'lock_not_available or deadlock_detected']) as x(guarda)
  left join pg_proc p on p.oid = to_regprocedure('public.compras_recepcion_cambiar(uuid,text,text)')
  where p.oid is null or position(x.guarda in p.prosrc) = 0
  union all
  select 'compras_recepcion_cambiar bloquea la orden antes que la recepción o compara lo recibido antes de bloquear las líneas de la orden'
  from pg_proc p
  where p.oid = to_regprocedure('public.compras_recepcion_cambiar(uuid,text,text)')
    and (position('from public.compras_recepciones k where k.id = p_id for ' || 'up' || 'date' in p.prosrc)
           > position('from public.compras_ordenes k where k.id = rc.orden_id for ' || 'up' || 'date' in p.prosrc)
         or position('where l.orden_id = o.id order by l.id for ' || 'up' || 'date' in p.prosrc)
           > position('compras_sobre_recepcion' in p.prosrc))
  union all
  -- Publicar una recepción contra desactivar Existencias: la fila de
  -- Existencias for share antes de leer si está activo, frente al bloqueo
  -- de fila del update o el delete sobre el que corre la guarda del 29b
  select 'compras_recepcion_cambiar no bloquea la fila de Existencias for share antes de leer si está activo'
  from pg_proc p
  where p.oid = to_regprocedure('public.compras_recepcion_cambiar(uuid,text,text)')
    and (position('from public.modulos_instalacion m where m.slug = ''inventario'' for share' in p.prosrc) = 0
         or position('from public.modulos_instalacion m where m.slug = ''inventario'' for share' in p.prosrc)
           > position('v_mueve := public.has_modulo(''inventario'')' in p.prosrc))
  union all
  -- La guarda, por fila, antes de cambiar o borrar la fila y volatile (su
  -- consulta toma una instantánea nueva tras el bloqueo)
  select 'la guarda compras_inventario_desactivar_guardia no es por fila, antes de cambiar y de borrar, o no es volatile'
  from pg_trigger g
  join pg_proc p on p.oid = g.tgfoid
  where g.tgrelid = to_regclass('public.modulos_instalacion') and g.tgname = 'compras_inventario_desactivar_guardia' and not g.tgisinternal
    and (g.tgtype::int & 1 = 0 or g.tgtype::int & 2 = 0 or g.tgtype::int & 8 = 0 or g.tgtype::int & 16 = 0 or p.provolatile <> 'v')
  union all
  select x.firma || ' no lee su documento for share'
  from unnest(array['public.compras_orden_linea_validar()', 'public.compras_recepcion_linea_validar()']) as x(firma)
  where not exists (select 1 from pg_proc p where p.oid = to_regprocedure(x.firma) and position('for share' in p.prosrc) > 0)
)
select orden, comprobacion, estado, detalle from (
  select 1 as orden,
    'tablas de public con RLS' as comprobacion,
    case when (select count(*) from tablas) = 0 then 'OMITIDO'
         when (select count(*) from sin_rls) = 0 then 'OK'
         else 'DIFIERE' end as estado,
    case when (select count(*) from tablas) = 0 then 'sin tablas en public'
         else coalesce((select string_agg(relname, ', ' order by relname) from sin_rls), '') end as detalle
  union all
  select 2,
    'tablas de public con la política exigir_mfa restrictiva',
    case when not (select existe from mfa) then 'OMITIDO'
         when (select count(*) from sin_mfa) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from mfa) then 'falta 03-mfa.sql (aplicar_exigir_mfa)'
         else coalesce((select string_agg(relname, ', ' order by relname) from sin_mfa), '') end
  union all
  select 3,
    'funciones security definer no ejecutables por anon',
    case when not (select hay_anon from roles) then 'OMITIDO'
         when (select count(*) from definer_anon) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select hay_anon from roles) then 'no existe el rol anon'
         else coalesce((select string_agg(proname, ', ' order by proname) from definer_anon), '') end
  union all
  select 4,
    'grants a anon sobre tablas de public fuera de la lista aceptada',
    case when not (select hay_anon from roles) then 'OMITIDO'
         when (select count(*) from grants_anon) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select hay_anon from roles) then 'no existe el rol anon'
         else coalesce((select string_agg(table_name, ', ' order by table_name) from grants_anon), '') end
  union all
  select 5,
    'esquema instalador sin acceso para anon ni authenticated',
    case when not (select hay_anon and hay_authenticated from roles) then 'OMITIDO'
         when has_schema_privilege('anon', 'instalador', 'usage')
           or has_schema_privilege('authenticated', 'instalador', 'usage') then 'DIFIERE'
         else 'OK' end,
    case when not (select hay_anon and hay_authenticated from roles) then 'faltan los roles de Supabase' else '' end
  union all
  select 6,
    'registro instalador.esquema_aplicado',
    case when (select n from aplicados) = 0 then 'AVISO' else 'OK' end,
    (select n from aplicados)::text || ' archivo(s) aplicado(s)'
  union all
  select 7,
    'tablas de public del núcleo o con política modulo_* restrictiva',
    case when (select count(*) from tablas) = 0 then 'OMITIDO'
         when (select count(*) from sin_modulo) = 0 then 'OK'
         else 'DIFIERE' end,
    case when (select count(*) from tablas) = 0 then 'sin tablas en public'
         else coalesce((select string_agg(relname, ', ' order by relname) from sin_modulo), '') end
  union all
  select 8,
    'modulos_instalacion de solo lectura para anon y authenticated',
    case when not (select existe from hay_modulos) then 'OMITIDO'
         when (select count(*) from escritura_modulos) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_modulos) then 'falta 04-instalacion-modulos.sql'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from escritura_modulos), '') end
  union all
  select 12,
    'storage.objects sin políticas SELECT que listen un bucket',
    case when not (select existe from hay_storage) then 'OMITIDO'
         when (select count(*) from listado_storage) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_storage) then 'no existe storage.objects'
         else coalesce((select string_agg(policyname, ', ' order by policyname) from listado_storage), '') end
  union all
  select 13,
    'guarda del último administrador en user_roles y profiles',
    case when not (select existe from hay_user_roles) then 'OMITIDO'
         when (select count(*) from guarda_admin) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_user_roles) then 'falta 00-base.sql'
         else coalesce('faltan o están desactivados: ' || (select string_agg(nombre, ', ' order by nombre) from guarda_admin), '') end
  union all
  select 14,
    'crm_exportar exige exportar_crm, sin security definer ni salud, devuelve un jsonb',
    case when not (select existe from hay_crm) then 'OMITIDO'
         when (select count(*) from exportar_crm) = 0 then 'DIFIERE'
         when exists (select 1 from exportar_crm
                       where prosecdef or prosrc ~* 'salud'
                          or proretset or prorettype <> 'jsonb'::regtype
                          or position('has_perm(''exportar_crm'')' in prosrc) = 0) then 'DIFIERE'
         else 'OK' end,
    case when not (select existe from hay_crm) then 'el CRM no está instalado (21-crm.sql)'
         when (select count(*) from exportar_crm) = 0 then 'falta 21c-crm-exportar.sql (modulos.mjs --activar crm)'
         else '' end
  union all
  select 15,
    'tablas de negocio con el contrato base y el trigger zz_contrato_sellar el último',
    case when not (select existe from hay_contrato) then 'DIFIERE'
         when (select count(*) from sin_contrato) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_contrato) then 'falta 00b-contrato-tabla.sql (npm run instalar)'
         when (select count(*) from sin_contrato) = 0 then ''
         else 'sin zz_contrato_sellar o con un trigger BEFORE posterior (con el CRM, falta 21d-crm-contrato.sql: modulos.mjs --activar crm): '
              || (select string_agg(relname, ', ' order by relname) from sin_contrato) end
  union all
  select 16,
    'importes con su columna de moneda',
    case when to_regtype('public.importe') is null then 'OMITIDO'
         when (select count(*) from importes_sin_moneda) = 0 then 'OK'
         else 'DIFIERE' end,
    case when to_regtype('public.importe') is null then 'falta 00b-contrato-tabla.sql'
         else coalesce((select string_agg(columna, ', ' order by columna) from importes_sin_moneda), '') end
  union all
  select 17,
    'numeración: contador sin escritura para la API y series_siguiente solo del servidor',
    case when to_regclass('public.series') is null or to_regprocedure('public.series_siguiente(text,date)') is null then 'DIFIERE'
         when (select count(*) from numeracion) = 0 then 'OK'
         else 'DIFIERE' end,
    case when to_regclass('public.series') is null or to_regprocedure('public.series_siguiente(text,date)') is null
           then 'falta 09b-numeracion.sql (npm run instalar)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from numeracion), '') end
  union all
  select 18,
    'máquina de estados: catálogo de solo lectura, aplicar_transicion sin security definer y guardas activas',
    case when to_regclass('public.estados_entidades') is null or to_regprocedure('public.aplicar_transicion(text,uuid,text,text)') is null then 'DIFIERE'
         when (select count(*) from maquina_estados) = 0 then 'OK'
         else 'DIFIERE' end,
    case when to_regclass('public.estados_entidades') is null or to_regprocedure('public.aplicar_transicion(text,uuid,text,text)') is null
           then 'falta 09c-estados.sql (npm run instalar)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from maquina_estados), '') end
  union all
  select 19,
    'productos: funciones de la API sin security definer, con search_path y sin anon, y productos_aplicar_linea solo del dueño',
    case when not (select existe from hay_productos) then 'OMITIDO'
         when (select count(*) from productos_19) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_productos) then 'Productos no está instalado (22-catalogo.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from productos_19), '') end
  union all
  select 20,
    'productos: historial y registro de líneas cerrados a la API, con sus triggers y la auditoría del borrado',
    case when not (select existe from hay_productos) then 'OMITIDO'
         when (select count(*) from productos_20) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_productos) then 'Productos no está instalado (22-catalogo.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from productos_20), '') end
  union all
  select 21,
    'productos: unidades y clases con clave inmutable, una clase predeterminada y und del sistema',
    case when not (select existe from hay_productos) then 'OMITIDO'
         when (select count(*) from productos_21) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_productos) then 'Productos no está instalado (22-catalogo.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from productos_21), '') end
  union all
  select 22,
    'productos: llaves del catálogo y de las líneas con borrado restringido (restrict)',
    case when not (select existe from hay_productos) then 'OMITIDO'
         when (select count(*) from productos_22) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_productos) then 'Productos no está instalado (22-catalogo.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from productos_22), '') end
  union all
  select 23,
    'productos: serie producto con huecos y sin reinicio',
    case when not (select existe from hay_productos) then 'OMITIDO'
         when (select serie from productos_datos) = 1 and to_regclass('public.serie_producto') is not null then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_productos) then 'Productos no está instalado (22-catalogo.sql)'
         when (select serie from productos_datos) = 1 and to_regclass('public.serie_producto') is not null then ''
         else 'falta la serie producto, no es con huecos sin reinicio o no tiene su secuencia' end
  union all
  select 24,
    'productos: tablas de líneas registradas, con productos_linea_preparar y con índice sobre producto_id',
    case when not (select existe from hay_productos) then 'OMITIDO'
         when (select count(*) from productos_24) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_productos) then 'Productos no está instalado (22-catalogo.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from productos_24), '') end
  union all
  select 25,
    'productos: bloqueos de categorías, conversiones, líneas y cambio de unidad base',
    case when not (select existe from hay_productos) then 'OMITIDO'
         when (select count(*) from productos_25) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_productos) then 'Productos no está instalado (22-catalogo.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from productos_25), '') end
  union all
  select 26,
    'productos: precios de lista en una moneda distinta de la base',
    case when not (select existe from hay_productos) then 'OMITIDO'
         when coalesce((select otra_moneda from productos_datos), 0) = 0 then 'OK'
         else 'AVISO' end,
    case when not (select existe from hay_productos) then 'Productos no está instalado (22-catalogo.sql)'
         when coalesce((select otra_moneda from productos_datos), 0) = 0 then ''
         else (select otra_moneda from productos_datos)::text || ' producto(s) con precio en otra moneda: no se proponen en Ventas' end
  union all
  select 27,
    'seguridad_resumen v3, solo de la service role, sin nada abierto fuera de lo aceptado',
    case when not coalesce((select v3 from resumen), false) then 'DIFIERE'
         when (select count(*) from resumen_27) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not coalesce((select v3 from resumen), false) then 'falta 02c-seguridad-resumen.sql (npm run instalar)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from resumen_27), '') end
  union all
  select 28,
    'funciones exentas del freno de la auditoría sin homónimas fuera de public y exención por la línea real de la pila',
    case when (select count(*) from homonimas_28) = 0 then 'OK' else 'DIFIERE' end,
    coalesce((select string_agg(motivo, ', ' order by motivo) from homonimas_28), '')
  union all
  select 29,
    'fecha de bloqueo: historial que la API no cambia ni borra, sello con bloqueo exclusivo y bloqueo_exigir volatile con el compartido',
    case when not (select existe from hay_bloqueos) then 'OMITIDO'
         when (select count(*) from bloqueo_29) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_bloqueos) then '09d-bloqueo.sql no está aplicado'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from bloqueo_29), '') end
  union all
  select 30,
    'existencias: tres security definer, triggers e inventario_aplicar solo del dueño, publicar y anular con permiso, segundo factor y módulo',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select count(*) from inventario_30) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from inventario_30), '') end
  union all
  select 31,
    'existencias: libro, saldos, costos y lotes cerrados a la API y libro inmutable',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select count(*) from inventario_31) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from inventario_31), '') end
  union all
  select 32,
    'existencias: el costo solo se lee con ver_costos',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select count(*) from inventario_32) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from inventario_32), '') end
  union all
  select 33,
    'existencias: llaves con borrado restringido (restrict) salvo las dos cascadas documentadas',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select count(*) from inventario_33) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from inventario_33), '') end
  union all
  select 34,
    'existencias: estados, transiciones, guarda y series del documento',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select count(*) from inventario_34) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from inventario_34), '') end
  union all
  select 35,
    'existencias: exactamente las tres ubicaciones virtuales del sistema, activas',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select virtuales from inventario_datos) is not distinct from 'AJUSTE:ajuste,CLIENTE:cliente,PROVEEDOR:proveedor' then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         when (select virtuales from inventario_datos) is not distinct from 'AJUSTE:ajuste,CLIENTE:cliente,PROVEEDOR:proveedor' then ''
         else 'del sistema o virtuales: ' || coalesce((select virtuales from inventario_datos), 'ninguna') end
  union all
  select 36,
    'existencias: saldos iguales a la suma del libro por producto, bodega y lote',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select libro from inventario_datos) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         when (select libro from inventario_datos) = 0 then ''
         else (select libro from inventario_datos)::text || ' clave(s) con el saldo distinto del libro' end
  union all
  select 37,
    'existencias: cantidad de costos igual a la suma de saldos y valor 0 sin cantidad',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select costos from inventario_datos) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         when (select costos from inventario_datos) = 0 then ''
         else (select costos from inventario_datos)::text || ' producto(s) con costos que no cuadran con sus saldos' end
  union all
  select 38,
    'existencias: sin lotes negativos ni series repetidas, y saldos negativos sin lote',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select negativas_lote from inventario_datos) > 0 then 'DIFIERE'
         when (select negativas from inventario_datos) > 0 then 'AVISO'
         else 'OK' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         when (select negativas_lote from inventario_datos) > 0
           then (select negativas_lote from inventario_datos)::text || ' saldo(s) de lote negativos o serie(s) con total distinto de 0 o 1'
         when (select negativas from inventario_datos) > 0
           then (select negativas from inventario_datos)::text || ' saldo(s) negativos sin lote (admitidos o de cuando se admitían)'
         else '' end
  union all
  select 39,
    'existencias: ningún movimiento con fecha cerrada por la fecha de bloqueo vigente al registrarse',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when coalesce((select cerrados from inventario_datos), 0) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         when coalesce((select cerrados from inventario_datos), 0) = 0 then ''
         else (select cerrados from inventario_datos)::text || ' movimiento(s) en periodo cerrado: se corrigen anulando' end
  union all
  select 40,
    'existencias: bloqueos de costos, líneas, productos y bodegas en el código',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select count(*) from inventario_40) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from inventario_40), '') end
  union all
  select 41,
    'existencias: costos en una moneda distinta de la base',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when coalesce((select otra_moneda from inventario_datos), 0) = 0 then 'OK'
         else 'AVISO' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         when coalesce((select otra_moneda from inventario_datos), 0) = 0 then ''
         else (select otra_moneda from inventario_datos)::text || ' producto(s) con costo en otra moneda: no se publican hasta revalorarlos' end
  union all
  select 42,
    'existencias: saldos en productos o bodegas archivados',
    case when not (select existe from hay_inventario) then 'OMITIDO'
         when (select archivados from inventario_datos) is null then 'OK'
         else 'AVISO' end,
    case when not (select existe from hay_inventario) then 'Existencias no está instalado (24-inventario.sql)'
         when (select archivados from inventario_datos) is null then ''
         else 'restaurar y sacar con un documento: ' || (select archivados from inventario_datos) end
  union all
  select 43,
    'terceros: una sola security definer, funciones de la API invoker con search_path y cada una ejecutable solo por quien debe',
    case when not (select existe from hay_terceros) then 'OMITIDO'
         when (select count(*) from terceros_43) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_terceros) then 'Terceros no está instalado (25-terceros.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from terceros_43), '') end
  union all
  select 44,
    'terceros: historial que la API solo lee, filas del vínculo solo con el CRM y triggers del historial y la auditoría',
    case when not (select existe from hay_terceros) then 'OMITIDO'
         when (select count(*) from terceros_44) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_terceros) then 'Terceros no está instalado (25-terceros.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from terceros_44), '') end
  union all
  select 45,
    'terceros: documento único por tipo y número, checks de la identificación y DV que cuadra',
    case when not (select existe from hay_terceros) then 'OMITIDO'
         when (select count(*) from terceros_45) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_terceros) then 'Terceros no está instalado (25-terceros.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from terceros_45), '') end
  union all
  select 46,
    'terceros: exportación con exportar_terceros, auditoría y tope',
    case when not (select existe from hay_terceros) then 'OMITIDO'
         when (select count(*) from terceros_46) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_terceros) then 'Terceros no está instalado (25-terceros.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from terceros_46), '') end
  union all
  select 47,
    'terceros: referencias desde los documentos con copias, índice, restrict y la copia cerrada fuera de borrador',
    case when not (select existe from hay_terceros) then 'OMITIDO'
         when (select count(*) from terceros_47) > 0 then 'DIFIERE'
         when exists (select 1 from terceros_referencias r where not r.con_estados) then 'AVISO'
         else 'OK' end,
    case when not (select existe from hay_terceros) then 'Terceros no está instalado (25-terceros.sql)'
         when (select count(*) from terceros_47) > 0 then (select string_agg(motivo, ', ' order by motivo) from terceros_47)
         when exists (select 1 from terceros_referencias r where not r.con_estados)
           then 'sin máquina de estados, su módulo cierra la copia fuera de borrador: '
                || (select string_agg(r.tabla::regclass::text, ', ' order by r.tabla::regclass::text)
                      from terceros_referencias r where not r.con_estados)
         else '' end
  union all
  select 48,
    'terceros: el mismo número de documento con tipos distintos',
    case when not (select existe from hay_terceros) then 'OMITIDO'
         when coalesce((select mismo_numero from terceros_datos), 0) = 0 then 'OK'
         else 'AVISO' end,
    case when not (select existe from hay_terceros) then 'Terceros no está instalado (25-terceros.sql)'
         when coalesce((select mismo_numero from terceros_datos), 0) = 0 then ''
         else (select mismo_numero from terceros_datos)::text || ' número(s) con más de un tipo: revisar si son la misma persona' end
  union all
  select 50,
    'compras: dos security definer con sus comprobaciones, triggers y aprobadores solo del dueño, sin PUBLIC ni anon',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select count(*) from compras_50) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from compras_50), '') end
  union all
  select 51,
    'compras: estado, número, totales, aprobación, rastros, lo recibido y el desglose cerrados a la API',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select count(*) from compras_51) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from compras_51), '') end
  union all
  select 52,
    'compras: estados, transiciones, guardas y series de la orden y la recepción',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select count(*) from compras_52) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from compras_52), '') end
  union all
  select 53,
    'compras: llaves con borrado restringido (restrict) salvo las tres cascadas documentadas',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select count(*) from compras_53) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from compras_53), '') end
  union all
  select 54,
    'compras: lo recibido de cada línea igual a la suma de sus recepciones publicadas',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select recibido from compras_datos) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         when (select recibido from compras_datos) = 0 then ''
         else (select recibido from compras_datos)::text || ' línea(s) con lo recibido distinto de sus recepciones publicadas' end
  union all
  select 55,
    'compras: el estado de cada orden corresponde a lo recibido',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select e55_sobre + e55_sin_recibir + e55_recibida + e55_parcial + e55_recepcion from compras_datos) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         else (select concat_ws(', ',
                 case when e55_sobre > 0 then e55_sobre || ' línea(s) con más recibido que pedido' end,
                 case when e55_sin_recibir > 0 then e55_sin_recibir || ' orden(es) sin recibir (borrador, por aprobar, aprobada o anulada) con algo recibido' end,
                 case when e55_recibida > 0 then e55_recibida || ' orden(es) recibidas con algo pendiente' end,
                 case when e55_parcial > 0 then e55_parcial || ' orden(es) recibidas en parte sin nada recibido o sin nada pendiente' end,
                 case when e55_recepcion > 0 then e55_recepcion || ' recepción(es) publicadas de una orden en borrador o por aprobar' end)
               from compras_datos) end
  union all
  select 56,
    'compras: totales y desglose de impuestos de cada orden emitida',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select t56_borrador + t56_sin_totales + t56_desglose from compras_datos) = 0
              and (select t56_subtotal is null and t56_impuestos is null and t56_total is null from compras_datos) then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         else (select concat_ws(', ',
                 case when t56_borrador > 0 then t56_borrador || ' borrador(es) con totales o desglose' end,
                 case when t56_sin_totales > 0 then t56_sin_totales || ' orden(es) emitidas sin totales' end,
                 'subtotal distinto de la suma de las líneas: ' || t56_subtotal,
                 case when t56_desglose > 0 then t56_desglose || ' orden(es) con el desglose distinto de compras_orden_desglose' end,
                 'impuestos distinto de la suma del desglose: ' || t56_impuestos,
                 'total distinto de subtotal más impuestos: ' || t56_total)
               from compras_datos) end
  union all
  select 57,
    'compras: aprobación según el umbral copiado y autores sin aprobarse a sí mismos salvo autoaprobación',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select a57_sin_aprobacion + a57_autores + a57_aprobador + a57_autoaprobada from compras_datos) > 0 then 'DIFIERE'
         when (select a57_autoaprobadas from compras_datos) > 0 then 'AVISO'
         else 'OK' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         when (select a57_sin_aprobacion + a57_autores + a57_aprobador + a57_autoaprobada from compras_datos) > 0
           then (select concat_ws(', ',
                   case when a57_sin_aprobacion > 0 then a57_sin_aprobacion || ' orden(es) sobre el umbral sin aprobación' end,
                   case when a57_autores > 0 then a57_autores || ' orden(es) emitidas sin autores o sin su creador o su emisor en ellos' end,
                   case when a57_aprobador > 0 then a57_aprobador || ' aprobada(s) por un aprobador que es autor' end,
                   case when a57_autoaprobada > 0 then a57_autoaprobada || ' autoaprobada(s) por quien no es autor' end)
                 from compras_datos)
         when (select a57_autoaprobadas from compras_datos) > 0
           then (select a57_autoaprobadas from compras_datos)::text || ' orden(es) autoaprobadas (sin otro aprobador)'
         else '' end
  union all
  select 58,
    'compras: puente con Existencias aplicado y cada recepción que movió existencias con su entrada',
    case when not (select con_inventario from hay_compras) then 'OMITIDO'
         when (select count(*) from compras_58_datos) > 0 then 'DIFIERE'
         when ((select p58_activos from compras_datos) = 2 or (select p58_mueve from compras_datos) > 0)
              and (select count(*) from compras_58) > 0 then 'DIFIERE'
         else 'OK' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         when not (select con_inventario from hay_compras) then 'sin Existencias: la 58 necesita 24-inventario.sql'
         else concat_ws(', ',
                (select string_agg(motivo, ', ' order by motivo) from compras_58_datos),
                case when ((select p58_activos from compras_datos) = 2 or (select p58_mueve from compras_datos) > 0)
                          and (select count(*) from compras_58) > 0
                     then (select string_agg(motivo, ', ' order by motivo) from compras_58) || ': aplica con modulos.mjs --activar compras' end) end
  union all
  select 59,
    'compras: bloqueos de la recepción, la orden, sus líneas y los productos en el código',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when (select count(*) from compras_59) = 0 then 'OK'
         else 'DIFIERE' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         else coalesce((select string_agg(motivo, ', ' order by motivo) from compras_59), '') end
  union all
  select 60,
    'compras: importes en una moneda distinta de la base',
    case when not (select existe from hay_compras) then 'OMITIDO'
         when coalesce((select otra_moneda from compras_datos), 0) = 0 then 'OK'
         else 'AVISO' end,
    case when not (select existe from hay_compras) then 'Compras no está instalado (29-compras.sql)'
         when coalesce((select otra_moneda from compras_datos), 0) = 0 then ''
         else (select otra_moneda from compras_datos)::text || ' importe(s) de Compras en otra moneda: no se emiten ni se reciben con Existencias' end
) v
order by orden;
