import { createPortal } from 'react-dom'
import { Link, useParams } from 'react-router'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useInstalacion } from '../../../context/InstalacionContext'
import { formatearDocumento } from '../../../lib/documento'
import { fmtCant } from '../../inventario/lib/cantidades'
import { esUuid } from '../../productos/lib/filtros'
import type { Unidad } from '../../productos/lib/tipos'
import { useCatalogos } from '../../productos/paginas/useCatalogos'
import { leerImpuestos, leerLineasOrden, leerOrden, traducirError } from '../lib/datos'
import type { Impuesto, LineaOrden, Orden } from '../lib/tipos'
import { cortoUnidad, Datos, decimalesDe, dinero, plazo, precio, Totales, useCarga } from './comun'

const NO_EXISTE = 'Esa orden no existe.'

export type DatosImprimible = { orden: Orden; lineas: LineaOrden[]; impuestos: Impuesto[] }

/** La orden como se envía al proveedor. */
export function OrdenImprimibleVista({
  datos,
  empresa,
  unidades,
  volver,
  error,
  alImprimir,
  alReintentar,
}: {
  datos: DatosImprimible | null
  empresa: string
  unidades: Unidad[]
  volver: string
  error?: string | null
  alImprimir: () => void
  alReintentar: () => void
}) {
  const o = datos?.orden
  const lista = !!o && o.estado !== 'borrador'
  return (
    <main className="com-hoja">
      <div className="com-hoja-acciones">
        <Link to={volver} className="btn-ghost">
          Volver
        </Link>
        {lista && (
          <button type="button" className="btn-primary" onClick={alImprimir}>
            Imprimir
          </button>
        )}
      </div>
      {!datos || !o ? (
        <>
          <h1>Orden de compra</h1>
          {error === NO_EXISTE ? (
            <EstadoVacio causa={error} />
          ) : error ? (
            <ErrorCarga causa={error} alReintentar={alReintentar} />
          ) : (
            <SkeletonLineas n={6} />
          )}
        </>
      ) : !lista ? (
        <>
          <h1>Orden de compra</h1>
          <EstadoVacio causa="Un borrador no se imprime: emite la orden primero." />
        </>
      ) : (
        <>
          <p className="com-hoja-empresa">{empresa}</p>
          <h1>Orden de compra {o.numero}</h1>
          {o.estado === 'anulada' && <p className="com-hoja-anulada">Anulada</p>}
          {o.estado === 'por_aprobar' && <p className="com-hoja-anulada">Por aprobar</p>}
          <Datos
            datos={[
              ['Proveedor', o.tercero_nombre],
              ['Documento', formatearDocumento(o.tercero_tipo_documento, o.tercero_numero_documento, o.tercero_dv)],
              ['Fecha', o.fecha],
              ['Entrega', o.fecha_entrega],
              ['Condición de pago', plazo(o.condicion_pago_dias)],
              ['Referencia', o.referencia],
            ]}
          />
          <table className="table">
            <thead>
              <tr>
                <th scope="col">Producto</th>
                <th scope="col">Unidad</th>
                <th scope="col" className="com-num">Cantidad</th>
                <th scope="col" className="com-num">Precio unitario</th>
                <th scope="col" className="com-num">Subtotal</th>
              </tr>
            </thead>
            <tbody>
              {datos.lineas.map((l) => (
                <tr key={l.id}>
                  <td>
                    {l.producto_codigo} · {l.producto_nombre}
                    {l.notas && <span className="com-nota small">{l.notas}</span>}
                  </td>
                  <td>{cortoUnidad(unidades, l.unidad)}</td>
                  <td className="com-num">{fmtCant(l.cantidad, decimalesDe(unidades, l.unidad))}</td>
                  <td className="com-num">{precio(l.precio_unitario, l.precio_unitario_moneda)}</td>
                  <td className="com-num">{dinero(l.subtotal, l.subtotal_moneda)}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <Totales desglose={datos.impuestos} totales={{ subtotal: o.subtotal, impuestos: o.impuestos, total: o.total }} moneda={o.total_moneda ?? ''} />
          {o.notas && (
            <>
              <h2>Notas</h2>
              <p className="com-hoja-notas">{o.notas}</p>
            </>
          )}
        </>
      )}
    </main>
  )
}

async function leerHoja(id: string): Promise<DatosImprimible> {
  if (!esUuid(id)) throw { code: 'PGRST116' }
  const orden = await leerOrden(id)
  const [lineas, impuestos] = await Promise.all([leerLineasOrden(id), leerImpuestos(orden)])
  return { orden, lineas, impuestos }
}

function Hoja({ id }: { id: string }) {
  const empresa = useInstalacion().instalacion?.nombre ?? ''
  const { catalogos } = useCatalogos()
  const { datos, error, reintentar } = useCarga(
    () => leerHoja(id),
    (e) => ((e as { code?: string }).code === 'PGRST116' ? NO_EXISTE : traducirError(e)),
  )
  // En <body> y no dentro del marco: compras.css oculta el shell mientras está
  return createPortal(
    <OrdenImprimibleVista
      datos={datos}
      empresa={empresa}
      unidades={catalogos.unidades}
      volver={`/compras/ordenes/${id}`}
      error={error}
      alImprimir={() => window.print()}
      alReintentar={reintentar}
    />,
    document.body,
  )
}

export default function OrdenImprimible() {
  const { id = '' } = useParams<{ id: string }>()
  return <Hoja key={id} id={id} />
}
