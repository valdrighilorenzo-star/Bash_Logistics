import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Link, useNavigate, useParams } from 'react-router'
import CabeceraPagina from '../../../components/CabeceraPagina'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAvisos } from '../../../context/AvisosContext'
import { fmtCant } from '../../inventario/lib/cantidades'
import type { Bodega } from '../../inventario/lib/tipos'
import { leerPersonas, type Persona } from '../../productos/lib/datos'
import { esUuid } from '../../productos/lib/filtros'
import type { Unidad } from '../../productos/lib/tipos'
import { useCatalogos } from '../../productos/paginas/useCatalogos'
import { accionesRecepcion } from '../lib/acciones'
import {
  borrarLineaRecepcion,
  borrarRecepcion,
  cambiarRecepcion,
  campoDeCabecera,
  codigosSenalados,
  editarRecepcion,
  esConflicto,
  leerLineasRecepcion,
  leerOrden,
  leerPendiente,
  leerProductos,
  leerRecepcion,
  traducirError,
} from '../lib/datos'
import { enOtrosBorradores, enUnidadDeLinea, excedidas, porProducto, type FilaRecibida } from '../lib/pendiente'
import { nombreEstadoRecepcion, TOPE_LINEAS, type LineaRecepcion, type Numero, type Orden, type Pendiente, type ProductoDeLinea, type Recepcion } from '../lib/tipos'
import { cortoUnidad, cuantas, Datos, decimalesDe, DialogoBorrar, DialogoMotivo, fmtFechaHora, nombreBodega, Secciones, useBodegasSi, useCarga, useHoy, usePermisos } from './comun'
import FormLineaRecepcion from './FormLineaRecepcion'

const NO_EXISTE = 'Esa recepción no existe.'

export type DatosPaginaRecepcion = {
  recepcion: Recepcion
  orden: Orden
  lineas: LineaRecepcion[]
  pendientes: Pendiente[]
  productos: ProductoDeLinea[]
}

type VistaProps = {
  datos: DatosPaginaRecepcion | null
  error?: string | null
  unidades: Unidad[]
  bodegas: Bodega[]
  personas: Persona[]
  recibir: boolean
  // El módulo Existencias está activo
  existencias: boolean
  // Quien mira ve Existencias
  verBodegas: boolean
  // app_inventario y publicar_inventario
  conPermisosExistencias: boolean
  aviso?: string | null
  senalados?: string[]
  ocupado?: boolean
  alReintentar: () => void
  alEditar: () => void
  alBorrar: () => void
  alPublicar: () => void
  alAnular: () => void
  alNuevaLinea: () => void
  alEditarLinea: (l: LineaRecepcion) => void
  alQuitarLinea: (l: LineaRecepcion) => void
}

/** Con Existencias activo, publicar mueve existencias si hay algún bien. */
export function mueveExistencias(d: DatosPaginaRecepcion, existencias: boolean): boolean {
  if (d.recepcion.estado !== 'borrador') return d.recepcion.mueve_existencias === true
  return existencias && d.lineas.some((l) => d.pendientes.find((p) => p.orden_linea_id === l.orden_linea_id)?.producto_tipo === 'bien')
}

