import { useCallback, useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import CabeceraPagina from '../../../components/CabeceraPagina'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { useAvisos } from '../../../context/AvisosContext'
import { useInstalacion } from '../../../context/InstalacionContext'
import { useConfirmar } from '../../../lib/confirmar'
import { puedeVerModulo } from '../../../lib/modulos'
import { leerPersonas, type Persona } from '../../productos/lib/datos'
import { esUuid } from '../../productos/lib/filtros'
import { leerDecimal } from '../../productos/lib/numeros'
import type { Unidad } from '../../productos/lib/tipos'
import { useCatalogos } from '../../productos/paginas/useCatalogos'
import { fmtCant, paraCampo } from '../lib/cantidades'
import { agruparConteo, enOrden, lineasConSaldo, pendientes, resumenPublicacion, type FilaResumen } from '../lib/conteo'
import {
  actualizarSaldosConteo,
  anularDocumento,
  borrarDocumento,
  borrarLinea,
  buscarSaldos,
  codigosSenalados,
  crearLineas,
  editarLinea,
  esConflicto,
  leerCostosLineas,
  leerDocumento,
  leerLineas,
  leerProductosBasicos,
  publicarDocumento,
  traducirError,
} from '../lib/datos'
import { PAGINA_EXPORTAR, todosLosSaldos } from '../lib/exportador'
import { parametrosSaldos } from '../lib/filtros'
import { nombreEstado, nombreTipoDocumento, TOPE_LINEAS, type Bodega, type CostoLinea, type Documento, type Linea, type ProductoBasico } from '../lib/tipos'
import { cortoUnidad, decimalesDe, fmtCosto, fmtFechaHora, nombreBodega, Secciones, useBodegas, useHoy } from './comun'
import DialogoLinea from './DialogoLinea'
import { DialogoDocumento } from './Documentos'

const NO_EXISTE = 'Ese documento no existe.'

/** Lo contado, escrito en la propia línea; vaciarlo la deja pendiente. */
function Contada({ linea, alContar }: { linea: Linea; alContar: (l: Linea, texto: string) => void }) {
  const guardado = linea.contada ? paraCampo(linea.cantidad) : ''
  const [texto, setTexto] = useState(guardado)
  useEffect(() => setTexto(guardado), [guardado, linea.updated_at])
  return (
    <input
      autoComplete="off"
      className="inv-contada"
      inputMode="decimal"
      maxLength={20}
      aria-label={`Contada de ${linea.producto_codigo}${linea.lote_codigo ? ` ${linea.lote_codigo}` : ''}`}
      value={texto}
      onChange={(e) => setTexto(e.target.value)}
      onBlur={() => texto.trim() !== guardado && alContar(linea, texto.trim())}
      onKeyDown={(e) => e.key === 'Enter' && e.currentTarget.blur()}
    />
  )
}

const conSigno = (n: string, decimales: number) => (n.startsWith('-') || n === '0' ? '' : '+') + fmtCant(n, decimales)

type VistaProps = {
  documento: Documento | null
  error?: string | null
  lineas: Linea[] | null
  costos: CostoLinea[]
  productos: ProductoBasico[]
  bodegas: Bodega[]
  unidades: Unidad[]
  personas: Persona[]
  puedeEditar: boolean
  puedePublicar: boolean
  verCostos: boolean
  // Ve Compras: un documento nacido de una recepción enlaza a ella
  verCompras?: boolean
  aviso?: string | null
  // Códigos de producto que causaron el último error
  senalados?: string[]
  ocupado?: boolean
  alReintentar: () => void
  alEditar: () => void
  alBorrar: () => void
  alPublicar: () => void
  alAnular: () => void
  alNuevaLinea: () => void
  alEditarLinea: (l: Linea) => void
  alQuitarLinea: (l: Linea) => void
  alContar: (l: Linea, texto: string) => void
  alAnadirConSaldo: () => void
  alActualizarSaldos: () => void
}

export function DocumentoVista(p: VistaProps) {
  const d = p.documento
  if (!d) {
    return (
      <div className="page page-inventario">
        <CabeceraPagina titulo="Documento" pestanas={<Secciones />} />
        {p.error === NO_EXISTE ? (
          <EstadoVacio
            causa={p.error}
            accion={
              <Link to="/inventario/documentos" className="btn-ghost">
                Volver a documentos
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

  const borrador = d.estado === 'borrador'
  const editable = borrador && p.puedeEditar
  const conteo = d.tipo === 'conteo'
  const lineas = enOrden(p.lineas ?? [])
  const sinContar = conteo ? pendientes(lineas) : 0
  const producto = (l: Linea) => p.productos.find((x) => x.id === l.producto_id)
  const conLote = lineas.some((l) => l.lote_codigo !== null || (producto(l)?.seguimiento ?? 'ninguno') !== 'ninguno')
  const conCosto = p.verCostos && (d.tipo === 'entrada' || conteo)
  const grupos = conteo ? agruparConteo(lineas) : []
  const persona = (id: string | null) => p.personas.find((x) => x.id === id)?.nombre ?? '—'

  const costo = (l: Linea): ReactNode => {
    const c = p.costos.find((x) => x.linea_id === l.id)
    if (!c) return '—'
    if (c.unidad !== l.unidad || c.producto_id !== l.producto_id) return <span className="inv-marca">Revisar costo</span>
    return fmtCosto(c.costo_unitario, c.costo_unitario_moneda)
  }

  const diferencia = (l: Linea): ReactNode => {
    const g = grupos.find((x) => x.lineas.includes(l.id))
    if (!g || g.diferencia === null) return '—'
    const decimales = decimalesDe(p.unidades, producto(l)?.unidad_base ?? l.unidad)
    return g.lineas.length > 1 ? `${conSigno(g.diferencia, decimales)} (suma ${fmtCant(g.contado, decimales)})` : conSigno(g.diferencia, decimales)
  }

  const datos: [string, ReactNode][] = [
    ['Estado', nombreEstado(d.estado)],
    ['Fecha', d.fecha],
    [d.tipo === 'traslado' ? 'Bodega de origen' : 'Bodega', nombreBodega(p.bodegas, d.bodega_id)],
    ...(d.tipo === 'traslado' ? ([['Bodega de destino', nombreBodega(p.bodegas, d.bodega_destino_id)]] as [string, ReactNode][]) : []),
    ['Referencia', d.referencia],
    ['Notas', d.notas],
    ...(d.publicado_en ? ([['Publicado por', `${persona(d.publicado_por)} · ${fmtFechaHora(d.publicado_en)}`]] as [string, ReactNode][]) : []),
    ...(d.anulado_en
      ? ([
          ['Anulado por', `${persona(d.anulado_por)} · ${fmtFechaHora(d.anulado_en)}`],
          ['Motivo', d.anulacion_motivo],
        ] as [string, ReactNode][])
      : []),
  ]

  return (
    <div className="page page-inventario">
      <CabeceraPagina titulo={`${nombreTipoDocumento(d.tipo)} · ${d.numero ?? 'borrador'}`} pestanas={<Secciones />}>
        {editable && (
          <>
            <button type="button" className="btn-ghost" onClick={p.alEditar}>
              Editar
            </button>
            <button type="button" className="btn-ghost btn-danger" disabled={p.ocupado} onClick={p.alBorrar}>
              Borrar borrador
            </button>
          </>
        )}
        {borrador && p.puedePublicar && (
          <button type="button" className="btn-primary" disabled={p.ocupado || lineas.length === 0 || sinContar > 0} onClick={p.alPublicar}>
            Publicar
          </button>
        )}
        {d.estado === 'publicado' && p.puedePublicar && d.origen === 'manual' && (
          <button type="button" className="btn-ghost btn-danger" disabled={p.ocupado} onClick={p.alAnular}>
            Anular
          </button>
        )}
        {d.origen === 'compras' && d.origen_id && p.verCompras && (
          <Link to={`/compras/recepciones/${d.origen_id}`} className="btn-ghost">
            Ver recepción
          </Link>
        )}
      </CabeceraPagina>

      <dl className="inv-datos">
        {datos.map(([k, v]) => (
          <div key={k} style={{ display: 'contents' }}>
            <dt>{k}</dt>
            <dd>{v || '—'}</dd>
          </div>
        ))}
      </dl>

      {p.aviso && (
        <p className="error" role="alert">
          {p.aviso}
        </p>
      )}

      {editable && (
        <div className="inv-acciones">
          <button type="button" className="btn-ghost" disabled={p.lineas === null || lineas.length >= TOPE_LINEAS} onClick={p.alNuevaLinea}>
            Añadir línea
          </button>
          {conteo && (
            <>
              <button type="button" className="btn-ghost" disabled={p.ocupado || p.lineas === null} onClick={p.alAnadirConSaldo}>
                Añadir productos con saldo
              </button>
              <button type="button" className="btn-ghost" disabled={p.ocupado || lineas.length === 0} onClick={p.alActualizarSaldos}>
                Actualizar saldos del conteo
              </button>
            </>
          )}
        </div>
      )}

      {p.lineas === null ? (
        p.error ? (
          <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
        ) : (
          <SkeletonLineas n={4} />
        )
      ) : lineas.length === 0 ? (
        <EstadoVacio causa="El documento no tiene líneas." />
      ) : (
        <>
          <p className="small muted">
            {lineas.length} {lineas.length === 1 ? 'línea' : 'líneas'}{sinContar > 0 ? ` · ${sinContar} sin contar` : ''}
          </p>
          <table className="table inv-lineas">
            <thead>
              <tr>
                <th scope="col">Producto</th>
                <th scope="col">Unidad</th>
                {conteo ? (
                  <>
                    <th scope="col" className="inv-num">En sistema</th>
                    <th scope="col" className="inv-num">Contada</th>
                    <th scope="col" className="inv-num">Diferencia</th>
                  </>
                ) : (
                  <th scope="col" className="inv-num">Cantidad</th>
                )}
                {conLote && <th scope="col">Lote o serie</th>}
                {conLote && <th scope="col">Vence</th>}
                {conCosto && <th scope="col" className="inv-num">Costo unitario</th>}
                {editable && <th scope="col">Acciones</th>}
              </tr>
            </thead>
            <tbody>
              {lineas.map((l) => {
                const base = producto(l)?.unidad_base ?? l.unidad
                return (
                  <tr key={l.id} className={p.senalados?.includes(l.producto_codigo) ? 'inv-fila-error' : undefined}>
                    <td data-label="Producto">
                      {borrador ? (
                        <span>
                          {l.producto_codigo} · {l.producto_nombre}
                        </span>
                      ) : (
                        <Link to={`/inventario/productos/${l.producto_id}`}>
                          {l.producto_codigo} · {l.producto_nombre}
                        </Link>
                      )}
                    </td>
                    <td data-label="Unidad">{cortoUnidad(p.unidades, l.unidad)}</td>
                    {conteo ? (
                      <>
                        <td data-label="En sistema" className="inv-num">
                          {fmtCant(l.cantidad_sistema, decimalesDe(p.unidades, base))} {cortoUnidad(p.unidades, base)}
                        </td>
                        <td data-label="Contada" className="inv-num">
                          {editable ? <Contada linea={l} alContar={p.alContar} /> : l.contada ? fmtCant(l.cantidad, decimalesDe(p.unidades, l.unidad)) : '—'}
                          {!l.contada && <span className="inv-marca">Pendiente</span>}
                        </td>
                        <td data-label="Diferencia" className="inv-num">
                          {diferencia(l)}
                        </td>
                      </>
                    ) : (
                      <td data-label="Cantidad" className="inv-num">
                        {fmtCant(l.cantidad, decimalesDe(p.unidades, l.unidad))}
                      </td>
                    )}
                    {conLote && <td data-label="Lote o serie">{l.lote_codigo ?? '—'}</td>}
                    {conLote && <td data-label="Vence">{l.lote_vencimiento ?? '—'}</td>}
                    {conCosto && (
                      <td data-label="Costo unitario" className="inv-num">
                        {costo(l)}
                      </td>
                    )}
                    {editable && (
                      <td data-label="Acciones" className="actions">
                        <button type="button" className="btn-ghost btn-small" onClick={() => p.alEditarLinea(l)}>
                          Editar
                        </button>
                        <button type="button" className="btn-ghost btn-small" onClick={() => p.alQuitarLinea(l)}>
                          Quitar
                        </button>
                      </td>
                    )}
                  </tr>
                )
              })}
            </tbody>
          </table>
        </>
      )}
    </div>
  )
}

/** Confirmación con lo que el documento va a mover, en unidad base. */
export function ResumenPublicacion({
  documento,
  resumen,
  productos,
  unidades,
}: {
  documento: Documento
  resumen: FilaResumen[]
  productos: ProductoBasico[]
  unidades: Unidad[]
}) {
  return (
    <div className="table-scroll">
      <table className="table">
        <thead>
          <tr>
            <th scope="col">Producto</th>
            <th scope="col" className="inv-num">{documento.tipo === 'conteo' ? 'Diferencia' : 'Cantidad'}</th>
          </tr>
        </thead>
        <tbody>
          {resumen.map((r) => {
            const base = productos.find((x) => x.id === r.producto_id)?.unidad_base ?? ''
            return (
              <tr key={r.producto_id}>
                <td>
                  {r.codigo} · {r.nombre}
                </td>
                <td className="inv-num">
                  {documento.tipo === 'conteo' ? conSigno(r.cantidad, decimalesDe(unidades, base)) : fmtCant(r.cantidad, decimalesDe(unidades, base))}{' '}
                  {cortoUnidad(unidades, base)}
                </td>
              </tr>
            )
          })}
        </tbody>
      </table>
    </div>
  )
}

function DialogoAnular({ onClose, onAnular }: { onClose: () => void; onAnular: (motivo: string) => Promise<void> }) {
  const [motivo, setMotivo] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  async function enviar(e: FormEvent) {
    e.preventDefault()
    if (motivo.trim().length < 3) {
      setError('Escribe un motivo de 3 a 300 caracteres.')
      return
    }
    setGuardando(true)
    await onAnular(motivo.trim())
  }
  return (
    <Dialogo titulo="Anular documento" onClose={onClose} onSubmit={enviar} sucio={() => motivo !== ''} guardando={guardando}>
      <div className="inv-form">
        <label>
          <span>Motivo *</span>
          <textarea autoComplete="off" required minLength={3} maxLength={300} rows={3} value={motivo} onChange={(e) => setMotivo(e.target.value)} />
        </label>
        {error && (
          <p className="error small" role="alert">
            {error}
          </p>
        )}
      </div>
      <div className="form-actions">
        <BotonCancelar />
        <button type="submit" className="btn-primary" disabled={guardando}>
          {guardando ? 'Anulando…' : 'Anular'}
        </button>
      </div>
    </Dialogo>
  )
}

type Abierto = { tipo: 'editar' | 'publicar' | 'anular' } | { tipo: 'linea'; linea: Linea | null } | null

export default function DocumentoPagina() {
  const { id = '' } = useParams<{ id: string }>()
  const { hasPerm, profile } = useAuth()
  const { activos } = useInstalacion()
  const avisar = useAvisos()
  const confirmar = useConfirmar()
  const navigate = useNavigate()
  const hoy = useHoy()
  const puedeEditar = hasPerm('edit_inventario')
  const puedePublicar = hasPerm('publicar_inventario')
  const verCostos = hasPerm('ver_costos')
  const verCompras = puedeVerModulo('compras', profile?.roles ?? null, profile?.permissions ?? null, activos)
  const { bodegas, cargadas } = useBodegas()
  const { catalogos, moneda } = useCatalogos()
  const [documento, setDocumento] = useState<Documento | null>(null)
  const [lineas, setLineas] = useState<Linea[] | null>(null)
  const [costos, setCostos] = useState<CostoLinea[]>([])
  const [productos, setProductos] = useState<ProductoBasico[]>([])
  const [personas, setPersonas] = useState<Persona[]>([])
  const [error, setError] = useState<string | null>(null)
  const [aviso, setAviso] = useState<string | null>(null)
  const [senalados, setSenalados] = useState<string[]>([])
  const [abierto, setAbierto] = useState<Abierto>(null)
  const [ocupado, setOcupado] = useState(false)
  const seq = useRef(0)
  const lineasRef = useRef(lineas)
  lineasRef.current = lineas
  // Lo contado que aún se está guardando: publicar espera a que termine
  const guardando = useRef<Promise<unknown>>(Promise.resolve())

  const cargar = useCallback(async () => {
    const n = ++seq.current
    // Sin forma de uuid no existe: no se pregunta a la base
    if (!esUuid(id)) {
      setError(NO_EXISTE)
      return
    }
    try {
      const d = await leerDocumento(id)
      if (n !== seq.current) return
      setDocumento(d)
      const ls = await leerLineas(id)
      const [cs, ps] = await Promise.all([
        verCostos && (d.tipo === 'entrada' || d.tipo === 'conteo') ? leerCostosLineas(ls.map((l) => l.id)) : Promise.resolve([]),
        leerProductosBasicos(ls.map((l) => l.producto_id)),
      ])
      if (n !== seq.current) return
      setLineas(ls)
      setCostos(cs)
      setProductos(ps)
      setError(null)
    } catch (e) {
      if (n !== seq.current) return
      setError((e as { code?: string }).code === 'PGRST116' ? NO_EXISTE : traducirError(e))
    }
  }, [id, verCostos])

  useEffect(() => {
    setDocumento(null)
    setLineas(null)
    setError(null)
    setAviso(null)
    setSenalados([])
    setAbierto(null)
    void cargar()
  }, [cargar])

  useEffect(() => {
    // Sin los nombres, quién publicó o anuló se muestra como «—»
    leerPersonas().then(setPersonas, () => setPersonas([]))
  }, [])

  const codigos = (lineas ?? []).map((l) => l.producto_codigo)

  function limpiar() {
    setAviso(null)
    setSenalados([])
  }

  async function fallo(e: unknown) {
    setAviso(traducirError(e, { codigos }))
    setSenalados(codigosSenalados(e, codigos))
    if (esConflicto(e)) await cargar()
  }

  async function accion(hacer: () => Promise<void>) {
    limpiar()
    setOcupado(true)
    try {
      await hacer()
    } catch (e) {
      await fallo(e)
    } finally {
      setOcupado(false)
    }
  }

  function contar(linea: Linea, texto: string) {
    const n = texto === '' ? '0' : leerDecimal(texto, ',')
    if (n === null || n.startsWith('-')) {
      setAviso(`${linea.producto_codigo}: escribe cero o más.`)
      return
    }
    limpiar()
    guardando.current = guardando.current.then(() =>
      // La marca updated_at de la línea es la de su último guardado, no la del momento de escribir
      editarLinea(lineasRef.current?.find((x) => x.id === linea.id) ?? linea, { cantidad: n, contada: texto !== '' }).then((l) => {
        lineasRef.current = lineasRef.current?.map((x) => (x.id === l.id ? l : x)) ?? null
        setLineas(lineasRef.current)
      }, fallo),
    )
  }

  const publicar = () =>
    accion(async () => {
      const numero = await publicarDocumento(id)
      avisar(`Documento ${numero} publicado`)
      await cargar()
    }).finally(() => setAbierto(null))

  const anular = (motivo: string) =>
    accion(async () => {
      await anularDocumento(id, motivo)
      avisar('Documento anulado')
      await cargar()
    }).finally(() => setAbierto(null))

  const anadirConSaldo = () =>
    accion(async () => {
      if (!documento) return
      const saldos = await todosLosSaldos((desde) =>
        buscarSaldos(parametrosSaldos({ bodega: documento.bodega_id, porLote: true }, desde, PAGINA_EXPORTAR)),
      )
      const { nuevas, fuera } = lineasConSaldo(id, saldos, lineas ?? [])
      if (nuevas.length) await crearLineas(nuevas)
      await cargar()
      if (fuera > 0) setAviso(`Se añadieron ${nuevas.length} líneas; ${fuera} no caben en este conteo (máximo ${TOPE_LINEAS}).`)
      else if (!nuevas.length) avisar('No hay más productos con saldo en esta bodega')
    })

  const linea = abierto?.tipo === 'linea' ? abierto.linea : null

  return (
    <>
      <DocumentoVista
        documento={documento}
        error={error}
        lineas={lineas}
        costos={costos}
        productos={productos}
        bodegas={bodegas}
        unidades={catalogos.unidades}
        personas={personas}
        puedeEditar={puedeEditar}
        puedePublicar={puedePublicar}
        verCostos={verCostos}
        verCompras={verCompras}
        aviso={aviso}
        senalados={senalados}
        ocupado={ocupado}
        alReintentar={() => {
          setError(null)
          void cargar()
        }}
        alEditar={() => cargadas && setAbierto({ tipo: 'editar' })}
        alBorrar={async () => {
          const si = await confirmar({ titulo: '¿Borrar este borrador con sus líneas?', texto: 'No se puede deshacer.', accion: 'Borrar', peligro: true })
          if (!si) return
          void accion(async () => {
            await borrarDocumento(id)
            avisar('Borrador borrado')
            navigate('/inventario/documentos')
          })
        }}
        alPublicar={() =>
          void accion(async () => {
            // El resumen se confirma contra lo que hay en la base ahora
            await guardando.current
            await cargar()
            setAbierto({ tipo: 'publicar' })
          })
        }
        alAnular={() => setAbierto({ tipo: 'anular' })}
        alNuevaLinea={() => setAbierto({ tipo: 'linea', linea: null })}
        alEditarLinea={(l) => setAbierto({ tipo: 'linea', linea: l })}
        alQuitarLinea={(l) =>
          void accion(async () => {
            await borrarLinea(l.id)
            await cargar()
          })
        }
        alContar={contar}
        alAnadirConSaldo={() => void anadirConSaldo()}
        alActualizarSaldos={() =>
          void accion(async () => {
            await guardando.current
            await actualizarSaldosConteo(id)
            await cargar()
            avisar('Saldos del conteo actualizados')
          })
        }
      />

      {abierto?.tipo === 'editar' && documento && (
        <DialogoDocumento
          documento={documento}
          bodegas={bodegas}
          hoy={hoy}
          onClose={() => setAbierto(null)}
          onGuardado={(d) => {
            setDocumento(d)
            setAbierto(null)
            limpiar()
            avisar('Documento guardado')
          }}
          onConflicto={() => {
            setAbierto(null)
            setAviso('Otra persona cambió este documento. Revisa sus cambios y vuelve a editar.')
            void cargar()
          }}
        />
      )}

      {abierto?.tipo === 'linea' && documento && (
        <DialogoLinea
          documento={documento}
          linea={linea}
          producto={linea ? productos.find((x) => x.id === linea.producto_id) ?? null : null}
          costo={linea ? costos.find((c) => c.linea_id === linea.id) ?? null : null}
          cuantas={lineas?.length ?? 0}
          orden={Math.max(0, ...(lineas ?? []).map((l) => l.orden)) + 1}
          unidades={catalogos.unidades}
          verCostos={verCostos}
          moneda={moneda}
          onClose={() => setAbierto(null)}
          onGuardado={(msg) => {
            setAbierto(null)
            limpiar()
            if (msg) setAviso(msg)
            void cargar()
          }}
        />
      )}

      {abierto?.tipo === 'publicar' && documento && lineas && (
        <Dialogo titulo={`Publicar ${nombreTipoDocumento(documento.tipo).toLowerCase()}`} onClose={() => !ocupado && setAbierto(null)}>
          <ResumenPublicacion documento={documento} resumen={resumenPublicacion(documento.tipo, lineas)} productos={productos} unidades={catalogos.unidades} />
          <div className="form-actions">
            <button type="button" className="btn-ghost" disabled={ocupado} onClick={() => setAbierto(null)}>
              Cancelar
            </button>
            <button type="button" className="btn-primary" data-foco disabled={ocupado || lineas.length === 0 || (documento.tipo === 'conteo' && pendientes(lineas) > 0)} onClick={() => void publicar()}>
              {ocupado ? 'Publicando…' : 'Publicar'}
            </button>
          </div>
        </Dialogo>
      )}

      {abierto?.tipo === 'anular' && <DialogoAnular onClose={() => setAbierto(null)} onAnular={anular} />}
    </>
  )
}
