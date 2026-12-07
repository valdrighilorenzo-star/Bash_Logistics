-- ============================================================
-- 25-terceros.sql — Módulo terceros: personas naturales y jurídicas con
-- las que la empresa compra, vende o se relaciona; identificación
-- colombiana con dígito de verificación, roles de cliente y proveedor,
-- contactos, historial, importación y exportación, y el contrato de las
-- referencias desde los documentos
-- Esquema del producto (PP-DEC-02, PP-DEC-23, PP-DEC-24). Lo aplica
-- tools/instalar/modulos.mjs --activar terceros, en una transacción.
-- IDEMPOTENTE. Un archivo aplicado no se edita: un cambio va en un archivo
-- nuevo (25c-… en adelante; 25b es el del puente con el CRM).
--
-- Origen: código nuevo del producto (diseño en docs/modulos/terceros.md,
-- con las decisiones de la sección 9 en su opción recomendada). Patrones de
-- este repo: forma de correo, historial recortado con supresión y borrado
-- auditado del CRM (21-crm.sql), exportación por función con tope (21c) e
-- importación con simulacro, búsqueda con la fila compuesta y contrato de
-- referencias con copias del catálogo (22-catalogo.sql).
--
-- No nombra ninguna tabla ni función del CRM: el módulo se activa sin él. El
-- vínculo con una cuenta del CRM llega con 25b-terceros-crm.sql, después de
-- Compras; la política del historial ya filtra sus filas por el slug crm.
--
-- Requisitos: núcleo aplicado (con 00b, 02d y 09c); ejecutarlo como
-- postgres; pg_trgm ausente o en el esquema extensions. El bloque 0 aborta
-- sin cambiar nada si falta algo.
--
-- Efectos:
--   | Objeto                          | Qué                                                     |
--   |---------------------------------|---------------------------------------------------------|
--   | pg_trgm (extensions)            | índices gin de la búsqueda                              |
--   | terceros_normalizar_numero(…)   | número sin separadores; en un NIT, sin el DV tras guion |
--   | terceros_dv(…)                  | dígito de verificación del NIT (módulo 11 de la DIAN)   |
--   | terceros                        | documento único por tipo y número, también archivados;  |
--   |                                 | DV comprobado por check; nombre según la naturaleza     |
--   | terceros_roles                  | cliente y proveedor con plazo y moneda                  |
--   | terceros_contactos              | personas de contacto; se borran, no se archivan         |
--   | terceros_cambios                | historial con supresión; solo lo escribe el trigger     |
--   | terceros_puede_leer()           | quien ve Terceros o un módulo que depende de él         |
--   | terceros_buscar(…)              | búsqueda paginada con roles y total (invoker)           |
--   | terceros_importar(…)            | importación por lotes con simulacro (invoker)           |
--   | terceros_exportar(…)            | exportación con exportar_terceros, tope y auditoría     |
--   | terceros_aplicar_referencia(…)  | contrato de las referencias; solo el dueño              |
--   | terceros_rol_asegurar(…)        | rol a demanda al publicar; solo el dueño                |
--
-- Única función security definer: terceros_registrar_cambio (escribe el
-- historial, que la API no escribe).
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
declare
  v_esquema text;
  v_src text;
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '25-terceros detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if to_regprocedure('public.has_modulo(text)') is null or to_regprocedure('public.puede_ver_app(text)') is null
     or to_regprocedure('public.aplicar_politica_modulo(regclass,text[])') is null
     or to_regclass('public.instalacion') is null then
    raise exception '25-terceros detenido: falta 04-instalacion-modulos.sql';
  end if;
  if to_regprocedure('public.auditar_cambio()') is null or to_regclass('public.audit_log') is null then
    raise exception '25-terceros detenido: falta 02-auditoria.sql';
  end if;
  select p.prosrc into v_src from pg_catalog.pg_proc p where p.oid = to_regprocedure('public.audit_log_freno()');
  if v_src is null or position('''terceros.importar''' in v_src) = 0 or position('''terceros.exportar''' in v_src) = 0 then
    raise exception '25-terceros detenido: falta 02d-auditoria-exentas.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regprocedure('public.aplicar_exigir_mfa()') is null then
    raise exception '25-terceros detenido: falta 03-mfa.sql';
  end if;
  if to_regprocedure('public.contrato_aplicar(regclass,text[])') is null or to_regtype('public.codigo_moneda') is null then
    raise exception '25-terceros detenido: falta 00b-contrato-tabla.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regclass('public.estados_entidades') is null or to_regclass('public.estados') is null then
    raise exception '25-terceros detenido: falta 09c-estados.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regnamespace('extensions') is null then
    raise exception '25-terceros detenido: falta el esquema extensions de Supabase';
  end if;
  select n.nspname into v_esquema
    from pg_catalog.pg_extension e join pg_catalog.pg_namespace n on n.oid = e.extnamespace
   where e.extname = 'pg_trgm';
  if v_esquema is not null and v_esquema <> 'extensions' then
    raise exception '25-terceros detenido: pg_trgm está instalada en el esquema % y no en extensions', v_esquema;
  end if;
end $$;

-- ============ 1) Extensión ============
create extension if not exists pg_trgm with schema extensions;

-- ============ 2) Identificación ============
-- La misma regla en src/lib/documento.ts. Ninguna levanta errores: devuelven
-- null ante una entrada inválida y deciden el check o el trigger. Inmutables
-- porque las usa un check: un check con una función que no lo fuera podría
-- dejar datos que ya no lo cumplen.

-- Mayúsculas, sin espacios, puntos, comas ni guiones. En un NIT, una cifra
-- tras el último guion es el DV y no entra en el número
create or replace function public.terceros_normalizar_numero(p_tipo text, p_texto text)
returns text language sql immutable security invoker set search_path = public, pg_temp as $$
  select nullif(regexp_replace(case when p_tipo = 'nit' then regexp_replace(upper(p_texto), '-[[:space:]]*[0-9][[:space:]]*$', '')
                                    else upper(p_texto) end,
                               '[[:space:].,-]', '', 'g'), '');
$$;

revoke execute on function public.terceros_normalizar_numero(text, text) from public, anon;
grant execute on function public.terceros_normalizar_numero(text, text) to authenticated, service_role;

-- Módulo 11 de la DIAN: pesos de derecha a izquierda; residuo 0 o 1 es el DV,
-- si no 11 menos el residuo. Solo cifras, de 1 a 15
create or replace function public.terceros_dv(p_numero text)
returns smallint language plpgsql immutable security invoker set search_path = public, pg_temp as $$
declare
  v_pesos int[] := array[3, 7, 13, 17, 19, 23, 29, 37, 41, 43, 47, 53, 59, 67, 71];
  v_suma int := 0;
  v_largo int;
  v_r int;
begin
  if p_numero is null or p_numero !~ '^[0-9]{1,15}$' then
    return null;
  end if;
  v_largo := char_length(p_numero);
  for i in 1 .. v_largo loop
    v_suma := v_suma + substr(p_numero, v_largo - i + 1, 1)::int * v_pesos[i];
  end loop;
  v_r := v_suma % 11;
  return (case when v_r <= 1 then v_r else 11 - v_r end)::smallint;
end;
$$;

revoke execute on function public.terceros_dv(text) from public, anon;
grant execute on function public.terceros_dv(text) to authenticated, service_role;

-- ============ 3) Tablas ============
-- En el orden de sus llaves: terceros, roles, contactos e historial.