export function RecepcionVista(p: VistaProps) {
  const d = p.datos
  if (!d) {
    return (
      <div className="page page-compras">
        <CabeceraPagina titulo="Recepción" pestanas={<Secciones />} />
        {p.error === NO_EXISTE ? (
          <EstadoVacio
            causa={p.error}
            accion={
              <Link to="/compras/recepciones" className="btn-ghost">
                Volver a las recepciones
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

  const r = d.recepcion
  const borrador = r.estado === 'borrador'
  const mueve = mueveExistencias(d, p.existencias)
  const puede = accionesRecepcion(r.estado, { recibir: p.recibir, mueve, conPermisosExistencias: p.conPermisosExistencias, estadoOrden: d.orden.estado })
  const faltaBodega = borrador && mueve && !r.bodega_id
  const demas = borrador ? excedidas(d.lineas, d.pendientes) : new Set<string>()
  const producto = (l: LineaRecepcion) => d.productos.find((x) => x.id === l.producto_id)
  const seguimiento = (l: LineaRecepcion) => (p.existencias ? producto(l)?.seguimiento : undefined) ?? 'ninguno'
  const conLote = d.lineas.some((l) => l.lote_codigo !== null || seguimiento(l) !== 'ninguno')
  const persona = (id: string | null) => p.personas.find((x) => x.id === id)?.nombre ?? '—'

  const deLaOrden = (l: LineaRecepcion, valor: (x: Pendiente) => Numero): string => {
    const x = d.pendientes.find((y) => y.orden_linea_id === l.orden_linea_id)
    if (!x) return '—'
    const base = producto(l)?.unidad_base ?? l.unidad
    const c = enUnidadDeLinea(valor(x), x, decimalesDe(p.unidades, x.unidad), base)
    return `${fmtCant(c.cantidad, decimalesDe(p.unidades, c.unidad))} ${cortoUnidad(p.unidades, c.unidad)}`
  }

  const datos: [string, ReactNode][] = [
    ['Estado', nombreEstadoRecepcion(r.estado)],
    ['Orden', <Link to={`/compras/ordenes/${d.orden.id}`}>{d.orden.numero ?? 'Orden'}</Link>],
    ['Proveedor', d.orden.tercero_nombre],
    ['Fecha', r.fecha],
    ...(p.verBodegas && (borrador ? p.existencias : r.bodega_id) ? ([['Bodega', nombreBodega(p.bodegas, r.bodega_id)]] as [string, ReactNode][]) : []),
    ['Remisión', r.referencia],
    ['Notas', r.notas],
    ...(r.publicada_en ? ([['Publicada por', `${persona(r.publicada_por)} · ${fmtFechaHora(r.publicada_en)}`]] as [string, ReactNode][]) : []),
    ...(r.anulada_en
      ? ([
          ['Anulada por', `${persona(r.anulada_por)} · ${fmtFechaHora(r.anulada_en)}`],
          ['Motivo', r.anulacion_motivo],
        ] as [string, ReactNode][])
      : []),
  ]

  return (
    <div className="page page-compras">
      <CabeceraPagina titulo={`Recepción · ${r.numero ?? 'borrador'}`} pestanas={<Secciones />}>
        {puede.editar && (
          <button type="button" className="btn-ghost" disabled={p.ocupado} onClick={p.alEditar}>
            Editar
          </button>
        )}
        {puede.borrar && (
          <button type="button" className="btn-ghost btn-danger" disabled={p.ocupado} onClick={p.alBorrar}>
            Borrar borrador
          </button>
        )}
        {r.entrada_id && p.verBodegas && (
          <Link to={`/inventario/documentos/${r.entrada_id}`} className="btn-ghost">
            Ver entrada de Existencias
          </Link>
        )}
        {puede.anular && (
          <button type="button" className="btn-ghost btn-danger" disabled={p.ocupado} onClick={p.alAnular}>
            Anular
          </button>
        )}
        {puede.publicar && (
          <button type="button" className="btn-primary" disabled={p.ocupado || d.lineas.length === 0 || faltaBodega} onClick={p.alPublicar}>
            Publicar
          </button>
        )}
      </CabeceraPagina>

      <Datos datos={datos} />

      {puede.faltanPermisos && (
        <p className="com-alerta" role="alert">
          {borrador ? 'No puedes publicar esta recepción' : 'No puedes anular esta recepción'}: mueve existencias y te falta Ver Existencias o Publicar
          existencias.
        </p>
      )}
      {puede.publicar && faltaBodega && (
        <p className="com-alerta" role="status">
          Falta la bodega: elígela en Editar.
        </p>
      )}
      {p.aviso && (
        <p className="error" role="alert">
          {p.aviso}
        </p>
      )}
      {p.error && <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />}

      {puede.editar && (
        <div className="com-acciones">
          <button type="button" className="btn-ghost" disabled={p.ocupado || d.pendientes.length === 0 || d.lineas.length >= TOPE_LINEAS} onClick={p.alNuevaLinea}>
            Añadir línea
          </button>
        </div>
      )}

      {d.lineas.length === 0 ? (
        <EstadoVacio causa="La recepción no tiene líneas." />
      ) : (
        <>
          <p className="small muted">{cuantas(d.lineas.length, 'línea', 'líneas')}</p>
          <div className="table-scroll">
            <table className="table com-lineas">
              <thead>
                <tr>
                  <th scope="col">Producto</th>
                  {borrador && (
                    <>
                      <th scope="col" className="com-num">Pedido</th>
                      <th scope="col" className="com-num">Recibido antes</th>
                      <th scope="col" className="com-num">En otros borradores</th>
                      <th scope="col" className="com-num">Pendiente</th>
                    </>
                  )}
                  <th scope="col" className="com-num">{borrador ? 'Recibir ahora' : 'Cantidad'}</th>
                  <th scope="col">Unidad</th>
                  {conLote && <th scope="col">Lote o serie</th>}
                  {conLote && <th scope="col">Vence</th>}
                  {puede.editar && <th scope="col">Acciones</th>}
                </tr>
              </thead>
              <tbody>
                {d.lineas.map((l) => (
                  <tr key={l.id} className={p.senalados?.includes(l.producto_codigo) ? 'com-fila-error' : undefined}>
                    <td data-label="Producto">
                      <span>
                        {l.producto_codigo} · {l.producto_nombre}
                      </span>
                    </td>
                    {borrador && (
                      <>
                        <td data-label="Pedido" className="com-num">{deLaOrden(l, (x) => x.cantidad_base)}</td>
                        <td data-label="Recibido antes" className="com-num">{deLaOrden(l, (x) => x.recibida_base)}</td>
                        <td data-label="En otros borradores" className="com-num">{deLaOrden(l, (x) => enOtrosBorradores(x, d.lineas))}</td>
                        <td data-label="Pendiente" className="com-num">{deLaOrden(l, (x) => x.pendiente_base)}</td>
                      </>
                    )}
                    <td data-label={borrador ? 'Recibir ahora' : 'Cantidad'} className="com-num">
                      {fmtCant(l.cantidad, decimalesDe(p.unidades, l.unidad))}
                      {demas.has(l.orden_linea_id) && <span className="com-marca com-marca-error">Más de lo pendiente</span>}
                    </td>
                    <td data-label="Unidad">{cortoUnidad(p.unidades, l.unidad)}</td>
                    {conLote && (
                      <td data-label="Lote o serie">
                        {l.lote_codigo ??
                          (borrador && seguimiento(l) !== 'ninguno' ? (
                            <span className="com-marca com-marca-error">{seguimiento(l) === 'serie' ? 'Falta la serie' : 'Falta el lote'}</span>
                          ) : (
                            '—'
                          ))}
                      </td>
                    )}
                    {conLote && <td data-label="Vence">{l.lote_vencimiento ?? '—'}</td>}
                    {puede.editar && (
                      <td data-label="Acciones" className="actions">
                        <button type="button" className="btn-ghost btn-small" disabled={p.ocupado} onClick={() => p.alEditarLinea(l)}>
                          {seguimiento(l) === 'serie' && !l.lote_codigo ? 'Añadir series' : 'Editar'}
                        </button>
                        <button type="button" className="btn-ghost btn-small" disabled={p.ocupado} onClick={() => p.alQuitarLinea(l)}>
                          Quitar
                        </button>
                      </td>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}
    </div>
  )
}

/** Confirmación de lo que se recibe, en unidad base. */
export function ResumenRecepcion({
  filas,
  productos,
  unidades,
  bodega,
}: {
  filas: FilaRecibida[]
  productos: ProductoDeLinea[]
  unidades: Unidad[]
  // null: la recepción no mueve existencias
  bodega: string | null
}) {
  return (
    <>
      {bodega !== null && (
        <Datos
          datos={[
            ['Bodega', bodega],
            ['Existencias', 'Entra a Existencias'],
          ]}
        />
      )}
      {bodega === null && <p>No mueve existencias.</p>}
      <div className="table-scroll">
        <table className="table">
          <thead>
            <tr>
              <th scope="col">Producto</th>
              <th scope="col" className="com-num">Cantidad</th>
            </tr>
          </thead>
          <tbody>
            {filas.map((f) => {
              const base = productos.find((x) => x.id === f.producto_id)?.unidad_base ?? ''
              return (
                <tr key={f.producto_id}>
                  <td>
                    {f.codigo} · {f.nombre}
                  </td>
                  <td className="com-num">
                    {fmtCant(f.cantidad_base, decimalesDe(unidades, base))} {cortoUnidad(unidades, base)}
                  </td>
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>
    </>
  )
}

/** Cabecera de una recepción en borrador. */
function FormRecepcion({
  recepcion,
  bodegas,
  conBodega,
  hoy,
  onClose,
  onGuardado,
  onConflicto,
}: {
  recepcion: Recepcion
  bodegas: Bodega[]
  conBodega: boolean
  hoy: string
  onClose: () => void
  onGuardado: () => void
  onConflicto: () => void
}) {
  const [f, setF] = useState(() => ({
    fecha: recepcion.fecha,
    bodega: recepcion.bodega_id ?? '',
    referencia: recepcion.referencia ?? '',
    notas: recepcion.notas ?? '',
  }))
  const original = useRef(JSON.stringify(f))
  const [errores, setErrores] = useState<Partial<Record<'fecha' | 'bodega', string>>>({})
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }))

  async function enviar(e: FormEvent) {
    e.preventDefault()
    if (!f.fecha) {
      setErrores({ fecha: 'Falta la fecha.' })
      return
    }
    setErrores({})
    setError(null)
    setGuardando(true)
    try {
      await editarRecepcion(recepcion, {
        fecha: f.fecha,
        referencia: f.referencia.trim() || null,
        notas: f.notas.trim() || null,
        // Sin Existencias la bodega no se toca
        ...(conBodega ? { bodega_id: f.bodega || null } : {}),
      })
      onGuardado()
    } catch (err) {
      if (esConflicto(err)) {
        onConflicto()
        return
      }
      const msg = traducirError(err, { documento: 'recepcion' })
      const campo = campoDeCabecera(err)
      if (campo === 'fecha' || campo === 'bodega') setErrores({ [campo]: msg })
      else setError(msg)
      setGuardando(false)
    }
  }

  const aviso = (k: 'fecha' | 'bodega') =>
    errores[k] && (
      <span className="error small" role="alert">
        {errores[k]}
      </span>
    )

  return (
    <Dialogo titulo="Editar recepción" onClose={onClose} onSubmit={enviar} sucio={() => JSON.stringify(f) !== original.current} guardando={guardando}>
      <div className="com-form">
        <label>
          <span>Fecha *</span>
          <input autoComplete="off" type="date" required max={hoy} value={f.fecha} onChange={(e) => set('fecha', e.target.value)} />
          {aviso('fecha')}
        </label>
        {conBodega && (
          <label>
            <span>Bodega</span>
            <select value={f.bodega} onChange={(e) => set('bodega', e.target.value)}>
              <option value="">Elegir…</option>
              {bodegas
                .filter((b) => !b.archivado_en || b.id === recepcion.bodega_id)
                .map((b) => (
                  <option key={b.id} value={b.id}>
                    {b.nombre}
                  </option>
                ))}
            </select>
            {aviso('bodega')}
          </label>
        )}
        <label>
          <span>Remisión</span>
          <input autoComplete="off" maxLength={80} placeholder="REM-001" value={f.referencia} onChange={(e) => set('referencia', e.target.value)} />
        </label>
        <label>
          <span>Notas</span>
          <textarea autoComplete="off" maxLength={2000} rows={3} value={f.notas} onChange={(e) => set('notas', e.target.value)} />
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

type Abierto = { tipo: 'editar' | 'publicar' | 'anular' | 'borrar' } | { tipo: 'linea'; linea: LineaRecepcion | null } | null

async function leerPagina(id: string): Promise<DatosPaginaRecepcion> {
  // Sin forma de uuid no existe: no se pregunta a la base
  if (!esUuid(id)) throw { code: 'PGRST116' }
  const recepcion = await leerRecepcion(id)
  const [orden, lineas, pendientes] = await Promise.all([leerOrden(recepcion.orden_id), leerLineasRecepcion(id), leerPendiente(recepcion.orden_id)])
  const productos = await leerProductos(pendientes.map((x) => x.producto_id))
  return { recepcion, orden, lineas, pendientes, productos }
}

function RecepcionCargada({ id }: { id: string }) {
  const puede = usePermisos()
  const avisar = useAvisos()
  const navigate = useNavigate()
  const hoy = useHoy()
  const { catalogos } = useCatalogos()
  const bodegas = useBodegasSi(puede.verBodegas)
  const { datos, error, cargar, reintentar } = useCarga(
    () => leerPagina(id),
    (e) => ((e as { code?: string }).code === 'PGRST116' ? NO_EXISTE : traducirError(e, { documento: 'recepcion' })),
  )
  const [personas, setPersonas] = useState<Persona[]>([])
  const [aviso, setAviso] = useState<string | null>(null)
  const [senalados, setSenalados] = useState<string[]>([])
  const [abierto, setAbierto] = useState<Abierto>(null)
  const [ocupado, setOcupado] = useState(false)

  useEffect(() => {
    // Sin los nombres, quién publicó o anuló se muestra como «—»
    leerPersonas().then(setPersonas, () => setPersonas([]))
  }, [])

  const codigos = (datos?.pendientes ?? []).map((x) => x.producto_codigo)

  function limpiar() {
    setAviso(null)
    setSenalados([])
  }

  async function accion(hacer: () => Promise<void>) {
    limpiar()
    setOcupado(true)
    try {
      await hacer()
    } catch (e) {
      setAviso(traducirError(e, { documento: 'recepcion', codigos }))
      setSenalados(codigosSenalados(e, codigos))
      if (esConflicto(e)) await cargar()
    } finally {
      setOcupado(false)
    }
  }

  const guardado = (mensaje?: string) => {
    setAbierto(null)
    limpiar()
    if (mensaje) avisar(mensaje)
    void cargar()
  }
  const conflicto = () => {
    setAbierto(null)
    setAviso('Otra persona cambió esta recepción. Revisa sus cambios y vuelve a editar.')
    void cargar()
  }
  const cerrarDialogo = () => !ocupado && setAbierto(null)

  return (
    <>
      <RecepcionVista
        datos={datos}
        error={error}
        unidades={catalogos.unidades}
        bodegas={bodegas}
        personas={personas}
        recibir={puede.recibir}
        existencias={puede.existencias}
        verBodegas={puede.verBodegas}
        conPermisosExistencias={puede.conPermisosExistencias}
        aviso={aviso}
        senalados={senalados}
        ocupado={ocupado}
        alReintentar={reintentar}
        alEditar={() => setAbierto({ tipo: 'editar' })}
        alBorrar={() => setAbierto({ tipo: 'borrar' })}
        alPublicar={() =>
          void accion(async () => {
            // El resumen se confirma contra lo que hay en la base ahora
            if ((await cargar())?.recepcion.estado === 'borrador') setAbierto({ tipo: 'publicar' })
          })
        }
        alAnular={() => setAbierto({ tipo: 'anular' })}
        alNuevaLinea={() => setAbierto({ tipo: 'linea', linea: null })}
        alEditarLinea={(l) => setAbierto({ tipo: 'linea', linea: l })}
        alQuitarLinea={(l) =>
          void accion(async () => {
            await borrarLineaRecepcion(l.id)
            await cargar()
          })
        }
      />

      {abierto?.tipo === 'editar' && datos && (
        <FormRecepcion
          recepcion={datos.recepcion}
          bodegas={bodegas}
          conBodega={puede.existencias && puede.verBodegas}
          hoy={hoy}
          onClose={() => setAbierto(null)}
          onGuardado={() => guardado('Recepción guardada')}
          onConflicto={conflicto}
        />
      )}

      {abierto?.tipo === 'linea' && datos && (
        <FormLineaRecepcion
          recepcionId={id}
          linea={abierto.linea}
          lineas={datos.lineas}
          pendientes={datos.pendientes}
          productos={datos.productos}
          unidades={catalogos.unidades}
          existencias={puede.existencias}
          onClose={() => {
            setAbierto(null)
            // Un guardado a medias (series) puede haber dejado líneas
            void cargar()
          }}
          onGuardado={() => guardado()}
          onConflicto={conflicto}
        />
      )}

      {abierto?.tipo === 'publicar' && datos && (
        <Dialogo titulo="Publicar recepción" onClose={cerrarDialogo}>
          <ResumenRecepcion
            filas={porProducto(datos.lineas, datos.pendientes)}
            productos={datos.productos}
            unidades={catalogos.unidades}
            bodega={mueveExistencias(datos, puede.existencias) ? nombreBodega(bodegas, datos.recepcion.bodega_id) : null}
          />
          <div className="form-actions">
            <button type="button" className="btn-ghost" disabled={ocupado} onClick={cerrarDialogo}>
              Cancelar
            </button>
            <button
              type="button"
              className="btn-primary"
              data-foco
              disabled={ocupado || datos.lineas.length === 0}
              onClick={() =>
                void accion(async () => {
                  const numero = await cambiarRecepcion(id, 'publicar')
                  avisar(`Recepción ${numero} publicada`)
                  await cargar()
                }).finally(() => setAbierto(null))
              }
            >
              {ocupado ? 'Publicando…' : 'Publicar'}
            </button>
          </div>
        </Dialogo>
      )}

      {abierto?.tipo === 'anular' && (
        <DialogoMotivo
          titulo="Anular recepción"
          boton="Anular"
          peligro
          onClose={() => setAbierto(null)}
          onConfirmar={(motivo) =>
            accion(async () => {
              await cambiarRecepcion(id, 'anular', motivo)
              avisar('Recepción anulada')
              await cargar()
            }).finally(() => setAbierto(null))
          }
        />
      )}

      {abierto?.tipo === 'borrar' && datos && (
        <DialogoBorrar
          titulo="¿Borrar este borrador?"
          detalle="Se borra la recepción con sus líneas. No se puede deshacer."
          ocupado={ocupado}
          onClose={() => setAbierto(null)}
          onBorrar={() =>
            void accion(async () => {
              await borrarRecepcion(id)
              avisar('Borrador borrado')
              navigate(`/compras/ordenes/${datos.recepcion.orden_id}`)
            }).finally(() => setAbierto(null))
          }
        />
      )}
    </>
  )
}

export default function RecepcionPagina() {
  const { id = '' } = useParams<{ id: string }>()
  // Otra recepción, otra pantalla: lo que llegue tarde de la anterior se descarta
  return <RecepcionCargada key={id} id={id} />
}
