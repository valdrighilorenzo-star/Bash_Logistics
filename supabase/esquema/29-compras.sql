-- ============================================================
-- 29-compras.sql — Módulo compras: órdenes de compra a un proveedor con
-- líneas de producto, totales e impuestos por clase, aprobación por monto,
-- y recepciones por cantidades contra una orden aprobada
-- Esquema del producto (PP-DEC-02, PP-DEC-23, PP-DEC-24, PP-DEC-25,
-- PP-DEC-26). Lo aplica tools/instalar/modulos.mjs --activar compras, en
-- una transacción. IDEMPOTENTE. Un archivo aplicado no se edita: un cambio
-- va en un archivo nuevo (29c-… en adelante; 29b es el puente con
-- Existencias, que el instalador aplica solo cuando los dos módulos están
-- activos).
--
-- Origen: código nuevo del producto (diseño en docs/modulos/compras.md,
-- con las decisiones de la sección 11 en su opción recomendada y la 11.11
-- en la c). Patrones de este repo: documento con máquina de estados y
-- publicación por función security definer de 24-inventario.sql, líneas con
-- productos_aplicar_linea (22-catalogo.sql) y referencias con
-- terceros_aplicar_referencia (25-terceros.sql).
--
-- Una orden nace en borrador y se emite: la base calcula subtotal,
-- impuestos por clase y total, le da número OC-, asegura el rol proveedor
-- del tercero y decide si pasa por aprobación (total mayor que el umbral de
-- instalacion.ajustes.compras.umbral_aprobacion). La aprueba quien tiene
-- aprobar_compras y no es autor de la orden, salvo que no haya otro
-- aprobador (autoaprobación registrada). Toda acción sobre la orden lleva
-- la huella que vio quien la pide (compras_orden_huella). Una recepción
-- contra una orden aprobada suma lo recibido por línea, sin pasar de lo
-- pedido; al publicarla con Existencias activo crea y publica una entrada
-- (inventario_entrada_externa, de 24b) con el costo del precio de la línea
-- por unidad base.
--
-- No nombra ninguna tabla de Existencias fuera de cuerpos plpgsql que solo
-- se ejecutan con Existencias activo: el módulo se activa sin él.
-- bodega_id y entrada_id de la recepción son uuid sin llave; las llaves las
-- pone 29b-compras-inventario.sql.
--
-- Auditoría: la única fila de audit_log que dejan las funciones de Compras
-- es estados.transicion, que escribe aplicar_transicion y ya está exenta
-- del freno (02b). No toca la lista de exentas.
--
-- Requisitos: núcleo aplicado (con 00b, 09b, 09c y 09d), 22-catalogo.sql y
-- 25-terceros.sql aplicados; ejecutarlo como postgres. El bloque 0 aborta
-- sin cambiar nada si falta algo. No exige 24-inventario.sql.
--
-- Efectos:
--   | Objeto                          | Qué                                                    |
--   |---------------------------------|--------------------------------------------------------|
--   | compras_ordenes                 | orden con proveedor, totales congelados al emitir,     |
--   |                                 | aprobación y rastros; máquina de estados               |
--   | compras_ordenes_lineas          | líneas con productos_aplicar_linea (con impuesto),     |
--   |                                 | precio, subtotal y lo recibido en unidad base          |
--   | compras_ordenes_impuestos       | desglose por clase y porcentaje (exenta del contrato)  |
--   | compras_recepciones             | recepción contra una orden; máquina de estados         |
--   | compras_recepciones_lineas      | cantidades recibidas por línea de la orden             |
--   | compras_orden_cambiar(…)        | emitir, aprobar, devolver, anular, cerrar (definer)    |
--   | compras_recepcion_cambiar(…)    | publicar y anular la recepción (definer)               |
--   | compras_aprobadores(…)          | cuántos pueden aprobar; solo el dueño                  |
--   | compras_orden_desglose(…)       | impuestos por clase de una orden (invoker)             |
--   | compras_orden_huella(…)         | versión de la orden y sus líneas (invoker)             |
--   | compras_ordenes_buscar(…)       | búsqueda paginada con avance y total (invoker)         |
--   | compras_pendiente(…)            | pedido, recibido y pendiente por línea (invoker)       |
--   | series compras_*                | OC- y RC-, con huecos y sin reinicio                   |
--
-- Únicas funciones security definer: compras_orden_cambiar y
-- compras_recepcion_cambiar. TOPE_LINEAS = 500 líneas por documento (el
-- tope de inventario_aplicar); lo mide el caso 24.32 de rls-simulacion.sql.
-- ============================================================

-- ============ 0) Requisitos: se detiene antes de cambiar nada ============
do $$
begin
  if not pg_catalog.pg_has_role(current_user, 'postgres', 'member') then
    raise exception '29-compras detenido: se ejecuta como postgres, no como %', current_user;
  end if;
  if to_regprocedure('public.has_modulo(text)') is null or to_regprocedure('public.puede_ver_app(text)') is null
     or to_regprocedure('public.aplicar_politica_modulo(regclass,text[])') is null
     or to_regclass('public.instalacion') is null then
    raise exception '29-compras detenido: falta 04-instalacion-modulos.sql';
  end if;
  if to_regprocedure('public.aplicar_exigir_mfa()') is null or to_regprocedure('public.mfa_ok()') is null then
    raise exception '29-compras detenido: falta 03-mfa.sql';
  end if;
  if to_regprocedure('public.zona_instalacion()') is null then
    raise exception '29-compras detenido: falta 07-widgets-uso.sql';
  end if;
  if to_regprocedure('public.contrato_aplicar(regclass,text[])') is null
     or to_regtype('public.importe') is null or to_regtype('public.codigo_moneda') is null then
    raise exception '29-compras detenido: falta 00b-contrato-tabla.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regprocedure('public.series_siguiente(text,date)') is null or to_regclass('public.series') is null then
    raise exception '29-compras detenido: falta 09b-numeracion.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regprocedure('public.aplicar_transicion(text,uuid,text,text)') is null
     or to_regprocedure('public.estados_registrar(text,regclass)') is null then
    raise exception '29-compras detenido: falta 09c-estados.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regprocedure('public.bloqueo_exigir(date,text)') is null or to_regclass('public.bloqueos') is null then
    raise exception '29-compras detenido: falta 09d-bloqueo.sql (npm run instalar aplica el núcleo)';
  end if;
  if to_regclass('public.productos') is null
     or to_regprocedure('public.productos_aplicar_linea(regclass,text,boolean)') is null
     or to_regprocedure('public.productos_buscar(text,uuid,boolean,text,text,boolean,integer,integer)') is null then
    raise exception '29-compras detenido: falta 22-catalogo.sql (modulos.mjs --activar productos)';
  end if;
  if to_regclass('public.terceros') is null
     or to_regprocedure('public.terceros_aplicar_referencia(regclass,text,boolean)') is null
     or to_regprocedure('public.terceros_rol_asegurar(uuid,text)') is null then
    raise exception '29-compras detenido: falta 25-terceros.sql (modulos.mjs --activar terceros)';
  end if;
end $$;

-- ============ 1) Tablas ============
-- En el orden de sus llaves: órdenes, líneas de órdenes, desglose de
-- impuestos, recepciones y líneas de recepciones.

-- Orden de compra. numero lo pone la primera emisión (devolver no lo
-- quita). Totales, umbral, aprobación, autores y rastros los escribe
-- compras_orden_cambiar; la API no los escribe (grants por columna).
-- editores lo suma compras_orden_validar en cada edición del borrador.
-- No se archiva: se borra en borrador o se anula
create table if not exists public.compras_ordenes (
  id uuid primary key default gen_random_uuid(),
  estado text not null default 'borrador',
  numero text constraint compras_ordenes_numero_key unique,
  fecha date not null default ((now() at time zone public.zona_instalacion())::date),
  fecha_entrega date,
  condicion_pago_dias smallint
    constraint compras_ordenes_condicion_pago_dias_check check (condicion_pago_dias is null or condicion_pago_dias between 0 and 365),
  referencia text constraint compras_ordenes_referencia_check check (referencia is null or char_length(referencia) <= 80),
  notas text constraint compras_ordenes_notas_check check (notas is null or char_length(notas) <= 2000),
  subtotal public.importe,
  subtotal_moneda public.codigo_moneda,
  impuestos public.importe,
  impuestos_moneda public.codigo_moneda,
  total public.importe,
  total_moneda public.codigo_moneda,
  umbral_aprobacion public.importe,
  umbral_aprobacion_moneda public.codigo_moneda,
  aprobacion text constraint compras_ordenes_aprobacion_check check (aprobacion in ('automatica', 'aprobador', 'autoaprobada')),
  emitida_en timestamptz,
  emitida_por uuid,
  editores uuid[] not null default '{}',
  autores uuid[],
  aprobada_en timestamptz,
  aprobada_por uuid,
  devuelta_en timestamptz,
  devuelta_por uuid,
  devolucion_motivo text constraint compras_ordenes_devolucion_motivo_check
    check (devolucion_motivo is null or char_length(btrim(devolucion_motivo)) between 3 and 300),
  cerrada_en timestamptz,
  cerrada_por uuid,
  cierre_motivo text constraint compras_ordenes_cierre_motivo_check
    check (cierre_motivo is null or char_length(btrim(cierre_motivo)) between 3 and 300),
  anulada_en timestamptz,
  anulada_por uuid,
  anulacion_motivo text constraint compras_ordenes_anulacion_motivo_check
    check (anulacion_motivo is null or char_length(btrim(anulacion_motivo)) between 3 and 300),
  constraint compras_ordenes_entrega_check check (fecha_entrega is null or fecha_entrega >= fecha),
  constraint compras_ordenes_subtotal_moneda_check check ((subtotal is null) = (subtotal_moneda is null)),
  constraint compras_ordenes_impuestos_moneda_check check ((impuestos is null) = (impuestos_moneda is null)),
  constraint compras_ordenes_total_moneda_check check ((total is null) = (total_moneda is null)),
  constraint compras_ordenes_umbral_aprobacion_moneda_check check ((umbral_aprobacion is null) = (umbral_aprobacion_moneda is null)),
  constraint compras_ordenes_totales_check check ((subtotal is null) = (impuestos is null) and (subtotal is null) = (total is null))
);

select public.terceros_aplicar_referencia('public.compras_ordenes', 'compras');
select public.contrato_aplicar('public.compras_ordenes', array['archivado_en']);

create index if not exists compras_ordenes_estado_idx on public.compras_ordenes (estado, fecha desc);
create index if not exists compras_ordenes_fecha_idx on public.compras_ordenes (fecha desc);

-- Máquina de estados (09c). Solo compras_orden_cambiar y
-- compras_recepcion_cambiar cambian el estado: la API no tiene update (estado)
select public.estados_registrar('compras_orden', 'public.compras_ordenes');

insert into public.estados (entidad, clave, nombre, categoria, inicial, orden) values
  ('compras_orden', 'borrador', 'Borrador', 'borrador', true, 1),
  ('compras_orden', 'por_aprobar', 'Por aprobar', 'en_curso', false, 2),
  ('compras_orden', 'aprobada', 'Aprobada', 'aprobado', false, 3),
  ('compras_orden', 'recibida_parcial', 'Recibida en parte', 'en_curso', false, 4),
  ('compras_orden', 'recibida', 'Recibida', 'hecho', false, 5),
  ('compras_orden', 'cerrada', 'Cerrada', 'hecho', false, 6),
  ('compras_orden', 'anulada', 'Anulada', 'anulado', false, 7)
