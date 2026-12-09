import { useCallback, useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { NavLink } from 'react-router'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import { useAuth } from '../../../context/AuthContext'
import { useAvisos } from '../../../context/AvisosContext'
import { useInstalacion } from '../../../context/InstalacionContext'
import { hoyEnZona } from '../../../lib/fechas'
import { puedeVerModulo } from '../../../lib/modulos'
import { fmtImporte } from '../../../lib/moneda'
import { leerBodegas } from '../../inventario/lib/datos'
import type { Bodega } from '../../inventario/lib/tipos'
import { fmtCantidad } from '../../productos/lib/numeros'
import type { Unidad } from '../../productos/lib/tipos'
import { traducirError } from '../lib/errores'
import type { Impuesto, Numero, OrdenDeLista } from '../lib/tipos'

// Piezas compartidas por las pantallas de Compras.

export { fmtFechaHora } from '../../productos/lib/vistas'

const SECCIONES = [
  { to: '/compras', label: 'Órdenes' },
  { to: '/compras/recepciones', label: 'Recepciones' },
]

export function Secciones() {
  return (
    <nav className="tabs" aria-label="Secciones de Compras">
      {SECCIONES.map((s) => (
        <NavLink key={s.to} to={s.to} end={s.to === '/compras'} className={({ isActive }) => `tab${isActive ? ' tab-active' : ''}`}>
          {s.label}
        </NavLink>
      ))}
    </nav>
  )
}

export const cortoUnidad = (unidades: Unidad[], clave: string) => unidades.find((u) => u.clave === clave)?.simbolo || clave
export const nombreUnidad = (unidades: Unidad[], clave: string) => unidades.find((u) => u.clave === clave)?.nombre ?? clave
export const decimalesDe = (unidades: Unidad[], clave: string) => unidades.find((u) => u.clave === clave)?.decimales ?? 0
export const nombreBodega = (bodegas: Bodega[], id: string | null) => (id ? bodegas.find((b) => b.id === id)?.nombre ?? '—' : '—')

/** Subtotales, impuestos y totales: dos decimales. */
export const dinero = (importe: Numero | null, moneda: string | null) => fmtImporte(importe === null ? null : String(importe), moneda, 2)

/** Precio unitario: dos decimales, o los que tenga hasta cuatro. */
export function precio(importe: Numero | null, moneda: string | null): string {
  const s = importe === null ? '' : String(importe)
  const d = (s.split('.')[1] ?? '').replace(/0+$/, '').length
  return fmtImporte(s || null, moneda, Math.min(4, Math.max(2, d)))
}

export const cuantas = (n: number, una: string, varias: string) => `${n.toLocaleString('es-CO')} ${n === 1 ? una : varias}`
export const plazo = (dias: number | null) => (dias === null ? '—' : cuantas(dias, 'día', 'días'))
/** Lo recibido de una orden de la lista; un borrador no ha recibido nada. */
export const textoAvance = (o: OrdenDeLista) => (o.estado === 'borrador' || o.avance === null ? '—' : `${fmtCantidad(o.avance)} %`)

/** Hoy en la zona horaria de la instalación (AAAA-MM-DD). */
export function useHoy(): string {
  return hoyEnZona(useInstalacion().instalacion?.zona_horaria)
}

/** Qué puede hacer quien mira, en Compras y en Existencias. */
export function usePermisos() {
  const { hasPerm, profile } = useAuth()
  const { activos, tieneModulo } = useInstalacion()
  const verBodegas = puedeVerModulo('inventario', profile?.roles ?? null, profile?.permissions ?? null, activos)
  return {
    editar: hasPerm('edit_compras'),
    aprobar: hasPerm('aprobar_compras'),
    recibir: hasPerm('recibir_compras'),
    // El módulo Existencias está activo en la instalación
    existencias: tieneModulo('inventario'),
    verBodegas,
    conPermisosExistencias: verBodegas && hasPerm('publicar_inventario'),
  }
}

/** Bodegas, solo para quien ve Existencias. Sin ellas, los nombres salen como «—». */
export function useBodegasSi(ver: boolean): Bodega[] {
  const [bodegas, setBodegas] = useState<Bodega[]>([])
  useEffect(() => {
    if (!ver) return
    let vivo = true
    leerBodegas().then(
      (b) => vivo && setBodegas(b),
      () => vivo && setBodegas([]),
    )
    return () => {
      vivo = false
    }
  }, [ver])
  return bodegas
}

/**
 * Lo que carga la ficha de un registro. De dos cargas a la vez solo vale la
 * última (la página se vuelve a montar al cambiar de registro).
 */
export function useCarga<T>(leer: () => Promise<T>, traducir: (e: unknown) => string) {
  const [datos, setDatos] = useState<T | null>(null)
  const [error, setError] = useState<string | null>(null)
  const seq = useRef(0)
  const actual = useRef(leer)
  actual.current = leer
  const traductor = useRef(traducir)
  traductor.current = traducir
  const cargar = useCallback(async (): Promise<T | null> => {
    const n = ++seq.current
    try {
      const d = await actual.current()
      if (n !== seq.current) return null
      setDatos(d)
      setError(null)
      return d
    } catch (e) {
      if (n === seq.current) setError(traductor.current(e))
      return null
    }
  }, [])
  useEffect(() => {
    void cargar()
  }, [cargar])
  return {
    datos,
    error,
    cargar,
    reintentar: () => {
      setError(null)
      void cargar()
    },
  }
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
    <div className="com-fechas">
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
    <div className="com-mas">
      <button type="button" className="btn-ghost" onClick={alCargarMas}>
        Cargar más
      </button>
    </div>
  )
}

