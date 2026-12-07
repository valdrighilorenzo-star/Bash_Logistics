import { filaInsertada, filaYaCreada } from '../../../lib/altas'
import { logAction } from '../../../lib/audit'
import { supabase } from '../../../lib/supabase'
import { buscarProductos } from '../../productos/lib/datos'
import { FILTROS_VACIOS } from '../../productos/lib/filtros'
import { Conflicto, SinFilas } from './errores'
import { PAGINA_EXPORTAR, todosLosSaldos } from './exportador'
import { filtroNumeroOReferencia, parametrosKardex, parametrosSaldos, type FiltrosDocumentos, type FiltrosKardex, type ParametrosSaldos } from './filtros'
import { leerRespuesta, type FilaResultado, type FilaRpc } from './importador'
import type {
  Bodega,
  CostoLinea,
  Documento,
  DocumentoDeLista,
  Linea,
  Movimiento,
  Nivel,
  Numero,
  ProductoBasico,
  Saldo,
  Seguimiento,
  TipoDocumento,
} from './tipos'

// Acceso a Supabase del módulo Existencias (24-inventario.sql). Cada escritura
// pide .select() y falla si no tocó filas: la RLS no da error, devuelve cero
// filas. La base hace cumplir permisos y reglas; aquí solo se traduce.

export { traducirError, campoDeCabecera, codigosSenalados, esConflicto, Conflicto, SinFilas } from './errores'

function afectadas<T>(rows: T[] | null): T[] {
  if (!rows || rows.length === 0) throw new SinFilas()
  return rows
}

// La API corta en silencio en max_rows (1000 en Supabase)
async function porPaginas<T>(leer: (desde: number, hasta: number) => PromiseLike<{ data: unknown; error: unknown }>): Promise<T[]> {
  const salida: T[] = []
  for (let desde = 0; ; desde += 1000) {
    const { data, error } = await leer(desde, desde + 999)
    if (error) throw error
    const filas = (data ?? []) as T[]
    salida.push(...filas)
    if (filas.length < 1000) return salida
  }
}

// Los filtros «in» van en la URL: de 100 en 100
const trozos = <T>(lista: T[]): T[][] => Array.from({ length: Math.ceil(lista.length / 100) }, (_, i) => lista.slice(i * 100, (i + 1) * 100))

// ---------- Bodegas ----------

const COLUMNAS_BODEGA = 'id, codigo, nombre, tipo, sistema, archivado_en'

/** Solo las bodegas propias; las ubicaciones virtuales no se listan. */
export async function leerBodegas(): Promise<Bodega[]> {
  const { data, error } = await supabase.from('inventario_bodegas').select(COLUMNAS_BODEGA).eq('tipo', 'interna').order('nombre')
  if (error) throw error
  return (data ?? []) as Bodega[]
}

export async function crearBodega(idAlta: string, datos: { codigo: string; nombre: string }): Promise<void> {
  const { data, error } = await supabase.from('inventario_bodegas').insert({ ...datos, id: idAlta }).select(COLUMNAS_BODEGA)
  if (error) await filaYaCreada(error, 'inventario_bodegas', idAlta, datos)
  else filaInsertada(data as Bodega[] | null)
}

export async function renombrarBodega(id: string, nombre: string): Promise<void> {
  const { data, error } = await supabase.from('inventario_bodegas').update({ nombre }).eq('id', id).select('id')
  if (error) throw error
  afectadas(data)
}

export async function archivarBodega(id: string, archivar: boolean): Promise<void> {
  const { data, error } = await supabase
    .from('inventario_bodegas')
    .update({ archivado_en: archivar ? new Date().toISOString() : null })
    .eq('id', id)
    .select('id')
  if (error) throw error
  afectadas(data)
}

/** Cuántos productos tienen saldo distinto de cero en cada bodega. */
export async function productosPorBodega(): Promise<Map<string, number>> {
  const filas = await porPaginas<{ bodega_id: string; producto_id: string }>((desde, hasta) =>
    supabase.from('inventario_saldos').select('bodega_id, producto_id').neq('cantidad', 0).order('id').range(desde, hasta),
  )
  const por = new Map<string, Set<string>>()
  for (const f of filas) por.set(f.bodega_id, (por.get(f.bodega_id) ?? new Set()).add(f.producto_id))
  return new Map([...por].map(([k, v]) => [k, v.size]))
}