on conflict do nothing;

insert into public.estados_transiciones (entidad, desde, hacia, permiso) values
  ('compras_orden', 'borrador', 'por_aprobar', 'edit_compras'),
  ('compras_orden', 'borrador', 'aprobada', 'edit_compras'),
  ('compras_orden', 'por_aprobar', 'aprobada', 'aprobar_compras'),
  ('compras_orden', 'por_aprobar', 'borrador', 'aprobar_compras'),
  ('compras_orden', 'por_aprobar', 'anulada', 'edit_compras'),
  ('compras_orden', 'aprobada', 'anulada', 'edit_compras'),
  ('compras_orden', 'aprobada', 'recibida_parcial', 'recibir_compras'),
  ('compras_orden', 'aprobada', 'recibida', 'recibir_compras'),
  ('compras_orden', 'recibida_parcial', 'recibida', 'recibir_compras'),
  ('compras_orden', 'recibida', 'recibida_parcial', 'recibir_compras'),
  ('compras_orden', 'recibida', 'aprobada', 'recibir_compras'),
  ('compras_orden', 'recibida_parcial', 'aprobada', 'recibir_compras'),
  ('compras_orden', 'recibida_parcial', 'cerrada', 'edit_compras'),
  ('compras_orden', 'recibida', 'cerrada', 'edit_compras')
on conflict do nothing;

-- Líneas de la orden: producto, copias, unidad, factor, cantidad,
-- cantidad_base, impuesto y porcentaje_impuesto los pone
-- productos_aplicar_linea. El precio es por unidad de la línea, sin IVA; su
-- moneda y el subtotal los escribe el trigger. cantidad_recibida_base solo
-- la escribe compras_recepcion_cambiar
create table if not exists public.compras_ordenes_lineas (
  id uuid primary key default gen_random_uuid(),
  orden_id uuid not null
    constraint compras_ordenes_lineas_orden_id_fkey references public.compras_ordenes (id) on delete cascade,
  orden int not null default 0,
  notas text constraint compras_ordenes_lineas_notas_check check (notas is null or char_length(notas) <= 500),
  precio_unitario public.importe constraint compras_ordenes_lineas_precio_unitario_check check (precio_unitario >= 0),
  precio_unitario_moneda public.codigo_moneda,
  subtotal public.importe,
  subtotal_moneda public.codigo_moneda,
  cantidad_recibida_base numeric(18, 6) not null default 0
    constraint compras_ordenes_lineas_cantidad_recibida_base_check check (cantidad_recibida_base >= 0),
  constraint compras_ordenes_lineas_precio_unitario_moneda_check check ((precio_unitario is null) = (precio_unitario_moneda is null)),
  constraint compras_ordenes_lineas_subtotal_moneda_check check ((subtotal is null) = (subtotal_moneda is null))
);

select public.productos_aplicar_linea('public.compras_ordenes_lineas', 'compras', true);
select public.contrato_aplicar('public.compras_ordenes_lineas', array['archivado_en']);

create index if not exists compras_ordenes_lineas_orden_idx on public.compras_ordenes_lineas (orden_id, orden);

-- Desglose de impuestos de una orden emitida. Exenta del contrato: solo la
-- escribe compras_orden_cambiar al emitir y la borra al devolver
create table if not exists public.compras_ordenes_impuestos (
  orden_id uuid not null
    constraint compras_ordenes_impuestos_orden_id_fkey references public.compras_ordenes (id) on delete cascade,
  impuesto text not null
    constraint compras_ordenes_impuestos_impuesto_fkey references public.productos_impuestos (clave) on delete restrict,
  impuesto_nombre text not null,
  impuesto_tipo text not null constraint compras_ordenes_impuestos_tipo_check check (impuesto_tipo in ('iva', 'inc', 'otro')),
  porcentaje numeric(7, 4) not null,
  base public.importe not null,
  base_moneda public.codigo_moneda not null,
  valor public.importe not null,
  valor_moneda public.codigo_moneda not null,
  created_at timestamptz not null default now(),
  constraint compras_ordenes_impuestos_base_moneda_check check ((base is null) = (base_moneda is null)),
  constraint compras_ordenes_impuestos_valor_moneda_check check ((valor is null) = (valor_moneda is null)),
  primary key (orden_id, impuesto, porcentaje)
);

-- Recepción. orden_id no cambia; bodega_id y entrada_id sin llave aquí (las
-- pone el 29b); numero, mueve_existencias, entrada_id y los rastros los
-- escribe compras_recepcion_cambiar. No se archiva
create table if not exists public.compras_recepciones (
  id uuid primary key default gen_random_uuid(),
  orden_id uuid not null
    constraint compras_recepciones_orden_id_fkey references public.compras_ordenes (id) on delete restrict,
  estado text not null default 'borrador',
  numero text constraint compras_recepciones_numero_key unique,
  fecha date not null default ((now() at time zone public.zona_instalacion())::date),
  bodega_id uuid,
  referencia text constraint compras_recepciones_referencia_check check (referencia is null or char_length(referencia) <= 80),
  notas text constraint compras_recepciones_notas_check check (notas is null or char_length(notas) <= 2000),
  mueve_existencias boolean,
  entrada_id uuid,
  publicada_en timestamptz,
  publicada_por uuid,
  anulada_en timestamptz,
  anulada_por uuid,
  anulacion_motivo text constraint compras_recepciones_anulacion_motivo_check
    check (anulacion_motivo is null or char_length(btrim(anulacion_motivo)) between 3 and 300)
);

select public.contrato_aplicar('public.compras_recepciones', array['archivado_en']);

create index if not exists compras_recepciones_orden_idx on public.compras_recepciones (orden_id);
create index if not exists compras_recepciones_estado_idx on public.compras_recepciones (estado, fecha desc);

select public.estados_registrar('compras_recepcion', 'public.compras_recepciones');

insert into public.estados (entidad, clave, nombre, categoria, inicial, orden) values
  ('compras_recepcion', 'borrador', 'Borrador', 'borrador', true, 1),
  ('compras_recepcion', 'publicada', 'Publicada', 'hecho', false, 2),
  ('compras_recepcion', 'anulada', 'Anulada', 'anulado', false, 3)
on conflict do nothing;

insert into public.estados_transiciones (entidad, desde, hacia, permiso) values
  ('compras_recepcion', 'borrador', 'publicada', 'recibir_compras'),
  ('compras_recepcion', 'publicada', 'anulada', 'recibir_compras')
on conflict do nothing;

-- Líneas de la recepción: una por línea de la orden o varias (una serie es
-- una línea de cantidad 1). producto_id lo pone el trigger desde la línea
-- de la orden; la unidad es la de la línea de la orden (con su factor
-- congelado) o la base
create table if not exists public.compras_recepciones_lineas (
  id uuid primary key default gen_random_uuid(),
  recepcion_id uuid not null
    constraint compras_recepciones_lineas_recepcion_id_fkey references public.compras_recepciones (id) on delete cascade,
  orden_linea_id uuid not null
    constraint compras_recepciones_lineas_orden_linea_id_fkey references public.compras_ordenes_lineas (id) on delete restrict,
  orden int not null default 0,
  lote_codigo text
    constraint compras_recepciones_lineas_lote_codigo_check check (lote_codigo is null or lote_codigo ~ '^[A-Z0-9][A-Z0-9._/-]{0,39}$'),
  lote_vencimiento date
);

select public.productos_aplicar_linea('public.compras_recepciones_lineas', 'compras', false);
select public.contrato_aplicar('public.compras_recepciones_lineas', array['archivado_en']);

create index if not exists compras_recepciones_lineas_recepcion_idx on public.compras_recepciones_lineas (recepcion_id, orden);
create index if not exists compras_recepciones_lineas_orden_linea_idx on public.compras_recepciones_lineas (orden_linea_id);

-- ============ 2) Triggers ============
-- Invoker: leen lo que quien escribe ya puede leer. Los BEFORE se ordenan
-- por nombre: todos antes de zy_estados_guardia y zz_contrato_sellar.

-- Orden: fecha nula es hoy en la zona de la instalación; editores lo lleva
-- la base (lo que mande el cliente se ignora): en una edición del borrador
-- (estado borrador antes y después, no una transición) suma a quien edita.
-- Un trigger BEFORE escribe una columna sin grant: el privilegio se mira
-- sobre las columnas de la sentencia. Va antes de
-- terceros_referencia_preparar
create or replace function public.compras_orden_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.fecha is null then
    new.fecha := (now() at time zone public.zona_instalacion())::date;
  end if;
  if tg_op = 'INSERT' then
    new.editores := '{}';
  else
    new.editores := old.editores;
    if old.estado = 'borrador' and new.estado = 'borrador' and auth.uid() is not null
       and not (auth.uid() = any (new.editores)) then
      new.editores := new.editores || auth.uid();
    end if;
  end if;
  return new;
end;
$$;

revoke execute on function public.compras_orden_validar() from public, anon, authenticated, service_role;

drop trigger if exists compras_orden_validar on public.compras_ordenes;
create trigger compras_orden_validar before insert or update on public.compras_ordenes
  for each row execute function public.compras_orden_validar();

-- Líneas de la orden. El trigger se llama validar_compras_orden_linea para
-- dispararse después de productos_linea_preparar (ve unidad y factor
-- resueltos). Lee la orden con for share: choca con el for update de la
-- emisión. En un borrado sin orden es la cascada de un borrador: devuelve
-- old. No se dispara con cantidad_recibida_base (update of sin esa
-- columna): la escribe la recepción sobre una orden aprobada.
-- cantidad_base es generada y en un BEFORE no tiene valor: se usa
-- round(cantidad * factor, 6)
create or replace function public.compras_orden_linea_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_orden uuid;
  v_estado text;
  v_comprable boolean;
  v_base_unidad text;
  v_decimales smallint;
  v_decimales_base smallint;
  v_base numeric;
  v_moneda text;
begin
  if tg_op = 'DELETE' then
    v_orden := old.orden_id;
  else
    v_orden := new.orden_id;
  end if;
  select o.estado into v_estado from public.compras_ordenes o where o.id = v_orden for share;
  if not found then
    if tg_op = 'DELETE' then
      return old;
    end if;
    raise exception 'compras: la orden no existe o ya no es un borrador' using errcode = '42501', hint = 'compras_no_borrador';
  end if;
  if v_estado <> 'borrador' then
    raise exception 'compras: la orden ya no es un borrador' using errcode = '42501', hint = 'compras_no_borrador';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;

  select p.comprable, p.unidad_base into v_comprable, v_base_unidad from public.productos p where p.id = new.producto_id;
  if (tg_op = 'INSERT' or new.producto_id is distinct from old.producto_id) and v_comprable is distinct from true then
    raise exception 'compras: el producto no se compra' using errcode = '23514', hint = 'compras_no_comprable';
  end if;
  if new.cantidad <= 0 then
    raise exception 'compras: la cantidad tiene que ser mayor que cero' using errcode = '23514', hint = 'compras_cantidad';
  end if;
  select u.decimales into v_decimales from public.productos_unidades u where u.clave = new.unidad;
  if new.cantidad <> round(new.cantidad, coalesce(v_decimales, 0)) then
    raise exception 'compras: la cantidad tiene más decimales de los que admite la unidad'
      using errcode = '23514', hint = 'compras_decimales';
  end if;
  select u.decimales into v_decimales_base from public.productos_unidades u where u.clave = v_base_unidad;
  v_base := round(new.cantidad * new.factor, 6);
  if v_base <> round(v_base, coalesce(v_decimales_base, 0)) then
    raise exception 'compras: la cantidad en la unidad base tiene más decimales de los que admite'
      using errcode = '23514', hint = 'compras_decimales_base';
  end if;

  -- Moneda y subtotal los pone la base
  if new.precio_unitario is null then
    new.precio_unitario_moneda := null;
    new.subtotal := null;
    new.subtotal_moneda := null;
  else
    select i.moneda_base into v_moneda from public.instalacion i where i.id = 1;
    new.precio_unitario_moneda := v_moneda;
    new.subtotal := round(new.cantidad * new.precio_unitario, 2);
    new.subtotal_moneda := v_moneda;
  end if;
  return new;
