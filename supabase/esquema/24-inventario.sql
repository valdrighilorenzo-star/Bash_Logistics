-- ============================================================
-- 24-inventario.sql — Módulo inventario (en pantalla «Existencias»):
-- bodegas, lotes y series, documentos de existencias, libro de movimientos,
-- saldos, costo promedio y niveles
-- Esquema del producto (PP-DEC-02, PP-DEC-23, PP-DEC-24, PP-DEC-25,
-- PP-DEC-26). Lo aplica tools/instalar/modulos.mjs --activar inventario, en
-- una transacción. IDEMPOTENTE. Un archivo aplicado no se edita: un cambio
-- va en un archivo nuevo (24b-…).
--
-- Origen: código nuevo del producto (diseño en docs/modulos/inventario.md,
-- con las decisiones de la sección 10 en su opción recomendada).
--
-- Existencias por producto, bodega y lote, movidas solo por documentos
-- (entrada, salida, traslado y ajuste por conteo). Un documento nace en
-- borrador; publicarlo escribe el libro de movimientos (solo inserción,
-- entre ubicaciones: bodegas internas y las virtuales proveedor, cliente y
-- ajuste) y actualiza en la misma transacción el saldo materializado y el
-- costo promedio ponderado del producto, con bloqueo de fila por producto
-- en orden fijo. Anular escribe el reverso con la fecha del documento
-- original. Nada se borra ni se edita en el libro. Existencias negativas
-- prohibidas salvo instalacion.ajustes.inventario.negativas = true (un
-- lote o una serie nunca quedan negativos). El costo solo lo ve quien tiene
-- ver_costos: vive en tablas propias con su RLS. La fecha de bloqueo
-- (09d-bloqueo.sql) impide publicar o anular con fecha cerrada.
--
-- Este archivo añade a productos la columna seguimiento y el trigger
-- productos_validar_inventario (diseño, 2.11). 22-catalogo.sql no se
-- reejecuta después de este archivo: su bloque final exige que toda tabla
-- con llave a productos(id) sea una línea registrada, y las de aquí que no
-- lo son (NO_LINEAS) lo abortarían. El instalador nunca lo reejecuta (salta
-- lo aplicado por sha256); no se pega a mano en el SQL Editor.
--
-- Auditoría: las únicas filas de audit_log que dejan publicar y anular son
-- las estados.transicion de aplicar_transicion, que el freno de 02b ya
-- exime por la pila de llamadas (aplicar_transicion figura en ella también
-- cuando la llama una función security definer). inventario_publicar e
-- inventario_anular no escriben audit_log por su cuenta, así que no entran
-- en la lista de exentas y audit_log_freno() no se redefine.
--
-- Requisitos: núcleo 00 a 09d aplicado (con 00b, 09b, 09c y 09d),
-- 22-catalogo.sql aplicado, Postgres 15 o posterior (nulls not distinct);
-- ejecutarlo como postgres. El bloque 0 aborta sin cambiar nada si falta
-- algo.
--
-- Efectos:
--   | Objeto                          | Qué                                                    |
--   |---------------------------------|--------------------------------------------------------|
--   | productos.seguimiento           | ninguno, lote o serie; fijo con movimientos            |
--   | inventario_bodegas              | internas y las tres virtuales del sistema              |
--   | inventario_lotes                | lote o serie de un producto; lo crea la publicación    |
--   | inventario_documentos           | entrada, salida, traslado y conteo con su máquina de   |
--   |                                 | estados (borrador, publicado, anulado)                 |
--   | inventario_lineas               | líneas con productos_aplicar_linea                     |
--   | inventario_lineas_costos        | costo de una línea de entrada o conteo (ver_costos)    |
--   | inventario_movimientos          | libro de solo inserción                                |
--   | inventario_movimientos_valor    | costo de cada movimiento (ver_costos)                  |
--   | inventario_saldos               | cantidad por producto, bodega y lote                   |
--   | inventario_costos               | cantidad, valor y costo promedio por producto          |
--   | inventario_niveles              | mínimo y máximo por producto y bodega                  |
--   | inventario_publicar(id)         | publica (security definer)                             |
--   | inventario_anular(id, motivo)   | anula con reverso (security definer)                   |
--   | inventario_aplicar(…)           | el trabajo de las dos; solo el dueño                   |
--   | inventario_saldos_buscar(…)     | saldos con niveles y, con ver_costos, valor            |
--   | inventario_kardex(…)            | movimientos de un producto con acumulado               |
--   | inventario_importar_conteo(…)   | saldos iniciales en un conteo en borrador              |
--   | series inventario_*             | EN-, SA-, TR- y AJ-, con huecos y sin reinicio         |
--
-- Únicas funciones security definer: inventario_publicar e inventario_anular
-- (escriben lo que la API no escribe y piden número a series_siguiente) e
-- inventario_producto_validar (lee movimientos y saldos sin la RLS de quien
-- edita el producto). TOPE_LINEAS = 500 líneas por documento (publicar e
-- importar); lo fija el caso 22.25 de rls-simulacion.sql.
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
declare
  v_tipo text;
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '24-inventario detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if current_setting('server_version_num')::int < 150000 then
    raise exception '24-inventario detenido: hace falta Postgres 15 o posterior (unique nulls not distinct)';
  end if;
  if to_regprocedure('public.has_modulo(text)') is null or to_regprocedure('public.puede_ver_app(text)') is null
     or to_regprocedure('public.aplicar_politica_modulo(regclass,text[])') is null
     or to_regclass('public.instalacion') is null then
    raise exception '24-inventario detenido: falta 04-instalacion-modulos.sql';
  end if;
  if to_regprocedure('public.aplicar_exigir_mfa()') is null or to_regprocedure('public.mfa_ok()') is null then
    raise exception '24-inventario detenido: falta 03-mfa.sql';
  end if;
  if to_regprocedure('public.zona_instalacion()') is null then
    raise exception '24-inventario detenido: falta 07-widgets-uso.sql';
  end if;
  if to_regprocedure('public.contrato_aplicar(regclass,text[])') is null
     or to_regtype('public.importe') is null or to_regtype('public.codigo_moneda') is null then
    raise exception '24-inventario detenido: falta 00b-contrato-tabla.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regprocedure('public.series_siguiente(text,date)') is null or to_regclass('public.series') is null then
    raise exception '24-inventario detenido: falta 09b-numeracion.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regprocedure('public.aplicar_transicion(text,uuid,text,text)') is null
     or to_regprocedure('public.estados_registrar(text,regclass)') is null then
    raise exception '24-inventario detenido: falta 09c-estados.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regprocedure('public.bloqueo_exigir(date,text)') is null or to_regclass('public.bloqueos') is null then
    raise exception '24-inventario detenido: falta 09d-bloqueo.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regclass('public.productos') is null
     or to_regprocedure('public.productos_aplicar_linea(regclass,text,boolean)') is null then
    raise exception '24-inventario detenido: falta 22-catalogo.sql (modulos.mjs --activar productos)';
  end if;
  select pg_catalog.format_type(a.atttypid, a.atttypmod) into v_tipo
    from pg_catalog.pg_attribute a
   where a.attrelid = 'public.productos'::regclass and a.attname = 'seguimiento' and not a.attisdropped;
  if v_tipo is not null and v_tipo <> 'text' then
    raise exception '24-inventario detenido: productos.seguimiento ya existe con el tipo %', v_tipo;
  end if;
end $$;

-- ============ 1) Seguimiento en productos ============
-- Un add column con defecto constante no reescribe la tabla. La escriben
-- las políticas de Productos (edit_productos); productos_buscar la devuelve
-- sin recrearse porque devuelve la fila entera
alter table public.productos add column if not exists seguimiento text not null default 'ninguno';
alter table public.productos drop constraint if exists productos_seguimiento_check;
alter table public.productos add constraint productos_seguimiento_check check (seguimiento in ('ninguno', 'lote', 'serie'));

-- ============ 2) Tablas ============
-- En el orden de sus llaves: bodegas, lotes, documentos, líneas, costos de
-- líneas, movimientos, valor de movimientos, saldos, costos y niveles.

-- Bodegas internas y las tres ubicaciones virtuales del sistema (filas con
-- tipo distinto de interna: así desde y hacia del libro son llaves simples).
-- Ni tipo ni sistema los escribe la API (grants por columna); el código no
-- cambia (sin grant de update)
create table if not exists public.inventario_bodegas (
  id uuid primary key default gen_random_uuid(),
  codigo text not null constraint inventario_bodegas_codigo_check check (codigo ~ '^[A-Z0-9][A-Z0-9_-]{0,19}$'),
  nombre text not null constraint inventario_bodegas_nombre_check check (char_length(btrim(nombre)) between 1 and 80),
  tipo text not null default 'interna'
    constraint inventario_bodegas_tipo_check check (tipo in ('interna', 'proveedor', 'cliente', 'ajuste')),
  sistema boolean not null default false,
  constraint inventario_bodegas_codigo_key unique (codigo)
);

select public.contrato_aplicar('public.inventario_bodegas');

create unique index if not exists inventario_bodegas_nombre_unico
  on public.inventario_bodegas (lower(btrim(nombre))) where archivado_en is null;

-- Lote o serie de un producto (una serie es un lote de cantidad 1). Lo crea
-- la publicación de una entrada o de un conteo positivo; la API solo cambia
-- el vencimiento. No se archiva: se agota
create table if not exists public.inventario_lotes (
  id uuid primary key default gen_random_uuid(),
  producto_id uuid not null constraint inventario_lotes_producto_id_fkey references public.productos (id) on delete restrict,
  codigo text not null constraint inventario_lotes_codigo_check check (codigo ~ '^[A-Z0-9][A-Z0-9._/-]{0,39}$'),
  vencimiento date,
  constraint inventario_lotes_producto_codigo_key unique (producto_id, codigo)
);

select public.contrato_aplicar('public.inventario_lotes', array['archivado_en']);

create index if not exists inventario_lotes_vencimiento_idx on public.inventario_lotes (vencimiento) where vencimiento is not null;

-- Documentos. numero lo pone la publicación (serie inventario_<tipo>);
-- origen y origen_id son del puente con Compras (diseño, 4.8). Lo de la
-- publicación y la anulación no lo escribe la API. No se archiva: se borra
-- en borrador o se anula
create table if not exists public.inventario_documentos (
  id uuid primary key default gen_random_uuid(),
  tipo text not null constraint inventario_documentos_tipo_check check (tipo in ('entrada', 'salida', 'traslado', 'conteo')),
  estado text not null default 'borrador',
  numero text constraint inventario_documentos_numero_key unique,
  fecha date not null default ((now() at time zone public.zona_instalacion())::date),
  bodega_id uuid not null
    constraint inventario_documentos_bodega_id_fkey references public.inventario_bodegas (id) on delete restrict,
  bodega_destino_id uuid
    constraint inventario_documentos_bodega_destino_id_fkey references public.inventario_bodegas (id) on delete restrict,
  referencia text constraint inventario_documentos_referencia_check check (referencia is null or char_length(referencia) <= 80),
  notas text constraint inventario_documentos_notas_check check (notas is null or char_length(notas) <= 2000),
  origen text not null default 'manual' constraint inventario_documentos_origen_check check (origen in ('manual', 'compras', 'ventas')),
  origen_id uuid,
  publicado_en timestamptz,
  publicado_por uuid,
  anulado_en timestamptz,
  anulado_por uuid,
  anulacion_motivo text constraint inventario_documentos_anulacion_motivo_check
    check (anulacion_motivo is null or char_length(btrim(anulacion_motivo)) between 3 and 300),
  constraint inventario_documentos_destino_check
    check ((tipo = 'traslado') = (bodega_destino_id is not null) and bodega_destino_id is distinct from bodega_id)
);

select public.contrato_aplicar('public.inventario_documentos', array['archivado_en']);

create unique index if not exists inventario_documentos_origen_unico
  on public.inventario_documentos (origen, origen_id) where origen_id is not null;
create index if not exists inventario_documentos_estado_idx on public.inventario_documentos (estado, fecha desc);
create index if not exists inventario_documentos_tipo_idx on public.inventario_documentos (tipo, fecha desc);
create index if not exists inventario_documentos_bodega_idx on public.inventario_documentos (bodega_id);
create index if not exists inventario_documentos_destino_idx on public.inventario_documentos (bodega_destino_id);

-- Máquina de estados (09c): borrador → publicado → anulado, las dos con
-- publicar_inventario. Solo inventario_publicar e inventario_anular cambian
-- el estado: la API no tiene update (estado)
select public.estados_registrar('inventario_documento', 'public.inventario_documentos');

insert into public.estados (entidad, clave, nombre, categoria, inicial, orden) values
  ('inventario_documento', 'borrador', 'Borrador', 'borrador', true, 1),
  ('inventario_documento', 'publicado', 'Publicado', 'hecho', false, 2),
  ('inventario_documento', 'anulado', 'Anulado', 'anulado', false, 3)