-- Tercero. El documento lo normaliza terceros_preparar y es único por tipo y
-- número entre todos, también los archivados: recuperarlo es restaurar el
-- tercero. Una persona jurídica solo se identifica con NIT o NIT de otro
-- país. El DV solo lo lleva el NIT y lo comprueba un check, también para la
-- service role y el instalador. nombre y nombre_normalizado son generadas
-- desde las columnas base (una generada no lee otra generada); con || y
-- coalesce, no concat_ws, que no es inmutable.
create table if not exists public.terceros (
  id uuid primary key default gen_random_uuid(),
  naturaleza text not null constraint terceros_naturaleza_check check (naturaleza in ('natural', 'juridica')),
  tipo_documento text not null
    constraint terceros_tipo_documento_check
    check (tipo_documento in ('cc', 'ce', 'ti', 'nit', 'pas', 'pep', 'ppt', 'nit_ext', 'doc_ext')),
  numero_documento text not null
    constraint terceros_numero_check
    check (case when tipo_documento in ('cc', 'ti', 'nit') then numero_documento ~ '^[1-9][0-9]{2,14}$'
                else numero_documento ~ '^[0-9A-Z]{3,20}$' end),
  digito_verificacion smallint,
  razon_social text constraint terceros_razon_social_check check (razon_social is null or char_length(razon_social) between 1 and 200),
  nombres text constraint terceros_nombres_check check (nombres is null or char_length(nombres) between 1 and 100),
  apellidos text constraint terceros_apellidos_check check (apellidos is null or char_length(apellidos) between 1 and 100),
  nombre_comercial text
    constraint terceros_nombre_comercial_check check (nombre_comercial is null or char_length(nombre_comercial) between 1 and 200),
  nombre text generated always as (
    case when naturaleza = 'juridica' then razon_social else nombres || coalesce(' ' || apellidos, '') end) stored,
  nombre_normalizado text generated always as (
    lower(regexp_replace(btrim(case when naturaleza = 'juridica' then razon_social else nombres || coalesce(' ' || apellidos, '') end),
                         '[[:space:]]+', ' ', 'g'))) stored,
  -- Nulo es sin dato: un dato tributario que nadie preguntó no parece respondido
  responsable_iva boolean,
  regimen_simple boolean not null default false,
  gran_contribuyente boolean not null default false,
  autorretenedor boolean not null default false,
  email text constraint terceros_email_check
    check (email is null or (char_length(email) <= 254 and email ~ '^[^[:space:]@<>"]+@[^[:space:]@<>"]+\.[^[:space:]@<>"]+$')),
  telefono text constraint terceros_telefono_check check (telefono is null or char_length(telefono) <= 40),
  direccion text constraint terceros_direccion_check check (direccion is null or char_length(direccion) <= 300),
  municipio text constraint terceros_municipio_check check (municipio is null or char_length(municipio) <= 120),
  codigo_municipio text constraint terceros_codigo_municipio_check check (codigo_municipio is null or codigo_municipio ~ '^[0-9]{5}$'),
  -- Nulo al escribir toma instalacion.pais (trigger): un default no lee otra tabla
  pais text not null constraint terceros_pais_check check (pais ~ '^[A-Z]{2}$'),
  notas text constraint terceros_notas_check check (notas is null or char_length(notas) <= 2000),
  constraint terceros_tipo_naturaleza_check check (naturaleza = 'natural' or tipo_documento in ('nit', 'nit_ext')),
  constraint terceros_dv_presente_check check ((tipo_documento = 'nit') = (digito_verificacion is not null)),
  -- is not distinct from: terceros_dv da null ante un número inválido y una
  -- comparación con null dejaría pasar el check
  constraint terceros_dv_check
    check (tipo_documento <> 'nit' or digito_verificacion is not distinct from public.terceros_dv(numero_documento)),
  constraint terceros_nombre_check
    check ((naturaleza = 'juridica' and razon_social is not null and nombres is null and apellidos is null)
           or (naturaleza = 'natural' and razon_social is null and nombres is not null))
);

select public.contrato_aplicar('public.terceros');

create unique index if not exists terceros_documento_unico on public.terceros (tipo_documento, numero_documento);
create index if not exists terceros_numero_idx on public.terceros (numero_documento);
create index if not exists terceros_nombre_trgm on public.terceros using gin (nombre extensions.gin_trgm_ops);
create index if not exists terceros_comercial_trgm on public.terceros using gin (nombre_comercial extensions.gin_trgm_ops);
create index if not exists terceros_numero_trgm on public.terceros using gin (numero_documento extensions.gin_trgm_ops);
create index if not exists terceros_email_trgm on public.terceros using gin (email extensions.gin_trgm_ops);
create index if not exists terceros_activos_nombre_idx on public.terceros (nombre, id) where archivado_en is null;
-- Columna y no índice de expresión: con la RLS, lower y regexp_replace no son
-- leakproof y el planificador no usaría ese índice
create index if not exists terceros_nombre_normalizado_idx on public.terceros (nombre_normalizado) where archivado_en is null;

-- Roles: cliente y proveedor con sus propios datos. La moneda es la que el
-- rol dice que factura o se le factura; nula es la moneda base. Con una
-- moneda por instalación (PP-DEC-24) es informativa y no es un importe: no
-- va en par. Un rol se quita, no se archiva.
create table if not exists public.terceros_roles (
  tercero_id uuid not null constraint terceros_roles_tercero_id_fkey references public.terceros (id) on delete cascade,
  rol text not null constraint terceros_roles_rol_check check (rol in ('cliente', 'proveedor')),
  condicion_pago_dias smallint
    constraint terceros_roles_condicion_pago_dias_check check (condicion_pago_dias is null or condicion_pago_dias between 0 and 365),
  moneda public.codigo_moneda,
  primary key (tercero_id, rol)
);

select public.contrato_aplicar('public.terceros_roles', array['archivado_en']);

create index if not exists terceros_roles_rol_idx on public.terceros_roles (rol, tercero_id);

-- Contactos: se borran, no se archivan, para que sus datos salgan de verdad
-- (Ley 1581). Sin relación con los contactos del CRM.
create table if not exists public.terceros_contactos (
  id uuid primary key default gen_random_uuid(),
  tercero_id uuid not null constraint terceros_contactos_tercero_id_fkey references public.terceros (id) on delete cascade,
  nombre text not null constraint terceros_contactos_nombre_check check (char_length(nombre) between 1 and 200),
  cargo text constraint terceros_contactos_cargo_check check (cargo is null or char_length(cargo) <= 120),
  email text constraint terceros_contactos_email_check
    check (email is null or (char_length(email) <= 254 and email ~ '^[^[:space:]@<>"]+@[^[:space:]@<>"]+\.[^[:space:]@<>"]+$')),
  telefono text constraint terceros_contactos_telefono_check check (telefono is null or char_length(telefono) <= 40),
  notas text constraint terceros_contactos_notas_check check (notas is null or char_length(notas) <= 1000)
);

select public.contrato_aplicar('public.terceros_contactos', array['archivado_en']);

create index if not exists terceros_contactos_tercero_idx on public.terceros_contactos (tercero_id, nombre);

-- Historial del tercero, sus roles, sus contactos y su vínculo con el CRM.
-- Sin llave: sobrevive al borrado para dejar la fila delete. entidad_id es
-- el id del tercero o del contacto, el rol, o el id de la cuenta del vínculo.
create table if not exists public.terceros_cambios (
  id bigint generated always as identity primary key,
  tercero_id uuid not null,
  entidad text not null constraint terceros_cambios_entidad_check check (entidad in ('tercero', 'rol', 'contacto', 'vinculo')),
  entidad_id text not null,
  operacion text not null constraint terceros_cambios_operacion_check check (operacion in ('insert', 'update', 'delete')),
  campos text[] not null default '{}',
  antes jsonb,
  despues jsonb,
  autor_id uuid,
  created_at timestamptz not null default now()
);

create index if not exists terceros_cambios_tercero_idx on public.terceros_cambios (tercero_id, created_at desc);

-- ============ 4) Lectura ============
-- Lee Terceros quien lo ve o ve un módulo que depende directamente de él
-- (los que tienen 'terceros' en depende del registro): quien hace un pedido
-- elige al proveedor sin tener el módulo entero. La lista la compara
-- esquema.test.ts con el registro; un dependiente nuevo exige un archivo 25
-- con letra que reescriba esta función. puede_ver_app ya es definer y da
-- falso con el módulo inactivo.
create or replace function public.terceros_puede_leer()
returns boolean language sql stable security invoker set search_path = public, pg_temp as $$
  select exists (
    select 1
      from unnest(array['terceros', 'compras', 'ventas', 'facturacion']) s
     where public.puede_ver_app(s)
  );
$$;

revoke execute on function public.terceros_puede_leer() from public, anon;
grant execute on function public.terceros_puede_leer() to authenticated;

-- ============ 5) Triggers ============
-- Prepara el tercero: documento, nombres, correo y país. Invoker: solo lee
-- la propia fila e instalacion, que todo miembro lee; no gasta números de
-- una serie ni lee tablas de otros módulos.
create or replace function public.terceros_preparar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_dv_texto smallint;
  v_dv smallint;
begin
  -- 1.1) Un cambio de tipo o número que trae el DV de la fila leída: ese DV
  -- era del número anterior. Se anula y se recalcula
  if tg_op = 'UPDATE'
     and (new.tipo_documento is distinct from old.tipo_documento or new.numero_documento is distinct from old.numero_documento)
     and new.digito_verificacion is not distinct from old.digito_verificacion then
    new.digito_verificacion := null;
  end if;

  -- 1.2) DV escrito tras guion en un NIT, y el número normalizado
  if new.tipo_documento = 'nit' then
    v_dv_texto := substring(upper(new.numero_documento) from '-[[:space:]]*([0-9])[[:space:]]*$')::smallint;
  end if;
  new.numero_documento := public.terceros_normalizar_numero(new.tipo_documento, new.numero_documento);

  -- 1.3) El DV del texto se compara siempre con el calculado y con el que
  -- llegó aparte
  if v_dv_texto is not null then
    v_dv := public.terceros_dv(new.numero_documento);
    if v_dv is distinct from v_dv_texto
       or (new.digito_verificacion is not null and new.digito_verificacion <> v_dv_texto) then
      raise exception 'terceros: el dígito de verificación no corresponde al NIT' using errcode = '23514', hint = 'terceros_dv';
    end if;
    new.digito_verificacion := v_dv_texto;
  end if;

  -- 1.4) Un NIT sin DV lo calcula; en otro tipo no lo toca (lo rechaza el check)
  if new.tipo_documento = 'nit' and new.digito_verificacion is null then
    new.digito_verificacion := public.terceros_dv(new.numero_documento);
  end if;

  -- 2) Nombres sin espacios en los extremos ni repetidos; vacío es null
  new.razon_social := nullif(btrim(regexp_replace(new.razon_social, '[[:space:]]+', ' ', 'g')), '');
  new.nombres := nullif(btrim(regexp_replace(new.nombres, '[[:space:]]+', ' ', 'g')), '');
  new.apellidos := nullif(btrim(regexp_replace(new.apellidos, '[[:space:]]+', ' ', 'g')), '');
  new.nombre_comercial := nullif(btrim(regexp_replace(new.nombre_comercial, '[[:space:]]+', ' ', 'g')), '');

  -- 3) Correo en minúsculas; contacto y dirección sin espacios en los extremos
  new.email := nullif(lower(btrim(new.email)), '');
  new.telefono := nullif(btrim(new.telefono), '');
  new.direccion := nullif(btrim(new.direccion), '');
  new.municipio := nullif(btrim(new.municipio), '');
  new.codigo_municipio := nullif(btrim(new.codigo_municipio), '');

  -- 4) País en mayúsculas; nulo, el de la instalación
  new.pais := nullif(upper(btrim(new.pais)), '');
  if new.pais is null then
    select i.pais into new.pais from public.instalacion i where i.id = 1;
  end if;
  return new;