end;
$$;

revoke execute on function public.compras_orden_linea_validar() from public, anon, authenticated, service_role;

drop trigger if exists validar_compras_orden_linea on public.compras_ordenes_lineas;
create trigger validar_compras_orden_linea
  before insert or delete or update of orden, producto_id, unidad, cantidad, precio_unitario, impuesto, notas
  on public.compras_ordenes_lineas
  for each row execute function public.compras_orden_linea_validar();

-- Recepción: fecha nula es hoy; un bodega_id exige la llave del 29b (sin
-- ella nada valida la bodega y un uuid inventado haría abortar el 29b); en
-- el alta, la orden existe para quien escribe y está aprobada o recibida en
-- parte. Sin for share sobre la orden: exigiría la política de update de la
-- orden, que quien recibe no tiene; la publicación lo vuelve a comprobar
-- con la orden bloqueada
create or replace function public.compras_recepcion_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_estado text;
begin
  if new.fecha is null then
    new.fecha := (now() at time zone public.zona_instalacion())::date;
  end if;
  if new.bodega_id is not null
     and not exists (select 1 from pg_catalog.pg_constraint k
                      where k.conrelid = 'public.compras_recepciones'::regclass and k.conname = 'compras_recepciones_bodega_id_fkey'
                        and k.contype = 'f') then
    raise exception 'compras: la bodega solo se elige con Existencias instalado y su puente aplicado'
      using errcode = '23514', hint = 'compras_bodega_sin_puente';
  end if;
  if tg_op = 'INSERT' then
    select o.estado into v_estado from public.compras_ordenes o where o.id = new.orden_id;
    if v_estado is null or v_estado not in ('aprobada', 'recibida_parcial') then
      raise exception 'compras: la orden no está aprobada ni recibida en parte (%)', coalesce(v_estado, 'no existe')
        using errcode = '23514', hint = 'compras_orden_no_recibe';
    end if;
  end if;
  return new;
end;
$$;

revoke execute on function public.compras_recepcion_validar() from public, anon, authenticated, service_role;

drop trigger if exists compras_recepcion_validar on public.compras_recepciones;
create trigger compras_recepcion_validar before insert or update on public.compras_recepciones
  for each row execute function public.compras_recepcion_validar();

-- Línea de recepción, antes de productos_linea_preparar: el producto es el
-- de la línea de la orden (lo que mande el cliente se ignora; no tiene
-- grant sobre la columna)
create or replace function public.compras_recepcion_linea_preparar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_producto uuid;
begin
  select l.producto_id into v_producto from public.compras_ordenes_lineas l where l.id = new.orden_linea_id;
  if not found then
    raise exception 'compras: la línea de la orden no existe' using errcode = '23503', hint = 'compras_linea_no_existe';
  end if;
  new.producto_id := v_producto;
  return new;
end;
$$;

revoke execute on function public.compras_recepcion_linea_preparar() from public, anon, authenticated, service_role;

drop trigger if exists compras_recepcion_linea_preparar on public.compras_recepciones_lineas;
create trigger compras_recepcion_linea_preparar before insert on public.compras_recepciones_lineas
  for each row execute function public.compras_recepcion_linea_preparar();

-- Línea de recepción, después de productos_linea_preparar: recepción en
-- borrador (for share, choca con el for update de la publicación), línea de
-- la misma orden, unidad de la línea de la orden con su factor congelado o
-- la base con factor 1 (el factor del catálogo puede haber cambiado desde
-- la orden), cantidad y decimales, lote normalizado y vencimiento solo con
-- lote. El seguimiento lo valida Existencias al publicar: la columna
-- seguimiento solo existe con 24-inventario.sql
create or replace function public.compras_recepcion_linea_validar()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  v_recepcion uuid;
  r record;
  l record;
  v_base_unidad text;
  v_decimales smallint;
  v_decimales_base smallint;
  v_base numeric;
begin
  if tg_op = 'DELETE' then
    v_recepcion := old.recepcion_id;
  else
    v_recepcion := new.recepcion_id;
  end if;
  select k.estado, k.orden_id into r from public.compras_recepciones k where k.id = v_recepcion for share;
  if not found then
    if tg_op = 'DELETE' then
      return old;
    end if;
    raise exception 'compras: la recepción no existe o ya no es un borrador' using errcode = '42501', hint = 'compras_no_borrador';
  end if;
  if r.estado <> 'borrador' then
    raise exception 'compras: la recepción ya no es un borrador' using errcode = '42501', hint = 'compras_no_borrador';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;

  select k.orden_id, k.unidad, k.factor into l from public.compras_ordenes_lineas k where k.id = new.orden_linea_id;
  if not found or l.orden_id <> r.orden_id then
    raise exception 'compras: la línea no es de la orden de esta recepción' using errcode = '23514', hint = 'compras_linea_ajena';
  end if;
  select p.unidad_base into v_base_unidad from public.productos p where p.id = new.producto_id;
  if new.unidad = l.unidad then
    new.factor := l.factor;
  elsif new.unidad = v_base_unidad then
    new.factor := 1;
  else
    raise exception 'compras: se recibe en la unidad de la orden o en la unidad base' using errcode = '23514', hint = 'compras_unidad_recepcion';
  end if;
  if new.cantidad <= 0 then
    raise exception 'compras: la cantidad tiene que ser mayor que cero' using errcode = '23514', hint = 'compras_cantidad';
  end if;
  select u.decimales into v_decimales from public.productos_unidades u where u.clave = new.unidad;
  if new.cantidad <> round(new.cantidad, coalesce(v_decimales, 0)) then
    raise exception 'compras: la cantidad tiene más decimales de los que admite la unidad'
      using errcode = '23514', hint = 'compras_decimales';
  end if;
  select u.decimales into v_decimales_base from public.productos_unidades u where u.clave = v_base_unidad;
  v_base := round(new.cantidad * new.factor, 6);
  if v_base <> round(v_base, coalesce(v_decimales_base, 0)) then
    raise exception 'compras: la cantidad en la unidad base tiene más decimales de los que admite'
      using errcode = '23514', hint = 'compras_decimales_base';
  end if;
  new.lote_codigo := nullif(upper(regexp_replace(coalesce(new.lote_codigo, ''), '[[:space:]]', '', 'g')), '');
  if new.lote_vencimiento is not null and new.lote_codigo is null then
    raise exception 'compras: el vencimiento va con un lote' using errcode = '23514', hint = 'compras_vencimiento';
  end if;
  return new;
end;
$$;

revoke execute on function public.compras_recepcion_linea_validar() from public, anon, authenticated, service_role;

drop trigger if exists validar_compras_recepcion_linea on public.compras_recepciones_lineas;
create trigger validar_compras_recepcion_linea before insert or update or delete on public.compras_recepciones_lineas
  for each row execute function public.compras_recepcion_linea_validar();

-- ============ 3) Consultas ============
-- security invoker: la RLS de quien llama decide filas. Las usan la
-- pantalla y, como el dueño, las dos definer.

-- Desglose de impuestos: por clase y porcentaje, base = suma de subtotales
-- y valor = round(base × porcentaje / 100, 2). Ignora las líneas sin precio.
-- Única definición del cálculo (diseño, 5.1)
create or replace function public.compras_orden_desglose(p_id uuid)
returns table (impuesto text, impuesto_nombre text, impuesto_tipo text, porcentaje numeric,
               base numeric, valor numeric, moneda text)
language sql stable security invoker set search_path = public, pg_temp as $$
  select l.impuesto, i.nombre, i.tipo, l.porcentaje_impuesto::numeric,
         sum(l.subtotal)::numeric, round(sum(l.subtotal) * l.porcentaje_impuesto / 100, 2)::numeric, l.subtotal_moneda::text
    from public.compras_ordenes_lineas l
    join public.productos_impuestos i on i.clave = l.impuesto
   where l.orden_id = p_id and l.subtotal is not null
   group by l.impuesto, i.nombre, i.tipo, l.porcentaje_impuesto, l.subtotal_moneda
   order by l.impuesto, l.porcentaje_impuesto;
$$;

revoke execute on function public.compras_orden_desglose(uuid) from public, anon;
grant execute on function public.compras_orden_desglose(uuid) to authenticated;

-- Huella de la orden y sus líneas: md5 del contenido de las filas, así que
-- cambia con cualquier edición, alta o borrado de línea, emisión,
-- devolución, transición o recepción, también dentro de una misma
-- transacción (updated_at es now(), fijo en toda ella). Zona y formato de
-- fechas fijos en la función: el texto no depende de la sesión. Nula si la
-- orden no existe para quien llama
create or replace function public.compras_orden_huella(p_id uuid)
returns text language sql stable security invoker
set search_path = public, pg_temp set timezone = 'UTC' set datestyle = 'ISO, YMD' set intervalstyle = 'postgres' as $$
  select md5(o::text || '|'
             || coalesce((select string_agg(l::text, ',' order by l.id)
                            from public.compras_ordenes_lineas l where l.orden_id = o.id), ''))
    from public.compras_ordenes o
   where o.id = p_id;
$$;

revoke execute on function public.compras_orden_huella(uuid) from public, anon;
grant execute on function public.compras_orden_huella(uuid) to authenticated;