on conflict do nothing;

insert into public.estados_transiciones (entidad, desde, hacia, permiso) values
  ('inventario_documento', 'borrador', 'publicado', 'publicar_inventario'),
  ('inventario_documento', 'publicado', 'anulado', 'publicar_inventario')
on conflict do nothing;

-- Líneas: producto, copias, unidad, factor, cantidad y cantidad_base las
-- pone productos_aplicar_linea. lote_codigo lo resuelve la publicación;
-- cantidad_sistema (solo conteo) es el saldo que vio quien contó y lo
-- escribe el trigger; contada falso marca una línea pendiente de contar
create table if not exists public.inventario_lineas (
  id uuid primary key default gen_random_uuid(),
  documento_id uuid not null
    constraint inventario_lineas_documento_id_fkey references public.inventario_documentos (id) on delete cascade,
  orden int not null default 0,
  lote_codigo text constraint inventario_lineas_lote_codigo_check check (lote_codigo is null or lote_codigo ~ '^[A-Z0-9][A-Z0-9._/-]{0,39}$'),
  lote_vencimiento date,
  cantidad_sistema numeric(18, 6),
  contada boolean not null default true
);

select public.productos_aplicar_linea('public.inventario_lineas', 'inventario', false);
select public.contrato_aplicar('public.inventario_lineas', array['archivado_en']);

create index if not exists inventario_lineas_documento_idx on public.inventario_lineas (documento_id, orden);

-- Costo de una línea de entrada o de conteo, por unidad de la línea. Tabla
-- aparte para que la RLS ver_costos la cierre entera. producto_id y unidad
-- son la huella de la línea cuando se escribió el costo (sin llave): si
-- alguien cambia después la unidad o el producto, la publicación lo detecta
create table if not exists public.inventario_lineas_costos (
  linea_id uuid primary key
    constraint inventario_lineas_costos_linea_id_fkey references public.inventario_lineas (id) on delete cascade,
  costo_unitario public.importe not null constraint inventario_lineas_costos_costo_unitario_check check (costo_unitario >= 0),
  costo_unitario_moneda public.codigo_moneda not null,
  producto_id uuid not null,
  unidad text not null,
  constraint inventario_lineas_costos_moneda_check check ((costo_unitario is null) = (costo_unitario_moneda is null))
);

select public.contrato_aplicar('public.inventario_lineas_costos', array['archivado_en']);

-- Libro: una fila por cantidad (en unidad base, siempre positiva) que va de
-- una ubicación a otra. Solo inserción; el orden de registro (id) es el del
-- kardex y el del costo. Exenta del contrato: autor_id y created_at propios
create table if not exists public.inventario_movimientos (
  id bigint generated always as identity primary key,
  documento_id uuid not null
    constraint inventario_movimientos_documento_id_fkey references public.inventario_documentos (id) on delete restrict,
  linea_id uuid not null
    constraint inventario_movimientos_linea_id_fkey references public.inventario_lineas (id) on delete restrict,
  producto_id uuid not null
    constraint inventario_movimientos_producto_id_fkey references public.productos (id) on delete restrict,
  lote_id uuid constraint inventario_movimientos_lote_id_fkey references public.inventario_lotes (id) on delete restrict,
  desde_id uuid not null
    constraint inventario_movimientos_desde_id_fkey references public.inventario_bodegas (id) on delete restrict,
  hacia_id uuid not null
    constraint inventario_movimientos_hacia_id_fkey references public.inventario_bodegas (id) on delete restrict,
  cantidad numeric(18, 6) not null constraint inventario_movimientos_cantidad_check check (cantidad > 0),
  fecha date not null,
  revierte_id bigint
    constraint inventario_movimientos_revierte_id_fkey references public.inventario_movimientos (id) on delete restrict,
  autor_id uuid,
  created_at timestamptz not null default now(),
  constraint inventario_movimientos_sentido_check check (desde_id <> hacia_id)
);

create index if not exists inventario_movimientos_producto_idx on public.inventario_movimientos (producto_id, id);
create index if not exists inventario_movimientos_desde_idx on public.inventario_movimientos (desde_id, producto_id);
create index if not exists inventario_movimientos_hacia_idx on public.inventario_movimientos (hacia_id, producto_id);
create index if not exists inventario_movimientos_documento_idx on public.inventario_movimientos (documento_id);
create index if not exists inventario_movimientos_lote_idx on public.inventario_movimientos (lote_id);
create index if not exists inventario_movimientos_fecha_idx on public.inventario_movimientos (fecha);
create index if not exists inventario_movimientos_linea_idx on public.inventario_movimientos (linea_id);
create unique index if not exists inventario_movimientos_revierte_unico
  on public.inventario_movimientos (revierte_id) where revierte_id is not null;

-- Costo de cada movimiento y estado del producto después. valor es el
-- efecto con signo sobre el valor del producto (positivo entra, negativo
-- sale, 0 en traslado; con negativas admitidas, una entrada sobre cantidad
-- negativa registra una revaluación de cualquier signo)
create table if not exists public.inventario_movimientos_valor (
  movimiento_id bigint primary key
    constraint inventario_movimientos_valor_movimiento_id_fkey references public.inventario_movimientos (id) on delete restrict,
  costo_unitario public.importe,
  costo_unitario_moneda public.codigo_moneda,
  valor public.importe not null,
  valor_moneda public.codigo_moneda not null,
  cantidad_despues numeric(18, 6) not null,
  valor_despues public.importe not null,
  valor_despues_moneda public.codigo_moneda not null,
  costo_promedio_despues public.importe,
  costo_promedio_despues_moneda public.codigo_moneda,
  constraint inventario_movimientos_valor_costo_moneda_check check ((costo_unitario is null) = (costo_unitario_moneda is null)),
  constraint inventario_movimientos_valor_valor_moneda_check check ((valor is null) = (valor_moneda is null)),
  constraint inventario_movimientos_valor_despues_moneda_check check ((valor_despues is null) = (valor_despues_moneda is null)),
  constraint inventario_movimientos_valor_promedio_moneda_check
    check ((costo_promedio_despues is null) = (costo_promedio_despues_moneda is null))
);

-- Saldo materializado por producto, bodega interna y lote. Sin check de
-- signo: las negativas las decide la publicación. Las filas en 0 se
-- conservan
create table if not exists public.inventario_saldos (
  id bigint generated always as identity primary key,
  producto_id uuid not null constraint inventario_saldos_producto_id_fkey references public.productos (id) on delete restrict,
  bodega_id uuid not null constraint inventario_saldos_bodega_id_fkey references public.inventario_bodegas (id) on delete restrict,
  lote_id uuid constraint inventario_saldos_lote_id_fkey references public.inventario_lotes (id) on delete restrict,
  cantidad numeric(18, 6) not null default 0,
  updated_at timestamptz not null default now(),
  constraint inventario_saldos_clave unique nulls not distinct (producto_id, bodega_id, lote_id)
);

create index if not exists inventario_saldos_bodega_idx on public.inventario_saldos (bodega_id, producto_id);
create index if not exists inventario_saldos_lote_idx on public.inventario_saldos (lote_id);

-- Estado del costo de cada producto movido: cantidad (suma de sus saldos
-- internos, bajo el mismo bloqueo), valor y costo promedio. Su fila es el
-- bloqueo por producto de la publicación (sección 5 del diseño)
create table if not exists public.inventario_costos (
  producto_id uuid primary key
    constraint inventario_costos_producto_id_fkey references public.productos (id) on delete restrict,
  cantidad numeric(18, 6) not null default 0,
  valor public.importe not null default 0,
  valor_moneda public.codigo_moneda not null,
  costo_promedio public.importe constraint inventario_costos_costo_promedio_check check (costo_promedio is null or costo_promedio >= 0),
  costo_promedio_moneda public.codigo_moneda,
  updated_at timestamptz not null default now(),
  constraint inventario_costos_valor_moneda_check check ((valor is null) = (valor_moneda is null)),
  constraint inventario_costos_promedio_moneda_check check ((costo_promedio is null) = (costo_promedio_moneda is null))
);

-- Mínimo y máximo por producto y bodega interna, en unidad base
create table if not exists public.inventario_niveles (
  producto_id uuid not null constraint inventario_niveles_producto_id_fkey references public.productos (id) on delete restrict,
  bodega_id uuid not null constraint inventario_niveles_bodega_id_fkey references public.inventario_bodegas (id) on delete restrict,
  minimo numeric(18, 6) constraint inventario_niveles_minimo_check check (minimo is null or minimo >= 0),
  maximo numeric(18, 6) constraint inventario_niveles_maximo_check check (maximo is null or maximo >= 0),
  constraint inventario_niveles_orden_check check (maximo is null or minimo is null or maximo >= minimo),
  constraint inventario_niveles_alguno_check check (minimo is not null or maximo is not null),
  primary key (producto_id, bodega_id)
);

select public.contrato_aplicar('public.inventario_niveles', array['archivado_en']);

create index if not exists inventario_niveles_bodega_idx on public.inventario_niveles (bodega_id);

-- ============ 3) Triggers ============
-- Invoker salvo inventario_producto_validar: leen lo que quien escribe ya
-- puede leer. Los BEFORE se ordenan por nombre: todos antes de
-- zy_estados_guardia y zz_contrato_sellar.

-- Bodegas: código normalizado; las del sistema no se cambian ni se borran;
-- una interna con algún saldo distinto de cero (también negativo) no se
-- archiva
create or replace function public.inventario_bodegas_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'DELETE' then
    if old.sistema then
      raise exception 'inventario: las ubicaciones del sistema no se borran' using errcode = '23514', hint = 'inventario_bodega_sistema';
    end if;
    return old;
  end if;
  if tg_op = 'UPDATE' and old.sistema then
    raise exception 'inventario: las ubicaciones del sistema no se cambian' using errcode = '23514', hint = 'inventario_bodega_sistema';
  end if;
  new.codigo := upper(regexp_replace(new.codigo, '[[:space:]]', '', 'g'));
  if tg_op = 'UPDATE' and new.archivado_en is not null and old.archivado_en is null
     and exists (select 1 from public.inventario_saldos s where s.bodega_id = new.id and s.cantidad <> 0) then
    raise exception 'inventario: la bodega tiene existencias; sácalas antes de archivarla'
      using errcode = '23514', hint = 'inventario_bodega_con_existencias';
  end if;
  return new;
end;
$$;

revoke execute on function public.inventario_bodegas_validar() from public, anon, authenticated, service_role;

drop trigger if exists inventario_bodegas_validar on public.inventario_bodegas;
create trigger inventario_bodegas_validar before insert or update or delete on public.inventario_bodegas
  for each row execute function public.inventario_bodegas_validar();

-- Documentos: bodegas internas y activas al crear o cambiarlas; la fecha
-- nula es hoy en la zona de la instalación
create or replace function public.inventario_documentos_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  b record;
begin
  if new.fecha is null then
    new.fecha := (now() at time zone public.zona_instalacion())::date;
  end if;
  if tg_op = 'INSERT' or new.bodega_id is distinct from old.bodega_id
     or new.bodega_destino_id is distinct from old.bodega_destino_id then
    for b in select k.tipo, k.archivado_en from public.inventario_bodegas k where k.id in (new.bodega_id, new.bodega_destino_id) loop
      if b.tipo <> 'interna' then
        raise exception 'inventario: un documento mueve existencias entre bodegas internas'
          using errcode = '23514', hint = 'inventario_bodega_virtual';
      end if;
      if b.archivado_en is not null then
        raise exception 'inventario: la bodega está archivada' using errcode = '23514', hint = 'inventario_bodega_archivada';
      end if;
    end loop;
  end if;
  return new;
end;
$$;

revoke execute on function public.inventario_documentos_validar() from public, anon, authenticated, service_role;

drop trigger if exists inventario_documentos_validar on public.inventario_documentos;
create trigger inventario_documentos_validar before insert or update on public.inventario_documentos
  for each row execute function public.inventario_documentos_validar();

-- Líneas. El trigger se llama validar_inventario_linea para dispararse
-- después de productos_linea_preparar (ve unidad y factor resueltos) y
-- antes de zz_contrato_sellar. Lee el documento con for share: choca con
-- el for update de la publicación (la línea espera, ve publicado y falla).
-- En un borrado sin documento es la cascada de un borrador, cuya guarda de
-- 09c ya pasó: devuelve old. cantidad_base es generada y en un BEFORE no
-- tiene valor: la regla de serie usa round(cantidad * factor, 6)
create or replace function public.inventario_linea_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  d record;
  p record;
  v_documento uuid;
  v_decimales smallint;
  v_base numeric;