end;
$$;

revoke execute on function public.terceros_preparar() from public, anon, authenticated, service_role;

create or replace function public.terceros_contacto_preparar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  new.nombre := btrim(regexp_replace(new.nombre, '[[:space:]]+', ' ', 'g'));
  new.cargo := nullif(btrim(new.cargo), '');
  new.email := nullif(lower(btrim(new.email)), '');
  new.telefono := nullif(btrim(new.telefono), '');
  return new;
end;
$$;

revoke execute on function public.terceros_contacto_preparar() from public, anon, authenticated, service_role;

-- Historial: en un cambio, solo los campos que cambian, sin updated_at,
-- updated_by, creado_via ni las generadas del tercero; cada lado recortado
-- a 2 KB. Supresión (Ley 1581, como crm_registrar_cambio): borrar un
-- tercero borra todo su historial y deja una sola fila delete sin datos;
-- borrar un contacto, lo mismo con las filas de ese contacto. Un hijo
-- borrado en cascada cuyo tercero ya no existe no escribe nada, corra antes
-- o después que el del tercero. Un rol o un vínculo borrados dejan su fila
-- con antes (no tienen datos de personas). security definer: la API no
-- tiene insert sobre terceros_cambios.
create or replace function public.terceros_registrar_cambio()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_entidad text;
  v_fila jsonb;
  v_tercero uuid;
  v_entidad_id text;
  v_antes jsonb;
  v_despues jsonb;
  v_campos text[];
  v_quitar text[] := array['updated_at', 'updated_by', 'creado_via'];
begin
  v_entidad := case tg_table_name when 'terceros' then 'tercero' when 'terceros_roles' then 'rol'
                                  when 'terceros_contactos' then 'contacto' else 'vinculo' end;
  if v_entidad = 'tercero' then
    v_quitar := v_quitar || array['nombre', 'nombre_normalizado'];
  end if;
  if tg_op in ('UPDATE', 'DELETE') then v_antes := to_jsonb(old) - v_quitar; end if;
  if tg_op in ('INSERT', 'UPDATE') then v_despues := to_jsonb(new) - v_quitar; end if;
  v_fila := coalesce(v_despues, v_antes);
  v_tercero := (v_fila ->> case when v_entidad = 'tercero' then 'id' else 'tercero_id' end)::uuid;
  v_entidad_id := v_fila ->> case v_entidad when 'tercero' then 'id' when 'contacto' then 'id'
                                            when 'rol' then 'rol' else 'cuenta_id' end;

  if tg_op = 'DELETE' then
    if v_entidad = 'tercero' then
      delete from public.terceros_cambios c where c.tercero_id = v_tercero;
      insert into public.terceros_cambios (tercero_id, entidad, entidad_id, operacion, campos, antes, despues, autor_id)
      values (v_tercero, 'tercero', v_entidad_id, 'delete', '{}', null, null, auth.uid());
      return null;
    end if;
    if not exists (select 1 from public.terceros t where t.id = v_tercero) then
      return null;
    end if;
    if v_entidad = 'contacto' then
      delete from public.terceros_cambios c
       where c.tercero_id = v_tercero and c.entidad = 'contacto' and c.entidad_id = v_entidad_id;
      insert into public.terceros_cambios (tercero_id, entidad, entidad_id, operacion, campos, antes, despues, autor_id)
      values (v_tercero, 'contacto', v_entidad_id, 'delete', '{}', null, null, auth.uid());
      return null;
    end if;
  end if;

  if tg_op = 'UPDATE' then
    select array_agg(k order by k) into v_campos
      from jsonb_object_keys(v_despues) k
     where (v_despues -> k) is distinct from (v_antes -> k);
    if v_campos is null then return null; end if;
    select jsonb_object_agg(k, v_antes -> k), jsonb_object_agg(k, v_despues -> k)
      into v_antes, v_despues
      from unnest(v_campos) k;
  else
    select array_agg(k order by k) into v_campos from jsonb_object_keys(v_fila) k;
  end if;

  if octet_length(v_antes::text) > 2048 then
    v_antes := jsonb_build_object('_recortado', left(v_antes::text, 500));
  end if;
  if octet_length(v_despues::text) > 2048 then
    v_despues := jsonb_build_object('_recortado', left(v_despues::text, 500));
  end if;

  insert into public.terceros_cambios (tercero_id, entidad, entidad_id, operacion, campos, antes, despues, autor_id)
  values (v_tercero, v_entidad, v_entidad_id, lower(tg_op), coalesce(v_campos, '{}'), v_antes, v_despues, auth.uid());
  return null;
end;
$$;

revoke execute on function public.terceros_registrar_cambio() from public, anon, authenticated, service_role;

-- Referencias desde los documentos (las pone terceros_aplicar_referencia).
-- En el alta copia nombre e identificación del tercero ignorando lo que
-- mande el cliente; en un cambio, solo si cambia tercero_id o si llega
-- tercero_nombre nulo (la forma de refrescar la copia); si no, conserva las
-- copias de antes. Sin tercero (referencia opcional) las copias son nulas.
-- Rechaza un tercero archivado en el alta o al cambiar de tercero. Fuera de
-- borrador la copia no cambia en una tabla con máquina de estados (09c):
-- zy_estados_guardia solo protege el estado y el borrado. Lee con los
-- permisos de quien escribe (terceros_puede_leer); estados_entidades y
-- estados los lee todo authenticated. Sin bloqueo de fila: la copia es una
-- foto.
create or replace function public.terceros_referencia_preparar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_copiar boolean;
  t record;
begin
  v_copiar := tg_op = 'INSERT' or new.tercero_id is distinct from old.tercero_id
              or (new.tercero_nombre is null and new.tercero_id is not null);

  if tg_op = 'UPDATE' and v_copiar
     and exists (select 1 from public.estados_entidades e where e.tabla = tg_relid)
     and not exists (select 1 from public.estados_entidades e
                       join public.estados s on s.entidad = e.entidad
                      where e.tabla = tg_relid and s.clave = to_jsonb(old) ->> 'estado' and s.categoria = 'borrador') then
    raise exception 'terceros: el tercero de un documento fuera de borrador no cambia' using errcode = '42501', hint = 'terceros_referencia_cerrada';
  end if;

  if not v_copiar then
    new.tercero_nombre := old.tercero_nombre;
    new.tercero_tipo_documento := old.tercero_tipo_documento;
    new.tercero_numero_documento := old.tercero_numero_documento;
    new.tercero_dv := old.tercero_dv;
  elsif new.tercero_id is null then
    new.tercero_nombre := null;
    new.tercero_tipo_documento := null;
    new.tercero_numero_documento := null;
    new.tercero_dv := null;
  else
    select x.nombre, x.tipo_documento, x.numero_documento, x.digito_verificacion, x.archivado_en into t
      from public.terceros x where x.id = new.tercero_id;
    if not found then
      raise exception 'terceros: el tercero no existe' using errcode = '23503', hint = 'terceros_no_existe';
    end if;
    if t.archivado_en is not null and (tg_op = 'INSERT' or new.tercero_id is distinct from old.tercero_id) then
      raise exception 'terceros: el tercero está archivado' using errcode = '23514', hint = 'terceros_archivado';
    end if;
    new.tercero_nombre := t.nombre;
    new.tercero_tipo_documento := t.tipo_documento;
    new.tercero_numero_documento := t.numero_documento;
    new.tercero_dv := t.digito_verificacion;
  end if;
  return new;
end;
$$;

revoke execute on function public.terceros_referencia_preparar() from public, anon, authenticated, service_role;

-- Los BEFORE de cada tabla van antes de zz_contrato_sellar (orden por nombre)
drop trigger if exists terceros_preparar on public.terceros;
create trigger terceros_preparar before insert or update on public.terceros
  for each row execute function public.terceros_preparar();
