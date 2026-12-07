import { filaInsertada, filaYaCreada } from '../../../lib/altas'
import { supabase } from '../../../lib/supabase'
import { Conflicto, SinFilas } from './errores'
import { aParametrosExportar, aParametrosRpc, type FiltrosTerceros } from './filtros'
import { leerRespuesta, type FilaResultado, type FilaRpc } from './importador'
import { equivalencias, type DatosContacto, type DatosTercero } from './validacion'
import type { Cambio, Contacto, NombreRol, Rol, Tercero, TerceroConRoles, TerceroExportado } from './tipos'

// Acceso a Supabase del módulo Terceros (25-terceros.sql). Cada escritura
// pide .select() y falla si no tocó filas: la RLS no da error, devuelve cero
// filas. La base hace cumplir permisos y reglas; aquí solo se traduce.

export { traducirError, restriccionDe, Conflicto, SinFilas } from './errores'

function afectadas<T>(rows: T[] | null): T[] {
  if (!rows || rows.length === 0) throw new SinFilas()
  return rows
}

// ---------- Terceros ----------

export type PaginaTerceros = { filas: TerceroConRoles[]; total: number }

export async function buscarTerceros(f: FiltrosTerceros, desde = 0, limite = 50): Promise<PaginaTerceros> {
  const { data, error } = await supabase.rpc('terceros_buscar', aParametrosRpc(f, desde, limite))
  if (error) throw error
  const filas = (data ?? []) as { fila: Tercero; roles: NombreRol[]; total: number }[]
  return { filas: filas.map((x) => ({ ...x.fila, roles: x.roles ?? [] })), total: Number(filas[0]?.total ?? 0) }
}

export type Conteos = { total: number; clientes: number; proveedores: number; sinRol: number }

/** Contadores del Resumen sobre todo el directorio, con o sin archivados. */
export async function contarTerceros(archivados: boolean): Promise<Conteos> {
  const conteo = { count: 'exact', head: true } as const
  let total = supabase.from('terceros').select('id', conteo)
  let sinRol = supabase.from('terceros').select('id, terceros_roles(rol)', conteo).is('terceros_roles', null)
  const porRol = (rol: NombreRol) => {
    const q = supabase.from('terceros_roles').select('tercero_id, terceros!inner(archivado_en)', conteo).eq('rol', rol)
    return archivados ? q : q.is('terceros.archivado_en', null)
  }
  if (!archivados) {
    total = total.is('archivado_en', null)
    sinRol = sinRol.is('archivado_en', null)
  }
  const r = await Promise.all([total, porRol('cliente'), porRol('proveedor'), sinRol])
  for (const x of r) if (x.error) throw x.error
  const [t, c, p, s] = r.map((x) => x.count ?? 0)
  return { total: t, clientes: c, proveedores: p, sinRol: s }
}

export async function leerTercero(id: string): Promise<Tercero> {
  const { data, error } = await supabase.from('terceros').select('*').eq('id', id).single()
  if (error) throw error
  return data as Tercero
}

/** Los terceros con ese número, de cualquier tipo (aviso de la decisión 9.4 y duplicado). */
export async function tercerosConNumero(numero: string): Promise<Pick<Tercero, 'id' | 'nombre' | 'tipo_documento' | 'archivado_en'>[]> {
  const { data, error } = await supabase.from('terceros').select('id, nombre, tipo_documento, archivado_en').eq('numero_documento', numero).limit(20)
  if (error) throw error
  return data ?? []
}

export async function crearTercero(idAlta: string, datos: DatosTercero, paisInstalacion: string): Promise<Tercero> {
  const { data, error } = await supabase.from('terceros').insert({ ...datos, id: idAlta }).select('*')
  return error
    ? await filaYaCreada<Tercero>(error, 'terceros', idAlta, datos, equivalencias(datos, paisInstalacion))
    : filaInsertada(data as Tercero[] | null)
}

/** Con la marca updated_at leída: si otra persona guardó antes, es un conflicto. */
export async function editarTercero(t: Tercero, cambios: Partial<DatosTercero>): Promise<Tercero> {
  if (Object.keys(cambios).length === 0) return t
  const { data, error } = await supabase.from('terceros').update(cambios).eq('id', t.id).eq('updated_at', t.updated_at).select('*')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
  return data[0] as Tercero
}