begin
  if tg_op = 'DELETE' then
    v_documento := old.documento_id;
  else
    v_documento := new.documento_id;
  end if;
  select k.estado, k.tipo, k.bodega_id into d from public.inventario_documentos k where k.id = v_documento for share;
  if not found then
    if tg_op = 'DELETE' then
      return old;
    end if;
    raise exception 'inventario: el documento no existe o ya no es un borrador' using errcode = '42501', hint = 'inventario_no_borrador';
  end if;
  if d.estado <> 'borrador' then
    raise exception 'inventario: el documento ya no es un borrador' using errcode = '42501', hint = 'inventario_no_borrador';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;

  select pr.tipo, pr.seguimiento into p from public.productos pr where pr.id = new.producto_id;
  if p.tipo is distinct from 'bien' then
    raise exception 'inventario: un servicio no mueve existencias' using errcode = '23514', hint = 'inventario_servicio';
  end if;
  if (d.tipo = 'conteo' and new.cantidad < 0) or (d.tipo <> 'conteo' and new.cantidad <= 0) then
    raise exception 'inventario: la cantidad tiene que ser mayor que cero' using errcode = '23514', hint = 'inventario_cantidad';
  end if;
  select u.decimales into v_decimales from public.productos_unidades u where u.clave = new.unidad;
  if new.cantidad <> round(new.cantidad, coalesce(v_decimales, 0)) then
    raise exception 'inventario: la cantidad tiene más decimales de los que admite la unidad'
      using errcode = '23514', hint = 'inventario_decimales';
  end if;

  new.lote_codigo := nullif(upper(regexp_replace(coalesce(new.lote_codigo, ''), '[[:space:]]', '', 'g')), '');
  if p.seguimiento = 'ninguno' and new.lote_codigo is not null then
    raise exception 'inventario: el producto no lleva lote ni serie' using errcode = '23514', hint = 'inventario_sin_seguimiento';
  end if;
  if p.seguimiento <> 'ninguno' and new.lote_codigo is null then
    raise exception 'inventario: el producto lleva lote o serie' using errcode = '23514', hint = 'inventario_lote_requerido';
  end if;
  v_base := round(new.cantidad * new.factor, 6);
  if p.seguimiento = 'serie' and not (v_base = 1 or (d.tipo = 'conteo' and v_base = 0)) then
    raise exception 'inventario: una serie es una sola unidad' using errcode = '23514', hint = 'inventario_serie_unitaria';
  end if;
  if new.lote_vencimiento is not null and (new.lote_codigo is null or d.tipo not in ('entrada', 'conteo')) then
    raise exception 'inventario: el vencimiento va en una entrada o un conteo con lote'
      using errcode = '23514', hint = 'inventario_vencimiento';
  end if;

  -- Conteo: el saldo visto se toma al crear, al cambiar producto o lote, o
  -- si el cliente lo manda nulo (Actualizar saldos); escribir lo contado no
  -- lo refresca y un valor del cliente se ignora
  if d.tipo = 'conteo' then
    if tg_op = 'INSERT' or new.producto_id is distinct from old.producto_id
       or new.lote_codigo is distinct from old.lote_codigo or new.cantidad_sistema is null then
      select coalesce(sum(s.cantidad), 0) into new.cantidad_sistema
        from public.inventario_saldos s
        left join public.inventario_lotes l on l.id = s.lote_id
       where s.producto_id = new.producto_id and s.bodega_id = d.bodega_id
         and ((new.lote_codigo is null and s.lote_id is null) or l.codigo = new.lote_codigo);
    else
      new.cantidad_sistema := old.cantidad_sistema;
    end if;
  else
    new.cantidad_sistema := null;
    new.contada := true;
  end if;
  return new;
end;
$$;

revoke execute on function public.inventario_linea_validar() from public, anon, authenticated, service_role;

drop trigger if exists validar_inventario_linea on public.inventario_lineas;
create trigger validar_inventario_linea before insert or update or delete on public.inventario_lineas
  for each row execute function public.inventario_linea_validar();

-- Costos de líneas: la línea es de un borrador de entrada o de conteo; la
-- moneda es la base; la huella (producto y unidad) la copia el trigger. En
-- un borrado en cascada (sin línea o sin documento) devuelve old
create or replace function public.inventario_linea_costo_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_linea uuid;
  v_documento uuid;
  v_producto uuid;
  v_unidad text;
  v_estado text;
  v_tipo text;
  v_moneda text;
begin
  if tg_op = 'DELETE' then
    v_linea := old.linea_id;
  else
    v_linea := new.linea_id;
  end if;
  select k.documento_id, k.producto_id, k.unidad into v_documento, v_producto, v_unidad
    from public.inventario_lineas k where k.id = v_linea;
  if v_documento is not null then
    select k.estado, k.tipo into v_estado, v_tipo from public.inventario_documentos k where k.id = v_documento for share;
  end if;
  if v_estado is null then
    if tg_op = 'DELETE' then
      return old;
    end if;
    raise exception 'inventario: la línea no existe o su documento ya no es un borrador' using errcode = '42501', hint = 'inventario_no_borrador';
  end if;
  if v_estado <> 'borrador' then
    raise exception 'inventario: el documento ya no es un borrador' using errcode = '42501', hint = 'inventario_no_borrador';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if v_tipo not in ('entrada', 'conteo') then
    raise exception 'inventario: el costo va en una entrada o un conteo' using errcode = '23514', hint = 'inventario_costo_tipo';
  end if;
  select i.moneda_base into v_moneda from public.instalacion i where i.id = 1;
  -- También al editar: un costo guardado en una moneda que ya no es la base
  -- (cambió con el borrador abierto) no se reinterpreta en la moneda nueva.
  if new.costo_unitario_moneda is not null and new.costo_unitario_moneda <> v_moneda then
    raise exception 'inventario: el costo va en la moneda base de la instalación' using errcode = '23514', hint = 'inventario_moneda';
  end if;
  new.costo_unitario_moneda := v_moneda;
  new.producto_id := v_producto;
  new.unidad := v_unidad;
  return new;
end;
$$;

revoke execute on function public.inventario_linea_costo_validar() from public, anon, authenticated, service_role;

drop trigger if exists inventario_linea_costo_validar on public.inventario_lineas_costos;
create trigger inventario_linea_costo_validar before insert or update or delete on public.inventario_lineas_costos
  for each row execute function public.inventario_linea_costo_validar();

-- Niveles: solo en bodegas internas
create or replace function public.inventario_niveles_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_tipo text;
begin
  select k.tipo into v_tipo from public.inventario_bodegas k where k.id = new.bodega_id;
  if found and v_tipo <> 'interna' then
    raise exception 'inventario: los niveles van en una bodega interna' using errcode = '23514', hint = 'inventario_bodega_virtual';
  end if;
  return new;
end;
$$;

revoke execute on function public.inventario_niveles_validar() from public, anon, authenticated, service_role;

drop trigger if exists inventario_niveles_validar on public.inventario_niveles;
create trigger inventario_niveles_validar before insert or update on public.inventario_niveles
  for each row execute function public.inventario_niveles_validar();

-- Libro y su valor: ni update ni delete, tampoco para el dueño ni la service
-- role. Corregir es anular
create or replace function public.inventario_libro_inmutable()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  raise exception 'inventario: el libro de movimientos no se cambia; anula el documento'
    using errcode = '42501', hint = 'inventario_libro_inmutable';
end;
$$;

revoke execute on function public.inventario_libro_inmutable() from public, anon, authenticated, service_role;

drop trigger if exists inventario_libro_inmutable on public.inventario_movimientos;
create trigger inventario_libro_inmutable before update or delete on public.inventario_movimientos
  for each row execute function public.inventario_libro_inmutable();
drop trigger if exists inventario_libro_inmutable on public.inventario_movimientos_valor;
create trigger inventario_libro_inmutable before update or delete on public.inventario_movimientos_valor
  for each row execute function public.inventario_libro_inmutable();

-- Productos: tipo y seguimiento fijos con movimientos; no se archiva con
-- existencias distintas de cero. security definer: quien edita el producto
-- puede no ver Existencias y con su RLS la guarda pasaría sin ver nada. El
-- trigger va después de productos_preparar (el permiso de Productos se
-- comprueba antes) y la función no empieza por productos_ (el bloque final
-- de 22-catalogo.sql solo admite dos definer productos_%). Restaurar no
-- tiene guarda: es como sale lo que un reverso devolvió a un archivado
create or replace function public.inventario_producto_validar()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if (new.seguimiento is distinct from old.seguimiento or new.tipo is distinct from old.tipo)
     and exists (select 1 from public.inventario_movimientos m where m.producto_id = new.id) then
    if new.seguimiento is distinct from old.seguimiento then
      raise exception 'inventario: el seguimiento no cambia en un producto con movimientos'
        using errcode = '23514', hint = 'inventario_seguimiento_fijo';
    end if;
    raise exception 'inventario: el tipo no cambia en un producto con movimientos' using errcode = '23514', hint = 'inventario_tipo_fijo';
  end if;
  if new.archivado_en is not null and old.archivado_en is null
     and exists (select 1 from public.inventario_saldos s where s.producto_id = new.id and s.cantidad <> 0) then
    raise exception 'inventario: el producto tiene existencias; sácalas antes de archivarlo'
      using errcode = '23514', hint = 'inventario_con_existencias';
  end if;
  return new;
end;
$$;

revoke execute on function public.inventario_producto_validar() from public, anon, authenticated, service_role;

drop trigger if exists productos_validar_inventario on public.productos;
create trigger productos_validar_inventario before update on public.productos
  for each row execute function public.inventario_producto_validar();

-- ============ 4) Publicar y anular ============
-- El trabajo de las dos. Invoker y solo del dueño: corre con los derechos
-- de la definer que la llama (escribe libro, valor, saldos, costos y lotes,
-- y pide número a series_siguiente). Bloqueos siempre en el mismo orden:
-- documento, líneas, bodegas y productos, costos por producto (orden de
-- producto_id), lotes y saldos (orden de clave). Ningún saldo, saldo visto
-- de un conteo ni costo promedio se lee antes de tener su fila bloqueada.
-- Costo promedio ponderado global por producto en orden de registro
-- (diseño, sección 6). Un 55P03 (lock_timeout) o un 40P01 (interbloqueo)
-- sale con la pista inventario_ocupado.
create or replace function public.inventario_aplicar(p_id uuid, p_anular boolean, p_motivo text)
returns text language plpgsql security invoker set search_path = public, pg_temp set lock_timeout = '3s' as $$
declare
  d public.inventario_documentos;
  v_anular boolean := coalesce(p_anular, false);
  v_hoy date := (now() at time zone public.zona_instalacion())::date;
  v_moneda text;
  v_negativas boolean;
  v_proveedor uuid;
  v_cliente uuid;
  v_ajuste uuid;
  v_productos uuid[];
  v_ids bigint[] := '{}';
  v_n int;
  v_texto text;
  v_numero text;
  r record;
  b record;
  v_entra boolean;
  v_sale boolean;
  v_q numeric;
  v_v numeric;
  v_c numeric;
  v_q2 numeric;
  v_v2 numeric;
  v_c2 numeric;
  v_e numeric;
  v_valor numeric;
  v_cu numeric;
  v_mov bigint;
