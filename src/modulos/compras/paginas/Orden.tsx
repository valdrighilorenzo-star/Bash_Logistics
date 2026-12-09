import { useEffect, useRef, useState, type ReactNode } from 'react'
import { Link, useLocation, useNavigate, useParams } from 'react-router'
import CabeceraPagina from '../../../components/CabeceraPagina'
import Dialogo from '../../../components/Dialogo'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import Pestanas, { PanelPestana } from '../../../components/Pestanas'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { useAvisos } from '../../../context/AvisosContext'
import { useInstalacion } from '../../../context/InstalacionContext'
import { formatearDocumento } from '../../../lib/documento'
import { fmtCant } from '../../inventario/lib/cantidades'
import type { Bodega } from '../../inventario/lib/tipos'
import { leerConversiones, leerPersonas, type Persona } from '../../productos/lib/datos'
import { esUuid } from '../../productos/lib/filtros'
import type { ClaseImpuesto, Conversion, Unidad } from '../../productos/lib/tipos'
import { textoClase } from '../../productos/lib/vistas'
import { useCatalogos } from '../../productos/paginas/useCatalogos'
import { accionesOrden, esAutoaprobacion, type Permisos } from '../lib/acciones'
import {
  borrarLineaOrden,
  borrarOrden,
  borrarRecepcion,
  cambiarOrden,
  codigosSenalados,
  crearLineaOrden,
  crearLineasRecepcion,
  crearOrden,
  crearRecepcion,
  esConflicto,
  leerHuella,
  leerImpuestos,
  leerLineasOrden,
  leerOrden,
  leerPendiente,
  leerProductos,
  leerUmbralVigente,
  recepcionesDeOrden,
  traducirError,
  type AccionOrden,
} from '../lib/datos'
import { copiarLinea } from '../lib/duplicar'
import { enUnidadDeLinea, hayPendiente, lineasParaRecibir } from '../lib/pendiente'
import { quedaPorAprobar, totales } from '../lib/totales'
import {
  nombreEstadoOrden,
  nombreEstadoRecepcion,
  TOPE_LINEAS,
  type Impuesto,
  type LineaOrden,
  type Orden,
  type Pendiente,
  type ProductoDeLinea,
  type Recepcion,
} from '../lib/tipos'
import { cortoUnidad, cuantas, Datos, decimalesDe, DialogoBorrar, DialogoMotivo, dinero, fmtFechaHora, nombreBodega, plazo, precio, Secciones, Totales, useBodegasSi, useCarga, useHoy, usePermisos } from './comun'
import FormLineaOrden from './FormLineaOrden'
import FormOrden from './FormOrden'

const NO_EXISTE = 'Esa orden no existe.'

export type DatosPaginaOrden = {
  orden: Orden
  lineas: LineaOrden[]
  impuestos: Impuesto[]
  pendientes: Pendiente[]
  recepciones: Recepcion[]
  productos: ProductoDeLinea[]
  // compras_orden_huella leída antes que todo lo demás
  version: string
}

export type PestanaOrden = 'lineas' | 'recepciones' | 'rastro'

type VistaProps = {
  datos: DatosPaginaOrden | null
  error?: string | null
  unidades: Unidad[]
  clases: ClaseImpuesto[]
  bodegas: Bodega[]
  personas: Persona[]
  puede: Permisos
  moneda: string
  pestana: PestanaOrden
  aviso?: string | null
  // Códigos de producto que causaron el último error
  senalados?: string[]
  ocupado?: boolean
  alPestana: (p: PestanaOrden) => void
  alReintentar: () => void
  alEditar: () => void
  alBorrar: () => void
  alEmitir: () => void
  alDuplicar: () => void
  alAprobar: () => void
  alDevolver: () => void
  alAnular: () => void
  alRecibir: () => void
  alCerrar: () => void
  alNuevaLinea: () => void
  alEditarLinea: (l: LineaOrden) => void
  alQuitarLinea: (l: LineaOrden) => void
}

const CON_RECIBIDO = ['aprobada', 'recibida_parcial', 'recibida', 'cerrada']

