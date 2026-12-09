import { Link } from 'react-router'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLista } from '../../../components/Skeleton'
import { buscarOrdenes } from '../lib/datos'
import { ORDENES_VACIOS } from '../lib/filtros'
import { nombreEstadoOrden, type OrdenDeLista } from '../lib/tipos'
import { cuantas, dinero, Mas, textoAvance, useLista } from './comun'
import '../compras.css'

// Sección Compras de la ficha de un tercero: sus órdenes como proveedor (8.4).

const PAGINA = 50

export function OrdenesProveedorVista(p: {
  ordenes: OrdenDeLista[] | null
  total: number
  error?: string | null
  alReintentar: () => void
  alCargarMas: () => void
}) {
  if (p.ordenes === null) return <SkeletonLista n={3} avatar={false} lineas={2} />
  if (p.ordenes.length === 0) {
    return p.error ? <ErrorCarga causa={p.error} alReintentar={p.alReintentar} /> : <EstadoVacio causa="Sin órdenes de compra." />
  }
  const enlace = (o: OrdenDeLista) => <Link to={`/compras/ordenes/${o.id}`}>{o.numero ?? 'Borrador'}</Link>
  return (
    <div className="page-compras">
      <p className="small muted">{cuantas(p.total, 'orden', 'órdenes')}</p>
      <div className="table-scroll com-tabla">
        <table className="table">
          <thead>
            <tr>
              <th scope="col">Número</th>
              <th scope="col">Fecha</th>
              <th scope="col">Entrega</th>
              <th scope="col" className="com-num">Total</th>
              <th scope="col">Estado</th>
              <th scope="col" className="com-num">Recibido</th>
            </tr>
          </thead>
          <tbody>
            {p.ordenes.map((o) => (
              <tr key={o.id}>
                <td className="com-codigo">{enlace(o)}</td>
                <td className="com-codigo">{o.fecha}</td>
                <td className="com-codigo">{o.fecha_entrega ?? '—'}</td>
                <td className="com-num">{dinero(o.total, o.total_moneda)}</td>
                <td>{nombreEstadoOrden(o.estado)}</td>
                <td className="com-num">{textoAvance(o)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <ul className="com-tarjetas">
        {p.ordenes.map((o) => (
          <li key={o.id} className="com-tarjeta">
            <div className="com-linea">
              {enlace(o)}
              <span>{nombreEstadoOrden(o.estado)}</span>
            </div>
            <div className="com-linea small muted">
              <span className="com-codigo">{o.fecha}</span>
              <span>{dinero(o.total, o.total_moneda)}</span>
            </div>
          </li>
        ))}
      </ul>
      <Mas visible={p.ordenes.length < p.total} alCargarMas={p.alCargarMas} />
    </div>
  )
}

export default function OrdenesProveedor({ terceroId }: { terceroId: string }) {
  const lista = useLista<OrdenDeLista>(terceroId, (desde) => buscarOrdenes({ ...ORDENES_VACIOS, proveedor: terceroId }, desde, PAGINA))
  return (
    <OrdenesProveedorVista
      ordenes={lista.filas}
      total={lista.total}
      error={lista.error}
      alReintentar={lista.recargar}
      alCargarMas={lista.cargarMas}
    />
  )
}