begin
  select i.moneda_base, coalesce((i.ajustes #> '{inventario,negativas}') = 'true'::jsonb, false)
    into v_moneda, v_negativas
    from public.instalacion i where i.id = 1;
  select k.id into v_proveedor from public.inventario_bodegas k where k.codigo = 'PROVEEDOR' and k.sistema and k.tipo = 'proveedor';
  select k.id into v_cliente from public.inventario_bodegas k where k.codigo = 'CLIENTE' and k.sistema and k.tipo = 'cliente';
  select k.id into v_ajuste from public.inventario_bodegas k where k.codigo = 'AJUSTE' and k.sistema and k.tipo = 'ajuste';
  if v_proveedor is null or v_cliente is null or v_ajuste is null then
    raise exception 'inventario: faltan las ubicaciones del sistema' using errcode = 'P0002', hint = 'inventario_sin_virtuales';
  end if;

  -- 1) Documento
  select * into d from public.inventario_documentos k where k.id = p_id for update;
  if not found or d.estado <> (case when v_anular then 'publicado' else 'borrador' end) then
    raise exception 'inventario: el documento no existe o cambió de estado antes; vuelve a cargarlo'
      using errcode = '40001', hint = 'estados_conflicto';
  end if;

  -- 2) Fecha: no futura al publicar; nunca con fecha cerrada (el reverso
  -- lleva la fecha del documento original, decisión 10.5)
  if not v_anular and d.fecha > v_hoy then
    raise exception 'inventario: la fecha del documento es futura' using errcode = '22023', hint = 'inventario_fecha_futura';
  end if;
  perform public.bloqueo_exigir(d.fecha, 'global');

  if not v_anular then
    -- 3) Líneas bloqueadas antes de escribir nada: un borrado o un cambio
    -- concurrente choca aquí
    select count(*) into v_n
      from (select l.id from public.inventario_lineas l where l.documento_id = p_id order by l.orden, l.id for update) x;
    if v_n = 0 then
      raise exception 'inventario: el documento no tiene líneas' using errcode = '23514', hint = 'inventario_sin_lineas';
    end if;
    if v_n > 500 then
      raise exception 'inventario: un documento lleva como mucho 500 líneas' using errcode = '23514', hint = 'inventario_lineas_tope';
    end if;

    -- 4) Bodegas y productos con for share: chocan con el update que los
    -- archiva o les cambia el seguimiento
    for b in select k.tipo, k.archivado_en from public.inventario_bodegas k
              where k.id in (d.bodega_id, d.bodega_destino_id) order by k.id for share loop
      if b.tipo <> 'interna' then
        raise exception 'inventario: un documento mueve existencias entre bodegas internas'
          using errcode = '23514', hint = 'inventario_bodega_virtual';
      end if;
      if b.archivado_en is not null then
        raise exception 'inventario: la bodega está archivada' using errcode = '23514', hint = 'inventario_bodega_archivada';
      end if;
    end loop;
    select string_agg(x.codigo, ', ' order by x.codigo) into v_texto
      from (select k.codigo, k.archivado_en from public.productos k
             where k.id in (select l.producto_id from public.inventario_lineas l where l.documento_id = p_id)
             order by k.id for share) x
     where x.archivado_en is not null;
    if v_texto is not null then
      raise exception 'inventario: productos archivados: %', v_texto using errcode = '23514', hint = 'inventario_producto_archivado';
    end if;
    select string_agg(distinct k.codigo, ', ') into v_texto
      from public.inventario_lineas l join public.productos k on k.id = l.producto_id
     where l.documento_id = p_id and k.tipo <> 'bien';
    if v_texto is not null then
      raise exception 'inventario: un servicio no mueve existencias: %', v_texto using errcode = '23514', hint = 'inventario_servicio';
    end if;
    select string_agg(distinct k.codigo, ', ') into v_texto
      from public.inventario_lineas l join public.productos k on k.id = l.producto_id
     where l.documento_id = p_id and k.seguimiento = 'ninguno' and l.lote_codigo is not null;
    if v_texto is not null then
      raise exception 'inventario: productos sin lote ni serie: %', v_texto using errcode = '23514', hint = 'inventario_sin_seguimiento';
    end if;
    select string_agg(distinct k.codigo, ', ') into v_texto
      from public.inventario_lineas l join public.productos k on k.id = l.producto_id
     where l.documento_id = p_id and k.seguimiento <> 'ninguno' and l.lote_codigo is null;
    if v_texto is not null then
      raise exception 'inventario: productos que llevan lote o serie: %', v_texto using errcode = '23514', hint = 'inventario_lote_requerido';
    end if;
    select string_agg(distinct k.codigo, ', ') into v_texto
      from public.inventario_lineas l join public.productos k on k.id = l.producto_id
     where l.documento_id = p_id and k.seguimiento = 'serie'
       and not (l.cantidad_base = 1 or (d.tipo = 'conteo' and l.cantidad_base = 0));
    if v_texto is null and d.tipo = 'conteo' then
      select string_agg(x.codigo, ', ') into v_texto
        from (select k.codigo from public.inventario_lineas l join public.productos k on k.id = l.producto_id
               where l.documento_id = p_id and k.seguimiento = 'serie'
               group by k.codigo, l.lote_codigo having sum(l.cantidad_base) not in (0, 1)) x;
    end if;
    if v_texto is not null then
      raise exception 'inventario: una serie es una sola unidad: %', v_texto using errcode = '23514', hint = 'inventario_serie_unitaria';
    end if;
    if d.tipo = 'conteo' and exists (select 1 from public.inventario_lineas l where l.documento_id = p_id and not l.contada) then
      raise exception 'inventario: hay líneas sin contar' using errcode = '23514', hint = 'inventario_conteo_sin_contar';
    end if;
    if d.tipo in ('entrada', 'conteo') then
      select string_agg(distinct k.codigo, ', ') into v_texto
        from public.inventario_lineas l
        join public.inventario_lineas_costos c on c.linea_id = l.id
        join public.productos k on k.id = l.producto_id
       where l.documento_id = p_id and (c.producto_id <> l.producto_id or c.unidad <> l.unidad);
      if v_texto is not null then
        raise exception 'inventario: la unidad o el producto cambiaron después del costo: %', v_texto
          using errcode = '23514', hint = 'inventario_costo_desactualizado';
      end if;
    end if;
    if d.tipo = 'entrada' then
      select string_agg(distinct k.codigo, ', ') into v_texto
        from public.inventario_lineas l
        join public.productos k on k.id = l.producto_id
        left join public.inventario_lineas_costos c on c.linea_id = l.id
       where l.documento_id = p_id and c.linea_id is null;
      if v_texto is not null then
        raise exception 'inventario: entrada sin costo: %', v_texto using errcode = '23514', hint = 'inventario_sin_costo';
      end if;
    end if;
    select array_agg(distinct l.producto_id order by l.producto_id) into v_productos
      from public.inventario_lineas l where l.documento_id = p_id;
  else
    -- Anular: los productos de los movimientos sin reverso. Las líneas de un
    -- publicado ya no cambian; sin comprobación de archivados (el reverso
    -- tiene que poder escribirse)
    select array_agg(distinct m.producto_id order by m.producto_id) into v_productos
      from public.inventario_movimientos m where m.documento_id = p_id;
  end if;

  -- 5) Costos por producto: la fila que serializa todo lo que mueve un
  -- producto, en orden de producto_id
  insert into public.inventario_costos (producto_id, valor_moneda)
  select x.producto_id, v_moneda from unnest(coalesce(v_productos, '{}')) as x(producto_id) order by x.producto_id
  on conflict (producto_id) do nothing;
  perform 1 from public.inventario_costos c where c.producto_id = any (v_productos) order by c.producto_id for update;
  select string_agg(k.codigo, ', ' order by k.codigo) into v_texto
    from public.inventario_costos c join public.productos k on k.id = c.producto_id
   where c.producto_id = any (v_productos) and c.valor <> 0 and c.valor_moneda <> v_moneda;
  if v_texto is not null then
    raise exception 'inventario: el costo de % está en otra moneda; la moneda base cambió', v_texto
      using errcode = '23514', hint = 'inventario_moneda';
  end if;

  -- 6) Lotes: la entrada los crea (con el primer vencimiento de sus
  -- líneas); el conteo, solo los que no existen con algo contado; la salida
  -- y el traslado los exigen
  if not v_anular and d.tipo = 'entrada' then
    insert into public.inventario_lotes (producto_id, codigo, vencimiento, creado_via)
    select distinct on (l.producto_id, l.lote_codigo) l.producto_id, l.lote_codigo, l.lote_vencimiento, 'sistema'
      from public.inventario_lineas l
     where l.documento_id = p_id and l.lote_codigo is not null
     order by l.producto_id, l.lote_codigo, l.lote_vencimiento nulls last
    on conflict (producto_id, codigo) do nothing;
    select string_agg(distinct k.codigo || ' ' || l.lote_codigo, ', ') into v_texto
      from public.inventario_lineas l
      join public.inventario_lotes lo on lo.producto_id = l.producto_id and lo.codigo = l.lote_codigo
      join public.productos k on k.id = l.producto_id
     where l.documento_id = p_id and l.lote_vencimiento is not null and lo.vencimiento is distinct from l.lote_vencimiento;
    if v_texto is not null then
      raise exception 'inventario: el lote ya existe con otro vencimiento: %', v_texto
        using errcode = '23514', hint = 'inventario_lote_vencimiento';
    end if;
  elsif not v_anular and d.tipo = 'conteo' then
    insert into public.inventario_lotes (producto_id, codigo, vencimiento, creado_via)
    select l.producto_id, l.lote_codigo,
           (array_agg(l.lote_vencimiento order by l.orden, l.id) filter (where l.lote_vencimiento is not null))[1], 'sistema'
      from public.inventario_lineas l
     where l.documento_id = p_id and l.lote_codigo is not null
     group by l.producto_id, l.lote_codigo
    having sum(l.cantidad_base) > 0
     order by l.producto_id, l.lote_codigo
    on conflict (producto_id, codigo) do nothing;
  elsif not v_anular then
    select string_agg(distinct k.codigo || ' ' || l.lote_codigo, ', ') into v_texto
      from public.inventario_lineas l
      join public.productos k on k.id = l.producto_id
      left join public.inventario_lotes lo on lo.producto_id = l.producto_id and lo.codigo = l.lote_codigo
     where l.documento_id = p_id and l.lote_codigo is not null and lo.id is null;
    if v_texto is not null then
      raise exception 'inventario: lotes o series que no existen: %', v_texto using errcode = '23514', hint = 'inventario_lote_no_existe';
    end if;
  end if;

  -- 7) Saldos: las filas que faltan y luego todas las de los productos del
  -- documento en sus bodegas, for update en orden de clave
  insert into public.inventario_saldos (producto_id, bodega_id, lote_id)
  select k.producto_id, k.bodega_id, k.lote_id
    from (select l.producto_id, x.bodega_id, lo.id as lote_id
            from public.inventario_lineas l
            cross join lateral (values (d.bodega_id), (d.bodega_destino_id)) as x(bodega_id)
            left join public.inventario_lotes lo on lo.producto_id = l.producto_id and lo.codigo = l.lote_codigo
           where not v_anular and l.documento_id = p_id and x.bodega_id is not null
             and (l.lote_codigo is null or lo.id is not null)
          union
          select m.producto_id, x.bodega_id, m.lote_id
            from public.inventario_movimientos m
            cross join lateral (values (m.desde_id), (m.hacia_id)) as x(bodega_id)
           where v_anular and m.documento_id = p_id and x.bodega_id not in (v_proveedor, v_cliente, v_ajuste)) k
   where not exists (select 1 from public.inventario_saldos s
                      where s.producto_id = k.producto_id and s.bodega_id = k.bodega_id and s.lote_id is not distinct from k.lote_id)
   order by k.producto_id, k.bodega_id, k.lote_id
  on conflict on constraint inventario_saldos_clave do nothing;
  perform 1 from public.inventario_saldos s
   where s.producto_id = any (v_productos) and s.bodega_id = any (array[d.bodega_id, d.bodega_destino_id])
   order by s.producto_id, s.bodega_id, s.lote_id
     for update;

  -- 8) Conteo: el saldo visto de cada línea contra el saldo bloqueado
  if not v_anular and d.tipo = 'conteo' then
    select string_agg(distinct k.codigo || coalesce(' ' || l.lote_codigo, ''), ', ') into v_texto
      from public.inventario_lineas l
      join public.productos k on k.id = l.producto_id
      left join public.inventario_lotes lo on lo.producto_id = l.producto_id and lo.codigo = l.lote_codigo
      left join public.inventario_saldos s on s.producto_id = l.producto_id and s.bodega_id = d.bodega_id
                                           and ((l.lote_codigo is null and s.lote_id is null) or s.lote_id = lo.id)
     where l.documento_id = p_id and l.cantidad_sistema is distinct from coalesce(s.cantidad, 0);
    if v_texto is not null then
      raise exception 'inventario: el saldo cambió desde que se contó: %; actualiza los saldos del conteo', v_texto
        using errcode = '40001', hint = 'inventario_conteo_desactualizado';
    end if;
  end if;

  -- 9) Movimientos, en el orden de las líneas (al anular, el último que
  -- entró sale primero). e es el valor de una entrada cuando se conoce;
  -- promedio pide el costo promedio vigente (conteo positivo sin costo en
  -- sus líneas); sin_costo es el reverso de una salida que no tuvo costo
  for r in
    select l.orden::bigint as o1, l.id as o2, l.id as linea_id, l.producto_id, lo.id as lote_id,
           case d.tipo when 'entrada' then v_proveedor else d.bodega_id end as desde_id,
           case d.tipo when 'entrada' then d.bodega_id when 'salida' then v_cliente else d.bodega_destino_id end as hacia_id,
           l.cantidad_base::numeric as cantidad,
           case when d.tipo = 'entrada' then round(l.cantidad * c.costo_unitario, 4) end as e,
           false as sin_costo, null::bigint as revierte_id, false as promedio
      from public.inventario_lineas l
      left join public.inventario_lotes lo on lo.producto_id = l.producto_id and lo.codigo = l.lote_codigo
      left join public.inventario_lineas_costos c on c.linea_id = l.id
     where not v_anular and d.tipo <> 'conteo' and l.documento_id = p_id
    union all
    select g.o1, g.o2, g.o2, g.producto_id, g.lote_id,
           case when g.dif > 0 then v_ajuste else d.bodega_id end,
           case when g.dif > 0 then d.bodega_id else v_ajuste end,
           abs(g.dif),
           case when g.dif > 0 and g.costo is not null then round(g.dif * g.costo / g.factor, 4) end,
           false, null::bigint, g.dif > 0 and g.costo is null
      from (select x.*, x.contado - coalesce(s.cantidad, 0) as dif
              from (select l.producto_id, l.lote_codigo, lo.id as lote_id,
                           (array_agg(l.orden order by l.orden, l.id))[1]::bigint as o1,
                           (array_agg(l.id order by l.orden, l.id))[1] as o2,
                           sum(l.cantidad_base) as contado,
                           (array_agg(c.costo_unitario order by l.orden, l.id) filter (where c.costo_unitario is not null))[1] as costo,
                           (array_agg(l.factor order by l.orden, l.id) filter (where c.costo_unitario is not null))[1] as factor
                      from public.inventario_lineas l
                      left join public.inventario_lotes lo on lo.producto_id = l.producto_id and lo.codigo = l.lote_codigo
                      left join public.inventario_lineas_costos c on c.linea_id = l.id
                     where l.documento_id = p_id
                     group by l.producto_id, l.lote_codigo, lo.id) x
              left join public.inventario_saldos s on s.producto_id = x.producto_id and s.bodega_id = d.bodega_id
                                                   and ((x.lote_codigo is null and s.lote_id is null) or s.lote_id = x.lote_id)) g
     where not v_anular and d.tipo = 'conteo' and g.dif <> 0
    union all
    select -m.id, null::uuid, m.linea_id, m.producto_id, m.lote_id, m.hacia_id, m.desde_id, m.cantidad,
           case when v.costo_unitario is not null then -v.valor end,
           v.costo_unitario is null, m.id, false
      from public.inventario_movimientos m
      join public.inventario_movimientos_valor v on v.movimiento_id = m.id
     where v_anular and m.documento_id = p_id and m.revierte_id is null
       and not exists (select 1 from public.inventario_movimientos x where x.revierte_id = m.id)
    order by 1, 2
  loop
    v_entra := r.hacia_id not in (v_proveedor, v_cliente, v_ajuste);
    v_sale := r.desde_id not in (v_proveedor, v_cliente, v_ajuste);
    select c.cantidad, c.valor, c.costo_promedio into v_q, v_v, v_c
      from public.inventario_costos c where c.producto_id = r.producto_id;

    if v_entra and not v_sale then
      v_q2 := v_q + r.cantidad;
      if r.sin_costo then
        -- Reverso de una salida sin costo: vale 0 y C sigue como estaba
        v_valor := 0;
        v_v2 := v_v;
        v_c2 := v_c;
        v_cu := null;
      else
        v_e := case when r.promedio then round(r.cantidad * v_c, 4) else r.e end;
        if v_e is null then
          raise exception 'inventario: sin costo para valorar la entrada de %',
                (select k.codigo from public.productos k where k.id = r.producto_id)
            using errcode = '23514', hint = 'inventario_sin_costo';
        end if;
        if v_q >= 0 then
          v_valor := v_e;
          v_v2 := v_v + v_e;
          v_c2 := round(v_v2 / v_q2, 4);
        else
          -- Entrada sobre cantidad negativa (solo con negativas): revaluación
          v_c2 := round(v_e / r.cantidad, 4);
          v_v2 := round(v_q2 * v_c2, 4);
          v_valor := v_v2 - v_v;
        end if;
        v_cu := round(v_e / r.cantidad, 4);
      end if;
    elsif v_sale and not v_entra then
      v_q2 := v_q - r.cantidad;
      if v_q > 0 and r.cantidad = v_q then
        v_valor := -v_v;
      elsif v_q > 0 then
        v_valor := -round(v_v * r.cantidad / v_q, 4);
      else
        v_valor := case when v_c is null then 0 else -round(r.cantidad * v_c, 4) end;
      end if;
      v_v2 := v_v + v_valor;
      v_c2 := v_c;
      v_cu := case when v_c is null then null else round(-v_valor / r.cantidad, 4) end;
    else
      -- Traslado entre internas: sin valor
      v_q2 := v_q;
      v_v2 := v_v;
      v_c2 := v_c;
      v_valor := 0;
      v_cu := v_c;
    end if;

    if v_sale then
      update public.inventario_saldos s set cantidad = s.cantidad - r.cantidad, updated_at = now()
       where s.producto_id = r.producto_id and s.bodega_id = r.desde_id and s.lote_id is not distinct from r.lote_id;
      get diagnostics v_n = row_count;
      if v_n <> 1 then
        raise exception 'inventario: falta la fila de saldo de origen' using errcode = 'P0002', hint = 'inventario_saldo_falta';
      end if;
    end if;
    if v_entra then
      update public.inventario_saldos s set cantidad = s.cantidad + r.cantidad, updated_at = now()
       where s.producto_id = r.producto_id and s.bodega_id = r.hacia_id and s.lote_id is not distinct from r.lote_id;
      get diagnostics v_n = row_count;
      if v_n <> 1 then
        raise exception 'inventario: falta la fila de saldo de destino' using errcode = 'P0002', hint = 'inventario_saldo_falta';
      end if;
    end if;

    insert into public.inventario_movimientos (documento_id, linea_id, producto_id, lote_id, desde_id, hacia_id, cantidad, fecha,
                                               revierte_id, autor_id)
    values (p_id, r.linea_id, r.producto_id, r.lote_id, r.desde_id, r.hacia_id, r.cantidad, d.fecha, r.revierte_id, auth.uid())
    returning id into v_mov;
    v_ids := v_ids || v_mov;
    insert into public.inventario_movimientos_valor (movimiento_id, costo_unitario, costo_unitario_moneda, valor, valor_moneda,
                                                     cantidad_despues, valor_despues, valor_despues_moneda,
                                                     costo_promedio_despues, costo_promedio_despues_moneda)
    values (v_mov, v_cu, case when v_cu is not null then v_moneda end, v_valor, v_moneda,
            v_q2, v_v2, v_moneda, v_c2, case when v_c2 is not null then v_moneda end);
    update public.inventario_costos c
       set cantidad = v_q2, valor = v_v2, valor_moneda = v_moneda, costo_promedio = v_c2,
           costo_promedio_moneda = case when v_c2 is not null then v_moneda end, updated_at = now()
     where c.producto_id = r.producto_id;
  end loop;

  -- 10) Existencias, con cada saldo tocado antes (después menos lo movido)
  -- y después: con lote nunca negativo; sin lote, negativo y menor que
  -- antes solo con negativas admitidas; una serie suma 0 o 1 en todas las
  -- bodegas internas
  with neto as (
    select x.producto_id, x.bodega_id, x.lote_id, sum(x.q) as q
      from (select m.producto_id, m.hacia_id as bodega_id, m.lote_id, m.cantidad as q
              from public.inventario_movimientos m where m.id = any (v_ids)
            union all
            select m.producto_id, m.desde_id, m.lote_id, -m.cantidad
              from public.inventario_movimientos m where m.id = any (v_ids)) x
     group by x.producto_id, x.bodega_id, x.lote_id
  )
  select string_agg(k.codigo || ' en ' || bo.codigo || coalesce(' lote ' || lo.codigo, ''), ', ' order by k.codigo, bo.codigo)
    into v_texto
    from neto n
    join public.inventario_saldos s on s.producto_id = n.producto_id and s.bodega_id = n.bodega_id
                                    and s.lote_id is not distinct from n.lote_id
    join public.productos k on k.id = n.producto_id
    join public.inventario_bodegas bo on bo.id = n.bodega_id
    left join public.inventario_lotes lo on lo.id = n.lote_id
   where s.cantidad < 0 and (n.lote_id is not null or (not v_negativas and n.q < 0));
  if v_texto is not null then
    raise exception 'inventario: no hay existencias suficientes: %', v_texto using errcode = '23514', hint = 'inventario_sin_existencias';
  end if;
  select string_agg(distinct k.codigo || ' serie ' || lo.codigo, ', ') into v_texto
    from public.inventario_movimientos m
    join public.inventario_lotes lo on lo.id = m.lote_id
    join public.productos k on k.id = m.producto_id and k.seguimiento = 'serie'
   where m.id = any (v_ids)
     and (select coalesce(sum(s.cantidad), 0) from public.inventario_saldos s where s.lote_id = m.lote_id) not in (0, 1);
  if v_texto is not null then
    raise exception 'inventario: una serie quedaría repetida: %', v_texto using errcode = '23514', hint = 'inventario_serie_repetida';
  end if;

  -- 11) Número, sello y transición (estados.transicion en audit_log)
  if not v_anular then
    v_numero := public.series_siguiente('inventario_' || d.tipo, d.fecha);
    update public.inventario_documentos k set numero = v_numero, publicado_en = now(), publicado_por = auth.uid() where k.id = p_id;
    perform public.aplicar_transicion('inventario_documento', p_id, 'borrador', 'publicado');
    return v_numero;
  end if;
  update public.inventario_documentos k
     set anulado_en = now(), anulado_por = auth.uid(), anulacion_motivo = btrim(p_motivo)
   where k.id = p_id;
  perform public.aplicar_transicion('inventario_documento', p_id, 'publicado', 'anulado');
  return d.numero;