-- Búsqueda de órdenes con el avance de lo recibido (porcentaje con un
-- decimal) y el total de filas. Escapa \ % _ antes de armar el patrón.
-- Tope de 200 por página
create or replace function public.compras_ordenes_buscar(
  p_q text default null,
  p_estado text default null,
  p_tercero uuid default null,
  p_fecha_desde date default null,
  p_fecha_hasta date default null,
  p_por_recibir boolean default false,
  p_limite int default 50,
  p_desde int default 0
)
returns table (fila public.compras_ordenes, avance numeric, total_filas bigint)
language sql stable security invoker set search_path = public, pg_temp as $$
  with b as (
    select '%' || replace(replace(replace(nullif(btrim(p_q), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%' as patron
  )
  select o,
         (select round(100 * sum(least(l.cantidad_recibida_base, l.cantidad_base)) / nullif(sum(l.cantidad_base), 0), 1)
            from public.compras_ordenes_lineas l where l.orden_id = o.id),
         count(*) over ()
    from public.compras_ordenes o, b
   where (b.patron is null or o.numero ilike b.patron or o.referencia ilike b.patron or o.tercero_nombre ilike b.patron)
     and (p_estado is null or o.estado = p_estado)
     and (p_tercero is null or o.tercero_id = p_tercero)
     and (p_fecha_desde is null or o.fecha >= p_fecha_desde)
     and (p_fecha_hasta is null or o.fecha <= p_fecha_hasta)
     and (not coalesce(p_por_recibir, false) or o.estado in ('aprobada', 'recibida_parcial'))
   order by o.fecha desc, o.numero desc nulls first, o.id
   limit least(greatest(coalesce(p_limite, 50), 1), 200)
  offset greatest(coalesce(p_desde, 0), 0);
$$;

revoke execute on function public.compras_ordenes_buscar(text, text, uuid, date, date, boolean, int, int) from public, anon;
grant execute on function public.compras_ordenes_buscar(text, text, uuid, date, date, boolean, int, int) to authenticated;

-- Pedido, recibido y pendiente por línea de la orden. pendiente va en la
-- unidad de la línea (redondeado a sus decimales); Recibir propone esa
-- unidad si el pendiente es exacto en ella y la unidad sigue con conversión
-- y sin archivar, y si no la base (diseño, 1.4.10). en_borradores_base es lo
-- que ya está en recepciones en borrador de la misma orden
create or replace function public.compras_pendiente(p_orden uuid)
returns table (orden_linea_id uuid, producto_id uuid, producto_codigo text, producto_nombre text,
               producto_tipo text, unidad text, factor numeric, cantidad numeric, cantidad_base numeric,
               recibida_base numeric, en_borradores_base numeric, pendiente_base numeric, pendiente numeric,
               unidad_recibir text, cantidad_recibir numeric)
language sql stable security invoker set search_path = public, pg_temp as $$
  select l.id, l.producto_id, l.producto_codigo, l.producto_nombre, p.tipo, l.unidad, l.factor::numeric, l.cantidad::numeric,
         l.cantidad_base::numeric, l.cantidad_recibida_base::numeric, coalesce(b.q, 0)::numeric, x.pendiente_base, x.pendiente,
         case when x.exacta then l.unidad else p.unidad_base end,
         case when x.exacta then x.pendiente else x.pendiente_base end
    from public.compras_ordenes_lineas l
    join public.productos p on p.id = l.producto_id
    left join public.productos_unidades u on u.clave = l.unidad
    left join lateral (select sum(rl.cantidad_base) as q
                         from public.compras_recepciones_lineas rl
                         join public.compras_recepciones r on r.id = rl.recepcion_id
                        where rl.orden_linea_id = l.id and r.estado = 'borrador') b on true
    cross join lateral (select (l.cantidad_base - l.cantidad_recibida_base)::numeric as pendiente_base) pb
    cross join lateral (
      select pb.pendiente_base,
             round(pb.pendiente_base / l.factor, coalesce(u.decimales, 0))::numeric as pendiente,
             (l.unidad = p.unidad_base
              or (u.archivado_en is null
                  and exists (select 1 from public.productos_conversiones c where c.producto_id = l.producto_id and c.unidad = l.unidad)))
             and round(round(pb.pendiente_base / l.factor, coalesce(u.decimales, 0)) * l.factor, 6) = pb.pendiente_base as exacta
    ) x
   where l.orden_id = p_orden
   order by l.orden, l.id;
$$;

revoke execute on function public.compras_pendiente(uuid) from public, anon;
grant execute on function public.compras_pendiente(uuid) to authenticated;

-- Cuántos usuarios fuera de p_excluir pueden aprobar de verdad: pasan
-- has_perm('aprobar_compras') y puede_ver_app('compras') con las reglas de
-- 00-base y 04 (administrador, o algún rol con aprobar_compras y alguno con
-- app_compras). Lee user_roles y roles sin la RLS de quien llama: solo la
-- ejecuta el dueño (la definer al aprobar). El módulo activo y mfa_ok() son
-- iguales para todos o del momento, y no entran
create or replace function public.compras_aprobadores(p_excluir uuid[] default '{}')
returns int language sql stable security invoker set search_path = public, pg_temp as $$
  select count(distinct ur.user_id)::int
    from public.user_roles ur
   where not (ur.user_id = any (coalesce(p_excluir, '{}')))
     and (exists (select 1 from public.user_roles a where a.user_id = ur.user_id and a.role = 'admin')
          or (exists (select 1 from public.user_roles a join public.roles k on k.name = a.role
                       where a.user_id = ur.user_id and 'aprobar_compras' = any (k.permissions))
              and exists (select 1 from public.user_roles a join public.roles k on k.name = a.role
                           where a.user_id = ur.user_id and 'app_compras' = any (k.permissions))));
$$;

revoke execute on function public.compras_aprobadores(uuid[]) from public, anon, authenticated, service_role;

-- ============ 4) Acciones sobre la orden y la recepción ============
-- Las dos de la API. security definer: escriben lo que la API no escribe y
-- piden número a series_siguiente. Comprueban a mano, en este orden, lo que
-- la RLS no les aplica (sesión, módulo activo, lectura, permiso de la
-- acción y segundo factor) y fallan sin dejar rastro. Dentro,
-- aplicar_transicion corre como el dueño (la RLS del documento no se le
-- aplica): lo sustituyen el for update con el estado ya comprobado y
-- has_perm, que lee auth.uid() de la sesión. Bloqueos siempre en el mismo
-- orden (diseño, sección 6): la recepción antes que la orden, la orden
-- antes que sus líneas, las líneas antes que los productos. Un 55P03
-- (lock_timeout) o un 40P01 (interbloqueo) sale con la pista
-- compras_ocupado.

-- Emitir, aprobar, devolver, anular y cerrar una orden. p_version es la
-- huella que vio quien la pide (compras_orden_huella): distinta de la de la
-- orden bloqueada, 40001 compras_version_cambio
create or replace function public.compras_orden_cambiar(p_id uuid, p_accion text, p_version text, p_motivo text default null)
returns text language plpgsql security definer set search_path = public, pg_temp set lock_timeout = '3s' as $$
declare
  o public.compras_ordenes;
  v_permiso text;
  v_desde text[];
  v_motivo text := nullif(btrim(p_motivo), '');
  v_hoy date := (now() at time zone public.zona_instalacion())::date;
  v_n int;
  v_texto text;
  v_texto2 text;
  v_archivado timestamptz;
  v_moneda text;
  v_umbral_j jsonb;
  v_umbral numeric;
  v_subtotal numeric;
  v_impuestos numeric;
  v_hacia text;
  v_autores uuid[];
  v_propia boolean;
  v_numero text;
begin
  v_permiso := case p_accion when 'emitir' then 'edit_compras' when 'aprobar' then 'aprobar_compras'
                             when 'devolver' then 'aprobar_compras' when 'anular' then 'edit_compras'
                             when 'cerrar' then 'edit_compras' end;
  if auth.uid() is null or not public.has_modulo('compras') or not public.puede_ver_app('compras')
     or (v_permiso is not null and not public.has_perm(v_permiso)) or not public.mfa_ok() then
    raise exception 'compras: no tienes permiso para esta acción sobre la orden' using errcode = '42501', hint = 'compras_sin_permiso';
  end if;
  if v_permiso is null then
    raise exception 'compras: acción desconocida: %', coalesce(p_accion, 'null') using errcode = '22023', hint = 'compras_accion';
  end if;
  if p_version is null or btrim(p_version) = '' then
    raise exception 'compras: falta la versión de la orden que viste' using errcode = '22023', hint = 'compras_version';
  end if;
  if p_accion in ('devolver', 'anular') and (v_motivo is null or char_length(v_motivo) not between 3 and 300) then
    raise exception 'compras: el motivo lleva de 3 a 300 caracteres' using errcode = '22023', hint = 'compras_motivo';
  end if;
  v_desde := case p_accion when 'emitir' then array['borrador'] when 'aprobar' then array['por_aprobar']
                           when 'devolver' then array['por_aprobar'] when 'anular' then array['por_aprobar', 'aprobada']
                           else array['recibida_parcial', 'recibida'] end;

  -- 1) La orden, bloqueada y en su estado de origen
  select * into o from public.compras_ordenes k where k.id = p_id for update;
  if not found or not (o.estado = any (v_desde)) then
    raise exception 'compras: la orden no existe o cambió de estado antes; vuelve a cargarla'
      using errcode = '40001', hint = 'estados_conflicto';
  end if;
  if p_accion = 'cerrar' and ((o.estado = 'recibida_parcial' and v_motivo is null)
                              or (v_motivo is not null and char_length(v_motivo) not between 3 and 300)) then
    raise exception 'compras: el motivo lleva de 3 a 300 caracteres' using errcode = '22023', hint = 'compras_motivo';
  end if;

  if p_accion = 'emitir' then
    -- 2) Fecha no futura y fuera de un periodo cerrado
    if o.fecha > v_hoy then
      raise exception 'compras: la fecha de la orden es futura' using errcode = '22023', hint = 'compras_fecha_futura';
    end if;
    perform public.bloqueo_exigir(o.fecha, 'global');

    -- 3) Líneas bloqueadas antes de leerlas; la huella con ellas bloqueadas
    select count(*) into v_n
      from (select l.id from public.compras_ordenes_lineas l where l.orden_id = p_id order by l.orden, l.id for update) x;
    if v_n = 0 then
      raise exception 'compras: la orden no tiene líneas' using errcode = '23514', hint = 'compras_sin_lineas';
    end if;
    if v_n > 500 then
      raise exception 'compras: una orden lleva como mucho 500 líneas' using errcode = '23514', hint = 'compras_lineas_tope';
    end if;
    select string_agg(distinct l.producto_codigo, ', ') into v_texto
      from public.compras_ordenes_lineas l where l.orden_id = p_id and l.precio_unitario is null;
    if v_texto is not null then
      raise exception 'compras: líneas sin precio: %', v_texto using errcode = '23514', hint = 'compras_sin_precio';
    end if;
    if public.compras_orden_huella(p_id) is distinct from p_version then
      raise exception 'compras: otra persona cambió esta orden; recarga para ver sus cambios'
        using errcode = '40001', hint = 'compras_version_cambio';
    end if;

    -- 4) Productos y tercero con for share: chocan con el update que los archiva
    select string_agg(x.codigo, ', ' order by x.codigo) filter (where x.archivado_en is not null),
           string_agg(x.codigo, ', ' order by x.codigo) filter (where not x.comprable)
      into v_texto, v_texto2
      from (select k.codigo, k.archivado_en, k.comprable from public.productos k
             where k.id in (select l.producto_id from public.compras_ordenes_lineas l where l.orden_id = p_id)
             order by k.id for share) x;
    if v_texto is not null then
      raise exception 'compras: productos archivados: %', v_texto using errcode = '23514', hint = 'compras_producto_archivado';
    end if;
    if v_texto2 is not null then
      raise exception 'compras: productos que no se compran: %', v_texto2 using errcode = '23514', hint = 'compras_no_comprable';
    end if;
    select t.archivado_en into v_archivado from public.terceros t where t.id = o.tercero_id for share;
    if v_archivado is not null then
      raise exception 'compras: el proveedor está archivado' using errcode = '23514', hint = 'compras_tercero_archivado';
    end if;

    -- 5) Moneda: todos los precios en la moneda base vigente
    select i.moneda_base, i.ajustes #> '{compras,umbral_aprobacion}' into v_moneda, v_umbral_j
      from public.instalacion i where i.id = 1;
    select string_agg(distinct l.producto_codigo, ', ') into v_texto
      from public.compras_ordenes_lineas l where l.orden_id = p_id and l.precio_unitario_moneda is distinct from v_moneda;
    if v_texto is not null then
      raise exception 'compras: precios en una moneda distinta de la base: %', v_texto using errcode = '23514', hint = 'compras_moneda';
    end if;

    -- 6) Desglose y totales
    delete from public.compras_ordenes_impuestos k where k.orden_id = p_id;
    insert into public.compras_ordenes_impuestos (orden_id, impuesto, impuesto_nombre, impuesto_tipo, porcentaje,
                                                  base, base_moneda, valor, valor_moneda)
    select p_id, d.impuesto, d.impuesto_nombre, d.impuesto_tipo, d.porcentaje, d.base, d.moneda, d.valor, d.moneda
      from public.compras_orden_desglose(p_id) d;
    select coalesce(sum(l.subtotal), 0) into v_subtotal from public.compras_ordenes_lineas l where l.orden_id = p_id;
    select coalesce(sum(k.valor), 0) into v_impuestos from public.compras_ordenes_impuestos k where k.orden_id = p_id;

    -- 7) Umbral (diseño, 5.3): ausente o null en JSON es sin aprobación por
    -- monto; un número entre 0 y el máximo de importe es el umbral; otro
    -- valor falla cerrado (umbral 0)
    if v_umbral_j is null or jsonb_typeof(v_umbral_j) = 'null' then
      v_umbral := null;
    elsif jsonb_typeof(v_umbral_j) <> 'number' then
      v_umbral := 0;
    elsif (v_umbral_j::text)::numeric between 0 and 99999999999999.9999 then
      v_umbral := round((v_umbral_j::text)::numeric, 4);
    else
      v_umbral := 0;
    end if;
    v_hacia := case when v_umbral is not null and v_subtotal + v_impuestos > v_umbral then 'por_aprobar' else 'aprobada' end;

    -- 8) Autores: quien creó, editó o emitió la orden o sus líneas
    select array_agg(distinct x.u) into v_autores
      from (select o.created_by as u
            union all select unnest(o.editores)
            union all select auth.uid()
            union all select l.created_by from public.compras_ordenes_lineas l where l.orden_id = p_id
            union all select l.updated_by from public.compras_ordenes_lineas l where l.orden_id = p_id) x
     where x.u is not null;

    -- 9) Número, copia del proveedor refrescada (decisión 11.9), totales y
    -- rastro, todo con la orden aún en borrador
    update public.compras_ordenes k
       set tercero_nombre = null,
           subtotal = v_subtotal, subtotal_moneda = v_moneda,
           impuestos = v_impuestos, impuestos_moneda = v_moneda,
           total = v_subtotal + v_impuestos, total_moneda = v_moneda,
           umbral_aprobacion = v_umbral, umbral_aprobacion_moneda = case when v_umbral is not null then v_moneda end,
           aprobacion = case when v_hacia = 'aprobada' then 'automatica' end,
           numero = coalesce(k.numero, public.series_siguiente('compras_orden', o.fecha)),
           emitida_en = now(), emitida_por = auth.uid(), autores = v_autores
     where k.id = p_id
    returning k.numero into v_numero;

    -- 10) Rol a demanda y transición (estados.transicion en audit_log)
    perform public.terceros_rol_asegurar(o.tercero_id, 'proveedor');
    perform public.aplicar_transicion('compras_orden', p_id, 'borrador', v_hacia);
    return v_numero;
  end if;

  -- Las demás: fuera de borrador las líneas no cambian; la huella enseguida
  if public.compras_orden_huella(p_id) is distinct from p_version then
    raise exception 'compras: otra persona cambió esta orden; recarga para ver sus cambios'
      using errcode = '40001', hint = 'compras_version_cambio';
  end if;

  if p_accion = 'aprobar' then
    v_propia := auth.uid() = any (coalesce(o.autores, '{}'));
    if v_propia and public.compras_aprobadores(coalesce(o.autores, '{}')) > 0 then
      raise exception 'compras: otro aprobador debe aprobar esta orden' using errcode = '42501', hint = 'compras_autoaprobacion';
    end if;
    update public.compras_ordenes k
       set aprobacion = case when v_propia then 'autoaprobada' else 'aprobador' end,
           aprobada_en = now(), aprobada_por = auth.uid()
     where k.id = p_id;
    perform public.aplicar_transicion('compras_orden', p_id, 'por_aprobar', 'aprobada');
  elsif p_accion = 'devolver' then
    -- Antes de la transición: con la orden aún por aprobar, el trigger no
    -- cuenta este cambio como una edición del borrador
    delete from public.compras_ordenes_impuestos k where k.orden_id = p_id;
    update public.compras_ordenes k
       set subtotal = null, subtotal_moneda = null, impuestos = null, impuestos_moneda = null,
           total = null, total_moneda = null, umbral_aprobacion = null, umbral_aprobacion_moneda = null,
           aprobacion = null, autores = null,
           devuelta_en = now(), devuelta_por = auth.uid(), devolucion_motivo = v_motivo
     where k.id = p_id;
    perform public.aplicar_transicion('compras_orden', p_id, 'por_aprobar', 'borrador');
  elsif p_accion = 'anular' then
    -- Sin fecha de bloqueo (decisión 11.11): la orden no mueve valores
    if exists (select 1 from public.compras_recepciones r where r.orden_id = p_id and r.estado = 'publicada')
       or exists (select 1 from public.compras_ordenes_lineas l where l.orden_id = p_id and l.cantidad_recibida_base <> 0) then
      raise exception 'compras: la orden tiene recepciones publicadas; anúlalas antes'
        using errcode = '23514', hint = 'compras_orden_con_recepciones';
    end if;
    update public.compras_ordenes k
       set anulada_en = now(), anulada_por = auth.uid(), anulacion_motivo = v_motivo
     where k.id = p_id;
    perform public.aplicar_transicion('compras_orden', p_id, o.estado, 'anulada');
  else
    update public.compras_ordenes k
       set cerrada_en = now(), cerrada_por = auth.uid(), cierre_motivo = v_motivo
     where k.id = p_id;
    perform public.aplicar_transicion('compras_orden', p_id, o.estado, 'cerrada');
  end if;
  return o.numero;
