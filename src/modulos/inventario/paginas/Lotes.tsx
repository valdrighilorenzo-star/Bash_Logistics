import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { Link, useSearchParams } from 'react-router'
import BarraFiltros from '../../../components/BarraFiltros'
import CabeceraPagina from '../../../components/CabeceraPagina'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLista } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { useAvisos } from '../../../context/AvisosContext'
import type { Unidad } from '../../productos/lib/tipos'
import { useCatalogos } from '../../productos/paginas/useCatalogos'
import { fmtCant } from '../lib/cantidades'
import { buscarSaldos, editarVencimiento, traducirError } from '../lib/datos'
import { DemasiadasFilas, PAGINA_EXPORTAR, todosLosSaldos } from '../lib/exportador'
import { aParametros, filtrarLotes, filtrosActivos, LOTES_VACIOS, lotesDesde, parametrosSaldos, type FiltrosLotes } from '../lib/filtros'
import type { Bodega, Saldo } from '../lib/tipos'
import { cortoUnidad, decimalesDe, Mas, opcionesBodega, Secciones, useBodegas, useHoy } from './comun'

const PAGINA = 100

type VistaProps = {
  filas: Saldo[] | null
  // Cuántas se pintan; el resto con «Cargar más»
  visibles: number
  filtros: FiltrosLotes
  busqueda: string
  bodegas: Bodega[]
  unidades: Unidad[]
  hoy: string
  puedeEditar: boolean
  error?: string | null
  alBuscar: (q: string) => void
  alFiltrar: (id: string, valor: string) => void
  alLimpiar: () => void
  alReintentar: () => void
  alEditar: (s: Saldo) => void
  alCargarMas: () => void
}