exception
  when lock_not_available or deadlock_detected then
    raise exception 'inventario: otro documento está moviendo estos productos; inténtalo de nuevo'
      using errcode = sqlstate, hint = 'inventario_ocupado';
end;
$$;

revoke execute on function public.inventario_aplicar(uuid, boolean, text) from public, anon, authenticated, service_role;

-- Las dos de la API. security definer: comprueban a mano lo que la RLS no
-- les aplica (sesión, módulo activo, permiso y segundo factor) y fallan sin
-- dejar rastro. Dentro, aplicar_transicion corre como el dueño (la RLS del
-- documento no se le aplica): lo sustituyen el for update con el estado ya
-- comprobado y has_perm, que lee auth.uid() de la sesión.
create or replace function public.inventario_publicar(p_id uuid)
returns text language plpgsql security definer set search_path = public, pg_temp set lock_timeout = '3s' as $$
begin
  if auth.uid() is null or not public.has_modulo('inventario') or not public.puede_ver_app('inventario')
     or not public.has_perm('publicar_inventario') or not public.mfa_ok() then
    raise exception 'inventario: no tienes permiso para publicar documentos de existencias'
      using errcode = '42501', hint = 'inventario_sin_permiso';
  end if;
  return public.inventario_aplicar(p_id, false, null);
end;
$$;

revoke execute on function public.inventario_publicar(uuid) from public, anon;
grant execute on function public.inventario_publicar(uuid) to authenticated;

create or replace function public.inventario_anular(p_id uuid, p_motivo text)
returns void language plpgsql security definer set search_path = public, pg_temp set lock_timeout = '3s' as $$
begin
  if auth.uid() is null or not public.has_modulo('inventario') or not public.puede_ver_app('inventario')
     or not public.has_perm('publicar_inventario') or not public.mfa_ok() then
    raise exception 'inventario: no tienes permiso para anular documentos de existencias'
      using errcode = '42501', hint = 'inventario_sin_permiso';
  end if;
  if p_motivo is null or char_length(btrim(p_motivo)) not between 3 and 300 then
    raise exception 'inventario: el motivo de la anulación lleva de 3 a 300 caracteres' using errcode = '22023', hint = 'inventario_motivo';
  end if;
  perform public.inventario_aplicar(p_id, true, p_motivo);
end;
$$;

revoke execute on function public.inventario_anular(uuid, text) from public, anon;
grant execute on function public.inventario_anular(uuid, text) to authenticated;

-- ============ 5) Búsqueda, kardex e importación ============
-- security invoker: la RLS de quien llama decide filas y costos. Sin
-- ver_costos, las columnas de costo salen nulas (left join a tablas que no
-- ve).

-- Saldos por producto y bodega (o por lote). Con p_nivel parte de los
-- niveles: un producto agotado o sin fila de saldo sale «bajo». Los niveles
-- se comparan siempre por producto y bodega. Tope de 200 por página
create or replace function public.inventario_saldos_buscar(
  p_q text default null,
  p_bodega uuid default null,
  p_categoria uuid default null,
  p_por_lote boolean default false,
  p_nivel text default null,
  p_con_cero boolean default false,
  p_producto uuid default null,
  p_limite int default 50,
  p_desde int default 0
)
returns table (producto_id uuid, producto_codigo text, producto_nombre text, unidad_base text,
               bodega_id uuid, bodega_codigo text, bodega_nombre text, lote_id uuid, lote_codigo text,
               vencimiento date, cantidad numeric, minimo numeric, maximo numeric, nivel text,
               costo_promedio numeric, valor numeric, moneda text, total bigint)