// ---------- Saldos, kardex y costos ----------

export async function buscarSaldos(parametros: ParametrosSaldos): Promise<Saldo[]> {
  const { data, error } = await supabase.rpc('inventario_saldos_buscar', parametros)
  if (error) throw error
  return (data ?? []) as Saldo[]
}

/** Saldos de un producto en una bodega, lote a lote (todos: las series pueden ser muchas). */
export const saldosPorLote = (producto: string, bodega: string) =>
  todosLosSaldos((desde) => buscarSaldos(parametrosSaldos({ bodega, porLote: true }, desde, PAGINA_EXPORTAR, producto)))

export async function leerKardex(producto: string, f: FiltrosKardex, limite: number, despues: number | null): Promise<Movimiento[]> {
  const { data, error } = await supabase.rpc('inventario_kardex', parametrosKardex(producto, f, limite, despues))
  if (error) throw error
  return (data ?? []) as Movimiento[]
}

export type CostoProducto = {
  valor: Numero
  valor_moneda: string
  costo_promedio: Numero | null
  costo_promedio_moneda: string | null
}

/** null sin ver_costos (la RLS no da filas) o si el producto no se ha movido. */
export async function leerCostoProducto(producto: string): Promise<CostoProducto | null> {
  const { data, error } = await supabase
    .from('inventario_costos')
    .select('valor, valor_moneda, costo_promedio, costo_promedio_moneda')
    .eq('producto_id', producto)
    .maybeSingle()
  if (error) throw error
  return data as CostoProducto | null
}

// ---------- Productos ----------

const COLUMNAS_PRODUCTO = 'id, codigo, nombre, unidad_base, seguimiento'

export async function leerProductoBasico(id: string): Promise<ProductoBasico> {
  const { data, error } = await supabase.from('productos').select(COLUMNAS_PRODUCTO).eq('id', id).single()
  if (error) throw error
  return data as ProductoBasico
}

export async function leerProductosBasicos(ids: string[]): Promise<ProductoBasico[]> {
  const salida: ProductoBasico[] = []
  for (const grupo of trozos([...new Set(ids)])) {
    const { data, error } = await supabase.from('productos').select(COLUMNAS_PRODUCTO).in('id', grupo)
    if (error) throw error
    salida.push(...((data ?? []) as ProductoBasico[]))
  }
  return salida
}

/** Bienes activos que coinciden con lo escrito (productos_buscar). */
export async function buscarBienes(q: string): Promise<ProductoBasico[]> {
  const { filas } = await buscarProductos({ ...FILTROS_VACIOS, q, tipo: 'bien' }, 0, 8)
  return filas.map((p) => ({
    id: p.id,
    codigo: p.codigo,
    nombre: p.nombre,
    unidad_base: p.unidad_base,
    seguimiento: (p as { seguimiento?: Seguimiento }).seguimiento ?? 'ninguno',
  }))
}

// ---------- Documentos ----------

export async function listarDocumentos(f: FiltrosDocumentos, desde: number, limite: number): Promise<{ filas: DocumentoDeLista[]; total: number }> {
  let c = supabase.from('inventario_documentos').select('*, inventario_lineas(count)', { count: 'exact' })
  if (f.tipo) c = c.eq('tipo', f.tipo)
  if (f.estado) c = c.eq('estado', f.estado)
  if (f.bodega) c = c.or(`bodega_id.eq.${f.bodega},bodega_destino_id.eq.${f.bodega}`)
  if (f.desde) c = c.gte('fecha', f.desde)
  if (f.hasta) c = c.lte('fecha', f.hasta)
  if (f.q.trim()) c = c.or(filtroNumeroOReferencia(f.q))
  const { data, error, count } = await c
    .order('fecha', { ascending: false })
    .order('created_at', { ascending: false })
    .order('id')
    .range(desde, desde + limite - 1)
  if (error) throw error
  const filas = ((data ?? []) as (Documento & { inventario_lineas: { count: number }[] })[]).map(({ inventario_lineas, ...d }) => ({
    ...d,
    lineas: inventario_lineas?.[0]?.count ?? 0,
  }))
  return { filas, total: count ?? filas.length }
}