export function LotesVista(p: VistaProps) {
  const clave = (s: Saldo) => `${s.lote_id}|${s.bodega_id}`
  const cantidad = (s: Saldo) => `${fmtCant(s.cantidad, decimalesDe(p.unidades, s.unidad_base))} ${cortoUnidad(p.unidades, s.unidad_base)}`
  const vence = (s: Saldo) => (
    <>
      {s.vencimiento ?? '—'}
      {s.vencimiento !== null && s.vencimiento < p.hoy && <span className="inv-marca">Vencido</span>}
    </>
  )
  const producto = (s: Saldo) => (
    <Link to={`/inventario/productos/${s.producto_id}`}>
      {s.producto_codigo} · {s.producto_nombre}
    </Link>
  )
  const editar = (s: Saldo) => (
    <button type="button" className="btn-ghost btn-small" onClick={() => p.alEditar(s)}>
      Editar vencimiento
    </button>
  )
  return (
    <div className="page page-inventario">
      <CabeceraPagina titulo="Lotes y series" pestanas={<Secciones />} />
      <BarraFiltros
        buscador={{ valor: p.busqueda, etiqueta: 'Buscar por código o nombre del producto', alCambiar: p.alBuscar }}
        filtros={[
          { id: 'bodega', etiqueta: 'Bodega', valor: p.filtros.bodega, opciones: opcionesBodega(p.bodegas) },
          {
            id: 'vence',
            etiqueta: 'Vencimiento',
            valor: p.filtros.vence,
            opciones: [
              { valor: '', label: 'Vencimiento: todos' },
              { valor: 'vencidos', label: 'Vencidos' },
              { valor: '30', label: 'Vencen en 30 días' },
              { valor: '60', label: 'Vencen en 60 días' },
              { valor: '90', label: 'Vencen en 90 días' },
            ],
          },
          { id: 'conCero', etiqueta: 'Con cero', valor: p.filtros.conCero ? '1' : '', opciones: [{ valor: '', label: 'Sin saldos en cero' }, { valor: '1', label: 'Con cero' }] },
        ]}
        alCambiar={p.alFiltrar}
        alLimpiar={p.alLimpiar}
      />
      {p.error ? (
        <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
      ) : p.filas === null ? (
        <SkeletonLista n={6} avatar={false} lineas={2} />
      ) : p.filas.length === 0 ? (
        filtrosActivos(p.filtros) > 0 ? (
          <EstadoVacio
            causa="No hay lotes con estos filtros."
            accion={
              <button type="button" className="btn-ghost" onClick={p.alLimpiar}>
                Quitar filtros
              </button>
            }
          />
        ) : (
          <EstadoVacio causa="Todavía no hay lotes con existencias." />
        )
      ) : (
        <>
          <p className="small muted">{p.filas.length.toLocaleString('es-CO')} {p.filas.length === 1 ? 'fila' : 'filas'}</p>
          <div className="table-scroll inv-tabla">
            <table className="table">
              <thead>
                <tr>
                  <th scope="col">Producto</th>
                  <th scope="col">Lote o serie</th>
                  <th scope="col">Vence</th>
                  <th scope="col">Bodega</th>
                  <th scope="col" className="inv-num">Cantidad</th>
                  {p.puedeEditar && <th scope="col">Acciones</th>}
                </tr>
              </thead>
              <tbody>
                {p.filas.slice(0, p.visibles).map((s) => (
                  <tr key={clave(s)}>
                    <td>{producto(s)}</td>
                    <td className="inv-codigo">{s.lote_codigo}</td>
                    <td className="inv-codigo">{vence(s)}</td>
                    <td>{s.bodega_nombre}</td>
                    <td className="inv-num">{cantidad(s)}</td>
                    {p.puedeEditar && <td className="actions">{editar(s)}</td>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="inv-tarjetas">
            {p.filas.slice(0, p.visibles).map((s) => (
              <li key={clave(s)} className="inv-tarjeta">
                <div className="inv-linea">
                  {producto(s)}
                  <span className="inv-codigo small">{s.lote_codigo}</span>
                </div>
                <div className="inv-linea small muted">
                  <span>{s.bodega_nombre}</span>
                  <span className="inv-num">{cantidad(s)}</span>
                </div>
                <div className="inv-linea small">
                  <span>Vence {vence(s)}</span>
                  {p.puedeEditar && editar(s)}
                </div>
              </li>
            ))}
          </ul>
          <Mas visible={p.visibles < p.filas.length} alCargarMas={p.alCargarMas} />
        </>
      )}
    </div>
  )
}

function DialogoVencimiento({ lote, onClose, onGuardado }: { lote: Saldo; onClose: () => void; onGuardado: () => void }) {
  const [vence, setVence] = useState(lote.vencimiento ?? '')
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  async function enviar(e: FormEvent) {
    e.preventDefault()
    setGuardando(true)
    setError(null)
    try {
      await editarVencimiento(lote.lote_id!, vence || null)
      onGuardado()
    } catch (err) {
      setError(traducirError(err))
      setGuardando(false)
    }
  }
  return (
    <Dialogo
      titulo={`Vencimiento de ${lote.lote_codigo}`}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => vence !== (lote.vencimiento ?? '')}
      guardando={guardando}
    >
      <div className="inv-form">
        <label>
          <span>Vence</span>
          <input autoComplete="off" type="date" value={vence} onChange={(e) => setVence(e.target.value)} />
        </label>
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
      </div>
      <div className="form-actions">
        <BotonCancelar />
        <button type="submit" className="btn-primary" disabled={guardando}>
          {guardando ? 'Guardando…' : 'Guardar'}
        </button>
      </div>
    </Dialogo>
  )
}

export default function Lotes() {
  const { hasPerm } = useAuth()
  const avisar = useAvisos()
  const [params, setParams] = useSearchParams()
  const filtros = lotesDesde(params)
  const [busqueda, setBusqueda] = useState(filtros.q)
  // Atrás y Adelante del navegador cambian q sin pasar por el buscador: el campo se
  // resincroniza, salvo cuando la URL trae lo que el propio buscador envió (así no
  // se pisa lo que se está tecleando)
  const qEnviada = useRef(filtros.q)
  useEffect(() => {
    if (filtros.q === qEnviada.current) return
    qEnviada.current = filtros.q
    setBusqueda(filtros.q)
  }, [filtros.q])
  const [saldos, setSaldos] = useState<Saldo[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [visibles, setVisibles] = useState(PAGINA)
  const [editando, setEditando] = useState<Saldo | null>(null)
  const { bodegas } = useBodegas()
  const { catalogos } = useCatalogos()
  const hoy = useHoy()
  const seq = useRef(0)
  const filtrosActuales = useRef(filtros)
  filtrosActuales.current = filtros
  const cambiar = (f: FiltrosLotes) => setParams(aParametros(f), { replace: true })

  // La función no filtra por vencimiento: se leen todas las filas y se filtra aquí
  const cargar = useCallback(() => {
    const n = ++seq.current
    setSaldos(null)
    setError(null)
    const f = { q: filtros.q, bodega: filtros.bodega, conCero: filtros.conCero, porLote: true }
    todosLosSaldos((desde) => buscarSaldos(parametrosSaldos(f, desde, PAGINA_EXPORTAR))).then(
      (r) => n === seq.current && setSaldos(r),
      (e) => {
        if (n !== seq.current) return
        setError(e instanceof DemasiadasFilas ? 'Hay demasiadas filas: filtra por bodega o por producto.' : traducirError(e))
      },
    )
  }, [filtros.q, filtros.bodega, filtros.conCero])

  useEffect(() => {
    setVisibles(PAGINA)
    cargar()
  }, [cargar])

  useEffect(() => {
    if (busqueda === filtros.q) return
    const t = setTimeout(() => { qEnviada.current = busqueda; cambiar({ ...filtrosActuales.current, q: busqueda }) }, 200)
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [busqueda])

  return (
    <>
      <LotesVista
        filas={saldos && filtrarLotes(saldos, filtros.vence, hoy)}
        visibles={visibles}
        filtros={filtros}
        busqueda={busqueda}
        bodegas={bodegas}
        unidades={catalogos.unidades}
        hoy={hoy}
        puedeEditar={hasPerm('edit_inventario')}
        error={error}
        alBuscar={setBusqueda}
        alFiltrar={(id, v) => cambiar({ ...filtros, [id]: id === 'conCero' ? v === '1' : v })}
        alLimpiar={() => {
          setBusqueda('')
          cambiar(LOTES_VACIOS)
        }}
        alReintentar={cargar}
        alEditar={setEditando}
        alCargarMas={() => setVisibles((v) => v + PAGINA)}
      />
      {editando && (
        <DialogoVencimiento
          lote={editando}
          onClose={() => setEditando(null)}
          onGuardado={() => {
            setEditando(null)
            avisar('Vencimiento guardado')
            cargar()
          }}
        />
      )}
    </>
  )
}