language sql stable security invoker set search_path = public, pg_temp as $$
  with recursive cats(id, prof) as (
    select c.id, 1 from public.productos_categorias c where p_categoria is not null and c.id = p_categoria
    union
    select c.id, k.prof + 1 from public.productos_categorias c join cats k on c.padre_id = k.id where k.prof < 10
  ),
  b as (
    select '%' || replace(replace(replace(nullif(btrim(p_q), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%' as patron,
           nullif(upper(regexp_replace(coalesce(p_q, ''), '[[:space:]]', '', 'g')), '') as codigo
  ),
  pb as (
    select s.producto_id, s.bodega_id, sum(s.cantidad) as cantidad
      from public.inventario_saldos s group by s.producto_id, s.bodega_id
  ),
  base as (
    select s.producto_id, s.bodega_id, case when coalesce(p_por_lote, false) then s.lote_id end as lote_id, sum(s.cantidad) as cantidad
      from public.inventario_saldos s
     where p_nivel is null
     group by s.producto_id, s.bodega_id, case when coalesce(p_por_lote, false) then s.lote_id end
    union all
    select n.producto_id, n.bodega_id, null::uuid, coalesce(x.cantidad, 0)
      from public.inventario_niveles n
      left join pb x on x.producto_id = n.producto_id and x.bodega_id = n.bodega_id
     where p_nivel is not null
  ),
  filas as (
    select f.producto_id, f.bodega_id, f.lote_id, f.cantidad, n.minimo, n.maximo,
           case when n.minimo is not null and coalesce(x.cantidad, 0) < n.minimo then 'bajo'
                when n.maximo is not null and coalesce(x.cantidad, 0) > n.maximo then 'sobre' end as nivel
      from base f
      left join public.inventario_niveles n on n.producto_id = f.producto_id and n.bodega_id = f.bodega_id
      left join pb x on x.producto_id = f.producto_id and x.bodega_id = f.bodega_id
  )
  select f.producto_id, p.codigo, p.nombre, p.unidad_base,
         f.bodega_id, k.codigo, k.nombre, f.lote_id, l.codigo,
         l.vencimiento, f.cantidad, f.minimo, f.maximo, f.nivel,
         c.costo_promedio::numeric, round(f.cantidad * c.costo_promedio, 4), coalesce(c.costo_promedio_moneda, c.valor_moneda)::text,
         count(*) over ()
    from filas f
    join public.productos p on p.id = f.producto_id
    join public.inventario_bodegas k on k.id = f.bodega_id
    left join public.inventario_lotes l on l.id = f.lote_id
    left join public.inventario_costos c on c.producto_id = f.producto_id
   cross join b
   where (b.patron is null or p.codigo ilike b.patron or p.nombre ilike b.patron or p.codigo = b.codigo)
     and (p_bodega is null or f.bodega_id = p_bodega)
     and (p_producto is null or f.producto_id = p_producto)
     and (p_categoria is null or p.categoria_id in (select cats.id from cats))
     and (p_nivel is null or f.nivel = p_nivel)
     and (p_nivel is not null or coalesce(p_con_cero, false) or f.cantidad <> 0)
   order by p.codigo, k.codigo, l.vencimiento nulls last, l.codigo
   limit least(greatest(coalesce(p_limite, 50), 1), 200)
  offset greatest(coalesce(p_desde, 0), 0);
$$;

revoke execute on function public.inventario_saldos_buscar(text, uuid, uuid, boolean, text, boolean, uuid, int, int) from public, anon;
grant execute on function public.inventario_saldos_buscar(text, uuid, uuid, boolean, text, boolean, uuid, int, int) to authenticated;

-- Kardex en orden de registro, paginado por p_despues (el último id de la
-- página anterior). Sin p_bodega, entra y sale respecto de las internas en
-- conjunto; con ella, respecto de esa bodega. El acumulado de cada fila es
-- la suma de todos los movimientos con id menor o igual: las fechas solo
-- eligen qué filas se muestran. Tope de 500 por página
create or replace function public.inventario_kardex(
  p_producto uuid,
  p_bodega uuid default null,
  p_desde date default null,
  p_hasta date default null,
  p_limite int default 100,
  p_despues bigint default null
)
returns table (movimiento_id bigint, fecha date, documento_id uuid, documento_tipo text, documento_numero text,
               desde_codigo text, hacia_codigo text, lote_codigo text, entra numeric, sale numeric,
               cantidad_acumulada numeric, revierte_id bigint, costo_unitario numeric, valor numeric,
               costo_promedio_despues numeric, moneda text)
language sql stable security invoker set search_path = public, pg_temp as $$
  with m as (
    select x.id, x.fecha, x.documento_id, x.desde_id, x.hacia_id, x.lote_id, x.revierte_id,
           case when p_bodega is null then case when hk.tipo = 'interna' then x.cantidad else 0 end
                when x.hacia_id = p_bodega then x.cantidad else 0 end as entra,
           case when p_bodega is null then case when dk.tipo = 'interna' then x.cantidad else 0 end
                when x.desde_id = p_bodega then x.cantidad else 0 end as sale,
           dk.codigo as desde_codigo, hk.codigo as hacia_codigo
      from public.inventario_movimientos x
      join public.inventario_bodegas dk on dk.id = x.desde_id
      join public.inventario_bodegas hk on hk.id = x.hacia_id
     where x.producto_id = p_producto
       and (p_bodega is null or p_bodega in (x.desde_id, x.hacia_id))
  ),
  a as (
    select m.*, sum(m.entra - m.sale) over (order by m.id) as acumulada from m
  )
  select a.id, a.fecha, a.documento_id, d.tipo, d.numero, a.desde_codigo, a.hacia_codigo, l.codigo,
         a.entra, a.sale, a.acumulada, a.revierte_id,
         v.costo_unitario::numeric, v.valor::numeric, v.costo_promedio_despues::numeric, v.valor_moneda::text
    from a
    join public.inventario_documentos d on d.id = a.documento_id
    left join public.inventario_lotes l on l.id = a.lote_id
    left join public.inventario_movimientos_valor v on v.movimiento_id = a.id
   where (p_despues is null or a.id > p_despues)
     and (p_desde is null or a.fecha >= p_desde)
     and (p_hasta is null or a.fecha <= p_hasta)
   order by a.id
   limit least(greatest(coalesce(p_limite, 100), 1), 500);
$$;

revoke execute on function public.inventario_kardex(uuid, uuid, date, date, int, bigint) from public, anon;
grant execute on function public.inventario_kardex(uuid, uuid, date, date, int, bigint) to authenticated;

-- Saldos iniciales: líneas de un conteo en borrador desde filas ya mapeadas
-- por el navegador (hasta 500 por llamada y por documento). Escribe por la
-- misma RLS y los mismos triggers que el formulario, con creado_via
-- importacion; una fila con costo exige ver_costos. Cada fila en su bloque:
-- un error se anota en ella. Con p_simular todo se deshace al final. No
-- escribe audit_log (los documentos y sus líneas ya llevan su sello)
create or replace function public.inventario_importar_conteo(p_documento uuid, p_filas jsonb, p_simular boolean default true)
returns jsonb language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  v_simular boolean := coalesce(p_simular, true);
  v_costos boolean := public.has_perm('ver_costos');
  v_lineas int;
  v_orden int;
  v_repetidos jsonb;
  v_conteo jsonb := jsonb_build_object('crear', 0, 'error', 0);
  v_filas jsonb := '[]'::jsonb;
  e record;
  v_producto uuid;
  v_cod text;
  v_id uuid;
  v_accion text;
  v_errores jsonb;
  v_msg text;
  v_pista text;
  v_estado text;
begin
  if not (public.has_perm('edit_inventario') and public.puede_ver_app('inventario')) then
    raise exception 'inventario: no tienes permiso para importar saldos' using errcode = '42501', hint = 'inventario_importar';
  end if;
  if p_filas is null or jsonb_typeof(p_filas) <> 'array' or jsonb_array_length(p_filas) > 500 then
    raise exception 'inventario: un lote es una lista de hasta 500 filas' using errcode = '22023', hint = 'inventario_importar_lote';
  end if;
  if not exists (select 1 from public.inventario_documentos d where d.id = p_documento and d.tipo = 'conteo' and d.estado = 'borrador') then
    raise exception 'inventario: el documento no es un conteo en borrador' using errcode = '22023', hint = 'inventario_importar_documento';
  end if;
  select count(*), coalesce(max(l.orden), 0) into v_lineas, v_orden from public.inventario_lineas l where l.documento_id = p_documento;
  if v_lineas + jsonb_array_length(p_filas) > 500 then
    raise exception 'inventario: un documento lleva como mucho 500 líneas' using errcode = '22023', hint = 'inventario_importar_lote';
  end if;

  with x as (
    select a.o::int as i, coalesce(a.v ->> 'fila', a.o::text) as fila,
           upper(regexp_replace(coalesce(a.v ->> 'codigo', ''), '[[:space:]]', '', 'g')) || '|'
             || upper(regexp_replace(coalesce(a.v ->> 'lote', ''), '[[:space:]]', '', 'g')) as clave
      from jsonb_array_elements(p_filas) with ordinality a(v, o)
     where jsonb_typeof(a.v) = 'object'
  ),
  r as (
    select x.clave, string_agg(x.fila, ', ' order by x.i) as filas from x group by x.clave having count(*) > 1
  )
  select coalesce(jsonb_object_agg(x.i::text, r.filas), '{}'::jsonb) into v_repetidos
    from x join r on r.clave = x.clave;

  begin
    for e in select a.o::int as i, a.v as f from jsonb_array_elements(p_filas) with ordinality a(v, o) order by a.o loop
      v_id := null;
      v_errores := '[]'::jsonb;
      if jsonb_typeof(e.f) <> 'object' then
        v_accion := 'error';
        v_errores := jsonb_build_array(jsonb_build_object('pista', 'inventario_importar_fila', 'mensaje', 'la fila no es un objeto'));
      elsif v_repetidos ? e.i::text then
        v_accion := 'error';
        v_errores := jsonb_build_array(jsonb_build_object('pista', 'inventario_importar_repetido',
                                                          'mensaje', 'repetido en las filas ' || (v_repetidos ->> e.i::text)));
      else
        begin
          v_cod := nullif(upper(regexp_replace(coalesce(e.f ->> 'codigo', ''), '[[:space:]]', '', 'g')), '');
          select p.id into v_producto from public.productos p where p.codigo = v_cod;
          if not found then
            raise exception 'inventario: no existe un producto con ese código' using errcode = '23503', hint = 'inventario_importar_codigo';
          end if;
          if nullif(e.f ->> 'costo_unitario', '') is not null and not v_costos then
            raise exception 'inventario: sin permiso para costos' using errcode = '42501', hint = 'inventario_importar_costos';
          end if;
          v_orden := v_orden + 1;
          insert into public.inventario_lineas (documento_id, orden, producto_id, unidad, cantidad, lote_codigo, lote_vencimiento,
                                                contada, creado_via)
          values (p_documento, v_orden, v_producto, nullif(e.f ->> 'unidad', ''), (e.f ->> 'cantidad')::numeric,
                  nullif(e.f ->> 'lote', ''), nullif(e.f ->> 'vencimiento', '')::date, true, 'importacion')
          returning id into v_id;
          if nullif(e.f ->> 'costo_unitario', '') is not null then
            insert into public.inventario_lineas_costos (linea_id, costo_unitario, creado_via)
            values (v_id, (e.f ->> 'costo_unitario')::numeric, 'importacion');
          end if;
          v_accion := 'crear';
        exception when others then
          get stacked diagnostics v_msg = message_text, v_pista = pg_exception_hint, v_estado = returned_sqlstate;
          v_accion := 'error';
          v_id := null;
          v_errores := jsonb_build_array(jsonb_build_object('pista', coalesce(nullif(v_pista, ''), v_estado), 'mensaje', v_msg));
        end;
      end if;

      v_conteo := jsonb_set(v_conteo, array[v_accion], to_jsonb((v_conteo ->> v_accion)::int + 1));
      v_filas := v_filas || jsonb_build_array(jsonb_build_object(
        'fila', case when jsonb_typeof(e.f) = 'object' and e.f ? 'fila' then e.f -> 'fila' else to_jsonb(e.i) end,
        'accion', v_accion,
        'linea_id', case when v_simular then null else v_id end,
        'errores', v_errores));
    end loop;

    if v_simular then
      raise exception 'inventario: simulacro' using errcode = 'PPSIM';
    end if;
  exception when sqlstate 'PPSIM' then
    null;
  end;

  return v_conteo || jsonb_build_object('filas', v_filas);
end;
$$;

revoke execute on function public.inventario_importar_conteo(uuid, jsonb, boolean) from public, anon;
grant execute on function public.inventario_importar_conteo(uuid, jsonb, boolean) to authenticated;

-- ============ 6) RLS, grants y políticas ============
alter table public.inventario_bodegas enable row level security;
alter table public.inventario_lotes enable row level security;
alter table public.inventario_documentos enable row level security;
alter table public.inventario_lineas enable row level security;
alter table public.inventario_lineas_costos enable row level security;
alter table public.inventario_movimientos enable row level security;
alter table public.inventario_movimientos_valor enable row level security;
alter table public.inventario_saldos enable row level security;
alter table public.inventario_costos enable row level security;
alter table public.inventario_niveles enable row level security;

revoke all on table public.inventario_bodegas, public.inventario_lotes, public.inventario_documentos, public.inventario_lineas,
                    public.inventario_lineas_costos, public.inventario_movimientos, public.inventario_movimientos_valor,
                    public.inventario_saldos, public.inventario_costos, public.inventario_niveles from anon, authenticated, service_role;

-- Lectura para todas; la escritura por columna. Libro, valor, saldos y
-- costos no los escribe nadie de la API: solo inventario_aplicar
grant select on table public.inventario_bodegas, public.inventario_lotes, public.inventario_documentos, public.inventario_lineas,
                      public.inventario_lineas_costos, public.inventario_movimientos, public.inventario_movimientos_valor,
                      public.inventario_saldos, public.inventario_costos, public.inventario_niveles to authenticated, service_role;
grant insert (id, codigo, nombre, archivado_en, creado_via) on table public.inventario_bodegas to authenticated;
grant update (nombre, archivado_en) on table public.inventario_bodegas to authenticated;
grant delete on table public.inventario_bodegas to authenticated;
grant update (vencimiento) on table public.inventario_lotes to authenticated;
grant insert (id, tipo, fecha, bodega_id, bodega_destino_id, referencia, notas, creado_via) on table public.inventario_documentos to authenticated;
grant update (fecha, bodega_id, bodega_destino_id, referencia, notas) on table public.inventario_documentos to authenticated;
grant delete on table public.inventario_documentos to authenticated;
grant insert (documento_id, orden, producto_id, unidad, cantidad, lote_codigo, lote_vencimiento, contada, creado_via)
  on table public.inventario_lineas to authenticated;
grant update (orden, producto_id, unidad, cantidad, lote_codigo, lote_vencimiento, cantidad_sistema, contada)
  on table public.inventario_lineas to authenticated;
grant delete on table public.inventario_lineas to authenticated;
grant insert (linea_id, costo_unitario, creado_via) on table public.inventario_lineas_costos to authenticated;
grant update (costo_unitario) on table public.inventario_lineas_costos to authenticated;
grant delete on table public.inventario_lineas_costos to authenticated;
grant insert (producto_id, bodega_id, minimo, maximo, creado_via) on table public.inventario_niveles to authenticated;
grant update (minimo, maximo) on table public.inventario_niveles to authenticated;
grant delete on table public.inventario_niveles to authenticated;
-- service role: escribe bodegas, documentos, líneas, costos de líneas y
-- niveles, sin truncate; no publica (inventario_publicar exige sesión)
grant insert, update, delete on table public.inventario_bodegas, public.inventario_documentos, public.inventario_lineas,
                                      public.inventario_lineas_costos, public.inventario_niveles to service_role;

-- Bodegas: leer con Existencias, escribir con edit_inventario, borrar un
-- administrador (las del sistema las frena el trigger; las usadas, la llave)
drop policy if exists inventario_bodegas_select on public.inventario_bodegas;
create policy inventario_bodegas_select on public.inventario_bodegas
  for select to authenticated using ((select public.puede_ver_app('inventario')));
drop policy if exists inventario_bodegas_insert on public.inventario_bodegas;
create policy inventario_bodegas_insert on public.inventario_bodegas
  for insert to authenticated
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')));
drop policy if exists inventario_bodegas_update on public.inventario_bodegas;
create policy inventario_bodegas_update on public.inventario_bodegas
  for update to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')))
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')));
drop policy if exists inventario_bodegas_delete on public.inventario_bodegas;
create policy inventario_bodegas_delete on public.inventario_bodegas
  for delete to authenticated using ((select public.is_admin()));

-- Lotes: leer; el vencimiento lo corrige quien edita
drop policy if exists inventario_lotes_select on public.inventario_lotes;
create policy inventario_lotes_select on public.inventario_lotes
  for select to authenticated using ((select public.puede_ver_app('inventario')));
drop policy if exists inventario_lotes_update on public.inventario_lotes;
create policy inventario_lotes_update on public.inventario_lotes
  for update to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')))
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')));

-- Documentos: solo en borrador se crean, cambian y borran
drop policy if exists inventario_documentos_select on public.inventario_documentos;
create policy inventario_documentos_select on public.inventario_documentos
  for select to authenticated using ((select public.puede_ver_app('inventario')));
drop policy if exists inventario_documentos_insert on public.inventario_documentos;
create policy inventario_documentos_insert on public.inventario_documentos
  for insert to authenticated
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')) and estado = 'borrador');
drop policy if exists inventario_documentos_update on public.inventario_documentos;
create policy inventario_documentos_update on public.inventario_documentos
  for update to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')) and estado = 'borrador')
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')) and estado = 'borrador');
drop policy if exists inventario_documentos_delete on public.inventario_documentos;
create policy inventario_documentos_delete on public.inventario_documentos
  for delete to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')) and estado = 'borrador');

-- Líneas: las de un borrador
drop policy if exists inventario_lineas_select on public.inventario_lineas;
create policy inventario_lineas_select on public.inventario_lineas
  for select to authenticated using ((select public.puede_ver_app('inventario')));
drop policy if exists inventario_lineas_insert on public.inventario_lineas;
create policy inventario_lineas_insert on public.inventario_lineas
  for insert to authenticated
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario'))
              and exists (select 1 from public.inventario_documentos d
                           where d.id = inventario_lineas.documento_id and d.estado = 'borrador'));
drop policy if exists inventario_lineas_update on public.inventario_lineas;
create policy inventario_lineas_update on public.inventario_lineas
  for update to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario'))
         and exists (select 1 from public.inventario_documentos d
                      where d.id = inventario_lineas.documento_id and d.estado = 'borrador'))
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario'))
              and exists (select 1 from public.inventario_documentos d
                           where d.id = inventario_lineas.documento_id and d.estado = 'borrador'));
