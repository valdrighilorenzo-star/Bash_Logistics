import { useEffect, useRef, useState, type FormEvent } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import BarraFiltros from '../../../components/BarraFiltros'
import CabeceraPagina from '../../../components/CabeceraPagina'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import ErrorCarga from '../../../components/ErrorCarga'
import EstadoVacio from '../../../components/EstadoVacio'
import FichaExistente from '../../../components/FichaExistente'
import { SkeletonLista } from '../../../components/Skeleton'
import { useAuth } from '../../../context/AuthContext'
import { AltaDistinta } from '../../../lib/altasErrores'
import { useIdAlta } from '../../../lib/idAlta'
import { campoDeCabecera, crearDocumento, editarDocumento, esConflicto, listarDocumentos, traducirError, type DatosDocumento } from '../lib/datos'
import { aParametros, DOCUMENTOS_VACIOS, documentosDesde, filtrosActivos, type FiltrosDocumentos } from '../lib/filtros'
import {
  ESTADOS_DOCUMENTO,
  nombreEstado,
  nombreTipoDocumento,
  TIPOS_DOCUMENTO,
  type Bodega,
  type Documento,
  type DocumentoDeLista,
  type TipoDocumento,
} from '../lib/tipos'
import { Fechas, Mas, nombreBodega, opcionesBodega, Secciones, useBodegas, useHoy, useLista } from './comun'

const PAGINA = 50