export function Datos({ datos }: { datos: [string, ReactNode][] }) {
  return (
    <dl className="com-datos">
      {datos.map(([k, v]) => (
        <div key={k} style={{ display: 'contents' }}>
          <dt>{k}</dt>
          <dd>{v || '—'}</dd>
        </div>
      ))}
    </dl>
  )
}

/** Desglose por clase y los tres totales. */
export function Totales({
  desglose,
  totales,
  moneda,
}: {
  desglose: Impuesto[]
  totales: { subtotal: Numero | null; impuestos: Numero | null; total: Numero | null }
  moneda: string
}) {
  return (
    <div className="com-totales">
      {desglose.length > 0 && (
        <table className="table">
          <thead>
            <tr>
              <th scope="col">Impuesto</th>
              <th scope="col" className="com-num">Base</th>
              <th scope="col" className="com-num">Valor</th>
            </tr>
          </thead>
          <tbody>
            {desglose.map((c) => (
              <tr key={`${c.impuesto}|${c.porcentaje}`}>
                <td>
                  {c.impuesto_nombre} · {fmtCantidad(c.porcentaje)} %
                </td>
                <td className="com-num">{dinero(c.base, c.moneda)}</td>
                <td className="com-num">{dinero(c.valor, c.moneda)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <dl className="com-sumas">
        <dt>Subtotal</dt>
        <dd>{dinero(totales.subtotal, moneda)}</dd>
        <dt>Impuestos</dt>
        <dd>{dinero(totales.impuestos, moneda)}</dd>
        <dt>Total</dt>
        <dd>
          <strong>{dinero(totales.total, moneda)}</strong>
        </dd>
      </dl>
    </div>
  )
}

/** Una acción con motivo: anular, devolver o cerrar. */
export function DialogoMotivo({
  titulo,
  boton,
  obligatorio = true,
  peligro,
  onClose,
  onConfirmar,
}: {
  titulo: string
  boton: string
  obligatorio?: boolean
  peligro?: boolean
  onClose: () => void
  onConfirmar: (motivo: string | null) => Promise<void>
}) {
  const [motivo, setMotivo] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  async function enviar(e: FormEvent) {
    e.preventDefault()
    const m = motivo.trim()
    if ((obligatorio || m) && m.length < 3) {
      setError('Escribe un motivo de 3 a 300 caracteres.')
      return
    }
    setGuardando(true)
    await onConfirmar(m || null)
  }
  return (
    <Dialogo titulo={titulo} onClose={onClose} onSubmit={enviar} sucio={() => motivo !== ''} guardando={guardando}>
      <div className="com-form">
        <label>
          <span>{obligatorio ? 'Motivo *' : 'Motivo'}</span>
          <textarea autoComplete="off" required={obligatorio} maxLength={300} rows={3} value={motivo} onChange={(e) => setMotivo(e.target.value)} />
        </label>
        {error && (
          <p className="error small" role="alert">
            {error}
          </p>
        )}
      </div>
      <div className="form-actions">
        <BotonCancelar />
        <button type="submit" className={peligro ? 'btn-ghost btn-danger' : 'btn-primary'} disabled={guardando}>
          {guardando ? 'Guardando…' : boton}
        </button>
      </div>
    </Dialogo>
  )
}

/** Confirmación de un borrado. */
export function DialogoBorrar({ titulo, detalle, ocupado, onClose, onBorrar }: { titulo: string; detalle: string; ocupado: boolean; onClose: () => void; onBorrar: () => void }) {
  return (
    <Dialogo titulo={titulo} onClose={() => !ocupado && onClose()}>
      <p>{detalle}</p>
      <div className="form-actions">
        <button type="button" className="btn-ghost" data-foco disabled={ocupado} onClick={onClose}>
          Cancelar
        </button>
        <button type="button" className="btn-ghost btn-danger" disabled={ocupado} onClick={onBorrar}>
          {ocupado ? 'Borrando…' : 'Borrar'}
        </button>
      </div>
    </Dialogo>
  )
}