export async function archivarTercero(id: string, archivar: boolean): Promise<void> {
  const { data, error } = await supabase
    .from('terceros')
    .update({ archivado_en: archivar ? new Date().toISOString() : null })
    .eq('id', id)
    .select('id')
  if (error) throw error
  afectadas(data)
}

export async function borrarTercero(id: string): Promise<void> {
  const { data, error } = await supabase.from('terceros').delete().eq('id', id).select('id')
  if (error) throw error
  afectadas(data)
}

// ---------- Roles ----------

export async function leerRoles(terceroId: string): Promise<Rol[]> {
  const { data, error } = await supabase.from('terceros_roles').select('tercero_id, rol, condicion_pago_dias, moneda, updated_at').eq('tercero_id', terceroId).order('rol')
  if (error) throw error
  return (data ?? []) as Rol[]
}

export type DatosRol = Pick<Rol, 'condicion_pago_dias' | 'moneda'>

export async function crearRol(terceroId: string, rol: NombreRol, datos: DatosRol): Promise<void> {
  const { data, error } = await supabase.from('terceros_roles').insert({ tercero_id: terceroId, rol, ...datos }).select('rol')
  if (error) throw error
  afectadas(data)
}

export async function editarRol(r: Rol, datos: DatosRol): Promise<void> {
  const { data, error } = await supabase
    .from('terceros_roles')
    .update(datos)
    .eq('tercero_id', r.tercero_id)
    .eq('rol', r.rol)
    .eq('updated_at', r.updated_at)
    .select('rol')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
}

export async function quitarRol(terceroId: string, rol: NombreRol): Promise<void> {
  const { data, error } = await supabase.from('terceros_roles').delete().eq('tercero_id', terceroId).eq('rol', rol).select('rol')
  if (error) throw error
  afectadas(data)
}

// ---------- Contactos ----------

export async function leerContactos(terceroId: string): Promise<Contacto[]> {
  const { data, error } = await supabase
    .from('terceros_contactos')
    .select('id, tercero_id, nombre, cargo, email, telefono, notas, updated_at')
    .eq('tercero_id', terceroId)
    .order('nombre')
    .order('id')
  if (error) throw error
  return (data ?? []) as Contacto[]
}

export async function crearContacto(idAlta: string, terceroId: string, datos: DatosContacto): Promise<void> {
  const fila = { ...datos, tercero_id: terceroId }
  const { data, error } = await supabase.from('terceros_contactos').insert({ ...fila, id: idAlta }).select('id')
  if (error) await filaYaCreada(error, 'terceros_contactos', idAlta, fila)
  else filaInsertada(data)
}

export async function editarContacto(c: Contacto, datos: DatosContacto): Promise<void> {
  const { data, error } = await supabase.from('terceros_contactos').update(datos).eq('id', c.id).eq('updated_at', c.updated_at).select('id')
  if (error) throw error
  if (!data || data.length === 0) throw new Conflicto()
}

export async function borrarContacto(id: string): Promise<void> {
  const { data, error } = await supabase.from('terceros_contactos').delete().eq('id', id).select('id')
  if (error) throw error
  afectadas(data)
}

// ---------- Historial ----------

/** Los `limite` cambios más recientes y si quedan más. */
export async function leerHistorial(terceroId: string, limite = 200): Promise<{ lista: Cambio[]; hayMas: boolean }> {
  const { data, error } = await supabase
    .from('terceros_cambios')
    .select('id, entidad, entidad_id, operacion, campos, antes, despues, autor_id, created_at')
    .eq('tercero_id', terceroId)
    .order('created_at', { ascending: false })
    .order('id', { ascending: false })
    .limit(limite + 1)
  if (error) throw error
  const filas = (data ?? []) as Cambio[]
  return { lista: filas.slice(0, limite), hayMas: filas.length > limite }
}

// ---------- Importación y exportación ----------

/** Un lote en terceros_importar; con simular, la base deshace todo. */
export async function importarLote(filas: FilaRpc[], simular: boolean): Promise<FilaResultado[]> {
  const { data, error } = await supabase.rpc('terceros_importar', { p_filas: filas, p_simular: simular })
  if (error) throw error
  return leerRespuesta(data)
}

/** Una sola llamada: la base exige el permiso, pone el tope y deja la auditoría. */
export async function tercerosParaExportar(f: FiltrosTerceros): Promise<TerceroExportado[]> {
  const { data, error } = await supabase.rpc('terceros_exportar', aParametrosExportar(f))
  if (error) throw error
  return (data as { filas: TerceroExportado[] }).filas
}
