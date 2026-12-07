import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import BarraFiltros from '../../../components/BarraFiltros'
import CabeceraPagina from '../../../components/CabeceraPagina'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLista } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { aplanar, opcionesArbol } from '../../productos/lib/categorias'
import type { Categoria, Unidad } from '../../productos/lib/tipos'
import { useCatalogos } from '../../productos/paginas/useCatalogos'
import { fmtCant } from '../lib/cantidades'
import { buscarSaldos } from '../lib/datos'
import { filasSaldos, PAGINA_EXPORTAR, todosLosSaldos } from '../lib/exportador'
import { aParametros, filtrosActivos, parametrosSaldos, SALDOS_VACIOS, saldosDesde, type FiltrosSaldos } from '../lib/filtros'
import type { Bodega, Saldo } from '../lib/tipos'
import { cortoUnidad, decimalesDe, fmtCosto, Mas, opcionesBodega, Secciones, useBodegas, useHoy, useLista } from './comun'
import { DialogoDocumento } from './Documentos'
import Exportar from './Exportar'
import ImportarSaldos from './ImportarSaldos'

const PAGINA = 50

const NIVEL = { bajo: 'Bajo el mínimo', sobre: 'Sobre el máximo' } as const

type VistaProps = {
  saldos: Saldo[] | null
  total: number
  filtros: FiltrosSaldos
  busqueda: string
  bodegas: Bodega[]
  categorias: Categoria[]
  unidades: Unidad[]
  puedeEditar: boolean
  verCostos: boolean
  // Sin las bodegas no hay con qué crear ni importar
  sinBodegas?: boolean
  error?: string | null
  alBuscar: (q: string) => void
  alFiltrar: (id: string, valor: string) => void
  alLimpiar: () => void
  alReintentar: () => void
  alNuevo: () => void
  alImportar: () => void
  alExportar: () => void
  alCargarMas: () => void
}

