import { esLlaveRepetida, filaInsertada, filaYaCreada, type Equivalencias } from '../../../lib/altas'
import { logAction } from '../../../lib/audit'
import { supabase } from '../../../lib/supabase'
import { aMicro } from '../../inventario/lib/cantidades'
import { filtroNumeroOReferencia } from '../../inventario/lib/filtros'
import { Conflicto, SinFilas } from './errores'
import { parametrosBuscar, type FiltrosOrdenes, type FiltrosRecepciones } from './filtros'
import { leerUmbral } from './totales'
import type { Impuesto, LineaOrden, LineaRecepcion, Orden, OrdenDeLista, Pendiente, ProductoDeLinea, Proveedor, Recepcion, RecepcionDeLista } from './tipos'

// Acceso a Supabase del módulo Compras (29-compras.sql). Cada escritura pide
// .select() y falla si no tocó filas: la RLS no da error, devuelve cero filas.
// La base hace cumplir permisos y reglas; aquí solo se traduce.

export { traducirError, campoDeCabecera, codigosSenalados, esConflicto, pistaDe, Conflicto, SinFilas } from './errores'

function afectadas<T>(rows: T[] | null): T[] {
  if (!rows || rows.length === 0) throw new SinFilas()
  return rows
}

// Los filtros «in» van en la URL: de 100 en 100
const trozos = <T>(lista: T[]): T[][] => Array.from({ length: Math.ceil(lista.length / 100) }, (_, i) => lista.slice(i * 100, (i + 1) * 100))

// La base devuelve como número lo que se envía como texto
const mismoNumero = (enviado: unknown, guardado: unknown) =>
  enviado === null || guardado === null ? enviado === guardado : aMicro(String(enviado)) === aMicro(String(guardado))

// ---------- Órdenes ----------

export async function buscarOrdenes(f: FiltrosOrdenes, desde: number, limite: number): Promise<{ filas: OrdenDeLista[]; total: number }> {
  const { data, error } = await supabase.rpc('compras_ordenes_buscar', parametrosBuscar(f, desde, limite))
  if (error) throw error
  const filas = (data ?? []) as { fila: Orden; avance: number | null; total_filas: number }[]
  return { filas: filas.map((x) => ({ ...x.fila, avance: x.avance })), total: Number(filas[0]?.total_filas ?? 0) }
}

export type Conteos = { total: number; borradores: number; porAprobar: number; porRecibir: number; recibidas: number }

export async function contarOrdenes(): Promise<Conteos> {
  const base = () => supabase.from('compras_ordenes').select('id', { count: 'exact', head: true })
  const r = await Promise.all([
    base(),
    base().eq('estado', 'borrador'),
    base().eq('estado', 'por_aprobar'),
    base().in('estado', ['aprobada', 'recibida_parcial']),
    base().eq('estado', 'recibida'),
  ])
  for (const x of r) if (x.error) throw x.error
  const [total, borradores, porAprobar, porRecibir, recibidas] = r.map((x) => x.count ?? 0)
  return { total, borradores, porAprobar, porRecibir, recibidas }
}

export async function leerOrden(id: string): Promise<Orden> {
  const { data, error } = await supabase.from('compras_ordenes').select('*').eq('id', id).single()
  if (error) throw error
  return data as Orden
}

/** La versión que se manda en cada acción. Se lee ANTES que la orden y sus líneas. */
export async function leerHuella(id: string): Promise<string> {
  const { data, error } = await supabase.rpc('compras_orden_huella', { p_id: id })
  if (error) throw error
  return String(data ?? '')
}

export async function leerLineasOrden(orden: string): Promise<LineaOrden[]> {
  // Una orden lleva como mucho 500 líneas: caben en una respuesta
  const { data, error } = await supabase.from('compras_ordenes_lineas').select('*').eq('orden_id', orden).order('orden').order('id')
  if (error) throw error
  return (data ?? []) as LineaOrden[]
}

/** En borrador lo calcula la base al momento; después es el que quedó al emitir. */
export async function leerImpuestos(orden: Pick<Orden, 'id' | 'estado'>): Promise<Impuesto[]> {
  if (orden.estado === 'borrador') {
    const { data, error } = await supabase.rpc('compras_orden_desglose', { p_id: orden.id })
    if (error) throw error
    return (data ?? []) as Impuesto[]
  }
  const { data, error } = await supabase
    .from('compras_ordenes_impuestos')
    .select('impuesto, impuesto_nombre, porcentaje, base, valor, moneda:base_moneda')
    .eq('orden_id', orden.id)
    .order('impuesto')
    .order('porcentaje')
  if (error) throw error
  return (data ?? []) as Impuesto[]
}