/** Alta de un documento, o cabecera de un borrador (el tipo no cambia). */
export function DialogoDocumento({
  documento,
  bodegas,
  hoy,
  onClose,
  onGuardado,
  onConflicto,
}: {
  documento: Documento | null
  bodegas: Bodega[]
  hoy: string
  onClose: () => void
  onGuardado: (d: Documento) => void
  onConflicto?: () => void
}) {
  // Se ofrecen las activas y las que el borrador ya tiene
  const ofrecidas = bodegas.filter((b) => !b.archivado_en || b.id === documento?.bodega_id || b.id === documento?.bodega_destino_id)
  const [tipo, setTipo] = useState<TipoDocumento>(documento?.tipo ?? 'entrada')
  const [f, setF] = useState(() => ({
    fecha: documento?.fecha ?? hoy,
    bodega_id: documento?.bodega_id ?? ofrecidas[0]?.id ?? '',
    bodega_destino_id: documento?.bodega_destino_id ?? '',
    referencia: documento?.referencia ?? '',
    notas: documento?.notas ?? '',
  }))
  const original = useRef(JSON.stringify({ tipo, ...f }))
  const [errores, setErrores] = useState<Partial<Record<'fecha' | 'bodega_id' | 'bodega_destino_id', string>>>({})
  const [error, setError] = useState<string | null>(null)
  const [existente, setExistente] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const alta = useIdAlta()
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }))

  async function enviar(e: FormEvent) {
    e.preventDefault()
    const malos: typeof errores = {}
    if (!f.fecha) malos.fecha = 'Falta la fecha.'
    if (!f.bodega_id) malos.bodega_id = 'Elige una bodega.'
    if (tipo === 'traslado' && !f.bodega_destino_id) malos.bodega_destino_id = 'Elige la bodega de destino.'
    else if (tipo === 'traslado' && f.bodega_destino_id === f.bodega_id) malos.bodega_destino_id = 'El destino tiene que ser otra bodega.'
    setErrores(malos)
    if (Object.keys(malos).length) return
    const datos: DatosDocumento = {
      fecha: f.fecha,
      bodega_id: f.bodega_id,
      bodega_destino_id: tipo === 'traslado' ? f.bodega_destino_id : null,
      referencia: f.referencia.trim() || null,
      notas: f.notas.trim() || null,
    }
    setError(null)
    setExistente(null)
    setGuardando(true)
    try {
      const d = documento ? await editarDocumento(documento, datos) : await crearDocumento(alta.id(), { ...datos, tipo })
      alta.renovar()
      onGuardado(d)
    } catch (err) {
      // Otra persona guardó antes: la pantalla recarga y no se pisa lo suyo
      if (documento && onConflicto && esConflicto(err)) {
        onConflicto()
        return
      }
      if (err instanceof AltaDistinta) setExistente(err.id)
      const msg = traducirError(err, { entidad: 'documento' })
      const campo = campoDeCabecera(err)
      if (campo) setErrores({ [campo]: msg })
      else setError(msg)
    } finally {
      setGuardando(false)
    }
  }

  const aviso = (k: keyof typeof errores) =>
    errores[k] && (
      <span className="error small" role="alert">
        {errores[k]}
      </span>
    )

  return (
    <Dialogo
      titulo={documento ? 'Editar documento' : 'Nuevo documento'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => JSON.stringify({ tipo, ...f }) !== original.current}
      guardando={guardando}
    >
      <div className="inv-form">
        {!documento && (
          <label>
            <span>Tipo</span>
            <select value={tipo} onChange={(e) => setTipo(e.target.value as TipoDocumento)}>
              {TIPOS_DOCUMENTO.map((t) => (
                <option key={t.valor} value={t.valor}>
                  {t.label}
                </option>
              ))}
            </select>
          </label>
        )}
        <label>
          <span>Fecha *</span>
          <input autoComplete="off" type="date" required max={hoy} value={f.fecha} onChange={(e) => set('fecha', e.target.value)} />
          {aviso('fecha')}
        </label>
        <label>
          <span>{tipo === 'traslado' ? 'Bodega de origen *' : 'Bodega *'}</span>
          <select value={f.bodega_id} onChange={(e) => set('bodega_id', e.target.value)}>
            {ofrecidas.map((b) => (
              <option key={b.id} value={b.id}>
                {b.nombre}
              </option>
            ))}
          </select>
          {aviso('bodega_id')}
        </label>
        {tipo === 'traslado' && (
          <label>
            <span>Bodega de destino *</span>
            <select value={f.bodega_destino_id} onChange={(e) => set('bodega_destino_id', e.target.value)}>
              <option value="">Elegir…</option>
              {ofrecidas
                .filter((b) => b.id !== f.bodega_id)
                .map((b) => (
                  <option key={b.id} value={b.id}>
                    {b.nombre}
                  </option>
                ))}
            </select>
            {aviso('bodega_destino_id')}
          </label>
        )}
        <label>
          <span>Referencia</span>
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
        {existente && <FichaExistente a={`/inventario/documentos/${existente}`} />}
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

type VistaProps = {
  documentos: DocumentoDeLista[] | null
  total: number
  filtros: FiltrosDocumentos
  busqueda: string
  bodegas: Bodega[]
  puedeEditar: boolean
  sinBodegas?: boolean
  error?: string | null
  alBuscar: (q: string) => void
  alFiltrar: (cambios: Partial<FiltrosDocumentos>) => void
  alLimpiar: () => void
  alReintentar: () => void
  alNuevo: () => void
  alCargarMas: () => void
}

export function DocumentosVista(p: VistaProps) {
  const bodegas = (d: Documento) =>
    d.bodega_destino_id ? `${nombreBodega(p.bodegas, d.bodega_id)} → ${nombreBodega(p.bodegas, d.bodega_destino_id)}` : nombreBodega(p.bodegas, d.bodega_id)
  const enlace = (d: Documento) => <Link to={`/inventario/documentos/${d.id}`}>{d.numero ?? 'Borrador'}</Link>
  return (
    <div className="page page-inventario">
      <CabeceraPagina titulo="Documentos de existencias" pestanas={<Secciones />}>
        {p.puedeEditar && (
          <button type="button" className="btn-primary" disabled={p.sinBodegas} onClick={p.alNuevo}>
            Nuevo documento
          </button>
        )}
      </CabeceraPagina>

      <BarraFiltros
        buscador={{ valor: p.busqueda, etiqueta: 'Buscar por número o referencia', alCambiar: p.alBuscar }}
        filtros={[
          { id: 'tipo', etiqueta: 'Tipo', valor: p.filtros.tipo, opciones: [{ valor: '', label: 'Tipo: todos' }, ...TIPOS_DOCUMENTO] },
          { id: 'estado', etiqueta: 'Estado', valor: p.filtros.estado, opciones: [{ valor: '', label: 'Estado: todos' }, ...ESTADOS_DOCUMENTO] },
          { id: 'bodega', etiqueta: 'Bodega', valor: p.filtros.bodega, opciones: opcionesBodega(p.bodegas) },
        ]}
        alCambiar={(id, v) => p.alFiltrar({ [id]: v })}
        alLimpiar={p.alLimpiar}
      />
      <Fechas desde={p.filtros.desde} hasta={p.filtros.hasta} alCambiar={p.alFiltrar} />

      {p.documentos === null ? (
        <SkeletonLista n={6} avatar={false} lineas={2} />
      ) : p.documentos.length === 0 ? (
        p.error ? (
          <ErrorCarga causa={p.error} alReintentar={p.alReintentar} />
        ) : filtrosActivos(p.filtros) > 0 ? (
          <EstadoVacio
            causa="No hay documentos con estos filtros."
            accion={
              <button type="button" className="btn-ghost" onClick={p.alLimpiar}>
                Quitar filtros
              </button>
            }
          />
        ) : (
          <EstadoVacio
            causa="Todavía no hay documentos."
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
          <p className="small muted">{p.total.toLocaleString('es-CO')} documentos</p>
          <div className="table-scroll inv-tabla">
            <table className="table">
              <thead>
                <tr>
                  <th scope="col">Número</th>
                  <th scope="col">Tipo</th>
                  <th scope="col">Fecha</th>
                  <th scope="col">Bodega</th>
                  <th scope="col">Estado</th>
                  <th scope="col" className="inv-num">Líneas</th>
                </tr>
              </thead>
              <tbody>
                {p.documentos.map((d) => (
                  <tr key={d.id}>
                    <td className="inv-codigo">{enlace(d)}</td>
                    <td>{nombreTipoDocumento(d.tipo)}</td>
                    <td className="inv-codigo">{d.fecha}</td>
                    <td>{bodegas(d)}</td>
                    <td>{nombreEstado(d.estado)}</td>
                    <td className="inv-num">{d.lineas}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="inv-tarjetas">
            {p.documentos.map((d) => (
              <li key={d.id} className="inv-tarjeta">
                <div className="inv-linea">
                  {enlace(d)}
                  <span className="small">{nombreEstado(d.estado)}</span>
                </div>
                <div className="inv-linea small muted">
                  <span>
                    {nombreTipoDocumento(d.tipo)} · {bodegas(d)}
                  </span>
                  <span className="inv-codigo">{d.fecha}</span>
                </div>
              </li>
            ))}
          </ul>
          <Mas visible={p.documentos.length < p.total} alCargarMas={p.alCargarMas} />
        </>
      )}
    </div>
  )
}

export default function Documentos() {
  const { hasPerm } = useAuth()
  const navigate = useNavigate()
  const [params, setParams] = useSearchParams()
  const filtros = documentosDesde(params)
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
  const [nuevo, setNuevo] = useState(false)
  const { bodegas, cargadas } = useBodegas()
  const hoy = useHoy()
  const puedeEditar = hasPerm('edit_inventario')
  const lista = useLista<DocumentoDeLista>(aParametros(filtros).toString(), (desde) => listarDocumentos(filtros, desde, PAGINA))
  const filtrosActuales = useRef(filtros)
  filtrosActuales.current = filtros
  const cambiar = (f: FiltrosDocumentos) => setParams(aParametros(f), { replace: true })

  useEffect(() => {
    if (busqueda === filtros.q) return
    const t = setTimeout(() => { qEnviada.current = busqueda; cambiar({ ...filtrosActuales.current, q: busqueda }) }, 200)
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [busqueda])

  return (
    <>
      <DocumentosVista
        documentos={lista.filas}
        total={lista.total}
        filtros={filtros}
        busqueda={busqueda}
        bodegas={bodegas}
        puedeEditar={puedeEditar}
        sinBodegas={!cargadas}
        error={lista.error}
        alBuscar={setBusqueda}
        alFiltrar={(c) => cambiar({ ...filtros, ...c })}
        alLimpiar={() => {
          setBusqueda('')
          cambiar(DOCUMENTOS_VACIOS)
        }}
        alReintentar={lista.recargar}
        alNuevo={() => setNuevo(true)}
        alCargarMas={lista.cargarMas}
      />
      {nuevo && puedeEditar && cargadas && (
        <DialogoDocumento
          documento={null}
          bodegas={bodegas}
          hoy={hoy}
          onClose={() => setNuevo(false)}
          onGuardado={(d) => navigate(`/inventario/documentos/${d.id}`)}
        />
      )}
    </>
  )
}