drop trigger if exists terceros_registrar_cambio on public.terceros;
create trigger terceros_registrar_cambio after insert or update or delete on public.terceros
  for each row execute function public.terceros_registrar_cambio();
-- El borrado físico (administrador, sin documentos) queda también en la auditoría
drop trigger if exists auditar_cambio on public.terceros;
create trigger auditar_cambio after delete on public.terceros
  for each row execute function public.auditar_cambio();

drop trigger if exists terceros_registrar_cambio on public.terceros_roles;
create trigger terceros_registrar_cambio after insert or update or delete on public.terceros_roles
  for each row execute function public.terceros_registrar_cambio();

drop trigger if exists terceros_contacto_preparar on public.terceros_contactos;
create trigger terceros_contacto_preparar before insert or update on public.terceros_contactos
  for each row execute function public.terceros_contacto_preparar();
drop trigger if exists terceros_registrar_cambio on public.terceros_contactos;
create trigger terceros_registrar_cambio after insert or update or delete on public.terceros_contactos
  for each row execute function public.terceros_registrar_cambio();

-- ============ 6) Búsqueda, importación y exportación ============
-- security invoker: la RLS de quien llama decide qué filas ve. Devuelve la
-- fila entera (fila public.terceros): una columna nueva en un 25c no obliga
-- a recrear la función. Escapa \ % _; busca en nombre, nombre comercial y
-- correo, y como prefijo del número con las dos normalizaciones (la de un
-- NIT separa el DV tras el guion: «900.123.456-8» encuentra 900123456). Un
-- término vacío o de solo separadores no filtra. p_rol filtra; p_preferir
-- solo ordena primero a los que tienen ese rol. Número exacto primero. Tope
-- de 200 por página.
create or replace function public.terceros_buscar(
  p_q text default null,
  p_rol text default null,
  p_preferir text default null,
  p_naturaleza text default null,
  p_archivados boolean default false,
  p_limite int default 50,
  p_desde int default 0
)
returns table (fila public.terceros, roles text[], total bigint)
language plpgsql stable security invoker set search_path = public, pg_temp as $$
begin
  if (p_rol is not null and p_rol not in ('cliente', 'proveedor'))
     or (p_preferir is not null and p_preferir not in ('cliente', 'proveedor')) then
    raise exception 'terceros: el rol es cliente o proveedor' using errcode = '22023', hint = 'terceros_rol';
  end if;
  return query
  with x as (
    select nullif(btrim(p_q), '') as q,
           public.terceros_normalizar_numero('cc', p_q) as num_cc,
           public.terceros_normalizar_numero('nit', p_q) as num_nit
  ),
  b as (
    select case when x.q is null or (x.num_cc is null and x.num_nit is null and x.q !~ '[[:alnum:]]') then null
                else '%' || replace(replace(replace(x.q, '\', '\\'), '%', '\%'), '_', '\_') || '%' end as patron,
           replace(replace(replace(x.num_cc, '\', '\\'), '%', '\%'), '_', '\_') || '%' as prefijo_cc,
           replace(replace(replace(x.num_nit, '\', '\\'), '%', '\%'), '_', '\_') || '%' as prefijo_nit,
           x.num_cc, x.num_nit
      from x
  )
  select t,
         array(select r.rol from public.terceros_roles r where r.tercero_id = t.id order by r.rol),
         count(*) over ()
    from public.terceros t, b
   where (b.patron is null
          or t.nombre ilike b.patron or t.nombre_comercial ilike b.patron or t.email ilike b.patron
          or t.numero_documento like b.prefijo_cc or t.numero_documento like b.prefijo_nit)
     and (p_rol is null or exists (select 1 from public.terceros_roles r where r.tercero_id = t.id and r.rol = p_rol))
     and (p_naturaleza is null or t.naturaleza = p_naturaleza)
     and (coalesce(p_archivados, false) or t.archivado_en is null)
   -- coalesce: con una sola normalización la otra es null y un null en desc
   -- iría primero
   order by (b.patron is not null and coalesce(t.numero_documento in (b.num_cc, b.num_nit), false)) desc,
            (p_preferir is not null
             and exists (select 1 from public.terceros_roles r where r.tercero_id = t.id and r.rol = p_preferir)) desc,
            t.nombre, t.id
   limit least(greatest(coalesce(p_limite, 50), 1), 200)
  offset greatest(coalesce(p_desde, 0), 0);
end;
$$;

revoke execute on function public.terceros_buscar(text, text, text, text, boolean, int, int) from public, anon;
grant execute on function public.terceros_buscar(text, text, text, text, boolean, int, int) to authenticated;

-- Importación por lotes (hasta 500 filas ya mapeadas por el navegador).
-- security invoker: escribe lo mismo que el formulario, por la misma RLS.
-- Empareja por tipo y número normalizado (archivados incluidos); sin
-- documento la fila es un error. Una clave ausente no cambia lo guardado;
-- un rol presente se asegura y actualiza sus datos, uno ausente no se
-- quita. Repetidos del lote son error y no se escriben. Antes del bucle
-- toma un bloqueo asesor por cada documento, en orden: dos importaciones
-- con filas comunes se serializan sin cruzarse y la segunda actualiza la
-- fila de la primera. sin_cambio compara los valores ya normalizados como
-- los deja terceros_preparar. Avisos que no impiden escribir: el mismo
-- número con otro tipo y el DV pegado (nunca se separa solo). Cada fila en
-- su propio bloque. Con p_simular todo se deshace al final; sin simular
-- deja una fila terceros.importar en la auditoría.
create or replace function public.terceros_importar(p_filas jsonb, p_simular boolean default true)
returns jsonb language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  v_simular boolean := coalesce(p_simular, true);
  v_repetidos jsonb;
  v_conteo jsonb := jsonb_build_object('crear', 0, 'actualizar', 0, 'sin_cambio', 0, 'error', 0);
  v_filas jsonb := '[]'::jsonb;
  v_pais text;
  e record;
  k record;
  v_ter public.terceros;
  v_nuevo public.terceros;
  v_rol public.terceros_roles;
  v_datos jsonb;
  v_tipo text;
  v_num text;
  v_dv smallint;
  v_dv_texto smallint;
  v_dv_aparte smallint;
  v_id uuid;
  v_accion text;
  v_cambia boolean;
  v_errores jsonb;
  v_avisos jsonb;
  v_n int;
  v_msg text;
  v_pista text;
  v_estado text;
  v_restriccion text;
begin
  -- Editar y leer: sin lectura no vería los terceros con los que empareja
  if not (public.has_perm('edit_terceros') and public.terceros_puede_leer()) then
    raise exception 'terceros: no tienes permiso para importar' using errcode = '42501', hint = 'terceros_importar';
  end if;
  if p_filas is null or jsonb_typeof(p_filas) <> 'array' or jsonb_array_length(p_filas) > 500 then
    raise exception 'terceros: un lote es una lista de hasta 500 filas' using errcode = '22023', hint = 'terceros_importar_lote';
  end if;
  select i.pais into v_pais from public.instalacion i where i.id = 1;

  -- Repetidos por tipo y número normalizado
  with x as (
    select a.o::int as i, coalesce(a.v ->> 'fila', a.o::text) as fila, d.tipo || ':' || d.num as clave
      from jsonb_array_elements(p_filas) with ordinality a(v, o)
      cross join lateral (select lower(btrim(a.v ->> 'tipo_documento')) as tipo) y
      cross join lateral (select y.tipo, public.terceros_normalizar_numero(y.tipo, a.v ->> 'numero_documento') as num) d
     where jsonb_typeof(a.v) = 'object'
  ),
  r as (
    select x.clave, string_agg(x.fila, ', ' order by x.i) as filas
      from x where x.clave is not null group by x.clave having count(*) > 1
  )
  select coalesce(jsonb_object_agg(x.i::text, r.filas), '{}'::jsonb) into v_repetidos
    from x join r on r.clave = x.clave;

  -- Un bloqueo asesor por documento, en orden, antes del bucle
  for k in
    select distinct d.tipo, d.num
      from jsonb_array_elements(p_filas) a(v)
      cross join lateral (select lower(btrim(a.v ->> 'tipo_documento')) as tipo) y
      cross join lateral (select y.tipo, public.terceros_normalizar_numero(y.tipo, a.v ->> 'numero_documento') as num) d
     where jsonb_typeof(a.v) = 'object' and d.tipo is not null and d.num is not null
     order by d.tipo, d.num
  loop
    perform pg_advisory_xact_lock(hashtext('terceros.documento'), hashtext(k.tipo || ':' || k.num));
  end loop;

  begin
    for e in select a.o::int as i, a.v as f from jsonb_array_elements(p_filas) with ordinality a(v, o) order by a.o loop
      v_id := null;
      v_accion := null;
      v_cambia := false;
      v_errores := '[]'::jsonb;
      v_avisos := '[]'::jsonb;
      if jsonb_typeof(e.f) <> 'object' then
        v_accion := 'error';
        v_errores := jsonb_build_array(jsonb_build_object('pista', 'terceros_importar_fila', 'mensaje', 'la fila no es un objeto'));
      elsif v_repetidos ? e.i::text then
        v_accion := 'error';
        v_errores := jsonb_build_array(jsonb_build_object('pista', 'terceros_importar_repetido',
                                                          'mensaje', 'repetido en las filas ' || (v_repetidos ->> e.i::text)));
      else
        begin
          v_tipo := lower(btrim(e.f ->> 'tipo_documento'));
          v_num := public.terceros_normalizar_numero(v_tipo, e.f ->> 'numero_documento');
          if v_tipo is null or v_num is null then
            raise exception 'terceros: el tipo y el número de documento son obligatorios'
              using errcode = '23502', hint = 'terceros_importar_documento';
          end if;

          -- DV: el del texto tras guion y el de la columna tienen que ser el
          -- calculado; solo el NIT lo lleva
          v_dv := null;
          v_dv_texto := null;
          v_dv_aparte := nullif(btrim(e.f ->> 'digito_verificacion'), '')::smallint;
          if v_tipo = 'nit' then
            v_dv := public.terceros_dv(v_num);
            v_dv_texto := substring(upper(e.f ->> 'numero_documento') from '-[[:space:]]*([0-9])[[:space:]]*$')::smallint;
            if (v_dv_texto is not null and v_dv_texto is distinct from v_dv)
               or (v_dv_aparte is not null and v_dv_aparte is distinct from v_dv) then
              raise exception 'terceros: el dígito de verificación no corresponde al NIT' using errcode = '23514', hint = 'terceros_dv';
            end if;
          elsif v_dv_aparte is not null then
            raise exception 'terceros: solo el NIT lleva dígito de verificación' using errcode = '23514', hint = 'terceros_dv';
          end if;

          if exists (select 1 from public.terceros t where t.numero_documento = v_num and t.tipo_documento <> v_tipo) then
            v_avisos := v_avisos || jsonb_build_array(jsonb_build_object('pista', 'terceros_mismo_numero',
                                                                         'mensaje', 'el número ya existe con otro tipo de documento'));
          end if;
          if v_tipo = 'nit' and v_dv_texto is null and v_dv_aparte is null and v_num ~ '^[89][0-9]{9}$'
             and public.terceros_dv(left(v_num, 9)) = right(v_num, 1)::smallint then
            v_avisos := v_avisos || jsonb_build_array(jsonb_build_object('pista', 'terceros_dv_pegado',
                                                                         'mensaje', '¿el número trae el DV pegado?'));
          end if;

          v_ter := null;
          select * into v_ter from public.terceros t where t.tipo_documento = v_tipo and t.numero_documento = v_num;

          -- Lo que quedaría guardado, normalizado como terceros_preparar
          v_nuevo := v_ter;
          if v_ter.id is null then
            v_nuevo.regimen_simple := false;
            v_nuevo.gran_contribuyente := false;
            v_nuevo.autorretenedor := false;
            v_nuevo.pais := v_pais;
          end if;
          if (e.f ->> 'naturaleza') is not null then v_nuevo.naturaleza := lower(btrim(e.f ->> 'naturaleza')); end if;
          if e.f ? 'razon_social' then
            v_nuevo.razon_social := nullif(btrim(regexp_replace(e.f ->> 'razon_social', '[[:space:]]+', ' ', 'g')), '');
          end if;
          if e.f ? 'nombres' then
            v_nuevo.nombres := nullif(btrim(regexp_replace(e.f ->> 'nombres', '[[:space:]]+', ' ', 'g')), '');
          end if;
          if e.f ? 'apellidos' then
            v_nuevo.apellidos := nullif(btrim(regexp_replace(e.f ->> 'apellidos', '[[:space:]]+', ' ', 'g')), '');
          end if;
          if e.f ? 'nombre_comercial' then
            v_nuevo.nombre_comercial := nullif(btrim(regexp_replace(e.f ->> 'nombre_comercial', '[[:space:]]+', ' ', 'g')), '');
          end if;
          if e.f ? 'email' then v_nuevo.email := nullif(lower(btrim(e.f ->> 'email')), ''); end if;
          if e.f ? 'telefono' then v_nuevo.telefono := nullif(btrim(e.f ->> 'telefono'), ''); end if;
          if e.f ? 'direccion' then v_nuevo.direccion := nullif(btrim(e.f ->> 'direccion'), ''); end if;
          if e.f ? 'municipio' then v_nuevo.municipio := nullif(btrim(e.f ->> 'municipio'), ''); end if;
          if e.f ? 'codigo_municipio' then v_nuevo.codigo_municipio := nullif(btrim(e.f ->> 'codigo_municipio'), ''); end if;
          if e.f ? 'pais' then v_nuevo.pais := coalesce(nullif(upper(btrim(e.f ->> 'pais')), ''), v_pais); end if;
          if e.f ? 'notas' then v_nuevo.notas := e.f ->> 'notas'; end if;
          if e.f ? 'responsable_iva' then v_nuevo.responsable_iva := (e.f ->> 'responsable_iva')::boolean; end if;
          if (e.f ->> 'regimen_simple') is not null then v_nuevo.regimen_simple := (e.f ->> 'regimen_simple')::boolean; end if;
          if (e.f ->> 'gran_contribuyente') is not null then
            v_nuevo.gran_contribuyente := (e.f ->> 'gran_contribuyente')::boolean;
          end if;
          if (e.f ->> 'autorretenedor') is not null then v_nuevo.autorretenedor := (e.f ->> 'autorretenedor')::boolean; end if;
          if (e.f ->> 'archivado') is not null then
            v_nuevo.archivado_en := case when (e.f ->> 'archivado')::boolean then coalesce(v_ter.archivado_en, now()) end;
          end if;

          if v_ter.id is null then
            insert into public.terceros (naturaleza, tipo_documento, numero_documento, digito_verificacion, razon_social, nombres,
                                         apellidos, nombre_comercial, responsable_iva, regimen_simple, gran_contribuyente,
                                         autorretenedor, email, telefono, direccion, municipio, codigo_municipio, pais, notas,
                                         archivado_en, creado_via)
            values (v_nuevo.naturaleza, v_tipo, v_num, v_dv, v_nuevo.razon_social, v_nuevo.nombres,
                    v_nuevo.apellidos, v_nuevo.nombre_comercial, v_nuevo.responsable_iva, v_nuevo.regimen_simple,
                    v_nuevo.gran_contribuyente, v_nuevo.autorretenedor, v_nuevo.email, v_nuevo.telefono, v_nuevo.direccion,
                    v_nuevo.municipio, v_nuevo.codigo_municipio, v_nuevo.pais, v_nuevo.notas, v_nuevo.archivado_en,
                    'importacion')
            returning id into v_id;
            v_accion := 'crear';
          else
            v_id := v_ter.id;
            if (v_nuevo.naturaleza, v_nuevo.razon_social, v_nuevo.nombres, v_nuevo.apellidos, v_nuevo.nombre_comercial,
                v_nuevo.responsable_iva, v_nuevo.regimen_simple, v_nuevo.gran_contribuyente, v_nuevo.autorretenedor,
                v_nuevo.email, v_nuevo.telefono, v_nuevo.direccion, v_nuevo.municipio, v_nuevo.codigo_municipio,
                v_nuevo.pais, v_nuevo.notas, v_nuevo.archivado_en)
               is distinct from
               (v_ter.naturaleza, v_ter.razon_social, v_ter.nombres, v_ter.apellidos, v_ter.nombre_comercial,
                v_ter.responsable_iva, v_ter.regimen_simple, v_ter.gran_contribuyente, v_ter.autorretenedor,
                v_ter.email, v_ter.telefono, v_ter.direccion, v_ter.municipio, v_ter.codigo_municipio,
                v_ter.pais, v_ter.notas, v_ter.archivado_en) then
              update public.terceros t
                 set naturaleza = v_nuevo.naturaleza, razon_social = v_nuevo.razon_social, nombres = v_nuevo.nombres,
                     apellidos = v_nuevo.apellidos, nombre_comercial = v_nuevo.nombre_comercial,
                     responsable_iva = v_nuevo.responsable_iva, regimen_simple = v_nuevo.regimen_simple,
                     gran_contribuyente = v_nuevo.gran_contribuyente, autorretenedor = v_nuevo.autorretenedor,
                     email = v_nuevo.email, telefono = v_nuevo.telefono, direccion = v_nuevo.direccion,
                     municipio = v_nuevo.municipio, codigo_municipio = v_nuevo.codigo_municipio, pais = v_nuevo.pais,
                     notas = v_nuevo.notas, archivado_en = v_nuevo.archivado_en
               where t.id = v_id;
              get diagnostics v_n = row_count;
              if v_n = 0 then
                raise exception 'terceros: no se pudo actualizar el tercero' using errcode = '42501', hint = 'terceros_importar';
              end if;
              v_cambia := true;
            end if;
          end if;

          -- Roles presentes: {cliente: {condicion_pago_dias, moneda}, proveedor: {…}}
          if e.f ? 'roles' and jsonb_typeof(e.f -> 'roles') <> 'null' then
            if jsonb_typeof(e.f -> 'roles') <> 'object' then
              raise exception 'terceros: roles va como objeto por rol' using errcode = '22023', hint = 'terceros_rol';
            end if;
            for k in select r.key, r.value from jsonb_each(e.f -> 'roles') r order by r.key loop
              if k.key not in ('cliente', 'proveedor') then
                raise exception 'terceros: el rol es cliente o proveedor' using errcode = '22023', hint = 'terceros_rol';
              end if;
              continue when jsonb_typeof(k.value) = 'null' or k.value = 'false'::jsonb;
              v_datos := case when jsonb_typeof(k.value) = 'object' then k.value else '{}'::jsonb end;
              v_rol := null;
              select * into v_rol from public.terceros_roles r where r.tercero_id = v_id and r.rol = k.key;
              if v_rol.tercero_id is null then
                insert into public.terceros_roles (tercero_id, rol, condicion_pago_dias, moneda, creado_via)
                values (v_id, k.key, (v_datos ->> 'condicion_pago_dias')::smallint, nullif(btrim(v_datos ->> 'moneda'), ''),
                        'importacion');
                v_cambia := true;
              elsif (v_datos ? 'condicion_pago_dias'
                     and (v_datos ->> 'condicion_pago_dias')::smallint is distinct from v_rol.condicion_pago_dias)
                    or (v_datos ? 'moneda' and nullif(btrim(v_datos ->> 'moneda'), '') is distinct from v_rol.moneda) then
                update public.terceros_roles r
                   set condicion_pago_dias = case when v_datos ? 'condicion_pago_dias'
                                                  then (v_datos ->> 'condicion_pago_dias')::smallint else r.condicion_pago_dias end,
                       moneda = case when v_datos ? 'moneda' then nullif(btrim(v_datos ->> 'moneda'), '') else r.moneda end
                 where r.tercero_id = v_id and r.rol = k.key;
                get diagnostics v_n = row_count;
                if v_n = 0 then
                  raise exception 'terceros: no se pudo actualizar el rol' using errcode = '42501', hint = 'terceros_importar';
                end if;
                v_cambia := true;
              end if;
            end loop;
          end if;

          if v_accion is null then
            v_accion := case when v_cambia then 'actualizar' else 'sin_cambio' end;
          end if;
        exception when others then
          get stacked diagnostics v_msg = message_text, v_pista = pg_exception_hint, v_estado = returned_sqlstate,
                                  v_restriccion = constraint_name;
          v_accion := 'error';
          v_id := null;
          v_avisos := '[]'::jsonb;
          v_errores := jsonb_build_array(jsonb_build_object('pista', coalesce(nullif(v_pista, ''), nullif(v_restriccion, ''), v_estado),
                                                            'mensaje', v_msg));
        end;
      end if;

      v_conteo := jsonb_set(v_conteo, array[v_accion], to_jsonb((v_conteo ->> v_accion)::int + 1));
      v_filas := v_filas || jsonb_build_array(jsonb_build_object(
        'fila', case when jsonb_typeof(e.f) = 'object' and e.f ? 'fila' then e.f -> 'fila' else to_jsonb(e.i) end,
        'accion', v_accion,
        'id', case when v_simular and v_accion = 'crear' then null else v_id end,
        'errores', v_errores,
        'avisos', v_avisos));
    end loop;

    if v_simular then
      raise exception 'terceros: simulacro' using errcode = 'PPSIM';
    end if;
  exception when sqlstate 'PPSIM' then
    null;
  end;

  if not v_simular then
    insert into public.audit_log (user_id, action, detail, entity, origen)
    values (auth.uid(), 'terceros.importar',
            format('Importó un lote: %s creados, %s actualizados, %s sin cambio, %s con error',
                   v_conteo ->> 'crear', v_conteo ->> 'actualizar', v_conteo ->> 'sin_cambio', v_conteo ->> 'error'),
            'terceros', 'cliente');
  end if;
  return v_conteo || jsonb_build_object('filas', v_filas);
end;
$$;

revoke execute on function public.terceros_importar(jsonb, boolean) from public, anon;
grant execute on function public.terceros_importar(jsonb, boolean) to authenticated;

-- Exportación, como crm_exportar (21c): exige exportar_terceros, lee con la
-- RLS de quien exporta por terceros_buscar de 200 en 200, devuelve un solo
-- jsonb ({total, filas}, fuera del «Max rows» de PostgREST) con los roles de
-- cada tercero, se niega con más de 10 000 (el tope del importador: el
-- archivo es reimportable entero) o si la lista cambia entre páginas, y
-- deja la fila terceros.exportar en audit_log en la misma transacción. El
-- permiso gobierna la exportación de la pantalla, no la lectura masiva por
-- la API (riesgo aceptado en esta versión). Sin contactos.
create or replace function public.terceros_exportar(
  p_q text default null,
  p_rol text default null,
  p_naturaleza text default null,
  p_archivados boolean default false
)
returns jsonb
language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  v_total bigint;
  v_filas jsonb := '[]'::jsonb;
begin
  if not public.has_perm('exportar_terceros') then
    raise exception 'terceros: no tienes permiso para exportar' using errcode = '42501', hint = 'terceros_exportar';
  end if;

  select b.total into v_total
    from public.terceros_buscar(p_q, p_rol, null, p_naturaleza, p_archivados, 1, 0) b;
  v_total := coalesce(v_total, 0);
  if v_total > 10000 then
    raise exception 'terceros: más de 10 000 terceros para exportar' using errcode = '54000', hint = 'terceros_exportar_tope';
  end if;

  for i in 0 .. 49 loop
    exit when i * 200 >= v_total;
    v_filas := v_filas || coalesce((
      select jsonb_agg((to_jsonb(b.fila) - 'nombre_normalizado')
                       || jsonb_build_object('roles', (select coalesce(jsonb_agg(jsonb_build_object(
                                                                 'rol', r.rol, 'condicion_pago_dias', r.condicion_pago_dias,
                                                                 'moneda', r.moneda) order by r.rol), '[]'::jsonb)
                                                         from public.terceros_roles r where r.tercero_id = (b.fila).id))
                       order by b.ordinality)
        from public.terceros_buscar(p_q, p_rol, null, p_naturaleza, p_archivados, 200, i * 200) with ordinality b), '[]'::jsonb);
  end loop;

  if jsonb_array_length(v_filas) <> v_total then
    raise exception 'terceros: la lista cambió durante la exportación' using errcode = '40001', hint = 'terceros_exportar_cambio';
  end if;

  insert into public.audit_log (user_id, action, detail, entity, origen)
  values (auth.uid(), 'terceros.exportar', 'Exportó ' || v_total || ' terceros', 'terceros', 'cliente');
  return jsonb_build_object('total', v_total, 'filas', v_filas);
end;
$$;

revoke execute on function public.terceros_exportar(text, text, text, boolean) from public, anon;
grant execute on function public.terceros_exportar(text, text, text, boolean) to authenticated;

-- ============ 7) Contrato de las referencias y rol a demanda ============
-- Toda tabla de Compras, Ventas o Facturación que nombre un tercero se crea
-- en su archivo y luego llama
--   select public.terceros_aplicar_referencia('public.<tabla>', '<modulo>');
-- (con p_obligatoria => false si el tercero es opcional). Antes de cualquier
-- alter calcula los nombres que va a crear y falla si alguno pasa de 63
-- bytes (Postgres lo truncaría en silencio) o choca con otro objeto, y si la
-- tabla ya tiene la referencia en el otro modo. Añade tercero_id y las
-- copias que falten, comprueba el tipo y la nulidad de las que estaban, pone
-- la llave restrict, el índice, el check de copias (opcional) y el trigger.
-- Solo la ejecuta el dueño (el instalador), como contrato_aplicar.
create or replace function public.terceros_aplicar_referencia(p_tabla regclass, p_modulo text, p_obligatoria boolean default true)
returns void language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  v_esquema text;
  v_nombre text;
  v_obligatoria boolean := coalesce(p_obligatoria, true);
  v_llave text;
  v_indice text;
  v_check text;
  v_nn boolean;
  v_falla text;
  c record;
begin
  select n.nspname, k.relname into v_esquema, v_nombre
    from pg_catalog.pg_class k join pg_catalog.pg_namespace n on n.oid = k.relnamespace
   where k.oid = p_tabla and k.relkind = 'r' and not k.relispartition;
  if v_nombre is null or v_esquema <> 'public' or v_nombre = 'terceros' or v_nombre like 'terceros\_%' then
    raise exception 'terceros_aplicar_referencia: % no es una tabla de documentos de public', p_tabla using errcode = '22023';
  end if;
  if p_modulo is null or p_modulo !~ '^[a-z0-9]+(-[a-z0-9]+)*$' or p_modulo in ('nucleo', 'terceros') then
    raise exception 'terceros_aplicar_referencia: módulo no válido: %', coalesce(p_modulo, 'null') using errcode = '22023';
  end if;

  -- Nombres derivados: todos antes de cualquier alter
  v_llave := v_nombre || '_tercero_id_fkey';
  v_indice := v_nombre || '_tercero_idx';
  v_check := v_nombre || '_tercero_copia_check';
  if octet_length(v_llave) > 63 or octet_length(v_indice) > 63 or octet_length(v_check) > 63 then
    raise exception 'terceros_aplicar_referencia: el nombre de la tabla % es demasiado largo para sus restricciones', v_nombre
      using errcode = '22023', hint = 'terceros_referencia_nombre';
  end if;
  if exists (select 1 from pg_catalog.pg_constraint k
              where k.conname in (v_llave, v_check) and k.connamespace = 'public'::pg_catalog.regnamespace
                and k.conrelid <> p_tabla)
     or exists (select 1 from pg_catalog.pg_class k
                 where k.relnamespace = 'public'::pg_catalog.regnamespace and k.relname in (v_llave, v_indice, v_check)
                   and not (k.relname = v_indice and k.relkind = 'i'
                            and exists (select 1 from pg_catalog.pg_index i where i.indexrelid = k.oid and i.indrelid = p_tabla))) then
    raise exception 'terceros_aplicar_referencia: un nombre derivado de % ya lo usa otro objeto', v_nombre
      using errcode = '22023', hint = 'terceros_referencia_nombre';
  end if;

  -- Modo: no pasa de opcional a obligatoria ni al revés
  select a.attnotnull into v_nn
    from pg_catalog.pg_attribute a
   where a.attrelid = p_tabla and a.attname = 'tercero_id' and not a.attisdropped;
  if found and v_nn <> v_obligatoria then
    raise exception 'terceros_aplicar_referencia: %.tercero_id ya existe en el otro modo (obligatoria u opcional)', v_nombre
      using errcode = '22023', hint = 'terceros_referencia_modo';
  end if;

  for c in
    select x.columna, x.tipo, x.copia_obligatoria and v_obligatoria as no_nula
      from (values ('tercero_id', 'uuid', true),
                   ('tercero_nombre', 'text', true),
                   ('tercero_tipo_documento', 'text', true),
                   ('tercero_numero_documento', 'text', true),
                   ('tercero_dv', 'smallint', false)) x(columna, tipo, copia_obligatoria)
  loop
    execute format('alter table %I.%I add column if not exists %I %s%s', v_esquema, v_nombre, c.columna, c.tipo,
                   case when c.no_nula then ' not null' else '' end);
    select string_agg(c.columna, '') into v_falla
      from pg_catalog.pg_attribute a
     where a.attrelid = p_tabla and a.attname = c.columna and not a.attisdropped
       and (pg_catalog.format_type(a.atttypid, a.atttypmod) <> c.tipo or a.attnotnull <> c.no_nula);
    if v_falla is not null then
      raise exception 'terceros_aplicar_referencia: %.% ya existe con otro tipo o con otra nulidad', v_nombre, c.columna
        using errcode = '22023', hint = 'terceros_referencia_modo';
    end if;
  end loop;

  execute format('alter table %I.%I drop constraint if exists %I', v_esquema, v_nombre, v_llave);
  execute format('alter table %I.%I add constraint %I foreign key (tercero_id) references public.terceros (id) on delete restrict',
                 v_esquema, v_nombre, v_llave);
  execute format('create index if not exists %I on %I.%I (tercero_id)', v_indice, v_esquema, v_nombre);
  if not v_obligatoria then
    execute format('alter table %I.%I drop constraint if exists %I', v_esquema, v_nombre, v_check);
    execute format('alter table %I.%I add constraint %I check ((tercero_id is null) = (tercero_nombre is null)'
                   || ' and (tercero_id is null) = (tercero_tipo_documento is null)'
                   || ' and (tercero_id is null) = (tercero_numero_documento is null))',
                   v_esquema, v_nombre, v_check);
  end if;
  execute format('drop trigger if exists %I on %I.%I', 'terceros_referencia_preparar', v_esquema, v_nombre);
  execute format('create trigger %I before insert or update on %I.%I for each row execute function public.terceros_referencia_preparar()',
                 'terceros_referencia_preparar', v_esquema, v_nombre);
end;
$$;

revoke execute on function public.terceros_aplicar_referencia(regclass, text, boolean) from public, anon, authenticated, service_role;

-- Rol a demanda (decisión 9.7): lo llama la función security definer que
-- publica el documento de Compras o Ventas, en su transacción y después de
-- comprobar su propio permiso; corre como el dueño, así que escribe el rol
-- aunque quien publica no tenga edit_terceros. Al publicar y no al crear el
-- borrador. Deja su fila insert en el historial con el autor de la sesión.
create or replace function public.terceros_rol_asegurar(p_tercero uuid, p_rol text)
returns void language plpgsql security invoker set search_path = public, pg_temp as $$
begin
  insert into public.terceros_roles (tercero_id, rol, creado_via) values (p_tercero, p_rol, 'regla')
  on conflict do nothing;
end;
$$;

revoke execute on function public.terceros_rol_asegurar(uuid, text) from public, anon, authenticated, service_role;

-- ============ 8) RLS, grants y políticas ============
alter table public.terceros enable row level security;
alter table public.terceros_roles enable row level security;
alter table public.terceros_contactos enable row level security;
alter table public.terceros_cambios enable row level security;

revoke all on table public.terceros, public.terceros_roles, public.terceros_contactos, public.terceros_cambios
  from anon, authenticated, service_role;

-- De tabla: el insert incluye id, que manda el alta idempotente (altas.ts)
grant select, insert, update, delete on table public.terceros, public.terceros_roles, public.terceros_contactos to authenticated;
grant select on table public.terceros_cambios to authenticated;
-- Sin truncate: no dispara los triggers de fila (historial y auditoría)
grant select, insert, update, delete on table public.terceros, public.terceros_roles, public.terceros_contactos to service_role;
grant select on table public.terceros_cambios to service_role;

-- Tercero: leer con terceros_puede_leer, escribir con edit_terceros y
-- lectura (los triggers invoker validan con lo que ve quien escribe),
-- borrar solo un administrador (las llaves restrict de los documentos
-- frenan lo que está en uso; lo normal es archivar)
drop policy if exists terceros_select on public.terceros;
create policy terceros_select on public.terceros
  for select to authenticated using ((select public.terceros_puede_leer()));
drop policy if exists terceros_insert on public.terceros;
create policy terceros_insert on public.terceros
  for insert to authenticated
  with check ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()));
drop policy if exists terceros_update on public.terceros;
create policy terceros_update on public.terceros
  for update to authenticated
  using ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()))
  with check ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()));
drop policy if exists terceros_delete on public.terceros;
create policy terceros_delete on public.terceros
  for delete to authenticated using ((select public.is_admin()));

-- Roles y contactos: son parte del tercero; quien lo edita los pone y los quita
drop policy if exists terceros_roles_select on public.terceros_roles;
create policy terceros_roles_select on public.terceros_roles
  for select to authenticated using ((select public.terceros_puede_leer()));
drop policy if exists terceros_roles_insert on public.terceros_roles;
create policy terceros_roles_insert on public.terceros_roles
  for insert to authenticated
  with check ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()));