export function OrdenVista(p: VistaProps) {
  const d = p.datos
  if (!d) {
    return (
      <div className="page page-compras">
        <CabeceraPagina titulo="Orden de compra" pestanas={<Secciones />} />
        {p.error === NO_EXISTE ? (
          <EstadoVacio
            causa={p.error}
            accion={
              <Link to="/compras" className="btn-ghost">
                Volver a las órdenes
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

  const o = d.orden
  const puede = accionesOrden(o.estado, p.puede, {
    conRecepcionPublicada: d.recepciones.some((r) => r.estado === 'publicada'),
    conPendiente: hayPendiente(d.pendientes),
  })
  const borrador = o.estado === 'borrador'
  const conRecibido = CON_RECIBIDO.includes(o.estado)
  // En borrador los totales salen del desglose del momento; después, de la orden
  const calculados = totales(d.impuestos)
  const moneda = (borrador ? d.impuestos[0]?.moneda : o.total_moneda) ?? p.moneda
  const suma = borrador ? calculados : { subtotal: o.subtotal, impuestos: o.impuestos, total: o.total }
  const persona = (id: string | null) => p.personas.find((x) => x.id === id)?.nombre ?? '—'
  const rastro = (id: string | null, cuando: string) => `${persona(id)} · ${fmtFechaHora(cuando)}`

  const recibido = (l: LineaOrden, campo: 'recibida_base' | 'pendiente_base'): string => {
    const x = d.pendientes.find((y) => y.orden_linea_id === l.id)
    if (!x) return '—'
    const base = d.productos.find((y) => y.id === l.producto_id)?.unidad_base ?? l.unidad
    const r = enUnidadDeLinea(x[campo], x, decimalesDe(p.unidades, x.unidad), base)
    return `${fmtCant(r.cantidad, decimalesDe(p.unidades, r.unidad))} ${cortoUnidad(p.unidades, r.unidad)}`
  }

  // El porcentaje es el congelado en la línea, no el que tenga hoy la clase
  const clase = (l: LineaOrden) => {
    const c = p.clases.find((x) => x.clave === l.impuesto)
    return textoClase(c && { ...c, porcentaje: l.porcentaje_impuesto }, l.impuesto)
  }

  const datos: [string, ReactNode][] = [
    ['Estado', nombreEstadoOrden(o.estado)],
    [
      'Proveedor',
      <>
        {o.tercero_nombre} · {formatearDocumento(o.tercero_tipo_documento, o.tercero_numero_documento, o.tercero_dv)}
      </>,
    ],
    ['Fecha', o.fecha],
    ['Entrega', o.fecha_entrega],
    ['Condición de pago', plazo(o.condicion_pago_dias)],
    ['Referencia', o.referencia],
    ['Notas', o.notas],
  ]

  const historia: [string, ReactNode][] = [
    ...(o.emitida_en ? ([['Emitida', rastro(o.emitida_por, o.emitida_en)]] as [string, ReactNode][]) : []),
    ...(o.aprobacion === 'automatica' ? ([['Aprobada', 'Automática']] as [string, ReactNode][]) : []),
    ...(o.aprobada_en && o.aprobacion !== 'automatica'
      ? ([['Aprobada', `${rastro(o.aprobada_por, o.aprobada_en)}${o.aprobacion === 'autoaprobada' ? ' · Autoaprobada' : ''}`]] as [string, ReactNode][])
      : []),
    ...(o.devuelta_en ? ([['Devuelta', `${rastro(o.devuelta_por, o.devuelta_en)} · ${o.devolucion_motivo ?? ''}`]] as [string, ReactNode][]) : []),
    ...(o.cerrada_en ? ([['Cerrada', `${rastro(o.cerrada_por, o.cerrada_en)}${o.cierre_motivo ? ` · ${o.cierre_motivo}` : ''}`]] as [string, ReactNode][]) : []),
    ...(o.anulada_en ? ([['Anulada', `${rastro(o.anulada_por, o.anulada_en)} · ${o.anulacion_motivo ?? ''}`]] as [string, ReactNode][]) : []),
  ]

  const boton = (texto: string, accion: () => void, clase = 'btn-ghost', deshabilitado = false) => (
    <button type="button" className={clase} disabled={p.ocupado || deshabilitado} onClick={accion}>
      {texto}
    </button>
  )

  return (
    <div className="page page-compras">
      <CabeceraPagina titulo={`Orden de compra · ${o.numero ?? 'borrador'}`} pestanas={<Secciones />}>
        {puede.editar && boton('Editar', p.alEditar)}
        {puede.borrar && boton('Borrar borrador', p.alBorrar, 'btn-ghost btn-danger')}
        {puede.devolver && boton('Devolver', p.alDevolver)}
        {puede.cerrar && boton('Cerrar', p.alCerrar)}
        {puede.anular && boton('Anular', p.alAnular, 'btn-ghost btn-danger')}
        {puede.duplicar && boton('Duplicar', p.alDuplicar)}
        {puede.imprimir && (
          <Link to={`/compras/ordenes/${o.id}/imprimir`} className="btn-ghost">
            Imprimir
          </Link>
        )}
        {puede.emitir && boton('Emitir', p.alEmitir, 'btn-primary', d.lineas.length === 0)}
        {puede.aprobar && boton('Aprobar', p.alAprobar, 'btn-primary')}
        {puede.recibir && boton('Recibir', p.alRecibir, 'btn-primary')}
      </CabeceraPagina>

      <Datos datos={datos} />

      {p.aviso && (
        <p className="error" role="alert">
          {p.aviso}
        </p>
      )}
      {p.error && <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />}

      <Pestanas
        idBase="com-orden"
        etiqueta="Detalle de la orden"
        activa={p.pestana}
        onCambiar={p.alPestana}
        pestanas={[
          { id: 'lineas', label: 'Líneas' },
          { id: 'recepciones', label: 'Recepciones' },
          { id: 'rastro', label: 'Rastro' },
        ]}
      />
      <PanelPestana idBase="com-orden" id={p.pestana}>
        {p.pestana === 'lineas' && (
          <>
            {puede.editar && (
              <div className="com-acciones">
                <button type="button" className="btn-ghost" disabled={d.lineas.length >= TOPE_LINEAS} onClick={p.alNuevaLinea}>
                  Añadir línea
                </button>
              </div>
            )}
            {d.lineas.length === 0 ? (
              <EstadoVacio causa="La orden no tiene líneas." />
            ) : (
              <>
                <p className="small muted">{cuantas(d.lineas.length, 'línea', 'líneas')}</p>
                <div className="table-scroll">
                  <table className="table com-lineas">
                    <thead>
                      <tr>
                        <th scope="col">Producto</th>
                        <th scope="col">Unidad</th>
                        <th scope="col" className="com-num">{conRecibido ? 'Pedido' : 'Cantidad'}</th>
                        {conRecibido && <th scope="col" className="com-num">Recibido</th>}
                        {conRecibido && <th scope="col" className="com-num">Pendiente</th>}
                        <th scope="col" className="com-num">Precio unitario</th>
                        <th scope="col">Impuesto</th>
                        <th scope="col" className="com-num">Subtotal</th>
                        {puede.editar && <th scope="col">Acciones</th>}
                      </tr>
                    </thead>
                    <tbody>
                      {d.lineas.map((l) => (
                        <tr key={l.id} className={p.senalados?.includes(l.producto_codigo) ? 'com-fila-error' : undefined}>
                          <td data-label="Producto">
                            <span>
                              {l.producto_codigo} · {l.producto_nombre}
                              {l.notas && <span className="com-nota small muted">{l.notas}</span>}
                            </span>
                          </td>
                          <td data-label="Unidad">{cortoUnidad(p.unidades, l.unidad)}</td>
                          <td data-label={conRecibido ? 'Pedido' : 'Cantidad'} className="com-num">
                            {fmtCant(l.cantidad, decimalesDe(p.unidades, l.unidad))}
                          </td>
                          {conRecibido && (
                            <td data-label="Recibido" className="com-num">
                              {recibido(l, 'recibida_base')}
                            </td>
                          )}
                          {conRecibido && (
                            <td data-label="Pendiente" className="com-num">
                              {recibido(l, 'pendiente_base')}
                            </td>
                          )}
                          <td data-label="Precio unitario" className="com-num">
                            {l.precio_unitario === null ? <span className="com-marca">Sin precio</span> : precio(l.precio_unitario, l.precio_unitario_moneda)}
                          </td>
                          <td data-label="Impuesto">{clase(l)}</td>
                          <td data-label="Subtotal" className="com-num">
                            {dinero(l.subtotal, l.subtotal_moneda)}
                          </td>
                          {puede.editar && (
                            <td data-label="Acciones" className="actions">
                              <button type="button" className="btn-ghost btn-small" disabled={p.ocupado} onClick={() => p.alEditarLinea(l)}>
                                Editar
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
                <Totales desglose={d.impuestos} totales={suma} moneda={moneda} />
              </>
            )}
          </>
        )}
        {p.pestana === 'recepciones' &&
          (d.recepciones.length === 0 ? (
            <EstadoVacio causa="La orden no tiene recepciones." />
          ) : (
            <ul className="com-lista">
              {d.recepciones.map((r) => (
                <li key={r.id} className="com-linea">
                  <Link to={`/compras/recepciones/${r.id}`}>{r.numero ?? 'Borrador'}</Link>
                  <span className="com-codigo">{r.fecha}</span>
                  {r.bodega_id && <span>{nombreBodega(p.bodegas, r.bodega_id)}</span>}
                  <span>{nombreEstadoRecepcion(r.estado)}</span>
                </li>
              ))}
            </ul>
          ))}
        {p.pestana === 'rastro' && (historia.length === 0 ? <EstadoVacio causa="La orden no se ha emitido." /> : <Datos datos={historia} />)}
      </PanelPestana>
    </div>
  )
}

export function ResumenEmitir({ total, umbral, moneda }: { total: string; umbral: number | null; moneda: string }) {
  return (
    <Datos
      datos={[
        ['Total', dinero(total, moneda)],
        ['Umbral de aprobación', umbral === null ? 'Sin umbral' : dinero(umbral, moneda)],
        ['Quedará', quedaPorAprobar(total, umbral) ? 'Por aprobar' : 'Aprobada'],
      ]}
    />
  )
}

type Abierto = { tipo: 'editar' | 'aprobar' | 'devolver' | 'anular' | 'cerrar' | 'borrar' } | { tipo: 'emitir'; umbral: number | null } | { tipo: 'linea'; linea: LineaOrden | null } | null

async function leerPagina(id: string): Promise<DatosPaginaOrden> {
  // Sin forma de uuid no existe: no se pregunta a la base
  if (!esUuid(id)) throw { code: 'PGRST116' }
  // La versión va primero: si algo cambia mientras se lee, la acción se rechaza
  const version = await leerHuella(id)
  const orden = await leerOrden(id)
  const [lineas, impuestos, recepciones, pendientes] = await Promise.all([
    leerLineasOrden(id),
    leerImpuestos(orden),
    recepcionesDeOrden(id),
    CON_RECIBIDO.includes(orden.estado) ? leerPendiente(id) : Promise.resolve([]),
  ])
  const productos = await leerProductos(lineas.map((l) => l.producto_id))
  return { orden, lineas, impuestos, pendientes, recepciones, productos, version }
}

function OrdenCargada({ id }: { id: string }) {
  const puede = usePermisos()
  const usuario = useAuth().session?.user.id
  const avisar = useAvisos()
  const navigate = useNavigate()
  const hoy = useHoy()
  const moneda = useInstalacion().instalacion?.moneda_base ?? ''
  const { catalogos } = useCatalogos()
  const bodegas = useBodegasSi(puede.verBodegas)
  const { datos, error, cargar, reintentar } = useCarga(
    () => leerPagina(id),
    (e) => ((e as { code?: string }).code === 'PGRST116' ? NO_EXISTE : traducirError(e, { documento: 'orden' })),
  )
  const [personas, setPersonas] = useState<Persona[]>([])
  const [pestana, setPestana] = useState<PestanaOrden>('lineas')
  const [aviso, setAviso] = useState<string | null>((useLocation().state as { aviso?: string } | null)?.aviso ?? null)
  const [senalados, setSenalados] = useState<string[]>([])
  const [abierto, setAbierto] = useState<Abierto>(null)
  const [ocupado, setOcupado] = useState(false)
  // Ids de un alta en varios pasos: un reintento no la duplica
  const recepcionNueva = useRef<{ id: string; lineas: Map<string, string> } | null>(null)
  const copia = useRef<{ id: string; lineas: Map<string, string> } | null>(null)

  useEffect(() => {
    // Sin los nombres, el rastro muestra «—»
    leerPersonas().then(setPersonas, () => setPersonas([]))
  }, [])

  const codigos = (datos?.lineas ?? []).map((l) => l.producto_codigo)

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
      setAviso(traducirError(e, { documento: 'orden', codigos }))
      setSenalados(codigosSenalados(e, codigos))
      if (esConflicto(e)) await cargar()
    } finally {
      setOcupado(false)
    }
  }

  const cambiar = (que: AccionOrden, mensaje: (numero: string) => string, motivo: string | null = null) =>
    accion(async () => {
      if (!datos) return
      const numero = await cambiarOrden(id, que, datos.version, motivo)
      avisar(mensaje(numero))
      await cargar()
    }).finally(() => setAbierto(null))

  const recibir = () =>
    accion(async () => {
      const propuestas = lineasParaRecibir(await leerPendiente(id))
      if (propuestas.length === 0) {
        await cargar()
        return
      }
      const alta = (recepcionNueva.current ??= { id: crypto.randomUUID(), lineas: new Map() })
      await crearRecepcion(alta.id, id, hoy)
      try {
        await crearLineasRecepcion(
          propuestas.map((x) => {
            let linea = alta.lineas.get(x.orden_linea_id)
            if (!linea) alta.lineas.set(x.orden_linea_id, (linea = crypto.randomUUID()))
            return { ...x, id: linea, recepcion_id: alta.id }
          }),
        )
      } catch (e) {
        // Sin líneas no sirve: se quita el borrador recién creado
        await borrarRecepcion(alta.id).catch(() => {})
        recepcionNueva.current = null
        throw e
      }
      navigate(`/compras/recepciones/${alta.id}`)
    })

  const duplicar = () =>
    accion(async () => {
      if (!datos) return
      const { orden, lineas, productos } = datos
      const ids = [...new Set(lineas.map((l) => l.producto_id))]
      const conversiones: Conversion[] = []
      for (let i = 0; i < ids.length; i += 100) conversiones.push(...(await leerConversiones(ids.slice(i, i + 100))))
      const alta = (copia.current ??= { id: crypto.randomUUID(), lineas: new Map() })
      await crearOrden(alta.id, {
        fecha: hoy,
        fecha_entrega: null,
        tercero_id: orden.tercero_id,
        condicion_pago_dias: orden.condicion_pago_dias,
        referencia: null,
        notas: orden.notas,
      })
      const fallidas: string[] = []
      for (const l of lineas) {
        let nueva = alta.lineas.get(l.id)
        if (!nueva) alta.lineas.set(l.id, (nueva = crypto.randomUUID()))
        const producto = productos.find((x) => x.id === l.producto_id)
        try {
          await crearLineaOrden(nueva, { ...copiarLinea(l, producto, conversiones, catalogos.impuestos), orden_id: alta.id })
        } catch (e) {
          fallidas.push(`${l.producto_codigo} (${traducirError(e).replace(/\.$/, '')})`)
        }
      }
      copia.current = null
      avisar('Orden duplicada')
      navigate(`/compras/ordenes/${alta.id}`, { state: fallidas.length ? { aviso: `No se copiaron: ${fallidas.join(', ')}.` } : null })
    })

  const orden = datos?.orden
  const total = totales(datos?.impuestos ?? []).total
  const linea = abierto?.tipo === 'linea' ? abierto.linea : null
  const cerrarDialogo = () => !ocupado && setAbierto(null)

  return (
    <>
      <OrdenVista
        datos={datos}
        error={error}
        unidades={catalogos.unidades}
        clases={catalogos.impuestos}
        bodegas={bodegas}
        personas={personas}
        puede={puede}
        moneda={moneda}
        pestana={pestana}
        aviso={aviso}
        senalados={senalados}
        ocupado={ocupado}
        alPestana={setPestana}
        alReintentar={reintentar}
        alEditar={() => setAbierto({ tipo: 'editar' })}
        alBorrar={() => setAbierto({ tipo: 'borrar' })}
        alEmitir={() =>
          void accion(async () => {
            // El diálogo confirma lo que hay en la base ahora, con su versión
            const [fresca, umbral] = await Promise.all([cargar(), leerUmbralVigente()])
            if (fresca?.orden.estado === 'borrador') setAbierto({ tipo: 'emitir', umbral })
          })
        }
        alDuplicar={() => void duplicar()}
        alAprobar={() => setAbierto({ tipo: 'aprobar' })}
        alDevolver={() => setAbierto({ tipo: 'devolver' })}
        alAnular={() => setAbierto({ tipo: 'anular' })}
        alRecibir={() => void recibir()}
        alCerrar={() => setAbierto({ tipo: 'cerrar' })}
        alNuevaLinea={() => setAbierto({ tipo: 'linea', linea: null })}
        alEditarLinea={(l) => setAbierto({ tipo: 'linea', linea: l })}
        alQuitarLinea={(l) =>
          void accion(async () => {
            await borrarLineaOrden(l.id)
            await cargar()
          })
        }
      />

      {abierto?.tipo === 'editar' && orden && (
        <FormOrden
          orden={orden}
          hoy={hoy}
          moneda={moneda}
          onClose={() => setAbierto(null)}
          onGuardado={() => {
            setAbierto(null)
            limpiar()
            avisar('Orden guardada')
            void cargar()
          }}
          onConflicto={() => {
            setAbierto(null)
            setAviso('Otra persona cambió esta orden. Revisa sus cambios y vuelve a editar.')
            void cargar()
          }}
        />
      )}

      {abierto?.tipo === 'linea' && datos && (
        <FormLineaOrden
          ordenId={id}
          posicion={Math.max(0, ...datos.lineas.map((l) => l.orden)) + 1}
          linea={linea}
          producto={linea ? datos.productos.find((x) => x.id === linea.producto_id) ?? null : null}
          unidades={catalogos.unidades}
          clases={catalogos.impuestos}
          moneda={moneda}
          onClose={() => setAbierto(null)}
          onGuardado={() => {
            setAbierto(null)
            limpiar()
            void cargar()
          }}
          onConflicto={() => {
            setAbierto(null)
            setAviso('Otra persona cambió esta orden. Revisa sus cambios y vuelve a editar.')
            void cargar()
          }}
        />
      )}

      {abierto?.tipo === 'emitir' && (
        <Dialogo titulo="Emitir orden" onClose={cerrarDialogo}>
          <ResumenEmitir total={total} umbral={abierto.umbral} moneda={moneda} />
          <div className="form-actions">
            <button type="button" className="btn-ghost" disabled={ocupado} onClick={cerrarDialogo}>
              Cancelar
            </button>
            <button type="button" className="btn-primary" data-foco disabled={ocupado} onClick={() => void cambiar('emitir', (n) => `Orden ${n} emitida`)}>
              {ocupado ? 'Emitiendo…' : 'Emitir'}
            </button>
          </div>
        </Dialogo>
      )}

      {abierto?.tipo === 'aprobar' && orden && (
        <Dialogo titulo={esAutoaprobacion(orden.autores, usuario) ? 'Autoaprobación' : 'Aprobar orden'} onClose={cerrarDialogo}>
          <Datos
            datos={[
              ['Total', dinero(orden.total, orden.total_moneda)],
              ['Umbral de aprobación', orden.umbral_aprobacion === null ? 'Sin umbral' : dinero(orden.umbral_aprobacion, orden.umbral_aprobacion_moneda)],
            ]}
          />
          <div className="form-actions">
            <button type="button" className="btn-ghost" disabled={ocupado} onClick={cerrarDialogo}>
              Cancelar
            </button>
            <button type="button" className="btn-primary" data-foco disabled={ocupado} onClick={() => void cambiar('aprobar', (n) => `Orden ${n} aprobada`)}>
              {ocupado ? 'Aprobando…' : 'Aprobar'}
            </button>
          </div>
        </Dialogo>
      )}

      {abierto?.tipo === 'devolver' && (
        <DialogoMotivo titulo="Devolver orden" boton="Devolver" onClose={() => setAbierto(null)} onConfirmar={(m) => cambiar('devolver', (n) => `Orden ${n} devuelta a borrador`, m)} />
      )}
      {abierto?.tipo === 'anular' && (
        <DialogoMotivo titulo="Anular orden" boton="Anular" peligro onClose={() => setAbierto(null)} onConfirmar={(m) => cambiar('anular', (n) => `Orden ${n} anulada`, m)} />
      )}
      {abierto?.tipo === 'cerrar' && orden && (
        <DialogoMotivo
          titulo="Cerrar orden"
          boton="Cerrar orden"
          obligatorio={orden.estado === 'recibida_parcial'}
          onClose={() => setAbierto(null)}
          onConfirmar={(m) => cambiar('cerrar', (n) => `Orden ${n} cerrada`, m)}
        />
      )}
      {abierto?.tipo === 'borrar' && (
        <DialogoBorrar
          titulo="¿Borrar este borrador?"
          detalle="Se borra la orden con sus líneas. No se puede deshacer."
          ocupado={ocupado}
          onClose={() => setAbierto(null)}
          onBorrar={() =>
            void accion(async () => {
              await borrarOrden(id)
              avisar('Borrador borrado')
              navigate('/compras')
            }).finally(() => setAbierto(null))
          }
        />
      )}
    </>
  )
}

export default function OrdenPagina() {
  const { id = '' } = useParams<{ id: string }>()
  // Otra orden, otra pantalla: lo que llegue tarde de la anterior se descarta
  return <OrdenCargada key={id} id={id} />
}
