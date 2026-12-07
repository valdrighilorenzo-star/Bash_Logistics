import { useCallback, useEffect, useRef, useState } from 'react'
import { NavLink } from 'react-router'
import { useInstalacion } from '../../../context/InstalacionContext'
import { useAvisos } from '../../../context/AvisosContext'
import { hoyBogota } from '../../../lib/fechas'
import type { Unidad } from '../../productos/lib/tipos'
import { leerBodegas, traducirError } from '../lib/datos'
import type { Bodega } from '../lib/tipos'

// Piezas compartidas por las pantallas de Existencias.

export { fmtFechaHora, fmtPrecio as fmtCosto } from '../../productos/lib/vistas'

const SECCIONES = [
  { to: '/inventario', label: 'Saldos' },
  { to: '/inventario/documentos', label: 'Documentos' },
  { to: '/inventario/bodegas', label: 'Bodegas' },
  { to: '/inventario/lotes', label: 'Lotes' },
]

export function Secciones() {
  return (
    <nav className="tabs" aria-label="Secciones de Existencias">
      {SECCIONES.map((s) => (
        <NavLink key={s.to} to={s.to} end={s.to === '/inventario'} className={({ isActive }) => `tab${isActive ? ' tab-active' : ''}`}>
          {s.label}
        </NavLink>
      ))}
    </nav>
  )
}

export const cortoUnidad = (unidades: Unidad[], clave: string) => unidades.find((u) => u.clave === clave)?.simbolo || clave
export const decimalesDe = (unidades: Unidad[], clave: string) => unidades.find((u) => u.clave === clave)?.decimales ?? 0
export const nombreBodega = (bodegas: Bodega[], id: string | null) => (id ? bodegas.find((b) => b.id === id)?.nombre ?? '—' : '—')

export function opcionesBodega(bodegas: Bodega[], neutra = 'Bodega: todas') {
  return [{ valor: '', label: neutra }, ...bodegas.map((b) => ({ valor: b.id, label: b.archivado_en ? `${b.nombre} (archivada)` : b.nombre }))]
}

/** Hoy en la zona horaria de la instalación (AAAA-MM-DD). */
export function useHoy(): string {
  const zona = useInstalacion().instalacion?.zona_horaria
  try {
    return zona ? new Date().toLocaleDateString('en-CA', { timeZone: zona }) : hoyBogota()
  } catch {
    return hoyBogota()
  }
}

export function useBodegas() {
  const [bodegas, setBodegas] = useState<Bodega[]>([])
  const [cargadas, setCargadas] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const recargar = useCallback(
    () =>
      leerBodegas().then(
        (b) => {
          setBodegas(b)
          setCargadas(true)
          setError(null)
        },
        (e) => setError(traducirError(e)),
      ),
    [],
  )
  useEffect(() => {
    void recargar()
  }, [recargar])
  return { bodegas, cargadas, error, recargar }
}

/**
 * Lista por páginas: vuelve a empezar cuando cambia `clave`; una respuesta de
 * una clave anterior se descarta.
 */
export function useLista<T>(clave: string, cargar: (desde: number) => Promise<{ filas: T[]; total: number }>) {
  const avisar = useAvisos()
  const [filas, setFilas] = useState<T[] | null>(null)
  const [total, setTotal] = useState(0)
  const [error, setError] = useState<string | null>(null)
  const [vuelta, setVuelta] = useState(0)
  const seq = useRef(0)
  const cargando = useRef(false)

  useEffect(() => {
    const n = ++seq.current
    cargando.current = false
    setFilas(null)
    setError(null)
    cargar(0).then(
      (r) => {
        if (n !== seq.current) return
        setFilas(r.filas)
        setTotal(r.total)
      },
      (e) => {
        if (n !== seq.current) return
        setFilas([])
        setTotal(0)
        setError(traducirError(e))
      },
    )
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [clave, vuelta])

  function cargarMas() {
    // Un doble clic no añade dos veces la misma página
    if (cargando.current) return
    cargando.current = true
    const actuales = filas ?? []
    const n = seq.current
    cargar(actuales.length).then(
      (r) => {
        if (n !== seq.current) return
        cargando.current = false
        setFilas([...actuales, ...r.filas])
        // Una página vacía no trae total
        setTotal(r.filas.length ? r.total : actuales.length)
      },
      (e) => {
        if (n !== seq.current) return
        cargando.current = false
        avisar(traducirError(e), 'error')
      },
    )
  }

  return { filas, total, error, cargarMas, recargar: useCallback(() => setVuelta((x) => x + 1), []) }
}

export function Fechas({ desde, hasta, alCambiar }: { desde: string; hasta: string; alCambiar: (f: { desde: string; hasta: string }) => void }) {
  return (
    <div className="inv-fechas">
      <label>
        <span>Desde</span>
        <input autoComplete="off" type="date" value={desde} onChange={(e) => alCambiar({ desde: e.target.value, hasta })} />
      </label>
      <label>
        <span>Hasta</span>
        <input autoComplete="off" type="date" value={hasta} onChange={(e) => alCambiar({ desde, hasta: e.target.value })} />
      </label>
      {(desde || hasta) && (
        <button type="button" className="btn-ghost" onClick={() => alCambiar({ desde: '', hasta: '' })}>
          Quitar fechas
        </button>
      )}
    </div>
  )
}

export function Mas({ visible, alCargarMas }: { visible: boolean; alCargarMas: () => void }) {
  if (!visible) return null
  return (
    <div className="inv-mas">
      <button type="button" className="btn-ghost" onClick={alCargarMas}>
        Cargar más
      </button>
    </div>
  )
}