drop policy if exists inventario_lineas_delete on public.inventario_lineas;
create policy inventario_lineas_delete on public.inventario_lineas
  for delete to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario'))
         and exists (select 1 from public.inventario_documentos d
                      where d.id = inventario_lineas.documento_id and d.estado = 'borrador'));

-- Costos de líneas: verlos con ver_costos; escribirlos con edit_inventario
-- y ver_costos, en un borrador
drop policy if exists inventario_lineas_costos_select on public.inventario_lineas_costos;
create policy inventario_lineas_costos_select on public.inventario_lineas_costos
  for select to authenticated using ((select public.has_perm('ver_costos')) and (select public.puede_ver_app('inventario')));
drop policy if exists inventario_lineas_costos_insert on public.inventario_lineas_costos;
create policy inventario_lineas_costos_insert on public.inventario_lineas_costos
  for insert to authenticated
  with check ((select public.has_perm('edit_inventario')) and (select public.has_perm('ver_costos'))
              and (select public.puede_ver_app('inventario'))
              and exists (select 1 from public.inventario_lineas l join public.inventario_documentos d on d.id = l.documento_id
                           where l.id = inventario_lineas_costos.linea_id and d.estado = 'borrador'));
drop policy if exists inventario_lineas_costos_update on public.inventario_lineas_costos;
create policy inventario_lineas_costos_update on public.inventario_lineas_costos
  for update to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.has_perm('ver_costos'))
         and (select public.puede_ver_app('inventario'))
         and exists (select 1 from public.inventario_lineas l join public.inventario_documentos d on d.id = l.documento_id
                      where l.id = inventario_lineas_costos.linea_id and d.estado = 'borrador'))
  with check ((select public.has_perm('edit_inventario')) and (select public.has_perm('ver_costos'))
              and (select public.puede_ver_app('inventario'))
              and exists (select 1 from public.inventario_lineas l join public.inventario_documentos d on d.id = l.documento_id
                           where l.id = inventario_lineas_costos.linea_id and d.estado = 'borrador'));
drop policy if exists inventario_lineas_costos_delete on public.inventario_lineas_costos;
create policy inventario_lineas_costos_delete on public.inventario_lineas_costos
  for delete to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.has_perm('ver_costos'))
         and (select public.puede_ver_app('inventario'))
         and exists (select 1 from public.inventario_lineas l join public.inventario_documentos d on d.id = l.documento_id
                      where l.id = inventario_lineas_costos.linea_id and d.estado = 'borrador'));

-- Libro, saldos (cantidades) y costos: solo lectura; el costo con ver_costos
drop policy if exists inventario_movimientos_select on public.inventario_movimientos;
create policy inventario_movimientos_select on public.inventario_movimientos
  for select to authenticated using ((select public.puede_ver_app('inventario')));
drop policy if exists inventario_movimientos_valor_select on public.inventario_movimientos_valor;
create policy inventario_movimientos_valor_select on public.inventario_movimientos_valor
  for select to authenticated using ((select public.has_perm('ver_costos')) and (select public.puede_ver_app('inventario')));
drop policy if exists inventario_saldos_select on public.inventario_saldos;
create policy inventario_saldos_select on public.inventario_saldos
  for select to authenticated using ((select public.puede_ver_app('inventario')));
drop policy if exists inventario_costos_select on public.inventario_costos;
create policy inventario_costos_select on public.inventario_costos
  for select to authenticated using ((select public.has_perm('ver_costos')) and (select public.puede_ver_app('inventario')));

-- Niveles: leer con Existencias, escribir con edit_inventario
drop policy if exists inventario_niveles_select on public.inventario_niveles;
create policy inventario_niveles_select on public.inventario_niveles
  for select to authenticated using ((select public.puede_ver_app('inventario')));
drop policy if exists inventario_niveles_insert on public.inventario_niveles;
create policy inventario_niveles_insert on public.inventario_niveles
  for insert to authenticated
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')));
drop policy if exists inventario_niveles_update on public.inventario_niveles;
create policy inventario_niveles_update on public.inventario_niveles
  for update to authenticated
  using ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')))
  with check ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')));
drop policy if exists inventario_niveles_delete on public.inventario_niveles;
create policy inventario_niveles_delete on public.inventario_niveles
  for delete to authenticated using ((select public.has_perm('edit_inventario')) and (select public.puede_ver_app('inventario')));

select public.aplicar_politica_modulo('public.inventario_bodegas', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_lotes', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_documentos', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_lineas', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_lineas_costos', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_movimientos', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_movimientos_valor', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_saldos', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_costos', array['inventario']);
select public.aplicar_politica_modulo('public.inventario_niveles', array['inventario']);

-- ============ 7) Semillas ============
-- Las tres ubicaciones virtuales y una bodega interna que se renombra o se
-- archiva. No pisan lo editado
insert into public.inventario_bodegas (codigo, nombre, tipo, sistema, creado_via) values
  ('PROVEEDOR', 'Proveedores', 'proveedor', true, 'sistema'),
  ('CLIENTE', 'Clientes', 'cliente', true, 'sistema'),
  ('AJUSTE', 'Ajustes de inventario', 'ajuste', true, 'sistema'),
  ('PRINCIPAL', 'Bodega principal', 'interna', false, 'sistema')
on conflict do nothing;

-- Series con huecos, sin reinicio, 5 cifras. Quien tiene gestionar_series
-- cambia prefijo y relleno después; el modo y el reinicio no cambian
insert into public.series (clave, prefijo, relleno, modo) values
  ('inventario_entrada', 'EN-', 5, 'con_huecos'),
  ('inventario_salida', 'SA-', 5, 'con_huecos'),
  ('inventario_traslado', 'TR-', 5, 'con_huecos'),
  ('inventario_conteo', 'AJ-', 5, 'con_huecos')
on conflict (clave) do nothing;

-- exigir_mfa en las tablas nuevas (03-mfa)
select public.aplicar_exigir_mfa();

notify pgrst, 'reload schema';