export async function leerDocumento(id: string): Promise<Documento> {
  const { data, error } = await supabase.from('inventario_documentos').select('*').eq('id', id).single()
  if (error) throw error
  return data as Documento
}

export type DatosDocumento = {
  fecha: string
  bodega_id: string
  bodega_destino_id: string | null
  referencia: string | null
  notas: string | null
}

export async function crearDocumento(
  idAlta: string,
  datos: DatosDocumento & { tipo: TipoDocumento; creado_via?: 'importacion' },
): Promise<Documento> {
  const { data, error } = await supabase.from('inventario_documentos').insert({ ...datos, id: idAlta }).select('*')
  return error ? filaYaCreada<Documento>(error, 'inventario_documentos', idAlta, datos) : filaInsertada(data as Documento[] | null)
}

/** Con la marca updated_at leída: si otra persona guardó antes, es un conflicto (BL-09). */
export async function editarDocumento(d: Documento, cambios: DatosDocumento): Promise<Documento> {
  const { data, error } = await supabase.from('inventario_documentos').update(cambios).eq('id', d.id).eq('updated_at', d.updated_at).select('*')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
  return data[0] as Documento
}

export async function borrarDocumento(id: string): Promise<void> {
  const { data, error } = await supabase.from('inventario_documentos').delete().eq('id', id).eq('estado', 'borrador').select('id')
  if (error) throw error
  afectadas(data)
}

export async function publicarDocumento(id: string): Promise<string> {
  const { data, error } = await supabase.rpc('inventario_publicar', { p_id: id })
  if (error) throw error
  return String(data ?? '')
}

export async function anularDocumento(id: string, motivo: string): Promise<void> {
  const { error } = await supabase.rpc('inventario_anular', { p_id: id, p_motivo: motivo })
  if (error) throw error
}

// ---------- Líneas ----------

export function leerLineas(documento: string): Promise<Linea[]> {
  return porPaginas<Linea>((desde, hasta) =>
    supabase.from('inventario_lineas').select('*').eq('documento_id', documento).order('orden').order('id').range(desde, hasta),
  )
}

/** Sin ver_costos la RLS no entrega ninguna fila. */
export async function leerCostosLineas(lineas: string[]): Promise<CostoLinea[]> {
  const salida: CostoLinea[] = []
  for (const grupo of trozos(lineas)) {
    const { data, error } = await supabase
      .from('inventario_lineas_costos')
      .select('linea_id, costo_unitario, costo_unitario_moneda, producto_id, unidad')
      .in('linea_id', grupo)
    if (error) throw error
    salida.push(...((data ?? []) as CostoLinea[]))
  }
  return salida
}

export type NuevaLinea = {
  documento_id: string
  orden: number
  producto_id: string
  unidad: string
  cantidad: string
  lote_codigo: string | null
  lote_vencimiento: string | null
  contada: boolean
}

/** Un solo insert: entran todas o ninguna. */
export async function crearLineas(filas: NuevaLinea[]): Promise<Linea[]> {
  const { data, error } = await supabase.from('inventario_lineas').insert(filas).select('*')
  if (error) throw error
  return afectadas(data as Linea[] | null)
}

export type CambiosLinea = Partial<Omit<NuevaLinea, 'documento_id'>>

export async function editarLinea(l: Linea, cambios: CambiosLinea): Promise<Linea> {
  const { data, error } = await supabase.from('inventario_lineas').update(cambios).eq('id', l.id).eq('updated_at', l.updated_at).select('*')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
  return data[0] as Linea
}

export async function borrarLinea(id: string): Promise<void> {
  const { data, error } = await supabase.from('inventario_lineas').delete().eq('id', id).select('id')
  if (error) throw error
  afectadas(data)
}