exception
  when lock_not_available or deadlock_detected then
    raise exception 'compras: otra persona está trabajando sobre esta orden; inténtalo de nuevo'
      using errcode = sqlstate, hint = 'compras_ocupado';
end;
$$;

revoke execute on function public.compras_orden_cambiar(uuid, text, text, text) from public, anon;
grant execute on function public.compras_orden_cambiar(uuid, text, text, text) to authenticated;

-- Publicar y anular una recepción. Con Existencias activo y algún bien,
-- publicar crea y publica la entrada por la interfaz de 24b
-- (inventario_entrada_externa) y anular la anula
-- (inventario_anular_externa): quien recibe necesita además app_inventario
-- y publicar_inventario (decisión 11.2). Sin Existencias solo cambia lo
-- recibido. Lo recibido por línea de la orden se compara contra lo pedido
-- con la orden y sus líneas bloqueadas
create or replace function public.compras_recepcion_cambiar(p_id uuid, p_accion text, p_motivo text default null)
returns text language plpgsql security definer set search_path = public, pg_temp set lock_timeout = '3s' as $$
declare
  rc public.compras_recepciones;
  o public.compras_ordenes;
  v_motivo text := nullif(btrim(p_motivo), '');
  v_hoy date := (now() at time zone public.zona_instalacion())::date;
  v_n int;
  v_texto text;
  v_mueve boolean;
  v_moneda text;
  v_numero text;
  v_lineas jsonb;
  v_entrada uuid;
  v_pedido numeric;
  v_recibido numeric;
  v_hacia text;