-- ============ Verificación: aborta el archivo si algo no quedó ============
-- Las comprobaciones 30 a 35 y 40 de verificar.sql, más RLS, módulo y MFA
-- en las diez tablas
do $$
declare
  v text;
  t text;
  v_tablas text[] := array['inventario_bodegas', 'inventario_lotes', 'inventario_documentos', 'inventario_lineas',
                           'inventario_lineas_costos', 'inventario_movimientos', 'inventario_movimientos_valor',
                           'inventario_saldos', 'inventario_costos', 'inventario_niveles'];
  v_cerradas text[] := array['inventario_movimientos', 'inventario_movimientos_valor', 'inventario_saldos', 'inventario_costos'];
  v_src text;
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
                        and p.policyname = 'modulo_inventario' and p.permissive = 'RESTRICTIVE');
  if v is not null then
    raise exception '24-inventario: tablas sin crear, sin RLS, sin exigir_mfa o sin modulo_inventario: %', v;
  end if;

  -- 30) Las únicas definer inventario_% son las tres previstas, ninguna
  -- definer productos_% nueva, todas con search_path y sin anon;
  -- inventario_aplicar y los triggers solo del dueño; las dos de la API con
  -- sus comprobaciones
  select string_agg(p.proname, ', ' order by p.proname) into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'inventario\_%' and p.prosecdef;
  if v is distinct from 'inventario_anular, inventario_producto_validar, inventario_publicar' then
    raise exception '24-inventario: funciones security definer de inventario distintas de las tres previstas: %', coalesce(v, 'ninguna');
  end if;
  select string_agg(p.proname, ', ' order by p.proname) into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'productos\_%' and p.prosecdef;
  if v is distinct from 'productos_preparar, productos_registrar_cambio' then
    raise exception '24-inventario: funciones security definer de productos distintas de las dos de 22-catalogo: %', coalesce(v, 'ninguna');
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'inventario\_%'
     and (not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')
          or has_function_privilege('anon', p.oid, 'execute'));
  if v is not null then
    raise exception '24-inventario: funciones sin search_path o ejecutables por anon: %', v;
  end if;
  select string_agg(f, ', ') into v
    from unnest(array['public.inventario_aplicar(uuid,boolean,text)', 'public.inventario_bodegas_validar()',
                      'public.inventario_documentos_validar()', 'public.inventario_linea_validar()',
                      'public.inventario_linea_costo_validar()', 'public.inventario_niveles_validar()',
                      'public.inventario_libro_inmutable()', 'public.inventario_producto_validar()']) f
   where to_regprocedure(f) is null
      or has_function_privilege('authenticated', f, 'execute')
      or has_function_privilege('service_role', f, 'execute');
  if v is not null then
    raise exception '24-inventario: funciones que faltan o que la API ejecuta: %', v;
  end if;
  if has_function_privilege('authenticated', 'public.series_siguiente(text,date)', 'execute') then
    raise exception '24-inventario: authenticated ejecuta series_siguiente';
  end if;
  select string_agg(f, ', ') into v
    from unnest(array['public.inventario_publicar(uuid)', 'public.inventario_anular(uuid,text)']) f
   where not has_function_privilege('authenticated', f, 'execute')
      or position('has_perm(''publicar_inventario'')' in (select p.prosrc from pg_catalog.pg_proc p where p.oid = to_regprocedure(f))) = 0
      or position('mfa_ok()' in (select p.prosrc from pg_catalog.pg_proc p where p.oid = to_regprocedure(f))) = 0
      or position('has_modulo(''inventario'')' in (select p.prosrc from pg_catalog.pg_proc p where p.oid = to_regprocedure(f))) = 0;
  if v is not null then
    raise exception '24-inventario: % sin EXECUTE para authenticated o sin has_perm(publicar_inventario), mfa_ok() o has_modulo(inventario)', v;
  end if;
  select p.prosrc into v_src from pg_catalog.pg_proc p where p.oid = 'public.inventario_aplicar(uuid,boolean,text)'::regprocedure;
  if position('bloqueo_exigir(' in v_src) = 0 then
    raise exception '24-inventario: inventario_aplicar no exige la fecha de bloqueo';
  end if;
  select string_agg(f, ', ') into v
    from unnest(array['public.inventario_saldos_buscar(text,uuid,uuid,boolean,text,boolean,uuid,integer,integer)',
                      'public.inventario_kardex(uuid,uuid,date,date,integer,bigint)',
                      'public.inventario_importar_conteo(uuid,jsonb,boolean)']) f
   where not exists (select 1 from pg_catalog.pg_proc p where p.oid = to_regprocedure(f) and not p.prosecdef)
      or not has_function_privilege('authenticated', f, 'execute');
  if v is not null then
    raise exception '24-inventario: funciones de consulta que faltan, son security definer o no las ejecuta authenticated: %', v;
  end if;

  -- 31) Libro, saldos y costos cerrados a la API; lotes sin insert; el
  -- estado, el número y lo de publicar y anular sin update; libro inmutable
  foreach t in array array['insert', 'update', 'delete', 'truncate'] loop
    select string_agg(x, ', ') into v
      from unnest(v_cerradas) x
     where has_table_privilege('authenticated', 'public.' || x, t)
        or has_table_privilege('anon', 'public.' || x, t)
        or has_table_privilege('service_role', 'public.' || x, t)
        or (t in ('insert', 'update') and (has_any_column_privilege('authenticated', 'public.' || x, t)
                                           or has_any_column_privilege('service_role', 'public.' || x, t)));
    if v is not null then
      raise exception '24-inventario: la API puede hacer % sobre %', t, v;
    end if;
  end loop;
  if has_any_column_privilege('authenticated', 'public.inventario_lotes', 'insert')
     or has_any_column_privilege('service_role', 'public.inventario_lotes', 'insert')
     or has_table_privilege('authenticated', 'public.inventario_lotes', 'delete') then
    raise exception '24-inventario: la API inserta o borra lotes';
  end if;
  select string_agg(c, ', ') into v
    from unnest(array['estado', 'numero', 'tipo', 'origen', 'origen_id', 'publicado_en', 'publicado_por',
                      'anulado_en', 'anulado_por', 'anulacion_motivo']) c
   where has_column_privilege('authenticated', 'public.inventario_documentos', c, 'update');
  if v is not null or has_column_privilege('authenticated', 'public.inventario_documentos', 'estado', 'insert')
     or has_column_privilege('authenticated', 'public.inventario_documentos', 'numero', 'insert')
     or has_column_privilege('authenticated', 'public.inventario_documentos', 'origen', 'insert')
     or has_column_privilege('authenticated', 'public.inventario_bodegas', 'tipo', 'insert')
     or has_column_privilege('authenticated', 'public.inventario_bodegas', 'sistema', 'insert')
     or has_column_privilege('authenticated', 'public.inventario_bodegas', 'codigo', 'update') then
    raise exception '24-inventario: la API escribe columnas que no debe: %', coalesce(v, 'estado, número u origen al crear, o tipo, sistema o código de bodega');
  end if;
  select string_agg(x, ', ') into v
    from unnest(array['inventario_movimientos', 'inventario_movimientos_valor']) x
   where not exists (select 1 from pg_catalog.pg_trigger g
                      where g.tgrelid = to_regclass('public.' || x) and g.tgname = 'inventario_libro_inmutable'
                        and not g.tgisinternal and g.tgenabled <> 'D');
  if v is not null then
    raise exception '24-inventario: falta inventario_libro_inmutable o está desactivado en %', v;
  end if;
  if exists (select 1 from pg_catalog.pg_policies p
              where p.schemaname = 'public' and p.tablename = any (v_cerradas || array['inventario_lotes'])
                and p.permissive = 'PERMISSIVE' and p.cmd in ('INSERT', 'DELETE', 'ALL')) then
    raise exception '24-inventario: libro, saldos, costos o lotes con políticas de escritura';
  end if;

  -- 32) El costo solo con ver_costos: una sola permisiva de select en las
  -- tres tablas de costo y nombra has_perm('ver_costos')
  select string_agg(x, ', ') into v
    from unnest(array['inventario_costos', 'inventario_movimientos_valor', 'inventario_lineas_costos']) x
   where (select count(*) from pg_catalog.pg_policies p
           where p.schemaname = 'public' and p.tablename = x and p.permissive = 'PERMISSIVE' and p.cmd in ('SELECT', 'ALL')) <> 1
      or not exists (select 1 from pg_catalog.pg_policies p
                      where p.schemaname = 'public' and p.tablename = x and p.permissive = 'PERMISSIVE' and p.cmd = 'SELECT'
                        and position('has_perm(''ver_costos''' in p.qual) > 0);
  if v is not null then
    raise exception '24-inventario: tablas de costo sin la lectura limitada a ver_costos: %', v;
  end if;

  -- 33) Llaves en restrict, salvo las dos cascadas documentadas
  select string_agg(k.conrelid::regclass::text || '.' || k.conname, ', ') into v
    from pg_catalog.pg_constraint k join pg_catalog.pg_class c on c.oid = k.conrelid
   where k.contype = 'f' and c.relname like 'inventario\_%' and c.relnamespace = 'public'::regnamespace
     and k.confrelid in ('public.productos'::regclass, 'public.inventario_bodegas'::regclass, 'public.inventario_lotes'::regclass,
                         'public.inventario_documentos'::regclass, 'public.inventario_lineas'::regclass,
                         'public.inventario_movimientos'::regclass)
     and k.confdeltype::text <> case when k.conname in ('inventario_lineas_documento_id_fkey', 'inventario_lineas_costos_linea_id_fkey')
                               then 'c' else 'r' end;
  if v is not null then
    raise exception '24-inventario: llaves con otro borrado del previsto: %', v;
  end if;

  -- 34) Estados y series
  if not exists (select 1 from public.estados_entidades e
                  where e.entidad = 'inventario_documento' and e.tabla = 'public.inventario_documentos'::regclass)
     or (select string_agg(s.clave || ':' || s.categoria || ':' || s.inicial::text, ',' order by s.clave)
           from public.estados s where s.entidad = 'inventario_documento')
        is distinct from 'anulado:anulado:false,borrador:borrador:true,publicado:hecho:false'
     or (select string_agg(t.desde || '>' || t.hacia || ':' || t.permiso, ',' order by t.desde)
           from public.estados_transiciones t where t.entidad = 'inventario_documento')
        is distinct from 'borrador>publicado:publicar_inventario,publicado>anulado:publicar_inventario'
     or not exists (select 1 from pg_catalog.pg_trigger g
                     where g.tgrelid = 'public.inventario_documentos'::regclass and g.tgname = 'zy_estados_guardia'
                       and not g.tgisinternal and g.tgenabled <> 'D') then
    raise exception '24-inventario: la entidad inventario_documento no tiene exactamente sus tres estados, sus dos transiciones y su guarda';
  end if;
  if (select count(*) from public.series s
       where s.clave in ('inventario_entrada', 'inventario_salida', 'inventario_traslado', 'inventario_conteo')
         and s.modo = 'con_huecos' and s.reinicio = 'nunca') <> 4 then
    raise exception '24-inventario: una serie inventario_* falta o ya existe con otro modo o con reinicio; los documentos necesitan series con huecos y sin reinicio';
  end if;

  -- 35) Exactamente las tres ubicaciones virtuales, activas; ninguna
  -- interna del sistema
  if (select string_agg(b.tipo, ',' order by b.tipo) from public.inventario_bodegas b where b.sistema)
       is distinct from 'ajuste,cliente,proveedor'
     or exists (select 1 from public.inventario_bodegas b where b.sistema and b.archivado_en is not null)
     or exists (select 1 from public.inventario_bodegas b where (b.tipo = 'interna') = b.sistema)
     or (select string_agg(b.codigo, ',' order by b.codigo) from public.inventario_bodegas b where b.sistema)
       is distinct from 'AJUSTE,CLIENTE,PROVEEDOR' then
    raise exception '24-inventario: las ubicaciones virtuales no son exactamente PROVEEDOR, CLIENTE y AJUSTE activas';
  end if;

  -- 40) Guardas de concurrencia en el código
  select p.prosrc into v_src from pg_catalog.pg_proc p where p.oid = 'public.inventario_aplicar(uuid,boolean,text)'::regprocedure;
  if position('order by c.producto_id for update' in v_src) = 0
     or position('order by l.orden, l.id for update' in v_src) = 0
     or (char_length(v_src) - char_length(replace(v_src, 'for share', ''))) / char_length('for share') < 2
     or position('lock_not_available or deadlock_detected' in v_src) = 0 then
    raise exception '24-inventario: inventario_aplicar sin los bloqueos de costos, líneas, productos y bodegas, o sin inventario_ocupado';
  end if;
  if position('for share' in (select p.prosrc from pg_catalog.pg_proc p where p.oid = 'public.inventario_linea_validar()'::regprocedure)) = 0 then
    raise exception '24-inventario: inventario_linea_validar no lee el documento for share';
  end if;

  -- Seguimiento en productos y su guarda
  if not exists (select 1 from pg_catalog.pg_trigger g
                  where g.tgrelid = 'public.productos'::regclass and g.tgname = 'productos_validar_inventario'
                    and not g.tgisinternal and g.tgenabled <> 'D')
     or not exists (select 1 from pg_catalog.pg_constraint k
                     where k.conrelid = 'public.productos'::regclass and k.conname = 'productos_seguimiento_check') then
    raise exception '24-inventario: falta la guarda productos_validar_inventario o el check de productos.seguimiento';
  end if;
  if not exists (select 1 from public.productos_lineas l where l.tabla = 'public.inventario_lineas'::regclass and l.modulo = 'inventario') then
    raise exception '24-inventario: inventario_lineas no quedó registrada en productos_lineas';
  end if;
end $$;
