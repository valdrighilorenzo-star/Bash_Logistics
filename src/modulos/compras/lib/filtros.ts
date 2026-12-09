// Filtros de las listas de Compras, en la URL. '' es el neutro.

import { esUuid } from '../../productos/lib/filtros'
import { ESTADOS_ORDEN, ESTADOS_RECEPCION, type EstadoOrden, type EstadoRecepcion } from './tipos'

// por_recibir no es un estado: aprobada o recibida en parte
export type FiltroEstadoOrden = '' | EstadoOrden | 'por_recibir'

export type FiltrosOrdenes = { q: string; estado: FiltroEstadoOrden; proveedor: string; desde: string; hasta: string }
export type FiltrosRecepciones = { q: string; estado: '' | EstadoRecepcion; desde: string; hasta: string }

export const ORDENES_VACIOS: FiltrosOrdenes = { q: '', estado: '', proveedor: '', desde: '', hasta: '' }
export const RECEPCIONES_VACIAS: FiltrosRecepciones = { q: '', estado: '', desde: '', hasta: '' }

const fecha = (v: string | null) => (v && /^\d{4}-\d{2}-\d{2}$/.test(v) ? v : '')

export function ordenesDesde(p: URLSearchParams): FiltrosOrdenes {
  const estado = p.get('estado')
  const proveedor = p.get('proveedor') ?? ''
  return {
    q: p.get('q') ?? '',
    estado: estado === 'por_recibir' || ESTADOS_ORDEN.some((e) => e.valor === estado) ? (estado as FiltroEstadoOrden) : '',
    proveedor: esUuid(proveedor) ? proveedor : '',
    desde: fecha(p.get('desde')),
    hasta: fecha(p.get('hasta')),
  }
}

export function recepcionesDesde(p: URLSearchParams): FiltrosRecepciones {
  const estado = p.get('estado')
  return {
    q: p.get('q') ?? '',
    estado: ESTADOS_RECEPCION.some((e) => e.valor === estado) ? (estado as EstadoRecepcion) : '',
    desde: fecha(p.get('desde')),
    hasta: fecha(p.get('hasta')),
  }
}

export function aParametros(f: FiltrosOrdenes | FiltrosRecepciones): URLSearchParams {
  const p = new URLSearchParams()
  for (const [k, v] of Object.entries(f) as [string, string][]) if (v.trim()) p.set(k, v.trim())
  return p
}

export const filtrosActivos = (f: FiltrosOrdenes | FiltrosRecepciones) => Object.values(f).filter((v: string) => v.trim()).length

export function parametrosBuscar(f: FiltrosOrdenes, desde: number, limite: number) {
  return {
    p_q: f.q.trim() || null,
    p_estado: f.estado && f.estado !== 'por_recibir' ? f.estado : null,
    p_tercero: f.proveedor || null,
    p_fecha_desde: f.desde || null,
    p_fecha_hasta: f.hasta || null,
    p_por_recibir: f.estado === 'por_recibir',
    p_limite: limite,
    p_desde: desde,
  }
}
