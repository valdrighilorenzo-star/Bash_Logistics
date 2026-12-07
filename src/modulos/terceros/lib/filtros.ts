import type { Naturaleza, NombreRol } from './tipos'

// Filtros de la lista de terceros, en la URL. '' y false son los neutros.

export type FiltrosTerceros = {
  q: string
  rol: '' | NombreRol
  naturaleza: '' | Naturaleza
  archivados: boolean
}

export const FILTROS_VACIOS: FiltrosTerceros = { q: '', rol: '', naturaleza: '', archivados: false }

export function desdeParametros(p: URLSearchParams): FiltrosTerceros {
  const rol = p.get('rol')
  const naturaleza = p.get('naturaleza')
  return {
    q: p.get('q') ?? '',
    rol: rol === 'cliente' || rol === 'proveedor' ? rol : '',
    naturaleza: naturaleza === 'natural' || naturaleza === 'juridica' ? naturaleza : '',
    archivados: p.get('archivados') === '1',
  }
}

export function aParametros(f: FiltrosTerceros): URLSearchParams {
  const p = new URLSearchParams()
  if (f.q.trim()) p.set('q', f.q.trim())
  if (f.rol) p.set('rol', f.rol)
  if (f.naturaleza) p.set('naturaleza', f.naturaleza)
  if (f.archivados) p.set('archivados', '1')
  return p
}

export function filtrosActivos(f: FiltrosTerceros): number {
  return [f.q.trim(), f.rol, f.naturaleza].filter(Boolean).length + (f.archivados ? 1 : 0)
}

// Parámetros de terceros_exportar (y base de los de terceros_buscar)
export function aParametrosExportar(f: FiltrosTerceros) {
  return { p_q: f.q.trim() || null, p_rol: f.rol || null, p_naturaleza: f.naturaleza || null, p_archivados: f.archivados }
}

export function aParametrosRpc(f: FiltrosTerceros, desde: number, limite: number) {
  const lim = Number.isFinite(limite) ? Math.min(200, Math.max(1, Math.trunc(limite))) : 50
  return { ...aParametrosExportar(f), p_limite: lim, p_desde: Number.isFinite(desde) ? Math.max(0, Math.trunc(desde)) : 0 }
}