begin
  if auth.uid() is null or not public.has_modulo('compras') or not public.puede_ver_app('compras')
     or not public.has_perm('recibir_compras') or not public.mfa_ok() then
    raise exception 'compras: no tienes permiso para publicar o anular recepciones' using errcode = '42501', hint = 'compras_sin_permiso';
  end if;
  if p_accion is null or p_accion not in ('publicar', 'anular') then
    raise exception 'compras: acción desconocida: %', coalesce(p_accion, 'null') using errcode = '22023', hint = 'compras_accion';
  end if;
  if p_accion = 'anular' and (v_motivo is null or char_length(v_motivo) not between 3 and 300) then
    raise exception 'compras: el motivo lleva de 3 a 300 caracteres' using errcode = '22023', hint = 'compras_motivo';
  end if;

  -- 1) La recepción y después la orden, bloqueadas
  select * into rc from public.compras_recepciones k where k.id = p_id for update;
  if not found or rc.estado <> (case when p_accion = 'publicar' then 'borrador' else 'publicada' end) then
    raise exception 'compras: la recepción no existe o cambió de estado antes; vuelve a cargarla'
      using errcode = '40001', hint = 'estados_conflicto';
  end if;
  select * into o from public.compras_ordenes k where k.id = rc.orden_id for update;
  if p_accion = 'anular' and o.estado = 'cerrada' then
    raise exception 'compras: la orden está cerrada; su recepción ya no se anula' using errcode = '23514', hint = 'compras_orden_cerrada';
  end if;
  if o.estado not in (case when p_accion = 'publicar' then 'aprobada' else 'recibida' end, 'recibida_parcial') then
    raise exception 'compras: la orden no está aprobada ni recibida en parte (%)', o.estado
      using errcode = '23514', hint = 'compras_orden_no_recibe';
  end if;

  if p_accion = 'publicar' then
    -- 2) Fecha: no futura, no anterior a la orden, fuera de un periodo cerrado
    if rc.fecha > v_hoy then
      raise exception 'compras: la fecha de la recepción es futura' using errcode = '22023', hint = 'compras_fecha_futura';
    end if;
    if rc.fecha < o.fecha then
      raise exception 'compras: la recepción no puede tener fecha anterior a la de la orden' using errcode = '22023', hint = 'compras_fecha_orden';
    end if;
    perform public.bloqueo_exigir(rc.fecha, 'global');

    -- 3) Líneas de la recepción bloqueadas; cada una de una línea de esta
    -- orden, con su producto y con el factor de la orden o 1 en la base
    select count(*) into v_n
      from (select l.id from public.compras_recepciones_lineas l where l.recepcion_id = p_id order by l.orden, l.id for update) x;
    if v_n = 0 then
      raise exception 'compras: la recepción no tiene líneas' using errcode = '23514', hint = 'compras_sin_lineas';
    end if;
    if v_n > 500 then
      raise exception 'compras: una recepción lleva como mucho 500 líneas' using errcode = '23514', hint = 'compras_lineas_tope';
    end if;
    select string_agg(distinct rl.producto_codigo, ', ') into v_texto
      from public.compras_recepciones_lineas rl
      left join public.compras_ordenes_lineas ol on ol.id = rl.orden_linea_id
     where rl.recepcion_id = p_id and (ol.orden_id is distinct from o.id or ol.producto_id is distinct from rl.producto_id);
    if v_texto is not null then
      raise exception 'compras: líneas que no son de esta orden: %', v_texto using errcode = '23514', hint = 'compras_linea_ajena';
    end if;
    select string_agg(distinct rl.producto_codigo, ', ') into v_texto
      from public.compras_recepciones_lineas rl
      join public.compras_ordenes_lineas ol on ol.id = rl.orden_linea_id
      join public.productos p on p.id = rl.producto_id
     where rl.recepcion_id = p_id
       and not ((rl.unidad = ol.unidad and rl.factor = ol.factor) or (rl.unidad = p.unidad_base and rl.factor = 1));
    if v_texto is not null then
      raise exception 'compras: se recibe en la unidad de la orden o en la base: %', v_texto
        using errcode = '23514', hint = 'compras_unidad_recepcion';
    end if;

    -- 4) Líneas de la orden for update en orden de id y, después, los
    -- productos de la recepción for share: el tipo no cambia hasta el final
    perform 1 from public.compras_ordenes_lineas l where l.orden_id = o.id order by l.id for update;
    perform 1 from public.productos k
     where k.id in (select rl.producto_id from public.compras_recepciones_lineas rl where rl.recepcion_id = p_id)
     order by k.id for share;

    -- 5) Sobre-recepción contra lo recibido bajo bloqueo (decisión 11.3)
    select string_agg(ol.producto_codigo, ', ' order by ol.orden, ol.id) into v_texto
      from public.compras_ordenes_lineas ol
      join (select rl.orden_linea_id, sum(rl.cantidad_base) as q
              from public.compras_recepciones_lineas rl where rl.recepcion_id = p_id group by rl.orden_linea_id) x
        on x.orden_linea_id = ol.id
     where ol.cantidad_recibida_base + x.q > ol.cantidad_base;
    if v_texto is not null then
      raise exception 'compras: se recibiría más de lo pedido: %', v_texto using errcode = '23514', hint = 'compras_sobre_recepcion';
    end if;

    -- 6) Existencias: con el módulo activo y algún bien, todo lo que la
    -- entrada exige, antes de escribir nada. La fila de Existencias en
    -- modulos_instalacion queda for share hasta el final de la transacción:
    -- choca con el bloqueo de fila del update o el delete que lo desactiva,
    -- y la guarda del 29b, que corre después de ese bloqueo, ve esta
    -- recepción publicada. Sin fila no hay nada que bloquear. La actividad
    -- se relee en una sentencia aparte, con una instantánea posterior
    perform 1 from public.modulos_instalacion m where m.slug = 'inventario' for share;
    v_mueve := public.has_modulo('inventario')
               and exists (select 1 from public.compras_recepciones_lineas rl join public.productos k on k.id = rl.producto_id
                            where rl.recepcion_id = p_id and k.tipo = 'bien');
    if v_mueve then
      if to_regprocedure('public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)') is null
         or not exists (select 1 from pg_catalog.pg_constraint k
                         where k.conrelid = 'public.compras_recepciones'::regclass and k.conname = 'compras_recepciones_bodega_id_fkey'
                           and k.contype = 'f') then
        raise exception 'compras: falta el puente con Existencias; aplica el puente con modulos.mjs --activar compras'
          using errcode = '55000', hint = 'compras_puente_pendiente';
      end if;
      if not public.puede_ver_app('inventario') or not public.has_perm('publicar_inventario') then
        raise exception 'compras: para recibir con Existencias hace falta ver Existencias y publicar sus documentos'
          using errcode = '42501', hint = 'compras_sin_permiso_existencias';
      end if;
      if rc.bodega_id is null then
        raise exception 'compras: elige la bodega donde entra la mercancía' using errcode = '23514', hint = 'compras_sin_bodega';
      end if;
      select i.moneda_base into v_moneda from public.instalacion i where i.id = 1;
      if o.total_moneda is distinct from v_moneda then
        raise exception 'compras: la orden está en una moneda distinta de la base; anúlala y duplícala'
          using errcode = '23514', hint = 'compras_moneda';
      end if;
    end if;

    -- 7) Número y, con Existencias, la entrada: cantidad en unidad base y
    -- costo por unidad base con el precio y el factor de la línea de la
    -- orden (diseño, 5.4)
    v_numero := public.series_siguiente('compras_recepcion', rc.fecha);
    if v_mueve then
      select jsonb_agg(jsonb_build_object('producto_id', rl.producto_id, 'unidad', k.unidad_base, 'cantidad', rl.cantidad_base,
                                          'lote', rl.lote_codigo, 'vencimiento', rl.lote_vencimiento,
                                          'costo_unitario', round(ol.precio_unitario / ol.factor, 4))
                       order by rl.orden, rl.id)
        into v_lineas
        from public.compras_recepciones_lineas rl
        join public.compras_ordenes_lineas ol on ol.id = rl.orden_linea_id
        join public.productos k on k.id = rl.producto_id
       where rl.recepcion_id = p_id and k.tipo = 'bien';
      v_entrada := public.inventario_entrada_externa('compras', p_id, rc.bodega_id, rc.fecha, v_lineas,
                                                     o.numero || ' · ' || v_numero);
    end if;

    -- 8) Lo recibido por línea de la orden (el trigger de líneas no se
    -- dispara con esta columna)
    update public.compras_ordenes_lineas ol
       set cantidad_recibida_base = ol.cantidad_recibida_base + x.q
      from (select rl.orden_linea_id, sum(rl.cantidad_base) as q
              from public.compras_recepciones_lineas rl where rl.recepcion_id = p_id group by rl.orden_linea_id) x
     where ol.id = x.orden_linea_id;

    -- 9) Sello y transición de la recepción
    update public.compras_recepciones k
       set numero = v_numero, publicada_en = now(), publicada_por = auth.uid(),
           mueve_existencias = v_mueve, entrada_id = v_entrada
     where k.id = p_id;
    perform public.aplicar_transicion('compras_recepcion', p_id, 'borrador', 'publicada');
  else
    -- Anular: fecha de bloqueo, la entrada de Existencias si la hubo y lo
    -- recibido de vuelta
    perform public.bloqueo_exigir(rc.fecha, 'global');
    if rc.mueve_existencias then
      if not public.has_modulo('inventario') then
        raise exception 'compras: la recepción movió existencias y Existencias no está activo'
          using errcode = '42501', hint = 'compras_existencias_inactivo';
      end if;
      if to_regprocedure('public.inventario_anular_externa(text,uuid,text)') is null
         or not exists (select 1 from pg_catalog.pg_constraint k
                         where k.conrelid = 'public.compras_recepciones'::regclass and k.conname = 'compras_recepciones_bodega_id_fkey'
                           and k.contype = 'f') then
        raise exception 'compras: falta el puente con Existencias; aplica el puente con modulos.mjs --activar compras'
          using errcode = '55000', hint = 'compras_puente_pendiente';
      end if;
      if not public.puede_ver_app('inventario') or not public.has_perm('publicar_inventario') then
        raise exception 'compras: para anular con Existencias hace falta ver Existencias y publicar sus documentos'
          using errcode = '42501', hint = 'compras_sin_permiso_existencias';
      end if;
      perform public.inventario_anular_externa('compras', p_id, v_motivo);
    end if;
    perform 1 from public.compras_ordenes_lineas l where l.orden_id = o.id order by l.id for update;
    update public.compras_ordenes_lineas ol
       set cantidad_recibida_base = ol.cantidad_recibida_base - x.q
      from (select rl.orden_linea_id, sum(rl.cantidad_base) as q
              from public.compras_recepciones_lineas rl where rl.recepcion_id = p_id group by rl.orden_linea_id) x
     where ol.id = x.orden_linea_id;
    update public.compras_recepciones k
       set anulada_en = now(), anulada_por = auth.uid(), anulacion_motivo = v_motivo
     where k.id = p_id;
    perform public.aplicar_transicion('compras_recepcion', p_id, 'publicada', 'anulada');
    v_numero := rc.numero;
  end if;

  -- 10) Estado de la orden derivado de lo recibido (diseño, 1.4.5)
  select sum(least(l.cantidad_recibida_base, l.cantidad_base)), sum(l.cantidad_base) into v_recibido, v_pedido
    from public.compras_ordenes_lineas l where l.orden_id = o.id;
  v_hacia := case when coalesce(v_recibido, 0) = 0 then 'aprobada'
                  when v_recibido >= v_pedido then 'recibida'
                  else 'recibida_parcial' end;
  if v_hacia <> o.estado then
    perform public.aplicar_transicion('compras_orden', o.id, o.estado, v_hacia);
  end if;
  return v_numero;
exception
  when lock_not_available or deadlock_detected then
    raise exception 'compras: otra persona está trabajando sobre esta orden; inténtalo de nuevo'
      using errcode = sqlstate, hint = 'compras_ocupado';
end;
$$;

revoke execute on function public.compras_recepcion_cambiar(uuid, text, text) from public, anon;
grant execute on function public.compras_recepcion_cambiar(uuid, text, text) to authenticated;

-- ============ 5) RLS, grants y políticas ============
alter table public.compras_ordenes enable row level security;
alter table public.compras_ordenes_lineas enable row level security;
alter table public.compras_ordenes_impuestos enable row level security;
alter table public.compras_recepciones enable row level security;
alter table public.compras_recepciones_lineas enable row level security;

revoke all on table public.compras_ordenes, public.compras_ordenes_lineas, public.compras_ordenes_impuestos,
                    public.compras_recepciones, public.compras_recepciones_lineas from anon, authenticated, service_role;

-- Lectura para todas; la escritura por columna, con id (alta idempotente,
-- altas.ts). Estado, número, totales, umbral, aprobación, autores,
-- rastros, subtotales, lo recibido, la entrada y el desglose no los escribe
-- la API
grant select on table public.compras_ordenes, public.compras_ordenes_lineas, public.compras_ordenes_impuestos,
                      public.compras_recepciones, public.compras_recepciones_lineas to authenticated, service_role;
grant insert (id, fecha, fecha_entrega, tercero_id, condicion_pago_dias, referencia, notas, creado_via)
  on table public.compras_ordenes to authenticated, service_role;
grant update (fecha, fecha_entrega, tercero_id, tercero_nombre, condicion_pago_dias, referencia, notas)
  on table public.compras_ordenes to authenticated, service_role;
grant delete on table public.compras_ordenes to authenticated, service_role;
grant insert (id, orden_id, orden, producto_id, unidad, cantidad, precio_unitario, impuesto, notas, creado_via)
  on table public.compras_ordenes_lineas to authenticated, service_role;
grant update (orden, producto_id, unidad, cantidad, precio_unitario, impuesto, notas)
  on table public.compras_ordenes_lineas to authenticated, service_role;
grant delete on table public.compras_ordenes_lineas to authenticated, service_role;
grant insert (id, orden_id, fecha, bodega_id, referencia, notas, creado_via)
  on table public.compras_recepciones to authenticated, service_role;
grant update (fecha, bodega_id, referencia, notas) on table public.compras_recepciones to authenticated, service_role;
grant delete on table public.compras_recepciones to authenticated, service_role;
grant insert (id, recepcion_id, orden_linea_id, orden, unidad, cantidad, lote_codigo, lote_vencimiento, creado_via)
  on table public.compras_recepciones_lineas to authenticated, service_role;
grant update (orden, unidad, cantidad, lote_codigo, lote_vencimiento) on table public.compras_recepciones_lineas to authenticated, service_role;
grant delete on table public.compras_recepciones_lineas to authenticated, service_role;