/**
 * Costo por unidad de la línea. La moneda y la huella (producto y unidad) las
 * pone la base, también al volver a escribir el mismo valor.
 */
export async function guardarCostos(lineas: string[], costo: string | null, existe: boolean): Promise<void> {
  const tabla = () => supabase.from('inventario_lineas_costos')
  const consulta =
    costo === null
      ? existe
        ? tabla().delete().in('linea_id', lineas)
        : null
      : existe
        ? tabla().update({ costo_unitario: costo }).in('linea_id', lineas)
        : tabla().insert(lineas.map((linea_id) => ({ linea_id, costo_unitario: costo })))
  if (!consulta) return
  const { data, error } = await consulta.select('linea_id')
  if (error) throw error
  afectadas(data)
}

/** Vuelve a leer el saldo del sistema en todas las líneas del conteo. */
export async function actualizarSaldosConteo(documento: string): Promise<void> {
  const { data, error } = await supabase.from('inventario_lineas').update({ cantidad_sistema: null }).eq('documento_id', documento).select('id')
  if (error) throw error
  afectadas(data)
}

// ---------- Lotes y niveles ----------

export async function editarVencimiento(lote: string, vencimiento: string | null): Promise<void> {
  const { data, error } = await supabase.from('inventario_lotes').update({ vencimiento }).eq('id', lote).select('id')
  if (error) throw error
  afectadas(data)
}

export async function leerNiveles(producto: string): Promise<Nivel[]> {
  const { data, error } = await supabase.from('inventario_niveles').select('producto_id, bodega_id, minimo, maximo').eq('producto_id', producto)
  if (error) throw error
  return (data ?? []) as Nivel[]
}

/** Sin mínimo ni máximo, el nivel se quita. */
export async function guardarNivel(
  existe: boolean,
  n: { producto_id: string; bodega_id: string; minimo: string | null; maximo: string | null },
): Promise<void> {
  const tabla = () => supabase.from('inventario_niveles')
  const vacio = n.minimo === null && n.maximo === null
  if (vacio && !existe) return
  const consulta = vacio
    ? tabla().delete().eq('producto_id', n.producto_id).eq('bodega_id', n.bodega_id)
    : existe
      ? tabla().update({ minimo: n.minimo, maximo: n.maximo }).eq('producto_id', n.producto_id).eq('bodega_id', n.bodega_id)
      : tabla().insert(n)
  const { data, error } = await consulta.select('bodega_id')
  if (error) throw error
  afectadas(data)
}

// ---------- Importación ----------

/** Un documento de inventario_importar_conteo; con simular, la base deshace todo. */
export async function importarConteo(documento: string, filas: FilaRpc[], simular: boolean): Promise<FilaResultado[]> {
  const { data, error } = await supabase.rpc('inventario_importar_conteo', { p_documento: documento, p_filas: filas, p_simular: simular })
  if (error) throw error
  return leerRespuesta(data)
}

// ---------- Ajustes de la instalación ----------

type Ajustes = Record<string, unknown> & { inventario?: Record<string, unknown> }

async function leerAjustes(): Promise<Ajustes> {
  const { data, error } = await supabase.from('instalacion').select('ajustes').eq('id', 1).maybeSingle()
  if (error) throw error
  return ((data as { ajustes?: Ajustes } | null)?.ajustes ?? {}) as Ajustes
}

/** Como la base: solo el booleano true permite negativas. */
export async function leerNegativas(): Promise<boolean> {
  return (await leerAjustes()).inventario?.negativas === true
}

export async function guardarNegativas(negativas: boolean): Promise<void> {
  const actual = await leerAjustes()
  const { data, error } = await supabase
    .from('instalacion')
    .update({ ajustes: { ...actual, inventario: { ...actual.inventario, negativas } } })
    .eq('id', 1)
    .select('id')
  if (error) throw error
  afectadas(data)
  void logAction('inventario.ajustes', negativas ? 'Permitió existencias negativas' : 'Prohibió existencias negativas', 'instalacion', '1')
}