export async function leerPendiente(orden: string): Promise<Pendiente[]> {
  const { data, error } = await supabase.rpc('compras_pendiente', { p_orden: orden })
  if (error) throw error
  return (data ?? []) as Pendiente[]
}

export async function leerUmbralVigente(): Promise<number | null> {
  const { data, error } = await supabase.from('instalacion').select('ajustes').eq('id', 1).maybeSingle()
  if (error) throw error
  const ajustes = (data as { ajustes?: { compras?: { umbral_aprobacion?: unknown } } } | null)?.ajustes
  return leerUmbral(ajustes?.compras?.umbral_aprobacion)
}

type Ajustes = Record<string, unknown> & { compras?: Record<string, unknown> }
export type AjusteUmbral = { umbral: number | null; ajustes: Ajustes; updated_at: string }

/** El umbral con los ajustes y la marca que hacen falta para guardarlo. */
export async function leerAjusteUmbral(): Promise<AjusteUmbral> {
  const { data, error } = await supabase.from('instalacion').select('ajustes, updated_at').eq('id', 1).single()
  if (error) throw error
  const fila = data as { ajustes: Ajustes | null; updated_at: string }
  const ajustes = fila.ajustes ?? {}
  return { umbral: leerUmbral(ajustes.compras?.umbral_aprobacion), ajustes, updated_at: fila.updated_at }
}

/** Con la marca updated_at leída: si la instalación cambió, es un conflicto (BL-09). */
export async function guardarUmbral(leido: AjusteUmbral, umbral: number | null): Promise<void> {
  const { data, error } = await supabase
    .from('instalacion')
    .update({ ajustes: { ...leido.ajustes, compras: { ...leido.ajustes.compras, umbral_aprobacion: umbral } } })
    .eq('id', 1)
    .eq('updated_at', leido.updated_at)
    .select('id')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
  void logAction('compras.ajustes', umbral === null ? 'Quitó el umbral de aprobación' : 'Cambió el umbral de aprobación', 'instalacion', '1')
}

export type DatosOrden = {
  fecha: string
  fecha_entrega: string | null
  tercero_id: string
  condicion_pago_dias: number | null
  referencia: string | null
  notas: string | null
}

export async function crearOrden(idAlta: string, datos: DatosOrden): Promise<Orden> {
  const { data, error } = await supabase.from('compras_ordenes').insert({ ...datos, id: idAlta }).select('*')
  return error ? filaYaCreada<Orden>(error, 'compras_ordenes', idAlta, datos) : filaInsertada(data as Orden[] | null)
}

/** Con la marca updated_at leída: si otra persona guardó antes, es un conflicto (BL-09). */
export async function editarOrden(o: Orden, cambios: DatosOrden): Promise<Orden> {
  const { data, error } = await supabase.from('compras_ordenes').update(cambios).eq('id', o.id).eq('updated_at', o.updated_at).select('*')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
  return data[0] as Orden
}

export async function borrarOrden(id: string): Promise<void> {
  const { data, error } = await supabase.from('compras_ordenes').delete().eq('id', id).eq('estado', 'borrador').select('id')
  if (error) throw error
  afectadas(data)
}

export type AccionOrden = 'emitir' | 'aprobar' | 'devolver' | 'anular' | 'cerrar'

/** Devuelve el número de la orden. */
export async function cambiarOrden(id: string, accion: AccionOrden, version: string, motivo: string | null = null): Promise<string> {
  const { data, error } = await supabase.rpc('compras_orden_cambiar', { p_id: id, p_accion: accion, p_version: version, p_motivo: motivo })
  if (error) throw error
  return String(data ?? '')
}

// ---------- Líneas de la orden ----------

export type DatosLineaOrden = {
  unidad: string
  cantidad: string
  precio_unitario: string | null
  impuesto: string | null
  notas: string | null
}