-- Órdenes: leer con Compras; crear, cambiar y borrar con edit_compras, solo
-- en borrador (fuera de borrador también la guarda de 09c impide borrar)
drop policy if exists compras_ordenes_select on public.compras_ordenes;
create policy compras_ordenes_select on public.compras_ordenes
  for select to authenticated using ((select public.puede_ver_app('compras')));
drop policy if exists compras_ordenes_insert on public.compras_ordenes;
create policy compras_ordenes_insert on public.compras_ordenes
  for insert to authenticated
  with check ((select public.has_perm('edit_compras')) and (select public.puede_ver_app('compras')) and estado = 'borrador');
drop policy if exists compras_ordenes_update on public.compras_ordenes;
create policy compras_ordenes_update on public.compras_ordenes
  for update to authenticated
  using ((select public.has_perm('edit_compras')) and (select public.puede_ver_app('compras')) and estado = 'borrador')
  with check ((select public.has_perm('edit_compras')) and (select public.puede_ver_app('compras')) and estado = 'borrador');
drop policy if exists compras_ordenes_delete on public.compras_ordenes;
create policy compras_ordenes_delete on public.compras_ordenes
  for delete to authenticated
  using ((select public.has_perm('edit_compras')) and (select public.puede_ver_app('compras')) and estado = 'borrador');

-- Líneas de la orden: las de un borrador
drop policy if exists compras_ordenes_lineas_select on public.compras_ordenes_lineas;
create policy compras_ordenes_lineas_select on public.compras_ordenes_lineas
  for select to authenticated using ((select public.puede_ver_app('compras')));
drop policy if exists compras_ordenes_lineas_insert on public.compras_ordenes_lineas;
create policy compras_ordenes_lineas_insert on public.compras_ordenes_lineas
  for insert to authenticated
  with check ((select public.has_perm('edit_compras')) and (select public.puede_ver_app('compras'))
              and exists (select 1 from public.compras_ordenes o where o.id = compras_ordenes_lineas.orden_id and o.estado = 'borrador'));
drop policy if exists compras_ordenes_lineas_update on public.compras_ordenes_lineas;
create policy compras_ordenes_lineas_update on public.compras_ordenes_lineas
  for update to authenticated
  using ((select public.has_perm('edit_compras')) and (select public.puede_ver_app('compras'))
         and exists (select 1 from public.compras_ordenes o where o.id = compras_ordenes_lineas.orden_id and o.estado = 'borrador'))
  with check ((select public.has_perm('edit_compras')) and (select public.puede_ver_app('compras'))
              and exists (select 1 from public.compras_ordenes o where o.id = compras_ordenes_lineas.orden_id and o.estado = 'borrador'));
drop policy if exists compras_ordenes_lineas_delete on public.compras_ordenes_lineas;
create policy compras_ordenes_lineas_delete on public.compras_ordenes_lineas
  for delete to authenticated
  using ((select public.has_perm('edit_compras')) and (select public.puede_ver_app('compras'))
         and exists (select 1 from public.compras_ordenes o where o.id = compras_ordenes_lineas.orden_id and o.estado = 'borrador'));

-- Desglose: solo lectura
drop policy if exists compras_ordenes_impuestos_select on public.compras_ordenes_impuestos;
create policy compras_ordenes_impuestos_select on public.compras_ordenes_impuestos
  for select to authenticated using ((select public.puede_ver_app('compras')));

-- Recepciones: crear, cambiar y borrar con recibir_compras, solo en borrador
drop policy if exists compras_recepciones_select on public.compras_recepciones;
create policy compras_recepciones_select on public.compras_recepciones
  for select to authenticated using ((select public.puede_ver_app('compras')));
drop policy if exists compras_recepciones_insert on public.compras_recepciones;
create policy compras_recepciones_insert on public.compras_recepciones
  for insert to authenticated
  with check ((select public.has_perm('recibir_compras')) and (select public.puede_ver_app('compras')) and estado = 'borrador');
drop policy if exists compras_recepciones_update on public.compras_recepciones;
create policy compras_recepciones_update on public.compras_recepciones
  for update to authenticated
  using ((select public.has_perm('recibir_compras')) and (select public.puede_ver_app('compras')) and estado = 'borrador')
  with check ((select public.has_perm('recibir_compras')) and (select public.puede_ver_app('compras')) and estado = 'borrador');
drop policy if exists compras_recepciones_delete on public.compras_recepciones;
create policy compras_recepciones_delete on public.compras_recepciones
  for delete to authenticated
  using ((select public.has_perm('recibir_compras')) and (select public.puede_ver_app('compras')) and estado = 'borrador');

-- Líneas de la recepción: las de un borrador
drop policy if exists compras_recepciones_lineas_select on public.compras_recepciones_lineas;
create policy compras_recepciones_lineas_select on public.compras_recepciones_lineas
  for select to authenticated using ((select public.puede_ver_app('compras')));
drop policy if exists compras_recepciones_lineas_insert on public.compras_recepciones_lineas;
create policy compras_recepciones_lineas_insert on public.compras_recepciones_lineas
  for insert to authenticated
  with check ((select public.has_perm('recibir_compras')) and (select public.puede_ver_app('compras'))
              and exists (select 1 from public.compras_recepciones r
                           where r.id = compras_recepciones_lineas.recepcion_id and r.estado = 'borrador'));
drop policy if exists compras_recepciones_lineas_update on public.compras_recepciones_lineas;
create policy compras_recepciones_lineas_update on public.compras_recepciones_lineas
  for update to authenticated
  using ((select public.has_perm('recibir_compras')) and (select public.puede_ver_app('compras'))
         and exists (select 1 from public.compras_recepciones r
                      where r.id = compras_recepciones_lineas.recepcion_id and r.estado = 'borrador'))
  with check ((select public.has_perm('recibir_compras')) and (select public.puede_ver_app('compras'))
              and exists (select 1 from public.compras_recepciones r
                           where r.id = compras_recepciones_lineas.recepcion_id and r.estado = 'borrador'));
drop policy if exists compras_recepciones_lineas_delete on public.compras_recepciones_lineas;
create policy compras_recepciones_lineas_delete on public.compras_recepciones_lineas
  for delete to authenticated
  using ((select public.has_perm('recibir_compras')) and (select public.puede_ver_app('compras'))
         and exists (select 1 from public.compras_recepciones r
                      where r.id = compras_recepciones_lineas.recepcion_id and r.estado = 'borrador'));

select public.aplicar_politica_modulo('public.compras_ordenes', array['compras']);
select public.aplicar_politica_modulo('public.compras_ordenes_lineas', array['compras']);
select public.aplicar_politica_modulo('public.compras_ordenes_impuestos', array['compras']);
select public.aplicar_politica_modulo('public.compras_recepciones', array['compras']);
select public.aplicar_politica_modulo('public.compras_recepciones_lineas', array['compras']);

-- ============ 6) Series ============
-- Con huecos, sin reinicio, 5 cifras. Quien tiene gestionar_series cambia
-- prefijo y relleno después; el modo y el reinicio no cambian
insert into public.series (clave, prefijo, relleno, modo) values
  ('compras_orden', 'OC-', 5, 'con_huecos'),
  ('compras_recepcion', 'RC-', 5, 'con_huecos')
on conflict (clave) do nothing;

-- exigir_mfa en las tablas nuevas (03-mfa)
select public.aplicar_exigir_mfa();

notify pgrst, 'reload schema';

