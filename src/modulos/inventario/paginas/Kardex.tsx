import { useCallback, useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useParams, useSearchParams } from 'react-router'
import BarraFiltros from '../../../components/BarraFiltros'
import CabeceraPagina from '../../../components/CabeceraPagina'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import Pestanas, { PanelPestana } from '../../../components/Pestanas'
import Resumen from '../../../components/Resumen'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { useAvisos } from '../../../context/AvisosContext'
import { esUuid } from '../../productos/lib/filtros'
import { leerDecimal } from '../../productos/lib/numeros'
import type { Unidad } from '../../productos/lib/tipos'
import { useCatalogos } from '../../productos/paginas/useCatalogos'
import { fmtCant, paraCampo, sumar } from '../lib/cantidades'
import {
  buscarSaldos,
  guardarNivel,
  leerCostoProducto,
  leerKardex,
  leerNiveles,
  leerProductoBasico,
  traducirError,
  type CostoProducto,
} from '../lib/datos'
import { filasKardex, PAGINA_EXPORTAR, todosLosMovimientos } from '../lib/exportador'
import { aParametros, filtrosActivos, KARDEX_VACIOS, kardexDesde, parametrosSaldos, type FiltrosKardex } from '../lib/filtros'
import { nombreTipoDocumento, nombreUbicacion, type Bodega, type Movimiento, type Nivel, type ProductoBasico } from '../lib/tipos'
import { cortoUnidad, decimalesDe, Fechas, fmtCosto, Mas, opcionesBodega, Secciones, useBodegas, useHoy } from './comun'
import Exportar from './Exportar'

const PAGINA = 100
const NO_EXISTE = 'Ese producto no existe.'
const ID_BASE = 'inv-kardex'

export type PestanaKardex = 'movimientos' | 'niveles'
const PESTANAS: { id: PestanaKardex; label: string }[] = [
  { id: 'movimientos', label: 'Movimientos' },
  { id: 'niveles', label: 'Niveles' },
]