drop policy if exists terceros_roles_update on public.terceros_roles;
create policy terceros_roles_update on public.terceros_roles
  for update to authenticated
  using ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()))
  with check ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()));
drop policy if exists terceros_roles_delete on public.terceros_roles;
create policy terceros_roles_delete on public.terceros_roles
  for delete to authenticated using ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()));

drop policy if exists terceros_contactos_select on public.terceros_contactos;
create policy terceros_contactos_select on public.terceros_contactos
  for select to authenticated using ((select public.terceros_puede_leer()));
drop policy if exists terceros_contactos_insert on public.terceros_contactos;
create policy terceros_contactos_insert on public.terceros_contactos
  for insert to authenticated
  with check ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()));
drop policy if exists terceros_contactos_update on public.terceros_contactos;
create policy terceros_contactos_update on public.terceros_contactos
  for update to authenticated
  using ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()))
  with check ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()));
drop policy if exists terceros_contactos_delete on public.terceros_contactos;
create policy terceros_contactos_delete on public.terceros_contactos
  for delete to authenticated using ((select public.has_perm('edit_terceros')) and (select public.terceros_puede_leer()));

-- Historial: lo lee quien ve Terceros, no quien solo lee por un módulo
-- dependiente; las filas del vínculo, solo si además ve el CRM (el slug,
-- no una tabla del CRM: puede_ver_app ya exige el módulo activo y el
-- permiso)
drop policy if exists terceros_cambios_select on public.terceros_cambios;
create policy terceros_cambios_select on public.terceros_cambios
  for select to authenticated
  using ((select public.puede_ver_app('terceros')) and (entidad <> 'vinculo' or (select public.puede_ver_app('crm'))));

