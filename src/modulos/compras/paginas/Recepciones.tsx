import { useEffect, useRef, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import BarraFiltros from '../../../components/BarraFiltros'
import CabeceraPagina from '../../../components/CabeceraPagina'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLista } from '../../../components/Skeleton'
import type { Bodega } from '../../inventario/lib/tipos'
import { listarRecepciones } from '../lib/datos'
import { aParametros, filtrosActivos, RECEPCIONES_VACIAS, recepcionesDesde, type FiltrosRecepciones } from '../lib/filtros'
import { ESTADOS_RECEPCION, nombreEstadoRecepcion, type RecepcionDeLista } from '../lib/tipos'
import { cuantas, Fechas, Mas, nombreBodega, Secciones, useBodegasSi, useLista, usePermisos } from './comun'

const PAGINA = 50

type VistaProps = {
  recepciones: RecepcionDeLista[] | null
  total: number
  filtros: FiltrosRecepciones
  busqueda: string
  bodegas: Bodega[]
  conBodegas: boolean
  error?: string | null
  alBuscar: (q: string) => void
  alFiltrar: (cambios: Partial<FiltrosRecepciones>) => void
  alLimpiar: () => void
  alReintentar: () => void
  alCargarMas: () => void
}

export function RecepcionesVista(p: VistaProps) {
  const enlace = (r: RecepcionDeLista) => <Link to={`/compras/recepciones/${r.id}`}>{r.numero ?? 'Borrador'}</Link>
  const orden = (r: RecepcionDeLista) => <Link to={`/compras/ordenes/${r.orden_id}`}>{r.orden_numero ?? 'Orden'}</Link>
  return (
    <div className="page page-compras">
      <CabeceraPagina titulo="Recepciones" pestanas={<Secciones />} />

      <BarraFiltros
        buscador={{ valor: p.busqueda, etiqueta: 'Buscar por número o remisión', alCambiar: p.alBuscar }}
        filtros={[{ id: 'estado', etiqueta: 'Estado', valor: p.filtros.estado, opciones: [{ valor: '', label: 'Estado: todos' }, ...ESTADOS_RECEPCION] }]}
        alCambiar={(id, v) => p.alFiltrar({ [id]: v })}
        alLimpiar={p.alLimpiar}
      />
      <Fechas desde={p.filtros.desde} hasta={p.filtros.hasta} alCambiar={p.alFiltrar} />

      {p.recepciones === null ? (
        <SkeletonLista n={6} avatar={false} lineas={2} />
      ) : p.recepciones.length === 0 ? (
        p.error ? (
          <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
        ) : filtrosActivos(p.filtros) > 0 ? (
          <EstadoVacio
            causa="No hay recepciones con estos filtros."
            accion={
              <button type="button" className="btn-ghost" onClick={p.alLimpiar}>
                Quitar filtros
              </button>
            }
          />
        ) : (
          <EstadoVacio
            causa="Todavía no hay recepciones. Se crean desde una orden aprobada."
            accion={
              <Link to="/compras?estado=por_recibir" className="btn-ghost">
                Ver órdenes por recibir
              </Link>
            }
          />
        )
      ) : (
        <>
          <p className="small muted">{cuantas(p.total, 'recepción', 'recepciones')}</p>
          <div className="table-scroll com-tabla">
            <table className="table">
              <thead>
                <tr>
                  <th scope="col">Número</th>
                  <th scope="col">Fecha</th>
                  <th scope="col">Orden</th>
                  <th scope="col">Proveedor</th>
                  {p.conBodegas && <th scope="col">Bodega</th>}
                  <th scope="col">Estado</th>
                </tr>
              </thead>
              <tbody>
                {p.recepciones.map((r) => (
                  <tr key={r.id}>
                    <td className="com-codigo">{enlace(r)}</td>
                    <td className="com-codigo">{r.fecha}</td>
                    <td className="com-codigo">{orden(r)}</td>
                    <td>{r.tercero_nombre}</td>
                    {p.conBodegas && <td>{nombreBodega(p.bodegas, r.bodega_id)}</td>}
                    <td>{nombreEstadoRecepcion(r.estado)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="com-tarjetas">
            {p.recepciones.map((r) => (
              <li key={r.id} className="com-tarjeta">
                <div className="com-linea">
                  {enlace(r)}
                  <span>{r.tercero_nombre}</span>
                </div>
                <div className="com-linea small muted">
                  <span className="com-codigo">{r.fecha}</span>
                  {orden(r)}
                </div>
                <div className="small">
                  {nombreEstadoRecepcion(r.estado)}
                  {p.conBodegas && r.bodega_id ? ` · ${nombreBodega(p.bodegas, r.bodega_id)}` : ''}
                </div>
              </li>
            ))}
          </ul>
          <Mas visible={p.recepciones.length < p.total} alCargarMas={p.alCargarMas} />
        </>
      )}
    </div>
  )
}

export default function Recepciones() {
  const puede = usePermisos()
  const bodegas = useBodegasSi(puede.verBodegas)
  const [params, setParams] = useSearchParams()
  const filtros = recepcionesDesde(params)
  const [busqueda, setBusqueda] = useState(filtros.q)
  // Atrás y Adelante del navegador cambian q sin pasar por el buscador (como en Órdenes)
  const qEnviada = useRef(filtros.q)
  useEffect(() => {
    if (filtros.q === qEnviada.current) return
    qEnviada.current = filtros.q
    setBusqueda(filtros.q)
  }, [filtros.q])
  const lista = useLista<RecepcionDeLista>(aParametros(filtros).toString(), (desde) => listarRecepciones(filtros, desde, PAGINA))
  const filtrosActuales = useRef(filtros)
  filtrosActuales.current = filtros
  const cambiar = (f: FiltrosRecepciones) => setParams(aParametros(f), { replace: true })

  useEffect(() => {
    if (busqueda === filtros.q) return
    const t = setTimeout(() => {
      qEnviada.current = busqueda
      cambiar({ ...filtrosActuales.current, q: busqueda })
    }, 200)
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [busqueda])

  return (
    <RecepcionesVista
      recepciones={lista.filas}
      total={lista.total}
      filtros={filtros}
      busqueda={busqueda}
      bodegas={bodegas}
      conBodegas={puede.verBodegas}
      error={lista.error}
      alBuscar={setBusqueda}
      alFiltrar={(c) => cambiar({ ...filtros, ...c })}
      alLimpiar={() => {
        setBusqueda('')
        cambiar(RECEPCIONES_VACIAS)
      }}
      alReintentar={lista.recargar}
      alCargarMas={lista.cargarMas}
    />
  )
}