-- ============ Verificación: aborta el archivo si algo no quedó ============
-- Las comprobaciones 50 a 53 y 59 de verificar.sql, más RLS, módulo y MFA
-- en las cinco tablas
do $$
declare
  v text;
  v_tablas text[] := array['compras_ordenes', 'compras_ordenes_lineas', 'compras_ordenes_impuestos',
                           'compras_recepciones', 'compras_recepciones_lineas'];
  v_cerradas text[] := array['public.compras_aprobadores(uuid[])', 'public.compras_orden_validar()',
                             'public.compras_orden_linea_validar()', 'public.compras_recepcion_validar()',
                             'public.compras_recepcion_linea_preparar()', 'public.compras_recepcion_linea_validar()'];
  v_src_orden text;
  v_src_rec text;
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
                        and p.policyname = 'modulo_compras' and p.permissive = 'RESTRICTIVE');
  if v is not null then
    raise exception '29-compras: tablas sin crear, sin RLS, sin exigir_mfa o sin modulo_compras: %', v;
  end if;

  -- 50) Las únicas definer compras_% son las dos de la API, todas con
  -- search_path, sin PUBLIC ni anon; compras_aprobadores y los triggers
  -- solo del dueño; las dos definer con sus comprobaciones
  select string_agg(p.proname, ', ' order by p.proname) into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'compras\_%' and p.prosecdef;
  if v is distinct from 'compras_orden_cambiar, compras_recepcion_cambiar' then
    raise exception '29-compras: funciones security definer de compras distintas de las dos previstas: %', coalesce(v, 'ninguna');
  end if;
  select string_agg(p.oid::regprocedure::text, ', ') into v
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'compras\_%'
     and (not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')
          or exists (select 1 from pg_catalog.aclexplode(coalesce(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
                      where a.grantee = 0 and a.privilege_type = 'EXECUTE')
          or has_function_privilege('anon', p.oid, 'execute'));
  if v is not null then
    raise exception '29-compras: funciones sin search_path o ejecutables por PUBLIC o anon: %', v;
  end if;
  select string_agg(f, ', ') into v
    from unnest(v_cerradas) f
   where to_regprocedure(f) is null
      or has_function_privilege('authenticated', f, 'execute')
      or has_function_privilege('service_role', f, 'execute');
  if v is not null then
    raise exception '29-compras: funciones que faltan o que la API ejecuta: %', v;
  end if;
  select string_agg(f, ', ') into v
    from unnest(array['public.compras_orden_cambiar(uuid,text,text,text)', 'public.compras_recepcion_cambiar(uuid,text,text)',
                      'public.compras_orden_desglose(uuid)', 'public.compras_orden_huella(uuid)',
                      'public.compras_ordenes_buscar(text,text,uuid,date,date,boolean,integer,integer)',
                      'public.compras_pendiente(uuid)']) f
   where to_regprocedure(f) is null or not has_function_privilege('authenticated', f, 'execute');
  if v is not null then
    raise exception '29-compras: funciones de la API que faltan o que authenticated no ejecuta: %', v;
  end if;
  select p.prosrc into v_src_orden from pg_catalog.pg_proc p where p.oid = 'public.compras_orden_cambiar(uuid,text,text,text)'::regprocedure;
  select p.prosrc into v_src_rec from pg_catalog.pg_proc p where p.oid = 'public.compras_recepcion_cambiar(uuid,text,text)'::regprocedure;
  select string_agg(g, ', ') into v
    from unnest(array['has_modulo(''compras'')', 'mfa_ok()', 'bloqueo_exigir(', 'aplicar_transicion(', '''edit_compras''',
                      '''aprobar_compras''', 'compras_orden_huella(', 'compras_aprobadores(']) g
   where position(g in v_src_orden) = 0;
  if v is not null then
    raise exception '29-compras: compras_orden_cambiar no nombra %', v;
  end if;
  select string_agg(g, ', ') into v
    from unnest(array['has_modulo(''compras'')', 'mfa_ok()', 'bloqueo_exigir(', 'aplicar_transicion(', 'has_perm(''recibir_compras'')',
                      'puede_ver_app(''inventario'')', 'has_perm(''publicar_inventario'')', 'compras_sobre_recepcion',
                      'compras_moneda']) g
   where position(g in v_src_rec) = 0;
  if v is not null then
    raise exception '29-compras: compras_recepcion_cambiar no nombra %', v;
  end if;
  if has_function_privilege('authenticated', 'public.series_siguiente(text,date)', 'execute')
     or has_function_privilege('authenticated', 'public.terceros_rol_asegurar(uuid,text)', 'execute') then
    raise exception '29-compras: authenticated ejecuta series_siguiente o terceros_rol_asegurar';
  end if;

  -- 51) Columnas cerradas: la API no escribe estado, número, totales,
  -- umbral, aprobación, autores, rastros, subtotales, lo recibido, la
  -- orden de una recepción, la línea o el producto de una línea de
  -- recepción, ni la entrada; nada sobre el desglose
  select string_agg(x.t || '.' || x.c || ' (' || r.rol || ')', ', ') into v
    from (select 'compras_ordenes' as t, unnest(array['estado', 'numero', 'subtotal', 'subtotal_moneda', 'impuestos', 'impuestos_moneda',
                                                      'total', 'total_moneda', 'umbral_aprobacion', 'umbral_aprobacion_moneda',
                                                      'aprobacion', 'editores', 'autores', 'emitida_en', 'emitida_por',
                                                      'aprobada_en', 'aprobada_por', 'devuelta_en', 'devuelta_por', 'devolucion_motivo',
                                                      'cerrada_en', 'cerrada_por', 'cierre_motivo', 'anulada_en', 'anulada_por',
                                                      'anulacion_motivo']) as c
          union all
          select 'compras_ordenes_lineas', unnest(array['subtotal', 'subtotal_moneda', 'precio_unitario_moneda', 'porcentaje_impuesto',
                                                       'cantidad_recibida_base', 'orden_id'])
          union all
          select 'compras_recepciones', unnest(array['estado', 'numero', 'orden_id', 'mueve_existencias', 'entrada_id', 'publicada_en',
                                                    'publicada_por', 'anulada_en', 'anulada_por', 'anulacion_motivo'])
          union all
          select 'compras_recepciones_lineas', unnest(array['orden_linea_id', 'producto_id', 'recepcion_id'])) x
    cross join unnest(array['authenticated', 'service_role']) r(rol)
   where has_column_privilege(r.rol, 'public.' || x.t, x.c, 'update');
  if v is not null then
    raise exception '29-compras: la API puede cambiar columnas cerradas: %', v;
  end if;
  select string_agg(x.c || ' (' || r.rol || ')', ', ') into v
    from unnest(array['estado', 'numero', 'subtotal', 'impuestos', 'total', 'umbral_aprobacion', 'aprobacion', 'editores', 'autores',
                      'emitida_por', 'aprobada_por']) x(c)
    cross join unnest(array['authenticated', 'service_role']) r(rol)
   where has_column_privilege(r.rol, 'public.compras_ordenes', x.c, 'insert');
  if v is not null
     or has_column_privilege('authenticated', 'public.compras_ordenes_lineas', 'cantidad_recibida_base', 'insert')
     or has_column_privilege('service_role', 'public.compras_ordenes_lineas', 'cantidad_recibida_base', 'insert')
     or has_column_privilege('authenticated', 'public.compras_ordenes_lineas', 'subtotal', 'insert')
     or has_column_privilege('authenticated', 'public.compras_recepciones', 'estado', 'insert')
     or has_column_privilege('authenticated', 'public.compras_recepciones', 'entrada_id', 'insert')
     or has_column_privilege('authenticated', 'public.compras_recepciones', 'mueve_existencias', 'insert')
     or has_column_privilege('authenticated', 'public.compras_recepciones_lineas', 'producto_id', 'insert') then
    raise exception '29-compras: la API da de alta columnas cerradas: %', coalesce(v, 'líneas o recepciones');
  end if;
  if has_any_column_privilege('authenticated', 'public.compras_ordenes_impuestos', 'insert')
     or has_any_column_privilege('authenticated', 'public.compras_ordenes_impuestos', 'update')
     or has_table_privilege('authenticated', 'public.compras_ordenes_impuestos', 'delete')
     or has_any_column_privilege('service_role', 'public.compras_ordenes_impuestos', 'insert')
     or has_any_column_privilege('service_role', 'public.compras_ordenes_impuestos', 'update')
     or has_table_privilege('service_role', 'public.compras_ordenes_impuestos', 'delete')
     or exists (select 1 from unnest(v_tablas) x
                 where has_table_privilege('authenticated', 'public.' || x, 'truncate')
                    or has_table_privilege('service_role', 'public.' || x, 'truncate')
                    or has_table_privilege('anon', 'public.' || x, 'select')) then
    raise exception '29-compras: el desglose se escribe desde la API, truncate permitido o anon lee';
  end if;

  -- 52) Estados y series
  if (select count(*) from public.estados_entidades e
       where (e.entidad = 'compras_orden' and e.tabla = 'public.compras_ordenes'::regclass)
          or (e.entidad = 'compras_recepcion' and e.tabla = 'public.compras_recepciones'::regclass)) <> 2
     or (select string_agg(s.clave || ':' || s.categoria || ':' || s.inicial::text, ',' order by s.clave)
           from public.estados s where s.entidad = 'compras_orden')
        is distinct from 'anulada:anulado:false,aprobada:aprobado:false,borrador:borrador:true,cerrada:hecho:false,'
                         'por_aprobar:en_curso:false,recibida:hecho:false,recibida_parcial:en_curso:false'
     or (select string_agg(t.desde || '>' || t.hacia || ':' || t.permiso, ',' order by t.desde, t.hacia)
           from public.estados_transiciones t where t.entidad = 'compras_orden')
        is distinct from 'aprobada>anulada:edit_compras,aprobada>recibida:recibir_compras,aprobada>recibida_parcial:recibir_compras,'
                         'borrador>aprobada:edit_compras,borrador>por_aprobar:edit_compras,'
                         'por_aprobar>anulada:edit_compras,por_aprobar>aprobada:aprobar_compras,por_aprobar>borrador:aprobar_compras,'
                         'recibida>aprobada:recibir_compras,recibida>cerrada:edit_compras,recibida>recibida_parcial:recibir_compras,'
                         'recibida_parcial>aprobada:recibir_compras,recibida_parcial>cerrada:edit_compras,'
                         'recibida_parcial>recibida:recibir_compras'
     or (select string_agg(s.clave || ':' || s.categoria || ':' || s.inicial::text, ',' order by s.clave)
           from public.estados s where s.entidad = 'compras_recepcion')
        is distinct from 'anulada:anulado:false,borrador:borrador:true,publicada:hecho:false'
     or (select string_agg(t.desde || '>' || t.hacia || ':' || t.permiso, ',' order by t.desde)
           from public.estados_transiciones t where t.entidad = 'compras_recepcion')
        is distinct from 'borrador>publicada:recibir_compras,publicada>anulada:recibir_compras'
     or (select count(*) from pg_catalog.pg_trigger g
          where g.tgrelid in ('public.compras_ordenes'::regclass, 'public.compras_recepciones'::regclass)
            and g.tgname = 'zy_estados_guardia' and not g.tgisinternal and g.tgenabled <> 'D') <> 2 then
    raise exception '29-compras: las entidades compras_orden y compras_recepcion no tienen exactamente sus estados, sus transiciones y su guarda';
  end if;
  if (select count(*) from public.series s
       where s.clave in ('compras_orden', 'compras_recepcion') and s.modo = 'con_huecos' and s.reinicio = 'nunca') <> 2 then
    raise exception '29-compras: una serie compras_* falta o ya existe con otro modo o con reinicio; los documentos necesitan series con huecos y sin reinicio';
  end if;

  -- 53) Llaves en restrict, salvo las tres cascadas documentadas
  select string_agg(k.conrelid::regclass::text || '.' || k.conname, ', ') into v
    from pg_catalog.pg_constraint k join pg_catalog.pg_class c on c.oid = k.conrelid
   where k.contype = 'f' and c.relname like 'compras\_%' and c.relnamespace = 'public'::regnamespace
     and k.confdeltype::text <> case when k.conname in ('compras_ordenes_lineas_orden_id_fkey', 'compras_ordenes_impuestos_orden_id_fkey',
                                                       'compras_recepciones_lineas_recepcion_id_fkey')
                               then 'c' else 'r' end;
  if v is not null then
    raise exception '29-compras: llaves con otro borrado del previsto: %', v;
  end if;

  -- 59) Guardas de concurrencia en el código
  if position('where k.id = p_id for update' in v_src_orden) = 0
     or position('order by l.orden, l.id for update' in v_src_orden) = 0
     or position('order by k.id for share' in v_src_orden) = 0
     or position('lock_not_available or deadlock_detected' in v_src_orden) = 0 then
    raise exception '29-compras: compras_orden_cambiar sin los bloqueos de la orden, sus líneas y productos, o sin compras_ocupado';
  end if;
  if position('from public.compras_recepciones k where k.id = p_id for update' in v_src_rec) = 0
     or position('from public.compras_recepciones k where k.id = p_id for update' in v_src_rec)
        > position('from public.compras_ordenes k where k.id = rc.orden_id for update' in v_src_rec)
     or position('where l.orden_id = o.id order by l.id for update' in v_src_rec) = 0
     or position('where l.orden_id = o.id order by l.id for update' in v_src_rec) > position('compras_sobre_recepcion' in v_src_rec)
     or position('order by k.id for share' in v_src_rec) = 0
     or position('lock_not_available or deadlock_detected' in v_src_rec) = 0 then
    raise exception '29-compras: compras_recepcion_cambiar sin la recepción antes que la orden, las líneas de la orden antes de comparar lo recibido, los productos for share o compras_ocupado';
  end if;
  if position('from public.modulos_instalacion m where m.slug = ''inventario'' for share' in v_src_rec) = 0
     or position('from public.modulos_instalacion m where m.slug = ''inventario'' for share' in v_src_rec)
        > position('v_mueve := public.has_modulo(''inventario'')' in v_src_rec) then
    raise exception '29-compras: compras_recepcion_cambiar no bloquea la fila de Existencias for share antes de leer si está activo';
  end if;
  if position('for share' in (select p.prosrc from pg_catalog.pg_proc p where p.oid = 'public.compras_orden_linea_validar()'::regprocedure)) = 0
     or position('for share' in (select p.prosrc from pg_catalog.pg_proc p where p.oid = 'public.compras_recepcion_linea_validar()'::regprocedure)) = 0 then
    raise exception '29-compras: los triggers de líneas no leen su documento for share';
  end if;

  -- Líneas registradas y referencia al tercero
  if (select count(*) from public.productos_lineas l
       where l.modulo = 'compras' and l.tabla in ('public.compras_ordenes_lineas'::regclass, 'public.compras_recepciones_lineas'::regclass)) <> 2
     or not exists (select 1 from public.productos_lineas l where l.tabla = 'public.compras_ordenes_lineas'::regclass and l.con_impuesto)
     or not exists (select 1 from pg_catalog.pg_trigger g
                     where g.tgrelid = 'public.compras_ordenes'::regclass and g.tgname = 'terceros_referencia_preparar'
                       and not g.tgisinternal and g.tgenabled <> 'D') then
    raise exception '29-compras: las líneas no quedaron registradas en productos_lineas o falta la referencia al tercero';
  end if;
end $$;
