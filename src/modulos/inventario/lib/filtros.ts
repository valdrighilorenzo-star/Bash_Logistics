// Filtros de las listas de Existencias, en la URL, y parámetros de
// inventario_saldos_buscar e inventario_kardex. '' y false son los neutros.

import { sumarDiasCivil } from '../../../lib/fechas'
import { esUuid } from '../../productos/lib/filtros'
import { ordenarLotes } from './lotes'
import { ESTADOS_DOCUMENTO, TIPOS_DOCUMENTO, type EstadoDocumento, type Saldo, type TipoDocumento } from './tipos'

const RE_FECHA = /^\d{4}-\d{2}-\d{2}$/
const uuid = (v: string | null) => (v && esUuid(v) ? v : '')
const fecha = (v: string | null) => (v && RE_FECHA.test(v) ? v : '')
const deLista = <T extends string>(v: string | null, lista: readonly T[]): T | '' => lista.find((x) => x === v) ?? ''

// Solo los filtros no neutros, para que la URL quede corta
export function aParametros(f: object): URLSearchParams {
  const p = new URLSearchParams()
  for (const [k, v] of Object.entries(f)) {
    if (v === true) p.set(k, '1')
    else if (typeof v === 'string' && v.trim()) p.set(k, v.trim())
  }
  return p
}

export const filtrosActivos = (f: object): number => [...aParametros(f).keys()].length

const pagina = (limite: number, defecto: number) => (Number.isFinite(limite) ? Math.min(200, Math.max(1, Math.trunc(limite))) : defecto)

// ---------- Saldos ----------

export type FiltrosSaldos = { q: string; bodega: string; categoria: string; porLote: boolean; nivel: '' | 'bajo' | 'sobre'; conCero: boolean }

export const SALDOS_VACIOS: FiltrosSaldos = { q: '', bodega: '', categoria: '', porLote: false, nivel: '', conCero: false }

export function saldosDesde(p: URLSearchParams): FiltrosSaldos {
  return {
    q: p.get('q') ?? '',
    bodega: uuid(p.get('bodega')),
    categoria: uuid(p.get('categoria')),
    porLote: p.get('porLote') === '1',
    nivel: deLista(p.get('nivel'), ['bajo', 'sobre'] as const),
    conCero: p.get('conCero') === '1',
  }
}

export type ParametrosSaldos = {
  p_q: string | null
  p_bodega: string | null
  p_categoria: string | null
  p_por_lote: boolean
  p_nivel: string | null
  p_con_cero: boolean
  p_producto: string | null
  p_limite: number
  p_desde: number
}

export function parametrosSaldos(f: Partial<FiltrosSaldos>, desde = 0, limite = 50, producto: string | null = null): ParametrosSaldos {
  return {
    p_q: f.q?.trim() || null,
    p_bodega: f.bodega || null,
    p_categoria: f.categoria || null,
    p_por_lote: f.porLote ?? false,
    p_nivel: f.nivel || null,
    p_con_cero: f.conCero ?? false,
    p_producto: producto,
    p_limite: pagina(limite, 50),
    p_desde: Number.isFinite(desde) ? Math.max(0, Math.trunc(desde)) : 0,
  }
}

// ---------- Kardex ----------

export type FiltrosKardex = { bodega: string; desde: string; hasta: string }

export const KARDEX_VACIOS: FiltrosKardex = { bodega: '', desde: '', hasta: '' }

export function kardexDesde(p: URLSearchParams): FiltrosKardex {
  return { bodega: uuid(p.get('bodega')), desde: fecha(p.get('desde')), hasta: fecha(p.get('hasta')) }
}

export function parametrosKardex(producto: string, f: FiltrosKardex, limite = 100, despues: number | null = null) {
  return {
    p_producto: producto,
    p_bodega: f.bodega || null,
    p_desde: f.desde || null,
    p_hasta: f.hasta || null,
    p_limite: pagina(limite, 100),
    p_despues: despues,
  }
}

// ---------- Documentos ----------

export type FiltrosDocumentos = { q: string; tipo: '' | TipoDocumento; estado: '' | EstadoDocumento; bodega: string; desde: string; hasta: string }

export const DOCUMENTOS_VACIOS: FiltrosDocumentos = { q: '', tipo: '', estado: '', bodega: '', desde: '', hasta: '' }

export function documentosDesde(p: URLSearchParams): FiltrosDocumentos {
  return {
    q: p.get('q') ?? '',
    tipo: deLista(p.get('tipo'), TIPOS_DOCUMENTO.map((t) => t.valor)),
    estado: deLista(p.get('estado'), ESTADOS_DOCUMENTO.map((e) => e.valor)),
    bodega: uuid(p.get('bodega')),
    desde: fecha(p.get('desde')),
    hasta: fecha(p.get('hasta')),
  }
}

/**
 * Filtro «or» de PostgREST para buscar por número o referencia: los comodines
 * de LIKE se escapan y el valor va entre comillas (admite comas y paréntesis).
 */
export function filtroNumeroOReferencia(q: string): string {
  const like = q.trim().replace(/\*/g, '').replace(/[\\%_]/g, '\\$&')
  const valor = `"%${like.replace(/[\\"]/g, '\\$&')}%"`
  return `numero.ilike.${valor},referencia.ilike.${valor}`
}

// ---------- Lotes ----------

export type Vence = '' | 'vencidos' | '30' | '60' | '90'
export type FiltrosLotes = { q: string; bodega: string; vence: Vence; conCero: boolean }

export const LOTES_VACIOS: FiltrosLotes = { q: '', bodega: '', vence: '', conCero: false }

export function lotesDesde(p: URLSearchParams): FiltrosLotes {
  return {
    q: p.get('q') ?? '',
    bodega: uuid(p.get('bodega')),
    vence: deLista(p.get('vence'), ['vencidos', '30', '60', '90'] as const),
    conCero: p.get('conCero') === '1',
  }
}

/**
 * inventario_saldos_buscar no filtra por vencimiento ni ordena por él: aquí se
 * dejan las filas con lote, se aplica «Vencidos» o «Vencen en» y se ordena.
 */
export function filtrarLotes(filas: Saldo[], vence: Vence, hoy: string): Saldo[] {
  const con = filas.filter((f) => f.lote_id !== null)
  if (vence === '') return ordenarLotes(con)
  const tope = vence === 'vencidos' ? null : sumarDiasCivil(hoy, Number(vence))
  return ordenarLotes(
    con.filter((f) => f.vencimiento !== null && (tope === null ? f.vencimiento < hoy : f.vencimiento >= hoy && f.vencimiento <= tope)),
  )
}
