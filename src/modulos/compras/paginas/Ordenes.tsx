import { useCallback, useEffect, useRef, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import BarraFiltros from '../../../components/BarraFiltros'
import CabeceraPagina from '../../../components/CabeceraPagina'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import Resumen from '../../../components/Resumen'
import { SkeletonLista } from '../../../components/Skeleton'
import { useInstalacion } from '../../../context/InstalacionContext'
import { alternarFiltro, partirFiltro } from '../../../lib/resumen'
import { fmtCantidad } from '../../productos/lib/numeros'
import { buscarOrdenes, contarOrdenes, listarProveedores, traducirError, type Conteos } from '../lib/datos'
import { aParametros, filtrosActivos, ORDENES_VACIOS, ordenesDesde, type FiltroEstadoOrden, type FiltrosOrdenes } from '../lib/filtros'
import { ESTADOS_ORDEN, nombreEstadoOrden, type OrdenDeLista } from '../lib/tipos'
import { cuantas, dinero, Fechas, Mas, Secciones, useHoy, useLista, usePermisos } from './comun'
import FormOrden from './FormOrden'

const PAGINA = 50

type VistaProps = {
  ordenes: OrdenDeLista[] | null
  total: number
  conteos: Conteos | null
  errorConteos?: string | null
  filtros: FiltrosOrdenes
  busqueda: string
  proveedores: { id: string; nombre: string }[]
  puedeEditar: boolean
  puedeAprobar: boolean
  error?: string | null
  alBuscar: (q: string) => void
  alFiltrar: (cambios: Partial<FiltrosOrdenes>) => void
  alLimpiar: () => void
  alReintentar: () => void
  alNueva: () => void
  alCargarMas: () => void
}

const avance = (o: OrdenDeLista) => (o.estado === 'borrador' || o.avance === null ? '—' : `${fmtCantidad(o.avance)} %`)

export function OrdenesVista(p: VistaProps) {
  const navigate = useNavigate()
  const enlace = (o: OrdenDeLista) => <Link to={`/compras/ordenes/${o.id}`}>{o.numero ?? 'Borrador'}</Link>
  const cuenta = (label: string, n: number, estado: FiltroEstadoOrden) => ({ label, n, filtro: `estado|${estado}`, activa: p.filtros.estado === estado })
  // El proveedor de la URL puede no estar entre los ofrecidos
  const proveedores = p.proveedores.map((x) => ({ valor: x.id, label: x.nombre }))
  if (p.filtros.proveedor && !proveedores.some((x) => x.valor === p.filtros.proveedor)) {
    proveedores.push({ valor: p.filtros.proveedor, label: 'Proveedor elegido' })
  }
  return (
    <div className="page page-compras">
      <CabeceraPagina titulo="Compras" pestanas={<Secciones />}>
        {p.puedeEditar && (
          <button type="button" className="btn-primary" onClick={p.alNueva}>
            Nueva orden
          </button>
        )}
      </CabeceraPagina>

      {p.conteos ? (
        <Resumen
          destacado={
            p.puedeAprobar
              ? { label: 'Por aprobar', valor: p.conteos.porAprobar.toLocaleString('es-CO') }
              : { label: 'Órdenes', valor: p.conteos.total.toLocaleString('es-CO') }
          }
          cuentas={[
            cuenta('Borradores', p.conteos.borradores, 'borrador'),
            cuenta('Por aprobar', p.conteos.porAprobar, 'por_aprobar'),
            cuenta('Por recibir', p.conteos.porRecibir, 'por_recibir'),
            cuenta('Recibidas', p.conteos.recibidas, 'recibida'),
          ]}
          alFiltrar={(par) => {
            const f = partirFiltro(par)
            if (f) p.alFiltrar({ estado: alternarFiltro(p.filtros.estado, f.valor) as FiltroEstadoOrden })
          }}
        />
      ) : (
        // Si la lista también falló, basta con su Reintentar
        p.errorConteos && !p.error && <ErrorCarga causa={p.errorConteos} alReintentar={p.alReintentar} />
      )}

      <BarraFiltros
        buscador={{ valor: p.busqueda, etiqueta: 'Buscar por número, referencia o proveedor', alCambiar: p.alBuscar }}
        filtros={[
          {
            id: 'estado',
            etiqueta: 'Estado',
            valor: p.filtros.estado,
            opciones: [{ valor: '', label: 'Estado: todos' }, { valor: 'por_recibir', label: 'Por recibir' }, ...ESTADOS_ORDEN],
          },
          { id: 'proveedor', etiqueta: 'Proveedor', valor: p.filtros.proveedor, opciones: [{ valor: '', label: 'Proveedor: todos' }, ...proveedores] },
        ]}
        alCambiar={(id, v) => p.alFiltrar({ [id]: v })}
        alLimpiar={p.alLimpiar}
      />
      <Fechas desde={p.filtros.desde} hasta={p.filtros.hasta} alCambiar={p.alFiltrar} />

      {p.ordenes === null ? (
        <SkeletonLista n={6} avatar={false} lineas={2} />
      ) : p.ordenes.length === 0 ? (
        p.error ? (
          <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
        ) : filtrosActivos(p.filtros) > 0 ? (
          <EstadoVacio
            causa="No hay órdenes con estos filtros."
            accion={
              <button type="button" className="btn-ghost" onClick={p.alLimpiar}>
                Quitar filtros
              </button>
            }
          />
        ) : (
          <EstadoVacio
            causa="Todavía no hay órdenes de compra."
            accion={
              p.puedeEditar ? (
                <button type="button" className="btn-ghost" onClick={p.alNueva}>
                  Nueva orden
                </button>
              ) : undefined
            }
          />
        )
      ) : (
        <>
          <p className="small muted">{cuantas(p.total, 'orden', 'órdenes')}</p>
          <div className="table-scroll com-tabla">
            <table className="table">
              <thead>
                <tr>
                  <th scope="col">Número</th>
                  <th scope="col">Fecha</th>
                  <th scope="col">Proveedor</th>
                  <th scope="col">Entrega</th>
                  <th scope="col" className="com-num">Total</th>
                  <th scope="col">Estado</th>
                  <th scope="col" className="com-num">Recibido</th>
                </tr>
              </thead>
              <tbody>
                {p.ordenes.map((o) => (
                  <tr
                    key={o.id}
                    className="com-fila"
                    onClick={(e) => {
                      // El enlace del número ya navega; aquí, el resto de la fila
                      if (!(e.target as HTMLElement).closest('a')) navigate(`/compras/ordenes/${o.id}`)
                    }}
                  >
                    <td className="com-codigo">{enlace(o)}</td>
                    <td className="com-codigo">{o.fecha}</td>
                    <td>{o.tercero_nombre}</td>
                    <td className="com-codigo">{o.fecha_entrega ?? '—'}</td>
                    <td className="com-num">{dinero(o.total, o.total_moneda)}</td>
                    <td>{nombreEstadoOrden(o.estado)}</td>
                    <td className="com-num">{avance(o)}</td>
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
                  <span>{o.tercero_nombre}</span>
                </div>
                <div className="com-linea small muted">
                  <span className="com-codigo">{o.fecha}</span>
                  <span>{dinero(o.total, o.total_moneda)}</span>
                </div>
                <div className="small">{nombreEstadoOrden(o.estado)}</div>
              </li>
            ))}
          </ul>
          <Mas visible={p.ordenes.length < p.total} alCargarMas={p.alCargarMas} />
        </>
      )}
    </div>
  )
}

export default function Ordenes() {
  const puede = usePermisos()
  const navigate = useNavigate()
  const hoy = useHoy()
  const moneda = useInstalacion().instalacion?.moneda_base ?? ''
  const [params, setParams] = useSearchParams()
  const filtros = ordenesDesde(params)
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
  const [nueva, setNueva] = useState(false)
  const lista = useLista<OrdenDeLista>(aParametros(filtros).toString(), (desde) => buscarOrdenes(filtros, desde, PAGINA))
  const filtrosActuales = useRef(filtros)
  filtrosActuales.current = filtros
  const cambiar = (f: FiltrosOrdenes) => setParams(aParametros(f), { replace: true })

  const [conteos, setConteos] = useState<Conteos | null>(null)
  const [errorConteos, setErrorConteos] = useState<string | null>(null)
  const contar = useCallback(() => {
    contarOrdenes().then(
      (c) => {
        setConteos(c)
        setErrorConteos(null)
      },
      (e) => setErrorConteos(traducirError(e)),
    )
  }, [])
  useEffect(contar, [contar])

  const [proveedores, setProveedores] = useState<{ id: string; nombre: string }[]>([])
  useEffect(() => {
    // Sin la lista, el filtro de proveedor queda solo con «todos»
    listarProveedores().then(setProveedores, () => setProveedores([]))
  }, [])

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
    <>
      <OrdenesVista
        ordenes={lista.filas}
        total={lista.total}
        conteos={conteos}
        errorConteos={errorConteos}
        filtros={filtros}
        busqueda={busqueda}
        proveedores={proveedores}
        puedeEditar={puede.editar}
        puedeAprobar={puede.aprobar}
        error={lista.error}
        alBuscar={setBusqueda}
        alFiltrar={(c) => cambiar({ ...filtros, ...c })}
        alLimpiar={() => {
          setBusqueda('')
          cambiar(ORDENES_VACIOS)
        }}
        alReintentar={() => {
          lista.recargar()
          contar()
        }}
        alNueva={() => setNueva(true)}
        alCargarMas={lista.cargarMas}
      />
      {nueva && puede.editar && (
        <FormOrden orden={null} hoy={hoy} moneda={moneda} onClose={() => setNueva(false)} onGuardado={(o) => navigate(`/compras/ordenes/${o.id}`)} />
      )}
    </>
  )
}