export function MovimientosVista({
  movimientos,
  filtros,
  bodegas,
  decimales,
  verCostos,
  hayMas,
  error,
  alFiltrar,
  alLimpiar,
  alReintentar,
  alCargarMas,
}: {
  movimientos: Movimiento[] | null
  filtros: FiltrosKardex
  bodegas: Bodega[]
  decimales: number
  verCostos: boolean
  hayMas: boolean
  error?: string | null
  alFiltrar: (c: Partial<FiltrosKardex>) => void
  alLimpiar: () => void
  alReintentar: () => void
  alCargarMas: () => void
}) {
  const cant = (n: Movimiento['entra']) => (n === null || Number(n) === 0 ? '—' : fmtCant(n, decimales))
  const documento = (m: Movimiento) => (
    <>
      <Link to={`/inventario/documentos/${m.documento_id}`}>{m.documento_numero ?? nombreTipoDocumento(m.documento_tipo)}</Link>{' '}
      <span className="small muted">{nombreTipoDocumento(m.documento_tipo)}</span>
      {m.revierte_id !== null && <span className="inv-marca">Reverso</span>}
    </>
  )
  return (
    <>
      <BarraFiltros
        filtros={[{ id: 'bodega', etiqueta: 'Bodega', valor: filtros.bodega, opciones: opcionesBodega(bodegas) }]}
        alCambiar={(_, v) => alFiltrar({ bodega: v })}
        alLimpiar={alLimpiar}
      />
      <Fechas desde={filtros.desde} hasta={filtros.hasta} alCambiar={alFiltrar} />
      {movimientos === null ? (
        <SkeletonLineas n={6} />
      ) : movimientos.length === 0 ? (
        error ? (
          <ErrorCarga causa={error} alReintentar={alReintentar} />
        ) : filtrosActivos(filtros) > 0 ? (
          <EstadoVacio
            causa="No hay movimientos con estos filtros."
            accion={
              <button type="button" className="btn-ghost" onClick={alLimpiar}>
                Quitar filtros
              </button>
            }
          />
        ) : (
          <EstadoVacio causa="El producto no tiene movimientos." />
        )
      ) : (
        <>
          <div className="table-scroll inv-tabla">
            <table className="table">
              <thead>
                <tr>
                  <th scope="col">Fecha</th>
                  <th scope="col">Documento</th>
                  <th scope="col">Desde</th>
                  <th scope="col">Hacia</th>
                  <th scope="col">Lote</th>
                  <th scope="col" className="inv-num">Entra</th>
                  <th scope="col" className="inv-num">Sale</th>
                  <th scope="col" className="inv-num">Saldo</th>
                  {verCostos && <th scope="col" className="inv-num">Costo unitario</th>}
                  {verCostos && <th scope="col" className="inv-num">Valor</th>}
                  {verCostos && <th scope="col" className="inv-num">Costo promedio</th>}
                </tr>
              </thead>
              <tbody>
                {movimientos.map((m) => (
                  <tr key={m.movimiento_id}>
                    <td className="inv-codigo">{m.fecha}</td>
                    <td>{documento(m)}</td>
                    <td>{nombreUbicacion(m.desde_codigo)}</td>
                    <td>{nombreUbicacion(m.hacia_codigo)}</td>
                    <td className="inv-codigo">{m.lote_codigo ?? '—'}</td>
                    <td className="inv-num">{cant(m.entra)}</td>
                    <td className="inv-num">{cant(m.sale)}</td>
                    <td className="inv-num">{fmtCant(m.cantidad_acumulada, decimales)}</td>
                    {verCostos && <td className="inv-num">{fmtCosto(m.costo_unitario, m.moneda)}</td>}
                    {verCostos && <td className="inv-num">{fmtCosto(m.valor, m.moneda)}</td>}
                    {verCostos && <td className="inv-num">{fmtCosto(m.costo_promedio_despues, m.moneda)}</td>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="inv-tarjetas">
            {movimientos.map((m) => (
              <li key={m.movimiento_id} className="inv-tarjeta">
                <div className="inv-linea">
                  <span>{documento(m)}</span>
                  <span className="inv-codigo small">{m.fecha}</span>
                </div>
                <div className="inv-linea small muted">
                  <span>
                    {nombreUbicacion(m.desde_codigo)} → {nombreUbicacion(m.hacia_codigo)}
                    {m.lote_codigo ? ` · ${m.lote_codigo}` : ''}
                  </span>
                  <span className="inv-num">Saldo {fmtCant(m.cantidad_acumulada, decimales)}</span>
                </div>
                <div className="inv-linea small">
                  <span>Entra {cant(m.entra)}</span>
                  <span>Sale {cant(m.sale)}</span>
                </div>
              </li>
            ))}
          </ul>
          <Mas visible={hayMas} alCargarMas={alCargarMas} />
        </>
      )}
    </>
  )
}

function FilaNivel({
  bodega,
  nivel,
  puedeEditar,
  alGuardar,
}: {
  bodega: Bodega
  nivel: Nivel | undefined
  puedeEditar: boolean
  alGuardar: (minimo: string, maximo: string) => Promise<void>
}) {
  const guardado = { min: paraCampo(nivel?.minimo), max: paraCampo(nivel?.maximo) }
  const [f, setF] = useState(guardado)
  const [guardando, setGuardando] = useState(false)
  useEffect(() => setF({ min: guardado.min, max: guardado.max }), [guardado.min, guardado.max])
  async function enviar(e: FormEvent) {
    e.preventDefault()
    setGuardando(true)
    await alGuardar(f.min, f.max)
    setGuardando(false)
  }
  return (
    <li>
      <form className="inv-nivel" onSubmit={enviar}>
        <strong>{bodega.nombre}</strong>
        {(['min', 'max'] as const).map((k) => (
          <label key={k}>
            <span>{k === 'min' ? 'Mínimo' : 'Máximo'}</span>
            {puedeEditar ? (
              <input autoComplete="off" inputMode="decimal" maxLength={20} value={f[k]} onChange={(e) => setF((x) => ({ ...x, [k]: e.target.value }))} />
            ) : (
              <span>{guardado[k] || '—'}</span>
            )}
          </label>
        ))}
        {puedeEditar && (
          <button type="submit" className="btn-ghost" disabled={guardando || (f.min === guardado.min && f.max === guardado.max)}>
            Guardar
          </button>
        )}
      </form>
    </li>
  )
}

export function NivelesVista({
  bodegas,
  niveles,
  unidad,
  puedeEditar,
  error,
  alGuardar,
  alReintentar,
}: {
  bodegas: Bodega[]
  niveles: Nivel[] | null
  unidad: string
  puedeEditar: boolean
  error?: string | null
  alGuardar: (bodega: string, minimo: string, maximo: string) => Promise<void>
  alReintentar: () => void
}) {
  if (error) return <ErrorCarga causa={error} alReintentar={alReintentar} />
  if (niveles === null) return <SkeletonLineas n={3} />
  return (
    <>
      <p className="small muted">En {unidad}</p>
      <ul className="inv-lista">
        {bodegas
          .filter((b) => !b.archivado_en)
          .map((b) => (
            <FilaNivel
              key={b.id}
              bodega={b}
              nivel={niveles.find((n) => n.bodega_id === b.id)}
              puedeEditar={puedeEditar}
              alGuardar={(min, max) => alGuardar(b.id, min, max)}
            />
          ))}
      </ul>
    </>
  )
}

type VistaProps = {
  producto: ProductoBasico | null
  error?: string | null
  cantidad: string | null
  costo: CostoProducto | null
  unidades: Unidad[]
  verCostos: boolean
  activa: PestanaKardex
  alCambiar: (p: PestanaKardex) => void
  alExportar: () => void
  alReintentar: () => void
  children?: ReactNode
}

export function KardexVista(p: VistaProps) {
  if (!p.producto) {
    return (
      <div className="page page-inventario">
        <CabeceraPagina titulo="Kardex" pestanas={<Secciones />} />
        {p.error === NO_EXISTE ? (
          <EstadoVacio
            causa={p.error}
            accion={
              <Link to="/inventario" className="btn-ghost">
                Volver a existencias
              </Link>
            }
          />
        ) : p.error ? (
          <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
        ) : (
          <SkeletonLineas n={6} />
        )}
      </div>
    )
  }
  const base = p.producto.unidad_base
  return (
    <div className="page page-inventario">
      <CabeceraPagina
        titulo={`${p.producto.codigo} · ${p.producto.nombre}`}
        pestanas={<Pestanas pestanas={PESTANAS} activa={p.activa} onCambiar={p.alCambiar} etiqueta="Secciones del kardex" idBase={ID_BASE} />}
      >
        <Link to="/inventario" className="btn-ghost">
          Existencias
        </Link>
        <button type="button" className="btn-ghost" onClick={p.alExportar}>
          Exportar
        </button>
      </CabeceraPagina>
      <Resumen
        destacado={{
          label: 'En existencia',
          valor: p.cantidad === null ? null : `${fmtCant(p.cantidad, decimalesDe(p.unidades, base))} ${cortoUnidad(p.unidades, base)}`,
          contexto:
            p.verCostos && p.costo
              ? [
                  `Costo promedio ${fmtCosto(p.costo.costo_promedio, p.costo.costo_promedio_moneda)}`,
                  `Valor ${fmtCosto(p.costo.valor, p.costo.valor_moneda)}`,
                ]
              : [],
        }}
        cuentas={[]}
      />
      <PanelPestana idBase={ID_BASE} id={p.activa}>
        {p.children}
      </PanelPestana>
    </div>
  )
}

export default function Kardex() {
  const { id = '' } = useParams<{ id: string }>()
  const { hasPerm } = useAuth()
  const avisar = useAvisos()
  const [params, setParams] = useSearchParams()
  const filtros = kardexDesde(params)
  const clave = aParametros(filtros).toString()
  const hoy = useHoy()
  const verCostos = hasPerm('ver_costos')
  const { bodegas } = useBodegas()
  const { catalogos } = useCatalogos()
  const [producto, setProducto] = useState<ProductoBasico | null>(null)
  const [cantidad, setCantidad] = useState<string | null>(null)
  const [costo, setCosto] = useState<CostoProducto | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [movimientos, setMovimientos] = useState<Movimiento[] | null>(null)
  const [hayMas, setHayMas] = useState(false)
  const [errorMovimientos, setErrorMovimientos] = useState<string | null>(null)
  const [niveles, setNiveles] = useState<Nivel[] | null>(null)
  const [errorNiveles, setErrorNiveles] = useState<string | null>(null)
  const [activa, setActiva] = useState<PestanaKardex>('movimientos')
  const [exportando, setExportando] = useState(false)
  const seq = useRef(0)
  // Una respuesta de otro producto o de una petición anterior se descarta
  const seqProducto = useRef(0)
  const seqNiveles = useRef(0)
  const idVigente = useRef(id)
  idVigente.current = id

  const cargarProducto = useCallback(() => {
    const n = ++seqProducto.current
    const vigente = () => n === seqProducto.current
    // Sin forma de uuid no existe: no se pregunta a la base
    if (!esUuid(id)) {
      setError(NO_EXISTE)
      return
    }
    setError(null)
    leerProductoBasico(id).then(
      (p) => vigente() && setProducto(p),
      (e) => vigente() && setError((e as { code?: string }).code === 'PGRST116' ? NO_EXISTE : traducirError(e)),
    )
    // La cantidad total y el costo, si fallan, quedan en «—»
    buscarSaldos(parametrosSaldos({ conCero: true }, 0, 200, id)).then(
      (s) => vigente() && setCantidad(sumar(s.map((x) => x.cantidad))),
      () => vigente() && setCantidad(null),
    )
    if (verCostos)
      leerCostoProducto(id).then(
        (c) => vigente() && setCosto(c),
        () => vigente() && setCosto(null),
      )
  }, [id, verCostos])

  const cargarNiveles = useCallback(() => {
    // Un guardado puede terminar cuando ya se está viendo otro producto
    if (!esUuid(id) || id !== idVigente.current) return
    const n = ++seqNiveles.current
    leerNiveles(id).then(
      (filas) => {
        if (n !== seqNiveles.current) return
        setNiveles(filas)
        setErrorNiveles(null)
      },
      (e) => {
        if (n === seqNiveles.current) setErrorNiveles(traducirError(e))
      },
    )
  }, [id])

  useEffect(() => {
    setProducto(null)
    setCantidad(null)
    setCosto(null)
    setNiveles(null)
    setErrorNiveles(null)
    setActiva('movimientos')
    cargarProducto()
    cargarNiveles()
  }, [cargarProducto, cargarNiveles])

  function pagina(anteriores: Movimiento[]) {
    const n = anteriores.length ? seq.current : ++seq.current
    if (!anteriores.length) setMovimientos(null)
    setErrorMovimientos(null)
    leerKardex(id, filtros, PAGINA, anteriores[anteriores.length - 1]?.movimiento_id ?? null).then(
      (filas) => {
        if (n !== seq.current) return
        setMovimientos([...anteriores, ...filas])
        setHayMas(filas.length === PAGINA)
      },
      (e) => {
        if (n !== seq.current) return
        if (anteriores.length) avisar(traducirError(e), 'error')
        else {
          setMovimientos([])
          setHayMas(false)
          setErrorMovimientos(traducirError(e))
        }
      },
    )
  }

  useEffect(() => {
    if (esUuid(id)) pagina([])
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [id, clave])

  const cambiar = (f: FiltrosKardex) => setParams(aParametros(f), { replace: true })

  return (
    <>
      <KardexVista
        producto={producto}
        error={error}
        cantidad={cantidad}
        costo={costo}
        unidades={catalogos.unidades}
        verCostos={verCostos}
        activa={activa}
        alCambiar={setActiva}
        alExportar={() => setExportando(true)}
        alReintentar={() => {
          cargarProducto()
          pagina([])
        }}
      >
        {producto &&
          (activa === 'movimientos' ? (
            <MovimientosVista
              movimientos={movimientos}
              filtros={filtros}
              bodegas={bodegas}
              decimales={decimalesDe(catalogos.unidades, producto.unidad_base)}
              verCostos={verCostos}
              hayMas={hayMas}
              error={errorMovimientos}
              alFiltrar={(c) => cambiar({ ...filtros, ...c })}
              alLimpiar={() => cambiar(KARDEX_VACIOS)}
              alReintentar={() => pagina([])}
              alCargarMas={() => pagina(movimientos ?? [])}
            />
          ) : (
            <NivelesVista
              bodegas={bodegas}
              niveles={niveles}
              unidad={cortoUnidad(catalogos.unidades, producto.unidad_base)}
              puedeEditar={hasPerm('edit_inventario')}
              error={errorNiveles}
              alReintentar={cargarNiveles}
              alGuardar={async (bodega, min, max) => {
                const leer = (t: string) => (t.trim() === '' ? null : leerDecimal(t, ','))
                const minimo = leer(min)
                const maximo = leer(max)
                const malo = (t: string, n: string | null) => t.trim() !== '' && (n === null || n.startsWith('-'))
                if (malo(min, minimo) || malo(max, maximo)) {
                  avisar('Escribe cero o más.', 'error')
                  return
                }
                if (minimo !== null && maximo !== null && Number(maximo) < Number(minimo)) {
                  avisar('El máximo no puede ser menor que el mínimo.', 'error')
                  return
                }
                try {
                  const existe = !!niveles?.some((n) => n.bodega_id === bodega)
                  await guardarNivel(existe, { producto_id: id, bodega_id: bodega, minimo, maximo })
                  avisar('Nivel guardado')
                  cargarNiveles()
                } catch (e) {
                  avisar(traducirError(e, { entidad: 'nivel' }), 'error')
                }
              }}
            />
          ))}
      </KardexVista>
      {exportando && producto && (
        <Exportar
          titulo="Exportar kardex"
          archivo={`kardex-${producto.codigo.replace(/\//g, '-')}-${hoy}.csv`}
          generar={async () =>
            filasKardex(await todosLosMovimientos((despues) => leerKardex(id, filtros, PAGINA_EXPORTAR, despues)), verCostos)
          }
          onClose={() => setExportando(false)}
        />
      )}
    </>
  )
}