export function SaldosVista(p: VistaProps) {
  const porLote = p.filtros.porLote
  const cant = (s: Saldo, n: Saldo['cantidad'] | null) => fmtCant(n, decimalesDe(p.unidades, s.unidad_base))
  const kardex = (s: Saldo) => `/inventario/productos/${s.producto_id}?bodega=${s.bodega_id}`
  const marca = (s: Saldo) => s.nivel && <span className="inv-marca">{NIVEL[s.nivel]}</span>
  const clave = (s: Saldo) => `${s.producto_id}|${s.bodega_id}|${s.lote_id ?? ''}`
  return (
    <div className="page page-inventario">
      <CabeceraPagina titulo="Existencias" pestanas={<Secciones />}>
        {p.puedeEditar && (
          <button type="button" className="btn-ghost" disabled={p.sinBodegas} onClick={p.alImportar}>
            Importar saldos iniciales
          </button>
        )}
        <button type="button" className="btn-ghost" onClick={p.alExportar}>
          Exportar
        </button>
        {p.puedeEditar && (
          <button type="button" className="btn-primary" disabled={p.sinBodegas} onClick={p.alNuevo}>
            Nuevo documento
          </button>
        )}
      </CabeceraPagina>

      <BarraFiltros
        buscador={{ valor: p.busqueda, etiqueta: 'Buscar por código o nombre', alCambiar: p.alBuscar }}
        filtros={[
          { id: 'bodega', etiqueta: 'Bodega', valor: p.filtros.bodega, opciones: opcionesBodega(p.bodegas) },
          { id: 'categoria', etiqueta: 'Categoría', valor: p.filtros.categoria, opciones: [{ valor: '', label: 'Categoría: todas' }, ...opcionesArbol(aplanar(p.categorias))] },
          { id: 'porLote', etiqueta: 'Por lote', valor: porLote ? '1' : '', opciones: [{ valor: '', label: 'Por bodega' }, { valor: '1', label: 'Por lote' }] },
          { id: 'nivel', etiqueta: 'Nivel', valor: p.filtros.nivel, opciones: [{ valor: '', label: 'Nivel: todos' }, { valor: 'bajo', label: NIVEL.bajo }, { valor: 'sobre', label: NIVEL.sobre }] },
          { id: 'conCero', etiqueta: 'Con cero', valor: p.filtros.conCero ? '1' : '', opciones: [{ valor: '', label: 'Sin saldos en cero' }, { valor: '1', label: 'Con cero' }] },
        ]}
        alCambiar={p.alFiltrar}
        alLimpiar={p.alLimpiar}
      />

      {p.saldos === null ? (
        <SkeletonLista n={6} avatar={false} lineas={2} />
      ) : p.saldos.length === 0 ? (
        p.error ? (
          <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
        ) : filtrosActivos(p.filtros) > 0 ? (
          <EstadoVacio
            causa="No hay existencias con estos filtros."
            accion={
              <button type="button" className="btn-ghost" onClick={p.alLimpiar}>
                Quitar filtros
              </button>
            }
          />
        ) : (
          <EstadoVacio
            causa="Todavía no hay existencias."
            accion={
              p.puedeEditar ? (
                <button type="button" className="btn-ghost" disabled={p.sinBodegas} onClick={p.alNuevo}>
                  Nuevo documento
                </button>
              ) : undefined
            }
          />
        )
      ) : (
        <>
          <p className="small muted">{p.total.toLocaleString('es-CO')} {p.total === 1 ? 'fila' : 'filas'}</p>
          <div className="table-scroll inv-tabla">
            <table className="table">
              <thead>
                <tr>
                  <th scope="col">Código</th>
                  <th scope="col">Producto</th>
                  <th scope="col">Bodega</th>
                  {porLote && <th scope="col">Lote</th>}
                  {porLote && <th scope="col">Vence</th>}
                  <th scope="col" className="inv-num">Cantidad</th>
                  <th scope="col" className="inv-num">Mínimo</th>
                  <th scope="col" className="inv-num">Máximo</th>
                  <th scope="col">Nivel</th>
                  {p.verCostos && <th scope="col" className="inv-num">Costo promedio</th>}
                  {p.verCostos && <th scope="col" className="inv-num">Valor</th>}
                </tr>
              </thead>
              <tbody>
                {p.saldos.map((s) => (
                  <tr key={clave(s)}>
                    <td className="inv-codigo">{s.producto_codigo}</td>
                    <td>
                      <Link to={kardex(s)}>{s.producto_nombre}</Link>
                    </td>
                    <td>{s.bodega_nombre}</td>
                    {porLote && <td className="inv-codigo">{s.lote_codigo ?? '—'}</td>}
                    {porLote && <td className="inv-codigo">{s.vencimiento ?? '—'}</td>}
                    <td className="inv-num">
                      {cant(s, s.cantidad)} {cortoUnidad(p.unidades, s.unidad_base)}
                    </td>
                    <td className="inv-num">{cant(s, s.minimo)}</td>
                    <td className="inv-num">{cant(s, s.maximo)}</td>
                    <td>{marca(s)}</td>
                    {p.verCostos && <td className="inv-num">{fmtCosto(s.costo_promedio, s.moneda)}</td>}
                    {p.verCostos && <td className="inv-num">{fmtCosto(s.valor, s.moneda)}</td>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="inv-tarjetas">
            {p.saldos.map((s) => (
              <li key={clave(s)} className="inv-tarjeta">
                <div className="inv-linea">
                  <Link to={kardex(s)}>{s.producto_nombre}</Link>
                  <span className="inv-codigo small">{s.producto_codigo}</span>
                </div>
                <div className="inv-linea small muted">
                  <span>
                    {s.bodega_nombre}
                    {s.lote_codigo ? ` · ${s.lote_codigo}` : ''}
                  </span>
                  <span className="inv-num">
                    {cant(s, s.cantidad)} {cortoUnidad(p.unidades, s.unidad_base)}
                  </span>
                </div>
                {marca(s)}
              </li>
            ))}
          </ul>
          <Mas visible={p.saldos.length < p.total} alCargarMas={p.alCargarMas} />
        </>
      )}
    </div>
  )
}

export default function Saldos() {
  const { hasPerm } = useAuth()
  const navigate = useNavigate()
  const [params, setParams] = useSearchParams()
  const filtros = saldosDesde(params)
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
  const [dialogo, setDialogo] = useState<'nuevo' | 'importar' | 'exportar' | null>(null)
  const { bodegas, cargadas, error: errorBodegas, recargar: recargarBodegas } = useBodegas()
  const { catalogos, cargados } = useCatalogos()
  const hoy = useHoy()
  const puedeEditar = hasPerm('edit_inventario')
  const verCostos = hasPerm('ver_costos')
  const lista = useLista<Saldo>(aParametros(filtros).toString(), async (desde) => {
    const filas = await buscarSaldos(parametrosSaldos(filtros, desde, PAGINA))
    return { filas, total: Number(filas[0]?.total ?? 0) }
  })
  const filtrosActuales = useRef(filtros)
  filtrosActuales.current = filtros
  const cambiar = (f: FiltrosSaldos) => setParams(aParametros(f), { replace: true })

  // Búsqueda con espera de 200 ms antes de ir a la URL
  useEffect(() => {
    if (busqueda === filtros.q) return
    const t = setTimeout(() => { qEnviada.current = busqueda; cambiar({ ...filtrosActuales.current, q: busqueda }) }, 200)
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [busqueda])

  return (
    <>
      <SaldosVista
        saldos={lista.filas}
        total={lista.total}
        filtros={filtros}
        busqueda={busqueda}
        bodegas={bodegas}
        categorias={catalogos.categorias}
        unidades={catalogos.unidades}
        puedeEditar={puedeEditar}
        verCostos={verCostos}
        sinBodegas={!cargadas}
        error={lista.error ?? errorBodegas}
        alBuscar={setBusqueda}
        alFiltrar={(id, v) => cambiar({ ...filtros, [id]: id === 'porLote' || id === 'conCero' ? v === '1' : v })}
        alLimpiar={() => {
          setBusqueda('')
          cambiar(SALDOS_VACIOS)
        }}
        alReintentar={() => {
          lista.recargar()
          void recargarBodegas()
        }}
        alNuevo={() => setDialogo('nuevo')}
        alImportar={() => setDialogo('importar')}
        alExportar={() => setDialogo('exportar')}
        alCargarMas={lista.cargarMas}
      />
      {dialogo === 'nuevo' && puedeEditar && cargadas && (
        <DialogoDocumento
          documento={null}
          bodegas={bodegas}
          hoy={hoy}
          onClose={() => setDialogo(null)}
          onGuardado={(d) => navigate(`/inventario/documentos/${d.id}`)}
        />
      )}
      {dialogo === 'importar' && puedeEditar && cargadas && cargados && (
        <ImportarSaldos
          bodegas={bodegas}
          unidades={catalogos.unidades}
          verCostos={verCostos}
          hoy={hoy}
          onClose={() => {
            setDialogo(null)
            lista.recargar()
          }}
        />
      )}
      {dialogo === 'exportar' && (
        <Exportar
          titulo="Exportar saldos"
          archivo={`existencias-${hoy}.csv`}
          generar={async () =>
            filasSaldos(await todosLosSaldos((desde) => buscarSaldos(parametrosSaldos(filtros, desde, PAGINA_EXPORTAR))), verCostos)
          }
          onClose={() => setDialogo(null)}
        />
      )}
    </>
  )
}