select public.aplicar_politica_modulo('public.terceros', array['terceros']);
select public.aplicar_politica_modulo('public.terceros_roles', array['terceros']);
select public.aplicar_politica_modulo('public.terceros_contactos', array['terceros']);
select public.aplicar_politica_modulo('public.terceros_cambios', array['terceros']);

-- exigir_mfa en las tablas nuevas (03-mfa)
select public.aplicar_exigir_mfa();

notify pgrst, 'reload schema';

-- ============ Verificación: aborta el archivo si algo no quedó ============
-- Las comprobaciones 43 a 45 y 47 de verificar.sql, más lo propio del archivo.
do $$
declare
  v text;
  t text;
  v_tablas text[] := array['terceros', 'terceros_roles', 'terceros_contactos', 'terceros_cambios'];
  v_api text[] := array['public.terceros_buscar(text,text,text,text,boolean,integer,integer)',
                        'public.terceros_importar(jsonb,boolean)', 'public.terceros_exportar(text,text,text,boolean)',
                        'public.terceros_puede_leer()', 'public.terceros_dv(text)', 'public.terceros_normalizar_numero(text,text)'];
  v_cerradas text[] := array['public.terceros_aplicar_referencia(regclass,text,boolean)', 'public.terceros_rol_asegurar(uuid,text)',
                             'public.terceros_preparar()', 'public.terceros_contacto_preparar()',
                             'public.terceros_registrar_cambio()', 'public.terceros_referencia_preparar()'];