export async function crearLineaOrden(idAlta: string, datos: DatosLineaOrden & { orden_id: string; orden: number; producto_id: string }): Promise<void> {
  const { data, error } = await supabase.from('compras_ordenes_lineas').insert({ ...datos, id: idAlta }).select('id')
  if (!error) {
    filaInsertada(data)
    return
  }
  const equivalencias: Equivalencias = {
    cantidad: mismoNumero,
    precio_unitario: mismoNumero,
    // Sin clase, la base pone la del producto
    impuesto: (enviado, guardado) => enviado === null || enviado === guardado,
  }
  await filaYaCreada(error, 'compras_ordenes_lineas', idAlta, datos, equivalencias)
}

export async function editarLineaOrden(l: LineaOrden, cambios: DatosLineaOrden): Promise<void> {
  const { data, error } = await supabase.from('compras_ordenes_lineas').update(cambios).eq('id', l.id).eq('updated_at', l.updated_at).select('id')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
}

export async function borrarLineaOrden(id: string): Promise<void> {
  const { data, error } = await supabase.from('compras_ordenes_lineas').delete().eq('id', id).select('id')
  if (error) throw error
  afectadas(data)
}

// ---------- Productos y proveedores ----------

/** select('*'): la columna seguimiento solo existe con Existencias. */
export async function leerProductos(ids: string[]): Promise<ProductoDeLinea[]> {
  const salida: ProductoDeLinea[] = []
  for (const grupo of trozos([...new Set(ids)])) {
    const { data, error } = await supabase.from('productos').select('*').in('id', grupo)
    if (error) throw error
    salida.push(...((data ?? []) as ProductoDeLinea[]))
  }
  return salida
}

/** Los terceros que coinciden, con los proveedores primero. */
export async function buscarProveedores(q: string): Promise<Proveedor[]> {
  const { data, error } = await supabase.rpc('terceros_buscar', { p_q: q.trim() || null, p_preferir: 'proveedor', p_limite: 8 })
  if (error) throw error
  return ((data ?? []) as { fila: Proveedor }[]).map((x) => x.fila)
}

/** Para el filtro de la lista: quienes ya tienen el rol (tope de la función: 200). */
export async function listarProveedores(): Promise<{ id: string; nombre: string }[]> {
  const { data, error } = await supabase.rpc('terceros_buscar', { p_rol: 'proveedor', p_archivados: true, p_limite: 200 })
  if (error) throw error
  return ((data ?? []) as { fila: Proveedor }[]).map((x) => ({ id: x.fila.id, nombre: x.fila.nombre }))
}

export async function leerRolProveedor(tercero: string): Promise<{ condicion_pago_dias: number | null; moneda: string | null } | null> {
  const { data, error } = await supabase
    .from('terceros_roles')
    .select('condicion_pago_dias, moneda')
    .eq('tercero_id', tercero)
    .eq('rol', 'proveedor')
    .maybeSingle()
  if (error) throw error
  return data as { condicion_pago_dias: number | null; moneda: string | null } | null
}

// ---------- Recepciones ----------

export async function listarRecepciones(f: FiltrosRecepciones, desde: number, limite: number): Promise<{ filas: RecepcionDeLista[]; total: number }> {
  let c = supabase.from('compras_recepciones').select('*, compras_ordenes(numero, tercero_nombre)', { count: 'exact' })
  if (f.estado) c = c.eq('estado', f.estado)
  if (f.desde) c = c.gte('fecha', f.desde)
  if (f.hasta) c = c.lte('fecha', f.hasta)
  if (f.q.trim()) c = c.or(filtroNumeroOReferencia(f.q))
  const { data, error, count } = await c
    .order('fecha', { ascending: false })
    .order('created_at', { ascending: false })
    .order('id')
    .range(desde, desde + limite - 1)
  if (error) throw error
  type Fila = Recepcion & { compras_ordenes: { numero: string | null; tercero_nombre: string } | null }
  const filas = ((data ?? []) as unknown as Fila[]).map(({ compras_ordenes, ...r }) => ({
    ...r,
    orden_numero: compras_ordenes?.numero ?? null,
    tercero_nombre: compras_ordenes?.tercero_nombre ?? '',
  }))
  return { filas, total: count ?? filas.length }
}

export async function recepcionesDeOrden(orden: string): Promise<Recepcion[]> {
  const { data, error } = await supabase.from('compras_recepciones').select('*').eq('orden_id', orden).order('fecha').order('created_at')
  if (error) throw error
  return (data ?? []) as Recepcion[]
}