begin
  select string_agg(x, ', ') into v
    from unnest(v_tablas) x
   where to_regclass('public.' || x) is null
      or not (select c.relrowsecurity from pg_catalog.pg_class c where c.oid = to_regclass('public.' || x))
      or not exists (select 1 from pg_catalog.pg_policies p
                      where p.schemaname = 'public' and p.tablename = x
                        and p.policyname = 'exigir_mfa' and p.permissive = 'RESTRICTIVE')
      or not exists (select 1 from pg_catalog.pg_policies p
                      where p.schemaname = 'public' and p.tablename = x
                        and p.policyname = 'modulo_terceros' and p.permissive = 'RESTRICTIVE');
  if v is not null then
    raise exception '25-terceros: tablas sin crear, sin RLS, sin exigir_mfa o sin modulo_terceros: %', v;
  end if;

  -- 43) Funciones: la única definer, las de la API invoker con search_path,
  -- las dos de identificación inmutables, sin PUBLIC ni anon, y cada una
  -- ejecutable exactamente por quien debe
  select string_agg(p.proname, ', ' order by p.proname) into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'terceros\_%' and p.prosecdef;
  if v is distinct from 'terceros_registrar_cambio' then
    raise exception '25-terceros: funciones security definer de terceros distintas de la prevista: %', coalesce(v, 'ninguna');
  end if;
  select string_agg(f, ', ') into v
    from unnest(v_api || v_cerradas) f
   where not exists (select 1 from pg_catalog.pg_proc p
                      where p.oid = to_regprocedure(f)
                        and exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%'));
  if v is not null then
    raise exception '25-terceros: funciones que faltan o sin search_path: %', v;
  end if;
  if (select count(*) from pg_catalog.pg_proc p
       where p.oid in (to_regprocedure('public.terceros_dv(text)'), to_regprocedure('public.terceros_normalizar_numero(text,text)'))
         and p.provolatile = 'i') <> 2 then
    raise exception '25-terceros: terceros_dv o terceros_normalizar_numero no son immutable';
  end if;
  if position('has_perm(''edit_terceros'')' in
              (select p.prosrc from pg_catalog.pg_proc p where p.oid = to_regprocedure('public.terceros_importar(jsonb,boolean)'))) = 0 then
    raise exception '25-terceros: terceros_importar no exige edit_terceros';
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'terceros\_%'
     and (exists (select 1 from pg_catalog.aclexplode(coalesce(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
                   where a.grantee = 0 and a.privilege_type = 'EXECUTE')
          or has_function_privilege('anon', p.oid, 'execute'));
  if v is not null then
    raise exception '25-terceros: funciones de terceros ejecutables por PUBLIC o anon: %', v;
  end if;
  select string_agg(f, ', ') into v
    from unnest(v_api) f
   where not has_function_privilege('authenticated', f, 'execute')
      or (f in ('public.terceros_dv(text)', 'public.terceros_normalizar_numero(text,text)')
          and not has_function_privilege('service_role', f, 'execute'));
  if v is not null then
    raise exception '25-terceros: funciones de la API que la API no ejecuta: %', v;
  end if;
  select string_agg(f, ', ') into v
    from unnest(v_cerradas) f
   where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('service_role', f, 'execute');
  if v is not null then
    raise exception '25-terceros: funciones solo del dueño o de trigger ejecutables por la API: %', v;
  end if;

  -- 44) Historial cerrado a la API, su lectura del vínculo con el CRM y los triggers
  foreach t in array array['insert', 'update', 'delete', 'truncate', 'references', 'trigger'] loop
    if has_table_privilege('authenticated', 'public.terceros_cambios', t)
       or has_table_privilege('anon', 'public.terceros_cambios', t)
       or has_table_privilege('service_role', 'public.terceros_cambios', t) then
      raise exception '25-terceros: terceros_cambios admite % para la API', t;
    end if;
  end loop;
  if not exists (select 1 from pg_catalog.pg_policies p
                  where p.schemaname = 'public' and p.tablename = 'terceros_cambios' and p.permissive = 'PERMISSIVE'
                    and p.cmd = 'SELECT' and position('puede_ver_app(''crm''' in p.qual) > 0) then
    raise exception '25-terceros: la lectura del historial no exige ver el CRM en las filas del vínculo';
  end if;
  select string_agg(x, ', ') into v
    from unnest(array['terceros', 'terceros_roles', 'terceros_contactos']) x
   where not exists (select 1 from pg_catalog.pg_trigger g
                      where g.tgrelid = to_regclass('public.' || x) and g.tgname = 'terceros_registrar_cambio'
                        and not g.tgisinternal and g.tgenabled <> 'D');
  if v is not null
     or not exists (select 1 from pg_catalog.pg_trigger g
                     where g.tgrelid = 'public.terceros'::regclass and g.tgname = 'auditar_cambio' and g.tgenabled <> 'D') then
    raise exception '25-terceros: falta terceros_registrar_cambio (%) o auditar_cambio en terceros', coalesce(v, '');
  end if;
  select string_agg(x, ', ') into v
    from unnest(array['terceros', 'terceros_roles', 'terceros_contactos']) x
   where has_table_privilege('service_role', 'public.' || x, 'truncate')
      or has_table_privilege('authenticated', 'public.' || x, 'truncate')
      or has_table_privilege('anon', 'public.' || x, 'select');
  if v is not null then
    raise exception '25-terceros: truncate permitido o anon lee: %', v;
  end if;

  -- 45) Identificación: único sin condición y los cuatro checks
  if not exists (select 1 from pg_catalog.pg_index i
                  where i.indexrelid = to_regclass('public.terceros_documento_unico') and i.indisunique and i.indpred is null
                    and i.indrelid = 'public.terceros'::regclass and i.indnkeyatts = 2) then
    raise exception '25-terceros: falta el índice único terceros_documento_unico o tiene condición';
  end if;
  select string_agg(x, ', ') into v
    from unnest(array['terceros_dv_check', 'terceros_numero_check', 'terceros_tipo_naturaleza_check', 'terceros_nombre_check']) x
   where not exists (select 1 from pg_catalog.pg_constraint k
                      where k.conrelid = 'public.terceros'::regclass and k.conname = x and k.contype = 'c' and k.convalidated);
  if v is not null then
    raise exception '25-terceros: faltan checks de la identificación: %', v;
  end if;

  -- 47) Toda tabla con llave hacia terceros(id), salvo roles, contactos y el
  -- vínculo, con trigger de referencia, índice, restrict y las copias
  select string_agg(r.tabla::regclass::text, ', ') into v
    from (select k.conrelid as tabla, k.confdeltype from pg_catalog.pg_constraint k
           where k.contype = 'f' and k.confrelid = 'public.terceros'::regclass
             and k.conrelid not in ('public.terceros_roles'::regclass, 'public.terceros_contactos'::regclass)
             and k.conrelid is distinct from to_regclass('public.terceros_cuentas_crm')) r
   where r.confdeltype <> 'r'
      or not exists (select 1 from pg_catalog.pg_trigger g
                      where g.tgrelid = r.tabla and g.tgname = 'terceros_referencia_preparar' and not g.tgisinternal and g.tgenabled <> 'D')
      or not exists (select 1 from pg_catalog.pg_index i join pg_catalog.pg_attribute a on a.attrelid = i.indrelid and a.attnum = i.indkey[0]
                      where i.indrelid = r.tabla and a.attname = 'tercero_id')
      or (select count(*) from pg_catalog.pg_attribute a
           where a.attrelid = r.tabla and not a.attisdropped
             and a.attname in ('tercero_nombre', 'tercero_tipo_documento', 'tercero_numero_documento', 'tercero_dv')) <> 4;
  if v is not null then
    raise exception '25-terceros: tablas con llave a terceros sin el contrato de referencias: %', v;
  end if;

  if not exists (select 1 from pg_catalog.pg_extension e join pg_catalog.pg_namespace n on n.oid = e.extnamespace
                  where e.extname = 'pg_trgm' and n.nspname = 'extensions') then
    raise exception '25-terceros: pg_trgm no quedó en el esquema extensions';
  end if;
end $$;