export async function leerRecepcion(id: string): Promise<Recepcion> {
  const { data, error } = await supabase.from('compras_recepciones').select('*').eq('id', id).single()
  if (error) throw error
  return data as Recepcion
}

export async function leerLineasRecepcion(recepcion: string): Promise<LineaRecepcion[]> {
  const { data, error } = await supabase.from('compras_recepciones_lineas').select('*').eq('recepcion_id', recepcion).order('orden').order('id')
  if (error) throw error
  return (data ?? []) as LineaRecepcion[]
}

export type NuevaLineaRecepcion = {
  id: string
  recepcion_id: string
  orden_linea_id: string
  orden: number
  unidad: string
  cantidad: string
  lote_codigo?: string | null
  lote_vencimiento?: string | null
}

/**
 * Un solo insert: entran todas o ninguna. Los ids los pone el formulario: si
 * un reintento choca con la llave primaria, entran solo las que faltaban.
 */
export async function crearLineasRecepcion(filas: NuevaLineaRecepcion[]): Promise<void> {
  if (filas.length === 0) return
  const { data, error } = await supabase.from('compras_recepciones_lineas').insert(filas).select('id')
  if (!error) {
    afectadas(data)
    return
  }
  if (!esLlaveRepetida(error, 'compras_recepciones_lineas')) throw error
  const hechas = new Set<string>()
  for (const grupo of trozos(filas.map((f) => f.id))) {
    const r = await supabase.from('compras_recepciones_lineas').select('id').in('id', grupo)
    if (r.error) throw r.error
    for (const x of (r.data ?? []) as { id: string }[]) hechas.add(x.id)
  }
  const faltan = filas.filter((f) => !hechas.has(f.id))
  // Sin ninguna a la vista, el choque no es un reintento propio
  if (faltan.length === filas.length) throw error
  await crearLineasRecepcion(faltan)
}

/** Una línea suelta: un reintento con otros datos no se da por guardado. */
export async function crearLineaRecepcion(fila: NuevaLineaRecepcion): Promise<void> {
  const { id, ...datos } = fila
  const { data, error } = await supabase.from('compras_recepciones_lineas').insert(fila).select('id')
  if (!error) {
    filaInsertada(data)
    return
  }
  await filaYaCreada(error, 'compras_recepciones_lineas', id, datos, { cantidad: mismoNumero })
}

export async function crearRecepcion(idAlta: string, orden: string, fecha: string): Promise<Recepcion> {
  const datos = { orden_id: orden, fecha }
  const { data, error } = await supabase.from('compras_recepciones').insert({ ...datos, id: idAlta }).select('*')
  return error ? filaYaCreada<Recepcion>(error, 'compras_recepciones', idAlta, datos) : filaInsertada(data as Recepcion[] | null)
}

export type DatosRecepcion = { fecha: string; referencia: string | null; notas: string | null; bodega_id?: string | null }

export async function editarRecepcion(r: Recepcion, cambios: DatosRecepcion): Promise<Recepcion> {
  const { data, error } = await supabase.from('compras_recepciones').update(cambios).eq('id', r.id).eq('updated_at', r.updated_at).select('*')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
  return data[0] as Recepcion
}

export async function borrarRecepcion(id: string): Promise<void> {
  const { data, error } = await supabase.from('compras_recepciones').delete().eq('id', id).eq('estado', 'borrador').select('id')
  if (error) throw error
  afectadas(data)
}

export type CambiosLineaRecepcion = { unidad: string; cantidad: string; lote_codigo: string | null; lote_vencimiento: string | null }

export async function editarLineaRecepcion(l: LineaRecepcion, cambios: CambiosLineaRecepcion): Promise<void> {
  const { data, error } = await supabase
    .from('compras_recepciones_lineas')
    .update(cambios)
    .eq('id', l.id)
    .eq('updated_at', l.updated_at)
    .select('id')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
}

export async function borrarLineaRecepcion(id: string): Promise<void> {
  const { data, error } = await supabase.from('compras_recepciones_lineas').delete().eq('id', id).select('id')
  if (error) throw error
  afectadas(data)
}

export async function cambiarRecepcion(id: string, accion: 'publicar' | 'anular', motivo: string | null = null): Promise<string> {
  const { data, error } = await supabase.rpc('compras_recepcion_cambiar', { p_id: id, p_accion: accion, p_motivo: motivo })
  if (error) throw error
  return String(data ?? '')
}
